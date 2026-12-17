part of 'auth_service.dart';

extension KdfAuthServiceAuthExtension on KdfAuthService {
  /// Signs in to the engine that [config] starts. The caller has already
  /// stopped the previous one with [_stopForAuthenticatedStart].
  Future<KdfUser> _authenticateUser(KdfStartupConfig config) async {
    _logger.info('_authenticateUser: Starting KDF for omitted');
    final startStopwatch = Stopwatch()..start();
    await _startAuthenticatedKdf(config);
    startStopwatch.stop();
    _logger.info(
      '_authenticateUser: auth start + readiness verify completed in '
      '${startStopwatch.elapsedMilliseconds}ms',
    );
    final status = await _kdfFramework.kdfMainStatus();
    if (status != MainStatus.rpcIsUp) {
      throw AuthException(
        'KDF framework is not running properly: ${status.name}',
        type: AuthExceptionType.generalAuthError,
      );
    }

    // use the internal function here, which isn't read-protected, to avoid
    // deadlocks if used within a write-lock
    final activeUserStopwatch = Stopwatch()..start();
    var currentUser = await _getActiveUser();
    activeUserStopwatch.stop();
    _logger.info(
      '_authenticateUser: first authenticated RPC completed in '
      '${activeUserStopwatch.elapsedMilliseconds}ms',
    );
    if (currentUser == null) {
      throw AuthException(
        'No user signed in',
        type: AuthExceptionType.unauthorized,
      );
    }

    // For HD wallets, verify BIP39 compatibility if not already verified
    if (currentUser.isHd && !currentUser.isBip39Seed) {
      currentUser = await _verifyBip39Compatibility(
        walletPassword: config.walletPassword,
        currentUser,
      );
    }

    return currentUser;
  }

  void _emitAuthStateChange(KdfUser? user) {
    // A reviewed active-wallet deletion revokes its SDK session immediately,
    // but its prepared credential-cleanup grant must be consumed before the
    // app observes sign-out. A newer authenticated user supersedes that event.
    if (_deferDeletionSignOut && user == null) {
      _deferredDeletionSignOut = true;
      return;
    }
    if (user != null) _deferredDeletionSignOut = false;
    _trackIdentityRecovery(user);
    if (!isAuthTransitionInProgress) _sessions.observe(user);
    if (!_authStateController.isClosed && user != _lastEmittedUser) {
      _lastEmittedUser = user;
      invalidateAuthSession();
      _authStateController.add(user);
    }
  }

  /// Creates, stores, and verifies the bip39 compatibility of a new user, if
  /// HD wallet is enabled for the user.
  Future<KdfUser> _registerNewUser(
    KdfStartupConfig config,
    AuthOptions authOptions,
    bool isImported,
    Map<String, dynamic> initialMetadata, {
    String? entryId,
    String? expectedMnemonic,
  }) async {
    _logger.info('_registerNewUser: Restarting KDF for omitted');
    final restartStopwatch = Stopwatch()..start();
    await _stopForAuthenticatedStart();
    await _startAuthenticatedKdf(config);
    restartStopwatch.stop();
    _logger.info(
      '_registerNewUser: auth start + readiness verify completed in '
      '${restartStopwatch.elapsedMilliseconds}ms',
    );
    final status = await _kdfFramework.kdfMainStatus();
    if (status != MainStatus.rpcIsUp) {
      throw AuthException(
        'KDF framework is not running properly: ${status.name}',
        type: AuthExceptionType.generalAuthError,
      );
    }

    final walletId = WalletId.fromName(config.walletName!, authOptions);
    final seedValidationStopwatch = Stopwatch()..start();
    final isBip39Seed = await _isSeedBip39Compatible(
      config,
      expectedMnemonic: expectedMnemonic,
    );
    seedValidationStopwatch.stop();
    _logger.info(
      '_registerNewUser: seed validation pipeline completed in '
      '${seedValidationStopwatch.elapsedMilliseconds}ms',
    );
    final currentUser = await _ensureAuthenticatedWalletIdentity(
      KdfUser(
        walletId: walletId,
        isBip39Seed: isBip39Seed,
        metadata: {
          ...initialMetadata,
          'isImported': isImported,
          walletEntryIdMetadataKey: entryId ?? const Uuid().v4(),
        },
      ),
      persist: false,
    );
    final secureStorageStopwatch = Stopwatch()..start();
    await _secureStorage.saveUser(currentUser);
    secureStorageStopwatch.stop();
    _logger.info(
      '_registerNewUser: secure-storage save completed in '
      '${secureStorageStopwatch.elapsedMilliseconds}ms',
    );

    // Do not allow authentication to proceed for HD wallets if the seed is not
    // BIP39 compatible.
    if (currentUser.isHd) {
      return _verifyBip39Compatibility(
        currentUser,
        walletPassword: config.walletPassword,
      );
    }

    return currentUser;
  }

  /// Checks if the seed is a valid BIP39 seed phrase.
  /// Throws [AuthException] if the seed could not be obtained from KDF.
  Future<bool> _isSeedBip39Compatible(
    KdfStartupConfig config, {
    String? expectedMnemonic,
  }) async {
    final mnemonicStopwatch = Stopwatch()..start();
    final plaintext = await _getMnemonic(
      encrypted: false,
      walletPassword: config.walletPassword,
    );
    mnemonicStopwatch.stop();
    _logger.info(
      '_registerNewUser: first authenticated RPC (get_mnemonic) '
      'completed in ${mnemonicStopwatch.elapsedMilliseconds}ms',
    );

    if (plaintext.plaintextMnemonic == null) {
      throw AuthException(
        'Failed to decrypt seed for verification',
        type: AuthExceptionType.generalAuthError,
      );
    }

    if (expectedMnemonic != null &&
        plaintext.plaintextMnemonic != expectedMnemonic) {
      throw AuthException(
        'The recovery phrase does not match the pending wallet restore.',
        type: AuthExceptionType.generalAuthError,
      );
    }

    final validationStopwatch = Stopwatch()..start();
    final validator = MnemonicValidator();
    await validator.init();
    final isBip39 = validator.validateBip39(plaintext.plaintextMnemonic!);
    validationStopwatch.stop();
    _logger.info(
      '_registerNewUser: seed validation completed in '
      '${validationStopwatch.elapsedMilliseconds}ms',
    );
    return isBip39;
  }

  /// Requires a user to be signed into a valid wallet in order to verify the
  /// seed phrase and determine BIP39 compatibility.
  /// Updates the stored user with the verified BIP39 status before returning
  /// the modified [KdfUser].
  /// NOTE: this function does not contain any write/read protected sections,
  /// so any atomic requirements need to be handled by the calling function.
  /// Throws [AuthException] if the seed is not a valid BIP39 seed phrase.
  Future<KdfUser> _verifyBip39Compatibility(
    KdfUser currentUser, {
    required String? walletPassword,
  }) async {
    var updatedUser = currentUser.copyWith();
    bool isBip39;

    try {
      // Use the password from the config to verify the seed
      // Use the private method here, since it does not call the read-protected
      // [getActiveUser] function (or any others). It simply
      final plaintext = await _getMnemonic(
        encrypted: false,
        walletPassword: walletPassword,
      );

      if (plaintext.plaintextMnemonic == null) {
        throw AuthException(
          'Failed to decrypt seed for verification',
          type: AuthExceptionType.generalAuthError,
        );
      }

      await MnemonicValidator().init();
      isBip39 = MnemonicValidator().validateBip39(plaintext.plaintextMnemonic!);

      if (!isBip39) {
        await _stopKdf();
        throw AuthException(
          'HD wallets require a valid BIP39 seed phrase',
          type: AuthExceptionType.invalidBip39Mnemonic,
        );
      }

      // Update stored user with verified BIP39 status
      updatedUser = (await _secureStorage.updateUser(
        currentUser.walletId.name,
        (stored) {
          if (stored == null) throw AuthException.notFound();
          return stored.copyWith(isBip39Seed: true);
        },
      ))!;
    } catch (e) {
      await _stopKdf();
      throw AuthException(
        'Failed to verify seed compatibility: $e',
        type: AuthExceptionType.generalAuthError,
      );
    }

    return updatedUser;
  }
}

part of 'auth_service.dart';

extension KdfExtensions on KdfAuthService {
  Future<KdfUser?> _getActiveUser() async {
    if (!await _kdfFramework.isRunning()) {
      return null;
    }

    final activeWallet = (await _runStartupSensitiveRpc(
      phase: 'active wallet read',
      operation: () => _client.rpc.wallet.getWalletNames(),
    )).activatedWallet;
    if (activeWallet == null) {
      return null;
    }

    final user = await _secureStorage.getUser(activeWallet);
    if (user == null) return null;

    return _ensureAuthenticatedWalletIdentity(user);
  }

  Future<KdfUser> _ensureAuthenticatedWalletIdentity(
    KdfUser user, {
    bool persist = true,
  }) async {
    final GetPublicKeyHashResponse response;
    try {
      response = await _runStartupSensitiveRpc(
        phase: 'authenticated wallet identity read',
        operation: () => _client.rpc.wallet.getPublicKeyHash(),
      );
    } catch (error) {
      final identityRpcIsUnavailable =
          error is GeneralErrorResponse ||
          (error is AuthException &&
              error.type == AuthExceptionType.apiConnectionError);
      if (!identityRpcIsUnavailable) {
        // The exception deliberately carries only the cause's *type*: this
        // message reaches the UI, and a cause like JsonUnsupportedObjectError
        // stringifies the offending object, which here is a wallet identity
        // response.
        //
        // Log only the failed phase. The cause and stack may contain the
        // response object and must not enter any diagnostic sink.
        _logger.severe('Authenticated wallet identity read failed');
        throw AuthException(
          'KDF returned a malformed authenticated wallet identity response',
          type: AuthExceptionType.internalError,
          details: {'causeType': error.runtimeType.toString()},
        );
      }
      // A temporarily unavailable identity RPC must not lock users out of
      // Standard wallet access. Never retain a previously persisted identity
      // in the runtime user, though: GasFree may only unlock its wallet-scoped
      // journal after the active KDF identity has been verified in this
      // session. The stored user remains untouched so a later successful RPC
      // can recover the same journal.
      _logger.warning('Authenticated wallet identity is unavailable (omitted)');
      return user.copyWith(
        walletId: WalletId.fromName(
          user.walletId.name,
          user.walletId.authOptions,
        ),
      );
    }
    final resolvedIdentity = response.publicKeyHash.trim().toLowerCase();
    if (!RegExp(r'^[0-9a-f]{40}$').hasMatch(resolvedIdentity)) {
      throw AuthException(
        'KDF returned an invalid authenticated wallet identity',
        type: AuthExceptionType.internalError,
      );
    }

    final storedIdentity = user.walletId.pubkeyHash?.trim().toLowerCase();
    if (storedIdentity != null &&
        storedIdentity.isNotEmpty &&
        storedIdentity != resolvedIdentity) {
      throw AuthException(
        'Stored wallet identity does not match the active KDF wallet',
        type: AuthExceptionType.internalError,
      );
    }
    if (!persist &&
        storedIdentity == resolvedIdentity &&
        (user.walletId.pubkeyHash?.trim().isNotEmpty ?? false)) {
      // Preserve an already-authenticated identity byte-for-byte. Earlier
      // preview builds could have stored uppercase hex and used those bytes
      // when deriving the encrypted journal key; canonicalizing it here would
      // orphan that journal even though it represents the same H160.
      return user;
    }

    final identifiedUser = user.copyWith(
      walletId: user.walletId.copyWith(pubkeyHash: resolvedIdentity),
    );
    if (persist) {
      try {
        final persisted = await _secureStorage.updateUser(user.walletId.name, (
          current,
        ) {
          if (current == null) throw AuthException.notFound();
          final currentHash = current.walletId.pubkeyHash?.trim().toLowerCase();
          if (currentHash != null &&
              currentHash.isNotEmpty &&
              currentHash != resolvedIdentity) {
            throw AuthException(
              'Stored wallet identity changed during verification',
              type: AuthExceptionType.internalError,
            );
          }
          return currentHash == resolvedIdentity
              ? current
              : current.copyWith(
                  walletId: current.walletId.copyWith(
                    pubkeyHash: resolvedIdentity,
                  ),
                );
        });
        _invalidateUsersCache();
        return persisted!;
      } on AuthException {
        rethrow;
      } catch (error) {
        // Identity persistence is required for GasFree journal access, but a
        // local secure-storage write failure must not stop an otherwise
        // authenticated KDF session or remove Standard wallet access. Return
        // a name-only runtime identity so GasFree remains locked until a later
        // verified call can persist the stable identity.
        _logger.warning(
          'Unable to persist the authenticated wallet identity (omitted)',
        );
        return user.copyWith(
          walletId: WalletId.fromName(
            user.walletId.name,
            user.walletId.authOptions,
          ),
        );
      }
    }
    return identifiedUser;
  }

  /// Returns the mnenomic for the active wallet in the requested format, if
  /// it exists and KDF is running, otherwise throws [AuthException].
  /// NOTE: this function does not check if there is an active user, so only
  /// use it if you know there is one.
  /// There are no read/write locks used internally by this function, so it is
  /// safe to call within mutex locks.
  Future<Mnemonic> _getMnemonic({
    required bool encrypted,
    required String? walletPassword,
  }) async {
    if (!await _kdfFramework.isRunning()) {
      throw AuthException(
        'KDF is not running',
        type: AuthExceptionType.generalAuthError,
      );
    }

    try {
      final response = await _runStartupSensitiveRpc<JsonMap>(
        phase: 'get_mnemonic',
        operation: () async {
          return _kdfFramework.client.executeRpc({
            'mmrpc': '2.0',
            'method': 'get_mnemonic',
            'params': {
              'format': encrypted ? 'encrypted' : 'plaintext',
              if (!encrypted) 'password': walletPassword,
            },
          });
        },
      );

      if (response is JsonRpcErrorResponse) throw response;
      // The framework may normalize this MapBase wrapper into ordinary JSON.
      // Its `error` field is the error type; `message` holds the raw detail.
      final wrappedType = response['error'];
      final wrappedMessage = response['message'];
      if (response.containsKey('code') &&
          wrappedType is String &&
          wrappedMessage is String) {
        throw JsonRpcErrorResponse(
          code: response['code'] is int ? response['code'] as int : null,
          error: wrappedType,
          message: wrappedMessage,
        );
      }
      if (GeneralErrorResponse.isErrorResponse(response)) {
        throw GeneralErrorResponse.parse(response);
      }

      return Mnemonic.fromRpcJson(response.value<JsonMap>('result'));
    } on RpcDispatchRejected {
      // Not sent, so not an answer about the password: callers cancel on this.
      rethrow;
    } catch (error) {
      if (_isIncorrectPasswordRpcError(error)) {
        throw AuthException(
          'Incorrect wallet password',
          type: AuthExceptionType.incorrectPassword,
        );
      }
      // Keep the retryable type, not the error: the retry wrapper's details
      // carry the last cause's text, which can include the RPC response.
      if (_isKdfUnreachable(error)) {
        throw AuthException(
          'KDF is not available. Please try again.',
          type: AuthExceptionType.apiConnectionError,
        );
      }
      throw AuthException(
        'Failed to retrieve mnemonic',
        type: AuthExceptionType.generalAuthError,
      );
    }
  }

  /// Dispatches `delete_wallet`, returning once the engine no longer has
  /// [walletName].
  ///
  /// A request that fails without an answer may still have been carried out.
  /// Reporting that as "not deleted" would strand the removed wallet's local
  /// record and credentials with nothing left to retry. For a wallet that was
  /// [listedBefore], a fresh catalog read settles it: gone means this request
  /// removed it. A refusal to dispatch, an engine error, or a catalog that
  /// cannot be read keeps the original failure.
  Future<void> _deleteEngineWallet({
    required String walletName,
    required String password,
    required void Function() ensureAuthorized,
    required bool listedBefore,
  }) async {
    try {
      await RpcDispatchGuard.run(
        ensureAuthorized,
        () => _client.rpc.wallet.deleteWallet(
          walletName: walletName,
          password: password,
        ),
        methods: const {'delete_wallet'},
      );
    } on RpcDispatchRejected {
      rethrow;
    } on WalletChangedDisconnectException {
      rethrow;
    } on MmRpcException {
      rethrow;
    } on GeneralErrorResponse {
      rethrow;
    } catch (_) {
      if (!listedBefore || !await _engineLacksWallet(walletName)) rethrow;
    }
  }

  Future<bool> _engineLacksWallet(String walletName) async {
    try {
      final catalog = await _runStartupSensitiveRpc(
        phase: 'deleted wallet catalog',
        operation: () => _client.rpc.wallet.getWalletNames(),
      );
      return !catalog.walletNames.contains(walletName);
    } catch (_) {
      return false;
    }
  }

  // Dart2Wasm traps when adapting this optional-named extension tear-off to
  // the zero-argument transition callback. Keep the call shape explicit.
  Future<void> _stopKdf() => _runAuthTransition(
    // ignore: unnecessary_lambdas
    () => _stopKdfWithinTransition(),
  );

  Future<void> _stopKdfWithinTransition({
    bool invalidateSession = true,
    void Function()? beforeStop,
  }) async {
    // Invalidate pending exports before cancellation or shutdown can suspend.
    // This also covers restarts and shutdown failures with an unchanged user.
    if (invalidateSession) invalidateAuthSession();
    Future<void>? listenerCancelled;
    try {
      await _stopEngine(
        beforeStop: () {
          // A refusal here leaves the engine running and authenticated, so
          // nothing that belongs to its session may be torn down before it.
          beforeStop?.call();
          // Cancelling takes effect at once: the engine's own shutdown signal
          // for this stop must not be handled as an external one.
          listenerCancelled = _shutdownSubscription?.cancel();
          _shutdownSubscription = null;
          // Every authenticated session ends through here, and "generated
          // this session" means "first sign-in": once that sign-in is over
          // the marker must not keep telling the HD gap scan there is nothing
          // to find. A later sign-in to the same wallet gets the standard gap.
          _walletsGeneratedThisSession.clear();
        },
      );
    } finally {
      await listenerCancelled;
    }
    _emitAuthStateChange(null);
  }

  Future<void> _clearFailedAuthenticatedKdfWithinWriteLock() async {
    try {
      await _stopKdf();
    } catch (error) {
      // Authentication must remain cleared even if the native runtime cannot
      // be stopped cleanly. Managers observe this transition and revoke every
      // wallet-scoped cache and operation.
      _emitAuthStateChange(null);
      _logger.warning(
        'Failed to stop KDF after authentication failure (omitted)',
      );
    }
  }

  /// Ensures that KDF is running with a write lock.
  /// NOTE: do not use within a read or write lock.
  Future<void> _ensureKdfRunning() async {
    if (!await _kdfFramework.isRunning()) {
      await _lockWriteOperation(() async {
        if (await _kdfFramework.isRunning()) return;

        await _runAuthTransition(_startNoAuthKdfWithinTransition);
      });
    }
  }

  Future<void> _startNoAuthKdfWithinTransition() async {
    final startStopwatch = Stopwatch()..start();
    final config = await _noAuthConfig;
    final kdfResult = await _lockEngine(() => _kdfFramework.startKdf(config));
    startStopwatch.stop();
    _logger.info(
      '_ensureKdfRunning: startKdf(no-auth) returned ${kdfResult.name} in '
      '${startStopwatch.elapsedMilliseconds}ms',
    );

    if (!kdfResult.isStartingOrAlreadyRunning()) {
      throw authExceptionForKdfStartup(
        kdfResult,
        walletPasswordSent: sendsWalletPassword(config),
      );
    }

    await _resetTransport();
    await _waitUntilKdfRpcReady();
    await _subscribeToShutdownSignals();
  }

  /// The stop half of the engine restart for a sign-in or registration. Call
  /// it once, under the auth write lock that also covers
  /// [_startAuthenticatedKdf], so no other transition can start an engine in
  /// between. Both halves keep the `_restartKdf` log label.
  Future<void> _stopForAuthenticatedStart() async {
    final stopStopwatch = Stopwatch()..start();
    await _stopKdf();
    stopStopwatch.stop();
    _logger.info(
      '_restartKdf: stop phase completed in '
      '${stopStopwatch.elapsedMilliseconds}ms',
    );
  }

  /// The start half: only after [_stopForAuthenticatedStart], under the same
  /// auth write lock.
  Future<void> _startAuthenticatedKdf(KdfStartupConfig config) async {
    final startStopwatch = Stopwatch()..start();
    final kdfResult = await _lockEngine(() => _kdfFramework.startKdf(config));
    startStopwatch.stop();
    _logger.info(
      '_restartKdf: auth start returned ${kdfResult.name} in '
      '${startStopwatch.elapsedMilliseconds}ms',
    );

    if (!kdfResult.isStartingOrAlreadyRunning()) {
      throw authExceptionForKdfStartup(
        kdfResult,
        walletPasswordSent: sendsWalletPassword(config),
      );
    }

    await _resetTransport();
    final readyStopwatch = Stopwatch()..start();
    await _waitUntilKdfRpcReady();
    await _subscribeToShutdownSignals();
    readyStopwatch.stop();
    _logger.info(
      '_restartKdf: readiness verify completed in '
      '${readyStopwatch.elapsedMilliseconds}ms',
    );
  }

  Future<void> _waitUntilKdfRpcReady({
    Duration timeout = KdfAuthService._kdfRpcReadyTimeout,
  }) async {
    final stopwatch = Stopwatch()..start();

    while (stopwatch.elapsed < timeout) {
      final status = await _kdfFramework.kdfMainStatus().timeout(
        KdfAuthService._kdfRpcProbeTimeout,
        onTimeout: () => MainStatus.notRunning,
      );
      if (status == MainStatus.rpcIsUp) {
        try {
          final version = await _kdfFramework.version().timeout(
            KdfAuthService._kdfRpcProbeTimeout,
            onTimeout: () => null,
          );
          if (version != null) {
            _logger.info(
              '_waitUntilKdfRpcReady: RPC ready in '
              '${stopwatch.elapsedMilliseconds}ms',
            );
            return;
          }
        } on SocketException catch (e) {
          _logger.fine(
            '_waitUntilKdfRpcReady: version probe transport error (will '
            'retry): ${DiagnosticSanitizer.safeError(e)}',
          );
        } on HttpException catch (e) {
          _logger.fine(
            '_waitUntilKdfRpcReady: version probe transport error (will '
            'retry): ${DiagnosticSanitizer.safeError(e)}',
          );
        } on HandshakeException catch (e) {
          _logger.fine(
            '_waitUntilKdfRpcReady: version probe transport error (will '
            'retry): ${DiagnosticSanitizer.safeError(e)}',
          );
        }
      }

      await Future<void>.delayed(KdfAuthService._kdfRpcPollInterval);
    }

    throw AuthException(
      'KDF RPC did not become ready within ${timeout.inSeconds} seconds',
      type: AuthExceptionType.apiConnectionError,
    );
  }

  Future<T> _runStartupSensitiveRpc<T>({
    required String phase,
    required Future<T> Function() operation,
  }) async {
    Future<T> runAttempt() =>
        operation().timeout(KdfAuthService._startupSensitiveRpcTimeout);

    try {
      return await runAttempt();
    } catch (error) {
      if (!_shouldRecoverStartupSensitiveRpc(error)) {
        rethrow;
      }

      _logger.warning(
        '_runStartupSensitiveRpc: omitted failed on first attempt, '
        'resetting HTTP client and retrying',
      );
      await _resetTransport();
      await _waitUntilKdfRpcReady();

      try {
        return await runAttempt();
      } catch (retryError) {
        if (!_shouldRecoverStartupSensitiveRpc(retryError)) {
          rethrow;
        }

        _logger.severe('_runStartupSensitiveRpc: omitted failed after retry');
        throw AuthException(
          'KDF RPC unavailable during $phase',
          type: AuthExceptionType.apiConnectionError,
          details: {'phase': phase, 'cause': retryError.toString()},
        );
      }
    }
  }

  /// Whether [error] means KDF could not be *reached*, in either the raw or the
  /// already-wrapped form.
  ///
  /// Deliberately narrower than [_shouldRecoverStartupSensitiveRpc], and
  /// deliberately not delegating to it: that one also retries a non-permanent
  /// `GeneralErrorResponse`, which means KDF answered. This decides whether to
  /// tear down the runtime and sign the user out, so it must mean transport
  /// only.
  ///
  /// The wrapped form is the one that fires in practice.
  /// [_runStartupSensitiveRpc] retries the raw types and then gives up by
  /// throwing `AuthException(apiConnectionError)`, so a caller matching only
  /// the raw types would silently never fire.
  /// [_ensureAuthenticatedWalletIdentity] keys off the same pair.
  bool _isKdfUnreachable(Object error) {
    if (error is AuthException) {
      return error.type == AuthExceptionType.apiConnectionError;
    }
    return error is TimeoutException ||
        error is ClientException ||
        error is SocketException ||
        error is HttpException ||
        error is HandshakeException;
  }

  /// Whether a startup-sensitive RPC failure is worth one retry.
  ///
  /// The transport faults below, plus KDF answering *with* an error while it is
  /// still coming up or is saturated - on web a single-threaded WASM instance
  /// sharing the Flutter isolate with a login's activation fan-out. Without
  /// that last clause, one such response on the very first attempt makes
  /// [_ensureAuthenticatedWalletIdentity] fall straight through to a name-only
  /// identity with no retry, and that downgrade is emitted on the auth stream
  /// to every wallet-scoped consumer.
  ///
  /// `ClientException` is the transport type that actually fires: the RPC path
  /// runs through `package:http` (`kdf_operations_native.dart`) and
  /// `http_extensions.dart` raises it directly, so a loopback failure arrives
  /// as that rather than as the `dart:io` types. Those are kept for the paths
  /// that bypass `package:http`.
  bool _shouldRecoverStartupSensitiveRpc(Object error) {
    return error is TimeoutException ||
        error is ClientException ||
        error is SocketException ||
        error is HttpException ||
        error is HandshakeException ||
        (error is GeneralErrorResponse && !_isPermanentStartupRpcError(error));
  }

  /// Errors KDF has explicitly classified as terminal.
  ///
  /// A deny-list, not an allow-list: the saturation responses this retry exists
  /// for often carry no `error_type` at all, so anything unrecognised must stay
  /// retryable. Retrying a *modelled* failure only delays the real message and
  /// re-labels it `apiConnectionError`.
  bool _isPermanentStartupRpcError(GeneralErrorResponse error) {
    if (_isIncorrectPasswordRpcError(error) ||
        _isWalletNotFoundRpcError(error)) {
      return true;
    }
    final errorType = _extractRpcErrorType(error);
    return _isInternalWalletError(errorType) ||
        (errorType ?? '').toLowerCase() == 'invalidrequest';
  }

  Future<KdfStartupConfig> _generateStartupConfig({
    required String walletName,
    required String walletPassword,
    required bool allowRegistrations,
    required bool hdEnabled,
    String? plaintextMnemonic,
    String? encryptedMnemonic,
    bool allowWeakPassword = false,
  }) async {
    if (plaintextMnemonic != null && encryptedMnemonic != null) {
      throw AuthException(
        'Both plaintext and encrypted mnemonics provided.',
        type: AuthExceptionType.generalAuthError,
      );
    }

    // Fetch seed nodes using the dedicated service
    final (seedNodes: seedNodes, netId: netId) =
        await SeedNodeService.fetchSeedNodes();

    return KdfStartupConfig.generateWithDefaults(
      walletName: walletName,
      walletPassword: walletPassword,
      seed: plaintextMnemonic ?? encryptedMnemonic,
      rpcPassword: _hostConfig.rpcPassword,
      // Without this the `rpcPort = 7783` default won unconditionally, so the
      // KDF this service started never listened anywhere else - no matter what
      // the host config said. That is what made the port effectively fixed
      // rather than merely defaulted.
      rpcPort: _hostConfig.port,
      allowRegistrations: allowRegistrations,
      enableHd: hdEnabled,
      allowWeakPassword: allowWeakPassword,
      seedNodes: seedNodes,
      netid: netId,
      lifiProxyUrl: _lifiProxyUrl,
      lifiIntegrator: _lifiIntegrator,
      desktopDataDirectory: _desktopDataDirectory,
      catalog: _startupCatalog,
    );
  }
}

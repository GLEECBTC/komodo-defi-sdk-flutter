import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:http/io_client.dart';
import 'package:komodo_defi_framework/src/config/kdf_config.dart';
import 'package:komodo_defi_framework/src/exceptions/kdf_exception.dart';
import 'package:komodo_defi_framework/src/native/kdf_executable_finder.dart';
import 'package:komodo_defi_framework/src/native/windows_kdf_handoff_stub.dart'
    if (dart.library.ffi) 'package:komodo_defi_framework/src/native/windows_kdf_handoff.dart';
import 'package:komodo_defi_framework/src/operations/kdf_operations_interface.dart';
import 'package:komodo_defi_framework/src/operations/kdf_operations_remote.dart';
import 'package:komodo_defi_types/komodo_defi_type_utils.dart';
import 'package:mutex/mutex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class KdfOperationsLocalExecutable implements IKdfOperations {
  KdfOperationsLocalExecutable._(
    this._logCallback,
    this._kdfRemote, {
    required Future<Directory> Function() temporaryDirectory,
    required this.rpcPort,
    Duration startupTimeout = const Duration(seconds: 30),
    KdfExecutableFinder? executableFinder,
    this.executableName = 'kdf',
    JsonMap Function(JsonMap params)? startParamsTransform,
    bool allowUnsafeTestCredentials = false,
    bool useWindowsStartupPipe = false,
  }) : _startupTimeout = startupTimeout,
       _temporaryDirectory = temporaryDirectory,
       _startParamsTransform = startParamsTransform,
       _allowUnsafeTestCredentials = allowUnsafeTestCredentials,
       _useWindowsStartupPipe = useWindowsStartupPipe,
       _executableFinder =
           executableFinder ?? KdfExecutableFinder(logCallback: _logCallback);

  /// Creates operations that spawn the KDF executable.
  ///
  /// [config] now decides the RPC endpoint via `LocalConfig.rpcUrl`, so a
  /// second instance on another port is a matter of constructing a second
  /// config. This used to be a `static final Uri _url` pinned to
  /// `127.0.0.1:7783`, which made the port unreachable from outside the class.
  ///
  /// The remaining parameters exist so a test harness can drive this class
  /// instead of reimplementing it:
  ///
  /// - [executableFinder] was previously only settable through the private
  ///   constructor, so a caller that knew exactly where the binary was had no
  ///   way to say so.
  /// - [temporaryDirectory] replaces a direct `getTemporaryDirectory()` call.
  ///   That reached `path_provider`, i.e. a platform channel, which under
  ///   `flutter test` resolves through whatever mock is installed - so the
  ///   coins file silently followed a harness's own redirection.
  /// - [startParamsTransform] is the one seam for adjusting startup JSON that
  ///   the caller does not otherwise control (the auth layer builds it). Used
  ///   by the harness to set `disable_p2p`; **never** use it for that in the
  ///   app, which ships a DEX.
  factory KdfOperationsLocalExecutable.create({
    required void Function(String) logCallback,
    required LocalConfig config,
    Duration startupTimeout = const Duration(seconds: 30),
    String executableName = 'kdf',
    KdfExecutableFinder? executableFinder,
    Future<Directory> Function()? temporaryDirectory,
    JsonMap Function(JsonMap params)? startParamsTransform,
    bool allowUnsafeTestCredentials = false,
    bool useWindowsStartupPipe = false,
  }) {
    if (useWindowsStartupPipe &&
        (!Platform.isWindows ||
            allowUnsafeTestCredentials ||
            startParamsTransform != null ||
            executableFinder != null)) {
      throw ArgumentError('The Windows startup pipe requires the bundled KDF');
    }
    if (allowUnsafeTestCredentials && kReleaseMode) {
      throw ArgumentError(
        'Unsafe test credentials are unavailable in release builds',
      );
    }
    return KdfOperationsLocalExecutable._(
      logCallback,
      KdfOperationsRemote.create(
        logCallback: logCallback,
        rpcUrl: config.rpcUrl,
        userpass: config.rpcPassword,
        // The process ownership check applies to a direct loopback connection.
        // Never send the local RPC password through an environment proxy.
        clientFactory: () =>
            IOClient(HttpClient()..findProxy = (_) => 'DIRECT'),
        followRedirects: false,
      ),
      startupTimeout: startupTimeout,
      executableName: executableName,
      executableFinder: executableFinder,
      temporaryDirectory: temporaryDirectory ?? getTemporaryDirectory,
      startParamsTransform: startParamsTransform,
      allowUnsafeTestCredentials: allowUnsafeTestCredentials,
      useWindowsStartupPipe: useWindowsStartupPipe,
      rpcPort: config.port,
    );
  }

  final KdfOperationsRemote _kdfRemote;
  final Duration _startupTimeout;
  final void Function(String) _logCallback;
  final KdfExecutableFinder _executableFinder;
  final String executableName;
  final Future<Directory> Function() _temporaryDirectory;
  final JsonMap Function(JsonMap params)? _startParamsTransform;
  // Only unfunded, synthetic test harnesses may opt into argument transport.
  // This is never enabled by the production native backend factory.
  final bool _allowUnsafeTestCredentials;

  final bool _useWindowsStartupPipe;
  final int rpcPort;
  final _lifecycle = Mutex();
  _KdfExecutableRun? _run;
  bool _disposed = false;

  /// The spawned process, or null when KDF is not running.
  int? get processId => _run?.process.pid;

  @override
  String get operationsName => 'Local Executable';

  Future<File?> _findExecutable() async {
    if (!_useWindowsStartupPipe) {
      return _executableFinder.findExecutable(executableName: executableName);
    }
    final executable = File(
      p.join(p.dirname(Platform.resolvedExecutable), 'kdf.exe'),
    );
    final type = await FileSystemEntity.type(
      executable.path,
      followLinks: false,
    );
    return type == FileSystemEntityType.file ? executable : null;
  }

  @override
  Future<bool> isAvailable(IKdfHostConfig hostConfig) async {
    try {
      return await _findExecutable() != null;
    } catch (_) {
      _logCallback('KDF availability check failed');
      return false;
    }
  }

  Future<_KdfExecutableRun> _startKdf(JsonMap params) async {
    if (!_useWindowsStartupPipe) _rejectProductionCredentials(params);
    final executablePath = (await _findExecutable())?.absolute.path;
    if (executablePath == null) {
      throw KdfException(
        'KDF executable not found in any of the expected locations. '
        'Please ensure KDF is properly installed or included in your bundle.',
        type: KdfExceptionType.executableNotFound,
      );
    }

    // specifically needed on linux, which currently resets the file permissions
    // on every build.
    await _tryGrantExecutablePermissions(executablePath);

    if (!params.containsKey('coins')) {
      throw ArgumentError.value(
        params['coins'],
        'params',
        'Missing coins list.',
      );
    }

    Directory? coinsTempDir;
    WindowsKdfHandoff? handoff;
    _KdfExecutableRun? run;
    try {
      final coinsList = params.value<List<JsonMap>>('coins');
      var startup = JsonMap.of(params)..remove('coins');
      final transform = _startParamsTransform;
      if (transform != null) startup = transform(startup);
      if (!_useWindowsStartupPipe) _rejectProductionCredentials(startup);

      final tempDir = await (await _temporaryDirectory()).create(
        recursive: true,
      );
      coinsTempDir = await tempDir.createTemp('mm_coins_');
      final coinsConfigFile = File(p.join(coinsTempDir.path, 'kdf_coins.json'));
      await coinsConfigFile.writeAsString(
        coinsList.toJsonString(),
        flush: true,
      );

      final environment = <String, String>{
        'MM_COINS_PATH': coinsConfigFile.path,
      };
      if (_useWindowsStartupPipe) {
        handoff = WindowsKdfHandoff(executablePath, startup.toJsonString());
        environment['MM_CONF_PATH'] = handoff.path;
        // The pipe name is the only config reference visible to the child.
        // Inherit only Windows platform paths, including the disposable profile.
        for (final entry in Platform.environment.entries) {
          if (const {
            'SYSTEMROOT',
            'WINDIR',
            'USERPROFILE',
            'APPDATA',
            'LOCALAPPDATA',
            'TEMP',
            'TMP',
          }.contains(entry.key.toUpperCase())) {
            environment[entry.key] = entry.value;
          }
        }
      }
      final process = await Process.start(
        executablePath,
        handoff == null ? [startup.toJsonString()] : const [],
        environment: environment,
        includeParentEnvironment: handoff == null,
      );
      final launchedRun = _KdfExecutableRun(process, handoff);
      final stdout = process.stdout.listen((_) {
        _logCallback('KDF process stdout event received');
      });
      final stderr = process.stderr.listen((_) {
        _logCallback('KDF process stderr event received');
      });
      final directory = coinsTempDir;
      launchedRun.finished = process.exitCode.then((code) async {
        launchedRun.exitCode = code;
        handoff?.closeStartup();
        if (identical(_run, launchedRun)) {
          // A replacement may start once this run is removed. Cancel the
          // old requests first, except for an intentional stop whose RPC
          // reply is still handled under the lifecycle lock.
          if (!launchedRun.stopRequested) _kdfRemote.resetHttpClient();
          _run = null;
        }
        _logCallback('KDF process exited with code: $code');
        await Future.wait([stdout.cancel(), stderr.cancel()]);
        await _removeCoinsDirectory(directory);
        return code;
      });
      launchedRun.finished.ignore();
      // Keep tracking an unsuccessful launch until the process actually exits.
      // No RPC or startup config is sent until the child is registered.
      run = launchedRun;
      _run = launchedRun;
      handoff?.trackChild(process);
      if (_disposed) throw StateError('KDF operations disposed');
      _logCallback('KDF executable launched');
      return launchedRun;
    } catch (error, stackTrace) {
      handoff?.closeStartup();
      if (run != null) {
        await _terminate(run);
      } else {
        await _removeCoinsDirectory(coinsTempDir);
      }
      if (error is KdfException) rethrow;
      throw _LaunchFailure(error, stackTrace);
    }
  }

  Future<void> _removeCoinsDirectory(Directory? directory) async {
    if (directory == null) return;
    try {
      await directory.delete(recursive: true);
      _logCallback('Temporary directory deleted successfully.');
    } on FileSystemException {
      _logCallback('KDF temporary directory cleanup failed');
    }
  }

  void _rejectProductionCredentials(JsonMap params) {
    if (_allowUnsafeTestCredentials) return;
    if (const [
      'wallet_password',
      'rpc_password',
      'passphrase',
    ].any((key) => params[key] != null)) {
      throw KdfException(
        'Executable startup cannot transport wallet credentials. '
        'Use the bundled native library.',
        type: KdfExceptionType.configurationError,
      );
    }
  }

  /// Typed metadata only: these errors' messages and paths can name the user,
  /// and [ProcessException.arguments] holds the start parameters.
  static JsonMap _launchFailureCause(Object error) => switch (error) {
    FileSystemException(:final osError) => {
      'cause': 'file_system',
      if (osError != null) 'os_error': osError.errorCode,
    },
    ProcessException(:final errorCode) => {
      'cause': 'process',
      'os_error': errorCode,
    },
    _ => {'cause': DiagnosticSanitizer.safeError(error)},
  };

  static String _describeLaunchFailure(Object error) {
    final (type, details) = switch (error) {
      _LaunchFailure(:final type, :final details) => (type, details),
      // Any other KdfException's details are free-form, e.g. from an injected
      // finder or startParamsTransform, so only its type is logged.
      KdfException(:final type) => (type, const <String, dynamic>{}),
      _ => (KdfExceptionType.startupFailed, _launchFailureCause(error)),
    };
    return [
      'type=${type.name}',
      for (final MapEntry(:key, :value) in details.entries) '$key=$value',
    ].join(' ');
  }

  /// check if the executable has executable permissions on linux/macos
  /// if not, run chmod +x on it
  Future<void> _tryGrantExecutablePermissions(String executablePath) async {
    if (Platform.isLinux || Platform.isMacOS) {
      final result = await Process.run('chmod', ['+x', executablePath]);
      if (result.exitCode != 0) {
        throw KdfException(
          'Failed to grant KDF executable permission',
          type: KdfExceptionType.permissionError,
          stackTrace: StackTrace.current,
        );
      }
    }
  }

  @override
  Future<KdfStartupResult> kdfMain(JsonMap params, {int? logLevel}) =>
      _lifecycle.protect(() async {
        if (_disposed) return KdfStartupResult.spawnError;
        if (_run != null) return KdfStartupResult.alreadyRunning;

        final coinsCount = params.valueOrNull<List<dynamic>>('coins')?.length;
        _logCallback('KDF startup coin_count=${coinsCount ?? 0}');
        final _KdfExecutableRun run;
        try {
          run = await _startKdf(params);
        } catch (error) {
          if (error is ArgumentError) {
            _logCallback('KDF process startup failed');
            return KdfStartupResult.invalidParams;
          }
          _logCallback(
            'KDF process launch failed ${_describeLaunchFailure(error)}',
          );
          return KdfStartupResult.spawnError;
        }

        final timer = Stopwatch()..start();
        var ready = false;
        try {
          while (!_disposed && timer.elapsed < _startupTimeout) {
            if (run.exitCode case final code?) {
              return code == 0
                  ? KdfStartupResult.spawnError
                  : KdfStartupResult.tryFromDefaultInt(code);
            }
            run.handoff?.serve();
            final remaining = _startupTimeout - timer.elapsed;
            ready = await isRunning().timeout(
              remaining,
              onTimeout: () => false,
            );
            if (ready && !_disposed) return KdfStartupResult.ok;
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
          return KdfStartupResult.spawnError;
        } catch (_) {
          _logCallback('KDF process startup failed');
          return KdfStartupResult.initError;
        } finally {
          run.handoff?.closeStartup();
          if (!ready || _disposed) {
            _kdfRemote.resetHttpClient();
            await _terminate(run);
          }
        }
      });

  bool _ownsRpcListener(_KdfExecutableRun run) =>
      run.handoff?.ownsRpcListener(rpcPort) ?? true;

  @override
  Future<MainStatus> kdfMainStatus() async {
    return await isRunning() ? MainStatus.rpcIsUp : MainStatus.notRunning;
  }

  @override
  Future<StopStatus> kdfStop() => _lifecycle.protect(_stop);

  Future<StopStatus> _stop() async {
    final run = _run;
    if (run == null) return StopStatus.notRunning;
    run.stopRequested = true;
    var status = StopStatus.errorStopping;
    if (_ownsRpcListener(run)) {
      status = await _kdfRemote.kdfStop();
    }
    try {
      if (await _waitForExit(run, const Duration(seconds: 10))) return status;
      _logCallback('KDF process did not terminate in time');
      await _terminate(run);
      return StopStatus.errorStopping;
    } finally {
      _kdfRemote.resetHttpClient();
    }
  }

  Future<bool> _waitForExit(_KdfExecutableRun run, Duration timeout) =>
      run.finished.then((_) => true).timeout(timeout, onTimeout: () => false);

  Future<void> _terminate(_KdfExecutableRun run) async {
    const gracePeriod = Duration(seconds: 2);
    if (run.exitCode == null) run.process.kill();
    if (await _waitForExit(run, gracePeriod)) return;
    if (!Platform.isWindows && run.exitCode == null) {
      run.process.kill(ProcessSignal.sigkill);
      if (await _waitForExit(run, gracePeriod)) return;
    }
    _logCallback('KDF process termination wait expired');
  }

  @override
  Future<bool> isRunning() async {
    final run = _run;
    return run != null && _ownsRpcListener(run) && await _kdfRemote.isRunning();
  }

  @override
  Future<String?> version() async {
    final run = _run;
    if (_useWindowsStartupPipe && (run == null || !_ownsRpcListener(run))) {
      return null;
    }
    return _kdfRemote.version();
  }

  @override
  Future<Map<String, dynamic>> mm2Rpc(Map<String, dynamic> request) async {
    final run = _run;
    if (_useWindowsStartupPipe && (run == null || !_ownsRpcListener(run))) {
      throw KdfException(
        'The Wallet-owned KDF process is not listening',
        type: KdfExceptionType.notRunning,
      );
    }
    return _kdfRemote.mm2Rpc(request);
  }

  @override
  Future<void> validateSetup() async {
    if (_run == null) {
      throw KdfException(
        'KDF executable is not running. Please start it first.',
        type: KdfExceptionType.notRunning,
      );
    }
  }

  @override
  void resetHttpClient() => _kdfRemote.resetHttpClient();

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _lifecycle.protect(() async {
      try {
        await _stop();
      } finally {
        _kdfRemote.dispose();
      }
    }).ignore();
  }
}

class _KdfExecutableRun {
  _KdfExecutableRun(this.process, this.handoff);

  final Process process;
  final WindowsKdfHandoff? handoff;
  int? exitCode;
  bool stopRequested = false;
  late final Future<int> finished;
}

/// A launch failure whose [details] hold only typed metadata about its cause.
class _LaunchFailure extends KdfException {
  _LaunchFailure(Object cause, StackTrace stackTrace)
    : super(
        'Failed to start KDF',
        type: KdfExceptionType.startupFailed,
        details: KdfOperationsLocalExecutable._launchFailureCause(cause),
        stackTrace: stackTrace,
      );
}

import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

/// The pipe and its temporary UTF-8 buffer live only through startup.
/// The job owns the child until it exits, including if Wallet crashes.
class WindowsKdfHandoff {
  WindowsKdfHandoff(String executablePath, String config)
    : _api = _WindowsKdfApi(
        DynamicLibrary.open(
          p.join(p.dirname(executablePath), 'komodo_defi_framework.dll'),
        ),
      ),
      path = _newPipePath(),
      _config = config.toNativeUtf8() {
    _length = _config.length;
    final pathPointer = path.toNativeUtf16();
    try {
      _pipes = _api.openPipes(pathPointer, _length);
      if (_pipes == nullptr) {
        throw StateError('KDF startup pipe creation failed');
      }
    } catch (_) {
      _clearConfig();
      rethrow;
    } finally {
      calloc.free(pathPointer);
    }
  }

  final _WindowsKdfApi _api;
  final String path;
  final Pointer<Utf8> _config;
  late final int _length;
  Pointer<Void> _pipes = nullptr;
  Pointer<Void> _child = nullptr;

  static String _newPipePath() {
    final random = Random.secure();
    final suffix = List.generate(
      24,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return r'\\.\pipe\gleec-kdf-' + suffix;
  }

  void trackChild(Process process) {
    final child = _api.trackChild(process.pid);
    if (child == nullptr) {
      throw StateError('KDF child job setup failed');
    }
    _child = child;
    process.exitCode.then((_) {
      _child = nullptr;
      _api.releaseChild(child);
      closeStartup();
    }).ignore();
  }

  void serve() {
    if (_pipes != nullptr && _child != nullptr) {
      final status = _api.servePipes(_pipes, _child, _config.cast(), _length);
      if (status != 0) {
        throw StateError('KDF startup pipe delivery failed ($status)');
      }
    }
  }

  bool ownsRpcListener(int port) =>
      _child != nullptr && _api.ownsRpcListener(_child, port) != 0;

  void closeStartup() {
    if (_pipes == nullptr) return;
    _api.closePipes(_pipes);
    _pipes = nullptr;
    _clearConfig();
  }

  void _clearConfig() {
    _config.cast<Uint8>().asTypedList(_length + 1).fillRange(0, _length + 1, 0);
    calloc.free(_config);
  }
}

class _WindowsKdfApi {
  _WindowsKdfApi(this._library);

  final DynamicLibrary _library;

  late final openPipes = _library
      .lookupFunction<
        Pointer<Void> Function(Pointer<Utf16>, Uint32),
        Pointer<Void> Function(Pointer<Utf16>, int)
      >('GleecKdfOpenStartupPipes');

  late final trackChild = _library
      .lookupFunction<
        Pointer<Void> Function(Uint32),
        Pointer<Void> Function(int)
      >('GleecKdfTrackChild');

  late final servePipes = _library
      .lookupFunction<
        Uint32 Function(Pointer<Void>, Pointer<Void>, Pointer<Uint8>, Uint32),
        int Function(Pointer<Void>, Pointer<Void>, Pointer<Uint8>, int)
      >('GleecKdfServeStartupPipes');

  late final ownsRpcListener = _library
      .lookupFunction<
        Int32 Function(Pointer<Void>, Uint16),
        int Function(Pointer<Void>, int)
      >('GleecKdfOwnsRpcListener');

  late final closePipes = _library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('GleecKdfCloseStartupPipes');

  late final releaseChild = _library
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('GleecKdfReleaseChild');
}

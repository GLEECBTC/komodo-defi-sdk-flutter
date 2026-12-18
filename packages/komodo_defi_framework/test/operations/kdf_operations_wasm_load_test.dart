@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:komodo_defi_framework/komodo_defi_framework.dart';
import 'package:komodo_defi_framework/src/operations/kdf_operations_wasm.dart';

/// What `fetch` rejects with when a download drops: a bare `TypeError` whose
/// message names no URL ("Load failed" in Safari).
JSPromise<JSAny?> _rejectedDownload() {
  final error = globalContext
      .getProperty<JSFunction>('TypeError'.toJS)
      .callAsConstructor<JSObject>('Load failed'.toJS);
  return globalContext
      .getProperty<JSObject>('Promise'.toJS)
      .callMethod<JSPromise<JSAny?>>('reject'.toJS, error);
}

/// A bootstrapper module whose first [failures] wasm loads fail. Like the real
/// bootstrapper, it forgets a failed load, so the next call downloads again.
({JSObject module, List<int> attempts}) _bootstrapper(int failures) {
  final attempts = <int>[];
  final module = JSObject()..setProperty('isInitialized'.toJS, false.toJS);
  module.setProperty(
    'init_wasm'.toJS,
    (() {
      attempts.add(attempts.length + 1);
      if (attempts.length <= failures) return _rejectedDownload();
      module.setProperty('isInitialized'.toJS, true.toJS);
      return Future<JSAny?>.value().toJS;
    }).toJS,
  );
  return (module: module, attempts: attempts);
}

KdfOperationsWasm _operations(JSObject module) => KdfOperationsWasm.withModule(
  config: LocalConfig(https: false, rpcPassword: 'rpc'),
  module: module,
  loaded: false,
  wasmLoadRetryDelays: const [Duration.zero, Duration.zero],
);

void main() {
  test('a dropped engine download is retried and the engine loads', () async {
    final kdf = _bootstrapper(1);

    await _operations(kdf.module).validateSetup();

    expect(kdf.attempts, [1, 2]);
  });

  test('callers that wait for the same load share its retries', () async {
    final kdf = _bootstrapper(1);
    final operations = _operations(kdf.module);

    await Future.wait([operations.validateSetup(), operations.validateSetup()]);

    expect(kdf.attempts, [1, 2]);
  });

  test(
    'a download that keeps failing names the binary it could not load',
    () async {
      final kdf = _bootstrapper(10);
      final operations = _operations(kdf.module);

      final error = await operations.validateSetup().then<Object?>(
        (_) => null,
        onError: (Object error) => error,
      );

      expect(error, isA<KdfWasmLoadException>());
      expect(kdf.attempts, [1, 2, 3]);
      expect(
        '$error',
        allOf(
          contains(kdfWasmBinaryPath),
          contains('3 attempts'),
          contains('Load failed'),
        ),
      );

      // The failure is not kept: a later call tries the download again.
      await expectLater(
        operations.validateSetup(),
        throwsA(isA<KdfWasmLoadException>()),
      );
      expect(kdf.attempts, [1, 2, 3, 4, 5, 6]);
    },
  );
}

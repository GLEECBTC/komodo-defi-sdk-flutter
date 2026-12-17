@TestOn('vm')
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:komodo_defi_framework/src/operations/kdf_operations_interface.dart';
import 'package:komodo_defi_framework/src/operations/kdf_operations_native.dart';

const _starting = [KdfStartupResult.ok, KdfStartupResult.alreadyRunning];

void main() {
  testWidgets('a failed start returns at once without a readiness check', (
    tester,
  ) async {
    for (final result in KdfStartupResult.values) {
      if (result.isStartingOrAlreadyRunning()) continue;
      bool? ready;
      unawaited(
        KdfOperationsNativeLibrary.waitForNativeRpc(
          result,
          () => fail('a failed start was checked for readiness'),
        ).then((value) => ready = value),
      );
      await tester.pump();
      expect(ready, isFalse, reason: result.name);
    }
  });

  testWidgets('an engine already serving RPC is ready without a timer', (
    tester,
  ) async {
    for (final result in _starting) {
      bool? ready;
      unawaited(
        KdfOperationsNativeLibrary.waitForNativeRpc(
          result,
          () => MainStatus.rpcIsUp,
        ).then((value) => ready = value),
      );
      await tester.pump();
      expect(ready, isTrue, reason: result.name);
    }
  });

  testWidgets('a starting engine is ready at the next check, 50 ms later', (
    tester,
  ) async {
    for (final result in _starting) {
      var checks = 0;
      final ready = KdfOperationsNativeLibrary.waitForNativeRpc(
        result,
        () => ++checks == 1 ? MainStatus.noRpc : MainStatus.rpcIsUp,
      );
      expect(checks, 1, reason: 'the first check runs at once');
      await tester.pump(const Duration(milliseconds: 49));
      expect(checks, 1);
      await tester.pump(const Duration(milliseconds: 1));
      expect(checks, 2);
      expect(await ready, isTrue);
    }
  });

  testWidgets('checks every 50 ms for a second, then every 250 ms, for 10 s', (
    tester,
  ) async {
    final start = tester.binding.clock.now();
    final checkedAtMs = <int>[];
    bool? ready;
    unawaited(
      KdfOperationsNativeLibrary.waitForNativeRpc(KdfStartupResult.ok, () {
        checkedAtMs.add(
          tester.binding.clock.now().difference(start).inMilliseconds,
        );
        return MainStatus.noRpc;
      }).then((value) => ready = value),
    );

    await tester.pump(const Duration(milliseconds: 9999));
    expect(ready, isNull);
    await tester.pump(const Duration(milliseconds: 1));
    expect(ready, isFalse);
    expect(checkedAtMs, [
      for (var ms = 0; ms <= 1000; ms += 50) ms,
      for (var ms = 1250; ms <= 10000; ms += 250) ms,
    ]);
  });

  testWidgets('a listener that comes up at the 10 s deadline is in time', (
    tester,
  ) async {
    final deadline = tester.binding.clock.now().add(
      const Duration(seconds: 10),
    );
    bool? ready;
    unawaited(
      KdfOperationsNativeLibrary.waitForNativeRpc(
        KdfStartupResult.ok,
        () => tester.binding.clock.now().isBefore(deadline)
            ? MainStatus.noRpc
            : MainStatus.rpcIsUp,
      ).then((value) => ready = value),
    );

    await tester.pump(const Duration(milliseconds: 9999));
    expect(ready, isNull);
    await tester.pump(const Duration(milliseconds: 1));
    expect(ready, isTrue);
  });
}

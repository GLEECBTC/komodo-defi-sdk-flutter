// Dart finds KDF's functions by name at run time. On iOS that only works if
// they are still exported once an app is archived, and archiving strips the
// exports of the app executable. These tests pin the two package settings that
// keep them exported. Building and archiving an app is the full proof.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _bindings =
    'lib/src/native/komodo_defi_framework_bindings_generated.dart';
const _retainSource =
    'ios/komodo_defi_framework/Sources/komodo_defi_framework/'
    'retain_kdf_exports.c';
const _manifest = 'ios/komodo_defi_framework/Package.swift';

/// The names the generated bindings look up; they hold no other strings.
Set<String> _lookedUp() => {
  for (final match in RegExp(
    "'([A-Za-z_][A-Za-z0-9_]*)'",
  ).allMatches(File(_bindings).readAsStringSync()))
    match[1]!,
};

/// The functions the iOS package references so that the linker keeps them.
Set<String> _retainedFunctions() {
  final source = File(_retainSource).readAsStringSync();
  final list = RegExp(r'kdf_exports\s*=\s*\{([^}]*)\}').firstMatch(source);
  expect(list, isNotNull, reason: _retainSource);
  return {
    for (final name in list![1]!.split(','))
      if (name.trim().isNotEmpty) name.trim(),
  };
}

void main() {
  test('the iOS package retains every function Dart looks up', () {
    final lookedUp = _lookedUp();
    expect(lookedUp, containsAll(['mm2_main', 'mm2_main_status', 'mm2_stop']));
    expect(_retainedFunctions(), lookedUp);
  });

  test('the iOS package links KDF into a dynamic framework', () {
    final manifest = File(_manifest).readAsStringSync();
    final products = RegExp(r'\.library\(([^)]*)\)').allMatches(manifest);
    expect(products, hasLength(1), reason: _manifest);
    final product = products.single[1]!;
    expect(product, contains('"komodo-defi-framework"'));
    expect(product, matches(RegExp(r'type:\s*\.dynamic\b')));
  });
}

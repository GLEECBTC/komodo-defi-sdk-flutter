import 'dart:io';

import 'package:komodo_wallet_build_transformer/apple_kdf_package.dart';
import 'package:komodo_wallet_build_transformer/src/util/cli_util.dart';
import 'package:komodo_wallet_build_transformer/src/util/logging.dart';

Future<void> main(List<String> arguments) async {
  if (arguments.length != 1 || !['ios', 'macos'].contains(arguments.single)) {
    stderr.writeln(
      'Usage: dart run komodo_defi_framework:prepare_apple_kdf <ios|macos>',
    );
    exitCode = 64;
    return;
  }
  configureLogToConsole('info');
  final framework = getDependencyDirectory(
    Directory.current.absolute,
    'komodo_defi_framework',
  );
  if (framework == null) {
    stderr.writeln('Framework package is unavailable. Run flutter pub get.');
    exitCode = 1;
    return;
  }
  await prepareAppleKdfPackage(
    platform: arguments.single,
    frameworkDirectory: framework,
    githubToken: Platform.environment['GITHUB_API_PUBLIC_READONLY_TOKEN'],
  );
  stdout.writeln('Prepared the ${arguments.single} KDF Swift package.');
}

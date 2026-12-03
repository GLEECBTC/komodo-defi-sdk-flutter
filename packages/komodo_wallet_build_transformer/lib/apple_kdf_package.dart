import 'dart:convert';
import 'dart:io';

import 'package:komodo_wallet_build_transformer/src/steps/fetch_defi_api_build_step.dart';
import 'package:komodo_wallet_build_transformer/src/steps/models/build_config.dart';
import 'package:path/path.dart' as path;

/// Prepares the local SwiftPM binary target before Xcode resolves packages.
Future<void> prepareAppleKdfPackage({
  required String platform,
  required Directory frameworkDirectory,
  String? githubToken,
}) async {
  final (libraryName, packageName) = switch (platform) {
    'ios' => ('libkdf.a', 'KdfIOS'),
    'macos' => ('libkdflib.dylib', 'KdfMacOS'),
    _ => throw ArgumentError.value(
      platform,
      'platform',
      'Expected ios or macos',
    ),
  };
  if (!Platform.isMacOS) {
    throw StateError('Preparing the $platform Swift package requires Xcode.');
  }
  final manifest = File(
    path.join(frameworkDirectory.path, 'app_build', 'build_config.json'),
  );
  final originalManifest = await manifest.readAsString();
  final config = BuildConfig.fromJson(
    jsonDecode(originalManifest) as Map<String, dynamic>,
  );
  final platformConfig = config.apiConfig.platforms[platform];
  if (platformConfig == null) {
    throw StateError('The pinned manifest does not configure $platform.');
  }
  final package = Directory(
    path.join(frameworkDirectory.path, platform, 'komodo_defi_framework'),
  );
  final destination = Directory(
    path.join(package.path, '$packageName.xcframework'),
  );
  final lock = await File(path.join(package.path, '.kdf-package.lock'))
      .open(mode: FileMode.append);
  try {
    await lock.lock(FileLock.blockingExclusive);
    final fetch = FetchDefiApiStep.withBuildConfig(
      config,
      frameworkDirectory,
      manifest,
      githubToken: githubToken,
    )..selectedPlatform = platform;
    if (config.apiConfig.fetchAtBuildEnabled) {
      await fetch.updatePlatformWithProgress(platform);
    }
    await fetch.verifyExtractedArtifact(platform);
    final libraryPath = path.join(
      resolveApiArtifactDestination(
        trustedRootFolder: frameworkDirectory.path,
        configuredDestinationPath: platformConfig.path,
      ),
      libraryName,
    );
    if (FileSystemEntity.typeSync(libraryPath, followLinks: false) !=
        FileSystemEntityType.file) {
      throw StateError('The pinned $platform archive has no $libraryName.');
    }
    if (platform == 'macos') {
      final macosDirectory = path.join(frameworkDirectory.path, 'macos');
      await _run(
        'ruby',
        [
          path.join(macosDirectory, 'validate_native_library.rb'),
          macosDirectory,
        ],
        environment: {'ARCHS': 'arm64 x86_64'},
      );
    }

    final staging = await package.createTemp('.kdf-package-');
    try {
      final output = path.join(staging.path, '$packageName.xcframework');
      await _run('xcodebuild', [
        '-create-xcframework',
        '-library',
        libraryPath,
        '-output',
        output,
      ]);
      if (await manifest.readAsString() != originalManifest) {
        throw StateError(
          'The KDF manifest changed during SwiftPM preparation.',
        );
      }
      if (destination.existsSync()) {
        await destination.delete(recursive: true);
      }
      await Directory(output).rename(destination.path);
    } finally {
      await staging.delete(recursive: true);
    }
  } finally {
    await lock.close();
  }
}

Future<void> _run(
  String executable,
  List<String> arguments, {
  Map<String, String>? environment,
}) async {
  final result = await Process.run(
    executable,
    arguments,
    environment: environment,
  );
  if (result.exitCode != 0) {
    throw StateError('$executable failed: ${result.stdout}${result.stderr}');
  }
}

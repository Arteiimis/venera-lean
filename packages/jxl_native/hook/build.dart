import 'dart:convert';
import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';
import 'package:hooks/hooks.dart';

/// Registers the vendored libjxl binaries as code assets.
///
/// Nothing is compiled here: the artefacts are pinned upstream binaries whose
/// SHA-256 is recorded in `native/manifest.json`. Targets without an artefact
/// are skipped so that builds for other platforms keep working; the Dart side
/// reports the missing platform on first use instead.
Future<void> main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;

    final target = _target(input.config.code);
    final manifestUri = input.packageRoot.resolve('native/manifest.json');
    output.dependencies.add(manifestUri);

    final manifest =
        jsonDecode(await File.fromUri(manifestUri).readAsString())
            as Map<String, Object?>;
    final artifacts = manifest['artifacts'] as Map<String, Object?>;
    final artifact = artifacts[target] as Map<String, Object?>?;
    if (artifact == null) return;

    for (final entry in artifact['files'] as List<Object?>) {
      final file = entry as Map<String, Object?>;
      final uri = manifestUri.resolve(file['path'] as String);
      final expected = file['sha256'] as String;
      final library = File.fromUri(uri);
      output.dependencies.add(uri);
      final actual = sha256.convert(await library.readAsBytes()).toString();
      if (actual != expected) {
        throw StateError(
          'jxl_native checksum mismatch for ${library.path}: '
          'expected $expected, got $actual',
        );
      }
      output.assets.code.add(
        CodeAsset(
          package: input.packageName,
          name: file['asset'] as String,
          linkMode: DynamicLoadingBundled(),
          file: uri,
        ),
      );
    }
  });
}

String _target(CodeConfig code) {
  final arch = code.targetArchitecture;
  return switch (code.targetOS) {
    OS.windows when arch == Architecture.x64 => 'windows-x64',
    OS.android when arch == Architecture.arm64 => 'android-arm64',
    OS.android when arch == Architecture.arm => 'android-arm',
    OS.android when arch == Architecture.x64 => 'android-x64',
    _ => '${code.targetOS.name}-${arch.name}',
  };
}

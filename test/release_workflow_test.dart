import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

void main() {
  test('Android integration tests use a separate application ID', () {
    final gradle = File('android/app/build.gradle').readAsStringSync();
    expect(gradle, contains('project.findProperty("target")'));
    expect(gradle, contains('flutterTarget.startsWith("integration_test/")'));
    expect(gradle, contains('flutterTarget.contains("/integration_test/")'));
    expect(gradle, contains('project.findProperty("primeIntegrationTest")'));
    expect(gradle, contains('applicationId = integrationTestBuild ?'));
    expect(gradle, contains('namespace = "io.github.arteiimis.venera"'));
    expect(gradle, contains('io.github.arteiimis.venera.integrationtest'));
  });

  test('release APK names belong to this app', () {
    final gradle = File('android/app/build.gradle').readAsStringSync();
    expect(
      gradle,
      contains(
        r'outputFileName = "venera-lean-${variant.versionName}-${abi}.apk"',
      ),
    );
    expect(
      gradle,
      contains(r'outputFileName = "venera-lean-${variant.versionName}.apk"'),
    );
  });

  test('runtime version, changelog and pubspec agree', () {
    final pubspec = loadYaml(File('pubspec.yaml').readAsStringSync());
    final pubspecVersion = (pubspec['version'] as String).split('+').first;
    final appSource = File('lib/foundation/app.dart').readAsStringSync();
    final runtimeVersion = RegExp(
      r'final version = "([^"]+)";',
    ).firstMatch(appSource)!.group(1);

    expect(runtimeVersion, pubspecVersion);

    final changelog = File('CHANGELOG.md').readAsStringSync();
    final heading = RegExp(
      r'^## \[' + RegExp.escape(pubspecVersion) + r'\] - \d{4}-\d{2}-\d{2}$',
      multiLine: true,
    );
    expect(
      heading.hasMatch(changelog),
      isTrue,
      reason: 'the released version needs a dated CHANGELOG section',
    );

    final releaseDocs = Directory('doc')
        .listSync()
        .whereType<File>()
        .map((file) => file.uri.pathSegments.last)
        .where(
          (name) => name.startsWith('release-') && name != 'release-policy.md',
        );
    expect(releaseDocs, isEmpty);

    final aboutSource = File(
      'lib/pages/settings/about.dart',
    ).readAsStringSync();
    expect(aboutSource, contains(r'Text("V${App.version}"'));
  });

  test('release workflow signs, builds both platforms and publishes', () {
    final workflowFile = File('.github/workflows/release.yml');
    expect(workflowFile.existsSync(), isTrue);
    final source = workflowFile.readAsStringSync();
    final workflow = loadYaml(source);
    final jobs = workflow['jobs'] as YamlMap;

    expect(source, contains("tags: ['v*']"));
    expect(jobs.keys, containsAll(['checks', 'android', 'windows', 'publish']));
    for (final secret in [
      'ANDROID_KEYSTORE_BASE64',
      'ANDROID_KEYSTORE_PASSWORD',
      'ANDROID_KEY_ALIAS',
      'ANDROID_KEY_PASSWORD',
    ]) {
      expect(source, contains(secret));
    }
    expect(source, contains('flutter build apk --release'));
    expect(source, isNot(contains('flutter build apk --release --no-pub')));
    expect(source, contains('flutter build windows --release'));
    expect(source, contains('windows/build_installer.ps1'));
    expect(source, contains('choco install innosetup'));
    expect(source, contains('gh release create'));
    expect(source, contains('repos/Arteiimis/scoop-venera/dispatches'));
    expect(source, contains('event_type=venera-release'));
    expect(source, contains('secrets.SCOOP_DISPATCH_TOKEN'));
    expect(source, contains('SHA256SUMS'));
    expect(source, contains('tool/changelog_notes.py'));
    expect(source, isNot(contains('--notes-file doc/release-')));

    final installerScript = File('windows/build.iss').readAsStringSync();
    expect(installerScript, contains('avif_native.dll'));
    expect(
      installerScript,
      contains(
        r'OutputBaseFilename=venera-lean-{#MyAppVersion}-windows-x64-setup',
      ),
    );
    expect(File('windows/build_installer.ps1').existsSync(), isTrue);
    expect(File('windows/ChineseSimplified.isl').existsSync(), isTrue);
    expect(File('windows/build.py').existsSync(), isFalse);

    for (final platform in ['android', 'windows']) {
      expect(
        (jobs[platform] as YamlMap)['needs'],
        isNull,
        reason: 'a platform build must not wait for the checks job',
      );
    }
    expect(
      (jobs['publish'] as YamlMap)['needs'],
      containsAll(['checks', 'android', 'windows']),
    );

    final workflows =
        Directory('.github/workflows')
            .listSync()
            .whereType<File>()
            .map((file) => file.uri.pathSegments.last)
            .toList()
          ..sort();
    expect(workflows, ['ci.yml', 'release.yml']);
    expect(File('tool/check_release_identity.py').existsSync(), isFalse);
    expect(File('alt_store.json').existsSync(), isFalse);
  });

  test('ci workflow only runs the fast checks', () {
    final source = File('.github/workflows/ci.yml').readAsStringSync();
    expect(source, contains('branches: [master]'));
    expect(source, contains('pull_request:'));
    expect(source, contains('workflow_dispatch:'));
    expect(source, contains('flutter analyze --no-pub'));
    expect(
      source,
      contains(
        'flutter test --exclude-tags environment --no-pub -j 4 '
        r'${{ matrix.files }}',
      ),
    );
    expect(source, contains('.dart_tool/hooks_runner'));
    expect(source, contains('build/native_assets'));
    for (final forbidden in ['flutter build', 'gh release create', 'secret']) {
      expect(
        source,
        isNot(contains(forbidden)),
        reason: 'the fast checks must not build, sign or publish',
      );
    }
  });

  test('ci test shards list every test file exactly once', () {
    final workflow = loadYaml(
      File('.github/workflows/ci.yml').readAsStringSync(),
    );
    final matrix = workflow['jobs']['test']['strategy']['matrix'] as YamlMap;
    final listed = <String>[];
    for (final entry in matrix['include'] as YamlList) {
      final files = (entry['files'] as String)
          .split(RegExp(r'\s+'))
          .where((file) => file.isNotEmpty)
          .toList();
      expect(files, isNotEmpty);
      listed.addAll(files);
    }
    final expected =
        Directory('test')
            .listSync()
            .whereType<File>()
            .map((file) => file.uri.pathSegments.last)
            .where((name) => name.endsWith('_test.dart'))
            .map((name) => 'test/$name')
            .toList()
          ..sort();
    expect(listed.toSet().length, listed.length, reason: 'duplicate shard');
    expect(listed..sort(), expected);
  });
}

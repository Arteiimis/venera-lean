import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:venera/utils/tag_icons.dart';
import 'package:venera/utils/tags_translation.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await TagsTranslation.readData();
    await TagIcons.readData();
  });

  Future<Map<String, dynamic>> readJson(String path) async =>
      jsonDecode(await File(path).readAsString()) as Map<String, dynamic>;

  test('bundled tag names carry no markup', () async {
    for (final path in ['assets/tags.json', 'assets/tags_tw.json']) {
      final data = await readJson(path);
      final marked = <String>[];
      for (final entries in data.values) {
        if (entries is! Map) {
          continue;
        }
        for (final name in entries.values) {
          if (name is String && (name.contains('![') || name.contains(']('))) {
            marked.add(name);
          }
        }
      }
      expect(marked, isEmpty, reason: path);
    }
  });

  test('a name marked with an icon in the wiki keeps only its text', () {
    expect(
      TagsTranslation.translationTagWithNamespace('school swimsuit', 'female'),
      '死库水',
    );
    expect(
      TagsTranslation.translationTagWithNamespace('cyclone', 'group'),
      'サイクロン | さいくろん',
    );
  });

  test('every icon belongs to a translated tag', () async {
    final tags = await readJson('assets/tags.json');
    final icons = await readJson('assets/tag_icons.json');
    final files = (icons['icons'] as Map).keys.cast<String>().toSet();
    for (final entry in (icons['tags'] as Map).entries) {
      final namespace = entry.key as String;
      final names = (entry.value as Map).cast<String, String>();
      final translated = (tags[namespace] as Map).cast<String, String>();
      expect(names, isNotEmpty, reason: namespace);
      for (final tag in names.keys) {
        expect(translated.containsKey(tag), isTrue, reason: '$namespace:$tag');
        expect(files.contains(names[tag]), isTrue, reason: names[tag]);
      }
    }
    for (final data in (icons['icons'] as Map).values) {
      expect(base64Decode(data as String), isNotEmpty);
    }
  });

  test('chips get an icon only for the tags that have one', () {
    expect(TagIcons.image('female', 'school swimsuit'), isNotNull);
    expect(TagIcons.imageOfTag('female:school swimsuit'), isNotNull);
    expect(TagIcons.imageOfTag('female:big breasts'), isNull);
    expect(TagIcons.imageOfTag('school swimsuit'), isNull);
  });
}

import 'package:flutter/foundation.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';

abstract final class ChapterVisibility {
  @visibleForTesting
  static int debugFlatCalls = 0;

  @visibleForTesting
  static int debugGroupedCalls = 0;

  static final _whitespace = RegExp(r'\s+');

  static String _normalize(String value) =>
      value.trim().toLowerCase().replaceAll(_whitespace, ' ');

  static bool _isDuplicate(Set<String> seen, String id, String title) {
    return !seen.add('$id\u0000${_normalize(title)}');
  }

  static bool _isVisible(
    Set<String> seen,
    bool hideDuplicates,
    String id,
    String title,
  ) {
    return !hideDuplicates || !_isDuplicate(seen, id, title);
  }

  static List<int> flat(
    ComicChapters chapters, {
    required bool hideDuplicates,
  }) {
    debugFlatCalls++;
    final ids = chapters.ids.toList();
    final titles = chapters.titles.toList();
    final seen = <String>{};
    return [
      for (var i = 0; i < ids.length; i++)
        if (_isVisible(seen, hideDuplicates, ids[i], titles[i])) i,
    ];
  }

  static List<List<int>> grouped(
    ComicChapters chapters, {
    required bool hideDuplicates,
  }) {
    debugGroupedCalls++;
    final seen = <String>{};
    final result = <List<int>>[];
    for (final name in chapters.groups) {
      final group = chapters.getGroup(name);
      final ids = group.keys.toList();
      final titles = group.values.toList();
      result.add([
        for (var i = 0; i < ids.length; i++)
          if (_isVisible(seen, hideDuplicates, ids[i], titles[i])) i,
      ]);
    }
    return result;
  }
}

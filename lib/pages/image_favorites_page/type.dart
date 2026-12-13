import 'package:venera/utils/ext.dart';

enum ImageFavoriteSortType {
  title("Title"),
  timeAsc("Time Asc"),
  timeDesc("Time Desc"),
  maxFavorites("Favorite Num"),
  favoritesCompareComicPages("Favorite Num Compare Comic Pages");

  final String value;

  const ImageFavoriteSortType(this.value);
}

const numFilterList = [0, 1, 2, 5, 10, 20, 50, 100];

class TimeRange {
  final DateTime? end;

  final Duration duration;

  const TimeRange({this.end, required this.duration});

  static const all = TimeRange(end: null, duration: Duration.zero);

  static const lastWeek = TimeRange(end: null, duration: Duration(days: 7));

  static const lastMonth = TimeRange(end: null, duration: Duration(days: 30));

  static const lastHalfYear = TimeRange(
    end: null,
    duration: Duration(days: 180),
  );

  static const lastYear = TimeRange(end: null, duration: Duration(days: 365));

  @override
  String toString() {
    return "${end?.millisecond}:${duration.inMilliseconds}";
  }

  factory TimeRange.fromString(String? str) {
    if (str == null) {
      return TimeRange.all;
    }
    final parts = str.split(":");
    if (parts.length != 2 || !parts[0].isInt || !parts[1].isInt) {
      return TimeRange.all;
    }
    final end = parts[0] == "null"
        ? null
        : DateTime.fromMillisecondsSinceEpoch(int.parse(parts[0]));
    final duration = Duration(milliseconds: int.parse(parts[1]));
    return TimeRange(end: end, duration: duration);
  }

  bool contains(DateTime time) {
    if (end != null && time.isAfter(end!)) {
      return false;
    }
    if (duration == Duration.zero) {
      return true;
    }
    final start = end == null
        ? DateTime.now().subtract(duration)
        : end!.subtract(duration);
    return time.isAfter(start);
  }

  @override
  bool operator ==(Object other) {
    return other is TimeRange && other.end == end && other.duration == duration;
  }

  @override
  int get hashCode => end.hashCode ^ duration.hashCode;

  static const List<TimeRange> values = [
    all,
    lastWeek,
    lastMonth,
    lastHalfYear,
    lastYear,
  ];
}

enum TimeRangeType {
  all("All"),
  lastWeek("Last Week"),
  lastMonth("Last Month"),
  lastHalfYear("Last Half Year"),
  lastYear("Last Year"),
  custom("Custom");

  final String value;

  const TimeRangeType(this.value);
}

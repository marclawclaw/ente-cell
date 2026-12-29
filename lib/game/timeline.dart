/// How the faces without a name have become fewer, day by day.
library;

import 'dart:math';

import 'score.dart';

/// What one day did to the faces that still need a name.
class TimelineDay {
  const TimelineDay(
    this.day, {
    this.named = 0,
    this.newPeople = 0,
    this.ignored = 0,
    this.before,
    this.left,
  });

  factory TimelineDay.fromJson(Map<String, dynamic> json) => TimelineDay(
    DateTime.parse('${json['day']}T00:00:00Z'),
    named: json['named'] as int,
    newPeople: json['newPeople'] as int,
    ignored: json['ignored'] as int,
    before: json['before'] as int?,
    left: json['left'] as int?,
  );

  /// The date where the player was, as midnight UTC: every day is as long as the
  /// next, whatever the clocks do.
  final DateTime day;

  /// Faces given to a person, and faces ignored, by this app.
  final int named, newPeople, ignored;

  /// The first count of all. Only the day on which counting began has it.
  final int? before;

  /// How many faces had no name at the end of the day, if they were counted.
  final int? left;

  bool get sortedAny => named > 0 || ignored > 0;

  Map<String, dynamic> toJson() => {
    'day': day.toIso8601String().substring(0, 10),
    'named': named,
    'newPeople': newPeople,
    'ignored': ignored,
    'before': ?before,
    'left': ?left,
  };
}

/// Holds only days on which something changed.
class Timeline {
  const Timeline(this.days);

  /// What is known from before there was a timeline. How many faces were left
  /// then is not.
  factory Timeline.ofScores(Iterable<Score> scores) =>
      scores.fold(const Timeline([]), (timeline, score) {
        final at = score.at;
        if (at == null || score.facesSorted + score.facesIgnored == 0) {
          return timeline;
        }
        return timeline.withSorted(
          at,
          named: score.facesSorted,
          newPeople: score.newPeople,
          ignored: score.facesIgnored,
        );
      });

  /// Oldest first.
  final List<TimelineDay> days;

  static DateTime dayOf(DateTime at) => DateTime.utc(at.year, at.month, at.day);

  int get named => days.fold(0, (sum, day) => sum + day.named);
  int get newPeople => days.fold(0, (sum, day) => sum + day.newPeople);
  int get ignored => days.fold(0, (sum, day) => sum + day.ignored);

  /// The days with a count, which is what a chart can show.
  List<TimelineDay> get counted => [
    for (final day in days)
      if (day.left != null) day,
  ];

  /// How many faces have no name now, if they were ever counted.
  int? get left => counted.lastOrNull?.left;

  Timeline withSorted(
    DateTime at, {
    int named = 0,
    int newPeople = 0,
    int ignored = 0,
  }) {
    final old = _on(at);
    return _with(
      TimelineDay(
        old.day,
        named: old.named + named,
        newPeople: old.newPeople + newPeople,
        ignored: old.ignored + ignored,
        before: old.before,
        left: old.left,
      ),
    );
  }

  /// The last count of a day is the one that stays.
  Timeline withLeft(DateTime at, int left) {
    final old = _on(at);
    if (!days.contains(old) && left == this.left) return this;
    return _with(
      TimelineDay(
        old.day,
        named: old.named,
        newPeople: old.newPeople,
        ignored: old.ignored,
        before: old.before ?? (this.left == null ? left : null),
        left: left,
      ),
    );
  }

  TimelineDay _on(DateTime at) {
    final day = dayOf(at);
    return days.firstWhere(
      (one) => one.day == day,
      orElse: () => TimelineDay(day),
    );
  }

  Timeline _with(TimelineDay changed) => Timeline(
    [
      for (final day in days)
        if (day.day != changed.day) day,
      changed,
    ]..sort((a, b) => a.day.compareTo(b.day)),
  );
}

/// Round numbers for the side of a chart, from the lowest to the highest line.
/// It starts at 0 unless the values are all far from it, as small steps in a
/// big library would not be seen otherwise.
List<int> axisFor(Iterable<int> values) {
  final highest = values.reduce(max);
  var lowest = values.reduce(min);
  if (lowest * 2 < highest || highest < 5) lowest = 0;
  final span = max(1, highest - lowest);
  var step = 1;
  for (var ten = 1; span > step * 4; ten *= 10) {
    step = [
      ten,
      ten * 2,
      ten * 5,
      ten * 10,
    ].firstWhere((step) => span <= step * 4, orElse: () => ten * 10);
  }
  final first = lowest ~/ step * step;
  return [
    for (var at = first; at < max(highest, first + 1) + step; at += step) at,
  ];
}

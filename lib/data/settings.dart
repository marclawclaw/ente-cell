import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../game/clock.dart';
import '../game/leaderboard.dart';
import '../game/score.dart';
import '../game/timeline.dart';
import 'backend.dart';
import 'unsaved.dart';

class GridSize {
  const GridSize(this.columns, this.rows);

  static const standard = GridSize(4, 5);
  static const options = [
    GridSize(2, 3),
    GridSize(3, 4),
    standard,
    GridSize(4, 6),
    GridSize(5, 6),
    GridSize(5, 7),
  ];

  final int columns;
  final int rows;

  int get cells => columns * rows;

  @override
  String toString() => '$columns × $rows';
  @override
  bool operator ==(Object other) =>
      other is GridSize && other.columns == columns && other.rows == rows;
  @override
  int get hashCode => Object.hash(columns, rows);
}

/// Preferences and past scores, kept on this device only.
class Settings extends ChangeNotifier {
  Settings(this._preferences);

  static Future<Settings> load() async =>
      Settings(await SharedPreferences.getInstance());

  static const minPhotosOptions = [1, 2, 5, 10];
  static const cacheOptions = [250, 500, 1000, 2000];
  static const _keptScores = 50;

  final SharedPreferences _preferences;

  GridSize get grid {
    final saved = GridSize(
      _preferences.getInt('columns') ?? GridSize.standard.columns,
      _preferences.getInt('rows') ?? GridSize.standard.rows,
    );
    return GridSize.options.contains(saved) ? saved : GridSize.standard;
  }

  set grid(GridSize value) {
    _preferences.setInt('columns', value.columns);
    _preferences.setInt('rows', value.rows);
    notifyListeners();
  }

  /// Faces seen in fewer pictures than this do not come up in the game.
  int get minPhotos => _preferences.getInt('minPhotos') ?? 1;
  set minPhotos(int value) {
    _preferences.setInt('minPhotos', value);
    notifyListeners();
  }

  /// Whether pictures that are hidden in Ente come up too.
  bool get includeHidden => _preferences.getBool('includeHidden') ?? false;
  set includeHidden(bool value) {
    _preferences.setBool('includeHidden', value);
    notifyListeners();
  }

  int get cacheMegabytes => _preferences.getInt('cacheMegabytes') ?? 500;
  set cacheMegabytes(int value) {
    _preferences.setInt('cacheMegabytes', value);
    notifyListeners();
  }

  /// Newest first.
  List<Score> get scores => [
    for (final text in _preferences.getStringList('scores') ?? const <String>[])
      Score.fromJson(jsonDecode(text) as Map<String, dynamic>),
  ];

  void addScore(Score score) {
    final all = [score, ...scores];
    // The best ones stay, however old.
    final best = {
      for (final length in GameLength.values)
        ...Leaderboard.of(all, length).runs.take(Leaderboard.places),
    };
    _preferences.setStringList('scores', [
      for (final (index, score) in all.indexed)
        if (index < _keptScores || best.contains(score))
          jsonEncode(score.toJson()),
    ]);
    notifyListeners();
  }

  /// Unlike the scores, it forgets nothing. It begins with what they still tell.
  Timeline get timeline => switch (_preferences.getStringList('timeline')) {
    final days? => Timeline([
      for (final text in days)
        TimelineDay.fromJson(jsonDecode(text) as Map<String, dynamic>),
    ]),
    null => Timeline.ofScores(scores),
  };

  void _keepTimeline(Timeline timeline) {
    _preferences.setStringList('timeline', [
      for (final day in timeline.days) jsonEncode(day.toJson()),
    ]);
    notifyListeners();
  }

  /// To be called once for every change to faces that reached Ente.
  void addSorted(Change change, {DateTime? at}) {
    final faces = change.groupIds.length;
    final ignored = change.target is Target_Ignore;
    _keepTimeline(
      timeline.withSorted(
        at ?? DateTime.now(),
        named: ignored ? 0 : faces,
        newPeople: change.target is Target_NewPerson ? 1 : 0,
        ignored: ignored ? faces : 0,
      ),
    );
  }

  /// Notes how many faces have no name now.
  void countLeft(int left, {DateTime? at}) =>
      _keepTimeline(timeline.withLeft(at ?? DateTime.now(), left));

  /// What is left of the last save, in case it was cut short.
  List<Unsaved> get unsaved => [
    for (final text
        in _preferences.getStringList('unsaved') ?? const <String>[])
      ?Unsaved.decode(text),
  ];
  set unsaved(List<Unsaved> value) => value.isEmpty
      ? _preferences.remove('unsaved')
      : _preferences.setStringList('unsaved', [
          for (final one in value) one.encode(),
        ]);

  /// Forgets what belongs to the account.
  void clearAccount() {
    _preferences.remove('scores');
    _preferences.remove('timeline');
    _preferences.remove('unsaved');
    // Whoever logs in next has not asked for it.
    _preferences.remove('includeHidden');
    notifyListeners();
  }
}

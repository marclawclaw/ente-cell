/// Compares games. Runs of different lengths never compete.
library;

import 'clock.dart';
import 'score.dart';

class Leaderboard {
  Leaderboard._(this.length, this.runs);

  /// [scores] come newest first. On a tie the earlier run stays ahead.
  factory Leaderboard.of(Iterable<Score> scores, GameLength length) {
    final runs = [
      for (final score in scores)
        if (score.length == length && score.points > 0) score,
    ].reversed.indexed.toList();
    runs.sort((a, b) {
      final byPoints = b.$2.points.compareTo(a.$2.points);
      return byPoints != 0 ? byPoints : a.$1.compareTo(b.$1);
    });
    return Leaderboard._(length, [for (final (_, run) in runs) run]);
  }

  /// How many of the best runs are kept for good, and shown.
  static const places = 10;

  final GameLength length;

  /// Best first.
  final List<Score> runs;

  Score? get best => runs.firstOrNull;

  /// The place that a new run takes among these, starting at 1.
  int rankOf(Score score) =>
      runs.where((run) => run.points >= score.points).length + 1;

  /// Who was sorted in these runs, those with the most faces first.
  List<ScoredPerson> get people {
    final byPerson = <String, ScoredPerson>{};
    for (final person in runs.expand((run) => run.people)) {
      // Somebody new has no ID yet when the game is scored, so go by name.
      byPerson.update(
        person.name.toLowerCase(),
        (sum) => sum + person,
        ifAbsent: () => person,
      );
    }
    return byPerson.values.toList()..sort(ScoredPerson.mostFacesFirst);
  }
}

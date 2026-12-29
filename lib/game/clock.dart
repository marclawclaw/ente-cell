/// How long a game lasts.
enum GameLength {
  twoMinutes(Duration(minutes: 2), '2 min'),
  fiveMinutes(Duration(minutes: 5), '5 min'),
  unlimited(null, 'No limit');

  const GameLength(this.limit, this.label);

  final Duration? limit;
  final String label;
}

/// Counts playing time. Leaving the app pauses it.
class GameClock {
  GameClock(this.limit, {Stopwatch? stopwatch})
    : _stopwatch = stopwatch ?? Stopwatch();

  final Duration? limit;
  final Stopwatch _stopwatch;

  void start() => _stopwatch.start();
  void pause() => _stopwatch.stop();

  bool get isRunning => _stopwatch.isRunning;
  Duration get played {
    final elapsed = _stopwatch.elapsed;
    final limit = this.limit;
    return limit != null && elapsed > limit ? limit : elapsed;
  }

  Duration? get left => limit == null ? null : limit! - played;
  bool get isOver => limit != null && _stopwatch.elapsed >= limit!;

  /// What the player reads: time left, or time played if there is no limit.
  Duration get shown => left ?? played;
}

String formatClock(Duration time) {
  // Round up, so that a two minute game starts at 2:00 and ends at 0:00.
  final seconds = (time.inMilliseconds / 1000).ceil();
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

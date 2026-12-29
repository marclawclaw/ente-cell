import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/backend.dart';
import '../data/settings.dart';
import '../game/clock.dart';
import '../game/leaderboard.dart';
import '../game/score.dart';
import 'common.dart';
import 'leaderboard_screen.dart';
import 'scoring.dart';

class ScoreScreen extends StatefulWidget {
  const ScoreScreen({
    super.key,
    required this.backend,
    required this.settings,
    required this.score,
    required this.before,
    this.alreadySorted = 0,
    this.favourites = 0,
    this.notSaved = 0,
  });

  final Backend backend;
  final Settings settings;
  final Score score;

  /// The runs of the same length until this one.
  final Leaderboard before;

  /// Changes that another device had made in the meantime.
  final int alreadySorted;

  /// Pictures made favourites, or no longer ones. They earn nothing.
  final int favourites;
  final int notSaved;

  @override
  State<ScoreScreen> createState() => _ScoreScreenState();
}

class _ScoreScreenState extends State<ScoreScreen> {
  Score get score => widget.score;
  late final int _rank = widget.before.rankOf(score);
  late final bool _isBest = score.points > 0 && _rank == 1;
  KnownPeople _known = KnownPeople.none;

  @override
  void initState() {
    super.initState();
    if (_isBest) HapticFeedback.heavyImpact();
    _findPeople().ignore();
  }

  Future<void> _findPeople() async {
    final known = KnownPeople(await widget.backend.people());
    if (mounted) setState(() => _known = known);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final still = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      appBar: AppBar(title: Text('Score, ${score.length.label.toLowerCase()}')),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.all(24),
            children: [
              TweenAnimationBuilder(
                tween: IntTween(begin: 0, end: score.points),
                duration: still
                    ? Duration.zero
                    : const Duration(milliseconds: 1200),
                curve: Curves.easeOutCubic,
                builder: (context, points, _) => Text(
                  formatPoints(points),
                  textAlign: TextAlign.center,
                  style: text.displayLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: _isBest ? gold : null,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Text(
                score.points == 1 ? 'point' : 'points',
                textAlign: TextAlign.center,
                style: text.titleMedium,
              ),
              const SizedBox(height: 16),
              _standing(),
              if (score.people.isNotEmpty) ...[
                const SizedBox(height: 24),
                Text(
                  'In this run',
                  textAlign: TextAlign.center,
                  style: text.titleMedium,
                ),
                const SizedBox(height: 12),
                PeopleStrip(
                  backend: widget.backend,
                  known: _known,
                  people: score.people,
                ),
              ],
              const SizedBox(height: 16),
              _row(
                score.facesSorted == 1 ? 'Face sorted' : 'Faces sorted',
                '${score.facesSorted}',
                '${count(score.peopleSorted, 'person', 'people')}, '
                    '${score.newPeople} new',
              ),
              _row('Pictures', '${score.photosSorted}'),
              _row('Ignored', '${score.facesIgnored}'),
              _row('Merges', '${score.merges}'),
              _row('Skipped', '${score.skipped}'),
              if (widget.favourites > 0)
                _row('Favourites changed', '${widget.favourites}'),
              _row('Time', formatClock(score.played)),
              _row(
                'Accuracy',
                '${(score.accuracy * 100).round()}%',
                '${count(score.corrections, 'correction')} in the review',
              ),
              _note(
                '${Score.pointsPerFace} points for a face, '
                '${Score.pointsPerNew} more for a new person and '
                '${Score.pointsPerIgnored} for a face ignored, times accuracy.',
              ),
              if (widget.alreadySorted > 0)
                _note(
                  '${count(widget.alreadySorted, 'change')} not needed: '
                  'already done on another device.',
                ),
              if (widget.notSaved > 0)
                _note(
                  '${count(widget.notSaved, 'change')} did not reach Ente.',
                ),
            ],
          ),
          if (_isBest) const Positioned.fill(child: Confetti()),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => LeaderboardScreen(
                        backend: widget.backend,
                        scores: widget.settings.scores,
                        length: score.length,
                      ),
                    ),
                  ),
                  child: const Text('Top runs'),
                ),
              ),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// How the run compares with those before it.
  Widget _standing() {
    final best = widget.before.best;
    final (icon, colour, title, detail) = switch (best) {
      _ when score.points == 0 => (
        Icons.sports_score,
        null,
        'No points this time',
        'Naming and ignoring faces earns them.',
      ),
      null => (
        Icons.emoji_events,
        gold,
        'First run on the board!',
        'This is the one to beat.',
      ),
      final best when _isBest => (
        Icons.emoji_events,
        gold,
        'New best run!',
        '${formatPoints(score.points - best.points)} more than your last best.',
      ),
      final best => (
        Icons.leaderboard,
        switch (_rank) {
          2 => silver,
          3 => bronze,
          _ => null,
        },
        'Number $_rank of ${widget.before.runs.length + 1}',
        best.points == score.points
            ? 'As good as your best run!'
            : '${formatPoints(best.points - score.points)} short of your best.',
      ),
    };
    final text = Theme.of(context).textTheme;
    return Card.filled(
      margin: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(icon, size: 36, color: colour),
        title: Text(title, style: text.titleLarge),
        subtitle: Text(detail),
      ),
    );
  }

  Widget _row(String title, String value, [String? detail]) => ListTile(
    title: Text(title),
    subtitle: detail == null ? null : Text(detail),
    trailing: Text(value, style: Theme.of(context).textTheme.titleLarge),
  );

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Text(text, textAlign: TextAlign.center),
  );
}

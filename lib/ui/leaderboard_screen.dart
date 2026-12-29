import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/backend.dart';
import '../game/clock.dart';
import '../game/leaderboard.dart';
import '../game/score.dart';
import 'common.dart';
import 'scoring.dart';

/// The best runs, with a tab for every length of game.
class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({
    super.key,
    required this.backend,
    required this.scores,
    this.length,
  });

  final Backend backend;

  /// Newest first.
  final List<Score> scores;

  /// The tab to open. Otherwise that of the last game.
  final GameLength? length;

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  KnownPeople _known = KnownPeople.none;

  @override
  void initState() {
    super.initState();
    _findPeople().ignore();
  }

  Future<void> _findPeople() async {
    final known = KnownPeople(await widget.backend.people());
    if (mounted) setState(() => _known = known);
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: GameLength.values.length,
    initialIndex:
        (widget.length ??
                widget.scores.firstOrNull?.length ??
                GameLength.twoMinutes)
            .index,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Top runs'),
        bottom: TabBar(
          tabs: [
            for (final length in GameLength.values) Tab(text: length.label),
          ],
        ),
      ),
      body: TabBarView(
        children: [
          for (final length in GameLength.values)
            _board(Leaderboard.of(widget.scores, length)),
        ],
      ),
    ),
  );

  Widget _board(Leaderboard board) {
    final best = board.best;
    if (best == null) {
      return Message(
        icon: Icons.emoji_events_outlined,
        text: switch (board.length) {
          GameLength.unlimited =>
            'No run without a limit yet. The first one takes the top.',
          final length =>
            'No ${length.label} run yet. The first one takes the top.',
        },
      );
    }
    final titles = Theme.of(context).textTheme.titleMedium;
    final others = board.runs.take(Leaderboard.places).skip(1);
    final people = board.people;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _top(best),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text('Chasing the top', style: titles),
          for (final (index, run) in others.indexed) _run(index + 2, run, best),
        ],
        if (people.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text('Your regulars', style: titles),
          for (final person in people.take(5)) _regular(person, people.first),
        ],
      ],
    );
  }

  Widget _top(Score run) {
    final text = Theme.of(context).textTheme;
    return Card.filled(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: gold, width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Icon(Icons.emoji_events, size: 56, color: gold),
            Text(
              formatPoints(run.points),
              style: text.displayMedium?.copyWith(fontWeight: FontWeight.bold),
            ),
            Text(['Top run', ?_date(run)].join(', '), style: text.bodyMedium),
            const SizedBox(height: 16),
            Row(
              children: [
                _figure('${run.facesSorted}', 'faces'),
                _figure('${run.newPeople}', 'new people'),
                _figure('${(run.accuracy * 100).round()}%', 'accurate'),
                _figure(formatClock(run.played), 'played'),
              ],
            ),
            if (run.people.isNotEmpty) ...[
              const SizedBox(height: 20),
              PeopleStrip(
                backend: widget.backend,
                known: _known,
                people: run.people,
                most: 7,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _figure(String value, String what) => Expanded(
    child: Column(
      children: [
        Text(value, style: Theme.of(context).textTheme.titleLarge),
        Text(
          what,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );

  /// A tap shows who was in it.
  Widget _run(int rank, Score run, Score best) {
    final text = Theme.of(context).textTheme;
    final medal = switch (rank) {
      2 => silver,
      3 => bronze,
      _ => null,
    };
    return ExpansionTile(
      key: PageStorageKey('${run.length.name} $rank'),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 16),
      shape: const Border(),
      leading: SizedBox.square(
        dimension: 40,
        child: Center(
          child: medal == null
              ? Text('$rank', style: text.titleLarge)
              : Icon(Icons.workspace_premium, size: 36, color: medal),
        ),
      ),
      title: Text(formatPoints(run.points), style: text.titleLarge),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Text([count(run.facesSorted, 'face'), ?_date(run)].join(', ')),
          LinearProgressIndicator(
            value: run.points / best.points,
            color: medal,
          ),
        ],
      ),
      children: [
        Text(
          '${count(run.newPeople, 'new person', 'new people')}, '
          '${run.facesIgnored} ignored, '
          '${(run.accuracy * 100).round()}% accurate, '
          '${formatClock(run.played)} played',
          textAlign: TextAlign.center,
        ),
        if (run.people.isNotEmpty) ...[
          const SizedBox(height: 12),
          PeopleStrip(
            backend: widget.backend,
            known: _known,
            people: run.people,
            most: 7,
          ),
        ],
      ],
    );
  }

  Widget _regular(ScoredPerson person, ScoredPerson first) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: PersonAvatar(
      backend: widget.backend,
      known: _known,
      person: person,
      size: 40,
    ),
    title: Text(person.name),
    subtitle: LinearProgressIndicator(value: person.faces / first.faces),
    trailing: Text(count(person.faces, 'face')),
  );

  /// Runs from before the board existed have no date.
  static String? _date(Score run) => switch (run.at) {
    final at? => DateFormat('d MMM y').format(at),
    null => null,
  };
}

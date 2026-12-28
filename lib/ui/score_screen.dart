import 'package:material_ui/material_ui.dart';

import '../game/clock.dart';
import '../game/score.dart';
import 'common.dart';

class ScoreScreen extends StatelessWidget {
  const ScoreScreen({
    super.key,
    required this.score,
    this.alreadySorted = 0,
    this.notSaved = 0,
  });

  final Score score;

  /// Changes that another device had made in the meantime.
  final int alreadySorted;
  final int notSaved;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Score')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            '${score.facesSorted}',
            textAlign: TextAlign.center,
            style: text.displayLarge,
          ),
          Text(
            score.facesSorted == 1 ? 'face sorted' : 'faces sorted',
            textAlign: TextAlign.center,
            style: text.titleMedium,
          ),
          const SizedBox(height: 24),
          _row('People', '${score.peopleSorted}', '${score.newPeople} new'),
          _row('Pictures', '${score.photosSorted}'),
          _row('Ignored', '${score.facesIgnored}'),
          _row('Merges', '${score.merges}'),
          _row('Skipped', '${score.skipped}'),
          _row('Time', formatClock(score.played)),
          _row(
            'Accuracy',
            '${(score.accuracy * 100).round()}%',
            '${count(score.corrections, 'correction')} in the review',
          ),
          if (alreadySorted > 0)
            _note(
              '${count(alreadySorted, 'change')} not needed: '
              'already sorted on another device.',
            ),
          if (notSaved > 0)
            _note('${count(notSaved, 'change')} did not reach Ente.'),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ),
      ),
    );
  }

  Widget _row(String title, String value, [String? detail]) => Builder(
    builder: (context) => ListTile(
      title: Text(title),
      subtitle: detail == null ? null : Text(detail),
      trailing: Text(value, style: Theme.of(context).textTheme.titleLarge),
    ),
  );

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Text(text, textAlign: TextAlign.center),
  );
}

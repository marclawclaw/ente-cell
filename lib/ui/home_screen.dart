import 'package:material_ui/material_ui.dart';

import '../data/backend.dart';
import '../data/processing.dart';
import '../data/settings.dart';
import '../game/clock.dart';
import '../game/game.dart';
import '../game/leaderboard.dart';
import '../game/score.dart';
import 'common.dart';
import 'game_screen.dart';
import 'leaderboard_screen.dart';
import 'scoring.dart';
import 'settings_screen.dart';
import 'timeline_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.backend,
    required this.settings,
    required this.onLogout,
  });

  final Backend backend;
  final Settings settings;
  final Future<void> Function() onLogout;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late final Processing _processing = Processing(
    widget.backend,
    widget.settings,
  );
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sync();
  }

  /// Maybe the user has turned the connection on.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _processing.syncFailed &&
        !_processing.isBusy &&
        !_processing.needsConsent &&
        !_starting &&
        (ModalRoute.of(context)?.isCurrent ?? false)) {
      _sync();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _processing.dispose();
    super.dispose();
  }

  Future<void> _sync() => _processing.sync(
    cacheLimitBytes: widget.settings.cacheMegabytes * 1000 * 1000,
  );

  Future<void> _play(GameLength length) async {
    if (_starting) return;
    setState(() => _starting = true);
    try {
      // Every game fetches many pictures, too many to wait for the next sync.
      await widget.backend
          .prunePictures(widget.settings.cacheMegabytes * 1000 * 1000)
          .catchError((_) {});
      final groups = await widget.backend.groups(
        minPhotos: widget.settings.minPhotos,
      );
      if (!mounted) return;
      if (groups.isEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('No faces left to sort.')));
        return;
      }
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => GameScreen(
            backend: widget.backend,
            settings: widget.settings,
            length: length,
            onSaved: _processing.refreshStatus,
            deck: [
              for (final group in groups)
                Face(
                  id: group.id,
                  faces: group.faces.toInt(),
                  photos: group.photos.toInt(),
                ),
            ],
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(describeError(error))));
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_processing, widget.settings]),
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: const Text('Ente Cell'),
        actions: [
          IconButton(
            tooltip: 'Sync',
            onPressed: _processing.isBusy ? null : _sync,
            icon: const Icon(Icons.sync),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => SettingsScreen(
                  settings: widget.settings,
                  processing: _processing,
                  onLogout: widget.onLogout,
                ),
              ),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_processing.needsConsent)
            _consent()
          else ...[
            _playCard(),
            if (widget.settings.scores.isNotEmpty) ...[
              const SizedBox(height: 16),
              _bestRuns(),
            ],
            if (widget.settings.timeline.days.isNotEmpty) ...[
              const SizedBox(height: 16),
              _timeline(),
            ],
            if (!_unread) ...[const SizedBox(height: 16), _faceData()],
          ],
          if (_processing.error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (widget.settings.scores.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('Past games', style: Theme.of(context).textTheme.titleMedium),
            for (final score in widget.settings.scores.take(5)) _past(score),
          ],
        ],
      ),
    ),
  );

  Widget _consent() => _Panel(
    title: 'Turn on face recognition?',
    children: [
      const Text(
        'Face recognition is off for this Ente account. Turning it on lets '
        'your Ente apps, this one included, find faces in your pictures.\n\n'
        'Faces are found on your own devices. The result is end-to-end '
        'encrypted before it is stored with Ente, so that your other devices '
        'can use it. It is personal biometric data: you can turn it off in '
        "the Ente app's settings.",
      ),
      FilledButton(
        onPressed: _processing.isBusy ? null : _processing.giveConsent,
        child: const Text('Turn on'),
      ),
    ],
  );

  /// Nothing can be said about the faces if reading them never got that far.
  bool get _unread =>
      !_processing.isBusy &&
      _processing.syncFailed &&
      _processing.status?.filesWithFaceData == 0;

  Widget _playCard() {
    if (_unread) {
      return _Panel(
        title: 'Your faces are not here yet',
        children: [
          const Text('Reading them from Ente did not finish.'),
          FilledButton(onPressed: _sync, child: const Text('Try again')),
        ],
      );
    }
    final status = _processing.status;
    final canPlay = !_processing.isBusy && !_starting && status != null;
    final least = widget.settings.minPhotos;
    final all = _processing.unsorted;
    // The same choice as the engine makes for a game.
    final dealt = all.where((group) => group.photos.toInt() >= least).length;
    final leftOut = all.length - dealt;
    return _Panel(
      title: status == null
          ? 'Getting ready'
          : '${count(dealt, 'face')} to sort',
      children: [
        Row(
          spacing: 8,
          children: [
            for (final length in GameLength.values)
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                  ),
                  onPressed: canPlay && dealt > 0 ? () => _play(length) : null,
                  child: Text(length.label),
                ),
              ),
          ],
        ),
        if (status != null && leftOut > 0) ...[
          Text(
            '${count(leftOut, 'face is', 'faces are')} left out because '
            '${leftOut == 1 ? 'it appears' : 'they appear'} in '
            '${least == 2 ? 'only one picture' : 'fewer than $least pictures'}.',
          ),
          OutlinedButton(
            onPressed: canPlay ? () => widget.settings.minPhotos = 1 : null,
            child: Text('Include ${leftOut == 1 ? 'it' : 'them'}'),
          ),
        ],
      ],
    );
  }

  Widget _faceData() {
    final status = _processing.status;
    final missing = status?.filesMissingFaceData ?? 0;
    return _Panel(
      title: 'Face recognition',
      children: [
        if (_processing.isBusy) ...[
          Text(_processing.detail.isEmpty ? 'Working' : _processing.detail),
          LinearProgressIndicator(value: _processing.progress),
          if (_processing.activity == Activity.indexing)
            OutlinedButton(
              onPressed: _processing.cancelIndexing,
              child: const Text('Stop'),
            ),
        ] else if (status != null) ...[
          Text(
            '${_scanned(status)} scanned for faces.\n'
            '${count(status.people, 'person', 'people')} named, '
            '${count(status.ignored, 'face')} ignored.'
            '${status.filesFailed > 0 ? '\n${count(status.filesFailed, 'picture')} could not be read.' : ''}',
          ),
          if (missing > 0) ...[
            Text(
              '${count(missing, 'picture')} not scanned yet. The Ente app '
              'can do it, or this device can: it downloads each picture, so '
              'Wi-Fi and a charger help. You can stop at any time.',
            ),
            OutlinedButton(
              onPressed: () async {
                await _processing.index();
                if (_processing.error == null && mounted) await _sync();
              },
              child: const Text('Scan on this device'),
            ),
          ],
        ],
      ],
    );
  }

  static String _scanned(EngineStatus status) {
    final done = status.filesWithFaceData, all = status.files;
    return done >= all && all > 1
        ? 'All $all pictures'
        : '$done of ${count(all, 'picture')}';
  }

  Widget _bestRuns() {
    final text = Theme.of(context).textTheme;
    final scores = widget.settings.scores;
    return Card.filled(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) =>
                LeaderboardScreen(backend: widget.backend, scores: scores),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Row(
                spacing: 8,
                children: [
                  const Icon(Icons.emoji_events, color: gold),
                  Expanded(child: Text('Top runs', style: text.titleLarge)),
                  const Icon(Icons.chevron_right),
                ],
              ),
              Row(
                children: [
                  for (final length in GameLength.values)
                    Expanded(
                      child: Column(
                        children: [
                          Text(switch (Leaderboard.of(scores, length).best) {
                            final best? => formatPoints(best.points),
                            null => '–',
                          }, style: text.titleLarge),
                          Text(length.label, style: text.bodySmall),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _timeline() {
    final timeline = widget.settings.timeline;
    return Card.filled(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: const Icon(Icons.timeline),
        title: Text('Timeline', style: Theme.of(context).textTheme.titleLarge),
        subtitle: Text(
          [
            '${formatPoints(timeline.named)} named',
            if (timeline.left case final left?) '${formatPoints(left)} to go',
          ].join(', '),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => TimelineScreen(timeline: timeline),
          ),
        ),
      ),
    );
  }

  Widget _past(Score score) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(
      '${count(score.facesSorted, 'face')}, '
      '${count(score.peopleSorted, 'person', 'people')}',
    ),
    subtitle: Text(
      '${formatClock(score.played)} played, '
      '${(score.accuracy * 100).round()}% accurate',
    ),
    trailing: Text(
      formatPoints(score.points),
      style: Theme.of(context).textTheme.titleMedium,
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card.filled(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          ...children,
        ],
      ),
    ),
  );
}

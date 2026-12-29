import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/backend.dart';
import '../data/connection.dart';
import '../data/device.dart';
import '../data/preloader.dart';
import '../data/settings.dart';
import '../game/clock.dart';
import '../game/favourites.dart';
import '../game/game.dart';
import '../game/review.dart';
import 'common.dart';
import 'photo_screen.dart';
import 'review_screen.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({
    super.key,
    required this.backend,
    required this.settings,
    required this.length,
    required this.deck,
    this.onSaved,
    this.clock,
  });

  final Backend backend;
  final Settings settings;
  final GameLength length;
  final List<Face> deck;

  /// Called after the review has changed something in Ente.
  final VoidCallback? onSaved;

  /// Tests bring their own.
  final GameClock? clock;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  late final GridSize _grid = widget.settings.grid;
  late final Game _game = Game(deck: widget.deck, cells: _grid.cells);
  final _favourites = Favourites();
  late final GameClock _clock = widget.clock ?? GameClock(widget.length.limit);
  late final Preloader _preloader = Preloader(widget.backend, warm: warmImage);

  /// Cells that are kept ready behind those on the grid.
  static const _readyAhead = 5;

  Timer? _tick;
  bool _started = false, _ready = false;
  final _closed = Completer<void>();
  int _loaded = 0;
  bool _dragging = false;
  bool _over = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Device.keepScreenOn(true);
    _load();
  }

  /// The player starts the game, best once the whole grid can be seen and opened.
  Future<void> _load() async {
    // Lets the first frame come before the work.
    await Future<void>.value();
    // Goes on when the player does something else while waiting.
    final loaded = Future.wait([
      for (final cell in _game.cells)
        if (cell != null)
          _preloader.cell(cell.shown.id).then((_) {
            if (mounted && !_started) setState(() => _loaded++);
          }),
    ]);
    keepFetching(Future.any([loaded, _closed.future])).ignore();
    await loaded;
    if (!mounted) return;
    if (!_started) {
      setState(() => _ready = true);
      _prepareNext();
    }
    // The review shows them. There is time for that until then.
    _preloader.people().ignore();
  }

  void _start() {
    if (_started || !mounted) return;
    setState(() => _started = true);
    _preloader.gameStarted();
    // Otherwise it starts when the player comes back.
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) _clock.start();
    _tick = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (_clock.isOver) {
        _finish();
      } else {
        setState(() {});
      }
    });
    _prepareNext();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _preloader.stop();
    _closed.complete();
    Device.keepScreenOn(false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_over || !_started) return;
    state == AppLifecycleState.resumed ? _clock.start() : _clock.pause();
  }

  /// Fetches the cells that come next, so that they show and open at once. Those
  /// that have left the grid no longer hold them up.
  void _prepareNext() {
    final cells = _game.cells.nonNulls;
    final next = _game.upcoming(_readyAhead);
    _preloader.keepOnly({
      for (final cell in cells) ...cell.ids,
      for (final face in next) face.id,
    });
    for (final face in [for (final cell in cells) cell.shown, ...next]) {
      _preloader.cell(face.id).ignore();
    }
  }

  void _move(bool Function() move) {
    if (_over || !move()) return;
    HapticFeedback.lightImpact();
    setState(() {});
    _prepareNext();
    if (_game.isExhausted) _finish();
  }

  void _finish() {
    if (_over) return;
    _over = true;
    _tick?.cancel();
    _clock.pause();
    final navigator = Navigator.of(context);
    // Whatever is open on top of the game, such as a picture, closes.
    navigator.popUntil((route) => route == ModalRoute.of(context));
    navigator.pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ReviewScreen(
          backend: widget.backend,
          settings: widget.settings,
          review: Review(_game),
          favourites: _favourites..tidy(),
          played: _clock.played,
          length: widget.length,
          onSaved: widget.onSaved,
          sortedAll: _game.isExhausted,
        ),
      ),
    );
  }

  Future<void> _quit() async {
    if (!_started) {
      Navigator.pop(context);
      return;
    }
    if (await confirm(
          context,
          title: 'Finish the game?',
          text: 'You can check everything before it is saved to Ente.',
          yes: 'Finish',
          no: 'Keep playing',
        ) &&
        mounted) {
      _finish();
    }
  }

  void _open(Cell cell) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => PhotoScreen(
        backend: widget.backend,
        groupIds: cell.ids,
        favourites: _favourites,
      ),
    ),
  );

  Widget _loading() {
    final total = _game.cells.nonNulls.length;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          onPressed: _quit,
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: [
              Text(
                _ready ? 'Ready to play' : 'Getting the pictures ready',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              LinearProgressIndicator(value: _ready ? 1 : _loaded / total),
              Text('$_loaded of $total faces'),
              if (_game.remaining > 0)
                Text('${_game.remaining} more come up during the game'),
              // Grey until everything is there, then green.
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(220, 64),
                  textStyle: Theme.of(context).textTheme.titleLarge,
                ),
                onPressed: _ready ? _start : null,
                child: const Text('Start game'),
              ),
              // Keeps its place, so that nothing jumps under the finger.
              Visibility.maintain(
                visible: !_ready,
                child: TextButton(
                  onPressed: _ready ? null : _start,
                  child: const Text('Start without waiting'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final left = _clock.left;
    final hurry = left != null && left < const Duration(seconds: 10);
    final colours = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _quit();
      },
      child: !_started
          ? _loading()
          : Scaffold(
              appBar: AppBar(
                automaticallyImplyLeading: false,
                title: Text(
                  formatClock(_clock.shown),
                  style: TextStyle(
                    color: hurry ? colours.error : null,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                actions: [
                  Text(
                    '${_game.left} left',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Undo',
                    onPressed: _game.canUndo ? () => _move(_game.undo) : null,
                    icon: const Icon(Icons.undo),
                  ),
                  TextButton(onPressed: _quit, child: const Text('Finish')),
                ],
              ),
              body: SafeArea(
                child: Column(
                  children: [
                    Expanded(
                      child: Stack(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(4),
                            child: _cells(),
                          ),
                          if (_dragging) ...[
                            _edge(Alignment.centerLeft, _ignore),
                            _edge(Alignment.centerRight, _skip),
                          ],
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 88,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: _bin(_ignore)),
                          Expanded(child: _bin(_skip)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _cells() => Column(
    children: [
      for (var row = 0; row < _grid.rows; row++)
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var column = 0; column < _grid.columns; column++)
                Expanded(child: _cell(row * _grid.columns + column)),
            ],
          ),
        ),
    ],
  );

  Widget _cell(int index) {
    final cell = _game.cells[index];
    if (cell == null) return SizedBox(key: ValueKey('cell $index'));
    return DragTarget<int>(
      key: ValueKey('cell $index'),
      onWillAcceptWithDetails: (details) => details.data != index,
      onAcceptWithDetails: (details) =>
          _move(() => _game.merge(details.data, index)),
      builder: (context, incoming, _) => LayoutBuilder(
        builder: (context, box) {
          final face = _FaceTile(
            backend: widget.backend,
            preloader: _preloader,
            cell: cell,
            highlighted: incoming.isNotEmpty,
          );
          return Draggable<int>(
            data: index,
            // The finger decides where it is dropped, not the picture's corner.
            dragAnchorStrategy: pointerDragAnchorStrategy,
            feedback: FractionalTranslation(
              translation: const Offset(-0.5, -0.5),
              child: Opacity(
                opacity: 0.85,
                child: SizedBox.fromSize(size: box.biggest, child: face),
              ),
            ),
            childWhenDragging: Opacity(opacity: 0.25, child: face),
            onDragStarted: () => setState(() => _dragging = true),
            onDragEnd: (_) {
              if (mounted) setState(() => _dragging = false);
            },
            child: GestureDetector(onTap: () => _open(cell), child: face),
          );
        },
      ),
    );
  }

  _Bin get _ignore => _Bin(
    label: 'Ignore',
    icon: Icons.visibility_off_outlined,
    count: _game.ignored.length,
    colour: Theme.of(context).colorScheme.errorContainer,
    onColour: Theme.of(context).colorScheme.onErrorContainer,
    drop: _game.ignore,
  );

  _Bin get _skip => _Bin(
    label: 'Skip',
    icon: Icons.redo,
    count: _game.skipped.length,
    colour: Theme.of(context).colorScheme.secondaryContainer,
    onColour: Theme.of(context).colorScheme.onSecondaryContainer,
    drop: _game.skip,
  );

  Widget _bin(_Bin bin) => DragTarget<int>(
    key: ValueKey(bin.label),
    onAcceptWithDetails: (details) => _move(() => bin.drop(details.data)),
    builder: (context, incoming, _) => AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      margin: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: bin.colour,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          width: 3,
          color: incoming.isEmpty ? bin.colour : bin.onColour,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 8,
        children: [
          Icon(bin.icon, color: bin.onColour),
          Text(
            bin.count == 0 ? bin.label : '${bin.label} ${bin.count}',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: bin.onColour),
          ),
        ],
      ),
    ),
  );

  /// The sides of the screen work like the bins of the same side.
  Widget _edge(Alignment side, _Bin bin) => Align(
    alignment: side,
    child: DragTarget<int>(
      key: ValueKey('${bin.label} edge'),
      onAcceptWithDetails: (details) => _move(() => bin.drop(details.data)),
      builder: (context, incoming, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: 28,
        height: double.infinity,
        color: bin.colour.withValues(alpha: incoming.isEmpty ? 0.6 : 1),
        child: Icon(bin.icon, size: 20, color: bin.onColour),
      ),
    ),
  );
}

class _Bin {
  const _Bin({
    required this.label,
    required this.icon,
    required this.count,
    required this.colour,
    required this.onColour,
    required this.drop,
  });

  final String label;
  final IconData icon;
  final int count;
  final Color colour;
  final Color onColour;
  final bool Function(int from) drop;
}

class _FaceTile extends StatelessWidget {
  const _FaceTile({
    required this.backend,
    required this.preloader,
    required this.cell,
    required this.highlighted,
  });

  final Backend backend;
  final Preloader preloader;
  final Cell cell;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final colours = Theme.of(context).colorScheme;
    return Semantics(
      label:
          'Face in ${count(cell.photos, 'picture')}'
          '${cell.isMerged ? ', ${cell.faces.length} merged' : ''}',
      button: true,
      excludeSemantics: true,
      child: Container(
        margin: const EdgeInsets.all(3),
        clipBehavior: Clip.antiAlias,
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: highlighted || cell.isMerged
              ? Border.all(width: highlighted ? 5 : 2.5, color: colours.primary)
              : null,
        ),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12)),
        child: Stack(
          fit: StackFit.expand,
          children: [
            FetchedImage(
              id: cell.shown.id,
              fetch: () => preloader.face(cell.shown.id),
              fetchQuick: () => backend.quickGroupFace(cell.shown.id),
            ),
            if (cell.isMerged)
              Positioned(
                top: 6,
                right: 6,
                child: _Badge(
                  icon: Icons.people_alt,
                  text: '${cell.faces.length}',
                  colour: colours.primary,
                  onColour: colours.onPrimary,
                ),
              ),
            Positioned(
              left: 6,
              bottom: 6,
              child: _Badge(
                icon: Icons.photo_outlined,
                text: '${cell.photos}',
                colour: Colors.black54,
                onColour: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.icon,
    required this.text,
    required this.colour,
    required this.onColour,
  });

  final IconData icon;
  final String text;
  final Color colour;
  final Color onColour;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(color: colour, shape: const StadiumBorder()),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 3,
        children: [
          Icon(icon, size: 12, color: onColour),
          Text(
            text,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: onColour),
          ),
        ],
      ),
    ),
  );
}

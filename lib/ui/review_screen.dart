import 'package:material_ui/material_ui.dart';

import '../data/backend.dart';
import '../data/connection.dart';
import '../data/device.dart';
import '../data/preloader.dart';
import '../data/settings.dart';
import '../data/unsaved.dart';
import '../game/clock.dart';
import '../game/favourites.dart';
import '../game/leaderboard.dart';
import '../game/review.dart';
import '../game/score.dart';
import 'common.dart';
import 'person_picker.dart';
import 'photo_screen.dart';
import 'score_screen.dart';

/// One write to Ente. The first part is none for a favourite, which has no part in
/// the score.
typedef _Step = (PlannedChange?, Unsaved);

/// Where the game's outcome is checked. Saving it is the only time that this app
/// changes anything in Ente.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({
    super.key,
    required this.backend,
    required this.settings,
    required this.review,
    required this.favourites,
    required this.played,
    required this.length,
    this.onSaved,
    this.sortedAll = false,
  });

  final Backend backend;
  final Settings settings;
  final Review review;
  final Favourites favourites;
  final Duration played;
  final GameLength length;
  final VoidCallback? onSaved;

  /// Whether the game ended because it had no faces left.
  final bool sortedAll;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen>
    with WidgetsBindingObserver {
  Review get review => widget.review;
  Favourites get favourites => widget.favourites;

  late final Preloader _preloader = Preloader(widget.backend, warm: warmImage);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Whatever the game had no time for.
    _preloader.people().ignore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _preloader.stop();
    super.dispose();
  }

  /// Android may have cut off the network while the user was elsewhere.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _offline &&
        !_saving &&
        (ModalRoute.of(context)?.isCurrent ?? false)) {
      _save();
    }
  }

  /// Once saving has begun, what is left to save. Decisions are final then.
  List<_Step>? _pending;
  final List<_Step> _saved = [];
  final Set<_Step> _failed = {};
  int _alreadySorted = 0;
  bool _saving = false, _offline = false;
  String? _error;

  Future<void> _assign(ReviewItem item) async {
    final faces = item.faces.isEmpty ? item.cell.faces : item.faces;
    final people = widget.backend.people(
      like: [for (final face in faces) face.id],
    );
    final choice = await showModalBottomSheet<Decision>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => PersonPicker(
        backend: widget.backend,
        people: people,
        newNames: review.newNames,
      ),
    );
    if (choice != null && mounted) setState(() => item.decision = choice);
  }

  Future<void> _save() async {
    if (_pending == null) {
      final undecided = review.undecided;
      if (undecided > 0 &&
          !await confirm(
            context,
            title: '${count(undecided, 'face')} without a name',
            text: 'They are skipped and will come up again in another game.',
            yes: 'Go on',
            no: 'Go back',
          )) {
        return;
      }
      _pending = _plan();
      _keepEarlier();
      _writeDown();
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    await Device.keepRunning(() async {
      await _savePending();
      if (!_offline || !mounted) return;
      // Often a hiccup, as when coming back to the app.
      await Future<void>.delayed(const Duration(seconds: 3));
      if (mounted) await _savePending();
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (_pending!.isEmpty) _showScore();
  }

  /// What an earlier game could not save yet, and this one does not change.
  List<Unsaved> _earlier = [];

  void _keepEarlier() {
    final starred = {for (final change in favourites.kept) change.fileId};
    final decided = review.decided;
    _earlier = [];
    for (final unsaved in widget.settings.unsaved) {
      switch (unsaved) {
        case UnsavedFavourite(:final fileId):
          if (!starred.contains(fileId)) _earlier.add(unsaved);
        case UnsavedFaces():
          final left = unsaved.without(decided);
          if (left != null && !_joinNamesake(left)) _earlier.add(left);
      }
    }
  }

  /// Somebody new gets the same name again: that is one person, not two.
  bool _joinNamesake(UnsavedFaces earlier) {
    if (earlier.newName == null) return false;
    for (final (i, (planned, unsaved)) in _pending!.indexed) {
      if (unsaved is UnsavedFaces && unsaved.newName == earlier.newName) {
        _pending![i] = (planned, unsaved.also(earlier.change.groupIds));
        return true;
      }
    }
    return false;
  }

  /// If the app is closed now, it saves the rest when it is next opened.
  void _writeDown() => widget.settings.unsaved = [
    for (final (_, unsaved) in _pending!) unsaved,
    ..._earlier,
  ];

  List<_Step> _plan() => [
    for (final change in review.plan())
      (
        change,
        UnsavedFaces(
          Change(
            target: switch (change.decision) {
              AssignNew(:final name) => Target.newPerson(name: name.trim()),
              AssignExisting(:final id) => Target.existingPerson(id: id),
              _ => const Target.ignore(),
            },
            groupIds: change.groupIds,
          ),
        ),
      ),
    for (final change in favourites.kept)
      (null, UnsavedFavourite(change.fileId, change.favourite)),
  ];

  Future<void> _savePending() async {
    _offline = false;
    _error = null;
    for (final change in [..._pending!]) {
      try {
        final applied = await change.$2.save(widget.backend);
        // If the answer to an earlier attempt got lost, that attempt did it.
        if (applied == Applied.saved || _failed.contains(change)) {
          _saved.add(change);
          if (change.$2 case final UnsavedFaces faces) {
            widget.settings.addSorted(faces.change);
          }
        } else {
          _alreadySorted++;
        }
        _pending!.remove(change);
        _writeDown();
      } catch (error) {
        _failed.add(change);
        _error = describeError(error);
        // Without a connection the others would fail as well, only slower.
        if (isOffline(error)) {
          _offline = true;
          break;
        }
      }
      if (!mounted) return;
      setState(() {});
    }
  }

  void _showScore() {
    // Either all is saved, or the player chose to leave the rest.
    widget.settings.unsaved = _earlier;
    final score = Score.of(
      review,
      [for (final (faces, _) in _saved) ?faces],
      widget.played,
      length: widget.length,
      at: DateTime.now(),
    );
    final before = Leaderboard.of(widget.settings.scores, widget.length);
    widget.settings.addScore(score);
    if (_saved.isNotEmpty || _alreadySorted > 0) widget.onSaved?.call();
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ScoreScreen(
          backend: widget.backend,
          settings: widget.settings,
          score: score,
          before: before,
          alreadySorted: _alreadySorted,
          favourites: _saved
              .where((step) => step.$2 is UnsavedFavourite)
              .length,
          notSaved: _pending?.length ?? 0,
        ),
      ),
    );
  }

  Future<void> _leave() async {
    if (_saving) return;
    if (_pending != null) {
      if (await confirm(
            context,
            title: 'Leave the rest?',
            text: '${count(_pending!.length, 'change')} did not reach Ente.',
            yes: 'Leave',
          ) &&
          mounted) {
        _showScore();
      }
      return;
    }
    if (await confirm(
          context,
          title: 'Discard this game?',
          text: 'Nothing is saved to Ente.',
          yes: 'Discard',
          no: 'Keep reviewing',
        ) &&
        mounted) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _leave();
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Review'),
        leading: IconButton(
          tooltip: 'Discard',
          onPressed: _saving ? null : _leave,
          icon: const Icon(Icons.close),
        ),
      ),
      body: _pending != null ? _progress() : _list(),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saveLabel),
          ),
        ),
      ),
    ),
  );

  String get _saveLabel {
    if (_saving) return 'Saving';
    if (_pending != null) return 'Try again';
    final changes = _plan().length;
    return changes == 0
        ? 'Finish without saving'
        : 'Save ${count(changes, 'change')} to Ente';
  }

  Widget _progress() {
    final total = _pending!.length + _saved.length + _alreadySorted;
    final done = total - _pending!.length;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            Text('$done of $total saved'),
            if (_saving)
              const Text('You can leave the app, but do not swipe it away.'),
            LinearProgressIndicator(value: total == 0 ? 1 : done / total),
            if (_error case final error?)
              Text(
                error,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    );
  }

  Widget _list() {
    final kept = review.kept, parked = review.parked;
    final added = favourites.changes.where((change) => change.favourite);
    final removed = favourites.changes.where((change) => !change.favourite);
    if (kept.isEmpty && parked.isEmpty && added.isEmpty && removed.isEmpty) {
      return const Message(
        icon: Icons.sentiment_satisfied,
        text: 'Nothing to review: every face was skipped.',
      );
    }
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      children: [
        if (widget.sortedAll) _allSorted(),
        if (added.isNotEmpty) ...[_heading('New favourites'), _pictures(added)],
        if (removed.isNotEmpty) ...[
          _heading('No longer favourites'),
          _pictures(removed),
        ],
        if (kept.isNotEmpty) ...[
          _heading('Who are they?'),
          for (final item in kept) _item(item),
        ],
        if (parked.isNotEmpty) ...[
          _heading('To be ignored'),
          for (final item in parked) _item(item),
        ],
      ],
    );
  }

  Widget _allSorted() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
      child: Text(
        widget.settings.minPhotos == 1
            ? 'That was every face without a name.'
            : 'That was every face of this game. The home screen says how many '
                  'others there are.',
      ),
    );
  }

  /// Pictures whose star was changed, to confirm or leave out.
  Widget _pictures(Iterable<FavouriteChange> changes) => SizedBox(
    height: 84,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      children: [
        for (final change in changes)
          _tile(
            key: ValueKey('favourite ${change.fileId}'),
            image: FetchedImage(
              id: 'thumbnail ${change.fileId}',
              fetch: () => widget.backend.thumbnail(change.fileId),
            ),
            open: () => _open(change.groupIds, first: change.fileId),
            leftOut: !change.kept,
            tooltip: change.kept ? 'Leave as it was' : 'Put back',
            onToggle: () => change.kept = !change.kept,
          ),
      ],
    ),
  );

  Future<void> _open(List<String> groupIds, {int? first}) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PhotoScreen(
          backend: widget.backend,
          groupIds: groupIds,
          favourites: favourites,
          first: first,
        ),
      ),
    );
    // Favourites can change there too.
    if (mounted) setState(() {});
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _item(ReviewItem item) {
    final colours = Theme.of(context).colorScheme;
    final (label, icon) = switch (item.decision) {
      Undecided() => ('No name yet', Icons.help_outline),
      AssignNew(:final name) => ('$name (new)', Icons.person_add_alt),
      AssignExisting(:final name) => (name, Icons.person_outline),
      IgnoreCell() => ('Ignored', Icons.visibility_off_outlined),
      SkipCell() => ('Skipped', Icons.redo),
    };
    final named = item.decision is AssignNew || item.decision is AssignExisting;
    return Card.outlined(
      key: ValueKey('review ${item.cell.shown.id}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            SizedBox(
              height: 84,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final face in item.cell.faces) _face(item, face.id),
                ],
              ),
            ),
            Row(
              spacing: 8,
              children: [
                Icon(icon, color: named ? colours.primary : colours.outline),
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: () => _assign(item),
                    child: Text(named ? 'Change' : 'Name'),
                  ),
                ),
                _toggle(item, const IgnoreCell(), 'Ignore'),
                _toggle(item, const SkipCell(), 'Skip'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _toggle(ReviewItem item, Decision decision, String label) {
    final selected = item.decision.runtimeType == decision.runtimeType;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(
        () => item.decision = selected ? const Undecided() : decision,
      ),
    );
  }

  Widget _face(ReviewItem item, String id) {
    final removed = item.removed.contains(id);
    return _tile(
      image: FetchedImage(
        id: id,
        fetch: () => widget.backend.groupFace(id),
        fetchQuick: () => widget.backend.quickGroupFace(id),
      ),
      open: () => _open([id]),
      leftOut: removed,
      tooltip: removed ? 'Put back' : 'Not the same person',
      // Only merged faces can turn out not to belong together.
      onToggle: item.cell.isMerged
          ? () => removed ? item.removed.remove(id) : item.removed.add(id)
          : null,
    );
  }

  /// A small picture that opens, and that can be left out if [onToggle] is given.
  Widget _tile({
    Key? key,
    required Widget image,
    required VoidCallback open,
    required bool leftOut,
    required String tooltip,
    required VoidCallback? onToggle,
  }) => Padding(
    key: key,
    padding: const EdgeInsets.only(right: 8),
    child: SizedBox.square(
      dimension: 84,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onTap: open,
            child: Opacity(
              opacity: leftOut ? 0.3 : 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: image,
              ),
            ),
          ),
          if (onToggle != null)
            Align(
              alignment: Alignment.topRight,
              child: IconButton.filledTonal(
                tooltip: tooltip,
                visualDensity: VisualDensity.compact,
                iconSize: 16,
                constraints: const BoxConstraints.tightFor(
                  width: 30,
                  height: 30,
                ),
                padding: EdgeInsets.zero,
                onPressed: () => setState(onToggle),
                icon: Icon(leftOut ? Icons.add : Icons.close),
              ),
            ),
        ],
      ),
    ),
  );
}

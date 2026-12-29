import 'dart:async';
import 'dart:collection';

import 'backend.dart';
import 'connection.dart';

typedef _Job = ({
  /// None for the face of a person, which every game needs in the end.
  String? groupId,
  Future<void> Function() work,

  /// Whether it worked. Not if it failed or was dropped.
  Completer<bool> done,
});

/// Fetches what cells need before they are looked at: the face, and the pictures
/// that a tap opens. Problems are left to whoever shows the picture.
class Preloader {
  Preloader(this.backend, {required this.warm});

  final Backend backend;

  /// Reads a fetched face into memory, so that it shows at once.
  final Future<void> Function(String path) warm;

  /// The engine handles three pictures at once. During the game one place stays
  /// free, for what the player opens.
  static const _beforeGame = 3, _duringGame = 2;

  /// Pictures of a face whose preview is fetched. The first one comes in full.
  static const _previews = 3;

  /// Thumbnails are small, and have places of their own in the engine.
  static const _mostQuick = 4;

  int _limit = _beforeGame;
  int _running = 0, _runningQuick = 0;
  bool _stopped = false;
  final Queue<_Job> _quick = Queue(),
      _faces = Queue(),
      _pictures = Queue(),
      _people = Queue();
  late final _slow = [_faces, _pictures, _people];
  final Map<String, Future<void>> _cells = {};
  final Map<String, Future<bool>> _sharp = {};

  /// Groups whose face was tried and could not be fetched.
  final Set<String> _failed = {};

  /// Completes once the cell of this group is ready, or cannot be. Faces go
  /// before pictures.
  Future<void> cell(String groupId) => _cells.putIfAbsent(groupId, () {
    _failed.remove(groupId);
    return Future.wait([
      _queue(
        _quick,
        groupId,
        () async => warm(await backend.quickGroupFace(groupId)),
      ),
      _sharp[groupId] = _queue(_faces, groupId, () => _loadFace(groupId)),
      _queue(_pictures, groupId, () => _loadPictures(groupId)),
    ]);
  });

  /// The face of a cell on the grid, in its turn. A face that has left the grid
  /// gives up its place: its original can be big, and others would wait for it.
  Future<String> face(String groupId) async {
    // What failed ahead of time may work now that the face is shown.
    if (_failed.contains(groupId)) _cells.remove(groupId);
    cell(groupId).ignore();
    if (await _sharp[groupId]!) return backend.groupFace(groupId);
    _cells.remove(groupId); // To start again when asked again.
    throw StateError('the face was not fetched');
  }

  /// Fetches the faces of people to choose from in the review. Everything else
  /// goes first.
  Future<void> people() async {
    final List<PersonInfo> people;
    try {
      people = await backend.people();
    } catch (_) {
      return; // Reported where somebody is chosen.
    }
    if (_stopped) return;
    await Future.wait([
      for (final person in people)
        _queue(_people, null, () => backend.personFace(person.id)),
    ]);
  }

  void gameStarted() => _limit = _duringGame;

  /// Drops what has not begun yet for any other group.
  void keepOnly(Set<String> groupIds) =>
      _drop((job) => job.groupId != null && !groupIds.contains(job.groupId));

  /// Drops what has not begun yet, for good.
  void stop() {
    _stopped = true;
    _drop((_) => true);
  }

  /// Nobody waits for a dropped cell any longer, but it may be asked for again.
  void _drop(bool Function(_Job job) unwanted) {
    for (final queue in [_quick, ..._slow]) {
      for (final job in queue.where(unwanted).toList()) {
        queue.remove(job);
        _cells.remove(job.groupId);
        job.done.complete(false);
      }
    }
  }

  Future<void> _loadFace(String groupId) async {
    try {
      await warm(await backend.groupFace(groupId));
    } catch (_) {
      _failed.add(groupId);
      rethrow;
    }
  }

  Future<void> _loadPictures(String groupId) async {
    final photos = await backend.groupPhotos([groupId]);
    if (photos.isEmpty) return;
    for (final photo in photos.take(_previews)) {
      try {
        await backend.thumbnail(photo.fileId);
      } catch (error) {
        if (isOffline(error)) rethrow;
        // Some files have none. The others are still worth fetching.
      }
    }
    await backend.photo(photos.first.fileId);
  }

  Future<bool> _queue(
    Queue<_Job> queue,
    String? groupId,
    Future<void> Function() work,
  ) {
    final job = (groupId: groupId, work: work, done: Completer<bool>());
    queue.add(job);
    _next();
    return job.done.future;
  }

  Future<void> _run(_Job job) async {
    var worked = false;
    try {
      await job.work();
      worked = true;
    } catch (error) {
      // Shown, or tried again, where the picture is needed. Without a connection
      // the others would fail as well, only slower.
      if (isOffline(error)) _drop((_) => true);
    }
    job.done.complete(worked);
  }

  void _next() {
    while (_runningQuick < _mostQuick && _quick.isNotEmpty) {
      _runningQuick++;
      _run(_quick.removeFirst()).whenComplete(() {
        _runningQuick--;
        _next();
      });
    }
    while (_running < _limit) {
      final queue = _slow.where((queue) => queue.isNotEmpty).firstOrNull;
      if (queue == null) return;
      final job = queue.removeFirst();
      _running++;
      _run(job).whenComplete(() {
        _running--;
        _next();
      });
    }
  }
}

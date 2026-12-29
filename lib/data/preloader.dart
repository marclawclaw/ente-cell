import 'dart:async';
import 'dart:collection';

import 'backend.dart';

typedef _Job = ({
  String groupId,
  Future<void> Function() work,
  Completer<void> done,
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

  int _limit = _beforeGame;
  int _running = 0;
  final Queue<_Job> _faces = Queue(), _pictures = Queue();
  final Map<String, Future<void>> _cells = {};

  /// Completes once the cell of this group is ready, or cannot be. Faces go
  /// before pictures.
  Future<void> cell(String groupId) => _cells.putIfAbsent(
    groupId,
    () => Future.wait([
      _queue(
        _faces,
        groupId,
        () async => warm(await backend.groupFace(groupId)),
      ),
      _queue(_pictures, groupId, () => _loadPictures(groupId)),
    ]),
  );

  void gameStarted() => _limit = _duringGame;

  /// Drops what has not begun yet for any other group.
  void keepOnly(Set<String> groupIds) =>
      _drop((job) => !groupIds.contains(job.groupId));

  /// Drops what has not begun yet.
  void stop() => _drop((_) => true);

  /// Nobody waits for a dropped cell any longer, but it may be asked for again.
  void _drop(bool Function(_Job job) unwanted) {
    for (final queue in [_faces, _pictures]) {
      for (final job in queue.where(unwanted).toList()) {
        queue.remove(job);
        _cells.remove(job.groupId);
        job.done.complete();
      }
    }
  }

  static bool _isOffline(Object error) =>
      error is AppError && error.kind == ErrorKind.offline;

  Future<void> _loadPictures(String groupId) async {
    final photos = await backend.groupPhotos([groupId]);
    if (photos.isEmpty) return;
    for (final photo in photos.take(_previews)) {
      try {
        await backend.thumbnail(photo.fileId);
      } catch (error) {
        if (_isOffline(error)) rethrow;
        // Some files have none. The others are still worth fetching.
      }
    }
    await backend.photo(photos.first.fileId);
  }

  Future<void> _queue(
    Queue<_Job> queue,
    String groupId,
    Future<void> Function() work,
  ) {
    final job = (groupId: groupId, work: work, done: Completer<void>());
    queue.add(job);
    _next();
    return job.done.future;
  }

  Future<void> _run(_Job job) async {
    try {
      await job.work();
    } catch (error) {
      // Shown, or tried again, where the picture is needed. Without a connection
      // the others would fail as well, only slower.
      if (_isOffline(error)) stop();
    }
    job.done.complete();
  }

  void _next() {
    while (_running < _limit && (_faces.isNotEmpty || _pictures.isNotEmpty)) {
      final job = (_faces.isNotEmpty ? _faces : _pictures).removeFirst();
      _running++;
      _run(job).whenComplete(() {
        _running--;
        _next();
      });
    }
  }
}

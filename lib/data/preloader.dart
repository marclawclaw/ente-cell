import 'dart:async';
import 'dart:collection';

import 'backend.dart';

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
  final Queue<Future<void> Function()> _faces = Queue(), _pictures = Queue();
  final Map<String, Future<void>> _cells = {};

  /// Completes once the cell of this group is ready, or cannot be. Faces go
  /// before pictures.
  Future<void> cell(String groupId) => _cells.putIfAbsent(
    groupId,
    () => Future.wait([
      _queue(_faces, () async => warm(await backend.groupFace(groupId))),
      _queue(_pictures, () => _loadPictures(groupId)),
    ]),
  );

  void gameStarted() => _limit = _duringGame;

  /// Drops what has not begun yet.
  void stop() {
    _faces.clear();
    _pictures.clear();
  }

  Future<void> _loadPictures(String groupId) async {
    final photos = await backend.groupPhotos([groupId]);
    if (photos.isEmpty) return;
    for (final photo in photos.take(_previews)) {
      await backend.thumbnail(photo.fileId);
    }
    await backend.photo(photos.first.fileId);
  }

  Future<void> _queue(
    Queue<Future<void> Function()> queue,
    Future<void> Function() work,
  ) {
    final done = Completer<void>();
    queue.add(() async {
      try {
        await work();
      } catch (_) {
        // Shown, or tried again, where the picture is needed.
      }
      done.complete();
    });
    _next();
    return done.future;
  }

  void _next() {
    while (_running < _limit && (_faces.isNotEmpty || _pictures.isNotEmpty)) {
      final work = (_faces.isNotEmpty ? _faces : _pictures).removeFirst();
      _running++;
      work().whenComplete(() {
        _running--;
        _next();
      });
    }
  }
}

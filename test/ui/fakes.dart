import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:people_game/data/account_store.dart';
import 'package:people_game/data/backend.dart';
import 'package:people_game/data/settings.dart';
import 'package:people_game/ui/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

const offline = AppError(kind: ErrorKind.offline, message: 'offline');

/// An Ente account with made-up faces.
class FakeBackend implements Backend {
  FakeBackend({int faces = 30})
    : _groups = [
        for (var i = 0; i < faces; i++)
          FaceGroup(
            id: 'g$i',
            faces: BigInt.from(40 - i),
            photos: BigInt.from(max(2, 40 - i)),
          ),
      ];

  final List<FaceGroup> _groups;
  final List<Change> applied = [];
  final List<String> calls = [];
  bool consented = true;

  /// More faces, each seen in one picture only.
  int singles = 0;

  /// A group whose most likely person is Chen, not Alice.
  String? likeChen;

  /// Faces and pictures that were asked for.
  final Set<String> fetched = {};

  /// Groups whose pictures were asked for.
  final Set<String> listed = {};

  /// Whether the small downloads work.
  bool quickFaces = true;

  /// Holds back every face until it completes.
  Completer<void>? faceGate;

  /// Errors for the next calls of [groupFace], in order.
  final List<AppError> faceErrors = [];

  /// Holds back every full picture until it completes.
  Completer<void>? photoGate;

  /// Files whose preview cannot be fetched.
  final Set<int> withoutThumbnail = {};

  int filesWithFaceData = 4088;

  /// Errors for the next calls of [sync], in order.
  final List<AppError> syncErrors = [];

  /// Holds back [index] until it completes.
  Completer<void>? indexGate;

  /// Errors for the next calls of [apply], in order; null means success.
  final List<Object?> applyErrors = [];
  Applied applyResult = Applied.saved;

  /// The favourites in Ente.
  final Set<int> favourites = {2};
  final List<(int, bool)> favouriteCalls = [];

  /// Pictures that somebody else shared.
  final Set<int> shared = {};
  final Set<int> hidden = {};
  bool includesHidden = false;

  @override
  String get email => 'player@example.org';
  @override
  void includeHidden(bool include) => includesHidden = include;
  @override
  Future<bool> consent() async => consented;
  @override
  Future<void> giveConsent() async => consented = true;
  @override
  Stream<SyncEvent> sync() async* {
    calls.add('sync');
    if (!consented) {
      yield const SyncEvent.failed(
        error: AppError(kind: ErrorKind.consentRequired, message: ''),
      );
      return;
    }
    yield const SyncEvent.progress(stage: SyncStage.albums, done: 1, total: 2);
    if (syncErrors.isNotEmpty) {
      yield SyncEvent.failed(error: syncErrors.removeAt(0));
      return;
    }
    yield const SyncEvent.done();
  }

  @override
  Stream<IndexEvent> index() async* {
    calls.add('index');
    yield const IndexEvent.files(done: 1, total: 3);
    try {
      await indexGate?.future;
    } on AppError catch (error) {
      yield IndexEvent.failed(error: error);
      return;
    }
    yield const IndexEvent.done(processed: 3);
  }

  @override
  void cancelIndexing() => calls.add('cancel');
  @override
  Future<EngineStatus> status() async => EngineStatus(
    files: 4210,
    filesWithFaceData: filesWithFaceData,
    filesMissingFaceData: 122,
    filesToDownload: 0,
    filesFailed: 0,
    unsortedGroups: _groups.length - applied.length,
    people: 3,
    ignored: 7,
    modelsReady: false,
    pictureCacheBytes: BigInt.from(182000000),
    faceDataBytes: BigInt.from(34000000),
    modelBytes: BigInt.zero,
  );
  @override
  Future<List<FaceGroup>> groups({required int minPhotos}) async {
    final sorted = {for (final change in applied) ...change.groupIds};
    return [
      for (final group in _groups)
        if (!sorted.contains(group.id) && group.photos.toInt() >= minPhotos)
          group,
      for (var i = 0; i < singles; i++)
        if (!sorted.contains('single $i') && minPhotos == 1)
          FaceGroup(id: 'single $i', faces: BigInt.one, photos: BigInt.one),
    ];
  }

  @override
  Future<List<PersonInfo>> people({List<String> like = const []}) async {
    final people = [
      for (final (id, name) in [
        ('p1', 'Alice'),
        ('p2', 'Bruno'),
        ('p3', 'Chen'),
      ])
        PersonInfo(id: id, name: name, photos: BigInt.from(12)),
    ];
    // Somebody looks like Chen.
    return like.contains(likeChen) ? people.reversed.toList() : people;
  }

  @override
  Future<String> groupFace(String groupId) {
    fetched.add(groupId);
    if (faceErrors.isNotEmpty) return Future.error(faceErrors.removeAt(0));
    return faceGate?.future.then((_) => groupId) ?? SynchronousFuture(groupId);
  }

  @override
  Future<String> quickGroupFace(String groupId) =>
      quickFaces ? SynchronousFuture('quick $groupId') : Future.error(offline);

  @override
  Future<String> personFace(String personId) {
    fetched.add(personId);
    return SynchronousFuture(personId);
  }

  @override
  Future<String> thumbnail(int fileId) => withoutThumbnail.contains(fileId)
      ? Future.error(const AppError(kind: ErrorKind.other, message: ''))
      : SynchronousFuture('photo $fileId');
  @override
  Future<String> photo(int fileId) {
    fetched.add('photo $fileId');
    return photoGate?.future.then((_) => 'photo $fileId') ??
        SynchronousFuture('photo $fileId');
  }

  @override
  Future<List<Photo>> groupPhotos(List<String> groupIds) async {
    listed.addAll(groupIds);
    return _photos(groupIds);
  }

  List<Photo> _photos(List<String> groupIds) => [
    for (var i = 0; i < 3; i++)
      Photo(
        fileId: i,
        name: 'IMG_000$i.jpg',
        kind: MediaKind.image,
        takenAtMicros: DateTime(2024, 5, 1 + i, 14, 30).microsecondsSinceEpoch,
        caption: null,
        albums: const ['Holidays', 'Family'],
        faces: [
          for (var g = 0; g < groupIds.length; g++)
            FaceBounds(x: 0.2 + g * 0.35, y: 0.3, width: 0.15, height: 0.2),
        ],
        owned: !shared.contains(i),
        favourite: favourites.contains(i),
        hidden: hidden.contains(i),
      ),
  ];
  @override
  Future<Applied> apply(Change change) async {
    final error = applyErrors.isEmpty ? null : applyErrors.removeAt(0);
    if (error != null) throw error;
    applied.add(change);
    return applyResult;
  }

  @override
  Future<Applied> setFavourite(int fileId, bool favourite) async {
    final error = applyErrors.isEmpty ? null : applyErrors.removeAt(0);
    if (error != null) throw error;
    favouriteCalls.add((fileId, favourite));
    favourite ? favourites.add(fileId) : favourites.remove(fileId);
    return applyResult;
  }

  @override
  Future<void> prunePictures(int limitBytes) async => calls.add('prune');
  @override
  Future<void> clearPictures() async => calls.add('clear');
  @override
  Future<void> regroup() async => calls.add('regroup');
  @override
  Future<void> resetFaceData() async => calls.add('reset');
  @override
  Future<void> deleteModels() async => calls.add('models');
  @override
  Future<void> logout() async => calls.add('logout');
}

class FakeStore implements AccountStore {
  FakeStore(this.backend, {this.loggedIn = true});

  final Backend backend;
  bool loggedIn;

  /// Whether the saved login cannot be read.
  bool broken = false;
  String? account;

  @override
  Future<Backend?> restore() async {
    if (broken) throw Exception('unreadable');
    return loggedIn ? backend : null;
  }

  @override
  Future<Backend> save(String account) async {
    this.account = account;
    loggedIn = true;
    return backend;
  }

  @override
  Future<void> forget() async => loggedIn = false;
  @override
  Future<void> reset() async => loggedIn = broken = false;
}

Future<Settings> fakeSettings([Map<String, Object> values = const {}]) async {
  SharedPreferences.setMockInitialValues(values);
  return Settings(await SharedPreferences.getInstance());
}

/// Draws a cartoon face, or a landscape with two of them, instead of a file.
void useDrawnPictures() => imageFrom = _Drawn.new;

class _Drawn extends ImageProvider<_Drawn> {
  _Drawn(this.path);

  final String path;

  @override
  Future<_Drawn> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Drawn key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(
        SynchronousFuture(ImageInfo(image: _draw())),
      );

  @override
  bool operator ==(Object other) => other is _Drawn && other.path == path;
  @override
  int get hashCode => path.hashCode;
  @override
  String toString() => "Drawn('$path')";

  ui.Image _draw() {
    final photo = path.startsWith('photo');
    final size = photo ? const Size(800, 600) : const Size(200, 200);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final hue = (path.codeUnits.fold(7, (a, b) => a * 31 + b) % 360).toDouble();
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = HSLColor.fromAHSL(1, hue, 0.45, 0.65).toColor(),
    );
    void face(Rect box) {
      canvas.drawOval(
        box,
        Paint()
          ..color = HSLColor.fromAHSL(1, 28, 0.5, 0.35 + hue / 900).toColor(),
      );
      final ink = Paint()..color = Colors.black87;
      for (final x in [0.32, 0.68]) {
        canvas.drawCircle(
          box.topLeft + Offset(box.width * x, box.height * 0.42),
          box.width * 0.06,
          ink,
        );
      }
      canvas.drawArc(
        Rect.fromCenter(
          center: box.topLeft + Offset(box.width / 2, box.height * 0.62),
          width: box.width * 0.4,
          height: box.height * 0.25,
        ),
        0.3,
        2.5,
        false,
        ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = box.width * 0.05,
      );
    }

    if (photo) {
      canvas.drawRect(
        const Rect.fromLTWH(0, 380, 800, 220),
        Paint()..color = const Color(0xFF6B8E4E),
      );
      face(const Rect.fromLTWH(160, 180, 120, 120));
      face(const Rect.fromLTWH(440, 180, 120, 120));
    } else {
      face(const Rect.fromLTWH(35, 25, 130, 155));
    }
    return recorder.endRecording().toImageSync(
      size.width.toInt(),
      size.height.toInt(),
    );
  }
}

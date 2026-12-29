import '../src/rust/api/engine.dart';
import '../src/rust/engine.dart';
import '../src/rust/error.dart';

export '../src/rust/api/engine.dart' hide GameEngine;
export '../src/rust/engine.dart';
export '../src/rust/error.dart';
export '../src/rust/library.dart';

/// What the screens need from the Rust side. Tests put a fake in its place.
abstract class Backend {
  String get email;
  Future<bool> consent();
  Future<void> giveConsent();
  Stream<SyncEvent> sync();
  Stream<IndexEvent> index();
  void cancelIndexing();
  Future<EngineStatus> status();

  /// In the order to sort them. Those that look like somebody with a name are
  /// always among them, however few pictures they are in.
  Future<List<FaceGroup>> groups({required int minPhotos});

  /// Those who look most like the faces of these groups come first, then those
  /// in most pictures.
  Future<List<PersonInfo>> people({List<String> like = const []});

  /// The face of a group from a small download: there soon, but maybe blurry.
  Future<String> quickGroupFace(String groupId);

  /// These four give the path of a JPEG on this device.
  Future<String> groupFace(String groupId);
  Future<String> personFace(String personId);
  Future<String> thumbnail(int fileId);
  Future<String> photo(int fileId);

  Future<List<Photo>> groupPhotos(List<String> groupIds);
  Future<Applied> apply(Change change);
  Future<void> prunePictures(int limitBytes);
  Future<void> clearPictures();
  Future<void> regroup();
  Future<void> resetFaceData();
  Future<void> deleteModels();
  Future<void> logout();
}

class RustBackend implements Backend {
  RustBackend(this._engine);

  final GameEngine _engine;
  final Map<String, Future<String>> _fetching = {};

  /// A picture asked for again while it is on its way is not fetched twice.
  Future<String> _once(String what, Future<String> Function() fetch) =>
      _fetching.putIfAbsent(
        what,
        () => fetch().whenComplete(() {
          _fetching.remove(what);
        }),
      );

  @override
  String get email => _engine.email();
  @override
  Future<bool> consent() => _engine.consent();
  @override
  Future<void> giveConsent() => _engine.giveConsent();
  @override
  Stream<SyncEvent> sync() => _engine.sync_();
  @override
  Stream<IndexEvent> index() => _engine.index();
  @override
  void cancelIndexing() => _engine.cancelIndexing();
  @override
  Future<EngineStatus> status() => _engine.status();
  @override
  Future<List<FaceGroup>> groups({required int minPhotos}) =>
      _engine.groups(minPhotos: minPhotos);
  @override
  Future<List<PersonInfo>> people({List<String> like = const []}) =>
      _engine.people(likeGroupIds: like);
  @override
  Future<String> groupFace(String groupId) => _once(
    'face $groupId',
    () => _engine.groupFace(groupId: groupId, quick: false),
  );
  @override
  Future<String> quickGroupFace(String groupId) => _once(
    'quick face $groupId',
    () => _engine.groupFace(groupId: groupId, quick: true),
  );
  @override
  Future<String> personFace(String personId) =>
      _once('person $personId', () => _engine.personFace(personId: personId));
  @override
  Future<String> thumbnail(int fileId) =>
      _once('thumbnail $fileId', () => _engine.thumbnail(fileId: fileId));
  @override
  Future<String> photo(int fileId) =>
      _once('photo $fileId', () => _engine.photo(fileId: fileId));
  @override
  Future<List<Photo>> groupPhotos(List<String> groupIds) =>
      _engine.groupPhotos(groupIds: groupIds);
  @override
  Future<Applied> apply(Change change) => _engine.apply(change: change);
  @override
  Future<void> prunePictures(int limitBytes) =>
      _engine.prunePictures(limitBytes: BigInt.from(limitBytes));
  @override
  Future<void> clearPictures() => _engine.clearPictures();
  @override
  Future<void> regroup() => _engine.regroup();
  @override
  Future<void> resetFaceData() => _engine.resetFaceData();
  @override
  Future<void> deleteModels() => _engine.deleteModels();
  @override
  Future<void> logout() => _engine.logout();
}

/// Words for an error that make sense to the player.
String describeError(Object error) {
  if (error is! AppError) return 'Something went wrong: $error';
  return switch (error.kind) {
    ErrorKind.offline => 'Could not reach Ente. Check your connection.',
    ErrorKind.sessionExpired => 'Your login has expired. Log out and in again.',
    ErrorKind.wrongPassword => 'That password is not right.',
    ErrorKind.wrongCode => 'That code is wrong or has expired.',
    ErrorKind.notRegistered => 'There is no Ente account with this email.',
    ErrorKind.consentRequired =>
      'Face recognition is not turned on for this account.',
    ErrorKind.other => error.message,
  };
}

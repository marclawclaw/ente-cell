import 'dart:convert';

import 'backend.dart';

/// Something the player decided on that has not reached Ente yet, written down in
/// case the app is closed before it does.
sealed class Unsaved {
  const Unsaved({this.failures = 0});

  /// How often Ente could be reached but did not take it.
  final int failures;

  static Unsaved? decode(String text) => switch (jsonDecode(text)) {
    {
      'file': final int fileId,
      'favourite': final bool favourite,
      'failures': final int failures,
    } =>
      UnsavedFavourite(fileId, favourite, failures: failures),
    {
      'to': final String to,
      'value': final String value,
      'groups': final List<dynamic> groups,
      'failures': final int failures,
    } =>
      UnsavedFaces(
        Change(
          target: switch (to) {
            'new' => Target.newPerson(name: value),
            'existing' => Target.existingPerson(id: value),
            _ => const Target.ignore(),
          },
          groupIds: groups.cast(),
        ),
        failures: failures,
      ),
    _ => null,
  };

  String encode() => jsonEncode({..._content(), 'failures': failures});

  Future<Applied> save(Backend backend);
  Unsaved failedAgain();
  Map<String, Object> _content();
}

class UnsavedFaces extends Unsaved {
  const UnsavedFaces(this.change, {super.failures});

  final Change change;

  /// What the player calls somebody that Ente does not know yet.
  String? get newName => switch (change.target) {
    Target_NewPerson(:final name) => name.trim().toLowerCase(),
    _ => null,
  };

  /// The same decision for more faces.
  UnsavedFaces also(List<String> groupIds) => UnsavedFaces(
    Change(target: change.target, groupIds: [...change.groupIds, ...groupIds]),
    failures: failures,
  );

  /// What is left without the faces decided on since, if anything.
  UnsavedFaces? without(Set<String> groupIds) {
    final left = [
      for (final id in change.groupIds)
        if (!groupIds.contains(id)) id,
    ];
    return left.isEmpty
        ? null
        : UnsavedFaces(
            Change(target: change.target, groupIds: left),
            failures: failures,
          );
  }

  @override
  Future<Applied> save(Backend backend) => backend.apply(change);
  @override
  Unsaved failedAgain() => UnsavedFaces(change, failures: failures + 1);

  @override
  Map<String, Object> _content() {
    final (to, value) = switch (change.target) {
      Target_NewPerson(:final name) => ('new', name),
      Target_ExistingPerson(:final id) => ('existing', id),
      Target_Ignore() => ('ignore', ''),
    };
    return {'to': to, 'value': value, 'groups': change.groupIds};
  }
}

class UnsavedFavourite extends Unsaved {
  const UnsavedFavourite(this.fileId, this.favourite, {super.failures});

  final int fileId;
  final bool favourite;

  @override
  Future<Applied> save(Backend backend) =>
      backend.setFavourite(fileId, favourite);
  @override
  Unsaved failedAgain() =>
      UnsavedFavourite(fileId, favourite, failures: failures + 1);
  @override
  Map<String, Object> _content() => {'file': fileId, 'favourite': favourite};
}

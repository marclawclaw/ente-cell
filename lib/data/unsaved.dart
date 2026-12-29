import 'dart:convert';

import 'backend.dart';

/// A change the player decided on that has not reached Ente yet, written down in
/// case the app is closed before it does.
class Unsaved {
  const Unsaved(this.change, {this.failures = 0});

  final Change change;

  /// How often Ente could be reached but did not take it.
  final int failures;

  static Unsaved? decode(String text) {
    if (jsonDecode(text) case {
      'to': final String to,
      'value': final String value,
      'groups': final List<dynamic> groups,
      'failures': final int failures,
    }) {
      final target = switch (to) {
        'new' => Target.newPerson(name: value),
        'existing' => Target.existingPerson(id: value),
        _ => const Target.ignore(),
      };
      return Unsaved(
        Change(target: target, groupIds: groups.cast()),
        failures: failures,
      );
    }
    return null;
  }

  String encode() {
    final (to, value) = switch (change.target) {
      Target_NewPerson(:final name) => ('new', name),
      Target_ExistingPerson(:final id) => ('existing', id),
      Target_Ignore() => ('ignore', ''),
    };
    return jsonEncode({
      'to': to,
      'value': value,
      'groups': change.groupIds,
      'failures': failures,
    });
  }
}

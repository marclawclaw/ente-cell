/// A picture that the player made a favourite, or no longer one. Nothing changes in
/// Ente until the review is saved.
class FavouriteChange {
  FavouriteChange({
    required this.fileId,
    required this.favourite,
    required this.groupIds,
  });

  final int fileId;

  /// What it becomes. In Ente it is the opposite so far.
  final bool favourite;

  /// The faces it was opened for, to show it again.
  final List<String> groupIds;

  /// Whether the player still wants it. In the review it can be left out and put
  /// back.
  bool kept = true;
}

/// Everything the player changed about favourites during one game.
class Favourites {
  final Map<int, FavouriteChange> _changes = {};

  List<FavouriteChange> get changes => [..._changes.values];
  List<FavouriteChange> get kept => [
    for (final change in _changes.values)
      if (change.kept) change,
  ];

  bool has(int fileId, {required bool inEnte}) {
    final change = _changes[fileId];
    return change != null && change.kept ? change.favourite : inEnte;
  }

  void toggle(
    int fileId, {
    required bool inEnte,
    required List<String> groupIds,
  }) {
    final change = _changes[fileId];
    if (change != null) {
      change.kept = !change.kept;
    } else {
      _changes[fileId] = FavouriteChange(
        fileId: fileId,
        favourite: !inEnte,
        groupIds: groupIds,
      );
    }
  }

  /// Forgets what was changed back, before the review lists the changes.
  void tidy() => _changes.removeWhere((_, change) => !change.kept);
}

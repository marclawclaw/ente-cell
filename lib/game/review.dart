/// Deciding what to do with the cells once the game is over.
library;

import 'game.dart';

sealed class Decision {
  const Decision();
}

/// Not decided yet. Saved as if it were skipped.
class Undecided extends Decision {
  const Undecided();
}

class AssignNew extends Decision {
  const AssignNew(this.name);
  final String name;

  @override
  bool operator ==(Object other) => other is AssignNew && other.name == name;
  @override
  int get hashCode => name.hashCode;
}

class AssignExisting extends Decision {
  const AssignExisting(this.id, this.name);
  final String id;
  final String name;

  @override
  bool operator ==(Object other) => other is AssignExisting && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

class IgnoreCell extends Decision {
  const IgnoreCell();
}

class SkipCell extends Decision {
  const SkipCell();
}

/// One line of the review.
class ReviewItem {
  ReviewItem._(this.cell, this.proposed) : decision = proposed;

  /// Faces the player took out of the cell. They stay unsorted.
  final Set<String> removed = {};

  final Cell cell;

  /// What the game itself amounted to; differing from it is a correction.
  final Decision proposed;
  Decision decision;

  List<Face> get faces => [
    for (final face in cell.faces)
      if (!removed.contains(face.id)) face,
  ];

  bool get isSaved => switch (decision) {
    AssignNew() || AssignExisting() || IgnoreCell() => faces.isNotEmpty,
    Undecided() || SkipCell() => false,
  };

  /// Naming a cell is what the review is for. Taking back an ignore, ignoring or
  /// skipping a cell that was kept, and undoing a merge are corrections.
  int get corrections {
    final changedMind = switch ((proposed, decision)) {
      (IgnoreCell(), IgnoreCell()) => false,
      (IgnoreCell(), _) => true,
      (_, IgnoreCell() || SkipCell()) => true,
      _ => false,
    };
    return removed.length + (changedMind ? 1 : 0);
  }
}

/// One write to Ente. Cells that go to the same person are written together, so
/// that a new person is only created once.
class PlannedChange {
  PlannedChange(this.decision, this.items);

  final Decision decision;
  final List<ReviewItem> items;

  List<String> get groupIds => [
    for (final item in items)
      for (final face in item.faces) face.id,
  ];
}

class Review {
  Review(Game game)
    : items = [
        for (final cell in _mostPicturesFirst(game.cells.nonNulls))
          ReviewItem._(cell, const Undecided()),
        for (final cell in _mostPicturesFirst(game.ignored))
          ReviewItem._(cell, const IgnoreCell()),
      ],
      merges = game.merges,
      skippedInGame = game.skipped.length,
      _skipped = {for (final cell in game.skipped) ...cell.ids};

  /// So that the names that matter most come first, should the player stop early.
  /// Settled once: the list must not jump while it is being worked on.
  static List<Cell> _mostPicturesFirst(Iterable<Cell> cells) {
    final sorted = cells.indexed.toList()
      ..sort((a, b) {
        final byPictures = b.$2.photos.compareTo(a.$2.photos);
        return byPictures != 0 ? byPictures : a.$1.compareTo(b.$1);
      });
    return [for (final (_, cell) in sorted) cell];
  }

  final List<ReviewItem> items;
  final int merges;
  final int skippedInGame;
  final Set<String> _skipped;

  /// The faces the player has decided on, if only to leave them as they are.
  Set<String> get decided => {
    ..._skipped,
    for (final item in items) ...[
      ...item.removed,
      if (item.decision is! Undecided) ...item.cell.ids,
    ],
  };

  List<ReviewItem> get kept => [
    for (final item in items)
      if (item.proposed is! IgnoreCell) item,
  ];
  List<ReviewItem> get parked => [
    for (final item in items)
      if (item.proposed is IgnoreCell) item,
  ];

  int get undecided => items.where((item) => item.decision is Undecided).length;
  int get corrections => items.fold(0, (sum, item) => sum + item.corrections);

  /// Names given to new people so far, to offer them for the next cells too.
  List<String> get newNames => {
    for (final item in items)
      if (item.decision case AssignNew(:final name)) name,
  }.toList();

  List<PlannedChange> plan() {
    final byPerson = <Object, PlannedChange>{};
    final ignores = <PlannedChange>[];
    for (final item in items.where((item) => item.isSaved)) {
      final key = switch (item.decision) {
        AssignExisting(:final id) => ('existing', id),
        AssignNew(:final name) => ('new', name.trim().toLowerCase()),
        // Different strangers stay separate, as in Ente's app.
        _ => null,
      };
      if (key == null) {
        ignores.add(PlannedChange(item.decision, [item]));
      } else {
        byPerson
            .putIfAbsent(key, () => PlannedChange(item.decision, []))
            .items
            .add(item);
      }
    }
    return [...byPerson.values, ...ignores];
  }
}

/// The rules of the game. No Flutter, no network: everything here is testable.
library;

import 'dart:collection';

/// One group of faces that Ente believes to be the same person.
class Face {
  const Face({required this.id, required this.faces, required this.photos});

  final String id;

  /// How many times the face was found, and in how many pictures.
  final int faces;
  final int photos;

  @override
  bool operator ==(Object other) => other is Face && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Face($id)';
}

/// What one cell of the grid holds: a face, and those merged into it.
class Cell {
  Cell(this.faces) : assert(faces.isNotEmpty);

  /// The first one is the one shown.
  final List<Face> faces;

  Face get shown => faces.first;
  bool get isMerged => faces.length > 1;
  int get photos => faces.fold(0, (sum, face) => sum + face.photos);
  List<String> get ids => [for (final face in faces) face.id];
}

enum MoveKind { merge, skip, ignore }

class _Move {
  _Move(
    this.kind,
    this.from,
    this.moved,
    this.drawn, {
    this.onto,
    this.ontoBefore,
  });

  final MoveKind kind;
  final int from;
  final Cell moved;

  /// What took the empty place, if the deck still had a face.
  final Face? drawn;

  final int? onto;
  final Cell? ontoBefore;
}

/// A running game. Nothing here is sent to Ente; that is up to the review.
class Game {
  Game({required Iterable<Face> deck, required int cells})
    : _deck = Queue.of(deck),
      _cells = List.filled(cells, null) {
    for (var i = 0; i < cells; i++) {
      _cells[i] = _draw();
    }
  }

  final Queue<Face> _deck;
  final List<Cell?> _cells;
  final List<Cell> _ignored = [];
  final List<Cell> _skipped = [];
  final List<_Move> _moves = [];

  /// The grid. A place is empty once the deck has run out.
  List<Cell?> get cells => List.unmodifiable(_cells);
  List<Cell> get ignored => List.unmodifiable(_ignored);
  List<Cell> get skipped => List.unmodifiable(_skipped);

  int get remaining => _deck.length;

  /// Those on the grid and those still to come.
  int get left => _deck.length + _cells.nonNulls.length;
  int get merges => _moves.where((move) => move.kind == MoveKind.merge).length;
  bool get canUndo => _moves.isNotEmpty;

  /// Nothing left on the grid or in the deck.
  bool get isExhausted => _deck.isEmpty && _cells.every((cell) => cell == null);

  /// The faces that will come up next, so that their pictures can be prepared.
  List<Face> upcoming(int count) => _deck.take(count).toList();

  /// Drops the cell at [from] onto [onto]: both are the same person.
  bool merge(int from, int onto) {
    final moved = _at(from);
    final target = _at(onto);
    if (from == onto || moved == null || target == null) return false;
    _cells[onto] = Cell([...target.faces, ...moved.faces]);
    _refill(MoveKind.merge, from, moved, onto: onto, ontoBefore: target);
    return true;
  }

  /// Takes the cell away and leaves its faces as they are.
  bool skip(int from) => _park(MoveKind.skip, from, _skipped);

  /// Sets the cell aside, to be ignored if the review confirms it.
  bool ignore(int from) => _park(MoveKind.ignore, from, _ignored);

  bool _park(MoveKind kind, int from, List<Cell> pile) {
    final moved = _at(from);
    if (moved == null) return false;
    pile.add(moved);
    _refill(kind, from, moved);
    return true;
  }

  /// Takes back the last move.
  bool undo() {
    if (_moves.isEmpty) return false;
    final move = _moves.removeLast();
    if (move.drawn case final drawn?) _deck.addFirst(drawn);
    _cells[move.from] = move.moved;
    switch (move.kind) {
      case MoveKind.merge:
        _cells[move.onto!] = move.ontoBefore;
      case MoveKind.skip:
        _skipped.removeLast();
      case MoveKind.ignore:
        _ignored.removeLast();
    }
    return true;
  }

  Cell? _at(int index) =>
      index >= 0 && index < _cells.length ? _cells[index] : null;

  void _refill(
    MoveKind kind,
    int from,
    Cell moved, {
    int? onto,
    Cell? ontoBefore,
  }) {
    final drawn = _draw();
    _cells[from] = drawn;
    _moves.add(
      _Move(
        kind,
        from,
        moved,
        drawn?.shown,
        onto: onto,
        ontoBefore: ontoBefore,
      ),
    );
  }

  Cell? _draw() => _deck.isEmpty ? null : Cell([_deck.removeFirst()]);
}

import 'package:flutter_test/flutter_test.dart';
import 'package:people_game/game/clock.dart';
import 'package:people_game/game/game.dart';
import 'package:people_game/game/review.dart';
import 'package:people_game/game/score.dart';

Game game(int faces, {int cells = 4}) => Game(
  deck: [
    for (var i = 0; i < faces; i++)
      Face(id: 'f$i', faces: i + 1, photos: i + 1),
  ],
  cells: cells,
);

List<String?> shown(Game game) => [
  for (final cell in game.cells) cell?.shown.id,
];

void main() {
  group('moves', () {
    test('merging keeps the target face and refills the origin', () {
      final g = game(6);
      expect(g.merge(0, 2), isTrue);
      expect(shown(g), ['f4', 'f1', 'f2', 'f3']);
      expect(g.cells[2]!.ids, ['f2', 'f0']);
      expect(g.cells[2]!.photos, 4);
      expect(g.remaining, 1);
    });

    test('merging merged cells keeps every face', () {
      final g = game(6)
        ..merge(0, 1)
        ..merge(1, 2);
      expect(g.cells[2]!.ids, ['f2', 'f1', 'f0']);
      expect(g.merges, 2);
    });

    test('moves from or onto nothing are refused', () {
      final g = game(2);
      expect(shown(g), ['f0', 'f1', null, null]);
      expect(g.merge(0, 0), isFalse);
      expect(g.merge(0, 2), isFalse);
      expect(g.merge(2, 0), isFalse);
      expect(g.skip(3), isFalse);
      expect(g.ignore(9), isFalse);
      expect(g.canUndo, isFalse);
    });

    test('skipping and ignoring park the whole cell', () {
      final g = game(8)
        ..merge(0, 1)
        ..ignore(1)
        ..skip(2);
      expect(g.ignored.single.ids, ['f1', 'f0']);
      expect(g.skipped.single.ids, ['f2']);
      expect(shown(g), ['f4', 'f5', 'f6', 'f3']);
    });

    test('the game is exhausted when nothing is left', () {
      final g = game(2, cells: 2)..skip(0);
      expect(g.isExhausted, isFalse);
      g.skip(1);
      expect(g.isExhausted, isTrue);
    });

    test('undo restores grid, piles and deck in order', () {
      final g = game(5);
      final before = shown(g);
      g
        ..merge(0, 1)
        ..ignore(1)
        ..skip(3);
      expect(shown(g), ['f4', null, 'f2', null]);
      while (g.canUndo) {
        g.undo();
      }
      expect(shown(g), before);
      expect(g.cells[1]!.ids, ['f1']);
      expect(g.ignored, isEmpty);
      expect(g.skipped, isEmpty);
      expect(g.upcoming(5).map((face) => face.id), ['f4']);
      expect(g.undo(), isFalse);
    });
  });

  group('review', () {
    test('cells for the same person become one change', () {
      final g = game(5)
        ..ignore(3)
        ..ignore(3);
      final review = Review(g);
      expect(review.kept.length, 3);
      expect(review.parked.length, 2);
      expect(review.undecided, 3);
      review.kept[0].decision = const AssignNew('Ann');
      review.kept[1].decision = const AssignNew('ann ');
      review.kept[2].decision = const AssignExisting('p1', 'Bob');
      final plan = review.plan();
      expect(plan.map((change) => change.groupIds), [
        ['f0', 'f1'],
        ['f2'],
        ['f3'],
        ['f4'],
      ]);
      expect(review.corrections, 0, reason: 'naming is not a correction');
    });

    test('undecided, skipped and emptied cells are not saved', () {
      final review = Review(game(4));
      review.items[0].decision = const SkipCell();
      review.items[1]
        ..decision = const AssignNew('Ann')
        ..removed.add('f1');
      expect(review.plan(), isEmpty);
    });

    test('corrections count changes of mind and split merges', () {
      final g = game(9)
        ..merge(0, 1)
        ..ignore(3);
      final review = Review(g);
      review.parked.single.decision = const AssignNew('Ann');
      review.kept[0].decision = const SkipCell();
      review.kept[1]
        ..decision = const AssignNew('Bob')
        ..removed.add('f0');
      expect(review.corrections, 3);
      expect(review.plan().map((change) => change.groupIds), [
        ['f1'],
        ['f3'],
      ]);
    });
  });

  group('score', () {
    test('counts only what was saved', () {
      final g = game(7)
        ..merge(0, 1)
        ..ignore(3)
        ..skip(2);
      final review = Review(g);
      review.kept[0].decision = const AssignNew('Ann');
      review.kept[1].decision = const AssignExisting('p', 'Bob');
      final plan = review.plan();
      final score = Score.of(review, plan, const Duration(minutes: 2));
      expect(score.facesSorted, 3);
      expect(score.peopleSorted, 2);
      expect(score.newPeople, 1);
      expect(score.facesIgnored, 1);
      expect(score.photosSorted, 5 + 2 + 1);
      expect(score.accuracy, 1);

      final failed = Score.of(review, plan.skip(1), Duration.zero);
      expect(failed.facesSorted, 2);
      expect(Score.fromJson(score.toJson()).toJson(), score.toJson());
    });

    test('accuracy drops with corrections and never leaves 0 to 1', () {
      final review = Review(game(4));
      expect(Score.of(review, [], Duration.zero).accuracy, 1);
      review.items[0].decision = const SkipCell();
      expect(Score.of(review, [], Duration.zero).accuracy, 0.75);
      final empty = Review(game(0));
      expect(Score.of(empty, [], Duration.zero).accuracy, 1);
    });
  });

  test('clock formatting', () {
    expect(formatClock(const Duration(minutes: 2)), '2:00');
    expect(formatClock(const Duration(seconds: 59, milliseconds: 1)), '1:00');
    expect(formatClock(Duration.zero), '0:00');
  });
}

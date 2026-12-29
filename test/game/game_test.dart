import 'package:flutter_test/flutter_test.dart';
import 'package:people_game/game/clock.dart';
import 'package:people_game/game/game.dart';
import 'package:people_game/game/review.dart';
import 'package:people_game/game/leaderboard.dart';
import 'package:people_game/game/score.dart';
import 'package:people_game/game/timeline.dart';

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

ReviewItem item(Review review, String face) =>
    review.items.firstWhere((item) => item.cell.shown.id == face);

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
      item(review, 'f1').decision = const AssignNew('Ann');
      item(review, 'f0').decision = const AssignNew('ann ');
      item(review, 'f2').decision = const AssignExisting('p1', 'Bob');
      final plan = review.plan();
      expect(plan.map((change) => change.groupIds), [
        ['f2'],
        ['f1', 'f0'],
        ['f4'],
        ['f3'],
      ]);
      expect(review.corrections, 0, reason: 'naming is not a correction');
    });

    test('undecided, skipped and emptied cells are not saved', () {
      final review = Review(game(4));
      item(review, 'f0').decision = const SkipCell();
      item(review, 'f1')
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
      item(review, 'f4').decision = const SkipCell();
      item(review, 'f1')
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
      item(review, 'f4').decision = const AssignNew('Ann');
      item(review, 'f1').decision = const AssignExisting('p', 'Bob');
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
      expect(
        [
          for (final person in score.people)
            (person.id, person.name, person.faces),
        ],
        [('p', 'Bob', 2), (null, 'Ann', 1)],
      );
      expect(score.points, 3 * 100 + 50 + 25);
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

  group('leaderboard', () {
    Score run(
      int faces, {
      GameLength length = GameLength.twoMinutes,
      List<ScoredPerson> people = const [],
      int corrections = 0,
    }) => Score(
      played: const Duration(minutes: 1),
      facesSorted: faces,
      photosSorted: 0,
      peopleSorted: 0,
      newPeople: 0,
      facesIgnored: 0,
      merges: 0,
      skipped: 0,
      corrections: corrections,
      decisions: 10,
      length: length,
      people: people,
    );

    test('ranks runs of one length, the earlier one first on a tie', () {
      final early = run(5), late = run(5);
      final board = Leaderboard.of([
        run(9, corrections: 5),
        run(0),
        late,
        run(7),
        run(50, length: GameLength.unlimited),
        early,
      ], GameLength.twoMinutes);
      expect(board.runs.map((run) => run.points), [700, 500, 500, 450]);
      expect(board.runs[1], same(early));
      expect(board.rankOf(run(8)), 1);
      expect(board.rankOf(run(7)), 2);
      expect(board.rankOf(run(1)), 5);
    });

    test('adds up who was sorted, new or not', () {
      const ann = ScoredPerson(name: 'Ann', faces: 2, photos: 3);
      const known = ScoredPerson(id: 'p', name: 'ann', faces: 4, photos: 5);
      const bob = ScoredPerson(id: 'b', name: 'Bob', faces: 5, photos: 5);
      final people = Leaderboard.of([
        run(1, people: [known]),
        run(1, people: [bob, ann]),
      ], GameLength.twoMinutes).people;
      expect(
        [for (final person in people) (person.id, person.faces, person.photos)],
        [('p', 6, 8), ('b', 5, 5)],
      );
    });

    test('takes scores of earlier versions', () {
      Map<String, dynamic> old(int seconds) => run(3).toJson()
        ..remove('length')
        ..remove('at')
        ..remove('people')
        ..['played'] = seconds * 1000;
      expect(Score.fromJson(old(120)).length, GameLength.twoMinutes);
      expect(Score.fromJson(old(300)).length, GameLength.fiveMinutes);
      expect(Score.fromJson(old(77)).length, GameLength.unlimited);
      expect(Score.fromJson(old(77)).people, isEmpty);
    });
  });

  group('timeline', () {
    final monday = DateTime(2026, 12, 7, 23, 30);
    final tuesday = DateTime(2026, 12, 8, 0, 10);

    test('adds up a day and keeps its last count', () {
      final timeline = const Timeline([])
          .withLeft(monday, 30)
          .withSorted(monday, named: 3, newPeople: 1)
          .withSorted(monday, ignored: 2)
          .withLeft(monday, 25)
          .withSorted(tuesday, named: 1)
          .withLeft(tuesday, 24);
      expect(
        [for (final day in timeline.days) (day.before, day.named, day.left)],
        [(30, 3, 25), (null, 1, 24)],
      );
      expect(timeline.named, 4);
      expect(timeline.newPeople, 1);
      expect(timeline.ignored, 2);
      expect(timeline.left, 24);
      final again = [
        for (final day in timeline.days) TimelineDay.fromJson(day.toJson()),
      ];
      expect(again.map((day) => day.day), timeline.days.map((day) => day.day));
      expect(
        again.map((day) => day.toJson()),
        timeline.days.map((day) => day.toJson()),
      );
    });

    test('a day without a change is not listed', () {
      final timeline = const Timeline([]).withLeft(monday, 30);
      expect(timeline.withLeft(tuesday, 30).days, hasLength(1));
      expect(timeline.withLeft(tuesday, 31).days, hasLength(2));
    });

    test('has round numbers at the side', () {
      expect(axisFor([30, 12]), [0, 10, 20, 30]);
      expect(axisFor([5012, 4985]), [4980, 4990, 5000, 5010, 5020]);
      expect(axisFor([0]), [0, 1]);
      expect(axisFor([1000]), [1000, 1001]);
      for (final values in [
        [1, 0],
        [7, 7],
        [952, 0],
        [12345, 9000],
      ]) {
        final axis = axisFor(values);
        expect(axis.length, inInclusiveRange(2, 6));
        expect(axis.first, lessThanOrEqualTo(values.last));
        expect(axis.last, greaterThanOrEqualTo(values.first));
      }
    });
  });

  test('clock formatting', () {
    expect(formatClock(const Duration(minutes: 2)), '2:00');
    expect(formatClock(const Duration(seconds: 59, milliseconds: 1)), '1:00');
    expect(formatClock(Duration.zero), '0:00');
  });

  test('the review starts with the faces in most pictures', () {
    Face face(String id, int photos) =>
        Face(id: id, faces: photos, photos: photos);
    final game = Game(
      deck: [
        face('a', 5),
        face('b', 9),
        face('c', 5),
        face('d', 3),
        face('e', 1),
        face('f', 8),
      ],
      cells: 6,
    );
    // Together in more pictures than any other.
    game.merge(2, 0);
    game.ignore(4);
    game.ignore(5);
    final review = Review(game);
    expect(
      [for (final item in review.kept) item.cell.shown.id],
      ['a', 'b', 'd'],
    );
    expect([for (final item in review.parked) item.cell.shown.id], ['f', 'e']);
  });
}

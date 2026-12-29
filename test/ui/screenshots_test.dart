@Tags(['screenshots'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:people_game/app.dart';
import 'package:people_game/game/clock.dart';
import 'package:people_game/game/leaderboard.dart';
import 'package:people_game/game/score.dart';
import 'package:people_game/game/timeline.dart';
import 'package:people_game/ui/leaderboard_screen.dart';
import 'package:people_game/ui/score_screen.dart';
import 'package:people_game/ui/timeline_screen.dart';

import 'fakes.dart';

/// Draws the pictures of the README, with made-up faces:
/// flutter test --run-skipped --update-goldens -t screenshots
void main() {
  setUpAll(() async {
    useDrawnPictures();
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    for (final (family, file) in [
      ('Roboto', 'Roboto-Regular.ttf'),
      ('MaterialIcons', 'MaterialIcons-Regular.otf'),
    ]) {
      final bytes = File('$fonts/$file').readAsBytesSync();
      await (FontLoader(
        family,
      )..addFont(Future.value(bytes.buffer.asByteData()))).load();
    }
  });

  testWidgets('screens', (tester) async {
    tester.view.physicalSize = const Size(824, 1784);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final settings = await fakeSettings();

    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shoot(String name) => expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../docs/$name.png'),
    );
    Finder cell(int index) => find.byKey(ValueKey('cell $index'));
    Future<void> drag(int from, Finder to) async {
      final gesture = await tester.startGesture(tester.getCenter(cell(from)));
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(to));
      await tester.pump();
      await gesture.up();
      await settle();
    }

    await tester.pumpWidget(
      PeopleGameApp(
        store: FakeStore(FakeBackend(faces: 60)),
        settings: settings,
        startLogin: ({required server, required email}) =>
            throw UnimplementedError(),
      ),
    );
    await tester.pumpAndSettle();
    await shoot('home');

    await tester.tap(find.text('5 min'));
    await settle();
    await tester.tap(find.text('Start game'));
    await settle();
    await drag(0, cell(6));
    await drag(9, cell(6));
    await drag(3, find.byKey(const ValueKey('Ignore')));
    await drag(14, find.byKey(const ValueKey('Skip')));
    final gesture = await tester.startGesture(tester.getCenter(cell(13)));
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(cell(10)) + const Offset(-20, 30));
    await settle();
    await shoot('game');
    await gesture.moveTo(tester.getCenter(cell(13)));
    await gesture.up();
    await settle();

    await tester.tap(cell(6));
    await settle();
    await tester.tap(find.byTooltip('Add to favourites'));
    await settle();
    await shoot('picture');
    await tester.tap(find.byType(PageView));
    await settle();

    await tester.tap(find.text('Finish'));
    await settle();
    await tester.tap(find.widgetWithText(FilledButton, 'Finish'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Name').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alice'));
    await tester.pumpAndSettle();
    await shoot('review');

    // As it looks after some games.
    var day = 1;
    Score run(List<(String, String, int)> people, int ignored, int wrong) {
      final faces = people.fold(0, (sum, person) => sum + person.$3);
      return Score(
        played: const Duration(minutes: 5),
        facesSorted: faces,
        photosSorted: faces * 2,
        peopleSorted: people.length,
        newPeople: 1,
        facesIgnored: ignored,
        merges: faces ~/ 2,
        skipped: 4,
        corrections: wrong,
        decisions: 40,
        length: GameLength.fiveMinutes,
        at: DateTime(2026, 12, day++),
        people: [
          for (final (id, name, faces) in people)
            ScoredPerson(id: id, name: name, faces: faces, photos: faces * 2),
        ],
      );
    }

    settings
      ..addScore(run([('p2', 'Bruno', 9), ('p1', 'Alice', 6)], 8, 3))
      ..addScore(run([('p1', 'Alice', 11), ('p3', 'Chen', 10)], 5, 2))
      ..addScore(run([('p3', 'Chen', 7)], 12, 0))
      ..addScore(run([('p1', 'Alice', 8), ('p2', 'Bruno', 4)], 3, 1));
    final backend = FakeBackend();
    final before = Leaderboard.of(settings.scores, GameLength.fiveMinutes);
    final best = run(
      [('p1', 'Alice', 16), ('p2', 'Bruno', 9), ('p3', 'Chen', 5)],
      9,
      1,
    );
    settings.addScore(best);
    Future<void> open(Widget home) => tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1DB954)),
        ),
        home: home,
      ),
    );
    await open(
      ScoreScreen(
        backend: backend,
        settings: settings,
        score: best,
        before: before,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1400));
    await shoot('score');
    await open(LeaderboardScreen(backend: backend, scores: settings.scores));
    await tester.pumpAndSettle();
    await shoot('leaderboard');

    var left = 412;
    var timeline = const Timeline([]).withLeft(DateTime(2026, 11, 18), left);
    for (final (day, named, people, ignored, more) in [
      (18, 21, 3, 6, 0),
      (20, 34, 2, 11, 0),
      (23, 0, 0, 0, 38),
      (24, 18, 0, 4, 0),
      (28, 47, 4, 15, 0),
      (33, 26, 1, 9, 0),
      (36, 0, 0, 0, 12),
      (37, 39, 2, 8, 0),
    ]) {
      final at = DateTime(2026, 11, day);
      left += more - named - ignored;
      if (named > 0) {
        timeline = timeline.withSorted(
          at,
          named: named,
          newPeople: people,
          ignored: ignored,
        );
      }
      timeline = timeline.withLeft(at, left);
    }
    await open(
      TimelineScreen(timeline: timeline, today: DateTime(2026, 12, 9)),
    );
    await tester.pumpAndSettle();
    await shoot('timeline');
  });
}

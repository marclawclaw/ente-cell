@Tags(['screenshots'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:people_game/app.dart';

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
  });
}

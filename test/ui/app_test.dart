import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:people_game/app.dart';
import 'package:people_game/data/backend.dart';
import 'package:people_game/data/connection.dart';
import 'package:people_game/data/preloader.dart';
import 'package:people_game/data/processing.dart';
import 'package:people_game/data/settings.dart';
import 'package:people_game/data/unsaved.dart';
import 'package:people_game/game/clock.dart';
import 'package:people_game/game/favourites.dart';
import 'package:people_game/game/game.dart';
import 'package:people_game/game/leaderboard.dart';
import 'package:people_game/game/score.dart';
import 'package:people_game/src/rust/account.dart';
import 'package:people_game/src/rust/api/login.dart';
import 'package:people_game/ui/common.dart';
import 'package:people_game/ui/game_screen.dart';
import 'package:people_game/ui/photo_screen.dart';
import 'package:people_game/ui/score_screen.dart';
import 'package:people_game/ui/scoring.dart';
import 'package:people_game/ui/timeline_screen.dart';

import 'fakes.dart';

class FakeLogin implements LoginAttempt {
  final List<String> passwords = [];

  @override
  NextStep firstStep() => const NextStep.password();
  @override
  Future<NextStep> submitPassword({required String password}) async {
    passwords.add(password);
    if (password != 'right') {
      throw const AppError(kind: ErrorKind.wrongPassword, message: '');
    }
    return const NextStep.secondFactor(totp: true, passkey: false);
  }

  @override
  Future<NextStep> submitCode({required String code}) async =>
      const NextStep.done(account: 'the account');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Watch extends Fake implements Stopwatch {
  @override
  Duration elapsed = Duration.zero;
  @override
  bool isRunning = false;
  @override
  void start() => isRunning = true;
  @override
  void stop() => isRunning = false;
}

void main() {
  late FakeBackend backend;
  late Settings settings;

  setUp(() async {
    useDrawnPictures();
    backend = FakeBackend();
    settings = await fakeSettings();
  });

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
  }

  Future<void> openApp(
    WidgetTester tester, {
    FakeStore? store,
    FakeLogin? login,
  }) async {
    phone(tester);
    await tester.pumpWidget(
      PeopleGameApp(
        store: store ?? FakeStore(backend),
        settings: settings,
        startLogin: ({required server, required email}) async =>
            login ?? FakeLogin(),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The game ticks for ever, so pumpAndSettle would never return.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<_Watch> openGame(
    WidgetTester tester, {
    int faces = 30,
    GameLength length = GameLength.twoMinutes,
    bool start = true,
  }) async {
    phone(tester);
    final watch = _Watch();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => GameScreen(
                  backend: backend,
                  settings: settings,
                  length: length,
                  deck: [
                    for (var i = 0; i < faces; i++)
                      Face(id: 'g$i', faces: 1, photos: 1),
                  ],
                  clock: GameClock(length.limit, stopwatch: watch),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    if (start) {
      await tester.tap(find.text('Start game'));
      await settle(tester);
    }
    return watch;
  }

  Finder cell(int index) => find.byKey(ValueKey('cell $index'));

  Future<void> drag(WidgetTester tester, Finder from, Finder to) async {
    final gesture = await tester.startGesture(tester.getCenter(from));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(to));
    await tester.pump();
    await gesture.up();
    await settle(tester);
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.tap(find.text('Finish'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Finish'));
    await tester.pumpAndSettle();
    expect(find.text('Review'), findsOneWidget);
  }

  testWidgets('logs in with password and authenticator code', (tester) async {
    final store = FakeStore(backend, loggedIn: false);
    await openApp(tester, store: store);
    await tester.enterText(find.byType(TextField).first, 'a@example.org');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'wrong');
    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();
    expect(find.text('That password is not right.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'right');
    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '123456');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(store.account, 'the account');
    expect(find.text('30 faces to sort'), findsOneWidget);
  });

  testWidgets('asks before turning on face recognition', (tester) async {
    backend.consented = false;
    await openApp(tester);
    expect(find.text('Turn on face recognition?'), findsOneWidget);
    expect(find.text('2 min'), findsNothing);
    expect(backend.consented, isFalse);
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(find.text('30 faces to sort'), findsOneWidget);
  });

  testWidgets('tries again when Ente cannot be reached', (tester) async {
    backend.syncErrors.add(offline);
    await openApp(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(backend.calls, ['prune', 'sync', 'sync']);
    expect(find.textContaining('Could not reach Ente'), findsNothing);

    backend.syncErrors.addAll([offline, offline]);
    await tester.tap(find.byIcon(Icons.sync));
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not reach Ente'), findsOneWidget);
    // What was read before can be played with.
    expect(find.text('30 faces to sort'), findsOneWidget);
  });

  testWidgets('claims nothing about faces that were never read', (
    tester,
  ) async {
    backend
      ..filesWithFaceData = 0
      ..syncErrors.addAll([offline, offline]);
    await openApp(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Your faces are not here yet'), findsOneWidget);
    expect(find.textContaining('to sort'), findsNothing);
    expect(find.textContaining('not scanned yet'), findsNothing);

    backend.filesWithFaceData = 4088;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('30 faces to sort'), findsOneWidget);
  });

  testWidgets('looks for faces on the device, then syncs', (tester) async {
    await openApp(tester);
    await tester.tap(find.text('Scan on this device'));
    await tester.pumpAndSettle();
    expect(backend.calls, ['prune', 'sync', 'index', 'prune', 'sync']);
  });

  testWidgets('the grid follows the settings and does not scroll', (
    tester,
  ) async {
    await openGame(tester);
    expect(cell(19), findsOneWidget);
    expect(cell(20), findsNothing);
    expect(find.byType(Scrollable), findsNothing);
    final last = tester.getRect(cell(19));
    expect(last.bottom, lessThan(tester.getRect(find.text('Skip')).top));
  });

  testWidgets('grid size is a setting', (tester) async {
    await openApp(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4 × 5'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3 × 4').last);
    await tester.pumpAndSettle();
    expect(settings.grid, const GridSize(3, 4));
  });

  testWidgets('sorting faces: merge, ignore, skip, name and save', (
    tester,
  ) async {
    await openGame(tester);
    await drag(tester, cell(0), cell(1)); // g0 onto g1; g20 takes its place
    expect(
      find.descendant(of: cell(1), matching: find.byIcon(Icons.people_alt)),
      findsOneWidget,
    );
    await drag(tester, cell(2), find.byKey(const ValueKey('Ignore')));
    expect(find.text('Ignore 1'), findsOneWidget);
    await drag(tester, cell(3), find.byKey(const ValueKey('Skip')));
    expect(find.text('Skip 1'), findsOneWidget);
    expect(backend.applied, isEmpty, reason: 'nothing is saved while playing');

    await finish(tester);
    // g1 with g0 comes first, being in the most pictures.
    Finder inItem(String id, Finder what) =>
        find.descendant(of: find.byKey(ValueKey('review $id')), matching: what);
    await tester.tap(inItem('g20', find.text('Name')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alice'));
    await tester.pumpAndSettle();
    await tester.tap(inItem('g1', find.text('Name')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Dora');
    await tester.pumpAndSettle();
    await tester.tap(find.text('New person: Dora'));
    await tester.pumpAndSettle();
    expect(
      backend.applied,
      isEmpty,
      reason: 'nothing is saved while reviewing',
    );

    await tester.tap(find.text('Save 3 changes to Ente'));
    await tester.pumpAndSettle();
    expect(find.text('18 faces without a name'), findsOneWidget);
    await tester.tap(find.text('Go on'));
    await tester.pumpAndSettle();
    expect(
      [
        for (final change in backend.applied)
          (change.target, change.groupIds.join(' ')),
      ],
      [
        (const Target.newPerson(name: 'Dora'), 'g1 g0'),
        (const Target.existingPerson(id: 'p1'), 'g20'),
        (const Target.ignore(), 'g2'),
      ],
    );
    expect(find.text('375'), findsOneWidget);
    expect(find.text('First run on the board!'), findsOneWidget);
    expect(find.text('Dora'), findsOneWidget);
    expect(settings.scores.single.facesSorted, 3);
    expect(settings.scores.single.length, GameLength.twoMinutes);

    await tester.tap(find.text('Top runs'));
    await tester.pumpAndSettle();
    expect(find.text('375'), findsOneWidget);
    expect(find.textContaining('Top run, '), findsOneWidget);
    expect(find.text('Your regulars'), findsOneWidget);
    await tester.tap(find.text('5 min'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No 5 min run yet'), findsOneWidget);
  });

  testWidgets('the sides of the screen work like the bins', (tester) async {
    await openGame(tester);
    for (final (x, label) in [(5.0, 'Ignore 1'), (387.0, 'Skip 1')]) {
      final gesture = await tester.startGesture(tester.getCenter(cell(5)));
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.moveTo(Offset(x, 300));
      await tester.pump();
      await gesture.up();
      await settle(tester);
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('a tap opens the pictures with the face circled', (tester) async {
    await openGame(tester);
    await tester.tap(cell(0));
    await settle(tester);
    expect(find.text('Wed 1 May 2024, 14:30'), findsOneWidget);
    expect(find.text('Holidays, Family'), findsOneWidget);
    expect(find.text('1 of 3'), findsOneWidget);
    final paint = tester.widget<CustomPaint>(
      find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint && widget.foregroundPainter is FaceCircles,
      ),
    );
    expect((paint.foregroundPainter! as FaceCircles).faces, hasLength(1));

    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await settle(tester);
    expect(find.text('2 of 3'), findsOneWidget);

    await tester.tap(find.byType(PageView));
    await settle(tester);
    expect(find.byType(PhotoScreen), findsNothing);
    expect(cell(0), findsOneWidget);
  });

  final add = find.byTooltip('Add to favourites');
  final remove = find.byTooltip('Remove from favourites');

  testWidgets('favourites change in Ente once the review confirms them', (
    tester,
  ) async {
    await openGame(tester);
    await tester.tap(cell(0));
    await settle(tester);
    await tester.tap(add); // Picture 0.
    await settle(tester);
    expect(find.byType(PhotoScreen), findsOneWidget, reason: 'stays open');
    expect(remove, findsOneWidget);
    Future<void> swipe() async {
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await settle(tester);
    }

    await swipe();
    await tester.tap(add); // Picture 1, and back again.
    await tester.pump();
    await tester.tap(remove);
    await tester.pump();
    await swipe();
    await tester.tap(remove); // Picture 2 is one already.
    await settle(tester);
    await tester.tap(find.byType(PageView));
    await settle(tester);

    // Another face in the same picture shows it too.
    await tester.tap(cell(1));
    await settle(tester);
    expect(remove, findsOneWidget);
    await tester.tap(find.byType(PageView));
    await settle(tester);
    await finish(tester);
    expect(backend.favouriteCalls, isEmpty);

    Finder tile(int id) => find.byKey(ValueKey('favourite $id'));
    expect(find.text('New favourites'), findsOneWidget);
    expect(find.text('No longer favourites'), findsOneWidget);
    expect(tile(0), findsOneWidget);
    expect(tile(1), findsNothing, reason: 'changed back');
    expect(tile(2), findsOneWidget);
    expect(find.text('Save 2 changes to Ente'), findsOneWidget);

    // Left out, looked at again, and put back there.
    for (final id in [0, 2]) {
      await tester.tap(
        find.descendant(of: tile(id), matching: find.byType(IconButton)),
      );
      await tester.pumpAndSettle();
    }
    expect(find.text('Finish without saving'), findsOneWidget);
    await tester.tapAt(tester.getBottomLeft(tile(2)) + const Offset(12, -12));
    await tester.pumpAndSettle();
    expect(find.text('3 of 3'), findsOneWidget);
    await tester.tap(remove);
    await tester.pump();
    await tester.tap(find.byType(PageView));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save 1 change to Ente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go on'));
    await tester.pumpAndSettle();
    expect(backend.favouriteCalls, [(2, false)]);
    expect(backend.applied, isEmpty);
    expect(settings.unsaved, isEmpty);
    expect(settings.scores.single.points, 0);
    await tester.scrollUntilVisible(find.text('Favourites changed'), 200);
  });

  testWidgets('a picture of somebody else cannot be a favourite', (
    tester,
  ) async {
    backend.shared.add(0);
    await openGame(tester);
    await tester.tap(cell(0));
    await settle(tester);
    await tester.tap(add);
    await settle(tester);
    expect(find.textContaining('Somebody shared this picture'), findsOneWidget);
    expect(add, findsOneWidget);
  });

  testWidgets('a hidden picture has a sign in place of the star', (
    tester,
  ) async {
    backend.hidden.add(0);
    await openGame(tester);
    await tester.tap(cell(0));
    await settle(tester);
    expect(add, findsNothing);
    await tester.tap(find.byIcon(Icons.visibility_off_outlined));
    await settle(tester);
    expect(find.textContaining('cannot be a favourite'), findsOneWidget);
    expect(find.byType(PhotoScreen), findsOneWidget, reason: 'stays open');
    await tester.pump(const Duration(seconds: 3));
    await settle(tester);
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await settle(tester);
    expect(add, findsOneWidget, reason: 'the next one is not hidden');
  });

  testWidgets('hidden pictures are left out until the settings say so', (
    tester,
  ) async {
    await openApp(tester);
    expect(backend.includesHidden, isFalse);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Include hidden pictures'));
    await tester.pumpAndSettle();
    expect(backend.includesHidden, isTrue);
    expect(find.textContaining('come up in games too'), findsOneWidget);

    // Also after the app is opened again, but not for another account.
    final reopened = FakeBackend();
    Processing(reopened, settings);
    expect(reopened.includesHidden, isTrue);
    settings.clearAccount();
    expect(settings.includeHidden, isFalse);
  });

  testWidgets('favourites that did not reach Ente are saved later', (
    tester,
  ) async {
    settings.unsaved = const [UnsavedFavourite(0, true)];
    const busy = AppError(kind: ErrorKind.busy, message: '');
    backend.applyErrors.addAll([busy, busy, busy, busy]);
    await openApp(tester);
    for (var i = 0; i < 3; i++) {
      expect(find.textContaining('cannot answer right now'), findsOneWidget);
      expect(settings.unsaved.single.failures, 0);
      await tester.tap(find.byIcon(Icons.sync));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byIcon(Icons.sync));
    await tester.pumpAndSettle();
    expect(backend.favouriteCalls, [(0, true)]);
    expect(settings.unsaved, isEmpty);
  });

  /// Stands in for Android.
  void device(WidgetTester tester, Object? Function(MethodCall call) answer) {
    const channel = MethodChannel('people_game/device');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => answer(call));
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  testWidgets('the pictures go on loading while the player is away', (
    tester,
  ) async {
    final kept = <Object?>[];
    device(tester, (call) {
      if (call.method == 'keepRunning') kept.add(call.arguments);
      return null;
    });
    final gate = backend.photoGate = Completer<void>();
    await openGame(tester, start: false);
    expect(find.text('Getting the pictures ready'), findsOneWidget);
    expect(kept, [true]);
    gate.complete();
    backend.photoGate = null;
    await settle(tester);
    expect(find.text('Ready to play'), findsOneWidget);
    expect(kept, [true, false]);
  });

  testWidgets('settings offer to let the app work in the background', (
    tester,
  ) async {
    var use = {'batteryOptimised': true, 'restricted': true, 'dataSaved': true};
    final fixed = <Object?>[];
    device(tester, (call) {
      if (call.method == 'fixBackground') fixed.add(call.arguments);
      return call.method == 'backgroundUse' ? use : null;
    });
    await openApp(tester);
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    for (final action in ['Open settings', 'Turn off', 'Allow data']) {
      await tester.ensureVisible(find.text(action, skipOffstage: false));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
    }
    expect(fixed, ['app', 'battery', 'data']);

    use = {'batteryOptimised': false, 'restricted': false, 'dataSaved': false};
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 1000));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle_outline), findsNWidgets(2));
    expect(find.text('Turn off'), findsNothing);
    expect(find.text('Data Saver'), findsNothing);
  });

  test('the circle surrounds the face', () {
    const face = FaceBounds(x: 0.2, y: 0.3, width: 0.1, height: 0.2);
    final (centre, radius) = FaceCircles.circle(face, const Size(1000, 500), 1);
    expect(centre, const Offset(250, 200));
    expect(radius, closeTo(70, 0.001));
  });

  testWidgets('the end of time closes a picture and opens the review', (
    tester,
  ) async {
    final watch = await openGame(tester);
    expect(find.text('2:00'), findsOneWidget);
    await tester.tap(cell(0));
    await settle(tester);
    watch.elapsed = const Duration(minutes: 2);
    await settle(tester); // The game looks at the clock now and then.
    await tester.pumpAndSettle();
    expect(find.byType(PhotoScreen), findsNothing);
    expect(find.text('Review'), findsOneWidget);
    await tester.tap(find.byTooltip('Discard'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(backend.applied, isEmpty);
  });

  testWidgets('time running out during a drag ends the game cleanly', (
    tester,
  ) async {
    final watch = await openGame(tester);
    final gesture = await tester.startGesture(tester.getCenter(cell(0)));
    await gesture.moveBy(const Offset(0, 60));
    await tester.pump();
    watch.elapsed = const Duration(minutes: 3);
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('Review'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('what could not be saved is tried again', (tester) async {
    await openGame(tester, faces: 2);
    await drag(tester, cell(0), find.byKey(const ValueKey('Ignore')));
    await drag(tester, cell(1), find.byKey(const ValueKey('Ignore')));
    await tester.pumpAndSettle();
    expect(find.text('Review'), findsOneWidget, reason: 'no faces left');
    // Android has to know for how long to keep the app going.
    final kept = <Object?>[];
    const channel = MethodChannel('people_game/device');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'keepRunning') {
        kept.add((call.arguments, backend.applied.length));
      }
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );
    backend.applyErrors.addAll([null, offline, offline]);
    await tester.tap(find.text('Save 2 changes to Ente'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('1 of 2 saved'), findsOneWidget);
    expect(find.textContaining('Could not reach Ente'), findsOneWidget);
    expect(kept, [(true, 0), (false, 1)]);
    backend.applyResult = Applied.alreadySorted;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(settings.scores.single.facesIgnored, 2);
    expect(backend.applied, hasLength(2));
    expect(kept, [(true, 0), (false, 1), (true, 1), (false, 2)]);
  });

  /// Ends a game of two ignored faces with only the first one saved.
  Future<void> saveHalf(WidgetTester tester) async {
    await openGame(tester, faces: 2);
    await drag(tester, cell(0), find.byKey(const ValueKey('Ignore')));
    await drag(tester, cell(1), find.byKey(const ValueKey('Ignore')));
    await tester.pumpAndSettle();
    backend.applyErrors.addAll([null, offline, offline]);
    await tester.tap(find.text('Save 2 changes to Ente'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('1 of 2 saved'), findsOneWidget);
    expect((settings.unsaved.single as UnsavedFaces).change.groupIds, ['g1']);
  }

  Future<void> leaveAndComeBack(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
  }

  testWidgets('saving goes on when the player comes back', (tester) async {
    await saveHalf(tester);
    await leaveAndComeBack(tester);
    expect(find.text('points'), findsOneWidget);
    expect(backend.applied, hasLength(2));
    expect(settings.unsaved, isEmpty);
  });

  testWidgets('the rest is saved when the app is opened again', (tester) async {
    await saveHalf(tester);
    // Closed by Android.
    await tester.pumpWidget(const SizedBox());
    await openApp(tester);
    expect(
      [for (final change in backend.applied) change.groupIds.single],
      ['g0', 'g1'],
    );
    expect(settings.unsaved, isEmpty);
    expect(find.textContaining('not saved'), findsNothing);
  });

  testWidgets('what the player leaves is not saved later', (tester) async {
    await saveHalf(tester);
    await tester.tap(find.byTooltip('Discard'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Leave'));
    await tester.pumpAndSettle();
    expect(settings.unsaved, isEmpty);
  });

  testWidgets('another game keeps what an earlier one could not save', (
    tester,
  ) async {
    settings.unsaved = const [
      UnsavedFavourite(0, false),
      UnsavedFavourite(9, true),
    ];
    await openGame(tester);
    await tester.tap(cell(0));
    await settle(tester);
    await tester.tap(find.byTooltip('Add to favourites'));
    await tester.pump();
    await tester.tap(find.byType(PageView));
    await settle(tester);
    await finish(tester);
    await tester.tap(find.text('Save 1 change to Ente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go on'));
    await tester.pumpAndSettle();
    expect(backend.favouriteCalls, [(0, true)]);
    expect((settings.unsaved.single as UnsavedFavourite).fileId, 9);
  });

  testWidgets('what is decided in a game replaces what was left of another', (
    tester,
  ) async {
    settings.unsaved = const [
      UnsavedFaces(
        Change(
          target: Target.newPerson(name: 'Ann'),
          groupIds: ['g0', 'g1', 'elsewhere'],
        ),
      ),
      UnsavedFaces(Change(target: Target.ignore(), groupIds: ['g0'])),
    ];
    await openGame(tester);
    await finish(tester);
    await tester.tap(find.text('Ignore').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save 1 change to Ente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go on'));
    await tester.pumpAndSettle();
    expect(backend.applied.single.groupIds, ['g0']);
    final left = settings.unsaved.single as UnsavedFaces;
    expect(left.change.groupIds, ['g1', 'elsewhere']);
  });

  testWidgets('somebody named again in another game is one person', (
    tester,
  ) async {
    settings.unsaved = const [
      UnsavedFaces(
        Change(
          target: Target.newPerson(name: 'Ann'),
          groupIds: ['elsewhere'],
        ),
      ),
    ];
    await openGame(tester);
    await finish(tester);
    await tester.tap(find.text('Name').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ann');
    await tester.pumpAndSettle();
    await tester.tap(find.text('New person: ann'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save 1 change to Ente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go on'));
    await tester.pumpAndSettle();
    expect(backend.applied.single.groupIds, ['g0', 'elsewhere']);
    expect(settings.unsaved, isEmpty);
  });

  testWidgets('a change that Ente keeps refusing is given up', (tester) async {
    settings.unsaved = [
      const UnsavedFaces(
        Change(
          target: Target.existingPerson(id: 'gone'),
          groupIds: ['g0'],
        ),
      ),
      const UnsavedFaces(
        Change(
          target: Target.newPerson(name: 'Dora'),
          groupIds: ['g1', 'g2'],
        ),
      ),
    ];
    const refused = AppError(kind: ErrorKind.other, message: 'deleted');
    backend.applyErrors.addAll([refused, null, refused, refused]);
    await openApp(tester);
    expect(backend.applied.single.target, const Target.newPerson(name: 'Dora'));
    expect(backend.applied.single.groupIds, ['g1', 'g2']);
    expect(find.textContaining('not saved: deleted'), findsOneWidget);
    expect(find.text('30 faces to sort'), findsNothing);
    for (var i = 0; i < 2; i++) {
      expect(
        (settings.unsaved.single as UnsavedFaces).change.target,
        const Target.existingPerson(id: 'gone'),
      );
      await tester.tap(find.byIcon(Icons.sync));
      await tester.pumpAndSettle();
    }
    expect(settings.unsaved, isEmpty);
  });

  testWidgets('a sync cut off meanwhile starts again', (tester) async {
    backend.syncErrors.addAll([offline, offline]);
    await openApp(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not reach Ente'), findsOneWidget);
    await leaveAndComeBack(tester);
    expect(find.textContaining('Could not reach Ente'), findsNothing);
    final syncs = backend.calls.length;
    await leaveAndComeBack(tester);
    expect(backend.calls, hasLength(syncs), reason: 'only after a failure');
  });

  testWidgets('taking a merged face out in review costs accuracy', (
    tester,
  ) async {
    await openGame(tester, faces: 3);
    await drag(tester, cell(0), cell(1));
    await finish(tester);
    await tester.tap(find.byTooltip('Not the same person').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ignore').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save 1 change to Ente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go on'));
    await tester.pumpAndSettle();
    expect(backend.applied.single.groupIds, ['g1']);
    expect(find.text('33%'), findsOneWidget);
  });

  testWidgets('logging out clears this device', (tester) async {
    final store = FakeStore(backend);
    await openApp(tester, store: store);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Log out'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    settings.unsaved = const [UnsavedFavourite(0, true)];
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 change from your games'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();
    expect(backend.calls, contains('logout'));
    expect(store.loggedIn, isFalse);
    expect(find.text('Continue'), findsOneWidget);
  });

  testWidgets('home says how many pictures are scanned', (tester) async {
    await openApp(tester);
    expect(
      find.textContaining('4088 of 4210 pictures scanned for faces.'),
      findsOneWidget,
    );
    backend.filesWithFaceData = 4210;
    await tester.tap(find.byIcon(Icons.sync));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('All 4210 pictures scanned for faces.'),
      findsOneWidget,
    );
  });

  testWidgets('home counts what is left after saving', (tester) async {
    backend = FakeBackend(faces: 2);
    await openApp(tester);
    expect(find.text('2 faces to sort'), findsOneWidget);
    await tester.tap(find.text('No limit'));
    await settle(tester);
    await tester.tap(find.text('Start game'));
    await settle(tester);
    for (final index in [0, 1]) {
      await drag(tester, cell(index), find.byKey(const ValueKey('Ignore')));
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save 2 changes to Ente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('0 faces to sort'), findsOneWidget);
  });

  testWidgets('says how many faces a game leaves out', (tester) async {
    backend = FakeBackend(faces: 2)..singles = 950;
    await openApp(tester);
    expect(find.text('952 faces to sort'), findsOneWidget);
    expect(find.textContaining('left out'), findsNothing);
    settings.minPhotos = 2;
    await tester.pumpAndSettle();
    expect(find.text('2 faces to sort'), findsOneWidget);
    expect(
      find.text(
        '950 faces are left out because they appear in only one picture.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('No limit'));
    await settle(tester);
    await tester.tap(find.text('Start game'));
    await settle(tester);
    for (var left = 2; left > 0; left--) {
      expect(find.text('$left left'), findsOneWidget);
      await drag(tester, cell(left - 1), find.byKey(const ValueKey('Ignore')));
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('every face of this game'), findsOneWidget);
    await tester.tap(find.byTooltip('Discard'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Include them'));
    await tester.pumpAndSettle();
    expect(find.text('952 faces to sort'), findsOneWidget);
    expect(find.textContaining('left out'), findsNothing);
    await tester.tap(find.text('No limit'));
    await settle(tester);
    expect(find.text('932 more come up during the game'), findsOneWidget);
  });

  testWidgets('an unreadable login can be replaced', (tester) async {
    final store = FakeStore(backend)..broken = true;
    settings.includeHidden = true;
    await openApp(tester, store: store);
    expect(find.text('Try again'), findsOneWidget);
    await tester.tap(find.text('Log in again'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
    await tester.pumpAndSettle();
    expect(store.loggedIn, isFalse);
    expect(find.text('Email'), findsOneWidget);
    expect(settings.includeHidden, isFalse);
  });

  testWidgets('the player starts the game once the pictures are there', (
    tester,
  ) async {
    final gate = backend.faceGate = Completer<void>();
    final watch = await openGame(tester, start: false);
    final button = find.widgetWithText(FilledButton, 'Start game');
    bool enabled() => tester.widget<FilledButton>(button).enabled;
    expect(enabled(), isFalse);
    expect(find.text('Getting the pictures ready'), findsOneWidget);
    expect(watch.isRunning, isFalse);
    expect(backend.fetched, isNot(contains('p1')));
    gate.complete();
    await settle(tester);
    expect(find.text('Ready to play'), findsOneWidget);
    expect(enabled(), isTrue);
    expect(cell(0), findsNothing);
    expect(watch.isRunning, isFalse);
    expect(backend.fetched, containsAll(['g0', 'g19', 'photo 0']));
    // The people to choose from in the review come last.
    expect(backend.fetched, containsAll(['p1', 'p2', 'p3']));
    expect(backend.fetched.toList().indexOf('p1'), greaterThan(20));
    await tester.tap(button);
    await settle(tester);
    expect(cell(0), findsOneWidget);
    expect(watch.isRunning, isTrue);
    // Five more wait behind the twenty on the grid, and one more per move.
    expect(backend.fetched, contains('g24'));
    expect(backend.fetched, isNot(contains('g25')));
    await drag(tester, cell(0), cell(1));
    expect(backend.fetched, contains('g25'));
  });

  testWidgets('the player need not wait for the pictures', (tester) async {
    backend.faceGate = Completer<void>();
    final watch = await openGame(tester, start: false);
    await tester.tap(find.text('Start without waiting'));
    await settle(tester);
    expect(cell(0), findsOneWidget);
    expect(watch.isRunning, isTrue);
  });

  testWidgets('leaving while the pictures load ends the game', (tester) async {
    backend.faceGate = Completer<void>();
    final watch = await openGame(tester, start: false);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    backend.faceGate!.complete();
    await tester.pumpAndSettle();
    expect(watch.isRunning, isFalse);
  });

  testWidgets('a missing preview does not hold back the picture', (
    tester,
  ) async {
    backend.withoutThumbnail.add(1);
    await openGame(tester);
    expect(backend.fetched, contains('photo 0'));
  });

  testWidgets('the picture being looked at is fetched before the next', (
    tester,
  ) async {
    final gate = backend.photoGate = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoScreen(
          backend: backend,
          groupIds: const ['g0'],
          favourites: Favourites(),
        ),
      ),
    );
    await settle(tester);
    expect(backend.fetched, {'photo 0'});
    gate.complete();
    await settle(tester);
    expect(backend.fetched, {'photo 0', 'photo 1'});
  });

  testWidgets('pictures of a face that is gone are not fetched', (
    tester,
  ) async {
    final gate = backend.photoGate = Completer<void>();
    await openGame(tester, start: false);
    await tester.tap(find.text('Start without waiting'));
    await settle(tester);
    await drag(tester, cell(10), find.byKey(const ValueKey('Skip')));
    gate.complete();
    await settle(tester);
    expect(backend.listed, containsAll(['g9', 'g11', 'g20']));
    expect(backend.listed, isNot(contains('g10')));
    await tester.tap(find.byTooltip('Undo'));
    await settle(tester);
    expect(backend.listed, contains('g10'));
  });

  test('without a connection the preloader gives up at once', () async {
    final gate = backend.faceGate = Completer<void>();
    final preloader = Preloader(backend, warm: (_) async {});
    final cells = Future.wait([
      for (var i = 0; i < 10; i++) preloader.cell('g$i'),
    ]);
    gate.completeError(offline);
    await cells;
    expect(backend.fetched, isNot(contains('g3')));
    backend.faceGate = null;
    await preloader.cell('g9');
    expect(backend.fetched, containsAll(['g9', 'photo 0']));
  });

  testWidgets('a game starts with the picture cache within its limit', (
    tester,
  ) async {
    await openApp(tester);
    backend.calls.clear();
    await tester.tap(find.text('2 min'));
    await settle(tester);
    expect(backend.calls, ['prune']);
    expect(find.text('Ready to play'), findsOneWidget);
  });

  testWidgets('the most likely person comes first', (tester) async {
    backend.likeChen = 'g1';
    await openGame(tester, faces: 2);
    await finish(tester);
    for (final (id, first, last) in [
      ('g0', 'Alice', 'Chen'),
      ('g1', 'Chen', 'Alice'),
    ]) {
      await tester.tap(
        find.descendant(
          of: find.byKey(ValueKey('review $id')),
          matching: find.text('Name'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text(first)).dy,
        lessThan(tester.getTopLeft(find.text(last)).dy),
      );
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('a face is blurry before it is sharp, and tried again', (
    tester,
  ) async {
    Finder shows(String path) => find.byWidgetPredicate(
      (widget) => widget is Image && '${widget.image}'.contains("'$path'"),
    );
    final answers = [Completer<String>(), Completer<String>()];
    var asked = 0;
    Future<void> open({required bool quick}) => tester.pumpWidget(
      MaterialApp(
        home: FetchedImage(
          key: UniqueKey(),
          id: 'g1',
          fetch: () => answers[asked++].future,
          fetchQuick: () =>
              quick ? Future.value('blurry') : Future.error(offline),
        ),
      ),
    );

    await open(quick: true);
    await tester.pump();
    expect(shows('blurry'), findsOneWidget);
    answers[0].complete('sharp');
    await tester.pump();
    await tester.pump();
    expect(shows('sharp'), findsOneWidget);

    answers[0] = Completer();
    asked = 0;
    await open(quick: false);
    answers[0].completeError(offline);
    await tester.pump();
    await tester.pump();
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    answers[1].complete('late');
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(shows('late'), findsOneWidget);
  });

  test('faces that left the grid do not hold up the others', () async {
    final gate = backend.faceGate = Completer<void>();
    final preloader = Preloader(backend, warm: (_) async {});
    final gone = [for (var i = 0; i < 9; i++) preloader.face('g$i')];
    final outcomes = Future.wait([
      for (final face in gone) face.then((_) => true, onError: (_) => false),
    ]);
    await Future<void>.delayed(Duration.zero);
    preloader.keepOnly({'g20'});
    final here = preloader.face('g20');
    gate.complete();
    expect(await here, 'g20');
    // Only the three that had begun.
    expect(await outcomes, [
      true, true, true, false, false, false, false, false, false, //
    ]);
    expect(backend.fetched, isNot(contains('g3')));
    // One that comes back with an undo is fetched after all.
    expect(await preloader.face('g3'), 'g3');
  });

  test('a face that could not be prepared is fetched when shown', () async {
    backend.faceErrors.add(const AppError(kind: ErrorKind.other, message: ''));
    final preloader = Preloader(backend, warm: (_) async {});
    await preloader.cell('g1');
    expect(await preloader.face('g1'), 'g1');
  });

  testWidgets('a face that failed in the background is fetched on return', (
    tester,
  ) async {
    var online = false;
    var asked = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: FetchedImage(
          id: 'g1',
          fetch: () {
            asked++;
            return online ? Future.value('back') : Future.error(offline);
          },
        ),
      ),
    );
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump(const Duration(minutes: 5));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 10));
    }
    expect(asked, 5); // It has given up.

    online = true;
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    await tester.pump();
    expect(asked, 6);
    expect(find.byIcon(Icons.broken_image_outlined), findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });

  void go(WidgetTester tester, List<AppLifecycleState> states) =>
      states.forEach(tester.binding.handleAppLifecycleStateChanged);
  const leave = [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ];
  const comeBack = [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ];

  testWidgets('what fails while the user is away is done again on return', (
    tester,
  ) async {
    var tries = 0;
    var gate = Completer<String>();
    Object? outcome;
    final fetches = SharedFetches();
    Future<String> fetch() {
      tries++;
      return gate.future;
    }

    fetches('a', fetch).then((path) => outcome = path).ignore();
    fetches('a', fetch).ignore();
    go(tester, leave);
    gate.completeError(offline);
    gate = Completer();
    await tester.pump(const Duration(hours: 1));
    expect((tries, outcome), (1, null));

    // Also when it fails only after the return, and when the user leaves again.
    go(tester, comeBack);
    await tester.pump();
    expect(tries, 2);
    go(tester, leave);
    go(tester, comeBack);
    gate.completeError(offline);
    gate = Completer()..complete('path');
    await tester.pump();
    await tester.pump();
    expect((tries, outcome), (3, 'path'));
  });

  testWidgets('nothing is kept running for fetches that wait for the user', (
    tester,
  ) async {
    final kept = <Object?>[];
    device(tester, (call) {
      if (call.method == 'keepRunning') kept.add(call.arguments);
      return null;
    });
    final gates = [Completer<String>(), Completer<String>()];
    var online = false;
    final fetches = SharedFetches();
    keepFetching(
      Future.wait([
        for (final (i, gate) in gates.indexed)
          fetches('$i', () => online ? Future.value('path') : gate.future),
      ]),
    ).ignore();
    go(tester, leave);
    gates[0].completeError(offline);
    await tester.pump(const Duration(seconds: 10));
    expect(kept, [true], reason: 'the other one goes on');
    gates[1].completeError(offline);
    await tester.pump(const Duration(seconds: 10));
    expect(kept, [true, false]);
    online = true;
    go(tester, comeBack);
    await tester.pump();
    expect(kept.last, false);
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('other failures are passed on', (tester) async {
    const refused = AppError(kind: ErrorKind.other, message: 'no');
    await expectLater(
      despiteLeaving(() => Future<void>.error(offline)),
      throwsA(offline),
    );
    go(tester, leave);
    await expectLater(
      despiteLeaving(() => Future<void>.error(refused)),
      throwsA(refused),
    );
    go(tester, comeBack);
  });

  testWidgets('a sync goes on when the player comes back', (tester) async {
    backend.syncErrors.addAll([offline, offline]);
    final processing = Processing(backend, settings);
    go(tester, leave);
    final done = processing.sync();
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(processing.isBusy, isTrue);
    expect(processing.error, isNull);
    go(tester, comeBack);
    await done;
    expect(processing.isBusy, isFalse);
    expect((processing.error, processing.syncFailed), (null, false));
    expect(backend.calls.where((call) => call == 'sync'), hasLength(3));
  });

  testWidgets('a stopped search for faces does not go on after a return', (
    tester,
  ) async {
    final gate = backend.indexGate = Completer<void>();
    final processing = Processing(backend, settings);
    final done = processing.index();
    await tester.pump();
    processing.cancelIndexing();
    go(tester, leave);
    gate.completeError(offline);
    await tester.pump();
    go(tester, comeBack);
    await done;
    expect((processing.isBusy, processing.error), (false, null));
    expect(backend.calls.where((call) => call == 'index'), hasLength(1));

    // The next one is not stopped.
    backend.indexGate = null;
    await processing.index();
    expect(backend.calls.where((call) => call == 'index'), hasLength(2));
  });

  testWidgets('a picture that could not be loaded is tried again', (
    tester,
  ) async {
    final gate = backend.photoGate = Completer<void>();
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoScreen(
          backend: backend,
          groupIds: const ['g0'],
          favourites: Favourites(),
        ),
      ),
    );
    await tester.pump();
    gate.completeError(offline);
    await tester.pump();
    await tester.pump();
    expect(find.text('Only a preview could be loaded.'), findsOneWidget);
    backend.photoGate = null;
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(find.text('Only a preview could be loaded.'), findsNothing);
  });

  Score scored(int faces, {DateTime? at}) => Score(
    at: at,
    played: const Duration(minutes: 2),
    facesSorted: faces,
    photosSorted: faces,
    peopleSorted: 1,
    newPeople: 0,
    facesIgnored: 0,
    merges: 0,
    skipped: 0,
    corrections: 0,
    decisions: faces,
    length: GameLength.twoMinutes,
  );

  test('the best runs are kept, however old', () {
    settings.addScore(scored(99));
    for (var i = 0; i < 80; i++) {
      settings.addScore(scored(1));
    }
    expect(settings.scores.last.facesSorted, 99);
    // The newest ones, the best, and its nine runners-up.
    expect(settings.scores, hasLength(60));
  });

  testWidgets('the timeline follows what is saved', (tester) async {
    backend = FakeBackend(faces: 3);
    await openApp(tester);
    expect(find.text('0 named, 3 to go'), findsOneWidget);
    await tester.tap(find.text('No limit'));
    await settle(tester);
    await tester.tap(find.text('Start game'));
    await settle(tester);
    await drag(tester, cell(0), find.byKey(const ValueKey('Ignore')));
    await finish(tester);
    await tester.tap(find.text('Name').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save 2 changes to Ente'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go on'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('1 named, 1 to go'), findsOneWidget);
    await tester.tap(find.text('Timeline'));
    await tester.pumpAndSettle();
    expect(find.text('1 face named, 1 ignored'), findsOneWidget);
    expect(find.text('face left to name'), findsOneWidget);
    expect(find.text('Today: 1'), findsOneWidget);
    expect(settings.timeline.days.single.before, 3);
  });

  testWidgets('a touch on the timeline tells the count of a day', (
    tester,
  ) async {
    settings
      ..countLeft(30, at: DateTime(2026, 12, 1))
      ..countLeft(20, at: DateTime(2026, 12, 5))
      ..countLeft(26, at: DateTime(2026, 12, 9));
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: TimelineScreen(
          timeline: settings.timeline,
          today: DateTime(2026, 12, 10),
        ),
      ),
    );
    expect(find.text('Today: 26'), findsOneWidget);
    expect(find.text('6 more faces to name'), findsOneWidget);
    expect(find.text('10 faces fewer to name'), findsOneWidget);
    expect(find.text('First count of your faces'), findsOneWidget);
    // Nothing changed on the 7th.
    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('chart'))) +
          const Offset(69, 0),
    );
    await tester.pump();
    expect(find.text('7 Dec: 20'), findsOneWidget);
  });

  testWidgets('the timeline counts only what was read to the end', (
    tester,
  ) async {
    settings.unsaved = [
      const UnsavedFaces(
        Change(
          target: Target.newPerson(name: 'Dora'),
          groupIds: ['g1', 'g2'],
        ),
      ),
    ];
    backend.syncErrors.addAll([offline, offline]);
    await openApp(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(settings.timeline.named, 2, reason: 'saved from an earlier game');
    expect(settings.timeline.left, isNull);
    await tester.tap(find.byIcon(Icons.sync));
    await tester.pumpAndSettle();
    expect(settings.timeline.named, 2);
    expect(settings.timeline.left, 28);
    settings.clearAccount();
    expect(settings.timeline.days, isEmpty);
  });

  test('the timeline begins with the games that are still known', () {
    final at = DateTime(2026, 12, 3, 20);
    settings
      ..addScore(scored(5, at: at))
      ..addScore(scored(4, at: at))
      ..addScore(scored(3));
    expect(settings.timeline.days.single.named, 9);
    settings.countLeft(40, at: at);
    settings.addScore(scored(7, at: at));
    expect(settings.timeline.named, 9, reason: 'counted when saved, not twice');
  });

  testWidgets('the score says how far the best run is', (tester) async {
    settings.addScore(scored(30));
    phone(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: ScoreScreen(
          backend: backend,
          settings: settings,
          score: scored(12),
          before: Leaderboard.of(settings.scores, GameLength.twoMinutes),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Number 2 of 2'), findsOneWidget);
    expect(find.text('1,800 short of your best.'), findsOneWidget);
    expect(find.byType(Confetti), findsNothing);
  });
}

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../src/rust/error.dart';
import 'device.dart';

bool isOffline(Object error) =>
    error is AppError && error.kind == ErrorKind.offline;

/// Android cuts the network of an app that the user has left. If that is why this
/// work fails, it is done again once the user is back, as often as it takes. Any
/// other failure is passed on.
///
/// Everything that is read from Ente goes through here. The work must do no harm
/// when it is repeated.
Future<T> despiteLeaving<T>(Future<T> Function() work) async {
  final presence = _Presence.instance;
  while (true) {
    final absences = presence.absences;
    final wasAway = presence.isAway;
    _active++;
    try {
      return await work();
    } catch (error) {
      final left = wasAway || presence.absences != absences;
      if (!left || !isOffline(error)) rethrow;
    } finally {
      _active--;
    }
    _waiting++;
    await presence.back;
    _waiting--;
  }
}

/// Work of [despiteLeaving] that is going on, and that waits for the user.
int _active = 0, _waiting = 0;

/// Lets fetches go on while the user is elsewhere, until [done]. If all of them
/// have failed and wait for the user, nothing is kept running for them meanwhile.
Future<void> keepFetching(Future<void> done) async {
  var isDone = false;
  final end = done.whenComplete(() => isDone = true);
  while (!isDone) {
    await Device.keepRunning(() async {
      final stuck = Completer<void>();
      // Not at once: another fetch may be about to begin.
      final check = Timer.periodic(const Duration(seconds: 5), (_) {
        if (_waiting > 0 && _active == 0 && !stuck.isCompleted) {
          stuck.complete();
        }
      });
      try {
        await Future.any([end, stuck.future]);
      } finally {
        check.cancel();
      }
    });
    if (!isDone) await Future.any([end, _Presence.instance.back]);
  }
}

/// Runs one fetch for everybody who asks for the same thing meanwhile.
class SharedFetches {
  final Map<String, Future<String>> _running = {};

  Future<String> call(String what, Future<String> Function() fetch) =>
      _running.putIfAbsent(
        what,
        () => despiteLeaving(fetch).whenComplete(() {
          _running.remove(what);
        }),
      );
}

/// Fetches something for a widget. After a failure it tries again a few times, as
/// often only the connection was gone for a moment, and whenever the user comes
/// back to the app, maybe from turning the Wi-Fi on.
class PatientFetch {
  PatientFetch(this._fetch, {required this.onPath, required this.onFailure}) {
    _lifecycle = AppLifecycleListener(onResume: _resumed);
    _load();
  }

  static const _pause = Duration(seconds: 10);
  static const _mostTries = 5;

  final Future<String> Function() _fetch;

  /// Neither is called after [dispose]. Both may be called at once.
  final void Function(String path) onPath;
  final void Function() onFailure;

  late final AppLifecycleListener _lifecycle;
  Timer? _again;
  int _tries = 0;
  bool _failed = false, _disposed = false;

  void _load() {
    _tries++;
    _failed = false;
    _fetch().then(
      (path) {
        if (!_disposed) onPath(path);
      },
      onError: (_) {
        if (_disposed) return;
        _failed = true;
        if (_tries < _mostTries) _again = Timer(_pause, _load);
        onFailure();
      },
    );
  }

  void _resumed() {
    _tries = 0;
    if (!_failed) return;
    _again?.cancel();
    _load();
  }

  void dispose() {
    _disposed = true;
    _again?.cancel();
    _lifecycle.dispose();
  }
}

/// Whether the user is in the app, and how often they have left it.
class _Presence with WidgetsBindingObserver {
  _Presence._() {
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    if (binding.lifecycleState case final state?) {
      didChangeAppLifecycleState(state);
    }
  }

  static final instance = _Presence._();

  int absences = 0;
  Completer<void>? _return;

  bool get isAway => _return != null;
  Future<void> get back => _return?.future ?? Future.value();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _return?.complete();
        _return = null;
      case AppLifecycleState.hidden || AppLifecycleState.paused when !isAway:
        absences++;
        _return = Completer();
      default:
        // Inactive: something lies over the app, which is still there.
        break;
    }
  }
}

import 'package:flutter/foundation.dart';

import 'backend.dart';
import 'connection.dart';
import 'device.dart';
import 'settings.dart';
import 'unsaved.dart';

enum Activity { none, syncing, indexing, maintaining }

/// Runs syncing and on-device face recognition, one at a time, and remembers how
/// far they got so that any screen can show it.
class Processing extends ChangeNotifier {
  Processing(this.backend, this.settings) {
    backend.includeHidden(settings.includeHidden);
  }

  final Backend backend;
  final Settings settings;

  /// After so many refusals a change is given up. Its faces come up again.
  static const _mostFailures = 3;

  Activity activity = Activity.none;
  EngineStatus? status;

  /// Every group without a name, also those that are left out of games.
  List<FaceGroup> unsorted = const [];
  String? error;
  bool needsConsent = false;

  /// Whether the user has asked the current search for faces to stop.
  bool _stopping = false;

  /// Whether the last sync did not get to the end, so that what is here may be
  /// only a part.
  bool syncFailed = false;

  /// What is going on, in words, and how far along (null if unknown).
  String detail = '';
  double? progress;

  bool get isBusy => activity != Activity.none;

  Future<void> includeHidden(bool include) {
    settings.includeHidden = include;
    backend.includeHidden(include);
    return refreshStatus();
  }

  int _refreshes = 0;

  Future<void> refreshStatus() async {
    // What an earlier one finds may be out of date by now.
    final number = ++_refreshes;
    try {
      final groups = await backend.groups(minPhotos: 1);
      final found = await backend.status();
      if (number != _refreshes) return;
      status = found;
      unsorted = groups;
      // Not while only a part is here, as after a reset of the face data.
      if (!syncFailed && status!.filesWithFaceData > 0) {
        settings.countLeft(groups.length);
      }
    } catch (failure) {
      if (number != _refreshes) return;
      error = describeError(failure);
    }
    notifyListeners();
  }

  Future<void> sync({int? cacheLimitBytes}) => _run(Activity.syncing, () async {
    syncFailed = true;
    if (cacheLimitBytes != null) await backend.prunePictures(cacheLimitBytes);
    try {
      await _syncOnce();
    } on AppError catch (failure) {
      if (!isOffline(failure)) rethrow;
      // Often a hiccup, as when the phone changes networks. What was read until
      // then is kept.
      _report('Trying to reach Ente again', 0, 0);
      await Future<void>.delayed(const Duration(seconds: 3));
      await _syncOnce();
    }
    syncFailed = false;
  });

  /// Finishes saving a game that was cut short, such as by Android closing the
  /// app. Doing it twice does no harm: Ente's side is looked at first.
  Future<void> _saveUnsaved() async {
    final left = settings.unsaved;
    final total = left.length;
    for (final unsaved in [...left]) {
      _report('Saving the rest of your last game', total - left.length, total);
      try {
        final applied = await unsaved.save(backend);
        if (unsaved is UnsavedFaces && applied == Applied.saved) {
          settings.addSorted(unsaved.change);
        }
        left.remove(unsaved);
      } on AppError catch (failure) {
        if (failure.kind == ErrorKind.busy) {
          // Not a refusal: it stays for the next sync, however often.
          error = describeError(failure);
          continue;
        }
        if (failure.kind != ErrorKind.other) rethrow;
        final at = left.indexOf(unsaved);
        final again = unsaved.failedAgain();
        if (again.failures < _mostFailures) {
          left[at] = again;
        } else {
          left.removeAt(at);
        }
        error = 'Part of your last game is not saved: ${failure.message}';
      }
      settings.unsaved = left;
    }
  }

  Future<void> _syncOnce() async {
    await _saveUnsaved();
    await for (final event in backend.sync()) {
      switch (event) {
        case SyncEvent_Progress(:final stage, :final done, :final total):
          _report(
            switch (stage) {
              SyncStage.albums => 'Reading your albums',
              SyncStage.faceData => 'Downloading face data',
              SyncStage.people => 'Reading people',
              SyncStage.grouping => 'Grouping faces',
            },
            done,
            total,
          );
        case SyncEvent_Failed(:final error):
          throw error;
        case SyncEvent_Done():
          break;
      }
    }
  }

  /// Turns on face recognition for the account, then reads the library.
  Future<void> giveConsent() async {
    try {
      await despiteLeaving(() => Device.keepRunning(backend.giveConsent));
      needsConsent = false;
    } catch (failure) {
      error = describeError(failure);
      notifyListeners();
      return;
    }
    await sync();
  }

  Future<void> index() => _run(Activity.indexing, () async {
    // This is done again if the network was cut off while the user was away, but
    // that must not undo a stop.
    if (_stopping) return;
    Device.keepScreenOn(true);
    try {
      await for (final event in backend.index()) {
        switch (event) {
          case IndexEvent_Models(:final downloaded, :final total):
            detail = 'Downloading recognition models';
            progress = total == null || total == BigInt.zero
                ? null
                : downloaded / total;
            notifyListeners();
          case IndexEvent_Files(:final done, :final total):
            _report('Scanning pictures', done, total);
          case IndexEvent_Failed(:final error):
            throw error;
          case IndexEvent_Done():
            break;
        }
      }
    } finally {
      Device.keepScreenOn(false);
    }
  });

  void cancelIndexing() {
    _stopping = true;
    backend.cancelIndexing();
    detail = 'Stopping after this picture';
    notifyListeners();
  }

  Future<void> maintain(String what, Future<void> Function() work) =>
      _run(Activity.maintaining, () {
        detail = what;
        notifyListeners();
        return work();
      });

  Future<void> _run(Activity what, Future<void> Function() work) async {
    if (isBusy) return;
    activity = what;
    _stopping = false;
    error = null;
    detail = '';
    progress = null;
    notifyListeners();
    try {
      // Nothing is kept running while it waits for the user.
      await despiteLeaving(() => Device.keepRunning(work));
    } catch (failure) {
      if (failure is AppError && failure.kind == ErrorKind.consentRequired) {
        needsConsent = true;
      } else {
        error = describeError(failure);
      }
    }
    activity = Activity.none;
    await refreshStatus();
  }

  void _report(String what, int done, int total) {
    detail = total == 0 ? what : '$what: $done of $total';
    progress = total == 0 ? null : done / total;
    notifyListeners();
  }
}

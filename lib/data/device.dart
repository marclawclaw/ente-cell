import 'dart:async';

import 'package:flutter/services.dart';

/// What Android lets this app do while the user is elsewhere.
class BackgroundUse {
  const BackgroundUse({
    required this.batteryOptimised,
    required this.restricted,
    required this.dataSaved,
  });

  /// Whether Android may cut off the network and the processor once the screen has
  /// been off for a while.
  final bool batteryOptimised;

  /// Whether the user, or Android itself, forbade working in the background.
  final bool restricted;

  /// Whether Data Saver keeps this app off mobile data in the background.
  final bool dataSaved;
}

/// Where the user can change that.
enum BackgroundFix { battery, app, data }

/// Small things only Android can do.
abstract final class Device {
  static const _channel = MethodChannel('people_game/device');

  /// Recognising faces takes long, and Android would pause it with the screen off.
  /// Nothing waits for this or fails with it.
  static void keepScreenOn(bool on) =>
      _channel.invokeMethod<void>('keepScreenOn', on).ignore();

  /// None if it cannot be told.
  static Future<BackgroundUse?> backgroundUse() async {
    try {
      final found = await _channel.invokeMapMethod<String, bool>(
        'backgroundUse',
      );
      if (found == null) return null;
      return BackgroundUse(
        batteryOptimised: found['batteryOptimised']!,
        restricted: found['restricted']!,
        dataSaved: found['dataSaved']!,
      );
    } on MissingPluginException {
      return null;
    }
  }

  /// Opens the question or the page of Android that is about this.
  static void fixBackground(BackgroundFix what) =>
      _channel.invokeMethod<void>('fixBackground', what.name).ignore();

  static int _running = 0;
  static Timer? _renewal;

  /// Lets this work go on when the user leaves the app meanwhile. Android would
  /// soon cut off its network otherwise.
  static Future<T> keepRunning<T>(Future<T> Function() work) async {
    if (_running++ == 0) {
      _keepRunning(true);
      // The processor is only kept awake for half an hour at a time.
      _renewal = Timer.periodic(
        const Duration(minutes: 10),
        (_) => _keepRunning(true),
      );
    }
    try {
      return await work();
    } finally {
      if (--_running == 0) {
        _renewal?.cancel();
        _keepRunning(false);
      }
    }
  }

  static void _keepRunning(bool on) =>
      _channel.invokeMethod<void>('keepRunning', on).ignore();
}

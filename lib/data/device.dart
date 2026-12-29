import 'package:flutter/services.dart';

/// Small things only Android can do.
abstract final class Device {
  static const _channel = MethodChannel('people_game/device');

  /// Recognising faces takes long, and Android would pause it with the screen off.
  /// Nothing waits for this or fails with it.
  static void keepScreenOn(bool on) =>
      _channel.invokeMethod<void>('keepScreenOn', on).ignore();

  static int _running = 0;

  /// Lets this work go on when the user leaves the app meanwhile. Android would
  /// soon cut off its network otherwise.
  static Future<T> keepRunning<T>(Future<T> Function() work) async {
    if (_running++ == 0) _keepRunning(true);
    try {
      return await work();
    } finally {
      if (--_running == 0) _keepRunning(false);
    }
  }

  static void _keepRunning(bool on) =>
      _channel.invokeMethod<void>('keepRunning', on).ignore();
}

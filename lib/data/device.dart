import 'package:flutter/services.dart';

/// Small things only Android can do.
abstract final class Device {
  static const _channel = MethodChannel('people_game/device');

  /// Recognising faces takes long, and Android would pause it with the screen off.
  /// Nothing waits for this or fails with it.
  static void keepScreenOn(bool on) =>
      _channel.invokeMethod<void>('keepScreenOn', on).ignore();
}

import 'package:flutter/services.dart';

/// Small Android-only helpers implemented in MainActivity.kt.
class NativeBridge {
  static const MethodChannel _ch = MethodChannel('zeb.streamvpn/native');

  Future<bool> isInstalled(String pkg) async {
    try {
      return (await _ch.invokeMethod<bool>('isInstalled', {'package': pkg})) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> launchApp(String pkg) async {
    try {
      return (await _ch.invokeMethod<bool>('launchApp', {'package': pkg})) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> requestNotificationPermission() async {
    try {
      await _ch.invokeMethod<void>('requestNotificationPermission');
    } catch (_) {}
  }

  Future<bool> isIgnoringBatteryOptimizations() async {
    try {
      return (await _ch.invokeMethod<bool>('isIgnoringBattery')) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> requestIgnoreBatteryOptimizations() async {
    try {
      await _ch.invokeMethod<void>('requestIgnoreBattery');
    } catch (_) {}
  }
}

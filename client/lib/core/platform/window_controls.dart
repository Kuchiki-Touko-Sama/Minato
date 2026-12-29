import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Lightweight bridge to the native Win32 runner frameless window controls.
/// Safe no-op outside Windows desktop (e.g. widget tests).
class WindowControls {
  WindowControls._();

  static const MethodChannel _channel = MethodChannel('com.rklab/window');
  static bool _listenerInstalled = false;

  static final ValueNotifier<bool> isMaximized = ValueNotifier<bool>(false);

  static bool get isSupported => !kIsWeb && Platform.isWindows;

  static Future<void> init() async {
    if (!isSupported) return;
    if (!_listenerInstalled) {
      _listenerInstalled = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onMaximizedChanged' && call.arguments is bool) {
          isMaximized.value = call.arguments as bool;
        }
      });
    }
    try {
      final maxed = await _channel.invokeMethod<bool>('isMaximized');
      if (maxed != null) isMaximized.value = maxed;
    } catch (_) {}
  }

  static Future<void> minimize() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('minimize');
    } catch (_) {}
  }

  static Future<void> toggleMaximize() async {
    if (!isSupported) return;
    try {
      final maxed = await _channel.invokeMethod<bool>('toggleMaximize');
      if (maxed != null) isMaximized.value = maxed;
    } catch (_) {}
  }

  static Future<void> close() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('close');
    } catch (_) {}
  }

  static Future<void> startDrag() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('startDrag');
    } catch (_) {}
  }

  static Future<void> startResizeTop() async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod<void>('startResizeTop');
    } catch (_) {}
  }
}

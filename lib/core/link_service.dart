import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// Foreground service ya Android inayozuia mfumo kusimamisha muunganisho.
/// Windows haihitaji kitu (app inaendelea ikiwa imeminimize).
class LinkService {
  static const MethodChannel _ch = MethodChannel('penguin/connection');

  static Future<void> askPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await Permission.notification.request();
    } catch (_) {}
  }

  static Future<void> show(String text) => _call('start', {'text': text});
  static Future<void> stop() => _call('stop');
  static Future<void> moveToBack() => _call('moveToBack');

  static Future<void> _call(String method, [Map<String, Object?>? args]) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod<void>(method, args);
    } catch (_) {}
  }
}

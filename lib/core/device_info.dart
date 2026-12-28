import 'dart:io';

import 'package:flutter/services.dart';

import 'capabilities.dart';
import 'radio.dart';

/// Gundua uwezo wa kifaa hiki. [receive] inaamuliwa na mwitaji (folda ya kuhifadhi).
Future<Capabilities> detectCapabilities({required bool receive}) async {
  final sdk = await RadioService.sdkInt();
  var send = true;
  if (Platform.isAndroid) {
    // Baadhi ya vifaa (mf. TV box) havina kichagua faili: havitaweza kutuma.
    try {
      const ch = MethodChannel('penguin/files');
      send = (await ch.invokeMethod<bool>('canPickFiles')) ?? true;
    } catch (_) {}
  }
  return Capabilities(
    platform: Platform.isWindows ? 'windows' : (Platform.isAndroid ? 'android' : Platform.operatingSystem),
    sdk: sdk,
    send: send,
    receive: receive,
    folders: Platform.isWindows,
    contacts: Platform.isAndroid,
    protocols: const <String>['http', 'udp', 'hotspot', 'xfer2'],
  );
}

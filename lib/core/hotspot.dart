import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class HotspotInfo {
  HotspotInfo(this.ssid, this.password);
  final String ssid;
  final String? password;

  /// Maandishi ya QR ambayo kamera ya simu nyingi huyatambua kama Wi-Fi.
  String get wifiQr {
    String esc(String v) => v.replaceAllMapped(
        RegExp(r'([\;,:"])'), (m) => '\\${m.group(1)}');
    if (password == null || password!.isEmpty) {
      return 'WIFI:T:nopass;S:${esc(ssid)};;';
    }
    return 'WIFI:T:WPA;S:${esc(ssid)};P:${esc(password!)};;';
  }
}

class HotspotException implements Exception {
  HotspotException(this.code, [this.detail]);
  final String code;
  final String? detail;

  String get text {
    switch (code) {
      case 'permission':
        return 'Ruhusa inahitajika (Location / Nearby devices), na Location (GPS) iwe imewashwa. Ruhusu kwenye settings za app.';
      case 'unsupported':
        return 'Kifaa hiki hakiungi mkono hotspot ya ndani (inahitaji Android 8 au zaidi).';
      case 'hotspot_failed':
        return 'Imeshindwa kuwasha hotspot. Zima hotspot ya kawaida na Wi-Fi tethering kisha jaribu tena. (${detail ?? ''})';
      default:
        return 'Hitilafu ya hotspot: ${detail ?? code}';
    }
  }
}

/// Hotspot ya ndani ya Android (LocalOnlyHotspot): haitoi internet, inatosha kuunganisha vifaa.
class HotspotService {
  static const MethodChannel _ch = MethodChannel('penguin/hotspot');

  /// Hotspot inayoendelea sasa (inabaki hata ukitoka kwenye skrini).
  static HotspotInfo? current;

  static bool get supported => Platform.isAndroid;

  static Future<HotspotInfo> start() async {
    if (!supported) throw HotspotException('unsupported');
    await [Permission.locationWhenInUse, Permission.nearbyWifiDevices].request();
    try {
      final m = await _ch.invokeMapMethod<String, dynamic>('start');
      final ssid = m?['ssid']?.toString();
      if (ssid == null || ssid.isEmpty) throw HotspotException('hotspot_failed', 'no_ssid');
      current = HotspotInfo(ssid, m?['password']?.toString());
      return current!;
    } on PlatformException catch (e) {
      throw HotspotException(e.code, e.message);
    }
  }

  static Future<void> stop() async {
    current = null;
    if (!supported) return;
    try {
      await _ch.invokeMethod<void>('stop');
    } catch (_) {}
  }
}

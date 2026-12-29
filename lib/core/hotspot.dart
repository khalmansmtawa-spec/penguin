import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'i18n.dart';
import 'wifi_windows.dart';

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
        return tr('Ruhusa inahitajika (Location / Nearby devices), na Location (GPS) iwe imewashwa. Ruhusu kwenye settings za app.');
      case 'unsupported':
        return tr('PENGUIN imejaribu njia zote za kuwasha hotspot kiotomatiki lakini simu hii imezuia. Washa hotspot ya simu kwa mkono (Settings > Hotspot), PENGUIN itaigundua yenyewe.');
      case 'write_settings':
        return tr('Ruhusu PENGUIN "Modify system settings" kwenye ukurasa uliofunguka, rudi kwenye app, kisha bonyeza JARIBU TENA.');
      case 'wifi_off':
        return tr('Wi-Fi imezimwa na haikuweza kuwashwa. Washa Wi-Fi (au zima Airplane mode) kisha bonyeza JARIBU TENA.');
      case 'no_wifi':
        return tr('Kifaa hiki hakina kadi ya Wi-Fi.');
      case 'location_off':
        return tr('Location (GPS) imezimwa. Washa Location kisha bonyeza JARIBU TENA.');
      case 'join_failed':
        return tr('Imeshindwa kuunganika kwenye hotspot ya POKEA. Hakikisha OTP ni sahihi na POKEA imefunguliwa karibu.');
      case 'hotspot_failed':
        return tr('Imeshindwa kuwasha hotspot. Zima hotspot ya kawaida na Wi-Fi tethering kisha jaribu tena. ({0})', [detail ?? '']);
      default:
        return tr('Hitilafu ya hotspot: {0}', [detail ?? code]);
    }
  }
}

/// Hotspot ya ndani ya Android (LocalOnlyHotspot): haitoi internet, inatosha kuunganisha vifaa.
class HotspotService {
  static const MethodChannel _ch = MethodChannel('penguin/hotspot');

  /// Hotspot inayoendelea sasa (inabaki hata ukitoka kwenye skrini).
  static HotspotInfo? current;

  static bool get supported => Platform.isAndroid;

  /// Hotspot ya simu iliyowashwa sasa (na mtumiaji au app), kama inasomeka.
  static Future<HotspotInfo?> currentAp() async {
    if (!Platform.isAndroid) return null;
    try {
      final m = await _ch.invokeMapMethod<String, dynamic>('currentAp');
      final ssid = m?['ssid']?.toString();
      if (ssid == null || ssid.isEmpty) return null;
      return HotspotInfo(ssid, m?['password']?.toString());
    } catch (_) {
      return null;
    }
  }

  /// Kweli kama hotspot ya simu (yoyote) imewashwa.
  static Future<bool> apActive() async {
    if (!Platform.isAndroid) return false;
    try {
      return (await _ch.invokeMethod<bool>('apActive')) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Fungua ukurasa wa hotspot wa simu ili mtumiaji agonge swichi mara moja.
  static Future<void> openTetherSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod<bool>('openTetherSettings');
    } catch (_) {}
  }

  /// Kweli kama hotspot ya kawaida (Android 5-7) imewashwa na PENGUIN.
  static Future<bool> legacyActive() async {
    if (!Platform.isAndroid) return false;
    try {
      return (await _ch.invokeMethod<bool>('legacyActive')) ?? false;
    } catch (_) {
      return false;
    }
  }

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

  /// Wi-Fi Direct yenye jina/password zinazojulikana (Android 10+).
  /// Inaruhusu kifaa cha TUMA kuunganika kwa OTP tu, bila QR.
  static bool get otpSupported => Platform.isAndroid;

  /// POKEA: washa hotspot ambayo password yake inatokana na [otp].
  /// Inarudisha null ikifanikiwa, au msimbo wa kosa (mf. 'unsupported', 'permission').
  static Future<String?> startOtp(String ssid, String passphrase) async {
    if (!otpSupported) return 'unsupported';
    await [Permission.locationWhenInUse, Permission.nearbyWifiDevices].request();
    try {
      await _ch.invokeMethod<void>('startOtp', {'ssid': ssid, 'pass': passphrase});
      return null;
    } on PlatformException catch (e) {
      return e.code;
    }
  }

  static Future<void> stopOtp() async {
    if (Platform.isWindows) await WifiWindows.stopHotspot();
    if (!otpSupported) return;
    try {
      await _ch.invokeMethod<void>('stopOtp');
    } catch (_) {}
  }

  /// TUMA (Android): jiunganishe kwenye hotspot ya OTP. Mfumo unaonyesha kisanduku
  /// kimoja cha kuruhusu; Android hairuhusu app kuunganisha Wi-Fi bila ruhusa ya mtumiaji.
  /// Inarudisha null ikifanikiwa, au msimbo wa kosa.
  static Future<String?> joinOtp(String ssid, String passphrase) async {
    if (!otpSupported) return 'unsupported';
    await [Permission.locationWhenInUse, Permission.nearbyWifiDevices].request();
    try {
      await _ch.invokeMethod<void>('joinOtp', {'ssid': ssid, 'pass': passphrase});
      return null;
    } on PlatformException catch (e) {
      return e.code;
    }
  }

  /// Lazimisha data ipite kwenye Wi-Fi hata kama haina internet.
  static Future<void> bindWifi() async {
    if (!otpSupported) return;
    try {
      await _ch.invokeMethod<void>('bindWifi');
    } catch (_) {}
  }

  static Future<void> leaveOtp() async {
    if (!otpSupported) return;
    try {
      await _ch.invokeMethod<void>('leaveOtp');
    } catch (_) {}
  }

  /// Majina ya Wi-Fi yanayoonekana sasa (Android). Orodha tupu kama haikuweza kusomwa.
  static Future<List<String>> scanSsids() async {
    if (!Platform.isAndroid) return <String>[];
    try {
      final l = await _ch.invokeListMethod<String>('scanSsids');
      return l ?? <String>[];
    } catch (_) {
      return <String>[];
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

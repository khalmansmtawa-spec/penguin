import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'wifi_windows.dart';
import 'i18n.dart';

/// Kuwasha njia ya wireless inayohitajika (Wi-Fi na Location) kwa kadri mfumo unavyoruhusu.
///
/// Android: inajaribu kuwasha Wi-Fi yenyewe; Android 10+ hairuhusu hivyo kimya kimya, kwa hiyo
/// inafungua kisanduku cha Wi-Fi cha mfumo, inasubiri mtumiaji agonge swichi, kisha inaendelea.
/// Windows: inawasha redio ya Wi-Fi yenyewe (PowerShell / Windows Radio API).
class RadioService {
  static const MethodChannel _ch = MethodChannel('penguin/hotspot');

  static int? _sdk;

  /// Toleo la API la Android (mf. 23 = Android 6). Windows na nyingine: 0.
  static Future<int> sdkInt() async {
    if (!Platform.isAndroid) return 0;
    if (_sdk != null) return _sdk!;
    try {
      _sdk = (await _ch.invokeMethod<int>('sdkInt')) ?? 0;
    } catch (_) {
      _sdk = 0;
    }
    return _sdk!;
  }

  static Future<bool> wifiOn() async {
    if (!Platform.isAndroid) return true;
    try {
      return (await _ch.invokeMethod<bool>('wifiEnabled')) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> locationOn() async {
    if (!Platform.isAndroid) return true;
    try {
      return (await _ch.invokeMethod<bool>('locationEnabled')) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Hakikisha Wi-Fi imewashwa. Inarudisha null ikifanikiwa, au 'wifi_off' / 'no_wifi'.
  static Future<String?> ensureWifi(
      {Duration wait = const Duration(seconds: 40), void Function(String)? onStatus}) async {
    if (Platform.isAndroid) {
      if (await wifiOn()) return null;
      onStatus?.call(tr('Inawasha Wi-Fi...'));
      var how = 'panel';
      try {
        how = (await _ch.invokeMethod<String>('enableWifi')) ?? 'panel';
      } catch (_) {}
      if (how == 'panel' || how == 'settings') {
        onStatus?.call(tr('Washa Wi-Fi: gusa swichi ya Wi-Fi kwenye kisanduku kilichotokea.'));
      }
      final end = DateTime.now().add(wait);
      while (DateTime.now().isBefore(end)) {
        if (await wifiOn()) {
          await Future<void>.delayed(const Duration(seconds: 2)); // subiri Wi-Fi iwe tayari
          return null;
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      return 'wifi_off';
    }
    if (Platform.isWindows) {
      onStatus?.call(tr('Inawasha Wi-Fi ya kompyuta...'));
      return WifiWindows.ensureRadioOn();
    }
    return null;
  }

  /// Android: Location (GPS) ya mfumo lazima iwe wazi ili hotspot / kutafuta Wi-Fi vifanye kazi.
  /// Inarudisha null ikifanikiwa, au 'location_off'.
  static Future<String?> ensureLocation(
      {Duration wait = const Duration(seconds: 40), void Function(String)? onStatus}) async {
    if (!Platform.isAndroid) return null;
    if (await locationOn()) return null;
    onStatus?.call(tr('Washa Location (GPS) kwenye ukurasa uliofunguka, kisha rudi kwenye PENGUIN.'));
    try {
      await _ch.invokeMethod<bool>('openLocationSettings');
    } catch (_) {}
    final end = DateTime.now().add(wait);
    while (DateTime.now().isBefore(end)) {
      if (await locationOn()) {
        await Future<void>.delayed(const Duration(seconds: 1));
        return null;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return 'location_off';
  }
}

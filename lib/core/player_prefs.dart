import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Mipangilio ya vicheza media na kumbukumbu ya mahali video/sauti ilipoishia.
/// Inahifadhiwa kwenye faili la JSON kwenye folda ya app (haihitaji internet).
class PlayerPrefs {
  static Map<String, dynamic>? _data;
  static Timer? _saveTimer;
  static const int _maxPositions = 300;

  static Future<File?> _file() async {
    try {
      final d = await getApplicationSupportDirectory();
      return File('${d.path}${Platform.pathSeparator}player_prefs.json');
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, dynamic>> _load() async {
    final cached = _data;
    if (cached != null) return cached;
    Map<String, dynamic> out = <String, dynamic>{};
    try {
      final f = await _file();
      if (f != null && await f.exists()) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map<String, dynamic>) out = j;
      }
    } catch (_) {}
    _data = out;
    return out;
  }

  static void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 1), flush);
  }

  /// Andika mara moja (itwe app inapofungwa/skrini ya kicheza inapofungwa).
  static Future<void> flush() async {
    _saveTimer?.cancel();
    final d = _data;
    if (d == null) return;
    try {
      final f = await _file();
      if (f != null) await f.writeAsString(jsonEncode(d));
    } catch (_) {}
  }

  static Future<T> get<T>(String key, T def) async {
    final d = await _load();
    final v = d[key];
    if (v is T) return v;
    if (T == double && v is num) return v.toDouble() as T;
    return def;
  }

  static Future<void> set(String key, Object? value) async {
    final d = await _load();
    if (value == null) {
      d.remove(key);
    } else {
      d[key] = value;
    }
    _scheduleSave();
  }

  /// Mahali (ms) ambapo faili hili liliishia mara ya mwisho; 0 kama hakuna.
  static Future<int> positionMs(String path) async {
    final d = await _load();
    final m = d['positions'];
    if (m is Map) {
      final v = m[path];
      if (v is num) return v.toInt();
    }
    return 0;
  }

  static Future<void> setPositionMs(String path, int ms) async {
    final d = await _load();
    final raw = d['positions'];
    final Map<String, dynamic> m = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    m.remove(path);
    if (ms > 0) {
      m[path] = ms;
      while (m.length > _maxPositions) {
        m.remove(m.keys.first);
      }
    }
    d['positions'] = m;
    _scheduleSave();
  }
}

import 'package:flutter/services.dart';

/// Kumbukumbu ndogo ya hatua za kuunganisha vifaa. Inasaidia kujua KWA NINI muunganisho
/// umekataa (kifaa gani, Android ipi, hotspot ilionekana au la) badala ya kubahatisha.
class PgLog {
  static final List<String> _lines = <String>[];

  static void add(String msg) {
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    _lines.add('${two(t.hour)}:${two(t.minute)}:${two(t.second)} $msg');
    if (_lines.length > 200) _lines.removeRange(0, _lines.length - 200);
  }

  static String dump() => _lines.join('\n');

  static bool get isEmpty => _lines.isEmpty;

  static Future<void> copy() async {
    await Clipboard.setData(ClipboardData(text: dump()));
  }
}

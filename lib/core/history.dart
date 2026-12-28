import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class HistoryEntry {
  HistoryEntry({
    required this.name,
    required this.size,
    required this.outgoing,
    required this.ok,
    required this.time,
    this.path,
    this.peer = '',
  });

  /// Jina la kifaa kilichopokea (faili zilizotumwa).
  final String peer;

  final String name;
  final int size;
  final bool outgoing;
  final bool ok;
  final int time; // milliseconds since epoch

  /// Njia kamili ya faili (kwa faili zilizopokelewa), ili liweze kufunguliwa baadaye.
  final String? path;

  Map<String, Object?> toJson() =>
      {'name': name, 'size': size, 'out': outgoing, 'ok': ok, 'time': time, if (path != null) 'path': path, if (peer.isNotEmpty) 'peer': peer};

  static HistoryEntry fromJson(Map<String, dynamic> m) => HistoryEntry(
        name: m['name']?.toString() ?? '',
        size: (m['size'] as num?)?.toInt() ?? 0,
        outgoing: m['out'] == true,
        ok: m['ok'] == true,
        time: (m['time'] as num?)?.toInt() ?? 0,
        path: m['path']?.toString(),
        peer: m['peer']?.toString() ?? '',
      );
}

/// Historia ya uhamishaji (inahifadhiwa kwenye kifaa, mpaka rekodi 200).
class History {
  static const int _max = 200;

  static Future<File> _file() async {
    final d = await getApplicationSupportDirectory();
    await d.create(recursive: true);
    return File('${d.path}${Platform.pathSeparator}penguin_history.json');
  }

  static Future<List<HistoryEntry>> load() async {
    try {
      final f = await _file();
      if (!f.existsSync()) return <HistoryEntry>[];
      final data = jsonDecode(await f.readAsString());
      if (data is! List) return <HistoryEntry>[];
      return data
          .whereType<Map>()
          .map((e) => HistoryEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return <HistoryEntry>[];
    }
  }

  static Future<void> _queue = Future<void>.value();

  /// Maandishi yanafuatana: add mbili kwa pamoja zisifutiane rekodi.
  static Future<void> add(HistoryEntry e) => _queue = _queue.then((_) => _add(e));

  static Future<void> _add(HistoryEntry e) async {
    try {
      final list = await load();
      list.insert(0, e);
      if (list.length > _max) list.removeRange(_max, list.length);
      final f = await _file();
      await f.writeAsString(jsonEncode(list.map((x) => x.toJson()).toList()));
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      final f = await _file();
      if (f.existsSync()) await f.delete();
    } catch (_) {}
  }
}

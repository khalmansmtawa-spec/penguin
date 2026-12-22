import 'dart:io';

import 'package:media_kit/media_kit.dart';

import 'file_access.dart';

/// Weka mpv property kwa usalama (kikikosa/haipo, hakuna kinachovunjika).
Future<void> setMpv(Player player, String key, String value) async {
  try {
    await (player.platform as dynamic).setProperty(key, value);
  } catch (_) {}
}

/// 1:02:03 au 2:03
String fmtDuration(Duration d) {
  if (d.isNegative) d = Duration.zero;
  String two(int v) => v.toString().padLeft(2, '0');
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// Orodha ya kucheza: faili za aina ileile ([kind]) za folda moja, zilizopangwa kwa jina.
/// [given] ikiwa na faili husika inatumika; vinginevyo folda ya faili inasomwa.
List<String> mediaPlaylist(String path, List<String>? given, FileKind kind, {int max = 500}) {
  var list = (given ?? const <String>[]).where((p) => FileAccess.kindOf(p) == kind).toList();
  if (list.isEmpty || !list.contains(path)) {
    list = <String>[];
    try {
      for (final e in File(path).parent.listSync(followLinks: false)) {
        if (e is File && FileAccess.kindOf(e.path) == kind) list.add(e.path);
      }
      list.sort((a, b) => FileAccess.baseName(a).toLowerCase().compareTo(FileAccess.baseName(b).toLowerCase()));
    } catch (_) {}
  }
  if (!list.contains(path)) list.insert(0, path);
  if (list.length > max) {
    final i = list.indexOf(path);
    var start = i - max ~/ 2;
    if (start < 0) start = 0;
    var end = start + max;
    if (end > list.length) {
      end = list.length;
      start = end - max;
    }
    list = list.sublist(start, end);
  }
  return list;
}

/// Jina la faili bila kiendelezi (kwa kuonyesha wimbo/video).
String titleOf(String pathOrUri) {
  var s = pathOrUri;
  try {
    if (s.startsWith('file:')) s = Uri.parse(s).toFilePath();
  } catch (_) {}
  s = FileAccess.baseName(s);
  final i = s.lastIndexOf('.');
  return i > 0 ? s.substring(0, i) : s;
}

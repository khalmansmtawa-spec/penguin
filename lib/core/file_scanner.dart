import 'dart:io';
import 'dart:isolate';

/// Faili moja lililopatikana wakati wa kuskani hifadhi.
class ScanItem {
  ScanItem(this.path, this.size, this.modified);
  final String path;
  final int size;

  /// Milliseconds since epoch.
  final int modified;
}

/// Inaskani hifadhi zote (pamoja na faili zilizofichwa) kwenye isolate tofauti ili app isigande.
/// Faili zinatumwa kwa vipande (batches) kadri zinavyopatikana.
class FileScan {
  FileScan._(this._isolate, this._port);

  final Isolate _isolate;
  final ReceivePort _port;

  static Future<FileScan> start({
    required List<String> roots,
    List<String> priority = const <String>[],
    required void Function(List<ScanItem> batch) onBatch,
    required void Function() onDone,
  }) async {
    final port = ReceivePort();
    final iso = await Isolate.spawn<List<Object>>(_scanMain, <Object>[port.sendPort, roots, priority]);
    port.listen((dynamic m) {
      if (m == 'done') {
        port.close();
        onDone();
      } else if (m is List) {
        onBatch(m.map((dynamic e) => ScanItem(e[0] as String, e[1] as int, e[2] as int)).toList());
      }
    });
    return FileScan._(iso, port);
  }

  void cancel() {
    _port.close();
    _isolate.kill(priority: Isolate.immediate);
  }
}

void _scanMain(List<Object> args) {
  final port = args[0] as SendPort;
  final roots = (args[1] as List).cast<String>();
  final priority = (args[2] as List).cast<String>();
  final skip = priority.map((p) => p.toLowerCase()).toSet();

  var batch = <List<Object>>[];
  void flush() {
    if (batch.isNotEmpty) {
      port.send(batch);
      batch = <List<Object>>[];
    }
  }

  void walk(List<String> starts, bool skipPriority) {
    final stack = <String>[...starts.reversed];
    while (stack.isNotEmpty) {
      final dirPath = stack.removeLast();
      List<FileSystemEntity> list;
      try {
        list = Directory(dirPath).listSync(followLinks: false);
      } catch (_) {
        continue; // folda isiyofikika (mfumo/ruhusa): ruka
      }
      for (final e in list) {
        try {
          if (e is Directory) {
            if (skipPriority && skip.contains(e.path.toLowerCase())) continue;
            stack.add(e.path);
          } else if (e is File) {
            final st = e.statSync();
            batch.add(<Object>[e.path, st.size, st.modified.millisecondsSinceEpoch]);
            if (batch.length >= 400) flush();
          }
        } catch (_) {}
      }
    }
  }

  // Folda muhimu za mtumiaji kwanza (zionekane haraka), kisha hifadhi nzima bila kurudia.
  if (priority.isNotEmpty) walk(priority, false);
  walk(roots, true);
  flush();
  port.send('done');
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'protocol.dart';

enum TransferState { running, done, failed }

class ReceivedFile {
  ReceivedFile(this.name, this.total);
  final String name;
  final int total;
  int received = 0;
  TransferState state = TransferState.running;
  String? note;
}

Future<void> writeJson(HttpRequest req, int code, Map<String, Object?> body) async {
  req.response.statusCode = code;
  req.response.headers.contentType = ContentType.json;
  req.response.write(jsonEncode(body));
  await req.response.close();
}

/// Inapokea faili (PUT /upload) na kuzihifadhi. Inatumika na pande zote mbili.
class IncomingFiles extends ChangeNotifier {
  static const MethodChannel _channel = MethodChannel('penguin/files');

  Directory? dir;
  final List<ReceivedFile> transfers = <ReceivedFile>[];

  Future<void> init() async {
    dir ??= await resolveSaveDir();
  }

  /// Mahali faili zinapohifadhiwa kwa mtumiaji kuelewa.
  String get locationLabel =>
      Platform.isAndroid ? 'Downloads/PENGUIN' : (dir?.path ?? '');

  Future<void> handleUpload(HttpRequest req, String? token) async {
    final given = req.headers.value('x-token') ?? '';
    if (token == null || !constantTimeEquals(token, given)) {
      await writeJson(req, 401, {'ok': false, 'error': 'unauthorized'});
      return;
    }
    final d = dir;
    if (d == null) {
      await writeJson(req, 500, {'ok': false, 'error': 'no_save_dir'});
      return;
    }
    final safe = sanitizeFileName(req.uri.queryParameters['name'] ?? 'file');
    final size = int.tryParse(req.uri.queryParameters['size'] ?? '') ?? req.contentLength;

    String full(String f) => '${d.path}${Platform.pathSeparator}$f';
    var name = safe;
    var n = 1;
    while (File(full(name)).existsSync() || File('${full(name)}.penguin-part').existsSync()) {
      name = numberedName(safe, n++);
    }
    final target = File(full(name));
    final tmp = File('${target.path}.penguin-part');

    final item = ReceivedFile(name, size);
    transfers.insert(0, item);
    notifyListeners();

    final sink = tmp.openWrite();
    final sw = Stopwatch()..start();
    var lastNotify = 0;
    try {
      await for (final chunk in req) {
        sink.add(chunk);
        item.received += chunk.length;
        if (sw.elapsedMilliseconds - lastNotify > 150) {
          lastNotify = sw.elapsedMilliseconds;
          notifyListeners();
        }
      }
      await sink.flush();
      await sink.close();
      if (size >= 0 && item.received != size) {
        item.state = TransferState.failed;
        if (tmp.existsSync()) await tmp.delete();
        notifyListeners();
        await writeJson(req, 400, {'ok': false, 'error': 'size_mismatch'});
        return;
      }
      await tmp.rename(target.path);

      if (Platform.isAndroid) {
        // Hamisha kwenye Downloads/PENGUIN ya simu (MediaStore).
        try {
          await _channel.invokeMethod<String>(
              'saveToDownloads', {'path': target.path, 'name': name});
          await target.delete();
        } catch (_) {
          item.note = 'Imehifadhiwa kwenye folda ya app: ${target.path}';
        }
      }

      item.state = TransferState.done;
      notifyListeners();
      await writeJson(req, 200, {'ok': true, 'saved': name, 'size': item.received});
    } catch (_) {
      item.state = TransferState.failed;
      try {
        await sink.close();
      } catch (_) {}
      try {
        if (tmp.existsSync()) await tmp.delete();
      } catch (_) {}
      notifyListeners();
      try {
        await writeJson(req, 500, {'ok': false, 'error': 'write_failed'});
      } catch (_) {}
    }
  }
}

/// Folda ya kuhifadhi: Downloads/PENGUIN (kompyuta) au folda ya app (Android, kabla ya kuhamishwa).
Future<Directory> resolveSaveDir() async {
  Directory? base;
  try {
    base = await getDownloadsDirectory();
  } catch (_) {}
  if (base == null && Platform.isAndroid) {
    try {
      base = await getExternalStorageDirectory();
    } catch (_) {}
  }
  base ??= await getApplicationDocumentsDirectory();
  final d = Directory('${base.path}${Platform.pathSeparator}PENGUIN');
  await d.create(recursive: true);
  return d;
}

/// Seva ndogo upande wa TUMA ili mpokeaji naye aweze kutuma faili kurudi.
class ReverseListener {
  ReverseListener(this.incoming);

  final IncomingFiles incoming;
  final String token = generateNonce();
  HttpServer? _http;

  int get port => _http?.port ?? 0;

  Future<bool> start() async {
    try {
      await incoming.init();
      _http = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      _http!.idleTimeout = const Duration(minutes: 10);
      _http!.listen(_handle, onError: (_) {});
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _handle(HttpRequest req) async {
    try {
      if (req.method == 'PUT' && req.uri.path == '/upload') {
        await incoming.handleUpload(req, token);
      } else {
        await writeJson(req, 404, {'ok': false, 'error': 'not_found'});
      }
    } catch (_) {
      try {
        await writeJson(req, 500, {'ok': false, 'error': 'server_error'});
      } catch (_) {}
    }
  }

  Future<void> stop() async {
    await _http?.close(force: true);
    _http = null;
  }
}

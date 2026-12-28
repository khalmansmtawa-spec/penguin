import 'link.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'crypto_session.dart';
import 'file_access.dart';
import 'history.dart';
import 'protocol.dart';
import 'i18n.dart';

enum TransferState { running, done, failed }

class ReceivedFile {
  ReceivedFile(this.name, this.total);
  final String name;
  final int total;
  int received = 0;
  TransferState state = TransferState.running;
  String? note;

  /// Njia kamili ya faili baada ya kuhifadhiwa (ili liweze kufunguliwa).
  String? path;
}

Future<void> writeJson(HttpRequest req, int code, Map<String, Object?> body) async {
  req.response.statusCode = code;
  req.response.headers.contentType = ContentType.json;
  req.response.write(jsonEncode(body));
  await req.response.close();
}

/// Inapokea faili zilizosimbwa (PUT /upload), kuzifungua na kuzihifadhi.
/// Inatumika na pande zote mbili.
class IncomingFiles extends ChangeNotifier {
  static const MethodChannel _channel = MethodChannel('penguin/files');

  bool _closed = false;

  @override
  void notifyListeners() {
    if (!_closed) super.notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }

  Directory? dir;
  final List<ReceivedFile> transfers = <ReceivedFile>[];

  Future<void> init() async {
    dir ??= await resolveSaveDir();
  }

  /// Mahali faili zinapohifadhiwa kwa mtumiaji kuelewa.
  String get locationLabel =>
      Platform.isAndroid ? kReceivedFolderName : (dir?.path ?? '');

  Future<void> handleUpload(HttpRequest req, String? token, Uint8List? key) async {
    final given = req.headers.value('x-token') ?? '';
    if (token == null || key == null || !constantTimeEquals(token, given)) {
      await writeJson(req, 401, {'ok': false, 'error': 'unauthorized'});
      return;
    }
    final d = dir;
    if (d == null) {
      await writeJson(req, 500, {'ok': false, 'error': 'no_save_dir'});
      return;
    }
    final q = req.uri.queryParameters;
    final rawName = q['name'] ?? 'file';
    final fid = q['fid'] ?? '';
    final size = int.tryParse(q['size'] ?? '');
    if (size == null || size < 0 || fid.isEmpty) {
      await writeJson(req, 400, {'ok': false, 'error': 'bad_request'});
      return;
    }

    final sep = Platform.pathSeparator;
    final parts = sanitizeRelativePath(rawName);
    final safe = parts.last;
    final subParts = parts.sublist(0, parts.length - 1);
    final subdir = subParts.join('/');
    final folder = Directory(subParts.isEmpty ? d.path : '${d.path}$sep${subParts.join(sep)}');
    await folder.create(recursive: true);

    String full(String f) => '${folder.path}$sep$f';
    var name = safe;
    var n = 1;
    while (File(full(name)).existsSync() || File('${full(name)}.penguin-part').existsSync()) {
      name = numberedName(safe, n++);
    }
    final target = File(full(name));
    final tmp = File('${target.path}.penguin-part');
    final shown = subdir.isEmpty ? name : '$subdir/$name';

    final item = ReceivedFile(shown, size);
    transfers.insert(0, item);
    notifyListeners();

    final sink = tmp.openWrite();
    final sw = Stopwatch()..start();
    var lastNotify = 0;
    var finished = false;
    try {
      final fileKey = await deriveFileKey(key, fid, rawName, size);
      await for (final chunk in decryptStream(req, fileKey)) {
        sink.add(chunk);
        item.received += chunk.length;
        if (sw.elapsedMilliseconds - lastNotify > 150) {
          lastNotify = sw.elapsedMilliseconds;
          notifyListeners();
        }
      }
      await sink.flush();
      await sink.close();
      if (item.received != size) {
        if (tmp.existsSync()) await tmp.delete();
        await _finish(item, shown, ok: false);
        finished = true;
        await writeJson(req, 400, {'ok': false, 'error': 'size_mismatch'});
        return;
      }
      await tmp.rename(target.path);

      if (Platform.isAndroid) {
        // Hamisha kwenye folda ya NEW RECEIVED kwenye hifadhi ya simu.
        String? finalPath;
        try {
          finalPath = await _moveToNewReceived(target, name, subdir);
        } catch (_) {}
        if (finalPath == null) {
          // Njia mbadala (kama ruhusa ya "All files access" haijatolewa): MediaStore.
          try {
            final savedName = await _channel.invokeMethod<String>('saveToDownloads',
                {'path': target.path, 'name': name, 'subdir': subdir});
            await target.delete();
            finalPath =
                '/storage/emulated/0/Download/$kReceivedFolderName${subdir.isEmpty ? '' : '/$subdir'}/${savedName ?? name}';
          } catch (_) {
            item.path = target.path;
            item.note = tr('Imehifadhiwa kwenye folda ya app: {0}', [target.path]);
          }
        }
        if (finalPath != null) item.path = finalPath;
      } else {
        item.path = target.path;
      }

      await _finish(item, shown, ok: true);
      finished = true;
      await writeJson(req, 200, {'ok': true, 'saved': shown, 'size': item.received});
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {}
      try {
        if (tmp.existsSync()) await tmp.delete();
      } catch (_) {}
      if (!finished) await _finish(item, shown, ok: false);
      try {
        await writeJson(req, 500, {'ok': false, 'error': 'write_failed'});
      } catch (_) {}
    }
  }

  /// Android: hamisha faili kwenye /storage/emulated/0/NEW RECEIVED (inahitaji "All files access").
  /// Inarudisha njia ya mwisho, au null kama haikuweza.
  Future<String?> _moveToNewReceived(File src, String name, String subdir) async {
    if (!await FileAccess.hasAllFilesAccess()) return null;
    final sep = '/';
    final base = FileAccess.androidReceivedDir;
    final folder = Directory(subdir.isEmpty ? base : '$base$sep$subdir');
    await folder.create(recursive: true);
    var finalName = name;
    var n = 1;
    while (File('${folder.path}$sep$finalName').existsSync()) {
      finalName = numberedName(name, n++);
    }
    final dest = File('${folder.path}$sep$finalName');
    await src.copy(dest.path);
    if (!dest.existsSync() || dest.lengthSync() != src.lengthSync()) {
      try {
        if (dest.existsSync()) await dest.delete();
      } catch (_) {}
      return null;
    }
    await src.delete();
    return dest.path;
  }

  Future<void> _finish(ReceivedFile item, String shown, {required bool ok}) async {
    item.state = ok ? TransferState.done : TransferState.failed;
    notifyListeners();
    await History.add(HistoryEntry(
      name: shown,
      size: item.total,
      outgoing: false,
      ok: ok,
      time: DateTime.now().millisecondsSinceEpoch,
      path: ok ? item.path : null,
    ));
  }
}

/// Jina la folda ya faili zilizopokelewa (kompyuta na simu).
const String kReceivedFolderName = 'NEW RECEIVED';

/// Desktop halisi ya Windows (inaheshimu Desktop iliyohamishwa, mfano OneDrive).
Future<String?> _windowsDesktopPath() async {
  try {
    final r = await Process.run('reg', [
      'query',
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders',
      '/v',
      'Desktop',
    ]);
    if (r.exitCode == 0) {
      final m = RegExp(r'Desktop\s+REG_(?:EXPAND_)?SZ\s+(.+)').firstMatch(r.stdout.toString());
      if (m != null) {
        var path = m.group(1)!.trim();
        path = path.replaceAllMapped(RegExp(r'%([^%]+)%'), (x) => Platform.environment[x.group(1)!] ?? x.group(0)!);
        if (!path.contains('%') && Directory(path).existsSync()) return path;
      }
    }
  } catch (_) {}
  final home = Platform.environment['USERPROFILE'];
  if (home != null) {
    final d = Directory('$home\\Desktop');
    if (d.existsSync()) return d.path;
  }
  return null;
}

/// Folda ya kuhifadhi: NEW RECEIVED kwenye Desktop (kompyuta), au folda ya muda ya app (Android,
/// kabla ya kuhamishwa kwenda NEW RECEIVED kwenye hifadhi ya simu).
Future<Directory> resolveSaveDir() async {
  if (Platform.isWindows) {
    final desktop = await _windowsDesktopPath();
    if (desktop != null) {
      try {
        final d = Directory('$desktop${Platform.pathSeparator}$kReceivedFolderName');
        await d.create(recursive: true);
        return d;
      } catch (_) {}
    }
  }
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
  final d = Directory('${base.path}${Platform.pathSeparator}$kReceivedFolderName');
  await d.create(recursive: true);
  return d;
}

/// Seva ndogo upande wa TUMA ili mpokeaji naye aweze kutuma faili kurudi.
class ReverseListener {
  ReverseListener(this.incoming);

  final IncomingFiles incoming;
  final String token = generateNonce();

  /// Ufunguo wa kikao; unawekwa baada ya kuunganishwa.
  Uint8List? key;
  HttpServer? _http;

  void Function(String address)? onPing;
  void Function()? onBye;
  final Set<String> _seenSignals = <String>{};

  int get port => _http?.port ?? 0;

  Future<bool> start() async {
    try {
      // Hata bila hifadhi, seva inahitajika kwa ping/bye.
      try {
        await incoming.init();
      } catch (_) {}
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
      final path = req.uri.path;
      if (req.method == 'GET' && (path == '/ping' || path == '/bye')) {
        if (await acceptSignal(req, key, _seenSignals)) {
          if (path == '/ping') {
            onPing?.call(req.connectionInfo?.remoteAddress.address ?? '');
          } else {
            onBye?.call();
          }
        }
      } else if (req.method == 'PUT' && path == '/upload') {
        await incoming.handleUpload(req, token, key);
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

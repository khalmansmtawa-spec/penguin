import 'dart:async';
import 'link.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'crypto_session.dart';
import 'file_access.dart';
import 'file_hash.dart';
import 'history.dart';
import 'protocol.dart';
import 'i18n.dart';
import 'transfer_stats.dart';

enum TransferState { running, paused, done, failed, cancelled }

class ReceivedFile {
  ReceivedFile(this.name, this.total);
  final String name;
  final int total;
  int received = 0;
  TransferState state = TransferState.running;
  String? note;

  /// Njia kamili ya faili baada ya kuhifadhiwa (ili liweze kufunguliwa).
  String? path;

  final SpeedMeter speed = SpeedMeter();
}

/// Faili linalopokelewa. Likikatika, linabaki ili liendelee palipoishia.
class _Partial {
  _Partial(this.rawName, this.size, this.tmp, this.target, this.name, this.subdir, this.item);
  final String rawName;
  final int size;
  final File tmp;
  final File target;
  final String name;
  final String subdir;
  final ReceivedFile item;

  /// SHA-256 ya baiti zote zilizokwisha andikwa kwenye [tmp].
  final RunningHash hash = RunningHash();

  /// Inaongezeka kila ombi jipya; ombi la zamani linaacha kuandika.
  int attempt = 0;
  Future<void> writing = Future<void>.value();
  Future<void>? finishing;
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

  final Map<String, _Partial> _partials = <String, _Partial>{};

  /// Faili zilizokamilika (fid), ili faili moja lisihifadhiwe mara mbili.
  final Set<String> _done = <String>{};

  @override
  void dispose() {
    for (final p in _partials.values.toList()) {
      if (p.finishing == null) _discard(p);
    }
    _partials.clear();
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

  static bool isTransferRequest(HttpRequest req) {
    final p = req.uri.path;
    return (req.method == 'PUT' && p == '/upload') ||
        (req.method == 'GET' && p == '/offset') ||
        (req.method == 'POST' && p == '/cancel');
  }

  /// /upload, /offset na /cancel; zote zinahitaji token ya kikao.
  Future<void> handle(HttpRequest req, String? token, Uint8List? key) async {
    final given = req.headers.value('x-token') ?? '';
    if (token == null || key == null || !constantTimeEquals(token, given)) {
      await writeJson(req, 401, {'ok': false, 'error': 'unauthorized'});
      return;
    }
    final fid = req.uri.queryParameters['fid'] ?? '';
    if (fid.isEmpty || fid.length > 100) {
      await writeJson(req, 400, {'ok': false, 'error': 'bad_request'});
      return;
    }
    if (req.uri.path == '/offset') {
      await _handleOffset(req, fid);
    } else if (req.uri.path == '/cancel') {
      await _handleCancel(req, fid);
    } else {
      await _handleUpload(req, fid, key);
    }
  }

  /// Simamisha ombi la zamani la faili hili na usubiri uandishi wake uishe.
  Future<void> _takeOver(_Partial p) async {
    p.attempt++;
    try {
      await p.writing;
    } catch (_) {}
  }

  Future<void> _handleOffset(HttpRequest req, String fid) async {
    final p = _partials[fid];
    var offset = 0;
    if (p != null) {
      final f = p.finishing;
      if (f != null) {
        await f;
      } else {
        await _takeOver(p);
        if (p.tmp.existsSync()) offset = p.tmp.lengthSync();
      }
    }
    await writeJson(req, 200, {'ok': true, 'offset': offset, 'done': _done.contains(fid)});
  }

  Future<void> _handleCancel(HttpRequest req, String fid) async {
    final p = _partials[fid];
    if (p != null && p.finishing == null) {
      await _takeOver(p);
      _partials.remove(fid);
      _discard(p);
      p.item.state = TransferState.cancelled;
      notifyListeners();
    }
    await writeJson(req, 200, {'ok': true});
  }

  void _discard(_Partial p) {
    try {
      if (p.tmp.existsSync()) p.tmp.deleteSync();
    } catch (_) {
      // Windows: faili bado limefunguliwa; ombi linaloishia litalifuta.
    }
  }

  Future<_Partial> _newPartial(String rawName, int size) async {
    final d = dir!;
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
    await tmp.create();
    final item = ReceivedFile(subdir.isEmpty ? name : '$subdir/$name', size);
    transfers.insert(0, item);
    return _Partial(rawName, size, tmp, target, name, subdir, item);
  }

  /// v=2: inaendelea kutoka [offset] na baiti 32 za mwisho ni SHA-256 ya faili lote.
  /// Bila v (PENGUIN ya zamani): faili zima, bila kuendelea.
  Future<void> _handleUpload(HttpRequest req, String fid, Uint8List key) async {
    if (dir == null) {
      await writeJson(req, 500, {'ok': false, 'error': 'no_save_dir'});
      return;
    }
    final q = req.uri.queryParameters;
    final rawName = q['name'] ?? 'file';
    final size = int.tryParse(q['size'] ?? '');
    final v2 = q['v'] == '2';
    final offset = int.tryParse(q['offset'] ?? '0') ?? -1;
    final att = q['att'] ?? '';
    if (size == null || size < 0 || offset < 0 || offset > size) {
      await writeJson(req, 400, {'ok': false, 'error': 'bad_request'});
      return;
    }
    if (_done.contains(fid)) {
      await req.drain<void>();
      await writeJson(req, 200, {'ok': true, 'size': size});
      return;
    }

    var p = _partials[fid];
    if (p != null) {
      if (p.finishing != null) {
        await writeJson(req, 409, {'ok': false, 'error': 'busy'});
        return;
      }
      await _takeOver(p);
      if (offset == 0 || p.rawName != rawName || p.size != size) {
        _discard(p);
        transfers.remove(p.item);
        _partials.remove(fid);
        p = null;
      }
    }
    final have = p == null || !p.tmp.existsSync() ? 0 : p.tmp.lengthSync();
    if (offset != have) {
      await writeJson(req, 409, {'ok': false, 'error': 'bad_offset'});
      return;
    }
    p ??= _partials[fid] = await _newPartial(rawName, size);
    final part = p;
    final mine = ++part.attempt;
    final item = part.item;
    item.state = TransferState.running;
    item.received = offset;
    item.speed.reset();
    notifyListeners();

    RandomAccessFile? raf;
    final sw = Stopwatch()..start();
    var lastNotify = 0;
    var consistent = true;
    var tail = Uint8List(0); // baiti 32 za mwisho (SHA-256) haziandikwi kwenye faili

    Future<void> write(Uint8List data) async {
      if (part.attempt != mine) throw const FormatException('replaced');
      if (item.received + data.length > size) throw const FormatException('too long');
      consistent = false;
      final f = raf!.writeFrom(data);
      part.writing = f.then<void>((_) {});
      await f;
      part.hash.add(data);
      item.received += data.length;
      consistent = true;
    }

    try {
      raf = await part.tmp.open(mode: FileMode.append);
      final fileKey =
          await deriveFileKey(key, v2 ? '$fid|$att|$offset' : fid, rawName, size);
      await for (final chunk in decryptStream(req, fileKey)) {
        final data = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
        if (!v2) {
          await write(data);
        } else {
          final all = Uint8List(tail.length + data.length)
            ..setRange(0, tail.length, tail)
            ..setRange(tail.length, tail.length + data.length, data);
          final keep = all.length < 32 ? all.length : 32;
          if (all.length > keep) await write(Uint8List.sublistView(all, 0, all.length - keep));
          tail = Uint8List.fromList(Uint8List.sublistView(all, all.length - keep));
        }
        if (sw.elapsedMilliseconds - lastNotify > 150) {
          lastNotify = sw.elapsedMilliseconds;
          item.speed.add(item.received);
          notifyListeners();
        }
      }
      await raf.close();
      raf = null;
      if (part.attempt != mine) throw const FormatException('replaced');
      if (item.received != size || (v2 && tail.length != 32)) {
        throw const FormatException('size_mismatch');
      }
      if (v2) {
        final digest = part.hash.close();
        var diff = 0;
        for (var i = 0; i < 32; i++) {
          diff |= digest[i] ^ tail[i];
        }
        if (diff != 0) {
          await _drop(fid, part);
          await writeJson(req, 422, {'ok': false, 'error': 'checksum'});
          return;
        }
      }
      final done = Completer<void>();
      part.finishing = done.future;
      try {
        await _store(part);
        _done.add(fid);
        _partials.remove(fid);
        await _finish(item, item.name, ok: true);
      } catch (_) {
        await _drop(fid, part);
        rethrow;
      } finally {
        done.complete();
      }
      await writeJson(req, 200, {'ok': true, 'saved': item.name, 'size': item.received});
    } catch (e) {
      try {
        await raf?.close();
      } catch (_) {}
      // Ombi jipya au cancel tayari limechukua faili hili: usiliguse.
      if (part.attempt == mine && identical(_partials[fid], part)) {
        if (v2 && consistent && item.received < size && !_closed) {
          item.state = TransferState.paused;
          notifyListeners();
        } else {
          await _drop(fid, part);
        }
      } else if (!identical(_partials[fid], part)) {
        _discard(part);
      }
      try {
        await writeJson(req, 500, {'ok': false, 'error': 'write_failed'});
      } catch (_) {}
    }
  }

  Future<void> _drop(String fid, _Partial p) async {
    _partials.remove(fid);
    _discard(p);
    if (!_done.contains(fid)) await _finish(p.item, p.item.name, ok: false);
  }

  /// Faili limekamilika na kuthibitishwa: liweke mahali pake.
  Future<void> _store(_Partial p) async {
    final item = p.item;
    final target = p.target;
    await p.tmp.rename(target.path);
    if (!Platform.isAndroid) {
      item.path = target.path;
      return;
    }
    // Hamisha kwenye folda ya NEW RECEIVED kwenye hifadhi ya simu.
    String? finalPath;
    try {
      finalPath = await _moveToNewReceived(target, p.name, p.subdir);
    } catch (_) {}
    if (finalPath == null) {
      // Njia mbadala (kama ruhusa ya "All files access" haijatolewa): MediaStore.
      try {
        final savedName = await _channel.invokeMethod<String>(
            'saveToDownloads', {'path': target.path, 'name': p.name, 'subdir': p.subdir});
        await target.delete();
        finalPath =
            '/storage/emulated/0/Download/$kReceivedFolderName${p.subdir.isEmpty ? '' : '/${p.subdir}'}/${savedName ?? p.name}';
      } catch (_) {
        item.path = target.path;
        item.note = tr('Imehifadhiwa kwenye folda ya app: {0}', [target.path]);
      }
    }
    if (finalPath != null) item.path = finalPath;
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
      } else if (IncomingFiles.isTransferRequest(req)) {
        await incoming.handle(req, token, key);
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

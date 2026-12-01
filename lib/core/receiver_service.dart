import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'protocol.dart';

enum ReceiverStatus { starting, waiting, paired, error }

enum TransferState { running, done, failed }

class ReceivedFile {
  ReceivedFile(this.name, this.total);
  final String name;
  final int total;
  int received = 0;
  TransferState state = TransferState.running;
}

/// Upande wa POKEA: unaonyesha OTP, unajibu utafutaji wa UDP,
/// na unakubali uunganisho wa HTTP ukiwa na uthibitisho sahihi.
class ReceiverService extends ChangeNotifier {
  ReceiverService({required this.deviceName});

  final String deviceName;

  HttpServer? _http;
  RawDatagramSocket? _udp;
  Timer? _timer;

  ReceiverStatus status = ReceiverStatus.starting;
  String? errorMessage;

  String otp = generateOtp();
  DateTime otpExpiresAt = DateTime.now().add(kOtpLifetime);
  int _failed = 0;
  final Set<String> _nonces = <String>{};

  String? sessionToken;
  String? peerName;
  List<String> localIps = <String>[];

  Directory? _saveDir;
  String? get saveDirPath => _saveDir?.path;
  final List<ReceivedFile> transfers = <ReceivedFile>[];

  int get secondsLeft {
    final s = otpExpiresAt.difference(DateTime.now()).inSeconds;
    return s < 0 ? 0 : s;
  }

  void _newOtp() {
    otp = generateOtp();
    otpExpiresAt = DateTime.now().add(kOtpLifetime);
    _failed = 0;
    _nonces.clear();
  }

  /// Tengeneza OTP mpya (mfano mtumiaji akibonyeza kitufe).
  void refreshOtp() {
    if (status == ReceiverStatus.paired) return;
    _newOtp();
    notifyListeners();
  }

  Future<void> start() async {
    try {
      localIps = await listLocalIps();
      _saveDir = await resolveSaveDir();
      _http = await HttpServer.bind(InternetAddress.anyIPv4, kHttpPort,
          shared: true);
      _http!.idleTimeout = const Duration(minutes: 10);
      _http!.listen(_handleRequest, onError: (_) {});

      _udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, kDiscoveryPort,
          reuseAddress: true);
      _udp!.broadcastEnabled = true;
      _udp!.listen(_onUdp, onError: (_) {});

      status = ReceiverStatus.waiting;
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (status == ReceiverStatus.waiting &&
            DateTime.now().isAfter(otpExpiresAt)) {
          _newOtp();
        }
        notifyListeners();
      });
    } catch (e) {
      status = ReceiverStatus.error;
      errorMessage = 'Imeshindwa kuanza: $e';
    }
    notifyListeners();
  }

  void _onUdp(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final udp = _udp;
    if (udp == null) return;
    final d = udp.receive();
    if (d == null) return;
    final msg = utf8.decode(d.data, allowMalformed: true);
    if (msg != kDiscoveryQuery) return;
    if (status != ReceiverStatus.waiting) return;
    final reply = utf8.encode(jsonEncode({
      'app': kAppId,
      'name': deviceName,
      'port': kHttpPort,
    }));
    udp.send(reply, d.address, d.port);
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (req.method == 'GET' && path == '/hello') {
        await _hello(req);
      } else if (req.method == 'POST' && path == '/pair') {
        await _pair(req);
      } else if (req.method == 'PUT' && path == '/upload') {
        await _upload(req);
      } else {
        await _json(req, 404, {'ok': false, 'error': 'not_found'});
      }
    } catch (_) {
      try {
        await _json(req, 500, {'ok': false, 'error': 'server_error'});
      } catch (_) {}
    }
  }

  Future<void> _hello(HttpRequest req) async {
    if (status != ReceiverStatus.waiting) {
      await _json(req, 409, {'ok': false, 'error': 'busy'});
      return;
    }
    if (_nonces.length >= 20) _nonces.remove(_nonces.first);
    final nonce = generateNonce();
    _nonces.add(nonce);
    await _json(req, 200, {'ok': true, 'app': kAppId, 'name': deviceName, 'nonce': nonce});
  }

  Future<void> _pair(HttpRequest req) async {
    if (status != ReceiverStatus.waiting) {
      await _json(req, 409, {'ok': false, 'error': 'busy'});
      return;
    }
    if (req.contentLength > 4096) {
      await _json(req, 413, {'ok': false, 'error': 'too_large'});
      return;
    }
    final body = await utf8.decoder.bind(req).join();
    final data = jsonDecode(body);
    if (data is! Map) {
      await _json(req, 400, {'ok': false, 'error': 'bad_request'});
      return;
    }
    final nonce = data['nonce']?.toString() ?? '';
    final proof = data['proof']?.toString() ?? '';
    final name = data['name']?.toString() ?? 'Kifaa';

    if (DateTime.now().isAfter(otpExpiresAt)) {
      _newOtp();
      notifyListeners();
      await _json(req, 403, {'ok': false, 'error': 'otp_expired'});
      return;
    }
    if (!_nonces.remove(nonce)) {
      await _json(req, 403, {'ok': false, 'error': 'bad_nonce'});
      return;
    }

    final expected = computeProof(otp, nonce);
    if (constantTimeEquals(expected, proof)) {
      sessionToken = generateNonce();
      peerName = name;
      status = ReceiverStatus.paired;
      notifyListeners();
      await _json(req, 200, {'ok': true, 'token': sessionToken, 'name': deviceName});
    } else {
      _failed++;
      var err = 'wrong_otp';
      if (_failed >= kMaxFailedAttempts) {
        _newOtp(); // OTP ya zamani inafutwa kuzuia kubahatisha
        err = 'too_many_attempts';
      }
      notifyListeners();
      await _json(req, 403, {'ok': false, 'error': err});
    }
  }

  Future<void> _upload(HttpRequest req) async {
    final token = sessionToken;
    final given = req.headers.value('x-token') ?? '';
    if (token == null || !constantTimeEquals(token, given)) {
      await _json(req, 401, {'ok': false, 'error': 'unauthorized'});
      return;
    }
    final dir = _saveDir;
    if (dir == null) {
      await _json(req, 500, {'ok': false, 'error': 'no_save_dir'});
      return;
    }
    final safe = sanitizeFileName(req.uri.queryParameters['name'] ?? 'file');
    final size = int.tryParse(req.uri.queryParameters['size'] ?? '') ?? req.contentLength;

    var name = safe;
    var n = 1;
    String full(String f) => '${dir.path}${Platform.pathSeparator}$f';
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
        await _json(req, 400, {'ok': false, 'error': 'size_mismatch'});
        return;
      }
      await tmp.rename(target.path);
      item.state = TransferState.done;
      notifyListeners();
      await _json(req, 200, {'ok': true, 'saved': name, 'size': item.received});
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
        await _json(req, 500, {'ok': false, 'error': 'write_failed'});
      } catch (_) {}
    }
  }

  Future<void> _json(HttpRequest req, int code, Map<String, Object?> body) async {
    req.response.statusCode = code;
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode(body));
    await req.response.close();
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    await _http?.close(force: true);
    _http = null;
    _udp?.close();
    _udp = null;
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

/// IP za kifaa hiki kwenye mitandao ya ndani (bila loopback).
Future<List<String>> listLocalIps() async {
  final result = <String>[];
  try {
    final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4, includeLoopback: false);
    for (final i in ifaces) {
      for (final a in i.addresses) {
        if (!a.isLoopback) result.add(a.address);
      }
    }
  } catch (_) {}
  return result;
}

/// Folda ya kuhifadhi faili zinazopokelewa: Downloads/PENGUIN (au mbadala kwenye Android).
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

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'incoming.dart';
import 'models.dart';
import 'protocol.dart';

export 'incoming.dart' show ReceivedFile, TransferState;

enum ReceiverStatus { starting, waiting, paired, error }

/// Upande wa POKEA: unaonyesha OTP, unajibu utafutaji wa UDP,
/// na unakubali uunganisho wa HTTP ukiwa na uthibitisho sahihi.
class ReceiverService extends ChangeNotifier {
  ReceiverService({required this.deviceName}) {
    incoming.addListener(notifyListeners);
  }

  final IncomingFiles incoming = IncomingFiles();
  SendSession? reverseSession;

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
      await incoming.init();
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
        await incoming.handleUpload(req, sessionToken);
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
      final rPort = data['reversePort'];
      final rToken = data['reverseToken']?.toString();
      final addr = req.connectionInfo?.remoteAddress.address;
      if (rPort is int && rToken != null && rToken.isNotEmpty && addr != null) {
        reverseSession = SendSession(FoundDevice(name, addr, rPort), rToken, deviceName);
      }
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
    incoming.removeListener(notifyListeners);
    incoming.dispose();
    stop();
    super.dispose();
  }
}

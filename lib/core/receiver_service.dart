import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'crypto_session.dart';
import 'hotspot.dart';
import 'incoming.dart';
import 'models.dart';
import 'protocol.dart';
import 'radio.dart';
import 'wifi_windows.dart';
import 'i18n.dart';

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
  final Map<String, Ephemeral> _pending = <String, Ephemeral>{};
  Uint8List? _sessionKey;

  String? sessionToken;
  String? peerName;
  List<String> localIps = <String>[];

  // ---- Mtandao wa kiotomatiki (hatua ya 1) ----
  /// Hotspot inayotumika sasa (ya PENGUIN au ya mtumiaji), kama ipo.
  HotspotInfo? hotspot;

  /// Kweli kama PENGUIN yenyewe imewasha hotspot hii (kwa hiyo itaizima ikitoka).
  bool _hotspotIsOurs = false;
  bool get hotspotAuto => _hotspotIsOurs;

  /// Kweli kama hotspot ya sasa ni ile ya OTP (TUMA anahitaji OTP tu).
  bool get otpHotspotActive => _otpHotspotFor != null;

  /// Kweli wakati mfumo unatayarisha mtandao.
  bool networkBusy = false;

  /// Kweli kama hakuna Wi-Fi wala hotspot na hotspot imeshindwa kuwashwa.
  /// (Hatua ya 2: hapa ndipo Bluetooth itaanza kiotomatiki.)
  bool networkFailed = false;
  String? networkNote;

  /// OTP ambayo hotspot ya sasa (Wi-Fi Direct) ilitengenezwa nayo.
  /// Password ya hotspot inatokana na OTP, kwa hiyo OTP ikibadilika hotspot huundwa upya.
  String? _otpHotspotFor;
  bool _started = false;

  /// Android ya zamani (chini ya 10): hotspot ya OTP haiwezekani, tumia njia ya kawaida.
  bool _otpUnsupported = false;

  /// Njia mbadala: POKEA inajiunganisha kwenye hotspot ya TUMA.
  bool _joinedSender = false;
  int _joinRounds = 0;
  int _lanRounds = 0;

  /// Hakuna aliyetufikia ndani ya sekunde 30: badilisha upande wa hotspot.
  DateTime? _hostSince;
  bool _peerSeen = false;
  int _winRounds = 0;

  Future<bool> _joinSender() async {
    _joinRounds++;
    if (await RadioService.ensureWifi(onStatus: _setNetStatus) != null) return false;
    _setNetStatus(tr('Inatafuta hotspot ya kifaa cha TUMA...'));
    final err = await HotspotService.joinOtp(kOtpWifiSsid, otpWifiPassphrase(otp));
    if (err != null) {
      await HotspotService.leaveOtp();
      return false;
    }
    _joinedSender = true;
    hotspot = null;
    networkFailed = false;
    networkNote = null;
    _autoTries = 0;
    return true;
  }

  /// Ujumbe wa kinachoendelea (mf. "Washa Wi-Fi kwenye kisanduku kilichotokea").
  String? networkStatus;
  DateTime? _lastWinRadioCheck;

  void _setNetStatus(String s) {
    networkStatus = s;
    if (!_disposed) notifyListeners();
  }

  int _autoTries = 0;
  int _tick = 0;
  bool _disposed = false;

  static const int kMaxAutoNetworkTries = 3;


  int get secondsLeft {
    final s = otpExpiresAt.difference(DateTime.now()).inSeconds;
    return s < 0 ? 0 : s;
  }

  void _newOtp() {
    otp = generateOtp();
    otpExpiresAt = DateTime.now().add(kOtpLifetime);
    _failed = 0;
    _pending.clear();
    _joinedSender = false;
    _joinRounds = 0;
    _peerSeen = false;
    _lanRounds = 0;
    // Password ya hotspot inatokana na OTP: tengeneza hotspot mpya yenye OTP mpya.
    if (_started && !_disposed && _otpHotspotFor != null) {
      unawaited(ensureNetwork());
    }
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
      _started = true;
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (status == ReceiverStatus.waiting &&
            DateTime.now().isAfter(otpExpiresAt)) {
          _newOtp();
        }
        _tick++;
        // Kila baada ya sekunde 5 hakikisha mtandao bado upo (mfano hotspot imezimwa).
        final otpMismatch = HotspotService.otpSupported &&
            !_otpUnsupported &&
            _otpHotspotFor != null &&
            _otpHotspotFor != otp;
        if ((_tick % 5 == 0 || otpMismatch) &&
            status == ReceiverStatus.waiting &&
            !networkBusy &&
            (!networkFailed || _autoTries < kMaxAutoNetworkTries)) {
          unawaited(ensureNetwork());
        }
        notifyListeners();
      });
      // OTP ionekane mara moja; mtandao uandaliwe nyuma ya pazia.
      unawaited(ensureNetwork());
    } catch (e) {
      status = ReceiverStatus.error;
      errorMessage = tr('Imeshindwa kuanza: {0}', [e]);
    }
    notifyListeners();
  }

  /// Washa njia ya wireless inayohitajika kwa POKEA kabla ya kitu kingine chochote:
  /// Wi-Fi (Android: daima; Windows: kama hakuna mtandao) na Location (Android).
  /// Inarudisha null ikifanikiwa, au msimbo wa kosa.
  Future<String?> _prepareRadios() async {
    if (Platform.isAndroid) {
      // Android 7 na chini: hotspot ya kawaida haihitaji Wi-Fi iwe imewashwa wala Location
      // (kuwasha hotspot kunazima Wi-Fi yenyewe), kwa hiyo ruka ukaguzi huu.
      final sdk = await RadioService.sdkInt();
      if (sdk > 0 && sdk < 26) return null;
      if (!await RadioService.wifiOn()) {
        // Wi-Fi ilizimwa: hotspot tuliyoiwasha imekufa pia.
        _otpHotspotFor = null;
        _hotspotIsOurs = false;
        hotspot = null;
      }
      final w = await RadioService.ensureWifi(onStatus: _setNetStatus);
      if (w != null) return w;
      return RadioService.ensureLocation(onStatus: _setNetStatus);
    }
    if (Platform.isWindows && !await hasLanNetwork()) {
      final last = _lastWinRadioCheck;
      if (last == null || DateTime.now().difference(last) > const Duration(seconds: 30)) {
        _lastWinRadioCheck = DateTime.now();
        final w = await RadioService.ensureWifi(onStatus: _setNetStatus);
        if (w != null) return w;
      }
    }
    return null;
  }

  /// Hakikisha kuna mtandao ambao kifaa cha TUMA kinaweza kuunganika nao kwa OTP tu.
  ///
  /// Android 10+: inawasha hotspot (Wi-Fi Direct) ambayo jina lake ni la kudumu na
  /// password yake inatokana na OTP. Kifaa cha TUMA kinaihesabu password hiyo chenyewe,
  /// kwa hiyo hakuna QR wala kuandika password. Inawashwa hata kama kifaa kiko kwenye Wi-Fi.
  /// Android ya zamani: hotspot ya kawaida ya PENGUIN (QR/SSID/password) kama hakuna Wi-Fi.
  Future<void> ensureNetwork() async {
    if (networkBusy || _disposed) return;
    networkBusy = true;
    notifyListeners();
    try {
      final radioErr = await _prepareRadios();
      if (_disposed) return;
      if (radioErr != null) {
        hotspot = null;
        networkFailed = true;
        networkNote = HotspotException(radioErr).text;
        _autoTries++;
        localIps = await listLocalIps();
        return;
      }
      if (_joinedSender && await hasLanNetwork()) return;
      final since = _hostSince;
      if (since != null) {
        final expired = !_peerSeen &&
            DateTime.now().difference(since) > const Duration(seconds: 30);
        if (!expired && Platform.isWindows) return;
        if (expired) {
          _hostSince = null;
          _otpHotspotFor = null;
          hotspot = null;
          _winRounds = 0;
          await HotspotService.stopOtp();
          if (Platform.isAndroid) {
            _joinRounds = 0;
            if (await _joinSender()) return;
          }
        }
      }
      _joinedSender = false;
      var handled = false;
      if (HotspotService.otpSupported && !_otpUnsupported) {
        final sdk = await RadioService.sdkInt();
        if (_otpHotspotFor == otp &&
            hotspot != null &&
            sdk > 0 &&
            sdk < 26 &&
            !await HotspotService.legacyActive()) {
          // Hotspot ya Android ya zamani imezimwa (mtumiaji au mfumo): iwashe tena.
          _otpHotspotFor = null;
          hotspot = null;
        }
        if (_otpHotspotFor == otp && hotspot != null) {
          handled = true; // hotspot ya OTP hii ipo tayari
        } else {
          final usedOtp = otp;
          final pass = otpWifiPassphrase(usedOtp);
          final err = await HotspotService.startOtp(kOtpWifiSsid, pass);
          if (_disposed) {
            await HotspotService.stopOtp();
            return;
          }
          if (err == null) {
            _otpHotspotFor = usedOtp;
            _hostSince = DateTime.now();
            hotspot = HotspotInfo(kOtpWifiSsid, pass);
            _hotspotIsOurs = true;
            networkFailed = false;
            networkNote = null;
            _autoTries = 0;
            handled = true;
            await Future<void>.delayed(const Duration(seconds: 1));
          } else if (err == 'unsupported') {
            _otpUnsupported = true;
          } else {
            // Ruhusa, Wi-Fi imezimwa, au kifaa kimeshindwa: eleza, lakini kama kuna
            // mtandao wa ndani (Wi-Fi) kazi inaendelea kwa njia ya kawaida.
            _otpHotspotFor = null;
            hotspot = null;
            if (await hasLanNetwork()) {
              networkFailed = false;
              networkNote = null;
            } else if (err != 'permission' && err != 'wifi_off' && _joinRounds < 3) {
              if (!await _joinSender()) networkFailed = false; // jaribu tena baada ya sekunde 5
            } else if (!_assisted && err != 'permission' && err != 'wifi_off') {
              // Njia za kiotomatiki zimeshindwa: msaidie mtumiaji kuwasha hotspot kwa mguso mmoja.
              final ok = await _assistManualHotspot();
              if (_disposed) return;
              networkFailed = !ok;
              networkNote = ok ? null : HotspotException(err).text;
              if (!ok) _autoTries++;
            } else {
              networkFailed = true;
              networkNote = HotspotException(err).text;
              _autoTries++;
            }
            handled = true;
          }
        }
      }
      if (!handled && await HotspotService.legacyActive() && HotspotService.current != null) {
        // Hotspot ya kawaida (Android 5-7) tuliyoiwasha tayari inafanya kazi.
        hotspot = HotspotService.current;
        _hotspotIsOurs = true;
        networkFailed = false;
        networkNote = null;
        _autoTries = 0;
        handled = true;
      }
      if (!handled) {
        if (await hasLanNetwork()) {
          networkFailed = false;
          networkNote = null;
          _autoTries = 0;
          hotspot = HotspotService.current;
          // Mpe TUMA ~sekunde 15 atupate kwenye Wi-Fi hii, kisha jaribu hotspot yake.
          if (Platform.isAndroid && _otpUnsupported && hotspot == null &&
              ++_lanRounds > 3 && _joinRounds < 3) {
            await _joinSender();
          }
        } else if (Platform.isAndroid && _otpUnsupported && _joinRounds < 3) {
          await _joinSender();
        } else if (HotspotService.supported) {
          try {
            final info = await HotspotService.start();
            if (_disposed) {
              await HotspotService.stop();
              return;
            }
            hotspot = info;
            _hotspotIsOurs = true;
            networkFailed = false;
            networkNote = null;
            _autoTries = 0;
            await Future<void>.delayed(const Duration(seconds: 1));
          } on HotspotException catch (e) {
            hotspot = null;
            // Njia zote za kiotomatiki zimeshindwa: msaidie mtumiaji kuwasha hotspot kwa mguso
            // mmoja na gundua yenyewe ikiwaka (inajaribu mara moja kwa kila "Jaribu tena").
            if (!_assisted && e.code != 'permission') {
              final ok = await _assistManualHotspot();
              if (_disposed) return;
              if (ok) {
                networkFailed = false;
                networkNote = null;
                _autoTries = 0;
              } else {
                networkFailed = true;
                networkNote = e.text;
                _autoTries++;
              }
            } else {
              networkFailed = true;
              networkNote = e.text;
              _autoTries++;
            }
          }
        } else if (Platform.isWindows) {
          // Kompyuta haiwezi kuwasha hotspot bila internet. Badala yake inajaribu kujiunganisha
          // yenyewe kwenye hotspot ambayo kifaa cha TUMA (Android 10+) kinawasha kwa OTP hii.
          _setNetStatus(tr('Inatafuta hotspot ya kifaa cha TUMA...'));
          final err = await WifiWindows.connect(kOtpWifiSsid, otpWifiPassphrase(otp),
              autoReconnect: false);
          hotspot = null;
          if (err == null && await hasLanNetwork()) {
            networkFailed = false;
            networkNote = null;
            _autoTries = 0;
          } else {
            // Hesabu ya majaribio haiongezeki: inaendelea kujaribu kila baada ya sekunde ~5.
            if (++_winRounds >= 2 &&
                await WifiWindows.startHotspot(kOtpWifiSsid, otpWifiPassphrase(otp)) == null) {
              _hostSince = DateTime.now();
            }
            networkFailed = true;
            networkNote =
                tr('Hujaunganishwa kwenye Wi-Fi. PENGUIN inasubiri kifaa cha TUMA (simu) kiwashe hotspot kwa OTP hii, na itajiunganisha yenyewe. Au unganisha kompyuta kwenye Wi-Fi/hotspot kwa mkono.');
          }
        } else {
          hotspot = null;
          networkFailed = true;
          networkNote =
              tr('Hujaunganishwa kwenye Wi-Fi. Unganisha kifaa kwenye hotspot ya simu, kisha rudi hapa.');
          _autoTries++;
        }
      }
      localIps = await listLocalIps();
    } finally {
      networkBusy = false;
      networkStatus = null;
      if (!_disposed) notifyListeners();
    }
  }

  bool _assisted = false;

  /// Fungua ukurasa wa hotspot wa simu na subiri (hadi sekunde 90) hotspot iwake.
  /// Inarudisha true ikiwaka (au mtandao wa ndani ukipatikana).
  Future<bool> _assistManualHotspot() async {
    _assisted = true;
    await HotspotService.openTetherSettings();
    final end = DateTime.now().add(const Duration(seconds: 90));
    while (!_disposed && DateTime.now().isBefore(end)) {
      _setNetStatus(tr('Washa "Portable hotspot" kwenye ukurasa uliofunguka, kisha rudi kwenye PENGUIN. Inasubiri...'));
      if (await HotspotService.apActive() || await hasLanNetwork()) {
        hotspot = await HotspotService.currentAp();
        _hotspotIsOurs = false; // hotspot ya mtumiaji: usiizime tukitoka
        await Future<void>.delayed(const Duration(seconds: 1));
        return true;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    return false;
  }

  /// Mtumiaji amebonyeza "Jaribu tena".
  Future<void> retryNetwork() {
    _assisted = false;
    _autoTries = 0;
    networkFailed = false;
    return ensureNetwork();
  }

  void _onUdp(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final udp = _udp;
    if (udp == null) return;
    final d = udp.receive();
    if (d == null) return;
    final msg = utf8.decode(d.data, allowMalformed: true);
    if (msg != kDiscoveryQuery) return;
    _peerSeen = true;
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
      _peerSeen = true;
      final path = req.uri.path;
      if (req.method == 'GET' && path == '/hello') {
        await _hello(req);
      } else if (req.method == 'POST' && path == '/pair') {
        await _pair(req);
      } else if (req.method == 'PUT' && path == '/upload') {
        await incoming.handleUpload(req, sessionToken, _sessionKey);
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
    if (_pending.length >= 20) _pending.remove(_pending.keys.first);
    final nonce = generateNonce();
    final eph = await newEphemeral();
    _pending[nonce] = eph;
    await _json(req, 200, {
      'ok': true,
      'app': kAppId,
      'name': deviceName,
      'nonce': nonce,
      'pub': eph.pubB64,
    });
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
    final pubS = data['pub']?.toString() ?? '';
    final name = data['name']?.toString() ?? tr('Kifaa');

    if (DateTime.now().isAfter(otpExpiresAt)) {
      _newOtp();
      notifyListeners();
      await _json(req, 403, {'ok': false, 'error': 'otp_expired'});
      return;
    }
    final eph = _pending.remove(nonce);
    if (eph == null || pubS.isEmpty) {
      await _json(req, 403, {'ok': false, 'error': 'bad_nonce'});
      return;
    }

    final pubR = eph.pubB64;
    final expected = computeProof(otp, 'pair|$nonce|$pubR|$pubS');
    if (constantTimeEquals(expected, proof)) {
      Uint8List key;
      try {
        key = await deriveSessionKey(eph, base64Url.decode(pubS), utf8.encode(nonce),
            'penguin-session-v1|$pubR|$pubS');
      } catch (_) {
        await _json(req, 400, {'ok': false, 'error': 'bad_request'});
        return;
      }
      _sessionKey = key;
      sessionToken = generateNonce();
      peerName = name;
      final rPort = data['reversePort'];
      final rToken = data['reverseToken']?.toString();
      final addr = req.connectionInfo?.remoteAddress.address;
      if (rPort is int && rToken != null && rToken.isNotEmpty && addr != null) {
        reverseSession = SendSession(FoundDevice(name, addr, rPort), rToken, deviceName, key);
      }
      status = ReceiverStatus.paired;
      notifyListeners();
      await _json(req, 200, {
        'ok': true,
        'token': sessionToken,
        'name': deviceName,
        'proof': computeProof(otp, 'resp|$nonce|$pubR|$pubS'),
      });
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
    // Zima hotspot kama PENGUIN ndiyo iliyoiwasha.
    if (_otpHotspotFor != null) {
      _otpHotspotFor = null;
      await HotspotService.stopOtp();
    }
    if (_hotspotIsOurs) {
      _hotspotIsOurs = false;
      hotspot = null;
      await HotspotService.stop();
    }
  }

  @override
  void dispose() {
    WifiWindows.stopHotspot();
    HotspotService.leaveOtp();
    _disposed = true;
    incoming.removeListener(notifyListeners);
    incoming.dispose();
    stop();
    super.dispose();
  }
}

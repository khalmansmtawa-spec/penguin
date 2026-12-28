import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'capabilities.dart';
import 'crypto_session.dart';
import 'device_info.dart';
import 'hotspot.dart';
import 'incoming.dart';
import 'link.dart';
import 'models.dart';
import 'pglog.dart';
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

  /// Uwezo wa kifaa hiki na wa TUMA (wa TUMA ni null kama ana toleo la zamani).
  Capabilities? localCaps;
  Capabilities? peerCaps;

  /// Ishara kutoka kwa mwenzako baada ya kuunganishwa.
  void Function(String address)? onPing;
  void Function()? onBye;
  final Set<String> _seenSignals = <String>{};

  final String deviceName;

  HttpServer? _http;
  RawDatagramSocket? _udp;
  Timer? _timer;

  ReceiverStatus status = ReceiverStatus.starting;
  String? errorMessage;

  String otp = generateOtp();
  DateTime otpExpiresAt = DateTime.now().add(kOtpLifetime);
  DateTime _otpCreated = DateTime.now();
  int _failed = 0;
  final Map<String, Ephemeral> _pending = <String, Ephemeral>{};
  Uint8List? _sessionKey;

  String? sessionToken;
  String? peerName;
  List<String> localIps = <String>[];

  /// Nani anawasha hotspot (tarakimu ya kwanza ya OTP). Angalia protocol.dart.
  String _hint = kHintSenderHosts;

  /// Kweli kama POKEA hii ndiyo inawasha hotspot (TUMA inajiunga).
  bool get hostMode => _hint != kHintSenderHosts;

  /// Maelezo mafupi kwa mtumiaji kuhusu hali ya muunganisho (si kosa).
  String? roleNote;

  // ---- Mtandao ----
  /// Hotspot inayotumika sasa (ya PENGUIN au ya mtumiaji), kama ipo.
  HotspotInfo? hotspot;

  /// Kweli kama PENGUIN yenyewe imewasha hotspot hii (kwa hiyo itaizima ikitoka).
  bool _hotspotIsOurs = false;
  bool get hotspotAuto => _hotspotIsOurs;

  /// Kweli kama hotspot ya sasa ni ile ya OTP (TUMA anahitaji OTP tu).
  bool get otpHotspotActive => _otpHotspotFor != null;

  /// Kweli wakati mfumo unatayarisha mtandao.
  bool networkBusy = false;

  /// Kweli kama kuna kosa la kweli (Wi-Fi/Location/ruhusa) linalomhitaji mtumiaji.
  bool networkFailed = false;
  String? networkNote;

  /// OTP ambayo hotspot ya sasa ilitengenezwa nayo (password inatokana na OTP).
  String? _otpHotspotFor;
  bool _started = false;

  bool _joinedSender = false;
  int _joinRounds = 0;
  int _hostFailures = 0;
  DateTime? _lastJoinTry;
  bool _peerSeen = false;
  bool _assisted = false;

  /// Ujumbe wa kinachoendelea (mf. "Washa Wi-Fi kwenye kisanduku kilichotokea").
  String? networkStatus;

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
    otp = generateOtp(_hint);
    otpExpiresAt = DateTime.now().add(kOtpLifetime);
    _otpCreated = DateTime.now();
    _failed = 0;
    _pending.clear();
    _joinedSender = false;
    _joinRounds = 0;
    _lastJoinTry = null;
    _peerSeen = false;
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

  /// Kifaa hiki kinaweza kuwasha hotspot yenye jina/password zilizopangwa?
  Future<String> _detectHint() async {
    if (Platform.isAndroid) {
      final sdk = await RadioService.sdkInt();
      if (sdk >= 29) return kHintReceiverP2p; // Wi-Fi Direct
      if (sdk >= 21 && sdk < 26) return kHintReceiverLegacy; // Android 5-7
      // Android 8-9: Android hairuhusu app kuchagua jina/password ya hotspot.
    }
    return kHintSenderHosts;
  }

  Future<void> start() async {
    try {
      _hint = await _detectHint();
      otp = generateOtp(_hint);
      otpExpiresAt = DateTime.now().add(kOtpLifetime);
      _otpCreated = DateTime.now();
      PgLog.add('POKEA: imeanza, mwongozo=$_hint (${hostMode ? 'POKEA inawasha hotspot' : 'TUMA inawasha hotspot, POKEA inajiunga'})');

      localIps = await listLocalIps();
      // Hifadhi ikishindikana, kifaa bado kinaweza kutuma: usisimamishe kila kitu.
      var canStore = true;
      try {
        await incoming.init();
      } catch (e) {
        canStore = false;
        PgLog.add('POKEA: folda ya kuhifadhi imeshindikana: $e');
      }
      localCaps = await detectCapabilities(receive: canStore);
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
        // Kila sekunde 5 hakikisha mtandao bado upo (mfano hotspot imezimwa).
        if ((_tick % 5 == 0) &&
            status == ReceiverStatus.waiting &&
            !networkBusy &&
            (!networkFailed || _autoTries < kMaxAutoNetworkTries)) {
          unawaited(ensureNetwork());
        }
        notifyListeners();
      });
      unawaited(ensureNetwork());
    } catch (e) {
      status = ReceiverStatus.error;
      errorMessage = tr('Imeshindwa kuanza: {0}', [e]);
    }
    notifyListeners();
  }

  /// Washa Wi-Fi (Android: daima; Windows: kama hakuna mtandao) na Location (Android).
  /// Inarudisha null ikifanikiwa, au msimbo wa kosa.
  Future<String?> _prepareRadios() async {
    if (Platform.isAndroid) {
      // Android 7 na chini: hotspot ya kawaida haihitaji Wi-Fi wala Location.
      final sdk = await RadioService.sdkInt();
      if (sdk > 0 && sdk < 26 && hostMode) return null;
      if (!await RadioService.wifiOn()) {
        _otpHotspotFor = null;
        _hotspotIsOurs = false;
        hotspot = null;
      }
      final w = await RadioService.ensureWifi(onStatus: _setNetStatus);
      if (w != null) return w;
      return RadioService.ensureLocation(onStatus: _setNetStatus);
    }
    if (Platform.isWindows && !await hasLanNetwork()) {
      final w = await RadioService.ensureWifi(onStatus: _setNetStatus);
      if (w != null) return w;
    }
    return null;
  }

  /// Hakikisha kuna mtandao ambao TUMA inaweza kuunganika nao kwa OTP tu.
  /// Jukumu limeamuliwa na OTP yenyewe: ama POKEA inawasha hotspot, ama POKEA inajiunga
  /// na hotspot ya TUMA. Hakuna kubadilishana majukumu kwa muda (ndiko kulikosababisha
  /// vifaa viwili kukwama kila kimoja kikisubiri kingine).
  Future<void> ensureNetwork() async {
    if (networkBusy || _disposed) return;
    networkBusy = true;
    notifyListeners();
    try {
      final radioErr = await _prepareRadios();
      if (_disposed) return;
      if (radioErr != null) {
        PgLog.add('POKEA: redio/ruhusa: $radioErr');
        hotspot = null;
        networkFailed = true;
        networkNote = HotspotException(radioErr).text;
        _autoTries++;
        localIps = await listLocalIps();
        return;
      }
      if (hostMode) {
        await _ensureHosting();
      } else {
        await _ensureJoining();
      }
      localIps = await listLocalIps();
    } finally {
      networkBusy = false;
      networkStatus = null;
      if (!_disposed) notifyListeners();
    }
  }

  /// Mtandao umepotea baada ya kuunganishwa: uwashe au ujiunge tena (OTP ile ile).
  Future<void> recoverNetwork() async {
    if (_disposed || await hasLanNetwork()) return;
    _otpHotspotFor = null;
    hotspot = null;
    _joinedSender = false;
    _peerSeen = false;
    await ensureNetwork();
  }

  /// POKEA inawasha hotspot (Android 10+ Wi-Fi Direct, au Android 5-7 hotspot ya kawaida).
  Future<void> _ensureHosting() async {
    final legacy = _hint == kHintReceiverLegacy;
    if (_otpHotspotFor == otp && hotspot != null) {
      if (!legacy || await HotspotService.legacyActive()) {
        networkFailed = false;
        return;
      }
      _otpHotspotFor = null; // hotspot ya zamani imezimwa: iwashe tena
      hotspot = null;
    }
    final usedOtp = otp;
    final ssid = ssidForHint(_hint);
    final pass = otpWifiPassphrase(usedOtp);
    PgLog.add('POKEA: inawasha hotspot "$ssid"');
    final err = await HotspotService.startOtp(ssid, pass);
    if (_disposed) {
      await HotspotService.stopOtp();
      return;
    }
    if (err == null) {
      PgLog.add('POKEA: hotspot "$ssid" imewaka');
      _otpHotspotFor = usedOtp;
      hotspot = HotspotInfo(ssid, pass);
      _hotspotIsOurs = true;
      networkFailed = false;
      networkNote = null;
      roleNote = null;
      _autoTries = 0;
      _hostFailures = 0;
      await Future<void>.delayed(const Duration(seconds: 1));
      return;
    }
    PgLog.add('POKEA: hotspot imeshindwa: $err');
    _otpHotspotFor = null;
    hotspot = null;
    if (err == 'permission' || err == 'wifi_off' || err == 'write_settings') {
      networkFailed = true;
      networkNote = HotspotException(err).text;
      _autoTries++;
      return;
    }
    _hostFailures++;
    if (err == 'unsupported' || _hostFailures >= 2) {
      // Simu hii haiwezi kuwasha hotspot: TUMA ndiyo itawasha, POKEA itajiunga.
      // OTP mpya inabeba mwongozo huo, kwa hiyo TUMA inajua bila kuambiwa.
      _hint = kHintSenderHosts;
      _hostFailures = 0;
      _newOtp();
      networkFailed = false;
      networkNote = null;
      roleNote = tr('Simu hii haikuweza kuwasha hotspot. OTP imebadilishwa: andika OTP MPYA kwenye kifaa cha TUMA. Kifaa cha TUMA kitawasha hotspot na PENGUIN hii itajiunga yenyewe.');
      PgLog.add('POKEA: nimebadilisha jukumu -> TUMA inawasha hotspot');
      return;
    }
    networkFailed = true;
    networkNote = HotspotException(err).text;
    _autoTries++;
  }

  /// POKEA haiwezi kuwasha hotspot: inasubiri hotspot ya TUMA na kujiunga nayo.
  Future<void> _ensureJoining() async {
    if (_peerSeen) return; // TUMA ameshatufikia: usiguse mtandao
    if (_joinedSender && await hasLanNetwork()) {
      networkFailed = false;
      return;
    }
    _joinedSender = false;
    hotspot = null;
    roleNote = tr('PENGUIN inasubiri kifaa cha TUMA kiwashe hotspot kwa OTP hii, kisha itajiunga yenyewe. Andika OTP kwenye kifaa cha TUMA.');

    // Ikiwa tuko kwenye Wi-Fi ya router, mpe TUMA nafasi ya kutupata hapo kwanza
    // (kujiunga na hotspot kungetutoa kwenye router).
    final onLan = await hasLanNetwork();
    if (onLan && DateTime.now().difference(_otpCreated) < const Duration(seconds: 25)) {
      return;
    }
    final last = _lastJoinTry;
    if (last != null && DateTime.now().difference(last) < const Duration(seconds: 5)) return;
    _lastJoinTry = DateTime.now();

    // TUMA inaweza kuwasha Wi-Fi Direct (DIRECT-...) au hotspot ya kawaida (PENGUIN-LINK).
    final seen = Platform.isWindows
        ? await WifiWindows.visibleSsids()
        : await HotspotService.scanSsids();
    final candidates = <String>[kOtpWifiSsid, kLegacyWifiSsid];
    final visible = candidates.where(seen.contains).toList();
    final ssid = visible.isNotEmpty ? visible.first : candidates[_joinRounds % 2];
    _joinRounds++;
    PgLog.add('POKEA: kujiunga "$ssid" (zinazoonekana: ${visible.isEmpty ? 'hakuna' : visible.join(',')}, jumla ${seen.length}) raundi $_joinRounds');
    _setNetStatus(tr('Inatafuta hotspot ya kifaa cha TUMA...'));

    String? err;
    final pass = otpWifiPassphrase(otp);
    if (Platform.isWindows) {
      err = await WifiWindows.connect(ssid, pass, autoReconnect: false);
    } else if (Platform.isAndroid) {
      final w = await RadioService.ensureWifi(onStatus: _setNetStatus);
      if (w != null) {
        err = w;
      } else {
        err = await HotspotService.joinOtp(ssid, pass);
        if (err != null) await HotspotService.leaveOtp();
      }
    } else {
      err = 'unsupported';
    }
    if (_disposed) return;
    if (err == null && await hasLanNetwork()) {
      PgLog.add('POKEA: nimejiunga "$ssid"');
      _joinedSender = true;
      networkFailed = false;
      networkNote = null;
      _autoTries = 0;
      return;
    }
    PgLog.add('POKEA: kujiunga kumeshindwa: ${err ?? 'hakuna IP'}');
    // Baada ya majaribio mengi, msaidie mtumiaji kuwasha hotspot ya simu kwa mkono.
    if (_joinRounds >= 6 && !_assisted && Platform.isAndroid) {
      final ok = await _assistManualHotspot();
      if (_disposed) return;
      if (ok) {
        networkFailed = false;
        networkNote = null;
      }
    }
  }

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
    _joinRounds = 0;
    _lastJoinTry = null;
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
      if (req.method == 'GET' && (path == '/ping' || path == '/bye')) {
        if (await acceptSignal(req, _sessionKey, _seenSignals)) {
          if (path == '/ping') {
            onPing?.call(req.connectionInfo?.remoteAddress.address ?? '');
          } else {
            onBye?.call();
          }
        }
        return;
      }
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
      // Uwezo wa TUMA unakubaliwa tu ukiwa umethibitishwa kwa OTP.
      final theirs = data['caps']?.toString();
      if (theirs != null &&
          constantTimeEquals(capabilitiesProof(otp, 's', nonce, theirs),
              data['capsProof']?.toString() ?? '')) {
        peerCaps = Capabilities.decode(theirs);
      }
      final mine = localCaps?.encode();
      status = ReceiverStatus.paired;
      notifyListeners();
      await _json(req, 200, {
        'ok': true,
        'token': sessionToken,
        'name': deviceName,
        'proof': computeProof(otp, 'resp|$nonce|$pubR|$pubS'),
        if (mine != null) ...{
          'caps': mine,
          'capsProof': capabilitiesProof(otp, 'r', nonce, mine),
        },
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

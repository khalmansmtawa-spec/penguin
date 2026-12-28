import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'capabilities.dart';
import 'crypto_session.dart';
import 'file_hash.dart';
import 'hotspot.dart';
import 'protocol.dart';
import 'models.dart';
import 'pglog.dart';
import 'radio.dart';
import 'wifi_windows.dart';
import 'i18n.dart';

export 'models.dart';

class PairResult {
  PairResult.success(this.device, this.token, this.peerName, this.key, [this.peerCaps])
      : ok = true,
        error = null;
  PairResult.failure(this.error)
      : ok = false,
        device = null,
        token = null,
        peerName = null,
        key = null,
        peerCaps = null;

  final bool ok;
  final String? error;
  final FoundDevice? device;
  final String? token;
  final String? peerName;
  final Uint8List? key;

  /// Uwezo wa POKEA; null kama ana toleo la zamani.
  final Capabilities? peerCaps;
}

/// Upande wa TUMA: unatafuta vifaa vya PENGUIN kwa UDP broadcast
/// kisha unajithibitisha kwa OTP.
class SenderService {
  /// Uwezo wa kifaa hiki; unawekwa kabla ya kuunganisha.
  static Capabilities? localCaps;

  /// Anwani za broadcast: 255.255.255.255 na x.y.z.255 za kila mtandao.
  static Future<List<InternetAddress>> _broadcastTargets() async {
    final targets = <String>{'255.255.255.255'};
    for (final ip in await listLocalIps()) {
      final p = ip.split('.');
      if (p.length == 4) targets.add('${p[0]}.${p[1]}.${p[2]}.255');
    }
    return targets.map((e) => InternetAddress(e)).toList();
  }

  static Future<List<FoundDevice>> discover(
      {Duration timeout = const Duration(seconds: 3)}) async {
    final found = <String, FoundDevice>{};
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    try {
      socket.broadcastEnabled = true;
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final d = socket.receive();
        if (d == null) return;
        try {
          final m = jsonDecode(utf8.decode(d.data, allowMalformed: true));
          if (m is Map && m['app'] == kAppId) {
            final port = (m['port'] is int) ? m['port'] as int : kHttpPort;
            found[d.address.address] =
                FoundDevice(m['name']?.toString() ?? tr('Kifaa'), d.address.address, port);
          }
        } catch (_) {}
      });

      final targets = await _broadcastTargets();
      final data = utf8.encode(kDiscoveryQuery);
      final end = DateTime.now().add(timeout);
      while (DateTime.now().isBefore(end)) {
        for (final t in targets) {
          try {
            socket.send(data, t, kDiscoveryPort);
          } catch (_) {}
        }
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    } finally {
      socket.close();
    }
    return found.values.toList();
  }

  /// Njia mbadala ya kutafuta: inajaribu kila IP ya x.y.z.1-254 kwenye mitandao
  /// ya kifaa hiki kwa kuuliza /hello kwenye port ya PENGUIN.
  static Future<List<FoundDevice>> scanSubnets(
      {Duration timeout = const Duration(milliseconds: 700), String? onlyPrefix}) async {
    final ips = await listLanIps();
    final mine = ips.toSet();
    final prefixes = <String>{};
    for (final ip in ips) {
      final p = ip.split('.');
      if (p.length == 4) prefixes.add('${p[0]}.${p[1]}.${p[2]}');
    }
    if (onlyPrefix != null) {
      prefixes.removeWhere((x) => x != onlyPrefix);
    }
    final found = <String, FoundDevice>{};
    for (final prefix in prefixes) {
      final hosts = <String>[
        for (var i = 1; i < 255; i++) '$prefix.$i',
      ].where((h) => !mine.contains(h)).toList();
      for (var i = 0; i < hosts.length; i += 64) {
        final batch = hosts.skip(i).take(64);
        final res = await Future.wait(batch.map((h) => _probe(h, timeout)));
        for (final d in res) {
          if (d != null) found[d.address] = d;
        }
      }
    }
    return found.values.toList();
  }

  static Future<FoundDevice?> _probe(String host, Duration timeout) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(
          Uri(scheme: 'http', host: host, port: kHttpPort, path: '/hello'));
      final res = await req.close().timeout(timeout * 4);
      final body = await res.transform(utf8.decoder).join();
      final m = jsonDecode(body);
      if (m is Map && m['app'] == kAppId) {
        return FoundDevice(m['name']?.toString() ?? tr('Kifaa'), host, kHttpPort);
      }
    } catch (_) {}
    finally {
      client.close(force: true);
    }
    return null;
  }

  /// Tafuta vifaa, kisha jaribu kila kimoja kwa OTP hadi kimoja ikubali.
  /// Ikikosa kifaa, inajaribu tena hadi mara 3 yenyewe (mtandao wa hotspot
  /// unaweza kuchelewa kidogo kuwa tayari).
  static Future<PairResult> discoverAndPair(String otp, String myName,
      {int? reversePort,
      String? reverseToken,
      int rounds = 3,
      void Function(String)? onStatus}) async {
    if (!await hasLanNetwork()) return PairResult.failure('no_network');
    PairResult last = PairResult.failure('no_device');
    for (var round = 1; round <= rounds; round++) {
      onStatus?.call(round == 1
          ? tr('Inatafuta kifaa cha POKEA...')
          : tr('Inajaribu tena ({0}/{1})...', [round, rounds]));
      var devices = await discover();
      // UDP broadcast mara nyingi inazuiwa (firewall, router, hotspot).
      // Njia mbadala: tafuta moja kwa moja kwa HTTP kwenye mtandao wote wa ndani.
      if (devices.isEmpty) devices = await scanSubnets();
      for (final d in devices) {
        onStatus?.call(tr('Inaunganisha na {0}...', [d.name]));
        final r = await pair(d, otp, myName,
            reversePort: reversePort, reverseToken: reverseToken);
        if (r.ok) return r;
        last = r;
      }
      // Kifaa kimepatikana na kimekataa (OTP mbaya n.k.): kurudia hakusaidii.
      if (devices.isNotEmpty &&
          last.error != 'connection_failed' &&
          last.error != 'timeout') {
        return last;
      }
      if (round < rounds) await Future<void>.delayed(const Duration(seconds: 2));
    }
    return last;
  }


  /// Makosa yanayoonyesha kuwa kifaa cha POKEA kimepatikana na kimekataa:
  /// kujaribu njia nyingine hakusaidii.
  static bool _isDefinitive(String? e) =>
      e == 'wrong_otp' ||
      e == 'too_many_attempts' ||
      e == 'otp_expired' ||
      e == 'busy' ||
      e == 'server_auth_failed' ||
      e == 'bad_response';

  /// Kifaa hiki kinaweza kuwasha hotspot yenye jina/password zilizopangwa?
  static Future<bool> _canHost() async {
    if (Platform.isAndroid) {
      final sdk = await RadioService.sdkInt();
      return sdk >= 29 || (sdk >= 21 && sdk < 26);
    }
    return Platform.isWindows; // Wi-Fi Direct: inajaribiwa, kadi za zamani zinaweza kushindwa
  }

  /// Njia kuu ya TUMA: mtumiaji anaandika OTP tu.
  ///
  /// 1) Kama tuko kwenye mtandao mmoja na POKEA (router au hotspot ya mkono), inaunganisha.
  /// 2) Vinginevyo jukumu linaamuliwa na tarakimu ya kwanza ya OTP (POKEA ndiyo iliyoiweka):
  ///    - '1'/'2': POKEA inawasha hotspot, TUMA inajiunga nayo.
  ///    - '3': POKEA haiwezi kuwasha hotspot, TUMA inawasha na POKEA inajiunga.
  ///    Hakuna kubadilishana majukumu: kila upande unajua kinachotakiwa kutoka kwenye OTP.
  static Future<PairResult> connectByOtp(String otp, String myName,
      {int? reversePort,
      String? reverseToken,
      void Function(String)? onStatus}) async {
    PairResult last = PairResult.failure('no_device');
    final hint = otpHint(otp);
    PgLog.add('TUMA: imeanza, mwongozo wa OTP=$hint');

    // 0) Washa Wi-Fi kwa lazima (Android: daima; Windows: kama hakuna mtandao).
    if (Platform.isAndroid || !await hasLanNetwork()) {
      final w = await RadioService.ensureWifi(onStatus: onStatus);
      if (w != null && !(w == 'no_wifi' && await hasLanNetwork())) {
        PgLog.add('TUMA: Wi-Fi: $w');
        return PairResult.failure(w);
      }
    }

    // 1) Mtandao uliopo tayari.
    await HotspotService.bindWifi();
    if (await hasLanNetwork()) {
      onStatus?.call(tr('Inatafuta kifaa cha POKEA...'));
      last = await discoverAndPair(otp, myName,
          reversePort: reversePort,
          reverseToken: reverseToken,
          rounds: 1,
          onStatus: onStatus);
      PgLog.add('TUMA: mtandao uliopo -> ${last.ok ? 'imefanikiwa' : last.error}');
      if (last.ok || _isDefinitive(last.error)) return last;
    }

    if (!Platform.isAndroid && !Platform.isWindows) return last;

    if (hint == kHintSenderHosts) {
      // 2a) TUMA inawasha hotspot, POKEA inajiunga.
      if (!await _canHost()) {
        PgLog.add('TUMA: kifaa hiki hakiwezi kuwasha hotspot, na POKEA pia haiwezi');
        return PairResult.failure('no_host');
      }
      await HotspotService.leaveOtp();
      last = await _hostAndWait(otp, myName,
          reversePort: reversePort, reverseToken: reverseToken, onStatus: onStatus);
      if (last.ok || _stop(last.error)) return last;
    } else {
      // 2b) POKEA inawasha hotspot, TUMA inajiunga (mpaka mara 3).
      await HotspotService.stopOtp();
      final ssid = (hint == kHintReceiverLegacy) ? kLegacyWifiSsid : kOtpWifiSsid;
      for (var attempt = 0; attempt < 3; attempt++) {
        final w = await RadioService.ensureWifi(onStatus: onStatus);
        if (w != null) return PairResult.failure(w);
        last = await _joinReceiver(otp, myName, ssid,
            reversePort: reversePort, reverseToken: reverseToken, onStatus: onStatus);
        if (last.ok || _stop(last.error)) return last;
        PgLog.add('TUMA: jaribio ${attempt + 1}/3 limeshindwa: ${last.error}');
      }
    }

    // 3) Jaribio la mwisho: huenda tuko kwenye mtandao mmoja sasa.
    if (await hasLanNetwork()) {
      final found = await discoverAndPair(otp, myName,
          reversePort: reversePort, reverseToken: reverseToken,
          rounds: 1, onStatus: onStatus);
      if (found.ok || _stop(found.error)) return found;
    }
    return last;
  }

  static bool _stop(String? e) =>
      _isDefinitive(e) || e == 'permission' || e == 'wifi_off' || e == 'no_wifi';

  static Future<PairResult> _joinReceiver(String otp, String myName, String ssid,
      {int? reversePort, String? reverseToken, void Function(String)? onStatus}) async {
    PairResult last = PairResult.failure('join_failed');
    final before = (await listLanIps()).toSet();
    final pass = otpWifiPassphrase(otp);

    final seen = Platform.isWindows
        ? await WifiWindows.visibleSsids()
        : await HotspotService.scanSsids();
    PgLog.add('TUMA: kujiunga "$ssid"; inaonekana: ${seen.contains(ssid) ? 'NDIYO' : 'hapana'} (jumla ${seen.length})');
    onStatus?.call(tr('Inajiunganisha kwenye hotspot ya POKEA...'));
    if (Platform.isAndroid) {
      final loc = await RadioService.ensureLocation(onStatus: onStatus);
      if (loc != null) return PairResult.failure(loc);
      final err = await HotspotService.joinOtp(ssid, pass);
      if (err != null) {
        PgLog.add('TUMA: kujiunga kumeshindwa: $err');
        return PairResult.failure(err == 'unsupported' ? 'join_failed' : err);
      }
    } else if (Platform.isWindows) {
      final err = await WifiWindows.connect(ssid, pass, autoReconnect: false);
      if (err != null) {
        PgLog.add('TUMA: netsh: $err');
        return PairResult.failure('join_failed');
      }
    } else {
      return last;
    }

    if (!await _waitForNewLanIp(before, const Duration(seconds: 25))) {
      if (Platform.isAndroid) await HotspotService.leaveOtp();
      PgLog.add('TUMA: hakuna IP mpya baada ya kujiunga');
      return PairResult.failure('join_failed');
    }

    // Hotspot za simu zina IP tofauti (192.168.49.1, 192.168.43.1, ...): tafuta mwenyeji.
    onStatus?.call(tr('Inaunganisha na kifaa cha POKEA...'));
    for (var attempt = 0; attempt < 8; attempt++) {
      final hosts = await _findHostsOnGroup(before);
      for (final d in hosts) {
        final r = await pair(d, otp, myName,
            reversePort: reversePort, reverseToken: reverseToken);
        if (r.ok) return r;
        last = r;
        if (_isDefinitive(r.error)) break;
      }
      if (_isDefinitive(last.error)) break;
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    PgLog.add('TUMA: pair: ${last.error}');
    if (!last.ok && Platform.isAndroid && _isDefinitive(last.error) == false) {
      await HotspotService.leaveOtp();
    }
    return last;
  }

  /// TUMA inawasha hotspot yake (password kutoka OTP) na kusubiri POKEA ijiunganishe
  /// yenyewe (hadi sekunde 75), kisha inaunganisha kwa OTP.
  static Future<PairResult> _hostAndWait(String otp, String myName,
      {int? reversePort, String? reverseToken, void Function(String)? onStatus}) async {
    onStatus?.call(tr('Inawasha hotspot ya kifaa hiki ili POKEA ijiunganishe...'));
    final pass = otpWifiPassphrase(otp);
    var ssid = kOtpWifiSsid;
    if (Platform.isAndroid && await RadioService.sdkInt() < 26) ssid = kLegacyWifiSsid;
    PgLog.add('TUMA: inawasha hotspot "$ssid"');
    final err = Platform.isWindows
        ? await WifiWindows.startHotspot(ssid, pass)
        : await HotspotService.startOtp(ssid, pass);
    if (err != null) {
      PgLog.add('TUMA: hotspot imeshindwa: $err');
      // Android 8-9 / Windows ya zamani: hakuna aliyeweza kuwasha hotspot.
      return PairResult.failure(err == 'unsupported' || err == 'hotspot_failed' ? 'no_host' : err);
    }
    PgLog.add('TUMA: hotspot "$ssid" imewaka, inasubiri POKEA');
    PairResult last = PairResult.failure('join_failed');
    final end = DateTime.now().add(const Duration(seconds: 75));
    while (DateTime.now().isBefore(end)) {
      onStatus?.call(tr('Inasubiri kifaa cha POKEA kijiunganishe...'));
      final devices = await scanSubnets();
      for (final d in devices) {
        onStatus?.call(tr('Inaunganisha na {0}...', [d.name]));
        final r = await pair(d, otp, myName,
            reversePort: reversePort, reverseToken: reverseToken);
        if (r.ok) return r;
        last = r;
        if (_isDefinitive(r.error)) {
          await HotspotService.stopOtp();
          return r;
        }
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    PgLog.add('TUMA: POKEA haikujiunga ndani ya sekunde 75');
    await HotspotService.stopOtp();
    return last;
  }

  /// Subiri hadi kifaa kipate IP mpya ya Wi-Fi (mtandao wa hotspot ya POKEA, subnet yoyote).
  static Future<bool> _waitForNewLanIp(Set<String> before, Duration timeout) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      final ips = await listLanIps();
      if (ips.any((ip) => !before.contains(ip))) return true;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    // Muunganisho ulifanikiwa lakini IP ni ile ile: endelea mradi kuna Wi-Fi.
    return (await listLanIps()).isNotEmpty;
  }

  /// Tafuta kifaa cha POKEA kwenye mtandao wa hotspot: .1 ya kila subnet na 192.168.49.1
  /// kwanza (haraka), kisha skani ya subnet zote za Wi-Fi.
  static Future<List<FoundDevice>> _findHostsOnGroup(Set<String> before) async {
    final all = await listLanIps();
    final fresh = all.where((ip) => !before.contains(ip)).toList();
    final src = fresh.isEmpty ? all : fresh;
    final hosts = <String>{kOtpHotspotIp};
    for (final ip in src) {
      final p = ip.split('.');
      if (p.length == 4) hosts.add('${p[0]}.${p[1]}.${p[2]}.1');
    }
    final res = await Future.wait(
        hosts.map((h) => _probe(h, const Duration(milliseconds: 1500))));
    final found = res.whereType<FoundDevice>().toList();
    if (found.isNotEmpty) return found;
    return scanSubnets();
  }

  /// Unganisha moja kwa moja kwa IP (njia mbadala ikiwa broadcast imezuiwa).
  static Future<PairResult> pairWithIp(String ip, String otp, String myName,
      {int? reversePort, String? reverseToken}) async {
    await HotspotService.bindWifi();
    return pair(FoundDevice(tr('Kifaa'), ip, kHttpPort), otp, myName,
        reversePort: reversePort, reverseToken: reverseToken);
  }

  /// Tuma faili moja (iliyosimbwa) kwa mpokeaji. [relName] linaweza kuwa "folda/a.txt".
  /// [fileId] ni ile ile kila mara unapojaribu tena faili hili, ili liendelee palipoishia.
  /// [resumable] = mpokeaji anaelewa xfer2 (kuendelea + SHA-256).
  /// Inarudisha null ikifanikiwa, au msimbo wa kosa.
  static Future<String?> uploadFile(SendSession s, File file, String relName,
      void Function(int sent) onProgress,
      {required String fileId,
      required int size,
      bool resumable = true,
      bool Function()? aborted,
      void Function(int offset)? onStart,
      void Function(HttpClient)? onClient}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    onClient?.call(client);
    void checkAbort() {
      if (aborted?.call() ?? false) throw const HttpException('aborted');
    }

    try {
      if (!file.existsSync() || await file.length() != size) return 'file_changed';
      var offset = 0;
      if (resumable) {
        final ask = await client.getUrl(_uri(s, '/offset', {'fid': fileId}));
        ask.headers.set('x-token', s.token);
        final res = await ask.close().timeout(const Duration(minutes: 10));
        final data = jsonDecode(await res.transform(utf8.decoder).join());
        if (res.statusCode != 200 || data is! Map) {
          return data is Map ? (data['error']?.toString() ?? 'rejected') : 'rejected';
        }
        if (data['done'] == true) return null; // tayari lilifika
        offset = data['offset'] is int ? data['offset'] as int : 0;
        if (offset < 0 || offset > size) offset = 0;
      }
      onStart?.call(offset);

      // Hash ni ya faili lote, hata sehemu ambayo mpokeaji tayari anayo.
      final hash = RunningHash();
      if (offset > 0) {
        await for (final c in file.openRead(0, offset)) {
          checkAbort();
          hash.add(c);
        }
      }
      var sent = offset;
      Stream<List<int>> plain() async* {
        await for (final chunk in file.openRead(offset, size)) {
          // Usitupe kosa ndani ya mtiririko: maliza tu; ombi litakosa baiti na kufutwa.
          if (aborted?.call() ?? false) return;
          hash.add(chunk);
          sent += chunk.length;
          onProgress(sent);
          yield chunk;
        }
        if (sent != size) throw const FileSystemException('file_changed');
        if (resumable) yield hash.close();
      }

      final att = generateNonce();
      final fileKey = await deriveFileKey(
          s.key, resumable ? '$fileId|$att|$offset' : fileId, relName, size);
      final req = await client.putUrl(_uri(s, '/upload', {
        'name': relName,
        'size': '$size',
        'fid': fileId,
        if (resumable) ...{'v': '2', 'offset': '$offset', 'att': att},
      }));
      // Likisimamishwa, kosa linafika hapa pia: lipokee ili lisibaki bila mshughulikiaji.
      req.done.ignore();
      req.headers.set('x-token', s.token);
      req.headers.contentType = ContentType.binary;
      req.contentLength = encryptedLength(size - offset + (resumable ? 32 : 0));
      await req.addStream(encryptStream(plain(), fileKey));
      if (aborted?.call() ?? false) {
        req.abort();
        return 'connection_failed';
      }
      final res = await req.close().timeout(const Duration(minutes: 10));
      final body = await res.transform(utf8.decoder).join();
      final data = jsonDecode(body);
      if (res.statusCode == 200 && data is Map && data['ok'] == true) return null;
      return data is Map ? (data['error']?.toString() ?? 'rejected') : 'rejected';
    } on TimeoutException {
      return 'timeout';
    } on FileSystemException {
      return 'file_changed';
    } catch (_) {
      return 'connection_failed';
    } finally {
      client.close(force: true);
    }
  }

  /// Mwambie mpokeaji afute sehemu ya faili lililoghairiwa.
  static Future<void> cancelFile(SendSession s, String fileId) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await client.postUrl(_uri(s, '/cancel', {'fid': fileId}));
      req.headers.set('x-token', s.token);
      await (await req.close().timeout(const Duration(seconds: 5))).drain<void>();
    } catch (_) {
    } finally {
      client.close(force: true);
    }
  }

  static Uri _uri(SendSession s, String path, Map<String, String> query) => Uri(
      scheme: 'http',
      host: s.device.address,
      port: s.device.port,
      path: path,
      queryParameters: query);

  static Future<PairResult> pair(FoundDevice d, String otp, String myName,
      {int? reversePort, String? reverseToken}) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5);
    try {
      final helloReq = await client
          .getUrl(Uri(scheme: 'http', host: d.address, port: d.port, path: '/hello'));
      final helloRes = await helloReq.close().timeout(const Duration(seconds: 5));
      final helloBody = await helloRes.transform(utf8.decoder).join();
      final hello = jsonDecode(helloBody);
      if (helloRes.statusCode != 200 || hello is! Map || hello['nonce'] == null) {
        return PairResult.failure(
            hello is Map ? (hello['error']?.toString() ?? 'bad_response') : 'bad_response');
      }
      final nonce = hello['nonce'].toString();
      final pubR = hello['pub']?.toString();
      if (pubR == null || pubR.isEmpty) return PairResult.failure('bad_response');
      final deviceName = hello['name']?.toString() ?? d.name;
      final eph = await newEphemeral();
      final pubS = eph.pubB64;
      final caps = localCaps?.encode();

      final req = await client
          .postUrl(Uri(scheme: 'http', host: d.address, port: d.port, path: '/pair'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'nonce': nonce,
        'pub': pubS,
        'proof': computeProof(otp, 'pair|$nonce|$pubR|$pubS'),
        'name': myName,
        if (caps != null) ...{
          'caps': caps,
          'capsProof': capabilitiesProof(otp, 's', nonce, caps),
        },
        if (reversePort != null && reverseToken != null) ...{
          'reversePort': reversePort,
          'reverseToken': reverseToken,
        },
      }));
      final res = await req.close().timeout(const Duration(seconds: 5));
      final body = await res.transform(utf8.decoder).join();
      final data = jsonDecode(body);
      if (res.statusCode == 200 && data is Map && data['ok'] == true) {
        // Thibitisha kuwa mpokeaji pia anajua OTP (uthibitisho wa pande zote mbili).
        final expected = computeProof(otp, 'resp|$nonce|$pubR|$pubS');
        if (!constantTimeEquals(expected, data['proof']?.toString() ?? '')) {
          return PairResult.failure('server_auth_failed');
        }
        final key = await deriveSessionKey(eph, base64Url.decode(pubR), utf8.encode(nonce),
            'penguin-session-v1|$pubR|$pubS');
        Capabilities? peerCaps;
        final theirs = data['caps']?.toString();
        if (theirs != null) {
          if (!constantTimeEquals(capabilitiesProof(otp, 'r', nonce, theirs),
              data['capsProof']?.toString() ?? '')) {
            return PairResult.failure('server_auth_failed');
          }
          peerCaps = Capabilities.decode(theirs);
        }
        return PairResult.success(FoundDevice(deviceName, d.address, d.port),
            data['token'].toString(), deviceName, key, peerCaps);
      }
      return PairResult.failure(data is Map ? (data['error']?.toString() ?? 'rejected') : 'rejected');
    } on TimeoutException {
      return PairResult.failure('timeout');
    } catch (_) {
      return PairResult.failure('connection_failed');
    } finally {
      client.close(force: true);
    }
  }
}

String errorText(String? code) {
  switch (code) {
    case 'no_network':
      return tr('Kifaa hiki hakijaunganishwa kwenye Wi-Fi wala hotspot. Washa Wi-Fi na uunganishe kwenye hotspot ya kifaa cha POKEA, kisha jaribu tena.');
    case 'no_device':
      return tr('Hakuna kifaa cha PENGUIN kilichopatikana. Hakikisha vifaa vyote viko kwenye Wi-Fi/hotspot moja na upande wa POKEA umefunguliwa.');
    case 'wrong_otp':
      return tr('OTP si sahihi. Jaribu tena.');
    case 'too_many_attempts':
      return tr('Majaribio mengi. Upande wa POKEA umetengeneza OTP mpya.');
    case 'otp_expired':
      return tr('OTP imeisha muda. Tumia OTP mpya.');
    case 'busy':
      return tr('Kifaa hicho tayari kimeunganishwa au kina shughuli.');
    case 'server_auth_failed':
      return tr('Kifaa kilichojibu hakikuthibitishwa. Usiendelee; angalia OTP na mtandao.');
    case 'bad_response':
      return tr('Jibu lisilotarajiwa kutoka kwa kifaa. Hakikisha ni PENGUIN ya toleo moja.');
    case 'unauthorized':
      return tr('Kikao hakijakubaliwa. Unganisha tena kwa OTP.');
    case 'checksum':
      return tr('Faili limeharibika njiani (SHA-256 haifanani). Jaribu tena.');
    case 'file_changed':
      return tr('Faili limebadilika au limefutwa. Lichague tena.');
    case 'size_mismatch':
    case 'write_failed':
      return tr('Mpokeaji ameshindwa kuhifadhi faili.');
    case 'join_failed':
      return tr('Imeshindwa kujiunganisha kwenye hotspot ya POKEA. Hakikisha kifaa cha POKEA kimefunguliwa, kiko karibu, na OTP ni sahihi. Ukiona kisanduku cha kuruhusu muunganisho, bonyeza Connect.');
    case 'wifi_off':
      return tr('Wi-Fi imezimwa na haikuweza kuwashwa. Washa Wi-Fi (au zima Airplane mode) kisha jaribu tena.');
    case 'no_wifi':
      return tr('Kifaa hiki hakina kadi ya Wi-Fi.');
    case 'location_off':
      return tr('Location (GPS) imezimwa. Washa Location kisha jaribu tena.');
    case 'permission':
      return tr('Ruhusa ya Location / Nearby devices inahitajika. Ruhusu kwenye settings za app kisha jaribu tena.');
    case 'unsupported':
      return tr('Kifaa hiki (Android ya zamani) hakiwezi kujiunganisha chenyewe. Unganisha Wi-Fi kwa mkono kwenye hotspot ya POKEA, kisha andika OTP.');
    case 'no_host':
      return tr('Vifaa hivi viwili haviwezi kuwasha hotspot vyenyewe (Android 8/9 au kompyuta ya zamani). Njia rahisi: washa hotspot ya simu (Settings > Hotspot), unganisha kifaa kingine kwenye hotspot hiyo, kisha bonyeza UNGANISHA tena. PENGUIN itaviona yenyewe.');
    case 'timeout':
      return tr('Muda umeisha. Jaribu tena.');
    case 'connection_failed':
      return tr('Imeshindwa kuunganika. Angalia mtandao au firewall ya kompyuta.');
    default:
      return tr('Hitilafu: {0}', [code ?? tr('haijulikani')]);
  }
}

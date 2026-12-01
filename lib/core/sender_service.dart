import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'protocol.dart';
import 'models.dart';

export 'models.dart';

class PairResult {
  PairResult.success(this.device, this.token, this.peerName)
      : ok = true,
        error = null;
  PairResult.failure(this.error)
      : ok = false,
        device = null,
        token = null,
        peerName = null;

  final bool ok;
  final String? error;
  final FoundDevice? device;
  final String? token;
  final String? peerName;
}

/// Upande wa TUMA: unatafuta vifaa vya PENGUIN kwa UDP broadcast
/// kisha unajithibitisha kwa OTP.
class SenderService {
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
                FoundDevice(m['name']?.toString() ?? 'Kifaa', d.address.address, port);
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

  /// Tafuta vifaa, kisha jaribu kila kimoja kwa OTP hadi kimoja ikubali.
  static Future<PairResult> discoverAndPair(String otp, String myName,
      {int? reversePort, String? reverseToken}) async {
    final devices = await discover();
    if (devices.isEmpty) return PairResult.failure('no_device');
    PairResult last = PairResult.failure('no_device');
    for (final d in devices) {
      final r = await pair(d, otp, myName,
          reversePort: reversePort, reverseToken: reverseToken);
      if (r.ok) return r;
      last = r;
    }
    return last;
  }

  /// Unganisha moja kwa moja kwa IP (njia mbadala ikiwa broadcast imezuiwa).
  static Future<PairResult> pairWithIp(String ip, String otp, String myName,
      {int? reversePort, String? reverseToken}) {
    return pair(FoundDevice('Kifaa', ip, kHttpPort), otp, myName,
        reversePort: reversePort, reverseToken: reverseToken);
  }

  /// Tuma faili moja kwa mpokeaji. Inarudisha null ikifanikiwa, au msimbo wa kosa.
  static Future<String?> uploadFile(
      SendSession s, File file, String name, void Function(int sent) onProgress) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final size = await file.length();
      final req = await client.putUrl(Uri(
        scheme: 'http',
        host: s.device.address,
        port: s.device.port,
        path: '/upload',
        queryParameters: {'name': name, 'size': '$size'},
      ));
      req.headers.set('x-token', s.token);
      req.headers.contentType = ContentType.binary;
      req.contentLength = size;
      var sent = 0;
      await req.addStream(file.openRead().map((chunk) {
        sent += chunk.length;
        onProgress(sent);
        return chunk;
      }));
      final res = await req.close().timeout(const Duration(minutes: 2));
      final body = await res.transform(utf8.decoder).join();
      final data = jsonDecode(body);
      if (res.statusCode == 200 && data is Map && data['ok'] == true) return null;
      return data is Map ? (data['error']?.toString() ?? 'rejected') : 'rejected';
    } on TimeoutException {
      return 'timeout';
    } catch (_) {
      return 'connection_failed';
    } finally {
      client.close(force: true);
    }
  }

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
      final deviceName = hello['name']?.toString() ?? d.name;

      final req = await client
          .postUrl(Uri(scheme: 'http', host: d.address, port: d.port, path: '/pair'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'nonce': nonce,
        'proof': computeProof(otp, nonce),
        'name': myName,
        if (reversePort != null && reverseToken != null) ...{
          'reversePort': reversePort,
          'reverseToken': reverseToken,
        },
      }));
      final res = await req.close().timeout(const Duration(seconds: 5));
      final body = await res.transform(utf8.decoder).join();
      final data = jsonDecode(body);
      if (res.statusCode == 200 && data is Map && data['ok'] == true) {
        return PairResult.success(
            FoundDevice(deviceName, d.address, d.port), data['token'].toString(), deviceName);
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
    case 'no_device':
      return 'Hakuna kifaa cha PENGUIN kilichopatikana. Hakikisha vifaa vyote viko kwenye Wi-Fi/hotspot moja na upande wa POKEA umefunguliwa.';
    case 'wrong_otp':
      return 'OTP si sahihi. Jaribu tena.';
    case 'too_many_attempts':
      return 'Majaribio mengi. Upande wa POKEA umetengeneza OTP mpya.';
    case 'otp_expired':
      return 'OTP imeisha muda. Tumia OTP mpya.';
    case 'busy':
      return 'Kifaa hicho tayari kimeunganishwa au kina shughuli.';
    case 'unauthorized':
      return 'Kikao hakijakubaliwa. Unganisha tena kwa OTP.';
    case 'size_mismatch':
    case 'write_failed':
      return 'Mpokeaji ameshindwa kuhifadhi faili.';
    case 'timeout':
      return 'Muda umeisha. Jaribu tena.';
    case 'connection_failed':
      return 'Imeshindwa kuunganika. Angalia mtandao au firewall ya kompyuta.';
    default:
      return 'Hitilafu: ${code ?? 'haijulikani'}';
  }
}

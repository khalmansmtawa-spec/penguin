import 'dart:convert';
import 'dart:io';

import 'models.dart';
import 'protocol.dart';

/// Ishara za kulinda muunganisho: GET /ping na GET /bye.
/// Zinathibitishwa kwa HMAC ya ufunguo wa kikao; token haitumwi.
Future<bool> sendSignal(SendSession s, String path,
    {Duration timeout = const Duration(seconds: 4)}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final nonce = generateNonce();
    final secret = base64Encode(s.key);
    final req = await client.getUrl(Uri(
        scheme: 'http', host: s.device.address, port: s.device.port, path: '/$path'));
    req.headers.set('x-nonce', nonce);
    req.headers.set('x-proof', computeProof(secret, '$path|$nonce'));
    final res = await req.close().timeout(timeout);
    final data = jsonDecode(await res.transform(utf8.decoder).join().timeout(timeout));
    return res.statusCode == 200 &&
        data is Map &&
        constantTimeEquals(
            computeProof(secret, 'ok|$path|$nonce'), data['proof']?.toString() ?? '');
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}

/// Upande wa seva. Inarudisha true kama ombi ni ishara halali.
/// [seen] inazuia ombi lile lile kurudiwa (replay).
Future<bool> acceptSignal(HttpRequest req, List<int>? key, Set<String> seen) async {
  final path = req.uri.path.substring(1);
  final nonce = req.headers.value('x-nonce') ?? '';
  final proof = req.headers.value('x-proof') ?? '';
  final secret = key == null ? null : base64Encode(key);
  final ok = secret != null &&
      nonce.isNotEmpty &&
      !seen.contains(nonce) &&
      constantTimeEquals(computeProof(secret, '$path|$nonce'), proof);
  req.response.statusCode = ok ? 200 : 401;
  req.response.headers.contentType = ContentType.json;
  if (ok) {
    if (seen.length >= 500) seen.remove(seen.first);
    seen.add(nonce);
    req.response.write(jsonEncode({'ok': true, 'proof': computeProof(secret, 'ok|$path|$nonce')}));
  } else {
    req.response.write(jsonEncode({'ok': false}));
  }
  await req.response.close();
  return ok;
}

/// Baada ya mtandao kubadilika, tafuta mwenzako kwenye anwani mpya.
Future<SendSession?> findPeer(SendSession s) async {
  SendSession at(String ip) =>
      SendSession(FoundDevice(s.device.name, ip, s.device.port), s.token, s.myName, s.key);
  if (await sendSignal(s, 'ping')) return s;
  final mine = await listLanIps();
  final prefixes = <String>{};
  for (final ip in mine) {
    final p = ip.split('.');
    if (p.length == 4) prefixes.add('${p[0]}.${p[1]}.${p[2]}');
  }
  for (final ip in <String>{kOtpHotspotIp, for (final p in prefixes) '$p.1'}) {
    final c = at(ip);
    if (await sendSignal(c, 'ping', timeout: const Duration(seconds: 1))) return c;
  }
  for (final prefix in prefixes) {
    for (var start = 1; start < 255; start += 64) {
      final batch = <SendSession>[
        for (var i = start; i < start + 64 && i < 255; i++)
          if (!mine.contains('$prefix.$i')) at('$prefix.$i'),
      ];
      final res = await Future.wait(batch.map((c) async =>
          await sendSignal(c, 'ping', timeout: const Duration(seconds: 1)) ? c : null));
      for (final c in res) {
        if (c != null) return c;
      }
    }
  }
  return null;
}

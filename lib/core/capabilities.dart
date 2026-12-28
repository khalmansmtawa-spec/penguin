import 'dart:convert';

import 'protocol.dart';

/// Uwezo wa kifaa. Vifaa viwili vinabadilishana hii wakati wa kuunganishwa (ndani ya
/// /pair, ikiwa imethibitishwa kwa OTP), kisha kila upande unaonyesha vitendo vinavyowezekana tu.
/// Dart safi (bila Flutter) ili ijaribiwe kirahisi.
class Capabilities {
  const Capabilities({
    required this.platform,
    this.sdk = 0,
    this.send = true,
    this.receive = true,
    this.folders = false,
    this.contacts = false,
    this.protocols = const <String>['http'],
  });

  /// 'android' au 'windows'.
  final String platform;

  /// Toleo la API la Android (Windows: 0).
  final int sdk;
  final bool send;
  final bool receive;

  /// Anaweza KUCHAGUA na kutuma folda nzima.
  final bool folders;

  /// Kuhamisha contacts (itawashwa kwenye hatua ya Contacts).
  final bool contacts;
  final List<String> protocols;

  Capabilities copyWith({bool? send, bool? receive}) => Capabilities(
        platform: platform,
        sdk: sdk,
        send: send ?? this.send,
        receive: receive ?? this.receive,
        folders: folders,
        contacts: contacts,
        protocols: protocols,
      );

  String encode() => jsonEncode(<String, Object>{
        'v': 1,
        'platform': platform,
        'sdk': sdk,
        'send': send,
        'receive': receive,
        'folders': folders,
        'contacts': contacts,
        'proto': protocols,
      });

  /// Inarudisha null kama maandishi si sahihi.
  static Capabilities? decode(String? text) {
    if (text == null || text.length > 1024) return null;
    try {
      final m = jsonDecode(text);
      if (m is! Map) return null;
      final sdk = m['sdk'];
      final proto = m['proto'];
      return Capabilities(
        platform: m['platform']?.toString() ?? '',
        sdk: sdk is int ? sdk : 0,
        send: m['send'] == true,
        receive: m['receive'] == true,
        folders: m['folders'] == true,
        contacts: m['contacts'] == true,
        protocols: proto is List ? proto.map((e) => e.toString()).toList() : const <String>[],
      );
    } catch (_) {
      return null;
    }
  }

  /// Jina la mfumo kwa mtumiaji, mf. "Android 6.0" au "Windows".
  String get osLabel {
    if (platform == 'windows') return 'Windows';
    if (platform != 'android') return platform;
    const names = <int, String>{
      21: '5.0', 22: '5.1', 23: '6.0', 24: '7.0', 25: '7.1', 26: '8.0', 27: '8.1',
      28: '9', 29: '10', 30: '11', 31: '12', 32: '12L', 33: '13', 34: '14', 35: '15', 36: '16',
    };
    final n = names[sdk];
    return n == null ? 'Android' : 'Android $n';
  }
}

/// Uthibitisho wa uwezo: unazuia mtu kwenye mtandao kuubadilisha.
/// [side] ni 's' (TUMA) au 'r' (POKEA) ili ujumbe wa upande mmoja usirudishwe kama wa mwingine.
String capabilitiesProof(String otp, String side, String nonce, String encoded) =>
    computeProof(otp, 'caps-$side|$nonce|$encoded');

/// Vitendo vinavyowezekana kati ya vifaa hivi viwili.
/// [peer] null = mwenzako ana toleo la zamani lisilotuma uwezo wake.
/// [hasRoute] = tuna anwani na token ya kumtumia mwenzako.
bool canSendTo(Capabilities mine, Capabilities? peer, {required bool hasRoute}) =>
    hasRoute && mine.send && (peer?.receive ?? true);

bool canReceiveFrom(Capabilities mine, Capabilities? peer) =>
    mine.receive && (peer?.send ?? true);

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Port ya HTTP ambayo mpokeaji anasikiliza.
const int kHttpPort = 48750;

/// Port ya UDP inayotumika kutafuta vifaa kwenye mtandao wa ndani.
const int kDiscoveryPort = 48751;

const String kDiscoveryQuery = 'PENGUIN_DISCOVER_V1';
const String kAppId = 'penguin';

/// OTP inaisha baada ya muda huu.
const Duration kOtpLifetime = Duration(minutes: 2);

/// Majaribio mabaya yanayoruhusiwa kabla OTP kufutwa na kutengenezwa mpya.
const int kMaxFailedAttempts = 5;

String generateOtp() {
  final r = Random.secure();
  return List.generate(6, (_) => r.nextInt(10)).join();
}

String generateNonce() {
  final r = Random.secure();
  return base64UrlEncode(List<int>.generate(16, (_) => r.nextInt(256)));
}

/// Uthibitisho: HMAC-SHA256 ya nonce ikitumia OTP kama ufunguo.
/// OTP yenyewe haitumwi kwenye mtandao.
String computeProof(String otp, String nonce) {
  final h = Hmac(sha256, utf8.encode(otp));
  return h.convert(utf8.encode(nonce)).toString();
}

bool constantTimeEquals(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

/// "123456" -> "123 456"
String formatOtp(String otp) =>
    otp.length == 6 ? '${otp.substring(0, 3)} ${otp.substring(3)}' : otp;

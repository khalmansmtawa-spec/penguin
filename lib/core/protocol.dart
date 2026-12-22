import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Port ya HTTP ambayo mpokeaji anasikiliza.
const int kHttpPort = 48750;

/// Port ya UDP inayotumika kutafuta vifaa kwenye mtandao wa ndani.
const int kDiscoveryPort = 48751;

const String kDiscoveryQuery = 'PENGUIN_DISCOVER_V1';
const String kAppId = 'penguin';

/// Jina la Wi-Fi ya OTP. Lazima lianze na "DIRECT-xy" (sharti la Wi-Fi Direct ya Android).
const String kOtpWifiSsid = 'DIRECT-PG-PENGUIN';

/// IP ya kifaa kinachowasha hotspot ya Wi-Fi Direct (Android huipa 192.168.49.1 kila mara).
const String kOtpHotspotIp = '192.168.49.1';

/// OTP inaisha baada ya muda huu.
const Duration kOtpLifetime = Duration(minutes: 5);

/// Majaribio mabaya yanayoruhusiwa kabla OTP kufutwa na kutengenezwa mpya.
const int kMaxFailedAttempts = 5;

/// Jina la Wi-Fi ya hotspot ya kawaida (Android 5-7). Halianzi na "DIRECT-" kwa makusudi.
const String kLegacyWifiSsid = 'PENGUIN-LINK';

/// Tarakimu ya kwanza ya OTP inaeleza nani anawasha hotspot. Pande zote mbili zinaisoma,
/// kwa hiyo hakuna kubahatisha wala kugongana: hakuna haja ya njia nyingine ya mawasiliano.
/// '1' = POKEA inawasha Wi-Fi Direct (Android 10+), TUMA inajiunga.
/// '2' = POKEA inawasha hotspot ya kawaida (Android 5-7), TUMA inajiunga.
/// '3' = POKEA haiwezi kuwasha hotspot, TUMA inawasha na POKEA inajiunga.
const String kHintReceiverP2p = '1';
const String kHintReceiverLegacy = '2';
const String kHintSenderHosts = '3';

String generateOtp([String hint = kHintSenderHosts]) {
  final r = Random.secure();
  return hint + List.generate(5, (_) => r.nextInt(10)).join();
}

/// Tarakimu ya kwanza ya OTP (mwongozo wa nani anawasha hotspot).
String otpHint(String otp) => otp.isEmpty ? '' : otp[0];

/// Jina la hotspot ambayo POKEA inawasha kulingana na mwongozo ('1' au '2').
String ssidForHint(String hint) =>
    hint == kHintReceiverLegacy ? kLegacyWifiSsid : kOtpWifiSsid;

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

/// Password ya hotspot inayotokana na OTP tu. Pande zote mbili (POKEA na TUMA)
/// zinaihesabu kwa njia ile ile, kwa hiyo hakuna QR wala kuandika password.
/// WPA2 inahitaji herufi 8 hadi 63; hapa ni herufi 16.
String otpWifiPassphrase(String otp) {
  final h = Hmac(sha256, utf8.encode('penguin-wifi-v1'));
  return h.convert(utf8.encode(otp)).toString().substring(0, 16);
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

/// Safisha jina la faili linalotoka kwa kifaa kingine (usalama wa path).
String sanitizeFileName(String name) {
  var n = name.split('/').last.split('\\').last;
  n = n.replaceAll(RegExp(r'[<>:"|?*\x00-\x1f]'), '_').trim();
  n = n.replaceAll(RegExp(r'^\.+'), '').replaceAll(RegExp(r'[. ]+$'), '');
  if (n.isEmpty) n = 'file';
  if (RegExp(r'^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\..*)?$', caseSensitive: false)
      .hasMatch(n)) {
    n = '_$n';
  }
  if (n.length > 200) n = n.substring(0, 200);
  return n;
}

/// "foto.jpg" -> "foto (1).jpg" kama jina limeshatumika.
String numberedName(String name, int n) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return '$name ($n)';
  return '${name.substring(0, dot)} ($n)${name.substring(dot)}';
}

String formatBytes(int b) {
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
  if (b < 1024 * 1024 * 1024) return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
  return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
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

/// Windows: kataa adapta za kubuni (VirtualBox, VMware, Hyper-V...) na anwani za 169.254.x.x
/// (kadi isiyo na mtandao). Hizi zilikuwa zinafanya PENGUIN ione "mtandao upo" wakati
/// Wi-Fi haijaunganishwa kabisa, na kwa hiyo isijaribu kujiunganisha kwenye hotspot.
bool _isRealWindowsIface(String name, String ip) {
  if (ip.startsWith('169.254.')) return false;
  final l = name.toLowerCase();
  const bad = [
    'virtual', 'vmware', 'vethernet', 'vbox', 'hyper-v', 'bluetooth', 'loopback',
    'docker', 'wsl', 'tailscale', 'zerotier', 'vpn', 'npcap', 'pseudo'
  ];
  for (final b in bad) {
    if (l.contains(b)) return false;
  }
  return true;
}

/// IP za kifaa hiki kwenye mitandao ya Wi-Fi/hotspot/LAN tu (bila data ya simu).
Future<List<String>> listLanIps() async {
  final result = <String>[];
  try {
    final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4, includeLoopback: false);
    final lanName = RegExp(r'^(wlan|swlan|ap|softap|eth|p2p|wifi)', caseSensitive: false);
    for (final i in ifaces) {
      if (Platform.isAndroid && !lanName.hasMatch(i.name)) continue;
      for (final a in i.addresses) {
        if (a.isLoopback) continue;
        if (Platform.isWindows && !_isRealWindowsIface(i.name, a.address)) continue;
        result.add(a.address);
      }
    }
  } catch (_) {}
  return result;
}

/// Je, kifaa kina mtandao wa ndani (Wi-Fi / hotspot / LAN)?
/// Kwenye Android, data ya simu (rmnet) haihesabiwi kwa sababu haiunganishi vifaa viwili.
Future<bool> hasLanNetwork() async {
  try {
    final ifaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4, includeLoopback: false);
    final lanName = RegExp(r'^(wlan|swlan|ap|softap|eth|p2p|wifi)', caseSensitive: false);
    for (final i in ifaces) {
      if (i.addresses.isEmpty) continue;
      if (Platform.isWindows) {
        if (i.addresses.any((a) => !a.isLoopback && _isRealWindowsIface(i.name, a.address))) {
          return true;
        }
        continue;
      }
      if (!Platform.isAndroid) return true;
      if (lanName.hasMatch(i.name)) return true;
    }
  } catch (_) {}
  return false;
}

/// Njia ya faili (mf. "folda/ndogo/a.txt") -> vipande salama. Kinazuia ".." na majina hatari.
List<String> sanitizeRelativePath(String path) {
  final segs = path
      .split(RegExp(r'[\\/]'))
      .where((s) => s.isNotEmpty && s != '.' && s != '..')
      .map(sanitizeFileName)
      .toList();
  if (segs.isEmpty) return <String>['file'];
  if (segs.length > 12) return segs.sublist(segs.length - 12);
  return segs;
}

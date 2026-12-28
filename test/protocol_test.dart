import 'package:flutter_test/flutter_test.dart';
import 'dart:typed_data';

import 'package:transfer/core/crypto_session.dart';
import 'package:transfer/core/protocol.dart';
import 'package:transfer/core/updater.dart';

void main() {
  test('otp ni tarakimu 6', () {
    for (var i = 0; i < 50; i++) {
      expect(RegExp(r'^\d{6}$').hasMatch(generateOtp()), isTrue);
    }
  });

  test('OTP inabeba mwongozo wa nani anawasha hotspot', () {
    for (final h in [kHintReceiverP2p, kHintReceiverLegacy, kHintSenderHosts]) {
      final o = generateOtp(h);
      expect(o.length, 6);
      expect(otpHint(o), h);
    }
    expect(ssidForHint(kHintReceiverLegacy), kLegacyWifiSsid);
    expect(ssidForHint(kHintReceiverP2p), kOtpWifiSsid);
    expect(kLegacyWifiSsid.startsWith('DIRECT-'), isFalse);
  });

  test('proof inategemea otp na nonce', () {
    final a = computeProof('123456', 'abc');
    expect(a, computeProof('123456', 'abc'));
    expect(a == computeProof('123457', 'abc'), isFalse);
    expect(a == computeProof('123456', 'abd'), isFalse);
  });

  test('constantTimeEquals', () {
    expect(constantTimeEquals('x', 'x'), isTrue);
    expect(constantTimeEquals('x', 'y'), isFalse);
    expect(constantTimeEquals('x', 'xx'), isFalse);
  });

  test('password ya hotspot inatokana na OTP tu', () {
    final a = otpWifiPassphrase('123456');
    expect(a, otpWifiPassphrase('123456'));
    expect(a == otpWifiPassphrase('123457'), isFalse);
    expect(a.length, 16); // WPA2: herufi 8 hadi 63
    expect(kOtpWifiSsid.startsWith('DIRECT-'), isTrue);
  });

  test('formatOtp', () => expect(formatOtp('123456'), '123 456'));

  test('sanitizeFileName inazuia path hatari', () {
    expect(sanitizeFileName('../../etc/passwd'), 'passwd');
    expect(sanitizeFileName(r'C:\\Windows\\evil.exe'), 'evil.exe');
    expect(sanitizeFileName('a<b>.txt'), 'a_b_.txt');
    expect(sanitizeFileName('...'), 'file');
    expect(sanitizeFileName('con.txt'), '_con.txt');
  });

  test('numberedName', () {
    expect(numberedName('foto.jpg', 1), 'foto (1).jpg');
    expect(numberedName('README', 2), 'README (2)');
  });

  test('formatBytes', () {
    expect(formatBytes(500), '500 B');
    expect(formatBytes(2048), '2.0 KB');
  });

  test('sanitizeRelativePath', () {
    expect(sanitizeRelativePath('a/b/c.txt'), ['a', 'b', 'c.txt']);
    expect(sanitizeRelativePath('../../x/../y.txt'), ['x', 'y.txt']);
    expect(sanitizeRelativePath(''), ['file']);
  });

  test('makubaliano ya ufunguo + usimbaji wa faili unafanya kazi', () async {
    final a = await newEphemeral();
    final b = await newEphemeral();
    final ka = await deriveSessionKey(a, b.publicBytes, [1, 2, 3], 'ctx');
    final kb = await deriveSessionKey(b, a.publicBytes, [1, 2, 3], 'ctx');
    expect(ka, kb);

    final fk = await deriveFileKey(ka, 'fid', 'a.txt', 200000);
    final data = Uint8List.fromList(List<int>.generate(200000, (i) => i % 251));
    final enc = await encryptStream(Stream.value(data), fk).expand((e) => e).toList();
    expect(enc.length, encryptedLength(200000));
    final dec = await decryptStream(Stream.value(Uint8List.fromList(enc)), fk)
        .expand((e) => e)
        .toList();
    expect(dec, data);
  });

  test('data iliyoharibiwa inakataliwa', () async {
    final fk = Uint8List(32);
    final data = Uint8List.fromList(List<int>.filled(1000, 7));
    final enc = await encryptStream(Stream.value(data), fk).expand((e) => e).toList();
    enc[100] ^= 0xff;
    expect(
      () => decryptStream(Stream.value(Uint8List.fromList(enc)), fk).toList(),
      throwsA(anything),
    );
  });

  test('compareVersions', () {
    expect(compareVersions('1.2.0', '1.1.0') > 0, isTrue);
    expect(compareVersions('v1.10.0', '1.9.9') > 0, isTrue);
    expect(compareVersions('1.2', '1.2.0'), 0);
    expect(compareVersions('1.2.0+8', '1.2.0'), 0);
    expect(compareVersions('1.0.0', '1.0.1') < 0, isTrue);
  });
}

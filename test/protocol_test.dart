import 'package:flutter_test/flutter_test.dart';
import 'package:transfer/core/protocol.dart';

void main() {
  test('otp ni tarakimu 6', () {
    for (var i = 0; i < 50; i++) {
      expect(RegExp(r'^\d{6}$').hasMatch(generateOtp()), isTrue);
    }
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
}

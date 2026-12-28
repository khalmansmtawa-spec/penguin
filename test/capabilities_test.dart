import 'package:flutter_test/flutter_test.dart';

import 'package:transfer/core/capabilities.dart';

void main() {
  const phone = Capabilities(platform: 'android', sdk: 23);
  const pc = Capabilities(platform: 'windows', folders: true);

  test('uwezo unasafirishwa bila kupotea', () {
    final c = Capabilities.decode(phone.encode())!;
    expect(c.osLabel, 'Android 6.0');
    expect(c.send && c.receive, isTrue);
    expect(Capabilities.decode('si json'), isNull);
    expect(Capabilities.decode(null), isNull);
  });

  test('simu inayopokea tu: simu POKEA, kompyuta TUMA', () {
    final only = phone.copyWith(send: false);
    expect(canSendTo(only, pc, hasRoute: true), isFalse);
    expect(canReceiveFrom(only, pc), isTrue);
    expect(canSendTo(pc, only, hasRoute: true), isTrue);
    expect(canReceiveFrom(pc, only), isFalse);
  });

  test('kifaa kinachotuma tu', () {
    final only = phone.copyWith(receive: false);
    expect(canSendTo(only, pc, hasRoute: true), isTrue);
    expect(canReceiveFrom(only, pc), isFalse);
    expect(canSendTo(pc, only, hasRoute: true), isFalse);
  });

  test('toleo la zamani na kukosa njia', () {
    expect(canSendTo(phone, null, hasRoute: true), isTrue);
    expect(canSendTo(phone, pc, hasRoute: false), isFalse);
  });

  test('uthibitisho unagundua mabadiliko na kurudishwa', () {
    final e = phone.encode();
    final p = capabilitiesProof('123456', 's', 'n', e);
    expect(p == capabilitiesProof('123456', 'r', 'n', e), isFalse);
    expect(p == capabilitiesProof('123456', 's', 'n', phone.copyWith(send: false).encode()), isFalse);
  });
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' as cg;

/// Ukubwa wa kipande cha data kinachosimbwa kimoja.
const int kChunk = 64 * 1024;

/// Ufunguo wa muda (X25519) kwa ajili ya makubaliano ya ufunguo.
class Ephemeral {
  Ephemeral(this.keyPair, this.publicBytes);
  final cg.SimpleKeyPair keyPair;
  final List<int> publicBytes;
  String get pubB64 => base64UrlEncode(publicBytes);
}

Future<Ephemeral> newEphemeral() async {
  final kp = await cg.X25519().newKeyPair();
  final pub = await kp.extractPublicKey();
  return Ephemeral(kp, pub.bytes);
}

/// Ufunguo wa kikao: Diffie-Hellman (X25519) + HKDF-SHA256.
Future<Uint8List> deriveSessionKey(
    Ephemeral mine, List<int> theirPub, List<int> salt, String context) async {
  final shared = await cg.X25519().sharedSecretKey(
    keyPair: mine.keyPair,
    remotePublicKey: cg.SimplePublicKey(theirPub, type: cg.KeyPairType.x25519),
  );
  final hkdf = cg.Hkdf(hmac: cg.Hmac.sha256(), outputLength: 32);
  final key = await hkdf.deriveKey(
    secretKey: shared,
    nonce: salt,
    info: utf8.encode(context),
  );
  return Uint8List.fromList(await key.extractBytes());
}

/// Ufunguo wa kila faili (unategemea jina, ukubwa na kitambulisho cha faili).
Future<Uint8List> deriveFileKey(
    Uint8List sessionKey, String fileId, String name, int size) async {
  final hkdf = cg.Hkdf(hmac: cg.Hmac.sha256(), outputLength: 32);
  final key = await hkdf.deriveKey(
    secretKey: cg.SecretKey(sessionKey),
    nonce: utf8.encode(fileId),
    info: utf8.encode('penguin-file-v1|$name|$size'),
  );
  return Uint8List.fromList(await key.extractBytes());
}

/// Ukubwa wa data iliyosimbwa: kila kipande kina header ya baiti 4 na tag ya baiti 16.
int encryptedLength(int plain) {
  if (plain <= 0) return 0;
  final chunks = (plain + kChunk - 1) ~/ kChunk;
  return plain + chunks * 20;
}

List<int> _nonce(int counter) {
  final n = Uint8List(12);
  ByteData.sublistView(n).setUint32(8, counter);
  return n;
}

/// Inasimba mtiririko wa data kwa ChaCha20-Poly1305, vipande vya KB 64.
Stream<List<int>> encryptStream(Stream<List<int>> src, Uint8List key) async* {
  final algo = cg.Chacha20.poly1305Aead();
  final sk = cg.SecretKey(key);
  var counter = 0;
  var pending = BytesBuilder(copy: false);

  Future<List<int>> seal(List<int> data) async {
    final box = await algo.encrypt(data, secretKey: sk, nonce: _nonce(counter++));
    final out = BytesBuilder(copy: false);
    final header = Uint8List(4);
    ByteData.sublistView(header).setUint32(0, box.cipherText.length + 16);
    out.add(header);
    out.add(box.cipherText);
    out.add(box.mac.bytes);
    return out.takeBytes();
  }

  await for (final c in src) {
    pending.add(c);
    while (pending.length >= kChunk) {
      final all = pending.takeBytes();
      yield await seal(Uint8List.sublistView(all, 0, kChunk));
      pending = BytesBuilder(copy: false);
      if (all.length > kChunk) pending.add(Uint8List.sublistView(all, kChunk));
    }
  }
  if (pending.length > 0) {
    yield await seal(pending.takeBytes());
  }
}

/// Inafungua data iliyosimbwa. Inatupa kosa data ikiharibiwa, ikibadilishwa au ikikatwa.
Stream<List<int>> decryptStream(Stream<List<int>> src, Uint8List key) async* {
  final algo = cg.Chacha20.poly1305Aead();
  final sk = cg.SecretKey(key);
  var counter = 0;
  var pending = Uint8List(0);

  await for (final c in src) {
    final merged = Uint8List(pending.length + c.length);
    merged.setRange(0, pending.length, pending);
    merged.setRange(pending.length, merged.length, c);
    var off = 0;
    while (merged.length - off >= 4) {
      final len = ByteData.sublistView(merged, off, off + 4).getUint32(0);
      if (len < 16 || len > kChunk + 16) {
        throw const FormatException('bad frame');
      }
      if (merged.length - off - 4 < len) break;
      final start = off + 4;
      final ct = Uint8List.sublistView(merged, start, start + len - 16);
      final mac = Uint8List.sublistView(merged, start + len - 16, start + len);
      final plain = await algo.decrypt(
        cg.SecretBox(ct, nonce: _nonce(counter++), mac: cg.Mac(mac)),
        secretKey: sk,
      );
      yield plain;
      off += 4 + len;
    }
    pending = Uint8List.sublistView(merged, off);
  }
  if (pending.isNotEmpty) throw const FormatException('truncated');
}

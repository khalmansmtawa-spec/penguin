import 'package:crypto/crypto.dart';

/// SHA-256 ya data inayoingia kidogo kidogo (bila kuweka faili lote kwenye RAM).
class RunningHash {
  RunningHash() {
    _in = sha256.startChunkedConversion(_out);
  }

  final _DigestSink _out = _DigestSink();
  late final Sink<List<int>> _in;

  void add(List<int> data) => _in.add(data);

  /// Inaitwa mara moja tu, mwishoni.
  List<int> close() {
    _in.close();
    return _out.value!.bytes;
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest d) => value = d;
  @override
  void close() {}
}

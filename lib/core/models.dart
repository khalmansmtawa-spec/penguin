import 'dart:typed_data';

/// Kifaa kilichopatikana kwenye mtandao.
class FoundDevice {
  FoundDevice(this.name, this.address, this.port);
  final String name;
  final String address;
  final int port;
}

/// Taarifa za kutuma faili kwa kifaa kilichounganishwa.
class SendSession {
  SendSession(this.device, this.token, this.myName, this.key);
  final FoundDevice device;
  final String token;
  final String myName;

  /// Ufunguo wa kikao wa kusimba faili.
  final Uint8List key;
}

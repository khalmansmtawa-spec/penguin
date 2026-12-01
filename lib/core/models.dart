/// Kifaa kilichopatikana kwenye mtandao.
class FoundDevice {
  FoundDevice(this.name, this.address, this.port);
  final String name;
  final String address;
  final int port;
}

/// Taarifa za kutuma faili kwa kifaa kilichounganishwa.
class SendSession {
  SendSession(this.device, this.token, this.myName);
  final FoundDevice device;
  final String token;
  final String myName;
}

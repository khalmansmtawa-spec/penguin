import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'capabilities.dart';
import 'history.dart';
import 'hotspot.dart';
import 'i18n.dart';
import 'incoming.dart';
import 'link_service.dart';
import 'link.dart';
import 'pglog.dart';
import 'protocol.dart';
import 'receiver_service.dart';
import 'sender_service.dart';
import 'transfer_stats.dart';
import 'wifi_windows.dart';

enum LinkState { idle, connected, reconnecting, lost, disconnected }

class OutItem {
  OutItem(this.name, this.path, this.size);

  /// Jina linaloonekana na kutumwa (linaweza kuwa "folda/a.txt").
  final String name;
  final String path;
  final int size;
  /// Inabaki ile ile kwa majaribio yote, ili faili liendelee palipoishia.
  final String fid = generateNonce();
  int sent = 0;
  String state = 'wait'; // wait, run, done, fail, cancel
  String? error;
  String? code;
  int autoRetries = 0;
  int checksumRetries = 0;
}

/// Muunganisho mmoja wa app nzima. Skrini zinaonyesha tu; hazimiliki muunganisho,
/// kwa hiyo kubadili skrini hakuukati. Unaisha kwa [disconnect] au mwenzako akikata.
class ConnectionManager extends ChangeNotifier {
  ConnectionManager._();
  static final ConnectionManager instance = ConnectionManager._();

  static const Duration _giveUpAfter = Duration(minutes: 2);

  LinkState state = LinkState.idle;
  String peerName = '';
  SendSession? session;
  IncomingFiles? incoming;
  final List<OutItem> out = <OutItem>[];
  bool sending = false;

  /// Mtumiaji amebonyeza PAUSE.
  bool paused = false;
  final SpeedMeter speed = SpeedMeter();
  int _moved = 0; // baiti zilizotumwa, kwa ajili ya kasi
  OutItem? _current;

  bool get resumable => peerCaps?.protocols.contains('xfer2') ?? false;

  Capabilities localCaps = const Capabilities(platform: '');
  Capabilities? peerCaps;

  bool get canSend => canSendTo(localCaps, peerCaps, hasRoute: session != null);
  bool get canReceive => canReceiveFrom(localCaps, peerCaps);

  ReceiverService? _receiver;
  ReverseListener? _reverse;
  String? _otp; // upande wa TUMA: kwa ajili ya kujiunga tena na hotspot
  Timer? _timer;
  DateTime _lastSeen = DateTime.now();
  DateTime _downSince = DateTime.now();
  DateTime _lastRecovery = DateTime.now();
  int _fails = 0;
  int _attempts = 0;
  bool _checking = false;
  HttpClient? _upload;
  int _gen = 0;

  bool get active =>
      state == LinkState.connected ||
      state == LinkState.reconnecting ||
      state == LinkState.lost;

  String get stateLabel {
    switch (state) {
      case LinkState.connected:
        return tr('Imeunganishwa: {0}', [peerName]);
      case LinkState.reconnecting:
        return tr('Inaunganisha tena...');
      case LinkState.lost:
        return tr('Muunganisho umepotea');
      case LinkState.disconnected:
      case LinkState.idle:
        return tr('Haijaunganishwa');
    }
  }

  void adoptSender({
    required SendSession newSession,
    required String peer,
    required IncomingFiles files,
    required ReverseListener reverse,
    required String otp,
    required Capabilities local,
    Capabilities? remote,
  }) {
    localCaps = local;
    peerCaps = remote;
    session = newSession;
    incoming = files;
    _reverse = reverse;
    _otp = otp;
    reverse.onPing = _peerPinged;
    reverse.onBye = _peerLeft;
    _start(peer);
  }

  void adoptReceiver(ReceiverService service) {
    _receiver = service;
    session = service.reverseSession;
    localCaps = service.localCaps ?? const Capabilities(platform: '');
    peerCaps = service.peerCaps;
    incoming = service.incoming;
    service.onPing = _peerPinged;
    service.onBye = _peerLeft;
    _start(service.peerName ?? '');
  }

  void _start(String peer) {
    _gen++;
    peerName = peer;
    out.clear();
    sending = false;
    paused = false;
    speed.reset();
    state = LinkState.connected;
    _lastSeen = DateTime.now();
    _fails = 0;
    incoming?.addListener(_onIncoming);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _check());
    unawaited(LinkService.askPermission().then((_) {
      if (active) return LinkService.show(stateLabel);
    }));
    notifyListeners();
  }

  void _onIncoming() {
    // Data inaingia = mwenzako yupo.
    if (incoming?.transfers.any((t) => t.state == TransferState.running) ?? false) {
      _alive();
    }
  }

  void _peerPinged(String address) {
    final s = session;
    if (s != null && address.isNotEmpty && s.device.address != address) {
      session = SendSession(
          FoundDevice(s.device.name, address, s.device.port), s.token, s.myName, s.key);
    }
    _alive();
  }

  void _peerLeft() {
    // Subiri jibu la /bye litumwe kabla ya kufunga seva.
    Future<void>.delayed(const Duration(milliseconds: 300), () {
      if (active) _teardown(LinkState.disconnected);
    });
  }

  void _setState(LinkState s) {
    if (state == s) return;
    state = s;
    PgLog.add('LINK: ${s.name}');
    unawaited(LinkService.show(stateLabel));
    notifyListeners();
  }

  void _alive() {
    if (!active) return;
    _lastSeen = DateTime.now();
    _fails = 0;
    if (state == LinkState.connected) return;
    _setState(LinkState.connected);
    for (final it in out) {
      final dropped = it.code == 'connection_failed' || it.code == 'timeout';
      if (it.state == 'fail' && dropped && it.autoRetries < 3) {
        it.autoRetries++;
        it.state = 'wait';
      }
    }
    unawaited(_pump());
  }

  Future<void> _check() async {
    if (_checking || !active) return;
    _checking = true;
    final gen = _gen;
    try {
      final s = session;
      final ok = s != null && await sendSignal(s, 'ping');
      if (gen != _gen || !active) return;
      if (ok) {
        _alive();
        return;
      }
      _fails++;
      final quiet = DateTime.now().difference(_lastSeen);
      if (quiet < const Duration(seconds: 12) || (s != null && _fails < 3)) return;
      if (state == LinkState.connected) {
        _downSince = DateTime.now();
        _lastRecovery = DateTime.now();
        _attempts = 0;
        _upload?.close(force: true); // usiache faili likikwama
        _setState(LinkState.reconnecting);
      }
      if (state == LinkState.reconnecting &&
          DateTime.now().difference(_downSince) > _giveUpAfter) {
        _setState(LinkState.lost);
      }
      // Vipindi vinaongezeka: 5s, 10s, 15s ... 30s. Ikipotea, kila 30s.
      final wait = state == LinkState.lost ? 30 : (5 * (_attempts + 1)).clamp(5, 30);
      if (DateTime.now().difference(_lastRecovery).inSeconds < wait) return;
      _lastRecovery = DateTime.now();
      _attempts++;
      await _recover(gen);
    } catch (e) {
      PgLog.add('LINK: $e');
    } finally {
      _checking = false;
    }
  }

  Future<void> _recover(int gen) async {
    final receiver = _receiver;
    if (receiver != null) {
      await receiver.recoverNetwork();
    } else {
      await _rejoinAsSender();
    }
    final s = session;
    if (s == null || gen != _gen || !active) return;
    final found = await findPeer(s);
    if (found == null || gen != _gen || !active) return;
    session = found;
    _alive();
  }

  Future<void> _rejoinAsSender() async {
    await HotspotService.bindWifi();
    final otp = _otp;
    if (otp == null) return;
    final hint = otpHint(otp);
    if (hint == kHintSenderHosts) return; // hotspot ni yetu; mwenzako ndiye anajiunga
    // Mpe mfumo nafasi ya kurudi wenyewe kabla ya kujiunga upya.
    if (await hasLanNetwork() && _attempts < 3) return;
    final ssid = ssidForHint(hint);
    final pass = otpWifiPassphrase(otp);
    if (Platform.isAndroid) {
      await HotspotService.joinOtp(ssid, pass);
    } else if (Platform.isWindows) {
      await WifiWindows.connect(ssid, pass, autoReconnect: false);
    }
  }

  /// Kitufe cha "Unganisha tena".
  Future<void> reconnectNow() async {
    if (!active || state == LinkState.connected) return;
    _downSince = DateTime.now();
    _lastRecovery = DateTime.fromMillisecondsSinceEpoch(0);
    _attempts = 2;
    _setState(LinkState.reconnecting);
    await _check();
  }

  /// Mtumiaji amebonyeza DISCONNECT.
  Future<void> disconnect() async {
    if (!active) return;
    final s = session;
    if (s != null) await sendSignal(s, 'bye', timeout: const Duration(seconds: 2));
    _teardown(LinkState.idle);
  }

  void _teardown(LinkState end) {
    _gen++;
    _timer?.cancel();
    _timer = null;
    _upload?.close(force: true);
    _upload = null;
    incoming?.removeListener(_onIncoming);
    final receiver = _receiver;
    if (receiver != null) {
      receiver.dispose(); // inafunga seva, hotspot na incoming
    } else {
      _reverse?.stop();
      incoming?.dispose();
      HotspotService.leaveOtp();
      HotspotService.stopOtp();
    }
    _receiver = null;
    _reverse = null;
    incoming = null;
    session = null;
    peerCaps = null;
    _otp = null;
    out.clear();
    sending = false;
    paused = false;
    _current = null;
    state = end;
    unawaited(LinkService.stop());
    notifyListeners();
  }

  // ---- Foleni ya kutuma (inaendelea hata ukibadili skrini) ----
  void send(List<OutItem> items) {
    if (items.isEmpty || !canSend) return;
    // Usiongeze faili ambalo tayari liko kwenye foleni.
    final queued = <String>{
      for (final e in out)
        if (e.state == 'wait' || e.state == 'run') '${e.path}|${e.name}'
    };
    for (final it in items) {
      if (queued.add('${it.path}|${it.name}')) out.add(it);
    }
    notifyListeners();
    unawaited(_pump());
  }

  void pause() {
    if (paused) return;
    paused = true;
    _upload?.close(force: true);
    notifyListeners();
  }

  void resume() {
    if (!paused) return;
    paused = false;
    speed.reset();
    notifyListeners();
    unawaited(_pump());
  }

  void cancel(OutItem it) {
    if (it.state == 'done' || it.state == 'cancel') return;
    final running = identical(it, _current);
    it.state = 'cancel';
    it.error = null;
    if (running) _upload?.close(force: true);
    final s = session;
    if (s != null && resumable) unawaited(SenderService.cancelFile(s, it.fid));
    notifyListeners();
  }

  void cancelAll() {
    for (final it in out.toList()) {
      cancel(it);
    }
    paused = false;
    notifyListeners();
    unawaited(_pump());
  }

  void retry(OutItem it) {
    it.state = 'wait';
    it.autoRetries = 0;
    it.checksumRetries = 0;
    notifyListeners();
    unawaited(_pump());
  }

  void retryFailed() {
    for (final it in out) {
      if (it.state == 'fail') retry(it);
    }
  }

  void clearFinished() {
    out.removeWhere((e) => e.state == 'done' || e.state == 'cancel');
    notifyListeners();
  }

  /// Muhtasari wa foleni (faili zilizoghairiwa hazihesabiwi).
  int get totalFiles => out.where((e) => e.state != 'cancel').length;
  int get doneFiles => out.where((e) => e.state == 'done').length;
  int get failedFiles => out.where((e) => e.state == 'fail').length;
  int get totalBytes => out.fold(0, (a, e) => e.state == 'cancel' ? a : a + e.size);
  int get sentBytes => out.fold(0, (a, e) => e.state == 'cancel' ? a : a + e.sent);
  int get remainingBytes => out.fold(
      0, (a, e) => e.state == 'wait' || e.state == 'run' ? a + e.size - e.sent : a);

  Future<void> _pump() async {
    if (sending) return;
    final gen = _gen;
    sending = true;
    speed.reset();
    notifyListeners();
    while (gen == _gen && state == LinkState.connected && !paused) {
      final s = session;
      final i = out.indexWhere((e) => e.state == 'wait');
      if (s == null || i < 0) break;
      await _sendOne(s, out[i], gen);
    }
    if (gen != _gen) return;
    sending = false;
    notifyListeners();
  }

  DateTime _lastProgress = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _sendOne(SendSession s, OutItem it, int gen) async {
    it.state = 'run';
    it.error = null;
    it.code = null;
    _current = it;
    notifyListeners();
    // Lengo la jaribio hili likisimamishwa (pause/cancel), matokeo yake yanapuuzwa.
    var stopped = false;
    bool aborted() {
      if (gen != _gen || paused || it.state != 'run') stopped = true;
      return stopped;
    }

    final err = await SenderService.uploadFile(s, File(it.path), it.name, (sent) {
      if (gen != _gen) return;
      final now = DateTime.now();
      if (sent == it.size || now.difference(_lastProgress).inMilliseconds >= 150) {
        _lastProgress = now;
        _moved += sent - it.sent;
        speed.add(_moved);
        it.sent = sent;
        _lastSeen = DateTime.now();
        notifyListeners();
      }
    },
        fileId: it.fid,
        size: it.size,
        resumable: resumable,
        aborted: aborted,
        onStart: (offset) {
          it.sent = offset;
          speed.add(_moved);
          notifyListeners();
        },
        onClient: (c) => _upload = c);
    if (gen != _gen) return;
    _upload = null;
    _current = null;
    if (it.state != 'run') return; // imeghairiwa
    if (err != null && (paused || stopped)) {
      it.state = 'wait';
      if (!resumable) it.sent = 0;
      notifyListeners();
      return;
    }
    it.code = err;
    if (err == null) {
      it.sent = it.size;
      it.state = 'done';
    } else if (err == 'checksum' && it.checksumRetries < 1) {
      it.checksumRetries++;
      it.sent = 0;
      it.state = 'wait';
      notifyListeners();
      return;
    } else {
      it.state = 'fail';
      it.error = errorText(err);
    }
    notifyListeners();
    // Likikatika na mtandao, litaendelea: usiliandike kwenye historia kama limeshindwa.
    if (err != null && state != LinkState.connected) return;
    await History.add(HistoryEntry(
      name: it.name,
      size: it.size,
      outgoing: true,
      peer: peerName,
      ok: err == null,
      time: DateTime.now().millisecondsSinceEpoch,
    ));
  }
}

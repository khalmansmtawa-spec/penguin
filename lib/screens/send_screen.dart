import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/connection_manager.dart';
import '../core/device_info.dart';
import '../core/hotspot.dart';
import '../core/incoming.dart';
import '../core/pglog.dart';
import '../core/protocol.dart';
import 'qr_scan_screen.dart';
import '../core/sender_service.dart';
import 'connection_screen.dart';
import 'receive_screen.dart' show deviceDisplayName;
import '../core/i18n.dart';

class SendScreen extends StatefulWidget {
  const SendScreen({super.key});

  @override
  State<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends State<SendScreen> {
  final _otp = TextEditingController();
  final _ip = TextEditingController();
  final IncomingFiles _incoming = IncomingFiles();
  ReverseListener? _reverse;
  bool _busy = false;
  bool _showIp = false;
  String? _error;
  String? _status;
  bool _adopted = false;

  @override
  void dispose() {
    _otp.dispose();
    _ip.dispose();
    // Kama tumeunganishwa, ConnectionManager ndiye mmiliki: usikate.
    if (!_adopted) {
      _reverse?.stop();
      _incoming.dispose();
      HotspotService.leaveOtp();
      HotspotService.stopOtp(); // zima hotspot tuliyowasha kama POKEA ni kompyuta
    }
    super.dispose();
  }

  Future<void> _connect() async {
    final otp = _otp.text.trim();
    if (otp.length != 6) {
      setState(() => _error = tr('Andika OTP ya tarakimu 6.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _status = tr('Inatafuta kifaa cha POKEA...');
    });
    final name = deviceDisplayName();
    final ip = _ip.text.trim();

    // Seva ndogo ili mpokeaji naye aweze kutuma faili kurudi kwetu.
    await _reverse?.stop();
    final reverse = ReverseListener(_incoming);
    final reverseOk = await reverse.start();
    final rPort = reverseOk ? reverse.port : null;
    final rToken = reverseOk ? reverse.token : null;
    final caps = await detectCapabilities(receive: reverseOk && _incoming.dir != null);
    SenderService.localCaps = caps;

    final r = (_showIp && ip.isNotEmpty)
        ? await SenderService.pairWithIp(ip, otp, name,
            reversePort: rPort, reverseToken: rToken)
        : await SenderService.connectByOtp(otp, name,
            reversePort: rPort,
            reverseToken: rToken,
            onStatus: (s) {
              if (mounted) setState(() => _status = s);
            });
    if (!mounted) {
      await reverse.stop();
      return;
    }
    if (!r.ok) {
      await reverse.stop();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = null;
        _error = errorText(r.error);
      });
      return;
    }
    reverse.key = r.key;
    _adopted = true;
    ConnectionManager.instance.adoptSender(
      newSession: SendSession(r.device!, r.token!, name, r.key!),
      peer: r.peerName ?? '',
      files: _incoming,
      reverse: reverse,
      otp: otp,
      local: caps,
      remote: r.peerCaps,
    );
    Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const ConnectionScreen()));
  }

  /// Njia ya pili: scan QR, kisha unganisha moja kwa moja.
  Future<void> _scan() async {
    final otp = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const QrScanScreen()));
    if (otp == null || !mounted || _busy) return;
    setState(() {
      _otp.text = otp;
      _showIp = false;
    });
    await _connect();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('TUMA'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(padding: const EdgeInsets.all(24), child: _form(cs)),
          ),
        ),
      ),
    );
  }

  Widget _form(ColorScheme cs) {
    return SingleChildScrollView(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 24),
          Text(tr('Andika OTP inayoonekana kwenye kifaa cha POKEA'),
              textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
          const SizedBox(height: 4),
          Text(tr('Chagua njia moja: andika OTP, au scan QR ya kifaa cha POKEA.'),
              textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: cs.outline)),
          const SizedBox(height: 16),
          TextField(
            controller: _otp,
            enabled: !_busy,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            maxLength: 6,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(fontSize: 40, letterSpacing: 8, fontWeight: FontWeight.bold),
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: '000000',
              counterText: '',
            ),
            onSubmitted: (_) => _connect(),
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            value: _showIp,
            onChanged: _busy ? null : (v) => setState(() => _showIp = v ?? false),
            title: Text(tr('Andika IP kwa mkono')),
            subtitle: Text(tr('Tumia kama kuunganisha kwa OTP hakufanyi kazi')),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
          ),
          if (_showIp)
            TextField(
              controller: _ip,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                border: OutlineInputBorder(),
                labelText: tr('IP ya kifaa cha POKEA (mf. 192.168.43.1)'),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _connect,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: _busy
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(tr('UNGANISHA')),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _busy ? null : _scan,
            icon: const Icon(Icons.qr_code_scanner),
            label: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(tr('SCAN QR')),
            ),
          ),
          if (_busy && _status != null) ...[
            const SizedBox(height: 16),
            Text(_status!,
                textAlign: TextAlign.center, style: TextStyle(color: cs.outline)),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: cs.error)),
            if (_otp.text.length == 6 &&
                (otpHint(_otp.text) == kHintReceiverP2p ||
                    otpHint(_otp.text) == kHintReceiverLegacy)) ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(children: [
                    Text(tr('Njia ya mkono: fungua Wi-Fi ya kifaa hiki, unganisha kwenye mtandao huu, kisha rudi ubonyeze UNGANISHA.'),
                        textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    SelectableText(tr('Jina: {0}', [ssidForHint(otpHint(_otp.text))])),
                    SelectableText('Password: ${otpWifiPassphrase(_otp.text)}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                    TextButton.icon(
                      onPressed: () => Clipboard.setData(
                          ClipboardData(text: otpWifiPassphrase(_otp.text))),
                      icon: const Icon(Icons.copy, size: 18),
                      label: Text(tr('Nakili password')),
                    ),
                  ]),
                ),
              ),
            ],
            if (!PgLog.isEmpty)
              TextButton.icon(
                onPressed: () async {
                  await PgLog.copy();
                  if (mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(tr('Ripoti imenakiliwa'))));
                  }
                },
                icon: const Icon(Icons.copy, size: 18),
                label: Text(tr('Nakili ripoti ya tatizo')),
              ),
          ],
        ],
      ),
    );
  }
}

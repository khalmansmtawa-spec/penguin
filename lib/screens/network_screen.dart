import 'dart:io';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/hotspot.dart';
import '../core/protocol.dart';
import '../core/wifi_windows.dart';
import '../core/i18n.dart';

class NetworkScreen extends StatefulWidget {
  const NetworkScreen({super.key});

  @override
  State<NetworkScreen> createState() => _NetworkScreenState();
}

class _NetworkScreenState extends State<NetworkScreen> {
  HotspotInfo? _info = HotspotService.current;
  bool _busy = false;
  String? _error;
  String? _status;
  List<String> _ips = <String>[];

  final _ssid = TextEditingController();
  final _pass = TextEditingController();

  @override
  void initState() {
    super.initState();
    _refreshIps();
  }

  @override
  void dispose() {
    _ssid.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _refreshIps() async {
    final ips = await listLocalIps();
    if (mounted) setState(() => _ips = ips);
  }

  Future<void> _startHotspot() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final info = await HotspotService.start();
      if (!mounted) return;
      setState(() => _info = info);
      await Future<void>.delayed(const Duration(seconds: 1));
      await _refreshIps();
    } on HotspotException catch (e) {
      if (mounted) setState(() => _error = e.text);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopHotspot() async {
    await HotspotService.stop();
    if (!mounted) return;
    setState(() => _info = null);
    await _refreshIps();
  }

  Future<void> _joinWifi() async {
    final ssid = _ssid.text.trim();
    if (ssid.isEmpty) {
      setState(() => _error = tr('Andika jina la mtandao (SSID).'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _status = tr('Inaunganisha...');
    });
    final err = await WifiWindows.connect(ssid, _pass.text);
    if (!mounted) return;
    if (err != null) {
      setState(() {
        _busy = false;
        _status = null;
        _error = err;
      });
      return;
    }
    // Subiri kidogo mtandao upate IP.
    await Future<void>.delayed(const Duration(seconds: 6));
    await _refreshIps();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = tr('Amri ya kuunganisha imetumwa. Ukiona IP hapa chini, umeunganishwa. Sasa nenda POKEA au TUMA.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('HOTSPOT / MTANDAO'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                if (Platform.isAndroid) ..._androidSection(cs),
                if (Platform.isWindows) ..._windowsSection(cs),
                if (!Platform.isAndroid && !Platform.isWindows)
                  Text(tr('Haipatikani kwenye jukwaa hili.')),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(_error!, style: TextStyle(color: cs.error)),
                ],
                if (_status != null) ...[
                  const SizedBox(height: 16),
                  Text(_status!),
                ],
                const SizedBox(height: 24),
                Text(
                  _ips.isEmpty
                      ? tr('Kifaa hiki hakijaunganishwa kwenye mtandao wowote wa ndani.')
                      : tr('IP za kifaa hiki: {0}', [_ips.join(', ')]),
                  style: TextStyle(color: cs.outline),
                ),
                TextButton.icon(
                  onPressed: _refreshIps,
                  icon: const Icon(Icons.refresh),
                  label: Text(tr('Onyesha upya')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _androidSection(ColorScheme cs) {
    final info = _info;
    if (info == null) {
      return [
        Text(
          tr('Washa hotspot ya PENGUIN kwenye simu hii. Haihitaji internet. Kisha unganisha kompyuta au tablet kwenye hotspot hii, na uendelee na POKEA / TUMA.'),
          style: TextStyle(fontSize: 16),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _busy ? null : _startHotspot,
          icon: const Icon(Icons.wifi_tethering),
          label: Padding(
            padding: const EdgeInsets.all(14),
            child: _busy
                ? const SizedBox(
                    height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(tr('WASHA HOTSPOT')),
          ),
        ),
      ];
    }
    return [
      Row(
        children: [
          Icon(Icons.wifi_tethering, color: Colors.green.shade600),
          const SizedBox(width: 8),
          Text(tr('Hotspot imewashwa'),
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        ],
      ),
      const SizedBox(height: 16),
      _kv(tr('Jina (SSID)'), info.ssid),
      _kv('Password', info.password ?? tr('(wazi, hakuna password)')),
      const SizedBox(height: 16),
      Center(
        child: Container(
          color: Colors.white,
          padding: const EdgeInsets.all(12),
          child: QrImageView(data: info.wifiQr, size: 200),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        tr('Simu au tablet nyingine: scan QR hii kwa kamera ili kuunganika. Kompyuta ya Windows: andika SSID na password kwenye PENGUIN (sehemu ya Hotspot / Mtandao).'),
        style: TextStyle(color: cs.outline),
      ),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: _stopHotspot,
        icon: const Icon(Icons.stop_circle_outlined),
        label: Text(tr('ZIMA HOTSPOT')),
      ),
    ];
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 110, child: Text(k)),
            Expanded(
              child: SelectableText(v,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );

  List<Widget> _windowsSection(ColorScheme cs) {
    return [
      Text(
        tr('Unganisha kompyuta kwenye hotspot ya simu. Washa hotspot ya PENGUIN kwenye simu (au hotspot ya kawaida ya simu), kisha andika jina na password hapa.'),
        style: TextStyle(fontSize: 16),
      ),
      const SizedBox(height: 20),
      TextField(
        controller: _ssid,
        enabled: !_busy,
        decoration: InputDecoration(
            border: OutlineInputBorder(), labelText: tr('Jina la mtandao (SSID)')),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _pass,
        enabled: !_busy,
        decoration:
            const InputDecoration(border: OutlineInputBorder(), labelText: 'Password'),
      ),
      const SizedBox(height: 16),
      FilledButton.icon(
        onPressed: _busy ? null : _joinWifi,
        icon: const Icon(Icons.wifi),
        label: Padding(
          padding: const EdgeInsets.all(14),
          child: _busy
              ? const SizedBox(
                  height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(tr('UNGANISHA WI-FI')),
        ),
      ),
    ];
  }
}

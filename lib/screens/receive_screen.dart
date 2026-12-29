import 'dart:io';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/connection_manager.dart';
import '../core/pglog.dart';
import '../core/protocol.dart';
import '../core/qr_link.dart';
import '../core/receiver_service.dart';
import 'connection_screen.dart';
import '../core/i18n.dart';

class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({super.key});

  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  late final ReceiverService _service;
  bool _adopted = false;

  @override
  void initState() {
    super.initState();
    _service = ReceiverService(deviceName: deviceDisplayName());
    _service.addListener(_onService);
    _service.start();
  }

  void _onService() {
    if (_adopted || _service.status != ReceiverStatus.paired) return;
    _adopted = true;
    _service.removeListener(_onService);
    ConnectionManager.instance.adoptReceiver(_service);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const ConnectionScreen()));
    });
  }

  @override
  void dispose() {
    if (!_adopted) {
      _service.removeListener(_onService);
      _service.dispose();
    }
    super.dispose();
  }

  /// Hali ya mtandao: inaonyesha hotspot ya kiotomatiki, kosa, au IP.
  Widget _networkCard(ColorScheme cs) {
    final muted = TextStyle(color: cs.outline);
    if (_service.networkBusy) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox(
              height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 12),
          Flexible(
              child: Text(_service.networkStatus ?? tr('Inatayarisha mtandao...'),
                  style: muted)),
        ],
      );
    }
    if (_service.networkFailed) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_service.networkNote ?? tr('Hakuna mtandao.'),
              textAlign: TextAlign.center, style: TextStyle(color: cs.error)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _service.retryNetwork,
            icon: const Icon(Icons.refresh),
            label: Text(tr('JARIBU TENA')),
          ),
        ],
      );
    }
    final h = _service.hotspot;
    if (h != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.wifi_tethering, color: Colors.green.shade600),
              const SizedBox(width: 8),
              Text(
                _service.hotspotAuto
                    ? tr('Hotspot imewashwa kiotomatiki (inatumia OTP)')
                    : tr('Hotspot imewashwa'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(tr('Jina: {0}', [h.ssid]), textAlign: TextAlign.center),
          SelectableText('Password: ${h.password ?? tr('(wazi)')}',
              textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(
            _service.otpHotspotActive
                ? tr('Kifaa cha TUMA kiandike OTP tu: kitajiunganisha chenyewe kwenye hotspot hii.')
                : tr('Kifaa cha TUMA kiunganishwe kwenye hotspot hii (andika jina na password), kisha kiandike OTP.'),
            textAlign: TextAlign.center,
            style: muted,
          ),
        ],
      );
    }
    return Text(
      _service.localIps.isEmpty
          ? tr('Haujaunganishwa kwenye Wi-Fi/hotspot')
          : tr('Umeunganishwa kwenye mtandao. IP ya kifaa hiki: {0}', [_service.localIps.join(', ')]),
      textAlign: TextAlign.center,
      style: muted,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('POKEA'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: _adopted
                ? const SizedBox.shrink()
                : ListenableBuilder(
              listenable: _service,
              builder: (context, _) {
                switch (_service.status) {
                  case ReceiverStatus.starting:
                    return const Center(child: CircularProgressIndicator());
                  case ReceiverStatus.error:
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_service.errorMessage ?? tr('Hitilafu'),
                          style: TextStyle(color: cs.error)),
                    );
                  case ReceiverStatus.paired:
                    return const SizedBox.shrink();
                  case ReceiverStatus.waiting:
                    return Center(
                      child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(tr('Andika OTP hii kwenye kifaa cha TUMA'),
                              textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            decoration: BoxDecoration(
                              color: cs.primaryContainer,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: SelectableText(
                              formatOtp(_service.otp),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 52,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 6,
                                color: cs.onPrimaryContainer,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(tr('Inaisha baada ya sekunde {0}', [_service.secondsLeft]),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: cs.outline)),
                          const SizedBox(height: 8),
                          TextButton.icon(
                            onPressed: _service.refreshOtp,
                            icon: const Icon(Icons.refresh),
                            label: Text(tr('OTP mpya')),
                          ),
                          const SizedBox(height: 16),
                          Text(tr('AU scan QR hii kwa kifaa cha TUMA'),
                              textAlign: TextAlign.center),
                          const SizedBox(height: 8),
                          Center(
                            child: Container(
                              color: Colors.white,
                              child: QrImageView(data: linkQr(_service.otp), size: 200),
                            ),
                          ),
                          const SizedBox(height: 24),
                          _networkCard(cs),
                          if (_service.roleNote != null && !_service.networkFailed) ...[
                            const SizedBox(height: 12),
                            Text(_service.roleNote!,
                                textAlign: TextAlign.center,
                                style: TextStyle(color: cs.primary)),
                          ],
                          if (!PgLog.isEmpty)
                            TextButton.icon(
                              onPressed: () => PgLog.copy(),
                              icon: const Icon(Icons.copy, size: 18),
                              label: Text(tr('Nakili ripoti ya tatizo')),
                            ),
                        ],
                      ),
                      ),
                    );
                }
              },
            ),
          ),
        ),
      ),
    );
  }
}

String deviceDisplayName() {
  try {
    if (Platform.isWindows) return Platform.localHostname;
    if (Platform.isAndroid) return 'Android';
  } catch (_) {}
  return tr('Kifaa');
}

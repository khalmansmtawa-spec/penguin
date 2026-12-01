import 'dart:io';

import 'package:flutter/material.dart';

import '../core/protocol.dart';
import '../core/receiver_service.dart';

class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen({super.key});

  @override
  State<ReceiveScreen> createState() => _ReceiveScreenState();
}

class _ReceiveScreenState extends State<ReceiveScreen> {
  late final ReceiverService _service;

  @override
  void initState() {
    super.initState();
    _service = ReceiverService(deviceName: deviceDisplayName());
    _service.start();
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('POKEA')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListenableBuilder(
              listenable: _service,
              builder: (context, _) {
                switch (_service.status) {
                  case ReceiverStatus.starting:
                    return const Center(child: CircularProgressIndicator());
                  case ReceiverStatus.error:
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_service.errorMessage ?? 'Hitilafu',
                          style: TextStyle(color: cs.error)),
                    );
                  case ReceiverStatus.paired:
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.check_circle, size: 96, color: Colors.green.shade600),
                          const SizedBox(height: 16),
                          const Text('Imeunganishwa!',
                              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          Text('Kifaa: ${_service.peerName ?? ''}',
                              style: const TextStyle(fontSize: 18)),
                          const SizedBox(height: 24),
                          Text('Kupokea faili kunakuja hatua ya 3.',
                              style: TextStyle(color: cs.outline)),
                        ],
                      ),
                    );
                  case ReceiverStatus.waiting:
                    return Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text('Andika OTP hii kwenye kifaa cha TUMA',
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
                          Text('Inaisha baada ya sekunde ${_service.secondsLeft}',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: cs.outline)),
                          const SizedBox(height: 8),
                          TextButton.icon(
                            onPressed: _service.refreshOtp,
                            icon: const Icon(Icons.refresh),
                            label: const Text('OTP mpya'),
                          ),
                          const SizedBox(height: 24),
                          Text(
                            _service.localIps.isEmpty
                                ? 'Haujaunganishwa kwenye Wi-Fi/hotspot'
                                : 'IP ya kifaa hiki: ${_service.localIps.join(', ')}',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: cs.outline),
                          ),
                        ],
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
  return 'Kifaa';
}

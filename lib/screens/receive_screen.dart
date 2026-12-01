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

  Widget _pairedView(ColorScheme cs) {
    final items = _service.transfers;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.check_circle, color: Colors.green.shade600, size: 32),
              const SizedBox(width: 8),
              Flexible(
                child: Text('Imeunganishwa: ${_service.peerName ?? ''}',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text('Faili zinahifadhiwa hapa:\n${_service.saveDirPath ?? ''}',
              textAlign: TextAlign.center, style: TextStyle(color: cs.outline)),
          if (Platform.isWindows && _service.saveDirPath != null)
            TextButton.icon(
              onPressed: () => Process.run('explorer.exe', [_service.saveDirPath!]),
              icon: const Icon(Icons.folder_open),
              label: const Text('Fungua folda'),
            ),
          const Divider(),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text('Inasubiri faili kutoka kwa mtumaji...',
                        style: TextStyle(color: cs.outline)))
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final t = items[i];
                      final frac = t.total > 0 ? (t.received / t.total).clamp(0.0, 1.0) : null;
                      final done = t.state == TransferState.done;
                      final failed = t.state == TransferState.failed;
                      return ListTile(
                        leading: Icon(
                          done
                              ? Icons.check_circle
                              : failed
                                  ? Icons.error
                                  : Icons.downloading,
                          color: done
                              ? Colors.green.shade600
                              : failed
                                  ? cs.error
                                  : cs.primary,
                        ),
                        title: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!done && !failed) LinearProgressIndicator(value: frac),
                            Text(failed
                                ? 'Imeshindwa'
                                : '${formatBytes(t.received)} / ${formatBytes(t.total)}'),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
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
                    return _pairedView(cs);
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

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/sender_service.dart';
import 'receive_screen.dart' show deviceDisplayName;

class SendScreen extends StatefulWidget {
  const SendScreen({super.key});

  @override
  State<SendScreen> createState() => _SendScreenState();
}

class _SendScreenState extends State<SendScreen> {
  final _otp = TextEditingController();
  final _ip = TextEditingController();
  bool _busy = false;
  bool _showIp = false;
  String? _error;
  PairResult? _result;

  @override
  void dispose() {
    _otp.dispose();
    _ip.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final otp = _otp.text.trim();
    if (otp.length != 6) {
      setState(() => _error = 'Andika OTP ya tarakimu 6.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final name = deviceDisplayName();
    final ip = _ip.text.trim();
    final r = (_showIp && ip.isNotEmpty)
        ? await SenderService.pairWithIp(ip, otp, name)
        : await SenderService.discoverAndPair(otp, name);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r.ok) {
        _result = r;
      } else {
        _error = errorText(r.error);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('TUMA')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: _result != null ? _connected(cs) : _form(cs),
            ),
          ),
        ),
      ),
    );
  }

  Widget _connected(ColorScheme cs) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.check_circle, size: 96, color: Colors.green.shade600),
        const SizedBox(height: 16),
        const Text('Imeunganishwa!',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Text('Kifaa: ${_result!.peerName ?? ''}', style: const TextStyle(fontSize: 18)),
        const SizedBox(height: 24),
        Text('Kutuma faili kunakuja hatua ya 3.', style: TextStyle(color: cs.outline)),
      ],
    );
  }

  Widget _form(ColorScheme cs) {
    return SingleChildScrollView(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 24),
          const Text('Andika OTP inayoonekana kwenye kifaa cha POKEA',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 16)),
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
            title: const Text('Andika IP kwa mkono'),
            subtitle: const Text('Tumia kama kutafuta kiotomatiki hakufanyi kazi'),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
          ),
          if (_showIp)
            TextField(
              controller: _ip,
              enabled: !_busy,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'IP ya kifaa cha POKEA (mf. 192.168.43.1)',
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
                  : const Text('UNGANISHA'),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: cs.error)),
          ],
        ],
      ),
    );
  }
}

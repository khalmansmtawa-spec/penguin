import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/protocol.dart';
import '../core/sender_service.dart';
import 'receive_screen.dart' show deviceDisplayName;

class _Item {
  _Item(this.name, this.path, this.size);
  final String name;
  final String path;
  final int size;
  int sent = 0;
  String state = 'wait'; // wait, run, done, fail
  String? error;
}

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
  SendSession? _session;
  final List<_Item> _items = <_Item>[];
  bool _sending = false;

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
        _session = SendSession(r.device!, r.token!, name);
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

  Future<void> _pickAndSend() async {
    final picked = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (picked == null || !mounted) return;
    final newItems = <_Item>[];
    for (final f in picked.files) {
      final path = f.path;
      if (path == null) continue;
      newItems.add(_Item(f.name, path, f.size));
    }
    if (newItems.isEmpty) return;
    setState(() {
      _items.insertAll(0, newItems);
      _sending = true;
    });
    for (final it in newItems) {
      if (!mounted) return;
      setState(() => it.state = 'run');
      final err = await SenderService.uploadFile(_session!, File(it.path), it.name, (sent) {
        if (mounted && (sent - it.sent > 256 * 1024 || sent == it.size)) {
          setState(() => it.sent = sent);
        }
      });
      if (!mounted) return;
      setState(() {
        if (err == null) {
          it.sent = it.size;
          it.state = 'done';
        } else {
          it.state = 'fail';
          it.error = errorText(err);
        }
      });
    }
    if (mounted) setState(() => _sending = false);
  }

  Widget _connected(ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.check_circle, color: Colors.green.shade600, size: 32),
            const SizedBox(width: 8),
            Flexible(
              child: Text('Imeunganishwa: ${_result!.peerName ?? ''}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _sending ? null : _pickAndSend,
          icon: const Icon(Icons.attach_file),
          label: const Padding(
            padding: EdgeInsets.all(14),
            child: Text('CHAGUA FAILI NA UTUME'),
          ),
        ),
        const Divider(height: 32),
        Expanded(
          child: _items.isEmpty
              ? Center(
                  child: Text('Bado hujatuma faili yoyote.',
                      style: TextStyle(color: cs.outline)))
              : ListView.builder(
                  itemCount: _items.length,
                  itemBuilder: (context, i) {
                    final t = _items[i];
                    final frac = t.size > 0 ? (t.sent / t.size).clamp(0.0, 1.0) : null;
                    return ListTile(
                      leading: Icon(
                        t.state == 'done'
                            ? Icons.check_circle
                            : t.state == 'fail'
                                ? Icons.error
                                : t.state == 'run'
                                    ? Icons.upload
                                    : Icons.schedule,
                        color: t.state == 'done'
                            ? Colors.green.shade600
                            : t.state == 'fail'
                                ? cs.error
                                : cs.primary,
                      ),
                      title: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (t.state == 'run') LinearProgressIndicator(value: frac),
                          Text(t.state == 'fail'
                              ? (t.error ?? 'Imeshindwa')
                              : t.state == 'wait'
                                  ? 'Inasubiri'
                                  : '${formatBytes(t.sent)} / ${formatBytes(t.size)}'),
                        ],
                      ),
                    );
                  },
                ),
        ),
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

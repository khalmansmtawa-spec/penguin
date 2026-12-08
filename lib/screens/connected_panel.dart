import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/history.dart';
import '../core/incoming.dart';
import '../core/protocol.dart';
import '../core/sender_service.dart';
import '../core/i18n.dart';
import 'file_viewer.dart';
import 'files_screen.dart';

class _Out {
  _Out(this.name, this.path, this.size);

  /// Jina linaloonekana na kutumwa (linaweza kuwa "folda/a.txt").
  final String name;
  final String path;
  final int size;
  int sent = 0;
  String state = 'wait'; // wait, run, done, fail
  String? error;
}

/// Skrini ya pamoja baada ya kuunganishwa: kutuma na kupokea faili pande zote mbili.
class ConnectedPanel extends StatefulWidget {
  const ConnectedPanel({
    super.key,
    required this.peerName,
    required this.incoming,
    required this.session,
  });

  final String peerName;
  final IncomingFiles incoming;

  /// Kikao cha kutuma kwa mwenzako. Kikiwa null, kutuma hakupatikani.
  final SendSession? session;

  @override
  State<ConnectedPanel> createState() => _ConnectedPanelState();
}

class _ConnectedPanelState extends State<ConnectedPanel> {
  final List<_Out> _out = <_Out>[];
  bool _sending = false;

  Future<void> _pickFiles() async {
    final picked = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (picked == null || !mounted) return;
    final items = <_Out>[];
    for (final f in picked.files) {
      final path = f.path;
      if (path == null) continue;
      items.add(_Out(f.name, path, f.size));
    }
    await _sendItems(items);
  }

  /// Kutuma folda nzima (Windows): muundo wa folda unahifadhiwa kwa mpokeaji.
  Future<void> _pickFolder() async {
    final dirPath = await FilePicker.platform.getDirectoryPath();
    if (dirPath == null || !mounted) return;
    final sep = Platform.pathSeparator;
    final base = dirPath.split(RegExp(r'[\\/]')).where((e) => e.isNotEmpty).last;
    final items = <_Out>[];
    try {
      await for (final e in Directory(dirPath).list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final rel = e.path.substring(dirPath.length).replaceAll(sep, '/').replaceAll(RegExp(r'^/+'), '');
        items.add(_Out('$base/$rel', e.path, await e.length()));
      }
    } catch (_) {}
    if (items.isEmpty) return;
    await _sendItems(items);
  }

  Future<void> _sendItems(List<_Out> items) async {
    final session = widget.session;
    if (session == null || items.isEmpty || !mounted) return;
    setState(() {
      _out.insertAll(0, items);
      _sending = true;
    });
    for (final it in items) {
      if (!mounted) return;
      await _sendOne(session, it);
    }
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _sendOne(SendSession session, _Out it) async {
    setState(() {
      it.state = 'run';
      it.sent = 0;
      it.error = null;
    });
    final err = await SenderService.uploadFile(session, File(it.path), it.name, (sent) {
      if (mounted && (sent - it.sent > 256 * 1024 || sent == it.size)) {
        setState(() => it.sent = sent);
      }
    });
    await History.add(HistoryEntry(
      name: it.name,
      size: it.size,
      outgoing: true,
      ok: err == null,
      time: DateTime.now().millisecondsSinceEpoch,
    ));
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

  Future<void> _retry(_Out it) async {
    final session = widget.session;
    if (session == null || _sending) return;
    setState(() => _sending = true);
    await _sendOne(session, it);
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.incoming,
      builder: (context, _) {
        final incoming = widget.incoming.transfers;
        final dirPath = widget.incoming.dir?.path;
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
                    child: Text(tr('Imeunganishwa: {0}', [widget.peerName]),
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (widget.session != null) ...[
                FilledButton.icon(
                  onPressed: _sending ? null : _pickFiles,
                  icon: const Icon(Icons.attach_file),
                  label: Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(tr('CHAGUA FAILI NA UTUME')),
                  ),
                ),
                if (Platform.isWindows) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _sending ? null : _pickFolder,
                    icon: const Icon(Icons.folder),
                    label: Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(tr('TUMA FOLDA NZIMA')),
                    ),
                  ),
                ],
              ] else
                Text(tr('Kutuma kutoka kifaa hiki hakupatikani kwenye muunganisho huu.'),
                    textAlign: TextAlign.center, style: TextStyle(color: cs.outline)),
              const SizedBox(height: 8),
              Text(tr('Faili zinazopokelewa zinahifadhiwa: {0}', [widget.incoming.locationLabel]),
                  textAlign: TextAlign.center, style: TextStyle(color: cs.outline)),
              if (Platform.isWindows && dirPath != null)
                TextButton.icon(
                  onPressed: () => Process.run('explorer.exe', [dirPath]),
                  icon: const Icon(Icons.folder_open),
                  label: Text(tr('Fungua folda')),
                ),
              TextButton.icon(
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => const FilesScreen())),
                icon: const Icon(Icons.folder_copy),
                label: Text(tr('FAILI ZANGU')),
              ),
              const Divider(),
              Expanded(
                child: (_out.isEmpty && incoming.isEmpty)
                    ? Center(
                        child: Text(tr('Hakuna faili bado.'), style: TextStyle(color: cs.outline)))
                    : ListView(
                        children: [
                          if (_out.isNotEmpty) _header(tr('Zilizotumwa'), cs),
                          for (final t in _out) _outTile(t, cs),
                          if (incoming.isNotEmpty) _header(tr('Zilizopokelewa'), cs),
                          for (final t in incoming) _inTile(t, cs),
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _header(String text, ColorScheme cs) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(text,
            style: TextStyle(fontWeight: FontWeight.bold, color: cs.primary)),
      );

  Widget _outTile(_Out t, ColorScheme cs) {
    final frac = t.size > 0 ? (t.sent / t.size).clamp(0.0, 1.0) : null;
    final IconData icon = t.state == 'done'
        ? Icons.check_circle
        : t.state == 'fail'
            ? Icons.error
            : t.state == 'run'
                ? Icons.upload
                : Icons.schedule;
    final Color color = t.state == 'done'
        ? Colors.green.shade600
        : t.state == 'fail'
            ? cs.error
            : cs.primary;
    return ListTile(
      leading: Icon(icon, color: color),
      trailing: t.state == 'fail'
          ? IconButton(
              tooltip: tr('Jaribu tena'),
              icon: const Icon(Icons.replay),
              onPressed: _sending ? null : () => _retry(t),
            )
          : null,
      title: Text(t.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (t.state == 'run') LinearProgressIndicator(value: frac),
          Text(t.state == 'fail'
              ? (t.error ?? tr('Imeshindwa'))
              : t.state == 'wait'
                  ? tr('Inasubiri')
                  : '${formatBytes(t.sent)} / ${formatBytes(t.size)}'),
        ],
      ),
    );
  }

  Widget _inTile(ReceivedFile t, ColorScheme cs) {
    final done = t.state == TransferState.done;
    final failed = t.state == TransferState.failed;
    final frac = t.total > 0 ? (t.received / t.total).clamp(0.0, 1.0) : null;
    return ListTile(
      onTap: (done && t.path != null) ? () => openFileInApp(context, t.path!) : null,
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
              ? tr('Imeshindwa')
              : '${formatBytes(t.received)} / ${formatBytes(t.total)}'),
          if (t.note != null) Text(t.note!, style: TextStyle(color: cs.outline, fontSize: 12)),
        ],
      ),
    );
  }
}

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/connection_manager.dart';
import '../core/incoming.dart';
import '../core/protocol.dart';
import '../core/i18n.dart';
import 'file_viewer.dart';
import 'files_screen.dart';

/// Kutuma na kupokea pande zote mbili. Hali yote iko kwenye [ConnectionManager].
class ConnectedPanel extends StatefulWidget {
  const ConnectedPanel({super.key});

  @override
  State<ConnectedPanel> createState() => _ConnectedPanelState();
}

class _ConnectedPanelState extends State<ConnectedPanel> {
  ConnectionManager get _link => ConnectionManager.instance;

  Future<void> _pickFiles() async {
    final picked = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (picked == null) return;
    final items = <OutItem>[];
    for (final f in picked.files) {
      final path = f.path;
      if (path == null) continue;
      items.add(OutItem(f.name, path, f.size));
    }
    _link.send(items);
  }

  /// Kutuma folda nzima (Windows): muundo wa folda unahifadhiwa kwa mpokeaji.
  Future<void> _pickFolder() async {
    final dirPath = await FilePicker.platform.getDirectoryPath();
    if (dirPath == null) return;
    final sep = Platform.pathSeparator;
    final base = dirPath.split(RegExp(r'[\\/]')).where((e) => e.isNotEmpty).last;
    final items = <OutItem>[];
    try {
      await for (final e in Directory(dirPath).list(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final rel = e.path.substring(dirPath.length).replaceAll(sep, '/').replaceAll(RegExp(r'^/+'), '');
        items.add(OutItem('$base/$rel', e.path, await e.length()));
      }
    } catch (_) {}
    _link.send(items);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final files = _link.incoming;
    if (files == null) return const SizedBox.shrink();
    final up = _link.state == LinkState.connected;
    return ListenableBuilder(
      listenable: Listenable.merge([files, _link]),
      builder: (context, _) {
        final incoming = files.transfers;
        final dirPath = files.dir?.path;
        final out = _link.out;
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(up ? Icons.check_circle : Icons.sync_problem,
                      color: up ? Colors.green.shade600 : cs.error, size: 32),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(_link.stateLabel,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              if (!up)
                TextButton.icon(
                  onPressed: _link.reconnectNow,
                  icon: const Icon(Icons.refresh),
                  label: Text(tr('Unganisha tena')),
                ),
              const SizedBox(height: 8),
              _capsCard(cs),
              const SizedBox(height: 8),
              if (_link.canSend) ...[
                FilledButton.icon(
                  onPressed: _pickFiles,
                  icon: const Icon(Icons.attach_file),
                  label: Padding(
                    padding: EdgeInsets.all(14),
                    child: Text(tr('CHAGUA FAILI NA UTUME')),
                  ),
                ),
                if (_link.localCaps.folders) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _pickFolder,
                    icon: const Icon(Icons.folder),
                    label: Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(tr('TUMA FOLDA NZIMA')),
                    ),
                  ),
                ],
              ],
              if (_link.canReceive) ...[
                const SizedBox(height: 8),
                Text(tr('Faili zinazopokelewa zinahifadhiwa: {0}', [files.locationLabel]),
                    textAlign: TextAlign.center, style: TextStyle(color: cs.outline)),
              ],
              if (_link.canReceive && Platform.isWindows && dirPath != null)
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
                child: (out.isEmpty && incoming.isEmpty)
                    ? Center(
                        child: Text(tr('Hakuna faili bado.'), style: TextStyle(color: cs.outline)))
                    : ListView(
                        children: [
                          if (out.isNotEmpty) _header(tr('Zilizotumwa'), cs),
                          for (final t in out) _outTile(t, cs),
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

  /// Kifaa cha pili ni nini, na kifaa HIKI kinaweza kufanya nini.
  Widget _capsCard(ColorScheme cs) {
    final send = _link.canSend;
    final receive = _link.canReceive;
    final peer = _link.peerCaps;
    final role = send && receive
        ? tr('Kifaa hiki: TUMA na POKEA')
        : send
            ? tr('Kifaa hiki: TUMA pekee')
            : receive
                ? tr('Kifaa hiki: POKEA pekee')
                : tr('Vifaa hivi haviwezi kuhamishiana faili. Angalia ruhusa na nafasi ya hifadhi.');
    return Card(
      child: ListTile(
        leading: Icon(
            send && receive
                ? Icons.swap_vert
                : send
                    ? Icons.call_made
                    : receive
                        ? Icons.call_received
                        : Icons.block,
            color: cs.primary),
        title: Text(role),
        subtitle: Text(peer == null
            ? tr('Kifaa cha pili kina toleo la zamani la PENGUIN.')
            : tr('Kifaa cha pili: {0}', ['${_link.peerName} · ${peer.osLabel}'])),
      ),
    );
  }

  Widget _header(String text, ColorScheme cs) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Text(text,
            style: TextStyle(fontWeight: FontWeight.bold, color: cs.primary)),
      );

  Widget _outTile(OutItem t, ColorScheme cs) {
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
              onPressed: () => _link.retry(t),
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

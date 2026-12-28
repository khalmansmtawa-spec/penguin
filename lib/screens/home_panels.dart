import 'package:flutter/material.dart';

import '../core/connection_manager.dart';
import '../core/history.dart';
import '../core/i18n.dart';
import '../core/protocol.dart';
import '../core/transfer_stats.dart';
import 'file_thumb.dart';
import 'ui.dart';

class Panel extends StatelessWidget {
  const Panel(this.title, this.child, {super.key});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            decoration: const BoxDecoration(gradient: kHeader),
            padding: const EdgeInsets.all(12),
            child: Text(title,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
          Padding(padding: const EdgeInsets.all(12), child: child),
        ]),
      );
}

/// Maendeleo halisi ya faili zinazotumwa.
class TransferPanel extends StatelessWidget {
  const TransferPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final link = ConnectionManager.instance;
    final run = link.out.where((e) => e.state == 'run').toList();
    final it = run.isEmpty ? null : run.first;
    final p = it == null || it.size == 0 ? 0.0 : (it.sent / it.size).clamp(0.0, 1.0);
    return Panel(
      tr('Maendeleo ya Uhamishaji'),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(it?.name ?? tr('Hakuna faili inayotumwa sasa.'),
            maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: p, minHeight: 10, borderRadius: BorderRadius.circular(6)),
        const SizedBox(height: 8),
        Text('${(p * 100).round()}%  |  ${link.doneFiles}/${link.totalFiles}  |  '
            '${formatSpeed(it == null ? 0 : link.speed.bytesPerSecond)}'),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.tonalIcon(
              onPressed: it == null || link.paused ? null : link.pause,
              icon: const Icon(Icons.pause),
              label: Text(tr('Sitisha'))),
          FilledButton.tonalIcon(
              onPressed: link.paused ? link.resume : null,
              icon: const Icon(Icons.play_arrow),
              label: Text(tr('Endelea'))),
          FilledButton.tonalIcon(
              onPressed: link.remainingBytes > 0 ? link.cancelAll : null,
              icon: const Icon(Icons.stop),
              label: Text(tr('Ghairi'))),
          FilledButton.tonalIcon(
              onPressed: link.out.isEmpty ? null : link.clearFinished,
              icon: const Icon(Icons.delete_outline),
              label: Text(tr('Safisha'))),
        ]),
      ]),
    );
  }
}

class RecentPanel extends StatefulWidget {
  const RecentPanel({super.key});

  @override
  State<RecentPanel> createState() => _RecentPanelState();
}

class _RecentPanelState extends State<RecentPanel> {
  final Future<List<HistoryEntry>> _future = History.load();

  @override
  Widget build(BuildContext context) => Panel(
        tr('Faili za Karibuni'),
        FutureBuilder<List<HistoryEntry>>(
          future: _future,
          builder: (_, snap) {
            final list = (snap.data ?? const <HistoryEntry>[]).take(4).toList();
            if (list.isEmpty) return Text(tr('Bado hakuna faili.'));
            return Column(children: [
              for (final e in list)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: FileThumb(path: e.path ?? e.name, size: 40),
                  title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                      '${tr(e.outgoing ? 'Imetumwa' : 'Imepokelewa')} | ${formatBytes(e.size)}'),
                  trailing: Icon(e.ok ? Icons.check_circle : Icons.error,
                      color: e.ok ? const Color(0xFF34A853) : Colors.red),
                ),
            ]);
          },
        ),
      );
}

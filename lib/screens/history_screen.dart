import 'package:flutter/material.dart';

import '../core/file_access.dart';
import '../core/history.dart';
import '../core/protocol.dart';
import '../core/i18n.dart';
import 'file_viewer.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<HistoryEntry>> _future = History.load();

  String _fmt(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('HISTORIA')),
        actions: [
          IconButton(
            tooltip: tr('Futa historia'),
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              await History.clear();
              setState(() => _future = History.load());
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: FutureBuilder<List<HistoryEntry>>(
              future: _future,
              builder: (context, snap) {
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final list = snap.data!;
                if (list.isEmpty) {
                  return Center(
                      child: Text(tr('Bado hakuna historia.'), style: TextStyle(color: cs.outline)));
                }
                return ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final e = list[i];
                    return ListTile(
                      leading: Icon(
                        e.outgoing ? Icons.call_made : Icons.call_received,
                        color: e.ok ? Colors.green.shade600 : cs.error,
                      ),
                      title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                          '${e.outgoing ? tr('Imetumwa') : tr('Imepokelewa')} - ${formatBytes(e.size)} - ${_fmt(e.time)}${e.ok ? '' : ' - ${tr('IMESHINDWA')}'}'),
                      onTap: (!e.outgoing && e.ok)
                          ? () async {
                              final p = await FileAccess.pathFor(e);
                              if (p == null || !context.mounted) return;
                              await openFileInApp(context, p);
                            }
                          : null,
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

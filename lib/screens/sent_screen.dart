import 'package:flutter/material.dart';

import '../core/history.dart';
import '../core/i18n.dart';
import '../core/protocol.dart';
import 'ui.dart';

/// Faili zilizotumwa: jina, tarehe, kifaa kilichopokea na hali.
class SentScreen extends StatelessWidget {
  const SentScreen({super.key});

  String _date(int ms) => DateTime.fromMillisecondsSinceEpoch(ms).toString().substring(0, 16);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: PageTitle(kSent, tr('Zilizotumwa'))),
      body: SafeArea(
        child: FutureBuilder<List<HistoryEntry>>(
          future: History.load(),
          builder: (context, snap) {
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final list = snap.data!.where((e) => e.outgoing).toList();
            if (list.isEmpty) return Center(child: Text(tr('Bado hakuna historia.')));
            return ListView.builder(
              itemCount: list.length,
              itemBuilder: (context, i) {
                final e = list[i];
                return ListTile(
                  leading: Icon(e.ok ? Icons.check_circle : Icons.error,
                      color: e.ok ? Colors.green : Theme.of(context).colorScheme.error),
                  title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                      '${e.peer.isEmpty ? '-' : e.peer} · ${_date(e.time)} · ${formatBytes(e.size)} · ${e.ok ? tr('Imetumwa') : tr('IMESHINDWA')}'),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../core/i18n.dart';
import 'connection_screen.dart';
import 'contacts_screen.dart';
import 'library_screen.dart';
import 'network_screen.dart';
import 'sent_screen.dart';
import 'text_screen.dart';

/// Vigae vya Dashboard. Contacts na Ujumbe vitawashwa kwenye hatua ya 8 na 9.
class DashboardGrid extends StatelessWidget {
  const DashboardGrid({super.key, required this.connected});
  final bool connected;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget tile(IconData icon, String label, Widget? page) => Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: page == null
                ? null
                : () => Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => page)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 34, color: page == null ? cs.outline : cs.primary),
              const SizedBox(height: 6),
              Text(label, textAlign: TextAlign.center),
              if (page == null)
                Text(tr('Inakuja'), style: TextStyle(fontSize: 11, color: cs.outline)),
            ]),
          ),
        );
    return GridView.extent(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      maxCrossAxisExtent: 170,
      childAspectRatio: 1.15,
      children: [
        tile(Icons.audiotrack, tr('Sauti'), const LibraryScreen(kind: LibraryKind.audio)),
        tile(Icons.movie, 'Video', const LibraryScreen(kind: LibraryKind.video)),
        tile(Icons.apps, tr('Programu'), const LibraryScreen(kind: LibraryKind.apps)),
        tile(Icons.download_done, tr('Zilizopokelewa'),
            const LibraryScreen(kind: LibraryKind.received)),
        tile(Icons.upload_file, tr('Zilizotumwa'), const SentScreen()),
        tile(Icons.contacts, 'Contacts', const ContactsScreen()),
        tile(Icons.message, tr('Ujumbe na Maandishi'), const TextScreen()),
        tile(Icons.devices, tr('Muunganisho'),
            connected ? const ConnectionScreen() : const NetworkScreen()),
      ],
    );
  }
}

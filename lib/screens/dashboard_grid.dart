import 'package:flutter/material.dart';

import '../core/i18n.dart';
import 'connection_screen.dart';
import 'contacts_screen.dart';
import 'library_screen.dart';
import 'network_screen.dart';
import 'sent_screen.dart';
import 'text_screen.dart';
import 'ui.dart';

/// Kadi za Dashboard.
class DashboardGrid extends StatelessWidget {
  const DashboardGrid({super.key, required this.connected});
  final bool connected;

  @override
  Widget build(BuildContext context) {
    Widget tile((IconData, Color, Color) style, String label, Widget page) => Card(
          margin: EdgeInsets.zero,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                PageIcon(style, size: 52),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(label,
                      maxLines: 2,
                      style: const TextStyle(fontWeight: FontWeight.bold, color: kInk)),
                ),
                const Icon(Icons.chevron_right, color: Color(0xFF0A4FBF)),
              ]),
            ),
          ),
        );
    return GridView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 320, mainAxisExtent: 84, crossAxisSpacing: 12, mainAxisSpacing: 12),
      children: [
        tile(kAudio, tr('Sauti'), const LibraryScreen(kind: LibraryKind.audio)),
        tile(kVideo, 'Video', const LibraryScreen(kind: LibraryKind.video)),
        tile(kApps, tr('Programu'), const LibraryScreen(kind: LibraryKind.apps)),
        tile(kReceived, tr('Zilizopokelewa'), const LibraryScreen(kind: LibraryKind.received)),
        tile(kSent, tr('Zilizotumwa'), const SentScreen()),
        tile(kContacts, 'Contacts', const ContactsScreen()),
        tile(kMessages, tr('Ujumbe na Maandishi'), const TextScreen()),
        tile(kConnect, tr('Muunganisho'),
            connected ? const ConnectionScreen() : const NetworkScreen()),
      ],
    );
  }
}

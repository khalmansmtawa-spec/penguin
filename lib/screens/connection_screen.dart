import 'package:flutter/material.dart';

import '../core/connection_manager.dart';
import '../core/i18n.dart';
import 'connected_panel.dart';

/// "Muunganisho": kuondoka hapa HAKUKATI muunganisho; ni DISCONNECT tu.
class ConnectionScreen extends StatelessWidget {
  const ConnectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final link = ConnectionManager.instance;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Muunganisho')),
        actions: [
          ListenableBuilder(
            listenable: link,
            builder: (context, _) => link.active
                ? TextButton.icon(
                    onPressed: link.disconnect,
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    icon: const Icon(Icons.link_off),
                    label: const Text('DISCONNECT'),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListenableBuilder(
              listenable: link,
              builder: (context, _) => link.active
                  ? const ConnectedPanel()
                  : Text(link.stateLabel, style: const TextStyle(fontSize: 18)),
            ),
          ),
        ),
      ),
    );
  }
}

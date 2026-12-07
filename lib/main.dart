import 'package:flutter/material.dart';

import 'screens/history_screen.dart';
import 'screens/network_screen.dart';
import 'screens/receive_screen.dart';
import 'screens/send_screen.dart';

void main() => runApp(const PenguinApp());

class PenguinApp extends StatelessWidget {
  const PenguinApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PENGUIN',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B5FA5)),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('PENGUIN'),
        backgroundColor: cs.primary,
        foregroundColor: cs.onPrimary,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.swap_horiz_rounded, size: 96, color: cs.primary),
                  const SizedBox(height: 12),
                  const Text(
                    'Hamisha faili kati ya simu na kompyuta\nbila internet',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 18),
                  ),
                  const SizedBox(height: 40),
                  FilledButton.icon(
                    onPressed: () => _open(context, const SendScreen()),
                    icon: const Icon(Icons.call_made),
                    label: const Padding(
                      padding: EdgeInsets.all(14),
                      child: Text('TUMA (Send)'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: () => _open(context, const ReceiveScreen()),
                    icon: const Icon(Icons.call_received),
                    label: const Padding(
                      padding: EdgeInsets.all(14),
                      child: Text('POKEA (Receive)'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextButton.icon(
                    onPressed: () => _open(context, const HistoryScreen()),
                    icon: const Icon(Icons.history),
                    label: const Text('HISTORIA'),
                  ),
                  TextButton.icon(
                    onPressed: () => _open(context, const NetworkScreen()),
                    icon: const Icon(Icons.wifi_tethering),
                    label: const Text('HOTSPOT / MTANDAO'),
                  ),
                  const SizedBox(height: 24),
                  Text('Toleo 1.1.0',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cs.outline)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }
}

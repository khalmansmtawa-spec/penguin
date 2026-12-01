import 'package:flutter/material.dart';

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
                    onPressed: () => _soon(context),
                    icon: const Icon(Icons.call_made),
                    label: const Padding(
                      padding: EdgeInsets.all(14),
                      child: Text('TUMA (Send)'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: () => _soon(context),
                    icon: const Icon(Icons.call_received),
                    label: const Padding(
                      padding: EdgeInsets.all(14),
                      child: Text('POKEA (Receive)'),
                    ),
                  ),
                  const SizedBox(height: 32),
                  Text('Toleo 0.1.0 - Hatua ya 1',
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

  void _soon(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Inakuja hatua ya 2 (OTP)')),
    );
  }
}

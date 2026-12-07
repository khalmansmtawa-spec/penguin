import 'package:flutter/material.dart';

import 'screens/history_screen.dart';
import 'screens/network_screen.dart';
import 'screens/receive_screen.dart';
import 'screens/send_screen.dart';
import 'screens/update_dialog.dart';
import 'core/updater.dart';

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

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String _version = '';
  UpdateInfo? _update;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _loadVersion();
    // Angalia sasisho kimya kimya app ikifunguliwa (inahitaji internet; ikikosa, hakuna kinachotokea).
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkUpdate(silent: true));
  }

  Future<void> _loadVersion() async {
    final v = await Updater.currentVersion();
    if (mounted) setState(() => _version = v);
  }

  Future<void> _checkUpdate({required bool silent}) async {
    if (_checking) return;
    setState(() => _checking = true);
    final r = await Updater.check();
    if (!mounted) return;
    setState(() {
      _checking = false;
      if (r.status == UpdateStatus.available) _update = r.info;
    });
    if (silent) return;
    String? msg;
    switch (r.status) {
      case UpdateStatus.disabled:
        msg = 'Usasishaji haujawashwa kwenye toleo hili (jenga kupitia GitHub Actions).';
        break;
      case UpdateStatus.upToDate:
        msg = 'Una toleo la hivi karibuni.';
        break;
      case UpdateStatus.failed:
        msg = 'Imeshindwa kuangalia sasisho. Hakikisha una internet.';
        break;
      case UpdateStatus.available:
        break;
    }
    if (msg != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _startUpdate() async {
    final u = _update;
    if (u == null) return;
    await UpdateDialog.show(context, u);
  }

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
                  if (_update != null) ...[
                    Card(
                      color: cs.primaryContainer,
                      child: ListTile(
                        leading: Icon(Icons.system_update, color: cs.onPrimaryContainer),
                        title: Text('Toleo jipya ${_update!.version} linapatikana'),
                        subtitle: _version.isEmpty ? null : Text('Sasa una $_version'),
                        trailing: FilledButton(
                            onPressed: _startUpdate, child: const Text('SASISHA')),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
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
                  TextButton(
                    onPressed: _checking ? null : () => _checkUpdate(silent: false),
                    child: Text(_checking
                        ? 'Inaangalia sasisho...'
                        : (_version.isEmpty
                            ? 'Angalia sasisho'
                            : 'Toleo $_version · Angalia sasisho')),
                  ),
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

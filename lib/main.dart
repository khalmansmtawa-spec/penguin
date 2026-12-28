import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'screens/connection_screen.dart';
import 'screens/dashboard_grid.dart';
import 'screens/files_screen.dart';
import 'screens/history_screen.dart';
import 'screens/network_screen.dart';
import 'screens/receive_screen.dart';
import 'screens/send_screen.dart';
import 'screens/text_screen.dart';
import 'screens/update_dialog.dart';
import 'core/brand.dart';
import 'core/capabilities.dart';
import 'core/device_info.dart';
import 'core/incoming.dart';
import 'core/connection_manager.dart';
import 'core/link_service.dart';
import 'core/updater.dart';
import 'core/i18n.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await I18n.load();
  runApp(const PenguinApp());
}

class PenguinApp extends StatelessWidget {
  const PenguinApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PENGUIN',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: kBrand)
            .copyWith(primary: kBrand, onPrimary: Colors.white),
        appBarTheme: const AppBarTheme(backgroundColor: kBrand, foregroundColor: Colors.white),
        useMaterial3: true,
      ),
      home: const SplashGate(child: HomePage()),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  /// Maandishi yaliyo-share kutoka app nyingine (Android).
  Future<void> _takeSharedText() async {
    if (!Platform.isAndroid) return;
    try {
      const ch = MethodChannel('penguin/files');
      final t = await ch.invokeMethod<String>('takeSharedText');
      if (t != null && t.isNotEmpty && mounted) _open(context, TextScreen(initialText: t));
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _takeSharedText();
  }

  String _version = '';
  UpdateInfo? _update;
  bool _checking = false;
  Capabilities? _caps;

  /// Kifaa kisichoweza kutuma (au kupokea) kinaonyeshwa kitufe kimoja tu.
  /// Vyote vikikosekana, vyote vinabaki ili mtumiaji asifungiwe nje.
  bool get _showSend => (_caps?.send ?? true) || !(_caps?.receive ?? true);
  bool get _showReceive => (_caps?.receive ?? true) || !(_caps?.send ?? true);

  Future<void> _loadCaps() async {
    var canStore = true;
    try {
      await resolveSaveDir();
    } catch (_) {
      canStore = false;
    }
    final c = await detectCapabilities(receive: canStore);
    if (mounted) setState(() => _caps = c);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeSharedText());
    I18n.lang.addListener(_onLang);
    ConnectionManager.instance.addListener(_onLang);
    _loadVersion();
    _loadCaps();
    // Angalia sasisho kimya kimya app ikifunguliwa (inahitaji internet; ikikosa, hakuna kinachotokea).
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkUpdate(silent: true));
  }

  void _onLang() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    I18n.lang.removeListener(_onLang);
    ConnectionManager.instance.removeListener(_onLang);
    super.dispose();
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
        msg = tr('Usasishaji haujawashwa kwenye toleo hili (jenga kupitia GitHub Actions).');
        break;
      case UpdateStatus.upToDate:
        msg = tr('Una toleo la hivi karibuni.');
        break;
      case UpdateStatus.failed:
        msg = tr('Imeshindwa kuangalia sasisho. Hakikisha una internet.');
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
    final link = ConnectionManager.instance;
    // Ukiwa umeunganishwa, kitufe cha Back kinaiweka app nyuma badala ya kuifunga.
    return PopScope(
      canPop: !link.active,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) LinkService.moveToBack();
      },
      child: Scaffold(
      appBar: AppBar(
        title: const Text('PENGUIN'),
        backgroundColor: cs.primary,
        foregroundColor: cs.onPrimary,
        actions: [
          PopupMenuButton<AppLang>(
            tooltip: tr('Lugha'),
            icon: const Icon(Icons.language),
            initialValue: I18n.lang.value,
            onSelected: (l) => I18n.set(l),
            itemBuilder: (_) => const [
              PopupMenuItem(value: AppLang.en, child: Text('English')),
              PopupMenuItem(value: AppLang.sw, child: Text('Kiswahili')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SingleChildScrollView(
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
                        title: Text(tr('Toleo jipya {0} linapatikana', [_update!.version])),
                        subtitle: _version.isEmpty ? null : Text(tr('Sasa una {0}', [_version])),
                        trailing: FilledButton(
                            onPressed: _startUpdate, child: Text(tr('SASISHA'))),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (link.active) ...[
                    Card(
                      child: ListTile(
                        leading: Icon(
                            link.state == LinkState.connected ? Icons.link : Icons.sync_problem),
                        title: Text(link.stateLabel),
                        subtitle: Text(tr('Muunganisho')),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _open(context, const ConnectionScreen()),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (_showSend) ...[
                    FilledButton.icon(
                      onPressed: () => _open(context, link.active ? const ConnectionScreen() : const SendScreen()),
                      icon: const Icon(Icons.call_made),
                      label: Padding(
                        padding: EdgeInsets.all(14),
                        child: Text(tr('TUMA (Send)')),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (_showReceive) ...[
                    OutlinedButton.icon(
                      onPressed: () => _open(context, link.active ? const ConnectionScreen() : const ReceiveScreen()),
                      icon: const Icon(Icons.call_received),
                      label: Padding(
                        padding: EdgeInsets.all(14),
                        child: Text(tr('POKEA (Receive)')),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  DashboardGrid(connected: link.active),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: () => _open(context, const FilesScreen()),
                    icon: const Icon(Icons.folder_open),
                    label: Padding(
                      padding: EdgeInsets.all(14),
                      child: Text(tr('FAILI ZANGU')),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () => _open(context, const HistoryScreen()),
                    icon: const Icon(Icons.history),
                    label: Text(tr('HISTORIA')),
                  ),
                  TextButton.icon(
                    onPressed: () => _open(context, const NetworkScreen()),
                    icon: const Icon(Icons.wifi_tethering),
                    label: Text(tr('HOTSPOT / MTANDAO')),
                  ),
                  const SizedBox(height: 24),
                  TextButton(
                    onPressed: _checking ? null : () => _checkUpdate(silent: false),
                    child: Text(_checking
                        ? tr('Inaangalia sasisho...')
                        : (_version.isEmpty
                            ? tr('Angalia sasisho')
                            : tr('Toleo {0} · Angalia sasisho', [_version]))),
                  ),
                ],
              ),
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

/// Skrini ya kufungua (logo) inayoonekana wakati app inafunguka, kisha inafifia
/// na kuonyesha ukurasa mkuu. Inatumia AnimationController (hakuna Timer).
class SplashGate extends StatefulWidget {
  const SplashGate({super.key, required this.child});
  final Widget child;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> with SingleTickerProviderStateMixin {
  static const _bg = kBrand;
  late final AnimationController _c;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))
      ..addStatusListener((st) {
        if (st == AnimationStatus.completed && mounted) setState(() => _done = true);
      })
      ..forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) return widget.child;
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        IgnorePointer(
          ignoring: false,
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _c.value;
              // 0 - 0.30: logo inaingia; 0.30 - 0.80: inabaki; 0.80 - 1.0: inafifia.
              final enter = Curves.easeOutBack.transform((t / 0.30).clamp(0.0, 1.0));
              final fade = 1.0 - ((t - 0.80) / 0.20).clamp(0.0, 1.0);
              return Opacity(
                opacity: fade,
                child: Container(
                  color: _bg,
                  alignment: Alignment.center,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Opacity(
                        opacity: (t / 0.20).clamp(0.0, 1.0),
                        child: Transform.scale(
                          scale: 0.7 + 0.3 * enter,
                          child: Image.asset(
                            'assets/logo.png',
                            width: 220,
                            height: 220,
                            filterQuality: FilterQuality.high,
                            errorBuilder: (_, __, ___) => const SizedBox(width: 220, height: 220),
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      SizedBox(
                        width: 140,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: t,
                            minHeight: 4,
                            backgroundColor: const Color(0x33FFFFFF),
                            valueColor: const AlwaysStoppedAnimation(Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'screens/connection_screen.dart';
import 'screens/dashboard_grid.dart';
import 'screens/files_screen.dart';
import 'screens/history_screen.dart';
import 'screens/contacts_screen.dart';
import 'screens/home_panels.dart';
import 'screens/library_screen.dart';
import 'screens/sent_screen.dart';
import 'screens/ui.dart';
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
        scaffoldBackgroundColor: const Color(0xFFF0F4FF),
        appBarTheme: const AppBarTheme(backgroundColor: kNavy, foregroundColor: Colors.white),
        cardTheme: CardThemeData(
          color: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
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
    final link = ConnectionManager.instance;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    // Ukiwa umeunganishwa, kitufe cha Back kinaiweka app nyuma badala ya kuifunga.
    return PopScope(
      canPop: !link.active,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) LinkService.moveToBack();
      },
      child: Scaffold(
        backgroundColor: kNavy,
        body: SafeArea(
          child: Column(children: [
            _header(link, wide),
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (wide) _sidebar(),
                Expanded(
                  child: ColoredBox(
                    color: const Color(0xFFE9EFFF),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(14),
                      child: _content(link, wide),
                    ),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _header(ConnectionManager link, bool wide) => Container(
        decoration: const BoxDecoration(gradient: kHeader),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(children: [
          Image.asset('assets/logo.png', width: 48, height: 48),
          const SizedBox(width: 10),
          const Text('PENGUIN',
              style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(width: 24),
          Expanded(
            child: wide
                ? Row(children: [
                    Icon(link.active ? Icons.check_circle : Icons.circle_outlined,
                        color: link.active ? const Color(0xFF4ADE80) : Colors.white70),
                    const SizedBox(width: 8),
                    Flexible(
                        child: Text(link.stateLabel,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white))),
                  ])
                : const SizedBox(),
          ),
          PopupMenuButton<AppLang>(
            tooltip: tr('Lugha'),
            icon: const Icon(Icons.language, color: Colors.white),
            initialValue: I18n.lang.value,
            onSelected: (l) => I18n.set(l),
            itemBuilder: (_) => const [
              PopupMenuItem(value: AppLang.en, child: Text('English')),
              PopupMenuItem(value: AppLang.sw, child: Text('Kiswahili')),
            ],
          ),
        ]),
      );

  Widget _sidebar() {
    Widget item(IconData icon, String label, Widget? page) => ListTile(
          selected: page == null,
          selectedTileColor: const Color(0xFF0A7BFF),
          selectedColor: Colors.white,
          textColor: Colors.white,
          iconColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          leading: Icon(icon),
          title: Text(label),
          onTap: page == null ? null : () => _open(context, page),
        );
    return SizedBox(
      width: 220,
      child: Material(
        color: kNavy,
        child: ListView(padding: const EdgeInsets.all(10), children: [
          item(Icons.home_rounded, tr('Mwanzo'), null),
          item(kAudio.$1, tr('Sauti'), const LibraryScreen(kind: LibraryKind.audio)),
          item(kVideo.$1, 'Video', const LibraryScreen(kind: LibraryKind.video)),
          item(kApps.$1, tr('Programu'), const LibraryScreen(kind: LibraryKind.apps)),
          item(kReceived.$1, tr('Zilizopokelewa'),
              const LibraryScreen(kind: LibraryKind.received)),
          item(kSent.$1, tr('Zilizotumwa'), const SentScreen()),
          item(kContacts.$1, 'Contacts', const ContactsScreen()),
          const Divider(color: Colors.white24),
          item(Icons.swap_vert, tr('Muunganisho'), const ConnectionScreen()),
          item(Icons.history, tr('Historia'), const HistoryScreen()),
        ]),
      ),
    );
  }

  Widget _content(ConnectionManager link, bool wide) {
    const gap = SizedBox(height: 12);
    final recent = RecentPanel(key: ValueKey('${link.doneFiles}-$_visits'));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_update != null) ...[
        Card(
          child: ListTile(
            leading: const Icon(Icons.system_update),
            title: Text(tr('Toleo jipya {0} linapatikana', [_update!.version])),
            subtitle: _version.isEmpty ? null : Text(tr('Sasa una {0}', [_version])),
            trailing: FilledButton(onPressed: _startUpdate, child: Text(tr('SASISHA'))),
          ),
        ),
        gap,
      ],
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), gradient: kHeader),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Karibu!'),
                  style: const TextStyle(
                      color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold)),
              Text(tr('Hamisha faili haraka na kwa urahisi kati ya vifaa.'),
                  style: const TextStyle(color: Colors.white, fontSize: 16)),
              if (link.active)
                TextButton(
                  onPressed: () => _open(context, const ConnectionScreen()),
                  child: Text(link.stateLabel, style: const TextStyle(color: Color(0xFF86EFAC))),
                ),
            ]),
          ),
          if (wide) ...const [
            Icon(Icons.phone_android, size: 90, color: Colors.white),
            SizedBox(width: 16),
            Icon(Icons.wifi, size: 60, color: Colors.white70),
            SizedBox(width: 16),
            Icon(Icons.laptop_mac, size: 120, color: Colors.white),
          ],
        ]),
      ),
      gap,
      Row(children: [
        if (_showSend)
          Expanded(
            child: FilledButton.icon(
              onPressed: () =>
                  _open(context, link.active ? const ConnectionScreen() : const SendScreen()),
              icon: const Icon(Icons.call_made),
              label: Padding(padding: const EdgeInsets.all(14), child: Text(tr('TUMA (Send)'))),
            ),
          ),
        if (_showSend && _showReceive) const SizedBox(width: 12),
        if (_showReceive)
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF15913A)),
              onPressed: () =>
                  _open(context, link.active ? const ConnectionScreen() : const ReceiveScreen()),
              icon: const Icon(Icons.call_received),
              label:
                  Padding(padding: const EdgeInsets.all(14), child: Text(tr('POKEA (Receive)'))),
            ),
          ),
      ]),
      gap,
      DashboardGrid(connected: link.active),
      gap,
      if (wide)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Expanded(child: TransferPanel()),
          const SizedBox(width: 12),
          Expanded(child: recent),
        ])
      else ...[
        const TransferPanel(),
        gap,
        recent,
      ],
      gap,
      Wrap(alignment: WrapAlignment.center, children: [
        TextButton.icon(
            onPressed: () => _open(context, const FilesScreen()),
            icon: const Icon(Icons.folder_open),
            label: Text(tr('FAILI ZANGU'))),
        TextButton.icon(
            onPressed: () => _open(context, const HistoryScreen()),
            icon: const Icon(Icons.history),
            label: Text(tr('HISTORIA'))),
        TextButton.icon(
            onPressed: () => _open(context, const NetworkScreen()),
            icon: const Icon(Icons.wifi_tethering),
            label: Text(tr('HOTSPOT / MTANDAO'))),
        TextButton(
          onPressed: _checking ? null : () => _checkUpdate(silent: false),
          child: Text(_checking
              ? tr('Inaangalia sasisho...')
              : (_version.isEmpty
                  ? tr('Angalia sasisho')
                  : tr('Toleo {0} · Angalia sasisho', [_version]))),
        ),
      ]),
    ]);
  }

  int _visits = 0;

  Future<void> _open(BuildContext context, Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) setState(() => _visits++);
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

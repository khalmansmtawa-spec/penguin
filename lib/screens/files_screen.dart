import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../core/file_access.dart';
import '../core/file_scanner.dart';
import '../core/i18n.dart';
import '../core/protocol.dart';
import 'file_thumb.dart';
import 'file_viewer.dart';

/// FAILI ZANGU: orodha moja ya faili ZOTE za hifadhi zote za kifaa (pamoja na zilizofichwa),
/// mpya kwanza. Kila faili lina icon halisi na aina yake inaonekana kabla ya kufungua.
class FilesScreen extends StatefulWidget {
  const FilesScreen({super.key});

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  final List<ScanItem> _items = <ScanItem>[];
  final List<ScanItem> _pending = <ScanItem>[];
  FileScan? _scan;
  Timer? _timer;
  bool _scanning = false;
  bool _hasAccess = true;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _start(requestAccess: true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scan?.cancel();
    super.dispose();
  }

  Future<void> _start({bool requestAccess = false}) async {
    final gen = ++_gen;
    _scan?.cancel();
    _scan = null;
    _timer?.cancel();
    _timer = null;
    setState(() {
      _items.clear();
      _pending.clear();
      _scanning = true;
    });
    var ok = await FileAccess.hasAllFilesAccess();
    if (!ok && requestAccess) ok = await FileAccess.requestAllFilesAccess();
    if (!mounted || gen != _gen) return;
    setState(() => _hasAccess = ok);

    final roots = FileAccess.roots().map((d) => d.path).toList();
    final priority = <String>[];
    final home = Platform.isWindows ? Platform.environment['USERPROFILE'] : null;
    if (home != null && Directory(home).existsSync()) priority.add(home);

    final scan = await FileScan.start(
      roots: roots,
      priority: priority,
      onBatch: (b) {
        if (!mounted || gen != _gen) return;
        _pending.addAll(b);
        _timer ??= Timer(const Duration(milliseconds: 600), _flush);
      },
      onDone: () {
        if (!mounted || gen != _gen) return;
        _flush();
        setState(() => _scanning = false);
      },
    );
    if (!mounted || gen != _gen) {
      scan.cancel();
      return;
    }
    _scan = scan;
  }

  void _flush() {
    _timer?.cancel();
    _timer = null;
    if (!mounted || _pending.isEmpty) return;
    setState(() {
      _items.addAll(_pending);
      _pending.clear();
      _items.sort((a, b) => b.modified.compareTo(a.modified));
    });
  }

  Future<void> _grant() async {
    final ok = await FileAccess.requestAllFilesAccess();
    if (!mounted) return;
    setState(() => _hasAccess = ok);
    if (ok) _start();
  }

  String _fmt(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  void _open(ScanItem it) {
    List<String>? siblings;
    final kind = FileAccess.kindOf(it.path);
    if (kind == FileKind.image || kind == FileKind.video || kind == FileKind.audio) {
      siblings = _items.where((e) => FileAccess.kindOf(e.path) == kind).map((e) => e.path).toList();
    }
    openFileInApp(context, it.path, siblings: siblings);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('FAILI ZANGU')),
        actions: [
          IconButton(
            tooltip: tr('Onyesha upya'),
            icon: const Icon(Icons.refresh),
            onPressed: _scanning ? null : () => _start(),
          ),
        ],
        bottom: _scanning
            ? const PreferredSize(
                preferredSize: Size.fromHeight(3),
                child: LinearProgressIndicator(minHeight: 3),
              )
            : null,
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (!_hasAccess)
              Material(
                color: cs.secondaryContainer,
                child: ListTile(
                  leading: const Icon(Icons.lock_open),
                  title: Text(tr('Ruhusu ufikiaji wa faili zote ili kuona hifadhi yote ya kifaa.')),
                  trailing: FilledButton(onPressed: _grant, child: Text(tr('RUHUSU'))),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _scanning ? tr('Inatafuta... Faili {0}', [_items.length]) : tr('Faili {0}', [_items.length]),
                  style: TextStyle(color: cs.outline, fontSize: 12),
                ),
              ),
            ),
            Expanded(child: _list(cs)),
          ],
        ),
      ),
    );
  }

  Widget _list(ColorScheme cs) {
    if (_items.isEmpty) {
      if (_scanning) return const SizedBox.shrink();
      return Center(child: Text(tr('Hakuna faili zilizopatikana.'), style: TextStyle(color: cs.outline)));
    }
    return Scrollbar(
      child: ListView.builder(
        itemCount: _items.length,
        itemExtent: 72,
        itemBuilder: (context, i) {
          final it = _items[i];
          final name = FileAccess.baseName(it.path);
          return ListTile(
            key: ValueKey(it.path),
            leading: FileThumb(path: it.path, size: 48),
            title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              '${fileTypeLabel(it.path)} - ${formatBytes(it.size)} - ${_fmt(it.modified)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => _open(it),
          );
        },
      ),
    );
  }
}

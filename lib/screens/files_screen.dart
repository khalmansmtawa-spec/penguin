import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../core/file_access.dart';
import '../core/history.dart';
import '../core/i18n.dart';
import '../core/protocol.dart';
import 'file_viewer.dart';

/// Faili zangu: zilizopokelewa + kivinjari cha hifadhi yote ya kifaa. Faili lolote linaweza kufunguliwa.
class FilesScreen extends StatelessWidget {
  const FilesScreen({super.key, this.initialTab = 0});
  final int initialTab;

  Future<void> _pick(BuildContext context) async {
    final r = await FilePicker.platform.pickFiles(allowMultiple: false);
    final p = r?.files.single.path;
    if (p == null || !context.mounted) return;
    await openFileInApp(context, p);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('FAILI ZANGU')),
          actions: [
            IconButton(
              tooltip: tr('Chagua faili la kufungua'),
              icon: const Icon(Icons.file_open),
              onPressed: () => _pick(context),
            ),
          ],
          bottom: TabBar(tabs: [
            Tab(text: tr('Zilizopokelewa')),
            Tab(text: tr('Hifadhi ya kifaa')),
          ]),
        ),
        body: const SafeArea(
          child: TabBarView(children: [_ReceivedTab(), _BrowserTab()]),
        ),
      ),
    );
  }
}

class _Rec {
  _Rec(this.entry, this.path, this.exists);
  final HistoryEntry entry;
  final String? path;
  final bool exists;
}

class _ReceivedTab extends StatefulWidget {
  const _ReceivedTab();

  @override
  State<_ReceivedTab> createState() => _ReceivedTabState();
}

class _ReceivedTabState extends State<_ReceivedTab> {
  late Future<List<_Rec>> _future = _load();

  Future<List<_Rec>> _load() async {
    final all = await History.load();
    final out = <_Rec>[];
    for (final e in all) {
      if (e.outgoing || !e.ok) continue;
      final p = await FileAccess.pathFor(e);
      var exists = false;
      try {
        exists = p != null && File(p).existsSync();
      } catch (_) {}
      out.add(_Rec(e, p, exists));
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: () async {
        setState(() => _future = _load());
        await _future;
      },
      child: FutureBuilder<List<_Rec>>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final list = snap.data!;
          if (list.isEmpty) {
            return ListView(children: [
              Padding(
                padding: const EdgeInsets.all(32),
                child: Center(child: Text(tr('Bado hakuna faili zilizopokelewa.'), style: TextStyle(color: cs.outline))),
              ),
            ]);
          }
          final openable = list.where((r) => r.exists).map((r) => r.path!).toList();
          return ListView.builder(
            itemCount: list.length,
            itemBuilder: (context, i) {
              final r = list[i];
              final name = r.entry.name;
              return ListTile(
                enabled: r.exists,
                leading: Icon(iconForPath(name), color: r.exists ? cs.primary : cs.outline),
                title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(r.exists
                    ? formatBytes(r.entry.size)
                    : '${formatBytes(r.entry.size)} - ${tr('Faili halipo tena')}'),
                onTap: r.exists ? () => openFileInApp(context, r.path!, siblings: openable) : null,
              );
            },
          );
        },
      ),
    );
  }
}

class _BrowserTab extends StatefulWidget {
  const _BrowserTab();

  @override
  State<_BrowserTab> createState() => _BrowserTabState();
}

class _BrowserTabState extends State<_BrowserTab> {
  Directory? _cur; // null = orodha ya hifadhi kuu
  List<FileSystemEntity> _items = <FileSystemEntity>[];
  bool _loading = false;
  String? _error;
  bool _hasAccess = true;
  late final List<Directory> _roots = FileAccess.roots();
  late final List<Directory> _shortcuts = FileAccess.shortcuts();

  @override
  void initState() {
    super.initState();
    _checkAccess();
  }

  Future<void> _checkAccess() async {
    final ok = await FileAccess.hasAllFilesAccess();
    if (mounted) setState(() => _hasAccess = ok);
  }

  Future<void> _grant() async {
    final ok = await FileAccess.requestAllFilesAccess();
    if (!mounted) return;
    setState(() => _hasAccess = ok);
    if (ok && _cur != null) _go(_cur);
  }

  Future<void> _go(Directory? d) async {
    if (d == null) {
      setState(() {
        _cur = null;
        _items = <FileSystemEntity>[];
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await FileAccess.list(d);
      if (!mounted) return;
      setState(() {
        _cur = d;
        _items = items;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cur = d;
        _items = <FileSystemEntity>[];
        _loading = false;
        _error = tr('Imeshindwa kufungua folda hii. Hakikisha umeruhusu ufikiaji wa faili zote.');
      });
    }
  }

  void _up() {
    final c = _cur;
    if (c == null) return;
    final isRoot = _roots.any((r) => r.path == c.path) || c.parent.path == c.path;
    _go(isRoot ? null : c.parent);
  }

  Widget _tile(IconData icon, String title, String? sub, VoidCallback onTap, ColorScheme cs, {Color? color}) {
    return ListTile(
      leading: Icon(icon, color: color ?? cs.primary),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: sub == null ? null : Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: onTap,
    );
  }

  String _fmt(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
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
        if (_cur != null)
          Row(
            children: [
              IconButton(tooltip: tr('Juu'), icon: const Icon(Icons.arrow_upward), onPressed: _up),
              Expanded(
                child: Text(_cur!.path,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: cs.outline, fontSize: 12)),
              ),
              IconButton(tooltip: tr('Onyesha upya'), icon: const Icon(Icons.refresh), onPressed: () => _go(_cur)),
            ],
          ),
        Expanded(child: _content(cs)),
      ],
    );
  }

  Widget _content(ColorScheme cs) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_cur == null) {
      if (_roots.isEmpty && _shortcuts.isEmpty) {
        return Center(child: Text(tr('Haipatikani kwenye jukwaa hili.'), style: TextStyle(color: cs.outline)));
      }
      return ListView(children: [
        for (final d in _shortcuts) _tile(Icons.folder_special, FileAccess.baseName(d.path), d.path, () => _go(d), cs),
        if (_shortcuts.isNotEmpty) const Divider(),
        for (final d in _roots) _tile(Icons.storage, d.path, null, () => _go(d), cs),
      ]);
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: cs.error)),
        ),
      );
    }
    if (_items.isEmpty) {
      return Center(child: Text(tr('Folda hii haina kitu.'), style: TextStyle(color: cs.outline)));
    }
    final files = _items.where((e) => !FileAccess.isDir(e)).map((e) => e.path).toList();
    return ListView.builder(
      itemCount: _items.length,
      itemBuilder: (context, i) {
        final e = _items[i];
        final name = FileAccess.baseName(e.path);
        if (FileAccess.isDir(e)) {
          return _tile(Icons.folder, name, null, () => _go(Directory(e.path)), cs);
        }
        String sub = '';
        try {
          final st = e.statSync();
          sub = '${formatBytes(st.size)} - ${_fmt(st.modified)}';
        } catch (_) {}
        return _tile(iconForPath(name), name, sub, () => openFileInApp(context, e.path, siblings: files), cs);
      },
    );
  }
}

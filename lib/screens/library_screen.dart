import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../core/connection_manager.dart';
import '../core/file_access.dart';
import '../core/file_scanner.dart';
import '../core/i18n.dart';
import '../core/incoming.dart';
import '../core/media_util.dart';
import '../core/protocol.dart';
import '../core/video_info.dart';
import 'connection_screen.dart';
import 'file_thumb.dart';
import 'file_viewer.dart';
import 'history_screen.dart';
import 'send_screen.dart';
import 'ui.dart';

enum LibraryKind { audio, video, apps, received }

enum VideoSort { newest, oldest, nameAz, nameZa, largest, smallest, longest, shortest }

/// Maktaba ya Audio / Video / Programu / Zilizopokelewa: tafuta, chagua nyingi, tuma.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.kind});
  final LibraryKind kind;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final List<ScanItem> _items = <ScanItem>[];
  final Map<String, ScanItem> _selected = <String, ScanItem>{};
  FileScan? _scan;
  final List<ScanItem> _pending = <ScanItem>[];
  Timer? _timer;
  String? _error;

  void _flush() {
    _timer?.cancel();
    _timer = null;
    if (!mounted || _pending.isEmpty) return;
    setState(() {
      _items
        ..addAll(_pending)
        ..sort((a, b) => b.modified.compareTo(a.modified));
      _pending.clear();
    });
  }
  bool _scanning = true;
  String _query = '';
  FileKind? _type; // kichujio cha aina (zilizopokelewa tu)

  bool get _received => widget.kind == LibraryKind.received;
  bool get _video => widget.kind == LibraryKind.video;
  VideoSort _sort = VideoSort.newest;
  bool _reading = false;

  bool get _byDuration => _sort == VideoSort.longest || _sort == VideoSort.shortest;

  Map<VideoSort, String> get _sortNames => {
        VideoSort.newest: tr('Mpya kwanza'),
        VideoSort.oldest: tr('Za zamani kwanza'),
        VideoSort.nameAz: tr('Jina (A-Z)'),
        VideoSort.nameZa: tr('Jina (Z-A)'),
        VideoSort.largest: tr('Kubwa kwanza'),
        VideoSort.smallest: tr('Ndogo kwanza'),
        VideoSort.longest: tr('Ndefu kwanza'),
        VideoSort.shortest: tr('Fupi kwanza'),
      };

  int _compare(ScanItem a, ScanItem b) {
    String name(ScanItem e) => FileAccess.baseName(e.path).toLowerCase();
    // Muda usiojulikana unakaa mwisho.
    int length(ScanItem e, int unknown) {
      final ms = VideoInfo.known[e.path]?.inMilliseconds ?? 0;
      return ms == 0 ? unknown : ms;
    }

    return switch (_sort) {
      VideoSort.newest => b.modified.compareTo(a.modified),
      VideoSort.oldest => a.modified.compareTo(b.modified),
      VideoSort.nameAz => name(a).compareTo(name(b)),
      VideoSort.nameZa => name(b).compareTo(name(a)),
      VideoSort.largest => b.size.compareTo(a.size),
      VideoSort.smallest => a.size.compareTo(b.size),
      VideoSort.longest => length(b, -1).compareTo(length(a, -1)),
      VideoSort.shortest =>
        length(a, 1 << 50).compareTo(length(b, 1 << 50)),
    };
  }

  /// Kupanga kwa muda kunahitaji muda wa video zote.
  Future<void> _readDurations() async {
    if (_reading) return;
    _reading = true;
    var n = 0;
    for (final e in List<ScanItem>.of(_items)) {
      if (!mounted || !_byDuration) break;
      if (VideoInfo.known.containsKey(e.path)) continue;
      await VideoInfo.duration(e.path);
      if (mounted && ++n % 10 == 0) setState(() {});
    }
    _reading = false;
    if (mounted) setState(() {});
  }

  String get _title => switch (widget.kind) {
        LibraryKind.audio => tr('Sauti'),
        LibraryKind.video => 'Video',
        LibraryKind.apps => tr('Programu'),
        LibraryKind.received => tr('Zilizopokelewa'),
      };

  bool _wanted(String path) {
    switch (widget.kind) {
      case LibraryKind.audio:
        return FileAccess.kindOf(path) == FileKind.audio;
      case LibraryKind.video:
        return FileAccess.kindOf(path) == FileKind.video;
      case LibraryKind.apps:
        final e = FileAccess.extOf(path);
        return e == 'apk' || (Platform.isWindows && (e == 'exe' || e == 'msi'));
      case LibraryKind.received:
        return true;
    }
  }

  /// "Nyingine" ni kila kitu kisicho picha, video, sauti wala PDF.
  bool _matchesType(String path) {
    if (_type == null) return true;
    final k = FileAccess.kindOf(path);
    if (_type != FileKind.other) return k == _type;
    return k == FileKind.other || k == FileKind.text || k == FileKind.archive;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scan?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    _scan?.cancel();
    setState(() {
      _items.clear();
      _pending.clear();
      _error = null;
      _scanning = true;
    });
    try {
      var access = await FileAccess.hasAllFilesAccess();
      if (!access) access = await FileAccess.requestAllFilesAccess();
      if (!access && mounted) {
        _error = tr('Ruhusu ufikiaji wa faili zote ili kuona hifadhi yote ya kifaa.');
      }
      final roots = _received
          ? <String>[(await resolveSaveDir()).path]
          : FileAccess.roots().map((d) => d.path).toList();
      // Windows: folda ya mtumiaji kwanza (folda zinazoingiliana zingerudia faili).
      final home = Platform.environment['USERPROFILE'];
      final priority = _received
          ? <String>[]
          : Platform.isWindows
              ? <String>[if (home != null) home]
              : FileAccess.shortcuts().map((d) => d.path).toList();
      if (!mounted) return;
      final scan = await FileScan.start(
        roots: roots,
        priority: priority,
        onBatch: (b) {
          final found = b.where((e) => _wanted(e.path)).toList();
          if (!mounted || found.isEmpty) return;
          _pending.addAll(found);
          _timer ??= Timer(const Duration(milliseconds: 500), _flush);
        },
        onDone: () {
          if (!mounted) return;
          _flush();
          setState(() => _scanning = false);
          if (_byDuration) _readDurations();
        },
      );
      if (mounted) {
        _scan = scan;
      } else {
        scan.cancel();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = tr('Imeshindwa kusoma hifadhi ya kifaa.');
          _scanning = false;
        });
      }
    }
  }

  void _toggle(ScanItem it) => setState(() {
        if (_selected.remove(it.path) == null) _selected[it.path] = it;
      });

  void _push(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  void _send() {
    final link = ConnectionManager.instance;
    if (!link.active) {
      // Uchaguzi unabaki; ukishaunganisha, rudi hapa ubonyeze TUMA tena.
      _push(const SendScreen());
      return;
    }
    if (!link.canSend) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('Muunganisho huu hauruhusu kutuma kutoka kifaa hiki.'))));
      return;
    }
    link.send(_selected.values
        .map((e) => OutItem(FileAccess.baseName(e.path), e.path, e.size))
        .toList());
    setState(_selected.clear);
    _push(const ConnectionScreen());
  }

  Widget _videoCard(ScanItem it, List<ScanItem> list) => Card(
        key: ValueKey(it.path),
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _selected.isEmpty
              ? openFileInApp(context, it.path, siblings: list.map((e) => e.path).toList())
              : _toggle(it),
          onLongPress: () => _toggle(it),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(height: 140, child: VideoPoster(path: it.path)),
            Expanded(
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(FileAccess.baseName(it.path),
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                      FutureBuilder<Duration>(
                        future: VideoInfo.duration(it.path),
                        initialData: VideoInfo.known[it.path],
                        builder: (_, snap) {
                          final d = snap.data;
                          final length = d == null || d == Duration.zero ? '--:--' : fmtDuration(d);
                          return Text('$length · ${formatBytes(it.size)}',
                              style: const TextStyle(fontSize: 12));
                        },
                      ),
                    ]),
                  ),
                ),
                Checkbox(
                    value: _selected.containsKey(it.path), onChanged: (_) => _toggle(it)),
              ]),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final q = _query.toLowerCase();
    final list = _items
        .where((e) =>
            _matchesType(e.path) &&
            FileAccess.baseName(e.path).toLowerCase().contains(q))
        .toList();
    if (_video) list.sort(_compare);
    final all = list.isNotEmpty && list.every((e) => _selected.containsKey(e.path));
    final types = <FileKind?, String>{
      null: tr('Zote'),
      FileKind.image: tr('Picha'),
      FileKind.video: 'Video',
      FileKind.audio: tr('Sauti'),
      FileKind.pdf: 'PDF',
      FileKind.other: tr('Nyingine'),
    };
    return Scaffold(
      appBar: AppBar(
          title: PageTitle(
              switch (widget.kind) {
                LibraryKind.audio => kAudio,
                LibraryKind.video => kVideo,
                LibraryKind.apps => kApps,
                LibraryKind.received => kReceived,
              },
              _title),
          actions: [
        if (_video)
          PopupMenuButton<VideoSort>(
            tooltip: tr('Panga'),
            icon: const Icon(Icons.sort),
            initialValue: _sort,
            onSelected: (s) {
              setState(() => _sort = s);
              if (_byDuration) _readDurations();
            },
            itemBuilder: (_) => [
              for (final s in _sortNames.entries)
                PopupMenuItem(value: s.key, child: Text(s.value)),
            ],
          ),
        if (_received)
          IconButton(
              tooltip: tr('HISTORIA'),
              icon: const Icon(Icons.history),
              onPressed: () => _push(const HistoryScreen())),
        IconButton(
          tooltip: tr('Chagua zote'),
          icon: Icon(all ? Icons.deselect : Icons.select_all),
          onPressed: () => setState(() {
            for (final e in list) {
              if (all) {
                _selected.remove(e.path);
              } else {
                _selected[e.path] = e;
              }
            }
          }),
        ),
        IconButton(
            tooltip: tr('Onyesha upya'),
            icon: const Icon(Icons.refresh),
            onPressed: _scanning ? null : _load),
      ]),
      body: SafeArea(
        child: Column(children: [
          if (_scanning) const LinearProgressIndicator(minHeight: 3),
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: tr('Tafuta'),
                  border: const OutlineInputBorder(),
                  isDense: true),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (_received)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                for (final t in types.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                        label: Text(t.value),
                        selected: _type == t.key,
                        onSelected: (_) => setState(() => _type = t.key)),
                  ),
              ]),
            ),
          Expanded(
            child: list.isEmpty
                ? Center(child: Text(_scanning ? '' : tr('Hakuna faili zilizopatikana.')))
                : _video
                    ? GridView.builder(
                        padding: const EdgeInsets.all(12),
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 280,
                            mainAxisExtent: 224,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12),
                        itemCount: list.length,
                        itemBuilder: (context, i) => _videoCard(list[i], list),
                      )
                    : ListView.builder(
                    itemCount: list.length,
                    itemExtent: 72,
                    itemBuilder: (context, i) {
                      final it = list[i];
                      return ListTile(
                        key: ValueKey(it.path),
                        selected: _selected.containsKey(it.path),
                        leading: FileThumb(path: it.path),
                        title: Text(FileAccess.baseName(it.path),
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(formatBytes(it.size)),
                        trailing: Checkbox(
                            value: _selected.containsKey(it.path),
                            onChanged: (_) => _toggle(it)),
                        onTap: () => _selected.isEmpty
                            ? openFileInApp(context, it.path,
                                siblings: list.map((e) => e.path).toList())
                            : _toggle(it),
                        onLongPress: () => _toggle(it),
                      );
                    },
                  ),
          ),
        ]),
      ),
      bottomNavigationBar: _selected.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  onPressed: _send,
                  icon: const Icon(Icons.send),
                  label: Text(ConnectionManager.instance.active
                      ? tr('TUMA ({0})', [_selected.length])
                      : tr('UNGANISHA ili utume ({0})', [_selected.length])),
                ),
              ),
            ),
    );
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../core/file_access.dart';
import '../core/i18n.dart';
import '../core/protocol.dart';
import 'audio_player_screen.dart';
import 'video_player_screen.dart';

/// Fungua faili ndani ya app. [siblings] (hiari) ni picha nyingine za folda ileile ili kuteleza kati yake.
Future<void> openFileInApp(BuildContext context, String path, {List<String>? siblings}) async {
  if (!File(path).existsSync()) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Faili halipo tena: {0}', [path]))));
    return;
  }
  // Video na sauti zinachezwa ndani ya app kwa kicheza cha ubora wa juu (libmpv/FFmpeg).
  final kind = FileAccess.kindOf(path);
  if (kind == FileKind.video) {
    await openVideoPlayer(context, path, siblings: siblings);
    return;
  }
  if (kind == FileKind.audio) {
    await openAudioPlayer(context, path, siblings: siblings);
    return;
  }
  await Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => FileViewerScreen(path: path, siblings: siblings),
  ));
}

class FileViewerScreen extends StatefulWidget {
  const FileViewerScreen({super.key, required this.path, this.siblings});
  final String path;
  final List<String>? siblings;

  @override
  State<FileViewerScreen> createState() => _FileViewerScreenState();
}

class _FileViewerScreenState extends State<FileViewerScreen> {
  late String _path = widget.path;
  PageController? _pages;
  late List<String> _images;

  FileKind get _kind => FileAccess.kindOf(_path);

  @override
  void initState() {
    super.initState();
    _images = (widget.siblings ?? <String>[]).where((p) => FileAccess.kindOf(p) == FileKind.image).toList();
    final idx = _images.indexOf(widget.path);
    if (_kind == FileKind.image && _images.length > 1 && idx >= 0) {
      _pages = PageController(initialPage: idx);
    }
    // Aina zisizoonyeshwa ndani (PDF, video, Office, n.k.): zifungue kwa app ya mfumo moja kwa moja.
    if (_kind != FileKind.image && _kind != FileKind.text) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openExternal(auto: true));
    }
  }

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  Future<void> _openExternal({bool auto = false}) async {
    final err = await FileAccess.openExternal(_path);
    if (err != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(auto
            ? tr('Hakuna app ya kufungua faili hili. ({0})', [err])
            : tr('Imeshindwa kufungua: {0}', [err])),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(FileAccess.baseName(_path), maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: tr('Fungua kwa app nyingine'),
            icon: const Icon(Icons.open_in_new),
            onPressed: _openExternal,
          ),
        ],
      ),
      body: SafeArea(child: _body(cs)),
    );
  }

  Widget _body(ColorScheme cs) {
    switch (_kind) {
      case FileKind.image:
        if (_pages != null) {
          return PageView.builder(
            controller: _pages,
            itemCount: _images.length,
            onPageChanged: (i) => setState(() => _path = _images[i]),
            itemBuilder: (_, i) => _ImagePage(path: _images[i], onFail: _openExternal),
          );
        }
        return _ImagePage(path: _path, onFail: _openExternal);
      case FileKind.text:
        return _TextPage(path: _path);
      default:
        int size = 0;
        try {
          size = File(_path).lengthSync();
        } catch (_) {}
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_iconFor(_kind), size: 88, color: cs.primary),
                const SizedBox(height: 16),
                Text(FileAccess.baseName(_path),
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(formatBytes(size), style: TextStyle(color: cs.outline)),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _openExternal,
                  icon: const Icon(Icons.open_in_new),
                  label: Padding(padding: const EdgeInsets.all(12), child: Text(tr('FUNGUA'))),
                ),
              ],
            ),
          ),
        );
    }
  }
}

IconData _iconFor(FileKind k) {
  switch (k) {
    case FileKind.image:
      return Icons.image;
    case FileKind.text:
      return Icons.description;
    case FileKind.pdf:
      return Icons.picture_as_pdf;
    case FileKind.video:
      return Icons.movie;
    case FileKind.audio:
      return Icons.audiotrack;
    case FileKind.archive:
      return Icons.folder_zip;
    case FileKind.other:
      return Icons.insert_drive_file;
  }
}

IconData iconForPath(String path) => _iconFor(FileAccess.kindOf(path));

/// Picha kwa ubora wa juu: zoom/pan kwa vidole au gurudumu la panya, ukubwa halisi bila kupunguzwa.
class _ImagePage extends StatelessWidget {
  const _ImagePage({required this.path, required this.onFail});
  final String path;
  final Future<void> Function({bool auto}) onFail;

  @override
  Widget build(BuildContext context) {
    return InteractiveViewer(
      minScale: 0.5,
      maxScale: 10,
      child: Center(
        child: Image.file(
          File(path),
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.broken_image, size: 72),
                const SizedBox(height: 12),
                Text(tr('Picha hii haiwezi kuonyeshwa ndani ya app.'), textAlign: TextAlign.center),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => onFail(),
                  icon: const Icon(Icons.open_in_new),
                  label: Text(tr('FUNGUA')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Maandishi/code/JSON/CSV/log: yanachaguliwa (select) na kunakiliwa. Inasoma hadi MB 2 kwanza.
class _TextPage extends StatelessWidget {
  const _TextPage({required this.path});
  final String path;

  static const int _limit = 2 * 1024 * 1024;

  Future<(String, bool)> _read() async {
    final f = File(path);
    final len = await f.length();
    final truncated = len > _limit;
    final bytes = truncated
        ? await f.openRead(0, _limit).fold<List<int>>(<int>[], (a, b) => a..addAll(b))
        : await f.readAsBytes();
    return (utf8.decode(bytes, allowMalformed: true), truncated);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<(String, bool)>(
      future: _read(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(child: Text(tr('Imeshindwa kusoma faili.')));
        }
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final (text, truncated) = snap.data!;
        return Column(
          children: [
            if (truncated)
              Container(
                width: double.infinity,
                color: Theme.of(context).colorScheme.secondaryContainer,
                padding: const EdgeInsets.all(8),
                child: Text(tr('Faili ni kubwa: inaonyeshwa MB 2 za kwanza tu. Tumia "Fungua kwa app nyingine" kuona lote.')),
              ),
            Expanded(
              child: Scrollbar(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SelectableText(
                      text,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 13, height: 1.35),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

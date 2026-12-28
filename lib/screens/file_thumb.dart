import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/file_access.dart';
import '../core/i18n.dart';
import '../core/video_thumbs.dart';

class _Style {
  const _Style(this.icon, this.color, this.label, this.tag);
  final IconData icon;
  final Color color;
  final String label; // jina la aina (linaonekana kwenye maelezo)
  final String tag; // alama fupi kwenye icon (mf. PDF)
}

_Style _styleOf(String path) {
  final e = FileAccess.extOf(path);
  final tag = e.isEmpty ? '' : (e.length > 4 ? e.substring(0, 4) : e).toUpperCase();
  switch (e) {
    case 'pdf':
      return _Style(Icons.picture_as_pdf, Colors.red.shade600, 'PDF', 'PDF');
    case 'doc':
    case 'docx':
    case 'odt':
    case 'rtf':
      return _Style(Icons.description, Colors.blue.shade700, tr('Hati'), tag);
    case 'xls':
    case 'xlsx':
    case 'ods':
    case 'csv':
      return _Style(Icons.table_chart, Colors.green.shade700, tr('Jedwali'), tag);
    case 'ppt':
    case 'pptx':
    case 'odp':
      return _Style(Icons.slideshow, Colors.orange.shade800, tr('Wasilisho'), tag);
    case 'apk':
      return _Style(Icons.android, Colors.green.shade600, tr('Programu'), 'APK');
    case 'exe':
    case 'msi':
      return _Style(Icons.settings_applications, Colors.blueGrey.shade600, tr('Programu'), tag);
  }
  switch (FileAccess.kindOf(path)) {
    case FileKind.image:
      return _Style(Icons.image, Colors.teal.shade600, tr('Picha'), tag);
    case FileKind.video:
      return _Style(Icons.movie, Colors.indigo.shade600, 'Video', tag);
    case FileKind.audio:
      return _Style(Icons.audiotrack, Colors.purple.shade500, tr('Sauti'), tag);
    case FileKind.archive:
      return _Style(Icons.folder_zip, Colors.brown.shade500, tr('Mfinyazo'), tag);
    case FileKind.text:
      return _Style(Icons.article, Colors.blueGrey.shade500, tr('Maandishi'), tag);
    case FileKind.pdf:
      return _Style(Icons.picture_as_pdf, Colors.red.shade600, 'PDF', 'PDF');
    case FileKind.other:
      return _Style(Icons.insert_drive_file, Colors.grey.shade600, tr('Faili'), tag);
  }
}

/// Jina la aina ya faili (Picha, Video, Sauti, PDF, ...), linaonekana kabla ya kufungua.
String fileTypeLabel(String path) => _styleOf(path).label;

/// Icon halisi ya faili: picha inaonyesha picha yenyewe, video inaonyesha frame ya video (Android),
/// aina nyingine zinaonyesha icon yenye rangi na alama ya aina (PDF, DOCX, ZIP, ...).
class FileThumb extends StatelessWidget {
  const FileThumb({super.key, required this.path, this.size = 48});
  final String path;
  final double size;

  @override
  Widget build(BuildContext context) {
    final kind = FileAccess.kindOf(path);
    final radius = BorderRadius.circular(8);
    Widget child;
    if (kind == FileKind.image) {
      child = Image.file(
        File(path),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: (size * 3).round(),
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _tile(),
      );
    } else if (kind == FileKind.video) {
      child = _VideoThumb(path: path, size: size, fallback: _tile());
    } else {
      child = _tile();
    }
    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(borderRadius: radius, child: child),
    );
  }

  Widget _tile() {
    final s = _styleOf(path);
    return Container(
      width: size,
      height: size,
      color: s.color.withOpacity(0.14),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(s.icon, color: s.color, size: size * 0.52),
          if (s.tag.isNotEmpty)
            Positioned(
              bottom: 2,
              child: Text(s.tag,
                  style: TextStyle(fontSize: size * 0.17, fontWeight: FontWeight.bold, color: s.color)),
            ),
        ],
      ),
    );
  }
}

class _VideoThumb extends StatefulWidget {
  const _VideoThumb({required this.path, required this.size, required this.fallback});
  final String path;
  final double size;
  final Widget fallback;

  @override
  State<_VideoThumb> createState() => _VideoThumbState();
}

class _VideoThumbState extends State<_VideoThumb> {
  late Future<Uint8List?> _future = VideoThumbs.get(widget.path);

  @override
  void didUpdateWidget(covariant _VideoThumb old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _future = VideoThumbs.get(widget.path);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snap) {
        final bytes = snap.data;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (bytes != null)
              Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true)
            else
              widget.fallback,
            Center(
              child: Container(
                width: widget.size * 0.42,
                height: widget.size * 0.42,
                decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle),
                child: Icon(Icons.play_arrow, color: Colors.white, size: widget.size * 0.3),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Picha kubwa ya video kwa kadi za ukurasa wa Video.
class VideoPoster extends StatelessWidget {
  const VideoPoster({super.key, required this.path});
  final String path;

  @override
  Widget build(BuildContext context) => _VideoThumb(
        path: path,
        size: 96,
        fallback: const ColoredBox(
          color: Color(0xFF14245C),
          child: Align(
              alignment: Alignment.topCenter,
              child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Icon(Icons.movie, color: Colors.white38))),
        ),
      );
}

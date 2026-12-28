import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../core/connection_manager.dart';
import '../core/file_access.dart';
import '../core/i18n.dart';
import 'connection_screen.dart';
import 'file_viewer.dart';
import 'send_screen.dart';
import 'ui.dart';

/// Messages & Text: bandika au pokea maandishi yaliyo-share, hifadhi TXT, soma na tuma.
class TextScreen extends StatefulWidget {
  const TextScreen({super.key, this.initialText = ''});
  final String initialText;

  @override
  State<TextScreen> createState() => _TextScreenState();
}

class _TextScreenState extends State<TextScreen> {
  late final _text = TextEditingController(text: widget.initialText);
  final _title = TextEditingController();
  List<File> _saved = <File>[];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _text.dispose();
    _title.dispose();
    super.dispose();
  }

  Future<Directory> _dir() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/messages').create(recursive: true);
  }

  Future<void> _refresh() async {
    try {
      final list = (await _dir()).listSync().whereType<File>().toList()
        ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      if (mounted) setState(() => _saved = list);
    } catch (_) {}
  }

  void _say(String s) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final t = data?.text ?? '';
    if (!mounted) return;
    if (t.isEmpty) {
      _say(tr('Hakuna maandishi ya kubandika.'));
      return;
    }
    _text.text = _text.text.isEmpty ? t : '${_text.text}\n$t';
  }

  Future<File?> _save() async {
    if (_text.text.trim().isEmpty) {
      _say(tr('Andika au bandika maandishi kwanza.'));
      return null;
    }
    try {
      var name = _title.text.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ').trim();
      if (name.length > 60) name = name.substring(0, 60).trim();
      if (name.isEmpty) name = 'text';
      final dir = await _dir();
      var f = File('${dir.path}/$name.txt');
      // Usiandike juu ya faili lililopo.
      for (var i = 2; f.existsSync(); i++) {
        f = File('${dir.path}/$name ($i).txt');
      }
      await f.writeAsString(_text.text, flush: true);
      await _refresh();
      return f;
    } catch (_) {
      if (mounted) _say(tr('Imeshindwa kuhifadhi.'));
      return null;
    }
  }

  void _push(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  /// [file] null = hifadhi maandishi yaliyoandikwa kisha yatume.
  Future<void> _send([File? file]) async {
    final link = ConnectionManager.instance;
    if (!link.active) {
      _push(const SendScreen());
      return;
    }
    if (!link.canSend) {
      _say(tr('Muunganisho huu hauruhusu kutuma kutoka kifaa hiki.'));
      return;
    }
    final f = file ?? await _save();
    if (f == null || !mounted) return;
    final size = await f.length();
    link.send([OutItem(FileAccess.baseName(f.path), f.path, size)]);
    if (mounted) _push(const ConnectionScreen());
  }

  Future<void> _delete(File f) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(tr('Futa {0}?', [FileAccess.baseName(f.path)])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Ghairi'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('FUTA'))),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await f.delete();
    } catch (_) {}
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: PageTitle(kMessages, tr('Ujumbe na Maandishi'))),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(12), children: [
          TextField(
            controller: _title,
            decoration: InputDecoration(
                labelText: tr('Jina la faili (si lazima)'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _text,
            minLines: 6,
            maxLines: 12,
            decoration: InputDecoration(
                hintText: tr('Andika au bandika maandishi hapa'),
                border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
                onPressed: _paste, icon: const Icon(Icons.paste), label: Text(tr('BANDIKA'))),
            OutlinedButton.icon(
                onPressed: () async {
                  if (await _save() != null && mounted) _say(tr('Imehifadhiwa.'));
                },
                icon: const Icon(Icons.save),
                label: Text(tr('HIFADHI TXT'))),
            FilledButton.icon(
                onPressed: () => _send(), icon: const Icon(Icons.send), label: Text(tr('TUMA'))),
          ]),
          const Divider(height: 32),
          for (final f in _saved)
            ListTile(
              leading: const Icon(Icons.article),
              title: Text(FileAccess.baseName(f.path)),
              onTap: () => openFileInApp(context, f.path),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                    tooltip: tr('TUMA'), icon: const Icon(Icons.send), onPressed: () => _send(f)),
                IconButton(
                    tooltip: tr('FUTA'),
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _delete(f)),
              ]),
            ),
        ]),
      ),
    );
  }
}

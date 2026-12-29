import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/connection_manager.dart';
import '../core/contacts_export.dart';
import '../core/file_access.dart';
import '../core/i18n.dart';
import 'connection_screen.dart';
import 'file_viewer.dart';
import 'send_screen.dart';
import 'ui.dart';

/// Contacts: chagua, tengeneza TXT/CSV/VCF, tuma; na ingiza VCF.
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  static const _ch = MethodChannel('penguin/files');
  List<PgContact> _all = <PgContact>[];
  final Set<PgContact> _selected = <PgContact>{};
  String _query = '';
  String _format = 'vcf';
  String? _message;
  bool _loading = Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) {
      _load();
    } else {
      _message = tr('Contacts zinachaguliwa kwenye simu ya Android. Hapa unaweza kufungua faili la VCF.');
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      if (!(await Permission.contacts.request()).isGranted) {
        _message = tr('Ruhusa ya contacts imekataliwa.');
      } else {
        final raw = await _ch.invokeListMethod<Map>('readContacts') ?? <Map>[];
        _all = raw
            .map((m) => PgContact(m['name'].toString(), List<String>.from(m['phones'] as List)))
            .toList();
        _selected.clear();
        if (_all.isEmpty) _message = tr('Hakuna contacts zilizopatikana.');
      }
    } catch (_) {
      _message = tr('Imeshindwa kusoma contacts.');
    }
    if (mounted) setState(() => _loading = false);
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  void _push(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  Future<File?> _create() async {
    try {
      final list = _all.where(_selected.contains).toList();
      final text = switch (_format) {
        'txt' => contactsTxt(list),
        'csv' => contactsCsv(list),
        _ => contactsVcf(list),
      };
      final dir = await getApplicationSupportDirectory();
      await dir.create(recursive: true);
      _removeOld(dir);
      final f = File('${dir.path}/contacts_${DateTime.now().millisecondsSinceEpoch}.$_format');
      return await f.writeAsString(text, flush: true);
    } catch (_) {
      if (mounted) _say(tr('Imeshindwa kutengeneza hati.'));
      return null;
    }
  }

  /// Futa hati za contacts zenye zaidi ya siku moja.
  void _removeOld(Directory dir) {
    final limit = DateTime.now().subtract(const Duration(days: 1));
    for (final e in dir.listSync().whereType<File>()) {
      try {
        if (FileAccess.baseName(e.path).startsWith('contacts_') &&
            e.lastModifiedSync().isBefore(limit)) {
          e.deleteSync();
        }
      } catch (_) {}
    }
  }

  Future<void> _preview() async {
    final f = await _create();
    if (f != null && mounted) await openFileInApp(context, f.path);
  }

  Future<void> _send() async {
    final link = ConnectionManager.instance;
    if (!link.active) {
      _push(const SendScreen());
      return;
    }
    if (!link.canSend) {
      _say(tr('Muunganisho huu hauruhusu kutuma kutoka kifaa hiki.'));
      return;
    }
    final f = await _create();
    if (f == null || !mounted) return;
    link.send([OutItem(FileAccess.baseName(f.path), f.path, await f.length())]);
    if (mounted) _push(const ConnectionScreen());
  }

  Future<void> _import() async {
    final picked = await FilePicker.platform
        .pickFiles(type: FileType.custom, allowedExtensions: ['vcf']);
    final path = picked?.files.single.path;
    if (path == null) return;
    // App ya Contacts ya mfumo ndiyo inaingiza, kwa idhini ya mtumiaji.
    final err = await FileAccess.openExternal(path);
    if (err != null && mounted) _say(tr('Hakuna app ya kufungua VCF.'));
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.toLowerCase();
    final list = _all
        .where((c) => c.name.toLowerCase().contains(q) || c.phones.any((p) => p.contains(q)))
        .toList();
    final all = list.isNotEmpty && list.every(_selected.contains);
    return Scaffold(
      appBar: AppBar(title: PageTitle(kContacts, 'Contacts'), actions: [
        IconButton(
            tooltip: tr('Ingiza VCF'),
            icon: const Icon(Icons.file_open),
            onPressed: _import),
        if (Platform.isAndroid) ...[
          IconButton(
            tooltip: tr('Chagua zote'),
            icon: Icon(all ? Icons.deselect : Icons.select_all),
            onPressed: () => setState(
                () => all ? _selected.removeAll(list) : _selected.addAll(list)),
          ),
          IconButton(
              tooltip: tr('Onyesha upya'),
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : _load),
        ],
      ]),
      body: SafeArea(
        child: Column(children: [
          if (_loading) const LinearProgressIndicator(),
          if (_message != null)
            Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_message!, textAlign: TextAlign.center)),
          if (_all.isNotEmpty)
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
          Expanded(
            child: ListView.builder(
              itemCount: list.length,
              itemBuilder: (_, i) {
                final c = list[i];
                return CheckboxListTile(
                  value: _selected.contains(c),
                  title: Text(c.name),
                  subtitle: Text(c.phones.join(', ')),
                  onChanged: (v) => setState(
                      () => v == true ? _selected.add(c) : _selected.remove(c)),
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
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'txt', label: Text('TXT')),
                      ButtonSegment(value: 'csv', label: Text('CSV')),
                      ButtonSegment(value: 'vcf', label: Text('VCF')),
                    ],
                    selected: {_format},
                    onSelectionChanged: (s) => setState(() => _format = s.first),
                  ),
                  const SizedBox(height: 8),
                  Row(children: [
                    OutlinedButton(onPressed: _preview, child: Text(tr('FUNGUA'))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: _send,
                        child: Text(tr('TUMA CONTACTS ({0})', [_selected.length])),
                      ),
                    ),
                  ]),
                ]),
              ),
            ),
    );
  }
}

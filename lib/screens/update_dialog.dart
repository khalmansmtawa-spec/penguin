import 'dart:io';

import 'package:flutter/material.dart';

import '../core/updater.dart';

/// Dirisha la kupakua na kusakinisha toleo jipya.
class UpdateDialog extends StatefulWidget {
  const UpdateDialog({super.key, required this.info});
  final UpdateInfo info;

  static Future<void> show(BuildContext context, UpdateInfo info) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => UpdateDialog(info: info),
    );
  }

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  double? _progress;
  bool _busy = true;
  String? _error;
  String? _note;
  File? _file;
  bool _installing = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _error = null;
      _note = null;
    });
    try {
      _file ??= await Updater.download(widget.info, (got, total) {
        if (mounted && total > 0) setState(() => _progress = got / total);
      });
      if (mounted) setState(() => _installing = true);
      final r = await Updater.install(_file!);
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (r == 'need_permission') {
          _note = 'Ruhusu PENGUIN kusakinisha programu (Install unknown apps) '
              'kwenye settings zilizofunguliwa, kisha rudi hapa na ubonyeze JARIBU TENA.';
        } else if (r == 'started') {
          _note = 'Fuata dirisha la kusakinisha la Android.';
        } else {
          _error = 'Usasishaji hauungwi mkono kwenye jukwaa hili.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Imeshindwa kusasisha: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final retry = !_busy && (_error != null || (_note?.contains('JARIBU TENA') ?? false));
    return AlertDialog(
      title: Text('PENGUIN ${widget.info.version}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_busy) ...[
            LinearProgressIndicator(value: _progress),
            const SizedBox(height: 12),
            Text(_installing
                ? 'Inasakinisha... PENGUIN itafungwa, kubali ruhusa ya Administrator (Yes) '
                    'inapoombwa, kisha itafunguka yenyewe.'
                : _progress == null
                    ? 'Inaanza kupakua...'
                    : 'Inapakua ${(_progress! * 100).toStringAsFixed(0)}%'),
          ],
          if (_note != null) Text(_note!),
          if (_error != null) Text(_error!, style: TextStyle(color: cs.error)),
        ],
      ),
      actions: [
        if (!_busy)
          TextButton(
              onPressed: () => Navigator.of(context).pop(), child: const Text('FUNGA')),
        if (retry) FilledButton(onPressed: _run, child: const Text('JARIBU TENA')),
      ],
    );
  }
}

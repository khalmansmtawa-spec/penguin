import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';

import 'media_util.dart';

/// Picha ndogo (frame) ya video, inachukuliwa na Android (MediaMetadataRetriever).
/// Ina cache na inapunguza kazi (maombi 3 kwa wakati mmoja) ili orodha ndefu isigande.
class VideoThumbs {
  static const MethodChannel _ch = MethodChannel('penguin/files');
  static final Map<String, Uint8List?> _cache = <String, Uint8List?>{};
  static int _active = 0;
  static final List<Completer<void>> _waiters = <Completer<void>>[];

  static Future<Uint8List?> get(String path) async {
    if (_cache.containsKey(path)) return _cache[path];
    await _acquire();
    try {
      if (_cache.containsKey(path)) return _cache[path];
      final b = Platform.isAndroid
          ? await _ch.invokeMethod<Uint8List>(
              'videoThumb', <String, Object>{'path': path, 'size': 480})
          : await _desktop(path);
      _put(path, b);
      return b;
    } catch (_) {
      _put(path, null);
      return null;
    } finally {
      _release();
    }
  }

  static Future<void> _serial = Future<void>.value();
  static Player? _player;
  // ignore: unused_field
  static VideoController? _controller;

  /// Windows: picha moja moja kwa kutumia mpv, kisha inahifadhiwa kwenye temp.
  static Future<Uint8List?> _desktop(String path) async {
    final st = await File(path).stat();
    final key = md5.convert('$path|${st.size}|${st.modified}'.codeUnits);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}pg_thumb_$key.jpg');
    if (await file.exists()) return file.readAsBytes();
    final job = _serial.then((_) => _grab(path));
    _serial = job.then((_) {}, onError: (_) {});
    final b = await job;
    if (b != null) await file.writeAsBytes(b);
    return b;
  }

  static Future<Uint8List?> _grab(String path) async {
    var p = _player;
    if (p == null) {
      p = _player = Player();
      _controller = VideoController(p);
      await p.setVolume(0);
      await setMpv(p, 'start', '15%'); // ruka mwanzo mweusi
      await setMpv(p, 'aid', 'no');
    }
    try {
      await p.open(Media(path), play: false);
      for (var i = 0; i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        if ((p.state.width ?? 0) == 0) continue;
        final b = await p.screenshot(format: 'image/jpeg');
        if (b != null) return b;
      }
      return null;
    } finally {
      await p.stop();
    }
  }

  static void _put(String path, Uint8List? b) {
    if (_cache.length > 400) _cache.remove(_cache.keys.first);
    _cache[path] = b;
  }

  static Future<void> _acquire() async {
    if (_active < 3) {
      _active++;
      return;
    }
    final c = Completer<void>();
    _waiters.add(c);
    await c.future;
  }

  static void _release() {
    if (_waiters.isNotEmpty) {
      _waiters.removeAt(0).complete();
    } else {
      _active--;
    }
  }
}

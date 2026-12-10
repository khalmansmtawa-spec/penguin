import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Picha ndogo (frame) ya video, inachukuliwa na Android (MediaMetadataRetriever).
/// Ina cache na inapunguza kazi (maombi 3 kwa wakati mmoja) ili orodha ndefu isigande.
class VideoThumbs {
  static const MethodChannel _ch = MethodChannel('penguin/files');
  static final Map<String, Uint8List?> _cache = <String, Uint8List?>{};
  static int _active = 0;
  static final List<Completer<void>> _waiters = <Completer<void>>[];

  static Future<Uint8List?> get(String path) async {
    if (!Platform.isAndroid) return null;
    if (_cache.containsKey(path)) return _cache[path];
    await _acquire();
    try {
      if (_cache.containsKey(path)) return _cache[path];
      final b = await _ch.invokeMethod<Uint8List>('videoThumb', <String, Object>{'path': path, 'size': 192});
      _put(path, b);
      return b;
    } catch (_) {
      _put(path, null);
      return null;
    } finally {
      _release();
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

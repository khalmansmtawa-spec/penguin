import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

/// Muda wa video. Android: MediaMetadataRetriever; Windows: media_kit (bila kucheza).
/// Inasoma faili moja kwa wakati ili orodha ndefu isigande; matokeo yanahifadhiwa.
class VideoInfo {
  static const MethodChannel _ch = MethodChannel('penguin/files');

  /// Duration.zero = haikuweza kusomwa.
  static final Map<String, Duration> known = <String, Duration>{};
  static final Map<String, Future<Duration>> _pending = <String, Future<Duration>>{};
  static Future<void> _queue = Future<void>.value();

  static Future<Duration> duration(String path) {
    final k = known[path];
    if (k != null) return Future<Duration>.value(k);
    return _pending.putIfAbsent(path, () {
      final done = Completer<Duration>();
      _queue = _queue.then((_) async {
        final d = await _read(path);
        known[path] = d;
        _pending.remove(path);
        done.complete(d);
      });
      return done.future;
    });
  }

  static Future<Duration> _read(String path) async {
    try {
      if (Platform.isAndroid) {
        final ms = await _ch.invokeMethod<int>('videoDuration', <String, Object>{'path': path});
        return Duration(milliseconds: ms ?? 0);
      }
      final player = Player();
      try {
        final first = player.stream.duration.firstWhere((d) => d > Duration.zero);
        // Ikiisha muda kabla ya open() kurudi, kosa lisibaki bila mshikaji.
        final result = first.timeout(const Duration(seconds: 4), onTimeout: () => Duration.zero);
        await player.open(Media(path), play: false);
        return await result;
      } finally {
        await player.dispose();
      }
    } catch (_) {
      return Duration.zero;
    }
  }
}

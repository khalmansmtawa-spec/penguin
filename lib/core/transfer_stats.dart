/// Kasi ya uhamishaji kwa dirisha la sekunde 3. Dart safi ili ijaribiwe kirahisi.
class SpeedMeter {
  static const int _windowMs = 3000;
  final List<List<int>> _s = <List<int>>[]; // [muda ms, jumla ya baiti]

  void reset() => _s.clear();

  /// [total] ni jumla ya baiti zilizopita hadi sasa (inaongezeka tu).
  void add(int total, [int? nowMs]) {
    final t = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    _s.add(<int>[t, total]);
    while (_s.length > 2 && t - _s[1][0] >= _windowMs) {
      _s.removeAt(0);
    }
  }

  /// Baiti kwa sekunde; 0 kama bado hakuna data ya kutosha.
  double get bytesPerSecond {
    if (_s.length < 2) return 0;
    final ms = _s.last[0] - _s.first[0];
    if (ms < 200) return 0;
    return (_s.last[1] - _s.first[1]) * 1000 / ms;
  }
}

String formatSpeed(double bps) => '${(bps / 1024 / 1024).toStringAsFixed(1)} MB/s';

/// "45s", "3m 05s", "1h 02m".
String formatDuration(int seconds) {
  String two(int n) => n.toString().padLeft(2, '0');
  if (seconds < 60) return '${seconds}s';
  if (seconds < 3600) return '${seconds ~/ 60}m ${two(seconds % 60)}s';
  return '${seconds ~/ 3600}h ${two((seconds % 3600) ~/ 60)}m';
}

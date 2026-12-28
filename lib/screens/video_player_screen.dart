import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/brand.dart';
import '../core/file_access.dart';
import '../core/i18n.dart';
import '../core/media_util.dart';
import '../core/player_prefs.dart';

const Color _accent = kBrandOnDark;

Future<void> openVideoPlayer(BuildContext context, String path, {List<String>? siblings}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => VideoPlayerScreen(path: path, siblings: siblings),
  ));
}

/// Kicheza video cha ndani ya app (injini ya libmpv/FFmpeg): decoding ya hardware, scaling ya GPU ya ubora wa juu,
/// manukuu, nyimbo za sauti, kasi, orodha ya video za folda, na kukumbuka ulipoishia.
class VideoPlayerScreen extends StatefulWidget {
  const VideoPlayerScreen({super.key, required this.path, this.siblings});
  final String path;
  final List<String>? siblings;

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  late final Player player = Player(configuration: const PlayerConfiguration(title: 'PENGUIN'));
  late final VideoController controller = VideoController(player);

  late final List<String> list;
  int index = 0;
  String? error;
  bool hq = Platform.isWindows;

  final List<StreamSubscription<dynamic>> _subs = <StreamSubscription<dynamic>>[];
  DateTime _lastSave = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    list = mediaPlaylist(widget.path, widget.siblings, FileKind.video);
    final i = list.indexOf(widget.path);
    index = i < 0 ? 0 : i;
    _init();
  }

  Future<void> _init() async {
    hq = await PlayerPrefs.get<bool>('videoHq', Platform.isWindows);
    await setMpv(player, 'sub-auto', 'fuzzy');
    await setMpv(player, 'audio-normalize-downmix', 'yes');
    await applyQuality();
    final vol = await PlayerPrefs.get<double>('volume', 100.0);
    await player.setVolume(vol);

    _subs.add(player.stream.playlist.listen((pl) {
      if (!mounted) return;
      if (pl.index >= 0 && pl.index < list.length && pl.index != index) {
        setState(() {
          index = pl.index;
          error = null;
        });
      }
    }));
    _subs.add(player.stream.position.listen((_) {
      if (DateTime.now().difference(_lastSave) > const Duration(seconds: 5)) saveNow();
    }));
    _subs.add(player.stream.error.listen((e) {
      if (e.isNotEmpty && mounted) setState(() => error = e);
    }));

    final medias = list.map((p) => Media(p)).toList();
    final startMs = await PlayerPrefs.positionMs(list[index]);
    if (!mounted) return;
    await player.open(Playlist(medias, index: index), play: true);
    if (startMs > 0) {
      try {
        await player.stream.duration.firstWhere((d) => d > Duration.zero).timeout(const Duration(seconds: 8));
        await player.seek(Duration(milliseconds: startMs));
      } catch (_) {}
    }
  }

  /// Ubora wa picha: juu = scaling ya EWA (lanczos) + deband; kawaida = nyepesi kwa betri.
  Future<void> applyQuality() async {
    if (hq) {
      await setMpv(player, 'scale', 'ewa_lanczossharp');
      await setMpv(player, 'cscale', 'spline36');
      await setMpv(player, 'dscale', 'mitchell');
      await setMpv(player, 'correct-downscaling', 'yes');
      await setMpv(player, 'sigmoid-upscaling', 'yes');
      await setMpv(player, 'deband', 'yes');
    } else {
      await setMpv(player, 'scale', 'bilinear');
      await setMpv(player, 'cscale', 'bilinear');
      await setMpv(player, 'dscale', 'bilinear');
      await setMpv(player, 'correct-downscaling', 'no');
      await setMpv(player, 'sigmoid-upscaling', 'no');
      await setMpv(player, 'deband', 'no');
    }
  }

  /// Hifadhi mahali video ilipofikia (hakihifadhiwi kikiwa mwanzoni au mwishoni).
  void saveNow() {
    _lastSave = DateTime.now();
    final d = player.state.duration;
    final p = player.state.position;
    if (d.inMilliseconds <= 0 || index < 0 || index >= list.length) return;
    final nearEnd = p.inMilliseconds > d.inMilliseconds - 10000;
    PlayerPrefs.setPositionMs(list[index], (p.inSeconds < 5 || nearEnd) ? 0 : p.inMilliseconds);
  }

  @override
  void dispose() {
    saveNow();
    PlayerPrefs.flush();
    for (final s in _subs) {
      s.cancel();
    }
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Video(
        controller: controller,
        fill: Colors.black,
        filterQuality: FilterQuality.high,
        controls: (state) => _VideoControls(host: this, state: state),
      ),
    );
  }
}

class _VideoControls extends StatefulWidget {
  const _VideoControls({required this.host, required this.state});
  final _VideoPlayerScreenState host;
  final VideoState state;

  @override
  State<_VideoControls> createState() => _VideoControlsState();
}

class _VideoControlsState extends State<_VideoControls> {
  static const List<double> _speeds = <double>[0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0];

  final FocusNode _focus = FocusNode();
  final List<StreamSubscription<dynamic>> _subs = <StreamSubscription<dynamic>>[];

  Player get _p => widget.host.player;
  int get _safeIdx {
    final n = widget.host.list.length;
    if (_idx < 0) return 0;
    return _idx >= n ? n - 1 : _idx;
  }

  bool get _desktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  bool _visible = true;
  Timer? _hideTimer;
  bool _playing = false;
  bool _buffering = false;
  bool _completed = false;
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;
  double _volume = 100;
  double _preMute = 100;
  double _rate = 1;
  int _idx = 0;
  double? _drag;
  String? _hint;
  Timer? _hintTimer;
  Offset _tapPos = Offset.zero;

  // Ishara za kuteleza (simu)
  Duration _swipeBase = Duration.zero;
  double _swipeDx = 0;
  double _volBase = 100;
  double _volDy = 0;
  bool _volSide = false;

  @override
  void initState() {
    super.initState();
    final s = _p.state;
    _playing = s.playing;
    _buffering = s.buffering;
    _completed = s.completed;
    _pos = s.position;
    _dur = s.duration;
    _volume = s.volume;
    _rate = s.rate;
    _idx = s.playlist.index;

    _subs.add(_p.stream.playing.listen((v) {
      if (!mounted) return;
      setState(() => _playing = v);
      if (v) {
        _scheduleHide();
      } else {
        _hideTimer?.cancel();
        if (!_visible) setState(() => _visible = true);
      }
    }));
    _subs.add(_p.stream.buffering.listen((v) {
      if (mounted) setState(() => _buffering = v);
    }));
    _subs.add(_p.stream.completed.listen((v) {
      if (mounted) setState(() => _completed = v);
    }));
    _subs.add(_p.stream.position.listen((v) {
      if (!mounted) return;
      if (_visible && _drag == null) {
        setState(() => _pos = v);
      } else {
        _pos = v;
      }
    }));
    _subs.add(_p.stream.duration.listen((v) {
      if (mounted) setState(() => _dur = v);
    }));
    _subs.add(_p.stream.volume.listen((v) {
      if (mounted) setState(() => _volume = v);
    }));
    _subs.add(_p.stream.rate.listen((v) {
      if (mounted) setState(() => _rate = v);
    }));
    _subs.add(_p.stream.playlist.listen((v) {
      if (mounted) setState(() => _idx = v.index);
    }));
    _scheduleHide();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _hintTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _focus.dispose();
    super.dispose();
  }

  // ---------- onyesho la vidhibiti ----------

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _playing && _drag == null) setState(() => _visible = false);
    });
  }

  void _show() {
    if (!_visible) setState(() => _visible = true);
    _scheduleHide();
  }

  void _flash(String text) {
    _hintTimer?.cancel();
    setState(() => _hint = text);
    _hintTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _hint = null);
    });
  }

  // ---------- vitendo ----------

  void _togglePlay() {
    if (_completed) {
      _p.seek(Duration.zero);
      _p.play();
    } else {
      _p.playOrPause();
    }
  }

  void _seekBy(int seconds) {
    var t = _pos + Duration(seconds: seconds);
    if (t < Duration.zero) t = Duration.zero;
    if (_dur > Duration.zero && t > _dur) t = _dur;
    _p.seek(t);
    _flash(seconds > 0 ? '+${seconds}s' : '${seconds}s');
  }

  void _setVolume(double v) {
    final nv = v.clamp(0.0, 100.0).toDouble();
    _p.setVolume(nv);
    PlayerPrefs.set('volume', nv);
    _flash(tr('Sauti {0}%', [nv.round()]));
  }

  void _toggleMute() {
    if (_volume > 0) {
      _preMute = _volume;
      _setVolume(0);
    } else {
      _setVolume(_preMute > 0 ? _preMute : 100);
    }
  }

  void _setRate(double r) {
    _p.setRate(r);
    _flash(tr('Kasi {0}x', [r]));
  }

  void _stepRate(int dir) {
    var i = 0;
    var best = 999.0;
    for (var k = 0; k < _speeds.length; k++) {
      final d = (_speeds[k] - _rate).abs();
      if (d < best) {
        best = d;
        i = k;
      }
    }
    i = (i + dir).clamp(0, _speeds.length - 1).toInt();
    _setRate(_speeds[i]);
  }

  void _next() {
    widget.host.saveNow();
    _p.next();
  }

  void _prev() {
    widget.host.saveNow();
    if (_pos > const Duration(seconds: 4) || widget.host.list.length < 2) {
      _p.seek(Duration.zero);
    } else {
      _p.previous();
    }
  }

  void _back() {
    if (isFullscreen(context)) {
      toggleFullscreen(context);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  // ---------- kibodi (Windows) ----------

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.keyK) {
      if (e is KeyRepeatEvent) return KeyEventResult.handled;
      _togglePlay();
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _seekBy(shift ? 30 : 5);
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _seekBy(shift ? -30 : -5);
    } else if (k == LogicalKeyboardKey.keyL) {
      _seekBy(10);
    } else if (k == LogicalKeyboardKey.keyJ) {
      _seekBy(-10);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _setVolume(_volume + 5);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _setVolume(_volume - 5);
    } else if (k == LogicalKeyboardKey.keyM) {
      _toggleMute();
    } else if (k == LogicalKeyboardKey.keyF || k == LogicalKeyboardKey.f11) {
      if (e is KeyRepeatEvent) return KeyEventResult.handled;
      toggleFullscreen(context);
    } else if (k == LogicalKeyboardKey.escape) {
      if (e is KeyRepeatEvent) return KeyEventResult.handled;
      _back();
    } else if (k == LogicalKeyboardKey.keyN) {
      _next();
    } else if (k == LogicalKeyboardKey.keyP) {
      _prev();
    } else if (k == LogicalKeyboardKey.bracketRight) {
      _stepRate(1);
    } else if (k == LogicalKeyboardKey.bracketLeft) {
      _stepRate(-1);
    } else {
      return KeyEventResult.ignored;
    }
    _show();
    return KeyEventResult.handled;
  }

  // ---------- ishara za mguso ----------

  void _onTap() {
    if (_desktop) {
      _togglePlay();
      _show();
    } else {
      setState(() => _visible = !_visible);
      if (_visible) _scheduleHide();
    }
  }

  void _onDoubleTap() {
    if (_desktop) {
      toggleFullscreen(context);
      return;
    }
    final w = MediaQuery.of(context).size.width;
    if (_tapPos.dx < w * 0.35) {
      _seekBy(-10);
    } else if (_tapPos.dx > w * 0.65) {
      _seekBy(10);
    } else {
      _togglePlay();
    }
  }

  // ---------- menyu ----------

  Future<void> _sheet(Widget Function(BuildContext ctx) builder) async {
    _hideTimer?.cancel();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(child: builder(ctx)),
    );
    if (mounted) _scheduleHide();
  }

  String _trackLabel(String id, String? title, String? language) {
    final parts = <String>[];
    if (title != null && title.isNotEmpty) parts.add(title);
    if (language != null && language.isNotEmpty) parts.add(language.toUpperCase());
    return parts.isEmpty ? tr('Njia {0}', [id]) : parts.join(' · ');
  }

  void _speedSheet() {
    _sheet((ctx) => Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('Kasi ya kucheza'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in _speeds)
                    ChoiceChip(
                      label: Text('${s}x'),
                      selected: (s - _rate).abs() < 0.01,
                      onSelected: (_) {
                        _setRate(s);
                        Navigator.pop(ctx);
                      },
                    ),
                ],
              ),
            ],
          ),
        ));
  }

  void _audioSheet() {
    final tracks = _p.state.tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final cur = _p.state.track.audio.id;
    _sheet((ctx) => ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(tr('Sauti (lugha)'), style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            if (tracks.isEmpty) ListTile(title: Text(tr('Hakuna sauti mbadala kwenye video hii.'))),
            for (final t in tracks)
              ListTile(
                leading: Icon(t.id == cur ? Icons.radio_button_checked : Icons.radio_button_off),
                title: Text(_trackLabel(t.id, t.title, t.language)),
                onTap: () {
                  _p.setAudioTrack(t);
                  Navigator.pop(ctx);
                },
              ),
          ],
        ));
  }

  Future<void> _loadSubtitleFile() async {
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.any);
      final path = (r == null || r.files.isEmpty) ? null : r.files.first.path;
      if (path == null) return;
      await _p.setSubtitleTrack(SubtitleTrack.uri(path, title: FileAccess.baseName(path)));
    } catch (_) {}
  }

  void _subtitleSheet() {
    final tracks = _p.state.tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final cur = _p.state.track.subtitle.id;
    _sheet((ctx) => ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(tr('Manukuu'), style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            ListTile(
              leading: Icon(cur == 'no' ? Icons.radio_button_checked : Icons.radio_button_off),
              title: Text(tr('Zima manukuu')),
              onTap: () {
                _p.setSubtitleTrack(SubtitleTrack.no());
                Navigator.pop(ctx);
              },
            ),
            ListTile(
              leading: Icon(cur == 'auto' ? Icons.radio_button_checked : Icons.radio_button_off),
              title: Text(tr('Otomatiki')),
              onTap: () {
                _p.setSubtitleTrack(SubtitleTrack.auto());
                Navigator.pop(ctx);
              },
            ),
            for (final t in tracks)
              ListTile(
                leading: Icon(t.id == cur ? Icons.radio_button_checked : Icons.radio_button_off),
                title: Text(_trackLabel(t.id, t.title, t.language)),
                onTap: () {
                  _p.setSubtitleTrack(t);
                  Navigator.pop(ctx);
                },
              ),
            ListTile(
              leading: const Icon(Icons.upload_file),
              title: Text(tr('Pakia faili la manukuu...')),
              onTap: () {
                Navigator.pop(ctx);
                _loadSubtitleFile();
              },
            ),
          ],
        ));
  }

  void _moreSheet() {
    final w = _p.state.width;
    final h = _p.state.height;
    _sheet((ctx) => StatefulBuilder(
          builder: (ctx, setSheet) => ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(tr('Zaidi'), style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: (w != null && h != null && w > 0 && h > 0) ? Text(tr('Ukubwa: {0} x {1}', [w, h])) : null,
              ),
              SwitchListTile(
                value: widget.host.hq,
                title: Text(tr('Ubora wa juu wa picha (GPU)')),
                subtitle: Text(tr('Picha kali zaidi; inatumia nguvu zaidi ya betri/GPU.')),
                onChanged: (v) async {
                  setSheet(() => widget.host.hq = v);
                  await PlayerPrefs.set('videoHq', v);
                  await widget.host.applyQuality();
                },
              ),
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: Text(tr('Fungua kwa app nyingine')),
                onTap: () {
                  Navigator.pop(ctx);
                  FileAccess.openExternal(widget.host.list[_safeIdx]);
                },
              ),
            ],
          ),
        ));
  }

  // ---------- UI ----------

  Widget _iconBtn(IconData icon, VoidCallback onTap, {String? tooltip, double size = 26}) {
    return IconButton(
      tooltip: tooltip,
      onPressed: () {
        onTap();
        _scheduleHide();
      },
      icon: Icon(icon, color: Colors.white, size: size),
    );
  }

  Widget _seekBar() {
    final maxMs = _dur.inMilliseconds > 0 ? _dur.inMilliseconds.toDouble() : 1.0;
    final cur = (_drag ?? _pos.inMilliseconds.toDouble()).clamp(0.0, maxMs).toDouble();
    return Row(
      children: [
        const SizedBox(width: 12),
        SizedBox(
          width: 52,
          child: Text(fmtDuration(Duration(milliseconds: cur.round())),
              style: const TextStyle(color: Colors.white, fontSize: 12)),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              activeTrackColor: _accent,
              inactiveTrackColor: Colors.white24,
              thumbColor: _accent,
              overlayColor: const Color(0x336EA8FF),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
            ),
            child: Slider(
              value: cur,
              min: 0,
              max: maxMs,
              onChangeStart: (_) => _hideTimer?.cancel(),
              onChanged: (v) => setState(() => _drag = v),
              onChangeEnd: (v) {
                _p.seek(Duration(milliseconds: v.round()));
                setState(() {
                  _pos = Duration(milliseconds: v.round());
                  _drag = null;
                });
                _scheduleHide();
              },
            ),
          ),
        ),
        SizedBox(
          width: 52,
          child: Text(fmtDuration(_dur),
              textAlign: TextAlign.end, style: const TextStyle(color: Colors.white, fontSize: 12)),
        ),
        const SizedBox(width: 12),
      ],
    );
  }

  Widget _rateChip() {
    return TextButton(
      onPressed: () {
        _speedSheet();
      },
      child: Text('${_rate}x', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
    );
  }

  Widget _overlay() {
    final host = widget.host;
    final multi = host.list.length > 1;
    final safeIdx = _safeIdx;
    final fs = isFullscreen(context);

    final top = Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xCC000000), Color(0x00000000)],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Row(
            children: [
              _iconBtn(Icons.arrow_back, _back, tooltip: tr('Rudi')),
              Expanded(
                child: Text(
                  FileAccess.baseName(host.list[safeIdx]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
              _iconBtn(Icons.subtitles_outlined, _subtitleSheet, tooltip: tr('Manukuu')),
              _iconBtn(Icons.audiotrack_outlined, _audioSheet, tooltip: tr('Sauti (lugha)')),
              _iconBtn(Icons.more_vert, _moreSheet, tooltip: tr('Zaidi')),
            ],
          ),
        ),
      ),
    );

    final bottomRow = Row(
      children: [
        const SizedBox(width: 4),
        if (_desktop) ...[
          _iconBtn(_completed ? Icons.replay : (_playing ? Icons.pause : Icons.play_arrow), _togglePlay, size: 30),
          if (multi) _iconBtn(Icons.skip_previous, _prev),
          if (multi) _iconBtn(Icons.skip_next, _next),
          _iconBtn(_volume <= 0 ? Icons.volume_off : (_volume < 50 ? Icons.volume_down : Icons.volume_up), _toggleMute),
          SizedBox(
            width: 110,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2,
                activeTrackColor: Colors.white,
                inactiveTrackColor: Colors.white24,
                thumbColor: Colors.white,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
              ),
              child: Slider(
                value: _volume.clamp(0.0, 100.0).toDouble(),
                min: 0,
                max: 100,
                onChanged: (v) {
                  _p.setVolume(v);
                  PlayerPrefs.set('volume', v);
                },
              ),
            ),
          ),
        ],
        const Spacer(),
        _rateChip(),
        _iconBtn(fs ? Icons.fullscreen_exit : Icons.fullscreen, () => toggleFullscreen(context),
            tooltip: tr('Skrini nzima'), size: 28),
        const SizedBox(width: 4),
      ],
    );

    final bottom = Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [Color(0xCC000000), Color(0x00000000)],
        ),
      ),
      padding: const EdgeInsets.only(top: 24),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [_seekBar(), bottomRow]),
      ),
    );

    return Stack(
      children: [
        Positioned(left: 0, right: 0, top: 0, child: top),
        Positioned(left: 0, right: 0, bottom: 0, child: bottom),
        if (!_desktop)
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (multi) _iconBtn(Icons.skip_previous, _prev, size: 38),
                const SizedBox(width: 16),
                Container(
                  decoration: const BoxDecoration(color: Color(0x66000000), shape: BoxShape.circle),
                  child: _iconBtn(
                    _completed ? Icons.replay : (_playing ? Icons.pause : Icons.play_arrow),
                    _togglePlay,
                    size: 52,
                  ),
                ),
                const SizedBox(width: 16),
                if (multi) _iconBtn(Icons.skip_next, _next, size: 38),
              ],
            ),
          ),
      ],
    );
  }

  Widget _errorBox() {
    return Center(
      child: Container(
        margin: const EdgeInsets.all(24),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: const Color(0xDD000000), borderRadius: BorderRadius.circular(12)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.white, size: 40),
            const SizedBox(height: 8),
            Text(
              tr('Video haiwezi kuchezwa: {0}', [widget.host.error ?? '']),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => FileAccess.openExternal(widget.host.list[_safeIdx]),
              icon: const Icon(Icons.open_in_new),
              label: Text(tr('FUNGUA')),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mobile = !_desktop;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: MouseRegion(
        cursor: _visible ? MouseCursor.defer : SystemMouseCursors.none,
        onHover: (_) {
          if (_desktop) _show();
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _onTap,
          onDoubleTapDown: (d) => _tapPos = d.localPosition,
          onDoubleTap: _onDoubleTap,
          onHorizontalDragStart: mobile
              ? (_) {
                  _swipeBase = _pos;
                  _swipeDx = 0;
                }
              : null,
          onHorizontalDragUpdate: mobile
              ? (d) {
                  _swipeDx += d.delta.dx;
                  final w = MediaQuery.of(context).size.width;
                  final spanSec = _dur.inSeconds > 0 ? (_dur.inSeconds < 180 ? _dur.inSeconds : 180) : 180;
                  final secs = (_swipeDx / w * spanSec).round();
                  var t = _swipeBase + Duration(seconds: secs);
                  if (t < Duration.zero) t = Duration.zero;
                  if (_dur > Duration.zero && t > _dur) t = _dur;
                  setState(() {
                    _drag = t.inMilliseconds.toDouble();
                    _hint = '${fmtDuration(t)}  (${secs >= 0 ? '+' : ''}${secs}s)';
                    _visible = true;
                  });
                }
              : null,
          onHorizontalDragEnd: mobile
              ? (_) {
                  final t = _drag;
                  if (t != null) _p.seek(Duration(milliseconds: t.round()));
                  setState(() {
                    if (t != null) _pos = Duration(milliseconds: t.round());
                    _drag = null;
                    _hint = null;
                  });
                  _scheduleHide();
                }
              : null,
          onVerticalDragStart: mobile
              ? (d) {
                  _volBase = _volume;
                  _volDy = 0;
                  _volSide = d.localPosition.dx > MediaQuery.of(context).size.width / 2;
                }
              : null,
          onVerticalDragUpdate: mobile
              ? (d) {
                  if (!_volSide) return;
                  _volDy -= d.delta.dy;
                  final h = MediaQuery.of(context).size.height;
                  _setVolume(_volBase + _volDy / h * 120);
                }
              : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_buffering) const Center(child: CircularProgressIndicator(color: _accent)),
              AnimatedOpacity(
                opacity: _visible ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: IgnorePointer(ignoring: !_visible, child: _overlay()),
              ),
              if (_hint != null)
                Align(
                  alignment: const Alignment(0, -0.5),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(color: const Color(0xAA000000), borderRadius: BorderRadius.circular(20)),
                    child: Text(_hint!, style: const TextStyle(color: Colors.white, fontSize: 18)),
                  ),
                ),
              if (widget.host.error != null) _errorBox(),
            ],
          ),
        ),
      ),
    );
  }
}

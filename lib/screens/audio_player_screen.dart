import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/file_access.dart';
import '../core/i18n.dart';
import '../core/media_util.dart';
import '../core/player_prefs.dart';

const Color _accent = Color(0xFF2DD0A7);

Future<void> openAudioPlayer(BuildContext context, String path, {List<String>? siblings}) {
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => AudioPlayerScreen(path: path, siblings: siblings),
  ));
}

/// Kicheza sauti cha ndani ya app (libmpv/FFmpeg): fomati zote kuu (FLAC, MP3, AAC, OGG, OPUS, WAV...),
/// gapless, ReplayGain, equalizer ya bendi 10, kasi, foleni, changanya/rudia, kipima muda cha kulala,
/// na picha ya albamu iliyomo ndani ya faili.
class AudioPlayerScreen extends StatefulWidget {
  const AudioPlayerScreen({super.key, required this.path, this.siblings});
  final String path;
  final List<String>? siblings;

  @override
  State<AudioPlayerScreen> createState() => _AudioPlayerScreenState();
}

class _AudioPlayerScreenState extends State<AudioPlayerScreen> {
  static const List<int> _freqs = <int>[31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
  static const List<String> _freqLabels = <String>['31', '62', '125', '250', '500', '1k', '2k', '4k', '8k', '16k'];
  static const List<double> _speeds = <double>[0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  static const Map<String, List<double>> _presets = <String, List<double>>{
    'flat': <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    'bass': <double>[6, 5, 4, 2, 0, 0, 0, 0, 0, 0],
    'treble': <double>[0, 0, 0, 0, 0, 1, 2, 4, 5, 6],
    'vocal': <double>[-2, -2, -1, 1, 3, 4, 3, 1, 0, -1],
    'rock': <double>[5, 4, 3, 1, -1, -1, 1, 3, 4, 5],
    'pop': <double>[-1, 1, 3, 4, 3, 0, -1, -1, 1, 2],
  };

  late final Player _p = Player(configuration: const PlayerConfiguration(title: 'PENGUIN'));
  late final VideoController _vc = VideoController(_p);
  final FocusNode _focus = FocusNode();
  final List<StreamSubscription<dynamic>> _subs = <StreamSubscription<dynamic>>[];

  late final List<String> _list;
  int _startIndex = 0;
  final Map<String, String> _uriToPath = <String, String>{};

  bool _playing = false;
  bool _completed = false;
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;
  double _volume = 100;
  double _rate = 1;
  double? _drag;
  Playlist _pl = Playlist(<Media>[]);
  bool _shuffle = false;
  PlaylistMode _mode = PlaylistMode.none;
  bool _replayGain = false;
  String _preset = 'flat';
  List<double> _eq = List<double>.filled(10, 0);
  String? _error;
  Timer? _sleepTimer;
  DateTime? _sleepAt;
  DateTime _lastSave = DateTime.fromMillisecondsSinceEpoch(0);

  bool get _desktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  @override
  void initState() {
    super.initState();
    _list = mediaPlaylist(widget.path, widget.siblings, FileKind.audio);
    final i = _list.indexOf(widget.path);
    _startIndex = i < 0 ? 0 : i;
    _init();
  }

  Future<void> _init() async {
    // Mipangilio iliyohifadhiwa
    _replayGain = await PlayerPrefs.get<bool>('replayGain', false);
    _preset = await PlayerPrefs.get<String>('eqPreset', 'flat');
    final saved = await PlayerPrefs.get<List<dynamic>>('eqGains', <dynamic>[]);
    if (saved.length == 10) {
      _eq = saved.map((e) => e is num ? e.toDouble() : 0.0).toList();
    }
    _volume = await PlayerPrefs.get<double>('volume', 100.0);

    // Ubora wa sauti: gapless, ReplayGain, equalizer
    await setMpv(_p, 'gapless-audio', 'yes');
    await setMpv(_p, 'replaygain', _replayGain ? 'track' : 'no');
    await _applyEq();
    await _p.setVolume(_volume);

    final s = _p.state;
    _pl = s.playlist;

    _subs.add(_p.stream.playing.listen((v) {
      if (mounted) setState(() => _playing = v);
    }));
    _subs.add(_p.stream.completed.listen((v) {
      if (mounted) setState(() => _completed = v);
    }));
    _subs.add(_p.stream.position.listen((v) {
      if (!mounted) return;
      if (_drag == null) setState(() => _pos = v);
      if (DateTime.now().difference(_lastSave) > const Duration(seconds: 5)) _saveNow();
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
      if (mounted) setState(() {
        _pl = v;
        _error = null;
      });
    }));
    _subs.add(_p.stream.error.listen((e) {
      if (e.isNotEmpty && mounted) setState(() => _error = e);
    }));

    final medias = <Media>[];
    for (final p in _list) {
      final m = Media(p);
      _uriToPath[m.uri] = p;
      medias.add(m);
    }
    final startMs = await PlayerPrefs.positionMs(_list[_startIndex]);
    if (!mounted) return;
    await _p.open(Playlist(medias, index: _startIndex), play: true);
    if (startMs > 0) {
      try {
        await _p.stream.duration.firstWhere((d) => d > Duration.zero).timeout(const Duration(seconds: 8));
        await _p.seek(Duration(milliseconds: startMs));
      } catch (_) {}
    }
  }

  /// Njia halisi ya faili kutoka kwa uri ya Media.
  String _pathOf(String uri) {
    final known = _uriToPath[uri];
    if (known != null) return known;
    try {
      if (uri.startsWith('file:')) return Uri.parse(uri).toFilePath();
    } catch (_) {}
    return uri;
  }

  // ---------- equalizer ----------

  String _eqFilter() {
    final parts = <String>[];
    var maxPos = 0.0;
    for (var i = 0; i < 10; i++) {
      if (_eq[i].abs() < 0.05) continue;
      if (_eq[i] > maxPos) maxPos = _eq[i];
      parts.add('equalizer=f=${_freqs[i]}:width_type=o:w=1:g=${_eq[i].toStringAsFixed(1)}');
    }
    if (parts.isEmpty) return '';
    // Punguza sauti kwa kiwango cha juu kilichoongezwa ili kuepuka kupasuka (clipping), kisha limiter.
    final pre = maxPos > 0 ? 'volume=${(-maxPos).toStringAsFixed(1)}dB,' : '';
    return 'lavfi=[$pre${parts.join(',')},alimiter=limit=0.97]';
  }

  Future<void> _applyEq() async {
    await setMpv(_p, 'af', _eqFilter());
  }

  Future<void> _saveEq() async {
    await PlayerPrefs.set('eqPreset', _preset);
    await PlayerPrefs.set('eqGains', _eq);
  }

  // ---------- hali ----------

  /// Nyimbo ndefu (zaidi ya dakika 10: podcast, vitabu vya sauti) zinakumbuka ulipoishia.
  void _saveNow() {
    _lastSave = DateTime.now();
    final i = _pl.index;
    if (i < 0 || i >= _pl.medias.length) return;
    final path = _pathOf(_pl.medias[i].uri);
    final d = _p.state.duration;
    final p = _p.state.position;
    final keep = d.inMinutes >= 10 && p.inSeconds >= 5 && p.inMilliseconds < d.inMilliseconds - 10000;
    PlayerPrefs.setPositionMs(path, keep ? p.inMilliseconds : 0);
  }

  @override
  void dispose() {
    _saveNow();
    PlayerPrefs.flush();
    _sleepTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _focus.dispose();
    _p.dispose();
    super.dispose();
  }

  void _togglePlay() {
    if (_completed) {
      _p.seek(Duration.zero);
      _p.play();
    } else {
      _p.playOrPause();
    }
  }

  void _seekBy(int sec) {
    var t = _pos + Duration(seconds: sec);
    if (t < Duration.zero) t = Duration.zero;
    if (_dur > Duration.zero && t > _dur) t = _dur;
    _p.seek(t);
  }

  void _prev() {
    _saveNow();
    if (_pos > const Duration(seconds: 4) || _pl.medias.length < 2) {
      _p.seek(Duration.zero);
    } else {
      _p.previous();
    }
  }

  void _next() {
    _saveNow();
    _p.next();
  }

  void _toggleShuffle() {
    setState(() => _shuffle = !_shuffle);
    _p.setShuffle(_shuffle);
  }

  void _cycleRepeat() {
    final next = _mode == PlaylistMode.none
        ? PlaylistMode.loop
        : (_mode == PlaylistMode.loop ? PlaylistMode.single : PlaylistMode.none);
    setState(() => _mode = next);
    _p.setPlaylistMode(next);
  }

  void _setSleep(int? minutes) {
    _sleepTimer?.cancel();
    if (minutes == null) {
      setState(() => _sleepAt = null);
      return;
    }
    setState(() => _sleepAt = DateTime.now().add(Duration(minutes: minutes)));
    _sleepTimer = Timer(Duration(minutes: minutes), () {
      _p.pause();
      if (mounted) setState(() => _sleepAt = null);
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.space) {
      if (e is KeyRepeatEvent) return KeyEventResult.handled;
      _togglePlay();
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _seekBy(HardwareKeyboard.instance.isShiftPressed ? 30 : 5);
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _seekBy(HardwareKeyboard.instance.isShiftPressed ? -30 : -5);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _p.setVolume((_volume + 5).clamp(0.0, 100.0).toDouble());
    } else if (k == LogicalKeyboardKey.arrowDown) {
      _p.setVolume((_volume - 5).clamp(0.0, 100.0).toDouble());
    } else if (k == LogicalKeyboardKey.keyN) {
      _next();
    } else if (k == LogicalKeyboardKey.keyP) {
      _prev();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // ---------- menyu ----------

  void _speedSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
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
                        _p.setRate(s);
                        Navigator.pop(ctx);
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _sleepSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(tr('Kipima muda cha kulala'), style: const TextStyle(fontWeight: FontWeight.bold))),
            for (final m in <int>[15, 30, 45, 60, 90])
              ListTile(
                leading: const Icon(Icons.bedtime_outlined),
                title: Text(tr('Dakika {0}', [m])),
                onTap: () {
                  _setSleep(m);
                  Navigator.pop(ctx);
                },
              ),
            if (_sleepAt != null)
              ListTile(
                leading: const Icon(Icons.timer_off_outlined),
                title: Text(tr('Zima kipima muda')),
                onTap: () {
                  _setSleep(null);
                  Navigator.pop(ctx);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _eqSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: StatefulBuilder(
          builder: (ctx, setSheet) => Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(tr('Kusawazisha sauti (Equalizer)'),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    TextButton(
                      onPressed: () {
                        setSheet(() {
                          _preset = 'flat';
                          _eq = List<double>.from(_presets['flat']!);
                        });
                        _applyEq();
                        _saveEq();
                      },
                      child: Text(tr('Rudisha')),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final e in <MapEntry<String, String>>[
                      MapEntry<String, String>('flat', tr('Kawaida')),
                      MapEntry<String, String>('bass', tr('Bass kali')),
                      MapEntry<String, String>('treble', tr('Treble kali')),
                      MapEntry<String, String>('vocal', tr('Sauti ya mtu')),
                      const MapEntry<String, String>('rock', 'Rock'),
                      const MapEntry<String, String>('pop', 'Pop'),
                    ])
                      ChoiceChip(
                        label: Text(e.value),
                        selected: _preset == e.key,
                        onSelected: (_) {
                          setSheet(() {
                            _preset = e.key;
                            _eq = List<double>.from(_presets[e.key]!);
                          });
                          _applyEq();
                          _saveEq();
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 220,
                  child: Row(
                    children: [
                      for (var i = 0; i < 10; i++)
                        Expanded(
                          child: Column(
                            children: [
                              Text(_eq[i].round().toString(), style: const TextStyle(fontSize: 10)),
                              Expanded(
                                child: RotatedBox(
                                  quarterTurns: 3,
                                  child: SliderTheme(
                                    data: SliderTheme.of(ctx).copyWith(
                                      trackHeight: 2,
                                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                      overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                    ),
                                    child: Slider(
                                      value: _eq[i],
                                      min: -12,
                                      max: 12,
                                      onChanged: (v) {
                                        setSheet(() {
                                          _eq[i] = v.roundToDouble();
                                          _preset = 'custom';
                                        });
                                      },
                                      onChangeEnd: (_) {
                                        _applyEq();
                                        _saveEq();
                                      },
                                    ),
                                  ),
                                ),
                              ),
                              Text(_freqLabels[i], style: const TextStyle(fontSize: 10)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _replayGain,
                  title: Text(tr('Volume sawa (ReplayGain)')),
                  subtitle: Text(tr('Inasawazisha sauti za nyimbo tofauti ziwe na nguvu sawa.')),
                  onChanged: (v) {
                    setSheet(() => _replayGain = v);
                    setState(() {});
                    setMpv(_p, 'replaygain', v ? 'track' : 'no');
                    PlayerPrefs.set('replayGain', v);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------- UI ----------

  String _sleepLabel() {
    final at = _sleepAt;
    if (at == null) return '';
    final left = at.difference(DateTime.now());
    final m = left.inMinutes < 0 ? 0 : left.inMinutes;
    return '${m + 1}m';
  }

  Widget _cover() {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 300, maxHeight: 300),
      child: AspectRatio(
        aspectRatio: 1,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF0F2D5E), Color(0xFF2DD0A7)],
                  ),
                ),
                child: const Icon(Icons.music_note_rounded, size: 110, color: Colors.white54),
              ),
              Video(
                controller: _vc,
                controls: NoVideoControls,
                fill: Colors.transparent,
                fit: BoxFit.cover,
                wakelock: false,
                pauseUponEnteringBackgroundMode: false,
                resumeUponEnteringForegroundMode: false,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _seekBar() {
    final maxMs = _dur.inMilliseconds > 0 ? _dur.inMilliseconds.toDouble() : 1.0;
    final cur = (_drag ?? _pos.inMilliseconds.toDouble()).clamp(0.0, maxMs).toDouble();
    return Row(
      children: [
        SizedBox(width: 48, child: Text(fmtDuration(Duration(milliseconds: cur.round())), style: const TextStyle(fontSize: 12))),
        Expanded(
          child: Slider(
            value: cur,
            min: 0,
            max: maxMs,
            onChanged: (v) => setState(() => _drag = v),
            onChangeEnd: (v) {
              _p.seek(Duration(milliseconds: v.round()));
              setState(() {
                _pos = Duration(milliseconds: v.round());
                _drag = null;
              });
            },
          ),
        ),
        SizedBox(width: 48, child: Text(fmtDuration(_dur), textAlign: TextAlign.end, style: const TextStyle(fontSize: 12))),
      ],
    );
  }

  Widget _transport(ColorScheme cs) {
    final repeatIcon = _mode == PlaylistMode.single ? Icons.repeat_one : Icons.repeat;
    final repeatTip = _mode == PlaylistMode.none
        ? tr('Rudia: zima')
        : (_mode == PlaylistMode.loop ? tr('Rudia: zote') : tr('Rudia: wimbo mmoja'));
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: tr('Changanya'),
          onPressed: _toggleShuffle,
          icon: Icon(Icons.shuffle, color: _shuffle ? _accent : cs.outline),
        ),
        IconButton(iconSize: 36, onPressed: _prev, icon: const Icon(Icons.skip_previous_rounded)),
        const SizedBox(width: 4),
        Container(
          decoration: const BoxDecoration(color: _accent, shape: BoxShape.circle),
          child: IconButton(
            iconSize: 44,
            color: const Color(0xFF0F2D5E),
            onPressed: _togglePlay,
            icon: Icon(_completed ? Icons.replay : (_playing ? Icons.pause_rounded : Icons.play_arrow_rounded)),
          ),
        ),
        const SizedBox(width: 4),
        IconButton(iconSize: 36, onPressed: _next, icon: const Icon(Icons.skip_next_rounded)),
        IconButton(
          tooltip: repeatTip,
          onPressed: _cycleRepeat,
          icon: Icon(repeatIcon, color: _mode == PlaylistMode.none ? cs.outline : _accent),
        ),
      ],
    );
  }

  Widget _tools(ColorScheme cs) {
    final sl = _sleepLabel();
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: [
        TextButton.icon(
          onPressed: _speedSheet,
          icon: const Icon(Icons.speed),
          label: Text('${_rate}x'),
        ),
        TextButton.icon(
          onPressed: _eqSheet,
          icon: const Icon(Icons.equalizer),
          label: Text('EQ'),
        ),
        TextButton.icon(
          onPressed: _sleepSheet,
          icon: Icon(_sleepAt == null ? Icons.bedtime_outlined : Icons.bedtime, color: _sleepAt == null ? null : _accent),
          label: Text(sl.isEmpty ? tr('Kulala') : sl),
        ),
        if (_desktop)
          SizedBox(
            width: 170,
            child: Row(
              children: [
                Icon(_volume <= 0 ? Icons.volume_off : Icons.volume_up, size: 20, color: cs.outline),
                Expanded(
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
              ],
            ),
          ),
      ],
    );
  }

  Widget _nowPlaying(ColorScheme cs) {
    final i = _pl.index;
    final has = i >= 0 && i < _pl.medias.length;
    final path = has ? _pathOf(_pl.medias[i].uri) : _list[_startIndex];
    final ext = FileAccess.extOf(path).toUpperCase();
    String folder = '';
    final parts = path.split(RegExp(r'[\\/]')).where((e) => e.isNotEmpty).toList();
    if (parts.length >= 2) folder = parts[parts.length - 2];
    return Column(
      children: [
        _cover(),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            titleOf(path),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          [if (folder.isNotEmpty) folder, if (ext.isNotEmpty) ext].join(' · '),
          style: TextStyle(color: cs.outline),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Text(tr('Sauti haiwezi kuchezwa: {0}', [_error!]),
                    textAlign: TextAlign.center, style: TextStyle(color: cs.error)),
                TextButton.icon(
                  onPressed: () => FileAccess.openExternal(_list[_startIndex]),
                  icon: const Icon(Icons.open_in_new),
                  label: Text(tr('FUNGUA')),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: _seekBar()),
        _transport(cs),
        const SizedBox(height: 4),
        _tools(cs),
      ],
    );
  }

  Widget _queueTile(int i, ColorScheme cs) {
    final cur = i == _pl.index;
    return ListTile(
      dense: true,
      selected: cur,
      selectedTileColor: const Color(0x142DD0A7),
      leading: SizedBox(
        width: 32,
        child: Center(
          child: cur
              ? Icon(_playing ? Icons.graphic_eq : Icons.pause, color: _accent)
              : Text('${i + 1}', style: TextStyle(color: cs.outline)),
        ),
      ),
      title: Text(titleOf(_pl.medias[i].uri), maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: () {
        _saveNow();
        _p.jump(i);
        _p.play();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final count = _pl.medias.length;
    final wide = MediaQuery.of(context).size.width >= 820;

    final queueHeader = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text('${tr('Foleni')} · ${tr('Nyimbo {0}', [count])}',
          style: TextStyle(fontWeight: FontWeight.bold, color: cs.primary)),
    );

    Widget body;
    if (wide) {
      body = Row(
        children: [
          Expanded(child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(24), child: _nowPlaying(cs)))),
          VerticalDivider(width: 1, color: cs.outlineVariant),
          SizedBox(
            width: 380,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                queueHeader,
                Expanded(
                  child: ListView.builder(
                    itemCount: count,
                    itemBuilder: (_, i) => _queueTile(i, cs),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    } else {
      body = CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(8, 20, 8, 8), child: _nowPlaying(cs))),
          if (count > 1) SliverToBoxAdapter(child: queueHeader),
          if (count > 1)
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (_, i) => _queueTile(i, cs),
                childCount: count,
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      );
    }

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('Inacheza sasa')),
          actions: [
            IconButton(
              tooltip: tr('Fungua kwa app nyingine'),
              icon: const Icon(Icons.open_in_new),
              onPressed: () {
                final i = _pl.index;
                final p = (i >= 0 && i < _pl.medias.length) ? _pathOf(_pl.medias[i].uri) : _list[_startIndex];
                FileAccess.openExternal(p);
              },
            ),
          ],
        ),
        body: SafeArea(child: body),
      ),
    );
  }
}

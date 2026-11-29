import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:app_starter/core/network/api_client.dart';

enum LessonTtsPhase { idle, loading, playing, paused }

class LessonTtsSegment {
  const LessonTtsSegment({
    required this.text,
    required this.charStart,
    required this.charEnd,
  });

  final String text;
  final int charStart;
  final int charEnd;
}

class _PlaySeg {
  const _PlaySeg({
    required this.url,
    required this.charStart,
    required this.charEnd,
    required this.estChars,
  });

  final String url;
  final int charStart;
  final int charEnd;
  final int estChars;
}

/// 朗读：短文/对话走百炼 Qwen-TTS；点词/闪卡走系统 TTS。
class LessonTts extends ChangeNotifier {
  LessonTts() {
    _wordReady = _initWordTts();
    _player.playerStateStream.listen(_onPlayerState);
    _player.positionStream.listen((_) => _onTick());
    _player.durationStream.listen((_) => _onTick());
    _player.currentIndexStream.listen((_) => _onTick());
  }

  final AudioPlayer _player = AudioPlayer();
  final FlutterTts _wordTts = FlutterTts();
  final ApiClient _api = ApiClient();
  late final Future<void> _wordReady;
  bool _wordFailed = false;

  LessonTtsPhase phase = LessonTtsPhase.idle;
  double progress = 0;
  String? error;

  /// 与 UI 字符流对齐的「已读到」位置；idle 时为 null。
  int? revealCharUpTo;

  String _fullText = '';
  List<_PlaySeg> _segs = [];
  List<LessonTtsSegment> _anchors = [];
  List<Duration> _durations = [];
  bool _disposed = false;
  int _speakGen = 0;
  /// 后续句还在拉取中；播完当前片时若列表还没接上，先挂起等追加。
  bool _prefetching = false;
  bool _awaitingContinue = false;

  bool get isPlaying => phase == LessonTtsPhase.playing;
  bool get isPaused => phase == LessonTtsPhase.paused;
  bool get isLoading => phase == LessonTtsPhase.loading;
  bool get isActive =>
      phase == LessonTtsPhase.playing ||
      phase == LessonTtsPhase.paused ||
      phase == LessonTtsPhase.loading;

  String get currentText => _fullText;

  bool isSessionFor(String text) {
    final t = text.trim();
    return t.isNotEmpty && _fullText == t && isActive;
  }

  Future<void> _initWordTts() async {
    try {
      if (!kIsWeb && Platform.isIOS) {
        await _wordTts.setSharedInstance(true);
        await _wordTts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playback,
          [
            IosTextToSpeechAudioCategoryOptions.allowBluetooth,
            IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
            IosTextToSpeechAudioCategoryOptions.mixWithOthers,
            IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
          ],
          IosTextToSpeechAudioMode.voicePrompt,
        );
      }
      final langOk = await _wordTts.isLanguageAvailable('en-US');
      if (langOk == true) {
        await _wordTts.setLanguage('en-US');
      } else {
        await _wordTts.setLanguage('en-GB');
      }
      await _wordTts.setSpeechRate(Platform.isIOS ? 0.48 : 0.45);
      await _wordTts.setVolume(1.0);
      await _wordTts.setPitch(1.0);
    } catch (e) {
      _wordFailed = true;
      debugPrint('[LessonTts] word tts init failed: $e');
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _onPlayerState(PlayerState state) {
    if (_disposed) return;
    if (phase == LessonTtsPhase.loading) return;
    switch (state.processingState) {
      case ProcessingState.completed:
        final idx = _player.currentIndex ?? 0;
        final sourceCount = _player.audioSources.length;
        // 列表里还有下一首：手动切过去（个别平台不会自动连播刚追加的源）
        if (idx + 1 < sourceCount) {
          _awaitingContinue = false;
          Future<void>(() async {
            try {
              await _player.seek(Duration.zero, index: idx + 1);
              if (_disposed) return;
              phase = LessonTtsPhase.playing;
              await _player.play();
              _notify();
            } catch (e) {
              debugPrint('[LessonTts] advance after completed failed: $e');
            }
          });
          return;
        }
        // 下一句还在拉取：挂起，追加后再续
        if (_prefetching) {
          _awaitingContinue = true;
          if (_segs.isNotEmpty) {
            revealCharUpTo = _segs.last.charEnd;
          }
          _notify();
          return;
        }
        _finishSession();
        break;
      case ProcessingState.ready:
      case ProcessingState.buffering:
      case ProcessingState.loading:
        if (state.playing) {
          phase = LessonTtsPhase.playing;
        } else if (phase == LessonTtsPhase.playing) {
          phase = LessonTtsPhase.paused;
        }
        _notify();
        break;
      case ProcessingState.idle:
        break;
    }
  }

  void _finishSession() {
    _awaitingContinue = false;
    _prefetching = false;
    phase = LessonTtsPhase.idle;
    progress = 1;
    if (_segs.isNotEmpty) {
      revealCharUpTo = _segs.last.charEnd;
    }
    _notify();
    Future<void>.delayed(const Duration(milliseconds: 320), () {
      if (_disposed || phase != LessonTtsPhase.idle) return;
      progress = 0;
      revealCharUpTo = null;
      _notify();
    });
  }

  Future<void> _appendSegsAndMaybeResume(List<_PlaySeg> more) async {
    if (more.isEmpty) return;
    final wasAwaiting = _awaitingContinue;
    final startIndex = _segs.length;
    for (final seg in more) {
      _segs.add(seg);
      _durations.add(_estDurationFor(seg.estChars));
      await _player.addAudioSource(AudioSource.uri(Uri.parse(seg.url)));
    }
    if (_disposed) return;
    if (wasAwaiting || _awaitingContinue) {
      _awaitingContinue = false;
      try {
        await _player.seek(Duration.zero, index: startIndex);
        phase = LessonTtsPhase.playing;
        await _player.play();
      } catch (e) {
        debugPrint('[LessonTts] resume after append failed: $e');
      }
    }
    _notify();
  }

  Duration get _totalDuration {
    if (_durations.isEmpty) return Duration.zero;
    return _durations.fold(Duration.zero, (a, b) => a + b);
  }

  Duration get _elapsed {
    if (_durations.isEmpty) return _player.position;
    final idx = _player.currentIndex ?? 0;
    var sum = Duration.zero;
    for (var i = 0; i < idx && i < _durations.length; i++) {
      sum += _durations[i];
    }
    return sum + _player.position;
  }

  void _recomputeReveal() {
    if (phase == LessonTtsPhase.idle || _segs.isEmpty) {
      if (phase == LessonTtsPhase.idle && progress >= 1 && _segs.isNotEmpty) {
        revealCharUpTo = _segs.last.charEnd;
      } else if (phase == LessonTtsPhase.idle) {
        revealCharUpTo = null;
      } else {
        revealCharUpTo = 0;
      }
      return;
    }
    if (phase == LessonTtsPhase.loading) {
      revealCharUpTo = 0;
      return;
    }
    final idx = (_player.currentIndex ?? 0).clamp(0, _segs.length - 1);
    final seg = _segs[idx];
    final dur = idx < _durations.length ? _durations[idx] : Duration.zero;
    final posMs = _player.position.inMilliseconds;
    if (dur.inMilliseconds <= 0) {
      revealCharUpTo = seg.charStart;
      return;
    }
    final frac = (posMs / dur.inMilliseconds).clamp(0.0, 1.0);

    // 当前音频片内若有多句锚点，按句长加权推进（比整片线性更贴句对）
    final inside = _anchors
        .where((a) => a.charEnd > seg.charStart && a.charStart < seg.charEnd)
        .toList();
    if (inside.length >= 2) {
      final total = inside.fold<int>(0, (s, a) => s + (a.charEnd - a.charStart));
      var walked = (total * frac).round();
      for (final a in inside) {
        final len = a.charEnd - a.charStart;
        if (walked <= len) {
          revealCharUpTo = a.charStart + walked;
          return;
        }
        walked -= len;
      }
      revealCharUpTo = inside.last.charEnd;
      return;
    }

    revealCharUpTo =
        seg.charStart + ((seg.charEnd - seg.charStart) * frac).round();
  }

  void _onTick() {
    if (_disposed) return;
    _captureCurrentDuration();
    final total = _totalDuration;
    if (total.inMilliseconds > 0) {
      progress =
          (_elapsed.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    }
    _recomputeReveal();
    _notify();
  }

  Future<({List<String> urls, List<String> chunks})> _fetchAudio(
    String text,
  ) async {
    final json = await _api.post(
      '/api/tts',
      body: {
        'text': text,
        'languageType': 'English',
      },
      authed: true,
    );
    final raw = json['urls'];
    if (raw is! List || raw.isEmpty) {
      throw ApiException('语音合成失败');
    }
    final urls =
        raw.map((e) => e.toString()).where((u) => u.isNotEmpty).toList();
    final chunkRaw = json['chunks'];
    final chunks = chunkRaw is List && chunkRaw.isNotEmpty
        ? chunkRaw.map((e) => e.toString()).where((s) => s.isNotEmpty).toList()
        : <String>[text];
    return (urls: urls, chunks: chunks);
  }

  String _friendlyError(Object e) {
    final msg = e is ApiException ? e.message : e.toString();
    if (RegExp(
      r'rate limit|throttl|超出|流控|频繁|Quota',
      caseSensitive: false,
    ).hasMatch(msg)) {
      return '朗读太频繁，请稍后再试';
    }
    return e is ApiException ? e.message : '朗读失败';
  }

  /// 把服务端音频片映射到 UI 字符区间（与句对 charStart/End 对齐）。
  List<_PlaySeg> _mapAudioToPlaySegs({
    required List<String> urls,
    required List<String> chunks,
    required List<LessonTtsSegment> uiSegs,
  }) {
    final globalStart = uiSegs.first.charStart;
    final globalEnd = uiSegs.last.charEnd;
    final totalSpan = (globalEnd - globalStart).clamp(1, 1 << 30);

    if (urls.length == 1) {
      return [
        _PlaySeg(
          url: urls.first,
          charStart: globalStart,
          charEnd: globalEnd,
          estChars: totalSpan,
        ),
      ];
    }

    final n = urls.length;
    final weights = <int>[];
    for (var i = 0; i < n; i++) {
      final c = i < chunks.length ? chunks[i].length : 1;
      weights.add(c.clamp(1, 1 << 20));
    }
    final weightSum = weights.fold<int>(0, (a, b) => a + b);
    final play = <_PlaySeg>[];
    var cursor = globalStart;
    for (var i = 0; i < n; i++) {
      final span = i == n - 1
          ? (globalEnd - cursor)
          : ((totalSpan * weights[i]) / weightSum).round().clamp(1, totalSpan);
      final end = i == n - 1 ? globalEnd : (cursor + span).clamp(cursor + 1, globalEnd);
      play.add(
        _PlaySeg(
          url: urls[i],
          charStart: cursor,
          charEnd: end,
          estChars: weights[i],
        ),
      );
      cursor = end;
    }
    return play;
  }

  void _captureCurrentDuration() {
    final d = _player.duration;
    final idx = _player.currentIndex ?? 0;
    if (d == null || d.inMilliseconds <= 0) return;
    if (idx < 0 || idx >= _durations.length) return;
    _durations[idx] = d;
  }

  /// 短文整段（兼容旧调用）：整段当一个区间。
  Future<void> speak(String text) async {
    final t = text.trim();
    if (t.isEmpty) return;
    await speakSegments([
      LessonTtsSegment(text: t, charStart: 0, charEnd: t.length),
    ]);
  }

  List<_PlaySeg> _playSegsForSentence(
    LessonTtsSegment s,
    List<String> urls,
    List<String> chunks,
  ) {
    if (urls.length == 1) {
      return [
        _PlaySeg(
          url: urls.first,
          charStart: s.charStart,
          charEnd: s.charEnd,
          estChars: s.text.length,
        ),
      ];
    }
    return _mapAudioToPlaySegs(urls: urls, chunks: chunks, uiSegs: [s]);
  }

  Duration _estDurationFor(int chars) => Duration(
        milliseconds: ((chars / 14).clamp(0.8, 120.0) * 1000).round(),
      );

  Future<List<_PlaySeg>> _fetchSentenceSegs(
    LessonTtsSegment sentence,
  ) async {
    final audio = await _fetchAudio(sentence.text);
    return _playSegsForSentence(sentence, audio.urls, audio.chunks);
  }

  /// 句对朗读：先缓冲最多 2 句再开播；其余边播边串行追加，断档时自动续播。
  Future<void> speakSegments(List<LessonTtsSegment> segments) async {
    final cleaned = segments
        .map(
          (s) => LessonTtsSegment(
            text: s.text.trim(),
            charStart: s.charStart,
            charEnd: s.charEnd,
          ),
        )
        .where((s) => s.text.isNotEmpty && s.charEnd > s.charStart)
        .toList();
    if (cleaned.isEmpty) return;

    final gen = ++_speakGen;
    _fullText = cleaned.map((s) => s.text).join(' ');
    error = null;
    progress = 0;
    revealCharUpTo = 0;
    phase = LessonTtsPhase.loading;
    _segs = [];
    _durations = [];
    _anchors = cleaned;
    _prefetching = cleaned.length > 1;
    _awaitingContinue = false;
    _notify();

    try {
      await _wordTts.stop();
      await _player.stop();
      await _player.clearAudioSources();

      // 1) 先拿满前 2 句再开播，降低「首句结束时下一句还没到」的断档
      final bootstrapCount = cleaned.length >= 2 ? 2 : 1;
      final bootSegs = <_PlaySeg>[];
      for (var i = 0; i < bootstrapCount; i++) {
        if (_disposed || gen != _speakGen) return;
        if (i > 0) {
          await Future<void>.delayed(const Duration(milliseconds: 220));
        }
        if (_disposed || gen != _speakGen) return;
        bootSegs.addAll(await _fetchSentenceSegs(cleaned[i]));
      }
      if (_disposed || gen != _speakGen) return;

      _segs = [...bootSegs];
      _durations = bootSegs.map((s) => _estDurationFor(s.estChars)).toList();
      await _player.setAudioSources(
        bootSegs.map((s) => AudioSource.uri(Uri.parse(s.url))).toList(),
      );
      if (_disposed || gen != _speakGen) return;
      _captureCurrentDuration();
      phase = LessonTtsPhase.playing;
      revealCharUpTo = bootSegs.first.charStart;
      _prefetching = cleaned.length > bootstrapCount;
      _notify();
      await _player.play();

      // 2) 其余句子边播边追加
      for (var i = bootstrapCount; i < cleaned.length; i++) {
        if (_disposed || gen != _speakGen) return;
        await Future<void>.delayed(const Duration(milliseconds: 220));
        if (_disposed || gen != _speakGen) return;
        try {
          final more = await _fetchSentenceSegs(cleaned[i]);
          if (_disposed || gen != _speakGen) return;
          await _appendSegsAndMaybeResume(more);
        } catch (e) {
          debugPrint('[LessonTts] prefetch sentence $i failed: $e');
          if (_isRateLimit(e)) break;
        }
      }
      if (_disposed || gen != _speakGen) return;
      _prefetching = false;
      // 若卡在等下一句且已经没有更多可追加，正常收尾
      if (_awaitingContinue) {
        _finishSession();
      } else {
        _notify();
      }
    } catch (e) {
      if (_disposed || gen != _speakGen) return;
      debugPrint('[LessonTts] speakSegments failed: $e');
      error = _friendlyError(e);
      _prefetching = false;
      _awaitingContinue = false;
      phase = LessonTtsPhase.idle;
      progress = 0;
      revealCharUpTo = null;
      _notify();
    }
  }

  bool _isRateLimit(Object e) {
    final msg = e is ApiException ? e.message : e.toString();
    return RegExp(
      r'rate limit|throttl|超出|流控|频繁|Quota',
      caseSensitive: false,
    ).hasMatch(msg);
  }

  /// 点词 / 闪卡：系统 TTS（不走云端）。
  Future<void> speakWord(String text) async {
    final t = text.trim();
    if (t.isEmpty || _wordFailed) return;
    await _wordReady;
    if (isActive) {
      await stop();
    }
    try {
      await _wordTts.stop();
      await _wordTts.speak(t);
    } catch (e) {
      debugPrint('[LessonTts] speakWord failed: $e');
    }
  }

  Future<void> pause() async {
    if (phase != LessonTtsPhase.playing) return;
    await _player.pause();
    phase = LessonTtsPhase.paused;
    _recomputeReveal();
    _notify();
  }

  Future<void> resume() async {
    if (phase != LessonTtsPhase.paused) return;
    phase = LessonTtsPhase.playing;
    _notify();
    await _player.play();
  }

  Future<void> togglePause() async {
    if (phase == LessonTtsPhase.playing) {
      await pause();
    } else if (phase == LessonTtsPhase.paused) {
      await resume();
    }
  }

  Future<void> seek(double fraction) async {
    if (_segs.isEmpty) return;
    final f = fraction.clamp(0.0, 1.0);
    progress = f;
    _notify();

    final total = _totalDuration;
    if (total.inMilliseconds <= 0) {
      final idx = (f * (_segs.length - 1)).round().clamp(0, _segs.length - 1);
      try {
        await _player.seek(Duration.zero, index: idx);
        if (phase == LessonTtsPhase.paused || phase == LessonTtsPhase.idle) {
          phase = LessonTtsPhase.playing;
          await _player.play();
        }
        _recomputeReveal();
        _notify();
      } catch (e) {
        debugPrint('[LessonTts] seek failed: $e');
      }
      return;
    }

    final targetMs = (f * total.inMilliseconds).round();
    var acc = 0;
    var idx = 0;
    var offset = targetMs;
    for (var i = 0; i < _durations.length; i++) {
      final d = _durations[i].inMilliseconds;
      if (acc + d >= targetMs || i == _durations.length - 1) {
        idx = i;
        offset = (targetMs - acc).clamp(0, d);
        break;
      }
      acc += d;
    }

    try {
      await _player.seek(Duration(milliseconds: offset), index: idx);
      if (phase != LessonTtsPhase.playing) {
        phase = LessonTtsPhase.playing;
        await _player.play();
      }
      _recomputeReveal();
      _notify();
    } catch (e) {
      debugPrint('[LessonTts] seek failed: $e');
    }
  }

  Future<void> stop() async {
    _speakGen++;
    _prefetching = false;
    _awaitingContinue = false;
    try {
      await _player.stop();
    } catch (_) {}
    try {
      await _wordTts.stop();
    } catch (_) {}
    phase = LessonTtsPhase.idle;
    progress = 0;
    revealCharUpTo = null;
    error = null;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _speakGen++;
    _player.dispose();
    _wordTts.stop();
    super.dispose();
  }
}

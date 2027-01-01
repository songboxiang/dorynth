import "dart:async";
import "dart:io";
import "dart:typed_data";

import "package:flutter_soloud/flutter_soloud.dart";
import "package:http/http.dart" as http;
import "package:just_audio/just_audio.dart"
    show LoopMode, PlayerState, ProcessingState;

import "../audio/eq.dart";
import "../audio/quality.dart";
import "../core/models.dart";
import "cache.dart";
import "subsonic.dart";

/// Client-side streaming for the Navidrome/OpenSubsonic track.
///
/// LMS uses an external player (squeezelite), so audio is produced outside the
/// app. Navidrome has no slimproto player: this class owns the only in-app
/// audio pipeline. It is backed by SoLoud (miniaudio), which decodes FLAC
/// natively and reports real duration / accurate seek / reliable end-of-track
/// on every platform — unlike macOS AVPlayer, which reports `nan` duration for
/// FLAC and never emits a completion event.
///
/// The public surface deliberately mirrors the old just_audio based class so
/// the player UI needs no changes. `PlayerState`/`ProcessingState`/`LoopMode`
/// are pure Dart value types from just_audio and do not instantiate AVPlayer.
class NavidromeAudio {
  NavidromeAudio({
    this.onLog,
    NavidromeCache? cache,
    this.onCacheReady,
    String preferredDeviceName = "",
    int engineSampleRate = 44100,
    bool match = false,
  }) : _preferredDeviceName = preferredDeviceName.trim(),
       _engineSampleRate = engineSampleRate > 0 ? engineSampleRate : 44100,
       // ignore: prefer_initializing_formals
       _matchSourceRate = match,
       _cache = cache ?? NavidromeCache();

  final void Function(String)? onLog;
  final void Function()? onCacheReady;
  final NavidromeCache _cache;

  final SoLoud _engine = SoLoud.instance;
  final http.Client _http = http.Client();

  AudioSource? _source;
  SoundHandle? _handle;
  bool _initialized = false;

  /// Persisted output selection. Empty means the system default device.
  String _preferredDeviceName = "";
  int _engineSampleRate = 44100;
  // ignore: prefer_initializing_formals
  bool _matchSourceRate = false;
  String _deviceStateLabel = "";
  bool _visualizationEnabled = false;

  /// Global EQ state. Track changes do not clear it; an engine rebuild does,
  /// so _applyEq() is called again whenever the engine comes back up.
  bool _eqEnabled = false;
  bool _eqBypass = false;
  List<EqBand> _eqBands = flatEqBands();

  /// Stale callbacks/streams from a previous track are ignored when this
  /// generation changes.
  int _generation = 0;

  /// Pull-buffer state (network streaming path).
  int _streamTotal = 0;
  final Set<int> _pendingOffsets = <int>{};
  static const int _chunkSize = 64 * 1024;
  static const Duration _httpTimeout = Duration(seconds: 12);
  static const Duration _streamIdleTimeout = Duration(seconds: 20);

  // After a seek the engine may briefly keep reporting the previous position
  // while a pull-buffer stream resolves the new offset. Hold the published
  // position at the seek target until the engine adopts it (bounded), so the
  // ticker cannot yank the progress bar back to where it was.
  Duration? _seekTarget;
  DateTime _seekHoldUntil = DateTime.fromMillisecondsSinceEpoch(0);

  /// Reported state, mirrored into the broadcast controllers below.
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _looping = false;
  double _volume = 1.0;

  final StreamController<Duration> _positionCtrl =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _durationCtrl =
      StreamController<Duration?>.broadcast();
  final StreamController<PlayerState> _stateCtrl =
      StreamController<PlayerState>.broadcast();
  Timer? _ticker;

  Completer<void>? _localReady;
  bool _usingLocal = false;
  File? _localFile;

  /// Every play request is a generation. Any async step that observes a
  /// different generation must abort before touching the engine, otherwise a
  /// superseded request can start a second voice that nothing tracks.
  bool _isCurrent(int gen) => !_disposed && _generation == gen;
  bool _disposed = false;

  bool get usingLocalFile => _usingLocal;
  String? get localPath => _usingLocal ? _localFile?.path : null;
  Future<void> ensureLocalReady() =>
      _localReady?.future ?? Future<void>.value();

  bool get isPlaying => _playing;
  /// Sample rate the SoLoud engine is currently running at. The spectrum
  /// display uses it to place bars on a real frequency axis.
  int get engineSampleRate => _engineSampleRate;
  Duration? get duration => _duration > Duration.zero ? _duration : null;
  Duration get position => _position;
  Stream<Duration> get positionStream => _positionCtrl.stream;
  Stream<Duration?> get durationStream => _durationCtrl.stream;
  Stream<PlayerState> get stateStream => _stateCtrl.stream;

  /// Builds an authenticated /rest/stream URL (password never sent).
  static String streamUrl({
    required String host,
    required SubsonicAuth auth,
    required String songId,
  }) {
    final q = <String, String>{"id": songId, ...auth.query()}..remove("f");
    // host may be "ip:port" or a full https:// URL; never blind-prefix it.
    return "${subsonicOriginOf(host)}/rest/stream?${Uri(queryParameters: q).query}";
  }

  Future<void> _ensureEngine() async {
    if (_initialized) return;
    await _engine.init(sampleRate: _engineSampleRate);
    _initialized = true;
    _refreshDeviceState();
    await _applyPreferredDevice();
    if (_visualizationEnabled) _safeEnableVisualization();
    _applyEq();
    _log("SoLoud 引擎已初始化（$_engineSampleRate Hz）");
  }

  void _refreshDeviceState() {
    if (!_initialized) return;
    try {
      _deviceStateLabel = _deviceStateText(_engine.getAudioDeviceState());
    } catch (_) {
      _deviceStateLabel = "";
    }
  }

  static String _deviceStateText(AudioDeviceState state) {
    switch (state) {
      case AudioDeviceState.started:
        return "运行中";
      case AudioDeviceState.starting:
        return "启动中";
      case AudioDeviceState.stopping:
        return "停止中";
      case AudioDeviceState.stopped:
        return "已停止";
      case AudioDeviceState.uninitialized:
        return "未初始化";
    }
  }

  Future<void> _applyPreferredDevice() async {
    if (!_initialized || _preferredDeviceName.isEmpty) return;
    final found = _findDevice(_preferredDeviceName);
    if (found == null) {
      _log("未找到保存的输出设备 $_preferredDeviceName，使用系统默认");
      return;
    }
    try {
      await _engine.changeDevice(newDevice: found);
      _refreshDeviceState();
      _log("输出设备已切换：${found.name}");
    } catch (e) {
      _log("切换输出设备失败：$e；使用系统默认");
    }
  }

  PlaybackDevice? _findDevice(String name) {
    if (!_initialized) return null;
    try {
      for (final d in _engine.listPlaybackDevices()) {
        if (d.name == name || d.id.toString() == name) return d;
      }
    } catch (_) {}
    return null;
  }

  /// Rebuild the engine at the decoded source rate. Only called between
  /// tracks, after the previous voice is stopped, never during playback.
  Future<void> _applySourceRate(int sourceRate) async {
    final wanted =
        _matchSourceRate && sourceRate >= 44100 && sourceRate <= 384000
        ? sourceRate
        : _engineSampleRate;
    if (!_initialized) {
      _engineSampleRate = wanted;
      return;
    }
    if (wanted == _engineSampleRate) return;
    final previous = _engineSampleRate;
    try {
      if (_visualizationEnabled) _engine.setVisualizationEnabled(false);
      _engine.deinit();
      _initialized = false;
      _engineSampleRate = wanted;
      await _engine.init(sampleRate: wanted);
      _initialized = true;
      _refreshDeviceState();
      await _applyPreferredDevice();
      if (_visualizationEnabled) _safeEnableVisualization();
      _applyEq();
      _log("引擎按源采样率重建：$wanted Hz");
    } catch (e) {
      _log("引擎重建失败，回退原采样率：$e");
      // The old engine was already torn down: rebuild it at the previous rate
      // so playback can continue. Only mark the engine usable once init
      // actually succeeds; a failed rebuild must leave `_initialized` false
      // so the next _ensureEngine() retries instead of using a dead engine.
      _initialized = false;
      try {
        _engineSampleRate = previous;
        await _engine.init(sampleRate: previous);
        _initialized = true;
        _refreshDeviceState();
        await _applyPreferredDevice();
        if (_visualizationEnabled) _safeEnableVisualization();
        _applyEq();
      } catch (e2) {
        _log("引擎回退失败：${e2.toString().split("\n").first}");
        _initialized = false;
      }
    }
  }

  Future<void> playSong({
    required String host,
    required SubsonicAuth auth,
    required SongInfo song,
    Duration? initialPosition,
    String? cacheKey,
  }) async {
    if (_disposed) return;
    await _stopCurrent(advanceGeneration: true);
    if (_disposed) return;
    await _applySourceRate(song.audio?.sampleRate ?? 0);
    if (_disposed) return;
    await _ensureEngine();
    if (_disposed) return;

    final id = song.id;
    final key = cacheKey ?? song.id;
    final gen = _generation;
    final url = streamUrl(host: host, auth: auth, songId: song.id);
    _log("stream ${url.replaceFirst(RegExp(r"t=[^&]+"), "t=<hidden>")}");

    final ready = Completer<void>();
    _localReady = ready;

    // Preferred: a complete local copy. SoLoud decodes FLAC natively with a
    // real duration and precise seek, so no ALAC transcode is needed.
    final cached = _cache.existingPath(key);
    if (cached != null) {
      final played = await _playLocal(
        cached,
        id: id,
        gen: gen,
        song: song,
        initialPosition: initialPosition,
      );
      // A stop or a newer playSong may have landed during loadFile.
      if (!_isCurrent(gen)) {
        if (!ready.isCompleted) ready.complete();
        return;
      }
      if (played) {
        if (!ready.isCompleted) ready.complete();
        return;
      }
    }
    if (!_isCurrent(gen)) {
      if (!ready.isCompleted) ready.complete();
      return;
    }

    // No usable local copy (or a corrupt one): stream over HTTP with the
    // pull buffer (边下边播). Fetch the
    // total length first, then let SoLoud request byte ranges on demand.
    _usingLocal = false;
    _localFile = null;
    try {
      _streamTotal = await _fetchContentLength(url);
      if (!_isCurrent(gen)) {
        if (!ready.isCompleted) ready.complete();
        return;
      }
      if (_streamTotal <= 0) {
        throw const HttpException("stream has no content length");
      }
      _pendingOffsets.clear();

      // Every play starts from a clean engine state: a superseded request can
      // otherwise leave a voice playing with no handle to stop it.
      _engine.stopAll();
      _source = _engine.setPullBufferStream(
        bufferSizeBytes: 5 * 1024 * 1024,
        bufferTriggerPosition: 0.75,
        audioSizeBytes: _streamTotal,
        onAudioDuration: (d) {
          if (_generation != gen) return;
          if (d > 0) {
            _duration = Duration(milliseconds: (d * 1000).round());
            _durationCtrl.add(_duration);
          }
        },
        onMoreDataIsNeeded: (offset) {
          if (_generation != gen) return;
          unawaited(_fetchChunk(url, offset, gen));
        },
        onBuffering: (isBuffering, handle, time) {
          // Buffering is a transport detail, not a user pause. Folding the
          // current _playing into this condition latched it to false after
          // the first buffer, so the transport icon stayed on "play" while
          // audio was actually running. Playing state belongs to _setPlaying
          // driven by start / pause / resume / completion.
        },
      );
      _startHandle(gen);
      _log("HTTP 流播放（边下边播）：${song.title}");
    } catch (e) {
      if (_isCurrent(gen)) {
        _log("网络流播放失败：${e.toString().split("\n").first}");
      }
      if (!ready.isCompleted) ready.complete();
      return;
    }

    // Warm a local copy in the background so the next play is instant and
    // offline-capable. This never interrupts the current stream.
    unawaited(
      _warmCache(
        url: url,
        key: key,
        id: id,
        gen: gen,
        song: song,
        ready: ready,
      ),
    );
  }

  /// Play a file directly from the user's local music library.
  ///
  /// Uses the exact same SoLoud engine, source-rate matching, EQ,
  /// visualization, generation guard and completion stream as playSong(),
  /// but never touches the HTTP Range pull buffer or Navidrome cache keys.
  Future<void> playLocalSong({
    required SongInfo song,
    Duration? initialPosition,
  }) async {
    if (_disposed) return;
    final path = song.path;
    if (path.isEmpty || !File(path).existsSync()) {
      _log("本地文件不存在，跳过：${path.isEmpty ? song.title : path}");
      return;
    }
    await _stopCurrent(advanceGeneration: true);
    if (_disposed) return;
    await _applySourceRate(song.audio?.sampleRate ?? 0);
    if (_disposed) return;
    await _ensureEngine();
    if (_disposed) return;

    final gen = _generation;
    final ready = Completer<void>();
    _localReady = ready;
    final played = await _playLocal(
      path,
      id: "local:${song.id}",
      gen: gen,
      song: song,
      initialPosition: initialPosition,
      cacheHit: false,
    );
    if (_isCurrent(gen)) {
      await setVolume(_volume);
    }
    if (!ready.isCompleted) ready.complete();
    if (_isCurrent(gen)) {
      _log(played ? "本地文件播放：${song.title}" : "本地文件播放失败：${song.title}");
    }
  }

  Future<bool> _playLocal(
    String path, {
    required String id,
    required int gen,
    required SongInfo song,
    Duration? initialPosition,
    bool cacheHit = true,
  }) async {
    try {
      final loaded = await _engine.loadFile(path);
      if (!_isCurrent(gen)) {
        // Do not publish a source from an abandoned play request.
        try {
          await _engine.disposeSource(loaded);
        } catch (_) {}
        return false;
      }
      _engine.stopAll();
      _source = loaded;
      _usingLocal = true;
      _localFile = File(path);
      if (!_initialized) {
        await _ensureEngine();
      }
      final len = _engine.getLength(_source!);
      if (len > Duration.zero) {
        _duration = len;
        _durationCtrl.add(len);
      }
      _startHandle(gen, initialPosition: initialPosition);
      _log(cacheHit ? "命中本地缓存，直接播放：${song.title}" : "本地文件直接播放：${song.title}");
      if (cacheHit) onCacheReady?.call();
      return true;
    } catch (e) {
      _log(
        cacheHit
            ? "本地缓存播放失败，改用网络流：${e.toString().split("\n").first}"
            : "本地文件播放失败：${e.toString().split("\n").first}",
      );
      // Never touch _source here: a newer play request may have published its
      // own source while loadFile was failing. The failed load has no source
      // to dispose; just fall back to the network stream path.
      if (_isCurrent(gen)) {
        _usingLocal = false;
        _localFile = null;
      }
      return false;
    }
  }

  void _startHandle(int gen, {Duration? initialPosition}) {
    if (!_isCurrent(gen) || _source == null) return;
    _seekTarget = null;
    _handle = _engine.play(_source!, volume: _volume, looping: _looping);
    if (initialPosition != null && initialPosition > Duration.zero) {
      _engine.seek(_handle!, initialPosition);
    }
    _position = initialPosition ?? Duration.zero;
    _setPlaying(true);
    _startTicker(gen);
  }

  Future<int> _fetchContentLength(String url) async {
    try {
      final res = await _http.head(Uri.parse(url)).timeout(_httpTimeout);
      final len = res.headers['content-length'];
      final parsed = int.tryParse(len ?? '') ?? 0;
      if (parsed > 0) return parsed;
    } catch (_) {}
    // Some servers reject HEAD. A one-byte Range GET still reveals the total.
    try {
      final req = http.Request('GET', Uri.parse(url))
        ..headers['Range'] = 'bytes=0-0';
      final res = await _http.send(req).timeout(_httpTimeout);
      final range = res.headers['content-range'] ?? '';
      final match = RegExp(r"bytes\s+\d+-(\d+)/(\d+)").firstMatch(range);
      final total = int.tryParse(match?.group(2) ?? '') ?? 0;
      await res.stream.drain<void>().timeout(_httpTimeout);
      if (total > 0) return total;
    } catch (_) {}
    return 0;
  }

  Future<void> _fetchChunk(String url, int offset, int gen) async {
    if (_generation != gen || _streamTotal <= 0 || offset >= _streamTotal) {
      return;
    }
    if (!_pendingOffsets.add(offset)) return;
    try {
      final end = (offset + _chunkSize - 1).clamp(0, _streamTotal - 1);
      final expected = end - offset + 1;
      final req = http.Request('GET', Uri.parse(url))
        ..headers['Range'] = 'bytes=$offset-$end';
      final res = await _http.send(req).timeout(_httpTimeout);
      if (_generation != gen) {
        await res.stream.drain<void>().timeout(const Duration(seconds: 5));
        return;
      }
      if (res.statusCode == 206 || (res.statusCode == 200 && offset == 0)) {
        // Read at most the requested range: if a server ignores `Range` and
        // answers 200 with the whole track, buffering the full body here
        // would spike memory for no benefit.
        final bytes = await _readLimitedBytes(
          res.stream,
          expected,
          _streamIdleTimeout,
        );
        if (bytes.isNotEmpty && _generation == gen && _source != null) {
          _engine.addPullBufferDataStream(_source!, bytes, offset: offset);
        }
      } else {
        // Drain so the connection can be reused / closed cleanly.
        try {
          await res.stream.drain<void>().timeout(const Duration(seconds: 5));
        } catch (_) {}
      }
    } catch (_) {
    } finally {
      _pendingOffsets.remove(offset);
    }
  }

  /// Download the track into the managed cache for the next play. Kept fully
  /// independent from the engine currently playing the network stream.
  Future<void> _warmCache({
    required String url,
    required String key,
    required String id,
    required int gen,
    required SongInfo song,
    required Completer<void> ready,
  }) async {
    try {
      final path = await _cache.prefetch(url: url, key: key);
      if (path != null && _generation == gen) {
        _log("后台缓存就绪：${song.title}");
        onCacheReady?.call();
      }
    } catch (_) {
    } finally {
      if (!ready.isCompleted) ready.complete();
    }
  }

  void _startTicker(int gen) {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (_generation != gen) return;
      final handle = _handle;
      if (handle == null) return;

      // Voice ended: emit the same completion signal just_audio used to.
      if (!_engine.getIsValidVoiceHandle(handle)) {
        _log("曲目播放结束");
        // Stop the ticker so completion is reported exactly once.
        _ticker?.cancel();
        _ticker = null;
        if (!_looping) {
          _position = _duration;
          _positionCtrl.add(_position);
          _playing = false;
          _stateCtrl.add(PlayerState(false, ProcessingState.completed));
        }
        return;
      }

      Duration p;
      try {
        p = _engine.getPosition(handle);
      } catch (_) {
        return;
      }
      final target = _seekTarget;
      if (target != null) {
        final settled = (p - target).abs() <= const Duration(seconds: 1);
        if (settled) {
          _seekTarget = null;
        } else if (DateTime.now().isBefore(_seekHoldUntil)) {
          // Pending seek: keep the UI at the target instead of snapping back
          // to the stale pre-seek position.
          return;
        } else {
          // The engine never adopted the seek; fall back to its real position.
          _seekTarget = null;
        }
      }
      if (p > _position || p < _position - const Duration(seconds: 1)) {
        _position = p;
        _positionCtrl.add(p);
      }
    });
  }

  void _setPlaying(bool playing) {
    if (_playing == playing) return;
    _playing = playing;
    _stateCtrl.add(
      PlayerState(
        playing,
        playing ? ProcessingState.ready : ProcessingState.idle,
      ),
    );
  }

  Future<void> _stopCurrent({bool advanceGeneration = false}) async {
    _ticker?.cancel();
    _ticker = null;
    if (advanceGeneration) _generation++;
    final handle = _handle;
    _handle = null;
    if (_initialized) {
      // Stop every voice, not only the tracked handle: an interrupted play
      // could have started a voice before its handle was published.
      try {
        _engine.stopAll();
      } catch (_) {}
    } else if (handle != null) {
      try {
        await _engine.stop(handle);
      } catch (_) {}
    }
    final source = _source;
    _source = null;
    if (source != null && _initialized) {
      try {
        await _engine.disposeSource(source);
      } catch (_) {}
    }
    _pendingOffsets.clear();
    _streamTotal = 0;
    _seekTarget = null;
    _position = Duration.zero;
    _duration = Duration.zero;
    _playing = false;
  }

  Future<void> resume() async {
    final h = _handle;
    if (h == null || !_initialized) return;
    _engine.setPause(h, false);
    _setPlaying(true);
  }

  Future<void> pause() async {
    final h = _handle;
    if (h == null || !_initialized) return;
    _engine.setPause(h, true);
    _setPlaying(false);
  }

  /// Seek the current voice. Returns false when there is nothing to seek or
  /// when the engine rejects the call; `_position` is only updated on success
  /// so the UI can fall back to the real playback position.
  Future<bool> seek(Duration position) async {
    final h = _handle;
    if (h == null || !_initialized || _disposed) return false;
    var target = position.isNegative ? Duration.zero : position;
    if (_duration > Duration.zero && target > _duration) target = _duration;
    try {
      _engine.seek(h, target);
    } catch (e) {
      _log("seek 失败：${e.toString().split("\n").first}");
      return false;
    }
    _position = target;
    _seekTarget = target;
    _seekHoldUntil = DateTime.now().add(const Duration(milliseconds: 2500));
    _positionCtrl.add(target);
    return true;
  }

  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 1.0);
    if (_initialized) _engine.setGlobalVolume(_volume);
  }

  /// Repeat-one is handled by SoLoud directly. Every other mode is applied by
  /// the app queue in the completion handler, so no engine shuffle is used.
  Future<void> setLoopMode(LoopMode mode) async {
    _looping = mode == LoopMode.one;
    final h = _handle;
    if (h != null && _initialized) _engine.setLooping(h, _looping);
  }

  Future<void> setShuffleModeEnabled(bool enabled) async {
    // Queue-level shuffle is applied by NavidromeQueue nextIndex().
  }

  /// Friendly names of outputs exposed by miniaudio. Empty until the engine
  /// has been initialized; callers may retry after playback starts.
  /// Ensure the engine exists before enumerating outputs. Used by the
  /// settings screen's scan button; initialising without a voice is safe.
  Future<List<String>> scanDevices() async {
    await _ensureEngine();
    return availableDeviceNames();
  }

  List<String> availableDeviceNames() {
    if (!_initialized) return const <String>[];
    try {
      return _engine
          .listPlaybackDevices()
          .map((d) => d.name)
          .toList(growable: false);
    } catch (_) {
      return const <String>[];
    }
  }

  /// Persist and immediately apply an output device. Empty restores default.
  Future<bool> setOutputDevice(String name) async {
    _preferredDeviceName = name.trim();
    if (!_initialized) return true;
    if (_preferredDeviceName.isEmpty) {
      try {
        await _engine.changeDevice();
        _refreshDeviceState();
        return true;
      } catch (e) {
        _log("恢复默认输出设备失败：$e");
        return false;
      }
    }
    final device = _findDevice(_preferredDeviceName);
    if (device == null) return false;
    try {
      await _engine.changeDevice(newDevice: device);
      _refreshDeviceState();
      _log("输出设备已切换：${device.name}");
      return true;
    } catch (e) {
      _log("切换输出设备失败：$e");
      return false;
    }
  }

  void configureOutput({int? sampleRate, bool? matchSourceRate}) {
    if (sampleRate != null && sampleRate > 0) _engineSampleRate = sampleRate;
    if (matchSourceRate != null) _matchSourceRate = matchSourceRate;
  }

  NavOutputInfo outputInfo() {
    _refreshDeviceState();
    return NavOutputInfo(
      deviceId: -1,
      deviceName: _preferredDeviceName,
      engineSampleRate: _engineSampleRate,
      deviceState: _deviceStateLabel,
      visualization: _visualizationEnabled,
    );
  }

  Stream<AudioVisualizationData> get visualizationStream =>
      _engine.audioVisualizationEvents;

  bool get visualizationEnabled => _visualizationEnabled;

  void _safeEnableVisualization() => setVisualization(true);

  /// FFT visualisation is off by default: native analysis costs CPU and the
  /// stream must have a listener before SoLoud emits packets.
  void setVisualization(bool enabled) {
    _visualizationEnabled = enabled;
    if (!_initialized) return;
    try {
      // Match the LMS visualization bridge: same rate-aware window length
      // (fftWindowSizeForSampleRate, ~45 ms), the same |X|/N dB window
      // (-66..-18, LMS's 2/N scale is halved before mapping) and no native
      // extra smoothing on top of the shared SpectrumSmoother.
      _engine.setFftSmoothing(0);
      _engine.setFftDecibelRange(kSpectrumFloorDb, kSpectrumCeilingDb);
      _engine.setVisualizationEnabled(
        enabled,
        windowSize: fftWindowSizeForSampleRate(_engineSampleRate),
        kind: VisualizationKind.fft,
        channel: VisualizationChannel.merged,
      );
    } catch (e) {
      _log("频谱可视化开关失败：$e");
    }
  }

  /// Apply the parametric EQ to SoLoud's global filter chain. Global means
  /// it survives every track change, unlike a per-source filter.
  void configureEq({bool? enabled, bool? bypass, List<EqBand>? bands}) {
    if (enabled != null) _eqEnabled = enabled;
    if (bypass != null) _eqBypass = bypass;
    if (bands != null) _eqBands = List<EqBand>.from(bands);
    _applyEq();
  }

  bool get eqActive => _eqEnabled && !_eqBypass && _initialized;

  void _applyEq() {
    if (!_initialized) return;
    final eq = _engine.filters.parametricEqFilter;
    try {
      if (!_eqEnabled || _eqBypass || _eqBands.isEmpty) {
        if (eq.isActive) eq.deactivate();
        return;
      }
      if (!eq.isActive) eq.activate();
      eq.wet.value = 1.0;
      eq.numBands.value = _eqBands.length.toDouble();
      final gains = eqLinearGains(_eqBands);
      for (var i = 0; i < _eqBands.length; i++) {
        eq.bandGain(i).value = gains[i];
        eq.bandFreq(i).value = _eqBands[i].frequency;
        eq.bandQ(i).value = _eqBands[i].q;
      }
      _log("参数均衡器已启用（${_eqBands.length} 段）");
    } catch (e) {
      _log("参数均衡器设置失败：$e");
    }
  }

  void _clearEq() {
    if (!_initialized) return;
    try {
      final eq = _engine.filters.parametricEqFilter;
      if (eq.isActive) eq.deactivate();
    } catch (_) {}
  }

  Future<void> stop() => _stopCurrent(advanceGeneration: true);

  Future<void> dispose() async {
    _disposed = true;
    await _stopCurrent(advanceGeneration: true);
    await _positionCtrl.close();
    await _durationCtrl.close();
    await _stateCtrl.close();
    _http.close();
    if (_initialized) {
      if (_visualizationEnabled) {
        try {
          _engine.setVisualizationEnabled(false);
        } catch (_) {}
      }
      _clearEq();
      _engine.deinit();
      _initialized = false;
    }
  }

  void _log(String line) => onLog?.call(line);
}

/// Reads at most [maxBytes] from [stream] and cancels the subscription once
/// the cap is reached or the stream stalls for [idleTimeout]. Prevents an
/// ignored HTTP Range header from buffering a whole track in memory.
Future<Uint8List> _readLimitedBytes(
  Stream<List<int>> stream,
  int maxBytes,
  Duration idleTimeout,
) {
  final done = Completer<Uint8List>();
  final builder = BytesBuilder(copy: false);
  late final StreamSubscription<List<int>> sub;
  sub = stream.timeout(idleTimeout).listen(
    (chunk) {
      if (done.isCompleted) return;
      final room = maxBytes - builder.length;
      if (room <= 0) {
        unawaited(sub.cancel());
        done.complete(builder.takeBytes());
        return;
      }
      if (chunk.length > room) {
        builder.add(chunk.sublist(0, room));
        unawaited(sub.cancel());
        done.complete(builder.takeBytes());
        return;
      }
      builder.add(chunk);
    },
    onError: (Object e, StackTrace st) {
      if (!done.isCompleted) done.completeError(e, st);
    },
    onDone: () {
      if (!done.isCompleted) done.complete(builder.takeBytes());
    },
    cancelOnError: true,
  );
  return done.future;
}

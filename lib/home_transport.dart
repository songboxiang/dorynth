part of "main.dart";

// Playback transport control methods (play/pause/seek/volume/sync),
// split from the home state.
extension _DorynthHomeTransportMethods on _DorynthHomeState {
  /// 歌词时间校准控件：秒级偏移（精调/粗调）+ 时间轴倍速。
  ///
  /// 歌词文件时间戳常与实际音频版本不匹配（翻唱、不同母带、前后奏差异），
  /// 表现为"越播越超前/落后"。固定秒数偏移只能整体平移，修不了倍速差；
  /// 0.5s 精调又跨不过 5–8 秒的歌词行间隔，看起来像"调了没反应"。
  /// 因此同时提供 ±5s 粗调与 ±0.1x 倍速微调。
  List<Widget> _lyricCalibrationControls(ButtonStyle compact) {
    Widget btn(String label, String tip, VoidCallback onTap) => Tooltip(
      message: tr(tip),
      child: OutlinedButton(
        onPressed: onTap,
        style: compact,
        child: Text(label),
      ),
    );
    final seconds = _lyricOffsetMs / 1000.0;
    final calibrated = _lyricOffsetMs != 0 || (_lyricSpeed - 1.0).abs() > 0.001;
    return <Widget>[
      btn("-0.5s", "歌词提前 0.5 秒", () => _nudgeLyric(-500, 0)),
      btn("+0.5s", "歌词延后 0.5 秒", () => _nudgeLyric(500, 0)),
      btn("-5s", "歌词提前 5 秒", () => _nudgeLyric(-5000, 0)),
      btn("+5s", "歌词延后 5 秒", () => _nudgeLyric(5000, 0)),
      btn("-0.1x", "歌词时间轴变慢", () => _nudgeLyric(0, -0.1)),
      btn("+0.1x", "歌词时间轴变快", () => _nudgeLyric(0, 0.1)),
      Text(
        tr("偏移 {0}{1}s · 时间轴 {2}x", [
          seconds >= 0 ? "+" : "",
          seconds.toStringAsFixed(1),
          _lyricSpeed.toStringAsFixed(2),
        ]),
        style: TextStyle(fontSize: 11, color: DorynthColors.text2),
      ),
      if (calibrated)
        TextButton(
          onPressed: () => setState(() {
            _lyricOffsetMs = 0;
            _lyricSpeed = 1.0;
          }),
          style: compact,
          child: Text(tr("重置歌词校准"), style: const TextStyle(fontSize: 11)),
        ),
    ];
  }

  void _nudgeLyric(int offsetDelta, double speedDelta) {
    setState(() {
      _lyricOffsetMs += offsetDelta;
      final next = _lyricSpeed + speedDelta;
      _lyricSpeed = next < 0.5 ? 0.5 : (next > 2.0 ? 2.0 : next);
      _lastLyricScrollIndex = -1;
    });
  }

  void _handleMute() {
    if (!mounted) return;
    if (_volume > 0) {
      _volumeBeforeMute = _volume;
      setState(() => _volume = 0);
      unawaited(_setVolume(0));
      return;
    }
    final restored = _volumeBeforeMute > 0 ? _volumeBeforeMute : 100;
    setState(() => _volume = restored);
    unawaited(_setVolume(restored));
  }

  Future<void> _togglePlay() async {
    if (_isClientStream) {
      final a = _audio;
      if (a == null) return;
      if (a.isPlaying) {
        await a.pause();
      } else {
        await a.resume();
      }
      if (!mounted) return;
      setState(() {
        _status = _navStatus(
          position: a.position.inSeconds,
          duration: a.duration?.inSeconds,
          playing: a.isPlaying,
        );
      });
      return;
    }
    await _command(
      _status.isPlaying ? ["pause"] : ["play"],
      _status.isPlaying ? tr("暂停") : tr("播放"),
    );
  }

  Future<void> _seek(int seconds, {int? dragSerial}) async {
    if (_isClientStream) {
      final a = _audio;
      if (a == null) return;
      try {
        // SoLoud seeks accurately on both the local FLAC and the pull-buffer
        // stream; no cache wait and no HTTP-stream fallback needed.
        final ok = await a.seek(Duration(seconds: seconds));
        if (ok) {
          _navDurationEpoch = _navLoadEpoch;
          _log(
            "客户端 seek 目标 ${seconds}s，引擎实际 "
            "${a.position.inSeconds}s / ${a.duration?.inSeconds ?? -1}s，"
            "${a.usingLocalFile ? "本地文件" : "网络流"}",
          );
        } else {
          _log("客户端 seek 失败：目标 ${seconds}s");
        }
        if (mounted) {
          setState(() {
            _status = _navStatus(
              position: a.position.inSeconds,
              duration: a.duration?.inSeconds,
              playing: a.isPlaying,
            );
          });
        }
      } catch (e) {
        _log("客户端 seek 异常 ${e.toString().split("\n").first}");
      } finally {
        // Only the latest drag owns the progress bar: a stale completion must
        // not end a newer drag that started while this seek was in flight.
        if (dragSerial != null && mounted && dragSerial == _seekSerial) {
          setState(() => _seeking = false);
        }
      }
      return;
    }
    if (mounted) {
      setState(() => _status = _status.copyWith(position: seconds));
    }
    try {
      await _command(lmsSeekCommand(seconds), tr("跳转"));
    } catch (e) {
      _log("LMS 跳转失败 ${e.toString().split("\n").first}");
    } finally {
      if (dragSerial != null && mounted && dragSerial == _seekSerial) {
        setState(() => _seeking = false);
      }
    }
  }

  Future<void> _setVolume(int value) async {
    if (_isClientStream) {
      await _audio?.setVolume(value / 100.0);
      return;
    }
    await _command([
      "mixer",
      "volume",
      sliderToLms(value).toString(),
    ], tr("音量 {0}", [value]));
  }

  Future<void> _skip(int delta) async {
    if (_isClientStream) {
      await _skipClient(delta);
      return;
    }
    // Rebuild the LMS queue with an explicit play_index. A plain `playlist
    // jump` stops working as soon as any single-track play has collapsed the
    // server queue to one item; reloading makes manual skip deterministic.
    if (_songs.length > 1) {
      final current = _songs.indexOf(_currentSong ?? _songs.first);
      final next = NavidromeQueue.nextIndex(
        current: current,
        length: _songs.length,
        mode: _playMode,
      );
      final ids = _songs
          .map((s) => s.id)
          .where((id) => id.isNotEmpty)
          .toList(growable: false);
      if (next >= 0 && ids.isNotEmpty) {
        if (mounted) setState(() => _currentSong = _songs[next]);
        await _command(
          lmsLoadTracksCommand(ids, playIndex: next),
          delta > 0 ? tr("下一首") : tr("上一首"),
        );
        return;
      }
    }
    await _command([
      "playlist",
      "jump",
      delta > 0 ? "+1" : "-1",
    ], delta > 0 ? tr("下一首") : tr("上一首"));
  }

  Future<void> _skipClient(int delta) async {
    if (_songs.isEmpty) return;
    final i = _songs.indexOf(_currentSong ?? _songs.first);
    final next = (i + delta) % _songs.length;
    await _playSong(_songs[next]);
  }

  /// Headless end-to-end check for the reported "LMS play does nothing" bug:
  /// startup auto-restore must connect, register a player, load albums and
  /// issue a play command on the first track of the first album.
  Future<void> _verifyLmsAutoPlay() async {
    dorynthHeadless = true;
    // Headless verification always exercises the LMS track, regardless of the
    // library persisted on this machine. It never writes settings.
    _activeLibrary = "lms";
    _source = "lms";
    // Cover enrichment issues ~60 songinfo requests; skip it in this check so
    // the play path can be verified quickly.
    dorynthSkipCoverEnrichment = true;
    await _autoRestoreLibrary();
    if (_target == null || _playerId == null) {
      _log("LMS 验证失败：未连接或无播放器");
      return;
    }
    if (_lmsAlbums.isEmpty) {
      _log("LMS 验证失败：专辑为空");
      return;
    }
    final songs = await _albumTracks(_lmsAlbums.first);
    if (songs.isEmpty) {
      _log("LMS 验证失败：首张专辑无曲目");
      return;
    }
    await _playLmsSong(songs.first);
    await Future.delayed(const Duration(seconds: 3));
    await _refreshStatus();
    final coverId = await lmsTrackCoverId(
      _target!,
      _status.trackId,
      onError: (m) => _log("封面 $m"),
    );
    _log("LMS 验证封面 coverId=$coverId");
    await _refreshTrackInfo(_status.trackId);
    _log(
      "LMS 验证歌词 行数=${_lyrics.length} 来源=${_lyricSource.isEmpty ? "无" : _lyricSource}",
    );
    final seekTo = _status.duration > 30 ? 30 : 0;
    if (seekTo > 0) {
      await _seek(seekTo);
      await Future.delayed(const Duration(seconds: 2));
      await _refreshStatus();
      _log("LMS 验证跳转 position=${_status.position} / ${_status.duration}");
    }
    _log(
      "LMS 验证完成：播放器 $_playerId，播放 ${songs.first.title}，"
      "当前状态 ${_status.mode} / ${_status.title}，封面 ${_status.coverId}",
    );
  }

  Future<void> _autoPlayNavidrome() async {
    await _loadAlbums();
    if (_albums.isEmpty) {
      _log("自动播放失败：没有专辑");
      return;
    }
    final target = _navidromeTarget();
    if (target == null) return;
    final songs = await fetchNavidromeAlbum(
      target,
      _albums.first.id,
      onError: (m) => _log("专辑详情 $m"),
    );
    if (songs.isEmpty) {
      _log("自动播放失败：没有歌曲");
      return;
    }
    await _playNavidromeSong(songs.first);
    await Future.delayed(const Duration(seconds: 3));
    final d = _audio?.duration;
    if (d != null && d.inSeconds > 2) {
      final targetSec = d.inSeconds ~/ 2;
      await _audio!.seek(Duration(seconds: targetSec));
      _log("自动播放 seek 到 ${targetSec}s / ${d.inSeconds}s");
      await Future.delayed(const Duration(seconds: 1));
      _log("自动播放 seek 后位置 ${_audio?.position.inSeconds}s");
    } else {
      _log("自动播放无有效 duration，跳过 seek");
    }
  }

  Future<void> _refreshLmsAudioInfo(String trackId) async {
    final target = _target;
    if (target == null || trackId.isEmpty) return;
    final info = await fetchLmsTrackAudioInfo(
      target,
      trackId,
      onError: (m) => _log("音质信息 $m"),
    );
    if (!mounted) return;
    setState(() => _audioInfo = info);
  }

  Future<void> _refreshLmsCover(String trackId) async {
    final target = _target;
    if (target == null || trackId.isEmpty) return;
    final cid = await lmsTrackCoverId(
      target,
      trackId,
      onError: (m) => _log("封面 $m"),
    );
    if (!mounted || cid.isEmpty || _status.trackId != trackId) return;
    setState(() => _status = _status.copyWith(coverId: cid));
  }

  /// Refresh online players and sync-group membership for the current player.
  Future<void> _refreshSyncState() async {
    final target = _target;
    final myId = _playerId;
    if (target == null || myId == null || myId.isEmpty) {
      if (mounted) {
        setState(() {
          _onlinePlayers = <PlayerInfo>[];
          _syncGroups = <SyncGroup>[];
          _mySyncPeers = <String>{};
        });
      }
      return;
    }
    final players = await fetchLmsPlayers(
      target,
      onError: (m) => _log("同步播放器 $m"),
    );
    final groups = await fetchLmsSyncGroups(
      target,
      onError: (m) => _log("同步组 $m"),
    );
    if (!mounted) return;
    setState(() {
      _onlinePlayers = players;
      _syncGroups = groups;
      _mySyncPeers = syncPeers(groups, myId).toSet();
    });
    _syncRevision.value++;
  }

  /// Add or remove one player from my sync group.
  Future<void> _toggleSyncPeer(PlayerInfo peer) async {
    final target = _target;
    final myId = _playerId;
    if (target == null || myId == null || myId.isEmpty || _syncBusy) return;
    if (peer.id == myId) return;
    setState(() => _syncBusy = true);
    try {
      final already = _mySyncPeers.contains(peer.id);
      final ok = already
          ? await lmsSyncRemove(
              target,
              peer.id,
              onError: (m) => _log("取消同步 $m"),
            )
          : await lmsSyncAdd(
              target,
              myId,
              peer.id,
              onError: (m) => _log("加入同步 $m"),
            );
      _log("${already ? "取消同步" : "加入同步"} ${peer.name}：${ok ? "成功" : "失败"}");
      await _refreshSyncState();
    } finally {
      if (mounted) setState(() => _syncBusy = false);
    }
  }

  /// Remove every peer from my sync group (one click, stop multi-room).
  Future<void> _unsyncAllPeers() async {
    final target = _target;
    if (target == null || _syncBusy || _mySyncPeers.isEmpty) return;
    setState(() => _syncBusy = true);
    try {
      for (final id in _mySyncPeers.toList()) {
        await lmsSyncRemove(target, id, onError: (m) => _log("取消同步 $m"));
      }
      _log("已解散同步组（${_mySyncPeers.length} 个播放器）");
      await _refreshSyncState();
    } finally {
      if (mounted) setState(() => _syncBusy = false);
    }
  }

  /// Generate (but do not yet export) a bit-perfect audit from live state.
  void _runAudioDiagnostic() {
    final label = tr("验证输出链路");
    _actionStart(label);
    final diag = buildAudioDiagnostic(
      params: _coreParams,
      audio: _audioInfo ?? const AudioInfo(),
      coreLogs: _logs.value
          .where((l) => l.contains("[core:out]") || l.contains("[core:err]"))
          .toList(),
      playerName: _coreParams.playerName,
      isLms: !_isClientStream,
    );
    setState(() => _audioDiagnostic = diag);
    _actionDone(label, tr("可信度 {0} / 100", [diag.score]));
    // The diagnostic screen is a separate route listening on this notifier;
    // a plain setState here would not rebuild it.
    _settingsRevision.value++;
    _log("音频诊断完成：可信度 ${diag.score}/100");
  }

  /// Write the diagnostic report to a file the user can hand to a DAW/FFT tool.
  Future<void> _exportAudioDiagnostic() async {
    final diag = _audioDiagnostic;
    if (diag == null) return;
    try {
      final base = Platform.environment["HOME"] ?? ".";
      final dir = Directory(
        "$base/Library/Application Support/Dorynth/Diagnostics",
      );
      if (!dir.existsSync()) await dir.create(recursive: true);
      final stamp = DateTime.now().toIso8601String().replaceAll(
        RegExp(r"[:.]"),
        "-",
      );
      final file = File("${dir.path}/dorynth-audio-$stamp.txt");
      await file.writeAsString(diag.reportText);
      _log("诊断报告已导出：${file.path}");
    } catch (e) {
      _log("诊断报告导出失败 ${e.toString().split("\n").first}");
    }
  }

  Future<void> _refreshStatus() async {
    // LMS state lives on the squeezelite player; Navidrome status is pushed by
    // the audio engine, so polling an LMS target there is pure waste.
    if (_activeLibrary != "lms") return;
    final target = _target;
    final id = _playerId;
    if (target == null || id == null || id.isEmpty) return;
    final s = await fetchLmsStatus(target, id, onError: (m) => _log("状态 $m"));
    if (!mounted) return;
    // LMS status does not carry artwork_track_id. Keep the cover id already
    // resolved from songinfo while the same track is playing, otherwise the
    // 2-second poll would clear it and the art would flash back to the icon.
    final coverId = s.coverId.isNotEmpty
        ? s.coverId
        : (s.trackId == _status.trackId ? _status.coverId : "");
    final next = s.copyWith(coverId: coverId);
    if (next.mode == _status.mode &&
        next.title == _status.title &&
        next.artist == _status.artist &&
        next.album == _status.album &&
        next.duration == _status.duration &&
        next.position == _status.position &&
        next.trackId == _status.trackId &&
        next.coverId == _status.coverId &&
        _volume == s.volume) {
      return;
    }
    final trackChanged = s.trackId != _status.trackId;
    setState(() {
      _status = next;
      _volume = s.volume;
      if (trackChanged) _resetSeekDrag();
    });
    if (s.trackId.isNotEmpty && s.trackId != _lastAudioTrackId) {
      _lastAudioTrackId = s.trackId;
      unawaited(_refreshLmsAudioInfo(s.trackId));
      unawaited(_refreshLmsCover(s.trackId));
      unawaited(_refreshTrackInfo(s.trackId));
    }
  }

  Future<void> _command(List<String> cmd, String label) async {
    final target = _target;
    final id = _playerId;
    if (target == null || id == null || id.isEmpty) {
      _log("请先连接并启动核心");
      return;
    }
    _log("控制：$label");
    await sendLmsCommand(target, id, cmd, onError: (m) => _log("控制 $m"));
    unawaited(_refreshStatus());
  }

  SubsonicAuth? _navAuth(OpenSubsonicServer server) {
    var credsPath = server.credsPath.trim();
    if (credsPath.isEmpty) credsPath = _navCreds.text.trim();
    if (credsPath.isEmpty) {
      credsPath = defaultNavCredsPath;
      _navCreds.text = credsPath;
    }
    var user = server.user.trim();
    var pass = server.password;
    if (user.isEmpty && pass.isEmpty) {
      user = _navUser.text.trim();
      pass = _navPass.text;
    }
    if (user.isEmpty || pass.isEmpty) {
      final c = readCreds(credsPath);
      user = c["user"] ?? c["lms_user"] ?? "";
      pass = c["password"] ?? c["pass"] ?? "";
    }
    if (user.isEmpty || pass.isEmpty) {
      _navStatusText = tr("未连接 · 凭证不完整");
      _navConnected = false;
      _log("OpenSubsonic 服务器 $_currentServerName 凭证不完整：$credsPath");
      return null;
    }
    return SubsonicAuth(
      user: user,
      password: pass,
      salt: DateTime.now().microsecondsSinceEpoch.toString(),
      client: "Dorynth",
    );
  }

  String _navEffectiveHost(OpenSubsonicServer? server) {
    if (server == null) return _navHost.text.trim();
    if (_navResolvedServerId == server.id && _navResolvedHost.isNotEmpty) {
      return _navResolvedHost;
    }
    final lan = server.host.trim();
    return lan.isNotEmpty ? lan : server.externalHost.trim();
  }

  NavidromeTarget? _navTargetForHost(OpenSubsonicServer server, String host) {
    final auth = _navAuth(server);
    if (auth == null) return null;
    return NavidromeTarget(host: host, auth: auth);
  }

  NavidromeTarget? _navidromeTarget() {
    final server = _activeServer;
    if (server == null) return null;
    return _navTargetForHost(server, _navEffectiveHost(server));
  }

  /// Prefer the LAN address; fall back to the WAN domain when ping fails.
  /// The chosen host is cached per server so polling does not re-probe.

  static const _modeIcons = <PlayMode, IconData>{
    PlayMode.sequential: Icons.arrow_forward,
    PlayMode.loopAll: Icons.repeat,
    PlayMode.loopOne: Icons.repeat_one,
    PlayMode.shuffle: Icons.shuffle,
  };

  /// Lightweight toast: dark translucent chip that never covers the artwork
  /// for long. Reused by transient controls such as playback-mode changes.
  void _showToast(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: TextStyle(fontSize: 12, color: DorynthColors.text),
        ),
        backgroundColor: DorynthColors.panel.withValues(alpha: 0.82),
        duration: const Duration(milliseconds: 900),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Widget _playModeBar({bool compact = false}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: PlayMode.values.map((mode) {
        final active = mode == _playMode;
        final button = IconButton(
          icon: Icon(
            _modeIcons[mode],
            size: compact ? 20 : 22,
            color: active ? DorynthColors.primary : DorynthColors.text3,
          ),
          tooltip: tr(mode.label),
          onPressed: () async {
            await _setPlayMode(mode);
            if (!mounted) return;
            _showToast(tr("播放模式：{0}", [tr(mode.label)]));
          },
        );
        return Container(
          decoration: BoxDecoration(
            color: active ? const Color(0x33E3A45A) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: button,
        );
      }).toList(),
    );
  }
}

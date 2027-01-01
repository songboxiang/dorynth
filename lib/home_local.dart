part of "main.dart";

/// Display name for the three possible library sources.
String _libraryDisplayName(String id) => switch (id) {
  "lms" => "LMS",
  "local" => tr("本地音乐"),
  _ => "OpenSubsonic",
};

/// Resolve a cover URL produced by either the local scanner (`file://...`) or
/// a remote server (`http(s)://...`). Keeping this in one place prevents local
/// artwork from being fed into NetworkImage, which cannot read files.
ImageProvider? dorynthCoverImageProvider(String url) {
  if (url.isEmpty) return null;
  if (url.startsWith("file://")) {
    final file = File(url.substring(7));
    return file.existsSync() ? FileImage(file) : null;
  }
  if (url.startsWith("http://") || url.startsWith("https://")) {
    return NetworkImage(url);
  }
  return null;
}

/// Mini-player cover for a local `file://` artwork, or null for remote URLs.
Widget? dorynthLocalMiniCover(String url, double size) {
  if (!url.startsWith("file://")) return null;
  final provider = dorynthCoverImageProvider(url);
  if (provider == null) return null;
  return ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: Image(
      image: provider,
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => Icon(Icons.album, size: size * 0.55),
    ),
  );
}

extension _DorynthHomeLocalMethods on _DorynthHomeState {
  String _clientQualityLabel(String library) => library == "local"
      ? tr("本地文件 · SoLoud · 共享设备混音，非独占")
      : "SoLoud · $_currentServerName";

  String _switchLibraryLog(String id) => id == "lms"
      ? tr("切换到 LMS 曲库，后台开启引擎并加载曲库")
      : (id == "local"
            ? "切换到本地曲库，加载已索引文件"
            : tr("切换到 OpenSubsonic 曲库（{0}），后台加载曲库", [_currentServerName]));

  /// Load the `local` mirror snapshot from SQLite into the browse state.
  /// No network work: local files are already on disk.
  Future<void> _loadLocalLibrary({bool quiet = false}) async {
    try {
      final albumRows = await libraryDb.readAlbums("local");
      final artistRows = await libraryDb.readArtists("local");
      final genreRows = await libraryDb.readGenres("local");
      final albums = albumRows
          .map((m) => AlbumInfo.fromJson(m))
          .toList(growable: false);
      final artists = artistRows
          .map((m) => ArtistInfo.fromJson(m))
          .toList(growable: false);
      final genres = genreRows
          .map((m) => GenreInfo.fromJson(m))
          .toList(growable: false);
      if (!mounted) return;
      setState(() {
        _albums = albums;
        _artistIndex = artists;
        _genreIndex = genres;
        _navConnected = true;
        _navStatusText = tr("已索引 · {0} 张专辑", [albums.length]);
        _localSearchActive = false;
        _localSearchSongs = const <SongInfo>[];
      });
      if (!quiet) _log("本地曲库 ${albums.length} 张专辑");
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _navConnected = false;
        _navStatusText = tr("本地曲库读取失败");
      });
      _log("本地曲库读取失败 ${e.toString().split("\n").first}");
    }
  }

  /// Play one local file through the shared SoLoud engine. Never touches
  /// Navidrome HTTP streaming, its cache keys, or server-side playlists.
  Future<void> _playLocalSong(SongInfo song) async {
    if (song.path.isEmpty) {
      _log("本地曲目缺少文件路径：${song.title}");
      return;
    }
    final audio = song.audio ?? parseLocalTags(song.path).audio;
    await _stopCore();
    _audio ??= NavidromeAudio(
      onLog: _log,
      cache: _audioCache,
      preferredDeviceName: _settings.navOutputDevice,
      engineSampleRate: _settings.navEngineSampleRate,
      match: _settings.navMatchSourceRate,
    );
    _audio!.setVisualization(_settings.navVisualization);
    _audio!.configureEq(
      enabled: _settings.eqEnabled,
      bypass: _settings.eqBypass,
      bands: _settings.eqBands,
    );
    _visualSub ??= _audio!.visualizationStream.listen((packet) {
      final fft = packet.fftData;
      if (fft == null) return;
      _spectrumBars.value = _navBarsSmoother.apply(
        spectrumBarsFromFft(fft, 32),
      );
    });
    if (!mounted) return;
    setState(() {
      _source = "local";
      _navLoadEpoch++;
      _currentCacheKey = "";
      _currentSong = song;
      _audioInfo = audio;
      _status = _navStatus(position: 0, playing: true);
    });
    _subscribeAudio();
    // Apply the mode only after _source switches, so the engine path is used.
    unawaited(_setPlayMode(_playMode));
    _log("本地播放：${song.title}");
    try {
      final playable = audio == null
          ? song
          : SongInfo(
              id: song.id,
              title: song.title,
              artist: song.artist,
              album: song.album,
              duration: song.duration,
              coverUrl: song.coverUrl,
              audio: audio,
              coverId: song.coverId,
              track: song.track,
              disc: song.disc,
              year: song.year,
              genre: song.genre,
              path: song.path,
              size: song.size,
              playCount: song.playCount,
            );
      await _audio!.playLocalSong(song: playable);
      final decoded = _audio!.duration?.inSeconds ?? 0;
      if (decoded > 0) {
        _navDurationEpoch = _navLoadEpoch;
        if (mounted) {
          setState(() {
            _status = _navStatus(
              position: _audio!.position.inSeconds,
              duration: decoded,
              playing: _audio!.isPlaying,
            );
          });
        }
      }
      await _audio!.setVolume(_volume / 100.0);
    } catch (e) {
      _log("本地播放失败 ${e.toString().split("\n").first}");
    }
    final localLyric = lyricCache.read(
      lyricCacheKey(song.title, song.artist, song.album),
    );
    if (!mounted) return;
    setState(() {
      _lyrics = localLyric != null
          ? parseLrc(localLyric["raw"] ?? "")
          : const <LyricLine>[];
      _lastLyricScrollIndex = -1;
      _lyricSource = localLyric != null
          ? tr("本地歌词 · {0}", [localLyric["source"] ?? "已下载"])
          : "";
      _lyricRawText = localLyric?["raw"] ?? "";
      _lyricCacheKey = lyricCacheKey(song.title, song.artist, song.album);
      _trackInfo = const <String, String>{};
    });
  }

  Widget _librarySourceMenu() {
    return PopupMenuButton<String>(
      tooltip: tr("切换曲库"),
      icon: Icon(
        Icons.library_music_outlined,
        size: 17,
        color: DorynthColors.primary,
      ),
      onSelected: (id) => unawaited(_switchLibrary(id)),
      itemBuilder: (_) => <PopupMenuEntry<String>>[
        for (final id in <String>["lms", "navidrome", "local"])
          PopupMenuItem<String>(
            value: id,
            child: Row(
              children: <Widget>[
                Icon(
                  id == _activeLibrary
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  size: 16,
                  color: DorynthColors.primary,
                ),
                const SizedBox(width: 8),
                Text(_libraryDisplayName(id)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _libraryStatusRow() {
    return Row(
      children: <Widget>[
        _librarySourceMenu(),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            tr("连接状态：{0}", [
              _activeLibrary == "lms"
                  ? "$_lmsVersion · $_coreStatus · $_settings.lmsName"
                  : (_activeLibrary == "local"
                        ? _navStatusText
                        : "$_navStatusText · $_currentServerName"),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: DorynthColors.text3),
          ),
        ),
        TextButton.icon(
          onPressed: () =>
              setState(() => _showFavoritesOnly = !_showFavoritesOnly),
          icon: Icon(
            _showFavoritesOnly ? Icons.favorite : Icons.favorite_border,
            size: 13,
            color: DorynthColors.gold,
          ),
          label: Text(
            tr("我的收藏 {0}", [_visibleFavorites.length]),
            style: const TextStyle(fontSize: 11),
          ),
        ),
        if (_busy)
          const SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
      ],
    );
  }

  String _formatLocalScanTime(int ms) {
    if (ms <= 0) return tr("尚未扫描");
    return DateTime.fromMillisecondsSinceEpoch(ms)
        .toLocal()
        .toString()
        .split(".")
        .first;
  }

  List<Widget> _localRootWidgets() {
    final roots = _settings.localRoots;
    final enabledCount = roots.where((r) => r.enabled).length;
    return <Widget>[
      const SizedBox(height: 16),
      Text(
        tr("本地音乐目录"),
        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
      ),
      const SizedBox(height: 6),
      Text(
        tr("只登记目录并建立索引，不会复制、移动或修改音频文件。"),
        style: TextStyle(fontSize: 12, color: DorynthColors.text3),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          ElevatedButton.icon(
            onPressed: _localScanning ? null : () => unawaited(_addLocalRoot()),
            icon: const Icon(Icons.folder_open_outlined, size: 16),
            label: Text(tr("添加目录")),
          ),
          OutlinedButton.icon(
            onPressed: _localScanning
                ? null
                : () => unawaited(_showManualLocalRootDialog()),
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: Text(tr("手动输入路径")),
          ),
          OutlinedButton.icon(
            onPressed: _localScanning || enabledCount == 0
                ? null
                : () => unawaited(_scanLocalRoots(force: true)),
            icon: const Icon(Icons.refresh, size: 16),
            label: Text(tr("立即扫描")),
          ),
        ],
      ),
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(tr("启动时自动扫描")),
        value: _settings.localScanOnStartup,
        onChanged: (value) async {
          setState(() => _settings.localScanOnStartup = value);
          await _saveSettings();
          _settingsRevision.value++;
        },
      ),
      if (_localScanning) ...<Widget>[
        const SizedBox(height: 4),
        LinearProgressIndicator(
          value: _localScanProgress == null || _localScanProgress!.total <= 0
              ? null
              : _localScanProgress!.done / _localScanProgress!.total,
        ),
        Text(
          _localScanProgress == null
              ? tr("正在扫描…")
              : tr("正在扫描 {0} / {1}", [
                  _localScanProgress!.done,
                  _localScanProgress!.total,
                ]),
          style: TextStyle(fontSize: 11, color: DorynthColors.text3),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _localScanCancelRequested = true,
            icon: const Icon(Icons.cancel_outlined, size: 15),
            label: Text(tr("取消扫描")),
          ),
        ),
      ],
      if (roots.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            tr("尚未添加本地音乐目录"),
            style: TextStyle(fontSize: 12, color: DorynthColors.text3),
          ),
        ),
      for (final root in roots)
        Card(
          child: ListTile(
            dense: true,
            leading: const Icon(Icons.folder_outlined),
            title: Text(root.name),
            subtitle: Text(
              "${root.path}\n${tr("{0} 首 · 上次扫描 {1}", [root.songCount, _formatLocalScanTime(root.lastScanMs)])}",
              style: TextStyle(fontSize: 11, color: DorynthColors.text3),
            ),
            isThreeLine: true,
            trailing: Wrap(
              spacing: 2,
              children: <Widget>[
                Switch(
                  value: root.enabled,
                  onChanged: _localScanning
                      ? null
                      : (value) => unawaited(_setLocalRootEnabled(root, value)),
                ),
                IconButton(
                  tooltip: tr("立即扫描"),
                  icon: const Icon(Icons.refresh, size: 18),
                  onPressed: _localScanning || !root.enabled
                      ? null
                      : () => unawaited(_scanLocalRoots(force: true)),
                ),
                IconButton(
                  tooltip: tr("删除目录登记"),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: _localScanning
                      ? null
                      : () => unawaited(_deleteLocalRoot(root)),
                ),
              ],
            ),
          ),
        ),
      const Divider(),
    ];
  }

  Future<void> _addLocalRoot() async {
    try {
      final path = await getDirectoryPath();
      if (path == null || path.trim().isEmpty) return;
      await _addLocalRootPath(path);
    } catch (e) {
      _log("选择本地目录失败 ${e.toString().split("\n").first}");
      _showToast(tr("选择本地目录失败：{0}", [e.toString().split("\n").first]));
    }
  }

  Future<void> _showManualLocalRootDialog() async {
    final controller = TextEditingController();
    final path = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: DorynthColors.surface,
        title: Text(tr("添加目录")),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(fontSize: 12, color: DorynthColors.text),
          decoration: InputDecoration(
            labelText: tr("目录路径"),
            hintText: "/Users/music/Music",
            isDense: true,
          ),
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(tr("取消")),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: Text(tr("添加")),
          ),
        ],
      ),
    );
    controller.dispose();
    if (path == null || !mounted) return;
    await _addLocalRootPath(path);
  }

  Future<void> _addLocalRootPath(String rawPath) async {
    final path = normalizeLocalRootPath(rawPath);
    if (path.isEmpty) {
      _showToast(tr("目录路径为空"));
      return;
    }
    if (!Directory(path).existsSync()) {
      _showToast(tr("目录不存在：{0}", [path]));
      return;
    }
    if (_settings.localRoots.any((root) => root.path == path)) {
      _showToast(tr("本地目录已存在：{0}", [path]));
      return;
    }
    final root = LocalRoot(
      id: localRootId(path),
      path: path,
      name: defaultRootName(path),
    );
    setState(
      () => _settings.localRoots = <LocalRoot>[..._settings.localRoots, root],
    );
    await _saveSettings();
    _settingsRevision.value++;
    _showToast(tr("本地音乐目录已添加：{0}", [root.name]));
    await _scanLocalRoots();
  }

  Future<void> _setLocalRootEnabled(LocalRoot root, bool enabled) async {
    setState(() {
      _settings.localRoots = _settings.localRoots.map((item) {
        return item.id == root.id ? item.copyWith(enabled: enabled) : item;
      }).toList();
    });
    await _saveSettings();
    _settingsRevision.value++;
    await _scanLocalRoots();
  }

  Future<void> _deleteLocalRoot(LocalRoot root) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: DorynthColors.surface,
        title: Text(tr("删除本地目录登记？")),
        content: Text(tr("仅移除目录登记与索引，不会删除磁盘上的音乐文件。")),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(tr("取消")),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(tr("删除")),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _settings.localRoots = _settings.localRoots
          .where((item) => item.id != root.id)
          .toList();
    });
    await _saveSettings();
    _settingsRevision.value++;
    _showToast(tr("已移除本地目录登记：{0}", [root.name]));
    await _scanLocalRoots();
  }

  Future<void> _scanLocalRoots({bool force = false, bool quiet = false}) async {
    if (_localScanning || !mounted) return;
    final roots = _settings.localRoots;
    if (!roots.any((root) => root.enabled)) {
      try {
        await libraryDb.clearMetadata(serverId: localServerId);
        if (_activeLibrary == "local") {
          await _loadLocalLibrary(quiet: true);
        }
        if (!quiet) _showToast(tr("没有启用的本地目录"));
      } catch (e) {
        _log("清理本地曲库失败 ${e.toString().split("\n").first}");
        if (!quiet) {
          _showToast(tr("本地曲库读取失败"));
        }
      }
      return;
    }
    setState(() {
      _localScanning = true;
      _localScanCancelRequested = false;
      _localScanProgress = null;
    });
    _settingsRevision.value++;
    try {
      final scanner = LocalScanner(
        db: libraryDb,
        coverDir: LocalScanner.defaultCoverDir(),
      );
      final result = await scanner.scan(
        roots,
        force: force,
        onProgress: (progress) {
          if (mounted) setState(() => _localScanProgress = progress);
        },
        shouldCancel: () => _localScanCancelRequested,
      );
      final scannedMs = DateTime.now().millisecondsSinceEpoch;
      setState(() {
        _settings.localRoots = roots.map((root) {
          return root.copyWith(
            enabled: root.enabled,
            lastScanMs: root.enabled ? scannedMs : root.lastScanMs,
            songCount: root.enabled ? (result.rootStats[root.id] ?? 0) : 0,
          );
        }).toList();
      });
      await _saveSettings();
      _settingsRevision.value++;
      if (_activeLibrary == "local") await _loadLocalLibrary(quiet: true);
      if (!quiet) {
        _showToast(
          result.cancelled
              ? tr("扫描已取消")
              : tr("扫描完成 · 新增 {0} · 更新 {1} · 移除 {2}", [
                  result.added,
                  result.updated,
                  result.removed,
                ]),
        );
      }
      _log("本地扫描完成：${result.toJson()}");
    } catch (e) {
      _log("本地扫描失败 ${e.toString().split("\n").first}");
      if (!quiet) {
        _showToast(tr("本地扫描失败：{0}", [e.toString().split("\n").first]));
      }
    } finally {
      if (mounted) {
        setState(() {
          _localScanning = false;
          _localScanProgress = null;
        });
      }
      _settingsRevision.value++;
    }
  }

  Future<List<SongInfo>> _localAlbumTracks(AlbumInfo album) async {
    final rows = await libraryDb.readSongs("local");
    return rows
        .where((row) => (row["albumId"] ?? "").toString() == album.id)
        .map((row) => SongInfo.fromJson(row))
        .toList(growable: false);
  }

  Future<List<SongInfo>> _localGroupTracks(List<AlbumInfo> albums) async {
    if (albums.isEmpty) return const <SongInfo>[];
    final rows = await libraryDb.readSongs("local");
    return rows
        .where((row) {
          switch (_libraryGrouping) {
            case LibraryGrouping.artist:
              return (row["albumArtist"] ?? row["artist"]).toString() ==
                  _groupArtist;
            case LibraryGrouping.genre:
              return (row["genre"] ?? "").toString() == _groupGenre;
            case LibraryGrouping.year:
              return int.tryParse((row["year"] ?? 0).toString()) == _groupYear;
            case LibraryGrouping.all:
              return true;
          }
        })
        .map((row) => SongInfo.fromJson(row))
        .toList(growable: false);
  }

  Future<void> _searchLocal() async {
    final query = _navSearch.text.trim().toLowerCase();
    if (query.isEmpty) {
      setState(() {
        _localSearchActive = false;
        _localSearchSongs = const <SongInfo>[];
      });
      return;
    }
    final rows = await libraryDb.readSongs("local");
    final matches = rows
        .where((row) {
          return <String>[
            (row["title"] ?? "").toString(),
            (row["artist"] ?? "").toString(),
            (row["album"] ?? "").toString(),
            (row["genre"] ?? "").toString(),
            (row["path"] ?? "").toString(),
          ].any((value) => value.toLowerCase().contains(query));
        })
        .map((row) => SongInfo.fromJson(row))
        .toList(growable: false);
    if (!mounted) return;
    setState(() {
      _localSearchActive = true;
      _localSearchSongs = matches;
      _source = "local";
    });
  }

  List<Widget> _localLibraryWidgets() {
    if (_detailAlbum != null) return _albumDetailWidgets();
    final query = _navSearch.text.trim().toLowerCase();
    final source = query.isEmpty
        ? _albums
        : _albums.where((album) {
            return <String>[
              album.name,
              album.artist,
              album.genre,
            ].any((value) => value.toLowerCase().contains(query));
          }).toList();
    final albums = _filteredAlbums(source);
    final showIndex =
        _libraryGrouping != LibraryGrouping.all && !_hasGroupValue;
    if (_settings.localRoots.isEmpty) {
      return <Widget>[
        _libraryToolbar(),
        const SizedBox(height: 24),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.folder_open_outlined,
                size: 42,
                color: DorynthColors.text3,
              ),
              const SizedBox(height: 10),
              Text(
                tr("尚未添加本地音乐目录"),
                style: TextStyle(fontSize: 14, color: DorynthColors.text2),
              ),
              const SizedBox(height: 6),
              Text(
                tr("请先在设置中添加本地音乐目录。"),
                style: TextStyle(fontSize: 12, color: DorynthColors.text3),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => _settingsScreen(initialTab: 0),
                  ),
                ),
                icon: const Icon(Icons.settings_outlined, size: 16),
                label: Text(tr("添加目录")),
              ),
            ],
          ),
        ),
      ];
    }
    return <Widget>[
      _libraryToolbar(),
      Row(
        children: <Widget>[
          Expanded(child: _field(tr("搜索歌曲 / 专辑"), _navSearch)),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            onPressed: _busy ? null : () => unawaited(_searchLocal()),
            icon: const Icon(Icons.search),
            label: Text(tr("搜索")),
          ),
        ],
      ),
      const SizedBox(height: 8),
      if (_localSearchActive) ...<Widget>[
        Text(
          tr("搜索结果 · {0} 首 · {1} 张专辑", [
            _localSearchSongs.length,
            albums.length,
          ]),
          style: TextStyle(fontSize: 12, color: DorynthColors.text2),
        ),
        const SizedBox(height: 6),
        if (_localSearchSongs.isNotEmpty)
          _songListPanel(
            _localSearchSongs,
            onTap: (song) async {
              final index = _localSearchSongs.indexWhere(
                (s) => s.id == song.id,
              );
              if (index >= 0) {
                await _playSongList(_localSearchSongs, startIndex: index);
              }
            },
          ),
        const Divider(),
      ],
      if (showIndex) ...<Widget>[
        _libraryGroupingBar(),
        const SizedBox(height: 8),
        Text(tr("{0}索引 · 本地音乐", [_groupingLabel(_libraryGrouping)])),
        const Divider(),
        ..._libraryIndexWidgets(),
      ] else ...<Widget>[
        Row(
          children: <Widget>[
            OutlinedButton.icon(
              onPressed: _localScanning
                  ? null
                  : () => unawaited(_scanLocalRoots()),
              icon: const Icon(Icons.refresh, size: 15),
              label: Text(tr("立即扫描")),
            ),
            const SizedBox(width: 8),
            _libraryGroupingBar(),
          ],
        ),
        if (_hasGroupValue) ...<Widget>[
          _libraryBreadcrumb(),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.playlist_play)),
            title: Text(tr("展开「{0}」全部曲目", [_groupValueText])),
            subtitle: Text(tr("汇总当前分组的曲目，点击直接播放")),
            trailing: Icon(
              _expandedKey.toString().startsWith("group:")
                  ? Icons.expand_less
                  : Icons.expand_more,
            ),
            onTap: () => unawaited(_toggleGroup(albums)),
          ),
          _expandedTrackList(
            "group:${_groupingLabel(_libraryGrouping)}:$_groupValueText",
          ),
        ],
        const Divider(),
        Text(tr("专辑 {0} / {1} 张 · 本地音乐", [albums.length, _albums.length])),
        ..._albumCards(albums),
      ],
    ];
  }

  Widget _localPlaylistsScreen() {
    return Scaffold(
      appBar: AppBar(leading: dorynthBackLeading(), title: Text(tr("自建歌单"))),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.playlist_play,
                size: 44,
                color: DorynthColors.text3,
              ),
              const SizedBox(height: 12),
              Text(
                tr("本地曲库暂不支持服务端歌单"),
                style: TextStyle(fontSize: 15, color: DorynthColors.text2),
              ),
              const SizedBox(height: 6),
              Text(
                tr("本地曲库的队列与收藏仍可正常使用。"),
                style: TextStyle(fontSize: 12, color: DorynthColors.text3),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _playlistsScreen() {
    if (_activeLibrary == "local") return _localPlaylistsScreen();
    final isLms = _activeLibrary == "lms";
    return PlaylistScaffold(
      sourceLabel: isLms ? _settings.lmsName : _currentServerName,
      loadPlaylists: () async {
        if (isLms) {
          final target = _target;
          return target == null
              ? const <PlaylistInfo>[]
              : fetchLmsPlaylists(target, onError: _log);
        }
        final target = _navidromeTarget();
        return target == null
            ? const <PlaylistInfo>[]
            : fetchNavidromePlaylists(target, onError: _log);
      },
      loadTracks: (pl) async {
        if (isLms) {
          final target = _target;
          return target == null
              ? const <PlaylistEntry>[]
              : fetchLmsPlaylistTracks(target, pl.id, onError: _log);
        }
        final target = _navidromeTarget();
        return target == null
            ? const <PlaylistEntry>[]
            : fetchNavidromePlaylistTracks(target, pl.id, onError: _log);
      },
      createPlaylist: (name) async {
        if (isLms) {
          final target = _target;
          return target == null
              ? ""
              : createLmsPlaylist(target, name, onError: _log);
        }
        final target = _navidromeTarget();
        return target == null
            ? ""
            : createNavidromePlaylist(target, name, onError: _log);
      },
      renamePlaylist: (pl, name) async {
        if (isLms) {
          final target = _target;
          if (target == null) return false;
          return renameLmsPlaylist(target, pl.id, name, onError: _log);
        }
        final target = _navidromeTarget();
        if (target == null) return false;
        return renameNavidromePlaylist(target, pl.id, name, onError: _log);
      },
      deletePlaylist: (pl) async {
        if (isLms) {
          final target = _target;
          if (target == null) return false;
          return deleteLmsPlaylist(target, pl.id, onError: _log);
        }
        final target = _navidromeTarget();
        if (target == null) return false;
        return deleteNavidromePlaylist(target, pl.id, onError: _log);
      },
      removeTrack: (pl, entry) async {
        if (isLms) {
          final target = _target;
          if (target == null) return false;
          return removeLmsPlaylistTrack(
            target,
            pl.id,
            entry.index,
            onError: _log,
          );
        }
        final target = _navidromeTarget();
        if (target == null) return false;
        return removeNavidromePlaylistTrack(
          target,
          pl.id,
          entry.index,
          onError: _log,
        );
      },
      playAll: (songs) => _playPlaylistSongs(songs),
      playFrom: (songs, index) async {
        final playable = songs.where((s) => s.id.isNotEmpty).toList();
        if (playable.isEmpty) return;
        await _playSongList(
          playable,
          startIndex: index < 0
              ? 0
              : (index >= playable.length ? playable.length - 1 : index),
        );
      },
      onLog: _log,
    );
  }
}

import "dart:io";

import "package:dorynth/core/models.dart";
import "package:dorynth/local/roots.dart";
import "package:dorynth/navidrome/playback.dart";
import "package:flutter_test/flutter_test.dart";

void main() {
  group("音源分派契约（_isClientStream）", () {
    test("客户端播放语义统一覆盖 navidrome 与 local", () {
      final main = File("lib/main.dart").readAsStringSync();
      expect(
        main,
        contains(
          'bool get _isClientStream =>\n      _activeLibrary == "navidrome" || _activeLibrary == "local";',
        ),
        reason: "_isClientStream must include both client-stream libraries",
      );
      // _playSong must dispatch three ways, with local never hitting the
      // Navidrome HTTP path or the LMS squeezelite path.
      expect(
        main,
        contains(
          'if (_activeLibrary == "local") {\n      await _playLocalSong(song);',
        ),
      );
      expect(
        main,
        contains(
          '} else if (_isClientStream) {\n      await _playNavidromeSong(song);',
        ),
      );
      expect(main, contains('} else {\n      await _playLmsSong(song);'));
    });

    test("切换曲库清除上一个曲库的专辑详情与轨道", () {
      final main = File("lib/main.dart").readAsStringSync();
      final start = main.indexOf("Future<void> _switchLibrary(String id)");
      final end = main.indexOf("Future<void> _loadLmsAlbums(", start);
      expect(start, greaterThan(0));
      expect(end, greaterThan(start));
      final body = main.substring(start, end);
      expect(body, contains("_detailAlbum = null;"));
      expect(body, contains("_expandedKey = null;"));
      expect(body, contains("_expandedTracks = const <SongInfo>[];"));
      expect(body, contains("_songs = const <SongInfo>[];"));
      expect(body, contains('_albumNote = "";'));
      expect(body, contains('_artistBio = "";'));
    });

    test("最后一个本地目录停用或删除时清空本地快照与增量索引", () {
      final local = File("lib/home_local.dart").readAsStringSync();
      final start = local.indexOf("Future<void> _scanLocalRoots(");
      final end = local.indexOf(
        "Future<List<SongInfo>> _localAlbumTracks(",
        start,
      );
      expect(start, greaterThan(0));
      expect(end, greaterThan(start));
      final body = local.substring(start, end);
      expect(
        body,
        contains("await libraryDb.clearMetadata(serverId: localServerId);"),
      );
      expect(body, contains("await _loadLocalLibrary(quiet: true);"));
    });

    test("transport / DSP 关键路径不再用二元 navidrome 判断", () {
      final transport = File("lib/home_transport.dart").readAsStringSync();
      final dsp = File("lib/home_dsp.dart").readAsStringSync();
      for (final src in <String>[transport, dsp]) {
        expect(src, contains("_isClientStream"));
        expect(src, isNot(contains('_activeLibrary == "navidrome"')));
        expect(src, isNot(contains('_source == "navidrome"')));
        expect(src, isNot(contains('_source != "navidrome"')));
      }
      expect(transport, contains("await _skipClient(delta);"));
      expect(transport, contains("await _playSong(_songs[next]);"));
    });

    test("音频引擎 playLocalSong 复用 SoLoud 但不碰网络流与缓存键", () {
      final audio = File("lib/navidrome/audio.dart").readAsStringSync();
      expect(audio, contains("Future<void> playLocalSong({"));
      expect(
        audio,
        contains("await _applySourceRate(song.audio?.sampleRate ?? 0);"),
      );
      expect(audio, contains("await _ensureEngine();"));
      expect(audio, contains("cacheHit: false,"));
      // Method body must stop before _playLocal's network fallback section.
      final start = audio.indexOf("Future<void> playLocalSong({");
      final end = audio.indexOf("Future<bool> _playLocal(");
      expect(start, greaterThan(0));
      expect(end, greaterThan(start));
      final body = audio.substring(start, end);
      expect(body, isNot(contains("setPullBufferStream")));
      expect(body, isNot(contains("_cache.")));
      expect(body, isNot(contains("cacheKey")));
      expect(body, isNot(contains("streamUrl")));
    });

    test("file:// 封面统一走 FileImage，不喂给 NetworkImage", () {
      final main = File("lib/main.dart").readAsStringSync();
      final local = File("lib/home_local.dart").readAsStringSync();
      expect(local, contains('part of "main.dart";'));
      expect(local, contains('url.startsWith("file://")'));
      expect(local, contains("FileImage(file)"));
      expect(local, contains("dorynthCoverImageProvider(String url)"));
      // Every cover surface in main.dart routes through the shared helper.
      expect(main, contains("dorynthCoverImageProvider(url)"));
      expect(main, contains("dorynthCoverImageProvider(album.coverUrl)"));
    });

    test("main.dart part 契约包含 home_local.dart", () {
      final split = File("test/main_split_test.dart").readAsStringSync();
      expect(split, contains('"home_local.dart"'));
    });
  });

  group("本地曲目与队列复用", () {
    test("SongInfo JSON 往返保留绝对路径与稳定 id", () {
      const song = SongInfo(
        id: "local:abcd1234",
        title: "Kind of Blue",
        artist: "Miles Davis",
        album: "Kind of Blue",
        duration: 225,
        path: "/Users/music/FLAC/01 - So What.flac",
        size: 12345678,
        track: 1,
        disc: 1,
      );
      final back = SongInfo.fromJson(song.toJson());
      expect(back.id, song.id);
      expect(back.path, song.path);
      expect(back.size, song.size);
      expect(back.title, song.title);
    });

    test("稳定 id 不受标题变化影响，且不同路径不同 id", () {
      final a = "/Users/music/01 - So What.flac";
      final b = "/Users/music/02 - Freddie Freeloader.flac";
      expect(localSongId(a), localSongId(a));
      expect(localSongId(a), isNot(localSongId(b)));
      expect(localSongId(a), startsWith("local:"));
      expect(
        localAlbumId("Miles Davis", "Kind of Blue"),
        localAlbumId("Miles Davis", "Kind of Blue"),
      );
      expect(
        localAlbumId("Miles Davis", "Kind of Blue"),
        isNot(localAlbumId("John Coltrane", "Kind of Blue")),
      );
    });

    test("NavidromeQueue 可直接驱动本地队列的循环与顺序模式", () {
      expect(
        NavidromeQueue.nextIndex(
          current: 0,
          length: 3,
          mode: PlayMode.sequential,
        ),
        1,
      );
      expect(
        NavidromeQueue.nextIndex(current: 2, length: 3, mode: PlayMode.loopAll),
        0,
      );
      expect(
        NavidromeQueue.nextIndex(
          current: 2,
          length: 3,
          mode: PlayMode.sequential,
        ),
        -1,
      );
      // loopOne is enforced by SoLoud on the voice itself, so completion is
      // never reported and the queue handler never needs to advance.
      expect(
        NavidromeQueue.nextIndex(current: 0, length: 3, mode: PlayMode.loopAll),
        1,
      );
    });
  });
}

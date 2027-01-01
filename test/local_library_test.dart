import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:sqflite_common_ffi/sqflite_ffi.dart";

import "package:dorynth/core/library_db.dart";
import "package:dorynth/core/models.dart";
import "package:dorynth/core/settings.dart";
import "package:dorynth/local/roots.dart";

void main() {
  late Directory dir;
  late LibraryDb db;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync("dorynth_local_library_test_");
    db = LibraryDb(path: "${dir.path}/library.sqlite");
  });

  tearDown(() async {
    await db.close();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  group("LocalRoot 与稳定 ID", () {
    test("规范化路径、去尾斜杠、展开 ~ 并生成稳定 root/song id", () {
      final sub = Directory("${dir.path}/music");
      sub.createSync();
      final normSub = normalizeLocalRootPath(sub.path);
      final normalized = normalizeLocalRootPath("${sub.path}///");
      expect(normalized, normSub);
      expect(normalized.endsWith("/"), isFalse);
      expect(normalizeLocalRootPath("~"), Platform.environment["HOME"]);
      expect(normalizeLocalRootPath("  "), "");

      expect(localRootId(normalized), localRootId(normSub));
      expect(localRootId(normalized).startsWith("local-"), isTrue);
      expect(localSongId("${sub.path}/a.flac"),
          localSongId("${sub.path}/a.flac"));
      expect(localSongId("${sub.path}/a.flac"),
          isNot(localSongId("${sub.path}/b.flac")));
      expect(localAlbumId("甲", "同名专辑"),
          isNot(localAlbumId("乙", "同名专辑")));
    });

    test("解析重复路径与坏条目，默认展示名为最后一级目录", () {
      final root = LocalRoot.fromJson(<String, dynamic>{
        "path": dir.path,
        "enabled": false,
      });
      expect(root, isNotNull);
      final normDir = normalizeLocalRootPath(dir.path);
      expect(root!.id, localRootId(normDir));
      expect(root.name, normDir.split("/").last);
      expect(root.enabled, isFalse);

      final parsed = parseLocalRoots(<dynamic>[
        "bad",
        <String, dynamic>{"path": ""},
        root.toJson(),
        <String, dynamic>{"path": "${dir.path}/"},
      ]);
      expect(parsed.length, 1);
      expect(parsed.single.path, normDir);
    });
  });

  group("AppSettings.localRoots 持久化", () {
    test("JSON 往返保留目录登记，旧配置与坏条目安全降级", () {
      final normDir = normalizeLocalRootPath(dir.path);
      final root = LocalRoot(
        id: localRootId(normDir),
        path: normDir,
        name: "我的 HiFi",
        lastScanMs: 1234,
        songCount: 42,
      );
      final settings = AppSettings(localRoots: <LocalRoot>[root]);
      final back = AppSettings.fromJson(settings.toJson());
      expect(back.localRoots.length, 1);
      expect(back.localRoots.single.path, normDir);
      expect(back.localRoots.single.name, "我的 HiFi");
      expect(back.localRoots.single.songCount, 42);
      expect(back.localScanOnStartup, isTrue);

      final legacy = AppSettings.fromJson(<String, dynamic>{"lmsHost": "1.2.3.4"});
      expect(legacy.localRoots, isEmpty);
      expect(legacy.localScanOnStartup, isTrue);

      final bad = AppSettings.fromJson(<String, dynamic>{
        "localRoots": <dynamic>["oops", <String, dynamic>{"path": ""}, root.toJson()],
        "localScanOnStartup": false,
      });
      expect(bad.localRoots.length, 1);
      expect(bad.localScanOnStartup, isFalse);
    });
  });

  group("LibraryDb schema v2 与 local_files", () {
    test("v1 -> v2 升级保留服务器镜像并新增 local_files", () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final file = File("${dir.path}/v1.sqlite");
      final v1 = await databaseFactory.openDatabase(
        file.path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (d, v) async {
            await d.execute(
              "CREATE TABLE sync_meta (server_id TEXT PRIMARY KEY, scan_token TEXT NOT NULL DEFAULT '', "
              "last_sync_ms INTEGER NOT NULL DEFAULT 0, album_count INTEGER NOT NULL DEFAULT 0, "
              "song_count INTEGER NOT NULL DEFAULT 0)",
            );
            await d.execute(
              "CREATE TABLE albums (server_id TEXT NOT NULL, id TEXT NOT NULL, "
              "data TEXT NOT NULL, updated_ms INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (server_id, id))",
            );
            await d.execute(
              "CREATE TABLE songs (server_id TEXT NOT NULL, id TEXT NOT NULL, "
              "album_id TEXT NOT NULL DEFAULT '', data TEXT NOT NULL, PRIMARY KEY (server_id, id))",
            );
            await d.execute(
              "CREATE TABLE artists (server_id TEXT NOT NULL, id TEXT NOT NULL, "
              "data TEXT NOT NULL, PRIMARY KEY (server_id, id))",
            );
            await d.execute(
              "CREATE TABLE genres (server_id TEXT NOT NULL, name TEXT NOT NULL, "
              "data TEXT NOT NULL, PRIMARY KEY (server_id, name))",
            );
          },
        ),
      );
      await v1.insert("albums", <String, Object?>{
        "server_id": "nav-1",
        "id": "a1",
        "data": '{"id":"a1","name":"Existing"}',
        "updated_ms": 1,
      });
      await v1.insert("sync_meta", <String, Object?>{
        "server_id": "nav-1",
        "scan_token": "keep-me",
        "last_sync_ms": 100,
        "album_count": 1,
        "song_count": 0,
      });
      await v1.close();

      final upgraded = LibraryDb(path: file.path);
      try {
        expect((await upgraded.readAlbums("nav-1")).single["name"], "Existing");
        expect((await upgraded.syncState("nav-1"))!.scanToken, "keep-me");
        expect(await upgraded.readLocalFiles(), isEmpty);
      } finally {
        await upgraded.close();
      }
    });

    test("local_files 增量记录读写，local 快照与其他服务器隔离", () async {
      final navAlbum = AlbumInfo(id: "a-nav", name: "Server").toJson();
      final localAlbum = AlbumInfo(id: "local-album:1", name: "Local").toJson();
      await db.replaceServer("nav-1", albums: <Map<String, dynamic>>[navAlbum]);
      await db.replaceServer(
        localServerId,
        albums: <Map<String, dynamic>>[localAlbum],
        songs: <Map<String, dynamic>>[
          <String, dynamic>{
            ...SongInfo(
              id: localSongId("/tmp/a.flac"),
              title: "A",
              path: "/tmp/a.flac",
            ).toJson(),
            "albumId": "local-album:1",
          },
        ],
      );
      await db.upsertLocalFiles(<LocalFileRecord>[
        LocalFileRecord(
          path: "/tmp/a.flac",
          rootId: "local-1",
          mtimeMs: 1000,
          size: 2048,
          scannedMs: 2000,
        ),
      ]);

      final index = await db.readLocalFiles();
      expect(index.length, 1);
      expect(index["/tmp/a.flac"]!.matches(1000, 2048), isTrue);
      expect(index["/tmp/a.flac"]!.matches(1000, 9999), isFalse);
      expect((await db.readAlbums("nav-1")).single["id"], "a-nav");
      expect((await db.readAlbums(localServerId)).single["id"], "local-album:1");

      await db.clearMetadata(serverId: localServerId);
      expect(await db.readLocalFiles(), isEmpty);
      expect((await db.readAlbums(localServerId)).isEmpty, isTrue);
      expect((await db.readAlbums("nav-1")).single["id"], "a-nav");
    });
  });
}

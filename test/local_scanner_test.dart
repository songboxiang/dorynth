import "dart:convert";
import "dart:io";
import "dart:typed_data";

import "package:flutter_test/flutter_test.dart";

import "package:dorynth/core/library_db.dart";
import "package:dorynth/local/roots.dart";
import "package:dorynth/local/scanner.dart";

Uint8List _u32be(int v) => Uint8List.fromList([
      (v >> 24) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 8) & 0xFF,
      v & 0xFF,
    ]);
Uint8List _u32le(int v) => Uint8List.fromList([
      v & 0xFF,
      (v >> 8) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 24) & 0xFF,
    ]);
Uint8List _concat(List<List<int>> parts) =>
    Uint8List.fromList(parts.expand((e) => e).toList());
Uint8List _ascii(String s) => Uint8List.fromList(s.codeUnits);

Uint8List _flacBlock(int type, Uint8List data, {bool last = false}) =>
    _concat([
      [(last ? 0x80 : 0) | type, (data.length >> 16) & 0xFF,
        (data.length >> 8) & 0xFF, data.length & 0xFF],
      data,
    ]);

Uint8List _flacBytes({
  String title = "Song",
  String artist = "Artist",
  String album = "Album",
  String genre = "Jazz",
  int year = 2024,
  int track = 1,
  int sampleRate = 48000,
  int durationSec = 100,
  Uint8List? cover,
}) {
  final total = sampleRate * durationSec;
  final si = Uint8List(34);
  si[10] = (sampleRate >> 12) & 0xFF;
  si[11] = (sampleRate >> 4) & 0xFF;
  si[12] = ((sampleRate & 0x0F) << 4) | (1 << 1) | 1; // 2ch, 24bit
  si[13] = ((24 - 1) & 0x0F) << 4;
  si[14] = (total >> 24) & 0xFF;
  si[15] = (total >> 16) & 0xFF;
  si[16] = (total >> 8) & 0xFF;
  si[17] = total & 0xFF;

  final entries = <String>[
    "TITLE=$title",
    "ARTIST=$artist",
    "ALBUM=$album",
    "DATE=$year",
    "GENRE=$genre",
    "TRACKNUMBER=$track",
  ].map((e) => utf8.encode(e)).toList();
  final vorbis = _concat([
    _u32le(4),
    _ascii("test"),
    _u32le(entries.length),
    for (final e in entries) [..._u32le(e.length), ...e],
  ]);
  final parts = <List<int>>[_ascii("fLaC"), _flacBlock(0, si)];
  if (cover != null) {
    final mime = _ascii("image/jpeg");
    parts.add(_flacBlock(6, _concat([
      _u32be(3),
      _u32be(mime.length),
      mime,
      _u32be(0),
      List.filled(16, 0),
      _u32be(cover.length),
      cover,
    ])));
  }
  parts.add(_flacBlock(4, vorbis, last: true));
  return _concat(parts);
}

Future<File> _writeAudio(
  String path, {
  String title = "Song",
  String artist = "Artist",
  String album = "Album",
  String genre = "Jazz",
  int year = 2024,
  int track = 1,
  int durationSec = 100,
  Uint8List? cover,
}) async {
  final f = File(path);
  await f.parent.create(recursive: true);
  await f.writeAsBytes(_flacBytes(
    title: title,
    artist: artist,
    album: album,
    genre: genre,
    year: year,
    track: track,
    durationSec: durationSec,
    cover: cover,
  ));
  return f;
}

void main() {
  late Directory dir;
  late LibraryDb db;
  late String coverDir;
  late LocalScanner scanner;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync("dorynth_scanner_test_");
    db = LibraryDb(path: "${dir.path}/library.sqlite");
    coverDir = "${dir.path}/covers";
    scanner = LocalScanner(
      db: db,
      coverDir: coverDir,
      yieldControl: () async {},
    );
  });

  tearDown(() async {
    await db.close();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  LocalRoot root(String name, {bool enabled = true}) {
    final path = normalizeLocalRootPath("${dir.path}/$name");
    return LocalRoot(
      id: localRootId(path),
      path: path,
      name: name,
      enabled: enabled,
    );
  }

  test("全量扫描：解析、过滤、聚合与内嵌封面落盘", () async {
    final music = normalizeLocalRootPath("${dir.path}/music");
    final cover = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
    await _writeAudio("$music/Artist - One.flac",
        title: "第一首", artist: "甲", album: "同名专辑",
        genre: "Jazz", durationSec: 120, cover: cover);
    await _writeAudio("$music/Artist - Two.flac",
        title: "第二首", artist: "乙", album: "同名专辑",
        genre: "Rock", durationSec: 60);
    await File("$music/.hidden.flac").writeAsBytes(_flacBytes());
    await File("$music/readme.txt").writeAsString("ignored");
    await Directory("$music/__MACOSX").create(recursive: true);
    await _writeAudio("$music/__MACOSX/junk.flac");

    final progress = <LocalScanProgress>[];
    final result = await scanner.scan(
      <LocalRoot>[root("music")],
      onProgress: (p) => progress.add(p),
    );

    expect(result.added, 2);
    expect(result.skipped, 0);
    expect(result.songCount, 2);
    expect(result.albumCount, 2);
    expect(result.rootStats[root("music").id], 2);
    expect(progress.length, 2);
    expect(progress.last.done, 2);
    expect(progress.last.total, 2);

    final songs = await db.readSongs(localServerId);
    expect(songs.length, 2);
    expect(songs.map((s) => s["title"]), containsAll(<String>["第一首", "第二首"]));
    final first = songs.firstWhere((s) => s["title"] == "第一首");
    expect(first["path"], "$music/Artist - One.flac");
    expect(first["duration"], 120);
    expect(first["coverUrl"], startsWith("file://"));
    expect(File(first["coverUrl"].toString().replaceFirst("file://", "")).existsSync(), isTrue);

    final albums = await db.readAlbums(localServerId);
    expect(albums.length, 2);
    final a1 = albums.firstWhere((a) => a["name"] == "同名专辑" && a["artist"] == "甲");
    expect(a1["songCount"], 1);
    expect(a1["duration"], 120);
    expect(a1["genre"], "Jazz");
    expect(a1["year"], 2024);

    final artists = await db.readArtists(localServerId);
    expect(artists.map((a) => a["name"]), containsAll(<String>["甲", "乙"]));
    expect(artists.firstWhere((a) => a["name"] == "甲")["albumCount"], 1);

    final genres = await db.readGenres(localServerId);
    expect(genres.map((g) => g["name"]), containsAll(<String>["Jazz", "Rock"]));
    expect(genres.firstWhere((g) => g["name"] == "Jazz")["songCount"], 1);
  });

  test("增量扫描：未变跳过、变更重扫、消失清理、同目录封面", () async {
    final music = normalizeLocalRootPath("${dir.path}/music");
    final song = await _writeAudio("$music/one.flac", title: "原名");
    await File("$music/folder.jpg").writeAsBytes([0xFF, 0xD8, 0xFF]);

    final first = await scanner.scan(<LocalRoot>[root("music")]);
    expect(first.added, 1);
    final index = await db.readLocalFiles();
    expect(index[song.path]!.size, song.lengthSync());

    final second = await scanner.scan(<LocalRoot>[root("music")]);
    expect(second.skipped, 1);
    expect(second.added, 0);
    expect(second.updated, 0);

    // 内容改变：写入更长的标题使 size 变化
    await _writeAudio(song.path, title: "改名后的长标题");
    final third = await scanner.scan(<LocalRoot>[root("music")]);
    expect(third.updated, 1);
    expect((await db.readSongs(localServerId)).single["title"], "改名后的长标题");
    expect((await db.readSongs(localServerId)).single["coverUrl"], startsWith("file://"));

    await song.delete();
    final fourth = await scanner.scan(<LocalRoot>[root("music")]);
    expect(fourth.removed, 1);
    expect(await db.readSongs(localServerId), isEmpty);
    expect(await db.readLocalFiles(), isEmpty);
    expect((await db.syncState(localServerId))!.songCount, 0);
  });

  test("父子目录重叠时按最终路径去重，禁用目录会清掉其曲目", () async {
    final parent = normalizeLocalRootPath("${dir.path}/music");
    final child = normalizeLocalRootPath("${dir.path}/music/sub");
    await _writeAudio("$parent/a.flac", title: "A");
    await _writeAudio("$child/b.flac", title: "B");
    final parentRoot = root("music");
    final childRoot = LocalRoot(
      id: localRootId(child),
      path: child,
      name: "sub",
    );

    final result = await scanner.scan(<LocalRoot>[parentRoot, childRoot]);
    expect(result.songCount, 2);
    expect(result.rootStats[childRoot.id], 1);
    expect(result.rootStats[parentRoot.id], 1);

    final disabled = childRoot.copyWith(enabled: false);
    final second = await scanner.scan(<LocalRoot>[parentRoot, disabled]);
    expect(second.removed, 1);
    expect((await db.readSongs(localServerId)).map((s) => s["title"]), <String>["A"]);
  });

  test("取消扫描时已处理部分保持一致，剩余文件留待下次", () async {
    final music = normalizeLocalRootPath("${dir.path}/music");
    await _writeAudio("$music/a.flac", title: "A");
    await _writeAudio("$music/b.flac", title: "B");
    await _writeAudio("$music/c.flac", title: "C");
    var seen = 0;

    final result = await scanner.scan(
      <LocalRoot>[root("music")],
      shouldCancel: () {
        seen++;
        return seen > 1;
      },
    );
    expect(result.cancelled, isTrue);
    expect(result.added, 1);
    expect(result.songCount, 1);
    expect((await db.readSongs(localServerId)).single["title"], "A");
    expect((await db.readLocalFiles()).length, 1);
  });
}

import "dart:io";
import "dart:typed_data";

import "package:dorynth/core/atomic_io.dart";
import "package:dorynth/core/library_db.dart";
import "package:dorynth/core/models.dart";
import "package:dorynth/local/roots.dart";
import "package:dorynth/local/tags.dart";

class LocalScanProgress {
  const LocalScanProgress({
    required this.done,
    required this.total,
    this.currentPath = "",
  });

  final int done;
  final int total;
  final String currentPath;
}

class LocalScanResult {
  const LocalScanResult({
    required this.added,
    required this.updated,
    required this.removed,
    required this.skipped,
    required this.errors,
    required this.cancelled,
    required this.songCount,
    required this.albumCount,
    required this.rootStats,
  });

  final int added;
  final int updated;
  final int removed;
  final int skipped;
  final int errors;
  final bool cancelled;
  final int songCount;
  final int albumCount;

  /// rootId -> songCount, for writing back to LocalRoot settings.
  final Map<String, int> rootStats;

  bool get hasChanges => added > 0 || updated > 0 || removed > 0;

  Map<String, dynamic> toJson() => <String, dynamic>{
    "added": added,
    "updated": updated,
    "removed": removed,
    "skipped": skipped,
    "errors": errors,
    "cancelled": cancelled,
    "songCount": songCount,
    "albumCount": albumCount,
    "rootStats": rootStats,
  };
}

/// 只读扫描用户登记的本地目录；绝不写入用户音乐目录。
class LocalScanner {
  LocalScanner({
    required this.db,
    required this.coverDir,
    this.yieldControl = _defaultYield,
  });

  final LibraryDb db;
  final String coverDir;
  final Future<void> Function() yieldControl;

  static const supportedExtensions = <String>{
    ".flac",
    ".m4a",
    ".alac",
    ".mp3",
    ".wav",
    ".aiff",
    ".aif",
    ".ogg",
    ".opus",
  };

  static const skippedDirs = <String>{
    ".git",
    "__MACOSX",
    "node_modules",
    ".Trash",
    "System Volume Information",
  };

  static const sideCoverNames = <String>[
    "folder.jpg",
    "folder.jpeg",
    "folder.png",
    "cover.jpg",
    "cover.jpeg",
    "cover.png",
    "album.jpg",
    "album.jpeg",
    "album.png",
  ];

  static const int _maxSideCoverBytes = 8 * 1024 * 1024;

  static Future<void> _defaultYield() => Future<void>.delayed(Duration.zero);

  static String defaultCoverDir({String? home}) =>
      "${home ?? Platform.environment["HOME"] ?? ""}"
      "/Library/Application Support/Dorynth/LocalCovers";

  Future<LocalScanResult> scan(
    List<LocalRoot> roots, {
    bool force = false,
    void Function(LocalScanProgress)? onProgress,
    bool Function()? shouldCancel,
  }) async {
    // Disabled roots must be excluded even when covered by an enabled parent.
    final excludedDirs = <String>{
      for (final r in roots.where((r) => !r.enabled))
        normalizeLocalRootPath(r.path),
    }..removeWhere((p) => p.isEmpty);

    // Overlapping roots: longer (child) paths win, final path dedup.
    final enabled = roots.where((r) => r.enabled).toList()
      ..sort((a, b) => b.path.length.compareTo(a.path.length));
    final files = <String, String>{}; // path -> rootId
    for (final root in enabled) {
      final normalized = normalizeLocalRootPath(root.path);
      if (normalized.isEmpty) continue;
      await _collectFiles(
        normalized,
        root.id,
        files,
        yieldControl,
        excludedDirs,
      );
    }

    final existingIndex = await db.readLocalFiles();
    final existingSongs = await db.readSongs(localServerId);
    final songsByPath = <String, Map<String, dynamic>>{};
    for (final song in existingSongs) {
      final p = (song["path"] ?? "").toString();
      if (p.isNotEmpty && files.containsKey(p)) {
        songsByPath[p] = song;
      }
    }

    final ordered = files.entries.toList();
    final now = DateTime.now().millisecondsSinceEpoch;
    var done = 0, added = 0, updated = 0, skipped = 0, errors = 0;
    var cancelled = false;
    final pendingUpserts = <LocalFileRecord>[];

    for (final entry in ordered) {
      if (shouldCancel?.call() ?? false) {
        cancelled = true;
        break;
      }
      final path = entry.key;
      final rootId = entry.value;
      done++;
      onProgress?.call(
        LocalScanProgress(done: done, total: ordered.length, currentPath: path),
      );

      try {
        final file = File(path);
        final stat = file.statSync();
        final mtimeMs = stat.modified.millisecondsSinceEpoch;
        final size = stat.size;
        final old = existingIndex[path];
        final cached = songsByPath[path];
        if (!force &&
            old != null &&
            old.rootId == rootId &&
            old.matches(mtimeMs, size) &&
            cached != null) {
          skipped++;
        } else {
          final tag = parseLocalTags(path);
          final song = await _buildSong(path, size, tag);
          songsByPath[path] = song;
          pendingUpserts.add(
            LocalFileRecord(
              path: path,
              rootId: rootId,
              mtimeMs: mtimeMs,
              size: size,
              scannedMs: now,
            ),
          );
          if (old == null || cached == null) {
            added++;
          } else {
            updated++;
          }
        }
      } catch (_) {
        errors++;
      }

      if (done % 50 == 0) await yieldControl();
      if (pendingUpserts.length >= 200) {
        await db.upsertLocalFiles(pendingUpserts);
        pendingUpserts.clear();
      }
    }

    // Files that disappeared or whose root was removed/disabled.
    final removedPaths = <String>[];
    for (final oldPath in existingIndex.keys) {
      if (!files.containsKey(oldPath)) {
        removedPaths.add(oldPath);
        songsByPath.remove(oldPath);
      }
    }
    await db.deleteLocalFiles(removedPaths);
    await db.upsertLocalFiles(pendingUpserts);

    final snapshot = _aggregate(songsByPath, now);
    await db.replaceServer(
      localServerId,
      albums: snapshot.albums,
      songs: snapshot.songs,
      artists: snapshot.artists,
      genres: snapshot.genres,
      scanToken: "local-$now",
      lastSyncMs: now,
    );

    final rootStats = <String, int>{};
    for (final entry in files.entries) {
      if (songsByPath.containsKey(entry.key)) {
        rootStats[entry.value] = (rootStats[entry.value] ?? 0) + 1;
      }
    }
    return LocalScanResult(
      added: added,
      updated: updated,
      removed: removedPaths.length,
      skipped: skipped,
      errors: errors,
      cancelled: cancelled,
      songCount: songsByPath.length,
      albumCount: snapshot.albums.length,
      rootStats: rootStats,
    );
  }

  Future<void> _collectFiles(
    String rootPath,
    String rootId,
    Map<String, String> out,
    Future<void> Function() yieldControl,
    Set<String> excludedDirs,
  ) async {
    final pending = <String>[rootPath];
    var visited = 0;
    while (pending.isNotEmpty) {
      final dir = pending.removeLast();
      if (out.containsKey(dir)) continue;
      try {
        final entries = Directory(dir).listSync(followLinks: false);
        for (final entity in entries) {
          final name = _fileName(entity.path);
          if (name.startsWith(".") || skippedDirs.contains(name)) continue;
          if (entity is Directory) {
            if (excludedDirs.isNotEmpty &&
                excludedDirs.contains(normalizeLocalRootPath(entity.path))) {
              continue;
            }
            pending.add(entity.path);
          } else if (entity is File &&
              supportedExtensions.contains(_ext(entity.path))) {
            out.putIfAbsent(entity.path, () => rootId);
          }
        }
        visited++;
        if (visited % 50 == 0) await yieldControl();
      } catch (_) {
        // Unreadable directory: skip without aborting the whole scan.
      }
    }
  }

  Future<Map<String, dynamic>> _buildSong(
    String path,
    int size,
    LocalTagInfo tag,
  ) async {
    final artist = tag.artist.isNotEmpty ? tag.artist : "未知艺人";
    final albumArtist = tag.albumArtist.isNotEmpty ? tag.albumArtist : artist;
    final album = tag.album.isNotEmpty ? tag.album : "未知专辑";
    final title = tag.title.isNotEmpty ? tag.title : _baseName(path);
    final albumId = localAlbumId(albumArtist, album);
    final coverUrl = await _resolveCover(path, tag);
    final song = SongInfo(
      id: localSongId(path),
      title: title,
      artist: artist,
      album: album,
      duration: tag.durationSec,
      coverUrl: coverUrl,
      track: tag.track,
      disc: tag.disc,
      year: tag.year,
      genre: tag.genre,
      path: path,
      size: size,
    );
    return <String, dynamic>{
      ...song.toJson(),
      "albumId": albumId,
      "albumArtist": albumArtist,
    };
  }

  Future<String> _resolveCover(String path, LocalTagInfo tag) async {
    Uint8List? bytes;
    var mime = tag.coverMime;
    if (tag.coverBytes != null && tag.coverBytes!.isNotEmpty) {
      bytes = tag.coverBytes;
    } else {
      final dir = File(path).parent;
      for (final name in sideCoverNames) {
        final candidate = File("${dir.path}/$name");
        try {
          if (candidate.existsSync() &&
              candidate.lengthSync() <= _maxSideCoverBytes) {
            bytes = candidate.readAsBytesSync();
            mime = name.toLowerCase().endsWith(".png")
                ? "image/png"
                : "image/jpeg";
            break;
          }
        } catch (_) {}
      }
    }
    if (bytes == null || bytes.isEmpty) return "";
    final out = File("$coverDir/${localCoverCacheName(path, mime: mime)}");
    try {
      if (!out.existsSync() || out.lengthSync() != bytes.length) {
        // Atomic write: an interrupted scan must not leave a truncated image
        // that the UI then caches as broken artwork.
        await writeBytesAtomic(out.path, bytes);
      }
      return "file://${out.path}";
    } catch (_) {
      return "";
    }
  }
}

class _Snapshot {
  const _Snapshot({
    required this.albums,
    required this.songs,
    required this.artists,
    required this.genres,
  });

  final List<Map<String, dynamic>> albums;
  final List<Map<String, dynamic>> songs;
  final List<Map<String, dynamic>> artists;
  final List<Map<String, dynamic>> genres;
}

_Snapshot _aggregate(Map<String, Map<String, dynamic>> songsByPath, int now) {
  final albumAcc = <String, Map<String, dynamic>>{};
  final artistAcc = <String, Map<String, dynamic>>{};
  final genreAcc = <String, Map<String, dynamic>>{};

  for (final song in songsByPath.values) {
    final albumId = (song["albumId"] ?? "").toString();
    final artist = (song["artist"] ?? "").toString();
    final album = (song["album"] ?? "").toString();
    final genre = (song["genre"] ?? "").toString();
    final year = int.tryParse((song["year"] ?? 0).toString()) ?? 0;
    final duration = int.tryParse((song["duration"] ?? 0).toString()) ?? 0;
    final coverUrl = (song["coverUrl"] ?? "").toString();
    final albumArtist = (song["albumArtist"] ?? artist).toString();

    var acc = albumAcc[albumId];
    if (acc == null) {
      acc = <String, dynamic>{
        "id": albumId,
        "name": album,
        "artist": albumArtist,
        "artistId": "local-artist:${_hash(albumArtist)}",
        "coverUrl": coverUrl,
        "year": year,
        "genre": genre,
        "songCount": 0,
        "duration": 0,
        "updatedMs": now,
      };
      albumAcc[albumId] = acc;
    }
    acc["songCount"] = (acc["songCount"] as int) + 1;
    acc["duration"] = (acc["duration"] as int) + duration;
    if ((acc["year"] as int) <= 0 && year > 0) acc["year"] = year;
    if ((acc["genre"] as String).isEmpty && genre.isNotEmpty) {
      acc["genre"] = genre;
    }
    if ((acc["coverUrl"] as String).isEmpty && coverUrl.isNotEmpty) {
      acc["coverUrl"] = coverUrl;
    }

    if (artist.isNotEmpty) {
      final a = artistAcc.putIfAbsent(
        artist,
        () => <String, dynamic>{
          "id": "local-artist:${_hash(artist)}",
          "name": artist,
          "coverUrl": coverUrl,
          "albumCount": 0,
        },
      );
      if ((a["coverUrl"] as String).isEmpty && coverUrl.isNotEmpty) {
        a["coverUrl"] = coverUrl;
      }
    }
    if (genre.isNotEmpty) {
      final g = genreAcc.putIfAbsent(
        genre,
        () => <String, dynamic>{"name": genre, "albumCount": 0, "songCount": 0},
      );
      g["songCount"] = (g["songCount"] as int) + 1;
    }
  }

  // Artists and genres need distinct album counts.
  final albumArtists = <String, Set<String>>{};
  final albumGenres = <String, Set<String>>{};
  for (final song in songsByPath.values) {
    final albumId = (song["albumId"] ?? "").toString();
    final artist = (song["artist"] ?? "").toString();
    final genre = (song["genre"] ?? "").toString();
    if (artist.isNotEmpty) {
      albumArtists.putIfAbsent(artist, () => <String>{}).add(albumId);
    }
    if (genre.isNotEmpty) {
      albumGenres.putIfAbsent(genre, () => <String>{}).add(albumId);
    }
  }
  for (final entry in artistAcc.entries) {
    entry.value["albumCount"] = albumArtists[entry.key]?.length ?? 0;
  }
  for (final entry in genreAcc.entries) {
    entry.value["albumCount"] = albumGenres[entry.key]?.length ?? 0;
  }

  return _Snapshot(
    albums: albumAcc.values.map((m) => AlbumInfo.fromJson(m).toJson()).toList(),
    songs: songsByPath.values.toList(),
    artists: artistAcc.values
        .map((m) => ArtistInfo.fromJson(m).toJson())
        .toList(),
    genres: genreAcc.values.map((m) => GenreInfo.fromJson(m).toJson()).toList(),
  );
}

String _hash(String value) {
  // Stable short id derived from utf8 bytes, shared shape with localSongId.
  return localSongId(value).substring("local:".length);
}

String _ext(String path) {
  final i = path.lastIndexOf(".");
  return i >= 0 ? path.substring(i).toLowerCase() : "";
}

String _fileName(String path) => path.split("/").last;

String _baseName(String path) {
  final name = path.split("/").last;
  final dot = name.lastIndexOf(".");
  return dot > 0 ? name.substring(0, dot) : name;
}

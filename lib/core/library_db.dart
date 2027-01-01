import "dart:convert";
import "dart:io";

import "package:sqflite_common_ffi/sqflite_ffi.dart";

/// Test hook. Production lives in Application Support, next to settings.json:
/// the app always owns that directory, so the mirror cannot fail to open
/// because of a stale root-owned Caches folder. Deleting it forces a re-sync.
String? dorynthLibraryDbPathOverride;

const int libraryDbSchemaVersion = 2;

bool _ffiConfigured = false;

void _configureFfi() {
  if (_ffiConfigured) return;
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  _ffiConfigured = true;
}

/// A valid SQLite file starts with this exact 16-byte magic. Checking it
/// before opening avoids noisy engine errors for a truncated/corrupt mirror.
bool _hasSqliteHeader(File file) {
  if (!file.existsSync()) return false;
  try {
    final handle = file.openSync();
    final head = handle.readSync(16);
    handle.closeSync();
    return head.length == 16 &&
        head[0] == 0x53 &&
        head[1] == 0x51 &&
        head[2] == 0x4c &&
        head[3] == 0x69 &&
        head[4] == 0x74 &&
        head[5] == 0x65 &&
        head[6] == 0x20 &&
        head[7] == 0x66 &&
        head[8] == 0x6f &&
        head[9] == 0x72 &&
        head[10] == 0x6d &&
        head[11] == 0x61 &&
        head[12] == 0x74 &&
        head[13] == 0x20 &&
        head[14] == 0x33 &&
        head[15] == 0x00;
  } catch (_) {
    return false;
  }
}

class LibrarySyncState {
  const LibrarySyncState({
    required this.serverId,
    required this.scanToken,
    required this.lastSyncMs,
    required this.albumCount,
    required this.songCount,
  });

  final String serverId;
  final String scanToken;
  final int lastSyncMs;
  final int albumCount;
  final int songCount;

  bool get hasSynced => lastSyncMs > 0;

  Map<String, dynamic> toJson() => <String, dynamic>{
    "serverId": serverId,
    "scanToken": scanToken,
    "lastSyncMs": lastSyncMs,
    "albumCount": albumCount,
    "songCount": songCount,
  };

  static LibrarySyncState fromRow(Map<String, dynamic> row) => LibrarySyncState(
    serverId: (row["server_id"] ?? "").toString(),
    scanToken: (row["scan_token"] ?? "").toString(),
    lastSyncMs: int.tryParse((row["last_sync_ms"] ?? 0).toString()) ?? 0,
    albumCount: int.tryParse((row["album_count"] ?? 0).toString()) ?? 0,
    songCount: int.tryParse((row["song_count"] ?? 0).toString()) ?? 0,
  );
}

class LibraryDbStats {
  const LibraryDbStats({
    required this.albums,
    required this.songs,
    required this.artists,
    required this.genres,
    required this.servers,
    required this.bytes,
  });

  final int albums;
  final int songs;
  final int artists;
  final int genres;
  final int servers;
  final int bytes;

  Map<String, dynamic> toJson() => <String, dynamic>{
    "albums": albums,
    "songs": songs,
    "artists": artists,
    "genres": genres,
    "servers": servers,
    "bytes": bytes,
  };
}

/// A per-server entity mirror for library metadata. Cover art and audio are
/// deliberately NOT stored here: they have their own caches with their own
/// retention rules. The mirror is keyed by sync generation, not by wall clock:
/// if the server scan token has not changed, local rows are authoritative.
class LibraryDb {
  LibraryDb({String? path}) : _explicitPath = path;

  final String? _explicitPath;
  Database? _db;
  String? _openedPath;
  Future<Database>? _opening;

  String get path =>
      _explicitPath ??
      dorynthLibraryDbPathOverride ??
      "${Platform.environment["HOME"] ?? ""}/Library/Application Support/Dorynth/LibraryMirror/library.sqlite";

  Future<Database> _database() async {
    final existing = _db;
    if (existing != null && existing.isOpen && _openedPath == path) {
      return existing;
    }
    if (existing != null && existing.isOpen) {
      await existing.close();
      _db = null;
    }
    final opening = _opening;
    if (opening != null) return opening;
    final future = _open();
    _opening = future;
    try {
      return await future;
    } finally {
      _opening = null;
    }
  }

  Future<void> _quarantine(File file) async {
    try {
      if (file.existsSync()) {
        await file.rename(
          "$path.corrupt.${DateTime.now().millisecondsSinceEpoch}",
        );
      }
    } catch (_) {}
  }

  Future<Database> _open() async {
    _configureFfi();
    final file = File(path);
    await file.parent.create(recursive: true);
    // Pre-flight the magic so a corrupt mirror never reaches the engine.
    if (file.existsSync() && !_hasSqliteHeader(file)) {
      await _quarantine(file);
    }
    try {
      final db = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: libraryDbSchemaVersion,
          onConfigure: (d) async {
            await d.execute("PRAGMA foreign_keys = ON");
            // Scan and UI reads run concurrently; WAL plus a busy timeout
            // prevents spurious SQLITE_BUSY failures during incremental syncs.
            await d.execute("PRAGMA journal_mode = WAL");
            await d.execute("PRAGMA busy_timeout = 5000");
          },
          onCreate: _createSchema,
          // v1 -> v2 adds the local_files incremental scan index without
          // touching server mirrors.
          onUpgrade: (d, oldVersion, newVersion) async {
            if (oldVersion < 2) {
              await _createLocalFilesSchema(d);
            }
          },
        ),
      );
      _db = db;
      _openedPath = path;
      return db;
    } catch (_) {
      // A corrupt mirror must never break startup. Quarantine it and retry
      // once with an empty database; the next sync repopulates it.
      await _quarantine(file);
      final db = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: libraryDbSchemaVersion,
          onConfigure: (d) async {
            await d.execute("PRAGMA foreign_keys = ON");
            await d.execute("PRAGMA journal_mode = WAL");
            await d.execute("PRAGMA busy_timeout = 5000");
          },
          onCreate: _createSchema,
        ),
      );
      _db = db;
      _openedPath = path;
      return db;
    }
  }

  Future<void> _createSchema(Database db, int version) async {
    final batch = db.batch();
    batch.execute(
      "CREATE TABLE IF NOT EXISTS sync_meta ("
      "server_id TEXT PRIMARY KEY, "
      "scan_token TEXT NOT NULL DEFAULT '', "
      "last_sync_ms INTEGER NOT NULL DEFAULT 0, "
      "album_count INTEGER NOT NULL DEFAULT 0, "
      "song_count INTEGER NOT NULL DEFAULT 0)",
    );
    batch.execute(
      "CREATE TABLE IF NOT EXISTS albums ("
      "server_id TEXT NOT NULL, "
      "id TEXT NOT NULL, "
      "data TEXT NOT NULL, "
      "updated_ms INTEGER NOT NULL DEFAULT 0, "
      "PRIMARY KEY (server_id, id))",
    );
    batch.execute(
      "CREATE INDEX IF NOT EXISTS albums_server_idx ON albums (server_id)",
    );
    batch.execute(
      "CREATE TABLE IF NOT EXISTS songs ("
      "server_id TEXT NOT NULL, "
      "id TEXT NOT NULL, "
      "album_id TEXT NOT NULL DEFAULT '', "
      "data TEXT NOT NULL, "
      "PRIMARY KEY (server_id, id))",
    );
    batch.execute(
      "CREATE INDEX IF NOT EXISTS songs_album_idx ON songs (server_id, album_id)",
    );
    batch.execute(
      "CREATE TABLE IF NOT EXISTS artists ("
      "server_id TEXT NOT NULL, "
      "id TEXT NOT NULL, "
      "data TEXT NOT NULL, "
      "PRIMARY KEY (server_id, id))",
    );
    batch.execute(
      "CREATE INDEX IF NOT EXISTS artists_server_idx ON artists (server_id)",
    );
    batch.execute(
      "CREATE TABLE IF NOT EXISTS genres ("
      "server_id TEXT NOT NULL, "
      "name TEXT NOT NULL, "
      "data TEXT NOT NULL, "
      "PRIMARY KEY (server_id, name))",
    );
    batch.execute(
      "CREATE INDEX IF NOT EXISTS genres_server_idx ON genres (server_id)",
    );
    await batch.commit(noResult: true);
    await _createLocalFilesSchema(db);
  }

  Future<void> _createLocalFilesSchema(Database db) async {
    final batch = db.batch();
    batch.execute(
      "CREATE TABLE IF NOT EXISTS local_files ("
      "path TEXT PRIMARY KEY, "
      "root_id TEXT NOT NULL, "
      "mtime_ms INTEGER NOT NULL, "
      "size INTEGER NOT NULL, "
      "scanned_ms INTEGER NOT NULL)",
    );
    batch.execute(
      "CREATE INDEX IF NOT EXISTS local_files_root_idx ON local_files (root_id)",
    );
    await batch.commit(noResult: true);
  }

  /// Replace one server's snapshot atomically. Used by the first sync and by
  /// forced full re-sync; `keepIds` lets callers prune rows the server no
  /// longer reports while preserving rows refreshed incrementally.
  Future<void> replaceServer(
    String serverId, {
    required List<Map<String, dynamic>> albums,
    List<Map<String, dynamic>> songs = const <Map<String, dynamic>>[],
    List<Map<String, dynamic>> artists = const <Map<String, dynamic>>[],
    List<Map<String, dynamic>> genres = const <Map<String, dynamic>>[],
    String scanToken = "",
    int? lastSyncMs,
    Set<String>? albumIds,
    Set<String>? songIds,
    bool keepArtists = false,
    bool keepGenres = false,
  }) async {
    final db = await _database();
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final batch = txn.batch();
      batch.delete(
        "albums",
        where: "server_id = ?",
        whereArgs: <Object>[serverId],
      );
      batch.delete(
        "songs",
        where: "server_id = ?",
        whereArgs: <Object>[serverId],
      );
      if (!keepArtists) {
        batch.delete(
          "artists",
          where: "server_id = ?",
          whereArgs: <Object>[serverId],
        );
      }
      if (!keepGenres) {
        batch.delete(
          "genres",
          where: "server_id = ?",
          whereArgs: <Object>[serverId],
        );
      }
      for (final album in albums) {
        final id = (album["id"] ?? "").toString();
        if (id.isEmpty) continue;
        batch.insert("albums", <String, Object?>{
          "server_id": serverId,
          "id": id,
          "data": jsonEncode(album),
          "updated_ms": now,
        });
      }
      for (final song in songs) {
        final id = (song["id"] ?? "").toString();
        if (id.isEmpty) continue;
        batch.insert("songs", <String, Object?>{
          "server_id": serverId,
          "id": id,
          "album_id": (song["albumId"] ?? "").toString(),
          "data": jsonEncode(song),
        });
      }
      for (final artist in artists) {
        final id = (artist["id"] ?? "").toString();
        if (id.isEmpty) continue;
        batch.insert("artists", <String, Object?>{
          "server_id": serverId,
          "id": id,
          "data": jsonEncode(artist),
        });
      }
      for (final genre in genres) {
        final name = (genre["name"] ?? "").toString();
        if (name.isEmpty) continue;
        batch.insert("genres", <String, Object?>{
          "server_id": serverId,
          "name": name,
          "data": jsonEncode(genre),
        });
      }
      batch.insert("sync_meta", <String, Object?>{
        "server_id": serverId,
        "scan_token": scanToken,
        "last_sync_ms": lastSyncMs ?? now,
        "album_count": albumIds?.length ?? albums.length,
        "song_count": songIds?.length ?? songs.length,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await batch.commit(noResult: true);
    });
  }

  /// Upsert changed albums and optionally prune IDs absent from `keepIds`.
  /// Returns the number of albums written.
  Future<int> upsertAlbums(
    String serverId,
    List<Map<String, dynamic>> albums, {
    Set<String>? keepIds,
    String? scanToken,
    int? lastSyncMs,
  }) async {
    final db = await _database();
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final album in albums) {
        final id = (album["id"] ?? "").toString();
        if (id.isEmpty) continue;
        batch.insert("albums", <String, Object?>{
          "server_id": serverId,
          "id": id,
          "data": jsonEncode(album),
          "updated_ms": now,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      if (keepIds != null) {
        final existing = await txn.query(
          "albums",
          columns: <String>["id"],
          where: "server_id = ?",
          whereArgs: <Object>[serverId],
        );
        for (final row in existing) {
          final id = (row["id"] ?? "").toString();
          if (id.isNotEmpty && !keepIds.contains(id)) {
            batch.delete(
              "albums",
              where: "server_id = ? AND id = ?",
              whereArgs: <Object>[serverId, id],
            );
          }
        }
      }
      final state = await _readState(txn, serverId);
      final count = keepIds?.length ?? state?.albumCount ?? albums.length;
      batch.insert("sync_meta", <String, Object?>{
        "server_id": serverId,
        "scan_token": scanToken ?? state?.scanToken ?? "",
        "last_sync_ms": lastSyncMs ?? now,
        "album_count": count,
        "song_count": state?.songCount ?? 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await batch.commit(noResult: true);
    });
    return albums.length;
  }

  Future<LibrarySyncState?> _readState(
    DatabaseExecutor executor,
    String serverId,
  ) async {
    final rows = await executor.query(
      "sync_meta",
      where: "server_id = ?",
      whereArgs: <Object>[serverId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    try {
      return LibrarySyncState.fromRow(rows.first);
    } catch (_) {
      // A malformed sync row must not break library loading.
      return null;
    }
  }

  Future<LibrarySyncState?> syncState(String serverId) async {
    final db = await _database();
    return _readState(db, serverId);
  }

  /// Decode snapshot rows one by one; a single corrupt row is skipped instead
  /// of failing the whole library read.
  List<Map<String, dynamic>> _decodeRows(List<Map<String, Object?>> rows) {
    final out = <Map<String, dynamic>>[];
    for (final r in rows) {
      try {
        final decoded = jsonDecode((r["data"] ?? "{}").toString());
        if (decoded is Map<String, dynamic>) out.add(decoded);
      } catch (_) {}
    }
    return out;
  }

  Future<List<Map<String, dynamic>>> readAlbums(String serverId) async {
    final db = await _database();
    final rows = await db.query(
      "albums",
      columns: <String>["data"],
      where: "server_id = ?",
      whereArgs: <Object>[serverId],
      orderBy: "ROWID ASC",
    );
    return _decodeRows(rows);
  }

  Future<List<Map<String, dynamic>>> readSongs(
    String serverId, {
    String albumId = "",
  }) async {
    final db = await _database();
    final rows = await db.query(
      "songs",
      columns: <String>["data"],
      where: albumId.isEmpty
          ? "server_id = ?"
          : "server_id = ? AND album_id = ?",
      whereArgs: albumId.isEmpty
          ? <Object>[serverId]
          : <Object>[serverId, albumId],
      orderBy: "ROWID ASC",
    );
    return _decodeRows(rows);
  }

  Future<List<Map<String, dynamic>>> readArtists(String serverId) async {
    final db = await _database();
    final rows = await db.query(
      "artists",
      columns: <String>["data"],
      where: "server_id = ?",
      whereArgs: <Object>[serverId],
      orderBy: "ROWID ASC",
    );
    return _decodeRows(rows);
  }

  Future<List<Map<String, dynamic>>> readGenres(String serverId) async {
    final db = await _database();
    final rows = await db.query(
      "genres",
      columns: <String>["data"],
      where: "server_id = ?",
      whereArgs: <Object>[serverId],
      orderBy: "ROWID ASC",
    );
    return _decodeRows(rows);
  }

  /// Metadata only. Does not touch audio or lyrics caches.
  Future<int> clearMetadata({String? serverId}) async {
    final db = await _database();
    final where = serverId == null ? null : "server_id = ?";
    final args = serverId == null ? null : <Object>[serverId];
    var removed = 0;
    for (final table in <String>["songs", "albums", "artists", "genres"]) {
      removed += await db.delete(table, where: where, whereArgs: args);
    }
    await db.delete("sync_meta", where: where, whereArgs: args);
    if (serverId == null || serverId == localServerId) {
      await db.delete("local_files");
    }
    return removed;
  }

  /// Incremental scan index for local files: mtime + size + path.
  Future<Map<String, LocalFileRecord>> readLocalFiles() async {
    final db = await _database();
    final rows = await db.query("local_files");
    return <String, LocalFileRecord>{
      for (final r in rows)
        (r["path"] ?? "").toString(): LocalFileRecord.fromRow(r),
    };
  }

  Future<void> upsertLocalFiles(List<LocalFileRecord> rows) async {
    if (rows.isEmpty) return;
    final db = await _database();
    // Commit in bounded transactions so a huge scan never holds one long lock.
    const chunkSize = 200;
    for (var i = 0; i < rows.length; i += chunkSize) {
      final end = i + chunkSize < rows.length ? i + chunkSize : rows.length;
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (var j = i; j < end; j++) {
          final r = rows[j];
          batch.insert(
            "local_files",
            r.toMap(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    }
  }

  Future<int> deleteLocalFiles(Iterable<String> paths) async {
    final list = paths.where((p) => p.isNotEmpty).toList();
    if (list.isEmpty) return 0;
    final db = await _database();
    var removed = 0;
    const chunkSize = 200;
    for (var i = 0; i < list.length; i += chunkSize) {
      final end = i + chunkSize < list.length ? i + chunkSize : list.length;
      final chunk = list.sublist(i, end);
      removed += await db.transaction((txn) async {
        final batch = txn.batch();
        for (final path in chunk) {
          batch.delete(
            "local_files",
            where: "path = ?",
            whereArgs: <Object>[path],
          );
        }
        await batch.commit(noResult: true);
        return chunk.length;
      });
    }
    return removed;
  }

  Future<LibraryDbStats> stats() async {
    final db = await _database();
    Future<int> count(String table) async {
      final rows = await db.query(table, columns: <String>["COUNT(*) AS n"]);
      return int.tryParse((rows.first["n"] ?? 0).toString()) ?? 0;
    }

    final albums = await count("albums");
    final songs = await count("songs");
    final artists = await count("artists");
    final genres = await count("genres");
    final servers = await count("sync_meta");
    var bytes = 0;
    try {
      final file = File(path);
      if (file.existsSync()) bytes = file.lengthSync();
    } catch (_) {}
    return LibraryDbStats(
      albums: albums,
      songs: songs,
      artists: artists,
      genres: genres,
      servers: servers,
      bytes: bytes,
    );
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db != null && db.isOpen) await db.close();
  }
}

const String localServerId = "local";

/// One row of the local_files incremental scan index.
class LocalFileRecord {
  const LocalFileRecord({
    required this.path,
    required this.rootId,
    required this.mtimeMs,
    required this.size,
    required this.scannedMs,
  });

  final String path;
  final String rootId;
  final int mtimeMs;
  final int size;
  final int scannedMs;

  bool matches(int otherMtimeMs, int otherSize) =>
      mtimeMs == otherMtimeMs && size == otherSize;

  Map<String, Object?> toMap() => <String, Object?>{
    "path": path,
    "root_id": rootId,
    "mtime_ms": mtimeMs,
    "size": size,
    "scanned_ms": scannedMs,
  };

  static LocalFileRecord fromRow(Map<String, dynamic> row) => LocalFileRecord(
    path: (row["path"] ?? "").toString(),
    rootId: (row["root_id"] ?? "").toString(),
    mtimeMs: int.tryParse((row["mtime_ms"] ?? 0).toString()) ?? 0,
    size: int.tryParse((row["size"] ?? 0).toString()) ?? 0,
    scannedMs: int.tryParse((row["scanned_ms"] ?? 0).toString()) ?? 0,
  );
}

final LibraryDb libraryDb = LibraryDb();

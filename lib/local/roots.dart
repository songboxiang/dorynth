import "dart:convert";
import "dart:io";

import "package:crypto/crypto.dart";

/// 用户登记的一个本地音乐根目录。只保存登记信息，绝不复制或改动磁盘文件。
class LocalRoot {
  const LocalRoot({
    required this.id,
    required this.path,
    required this.name,
    this.enabled = true,
    this.lastScanMs = 0,
    this.songCount = 0,
  });

  final String id;
  final String path;
  final String name;
  final bool enabled;
  final int lastScanMs;
  final int songCount;

  LocalRoot copyWith({
    String? name,
    bool? enabled,
    int? lastScanMs,
    int? songCount,
  }) =>
      LocalRoot(
        id: id,
        path: path,
        name: name ?? this.name,
        enabled: enabled ?? this.enabled,
        lastScanMs: lastScanMs ?? this.lastScanMs,
        songCount: songCount ?? this.songCount,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        "id": id,
        "path": path,
        "name": name,
        "enabled": enabled,
        "lastScanMs": lastScanMs,
        "songCount": songCount,
      };

  static LocalRoot? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final path = normalizeLocalRootPath((raw["path"] ?? "").toString());
    if (path.isEmpty) return null;
    final id = (raw["id"] ?? "").toString();
    return LocalRoot(
      id: id.isEmpty ? localRootId(path) : id,
      path: path,
      name: (raw["name"] ?? "").toString().isEmpty
          ? defaultRootName(path)
          : raw["name"].toString(),
      enabled: raw["enabled"] != false,
      lastScanMs: _asInt(raw["lastScanMs"]),
      songCount: _asInt(raw["songCount"]),
    );
  }
}

/// 展开 ~、解析符号链接、去掉尾斜杠，得到稳定的规范化绝对路径。
/// 目录不存在时仍返回绝对路径（便于在扫描前展示或后续挂载恢复）。
String normalizeLocalRootPath(String raw) {
  var path = raw.trim();
  if (path.isEmpty) return "";
  if (path == "~" || path.startsWith("~/")) {
    final home = Platform.environment["HOME"] ?? "";
    path = path == "~" ? home : "$home${path.substring(1)}";
  }
  try {
    final dir = Directory(path);
    if (dir.existsSync()) {
      path = dir.resolveSymbolicLinksSync();
    } else if (File(path).existsSync()) {
      path = File(path).resolveSymbolicLinksSync();
    } else {
      // Resolve the nearest existing ancestor so symlinks such as
      // /var -> /private/var stay stable before and after a drive is mounted.
      final absolute = Directory(dir.absolute.path);
      var ancestor = absolute;
      final tail = <String>[];
      while (!ancestor.existsSync() &&
          ancestor.path != ancestor.parent.path) {
        tail.insert(0, _lastSegment(ancestor.path));
        ancestor = ancestor.parent;
      }
      if (ancestor.existsSync()) {
        final base = ancestor.resolveSymbolicLinksSync();
        path = tail.isEmpty ? base : "$base/${tail.join("/")}";
      } else {
        path = absolute.path;
      }
    }
  } catch (_) {
    try {
      path = Directory(path).absolute.path;
    } catch (_) {
      return "";
    }
  }
  while (path.length > 1 && path.endsWith("/")) {
    path = path.substring(0, path.length - 1);
  }
  return path;
}

String defaultRootName(String path) {
  final parts = path.split("/");
  for (var i = parts.length - 1; i >= 0; i--) {
    if (parts[i].isNotEmpty) return parts[i];
  }
  return "本地音乐";
}

String _sha1Hex(String value) => sha1.convert(utf8.encode(value)).toString();

String localRootId(String normalizedPath) =>
    "local-${_sha1Hex(normalizedPath).substring(0, 12)}";

/// 稳定歌曲 ID 与绝对路径绑定，标签改动不影响收藏与队列。
String localSongId(String normalizedPath) =>
    "local:${_sha1Hex(normalizedPath)}";

/// 专辑 ID 结合 albumArtist 与 album，防止不同艺人的同名专辑被合并。
String localAlbumId(String albumArtist, String album) =>
    "local-album:${_sha1Hex("$albumArtist\u0000$album")}";

/// 封面缓存文件名：按歌曲绝对路径哈希，避免覆盖与非法字符。
String localCoverCacheName(String normalizedPath, {String mime = ""}) =>
    mime.toLowerCase().contains("png")
        ? "${_sha1Hex(normalizedPath)}.png"
        : "${_sha1Hex(normalizedPath)}.jpg";

List<LocalRoot> parseLocalRoots(dynamic raw) {
  if (raw is! List) return const <LocalRoot>[];
  final seen = <String>{};
  final out = <LocalRoot>[];
  for (final item in raw) {
    final root = LocalRoot.fromJson(item);
    if (root == null || !seen.add(root.path)) continue;
    out.add(root);
  }
  return out;
}

List<Map<String, dynamic>> serializeLocalRoots(List<LocalRoot> roots) =>
    roots.map((r) => r.toJson()).toList();

int _asInt(dynamic v) => int.tryParse((v ?? 0).toString()) ?? 0;

String _lastSegment(String path) {
  final parts = path.split("/");
  for (var i = parts.length - 1; i >= 0; i--) {
    if (parts[i].isNotEmpty) return parts[i];
  }
  return "";
}

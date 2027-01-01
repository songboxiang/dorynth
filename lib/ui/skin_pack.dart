import "dart:convert";
import "dart:io";
import "dart:math" as math;

import "package:flutter/painting.dart" show Color;

import "theme_spec.dart";

/// Third-party skin packs (Phase 3).
///
/// A skin pack is a single `skin.json` file declaring the 11 core color
/// tokens of a [DorynthSkin] plus id/name/author/version metadata. Packs live
/// in `<dataDir>/skins/<id>.json`. Every field is validated at parse time so
/// a bad pack can never break the theme pipeline; derived interaction tokens
/// (hover fills, glows, scrims, hairlines) stay computed, so a pack can never
/// miss a token either.
class SkinPackException implements Exception {
  SkinPackException(this.message);

  final String message;

  @override
  String toString() => message;
}

const int skinPackSchemaVersion = 1;

const Set<String> skinPackBuiltinIds = <String>{
  "warm-black",
  "paper-light",
  "deep-blue",
};

/// The 11 mandatory color tokens; everything else a skin needs is derived.
const List<String> skinPackTokenKeys = <String>[
  "background",
  "surface",
  "surface2",
  "panel",
  "primary",
  "primaryDark",
  "gold",
  "text",
  "text2",
  "text3",
  "line",
];

final RegExp _skinPackIdRegExp = RegExp(r"^[a-z0-9][a-z0-9_-]{1,63}$");

/// Parse `#RRGGBB` / `#AARRGGBB`; returns null on anything else.
Color? parseSkinHexColor(String raw) {
  var s = raw.trim();
  if (s.startsWith("#")) s = s.substring(1);
  if (s.length != 6 && s.length != 8) return null;
  final v = int.tryParse(s, radix: 16);
  if (v == null) return null;
  return Color(s.length == 6 ? 0xFF000000 | v : v);
}

/// WCAG contrast ratio between two colors (1.0 .. 21.0).
double skinContrast(Color a, Color b) {
  double linear(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  double lum(Color c) =>
      0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b);
  final la = lum(a);
  final lb = lum(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

/// A validated pack: the skin plus display metadata the skin itself does not
/// carry (author/version), and its file path in the store.
class SkinPackInfo {
  const SkinPackInfo({
    required this.skin,
    required this.author,
    required this.version,
    required this.path,
  });

  final DorynthSkin skin;
  final String author;
  final String version;
  final String path;
}

/// Parse and fully validate a skin.json document. Throws [SkinPackException]
/// with a user-facing message on any problem. Unknown keys (annotations such
/// as `_说明`) are ignored for forward compatibility.
SkinPackInfo parseSkinPack(String jsonText, {String sourceName = "skin.json"}) {
  Object? decoded;
  try {
    decoded = jsonDecode(jsonText);
  } catch (_) {
    throw SkinPackException("$sourceName：不是有效的 JSON 文件");
  }
  if (decoded is! Map) {
    throw SkinPackException("$sourceName：顶层必须是 JSON 对象");
  }
  if (decoded["schema"] != "dorynth-skin") {
    throw SkinPackException("$sourceName：schema 必须是 \"dorynth-skin\"");
  }
  if (decoded["schemaVersion"] != skinPackSchemaVersion) {
    throw SkinPackException(
      "$sourceName：schemaVersion 必须是 $skinPackSchemaVersion",
    );
  }
  final id = decoded["id"];
  if (id is! String || !_skinPackIdRegExp.hasMatch(id)) {
    throw SkinPackException("$sourceName：id 必须是 2-64 位小写字母/数字/连字符/下划线");
  }
  if (skinPackBuiltinIds.contains(id)) {
    throw SkinPackException("$sourceName：id「$id」与内置皮肤冲突");
  }
  final name = decoded["name"];
  final author = decoded["author"];
  final version = decoded["version"];
  if (name is! String || name.trim().isEmpty) {
    throw SkinPackException("$sourceName：缺少皮肤名称 name");
  }
  if (author is! String || author.trim().isEmpty) {
    throw SkinPackException("$sourceName：缺少作者 author");
  }
  if (version is! String || version.trim().isEmpty) {
    throw SkinPackException("$sourceName：缺少版本号 version");
  }
  final dark = decoded["dark"];
  if (dark is! bool) {
    throw SkinPackException("$sourceName：dark 必须是 true 或 false");
  }
  final displayFamilyRaw = decoded["displayFamily"];
  final displayFamily = displayFamilyRaw is String ? displayFamilyRaw : "";
  final tokensRaw = decoded["tokens"];
  if (tokensRaw is! Map) {
    throw SkinPackException("$sourceName：缺少颜色表 tokens");
  }
  final tokens = <String, Color>{};
  for (final key in skinPackTokenKeys) {
    final raw = tokensRaw[key];
    if (raw is! String) {
      throw SkinPackException("$sourceName：tokens 缺少「$key」");
    }
    final color = parseSkinHexColor(raw);
    if (color == null) {
      throw SkinPackException(
        "$sourceName：tokens.$key 不是有效颜色（#RRGGBB 或 #AARRGGBB）",
      );
    }
    tokens[key] = color;
  }
  final contrast = skinContrast(tokens["text"]!, tokens["background"]!);
  if (contrast < 4.5) {
    throw SkinPackException(
      "$sourceName：正文与背景对比度 ${contrast.toStringAsFixed(2)}:1，低于 4.5:1 最低要求",
    );
  }
  final skin = DorynthSkin(
    id: id,
    name: name,
    dark: dark,
    displayFamily: displayFamily,
    background: tokens["background"]!,
    surface: tokens["surface"]!,
    surface2: tokens["surface2"]!,
    panel: tokens["panel"]!,
    primary: tokens["primary"]!,
    primaryDark: tokens["primaryDark"]!,
    gold: tokens["gold"]!,
    text: tokens["text"]!,
    text2: tokens["text2"]!,
    text3: tokens["text3"]!,
    line: tokens["line"]!,
  );
  return SkinPackInfo(
    skin: skin,
    author: author,
    version: version,
    path: sourceName,
  );
}

/// Disk store for third-party skin packs: one `<id>.json` per pack.
class SkinPackStore {
  SkinPackStore({String? dir, String? trashDir})
    : dir = dir ?? defaultDir(),
      trashDir = trashDir ?? defaultTrashDir();

  static String defaultDir({String? home}) =>
      "${home ?? Platform.environment["HOME"] ?? ""}"
      "/Library/Application Support/Dorynth/skins";

  static String defaultTrashDir({String? home}) =>
      "${home ?? Platform.environment["HOME"] ?? ""}/.Trash";

  final String dir;
  final String trashDir;

  /// Load every valid pack in [dir]; invalid or unknown files are skipped so
  /// one bad drop cannot break startup.
  List<SkinPackInfo> loadAll() {
    final d = Directory(dir);
    if (!d.existsSync()) return const <SkinPackInfo>[];
    final out = <SkinPackInfo>[];
    for (final entity in d.listSync()) {
      // Two pack layouts: a flat `<id>.json` file (the standard) and a
      // `<id>/skin.json` directory (reserved for packs that carry extra
      // assets such as fonts).
      File? packFile;
      String? source;
      if (entity is File && entity.path.endsWith(".json")) {
        packFile = entity;
        source = entity.uri.pathSegments.last;
      } else if (entity is Directory) {
        final candidate = File("${entity.path}/skin.json");
        if (candidate.existsSync()) {
          packFile = candidate;
          source = "${entity.uri.pathSegments.last}/skin.json";
        }
      }
      if (packFile == null || source == null) continue;
      try {
        final info = parseSkinPack(
          packFile.readAsStringSync(),
          sourceName: source,
        );
        out.add(
          SkinPackInfo(
            skin: info.skin,
            author: info.author,
            version: info.version,
            path: packFile.path,
          ),
        );
      } on SkinPackException {
        // Skip unreadable packs; the app keeps the built-in skins.
      }
    }
    out.sort((a, b) => a.skin.name.compareTo(b.skin.name));
    return out;
  }

  /// Validate [sourcePath] and copy it into the store as `<id>.json`,
  /// overwriting a previous version of the same pack.
  SkinPackInfo importFile(String sourcePath) {
    final f = File(sourcePath);
    if (!f.existsSync()) {
      throw SkinPackException("文件不存在：$sourcePath");
    }
    final info = parseSkinPack(f.readAsStringSync());
    Directory(dir).createSync(recursive: true);
    final dest = File("$dir/${info.skin.id}.json");
    f.copySync(dest.path);
    return SkinPackInfo(
      skin: info.skin,
      author: info.author,
      version: info.version,
      path: dest.path,
    );
  }

  /// Remove a pack by moving its file to the Trash (recoverable).
  void remove(String id) {
    // Support both layouts: a flat pack file or a pack directory.
    final FileSystemEntity victim;
    final file = File("$dir/$id.json");
    final packDir = Directory("$dir/$id");
    if (file.existsSync()) {
      victim = file;
    } else if (packDir.existsSync()) {
      victim = packDir;
    } else {
      return;
    }
    final trash = Directory(trashDir);
    if (trash.existsSync()) {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      try {
        victim.renameSync("${trash.path}/dorynth-skin-$id.$stamp");
        return;
      } on FileSystemException {
        // Fall through to unlink (e.g. Trash on another volume).
      }
    }
    victim.deleteSync(recursive: true);
  }

  /// A ready-to-edit template: valid on import out of the box.
  static const String templateJson = '''
{
  "schema": "dorynth-skin",
  "schemaVersion": 1,
  "_说明": "Dorynth 第三方皮肤包模板。修改 id/name/author/version 与 tokens 的 11 个颜色后即可导入。颜色格式：#RRGGBB 或 #AARRGGBB（带透明度）；正文 text 与背景 background 对比度不得低于 4.5:1。",
  "_token说明": {
    "background": "窗口底色",
    "surface": "卡片底色",
    "surface2": "次级表面（列表悬停等）",
    "panel": "玻璃面板底色，可带透明度",
    "primary": "主强调色（按钮/高亮）",
    "primaryDark": "强调色深色变体",
    "gold": "金色点缀",
    "text": "正文文字（对比度≥4.5）",
    "text2": "次级文字",
    "text3": "弱化文字",
    "line": "描边与分隔线"
  },
  "id": "my-skin",
  "name": "我的皮肤",
  "author": "你的名字",
  "version": "1.0.0",
  "dark": true,
  "displayFamily": "",
  "tokens": {
    "background": "#0F0E0C",
    "surface": "#161411",
    "surface2": "#1F1C18",
    "panel": "#E6171512",
    "primary": "#E3A45A",
    "primaryDark": "#8A5A22",
    "gold": "#EBC780",
    "text": "#F5F0E7",
    "text2": "#B8AF9F",
    "text3": "#7D7466",
    "line": "#2B2722"
  }
}
''';
}

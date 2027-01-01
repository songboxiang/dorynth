import "dart:convert";
import "dart:io";

import "package:flutter_test/flutter_test.dart";

import "package:flutter/painting.dart" show Color;

import "package:dorynth/ui/skin_pack.dart";

const String _validPack = '''
{
  "schema": "dorynth-skin",
  "schemaVersion": 1,
  "_说明": "unknown annotation keys must be ignored",
  "id": "test-pack",
  "name": "测试皮肤",
  "author": "tester",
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

Map<String, dynamic> _packMap() =>
    Map<String, dynamic>.from(jsonDecode(_validPack) as Map);

String _packJson(Map<String, dynamic> m) => jsonEncode(m);

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync("dorynth_skinpack_test");
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test("有效皮肤包解析成功，注解键被忽略", () {
    final info = parseSkinPack(_validPack);
    expect(info.skin.id, "test-pack");
    expect(info.skin.name, "测试皮肤");
    expect(info.skin.primary, const Color(0xFFE3A45A));
    expect(info.author, "tester");
    expect(info.version, "1.0.0");
  });

  test("8 位带透明度颜色可用", () {
    final m = _packMap();
    (m["tokens"] as Map)["panel"] = "#80161411";
    expect(parseSkinPack(_packJson(m)).skin.panel, const Color(0x80161411));
  });

  test("schema 与 schemaVersion 强校验", () {
    final m1 = _packMap()..["schema"] = "other-skin";
    expect(() => parseSkinPack(_packJson(m1)), throwsSkinPack());
    final m2 = _packMap()..["schemaVersion"] = 99;
    expect(() => parseSkinPack(_packJson(m2)), throwsSkinPack());
  });

  test("id 规则与内置冲突", () {
    final m1 = _packMap()..["id"] = "Bad_ID";
    expect(() => parseSkinPack(_packJson(m1)), throwsSkinPack());
    final m2 = _packMap()..["id"] = "a";
    expect(() => parseSkinPack(_packJson(m2)), throwsSkinPack());
    for (final builtinId in skinPackBuiltinIds) {
      final m = _packMap()..["id"] = builtinId;
      expect(() => parseSkinPack(_packJson(m)), throwsSkinPack());
    }
  });

  test("元数据缺失被拒绝", () {
    for (final key in <String>["name", "author", "version", "dark"]) {
      final m = _packMap()..remove(key);
      expect(
        () => parseSkinPack(_packJson(m)),
        throwsSkinPack(),
        reason: "missing $key must fail",
      );
    }
    final m = _packMap()..["dark"] = "yes";
    expect(() => parseSkinPack(_packJson(m)), throwsSkinPack());
  });

  test("颜色 token 缺失或格式错误被拒绝", () {
    final m1 = _packMap();
    (m1["tokens"] as Map).remove("gold");
    expect(() => parseSkinPack(_packJson(m1)), throwsSkinPack());
    final m2 = _packMap();
    (m2["tokens"] as Map)["gold"] = "#12345";
    expect(() => parseSkinPack(_packJson(m2)), throwsSkinPack());
    final m3 = _packMap();
    (m3["tokens"] as Map)["gold"] = "red";
    expect(() => parseSkinPack(_packJson(m3)), throwsSkinPack());
    expect(() => parseSkinPack("{ not json"), throwsSkinPack());
  });

  test("正文对比度低于 4.5 被拒绝", () {
    final m = _packMap();
    (m["tokens"] as Map)["text"] = "#161411"; // same as surface, ~1:1
    expect(() => parseSkinPack(_packJson(m)), throwsSkinPack());
  });

  test("skinContrast 数值合理", () {
    expect(
      skinContrast(const Color(0xFFFFFFFF), const Color(0xFF000000)),
      closeTo(21, 0.01),
    );
    expect(
      skinContrast(const Color(0xFF000000), const Color(0xFF000000)),
      closeTo(1, 0.01),
    );
  });

  test("loadAll 跳过无效文件并按名称排序", () {
    final store = SkinPackStore(dir: "${tmp.path}/skins");
    Directory(store.dir).createSync(recursive: true);
    final good = _packMap()
      ..["id"] = "bbb-pack"
      ..["name"] = "皮肤B";
    File("${store.dir}/z_broken.json").writeAsStringSync("{ not json");
    File("${store.dir}/a_note.txt").writeAsStringSync("ignore me");
    File("${store.dir}/m_good.json").writeAsStringSync(_packJson(good));
    final first = _packMap()
      ..["id"] = "aaa-pack"
      ..["name"] = "皮肤A";
    File("${store.dir}/n_first.json").writeAsStringSync(_packJson(first));
    final packs = store.loadAll();
    expect(packs.map((p) => p.skin.id).toList(), <String>[
      "aaa-pack",
      "bbb-pack",
    ]);
  });

  test("importFile 校验后复制并可覆盖更新", () {
    final store = SkinPackStore(dir: "${tmp.path}/skins");
    final src = File("${tmp.path}/drop.json");
    src.writeAsStringSync(_packJson(_packMap()));
    final pack = store.importFile(src.path);
    expect(pack.skin.id, "test-pack");
    expect(File("${store.dir}/test-pack.json").existsSync(), isTrue);

    final updated = _packMap()..["version"] = "2.0.0";
    File(src.path).writeAsStringSync(_packJson(updated));
    store.importFile(src.path);
    final packs = store.loadAll();
    expect(packs.length, 1);
    expect(packs.first.version, "2.0.0");
  });

  test("importFile 拒绝无效皮肤包", () {
    final store = SkinPackStore(dir: "${tmp.path}/skins");
    final src = File("${tmp.path}/bad.json");
    src.writeAsStringSync("{}");
    expect(() => store.importFile(src.path), throwsSkinPack());
  });

  test("remove 移入回收站可恢复", () {
    final trash = Directory("${tmp.path}/Trash")..createSync();
    final store = SkinPackStore(dir: "${tmp.path}/skins", trashDir: trash.path);
    final src = File("${tmp.path}/drop.json");
    src.writeAsStringSync(_packJson(_packMap()));
    store.importFile(src.path);
    final f = File("${store.dir}/test-pack.json");
    expect(f.existsSync(), isTrue);
    store.remove("test-pack");
    expect(f.existsSync(), isFalse);
    expect(trash.listSync().length, 1);
  });

  test("目录式皮肤包可被发现", () {
    final store = SkinPackStore(dir: "${tmp.path}/skins2");
    final packDir = Directory("${store.dir}/dir-pack")
      ..createSync(recursive: true);
    final m = _packMap()
      ..["id"] = "dir-pack"
      ..["name"] = "目录皮肤";
    File("${packDir.path}/skin.json").writeAsStringSync(_packJson(m));
    File("${packDir.path}/notes.txt").writeAsStringSync("x");
    final packs = store.loadAll();
    expect(packs.map((p) => p.skin.id), contains("dir-pack"));
  });

  test("remove 支持目录式皮肤包", () {
    final trash = Directory("${tmp.path}/Trash2")..createSync();
    final store = SkinPackStore(
      dir: "${tmp.path}/skins3",
      trashDir: trash.path,
    );
    final packDir = Directory("${store.dir}/dir-pack")
      ..createSync(recursive: true);
    final m = _packMap()
      ..["id"] = "dir-pack"
      ..["name"] = "目录皮肤";
    File("${packDir.path}/skin.json").writeAsStringSync(_packJson(m));
    store.remove("dir-pack");
    expect(packDir.existsSync(), isFalse);
    expect(trash.listSync().length, 1);
  });

  test("皮肤模板可被直接导入", () {
    final info = parseSkinPack(SkinPackStore.templateJson);
    expect(skinPackBuiltinIds.contains(info.skin.id), isFalse);
    expect(info.skin.id, "my-skin");
  });
}

Matcher throwsSkinPack() => throwsA(isA<SkinPackException>());

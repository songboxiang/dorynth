import "dart:convert";
import "dart:io";

import "package:flutter_test/flutter_test.dart";

import "package:dorynth/core/settings.dart";
import "package:dorynth/ui/theme_spec.dart";

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync("dorynth_settings_test");
    dorynthSettingsPathOverride = "${tmp.path}/settings.json";
  });

  tearDown(() {
    dorynthSettingsPathOverride = null;
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test("save 原子写：无 .tmp 残留，回读一致", () async {
    final store = SettingsStore();
    final s = AppSettings()..skinId = "deep-blue";
    await store.save(s);
    expect(File(dorynthSettingsPathOverride!).existsSync(), isTrue);
    expect(File("${dorynthSettingsPathOverride!}.tmp").existsSync(), isFalse);
    final loaded = store.load();
    expect(loaded.skinId, "deep-blue");
  });

  test("损坏的设置文件被隔离并回落默认", () {
    File(dorynthSettingsPathOverride!).writeAsStringSync("{ broken");
    final store = SettingsStore();
    final loaded = store.load();
    expect(loaded.skinId, DorynthSkins.defaultId);
    final corrupt = Directory(tmp.path)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains(".corrupt-"))
        .toList();
    expect(corrupt.length, 1);
    expect(corrupt.first.readAsStringSync(), "{ broken");
  });

  test("settings.json 写入 schemaVersion", () async {
    final store = SettingsStore();
    await store.save(AppSettings());
    final m = jsonDecode(
      File(dorynthSettingsPathOverride!).readAsStringSync(),
    ) as Map;
    expect(m["settingsSchemaVersion"], settingsSchemaVersion);
  });
}

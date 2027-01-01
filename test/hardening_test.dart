import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:dorynth/core/atomic_io.dart";
import "package:dorynth/core/services.dart";
import "package:dorynth/core/settings.dart";

void main() {
  test("writeStringAtomic 原子替换且不残留临时文件", () async {
    final dir = await Directory.systemTemp.createTemp("dorynth_atomic_");
    try {
      final path = "${dir.path}/a/b/data.json";
      await writeStringAtomic(path, "first");
      await writeStringAtomic(path, "second");
      expect(File(path).readAsStringSync(), "second");
      final leftovers = Directory(
        "${dir.path}/a/b",
      ).listSync().where((e) => e.path.contains(".tmp"));
      expect(leftovers, isEmpty);
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test("writeBytesAtomic 写入二进制并覆盖旧文件", () async {
    final dir = await Directory.systemTemp.createTemp("dorynth_bytes_");
    try {
      final path = "${dir.path}/cover.bin";
      await writeBytesAtomic(path, <int>[1, 2, 3]);
      await writeBytesAtomic(path, <int>[9, 8]);
      expect(File(path).readAsBytesSync(), <int>[9, 8]);
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test("readCreds 对损坏 JSON 返回空而不抛异常", () async {
    final dir = await Directory.systemTemp.createTemp("dorynth_creds_");
    try {
      final f = File("${dir.path}/creds.json");
      await f.writeAsString("{not json");
      expect(readCreds(f.path), isEmpty);
      await f.writeAsString("user=alice\npass=secret\n");
      expect(readCreds(f.path)["user"], "alice");
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test("SettingsStore 连续并发保存不互相截断，最后一次生效", () async {
    final dir = await Directory.systemTemp.createTemp("dorynth_settings_");
    try {
      final store = SettingsStore(path: "${dir.path}/settings.json");
      final a = AppSettings()..navHost = "a.example:4533";
      final b = AppSettings()..navHost = "b.example:4533";
      final c = AppSettings()..navHost = "c.example:4533";
      await Future.wait(<Future<void>>[
        store.save(a),
        store.save(b),
        store.save(c),
      ]);
      expect(store.load().navHost, "c.example:4533");
      final files = dir.listSync().map((e) => e.path).toList();
      expect(files.where((p) => p.contains(".tmp")), isEmpty);
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test("拖拽与网络加固守卫", () {
    final mainSrc = File("lib/main.dart").readAsStringSync();
    final transport = File("lib/home_transport.dart").readAsStringSync();
    final audio = File("lib/navidrome/audio.dart").readAsStringSync();
    final runner = File("lib/squeezelite/core_runner.dart").readAsStringSync();
    final cache = File("lib/navidrome/cache.dart").readAsStringSync();
    final updates = File("lib/core/updates.dart").readAsStringSync();
    final cover = File("lib/lms/cover.dart").readAsStringSync();

    // Drag: the thumb stays at the released position until seek completes,
    // and the time label follows the drag instead of the old position.
    expect(mainSrc, contains("onChangeStart"));
    expect(mainSrc, contains("dragSerial"));
    expect(mainSrc, contains("_displayPositionSeconds()"));
    expect(mainSrc, isNot(contains("formatDuration(_status.position)")));
    expect(transport, contains("dragSerial == _seekSerial"));
    expect(transport, contains("客户端 seek 失败"));

    // Navidrome audio: seek cannot yank the bar back, HTTP is bounded.
    expect(audio, contains("_seekHoldUntil"));
    expect(audio, contains("Future<bool> seek("));
    expect(audio, contains("_readLimitedBytes("));
    expect(audio, contains("_httpTimeout"));
    expect(audio, contains("引擎回退失败"));
    expect(audio, contains("engineSampleRate => _engineSampleRate"));

    // Subprocess / network / cache hardening.
    expect(runner, contains("identical(_process, p)"));
    expect(cache, contains("microsecondsSinceEpoch}.part"));
    expect(cache, contains("res.timeout(const Duration(seconds: 20))"));
    expect(updates, contains(r"$dest.part"));
    expect(cover, contains("_maxCoverBytes"));
    expect(cover, contains("codec.dispose()"));
  });
}

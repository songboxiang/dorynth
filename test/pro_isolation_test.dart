import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:dorynth/pro/contracts.dart";

class _StubLicense implements LicenseProvider {
  const _StubLicense({
    this.active = false,
    this.allowed = const <ProFeature>{},
  });

  final bool active;
  final Set<ProFeature> allowed;

  @override
  LicenseStatus status() =>
      LicenseStatus(active: active, plan: active ? "pro" : "community");

  @override
  bool allows(ProFeature feature) => active && allowed.contains(feature);
}

class _StubDsp implements DspProcessor {
  const _StubDsp();

  @override
  String get name => "stub";

  @override
  List<double> process(List<double> samples, int sampleRate) => samples;
}

void main() {
  setUp(() => ProRegistry.resetForTest());
  tearDown(() => ProRegistry.resetForTest());

  test("community build has no active Pro features", () {
    expect(ProRegistry.licenseStatus.active, isFalse);
    for (final f in ProFeature.values) {
      expect(ProRegistry.isAvailable(f), isFalse);
    }
    expect(ProRegistry.dsp(ProFeature.advancedDsp), isNull);
  });

  test("features require both a license and a registered binding", () {
    ProRegistry.install(license: const _StubLicense(active: true));
    expect(ProRegistry.isAvailable(ProFeature.advancedDsp), isFalse);

    ProRegistry.install(
      license: const _StubLicense(
        active: true,
        allowed: <ProFeature>{ProFeature.advancedDsp},
      ),
      bindings: const <ProFeatureBinding>[
        ProFeatureBinding(feature: ProFeature.advancedDsp, dsp: _StubDsp()),
      ],
    );
    expect(ProRegistry.isAvailable(ProFeature.advancedDsp), isTrue);
    expect(ProRegistry.dsp(ProFeature.advancedDsp), isNotNull);

    ProRegistry.install(
      license: const _StubLicense(active: false),
      bindings: const <ProFeatureBinding>[
        ProFeatureBinding(feature: ProFeature.advancedDsp, dsp: _StubDsp()),
      ],
    );
    expect(ProRegistry.isAvailable(ProFeature.advancedDsp), isFalse);
  });

  test("core never imports private pro implementations", () {
    final files = Directory("lib")
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith(".dart"));
    for (final file in files) {
      if (file.path.replaceAll(r"\", "/").contains("/pro/impl/")) {
        fail("private implementation under lib: ${file.path}");
      }
      final text = file.readAsStringSync();
      expect(
        text.contains('import "pro/impl/'),
        isFalse,
        reason: "${file.path} imports a private Pro implementation",
      );
      expect(
        text.contains("package:dorynth/pro/impl/"),
        isFalse,
        reason: "${file.path} imports a private Pro implementation",
      );
    }
  });

  group("意愿收集入口（验证用户与付费意愿，不锁功能）", () {
    test("关于页挂载支持与反馈入口", () {
      final main =
          File("lib/main.dart").readAsStringSync() +
          File("lib/home_settings.dart").readAsStringSync();
      final up = File("lib/home_upgrade.dart").readAsStringSync();
      expect(main, contains("..._supportWidgets(),"));
      expect(up, contains("List<Widget> _supportWidgets()"));
      expect(up, contains("class DorynthSupportLinks"));
    });

    test("投票入口指向功能征集 Issue，支持链接可配置", () {
      final up = File("lib/home_upgrade.dart").readAsStringSync();
      expect(up, contains("https://github.com/songboxiang/dorynth/issues/1"));
      expect(up, contains("kSupportUrl"));
      // 社区版不应把支持入口硬编码成付费墙/激活入口。
      expect(up, contains("不锁任何现有功能"));
    });

    test("入口为只读外链，未引入任何功能门禁", () {
      final up = File("lib/home_upgrade.dart").readAsStringSync();
      expect(up, contains('Process.run("open"'));
      // 支持入口里不出现 ProRegistry 守卫，不改变任何播放/DSP 行为。
      expect(
        up
            .split("class DorynthSupportLinks")
            .last
            .contains("ProRegistry.isAvailable"),
        isFalse,
      );
    });

    test("README 与发布说明包含支持与征集段落", () {
      final readme = File("README.md").readAsStringSync();
      final notes = File("docs/RELEASE_NOTES.md").readAsStringSync();
      expect(readme, contains("## 支持项目"));
      expect(readme, contains("所有功能永久免费"));
      expect(notes, contains("你希望下一个功能是什么"));
    });
  });
}

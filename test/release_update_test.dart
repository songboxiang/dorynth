import "dart:io";

import "package:dorynth/core/settings.dart";
import "package:dorynth/core/updates.dart";
import "package:flutter_test/flutter_test.dart";

const sampleAtom = '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Release notes from dorynth</title>
  <entry>
    <id>tag:github.com,2008:Repository/123/v2.15.6</id>
    <link rel="alternate" type="text/html" href="https://github.com/songboxiang/dorynth/releases/tag/v2.15.6"/>
    <title>v2.15.6</title>
    <content type="html">&lt;p&gt;fix&lt;/p&gt;</content>
  </entry>
</feed>''';

void main() {
  group("release tag parsing", () {
    test("prefers the alternate release tag link", () {
      expect(parseReleaseTag(sampleAtom), "v2.15.6");
    });

    test("falls back to the entry id when no tag link exists", () {
      const atom =
          '''<feed><entry><id>tag:github.com,2008:Repository/1/v3.2.1</id><title>v3.2.1</title></entry></feed>''';
      expect(parseReleaseTag(atom), "v3.2.1");
    });

    test("returns null for an empty feed", () {
      expect(parseReleaseTag("<feed></feed>"), isNull);
    });
  });

  group("real GitHub feed parsing", () {
    const realFeed = """<?xml version="1.0"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <updated>2026-12-02T05:18:38Z</updated>
  <entry>
    <id>tag:github.com,2008:Repository/123/465849682</id>
    <updated>2026-12-02T05:32:10Z</updated>
    <link rel="alternate" type="text/html" href="https://github.com/songboxiang/dorynth/releases/tag/v2.15.6"/>
    <title>Dorynth 2.15.6+52</title>
  </entry>
  <entry>
    <link rel="alternate" href="https://github.com/songboxiang/dorynth/releases/tag/v2.0.18"/>
    <title>v2.0.18</title>
  </entry>
</feed>""";

    test(
      "reads version from a release name that does not start with a digit",
      () {
        expect(parseReleaseVersion(realFeed), "2.15.6");
      },
    );

    test("reads tag from newest entry even when title is a release name", () {
      expect(parseReleaseTag(realFeed), "v2.15.6");
    });
  });

  group("release URL refresh rules", () {
    test("recognizes canonical Dorynth asset URLs as managed", () {
      const zip =
          "https://github.com/songboxiang/dorynth/releases/download/v3.0.2/Dorynth-3.0.2.zip";
      const sums =
          "https://github.com/songboxiang/dorynth/releases/download/v3.0.2/SHA256SUMS";
      expect(isManagedReleaseUrl(zip), isTrue);
      expect(isManagedReleaseUrl(sums), isTrue);
    });

    test("treats custom and legacy Sonora URLs as non-managed", () {
      expect(isManagedReleaseUrl("https://example.com/Dorynth.zip"), isFalse);
      const old =
          "https://github.com/songboxiang/sonora/releases/download/v2.16.1/Sonora-2.16.1.zip";
      expect(isManagedReleaseUrl(old), isFalse);
      expect(isLegacySonoraReleaseUrl(old), isTrue);
    });

    test("settings load drops legacy Sonora defaults but keeps custom URLs", () {
      final old = AppSettings.fromJson(const <String, dynamic>{
        "appZipUrl":
            "https://github.com/songboxiang/sonora/releases/download/v2.16.1/Sonora-2.16.1.zip",
        "appSumsUrl":
            "https://github.com/songboxiang/sonora/releases/download/v2.16.1/SHA256SUMS",
      });
      expect(old.appZipUrl, isEmpty);
      expect(old.appSumsUrl, isEmpty);

      final custom = AppSettings.fromJson(const <String, dynamic>{
        "appZipUrl": "https://mirror.example.com/Dorynth.zip",
        "appSumsUrl": "https://mirror.example.com/SHA256SUMS",
      });
      expect(custom.appZipUrl, "https://mirror.example.com/Dorynth.zip");
      expect(custom.appSumsUrl, "https://mirror.example.com/SHA256SUMS");
    });

    test("release notes box uses theme colors instead of fixed light grey", () {
      final s = File("lib/home_settings.dart").readAsStringSync();
      expect(s.contains("Colors.grey.shade200"), isFalse);
      expect(s.contains("DorynthColors.surface2"), isTrue);
    });
  });

  group("asset URL construction", () {
    test("builds canonical zip and sums URLs for a tagged release", () {
      final urls = appUrlsForTag("v2.15.6");
      expect(
        urls.zip,
        "https://github.com/songboxiang/dorynth/releases/download/v2.15.6/Dorynth-2.15.6.zip",
      );
      expect(
        urls.sums,
        "https://github.com/songboxiang/dorynth/releases/download/v2.15.6/SHA256SUMS",
      );
    });

    test("is tolerant of a leading v in the filename", () {
      final urls = appUrlsForTag("2.15.7");
      expect(urls.zip.endsWith("/Dorynth-2.15.7.zip"), isTrue);
    });
  });

  group("version comparison", () {
    test("compares numerically and ignores v prefix and build number", () {
      expect(compareUpdateVersions("v2.15.6", "2.15.5+51"), 1);
      expect(compareUpdateVersions("2.15.6+52", "v2.15.6"), 0);
      expect(compareUpdateVersions("2.0.18", "2.15.6+52"), -1);
      expect(compareUpdateVersions("2.16.0", "2.15.99"), 1);
      expect(compareUpdateVersions("10.0.0", "9.99.99"), 1);
    });
  });

  group("source guards", () {
    test("upgrade page shows check status and fills asset URLs", () {
      final files = <String>[
        "lib/main.dart",
        "lib/home_upgrade.dart",
      ].map((p) => File(p).readAsStringSync()).join("\n");
      expect(files.contains("_appCheckText"), isTrue);
      expect(files.contains('_appZipUrl.text = urls.zip'), isTrue);
      expect(files.contains("compareUpdateVersions(v, _appCurrent)"), isTrue);
    });

    test("normal GUI startup initializes upgrade page (versions not stuck at -)", () {
      final main =
          File("lib/main.dart").readAsStringSync() +
          File("lib/home_settings.dart").readAsStringSync();
      final up = File("lib/home_upgrade.dart").readAsStringSync();
      // main.dart arms the init; the part file runs it on interactive launches,
      // not only the headless autoUpdate path, so version rows don't stay "-".
      expect(main, contains("_armUpgradeInit(autoUpdate)"));
      expect(up, contains("void _armUpgradeInit(bool autoUpdate)"));
      expect(up, contains("if (dorynthHeadless || autoUpdate) return;"));
      expect(up, contains("unawaited(_initUpdates())"));
    });

    test("core verify extracts binary so install gate can open", () {
      final up = File("lib/home_upgrade.dart").readAsStringSync();
      // Without extractBinary: true, binaryPath stays empty and the
      // "install core" button is permanently disabled after a good verify.
      expect(up, contains("verifyCoreArchive("));
      expect(up, contains("extractBinary: true"));
    });

    test("upgrade actions surface visible feedback", () {
      final up = File("lib/home_upgrade.dart").readAsStringSync();
      final main = File("lib/main.dart").readAsStringSync() +
          File("lib/home_settings.dart").readAsStringSync();
      expect(up, contains("_actionStart(tr(\"下载并校验主体\"))"));
      expect(up, contains("_actionDone(tr(\"下载并校验核心\"))"));
      expect(up, contains("_actionFail(tr(\"安装替换主体\")"));
      // The feedback banner must actually be mounted on the upgrade page.
      expect(main, contains("_actionFeedbackWidget(),"));
    });

    test("publish script tags, creates release and uploads assets", () {
      final script = File("tool/publish_release.sh").readAsStringSync();
      expect(script.contains("git tag -a"), isTrue);
      expect(script.contains('releases/tags/\$TAG'), isTrue);
      expect(script.contains("-X POST"), isTrue);
      expect(script.contains("--data-binary @\"\$DIST/\$f\""), isTrue);
      expect(script.contains("--dry-run"), isTrue);
    });
  });
}

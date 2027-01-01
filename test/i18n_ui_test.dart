import "dart:io";

import "package:flutter_test/flutter_test.dart";
import "package:dorynth/core/library_db.dart";
import "package:dorynth/core/l10n.dart";
import "package:dorynth/core/lyric_cache.dart";
import "package:dorynth/core/metadata_cache.dart";
import "package:dorynth/core/settings.dart";
import "package:dorynth/main.dart";
import "package:dorynth/navidrome/cache.dart";

void main() {
  late Directory testHome;

  setUp(() {
    dorynthAutoRestore = false;
    testHome = Directory.systemTemp.createTempSync("dorynth-i18n-ui");
    dorynthSettingsPathOverride = "${testHome.path}/settings.json";
    dorynthCachePathOverride = "${testHome.path}/metadata.json";
    dorynthAudioCachePathOverride = "${testHome.path}/audio";
    dorynthLyricCachePathOverride = "${testHome.path}/lyrics.json";
    dorynthLibraryDbPathOverride = "${testHome.path}/library.sqlite";
    appLocaleNotifier.value = AppLocale.zh;
  });

  tearDown(() {
    appLocaleNotifier.value = AppLocale.zh;
    dorynthSettingsPathOverride = null;
    dorynthCachePathOverride = null;
    dorynthAudioCachePathOverride = null;
    dorynthLyricCachePathOverride = null;
    dorynthLibraryDbPathOverride = null;
    if (testHome.existsSync()) testHome.deleteSync(recursive: true);
  });

  testWidgets("switching locale updates the interface immediately", (tester) async {
    await tester.pumpWidget(const DorynthApp());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip("设置"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("外观"));
    await tester.pumpAndSettle();
    expect(find.text("界面语言"), findsWidgets);

    appLocaleNotifier.value = AppLocale.en;
    await tester.pumpAndSettle();
    expect(find.text("Interface Language"), findsWidgets);
    expect(find.text("Appearance"), findsWidgets);

    appLocaleNotifier.value = AppLocale.ja;
    await tester.pumpAndSettle();
    expect(find.text("表示言語"), findsWidgets);
    expect(find.text("外観"), findsWidgets);

    appLocaleNotifier.value = AppLocale.ko;
    await tester.pumpAndSettle();
    expect(find.text("인터페이스 언어"), findsWidgets);
    expect(find.text("모양"), findsWidgets);
    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
  });
}

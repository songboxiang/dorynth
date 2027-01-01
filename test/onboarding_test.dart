import "dart:convert";
import "dart:io";

import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

import "package:dorynth/core/l10n.dart";
import "package:dorynth/core/library_db.dart" show dorynthLibraryDbPathOverride;
import "package:dorynth/core/lyric_cache.dart"
    show dorynthLyricCachePathOverride;
import "package:dorynth/core/metadata_cache.dart" show dorynthCachePathOverride;
import "package:dorynth/navidrome/cache.dart"
    show dorynthAudioCachePathOverride;
import "package:dorynth/core/settings.dart";
import "package:dorynth/main.dart";

void main() {
  late Directory testHome;

  setUp(() {
    dorynthAutoRestore = false;
    dorynthOnboardingEnabled = true;
    testHome = Directory.systemTemp.createTempSync("dorynth-onboard");
    dorynthSettingsPathOverride = "${testHome.path}/settings.json";
    dorynthCachePathOverride = "${testHome.path}/metadata.json";
    dorynthAudioCachePathOverride = "${testHome.path}/audio";
    dorynthLyricCachePathOverride = "${testHome.path}/lyrics.json";
    dorynthLibraryDbPathOverride = "${testHome.path}/library.sqlite";
  });

  tearDown(() {
    dorynthOnboardingEnabled = Platform.environment["FLUTTER_TEST"] != "true";
    dorynthSettingsPathOverride = null;
    dorynthCachePathOverride = null;
    dorynthAudioCachePathOverride = null;
    dorynthLyricCachePathOverride = null;
    dorynthLibraryDbPathOverride = null;
    if (testHome.existsSync()) testHome.deleteSync(recursive: true);
  });

  group("settings.onboardingDone", () {
    test("fresh AppSettings shows the wizard", () {
      expect(AppSettings().onboardingDone, isFalse);
    });

    test("stored settings missing the key skip the wizard", () {
      final s = AppSettings.fromJson(<String, dynamic>{"localeCode": "zh"});
      expect(s.onboardingDone, isTrue);
    });

    test("JSON round-trip preserves the flag", () {
      final s = AppSettings()..onboardingDone = true;
      final restored = AppSettings.fromJson(s.toJson());
      expect(restored.onboardingDone, isTrue);
      final other = AppSettings.fromJson(
        jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>,
      );
      expect(other.onboardingDone, isTrue);
    });
  });

  group("first-run wizard", () {
    testWidgets("language switch applies immediately, skip finishes", (
      tester,
    ) async {
      OnboardingOutcome? outcome;
      appLocaleNotifier.value = AppLocale.zh;
      await tester.pumpWidget(
        MaterialApp(home: DorynthOnboarding(onFinished: (r) => outcome = r)),
      );
      await tester.pumpAndSettle();

      // Language cards show native names; switching to English updates the
      // UI text right away.
      expect(find.text("English"), findsOneWidget);
      expect(find.text("选择界面语言"), findsOneWidget);
      await tester.tap(find.text("English"));
      await tester.pumpAndSettle();
      expect(appLocaleNotifier.value, AppLocale.en);
      expect(find.text("选择界面语言"), findsNothing);
      expect(find.text("Choose your language"), findsOneWidget);

      // Advance to the library page, then skip.
      await tester.tap(find.text("Next"));
      await tester.pumpAndSettle();
      expect(find.text("Choose your music library"), findsOneWidget);
      await tester.tap(find.text("Skip for now"));
      await tester.pumpAndSettle();

      expect(outcome, isNotNull);
      expect(outcome!.locale, AppLocale.en);
      expect(outcome!.library, "lms");
      appLocaleNotifier.value = AppLocale.zh;
    });

    testWidgets("local library path is carried into the outcome", (
      tester,
    ) async {
      OnboardingOutcome? outcome;
      appLocaleNotifier.value = AppLocale.zh;
      await tester.pumpWidget(
        MaterialApp(home: DorynthOnboarding(onFinished: (r) => outcome = r)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text("下一步"));
      await tester.pumpAndSettle();
      await tester.tap(find.text("本地音乐"));
      await tester.pumpAndSettle();
      await tester.tap(find.text("下一步"));
      await tester.pumpAndSettle();
      await tester.tap(find.text("完成设置"));
      await tester.pumpAndSettle();
      expect(outcome, isNotNull);
      expect(outcome!.library, "local");
      appLocaleNotifier.value = AppLocale.zh;
    });
  });
}

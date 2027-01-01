import "dart:math" as math;

import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";

import "package:dorynth/core/settings.dart";
import "package:dorynth/ui/theme_spec.dart";

double _contrast(Color a, Color b) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  double lum(Color c) =>
      0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
  final l1 = lum(a);
  final l2 = lum(b);
  final hi = l1 > l2 ? l1 : l2;
  final lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  test("builtin skins are unique and readable", () {
    expect(DorynthSkins.builtin.length, 3);
    final ids = DorynthSkins.builtin.map((s) => s.id).toSet();
    expect(ids.length, 3);
    expect(ids, contains(DorynthSkins.defaultId));
    for (final s in DorynthSkins.builtin) {
      expect(s.name, isNotEmpty);
      expect(
        _contrast(s.text, s.background),
        greaterThan(4.5),
        reason: "${s.id} body text contrast",
      );
    }
  });

  test("unknown skin id falls back to the default skin", () {
    expect(DorynthSkins.byId("nope").id, DorynthSkins.defaultId);
    expect(DorynthSkins.byId(DorynthSkins.paperLight.id).id, "paper-light");
    expect(DorynthSkins.byId(DorynthSkins.deepBlue.id).id, "deep-blue");
  });

  test("skin controller applies and clamps ids", () {
    DorynthSkinController.use(DorynthSkins.deepBlue.id);
    expect(DorynthSkinController.current.id, "deep-blue");
    DorynthSkinController.use("bogus");
    expect(DorynthSkinController.current.id, DorynthSkins.defaultId);
    DorynthSkinController.use(DorynthSkins.defaultId);
    expect(DorynthSkinController.current.id, DorynthSkins.defaultId);
  });

  test("settings persist the chosen skin id", () {
    final s = AppSettings();
    s.skinId = "deep-blue";
    final round = AppSettings.fromJson(s.toJson());
    expect(round.skinId, "deep-blue");
    final missing = AppSettings.fromJson(<String, dynamic>{});
    expect(missing.skinId, DorynthSkins.defaultId);
  });
}

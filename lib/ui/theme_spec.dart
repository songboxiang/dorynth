import 'package:flutter/material.dart';

/// One complete token table = one skin. A skin declares only the 11 core
/// colors plus a display family; every derived interaction color (hover
/// fills, glows, scrims, hairlines, shadows) is computed from those, so a
/// built-in or third-party skin stays small and cannot miss a token.
@immutable
class DorynthSkin {
  final String id;
  final String name;
  final bool dark;

  /// Font family for display titles. Empty string = platform default, which
  /// reads as neutral/technical for cool-toned skins.
  final String displayFamily;

  final Color background;
  final Color surface;
  final Color surface2;
  final Color panel;
  final Color primary;
  final Color primaryDark;
  final Color gold;
  final Color text;
  final Color text2;
  final Color text3;
  final Color line;

  const DorynthSkin({
    required this.id,
    required this.name,
    required this.dark,
    required this.displayFamily,
    required this.background,
    required this.surface,
    required this.surface2,
    required this.panel,
    required this.primary,
    required this.primaryDark,
    required this.gold,
    required this.text,
    required this.text2,
    required this.text3,
    required this.line,
  });

  // ---- Derived interaction tokens (computed, not declared) ----

  Color _scrim(double alpha) => dark
      ? Colors.white.withValues(alpha: alpha)
      : Colors.black.withValues(alpha: alpha);

  /// Quiet hover fill on secondary controls (buttons, list tiles).
  Color get hoverFill => _scrim(0.08);

  /// Stronger hover fill / pressed state.
  Color get hoverFillStrong => _scrim(0.14);

  /// Hairline border on glass panels and prominent buttons.
  Color get hairline => _scrim(dark ? 0.08 : 0.06);

  /// Soft ripple / overlay behind the primary accent.
  Color get primaryRipple => primary.withValues(alpha: 0.15);

  /// Ambient glow behind the prominent transport button.
  Color get primaryGlow => primary.withValues(alpha: 0.25);

  /// Backdrop gradient scrims over blurred album art.
  Color get scrimStart => background.withValues(alpha: 0.78);
  Color get scrimEnd => background.withValues(alpha: 0.95);

  /// Floor shadow color for cards and panels.
  Color get shadow => dark
      ? Colors.black.withValues(alpha: 0.25)
      : Colors.black.withValues(alpha: 0.10);

  /// Album cover hover shadow (deeper than the resting floor shadow).
  Color get shadowLift => dark
      ? Colors.black.withValues(alpha: 0.45)
      : Colors.black.withValues(alpha: 0.18);

  /// Text/icon color on top of [primary] filled elements.
  Color get onPrimary => dark ? const Color(0xFF141210) : Colors.white;
}

/// Built-in skins. The warm-black listening room stays the default identity.
class DorynthSkins {
  static const String defaultId = "warm-black";

  /// 「听音室暖黑」— the original identity: warm near-black, one amber accent.
  static const DorynthSkin warmBlack = DorynthSkin(
    id: "warm-black",
    name: "听音室暖黑",
    dark: true,
    displayFamily: "Songti SC",
    background: Color(0xFF0F0E0C),
    surface: Color(0xFF161411),
    surface2: Color(0xFF1F1C18),
    panel: Color(0xE6171512),
    primary: Color(0xFFE3A45A),
    primaryDark: Color(0xFF8A5A22),
    gold: Color(0xFFEBC780),
    text: Color(0xFFF5F0E7),
    text2: Color(0xFFB8AF9F),
    text3: Color(0xFF7D7466),
    line: Color(0xFF2B2722),
  );

  /// 「纸白晨光」— light paper surfaces with a copper accent for daylight use.
  static const DorynthSkin paperLight = DorynthSkin(
    id: "paper-light",
    name: "纸白晨光",
    dark: false,
    displayFamily: "Songti SC",
    background: Color(0xFFFAF7F2),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFF1ECE3),
    panel: Color(0xE6FFFFFF),
    primary: Color(0xFFA86832),
    primaryDark: Color(0xFF7A4A1E),
    gold: Color(0xFF9A6D1F),
    text: Color(0xFF2B2722),
    text2: Color(0xFF6B6357),
    text3: Color(0xFF9A9184),
    line: Color(0xFFE3DCD0),
  );

  /// 「深空夜蓝」— cool deep-blue surfaces with a starlight accent.
  static const DorynthSkin deepBlue = DorynthSkin(
    id: "deep-blue",
    name: "深空夜蓝",
    dark: true,
    displayFamily: "",
    background: Color(0xFF0C0E14),
    surface: Color(0xFF12151D),
    surface2: Color(0xFF1A1E29),
    panel: Color(0xE612151D),
    primary: Color(0xFF6C8FFF),
    primaryDark: Color(0xFF2F4494),
    gold: Color(0xFF5FBFAE),
    text: Color(0xFFE8ECF6),
    text2: Color(0xFFA6AFC4),
    text3: Color(0xFF6B7386),
    line: Color(0xFF232838),
  );

  static const List<DorynthSkin> builtin = <DorynthSkin>[
    warmBlack,
    paperLight,
    deepBlue,
  ];

  /// Third-party packs loaded from the skins directory (Phase 3). Mutated by
  /// [SkinPackStore] consumers at startup and on import/delete; resolution
  /// order is builtin first, then custom, then the default fallback.
  static List<DorynthSkin> custom = <DorynthSkin>[];

  /// Resolve a skin id; unknown ids fall back to the default so a removed or
  /// corrupted setting never leaves the app themeless.
  static DorynthSkin byId(String id) {
    for (final skin in builtin) {
      if (skin.id == id) return skin;
    }
    for (final skin in custom) {
      if (skin.id == id) return skin;
    }
    return warmBlack;
  }
}

/// Global skin state. The MaterialApp sits inside a ValueListenableBuilder on
/// [skinId]; every rebuild re-derives the theme, so the DorynthColors facade
/// (which reads [current]) stays consistent without touching its call sites.
class DorynthSkinController {
  DorynthSkinController._();

  static final ValueNotifier<String> skinId = ValueNotifier<String>(
    DorynthSkins.defaultId,
  );

  static DorynthSkin get current => DorynthSkins.byId(skinId.value);

  static void use(String id) {
    skinId.value = DorynthSkins.byId(id).id;
  }
}

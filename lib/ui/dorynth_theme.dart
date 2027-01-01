import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'theme_spec.dart';

export 'theme_spec.dart' show DorynthSkin, DorynthSkins, DorynthSkinController;

/// Visual language: a listening room. Warm near-black surfaces, one amber
/// accent (the lamp of a hi-fi VU meter), serif display titles, hairline
/// rules. All tokens resolve through the active skin, so switching skins
/// re-colors the whole product without touching call sites.
class DorynthColors {
  // ---- Core tokens: facade over the active skin ----
  static Color get background => DorynthSkinController.current.background;
  static Color get surface => DorynthSkinController.current.surface;
  static Color get surface2 => DorynthSkinController.current.surface2;
  static Color get panel => DorynthSkinController.current.panel;
  static Color get primary => DorynthSkinController.current.primary;
  static Color get primaryDark => DorynthSkinController.current.primaryDark;
  static Color get gold => DorynthSkinController.current.gold;
  static Color get text => DorynthSkinController.current.text;
  static Color get text2 => DorynthSkinController.current.text2;
  static Color get text3 => DorynthSkinController.current.text3;
  static Color get line => DorynthSkinController.current.line;

  // ---- Derived interaction tokens ----
  static Color get hoverFill => DorynthSkinController.current.hoverFill;
  static Color get hoverFillStrong =>
      DorynthSkinController.current.hoverFillStrong;
  static Color get hairline => DorynthSkinController.current.hairline;
  static Color get primaryRipple => DorynthSkinController.current.primaryRipple;
  static Color get primaryGlow => DorynthSkinController.current.primaryGlow;
  static Color get scrimStart => DorynthSkinController.current.scrimStart;
  static Color get scrimEnd => DorynthSkinController.current.scrimEnd;
  static Color get shadow => DorynthSkinController.current.shadow;
  static Color get shadowLift => DorynthSkinController.current.shadowLift;
  static Color get onPrimary => DorynthSkinController.current.onPrimary;
}

/// Type scale. Nothing in the product goes below 11px; display titles use the
/// skin's display family (serif for warm/paper skins, platform sans for cool
/// skins) so long CJK album names read as editorial, not as a form.
class DorynthType {
  static String get displayFamily {
    final family = DorynthSkinController.current.displayFamily;
    return family.isEmpty ? "" : family;
  }

  static TextStyle get display => TextStyle(
    fontFamily: displayFamily.isEmpty ? null : displayFamily,
    fontWeight: FontWeight.w600,
    color: DorynthColors.text,
    height: 1.15,
    letterSpacing: -0.2,
  );
  static TextStyle displayOf(double size) => display.copyWith(fontSize: size);
  static TextStyle get wordmark => TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: DorynthColors.text,
    letterSpacing: 2.4,
  );
  static TextStyle get section => TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    color: DorynthColors.text3,
    letterSpacing: 1.6,
  );
  static TextStyle get caption =>
      TextStyle(fontSize: 11, color: DorynthColors.text3, letterSpacing: 0.2);
  static TextStyle get meta =>
      TextStyle(fontSize: 12, color: DorynthColors.text2);
  static TextStyle get body =>
      TextStyle(fontSize: 13, color: DorynthColors.text, height: 1.45);
}

/// AppBar leading pushed clear of the macOS traffic lights, which sit in the
/// same corner and otherwise swallow clicks meant for the back button.
Widget dorynthBackLeading() =>
    const Align(alignment: Alignment.centerRight, child: BackButton());

ThemeData dorynthTheme(DorynthSkin skin) {
  final scheme = ColorScheme.dark(
    primary: skin.primary,
    onPrimary: skin.onPrimary,
    secondary: skin.gold,
    surface: skin.surface,
    onSurface: skin.text,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: skin.background,
    cardColor: skin.surface,
    canvasColor: skin.background,
    primaryColor: skin.primary,
    hintColor: skin.text3,
    dividerColor: skin.line,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: skin.background,
      foregroundColor: skin.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: skin.primary,
      unselectedLabelColor: skin.text3,
      indicatorColor: skin.primary,
      dividerColor: skin.line,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: skin.surface2,
      selectedColor: skin.primary,
      disabledColor: skin.surface2,
      labelStyle: TextStyle(color: skin.text2, fontSize: 12),
      secondaryLabelStyle: TextStyle(
        color: skin.onPrimary,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      side: BorderSide.none,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: skin.surface2,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: skin.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: skin.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: skin.primary, width: 1.2),
      ),
    ),
    textTheme: TextTheme(
      bodyMedium: TextStyle(color: skin.text),
      bodySmall: TextStyle(color: skin.text2),
      titleMedium: TextStyle(color: skin.text),
      titleLarge: TextStyle(color: skin.text),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: skin.primary,
      inactiveTrackColor: skin.line,
      thumbColor: skin.primary,
      thumbShape: const RoundSliderThumbShape(
        enabledThumbRadius: 5,
        elevation: 0,
        pressedElevation: 0,
      ),
      trackHeight: 3,
      overlayColor: skin.primaryRipple,
      valueIndicatorColor: skin.primaryDark,
    ),
  );
}

/// Blurred album art behind the player. The blur is isolated in a
/// RepaintBoundary: status polling rebuilds the player several times a second
/// but must not re-run the 70px blur each time.
class DorynthBackdrop extends StatelessWidget {
  final ImageProvider? cover;
  const DorynthBackdrop({super.key, this.cover});

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (cover != null)
              ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 80, sigmaY: 80),
                child: Image(
                  image: cover!,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    DorynthColors.scrimStart,
                    DorynthColors.scrimEnd,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A quiet surface: skin-tinted fill, a hairline and a soft floor shadow.
class DorynthGlassPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  const DorynthGlassPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.radius = 16,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: DorynthColors.panel,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: DorynthColors.hairline, width: 0.8),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: DorynthColors.shadow,
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Album tile: the cover is the card. No box around it — just a deep shadow
/// that lifts on hover, the title underneath in two lines, artist in muted
/// grey. Hovering reveals a small play affordance in the corner.
class DorynthAlbumCard extends StatefulWidget {
  final String title;
  final String subtitle;
  final ImageProvider? cover;
  final bool selected;
  final VoidCallback onTap;
  const DorynthAlbumCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.cover,
    required this.selected,
    required this.onTap,
  });

  @override
  State<DorynthAlbumCard> createState() => _DorynthAlbumCardState();
}

class _DorynthAlbumCardState extends State<DorynthAlbumCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final cover = widget.cover;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _hover ? 1.015 : 1.0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: _hover
                            ? DorynthColors.shadowLift
                            : DorynthColors.shadow,
                        blurRadius: _hover ? 26 : 14,
                        offset: Offset(0, _hover ? 10 : 6),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        ColoredBox(color: DorynthColors.surface2),
                        if (cover != null)
                          Image(
                            image: cover,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                            errorBuilder: (_, __, ___) => Icon(
                              Icons.album,
                              color: DorynthColors.text3,
                              size: 36,
                            ),
                          )
                        else
                          Icon(
                            Icons.album,
                            color: DorynthColors.text3,
                            size: 36,
                          ),
                        if (widget.selected)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: DorynthColors.primary,
                                width: 2,
                              ),
                            ),
                          ),
                        if (_hover)
                          Positioned(
                            right: 10,
                            bottom: 10,
                            child: AnimatedOpacity(
                              opacity: _hover ? 1 : 0,
                              duration: const Duration(milliseconds: 160),
                              child: CircleAvatar(
                                radius: 18,
                                backgroundColor: DorynthColors.primary,
                                child: Icon(
                                  Icons.play_arrow,
                                  size: 20,
                                  color: DorynthColors.onPrimary,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                widget.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                  color: DorynthColors.text,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                widget.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: DorynthColors.text2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Round transport button. The prominent control is the only filled accent
/// element on screen; the others are near-invisible until hovered.
class DorynthRoundButton extends StatefulWidget {
  final IconData icon;
  final String? tooltip;
  final VoidCallback? onPressed;
  final bool prominent;
  final double size;
  const DorynthRoundButton({
    super.key,
    required this.icon,
    this.tooltip,
    this.onPressed,
    this.prominent = false,
    this.size = 46,
  });

  @override
  State<DorynthRoundButton> createState() => _DorynthRoundButtonState();
}

class _DorynthRoundButtonState extends State<DorynthRoundButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final prominent = widget.prominent;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedScale(
        scale: _hover && widget.onPressed != null ? 1.06 : 1.0,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        child: Tooltip(
          message: widget.tooltip ?? "",
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: prominent
                  ? DorynthColors.primary
                  : (_hover
                        ? DorynthColors.hoverFillStrong
                        : DorynthColors.hoverFill),
              border: prominent
                  ? Border.all(color: DorynthColors.hairline, width: 0.8)
                  : null,
              boxShadow: prominent
                  ? <BoxShadow>[
                      BoxShadow(
                        color: _hover
                            ? DorynthColors.primaryGlow
                            : DorynthColors.primary.withValues(alpha: 0.25),
                        blurRadius: _hover ? 26 : 20,
                        spreadRadius: 1,
                      ),
                    ]
                  : <BoxShadow>[
                      BoxShadow(color: DorynthColors.shadow, blurRadius: 10),
                    ],
            ),
            child: IconButton(
              icon: Icon(
                widget.icon,
                color: prominent ? DorynthColors.onPrimary : DorynthColors.text,
              ),
              iconSize: prominent ? widget.size * 0.52 : widget.size * 0.46,
              onPressed: widget.onPressed,
            ),
          ),
        ),
      ),
    );
  }
}

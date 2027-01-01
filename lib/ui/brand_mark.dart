import "dart:math" as math;

import "package:flutter/material.dart";

import "dorynth_theme.dart";

/// Compact animated brand mark for the header.
///
/// A slow orbiting arc around three small equalizer bars. It animates only
/// while [active] is true and the platform is not asking for reduced motion;
/// when idle it rests as a static glyph so an idle window costs no frames.
/// Colours resolve through the active skin, so the mark follows every theme.
class DorynthBrandMark extends StatefulWidget {
  const DorynthBrandMark({
    super.key,
    this.size = 22,
    this.active = false,
    this.color,
  });

  final double size;
  final bool active;

  /// Optional accent override; defaults to the active skin's primary colour.
  final Color? color;

  @override
  State<DorynthBrandMark> createState() => _DorynthBrandMarkState();
}

class _DorynthBrandMarkState extends State<DorynthBrandMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  bool _reduceMotion = false;
  bool? _running;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _sync();
  }

  @override
  void didUpdateWidget(covariant DorynthBrandMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _sync();
  }

  void _sync() {
    final run = widget.active && !_reduceMotion;
    if (_running == run) return;
    _running = run;
    if (run) {
      _pulse.repeat();
    } else {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.color ?? DorynthColors.primary;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) => CustomPaint(
              painter: _BrandMarkPainter(
                t: _pulse.value,
                active: widget.active && !_reduceMotion,
                accent: accent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  const _BrandMarkPainter({
    required this.t,
    required this.active,
    required this.accent,
  });

  final double t;
  final bool active;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 1.0;
    if (radius <= 0) return;
    final stroke = math.max(1.1, radius * 0.11);

    // Quiet outer ring.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke * 0.8
      ..color = accent.withValues(alpha: 0.20);
    canvas.drawCircle(c, radius, ring);

    // Orbiting arc: the moving element that makes the mark read as "live".
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke
      ..color = accent.withValues(alpha: active ? 0.95 : 0.62);
    final rect = Rect.fromCircle(center: c, radius: radius);
    final start = active
        ? -math.pi / 2 + t * 2 * math.pi
        : -math.pi * 0.78;
    canvas.drawArc(rect, start, math.pi * 0.58, false, arc);

    // Three mini equalizer bars, centred inside the ring.
    final barPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.4, radius * 0.17)
      ..color = accent;
    final spread = radius * 0.36;
    const phases = <double>[0.0, 0.30, 0.62];
    const speeds = <double>[2.0, 3.0, 2.0];
    const idle = <double>[0.52, 0.92, 0.68];
    final maxHalf = radius * 0.62;
    for (var i = 0; i < 3; i++) {
      final double factor;
      if (active) {
        final wave = math.sin(2 * math.pi * (speeds[i] * t + phases[i]));
        factor = (0.62 + 0.38 * wave).clamp(0.18, 1.0);
      } else {
        factor = idle[i];
      }
      final half = maxHalf * factor;
      final x = c.dx + (i - 1) * spread;
      canvas.drawLine(
        Offset(x, c.dy - half),
        Offset(x, c.dy + half),
        barPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_BrandMarkPainter oldDelegate) =>
      oldDelegate.t != t ||
      oldDelegate.active != active ||
      oldDelegate.accent != accent;
}

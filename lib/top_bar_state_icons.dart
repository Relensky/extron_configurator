import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'quiet_top_bar_buttons.dart';

// ============================================================================
// [TOP BAR STATES 1.71.28]: the top bar's buttons show when what they open
// is showing (Team, the Teams call log, the screenshot editor, the chat):
// the icon fills in and takes the accent colour, on a faint accent square.
// The screenshot button gives a quick shutter as it takes the picture, and
// the call log button rings when a new call lands in the log.
// ============================================================================

/// The accent an open button takes.
Color quietActiveColor(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return Theme.of(context).brightness == Brightness.dark
      ? Color.lerp(scheme.primary, Colors.white, 0.25)!
      : scheme.primary;
}

/// [quietTopBarButtonStyle], with the accent square behind it while
/// [active].
ButtonStyle quietTopBarActiveStyle(BuildContext context, bool active) {
  final base = quietTopBarButtonStyle(context);
  if (!active) return base;
  final accent = quietActiveColor(context);
  return base.copyWith(
    foregroundColor: WidgetStatePropertyAll(accent),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.pressed)) {
        return accent.withValues(alpha: 0.30);
      }
      if (states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.focused)) {
        return accent.withValues(alpha: 0.24);
      }
      return accent.withValues(alpha: 0.17);
    }),
  );
}

/// How long the open / closed change takes.
const Duration kQuietStateDuration = Duration(milliseconds: 180);

/// A [quietSymbol] that fills in and takes the accent colour while
/// [active], easing between the two.
class QuietStateSymbol extends StatelessWidget {
  final IconData icon;
  final bool active;
  final Color? color;
  final double size;
  const QuietStateSymbol(this.icon,
      {super.key, this.active = false, this.color, this.size = 22});

  @override
  Widget build(BuildContext context) {
    final idle = color ?? quietIconColor(context);
    final accent = quietActiveColor(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: active ? 1.0 : 0.0),
      duration: kQuietStateDuration,
      curve: Curves.easeOut,
      builder: (context, t, _) => Icon(icon,
          weight: 600,
          fill: t,
          size: size,
          color: Color.lerp(idle, accent, t)),
    );
  }
}

/// The screenshot button's camera. Each time [shots] goes up it gives a
/// shutter: the camera dips and a ring opens out from it and fades.
class ShutterSymbol extends StatefulWidget {
  final IconData icon;
  final int shots;
  final bool active;
  final double size;
  const ShutterSymbol(this.icon,
      {super.key, required this.shots, this.active = false, this.size = 22});

  @override
  State<ShutterSymbol> createState() => _ShutterSymbolState();
}

class _ShutterSymbolState extends State<ShutterSymbol>
    with SingleTickerProviderStateMixin {
  static const Duration duration = Duration(milliseconds: 420);
  late final AnimationController _c =
      AnimationController(vsync: this, duration: duration);

  @override
  void didUpdateWidget(covariant ShutterSymbol old) {
    super.didUpdateWidget(old);
    if (widget.shots > old.shots) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = quietActiveColor(context);
    return AnimatedBuilder(
      animation: _c,
      child: QuietStateSymbol(widget.icon,
          active: widget.active, size: widget.size),
      builder: (context, child) {
        final t = _c.value;
        // Down to 82% in the first third, back up by the end.
        final dip = t == 0
            ? 1.0
            : t < 0.3
                ? 1 - 0.18 * Curves.easeOut.transform(t / 0.3)
                : 0.82 + 0.18 * Curves.easeOut.transform((t - 0.3) / 0.7);
        return CustomPaint(
          foregroundPainter: t == 0 || t == 1
              ? null
              : _ShutterRingPainter(t, accent),
          child: Transform.scale(scale: dip, child: child),
        );
      },
    );
  }
}

class _ShutterRingPainter extends CustomPainter {
  final double t;
  final Color color;
  _ShutterRingPainter(this.t, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final grow = Curves.easeOutCubic.transform(t);
    final r = size.shortestSide * (0.30 + 0.42 * grow);
    final fade = t < 0.15 ? t / 0.15 : 1 - (t - 0.15) / 0.85;
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0 * (1 - 0.5 * grow)
          ..color = color.withValues(alpha: 0.85 * fade.clamp(0.0, 1.0)));
  }

  @override
  bool shouldRepaint(_ShutterRingPainter old) =>
      old.t != t || old.color != color;
}

/// The call log button's icon. When [rings] goes up (a new call in the log)
/// it rings - a quick shake that settles - and [unseen] calls since the log
/// was last opened show as a small count on its corner.
class RingingSymbol extends StatefulWidget {
  final IconData icon;
  final int rings;
  final int unseen;
  final bool active;
  final double size;
  const RingingSymbol(this.icon,
      {super.key,
      required this.rings,
      this.unseen = 0,
      this.active = false,
      this.size = 22});

  @override
  State<RingingSymbol> createState() => _RingingSymbolState();
}

class _RingingSymbolState extends State<RingingSymbol>
    with SingleTickerProviderStateMixin {
  static const Duration duration = Duration(milliseconds: 900);
  late final AnimationController _c =
      AnimationController(vsync: this, duration: duration);

  @override
  void didUpdateWidget(covariant RingingSymbol old) {
    super.didUpdateWidget(old);
    if (widget.rings > old.rings) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icon = QuietStateSymbol(widget.icon,
        active: widget.active, size: widget.size);
    final shaking = AnimatedBuilder(
      animation: _c,
      child: icon,
      builder: (context, child) {
        final t = _c.value;
        // Three back-and-forth swings, dying away.
        final angle =
            math.sin(t * math.pi * 6) * 0.35 * (1 - t) * (1 - t);
        // A little bigger while it rings.
        final grow = 1 + 0.12 * math.sin(math.pi * t);
        return Transform.scale(
            scale: grow, child: Transform.rotate(angle: angle, child: child));
      },
    );
    return Badge(
      isLabelVisible: widget.unseen > 0 && !widget.active,
      backgroundColor: const Color(0xFFE8710A),
      // White, so the count reads in the dark theme too (its default
      // there is a dark red, lost on the orange).
      textColor: Colors.white,
      offset: const Offset(5, -5),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      textStyle: const TextStyle(fontSize: 9, fontWeight: FontWeight.w700),
      label: Text(widget.unseen > 99 ? '99+' : '${widget.unseen}'),
      child: shaking,
    );
  }
}


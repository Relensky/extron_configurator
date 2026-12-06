import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

// ============================================================================
// [QUIET TOP BAR BUTTONS 1.71.23]: the hamburger and sidebar buttons at the
// top left, drawn the way the Claude desktop app draws its own: thin-line
// icons (drawn bold) on a small rounded square that only shows on
// hover or press - no round ink splash.
// ============================================================================

/// The icon colour these buttons use - full strength, for a bold look.
Color quietIconColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? Colors.white.withValues(alpha: 0.85)
        : Colors.black87;

/// [TOP BAR ICONS 1.71.25]: the top bar's other icons (connection cloud,
/// refresh, team, call log, screenshot) in the same style - Material
/// Symbols Rounded, in the buttons' colour unless [color] says otherwise.
/// Give [icon] a `Symbols.*_rounded` glyph.
/// [MATCHED 1.71.26]: 22 pt like the drawn menu / sidebar icons (24 looked
/// bigger than them), and at that size weight 600 matches their lines -
/// the user picked it from a preview beside them (500 looked thin there).
Widget quietSymbol(BuildContext context, IconData icon,
        {Color? color, double size = 22}) =>
    Icon(icon, weight: 600, size: size, color: color ?? quietIconColor(context));

/// [MATCHED 1.71.26]: the gap between neighbouring top bar buttons - the
/// same everywhere, so no pair looks crowded or stranded.
const double kQuietButtonGap = 4;

/// [TOUCH SIZE 1.71.26]: how big each of these buttons is - 34 with a mouse
/// (Windows, Mac), 44 on a touch screen (iPhone, iPad, Android): Apple's
/// minimum for a finger, the size the iPhone theme gave the top bar's
/// buttons in 1.71.13 ([EASIER TO PRESS]). The style below, the close
/// button's kept spot and the top bar's left-hand width all follow it.
double quietTopBarButtonSize() => switch (defaultTargetPlatform) {
      TargetPlatform.iOS || TargetPlatform.android => 44,
      _ => 34,
    };

/// The button look: a rounded square ([quietTopBarButtonSize]), filled
/// faintly only on hover / press. Pass to IconButton.style or
/// PopupMenuButton.style.
ButtonStyle quietTopBarButtonStyle(BuildContext context) {
  final on = Theme.of(context).colorScheme.onSurface;
  final side = quietTopBarButtonSize();
  return ButtonStyle(
    fixedSize: WidgetStatePropertyAll(Size(side, side)),
    minimumSize: WidgetStatePropertyAll(Size(side, side)),
    padding: const WidgetStatePropertyAll(EdgeInsets.zero),
    iconSize: const WidgetStatePropertyAll(22),
    foregroundColor: WidgetStatePropertyAll(quietIconColor(context)),
    shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      if (states.contains(WidgetState.pressed)) {
        return on.withValues(alpha: 0.12);
      }
      if (states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.focused)) {
        return on.withValues(alpha: 0.07);
      }
      return Colors.transparent;
    }),
    // The fill above is the feedback; no ripple or tint on top of it.
    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    splashFactory: NoSplash.splashFactory,
    visualDensity: VisualDensity.standard,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
}

// ----------------------------------------------------------------------------
// [CRISP ICONS 1.71.24]: drawn on the screen's own pixels.
//
// The icon fonts look sharp because their straight edges sit on whole
// device pixels. Lines drawn at fractional sizes and places (2.4 px thick at
// x.3) smear each edge over a half-lit row - the "hazy" look - and the app
// scale (Windows fit-to-monitor, Mac zoom) moves everything off the grid
// again. So these icons find, at paint time, where their box lands in device
// pixels (its global position x the view's pixel ratio, and the pixel ratio
// the app scale gives this subtree), round every stroke to whole device
// pixels and put every straight edge on a pixel boundary. On a Retina
// screen (iPhone, iPad, Mac) the grid is just finer. Diagonals (the menu's
// X) stay smoothed, as they are in the font.
// ----------------------------------------------------------------------------

/// Device-pixel snapping for one icon box, in the box's own coordinates.
class _Snap {
  /// The box's origin in device pixels, and device pixels per layout pixel.
  final double gx, gy, k;
  const _Snap(this.gx, this.gy, this.k);

  /// [w] layout pixels, made a whole number of device pixels (at least 1).
  double width(double w) => math.max(1.0, (w * k).roundToDouble()) / k;

  /// Where a stroke of [w] (already [width]ed) centred near [v] goes so its
  /// edges are on pixel boundaries - on x when [onX], else on y.
  double line(double v, double w, {required bool onX}) {
    final g = onX ? gx : gy;
    final wp = (w * k).round();
    final p = g + v * k;
    final snapped = wp.isOdd ? p.floorToDouble() + 0.5 : p.roundToDouble();
    return (snapped - g) / k;
  }

  /// An edge (of a fill) on the nearest pixel boundary.
  double edge(double v, {required bool onX}) {
    final g = onX ? gx : gy;
    return ((g + v * k).roundToDouble() - g) / k;
  }
}

typedef _SnappedPainter = void Function(Canvas canvas, Size size, _Snap snap);

/// A box of [size] that paints with [painter], snapped to device pixels.
/// [keyValues] says when it must repaint (the animation value, the colour).
class _SnappedIcon extends LeafRenderObjectWidget {
  final double size;
  final _SnappedPainter painter;
  final List<Object> keyValues;
  const _SnappedIcon(
      {required this.size, required this.painter, required this.keyValues});

  @override
  _RenderSnappedIcon createRenderObject(BuildContext context) =>
      _RenderSnappedIcon(size, painter, keyValues, _ratios(context));

  @override
  void updateRenderObject(
      BuildContext context, _RenderSnappedIcon renderObject) {
    renderObject.update(size, painter, keyValues, _ratios(context));
  }

  /// (device pixels per layout pixel here, device pixels per root logical
  /// pixel). The first includes the app scale; the second is the view's.
  static (double, double) _ratios(BuildContext context) {
    double view = 1;
    try {
      view = View.of(context).devicePixelRatio;
    } catch (_) {}
    final here = MediaQuery.maybeDevicePixelRatioOf(context);
    return (here ?? view, view);
  }
}

class _RenderSnappedIcon extends RenderBox {
  double _size;
  _SnappedPainter _painter;
  List<Object> _keys;
  (double, double) _ratios;

  _RenderSnappedIcon(this._size, this._painter, this._keys, this._ratios);

  void update(double size, _SnappedPainter painter, List<Object> keys,
      (double, double) ratios) {
    _painter = painter;
    if (size != _size) {
      _size = size;
      markNeedsLayout();
    }
    if (!listEquals(keys, _keys) || ratios != _ratios) {
      _keys = keys;
      _ratios = ratios;
      markNeedsPaint();
    }
  }

  @override
  void performLayout() => size = constraints.constrain(Size.square(_size));

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(Size.square(_size));

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final (k, viewRatio) = _ratios;
    // Where this box's top-left lands in device pixels; the paint offset
    // when it cannot be worked out.
    Offset g;
    try {
      g = localToGlobal(Offset.zero) * viewRatio;
    } catch (_) {
      g = offset * k;
    }
    final canvas = context.canvas;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    _painter(canvas, size, _Snap(g.dx, g.dy, k <= 0 ? 1 : k));
    canvas.restore();
  }
}

/// Three bold lines, the last one short, that turn into an X as [progress]
/// goes 0 to 1 (the menu opening).
class ThinMenuIcon extends StatelessWidget {
  final double progress;
  final Color? color;
  final double size;

  const ThinMenuIcon(
      {super.key, required this.progress, this.color, this.size = 22});

  @override
  Widget build(BuildContext context) {
    final t = progress.clamp(0.0, 1.0);
    final c = color ?? quietIconColor(context);
    return _SnappedIcon(
      size: size,
      keyValues: [t, c],
      painter: (canvas, size, snap) => _paintMenu(canvas, size, snap, t, c),
    );
  }
}

void _paintMenu(Canvas canvas, Size size, _Snap snap, double t, Color color) {
  final s = size.width / 24; // drawn on a 24 grid, like the icon fonts
  final w = snap.width(2.6 * s);
  final paint = Paint()
    ..color = color
    ..strokeWidth = w
    // Square-cut ends on whole pixels, like the font's menu icon; round
    // ends are always half-lit pixels. The X's strokes round off as it turns.
    ..strokeCap = t == 0 ? StrokeCap.butt : StrokeCap.round
    ..style = PaintingStyle.stroke;
  // The lines' ends, on whole pixels.
  final left = snap.edge(4 * s, onX: true);
  final right = snap.edge(20 * s, onX: true);
  final short = snap.edge(4 * s + 16 * s * 0.55, onX: true);
  final cx = (left + right) / 2;
  final half = (right - left) / 2;
  final midY = snap.line(12 * s, w, onX: false);
  // The line spacing, a whole number of device pixels, so all three lines
  // sit on the grid alike.
  final gap = (6 * s * snap.k).roundToDouble() / snap.k;
  // Top and bottom lines slide to the middle and turn 45 degrees.
  for (final sign in const [-1.0, 1.0]) {
    final y = midY + sign * gap * (1 - t);
    final angle = sign * math.pi / 4 * t;
    final d = Offset(math.cos(angle), math.sin(angle)) * half;
    final mid = Offset(cx, y);
    if (sign > 0) {
      // The bottom line is the short one, from the left edge; it grows to
      // full length as it turns into the X's second stroke.
      canvas.drawLine(
          mid - d, Offset.lerp(Offset(short, y), mid + d, t)!, paint);
    } else {
      canvas.drawLine(mid - d, mid + d, paint);
    }
  }
  // The middle line fades out.
  if (t < 1) {
    canvas.drawLine(Offset(left, midY), Offset(right, midY),
        paint..color = color.withValues(alpha: color.a * (1 - t)));
  }
}

/// A rounded window with a column down its left side - the sidebar. The
/// column is filled while the sidebar shows: [fill] 1 is filled, 0 empty,
/// in between it sweeps in from the left (the sidebar opening).
class PanelLeftIcon extends StatelessWidget {
  final double fill;
  final Color? color;
  final double size;

  const PanelLeftIcon(
      {super.key, required bool open, this.color, this.size = 22})
      : fill = open ? 1 : 0;

  const PanelLeftIcon.partly(
      {super.key, required this.fill, this.color, this.size = 22});

  @override
  Widget build(BuildContext context) {
    final f = fill.clamp(0.0, 1.0);
    final c = color ?? quietIconColor(context);
    return _SnappedIcon(
      size: size,
      keyValues: [f, c],
      painter: (canvas, size, snap) => _paintPanel(canvas, size, snap, f, c),
    );
  }
}

void _paintPanel(
    Canvas canvas, Size size, _Snap snap, double fill, Color color) {
  final s = size.width / 24;
  final w = snap.width(2.6 * s);
  final stroke = Paint()
    ..color = color
    ..strokeWidth = w
    ..style = PaintingStyle.stroke;
  // Each side's stroke centred so both its edges are on pixel boundaries.
  final l = snap.line(2.5 * s, w, onX: true);
  final r = snap.line(21.5 * s, w, onX: true);
  final top = snap.line(4 * s, w, onX: false);
  final bottom = snap.line(20 * s, w, onX: false);
  // The column is a third of the window.
  final divider = snap.line(8.8 * s, w, onX: true);
  final frame = RRect.fromRectAndRadius(
      Rect.fromLTRB(l, top, r, bottom), Radius.circular(3.5 * s));
  if (fill > 0) {
    canvas.save();
    canvas.clipRRect(frame);
    canvas.drawRect(
        Rect.fromLTRB(
            l, top, snap.edge(l + (divider - l) * fill, onX: true), bottom),
        Paint()..color = color);
    canvas.restore();
  }
  canvas.drawRRect(frame, stroke);
  canvas.drawLine(Offset(divider, top), Offset(divider, bottom), stroke);
}

/// [PUSHED-OUT CLOSE 1.71.23]: the room's close button beside the sidebar
/// button, pushed out as the sidebar opens: [pushed] 0 is in place, 1 is
/// gone - slid out of its own spot - and back the other way as the
/// sidebar closes. The spot stays, so the logo beside it never jumps.
/// [LEFTWARD 1.71.25]: it slides left, in behind the sidebar button, as the
/// sidebar opens (the sidebar takes the close over), and back out to the
/// right as it hides; [toLeft] false slides it off to the right instead.
/// It rolls as it goes, like a wheel: half a turn counter-clockwise on the
/// way left (clockwise to the right), unrolling on the way back.
class PushedOut extends StatelessWidget {
  final double pushed;
  final bool toLeft;
  final Widget child;
  const PushedOut(
      {super.key, required this.pushed, required this.child, this.toLeft = true});

  @override
  Widget build(BuildContext context) {
    final p = pushed.clamp(0.0, 1.0);
    // All the way out: just the spot (a quiet button's size), no button.
    if (p >= 1) return SizedBox.square(dimension: quietTopBarButtonSize());
    return ClipRect(
      child: IgnorePointer(
        ignoring: p > 0.5,
        // [SMOOTHER X 1.71.26]: it fades as it rolls, so it arrives
        // softly instead of appearing whole at the button's edge.
        child: Opacity(
          opacity: (1 - p * 1.15).clamp(0.0, 1.0),
          child: FractionalTranslation(
            translation: Offset(toLeft ? -p : p, 0),
            child: Transform.rotate(
                angle: (toLeft ? -1 : 1) * math.pi * p, child: child),
          ),
        ),
      ),
    );
  }
}

/// The sidebar button and, while a room is open, its close button - the
/// sidebar's column sweeping in and the close button pushed out together,
/// without a bounce.
///
/// [SMOOTHER X 1.71.26]: 380 ms, easing to a stop, so the close button's
/// roll is easy to follow. [SAME SPEED 1.71.27]: opening the sidebar runs at
/// the same speed as hiding it (it was a quicker 160 ms).
class SidebarToggleCluster extends StatelessWidget {
  static const Duration duration = Duration(milliseconds: 380);
  static const Duration opening = duration;
  static const Duration hiding = duration;
  final bool sidebarOpen;

  /// The sidebar button, given the icon to show.
  final Widget Function(Widget icon) toggle;

  /// The room's close button, or null when no room is open.
  final Widget? close;

  const SidebarToggleCluster({
    super.key,
    required this.sidebarOpen,
    required this.toggle,
    this.close,
  });

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: sidebarOpen ? 1.0 : 0.0),
        duration: duration,
        curve: Curves.easeOutCubic,
        builder: (context, t, _) => Row(mainAxisSize: MainAxisSize.min, children: [
          toggle(PanelLeftIcon.partly(fill: t)),
          if (close != null) PushedOut(pushed: t, child: close!),
        ]),
      );
}

/// A thin X, to match, for the top bar's close-room button.
class ThinCloseIcon extends StatelessWidget {
  final Color? color;
  final double size;
  const ThinCloseIcon({super.key, this.color, this.size = 22});

  @override
  Widget build(BuildContext context) =>
      ThinMenuIcon(progress: 1, color: color, size: size);
}

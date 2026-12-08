import 'package:material_ui/material_ui.dart';

import 'form_factor.dart' show isMobileDevice;

// ============================================================================
// [EDGE TABS 0.5.289]: the one hide / show control for every bar and panel
// that folds away - the project bar, the page toolbars and the side panels.
// A small tab hung from the bar's or panel's edge, in the user's accent: a
// quiet arrow while the bar shows, an outlined, tinted tab naming the bar
// while it is hidden. Where the edge also drags (a toolbar's height, a
// panel's width) the tab is part of the handle: click to fold, drag to
// resize. The outline is open where the tab meets its line and fades in from
// the line's color, so the tab reads as part of the line.
// ============================================================================

/// Which way an [EdgeTab] hangs from the edge it sits on.
enum TabHang { down, right, left }

/// The user's accent, lifted in dark mode so it reads on a dark surface.
Color edgeTabAccent(ThemeData theme) => theme.brightness == Brightness.dark
    ? Color.lerp(theme.colorScheme.primary, Colors.white, 0.25)!
    : theme.colorScheme.primary;

class EdgeTab extends StatelessWidget {
  /// The bar or panel is showing: a small arrow. Hidden: the tab names it.
  final bool shown;
  final TabHang hang;

  /// The bar's or panel's name, on the tab while it is hidden.
  final String label;
  final String tooltip;
  final VoidCallback onPressed;

  /// The open tab's fill, to match the bar it hangs from.
  final Color? fill;

  const EdgeTab({
    super.key,
    required this.shown,
    required this.hang,
    required this.label,
    required this.tooltip,
    required this.onPressed,
    this.fill,
  });

  /// The tab's depth out from its edge. Touch screens get a finger's worth.
  static double thickness({required bool shown}) => isMobileDevice
      ? (shown ? 26 : 32)
      : (shown ? 16 : 22);

  /// Room a strip holding the tab needs across its edge: the tab and its
  /// shadow.
  static double room({required bool shown}) => thickness(shown: shown) + 2;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = edgeTabAccent(theme);
    final touch = isMobileDevice;
    final depth = thickness(shown: shown);
    const r = Radius.circular(8);
    final radius = switch (hang) {
      TabHang.down => const BorderRadius.vertical(bottom: r),
      TabHang.right => const BorderRadius.horizontal(right: r),
      TabHang.left => const BorderRadius.horizontal(left: r),
    };
    // Points the way the bar will go.
    final arrow = switch (hang) {
      TabHang.down => shown ? Icons.expand_less : Icons.expand_more,
      TabHang.right => shown ? Icons.chevron_left : Icons.chevron_right,
      TabHang.left => shown ? Icons.chevron_right : Icons.chevron_left,
    };
    final glyph = Icon(arrow,
        size: touch ? 22 : (shown ? 16 : 18), color: accent);
    final name = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.labelMedium?.copyWith(
        color: accent,
        fontSize: touch ? 15 : 13,
        fontWeight: FontWeight.w600,
      ),
    );
    final Widget content = hang == TabHang.down
        ? SizedBox(
            height: depth,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: shown ? 12 : 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  glyph,
                  if (!shown) ...[
                    const SizedBox(width: 4),
                    Flexible(child: name),
                  ],
                ],
              ),
            ),
          )
        : SizedBox(
            width: depth,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: shown ? 12 : 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  glyph,
                  if (!shown) ...[
                    const SizedBox(height: 6),
                    // Read bottom to top, like a book's spine.
                    Flexible(child: RotatedBox(quarterTurns: 3, child: name)),
                  ],
                ],
              ),
            ),
          );
    return Tooltip(
      message: tooltip,
      child: frame(
        context,
        shown: shown,
        hang: hang,
        fill: fill,
        child: InkWell(
          borderRadius: radius,
          mouseCursor: SystemMouseCursors.click,
          hoverColor: accent.withValues(alpha: 0.10),
          onTap: onPressed,
          child: content,
        ),
      ),
    );
  }

  /// The tab's body: its fill, shadow and outline, open on the side that
  /// meets its line. Shared with [EdgeTabGroup].
  static Widget frame(
    BuildContext context, {
    required bool shown,
    required TabHang hang,
    required Widget child,
    Color? fill,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = edgeTabAccent(theme);
    const r = Radius.circular(8);
    final radius = switch (hang) {
      TabHang.down => const BorderRadius.vertical(bottom: r),
      TabHang.right => const BorderRadius.horizontal(right: r),
      TabHang.left => const BorderRadius.horizontal(left: r),
    };
    // Hidden: a faint wash that deepens toward the tab's tip, so the tab
    // grows out of its line instead of sitting on it as a box.
    final wash = Color.alphaBlend(
        accent.withValues(alpha: 0.10), scheme.surface);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: shown ? (fill ?? scheme.surface) : null,
        gradient: shown
            ? null
            : LinearGradient(
                begin: _from(hang),
                end: _to(hang),
                colors: [scheme.surface, wash],
              ),
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: theme.shadowColor.withValues(alpha: shown ? 0.12 : 0.18),
            blurRadius: shown ? 3 : 4,
            offset: Offset(0, shown ? 1 : 1.5),
          ),
        ],
      ),
      child: CustomPaint(
        foregroundPainter: _TabOutline(
          hang: hang,
          radius: r.x,
          // Starts as the line it hangs from, ends in a soft accent.
          from: theme.dividerColor,
          to: shown
              ? scheme.outline.withValues(alpha: 0.5)
              : accent.withValues(alpha: 0.55),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Material(type: MaterialType.transparency, child: child),
        ),
      ),
    );
  }

  static Alignment _from(TabHang hang) => switch (hang) {
        TabHang.down => Alignment.topCenter,
        TabHang.right => Alignment.centerLeft,
        TabHang.left => Alignment.centerRight,
      };

  static Alignment _to(TabHang hang) => switch (hang) {
        TabHang.down => Alignment.bottomCenter,
        TabHang.right => Alignment.centerRight,
        TabHang.left => Alignment.centerLeft,
      };
}

/// The tab's outline on its free sides only, open where it meets its line
/// and fading from the line's color to [to] at the tip.
class _TabOutline extends CustomPainter {
  final TabHang hang;
  final double radius;
  final Color from;
  final Color to;
  const _TabOutline({
    required this.hang,
    required this.radius,
    required this.from,
    required this.to,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 0.5;
    final w = size.width - inset, h = size.height - inset;
    final r = radius;
    // Drawn as if hanging down, then turned to fit.
    final Path path;
    switch (hang) {
      case TabHang.down:
        path = Path()
          ..moveTo(inset, 0)
          ..lineTo(inset, h - r)
          ..arcToPoint(Offset(inset + r, h), radius: Radius.circular(r),
              clockwise: false)
          ..lineTo(w - r, h)
          ..arcToPoint(Offset(w, h - r), radius: Radius.circular(r),
              clockwise: false)
          ..lineTo(w, 0);
      case TabHang.right:
        path = Path()
          ..moveTo(0, inset)
          ..lineTo(w - r, inset)
          ..arcToPoint(Offset(w, inset + r), radius: Radius.circular(r))
          ..lineTo(w, h - r)
          ..arcToPoint(Offset(w - r, h), radius: Radius.circular(r))
          ..lineTo(0, h);
      case TabHang.left:
        path = Path()
          ..moveTo(size.width, inset)
          ..lineTo(inset + r, inset)
          ..arcToPoint(Offset(inset, inset + r), radius: Radius.circular(r),
              clockwise: false)
          ..lineTo(inset, h - r)
          ..arcToPoint(Offset(inset + r, h), radius: Radius.circular(r),
              clockwise: false)
          ..lineTo(size.width, h);
    }
    final shader = LinearGradient(
      begin: EdgeTab._from(hang),
      end: EdgeTab._to(hang),
      colors: [from, to],
      stops: const [0, 0.7],
    ).createShader(Offset.zero & size);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = shader,
    );
  }

  @override
  bool shouldRepaint(_TabOutline old) =>
      old.hang != hang || old.from != from || old.to != to ||
      old.radius != radius;
}

/// One part of an [EdgeTabGroup].
class EdgeTabItem {
  final Key? key;
  final IconData icon;
  final String label;
  final String tooltip;

  /// Null: shown, but grayed and not pressable.
  final VoidCallback? onPressed;

  /// A small dot on the icon, as on the Save button: behind its file.
  final bool dot;

  const EdgeTabItem({
    this.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onPressed,
    this.dot = false,
  });
}

/// Several hidden-state tabs as one, split by short dividers: what a folded
/// bar still offers without being shown. Hangs down.
class EdgeTabGroup extends StatelessWidget {
  final List<EdgeTabItem> items;
  const EdgeTabGroup({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = edgeTabAccent(theme);
    final touch = isMobileDevice;
    final depth = EdgeTab.thickness(shown: false);
    final divider = SizedBox(
      width: 1,
      height: depth * 0.5,
      child: ColoredBox(color: accent.withValues(alpha: 0.3)),
    );
    Widget part(EdgeTabItem item) {
      final ink = item.onPressed == null
          ? accent.withValues(alpha: 0.4)
          : accent;
      return Tooltip(
        message: item.tooltip,
        child: InkWell(
          key: item.key,
          mouseCursor: item.onPressed == null
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
          hoverColor: accent.withValues(alpha: 0.10),
          onTap: item.onPressed,
          child: SizedBox(
            height: depth,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Badge(
                    isLabelVisible: item.dot,
                    smallSize: 6,
                    child: Icon(item.icon, size: touch ? 20 : 16, color: ink),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    item.label,
                    maxLines: 1,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: ink,
                      fontSize: touch ? 15 : 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return EdgeTab.frame(
      context,
      shown: false,
      hang: TabHang.down,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) divider,
            part(items[i]),
          ],
        ],
      ),
    );
  }
}

/// A full-width strip under a bar with [tab] hung in its middle, for a bar
/// that folds but does not drag.
class EdgeTabStrip extends StatelessWidget {
  final EdgeTab tab;
  const EdgeTabStrip({super.key, required this.tab});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        height: EdgeTab.room(shown: tab.shown),
        child: Align(alignment: Alignment.topCenter, child: tab),
      );
}

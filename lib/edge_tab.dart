import 'package:material_ui/material_ui.dart';

import 'form_factor.dart' show isMobileDevice;

// ============================================================================
// [EDGE TABS 0.5.289]: the one hide / show control for every bar and panel
// that folds away - the project bar, the page toolbars and the side panels.
// A small tab hung from the bar's or panel's edge, in the user's accent: a
// quiet arrow while the bar shows, an outlined, tinted tab naming the bar
// while it is hidden. Where the edge also drags (a toolbar's height, a
// panel's width) the tab is part of the handle: click to fold, drag to
// resize.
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
      : (shown ? 16 : 24);

  /// Room a strip holding the tab needs across its edge: the tab and its
  /// shadow.
  static double room({required bool shown}) => thickness(shown: shown) + 3;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: shown
              ? (fill ?? scheme.surface)
              : Color.alphaBlend(
                  accent.withValues(alpha: 0.14), scheme.surface),
          borderRadius: radius,
          border: Border.all(
            color: shown ? scheme.outline.withValues(alpha: 0.5) : accent,
            width: shown ? 1 : 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: theme.shadowColor.withValues(alpha: shown ? 0.14 : 0.28),
              blurRadius: shown ? 3 : 6,
              offset: Offset(0, shown ? 1 : 2),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            mouseCursor: SystemMouseCursors.click,
            hoverColor: accent.withValues(alpha: 0.10),
            onTap: onPressed,
            child: content,
          ),
        ),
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

import 'package:flutter/material.dart' as fm;
import 'package:material_ui/material_ui.dart';

import 'quiet_top_bar_buttons.dart';

export 'package:material_symbols_icons/symbols.dart' show Symbols;
export 'quiet_top_bar_buttons.dart'
    show ThinMenuIcon, kQuietButtonGap, quietIconColor, quietTopBarButtonSize;
export 'top_bar_state_icons.dart'
    show ShutterSymbol, QuietStateSymbol, quietTopBarActiveStyle;

// ============================================================================
// [TITLE BAR STYLE 0.5.288]: the title bar's buttons in the CTS Dashboard's
// style (its quiet_top_bar_buttons.dart and top_bar_state_icons.dart, copied
// here as they are): rounded Material Symbols at weight 600 on a small
// rounded square that only shows on hover or press - no round splash - and
// the hamburger drawn as the Dashboard draws its own. 34 pt squares with a
// mouse, 44 on a touch screen.
// ============================================================================

/// The title bar's button look - the Dashboard's, greyed out when the
/// button is (Undo with nothing to undo).
ButtonStyle titleBarButtonStyle(BuildContext context) {
  final idle = quietIconColor(context);
  final off = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.38);
  return quietTopBarButtonStyle(context).copyWith(
    foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled) ? off : idle),
    iconColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled) ? off : idle),
  );
}

/// A title bar icon: [icon] (a `Symbols.*_rounded` glyph) at weight 600, in
/// the button's colour.
Widget titleBarIcon(IconData icon, {double size = 22}) =>
    Icon(icon, weight: 600, size: size);

/// [TITLE BAR STYLE 0.5.288]: the same look for the team kit's Team and chat
/// buttons. The kit is built on Flutter's own material library, not
/// material_ui, so its buttons take that library's ButtonStyle - and its own
/// Theme.of cannot see this app's theme (it would draw the open look in
/// Flutter's default purple). So the colours come from this app's theme
/// here. [open]: the team page or the chat is showing.
fm.ButtonStyle teamBarButtonStyle(BuildContext context, {bool open = false}) {
  final theme = Theme.of(context);
  final dark = theme.brightness == Brightness.dark;
  final on = theme.colorScheme.onSurface;
  final accent = dark
      ? Color.lerp(theme.colorScheme.primary, Colors.white, 0.25)!
      : theme.colorScheme.primary;
  final idle = open ? accent : quietIconColor(context);
  final side = quietTopBarButtonSize();
  return fm.ButtonStyle(
    fixedSize: WidgetStatePropertyAll(Size(side, side)),
    minimumSize: WidgetStatePropertyAll(Size(side, side)),
    padding: const WidgetStatePropertyAll(EdgeInsets.zero),
    iconSize: const WidgetStatePropertyAll(22),
    foregroundColor: WidgetStatePropertyAll(idle),
    iconColor: WidgetStatePropertyAll(idle),
    shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
    backgroundColor: WidgetStateProperty.resolveWith((states) {
      final base = open ? accent : on;
      if (states.contains(WidgetState.pressed)) {
        return base.withValues(alpha: open ? 0.30 : 0.12);
      }
      if (states.contains(WidgetState.hovered) ||
          states.contains(WidgetState.focused)) {
        return base.withValues(alpha: open ? 0.24 : 0.07);
      }
      return open ? accent.withValues(alpha: 0.17) : Colors.transparent;
    }),
    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    splashFactory: fm.NoSplash.splashFactory,
    visualDensity: fm.VisualDensity.standard,
    tapTargetSize: fm.MaterialTapTargetSize.shrinkWrap,
  );
}

// ============================================================================
// [PANE TOGGLES 0.5.289]: the buttons that hide and show a side panel or a
// bar, in the CTS Dashboard's sidebar-button style: a window with a band
// down the side the panel is on, filled in while the panel shows and empty
// when it is hidden, rather than a chevron. A left panel's band is on the
// left, a right panel's on the right, a bar's along the top.
// ============================================================================

/// Which side of the window a [PaneToggleIcon]'s band is on.
enum PaneEdge { left, right, top }

/// The panel icon for a panel on [edge]: filled while [shown]. The fill
/// eases in and out as it changes.
class PaneToggleIcon extends StatelessWidget {
  final bool shown;
  final PaneEdge edge;
  final double size;
  final Color? color;
  const PaneToggleIcon({
    super.key,
    required this.shown,
    this.edge = PaneEdge.left,
    this.size = 18,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final icon = TweenAnimationBuilder<double>(
      tween: Tween(end: shown ? 1 : 0),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) =>
          PanelLeftIcon.partly(fill: t, size: size, color: color),
    );
    return switch (edge) {
      PaneEdge.left => icon,
      PaneEdge.right => Transform.flip(flipX: true, child: icon),
      PaneEdge.top => RotatedBox(quarterTurns: 1, child: icon),
    };
  }
}

/// A panel's hide / show button: [PaneToggleIcon] on a small rounded square
/// that only shows on hover or press, with no round splash.
class PaneToggleButton extends StatelessWidget {
  final bool shown;
  final PaneEdge edge;
  final String tooltip;
  final VoidCallback? onPressed;
  final double width;
  final double height;
  final double iconSize;
  final Color? color;
  const PaneToggleButton({
    super.key,
    required this.shown,
    required this.tooltip,
    required this.onPressed,
    this.edge = PaneEdge.left,
    this.width = 26,
    this.height = 26,
    this.iconSize = 18,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final on = Theme.of(context).colorScheme.onSurface;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: BoxConstraints.tightFor(width: width, height: height),
      style: ButtonStyle(
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        minimumSize: WidgetStatePropertyAll(Size(width, height)),
        fixedSize: WidgetStatePropertyAll(Size(width, height)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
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
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        splashFactory: NoSplash.splashFactory,
      ),
      icon: PaneToggleIcon(
          shown: shown, edge: edge, size: iconSize, color: color),
    );
  }
}

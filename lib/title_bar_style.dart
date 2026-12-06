import 'package:flutter/material.dart' as fm;
import 'package:material_ui/material_ui.dart';
import 'package:material_symbols_icons/symbols.dart';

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

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:extron_configurator/app_snack.dart';
import 'package:extron_configurator/contrast.dart';
import 'package:extron_configurator/cost_estimate_view.dart'
    show projectNoteColors;
import 'package:extron_configurator/main.dart';
import 'package:extron_configurator/project_spares_view.dart'
    show spareSectionFill;

/// Every Classic accent with every secondary, in both modes.
///
/// The accent and the secondary are picked separately - a swatch or any spot
/// on the wheel for each - so the pairing itself has to be swept, not just
/// each color with Auto. Swatches in full, plus a wheel grid of every hue at
/// five lightnesses and black, white and gray: 8,320 themes.
void main() {
  String hex(Color c) =>
      (c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

  final swatches = RoomConfigApp.classicSwatches.map(hex).toList();
  final wheel = <String>[
    '000000', 'FFFFFF', '808080',
    for (final hue in [0, 30, 60, 120, 180, 210, 240, 270, 300])
      for (final light in [0.15, 0.30, 0.50, 0.70, 0.90])
        hex(HSLColor.fromAHSL(1, hue.toDouble(), 0.75, light).toColor()),
  ];

  test('everything the app paints reads, on every pairing', () {
    final fails = <String, List<String>>{};
    var themes = 0;
    void add(String what, Color? fg, Color? bg, double min, String name) {
      if (fg == null || bg == null || fg.a == 0 || bg.a == 0) return;
      final r = contrastRatio(fg, bg);
      if (r < min) {
        (fails[what] ??= []).add('$name ${r.toStringAsFixed(2)}');
      }
    }

    const sel = <WidgetState>{WidgetState.selected};
    const none = <WidgetState>{};
    for (final dark in [false, true]) {
      for (final a in [...swatches, ...wheel]) {
        for (final sec in ['', ...swatches, ...wheel]) {
          final name =
              '${dark ? 'D' : 'L'} #$a/${sec.isEmpty ? 'auto' : '#$sec'}';
          final th = RoomConfigApp.themeFor('classic', dark, a, 'F0A500', sec);
          themes++;
          final s = th.colorScheme;
          final card = th.cardColor;
          final dialog = th.dialogTheme.backgroundColor ?? s.surface;
          final bar = th.appBarTheme.backgroundColor ?? s.surface;
          final grounds = {
            'surface': s.surface,
            'scaffold': th.scaffoldBackgroundColor,
            'card': card,
            'dialog': dialog,
            'lowest': s.surfaceContainerLowest,
            'low': s.surfaceContainerLow,
            'container': s.surfaceContainer,
            'high': s.surfaceContainerHigh,
            'highest': s.surfaceContainerHighest,
          };
          for (final g in grounds.entries) {
            add('primary on ${g.key}', s.primary, g.value, 4.5, name);
            add('secondary on ${g.key}', s.secondary, g.value, 4.5, name);
            add('tertiary on ${g.key}', s.tertiary, g.value, 4.5, name);
            add('error on ${g.key}', s.error, g.value, 4.5, name);
            add('outline on ${g.key}', s.outline, g.value, 3, name);
            add('onSurface on ${g.key}', s.onSurface, g.value, 4.5, name);
            add('onSurfaceVariant on ${g.key}', s.onSurfaceVariant, g.value,
                4.5, name);
            add('body on ${g.key}', th.textTheme.bodyMedium?.color, g.value,
                4.5, name);
            add('small on ${g.key}', th.textTheme.bodySmall?.color, g.value,
                4.5, name);
            add('accentTextOn ${g.key}', accentTextOn(s, g.value), g.value, 7,
                name);
            add('errorTextOn ${g.key}', errorTextOn(s, g.value), g.value, 7,
                name);
          }
          // Panels the app tints itself.
          final tint = tertiaryTint(s);
          add('cycle note / device notes text', accentTextOn(s, tint), tint, 7,
              name);
          add('cycle note muted', readableOn(tint, prefer: [s.onSurfaceVariant]),
              tint, 4.5, name);
          final leftOff = Color.alphaBlend(
              s.secondaryContainer.withValues(alpha: 0.5), s.surface);
          add('cabling left-off text', foregroundOn(s, leftOff), leftOff, 4.5,
              name);
          add(
              'cabling left-off icon',
              readableOn(leftOff,
                  prefer: [th.hintColor, s.onSurfaceVariant],
                  minRatio: kContrastLarge),
              leftOff,
              3,
              name);
          final mention = Color.alphaBlend(
              s.tertiaryContainer.withValues(alpha: 0.35), s.surface);
          add('chat mention', th.textTheme.bodyMedium?.color, mention, 4.5,
              name);
          for (final hue in {'primary': s.primary, 'secondary': s.secondary}
              .entries) {
            for (final a in [0.05, 0.12]) {
              final row =
                  Color.alphaBlend(hue.value.withValues(alpha: a), s.surface);
              add('procurement ${hue.key} row @$a body', th.textTheme
                  .bodyMedium?.color, row, 4.5, name);
              add('procurement ${hue.key} row @$a small', th.textTheme
                  .bodySmall?.color, row, 4.5, name);
            }
          }
          add('procurement secondary band', s.onSecondaryContainer,
              s.secondaryContainer, 4.5, name);
          add('procurement primary band', s.onPrimaryContainer,
              s.primaryContainer, 4.5, name);
          for (final p in {
            'onPrimary': (s.onPrimary, s.primary),
            'onSecondary': (s.onSecondary, s.secondary),
            'onTertiary': (s.onTertiary, s.tertiary),
            'onPrimaryContainer': (s.onPrimaryContainer, s.primaryContainer),
            'onSecondaryContainer': (
              s.onSecondaryContainer,
              s.secondaryContainer
            ),
            'onTertiaryContainer': (s.onTertiaryContainer, s.tertiaryContainer),
            'onError': (s.onError, s.error),
            'onErrorContainer': (s.onErrorContainer, s.errorContainer),
            'onInverseSurface': (s.onInverseSurface, s.inverseSurface),
          }.entries) {
            add(p.key, p.value.$1, p.value.$2, 4.5, name);
          }
          for (final f in {
            'primary': s.primary,
            'primaryContainer': s.primaryContainer,
            'secondary': s.secondary,
            'secondaryContainer': s.secondaryContainer,
            'tertiary': s.tertiary,
            'tertiaryContainer': s.tertiaryContainer,
            'errorContainer': s.errorContainer,
          }.entries) {
            add('foregroundOn ${f.key}', foregroundOn(s, f.value), f.value, 4.5,
                name);
            add('errorOn ${f.key}', errorOn(s, f.value), f.value, 4.5, name);
            add('readableOn ${f.key}', readableOn(f.value), f.value, 4.5, name);
          }
          // Buttons.
          Color? fg(ButtonStyle? st) => st?.foregroundColor?.resolve(none);
          Color? bg(ButtonStyle? st) => st?.backgroundColor?.resolve(none);
          final fs = th.filledButtonTheme.style;
          add('filled', fg(fs) ?? s.onPrimary, bg(fs) ?? s.primary, 4.5, name);
          add('tonal', fg(fs) ?? s.onSecondaryContainer,
              bg(fs) ?? s.secondaryContainer, 4.5, name);
          add('elevated', fg(th.elevatedButtonTheme.style) ?? s.primary,
              bg(th.elevatedButtonTheme.style) ?? s.surfaceContainerLow, 4.5,
              name);
          for (final g in [th.scaffoldBackgroundColor, card, dialog]) {
            add('text button', fg(th.textButtonTheme.style) ?? s.primary, g,
                4.5, name);
            add('outlined button',
                fg(th.outlinedButtonTheme.style) ?? s.primary, g, 4.5, name);
          }
          // Chips.
          final chip = th.chipTheme;
          Color label(Set<WidgetState> st, Color fb) {
            final d = chip.labelStyle?.color;
            return d == null ? fb : WidgetStateProperty.resolveAs<Color>(d, st);
          }

          add('chip', label(none, s.onSurfaceVariant),
              chip.backgroundColor ?? s.surfaceContainerLow, 4.5, name);
          add('selected chip', label(sel, s.onSecondaryContainer),
              chip.selectedColor ?? s.secondaryContainer, 4.5, name);
          // Rail, total, banners, snacks, note, spares.
          final railBg = s.secondaryContainer;
          add(
              'rail selected row',
              readableOn(railBg,
                  prefer: [s.onSecondaryContainer, s.onSurface]),
              railBg,
              4.5,
              name);
          add('project total',
              readableOn(s.primaryContainer,
                  prefer: [s.onPrimaryContainer, s.onSurface]),
              s.primaryContainer, 4.5, name);
          final room = roomModeBannerFill(th);
          add('room banner', readableOn(room, prefer: [s.onSurface]), room,
              4.5, name);
          if (contrastRatio(room, s.surfaceContainerHighest) <= 1.02) {
            (fails['room banner not distinct'] ??= []).add(name);
          }
          final snackInk =
              th.snackBarTheme.contentTextStyle?.color ?? s.onInverseSurface;
          add('error snack', snackInk, snackErrorFillFor(th), 4.5, name);
          add('snack', snackInk,
              th.snackBarTheme.backgroundColor ?? s.inverseSurface, 4.5, name);
          add('snack action', th.snackBarTheme.actionTextColor,
              th.snackBarTheme.backgroundColor, 4.5, name);
          final note = projectNoteColors(s);
          add('note text', note.ink, note.note, 4.5, name);
          add('note link', note.link, note.note, 4.5, name);
          add('note button text', note.onButton, note.button, 4.5, name);
          add('note button', note.button, note.note, 3, name);
          final spare = spareSectionFill(th);
          add('spares', accentTextOn(s, spare), spare, 7, name);
          // Components that name their own colors.
          add('app bar ink', th.appBarTheme.foregroundColor, bar, 4.5, name);
          add('app bar icon', th.appBarTheme.iconTheme?.color, bar, 3, name);
          add('tab label', th.tabBarTheme.labelColor, bar, 4.5, name);
          add('tab unselected', th.tabBarTheme.unselectedLabelColor, bar, 3,
              name);
          add('tab indicator', th.tabBarTheme.indicatorColor ?? s.primary, bar,
              3, name);
          final field = th.inputDecorationTheme;
          final fg2 = field.filled && field.fillColor != null
              ? field.fillColor!
              : s.surface;
          add('field border', field.enabledBorder?.borderSide.color, fg2, 3,
              name);
          add('focused border', field.focusedBorder?.borderSide.color, fg2, 3,
              name);
          add('field label', field.labelStyle?.color, fg2, 4.5, name);
          add('field hint', field.hintStyle?.color, fg2, 3, name);
          final cbFill = th.checkboxTheme.fillColor?.resolve(sel) ?? s.primary;
          add('checkbox tick',
              th.checkboxTheme.checkColor?.resolve(sel) ?? s.onPrimary, cbFill,
              3, name);
          add('checkbox', cbFill, s.surface, 3, name);
          final sw = th.switchTheme;
          add('switch thumb', sw.thumbColor?.resolve(sel) ?? s.onPrimary,
              sw.trackColor?.resolve(sel) ?? s.primary, 3, name);
          add('radio', th.radioTheme.fillColor?.resolve(sel) ?? s.primary,
              s.surface, 3, name);
          add('fab', th.floatingActionButtonTheme.foregroundColor ??
                  s.onPrimaryContainer,
              th.floatingActionButtonTheme.backgroundColor ??
                  s.primaryContainer, 3, name);
          final rail = th.navigationRailTheme;
          final rbg = rail.backgroundColor ?? th.scaffoldBackgroundColor;
          add('rail selected label', rail.selectedLabelTextStyle?.color, rbg,
              4.5, name);
          add('rail label', rail.unselectedLabelTextStyle?.color, rbg, 3, name);
          final nb = th.navigationBarTheme;
          add('nav bar indicator ink', s.onSecondaryContainer,
              nb.indicatorColor ?? s.secondaryContainer, 4.5, name);
          final tile = th.listTileTheme.tileColor ?? card;
          add('list tile text', th.listTileTheme.textColor, tile, 4.5, name);
          add('list tile icon', th.listTileTheme.iconColor, tile, 3, name);
          add('list tile selected', th.listTileTheme.selectedColor,
              th.listTileTheme.selectedTileColor ?? tile, 4.5, name);
          add('progress', th.progressIndicatorTheme.color ?? s.primary,
              s.surface, 3, name);
          add('slider', th.sliderTheme.activeTrackColor ?? s.primary, s.surface,
              3, name);
          final badge = th.badgeTheme;
          add('badge', badge.textColor ?? s.onError,
              badge.backgroundColor ?? s.error, 4.5, name);
          final tip = th.tooltipTheme.decoration;
          if (tip is BoxDecoration && tip.color != null) {
            add('tooltip', th.tooltipTheme.textStyle?.color, tip.color, 4.5,
                name);
          }
        }
      }
    }
    // A guard on the guard: a sweep that stopped building themes would pass.
    expect(themes, 8320);
    final out = StringBuffer();
    final keys = fails.keys.toList()
      ..sort((a, b) => fails[b]!.length.compareTo(fails[a]!.length));
    for (final k in keys) {
      final l = fails[k]!;
      out.writeln('${l.length}  $k  e.g. ${l.take(4).join(' | ')}');
    }
    expect(fails, isEmpty, reason: '$out');
  }, timeout: const Timeout(Duration(minutes: 5)));
}

import 'dart:async';
import 'form_factor.dart' show isMobileDevice;
import 'dart:math' as math;

import 'third_party/auris/auris.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'contrast.dart';
import 'theme_polish.dart';

/// ============================================================================
///  THE LEFT RAIL
/// ============================================================================
///  Fifteen tabs down the side of a window that is not always fifteen tabs
///  tall, in a pane that can be dragged down to 72 pixels wide, with an app
///  text size somebody can push to 150% from App Config. Any two of those
///  three fight each other, so the rail sizes itself to the pane it is given,
///  in both directions:
///
///    * IT SHRINKS ITS LABELS TO THE WIDTH. Two-word labels wrap by
///      themselves, but 'Schematic' is one word: at 130% text in a narrow pane
///      it ran off the side and was quietly clipped mid-word. The type size is
///      measured against the pane instead, so the longest word always fits.
///    * IT SHRINKS ITS ROWS TO THE HEIGHT, so every tab is on screen at once.
///      A rail you have to scroll to reach App Config is a rail where App
///      Config may as well not exist — nobody scrolls a navigation bar looking
///      for something they are not sure is there.
///
///  WHY THIS IS NOT A [NavigationRail]. It was, and the height half cannot be
///  done with one. Its destinations have a floor of about 55 pixels each
///  whatever you set: the icon-size properties do not move it at all, and
///  wringing the label down to 7pt only gets there. Fifteen of those need 830
///  pixels and a laptop has 600. So the rail is drawn here instead — one
///  Column of rows whose padding, icon and type are all computed from the
///  space available, which is the only way "always fits" is a promise rather
///  than a hope.
///
///  Scrolling survives as the last resort, for a window so short that even the
///  minimum legible row cannot fit fifteen times. It is no longer the normal
///  case, which is the point.
/// ============================================================================

/// One entry in the rail: an icon, the word under it, and the tab it selects.
///
/// The tab is named rather than inferred from the row's position, because the
/// rail is no longer every tab there is. Two of them are ABOVE it, in the
/// banner across the top of the page — see `TopLevelBar` in main.dart:
///
///   * PROJECT, because a job is not one of fifteen views of a room. It is the
///     thing the room belongs to, and burying it in the same column as Racks
///     and Flow Rules said the opposite.
///   * APP CONFIG, because settings are not a place in the work either. It is
///     the gear, where everything else in the world keeps its gear.
///
/// Both still have their own [AppTab] and their own page; only their doorway
/// moved. Which is exactly why the row carries its tab: with two of them gone
/// the rail's index and the tab's index are no longer the same number, and a
/// rail that assumed they were showed every page one place out.
class NavTab {
  final AppTab tab;
  final IconData icon;
  final String label;
  const NavTab(this.tab, this.icon, this.label);
}

const List<NavTab> kNavTabs = [
  NavTab(AppTab.cost, Icons.request_quote, 'Cost'),
  NavTab(AppTab.lifecycle, Icons.history_toggle_off, 'Lifecycle'),
  NavTab(AppTab.wizard, Icons.auto_awesome, 'Wizard'),
  NavTab(AppTab.devices, Icons.router, 'Devices'),
  NavTab(AppTab.system, Icons.settings, 'System'),
  NavTab(AppTab.rawJson, Icons.data_object, 'Raw JSON'),
  NavTab(AppTab.roomJson, Icons.developer_board, 'Room JSON'),
  NavTab(AppTab.schematic, Icons.account_tree, 'Schematic'),
  NavTab(AppTab.avFlow, Icons.cable, 'AV Flow'),
  NavTab(AppTab.floorPlan, Icons.map, 'Floor Plan'),
  NavTab(AppTab.walls, Icons.tv, 'Walls'),
  NavTab(AppTab.cabling, Icons.account_tree_outlined, 'Cabling'),
  NavTab(AppTab.racks, Icons.view_day, 'Racks'),
  NavTab(AppTab.photos, Icons.photo_library, 'Photos'),
  NavTab(AppTab.deviceEditor, Icons.inventory_2, 'Catalog'),
  NavTab(AppTab.schemaEditor, Icons.schema, 'Schema'),
  NavTab(AppTab.flowRules, Icons.rule_folder, 'Flow Rules'),
];

/// The tabs about one room. They are out of the rail until a room is open
/// or a new one started, and drop in one after another when one is.
const Set<AppTab> kRoomTabs = {
  AppTab.cost,
  AppTab.lifecycle,
  AppTab.wizard,
  AppTab.devices,
  AppTab.system,
  AppTab.rawJson,
  AppTab.roomJson,
  AppTab.schematic,
  AppTab.avFlow,
  AppTab.floorPlan,
  AppTab.walls,
  AppTab.cabling,
  AppTab.racks,
  AppTab.photos,
};

/// The rail's first row while no room is open: the start page - a new file,
/// a new project or campus. It is what a room tab shows with no room, so it
/// selects Cost; the row folds away once a room is open.
const NavTab kStartNavTab =
    NavTab(AppTab.cost, Icons.note_add_outlined, 'New File');

/// The rail's tabs for a room, less the ones an estimate-only room hides.
List<NavTab> visibleNavTabs({required bool estimateOnly}) => estimateOnly
    ? [
        for (final t in kNavTabs)
          if (!kEstimateHiddenTabs.contains(t.tab)) t,
      ]
    : kNavTabs;

/// What the rail calls [tab], for a message naming a page somebody is about to
/// be taken to — the room's Undo says where it is going before it goes.
///
/// Read off the rail itself rather than spelled again, so a page renamed there
/// is renamed here too. '' for the two tabs the rail does not carry.
String navTabLabel(AppTab tab) {
  for (final nav in kNavTabs) {
    if (nav.tab == tab) return nav.label;
  }
  return '';
}

/// The tabs that are NOT in the rail, for the places that have to know the
/// difference — the banner that draws them, and the test that keeps the two
/// lists between them covering every tab exactly once.
const List<AppTab> kBannerTabs = [AppTab.project, AppTab.appConfig];

/// Breathing room either side of a label, so a word that measures exactly the
/// pane's width is not left touching both edges.
const double _kLabelPadding = 8 * 2 + 2;

/// The comfortable end of each dimension, used whenever the window can afford
/// it, and the floor below which shrinking stops making things smaller and
/// starts making them unusable.
const double _kIconMax = 22, _kIconMin = 12;
const double _kPadMax = 7, _kPadMin = 1.5;

/// The smallest type the rail will set a label in before giving up on labels
/// altogether.
///
/// Low on purpose. Dropping a point of type is a much smaller loss than
/// dropping the words, and it is often the difference between 'Floor Plan'
/// taking one line and taking two — which is worth about 10 pixels a row, or
/// 150 down the rail. The app-wide text scale multiplies this, so somebody at
/// 150% is reading 10.5, not 7.
const double _kFontMin = 7;

/// Tighter than the theme's, because a rail label is one or two short words
/// and the leading between them is pure height. Applied when the row is
/// measured AND when it is drawn, or the two would disagree by exactly the
/// amount that overflows.
const double _kLabelLineHeight = 1.05;

/// Room left beside the tabs for the scrollbar when the rail scrolls.
const double kRailScrollGutter = 12;

/// The row geometry chosen for one pane size.
///
/// [labels] is false in the last-resort mode, where the words come off and the
/// rail is icons with tooltips. That is not a nice rail, and it beats the two
/// alternatives at 400 pixels of height: type nobody can read, or five tabs
/// hidden below the fold.
typedef RailFit = ({
  double icon,
  double font,
  double pad,
  double rowHeight,
  bool labels,
});

class AppNavRail extends StatefulWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  /// The rows to show. See [visibleNavTabs].
  final List<NavTab> tabs;

  /// Tabs folded out of the rail for now - see [kRoomTabs]. They animate in
  /// when taken out of this set.
  final Set<AppTab> hidden;

  /// Shows [kStartNavTab] at the top - while no room is open.
  final bool showStart;

  /// Keeps full-size rows and scrolls instead of shrinking them to fit. On at
  /// a large Interface Size, where shrunken rows undo the point of
  /// picking one.
  final bool keepFullSize;

  /// Pages with unsaved changes: a dot on their icon.
  final Set<AppTab> unsaved;

  const AppNavRail({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    this.tabs = kNavTabs,
    this.hidden = const {},
    this.showStart = false,
    this.keepFullSize = false,
    this.unsaved = const {},
  });

  @override
  State<AppNavRail> createState() => _AppNavRailState();
}

class _AppNavRailState extends State<AppNavRail> {
  /// The rows actually showing.
  List<NavTab> get _shown => [
        if (widget.showStart) kStartNavTab,
        for (final t in widget.tabs)
          if (!widget.hidden.contains(t.tab)) t,
      ];

  /// Ours rather than the framework's, so the scrollbar has something to drag
  /// and so the rail can scroll the selected tab back into view on the short
  /// windows where scrolling is still needed.
  final ScrollController _scroll = ScrollController();

  /// The last fit, keyed on what it was computed from. A LayoutBuilder rebuilds
  /// whenever its parent lays out, and the fit costs a few dozen text
  /// measurements — cheap once, wasteful on every frame of a window drag.
  String _fitKey = '';
  RailFit? _fit;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(AppNavRail old) {
    super.didUpdateWidget(old);
    // After the frame: scrolling mid-build tells the app bar to rebuild
    // while the tree is still being built.
    if (old.selectedIndex != widget.selectedIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _revealSelected();
      });
    }
  }

  /// Tabs change from places other than the rail — the wizard hands over to
  /// Devices, a report jumps to Cabling — and on a window too short even for
  /// the minimum row the tab that just became current can be off the bottom.
  /// Every row is the same height, so where it sits is arithmetic rather than
  /// a hunt through the render tree.
  void _revealSelected() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (pos.maxScrollExtent <= 0) return; // everything is already on screen
    final shown = _shown;
    final rowHeight =
        (pos.viewportDimension + pos.maxScrollExtent) / shown.length;
    // The rail's own position, not the tab's: the two stopped being the same
    // number when Project and App Config moved into the banner. A tab that is
    // not in the rail has no row to reveal.
    final row = shown.indexWhere((t) => t.tab.index == widget.selectedIndex);
    if (row < 0) return;
    final top = rowHeight * row;
    final bottom = top + rowHeight;
    final double target;
    if (top < pos.pixels) {
      target = top;
    } else if (bottom > pos.pixels + pos.viewportDimension) {
      target = bottom - pos.viewportDimension;
    } else {
      return; // already on screen — moving it would just be motion
    }
    _scroll.animateTo(
      target.clamp(0.0, pos.maxScrollExtent),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  /// How wide the longest single word in the rail is painted at [style].
  ///
  /// Words one at a time, because a two-word label wraps on its own: it is the
  /// longest single word that decides how small the type has to go. App
  /// Config's app-wide text scaler is folded in, so this answers the real
  /// question — how wide will this actually be painted — at any text size.
  double _widestWord(TextStyle style, TextScaler scaler) {
    double widest = 0;
    for (final tab in kNavTabs) {
      for (final word in tab.label.split(' ')) {
        final painter = TextPainter(
          text: TextSpan(text: word, style: style),
          textDirection: Directionality.of(context),
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        widest = math.max(widest, painter.width);
      }
    }
    return widest;
  }

  /// The tallest label in the rail once wrapped into [width] at [style] — the
  /// real number, measured, because 'Floor Plan' takes two lines and 'Racks'
  /// takes one and every row has to be tall enough for the worst of them.
  double _tallestLabel(double width, TextStyle style, TextScaler scaler) {
    double tallest = 0;
    for (final tab in kNavTabs) {
      final painter = TextPainter(
        text: TextSpan(text: tab.label, style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        textAlign: TextAlign.center,
        maxLines: 2,
      )..layout(maxWidth: math.max(1, width));
      tallest = math.max(tallest, painter.height);
    }
    return tallest;
  }

  /// The biggest type size at which every label still fits [width].
  ///
  /// Measured rather than calculated, and measured again after each guess:
  /// halving the type size does not halve the word, because letter spacing is
  /// a flat number of pixels that stays where it is. Two or three passes over
  /// fifteen short words settles it, and the loop stops the moment it fits.
  double _fontForWidth(double width, TextStyle style, TextScaler scaler) {
    final base = style.fontSize ?? 12;
    if (width <= 0) return base;
    double size = base;
    for (int pass = 0; pass < 6; pass++) {
      final widest = _widestWord(style.copyWith(fontSize: size), scaler);
      if (widest <= width || widest <= 0) break;
      size *= width / widest;
    }
    return size;
  }

  /// Picks the row geometry for a pane of [width] x [height].
  ///
  /// WIDTH DECIDES THE TYPE SIZE FIRST, because a clipped label is worse than
  /// a cramped one — there is no reading half a word. Then the rows are
  /// squeezed towards the floor until fifteen of them fit the height, taking
  /// the padding, the icon and the type down together. The first candidate
  /// that fits wins, so a tall window gets the comfortable end and only a
  /// short one pays for being short.
  RailFit _computeFit(double width, double height, TextStyle style) {
    final scaler = MediaQuery.textScalerOf(context);
    final labelWidth = math.max(1.0, width - _kLabelPadding);
    final widthFont = _fontForWidth(labelWidth, style, scaler);

    /// [t] runs 1 (comfortable) down to 0 (the floor).
    // iPad / iPhone: a finger, not a pointer - the icons a size up.
    final iconMax = isMobileDevice ? 28.0 : _kIconMax;
    RailFit candidate(double t) {
      final icon = _kIconMin + (iconMax - _kIconMin) * t;
      final pad = _kPadMin + (_kPadMax - _kPadMin) * t;
      // Never grows the type past what the WIDTH allowed, and never shrinks it
      // below the legibility floor — even when the width already forced it
      // under, in which case the width's answer stands.
      final font = widthFont <= _kFontMin
          ? widthFont
          : _kFontMin + (widthFont - _kFontMin) * t;
      final labelH = _tallestLabel(
        labelWidth,
        style.copyWith(fontSize: font, height: _kLabelLineHeight),
        scaler,
      );
      // pad, icon, a hair of gap, the label, pad.
      return (
        icon: icon,
        font: font,
        pad: pad,
        rowHeight: pad * 2 + icon + 2 + labelH,
        labels: true,
      );
    }

    // A large size scrolls rather than shrinks.
    if (widget.keepFullSize) return candidate(1);

    for (int step = 0; step <= 8; step++) {
      final fit = candidate(1 - step / 8);
      if (fit.rowHeight * _shown.length <= height) return fit;
    }

    // THE WORDS COME OFF. Fifteen legible labeled rows need more height than
    // this window has, and the two ways of pretending otherwise are both
    // worse: type below the floor is a label nobody can read, and letting it
    // scroll hides a third of the rail behind a gesture nobody makes on a
    // navigation bar. Icons carry the tabs, and every one of them gets a
    // tooltip so the word is still a hover away.
    final iconOnly = math.max(
      12.0,
      math.min(_kIconMax, height / _shown.length - _kPadMin * 2 - 1),
    );
    return (
      icon: iconOnly,
      font: math.max(_kFontMin, widthFont),
      pad: _kPadMin,
      rowHeight:
          math.max(iconOnly + _kPadMin * 2, height / _shown.length),
      labels: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final railTheme = theme.navigationRailTheme;
    final TextStyle base =
        railTheme.unselectedLabelTextStyle ?? theme.textTheme.labelMedium!;
    final scaler = MediaQuery.textScalerOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final key =
            '${constraints.maxWidth}x${constraints.maxHeight}'
            '@${scaler.scale(10)}:${base.fontSize}:${_shown.length}'
            ':${widget.keepFullSize}';
        if (key != _fitKey || _fit == null) {
          _fit = _computeFit(constraints.maxWidth, constraints.maxHeight, base);
          _fitKey = key;
        }
        final fit = _fit!;
        final fits = fit.rowHeight * _shown.length <= constraints.maxHeight;

        return Scrollbar(
          controller: _scroll,
          // Shown whenever it scrolls, so the tabs below the fold are seen.
          thumbVisibility: !fits,
          child: SingleChildScrollView(
            controller: _scroll,
            // Never scrolls when it fits. A rail that can be nudged by a stray
            // wheel event while every tab is already visible only loses people
            // their place.
            physics: fits ? const NeverScrollableScrollPhysics() : null,
            // A gutter for the scrollbar, so it never sits over a tab's band.
            padding: EdgeInsets.only(right: fits ? 0 : kRailScrollGutter),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                children: [
                  _FoldingRow(
                    key: const ValueKey('rail_fold_start'),
                    shown: widget.showStart,
                    delay: Duration.zero,
                    child: NavRailRow(
                      key: const ValueKey('rail_start'),
                      tab: kStartNavTab,
                      // The start page is what a room tab shows with no room.
                      selected: kRoomTabs.any(
                          (t) => t.index == widget.selectedIndex),
                      fit: fit,
                      style: base,
                      onTap: () =>
                          widget.onDestinationSelected(kStartNavTab.tab.index),
                    ),
                  ),
                  for (var i = 0; i < widget.tabs.length; i++)
                    _FoldingRow(
                      key: ValueKey('rail_fold_${widget.tabs[i].tab.name}'),
                      shown: !widget.hidden.contains(widget.tabs[i].tab),
                      // One after another, top first, so the eye follows
                      // them down the rail.
                      delay: Duration(milliseconds: 45 * i),
                      child: NavRailRow(
                        tab: widget.tabs[i],
                        selected:
                            widget.tabs[i].tab.index == widget.selectedIndex,
                        unsaved: widget.unsaved.contains(widget.tabs[i].tab),
                        fit: fit,
                        style: base,
                        onTap: () =>
                            widget.onDestinationSelected(widget.tabs[i].tab.index),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A rail row that folds away to nothing and drops back in - growing to its
/// height and fading up, after [delay] so a set of them arrives in order.
class _FoldingRow extends StatefulWidget {
  final bool shown;
  final Duration delay;
  final Widget child;

  const _FoldingRow({
    super.key,
    required this.shown,
    required this.delay,
    required this.child,
  });

  @override
  State<_FoldingRow> createState() => _FoldingRowState();
}

class _FoldingRowState extends State<_FoldingRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: widget.shown ? 1 : 0,
  );
  late final Animation<double> _curve =
      CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  Timer? _wait;

  @override
  void didUpdateWidget(_FoldingRow old) {
    super.didUpdateWidget(old);
    if (old.shown == widget.shown) return;
    _wait?.cancel();
    if (widget.shown) {
      _wait = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    } else {
      _c.reverse();
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final row = SizeTransition(
      sizeFactor: _curve,
      alignment: Alignment.topCenter,
      child: FadeTransition(
        opacity: _curve,
        child: IgnorePointer(ignoring: !widget.shown, child: widget.child),
      ),
    );
    // Folded right away: nothing built at all, only the empty slot it comes
    // back into.
    return AnimatedBuilder(
      animation: _c,
      child: row,
      builder: (context, child) => _c.isDismissed && !widget.shown
          ? const SizedBox(width: double.infinity, height: 0)
          : child!,
    );
  }
}

/// One tab: the icon, the word under it, and the band behind the current one.
///
/// Public so a test can find the rows and read the order off them — the thing
/// [NavigationRail]'s `destinations` list used to be asked for.
class NavRailRow extends StatelessWidget {
  final NavTab tab;
  final bool selected;
  final RailFit fit;
  final TextStyle style;
  final VoidCallback onTap;

  /// The page has unsaved changes: a dot on the icon, as on Save.
  final bool unsaved;

  const NavRailRow({
    super.key,
    required this.tab,
    required this.selected,
    required this.fit,
    required this.style,
    required this.onTap,
    this.unsaved = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    // WHICH ROLE THE SELECTED BAND COMES FROM DEPENDS ON THE THEME FAMILY,
    // because the two families put the user's accent in different places.
    //
    //   * CLASSIC derives its secondary from the accent — and App Config's
    //     "Secondary element color" exists precisely to override it, with
    //     "colors the navigation highlight" written on the tin. So the band is
    //     secondaryContainer, and that setting keeps meaning what it says.
    //   * AURIS never recolors its secondary. Its slate is semantic and fixed,
    //     whichever accent is chosen — so a band drawn from secondaryContainer
    //     stayed slate while the rest of the app went teal or magenta, and the
    //     accent picker looked broken on the one control people look at most.
    //     Auris puts the accent in the primary ramp, so the band comes from
    //     there.
    //
    // Asked of the THEME rather than of the provider: Auris carries its
    // resolved scheme as a ThemeExtension, so a widget can tell which family
    // it is being painted in without reaching back up to app state — and a
    // test can pump a bare theme and get the same answer the app does.
    final bool auris = theme.extension<AurisScheme>() != null;
    final Color band =
        auris ? scheme.primaryContainer : scheme.secondaryContainer;
    final Color bandInk =
        auris ? scheme.onPrimaryContainer : scheme.onSecondaryContainer;

    // The selected row paints that band behind itself, so its ink is chosen
    // against THAT rather than against the page. The M3 pair —
    // onSecondaryContainer on secondaryContainer — measures 2.7:1 on this
    // app's Classic dark theme, and Classic's accent is a color the user
    // picks out of a wheel, so no fixed pairing can be trusted here.
    final background = selected ? band : scheme.surface;
    final color = readableOn(
      background,
      prefer: [
        selected ? bandInk : scheme.onSurfaceVariant,
        scheme.onSurface,
      ],
    );

    final row = SizedBox(
      height: fit.rowHeight,
      width: double.infinity,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          // The whole row is the target, so a pane dragged narrow is still
          // easy to hit.
          // The band fades between rows rather than jumping. Keyed by its
          // color so a theme change snaps, like the rest of the app.
          child: TweenAnimationBuilder<Color?>(
            key: ValueKey(band),
            tween: ColorTween(end: selected ? background : band.withAlpha(0)),
            duration: kMotionShort,
            curve: kMotionCurve,
            builder: (context, fill, child) => Ink(
              decoration: BoxDecoration(
                color: fill == null || fill.a == 0 ? null : fill,
              ),
              padding: EdgeInsets.symmetric(vertical: fit.pad, horizontal: 4),
              child: child,
            ),
            // BoxFit.scaleDown is the belt to the measurement's braces. The
            // row height comes from measuring these very words, so it should
            // always be enough — but a fallback font, a rounding scaler or a
            // platform whose metrics differ by a pixel would otherwise paint
            // an overflow stripe down the side of the app. Scaling down by
            // that pixel is invisible; the stripe is not.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Badge(
                    key: unsaved
                        ? ValueKey('rail_unsaved_${tab.tab.name}')
                        : null,
                    isLabelVisible: unsaved,
                    smallSize: 8,
                    child: Icon(tab.icon, size: fit.icon, color: color),
                  ),
                  if (fit.labels) ...[
                    const SizedBox(height: 2),
                    Text(
                      tab.label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      style: style.copyWith(
                        fontSize: fit.font,
                        height: _kLabelLineHeight,
                        color: color,
                        fontWeight: selected ? FontWeight.w600 : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );

    // In icon-only mode the word is the tooltip, because it is the only place
    // left for it. With labels on, the label already says it and a tooltip
    // repeating it is just something that pops up under the pointer.
    return fit.labels && !unsaved
        ? row
        : Tooltip(
            message: unsaved
                ? '${tab.label} - has unsaved changes'
                : tab.label,
            waitDuration: const Duration(milliseconds: 400),
            child: row,
          );
  }
}

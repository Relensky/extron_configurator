import 'dart:math' as math;
import 'dart:ui' as ui show lerpDouble;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

import 'file_dialogs.dart';
import 'rfq_edit_dialog.dart';
import 'app_snack.dart';
import 'app_state.dart';
import 'av_device_library.dart'
    show PricingTier, kPricingTierLabels, kPricingTierShort;
import 'av_flow_swap_dialogs.dart' show pickCatalogModel;
import 'building_project.dart';
import 'color_wheel_picker.dart';
import 'contrast.dart';
import 'control_gaps.dart' show ControlGap;
import 'cost_estimate.dart';
import 'dialog_title.dart';
import 'live_text_field.dart';
import 'manual_room_lines.dart';
import 'project_fold.dart';
import 'project_funding_view.dart';
import 'project_room_options_button.dart';
import 'responsive.dart' show ClearFieldButton, kFloatingButtonClearance;
import 'name_colors.dart';
import 'part_sort.dart';
import 'pinned_grid.dart' show gridMetric;
import 'project_briefing_dialog.dart';
import 'project_breakdown.dart' show projectBuildings;
import 'project_budget_view.dart';
import 'project_deliveries_view.dart';
import 'online_copy_dialog.dart';
import 'project_estimate.dart';
import 'project_labor.dart' show LaborRoomSort;
import 'project_labor_view.dart';
import 'project_lifecycle_view.dart';
import 'project_notes_view.dart';
import 'project_plans_view.dart';
import 'project_pricing.dart';
import 'collapsible_bar.dart' show BarFolds;
import 'choice_chips_row.dart';
import 'form_factor.dart' show isPhone, phoneLandscape;
import 'procurement_log.dart' show kProcurementCompanies;
import 'procurement_sync.dart' show liveProcurement;
import 'project_procurement_view.dart'
    show ProcurementDateField, procurementSlivers;
import 'project_responsibility_view.dart';
import 'project_room_picker.dart';
import 'room_review.dart';
import 'project_schedule.dart';
import 'project_spares_view.dart';
import 'project_swap.dart';
import 'project_todo_view.dart';
import 'project_timeline_view.dart';
import 'project_workbook.dart';
import 'vendor_pick_dialog.dart' show pickVendorsFromBook;
import 'vendor_rfq_view.dart';
import 'quote_ai_reader.dart';
import 'quote_check.dart';
import 'quote_check_view.dart';
import 'quote_scanner_view.dart';
import 'quote_lines.dart';

/// ============================================================================
///  THE PROJECT TAB
/// ============================================================================
///  A building, quoted as one job. Three panes behind one header:
///
///    ROOMS   — which configs are on the job, what each one costs, and the
///              building total they add up to.
///    PARTS   — every part once, quantities merged across rooms, tagged to the
///              vendor that will quote it. The tagging happens here because
///              this is the only screen where the whole order is visible at
///              once: "who sells this" is a question about a part, not about
///              a room, and answering it nine times per part was the thing
///              this feature exists to stop.
///    VENDORS — the companies and the rules that tag parts to them.
///
///  THE HEADER IS ALWAYS THE TOTAL. Whichever pane is open, the figure at the
///  top is what the building costs, because that is the number somebody came
///  to this tab for and it should never require navigating to.
///
///  NOTHING HERE EDITS A ROOM. The project points at room files; it does not
///  own them. A price that is wrong is fixed on that room's own Cost tab, and
///  Refresh picks it up. That boundary is deliberate — a screen that could
///  edit nine rooms at once is a screen that can damage nine rooms at once,
///  and the rooms are the documents that took the work.
/// ============================================================================

/// Which pane is showing.
/// The fold that holds the job's details away.
const String _kDetailsFold = 'project_details';

enum _ProjectPane {
  rooms('Rooms', Icons.meeting_room),
  // Each room's labor, the rates it is costed from, and who provides it.
  labor('Labor', Icons.engineering),
  // EQUIPMENT, not "core components". The list is every piece of kit the job
  // buys, once, with the quantities merged across rooms - and "equipment" is
  // what everybody standing in front of it calls that. The name it had was the
  // internal one for the merged-part key, which is not a thing anybody outside
  // this code has to know about. The workbook's sheet keeps its own name; it
  // has been going out to vendors under it.
  parts('Equipment', Icons.devices_other),
  // The drawings the job is quoted against - next to the rooms because that
  // is what they are about, and before the money because they are what the
  // money was worked out from.
  plans('Plans', Icons.architecture),
  timeline('Timeline', Icons.event_available),
  // WHAT HAPPENED AFTER THE ORDER WENT IN - the purchase orders it went out
  // on, what has landed, and where that kit is now. Straight after the
  // timeline because it is the other half of the same story: the timeline
  // says when each part has to be bought, this says what turned up.
  deliveries('Deliveries', Icons.local_shipping),
  // What the building already HAS and when it falls due - next to the
  // timeline, because both are the job read as a calendar: one for the work
  // being quoted, one for the work after it.
  lifecycle('Lifecycle', Icons.history_toggle_off),
  // Whose job each piece of scope is. After the money and the calendar,
  // because it is the document that gets agreed once the job is real.
  responsibility('Responsibility', Icons.handshake_outlined),
  // The contractor's schedule of AV kit and where each submittal is.
  procurement('Procurement', Icons.assignment_turned_in_outlined),
  vendors('Quotes', Icons.inventory),
  todo('To do', Icons.checklist),
  notes('Notes', Icons.sticky_note_2_outlined);

  final String label;
  final IconData icon;
  const _ProjectPane(this.label, this.icon);
}

/// The palette offered when a color is assigned by hand.
///
/// The same twelve the derived colors come out of, so an assigned color and
/// a derived one belong to one set rather than looking like two systems on one
/// page. Any other color is one press further on, through the wheel.
const List<Color> kVendorPalette = kNameTintWheel;

/// Assigns [rfq] a color, or takes it back to the derived one.
///
/// A dialog rather than an inline row of swatches: the package list is a list
/// of ORDERS-TO-BE in priority order, and twelve swatches on every row would
/// bury the one thing that list is read for.
Future<void> showRfqColorDialog(
  BuildContext context,
  ProjectRfq rfq,
) async {
  final provider = context.read<AppStateProvider>();
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        // Re-read the package every rebuild: the swatch that reads as chosen
        // has to be the one the project actually holds.
        final current =
            provider.project.rfqs.where((r) => r.id == rfq.id).firstOrNull ??
            rfq;
        final assigned = current.color;
        final shown = projectRfqColor(current);

        return AlertDialog(
          key: const ValueKey('rfq_color_dialog'),
          title: DialogTitle(
            Text('Color for ${current.name}'),
            closeKey: const ValueKey('rfq_color_done'),
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Every part in this package is marked in this color on the '
                  'equipment list, so one order can be read down the page at a '
                  'glance. It does not change when the package is awarded.',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in kVendorPalette)
                      ColorSwatchButton(
                        key: ValueKey(
                          'rfq_color_${rfq.id}_'
                          '${(c.toARGB32() & 0xFFFFFF).toRadixString(16)}',
                        ),
                        color: c,
                        selected: shown.toARGB32() == c.toARGB32(),
                        onTap: () => setLocal(
                          () => provider.updateProjectRfq(
                            current.copyWith(color: c.toARGB32()),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('rfq_color_custom'),
                      icon: const Icon(Icons.colorize, size: 16),
                      label: const Text('Any other color'),
                      onPressed: () async {
                        final picked = await showColorWheelDialog(
                          ctx,
                          initial: shown,
                          title: 'Color for ${current.name}',
                        );
                        if (picked == null) return;
                        setLocal(
                          () => provider.updateProjectRfq(
                            current.copyWith(color: picked.toARGB32()),
                          ),
                        );
                      },
                    ),
                    const SizedBox(width: 8),
                    // Back to the color the name gives it. Disabled while
                    // nothing has been assigned, so the button says whether
                    // this package's color was chosen or derived.
                    TextButton.icon(
                      key: const ValueKey('rfq_color_auto'),
                      icon: const Icon(Icons.auto_awesome, size: 16),
                      label: const Text('Automatic'),
                      onPressed: assigned == null
                          ? null
                          : () => setLocal(
                              () => provider.updateProjectRfq(
                                current.copyWith(clearColor: true),
                              ),
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Below this the header stops trying to fit everything side by side: the
/// identity fields stack and the buttons drop their labels.
///
/// Measured from what the fields need rather than picked off a device list.
/// The two short codes take 160 and 140, the gaps and the page padding take
/// another 56, and what is left has to hold two PROSE fields - the job's name
/// and who it is for - at a width where each is a field rather than a slot.
///
/// Public so the layout tests can ask which side of it they are on instead of
/// carrying a second copy of the number that drifts from this one.
///
/// IT IS A WIDTH IN TYPE, NOT IN PIXELS. Everything it measures - two prose
/// fields, nine labeled panes - is text, so the threshold is put through
/// [gridMetric] at the point of use: on a display at 150% the labels are half
/// again as wide and the window that could hold them is half again as wide
/// too. Before that, a 1400-pixel window at 150% counted as roomy and the pane
/// rail laid out nine full labels in the space of six.
const double kProjectHeaderCompactWidth = 1040;

/// Whether every pane label still fits on ONE LINE across [available] pixels.
///
/// WHY THIS IS MEASURED RATHER THAN READ OFF A WINDOW WIDTH. A
/// [SegmentedButton] hands every segment the width of the WIDEST one and then
/// clamps that to its own width divided by the number of segments. So the
/// moment the longest label needs more than its ninth of the row, every
/// segment is squeezed to a ninth and the long ones - 'Responsibility' first -
/// wrap onto a second line inside a button. A fixed threshold cannot catch
/// that: the label set changes when the to-do count appears, the type is the
/// theme's rather than a number, and at 130% text a 1200-pixel window holds
/// what a 900-pixel one holds at 100%.
///
/// Measuring the widest label settles the whole question, because that is the
/// one the layout sizes every other segment from: if it fits, they all do.
///
/// THE ARITHMETIC IS MATERIAL'S OWN, not an estimate with slack in it. A
/// segment carrying an icon is built exactly as `TextButton.icon` is - see
/// `segmented_button.dart` - so its natural width is the button's padding,
/// then the icon, then the gap, then the unwrapped label. Both the padding and
/// the gap shrink as the app's text grows, and guessing either would drop the
/// labels on a window that could have held them.
bool _paneLabelsFit(BuildContext context, double available, int openTodos) {
  // Nothing to go on - before the first layout, or a pane with no width. Keep
  // the labels; the next frame has a real number.
  if (available <= 0) return true;

  final theme = Theme.of(context);
  final style = theme.textTheme.labelLarge ?? const TextStyle(fontSize: 14);
  final scaler = MediaQuery.textScalerOf(context);

  double widest = 0;
  for (final pane in _ProjectPane.values) {
    final painter = TextPainter(
      text: TextSpan(text: _paneLabel(pane, openTodos), style: style),
      textDirection: Directionality.of(context),
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    widest = math.max(widest, painter.width);
  }

  // How far up the type scale the app is, as Material measures it: the size a
  // 14pt label actually paints at, over 14.
  final textScale = scaler.scale(style.fontSize ?? 14) / (style.fontSize ?? 14);
  // 12 before the icon and 16 after the label at 1x, lerping to 4 either side
  // by 2x - the two geometries `TextButton.icon` is padded between.
  final padding = textScale <= 1
      ? 28.0
      : textScale < 2
          ? ui.lerpDouble(28, 8, textScale - 1)!
          : 8.0;
  // The gap between the icon and the word, which closes the same way.
  final gap = ui.lerpDouble(8, 4, math.min(1, math.max(0, textScale - 1)))!;

  final segment = widest + gridMetric(context, 18) + padding + gap;
  return segment * _ProjectPane.values.length <= available;
}

/// The word on a pane's segment — with the open count on the to-do one, which
/// is part of the label and therefore part of what has to fit.
String _paneLabel(_ProjectPane pane, int openTodos) =>
    pane == _ProjectPane.todo && openTodos > 0
        ? '${pane.label} ($openTodos)'
        : pane.label;

/// How much weight a header action carries. The two exports are what the tab
/// is for and are drawn as such; the file actions are not.
enum _ActionEmphasis { plain, tonal, filled }

class ProjectView extends StatefulWidget {
  const ProjectView({super.key});

  @override
  State<ProjectView> createState() => _ProjectViewState();
}

class _ProjectViewState extends State<ProjectView> {
  _ProjectPane _pane = _ProjectPane.rooms;
  /// Whether the Lifecycle pane is showing what the building would be bought
  /// on today rather than the year grid.
  ///
  /// HELD HERE rather than inside the pane because the pane is a list of
  /// slivers in this screen's one scroll view - see [lifecycleSlivers] - and
  /// the room rows below it have to stay lazily built. Off by default: the
  /// calendar is the document a budget meeting is sent.
  bool _lifecycleStandards = false;

  /// How the Labor pane orders its rooms.
  LaborRoomSort _laborSort = LaborRoomSort.project;

  /// Master-list filter: '' for everything, otherwise a vendor id, or the
  /// sentinel below for the parts nothing claimed.
  String _vendorFilter = '';

  /// Not a vendor id: ids are always `vendor<n>`, so this can never be one
  /// by accident.
  static const String _untaggedFilter = '<untagged>';

  /// Same idea, for the parts nothing will drive.
  static const String _undrivenFilter = '<no-module>';

  /// Parts nothing anywhere has a price for. Reached by pressing the warning
  /// in the header, which is where somebody first learns they exist.
  static const String _unpricedFilter = '<unpriced>';

  /// Which room's spares the master list is narrowed to, '' for every room's.
  ///
  /// A second filter rather than another value of [_vendorFilter], because it
  /// is a narrowing of that one and not an alternative to it: "the spares" and
  /// "BSS 103's spares" are the same question asked at two depths, and a
  /// single filter could not hold both at once. It only means anything while
  /// the Spared chip is on, and is dropped the moment that chip goes off —
  /// see [_setVendorFilter].
  String _spareRoom = '';

  String _search = '';

  // -------------------------------------------------------------------------
  //  HOW THE PARTS LIST IS BEING READ
  // -------------------------------------------------------------------------
  //  Both of these are ways of LOOKING at the master list rather than facts
  //  about the job, so both live here and neither is written to the file. A
  //  project that reopened sorted by price, with four rows still ticked from
  //  last Tuesday, would be handing the next reader a different document.

  /// Which column the list is ordered by, and which way - see [PartSortKey].
  PartSortKey _partSort = PartSortKey.natural;
  bool _partSortAscending = true;

  /// The parts ticked for a bulk edit, by [MasterPartLine.key].
  final Set<String> _selectedParts = <String>{};

  /// Sorts by the column that was pressed, or unsorts when it was already
  /// pointing down - see [nextPartSort].
  void _sortParts(PartSortKey pressed) => setState(() {
    final next = nextPartSort(
      current: _partSort,
      ascending: _partSortAscending,
      pressed: pressed,
    );
    _partSort = next.key;
    _partSortAscending = next.ascending;
  });

  /// Sorts by exactly what the Sort by menu asked for.
  void _setPartSort(PartSortKey key, bool ascending) => setState(() {
    _partSort = key;
    _partSortAscending = ascending;
  });

  /// Ticks or unticks one part.
  void _toggleSelectedPart(String key) => setState(() {
    if (!_selectedParts.remove(key)) _selectedParts.add(key);
  });

  /// Ticks everything currently on screen, or clears it when it is all ticked.
  ///
  /// SCOPED TO WHAT IS SHOWING, deliberately. The filters above the list are
  /// how somebody says "the Extron parts" or "the ones with no price", and a
  /// Select all that reached past them into the other hundred and eighty rows
  /// would be a bulk edit nobody could see the scope of.
  void _selectShownParts(List<String> keys) => setState(() {
    if (keys.every(_selectedParts.contains)) {
      _selectedParts.removeAll(keys);
    } else {
      _selectedParts.addAll(keys);
    }
  });

  void _clearSelectedParts() => setState(_selectedParts.clear);

  /// The delivery rows ticked for a bulk move, by [ProjectDelivery.id]. Held
  /// here for the same reason the parts are, and written to the file for the
  /// same reason they are not: a selection is a way of looking at the log.
  final Set<String> _selectedDeliveries = <String>{};

  /// What the Deliveries pane is searching for and has folded away.
  final DeliveriesView _deliveriesView = DeliveriesView();

  void _toggleSelectedDelivery(String id) => setState(() {
    if (!_selectedDeliveries.remove(id)) _selectedDeliveries.add(id);
  });

  void _selectShownDeliveries(List<String> ids) => setState(() {
    if (ids.every(_selectedDeliveries.contains)) {
      _selectedDeliveries.removeAll(ids);
    } else {
      _selectedDeliveries.addAll(ids);
    }
  });

  void _clearSelectedDeliveries() => setState(_selectedDeliveries.clear);

  /// One controller for the whole tab, so the scrollbar has something to drag
  /// and switching panes can put the view back at the top — landing halfway
  /// down a different list is disorienting.
  final ScrollController _scroll = ScrollController();

  /// True while the tab is scrolled to its foot, so a pane whose grid fills
  /// the window stays there when the window or the docked browser changes size.
  bool _atEnd = false;

  /// The last pane request this tab acted on — see
  /// [AppStateProvider.projectPaneRequestId].
  ///
  /// Compared rather than cleared: clearing it would be a write to the provider
  /// from inside a build, and leaving it unread would snap the tab back to the
  /// requested pane on every rebuild, which is a reader who cannot move off it.
  int _honoredPaneRequest = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Called whenever the provider notifies, because build() watches it. Safe
    // to set _pane here without setState: this runs immediately before build.
    final provider = context.read<AppStateProvider>();
    if (provider.projectPaneRequestId == _honoredPaneRequest) return;
    _honoredPaneRequest = provider.projectPaneRequestId;
    final wanted = provider.requestedProjectPane;
    for (final pane in _ProjectPane.values) {
      if (pane.name == wanted) {
        _pane = pane;
        break;
      }
    }
    // THE JUMP CARRIES WHAT IT WAS ABOUT. A request that names a filter was
    // made from a sentence about those rows - "19 parts go to Extron" - and
    // landing on four hundred unfiltered rows makes the reader ask their own
    // question again. The search and the room narrowing go with it, for the
    // reason on [_setVendorFilter]: a filter nobody can see on screen is a
    // list quietly missing rows.
    final filter = provider.requestedPartsVendorFilter;
    if (filter.isNotEmpty) {
      _vendorFilter = filter;
      _spareRoom = '';
      _search = '';
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _showPane(_ProjectPane pane) {
    setState(() => _pane = pane);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Keeps the procurement grid's sideways bar on the window's bottom edge.
  ///
  /// Its grid is a window tall, so scrolled to the end its bar sits at the
  /// base. A resize - the window, or the built-in browser docking - left the
  /// offset where it was, and the header wrapping to another line put the bar
  /// off the bottom or partway up. Scrolled to the end, it stays at the end.
  bool _onScrollNotice(ScrollNotification n) {
    if (n.depth != 0) return false;
    // A page with nowhere to scroll is not "at the end" - it is laid out
    // that way before the grid has its height.
    _atEnd = n.metrics.maxScrollExtent > 0 &&
        n.metrics.pixels >= n.metrics.maxScrollExtent - 1;
    return false;
  }

  bool _onMetricsNotice(ScrollMetricsNotification n) {
    if (n.depth != 0) return false;
    final m = n.metrics;
    final atEnd = m.maxScrollExtent > 0 && m.pixels >= m.maxScrollExtent - 1;
    if (_atEnd && !atEnd && _pane == _ProjectPane.procurement) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    } else {
      _atEnd = atEnd;
    }
    return false;
  }

  /// Switches the master list's filter, dropping the room narrowing with it.
  ///
  /// The room only qualifies the spares chip. Left set behind a switch to
  /// Vendor A it would be an invisible filter — a list quietly missing rows,
  /// with nothing on screen saying why.
  void _setVendorFilter(String value) => setState(() {
    _vendorFilter = value;
    if (value != kSparedFilter) _spareRoom = '';
  });

  void _snack(String message, {bool error = false}) {
    if (!mounted) return;
    showTimedSnackBar(
      ScaffoldMessenger.of(context),
      SnackBar(
        duration: const Duration(seconds: 5),
        content: Text(message),
        backgroundColor: error ? snackErrorFill(context) : null,
      ),
    );
  }

  // -------------------------------------------------------------------------
  //  FILE ACTIONS
  // -------------------------------------------------------------------------

  // NEW / OPEN / SAVE / CLOSE ARE NOT ON THIS TAB.
  //
  // They live in save_actions.dart, driven from the title bar's New menu, its
  // Open button and its Save, and from the banner's Close. This tab used to
  // offer its own four beside them, which meant two Saves on one screen — and
  // the one here could only ever write the job, while the one up there writes
  // whichever document the tab you are standing on belongs to.

  // -------------------------------------------------------------------------
  //  EXPORTS
  // -------------------------------------------------------------------------

  /// One request PER BIDDER (Excel, PDF or both), into a folder the user
  /// picks.
  ///
  /// A folder rather than a file, because the whole point is that these are
  /// several documents going to several companies. Writing them one at a time
  /// through six save dialogs would be the same work the feature is supposed
  /// to remove.
  ///
  /// A package with three vendors on it produces three files, identical but
  /// for the addressee - see [vendorPackageSections]. A package nobody has
  /// been invited to yet produces ONE, unaddressed: that is the draft somebody
  /// reads before deciding who to send it to, and refusing to write it would
  /// make the button useless at exactly the point it is most wanted.
  Future<void> _exportRfqs(
    AppStateProvider provider,
    ProjectEstimate estimate,
  ) async {
    final packages = [
      for (final p in estimate.packages)
        if (!p.isUntagged) p,
    ];
    if (packages.isEmpty) {
      _snack(
        estimate.master.isEmpty
            ? 'Nothing on the master list yet.'
            : 'No parts are in a package yet - set up a package rule or tag '
                  'some parts, and each package gets a file.',
      );
      return;
    }

    await exportQuoteRequests(context, provider, estimate, packages);
  }

  // -------------------------------------------------------------------------
  //  BUILD
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final estimate = provider.priceProjectShown();

    // ONE SCROLL REGION FOR THE WHOLE TAB.
    //
    // It used to be two: a header that scrolled inside itself when the window
    // was short, above a list that scrolled on its own. That put a scrollbar
    // inside a scrollbar — two thumbs on screen at once, neither of them
    // moving the thing you were looking at — and it meant the building total
    // at the foot of the room list could only be reached by scrolling the
    // inner one while the outer one sat still.
    //
    // Slivers rather than a Column in a SingleChildScrollView, so the rows are
    // still built lazily: a building with two hundred parts on its master list
    // should not lay out two hundred cards to show the first six.
    // Every figure on the tab can be selected and copied.
    return SelectionArea(
      child: NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetricsNotice,
      child: NotificationListener<ScrollNotification>(
      onNotification: _onScrollNotice,
      child: Scrollbar(
      controller: _scroll,
      child: CustomScrollView(
        controller: _scroll,
        slivers: [
          // The sections across the top of the page, pinned under the
          // project bar - see [_PaneStrip]. Desktop, iPad and iPhone alike.
          if (kPaneStrip)
            SliverPersistentHeader(
              pinned: true,
              delegate: _PaneStripHeader(
                height: _PaneStrip.heightFor(context),
                child: _PaneStrip(
                  selected: _pane,
                  openTodos: openTodosForStrip(provider),
                  onSelect: _showPane,
                ),
              ),
            ),
          // THE JOB'S DETAILS FOLD to one line - the job and its total -
          // and stay folded from pane to pane until they are opened again,
          // so moving between panes shows each pane rather than the same
          // name, stakeholder and totals every time. Every device.
          if (BarFolds.isFolded(_kDetailsFold))
            SliverToBoxAdapter(
              child: _foldedHeader(context, provider, estimate),
            )
          else
            SliverToBoxAdapter(child: _header(context, provider, estimate)),
          const SliverToBoxAdapter(child: Divider(height: 1)),
          ...switch (_pane) {
            _ProjectPane.rooms => roomsSlivers(context, estimate),
            _ProjectPane.labor => laborSlivers(
              context,
              estimate,
              sort: _laborSort,
              onSort: (v) => setState(() => _laborSort = v),
            ),
            _ProjectPane.parts => partsSlivers(
              context,
              estimate: estimate,
              vendorFilter: _vendorFilter,
              untaggedFilter: _untaggedFilter,
              undrivenFilter: _undrivenFilter,
              unpricedFilter: _unpricedFilter,
              spareRoom: _spareRoom,
              search: _search,
              onVendorFilter: _setVendorFilter,
              onSpareRoom: (id) => setState(() => _spareRoom = id),
              onSearch: (s) => setState(() => _search = s),
              sort: _partSort,
              sortAscending: _partSortAscending,
              onSort: _sortParts,
              onSortExact: _setPartSort,
              selected: _selectedParts,
              onToggleSelected: _toggleSelectedPart,
              onSelectShown: _selectShownParts,
              onClearSelected: _clearSelectedParts,
            ),
            _ProjectPane.plans => plansSlivers(context, estimate),
            _ProjectPane.timeline => timelineSlivers(context, estimate),
            _ProjectPane.deliveries => deliveriesSlivers(
              context,
              estimate,
              selected: _selectedDeliveries,
              onToggleSelected: _toggleSelectedDelivery,
              onSelectShown: _selectShownDeliveries,
              onClearSelected: _clearSelectedDeliveries,
              view: _deliveriesView,
              onViewChanged: () => setState(() {}),
            ),
            _ProjectPane.lifecycle => lifecycleSlivers(
              context,
              estimate,
              standards: _lifecycleStandards,
              onStandards: (v) => setState(() => _lifecycleStandards = v),
            ),
            _ProjectPane.responsibility =>
              responsibilitySlivers(context, estimate),
            _ProjectPane.procurement => procurementSlivers(context, estimate),
            _ProjectPane.vendors => vendorsSlivers(context, estimate),
            _ProjectPane.todo => todoSlivers(context, estimate),
            _ProjectPane.notes => notesSlivers(context, estimate),
          },
          // Clear of the floating Screenshot and Export buttons. Not under
          // the procurement grid: it keeps that space inside itself, and 150
          // more here left its sideways bar that far above the window's base.
          if (_pane != _ProjectPane.procurement)
            const SliverToBoxAdapter(
              child: SizedBox(height: kFloatingButtonClearance),
            ),
        ],
      ),
      ),
      ),
      ),
    );
  }

  /// The job's details as one line, once folded.
  Widget _foldedHeader(
    BuildContext context,
    AppStateProvider provider,
    ProjectEstimate estimate,
  ) {
    final theme = Theme.of(context);
    final name = provider.project.name.trim().isEmpty
        ? 'This job'
        : provider.project.name.trim();
    return InkWell(
      key: const ValueKey('project_details_show'),
      onTap: () => setState(() => BarFolds.setFolded(_kDetailsFold, false)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              formatMoney(estimate.grandTotal, estimate.currency),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Tooltip(
              message: 'Show the job details',
              child: Icon(
                Icons.expand_more,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(
    BuildContext context,
    AppStateProvider provider,
    ProjectEstimate estimate,
  ) {
    final theme = Theme.of(context);
    // EVERYTHING THAT WOULD MAKE THIS QUOTE WRONG TO SEND, in one number. A
    // part no vendor claims never reaches an order, and a box with no control
    // module arrives and cannot be commissioned - both are things to fix
    // before the job goes out, and both used to be spelled out in the tooltip
    // of a chip whose count had already decided they were nothing.
    final warnings =
        estimate.failedRooms +
        estimate.unpricedParts +
        estimate.untaggedParts +
        estimate.undrivenDevices +
        (estimate.mixedCurrency ? 1 : 0);
    final openTodos = provider.project.openTodos.length;

    // THE HEADER GIVES WAY BEFORE THE CONTROLS DO. On a window narrow enough
    // that the title strip and the buttons cannot both have their full size,
    // it is the TITLE that has to shrink: a project name is a field somebody
    // typed once and reads at a glance, and the buttons are the reason the
    // header exists at all. Before this the name kept its whole row and the
    // actions were squeezed until Quote requests sat half off the edge, which
    // is a button that cannot be pressed on a screen with plenty of room left
    // on it.
    return LayoutBuilder(builder: (context, box) {
    final compact =
        box.maxWidth < gridMetric(context, kProjectHeaderCompactWidth);

    // THE SWITCHER GIVES UP ITS LABELS WHEN THEY NO LONGER FIT ON A LINE, not
    // when the window crosses [kProjectHeaderCompactWidth]. That threshold is
    // the HEADER's - it says when four identity fields stop fitting side by
    // side - and a switcher of nine segments runs out of room before the
    // fields do. Between the two, 'Responsibility' was being wrapped onto a
    // second line inside its own button, which is a label nobody can read on a
    // control that has grown half a row taller than the ones beside it.
    //
    // Below the header's threshold the labels go anyway: the whole strip is in
    // icon mode there and a switcher that kept its words while the buttons
    // above it lost theirs would read as a different kind of control.
    //
    // The 32 is this Padding's own, taken off before the width is measured
    // against - the switcher gets the inside of the header, not the outside.
    final paneCompact =
        compact || !_paneLabelsFit(context, box.maxWidth - 32, openTodos);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // THE TOP ROW IS WHAT YOU DO TO THE JOB, SPLIT BY WHICH WAY IT
          // FACES.
          //
          // New, Open, Save and Close are gone from here. They are file
          // actions, and file actions now live in one place - the title bar,
          // where New, Open and Save sit together on every other application
          // on the machine. Two Saves on one screen is one Save too many, and
          // the one that was here could only ever write the job while the one
          // up there writes whatever tab you are standing on.
          //
          // What is left is the two things you do TO the job (re-read it, ask
          // where it stands) on the LEFT, under the name they are about, and
          // the two things you get OUT of it on the right. Reading order:
          // check it, then send it.
          Wrap(
            spacing: 12,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _action(
                    compact: compact,
                    buttonKey: const ValueKey('project_refresh'),
                    icon: Icons.refresh,
                    label: 'Refresh',
                    onPressed: () async {
                      _snack('Reading every room again...');
                      // In the background: the window keeps working.
                      final n =
                          await provider.refreshProjectRoomsInBackground();
                      if (!mounted) return;
                      _snack('Re-read $n room${n == 1 ? '' : 's'} from disk.');
                    },
                  ),
                  // The same summary a project shows on the way in. Reachable
                  // on purpose: it is shown once on open and only when
                  // something is time-critical, and "what was that list again"
                  // is asked five minutes later.
                  _action(
                    compact: compact,
                    buttonKey: const ValueKey('project_briefing_button'),
                    icon: Icons.flag_outlined,
                    label: 'Where it stands',
                    onPressed: () =>
                        showProjectBriefing(context, provider, force: true),
                  ),
                  // Folds all of this to one line - see [_foldedHeader].
                  _action(
                    compact: compact,
                    buttonKey: const ValueKey('project_details_hide'),
                    icon: Icons.unfold_less,
                    label: 'Hide job details',
                    onPressed: () => setState(
                      () => BarFolds.setFolded(_kDetailsFold, true),
                    ),
                  ),
                ],
              ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  // The workbook itself is on the Export button in the lower
                  // right, with every other way the job leaves the app.
                  _action(
                    compact: compact,
                    icon: Icons.send_outlined,
                    label: 'Quote requests',
                    emphasis: _ActionEmphasis.filled,
                    // The whole job, whatever buildings the page is showing.
                    onPressed: () =>
                        _exportRfqs(provider, provider.priceProject()),
                  ),
                  // THE SAME BOOK, WHERE OTHER PEOPLE CAN READ IT. Beside the
                  // Workbook button because it writes the same document - the
                  // difference is only where it lands, and that a link to it
                  // keeps working. See online_copy.dart.
                  _action(
                    compact: compact,
                    icon: Icons.cloud_sync_outlined,
                    label: 'Online copy',
                    emphasis: _ActionEmphasis.tonal,
                    buttonKey: const ValueKey('project_online_copy'),
                    onPressed: () => showOnlineCopyDialog(context, provider),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          _identity(provider, compact: compact, width: box.maxWidth),
          const SizedBox(height: 10),
          // Rooms saved since the job last read them, found on the way in -
          // said once, so a total that differs from last time is explained.
          if (provider.roomsChangedOnOpen.isNotEmpty) ...[
            _RoomsChangedNotice(
              changes: provider.roomsChangedOnOpen,
              currency: estimate.currency,
              onDismiss: provider.dismissRoomsChangedOnOpen,
            ),
            const SizedBox(height: 10),
          ],
          // A Wrap rather than a Row: the strip is five items of text whose
          // width is whatever the figures happen to be, and a project total in
          // the millions on a laptop would otherwise push the last chip off
          // the edge under an overflow stripe.
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // The number the tab exists for, at the size it deserves.
              _TotalChip(
                label: 'Project total',
                value: formatMoney(estimate.grandTotal, estimate.currency),
                emphasis: true,
              ),
              // The rooms' optional upgrades: every room's in the total or
              // none, each room's menu going its own way, and the totals
              // either way for the decision.
              if (estimate.hasOptional || estimate.project.includeOptional) ...[
                FilterChip(
                  key: const ValueKey('project_include_optional'),
                  label: const Text('With options'),
                  tooltip: 'Count every room\'s optional upgrades in the '
                      'project total, or none. A room\'s options icon can '
                      'still go its own way.',
                  selected: estimate.project.includeOptional,
                  onSelected: context
                      .read<AppStateProvider>()
                      .setProjectIncludeOptional,
                ),
                _TotalChip(
                  label: 'Without options',
                  value: formatMoney(
                    estimate.grandWithoutOptions,
                    estimate.currency,
                  ),
                ),
                _TotalChip(
                  label: 'With all options',
                  value: formatMoney(
                    estimate.grandWithOptions,
                    estimate.currency,
                  ),
                ),
                _TotalChip(
                  label: 'Options counted',
                  value: formatMoney(estimate.optionalTotal, estimate.currency),
                ),
              ],
              // Lines charged with a crew: in the total or not.
              if (estimate.hasLaborCharges) ...[
                FilterChip(
                  key: const ValueKey('project_include_labor_charges'),
                  label: const Text('With labor charges'),
                  selected: estimate.project.includeLaborCharges,
                  onSelected: provider.setProjectIncludeLaborCharges,
                ),
                _TotalChip(
                  label: 'Labor charges',
                  value: formatMoney(
                    estimate.laborChargesTotal,
                    estimate.currency,
                  ),
                ),
              ],
              if (estimate.inKindTotal > 0)
                _TotalChip(
                  label: 'In kind',
                  value: formatMoney(estimate.inKindTotal, estimate.currency),
                ),
              if (provider.hiddenProjectBuildings.isNotEmpty)
                InputChip(
                  key: const ValueKey('project_buildings_filtered'),
                  avatar: const Icon(Icons.filter_alt, size: 18),
                  label: Text(
                    'Hiding ${provider.hiddenProjectBuildings.map((c) => c.isEmpty ? 'no code' : c).join(', ')}',
                  ),
                  tooltip: 'Show every building again',
                  onDeleted: provider.showAllProjectBuildings,
                  onPressed: provider.showAllProjectBuildings,
                ),
              _TotalChip(
                label: 'Parts',
                value: formatMoney(estimate.partsTotal, estimate.currency),
              ),
              // Opens the Labor pane.
              _TotalChip(
                key: const ValueKey('project_labor_chip'),
                label: 'Labor',
                value:
                    '${formatMoney(estimate.laborTotal, estimate.currency)}'
                    '  ·  ${trimNumber(estimate.laborHours)} hrs',
                tooltip: 'Labor by room, rate and who provides it',
                onTap: () => _showPane(_ProjectPane.labor),
              ),
              // WHICH OF THE CATALOG'S TWO PRICES EVERY FIGURE ABOVE IS
              // COSTED FROM. The room's estimate has carried this switch for a
              // while; the project total is where the question is actually
              // asked, because the figure somebody sends out is this one and
              // an education price on a job quoted at list is the difference
              // between winning it and not.
              Tooltip(
                message: 'Which of the two published prices the whole '
                    'job is costed from',
                child: SegmentedButton<PricingTier>(
                  key: const ValueKey('project_pricing_tier'),
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: [
                    for (final t in PricingTier.values)
                      ButtonSegment(
                        value: t,
                        label: Text(kPricingTierShort[t] ?? t.name),
                        tooltip: kPricingTierLabels[t],
                      ),
                  ],
                  selected: {provider.pricingTier},
                  onSelectionChanged: (s) => provider.setPricingTier(s.first),
                ),
              ),
              _TotalChip(
                // Not just 'Rooms': the panes below are named Rooms too, and
                // one word meaning two things on one screen is a screen that
                // has to be read twice.
                label: 'Rooms priced',
                value:
                    '${estimate.costedRooms.length} of '
                    '${estimate.rooms.length}',
              ),
              if (warnings > 0)
                Tooltip(
                  message: estimate.unpricedParts > 0
                      ? '${_warningTooltip(estimate)}'
                          '\n\nClick to list the parts with no price.'
                      : estimate.untaggedParts > 0
                      ? '${_warningTooltip(estimate)}'
                            '\n\nClick to list the parts with no vendor.'
                      // A COUNT THAT COULD NOT BE PRESSED. The chip has always
                      // linked the price and vendor faults to the rows they
                      // are about, and left the undriven devices as a number -
                      // so the one fault whose fix is in another room was the
                      // one nothing would take you to.
                      : estimate.undrivenDevices > 0
                      ? '${_warningTooltip(estimate)}'
                            '\n\nClick to list the parts with no control '
                            'module, and the rooms they are in.'
                      : _warningTooltip(estimate),
                  // AN ACTION, not a label. A count of things to check that
                  // cannot be pressed leaves somebody hunting through a parts
                  // list for the three rows it is talking about; pressing it
                  // shows exactly those rows.
                  child: ActionChip(
                    key: const ValueKey('project_warnings'),
                    avatar: Icon(
                      Icons.warning_amber,
                      size: 18,
                      color: foregroundOn(
                        theme.colorScheme,
                        theme.colorScheme.errorContainer,
                      ),
                    ),
                    label: Text(
                      '$warnings to check',
                      style: TextStyle(
                        color: foregroundOn(
                          theme.colorScheme,
                          theme.colorScheme.errorContainer,
                        ),
                      ),
                    ),
                    backgroundColor: theme.colorScheme.errorContainer,
                    // Straight to the rows it is talking about. Unpriced
                    // first when there are both: a part with no price makes
                    // the TOTAL wrong, which is worse than a part that is
                    // merely on nobody's order yet.
                    onPressed:
                        estimate.unpricedParts > 0 ||
                            estimate.untaggedParts > 0 ||
                            estimate.undrivenDevices > 0
                        ? () => setState(() {
                              _pane = _ProjectPane.parts;
                              _vendorFilter = estimate.unpricedParts > 0
                                  ? _unpricedFilter
                                  : estimate.untaggedParts > 0
                                  ? _untaggedFilter
                                  : _undrivenFilter;
                              _search = '';
                            })
                        : null,
                  ),
                ),
              // The date the building has to be finished by, beside the money
              // rather than buried in the timeline pane — it is the one figure
              // on this tab that every other date is derived from, and a
              // deadline nobody can see from the top of the screen is a
              // deadline nobody sets.
              DeadlineChip(estimate: estimate),
              if (provider.projectDirty)
                Text(
                  'Unsaved',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: errorTextOn(theme.colorScheme, theme.cardColor),
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          if (!kPaneStrip) const SizedBox(height: 10),
          // The pane switcher on its own line now that the file actions have
          // gone up to the top of the tab. Still a Wrap rather than a bare
          // button: it keeps its natural width instead of being stretched to
          // the header's, and a switcher that has grown an eighth pane drops
          // onto a second line on a narrow window rather than overflowing it.
          // (Replaced by the strip pinned across the top - [kPaneStrip].)
          if (!kPaneStrip)
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<_ProjectPane>(
                segments: [
                  for (final pane in _ProjectPane.values)
                    ButtonSegment(
                      value: pane,
                      // THE KEY IS ON WHICHEVER HALF IS SHOWING. A segment is
                      // the pane, and which of its two shapes is on screen is
                      // a question about the width of the window - so anything
                      // looking for a pane has to find it either way. When the
                      // label is there it carries the key; when it has gone,
                      // the icon does.
                      icon: Icon(
                        pane.icon,
                        size: gridMetric(context, 18),
                        key: paneCompact
                            ? ValueKey('project_pane_${pane.name}')
                            : null,
                      ),
                      // The label goes when the window cannot hold all of
                      // them. Eight labeled segments are wider than a narrow
                      // window on their own, and a switcher that overflows is
                      // a pane nobody can reach — the icons are the same eight
                      // targets, in the same order, with the name on a
                      // tooltip.
                      tooltip: paneCompact
                          ? (pane == _ProjectPane.todo && openTodos > 0
                              ? '${pane.label} ($openTodos open)'
                              : pane.label)
                          : null,
                      // The open count rides on the tab itself. A to-do list
                      // that has to be opened to find out whether it has
                      // anything on it is one nobody opens.
                      // Keyed: a pane's LABEL is not a unique thing to find
                      // by any more — 'Notes' is also a column on the room
                      // list — and a test that taps the wrong one of three
                      // matches is a test that fails for the wrong reason.
                      label: paneCompact
                          ? null
                          : Text(
                              _paneLabel(pane, openTodos),
                              key: ValueKey('project_pane_${pane.name}'),
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                            ),
                    ),
                ],
                selected: {_pane},
                onSelectionChanged: (s) => _showPane(s.first),
                // With the labels gone the icon IS the pane, so the selected
                // one must keep it. The default swaps in a tick, which on a
                // labeled switcher marks the choice and on this one erases
                // the only thing naming it.
                showSelectedIcon: !paneCompact,
              ),
            ],
          ),
        ],
      ),
    );
    });
  }

  /// One file or export action, labeled while there is room for the label.
  ///
  /// COMPACT IS ICON-ONLY, not a smaller label and not an overflow menu. Eight
  /// labeled buttons need most of a wide window; on a narrow one they wrapped
  /// onto a third line and pushed the last of them past the edge, which is how
  /// Quote requests became a button nobody could press. As icons all eight
  /// stay on one line, in the same order, in the same place — and the label
  /// they lose comes back as the tooltip, which is where the name of a control
  /// somebody uses twice a week belongs anyway.
  ///
  /// An overflow menu was the other option and is worse: it would hide exactly
  /// the two buttons this tab exists to produce, and hide them only on the
  /// small screens where hunting through a menu costs the most.
  Widget _action({
    required bool compact,
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    Key? buttonKey,
    _ActionEmphasis emphasis = _ActionEmphasis.plain,
  }) {
    final glyph = Icon(icon, size: 18);
    if (compact) {
      return switch (emphasis) {
        _ActionEmphasis.plain => IconButton(
          key: buttonKey,
          tooltip: label,
          onPressed: onPressed,
          icon: glyph,
        ),
        _ActionEmphasis.tonal => IconButton.filledTonal(
          key: buttonKey,
          tooltip: label,
          onPressed: onPressed,
          icon: glyph,
        ),
        _ActionEmphasis.filled => IconButton.filled(
          key: buttonKey,
          tooltip: label,
          onPressed: onPressed,
          icon: glyph,
        ),
      };
    }

    final text = Text(label);
    return switch (emphasis) {
      _ActionEmphasis.plain => TextButton.icon(
        key: buttonKey,
        onPressed: onPressed,
        icon: glyph,
        label: text,
      ),
      _ActionEmphasis.tonal => FilledButton.tonalIcon(
        key: buttonKey,
        onPressed: onPressed,
        icon: glyph,
        label: text,
      ),
      _ActionEmphasis.filled => FilledButton.icon(
        key: buttonKey,
        onPressed: onPressed,
        icon: glyph,
        label: text,
      ),
    };
  }

  /// The project's name, building and project number.
  ///
  /// Side by side while there is room, stacked when there is not: the name is
  /// the wide one and the other two are short codes, so a narrow window keeps
  /// a usable name field by giving the codes a line of their own rather than
  /// by shaving every field down to a few characters each.
  Widget _identity(
    AppStateProvider provider, {
    required bool compact,
    double width = double.infinity,
  }) {
    final compactWidth = width;
    final name = LiveTextField(
      fieldId: 'project_name_${provider.currentProjectPath}',
      initial: provider.project.name,
      label: 'Project',
      hint: 'Meriam Library AV refresh',
      onChanged: (v) => provider.setProjectField(name: v),
    );
    final building = Row(
      children: [
        Expanded(
          child: LiveTextField(
            fieldId: 'project_bldg_${provider.currentProjectPath}',
            initial: provider.project.building,
            label: 'Buildings',
            hint: 'ARTS, HOLT',
            onChanged: (v) => provider.setProjectField(building: v),
          ),
        ),
        _BuildingPicker(provider: provider),
      ],
    );
    final job = LiveTextField(
      fieldId: 'project_number_${provider.currentProjectPath}',
      initial: provider.project.projectNumber,
      label: 'Project number',
      onChanged: (v) => provider.setProjectField(projectNumber: v),
    );
    // Every room's rate unless the room sets its own. Blank is the app's.
    final taxRate = provider.project.taxPercent;
    final tax = LiveTextField(
      fieldId: 'project_tax_${provider.currentProjectPath}',
      initial: taxRate == null ? '' : trimNumber(taxRate),
      label: 'Tax rate',
      hint: trimNumber(provider.defaultTaxPercent),
      warn: (taxRate ?? provider.defaultTaxPercent) == 0,
      hintIsValue: true,
      suffix: '%',
      numeric: true,
      onChanged: (v) => provider.setProjectTaxPercent(
        v.trim().isEmpty ? null : double.tryParse(v) ?? 0,
      ),
    );
    // When the job is built: the replacement plan ages equipment with no
    // install date of its own from it. A year alone is the first of January.
    final buildDate = ProcurementDateField(
      key: ValueKey('project_build_date_${provider.currentProjectPath}'),
      label: 'Build date',
      value: provider.project.buildDate,
      onChanged: provider.setProjectBuildDate,
    );
    // WHO THE JOB IS FOR, beside what it is called. It goes out on the
    // workbook's first sheet and on every quote request, and until it was here
    // the only way to set it was through the API - a field on a document
    // nobody could fill in.
    //
    // Second rather than last: it is prose like the name, and the two short
    // codes belong together at the end. Put last, a narrow window would strand
    // a full-width prose field underneath a row of two codes.
    final stakeholder = LiveTextField(
      fieldId: 'project_stakeholder_${provider.currentProjectPath}',
      initial: provider.project.stakeholder,
      label: 'Stakeholder',
      hint: 'Physics department',
      onChanged: (v) => provider.setProjectField(stakeholder: v),
    );

    if (!compact) {
      return Row(
        children: [
          // The name gets the larger share: it is the longest of the four and
          // the one every other screen refers back to.
          Expanded(flex: 3, child: name),
          const SizedBox(width: 8),
          Expanded(flex: 2, child: stakeholder),
          const SizedBox(width: 8),
          SizedBox(width: 200, child: building),
          const SizedBox(width: 8),
          SizedBox(width: 140, child: job),
          const SizedBox(width: 8),
          SizedBox(width: 100, child: tax),
          const SizedBox(width: 8),
          SizedBox(width: 180, child: buildDate),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        name,
        const SizedBox(height: 8),
        stakeholder,
        const SizedBox(height: 8),
        // iPhone: two to a row - four fields across a phone left each a
        // letter or two wide.
        // Narrow - a phone: the buildings (with their picker) on a line of
        // their own, then the number and the tax rate, then the date.
        if (isPhone(context) || compactWidth < 520) ...[
          building,
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: job),
              const SizedBox(width: 8),
              SizedBox(width: 100, child: tax),
            ],
          ),
          const SizedBox(height: 8),
          buildDate,
        ] else
        Row(
          children: [
            Expanded(child: building),
            const SizedBox(width: 8),
            Expanded(child: job),
            const SizedBox(width: 8),
            SizedBox(width: 100, child: tax),
            const SizedBox(width: 8),
            SizedBox(width: 180, child: buildDate),
          ],
        ),
      ],
    );
  }

  String _warningTooltip(ProjectEstimate estimate) => [
    if (estimate.failedRooms > 0)
      estimate.failedRooms == 1
          ? '1 room could not be read - the total is short.'
          : '${estimate.failedRooms} rooms could not be read - the total is '
                'short.',
    if (estimate.unpricedParts > 0)
      estimate.unpricedParts == 1
          ? '1 part is missing pricing.'
          : '${estimate.unpricedParts} parts are missing pricing.',
    if (estimate.untaggedParts > 0)
      estimate.untaggedParts == 1
          ? '1 item is missing a vendor and will not be tracked.'
          : '${estimate.untaggedParts} items are missing a vendor and will '
                'not be tracked.',
    if (estimate.undrivenDevices > 0)
      estimate.undrivenDevices == 1
          ? '1 device has no control module - quoted, but it will not '
                'commission as it stands.'
          : '${estimate.undrivenDevices} devices have no control module - '
                'quoted, but they will not commission as they stand.',
    if (estimate.mixedCurrency)
      'Rooms are quoted in different currencies and are being added anyway.',
  ].join('\n');
}

//// Puts a price on a part from the parts list, either way.
///
/// Two buttons rather than a checkbox, because they are two different
/// decisions and the wrong one is not obviously wrong afterwards:
///
///   * SAVE TO CATALOG is for a part that simply had no price on file. It is a
///     fact about the product; every room and every future job gets it.
///   * PRICE ON THIS JOB is for a figure that was negotiated. The catalog goes
///     on saying list price and this job says what was agreed.
///
/// The rooms it would touch are named before either button is pressed, because
/// "this writes nine files" is not something to discover afterwards.
Future<void> showPartPriceDialog(
  BuildContext context,
  AppStateProvider provider,
  MasterPartLine line,
  String currency,
) async {
  final rooms = roomsCarrying(provider, line);
  final controller = TextEditingController(
    text: line.unpriced ? '' : trimNumber(line.unitPrice),
  );
  final messenger = ScaffoldMessenger.of(context);

  final answer = await showDialog<String>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      return StatefulBuilder(
        builder: (ctx, setLocal) {
          final price = double.tryParse(controller.text.trim()) ?? 0;
          final valid = price > 0;
          final hasModel = line.model.trim().isNotEmpty;

          return AlertDialog(
            key: const ValueKey('part_price_dialog'),
            title: Text(
              line.model.trim().isEmpty ? line.description : line.model.trim(),
            ),
            content: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.description, style: theme.textTheme.bodySmall),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('part_price_field'),
                    controller: controller,
                    autofocus: true,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Unit price',
                      prefixText: currency,
                      border: const OutlineInputBorder(),
                      helperText:
                          '${trimNumber(line.qty)} on this job, across '
                          '${rooms.length} room${rooms.length == 1 ? '' : 's'}',
                    ),
                    onChanged: (_) => setLocal(() {}),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    rooms.isEmpty
                        ? 'No room on this project carries this part.'
                        : 'Pricing it on this job writes '
                            '${rooms.length == 1 ? 'one room' : '${rooms.length} rooms'}: '
                            '${rooms.join(', ')}.',
                    style: theme.textTheme.bodySmall,
                  ),
                  if (!hasModel) ...[
                    const SizedBox(height: 8),
                    Text(
                      'This part has no model, so the catalog has nothing to '
                      'file a price under - only the job price is available.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: errorTextOn(theme.colorScheme,
                            theme.dialogTheme.backgroundColor ??
                                theme.colorScheme.surface),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'cancel'),
                child: const Text('Cancel'),
              ),
              TextButton(
                key: const ValueKey('price_this_job'),
                onPressed: valid && rooms.isNotEmpty
                    ? () => Navigator.pop(ctx, 'job')
                    : null,
                child: const Text('Price on this job only'),
              ),
              FilledButton(
                key: const ValueKey('price_to_catalog'),
                onPressed:
                    valid && hasModel ? () => Navigator.pop(ctx, 'catalog') : null,
                child: const Text('Save to catalog'),
              ),
            ],
          );
        },
      );
    },
  );

  final price = double.tryParse(controller.text.trim()) ?? 0;
  controller.dispose();
  if (answer == null || answer == 'cancel' || price <= 0) return;

  if (answer == 'catalog') {
    final saved =
        await priceInCatalog(provider: provider, line: line, price: price);
    showTimedSnackBar(
      messenger,
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(
          saved.startsWith('Error')
              ? saved
              : '${line.model} priced at ${formatMoney(price, currency)} in '
                  'the catalog. Every room prices from it.',
        ),
        backgroundColor:
            saved.startsWith('Error') ? snackErrorFillOn(messenger) : null,
      ),
    );
    return;
  }

  if (!context.mounted) return;
  final result = await _withProgress(
    context,
    title: 'Pricing ${line.description} in every room',
    verb: 'Writing',
    work: (report) => priceAcrossProject(
      provider: provider,
      line: line,
      price: price,
      onProgress: report,
    ),
  );
  if (result == null) return;
  final parts = [
    if (result.roomsWritten > 0)
      '${result.roomsWritten} room'
          '${result.roomsWritten == 1 ? '' : 's'} written',
    if (result.openRoomChanged)
      'the open room changed on screen - save it to keep the price',
    if (result.failures.isNotEmpty)
      '${result.failures.length} could not be written: '
          '${result.failures.join('; ')}',
  ];
  showTimedSnackBar(
    messenger,
    SnackBar(
      duration: const Duration(seconds: 8),
      content: Text(
        '${line.description} priced at ${formatMoney(price, currency)} on this '
        'job - ${parts.join('; ')}.',
      ),
      backgroundColor:
          result.failures.isEmpty ? null : snackErrorFillOn(messenger),
    ),
  );
}

/// The rooms whose totals moved since the job was last opened, and by how
/// much. The project file already records the new figures.
class _RoomsChangedNotice extends StatelessWidget {
  final List<({String room, double before, double after})> changes;
  final String currency;
  final VoidCallback onDismiss;

  const _RoomsChangedNotice({
    required this.changes,
    required this.currency,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      key: const ValueKey('project_rooms_changed'),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.update,
              size: 20,
              color: scheme.onSecondaryContainer,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${changes.length} room${changes.length == 1 ? '' : 's'} '
                  'changed since this job was last opened. The totals below '
                  'are current, and the project file has been updated.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSecondaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                for (final c in changes)
                  Text(
                    '${c.room}: ${formatMoney(c.before, currency)} '
                    '→ ${formatMoney(c.after, currency)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('project_rooms_changed_dismiss'),
            tooltip: 'Dismiss',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.close, color: scheme.onSecondaryContainer),
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}

// A labeled figure in the header strip.
/// The job's buildings, each with a box: unticked ones are left off the
/// page. Every one is ticked when a project opens.
class _BuildingPicker extends StatelessWidget {
  final AppStateProvider provider;

  const _BuildingPicker({required this.provider});

  @override
  Widget build(BuildContext context) {
    final full = provider.priceProject();
    final buildings = projectBuildings(provider.project, full);
    final hidden = provider.hiddenProjectBuildings;
    final theme = Theme.of(context);
    return MenuAnchor(
      menuChildren: [
        CheckboxMenuButton(
          key: const ValueKey('project_buildings_all'),
          value: hidden.isEmpty,
          closeOnActivate: false,
          onChanged: (_) => provider.showAllProjectBuildings(),
          child: const Text('All buildings'),
        ),
        const Divider(height: 1),
        if (buildings.isEmpty)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('No buildings yet'),
          ),
        for (final b in buildings)
          CheckboxMenuButton(
            key: ValueKey('project_building_${b.name}'),
            value: !hidden.contains(b.name),
            closeOnActivate: false,
            onChanged: (on) =>
                provider.setProjectBuildingShown(b.name, on ?? true),
            child: Row(
              children: [
                SizedBox(
                  width: 120,
                  child: Text(b.name.isEmpty ? 'No building code' : b.name),
                ),
                SizedBox(
                  width: 70,
                  child: Text(
                    '${b.rooms} room${b.rooms == 1 ? '' : 's'}',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                SizedBox(
                  width: 110,
                  child: Text(
                    formatMoney(b.total, full.currency),
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
          ),
      ],
      builder: (context, controller, _) => IconButton(
        key: const ValueKey('project_buildings_menu'),
        tooltip: 'Buildings on this job and their totals',
        icon: Icon(
          hidden.isEmpty ? Icons.arrow_drop_down : Icons.filter_alt,
          color: hidden.isEmpty ? null : theme.colorScheme.primary,
        ),
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }
}

class _TotalChip extends StatelessWidget {
  final String label;
  final String value;
  final bool emphasis;
  final VoidCallback? onTap;
  final String? tooltip;

  const _TotalChip({
    super.key,
    required this.label,
    required this.value,
    this.emphasis = false,
    this.onTap,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    // THE PROJECT TOTAL IS PAINTED ON THE USER'S ACCENT, so its ink cannot be
    // the page's ink.
    //
    // The emphasis chip fills with primaryContainer — which in the Classic
    // theme is derived from a color somebody picks out of a wheel. The label
    // and the figure were being drawn in the text theme's default color,
    // which is chosen for the PAGE behind them, not for this fill: pick a dark
    // accent and the one number the tab exists for went dark-on-dark. Measured
    // against the fill it is actually going on, so a dark accent gets white
    // and a light one gets black, with the scheme's own pairing preferred
    // whenever it genuinely reads.
    final fill = emphasis
        ? scheme.primaryContainer
        : scheme.surfaceContainerHighest;
    final ink = readableOn(
      fill,
      prefer: [
        emphasis ? scheme.onPrimaryContainer : scheme.onSurface,
        scheme.onSurface,
      ],
    );
    // The label is the quiet half, so it is allowed to be dimmer — but only as
    // far as its own contrast holds. Faded to 75% and re-measured rather than
    // assumed: 75% of an ink that only just cleared the threshold does not.
    //
    // MEASURED AS THE SMALL TEXT IT IS. This asked for the large-text bar of
    // 3:1 while being drawn at eleven points, which on a slate accent put
    // "Project total" on its own fill at 4.45:1 - under the bar for body text,
    // and the caption over the one figure this tab exists for.
    final labelInk = readableOn(
      fill,
      prefer: [Color.alphaBlend(ink.withValues(alpha: 0.75), fill), ink],
    );

    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: theme.textTheme.labelSmall?.copyWith(
                color: labelInk,
              )),
              if (onTap != null) ...[
                const SizedBox(width: 4),
                Icon(Icons.open_in_new, size: 11, color: labelInk),
              ],
            ],
          ),
          Text(
            value,
            style:
                (emphasis
                        ? theme.textTheme.titleLarge
                        : theme.textTheme.titleMedium)
                    ?.copyWith(fontWeight: FontWeight.bold, color: ink),
          ),
        ],
      ),
    );
    if (onTap == null) return chip;
    return Tooltip(
      message: tooltip ?? '',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: chip,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
//  ROOMS
// ---------------------------------------------------------------------------

/// The Rooms pane, as slivers for the tab's one scroll view.
List<Widget> roomsSlivers(BuildContext context, ProjectEstimate estimate) {
  final provider = context.read<AppStateProvider>();
  final theme = Theme.of(context);
  // The rooms with no config file behind them - see manual_room_lines.dart.
  // Off the project rather than off the estimate: they are not priced from
  // parts, so the estimate has nothing to say about them.
  // Sorted as asked; the order added is the quote's own order.
  final sort = context.watch<AppStateProvider>().projectRoomSort;
  int byPriority(int a, int b) =>
      (a > 0 ? a : 1 << 20).compareTo(b > 0 ? b : 1 << 20);
  final rooms = [...estimate.rooms];
  final lines = [...provider.project.manualRooms];
  switch (sort) {
    case ProjectRoomSort.added:
      break;
    case ProjectRoomSort.name:
      rooms.sort((a, b) => compareRoomNames(a.name, b.name));
      lines.sort((a, b) => compareRoomNames(a.name, b.name));
    case ProjectRoomSort.priority:
      rooms.sort((a, b) {
        final p = byPriority(a.ref.priority, b.ref.priority);
        return p != 0 ? p : compareRoomNames(a.name, b.name);
      });
      lines.sort((a, b) {
        final p = byPriority(a.priority, b.priority);
        return p != 0 ? p : compareRoomNames(a.name, b.name);
      });
  }
  final movable = sort == ProjectRoomSort.added;
  // ONE LIST AT A TIME: the priority list or every room, switched above
  // them. A job with no priorities has only the one.
  final hasPriorities = projectHasFunding(provider);
  final showPriorities = hasPriorities &&
      context.watch<AppStateProvider>().projectRoomsByPriority;

  return [
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
        // WRAPPED, AND THE SENTENCE ON ITS OWN LINE.
        //
        // It used to be a Row of two buttons with the note Expanded into
        // whatever was left. A third button is one more than that arrangement
        // can carry: at 700px the note had no room to shrink into and the Row
        // overflowed, which paints the striped bar over the button rather than
        // moving it. A Wrap drops whatever does not fit onto the next line, so
        // every door is still reachable on a narrow window, and the note sits
        // under them where it reads as a note rather than as a fourth control.
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final picked = await pickFilesCompat(
                      dialogTitle: 'Add room configs to the project',
                      type: FileType.custom,
                      allowedExtensions: const ['json'],
                      allowMultiple: true,
                    );
                    if (picked == null) return;
                    final problems = <String>[];
                    var added = 0;
                    for (final f in picked.files) {
                      if (f.path == null) continue;
                      final error = provider.addRoomToProject(f.path!);
                      if (error.isEmpty) {
                        added++;
                      } else {
                        problems.add(error);
                      }
                    }
                    if (!context.mounted) return;
                    showTimedSnackBar(
                      ScaffoldMessenger.of(context),
                      SnackBar(
                        duration: const Duration(seconds: 5),
                        content: Text(
                          problems.isEmpty
                              ? '$added room${added == 1 ? '' : 's'} added.'
                              : '$added added. ${problems.join(' ')}',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add rooms…'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    final error = provider.addCurrentRoomToProject();
                    if (!context.mounted) return;
                    showTimedSnackBar(
                      ScaffoldMessenger.of(context),
                      SnackBar(
                        duration: const Duration(seconds: 5),
                        content: Text(
                          error.isEmpty ? 'Added the open room.' : error,
                        ),
                        backgroundColor: error.isEmpty
                            ? null
                            : errorTextOn(Theme.of(context).colorScheme,
                                Theme.of(context).cardColor),
                      ),
                    );
                  },
                  icon: const Icon(Icons.playlist_add, size: 18),
                  label: const Text('Add the open room'),
                ),
                // THE THIRD KIND OF ROOM. Most of an estate has never
                // been through this app, and a job imported off a refresh
                // spreadsheet has no config files at all - see
                // manual_room_lines.dart. Offered beside the other two
                // rather than buried, because on those jobs it is the only
                // one of the three that does anything.
                const AddManualRoomLineButton(),
                const PasteRoomListButton(),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Rooms are references. Fix a price on the room’s own Cost tab, '
              'then Refresh. A line item is priced here.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    ),
    // THE BUDGET, above the rooms: the number the job has to come in under,
    // what has gone against it so far, and what the rooms come to. See
    // project_budget_view.dart.
    SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      sliver: SliverToBoxAdapter(
        child: ProjectBudgetCard(
          estimateTotal: estimate.grandTotal,
          currency: estimate.currency,
          optionalTotal: estimate.optionalTotal,
          hasOptional: estimate.hasOptional,
          optionRooms: [
            for (final r in estimate.costedRooms)
              if (r.hasOptions) r,
          ],
          inKind: estimate.inKindLines,
        ),
      ),
    ),
    if (hasPriorities)
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        sliver: SliverToBoxAdapter(
          child: Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<bool>(
              key: const ValueKey('project_rooms_view'),
              segments: const [
                ButtonSegment(
                  value: true,
                  label: Text('Priority list'),
                  icon: Icon(Icons.format_list_numbered),
                ),
                ButtonSegment(
                  value: false,
                  label: Text('All rooms'),
                  icon: Icon(Icons.meeting_room_outlined),
                ),
              ],
              selected: {showPriorities},
              onSelectionChanged: (v) =>
                  provider.setProjectRoomsByPriority(v.first),
            ),
          ),
        ),
      ),
    // The priority list's own controls, under the switch as the room list's
    // are: every priority group open or shut.
    if (showPriorities)
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
        sliver: SliverToBoxAdapter(
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton.icon(
                key: const ValueKey('funding_expand_all'),
                onPressed: () => ProjectFold.instance.setAllPriorities(true),
                icon: const Icon(Icons.unfold_more, size: 18),
                label: const Text('Expand all'),
              ),
              TextButton.icon(
                key: const ValueKey('funding_collapse_all'),
                onPressed: () => ProjectFold.instance.setAllPriorities(false),
                icon: const Icon(Icons.unfold_less, size: 18),
                label: const Text('Collapse all'),
              ),
              // How the priority list orders its rooms.
              const FundingSortDropdown(),
            ],
          ),
        ),
      ),
    // Which rooms go first and what each is allowed. See
    // project_funding_view.dart.
    if (showPriorities)
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        sliver: SliverToBoxAdapter(
          child: ProjectFundingCard(estimate: estimate),
        ),
      ),
    // A JOB CAN BE ALL LINE ITEMS. An empty room list used to be the end of
    // this pane, which read as "there is nothing on this job" on the exact
    // jobs where there are thirty-four rooms on a refresh plan - they simply
    // have no config files behind them. The pane is empty only when BOTH
    // lists are.
    if (estimate.rooms.isEmpty && lines.isEmpty)
      const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'No rooms on this project yet.\n\n'
              'Add the config.json files for the rooms in this building and '
              'they will be priced together. Or add a line item for a room '
              'nobody has drawn, and it goes on the replacement plan with a '
              'date, a life and a figure.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      )
    else ...[
      // THE LIST'S OWN CONTROLS, beside it: how it is sorted, and every row
      // open or shut.
      if (!showPriorities && (estimate.rooms.isNotEmpty || lines.isNotEmpty))
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          sliver: SliverToBoxAdapter(
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton.icon(
                  key: const ValueKey('project_rooms_expand_all'),
                  onPressed: () => ProjectFold.instance.setAllRooms(true),
                  icon: const Icon(Icons.unfold_more, size: 18),
                  label: const Text('Expand all'),
                ),
                TextButton.icon(
                  key: const ValueKey('project_rooms_collapse_all'),
                  onPressed: () => ProjectFold.instance.setAllRooms(false),
                  icon: const Icon(Icons.unfold_less, size: 18),
                  label: const Text('Collapse all'),
                ),
                // How the list below is ordered.
                // A set width, so large text shortens the label rather than
                // pushing the control off a narrow window.
                SizedBox(
                  width: 190,
                  child: DropdownButton<ProjectRoomSort>(
                    key: const ValueKey('project_room_sort'),
                    value: sort,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final s in ProjectRoomSort.values)
                        DropdownMenuItem(
                          value: s,
                          child: Text(
                            'Sort: ${s.label}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (s) {
                      if (s != null) provider.setProjectRoomSort(s);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      if (!showPriorities && estimate.rooms.isNotEmpty)
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.separated(
            itemCount: rooms.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (context, index) => _RoomRow(
              room: rooms[index],
              currency: estimate.currency,
              inKindColumn: estimate.costedRooms
                  .any((r) => (r.estimate?.inKindTotal ?? 0) > 0),
              optionsColumn: estimate.hasOptional,
              // Moving a room only means something in the order added.
              isFirst: !movable || index == 0,
              isLast: !movable || index == rooms.length - 1,
            ),
          ),
        ),
      // THE ROOMS WITH NO CONFIG, ON A LIST OF THEIR OWN.
      //
      // Not mixed in with the drawn ones: the two are different kinds of row -
      // one is priced from its parts and one is a figure somebody typed - and
      // interleaving them would put an estimate and a quote under the same
      // heading. Below rather than above, because on a job that has both, the
      // drawn rooms are the ones with something to check.
      if (!showPriorities && lines.isNotEmpty) ...[
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            16,
            estimate.rooms.isEmpty ? 4 : 18,
            16,
            8,
          ),
          sliver: SliverToBoxAdapter(
            child: ManualRoomLinesHeading(count: lines.length),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.separated(
            itemCount: lines.length,
            separatorBuilder: (_, _) => const SizedBox(height: 6),
            itemBuilder: (context, index) => ManualRoomLineCard(
              room: lines[index],
              currency: estimate.currency,
            ),
          ),
        ),
      ],
      // Its own sliver rather than the last row of the list, so it is exactly
      // as tall as its contents and can never end up scrolling inside the
      // scroll it already sits in.
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        sliver: SliverToBoxAdapter(child: _BuildingTotals(estimate: estimate)),
      ),
    ],
  ];
}

// ---------------------------------------------------------------------------
//  FROM A FLAG TO THE THING IT IS ABOUT
// ---------------------------------------------------------------------------
//  A flag on the project tab names a fault in a ROOM - three lines with no
//  price, a device with no driver - and the place that fault is fixed is a
//  room-level page one room-switch and one tab away. Reading the flag and then
//  hunting for the room in the picker is most of the work of acting on it,
//  which is why flags get read and not acted on.
//
//  DOUBLE-CLICK, NOT CLICK. Every one of these targets already had a single
//  click that does something useful and smaller - copy the list, set the
//  price - and taking that away to add a jump would be trading a control
//  somebody uses for one they might. A double-click is the ordinary gesture
//  for "open this", it is free on all three, and the tooltip on each says so
//  rather than leaving it to be discovered.

/// Makes [ref] the open room and lands on [tab] — the page the flag is about.
///
/// Goes through the SAME unsaved-work prompt every other way of switching
/// rooms does: switching reads the next room off disk, and two doors into one
/// action must not have two different answers to that question. A room that is
/// already open skips straight to the tab, prompt and all — there is nothing
/// being left.
///
/// [what] is what the reader is being sent to look at, and it goes in the
/// confirmation: landing on a different tab is a big enough move that it has
/// to be narrated, or it reads as the app having lost the project.
Future<void> openProjectRoomOn(
  BuildContext context,
  ProjectRoomRef ref,
  AppTab tab,
  String what, {
  /// What to call the room in the confirmation — the name the reader was just
  /// looking at, which is not always the file's own.
  String roomName = '',

  /// The config section the page should open ON, when the flag is about one
  /// device rather than about the room — see
  /// [AppStateProvider.requestedDeviceKey]. Landing on the first of fourteen
  /// device tabs is most of the work of acting on a flag.
  String deviceKey = '',

  /// The Cost page line to center and light up when the flag is about one
  /// line - see [AppStateProvider.requestedCostLine].
  String costLineKey = '',

  /// Cost page lines to light while the page stays open - see
  /// [AppStateProvider.requestedCostLines].
  List<String> costLineKeys = const [],

  /// The AV Flow box to center and ring - see
  /// [AppStateProvider.requestedAvNode].
  String avNodeId = '',
}) async {
  final provider = context.read<AppStateProvider>();
  final messenger = ScaffoldMessenger.of(context);
  if (deviceKey.isNotEmpty) provider.requestDevice(deviceKey);

  if (provider.openProjectRoom?.id != ref.id) {
    if (!await confirmLeavingRoom(context, provider)) return;
    if (!context.mounted) return;
    final error = await provider.openProjectRoomRef(ref);
    if (error.isNotEmpty) {
      showTimedSnackBar(
        messenger,
        SnackBar(
          content: Text(error),
          backgroundColor: snackErrorFillOn(messenger),
        ),
      );
      return;
    }
    if (!context.mounted) return;
  }

  // After the room switch, which reads the room off disk: a request made
  // before it would be honored by the page of the room being left.
  if (costLineKey.isNotEmpty) provider.requestCostLine(costLineKey);
  if (costLineKeys.isNotEmpty) provider.requestCostLines(costLineKeys);
  if (avNodeId.isNotEmpty) provider.requestAvNode(avNodeId);
  provider.selectTab(tab.index);
  showTimedSnackBar(
    messenger,
    SnackBar(
      duration: const Duration(seconds: 3),
      content: Text(
        '${roomName.trim().isEmpty ? ref.fallbackName : roomName}: $what',
      ),
    ),
  );
}

class _RoomRow extends StatefulWidget {
  final ProjectRoomCost room;
  final String currency;
  final bool isFirst;
  final bool isLast;

  /// Some room on the list has an In kind or Options figure: every row keeps
  /// the column, so the figures line up down the list.
  final bool inKindColumn;
  final bool optionsColumn;

  const _RoomRow({
    required this.room,
    required this.currency,
    this.inKindColumn = false,
    this.optionsColumn = false,
    required this.isFirst,
    required this.isLast,
  });

  @override
  State<_RoomRow> createState() => _RoomRowState();
}

class _RoomRowState extends State<_RoomRow> {
  /// Open or collapsed - see [ProjectFold].
  bool get _expanded =>
      ProjectFold.instance.isOpen(ProjectFold.room(widget.room.ref.id));

  void _toggleExpanded() =>
      ProjectFold.instance.toggle(ProjectFold.room(widget.room.ref.id));

  void _refold() => setState(() {});

  @override
  void initState() {
    super.initState();
    ProjectFold.instance.addListener(_refold);
  }

  @override
  void dispose() {
    ProjectFold.instance.removeListener(_refold);
    super.dispose();
  }

  /// Whether the pointer is over the room's name.
  ///
  /// Stateful for one underline. A name that opens the room when you click it
  /// has to LOOK like it does — the whole reason this had to be asked for is
  /// that a row of plain text says nothing about being a way in — and a hover
  /// underline is the one affordance that costs no space on a row already
  /// carrying a checkbox, three figures and four buttons.
  bool _hoveringName = false;

  /// Opens this room on its Cost page, the same as its name on the funding
  /// list and the picker in the title bar. The open room just goes to Cost.
  Future<void> _open() => openProjectRoomOn(
        context,
        widget.room.ref,
        AppTab.cost,
        'its cost',
        roomName: widget.room.name,
      );

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final currency = widget.currency;
    final provider = context.watch<AppStateProvider>();
    final theme = Theme.of(context);
    final e = room.estimate;
    final dimmed = !room.ref.included;
    final isOpen = provider.openProjectRoom?.id == room.ref.id;
    final unsaved = isOpen && provider.roomShowsUnsaved;
    // The id "working on" and review marks use: the open room's from memory.
    final teamId = isOpen && provider.teamRoomId.isNotEmpty
        ? provider.teamRoomId
        : room.ok
            ? provider.teamRoomIdFor(room.room.config)
            : '';

    // The card's fill changes with the row's state — primaryContainer when it
    // is the open room, errorContainer when it could not be read — so the ink
    // on it has to be chosen against THAT, not against the page. Painting
    // colorScheme.primary on primaryContainer measured 1.2:1 on this app's
    // dark theme, which is text you cannot see at all.
    final fill = room.ok
        ? (isOpen
              ? theme.colorScheme.primaryContainer
              : dimmed
              ? theme.colorScheme.surfaceContainerLow
              : theme.colorScheme.surface)
        : theme.colorScheme.errorContainer;
    final ink = foregroundOn(theme.colorScheme, fill);
    final quiet = readableOn(
      fill,
      prefer: [theme.colorScheme.onSurfaceVariant, ink],
    );
    final alarm = errorOn(theme.colorScheme, fill);

    final include = Tooltip(
      message: room.ref.included
          ? 'Counted in the project total'
          : 'Kept on the job but out of the total - an alternate, or a later '
                'phase',
      child: Checkbox(
        value: room.ref.included,
        onChanged: (v) =>
            provider.updateProjectRoom(room.ref.id, included: v ?? true),
      ),
    );

    final name = _NameTarget(
      enabled: room.ok,
      hovering: _hoveringName,
      onHover: (v) => setState(() => _hoveringName = v),
      onTap: _open,
      tooltip: isOpen
          ? 'Go to the Cost page of this room'
          : 'Open ${room.name} on its Cost page',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            room.name,
            style: theme.textTheme.titleSmall?.copyWith(
              color: ink,
              // Struck through when the room is off the total, and underlined
              // while the pointer is over it.
              decoration: dimmed
                  ? TextDecoration.lineThrough
                  : (_hoveringName
                        ? TextDecoration.underline
                        : null),
              decorationColor: ink,
            ),
          ),
          // Editing now, working on, ready to approve, approved.
          RoomStatusIcons(roomId: teamId, color: ink, labels: true),
          if (_expanded || !room.ok)
          Text(
            room.ok ? room.ref.configPath : room.room.error,
            style: theme.textTheme.bodySmall?.copyWith(
              color: room.ok ? quiet : alarm,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          // The room in the editor is priced from MEMORY, so its row can be
          // ahead of its own file. Saying so is the price of that: a total
          // nobody can reconcile with the folder is a total nobody trusts.
          if (isOpen && _expanded)
            Row(
              children: [
                Icon(Icons.edit_note, size: 13, color: ink),
                const SizedBox(width: 4),
                // Expanded, because the unsaved wording is half a sentence
                // longer than the plain one and the column it sits in is
                // whatever the figures beside it leave over.
                Expanded(
                  child: Text(
                    unsaved
                        ? 'Open in the editor - counted with its unsaved '
                              'changes'
                        : 'Open in the editor',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: unsaved ? alarm : ink,
                      fontWeight: unsaved ? FontWeight.w600 : null,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );

    // THE THREE FIGURES, AS A BLOCK. They belong together — equipment plus
    // labor IS the room total — so they move together when the row runs out of
    // width rather than being squeezed one by one until the last two touch.
    List<Widget>? figuresFor({required bool stretch}) => e == null
        ? null
        : <Widget>[
            _cell(
              context,
              'Equipment',
              formatMoney(e.equipmentTotal, currency),
              ink: ink,
              quiet: quiet,
              stretch: stretch,
            ),
            _cell(
              context,
              'Labor',
              formatMoney(e.laborTotal, currency),
              ink: ink,
              quiet: quiet,
              stretch: stretch,
            ),
            _cell(
              context,
              'Room total',
              formatMoney(e.grandTotal, currency),
              ink: ink,
              quiet: quiet,
              bold: true,
              stretch: stretch,
            ),
            // Kept, blank, on a row without one, so the columns line up.
            if (widget.inKindColumn)
              _cell(
                context,
                'In kind',
                e.inKindTotal > 0 ? formatMoney(e.inKindTotal, currency) : '',
                ink: ink,
                quiet: quiet,
                stretch: stretch,
                blank: e.inKindTotal <= 0,
              ),
            if (widget.optionsColumn)
              _cell(
                context,
                'Options',
                room.hasOptions
                    ? formatMoney(
                        room.grandWithOptions - room.grandWithoutOptions,
                        currency,
                      )
                    : '',
                ink: ink,
                quiet: quiet,
                stretch: stretch,
                blank: !room.hasOptions,
              ),
            // Its optional upgrades, in the project total or out, and its
            // design options: icons in set places, so they line up too.
            SizedBox(
              width: 40,
              child: ProjectRoomOptionsButton.shows(room)
                  ? ProjectRoomOptionsButton(
                      room: room,
                      currency: currency,
                      ink: ink,
                    )
                  : null,
            ),
            SizedBox(
              width: 40,
              child: ProjectRoomDesignButton.shows(provider, room)
                  ? ProjectRoomDesignButton(
                      room: room,
                      currency: currency,
                      ink: ink,
                    )
                  : null,
            ),
          ];
    final figures = figuresFor(stretch: false);

    // WHAT IS TRUE ABOUT THIS ROOM that no other column asks — the asbestos
    // above the grid, the wall it shares with the studio.
    //
    // Editable here rather than read-only, because the moment somebody wants
    // to write one is while they are looking at the room list; sending them to
    // the Notes pane to type it is how it ends up in an email instead. The
    // same field, either way — the Notes pane and this column write to the
    // same place.
    //
    // One line, because a row is a row. The full text is in the tooltip and on
    // the Notes pane, which is where a long one belongs.
    final notes = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Notes', style: theme.textTheme.labelSmall?.copyWith(color: quiet)),
        Tooltip(
          message: room.ref.notes.trim().isEmpty
              ? 'Anything true of this room that the other columns do not '
                    'say. Goes out beside it on the workbook.'
              : room.ref.notes,
          child: LiveTextField(
            key: ValueKey('room_row_notes_${room.ref.id}'),
            fieldId: 'room_row_notes_${room.ref.id}',
            expandable: true,
            initial: room.ref.notes,
            hint: 'e.g. asbestos above the grid, contact facilities',
            onChanged: (v) =>
                provider.updateProjectRoom(room.ref.id, notes: v),
          ),
        ),
      ],
    );

    // WHAT IS FLAGGED, WORKED OUT ONCE. The list is a pass over the room's
    // estimate, and it was being built three times to draw one icon -
    // once to ask whether there was anything to say, once for the tooltip
    // and once more inside it.
    final flags = e == null ? const <String>[] : _roomFlags(room);

    final actions = <Widget>[
      // WHAT IS ODD ABOUT THIS ROOM. Bigger than the buttons beside it on
      // purpose: it is the one thing on the row that is not always there, and
      // at 18 pixels in the quiet ink it read as decoration.
      //
      // Pressing it COPIES. What it lists is the answer to "why is this room's
      // total short", and that question is nearly always being asked by
      // somebody who is not in front of the app: a tooltip can only be read,
      // and a list that has to be retyped into a message is one that arrives
      // shortened.
      //
      // DOUBLE-CLICKING GOES THERE. Nearly everything on this list is a
      // fault in one room's COST - lines with no price, labor with no rate
      // - and the page that fixes it is that room's own Cost tab. A room
      // with nothing on it at all is the exception and lands on the
      // drawing instead, because there is no cost to go and look at yet.
      //
      // An InkWell rather than an IconButton for exactly that: a button
      // has one gesture and this target needs two - the copy AND the jump.
      // Padded to the size of the button it replaces so the row does not
      // shift under it.
      if (e != null && flags.isNotEmpty)
        Tooltip(
          message:
              '${flags.join('\n')}\n\n'
              'Click to copy  ·  Double-click to open '
              '${room.room.isEmpty ? 'the drawing' : 'this room\'s Cost page'}',
          child: InkWell(
            key: ValueKey('room_row_flags_${room.ref.id}'),
            customBorder: const CircleBorder(),
            onTap: () => _copyFlags(room, flags),
            onDoubleTap: () => openProjectRoomOn(
              context,
              room.ref,
              room.room.isEmpty ? AppTab.avFlow : AppTab.cost,
              room.room.isEmpty
                  ? 'nothing is drawn in here yet'
                  : 'what the flag is about is on this page',
              roomName: room.name,
            ),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(Icons.info_outline, size: 24, color: quiet),
            ),
          ),
        )
      else
        // The flag's place, kept: a row with nothing flagged is as wide as
        // one with, so the columns beside it line up down the page.
        const SizedBox(width: 40, height: 40),
      // Ready for review / review complete.
      RoomReviewMenu(roomId: teamId, size: 18),
      IconButton(
        tooltip: 'Move up',
        icon: const Icon(Icons.arrow_upward, size: 18),
        onPressed: widget.isFirst
            ? null
            : () => provider.moveProjectRoom(room.ref.id, -1),
      ),
      IconButton(
        tooltip: 'Move down',
        icon: const Icon(Icons.arrow_downward, size: 18),
        onPressed: widget.isLast
            ? null
            : () => provider.moveProjectRoom(room.ref.id, 1),
      ),
      IconButton(
        tooltip: 'Remove from the project (the room file is untouched)',
        icon: const Icon(Icons.close, size: 18),
        onPressed: () => provider.removeRoomFromProject(room.ref.id),
      ),
    ];

    final expander = IconButton(
      key: ValueKey('room_row_expand_${room.ref.id}'),
      tooltip: _expanded ? 'Hide the room details' : 'Show the room details',
      visualDensity: VisualDensity.compact,
      icon: Icon(
        _expanded ? Icons.expand_less : Icons.expand_more,
        size: 20,
        color: ink,
      ),
      onPressed: _toggleExpanded,
    );

    // Outlined in the room's state: locked by you or someone else, ready to
    // approve, approved.
    return RoomToneHighlight(
      roomId: teamId,
      radius: 12,
      tint: false,
      child: Card(
      margin: EdgeInsets.zero,
      color: fill,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        // THE FIGURES DROP TO THEIR OWN LINE BEFORE THEY COLLIDE. Three money
        // columns, a notes field and four buttons do not fit beside a room
        // name on a narrow window — and at 150% no window is wide. Squeezed on
        // one line, Labor and Room total ended up touching, which on a sheet
        // of figures is two numbers read as one. Below the threshold the row
        // becomes two: what the room IS, then what it COSTS.
        child: LayoutBuilder(
          builder: (context, box) {
            // NARROW - a phone: the name and the total on the first line, the
            // buttons on their own line under them. Side by side, the five
            // buttons and the total left the name a letter wide.
            final narrow = box.maxWidth < 560;
            final buttonLine = Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: actions,
              ),
            );
            if (!_expanded && narrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      expander,
                      include,
                      Expanded(child: name),
                    ],
                  ),
                  // The total on the left of the button line, so the name
                  // keeps the whole of the first.
                  Row(
                    children: [
                      if (e != null)
                        SizedBox(
                          width: 130,
                          child: Row(
                            children: [
                              _cell(
                                context,
                                'Room total',
                                formatMoney(e.grandTotal, currency),
                                ink: ink,
                                quiet: quiet,
                                bold: true,
                              ),
                            ],
                          ),
                        ),
                      Expanded(child: buttonLine),
                    ],
                  ),
                ],
              );
            }
            // COLLAPSED: the name, the room total and the buttons.
            if (!_expanded) {
              return Row(
                children: [
                  expander,
                  include,
                  Expanded(flex: 3, child: name),
                  if (e != null)
                    SizedBox(
                      width: 150,
                      child: Row(
                        children: [
                          _cell(
                            context,
                            'Room total',
                            formatMoney(e.grandTotal, currency),
                            ink: ink,
                            quiet: quiet,
                            bold: true,
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(width: 4),
                  ...actions,
                ],
              );
            }
            if (box.maxWidth >= gridMetric(context, 900)) {
              final stretched = figuresFor(stretch: true);
              return Row(
                children: [
                  expander,
                  include,
                  Expanded(flex: 3, child: name),
                  // ONE BLOCK, ONE HEIGHT. The notes box is taller than a
                  // figure, and centered side by side their labels sat on
                  // different lines. Stretched to the same height, the labels
                  // run along the top and each figure sits level with the box.
                  Expanded(
                    flex: 6,
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (stretched != null)
                            ...stretched
                          else
                            const Expanded(flex: 3, child: SizedBox()),
                          const SizedBox(width: 8),
                          Expanded(flex: 3, child: notes),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  ...actions,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    expander,
                    include,
                    Expanded(child: name),
                    if (!narrow) ...actions,
                  ],
                ),
                if (narrow) buttonLine,
                if (figures != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 4),
                    child: Row(children: figures),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 4),
                  child: notes,
                ),
              ],
            );
          },
        ),
      ),
      ),
    );
  }

  /// Puts the room's flags on the clipboard, named so the paste stands alone.
  ///
  /// The room's code leads, because a bare list of "3 line(s) have no price"
  /// pasted into a message is a fact with no subject.
  Future<void> _copyFlags(
    ProjectRoomCost room,
    List<String> flags,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(
      ClipboardData(
        text: [
          room.codeName,
          for (final f in flags) '- $f',
        ].join('\n'),
      ),
    );
    if (!mounted) return;
    showTimedSnackBar(
      messenger,
      SnackBar(
        duration: const Duration(seconds: 3),
        content: Text('Copied what is flagged on ${room.codeName}'),
      ),
    );
  }

  static String _lines(int n) => '$n line${n == 1 ? '' : 's'}';

  static List<String> _roomFlags(ProjectRoomCost room) {
    final e = room.estimate!;
    return [
      if (room.room.isEmpty) 'Nothing drawn in this room yet.',
      if (e.unpricedLines > 0)
        '${_lines(e.unpricedLines)} ${e.unpricedLines == 1 ? 'has' : 'have'} '
            'no price - this room\'s total is short.',
      if (e.unratedLabor > 0)
        '${e.unratedLabor} labor ${e.unratedLabor == 1 ? 'line has' : 'lines have'} '
            'no rate on the rate card.',
      if (e.estimatedLines > 0)
        '${_lines(e.estimatedLines)} priced off the base-cost card - '
            'budgetary, not quoted.',
      if (e.otherTierLines > 0)
        '${_lines(e.otherTierLines)} could only be priced at the other '
            'pricing tier.',
      if (e.excludedLines > 0)
        '${_lines(e.excludedLines)} ${e.excludedLines == 1 ? 'is' : 'are'} '
            'drawn but deliberately not bought.',
    ];
  }

  /// One figure on the row, with the ink the ROW measured for its own fill.
  ///
  /// The colors are passed in rather than read off the theme because this
  /// cell is painted on four different backgrounds — the page, a dimmed
  /// surface, the accent when the room is open, and the error fill when it
  /// could not be read. Taking the text theme's default meant the open room's
  /// figures were drawn in a color chosen for the PAGE: on a dark accent,
  /// dark on dark, and the numbers on the row somebody is working in were the
  /// ones that disappeared.
  Widget _cell(
    BuildContext context,
    String label,
    String value, {
    required Color ink,
    required Color quiet,
    bool bold = false,

    /// True beside the notes box on the wide row: the figure fills the height
    /// it is given and sits level with the box, under a label at the top.
    bool stretch = false,

    /// The column is kept for the rows around it; this room has nothing in
    /// it, so not even the label shows.
    bool blank = false,
  }) {
    final theme = Theme.of(context);
    final figure = Text(
      value,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyMedium?.copyWith(
        fontWeight: bold ? FontWeight.bold : null,
        color: ink,
      ),
    );
    return Expanded(
      // A GAP THAT CANNOT BE SQUEEZED OUT. Three right-aligned figures in
      // three Expandeds have nothing between them but whatever slack is left,
      // and on a narrow card there is none - which put the end of Labor
      // against the start of Room total.
      child: Padding(
        padding: const EdgeInsets.only(left: 12),
        child: blank ? const SizedBox.shrink() : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(color: quiet),
            ),
            if (stretch)
              Expanded(
                child: Align(alignment: Alignment.centerLeft, child: figure),
              )
            else
              figure,
          ],
        ),
      ),
    );
  }
}

/// The room's name and path, as the way into that room.
///
/// Its own widget so the row above stays readable, and so the "is this even
/// clickable" question has exactly one answer: when [enabled], the pointer
/// turns into a hand, the region takes a hover highlight and a ripple, and the
/// name underlines. When it is not — because this is already the open room —
/// none of that happens and the tooltip says why rather than leaving somebody
/// clicking at a row that does nothing.
class _NameTarget extends StatelessWidget {
  final bool enabled;
  final bool hovering;
  final ValueChanged<bool> onHover;
  final VoidCallback onTap;
  final String tooltip;
  final Widget child;

  const _NameTarget({
    required this.enabled,
    required this.hovering,
    required this.onHover,
    required this.onTap,
    required this.tooltip,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    // Padded on the right so the ripple does not run under the figures beside
    // it, and given a radius so it reads as its own target rather than as the
    // whole card lighting up.
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
      child: child,
    );
    if (!enabled) {
      return Tooltip(message: tooltip, child: body);
    }
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        onHover: onHover,
        child: body,
      ),
    );
  }
}

class _BuildingTotals extends StatelessWidget {
  final ProjectEstimate estimate;
  const _BuildingTotals({required this.estimate});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget line(String label, double value, {bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: bold
                  ? theme.textTheme.titleSmall
                  : theme.textTheme.bodyMedium,
            ),
          ),
          Text(
            formatMoney(value, estimate.currency),
            style:
                (bold ? theme.textTheme.titleSmall : theme.textTheme.bodyMedium)
                    ?.copyWith(fontWeight: bold ? FontWeight.bold : null),
          ),
        ],
      ),
    );

    return Card(
      margin: const EdgeInsets.only(top: 10),
      color: theme.colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Building total', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            line('Equipment', estimate.equipmentTotal),
            line('Rack hardware', estimate.hardwareTotal),
            line('Cabling', estimate.cablingTotal),
            line('Other items', estimate.extrasTotal),
            const Divider(),
            line('Parts subtotal', estimate.partsTotal),
            line(
              'Labor (${trimNumber(estimate.laborCrewHours)} crew hrs, '
              '${trimNumber(estimate.laborHours)} total hrs)',
              estimate.laborTotal,
            ),
            if (estimate.shippingTotal > 0)
              line('Shipping', estimate.shippingTotal),
            line('Fees', estimate.feeTotal),
            line('Tax', estimate.taxTotal),
            const Divider(),
            line('Project total', estimate.grandTotal, bold: true),
            if (estimate.hasOptional) ...[
              line('Without options', estimate.grandWithoutOptions),
              line('With options', estimate.grandWithOptions),
            ],
            if (estimate.mixedCurrency)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Rooms on this project are quoted in different currencies. '
                  'The figures above add them as though they were the same '
                  'one - fix the room currencies before relying on any of it.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: errorOn(
                      theme.colorScheme,
                      theme.colorScheme.surfaceContainerHigh,
                    ),
                  ),
                ),
              ),
            // Fees and tax are per-room percentages, and a reader who assumes
            // otherwise will try to check the total with a calculator and
            // conclude the app is wrong.
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Fees and tax are each room’s own, applied at that '
                'room’s rates and then added - not a project-wide '
                'percentage.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
//  CORE COMPONENTS
// ---------------------------------------------------------------------------

/// THE ROOMS WITH DEVICES NOTHING WILL DRIVE, as rooms.
///
/// The master list answers "which parts have no driver" — the right question
/// when the fix is to write a driver or retire a product, and the wrong one
/// when the fix is to pick a module on a device. That fix happens in a ROOM,
/// on its Devices page, one room at a time, and working out which rooms those
/// are meant reading every filtered row and keeping a tally.
///
/// So the same facts, turned round: a room a line, what is undriven in it, and
/// the way in. Shown only while the list is filtered to the undriven parts,
/// because that is when it is the question being asked.
class _DriverGapRooms extends StatelessWidget {
  final ProjectEstimate estimate;

  const _DriverGapRooms({required this.estimate});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (estimate.controlGaps.isEmpty) return const SizedBox.shrink();

    // Room -> what is undriven in it, worst first. A room with six is the one
    // to open, and a list that ordered them by name would hide it.
    final byRoom = <String, ({ProjectRoomCost room, List<ControlGap> gaps})>{};
    for (final entry in estimate.controlGaps) {
      final at = byRoom[entry.room.ref.id];
      byRoom[entry.room.ref.id] = (
        room: entry.room,
        gaps: [...?at?.gaps, entry.gap],
      );
    }
    final rooms = byRoom.values.toList()
      ..sort((a, b) {
        final byCount = b.gaps
            .fold<int>(0, (s, g) => s + g.qty)
            .compareTo(a.gaps.fold<int>(0, (s, g) => s + g.qty));
        return byCount != 0
            ? byCount
            : a.room.name.toLowerCase().compareTo(b.room.name.toLowerCase());
      });

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Rooms affected (${rooms.length})',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 2),
              Text(
                'A module is picked on a device, on the room\'s own Devices '
                'page. Open the room to fix its list.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              for (final entry in rooms)
                _DriverGapRoomRow(room: entry.room, gaps: entry.gaps),
            ],
          ),
        ),
      ),
    );
  }
}

/// One room on the undriven list: which devices, and the way into each.
///
/// A ROOM IS NOT A DESTINATION. "BSS 103 has four undriven devices" and a
/// button that opens the room is two steps short: the reader lands on the
/// first of fourteen device tabs and starts hunting for the four the list was
/// about. So the devices are named one to a line, and each line opens the page
/// that fixes THAT device — its own tab under Devices when it has a config
/// block, the signal flow when it is a box somebody drew and never added.
class _DriverGapRoomRow extends StatelessWidget {
  final ProjectRoomCost room;
  final List<ControlGap> gaps;

  const _DriverGapRoomRow({required this.room, required this.gaps});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final devices = gaps.fold<int>(0, (s, g) => s + g.qty);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.link_off,
                size: 15,
                color: errorTextOn(theme.colorScheme, theme.cardColor),
              ),
              const SizedBox(width: 8),
              // The room's name opens it on its Cost page, the undriven
              // devices lit until the page is left.
              Flexible(
                child: Tooltip(
                  message: 'Open ${room.name} on its Cost page, with these '
                      'devices highlighted',
                  child: InkWell(
                    key: ValueKey('gap_room_cost_${room.ref.id}'),
                    borderRadius: BorderRadius.circular(3),
                    onTap: () => openProjectRoomOn(
                      context,
                      room.ref,
                      AppTab.cost,
                      'the devices with no control module are highlighted',
                      roomName: room.name,
                      costLineKeys: [
                        for (final g in gaps)
                          if (g.costLineKey.isNotEmpty) g.costLineKey,
                      ],
                    ),
                    child: Text(
                      room.name,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.primary,
                        decoration: TextDecoration.underline,
                        decorationColor: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ),
              ),
              Text(
                '  ·  $devices device${devices == 1 ? '' : 's'}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          for (final gap in gaps)
            Padding(
              padding: const EdgeInsets.only(left: 23, top: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${gap.device}${gap.qty > 1 ? '  ×${gap.qty}' : ''}'
                          '${gap.model.trim().isEmpty ? '' : '  ·  '
                              '${gap.model}'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                        // WHY it is on the list, which decides what to do
                        // about it: a driver to pick, a model to set, or a
                        // product that never had one.
                        Text(
                          gap.note,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton.icon(
                    key: ValueKey(
                      'gap_device_open_${room.ref.id}_'
                      '${gap.sectionKey.isEmpty ? gap.device : gap.sectionKey}',
                    ),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: Text(
                      gap.sectionKey.isEmpty ? 'Signal flow' : 'Open device',
                    ),
                    onPressed: () => gap.sectionKey.isEmpty
                        ? openProjectRoomOn(
                            context,
                            room.ref,
                            AppTab.avFlow,
                            '${gap.device} is drawn here with no config block '
                                'behind it',
                            roomName: room.name,
                            avNodeId: gap.nodeId,
                          )
                        : openProjectRoomOn(
                            context,
                            room.ref,
                            AppTab.devices,
                            'pick the control module for ${gap.device} here',
                            roomName: room.name,
                            deviceKey: gap.sectionKey,
                          ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// THE PRODUCTS SOMEBODY HAS ALREADY SETTLED, and the way to unsettle one.
///
/// "This product never needs a module" is a decision about a PRODUCT, saved to
/// the catalog, and it silences the flag in every room on the estate. That is
/// what makes it useful and what makes it worth checking: a laptop plate
/// marked by mistake is a device that never gets a driver and never gets
/// reported again.
///
/// So the job's own settled products are listed where the undriven ones are —
/// what is flagged, how many of it this job has, and one button to take the
/// flag off and put it back on the list. It reads as an acknowledgement: go
/// down it, agree with each line, and undo the one that is wrong.
class _SettledProducts extends StatelessWidget {
  final ProjectEstimate estimate;

  const _SettledProducts({required this.estimate});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final theme = Theme.of(context);

    final settled = [
      for (final line in estimate.master)
        if (line.model.trim().isNotEmpty &&
            provider.avModelNeverControlled(line.model))
          line,
    ];
    if (settled.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Flagged as needing no module (${settled.length})',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 2),
              Text(
                'These products are marked in the catalog as having no control '
                'interface, so no room asks for a driver for them. Check each '
                'one - and take the flag off any that does need driving.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              for (final line in settled)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.block,
                        size: 15,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              line.description.trim().isEmpty
                                  ? line.model
                                  : line.description,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium,
                            ),
                            Text(
                              [
                                line.model,
                                '${trimNumber(line.qty)} on this job',
                                '${line.qtyByRoom.length} room'
                                    '${line.qtyByRoom.length == 1 ? '' : 's'}',
                              ].join('  ·  '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton.icon(
                        key: ValueKey('unflag_${line.key}'),
                        icon: const Icon(Icons.undo, size: 16),
                        label: const Text('Needs a module'),
                        onPressed: () => _unflag(context, provider, line.model),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Takes the flag off, and says what that did.
  ///
  /// Straight through rather than behind a confirmation: putting a product
  /// BACK on the list of things to check is the safe direction, and the button
  /// that set the flag is one row away for anybody who changes their mind.
  Future<void> _unflag(
    BuildContext context,
    AppStateProvider provider,
    String model,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await provider.setModelNeverControlled(model, false);
    messenger.showSnackBar(
      SnackBar(
        content: Text(result.message),
        backgroundColor: result.ok ? null : snackErrorFillOn(messenger),
      ),
    );
  }
}

/// Master-list filters that are not a vendor id. Ids are always `vendor<n>`,
/// so these can never collide with one by accident.
///
/// Public because the filter is a piece of state on the tab and these are two
/// of the values it takes — the header's warning chip already reaches for the
/// unpriced one the same way.
const String kSparedFilter = '<spared>';
const String kNoSpareFilter = '<no-spare>';

/// Where a part has got to: on an order or not, delivered in full or not.
const String kOrderedFilter = '<ordered>';
const String kNotOrderedFilter = '<not-ordered>';
const String kDeliveredFilter = '<delivered>';
const String kNotDeliveredFilter = '<not-delivered>';
const String kInstalledFilter = '<installed>';
const String kNotInstalledFilter = '<not-installed>';
const String kNoQuoteOrderFilter = '<ordered-no-quote>';

/// True when [line] has a recorded order date.
bool partOrdered(BuildingProject project, MasterPartLine line) =>
    project.orderForPart(line.key)?.isOrdered ?? false;

/// True when every unit of [line] is on the delivery log.
bool partDelivered(BuildingProject project, MasterPartLine line) =>
    line.qty > 0 && project.deliveredOf(line.key, line.qty) >= line.qty;

/// The core components list, as slivers for the tab's one scroll view.
/// The Equipment pane room by room: a card per room, in the Rooms pane's
/// order, with that room's share of each part [shown] and what it comes to.
/// The search and the filter chips narrow it the same as the merged list.
List<Widget> _partsByRoomSlivers(
  BuildContext context,
  ProjectEstimate estimate,
  List<MasterPartLine> shown,
) {
  final theme = Theme.of(context);
  final sort = context.watch<AppStateProvider>().projectRoomSort;
  int rank(int p) => p > 0 ? p : 1 << 20;
  final rooms = [
    for (final r in estimate.rooms)
      if (r.ok && r.ref.included) r,
  ];
  switch (sort) {
    case ProjectRoomSort.added:
      break;
    case ProjectRoomSort.name:
      rooms.sort((a, b) => compareRoomNames(a.name, b.name));
    case ProjectRoomSort.priority:
      rooms.sort((a, b) {
        final p = rank(a.ref.priority).compareTo(rank(b.ref.priority));
        return p != 0 ? p : compareRoomNames(a.name, b.name);
      });
  }
  String money(double v) => formatMoney(v, estimate.currency);
  final muted = theme.textTheme.bodySmall?.copyWith(
    color: theme.colorScheme.onSurfaceVariant,
  );

  final cards = <Widget>[];
  for (final room in rooms) {
    final lines = [
      for (final l in shown)
        if ((l.qtyByRoom[room.ref.id] ?? 0) > 0) l,
    ];
    if (lines.isEmpty) continue;
    final total = lines.fold(
      0.0,
      (s, l) => s + l.qtyByRoom[room.ref.id]! * l.unitPrice,
    );
    // The room's first part with no price: the room name then links to its
    // Cost page, landed on that line - see [_openUnpricedOn].
    final unpriced = lines.where((l) => l.unpriced).firstOrNull;
    cards.add(
      Card(
        key: ValueKey('parts_room_${room.ref.id}'),
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: unpriced == null
                        ? Text(room.name, style: theme.textTheme.titleSmall)
                        : Align(
                            alignment: Alignment.centerLeft,
                            child: Tooltip(
                              message: 'Open ${room.name} on its Cost page, '
                                  'at ${unpriced.description} (not priced)',
                              child: InkWell(
                                key: ValueKey(
                                    'parts_room_unpriced_${room.ref.id}'),
                                borderRadius: BorderRadius.circular(3),
                                onTap: () =>
                                    _openUnpricedOn(context, room, unpriced),
                                child: Text(
                                  room.name,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    color: theme.colorScheme.primary,
                                    decoration: TextDecoration.underline,
                                    decorationColor: theme.colorScheme.primary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                  if (room.ref.priority > 0)
                    Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Text('Priority ${room.ref.priority}',
                          style: muted),
                    ),
                  Text(money(total), style: theme.textTheme.titleSmall),
                ],
              ),
              const Divider(height: 12),
              for (final l in lines)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 44,
                        child: Text(
                          '${trimNumber(l.qtyByRoom[room.ref.id]!)} x',
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(l.description,
                            overflow: TextOverflow.ellipsis),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          [l.model, l.partNumber]
                              .where((s) => s.trim().isNotEmpty)
                              .join('  ·  '),
                          style: muted,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      SizedBox(
                        width: 100,
                        child: Text(
                          l.unpriced ? 'not priced' : money(l.unitPrice),
                          textAlign: TextAlign.right,
                          style: muted,
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: Text(
                          money(l.qtyByRoom[room.ref.id]! * l.unitPrice),
                          textAlign: TextAlign.right,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  return [
    SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      sliver: cards.isEmpty
          ? const SliverToBoxAdapter(
              child: Text('No parts match in any room.'),
            )
          : SliverList.separated(
              itemCount: cards.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, i) => cards[i],
            ),
    ),
  ];
}

List<Widget> partsSlivers(
  BuildContext context, {
  required ProjectEstimate estimate,
  required String vendorFilter,
  required String untaggedFilter,
  required String undrivenFilter,
  required String unpricedFilter,
  required String search,
  required ValueChanged<String> onVendorFilter,
  required ValueChanged<String> onSearch,
  String spareRoom = '',
  ValueChanged<String>? onSpareRoom,

  /// Which column the list is ordered by, and which way. See [PartSortKey]:
  /// the default is the grouped order the estimate built.
  PartSortKey sort = PartSortKey.natural,
  bool sortAscending = true,
  ValueChanged<PartSortKey>? onSort,

  /// The Sort by menu's pick: a key and a direction, set outright.
  void Function(PartSortKey key, bool ascending)? onSortExact,

  /// The parts ticked for a bulk edit, by [MasterPartLine.key], and the three
  /// ways that set changes. Null callbacks turn the tick boxes off entirely,
  /// which is what a caller that has nowhere to keep a selection wants.
  Set<String> selected = const {},
  ValueChanged<String>? onToggleSelected,
  ValueChanged<List<String>>? onSelectShown,
  VoidCallback? onClearSelected,
}) {
  final theme = Theme.of(context);
  final needle = search.trim().toLowerCase();
  // Only ever a narrowing of the spares list — see [_ProjectViewState].
  final sparesOnly = vendorFilter == kSparedFilter;
  // WHICH ROOMS, while the list is the undriven one. The rows name a part and
  // the rooms that have it; the question somebody actually has next is the
  // other way round - which rooms do I have to go and fix - and answering it
  // off a filtered parts list means reading nine rows and keeping a tally.
  final undrivenOnly = vendorFilter == undrivenFilter;
  final room = sparesOnly ? spareRoom : '';

  // WHAT EACH UNSPARED PART COVERS, built once for the whole list rather than
  // per row: every row asks, and working it out on the row would walk the
  // master list once per row while somebody drags the scrollbar.
  final unspared = {
    for (final c in estimate.unsparedParts) c.line.key: c.installed,
  };

  // WHO BUYS EACH PART - OFCI, CFCI, CTS - off the procurement log, so the
  // tag set there shows here and the one set here goes there.
  final orderedCount = estimate.master
      .where((l) => partOrdered(estimate.project, l))
      .length;
  final deliveredCount = estimate.master
      .where((l) => partDelivered(estimate.project, l))
      .length;
  final installedCount = estimate.master
      .where((l) => partInstalled(estimate.project, l))
      .length;
  final noQuoteCount = estimate.master
      .where((l) => partOrderedWithoutQuote(estimate.project, l))
      .length;

  final companies = <String, Set<String>>{};
  for (final e in liveProcurement(
    context.read<AppStateProvider>().project,
    estimate,
  )) {
    final c = e.company.trim();
    if (e.partKey.isEmpty) continue;
    final set = companies.putIfAbsent(e.partKey, () => <String>{});
    if (c.isNotEmpty) set.add(c);
  }

  bool matchesVendor(MasterPartLine line) {
    if (vendorFilter.isEmpty) return true;
    if (vendorFilter == untaggedFilter) return line.rfq == null;
    // Not a vendor at all — the other question this list gets asked. It shares
    // the one filter because only one of these is usefully on at a time, and
    // two rows of chips would be two rows to read.
    if (vendorFilter == undrivenFilter) return line.hasControlGap;
    if (vendorFilter == unpricedFilter) return line.unpriced;
    final job = estimate.project;
    if (vendorFilter == kOrderedFilter) return partOrdered(job, line);
    if (vendorFilter == kNotOrderedFilter) return !partOrdered(job, line);
    if (vendorFilter == kDeliveredFilter) return partDelivered(job, line);
    if (vendorFilter == kNotDeliveredFilter) return !partDelivered(job, line);
    if (vendorFilter == kInstalledFilter) return partInstalled(job, line);
    if (vendorFilter == kNotInstalledFilter) return !partInstalled(job, line);
    if (vendorFilter == kNoQuoteOrderFilter) {
      return partOrderedWithoutQuote(job, line);
    }
    if (vendorFilter == kSparedFilter) {
      return room.isEmpty
          ? line.hasSpares
          : (line.spareByRoom[room] ?? 0) > 0;
    }
    // Equipment only, for the same reason the report's list is: nobody wants
    // to be asked about a spare blanking plate.
    if (vendorFilter == kNoSpareFilter) {
      return line.kind == MasterPartKind.equipment && !line.hasSpares;
    }
    return line.rfq?.id == vendorFilter;
  }

  bool matchesSearch(MasterPartLine line) {
    if (needle.isEmpty) return true;
    return '${line.description} ${line.model} ${line.partNumber} '
            '${line.manufacturer} ${line.category}'
        .toLowerCase()
        .contains(needle);
  }

  // The chip that is on, kept for the folded panel's one line.
  Widget? activeChip;

  Widget filterChip(
    String label,
    String value, {
    bool warn = false,

    /// The vendor this chip narrows to, so the chip carries the same color
    /// its rows are marked in. Null on the chips that are not about a vendor.
    Color? tint,
  }) {
    final selected = vendorFilter == value;
    final chip = FilterChip(
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      showCheckmark: false,
      avatar: tint == null ? null : NameTintDot(color: tint, size: 12),
      label: Text(
        label,
        // ONLY WHILE IT IS UNSELECTED does this chip paint a fill of its own.
        // Pressed, it drops the error fill and takes the theme's - so a label
        // colored for the error fill would be carried onto one it was never
        // measured against (3.7:1 on a light Classic blue). The selected
        // colors are the theme's own, and legible_theme.dart is what makes
        // that a promise rather than a hope.
        style: warn && !selected
            ? TextStyle(
                color: foregroundOn(
                  theme.colorScheme,
                  theme.colorScheme.errorContainer,
                ),
              )
            : null,
      ),
      selected: selected,
      onSelected: (_) => onVendorFilter(value),
      backgroundColor: warn ? theme.colorScheme.errorContainer : null,
    );
    if (selected) activeChip = chip;
    return chip;
  }

  final lines = [
    for (final l in estimate.master)
      if (matchesVendor(l) && matchesSearch(l)) l,
  ];

  // ISOLATED SPARES ARE ORDERED BY SPARE, not by the master list's own order.
  // The master list is grouped so a vendor can read it; a spares list is read
  // to find the big asks, and a part with six spares on it has no business
  // sitting below one with a single spare because of what category it is in.
  if (sparesOnly && sort == PartSortKey.natural) {
    double spareOf(MasterPartLine l) =>
        room.isEmpty ? l.spareQty : (l.spareByRoom[room] ?? 0);
    lines.sort((a, b) {
      final byQty = spareOf(b).compareTo(spareOf(a));
      return byQty != 0
          ? byQty
          : a.description.toLowerCase().compareTo(b.description.toLowerCase());
    });
  }

  // AND THEN WHATEVER COLUMN SOMEBODY PRESSED. Applied last so an explicit
  // sort wins over both the grouped order and the spares list's own - a
  // heading that did nothing on one filter would be a control that works
  // sometimes, which is worse than one that is not there.
  final shown = sortMasterParts(
    lines,
    key: sort,
    ascending: sortAscending,
    project: estimate.project,
    companies: {
      for (final e in companies.entries)
        if (e.value.isNotEmpty) e.key: (e.value.toList()..sort()).join(' / '),
    },
  );
  final shownKeys = [for (final l in shown) l.key];
  final selectedLines = [
    for (final l in estimate.master)
      if (selected.contains(l.key)) l,
  ];

  // Built once for the whole list rather than per row — see [_PartRow].
  final roomNames = {for (final r in estimate.rooms) r.ref.id: r.name};

  // WHERE THE KIT ACTUALLY IS, off the delivery log, for the same reason and
  // in the same way: one pass over the log for the whole list rather than one
  // per row. Empty on a job that logs no deliveries, and the rows say nothing
  // then — see [_PartRow.locations].
  final locations = estimate.project.partLocationsByKey();

  // How many parts nothing on the job can drive. One pass, for the chip.
  var controlGapParts = 0;
  for (final l in estimate.master) {
    if (l.hasControlGap) controlGapParts++;
  }
  final byRoom = context.watch<AppStateProvider>().projectPartsByRoom;

  final phone = isPhone(context);
  final searchField = LiveTextField(
    fieldId: 'project_part_search',
    initial: search,
    label: 'Search parts',
    hint: 'model, part number, maker',
    onChanged: onSearch,
  );
  void setByRoom(bool v) =>
      context.read<AppStateProvider>().setProjectPartsByRoom(v);

  return [
    // iPhone: the search across the width, and under it All parts / By room
    // as chips and the sort, each whole and readable - beside the search
    // they were squeezed until "All parts" broke in two.
    if (phone)
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              searchField,
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceChipsRow<bool>(
                    key: const ValueKey('project_parts_by_room'),
                    keyPrefix: 'project_parts_by_room',
                    choices: const {false: 'All parts', true: 'By room'},
                    selected: byRoom,
                    onChanged: setByRoom,
                  ),
                  if (onSortExact != null)
                    _PartSortMenu(
                      sort: sort,
                      ascending: sortAscending,
                      onChanged: onSortExact,
                    ),
                ],
              ),
            ],
          ),
        ),
      )
    else
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
        child: Row(
          children: [
            SizedBox(
              width: 260,
              child: LiveTextField(
                fieldId: 'project_part_search',
                initial: search,
                label: 'Search parts',
                hint: 'model, part number, maker',
                onChanged: onSearch,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  // The whole job's list, or the same parts room by room. In
                  // the wrapping row, so it drops a line on a narrow window.
                  SegmentedButton<bool>(
                    key: const ValueKey('project_parts_by_room'),
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: false, label: Text('All parts')),
                      ButtonSegment(value: true, label: Text('By room')),
                    ],
                    selected: {byRoom},
                    onSelectionChanged: (v) => context
                        .read<AppStateProvider>()
                        .setProjectPartsByRoom(v.first),
                  ),
                  // THE SORT, SAID OUT LOUD. The column headings sort when
                  // pressed, which nobody finds; this is the same sort with
                  // its name on it.
                  if (onSortExact != null)
                    _PartSortMenu(
                      sort: sort,
                      ascending: sortAscending,
                      onChanged: onSortExact,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
    // THE FILTERS, on their own panel under the search, one labeled row per
    // kind of question.
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: _PartFilterPanel(
          open: context.watch<AppStateProvider>().projectPartFiltersOpen,
          onToggle: (v) =>
              context.read<AppStateProvider>().setProjectPartFiltersOpen(v),
          active: () => activeChip,
          rows: [
            ('Show', [filterChip('All (${estimate.master.length})', '')]),
            (
              'Quotes',
              [
                for (final p in estimate.packages)
                  if (!p.isUntagged)
                    filterChip(
                      '${p.name} (${p.lines.length})',
                      p.rfq!.id,
                      tint: projectRfqColor(p.rfq),
                    ),
                if (estimate.untaggedParts > 0)
                  filterChip(
                    'Untagged (${estimate.untaggedParts})',
                    untaggedFilter,
                    warn: true,
                  ),
                // Counted ONCE: one walk of the list for the count.
                if (controlGapParts > 0)
                  filterChip(
                    'No control module ($controlGapParts)',
                    undrivenFilter,
                    warn: true,
                  ),
                if (estimate.unpricedParts > 0)
                  filterChip(
                    'No price (${estimate.unpricedParts})',
                    unpricedFilter,
                    warn: true,
                  ),
              ],
            ),
            (
              'Progress',
              [
                filterChip('Ordered ($orderedCount)', kOrderedFilter),
                filterChip(
                  'Not ordered (${estimate.master.length - orderedCount})',
                  kNotOrderedFilter,
                ),
                filterChip('Delivered ($deliveredCount)', kDeliveredFilter),
                filterChip(
                  'Not delivered '
                  '(${estimate.master.length - deliveredCount})',
                  kNotDeliveredFilter,
                ),
                filterChip('Installed ($installedCount)', kInstalledFilter),
                filterChip(
                  'Not installed '
                  '(${estimate.master.length - installedCount})',
                  kNotInstalledFilter,
                ),
                if (noQuoteCount > 0)
                  filterChip(
                    'Ordered without a quote ($noQuoteCount)',
                    kNoQuoteOrderFilter,
                  ),
              ],
            ),
            (
              'Spare parts',
              [
                // ALWAYS OFFERED, even with no spares: it is the way in to
                // the section where a spare is added.
                filterChip(
                  estimate.sparedParts.isEmpty
                      ? 'Spares'
                      : 'Spares (${estimate.sparedParts.length})',
                  kSparedFilter,
                ),
                // The only spares chip that is a fault: the job's rule is one
                // spare of everything it installs.
                if (estimate.partsWithoutSpares.isNotEmpty)
                  filterChip(
                    'No spare (${estimate.partsWithoutSpares.length})',
                    kNoSpareFilter,
                    warn: true,
                  ),
                // The job's own switch, here where the red chip is: on, the
                // No spare warnings go away.
                FilterChip(
                  key: const ValueKey('project_no_spares_chip'),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  avatar: Icon(
                    estimate.project.noSpares
                        ? Icons.check_box
                        : Icons.check_box_outline_blank,
                    size: 16,
                  ),
                  showCheckmark: false,
                  label: const Text('No spares on this job'),
                  tooltip: estimate.project.noSpares
                      ? 'This job buys no spares. Press to ask for them again.'
                      : 'This job buys no spares: stop flagging parts with none.',
                  selected: estimate.project.noSpares,
                  onSelected: (v) => context
                      .read<AppStateProvider>()
                      .setProjectNoSpares(v),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
    // THE SPARES SECTION, only while the spares are what is on screen. It is
    // where a spare is added, scoped to a room or to the building, and moved
    // between the two — see project_spares_view.dart.
    if (sparesOnly) ...spareSectionSlivers(context, estimate),
    if (undrivenOnly) ...[
      SliverToBoxAdapter(child: _DriverGapRooms(estimate: estimate)),
      // What has already been decided, under what has not. Both belong to the
      // same question - which devices need a driver - and the settled half is
      // the half nothing else in the app will ever show again.
      SliverToBoxAdapter(child: _SettledProducts(estimate: estimate)),
    ],
    // And the room filter under it, for reading the parts list itself as one
    // room's shelf list.
    if (sparesOnly)
      SliverToBoxAdapter(
        child: _SparesPanel(
          estimate: estimate,
          selectedRoom: room,
          onRoom: onSpareRoom ?? (_) {},
        ),
      ),
    if (estimate.master.isEmpty)
      const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Nothing to order yet.\n\n'
              'The master list is built from the rooms on this project - '
              'add rooms that have equipment on them.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      )
    else if (byRoom)
      ..._partsByRoomSlivers(context, estimate, shown)
    else ...[
      // WHAT IS TICKED, AND WHAT CAN BE DONE TO IT. Above the headings rather
      // than floating over the list: it appears and disappears as rows are
      // ticked, and a bar that pushed the list up and down under the pointer
      // while somebody was ticking would make the next tick land on the wrong
      // row.
      if (onToggleSelected != null && selectedLines.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: _PartSelectionBar(
              selected: selectedLines,
              scopeLabel: _selectionScope(selectedLines),
              onClear: onClearSelected ?? () {},
            ),
          ),
        ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _PartsHeaderRow(
            theme: theme,
            sort: sort,
            ascending: sortAscending,
            onSort: onSort,
            selectable: onToggleSelected != null,
            // Three states, and the box says which: none of the shown rows are
            // ticked, all of them are, or some are.
            allShownSelected:
                shownKeys.isNotEmpty && shownKeys.every(selected.contains),
            someShownSelected: shownKeys.any(selected.contains),
            onSelectShown: onSelectShown == null
                ? null
                : () => onSelectShown(shownKeys),
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        sliver: SliverList.builder(
          itemCount: shown.length,
          itemBuilder: (context, index) => _PartRow(
            line: shown[index],
            estimate: estimate,
            roomNames: roomNames,
            locations: locations[shown[index].key] ?? const [],
            companies: companies[shown[index].key]?.toList() ?? const [],
            onProcurementLog: companies.containsKey(shown[index].key),
            spareRoom: room,
            sparesOnly: sparesOnly,
            installedUnspared: estimate.project.noSpares
                ? 0
                : unspared[shown[index].key] ?? 0,
            askingAboutSpares: vendorFilter == kNoSpareFilter,
            selected: selected.contains(shown[index].key),
            onSelect: onToggleSelected == null
                ? null
                : () => onToggleSelected(shown[index].key),
          ),
        ),
      ),
    ],
  ];
}

/// What the ticked rows ARE, in words, for the bar and the bulk dialog.
///
/// DERIVED FROM THE SELECTION, not from the filter that produced it. The usual
/// way to select a vendor's parts is to press that vendor's chip and tick them
/// all - but the selection outlives the chip, and a label that went on saying
/// 'Extron' after somebody switched to Shure would be describing a scope that
/// is no longer what is about to be edited.
String _selectionScope(List<MasterPartLine> selected) {
  final vendors = <String>{};
  var untagged = 0;
  for (final line in selected) {
    final name = line.vendor?.name.trim() ?? '';
    if (name.isEmpty) {
      untagged++;
    } else {
      vendors.add(name);
    }
  }
  if (vendors.length == 1 && untagged == 0) return vendors.single;
  if (vendors.isEmpty && untagged > 0) return 'Not tagged to a vendor';
  final bits = [
    '${vendors.length} vendor${vendors.length == 1 ? '' : 's'}',
    if (untagged > 0) '$untagged untagged',
  ];
  return bits.join('  ·  ');
}

/// The bar that appears once anything is ticked: what is selected, and the one
/// thing worth doing to a handful of parts at once.
///
/// ONE ACTION, NOT A MENU OF THEM. Bulk-editing a master list is a loaded gun,
/// and the lead time is the field that genuinely arrives in batches - a vendor
/// quotes "six to eight weeks on anything of ours" for nineteen lines at once.
/// Everything else on a part is a per-part decision and stays one.
class _PartSelectionBar extends StatelessWidget {
  final List<MasterPartLine> selected;
  final String scopeLabel;
  final VoidCallback onClear;

  const _PartSelectionBar({
    required this.selected,
    required this.scopeLabel,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.read<AppStateProvider>();
    final count = selected.length;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(
            Icons.check_box_outlined,
            size: 18,
            color: foregroundOn(
              theme.colorScheme,
              theme.colorScheme.secondaryContainer,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$count part${count == 1 ? '' : 's'} selected'
              '${scopeLabel.isEmpty ? '' : '  ·  $scopeLabel'}',
              key: const ValueKey('parts_selected_count'),
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: foregroundOn(
                  theme.colorScheme,
                  theme.colorScheme.secondaryContainer,
                ),
              ),
            ),
          ),
          TextButton(
            key: const ValueKey('parts_selection_clear'),
            onPressed: onClear,
            child: const Text('Clear'),
          ),
          const SizedBox(width: 4),
          FilledButton.icon(
            key: const ValueKey('parts_selection_lead'),
            icon: const Icon(Icons.schedule, size: 18),
            label: const Text('Set lead time…'),
            onPressed: () async {
              await showBulkPartScheduleDialog(
                context,
                provider,
                selected,
                scopeLabel: scopeLabel,
              );
              // The selection survives the dialog on purpose: the usual next
              // move after "six weeks on all of these" is "and they are all
              // wanted for the second phase", and having to tick nineteen
              // rows again is how the second edit does not get made.
            },
          ),
        ],
      ),
    );
  }
}

/// The spares, isolated: what the job is buying for the shelf, what it costs,
/// and which room asked for each of it.
///
/// ONLY ON SCREEN WHILE THE SPARED FILTER IS ON. It is a summary of a subset,
/// and a summary of a subset shown above the whole list is a summary that gets
/// read as the job's own figures.
///
/// The room chips are the point of the panel rather than decoration on it. A
/// master list merges rooms together on purpose — that is the entire reason it
/// exists — and the merge is what makes a spare impossible to account for
/// afterwards: "eleven, four of them spare" can be neither approved nor
/// trimmed until somebody knows whose four they are. Pressing a room narrows
/// the list under the panel to that room's spares, and every row then counts
/// and prices that room's share rather than the job's.
class _SparesPanel extends StatelessWidget {
  final ProjectEstimate estimate;

  /// The room the list is narrowed to, '' for every room's spares.
  final String selectedRoom;
  final ValueChanged<String> onRoom;

  const _SparesPanel({
    required this.estimate,
    required this.selectedRoom,
    required this.onRoom,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currency = estimate.currency;
    final byRoom = estimate.sparesByRoom;
    final muted = theme.colorScheme.onSurfaceVariant;

    // What is on screen right now, which is not always the job's own figure:
    // with a room selected these are that room's spares, and a panel that went
    // on showing the job total beside a filtered list would be inviting
    // somebody to read the wrong number off it.
    final shown = selectedRoom.isEmpty
        ? null
        : byRoom.where((r) => r.roomId == selectedRoom).firstOrNull;
    final units = shown?.units ?? estimate.spareUnits;
    final cash = shown?.cost ?? estimate.sparesTotal;
    final parts = shown?.parts ?? estimate.sparedParts.length;

    Widget roomChip(String label, String value, {String? tooltip}) {
      final picked = selectedRoom == value;
      final chip = FilterChip(
        key: ValueKey('spare_room_$value'),
        label: Text(label),
        selected: picked,
        onSelected: (_) => onRoom(picked ? '' : value),
      );
      return tooltip == null ? chip : Tooltip(message: tooltip, child: chip);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Card(
        key: const ValueKey('project_spares_panel'),
        margin: EdgeInsets.zero,
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.5,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.inventory_outlined,
                    size: 16,
                    // The accent, measured against what this panel actually
                    // paints — see [spareSectionFill]. Plain tertiary is
                    // 2.2:1 here on a light Classic theme with the blue
                    // accent, and 1.3:1 with cyan.
                    color: accentTextOn(
                      theme.colorScheme,
                      spareSectionFill(theme),
                      minRatio: kContrastLarge,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      shown == null
                          ? 'Spares on this job'
                          : 'Spares for ${shown.name}',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  Text(
                    '${trimNumber(units)} '
                    '${units == 1 ? 'unit' : 'units'} across '
                    '$parts ${parts == 1 ? 'part' : 'parts'}  ·  '
                    '${formatMoney(cash, currency)}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: accentTextOn(
                        theme.colorScheme,
                        spareSectionFill(theme),
                      ),
                    ),
                  ),
                ],
              ),
              if (byRoom.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Nothing on this job has a spare. Spares are asked for on '
                    'a room’s Cost page, and every one of them shows '
                    'up here.',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 4),
                  child: Text(
                    'ASKED FOR BY',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: muted,
                    ),
                  ),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    roomChip(
                      'Every room (${trimNumber(estimate.spareUnits)})',
                      '',
                      tooltip: 'Every spare on the job, whoever asked for it',
                    ),
                    for (final r in byRoom)
                      roomChip(
                        '${r.name} (${trimNumber(r.units)})',
                        r.roomId,
                        tooltip:
                            '${trimNumber(r.units)} spare '
                            '${r.units == 1 ? 'unit' : 'units'} across '
                            '${r.parts} ${r.parts == 1 ? 'part' : 'parts'}'
                            '  ·  ${formatMoney(r.cost, currency)}',
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The column headings, which are also how the list is sorted.
///
/// EVERY HEADING IS A BUTTON, including the ones that look like labels. A list
/// where three of the seven columns sort is a list where somebody presses the
/// other four and concludes that none of them do - see part_sort.dart for what
/// a press cycles through.
class _PartsHeaderRow extends StatelessWidget {
  final ThemeData theme;
  final PartSortKey sort;
  final bool ascending;
  final ValueChanged<PartSortKey>? onSort;

  /// Whether the tick column is there at all.
  final bool selectable;
  final bool allShownSelected;
  final bool someShownSelected;

  /// Ticks every row currently on screen, or clears them.
  final VoidCallback? onSelectShown;

  const _PartsHeaderRow({
    required this.theme,
    this.sort = PartSortKey.natural,
    this.ascending = true,
    this.onSort,
    this.selectable = false,
    this.allShownSelected = false,
    this.someShownSelected = false,
    this.onSelectShown,
  });

  @override
  Widget build(BuildContext context) {
    final stacked = _partsStacked(context);

    /// One heading, carrying the arrow when the list is ordered by it.
    Widget label(String text, TextAlign align, PartSortKey key) {
      final active = sort == key;
      final style = theme.textTheme.labelSmall?.copyWith(
        fontWeight: FontWeight.bold,
        color: active ? theme.colorScheme.primary : null,
      );
      final arrow = Icon(
        ascending ? Icons.arrow_upward : Icons.arrow_downward,
        size: 12,
        color: theme.colorScheme.primary,
      );
      // The arrow goes on the OUTSIDE of the column: left of a right-aligned
      // heading, right of a left-aligned one, so it never sits between the
      // heading and the figures it is about.
      final content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (active && align == TextAlign.right) ...[
            arrow,
            const SizedBox(width: 2),
          ],
          Flexible(
            child: Text(
              text,
              textAlign: align,
              style: style,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (active && align != TextAlign.right) ...[
            const SizedBox(width: 2),
            arrow,
          ],
        ],
      );
      final aligned = Align(
        alignment:
            align == TextAlign.right ? Alignment.centerRight : Alignment.centerLeft,
        child: content,
      );
      if (onSort == null) return aligned;
      return InkWell(
        key: ValueKey('parts_sort_${key.name}'),
        borderRadius: BorderRadius.circular(4),
        onTap: () => onSort!(key),
        child: Tooltip(
          message: !active
              ? 'Sort by ${kPartSortLabels[key]}'
              : ascending
              ? 'Sorted by ${kPartSortLabels[key]}. Press again to reverse it.'
              : 'Sorted by ${kPartSortLabels[key]}, largest first. Press again '
                    'for the grouped order back.',
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: aligned,
          ),
        ),
      );
    }

    Widget h(
      String text,
      int flex,
      PartSortKey key, {
      TextAlign align = TextAlign.left,
    }) => Expanded(flex: flex, child: label(text, align, key));

    Widget fixed(String text, double width, PartSortKey key) =>
        SizedBox(width: width, child: label(text, TextAlign.right, key));

    final tick = selectable
        ? SizedBox(
            width: kPartTickWidth,
            child: Tooltip(
              message: allShownSelected
                  ? 'Clear the selection'
                  : 'Select every part on this list - whatever the filters '
                        'above have narrowed it to',
              child: Checkbox(
                key: const ValueKey('parts_select_shown'),
                // Three states: none of the shown rows ticked, all, or some.
                value: allShownSelected
                    ? true
                    : someShownSelected
                    ? null
                    : false,
                tristate: true,
                visualDensity: VisualDensity.compact,
                onChanged:
                    onSelectShown == null ? null : (_) => onSelectShown!(),
              ),
            ),
          )
        : null;

    // An iPad: the rows are two lines, so the headings are too - the part on
    // the first, and the figures' columns on the second at the widths the
    // rows give them.
    if (_partsTwoLine(context)) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [?tick, h('Part', 1, PartSortKey.part)]),
            const SizedBox(height: 4),
            Row(
              children: [
                if (selectable) const SizedBox(width: kPartTickWidth),
                ..._figureHeadings(context, h, fixed, label),
              ],
            ),
          ],
        ),
      );
    }

    // A phone: three lines, as the rows are.
    if (stacked) {
      final figures = _figureHeadings(context, h, fixed, label);
      const indent = SizedBox(width: kPartTickWidth);
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [?tick, h('Part', 1, PartSortKey.part)]),
            const SizedBox(height: 4),
            // The row's three buttons end this line. Qty is a fixed width
            // here, as the row's is.
            Row(
              children: [
                if (selectable) indent,
                SizedBox(
                  width: partPhoneQtyWidth(context),
                  child: label('Qty', TextAlign.right, PartSortKey.qty),
                ),
                figures[1],
                const SizedBox(width: kPartPhoneFigureGap),
                figures[2],
                const SizedBox(width: 40),
              ],
            ),
            const SizedBox(height: 4),
            // Past the gap in front of the vendor.
            Row(children: [if (selectable) indent, ...figures.skip(4)]),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Row(
        children: [
          ?tick,
          h('Part', 5, PartSortKey.part),
          ..._figureHeadings(context, h, fixed, label),
          const SizedBox(width: 40),
          const SizedBox(width: 40),
          const SizedBox(width: 40),
        ],
      ),
    );
  }

  /// Qty through Order by - the figures' headings, the same on the one-line
  /// table and on the second line of the two-line one, because the row's
  /// cells are the same in both.
  List<Widget> _figureHeadings(
    BuildContext context,
    Widget Function(String, int, PartSortKey, {TextAlign align}) h,
    Widget Function(String, double, PartSortKey) fixed,
    Widget Function(String, TextAlign, PartSortKey) label,
  ) => [
    h('Qty', 1, PartSortKey.qty, align: TextAlign.right),
    h('Unit', 2, PartSortKey.unit, align: TextAlign.right),
    h('Extended', 2, PartSortKey.extended, align: TextAlign.right),
    // The gap the row has in front of its vendor cell. Without it every
    // heading from here rightwards sat eight pixels left of the column it
    // names.
    const SizedBox(width: 8),
    h('Vendor', 3, PartSortKey.vendor),
    // Who buys it - OFCI, CFCI, CTS - the procurement log's Company.
    if (_companyColumn(context)) const SizedBox(width: 8),
    if (_companyColumn(context))
      SizedBox(
        width: kPartCompanyWidth,
        child: label('Who buys', TextAlign.left, PartSortKey.company),
      ),
    // When it has to be bought, beside who buys it — the two halves of
    // placing one order, and the reason the lead time lives on this list
    // rather than on a screen of its own. Fixed widths rather than flex, to
    // line up with [_ScheduleCells], which cannot flex: a date is a fixed
    // amount of text and a column that shrinks below it would ellipsize the
    // one thing the column is for.
    fixed('Lead time', 84, PartSortKey.leadTime),
    const SizedBox(width: 8),
    fixed('Order by', 132, PartSortKey.orderBy),
  ];
}

/// The tick column's width, shared by the heading and every row so the two
/// line up. A row whose first column is two pixels off the heading's is a
/// table that reads as broken however right the figures on it are.
const double kPartTickWidth = 34;

/// The Qty column's width on a phone, shared by the heading and every row:
/// wide enough for "1 spare" under the count, AT THE READER'S TEXT SIZE. A
/// fixed number of pixels wrapped it onto two lines as soon as the text was
/// made larger.
double partPhoneQtyWidth(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(56);

/// The gap between Unit and Extended on a phone, where both are right-aligned
/// and would otherwise read as one figure.
const double kPartPhoneFigureGap = 10;

/// The Who buys column's width, shared by the heading and every row.
const double kPartCompanyWidth = 90;

/// Below this window width the Who buys tag sits beside the part's name
/// instead of in a column of its own, which the row has no room for.
const double kPartCompanyColumnMinWidth = 1000;

bool _companyColumn(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= kPartCompanyColumnMinWidth;

/// Below this window width (an iPhone) a part row is THREE LINES OF ONE TABLE:
/// the name, then Qty / Unit / Extended, then Vendor / Lead time / Order by,
/// each in columns that line up with the heading's matching line. The figures
/// used to wrap freely under the name, which fitted them and lined up with
/// nothing.
const double kPartStackWidth = 700;

/// Below this window width, and above [kPartStackWidth], a part row is TWO
/// LINES OF ONE TABLE: the name and its buttons on the first, the figures on
/// the second in columns that line up with a second line of headings.
///
/// The one-line table's fixed columns (tick, lead time, order by, three
/// buttons) take about four hundred pixels before anything flexes, so an iPad
/// in portrait - 820 to 1030 wide, less the tab rail - left the Unit and
/// Extended columns about sixty pixels each: "$14,721.49" broke across two
/// lines and the vendor read "Roo...". Giving the figures a line of their own
/// hands them the part name's share of the width as well. A wrap, as on the
/// phone, fitted them but lined up with nothing.
const double kPartTwoLineWidth = 1100;

bool _partsStacked(BuildContext context) =>
    MediaQuery.sizeOf(context).width < kPartStackWidth;

bool _partsTwoLine(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  return w >= kPartStackWidth && w < kPartTwoLineWidth;
}

/// The room a part-level flag is really about: the FIRST of [ids] that is
/// still on the job.
///
/// The callers hand these in worst-first - most installed, most undriven -
/// so the room this picks is the one somebody would have gone to anyway. A
/// part in nine rooms cannot send anybody to nine places at once, and the
/// biggest is the only defensible one of the nine to pick.
///
/// Null when none of them are on the job any more, which is a real case on
/// a rollup built a moment before a room was removed. The flag simply does
/// not offer the jump then, rather than throwing on a double-click.
ProjectRoomCost? _flagRoom(ProjectEstimate estimate, Iterable<String> ids) {
  for (final id in ids) {
    for (final room in estimate.rooms) {
      if (room.ref.id == id) return room;
    }
  }
  return null;
}

/// The [CostLine.key] [line] is carried under in room [roomId], or ''. A part
/// is one line per room in nearly every case; where a room has it on two
/// (a drawn one and a typed spare) the first is as good a place to land as
/// the other, and both are on screen together.
String _costLineIn(MasterPartLine line, String roomId) =>
    (line.lineKeysByRoom[roomId] ?? const <String>{}).firstOrNull ?? '';

/// Opens [room]'s Cost page on [line]'s row, centered and lit up, to price it.
Future<void> _openUnpricedOn(
  BuildContext context,
  ProjectRoomCost room,
  MasterPartLine line,
) =>
    openProjectRoomOn(
      context,
      room.ref,
      AppTab.cost,
      line.unpriced
          ? '${line.description} has no price - it is highlighted here'
          : '${line.description} is highlighted here',
      roomName: room.name,
      costLineKey: _costLineIn(line, room.ref.id),
    );

/// The rooms a part is in, each one a link to that room's Cost page
/// with the part's line centered and lit up - see [_openUnpricedOn].
///
/// A SINGLE CLICK, unlike the double-click jumps elsewhere on this list: the
/// room names had no click of their own to lose, and a link that needs two is
/// a link nobody finds.
class _UnpricedRoomLinks extends StatefulWidget {
  final MasterPartLine line;
  final ProjectEstimate estimate;
  final Map<String, String> roomNames;

  const _UnpricedRoomLinks({
    required this.line,
    required this.estimate,
    required this.roomNames,
  });

  @override
  State<_UnpricedRoomLinks> createState() => _UnpricedRoomLinksState();
}

class _UnpricedRoomLinksState extends State<_UnpricedRoomLinks> {
  // One per linked room, rebuilt with the text and disposed with it.
  final List<TapGestureRecognizer> _taps = [];

  void _clearTaps() {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _clearTaps();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final line = widget.line;
    final plain = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final link = plain?.copyWith(
      color: theme.colorScheme.primary,
      decoration: TextDecoration.underline,
      decorationColor: theme.colorScheme.primary,
    );
    _clearTaps();
    final ids = line.roomIdsByQty();
    // One wrapping text, so a long room list breaks across lines like the
    // plain list did, with each room name a link.
    return Text.rich(
      key: ValueKey('part_rooms_${line.key}'),
      TextSpan(
        style: plain,
        children: [
          for (final (i, id) in ids.indexed) ...() {
            final label = '${widget.roomNames[id] ?? id} '
                '×${trimNumber(line.qtyByRoom[id] ?? 0)}';
            final room = _flagRoom(widget.estimate, [id]);
            final comma = i < ids.length - 1 ? ', ' : '';
            if (room == null) return [TextSpan(text: '$label$comma')];
            final tap = TapGestureRecognizer()
              ..onTap = () => _openUnpricedOn(context, room, line);
            _taps.add(tap);
            return [
              TextSpan(
                text: label,
                style: link,
                recognizer: tap,
                mouseCursor: SystemMouseCursors.click,
              ),
              if (comma.isNotEmpty) TextSpan(text: comma),
            ];
          }(),
        ],
      ),
    );
  }
}

class _PartRow extends StatelessWidget {
  final MasterPartLine line;
  final ProjectEstimate estimate;

  /// Room id -> name, built ONCE for the whole list and handed down.
  ///
  /// This row used to build it itself, which on a job with forty rooms and two
  /// hundred parts meant assembling the same forty-entry map two hundred times
  /// per scroll — per rebuild, in a list whose whole point is that it builds
  /// rows lazily while somebody drags the scrollbar.
  final Map<String, String> roomNames;

  /// Where this part is, off the delivery log: the rooms it went into and
  /// the places the rest of it is sitting. Empty until something is logged
  /// against it, and the row says nothing at all then.
  ///
  /// Built for the whole list at once and handed down, like [roomNames].
  final List<PartLocation> locations;

  /// Who buys this part, off the procurement log - 'OFCI', 'CFCI'. More than
  /// one when rooms differ. Empty when none is set.
  final List<String> companies;

  /// True when the procurement log has lines for this part to tag.
  final bool onProcurementLog;

  /// The room whose spares the list is narrowed to, '' for all of them.
  /// Only ever set while [sparesOnly] is.
  final String spareRoom;

  /// True while the list is isolating spares, which changes what this row is
  /// being read for: not "what is being bought" but "what is going on a shelf,
  /// and for whom".
  final bool sparesOnly;

  /// How many of this part the job installs, on a part with NOTHING spared —
  /// 0 on a part that has a spare, or that no room installs.
  ///
  /// The figure the note is written from: "no spare for 12 installed" is a
  /// decision, and "no spare" on its own is a row somebody has to go and
  /// research before they can weigh it.
  final double installedUnspared;

  /// True while the list is answering a question ABOUT SPARES. What it changes
  /// is that the row offers the fix: this is the list somebody is looking at
  /// when they decide to spare something, and the only reason to open it is to
  /// act on it.
  final bool askingAboutSpares;

  /// True when this row is ticked for a bulk edit.
  final bool selected;

  /// Ticks or unticks it. Null turns the tick column off entirely.
  final VoidCallback? onSelect;

  const _PartRow({
    required this.line,
    required this.estimate,
    required this.roomNames,
    this.locations = const [],
    this.companies = const [],
    this.onProcurementLog = false,
    this.spareRoom = '',
    this.sparesOnly = false,
    this.installedUnspared = 0,
    this.askingAboutSpares = false,
    this.selected = false,
    this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final provider = context.read<AppStateProvider>();
    final theme = Theme.of(context);
    final currency = estimate.currency;

    final subtitle = [
      if (line.manufacturer.isNotEmpty) line.manufacturer,
      if (line.model.isNotEmpty) line.model,
      if (line.partNumber.isNotEmpty) 'PN ${line.partNumber}',
      kMasterPartKindLabels[line.kind]!,
      // Typed on the AV procurement log, on no room: tracked, not quoted.
      if (line.logOnly) 'On the procurement log only - not in the quote',
    ].join('  ·  ');

    // WHERE THE UNITS ARE, once anything has been logged against this part on
    // the Deliveries pane: the rooms they went into, and the places the rest
    // of them are sitting. THE QUESTION THIS LIST GETS ASKED IN JUNE - the
    // master list says what the job buys, and 'has it turned up, and where is
    // it' was an answer you had to go to another pane and filter for.
    //
    // MERGED PER PLACE, NOT PER ARRIVAL. Three pallets that all went to
    // Central Stores are one line here; the log keeps the three rows.
    final where = [
      for (final at in locations)
        '${at.label(roomName: roomNames[at.roomId] ?? '')} '
            '×${trimNumber(at.qty)}',
    ];
    // What is on site against what the job is buying — the check somebody is
    // really making, and too long for the row, so it goes in the tooltip.
    final onHand = locations.fold<double>(0, (sum, at) => sum + at.qty);

    // WHO ASKED FOR THE SPARES. Named rather than totaled, for the same
    // reason the undriven list below is: "4 spare" is a figure to go and
    // investigate, "BSS 103 x3, ENG 210 x1" is an answer. Shown on every
    // spared row rather than only while the list is filtered, because the
    // question follows the spare wherever it is read.
    final sparedBy = [
      for (final id in line.spareRoomIdsByQty())
        '${roomNames[id] ?? id} ×${trimNumber(line.spareByRoom[id] ?? 0)}',
    ].join(', ');

    // With a room selected the row counts and prices THAT room's spares. A row
    // that went on showing the job's eleven under a list titled 'Spares for
    // BSS 103' would be the one number nobody could check.
    final roomSpare = spareRoom.isEmpty
        ? line.spareQty
        : (line.spareByRoom[spareRoom] ?? 0);

    // Which rooms still have no driver for this product. Named rather than
    // counted: "3 undriven" is something to go and investigate, a list of
    // rooms is something to work through.
    final undriven = [
      for (final e in line.undrivenByRoom.entries)
        '${roomNames[e.key] ?? e.key} ×${e.value}',
    ].join(', ');

    // WHERE EACH OF THIS ROW'S FLAGS LEADS. A part is on the master list
    // once and in as many rooms as have it, so a flag on it cannot send
    // anybody to one place without choosing - and the only choice that
    // needs no explaining is the room with the MOST of what the flag is
    // about. Worked out here rather than in the cell so the tooltip and
    // the double-click cannot name two different rooms.
    final priceRoom = _flagRoom(estimate, line.roomIdsByQty());
    final gapRoom = _flagRoom(
      estimate,
      (line.undrivenByRoom.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value)))
          .map((e) => e.key),
    );

    // WHICH ORDER THIS PART IS ON, as a color. The PACKAGE's own — assigned
    // on the Packages pane or derived from its name — washed behind the row
    // and drawn round it, so a master list of two hundred parts can be read as
    // the four orders it actually is. The column on the right names the
    // package, and the vendor once one has won it: the color groups the page,
    // the name says which lot, and the vendor says who is finally supplying it.
    final tint = projectRfqColor(line.rfq);
    final tagged = line.rfq != null;

    // On a phone the name takes the full width and the rest wraps under it.
    final stacked = _partsStacked(context);
    // [phone], when given, is the cell's fixed width on a phone, where a flex
    // share of what the buttons leave would be too thin for it.
    Widget cell(int flex, double width, Widget child, {double? phone}) =>
        stacked && phone != null
        ? SizedBox(width: phone, child: child)
        : Expanded(flex: flex, child: child);
    Widget layout(List<Widget> cells) {
      // An iPad: the tick, the name and the three buttons on the first line;
      // the figures on the second, under the name, in the columns the
      // heading's second line names.
      if (_partsTwoLine(context)) {
        final lead = onSelect != null ? 2 : 1;
        final buttons = cells.length - 3;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...cells.take(lead),
                ...cells.skip(buttons),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (onSelect != null) const SizedBox(width: kPartTickWidth),
                ...cells.sublist(lead, buttons),
              ],
            ),
          ],
        );
      }
      if (!stacked) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: cells,
        );
      }
      // A phone: the tick and the name, alone - a long list of rooms needs
      // every pixel of a phone's width; then Qty, Unit, Extended and the
      // three buttons; then the vendor and the dates - each line in the
      // columns the heading's matching line names.
      final lead = onSelect != null ? 2 : 1;
      // The one menu that stands for the three buttons on a phone.
      final buttons = cells.length - 1;
      final figures = cells.sublist(lead, buttons);
      const indent = SizedBox(width: kPartTickWidth);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: cells.take(lead).toList(),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (onSelect != null) indent,
              figures[0],
              figures[1],
              const SizedBox(width: kPartPhoneFigureGap),
              figures[2],
              ...cells.skip(buttons),
            ],
          ),
          const SizedBox(height: 6),
          // Past the gap in front of the vendor.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [if (onSelect != null) indent, ...figures.skip(4)],
          ),
        ],
      );
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 4),
      // Blended rather than laid over: a Card's fill is what its text was
      // measured against, and a translucent one would put the row's ink on
      // whatever happens to be behind the list.
      // A TICKED ROW IS A DIFFERENT PAPER, not a different edge: the vendor
      // color already owns this row's border, and a selection drawn there
      // would be competing with the thing the border is for.
      //
      // A WASH, at the same weight the vendor tint uses. Every color inside
      // this row is measured against [ThemeData.cardColor] - see the
      // accentTextOn and errorTextOn calls below - and a selection that
      // repainted the card in a container color would carry that ink onto a
      // background it was never checked against. Blended in the same order it
      // is read: paper, then vendor, then selection.
      color: () {
        var paper = theme.cardColor;
        if (tagged) {
          paper = Color.alphaBlend(tintFill(tint, alpha: 0.10), paper);
        }
        if (selected) {
          paper = Color.alphaBlend(
            theme.colorScheme.primary.withValues(alpha: 0.12),
            paper,
          );
        }
        return tagged || selected ? paper : null;
      }(),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: tagged
              ? tint.withValues(alpha: 0.85)
              : theme.dividerColor,
          width: tagged ? 1.4 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: layout(
          [
            // THE TICK, ON EVERY ROW RATHER THAN BEHIND A MODE.
            //
            // A "select" mode that has to be turned on first is a feature
            // nobody finds: the moment somebody wants it is the moment they
            // are already looking at the four rows they want, and being sent
            // to a toolbar to enable ticking loses that. It costs the row
            // thirty-four pixels of a column that was already the widest on
            // the list.
            if (onSelect != null)
              SizedBox(
                width: kPartTickWidth,
                child: Checkbox(
                  key: ValueKey('part_select_${line.key}'),
                  value: selected,
                  visualDensity: VisualDensity.compact,
                  onChanged: (_) => onSelect!(),
                ),
              ),
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(line.description, style: theme.textTheme.bodyMedium),
                      // Ordered (with or without a quote) or installed,
                      // pressed to mark it.
                      _OrderedTag(line: line),
                      // Delivered or not, pressed to log a delivery of it.
                      _DeliveredTag(line: line, estimate: estimate),
                      // Beside the name when the window is too narrow for
                      // its own column.
                      if (onProcurementLog && !_companyColumn(context))
                        _CompanyTag(
                          line: line,
                          estimate: estimate,
                          companies: companies,
                        ),
                    ],
                  ),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  // Every row's rooms are links: each opens that room's Cost
                  // page with this part's line centered and lit up.
                  _UnpricedRoomLinks(
                    line: line,
                    estimate: estimate,
                    roomNames: roomNames,
                  ),
                  // NOTHING AT ALL until something has been logged against
                  // this part. A job that does not track deliveries should not
                  // grow a line on every row of its master list saying so.
                  if (where.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Tooltip(
                        message: [
                          '${trimNumber(onHand)} of ${trimNumber(line.qty)} '
                              'on site',
                          ...where,
                        ].join('\n'),
                        child: Row(
                          children: [
                            Icon(
                              Icons.place_outlined,
                              size: 13,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                where.join('  ·  '),
                                key: ValueKey('part_where_${line.key}'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (line.hasSpares)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        children: [
                          Icon(
                            Icons.inventory_outlined,
                            size: 13,
                            color: accentTextOn(
                              theme.colorScheme,
                              theme.cardColor,
                              minRatio: kContrastLarge,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'Spare for $sparedBy',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: accentTextOn(
                                  theme.colorScheme,
                                  theme.cardColor,
                                ),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          // What the shelf units cost, next to who wanted
                          // them - the two halves of deciding whether a spare
                          // stays on the quote. Only while the spares are what
                          // is being read: on the full master list it is a
                          // third money figure on a row that already has two.
                          if (sparesOnly && !line.unpriced) ...[
                            const SizedBox(width: 6),
                            Text(
                              formatMoney(
                                roomSpare * line.unitPrice,
                                currency,
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: accentTextOn(
                                  theme.colorScheme,
                                  theme.cardColor,
                                ),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  // NOTHING SPARED, AND THE WAY TO FIX IT. One spare of
                  // everything the job installs is the whole rule, so a part
                  // with none is the row worth acting on - and the percentage
                  // table on the spares section says the same thing about the
                  // job as a whole. This says it where the decision to buy one
                  // more actually gets made.
                  //
                  // FLAGGED ONLY WHILE SPARES ARE THE QUESTION. A red note on
                  // every unspared row of a two-hundred-part list is a warning
                  // on none of them.
                  if (askingAboutSpares && installedUnspared > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        children: [
                          Icon(
                            Icons.inventory_outlined,
                            size: 13,
                            color: errorTextOn(
                              theme.colorScheme,
                              theme.cardColor,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'No spare for '
                              '${trimNumber(installedUnspared)} installed',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: errorTextOn(
                                  theme.colorScheme,
                                  theme.cardColor,
                                ),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          _AddSpareButton(
                            estimate: estimate,
                            line: line,
                            qty: 1,
                            label: 'Add a spare',
                          ),
                        ],
                      ),
                    )
                  // The same question about a part no room installs - a quoted
                  // extra, a shelf item. Not a fault: there is nothing to be
                  // a percentage of.
                  else if (askingAboutSpares && !line.hasSpares)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        children: [
                          Icon(
                            Icons.inventory_outlined,
                            size: 13,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'No spare of this one',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          _AddSpareButton(
                            estimate: estimate,
                            line: line,
                            qty: 1,
                            label: 'Add a spare',
                          ),
                        ],
                      ),
                    ),
                  if (line.hasControlGap)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      // THE COMPLAINT ON ONE LINE AND THE FIX UNDER IT, rather
                      // than the two sharing a row.
                      //
                      // They shared one, each with a flex, and on the parts
                      // table the whole block gets about two hundred pixels of
                      // a half-width window - so the note came out as three
                      // words and the button read 'Never nee...' at every size
                      // there is. A CONTROL WHOSE LABEL IS CUT IS A CONTROL
                      // NOBODY PRESSES, and this one is the entire reason the
                      // row can be retired, so it gets the width it needs and
                      // the note keeps the line above to ellipsize in.
                      //
                      // A Wrap rather than a Column: on a wide window there is
                      // room for both on one line and that is where they read
                      // best, side by side.
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          // THE NOTE IS THE WAY IN. A driver is picked on the
                          // room's own Devices page, and until now the only
                          // thing this note did was name the rooms somebody
                          // then had to go and find. It has no single click of
                          // its own to lose, so the jump is the only gesture on
                          // it and the tooltip says what it is.
                          Tooltip(
                            message: gapRoom == null
                                ? 'Nothing on this job drives these.'
                                : 'Nothing on this job drives these.\n'
                                      'Double-click to open ${gapRoom.name} '
                                      'on its Devices page and pick one.',
                            child: InkWell(
                              key: ValueKey('part_gap_${line.key}'),
                              borderRadius: BorderRadius.circular(4),
                              onDoubleTap: gapRoom == null
                                  ? null
                                  : () => openProjectRoomOn(
                                        context,
                                        gapRoom.ref,
                                        AppTab.devices,
                                        'pick the control module for '
                                            '${line.description} here',
                                        roomName: gapRoom.name,
                                      ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.memory,
                                    size: 13,
                                    color: errorTextOn(
                                      theme.colorScheme,
                                      theme.cardColor,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      'No control module - $undriven',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                        color: errorTextOn(
                                          theme.colorScheme,
                                          theme.cardColor,
                                        ),
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // The fix, beside the complaint where there is room
                          // and under it where there is not. Some of these
                          // rows are a driver waiting to be written and some
                          // are a passive splitter that will never have one,
                          // and the second kind is why this list gets scrolled
                          // past - so the way to retire it is on the row that
                          // is wrong, not three tabs away.
                          if (line.model.trim().isNotEmpty)
                            _NeverNeedsModuleButton(model: line.model),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            cell(
              1,
              56,
              phone: partPhoneQtyWidth(context),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    trimNumber(line.qty),
                    textAlign: TextAlign.right,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  // Tagged under the count rather than in a column of its own:
                  // a spare is part of the quantity being bought, and on most
                  // jobs most rows have none — a whole column would be blank
                  // on nine rows in ten and cost every row the width to say
                  // nothing.
                  if (line.hasSpares)
                    Tooltip(
                      message: spareRoom.isEmpty
                          ? '${trimNumber(line.spareQty)} of these are spares '
                              'for the shelf.\n'
                              '${trimNumber(line.drawnQty)} go into rooms.'
                          : '${roomNames[spareRoom] ?? spareRoom} asked for '
                              '${trimNumber(roomSpare)} of these as spares.\n'
                              '${trimNumber(line.spareQty)} spare on the job '
                              'in total, out of ${trimNumber(line.qty)} '
                              'bought.',
                      child: Text(
                        '${trimNumber(roomSpare)} spare',
                        textAlign: TextAlign.right,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: accentTextOn(
                            theme.colorScheme,
                            theme.cardColor,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            cell(
              2,
              110,
              Tooltip(
                message: [
                  if (line.unpriced)
                    'Nothing on this job has a price for this part. Click '
                        'to set one - in the catalog, or on this job only.'
                  else if (line.priceVaries)
                    'Rooms on this job hold different prices for this '
                        'part - one of them has a negotiated override.\n'
                        'Click to set one price for the job.'
                  else
                    'Click to change the price',
                  // WHERE THE PRICE ACTUALLY COMES FROM. A price on the
                  // master list is the merge of every room's, and the room
                  // that has most of this part is where a wrong one is
                  // read in context - beside the labor, the overrides and
                  // the rest of that room's total.
                  if (priceRoom != null)
                    'Double-click to open ${priceRoom.name} on its Cost '
                        'page.',
                ].join('\n\n'),
                child: InkWell(
                  key: ValueKey('part_price_${line.key}'),
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => showPartPriceDialog(
                    context,
                    provider,
                    line,
                    currency,
                  ),
                  onDoubleTap: priceRoom == null
                      ? null
                      : () => openProjectRoomOn(
                            context,
                            priceRoom.ref,
                            AppTab.cost,
                            'the price for ${line.description} is on this '
                                'page',
                            roomName: priceRoom.name,
                            costLineKey:
                                _costLineIn(line, priceRoom.ref.id),
                          ),
                  child: _OneLineFigure(
                  child: Text(
                  line.unpriced
                      ? 'not priced'
                      : line.priceVaries
                      // A range on two lines where the column is narrow,
                      // rather than one line shrunk until it cannot be read.
                      ? '${formatMoney(line.unitPrice, currency)}-'
                            '${stacked || _partsTwoLine(context) ? '\n' : ''}'
                            '${formatMoney(line.maxUnitPrice, currency)}'
                      : formatMoney(line.unitPrice, currency),
                  textAlign: TextAlign.right,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    // "not priced" is small red text on a card, and the
                    // scheme's own error red clears the 4.5:1 minimum by a
                    // whisker on some accents — passing, and still hard to
                    // read. legibleTone keeps the red and lightens it until it
                    // clears the AAA bar instead.
                    color: line.unpriced
                        ? errorTextOn(theme.colorScheme, theme.cardColor)
                        : null,
                    fontWeight: line.unpriced ? FontWeight.w600 : null,
                    fontStyle: line.priceVaries ? FontStyle.italic : null,
                    decoration:
                        line.unpriced ? TextDecoration.underline : null,
                    decorationColor:
                        errorTextOn(theme.colorScheme, theme.cardColor),
                  ),
                  ),
                  ),
                ),
              ),
            ),
            cell(
              2,
              110,
              _OneLineFigure(
                child: Text(
                  formatMoney(line.total, currency),
                  textAlign: TextAlign.right,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ),
            const SizedBox(width: 8),
            cell(
              3,
              180,
              _VendorPicker(line: line, estimate: estimate),
            ),
            if (_companyColumn(context)) const SizedBox(width: 8),
            // WHO BUYS IT, the procurement log's Company column, set here for
            // every room at once.
            if (_companyColumn(context))
            SizedBox(
              width: kPartCompanyWidth,
              child: onProcurementLog
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: _CompanyTag(
                        line: line,
                        estimate: estimate,
                        companies: companies,
                      ),
                    )
                  : const SizedBox(),
            ),
            _ScheduleCells(line: line, provider: provider),
            // ON A PHONE, ONE MENU FOR THE THREE. The buttons took 120
            // pixels of the line the prices are on, and at a large text size
            // that left "\$700.00-\$999.00" and "\$6,599.00" running into one
            // another. The same three actions, one press further away.
            if (stacked)
              SizedBox(
                width: 40,
                child: PopupMenuButton<String>(
                  key: ValueKey('part_actions_${line.key}'),
                  tooltip: 'More for this part',
                  icon: Icon(
                    Icons.more_vert,
                    // Untagged is the one state worth seeing without opening
                    // the menu, as the question mark said it on a wide screen.
                    color: line.tagSource == RfqTagSource.none
                        ? errorTextOn(theme.colorScheme, theme.cardColor)
                        : null,
                  ),
                  onSelected: (v) => switch (v) {
                    'unpin' => provider.pinProjectPart(
                      line.key,
                      '',
                      partName: line.description,
                    ),
                    'swap' => swapPartAcrossProject(context, provider, line),
                    _ => editPartAcrossProject(
                      context,
                      provider,
                      line,
                      estimate,
                      company: companies.length == 1 ? companies.single : '',
                    ),
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      enabled: false,
                      child: Text(kRfqTagSourceLabels[line.tagSource] ?? ''),
                    ),
                    const PopupMenuDivider(),
                    if (line.tagSource == RfqTagSource.pinned)
                      const PopupMenuItem(
                        value: 'unpin',
                        child: ListTile(
                          dense: true,
                          leading: Icon(Icons.push_pin),
                          title: Text('Clear the pin'),
                        ),
                      ),
                    if (line.kind == MasterPartKind.equipment)
                      const PopupMenuItem(
                        value: 'swap',
                        child: ListTile(
                          dense: true,
                          leading: Icon(Icons.find_replace),
                          title: Text('Change out this part'),
                        ),
                      ),
                    const PopupMenuItem(
                      value: 'edit',
                      child: ListTile(
                        dense: true,
                        leading: Icon(Icons.edit_outlined),
                        title: Text('Edit this part'),
                      ),
                    ),
                  ],
                ),
              )
            else ...[
            SizedBox(
              width: 40,
              child: line.tagSource == RfqTagSource.pinned
                  ? IconButton(
                      tooltip:
                          'Clear the pin - let the package rules decide '
                          'again',
                      icon: const Icon(Icons.push_pin, size: 18),
                      onPressed: () => provider.pinProjectPart(
                        line.key,
                        '',
                        partName: line.description,
                      ),
                    )
                  : Tooltip(
                      message: kRfqTagSourceLabels[line.tagSource] ?? '',
                      child: Icon(
                        line.tagSource == RfqTagSource.none
                            ? Icons.help_outline
                            : Icons.rule,
                        size: 18,
                        color: line.tagSource == RfqTagSource.none
                            ? errorTextOn(theme.colorScheme, theme.cardColor)
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
            ),
            SizedBox(
              width: 40,
              // Only equipment can be swapped: a length of cable and a
              // blanking plate are not products with connectors to remap, and
              // the estimate prices them from their own tables anyway.
              child: line.kind == MasterPartKind.equipment
                  ? IconButton(
                      key: ValueKey('project_swap_${line.key}'),
                      tooltip: 'Change out this part in every room that has it',
                      icon: const Icon(Icons.find_replace, size: 18),
                      onPressed: () =>
                          swapPartAcrossProject(context, provider, line),
                    )
                  : const SizedBox(),
            ),
            SizedBox(
              width: 40,
              // EDIT IT ONCE FOR THE WHOLE JOB: its name, maker, part number
              // and who buys it, in every room it is in.
              child: IconButton(
                key: ValueKey('project_edit_${line.key}'),
                tooltip: 'Edit this part in every room that has it',
                icon: const Icon(Icons.edit_outlined, size: 18),
                onPressed: () => editPartAcrossProject(
                  context,
                  provider,
                  line,
                  estimate,
                  company: companies.length == 1 ? companies.single : '',
                ),
              ),
            ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Spares this part from the list that is asking about it.
///
/// Opens the same dialog the spares section does, with the part already picked
/// and the quantity already typed — so a row flagged as two short is fixed
/// with one press and one confirmation, rather than by finding the part again
/// in a list of two hundred.
class _AddSpareButton extends StatelessWidget {
  final ProjectEstimate estimate;
  final MasterPartLine line;
  final double qty;
  final String label;

  const _AddSpareButton({
    required this.estimate,
    required this.line,
    required this.qty,
    required this.label,
  });

  @override
  Widget build(BuildContext context) => TextButton(
    key: ValueKey('part_add_spare_${line.key}'),
    style: TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      minimumSize: const Size(0, 28),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: Theme.of(context).textTheme.bodySmall,
    ),
    onPressed: () => showAddSpareDialog(
      context,
      estimate,
      partKey: line.key,
      qty: qty,
    ),
    child: Text(label),
  );
}

/// The lead time and the order-by date, on the part row.
///
/// Two cells and one target: pressing either opens the same editor, because
/// "six weeks" and "has to be here by the 3rd" are one thing somebody learns in
/// one phone call and would otherwise be two separate clicks to record.
///
/// The order-by cell is DERIVED and never typed — it is the delivery date minus
/// the lead time, worked out on the spot (see project_schedule.dart), so
/// moving the job's deadline moves every one of these without anybody editing
/// a row.
class _ScheduleCells extends StatelessWidget {
  final MasterPartLine line;
  final AppStateProvider provider;

  const _ScheduleCells({required this.line, required this.provider});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final part = schedulePart(line: line, project: provider.project);
    final color = orderStatusColor(context, part.status);
    final orderBy = part.orderBy;

    // What the cell says when there is no date, spelled as the thing that is
    // missing rather than as a dash — a blank tells somebody nothing about
    // which of the two facts to go and find.
    final String orderText;
    // BOUGHT BEATS DUE. Once a part is on order the order-by date is history,
    // and showing it would read as something still to do.
    if (part.status == OrderStatus.received) {
      orderText = 'received';
    } else if (part.isBought) {
      orderText = part.order?.expectedOn == null
          ? 'on order'
          : 'due ${formatScheduleDate(part.order!.expectedOn!)}';
    } else if (orderBy != null) {
      orderText = formatScheduleDate(orderBy);
    } else if (part.status == OrderStatus.noDeadline) {
      orderText = 'no deadline';
    } else {
      orderText = 'set lead time';
    }

    void edit() => showPartScheduleDialog(context, provider, line);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 84,
          child: Tooltip(
            message: part.leadDays == null
                ? 'Nobody has recorded how long this takes to arrive.\n'
                    'Click to set it.'
                : part.leadFromCatalog
                // Worth distinguishing: a date worked back from what the
                // catalog remembers is a different kind of promise from one
                // worked back from what a vendor quoted last week.
                ? 'Takes ${formatLeadTime(part.leadDays)} to arrive, from the '
                      'catalog.\nClick to set a figure for this job.'
                : 'Takes ${formatLeadTime(part.leadDays)} to arrive.\n'
                      'Click to change it.',
            child: InkWell(
              key: ValueKey('part_lead_${line.key}'),
              borderRadius: BorderRadius.circular(4),
              onTap: edit,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  formatLeadTime(part.leadDays),
                  textAlign: TextAlign.right,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: part.leadDays == null
                        ? theme.colorScheme.onSurfaceVariant
                        : null,
                    fontStyle:
                        part.leadDays == null ? FontStyle.italic : null,
                    decoration: part.leadDays == null
                        ? TextDecoration.underline
                        : null,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 132,
          child: Tooltip(
            message: orderBy == null
                ? 'Needs a lead time and a delivery date before this can be '
                    'worked out.'
                : '${kOrderStatusLabels[part.status]}'
                    ' - ${formatDayGap(part.daysUntilOrder ?? 0)}.\n'
                    'On site by ${formatScheduleDate(part.needBy!)}'
                    '${part.needByIsOwn ? ' (ahead of the job)' : ''}.',
            child: InkWell(
              key: ValueKey('part_orderby_${line.key}'),
              borderRadius: BorderRadius.circular(4),
              onTap: edit,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (part.needsAttention) ...[
                          Icon(
                            orderStatusIcon(part.status),
                            size: 13,
                            color: color,
                          ),
                          const SizedBox(width: 3),
                        ],
                        Flexible(
                          child: Text(
                            orderText,
                            textAlign: TextAlign.right,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: orderBy == null
                                  ? theme.colorScheme.onSurfaceVariant
                                  : color,
                              fontWeight: part.needsAttention
                                  ? FontWeight.w600
                                  : null,
                              fontStyle:
                                  orderBy == null ? FontStyle.italic : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (part.isBought)
                      Text(
                        part.status == OrderStatus.received
                            ? 'arrived'
                            : part.order?.poNumber.trim().isNotEmpty == true
                            ? 'PO ${part.order!.poNumber.trim()}'
                            : 'ordered',
                        textAlign: TextAlign.right,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: color,
                        ),
                      )
                    else if (orderBy != null)
                      Text(
                        formatDayGap(part.daysUntilOrder ?? 0),
                        textAlign: TextAlign.right,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: color,
                        ),
                      ),
                    // WHY the date is what it is, under the date itself. Both
                    // of these live here rather than in columns of their own:
                    // each is blank on most rows, and a column that says
                    // nothing on ninety rows in a hundred costs every row the
                    // width anyway.
                    if (part.needByIsOwn && part.needBy != null)
                      Text(
                        'on site ${formatScheduleDate(part.needBy!)}',
                        textAlign: TextAlign.right,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      )
                    // The phase it rides, when the job has split into them —
                    // otherwise two parts with the same lead time and
                    // different order dates look like an error.
                    else if (part.track != null)
                      Text(
                        part.track!.name,
                        textAlign: TextAlign.right,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Swapping one product for another in every room that has it.
///
/// Two dialogs on purpose. The first picks the replacement — a catalog search,
/// the same one the Signal Flow tab uses. The second shows what that would
/// actually DO: how many boxes in how many rooms, how many runs carry across,
/// how many get dropped, and whether the control blocks are about to lose
/// their module.
///
/// Nothing is written between them. A bulk edit across nine files that a
/// person cannot preview is a bulk edit nobody should press, and "how many
/// cables am I about to lose" is not a question the app should make somebody
/// find out by trying it.
Future<void> swapPartAcrossProject(
  BuildContext context,
  AppStateProvider provider,
  MasterPartLine line,
) async {
  if (line.model.trim().isEmpty) {
    showTimedSnackBar(
      ScaffoldMessenger.of(context),
      const SnackBar(
        duration: Duration(seconds: 5),
        content: Text(
          'This line has no model on it, so there is nothing to match in the '
          'other rooms. Set a model on the device first.',
        ),
      ),
    );
    return;
  }

  final template = await pickCatalogModel(
    context,
    provider,
    title: 'Change out ${line.model} across the project',
    actionLabel: 'Continue',
    currentModel: line.model,
    note:
        'Every box on this product, in every room on the project, becomes the '
        'one you pick. You will see exactly what changes before anything is '
        'written.',
  );
  if (template == null || !context.mounted) return;

  if (template.model.trim().toLowerCase() == line.model.trim().toLowerCase()) {
    showTimedSnackBar(
      ScaffoldMessenger.of(context),
      const SnackBar(
        duration: Duration(seconds: 4),
        content: Text('That is the product it already is.'),
      ),
    );
    return;
  }

  final plan = await _withProgress(
    context,
    title: 'Finding ${line.model} in every room',
    verb: 'Reading',
    work: (report) => provider.planProjectModelSwap(
      line.model,
      template,
      onProgress: report,
    ),
  );
  if (plan == null || !context.mounted) return;

  if (plan.isEmpty) {
    showTimedSnackBar(
      ScaffoldMessenger.of(context),
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(
          plan.failedRooms.isEmpty
              ? 'No room on this project has a ${line.model} on its drawing.'
              : 'Nothing to swap - and ${plan.failedRooms.length} room(s) '
                    'could not be read, so they were not checked.',
        ),
      ),
    );
    return;
  }

  // The name every swapped box ends up with; null when it was cancelled.
  final label = await showDialog<String>(
    context: context,
    builder: (ctx) => _SwapPreviewDialog(plan: plan),
  );
  if (label == null || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  final errorFill = snackErrorFill(context);
  final result = await _withProgress(
    context,
    title: 'Swapping ${line.model} for ${template.model}',
    verb: 'Writing',
    work: (report) => provider.applyProjectModelSwap(
      plan,
      label: label,
      onProgress: report,
    ),
  );
  if (result == null) return;

  final rooms = result.disk.rooms + (result.openRoomBoxes > 0 ? 1 : 0);
  final boxes = result.disk.boxes + result.openRoomBoxes;
  final parts = <String>[
    '$boxes box(es) swapped to ${template.model} across $rooms room(s)',
    if (result.disk.dropped > 0) '${result.disk.dropped} run(s) dropped',
    if (result.openRoomDirty)
      'the open room changed in memory - save it to keep the change',
    if (result.disk.failures.isNotEmpty)
      '${result.disk.failures.length} room(s) failed: '
          '${result.disk.failures.first}',
  ];
  showTimedSnackBar(
    messenger,
    SnackBar(
      duration: const Duration(seconds: 8),
      content: Text(parts.join('  ·  ')),
      backgroundColor: result.disk.failures.isEmpty ? null : errorFill,
    ),
  );
}

/// Naming every box on one product the same thing, in every room that has
/// it, without changing the product.
Future<void> renamePartAcrossProject(
  BuildContext context,
  AppStateProvider provider,
  MasterPartLine line,
) async {
  final messenger = ScaffoldMessenger.of(context);
  if (line.model.trim().isEmpty) {
    showTimedSnackBar(
      messenger,
      const SnackBar(
        duration: Duration(seconds: 5),
        content: Text(
          'This line has no model on it, so there is nothing to match in the '
          'other rooms. Set a model on the device first.',
        ),
      ),
    );
    return;
  }

  final rooms = await _withProgress(
    context,
    title: 'Finding ${line.model} in every room',
    verb: 'Reading',
    work: (report) =>
        provider.planProjectRename(line.model, onProgress: report),
  );
  if (rooms == null) return;
  final affected = [for (final r in rooms) if (r.affected) r];
  final failed = [for (final r in rooms) if (!r.ok) r];
  if (affected.isEmpty) {
    showTimedSnackBar(
      messenger,
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(
          failed.isEmpty
              ? 'No room on this project has a ${line.model} on its drawing.'
              : 'Nothing to rename - and ${failed.length} room(s) could not '
                    'be read, so they were not checked.',
        ),
      ),
    );
    return;
  }
  if (!context.mounted) return;

  final label = await showDialog<String>(
    context: context,
    builder: (ctx) => _RenamePreviewDialog(
      model: line.model,
      rooms: affected,
      failed: failed,
    ),
  );
  if (label == null || label.isEmpty || !context.mounted) return;

  final errorFill = snackErrorFill(context);
  final result = await _withProgress(
    context,
    title: 'Renaming ${line.model}',
    verb: 'Writing',
    work: (report) => provider.applyProjectRename(
      rooms,
      line.model,
      label,
      onProgress: report,
    ),
  );
  if (result == null) return;
  final roomCount = result.disk.rooms + (result.openRoomBoxes > 0 ? 1 : 0);
  final boxes = result.disk.boxes + result.openRoomBoxes;
  final parts = <String>[
    '$boxes box(es) renamed "$label" across $roomCount room(s)',
    if (result.openRoomBoxes > 0)
      'the open room changed in memory - save it to keep the change',
    if (result.disk.failures.isNotEmpty)
      '${result.disk.failures.length} room(s) failed: '
          '${result.disk.failures.first}',
  ];
  showTimedSnackBar(
    messenger,
    SnackBar(
      duration: const Duration(seconds: 8),
      content: Text(parts.join('  ·  ')),
      backgroundColor: result.disk.failures.isEmpty ? null : errorFill,
    ),
  );
}

/// Who buys a part - OFCI, CFCI, CTS - as a small tag on its Equipment row.
/// Pressed, it sets that for the part on every room's procurement line.
class _CompanyTag extends StatelessWidget {
  final MasterPartLine line;
  final ProjectEstimate estimate;
  final List<String> companies;

  const _CompanyTag({
    required this.line,
    required this.estimate,
    required this.companies,
  });

  static MaterialColor _base(String company) {
    final c = company.toUpperCase();
    if (c.startsWith('CFCI')) return Colors.green;
    if (c.startsWith('OFCI')) return Colors.amber;
    if (c.contains('OFOI') || c.startsWith('CTS')) return Colors.indigo;
    return Colors.blueGrey;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final label = companies.isEmpty
        ? 'Set'
        : companies.length == 1
        ? companies.single
        : companies.join(' / ');
    final base = companies.length == 1 ? _base(companies.single) : null;
    final fill = base == null
        ? theme.colorScheme.surfaceContainerHighest
        : (dark ? base.shade800 : base.shade100);
    final ink = base == null
        ? theme.colorScheme.onSurfaceVariant
        : (dark ? Colors.white : base.shade900);
    return MenuAnchor(
      menuChildren: [
        for (final c in kProcurementCompanies)
          MenuItemButton(
            key: ValueKey('part_company_${line.key}_$c'),
            trailingIcon: companies.length == 1 && companies.single == c
                ? const Icon(Icons.check, size: 16)
                : null,
            onPressed: () => context
                .read<AppStateProvider>()
                .setProcurementCompanyForPart(estimate, line.key, c),
            child: Text(c),
          ),
        if (companies.isNotEmpty)
          MenuItemButton(
            onPressed: () => context
                .read<AppStateProvider>()
                .setProcurementCompanyForPart(estimate, line.key, ''),
            child: const Text('Clear'),
          ),
      ],
      builder: (context, controller, _) => Tooltip(
        message: 'Who buys this part, on every room\'s procurement line',
        child: InkWell(
          key: ValueKey('part_company_${line.key}'),
          borderRadius: BorderRadius.circular(10),
          onTap: () =>
              controller.isOpen ? controller.close() : controller.open(),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// True when [line] is marked installed.
bool partInstalled(BuildingProject project, MasterPartLine line) =>
    project.orderForPart(line.key)?.isInstalled ?? false;

/// True when [line] is ordered with no quote behind it: marked so, or on no
/// vendor's quote at all.
bool partOrderedWithoutQuote(BuildingProject project, MasterPartLine line) {
  final order = project.orderForPart(line.key);
  if (order == null || !order.isOrdered) return false;
  return order.withoutQuote || line.rfq == null;
}

/// Where a part stands - 'Not ordered', 'Ordered', 'Ordered, no quote' or
/// 'Installed'. Pressed, a menu marks it ordered, ordered without a quote,
/// or installed, in one click.
class _OrderedTag extends StatelessWidget {
  final MasterPartLine line;

  const _OrderedTag({required this.line});

  @override
  Widget build(BuildContext context) {
    final provider = context.read<AppStateProvider>();
    final project = provider.project;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final order = project.orderForPart(line.key);
    final ordered = order?.isOrdered ?? false;
    final installed = order?.isInstalled ?? false;
    final noQuote = partOrderedWithoutQuote(project, line);

    final label = installed
        ? 'Installed'
        : !ordered
        ? 'Not ordered'
        : noQuote
        ? 'Ordered, no quote'
        : 'Ordered';
    final MaterialColor? base = installed
        ? Colors.teal
        : !ordered
        ? null
        : noQuote
        ? Colors.deepOrange
        : Colors.blue;
    final fill = base == null
        ? Colors.transparent
        : (dark ? base.shade800 : base.shade100);
    final ink = base == null
        ? theme.colorScheme.onSurfaceVariant
        : (dark ? Colors.white : base.shade900);
    final when = installed
        ? order!.installedOn
        : ordered
        ? order!.orderedOn
        : null;

    return PopupMenuButton<String>(
      key: ValueKey('part_ordered_${line.key}'),
      tooltip: [
        if (when != null) '$label ${formatScheduleDate(when)}',
        'Press to mark it ordered or installed',
      ].join('\n'),
      onSelected: (v) {
        final name = line.description;
        switch (v) {
          case 'ordered':
            provider.setProjectPartOrdered(
              line.key,
              ordered: true,
              partName: name,
            );
          case 'noquote':
            provider.setProjectPartOrdered(
              line.key,
              ordered: true,
              withoutQuote: true,
              partName: name,
            );
          case 'unordered':
            provider.setProjectPartOrdered(
              line.key,
              ordered: false,
              partName: name,
            );
          case 'installed':
            provider.setProjectPartInstalled(line.key, true, partName: name);
          case 'uninstalled':
            provider.setProjectPartInstalled(line.key, false, partName: name);
        }
      },
      itemBuilder: (_) => [
        CheckedPopupMenuItem(
          value: 'ordered',
          checked: ordered && !(order?.withoutQuote ?? false),
          child: const Text('Ordered'),
        ),
        CheckedPopupMenuItem(
          value: 'noquote',
          checked: ordered && (order?.withoutQuote ?? false),
          child: const Text('Ordered without a quote'),
        ),
        if (ordered)
          const PopupMenuItem(value: 'unordered', child: Text('Not ordered')),
        const PopupMenuDivider(),
        CheckedPopupMenuItem(
          value: installed ? 'uninstalled' : 'installed',
          checked: installed,
          child: const Text('Installed, ready to go'),
        ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(10),
          border: base == null
              ? Border.all(color: theme.colorScheme.outlineVariant)
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              installed
                  ? Icons.construction
                  : !ordered
                  ? Icons.shopping_cart_outlined
                  : noQuote
                  ? Icons.request_quote_outlined
                  : Icons.shopping_cart,
              size: 12,
              color: ink,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whether a part has arrived - 'Not delivered', '6 of 18 delivered',
/// 'Delivered' - off the delivery log. Pressed, it opens the delivery form
/// with this part already picked, to log what came.
class _DeliveredTag extends StatelessWidget {
  final MasterPartLine line;
  final ProjectEstimate estimate;

  const _DeliveredTag({required this.line, required this.estimate});

  @override
  Widget build(BuildContext context) {
    final provider = context.read<AppStateProvider>();
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final got = provider.project.deliveredOf(line.key, line.qty);
    final all = line.qty > 0 && got >= line.qty;
    final label = got <= 0
        ? 'Not delivered'
        : all
        ? 'Delivered'
        : '${trimNumber(got)} of ${trimNumber(line.qty)} delivered';
    final MaterialColor? base = got <= 0
        ? null
        : all
        ? Colors.green
        : Colors.orange;
    final fill = base == null
        ? Colors.transparent
        : (dark ? base.shade800 : base.shade100);
    final ink = base == null
        ? theme.colorScheme.onSurfaceVariant
        : (dark ? Colors.white : base.shade900);
    return Tooltip(
      message: all
          ? 'Every unit is logged as arrived. Press to log another delivery.'
          : 'Press to log a delivery of this part',
      child: InkWell(
        key: ValueKey('part_delivered_${line.key}'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => showDeliveryDialog(
          context,
          provider: provider,
          estimate: estimate,
          rooms: [
            for (final r in estimate.rooms)
              (id: r.ref.id, name: estimate.roomCodeNames[r.ref.id] ?? r.ref.label),
          ],
          partKey: line.key,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(10),
            border: base == null
                ? Border.all(color: theme.colorScheme.outlineVariant)
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                all
                    ? Icons.check_circle
                    : got > 0
                    ? Icons.timelapse
                    : Icons.local_shipping_outlined,
                size: 12,
                color: ink,
              ),
              const SizedBox(width: 4),
              // Shortened, not overflowed, in a narrow part column.
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Edits one part for the whole job: its name on every box (equipment), its
/// manufacturer and part number in the catalog every room prices from, and
/// who buys it on every room's procurement line.
Future<void> editPartAcrossProject(
  BuildContext context,
  AppStateProvider provider,
  MasterPartLine line,
  ProjectEstimate estimate, {
  String company = '',
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final errorFill = snackErrorFill(context);
  // Each room the part is in, with what its boxes are called there.
  final rooms = <_PartRoom>[];
  for (final id in line.roomIdsByQty()) {
    final room = estimate.rooms.where((r) => r.ref.id == id).firstOrNull;
    if (room == null) continue;
    final names = <String>{};
    var roomKey = '';
    if (room.ok) {
      for (final l in [
        ...room.estimate!.equipment,
        ...room.estimate!.hardware,
        ...room.estimate!.cabling,
        ...room.estimate!.extras,
      ]) {
        final key = masterPartKey(
          kind: line.kind.name,
          partNumber: l.partNumber,
          model: l.model,
          manufacturer: l.manufacturer,
          description: l.description,
        );
        if (key != line.key || l.qty <= 0) continue;
        names.add(l.description.trim());
        if (roomKey.isEmpty) roomKey = l.key;
      }
    }
    rooms.add((
      ref: room.ref,
      name: estimate.roomCodeNames[id] ?? room.codeName,
      title: names.join(' / '),
      lineKey: roomKey,
    ));
  }
  final edited = await showDialog<_PartEdit>(
    context: context,
    builder: (ctx) => _EditPartDialog(
      line: line,
      company: company,
      rooms: rooms,
      onOpenRoom: (room) => openProjectRoomOn(
        context,
        room.ref,
        AppTab.cost,
        line.description,
        roomName: room.name,
        costLineKey: room.lineKey,
      ),
    ),
  );
  if (edited == null || !context.mounted) return;

  final done = <String>[];
  final failed = <String>[];

  if (edited.company != company) {
    final n = provider.setProcurementCompanyForPart(
      estimate,
      line.key,
      edited.company,
    );
    if (n > 0) {
      done.add(edited.company.isEmpty
          ? 'who buys it cleared'
          : 'tagged ${edited.company}');
    }
  }

  final model = line.model.trim();
  if (model.isNotEmpty &&
      (edited.manufacturer != line.manufacturer.trim() ||
          edited.partNumber != line.partNumber.trim())) {
    final saved = await editPartInCatalog(
      provider: provider,
      line: line,
      manufacturer: edited.manufacturer,
      partNumber: edited.partNumber,
    );
    if (saved.startsWith('Error')) {
      failed.add(saved.replaceFirst('Error: ', ''));
    } else if (saved.isNotEmpty) {
      done.add('maker and part number saved to the catalog');
      // A part number is part of the part's key: what was filed under the
      // old one follows it.
      provider.movePartKey(
        line.key,
        masterPartKey(
          kind: line.kind.name,
          partNumber: edited.partNumber,
          model: line.model,
          manufacturer: edited.manufacturer,
          description: line.description,
        ),
        partName: line.description,
      );
    }
  }

  // The name for every room, then any room given a name of its own. Each
  // group of rooms is one rename, so the procurement log reads the new names.
  final renameAll =
      edited.name.isNotEmpty && edited.name != line.description.trim();
  final byName = <String, Set<String>>{
    if (renameAll) edited.name: {for (final r in rooms) r.ref.id},
  };
  for (final e in edited.roomTitles.entries) {
    for (final ids in byName.values) {
      ids.remove(e.key);
    }
    byName.putIfAbsent(e.value, () => {}).add(e.key);
  }
  byName.removeWhere((_, ids) => ids.isEmpty);
  if (model.isNotEmpty &&
      line.kind == MasterPartKind.equipment &&
      byName.isNotEmpty &&
      context.mounted) {
    final plan = await _withProgress(
      context,
      title: 'Finding $model in every room',
      verb: 'Reading',
      work: (report) => provider.planProjectRename(model, onProgress: report),
    );
    for (final MapEntry(key: name, value: ids) in byName.entries) {
      if (plan == null || !context.mounted) break;
      final result = await _withProgress(
        context,
        title: 'Renaming $model',
        verb: 'Writing',
        work: (report) => provider.applyProjectRename(
          [
            for (final r in plan)
              if (ids.contains(r.ref.id)) r,
          ],
          model,
          name,
          onProgress: report,
        ),
      );
      if (result == null) continue;
      final boxes = result.disk.boxes + result.openRoomBoxes;
      done.add('$boxes box(es) renamed "$name"');
      if (result.openRoomBoxes > 0) {
        done.add('the open room changed in memory - save it to keep it');
      }
      failed.addAll(result.disk.failures);
    }
  }

  if (done.isEmpty && failed.isEmpty) return;
  showTimedSnackBar(
    messenger,
    SnackBar(
      duration: const Duration(seconds: 8),
      content: Text([
        ...done,
        if (failed.isNotEmpty) 'failed: ${failed.join('; ')}',
      ].join('  ·  ')),
      backgroundColor: failed.isEmpty ? null : errorFill,
    ),
  );
}

typedef _PartEdit = ({
  String name,
  String manufacturer,
  String partNumber,
  String company,

  /// Room id -> the name its boxes take, for rooms changed one by one.
  Map<String, String> roomTitles,
});

/// A room a part is in, and what its boxes are called there.
typedef _PartRoom = ({
  ProjectRoomRef ref,
  String name,
  String title,
  String lineKey,
});

class _EditPartDialog extends StatefulWidget {
  final MasterPartLine line;
  final String company;
  final List<_PartRoom> rooms;

  /// Opens a room's Cost page on this part. The dialog closes first.
  final void Function(_PartRoom room) onOpenRoom;

  const _EditPartDialog({
    required this.line,
    required this.company,
    required this.rooms,
    required this.onOpenRoom,
  });

  @override
  State<_EditPartDialog> createState() => _EditPartDialogState();
}

class _EditPartDialogState extends State<_EditPartDialog> {
  late final _name = TextEditingController(text: widget.line.description);
  late final _maker = TextEditingController(text: widget.line.manufacturer);
  late final _part = TextEditingController(text: widget.line.partNumber);
  late String _company = widget.company;
  late final _titles = {
    for (final r in widget.rooms)
      r.ref.id: TextEditingController(text: r.title),
  };

  @override
  void dispose() {
    _name.dispose();
    _maker.dispose();
    _part.dispose();
    for (final c in _titles.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Rooms whose name was changed here.
  Map<String, String> get _changedTitles => {
    for (final r in widget.rooms)
      if (_titles[r.ref.id]!.text.trim() case final t
          when t.isNotEmpty && t != r.title)
        r.ref.id: t,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final line = widget.line;
    final hasModel = line.model.trim().isNotEmpty;
    final canRename = hasModel && line.kind == MasterPartKind.equipment;
    InputDecoration box(String label, {String? helper}) => InputDecoration(
      labelText: label,
      helperText: helper,
      helperMaxLines: 2,
      border: const OutlineInputBorder(),
      isDense: true,
    );
    return AlertDialog(
      title: Text('Edit ${line.description}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                "Changes this part in every room it is in. A room's own "
                'name is set under In these rooms.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('part_edit_name'),
                controller: _name,
                enabled: canRename,
                decoration: box(
                  'Name',
                  helper: canRename
                      ? 'Every box on ${line.model} is given this name.'
                      : 'Named in its rooms - only equipment with a model '
                            'can be renamed here.',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('part_edit_maker'),
                controller: _maker,
                enabled: hasModel,
                decoration: box('Manufacturer'),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('part_edit_part_number'),
                controller: _part,
                enabled: hasModel,
                decoration: box(
                  'Part number',
                  helper: hasModel
                      ? 'Saved to the catalog entry for ${line.model}, which '
                            'every room prices from.'
                      : 'This part has no model, so its maker and part '
                            'number are set in its rooms.',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: const ValueKey('part_edit_company'),
                initialValue: _company,
                decoration: box(
                  'Who buys it',
                  helper: 'Set on every room\'s AV procurement line.',
                ),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Not set')),
                  for (final c in {...kProcurementCompanies, _company})
                    if (c.isNotEmpty)
                      DropdownMenuItem(value: c, child: Text(c)),
                ],
                onChanged: (v) => setState(() => _company = v ?? ''),
              ),
              const SizedBox(height: 16),
              Text('In these rooms', style: theme.textTheme.titleSmall),
              for (final r in widget.rooms)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 150,
                        child: Tooltip(
                          message: 'Open ${r.name} on this part',
                          child: TextButton.icon(
                            key: ValueKey('part_edit_open_${r.ref.id}'),
                            style: TextButton.styleFrom(
                              alignment: Alignment.centerLeft,
                            ),
                            icon: const Icon(Icons.open_in_new, size: 16),
                            label: Text(
                              r.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onPressed: () {
                              Navigator.pop(context);
                              widget.onOpenRoom(r);
                            },
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: ValueKey('part_edit_room_${r.ref.id}'),
                          controller: _titles[r.ref.id],
                          enabled: canRename,
                          decoration: box('Name in ${r.name}'),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('part_edit_save'),
          onPressed: () => Navigator.pop<_PartEdit>(context, (
            name: _name.text.trim(),
            manufacturer: _maker.text.trim(),
            partNumber: _part.text.trim(),
            company: _company,
            roomTitles: _changedTitles,
          )),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Runs [work] behind a dialog with a bar that says how many rooms are done,
/// so a long job on the share does not look frozen. Null when [context] went
/// away before it could start.
Future<T?> _withProgress<T>(
  BuildContext context, {
  required String title,
  required String verb,
  required Future<T> Function(void Function(int done, int total) report) work,
}) async {
  if (!context.mounted) return null;
  final progress = ValueNotifier<(int, int)>((0, 0));
  final navigator = Navigator.of(context);
  var open = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      child: AlertDialog(
        key: const ValueKey('project_progress'),
        title: Text(title),
        content: SizedBox(
          width: 360,
          child: ValueListenableBuilder<(int, int)>(
            valueListenable: progress,
            builder: (_, value, _) {
              final (done, total) = value;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LinearProgressIndicator(
                    value: total == 0 ? null : done / total,
                  ),
                  const SizedBox(height: 10),
                  Text(total == 0
                      ? '$verb rooms...'
                      : '$verb rooms: $done of $total'),
                ],
              );
            },
          ),
        ),
      ),
    ),
  ).whenComplete(() => open = false);
  try {
    return await work((done, total) => progress.value = (done, total));
  } finally {
    if (open) navigator.pop();
    progress.dispose();
  }
}

/// Which rooms a rename touches, and the name to give them. Pops the name, or
/// null when cancelled.
class _RenamePreviewDialog extends StatefulWidget {
  final String model;
  final List<RoomSwapPlan> rooms;
  final List<RoomSwapPlan> failed;
  const _RenamePreviewDialog({
    required this.model,
    required this.rooms,
    required this.failed,
  });

  @override
  State<_RenamePreviewDialog> createState() => _RenamePreviewDialogState();
}

class _RenamePreviewDialogState extends State<_RenamePreviewDialog> {
  late final TextEditingController _name;
  late final List<String> _labels;

  @override
  void initState() {
    super.initState();
    _labels = {for (final r in widget.rooms) ...r.labels}.toList();
    _name = TextEditingController(
      text: _labels.length == 1 ? _labels.single : '',
    );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = errorTextOn(theme.colorScheme, theme.cardColor);
    final boxes = widget.rooms.fold(0, (s, r) => s + r.boxes);
    final name = _name.text.trim();
    // Nothing to do when every box already has the name typed.
    final unchanged = _labels.length == 1 && _labels.single == name;

    return AlertDialog(
      title: Text('Rename ${widget.model} across the project'),
      content: SizedBox(
        width: 620,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$boxes box(es) in ${widget.rooms.length} room(s). The model '
              'stays as it is.',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('project_rename_name'),
              controller: _name,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Name in every room',
                helperText:
                    _labels.length > 1 ? 'Now: ${_labels.join(', ')}' : null,
                helperMaxLines: 3,
                suffixIcon: ClearFieldButton(
                  controller: _name,
                  onCleared: () => setState(() {}),
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                // Room for the scrollbar, clear of the counts.
                padding: const EdgeInsets.only(right: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final room in widget.rooms)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                room.isOpenRoom
                                    ? '${room.roomName}  (open)'
                                    : room.roomName,
                                style: theme.textTheme.bodyMedium,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              '${room.boxes} box'
                              '${room.boxes == 1 ? '' : 'es'}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (widget.failed.isNotEmpty) ...[
              const Divider(),
              Text(
                '${widget.failed.length} room(s) could not be read and keep '
                'their names: '
                '${widget.failed.map((r) => r.roomName).join(', ')}.',
                style: theme.textTheme.bodySmall?.copyWith(color: error),
              ),
            ],
            const Divider(),
            Text(
              "This writes to the room files directly. There is no "
              "project-wide undo - a room's own Undo only covers the room "
              "open in the editor.",
              style: theme.textTheme.bodySmall?.copyWith(color: error),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('project_rename_apply'),
          onPressed: name.isEmpty || unchanged
              ? null
              : () => Navigator.pop(context, name),
          child: Text('Rename $boxes box(es)'),
        ),
      ],
    );
  }
}

/// What the swap is about to do, room by room, before it does it.
///
/// Pops the name to give every swapped box — '' to leave each box's own name
/// with only its model part renamed — or null when cancelled.
class _SwapPreviewDialog extends StatefulWidget {
  final ProjectSwapPlan plan;
  const _SwapPreviewDialog({required this.plan});

  @override
  State<_SwapPreviewDialog> createState() => _SwapPreviewDialogState();
}

class _SwapPreviewDialogState extends State<_SwapPreviewDialog> {
  late final TextEditingController _name;
  late final String _prefill;

  ProjectSwapPlan get plan => widget.plan;

  @override
  void initState() {
    super.initState();
    // Prefilled when every box would come out with the same name anyway, so
    // an edit here is an edit of that name. Otherwise blank: one name typed
    // over "Projector 1" and "Projector 2" is a choice somebody has to make.
    final labels = plan.labels;
    _prefill = labels.length == 1 ? labels.single : '';
    _name = TextEditingController(text: _prefill);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labels = plan.labels;
    final theme = Theme.of(context);
    final surface = theme.dialogTheme.backgroundColor ??
        theme.colorScheme.surfaceContainerHigh;

    Widget warning(IconData icon, String text, {bool severe = false}) =>
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                icon,
                size: 18,
                color: severe
                    ? errorTextOn(theme.colorScheme, theme.cardColor)
                    // tertiary is 2.1:1 on the light themes — invisible for
                    // something whose whole job is to be noticed.
                    : readableOn(
                        surface,
                        prefer: [
                          theme.colorScheme.tertiary,
                          theme.colorScheme.onSurfaceVariant,
                        ],
                        minRatio: kContrastLarge,
                      ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: severe
                        ? errorTextOn(theme.colorScheme, theme.cardColor)
                        : null,
                  ),
                ),
              ),
            ],
          ),
        );

    return AlertDialog(
      title: Text('Change out ${plan.fromModel} → ${plan.to.model}'),
      content: SizedBox(
        width: 620,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${plan.boxes} box(es) in ${plan.affectedRooms.length} room(s).',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('project_swap_name'),
              controller: _name,
              decoration: InputDecoration(
                labelText: 'Name in every room',
                hintText: "Leave blank to keep each box's own name",
                helperText: labels.length > 1
                    ? 'Now: ${labels.join(', ')}'
                    : null,
                helperMaxLines: 3,
                suffixIcon: ClearFieldButton(
                  controller: _name,
                  onCleared: () => setState(() {}),
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                // Room for the scrollbar, clear of the counts.
                padding: const EdgeInsets.only(right: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final room in plan.affectedRooms)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                room.isOpenRoom
                                    ? '${room.roomName}  (open)'
                                    : room.roomName,
                                style: theme.textTheme.bodyMedium,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              [
                                '${room.boxes} box'
                                    '${room.boxes == 1 ? '' : 'es'}',
                                '${room.carried} run'
                                    '${room.carried == 1 ? '' : 's'} kept',
                                if (room.dropped > 0) '${room.dropped} DROPPED',
                                if (room.blocks > 0)
                                  '${room.blocks} control block'
                                      '${room.blocks == 1 ? '' : 's'}',
                              ].join('  ·  '),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: room.dropped > 0
                                    ? errorTextOn(theme.colorScheme, theme.cardColor)
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const Divider(),
            if (plan.dropped > 0)
              warning(
                Icons.link_off,
                '${plan.dropped} drawn run(s) land on connectors the '
                '${plan.to.model} does not have. They will be REMOVED - draw '
                'them again on the Signal Flow tab of those rooms afterwards.',
                severe: true,
              ),
            if (plan.losesModule)
              warning(
                Icons.memory,
                'No Python module claims ${plan.to.model}, so the module is '
                'cleared on all ${plan.blocks} control block(s). Those devices '
                'will show as having no control module until a driver is '
                'picked - which is what you want them to say.',
              ),
            if (plan.newModule.isNotEmpty && plan.blocks > 0)
              warning(
                Icons.check_circle_outline,
                '${plan.blocks} control block(s) move to ${plan.newModule}. IP '
                'addresses, ports and control ids are kept.',
              ),
            if (plan.anyRackHeightChanged)
              warning(
                Icons.view_day,
                'The new product is a different rack height. Boxes keep the U '
                'they start at, so check the elevations.',
              ),
            if (plan.failedRooms.isNotEmpty)
              warning(
                Icons.error_outline,
                '${plan.failedRooms.length} room(s) could not be read and were '
                'not checked: '
                '${plan.failedRooms.map((r) => r.roomName).join(', ')}. They '
                'keep the old product.',
                severe: true,
              ),
            warning(
              Icons.save,
              'This writes to the room files directly. There is no '
              'project-wide undo - a room\'s own Undo only covers the room '
              'open in the editor.',
              severe: true,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('project_swap_apply'),
          // Untouched is '' - the usual rename, which also leaves the control
          // blocks' own names alone.
          onPressed: () => Navigator.pop(
            context,
            _name.text.trim() == _prefill ? '' : _name.text.trim(),
          ),
          child: Text('Change out ${plan.boxes} box(es)'),
        ),
      ],
    );
  }
}

/// "Never driven" — retiring a control-gap row by telling the CATALOG that
/// the product has no control interface at all.
///
/// A confirm step, short but real, because this is the only control on the
/// master list that reaches outside the project: it is written to
/// av_devices.json and every room in every job stops asking about that product
/// from then on. The rest of this tab edits the project; this edits the price
/// list everyone shares.
///
/// The reverse is deliberately NOT here. Once a product is marked, it stops
/// appearing on this list at all, so there would be no row to un-mark it from —
/// the tick on the Catalog tab is where that lives, and the confirm text says
/// so rather than leaving somebody hunting.
class _NeverNeedsModuleButton extends StatefulWidget {
  final String model;
  const _NeverNeedsModuleButton({required this.model});

  @override
  State<_NeverNeedsModuleButton> createState() =>
      _NeverNeedsModuleButtonState();
}

class _NeverNeedsModuleButtonState extends State<_NeverNeedsModuleButton> {
  /// True while the catalog is being written, so a second press cannot start a
  /// second write of the same file.
  bool _busy = false;

  Future<void> _mark() async {
    final provider = context.read<AppStateProvider>();
    final messenger = ScaffoldMessenger.of(context);

    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${widget.model} never needs a module?'),
        content: Text(
          'For a product nothing can drive anywhere - a passive splitter, a '
          'plate, a USB capture stick.\n\n'
          'This is saved to the CATALOG, not to this project. Every room in '
          'every job that draws a ${widget.model} stops reporting it as '
          'waiting for a control module.\n\n'
          'If instead this particular box just is not yours to drive - an '
          'owner-furnished display, the building’s switch - leave this alone '
          'and mark that box on the room’s own Cost tab.\n\n'
          'To undo it later, untick "Never in the room config" on the Catalog '
          'tab.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('never_needs_module_confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save to catalog'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;

    setState(() => _busy = true);
    final result = await provider.setModelNeverControlled(widget.model, true);
    if (!mounted) return;
    setState(() => _busy = false);

    showTimedSnackBar(
      messenger,
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(result.message),
        backgroundColor: result.ok ? null : snackErrorFill(context),
      ),
    );
  }

  /// What the button says, when it has room to say anything.
  ///
  /// 'Never driven' rather than the 'Never needs one' it used to read: the
  /// parts table gives this block about a hundred and eighty pixels on a
  /// half-width window, and the longer label came out as 'Never nee...'. It is
  /// also the word the complaint beside it already uses - the row reads 'No
  /// control module - 2 undriven' - so the two now agree.
  static const String _label = 'Never driven';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall;

    // THE LABEL GIVES WAY BEFORE THE BUTTON DOES - the same rule the campus
    // bar and the pane switcher follow. This sits in a column of a table that
    // is a proportional share of the window, so at 150% on a half-width one
    // there is no label short enough to fit and something has to go. A cut
    // label is a control nobody can identify; an ICON with the same tooltip is
    // still a control, and the sentence beside it has already said what the
    // problem is.
    //
    // MEASURED, not read off a width threshold: the answer depends on the
    // reader's text size as much as on the window, and a threshold picked at
    // 100% is wrong at 150% in the direction that clips.
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: _label, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final needed = painter.width + 12;
        painter.dispose();
        final room = box.maxWidth.isFinite ? box.maxWidth : needed;

        return Tooltip(
          message:
              'Nothing can drive a ${widget.model} anywhere - record that on '
              'the catalog entry',
          child: needed <= room
              ? TextButton(
                  key: ValueKey('never_needs_module_${widget.model}'),
                  onPressed: _busy ? null : _mark,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: style,
                  ),
                  child: const Text(_label, maxLines: 1),
                )
              : IconButton(
                  key: ValueKey('never_needs_module_${widget.model}'),
                  onPressed: _busy ? null : _mark,
                  icon: const Icon(Icons.block),
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
        );
      },
    );
  }
}

/// The per-part PACKAGE override — which lot this part is bought on.
///
/// Not a vendor picker any more, and that is the point: who supplies a part
/// follows from which package won, and picking a company here would be
/// choosing a supplier for one line before anybody has quoted it.
/// A money figure that stays on one line. Squeezed, it shrinks to fit rather
/// than wrapping: "$14,721.\n49" read as two numbers.
class _OneLineFigure extends StatelessWidget {
  final Widget child;

  const _OneLineFigure({required this.child});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: child,
    ),
  );
}

class _VendorPicker extends StatelessWidget {
  final MasterPartLine line;
  final ProjectEstimate estimate;

  const _VendorPicker({required this.line, required this.estimate});

  @override
  Widget build(BuildContext context) {
    final provider = context.read<AppStateProvider>();
    final theme = Theme.of(context);
    final rfqs = estimate.project.rfqs;

    if (rfqs.isEmpty) {
      return Text(
        'No packages yet',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }

    final untaggedInk = errorTextOn(theme.colorScheme, theme.cardColor);
    final current = line.rfq;

    // A POPUP MENU RATHER THAN A DROPDOWN BUTTON. A DropdownButton's menu is
    // exactly as wide as the button, and on the parts table the button is a
    // flex column - so on an iPad every package name in the list was cut
    // short at the moment somebody was trying to read them to pick one. This
    // menu sizes to the names instead, and wraps a long one rather than
    // cutting it.
    return PopupMenuButton<String>(
      key: ValueKey('part_vendor_${line.key}'),
      tooltip: 'Pick the package this part is quoted in',
      initialValue: current?.id ?? '',
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 420),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: '',
          child: Text('Untagged', style: TextStyle(color: untaggedInk)),
        ),
        // The dot in front of the name is the same color the row is washed
        // in, which is what ties the two together: picking a package here is
        // what recolors the row.
        for (final r in rfqs)
          PopupMenuItem(
            value: r.id,
            child: Row(
              children: [
                NameTintDot(color: projectRfqColor(r), size: 10),
                const SizedBox(width: 8),
                Flexible(child: Text(r.name)),
                if (r.id == current?.id) ...[
                  const SizedBox(width: 8),
                  Icon(
                    Icons.check,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                ],
              ],
            ),
          ),
      ],
      onSelected: (id) {
        // Choosing the package the rules already picked clears the pin
        // instead of freezing it. Otherwise a glance down the column and a
        // few confirming clicks would quietly pin half the list, and the
        // next rule change would skip every part somebody had "agreed" with.
        final chosen = id;
        final rule = _ruleOnly(line);
        provider.pinProjectPart(
          line.key,
          chosen == rule
              ? ''
              // Untagged where a rule would tag it: kept out on purpose,
              // or the rule would only put it straight back.
              : chosen.isEmpty
              ? kRfqUntaggedPin
              : chosen,
          partName: line.description,
        );
      },
      // The closed picker: the whole name on up to two lines before it is
      // cut, so a narrow column still says which package it is.
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            if (current != null) ...[
              NameTintDot(color: projectRfqColor(current), size: 10),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(
                current?.name ?? 'Untagged',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: current == null ? untaggedInk : null,
                ),
              ),
            ),
            Icon(
              Icons.arrow_drop_down,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  /// What the RULES alone would tag this part with, ignoring any pin — needed
  /// to tell "the user agreed with the rule" from "the user overrode it".
  String _ruleOnly(MasterPartLine line) {
    for (final r in estimate.project.rfqs) {
      if (r.quotesManufacturer(line.manufacturer)) return r.id;
    }
    for (final r in estimate.project.rfqs) {
      if (r.quotesCategory(line.category)) return r.id;
    }
    return '';
  }
}

// ---------------------------------------------------------------------------
//  PACKAGES
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
//  WHERE THE QUOTES HAVE GOT TO
// ---------------------------------------------------------------------------
//  This app builds the request per package and hands you a copy for every
//  vendor being asked. Everything after that - it went out on the 4th to three
//  of them, two came back, one of those won, the third has never replied -
//  lived in somebody's inbox, and on a six-package job "which of these are we
//  still waiting on" is the single most-asked question on this screen.
//
//  The bid dates answer it, and the award does work. See [RfqStage] for the
//  states and [AppStateProvider.awardRfq] for what awarding actually does: it
//  raises the PO, points it at the winner, puts every part in the package onto
//  it - which is the LINK BACK from a PO number to the equipment it bought -
//  and gives those parts a supplier at all.
//
//  The colors, the icon, the one-line sentence, the chip and the way a quote
//  document is opened live in vendor_rfq_view.dart, because the TIMELINE says
//  the same things about the same packages and two copies would drift apart.

/// The quote block on an OPEN package card: who was asked, what came back, and
/// what can happen to it next.
///
/// THE COMPARISON IS THE POINT. Everything else here is a date somebody
/// records; this is the table the decision gets taken off, and until packages
/// existed there was nothing to compare because a vendor could only ever hold
/// one price.
class VendorRfqStrip extends StatelessWidget {
  final ProjectRfq rfq;
  final VendorPackage? package;
  final ProjectEstimate estimate;

  const VendorRfqStrip({
    super.key,
    required this.rfq,
    required this.package,
    required this.estimate,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.read<AppStateProvider>();
    final muted = theme.colorScheme.onSurfaceVariant;
    final stage = rfq.stage;
    final winner = provider.project.vendorById(rfq.awardedVendorId);
    final po = rfq.poNumber.trim().isEmpty
        ? null
        : provider.project.poByNumber(rfq.poNumber);
    // Vendors on the job that are not on this package - what "Invite" offers.
    final uninvited = [
      for (final v in provider.project.vendors)
        if (rfq.bidFor(v.id) == null) v,
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: theme.colorScheme.onSurface.withValues(alpha: 0.04),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(rfqIcon(stage), size: 18, color: rfqInk(theme, stage)),
              const SizedBox(width: 6),
              Text(
                stage.label,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: rfqInk(theme, stage),
                ),
              ),
              const SizedBox(width: 10),
              // Wraps rather than being cut off: on an iPhone the award
              // ("awarded to ... on PO-...") is past the first line.
              Expanded(
                child: Text(
                  rfqSentence(rfq, awardedVendorName: winner?.name ?? ''),
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
            ],
          ),

          // THE QUOTES, SIDE BY SIDE.
          const SizedBox(height: 8),
          _BidComparison(
            rfq: rfq,
            package: package,
            estimate: estimate,
          ),

          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // INVITE FIRST, and always available while the package is still
              // a competition. Adding a fourth vendor a week in is the
              // ordinary thing that could not be done at all before, and it
              // has to be reachable at every stage short of awarded.
              if (stage != RfqStage.awarded)
                OutlinedButton.icon(
                  key: ValueKey('rfq_invite_${rfq.id}'),
                  icon: const Icon(Icons.person_add_alt, size: 18),
                  label: Text(
                    uninvited.isEmpty && rfq.bids.isEmpty
                        ? 'Add a vendor first'
                        : 'Invite a vendor...',
                  ),
                  onPressed: uninvited.isEmpty
                      ? null
                      : () => _invite(context, provider, uninvited),
                ),
              // A QUOTE BACK, IN ONE STEP: pick the PDF, and it is read, the
              // vendor guessed (and invited or made if need be), recorded and
              // checked.
              FilledButton.tonalIcon(
                key: ValueKey('rfq_add_quote_${rfq.id}'),
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Add a quote PDF...'),
                onPressed: () => addQuotesFromPdfs(context, rfqId: rfq.id),
              ),
              // This package's request alone: edit, preview, save.
              if (package != null && package!.lines.isNotEmpty)
                OutlinedButton.icon(
                  key: ValueKey('rfq_export_${rfq.id}'),
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: const Text('Quote request...'),
                  onPressed: () => _exportOne(context, provider),
                ),
              // SENDING IS ONE ACTION FOR THE WHOLE PACKAGE, because that is
              // how it happens: the file is written once and emailed to four
              // companies in one sitting. Marking each of them separately is
              // how the fourth gets forgotten.
              if (rfq.bids.any((b) => !b.isSent))
                FilledButton.tonalIcon(
                  key: ValueKey('rfq_sent_${rfq.id}'),
                  icon: const Icon(Icons.outbox, size: 18),
                  label: Text(
                    rfq.bids.every((b) => !b.isSent)
                        ? 'Sent to all ${rfq.bids.length}'
                        : 'Sent to the rest',
                  ),
                  onPressed: () => _markSent(context, provider),
                ),
              // AWARDING NEEDS A QUOTE IN, not all of them. Waiting for a
              // silent fourth vendor before letting anybody act is the app
              // telling a buyer they cannot do the thing they have decided to
              // do - and the comparison above already says who is missing.
              if (stage != RfqStage.awarded &&
                  rfq.bids.any((b) => b.quotedOn != null))
                FilledButton.icon(
                  key: ValueKey('rfq_award_${rfq.id}'),
                  icon: const Icon(Icons.shopping_cart_checkout, size: 18),
                  label: const Text('Award...'),
                  onPressed: () => _award(context, provider),
                ),
              if (stage == RfqStage.awarded) ...[
                // THE WAY BACK TO THE EQUIPMENT. A PO number on a package that
                // cannot be followed to the parts it bought is the exact dead
                // end this was built to close.
                //
                // TO THE LIST, NOT TO A TICK-BOX DIALOG. "Equipment on PO-1188
                // (19)" is read as "show me the nineteen", and the nineteen
                // are rows on the master list with their prices, lead times
                // and rooms on them. The tick-list is still on the Deliveries
                // pane and on this PO's own card on the timeline, which is
                // where a partial order gets sorted out.
                if (po != null)
                  OutlinedButton.icon(
                    key: ValueKey('rfq_parts_${rfq.id}'),
                    icon: const Icon(Icons.list_alt, size: 18),
                    label: Text(
                      'Equipment on ${po.number.trim()} '
                      '(${provider.project.partsOnPo(po.number).length})',
                    ),
                    onPressed: () => provider.requestProjectPane(
                      'parts',
                      partsVendorFilter: rfq.id,
                    ),
                  ),
                if (po != null) PoFileButtons(po: po, provider: provider),
                TextButton(
                  key: ValueKey('rfq_unaward_${rfq.id}'),
                  onPressed: () => provider.clearRfqAward(rfq.id),
                  child: const Text('Not awarded after all'),
                ),
              ],
            ],
          ),
          if (stage == RfqStage.awarded && po == null) ...[
            const SizedBox(height: 4),
            Text(
              'The job has no purchase order numbered '
              '"${rfq.poNumber.trim()}". It was probably renumbered or '
              'deleted - award it again to put the row back.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: errorTextOn(theme.colorScheme, theme.cardColor),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _invite(
    BuildContext context,
    AppStateProvider provider,
    List<ProjectVendor> choices,
  ) async {
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        key: const ValueKey('rfq_invite_dialog'),
        title: Text('Who else should quote ${rfq.name}?'),
        children: [
          for (final v in choices)
            SimpleDialogOption(
              key: ValueKey('rfq_invite_${rfq.id}_${v.id}'),
              onPressed: () => Navigator.of(ctx).pop(v.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  v.contact.trim().isEmpty
                      ? v.name
                      : '${v.name}  -  ${v.contact.trim()}',
                ),
              ),
            ),
        ],
      ),
    );
    if (picked == null || picked.isEmpty) return;
    provider.inviteVendorToRfq(rfq.id, picked);
  }

  // Priced over the whole job, as the Quote requests button is, whatever
  // buildings the page is showing.
  Future<void> _exportOne(
    BuildContext context,
    AppStateProvider provider,
  ) async {
    final whole = provider.priceProject();
    final mine = whole.packageFor(rfq.id) ?? package!;
    await exportQuoteRequests(context, provider, whole, [mine]);
  }

  Future<void> _markSent(
    BuildContext context,
    AppStateProvider provider,
  ) async {
    final picked = await showProjectDatePicker(
      context,
      initial: today(),
      title: 'The day ${rfq.name} went out',
    );
    if (picked?.date == null) return;
    provider.markRfqSent(rfq.id, sentOn: picked!.date);
  }

  Future<void> _award(
    BuildContext context,
    AppStateProvider provider,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _AwardDialog(
        rfq: rfq,
        package: package,
        estimate: estimate,
      ),
    );
  }
}

/// EVERY QUOTE ON ONE PACKAGE, SIDE BY SIDE — the section the award is decided
/// from.
///
/// One row per vendor asked, cheapest first, against the figure the job holds.
/// The columns are the four things that actually decide an award and were
/// never on one screen together: WHO, HOW MUCH, HOW FAR OFF OUR NUMBER, and
/// WHEN THEY CAN DELIVER. A cheap quote that lands three weeks after the
/// deadline is not a cheap quote, and a spread of four prices means nothing
/// without the estimate they are spread around.
///
/// THE SILENT ONES ARE ON IT TOO, at the bottom, with no price. Leaving them
/// off would make a comparison of two look complete when two more were asked
/// and never answered — which is the state somebody most needs to see before
/// awarding, because it is the one that can still be fixed by a phone call.
class _BidComparison extends StatelessWidget {
  final ProjectRfq rfq;
  final VendorPackage? package;
  final ProjectEstimate estimate;

  const _BidComparison({
    required this.rfq,
    required this.package,
    required this.estimate,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.read<AppStateProvider>();
    final muted = theme.colorScheme.onSurfaceVariant;
    final currency = estimate.currency;
    final estimated = package?.total ?? 0;

    if (rfq.bids.isEmpty) {
      return Text(
        'Nobody has been asked to quote this package yet. Invite a vendor, '
        'and each one gets an identical copy of the request.',
        style: theme.textTheme.bodySmall?.copyWith(color: muted),
      );
    }

    String vendorName(String id) =>
        provider.project.vendorById(id)?.name ?? '(vendor removed)';

    // Priced first and cheapest at the top, then the declines, then the ones
    // still owed. That is the order the table is read in: the shortlist above
    // the fold and the chasing list under it.
    final ordered = [...rfq.bids]
      ..sort((a, b) {
        if (a.hasPrice != b.hasPrice) return a.hasPrice ? -1 : 1;
        if (a.hasPrice && b.hasPrice) return a.amount.compareTo(b.amount);
        if (a.hasAnswered != b.hasAnswered) return a.hasAnswered ? -1 : 1;
        return vendorName(
          a.vendorId,
        ).toLowerCase().compareTo(vendorName(b.vendorId).toLowerCase());
      });
    final lowest = rfq.lowestBid;
    // What the quotes are checked against, and their like-for-like order
    // (lib/quote_check.dart). Only bids whose PDF was read rank that way.
    final parts = partsForPackage(
      project: provider.project,
      rfq: rfq,
      package: package,
      library: provider.avDeviceLibrary,
      tier: provider.pricingTier,
    );
    final standings = rankBids(rfq, parts);
    final standingOf = {for (final s in standings) s.bid.vendorId: s};
    final read = standings.where((s) => s.likeForLike).toList();
    final best = read.isEmpty ? null : read.first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              'QUOTES',
              style: theme.textTheme.labelSmall?.copyWith(
                color: muted,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.6,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                estimated > 0
                    ? 'against the job\'s own '
                          '${formatMoney(estimated, currency)}'
                    : 'the job has no figure for this package to compare '
                          'against',
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
          ],
        ),
        // THE BEST BID, like for like: what each read quote would charge
        // for exactly what the package asks, parts left out at the job's own
        // price. Only once at least one quote has been read.
        if (best != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              key: ValueKey('rfq_best_${rfq.id}'),
              'Best like for like: ${vendorName(best.bid.vendorId)} at '
              '${formatMoney(best.figure, currency)}'
              '${best.check!.missing.isEmpty ? '' : ', with '
                        '${best.check!.missing.length} part'
                        '${best.check!.missing.length == 1 ? '' : 's'} '
                        'left out priced at the estimate'}'
              '${read.length < standings.length ? '. ${standings.length - read.length} '
                        'more ${standings.length - read.length == 1 ? 'quote is' : 'quotes are'} '
                        'only a typed total' : ''}.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 4),
        for (final bid in ordered)
          _BidRow(
            key: ValueKey('rfq_bid_${rfq.id}_${bid.vendorId}'),
            rfq: rfq,
            bid: bid,
            vendorName: vendorName(bid.vendorId),
            estimated: estimated,
            currency: currency,
            won: rfq.awardedVendorId == bid.vendorId,
            lowest: lowest?.vendorId == bid.vendorId && bid.hasPrice,
            parts: parts,
            standing: standingOf[bid.vendorId],
            best: best != null && best.bid.vendorId == bid.vendorId,
          ),
      ],
    );
  }
}

/// One vendor's line in the comparison.
class _BidRow extends StatelessWidget {
  final ProjectRfq rfq;
  final RfqBid bid;
  final String vendorName;
  final double estimated;
  final String currency;
  final bool won;
  final bool lowest;

  /// What the package asks for, for the check.
  final List<CheckPart> parts;

  /// Its place in the like-for-like ranking; null with no price.
  final BidStanding? standing;

  /// Top of the like-for-like ranking.
  final bool best;

  const _BidRow({
    super.key,
    required this.rfq,
    required this.bid,
    required this.vendorName,
    required this.estimated,
    required this.currency,
    required this.won,
    required this.lowest,
    this.parts = const [],
    this.standing,
    this.best = false,
  });

  /// Reads the PDF already on the bid, stores the reading (and the quote, if
  /// none was recorded), then opens the check.
  Future<void> _readAndCheck(
    BuildContext context,
    AppStateProvider provider,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final abs = resolveVendorQuoteFile(provider, bid.filePath);
    final QuoteReading r;
    try {
      r = await readQuoteFile(abs);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Could not read $vendorName\'s quote: $e'),
          backgroundColor: snackErrorFillOn(messenger),
        ),
      );
      return;
    }
    if (bid.quotedOn == null) {
      provider.setBidQuote(
        rfq.id,
        bid.vendorId,
        quotedOn: today(),
        amount: bid.amount > 0 ? bid.amount : r.bestTotal,
        reference: bid.reference.isNotEmpty ? bid.reference : r.quoteNumber,
        filePath: bid.filePath,
        expectedOn: bid.expectedOn,
        notes: bid.notes,
      );
    }
    provider.setBidReading(rfq.id, bid.vendorId, r);
    if (!context.mounted) return;
    if (provider.project.rfqById(rfq.id) == null) return;
    await showDialog<void>(
      context: context,
      builder: (_) => QuoteCheckDialog(
        rfqId: rfq.id,
        vendorId: bid.vendorId,
        vendorName: vendorName,
        parts: parts,
        currency: currency,
      ),
    );
  }

  /// The gap, in the direction somebody cares about: over is a problem and
  /// under is not, and an unsigned number makes the two look alike.
  String _delta() {
    if (!bid.hasPrice || estimated <= 0) return '';
    final d = bid.amount - estimated;
    if (d.abs() < 0.005) return 'on the nose';
    return d > 0
        ? '+${formatMoney(d, currency)}'
        : '-${formatMoney(-d, currency)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.read<AppStateProvider>();
    final muted = theme.colorScheme.onSurfaceVariant;
    final ink = won ? foregroundOn(theme.colorScheme, theme.cardColor) : null;
    final over = bid.hasPrice && estimated > 0 && bid.amount > estimated;
    final quote = bid.filePath.trim();

    final marker = SizedBox(
      width: 22,
      child: won
          ? Icon(Icons.check_circle, size: 16, color: ink)
          : bid.declined
          ? Icon(Icons.block, size: 14, color: muted)
          : const SizedBox.shrink(),
    );
    // WHO.
    Text who({required bool wrap}) => Text(
      vendorName,
      overflow: wrap ? null : TextOverflow.ellipsis,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: ink,
        fontWeight: won ? FontWeight.bold : FontWeight.normal,
      ),
    );
    // HOW MUCH.
    final price = Text(
      bid.hasPrice ? formatMoney(bid.amount, currency) : '',
      textAlign: TextAlign.right,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: ink,
        fontWeight: won || lowest ? FontWeight.bold : FontWeight.normal,
      ),
    );
    // HOW FAR OFF. Red only when it is OVER: under budget is good news and
    // colouring it as an exception trains people to ignore the column.
    final delta = Text(
      _delta(),
      textAlign: TextAlign.right,
      style: theme.textTheme.bodySmall?.copyWith(
        color: over ? errorTextOn(theme.colorScheme, theme.cardColor) : muted,
      ),
    );
    // WHEN, and what state the bid is in when there is no price to show.
    final whenText = bid.declined
        ? 'declined'
        : bid.quotedOn == null
        ? bid.isSent
              ? 'sent ${formatScheduleDate(bid.sentOn!)} - no reply'
              : 'not sent yet'
        : bid.expectedOn == null
        ? 'no date promised'
        : 'promised ${formatScheduleDate(bid.expectedOn!)}';
    Text when({required bool wrap}) => Text(
      whenText,
      overflow: wrap ? null : TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall?.copyWith(color: muted),
    );
    // The lowest price is marked even when it did not win - especially then.
    // "We did not take the cheapest" is the decision that gets asked about
    // later, and hiding which one it was does not help.
    final lowestTag = Text(
      best ? 'best like for like' : 'lowest',
      style: theme.textTheme.labelSmall?.copyWith(
        color: muted,
        fontStyle: FontStyle.italic,
      ),
    );
    final check = standing?.check;
    final reading = bid.reading;
    final bg = theme.cardColor;
    final buttons = <Widget>[
      // NOT READ YET: one press to read the PDF already attached and check
      // it, or to add one when there is none.
      if (reading == null && !bid.declined)
        IconButton(
          key: ValueKey('rfq_bid_read_${rfq.id}_${bid.vendorId}'),
          visualDensity: VisualDensity.compact,
          tooltip: path.extension(quote).toLowerCase() == '.pdf'
              ? 'Read $vendorName\'s quote and check it'
              : 'Add $vendorName\'s quote PDF and check it',
          icon: Icon(
            path.extension(quote).toLowerCase() == '.pdf'
                ? Icons.document_scanner_outlined
                : Icons.upload_file,
            size: 18,
          ),
          onPressed: () => path.extension(quote).toLowerCase() == '.pdf'
              ? _readAndCheck(context, provider)
              : addQuotesFromPdfs(
                  context,
                  rfqId: rfq.id,
                  vendorId: bid.vendorId,
                ),
        ),
      // THE CHECK, once the quote has been read: green when there is nothing
      // to raise, amber with the count when there is.
      if (reading != null)
        IconButton(
          key: ValueKey('rfq_bid_check_${rfq.id}_${bid.vendorId}'),
          visualDensity: VisualDensity.compact,
          tooltip: check == null
              ? 'Check $vendorName\'s quote'
              : check.clean
              ? 'Checked: nothing to raise'
              : 'Checked: ${check.issues((v) => formatMoney(v, currency)).length} '
                    'to look at',
          icon: Icon(
            check?.clean ?? (reading.balances && reading.badMath.isEmpty)
                ? Icons.fact_check_outlined
                : Icons.rule,
            size: 18,
            color: check?.clean ?? (reading.balances && reading.badMath.isEmpty)
                ? successOn(bg)
                : warningOn(bg),
          ),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => QuoteCheckDialog(
              rfqId: rfq.id,
              vendorId: bid.vendorId,
              vendorName: vendorName,
              parts: parts,
              currency: currency,
            ),
          ),
        ),
      // THE PAPER, one press from the price it explains.
      if (quote.isNotEmpty)
        IconButton(
          key: ValueKey('rfq_bid_quote_${rfq.id}_${bid.vendorId}'),
          visualDensity: VisualDensity.compact,
          tooltip: 'Open $vendorName\'s quote',
          icon: Icon(
            quoteDrawableHere(quote)
                ? Icons.picture_as_pdf
                : Icons.description_outlined,
            size: 18,
          ),
          onPressed: () => openVendorQuoteFile(
            context,
            provider,
            stored: quote,
            vendorName: vendorName,
          ),
        ),
      IconButton(
        key: ValueKey('rfq_bid_edit_${rfq.id}_${bid.vendorId}'),
        visualDensity: VisualDensity.compact,
        tooltip: bid.quotedOn == null
            ? 'Record what $vendorName quoted'
            : 'Edit $vendorName\'s quote',
        icon: const Icon(Icons.request_quote_outlined, size: 18),
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => _QuoteReturnedDialog(
            rfq: rfq,
            bid: bid,
            vendorName: vendorName,
            currency: currency,
            estimated: estimated,
          ),
        ),
      ),
      // Taking a bidder off is only offered while they have not won -
      // un-inviting the winner is [clearRfqAward]'s job, which says what it
      // leaves standing.
      if (!won)
        IconButton(
          key: ValueKey('rfq_bid_remove_${rfq.id}_${bid.vendorId}'),
          visualDensity: VisualDensity.compact,
          tooltip: 'Take $vendorName off this package',
          icon: const Icon(Icons.close, size: 16),
          onPressed: () => provider.removeVendorFromRfq(rfq.id, bid.vendorId),
        ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: LayoutBuilder(
        builder: (context, box) {
          // [PHONE]: too narrow for the four columns side by side - the name
          // and the status were cut to a few letters. The vendor and the
          // buttons on one line, the figures under it, then the status, all
          // whole.
          if (box.maxWidth < _kBidRowStackBelow) {
            return Column(
              key: ValueKey('rfq_bid_stacked_${rfq.id}_${bid.vendorId}'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    marker,
                    Expanded(child: who(wrap: true)),
                    ...buttons,
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 22),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (bid.hasPrice) price,
                      if (_delta().isNotEmpty) delta,
                      if ((lowest || best) && !won) lowestTag,
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 22, top: 2),
                  child: when(wrap: true),
                ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              marker,
              Expanded(flex: 3, child: who(wrap: false)),
              SizedBox(width: 96, child: price),
              const SizedBox(width: 10),
              SizedBox(width: 92, child: delta),
              const SizedBox(width: 10),
              Expanded(flex: 2, child: when(wrap: false)),
              if ((lowest || best) && !won)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: lowestTag,
                ),
              ...buttons,
            ],
          );
        },
      ),
    );
  }
}

/// Below this width a quote row is stacked (see [_BidRow]): the four columns
/// and three buttons side by side need about this much to show the vendor and
/// the status whole.
const double _kBidRowStackBelow = 560;

/// What came back from ONE vendor on ONE package: when, for how much, under
/// what reference, what they promised — and the quote itself.
///
/// THE FIELDS ARE WHAT YOU COMPARE; THE PAPER IS WHAT YOU ARGUE FROM. The
/// fields are what somebody needs to read four quotes against each other and
/// against the job's own figure without opening any of them. The PDF settles
/// everything they cannot: what was actually quoted, at what lead time, with
/// which accessories.
///
/// ATTACHED HERE, IN ONE STEP. This dialog opens at the one moment somebody has
/// the quote in front of them - they are reading the figure off it as they type
/// it. Attaching it anywhere else is a second trip back to a file they have
/// already closed, which is a trip that does not get made; the PO learned the
/// same lesson (see [_AwardDialog]). Nothing is copied - the project stores
/// where the file IS. See [RfqBid.filePath].
class _QuoteReturnedDialog extends StatefulWidget {
  final ProjectRfq rfq;
  final RfqBid bid;
  final String vendorName;
  final String currency;

  /// What the job thinks this package comes to, shown under the amount so the
  /// comparison is on screen at the moment the figure is typed.
  final double estimated;

  const _QuoteReturnedDialog({
    required this.rfq,
    required this.bid,
    required this.vendorName,
    required this.currency,
    required this.estimated,
  });

  @override
  State<_QuoteReturnedDialog> createState() => _QuoteReturnedDialogState();
}

class _QuoteReturnedDialogState extends State<_QuoteReturnedDialog> {
  late final TextEditingController _amount = TextEditingController(
    text: widget.bid.amount > 0 ? widget.bid.amount.toStringAsFixed(2) : '',
  );
  late final TextEditingController _reference = TextEditingController(
    text: widget.bid.reference,
  );
  late final TextEditingController _notes = TextEditingController(
    text: widget.bid.notes,
  );
  late DateTime? _on = widget.bid.quotedOn ?? today();
  late DateTime? _expected = widget.bid.expectedOn;

  /// The quote document. Whatever is already on the bid is STORED (relative to
  /// the project where it could be); a fresh pick is absolute. Both go back
  /// through [AppStateProvider.setBidQuote] unchanged - it knows which is
  /// which and stores accordingly.
  late String _filePath = widget.bid.filePath;

  /// The quote read line by line (lib/quote_reader.dart), kept on save.
  late QuoteReading? _reading = widget.bid.reading;
  bool _busy = false;
  String _readError = '';

  /// Said when this PDF carries the same quote number as the one read
  /// before but a different total: a revised quote replacing the old one.
  String _readNote = '';

  bool get _isPdf =>
      path.extension(_filePath.trim()).toLowerCase() == '.pdf';

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final chosen = await pickVendorQuoteFile(widget.vendorName);
    if (chosen.isEmpty || !mounted) return;
    setState(() {
      _filePath = chosen;
      _readError = '';
      _readNote = '';
    });
    // Read it straight away: no AI, nothing leaves the machine.
    if (_isPdf) await _read();
  }

  Future<void> _read({bool ai = false}) async {
    final provider = context.read<AppStateProvider>();
    final abs = resolveVendorQuoteFile(provider, _filePath);
    setState(() {
      _busy = true;
      _readError = '';
    });
    try {
      final r = await readQuoteFile(abs, ai: ai);
      if (!mounted) return;
      final before = widget.bid.reading;
      final typed = double.tryParse(_amount.text.trim()) ?? 0;
      final figure = r.total ?? r.subtotal;
      setState(() {
        _reading = r;
        _readNote = before != null &&
                r.quoteNumber.isNotEmpty &&
                before.quoteNumber == r.quoteNumber &&
                before.fileName != r.fileName &&
                (before.bestTotal - r.bestTotal).abs() > 0.005
            ? 'Same quote number (${r.quoteNumber}) as ${before.fileName}, '
                  'which came to '
                  '${formatMoney(before.bestTotal, widget.currency)}. This '
                  'one comes to ${formatMoney(r.bestTotal, widget.currency)} '
                  'and replaces it when saved.'
            : '';
        // Fill what nobody has typed, or what the last reading filled.
        if (figure != null &&
            (typed <= 0 ||
                before != null && (typed - before.bestTotal).abs() < 0.005)) {
          _amount.text = figure.toStringAsFixed(2);
        }
        if (_reference.text.trim().isEmpty && r.quoteNumber.isNotEmpty) {
          _reference.text = r.quoteNumber;
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() => _readError = 'Could not read it: $e');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _save() {
    final provider = context.read<AppStateProvider>();
    provider.setBidQuote(
      widget.rfq.id,
      widget.bid.vendorId,
      quotedOn: _on,
      amount: double.tryParse(_amount.text.trim()) ?? 0,
      reference: _reference.text,
      filePath: _filePath,
      expectedOn: _expected,
      notes: _notes.text,
    );
    // The reading belongs to the PDF: no PDF, no reading.
    final keep = _filePath.trim().isEmpty ? null : _reading;
    if (_on != null && !identical(keep, widget.bid.reading)) {
      provider.setBidReading(widget.rfq.id, widget.bid.vendorId, keep);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey('vendor_quote_dialog'),
      title: Text('${widget.vendorName} on ${widget.rfq.name}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('vendor_quote_date'),
                      icon: const Icon(Icons.event, size: 18),
                      label: Text(
                        _on == null
                            ? 'Pick the day it came back'
                            : 'Came back ${formatScheduleDate(_on!)}',
                      ),
                      onPressed: () async {
                        final picked = await showProjectDatePicker(
                          context,
                          initial: _on,
                          title: 'The day the quote came back',
                        );
                        if (picked?.date != null) {
                          setState(() => _on = picked!.date);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  // WHAT THEY PROMISED, beside the money because it is the
                  // other half of the same decision. A quote four hundred
                  // cheaper that arrives after the deadline is not cheaper.
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('vendor_quote_expected'),
                      icon: const Icon(Icons.local_shipping_outlined, size: 18),
                      label: Text(
                        _expected == null
                            ? 'Promised - optional'
                            : 'Promised ${formatScheduleDate(_expected!)}',
                      ),
                      onPressed: () async {
                        final picked = await showProjectDatePicker(
                          context,
                          initial: _expected,
                          title: 'What ${widget.vendorName} promised',
                        );
                        if (picked?.date != null) {
                          setState(() => _expected = picked!.date);
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('vendor_quote_amount'),
                controller: _amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Quoted',
                  prefixText: widget.currency,
                  helperText: widget.estimated > 0
                      ? 'The job estimates '
                            '${formatMoney(widget.estimated, widget.currency)} '
                            'for this package.'
                      : 'Blank when nobody has said. It is not zero.',
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('vendor_quote_ref'),
                controller: _reference,
                decoration: const InputDecoration(
                  labelText: 'Their quote number',
                  hintText: 'Q-88421',
                  helperText: 'What to say on the phone. Blank is fine.',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 12),
              // THE EXCLUSIONS. Two prices four hundred apart are the same
              // price when the cheaper one has left the mounts out, and until
              // there was a box for it that only ever lived in the covering
              // email.
              TextField(
                key: const ValueKey('vendor_quote_notes'),
                controller: _notes,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Exceptions and exclusions',
                  hintText: 'excludes freight; price holds 30 days',
                  helperText: 'What makes this quote not quite comparable.',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              // THE PAPER, at the one moment somebody has it in front of them
              // - the same place the order's own document is attached.
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('vendor_quote_attach'),
                      icon: const Icon(Icons.attach_file, size: 18),
                      label: Text(
                        _filePath.trim().isEmpty
                            ? 'Attach the quote (optional)'
                            : path.basename(_filePath.trim()),
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: _pickFile,
                    ),
                  ),
                  if (_filePath.trim().isNotEmpty) ...[
                    IconButton(
                      key: const ValueKey('vendor_quote_open'),
                      tooltip: 'Open it',
                      icon: const Icon(Icons.open_in_new, size: 18),
                      onPressed: () => openVendorQuoteFile(
                        context,
                        context.read<AppStateProvider>(),
                        stored: _filePath,
                        vendorName: widget.vendorName,
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('vendor_quote_detach'),
                      // The FILE is left where it is. This is a pointer at it,
                      // and deleting somebody's paperwork off their disk is
                      // not something a project file gets to do.
                      tooltip:
                          'Take the link off. The file itself is left alone.',
                      icon: const Icon(Icons.link_off, size: 18),
                      onPressed: () => setState(() {
                        _filePath = '';
                        _reading = null;
                        _readNote = '';
                        _readError = '';
                      }),
                    ),
                  ],
                ],
              ),
              // READ IT, line by line, so the Quotes tab can check it
              // against the package and rank it like for like.
              if (_isPdf) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('vendor_quote_read'),
                      icon: const Icon(Icons.document_scanner_outlined, size: 18),
                      label: Text(
                        _reading == null ? 'Read the quote' : 'Read it again',
                      ),
                      onPressed: _busy ? null : () => _read(),
                    ),
                    // THE AI IS THE BACKUP: offered only when the text reader
                    // could not make the lines add up, and only on a press,
                    // because it sends the vendor's PDF to Azure.
                    if (_readError.isNotEmpty ||
                        _reading != null && !_reading!.balances)
                      Tooltip(
                        message: quoteAiAvailable
                            ? 'Sends this PDF to Azure OpenAI to read'
                            : quoteAiMissing,
                        child: TextButton.icon(
                          key: const ValueKey('vendor_quote_read_ai'),
                          icon: const Icon(Icons.auto_awesome, size: 18),
                          label: const Text('Read with AI'),
                          onPressed: quoteAiAvailable && !_busy
                              ? () => _read(ai: true)
                              : null,
                        ),
                      ),
                    if (_busy)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                  ],
                ),
                if (_reading != null) ...[
                  const SizedBox(height: 6),
                  QuoteReadingSummary(
                    reading: _reading!,
                    currency: widget.currency,
                  ),
                ],
                if (_readNote.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    _readNote,
                    key: const ValueKey('vendor_quote_read_note'),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                if (_readError.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    _readError,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: errorTextOn(theme.colorScheme, theme.cardColor),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 12),
              Text(
                'Recording a quote changes no price on the job. The estimate '
                'stays what the parts say; this is what the vendor wants for '
                'them. The quote is linked where it sits - nothing is copied.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        // A NO-BID IS AN ANSWER. Without this button, a vendor who wrote back
        // to say no looks exactly like one who never replied, the package
        // never reads as fully quoted, and somebody chases them anyway.
        if (!widget.bid.declined)
          TextButton(
            key: const ValueKey('vendor_quote_declined'),
            onPressed: () {
              context.read<AppStateProvider>().setBidDeclined(
                widget.rfq.id,
                widget.bid.vendorId,
                true,
              );
              Navigator.of(context).pop();
            },
            child: const Text('They declined'),
          ),
        // Only when there IS one, so a first quote's dialog does not offer to
        // delete something that has never been recorded.
        if (widget.bid.quotedOn != null)
          TextButton(
            key: const ValueKey('vendor_quote_clear'),
            onPressed: () {
              context.read<AppStateProvider>().setBidQuote(
                widget.rfq.id,
                widget.bid.vendorId,
                quotedOn: null,
              );
              Navigator.of(context).pop();
            },
            child: const Text('No quote after all'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('vendor_quote_save'),
          onPressed: _on == null ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// AWARDING a package: which bid won, the PO number, the dates, and the
/// equipment that goes on it.
///
/// ============================================================================
///  ONE ACTION, FOUR FACTS
/// ============================================================================
///  Before this, ordering a package was three separate jobs on two screens:
///  raise the PO on the Deliveries pane, open it, tick nineteen parts. What
///  happened on real jobs is that the first two got done and the third did not,
///  which leaves a PO nobody can trace to any equipment and nineteen parts that
///  read on the timeline as things nobody has bought.
///
///  So it is one dialog. The parts default to THE WHOLE PACKAGE, because that
///  is what a purchase order almost always is; the count is on screen, and the
///  tick-list behind the PO is still there for the job where it was not.
///
///  THE WINNER IS PICKED HERE, from the bids, with the prices beside the names
///  - because the moment of awarding is the moment the choice is made, and a
///  dialog that made you remember which of four numbers was whose would send
///  somebody back to the table behind it.
///
///  ATTACHING THE ORDER IS OFFERED HERE, at the one moment somebody actually
///  has the PDF in front of them. See [ProjectPo.filePath].
class _AwardDialog extends StatefulWidget {
  final ProjectRfq rfq;
  final VendorPackage? package;
  final ProjectEstimate estimate;

  const _AwardDialog({
    required this.rfq,
    required this.package,
    required this.estimate,
  });

  @override
  State<_AwardDialog> createState() => _AwardDialogState();
}

class _AwardDialogState extends State<_AwardDialog> {
  late final TextEditingController _number = TextEditingController(
    text: widget.rfq.poNumber,
  );
  late final TextEditingController _amount = TextEditingController();
  late DateTime? _ordered = widget.rfq.awardedOn ?? today();
  DateTime? _expected;

  /// Who is being awarded. Opens on the cheapest priced bid — the answer often
  /// enough to save a click, never so often that it can be assumed, which is
  /// why it is a choice and not a default that gets applied silently.
  late String _vendorId =
      widget.rfq.awardedVendorId.isNotEmpty
      ? widget.rfq.awardedVendorId
      : (widget.rfq.lowestBid?.vendorId ??
            (widget.rfq.bids.isEmpty ? '' : widget.rfq.bids.first.vendorId));

  /// The document, absolute, until it is saved and stored relative.
  String _filePath = '';

  String _error = '';

  @override
  void initState() {
    super.initState();
    _amount.text = _openingAmount();
    _expected = widget.rfq.bidFor(_vendorId)?.expectedOn;
  }

  /// What the PO was raised for, to start with: the CHOSEN vendor's quote if
  /// there is one, otherwise what the job estimates the package at. Either is
  /// a better opening than an empty box, and both are editable.
  String _openingAmount() {
    final quoted = widget.rfq.bidFor(_vendorId)?.amount ?? 0;
    if (quoted > 0) return quoted.toStringAsFixed(2);
    final total = widget.package?.total ?? 0;
    return total > 0 ? total.toStringAsFixed(2) : '';
  }

  /// Switching the winner re-opens the amount and the promised date on THEIR
  /// numbers. Leaving the previous vendor's price in the box is how a PO ends
  /// up raised for what somebody else quoted.
  void _pickVendor(String id) {
    setState(() {
      _vendorId = id;
      _amount.text = _openingAmount();
      _expected = widget.rfq.bidFor(id)?.expectedOn;
    });
  }

  @override
  void dispose() {
    _number.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final name =
        context.read<AppStateProvider>().project.vendorById(_vendorId)?.name ??
        'the vendor';
    final picked = await pickFilesCompat(
      dialogTitle: 'Pick the order for $name',
    );
    final chosen = picked?.files.single.path;
    if (chosen == null || chosen.isEmpty) return;
    setState(() => _filePath = chosen);
  }

  void _save() {
    final provider = context.read<AppStateProvider>();
    final number = _number.text.trim();
    if (_vendorId.isEmpty) {
      setState(() => _error = 'Pick the vendor this is being awarded to.');
      return;
    }
    if (number.isEmpty) {
      setState(() => _error = 'An order needs a PO number.');
      return;
    }

    final lines = widget.package?.lines ?? const <MasterPartLine>[];
    final name = provider.project.vendorById(_vendorId)?.name ?? 'The vendor';
    final onIt = provider.awardRfq(
      widget.rfq.id,
      vendorId: _vendorId,
      poNumber: number,
      awardedOn: _ordered,
      expectedOn: _expected,
      amount: double.tryParse(_amount.text.trim()) ?? 0,
      // Stored relative to the project where it can be - the provider does
      // that, because only it knows where the project file is.
      filePath: _filePath.trim().isEmpty
          ? ''
          : BuildingProject.storePath(
              _filePath.trim(),
              provider.currentProjectPath,
            ),
      partKeys: [for (final l in lines) l.key],
      partNames: {for (final l in lines) l.key: l.description},
    );

    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    showTimedSnackBar(
      messenger,
      SnackBar(
        content: Text(
          onIt == 0
              ? '${widget.rfq.name} awarded to $name on $number.'
              : '${widget.rfq.name} awarded to $name on $number - $onIt part'
                    '${onIt == 1 ? '' : 's'} now say so, and the timeline says '
                    'they are bought.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.read<AppStateProvider>();
    final muted = theme.colorScheme.onSurfaceVariant;
    final lines = widget.package?.lines ?? const <MasterPartLine>[];
    final currency = widget.estimate.currency;
    final lowest = widget.rfq.lowestBid;
    final chosen = widget.rfq.bidFor(_vendorId);
    // "We did not take the lowest" is the decision that gets asked about, so
    // the dialog says it AT THE MOMENT IT IS TAKEN rather than leaving it to
    // be discovered from the log six months later.
    final notLowest =
        lowest != null &&
        chosen != null &&
        lowest.vendorId != _vendorId &&
        chosen.hasPrice;

    return AlertDialog(
      key: const ValueKey('vendor_ordered_dialog'),
      title: Text('Award ${widget.rfq.name}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // WHO WON, with the prices on the buttons.
              Text(
                'Awarded to',
                style: theme.textTheme.labelMedium?.copyWith(color: muted),
              ),
              const SizedBox(height: 6),
              Column(
                children: [
                  for (final b in widget.rfq.bids)
                    RadioListTile<String>(
                      key: ValueKey('award_pick_${b.vendorId}'),
                      value: b.vendorId,
                      // ignore: deprecated_member_use
                      groupValue: _vendorId,
                      // ignore: deprecated_member_use
                      onChanged: (v) => _pickVendor(v ?? ''),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              provider.project.vendorById(b.vendorId)?.name ??
                                  '(vendor removed)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            b.declined
                                ? 'declined'
                                : b.hasPrice
                                ? formatMoney(b.amount, currency)
                                : 'no quote in',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: b.hasPrice ? null : muted,
                              fontWeight: lowest?.vendorId == b.vendorId
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              if (notLowest) ...[
                const SizedBox(height: 4),
                Text(
                  'This is not the lowest quote - '
                  '${provider.project.vendorById(lowest.vendorId)?.name ?? 'another vendor'} '
                  'is ${formatMoney(chosen.amount - lowest.amount, currency)} '
                  'cheaper. The other quotes stay on the package, so the '
                  'choice can be explained later.',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('vendor_ordered_number'),
                controller: _number,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'PO number',
                  hintText: 'PO-1188',
                  helperText:
                      'The number finance uses. A number the job '
                      'already knows is reused rather than duplicated.',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('vendor_ordered_date'),
                      icon: const Icon(Icons.event, size: 18),
                      label: Text(
                        _ordered == null
                            ? 'Ordered - pick a day'
                            : 'Ordered ${formatScheduleDate(_ordered!)}',
                      ),
                      onPressed: () async {
                        final picked = await showProjectDatePicker(
                          context,
                          initial: _ordered,
                          title: 'The day the order went in',
                        );
                        if (picked?.date != null) {
                          setState(() => _ordered = picked!.date);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('vendor_ordered_expected'),
                      icon: const Icon(Icons.local_shipping_outlined, size: 18),
                      label: Text(
                        _expected == null
                            ? 'Promised - optional'
                            : 'Promised ${formatScheduleDate(_expected!)}',
                      ),
                      onPressed: () async {
                        final picked = await showProjectDatePicker(
                          context,
                          initial: _expected,
                          title: 'What the vendor promised for the order',
                        );
                        if (picked?.date != null) {
                          setState(() => _expected = picked!.date);
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('vendor_ordered_amount'),
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Raised for',
                  prefixText: currency,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              // WHAT IT BUYS. Said as a count and a total rather than as a
              // list: the list is nineteen rows and this is a confirmation,
              // not a picker. The PO's own tick-list is where a partial order
              // is dealt with, and the sentence says so.
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.04),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      lines.isEmpty
                          ? 'No parts are in this package.'
                          : '${lines.length} part'
                                '${lines.length == 1 ? '' : 's'} go on this PO '
                                '- ${formatMoney(widget.package!.total, currency)} '
                                'at the job\'s own prices.',
                      style: theme.textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      lines.isEmpty
                          ? 'The PO is still raised and the package still '
                                'reads as awarded; tick the equipment onto it '
                                'from the Deliveries pane.'
                          : 'Each of them will say it was bought on this '
                                'number, and will finally name a supplier. '
                                'Awarding only part of the package? Split '
                                'those lines onto a package of their own '
                                'first, and award each.',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              // THE PAPER, at the one moment somebody has it in front of them.
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('vendor_ordered_attach'),
                      icon: const Icon(Icons.attach_file, size: 18),
                      label: Text(
                        _filePath.isEmpty
                            ? 'Attach the order (optional)'
                            : path.basename(_filePath),
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: _pickFile,
                    ),
                  ),
                  if (_filePath.isNotEmpty)
                    IconButton(
                      key: const ValueKey('vendor_ordered_detach'),
                      tooltip: 'Do not attach anything',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => _filePath = ''),
                    ),
                ],
              ),
              if (_error.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  _error,
                  key: const ValueKey('vendor_ordered_error'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: errorTextOn(theme.colorScheme, theme.cardColor),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('vendor_ordered_save'),
          onPressed: _save,
          child: const Text('Award'),
        ),
      ],
    );
  }
}

/// The Packages pane, as slivers for the tab's one scroll view.
///
/// TWO LISTS, and the order of them is the argument. PACKAGES first, because
/// they are what the job is bought as and what every other pane groups by.
/// VENDORS second, as a plain directory: a company is a name and a phone
/// number now, and putting it first would suggest the job is organized by
/// supplier - which is exactly the assumption that made competing a package
/// impossible.
List<Widget> vendorsSlivers(BuildContext context, ProjectEstimate estimate) {
  final provider = context.read<AppStateProvider>();
  final theme = Theme.of(context);
  final rfqs = estimate.project.rfqs;
  final vendors = estimate.project.vendors;
  final conflicts = estimate.project.rfqConflicts;
  // THE SHARED DIRECTORY MINUS WHAT THIS JOB ALREADY HAS, matched on the
  // company name - see [AppStateProvider.vendorsOffProject].
  final offList = provider.vendorsOffProject;
  // THE MAKERS AND CATEGORIES ON THIS JOB, not the catalog's. A rule is only
  // ever worth writing about something the job actually has a part in - see
  // [_RulePickerDialog].
  final projectCategories = projectCategoryChoices(estimate);
  final projectManufacturers = projectManufacturerChoices(estimate);
  // Against the card's own error fill. The theme's title color is chosen for
  // a surface, and onErrorContainer is only the scheme's PREFERENCE — it fails
  // WCAG on 45 of this app's 180 theme/accent combinations.
  final conflictInk = foregroundOn(
    theme.colorScheme,
    theme.colorScheme.errorContainer,
  );

  return [
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
        child: Row(
          children: [
            FilledButton.tonalIcon(
              onPressed: () => provider.addProjectRfq(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add package'),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'A package is a set of parts bought together. Send it to as '
                'many vendors as you want quotes from, then award one - the '
                'winner is what finally names a supplier against each part. '
                'A part joins the FIRST package whose rules claim it, '
                'manufacturer rules before category rules, so drag a package '
                'up by its handle to give it priority.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
    // WHAT COMES BACK: any number of quote PDFs, each read, put on the
    // package and vendor it fits, and checked. Or just read into lines.
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (rfqs.isNotEmpty)
              FilledButton.tonalIcon(
                key: const ValueKey('project_add_quotes'),
                onPressed: () => addQuotesFromPdfs(context),
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Add quotes'),
              ),
            OutlinedButton.icon(
              key: const ValueKey('project_scan_quotes'),
              onPressed: () => showQuoteScanner(
                context,
                currency: estimate.currency,
                pick: true,
              ),
              icon: const Icon(Icons.document_scanner_outlined, size: 18),
              label: const Text('Scan quotes'),
            ),
          ],
        ),
      ),
    ),
    if (conflicts.isNotEmpty)
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Card(
            color: theme.colorScheme.errorContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Overlapping rules',
                    // Against the card's own fill. The theme's title color is
                    // chosen for a surface, and on an error container it is
                    // the wrong side of readable.
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: conflictInk,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final c in conflicts)
                    Text(
                      '${c.kind} "${c.rule}" is claimed by '
                      '${c.rfqs.map((r) => r.name).join(' and ')}. '
                      '${c.rfqs.first.name} wins.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: conflictInk,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    if (rfqs.isEmpty)
      const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(
            child: Text(
              'No packages yet.\n\n'
              'Add one per lot the job buys as a unit, and give it the '
              'manufacturers or the categories it covers.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      )
    else
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        // REORDERABLE, because the order is a rule rather than a preference:
        // it decides which package wins when two claim the same manufacturer.
        // Nudging one five places with an arrow button is five presses and
        // five re-reads of the list; dragging it is one gesture that shows the
        // answer while you are making it.
        sliver: SliverReorderableList(
          itemCount: rfqs.length,
          onReorderItem: provider.reorderProjectRfq,
          itemBuilder: (context, index) => _RfqCard(
            // Keyed by the PACKAGE, not the row. The list needs it to animate
            // a drag, and the card's own open/closed state has to travel with
            // the package rather than stay behind on the position it left.
            key: ValueKey(rfqs[index].id),
            index: index,
            rfq: rfqs[index],
            package: estimate.packageFor(rfqs[index].id),
            projectCategories: projectCategories,
            projectManufacturers: projectManufacturers,
            estimate: estimate,
            currency: estimate.currency,
            isFirst: index == 0,
            isLast: index == rfqs.length - 1,
          ),
        ),
      ),

    // --- the directory -------------------------------------------------------
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
        child: Row(
          children: [
            FilledButton.tonalIcon(
              onPressed: () => provider.addProjectVendor(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add vendor'),
            ),
            // THE SHARED DIRECTORY, one press away. A new job is seeded from
            // it already (see AppStateProvider._seedProjectVendors); this is
            // the way in for the job that was started before a company was
            // added to the list, and for the one somebody trimmed. It says
            // how many are on offer rather than just 'add', because the count
            // is what makes it worth pressing.
            //
            // IT OPENS A LIST RATHER THAN ADDING THE LIST. A shop with
            // nineteen suppliers on the share is not asking eleven of them to
            // quote a two-room refresh, and adding all of them so nine can be
            // deleted is not a shortcut. See [pickVendorsFromBook].
            if (offList.isNotEmpty) ...[
              const SizedBox(width: 8),
              OutlinedButton.icon(
                key: const ValueKey('add_saved_vendors'),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final added = await pickVendorsFromBook(context);
                  if (added == 0) return;
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        added == 1
                            ? '1 vendor added from the shared list.'
                            : '$added vendors added from the shared list.',
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.playlist_add, size: 18),
                label: Text(
                  offList.length == 1
                      ? 'Add a saved vendor'
                      : 'Add saved vendors (${offList.length})',
                ),
              ),
            ],
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                vendors.isEmpty
                    ? 'Vendors are the companies you ask to quote. Add one per '
                          'company, then invite it onto a package above. The '
                          'shared list on App Config is what a new job starts '
                          'with.'
                    : 'The companies that will be sent a quote for equipment '
                          'related to the current project.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
    SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      sliver: SliverList.builder(
        itemCount: vendors.length,
        itemBuilder: (context, index) => _VendorCard(
          key: ValueKey(vendors[index].id),
          vendor: vendors[index],
          estimate: estimate,
        ),
      ),
    ),
  ];
}

/// One package: its name, and — once opened — the terms, the quotes and the
/// rules that put parts in it.
///
/// CLOSED BY DEFAULT, showing the name, where the quotes have got to, and what
/// it is worth.
///
/// An open card is two text fields, a comparison table, two rule editors and a
/// notes box, and a job with six packages would be six of those stacked down a
/// page. The thing that screen is actually FOR is the ORDER — which package
/// claims a part first — and the order was the one thing you could not see,
/// because two never fitted on screen together. Collapsed, the whole list is
/// one screen and the priority is readable at a glance; the detail is one
/// press away for the one being worked on.
/// [PHONE]: the packages' order - which one claims a part first - as a list
/// of one line each, dragged by a finger-sized handle (or a long press
/// anywhere on the line). On a phone the cards themselves are too tall to
/// drag past one another. Changes apply as they are made.
Future<void> showRfqOrderSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => const _RfqOrderSheet(),
  );
}

class _RfqOrderSheet extends StatelessWidget {
  const _RfqOrderSheet();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.watch<AppStateProvider>();
    final rfqs = provider.project.rfqs;
    final muted = theme.colorScheme.onSurfaceVariant;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
              child: DialogTitle(
                Text('Package order', style: theme.textTheme.titleMedium),
                closeKey: const ValueKey('rfq_order_done'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'A part goes on the first package that claims it. Drag a '
                'package up to give it priority.',
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
            Flexible(
              child: ReorderableListView.builder(
                key: const ValueKey('rfq_order_list'),
                shrinkWrap: true,
                buildDefaultDragHandles: false,
                itemCount: rfqs.length,
                onReorderItem: provider.reorderProjectRfq,
                itemBuilder: (context, i) {
                  final rfq = rfqs[i];
                  return ReorderableDelayedDragStartListener(
                    key: ValueKey('rfq_order_${rfq.id}'),
                    index: i,
                    child: Material(
                      color: Colors.transparent,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          children: [
                            ReorderableDragStartListener(
                              key: ValueKey('rfq_order_handle_${rfq.id}'),
                              index: i,
                              child: SizedBox(
                                width: 48,
                                height: 52,
                                child: Icon(
                                  Icons.drag_indicator,
                                  size: 26,
                                  color: muted,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 28,
                              child: Text(
                                '${i + 1}',
                                style: theme.textTheme.labelLarge
                                    ?.copyWith(color: muted),
                              ),
                            ),
                            Expanded(
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 10),
                                child: Text(
                                  rfq.name,
                                  style: theme.textTheme.bodyLarge,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _RfqCard extends StatefulWidget {
  final int index;
  final ProjectRfq rfq;
  final VendorPackage? package;

  /// Every category the job's own parts fall into, with how many parts each
  /// claims - what the category picker offers.
  final List<({String name, int count})> projectCategories;

  /// Every manufacturer the job buys from, with how many parts each one makes
  /// - what the manufacturer picker offers.
  final List<({String name, int count})> projectManufacturers;

  /// The whole priced job. The quote strip needs it: a quote is only readable
  /// against what the job thought the package was worth, and awarding has to
  /// know which parts go on the PO.
  final ProjectEstimate estimate;

  final String currency;
  final bool isFirst;
  final bool isLast;

  const _RfqCard({
    super.key,
    required this.index,
    required this.rfq,
    required this.package,
    required this.projectCategories,
    required this.projectManufacturers,
    required this.estimate,
    required this.currency,
    required this.isFirst,
    required this.isLast,
  });

  @override
  State<_RfqCard> createState() => _RfqCardState();
}

class _RfqCardState extends State<_RfqCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final provider = context.read<AppStateProvider>();
    final theme = Theme.of(context);
    final facets = provider.catalogFacets;
    final rfq = widget.rfq;
    final package = widget.package;
    final currency = widget.currency;
    final isFirst = widget.isFirst;
    final isLast = widget.isLast;
    final winner = provider.project.vendorById(rfq.awardedVendorId);

    final tint = projectRfqColor(rfq);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      // The card wears the package's color, so this list and the parts list
      // are visibly the same four orders rather than two lists that have to be
      // cross-referenced by name.
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: tint.withValues(alpha: 0.85), width: 1.4),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // THE ROW THAT IS ALWAYS THERE. Everything below it is behind the
            // toggle.
            // A PHONE splits the row: the name with its controls, and what
            // the quotes have got to on a line under it. In one row the
            // count and total ran off the right edge.
            if (MediaQuery.sizeOf(context).width < 600) ...[
              Row(
                children: [
                // [PHONE]: the order is set in a list of one line per package
                // (showRfqOrderSheet). An open card is taller than the
                // screen, and dragging it past the others by a 20-point
                // handle did not work with a finger.
                IconButton(
                  key: ValueKey('rfq_drag_${rfq.id}'),
                  tooltip: 'Change which package claims a part first',
                  constraints:
                      const BoxConstraints(minWidth: 44, minHeight: 44),
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    Icons.drag_indicator,
                    size: 24,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  onPressed: () => showRfqOrderSheet(context),
                ),
                // The position, because it IS the rule. A list whose order
                // decides the answer should say what the order is rather than
                // leave it to be counted.
                SizedBox(
                  width: 26,
                  child: Text(
                    '${widget.index + 1}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Tooltip(
                  message: rfq.color == null
                      ? 'Color: from the name. Press to choose one.'
                      : 'Color: chosen. Press to change it.',
                  child: InkWell(
                    key: ValueKey('rfq_color_${rfq.id}'),
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => showRfqColorDialog(context, rfq),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: tint,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: theme.dividerColor,
                            width: 0.5,
                          ),
                        ),
                        // An assigned color says so. Without it there is no
                        // way to tell the color somebody chose from the one
                        // the name happened to give — and the difference
                        // matters the moment a package is renamed.
                        child: rfq.color == null
                            ? null
                            : Icon(
                                Icons.edit,
                                size: 10,
                                color:
                                    ThemeData.estimateBrightnessForColor(
                                          tint,
                                        ) ==
                                        Brightness.dark
                                    ? Colors.white
                                    : Colors.black87,
                              ),
                      ),
                    ),
                  ),
                ),
                // The open/close arrow here; the name is on a line of its
                // own below, where it has the card's whole width.
                Expanded(
                  child: InkWell(
                    key: ValueKey('rfq_toggle_arrow_${rfq.id}'),
                    onTap: () => setState(() => _open = !_open),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Icon(
                          _open ? Icons.expand_less : Icons.expand_more,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ),
                // Kept beside the handle rather than replaced by it: a drag is
                // the fast way and not the only way, and these are the two
                // that work from a keyboard.
                IconButton(
                  tooltip: 'Higher priority',
                  icon: const Icon(Icons.arrow_upward, size: 18),
                  onPressed: isFirst
                      ? null
                      : () => provider.moveProjectRfq(rfq.id, -1),
                ),
                IconButton(
                  tooltip: 'Lower priority',
                  icon: const Icon(Icons.arrow_downward, size: 18),
                  onPressed: isLast
                      ? null
                      : () => provider.moveProjectRfq(rfq.id, 1),
                ),
                IconButton(
                  tooltip: 'Remove this package and every tag pointing at it',
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: () => provider.removeProjectRfq(rfq.id),
                ),
                ],
              ),
              // [PHONE]: THE NAME, WHOLE. Beside the handle, the position,
              // the color and three buttons it had a third of the width and
              // was cut off ("Extron Direc..."); here it wraps instead.
              InkWell(
                key: ValueKey('rfq_toggle_${rfq.id}'),
                onTap: () => setState(() => _open = !_open),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 4, 8),
                  child: Text(
                    // AWARDED READS AS THE VENDOR. Once a package is won,
                    // "who is supplying this" is the question being asked of
                    // the row, and the package name is the subtitle to it.
                    winner == null ? rfq.name : '${winner.name} - ${rfq.name}',
                    key: ValueKey('rfq_name_${rfq.id}'),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                // WHERE THE QUOTES HAVE GOT TO, on the row that is always
                // there. A collapsed list of six packages has to answer "which
                // of these are we waiting on" without any of them being
                // opened - see [VendorRfqChip].
                VendorRfqChip(rfq: rfq, awardedVendorName: winner?.name ?? ''),
                // THE COUNT IS THE WAY TO THE ROWS IT COUNTS. This said
                // "19 lines - $18,400" and did nothing, which left the obvious
                // next question - WHICH nineteen - to be answered by going to
                // the Parts pane and finding this package's chip by hand.
                // Pressing it now opens the master list already narrowed to
                // exactly the parts this figure was added up from. See
                // [AppStateProvider.requestedPartsVendorFilter].
                if (package != null)
                  ActionChip(
                    key: ValueKey('rfq_package_parts_${rfq.id}'),
                    avatar: const Icon(Icons.list_alt, size: 16),
                    tooltip:
                        'Show these '
                        '${package.lines.length} part'
                        '${package.lines.length == 1 ? '' : 's'} on the '
                        'Equipment list',
                    label: Text(
                      '${package.lines.length} lines  ·  '
                      '${formatMoney(package.total, currency)}',
                    ),
                    onPressed: () => provider.requestProjectPane(
                      'parts',
                      partsVendorFilter: rfq.id,
                    ),
                  ),
                  ],
                ),
              ),
            ] else
            Row(
              children: [
                ReorderableDragStartListener(
                  key: ValueKey('rfq_drag_${rfq.id}'),
                  index: widget.index,
                  child: Tooltip(
                    message: 'Drag to change which package claims a part first',
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Icon(
                        Icons.drag_indicator,
                        size: 20,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                // The position, because it IS the rule. A list whose order
                // decides the answer should say what the order is rather than
                // leave it to be counted.
                SizedBox(
                  width: 26,
                  child: Text(
                    '${widget.index + 1}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Tooltip(
                  message: rfq.color == null
                      ? 'Color: from the name. Press to choose one.'
                      : 'Color: chosen. Press to change it.',
                  child: InkWell(
                    key: ValueKey('rfq_color_${rfq.id}'),
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => showRfqColorDialog(context, rfq),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: tint,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: theme.dividerColor,
                            width: 0.5,
                          ),
                        ),
                        // An assigned color says so. Without it there is no
                        // way to tell the color somebody chose from the one
                        // the name happened to give — and the difference
                        // matters the moment a package is renamed.
                        child: rfq.color == null
                            ? null
                            : Icon(
                                Icons.edit,
                                size: 10,
                                color:
                                    ThemeData.estimateBrightnessForColor(
                                          tint,
                                        ) ==
                                        Brightness.dark
                                    ? Colors.white
                                    : Colors.black87,
                              ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: InkWell(
                    key: ValueKey('rfq_toggle_${rfq.id}'),
                    onTap: () => setState(() => _open = !_open),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Icon(
                            _open ? Icons.expand_less : Icons.expand_more,
                            size: 18,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              // AWARDED READS AS THE VENDOR. Once a package is
                              // won, "who is supplying this" is the question
                              // being asked of the row, and the package name
                              // is the subtitle to it.
                              winner == null
                                  ? rfq.name
                                  : '${winner.name} - ${rfq.name}',
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // A closed card still has to say what the package CLAIMS -
                // otherwise the collapsed list is a list of names and the
                // priority order is unreadable for a different reason.
                if (!_open) ...[
                  Flexible(
                    child: Text(
                      [
                        ...rfq.manufacturers,
                        ...rfq.categories,
                      ].take(4).join(', '),
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                // WHERE THE QUOTES HAVE GOT TO, on the row that is always
                // there. A collapsed list of six packages has to answer "which
                // of these are we waiting on" without any of them being
                // opened - see [VendorRfqChip].
                VendorRfqChip(rfq: rfq, awardedVendorName: winner?.name ?? ''),
                // THE COUNT IS THE WAY TO THE ROWS IT COUNTS. This said
                // "19 lines - $18,400" and did nothing, which left the obvious
                // next question - WHICH nineteen - to be answered by going to
                // the Parts pane and finding this package's chip by hand.
                // Pressing it now opens the master list already narrowed to
                // exactly the parts this figure was added up from. See
                // [AppStateProvider.requestedPartsVendorFilter].
                if (package != null)
                  ActionChip(
                    key: ValueKey('rfq_package_parts_${rfq.id}'),
                    avatar: const Icon(Icons.list_alt, size: 16),
                    tooltip:
                        'Show these '
                        '${package.lines.length} part'
                        '${package.lines.length == 1 ? '' : 's'} on the '
                        'Equipment list',
                    label: Text(
                      '${package.lines.length} lines  ·  '
                      '${formatMoney(package.total, currency)}',
                    ),
                    onPressed: () => provider.requestProjectPane(
                      'parts',
                      partsVendorFilter: rfq.id,
                    ),
                  ),
                // Kept beside the handle rather than replaced by it: a drag is
                // the fast way and not the only way, and these are the two
                // that work from a keyboard.
                IconButton(
                  tooltip: 'Higher priority',
                  icon: const Icon(Icons.arrow_upward, size: 18),
                  onPressed: isFirst
                      ? null
                      : () => provider.moveProjectRfq(rfq.id, -1),
                ),
                IconButton(
                  tooltip: 'Lower priority',
                  icon: const Icon(Icons.arrow_downward, size: 18),
                  onPressed: isLast
                      ? null
                      : () => provider.moveProjectRfq(rfq.id, 1),
                ),
                IconButton(
                  tooltip: 'Remove this package and every tag pointing at it',
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: () => provider.removeProjectRfq(rfq.id),
                ),
              ],
            ),
            if (!_open)
              const SizedBox.shrink()
            else ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: LiveTextField(
                      fieldId: 'rfq_title_${rfq.id}',
                      initial: rfq.title,
                      label: 'Package',
                      hint: 'Displays and mounts',
                      onChanged: (v) =>
                          provider.updateProjectRfq(rfq.copyWith(title: v)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // WHEN QUOTES ARE WANTED BACK, on the request itself. A due
                  // date that lives in somebody's diary is not a due date.
                  Expanded(
                    flex: 2,
                    child: OutlinedButton.icon(
                      key: ValueKey('rfq_due_${rfq.id}'),
                      icon: const Icon(Icons.event_available, size: 18),
                      label: Text(
                        rfq.dueBy == null
                            ? 'Quotes due - optional'
                            : 'Due ${formatScheduleDate(rfq.dueBy!)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: () async {
                        final picked = await showProjectDatePicker(
                          context,
                          initial: rfq.dueBy,
                          title: 'When quotes are wanted back',
                        );
                        if (picked?.date == null) return;
                        provider.updateProjectRfq(
                          rfq.copyWith(dueBy: picked!.date),
                        );
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              VendorRfqStrip(
                rfq: rfq,
                package: package,
                estimate: widget.estimate,
              ),
              const SizedBox(height: 8),
              _RuleEditor(
                label: 'Manufacturers',
                hint: 'Extron',
                helper:
                    'Every part by these makers goes in this package. '
                    'Matched exactly - checked before the category rules.',
                values: rfq.manufacturers,
                suggestions: facets.manufacturers,
                // TICKED, NOT TYPED, the same way the categories are. A maker
                // rule is matched EXACTLY, so 'Extron Electronics' against a
                // catalog that says 'Extron' claims nothing and says nothing
                // about it. See [_RulePickerDialog].
                choices: widget.projectManufacturers,
                chooseLabel: 'Pick from the job',
                pickNoun: 'manufacturer',
                pickOffNote: 'no part on this job is by them',
                pickKeyPrefix: 'vendor_manufacturer',
                onChanged: (v) => provider.updateProjectRfq(
                  rfq.copyWith(manufacturers: v),
                ),
              ),
              const SizedBox(height: 8),
              _RuleEditor(
                label: 'Categories',
                hint: 'Camera',
                helper:
                    'Matches finer categories too - "Camera" claims '
                    '"Camera - PTZ". Checked after the manufacturer rules.',
                values: rfq.categories,
                suggestions: facets.categories,
                // TICKED, NOT TYPED. See [_RulePickerDialog]: on a real job
                // this is a dozen boxes off a list, and typing a dozen exact
                // strings is a dozen chances to write one that matches nothing.
                choices: widget.projectCategories,
                chooseLabel: 'Pick from the job',
                pickNoun: 'category',
                pickOffNote: 'no part on this job is in it',
                pickKeyPrefix: 'vendor_category',
                onChanged: (v) =>
                    provider.updateProjectRfq(rfq.copyWith(categories: v)),
              ),
              const SizedBox(height: 8),
              LiveTextField(
                fieldId: 'rfq_scope_${rfq.id}',
                initial: rfq.scope,
                label: 'Terms on the quote request',
                maxLines: 2,
                onChanged: (v) =>
                    provider.updateProjectRfq(rfq.copyWith(scope: v)),
              ),
              // OUR OWN PRICES ON A SHEET GOING TO COMPETITORS. Off by default
              // once more than one vendor is bidding, and switchable either
              // way because there are real reasons for both - see
              // [ProjectRfq.showEstimate].
              SwitchListTile(
                key: ValueKey('rfq_show_estimate_${rfq.id}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: rfq.sendsEstimate,
                onChanged: (v) => provider.updateProjectRfq(
                  rfq.copyWith(showEstimate: v),
                ),
                title: Text(
                  'Put our own estimate on the request',
                  style: theme.textTheme.bodyMedium,
                ),
                subtitle: Text(
                  rfq.showEstimate == null
                      ? rfq.isCompetitive
                            ? 'Off, because ${rfq.bids.length} vendors are '
                                  'bidding this - our figure would anchor all '
                                  'of them.'
                            : 'On, because only one vendor is quoting it.'
                      : rfq.sendsEstimate
                      ? 'On. Every bidder sees what the job holds for these '
                            'lines.'
                      : 'Off. The request goes out with the price columns '
                            'blank.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One company in the directory: its name, who to write to, and what it is
/// bidding.
///
/// A SMALL CARD, on purpose. A vendor holds no rules, no dates and no money any
/// more; everything that used to make this the biggest card on the pane moved
/// to the package. What is left is a contact and a summary of where this
/// company stands on the job, which is worth one line each.
class _VendorCard extends StatelessWidget {
  final ProjectVendor vendor;
  final ProjectEstimate estimate;

  const _VendorCard({super.key, required this.vendor, required this.estimate});

  @override
  Widget build(BuildContext context) {
    final provider = context.read<AppStateProvider>();
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final bidding = estimate.project.rfqsFor(vendor.id);
    final won = estimate.project.rfqsAwardedTo(vendor.id);

    final nameField = LiveTextField(
      fieldId: 'vendor_name_${vendor.id}',
      initial: vendor.name,
      label: 'Vendor',
      onChanged: (v) => provider.updateProjectVendor(vendor.copyWith(name: v)),
    );
    final contactField = LiveTextField(
      fieldId: 'vendor_contact_${vendor.id}',
      initial: vendor.contact,
      label: 'Contact',
      hint: 'who the request goes to',
      onChanged: (v) =>
          provider.updateProjectVendor(vendor.copyWith(contact: v)),
    );
    final notesField = LiveTextField(
      fieldId: 'vendor_notes_${vendor.id}',
      expandable: true,
      initial: vendor.notes,
      label: 'Notes',
      hint: 'account number, how they are to deal with',
      onChanged: (v) => provider.updateProjectVendor(vendor.copyWith(notes: v)),
    );
    // WHERE THIS COMPANY STANDS ON THE JOB, in one line. Bidding two and
    // holding one is the whole answer, and it is the only thing a vendor row
    // can now say that the packages above do not.
    final standing = Text(
      bidding.isEmpty
          ? 'not on any package'
          : won.isEmpty
          ? 'bidding ${bidding.length}'
          : 'bidding ${bidding.length}, won ${won.length}',
      textAlign: TextAlign.right,
      style: theme.textTheme.bodySmall?.copyWith(color: muted),
    );
    final remove = IconButton(
      key: ValueKey('vendor_delete_${vendor.id}'),
      tooltip: won.isEmpty
          ? 'Remove this company and every bid it has on this job'
          : 'Remove this company. Its ${won.length} award'
                '${won.length == 1 ? '' : 's'} '
                '${won.length == 1 ? 'is' : 'are'} taken back; the '
                'purchase orders stay.',
      icon: const Icon(Icons.delete_outline, size: 18),
      onPressed: () => provider.removeProjectVendor(vendor.id),
    );

    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        // NARROW - an iPad held upright, a phone: the three boxes one under
        // another and the standing and trash can on a line of their own. In
        // one row the trash can was pushed off the right-hand edge.
        child: LayoutBuilder(builder: (context, box) {
          if (box.maxWidth < 720) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                nameField,
                const SizedBox(height: 6),
                contactField,
                const SizedBox(height: 6),
                notesField,
                Row(
                  children: [
                    Expanded(child: standing),
                    remove,
                  ],
                ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(flex: 2, child: nameField),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: contactField),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: notesField),
              const SizedBox(width: 12),
              SizedBox(width: 150, child: standing),
              remove,
            ],
          );
        }),
      ),
    );
  }
}

/// Every maker or category the job's own parts carry, with how many parts each
/// holds, most-used first.
///
/// [field] pulls the string off a line - its manufacturer or its category.
/// Both lists are built the same way and for the same reason; see
/// [projectManufacturerChoices] for why it is the JOB's and not the catalog's.
List<({String name, int count})> _projectFacetChoices(
  ProjectEstimate estimate,
  String Function(MasterPartLine) field,
) {
  final counts = <String, int>{};
  final spelling = <String, String>{};
  for (final line in estimate.master) {
    final name = field(line).trim();
    if (name.isEmpty) continue;
    final key = name.toLowerCase();
    counts[key] = (counts[key] ?? 0) + 1;
    spelling.putIfAbsent(key, () => name);
  }
  return [
    for (final entry in counts.entries)
      (name: spelling[entry.key]!, count: entry.value),
  ]..sort((a, b) {
    final byCount = b.count.compareTo(a.count);
    return byCount != 0
        ? byCount
        : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
}

/// Every manufacturer the job actually buys from, with how many parts each
/// one makes, most-used first — what the manufacturer tick-list offers.
///
/// THE JOB'S MAKERS AND NOT THE CATALOG'S, for the same reason the categories
/// are. The catalog knows a hundred manufacturers; this job buys from seven,
/// and a rule naming one of the other ninety-three claims nothing and says
/// nothing. The count is what makes it readable as a decision - "Extron (24)"
/// against "Middle Atlantic (1)" is the difference between the order this
/// vendor is really quoting and a bracket somebody added by accident.
///
/// A manufacturer rule is matched EXACTLY, which is what makes ticking so much
/// better than typing here: 'Extron Electronics' against a catalog that says
/// 'Extron' claims nothing, and nothing on screen would say so.
List<({String name, int count})> projectManufacturerChoices(
  ProjectEstimate estimate,
) => _projectFacetChoices(estimate, (line) => line.manufacturer);

/// Every category the job's own parts fall into, with how many parts each
/// holds, most-used first.
///
/// THE JOB'S CATEGORIES AND NOT THE CATALOG'S. The catalog knows two thousand
/// products in thirty categories; this job has parts in six of them, and a
/// vendor rule about the other twenty-four claims nothing and says nothing.
/// The count is what makes the list readable as a decision - "Display (18)"
/// against "Screen (2)" is the difference between the order this vendor is
/// really quoting and a line somebody added by accident.
List<({String name, int count})> projectCategoryChoices(
  ProjectEstimate estimate,
) => _projectFacetChoices(estimate, (line) => line.category);

/// The tick-list a vendor's rules — manufacturers OR categories — are set from.
///
/// ============================================================================
///  SIX BOXES, NOT SIX EXACT STRINGS
/// ============================================================================
///  A rule is matched exactly (a category also by prefix - see
///  [ProjectVendor.quotesCategory] and [ProjectVendor.quotesManufacturer]),
///  which makes typing one the worst possible way to write it: "Cameras"
///  against a catalog that says "Camera", or "Extron Electronics" against a
///  catalog that says "Extron", is a rule that claims nothing, and there is
///  nothing anywhere on the screen to say so. The autocomplete underneath
///  helped and only after you had typed enough of the word for it to appear.
///
///  What people actually do on a live job is read down the list of what is
///  being bought and say "that lot is Extron's, that lot is the AV reseller's".
///  That is a tick-list, so this is one: every maker or category the job has,
///  how many parts each claims, and a box.
///
///  THE TYPED ROUTE SURVIVES. A rule for something no part on the job has yet
///  is a real thing to want - the job is not finished, and a vendor is often
///  set up before the rooms are drawn - so anything the vendor already claims
///  that the job has no parts for is carried at the bottom of the list, ticked,
///  under a heading that says what it is. Unticking one is how it goes; the box
///  on the card is how another is added.
class _RulePickerDialog extends StatefulWidget {
  final String title;
  final List<({String name, int count})> choices;
  final List<String> selected;

  /// What one line of the list IS, in a sentence - 'category', 'manufacturer'.
  final String noun;

  /// What a row of the already-written block says about itself: 'no part on
  /// this job is in it' reads for a category and not for a maker.
  final String offNote;

  /// The stem every key on this dialog is built from, so the two pickers are
  /// separately addressable.
  final String keyPrefix;

  const _RulePickerDialog({
    required this.title,
    required this.choices,
    required this.selected,
    required this.noun,
    required this.offNote,
    required this.keyPrefix,
  });

  @override
  State<_RulePickerDialog> createState() => _RulePickerDialogState();
}

class _RulePickerDialogState extends State<_RulePickerDialog> {
  /// Lower-cased, because a rule is matched case-insensitively and a set that
  /// held both spellings would tick one box and write two rules.
  late final Set<String> _checked = {
    for (final v in widget.selected) v.trim().toLowerCase(),
  };

  /// What this vendor claims that the job has no parts in - see the note on
  /// the class. Worked out once: the choices do not change while the dialog is
  /// open, and neither does what was already written.
  late final List<String> _offList = [
    for (final v in widget.selected)
      if (!widget.choices.any(
        (c) => c.name.toLowerCase() == v.trim().toLowerCase(),
      ))
        v.trim(),
  ];

  bool _isChecked(String name) => _checked.contains(name.trim().toLowerCase());

  void _toggle(String name, bool on) => setState(() {
    final key = name.trim().toLowerCase();
    if (on) {
      _checked.add(key);
    } else {
      _checked.remove(key);
    }
  });

  /// What comes back out. Built from the DISPLAYED spellings rather than from
  /// the lower-cased keys: a rule is written into the project file and read by
  /// a person, and 'usb interface' is not what the catalog calls it.
  List<String> get _result => [
    for (final c in widget.choices)
      if (_isChecked(c.name)) c.name,
    for (final v in _offList)
      if (_isChecked(v)) v,
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final chosen = _result.length;

    return AlertDialog(
      key: ValueKey('${widget.keyPrefix}_picker'),
      title: Text('${widget.title} this vendor quotes'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.choices.isEmpty
                  ? 'This job has no parts with a ${widget.noun} on them yet. '
                        'Draw a room, or type a rule on the card behind this.'
                  : 'Every ${widget.noun} on this job, and how many parts each '
                        'one claims. A part goes to the FIRST vendor whose '
                        'rules claim it, so two vendors ticking the same box '
                        'is decided by the order of the list behind this.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final c in widget.choices)
                    CheckboxListTile(
                      key: ValueKey('${widget.keyPrefix}_${c.name}'),
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _isChecked(c.name),
                      onChanged: (v) => _toggle(c.name, v ?? false),
                      title: Text(c.name),
                      subtitle: Text(
                        '${c.count} part${c.count == 1 ? '' : 's'} on the job',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ),
                  if (_offList.isNotEmpty) ...[
                    const Divider(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        'ALREADY WRITTEN, WITH NOTHING ON THE JOB IT CLAIMS',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: muted,
                        ),
                      ),
                    ),
                    for (final v in _offList)
                      CheckboxListTile(
                        key: ValueKey('${widget.keyPrefix}_off_$v'),
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _isChecked(v),
                        onChanged: (on) => _toggle(v, on ?? false),
                        title: Text(v),
                        subtitle: Text(
                          widget.offNote,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: ValueKey('${widget.keyPrefix}_picker_save'),
          onPressed: () => Navigator.of(context).pop(_result),
          child: Text(
            chosen == 0 ? 'Claim nothing' : 'Claim $chosen',
          ),
        ),
      ],
    );
  }
}

/// A list of rule strings as removable chips, with an autocomplete to add one.
///
/// The autocomplete draws on the catalog rather than being free text with a
/// hint, because a rule is matched EXACTLY: "Extron Electronics" typed into a
/// catalog that says "Extron" is a rule that silently matches nothing, and
/// nothing about the screen would say so.
class _RuleEditor extends StatefulWidget {
  final String label;
  final String hint;
  final String helper;
  final List<String> values;
  final List<String> suggestions;

  /// What a TICK-LIST would offer, with how many of the job's parts each
  /// choice claims. Empty leaves the button off and the editor is type-only,
  /// which is right for a rule with no closed set behind it.
  final List<({String name, int count})> choices;

  /// What that button reads.
  final String chooseLabel;

  /// What one line of the tick-list IS - 'category', 'manufacturer'. Only read
  /// when [choices] is non-empty; see [_RulePickerDialog].
  final String pickNoun;

  /// What the tick-list says about a rule the job has no parts for.
  final String pickOffNote;

  /// The stem the tick-list's keys are built from.
  final String pickKeyPrefix;

  final ValueChanged<List<String>> onChanged;

  const _RuleEditor({
    required this.label,
    required this.hint,
    required this.helper,
    required this.values,
    required this.suggestions,
    required this.onChanged,
    this.choices = const [],
    this.chooseLabel = 'Pick',
    this.pickNoun = 'rule',
    this.pickOffNote = 'no part on this job matches it',
    this.pickKeyPrefix = 'vendor_rule',
  });

  @override
  State<_RuleEditor> createState() => _RuleEditorState();
}

/// ADDING RULES IS A RUN, NOT A SINGLE ACT. Nobody gives a vendor one
/// category; they give it six, one after another, off a list they are reading.
///
/// So the box has to survive its own success. Three things used to go wrong the
/// moment a value was added, all of them because adding one rebuilds the whole
/// tab underneath it:
///
///   * The field was rebuilt from scratch. It sits in a Wrap AFTER the chips,
///     so adding one moved it a position along and Flutter matched it to the
///     chip that had taken its place — new controller, new focus node, cleared
///     text, closed list. Its state is owned here now, and the box is keyed.
///   * The focus went with it, so the next value meant reaching for the mouse.
///     Focus is put straight back.
///   * The new chip pushed the box down a row, and on a card near the bottom
///     of a long list of vendors that is a box that has left the screen. It is
///     scrolled back into view after every add.
class _RuleEditorState extends State<_RuleEditor> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();

  /// What the field itself is, for scrolling it back into view — the widget
  /// tree above it is rebuilt on every add, so a context captured in build
  /// would be a context that has gone.
  final GlobalKey _fieldKey = GlobalKey();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Takes one value, then puts the box back where it was, ready for the next.
  void _add(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    if (widget.values.any((v) => v.toLowerCase() == trimmed.toLowerCase())) {
      _controller.clear();
      return;
    }
    widget.onChanged([...widget.values, trimmed]);
    _controller.clear();
    // After the frame the new chip lands in: the box has moved by then, and
    // scrolling to where it used to be would scroll to the wrong place.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      final box = _fieldKey.currentContext;
      if (box != null) {
        Scrollable.ensureVisible(
          box,
          alignment: 0.5,
          duration: const Duration(milliseconds: 150),
        );
      }
    });
  }

  /// Opens the tick-list, and takes back whatever came out of it.
  ///
  /// The dialog owns the whole set rather than adding to it: unticking is as
  /// much of the job as ticking, and a picker that could only add would leave
  /// the deleting to the chips it just filled the row with.
  Future<void> _pick() async {
    final chosen = await showDialog<List<String>>(
      context: context,
      builder: (_) => _RulePickerDialog(
        title: widget.label,
        choices: widget.choices,
        selected: widget.values,
        noun: widget.pickNoun,
        offNote: widget.pickOffNote,
        keyPrefix: widget.pickKeyPrefix,
      ),
    );
    if (chosen == null) return;
    widget.onChanged(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unused = [
      for (final s in widget.suggestions)
        if (!widget.values.any((v) => v.toLowerCase() == s.toLowerCase())) s,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label,
          style: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          widget.helper,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        // THE LIST, IN ONE PLACE, WITH TICKS. The type-in box below is still
        // here and still takes anything - a rule for a maker or a category no
        // part on this job has yet is a legitimate thing to write - but it is
        // no longer the only way in. See [_RulePickerDialog].
        if (widget.choices.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: ValueKey('rule_pick_${widget.label}'),
              icon: const Icon(Icons.checklist, size: 18),
              label: Text(widget.chooseLabel),
              onPressed: _pick,
            ),
          ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final v in widget.values)
              InputChip(
                key: ValueKey('rule_chip_${widget.label}_$v'),
                label: Text(v),
                onDeleted: () => widget.onChanged([
                  for (final x in widget.values)
                    if (x != v) x,
                ]),
              ),
            SizedBox(
              // Keyed so it is matched to itself rather than to whichever chip
              // has taken its place in the Wrap.
              key: ValueKey('rule_add_${widget.label}'),
              width: 220,
              child: RawAutocomplete<String>(
                textEditingController: _controller,
                focusNode: _focus,
                optionsBuilder: (value) {
                  final needle = value.text.trim().toLowerCase();
                  if (needle.isEmpty) return const Iterable<String>.empty();
                  return unused.where((s) => s.toLowerCase().contains(needle));
                },
                onSelected: _add,
                optionsViewBuilder: (context, onSelected, options) => Align(
                  alignment: Alignment.topLeft,
                  child: Material(
                    elevation: 4,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxHeight: 240,
                        maxWidth: 220,
                      ),
                      child: ListView.builder(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        itemCount: options.length,
                        itemBuilder: (context, i) {
                          final option = options.elementAt(i);
                          return InkWell(
                            onTap: () => onSelected(option),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              child: Text(option),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
                fieldViewBuilder:
                    (context, controller, focusNode, onFieldSubmitted) =>
                        TextField(
                          key: _fieldKey,
                          controller: controller,
                          focusNode: focusNode,
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'add, e.g. ${widget.hint}',
                            border: const OutlineInputBorder(),
                          ),
                          onSubmitted: _add,
                        ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}


/// The Equipment page's filter chips, one labeled row per group. A row with
/// no chips is left out.
class _PartFilterPanel extends StatelessWidget {
  const _PartFilterPanel({
    required this.rows,
    required this.open,
    required this.onToggle,
    required this.active,
  });

  final List<(String, List<Widget>)> rows;
  final bool open;
  final ValueChanged<bool> onToggle;

  /// The chip that is on, shown alone while the panel is folded.
  final Widget? Function() active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final labelStyle = Theme.of(context).textTheme.labelMedium?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );
    final shown = [
      for (final r in rows)
        if (r.$2.isNotEmpty) r,
    ];
    final current = active();
    final header = InkWell(
      key: const ValueKey('project_part_filters_toggle'),
      borderRadius: BorderRadius.circular(6),
      onTap: () => onToggle(!open),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Icon(
              open ? Icons.expand_less : Icons.expand_more,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Text('Filters', style: labelStyle),
            if (!open && current != null) ...[
              const SizedBox(width: 12),
              Flexible(child: current),
            ],
          ],
        ),
      ),
    );
    return Container(
      key: const ValueKey('project_part_filters'),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (open) const SizedBox(height: 6),
          if (open)
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0)
              Divider(height: 12, thickness: 1, color: scheme.outlineVariant),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 72,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Text(shown[i].$1, style: labelStyle),
                  ),
                ),
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: shown[i].$2,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The Sort by menu on the Equipment page, and the arrow that reverses it.
class _PartSortMenu extends StatelessWidget {
  final PartSortKey sort;
  final bool ascending;
  final void Function(PartSortKey key, bool ascending) onChanged;

  const _PartSortMenu({
    required this.sort,
    required this.ascending,
    required this.onChanged,
  });

  /// What the menu calls each order, in the order it lists them.
  static const Map<PartSortKey, String> _labels = {
    PartSortKey.natural: 'Grouped',
    PartSortKey.orderBy: 'Order-by date',
    PartSortKey.part: 'Part',
    PartSortKey.unit: 'Unit price',
    PartSortKey.extended: 'Extended price',
    PartSortKey.leadTime: 'Lead time',
    PartSortKey.vendor: 'Package',
    PartSortKey.company: 'Who buys',
    PartSortKey.ordered: 'Ordered date',
    PartSortKey.delivered: 'Delivered',
    PartSortKey.qty: 'Qty',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sorted = sort != PartSortKey.natural;
    // Shrinks only when a narrow window at large text has no room for it.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Container(
      padding: const EdgeInsets.only(left: 10),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Sort by', style: theme.textTheme.labelMedium),
          const SizedBox(width: 6),
          DropdownButtonHideUnderline(
            child: DropdownButton<PartSortKey>(
              key: const ValueKey('project_parts_sort'),
              value: sort,
              isDense: true,
              style: theme.textTheme.bodyMedium,
              items: [
                for (final e in _labels.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              // A new order starts the way it is usually wanted: dates and
              // names from the top, money and lead times biggest first.
              onChanged: (key) {
                if (key == null) return;
                final biggestFirst = key == PartSortKey.unit ||
                    key == PartSortKey.extended ||
                    key == PartSortKey.leadTime;
                onChanged(key, !biggestFirst);
              },
            ),
          ),
          IconButton(
            key: const ValueKey('project_parts_sort_direction'),
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            tooltip: !sorted
                ? 'Pick an order to sort by first'
                : ascending
                ? 'Smallest or earliest first. Press to reverse.'
                : 'Largest or latest first. Press to reverse.',
            icon: Icon(ascending ? Icons.arrow_upward : Icons.arrow_downward),
            onPressed: sorted ? () => onChanged(sort, !ascending) : null,
          ),
        ],
      ),
      ),
    );
  }
}


/// The project's sections are a strip pinned across the top of the page
/// ([_PaneStrip]) rather than a segmented button inside the header.
const bool kPaneStrip = true;

/// The open to-do count the pane strip shows on To do.
int openTodosForStrip(AppStateProvider provider) =>
    provider.project.openTodos.length;

/// The project's sections - Rooms, Labor, Equipment, Plans, Timeline and the
/// rest - as one strip across the full width of an iPad or iPhone, pinned
/// under the project bar so it is always in reach.
///
/// On an iPad every section shares the width, each an icon over its name at a
/// size that reads. Where they would be squeezed past that - an iPhone, a
/// large Interface Size - each keeps a fixed width and the strip scrolls
/// sideways, with the section that is open kept in view.
class _PaneStrip extends StatefulWidget {
  final _ProjectPane selected;
  final int openTodos;
  final ValueChanged<_ProjectPane> onSelect;

  const _PaneStrip({
    required this.selected,
    required this.openTodos,
    required this.onSelect,
  });

  /// The narrowest a section is: near square against the strip's height.
  static const double _minTile = 84;


  /// Tall enough for the icon and its name at the size they are read at,
  /// so neither is ever scaled down.
  static double heightFor(BuildContext context) {
    if (phoneLandscape(context)) return 40;
    final base = isPhone(context) ? 52.0 : 58.0;
    final extra = MediaQuery.textScalerOf(context).scale(16) - 16;
    return base + math.max(0, extra);
  }

  @override
  State<_PaneStrip> createState() => _PaneStripState();
}

class _PaneStripState extends State<_PaneStrip> {
  final _keys = <_ProjectPane, GlobalKey>{};

  @override
  void didUpdateWidget(_PaneStrip old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _reveal();
  }

  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _keys[widget.selected]?.currentContext;
      if (ctx == null || !mounted) return;
      Scrollable.ensureVisible(ctx,
          alignment: 0.5, duration: const Duration(milliseconds: 200));
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final flat = phoneLandscape(context);
    return Material(
      color: theme.colorScheme.surfaceContainerLow,
      child: LayoutBuilder(builder: (context, box) {
        final panes = _ProjectPane.values;
        final labelStyle = theme.textTheme.labelMedium;
        final scaler = MediaQuery.textScalerOf(context);
        String labelOf(_ProjectPane pane) =>
            pane == _ProjectPane.todo && widget.openTodos > 0
                ? '${pane.label} (${widget.openTodos})'
                : pane.label;
        // EACH SECTION AS WIDE AS ITS OWN NAME, never shrunk: the names stay
        // the size they are meant to be read at, and when they do not all fit
        // the strip scrolls sideways instead.
        double natural(_ProjectPane pane) {
          if (flat) return 56;
          final tp = TextPainter(
            text: TextSpan(
              text: labelOf(pane),
              style: labelStyle?.copyWith(fontWeight: FontWeight.w600),
            ),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          final w = tp.width + 28;
          tp.dispose();
          return math.max(_PaneStrip._minTile, w);
        }
        // EVERY SECTION THE SAME WIDTH, filling the strip. Never narrower
        // than the widest name, so no name is shrunk; when they cannot all
        // fit at that, the strip scrolls sideways instead.
        final widest =
            panes.map(natural).fold<double>(0, (a, b) => math.max(a, b));
        final avail = box.maxWidth;
        final scrolls = !avail.isFinite || widest * panes.length > avail;
        final each = scrolls ? widest : avail / panes.length;
        final widths = {for (final p in panes) p: each};
        Widget tile(_ProjectPane pane) {
          final on = pane == widget.selected;
          final ink = on
              ? theme.colorScheme.onSecondaryContainer
              : theme.colorScheme.onSurfaceVariant;
          final label = pane == _ProjectPane.todo && widget.openTodos > 0
              ? '${pane.label} (${widget.openTodos})'
              : pane.label;
          return Tooltip(
            message: label,
            child: InkWell(
              key: _keys.putIfAbsent(pane, GlobalKey.new),
              onTap: () => widget.onSelect(pane),
              borderRadius: BorderRadius.circular(10),
              // The open section lit across its whole tile, so the strip
              // reads as a row of equal buttons with one pressed.
              child: SizedBox.expand(
                child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: on
                      ? theme.colorScheme.secondaryContainer
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                // Never scaled down in practice: every tile is as wide as
                // the widest name, and the strip as tall as the text.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      pane.icon,
                      size: flat ? 18 : 20,
                      color: ink,
                      key: flat ? ValueKey('project_pane_${pane.name}') : null,
                    ),
                    if (!flat)
                      Text(
                        label,
                        key: ValueKey('project_pane_${pane.name}'),
                        maxLines: 1,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: ink,
                          fontWeight: on ? FontWeight.w600 : null,
                        ),
                      ),
                  ],
                ),
                ),
                ),
              ),
            ),
          );
        }

        if (!scrolls) {
          return Row(
            children: [
              for (final pane in panes)
                SizedBox(width: widths[pane], child: tile(pane)),
            ],
          );
        }
        // Scrolled sideways, as on the iPad. Every tile built, not lazily:
        // twelve are cheap, and the open one can then always be scrolled
        // to. Its scrolling is its own - kept from the page, which sizes its
        // panes off its own scroll metrics.
        return NotificationListener<Notification>(
          onNotification: (n) =>
              n is ScrollNotification || n is ScrollMetricsNotification,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: box.maxWidth),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final pane in panes)
                    SizedBox(width: widths[pane], child: tile(pane)),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }
}

/// Pins [_PaneStrip] under the project bar while the page scrolls.
class _PaneStripHeader extends SliverPersistentHeaderDelegate {
  final double height;
  final Widget child;

  _PaneStripHeader({required this.height, required this.child});

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
          BuildContext context, double shrinkOffset, bool overlapsContent) =>
      Column(
        children: [
          Expanded(child: child),
          const Divider(height: 1),
        ],
      );

  @override
  bool shouldRebuild(_PaneStripHeader old) =>
      old.child != child || old.height != height;
}

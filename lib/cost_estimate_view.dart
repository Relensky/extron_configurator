import 'file_dialogs.dart';
import 'form_factor.dart' show isPhone, isMobileDevice;
import 'cost_estimate_actions.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:path/path.dart' as path;

import 'app_snack.dart';
import 'app_state.dart';
import 'catalog_category_prompt.dart';
import 'av_device_library.dart';
import 'av_flow_model.dart';
import 'av_flow_report.dart' show driverGapSections;
import 'av_flow_routing.dart';
import 'av_flow_place.dart';
import 'av_flow_swap_dialogs.dart';
import 'av_port_editor.dart' show avRowIcon, kRowIconWidth;
import 'av_rack_view.dart' show iconForRackItem;
import 'base_costs.dart';
import 'base_costs_dialog.dart';
import 'control_prefill.dart';
import 'ui_schema.dart' show DeviceTypeSpec;
import 'control_prefill_dialog.dart';
import 'av_only_notice.dart';
import 'contrast.dart';
import 'cable_length_field.dart';
import 'cost_compare_view.dart';
import 'cost_estimate.dart';
import 'cost_line_ties.dart';
import 'dialog_title.dart';
import 'estimate_pdf.dart';
import 'pdf_preview_dialog.dart';
import 'estimate_settings_section.dart' show showEstimateNoticeDialog;
import 'export_tools.dart';
import 'labor_rates.dart';
import 'labor_rates_dialog.dart';
import 'legible_theme.dart';
import 'live_text_field.dart';
import 'movable_dialog.dart';
import 'placed_devices.dart' show nodesByCostLine;
import 'print_mode.dart';
import 'report_tools.dart';
import 'screenshot_tools.dart';
import 'search_match.dart';
import 'tie_module_dialog.dart';
import 'xlsx_writer.dart';
import 'responsive.dart';
import 'room_design_options_bar.dart';
import 'project_estimate.dart' show projectAddOnItems;

/// ============================================================================
///  COST ESTIMATE TAB
/// ============================================================================
///  Prices the room that is drawn on the AV canvas. Quantities are not typed
///  in — they are the devices on the diagram, grouped exactly as the pack list
///  groups them — so the estimate cannot drift from the equipment order.
///
///  Unit prices come from the device catalog (the Device Editor tab). A price
///  typed HERE is a room override: what this job was quoted, kept in the
///  room's sidecar and never written back over the catalog's list price.
///
///  On top of that: any number of percentage fees on the pre-tax subtotal,
///  flat lines for labor and materials, and one tax rate applied to the
///  taxable part.
/// ============================================================================

/// What the "add a part that isn't on the drawing" picker is being opened for.
/// The four differ in which slice of the catalog they offer and which list on
/// the estimate the result lands on, and nothing else.
enum _ExtraPart { equipment, cable, hardware, misc }

/// The card each kind lands on, for "Goes in ..." and "added to ...".
const Map<_ExtraPart, String> _kPartKindNames = {
  _ExtraPart.equipment: 'Equipment',
  _ExtraPart.cable: 'Cabling',
  _ExtraPart.hardware: 'Rack hardware',
  _ExtraPart.misc: 'Other items',
};

/// Where a catalog entry is filed on the estimate, by its category: a cable
/// in Cabling, a rack part in Rack hardware, a cost item or a consumable in
/// Other items, and everything else in Equipment.
_ExtraPart _partKindFor(AvDeviceTemplate t) => t.isCable
    ? _ExtraPart.cable
    : t.isRackHardware
    ? _ExtraPart.hardware
    : t.isMiscItem || t.isConsumable
    ? _ExtraPart.misc
    : _ExtraPart.equipment;

/// What a swap does to the control block behind a drawn box, once the module
/// under it changes: keep what this room has set (a conversion — the IP
/// address and the port are facts about the install) or take the new module's
/// DEVICE_INFO defaults (a device being specified fresh). The same two answers
/// the Devices tab offers when a model is picked there.
enum _SwapControl { keepSettings, applyDefaults }

/// Where equipment added from the catalog goes.
enum EquipmentPlacement {
  /// Drawn on the AV flow, with a control block when it is a device the
  /// processor drives.
  flowAndConfig,

  /// Drawn on the AV flow and marked as never having a control block.
  flowOnly,

  /// A quoted line that is not drawn.
  estimateOnly,
}

/// The placement a picked model starts on: drawn when the processor can drive
/// it, otherwise quoted only - what adding did before there was a choice.
EquipmentPlacement defaultPlacementFor(AppStateProvider provider, String model) {
  if (model.trim().isEmpty) return EquipmentPlacement.estimateOnly;
  return quotedModelIsControllable(provider, model)
      ? EquipmentPlacement.flowAndConfig
      : EquipmentPlacement.estimateOnly;
}

/// True when [model] is a device the processor could have a block for.
bool quotedModelIsControllable(AppStateProvider provider, String model) {
  if (provider.roomConfig['SYSTEM_SETUP'] is! Map) return false;
  if (provider.avModelNeverControlled(model)) return false;
  final probe = AvNode(
    id: '',
    label: model,
    model: model,
    pos: Offset.zero,
    ports: const [],
  );
  return familyForNode(provider, probe) != null;
}

/// [known] kept as it was, minus keys gone from [fresh]; each key new in
/// [fresh] goes ahead of the next key after it in [fresh] that is already
/// placed, or at the end when none is. So a line added under a sort lands in
/// its sorted spot without moving the rows already on screen.
List<String> steadyOrder(List<String> known, List<String> fresh) {
  final present = fresh.toSet();
  final out = [for (final k in known) if (present.contains(k)) k];
  final placed = out.toSet();
  for (var i = 0; i < fresh.length; i++) {
    final key = fresh[i];
    if (placed.contains(key)) continue;
    var at = out.length;
    for (var j = i + 1; j < fresh.length; j++) {
      if (placed.contains(fresh[j])) {
        at = out.indexOf(fresh[j]);
        break;
      }
    }
    out.insert(at, key);
    placed.add(key);
  }
  return out;
}

/// The equipment table's columns. Declared once and read by both the caption
/// row and every data row — see [_CostEstimateViewState._gridRow].
/// ============================================================================
///  THE ROW BUTTONS LINE UP DOWN THE PAGE, NOT JUST ACROSS A ROW
/// ============================================================================
///  Every table on this page ends in the same cluster of buttons, and they are
///  laid out as FIXED SLOTS counted from the RIGHT-HAND EDGE:
///
///      ... | replace | add to catalog | back to catalog price | delete |
///
///  right-aligned, so the rightmost slot of every table lands on the same
///  pixel whatever else that table's row is made of. The trash can on the
///  labor card sits directly under the trash can on the rack-hardware card and
///  under the delete on the equipment card; somebody who has learned where the
///  delete is on one table has learned it on all of them.
///
///  It was not like this. Each table put its buttons on in whatever order the
///  row happened to need them, and a slot was SHARED between two buttons that
///  only one kind of row could use - the rack-hardware column ended in "back to
///  the catalog price" on a placed line and a trash can on a typed one, in the
///  same place. The result was a column of buttons that changed meaning line by
///  line, which is how somebody deletes a row meaning to reset its price.
///
///  So a row that cannot offer one of the shared buttons leaves its slot BLANK
///  rather than closing the gap - see [_rowSlotGap]. The blank is the point:
///  it is what keeps the button to its left where it belongs.
/// ============================================================================

/// The blank a row puts in a shared button slot it has nothing to put in.
const Widget _rowSlotGap = SizedBox(width: kRowIconWidth, height: 34);

/// How far the Model cell's text is held off the name beside it. The cell
/// and the caption over it both use it, so the two stay in line.
const double kModelCellInset = 8;

/// The least the Model column gets; a narrower window scrolls sideways.
const double _kModelMinWidth = 180;

const List<_Col> _kEquipmentCols = [
  // MIXED COLUMNS. A device off the diagram prints its name and its count as
  // plain text; a line added here has a box for both. Both cells carry the
  // box's inset (see [_CellText]), so the caption sits over either kind and
  // the two kinds of row line up with each other.
  _Col.field('Device', flex: 3),
  _Col('Model', flex: 2, inset: kModelCellInset, minWidth: _kModelMinWidth),
  // DRAWN, SPARES, TOTAL — the same three the cabling table has, for the same
  // reason. The drawing says how many the room has; a job often buys one more
  // than that, and the spare is real money no drawing will ever account for.
  // Wide enough for the box AND the two nudge buttons beside it — see
  // [_CostEstimateViewState._qtyStepper]. Exactly one of these two cells is a
  // stepper on any given row (a drawn line buys spares, a typed line has its
  // own quantity), but the column has to hold one either way.
  _Col.field(
    'Qty',
    width: 56 + 2 * kStepButtonWidth,
    numeric: true,
    stepper: true,
  ),
  _Col.field(
    'Spares',
    gap: 8,
    width: 66 + 2 * kStepButtonWidth,
    numeric: true,
    stepper: true,
  ),
  // THE FOUR NUMBER COLUMNS ARE CUT TO THE BONE, and deliberately narrower
  // than the same columns on the tables below. This is the widest row on the
  // page - six row buttons, two steppers and four figures - and it has to lay
  // out inside a 900-pixel window without a yellow-and-black bar down the
  // right of it (see cost_layout_test.dart). Forty pixels came off these when
  // the delete button was added; every one of them is still wide enough for
  // the figure it holds at this table's type size.
  _Col('Total', gap: 8, width: 46, align: TextAlign.right),
  _Col.field('Unit price', gap: 12, width: 108, numeric: true),
  _Col('Extended', gap: 12, width: 94, align: TextAlign.right),
  _Col('Price from', gap: 8, width: 78),
  // Six row buttons, 40 wide as they render.
  _Col('', width: 240),
];

/// [columns] with a per-unit shipping box after the unit price when the
/// estimate charges shipping.
List<_Col> _withShipping(List<_Col> columns, bool shipping) => !shipping
    ? columns
    : [
        for (final col in columns) ...[
          col,
          if (col.text == 'Unit price')
            const _Col.field('Ship ea.', gap: 12, width: 96, numeric: true),
        ],
      ];

/// The least each unit of flex gets before the page scrolls sideways, so
/// the name and model columns stay readable on a narrow window.
const double _kMinFlexWidth = 60;

/// iPad / iPhone: the tables are laid out to fit the screen rather than a
/// desktop window - the row buttons fold into one "more" button, "Price from"
/// is left off (it is in the PDF and on the desktop) and the figures get the
/// narrower widths the equipment table already uses. Without it every table
/// ran a third of its width off the right-hand edge.
bool _compactCost = _mobileCost;

/// Always compact on a tablet or phone. On the desktop the page goes compact
/// when the window is narrower than the full tables - see
/// [_CostEstimateViewState.build] - so it shrinks like the iPad before it
/// scrolls sideways.
final bool _mobileCost = isMobileDevice;

/// The narrowest the full (desktop) tables lay out, before compact takes
/// over.
double _fullCostMinWidth(bool shipping) {
  final was = _compactCost;
  _compactCost = false;
  try {
    return _costPageMinWidth(shipping);
  } finally {
    _compactCost = was;
  }
}

/// The least a flex column gets in the compact layout.
const double _kCompactFlexWidth = 36;

/// iPhone: no table at all. Each line is a card - its name and model across
/// the top, and every figure under them with its own small caption - so the
/// estimate reads down the phone instead of off its right-hand edge. Set by
/// the page as it builds; read by [_CostEstimateViewState._gridRow].
bool _phoneCost = false;

/// [columns] as the compact layout draws them - see [_compactCost]. The
/// desktop gets them unchanged.
List<_Col> _fitColumns(List<_Col> columns) {
  if (!_compactCost) return columns;
  return [
    for (final c in columns)
      if (c.text == 'Price from')
        null
      else
        c.compact(),
  ].whereType<_Col>().toList();
}

/// True for the column that holds a row's cluster of buttons.
bool _isButtonColumn(_Col c) =>
    c.text.isEmpty && c.flex == 0 && c.width > kRowIconWidth * 1.5;

/// The list padding, card margin and card padding around every table.
const double _kTableChrome = 2 * 16 + 2 * 4 + 2 * 12;

/// The narrowest [columns] can lay out with every flex column at its least.
double _tableMinWidth(List<_Col> columns) {
  columns = _fitColumns(columns);
  final flex = columns.fold(0, (n, c) => n + c.flex);
  final perFlex = _compactCost ? _kCompactFlexWidth : _kMinFlexWidth;
  // Flex space big enough that each flex column's share reaches its least.
  final flexSpace = columns
      .where((c) => c.flex > 0)
      .map((c) => math.max(c.minWidth, c.flex * perFlex) * flex / c.flex)
      .fold(0.0, math.max);
  return columns.fold(
        0.0,
        (w, c) => w + c.gap + (c.flex > 0 ? 0 : c.width),
      ) +
      flexSpace;
}

/// How wide the page has to be before it scrolls sideways instead. Measured
/// off the widest table, so a narrow window scrolls rather than squeezing
/// Device and Model down to nothing.
double _costPageMinWidth(bool shipping) => _phoneCost
    ? 0
    : _kTableChrome +
    [
      _withShipping(_kEquipmentCols, shipping),
      _withShipping(_kHardwareCols, shipping),
      _withShipping(_kCablingCols, shipping),
      _kLaborCols,
      _withShipping(_kItemsCols, shipping),
    ].map(_tableMinWidth).reduce(math.max);

/// The rack-hardware table's columns — see [_kEquipmentCols].
const List<_Col> _kHardwareCols = [
  _Col('Item', flex: 3),
  // Maker, model and part number, so a plate or a mount can be ordered off
  // the row.
  _Col('Model', flex: 2, inset: kModelCellInset, minWidth: _kModelMinWidth),
  _Col('Kind', flex: 2),
  // Mixed, like the equipment table's: placed hardware prints
  // its count, a line added here has a box for it.
  _Col.field('Qty', width: 60, numeric: true),
  _Col.field('Unit price', gap: 12, width: 130, numeric: true),
  _Col('Extended', gap: 12, width: 110, align: TextAlign.right),
  _Col('Price from', gap: 12, width: 92),
  // Five row buttons, 40 wide as they render: replace, add to catalog, back to
  // the price list, delete. Five rather than four because the last two used to
  // share a slot - see the note above [_kEquipmentCols].
  _Col('', width: 200),
];

/// The cabling table's columns — see [_kEquipmentCols]. Both kinds of row
/// read it: the runs counted off the diagram, and the miscellaneous cable
/// quoted by hand.
const List<_Col> _kCablingCols = [
  _Col('Cable type', flex: 3),
  _Col('Model', flex: 2, inset: kModelCellInset, minWidth: _kModelMinWidth),
  _Col('Drawn', width: 66, align: TextAlign.right),
  // Cable the job needs that is not a run on the diagram - and not a spare.
  _Col.field('Not drawn', gap: 12, width: 80, numeric: true),
  _Col.field('Spares', gap: 12, width: 80, numeric: true),
  _Col('Total', gap: 12, width: 54, align: TextAlign.right),
  _Col.field('Unit price', gap: 12, width: 130, numeric: true),
  _Col('Extended', gap: 12, width: 110, align: TextAlign.right),
  // Six row buttons, 40 wide as they render. A counted run and a spool quoted
  // by hand can each use four of the six, and they are not the same four - so
  // the column holds all six and each row blanks the ones it cannot use.
  _Col('', width: 240),
];

/// The labor table's columns — see [_kEquipmentCols].
const List<_Col> _kLaborCols = [
  // The picker is a box on the page AND in the photograph, so
  // its caption keeps the box's inset either way.
  _Col.field('Job type', width: 182, keepsBox: true),
  _Col.field('Scope', gap: 8, flex: 3),
  _Col.field('Crew', gap: 8, width: 70, numeric: true),
  _Col.field('Crew hours', gap: 8, width: 92, numeric: true),
  _Col('Total hours', gap: 8, width: 86, align: TextAlign.right),
  _Col.field('Rate/hr', gap: 8, width: 76, numeric: true),
  _Col('Extended', gap: 12, width: 110, align: TextAlign.right),
  _Col('Taxable', width: 92, align: TextAlign.center),
  // In kind and remove, 40 wide each as they render.
  _Col('', width: 80),
];

/// The other-items table's columns — see [_kEquipmentCols].
const List<_Col> _kItemsCols = [
  _Col.field('Description', flex: 3),
  _Col.field(
    'Model',
    gap: 8,
    flex: 2,
    extraInset: kModelCellInset,
    minWidth: _kModelMinWidth,
  ),
  _Col.field('Category', gap: 8, flex: 2),
  _Col.field('Qty', gap: 8, width: 70, numeric: true),
  _Col.field('Unit price', gap: 8, width: 130, numeric: true),
  _Col('Extended', gap: 12, width: 110, align: TextAlign.right),
  _Col('Taxable', width: 92, align: TextAlign.center),
  // Five slots, the order the tables above use: the tag button, replace with
  // another model, the catalog, the catalog price (blank - an item has none
  // to go back to) and the trash can.
  _Col('', width: 200),
];

/// The ink the quiet columns are set in - the model number beside a device,
/// where a price came from, the note under a row.
///
/// ON SCREEN it is Material's disabled gray, which is what those columns have
/// always been and reads as "this is secondary" at a glance. ON THE IMAGE it
/// is the theme's measured muted ink instead: disabled gray is 38% of the
/// page's ink by definition, which lands at 2.6:1 on a light sheet and 3.6:1
/// on a dark one - fine for something grayed out on a screen, and not fine for
/// a model number on a quote somebody is reading off a printout.
Color mutedInk(BuildContext context, ThemeData theme) => PrintMode.of(context)
    ? theme.colorScheme.onSurfaceVariant
    : theme.disabledColor;

/// The project note on a room's Cost tab, in whatever theme and accent is
/// set: the note's fill, its text, its text button, and its solid button
/// with the text on it. Each foreground is measured against what it sits on
/// ([readableOn]) rather than taken from the scheme on trust - Classic's
/// accent is picked off a wheel, so a pairing that reads in one theme can be
/// dark on dark in the next.
({Color note, Color ink, Color link, Color button, Color onButton})
projectNoteColors(ColorScheme scheme) {
  final note = scheme.secondaryContainer;
  final ink = readableOn(note, prefer: [scheme.onSecondaryContainer]);
  final link = readableOn(note, prefer: [scheme.primary, ink]);
  // The accent if it stands out from the note, its ink if not, so the
  // button is always a shape of its own.
  final button = contrastRatio(scheme.primary, note) >= kContrastLarge
      ? scheme.primary
      : ink;
  final onButton = readableOn(button, prefer: [scheme.onPrimary, note]);
  return (
    note: note,
    ink: ink,
    link: link,
    button: button,
    onButton: onButton,
  );
}

class CostEstimateView extends StatefulWidget {
  /// The diagram to price. Null means "read it from the provider", which is
  /// what the tab does; the parameter is kept so a caller that has already
  /// resolved the model can hand it straight over.
  final AvFlowModel? model;

  /// Builds straight into the capture frame, at this brightness.
  ///
  /// A testing seam, because the real path runs through a native save dialog
  /// and a widget test has no business opening one — and the frame is the part
  /// worth checking: what it hides, how tall it is, what color it is.
  @visibleForTesting
  final Brightness? debugCaptureBrightness;

  const CostEstimateView({
    super.key,
    this.model,
    this.debugCaptureBrightness,
  });

  @override
  State<CostEstimateView> createState() => _CostEstimateViewState();
}

class _CostEstimateViewState extends State<CostEstimateView> {
  /// Wrapped round the estimate itself, for the screenshot button.
  final GlobalKey _sheetKey = GlobalKey();

  /// True while a screenshot is being taken. Every control on the page reads
  /// this and stands down for the one frame that gets captured.
  ///
  /// A rendered PNG is what goes in an email or a ticket, and a picture of a
  /// quote with an "Export" button and a row of delete icons on it is a
  /// picture somebody has to apologize for. Hiding them rather than cropping
  /// keeps the numbers laid out exactly as they are on screen.
  bool _capturing = false;

  /// For a room its project buys only part of: the whole room instead of
  /// what the project buys. See [AppStateProvider.projectRoomCost].
  bool _wholeRoom = false;

  /// Lent to the toolbar while this page is the Cost tab - see
  /// cost_estimate_actions.dart.
  late final CostEstimateActions _actions = CostEstimateActions(
    screenshot: (b) => _screenshot(
      context.read<AppStateProvider>(),
      brightness: b,
    ),
    export: (ctx, what) {
      final provider = context.read<AppStateProvider>();
      return _exportEstimate(
        ctx,
        provider,
        provider.roomCost,
        provider.avFlowModel,
        what,
      );
    },
  );

  // --- the line a link sent the reader to ----------------------------------
  //  See [AppStateProvider.requestedCostLine]. The page is a ListView, which
  //  only builds what is near the screen, so a line far down the page has no
  //  context to scroll to yet: the page steps down until it is built, then
  //  centers it. Lit for a few seconds, then the page is just the page again.

  final ScrollController _scroll = ScrollController();
  final GlobalKey _spotKey = GlobalKey();
  String _spotLine = '';
  Timer? _spotTimer;

  /// Lines lit together until the page is left, as the No control module
  /// list asks - see [AppStateProvider.requestedCostLines].
  Set<String> _spotLines = const {};

  /// Takes up a new request, once.
  void _takeSpotRequest(AppStateProvider provider) {
    if (widget.model != null || provider.requestedCostLine.isEmpty) return;
    _spotLine = provider.takeCostLineRequest();
    _spotLines = provider.takeCostLinesRequest().toSet();
    _spotTimer?.cancel();
    // A set stays lit while the page is open; one line fades.
    if (_spotLines.isEmpty) {
      _spotTimer = Timer(const Duration(seconds: 6), () {
        if (mounted) setState(() => _spotLine = '');
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _scrollToSpot(0);
    });
  }

  void _scrollToSpot(int tries) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _spotLine.isEmpty) return;
      final spot = _spotKey.currentContext;
      if (spot != null) {
        Scrollable.ensureVisible(spot, alignment: 0.5);
        return;
      }
      if (tries > 80 || !_scroll.hasClients) return;
      final pos = _scroll.position;
      if (pos.pixels >= pos.maxScrollExtent) return; // not on this page
      _scroll.jumpTo(
          math.min(pos.pixels + pos.viewportDimension * 0.8,
              pos.maxScrollExtent));
      _scrollToSpot(tries + 1);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// [row], lit up while it is the line a link sent the reader to.
  ///
  /// The outline is painted OVER the row rather than around it, so no cell
  /// moves off the caption it sits under - see cost_header_alignment_test.
  Widget _spot(String lineKey, Widget row) {
    if (_capturing ||
        lineKey.isEmpty ||
        (lineKey != _spotLine && !_spotLines.contains(lineKey))) {
      return row;
    }
    final scheme = Theme.of(context).colorScheme;
    return Container(
      // Scrolled to: the first of a set.
      key: lineKey == _spotLine ? _spotKey : null,
      color: scheme.primary.withValues(alpha: 0.12),
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: scheme.primary, width: 2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: row,
    );
  }

  @override
  void dispose() {
    if (identical(CostEstimateActions.current, _actions)) {
      CostEstimateActions.current = null;
    }
    _spotTimer?.cancel();
    _tiedEdits?.removeListener(_warnTiedEdit);
    _scroll.dispose();
    super.dispose();
  }

  /// The provider's notice of a tied line's quantity changing.
  ValueNotifier<String>? _tiedEdits;

  /// The line last warned about, and when, so typing a count warns once.
  String _tiedWarned = '';
  DateTime _tiedWarnedAt = DateTime(0);

  /// Says which lines go with the one whose count just changed.
  void _warnTiedEdit() {
    final key = _tiedEdits?.value ?? '';
    if (key.isEmpty || !mounted) return;
    final now = DateTime.now();
    if (key == _tiedWarned &&
        now.difference(_tiedWarnedAt) < const Duration(seconds: 10)) {
      return;
    }
    _tiedWarned = key;
    _tiedWarnedAt = now;
    final provider = context.read<AppStateProvider>();
    final estimate = provider.roomCost;
    final warning = tiedWarning(estimate, provider.avCost, key);
    if (warning.isEmpty) return;
    showTimedSnackBar(
      ScaffoldMessenger.of(context),
      SnackBar(
        key: const ValueKey('cost_tie_snack'),
        content: Text(
          'The count of ${tiedLineName(estimate, key)} changed. $warning',
        ),
        duration: const Duration(seconds: 6),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // Only the tab's own estimate - a caller pricing some other model is not
    // what the toolbar means by "the estimate".
    if (widget.model == null) CostEstimateActions.current = _actions;
    if (widget.model == null) {
      _tiedEdits = context.read<AppStateProvider>().avCostTiedEdit
        ..addListener(_warnTiedEdit);
    }
    if (widget.debugCaptureBrightness != null) {
      _capturing = true;
      _captureBrightness = widget.debugCaptureBrightness!;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // The estimate lives in the AV sidecar, which is only read on the first
      // visit to whichever tab gets there first.
      final provider = context.read<AppStateProvider>();
      provider.ensureAvFlowForCurrentConfig();
      // The estimate counts the boxes on the diagram, so the ones the config
      // names but has no block for — the PC, the doc cam, the DTP receiver
      // each DTP-to-HDMI run needs — have to be on it or the quote is for a
      // room without them. Drawing it here as well as on the AV Flow tab means
      // the number is right whichever tab was opened first. A no-op in a room
      // whose diagram has not been drawn yet.
      autoDrawRoutingFromConfig(provider);
    });
  }

  /// Which way round the captured image is rendered. Independent of the app's
  /// theme: a quote pasted into a document usually wants to be white whatever
  /// the person making it has the app set to, and sometimes has to match a
  /// dark deck instead.
  Brightness _captureBrightness = Brightness.light;

  /// The paper the image is printed on. Not [Colors.black] for the dark one —
  /// a pure black sheet with hairline table rules on it loses the rules.
  Color get _capturePaper => _captureBrightness == Brightness.dark
      ? const Color(0xFF16191D)
      : Colors.white;

  /// Renders the estimate to a PNG with the controls out of the way.
  Future<void> _screenshot(
    AppStateProvider provider, {
    required Brightness brightness,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _captureBrightness = brightness;
      _capturing = true;
    });
    // Two frames: one to lay the page out without the buttons, one to paint
    // it. Without the second the capture can catch the frame that still has
    // them.
    await WidgetsBinding.instance.endOfFrame;
    await WidgetsBinding.instance.endOfFrame;

    Uint8List? bytes;
    try {
      bytes = await captureBoundary(_sheetKey, pixelRatio: 2.0);
    } finally {
      // In a finally, because a page left permanently without its buttons is
      // a far worse outcome than a failed screenshot.
      if (mounted) setState(() => _capturing = false);
    }

    if (bytes == null) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Couldn\'t render the estimate to an image.'),
          backgroundColor: snackErrorFillOn(messenger),
        ),
      );
      return;
    }

    if (!mounted) return;
    // The picture rather than the file dialog. An estimate runs several
    // screens long and the capture is the WHOLE of it, so what was on screen
    // when the button was pressed is never what came out - the preview is
    // where somebody finds the fee card they forgot to fill in, before the
    // quote is in somebody else's inbox. Save and Copy both live on it.
    await showCapturedPicture(
      context,
      bytes,
      title: 'The estimate as a picture',
      fileName: '${roomFileStem(provider, 'cost_estimate')}'
          '${brightness == Brightness.dark ? '_dark' : ''}.png',
      what: 'The cost estimate image',
    );
  }

  /// For a room of the open project whose priority buys only part of a
  /// room: says it is priced as the project buys it, switches to the whole
  /// room to look at, and sets the room to quote whole once its purchase is
  /// in - or back. Nothing for any other room.
  List<Widget> _projectScopeBanner(
    BuildContext context,
    AppStateProvider provider,
    CostEstimate? projectCost,
  ) {
    final ref = provider.openProjectRoom;
    if (ref == null) return const [];
    final project = provider.project;
    final buys = project.buysOnlyFor(ref.priority);
    final addOns = project.addOnsFor(ref.priority);
    if (buys.isEmpty && addOns.isEmpty) return const [];
    final theme = Theme.of(context);
    final what = [
      if (buys.isNotEmpty) 'buys only ${buys.join(', ')}',
      if (addOns.isNotEmpty)
        'adds ${addOns.map((a) => a.description.trim().isNotEmpty ? a.description.trim() : a.model).join(', ')}',
    ].join(' and ');
    final projectName = project.name.trim().isEmpty
        ? 'the project'
        : project.name.trim();
    final left = projectCost == null
        ? 0
        : projectCost.excludedLines - provider.roomCost.excludedLines;
    final String text;
    if (ref.wholeRoom) {
      text = 'Quoted as the whole room. Priority ${ref.priority} in '
          '$projectName $what, but this room has broken off from that.';
    } else if (_wholeRoom) {
      text = 'Showing the whole room. Priority ${ref.priority} in '
          '$projectName $what.';
    } else {
      text = 'Priced as $projectName buys it: priority ${ref.priority} '
          '$what.${left > 0 ? ' $left line${left == 1 ? '' : 's'} already '
                'in the room ${left == 1 ? 'is' : 'are'} left off as '
                'existing.' : ''}';
    }
    final colors = projectNoteColors(theme.colorScheme);
    final ink = colors.ink;
    return [
      Card(
        key: const ValueKey('cost_project_scope'),
        color: colors.note,
        // Painted exactly as [colors] measured it: no elevation tint.
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(Icons.shopping_cart_outlined, color: ink),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Text(
                  text,
                  style: theme.textTheme.bodyMedium?.copyWith(color: ink),
                ),
              ),
              if (!ref.wholeRoom)
                TextButton(
                  key: const ValueKey('cost_project_scope_toggle'),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.link,
                    textStyle: const TextStyle(
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                  onPressed: () => setState(() => _wholeRoom = !_wholeRoom),
                  child: Text(
                    _wholeRoom
                        ? 'Show what the project buys'
                        : 'Show the whole room',
                  ),
                ),
              Tooltip(
                message: ref.wholeRoom
                    ? 'Price this room as priority ${ref.priority} buys it '
                          'again'
                    : 'Once what priority ${ref.priority} buys is in, quote '
                          'this room as a complete room from now on, on its '
                          'Cost tab and the project\'s quote',
                child: FilledButton.icon(
                  key: const ValueKey('cost_project_whole_room'),
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.button,
                    foregroundColor: colors.onButton,
                    textStyle: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  icon: Icon(
                    ref.wholeRoom ? Icons.undo : Icons.check_circle_outline,
                    size: 16,
                  ),
                  label: Text(
                    ref.wholeRoom
                        ? 'Back to what priority ${ref.priority} buys'
                        : 'Purchased - quote the whole room',
                  ),
                  onPressed: () {
                    setState(() => _wholeRoom = false);
                    provider.setProjectRoomWhole(ref.id, !ref.wholeRoom);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
    ];
  }

  /// True when this room has priced equipment that no control block backs.
  ///
  /// Restricted to rooms that have no control devices at all,
  /// because in a finished room a box on the diagram without a block is
  /// usually deliberate — a display, a laptop input, a speaker — and prompting
  /// about those every visit is how a prompt becomes wallpaper.
  static bool _needsControlSide(AppStateProvider provider) {
    // An estimate room offers conversion instead.
    if (provider.isEstimateRoom) return false;
    if (provider.avDevicesWithoutControl.isEmpty) return false;
    return activeDeviceKeysIn(
      provider.roomConfig,
      provider.uiSchema.deviceCountMap,
    ).isEmpty;
  }

  @override
  Widget build(BuildContext context) {
    // iPhone: every line a card - see [_phoneCost].
    _phoneCost = isPhone(context);
    final provider = context.watch<AppStateProvider>();
    if (provider.roomConfig.isEmpty) {
      return const Center(child: Text('No configuration loaded.'));
    }
    _takeSpotRequest(provider);
    // The tab's own case is the provider's, which holds both of these for as
    // long as nothing has changed - so coming back to this page costs nothing.
    // A caller that handed a model in is pricing something else, and gets its
    // own arithmetic. See [AppStateProvider.roomCost].
    final model = widget.model ?? provider.avFlowModel;
    final settings = provider.avCost;
    // A room its project buys only part of shows what the project buys,
    // unless the whole room is asked for.
    final projectCost = widget.model == null ? provider.projectRoomCost : null;
    final estimate = projectCost != null && !_wholeRoom
        ? projectCost
        : widget.model == null
        ? provider.roomCost
        : computeRoomCost(
            model: model,
            library: provider.avDeviceLibrary,
            settings: settings,
            rates: provider.laborRates,
            baseCosts: provider.baseCosts,
            tier: provider.pricingTier,
          );
    // THE CARDS ARE BUILT FROM WHATEVER CONTEXT ASKS FOR THEM, which is the
    // whole point: the image is rendered under a theme of its own - see the
    // frame below - and a card built out here would carry the APP's colors
    // into it. A dark image taken from a light app came out with black
    // headings, black figures and the totals in a white box, because the
    // paper was the only thing that had heard about the brightness.
    List<Widget> cardsIn(BuildContext context) => <Widget>[
      // Other builds of this room, each priced: the chosen one is the room.
      if (widget.model == null && !_capturing) ...[
        const RoomDesignOptionsBar(),
        const SizedBox(height: 8),
      ],
      if (widget.model == null && !_capturing)
        _estimateOnlySwitch(context, provider),
      if (widget.model == null && !_capturing)
        ..._projectScopeBanner(context, provider, projectCost),
      _header(context, provider, estimate, model),
      if (!_capturing || settings.scopeOfWork.trim().isNotEmpty) ...[
        const SizedBox(height: 12),
        _textCard(
          context,
          title: 'Scope of Work',
          fieldId: 'cost_scope_of_work',
          value: settings.scopeOfWork,
          hint: 'What this estimate covers - the work, the areas, what is '
              'being replaced',
          onChanged: provider.setAvCostScopeOfWork,
        ),
      ],
      const SizedBox(height: 12),
      // The upgrades, with the room either way, first: the decision the
      // page is read for.
      if (provider.avCost.optionalLines.isNotEmpty || estimate.hasOptional) ...[
        _optionalCard(context, provider, estimate),
        const SizedBox(height: 12),
      ],
      _equipmentCard(context, provider, estimate, model),
      const SizedBox(height: 12),
      _itemsCard(context, provider, estimate),
      const SizedBox(height: 12),
      _hardwareCard(context, provider, estimate),
      const SizedBox(height: 12),
      _cablingCard(context, provider, estimate, model),
      const SizedBox(height: 12),
      if (_notBought(estimate).isNotEmpty) ...[
        _notBoughtCard(context, provider, estimate),
        const SizedBox(height: 12),
      ],
      _laborCard(context, provider, estimate),
      const SizedBox(height: 12),
      if (estimate.laborCharges.isNotEmpty) ...[
        _laborChargesCard(context, provider, estimate),
        const SizedBox(height: 12),
      ],
      // Side by side when there is room, stacked when there is not.
      LayoutBuilder(
        builder: (context, constraints) => constraints.maxWidth < 760
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _feesCard(context, provider, settings),
                  const SizedBox(height: 12),
                  _totalsCard(context, estimate),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _feesCard(context, provider, settings)),
                  const SizedBox(width: 12),
                  SizedBox(width: 380, child: _totalsCard(context, estimate)),
                ],
              ),
      ),
      if (!_capturing || settings.notes.trim().isNotEmpty) ...[
        const SizedBox(height: 12),
        _textCard(
          context,
          title: 'Estimate Notes',
          fieldId: 'cost_notes',
          value: settings.notes,
          hint: 'Assumptions, exclusions, lead times, how long the estimate '
              'is valid',
          onChanged: provider.setAvCostNotes,
        ),
      ],
      for (final section in settings.sections)
        if (!_capturing || !section.isEmpty) ...[
          const SizedBox(height: 12),
          _sectionCard(context, provider, section),
        ],
      if (!_capturing) ...[
        const SizedBox(height: 12),
        _addSectionBar(context, provider),
      ],
      // The terms, from Settings: the same on every estimate, so they are
      // not typed into each room's notes.
      if (!_capturing || provider.estimateNotice.trim().isNotEmpty) ...[
        const SizedBox(height: 12),
        _noticeCard(context, provider),
      ],
    ];

    // --- the frame that gets photographed ---------------------------------
    //  Not the ListView. A ListView is a viewport, and a viewport is exactly
    //  as tall as the window however it is configured — shrinkWrap only sizes
    //  a list to its content when the incoming constraint is UNBOUNDED, and
    //  inside a tab body it never is. The capture came out cut off at the
    //  bottom of the screen because of it.
    //
    //  OverflowBox is what makes the height unbounded: it sizes itself to the
    //  tab and hands its child infinity, so the Column below lays out at its
    //  full natural height, the RepaintBoundary is that tall, and toImage gets
    //  the whole estimate. On screen it overruns for the two frames the
    //  capture takes, and nobody sees it.
    if (_capturing) {
      return ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minHeight: 0,
          maxHeight: double.infinity,
          child: RepaintBoundary(
            key: _sheetKey,
            child: Container(
              color: _capturePaper,
              child: Theme(
                // Measured like every other theme in this app - a generated
                // scheme is not safe on its own, see legible_theme.dart.
                data: legibleTheme(
                  ThemeData(
                    brightness: _captureBrightness,
                    useMaterial3: true,
                  ),
                ),
                // Everything below asks this on the way past: the price boxes
                // print their figure instead of an input outline, and the
                // reset and delete icons print as empty space.
                child: PrintMode(
                  printing: true,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    // A Builder, so the cards are built BELOW the theme above
                    // and read the image's colors rather than the app's.
                    child: Builder(
                      builder: (context) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: cardsIn(context),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return LayoutBuilder(builder: (context, box) {
    // Narrower than the full tables: the iPad's compact layout - each row's
    // buttons behind one more button, tighter figures - and only narrower
    // than that does the page scroll sideways.
    _compactCost = _mobileCost ||
        (box.maxWidth.isFinite &&
            box.maxWidth < _fullCostMinWidth(settings.showShipping));
    return RepaintBoundary(
      key: _sheetKey,
      // The tables are fixed-width columns; a window narrower than them gets
      // a scrollbar rather than rows cut off at the edge.
      child: MinWidthScroll(
        minWidth: _costPageMinWidth(settings.showShipping),
        // Every word on the page can be selected and copied, not only the
        // ones in boxes.
        child: SelectionArea(
          child: ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(
              16,
              12,
              16,
              kFloatingButtonClearance,
            ),
            children: cardsIn(context),
          ),
        ),
      ),
    );
    });
  }

  // --- header: currency, tax, and the copy button --------------------------
  Widget _header(
    BuildContext context,
    AppStateProvider provider,
    CostEstimate estimate,
    AvFlowModel model,
  ) {
    final theme = Theme.of(context);
    final settings = provider.avCost;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CardHeading(
              title: 'Room Cost Estimate',
              titleStyle: theme.textTheme.titleLarge,
              actions: [
                // Every control drops out for the frame the screenshot
                // catches, so the image is the quote and nothing else.
                if (!_capturing) ...[
                  OutlinedButton.icon(
                    icon: const Icon(Icons.engineering, size: 18),
                    label: const Text('Labor rates'),
                    onPressed: () => showLaborRatesDialog(context, provider),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.price_change_outlined, size: 18),
                    label: const Text('Base costs'),
                    onPressed: () => showBaseCostsDialog(context, provider),
                  ),
                  // Only the open room's own page; a caller pricing another
                  // model has no room to compare or copy into.
                  if (widget.model == null) ...[
                    OutlinedButton.icon(
                      key: const ValueKey('cost_compare'),
                      icon: const Icon(Icons.compare_arrows, size: 18),
                      label: const Text('Compare'),
                      onPressed: () => showCompareRoomCosts(context, provider),
                    ),
                    PopupMenuButton<String>(
                      key: const ValueKey('cost_items_menu'),
                      tooltip: 'Copy, save or apply cost items',
                      onSelected: (v) => switch (v) {
                        'copy' => copyCostItemsFromRoom(context, provider),
                        'save' => saveCostPresetFromRoom(context, provider),
                        _ => applyCostPresetToRoom(context, provider),
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'copy',
                          child: ListTile(
                            dense: true,
                            leading: Icon(Icons.content_copy, size: 18),
                            title: Text('Copy from another room...'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'save',
                          child: ListTile(
                            dense: true,
                            leading: Icon(Icons.save_outlined, size: 18),
                            title: Text('Save as cost preset...'),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'apply',
                          child: ListTile(
                            dense: true,
                            leading: Icon(Icons.playlist_add, size: 18),
                            title: Text('Apply cost preset...'),
                          ),
                        ),
                      ],
                      child: const Padding(
                        padding: EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.request_quote_outlined, size: 18),
                            SizedBox(width: 6),
                            Text('Cost items'),
                            Icon(Icons.arrow_drop_down, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ],
                  // The picture, Save AV Setup and the exports moved to
                  // the toolbar's Screenshot, Save and Export menus, which
                  // offer the estimate's own versions while this tab is on
                  // screen - see cost_estimate_actions.dart.
                ] else
                  // The image needs a date on it: a quote nobody can tell the
                  // age of is a quote somebody quotes back at you next year.
                  Text(
                    reportTimestamp(),
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
            // WHO THIS PARAGRAPH IS FOR. It explains the page to the person
            // working on it - where the quantities come from, what a typed
            // price does, where the currency lives - and none of that is
            // anybody's business on the emailed copy. The image is a quote:
            // headings, what is being bought, and what it costs.
            PrintHide(
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Quantities are the devices on the AV diagram. Unit prices '
                  'come from the device catalog at the '
                  '${kPricingTierLabels[provider.pricingTier]?.toLowerCase()}. '
                  'A price typed here applies to this room only. The currency '
                  'symbol is set in App Config.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
            if (!_capturing && provider.isEstimateRoom) ...[
              const SizedBox(height: 12),
              const _EstimateRoomBar(),
            ],
            // A budgeted room is the one that has gear on the diagram and no
            // control blocks behind it, and this is the page somebody is on
            // when they decide to go and build them. Offering it here rather
            // than only on the System tab saves the trip to a tab that is
            // switched off in exactly the room that needs this.
            if (!_capturing && _needsControlSide(provider)) ...[
              const SizedBox(height: 10),
              // Side by side when there is room; on a phone the note goes
              // under the button, which alone is wider than the screen's
              // half and pushed the note off the right edge.
              LayoutBuilder(
                builder: (context, box) {
                  final note = Text(
                    '${provider.avDevicesWithoutControl.length} device'
                    '${provider.avDevicesWithoutControl.length == 1 ? '' : 's'} '
                    'on this estimate have no control block yet. This '
                    'creates one each, prefilled from the application '
                    'defaults and named in order, and flags any the module '
                    'library doesn\'t claim.',
                    style: theme.textTheme.bodySmall,
                  );
                  if (box.maxWidth < 640) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const BuildControlSideButton(),
                        const SizedBox(height: 6),
                        note,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      const BuildControlSideButton(),
                      const SizedBox(width: 10),
                      Expanded(child: note),
                    ],
                  );
                },
              ),
            ],
            // Room above the row for the note over the tax rate - see below.
            const SizedBox(height: 26),
            // A WRAP, so a narrow window moves the boxes to a second line
            // rather than pushing the last one off the card. The run spacing
            // leaves the note room when the tax rate lands on a second line.
            Wrap(
              spacing: 12,
              runSpacing: 22,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // The tier and the tax rate used to print here as a line of
                // prose. Both say themselves again where they belong - the
                // tax on its own line in the totals - and a quote that opens
                // by describing its own settings is a quote with a sentence
                // at the top that nobody it is sent to asked for.
                // Which of the catalog's two published prices this estimate is
                // costed from. On the page rather than only in App Config
                // because it is a question about THIS quote, and the answer
                // changes every figure below it.
                if (!_capturing) ...[
                SegmentedButton<PricingTier>(
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: [
                    for (final t in PricingTier.values)
                      ButtonSegment(
                        value: t,
                        label: Text(kPricingTierShort[t] ?? t.name),
                      ),
                  ],
                  selected: {provider.pricingTier},
                  onSelectionChanged: (s) => provider.setPricingTier(s.first),
                ),
                SizedBox(
                  width: 200,
                  child: LiveTextField(
                    fieldId: 'taxLabel',
                    initial: settings.taxLabel,
                    label: 'Tax name',
                    onChanged: (v) => provider.setAvCostTax(label: v),
                  ),
                ),
                SizedBox(
                  width: 130,
                  // Blank follows the project's rate, shown behind the box.
                  // Where the rate comes from is said ABOVE the box - drawn
                  // there without taking up height, so the box stays in line
                  // with tax name and the PDF boxes.
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: 4,
                        right: -40,
                        top: -19,
                        child: Text(
                          // The rate itself, when it is not this room's own:
                          // an empty box says nothing about what is charged.
                          settings.ownTaxRate
                              ? 'This room only'
                              : provider.openProjectRoom != null
                              ? 'Project rate: '
                                    '${trimNumber(provider.baseTaxPercent)}%'
                              : 'Default rate: '
                                    '${trimNumber(provider.baseTaxPercent)}%',
                          key: const ValueKey('cost_tax_source'),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: mutedInk(context, theme),
                          ),
                        ),
                      ),
                      LiveTextField(
                        fieldId: 'taxPercent',
                        initial: settings.ownTaxRate
                            ? trimNumber(settings.taxPercent)
                            : '',
                        label: 'Tax rate',
                        hint: trimNumber(provider.baseTaxPercent),
                        warn: (settings.ownTaxRate
                                ? settings.taxPercent
                                : provider.baseTaxPercent) ==
                            0,
                        hintIsValue: true,
                        suffix: '%',
                        numeric: true,
                        onChanged: (v) => v.trim().isEmpty
                            ? provider.clearAvCostOwnTax()
                            : provider.setAvCostTax(
                                percent: double.tryParse(v) ?? 0,
                              ),
                      ),
                    ],
                  ),
                ),
                // WHAT THE PDF IS HEADED. 'CTS Estimate', 'Audio Visual
                // Estimate' - blank prints the default.
                SizedBox(
                  width: 240,
                  child: LiveTextField(
                    key: const ValueKey('cost_pdf_title'),
                    fieldId: 'cost_pdf_title',
                    initial: settings.documentTitle,
                    label: 'PDF title',
                    hint: kDefaultEstimateTitle,
                    clearable: true,
                    onChanged: provider.setAvCostDocumentTitle,
                  ),
                ),
                // The line under it. Blank prints the room name, which is
                // what the hint shows.
                SizedBox(
                  width: 260,
                  child: LiveTextField(
                    key: const ValueKey('cost_pdf_subtitle'),
                    fieldId: 'cost_pdf_subtitle',
                    initial: settings.documentSubtitle,
                    label: 'PDF subtitle',
                    hint: model.roomTitle.isNotEmpty
                        ? model.roomTitle
                        : roomFolderName(provider),
                    clearable: true,
                    onChanged: provider.setAvCostDocumentSubtitle,
                  ),
                ),
                // Every other fixed word on the PDF.
                OutlinedButton.icon(
                  key: const ValueKey('cost_pdf_wording'),
                  icon: const Icon(Icons.text_fields, size: 18),
                  label: Text(
                    settings.pdfWords.isEmpty
                        ? 'PDF wording...'
                        : 'PDF wording (${settings.pdfWords.length})...',
                  ),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => ChangeNotifierProvider.value(
                      value: provider,
                      child: const _PdfWordingDialog(),
                    ),
                  ),
                ),
                ],
                if (!estimate.isComplete)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.info_outline,
                          size: 16,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '${estimate.unpricedDevices} device'
                            '${estimate.unpricedDevices == 1 ? ' has' : 's have'} '
                            'no price - the total below is short by whatever '
                            '${estimate.unpricedDevices == 1 ? 'it costs' : 'they cost'}.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// What the equipment table is sorted by, and the four words it takes to
  /// change it. A menu rather than a row of chips because it sits in a card
  /// heading that already wraps on a laptop.
  Widget _sortMenu(BuildContext context, AppStateProvider provider) {
    final theme = Theme.of(context);
    final current = provider.avCost.equipmentSort;
    return PopupMenuButton<CostEquipmentSort>(
      tooltip: 'What order the equipment is listed in',
      initialValue: current,
      // Picking a sort - even the one it is on - puts the rows in order
      // again; see [_steadyEquipment].
      onSelected: (sort) {
        setState(() => _equipmentOrder = null);
        provider.setAvCostEquipmentSort(sort);
      },
      itemBuilder: (_) => [
        for (final sort in CostEquipmentSort.values)
          PopupMenuItem(
            value: sort,
            child: Text(kCostEquipmentSortLabels[sort] ?? sort.name),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.sort, size: 16),
            const SizedBox(width: 6),
            Text(
              'Sort: ${kCostEquipmentSortLabels[current] ?? current.name}',
              style: theme.textTheme.labelLarge,
            ),
          ],
        ),
      ),
    );
  }

  /// Who makes what is on a line, for the headings the maker sort draws.
  /// A line off a catalog entry nobody has filled the maker in on says so,
  /// rather than joining whoever sorts next to it.
  static String _makerOf(CostLine line) {
    final maker = line.manufacturer.trim();
    return maker.isEmpty ? 'No manufacturer on the catalog entry' : maker;
  }

  /// The rule and the name over one vendor's block of the equipment table.
  Widget _makerHeading(BuildContext context, String maker) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: Row(
        children: [
          Text(
            maker,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Divider(height: 1, color: theme.dividerColor)),
        ],
      ),
    );
  }

  // --- equipment -----------------------------------------------------------

  /// [UI - ESTIMATE ORDER]: the order the equipment rows were in when the
  /// page opened (or the Sort menu was last used). The estimate is sorted by
  /// device name, and renaming a device re-sorts it - so a row being typed
  /// in jumped away mid-word. Rows keep their places until the page is left
  /// and opened again, or a sort is picked. A new line goes where the sort
  /// puts it: ahead of the row that follows it in the estimate.
  List<String>? _equipmentOrder;

  /// The room [_equipmentOrder] was taken for.
  String _equipmentOrderRoom = '';

  List<CostLine> _steadyEquipment(List<CostLine> lines, String room) {
    final known = _equipmentOrder;
    final keys = [for (final l in lines) l.key];
    // RE-SORTED whenever a line comes or goes, and for each room opened:
    // only a rename holds the rows where they are, so a name being typed
    // does not jump away mid-word.
    if (known == null ||
        room != _equipmentOrderRoom ||
        known.length != keys.length ||
        !keys.toSet().containsAll(known)) {
      _equipmentOrder = keys;
      _equipmentOrderRoom = room;
      return lines;
    }
    _equipmentOrder = steadyOrder(known, keys);
    final byKey = {for (final l in lines) l.key: l};
    return [for (final k in _equipmentOrder!) byKey[k]!];
  }

  /// Every part nobody is buying on this job: in kind, furnished by others
  /// or already in the room. Listed apart from what is bought.
  List<(String, CostLine)> _notBought(CostEstimate estimate) => [
    for (final (section, lines) in [
      ('Equipment', estimate.equipment),
      ('Rack hardware', estimate.hardware),
      ('Other items', estimate.extras),
    ])
      for (final l in lines)
        if (l.furnished) (section, l),
  ];

  /// The parts not bought on this job, in a card of their own rather than
  /// among the ones that are - each with who supplies it, what it is worth,
  /// and its button to put it back on the quote.
  Widget _notBoughtCard(
    BuildContext context,
    AppStateProvider provider,
    CostEstimate estimate,
  ) {
    final theme = Theme.of(context);
    final muted = mutedInk(context, theme);
    final rows = _notBought(estimate);
    final small = theme.textTheme.bodySmall?.copyWith(color: muted);
    Widget head(String t, {bool right = false}) => Text(
      t,
      textAlign: right ? TextAlign.right : TextAlign.left,
      style: theme.textTheme.labelMedium?.copyWith(color: muted),
    );
    return Card(
      key: const ValueKey('cost_not_bought_card'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CardHeading(
              title: 'Not bought on this job (${rows.length})',
              subtitle: 'in kind, furnished by others or already in the '
                  'room. Listed, but not in the total',
              actions: const [],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(flex: 3, child: head('Item')),
                Expanded(flex: 3, child: head('Model')),
                SizedBox(width: 56, child: head('Qty', right: true)),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: head('Supplied by')),
                SizedBox(width: 96, child: head('Value', right: true)),
                const SizedBox(width: kRowIconWidth),
              ],
            ),
            const Divider(height: 12),
            for (final (i, (section, line)) in rows.indexed)
              _stripe(
                context,
                i,
                Padding(
                  key: ValueKey('not_bought_${line.key}'),
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              line.description,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(section, style: small),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          partIdentity(
                            manufacturer: line.manufacturer,
                            model: line.model,
                            partNumber: line.partNumber,
                            description: line.description,
                          ),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: muted),
                        ),
                      ),
                      SizedBox(
                        width: 56,
                        child: Text(
                          trimNumber(line.furnishedCount),
                          textAlign: TextAlign.right,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: Text(
                          priceFromLabel(line),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      SizedBox(
                        width: 96,
                        child: _extendedCell(context, line, estimate.currency),
                      ),
                      // Back on the quote, or supplied by somebody else.
                      _furnishedButton(context, provider, line),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _equipmentCard(
    BuildContext context,
    AppStateProvider provider,
    CostEstimate estimate,
    AvFlowModel model,
  ) {
    final theme = Theme.of(context);
    final currency = estimate.currency;
    // Lines nobody is buying are listed in their own card - see
    // [_notBoughtCard].
    final equipment = _steadyEquipment(
      [for (final l in estimate.equipment) if (!l.furnished) l],
      provider.currentConfigPath,
    );
    final byMaker =
        provider.avCost.equipmentSort == CostEquipmentSort.manufacturer;
    final shipping = provider.avCost.showShipping;
    final cols = _withShipping(_kEquipmentCols, shipping);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // A HEADING THAT WRAPS, like every other card's. It was a Row
            // with an Expanded sentence in it, which held while the card had
            // two buttons on it; the sort picker was the third, and on a
            // laptop the row went over the edge of the card.
            _CardHeading(
              title: 'Equipment (${equipment.length} line'
                  '${equipment.length == 1 ? '' : 's'})',
              subtitle: 'counted off the signal flow diagram, plus anything '
                  'added here that is quoted without being drawn',
              actions: [
                // WHAT ORDER THE QUOTE IS IN. Kept with the estimate, not
                // with the window: an order is placed one vendor at a time,
                // and the person who sorted the quote that way wants the
                // screenshot and the workbook to agree with the screen.
                PrintHide(child: _sortMenu(context, provider)),
                // PER-ITEM SHIPPING, off until somebody needs it: a display
                // or a lectern that ships at its own price.
                PrintHide(
                  child: FilterChip(
                    key: const ValueKey('cost_shipping_toggle'),
                    avatar: const Icon(Icons.local_shipping_outlined, size: 16),
                    label: const Text('Shipping'),
                    tooltip: 'A shipping box per item on every table, added '
                        'to the total',
                    selected: shipping,
                    onSelected: provider.setAvCostShowShipping,
                  ),
                ),
                if (shipping)
                  PrintHide(
                    child: FilterChip(
                      key: const ValueKey('cost_shipping_taxable'),
                      label: const Text('Tax shipping'),
                      selected: provider.avCost.shippingTaxable,
                      onSelected: provider.setAvCostShippingTaxable,
                    ),
                  ),
                // One way on: the dialog takes a catalog part, or just a name
                // for a line whose details come later.
                PrintHide(child: TextButton.icon(
                  key: const ValueKey('cost_add_equipment'),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add equipment'),
                  onPressed: () => _addExtraPart(context, provider,
                      kind: _ExtraPart.equipment),
                )),
              ],
            ),
            const SizedBox(height: 8),
            _headerRow(context, cols),
            const Divider(height: 12),
            if (estimate.equipment.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No devices on the AV diagram yet. Place some on the '
                  'Signal Flow page and they\'ll show up here, or add a line '
                  'for something you\'re quoting that nobody\'s drawn.',
                ),
              ),
            for (int i = 0; i < equipment.length; i++) ...[
              // ONE HEADING PER MAKER, while the table is sorted by one. The
              // Model column names the product, never who makes it, so a list
              // silently grouped by vendor would look like a list in no order
              // at all.
              if (byMaker &&
                  (i == 0 ||
                      _makerOf(equipment[i - 1]) !=
                          _makerOf(equipment[i])))
                _makerHeading(context, _makerOf(equipment[i])),
              Builder(
                builder: (context) {
                  final line = equipment[i];
                  // Lines added here keep an editable name and quantity and a
                  // way out; a device on the diagram takes both from the
                  // drawing, which is the whole point of counting them there.
                  final extra = provider.avCost.extraEquipment
                      .where((i) => i.id == line.key)
                      .firstOrNull;
                  // The catalog entry this row is priced from, or '' when it
                  // is not priced from one — which is what decides whether
                  // the library button adds a part or edits one.
                  final catalogPart = extra != null
                      ? extra.catalogModel.trim()
                      : (isCatalogSource(line.source) ? line.model.trim() : '');
                  return _spot(line.key, _stripe(
                    context,
                    i,
                    Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: _gridRow(cols, [
                      // Device. The name and the model are one identity -
                      // "Projector 1" says nothing without "PowerLite L630U"
                      // beside it - so either cell, cut off, hovers to both.
                      extra == null
                          ? _lineNameField(provider, line)
                          : LiveTextField(
                              fieldId: 'eqpdesc_${extra.id}',
          lazy: true,
                              initial: extra.description,
                              hint: 'e.g. Owner-furnished display',
                              onChanged: (v) =>
                                  provider.updateAvCostExtraEquipment(
                                extra.copyWith(description: v),
                              ),
                            ),
                      // Model: maker, model and part number
                      _partCell(
                        context,
                        line: line,
                        typed: extra,
                        onEdit: provider.updateAvCostExtraEquipment,
                        onSwap: () => _swapUnit(
                          context,
                          provider,
                          line,
                          model,
                          extra: extra,
                        ),
                        note: extra == null
                            ? ''
                            : extra.spare
                            ? 'spare'
                            : extra.noControl
                            ? 'not in the config'
                            : 'not on the diagram',
                      ),
                      // Qty: always editable. On a drawn line it is how many
                      // the quote buys; the drawing keeps its own count, shown
                      // in the box when the two differ. Cleared, it follows
                      // the drawing again.
                      extra == null
                          ? Tooltip(
                              message: line.onDiagram == null
                                  ? 'The diagram counts '
                                        '${trimNumber(line.drawnQty)}'
                                  : 'The diagram counts '
                                        '${trimNumber(line.onDiagram!)}. '
                                        'Clear the box to follow it.',
                              child: _qtyStepper(
                                value: line.drawnQty,
                                what: line.description.trim().isEmpty
                                    ? 'this line'
                                    : line.description.trim(),
                                onChanged: (qty) => provider.setAvEquipmentQty(
                                  line.key,
                                  qty,
                                  drawn: line.onDiagram ?? line.drawnQty,
                                ),
                                onFewer: () => provider.removeAvEquipmentUnit(
                                  line.key,
                                  quoted: line.drawnQty,
                                ),
                                field: LiveTextField(
                                  key: ValueKey('eqpqty_drawn_${line.key}'),
                                  fieldId: 'eqpqty_drawn_${line.key}',
                                  initial: line.onDiagram == null
                                      ? ''
                                      : trimNumber(line.drawnQty),
                                  // The diagram's count, until one is typed.
                                  hint: trimNumber(
                                    line.onDiagram ?? line.drawnQty,
                                  ),
                                  hintIsValue: true,
                                  numeric: true,
                                  onChanged: (v) => provider.setAvEquipmentQty(
                                    line.key,
                                    v.trim().isEmpty ? null : double.tryParse(v),
                                    drawn: line.onDiagram ?? line.drawnQty,
                                  ),
                                  // Fewer typed takes units off the diagram,
                                  // once the typing is done.
                                  onDone: () =>
                                      provider.settleAvEquipmentQty(line.key),
                                ),
                              ),
                            )
                          : _qtyStepper(
                              value: extra.qty,
                              what: extra.description.trim().isEmpty
                                  ? 'this line'
                                  : extra.description.trim(),
                              onChanged: (qty) =>
                                  provider.updateAvCostExtraEquipment(
                                extra.copyWith(qty: qty),
                              ),
                              field: LiveTextField(
                                fieldId: 'eqpqty_${extra.id}',
                                initial: trimNumber(extra.qty),
                                numeric: true,
                                onChanged: (v) =>
                                    provider.updateAvCostExtraEquipment(
                                  extra.copyWith(
                                    qty: double.tryParse(v) ?? 0,
                                  ),
                                ),
                              ),
                            ),
                      // Spares, on a drawn line and a quoted one alike: the Qty
                      // beside it is what the room has, this is what the job
                      // buys on top. A line that is itself marked a spare has
                      // none of its own.
                      //
                      // The + and − beside it are how the quantity on a DRAWN
                      // line moves: the drawing says the room has three, and
                      // buying a fourth is a decision about the order rather
                      // than an edit to the room, so it lands here and the
                      // Total beside it follows.
                      extra == null || !extra.spare
                          ? _qtyStepper(
                              value: line.spareQty,
                              what: line.description.trim().isEmpty
                                  ? 'spare'
                                  : 'spare ${line.description.trim()}',
                              onChanged: (qty) =>
                                  provider.setAvEquipmentSpares(line.key, qty),
                              field: LiveTextField(
                                fieldId: 'eqpspare_${line.key}',
                                initial: line.spareQty == 0
                                    ? ''
                                    : trimNumber(line.spareQty),
                                hintIsValue: true,
                                numeric: true,
                                hint: '0',
                                onChanged: (v) => provider.setAvEquipmentSpares(
                                  line.key,
                                  double.tryParse(v) ?? 0,
                                ),
                              ),
                            )
                          : const _CellText(
                              '-',
                              numeric: true,
                              stepper: true,
                            ),
                      // Total
                      Text(
                        trimNumber(line.qty),
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      // Unit price. The box holds THIS ROOM'S price and
                      // nothing else. Showing the catalog figure in it made
                      // every line look like it had been quoted by hand, and
                      // left the box disagreeing with the row when the catalog
                      // or the base cost changed underneath it. Blank means
                      // "use whatever the row resolved to" — which the hint
                      // spells out.
                      LiveTextField(
                        fieldId: 'price_${line.key}',
                        initial: _roomPriceText(provider, line),
                        prefix: currency,
                        money: true,
                        numeric: true,
                        hint: _resolvedPriceHint(line),
                        hintIsValue: true,
                        onChanged: (v) {
                          final parsed = double.tryParse(v);
                          provider.setAvCostPrice(
                            line.key,
                            v.trim().isEmpty ? null : (parsed ?? 0),
                          );
                        },
                      ),
                      // Shipping for one unit, when the column is on.
                      if (shipping) _shippingCell(provider, line.key, currency),
                      // Extended
                      _extendedCell(context, line, currency),
                      // Price from - or who is furnishing it instead, which is
                      // the same question answered out of somebody else's
                      // budget.
                      Text(
                        priceFromLabel(line),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color:
                              line.source == PriceSource.none && !line.furnished
                              ? theme.colorScheme.error
                              : mutedInk(context, theme),
                        ),
                      ),
                      // The row's buttons, as ONE cell: the grid reserves the
                      // column, and what goes in it is this row's business.
                      Row(
                        // HARD AGAINST THE RIGHT-HAND EDGE, by construction.
                        // The slots happen to add up to the column width today
                        // - six buttons at forty each - and relying on that
                        // arithmetic is how the cluster drifts off the edge the
                        // first time somebody adds a button or changes
                        // [kRowIconWidth]. Aligning to the end pins it there
                        // whatever the numbers do, which is what keeps this
                        // row's trash can under every other table's.
                        mainAxisAlignment: MainAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _configFlag(
                            context,
                            provider,
                            line,
                            model,
                            extra: extra,
                          ),
                          // Somebody else is buying this one.
                          _furnishedButton(context, provider, line),
                          // WRONG BOX ON THE QUOTE. The commonest edit an
                          // estimate gets and the one that had to be made
                          // somewhere else: a display comes back at the wrong
                          // size, a switcher is one input short, the stakeholder
                          // asks what the cheaper matrix costs. Swapping here
                          // puts the new product under the drawn box — its
                          // connectors, its rack height, its power and its
                          // price — so the diagram, the rack and the total all
                          // move together instead of the quote quietly
                          // disagreeing with the drawing.
                          KeyedSubtree(
                            key: ValueKey('eqp_swap_${line.key}'),
                            child: avRowIcon(
                              Icons.find_replace,
                              extra != null
                                  ? 'Quote a different part on this line'
                                  : line.qty > 1
                                  ? 'Replace all '
                                        '${line.qty.toStringAsFixed(0)} with '
                                        'another model'
                                  : 'Replace this with another model',
                              () => _swapUnit(
                                context,
                                provider,
                                line,
                                model,
                                extra: extra,
                              ),
                            ),
                          ),
                          // Anything on this row can become a catalog entry —
                          // the box on the drawing as readily as the line
                          // somebody typed — and a row that already IS one
                          // opens it for editing instead. A price rise, a part
                          // number somebody finally found, a rack height that
                          // was guessed: all of it gets noticed while looking
                          // at a quote, and going to the Catalog tab to fix it
                          // means losing your place.
                          avRowIcon(
                            catalogPart.isEmpty
                                ? Icons.library_add_outlined
                                : _linkedIcon(line),
                            catalogPart.isEmpty
                                ? _addToCatalogTip(
                                    provider,
                                    line.model.isNotEmpty
                                        ? line.model
                                        : line.description,
                                  )
                                : _linkedTip(line, catalogPart, 'catalog'),
                            catalogPart.isNotEmpty
                                ? () => _editCatalogFromLine(
                                    context,
                                    provider,
                                    catalogPart,
                                    line,
                                  )
                                : extra != null
                                ? () => _addLineToCatalog(
                                    context,
                                    provider,
                                    extra,
                                    kind: _ExtraPart.equipment,
                                  )
                                : () => _addToCatalog(
                                    context,
                                    provider,
                                    suggestedModel: line.model.isNotEmpty
                                        ? line.model
                                        : line.description,
                                    manufacturer: line.manufacturer,
                                    partNumber: line.partNumber,
                                    category: line.category,
                                    price:
                                        provider.avCost
                                                .priceOverrides[line.key] ??
                                            line.unitPrice,
                                    priceKey: line.key,
                                    // A device with no model has nothing for
                                    // the estimate to match the new entry
                                    // against.
                                    unlinkedNote: line.model.isEmpty
                                        ? 'This device has no model, so the '
                                              'row can\'t pick the entry up on '
                                              'its own. Set the model on the '
                                              'Devices tab to the name below '
                                              'and it will.'
                                        : null,
                                  ),
                          ),
                          // Both kinds of line can carry a typed figure, so
                          // both get the way back off it - and the two rows
                          // keep the same buttons in the same places, which is
                          // what stops the delete below landing under
                          // somebody's cursor a column early.
                          avRowIcon(
                            Icons.restart_alt,
                            'Back to the catalog price',
                            line.source == PriceSource.override
                                ? () => provider.setAvCostPrice(line.key, null)
                                : null,
                          ),
                          // LAST, and red. A typed line is only a price and
                          // goes on its own; a drawn one takes its boxes, its
                          // cables, its rack slots and its control blocks with
                          // it, and the wizard's count comes down to match.
                          // Both ask first - see [_deleteLine].
                          KeyedSubtree(
                            key: ValueKey('eqp_delete_${line.key}'),
                            child: avRowIcon(
                              Icons.delete_outline,
                              extra != null
                                  ? 'Remove this line from the quote'
                                  : line.qty > 1
                                  ? 'Delete all '
                                        '${line.drawnQty.toStringAsFixed(0)} '
                                        'from the room'
                                  : 'Delete this from the room',
                              () => _deleteLine(
                                context,
                                provider,
                                line,
                                model,
                                extra: extra,
                              ),
                              danger: true,
                            ),
                          ),
                        ],
                      ),
                    ], rowKey: ValueKey('gridrow_eqp_${line.key}')),
                    ),
                  ));
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  // --- rack hardware -------------------------------------------------------

  /// The plates, shelves and drawers in the racks. Read-only here: they are
  /// placed on the Racks tab, because where a blank goes is a rack decision,
  /// not a pricing one. What IS editable here is the price this job paid.
  Widget _hardwareCard(
    BuildContext context,
    AppStateProvider provider,
    CostEstimate estimate,
  ) {
    final theme = Theme.of(context);
    final currency = estimate.currency;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Rack hardware',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                PrintHide(child: TextButton.icon(
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add hardware'),
                  onPressed: () => _addExtraPart(context, provider,
                      kind: _ExtraPart.hardware),
                )),
              ],
            ),
            // Where these come from, for whoever is filling the estimate
            // in - see [_CardHeading], which drops its own subtitle for
            // the same reason. This card builds its heading by hand. On a
            // line of its own: squeezed between the title and the button it
            // wrapped a word a line on a phone.
            PrintHide(
              child: Text(
                'Placed on the Racks tab, plus anything added here that is '
                'bought but not racked.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: mutedInk(context, theme),
                ),
              ),
            ),
            if (estimate.hardware.isEmpty)
              // An empty section prints as an empty section. What to do about
              // it is an instruction to the person filling the estimate in,
              // and the copy that gets sent out is not addressed to them.
              PrintHide(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'None yet. A rack of gear also has blanks, vents and a '
                    'shelf or two in it. Add them on the Racks tab, or add '
                    'one here when it\'s bought without going in a frame.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              )
            else ...[
              const SizedBox(height: 8),
              _headerRow(
                context,
                _withShipping(_kHardwareCols, provider.avCost.showShipping),
              ),
              const Divider(height: 12),
              for (final (i, line) in estimate.hardware
                  .where((l) => !l.furnished)
                  .indexed)
                Builder(
                  builder: (context) {
                    // Lines added here (rather than placed in a frame) keep an
                    // editable quantity and a way out; a racked one takes both
                    // from the elevation.
                    final extra = provider.avCost.extraHardware
                        .where((i) => i.id == line.key)
                        .firstOrNull;
                    // The parts-list entry this row is priced from, or '' —
                    // see the equipment table's row for what it decides.
                    final catalogPart = extra != null
                        ? extra.catalogModel.trim()
                        : (isCatalogSource(line.source)
                              ? (line.model.trim().isNotEmpty
                                    ? line.model.trim()
                                    : line.description.trim())
                              : '');
                    return _spot(line.key, _stripe(
                      context,
                      i,
                      Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: _gridRow(
                      _withShipping(
                        _kHardwareCols,
                        provider.avCost.showShipping,
                      ), [
                      // Item
                      Row(
                        children: [
                          Icon(
                            iconForRackItem(line.category),
                            size: 15,
                            color: mutedInk(context, theme),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: extra == null
                                ? _lineNameField(provider, line)
                                : LiveTextField(
                                    fieldId: 'hwdesc_${extra.id}',
          lazy: true,
                                    initial: extra.description,
                                    hint: 'e.g. Spare 2U shelf',
                                    onChanged: (v) =>
                                        provider.updateAvCostExtraHardware(
                                      extra.copyWith(description: v),
                                    ),
                                  ),
                          ),
                        ],
                      ),
                      // Model: maker, model and part number
                      _partCell(
                        context,
                        line: line,
                        typed: extra,
                        onEdit: provider.updateAvCostExtraHardware,
                        onSwap: () => _swapHardware(
                          context,
                          provider,
                          line,
                          extra: extra,
                        ),
                      ),
                      // Kind
                      Text(
                        extra == null
                            ? (line.category.isEmpty ? '-' : line.category)
                            : '${line.category.isEmpty ? 'Hardware'
                                  : line.category} · not racked',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: mutedInk(context, theme),
                        ),
                      ),
                      // Qty
                      extra == null
                          ? _CellText(
                              '×${line.qty.toStringAsFixed(0)}',
                              numeric: true,
                            )
                          : LiveTextField(
                              fieldId: 'hwqty_${extra.id}',
                              initial: trimNumber(extra.qty),
                              numeric: true,
                              onChanged: (v) =>
                                  provider.updateAvCostExtraHardware(
                                extra.copyWith(
                                  qty: double.tryParse(v) ?? 0,
                                ),
                              ),
                            ),
                      // Unit price
                      LiveTextField(
                        fieldId: 'price_${line.key}',
                        initial: _roomPriceText(provider, line),
                        prefix: currency,
                        money: true,
                        numeric: true,
                        hint: _resolvedPriceHint(line),
                        hintIsValue: true,
                        onChanged: (v) {
                          final parsed = double.tryParse(v);
                          provider.setAvCostPrice(
                            line.key,
                            v.trim().isEmpty ? null : (parsed ?? 0),
                          );
                        },
                      ),
                      if (provider.avCost.showShipping)
                        _shippingCell(provider, line.key, currency),
                      // Extended
                      _extendedCell(context, line, currency),
                      // Price from - or who is furnishing it instead, which is
                      // the same question answered out of somebody else's
                      // budget.
                      Text(
                        priceFromLabel(line),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color:
                              line.source == PriceSource.none && !line.furnished
                              ? theme.colorScheme.error
                              : mutedInk(context, theme),
                        ),
                      ),
                      // The row's buttons, as one cell, hard against the
                      // right-hand edge - see the equipment table's.
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // A shelf out of the store, a plate the cabinet shop
                          // provides: in the frame, and not on this invoice.
                          _furnishedButton(context, provider, line),
                          // THE WRONG PLATE. A vent where a blank should be, a
                          // 1U shelf that has to be 2U, a plate from the maker
                          // the stakeholder will not have: the same edit the
                          // equipment table has, made where the money is. It
                          // reaches every item in the frames the row counts,
                          // so the elevation and the quote move together.
                          KeyedSubtree(
                            key: ValueKey('hw_swap_${line.key}'),
                            child: avRowIcon(
                              Icons.find_replace,
                              extra != null
                                  ? 'Quote a different part on this line'
                                  : line.qty > 1
                                  ? 'Replace all '
                                        '${line.qty.toStringAsFixed(0)} in the '
                                        'racks with another part'
                                  : 'Replace this with another part',
                              () => _swapHardware(
                                context,
                                provider,
                                line,
                                extra: extra,
                              ),
                            ),
                          ),
                          // Placed hardware is promoted the same way a typed
                          // line is, and the items in the frames are stamped
                          // with the new entry so the elevation and the quote
                          // agree.
                          avRowIcon(
                            catalogPart.isEmpty
                                ? Icons.library_add_outlined
                                : _linkedIcon(line),
                            catalogPart.isEmpty
                                ? _addToCatalogTip(provider, line.description)
                                : _linkedTip(line, catalogPart, 'catalog'),
                            catalogPart.isNotEmpty
                                ? () => _editCatalogFromLine(
                                    context,
                                    provider,
                                    catalogPart,
                                    line,
                                  )
                                : extra != null
                                ? () => _addLineToCatalog(
                                    context,
                                    provider,
                                    extra,
                                    kind: _ExtraPart.hardware,
                                  )
                                : () => _addToCatalog(
                                    context,
                                    provider,
                                    suggestedModel: line.description,
                                    manufacturer: line.manufacturer,
                                    partNumber: line.partNumber,
                                    category: line.category.isEmpty
                                        ? kCategoryRackHardware
                                        : line.category,
                                    rackUnits: provider.avRackItems
                                            .where((i) =>
                                                i.label.trim().toLowerCase() ==
                                                line.description
                                                    .trim()
                                                    .toLowerCase())
                                            .firstOrNull
                                            ?.rackUnits ??
                                        1,
                                    price: provider.avCost
                                            .priceOverrides[line.key] ??
                                        line.unitPrice,
                                    rackItemLabel: line.description,
                                    priceKey: line.key,
                                  ),
                          ),
                          // Both kinds of line can carry a typed figure, so
                          // both get the way back off it - in its OWN slot,
                          // rather than the one the trash can wants.
                          avRowIcon(
                            Icons.restart_alt,
                            'Back to the catalog price',
                            line.source == PriceSource.override
                                ? () => provider.setAvCostPrice(line.key, null)
                                : null,
                          ),
                          // LAST, under every other table's delete. Placed
                          // hardware has no trash can of its own - where a
                          // blank goes is a rack decision, made on the Racks
                          // tab - so it blanks the slot rather than closing
                          // the gap and walking the four buttons beside it
                          // out of line with the rest of the page.
                          if (extra != null)
                            KeyedSubtree(
                              key: ValueKey('hw_delete_${line.key}'),
                              child: avRowIcon(
                                Icons.delete_outline,
                                'Remove this line from the quote',
                                () => _removeTiedLine(
                                  context,
                                  provider,
                                  key: line.key,
                                  name: line.description,
                                  remove: () => provider
                                      .removeAvCostExtraHardware(extra.id),
                                ),
                                danger: true,
                              ),
                            )
                          else
                            _rowSlotGap,
                        ],
                      ),
                    ], rowKey: ValueKey('gridrow_hw_${line.key}')),
                ),
                    ));
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  // --- cabling -------------------------------------------------------------

  /// Cable, counted off the diagram rather than guessed. Every run drawn on
  /// the Signal Flow page is one lead of its signal type; spares are typed in
  /// on top, because "three more HDMI leads" is a decision and not something
  /// the drawing can be read to imply.
  Widget _cablingCard(
    BuildContext context,
    AppStateProvider provider,
    CostEstimate estimate,
    AvFlowModel model,
  ) {
    final theme = Theme.of(context);
    final currency = estimate.currency;
    final settings = provider.avCost;
    final drawn = countCableRuns(model);
    final library = provider.avDeviceLibrary;

    // The runs the table actually draws a row for. Held here rather than
    // filtered inside the list, so the zebra counts rows on the sheet rather
    // than entries it walked past — a stripe that skipped an entry would put
    // two washed rows together and stop reading as an alternation at all.
    final countedCabling = [
      for (final line in estimate.cabling)
        if (cableSignalOfKey(line.key) != null) line,
    ];

    // Types with runs on the diagram, plus any that only have spares — a
    // spare for a type you didn't draw is still cable somebody is buying.
    final types = <SignalType>{
      ...drawn.keys,
      for (final key in settings.cableSpares.keys)
        if (cableSignalOfKey(key) != null) cableSignalOfKey(key)!,
    }.toList()..sort((a, b) => a.index.compareTo(b.index));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CardHeading(
              title: 'Cabling',
              subtitle: 'one lead per run on the signal flow diagram',
              actions: [
                PrintHide(child: TextButton.icon(
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add cable'),
                  onPressed: () => _addExtraPart(context, provider,
                      kind: _ExtraPart.cable),
                )),
                // Every run the config describes onto the drawing, which is
                // what this card counts.
                if (provider.roomConfig.isNotEmpty)
                  PrintHide(child: TextButton.icon(
                    key: const ValueKey('cost_add_all_cables'),
                    icon: const Icon(Icons.cable, size: 16),
                    label: const Text('Add all cables from config'),
                    onPressed: () {
                      final messenger = ScaffoldMessenger.of(context);
                      final note = addAllCablesNote(
                          addAllCablesFromConfig(provider));
                      showTimedSnackBar(
                          messenger, SnackBar(content: Text(note)));
                    },
                  )),
                // The switch and the word it belongs to are one control, so
                // they wrap as one rather than ending up on separate lines.
                PrintHide(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Switch(
                        value: settings.includeCabling,
                        onChanged: (v) => provider.setAvCostIncludeCabling(v),
                      ),
                      const SizedBox(width: 4),
                      const Text('Include', style: TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
              ],
            ),
            if (!settings.includeCabling)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Cabling is left out of this estimate. Turn it back on to '
                  'quote the runs on the diagram.',
                  style: theme.textTheme.bodySmall,
                ),
              )
            else if (types.isEmpty && settings.extraCables.isEmpty)
              PrintHide(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'No cables drawn yet. Draw the runs on the Signal Flow '
                    'page and they\'re counted and priced here. Prices per '
                    'cable type live on the Catalog tab under "Cable". Cable '
                    'that isn\'t a run on the drawing, like a spool or a bag '
                    'of patch leads, goes in with "Add cable".',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              )
            else ...[
              const SizedBox(height: 8),
              _headerRow(
                context,
                _withShipping(_kCablingCols, provider.avCost.showShipping),
              ),
              const Divider(height: 12),
              // ONE ROW PER LINE THE ESTIMATE MADE, not one per signal type.
              // A room whose HDMI is stocked at 3 ft, 6 ft and 25 ft buys
              // three different things at three different prices, and a single
              // row for "HDMI" is a row that is wrong in both directions at
              // once. A type with one entry (or none) still comes out as the
              // one row it always did.
              for (final (i, line) in countedCabling.indexed)
                  Builder(
                    builder: (context) {
                      final signal = cableSignalOfKey(line.key)!;
                      // EVERY LENGTH GETS ITS OWN SPARES BOX. A length is
                      // what gets ordered — two spare 3 ft patch leads and
                      // two spare 50 ft runs are two decisions at two prices
                      // — so one box against "HDMI" could only ever record
                      // one of them.
                      final spares = provider.avCableSpares(line.key);
                      final runs = line.qty - spares;
                      final catalog =
                          library.templateForModel(line.model) ??
                              library.cableForSignal(signal);
                      return _spot(line.key, _stripe(
                        context,
                        i,
                        Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: _gridRow(
                            _withShipping(
                              _kCablingCols,
                              provider.avCost.showShipping,
                            ), [
                          // Cable type
                          Row(
                            children: [
                              Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: provider.avSignalColor(signal),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _lineNameField(provider, line),
                              ),
                            ],
                          ),
                          // Model
                          _partCell(context, line: line),
                          // Drawn
                          Text(
                            trimNumber(runs),
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 13),
                          ),
                          // Not drawn - none: these are the diagram's runs.
                          Text(
                            '-',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 13,
                              color: mutedInk(context, theme),
                            ),
                          ),
                          // Spares
                          LiveTextField(
                            fieldId: 'spare_${line.key}',
                            initial: spares == 0 ? '' : trimNumber(spares),
                            numeric: true,
                            hint: '0',
                            hintIsValue: true,
                            onChanged: (v) => provider.setAvCableSpares(
                              line.key,
                              double.tryParse(v) ?? 0,
                            ),
                          ),
                          // Total
                          Text(
                            trimNumber(line.qty),
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          // Unit price
                          LiveTextField(
                            fieldId: 'cableprice_${line.key}',
                            initial: _roomPriceText(provider, line),
                            prefix: currency,
                            money: true,
                            numeric: true,
                            hint: _resolvedPriceHint(line),
                            hintIsValue: true,
                            onChanged: (v) {
                              final parsed = double.tryParse(v);
                              provider.setAvCostPrice(
                                line.key,
                                v.trim().isEmpty ? null : (parsed ?? 0),
                              );
                            },
                          ),
                          if (provider.avCost.showShipping)
                            _shippingCell(provider, line.key, currency),
                          // Extended
                          _extendedCell(context, line, currency),
                          // The row's buttons, as one cell, hard against the
                          // right-hand edge - see the equipment table's.
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // The shop's typical figure for a lead of this
                              // type and length, on the shared card rather
                              // than on this room — see [_setCableBaseCost].
                              avRowIcon(
                                Icons.price_change_outlined,
                                line.source == PriceSource.baseCost
                                    ? 'Priced off the base-cost card. Edit '
                                          'that figure'
                                    : 'Set a base cost for this cable length',
                                () => _setCableBaseCost(
                                  context,
                                  provider,
                                  signal: signal,
                                  lengthFt: (catalog?.cableLengthFt ?? 0) > 0
                                      ? catalog!.cableLengthFt
                                      : cableKeyParts(line.key).lengthFt,
                                ),
                              ),
                              // The tag button, in the slot the tables above
                              // use for it. THE RUNS SOMEBODY ELSE PULLS. The commonest
                              // one there is: the network department provides
                              // and terminates the cat6, and the room still
                              // has every one of those runs on its schedule.
                              _furnishedButton(context, provider, line),
// WHICH LEAD THIS LENGTH IS BOUGHT AS. The
                              // estimate picks the shortest stock lead that
                              // reaches the run, which is right until the job
                              // is plenum, or the stakeholder takes one brand
                              // only. The runs and the spares stay counted off
                              // the drawing — only the product changes.
                              KeyedSubtree(
                                key: ValueKey('cbl_swap_${line.key}'),
                                child: avRowIcon(
                                  Icons.find_replace,
                                  catalog == null
                                      ? 'Buy this run as a catalog cable'
                                      : 'Buy this run as a different cable',
                                  () => _swapCable(
                                    context,
                                    provider,
                                    line,
                                    signal: signal,
                                  ),
                                ),
                              ),
                              // A counted run is priced off the cable TYPE.
                              // When that type has an entry there is nothing
                              // to promote; when it has none, this is where
                              // the room's cable finally gets one, tagged with
                              // the signal so every future room's runs price
                              // themselves off it.
                              avRowIcon(
                                catalog == null
                                    ? Icons.library_add_outlined
                                    : _linkedIcon(line),
                                catalog == null
                                    ? 'Add this cable type to the catalog'
                                    : _linkedTip(line, catalog.model, 'catalog'),
                                catalog != null
                                    ? () => _editCatalogFromLine(
                                          context,
                                          provider,
                                          catalog.model,
                                          line,
                                        )
                                    : () => _addToCatalog(
                                          context,
                                          provider,
                                          suggestedModel:
                                              '${kSignalLabels[signal] ?? signal.name} cable',
                                          category: kCategoryCable,
                                          cableSignal: signal,
                                          price: provider.avCost
                                                  .priceOverrides[line.key] ??
                                              line.unitPrice,
                                          priceKey: line.key,
                                        ),
                              ),
                              avRowIcon(
                                Icons.restart_alt,
                                'Back to the catalog price',
                                line.source == PriceSource.override
                                    ? () =>
                                        provider.setAvCostPrice(line.key, null)
                                    : null,
                              ),
                              // No trash can on a counted run: the runs are
                              // the drawing's to say, and one is removed by
                              // deleting it on the Signal Flow page. The slot
                              // stays, so the four buttons beside it keep
                              // their places under the other cards'.
                              _rowSlotGap,
                            ],
                          ),
                        ], rowKey: ValueKey('gridrow_cbl_${line.key}')),
                      ),
                      ));
                    },
                  ),
              // Cable bought for the job that no run on the diagram accounts
              // for. Listed under the counted runs so the two are read
              // together, and labeled so nobody looks for it on the drawing.
              for (final (i, item) in settings.extraCables.indexed)
                Builder(
                  builder: (context) {
                    final line = estimate.cabling
                        .where((l) => l.key == item.id)
                        .firstOrNull;
                    // Carries on from the counted runs above rather than
                    // restarting: the two loops are one table to read.
                    return _spot(item.id, _stripe(
                      context,
                      countedCabling.length + i,
                      Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: _gridRow(
                            _withShipping(
                              _kCablingCols,
                              provider.avCost.showShipping,
                            ), [
                          // Cable type
                          Row(
                            children: [
                              Icon(Icons.shopping_bag_outlined,
                                  size: 15, color: mutedInk(context, theme)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: LiveTextField(
                                  fieldId: 'cbldesc_${item.id}',
          lazy: true,
                                  initial: item.description,
                                  hint: 'e.g. Cat6A spool, 1000 ft',
                                  onChanged: (v) =>
                                      provider.updateAvCostExtraCable(
                                    item.copyWith(description: v),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          // Model
                          _partCell(
                            context,
                            line: line,
                            typed: item,
                            onEdit: provider.updateAvCostExtraCable,
                            onSwap: () => _swapExtraLine(
                              context,
                              provider,
                              item,
                              kind: _ExtraPart.cable,
                            ),
                          ),
                          // Drawn - none of it is, which is the point.
                          Text(
                            '-',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 13,
                              color: mutedInk(context, theme),
                            ),
                          ),
                          // Not drawn: what the job needs of it.
                          LiveTextField(
                            fieldId: 'cblqty_${item.id}',
                            initial: trimNumber(item.qty),
                            numeric: true,
                            onChanged: (v) => provider.updateAvCostExtraCable(
                              item.copyWith(qty: double.tryParse(v) ?? 0),
                            ),
                          ),
                          // Spares, their own thing, on top of it.
                          LiveTextField(
                            fieldId: 'cblspare_${item.id}',
                            initial: provider.avEquipmentSpares(item.id) == 0
                                ? ''
                                : trimNumber(
                                    provider.avEquipmentSpares(item.id)),
                            numeric: true,
                            hint: '0',
                            hintIsValue: true,
                            onChanged: (v) => provider.setAvEquipmentSpares(
                              item.id,
                              double.tryParse(v) ?? 0,
                            ),
                          ),
                          // Total
                          Text(
                            trimNumber(item.qty +
                                provider.avEquipmentSpares(item.id)),
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          // Unit price
                          LiveTextField(
                            fieldId: 'cblprice_${item.id}',
                            initial:
                                line == null ? '' : _roomPriceText(provider, line),
                            prefix: currency,
                            money: true,
                            numeric: true,
                            hint: line == null || line.unitPrice <= 0
                                ? 'unpriced'
                                : trimNumber(line.unitPrice),
                            hintIsValue: true,
                            onChanged: (v) {
                              final parsed = double.tryParse(v);
                              provider.setAvCostPrice(
                                item.id,
                                v.trim().isEmpty ? null : (parsed ?? 0),
                              );
                            },
                          ),
                          if (provider.avCost.showShipping)
                            _shippingCell(provider, item.id, currency),
                          // Extended
                          line == null
                              ? Text(
                                  formatMoney(0, currency),
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                )
                              : _extendedCell(context, line, currency),
                          // The row's buttons, hard against the right-hand
                          // edge - see the equipment table's.
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // A spool is not a length of anything, so there
                              // is no base cost to set - and blanking that
                              // slot is what keeps the buttons after it under
                              // the counted run's above.
                              _rowSlotGap,
                              if (line != null)
                                _furnishedButton(context, provider, line)
                              else
                                const SizedBox(
                                  width: kRowIconWidth,
                                  height: 34,
                                ),
                              KeyedSubtree(
                                key: ValueKey('cbl_swap_${item.id}'),
                                child: avRowIcon(
                                  Icons.find_replace,
                                  'Quote a different cable on this line',
                                  () => _swapExtraLine(
                                    context,
                                    provider,
                                    item,
                                    kind: _ExtraPart.cable,
                                  ),
                                ),
                              ),
                              avRowIcon(
                                item.catalogModel.isEmpty
                                    ? Icons.library_add_outlined
                                    : _linkedIcon(line),
                                item.catalogModel.isEmpty
                                    ? _addToCatalogTip(
                                        provider,
                                        item.description,
                                      )
                                    : _linkedTip(
                                        line,
                                        item.catalogModel,
                                        'catalog',
                                      ),
                                item.catalogModel.isNotEmpty
                                    ? () => _editCatalogFromLine(
                                          context,
                                          provider,
                                          item.catalogModel,
                                          line,
                                        )
                                    : () => _addLineToCatalog(
                                          context,
                                          provider,
                                          item,
                                          kind: _ExtraPart.cable,
                                        ),
                              ),
                              // A typed line carries a typed figure too, so it
                              // gets the way back off it in the same slot the
                              // counted run has it.
                              avRowIcon(
                                Icons.restart_alt,
                                'Back to the catalog price',
                                line != null &&
                                        line.source == PriceSource.override
                                    ? () =>
                                        provider.setAvCostPrice(line.key, null)
                                    : null,
                              ),
                              KeyedSubtree(
                                key: ValueKey('cbl_delete_${item.id}'),
                                child: avRowIcon(
                                  Icons.delete_outline,
                                  'Remove this line from the quote',
                                  () => _removeTiedLine(
                                    context,
                                    provider,
                                    key: item.id,
                                    name: item.description,
                                    remove: () =>
                                        provider.removeAvCostExtraCable(item.id),
                                  ),
                                  danger: true,
                                ),
                              ),
                            ],
                          ),
                        ], rowKey: ValueKey('gridrow_cbl_${item.id}')),
                    ),
                    ));
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  // --- adding a part that is not on the drawing ----------------------------

  /// Picks a catalog part and adds it to the estimate without it appearing on
  /// any drawing.
  ///
  /// Both cards need this for the same reason: not everything on an order is
  /// on a diagram. A spare shelf, a box of blanks, a spool of Cat6A and the
  /// bag of patch leads are all real money, and none of them is a rack slot or
  /// a run between two ports. Before this they had to go in "Other items",
  /// divorced from the parts list and invisible to anyone reading the hardware
  /// or cabling totals.
  Future<void> _addExtraPart(
    BuildContext context,
    AppStateProvider provider, {
    required _ExtraPart kind,
  }) async {
    final library = provider.avDeviceLibrary;
    final parts = switch (kind) {
      _ExtraPart.equipment => library.equipment,
      _ExtraPart.cable => library.cables,
      _ExtraPart.hardware => library.rackHardware,
      _ExtraPart.misc => library.miscItems,
    };
    final searchController = TextEditingController();
    final qtyController = TextEditingController(text: '1');
    final nameController = TextEditingController();
    // For a part the catalog does not have: who makes it, what it is ordered
    // as.
    final makerController = TextEditingController();
    final partController = TextEditingController();
    String? selectedModel;
    var placement = EquipmentPlacement.estimateOnly;
    // A cable's length in feet; 0 is not given.
    var lengthFt = 0.0;
    // Every catalog entry, not only this card's kind. A pick is filed where
    // its category puts it - see [_partKindFor].
    var showAll = false;
    // Given from our stock: on the line, not in the total. A part off the
    // catalog takes the value typed for it.
    var fromStock = false;
    final valueController = TextEditingController();

    final added = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final pool = showAll ? library.active : parts;
          final matches =
              searchCatalog(pool, searchController.text, limit: pool.length);
          // Where the pick goes: its own kind, or this card's when nothing
          // from the catalog is picked.
          final pickedEntry = library.templateForModel(selectedModel ?? '');
          final into =
              pickedEntry == null ? kind : _partKindFor(pickedEntry);
          // Never taller than the window, title and buttons included.
          final boxHeight = math.max(
            320.0,
            math.min(
              into == _ExtraPart.equipment ? 800.0 : 640.0,
              MediaQuery.sizeOf(ctx).height - 200,
            ),
          );
          // A short dialog (a large Interface Size): the notes go in a
          // tooltip, so the list and its scrollbar fit without scrolling.
          final tight = boxHeight < 480;
          final about = switch (kind) {
                      _ExtraPart.equipment =>
                        'A box on the quote that isn\'t on the diagram: '
                            'something someone else is installing, a spare, '
                            'or a stand-in for a decision that hasn\'t been '
                            'made. It\'s quoted with the drawn devices and '
                            'marked as not on the diagram. Pick nothing and '
                            'it goes on as a plain line at whatever price you '
                            'type.',
                      _ExtraPart.cable =>
                        'Cable that isn\'t a run on the diagram, like a '
                            'spool, a bag of patch leads or a drop someone '
                            'else is pulling. It\'s quoted with the counted '
                            'runs and marked as miscellaneous.',
                      _ExtraPart.hardware =>
                        'Hardware bought for the job without going into a '
                            'frame here. It\'s quoted with the racked hardware '
                            'and marked as not racked.',
                      _ExtraPart.misc =>
                        'A billable line off the catalog, like a license, a '
                            'mount, a rental or a trip charge. It keeps its '
                            'catalog price, so a revision reaches every '
                            'estimate that uses it. Add them on the Device '
                            'Editor with "New cost item".',
          };
          const howTo = 'Pick it from the catalog, or type a name below and '
              'fill in the maker, part number and price on the line later.';
          final title = switch (kind) {
            _ExtraPart.equipment => 'Add equipment',
            _ExtraPart.cable => 'Add cable',
            _ExtraPart.hardware => 'Add rack hardware',
            _ExtraPart.misc => 'Add other items',
          };
          return AlertDialog(
            title: tight
                ? Row(
                    children: [
                      Flexible(child: Text(title)),
                      const SizedBox(width: 8),
                      Tooltip(
                        key: const ValueKey('add_part_about'),
                        message: '$about\n\n$howTo',
                        child: const Icon(Icons.info_outline, size: 20),
                      ),
                    ],
                  )
                : Text(title),
            content: SizedBox(
              width: 560,
              height: boxHeight,
              // SCROLLS AS A WHOLE, the list a height of its own. A fixed
              // column gave the list whatever the notes and boxes left, and at
              // a large interface size that was nothing: no items showed.
              child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!tight) ...[
                    Text(about, style: Theme.of(ctx).textTheme.bodySmall),
                    const SizedBox(height: 6),
                    Text(
                      howTo,
                      key: const ValueKey('add_part_note'),
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: searchController,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: switch (kind) {
                        _ExtraPart.equipment => 'Search the device catalog',
                        _ExtraPart.cable => 'Search the cable types',
                        _ExtraPart.hardware => 'Search the parts list',
                        _ExtraPart.misc => 'Search the cost items',
                      },
                      prefixIcon: const Icon(Icons.search, size: 20),
                      isDense: true,
                      border: const OutlineInputBorder(),
                      suffixIcon: ClearFieldButton(
                        controller: searchController,
                        onCleared: () => setLocal(() {}),
                      ),
                    ),
                    onChanged: (_) => setLocal(() {}),
                  ),
                  SwitchListTile(
                    key: const ValueKey('add_show_all'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'All catalog items. Each goes where its category '
                      'files it',
                    ),
                    value: showAll,
                    onChanged: (v) => setLocal(() => showAll = v),
                  ),
                  SizedBox(
                    key: const ValueKey('add_part_list'),
                    // Tight: what the search and the switch leave.
                    height: tight
                        ? math.max(160.0, boxHeight - 120)
                        : math.max(
                            240.0,
                            (MediaQuery.sizeOf(ctx).height - 200) * 0.45,
                          ),
                    child: matches.isEmpty
                        ? Center(
                            child: Text(
                              'Nothing in the catalog matches. Name it below '
                              'and type its price on the line instead.',
                              textAlign: TextAlign.center,
                              style: Theme.of(ctx).textTheme.bodySmall,
                            ),
                          )
                        : ListView.builder(
                            itemCount: matches.length,
                            itemBuilder: (ctx, i) {
                              final t = matches[i];
                              final price =
                                  t.priceForTier(provider.pricingTier);
                              return ListTile(
                                dense: true,
                                selected: t.model == selectedModel,
                                leading: Icon(
                                  switch (kind) {
                                    _ExtraPart.equipment => Icons.developer_board,
                                    _ExtraPart.cable => Icons.cable,
                                    _ExtraPart.hardware =>
                                      iconForRackItem(t.category),
                                    _ExtraPart.misc => Icons.receipt_long,
                                  },
                                  size: 20,
                                ),
                                title: Text(
                                  t.model,
                                  style: const TextStyle(fontSize: 13),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  [
                                    if (t.category.isNotEmpty) t.category,
                                    if (showAll)
                                      'Goes in ${_kPartKindNames[_partKindFor(t)]}',
                                    if (t.rackUnits > 0) '${t.rackUnits}U',
                                    price.price > 0
                                        ? formatMoney(price.price,
                                            provider.currencySymbol)
                                        : 'not priced',
                                  ].join(' · '),
                                  style: const TextStyle(fontSize: 11),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () => setLocal(() {
                                  selectedModel = t.model;
                                  nameController.text = t.model;
                                  // Drawn by default only for equipment;
                                  // a mount or a shelf is offered, not
                                  // picked.
                                  placement =
                                      _partKindFor(t) == _ExtraPart.equipment
                                          ? defaultPlacementFor(
                                              provider, t.model)
                                          : EquipmentPlacement.estimateOnly;
                                  if (t.cableLengthFt > 0) {
                                    lengthFt = t.cableLengthFt;
                                  }
                                }),
                              );
                            },
                          ),
                  ),
                  const Divider(),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: nameController,
                          decoration: InputDecoration(
                            labelText: 'Name on the estimate',
                            hintText: switch (kind) {
                              _ExtraPart.equipment =>
                                'e.g. Owner-furnished 86" display',
                              _ExtraPart.cable => 'e.g. Cat6A spool, 1000 ft',
                              _ExtraPart.hardware => 'e.g. Spare 2U shelf',
                              _ExtraPart.misc => 'e.g. Display mount',
                            },
                            isDense: true,
                          ),
                          onChanged: (_) => setLocal(() {}),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 100,
                        child: TextField(
                          controller: qtyController,
                          decoration: const InputDecoration(
                            labelText: 'Qty',
                            isDense: true,
                          ),
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                                RegExp(r'[0-9.]')),
                          ],
                        ),
                      ),
                    ],
                  ),
                  // How long it is: typed in feet, or a stocked lead off the
                  // menu. Goes on the line's name.
                  if (into == _ExtraPart.cable) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: 160,
                      child: CableLengthField(
                        key: const ValueKey('add_cable_length'),
                        initial: lengthFt,
                        onChanged: (v) => lengthFt = v,
                      ),
                    ),
                  ],
                  if (selectedModel == null) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('add_part_maker'),
                            controller: makerController,
                            decoration: const InputDecoration(
                              labelText: 'Manufacturer',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            key: const ValueKey('add_part_number'),
                            controller: partController,
                            decoration: const InputDecoration(
                              labelText: 'Part number',
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    selectedModel == null
                        ? 'Nothing picked, so it goes on by name. You can fill '
                              'in its maker, part number and price on the '
                              'line.'
                        : 'Priced from the catalog: $selectedModel',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  // One row: given from the shelf, and what it is worth.
                  Tooltip(
                    message: 'Not charged on this job. Its worth is listed as '
                        'in kind on the estimate and the reports.',
                    child: Row(
                      children: [
                        Checkbox(
                          key: const ValueKey('add_from_stock'),
                          visualDensity: VisualDensity.compact,
                          value: fromStock,
                          onChanged: (v) =>
                              setLocal(() => fromStock = v ?? false),
                        ),
                        // Wraps at a large size rather than running off.
                        const Flexible(
                          child: Text('In kind - from our stock'),
                        ),
                        const Spacer(),
                        if (fromStock && selectedModel == null)
                          SizedBox(
                            width: 150,
                            child: TextField(
                              key: const ValueKey('add_stock_value'),
                              controller: valueController,
                              decoration: InputDecoration(
                                labelText: 'Value each',
                                prefixText: provider.currencySymbol,
                                isDense: true,
                              ),
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                    RegExp(r'[0-9.]')),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  // Every part but cable can be drawn; one off the catalog
                  // is drawn as a plain box.
                  if (into != _ExtraPart.cable)
                    _PlacementChoice(
                      value: placement,
                      canDraw: true,
                      estimateRoom: provider.isEstimateRoom,
                      onChanged: (v) => setLocal(() => placement = v),
                    ),
                ],
              ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed:
                    selectedModel == null && nameController.text.trim().isEmpty
                        ? null
                        : () => Navigator.of(ctx).pop(true),
                child: const Text('Add'),
              ),
            ],
          );
        },
      ),
    );

    if (added != true) return;
    final typed = double.tryParse(qtyController.text.trim()) ?? 1;
    final qty = typed <= 0 ? 1.0 : typed;
    var name = nameController.text.trim().isEmpty
        ? (selectedModel ?? '')
        : nameController.text.trim();
    final template = library.templateForModel(selectedModel ?? '');
    // Filed by what was picked, which with All catalog items on can be
    // another card's kind.
    final filed = template == null ? kind : _partKindFor(template);
    // Drawn means a box on the AV flow, which is equipment whatever card it
    // was added from.
    final into = filed != _ExtraPart.cable &&
            placement != EquipmentPlacement.estimateOnly
        ? _ExtraPart.equipment
        : filed;
    // The length on the name, unless it already says it.
    final length = formatCableLength(lengthFt);
    if (into == _ExtraPart.cable &&
        length.isNotEmpty &&
        !name.toLowerCase().replaceAll(' ', '').contains(length)) {
      name = '$name - $length';
    }
    // Only a part the catalog does not have keeps what was typed for these.
    final maker = selectedModel == null ? makerController.text.trim() : '';
    final partNo = selectedModel == null ? partController.text.trim() : '';
    final unitPrice = fromStock && selectedModel == null
        ? double.tryParse(valueController.text.trim()) ?? 0
        : 0.0;
    if (into != kind && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('$name added to ${_kPartKindNames[into]}.'),
      ));
    }

    // From our stock: the line goes on, then is marked as given.
    void stock(CostLineItem item) {
      if (fromStock) provider.setAvCostFurnished(item.id, 'stock');
    }

    switch (into) {
      case _ExtraPart.equipment:
        final line = provider.addAvCostExtraEquipment(
          catalogModel: selectedModel ?? '',
          manufacturer: maker,
          partNumber: partNo,
          description: name,
          category: template?.category ?? '',
          qty: qty,
          unitPrice: unitPrice,
        );
        stock(line);
        if (!context.mounted) break;
        switch (placement) {
          case EquipmentPlacement.estimateOnly:
            break;
          case EquipmentPlacement.flowOnly:
            final drawn = provider.promoteAvCostEquipmentToDiagram(
              line.id,
              at: const Offset(40, 60),
              excludeFromControl: true,
            );
            drawNavRunsFor(provider, drawn);
            if (drawn.isNotEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    '$name added to the AV flow. It isn\'t part of the room '
                    'config, and nothing will ask for one.',
                  ),
                ),
              );
            }
          case EquipmentPlacement.flowAndConfig:
            // Quoting a device IS putting it in the room, so the control
            // side is built here rather than left for somebody to remember.
            await _buildConfigForQuotedDevice(context, provider, line);
        }
      case _ExtraPart.cable:
        stock(provider.addAvCostExtraCable(
          catalogModel: selectedModel ?? '',
          manufacturer: maker,
          partNumber: partNo,
          description: name,
          qty: qty,
          unitPrice: unitPrice,
        ));
      case _ExtraPart.hardware:
        stock(provider.addAvCostExtraHardware(
          catalogModel: selectedModel ?? '',
          manufacturer: maker,
          partNumber: partNo,
          description: name,
          category: template?.category ?? '',
          qty: qty,
          unitPrice: unitPrice,
        ));
      case _ExtraPart.misc:
        stock(provider.addAvCostItem(
          catalogModel: selectedModel ?? '',
          manufacturer: maker,
          partNumber: partNo,
          description: name,
          category: template?.category ?? '',
          qty: qty,
          unitPrice: unitPrice,
        ));
    }
  }

  /// Builds the control side of a device the moment it is quoted here.
  ///
  /// THE GAP THIS CLOSES is the one the orange flag on each row reports: a
  /// part picked on this page is a part somebody is buying, and until now the
  /// config only heard about it when the flag was noticed and its button
  /// pressed. A device quoted in March and configured in May is a device that
  /// gets configured twice or not at all — and the Wizard, which counts the
  /// room's hardware out of SYSTEM_SETUP, went on saying the room had none of
  /// them.
  ///
  /// So the same three steps the row's button takes run here: the part goes on
  /// the diagram with its real connectors, the prefill puts it in the family
  /// its DEVICE TYPE names, and the family's count goes up — which is what the
  /// Wizard and the Devices tab read. See [applyControlSide], which also lays
  /// the driver's own DEVICE_INFO defaults on the new block.
  ///
  /// Three kinds of line are left exactly as typed, because for these there is
  /// no device to build:
  ///
  ///   * one with NO CATALOG MODEL — a name and a price somebody was quoted
  ///     over the phone, with no part behind it to take connectors from;
  ///   * a product the catalog says is NEVER CONTROLLED — a speaker, a mount,
  ///     a passive splitter;
  ///   * one no device family claims, which is the same answer arrived at by
  ///     the catalog's category and the model's own words.
  ///
  /// Those stay quoted-but-not-drawn, which is what the "Other items" and
  /// hardware cards are full of and what this page has always allowed.
  Future<void> _buildConfigForQuotedDevice(
    BuildContext context,
    AppStateProvider provider,
    CostLineItem line,
  ) async {
    final model = line.catalogModel.trim();
    final added = provider.promoteAvCostEquipmentToDiagram(
      line.id,
      at: const Offset(40, 60),
    );
    drawNavRunsFor(provider, added);
    if (added.isEmpty || model.isEmpty) return;
    // Drawn either way; a block only for a device the processor drives, and
    // not until an estimate is converted to a programmed room.
    if (provider.isEstimateRoom ||
        !quotedModelIsControllable(provider, model)) {
      return;
    }

    final plan = planControlSide(
      provider,
      nodeIds: [for (final n in added) n.id],
    );
    if (plan.creatable.isEmpty) return;
    final result = applyControlSide(provider, plan);
    if (result.created == 0 || !context.mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          [
            '${result.created} device block'
                '${result.created == 1 ? '' : 's'} added to the config '
                '(${result.sectionKeys.join(', ')})',
            if (result.withoutModule > 0)
              '${result.withoutModule} with no python module yet - the '
                  'Devices tab shows those in red',
            'fill in the address on the Devices tab',
          ].join('. '),
        ),
        duration: const Duration(seconds: 7),
      ),
    );
  }

  // --- is this line in the room config? ------------------------------------

  /// The control block behind an equipment line, or '' when there is none.
  ///
  /// A device drawn from the config carries the config's own section key as
  /// its node id, so the two line up without anything being stored to link
  /// them. A line typed on this page, and a box added to the canvas by hand,
  /// have no block at all.
  String _configKeyFor(
    AppStateProvider provider,
    CostLine line,
    AvFlowModel model,
  ) {
    final group = groupDevices(model).where((g) => g.key == line.key).firstOrNull;
    if (group == null) return '';
    final configured = activeDeviceKeysIn(
      provider.roomConfig,
      provider.uiSchema.deviceCountMap,
    ).toSet();
    for (final node in group.nodes) {
      if (configured.contains(node.id)) return node.id;
    }
    return '';
  }

  /// The orange flag: quoted, but the room config has never heard of it.
  ///
  /// THE GAP THIS CLOSES. The estimate is where a room gets specified — parts
  /// are picked here with quantities and a total — and the control side is
  /// built weeks later from whatever somebody remembers. A line that never
  /// makes it into a device block is a box that gets ordered, delivered,
  /// racked and then has nothing to drive it, and the first anybody knows is
  /// at commissioning.
  ///
  /// Three states, one slot:
  ///
  ///   * IN THE CONFIG — a quiet tick naming the block. Nothing to do.
  ///   * A SPARE — bought for the shelf, never installed here at all.
  ///   * NOT DRIVEN BY THIS SYSTEM — in the room and on the diagram, and the
  ///     processor has no business talking to it: the building's network
  ///     switch, somebody else's codec, an owner-furnished display, a passive
  ///     splitter. It stays exactly as selectable, cabled and priced as it
  ///     was; it just stops being reported as missing.
  ///   * NONE OF THOSE — orange, with the button that fixes it.
  ///
  /// The last two are the escape hatches that keep the flag meaningful. Every
  /// room has boxes whose honest answer to "why is this not in the config" is
  /// "it never will be", and a warning nobody can clear is a warning everybody
  /// learns to ignore.
  /// The presets the "furnished from somewhere else" menu offers.
  ///
  /// The four answers this actually gets in practice, so the common case is
  /// one click. The empty string is "by others" with nobody named, which is
  /// what a quote says when the part is somebody else's problem and whose it
  /// is is not this document's business.
  static const List<({String source, String label, String why})>
      _kFurnishedSources = [
    (
      source: 'stock',
      label: 'In kind - from our stock',
      why: 'Already on the shelf. It goes in the room, no money changes '
          'hands on this job, and its worth is listed as in kind.',
    ),
    (
      source: 'another department',
      label: 'Furnished by another department',
      why: 'Someone else buys and installs it, like the network group pulling '
          'the cat6 or facilities providing the mount.',
    ),
    (
      source: 'the owner',
      label: 'Owner furnished',
      why: 'The stakeholder already owns it and is handing it over.',
    ),
    (
      source: '',
      label: 'Furnished by others',
      why: 'Not this job\'s money, and the quote doesn\'t need to say whose.',
    ),
    (
      source: kAlreadyInstalled,
      label: 'Already installed in the room',
      why: 'In the room now and staying. Listed here, priced at nothing.',
    ),
  ];

  /// The row button that takes a line off this quote WITHOUT taking it out of
  /// the room.
  ///
  /// Deleting the line was the only way to say "somebody else is buying this",
  /// and it said far too much: the part left the pack list, the cable schedule
  /// and the replacement plan along with its price, so the room's own drawings
  /// stopped describing the room. This keeps the line exactly where it is -
  /// quantity, unit price, part number and all - and contributes nothing to
  /// the total. The replacement plan still budgets for the day it dies, which
  /// is the point: a display the campus handed over still has to be replaced
  /// by somebody.
  Widget _furnishedButton(
    BuildContext context,
    AppStateProvider provider,
    CostLine line,
  ) {
    // An empty slot in the photograph, like every other row button.
    if (PrintMode.of(context)) {
      return const SizedBox(width: kRowIconWidth, height: 34);
    }
    final theme = Theme.of(context);
    final by = provider.avCostFurnishedBy(line.key);
    final what = line.description.trim().isEmpty
        ? 'this line'
        : line.description.trim();
    // A room its project buys only some categories for: this line is bought
    // by its category, flagged by hand, or left as existing.
    final ref = provider.openProjectRoom;
    final buysOnly = ref == null || ref.wholeRoom
        ? const <String>[]
        : provider.project.buysOnlyFor(ref.priority);
    final byCategory = buysOnly.any((c) =>
        c.trim().toLowerCase() == line.category.trim().toLowerCase() ||
        c.trim().toLowerCase() == line.model.trim().toLowerCase());
    final canFlag =
        buysOnly.isNotEmpty && !byCategory && !line.key.startsWith('addon:');
    final flagged = canFlag && provider.avCost.projectBuys.contains(line.key);
    final existing = canFlag && !flagged;
    // Any line can be an optional upgrade.
    const canOption = true;
    final optional =
        canOption && provider.avCost.optionalLines.contains(line.key);
    // The lines tagged as going with this one.
    final ties = provider.avCostTiesOf(line.key);
    final tiedNames = [
      for (final k in ties) (key: k, name: tiedLineName(provider.roomCost, k)),
    ];
    final tiedTip = ties.isEmpty
        ? ''
        : 'Tied to ${tiedNames.map((t) => t.name).join(', ')}.\n';
    // The room's crews this line can be charged with.
    final crews = provider.avCost.labor;
    final chargedTo = provider.avCost.laborCharges[line.key] ?? '';
    final crew = crews.where((c) => c.id == chargedTo).firstOrNull;
    String crewName(LaborLine c) {
      final role =
          provider.laborRates.byId(c.rateId)?.name ??
          (c.rateId.isEmpty ? 'Labor' : c.rateId);
      return c.description.trim().isEmpty
          ? role
          : '$role - ${c.description.trim()}';
    }

    return SizedBox(
      key: ValueKey('furnished_${line.key}'),
      width: kRowIconWidth,
      child: Tooltip(
        message: tiedTip + (crew != null
            ? 'Charged with ${crewName(crew)} on the project Labor tab'
            : existing
            ? 'Existing for priority ${ref!.priority} - left off the '
                  'project. Press to flag it as bought.'
            : by == null
            ? 'Bought on this job. Press to say it comes from somewhere else.'
            : line.partlyFurnished
                ? '${furnishedNote(line)} - the other '
                      '${trimNumber(line.boughtQty)} are bought on this job'
                : '${priceFromLabel(line)} - listed here, priced at '
                      'nothing'),
        child: PopupMenuButton<String>(
          icon: Icon(
            optional
                ? Icons.playlist_add
                : crew != null
                ? Icons.engineering
                : existing
                ? Icons.inventory_2_outlined
                : by == kAlreadyInstalled
                ? Icons.home_repair_service_outlined
                : by != null
                ? Icons.handshake
                : ties.isNotEmpty
                ? Icons.link
                : Icons.sell_outlined,
            size: 18,
            color: by == null &&
                    !flagged &&
                    !optional &&
                    crew == null &&
                    ties.isEmpty
                ? mutedInk(context, theme)
                : theme.colorScheme.primary,
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 320, maxWidth: 460),
          itemBuilder: (ctx) => [
            if (canOption) ...[
              PopupMenuItem(
                key: ValueKey('cost_optional_${line.key}'),
                value: 'optional',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    optional ? Icons.check_box : Icons.check_box_outline_blank,
                    size: 18,
                  ),
                  title: const Text('Optional upgrade'),
                  subtitle: Text(
                    optional
                        ? 'Priced as an option. Untick to make it part of '
                              'the room.'
                        : 'Price it as an option, with the room total with '
                              'and without it.',
                  ),
                ),
              ),
              const PopupMenuDivider(),
            ],
            // TIED ITEMS: a mount with its display, a mic with its base.
            PopupMenuItem(
              enabled: false,
              height: 28,
              child: Text('Tied items', style: theme.textTheme.labelSmall),
            ),
            for (final t in tiedNames)
              PopupMenuItem(
                key: ValueKey('cost_untie_${line.key}_${t.key}'),
                value: 'untie:${t.key}',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.link_off, size: 18),
                  title: Text(t.name),
                  subtitle: const Text('Tied to this line. Press to untie.'),
                ),
              ),
            PopupMenuItem(
              key: ValueKey('cost_tie_${line.key}'),
              value: 'tie',
              child: const ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.add_link, size: 18),
                title: Text('Tie to another item...'),
                subtitle: Text(
                  'Warns when either one is removed, replaced or recounted.',
                ),
              ),
            ),
            const PopupMenuDivider(),
            // CHARGE TO A CREW: the lumber or parts a contractor or
            // department needs, tracked with that crew's labor.
            PopupMenuItem(
              enabled: false,
              height: 28,
              child: Text(
                crews.isEmpty
                    ? 'Charge to labor (add a crew under Labor first)'
                    : 'Charge to labor',
                style: theme.textTheme.labelSmall,
              ),
            ),
            for (final c in crews)
              PopupMenuItem(
                key: ValueKey('cost_labor_charge_${line.key}_${c.id}'),
                value: 'labor:${c.id}',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    chargedTo == c.id
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 18,
                  ),
                  title: Text(crewName(c)),
                  subtitle: const Text(
                    'Listed with this crew on the project Labor tab. The '
                    'room total doesn\'t change.',
                  ),
                ),
              ),
            if (chargedTo.isNotEmpty)
              PopupMenuItem(
                key: ValueKey('cost_labor_charge_${line.key}_none'),
                value: 'labor:',
                child: const ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.link_off, size: 18),
                  title: Text('Not charged to labor'),
                ),
              ),
            const PopupMenuDivider(),
            if (canFlag) ...[
              PopupMenuItem(
                key: ValueKey('project_buys_${line.key}'),
                value: 'buys',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    flagged ? Icons.check_box : Icons.check_box_outline_blank,
                    size: 18,
                  ),
                  title: Text('Bought for priority ${ref!.priority}'),
                  subtitle: Text(
                    flagged
                        ? 'On the project. Untick to leave it as existing.'
                        : 'Priority ${ref.priority} buys only '
                              '${buysOnly.join(', ')}. Tick to buy this too.',
                  ),
                ),
              ),
              const PopupMenuDivider(),
            ],
            for (final preset in _kFurnishedSources)
              PopupMenuItem(
                value: 'set:${preset.source}',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    by == preset.source
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 18,
                  ),
                  title: Text(preset.label),
                  subtitle: Text(preset.why),
                ),
              ),
            const PopupMenuItem(
              value: 'other',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.edit_outlined, size: 18),
                title: Text('Furnished by someone else...'),
                subtitle: Text('Name them, and the quote prints who.'),
              ),
            ),
            PopupMenuItem(
              value: 'some',
              enabled: line.qty > 1,
              child: const ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.call_split, size: 18),
                title: Text('Only some of them...'),
                subtitle: Text(
                  'Say how many come from stock or elsewhere. The rest are '
                  'bought on this job.',
                ),
              ),
            ),
            PopupMenuItem(
              value: 'clear',
              enabled: by != null,
              child: const ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.payments_outlined, size: 18),
                title: Text('Quoted on this job'),
                subtitle: Text('Put it back in the total at its own price.'),
              ),
            ),
          ],
          onSelected: (choice) async {
            if (choice.startsWith('untie:')) {
              provider.untieAvCostLines(
                line.key,
                choice.substring('untie:'.length),
              );
              return;
            }
            if (choice == 'tie') {
              final other = await pickTieLine(
                context,
                estimate: provider.roomCost,
                line: line,
                tied: ties.toSet(),
              );
              if (other != null) provider.tieAvCostLines(line.key, other);
              return;
            }
            if (choice.startsWith('labor:')) {
              provider.setAvCostLaborCharge(
                line.key,
                choice.substring('labor:'.length),
              );
              return;
            }
            if (choice == 'optional') {
              provider.setAvCostOptional(line.key, !optional);
              return;
            }
            if (choice == 'buys') {
              provider.setAvCostProjectBuys(line.key, !flagged);
              return;
            }
            if (choice == 'clear') {
              provider.setAvCostFurnished(line.key, null);
              return;
            }
            if (choice.startsWith('set:')) {
              provider.setAvCostFurnished(
                line.key,
                choice.substring('set:'.length),
              );
              return;
            }
            if (choice == 'some') {
              final some = await _askFurnishedSome(context, line, by, what);
              if (some == null) return;
              provider.setAvCostFurnishedSome(
                line.key,
                some.source,
                some.qty,
              );
              return;
            }
            final typed = await _askFurnishedSource(context, by ?? '', what);
            if (typed == null) return;
            provider.setAvCostFurnished(line.key, typed);
          },
        ),
      ),
    );
  }

  /// A crew's in-kind button: our staff giving the hours, someone else, or
  /// quoted on this job.
  Widget _laborInKindButton(
    BuildContext context,
    AppStateProvider provider,
    LaborCostLine line,
  ) {
    if (PrintMode.of(context)) {
      return const SizedBox(width: kRowIconWidth, height: 34);
    }
    final theme = Theme.of(context);
    final by = line.furnishedBy;
    final optional = provider.avCost.optionalLines.contains(line.id);
    const choices = [
      (
        source: 'in kind',
        label: 'In kind - our staff',
        why: 'Our people do it at no charge to this job. The hours are '
            'listed as in kind at the rate.',
      ),
      (
        source: 'another department',
        label: 'By another department',
        why: 'Somebody else\'s crew does it.',
      ),
    ];
    return SizedBox(
      key: ValueKey('labor_furnished_${line.id}'),
      width: kRowIconWidth,
      child: PopupMenuButton<String>(
        tooltip: optional
            ? 'Optional upgrade. Press to change it.'
            : by == null
            ? 'Quoted on this job. Press to give it in kind.'
            : '${inKindSourceLabel(by)} - not charged on this job',
        icon: Icon(
          optional
              ? Icons.playlist_add
              : by == null
              ? Icons.sell_outlined
              : Icons.handshake,
          size: 18,
          color: by == null && !optional
              ? mutedInk(context, theme)
              : theme.colorScheme.primary,
        ),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 300, maxWidth: 420),
        itemBuilder: (ctx) => [
          PopupMenuItem(
            key: ValueKey('cost_optional_${line.id}'),
            value: 'optional',
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                optional ? Icons.check_box : Icons.check_box_outline_blank,
                size: 18,
              ),
              title: const Text('Optional upgrade'),
              subtitle: Text(
                optional
                    ? 'Priced as an option. Untick to make it part of the '
                          'room.'
                    : 'Price these hours as an option, with the room total '
                          'with and without them.',
              ),
            ),
          ),
          const PopupMenuDivider(),
          for (final c in choices)
            PopupMenuItem(
              value: 'set:${c.source}',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  by == c.source
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 18,
                ),
                title: Text(c.label),
                subtitle: Text(c.why),
              ),
            ),
          PopupMenuItem(
            value: 'clear',
            enabled: by != null,
            child: const ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.payments_outlined, size: 18),
              title: Text('Quoted on this job'),
              subtitle: Text('Put it back in the total at its rate.'),
            ),
          ),
        ],
        onSelected: (choice) => choice == 'optional'
            ? provider.setAvCostOptional(line.id, !optional)
            : provider.setAvCostFurnished(
                line.id,
                choice == 'clear' ? null : choice.substring('set:'.length),
              ),
      ),
    );
  }

  /// How many of [line] come from another source, and which. Null when the
  /// dialog was canceled. A count of the whole line or more is all of them.
  Future<({String source, double? qty})?> _askFurnishedSome(
    BuildContext context,
    CostLine line,
    String? by,
    String what,
  ) async {
    final count = TextEditingController(
      text: line.partlyFurnished ? trimNumber(line.furnishedCount) : '',
    );
    final source = TextEditingController(text: by ?? 'stock');
    String? error;
    return showDialog<({String source, double? qty})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          void save() {
            final n = double.tryParse(count.text.trim());
            if (n == null || n <= 0) {
              setLocal(() => error = 'Type how many, 1 or more.');
              return;
            }
            Navigator.of(ctx).pop((
              source: source.text.trim(),
              qty: n >= line.qty ? null : n,
            ));
          }

          return AlertDialog(
            title: const Text('Only some from another source'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$what has ${trimNumber(line.qty)}. The ones that come '
                    'from elsewhere add nothing to the total; the rest are '
                    'priced as usual.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('furnished_some_count'),
                    controller: count,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                    ],
                    decoration: InputDecoration(
                      labelText: 'How many',
                      hintText: 'of ${trimNumber(line.qty)}',
                      errorText: error,
                    ),
                    onSubmitted: (_) => save(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('furnished_some_source'),
                    controller: source,
                    decoration: const InputDecoration(
                      labelText: 'Furnished by',
                      hintText: 'e.g. stock, Campus IT, the owner',
                    ),
                    onSubmitted: (_) => save(),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              ElevatedButton(onPressed: save, child: const Text('Save')),
            ],
          );
        },
      ),
    );
  }

  /// Who is furnishing it, typed. Null when the dialog was canceled.
  Future<String?> _askFurnishedSource(
    BuildContext context,
    String current,
    String what,
  ) async {
    final controller = TextEditingController(text: current);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Furnished from another source'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$what stays on the estimate with its quantity and its price, '
                'and adds nothing to the total. The replacement plan still '
                'carries it - somebody has to buy the next one.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Furnished by',
                  hintText: 'e.g. Campus IT, the AV shop, stock',
                ),
                onSubmitted: (v) => Navigator.of(ctx).pop(v),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  /// The Extended cell: the money, or what the line is furnished by instead.
  ///
  /// A hard zero next to a real unit price reads as a pricing fault rather
  /// than as a decision. The word is the decision, and the tooltip names who.
  Widget _extendedCell(
    BuildContext context,
    CostLine line,
    String currency, {
    double? total,
  }) {
    final theme = Theme.of(context);
    if (line.furnished) {
      return Tooltip(
        message: priceFromLabel(line),
        child: Text(
          line.furnishedBy == kAlreadyInstalled ? 'installed' : 'furnished',
          textAlign: TextAlign.right,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 12,
            fontStyle: FontStyle.italic,
            color: mutedInk(context, theme),
          ),
        ),
      );
    }
    final money = Text(
      formatMoney(total ?? line.total, currency),
      textAlign: TextAlign.right,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    );
    // Only the bought ones are in the money; say why it is short.
    if (line.partlyFurnished) {
      return Tooltip(message: priceFromLabel(line), child: money);
    }
    return money;
  }

  Widget _configFlag(
    BuildContext context,
    AppStateProvider provider,
    CostLine line,
    AvFlowModel model, {
    CostLineItem? extra,
  }) {
    // The key is on the SLOT rather than on whatever is in it, so the state
    // of this cell can be read whichever of the three it is showing.
    final slot = ValueKey('cfgflag_${line.key}');

    // In the capture it is an empty slot like every other row button — a
    // photograph of a quote does not carry the app's to-do list.
    if (PrintMode.of(context)) {
      return KeyedSubtree(
        key: slot,
        child: const SizedBox(width: kRowIconWidth, height: 34),
      );
    }
    final theme = Theme.of(context);
    final spare = extra?.spare ?? false;
    final configKey = extra != null ? '' : _configKeyFor(provider, line, model);
    // Every box behind a drawn line, so the choice can be made once for a row
    // of quantity three.
    final nodes = extra != null
        ? const <AvNode>[]
        : (groupDevices(model).where((g) => g.key == line.key).firstOrNull
                  ?.nodes ??
              const <AvNode>[]);
    // Said about the boxes when the line is drawn, and about the line itself
    // when it is not. A line quoted here can be a box the room has and this
    // system does not drive just as easily as a drawn one can — an
    // owner-furnished display is usually quoted before anybody draws it.
    final uncontrolled = extra != null
        ? (extra.noControl ||
              provider.avModelNeverControlled(extra.catalogModel))
        : (nodes.isNotEmpty &&
              nodes.every((n) => provider.avNodeIsUncontrolled(n)));

    // The CATALOG's verdict, on its own. [uncontrolled] above folds it
    // together with this room's own exclusion, which is right for the icon and
    // wrong for the menu: "this box is not ours to drive" and "no example of
    // this product is ever driven" are two decisions at two scopes, and the
    // menu has to offer each of them in its own state.
    final catalogModel = extra != null ? extra.catalogModel : line.model;
    final neverControlled = provider.avModelNeverControlled(catalogModel);

    if (configKey.isNotEmpty) {
      // In the config, with the two ways back out of it.
      return SizedBox(
        key: slot,
        width: kRowIconWidth,
        child: Tooltip(
          message: 'In the room config as $configKey',
          child: PopupMenuButton<String>(
            icon: Icon(
              Icons.check_circle_outline,
              size: 18,
              color: mutedInk(context, theme),
            ),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 320, maxWidth: 460),
            itemBuilder: (ctx) => [
              const PopupMenuItem(
                value: 'nocontrol',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.link_off, size: 18),
                  title: Text('Not part of the room config'),
                  subtitle: Text(
                    'Removes its device block. It stays on the quote and the '
                    'diagram, and isn\'t reported as missing.',
                  ),
                ),
              ),
              PopupMenuItem(
                value: 'nevercontrol',
                enabled: catalogModel.trim().isNotEmpty,
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.block, size: 18),
                  title: const Text('This product never needs a module'),
                  subtitle: Text(
                    catalogModel.trim().isEmpty
                        ? 'Only a line with a catalog model can be marked.'
                        : 'Removes its device block, and notes in the catalog '
                              'that no room needs a module for a '
                              '$catalogModel.',
                  ),
                ),
              ),
            ],
            onSelected: (choice) => _removeLineFromConfig(
              context,
              provider,
              line,
              nodes,
              neverNeedsModule: choice == 'nevercontrol',
              catalogModel: catalogModel,
            ),
          ),
        ),
      );
    }

    // Pinned to the width one row icon takes. A PopupMenuButton lays itself
    // out at the 48-pixel minimum tap target whatever it is told, and the
    // caption row reserves these by hand — eight pixels of disagreement here
    // walked every caption on the row out of place.
    return SizedBox(
      key: slot,
      width: kRowIconWidth,
      child: Tooltip(
      message: spare
          ? 'A spare: quoted, and deliberately not part of the room config'
          : uncontrolled
          ? 'In the room, and not driven by this control system'
          : 'Not in the room config. The processor has nothing to drive it.',
      child: PopupMenuButton<String>(
        icon: Icon(
          spare
              ? Icons.inventory_2_outlined
              : uncontrolled
              ? Icons.link_off
              : Icons.flag,
          size: 18,
          // Orange rather than red: this is a thing to do, not a thing that is
          // broken. A quote written before the control side exists is the
          // normal case, and half these rows are legitimately flagged all the
          // way to the day somebody builds it.
          color: spare || uncontrolled
              ? mutedInk(context, theme)
              : Colors.orange.shade700,
        ),
        padding: EdgeInsets.zero,
        // These size the MENU, not the button — the button is pinned by the
        // SizedBox above. Wide enough for the two lines each choice needs to
        // explain itself, and no wider than a dialog.
        constraints: const BoxConstraints(minWidth: 320, maxWidth: 460),
        itemBuilder: (ctx) => [
          PopupMenuItem(
            value: 'add',
            child: const ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.playlist_add_check, size: 18),
              title: Text('Add to the room config'),
              subtitle: Text(
                'Creates the device block for its family, with this room’s '
                'defaults and the driver that claims the model.',
              ),
            ),
          ),
          // A quoted line that is not drawn yet: draw it, without a config
          // block.
          if (extra != null)
            PopupMenuItem(
              value: 'place',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.account_tree_outlined, size: 18),
                title: const Text('Place on the AV Flow'),
                subtitle: Text(
                  extra.catalogModel.trim().isEmpty
                      ? 'Draws it on the AV Flow as a plain box with no '
                            'connectors, one per unit.'
                      : 'Draws it on the AV Flow with its connectors, one box '
                            'per unit. It isn\'t added to the room config.',
                ),
              ),
            ),
          PopupMenuItem(
            value: 'tiemodule',
            enabled: catalogModel.trim().isNotEmpty,
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.description, size: 18),
              title: const Text('Tie to a Python module...'),
              subtitle: Text(
                catalogModel.trim().isEmpty
                    ? 'Only a line with a catalog model can be tied. Add it '
                          'to the catalog first.'
                    : 'Adds $catalogModel to the models a driver lists, '
                          'then adds it to the room config.',
              ),
            ),
          ),
          PopupMenuItem(
            value: 'nocontrol',
            enabled: extra != null || nodes.isNotEmpty,
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                uncontrolled ? Icons.link : Icons.link_off,
                size: 18,
              ),
              title: Text(
                uncontrolled
                    ? 'Driven by this system after all'
                    : 'Not part of the room config',
              ),
              subtitle: Text(
                uncontrolled
                    ? 'Put it back on the list of devices the config is '
                          'missing.'
                    : 'The building’s switch, someone else’s codec, an '
                          'owner-furnished display. It stays on the quote, and '
                          'on the diagram if it\'s drawn. It just stops being '
                          'reported as missing a device block.',
              ),
            ),
          ),
          PopupMenuItem(
            value: 'nevercontrol',
            enabled: catalogModel.trim().isNotEmpty,
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                neverControlled ? Icons.settings_remote : Icons.block,
                size: 18,
              ),
              title: Text(
                neverControlled
                    ? 'This product does need a module'
                    : 'This product never needs a module',
              ),
              subtitle: Text(
                catalogModel.trim().isEmpty
                    ? 'Only a line with a catalog model can be marked. Add '
                          'it to the catalog first.'
                    : neverControlled
                    ? 'Saved to the catalog: every room that draws a '
                          '$catalogModel starts reporting it again when it '
                          'has no driver.'
                    // Said plainly, because it is the one choice on this menu
                    // that reaches outside the room in front of you.
                    : 'A passive splitter, a plate, a USB stick: nothing can '
                          'drive it anywhere. This is saved to the catalog, so '
                          'every room that draws a $catalogModel stops asking '
                          'for a module, not just this one.',
              ),
            ),
          ),
          PopupMenuItem(
            value: 'spare',
            enabled: extra != null,
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                spare ? Icons.inventory_2 : Icons.inventory_2_outlined,
                size: 18,
              ),
              title: Text(spare ? 'Not a spare' : 'Mark as a spare'),
              subtitle: Text(
                extra == null
                    ? 'A box on the diagram is in the room, so it can\'t be a '
                          'shelf spare.'
                    : 'Quoted for the shelf. It keeps its place on the '
                          'estimate and stops being flagged.',
              ),
            ),
          ),
        ],
        onSelected: (choice) async {
          if (choice == 'nevercontrol') {
            final messenger = ScaffoldMessenger.of(context);
            final result = await provider.setModelNeverControlled(
              catalogModel,
              !neverControlled,
            );
            messenger.showSnackBar(
              SnackBar(
                content: Text(result.message),
                backgroundColor: result.ok ? null : snackErrorFillOn(messenger),
              ),
            );
            return;
          }
          if (choice == 'place' && extra != null) {
            final messenger = ScaffoldMessenger.of(context);
            final drawn = placeQuotedLineOnFlow(provider, extra);
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  drawn == 0
                      ? 'Couldn\'t put ${extra.description} on the AV Flow.'
                      : '${extra.description} placed on the AV Flow'
                            '${drawn == 1 ? '' : ' ($drawn boxes)'}.',
                ),
              ),
            );
            return;
          }
          if (choice == 'spare' && extra != null) {
            provider.updateAvCostExtraEquipment(
              extra.copyWith(spare: !extra.spare),
            );
            return;
          }
          if (choice == 'nocontrol' && extra != null) {
            provider.updateAvCostExtraEquipment(
              extra.copyWith(noControl: !extra.noControl),
            );
            return;
          }
          if (choice == 'nocontrol') {
            // Every box behind the row, and the first press records the undo
            // snapshot the rest ride on — the same bargain the swap makes.
            var first = true;
            for (final node in nodes) {
              provider.updateAvNode(
                node.copyWith(excludeFromControl: !uncontrolled),
                recordUndo: first,
              );
              first = false;
            }
            return;
          }
          if (choice == 'tiemodule') {
            final tied = await showTieToModuleDialog(
              context,
              provider,
              catalogModel,
            );
            if (!tied || !context.mounted) return;
          }
          if (!context.mounted) return;
          _addLineToConfig(context, provider, line, model, extra: extra);
        },
      ),
      ),
    );
  }

  /// Takes a drawn line's device blocks out of the room config, keeping its
  /// boxes on the diagram and the quote.
  Future<void> _removeLineFromConfig(
    BuildContext context,
    AppStateProvider provider,
    CostLine line,
    List<AvNode> nodes, {
    required bool neverNeedsModule,
    required String catalogModel,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final what = line.description.trim().isEmpty
        ? 'this line'
        : line.description.trim();
    final blocks = [
      for (final n in nodes)
        if (provider.roomConfig[n.id] is Map) n.id,
    ];
    final ok = await _confirmDelete(
      context,
      title: 'Remove $what from the room config?',
      detail: [
        '${blocks.length} device block${blocks.length == 1 ? '' : 's'} '
            '(${blocks.join(', ')}) ${blocks.length == 1 ? 'is' : 'are'} '
            'removed, with ${blocks.length == 1 ? 'its' : 'their'} addresses '
            'and module, and the rest of the family is renumbered.',
        'It stays on the diagram and the estimate.',
        if (neverNeedsModule)
          'The catalog is marked so no room asks for a module for a '
              '$catalogModel.',
        'The room config isn\'t on the Undo history, so save the room before '
            'doing this if the blocks matter.',
      ],
      action: 'Remove',
    );
    if (!ok) return;

    if (neverNeedsModule &&
        !provider.avModelNeverControlled(catalogModel)) {
      final result =
          await provider.setModelNeverControlled(catalogModel, true);
      if (!result.ok) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(result.message),
            backgroundColor: snackErrorFillOn(messenger),
          ),
        );
        return;
      }
    }
    final removed = provider.detachAvNodesFromConfig(
      nodes.map((n) => n.id),
      notControlled: !neverNeedsModule,
    );
    showTimedSnackBar(
      messenger,
      SnackBar(
        content: Text(
          '$what taken out of the room config - '
          '${removed.length} device block${removed.length == 1 ? '' : 's'} '
          'removed',
        ),
        duration: const Duration(seconds: 5),
      ),
    );
  }

  /// Gives one equipment line a device block on the control side.
  ///
  /// Two routes in, one destination, because the two kinds of line are at
  /// different distances from being a device:
  ///
  ///   * A BOX ON THE DIAGRAM is already a device; it just has no block. The
  ///     room's own prefill builds one — right family, this app's defaults for
  ///     that family, the driver that claims the model — and re-keys the node
  ///     onto it so the drawing and the config are one device rather than two
  ///     records of it.
  ///   * A LINE TYPED HERE is a price, not a device. It becomes boxes on the
  ///     diagram first (one per unit, carrying any price typed on it), and
  ///     those go through the same prefill. The cost line goes, because the
  ///     diagram is priced and leaving both would quote the room twice.
  ///
  /// A hand-typed line with no catalog model cannot make the trip — there is
  /// nothing to build a device out of — and says so instead of half-doing it.
  Future<void> _addLineToConfig(
    BuildContext context,
    AppStateProvider provider,
    CostLine line,
    AvFlowModel model, {
    CostLineItem? extra,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final label = line.model.trim().isEmpty ? line.description : line.model;

    var nodeIds = <String>[];
    if (extra != null) {
      if (extra.catalogModel.trim().isEmpty) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              '"${line.description}" was typed by hand, so there\'s no part to '
              'build a device from. Add it to the catalog first (the '
              'library button on this row) and then it can go in.',
            ),
            duration: const Duration(seconds: 7),
          ),
        );
        return;
      }
      final added = provider.promoteAvCostEquipmentToDiagram(
        extra.id,
        at: const Offset(40, 60),
      );
      if (added.isEmpty) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Couldn\'t put $label on the diagram.'),
          ),
        );
        return;
      }
      nodeIds = [for (final n in added) n.id];
      drawNavRunsFor(provider, added);
    } else {
      final group =
          groupDevices(model).where((g) => g.key == line.key).firstOrNull;
      if (group == null) return;
      nodeIds = [for (final n in group.nodes) n.id];
    }

    final plan = planControlSide(provider, nodeIds: nodeIds);
    if (plan.creatable.isEmpty) {
      final tieModel = (extra?.catalogModel ?? line.model).trim();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            plan.unplaceable.isEmpty
                ? '$label is already in the room config.'
                : 'No device family fits $label, so there\'s nowhere to put a '
                      'block for it. Tie it to the python module that drives '
                      'it, or turn its family on in the Wizard tab.',
          ),
          duration: const Duration(seconds: 10),
          action: plan.unplaceable.isEmpty || tieModel.isEmpty
              ? null
              : SnackBarAction(
                  label: 'Tie to a module',
                  onPressed: () async {
                    final tied = await showTieToModuleDialog(
                      context,
                      provider,
                      tieModel,
                    );
                    if (!tied) return;
                    // The boxes are drawn already; only the block was missing.
                    final retry = planControlSide(provider, nodeIds: nodeIds);
                    if (retry.creatable.isEmpty) return;
                    final done = applyControlSide(provider, retry);
                    messenger.showSnackBar(
                      SnackBar(
                        content: Text(
                          '${done.created} device block'
                          '${done.created == 1 ? '' : 's'} created '
                          '(${done.sectionKeys.join(', ')}). Fill in the '
                          'address on the Devices tab.',
                        ),
                        duration: const Duration(seconds: 7),
                      ),
                    );
                  },
                ),
        ),
      );
      return;
    }

    final result = applyControlSide(provider, plan);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          [
            '${result.created} device block'
                '${result.created == 1 ? '' : 's'} created '
                '(${result.sectionKeys.join(', ')})',
            if (result.withoutModule > 0)
              '${result.withoutModule} of them with no python module - the '
                  'Devices tab shows those in red',
            'fill in the address on the Devices tab',
          ].join('. '),
        ),
        duration: const Duration(seconds: 7),
      ),
    );
  }

  // --- a shop price for a length of cable ----------------------------------

  /// Types the shop's own figure for one length of one cable type onto the
  /// base-cost card.
  ///
  /// CABLE IS THE HOLE IN EVERY EARLY ESTIMATE. The runs are counted off the
  /// diagram exactly and then priced at nothing, because the catalog ships
  /// made-up leads for a handful of types while a real order is "a 25 ft HDMI
  /// and a 50 ft HDMI". The only answer before this was to type a price on the
  /// row — but that is a fact about the shop's supplier, not about this room,
  /// so it was retyped on every job and drifted between them.
  ///
  /// This writes it where a typical price belongs: `base_costs.json`, beside
  /// the device figures, read by every room. The row's own price box still
  /// wins for the job that was quoted something different.
  Future<void> _setCableBaseCost(
    BuildContext context,
    AppStateProvider provider, {
    required SignalType signal,
    required double lengthFt,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final signalName = kSignalLabels[signal] ?? signal.name;
    final category = cableBaseCategory(signalName, lengthFt);
    final existing = provider.baseCosts.byCategory(category);
    final msrp = TextEditingController(
      text: existing == null || existing.price == 0
          ? ''
          : trimNumber(existing.price),
    );
    final edu = TextEditingController(
      text: existing == null || existing.educationPrice == 0
          ? ''
          : trimNumber(existing.educationPrice),
    );
    final notes = TextEditingController(text: existing?.notes ?? '');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Base cost for $category'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                lengthFt > 0
                    ? 'What a ${formatCableLength(lengthFt)} $signalName lead '
                          'typically costs. It\'s saved to the base-cost card, '
                          'so every room prices this length off it, not just '
                          'this one.'
                    : 'What a $signalName lead typically costs, for any '
                          'length with no figure of its own. It\'s saved to '
                          'the base-cost card, so every room reads it.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('cable_base_msrp'),
                      controller: msrp,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'List price (MSRP)',
                        prefixText: provider.avCost.currency,
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('cable_base_edu'),
                      controller: edu,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Education price',
                        prefixText: provider.avCost.currency,
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: notes,
                decoration: const InputDecoration(
                  labelText: 'What this figure assumes',
                  hintText: 'e.g. plenum, terminated both ends',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Leave a tier blank and it falls back to the other one, and '
                'the line says so. Leave both blank to remove the figure. A '
                'price typed on this room still wins over it.',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            key: const ValueKey('cable_base_save'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save to the card'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final list = double.tryParse(msrp.text.trim()) ?? 0;
    final education = double.tryParse(edu.text.trim()) ?? 0;
    if (list <= 0 && education <= 0) {
      provider.baseCosts.remove(category);
    } else {
      provider.baseCosts.upsert(
        BaseCost(
          category: category,
          price: list,
          educationPrice: education,
          notes: notes.text.trim(),
        ),
      );
    }
    provider.baseCostsChanged();
    final saved = await provider.saveBaseCosts();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          saved.isEmpty
              ? 'Couldn\'t write the base-cost file. The figure is in memory '
                    'for this session only.'
              : list <= 0 && education <= 0
              ? '$category removed from the base-cost card.'
              : '$category saved to the base-cost card. Every room prices '
                    'this length off it until the catalog has an entry.',
        ),
      ),
    );
  }

  // --- swapping the product on a line --------------------------------------

  /// Replaces the part quoted on one equipment line with another catalog
  /// model, everywhere the room records it.
  ///
  /// The estimate is where the wrong box usually gets noticed — the total is
  /// what somebody looks at, and "that display is too dear" is a pricing
  /// sentence. Until now the fix lived on the Signal Flow tab: find the box on
  /// the canvas, open it, swap it, come back. So people retyped a price over
  /// the row instead, and the quote said one product while the drawing,
  /// the rack elevation and the cable schedule said another.
  ///
  /// ONE SWAP, FOUR PLACES. A model is not a fact about the estimate, it is a
  /// fact about the room, and every view of the room has to agree:
  ///
  ///   * THE COST LINE reprices off the new entry.
  ///   * THE SIGNAL FLOW gets the new product under every box the line counts
  ///     — connectors, rack height, power and heat — with the runs already
  ///     drawn carried onto the matching connectors ([applyModelSwap]).
  ///   * THE CABLING SCHEMATIC follows, because it is built from the flow
  ///     rather than stored: the runs it draws are the runs that survived.
  ///   * THE CONTROL SIDE — the config block the box came from — gets the
  ///     model, and the Python module that claims it. A drawing that says
  ///     IN1804 over a config block still holding the SW4's driver is a room
  ///     that gets built one way and commissioned another.
  ///
  /// Either way the room price typed on the old line goes. A figure negotiated
  /// for a DTP CrossPoint 84 is not the price of a 108, and carrying it across
  /// would leave the new product silently quoted at the old product's price —
  /// the one mistake this button exists to stop.

  /// Takes an equipment line off the quote, and off everything behind it.
  ///
  /// The two kinds of line are at different depths, and the button has to mean
  /// the same thing on both:
  ///
  ///   * A LINE TYPED HERE is only a price. It goes, and nothing else moves.
  ///   * A BOX ON THE DIAGRAM is the room's record of a device. Deleting it
  ///     from the quote and leaving it drawn would put the row straight back
  ///     on the next rebuild - the estimate is COUNTED off the diagram - so
  ///     the boxes go, their cables and rack slots go with them, and any
  ///     control block behind them goes too. The family is renumbered and the
  ///     wizard's count follows, which is what makes the Devices tab and the
  ///     Setup Wizard agree with the quote instead of listing a device nobody
  ///     is buying any more.
  ///
  /// Asked first, always. This is the one button on the row that reaches
  /// outside the estimate, and a drawn device carries an address, a module and
  /// a place in a rack that took somebody an afternoon.
  Future<void> _deleteLine(
    BuildContext context,
    AppStateProvider provider,
    CostLine line,
    AvFlowModel model, {
    CostLineItem? extra,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final what = line.description.trim().isEmpty
        ? (line.model.trim().isEmpty ? 'this line' : line.model.trim())
        : line.description.trim();
    final tied = tiedWarning(provider.roomCost, provider.avCost, line.key);

    if (extra != null) {
      final ok = await _confirmDelete(
        context,
        title: 'Remove $what?',
        detail: [
          if (tied.isNotEmpty) tied,
          'The line comes off the quote. Nothing is drawn for it and no '
              'device block is behind it, so nothing else in the room '
              'changes.',
        ],
      );
      if (!ok) return;
      provider.removeAvCostExtraEquipment(extra.id);
      showTimedSnackBar(
        messenger,
        SnackBar(content: Text('$what is off the quote.')),
      );
      return;
    }

    final group = groupDevices(
      model,
    ).where((g) => g.key == line.key).firstOrNull;
    if (group == null) return;

    // Which of these boxes the control system actually knows about. A node
    // seeded from the config carries the config's own section key as its id,
    // so the two line up without anything having to be stored to link them.
    final configured = activeDeviceKeysIn(
      provider.roomConfig,
      provider.uiSchema.deviceCountMap,
    ).toSet();
    final controlKeys = [
      for (final node in group.nodes)
        if (configured.contains(node.id)) node.id,
    ];
    // Everything that would go with them, counted before anything is written
    // so the question can be specific about what it is asking.
    final cables = provider.avCables
        .where(
          (c) => group.nodes.any(
            (n) => c.fromNodeId == n.id || c.toNodeId == n.id,
          ),
        )
        .length;
    final racked = group.nodes
        .where((n) => provider.avRackSlots.containsKey(n.id))
        .length;
    final qty = group.nodes.length;

    final ok = await _confirmDelete(
      context,
      title: qty > 1 ? 'Delete all $qty × $what?' : 'Delete $what?',
      detail: [
        if (tied.isNotEmpty) tied,
        qty > 1
            ? 'All $qty come off the signal flow diagram.'
            : 'It comes off the signal flow diagram.',
        if (cables > 0)
          '$cables drawn cable${cables == 1 ? '' : 's'} '
              '${cables == 1 ? 'goes' : 'go'} with '
              '${qty > 1 ? 'them' : 'it'}.',
        if (racked > 0)
          '$racked rack slot${racked == 1 ? '' : 's'} '
              '${racked == 1 ? 'is' : 'are'} freed and the rail re-packed.',
        if (controlKeys.isNotEmpty)
          '${controlKeys.length} device block'
              '${controlKeys.length == 1 ? '' : 's'} '
              '(${controlKeys.join(', ')}) '
              '${controlKeys.length == 1 ? 'is' : 'are'} removed from the '
              'room config, the rest of the family is renumbered, and the '
              'Setup Wizard\'s count comes down to match.'
        else
          'No control block is behind '
              '${qty > 1 ? 'these' : 'this'}, so the room config is '
              'untouched.',
        'This is one press of Undo on the Signal Flow tab for the drawing. '
            'The room config isn\'t on that history, so save the room before '
            'doing this if the blocks matter.',
      ],
    );
    if (!ok) return;

    // The drawing first. Removing a node whose id is a config section key
    // remembers that key as "taken off the canvas by hand", and the block
    // removal below is what clears that record - the other order leaves the
    // renumbered survivor remembered as dismissed and it disappears off the
    // diagram on the next seed.
    for (final node in group.nodes) {
      provider.removeAvNode(node.id);
    }
    final removed = controlKeys.isEmpty
        ? const <String>[]
        : provider.removeDeviceBlocks(controlKeys);

    // The money typed against a line that no longer exists. Left behind, it
    // would land on the next device that grouped onto the same key - a
    // replacement of the same model, quoted at the old room's figure.
    provider.setAvCostPrice(line.key, null);
    if (line.spareQty != 0) provider.setAvEquipmentSpares(line.key, 0);

    showTimedSnackBar(
      messenger,
      SnackBar(
        content: Text(
          [
            qty > 1 ? '$qty × $what deleted' : '$what deleted',
            if (removed.isNotEmpty)
              '${removed.length} device block'
                  '${removed.length == 1 ? '' : 's'} removed and the family '
                  'renumbered',
          ].join('. '),
        ),
        duration: const Duration(seconds: 5),
      ),
    );
  }

  /// Asks first when the line keyed [key] is tied to others, then runs
  /// [action]. See cost_line_ties.dart.
  Future<bool> _okIfTied(
    BuildContext context,
    AppStateProvider provider, {
    required String key,
    required String name,
    required String action,
  }) => confirmTiedChange(
    context,
    estimate: provider.roomCost,
    settings: provider.avCost,
    key: key,
    name: name.trim().isEmpty ? 'This line' : name.trim(),
    action: action,
  );

  /// Removes a typed line after the tie check.
  Future<void> _removeTiedLine(
    BuildContext context,
    AppStateProvider provider, {
    required String key,
    required String name,
    required VoidCallback remove,
  }) async {
    if (!await _okIfTied(context, provider,
        key: key, name: name, action: 'Remove')) {
      return;
    }
    remove();
  }

  /// The one "are you sure" every delete on this page asks.
  ///
  /// Spelled out as a list of consequences rather than a sentence, because
  /// what actually goes depends on the row - cables, a rack slot, a control
  /// block - and a generic warning is one somebody stops reading.
  Future<bool> _confirmDelete(
    BuildContext context, {
    required String title,
    required List<String> detail,
    String action = 'Delete',
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('cost_delete_confirm'),
        title: Text(title),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final line in detail) ...[
                Text(line, style: Theme.of(ctx).textTheme.bodyMedium),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            key: const ValueKey('cost_delete_confirm_go'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _swapUnit(
    BuildContext context,
    AppStateProvider provider,
    CostLine line,
    AvFlowModel model, {
    CostLineItem? extra,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await _okIfTied(context, provider,
        key: line.key, name: line.description, action: 'Replace')) {
      return;
    }
    if (!context.mounted) return;
    // The boxes on the drawing this row counts. Regrouped rather than carried
    // on the line: the estimate reduces a group to a quantity, and a swap has
    // to reach every device behind it.
    final group = extra == null
        ? groupDevices(model).where((g) => g.key == line.key).firstOrNull
        : null;
    if (extra == null && group == null) return;

    final qty = group?.qty ?? 1;
    final picked = await pickCatalogModel(
      context,
      provider,
      title: 'Replace ${line.description}',
      actionLabel: 'Replace',
      currentModel: line.model,
      only: provider.avDeviceLibrary.equipment,
      note: extra != null
          ? 'This line is quoted but not drawn, so only the line changes: '
                'its name, its part number and its price.'
          : qty > 1
          ? 'All $qty of these are replaced, on the drawing and in the room '
                'config. Cables move to the matching connector wherever '
                'there is one.'
          : 'The connectors come with it, the room config follows, and cables '
                'move to the matching connector wherever there is one.',
    );
    if (picked == null) return;
    if (picked.model.trim().toLowerCase() == line.model.trim().toLowerCase()) {
      return;
    }

    // The Python driver that claims the new model, and '' when none does —
    // the warning the confirmation below exists for.
    final module = provider.moduleForModel(picked.model);

    // The price typed on the old part, dropped either way — see above. Held
    // on to only so the message can say it happened.
    final hadOverride = provider.avCost.priceOverrides[line.key] != null;

    if (extra != null) {
      provider.setAvCostPrice(line.key, null);
      provider.updateAvCostExtraEquipment(
        extra.copyWith(
          catalogModel: picked.model,
          category: picked.category,
          // The name follows the part unless somebody wrote their own on the
          // line — "Owner-furnished display in 2201" is about the room, and
          // survives the part under it changing.
          description:
              extra.description.trim().isEmpty ||
                  extra.description.trim().toLowerCase() ==
                      extra.catalogModel.trim().toLowerCase()
              ? picked.model
              : extra.description,
          // A figure typed against the OLD part, in the line's own fallback
          // slot. Same reasoning as the override.
          unitPrice: 0,
        ),
      );
      // No box and no config block, so nothing to drive and nothing to
      // rewrite — but a quote for a model no driver claims is still worth
      // hearing about before it turns into a purchase order.
      final said = [
        'Line now quotes ${picked.model}',
        if (hadOverride) 'the price typed on the old part was for the old part',
        if (module.isEmpty)
          'no control module claims it, so it can be quoted but nothing can '
              'drive it yet',
      ].join('. ');
      messenger.showSnackBar(
        SnackBar(
          content: Text('$said.'),
          duration: module.isEmpty
              ? const Duration(seconds: 8)
              : const Duration(seconds: 4),
        ),
      );
      return;
    }

    // --- the control side ---------------------------------------------------
    //  Which of these boxes the control system actually knows about. A node
    //  seeded from the config carries the config's own section key as its id,
    //  so the two line up without anything having to be stored to link them.
    final configured = activeDeviceKeysIn(
      provider.roomConfig,
      provider.uiSchema.deviceCountMap,
    ).toSet();
    final controlKeys = [
      for (final node in group!.nodes)
        if (configured.contains(node.id)) node.id,
    ];
    // What picking this model would do to the first of those blocks: which
    // module it lands on, and which of its settings disagree with that
    // module's defaults. The same question the Devices tab asks, asked here so
    // the answer is the same one.
    final preview = controlKeys.isEmpty
        ? null
        : provider.previewModelSelection(controlKeys.first, picked.model);

    // WHETHER THE DEVICE STOPS BEING WHAT IT WAS. Trading a DSP for a switcher
    // does not rewrite a block, it MOVES it - a new block in the new family,
    // off that family's defaults, with the old one's number given back. That
    // is a bigger thing than a like-for-like swap and gets said out loud.
    final leaving = controlKeys.isEmpty
        ? null
        : provider.uiSchema.deviceTypeForSection(controlKeys.first);
    final joining = familyForModel(provider, picked.model);
    final movesFamily =
        leaving != null && joining != null && leaving.prefix != joining.prefix;

    // Silent when there is nothing to decide and nothing to warn about. It
    // opens when the answer matters: no driver claims the new model, the
    // device changes family, or it moves to a different module whose defaults
    // disagree with what this room has set.
    var choice = _SwapControl.keepSettings;
    if (module.isEmpty ||
        movesFamily ||
        (preview != null &&
            preview.moduleChanged &&
            preview.diffs.isNotEmpty)) {
      if (!context.mounted) return;
      final answer = await _confirmSwapEffects(
        context,
        fromModel: line.model.isEmpty ? line.description : line.model,
        toModel: picked.model,
        boxes: qty,
        controlKeys: controlKeys,
        module: module,
        preview: preview,
        leaving: movesFamily ? leaving : null,
        joining: movesFamily ? joining : null,
      );
      // Nothing has been written yet, so cancel really does mean nothing
      // happened — the price override is cleared below, after this.
      if (answer == null) return;
      choice = answer;
    }

    provider.setAvCostPrice(line.key, null);

    // The control side, by the same rules wherever a swap is made — the Racks
    // tab's replace goes through this too.
    applyControlSwap(
      provider,
      controlKeys,
      picked.model,
      applyDefaults: choice == _SwapControl.applyDefaults,
    );

    // --- the drawing --------------------------------------------------------
    //  Every box behind the row. The first press records the undo snapshot and
    //  the rest ride on it, so the whole swap comes back in one Undo.
    var carried = 0;
    var dropped = 0;
    var first = true;
    for (final node in group.nodes) {
      final result = applyModelSwap(provider, node, picked, recordUndo: first);
      first = false;
      carried += result.carried;
      dropped += result.dropped;
    }
    // The line's key follows the model, so its ties move with it.
    final swapped = provider.avNodeById(group.nodes.first.id);
    if (swapped != null) {
      provider.moveAvCostTies(line.key, deviceGroupKey(swapped));
    }
    // THE NAME DID NOT COME WITH IT. An 8" touch panel swapped for an MLC
    // kept "Touch panel" - asked rather than renamed, since a name somebody
    // chose may still be right.
    if (context.mounted) {
      await _offerRename(
        context,
        provider,
        [for (final n in group.nodes) n.id],
        picked,
      );
    }

    final said = [
      qty > 1
          ? '$qty × ${line.model.isEmpty ? line.description : line.model} '
                'replaced with ${picked.model}'
          : '${line.description} is now a ${picked.model}',
      if (carried > 0) '$carried cable${carried == 1 ? '' : 's'} carried across',
      if (dropped > 0)
        '$dropped cable${dropped == 1 ? '' : 's'} dropped - the new model has '
            'no matching connector, so draw '
            '${dropped == 1 ? 'it' : 'them'} again on the Signal Flow page',
      if (controlKeys.isNotEmpty && module.isNotEmpty)
        '${controlKeys.length} control block'
            '${controlKeys.length == 1 ? '' : 's'} moved to $module'
            '${choice == _SwapControl.applyDefaults ? ' with its defaults' : ''}',
      if (controlKeys.isNotEmpty && module.isEmpty)
        'no module claims ${picked.model}, so the module was cleared and the '
            'Devices tab is showing '
            '${controlKeys.length == 1 ? 'it' : 'them'} in red until one is '
            'picked',
      if (hadOverride) 'the room price typed on the old model was cleared',
    ].join('. ');

    messenger.showSnackBar(
      SnackBar(
        content: Text('$said.'),
        duration: dropped > 0 || module.isEmpty
            ? const Duration(seconds: 8)
            : const Duration(seconds: 4),
      ),
    );
  }

  /// Quotes a different part on a line that was TYPED here rather than drawn.
  ///
  /// Nothing but the line changes — there is no box on the diagram and no item
  /// in a frame behind it — so this is the whole edit for a hand-added line,
  /// whichever card it sits on.
  /// After a swap: rename the devices for the new model? Each box gets the
  /// name, numbered when there are several.
  Future<void> _offerRename(
    BuildContext context,
    AppStateProvider provider,
    List<String> ids,
    AvDeviceTemplate picked,
  ) async {
    final nodes = [
      for (final id in ids) ?provider.avNodeById(id),
    ];
    if (nodes.isEmpty) return;
    final was = nodes.first.label.trim();
    final suggest = picked.category.trim().isNotEmpty
        ? picked.category.trim()
        : picked.model.trim();
    final controller = TextEditingController(text: suggest);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('swap_rename_dialog'),
        title: const Text('Rename the device?'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                nodes.length == 1
                    ? '"$was" is now a ${picked.model}.'
                    : '${nodes.length} devices named like "$was" are now '
                          '${picked.model}s. Each gets the name, numbered.',
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('swap_rename_field'),
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'New name'),
                onSubmitted: (v) => Navigator.of(ctx).pop(v),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('swap_rename_keep'),
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Keep "$was"'),
          ),
          FilledButton(
            key: const ValueKey('swap_rename_ok'),
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    // Not disposed: the dialog is still animating out with it.
    final base = name?.trim() ?? '';
    if (base.isEmpty) return;
    for (final (i, n) in nodes.indexed) {
      provider.renameAvDevice(
        n.id,
        nodes.length == 1 ? base : '$base ${i + 1}',
      );
    }
  }

  Future<void> _swapExtraLine(
    BuildContext context,
    AppStateProvider provider,
    CostLineItem item, {
    required _ExtraPart kind,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final library = provider.avDeviceLibrary;
    final name = item.description.trim().isEmpty
        ? (item.catalogModel.trim().isEmpty ? 'this line' : item.catalogModel)
        : item.description.trim();
    if (!await _okIfTied(context, provider,
        key: item.id, name: name, action: 'Replace')) {
      return;
    }
    if (!context.mounted) return;
    final picked = await pickCatalogModel(
      context,
      provider,
      title: 'Replace $name',
      actionLabel: 'Replace',
      currentModel: item.catalogModel,
      only: switch (kind) {
        _ExtraPart.equipment => library.equipment,
        _ExtraPart.cable => library.cables,
        _ExtraPart.hardware => library.rackHardware,
        // Mounts, licenses and services sit in categories of their own, so
        // an Other items line can take anything in the catalog.
        _ExtraPart.misc => library.active,
      },
      note: 'This line is quoted but not drawn, so only the line changes: '
          'its name, its part number and its price.',
    );
    if (picked == null) return;

    // A price typed against the OLD part, in both the places one can be: the
    // room override and the line's own fallback figure. Same rule the device
    // swap follows — the figure was for the part that is being replaced.
    provider.setAvCostPrice(item.id, null);
    final swapped = item.copyWith(
      catalogModel: picked.model,
      category: picked.category.trim().isEmpty
          ? item.category
          : picked.category.trim(),
      // The name follows the part unless somebody wrote their own on the line
      // — "patch leads for the credenza" is about the job, and survives the
      // part under it changing.
      description:
          item.description.trim().isEmpty ||
              item.description.trim().toLowerCase() ==
                  item.catalogModel.trim().toLowerCase()
          ? picked.model
          : item.description,
      unitPrice: 0,
    );
    switch (kind) {
      case _ExtraPart.equipment:
        provider.updateAvCostExtraEquipment(swapped);
      case _ExtraPart.cable:
        provider.updateAvCostExtraCable(swapped);
      case _ExtraPart.hardware:
        provider.updateAvCostExtraHardware(swapped);
      case _ExtraPart.misc:
        provider.updateAvCostItem(swapped);
    }
    messenger.showSnackBar(
      SnackBar(content: Text('Line now quotes ${picked.model}.')),
    );
  }

  /// Puts a different part under a rack-hardware row.
  ///
  /// The row is a GROUP of identical items in the frames, so the swap has to
  /// reach every one of them or the elevation and the quote stop agreeing
  /// about what the same plate is. An item whose new height no longer fits
  /// where it was comes off its rail rather than overlapping its neighbor —
  /// [AppStateProvider.swapAvRackItem] decides which, and the message says how
  /// many so nobody has to go looking for them.
  Future<void> _swapHardware(
    BuildContext context,
    AppStateProvider provider,
    CostLine line, {
    CostLineItem? extra,
  }) async {
    if (extra != null) {
      return _swapExtraLine(
        context,
        provider,
        extra,
        kind: _ExtraPart.hardware,
      );
    }
    final messenger = ScaffoldMessenger.of(context);
    if (!await _okIfTied(context, provider,
        key: line.key, name: line.description, action: 'Replace')) {
      return;
    }
    if (!context.mounted) return;
    final items = provider.avRackItems
        .where((i) => rackItemKey(i) == line.key)
        .toList();
    if (items.isEmpty) return;

    final was = line.model.isEmpty ? line.description : line.model;
    final picked = await pickCatalogModel(
      context,
      provider,
      title: 'Replace ${line.description}',
      actionLabel: 'Replace',
      currentModel: was,
      only: provider.avDeviceLibrary.rackHardware,
      note: items.length > 1
          ? 'All ${items.length} of these in the racks become the new part, '
                'with its name, category, rack height and price. Each one '
                'keeps its rail if the new part still fits on it.'
          : 'It keeps its rail if the new part still fits on it, and comes '
                'off it if it doesn\'t.',
    );
    if (picked == null) return;
    if (picked.model.trim().toLowerCase() == was.trim().toLowerCase()) return;

    final hadOverride = provider.avCost.priceOverrides[line.key] != null;
    provider.setAvCostPrice(line.key, null);
    var unracked = 0;
    for (final item in items) {
      if (!provider.swapAvRackItem(item, picked)) unracked++;
    }

    final said = [
      items.length > 1
          ? '${items.length} × ${line.description} replaced with '
                '${picked.model}'
          : '${line.description} is now a ${picked.model}',
      if (unracked > 0)
        '$unracked came off '
            '${unracked == 1 ? 'its rail' : 'their rails'} - the new part does '
            'not fit where the old one was, so place '
            '${unracked == 1 ? 'it' : 'them'} on the Racks tab',
      if (hadOverride) 'the room price typed on the old part was cleared',
    ].join('. ');
    messenger.showSnackBar(
      SnackBar(
        content: Text('$said.'),
        duration: unracked > 0
            ? const Duration(seconds: 8)
            : const Duration(seconds: 4),
      ),
    );
  }

  /// Buys one counted cabling line as a different catalog lead.
  ///
  /// The DRAWING still says how many runs there are and how long they are —
  /// that is the whole point of counting them there — so only the product
  /// changes: this length of this signal is bought as the picked entry from
  /// now on, in this room.
  ///
  /// The line key is built out of the entry, so it moves when the entry does.
  /// The estimate is rebuilt here to find where the row went, and the room's
  /// spares are carried over to it: "two spare 25 ft leads" is a decision
  /// about the order, and it survives a change of which lead is ordered.
  Future<void> _swapCable(
    BuildContext context,
    AppStateProvider provider,
    CostLine line, {
    required SignalType signal,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await _okIfTied(context, provider,
        key: line.key, name: line.description, action: 'Replace')) {
      return;
    }
    if (!context.mounted) return;
    final library = provider.avDeviceLibrary;
    final lengthFt = cableKeyParts(line.key).lengthFt;
    final forSignal = library.cablesForSignal(signal);
    final picked = await pickCatalogModel(
      context,
      provider,
      title: 'Replace ${line.description}',
      actionLabel: 'Use this lead',
      currentModel: line.model,
      // This signal's leads first, then every other cable in the catalog: an
      // entry nobody has tagged with a signal yet is still the lead somebody
      // means to buy, and refusing to offer it would send them to the Catalog
      // tab in the middle of pricing a room.
      only: [
        ...forSignal,
        ...library.cables.where((t) => !forSignal.contains(t)),
      ],
      note: lengthFt > 0
          ? 'Every ${formatCableLength(lengthFt)} run of this signal is quoted '
                'as this lead from now on, in this room. The runs and the '
                'spares stay as they are, since they\'re counted off the '
                'drawing.'
          : 'Runs of this signal with no length on them are quoted as this '
                'lead from now on, in this room. The runs and the spares stay '
                'as they are, since they\'re counted off the drawing.',
    );
    if (picked == null) return;
    if (picked.model.trim().toLowerCase() == line.model.trim().toLowerCase()) {
      return;
    }

    provider.setAvCableEntry(signal, lengthFt, picked.model);

    // WHERE THE ROW WENT. Rebuilt rather than guessed: the key is assembled
    // from the entry and the length by the estimate itself, and a second copy
    // of that rule here would be one more thing to keep in step.
    final after = computeRoomCost(
      model: widget.model ?? provider.avFlowModel,
      library: library,
      settings: provider.avCost,
      rates: provider.laborRates,
      baseCosts: provider.baseCosts,
      tier: provider.pricingTier,
    );
    final moved = after.cabling
        .where(
          (l) =>
              cableSignalOfKey(l.key) == signal &&
              cableKeyParts(l.key).lengthFt == lengthFt,
        )
        .firstOrNull;
    provider.moveAvCableLine(from: line.key, to: moved?.key ?? line.key);

    messenger.showSnackBar(
      SnackBar(
        content: Text(
          '${lengthFt > 0 ? '${formatCableLength(lengthFt)} runs' : 'Runs'} of '
          '${kSignalLabels[signal] ?? signal.name} are now quoted as '
          '${picked.model}.',
        ),
      ),
    );
  }

  /// Says what a swap is about to change, and asks the one question that has
  /// an answer worth having.
  ///
  /// Two reasons it opens, and they are the two that cost money:
  ///
  ///   * NO MODULE CLAIMS THE NEW MODEL. The room can be quoted and drawn
  ///     around a box the control system cannot drive, and it should be
  ///     possible — a part often arrives before its driver does — but not by
  ///     accident. Worse when the block already HAS a module: it keeps the old
  ///     one, which now names a driver for a device that is no longer there,
  ///     and a config that looks complete is the one nobody re-checks.
  ///   * THE MODULE CHANGES AND THE SETTINGS DISAGREE WITH IT. Exactly the
  ///     question the Devices tab asks when a model is picked there, asked the
  ///     same way and answered by the same two provider calls, so a swap made
  ///     here and a model picked there leave the config in the same state.
  ///
  /// Null means cancel, and cancel means nothing has happened yet — this is
  /// asked before the first write.
  Future<_SwapControl?> _confirmSwapEffects(
    BuildContext context, {
    required String fromModel,
    required String toModel,
    required int boxes,
    required List<String> controlKeys,
    required String module,
    required ModelChangePreview? preview,

    /// Set only when the new model belongs to a DIFFERENT device family from
    /// the one the block is in — the swap that moves the block rather than
    /// rewriting it. Null for the ordinary like-for-like swap.
    DeviceTypeSpec? leaving,
    DeviceTypeSpec? joining,
  }) {
    final theme = Theme.of(context);
    final asking =
        preview != null && preview.moduleChanged && preview.diffs.isNotEmpty;

    Widget bullet(IconData icon, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: mutedInk(context, theme)),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );

    return showDialog<_SwapControl>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Replace $fromModel with $toModel'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bullet(
                  Icons.developer_board,
                  '$boxes box${boxes == 1 ? '' : 'es'} on the signal flow take '
                      "$toModel's connectors, rack height, power and heat. "
                      'Cables move to the matching connectors; any with no '
                      'counterpart are removed.',
                ),
                bullet(
                  Icons.cable,
                  'The cabling schematic and the cable schedule are built from '
                      'the flow, so they redraw from what\'s left.',
                ),
                if (controlKeys.isNotEmpty)
                  bullet(
                    Icons.settings_input_component,
                    '${controlKeys.length} control block'
                        '${controlKeys.length == 1 ? '' : 's'} '
                        '(${controlKeys.join(', ')}) '
                        '${controlKeys.length == 1 ? 'is' : 'are'} set to '
                        '$toModel${module.isEmpty ? '' : ', on $module'}.',
                  )
                else
                  bullet(
                    Icons.settings_input_component,
                    'Nothing on the control side: '
                        '${boxes == 1 ? 'this box was' : 'these boxes were'} '
                        'added to the drawing by hand, not from '
                        'the room config.',
                  ),
                if (leaving != null && joining != null)
                  bullet(
                    Icons.swap_horiz,
                    '$toModel is a ${joining.label.toLowerCase()}, not a '
                        '${leaving.label.toLowerCase()}, so the block MOVES: '
                        'it is rebuilt in the '
                        '${joining.label.toLowerCase()} family off that '
                        "family's defaults and the driver's own settings, and "
                        'the Setup Wizard counts one fewer '
                        '${leaving.label.toLowerCase()} and one more '
                        '${joining.label.toLowerCase()}. Only the address and '
                        'the port carry over.',
                  ),
                if (module.isEmpty) ...[
                  const SizedBox(height: 10),
                  // THE WARNING. Its own panel rather than another bullet:
                  // this is the one thing on the dialog somebody has to have
                  // read before pressing the button.
                  Container(
                    key: const ValueKey('swap_no_module_warning'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.errorContainer.withValues(
                        alpha: 0.5,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 20,
                          color: theme.colorScheme.error,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'No control module claims $toModel',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: theme.colorScheme.error,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                controlKeys.isEmpty
                                    ? 'It can be quoted and drawn, but no '
                                          'Python driver under the modules '
                                          'path drives it, so nothing can '
                                          'control it until one does.'
                                    : 'The module on the block is cleared '
                                          'so it doesn\'t name a driver for '
                                          'the old box, and the Devices '
                                          'tab shows the device in red until '
                                          'a module is picked for it. The '
                                          'room will not commission before '
                                          'then.',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (asking) ...[
                  const SizedBox(height: 12),
                  Text(
                    '${preview.diffs.length} setting'
                    '${preview.diffs.length == 1 ? '' : 's'} on '
                    '${controlKeys.first} differ from '
                    "${preview.newModule}'s defaults"
                    '${controlKeys.length > 1 ? ' — the same answer is applied to all ${controlKeys.length}' : ''}:',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 180),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final d in preview.diffs)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Text(
                                '${d.key}:  ${_shownValue(d.current)}'
                                '  →  ${_shownValue(d.moduleDefault)}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('swap_cancel'),
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          if (asking)
            TextButton(
              key: const ValueKey('swap_keep_settings'),
              onPressed: () => Navigator.of(ctx).pop(_SwapControl.keepSettings),
              child: const Text('Keep room settings'),
            ),
          ElevatedButton(
            key: const ValueKey('swap_apply'),
            onPressed: () => Navigator.of(ctx).pop(
              asking ? _SwapControl.applyDefaults : _SwapControl.keepSettings,
            ),
            child: Text(asking ? 'Apply module defaults' : 'Replace'),
          ),
        ],
      ),
    );
  }

  /// A config value as the swap dialog prints it, with the empty ones named
  /// rather than left as a gap somebody has to interpret.
  static String _shownValue(dynamic v) =>
      (v == null || v == '') ? '(blank)' : v.toString();

  // --- turning a typed line into a catalog entry ---------------------------

  /// Promotes a hand-typed estimate line into a device catalog entry.
  ///
  /// The reverse trip of [_addExtraPart], and the one that was missing. A line
  /// typed by hand is how a part enters the building — somebody is quoted a
  /// figure over the phone and types it on the job in front of them — and
  /// until now that was where it stopped: the next room typed the same box in
  /// again, at whatever price that person remembered. This writes it to
  /// av_devices.json once, points the line at the new entry and drops the
  /// typed price, so from here the line is priced like everything else and a
  /// revision reaches every room that uses it.
  ///
  /// Offered on a line with no [CostLineItem.catalogModel]: a line that is
  /// already off the catalog has nothing to promote.
  Future<void> _addLineToCatalog(
    BuildContext context,
    AppStateProvider provider,
    CostLineItem item, {
    required _ExtraPart kind,
  }) =>
      _addToCatalog(
        context,
        provider,
        suggestedModel: item.description,
        // The maker and part number already on the line come with it.
        manufacturer: item.manufacturer,
        partNumber: item.partNumber,
        category: item.category,
        // The figure typed in the Unit price box, else the one on the line —
        // the same order the estimate itself resolves the price in.
        price: provider.avCost.priceOverrides[item.id] ?? item.unitPrice,
        link: item,
        linkKind: kind,
      );

  /// Writes a catalog entry for ANYTHING on the estimate, and wires whatever
  /// can be wired to it.
  ///
  /// The generalization of the line-item promotion above, and the answer to the
  /// obvious next question: a device on the drawing, a plate in a frame or a
  /// cable type with no catalog entry is exactly as much "a part the shop now
  /// knows about" as a line somebody typed, and it was the only one of them
  /// that could not be recorded. Everything on the page can now be recorded
  /// from the row it is on.
  ///
  /// What happens after the write depends on what the line IS:
  ///
  ///   * a typed line ([link]) is pointed at the entry and loses its typed
  ///     price, so a revision reaches it;
  ///   * placed rack hardware ([rackItemLabel]) is stamped with the model, so
  ///     the frame and the quote agree;
  ///   * a device on the drawing needs nothing: the estimate prices it by
  ///     model, so an entry under that model is picked up on the next build.
  ///     When the device has no model to match, [unlinkedNote] says so before
  ///     the entry is written rather than leaving somebody to wonder why the
  ///     row did not change.
  Future<void> _addToCatalog(
    BuildContext context,
    AppStateProvider provider, {
    required String suggestedModel,
    String manufacturer = '',
    String partNumber = '',
    String category = '',
    int rackUnits = 0,
    double price = 0,
    SignalType? cableSignal,
    CostLineItem? link,
    _ExtraPart? linkKind,
    String? rackItemLabel,
    /// The room override to clear once the catalog is the source of the price.
    String? priceKey,
    /// The line whose typed maker and part number go once the catalog has them.
    String? partKey,
    /// Said in the dialog when the entry cannot be tied to this row.
    String? unlinkedNote,
  }) async {
    final library = provider.avDeviceLibrary;
    final messenger = ScaffoldMessenger.of(context);

    // EDITING, when the catalog already has this part.
    //
    // Two things come out of prefilling from it. The obvious one is the
    // feature: a price rise, a part number somebody finally found, a rack
    // height that was guessed — all of that gets noticed while looking at a
    // quote, and going to the Catalog tab to fix it means losing your place.
    //
    // The other is a bug this closes. The save below UPSERTS, so opening this
    // on a model the catalog already had and pressing Save wrote an entry with
    // an empty maker, no education price and no notes over the top of one that
    // had them. It kept the ports and the cable fields and silently dropped
    // the rest.
    final current = library.templateForModel(suggestedModel.trim());
    final editing = current != null;

    final modelController =
        TextEditingController(text: suggestedModel.trim());
    final makerController =
        TextEditingController(
          text: manufacturer.trim().isNotEmpty
              ? manufacturer.trim()
              : (current?.manufacturer ?? ''),
        );
    final partController = TextEditingController(
      text: partNumber.trim().isNotEmpty
          ? partNumber.trim()
          : (current?.partNumber ?? ''),
    );
    final uController = TextEditingController(
      text: (rackUnits > 0 ? rackUnits : (current?.rackUnits ?? 0)).toString(),
    );
    // Only asked about for a cable: the length it is bought in, which is what
    // makes "HDMI 6 ft" a different line on a quote from "HDMI 25 ft".
    final lengthController = TextEditingController(
      text: (current?.cableLengthFt ?? 0) > 0
          ? trimNumber(current!.cableLengthFt)
          : '',
    );
    final priceController = TextEditingController(
      text: price > 0
          ? trimNumber(price)
          : ((current?.price ?? 0) > 0 ? trimNumber(current!.price) : ''),
    );
    final eduController = TextEditingController(
      text: (current?.educationPrice ?? 0) > 0
          ? trimNumber(current!.educationPrice)
          : '',
    );
    final notesController = TextEditingController(text: current?.notes ?? '');
    // Reassigned rather than shadowed: everything below reads `category` as
    // the live value of the dropdown.
    category = category.trim().isNotEmpty
        ? category.trim()
        : (current?.category.trim().isNotEmpty ?? false)
        ? current!.category.trim()
        : switch (linkKind) {
            _ExtraPart.equipment => '',
            _ExtraPart.cable => kCategoryCable,
            _ExtraPart.hardware => kCategoryRackHardware,
            _ExtraPart.misc => kCategoryMisc,
            null => cableSignal != null ? kCategoryCable : '',
          };

    // RENAMING, not just editing. Typing a new name over an entry that is open
    // for editing is the commonest way a part gets renamed — "1RU vent plate"
    // turns out to be a fan panel while somebody is looking at the quote — and
    // it used to leave BOTH entries in the catalog and every rack item, box and
    // line still naming the old one. Ticked by default because the other
    // reading ("add a second, similar part") is the rarer one, and because the
    // untidy half of it is invisible until a price goes missing.
    var replaceEverywhere = true;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final model = modelController.text.trim();
          // The entry this dialog was opened on, being given a different name.
          final renaming = editing &&
              model.isNotEmpty &&
              AvDeviceLibrary.normalizeModel(model) !=
                  AvDeviceLibrary.normalizeModel(current.model);
          // Typing the name of something already in the catalog is nearly
          // always "I did not know it was there" rather than "replace it", so
          // it is said out loud before the button is pressed rather than
          // reported afterwards.
          final existing = model.isEmpty
              ? null
              : library.templateForModel(model);
          // The entry this was opened on, as opposed to a name typed over it.
          final sameEntry = existing != null &&
              current != null &&
              AvDeviceLibrary.normalizeModel(existing.model) ==
                  AvDeviceLibrary.normalizeModel(current.model);
          // An entry with no price is not worth saving again without one.
          final typedPrice =
              double.tryParse(priceController.text.trim()) ?? 0;
          final needsPrice =
              sameEntry && existing.price <= 0 && typedPrice <= 0;
          final categories = <String>{
            ...library.categories,
            if (category.isNotEmpty) category,
          }.toList()
            ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
          return AlertDialog(
            title: Text(
              editing
                  ? 'Edit ${suggestedModel.trim()} in the catalog'
                  : 'Add this line to the catalog',
            ),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      editing
                          ? 'This edits the catalog entry this line is priced '
                                'from and saves it back to the catalog file, '
                                'so the fix reaches every room that quotes '
                                'this part, not just this one. The connectors '
                                'on the entry aren\'t touched. You edit those '
                                'on the Catalog tab.'
                          : 'This writes a catalog entry and points this line '
                                'at it, so the price comes from the catalog '
                                'from now on and every other room can quote '
                                'the same part. The quantity stays on the '
                                'line, because it\'s about this job, not the '
                                'part.',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    if (unlinkedNote != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        unlinkedNote,
                        style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: Theme.of(ctx).colorScheme.error,
                            ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: modelController,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'Model',
                        helperText: 'How the catalog will list it',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setLocal(() {}),
                    ),
                    if (existing != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        key: const ValueKey('catalog_existing_note'),
                        sameEntry && needsPrice
                            ? '"${existing.model}" is in the catalog but has '
                                  'no price. Put in a list price to save it to '
                                  'the catalog.'
                            : sameEntry
                            ? 'Saving updates "${existing.model}" in the '
                                  'catalog.'
                            : 'The catalog already has "${existing.model}". '
                                  'Saving replaces its entry.',
                        style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                              color: sameEntry && !needsPrice
                                  ? null
                                  : Theme.of(ctx).colorScheme.error,
                            ),
                      ),
                    ],
                    if (renaming) ...[
                      const SizedBox(height: 4),
                      CheckboxListTile(
                        key: const ValueKey('catalog_replace_everywhere'),
                        value: replaceEverywhere,
                        onChanged: (v) =>
                            setLocal(() => replaceEverywhere = v ?? false),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text('Replace "${current.model}" with this'),
                        subtitle: Text(
                          '"${current.model}" comes out of the catalog, and '
                          'everything in this room that uses it (this quote, '
                          'the racks, the diagram and the config) becomes '
                          'the new part. Untick to leave "${current.model}" '
                          'alone and add this as a second entry.',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: makerController,
                            decoration: const InputDecoration(
                              labelText: 'Manufacturer',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: partController,
                            decoration: const InputDecoration(
                              labelText: 'Part number',
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Top-aligned, so a helper under one box does not push
                    // its neighbor's line out of step with its own.
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue:
                                categories.contains(category) ? category : null,
                            isExpanded: true,
                            // What the category limits the entry to.
                            decoration: InputDecoration(
                              labelText: 'Category',
                              isDense: true,
                              helperText: categoryLimits(
                                category,
                                hasPorts: existing?.ports.isNotEmpty ??
                                    current?.ports.isNotEmpty ??
                                    false,
                              ),
                              helperMaxLines: 4,
                            ),
                            items: [
                              for (final c in categories)
                                DropdownMenuItem(value: c, child: Text(c)),
                            ],
                            onChanged: (v) =>
                                setLocal(() => category = v ?? category),
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 120,
                          child: TextField(
                            controller: uController,
                            decoration: const InputDecoration(
                              labelText: 'Rack U',
                              helperText: '0 = not racked',
                              isDense: true,
                            ),
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (cableSignal != null) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          SizedBox(
                            width: 150,
                            child: TextField(
                              controller: lengthController,
                              decoration: const InputDecoration(
                                labelText: 'Length (ft)',
                                helperText: 'blank = bulk',
                                isDense: true,
                              ),
                              keyboardType: TextInputType.number,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'One entry per length (3 ft, 6 ft, 25 ft), each '
                              'with its own price. For every drawn run, the '
                              'estimate buys the shortest one that reaches.',
                              style: Theme.of(ctx).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    // Both with a helper and top-aligned, so the two boxes
                    // and their lines sit level - the education price's
                    // helper alone used to drop the list price out of line.
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('catalog_list_price'),
                            controller: priceController,
                            onChanged: (_) => setLocal(() {}),
                            decoration: InputDecoration(
                              labelText:
                                  'List price (${provider.currencySymbol})',
                              helperText: 'MSRP',
                              isDense: true,
                            ),
                            keyboardType:
                                const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9.]')),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: eduController,
                            decoration: InputDecoration(
                              labelText:
                                  'Education price (${provider.currencySymbol})',
                              helperText: 'optional',
                              isDense: true,
                            ),
                            keyboardType:
                                const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9.]')),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesController,
                      decoration: const InputDecoration(
                        labelText: 'Note',
                        helperText: 'e.g. where the price came from',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Connectors, power draw and heat are left blank. Fill '
                      'them in on the Device Editor tab if this part ends up '
                      'on a diagram.',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: model.isEmpty || needsPrice
                    ? null
                    : () => Navigator.of(ctx).pop(true),
                // "Replace" is the honest word for a name TYPED over an
                // entry that already existed. It is the wrong one when the
                // dialog was opened on that entry to edit it.
                child: Text(
                  editing
                      ? 'Save to catalog'
                      : existing == null
                      ? 'Add to catalog'
                      : 'Replace',
                ),
              ),
            ],
          );
        },
      ),
    );

    if (saved != true) return;
    final model = modelController.text.trim();
    if (model.isEmpty) return;

    // Renaming the entry this was opened on, rather than writing a new one.
    // Both halves of it are the checkbox's: the OLD ENTRY GOES (upsert is told
    // what it is replacing) and the room follows it (below).
    final renamedFrom =
        current != null &&
            replaceEverywhere &&
            AvDeviceLibrary.normalizeModel(model) !=
                AvDeviceLibrary.normalizeModel(current.model)
        ? current.model
        : '';

    final existing = library.templateForModel(model);
    // What the connectors and the cable facts come off when the name changed:
    // the entry being renamed, since nothing is stored under the new name yet.
    // Without this a rename dropped the port list it never showed.
    final keepFrom = existing ?? (renamedFrom.isEmpty ? null : current);
    library.upsert(
      AvDeviceTemplate(
        model: model,
        manufacturer: makerController.text.trim(),
        partNumber: partController.text.trim(),
        category: category,
        rackUnits: int.tryParse(uController.text.trim()) ?? 0,
        price: double.tryParse(priceController.text.trim()) ?? 0,
        educationPrice: double.tryParse(eduController.text.trim()) ?? 0,
        notes: notesController.text.trim(),
        // What signal a CABLE entry carries, so the counted runs of that type
        // find it. Kept from the old entry when one is being replaced.
        cableSignal: cableSignal ?? keepFrom?.cableSignal,
        cableLengthFt: double.tryParse(lengthController.text.trim()) ??
            keepFrom?.cableLengthFt ??
            0,
        // Replacing keeps whatever connectors the old entry had: this dialog
        // knows about money, not about ports, and dropping a port list it
        // never showed would be a silent edit.
        ports: keepFrom?.ports ?? const [],
        // A billed line (a mount, a license) has no power inlet. Left at the
        // default, the save gave it one, and a connector makes an AV / Misc
        // entry equipment rather than an Other item.
        powerInput: keepFrom?.powerInput ??
            (linkKind == _ExtraPart.misc ? PowerInput.none : PowerInput.mains),
      ),
      previousModel: renamedFrom.isNotEmpty
          ? renamedFrom
          : (existing?.model ?? ''),
    );
    // THE ROOM FIRST, THE FILE AFTER. Everything below is a change to what is
    // open in front of somebody; the write is a trip to a network share that
    // can be slow and can fail, and a room left half-repointed while it is in
    // flight is a room whose quote and racks disagree.
    //
    // The line now points at the entry. The typed price and the room override
    // both go, or they would keep winning over the catalog figure and the
    // promotion would look like it had done nothing.
    if (link != null && linkKind != null) {
      final linked = link.copyWith(catalogModel: model, unitPrice: 0);
      switch (linkKind) {
        case _ExtraPart.equipment:
          provider.updateAvCostExtraEquipment(linked);
        case _ExtraPart.cable:
          provider.updateAvCostExtraCable(linked);
        case _ExtraPart.hardware:
          provider.updateAvCostExtraHardware(linked);
        case _ExtraPart.misc:
          provider.updateAvCostItem(linked);
      }
    }
    // THE ROOM FOLLOWS THE RENAME. Everything that records a model does it by
    // NAME — the boxes on the diagram, the items in the racks, the lines typed
    // on the quote, the blocks in the config — so without this the entry moves
    // and every one of them is left naming a part the catalog no longer has.
    final moved = renamedFrom.isEmpty
        ? (nodes: 0, rackItems: 0, costLines: 0, blocks: 0)
        : provider.renameAvCatalogModel(renamedFrom, model);

    // Hardware already in a frame is stamped with the model instead: the item
    // in the rack and the line on the quote are the same part, and only the
    // rack knows how many of them there are. A rename has already been through
    // them by name, so this is only for the ones it did not cover.
    final stamped = rackItemLabel == null
        ? 0
        : provider.linkAvRackItemsToCatalog(
            label: rackItemLabel,
            catalogModel: model,
          );
    final key = priceKey ?? link?.id;
    if (partKey != null) provider.clearAvCostLinePart(partKey);
    if (key != null) provider.setAvCostPrice(key, null);

    if (context.mounted) await confirmCatalogCategories(context, provider);
    final file = await provider.saveAvDeviceLibrary();
    // The catalog is a plain object rather than a listenable, so the page it
    // is being edited from has to be told. Without this an edited price sat
    // in the file and in memory while the row went on showing the old figure
    // until something else happened to rebuild it.
    provider.avDeviceLibraryChanged();

    final followed = [
      if (moved.rackItems > 0)
        '${moved.rackItems} in the racks'
      else if (stamped > 1)
        'all $stamped of them in the racks',
      if (moved.nodes > 0)
        '${moved.nodes} on the diagram',
      if (moved.blocks > 0)
        '${moved.blocks} config block${moved.blocks == 1 ? '' : 's'}',
      if (moved.costLines > 0)
        '${moved.costLines} quote line${moved.costLines == 1 ? '' : 's'}',
    ];

    messenger.showSnackBar(
      SnackBar(
        content: Text(
          file.isEmpty
              ? '"$model" saved to the catalog in memory, but the catalog file '
                    'couldn\'t be written. Check the Device Editor tab.'
              : renamedFrom.isNotEmpty
              ? '"$renamedFrom" is now "$model" ($file)'
                    '${followed.isEmpty ? ' — nothing in this room was using '
                        'it yet' : ', and so ${followed.join(', ')}'}.'
              : followed.isNotEmpty
              ? '"$model" saved to the catalog ($file). ${followed.join(', ')} '
                    'now take their price from it.'
              : '"$model" saved to the catalog ($file). This line now takes '
                    'its price from it.',
        ),
        duration: const Duration(seconds: 6),
      ),
    );
  }

  // --- export --------------------------------------------------------------
  /// The price typed on THIS room for [line], or '' when it is taking the
  /// catalog / base-cost figure.
  String _roomPriceText(AppStateProvider provider, CostLine line) {
    final override = provider.avCost.priceOverrides[line.key];
    return override == null ? '' : trimNumber(override);
  }

  /// What the line costs when nothing is typed over it, shown as the box's
  /// placeholder so the resolved figure is still visible.
  String _resolvedPriceHint(CostLine line) =>
      line.source == PriceSource.none || line.unitPrice <= 0
      ? 'unpriced'
      : trimNumber(line.unitPrice);

  // --- export --------------------------------------------------------------

  /// Writes the estimate as a spreadsheet or a text file, or puts the text on
  /// the clipboard. [what] is 'xlsx' | 'txt' | 'copy'.
  Future<void> _exportEstimate(
    BuildContext context,
    AppStateProvider provider,
    CostEstimate estimate,
    AvFlowModel model,
    String what,
  ) async {
    if (what == 'pdf') {
      return _exportPdf(context, provider, estimate, model);
    }
    if (what == 'preview') {
      return _previewPdf(context, provider, estimate, model);
    }
    final messenger = ScaffoldMessenger.of(context);
    final theme = Theme.of(context);
    final title = model.roomTitle.isEmpty ? 'Cost estimate' : model.roomTitle;
    final priced = costReportSections(estimate);

    if (priced.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Nothing priced yet, so there\'s no estimate to export.'),
        ),
      );
      return;
    }

    // The estimate, then the devices no control module claims. A cost-only
    // document is one somebody signs off without opening the AV report, so the
    // warning has to be on it — a room quoted with three undriven boxes in it
    // is a room that cannot be commissioned when it arrives.
    final sections = [
      // The custom sections sit where the PDF prints them.
      ...withEstimateSections(
        priced,
        provider.avCost,
        notice: provider.estimateNotice,
      ),
      ...driverGapSections(provider, model),
    ];

    if (what == 'copy') {
      await Clipboard.setData(
        ClipboardData(text: renderTextReport(title, sections)),
      );
      messenger.showSnackBar(
        const SnackBar(content: Text('Cost estimate copied to clipboard.')),
      );
      return;
    }

    final ext = what == 'xlsx' ? 'xlsx' : 'txt';
    String? outputFile = await saveFileCompat(
      dialogTitle: 'Save Cost Estimate',
      fileName: '${roomFileStem(provider, 'cost_estimate')}.$ext',
      type: FileType.custom,
      allowedExtensions: [ext],
    );
    if (outputFile == null) return;
    if (!outputFile.toLowerCase().endsWith('.$ext')) outputFile += '.$ext';

    try {
      if (ext == 'xlsx') {
        // The same banded, auto-sized sheet the other reports use, so a
        // folder of exports reads as one set of documents.
        final bytes = buildXlsx([
          buildStackedReportSheet(
            sheetName: 'Cost Estimate',
            title: title,
            sections: sections,
          ),
        ]);
        await File(outputFile).writeAsBytes(bytes);
      } else {
        await File(outputFile).writeAsString(renderTextReport(title, sections));
      }
      // OPEN rather than just a path: the point of writing a workbook is to
      // look at it, and hunting the folder down afterwards is the one step
      // between saving an estimate and reading it.
      showSavedSnackBar(
        messenger: messenger,
        theme: theme,
        provider: provider,
        message: 'Cost estimate saved as ${path.basename(outputFile)}',
        savedPath: outputFile,
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Couldn\'t save the estimate: $e'),
          backgroundColor: snackErrorFillOn(messenger),
        ),
      );
    }
  }

  /// Writes the client-facing PDF: logo and preparer from App Config, scope
  /// and notes from this page.
  /// The estimate PDF, as the Save and Preview both make it.
  Future<Uint8List> _estimatePdfBytes(
    AppStateProvider provider,
    CostEstimate estimate,
    AvFlowModel model,
  ) {
    final settings = provider.avCost;
    return buildEstimatePdf(
      estimate,
      EstimatePdfInfo(
        roomName: model.roomTitle.isNotEmpty
            ? model.roomTitle
            : roomFolderName(provider),
        projectName: estimateProjectName(provider),
        preparedBy: provider.estimatePreparedBy.trim(),
        preparerContact: provider.estimatePreparerContact.trim(),
        date: DateTime.now(),
        logo: readEstimateLogo(provider.estimateLogoForExport),
        logoOnLeft: provider.estimateLogoSide == 'left',
        accent: estimateAccentColor(provider.estimateAccent),
        scopeOfWork: settings.scopeOfWork,
        notes: stripStandardEstimateNotes(
          settings.notes,
          notice: provider.estimateNotice,
        ),
        // Every estimate goes out with the notice from Settings.
        notice: provider.estimateNotice,
        title: settings.pdfTitle,
        subtitle: settings.documentSubtitle,
        words: Map.of(settings.pdfWords),
        sections: List.of(settings.sections),
      ),
      theme: loadEstimatePdfTheme(),
    );
  }

  /// The estimate PDF full screen, with Save to write it.
  Future<void> _previewPdf(
    BuildContext context,
    AppStateProvider provider,
    CostEstimate estimate,
    AvFlowModel model,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await _estimatePdfBytes(provider, estimate, model);
      if (!context.mounted) return;
      await showPdfBytesPreview(
        context,
        key: const ValueKey('cost_pdf_preview'),
        bytes: bytes,
        title: model.roomTitle.isNotEmpty
            ? model.roomTitle
            : roomFolderName(provider),
        onSave: () => _exportPdf(context, provider, estimate, model),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Couldn\'t preview the estimate PDF: $e'),
          backgroundColor: snackErrorFillOn(messenger),
        ),
      );
    }
  }

  Future<void> _exportPdf(
    BuildContext context,
    AppStateProvider provider,
    CostEstimate estimate,
    AvFlowModel model,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final theme = Theme.of(context);
    final logoPath = provider.estimateLogoForExport;
    final logo = readEstimateLogo(logoPath);

    String? outputFile = await saveFileCompat(
      dialogTitle: 'Save Estimate PDF',
      fileName: '${roomFileStem(provider, 'estimate')}.pdf',
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    if (outputFile == null) return;
    if (!outputFile.toLowerCase().endsWith('.pdf')) outputFile += '.pdf';

    try {
      final bytes = await _estimatePdfBytes(provider, estimate, model);
      await File(outputFile).writeAsBytes(bytes);
      showSavedSnackBar(
        messenger: messenger,
        theme: theme,
        provider: provider,
        message: [
          'Estimate saved as ${path.basename(outputFile)}',
          if (logoPath.trim().isNotEmpty && logo == null)
            'the logo set in App Config couldn\'t be read',
          if (provider.estimatePreparedBy.trim().isEmpty)
            'set "Prepared by" in App Config to name who made it',
        ].join(' - '),
        savedPath: outputFile,
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Couldn\'t save the estimate PDF: $e'),
          backgroundColor: snackErrorFillOn(messenger),
        ),
      );
    }
  }

  /// A free-text card - the scope of work or the notes. Prints as plain text.
  /// The title of a line the diagram, a rack or a cable run counts: a box
  /// holding the title typed for it, with the names it would otherwise go by
  /// behind it. Cleared, it goes back to those.
  ///
  /// A name too long for the column hovers to the whole of it and its model -
  /// only then, so the page is not a tooltip under every cell.
  ///
  /// A line of one unit on the diagram renames the unit itself, so the name
  /// is the same on the flow, the config, the floor plan and here. A line of
  /// several lists each unit's name under a menu beside it.
  Widget _lineNameField(AppStateProvider provider, CostLine line) {
    final units = nodesByCostLine(provider.avFlowModel)[line.key] ?? const [];
    // A config device says what kind it is - Switcher device 1.
    final type =
        units.length == 1 ? configDeviceTypeLabel(units.single.id) : '';
    // NAMED BY NOBODY: nothing typed here and every box behind the line
    // still carries a name the app made up. Outlined and in italics while the
    // box is empty, so it is not mistaken for one somebody chose; typing a
    // name clears it at once, and blanking the name brings it back.
    final typedName = (provider.avCost.lineNames[line.key] ?? '').trim();
    final auto = typedName.isEmpty &&
        (units.isEmpty || units.every((u) => _isAutoName(u, line)));
    final theme = Theme.of(context);
    final field = hoverWhenClipped(
      // The box holds the text a field's inset in from each edge.
      text: '${line.description}    ',
      message: [
        if (type.isNotEmpty) type,
        if (auto) 'Named automatically. Type a name to give it one',
        _rowIdentity(line),
      ].join('\n'),
      style: const TextStyle(fontSize: 13),
      child: LiveTextField(
        key: ValueKey('linename_${line.key}'),
        fieldId: 'linename_${line.key}',
        lazy: true,
        initial: provider.avCost.lineNames[line.key] ?? '',
        hint: line.defaultName,
        hintIsValue: true,
        // The default name copies and edits like a typed one.
        hintEditable: true,
        outlineColor: auto ? theme.colorScheme.tertiary : null,
        outlineOnlyWhenEmpty: true,
        hintStyle: auto
            ? TextStyle(
                fontStyle: FontStyle.italic,
                color: theme.colorScheme.tertiary,
              )
            : null,
        onChanged: (v) {
          // Kept on the line as typed, so the box shows it as a name somebody
          // chose; the box behind a single-unit line takes it too.
          provider.setAvCostLineName(line.key, v);
          if (units.length == 1 && v.trim().isNotEmpty) {
            provider.renameAvDevice(units.single.id, v);
          } else if (v.trim().isEmpty && typedName.isNotEmpty) {
            // A name blanked: back to one the app makes up.
            for (final (i, u) in units.indexed) {
              final base = _autoBaseName(line);
              provider.renameAvDevice(
                u.id,
                units.length == 1 ? base : '$base ${i + 1}',
              );
            }
          }
        },
      ),
    );
    if (units.length < 2) return field;
    return Row(
      children: [
        Expanded(child: field),
        PrintHide(child: _unitNamesMenu(provider, line, units)),
      ],
    );
  }

  /// The name the app gives a unit nobody named: the line's category, or its
  /// model when it has none.
  static String _autoBaseName(CostLine line) {
    final category = line.category.trim();
    if (category.isNotEmpty) return category;
    final model = line.model.trim();
    return model.isNotEmpty ? model : line.description.trim();
  }

  /// True when [unit]'s name is one the app made up - its model or category,
  /// numbered or not, the config's own "Switcher device 1", or nothing.
  static bool _isAutoName(AvNode unit, CostLine line) {
    final name = unit.label.trim().toLowerCase();
    if (name.isEmpty) return true;
    final bases = {
      unit.model.trim().toLowerCase(),
      line.model.trim().toLowerCase(),
      line.category.trim().toLowerCase(),
      configDeviceTypeLabel(unit.id).toLowerCase(),
    }..remove('');
    for (final base in bases) {
      if (name == base) return true;
      final n = name.startsWith('$base ') ? name.substring(base.length + 1) : '';
      if (n.isNotEmpty && int.tryParse(n) != null) return true;
    }
    return false;
  }

  /// The names of each unit on a line, and a way in to rename them.
  Widget _unitNamesMenu(
    AppStateProvider provider,
    CostLine line,
    List<AvNode> units,
  ) => PopupMenuButton<String>(
    key: ValueKey('unitnames_${line.key}'),
    tooltip: 'The name of each of these',
    onSelected: (id) => _editUnitNames(provider, line, units, focus: id),
    itemBuilder: (_) => [
      for (final n in units)
        PopupMenuItem(
          value: n.id,
          child: Row(
            children: [
              Expanded(
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(n.label.isEmpty ? n.id : n.label),
                  // What kind of device it is, for a config device.
                  subtitle: configDeviceTypeLabel(n.id).isEmpty
                      ? null
                      : Text(configDeviceTypeLabel(n.id)),
                ),
              ),
              const SizedBox(width: 12),
              const Icon(Icons.edit_outlined, size: 16),
            ],
          ),
        ),
      const PopupMenuDivider(),
      const PopupMenuItem(value: '', child: Text('Edit names...')),
    ],
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${units.length}', style: const TextStyle(fontSize: 12)),
          const Icon(Icons.arrow_drop_down, size: 18),
        ],
      ),
    ),
  );

  /// One name per unit on [line]. Each name carries to the flow, the
  /// config and the floor plan.
  Future<void> _editUnitNames(
    AppStateProvider provider,
    CostLine line,
    List<AvNode> units, {
    String focus = '',
  }) async {
    final fields = {
      for (final n in units) n.id: TextEditingController(text: n.label),
    };
    final saved = await showMovableDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Device names - ${line.model.isEmpty ? line.description : line.model}'),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final n in units)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: TextField(
                      key: ValueKey('unitname_${n.id}'),
                      controller: fields[n.id],
                      autofocus: n.id == focus ||
                          (focus.isEmpty && n == units.first),
                      decoration: InputDecoration(
                        // Switcher device 1, not SWITCHERDEVICE_1.
                        labelText: configDeviceTypeLabel(n.id).isEmpty
                            ? n.id
                            : configDeviceTypeLabel(n.id),
                        helperText: configDeviceTypeLabel(n.id).isEmpty
                            ? null
                            : n.id,
                        isDense: true,
                      ),
                      onSubmitted: (_) => Navigator.of(ctx).pop(true),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            key: const ValueKey('unitnames_save'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != true) return;
    for (final n in units) {
      provider.renameAvDevice(n.id, fields[n.id]!.text);
    }
  }

  /// The Model column: maker, model and part number. A line typed by hand
  /// with no catalog part behind it has a box for its maker and one for its
  /// part number instead.
  Widget _partCell(
    BuildContext context, {
    CostLine? line,
    CostLineItem? typed,
    ValueChanged<CostLineItem>? onEdit,
    String note = '',
    VoidCallback? onSwap,
  }) => Padding(
    // Clear of the name box beside it, out of the column's own width. The
    // caption over it is inset by the same amount - see [kModelCellInset].
    padding: const EdgeInsets.only(left: kModelCellInset),
    child: _partCellBody(
      context,
      line: line,
      typed: typed,
      onEdit: onEdit,
      note: note,
      onSwap: onSwap,
    ),
  );

  Widget _partCellBody(
    BuildContext context, {
    CostLine? line,
    CostLineItem? typed,
    ValueChanged<CostLineItem>? onEdit,
    String note = '',
    VoidCallback? onSwap,
  }) {
    final theme = Theme.of(context);
    final muted = mutedInk(context, theme);
    if (typed != null && typed.catalogModel.trim().isEmpty && onEdit != null) {
      final maker = LiveTextField(
        key: ValueKey('maker_${typed.id}'),
        fieldId: 'maker_${typed.id}',
          lazy: true,
        initial: typed.manufacturer,
        hint: 'Maker',
        onChanged: (v) => onEdit(typed.copyWith(manufacturer: v)),
      );
      final part = LiveTextField(
        key: ValueKey('partno_${typed.id}'),
        fieldId: 'partno_${typed.id}',
          lazy: true,
        initial: typed.partNumber,
        hint: 'Part #',
        onChanged: (v) => onEdit(typed.copyWith(partNumber: v)),
      );
      // Side by side when there is room; one over the other in a narrow
      // window, where two boxes in a row would each be a sliver.
      final boxes = LayoutBuilder(
        builder: (context, box) => box.maxWidth < 120
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [maker, const SizedBox(height: 4), part],
              )
            : Row(
                children: [
                  Expanded(child: maker),
                  const SizedBox(width: 4),
                  Expanded(child: part),
                ],
              ),
      );
      return note.isEmpty ? boxes : Tooltip(message: note, child: boxes);
    }
    final text = line == null
        ? ''
        : partIdentity(
            manufacturer: line.manufacturer,
            model: line.model,
            partNumber: line.partNumber,
            description: line.description,
          );
    final shown = [if (text.isNotEmpty) text, if (note.isNotEmpty) note]
        .join(' · ');
    // The maker on one line and the rest on the next, when one will not fit.
    final maker = line?.manufacturer.trim() ?? '';
    final rest = line == null
        ? ''
        : [
            partIdentity(
              manufacturer: '',
              model: line.model,
              partNumber: line.partNumber,
              description: line.description,
            ),
            if (note.isNotEmpty) note,
          ].where((t) => t.isNotEmpty).join(' · ');
    final cell = _ModelCell(
      text: shown.isEmpty ? '-' : shown,
      maker: maker,
      rest: rest,
      hover: line == null ? null : _partHover(line),
      color: muted,
    );
    // Nothing to click or flag on a photographed quote.
    if (line == null || _capturing) return cell;
    return InkWell(
      key: ValueKey('partedit_${line.key}'),
      onTap: () => _showLineDetails(context, line, onSwap: onSwap),
      child: Row(
        children: [
          Expanded(child: cell),
          if (line.offCatalog)
            Tooltip(
              message: 'Maker and part number typed here, so '
                  'the price no longer follows the catalog',
              child: Icon(
                Icons.link_off,
                key: ValueKey('partoff_${line.key}'),
                size: 14,
                color: theme.colorScheme.tertiary,
              ),
            ),
        ],
      ),
    );
  }

  /// The estimate's line for an item typed under Other items.
  CostLine? _extraLineOf(CostEstimate estimate, CostLineItem item) =>
      estimate.extras.where((l) => l.key == item.id).firstOrNull;

  /// True when a line carries a maker, part number or price typed here in
  /// place of the catalog's.
  bool _lineChanged(CostLine? line) =>
      line != null &&
      (line.offCatalog || line.source == PriceSource.override);

  IconData _linkedIcon(CostLine? line) =>
      _lineChanged(line) ? Icons.library_add_outlined : Icons.edit_note;

  /// The add-to-catalog button's hover. A part already in the catalog (one
  /// with no price is not linked to the row) is an update, not an add.
  String _addToCatalogTip(
    AppStateProvider provider,
    String model, {
    String what = 'line',
  }) {
    final entry = model.trim().isEmpty
        ? null
        : provider.avDeviceLibrary.templateForModel(model.trim());
    if (entry == null) return 'Add this $what to the device catalog';
    return entry.price > 0
        ? 'Update ${entry.model} in the device catalog'
        : 'Update ${entry.model} in the device catalog - it has no price yet';
  }

  String _linkedTip(CostLine? line, String part, String where) =>
      _lineChanged(line)
      ? "Save this line's changes to $part in the $where"
      : 'Edit $part in the $where';

  /// Opens [part]'s catalog entry from its row. A line with its own maker,
  /// part number or price opens with those filled in, and saving puts the
  /// line back on the catalog.
  Future<void> _editCatalogFromLine(
    BuildContext context,
    AppStateProvider provider,
    String part,
    CostLine? line,
  ) {
    if (line == null || !_lineChanged(line)) {
      return _addToCatalog(context, provider, suggestedModel: part);
    }
    return _addToCatalog(
      context,
      provider,
      suggestedModel: part,
      manufacturer: line.offCatalog ? line.manufacturer : '',
      partNumber: line.offCatalog ? line.partNumber : '',
      price: line.source == PriceSource.override ? line.unitPrice : 0,
      priceKey: line.key,
      partKey: line.key,
    );
  }

  /// Edits a line's maker and part number, warning that it leaves the
  /// catalog; a line already off it can be put back.
  /// Everything on [line], selectable, with a button that copies it all and
  /// one that edits the maker and part number.
  Future<void> _showLineDetails(
    BuildContext context,
    CostLine line, {
    VoidCallback? onSwap,
  }) async {
    final currency = context.read<AppStateProvider>().roomCost.currency;
    final rows = <(String, String)>[
      ('Item', line.description.trim()),
      ('Manufacturer', line.manufacturer.trim()),
      ('Model', line.model.trim()),
      ('Part number', line.partNumber.trim()),
      ('Category', line.category.trim()),
      ('Qty', trimNumber(line.qty)),
      if (line.spareQty > 0) ('Spares', trimNumber(line.spareQty)),
      ('Unit price', formatMoney(line.unitPrice, currency)),
      if (line.shippingEach > 0)
        ('Ship ea.', formatMoney(line.shippingEach, currency)),
      (
        'Extended',
        line.furnished ? priceFromLabel(line) : formatMoney(line.total, currency),
      ),
      ('Price from', priceFromLabel(line)),
    ].where((r) => r.$2.isNotEmpty).toList();
    final text = [for (final (k, v) in rows) '$k: $v'].join('\n');
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const DialogTitle(Text('Line item')),
        content: SizedBox(
          width: 460,
          child: SelectionArea(
            child: Table(
              key: const ValueKey('line_details'),
              columnWidths: const {0: IntrinsicColumnWidth()},
              children: [
                for (final (k, v) in rows)
                  TableRow(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(0, 3, 16, 3),
                        child: Text(
                          k,
                          style: TextStyle(color: mutedInk(ctx, Theme.of(ctx))),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Text(v),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        actions: [
          // Another catalog item on this line - the same as the row's
          // Replace button.
          if (onSwap != null)
            TextButton.icon(
              key: const ValueKey('line_details_swap'),
              icon: const Icon(Icons.find_replace, size: 18),
              label: const Text('Swap for another item'),
              onPressed: () => Navigator.of(ctx).pop('swap'),
            ),
          TextButton.icon(
            key: const ValueKey('line_details_edit'),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('Edit maker and part #'),
            onPressed: () => Navigator.of(ctx).pop('edit'),
          ),
          TextButton.icon(
            key: const ValueKey('line_details_copy'),
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('Copy line'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('Line copied')),
                );
              }
            },
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    if (action == 'edit') await _editLinePart(context, line);
    if (action == 'swap') onSwap?.call();
  }

  Future<void> _editLinePart(BuildContext context, CostLine line) async {
    final provider = context.read<AppStateProvider>();
    final maker = TextEditingController(text: line.manufacturer.trim());
    final part = TextEditingController(text: line.partNumber.trim());
    // A catalog price is kept as the room price, so the total does not move.
    final keep = isCatalogSource(line.source) ? line.unitPrice : null;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return AlertDialog(
          title: const Text('Manufacturer and part number'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const ValueKey('partedit_maker'),
                  controller: maker,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Manufacturer'),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('partedit_part'),
                  controller: part,
                  decoration: const InputDecoration(labelText: 'Part number'),
                  onSubmitted: (_) => Navigator.of(ctx).pop(true),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      line.offCatalog
                          ? Icons.link_off
                          : Icons.warning_amber_rounded,
                      size: 18,
                      color: theme.colorScheme.tertiary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        line.offCatalog
                            ? 'This line is off the catalog, so its price '
                                  'doesn\'t follow catalog price changes.'
                            : keep != null
                            ? 'Changing these takes the line off the catalog. '
                                  'Its price stays at '
                                  '${formatMoney(keep, provider.avCost.currency)} '
                                  'as a room price and stops following '
                                  'catalog price changes.'
                            : 'Changing these takes the line off the catalog. '
                                  'Its price won\'t follow catalog price '
                                  'changes.',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            if (line.offCatalog)
              TextButton(
                key: const ValueKey('partedit_restore'),
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Restore catalog'),
              ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              key: const ValueKey('partedit_save'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    if (saved == null) return;
    if (!saved) {
      provider.clearAvCostLinePart(line.key);
      return;
    }
    final nextMaker = maker.text.trim();
    final nextPart = part.text.trim();
    if (nextMaker == line.manufacturer.trim() &&
        nextPart == line.partNumber.trim()) {
      return;
    }
    provider.setAvCostLinePart(
      line.key,
      manufacturer: nextMaker,
      partNumber: nextPart,
      keepPrice: keep,
    );
  }

  /// The notice from Settings, shown as it prints, with the way to edit it.
  Widget _noticeCard(BuildContext context, AppStateProvider provider) {
    final theme = Theme.of(context);
    final notice = provider.estimateNotice.trim();
    return Card(
      key: const ValueKey('cost_notice'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(child: _CardHeading(title: 'Notice')),
                if (!_capturing)
                  TextButton.icon(
                    key: const ValueKey('cost_notice_edit'),
                    onPressed: () => showEstimateNoticeDialog(context),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Edit for every estimate'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              notice.isEmpty ? 'No notice. Set one in App Config.' : notice,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: notice.isEmpty ? mutedInk(context, theme) : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _textCard(
    BuildContext context, {
    required String title,
    required String fieldId,
    required String value,
    required String hint,
    required ValueChanged<String> onChanged,
  }) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CardHeading(title: title),
            const SizedBox(height: 8),
            if (_capturing)
              Text(value.trim(), style: theme.textTheme.bodyMedium)
            else
              LiveTextField(
                key: ValueKey(fieldId),
                fieldId: fieldId,
                lazy: true,
                initial: value,
                hint: hint,
                minLines: 3,
                maxLines: 16,
                onChanged: onChanged,
              ),
          ],
        ),
      ),
    );
  }

  /// The per-unit shipping box for one line, keyed like its price.
  Widget _shippingCell(
    AppStateProvider provider,
    String lineKey,
    String currency,
  ) {
    final each = provider.avCost.shippingEach[lineKey] ?? 0;
    return LiveTextField(
      key: ValueKey('ship_$lineKey'),
      fieldId: 'ship_$lineKey',
      initial: each == 0 ? '' : trimNumber(each),
      prefix: currency,
      money: true,
      numeric: true,
      hint: '0',
      onChanged: (v) =>
          provider.setAvCostShipping(lineKey, double.tryParse(v) ?? 0),
    );
  }

  // --- custom PDF sections -----------------------------------------------

  /// The buttons that add a titled block to the PDF.
  Widget _addSectionBar(BuildContext context, AppStateProvider provider) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          key: const ValueKey('cost_add_section'),
          icon: const Icon(Icons.notes, size: 16),
          label: const Text('Add text section'),
          onPressed: () => provider.addAvCostSection(),
        ),
        OutlinedButton.icon(
          key: const ValueKey('cost_add_list_section'),
          icon: const Icon(Icons.format_list_bulleted, size: 16),
          label: const Text('Add list section'),
          onPressed: () => provider.addAvCostSection(bulleted: true),
        ),
        Text(
          'Each section prints on the PDF with its own title.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  /// One custom section: its title, its text, and where it prints.
  Widget _sectionCard(
    BuildContext context,
    AppStateProvider provider,
    EstimateSection section,
  ) {
    final theme = Theme.of(context);
    final index = provider.avCost.sections.indexOf(section);
    final count = provider.avCost.sections.length;
    if (_capturing) {
      final lines = section.body
          .trim()
          .split('\n')
          .where((l) => l.trim().isNotEmpty);
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CardHeading(
                title: section.title.trim().isEmpty
                    ? 'Notes'
                    : section.title.trim(),
              ),
              const SizedBox(height: 8),
              Text(
                section.bulleted
                    ? lines.map((l) => '\u2022 ${l.trim()}').join('\n')
                    : section.body.trim(),
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      );
    }
    return Card(
      key: ValueKey('cost_section_${section.id}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: LiveTextField(
                    fieldId: 'section_title_${section.id}',
                    initial: section.title,
                    label: 'Section title',
                    hint: section.bulleted ? 'e.g. Deliverables' : 'e.g. Exclusions',
                    onChanged: (v) => provider.updateAvCostSection(
                      section.copyWith(title: v),
                    ),
                  ),
                ),
                avRowIcon(
                  Icons.arrow_upward,
                  'Move up',
                  index > 0
                      ? () => provider.moveAvCostSection(section.id, -1)
                      : null,
                ),
                avRowIcon(
                  Icons.arrow_downward,
                  'Move down',
                  index < count - 1
                      ? () => provider.moveAvCostSection(section.id, 1)
                      : null,
                ),
                avRowIcon(
                  Icons.delete_outline,
                  'Remove this section',
                  () => provider.removeAvCostSection(section.id),
                  danger: true,
                ),
              ],
            ),
            const SizedBox(height: 8),
            LiveTextField(
              fieldId: 'section_body_${section.id}',
              initial: section.body,
              hint: section.bulleted
                  ? 'One item per line - each prints as a bullet'
                  : 'The text of this section',
              minLines: 3,
              maxLines: 16,
              onChanged: (v) => provider.updateAvCostSection(
                section.copyWith(body: v),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<EstimateSectionPlace>(
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                  ),
                  segments: const [
                    ButtonSegment(
                      value: EstimateSectionPlace.beforePricing,
                      label: Text('Above pricing'),
                    ),
                    ButtonSegment(
                      value: EstimateSectionPlace.afterTotals,
                      label: Text('Below totals'),
                    ),
                  ],
                  selected: {section.place},
                  onSelectionChanged: (v) => provider.updateAvCostSection(
                    section.copyWith(place: v.first),
                  ),
                ),
                FilterChip(
                  avatar: const Icon(Icons.format_list_bulleted, size: 16),
                  label: const Text('Bulleted list'),
                  selected: section.bulleted,
                  onSelected: (v) => provider.updateAvCostSection(
                    section.copyWith(bulleted: v),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // --- labor ---------------------------------------------------------------

  /// Crews, priced as rate x techs x hours. The head count and the hours stay
  /// visible next to the money because that is what gets checked: "two CTS III
  /// for three days" is arguable, a lump sum is not.
  Widget _laborCard(
    BuildContext context,
    AppStateProvider provider,
    CostEstimate estimate,
  ) {
    final theme = Theme.of(context);
    final currency = estimate.currency;
    final book = provider.laborRates;
    // The crews priced here: an optional one listed apart is on the
    // Optional upgrades card instead.
    final lines = [
      for (final l in provider.avCost.labor)
        if (estimate.labor.any((c) => c.id == l.id)) l,
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CardHeading(
              title: 'Labor',
              subtitle: estimate.labor.isEmpty
                  ? 'rate x techs x hours, off the shared rate card'
                  : '${trimNumber(estimate.laborCrewHours)} crew hours, '
                      '${trimNumber(estimate.laborHours)} total hours',
              actions: [
                PrintHide(child: TextButton.icon(
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add crew'),
                  onPressed: () => provider.addAvCostLabor(),
                )),
              ],
            ),
            if (book.allUnset)
              // A rate card nobody has filled in is a job to do, not a line on
              // a quote.
              PrintHide(
                child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: theme.colorScheme.error,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'No job type has an hourly rate yet. Open '
                        '"Labor rates" and set them once, and every room '
                        'costs from the same card.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
                ),
              ),
            if (lines.isNotEmpty) ...[
              const SizedBox(height: 4),
              _headerRow(context, _kLaborCols),
              const Divider(height: 12),
            ],
            for (final (i, line) in lines.indexed)
              Builder(
                builder: (context) {
                  final costed = estimate.labor.firstWhere(
                    (l) => l.id == line.id,
                  );
                  return _stripe(
                    context,
                    i,
                    Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: _gridRow(_kLaborCols, [
                      // Job type
                      _JobTypeField(
                        book: book,
                        rateId: line.rateId,
                        currency: currency,
                        onChanged: (v) => provider.updateAvCostLabor(
                          line.copyWith(rateId: v),
                        ),
                      ),
                      // Scope
                      LiveTextField(
                        fieldId: 'labor_desc_${line.id}',
                        initial: line.description,
                        hint: 'e.g. Rack build and termination',
                        onChanged: (v) => provider.updateAvCostLabor(
                          line.copyWith(description: v),
                        ),
                      ),
                      // Techs
                      LiveTextField(
                        fieldId: 'labor_techs_${line.id}',
                        initial: trimNumber(line.techs),
                        numeric: true,
                        onChanged: (v) => provider.updateAvCostLabor(
                          line.copyWith(techs: double.tryParse(v) ?? 0),
                        ),
                      ),
                      // Hours each
                      LiveTextField(
                        fieldId: 'labor_hours_${line.id}',
                        initial:
                            line.hours == 0 ? '' : trimNumber(line.hours),
                        numeric: true,
                        onChanged: (v) => provider.updateAvCostLabor(
                          line.copyWith(hours: double.tryParse(v) ?? 0),
                        ),
                      ),
                      // Total hours: the crew times its hours.
                      Text(
                        trimNumber(costed.totalHours),
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 13),
                      ),
                      // Rate. Blank follows the card; a figure here is what
                      // THIS job pays, which is how overtime and a one-off
                      // subcontract rate get recorded.
                      LiveTextField(
                        fieldId: 'labor_rate_${line.id}',
                        initial: line.customRate == 0
                            ? ''
                            : trimNumber(line.customRate),
                        hint: costed.unrated
                            ? 'set'
                            : trimNumber(costed.hourlyRate),
                        hintIsValue: !costed.unrated,
                        prefix: currency,
                        money: true,
                        numeric: true,
                        onChanged: (v) => provider.updateAvCostLabor(
                          line.copyWith(
                            customRate: double.tryParse(v) ?? 0,
                          ),
                        ),
                      ),
                      // Extended - or what it is worth, given in kind.
                      costed.furnishedBy != null
                          ? Text(
                              'in kind ${formatMoney(costed.listTotal, currency)}',
                              key: ValueKey('labor_in_kind_${line.id}'),
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 12,
                                fontStyle: FontStyle.italic,
                                color: theme.colorScheme.primary,
                              ),
                            )
                          : Text(
                              costed.unrated
                                  ? 'no rate'
                                  : formatMoney(costed.total, currency),
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: costed.unrated
                                    ? theme.colorScheme.error
                                    : null,
                              ),
                            ),
                      // Taxable
                      PrintableCheckbox(
                        value: line.taxable,
                        onChanged: (v) => provider.updateAvCostLabor(
                          line.copyWith(taxable: v ?? false),
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _laborInKindButton(context, provider, costed),
                          avRowIcon(
                            Icons.delete_outline,
                            'Remove crew',
                            () => provider.removeAvCostLabor(line.id),
                            danger: true,
                          ),
                        ],
                      ),
                    ], rowKey: ValueKey('gridrow_labor_${line.id}')),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  // --- other items ---------------------------------------------------------
  /// Estimate only, at the top of the page: on hides the programming tabs -
  /// Wizard, Devices, System, Raw JSON - and keeps everything else; off is
  /// Convert to programmed room. Nothing is deleted either way.
  Widget _estimateOnlySwitch(BuildContext context, AppStateProvider provider) {
    final on = provider.isEstimateRoom;
    return Align(
      alignment: Alignment.centerRight,
      child: Tooltip(
        message: on
            ? 'Estimate only: Wizard, Devices, System and Raw JSON are hidden. '
                  'Turn it off to convert it to a programmed room.'
            : 'Back to an estimate only: hides Wizard, Devices, System and '
                  'Raw JSON. The config, drawings, racks and photos stay.',
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Text('Estimate only'),
          const SizedBox(width: 6),
          Switch(
            key: const ValueKey('cost_estimate_only'),
            value: on,
            onChanged: (v) async {
              if (!v) {
                await convertToProgrammedRoom(context, provider);
                return;
              }
              final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Back to an estimate only?'),
                      content: const Text(
                        'This hides the Wizard, Devices, System and Raw JSON '
                        'tabs. Nothing\'s deleted: the room config stays as it '
                        'is, and the AV Flow, Floor Plan, Schematic, Cabling, '
                        'Racks and Photos stay. Turn Estimate only off to '
                        'program the room again.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          key: const ValueKey('cost_estimate_only_go'),
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('Estimate only'),
                        ),
                      ],
                    ),
                  ) ??
                  false;
              if (ok) provider.setRoomMode(RoomMode.estimate);
            },
          ),
        ]),
      ),
    );
  }

  /// Lines charged with a crew: lumber, parts for the contractor. Listed
  /// with the crew they go with, totaled, and in the room total or not.
  Widget _laborChargesCard(
    BuildContext context,
    AppStateProvider provider,
    CostEstimate estimate,
  ) {
    final theme = Theme.of(context);
    final included = provider.avCost.includeLaborCharges;
    String money(double v) => formatMoney(v, estimate.currency);
    final small = theme.textTheme.bodySmall;
    final bold = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w600,
    );
    Widget figure(String label, double value, {Key? key, bool strong = false}) =>
        Padding(
          key: key,
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(label, style: strong ? bold : null)),
            Text(money(value), style: strong ? bold : null),
          ]),
        );
    return Card(
      key: const ValueKey('cost_labor_charges_card'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CardHeading(
              title: 'Labor charges',
              subtitle: included
                  ? 'counted in the room total'
                  : 'listed, not in the room total',
            ),
            PrintHide(
              child: _switch(
                key: const ValueKey('cost_labor_charges_include'),
                label: 'Room total with labor charges',
                value: included,
                onChanged: provider.setAvCostIncludeLaborCharges,
              ),
            ),
            const Divider(height: 12),
            for (final c in estimate.laborCharges)
              Padding(
                key: ValueKey('cost_labor_charge_row_${c.line.key}'),
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(children: [
                  _furnishedButton(context, provider, c.line),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      c.line.description,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: Text(
                      c.crew,
                      overflow: TextOverflow.ellipsis,
                      style: small,
                    ),
                  ),
                  SizedBox(
                    width: 140,
                    child: Text(
                      '${trimNumber(c.line.qty)} x ${money(c.line.unitPrice)}',
                      textAlign: TextAlign.right,
                      style: small,
                    ),
                  ),
                  SizedBox(
                    width: 120,
                    child: Text(
                      money(c.line.total + c.line.shippingTotal),
                      textAlign: TextAlign.right,
                    ),
                  ),
                ]),
              ),
            const Divider(height: 16),
            figure('Labor charges', estimate.laborChargesTotal,
                key: const ValueKey('cost_labor_charges_total')),
            figure('Room without labor charges',
                estimate.grandWithoutLaborCharges,
                strong: !included),
            figure('Room with labor charges', estimate.grandWithLaborCharges,
                strong: included),
          ],
        ),
      ),
    );
  }

  /// The optional upgrades: what they come to, the room with and without
  /// them, and the two switches.
  Widget _optionalCard(
    BuildContext context,
    AppStateProvider provider,
    CostEstimate estimate,
  ) {
    final theme = Theme.of(context);
    final settings = provider.avCost;
    final currency = estimate.currency;
    String money(double v) => formatMoney(v, currency);
    final small = theme.textTheme.bodySmall;
    final bold = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w600,
    );
    Widget figure(String label, double value, {Key? key, bool strong = false}) =>
        Padding(
          key: key,
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(label, style: strong ? bold : null)),
            Text(money(value), style: strong ? bold : null),
          ]),
        );
    return Card(
      key: const ValueKey('cost_optional_card'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CardHeading(
              title: 'Optional upgrades',
              subtitle: settings.includeOptional
                  ? 'counted in the room total, listed with the parts'
                  : 'in their own section, not in the room total',
              actions: [
                PrintHide(
                  child: TextButton.icon(
                    key: const ValueKey('cost_optional_purge'),
                    icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                    label: const Text('Remove options not bought...'),
                    onPressed: () => _purgeOptional(context, provider),
                  ),
                ),
              ],
            ),
            PrintHide(
              child: Wrap(
                spacing: 16,
                children: [
                  // On, they are counted and listed with the parts; off, in
                  // their own section.
                  _switch(
                    key: const ValueKey('cost_optional_include'),
                    label: 'Include options in the room total',
                    value: settings.includeOptional,
                    onChanged: provider.setAvCostIncludeOptional,
                  ),
                ],
              ),
            ),
            // The project total is set on the Project tab, for all rooms,
            // this one, or option by option. Said here so a room left out
            // is not a surprise.
            if (provider.openProjectRoom case final ref?)
              Builder(builder: (context) {
                final counted = provider.project.optionsCounted(ref);
                final some = counted &&
                    ref.optionalLinesOff.any(settings.optionalLines.contains);
                return Padding(
                  key: const ValueKey('cost_optional_project_note'),
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(children: [
                    Icon(
                      !counted
                          ? Icons.playlist_remove
                          : some
                          ? Icons.playlist_add
                          : Icons.playlist_add_check,
                      size: 16,
                      color: !counted
                          ? theme.colorScheme.error
                          : theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        !counted
                            ? 'Not in the project total: this room\'s '
                                  'options are left out on the Project tab.'
                            : some
                            ? 'Some in the project total: the Project tab '
                                  'leaves the others out.'
                            : 'In the project total. Set on the Project tab.',
                        style: small,
                      ),
                    ),
                  ]),
                );
              }),
            if (estimate.optional.isNotEmpty ||
                estimate.optionalLabor.isNotEmpty) ...[
              const Divider(height: 12),
              for (final line in estimate.optionalLabor)
                Padding(
                  key: ValueKey('cost_optional_row_${line.id}'),
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(children: [
                    _laborInKindButton(context, provider, line),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        [line.roleName, line.description]
                            .where((s) => s.trim().isNotEmpty)
                            .join(' - '),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    SizedBox(
                      width: 140,
                      child: Text(
                        '${trimNumber(line.totalHours)} hrs x '
                        '${money(line.hourlyRate)}',
                        textAlign: TextAlign.right,
                        style: small,
                      ),
                    ),
                    SizedBox(
                      width: 120,
                      child: Text(
                        money(line.total),
                        textAlign: TextAlign.right,
                      ),
                    ),
                  ]),
                ),
              for (final line in estimate.optional)
                Padding(
                  key: ValueKey('cost_optional_row_${line.key}'),
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(children: [
                    _furnishedButton(context, provider, line),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            line.description,
                            overflow: TextOverflow.ellipsis,
                          ),
                          // The details a full row shows, so an option can be
                          // looked up and quoted before it is in the total.
                          if (_optionalDetails(line) case final details
                              when details.isNotEmpty)
                            Text(
                              details,
                              key: ValueKey('cost_optional_details_${line.key}'),
                              style: small,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 140,
                      child: Text(
                        '${trimNumber(line.qty)} x ${money(line.unitPrice)}',
                        textAlign: TextAlign.right,
                        style: small,
                      ),
                    ),
                    SizedBox(
                      width: 120,
                      child: Text(
                        money(line.total + line.shippingTotal),
                        textAlign: TextAlign.right,
                      ),
                    ),
                  ]),
                ),
            ] else
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Listed in their own sections, with the playlist icon on '
                  'the tag button.',
                  style: small,
                ),
              ),
            const Divider(height: 16),
            figure('Options', estimate.optionalTotal,
                key: const ValueKey('cost_optional_total')),
            // What the options add to the room, fees and tax included.
            figure(
              'Options (with taxes)',
              estimate.grandWithOptions - estimate.grandWithoutOptions,
              key: const ValueKey('cost_optional_total_taxed'),
            ),
            figure('Room without options (with taxes)',
                estimate.grandWithoutOptions,
                key: const ValueKey('cost_optional_without'),
                strong: !settings.includeOptional),
            figure('Room with options (with taxes)', estimate.grandWithOptions,
                key: const ValueKey('cost_optional_with'),
                strong: settings.includeOptional),
          ],
        ),
      ),
    );
  }

  /// Maker, part number, model and category of an optional part, as one
  /// line: whichever are known.
  static String _optionalDetails(CostLine line) {
    final model = line.model.trim();
    return [
      line.manufacturer.trim(),
      if (line.partNumber.trim().isNotEmpty) 'Part ${line.partNumber.trim()}',
      if (model.isNotEmpty && model != line.description.trim()) model,
      line.category.trim(),
    ].where((s) => s.isNotEmpty).join('  ·  ');
  }

  Widget _switch({
    required Key key,
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Switch(key: key, value: value, onChanged: onChanged),
        const SizedBox(width: 4),
        Text(label),
      ]);

  /// Asks, then takes the optional parts off the room file.
  Future<void> _purgeOptional(
    BuildContext context,
    AppStateProvider provider,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final n = provider.avCost.optionalLines.length;
    final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Remove the options not bought?'),
            content: Text(
              'This takes the $n optional line${n == 1 ? '' : 's'} off this '
              'room, for when it\'s gone out to buy without them. A part drawn on '
              'the AV Flow comes off the drawing too, with its cables and its '
              'config block. Untick Optional on any that were bought first.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const ValueKey('cost_optional_purge_go'),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Remove them'),
              ),
            ],
          ),
        ) ??
        false;
    if (!ok) return;
    final gone = provider.purgeAvCostOptional();
    showTimedSnackBar(
      messenger,
      SnackBar(
        content: Text('$gone optional part${gone == 1 ? '' : 's'} taken off '
            'the room. Save to write it to the room file.'),
      ),
    );
  }

  Widget _itemsCard(
    BuildContext context,
    AppStateProvider provider,
    CostEstimate estimate,
  ) {
    final currency = estimate.currency;
    // The lines priced here: the room's own, and the project's add-ons for
    // its priority. Optional ones listed apart, and ones the priority leaves
    // as existing, are not.
    final ref = provider.openProjectRoom;
    final own = {
      for (final i in provider.avCost.items) i.id: i,
      if (ref != null && !ref.wholeRoom)
        for (final i in projectAddOnItems(
          project: provider.project,
          priority: ref.priority,
          settings: provider.avCost,
          library: provider.avDeviceLibrary,
        ))
          i.id: i,
    };
    final items = [
      for (final l in estimate.extras)
        if (!l.furnished) ?own[l.key],
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CardHeading(
              title: 'Other items',
              subtitle:
                  'labor, cable, mounts - anything not a device on the canvas',
              actions: [
                // One way on, the same dialog as the other cards.
                PrintHide(child: TextButton.icon(
                  key: const ValueKey('cost_add_items'),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add other items'),
                  onPressed: () => _addExtraPart(
                    context,
                    provider,
                    kind: _ExtraPart.misc,
                  ),
                )),
              ],
            ),
            if (items.isNotEmpty) ...[
              const SizedBox(height: 4),
              _headerRow(
                context,
                _withShipping(_kItemsCols, provider.avCost.showShipping),
              ),
              const Divider(height: 12),
            ],
            for (final (i, item) in items.indexed)
              _spot(item.id, _stripe(
                context,
                i,
                Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: _gridRow(
                    _withShipping(_kItemsCols, provider.avCost.showShipping), [
                    // Description
                    LiveTextField(
                      fieldId: 'desc_${item.id}',
          lazy: true,
                      initial: item.description,
                      hint: 'e.g. Installation labor',
                      onChanged: (v) => provider.updateAvCostItem(
                        item.copyWith(description: v),
                      ),
                    ),
                    // Model
                    _partCell(
                      context,
                      line: estimate.extras
                          .where((l) => l.key == item.id)
                          .firstOrNull,
                      typed: item,
                      onEdit: provider.updateAvCostItem,
                      onSwap: () => _swapExtraLine(
                        context,
                        provider,
                        item,
                        kind: _ExtraPart.misc,
                      ),
                    ),
                    // Category
                    LiveTextField(
                      fieldId: 'cat_${item.id}',
          lazy: true,
                      initial: item.category,
                      hint: 'Labor',
                      onChanged: (v) => provider.updateAvCostItem(
                        item.copyWith(category: v),
                      ),
                    ),
                    // Qty
                    LiveTextField(
                      fieldId: 'qty_${item.id}',
                      initial: trimNumber(item.qty),
                      numeric: true,
                      onChanged: (v) => provider.updateAvCostItem(
                        item.copyWith(qty: double.tryParse(v) ?? 0),
                      ),
                    ),
                    // Unit price. A catalog item shows the price the estimate
                    // uses - the catalog's - behind the box, and a figure
                    // typed is this room's price, like the equipment rows. It
                    // used to show only the typed price, so a catalog item
                    // read blank and $0.00 while the total charged it.
                    if (item.catalogModel.isNotEmpty &&
                        _extraLineOf(estimate, item) != null)
                      LiveTextField(
                        fieldId: 'itemprice_${item.id}',
                        initial: _roomPriceText(
                            provider, _extraLineOf(estimate, item)!),
                        prefix: currency,
                        money: true,
                        numeric: true,
                        hint: _resolvedPriceHint(_extraLineOf(estimate, item)!),
                        hintIsValue: true,
                        onChanged: (v) {
                          final parsed = double.tryParse(v);
                          provider.setAvCostPrice(
                            item.id,
                            v.trim().isEmpty ? null : (parsed ?? 0),
                          );
                        },
                      )
                    else
                      LiveTextField(
                        fieldId: 'unit_${item.id}',
                        initial: item.unitPrice == 0
                            ? ''
                            : trimNumber(item.unitPrice),
                        prefix: currency,
                        money: true,
                        numeric: true,
                        onChanged: (v) => provider.updateAvCostItem(
                          item.copyWith(unitPrice: double.tryParse(v) ?? 0),
                        ),
                      ),
                    if (provider.avCost.showShipping)
                      _shippingCell(provider, item.id, currency),
                    // Extended, as the estimate charges it.
                    Text(
                      formatMoney(
                        _extraLineOf(estimate, item)?.total ?? item.total,
                        currency,
                      ),
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    // Taxable
                    PrintableCheckbox(
                      value: item.taxable,
                      onChanged: (v) => provider.updateAvCostItem(
                        item.copyWith(taxable: v ?? true),
                      ),
                    ),
                    // The row's buttons, as one cell, hard against the
                    // right-hand edge - see the equipment table's.
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // The tag button - optional, in kind, bought for the
                        // priority - first, as on the tables above.
                        if (_extraLineOf(estimate, item) case final line?)
                          _furnishedButton(context, provider, line)
                        else
                          _rowSlotGap,
                        // Another model off the catalog, like the equipment.
                        KeyedSubtree(
                          key: ValueKey('item_swap_${item.id}'),
                          child: avRowIcon(
                            Icons.find_replace,
                            'Replace this with another model',
                            () => _swapExtraLine(
                              context,
                              provider,
                              item,
                              kind: _ExtraPart.misc,
                            ),
                          ),
                        ),
                        avRowIcon(
                          item.catalogModel.isEmpty
                              ? Icons.library_add_outlined
                              : _linkedIcon(_extraLineOf(estimate, item)),
                          item.catalogModel.isEmpty
                              ? _addToCatalogTip(
                                  provider,
                                  item.description,
                                  what: 'item',
                                )
                              : _linkedTip(
                                  _extraLineOf(estimate, item),
                                  item.catalogModel,
                                  'catalog',
                                ),
                          item.catalogModel.isNotEmpty
                              ? () => _editCatalogFromLine(
                                    context,
                                    provider,
                                    item.catalogModel,
                                    _extraLineOf(estimate, item),
                                  )
                              : () => _addLineToCatalog(
                                    context,
                                    provider,
                                    item,
                                    kind: _ExtraPart.misc,
                                  ),
                        ),
                        _rowSlotGap,
                        KeyedSubtree(
                          key: ValueKey('item_delete_${item.id}'),
                          child: avRowIcon(
                            Icons.delete_outline,
                            'Remove item',
                            () => _removeTiedLine(
                              context,
                              provider,
                              key: item.id,
                              name: item.description,
                              remove: () => provider.removeAvCostItem(item.id),
                            ),
                            danger: true,
                          ),
                        ),
                      ],
                    ),
                  ], rowKey: ValueKey('gridrow_item_${item.id}')),
              ),
              )),
          ],
        ),
      ),
    );
  }

  // --- fees ----------------------------------------------------------------
  Widget _feesCard(
    BuildContext context,
    AppStateProvider provider,
    RoomCostSettings settings,
  ) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CardHeading(
              title: 'Fees',
              subtitle: 'each a percentage of the subtotal before tax',
              actions: [
                PrintHide(child: TextButton.icon(
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add fee'),
                  onPressed: () => provider.addAvCostFee(),
                )),
              ],
            ),
            if (settings.fees.isEmpty)
              // NOT ON THE IMAGE. It is an instruction to the person filling
              // the estimate in - what a fee is for and how several of them
              // work out - and the copy that gets sent out is not addressed to
              // them. The same rule the hardware card's empty note follows,
              // and the one that drops every card's subtitle from the capture.
              PrintHide(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'No fees. Add one for freight, installation, contingency '
                    'or overhead. You can add several, and each is worked out '
                    'on the same pre-tax subtotal, not on top of each other.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ),
            for (final fee in settings.fees)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: LiveTextField(
                        fieldId: 'fee_name_${fee.id}',
                        initial: fee.name,
                        hint: 'e.g. Freight',
                        onChanged: (v) =>
                            provider.updateAvCostFee(fee.copyWith(name: v)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 110,
                      child: LiveTextField(
                        fieldId: 'fee_pct_${fee.id}',
                        initial: fee.percent == 0
                            ? ''
                            : trimNumber(fee.percent),
                        suffix: '%',
                        numeric: true,
                        onChanged: (v) => provider.updateAvCostFee(
                          fee.copyWith(percent: double.tryParse(v) ?? 0),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Compact and shrink-wrapped: the stock 48px tap target
                    // plus the caption overflowed this row once the totals
                    // card took its width out of the card.
                    SizedBox(
                      width: 96,
                      child: Row(
                        children: [
                          PrintableCheckbox(
                            dense: true,
                            value: fee.taxable,
                            onChanged: (v) => provider.updateAvCostFee(
                              fee.copyWith(taxable: v ?? true),
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Flexible(
                            child: Text(
                              'Taxed',
                              style: TextStyle(fontSize: 12),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    avRowIcon(
                      Icons.delete_outline,
                      'Remove fee',
                      () => provider.removeAvCostFee(fee.id),
                      danger: true,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  // --- totals --------------------------------------------------------------
  Widget _totalsCard(BuildContext context, CostEstimate estimate) {
    final theme = Theme.of(context);
    final currency = estimate.currency;
    Widget row(
      String label,
      double value, {
      bool bold = false,
      bool big = false,
    }) {
      final style = TextStyle(
        fontSize: big ? 16 : 13,
        fontWeight: bold || big ? FontWeight.bold : FontWeight.normal,
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(child: Text(label, style: style)),
            Text(formatMoney(value, currency), style: style),
          ],
        ),
      );
    }

    return Card(
      color: theme.colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Totals', style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            row('Equipment', estimate.equipmentTotal),
            if (estimate.hardware.isNotEmpty)
              row('Rack hardware', estimate.hardwareTotal),
            if (estimate.cabling.isNotEmpty)
              row('Cabling', estimate.cablingTotal),
            if (estimate.labor.isNotEmpty)
              row(
                'Labor (${laborHoursLabel(estimate)})',
                estimate.laborTotal,
              ),
            if (estimate.extras.isNotEmpty)
              row('Other items', estimate.extrasTotal),
            if (estimate.optionalIncluded && estimate.optional.isNotEmpty)
              row('Optional upgrades', estimate.optionalTotal),
            if (estimate.laborCharges.isNotEmpty &&
                estimate.laborChargesIncluded)
              row('Labor charges', estimate.laborChargesTotal),
            if (estimate.shippingTotal > 0)
              row('Shipping', estimate.shippingTotal),
            const Divider(),
            row('Subtotal before tax', estimate.subtotal, bold: true),
            for (final f in estimate.fees)
              row(
                '${f.fee.name.trim().isEmpty ? 'Fee' : f.fee.name} '
                '(${formatPercent(f.fee.percent)})',
                f.amount,
              ),
            if (estimate.taxPercent > 0) ...[
              const Divider(),
              row('Taxable amount', estimate.taxableBase),
              row(
                '${estimate.taxLabel} (${formatPercent(estimate.taxPercent)})',
                estimate.tax,
              ),
            ],
            const Divider(),
            row('TOTAL', estimate.grandTotal, big: true),
            // What is given rather than bought, at what it is worth - not in
            // the total above.
            if (estimate.inKind.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                'In kind (not in the total)',
                key: const ValueKey('cost_in_kind'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              for (final s in estimate.inKindBySource) row(s.source, s.value),
              row('In-kind value', estimate.inKindTotal, bold: true),
              row(
                'Project value with in kind',
                estimate.grandTotal + estimate.inKindTotal,
              ),
            ],
            if (estimate.unpricedLines > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Excludes ${estimate.unpricedDevices} device'
                  '${estimate.unpricedDevices == 1 ? '' : 's'} with no price. '
                  'Set prices in the table above, or once in the Catalog tab '
                  'so every room gets them.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            // Short on purpose is still short: said plainly, and in the plain
            // text color rather than the error one, because this one is a
            // decision somebody made rather than something missing.
            if (estimate.excludedDevices > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Not quoted: ${estimate.excludedDevices} device'
                  '${estimate.excludedDevices == 1 ? '' : 's'} on the diagram '
                  '${estimate.excludedDevices == 1 ? 'is' : 'are'} marked as '
                  'existing, owner-furnished or by others.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (estimate.unratedLabor > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Excludes ${estimate.unratedLabor} labor line'
                  '${estimate.unratedLabor == 1 ? '' : 's'} whose job type '
                  'has no hourly rate set.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            // A total built partly on category averages is a budget. Saying so
            // here is the difference between a planning figure and a number
            // somebody quotes a stakeholder.
            if (estimate.otherTierLines > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${estimate.otherTierLines} line'
                  '${estimate.otherTierLines == 1 ? '' : 's'} had no '
                  '${estimate.tierLabel} price in the catalog and '
                  '${estimate.otherTierLines == 1 ? 'was' : 'were'} costed at '
                  'the other tier - worth a look before this goes on a quote.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            if (estimate.isBudgetary)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Budget figure: ${estimate.estimatedLines} line'
                  '${estimate.estimatedLines == 1 ? '' : 's'} priced from the '
                  'base cost for the category instead of a chosen model.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Column captions over a table.
  ///
  /// The rows below are Rows of SizedBoxes, not a Table, so nothing lines a
  /// caption up with its column except this — which means it has to mirror the
  /// row it captions EXACTLY: the same [_Col.gap] in front of each cell, the
  /// same [_Col.width] or [_Col.flex] for the cell itself, and the same
  /// alignment and inset the value in it is drawn with.
  ///
  /// It used to fold the gap into the width and left-align every caption,
  /// which put "Drawn", "Total" and "Extended" a gap-and-a-bit to the left of
  /// the right-aligned figures they name. On the cabling table, where the
  /// cells are narrow and the gaps many, they read as belonging to the column
  /// before.
  ///
  /// The cells then came out right and the captions inside them still did not,
  /// because half the columns are input boxes: a box right-aligns its figure
  /// and holds it 16 pixels off its own border, so "Unit price" sat hard left
  /// over a number hard right, and "Crew" and "Crew hours" the same. Which
  /// cells are boxes is therefore part of the column spec — see [_Col.field].
  ///
  /// Built through a [Builder] so the print skin is read from INSIDE the
  /// captured tree: the cards are built before the [PrintMode] that wraps
  /// them, and a caption that asked from out here would always be told the
  /// page is on screen.
  Widget _headerRow(BuildContext context, List<_Col> columns) {
    return Builder(
      builder: (ctx) {
        final style = Theme.of(ctx).textTheme.labelSmall;
        final printing = PrintMode.of(ctx);
        // EVERY CAPTION THE SAME HEIGHT, sitting on the same bottom edge.
        //
        // Narrow columns wrap their caption — "Unit price" over a 130-pixel
        // column is two lines, "Qty" over a 60-pixel one is not — and a Row
        // centers what it is given, so the tall ones rode 8 pixels higher than
        // the short ones and the whole caption row read as crooked. A fixed
        // box with the text against the bottom of it puts one line and two on
        // the same rule, which is the line the divider under them draws.
        Widget caption(_Col c) => SizedBox(
          height: kHeaderRowHeight,
          child: Padding(
            padding: c.padding(printing),
            child: Align(
              alignment: c.align == TextAlign.right
                  ? Alignment.bottomRight
                  : c.align == TextAlign.center
                  ? Alignment.bottomCenter
                  : Alignment.bottomLeft,
              child: Text(c.text, style: style, textAlign: c.align),
            ),
          ),
        );
        return _gridRow(
          columns,
          [for (final c in columns) caption(c)],
          caption: true,
        );
      },
    );
  }

  /// A quantity cell that can be NUDGED as well as typed in.
  ///
  /// "Make that two" is the commonest edit an estimate gets, and typing it
  /// meant clicking into a box, selecting a digit and replacing it — three
  /// motions for one more display. The box stays: a line that buys eleven is
  /// still typed, not clicked eleven times.
  ///
  /// [value] is what the row currently buys and [onChanged] takes the new
  /// figure, so this works the same against a typed line's own quantity and
  /// against the spares beside a count the diagram owns. Never below zero — a
  /// quote cannot buy minus one of anything.
  static Widget _qtyStepper({
    required Widget field,
    required double value,
    required String what,
    required ValueChanged<double> onChanged,
    VoidCallback? onFewer,
  }) {
    return Row(
      children: [
        _stepButton(
          Icons.remove,
          'One fewer $what',
          value <= 0
              ? null
              : onFewer ?? () => onChanged(value - 1 < 0 ? 0 : value - 1),
        ),
        Expanded(child: field),
        _stepButton(Icons.add, 'One more $what', () => onChanged(value + 1)),
      ],
    );
  }

  /// THE INVISIBLE GRID.
  ///
  /// Lays [cells] out on exactly the geometry [columns] describes — the gap in
  /// front of each cell, then its fixed width or its flex — so a caption row
  /// and the rows under it cannot disagree about where a column is. One cell
  /// per column, in order.
  ///
  /// Every table on this page used to build its rows by hand, repeating the
  /// same widths and `SizedBox(width: 12)` spacers that the caption row
  /// declared separately. That is two descriptions of one table, and they
  /// drifted every time a column was added: a button column declared 12
  /// pixels narrower than the buttons render walks every caption on the row
  /// out of place, and nothing says so until somebody looks hard at a
  /// screenshot. Now there is one description, and the row is built from it.
  /// Every other row on a table, washed.
  ///
  /// THE TABLES ON THIS PAGE ARE TWELVE COLUMNS WIDE and read across: a
  /// quantity on the left, a spares box, a price typed into the middle, an
  /// extended figure on the right. Losing the line halfway is how a figure
  /// gets typed onto the wrong row, and the only thing that was holding the
  /// eye on one was three pixels of padding.
  ///
  /// A NEUTRAL WASH, not a color. The stripe is here to keep a line together,
  /// so it must not look like it MEANS anything — the colored things on this
  /// page (the signal dot on a cable row, the red on an unpriced source) are
  /// saying something, and a row tinted by its vendor would be a third
  /// vocabulary competing with both.
  ///
  /// Painted BEHIND the row rather than around it: a border or a pad would
  /// move every cell off the caption above it, and the captions on these
  /// tables are measured against the rows they head — see
  /// cost_header_alignment_test.dart.
  static Widget _stripe(BuildContext context, int index, Widget child) {
    if (index.isEven) return child;
    return ColoredBox(
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.045),
      child: child,
    );
  }

  static Widget _gridRow(
    List<_Col> columns,
    List<Widget> cells, {
    CrossAxisAlignment align = CrossAxisAlignment.center,

    /// Names the row for the alignment test, which measures a data row
    /// against the caption row above it and has to be able to tell one from
    /// the other. Cheap here, and the invariant is worth being able to check.
    Key? rowKey,

    /// The caption row: its button column is a blank, never a "more" button.
    bool caption = false,
  }) {
    assert(
      cells.length == columns.length,
      'the grid needs one cell per column: ${cells.length} for '
      '${columns.length}',
    );
    if (_phoneCost) return _phoneCard(columns, cells, caption: caption);
    if (_compactCost) {
      // The same cells, fitted to the screen - see [_fitColumns].
      final fitCols = <_Col>[];
      final fitCells = <Widget>[];
      for (int i = 0; i < columns.length; i++) {
        final c = columns[i];
        if (c.text == 'Price from') continue;
        fitCols.add(c.compact());
        fitCells.add(
          _isButtonColumn(c) && !caption
              ? _RowButtonsMenu(child: cells[i])
              : cells[i],
        );
      }
      columns = fitCols;
      cells = fitCells;
    }
    return Row(
      key: rowKey,
      crossAxisAlignment: align,
      children: [
        for (int i = 0; i < columns.length; i++) ...[
          if (columns[i].gap > 0) SizedBox(width: columns[i].gap),
          if (columns[i].flex > 0)
            Expanded(flex: columns[i].flex, child: cells[i])
          else
            SizedBox(width: columns[i].width, child: cells[i]),
        ],
      ],
    );
  }
}

/// One line of a table as a card, for the iPhone - see [_phoneCost].
///
/// The name-like (flex) cells share the top line; every fixed cell goes under
/// them with its caption over it, wrapping onto as many lines as the phone
/// needs. The row's buttons sit behind its "more" button at the end. The
/// caption row itself is not drawn: each figure carries its own.
Widget _phoneCard(
  List<_Col> columns,
  List<Widget> cells, {
  required bool caption,
}) {
  if (caption) return const SizedBox.shrink();
  final top = <Widget>[];
  final figures = <Widget>[];
  Widget? buttons;
  // The line's money, held to the right-hand edge the way the desktop table
  // has it, however the other figures wrap.
  Widget? extended;
  for (int i = 0; i < columns.length; i++) {
    final c = columns[i];
    if (c.text == 'Price from') continue;
    if (_isButtonColumn(c) || (c.text.isEmpty && c.flex == 0)) {
      buttons = _RowButtonsMenu(child: cells[i]);
      continue;
    }
    if (c.flex > 0) {
      top.add(Expanded(flex: c.flex, child: cells[i]));
      continue;
    }
    // CENTRED IN EQUAL SLOTS, caption over figure: each figure was its own
    // width with its caption to whichever side the desktop column had it, and
    // side by side they read as a ragged row.
    final isExtended = c.text == 'Extended';
    final figure =
      SizedBox(
        width: isExtended ? null : double.infinity,
        child: Builder(
          builder: (context) => Column(
            crossAxisAlignment: isExtended
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                c.text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              cells[i],
            ],
          ),
        ),
      );
    if (isExtended) {
      extended = figure;
    } else {
      figures.add(figure);
    }
  }
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (top.isNotEmpty || buttons != null)
          Row(children: [...top, ?buttons]),
        // Two to a line in equal halves, so Qty sits over Total and Spares
        // over Unit price, and the line's money under them on the right.
        for (var i = 0; i < figures.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: figures[i]),
                const SizedBox(width: 12),
                Expanded(
                  child: i + 1 < figures.length
                      ? figures[i + 1]
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        if (extended != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Align(alignment: Alignment.centerRight, child: extended),
          ),
      ],
    ),
  );
}

/// One column of a table caption, mirroring the cell under it.
///
/// See [_CostEstimateViewState._headerRow] for why every one of these has to
/// match the row below by hand.
class _Col {
  /// The blank the row puts in FRONT of this cell — the `SizedBox(width: n)`
  /// between two cells, repeated here so the caption starts where the cell
  /// does.
  final double gap;

  /// The cell's fixed width, or 0 when [flex] carries it instead.
  final double width;

  /// The cell's `Expanded` flex, or 0 when [width] is fixed.
  final int flex;

  /// The least a flex cell gets before the page scrolls sideways.
  final double minWidth;

  final String text;
  final TextAlign align;

  /// How far the value under this caption is held off the cell's edge.
  ///
  /// A plain Text cell paints right at the edge, so nothing. An input box
  /// paints its text [kFieldTextInset] in from its border, and a caption flush
  /// against the cell edge is a caption that far from the thing it names.
  final double inset;

  /// True when the cell stays an input box in the captured estimate. The text
  /// fields print their bare value instead ([LiveTextField]), which sits much
  /// closer to the edge; the job-type picker keeps its box either way.
  final bool keepsBox;

  /// True when the box in this column has a + button beside it — see
  /// [_CostEstimateViewState._qtyStepper]. The button is part of the COLUMN
  /// but not part of the value, so the caption has to clear it as well as the
  /// box's own inset or it sits a stepper-width right of the figure it names.
  final bool stepper;

  /// A caption over a plain cell — a figure, a name, a checkbox.
  const _Col(
    this.text, {
    this.gap = 0,
    this.width = 0,
    this.flex = 0,
    this.align = TextAlign.left,
    this.inset = 0,
    this.minWidth = 0,
  }) : keepsBox = false,
       stepper = false;

  /// A caption over an input box. [numeric] right-aligns it, because that is
  /// where a numeric field puts its figure.
  const _Col.field(
    this.text, {
    this.gap = 0,
    this.width = 0,
    this.flex = 0,
    bool numeric = false,
    this.keepsBox = false,
    this.stepper = false,
    double extraInset = 0,
    this.minWidth = 0,
  }) : align = numeric ? TextAlign.right : TextAlign.left,
       inset = kFieldTextInset + extraInset;

  const _Col._raw({
    required this.text,
    required this.gap,
    required this.width,
    required this.flex,
    required this.align,
    required this.inset,
    required this.minWidth,
    required this.keepsBox,
    required this.stepper,
  });

  /// This column in the compact (iPad / iPhone) layout - see [_compactCost].
  _Col compact() {
    double w = width;
    if (_isButtonColumn(this)) {
      w = kRowIconWidth;
    } else if (text == 'Unit price') {
      w = math.min(width, 108);
    } else if (text == 'Extended') {
      w = math.min(width, 94);
    } else if (text == 'Taxable') {
      w = math.min(width, 64);
    } else if (text == 'Job type') {
      w = math.min(width, 140);
    } else if (text == 'Crew hours' || text == 'Total hours') {
      w = math.min(width, 72);
    }
    return _Col._raw(
      text: text,
      gap: math.min(gap, 8),
      width: w,
      flex: flex,
      align: align,
      inset: inset,
      minWidth: minWidth > 0 ? math.min(minWidth, 80) : 0,
      keepsBox: keepsBox,
      stepper: stepper,
    );
  }

  /// The inset as padding on whichever side the caption is drawn against.
  EdgeInsets padding(bool printing) {
    var gap = inset == 0
        ? 0.0
        : (printing && !keepsBox ? kPrintValueInset : inset);
    // The nudge button keeps its width in the photograph too, so this is the
    // same either way.
    if (stepper) gap += kStepButtonWidth;
    if (gap == 0) return EdgeInsets.zero;
    return align == TextAlign.right
        ? EdgeInsets.only(right: gap)
        : EdgeInsets.only(left: gap);
  }
}

/// A plain-text cell in a column that ALSO holds input boxes.
///
/// Half the columns on this page are a box on one row and a printed value on
/// the next — a device off the diagram prints "×3" where a line typed here has
/// a quantity box, and the same for the name beside it. A bare [Text] paints
/// at the cell's own edge and a box paints [kFieldTextInset] in from it, so
/// those two rows disagreed with each other by 16 pixels and the caption over
/// them could only ever line up with one. This is the [Text] with the box's
/// own inset on it, which lines up all three.
///
/// It follows the box into the capture, where a [LiveTextField] prints its
/// value at [kPrintValueInset] instead — so the photograph is as square as the
/// screen.
/// [child] under a tooltip ONLY WHERE THE TEXT IS CUT OFF.
///
/// A cost table is a fixed grid - the columns have to line up down the page,
/// and a Device column wide enough for "Lectern rack frame with cable cubby"
/// would leave nothing for the money. So the long ones ellipsize, and until
/// now the only way to read one in full was to widen the window.
///
/// MEASURED RATHER THAN ALWAYS ON. A tooltip over every cell in a table of
/// ninety is a page that flickers a black box at the pointer wherever it
/// rests; one over the cells that are actually short of room is the answer to
/// "what does that say". Null [message] leaves the cell alone.
Widget hoverWhenClipped({
  required String text,
  required String? message,
  required TextStyle style,
  required Widget child,
}) {
  if (message == null || message.trim().isEmpty || text.trim().isEmpty) {
    return child;
  }
  return LayoutBuilder(
    builder: (context, box) {
      if (!box.maxWidth.isFinite) return child;
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        maxLines: 1,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: box.maxWidth);
      final clipped = painter.didExceedMaxLines || painter.width > box.maxWidth;
      painter.dispose();
      return clipped ? Tooltip(message: message, child: child) : child;
    },
  );
}

class _CellText extends StatelessWidget {
  final String text;

  /// Right-aligned and inset from the right, the way a numeric field puts its
  /// figure.
  final bool numeric;

  /// True in a column whose boxes have a + beside them — see [_Col.stepper].
  /// The printed row has no buttons of its own, so it has to stand off the
  /// cell edge by the width of the one on the row above.
  final bool stepper;

  const _CellText(
    this.text, {
    this.numeric = false,
    this.stepper = false,
  });

  @override
  Widget build(BuildContext context) {
    final inset =
        (PrintMode.of(context) ? kPrintValueInset : kFieldTextInset) +
        (stepper ? kStepButtonWidth : 0);
    const style = TextStyle(fontSize: 13);
    return Padding(
      padding: numeric
          ? EdgeInsets.only(right: inset)
          : EdgeInsets.only(left: inset),
      child: Text(
        text,
        textAlign: numeric ? TextAlign.right : TextAlign.left,
        overflow: TextOverflow.ellipsis,
        style: style,
      ),
    );
  }
}

/// What one nudge button beside a quantity box takes across a row.
///
/// Deliberately tighter than [kRowIconWidth]: these come in pairs and there
/// are two quantity columns on the equipment table, so the stock row icon
/// would have cost the device and model names 160 pixels between them.
const double kStepButtonWidth = 24.0;

/// The − or + beside a quantity. Null [onPressed] grays it out — which is what
/// − does at zero, since a quote cannot buy minus one of anything.
///
/// Gone from the photographed estimate, like every other control: the column
/// keeps its width, so the number under the caption stays where it was.
Widget _stepButton(IconData icon, String tooltip, VoidCallback? onPressed) {
  return Builder(
    builder: (context) {
      if (PrintMode.of(context)) {
        return const SizedBox(width: kStepButtonWidth, height: 34);
      }
      return SizedBox(
        width: kStepButtonWidth,
        child: IconButton(
          icon: Icon(icon, size: 16),
          onPressed: onPressed,
          tooltip: tooltip,
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(
            width: kStepButtonWidth,
            height: 32,
          ),
        ),
      );
    },
  );
}

/// How tall a caption cell is, whether its text takes one line or two.
///
/// Two lines of [TextTheme.labelSmall] plus the space a single line would have
/// been given anyway — measured, like [kFieldTextInset], because the caption
/// row is laid out by hand and something has to say what "the same height"
/// means. See `test/cost_header_alignment_test.dart`.
const double kHeaderRowHeight = 32.0;

/// How far a dense outlined text field holds its text off its own border.
/// Measured rather than assumed — see `test/cost_header_alignment_test.dart`,
/// which fails if the framework's padding ever changes underneath this.
const double kFieldTextInset = 16.0;

/// The same, for a [LiveTextField] printing its value instead of its box.
const double kPrintValueInset = 2.0;

// ---------------------------------------------------------------------------
//  CARD HEADINGS
// ---------------------------------------------------------------------------

/// The heading of one card on the estimate: what the card is, a sentence
/// saying what belongs on it, and the buttons that add to it.
///
/// A [Wrap] rather than a Row with a Spacer in it, because a Row of that shape
/// is a Row that overflows. The sentence takes whatever width it wants and the
/// buttons are three or four wide, so on anything narrower than a maximized
/// window — a laptop, or a maximized window with the side panes open — the
/// buttons were painted past the edge of the card under a yellow-and-black
/// bar, and the last one could not be clicked at all.
///
/// Wrapping puts the buttons on a line of their own instead. That is also a
/// layout the screenshot can carry: the estimate is captured as a picture of
/// this page, so nothing here may depend on the window being wide.
/// Renames the fixed words on the estimate PDF - section headings, the
/// labels over the project and date, the totals. Blank keeps the default.
class _PdfWordingDialog extends StatefulWidget {
  const _PdfWordingDialog();

  @override
  State<_PdfWordingDialog> createState() => _PdfWordingDialogState();
}

class _PdfWordingDialogState extends State<_PdfWordingDialog> {
  /// Bumped by Reset so the boxes re-read the defaults.
  int _revision = 0;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final settings = provider.avCost;
    final theme = Theme.of(context);
    final size = MediaQuery.sizeOf(context);
    return AlertDialog(
      title: const DialogTitle(Text('PDF wording')),
      content: SizedBox(
        width: math.min(620, size.width - 120),
        height: math.min(640, size.height - 220),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'What the estimate PDF says for each of these. Leave a box '
              'blank to keep the word shown in it. The title and subtitle '
              'are on the Cost tab itself.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(
                // Room on the right for the scrollbar, clear of the boxes.
                padding: const EdgeInsets.only(right: 16),
                children: [
                  for (final entry in kEstimatePdfWords.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: LiveTextField(
                        key: ValueKey('pdf_word_${entry.key}_$_revision'),
                        fieldId: 'pdf_word_${entry.key}_$_revision',
                        initial: settings.pdfWords[entry.key] ?? '',
                        label: entry.value,
                        hint: entry.value,
                        clearable: true,
                        onChanged: (v) =>
                            provider.setAvCostPdfWord(entry.key, v),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('pdf_wording_reset'),
          onPressed: settings.pdfWords.isEmpty
              ? null
              : () {
                  provider.resetAvCostPdfWords();
                  setState(() => _revision++);
                },
          child: const Text('Reset all'),
        ),
      ],
    );
  }
}

class _CardHeading extends StatelessWidget {
  final String title;

  /// The line under the title, in the muted style every card uses for it.
  /// Shrinks and ellipsizes before anything else does — it is the one part of
  /// a heading that can be read from the section below it.
  final String? subtitle;

  /// Null uses the card style; the estimate's own heading passes titleLarge.
  final TextStyle? titleStyle;

  /// Laid out in one group so they wrap together rather than one at a time.
  final List<Widget> actions;

  const _CardHeading({
    required this.title,
    this.subtitle,
    this.titleStyle,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heading = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        // Flexible, not a bare Text: the title shares a row with the buttons
        // now, and a card narrow enough to squeeze it has to ellipsize the
        // words rather than overflow the card.
        Flexible(
          child: Text(
            title,
            overflow: TextOverflow.ellipsis,
            style: titleStyle ?? theme.textTheme.titleSmall,
          ),
        ),
        // Not on the image. Every one of these says what the section is
        // for - "counted off the signal flow diagram", "each a percentage
        // of the subtotal before tax" - which is help for somebody filling
        // the estimate in and clutter on the copy that gets sent out.
        if (!PrintMode.of(context) &&
            subtitle != null &&
            subtitle!.isNotEmpty) ...[
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              subtitle!,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: mutedInk(context, theme),
              ),
            ),
          ),
        ],
      ],
    );
    if (actions.isEmpty) return heading;

    // iPhone: the heading on its own line and the buttons under it, compact,
    // rather than a column of them down the right with the words squeezed to
    // the left.
    if (isPhone(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          heading,
          const SizedBox(height: 6),
          Theme(
            data: theme.copyWith(visualDensity: VisualDensity.compact),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: actions,
            ),
          ),
        ],
      );
    }

    // A ROW, NOT A WRAP. Wrapping put the buttons where the eye does not look
    // for them: the subtitle is a whole sentence and takes what it is given,
    // so the heading filled the line on its own and every Add button dropped
    // to a second run — hard against the LEFT edge of the card, under the
    // words, in a different place on each card depending on how long its
    // sentence was. The Add buttons on this page are all one gesture ("put
    // another line on this section"), and they belong in one place: the far
    // right of the card they belong to, the way the rack hardware card has
    // always had them.
    //
    // The buttons are measured first and keep their natural width; the
    // heading takes what is left and ellipsizes into it, so a narrow window
    // costs the sentence rather than pushing a button off the card. The
    // actions stay a Wrap of their own so a card carrying three of them still
    // has somewhere to put the third.
    return LayoutBuilder(
      builder: (context, box) {
        // A Row hands its non-flexible children an UNBOUNDED main axis, so the
        // buttons would measure at their full single-line width and run off
        // the card rather than wrapping. The cap is what makes them wrap, and
        // it leaves a strip for the heading rather than taking a fixed share:
        // buttons that fit stay on one line the way they always have, and only
        // a card too narrow for them starts a second run.
        final cap = box.maxWidth.isFinite
            ? (box.maxWidth - 140).clamp(0.0, double.infinity)
            : double.infinity;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: heading),
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: cap),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 6,
                children: actions,
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
//  JOB TYPE PICKER
// ---------------------------------------------------------------------------

/// The job-type cell on a labor row.
///
/// No longer a [DropdownButtonFormField]. A dense dropdown clamps its closed
/// button to the height of one line and clips what does not fit, so any rate
/// named more than a few characters wrapped inside the box and had its second
/// line sliced through the middle — which is what the cell looked broken
/// doing. A published billing schedule is also far too long to find anything
/// in by scrolling a menu, so this opens a searchable list instead and shows
/// one ellipsized line when it is closed.
///
/// The hourly figure is deliberately not repeated here: the Rate/hr box two
/// columns over already shows what this line costs at, and the name needs
/// every pixel of a 182-wide cell.
class _JobTypeField extends StatelessWidget {
  final LaborRateBook book;

  /// The selected [LaborRate.id]; '' when the line carries its own rate.
  final String rateId;
  final String currency;

  /// Called with the chosen id, or '' when the job type is cleared. Not called
  /// at all when the picker is dismissed.
  final ValueChanged<String> onChanged;

  const _JobTypeField({
    required this.book,
    required this.rateId,
    required this.currency,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rate = book.byId(rateId);
    // The cell is 182 wide and a published job title is not; the full name,
    // its shorthand and the rate live on the tooltip so the row can still be
    // identified without opening the picker.
    final tip = rate == null
        ? 'No job type picked'
        : [
            if (rate.initialism.isNotEmpty) '${rate.initialism} - ${rate.name}'
            else rate.name,
            rate.isSet
                ? '${formatMoney(rate.hourlyRate, currency)}/hr'
                : 'no rate set',
            if (rate.notes.isNotEmpty) rate.notes,
          ].join('\n');
    return Tooltip(
      message: tip,
      waitDuration: const Duration(milliseconds: 500),
      child: InkWell(
      onTap: () async {
        final picked = await _pickJobType(context, book, currency, rateId);
        if (picked != null) onChanged(picked);
      },
      child: InputDecorator(
        decoration: const InputDecoration(
          isDense: true,
          border: OutlineInputBorder(),
          contentPadding: EdgeInsets.fromLTRB(8, 9, 4, 9),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                rate?.name ?? (rateId.isEmpty ? 'Pick a job type' : rateId),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  // An id with no rate behind it means the card no longer has
                  // that job type — worth seeing rather than showing blank.
                  color: rate == null
                      ? (rateId.isEmpty
                            ? theme.hintColor
                            : theme.colorScheme.error)
                      : null,
                ),
              ),
            ),
            Icon(Icons.arrow_drop_down, size: 20, color: theme.hintColor),
          ],
        ),
      ),
      ),
    );
  }
}

/// Picks a job type off the rate card. Returns the chosen id, '' to clear it,
/// or null when the dialog is dismissed.
Future<String?> _pickJobType(
  BuildContext context,
  LaborRateBook book,
  String currency,
  String current,
) {
  final search = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final theme = Theme.of(ctx);
        // Name, notes and shorthand all match — see [LaborRate.matches]. The
        // shorthand is the one that matters in practice: "tss" and "tssIII"
        // are what people type for a Technology Support Specialist III.
        final needle = search.text;
        final matches = [
          for (final r in book.rates)
            if (r.matches(needle)) r,
        ];
        return AlertDialog(
          title: const Text('Job type'),
          content: SizedBox(
            width: 620,
            height: 500,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'The rate this crew is billed at. Rates live on the shared '
                  'card, so changing one re-costs every room that uses it. '
                  'Open "Labor rates" to edit them.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: search,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Search the rate card',
                    hintText: 'name, class number, or shorthand - "tss", '
                        '"tssIII", "electrician"',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    isDense: true,
                    border: const OutlineInputBorder(),
                    suffixIcon: ClearFieldButton(
                      controller: search,
                      onCleared: () => setLocal(() {}),
                    ),
                  ),
                  onChanged: (_) => setLocal(() {}),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: matches.isEmpty
                      ? Center(
                          child: Text(
                            'No job type on the card matches.',
                            style: theme.textTheme.bodySmall,
                          ),
                        )
                      : ListView.builder(
                          itemCount: matches.length,
                          itemBuilder: (ctx, i) {
                            final r = matches[i];
                            final short = r.initialism;
                            return ListTile(
                              dense: true,
                              selected: r.id == current,
                              // The shorthand is shown, not just matched: a
                              // card of sixty-odd published job titles is
                              // read by people who know them as TSS III and
                              // ITC, and seeing the letters is what tells you
                              // they are the ones to type.
                              leading: short.isEmpty
                                  ? null
                                  : SizedBox(
                                      width: 62,
                                      child: Text(
                                        short,
                                        textAlign: TextAlign.right,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: theme.colorScheme.primary,
                                        ),
                                      ),
                                    ),
                              title: Text(
                                r.name,
                                style: const TextStyle(fontSize: 13),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: r.notes.isEmpty
                                  ? null
                                  : Text(
                                      r.notes,
                                      style: const TextStyle(fontSize: 11),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                              trailing: Text(
                                r.isSet
                                    ? '${formatMoney(r.hourlyRate, currency)}'
                                          '/hr'
                                    : 'no rate',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: r.isSet
                                      ? null
                                      : theme.colorScheme.error,
                                ),
                              ),
                              onTap: () => Navigator.of(ctx).pop(r.id),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            // A line with no job type still costs, off the rate typed on the
            // row itself — that is how a one-off subcontract gets recorded.
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(''),
              child: const Text('No job type'),
            ),
          ],
        );
      },
    ),
  );
}

/// What a row IS, for the hover on a cell that could not show it all.
///
/// The device and the model together, because neither answers "what is that"
/// on its own: a row called "Projector 1" means nothing without the product
/// beside it, and a row that only shows "PowerLite L630U" does not say which
/// of the three in the room it is.
String _rowIdentity(CostLine line) => [
  if (line.description.trim().isNotEmpty) line.description.trim(),
  if (line.model.trim().isNotEmpty) line.model.trim(),
].join('\n');

/// A row's maker, model and part number on one line - 'Chief XTM1U' or
/// 'Extron SF 228T Plus · 60-1862-03'. A model that only repeats the row's
/// name, or a part number the model already says, is left off.
String partIdentity({
  String manufacturer = '',
  String model = '',
  String partNumber = '',
  String description = '',
}) {
  final maker = manufacturer.trim();
  final m = model.trim();
  final part = partNumber.trim();
  final named =
      m.isNotEmpty && m.toLowerCase() != description.trim().toLowerCase();
  final head = [if (maker.isNotEmpty) maker, if (named) m].join(' ');
  final showPart = part.isNotEmpty &&
      part.toLowerCase() != m.toLowerCase() &&
      !head.toLowerCase().contains(part.toLowerCase());
  return [if (head.isNotEmpty) head, if (showPart) part].join(' · ');
}

/// Everything a row is, one per line, for the hover.
String _partHover(CostLine line) => [
  if (line.description.trim().isNotEmpty) line.description.trim(),
  if (line.manufacturer.trim().isNotEmpty)
    'Manufacturer: ${line.manufacturer.trim()}',
  if (line.model.trim().isNotEmpty) 'Model: ${line.model.trim()}',
  if (line.partNumber.trim().isNotEmpty)
    'Part number: ${line.partNumber.trim()}',
].join('\n');

/// The Model column's cell - the quiet half of a row's identity.
class _ModelCell extends StatelessWidget {
  final String text;

  /// [text] split for a narrow column: the maker, then model and part number.
  final String maker;
  final String rest;
  final String? hover;
  final Color color;

  const _ModelCell({
    required this.text,
    this.maker = '',
    this.rest = '',
    required this.hover,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: 12, color: color);
    final oneLine = hoverWhenClipped(
      text: text,
      message: hover,
      style: style,
      child: Text(text, overflow: TextOverflow.ellipsis, style: style),
    );
    if (maker.isEmpty || rest.isEmpty) return oneLine;
    return LayoutBuilder(
      builder: (context, box) {
        if (!box.maxWidth.isFinite) return oneLine;
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: box.maxWidth);
        final fits = !painter.didExceedMaxLines;
        painter.dispose();
        if (fits) return oneLine;
        // Too narrow for one line: two, each wrapping rather than cut short.
        final lines = Column(
          key: const ValueKey('model_cell_two_lines'),
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(maker, style: style),
            Text(rest, style: style),
          ],
        );
        return hover == null ? lines : Tooltip(message: hover!, child: lines);
      },
    );
  }
}

/// The three places an added piece of equipment can go.
class _PlacementChoice extends StatelessWidget {
  final EquipmentPlacement value;
  final bool canDraw;
  final bool estimateRoom;
  final ValueChanged<EquipmentPlacement> onChanged;

  const _PlacementChoice({
    required this.value,
    required this.canDraw,
    required this.estimateRoom,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final shown = canDraw ? value : EquipmentPlacement.estimateOnly;
    Widget option(EquipmentPlacement v, String title, String subtitle) =>
        RadioListTile<EquipmentPlacement>(
          key: ValueKey('placement_${v.name}'),
          value: v,
          dense: true,
          visualDensity: VisualDensity.compact,
          contentPadding: EdgeInsets.zero,
          enabled: canDraw || v == EquipmentPlacement.estimateOnly,
          title: Text(title, style: const TextStyle(fontSize: 13)),
          subtitle: Text(subtitle, style: const TextStyle(fontSize: 11)),
        );
    return RadioGroup<EquipmentPlacement>(
      groupValue: shown,
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
      child: Column(
        children: [
          option(
            EquipmentPlacement.flowAndConfig,
            'AV flow and room config',
            estimateRoom
                ? 'Drawn now. Its control block gets built when the room is '
                      'converted to a programmed room'
                : 'Drawn, with a control block if the processor drives it',
          ),
          option(
            EquipmentPlacement.flowOnly,
            'AV flow only',
            'Drawn, but never part of the room config',
          ),
          option(
            EquipmentPlacement.estimateOnly,
            'Estimate only',
            'Priced here and not drawn',
          ),
        ],
      ),
    );
  }
}

/// The job name for the estimate PDF, or '' when this room is not on the open
/// project.
String estimateProjectName(AppStateProvider provider) =>
    provider.openProjectRoom == null ? '' : provider.projectDisplayName;

/// Building, room number and the convert button, for an estimate-only room -
/// which has no Wizard tab to set them on.
class _EstimateRoomBar extends StatelessWidget {
  const _EstimateRoomBar();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final setup = provider.roomConfig['SYSTEM_SETUP'];
    if (setup is! Map) return const SizedBox.shrink();

    // One entry per code, as the Wizard lists them.
    final byCode = <String, String>{};
    provider.buildings.forEach((name, code) {
      if (!byCode.containsKey(code) || name.length > byCode[code]!.length) {
        byCode[code] = name;
      }
    });
    final options = [
      for (final e in byCode.entries) '${e.value} (${e.key})',
    ];
    final current = (setup['gve_bldg'] ?? '').toString();
    final initial = provider.buildings.containsKey(current)
        ? '$current (${provider.buildings[current]})'
        : byCode.containsKey(current)
            ? '${byCode[current]} ($current)'
            : current;

    return Wrap(
      spacing: 12,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: 340,
          child: Autocomplete<String>(
            key: ValueKey('estimate_building_${provider.configRevision}'),
            initialValue: TextEditingValue(text: initial),
            optionsBuilder: (value) =>
                value.text.isEmpty ? options : searchFilter(options, value.text),
            onSelected: (selection) {
              final match =
                  RegExp(r'^(.*)\s\(([^()]*)\)$').firstMatch(selection);
              setup['gve_bldg'] = match != null ? match.group(2) : selection;
              provider.updateFullRoomName();
            },
            fieldViewBuilder: (context, controller, focus, _) => TextField(
              controller: controller,
              focusNode: focus,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                labelText: 'Building',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.search, size: 18),
                suffixIcon: ClearFieldButton(
                  controller: controller,
                  onCleared: () {
                    setup['gve_bldg'] = '';
                    provider.updateFullRoomName();
                  },
                ),
              ),
              onChanged: (value) {
                setup['gve_bldg'] = value;
                provider.updateFullRoomName();
              },
            ),
          ),
        ),
        SizedBox(
          width: 140,
          child: LiveTextField(
            key: ValueKey('estimate_room_${provider.configRevision}'),
            fieldId: 'estimate_room_number',
            initial: (setup['gve_room'] ?? '').toString(),
            label: 'Room number',
            onChanged: (value) {
              setup['gve_room'] = value;
              provider.updateFullRoomName();
            },
          ),
        ),
        const ConvertToProgrammedRoomButton(),
      ],
    );
  }
}

/// A row's cluster of buttons folded into one, for the compact layout - see
/// [_compactCost]. Pressing it shows the same buttons, so every one of them
/// still does exactly what it does on the desktop.
class _RowButtonsMenu extends StatelessWidget {
  final Widget child;

  const _RowButtonsMenu({required this.child});

  @override
  Widget build(BuildContext context) {
    // A row with nothing in its button slots keeps the blank.
    final c = child;
    if (c is SizedBox && c.child == null) return child;
    return Align(
      alignment: Alignment.centerRight,
      child: MenuAnchor(
        menuChildren: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: child,
          ),
        ],
        builder: (context, controller, _) => IconButton(
          tooltip: 'More for this line',
          icon: const Icon(Icons.more_horiz),
          onPressed: () =>
              controller.isOpen ? controller.close() : controller.open(),
        ),
      ),
    );
  }
}

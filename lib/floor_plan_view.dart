import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import 'collapsible_bar.dart';
import 'form_factor.dart' show isMobileDevice, isPhone;
import 'file_dialogs.dart';
import 'app_paths.dart' show userDataDirOrNull;
import 'app_snack.dart';
import 'app_state.dart';
import 'team/team_clipboard_image.dart';
import 'av_device_library.dart' show AvDeviceTemplate;
import 'av_flow_model.dart';
import 'av_flow_overview.dart'
    show
        AvMagnifierLens,
        AvZoomBar,
        autoLensZoom,
        kLensSizes,
        setZoomAboutCenter,
        snapshotDrawing,
        zoomAboutCenter;
import 'av_flow_report.dart';
import 'av_flow_view.dart' show drawRoomFromConfig;
import 'av_port_editor.dart' show avRowIcon;
import 'cable_colors_dialog.dart';
import 'cabling_schematic.dart';
import 'color_wheel_picker.dart';
import 'diagram_capture.dart';
import 'export_tools.dart';
import 'layout_tools.dart'
    show pushOutOfRects, rightAngleTurn, snapToRightAngle;
import 'live_text_field.dart';
import 'movable_dialog.dart';
import 'number_dial.dart';
import 'keyboard_shortcuts.dart';
import 'placed_devices.dart';
import 'plan_annotations.dart';
import 'projection_calc.dart';
import 'projection_calculator_dialog.dart';
import 'report_pdf_preview.dart';
import 'report_tools.dart';
import 'run_painting.dart';
import 'room_locations.dart';
import 'room_locations_view.dart';
import 'screenshot_tools.dart';
import 'side_pane.dart';
import 'view_zoom.dart';
import 'xlsx_writer.dart';

/// ============================================================================
///  FLOOR PLAN TAB
/// ============================================================================
///  The room seen from above, with the drawing set's cross-references on it.
///
///  Three things live here that have nowhere else to go:
///
///    1. WHERE THINGS ARE. The room's locations get dragged onto the plan, so
///       "front floor box" stops being a phrase and becomes a spot somebody
///       can point at. Every device and jack field naming that location is
///       then placed by implication, which is the only way this stays worth
///       maintaining — nobody drags forty boxes onto a plan.
///
///    2. THE CALL-OUTS. A numbered marker that says "the rack shown here is
///       Rack 1, described on the Racks tab of the workbook". A drawing set is
///       read by cross-reference and the plan is where the references start.
///       The app resolves the target's NAME itself, so renaming a rack cannot
///       leave the plan pointing at a name that no longer exists.
///
///    3. THE COUNTS. Runs and jacks per location, across the top, live. This
///       is the number somebody orders back boxes and conduit against, and
///       having it on the same page as the plan is what makes it get checked.
///
///  The plan image is a file beside the config — see
///  [AppStateProvider.importFloorPlanImage]. A room folder is the unit that
///  gets zipped and mailed, so the plan travels with it rather than being
///  embedded in a sidecar that is otherwise hand-readable.
/// ============================================================================

/// The sheets worth putting on paper.
///
/// A sheet used to need an image: without one it rendered as the message
/// saying so, and a picture of that message illustrates nothing. A sheet with
/// no image is now blank paper you can lay the room out on, so the test is
/// whether anything has been PLACED on it — a marker, an annotation — rather
/// than whether a drawing sits behind it.
///
/// A sheet somebody named and then did nothing with is still skipped, which is
/// the half of the old rule that was always right.
List<FloorPlan> sheetsWorthDrawing(AppStateProvider provider) => provider
    .avFloorPlans
    .where((s) =>
        s.hasImage ||
        s.markers.isNotEmpty ||
        s.annotations.isNotEmpty ||
        s.devices.isNotEmpty)
    .toList();

/// Paper colors offered before the wheel. Papers, not paints: a sheet is
/// something drawn on, and a saturated one makes every marker on it harder to
/// read rather than easier.
/// The colors a sheet can be painted, dark first.
///
/// Every one of them is DECISIVELY dark or decisively light — nothing in the
/// middle. The ink a sheet prints in is chosen from the paper (see
/// [FloorPlan.paperIsDark]), so a mid-gray is the one paper where neither the
/// light ink nor the dark ink has a contrast ratio worth having: the old slate
/// and gray entries were exactly that, and a name plate on them was a plate
/// somebody had to lean in to read. Each of these clears 4.5:1 against the ink
/// it gets, which is the WCAG figure for body text — see the paper test.
const List<Color> kPaperSwatches = [
  Color(0xFF000000), // black — the default
  Color(0xFF10141A), // near-black
  Color(0xFF13202B), // dark slate
  Color(0xFF1B1B2E), // dark navy
  Color(0xFF12251A), // dark green
  Color(0xFF2B2B2B), // charcoal
  Color(0xFFFFFFFF), // white
  Color(0xFFF3F3F3), // near-white
  Color(0xFFE3E5E8), // cool white
  Color(0xFFF6F1E7), // buff
  Color(0xFFE8F0E8), // pale green
  Color(0xFFE7EEF6), // pale blue
];

/// How far out the floor plan zooms: 2%, so a large sheet fits whole.
const double kPlanMinScale = 0.02;

/// How far in it zooms.
const double kPlanMaxScale = 4.0;

class FloorPlanView extends StatefulWidget {
  const FloorPlanView({super.key});

  /// Where Ctrl+V and Paste image get a picture from. Tests stand in for
  /// the Windows clipboard here.
  static bool Function() clipboardHasPicture = () => ClipboardImage.hasPicture;
  static Future<List<ClipboardPicture>> Function() readClipboard =
      ClipboardImage.read;

  @override
  State<FloorPlanView> createState() => _FloorPlanViewState();
}

class _FloorPlanViewState extends State<FloorPlanView> {
  final GlobalKey _planKey = GlobalKey();
  final GlobalKey _viewportKey = GlobalKey();
  final TransformationController _transform = TransformationController();

  /// What a click on the plan drops. Off by default: the common visit is to
  /// look at the plan, not to edit it, and a page where every stray click
  /// leaves a marker behind is a page people stop clicking on.
  _PlanTool _tool = _PlanTool.none;

  /// What the notation tool draws, and in what. Sticky between shapes: a
  /// drawing gets marked up in bursts of the same color.
  PlanShape _shape = PlanShape.arrow;
  int _noteColor = kPlanAnnotationColors.first;
  double _noteStroke = 3;

  /// The shape being dragged out right now, and the one under the cursor.
  PlanAnnotation? _draft;
  String _selectedNoteId = '';
  AnnotationGrip _grip = AnnotationGrip.none;

  /// Holds the keyboard for the drawing area, so Delete removes the selected
  /// shape. Focus is taken when something is picked up rather than on build,
  /// so a text field elsewhere on the page never loses the caret to it.
  final FocusNode _planFocus = FocusNode(debugLabel: 'floor plan notation');

  /// The decoded plan image, and the file it came from.
  ImageProvider? _image;
  String _imagePath = '';
  Size _imageSize = const Size(1200, 900);

  String? _selectedCalloutId;

  /// The location marker clicked, so Delete takes it off this sheet.
  String _selectedLocationId = '';

  /// The run being worked on, by bundle id, or '' when none is.
  ///
  /// A run is picked up by clicking its line. While one is held the sheet
  /// grows a bar for its cable count and shows the handles that steer it, and
  /// nothing else on the drawing changes — a selection is a thing to edit, not
  /// a mark on the paper, so it is cleared before the sheet is exported.
  String _selectedRunId = '';

  /// Which cable runs are drawn over the plan: [_kLayerOff], [_kLayerAll], or
  /// one cable type on its own.
  ///
  /// One type at a time is how a cabling set is actually issued — the network
  /// contractor gets the network sheet and the AV contractor gets theirs — and
  /// a plan with every run on it at once is a plan nobody can trace a single
  /// pull from.
  String _cableLayer = _kLayerAll;

  /// True while the sheet is being drawn the way it should PRINT — light
  /// theme, no color. Held for the one frame a black-and-white export
  /// captures, then put back; see [printSkin] and [_exportPng].
  bool _printMode = false;

  /// True while an export without the cones and angles is being drawn.
  bool _hideCones = false;

  /// Toolbar groups folded to their names. Kept while the app runs, so a
  /// tab switch does not undo them.
  static final Set<String> _collapsedGroups = {};

  /// The whole toolbar, exports included, folded away.
  static bool get _toolbarCollapsed => BarFolds.isFolded('plan_toolbar');

  /// Every bar on the page, for Collapse all and Expand all.
  static const _foldIds = [
    'plan_toolbar', 'plan_sheets', 'plan_off_sheet', 'plan_cable_runs',
    'plan_run', 'plan_device', 'plan_notation', 'plan_locations',
  ];

  /// The Viewing angles switch: cones and angles off on screen. An export
  /// still draws them or not as its menu says.
  bool _conesOff = false;

  /// How far the key has been dragged since the pointer went down, or null
  /// while nobody is dragging it. Live, so the panel follows the cursor
  /// without a provider write (and an undo entry) per frame.
  Offset? _keyDrag;

  /// The bend being dragged: which run, which of its bends, and how far it has
  /// come since the pointer went down.
  ///
  /// Held here rather than written to the provider per pointer event, which is
  /// what made steering a run on the plan feel like dragging through treacle:
  /// every move notified every listener, re-routed every run on the sheet and
  /// re-laid out every caption. Now the drag is local and cheap, and the write
  /// — with its undo entry — happens once, on release.
  String _bendRunId = '';
  int _bendIndex = -1;
  Offset _bendDelta = Offset.zero;

  /// The caption being dragged, by [_PlanRun.edgeKey], and how far it has come
  /// since the pointer went down. Held here for the same reason [_keyDrag] is:
  /// the label follows the cursor without a write, and the write happens once
  /// on release so one drag is one undo.
  String _labelDragKey = '';
  Offset _labelDrag = Offset.zero;

  /// The marker being dragged, and how far it has come.
  ///
  /// Held locally for the same reason the caption and bend drags are. This one
  /// used to write to the provider on EVERY pointer event, and a provider
  /// write notifies every listener in the app — so dragging a place across a
  /// sheet rebuilt this tab, and everything else watching, sixty times a
  /// second. Measured at 45 rebuilds over 60 drag frames.
  String _markerDragId = '';
  Offset _markerDrag = Offset.zero;

  /// The callout being dragged, on exactly the terms above. This one was the
  /// last marker on the sheet still writing to the provider per pointer
  /// event — and with `recordUndo: false`, so a callout dragged clear across
  /// the drawing left nothing to undo either.
  String _calloutDragId = '';
  Offset _calloutDrag = Offset.zero;

  /// The device the next click on the sheet places, while [_tool] is
  /// [_PlanTool.device].
  RoomDeviceChoice? _pendingDevice;

  /// The placed device being worked on, or ''.
  String _selectedDeviceId = '';

  /// The device being dragged, on the same terms as the markers above.
  String _deviceDragId = '';

  /// The first end of the line being drawn to set the scale, and where the
  /// pointer is while the other end is being found.
  Offset? _scaleStart;
  Offset? _scaleHover;

  /// True once the second end of a measurement is down; it stays drawn
  /// until the next click starts another.
  bool _measureDone = false;

  /// Readable from: the screen or display being checked, and the seat
  /// clicked on the plan or the distance typed in feet.
  String _viewerFor = '';
  Offset? _viewerSpot;
  double _viewerTypedFt = 0;
  final TextEditingController _viewerField = TextEditingController();

  /// What is on the image being checked; kept for the session.
  static ReadingContent _readingContent = ReadingContent.slides;

  /// A device mid-edit, drawn in place of the stored one so a slider moves
  /// the cone live. Written to the provider once, when the edit ends.
  PlanDevice? _devicePreview;

  /// [plan]'s devices with any edit in progress shown, and every projector
  /// on Auto from screen thrown at its screen.
  List<PlanDevice> _shownDevices(FloorPlan plan) {
    final preview = _devicePreview;
    // Its screen or projector follows live, as it will once saved.
    final linked = preview == null
        ? plan.devices
        : withProjectionLinked(plan.devices, preview);
    final provider = context.read<AppStateProvider>();
    // Screens, displays and projectors reach by the math, never by hand.
    final devices = [
      for (final d in linked)
        if (derivedReach(
          d,
          linked,
          pixelsPerFoot: plan.pixelsPerFoot,
          roomThrowFt: provider.avThrowDistanceFt,
        )
            case final r?)
          d.copyWith(range: r)
        else
          d,
    ];
    if (!devices.any((d) => d.shape == 'projector' && d.autoThrow)) {
      return devices;
    }
    return [
      for (final d in devices)
        if (d.shape == 'projector' && d.autoThrow)
          if (_fitted(provider, devices, d) case final f?)
            d.copyWith(fov: f.fov, range: f.range)
          else
            d
        else
          d,
    ];
  }

  /// [projector]'s beam to its paired screen, inside its lens's zoom; null
  /// with no screen to throw at.
  FittedThrow? _fitted(
    AppStateProvider provider,
    List<PlanDevice> devices,
    PlanDevice projector,
  ) {
    final screen = projectionPartner(devices, projector);
    if (screen == null || screen.shape != 'screen') return null;
    final lens = _projectorSpecs(provider, projector)
        .where((s) => s.hasThrow)
        .firstOrNull;
    return fittedThrow(
      projector,
      screen,
      throwMin: lens?.throwMin ?? 0,
      throwMax: lens?.throwMax ?? 0,
    );
  }

  void _previewDevice(PlanDevice device) {
    setState(() => _devicePreview = device);
    _dragTick.value++;
  }

  /// Saves the edit in progress as one undo entry.
  void _commitPreview(AppStateProvider provider, FloorPlan plan, String what) {
    final preview = _devicePreview;
    setState(() => _devicePreview = null);
    if (preview != null) {
      provider.updateAvPlanDevice(plan.id, preview, what: what);
    }
  }
  Offset _deviceDrag = Offset.zero;

  final ValueNotifier<int> _dragTick = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onPasteKey);
    registerDiagramCanvas(AppTab.floorPlan, _planKey);
    // How the rest of the app gets at the OTHER sheets. One canvas key only
    // ever yields the sheet on screen, and every export in the app wants the
    // whole set — see [capturePlanSheets].
    registerPlanSheetCapture(_captureSheets);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = context.read<AppStateProvider>();
      // The room's devices from its config, as the AV Flow tab draws them,
      // so they can be placed here with no estimate and no visit there.
      drawRoomFromConfig(provider);
      _syncImage(provider);
    });
  }

  // --- zoom bar and magnifier ------------------------------------------------
  //  The AV Flow tab's, over this sheet's corner: the same buttons, the same
  //  lens, so a plan zoomed out to see the whole floor can be read without
  //  zooming back in. See av_flow_overview.dart for both widgets.

  /// Zooms out until the whole sheet is on screen.
  void _fitPlan() {
    final fitted = fitToViewport(
      controller: _transform,
      contentKey: _planKey,
      viewportKey: _viewportKey,
      minScale: kPlanMinScale,
    );
    if (!fitted) _snack('The plan is still drawing - try again.');
  }

  /// Zoom by [factor] about the middle of the view.
  void _zoomPlanBy(double factor) {
    final viewport = renderedSize(_viewportKey);
    if (viewport == null) return;
    zoomAboutCenter(_transform, viewport, factor,
        minScale: kPlanMinScale, maxScale: kPlanMaxScale);
  }

  /// 100%, about the middle of the view.
  void _planActualSize() {
    final viewport = renderedSize(_viewportKey);
    if (viewport == null) return;
    setZoomAboutCenter(_transform, viewport, 1.0);
  }

  /// The magnifier, the lens's zoom (null follows the page) and its size.
  bool _magnifier = false;
  double? _lensZoom;
  int _lensSize = 1;

  /// Where the lens is, in the viewport; null with the pointer off the sheet.
  final ValueNotifier<Offset?> _lensAt = ValueNotifier(null);

  /// The lens's picture of the sheet, and what it was taken of.
  ({ui.Image image, double ratio})? _snapshot;
  Object? _snapshotOf;
  bool _snapping = false;

  void _setMagnifier(bool on) {
    setState(() => _magnifier = on);
    if (!on) {
      _lensAt.value = null;
      _snapshot?.image.dispose();
      _snapshot = null;
      _snapshotOf = null;
    }
  }

  /// A new picture for the lens when the sheet has changed since the last
  /// one - [of] says what it shows. After the frame, so it is of the page.
  void _refreshSnapshot(Object of, {int attempt = 0}) {
    if (!_magnifier || _snapping || of == _snapshotOf) return;
    _snapping = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      ({ui.Image image, double ratio})? shot;
      try {
        if (mounted) shot = await snapshotDrawing(_planKey);
      } finally {
        _snapping = false;
      }
      if (!mounted) {
        shot?.image.dispose();
        return;
      }
      if (shot == null) {
        // Not painted yet - try again shortly, a few times.
        if (attempt < 8) {
          Future<void>.delayed(const Duration(milliseconds: 250), () {
            if (mounted) _refreshSnapshot(of, attempt: attempt + 1);
          });
        }
        return;
      }
      final old = _snapshot;
      setState(() {
        _snapshot = shot;
        _snapshotOf = of;
      });
      old?.image.dispose();
    });
  }

  /// The lens's square beside the pointer, flipped near the far edges.
  Widget _buildLens() {
    final side = kLensSizes[_lensSize].$1;
    return ValueListenableBuilder<Offset?>(
      valueListenable: _lensAt,
      builder: (context, at, _) {
        final shot = _snapshot;
        // Positioned even when hidden: the Stack sizes off its children.
        if (at == null || shot == null) {
          return const Positioned(left: 0, top: 0, child: SizedBox.shrink());
        }
        final view = renderedSize(_viewportKey);
        var left = at.dx + 16, top = at.dy + 16;
        if (view != null) {
          if (left + side > view.width) left = math.max(0, at.dx - 16 - side);
          if (top + side > view.height) top = math.max(0, at.dy - 16 - side);
        }
        return Positioned(
          left: left,
          top: top,
          width: side,
          height: side,
          child: IgnorePointer(
            child: AvMagnifierLens(
              image: shot.image,
              ratio: shot.ratio,
              scene: _transform.toScene(at),
              zoom: _lensZoom ??
                  autoLensZoom(_transform.value.getMaxScaleOnAxis()),
            ),
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onPasteKey);
    _dragTick.dispose();
    _lensAt.dispose();
    _viewerField.dispose();
    _snapshot?.image.dispose();
    unregisterDiagramCanvas(AppTab.floorPlan, _planKey);
    unregisterPlanSheetCapture(_captureSheets);
    _transform.dispose();
    _planFocus.dispose();
    super.dispose();
  }

  /// Selects a shape and takes the keyboard, so Delete lands on it.
  void _selectNote(String id) {
    setState(() => _selectedNoteId = id);
    if (id.isNotEmpty) _planFocus.requestFocus();
  }

  /// The keyboard on whatever is selected on the sheet: delete it, nudge it,
  /// and for a device with a cone, turn it and size the cone. The keys are
  /// the ones in App Config > Keyboard shortcuts.
  ///
  /// Every other key is passed through, so typing into the label dialog — or
  /// anywhere else on the page — is untouched.
  KeyEventResult _onPlanKey(FloorPlan? plan, KeyEvent event) {
    if (plan == null) return KeyEventResult.ignored;
    final provider = context.read<AppStateProvider>();
    final keys = provider.shortcuts;

    if (_selectedNoteId.isNotEmpty) {
      switch (keys.match(event, [Shortcut.delete, Shortcut.deselect])) {
        case Shortcut.delete:
          provider.removeAvAnnotation(plan.id, _selectedNoteId);
          setState(() => _selectedNoteId = '');
          return KeyEventResult.handled;
        case Shortcut.deselect:
          setState(() => _selectedNoteId = '');
          return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    // A location marker: Delete takes it off this sheet, the location
    // itself stays.
    if (_selectedLocationId.isNotEmpty) {
      final id = _selectedLocationId;
      switch (keys.match(event, [Shortcut.delete, Shortcut.deselect])) {
        case Shortcut.delete:
          final name = provider.avLocations
                  .where((l) => l.id == id)
                  .firstOrNull
                  ?.name ??
              'The location';
          provider.removeAvLocationMarker(plan.id, id);
          setState(() => _selectedLocationId = '');
          _snack(
            '$name taken off ${plan.name}. The location itself is '
            'untouched - undo, or click the sheet again to put it back.',
          );
          return KeyEventResult.handled;
        case Shortcut.deselect:
          setState(() => _selectedLocationId = '');
          return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    final device = plan.devices
        .where((d) => d.id == _selectedDeviceId)
        .firstOrNull;
    final callout = plan.callouts
        .where((c) => c.id == _selectedCalloutId)
        .firstOrNull;
    if (device == null && callout == null) return KeyEventResult.ignored;

    final action = keys.match(event, [
      Shortcut.delete,
      Shortcut.deselect,
      ...Shortcut.moves,
      if (device != null && deviceShapeHasFov(device.shape)) ...Shortcut.cone,
    ]);
    if (action == null) return KeyEventResult.ignored;

    if (action == Shortcut.deselect) {
      setState(() {
        _selectedDeviceId = '';
        _selectedCalloutId = null;
      });
      return KeyEventResult.handled;
    }
    if (device != null &&
        device.locked &&
        (action == Shortcut.delete || Shortcut.moves.contains(action))) {
      _snack('${device.label} is locked. Unlock it to move or remove it.');
      return KeyEventResult.handled;
    }
    if (action == Shortcut.delete) {
      if (device != null) {
        provider.removeAvPlanDevice(plan.id, device.id);
        setState(() {
          _selectedDeviceId = '';
          _stopViewer();
        });
      } else {
        provider.removeAvCallout(plan.id, callout!.id);
        setState(() => _selectedCalloutId = null);
      }
      return KeyEventResult.handled;
    }

    // Half a foot, or five feet with Shift, once the sheet is to scale.
    final ppf = plan.pixelsPerFoot;
    final step = ppf > 0 ? ppf / 2 : 4.0;
    final far = ppf > 0 ? ppf * 5 : 40.0;
    final move = switch (action) {
      Shortcut.moveLeft => Offset(-step, 0),
      Shortcut.moveRight => Offset(step, 0),
      Shortcut.moveUp => Offset(0, -step),
      Shortcut.moveDown => Offset(0, step),
      Shortcut.moveLeftFar => Offset(-far, 0),
      Shortcut.moveRightFar => Offset(far, 0),
      Shortcut.moveUpFar => Offset(0, -far),
      Shortcut.moveDownFar => Offset(0, far),
      _ => null,
    };
    if (move != null) {
      if (device != null) {
        provider.updateAvPlanDevice(
          plan.id,
          device.copyWith(pos: device.pos + move),
          what: 'Move ${device.label}',
          coalesce: 'plan:move:${device.id}',
        );
      } else {
        provider.updateAvCallout(
          plan.id,
          callout!.copyWith(pos: callout.pos + move),
        );
      }
      return KeyEventResult.handled;
    }

    // The cone. Reach steps a foot on a scaled sheet.
    final d = device!;
    final reachStep = ppf > 0 ? ppf : 20.0;
    final next = switch (action) {
      Shortcut.turnLeft =>
        d.copyWith(rotation: normalizeDegrees(d.rotation - 15)),
      Shortcut.turnRight =>
        d.copyWith(rotation: normalizeDegrees(d.rotation + 15)),
      Shortcut.wider =>
        d.copyWith(fov: (d.fov + 5).clamp(5.0, 180.0), showFov: true),
      Shortcut.narrower =>
        d.copyWith(fov: (d.fov - 5).clamp(5.0, 180.0), showFov: true),
      Shortcut.longer => d.copyWith(
        range: (d.range + reachStep).clamp(20.0, 20000.0),
        showFov: true,
      ),
      Shortcut.shorter => d.copyWith(
        range: (d.range - reachStep).clamp(20.0, 20000.0),
        showFov: true,
      ),
      Shortcut.toggleCone => d.copyWith(showFov: !d.showFov),
      _ => d,
    };
    _conesShownFor(next.showFov && !d.showFov);
    provider.updateAvPlanDevice(
      plan.id,
      next,
      what: 'Edit ${d.label}',
      coalesce: action == Shortcut.toggleCone ? '' : 'plan:$action:${d.id}',
    );
    return KeyEventResult.handled;
  }

  /// Selects a device or callout and takes the keyboard, so the shortcuts
  /// land on it.
  void _focusSheet() => _planFocus.requestFocus();

  /// One thing on the sheet selected, and the keyboard on it, so Delete
  /// removes it.
  void _select({String device = '', String? callout, String location = ''}) {
    setState(() {
      _selectedDeviceId = device;
      _selectedCalloutId = callout;
      _selectedLocationId = location;
      _selectedRunId = '';
    });
    _focusSheet();
  }

  /// [FLOOR PLANS - FIT]: things placed past the edge of the drawing - it was
  /// swapped for a smaller one - and the one-click way to reach them again.
  Widget _offSheetBar(AppStateProvider provider, FloorPlan plan) {
    final scheme = Theme.of(context).colorScheme;
    final grow = plan.scaleToFitContent;
    return Container(
      key: const ValueKey('plan_off_sheet_bar'),
      width: double.infinity,
      color: scheme.tertiaryContainer,
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      child: Row(children: [
        Icon(Icons.open_in_full, size: 18, color: scheme.onTertiaryContainer),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Some of what is placed on this sheet is past the edge of the '
            'drawing. Enlarge the drawing (to ${(grow * 100).round()}%, same '
            'shape) to bring it all on.',
            style: TextStyle(color: scheme.onTertiaryContainer),
          ),
        ),
        FilledButton.tonalIcon(
          key: const ValueKey('plan_fit_content'),
          onPressed: () {
            provider.updateAvFloorPlan(plan.fittedToContent());
            _syncImage(provider);
          },
          icon: const Icon(Icons.fit_screen, size: 18),
          label: const Text('Enlarge to fit'),
        ),
      ]),
    );
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: error ? snackErrorFill(context) : null),
    );
  }

  void _savedSnack(AppStateProvider provider, String what, String file) {
    if (!mounted) return;
    showSavedFileSnack(context, provider, what, file);
  }

  void _syncImage(AppStateProvider provider) {
    final plan = provider.activeFloorPlan;
    final resolved = plan == null
        ? ''
        : provider.resolveFloorPlanImage(plan.imageFile);
    final size = plan?.imageSize ?? const Size(1200, 900);
    // The size counts too: [FLOOR PLANS - FIT] resizes the drawing without
    // changing its file, and undo can put the old size back.
    if (resolved == _imagePath && size == _imageSize) return;
    setState(() {
      if (resolved != _imagePath) {
        _imagePath = resolved;
        _image = resolved.isEmpty || !File(resolved).existsSync()
            ? null
            : FileImage(File(resolved));
      }
      _imageSize = size;
    });
  }

  // --- importing ------------------------------------------------------------

  Future<void> _importPlan(AppStateProvider provider) async {
    final result = await pickFilesCompat(
      dialogTitle: 'Choose a floor plan image',
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'bmp', 'gif', 'webp'],
    );
    final picked = result?.files.single.path;
    if (picked == null) return;
    await _usePlanImage(provider, picked);
  }

  /// Ctrl+V on the page: a screenshot, a picture copied from a browser or
  /// a PDF viewer, or an image file copied in File Explorer becomes the
  /// sheet's drawing, as if it had been imported. False when the clipboard
  /// holds no picture, so the key carries on to whatever else wants it.
  bool _onPasteKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.keyV ||
        // Ctrl, or ⌘ on a Mac.
        !isShortcutModifierPressed ||
        HardwareKeyboard.instance.isShiftPressed ||
        HardwareKeyboard.instance.isAltPressed) {
      return false;
    }
    // Not over a dialog, and not while typing in a box: those paste text.
    if (!mounted || ModalRoute.of(context)?.isCurrent == false) return false;
    if (FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<EditableText>() !=
        null) {
      return false;
    }
    if (!FloorPlanView.clipboardHasPicture()) return false;
    _pastePlan(context.read<AppStateProvider>());
    return true;
  }

  /// The picture on the clipboard as the sheet's drawing. Asks first when
  /// it would replace one.
  Future<void> _pastePlan(AppStateProvider provider) async {
    final List<ClipboardPicture> pictures;
    try {
      pictures = await FloorPlanView.readClipboard();
    } catch (e) {
      _snack('$e'.replaceFirst('Bad state: ', ''), error: true);
      return;
    }
    if (!mounted) return;
    if (pictures.isEmpty) {
      _snack('There is no picture on the clipboard to paste. Copy one '
          '(a screenshot, or Copy image in a browser or PDF viewer) first.');
      return;
    }
    final picture = pictures.first;
    final existing = provider.activeFloorPlan;
    if (existing != null && existing.imageFile.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const ValueKey('plan_paste_confirm'),
          title: const Text('Replace the drawing?'),
          content: Text(
            'The pasted picture (${picture.width} x ${picture.height}) '
            'replaces "${existing.name}"\'s drawing. Everything placed on '
            'the sheet stays where it is. Undo puts the old drawing back.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey('plan_paste_replace'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    // Written out first, so it is copied into the room's folder the same
    // way an imported file is. A room not saved yet points at the file
    // where it is, so then it is kept with the app's data, not in temp.
    final String file;
    try {
      final base = provider.currentConfigPath.isNotEmpty
          ? Directory.systemTemp.path
          : userDataDirOrNull() ?? Directory.systemTemp.path;
      final dir = Directory(p.join(base, 'pasted_images'))
        ..createSync(recursive: true);
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      file = p.join(dir.path, 'floorplan_$stamp.${picture.ext}');
      await File(file).writeAsBytes(picture.bytes);
    } catch (e) {
      _snack('Could not keep the pasted picture: $e', error: true);
      return;
    }
    if (!mounted) return;
    await _usePlanImage(provider, file);
    if (mounted) _snack('Pasted the picture as the drawing.');
  }

  /// [picked] as the sheet's drawing, or a new sheet's when there is none.
  Future<void> _usePlanImage(AppStateProvider provider, String picked) async {
    // The natural size is read here rather than assumed: markers are stored in
    // the image's own coordinates, so a plan that opens at a different size
    // than it was marked up at would move every one of them.
    Size size;
    try {
      final bytes = await File(picked).readAsBytes();
      final decoded = await ui.instantiateImageCodec(bytes);
      final frame = await decoded.getNextFrame();
      size = Size(
        frame.image.width.toDouble(),
        frame.image.height.toDouble(),
      );
      frame.image.dispose();
    } catch (e) {
      _snack('That file could not be read as an image: $e', error: true);
      return;
    }

    final stored = await provider.importFloorPlanImage(picked);
    if (!mounted) return;

    final existing = provider.activeFloorPlan;
    if (existing == null) {
      provider.addAvFloorPlan(
        FloorPlan(
          id: '',
          name: 'Floor plan',
          imageFile: stored,
          imageSize: size,
        ),
      );
    } else {
      // Replacing the image keeps the callouts and the location markers. They
      // are in the plan's coordinates, so a revised drawing of the same room
      // at the same size lands them exactly where they were — which is the
      // whole reason to re-import rather than start again.
      // [FLOOR PLANS - FIT]: and when the new drawing is smaller than what is
      // already placed - a sheet laid out on blank paper, say - it is drawn
      // larger (same shape) until it covers all of it, so nothing ends up
      // past the edge where it cannot be reached.
      var next = existing.copyWith(imageFile: stored, imageSize: size);
      final grow = next.scaleToFitContent;
      if (grow > 1) next = next.withImageScaled(grow);
      provider.updateAvFloorPlan(next);
      if (grow > 1) {
        _snack(
          'The drawing was enlarged to ${(grow * 100).round()}% so everything '
          'already on the sheet stays on it. Floor plan settings can change '
          'its size.',
        );
      } else if (size != existing.imageSize) {
        _snack(
          'The new drawing is a different size, so the markers may need '
          'nudging.',
        );
      }
    }
    _syncImage(provider);
  }

  // --- exporting ------------------------------------------------------------

  /// EVERY sheet in the room as PNG bytes — the one drawing-capture the whole
  /// app goes through, registered with [registerPlanSheetCapture] so the
  /// exports that live elsewhere can ask for the set without knowing how this
  /// page works.
  ///
  /// Only a widget on screen can be rendered, so the sheets are fetched the
  /// only way there is: point the page at each one, let it paint, capture it,
  /// and put the sheet picker back where it was. Before this every exporter
  /// captured whichever sheet happened to be open, which is how a set gets
  /// issued with the ceiling plan missing.
  ///
  /// [perLayer] adds one drawing per cable type after each sheet's own, which
  /// is how a cabling set is issued: the network contractor gets the network
  /// drawing of each story and nobody has to read around somebody else's
  /// runs. Without it each sheet is captured once, showing whatever the layer
  /// picker is set to.
  ///
  /// [monochrome] renders them the way they should print. The print skin is a
  /// WIDGET, not a filter over the bytes, so the drawing is re-laid-out in the
  /// light theme before it is captured — a dark-mode capture converted to gray
  /// is a black page with pale lines on it, which a printer renders as a black
  /// page. It is held for exactly as long as the walk takes and then put back,
  /// so the tab the user is looking at does not change color under them.
  Future<List<PlanDrawing>> _captureSheets({
    bool perLayer = false,
    bool monochrome = false,
    bool cones = true,
  }) async {
    final provider = context.read<AppStateProvider>();
    final drawing = provider.cablingDrawing;
    final startingSheet = provider.activeFloorPlan?.id ?? '';
    final drawn = sheetsWorthDrawing(provider);
    final sheets = <FloorPlan?>[
      if (drawn.isEmpty) provider.activeFloorPlan else ...drawn,
    ];
    final many = sheets.length > 1;

    final out = <PlanDrawing>[];
    // The report's own tables are already on a sheet called Locations, so no
    // drawing may claim that name.
    final taken = <String>{'locations'};
    final wasLayer = _cableLayer;
    // A run held for editing carries drag handles, and a selection is a thing
    // being edited rather than a mark on the paper: the handles must not turn
    // up on a sheet somebody is issued. Put it down for the walk and pick it
    // back up after.
    final heldRun = _selectedRunId;
    final heldDevice = _selectedDeviceId;
    final heldConesOff = _conesOff;
    if (heldRun.isNotEmpty ||
        heldDevice.isNotEmpty ||
        monochrome ||
        !cones ||
        heldConesOff) {
      setState(() {
        _selectedRunId = '';
        _selectedDeviceId = '';
        if (monochrome) _printMode = true;
        _hideCones = !cones;
        _conesOff = false;
      });
      await WidgetsBinding.instance.endOfFrame;
    }

    try {
      for (final sheet in sheets) {
        if (!mounted) break;
        if (sheet != null && sheet.id != (provider.activeFloorPlan?.id ?? '')) {
          if (!await _showSheet(provider, sheet)) break;
        }

        // Per sheet: a cable type only earns a layer on the plan it actually
        // lands on.
        final layers = perLayer
            ? _cableLayers(provider, sheet, drawing).map((l) => l.type)
            : const <String>[];
        final wanted = [
          if (perLayer) _kLayerAll else _cableLayer,
          ...layers,
        ];
        for (final layer in wanted) {
          if (!mounted) break;
          if (layer != _cableLayer) {
            setState(() => _cableLayer = layer);
            // Let the change actually paint before the boundary is captured;
            // without this every image would be of whatever was on screen when
            // the loop started.
            await WidgetsBinding.instance.endOfFrame;
            if (!mounted) break;
          }
          final bytes = await captureBoundary(_planKey, pixelRatio: 2.0);
          if (bytes == null) continue;
          // What this drawing is called. One-per-sheet is named for the sheet;
          // per-layer is named for the layer, with the sheet in front of it
          // only once there is more than one — a room with a single plan reads
          // exactly as it always has.
          final planName = sheet?.name.trim() ?? '';
          final String caption;
          if (!perLayer) {
            caption = planName.isEmpty ? 'Floor plan' : planName;
          } else {
            final what = layer == _kLayerAll ? 'All runs' : layer;
            caption = many && planName.isNotEmpty ? '$planName - $what' : what;
          }
          out.add((
            name: uniqueXlsxSheetName(caption, taken),
            caption: caption,
            bytes: bytes,
          ));
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _cableLayer = wasLayer;
          _selectedRunId = heldRun;
          _selectedDeviceId = heldDevice;
          _printMode = false;
          _hideCones = false;
          _conesOff = heldConesOff;
        });
        if (startingSheet.isNotEmpty) provider.selectFloorPlan(startingSheet);
      }
    }
    return out;
  }

  /// Puts [sheet] on screen and waits until its drawing is actually there.
  ///
  /// The drawing behind a sheet is a file that has to be read and decoded, and
  /// a capture taken before it is ready is a picture of the PREVIOUS sheet —
  /// which is how two plans come out of an export with the same image on them.
  /// False when the page went away mid-walk.
  Future<bool> _showSheet(AppStateProvider provider, FloorPlan sheet) async {
    provider.selectFloorPlan(sheet.id);
    _syncImage(provider);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return false;
    final image = _image;
    if (image != null) {
      try {
        await precacheImage(image, context);
      } catch (_) {
        // A missing or unreadable drawing is not worth failing the whole
        // export over: the sheet comes out the way the page shows it.
      }
    }
    if (!mounted) return false;
    await WidgetsBinding.instance.endOfFrame;
    return mounted;
  }

  /// The plan as an image — every sheet in the room, as the page is showing
  /// them.
  ///
  /// A room with one sheet writes one file, picked and named the way it always
  /// was. A room with several writes one per sheet into a folder, because a
  /// drawing set is the set: handing over the story that happened to be open
  /// is how the other one goes missing.
  Future<void> _exportPng(
    AppStateProvider provider, {
    bool monochrome = false,
    bool cones = true,
  }) async {
    final stem = roomFileStem(
      provider,
      monochrome ? 'floor_plan_bw' : 'floor_plan',
    );
    final what = monochrome ? 'Floor plan (black & white)' : 'Floor plan';

    if (sheetsWorthDrawing(provider).length > 1) {
      final folder = await getDirectoryPathCompat(
        dialogTitle: monochrome
            ? 'Where should the sheets for printing go?'
            : 'Where should the sheet images go?',
      );
      if (folder == null) return;
      await _writePngFolder(
        provider,
        folder,
        await _captureSheets(monochrome: monochrome, cones: cones),
        monochrome ? 'sheet for printing' : 'sheet image',
        suffix: monochrome ? 'floor_plan_bw' : 'floor_plan',
      );
      return;
    }

    final drawings = await _captureSheets(
      monochrome: monochrome,
      cones: cones,
    );
    if (drawings.isEmpty) {
      _snack('Could not render the plan to an image.', error: true);
      return;
    }
    if (!mounted) return;
    // Only the one-sheet case comes through the preview. A room with several
    // stories writes the SET into a folder, and standing a dialog in front of
    // each sheet in turn would turn one press into five.
    await showCapturedPicture(
      context,
      drawings.first.bytes,
      title: monochrome
          ? 'The floor plan for printing'
          : 'The floor plan as a picture',
      fileName: '$stem.png',
      what: what,
    );
  }

  /// The location report as plain text on the clipboard.
  ///
  /// The same tables the .txt file holds, without a file: what goes in an
  /// email or a ticket. Every report in the app offers this, in the same place
  /// on the menu.
  Future<void> _copyReportText(AppStateProvider provider) async {
    final model = provider.avFlowModel;
    final sections = locationSections(model);
    if (sections.isEmpty) {
      _snack('Nothing to report yet - no locations, runs or callouts.');
      return;
    }
    final title = model.roomTitle.isEmpty ? 'Floor plan' : model.roomTitle;
    await Clipboard.setData(
      ClipboardData(text: renderTextReport(title, sections)),
    );
    _snack('Location report copied to the clipboard.');
  }

  /// The location report as a PDF - the tables, then every sheet and layer
  /// in the room - shown before it is saved.
  Future<void> _previewReportPdf(AppStateProvider provider) async {
    final model = provider.avFlowModel;
    final sections = locationSections(model);
    if (sections.isEmpty) {
      _snack('Nothing to report yet - no locations, runs or callouts.');
      return;
    }
    await previewReportPdf(
      context,
      title: model.roomTitle.isEmpty ? 'Floor plan' : model.roomTitle,
      sections: sections,
      fileName: roomFileStem(provider, 'locations'),
      what: 'Location report',
      images: () async => [
        for (final d in await capturePlanSheets(perLayer: true)) d.bytes,
      ],
    );
  }

  /// The location report, as a workbook or as plain text.
  ///
  /// The workbook is the one that gets sent: it carries the tables AND the
  /// drawings they describe — every sheet in the room, every layer of each, a
  /// tab apiece — so the person reading "6 runs to the front floor box" can
  /// see which six and where they go without a second attachment. The text
  /// file stays for a quick look and for pasting into an email.
  Future<void> _exportReport(
    AppStateProvider provider, {
    required bool asXlsx,
  }) async {
    final model = provider.avFlowModel;
    final sections = locationSections(model);
    if (sections.isEmpty) {
      _snack('Nothing to report yet - no locations, runs or callouts.');
      return;
    }
    final title = model.roomTitle.isEmpty ? 'Floor plan' : model.roomTitle;
    final ext = asXlsx ? 'xlsx' : 'txt';
    String? outputFile = await saveFileCompat(
      dialogTitle: 'Save the location report',
      fileName: '${roomFileStem(provider, 'locations')}.$ext',
      type: FileType.custom,
      allowedExtensions: [ext],
    );
    if (outputFile == null) return;
    if (!outputFile.toLowerCase().endsWith('.$ext')) outputFile += '.$ext';

    try {
      if (asXlsx) {
        // One moment for the whole book: sheets stamped seconds apart read as
        // documents from two different exports.
        final generated = DateTime.now();
        // Every plan in the room, not just the one that happened to be open:
        // a set issued with the ceiling plan missing is a set somebody has to
        // ask for again.
        final layers = await _captureSheets(perLayer: true);
        final first = layers.isEmpty ? null : layers.first;
        await File(outputFile).writeAsBytes(
          buildXlsx([
            buildStackedReportSheet(
              sheetName: 'Locations',
              title: title,
              sections: sections,
              generated: generated,
              imageBuilder: first == null
                  ? null
                  : (anchorRow) => scaledSheetImage(first.bytes, anchorRow),
            ),
            // One sheet per plan per cable type, which is how a cabling set is
            // issued: the network contractor gets the network drawing of each
            // story and nobody has to read around somebody else's runs. The
            // first one is already printed above, under the tables.
            for (final layer in layers.skip(1))
              drawingSheet(title, layer, generated),
          ]),
        );
      } else {
        await File(outputFile).writeAsString(
          renderTextReport(title, sections),
        );
      }
      _savedSnack(provider, 'Location report', outputFile);
    } catch (e) {
      _snack('Failed to save the report: $e', error: true);
    }
  }

  // --- build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    if (provider.roomConfig.isEmpty) {
      return const Center(child: Text('No configuration loaded.'));
    }
    final model = provider.avFlowModel;
    final plan = provider.activeFloorPlan;
    // Built once and handed down: the layer chips, the runs and the count of
    // what could not be placed are three readings of the same drawing.
    final drawing = provider.cablingDrawing;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncImage(provider);
    });

    // Everything over the sheet scrolls once it passes half the page, so a
    // large Interface Size never squeezes the sheet out.
    return ScrollingHeader(
      id: 'floor_plan',
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
        _toolbar(provider, plan),
        // iPad / iPhone: folded bars share one row of chips - see
        // [CollapsibleBarGroup].
        CollapsibleBarGroup(
          compact: isMobileDevice,
          bars: [
        if (provider.avFloorPlans.isNotEmpty)
          CollapsibleBar(
            id: 'plan_sheets',
            title: 'Sheets',
            child: _sheetBar(provider, plan),
          ),
        if (plan != null && plan.hasContentOffSheet)
          CollapsibleBar(
            id: 'plan_off_sheet',
            title: 'Off the sheet',
            child: _offSheetBar(provider, plan),
          ),
        if (plan != null)
          CollapsibleBar(
            id: 'plan_cable_runs',
            title: 'Cable runs',
            child: _layerBar(provider, plan, drawing),
          ),
        if (plan != null && _selectedRunId.isNotEmpty)
          CollapsibleBar(
            id: 'plan_run',
            title: 'Selected run',
            child: _runBar(provider, plan, drawing),
          ),
        if (plan != null && _selectedDeviceId.isNotEmpty)
          CollapsibleBar(
            id: 'plan_device',
            title: 'Selected device',
            child: _deviceBar(provider, plan),
          ),
        if (_tool == _PlanTool.notation && plan != null)
          CollapsibleBar(
            id: 'plan_notation',
            title: 'Notation',
            child: _notationBar(provider, plan),
          ),
        CollapsibleBar(
          id: 'plan_locations',
          title: 'Locations',
          child: _CountStrip(model: model),
        ),
          ],
        ),
        const Divider(height: 1),
        ],
      ),
      body: Row(
            children: [
              Expanded(
                key: _viewportKey,
                child: plan == null
                    ? _emptyState(provider)
                    : Focus(
                        focusNode: _planFocus,
                        onKeyEvent: (_, event) => _onPlanKey(plan, event),
                        child: Builder(builder: (context) {
                          // The lens's picture follows the sheet: a new one
                          // when the room, the sheet or the print look change.
                          _refreshSnapshot(
                              (provider.revision, plan.id, _printMode));
                          // Expand: the sheet is always the whole of this
                          // space, whatever the lens is doing.
                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              Positioned.fill(
                                child: InteractiveViewer(
                                  transformationController: _transform,
                                  constrained: false,
                                  // A drag has to draw rather than shove the
                                  // sheet sideways while the notation tool is
                                  // on. Zoom still works — that is the scroll
                                  // wheel, not a drag.
                                  panEnabled: _tool != _PlanTool.notation,
                                  minScale: kPlanMinScale,
                                  maxScale: kPlanMaxScale,
                                  // Unbounded: a finite margin stops the zoom
                                  // where the sheet plus margin fills the
                                  // window, so a large sheet could never be
                                  // seen whole.
                                  boundaryMargin: const EdgeInsets.all(
                                    double.infinity,
                                  ),
                                  child: RepaintBoundary(
                                    key: _planKey,
                                    // Inside the boundary, so the
                                    // black-and-white export captures exactly
                                    // what it draws — see [printSkin]. A
                                    // Builder because the drawing reads the
                                    // theme this substitutes.
                                    child: printSkin(
                                      enabled: _printMode,
                                      child: drawingText(
                                          ValueListenableBuilder<int>(
                                        valueListenable: _dragTick,
                                        builder: (_, _, _) => Builder(
                                          builder: (ctx) => _plan(ctx,
                                              provider, model, plan, drawing),
                                        ),
                                      )),
                                    ),
                                  ),
                                ),
                              ),
                              if (_magnifier) _buildLens(),
                              // Zoom, over the sheet's corner - the AV Flow
                              // tab's bar.
                              Positioned(
                                top: 8,
                                right: 8,
                                child: AvZoomBar(
                                  key: const ValueKey('plan_zoom_bar'),
                                  controller: _transform,
                                  onOut: () => _zoomPlanBy(1 / 1.25),
                                  onIn: () => _zoomPlanBy(1.25),
                                  onFit: _fitPlan,
                                  onActual: _planActualSize,
                                  magnifier: _magnifier,
                                  onMagnifier: _setMagnifier,
                                  lensZoom: _lensZoom,
                                  onLensZoom: (z) =>
                                      setState(() => _lensZoom = z),
                                  lensSize: _lensSize,
                                  onLensSize: (i) =>
                                      setState(() => _lensSize = i),
                                ),
                              ),
                              // Where the pointer is, for the lens. On top and
                              // see-through, so every click and cursor still
                              // reaches the sheet under it.
                              if (_magnifier)
                                Positioned.fill(
                                  child: MouseRegion(
                                    key: const ValueKey(
                                        'plan_magnifier_tracker'),
                                    opaque: false,
                                    onHover: (e) =>
                                        _lensAt.value = e.localPosition,
                                    onExit: (_) => _lensAt.value = null,
                                  ),
                                ),
                            ],
                          );
                        }),
                      ),
              ),
              // Draggable and foldable: the sheet is the point of this page,
              // and on a laptop the list beside it is a third of the window.
              SidePane(
                side: PaneSide.right,
                title: 'Sheet & locations',
                storageKey: 'floor_plan_side',
                child: _sidePanel(provider, model, plan),
              ),
            ],
          ),
    );
  }

  /// What the notation tool is about to draw, and what to do with whatever is
  /// selected. Only on screen while the tool is, so the page stays as quiet as
  /// it was for somebody who only came to look at the plan.
  /// The bar for the run being worked on: what it is, how many cables are in
  /// it, and the way back from a route steered by hand.
  ///
  /// A bar rather than a dialog, and the same fields the Cabling tab puts in
  /// its own selection bar. The count is the number somebody came to the
  /// drawing to change — typing it should not mean answering a modal — and
  /// while the bar is up the bends are on the line, so the two halves of
  /// "this pull is bigger than we thought and it goes the other way round"
  /// are one visit.
  Widget _runBar(
    AppStateProvider provider,
    FloorPlan plan,
    CablingSchematic drawing,
  ) {
    final theme = Theme.of(context);
    final bundle = drawing.bundleById(_selectedRunId);
    if (bundle == null) return const SizedBox.shrink();
    final from = drawing.boxById(bundle.fromBoxId)?.label ?? bundle.fromBoxId;
    final to = drawing.boxById(bundle.toBoxId)?.label ?? bundle.toBoxId;
    final bends = plan.waypointsFor(bundle.id);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Container(
            width: 22,
            height: 4,
            margin: const EdgeInsets.only(right: 2),
            color: Color(bundle.color),
          ),
          Text('$from  →  $to', style: theme.textTheme.bodySmall),
          // Committed on Enter or on clicking away rather than per keystroke,
          // exactly as on the Cabling tab: the count goes through the undo
          // stack, and "13" typed a digit at a time would leave "1" behind as
          // an entry of its own.
          SizedBox(
            width: 96,
            child: LiveTextField(
              key: ValueKey('plan_run_count_${bundle.id}'),
              fieldId: 'planCount:${bundle.id}',
              initial: bundle.count == bundle.count.roundToDouble()
                  ? bundle.count.round().toString()
                  : bundle.count.toStringAsFixed(1),
              label: 'Cables',
              numeric: true,
              onChanged: (_) {},
              onSubmitted: (v) => provider.setCablingBundleCount(
                bundle.id,
                v.trim().isEmpty ? null : double.tryParse(v.trim()),
              ),
            ),
          ),
          Text(
            bundle.cableType.trim().isEmpty ? 'Cable' : bundle.cableType,
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(width: 8),
          Text(
            bends.isEmpty
                ? 'Drag a hollow dot onto the line to turn it'
                : '${bends.length} bend${bends.length == 1 ? '' : 's'} on this '
                      'sheet',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.disabledColor,
            ),
          ),
          if (bends.isNotEmpty)
            TextButton.icon(
              key: const ValueKey('plan_straighten_run'),
              icon: const Icon(Icons.timeline, size: 16),
              label: const Text('Straighten'),
              onPressed: () =>
                  provider.setAvRunWaypoints(plan.id, bundle.id, const []),
            ),
          TextButton.icon(
            icon: const Icon(Icons.close, size: 16),
            label: const Text('Done'),
            onPressed: () => setState(() => _selectedRunId = ''),
          ),
        ],
      ),
    );
  }

  Widget _notationBar(AppStateProvider provider, FloorPlan plan) {
    final theme = Theme.of(context);
    final selected =
        plan.annotations.where((a) => a.id == _selectedNoteId).firstOrNull;

    /// Edits the selected shape, or sets the default for the next one when
    /// nothing is selected — so the same two controls do both jobs.
    void apply({int? color, double? stroke}) {
      setState(() {
        if (color != null) _noteColor = color;
        if (stroke != null) _noteStroke = stroke;
      });
      if (selected == null) return;
      provider.updateAvAnnotation(
        plan.id,
        selected.copyWith(color: color, strokeWidth: stroke),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SegmentedButton<PlanShape>(
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: [
              for (final s in PlanShape.values)
                ButtonSegment(
                  value: s,
                  icon: Icon(
                    switch (s) {
                      PlanShape.arrow => Icons.arrow_outward,
                      PlanShape.line => Icons.horizontal_rule,
                      PlanShape.rectangle => Icons.crop_square,
                      PlanShape.ellipse => Icons.circle_outlined,
                      PlanShape.text => Icons.title,
                    },
                    size: 16,
                  ),
                  tooltip: kPlanShapeLabels[s],
                ),
            ],
            selected: {_shape},
            onSelectionChanged: (s) => setState(() => _shape = s.first),
            showSelectedIcon: false,
          ),
          for (final c in kPlanAnnotationColors)
            Tooltip(
              message: 'Draw in this color',
              child: InkWell(
                onTap: () => apply(color: c),
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: Color(c),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: (selected?.color ?? _noteColor) == c
                          ? theme.colorScheme.primary
                          : theme.dividerColor,
                      width: (selected?.color ?? _noteColor) == c ? 3 : 1,
                    ),
                  ),
                ),
              ),
            ),
          NumberDial(
            label: 'Weight',
            value: selected?.strokeWidth ?? _noteStroke,
            min: 1,
            max: 10,
            divisions: 9,
            format: (v) => '${v.round()}',
            sliderWidth: 110,
            onChanged: (v) => apply(stroke: v.roundToDouble()),
          ),
          if (selected == null)
            Text(
              _shape == PlanShape.text
                  ? 'Drag out a box for the text.'
                  : 'Drag to draw. Click a shape to pick it up.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.disabledColor,
              ),
            )
          else ...[
            TextButton.icon(
              icon: const Icon(Icons.text_fields, size: 16),
              label: Text(
                selected.text.trim().isEmpty ? 'Add label' : 'Edit label',
              ),
              onPressed: () async {
                final text = await _askForText(selected.text);
                if (text == null) return;
                provider.updateAvAnnotation(
                  plan.id,
                  selected.copyWith(text: text.trim()),
                );
              },
            ),
            Tooltip(
              message: 'Or press Delete',
              child: TextButton.icon(
                icon: const Icon(Icons.delete_outline, size: 16),
                label: const Text('Delete'),
                style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                onPressed: () {
                  provider.removeAvAnnotation(plan.id, selected.id);
                  setState(() => _selectedNoteId = '');
                },
              ),
            ),
          ],
          const SizedBox(width: 4),
          Text(
            '${plan.annotations.length} on this sheet',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.disabledColor,
            ),
          ),
        ],
      ),
    );
  }

  /// The sheet bar: one chip per plan, plus the ways to get another.
  ///
  /// A room has more than one sheet as soon as it has more than one story, a
  /// reflected ceiling plan beside the furniture plan, or a demolition sheet
  /// beside the new work. The model always held a LIST of plans; until now the
  /// page only ever opened the first one, so the second was unreachable.
  ///
  /// Hidden entirely when there is nothing to choose between: a bar with one
  /// chip on it is a row of pixels asking to be ignored.
  Widget _sheetBar(AppStateProvider provider, FloorPlan? active) {
    final sheets = provider.avFloorPlans;
    if (sheets.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);

    final chips = SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (int i = 0; i < sheets.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InputChip(
                        selected: sheets[i].id == active?.id,
                        showCheckmark: false,
                        avatar: Icon(
                          sheets[i].hasImage
                              ? Icons.map_outlined
                              // A sheet with no drawing behind it yet is still
                              // a sheet — named and ordered before the PDF for
                              // it turns up.
                              : Icons.insert_drive_file_outlined,
                          size: 16,
                        ),
                        label: Text(
                          sheets[i].name.trim().isEmpty
                              ? 'Sheet ${i + 1}'
                              : sheets[i].name,
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: () => provider.selectFloorPlan(sheets[i].id),
                        onDeleted: sheets.length == 1
                            ? null
                            : () => _confirmRemoveSheet(provider, sheets[i]),
                        deleteIcon: const Icon(Icons.close, size: 14),
                        deleteButtonTooltipMessage: 'Remove this sheet',
                      ),
                    ),
                ],
              ),
            );
    final actions = <Widget>[
          TextButton.icon(
            icon: const Icon(Icons.add, size: 16),
            label: const Text('Add sheet'),
            onPressed: () => _renameSheet(
              provider,
              provider.addFloorPlanSheet(),
              title: 'New sheet',
            ),
          ),
          if (active != null) ...[
            avRowIcon(
              Icons.drive_file_rename_outline,
              'Rename this sheet',
              () => _renameSheet(provider, active, title: 'Rename sheet'),
            ),
            avRowIcon(
              Icons.copy_all_outlined,
              // The way a reflected ceiling plan gets started: from the
              // furniture plan that already has every marker on it.
              'Duplicate this sheet with its callouts and markers',
              () => provider.duplicateFloorPlanSheet(active.id),
            ),
            avRowIcon(
              Icons.arrow_back,
              'Move this sheet earlier',
              sheets.first.id == active.id
                  ? null
                  : () => provider.moveFloorPlanSheet(
                        active.id,
                        sheets.indexWhere((p) => p.id == active.id) - 1,
                      ),
            ),
            avRowIcon(
              Icons.arrow_forward,
              'Move this sheet later',
              sheets.last.id == active.id
                  ? null
                  : () => provider.moveFloorPlanSheet(
                        active.id,
                        sheets.indexWhere((p) => p.id == active.id) + 1,
                      ),
            ),
          ],
    ];
    final layers =
        Icon(Icons.layers_outlined, size: 16, color: theme.disabledColor);

    // iPhone: the sheets on a row of their own, and Add sheet and the sheet's
    // own buttons on the row under them - one row of both left the sheets a
    // sliver between the icon and the buttons.
    if (isPhone(context)) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [layers, const SizedBox(width: 8), Expanded(child: chips)]),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: actions,
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          layers,
          const SizedBox(width: 8),
          Expanded(child: chips),
          const SizedBox(width: 8),
          ...actions,
        ],
      ),
    );
  }

  Future<void> _renameSheet(
    AppStateProvider provider,
    FloorPlan sheet, {
    required String title,
  }) async {
    final controller = TextEditingController(text: sheet.name);
    final name = await showMovableDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Sheet name',
              hintText: 'e.g. Level 2, Reflected ceiling, Furniture',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (v) => Navigator.of(ctx).pop(v),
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
    if (name == null || name.trim().isEmpty) return;
    provider.updateAvFloorPlan(sheet.copyWith(name: name.trim()));
  }

  Future<void> _confirmRemoveSheet(
    AppStateProvider provider,
    FloorPlan sheet,
  ) async {
    final ok = await showMovableDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove ${sheet.name}?'),
        content: Text(
          sheet.callouts.isEmpty && sheet.markers.isEmpty
              ? 'The sheet goes; the drawing file it points at stays where it '
                  'is.'
              : 'The sheet goes, and with it '
                  '${[
                    if (sheet.callouts.isNotEmpty)
                      '${sheet.callouts.length} callout'
                          '${sheet.callouts.length == 1 ? '' : 's'}',
                    if (sheet.markers.isNotEmpty)
                      '${sheet.markers.length} location marker'
                          '${sheet.markers.length == 1 ? '' : 's'}',
                  ].join(' and ')}. The drawing file it points at stays where '
                  'it is, and the room\'s locations themselves are not touched '
                  '- they belong to the room, and only where they are DRAWN '
                  'belongs to this sheet.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Remove',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (ok == true) provider.removeAvFloorPlan(sheet.id);
  }

  /// Picks what this sheet's paper is painted.
  ///
  /// Per sheet rather than per room, like everything else a sheet owns: the
  /// blank layout sheet and an imported architectural export want different
  /// backgrounds, and one shared color would make the second unreadable to
  /// fix the first.
  Future<void> _showPaperColorDialog(
    AppStateProvider provider,
    FloorPlan plan,
  ) async {
    await showMovableDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final sheet = provider.avFloorPlanById(plan.id) ?? plan;
          return AlertDialog(
            title: Text('Color for ${sheet.name}'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sheet.hasImage
                        ? 'What sits behind the drawing. An architect export '
                            'is black ink on nothing, so a scan that brings no '
                            'background of its own wants one of the light '
                            'papers under it.'
                        : 'This sheet has no drawing, so the color IS the '
                            'sheet.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Everything printed on the sheet - run labels, the key - '
                    'takes its ink from the paper, so every color here reads '
                    'either way.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 2,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ColorSwatchButton(
                        key: const ValueKey('paper_follow_theme'),
                        color: FloorPlan.kPaperDefault,
                        selected: sheet.paperColor == null,
                        badge: Icons.auto_awesome,
                        tooltip: 'Default (black)',
                        onTap: () {
                          provider.setAvPlanPaperColor(sheet.id, null);
                          setLocal(() {});
                        },
                      ),
                      for (final c in kPaperSwatches)
                        ColorSwatchButton(
                          key: ValueKey('paper_'
                              '${(c.toARGB32() & 0xFFFFFF).toRadixString(16)}'),
                          color: c,
                          selected:
                              sheet.paperColor?.toARGB32() == c.toARGB32(),
                          onTap: () {
                            provider.setAvPlanPaperColor(sheet.id, c);
                            setLocal(() {});
                          },
                        ),
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.colorize, size: 16),
                          label: const Text('Custom'),
                          onPressed: () async {
                            final picked = await showColorWheelDialog(
                              ctx,
                              initial: sheet.paper,
                              title: 'Color for ${sheet.name}',
                            );
                            if (picked != null) {
                              provider.setAvPlanPaperColor(sheet.id, picked);
                              setLocal(() {});
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Done'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _toolbar(AppStateProvider provider, FloorPlan? plan) {
    final phone = isPhone(context);
    // The sheet and what comes off it on the first line; what goes on it,
    // and what measures it, on the second.
    Widget line(List<Widget> children) => Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );

    final theme = Theme.of(context);
    // Each group is boxed, with a header that folds it away to its name,
    // for room to work on the sheet.
    Widget header(String name, bool open) => Tooltip(
      message: open ? 'Collapse $name' : 'Expand $name',
      child: InkWell(
        key: ValueKey('plan_group_$name'),
        borderRadius: BorderRadius.circular(4),
        onTap: () => setState(() {
          if (!_collapsedGroups.remove(name)) _collapsedGroups.add(name);
        }),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                open ? Icons.expand_more : Icons.chevron_right,
                size: 16,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              ToolGroupName(name),
            ],
          ),
        ),
      ),
    );
    // Groups wrap as a whole where they can, so related buttons stay
    // side by side.
    Widget groups(List<(String, List<Widget>)> parts) {
      final shown = parts.where((g) => g.$2.isNotEmpty).toList();
      return Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (name, items) in shown)
            ToolGroup(
              header: header(name, !_collapsedGroups.contains(name)),
              children: _collapsedGroups.contains(name) ? const [] : items,
            ),
        ],
      );
    }

    // The sheet itself: what it is, what it is drawn on, how it looks.
    final sheet = <Widget>[
      if (plan != null)
        OutlinedButton.icon(
          key: const ValueKey('plan_settings'),
          icon: const Icon(Icons.tune, size: 18),
          label: const Text('Plan settings'),
          onPressed: () => _showPlanSettings(provider, plan),
        ),
      OutlinedButton.icon(
        icon: const Icon(Icons.image_outlined, size: 18),
        label: Text(plan == null ? 'Import a plan' : 'Replace the image'),
        onPressed: () => _importPlan(provider),
      ),
      if (Platform.isWindows)
        Tooltip(
          message: 'Use the picture on the clipboard as the drawing: a '
              'screenshot, or Copy image in a browser or PDF viewer. Ctrl+V '
              'does the same.',
          child: OutlinedButton.icon(
            key: const ValueKey('plan_paste_image'),
            icon: const Icon(Icons.content_paste, size: 18),
            label: const Text('Paste image'),
            onPressed: () => _pastePlan(provider),
          ),
        ),
    ];

    final look = <Widget>[
      // Sheet, label and cable colors in one menu. Cable colors are the
      // same dialog the Cabling tab opens: the two are drawings of one
      // room's cable and must agree.
      PopupMenuButton<String>(
        key: const ValueKey('plan_colors_menu'),
        tooltip: 'Sheet, label and cable colors',
        onSelected: (v) {
          if (v == 'cables') {
            showCableColorsDialog(context, provider);
          } else if (plan != null && v == 'paper') {
            _showPaperColorDialog(provider, plan);
          } else if (plan != null && v == 'labels') {
            _showLabelColorDialog(provider, plan);
          }
        },
        itemBuilder: (ctx) => [
          if (plan != null)
            PopupMenuItem(
              key: const ValueKey('plan_paper_color'),
              value: 'paper',
              child: Row(
                children: [
                  Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: plan.paper,
                      border: Border.all(color: theme.dividerColor),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Text('Sheet color'),
                ],
              ),
            ),
          if (plan != null)
            const PopupMenuItem(
              key: ValueKey('plan_label_colors'),
              value: 'labels',
              child: Row(
                children: [
                  Icon(Icons.format_color_text, size: 18),
                  SizedBox(width: 12),
                  Text('Label colors'),
                ],
              ),
            ),
          const PopupMenuItem(
            key: ValueKey('plan_cable_colors'),
            value: 'cables',
            child: Row(
              children: [
                Icon(Icons.palette_outlined, size: 18),
                SizedBox(width: 12),
                Text('Cable colors'),
              ],
            ),
          ),
        ],
        child: IgnorePointer(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.palette_outlined, size: 18),
            label: const Text('Colors'),
            onPressed: () {},
          ),
        ),
      ),
      if (plan != null) ...[
        // The legend that travels with the exported image. On by default:
        // a sheet coded by icon, color and dash pattern whose key is
        // opt-in is a sheet that gets mailed out without one.
        FilterChip(
          avatar: const Icon(Icons.legend_toggle, size: 18),
          label: const Text('Key'),
          tooltip: 'Draw the key on the sheet - it is part of the '
              'exported image',
          selected: !plan.keyHidden,
          onSelected: (v) => provider.updateAvFloorPlan(
            plan.copyWith(keyHidden: !v),
          ),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.fit_screen, size: 18),
          label: const Text('Fit to view'),
          onPressed: _fitPlan,
        ),
      ],
    ];

    // What gets drawn on the sheet.
    final drawing = <Widget>[
      if (plan != null) ...[
        FilterChip(
          avatar: const Icon(Icons.add_location_alt_outlined, size: 18),
          label: const Text('Place locations'),
          selected: _tool == _PlanTool.location,
          onSelected: (v) => setState(
            () => _tool = v ? _PlanTool.location : _PlanTool.none,
          ),
        ),
        FilterChip(
          avatar: const Icon(Icons.pin_drop_outlined, size: 18),
          label: const Text('Add callouts'),
          selected: _tool == _PlanTool.callout,
          onSelected: (v) => setState(
            () => _tool = v ? _PlanTool.callout : _PlanTool.none,
          ),
        ),
        _addDeviceMenu(provider, plan),
        // Everything a drawing has to say that a marker cannot: which way
        // the cable leaves, which corner is out of scope, "core drill
        // here".
        FilterChip(
          avatar: const Icon(Icons.draw_outlined, size: 18),
          label: const Text('Notation'),
          selected: _tool == _PlanTool.notation,
          onSelected: (v) => setState(() {
            _tool = v ? _PlanTool.notation : _PlanTool.none;
            if (!v) _selectedNoteId = '';
          }),
        ),
      ],
    ];

    // The lists behind what is drawn.
    final lists = <Widget>[
      OutlinedButton.icon(
        icon: const Icon(Icons.place_outlined, size: 18),
        // How many of the room's places are on THIS sheet, out of how many
        // there are. A bare total said nothing about the drawing in front
        // of you, which is the number that matters once a room has more
        // than one sheet.
        label: Text(
          plan == null
              ? 'Locations (${provider.avLocations.length})'
              : 'Locations (${plan.markers.length}'
                    '/${provider.avLocations.length} on this sheet)',
        ),
        onPressed: () => showLocationManager(context, provider),
      ),
      // How many captions are off the sheet, and the one way back.
      Builder(
        builder: (ctx) {
          final hidden = provider.avCabling.hiddenLabels.length;
          return OutlinedButton.icon(
            key: const ValueKey('plan_labels'),
            icon: const Icon(Icons.label_outline, size: 18),
            label: Text(
              hidden == 0 ? 'Labels' : 'Labels ($hidden hidden)',
            ),
            onPressed: hidden == 0
                ? null
                : () {
                    final back = provider.showAllCablingLabels();
                    _snack(
                      'Showing $back label${back == 1 ? '' : 's'} again.',
                    );
                  },
          );
        },
      ),
    ];

    // Lengths and projection: the scale first, since Measure and the drawn
    // throw both need it.
    final measuring = <Widget>[
      if (plan != null)
        FilterChip(
          key: const ValueKey('plan_set_scale'),
          avatar: const Icon(Icons.straighten, size: 18),
          label: Text(
            plan.pixelsPerFoot > 0
                ? 'Scale: ${plan.pixelsPerFoot.toStringAsFixed(1)} px/ft'
                : 'Set scale',
          ),
          tooltip: 'Draw a line over something of known length, then type '
              'how long it really is',
          selected: _tool == _PlanTool.scale,
          onSelected: (v) {
            setState(() {
              _tool = v ? _PlanTool.scale : _PlanTool.none;
              _scaleStart = null;
              _scaleHover = null;
            });
            if (v) {
              _snack(
                'Click one end of something whose length you know, then '
                'the other end.',
              );
            }
          },
        ),
      if (plan != null && plan.pixelsPerFoot > 0)
        FilterChip(
          key: const ValueKey('plan_measure'),
          avatar: const Icon(Icons.square_foot, size: 18),
          label: const Text('Measure'),
          tooltip: 'Click two points to measure between them',
          selected: _tool == _PlanTool.measure,
          onSelected: (v) {
            setState(() {
              _tool = v ? _PlanTool.measure : _PlanTool.none;
              _scaleStart = null;
              _scaleHover = null;
              _measureDone = false;
            });
            if (v) _snack('Click where to measure from, then where to.');
          },
        ),
      if (plan != null && plan.pixelsPerFoot > 0)
        FilterChip(
          key: const ValueKey('plan_room_walls'),
          avatar: const Icon(Icons.crop_square, size: 18),
          label: Text(_wallsLabel(plan)),
          tooltip: plan.walls == null
              ? 'Click two opposite corners of the room, then set its size '
                  'and ceiling height'
              : 'The room\'s walls and ceiling height',
          selected: _tool == _PlanTool.walls,
          onSelected: (v) {
            if (plan.walls != null && v) {
              _editWalls(provider, plan, plan.walls!.rect);
              return;
            }
            setState(() {
              _tool = v ? _PlanTool.walls : _PlanTool.none;
              _scaleStart = null;
              _scaleHover = null;
            });
            if (v) _snack('Click one corner of the room, then the opposite one.');
          },
        ),
      if (plan != null &&
          plan.devices.any((d) => d.showFov && deviceShapeHasFov(d.shape)))
        FilterChip(
          key: const ValueKey('plan_viewing_angles'),
          avatar: const Icon(Icons.change_history, size: 18),
          label: const Text('Viewing angles'),
          tooltip: 'Show or hide the cones, throws and viewing angles',
          selected: !_conesOff,
          onSelected: (v) => setState(() => _conesOff = !v),
        ),
      if (plan != null && plan.devices.any((d) => deviceShapeHasFov(d.shape)))
        OutlinedButton.icon(
          key: const ValueKey('plan_cone_list'),
          icon: const Icon(Icons.tune, size: 18),
          label: const Text('Throws and angles'),
          onPressed: () => _showConeList(provider, plan.id),
        ),
      if (plan != null &&
          plan.devices.where((d) => d.shape == 'projector').length > 1)
        OutlinedButton.icon(
          key: const ValueKey('plan_throw_distance'),
          icon: const Icon(Icons.settings_ethernet, size: 18),
          label: Text(
            'Throws (${plan.devices.where((d) => d.shape == 'projector').length})',
          ),
          onPressed: () => _editProjectorThrows(provider, plan.id),
        )
      else if (plan != null || provider.avThrowDistanceFt > 0)
        OutlinedButton.icon(
          key: const ValueKey('plan_throw_distance'),
          icon: const Icon(Icons.settings_ethernet, size: 18),
          label: Text(
            provider.avThrowDistanceFt > 0
                ? 'Throw ${formatFeetInches(provider.avThrowDistanceFt)}'
                : 'Throw distance',
          ),
          onPressed: () => _editThrowDistance(provider),
        ),
      if (plan != null)
        OutlinedButton.icon(
          key: const ValueKey('plan_room_light'),
          icon: const Icon(Icons.light_mode_outlined, size: 18),
          label: Text(
            provider.avRoomLightFc > 0
                ? 'Room light ${trimFeetInches(provider.avRoomLightFc)} fc · '
                      '${provider.avContrastTarget.round()}:1'
                : 'Room light',
          ),
          onPressed: () => _editRoomLight(provider),
        ),
      OutlinedButton.icon(
        key: const ValueKey('plan_projection_calculator'),
        icon: const Icon(Icons.calculate_outlined, size: 18),
        label: const Text('Projection calculator'),
        onPressed: () => _openProjectionCalculator(provider, plan, null),
      ),
    ];

    final output = <Widget>[
      if (plan != null)
        PopupMenuButton<String>(
          tooltip: 'Export the plan',
          onSelected: (v) => switch (v) {
            'layers' => _exportLayers(provider),
            'bw' => _exportPng(provider, monochrome: true),
            'plain' => _exportPng(provider, cones: false),
            _ => _exportPng(provider),
          },
          // The menu says how many files each of these writes, because
          // that decides whether it asks for a file or a folder: a room
          // with one sheet still writes one image, exactly as before.
          itemBuilder: (ctx) {
            final drawn = sheetsWorthDrawing(provider).length;
            final each = drawn > 1
                ? 'Every sheet ($drawn .png files)'
                : 'This view (.png)';
            final sheets = [
              ...sheetsWorthDrawing(provider),
              ?provider.activeFloorPlan,
            ];
            final angles = sheets.any(
              (s) => s.devices.any((d) => d.showFov),
            );
            return [
              PopupMenuItem(
                value: 'one',
                child: Text(angles ? '$each, with viewing angles' : each),
              ),
              // The same drawing with the cones, throws and angles left off,
              // for the trades who only need where things go.
              if (angles)
                PopupMenuItem(
                  key: const ValueKey('plan_export_plain'),
                  value: 'plain',
                  child: Text('$each, without viewing angles'),
                ),
              // The one that gets printed and marked up on a clipboard.
              // The runs carry a dash pattern as well as a color
              // precisely so this stays readable.
              PopupMenuItem(
                value: 'bw',
                child: Text(
                  drawn > 1
                      ? 'Every sheet, black & white for print (.png)'
                      : 'This view, black & white for print (.png)',
                ),
              ),
              // A drawing per trade: the network contractor gets the
              // network drawing, the AV contractor gets theirs.
              const PopupMenuItem(
                value: 'layers',
                child: Text('One image per sheet and cable type...'),
              ),
            ];
          },
          child: IgnorePointer(
            child: ElevatedButton.icon(
              icon: const Icon(Icons.image, size: 18),
              label: const Text('Export PNG'),
              onPressed: () {},
            ),
          ),
        ),
      PopupMenuButton<String>(
        key: const ValueKey('plan_report_menu'),
        tooltip: 'Export the location report',
        onSelected: (v) => switch (v) {
          'copy' => _copyReportText(provider),
          'pdf' => _previewReportPdf(provider),
          _ => _exportReport(provider, asXlsx: v == 'xlsx'),
        },
        itemBuilder: (ctx) => const [
          PopupMenuItem(
            value: 'pdf',
            child: Text('PDF with the drawings (preview)'),
          ),
          PopupMenuItem(
            value: 'xlsx',
            child: Text('Workbook with the drawings (.xlsx)'),
          ),
          PopupMenuItem(value: 'txt', child: Text('Plain text (.txt)')),
          PopupMenuItem(
            value: 'copy',
            child: Text('Copy text to clipboard'),
          ),
        ],
        child: IgnorePointer(
          child: ElevatedButton.icon(
            icon: const Icon(Icons.summarize, size: 18),
            label: const Text('Location report'),
            onPressed: () {},
          ),
        ),
      ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The sheet on the left, the exports pushed to the right.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // On a phone the title gives way to the fold buttons rather
              // than pushing them off the right edge at a larger text size.
              Flexible(
                flex: phone ? 1 : 0,
                fit: FlexFit.loose,
                child: Padding(
                  padding: EdgeInsets.only(top: _toolbarCollapsed ? 8 : 4),
                  child: PageTitle('Floor Plan', folded: _toolbarCollapsed),
                ),
              ),
              IconButton(
                key: const ValueKey('plan_toolbar_toggle'),
                tooltip: _toolbarCollapsed
                    ? 'Show the toolbar'
                    : 'Hide the toolbar for room to work',
                icon: Icon(
                  _toolbarCollapsed ? Icons.unfold_more : Icons.unfold_less,
                ),
                onPressed: () => setState(() => BarFolds.toggle('plan_toolbar')),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: FoldAllButtons(
                  page: 'plan',
                  ids: _foldIds,
                  onChanged: (folded) => setState(() {
                    if (!folded) _collapsedGroups.clear();
                  }),
                ),
              ),
              const SizedBox(width: 4),
              // iPhone: the groups go UNDER the title, full width - beside it
              // they were squeezed to a few pixels and drew as bare lines.
              if (!phone)
              Expanded(
                child: _toolbarCollapsed
                    ? const SizedBox.shrink()
                    : groups([('Sheet', sheet), ('Look', look)]),
              ),
              if (!_toolbarCollapsed && !phone) ...[
                const SizedBox(width: 16),
                line(output),
              ],
            ],
          ),
          if (!_toolbarCollapsed && phone) ...[
            const SizedBox(height: 4),
            groups([('Sheet', sheet), ('Look', look)]),
            const SizedBox(height: 8),
            line(output),
          ],
          if (!_toolbarCollapsed) ...[
            const SizedBox(height: 8),
            groups([
              ('Draw', drawing),
              ('Lists', lists),
              ('Measure and project', measuring),
            ]),
          ],
        ],
      ),
    );
  }

  // Scrolls when a large text or interface size makes it taller than the page.
  Widget _emptyState(AppStateProvider provider) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.map_outlined,
            size: 64,
            color: Theme.of(context).disabledColor,
          ),
          const SizedBox(height: 20),
          Text(
            'No floor plan imported yet.',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 10),
          const SizedBox(
            width: 480,
            child: Text(
              'Import the room\'s plan, then drag its locations onto it. Every '
              'device and jack field that names a location is placed with it, '
              'so the plan stays worth keeping without dragging each box on '
              'by hand.\n\nThe counts above and the location report work '
              'whether or not a plan is imported.',
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            icon: const Icon(Icons.image_outlined, size: 18),
            label: const Text('Import a floor plan'),
            onPressed: () => _importPlan(provider),
          ),
          const SizedBox(height: 10),
          // No architect's export, or none yet. A blank sheet is a working
          // drawing in its own right: the room laid out on plain paper with
          // its locations, its runs and its notation on it, and a scan dropped
          // in behind later if one ever turns up. Without this the page
          // insisted on a file before it would show anything at all.
          OutlinedButton.icon(
            key: const ValueKey('plan_blank_sheet'),
            icon: const Icon(Icons.note_add_outlined, size: 18),
            label: const Text('Start a blank sheet'),
            onPressed: () => provider.addFloorPlanSheet(name: 'Room layout'),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: 480,
            child: Text(
              'A blank sheet is plain paper in whatever color the sheet is '
              'set to. Import a plan onto it later and everything already '
              'placed stays where it is.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    ),
  );

  /// The plan itself: image, cable runs, location markers, callouts.
  Widget _plan(
    BuildContext context,
    AppStateProvider provider,
    AvFlowModel model,
    FloorPlan plan,
    CablingSchematic drawing,
  ) {
    // The IMAGE, and the SHEET it is mounted on: an architectural export draws
    // to its own border, so the key and the notes need paper of their own.
    // Everything on the drawing is in sheet coordinates — see
    // [AppStateProvider.setAvPlanMargins], which shifts the contents when a
    // left or top margin is added so nothing slides off the wall it was on.
    final size = _imageSize;
    final sheet = plan.sheetSize;
    // What the paper is for THIS frame, and therefore which way the ink goes.
    //
    // A sheet being drawn for print is ink on white whatever the paper is set
    // to: a black background is a black page out of a printer, and the
    // black-and-white export exists precisely so a sheet can be photocopied
    // and marked up on a clipboard. See [printSkin].
    final paper = _printMode ? const Color(0xFFFFFFFF) : plan.paper;
    final darkPaper = _printMode ? false : plan.paperIsDark;
    // Worked out once and handed to both the router and the captions, so the
    // line you see and the label beside it are dodging the same things.
    final obstacles = _planObstacles(provider, plan);
    // And once more for the key: the legend has to list the runs that are
    // actually drawn, in the color and dash pattern they are actually drawn
    // in, or it is a legend to a different sheet.
    final runs = _cableLayer == _kLayerOff
        ? const <_PlanRun>[]
        : _runsOnPlan(provider, plan, drawing, obstacles);
    // The captions dodge all of it — dots included, which the routes cannot —
    // so a run's label never lands on the name of the place it runs to.
    final keepClear = [...obstacles.dots.values, ...obstacles.always];
    // Laid out here rather than in paint(): the boxes are what the drag
    // targets below sit on, so the label somebody grabs is the one they can
    // see. A label being dragged right now carries the live offset, so it
    // follows the cursor without a provider write per pointer event.
    final captions = _planCaptions(
      runs: runs,
      keepClear: keepClear,
      nudges: {
        for (final e in plan.runLabelOffsets.entries) e.key: e.value,
        if (_labelDragKey.isNotEmpty)
          _labelDragKey: plan.labelOffsetFor(_labelDragKey) + _labelDrag,
      },
      // The ink follows the PAPER, not the app theme: what is printed on the
      // sheet has to read against the sheet, and the sheet is black by default
      // whichever way the app is set. A run label picked from the theme was
      // black ink on black paper for anybody working in light mode.
      dark: darkPaper,
      style: plan.styleFor(PlanTextKind.wiring),
      hiddenLabels: provider.avCabling.hiddenLabels,
    );

    return SizedBox(
      width: sheet.width,
      height: sheet.height,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // The runs are handed over with the tap: they were just routed for
        // this frame, and a lattice search is not something to repeat to find
        // out what was clicked.
        onTapUp: (details) =>
            _onPlanTap(provider, details.localPosition, drawing, runs),
        // Drawing and dragging notation. Only wired up while the tool is on,
        // so an ordinary visit still pans the sheet with the same gesture.
        onPanStart: _tool == _PlanTool.notation
            ? (d) => _noteDragStart(plan, d.localPosition)
            : null,
        onPanUpdate: _tool == _PlanTool.notation
            ? (d) => _noteDragUpdate(provider, plan, d)
            : null,
        onPanEnd: _tool == _PlanTool.notation
            ? (_) => _noteDragEnd(provider, plan)
            : null,
        child: MouseRegion(
          onHover: (_tool == _PlanTool.scale ||
                      _tool == _PlanTool.walls ||
                      (_tool == _PlanTool.measure && !_measureDone)) &&
                  _scaleStart != null
              ? (e) {
                  _scaleHover = e.localPosition;
                  _dragTick.value++;
                }
              : null,
          child: Stack(
          children: [
            // The paper: the image's own area plus whatever blank space has
            // been added round it, in one color so the margin cannot be told
            // from the sheet in the exported PNG.
            Container(
              width: sheet.width,
              height: sheet.height,
              // The paper. A sheet with a drawing wants something near-white
              // behind it — an architect's export is black ink on nothing and
              // a transparent PNG would read as a hole — but a BLANK sheet is
              // nothing but paper, and a full white rectangle in a dark room
              // is what people turn the lights on for. So the default follows
              // the theme, and a room that wants its own says so.
              color: paper,
            ),
            Positioned(
              left: plan.margins.left,
              top: plan.margins.top,
              width: size.width,
              height: size.height,
              // Three states, and only one of them is a problem. A sheet
              // with a drawing shows it. A sheet that never had one is BLANK
              // PAPER — the room laid out on nothing, which is what you want
              // before the architect's PDF turns up and is how the room
              // presets ship. A sheet whose image has gone missing is the
              // only one that gets a message, and it earns it.
              // Its own layer, so a drag tick does not redraw the plan image.
              child: _image != null
                  ? RepaintBoundary(
                      child: Image(image: _image!, fit: BoxFit.fill))
                  : plan.hasImage
                      ? Center(
                          child: Text(
                            'The plan image could not be found at\n'
                            '$_imagePath',
                            textAlign: TextAlign.center,
                          ),
                        )
                      : const SizedBox.shrink(),
            ),
            // Under the markers: a run ends AT a location, so the dot it lands
            // on should sit on top of it rather than the line crossing over.
            if (_cableLayer != _kLayerOff)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _PlanCablePainter(
                      runs: runs,
                      captions: captions,
                      keepClear: keepClear,
                      // Against the paper — see the captions above.
                      dark: darkPaper,
                      style: plan.styleFor(PlanTextKind.wiring),
                    ),
                  ),
                ),
              ),
            // The room's walls, under everything placed in the room.
            if (plan.walls != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                  child: CustomPaint(
                    key: const ValueKey('plan_walls'),
                    painter: _WallsPainter(
                      walls: plan.walls!,
                      pixelsPerFoot: plan.pixelsPerFoot,
                      ink: darkPaper
                          ? const Color(0xDDFFFFFF)
                          : const Color(0xDD263238),
                    ),
                  ),
                  ),
                ),
              ),
            // Under the markers, so a cone never hides what it points from.
            if (plan.devices.isNotEmpty)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: () {
                      final shown = _shownDevices(plan);
                      final pair = _squarePair(shown);
                      return PlanDeviceFovPainter(
                        devices: shown,
                        dragId: _deviceDragId,
                        drag: _deviceDrag,
                        squareScreenId: pair?.screen.id ?? '',
                        squareProjectorId: pair?.projector.id ?? '',
                        showCones: !_hideCones && !_conesOff,
                        lumens: _projectorLumens(provider, shown),
                        throwRanges: _projectorThrows(provider, shown),
                        nits: _faceNits(provider, plan, shown),
                        roomLightFc: provider.avRoomLightFc,
                        contrast: provider.avContrastTarget,
                        pixelsPerFoot: plan.pixelsPerFoot,
                      );
                    }(),
                  ),
                ),
              ),
            // Only the locations dropped on THIS sheet. A room's locations
            // belong to the room; where they are drawn belongs to the drawing.
            for (final location in provider.avLocations)
              if (plan.markerFor(location.id) != null)
                _locationMarker(
                  context,
                  provider,
                  model,
                  plan,
                  location,
                  plan.markerFor(location.id)! +
                      (_markerDragId == location.id
                          ? _markerDrag
                          : Offset.zero),
                ),
            for (final callout in plan.callouts)
              _calloutMarker(context, provider, model, plan, callout),
            for (final device in _shownDevices(plan))
              _deviceMarker(provider, plan, device),
            // Over the markers: notation is a mark-up ON the drawing, and an
            // arrow that disappeared behind a location dot would be pointing
            // at nothing anybody can see.
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: PlanAnnotationPainter(
                    notes: plan.annotations,
                    draft: _draft,
                    selectedId: _tool == _PlanTool.notation
                        ? _selectedNoteId
                        : '',
                  ),
                ),
              ),
            ),
            // The captions are painted, so this is what makes them grabbable:
            // an invisible pad over each block. Invisible on purpose — it must
            // not turn up in the exported sheet, and the label under it is
            // already the thing you can see.
            for (final caption in captions)
              _labelDragTarget(provider, plan, caption),
            // The selected run's bends, over everything the run is drawn over.
            // Not in the export: nothing is selected on a sheet being written
            // to a file, because the tab clears the selection before it
            // captures — see [_captureCableLayers].
            ..._bendHandles(provider, plan, runs),
            // Last, so nothing is drawn over it. INSIDE the boundary that gets
            // captured, which is the whole point: the exported PNG and the
            // sheet in the workbook carry the key with them, instead of being
            // a marked-up drawing whose marks nobody can read.
            if (!plan.keyHidden)
              _keyPanel(context, provider, model, plan, runs),
            // The line being drawn to set the scale. Only while the tool is
            // on, so it never reaches an export.
            // Measuring or setting the scale: a click is a point on the
            // line, never a device, place or label under it. The taps still
            // reach the sheet's own handler above.
            if (_tool == _PlanTool.scale ||
                _tool == _PlanTool.measure ||
                _tool == _PlanTool.walls ||
                _tool == _PlanTool.viewer)
              const Positioned.fill(
                key: ValueKey('plan_measure_cover'),
                child: AbsorbPointer(),
              ),
            if (_tool == _PlanTool.walls && _scaleStart != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _WallsPainter(
                      walls: PlanWalls(
                        rect: Rect.fromPoints(
                          _scaleStart!,
                          _scaleHover ?? _scaleStart!,
                        ),
                      ),
                      pixelsPerFoot: plan.pixelsPerFoot,
                      ink: const Color(0xFFFFC107),
                      preview: true,
                    ),
                  ),
                ),
              ),
            if ((_tool == _PlanTool.scale || _tool == _PlanTool.measure) &&
                _scaleStart != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _ScaleLinePainter(
                      start: _scaleStart!,
                      end: _scaleHover ?? _scaleStart!,
                      pixelsPerFoot: _tool == _PlanTool.measure
                          ? plan.pixelsPerFoot
                          : 0,
                    ),
                  ),
                ),
              ),
            // Readable from: the readable range of the screen or display
            // being checked for the content picked, where each other kind
            // of content stops reading, and the seat picked.
            if (_tool == _PlanTool.viewer)
              if (_readableCheck(plan) case final c?)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      key: const ValueKey('plan_readable_range'),
                      painter: _ReadablePainter(
                        center: c.device.pos,
                        rotation: c.device.rotation,
                        readable: _readingContent.reach(c.heightFt) *
                            plan.pixelsPerFoot,
                        rings: [
                          for (final r in ReadingContent.values)
                            if (r != _readingContent)
                              (
                                r.reach(c.heightFt) * plan.pixelsPerFoot,
                                r.short,
                              ),
                        ],
                        watchable: farthestWatcher(c.heightFt) *
                            plan.pixelsPerFoot,
                        spot: _viewerSpot,
                        label: c.result == null
                            ? ''
                            : '${feetAndCm(c.distanceFt)} · '
                                '${c.result!.label}',
                        ok: c.result?.ok ?? false,
                      ),
                    ),
                  ),
                ),
          ],
        ),
        ),
      ),
    );
  }

  // --- the key --------------------------------------------------------------

  /// The legend, drawn ON the sheet: what the marker icons mean, which cable
  /// each line is, what the callouts point at, and what the mark-up colors
  /// were used for.
  ///
  /// It lives inside the captured [RepaintBoundary] deliberately. A plan
  /// exported as a PNG and mailed to a contractor is read away from this app,
  /// and every convention on it — a ceiling icon, a dashed line, a squiggle
  /// leaving the page, a red arrow — means nothing on its own. A key that is
  /// only on screen is a key nobody who needs it ever sees.
  Widget _keyPanel(
    BuildContext context,
    AppStateProvider provider,
    AvFlowModel model,
    FloorPlan plan,
    List<_PlanRun> runs,
  ) {
    // The key is printed ON the sheet and exported with it, so it reads
    // against the paper rather than against the app theme — and against white
    // when the sheet is being drawn for print.
    final dark = !_printMode && plan.paperIsDark;

    // Only the surfaces actually on this sheet: a legend listing all ten zones
    // when the drawing shows three is a legend people stop reading.
    final zones = <RoomZone>[];
    for (final location in provider.avLocations) {
      if (plan.markerFor(location.id) == null) continue;
      if (zones.contains(location.zone)) continue;
      zones.add(location.zone);
    }
    zones.sort(
      (a, b) => RoomZone.values.indexOf(a).compareTo(RoomZone.values.indexOf(b)),
    );

    // One line per run, deduplicated: the same cable drawn on three legs is
    // one entry, not three.
    final cables = <String, _PlanRun>{};
    for (final run in runs) {
      cables.putIfAbsent(run.label, () => run);
    }

    // The mark-up colors in use, with what was written in them.
    final notes = <int, List<String>>{};
    for (final a in plan.annotations) {
      notes.putIfAbsent(a.color, () => []);
      if (a.text.trim().isNotEmpty) notes[a.color]!.add(a.text.trim());
    }

    // One row per device name, with how many of it are on this sheet.
    final devices = <String, ({PlanDevice first, int count})>{};
    for (final d in plan.devices) {
      final had = devices[d.deviceKey];
      devices[d.deviceKey] = (
        first: had?.first ?? d,
        count: (had?.count ?? 0) + 1,
      );
    }
    // One row per shape in its own color, and one for each device given a
    // color of its own.
    final cones = <String, (Color, String)>{};
    for (final d in plan.devices) {
      if (!d.showFov || !deviceShapeHasFov(d.shape)) continue;
      final what = deviceFovLabel(d.shape);
      if (d.coneColor == 0) {
        cones['shape:${d.shape}'] = (
          d.fovColor,
          '$what - ${kCablingDeviceShapes[d.shape]?.label ?? d.shape}',
        );
      } else {
        cones['device:${d.id}'] = (d.fovColor, '$what - ${d.label}');
      }
    }

    final bool empty = zones.isEmpty &&
        cables.isEmpty &&
        plan.callouts.isEmpty &&
        notes.isEmpty &&
        devices.isEmpty;
    if (empty) return const SizedBox.shrink();

    final at = plan.keyPos + (_keyDrag ?? Offset.zero);

    return Positioned(
      left: at.dx,
      top: at.dy,
      width: _kPlanKeyWidth,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (_) => setState(() => _keyDrag = Offset.zero),
        onPanUpdate: (d) {
          _keyDrag = (_keyDrag ?? Offset.zero) + d.delta;
          _dragTick.value++;
        },
        onPanEnd: (_) {
          final moved = _keyDrag ?? Offset.zero;
          setState(() => _keyDrag = null);
          if (moved == Offset.zero) return;
          // Kept on the sheet: a key dragged off the top-left corner is a key
          // that is not in the exported image either.
          provider.updateAvFloorPlan(
            plan.copyWith(
              // Clamped to the SHEET, not to the image: the blank margin is
              // exactly where a key is supposed to end up.
              keyPos: Offset(
                (plan.keyPos.dx + moved.dx).clamp(
                  0.0,
                  math.max(0.0, plan.sheetSize.width - _kPlanKeyWidth),
                ),
                (plan.keyPos.dy + moved.dy).clamp(
                  0.0,
                  math.max(0.0, plan.sheetSize.height - 60),
                ),
              ),
            ),
          );
        },
        onPanCancel: () => setState(() => _keyDrag = null),
        child: MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: Container(
            decoration: BoxDecoration(
              color: dark ? const Color(0xF21B2026) : const Color(0xF2FAFAFA),
              border: Border.all(
                color: dark ? const Color(0xFF3A424C) : const Color(0xFF9E9E9E),
                width: 1.2,
              ),
              borderRadius: BorderRadius.circular(4),
            ),
            padding: const EdgeInsets.all(9),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'KEY - ${plan.name}'.toUpperCase(),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                          color: dark ? Colors.white : Colors.black87,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    // Not in the captured image is the point of hiding it, so
                    // the control is on the toolbar rather than here — see
                    // [_toolbar]. This is only the drag handle hint.
                    Icon(
                      Icons.drag_indicator,
                      size: 13,
                      color: dark ? Colors.white38 : Colors.black26,
                    ),
                  ],
                ),
                if (zones.isNotEmpty) ...[
                  _keyHeading('Mounting surface', dark),
                  for (final zone in zones)
                    _keyRow(
                      dark,
                      leading: Icon(
                        kRoomZoneIcons[zone] ?? Icons.place,
                        size: 13,
                        color: dark ? Colors.white70 : Colors.black87,
                      ),
                      text: kRoomZoneLabels[zone] ?? zone.name,
                    ),
                ],
                if (devices.isNotEmpty) ...[
                  _keyHeading('Devices', dark),
                  for (final e in devices.values.take(_kPlanKeyMaxRows))
                    _keyRow(
                      dark,
                      leading: Icon(
                        cablingDeviceIcon(e.first.shape),
                        size: 13,
                        color: dark ? Colors.white70 : Colors.black87,
                      ),
                      text: e.count == 1
                          ? e.first.label
                          : '${e.first.label} (${e.count})',
                    ),
                  if (devices.length > _kPlanKeyMaxRows)
                    _keyMore(dark, devices.length - _kPlanKeyMaxRows),
                  for (final (color, text) in cones.values)
                    _keyRow(
                      dark,
                      leading: Container(
                        width: _kPlanKeySwatch,
                        height: 8,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.35),
                          border: Border.all(color: color),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      text: text,
                    ),
                ],
                if (cables.isNotEmpty) ...[
                  _keyHeading('Cable runs', dark),
                  for (final run in cables.values.take(_kPlanKeyMaxRows))
                    _keyRow(
                      dark,
                      leading: SizedBox(
                        width: _kPlanKeySwatch,
                        height: 12,
                        child: CustomPaint(
                          painter: _RunSpecimenPainter(
                            color: run.color,
                            style: run.style,
                            offSheet: run.offSheet,
                          ),
                        ),
                      ),
                      text: run.label,
                    ),
                  _keyRow(
                    dark,
                    leading: SizedBox(
                      width: _kPlanKeySwatch,
                      height: 12,
                      child: CustomPaint(
                        painter: _RunSpecimenPainter(
                          color: dark ? Colors.white70 : Colors.black54,
                          style: RunLineStyle.solid,
                          offSheet: true,
                        ),
                      ),
                    ),
                    text: 'Continues off this sheet',
                  ),
                  if (cables.length > _kPlanKeyMaxRows)
                    _keyMore(dark, cables.length - _kPlanKeyMaxRows),
                ],
                if (plan.callouts.isNotEmpty) ...[
                  _keyHeading('Callouts', dark),
                  for (final c in plan.callouts.take(_kPlanKeyMaxRows))
                    _keyRow(
                      dark,
                      leading: CircleAvatar(
                        radius: 7,
                        backgroundColor: const Color(0xFFD84315),
                        child: Text(
                          c.tag,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 8,
                          ),
                        ),
                      ),
                      text: [
                        if (_calloutSubtitle(model, c).isNotEmpty)
                          _calloutSubtitle(model, c),
                        if (c.workbookSheet.isNotEmpty)
                          'see ${c.workbookSheet}'
                              '${c.workbookRef.isEmpty ? '' : ' · ${c.workbookRef}'}',
                        if (c.note.isNotEmpty) c.note,
                      ].join(' - '),
                    ),
                  if (plan.callouts.length > _kPlanKeyMaxRows)
                    _keyMore(dark, plan.callouts.length - _kPlanKeyMaxRows),
                ],
                if (notes.isNotEmpty) ...[
                  _keyHeading('Notation', dark),
                  for (final e in notes.entries.take(_kPlanKeyMaxRows))
                    _keyRow(
                      dark,
                      leading: Container(
                        width: _kPlanKeySwatch,
                        height: 8,
                        decoration: BoxDecoration(
                          color: Color(e.value.isEmpty ? e.key : e.key),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      text: e.value.isEmpty
                          ? 'Mark-up'
                          : e.value.toSet().join(' · '),
                    ),
                  if (notes.length > _kPlanKeyMaxRows)
                    _keyMore(dark, notes.length - _kPlanKeyMaxRows),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _keyHeading(String text, bool dark) => Padding(
    padding: const EdgeInsets.only(top: 7, bottom: 2),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 8.5,
        fontWeight: FontWeight.bold,
        letterSpacing: 0.6,
        color: dark ? Colors.white54 : Colors.black45,
      ),
    ),
  );

  /// The line that owns up to a section being longer than the panel.
  ///
  /// A key clipped at the bottom of the sheet is worse than a short one: it
  /// looks complete and is not. The full list is in the location report, which
  /// is where a sheet with forty runs on it has to be read from anyway.
  Widget _keyMore(bool dark, int hidden) => Padding(
    padding: const EdgeInsets.only(top: 1),
    child: Text(
      '+$hidden more - see the location report',
      style: TextStyle(
        fontSize: 8.5,
        fontStyle: FontStyle.italic,
        color: dark ? Colors.white54 : Colors.black45,
      ),
    ),
  );

  Widget _keyRow(bool dark, {required Widget leading, required String text}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: _kPlanKeySwatch,
              child: Center(child: leading),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 9.5,
                  color: dark ? Colors.white : Colors.black87,
                ),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );

  // --- cable runs over the plan ---------------------------------------------

  /// Where each location sits ON THIS SHEET, keyed the way the cabling drawing
  /// names its boxes so a bundle can be looked up straight against it.
  ///
  /// A sheet only knows about the locations somebody dropped on IT — see
  /// [FloorPlan.markers]. That is what makes a second sheet a second drawing
  /// rather than a second copy of the first.
  Map<String, Offset> _markersOn(FloorPlan? plan) => {
    if (plan != null)
      for (final e in plan.markers.entries) 'loc:${e.key}': e.value,
  };

  /// The bends [runId] is drawn with right now: what the sheet has stored,
  /// with the bend under the pointer moved to where the pointer has it.
  ///
  /// A dragged bend is snapped square with its neighbors as it comes close to
  /// them, because cable in a building runs along walls and trays, and hitting
  /// an exact right angle by dragging a dot is a thing nobody can do.
  List<Offset> _bendsOf(
    FloorPlan plan,
    String runId,
    Offset from,
    Offset to,
    List<Rect> keepOut,
  ) {
    final stored = plan.waypointsFor(runId);
    if (runId != _bendRunId || _bendIndex < 0 || _bendIndex >= stored.length) {
      return stored;
    }
    final next = List<Offset>.from(stored);
    final neighbors = <Offset>[
      if (_bendIndex == 0) from else next[_bendIndex - 1],
      if (_bendIndex == next.length - 1) to else next[_bendIndex + 1],
    ];
    next[_bendIndex] = pushOutOfRects(
      snapToRightAngle(next[_bendIndex] + _bendDelta, neighbors),
      keepOut,
    );
    return next;
  }

  /// The runs the cabling drawing knows about, resolved onto this sheet and
  /// routed clear of everything already printed on it.
  ///
  /// Only runs whose BOTH ends are on THIS sheet can be drawn — a line to a
  /// location that is not on the plan would have to point somewhere arbitrary,
  /// and a plan that invents where cable goes is worse than one that leaves it
  /// out. [_unplacedRunCount] says how many were left out, so the omission is
  /// visible rather than silent.
  List<_PlanRun> _runsOnPlan(
    AppStateProvider provider,
    FloorPlan plan,
    CablingSchematic drawing,
    ({Map<String, Rect> dots, List<Rect> always}) obstacles,
  ) {
    final placed = _markersOn(plan);

    final drawable = [
      for (final b in drawing.bundles)
        if (placed.containsKey(b.fromBoxId) &&
            placed.containsKey(b.toBoxId) &&
            _layerMatches(b.cableType))
          b,
    ];

    // Runs sharing a pair of markers are fanned apart, the same way the
    // cabling drawing fans them, so six Cat 6a and five Cat 5e between the
    // same two places read as two pulls.
    final byEdge = <String, List<CablingBundle>>{};
    for (final b in drawable) {
      final ends = [b.fromBoxId, b.toBoxId]..sort();
      byEdge.putIfAbsent('${ends[0]}|${ends[1]}', () => []).add(b);
    }
    final lanes = <String, double>{};
    final edgeOf = <String, String>{};
    for (final e in byEdge.entries) {
      for (int i = 0; i < e.value.length; i++) {
        lanes[e.value[i].id] =
            (i - (e.value.length - 1) / 2) * kCablingLaneStep;
        edgeOf[e.value[i].id] = e.key;
      }
    }
    // The dash pattern comes off the CABLE, not the lane, so this sheet, the
    // cabling drawing and both keys strike a Cat 6a the same way — and so the
    // black-and-white print still tells the pulls apart.
    final styles = drawing.bundleLineStyles;

    return [
      for (final b in drawable)
        (
          id: b.id,
          edgeKey: edgeOf[b.id] ?? b.id,
          route: _routeOnPlan(
            from: placed[b.fromBoxId]!,
            to: placed[b.toBoxId]!,
            lane: lanes[b.id] ?? 0,
            bends: _bendsOf(
              plan,
              b.id,
              placed[b.fromBoxId]!,
              placed[b.toBoxId]!,
              [...obstacles.dots.values, ...obstacles.always],
            ),
            // The two dots this run LANDS on are not obstacles to it: it has
            // to reach them. Everything else on the sheet still is — including
            // the names under those two dots.
            obstacles: [
              for (final e in obstacles.dots.entries)
                if (e.key != b.fromBoxId && e.key != b.toBoxId) e.value,
              ...obstacles.always,
            ],
          ),
          color: Color(b.color),
          label: b.label,
          style: styles[b.id] ?? RunLineStyle.solid,
          offSheet: drawing.isOffSheet(b),
          fromLabel: b.fromLabel,
          toLabel: b.toLabel,
          fromDot: obstacles.dots[b.fromBoxId],
          toDot: obstacles.dots[b.toBoxId],
        ),
      ..._offSheetRuns(provider, plan, drawing, placed),
    ];
  }

  /// The runs with ONE end on this sheet, drawn as a squiggle leaving the page.
  ///
  /// A pull to the IDF is the ordinary case of this and the reason it exists:
  /// the telecom room is not somewhere that can be marked on a plan of one
  /// teaching space, so the run used to be counted in the "not on this sheet"
  /// warning and drawn nowhere. A line that stops at the border reads as a
  /// cable that stops at the border, so it leaves as a break symbol, labeled
  /// with where it is going.
  List<_PlanRun> _offSheetRuns(
    AppStateProvider provider,
    FloorPlan plan,
    CablingSchematic drawing,
    Map<String, Offset> placed,
  ) {
    final out = <_PlanRun>[];
    // Fanned by how many have already left the same marker, so three runs out
    // of one rack do not become one thick squiggle.
    final leaving = <String, int>{};

    for (final b in drawing.bundles) {
      if (!_layerMatches(b.cableType)) continue;
      final bool fromHere = placed.containsKey(b.fromBoxId);
      final bool toHere = placed.containsKey(b.toBoxId);
      if (fromHere == toHere) continue; // both on the sheet, or neither

      final String hereId = fromHere ? b.fromBoxId : b.toBoxId;
      final String awayId = fromHere ? b.toBoxId : b.fromBoxId;
      final Offset at = placed[hereId]!;
      final int index = leaving.update(hereId, (n) => n + 1, ifAbsent: () => 0);

      out.add((
        id: '${b.id}$_kOffSheetSuffix',
        // Its own caption block, keyed on the marker it leaves and where it is
        // going, so every run out of the rack to the IDF is captioned once.
        edgeKey: 'off|$hereId|$awayId',
        route: _offSheetStub(at, plan, index),
        color: Color(b.color),
        label: '${b.label} → ${drawing.boxById(awayId)?.label ?? 'off sheet'}',
        style: drawing.bundleLineStyles[b.id] ?? RunLineStyle.solid,
        offSheet: true,
        fromLabel: '',
        toLabel: '',
        fromDot: locationDotBounds(at),
        toDot: null,
      ));
    }
    return out;
  }

  /// A short stub from [at] towards the nearest edge of the sheet, stepped
  /// sideways by [index] so several leaving the same place stay apart.
  List<Offset> _offSheetStub(Offset at, FloorPlan plan, int index) {
    final size = plan.sheetSize;
    // Whichever border is closest — a run leaving the room should head for the
    // way out, not across the drawing to the far side of it.
    final distances = <Offset, double>{
      const Offset(-1, 0): at.dx,
      const Offset(1, 0): size.width - at.dx,
      const Offset(0, -1): at.dy,
      const Offset(0, 1): size.height - at.dy,
    };
    var direction = const Offset(1, 0);
    var best = double.infinity;
    distances.forEach((d, distance) {
      if (distance < best) {
        best = distance;
        direction = d;
      }
    });

    const length = 64.0;
    final normal = Offset(-direction.dy, direction.dx) * (index * 14.0);
    final start = at + normal;
    final reach = math.min(length, math.max(28.0, best - 6));
    return [start, start + direction * reach];
  }

  /// One run's path: fanned onto its lane, then stepped around whatever is
  /// printed between its two ends.
  List<Offset> _routeOnPlan({
    required Offset from,
    required Offset to,
    required double lane,
    required List<Rect> obstacles,
    List<Offset> bends = const [],
  }) {
    var a = from;
    var b = to;
    final d = b - a;
    final length = d.distance;
    if (length > 0 && lane != 0) {
      final normal = Offset(-d.dy / length, d.dx / length) * lane;
      a += normal;
      b += normal;
    }
    // Bends dragged onto this sheet say which way the cable actually goes,
    // which is a fact about the building rather than about the geometry. The
    // router still keeps each leg off what is printed.
    if (bends.isNotEmpty) return routeThrough([a, ...bends, b], obstacles);
    // A straight line when nothing is in the way, which is the common case and
    // the one a cabling sheet reads best.
    return latticeRoute(a, b, obstacles) ?? [a, b];
  }

  /// Everything already printed on the sheet that a cable run should go round,
  /// split by whether a run may cross it to reach its own end.
  ///
  ///   * [dots] are the location markers, keyed the way the runs name their
  ///     ends. A run has to REACH the two it joins, so those two come out of
  ///     the list for that run — otherwise there is no way in.
  ///
  ///   * [always] is everything no run may cross whatever it is doing: the
  ///     names under the dots and the callouts. The name is what makes the dot
  ///     mean anything, and a run coming in sideways across the label of the
  ///     very place it runs to is the drawing rubbing out its own caption on
  ///     the last few pixels of the pull.
  ({Map<String, Rect> dots, List<Rect> always}) _planObstacles(
    AppStateProvider provider,
    FloorPlan plan,
  ) {
    final dots = <String, Rect>{};
    final always = <Rect>[];
    for (final e in plan.markers.entries) {
      final location = provider.avLocationById(e.key);
      if (location == null) continue;
      dots['loc:${e.key}'] = locationDotBounds(e.value);
      final label = locationLabelBounds(e.value, location.name);
      if (label != null) always.add(label);
    }
    for (final c in plan.callouts) {
      always.add(
        Rect.fromCenter(
          center: c.pos,
          width: kCalloutMarkerRadius * 2 + 6,
          height: kCalloutMarkerRadius * 2 + 6,
        ),
      );
    }
    return (dots: dots, always: always);
  }

  bool _layerMatches(String cableType) =>
      _cableLayer == _kLayerAll || _cableLayer == cableType;

  /// The color keys every run of [cableType] is filed under.
  ///
  /// Plural because a cable type can be pulled under more than one category —
  /// AV Cat 6a and network Cat 6a are two different pulls the key colors
  /// apart — while this bar has ONE chip for "Cat 6a". Recoloring the chip
  /// means the layer being looked at, so it takes both.
  Set<String> _colorKeysFor(CablingSchematic drawing, String cableType) => {
    for (final b in drawing.bundles)
      if (b.cableType == cableType) cablingColorKey(b),
  };

  Future<void> _pickCableTypeColor(
    AppStateProvider provider,
    CablingSchematic drawing,
    ({String type, Color color}) layer,
  ) async {
    final picked = await showColorWheelDialog(
      context,
      initial: layer.color,
      title: 'Color for ${layer.type}',
    );
    if (picked == null) return;
    provider.setCablingTypeColor(
      _colorKeysFor(drawing, layer.type),
      picked.toARGB32(),
    );
  }

  /// What the writing on this sheet is printed in — a plate and an ink per
  /// kind of label.
  ///
  /// One dialog for all three because they are read against each other: the
  /// point of giving the runs a yellow plate is that the location names are
  /// white, and choosing them on separate screens is choosing them blind.
  Future<void> _showLabelColorDialog(
    AppStateProvider provider,
    FloorPlan plan,
  ) async {
    await showMovableDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          // Read live off the provider so the sheet behind the dialog and the
          // swatches in it cannot disagree.
          final sheet = provider.avFloorPlanById(plan.id) ?? plan;
          final theme = Theme.of(ctx);

          Future<void> pick(
            PlanTextKind kind, {
            required bool background,
          }) async {
            final style = sheet.styleFor(kind);
            final fallback = _defaultLabelColors(kind, onDarkPaper: sheet.paperIsDark);
            final picked = await showColorWheelDialog(
              ctx,
              initial: background
                  ? planLabelBackground(style, fallback.background)
                  : planLabelInk(style, fallback.ink),
              title: background
                  ? 'Background for ${kPlanTextKindLabels[kind]?.toLowerCase()}'
                  : 'Text color for '
                      '${kPlanTextKindLabels[kind]?.toLowerCase()}',
            );
            if (picked == null) return;
            provider.setAvPlanLabelStyle(
              plan.id,
              kind,
              background
                  ? style.copyWith(background: picked.toARGB32())
                  : style.copyWith(ink: picked.toARGB32()),
            );
            setLocal(() {});
          }

          Widget swatch(
            PlanTextKind kind, {
            required bool background,
          }) {
            final style = sheet.styleFor(kind);
            final fallback = _defaultLabelColors(kind, onDarkPaper: sheet.paperIsDark);
            final color = background
                ? planLabelBackground(style, fallback.background)
                : planLabelInk(style, fallback.ink);
            return Tooltip(
              message: background ? 'Background' : 'Text',
              child: InkWell(
                onTap: () => pick(kind, background: background),
                child: Container(
                  width: 46,
                  height: 28,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: theme.dividerColor),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    background
                        ? Icons.format_color_fill
                        : Icons.text_fields,
                    size: 13,
                    // Whichever of black or white can be seen on it.
                    color: ThemeData.estimateBrightnessForColor(color) ==
                            Brightness.dark
                        ? Colors.white70
                        : Colors.black54,
                  ),
                ),
              ),
            );
          }

          return AlertDialog(
            title: const Text('Label colors on this sheet'),
            content: SizedBox(
              width: 470,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'An architectural plan is a line drawing, and text dropped '
                    'straight onto one lands on a wall. Every label is printed '
                    'on a plate; this is what color that plate and the words '
                    'on it are, on ${sheet.name}.',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  for (final kind in PlanTextKind.values)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  kPlanTextKindLabels[kind] ?? kind.name,
                                  style: theme.textTheme.titleSmall,
                                ),
                                Text(
                                  _labelKindHint(kind),
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          // Painted the way it will actually print, so the
                          // decision is made on the thing rather than on two
                          // squares of color.
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: planLabelBackground(
                                sheet.styleFor(kind),
                                _defaultLabelColors(kind, onDarkPaper: sheet.paperIsDark).background,
                              ),
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(color: theme.dividerColor),
                            ),
                            child: Text(
                              kind == PlanTextKind.callout ? '1' : 'Sample',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: planLabelInk(
                                  sheet.styleFor(kind),
                                  _defaultLabelColors(kind, onDarkPaper: sheet.paperIsDark).ink,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          swatch(kind, background: true),
                          const SizedBox(width: 6),
                          swatch(kind, background: false),
                          IconButton(
                            icon: const Icon(Icons.restart_alt, size: 18),
                            tooltip: 'Back to the standard colors',
                            onPressed: sheet.styleFor(kind).isDefault
                                ? null
                                : () {
                                    provider.setAvPlanLabelStyle(
                                      plan.id,
                                      kind,
                                      PlanLabelStyle.unset,
                                    );
                                    setLocal(() {});
                                  },
                          ),
                        ],
                      ),
                    ),
                  Text(
                    'Standard colors follow the light or dark drawing they '
                    'are on. A color set here is used on both.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.disabledColor,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Done'),
              ),
            ],
          );
        },
      ),
    );
    if (mounted) setState(() {});
  }

  /// What each kind of label is printed in when the sheet says nothing — the
  /// same figures the markers and the painter fall back to.
  ({Color background, Color ink}) _defaultLabelColors(
    PlanTextKind kind, {
    required bool onDarkPaper,
  }) {
    // Against the PAPER, not the app theme: this is what the sheet prints, and
    // the sheet is the same color in either theme.
    final dark = onDarkPaper;
    return switch (kind) {
      PlanTextKind.location => (
        background: const Color(0xD9FFFFFF),
        ink: Colors.black87,
      ),
      PlanTextKind.callout => (
        background: const Color(0xFFD84315),
        ink: Colors.white,
      ),
      PlanTextKind.wiring => (
        background: dark ? const Color(0xE6202428) : const Color(0xE6FFFFFF),
        ink: dark ? Colors.white : Colors.black87,
      ),
    };
  }

  String _labelKindHint(PlanTextKind kind) => switch (kind) {
    PlanTextKind.location => 'The name plate under each location dot.',
    PlanTextKind.callout => 'The numbered markers and their tags.',
    PlanTextKind.wiring => 'Cable counts and what each run lands on.',
  };

  /// The cable types this sheet could show, in the order the drawing lists
  /// them, each with the color it is drawn in.
  List<({String type, Color color})> _cableLayers(
    AppStateProvider provider,
    FloorPlan? plan,
    CablingSchematic drawing,
  ) {
    final placed = _markersOn(plan).keys.toSet();
    final seen = <String, Color>{};
    for (final b in drawing.bundles) {
      // ONE end is enough: a run with the other end off the sheet is drawn as
      // a squiggle leaving the page, so its cable belongs on the layer bar.
      if (!placed.contains(b.fromBoxId) && !placed.contains(b.toBoxId)) {
        continue;
      }
      seen.putIfAbsent(b.cableType, () => Color(b.color));
    }
    final types = seen.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return [for (final t in types) (type: t, color: seen[t]!)];
  }

  /// How many runs cannot be drawn at all because NEITHER end is on this
  /// sheet.
  ///
  /// One end is enough to draw something honest — the run leaves the page as a
  /// squiggle labeled with where it is going — so those are no longer counted
  /// here. With neither end placed there is nowhere to start the line from,
  /// and a plan that invents where cable goes is worse than one that says how
  /// much it is leaving out.
  int _unplacedRunCount(
    AppStateProvider provider,
    FloorPlan? plan,
    CablingSchematic drawing,
  ) {
    final placed = _markersOn(plan).keys.toSet();
    return drawing.bundles
        .where(
          (b) =>
              !placed.contains(b.fromBoxId) && !placed.contains(b.toBoxId),
        )
        .length;
  }

  /// The layer picker: off, everything, or one cable type on its own.
  Widget _layerBar(
    AppStateProvider provider,
    FloorPlan plan,
    CablingSchematic drawing,
  ) {
    final theme = Theme.of(context);
    final layers = _cableLayers(provider, plan, drawing);
    final missing = _unplacedRunCount(provider, plan, drawing);
    // The bar has to survive having nothing to draw: a room whose markers are
    // not placed yet is exactly the room that needs telling how many runs are
    // missing, and hiding the bar would take the warning with it.
    if (layers.isEmpty && missing == 0) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Cable runs', style: theme.textTheme.bodySmall),
          if (layers.isNotEmpty) ...[
            ChoiceChip(
              label: const Text('Off'),
              visualDensity: VisualDensity.compact,
              selected: _cableLayer == _kLayerOff,
              onSelected: (_) => setState(() => _cableLayer = _kLayerOff),
            ),
            ChoiceChip(
              label: const Text('All'),
              visualDensity: VisualDensity.compact,
              selected: _cableLayer == _kLayerAll,
              onSelected: (_) => setState(() => _cableLayer = _kLayerAll),
            ),
          ],
          for (final layer in layers)
            // Right-click recolors the cable rather than the line: a drawing
            // set says "network is green", and saying it here beats clicking
            // every network run on the sheet and hoping none was missed.
            GestureDetector(
              onSecondaryTap: () =>
                  _pickCableTypeColor(provider, drawing, layer),
              child: ChoiceChip(
                key: ValueKey('plan_layer_${layer.type}'),
                avatar: CircleAvatar(backgroundColor: layer.color, radius: 7),
                label: Text(layer.type),
                tooltip: 'Show only this cable · right-click to recolor it',
                visualDensity: VisualDensity.compact,
                selected: _cableLayer == layer.type,
                onSelected: (_) => setState(() => _cableLayer = layer.type),
              ),
            ),
          // The same thing on a button, for the layer being looked at: a
          // feature only reachable by right-clicking is a feature nobody finds.
          for (final layer in layers)
            if (_cableLayer == layer.type) ...[
              avRowIcon(
                Icons.colorize,
                'Color for ${layer.type}',
                () => _pickCableTypeColor(provider, drawing, layer),
              ),
              if (provider.hasCablingTypeColor(
                _colorKeysFor(drawing, layer.type),
              ))
                avRowIcon(
                  Icons.format_color_reset,
                  'Back to the color the key gives this cable',
                  () => provider.setCablingTypeColor(
                    _colorKeysFor(drawing, layer.type),
                    null,
                  ),
                ),
            ],
          // A run is a painted line, so nothing about it says it can be
          // clicked. Said once, next to the layer chips, rather than left to
          // be discovered.
          if (layers.isNotEmpty && _cableLayer != _kLayerOff)
            Text(
              '· click a run to set its cable count or route it',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.disabledColor,
              ),
            ),
          if (missing > 0)
            Tooltip(
              message: 'At least one end of a run has to be on THIS sheet '
                  'before it can be drawn - with one end placed it leaves the '
                  'page as a squiggle. Turn on "Place locations" and click '
                  'where the missing end goes.',
              child: Text(
                '$missing run${missing == 1 ? '' : 's'} not on this sheet',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Writes one PNG per sheet per cable type into a folder the user picks.
  ///
  /// A drawing per trade is the whole point of the layers: the network
  /// contractor gets the network drawing and the AV contractor gets theirs,
  /// and neither has to read around the other's runs. Every sheet in the room,
  /// because a set issued for one story is not the set.
  Future<void> _exportLayers(AppStateProvider provider) async {
    final drawing = provider.cablingDrawing;
    if (provider.avFloorPlans.every(
      (sheet) => _cableLayers(provider, sheet, drawing).isEmpty,
    )) {
      _snack('No cable runs land on any of the sheets yet.');
      return;
    }

    final folder = await getDirectoryPathCompat(
      dialogTitle: 'Where should the layer images go?',
    );
    if (folder == null) return;

    await _writePngFolder(
      provider,
      folder,
      await _captureSheets(perLayer: true),
      'layer image',
    );
  }

  /// Writes captured drawings into [folder], one PNG each, named for the room
  /// and then for the drawing. Shared by the two exports that produce a set of
  /// images rather than a single file.
  Future<void> _writePngFolder(
    AppStateProvider provider,
    String folder,
    List<PlanDrawing> drawings,
    String what, {
    String suffix = 'floor_plan',
  }) async {
    final written = <String>[];
    final failed = <String>[];
    for (final drawing in drawings) {
      final safe = drawing.caption
          .replaceAll(RegExp(r'[^\w\-]+'), '_')
          .toLowerCase();
      try {
        final file = File(
          p.join(folder, '${roomFileStem(provider, suffix)}_$safe.png'),
        );
        await file.writeAsBytes(drawing.bytes);
        written.add(p.basename(file.path));
      } catch (e) {
        failed.add('${drawing.caption} - $e');
      }
    }

    if (!mounted) return;
    if (failed.isEmpty && written.isNotEmpty) {
      showSavedFolderSnack(
        context,
        provider,
        'Wrote ${written.length} $what${written.length == 1 ? '' : 's'} '
        'to ${p.basename(folder)}',
        folder,
      );
    } else {
      _snack(
        'Wrote ${written.length}; could not write ${failed.join(', ')}',
        error: true,
      );
    }
  }

  // --- drawing notation -----------------------------------------------------

  /// Takes hold of whatever is under the pointer: a handle or the body of the
  /// selected shape, or — on empty drawing — the start of a new one.
  void _noteDragStart(FloorPlan plan, Offset at) {
    final selected = plan.annotations
        .where((a) => a.id == _selectedNoteId)
        .firstOrNull;
    if (selected != null) {
      final grip = gripAt(selected, at);
      if (grip != AnnotationGrip.none) {
        setState(() => _grip = grip);
        return;
      }
    }
    final under = annotationAt(plan.annotations, at);
    if (under != null) {
      setState(() {
        _selectedNoteId = under.id;
        _grip = AnnotationGrip.body;
      });
      _planFocus.requestFocus();
      return;
    }
    setState(() {
      _selectedNoteId = '';
      _grip = AnnotationGrip.none;
      _draft = PlanAnnotation(
        id: '',
        shape: _shape,
        start: at,
        end: at,
        color: _noteColor,
        strokeWidth: _noteStroke,
      );
    });
  }

  void _noteDragUpdate(
    AppStateProvider provider,
    FloorPlan plan,
    DragUpdateDetails d,
  ) {
    if (_draft != null) {
      setState(() => _draft = _draft!.copyWith(end: d.localPosition));
      return;
    }
    if (_grip == AnnotationGrip.none) return;
    final note = plan.annotations
        .where((a) => a.id == _selectedNoteId)
        .firstOrNull;
    if (note == null) return;
    // recordUndo false: one entry for the whole drag, pushed when it ends.
    provider.updateAvAnnotation(
      plan.id,
      dragAnnotation(note, _grip, d.delta),
      recordUndo: false,
    );
  }

  Future<void> _noteDragEnd(AppStateProvider provider, FloorPlan plan) async {
    final draft = _draft;
    setState(() {
      _draft = null;
      _grip = AnnotationGrip.none;
    });
    if (draft == null) return;
    // A click rather than a drag: nothing was drawn, so nothing is added.
    // Text is exempt — it sizes itself to what gets typed.
    if (draft.isDegenerate) return;

    if (draft.shape == PlanShape.text) {
      final text = await _askForText('');
      if (text == null || text.trim().isEmpty) return;
      final stored = provider.addAvAnnotation(
        plan.id,
        draft.copyWith(text: text.trim()),
      );
      if (stored != null) setState(() => _selectedNoteId = stored.id);
      return;
    }

    final stored = provider.addAvAnnotation(plan.id, draft);
    if (stored != null) setState(() => _selectedNoteId = stored.id);
  }

  Future<String?> _askForText(String initial) {
    final controller = TextEditingController(text: initial);
    return showMovableDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Note text'),
        content: SizedBox(
          width: 460,
          child: TextField(
            controller: controller,
            autofocus: true,
            maxLines: 4,
            minLines: 1,
            decoration: const InputDecoration(
              hintText: 'e.g. Contact facilities: conduit up to the '
                  'ceiling here',
              border: OutlineInputBorder(),
            ),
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

  Widget _locationMarker(
    BuildContext context,
    AppStateProvider provider,
    AvFlowModel model,
    FloorPlan plan,
    RoomLocation location,
    Offset at,
  ) {
    final here = model.nodes.where((n) => n.locationId == location.id);
    final jacks = here
        .where((n) => n.isJackField)
        .fold(0, (sum, n) => sum + n.ports.length);
    final devices = here.where((n) => !n.isJackField).length;
    const r = kLocationMarkerRadius;
    // A fixed-width column centered on the marker's coordinates, so the DOT
    // lands on them whatever the name under it measures. Sized to the column
    // rather than the dot, a long name shunted the dot sideways and every
    // cable run then ended somewhere the eye could see it did not.
    //
    // Wide enough for the zone badge as well as the name, so the plate can
    // reach the width [locationLabelBounds] tells the router to keep off.
    const w = kLocationLabelWidth + 8 + kLocationZoneBadgeWidth;

    return Positioned(
      left: at.dx - w / 2,
      top: at.dy - r,
      width: w,
      child: GestureDetector(
        onPanStart: (_) => setState(() {
          _markerDragId = location.id;
          _markerDrag = Offset.zero;
        }),
        onPanUpdate: (d) {
          _markerDrag += d.delta;
          _dragTick.value++;
        },
        onPanEnd: (_) {
          final moved = _markerDrag;
          final id = _markerDragId;
          setState(() {
            _markerDragId = '';
            _markerDrag = Offset.zero;
          });
          if (id.isEmpty || moved == Offset.zero) return;
          // ONE write, on release, and one undo entry with it. Writing per
          // pointer event needed recordUndo:false to avoid sixty entries per
          // drag — which meant moving a marker produced no undo entry at all,
          // however far it went.
          provider.moveAvLocationMarker(
            plan.id,
            id,
            plan.markerFor(id)! + moved,
          );
        },
        onPanCancel: () => setState(() {
          _markerDragId = '';
          _markerDrag = Offset.zero;
        }),
        // Selected, Delete takes the marker off ONE sheet without deleting the
        // location: the place is still where the gear is, it just does not
        // belong on this drawing.
        onTap: () => _select(location: location.id),
        onDoubleTap: () => showLocationEditor(context, provider, location),
        onSecondaryTap: () {
          _select(location: location.id);
          showLocationEditor(context, provider, location);
        },
        child: Tooltip(
          message:
              '${location.displayName}\n'
              '${kRoomZoneLabels[location.zone] ?? ''}\n'
              '$devices device${devices == 1 ? '' : 's'}, '
              '$jacks jack${jacks == 1 ? '' : 's'}\n'
              'On ${plan.name}\n'
              'Click to select, Delete takes it off this sheet · drag to '
              'move · right-click or double-click for its details',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: r * 2,
                height: r * 2,
                decoration: BoxDecoration(
                  color: const Color(0xFF1565C0),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _selectedLocationId == location.id
                        ? Colors.yellow
                        : Colors.white,
                    width: _selectedLocationId == location.id ? 3 : 2,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  location.callout.trim().isEmpty
                      ? '•'
                      : location.callout.trim(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              // The name under the dot, because a plan of unlabeled circles
              // is a plan somebody has to hover over to read — with the zone
              // glyph in front of it, which is what the key's "mounting
              // surface" section is a legend FOR. Without it that section
              // explained a convention the sheet never used.
              //
              // Only when there IS a name: [locationLabelBounds] returns no
              // plate for a nameless location, and a plate drawn where the
              // routing believes there is none is a plate runs cross.
              if (location.name.trim().isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 2),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1,
                  ),
                  constraints: const BoxConstraints(maxWidth: w),
                  // The plate and the ink this sheet prints location names in.
                  color: planLabelBackground(
                    plan.styleFor(PlanTextKind.location),
                    const Color(0xD9FFFFFF),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        kRoomZoneIcons[location.zone] ?? Icons.place,
                        size: kLocationZoneIconSize,
                        color: planLabelInk(
                          plan.styleFor(PlanTextKind.location),
                          Colors.black87,
                        ),
                        semanticLabel: kRoomZoneLabels[location.zone],
                      ),
                      const SizedBox(width: kLocationZoneIconGap),
                      Flexible(
                        child: Text(
                          location.name,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: kLocationLabelFontSize,
                            color: planLabelInk(
                              plan.styleFor(PlanTextKind.location),
                              Colors.black87,
                            ),
                          ),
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

  Widget _calloutMarker(
    BuildContext context,
    AppStateProvider provider,
    AvFlowModel model,
    FloorPlan plan,
    FloorPlanCallout callout,
  ) {
    const r = kCalloutMarkerRadius;
    final selected = _selectedCalloutId == callout.id;
    final target = _calloutSubtitle(model, callout);
    final at = callout.pos +
        (_calloutDragId == callout.id ? _calloutDrag : Offset.zero);

    return Positioned(
      left: at.dx - r,
      top: at.dy - r,
      child: GestureDetector(
        onTap: () => _select(callout: callout.id),
        onPanStart: (_) => setState(() {
          _calloutDragId = callout.id;
          _calloutDrag = Offset.zero;
        }),
        onPanUpdate: (d) {
          _calloutDrag += d.delta;
          _dragTick.value++;
        },
        onPanEnd: (_) {
          final moved = _calloutDrag;
          final id = _calloutDragId;
          setState(() {
            _calloutDragId = '';
            _calloutDrag = Offset.zero;
          });
          if (id.isEmpty || moved == Offset.zero) return;
          // ONE write, on release, and one undo entry with it — see the
          // location marker above, which this now matches.
          provider.updateAvCallout(
            plan.id,
            callout.copyWith(pos: callout.pos + moved),
          );
        },
        onPanCancel: () => setState(() {
          _calloutDragId = '';
          _calloutDrag = Offset.zero;
        }),
        onDoubleTap: () => _showCalloutEditor(provider, model, plan, callout),
        onSecondaryTap: () {
          _select(callout: callout.id);
          _showCalloutEditor(provider, model, plan, callout);
        },
        child: Tooltip(
          message: [
            'Callout ${callout.tag}',
            if (target.isNotEmpty) target,
            if (callout.workbookSheet.isNotEmpty)
              'Workbook: ${callout.workbookSheet}'
                  '${callout.workbookRef.isEmpty ? '' : ' · ${callout.workbookRef}'}',
            'Click to select, Delete removes it · drag to move · '
                'right-click or double-click for its details',
          ].join('\n'),
          child: Container(
            width: r * 2,
            height: r * 2,
            decoration: BoxDecoration(
              // The marker IS the plate its tag is printed on, so recoloring
              // callout text recolors the disc.
              color: planLabelBackground(
                plan.styleFor(PlanTextKind.callout),
                const Color(0xFFD84315),
              ),
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? Colors.yellow : Colors.white,
                width: selected ? 3 : 2,
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              callout.tag,
              style: TextStyle(
                color: planLabelInk(
                  plan.styleFor(PlanTextKind.callout),
                  Colors.white,
                ),
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --- devices --------------------------------------------------------------

  /// The menu of the estimate's equipment. Picking one arms the sheet: the
  /// next click places it.
  Widget _addDeviceMenu(AppStateProvider provider, FloorPlan plan) {
    final pending = _tool == _PlanTool.device ? _pendingDevice : null;
    return PopupMenuButton<RoomDeviceChoice>(
      key: const ValueKey('plan_add_device'),
      tooltip: 'Place a device in the room',
      onSelected: (choice) async {
        // A screen by size, for a room whose screen model nobody knows.
        if (choice.key == kGenericScreenKey) {
          final size = await _askScreenSize(null);
          if (size == null || !mounted) return;
          _genericScreen = size;
          choice = RoomDeviceChoice(
            key: kGenericScreenKey,
            name: size.count > 1
                ? '${size.count} screens'
                : kScreenAspects.contains(size.aspect)
                ? 'Screen ${trimFeetInches(size.diagonal)}" '
                    '${size.aspect.label}'
                : 'Screen ${size.aspect.label}',
            qty: 0,
            shape: 'screen',
          );
          if (plan.pixelsPerFoot <= 0) {
            _snack('Set scale first so the screen is drawn to its size.');
          }
        }
        setState(() {
          _tool = _PlanTool.device;
          _pendingDevice = choice;
        });
        _snack('Click the sheet to place ${choice.name}.');
      },
      itemBuilder: (ctx) => [
        ...roomDeviceMenuItems(
          ctx,
          provider.planDeviceChoices,
          plan.devices.map((d) => d.deviceKey),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<RoomDeviceChoice>(
          key: ValueKey('add_device_generic_screen'),
          value: RoomDeviceChoice(
            key: kGenericScreenKey,
            name: 'Screen by size',
            qty: 0,
            shape: 'screen',
          ),
          child: Row(
            children: [
              Icon(Icons.aspect_ratio, size: 18),
              SizedBox(width: 10),
              Expanded(child: Text('Screen by size (model not known)')),
            ],
          ),
        ),
      ],
      child: IgnorePointer(
        child: FilterChip(
          avatar: Icon(
            pending == null
                ? Icons.developer_board
                : cablingDeviceIcon(pending.shape),
            size: 18,
          ),
          label: Text(
            pending == null ? 'Add device' : 'Placing ${pending.name}',
          ),
          selected: pending != null,
          onSelected: (_) {},
        ),
      ),
    );
  }

  void _placeDeviceAt(AppStateProvider provider, Offset at) {
    final plan = provider.activeFloorPlan;
    final choice = _pendingDevice;
    if (plan == null || choice == null) return;
    // The cone and reach off the catalog where it says, so a placed device
    // starts at its real coverage.
    final template = _templatesFor(provider, choice.key).firstOrNull;
    final ppf = plan.pixelsPerFoot;
    final throwFt = provider.avThrowDistanceFt;
    final many = _genericScreen?.count ?? 1;
    if (choice.key == kGenericScreenKey && many > 1) {
      final width = _startingWidth(provider, plan, choice);
      final gap = ppf > 0 ? 3 * ppf : 60.0;
      // After the highest Screen <n> already on the sheet.
      var n = 0;
      for (final d in plan.devices) {
        final m = RegExp(r'^Screen (\d+)$').firstMatch(d.label.trim());
        if (m != null) n = math.max(n, int.parse(m.group(1)!));
      }
      final placed = provider.addAvPlanDevices(plan.id, [
        for (var i = 0; i < many; i++)
          PlanDevice(
            id: '',
            deviceKey: kGenericScreenKey,
            label: 'Screen ${n + i + 1}',
            shape: 'screen',
            pos: at + Offset(i * (width + gap), 0),
            fov: defaultDeviceFov('screen'),
            width: width,
          ),
      ]);
      _focusSheet();
      setState(() {
        if (placed.isNotEmpty) _selectedDeviceId = placed.first.id;
        _tool = _PlanTool.none;
        _pendingDevice = null;
      });
      return;
    }
    final placed = provider.addAvPlanDevice(
      plan.id,
      PlanDevice(
        id: '',
        deviceKey: choice.key,
        label: choice.name,
        shape: choice.shape,
        pos: at,
        fov: (catalogConeAngle(choice.shape, template) ??
                defaultDeviceFov(choice.shape))
            .clamp(5.0, 180.0),
        range: choice.shape == 'projector' && throwFt > 0 && ppf > 0
            ? throwFt * ppf
            : kDefaultDeviceRange,
        width: _startingWidth(provider, plan, choice),
        // Thrown at its screen from the start; the bar turns it off.
        autoThrow: choice.shape == 'projector',
      ),
    );
    if (placed == null) {
      _snack(
        'All ${choice.qty} ${choice.name} in the room are already on this '
        'sheet. Add more on the Devices tab, the AV Flow or the estimate.',
        error: true,
      );
      setState(() {
        _tool = _PlanTool.none;
        _pendingDevice = null;
      });
      return;
    }
    final now = provider.activeFloorPlan ?? plan;
    final left = choice.qty -
        placedCount(now.devices.map((d) => d.deviceKey), choice.key);
    _focusSheet();
    setState(() {
      _selectedDeviceId = placed.id;
      // Stays armed while there are more of it to place.
      if (left <= 0) {
        _tool = _PlanTool.none;
        _pendingDevice = null;
      }
    });
  }

  Widget _deviceMarker(
    AppStateProvider provider,
    FloorPlan plan,
    PlanDevice device,
  ) {
    const r = kPlanDeviceRadius;
    const box = r * 2 + 16;
    const w = 140.0;
    final selected = _selectedDeviceId == device.id;
    final at = device.pos +
        (_deviceDragId == device.id ? _deviceDrag : Offset.zero);
    final style = plan.styleFor(PlanTextKind.location);

    return Positioned(
      left: at.dx - w / 2,
      top: at.dy - box / 2,
      width: w,
      child: GestureDetector(
        onTap: () => _select(device: device.id),
        // Locked: a drag pans the sheet instead.
        onPanStart: device.locked
            ? null
            : (_) => setState(() {
                _deviceDragId = device.id;
                _deviceDrag = Offset.zero;
              }),
        onPanUpdate: device.locked
            ? null
            : (d) {
                _deviceDrag += d.delta;
                _dragTick.value++;
              },
        onPanEnd: device.locked
            ? null
            : (_) {
              final moved = _deviceDrag;
              setState(() {
                _deviceDragId = '';
                _deviceDrag = Offset.zero;
              });
              if (moved == Offset.zero) return;
              provider.updateAvPlanDevice(
                plan.id,
                device.copyWith(pos: device.pos + moved),
                what: 'Move ${device.label}',
              );
            },
        onPanCancel: () => setState(() {
          _deviceDragId = '';
          _deviceDrag = Offset.zero;
        }),
        onDoubleTap: () => device.approval != null
            ? _snack('${device.label} is locked in. Unlock it to edit it.')
            : _showDeviceEditor(provider, plan, device),
        // Its details, as double-click. Removing it is select and Delete.
        onSecondaryTap: () {
          _select(device: device.id);
          if (device.approval != null) {
            _snack('${device.label} is locked in. Unlock it to edit it.');
          } else {
            _showDeviceEditor(provider, plan, device);
          }
        },
        child: Tooltip(
          message: device.locked
              ? '${device.label}\n'
                  'Locked · click to select · right-click or double-click '
                  'for its details'
              : '${device.label}\n'
                  'Click to select, Delete removes it · drag to move · '
                  'right-click or double-click for its details',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: box,
                height: box,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Which way it faces.
                    if (deviceShapeHasFov(device.shape))
                      Transform.rotate(
                        angle: device.rotation * math.pi / 180,
                        child: SizedBox(
                          width: box,
                          height: box,
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: Icon(
                              Icons.arrow_drop_up,
                              size: 20,
                              color: selected
                                  ? Colors.yellow
                                  : device.fovColor,
                            ),
                          ),
                        ),
                      ),
                    Container(
                      width: r * 2,
                      height: r * 2,
                      decoration: BoxDecoration(
                        color: const Color(0xFF37474F),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? Colors.yellow : Colors.white,
                          width: selected ? 3 : 2,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        cablingDeviceIcon(device.shape),
                        size: 16,
                        color: Colors.white,
                      ),
                    ),
                    if (device.locked)
                      Positioned(
                        right: 4,
                        bottom: 4,
                        child: ValueListenableBuilder<bool>(
                          valueListenable: capturingDiagram,
                          builder: (context, capturing, _) => capturing
                              ? const SizedBox.shrink()
                              : Container(
                                  key: ValueKey('plan_lock_badge_${device.id}'),
                                  padding: const EdgeInsets.all(1.5),
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.lock,
                                    size: 10,
                                    color: Color(0xFF37474F),
                                  ),
                                ),
                        ),
                      ),
                  ],
                ),
              ),
              if (device.label.trim().isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1,
                  ),
                  color: planLabelBackground(style, const Color(0xD9FFFFFF)),
                  child: Text(
                    device.label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: kLocationLabelFontSize,
                      color: planLabelInk(style, Colors.black87),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Rated lumens of each projector on the sheet, off the catalog.
  /// The catalog entries behind a placed device, off the room's estimate.
  List<AvDeviceTemplate> _templatesFor(
    AppStateProvider provider,
    String deviceKey,
  ) {
    final library = provider.avDeviceLibrary;
    final nodeId = nodeIdOfDeviceKey(deviceKey);
    if (nodeId != null) {
      final node = provider.avNodeById(nodeId);
      return [?library.templateForModel(node?.model ?? '')];
    }
    return [
      for (final line in provider.roomCost.equipment)
        if (roomDeviceKey(line.description) == deviceKey)
          ?library.templateForModel(line.model),
    ];
  }

  /// How wide a device starts on the sheet: a display at its catalog size,
  /// a screen at 8 ft, once the sheet is to scale.
  double _startingWidth(
    AppStateProvider provider,
    FloorPlan plan,
    RoomDeviceChoice choice,
  ) {
    final ppf = plan.pixelsPerFoot;
    if (ppf <= 0) return kDefaultScreenWidth;
    if (choice.key == kGenericScreenKey && _genericScreen != null) {
      return _genericScreen!.widthFt * ppf;
    }
    if (choice.shape == 'display') {
      for (final t in _templatesFor(provider, choice.key)) {
        final diagonal = displayDiagonalOf(t);
        if (diagonal > 0) return widthFromDiagonalInches(diagonal) * ppf;
      }
      return 4 * ppf;
    }
    if (choice.shape == 'screen') {
      for (final t in _templatesFor(provider, choice.key)) {
        final diagonal = screenDiagonalOf(t);
        if (diagonal > 0) {
          return imageFromDiagonal(
                diagonal / 12,
                const ScreenAspect('16:10', 16, 10),
              ).width *
              ppf;
        }
      }
    }
    return kDefaultScreenWidthFt * ppf;
  }

  /// Straight-on brightness of each screen and display, in nits. A display's
  /// comes off the catalog; a screen's from the projector paired with it,
  /// the screen's size and its gain, so only on a scaled sheet.
  Map<String, double> _faceNits(
    AppStateProvider provider,
    FloorPlan plan,
    List<PlanDevice> shown,
  ) {
    if (provider.avRoomLightFc <= 0) return const {};
    final ppf = plan.pixelsPerFoot;
    final out = <String, double>{};
    for (final d in shown) {
      if (!d.showFov) continue;
      if (d.shape == 'display') {
        final nits = _templatesFor(provider, d.deviceKey)
            .map(displayNitsOf)
            .firstWhere((n) => n > 0, orElse: () => 0);
        if (nits > 0) out[d.id] = nits;
      } else if (d.shape == 'screen' && ppf > 0) {
        final projector = projectionPartner(shown, d);
        if (projector == null) continue;
        final lumens = _projectorSpecs(provider, projector)
            .where((s) => s.hasLumens)
            .firstOrNull
            ?.lumens;
        if (lumens == null) continue;
        final widthFt = d.width / ppf;
        final fl = footLamberts(lumens, d.gain, widthFt * widthFt / 1.6);
        out[d.id] = nitsFromFootLamberts(fl);
      }
    }
    return out;
  }

  /// Asks for the light on the room's screens and the contrast its content
  /// needs.
  Future<void> _editRoomLight(AppStateProvider provider) async {
    final fc = TextEditingController(
      text: provider.avRoomLightFc > 0
          ? trimFeetInches(provider.avRoomLightFc)
          : '',
    );
    var contrast = provider.avContrastTarget;
    final saved = await showMovableDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Room light'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'How much light lands on the screens with the room in use. '
                  'Screens and displays showing their viewing angle then '
                  'show where the picture holds the contrast below.',
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('room_light_fc'),
                  controller: fc,
                  autofocus: true,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Light on the screen',
                    suffixText: 'fc',
                    helperText: 'about 5 dimmed, 15 to 25 with lights on, '
                        '50 near windows',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<double>(
                  key: const ValueKey('room_light_contrast'),
                  initialValue: kContrastTargets.any((t) => t.$1 == contrast)
                      ? contrast
                      : 15,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Content'),
                  items: [
                    for (final (n, what) in kContrastTargets)
                      DropdownMenuItem(
                        value: n,
                        child: Text('$what (${n.round()}:1)'),
                      ),
                  ],
                  onChanged: (v) => setLocal(() => contrast = v ?? contrast),
                ),
              ],
            ),
          ),
          actions: [
            if (provider.avRoomLightFc > 0)
              TextButton(
                onPressed: () {
                  fc.clear();
                  Navigator.of(ctx).pop(true);
                },
                child: const Text('Clear'),
              ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    // Not disposed here: the dialog is still animating closed.
    if (saved != true) return;
    provider.setAvRoomLight(double.tryParse(fc.text.trim()) ?? 0, contrast);
  }

  Map<String, double> _projectorLumens(
    AppStateProvider provider,
    List<PlanDevice> shown,
  ) => {
    for (final d in shown)
      if (d.shape == 'projector' && d.showFov)
        d.id: _projectorSpecs(provider, d)
                .where((s) => s.hasLumens)
                .firstOrNull
                ?.lumens ??
            0,
  };

  /// The lens zoom range of each projector whose throw is showing.
  Map<String, (double, double)> _projectorThrows(
    AppStateProvider provider,
    List<PlanDevice> shown,
  ) => {
    for (final d in shown)
      if (d.shape == 'projector' && d.showFov)
        if (_projectorSpecs(provider, d).where((s) => s.hasThrow).firstOrNull
            case final s?)
          d.id: (s.throwMin, s.throwMax),
  };

  /// The selected projector or screen and the other half of its pair.
  ({PlanDevice screen, PlanDevice projector})? _squarePair(
    List<PlanDevice> shown,
  ) {
    final device = shown.where((d) => d.id == _selectedDeviceId).firstOrNull;
    if (device == null) return null;
    final partner = projectionPartner(shown, device);
    if (partner == null) return null;
    return device.shape == 'screen'
        ? (screen: device, projector: partner)
        : (screen: partner, projector: device);
  }

  /// Throw and lumens for a projector on the plan: off its own catalog entry
  /// and any lens bought on the room's estimate.
  List<ProjectorSpecs> _projectorSpecs(
    AppStateProvider provider,
    PlanDevice? device,
  ) {
    final library = provider.avDeviceLibrary;
    final own = <AvDeviceTemplate>[];
    final lenses = <AvDeviceTemplate>[];
    final seen = <String>{};
    final nodeId = device == null ? null : nodeIdOfDeviceKey(device.deviceKey);
    final ownModel = nodeId == null
        ? null
        : provider.avNodeById(nodeId)?.model.trim().toLowerCase();
    for (final line in provider.roomCost.equipment) {
      final t = library.templateForModel(line.model);
      if (t == null || !templateTakesProjection(t) || !seen.add(t.model)) {
        continue;
      }
      final mine = device != null &&
          (ownModel != null
              ? line.model.trim().toLowerCase() == ownModel
              : roomDeviceKey(line.description) == device.deviceKey);
      final isLens = RegExp(r'\blens\b', caseSensitive: false)
          .hasMatch('${t.model} ${line.description}');
      if (mine) {
        own.add(t);
      } else if (isLens) {
        lenses.add(t);
      } else if (device == null) {
        own.add(t);
      }
    }
    return projectorSpecChoices(own, lenses);
  }

  /// The size picked for the next screens placed by size, and how many.
  ({double diagonal, ScreenAspect aspect, double widthFt, int count})?
      _genericScreen;

  /// Asks for a screen's size: its diagonal in inches and its shape.
  /// [currentWidthFt] starts the box at a screen's size now.
  Future<({double diagonal, ScreenAspect aspect, double widthFt, int count})?>
      _askScreenSize(double? currentWidthFt) async {
    // How many only when placing new ones; resizing is one screen.
    final placing = currentWidthFt == null;
    final howMany = TextEditingController(text: '1');
    int count() =>
        placing ? (int.tryParse(howMany.text.trim()) ?? 1).clamp(1, 24) : 1;
    var aspect = kScreenAspects.first;
    final start = currentWidthFt != null && currentWidthFt > 0
        ? imageFromWidth(currentWidthFt, aspect).diagonal * 12
        : 120.0;
    final diagonal = TextEditingController(text: trimFeetInches(start));
    // Or the image measured on the wall: 11'8" x 6'5".
    final measured = TextEditingController();
    const presets = <double>[100, 106, 110, 120, 133, 150, 165];
    ({double w, double h})? widthByHeight() {
      final parts = measured.text.toLowerCase().split(RegExp(r'\s*[x×*]\s*'));
      if (parts.length != 2) return null;
      final w = parseFeetInches(parts[0]) ?? 0;
      final h = parseFeetInches(parts[1]) ?? 0;
      return w > 0 && h > 0 ? (w: w, h: h) : null;
    }

    double inches() {
      final t = diagonal.text.trim();
      // 120, 120", or 10' all mean a ten foot diagonal.
      final v = t.contains("'")
          ? (parseFeetInches(t) ?? 0) * 12
          : double.tryParse(t.replaceAll('"', '').trim()) ?? 0;
      return v.isFinite && v > 0 ? v : 0;
    }

    final ok = await showMovableDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final wh = widthByHeight();
          final d = wh != null
              ? math.sqrt(wh.w * wh.w + wh.h * wh.h) * 12
              : inches();
          final img = wh != null
              ? ImageSize(wh.w, wh.h)
              : d <= 0
              ? null
              : imageFromDiagonal(d / 12, aspect);
          return AlertDialog(
            title: const Text('Screen size'),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'The projected image, for a screen whose model is not '
                    'known.',
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('screen_size_diagonal'),
                          controller: diagonal,
                          autofocus: true,
                          decoration: const InputDecoration(
                            labelText: 'Diagonal',
                            suffixText: 'in',
                          ),
                          onChanged: (_) => setLocal(() {}),
                          onSubmitted: (_) => Navigator.of(ctx).pop(true),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 110,
                        child: DropdownButtonFormField<ScreenAspect>(
                          key: const ValueKey('screen_size_aspect'),
                          initialValue: aspect,
                          isExpanded: true,
                          decoration:
                              const InputDecoration(labelText: 'Aspect'),
                          items: [
                            for (final a in kScreenAspects)
                              DropdownMenuItem(value: a, child: Text(a.label)),
                          ],
                          onChanged: (a) =>
                              setLocal(() => aspect = a ?? aspect),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final p in presets)
                        ChoiceChip(
                          key: ValueKey('screen_size_${p.round()}'),
                          label: Text('${p.round()}"'),
                          selected: (d - p).abs() < 0.01,
                          onSelected: (_) => setLocal(
                              () => diagonal.text = trimFeetInches(p)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('screen_size_measured'),
                    controller: measured,
                    decoration: InputDecoration(
                      labelText: 'Or width x height',
                      hintText: '11\'8" x 6\'5"',
                      helperText: wh == null && measured.text.trim().isNotEmpty
                          ? 'Type it as width x height, like 11\'8" x 6\'5"'
                          : 'Used instead of the diagonal when filled in',
                    ),
                    onChanged: (_) => setLocal(() {}),
                    onSubmitted: (_) => Navigator.of(ctx).pop(true),
                  ),
                  if (placing) ...[
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('screen_size_count'),
                      controller: howMany,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'How many',
                        helperText: 'Dropped in a row and numbered in order',
                      ),
                      onChanged: (_) => setLocal(() {}),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    img == null
                        ? 'Type the diagonal in inches.'
                        : 'Image ${formatFeetInches(img.width)} wide x '
                            '${formatFeetInches(img.height)} high',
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
                key: const ValueKey('screen_size_ok'),
                onPressed: d <= 0 ? null : () => Navigator.of(ctx).pop(true),
                child: const Text('OK'),
              ),
            ],
          );
        },
      ),
    );
    final wh = widthByHeight();
    if (ok == true && wh != null) {
      return (
        diagonal: math.sqrt(wh.w * wh.w + wh.h * wh.h) * 12,
        aspect: ScreenAspect(
          '${formatFeetInches(wh.w)} x ${formatFeetInches(wh.h)}',
          wh.w,
          wh.h,
        ),
        widthFt: wh.w,
        count: count(),
      );
    }
    final d = inches();
    if (ok != true || d <= 0) return null;
    return (
      diagonal: d,
      aspect: aspect,
      widthFt: imageFromDiagonal(d / 12, aspect).width,
      count: count(),
    );
  }

  /// Asks for the room's throw distance in feet and inches.
  Future<void> _editThrowDistance(AppStateProvider provider) async {
    final ft = await _askThrow(
      title: 'Throw distance',
      note: "Lens to screen for this room's projector. The projection "
          'calculator starts from it.',
      current: provider.avThrowDistanceFt,
    );
    if (ft != null) provider.setAvThrowDistance(ft);
  }

  /// Asks for one projector's own throw distance. Cleared, it uses the
  /// room's.
  Future<void> _editProjectorThrow(
    AppStateProvider provider,
    String planId,
    PlanDevice projector,
  ) async {
    final room = provider.avThrowDistanceFt;
    final ft = await _askThrow(
      title: 'Throw distance - ${projector.label}',
      note: 'Lens to screen for this projector. The projection calculator '
          'starts from it.${room > 0 ? ' Cleared, it uses the room\'s '
              '${formatFeetInches(room)}.' : ''}',
      current: projector.throwFt,
    );
    if (ft == null || !mounted) return;
    _saveProjectorThrow(provider, planId, projector.id, ft);
  }

  void _saveProjectorThrow(
    AppStateProvider provider,
    String planId,
    String projectorId,
    double ft,
  ) {
    final plan = provider.avFloorPlans
        .where((p) => p.id == planId)
        .firstOrNull;
    final now = plan?.devices.where((d) => d.id == projectorId).firstOrNull;
    if (now == null) return;
    provider.updateAvPlanDevice(
      planId,
      now.copyWith(throwFt: ft > 0 ? ft : 0),
      what: ft > 0
          ? 'Set the throw of ${now.label}'
          : 'Clear the throw of ${now.label}',
    );
  }

  /// Every projector on the sheet with its own throw distance, and the
  /// room's that the blank ones use.
  Future<void> _editProjectorThrows(
    AppStateProvider provider,
    String planId,
  ) async {
    final plan = provider.avFloorPlans
        .where((p) => p.id == planId)
        .firstOrNull;
    if (plan == null) return;
    final projectors = plan.devices
        .where((d) => d.shape == 'projector')
        .toList()
      ..sort((a, b) => a.label.compareTo(b.label));
    (TextEditingController, TextEditingController) fields(double ft) {
      final whole = ft.floor();
      return (
        TextEditingController(text: ft > 0 ? '$whole' : ''),
        TextEditingController(
          text: ft > 0 ? trimFeetInches((ft - whole) * 12) : '',
        ),
      );
    }

    final room = fields(provider.avThrowDistanceFt);
    final own = {for (final d in projectors) d.id: fields(d.throwFt)};
    double read((TextEditingController, TextEditingController) f) =>
        (double.tryParse(f.$1.text.trim()) ?? 0) +
        (double.tryParse(f.$2.text.trim()) ?? 0) / 12;

    Widget row(
      BuildContext ctx,
      String keyId,
      String label,
      (TextEditingController, TextEditingController) f, {
      String? hint,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(label, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 90,
            child: TextField(
              key: ValueKey('throw_feet_$keyId'),
              controller: f.$1,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Feet',
                suffixText: 'ft',
                hintText: hint,
                isDense: true,
              ),
              onSubmitted: (_) => Navigator.of(ctx).pop(true),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 90,
            child: TextField(
              key: ValueKey('throw_inches_$keyId'),
              controller: f.$2,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Inches',
                suffixText: 'in',
                isDense: true,
              ),
              onSubmitted: (_) => Navigator.of(ctx).pop(true),
            ),
          ),
        ],
      ),
    );

    final saved = await showMovableDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Throw distances'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Lens to screen for each projector. One left blank uses '
                  "the room's throw distance.",
                ),
                const SizedBox(height: 12),
                row(ctx, 'room', "Room's throw distance", room),
                const Divider(),
                for (final d in projectors)
                  row(ctx, d.id, d.label, own[d.id]!, hint: 'room'),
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
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    final roomFt = read(room);
    if (roomFt != provider.avThrowDistanceFt) {
      provider.setAvThrowDistance(roomFt);
    }
    // Every projector in one step, so one Undo puts them all back.
    final now = provider.avFloorPlans
        .where((p) => p.id == planId)
        .firstOrNull;
    if (now == null) return;
    final next = [
      for (final d in now.devices)
        if (own[d.id] case final f?)
          d.copyWith(throwFt: math.max(0.0, read(f)))
        else
          d,
    ];
    final changed = [
      for (var i = 0; i < next.length; i++)
        if (next[i].throwFt != now.devices[i].throwFt) i,
    ];
    if (changed.isNotEmpty) {
      provider.updateAvFloorPlan(now.copyWith(devices: next));
    }
  }

  /// Feet and inches for a throw distance; null when cancelled, 0 when
  /// cleared.
  Future<double?> _askThrow({
    required String title,
    required String note,
    required double current,
  }) async {
    final whole = current.floor();
    final feet = TextEditingController(text: current > 0 ? '$whole' : '');
    final inches = TextEditingController(
      text: current > 0 ? trimFeetInches((current - whole) * 12) : '',
    );
    final saved = await showMovableDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(note),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('throw_distance_feet'),
                      controller: feet,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Feet',
                        suffixText: 'ft',
                      ),
                      onSubmitted: (_) => Navigator.of(ctx).pop(true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('throw_distance_inches'),
                      controller: inches,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Inches',
                        suffixText: 'in',
                      ),
                      onSubmitted: (_) => Navigator.of(ctx).pop(true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          if (current > 0)
            TextButton(
              onPressed: () {
                feet.clear();
                inches.clear();
                Navigator.of(ctx).pop(true);
              },
              child: const Text('Clear'),
            ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    final ft = double.tryParse(feet.text.trim()) ?? 0;
    final inch = double.tryParse(inches.text.trim()) ?? 0;
    // Not disposed here: the dialog is still animating closed.
    if (saved != true) return null;
    return math.max(0.0, ft + inch / 12);
  }

  /// Opens the projection calculator for [device], or on its own when null.
  /// For a projector, Apply sets the throw cone to the beam; for a screen, it
  /// sets the viewing angle.
  Future<void> _openProjectionCalculator(
    AppStateProvider provider,
    FloorPlan? plan,
    PlanDevice? device,
  ) async {
    final ppf = plan?.pixelsPerFoot ?? 0;
    final shown = plan == null ? const <PlanDevice>[] : _shownDevices(plan);
    final partner = device == null ? null : projectionPartner(shown, device);
    final projector = device?.shape == 'screen' ? partner : device;
    // The projector's own throw, then the room's, then the distance on the
    // sheet once it is to scale.
    double? distance;
    String? note;
    if (projector != null && projector.throwFt > 0) {
      distance = projector.throwFt;
      note = "${projector.label}'s throw distance";
    } else if (provider.avThrowDistanceFt > 0) {
      distance = provider.avThrowDistanceFt;
      note = "the room's throw distance";
    } else if (device != null && partner != null && ppf > 0) {
      distance = (partner.pos - device.pos).distance / ppf;
      note = 'measured on the plan';
    }
    final result = await showProjectionCalculator(
      context,
      title: device == null
          ? 'Projection calculator'
          : 'Projection calculator - ${device.label}',
      specs: _projectorSpecs(provider, projector),
      distanceFt: distance,
      distanceNote: note,
      onSaveDistance: projector == null || plan == null
          ? provider.setAvThrowDistance
          : (ft) => _saveProjectorThrow(provider, plan.id, projector.id, ft),
      saveDistanceWhose: plan == null ? null : projector?.label,
      roomLightFc: provider.avRoomLightFc,
      kept: device?.calc ?? const {},
      approval: device?.approval,
      approverName: provider.profileName,
      approverEmail: provider.userEmail,
      // The room's projectors, and this device when it is a screen.
      switchTo: [
        for (final d in shown)
          if (d.shape == 'projector' || d.id == device?.id)
            (id: d.id, label: d.label),
      ],
      currentId: device?.id ?? '',
      onSwitch: plan == null
          ? null
          : (id) {
              // The sheet as it is now, with what was just kept on it.
              final now = provider.avFloorPlans
                  .where((p) => p.id == plan.id)
                  .firstOrNull;
              final next = now == null
                  ? null
                  : _shownDevices(now).where((d) => d.id == id).firstOrNull;
              if (now == null || next == null) return;
              setState(() => _selectedDeviceId = id);
              _openProjectionCalculator(provider, now, next);
            },
      // Entered in Throws - its own or the room's - and so not to drift.
      units: provider.projectionUnits,
      onUnitsChanged: (v) => provider.updateSetting('projectionUnits', v),
      distanceLocked: projector != null &&
          (projector.throwFt > 0 || provider.avThrowDistanceFt > 0),
      roomCeilingFt: plan?.walls?.ceilingFt ?? 0,
      roomDepthFt: plan?.walls == null || ppf <= 0
          ? 0
          : plan!.walls!.depth / ppf,
      onKeep: device == null || plan == null
          ? null
          : (inputs, approval) =>
                _keepSettings(provider, plan.id, device.id, inputs, approval),
      applyLabel: device == null
          ? null
          : device.shape == 'screen'
          ? 'Set viewing angle'
          : ppf > 0
          ? 'Set throw'
          : 'Set throw angle',
    );
    if (result == null || device == null || plan == null || !mounted) return;
    // The sheet as it is now: the calculator keeps its settings on the device
    // as it closes, and this must not write over them.
    final fresh =
        provider.avFloorPlans.where((p) => p.id == plan.id).firstOrNull;
    if (fresh == null) return;
    final now =
        _shownDevices(fresh).where((d) => d.id == device.id).firstOrNull;
    if (now == null) return;
    // A screen takes the calculator's viewing angle, gain and, on a scaled
    // sheet, the image width.
    final updated = device.shape == 'screen'
        ? now.copyWith(
            fov: (result.halfGain * 2).clamp(5.0, 180.0),
            gain: result.gain,
            width: ppf > 0 ? result.imageWidthFt * ppf : now.width,
            showFov: true,
          )
        : now.copyWith(
            fov: result.beamAngle.clamp(5.0, 180.0),
            range: ppf > 0 ? result.distanceFt * ppf : now.range,
            showFov: true,
          );
    provider.updateAvPlanDevice(plan.id, updated, what: 'Edit ${device.label}');
    if (device.shape != 'screen' && ppf <= 0) {
      _snack('Use Set scale so the throw can be drawn to length too.');
    }
  }

  /// A screen's diagonal over its width, at the shape screens are drawn.
  static final double _screenDiagonalPerWidth =
      math.sqrt(1 + 1 / (kPlanScreenAspect * kPlanScreenAspect));

  /// The shapes whose angle and size can be locked in with an approval.
  static bool _canLockIn(String shape) =>
      shape == 'projector' || shape == 'screen' || shape == 'display';

  /// Keeps the calculator's [inputs] with a device, and locks it in when
  /// [approval] is given or unlocks it when not. A projector locked in while
  /// on Auto from screen keeps the beam it was showing, set by hand.
  void _keepSettings(
    AppStateProvider provider,
    String planId,
    String deviceId,
    Map<String, dynamic>? inputs,
    SettingsApproval? approval,
  ) {
    final plan = provider.avFloorPlans.where((p) => p.id == planId).firstOrNull;
    if (plan == null) return;
    final shown =
        _shownDevices(plan).where((d) => d.id == deviceId).firstOrNull;
    final stored = plan.devices.where((d) => d.id == deviceId).firstOrNull;
    if (shown == null || stored == null) return;
    final wasLocked = stored.approval != null;
    var next = stored.copyWith(
      calc: inputs,
      approval: approval,
      clearApproval: approval == null,
    );
    if (approval != null && stored.autoThrow) {
      next = next.copyWith(
        autoThrow: false,
        fov: shown.fov,
        range: shown.range,
      );
    }
    provider.updateAvPlanDevice(
      planId,
      next,
      what: approval != null
          ? 'Lock in ${stored.label}'
          : wasLocked
          ? 'Unlock ${stored.label}'
          : 'Keep the calculation for ${stored.label}',
    );
  }

  /// Lock in from the bar, without opening the calculator.
  Future<void> _lockInFromBar(
    AppStateProvider provider,
    FloorPlan plan,
    PlanDevice device,
  ) async {
    final name = provider.profileName.trim();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Lock in ${device.label}?'),
        content: Text(
          'Its angle, reach and size are kept as approved by '
          '${name.isEmpty ? 'you' : name}, and cannot be changed until it is '
          'unlocked.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            key: const ValueKey('plan_lock_in_confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Lock in'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _keepSettings(
      provider,
      plan.id,
      device.id,
      null,
      SettingsApproval(
        name: name.isEmpty ? 'Unknown' : name,
        email: provider.userEmail.trim(),
        at: DateTime.now(),
      ),
    );
  }

  /// Unlock from the bar, after asking.
  Future<void> _unlockFromBar(
    AppStateProvider provider,
    FloorPlan plan,
    PlanDevice device,
  ) async {
    final a = device.approval;
    if (a == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Unlock ${device.label}?'),
        content: Text(
          'Its numbers were approved by ${a.label}. Unlocking takes the '
          'approval off.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            key: const ValueKey('plan_unlock_confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Unlock'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _keepSettings(provider, plan.id, device.id, null, null);
  }

  /// Pairs [device] with [otherId], or back to the nearest with ''. Both
  /// ends say so, and anything either was paired with before is let go.
  void _pairDevice(
    AppStateProvider provider,
    FloorPlan plan,
    PlanDevice device,
    String otherId,
  ) {
    final ends = {device.id, if (otherId.isNotEmpty) otherId};
    final next = [
      for (final d in plan.devices)
        if (d.id == device.id)
          d.copyWith(pairedWith: otherId)
        else if (d.id == otherId)
          d.copyWith(pairedWith: device.id)
        else if (ends.contains(d.pairedWith))
          d.copyWith(pairedWith: '')
        else
          d,
    ];
    provider.updateAvFloorPlan(plan.copyWith(devices: next));
  }

  /// Which screen a projector is paired with, or which projector a screen.
  Widget _pairMenu(
    AppStateProvider provider,
    FloorPlan plan,
    PlanDevice device, {
    ValueChanged<String>? onPaired,
  }) {
    final want = partnerShape(device.shape);
    final others = plan.devices.where((d) => d.shape == want).toList()
      ..sort((a, b) => a.label.compareTo(b.label));
    final partner = projectionPartner(_shownDevices(plan), device);
    final set = device.pairedWith.isNotEmpty &&
        others.any((d) => d.id == device.pairedWith);
    return PopupMenuButton<String>(
      key: const ValueKey('plan_pair_menu'),
      tooltip: 'Which ${want == 'screen' ? 'screen' : 'projector'} this is '
          'paired with',
      onSelected: (id) {
        _pairDevice(provider, plan, device, id);
        onPaired?.call(id);
      },
      itemBuilder: (_) => [
        CheckedPopupMenuItem(
          value: '',
          checked: !set,
          child: const Text('Nearest'),
        ),
        for (final d in others)
          CheckedPopupMenuItem(
            key: ValueKey('plan_pair_${d.id}'),
            value: d.id,
            checked: set && device.pairedWith == d.id,
            child: Text(d.label),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.link, size: 16),
            const SizedBox(width: 4),
            Text(
              partner == null
                  ? 'No ${want == 'screen' ? 'screen' : 'projector'}'
                  : '${set ? 'Paired' : 'Nearest'}: ${partner.label}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const Icon(Icons.arrow_drop_down, size: 18),
          ],
        ),
      ),
    );
  }

  /// Turns or moves the selected half of a projector and screen pair so the
  /// projector hits the screen square on.
  List<Widget> _squareControls(
    AppStateProvider provider,
    FloorPlan plan,
    PlanDevice device,
  ) {
    final theme = Theme.of(context);
    final pair = _squarePair(_shownDevices(plan));
    if (pair == null) return const [];
    final screen = pair.screen;
    final projector = pair.projector;
    final off = offAxisAngle(screen.pos, screen.rotation, projector.pos);
    final aim = angleBetweenRotations(
      projector.rotation,
      rotationToward(projector.pos, screen.pos),
    );
    final ppf = plan.pixelsPerFoot;
    final dist = (projector.pos - screen.pos).distance;
    String deg(double v) => '${v.toStringAsFixed(v < 10 ? 1 : 0)}°';
    void save(PlanDevice d, String what) =>
        provider.updateAvPlanDevice(plan.id, d, what: what);

    return [
      const SizedBox(width: 8),
      Tooltip(
        message: 'How far ${projector.label} sits off the line square to '
            '${screen.label}, and how far it is aimed off the screen',
        child: Text(
          '${deg(off)} off square · aimed ${deg(aim)} off'
          '${ppf > 0 ? ' · ${(dist / ppf).toStringAsFixed(1)} ft' : ''}',
          key: const ValueKey('plan_square_readout'),
          style: theme.textTheme.bodySmall,
        ),
      ),
      if (device.shape == 'projector') ...[
        TextButton.icon(
          key: const ValueKey('plan_square_projector'),
          icon: const Icon(Icons.crop_square, size: 16),
          label: const Text('Square to screen'),
          // Faces the screen's way back and steps onto its center line,
          // keeping the distance.
          onPressed: () => save(
            projector.copyWith(
              rotation: squareToScreen(screen.rotation),
              pos: pointOnCenterLine(screen.pos, screen.rotation, dist),
            ),
            'Square ${projector.label} to ${screen.label}',
          ),
        ),
        if (!projector.autoThrow && projector.approval == null)
          TextButton.icon(
            key: const ValueKey('plan_throw_to_screen'),
            icon: const Icon(Icons.fit_screen, size: 16),
            label: const Text('Throw to screen'),
            // Reaches the screen and zooms to fill it, so the image drawn at
            // the end of the throw is the screen.
            onPressed: () => save(
              projector.copyWith(
                range: dist.clamp(20.0, 20000.0),
                fov: beamAngleToFill(dist, screen.width).clamp(5.0, 180.0),
                showFov: true,
              ),
              'Throw ${projector.label} to ${screen.label}',
            ),
          ),
        TextButton.icon(
          key: const ValueKey('plan_aim_projector'),
          icon: const Icon(Icons.center_focus_strong, size: 16),
          label: const Text('Aim at screen'),
          onPressed: () => save(
            projector.copyWith(
              rotation: rotationToward(projector.pos, screen.pos),
            ),
            'Aim ${projector.label} at ${screen.label}',
          ),
        ),
      ] else
        TextButton.icon(
          key: const ValueKey('plan_square_screen'),
          icon: const Icon(Icons.crop_square, size: 16),
          label: const Text('Square to projector'),
          onPressed: () => save(
            screen.copyWith(
              rotation: rotationToward(screen.pos, projector.pos),
            ),
            'Square ${screen.label} to ${projector.label}',
          ),
        ),
    ];
  }

  /// A dot in [device]'s cone color. Click to pick another.
  Widget _coneColorDot(
    AppStateProvider provider,
    String planId,
    PlanDevice device,
  ) => Tooltip(
    message: 'Color of the ${deviceFovLabel(device.shape).toLowerCase()}',
    child: InkWell(
      key: ValueKey('plan_cone_color_${device.id}'),
      customBorder: const CircleBorder(),
      onTap: () => _pickConeColor(provider, planId, device),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: device.fovColor,
            shape: BoxShape.circle,
            border: Border.all(color: Theme.of(context).dividerColor),
          ),
        ),
      ),
    ),
  );

  /// One dot per contrast band of [device]'s working area, in the color it
  /// is drawn. Click one to pick its own.
  Widget _bandColorDots(
    AppStateProvider provider,
    String planId,
    PlanDevice device,
  ) {
    final theme = Theme.of(context);
    final target = provider.avContrastTarget;
    Color shown(double c) {
      final own = device.rangeColors[c.round()];
      if (own != null) return Color(own);
      if (c < target) return const Color(0xFFEF6C00);
      return device.coneColor != 0 ? device.fovColor : kPlanBandColor;
    }

    return Wrap(
      spacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('Ranges', style: theme.textTheme.bodySmall),
        for (final (c, what) in kContrastTargets)
          Tooltip(
            message: '$what (${c.round()}:1)',
            child: InkWell(
              key: ValueKey('plan_band_color_${device.id}_${c.round()}'),
              borderRadius: BorderRadius.circular(4),
              onTap: () async {
                final picked = await showColorWheelDialog(
                  context,
                  initial: shown(c),
                  title: '${device.label} - ${c.round()}:1',
                );
                if (picked == null || !mounted) return;
                final now = provider.avFloorPlanById(planId)?.devices
                    .where((d) => d.id == device.id)
                    .firstOrNull;
                if (now == null) return;
                provider.updateAvPlanDevice(
                  planId,
                  now.copyWith(
                    rangeColors: {
                      ...now.rangeColors,
                      c.round(): picked.toARGB32(),
                    },
                    showFov: true,
                  ),
                  what: 'Color ${device.label}',
                );
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: shown(c),
                      shape: BoxShape.circle,
                      border: Border.all(color: theme.dividerColor),
                    ),
                  ),
                  const SizedBox(width: 3),
                  Text('${c.round()}:1', style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _pickConeColor(
    AppStateProvider provider,
    String planId,
    PlanDevice device,
  ) async {
    final picked = await showColorWheelDialog(
      context,
      initial: device.fovColor,
      title: 'Color for ${device.label}',
    );
    if (picked == null || !mounted) return;
    final now = provider.avFloorPlanById(planId)?.devices
        .where((d) => d.id == device.id)
        .firstOrNull;
    if (now == null) return;
    provider.updateAvPlanDevice(
      planId,
      now.copyWith(coneColor: picked.toARGB32(), showFov: true),
      what: 'Color ${device.label}',
    );
  }

  /// Every cone, throw and viewing angle on the sheet, each shown or hidden
  /// and colored on its own.
  Future<void> _showConeList(AppStateProvider provider, String planId) async {
    await showMovableDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      builder: (ctx) => AlertDialog(
        alignment: Alignment.topRight,
        title: const Text('Throws and angles'),
        content: SizedBox(
          width: 380,
          // Read live, so a switch or a color shows at once.
          child: ListenableBuilder(
            listenable: provider,
            builder: (ctx, _) {
              final plan = provider.avFloorPlanById(planId);
              final devices = [
                ...?plan?.devices.where((d) => deviceShapeHasFov(d.shape)),
              ]..sort((a, b) => a.label.compareTo(b.label));
              if (plan == null || devices.isEmpty) {
                return const Text('Nothing on this sheet has a cone.');
              }
              void setAll(bool v) {
                _conesShownFor(v);
                provider.updateAvFloorPlan(
                  plan.copyWith(
                    devices: [
                      for (final d in plan.devices)
                        deviceShapeHasFov(d.shape) ? d.copyWith(showFov: v) : d,
                    ],
                  ),
                );
              }

              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SwitchListTile(
                    key: const ValueKey('plan_cone_all'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('All'),
                    value: devices.every((d) => d.showFov),
                    onChanged: setAll,
                  ),
                  const Divider(height: 1),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final d in devices) ...[
                          Row(
                            children: [
                              _coneColorDot(provider, planId, d),
                              Icon(cablingDeviceIcon(d.shape), size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${d.label} - '
                                  '${deviceFovLabel(d.shape).toLowerCase()}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (d.coneColor != 0 || d.rangeColors.isNotEmpty)
                                IconButton(
                                  key: ValueKey('plan_cone_reset_${d.id}'),
                                  tooltip: 'Back to the usual colors',
                                  icon: const Icon(
                                    Icons.format_color_reset,
                                    size: 18,
                                  ),
                                  onPressed: () => provider.updateAvPlanDevice(
                                    planId,
                                    d.copyWith(coneColor: 0, rangeColors: {}),
                                    what: 'Color ${d.label}',
                                  ),
                                ),
                              Switch(
                                key: ValueKey('plan_cone_show_${d.id}'),
                                value: d.showFov,
                                onChanged: (v) {
                                  _conesShownFor(v);
                                  provider.updateAvPlanDevice(
                                    planId,
                                    d.copyWith(showFov: v),
                                    what: v ? 'Show the cone' : 'Hide the cone',
                                  );
                                },
                              ),
                            ],
                          ),
                          // A screen's working area is a band per content
                          // type, each colored on its own.
                          if (d.hasFace)
                            Padding(
                              padding: const EdgeInsets.only(
                                left: 30,
                                bottom: 6,
                              ),
                              child: _bandColorDots(provider, planId, d),
                            ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  /// Readable from, for the screen or display being checked: its image
  /// height, and how far the seat is and what it makes of the image once
  /// one is picked or typed. Null without a scale or a device to check.
  ({
    PlanDevice device,
    double heightFt,
    double distanceFt,
    double? offAxis,
    Readability? result,
  })?
  _readableCheck(FloorPlan plan) {
    final ppf = plan.pixelsPerFoot;
    if (ppf <= 0) return null;
    final device = _shownDevices(plan)
        .where((d) => d.id == _viewerFor)
        .firstOrNull;
    if (device == null) return null;
    final heightFt = planImageHeight(device.shape, device.width) / ppf;
    if (heightFt <= 0) return null;
    final spot = _viewerSpot;
    final distanceFt = spot != null
        ? (spot - device.pos).distance / ppf
        : _viewerTypedFt;
    final offAxis = spot == null
        ? null
        : offAxisAngle(device.pos, device.rotation, spot);
    return (
      device: device,
      heightFt: heightFt,
      distanceFt: distanceFt,
      offAxis: offAxis,
      result: distanceFt > 0
          ? readabilityAt(
              height: heightFt,
              distance: distanceFt,
              offAxis: offAxis ?? 0,
              content: _readingContent,
            )
          : null,
    );
  }

  /// A cone turned on is one somebody wants to see: Viewing angles comes
  /// back on with it, or the switch would seem to do nothing.
  void _conesShownFor(bool on) {
    if (on && _conesOff && mounted) setState(() => _conesOff = false);
  }

  /// Turns Readable from off.
  void _stopViewer() {
    if (_tool == _PlanTool.viewer) _tool = _PlanTool.none;
    _viewerFor = '';
    _viewerSpot = null;
    _viewerTypedFt = 0;
    _viewerField.clear();
  }

  /// The Readable from chip for a screen or display, and while it is on, the
  /// distance field and what the seat makes of the image.
  List<Widget> _readableControls(FloorPlan plan, PlanDevice device) {
    if (planImageHeight(device.shape, device.width) <= 0) return const [];
    // No scale, no distances: shown anyway, so it does not just vanish, and
    // a click starts setting the scale.
    if (plan.pixelsPerFoot <= 0) {
      return [
        FilterChip(
          key: const ValueKey('plan_device_readable'),
          avatar: const Icon(Icons.visibility_outlined, size: 16),
          label: const Text('Readable from'),
          tooltip: 'Needs the sheet\'s scale. Click to set it: draw a line '
              'over something of known length.',
          selected: false,
          onSelected: (_) {
            setState(() {
              _stopViewer();
              _tool = _PlanTool.scale;
              _scaleStart = null;
              _scaleHover = null;
            });
            _snack('Readable from needs the sheet\'s scale. Click one end of '
                'something whose length you know, then the other end.');
          },
        ),
      ];
    }
    final theme = Theme.of(context);
    final on = _tool == _PlanTool.viewer && _viewerFor == device.id;
    final check = on ? _readableCheck(plan) : null;
    final result = check?.result;
    return [
      FilterChip(
        key: const ValueKey('plan_device_readable'),
        avatar: const Icon(Icons.visibility_outlined, size: 16),
        label: const Text('Readable from'),
        tooltip: 'Click a seat on the plan, or type a distance, to see '
            'whether this image reads from there for the content on it: '
            '4 to 8 image heights out, within '
            '${kReadableHalfAngle.round()}° either side',
        selected: on,
        onSelected: (v) {
          setState(() {
            _stopViewer();
            if (v) {
              _tool = _PlanTool.viewer;
              _viewerFor = device.id;
            }
          });
          if (v) _snack('Click where the viewer sits, or type a distance.');
        },
      ),
      if (check != null) ...[
        PopupMenuButton<ReadingContent>(
          key: const ValueKey('plan_device_readable_content'),
          tooltip: 'What is on the image: the plan shades where it reads, '
              'and marks where each other kind of content stops reading',
          initialValue: _readingContent,
          onSelected: (c) => setState(() => _readingContent = c),
          itemBuilder: (_) => [
            for (final c in ReadingContent.values)
              CheckedPopupMenuItem(
                key: ValueKey('plan_device_readable_content_${c.name}'),
                value: c,
                checked: c == _readingContent,
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(c.label),
                  subtitle: Text(
                    'Readable to ${c.heights.round()} x the image height, '
                    '${feetAndCm(c.reach(check.heightFt))} here',
                  ),
                ),
              ),
          ],
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.article_outlined, size: 16),
              const SizedBox(width: 4),
              Text(_readingContent.label, style: theme.textTheme.bodySmall),
              const Icon(Icons.arrow_drop_down, size: 18),
            ],
          ),
        ),
        SizedBox(
          width: 130,
          child: TextField(
            key: const ValueKey('plan_device_readable_distance'),
            controller: _viewerField,
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'or type 25\' 6"',
            ),
            style: theme.textTheme.bodySmall,
            onChanged: (t) => setState(() {
              _viewerSpot = null;
              _viewerTypedFt = parseFeetInches(t) ?? 0;
            }),
          ),
        ),
        Tooltip(
          message: '${_readingContent.label} reads out to '
              '${_readingContent.heights.round()} image heights. Out to 8 '
              'it can be watched but not read.',
          child: Text(
            [
              'Image ${feetAndCm(check.heightFt)} high',
              'readable to '
                  '${feetAndCm(_readingContent.reach(check.heightFt))}',
              if (result != null)
                'viewer ${feetAndCm(check.distanceFt)}'
                    '${check.offAxis == null ? '' : ', ${check.offAxis!.round()}° off center'}',
            ].join(' · '),
            key: const ValueKey('plan_device_readable_readout'),
            style: theme.textTheme.bodySmall,
          ),
        ),
        if (result != null)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                result.ok ? Icons.check_circle : Icons.cancel,
                size: 16,
                color: result.ok ? _kReadableOk : theme.colorScheme.error,
              ),
              const SizedBox(width: 4),
              Text(
                result.label,
                key: const ValueKey('plan_device_readable_result'),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: result.ok ? null : theme.colorScheme.error,
                ),
              ),
            ],
          ),
        // Every content type from this seat, not just the one picked.
        if (result != null && result != Readability.offToSide)
          Text(
            _contentSummary(contentReadAt(
              height: check.heightFt,
              distance: check.distanceFt,
              offAxis: check.offAxis ?? 0,
            )),
            key: const ValueKey('plan_device_readable_content_summary'),
            style: theme.textTheme.bodySmall,
          ),
      ],
    ];
  }

  /// "Reads video, slides; too far for documents, spreadsheets".
  static String _contentSummary(List<ReadingContent> reads) {
    String names(Iterable<ReadingContent> cs) =>
        cs.map((c) => c.short.toLowerCase()).join(', ');
    final not = ReadingContent.values.where((c) => !reads.contains(c));
    if (not.isEmpty) return 'Reads all content';
    if (reads.isEmpty) return 'Too far for any content';
    return 'Reads ${names(reads)}; too far for ${names(not)}';
  }

  /// The bar for the selected device: which way it faces and its cone.
  Widget _deviceBar(AppStateProvider provider, FloorPlan plan) {
    final theme = Theme.of(context);
    final device = _shownDevices(plan)
        .where((d) => d.id == _selectedDeviceId)
        .firstOrNull;
    if (device == null) return const SizedBox.shrink();
    final ppf = plan.pixelsPerFoot;
    final reachMin = ppf > 0 ? 1.0 : 20.0;
    final reachMax = ppf > 0 ? 150.0 : 3000.0;
    final reach = ppf > 0 ? device.range / ppf : device.range;
    // Live while dragging, saved once on release. Click the number to type.
    Widget slider({
      required ValueKey<String> key,
      required String label,
      required double value,
      required double min,
      required double max,
      int? divisions,
      required String Function(double) format,
      double? Function(String)? parse,
      double? typedMin,
      double? typedMax,
      required PlanDevice Function(double) apply,
      required String what,
    }) => NumberDial(
      sliderKey: key,
      label: label,
      value: value,
      min: min,
      max: max,
      divisions: divisions,
      format: format,
      parse: parse,
      typedMin: typedMin,
      typedMax: typedMax,
      onChanged: (v) => _previewDevice(apply(v)),
      onChangeEnd: (_) => _commitPreview(provider, plan, what),
    );
    String deg(double v) => '${v.round()}°';
    String px(double v) => '${v.round()} px';
    void turn(double by) => provider.updateAvPlanDevice(
      plan.id,
      device.copyWith(rotation: normalizeDegrees(device.rotation + by)),
      what: 'Turn ${device.label}',
    );
    // The bar's controls in named boxes; a box with nothing in it for this
    // device is left out.
    List<Widget> section(String name, List<Widget> items) => items.isEmpty
        ? const []
        : [
            ToolGroup(
              key: ValueKey('plan_device_group_$name'),
              header: ToolGroupName(name),
              children: items,
            ),
          ];

    // Readable from gets its own row: it grows when turned on.
    final readable = section('Readable from', _readableControls(plan, device));

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
      Wrap(
        spacing: 10,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(cablingDeviceIcon(device.shape), size: 18),
          Text(device.label, style: theme.textTheme.titleSmall),
          ...section('Aim', [
          if (deviceShapeHasFov(device.shape)) ...[
            avRowIcon(Icons.rotate_left, 'Turn 15° left', () => turn(-15)),
            avRowIcon(Icons.rotate_right, 'Turn 15° right', () => turn(15)),
            slider(
              key: const ValueKey('plan_device_bar_rotation'),
              label: 'Facing',
              value: device.rotation,
              min: 0,
              max: 355,
              divisions: 71,
              format: deg,
              typedMin: -3600,
              typedMax: 3600,
              apply: (v) => device.copyWith(rotation: normalizeDegrees(v)),
              what: 'Turn ${device.label}',
            ),
          ],
          if (deviceShapeHasFov(device.shape))
            FilterChip(
              key: const ValueKey('plan_device_fov'),
              avatar: const Icon(Icons.change_history, size: 16),
              label: Text(
                '${deviceFovLabel(device.shape)} ${device.fov.round()}°',
              ),
              selected: device.showFov,
              onSelected: (v) {
                _conesShownFor(v);
                provider.updateAvPlanDevice(
                  plan.id,
                  device.copyWith(showFov: v),
                  what: v ? 'Show the cone' : 'Hide the cone',
                );
              },
            ),
          if (deviceShapeHasFov(device.shape))
            _coneColorDot(provider, plan.id, device),
          ]),
          ...section('Place', [
          if (plan.walls case final walls? when ppf > 0)
            Builder(builder: (context) {
              final d = walls.distancesFrom(device.pos);
              final outside = d.values.any((v) => v < 0);
              return Text(
                outside
                    ? 'Outside the room walls'
                    : [
                        for (final e in d.entries)
                          '${e.key} ${formatFeetInches(e.value / ppf)}',
                      ].join(' · '),
                key: const ValueKey('plan_device_walls'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: outside ? theme.colorScheme.error : null,
                ),
              );
            }),
          // Locked in: who approved it, and the way to unlock. Its angle,
          // reach and size are not offered for editing while it is.
          if (_canLockIn(device.shape))
            if (device.approval case final a?) ...[
              Tooltip(
                message: 'Locked in. Unlock to change its angle, reach or '
                    'size.',
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.verified, size: 16,
                        color: theme.colorScheme.primary),
                    const SizedBox(width: 4),
                    Text(
                      'Approved by ${a.label}',
                      key: const ValueKey('plan_device_approved'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              TextButton(
                key: const ValueKey('plan_device_unlock'),
                onPressed: () => _unlockFromBar(provider, plan, device),
                child: const Text('Unlock'),
              ),
            ] else
              TextButton.icon(
                key: const ValueKey('plan_device_lock_in'),
                icon: const Icon(Icons.verified_outlined, size: 16),
                label: const Text('Lock in'),
                onPressed: () => _lockInFromBar(provider, plan, device),
              ),
          ]),
          ...section('Cone and throw', [
          if (device.shape == 'projector' && device.approval == null) ...[
            FilterChip(
              key: const ValueKey('plan_device_auto_throw'),
              avatar: const Icon(Icons.auto_fix_high, size: 16),
              label: const Text('Auto from screen'),
              tooltip: device.autoThrow
                  ? 'The angle and reach follow the paired screen and the '
                      'lens. Turn off to set them by hand.'
                  : 'Throw at the paired screen: reach to it, and the angle '
                      'that fills it within the lens zoom',
              selected: device.autoThrow,
              onSelected: (v) => provider.updateAvPlanDevice(
                plan.id,
                // Turned off, it keeps the beam it was showing.
                device.copyWith(autoThrow: v, showFov: v || device.showFov),
                what: v
                    ? 'Throw ${device.label} at its screen'
                    : 'Set ${device.label} by hand',
              ),
            ),
            if (device.autoThrow)
              Builder(builder: (context) {
                final f = _fitted(provider, _shownDevices(plan), device);
                final warn = theme.colorScheme.error;
                return Text(
                  f == null
                      ? 'No screen to throw at - pair one'
                      : '${device.fov.round()}° · '
                          '${ppf > 0 ? formatFeetInches(f.range / ppf) : px(f.range)}'
                          '${f.zoom < 0 ? ' · too close: the image is bigger '
                              'than the screen at the widest zoom' : f.zoom > 0 ? ' · too far: the image falls '
                              'short of the screen at the longest zoom' : ''}',
                  key: const ValueKey('plan_device_auto_readout'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: f == null || f.zoom != 0 ? warn : null,
                  ),
                );
              }),
          ],
          if (deviceShapeHasFov(device.shape) &&
              device.showFov &&
              device.approval == null &&
              !(device.shape == 'projector' && device.autoThrow)) ...[
            slider(
              key: const ValueKey('plan_device_bar_fov'),
              label: 'Angle',
              value: device.fov,
              min: 5,
              max: 180,
              divisions: 35,
              format: deg,
              apply: (v) => device.copyWith(fov: v),
              what: 'Edit ${device.label}',
            ),
            if (reachIsDerived(device.shape))
              Tooltip(
                message: device.shape == 'projector'
                    ? 'The throw: to its paired screen, else its own throw '
                        'distance or the room\'s.'
                    : 'Six image heights: the farthest seat that can still '
                        'read it. Follows its size.',
                child: Text(
                  'Reach ${ppf > 0 ? formatFeetInches(device.range / ppf) : px(device.range)}',
                  key: const ValueKey('plan_device_derived_reach'),
                  style: theme.textTheme.bodySmall,
                ),
              )
            else
              slider(
                key: const ValueKey('plan_device_bar_reach'),
                label: 'Reach',
                value: reach,
                min: reachMin,
                max: reachMax,
                format: ppf > 0 ? formatFeetInches : px,
                parse: ppf > 0 ? parseFeetInches : null,
                typedMax: ppf > 0 ? 20000 / ppf : 20000,
                apply: (v) => device.copyWith(range: ppf > 0 ? v * ppf : v),
                what: 'Edit ${device.label}',
              ),
          ],
          ]),
          ...section('Size', [
          if (device.shape == 'screen' && ppf > 0 && device.approval == null)
            TextButton.icon(
              key: const ValueKey('plan_device_screen_size'),
              icon: const Icon(Icons.aspect_ratio, size: 16),
              label: const Text('Size'),
              onPressed: () async {
                final size = await _askScreenSize(device.width / ppf);
                if (size == null || !mounted) return;
                provider.updateAvPlanDevice(
                  plan.id,
                  device.copyWith(width: size.widthFt * ppf),
                  what: 'Size ${device.label}',
                );
              },
            ),
          // A screen on a scaled sheet sizes by its diagonal, live: the
          // screen, its viewing angle and its reach redraw as it is dragged,
          // to try sizes in the room. Saved as one step on release.
          if (device.shape == 'screen' && ppf > 0 && device.approval == null)
            slider(
              key: const ValueKey('plan_device_bar_diagonal'),
              label: 'Diagonal',
              value: (device.width / ppf * _screenDiagonalPerWidth * 12)
                  .clamp(50.0, 300.0)
                  .toDouble(),
              min: 50,
              max: 300,
              divisions: 250,
              format: (v) => '${v.round()}"  '
                  '(${formatFeetInches(v / 12 / _screenDiagonalPerWidth)} '
                  'wide)',
              parse: (t) => double.tryParse(t.replaceAll('"', '').trim()),
              typedMin: 20,
              typedMax: 600,
              apply: (v) => device.copyWith(
                width: v / 12 / _screenDiagonalPerWidth * ppf,
              ),
              what: 'Resize ${device.label}',
            )
          else if (device.hasFace && device.approval == null)
            slider(
              key: const ValueKey('plan_device_bar_width'),
              label: 'Width',
              value: ppf > 0 ? device.width / ppf : device.width,
              min: ppf > 0 ? 2 : 20,
              max: ppf > 0 ? 40 : 1000,
              format: ppf > 0 ? formatFeetInches : px,
              parse: ppf > 0 ? parseFeetInches : null,
              typedMin: ppf > 0 ? 4 / ppf : 4,
              typedMax: ppf > 0 ? 20000 / ppf : 20000,
              apply: (v) => device.copyWith(width: ppf > 0 ? v * ppf : v),
              what: 'Resize ${device.label}',
            ),
          ]),
          ...section('Projection', [
          if (device.shape == 'projector')
            Tooltip(
              message: device.throwFt > 0
                  ? 'This projector\'s own throw distance. Click to change it.'
                  : 'Uses the room\'s throw distance. Click to give this '
                      'projector its own.',
              child: TextButton.icon(
                key: const ValueKey('plan_device_throw'),
                icon: const Icon(Icons.settings_ethernet, size: 16),
                label: Text(
                  device.throwFt > 0
                      ? 'Throw ${formatFeetInches(device.throwFt)}'
                      : provider.avThrowDistanceFt > 0
                      ? 'Throw ${formatFeetInches(provider.avThrowDistanceFt)}'
                            ' (room)'
                      : 'Set throw',
                ),
                onPressed: () =>
                    _editProjectorThrow(provider, plan.id, device),
              ),
            ),
          if (partnerShape(device.shape).isNotEmpty &&
              plan.devices.any((d) => d.shape == partnerShape(device.shape)))
            _pairMenu(provider, plan, device),
          if (device.shape == 'projector' || device.shape == 'screen')
            FilledButton.tonalIcon(
              key: const ValueKey('plan_device_calculator'),
              icon: const Icon(Icons.calculate_outlined, size: 16),
              label: Text(device.shape == 'projector'
                  ? 'Projection calculator'
                  : 'Calculator'),
              onPressed: () =>
                  _openProjectionCalculator(provider, plan, device),
            ),
          ..._squareControls(provider, plan, device),
          ]),
          FilterChip(
            key: const ValueKey('plan_device_lock'),
            avatar: Icon(
              device.locked ? Icons.lock : Icons.lock_open,
              size: 16,
            ),
            label: Text(device.locked ? 'Locked' : 'Lock'),
            tooltip: device.locked
                ? 'Unlock so it can be dragged again'
                : 'Lock it in place so it cannot be dragged or nudged',
            selected: device.locked,
            onSelected: (v) => provider.updateAvPlanDevice(
              plan.id,
              device.copyWith(locked: v),
              what: v ? 'Lock ${device.label}' : 'Unlock ${device.label}',
            ),
          ),
          TextButton.icon(
            icon: const Icon(Icons.edit_outlined, size: 16),
            label: const Text('Edit'),
            onPressed: () => _showDeviceEditor(provider, plan, device),
          ),
          avRowIcon(
            Icons.delete_outline,
            'Take it off this sheet',
            () {
              provider.removeAvPlanDevice(plan.id, device.id);
              setState(() {
                _selectedDeviceId = '';
                _stopViewer();
              });
            },
            danger: true,
          ),
          TextButton.icon(
            icon: const Icon(Icons.close, size: 16),
            label: const Text('Done'),
            onPressed: () => setState(() {
              _selectedDeviceId = '';
              _stopViewer();
            }),
          ),
        ],
      ),
      if (readable.isNotEmpty) ...[
        const SizedBox(height: 6),
        ...readable,
      ],
        ],
      ),
    );
  }

  /// Name, direction and cone for one placed device. The reach is in feet
  /// once the sheet is calibrated, in plan pixels until then.
  Future<void> _showDeviceEditor(
    AppStateProvider provider,
    FloorPlan plan,
    PlanDevice device,
  ) async {
    final name = TextEditingController(text: device.label);
    final ppf = plan.pixelsPerFoot;
    final feet = ppf > 0;
    var rotation = device.rotation;
    var showFov = device.showFov;
    var fov = device.fov;
    final catalogFov = catalogConeAngle(
      device.shape,
      _templatesFor(provider, device.deviceKey).firstOrNull,
    )?.clamp(5.0, 180.0);
    final reachMin = feet ? 1.0 : 20.0;
    final reachMax = feet ? 150.0 : 3000.0;
    var reach = feet ? device.range / ppf : device.range;
    final widthMin = feet ? 2.0 : 20.0;
    final widthMax = feet ? 40.0 : 1000.0;
    var width = feet ? device.width / ppf : device.width;
    String deg(double v) => '${v.round()}°';
    String length(double v) => feet ? formatFeetInches(v) : '${v.round()} px';
    final parseLength = feet ? parseFeetInches : null;

    // Every change is drawn on the sheet behind the dialog as it is made.
    // Pairing saves at once; kept here so the preview and Save carry it.
    var paired = device.pairedWith;

    void live(void Function() change) {
      change();
      _previewDevice(
        device.copyWith(
          pairedWith: paired,
          rotation: normalizeDegrees(rotation),
          showFov: showFov,
          fov: fov,
          range: reachIsDerived(device.shape)
              ? device.range
              : feet
              ? reach * ppf
              : reach,
          width: feet ? width * ppf : width,
        ),
      );
    }

    final saved = await showMovableDialog<bool>(
      context: context,
      // Clear, and off to the side, so the sheet stays in view.
      barrierColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          alignment: Alignment.bottomLeft,
          title: Row(
            children: [
              Icon(cablingDeviceIcon(device.shape)),
              const SizedBox(width: 10),
              Expanded(child: Text(device.label)),
            ],
          ),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const ValueKey('plan_device_name'),
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Label'),
                ),
                if (partnerShape(device.shape).isNotEmpty &&
                    plan.devices.any(
                      (d) => d.shape == partnerShape(device.shape),
                    )) ...[
                  const SizedBox(height: 12),
                  Builder(
                    builder: (_) {
                      // Read live, so the menu shows the pair just picked.
                      final sheet = provider.avFloorPlanById(plan.id) ?? plan;
                      final now = sheet.devices
                              .where((d) => d.id == device.id)
                              .firstOrNull ??
                          device;
                      return _pairMenu(
                        provider,
                        sheet,
                        now.copyWith(pairedWith: paired),
                        onPaired: (id) => setLocal(() => live(() => paired = id)),
                      );
                    },
                  ),
                ],
                if (deviceShapeHasFov(device.shape)) ...[
                  const SizedBox(height: 16),
                  NumberDial(
                    sliderKey: const ValueKey('plan_device_rotation'),
                    label: 'Facing',
                    value: rotation,
                    min: 0,
                    max: 355,
                    divisions: 71,
                    format: deg,
                    typedMin: -3600,
                    typedMax: 3600,
                    sliderWidth: null,
                    onChanged: (v) => setLocal(
                      () => live(() => rotation = normalizeDegrees(v)),
                    ),
                  ),
                ],
                if (device.hasFace)
                  NumberDial(
                    sliderKey: const ValueKey('plan_device_width'),
                    label: 'Width',
                    value: width,
                    min: widthMin,
                    max: widthMax,
                    format: length,
                    parse: parseLength,
                    typedMin: feet ? 4 / ppf : 4,
                    typedMax: feet ? 20000 / ppf : 20000,
                    sliderWidth: null,
                    onChanged: (v) => setLocal(() => live(() => width = v)),
                  ),
                if (deviceShapeHasFov(device.shape)) ...[
                  SwitchListTile(
                    key: const ValueKey('plan_device_show_fov'),
                    contentPadding: EdgeInsets.zero,
                    title: Text('Show ${deviceFovLabel(device.shape)}'),
                    value: showFov,
                    onChanged: (v) => setLocal(() => live(() => showFov = v)),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: NumberDial(
                          sliderKey: const ValueKey('plan_device_fov_angle'),
                          label: deviceFovLabel(device.shape),
                          value: fov,
                          min: 5,
                          max: 180,
                          divisions: 35,
                          format: deg,
                          sliderWidth: null,
                          // Moving the angle shows the cone it is moving.
                          onChanged: (v) => setLocal(
                            () => live(() {
                              fov = v;
                              showFov = true;
                            }),
                          ),
                        ),
                      ),
                      if (catalogFov != null)
                        TextButton(
                          key: const ValueKey('plan_device_catalog_fov'),
                          onPressed: (catalogFov - fov).abs() < 0.5
                              ? null
                              : () => setLocal(
                                  () => live(() {
                                    fov = catalogFov;
                                    showFov = true;
                                  }),
                                ),
                          child: Text('Catalog: ${catalogFov.round()}°'),
                        ),
                    ],
                  ),
                  if (!reachIsDerived(device.shape))
                  NumberDial(
                    sliderKey: const ValueKey('plan_device_reach'),
                    label: 'Reach',
                    value: reach,
                    min: reachMin,
                    max: reachMax,
                    format: length,
                    parse: parseLength,
                    typedMax: feet ? 20000 / ppf : 20000,
                    sliderWidth: null,
                    onChanged: (v) => setLocal(
                      () => live(() {
                        reach = v;
                        showFov = true;
                      }),
                    ),
                  ),
                  if (!feet)
                    Text(
                      'Use Set scale to set lengths in feet.',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    final label = name.text.trim();
    if (mounted) setState(() => _devicePreview = null);
    if (saved != true) return;
    // A unit on the AV Flow is renamed there, so the name carries to the
    // config, the estimate and every other sheet.
    final nodeId = nodeIdOfDeviceKey(device.deviceKey);
    if (nodeId != null && label.isNotEmpty && label != device.label) {
      provider.renameAvDevice(nodeId, label);
    }
    provider.updateAvPlanDevice(
      plan.id,
      device.copyWith(
        pairedWith: paired,
        label: label.isEmpty ? device.label : label,
        rotation: normalizeDegrees(rotation),
        showFov: showFov,
        fov: fov,
        range: reachIsDerived(device.shape)
            ? device.range
            : feet
            ? reach * ppf
            : reach,
        width: feet ? width * ppf : width,
      ),
      what: 'Edit ${device.label}',
    );
  }

  /// The walls chip: the room's size and area once it has walls.
  String _wallsLabel(FloorPlan plan) {
    final w = plan.walls;
    final ppf = plan.pixelsPerFoot;
    if (w == null || ppf <= 0) return 'Room walls';
    return 'Room ${formatFeetInches(w.frontLength / ppf)} x '
        '${formatFeetInches(w.depth / ppf)} · '
        '${w.squareFeet(ppf).round()} sq ft';
  }

  /// The room's walls: across the front, front to back, the ceiling and
  /// which side of the sheet the front wall is on. [rect] is what was drawn,
  /// or the walls as they are; typed sizes keep its top-left corner.
  Future<void> _editWalls(
    AppStateProvider provider,
    FloorPlan plan,
    Rect rect, {
    bool drawn = false,
  }) async {
    final ppf = plan.pixelsPerFoot;
    if (ppf <= 0) return;
    final old = plan.walls;
    var front = old?.front ?? PlanWallSide.top;
    bool across(PlanWallSide f) =>
        f == PlanWallSide.top || f == PlanWallSide.bottom;
    String ftIn(double ft) => ft <= 0 ? '' : formatFeetInches(ft);
    final sideways = TextEditingController(
      text: ftIn((across(front) ? rect.width : rect.height) / ppf),
    );
    final deep = TextEditingController(
      text: ftIn((across(front) ? rect.height : rect.width) / ppf),
    );
    final ceiling = TextEditingController(text: ftIn(old?.ceilingFt ?? 0));
    final result = await showMovableDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
        final w = parseFeetInches(sideways.text) ?? 0;
        final d = parseFeetInches(deep.text) ?? 0;
        Widget box(TextEditingController c, String label, Key key) =>
            TextField(
              key: key,
              controller: c,
              decoration: InputDecoration(
                labelText: label,
                hintText: '24\' 6"',
              ),
              onChanged: (_) => setLocal(() {}),
            );
        return AlertDialog(
          title: const Text('Room walls'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<PlanWallSide>(
                  key: const ValueKey('walls_front'),
                  initialValue: front,
                  decoration:
                      const InputDecoration(labelText: 'Front wall is at the'),
                  items: [
                    for (final e in kPlanWallSideLabels.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => setLocal(() {
                    final next = v ?? front;
                    // The two lengths swap when the front turns a corner.
                    if (across(next) != across(front)) {
                      final t = sideways.text;
                      sideways.text = deep.text;
                      deep.text = t;
                    }
                    front = next;
                  }),
                ),
                const SizedBox(height: 8),
                box(sideways, 'Width, along the front wall',
                    const ValueKey('walls_width')),
                const SizedBox(height: 8),
                box(deep, 'Depth, front to back', const ValueKey('walls_depth')),
                const SizedBox(height: 8),
                box(ceiling, 'Ceiling height', const ValueKey('walls_ceiling')),
                const SizedBox(height: 12),
                Text(
                  w > 0 && d > 0
                      ? '${(w * d).round()} sq ft'
                      : 'Type feet and inches, like 24\'6".',
                  key: const ValueKey('walls_area'),
                  style: Theme.of(ctx).textTheme.titleSmall,
                ),
              ],
            ),
          ),
          actions: [
            if (old != null) ...[
              TextButton(
                key: const ValueKey('walls_remove'),
                onPressed: () => Navigator.of(ctx).pop('remove'),
                child: const Text('Remove'),
              ),
              TextButton(
                key: const ValueKey('walls_redraw'),
                onPressed: () => Navigator.of(ctx).pop('redraw'),
                child: const Text('Draw again'),
              ),
            ],
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('cancel'),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              key: const ValueKey('walls_save'),
              onPressed:
                  w > 0 && d > 0 ? () => Navigator.of(ctx).pop('save') : null,
              child: const Text('Save'),
            ),
          ],
        );
      }),
    );
    if (!mounted || result == null || result == 'cancel') return;
    final now = provider.activeFloorPlan;
    if (now == null) return;
    if (result == 'remove') {
      provider.updateAvFloorPlan(now.copyWith(clearWalls: true));
      return;
    }
    if (result == 'redraw') {
      setState(() {
        _tool = _PlanTool.walls;
        _scaleStart = null;
        _scaleHover = null;
      });
      _snack('Click one corner of the room, then the opposite one.');
      return;
    }
    final w = (parseFeetInches(sideways.text) ?? 0) * ppf;
    final d = (parseFeetInches(deep.text) ?? 0) * ppf;
    final size = across(front) ? Size(w, d) : Size(d, w);
    provider.updateAvFloorPlan(now.copyWith(
      walls: PlanWalls(
        rect: rect.topLeft & size,
        front: front,
        ceilingFt: parseFeetInches(ceiling.text) ?? 0,
      ),
    ));
  }

  /// Asks how long the line just drawn really is, and sets the sheet's scale
  /// from it.
  Future<void> _finishScale(
    AppStateProvider provider,
    Offset start,
    Offset end,
  ) async {
    final plan = provider.activeFloorPlan;
    final pixels = (end - start).distance;
    void reset() => setState(() {
      _tool = _PlanTool.none;
      _scaleStart = null;
      _scaleHover = null;
    });
    if (plan == null) return reset();
    if (pixels < 5) {
      setState(() {
        _scaleStart = null;
        _scaleHover = null;
      });
      _snack('That line is too short - click two points further apart.');
      return;
    }
    final feetField = TextEditingController();
    final inchField = TextEditingController();
    final saved = await showMovableDialog<bool>(
      context: context,
      barrierColor: Colors.transparent,
      builder: (ctx) => AlertDialog(
        alignment: Alignment.bottomLeft,
        title: const Text('How long is that line?'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('It is ${pixels.round()} px on the sheet.'),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('plan_scale_feet'),
                      controller: feetField,
                      autofocus: true,
                      decoration: const InputDecoration(labelText: 'Feet'),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onSubmitted: (_) => Navigator.of(ctx).pop(true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('plan_scale_inches'),
                      controller: inchField,
                      decoration: const InputDecoration(labelText: 'Inches'),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onSubmitted: (_) => Navigator.of(ctx).pop(true),
                    ),
                  ),
                ],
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
            key: const ValueKey('plan_scale_save'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Set scale'),
          ),
        ],
      ),
    );
    final feet = (double.tryParse(feetField.text.trim()) ?? 0) +
        (double.tryParse(inchField.text.trim()) ?? 0) / 12;
    if (!mounted) return;
    reset();
    if (saved != true) return;
    if (feet <= 0) {
      _snack('Enter a length to set the scale.', error: true);
      return;
    }
    final ppf = pixels / feet;
    provider.updateAvFloorPlan(plan.copyWith(pixelsPerFoot: ppf));
    _snack('Scale set: ${ppf.toStringAsFixed(1)} px per foot.');
  }

  void _onPlanTap(
    AppStateProvider provider,
    Offset at,
    CablingSchematic drawing,
    List<_PlanRun> runs,
  ) {
    switch (_tool) {
      case _PlanTool.notation:
        final plan = provider.activeFloorPlan;
        if (plan == null) return;
        // Selecting, not drawing: a shape is dragged out, and a tap is how you
        // pick one up to recolor, relabel or delete it. Picking one up takes
        // the keyboard too, so Delete removes it.
        _selectNote(annotationAt(plan.annotations, at)?.id ?? '');
      case _PlanTool.none:
        // Clicking a run picks it up: its count and the way it is routed are
        // both things that get worked out standing in front of the plan, and
        // both used to mean leaving for the Cabling tab. A click on bare paper
        // puts it down again.
        final bundle = _runAt(drawing, runs, at);
        setState(() {
          _selectedCalloutId = null;
          _selectedDeviceId = '';
          _selectedLocationId = '';
          _selectedRunId = bundle?.id ?? '';
        });
      case _PlanTool.device:
        _placeDeviceAt(provider, at);
      case _PlanTool.scale:
        final start = _scaleStart;
        if (start == null) {
          setState(() {
            _scaleStart = at;
            _scaleHover = at;
          });
        } else {
          setState(() => _scaleHover = at);
          _finishScale(provider, start, at);
        }
      case _PlanTool.walls:
        final start = _scaleStart;
        if (start == null) {
          setState(() {
            _scaleStart = at;
            _scaleHover = at;
          });
        } else {
          final plan = provider.activeFloorPlan;
          setState(() {
            _tool = _PlanTool.none;
            _scaleStart = null;
            _scaleHover = null;
          });
          final rect = Rect.fromPoints(start, at);
          if (plan == null) return;
          if (rect.width < 10 || rect.height < 10) {
            _snack('Click two opposite corners further apart.');
            return;
          }
          _editWalls(provider, plan, rect, drawn: true);
        }
      case _PlanTool.measure:
        if (_scaleStart == null || _measureDone) {
          setState(() {
            _scaleStart = at;
            _scaleHover = at;
            _measureDone = false;
          });
        } else {
          setState(() {
            _scaleHover = at;
            _measureDone = true;
          });
        }
      case _PlanTool.viewer:
        _viewerField.clear();
        setState(() {
          _viewerSpot = at;
          _viewerTypedFt = 0;
        });
      case _PlanTool.location:
        _placeLocationAt(provider, at);
      case _PlanTool.callout:
        final plan = provider.activeFloorPlan;
        if (plan == null) return;
        provider.addAvCallout(
          plan.id,
          FloorPlanCallout(
            id: '',
            tag: provider.nextCalloutTag(plan.id),
            pos: at,
          ),
        );
    }
  }

  /// The bundle whose line was tapped, or null when the tap missed them all.
  CablingBundle? _runAt(
    CablingSchematic drawing,
    List<_PlanRun> runs,
    Offset at,
  ) {
    final hitId = runIdNearest(
      {for (final run in runs) run.id: run.route},
      at,
    );
    if (hitId.isEmpty) return null;
    // A run leaving the page is drawn under a suffixed id so it can be fanned
    // separately; the cable it belongs to is the one without it.
    final id = hitId.endsWith(_kOffSheetSuffix)
        ? hitId.substring(0, hitId.length - _kOffSheetSuffix.length)
        : hitId;
    for (final b in drawing.bundles) {
      if (b.id == id) return b;
    }
    return null;
  }

  /// The pad that makes a painted caption draggable.
  ///
  /// The sheet places every label itself, and places them well enough that
  /// most are never touched. The ones that are touched are the ones the
  /// drawing cannot reason about: a label sitting over the door swing, or over
  /// the bit of the plan the note beside it is pointing at. Dragging is stored
  /// as a nudge from the automatic spot, so the label still follows its run
  /// when a marker moves.
  Widget _labelDragTarget(
    AppStateProvider provider,
    FloorPlan plan,
    _PlanCaption caption,
  ) {
    final box = caption.box;
    return Positioned(
      left: box.left,
      top: box.top,
      width: box.width,
      height: box.height,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: GestureDetector(
          key: ValueKey('plan_label_${caption.edgeKey}'),
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => setState(() {
            _labelDragKey = caption.edgeKey;
            _labelDrag = Offset.zero;
          }),
          onPanUpdate: (d) {
            _labelDrag += d.delta;
            _dragTick.value++;
          },
          onPanEnd: (_) {
            final moved = _labelDrag;
            final key = _labelDragKey;
            setState(() {
              _labelDragKey = '';
              _labelDrag = Offset.zero;
            });
            if (key.isEmpty || moved == Offset.zero) return;
            provider.setAvRunLabelOffset(
              plan.id,
              key,
              plan.labelOffsetFor(key) + moved,
            );
          },
          onPanCancel: () => setState(() {
            _labelDragKey = '';
            _labelDrag = Offset.zero;
          }),
          // Right-click takes THIS caption off both sheets. The way back is on
          // the toolbar: a label that is not drawn cannot be right-clicked to
          // bring itself back.
          onSecondaryTap: () {
            provider.setCablingLabelHidden(caption.edgeKey, true);
            _snack('Label hidden. "Labels" on the toolbar shows them again.');
          },
          // The way back. A label put somewhere by hand is left exactly there
          // even when something is drawn over it later, so there has to be one.
          onDoubleTap: caption.moved
              ? () => provider.setAvRunLabelOffset(
                  plan.id,
                  caption.edgeKey,
                  Offset.zero,
                )
              : null,
          child: Tooltip(
            message: caption.moved
                ? 'Drag to move this label · double-click to put it back where '
                      'the sheet had it'
                : 'Drag to move this label',
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }

  /// Drag handles for the selected run: a filled dot on every bend it has
  /// been given, and a hollow one at the middle of each leg that adds one.
  ///
  /// The router decides how a run gets from one marker to the other, and it
  /// decides well enough for a drawing to be issued — but which side of the
  /// room the cable is actually pulled down is a fact about the building. A
  /// bend is how that gets said, and it is held per sheet: the same pull is
  /// drawn differently on a floor plan and a reflected ceiling plan.
  List<Widget> _bendHandles(
    AppStateProvider provider,
    FloorPlan plan,
    List<_PlanRun> runs,
  ) {
    if (_selectedRunId.isEmpty) return const [];
    final drawn = <_PlanRun>[
      for (final r in runs)
        if (r.id == _selectedRunId) r,
    ];
    if (drawn.isEmpty) return const [];
    final route = drawn.first.route;
    if (route.length < 2) return const [];

    // A bend may not be dropped on top of a marker or a caption: the router
    // cannot get out of one, so the line would have to cross what it is meant
    // to keep off in order to reach it.
    final obstacles = _planObstacles(provider, plan);
    final keepOut = [...obstacles.dots.values, ...obstacles.always];
    // What is on SCREEN, drag included, so a handle sits under the pointer
    // dragging it.
    final bends = _bendsOf(
      plan,
      _selectedRunId,
      route.first,
      route.last,
      keepOut,
    );
    final color = drawn.first.color;
    const r = 6.0;
    final out = <Widget>[];

    // The midpoints go down FIRST, so a bend placed on a straight leg
    // — collinear, and therefore invisible in the drawn route — keeps
    // its own handle on top of the one that would add another there.
    for (int i = 0; i < route.length - 1; i++) {
      final mid = (route[i] + route[i + 1]) / 2;
      out.add(
        Positioned(
          key: ValueKey('plan_add_bend_${_selectedRunId}_$i'),
          left: mid.dx - r,
          top: mid.dy - r,
          child: GestureDetector(
            onTap: () => provider.setAvRunWaypoints(
              plan.id,
              _selectedRunId,
              List<Offset>.from(bends)..insert(
                bendInsertIndex(route.first, bends, route.last, mid),
                pushOutOfRects(mid, keepOut),
              ),
            ),
            // A square corner in one click, which is what a cable pulled
            // along a wall and then across actually does.
            onSecondaryTap: () => provider.setAvRunWaypoints(
              plan.id,
              _selectedRunId,
              List<Offset>.from(bends)..insertAll(
                bendInsertIndex(route.first, bends, route.last, mid),
                [
                  for (final corner in rightAngleTurn(route[i], route[i + 1]))
                    pushOutOfRects(corner, keepOut),
                ],
              ),
            ),
            child: Tooltip(
              message: 'Add a bend here · right-click for a 90° turn',
              child: Container(
                width: r * 2,
                height: r * 2,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.75),
                  shape: BoxShape.circle,
                  border: Border.all(color: color, width: 1.5),
                ),
              ),
            ),
          ),
        ),
      );
    }
    for (int i = 0; i < bends.length; i++) {
      out.add(
        Positioned(
          key: ValueKey('plan_bend_${_selectedRunId}_$i'),
          left: bends[i].dx - r,
          top: bends[i].dy - r,
          child: GestureDetector(
            // Local while the pointer is down, one write on release: see
            // [_bendRunId].
            onPanStart: (_) => setState(() {
              _bendRunId = _selectedRunId;
              _bendIndex = i;
              _bendDelta = Offset.zero;
            }),
            onPanUpdate: (d) {
              _bendDelta += d.delta;
              _dragTick.value++;
            },
            onPanEnd: (_) {
              final moved = _bendDelta;
              setState(() {
                _bendRunId = '';
                _bendIndex = -1;
                _bendDelta = Offset.zero;
              });
              if (moved == Offset.zero) return;
              provider.setAvRunWaypoints(plan.id, _selectedRunId, bends);
            },
            onPanCancel: () => setState(() {
              _bendRunId = '';
              _bendIndex = -1;
              _bendDelta = Offset.zero;
            }),
            onDoubleTap: () => provider.setAvRunWaypoints(
              plan.id,
              _selectedRunId,
              List<Offset>.from(bends)..removeAt(i),
            ),
            child: Tooltip(
              message: 'Drag to route this run - it snaps square with the '
                  'bends either side · double-click to drop it',
              child: Container(
                width: r * 2,
                height: r * 2,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return out;
  }

  /// Drops the next location that isn't on THIS SHEET yet at [at]. Asks which
  /// one when several are waiting, because guessing puts the wrong marker
  /// somewhere plausible, which is worse than asking.
  ///
  /// "Not on this sheet" rather than "not on any plan": a location can
  /// legitimately be on the furniture plan and the reflected ceiling plan
  /// both, and a sheet that refused to show it because another sheet already
  /// did would make the second drawing impossible to complete.
  Future<void> _placeLocationAt(AppStateProvider provider, Offset at) async {
    final plan = provider.activeFloorPlan;
    if (plan == null) return;
    final waiting = provider.avLocations
        .where((l) => !plan.hasMarker(l.id))
        .toList();
    if (waiting.isEmpty) {
      _snack(
        'Every location is already on ${plan.name}. Drag them to move, or add '
        'another under "Locations".',
      );
      return;
    }
    if (waiting.length == 1) {
      provider.moveAvLocationMarker(plan.id, waiting.first.id, at);
      return;
    }
    final picked = await showMovableDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Which location goes here on ${plan.name}?'),
        children: [
          for (final l in waiting)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(l.id),
              child: Row(
                children: [
                  Icon(kRoomZoneIcons[l.zone] ?? Icons.place, size: 18),
                  const SizedBox(width: 10),
                  Expanded(child: Text(l.displayName)),
                  // Where else it is already drawn, so a sheet does not get a
                  // second copy of something by accident.
                  if (provider.isLocationOnAnySheet(l.id))
                    Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Text(
                        'on ${provider.sheetsShowing(l.id).map((p) => p.name).join(', ')}',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
    if (picked != null) provider.moveAvLocationMarker(plan.id, picked, at);
  }

  // --- the side panel -------------------------------------------------------

  Widget _sidePanel(
    AppStateProvider provider,
    AvFlowModel model,
    FloorPlan? plan,
  ) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text('Callouts', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          'What each marker on the plan refers to, and where in the exported '
          'workbook that thing is described.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        if (plan == null || plan.callouts.isEmpty)
          Text(
            plan == null
                ? 'Import a plan to start placing callouts.'
                : 'None yet. Turn on "Add callouts" and click the plan.',
            style: theme.textTheme.bodySmall,
          )
        else
          for (final c in plan.callouts)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              color: _selectedCalloutId == c.id
                  ? theme.colorScheme.surfaceContainerHighest
                  : null,
              child: ListTile(
                dense: true,
                leading: CircleAvatar(
                  radius: 13,
                  backgroundColor: const Color(0xFFD84315),
                  child: Text(
                    c.tag,
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
                title: Text(
                  _calloutSubtitle(model, c).isEmpty
                      ? (c.note.isEmpty ? 'Note' : c.note)
                      : _calloutSubtitle(model, c),
                  style: const TextStyle(fontSize: 13),
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  c.workbookSheet.isEmpty
                      ? 'No workbook reference'
                      : '${c.workbookSheet}'
                            '${c.workbookRef.isEmpty ? '' : ' · ${c.workbookRef}'}',
                  style: theme.textTheme.bodySmall,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => setState(() => _selectedCalloutId = c.id),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      tooltip: 'Edit',
                      onPressed: () =>
                          _showCalloutEditor(provider, model, plan, c),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18),
                      tooltip: 'Remove',
                      onPressed: () => provider.removeAvCallout(plan.id, c.id),
                    ),
                  ],
                ),
              ),
            ),
        const Divider(height: 28),
        Row(
          children: [
            Expanded(
              child: Text(
                'Cabling Runs',
                style: theme.textTheme.titleSmall,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.add, size: 20),
              tooltip: 'Add low voltage or other runs to document',
              onPressed: () async {
                await showScreenSwitchEditor(context, provider, null);
                if (mounted) setState(() {});
              },
            ),
          ],
        ),
        Text(
          'Add low voltage or other runs to document for contractors, or '
          'internal use. Lines added transfer to the cabling tab.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 6),
        if (provider.avScreenSwitches.isEmpty)
          Text('None recorded.', style: theme.textTheme.bodySmall)
        else
          for (final s in provider.avScreenSwitches)
            Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.toggle_on_outlined),
                title: Text(
                  s.cableNumber.trim().isEmpty
                      ? s.label
                      : '${s.cableNumber.trim()} · ${s.label}',
                  style: const TextStyle(fontSize: 13),
                ),
                subtitle: Text(
                  // The whole pull, pull boxes and all — the line on the plan
                  // is the path, so the list beside it has to be too.
                  [
                    _end(provider, s.startLocationId, s.startNote),
                    for (final id in s.viaLocationIds)
                      _end(provider, id, '(location removed)'),
                    _end(provider, s.endLocationId, s.endNote),
                  ].join(' → ') +
                      (s.cableType.isEmpty ? '' : '\n${s.cableType}') +
                      (s.runFeet <= 0
                          ? ''
                          : ' · ${s.runFeet.toStringAsFixed(0)} ft'),
                  style: theme.textTheme.bodySmall,
                ),
                isThreeLine: s.cableType.isNotEmpty,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      tooltip: 'Edit Cable Run',
                      onPressed: () async {
                        await showScreenSwitchEditor(context, provider, s);
                        if (mounted) setState(() {});
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 18),
                      tooltip: 'Remove',
                      onPressed: () => provider.removeAvScreenSwitch(s.id),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  static String _end(
    AppStateProvider provider,
    String locationId,
    String note,
  ) {
    final name = provider.avLocationName(locationId);
    if (name.isNotEmpty) return name;
    return note.isEmpty ? '(not recorded)' : note;
  }

  String _calloutSubtitle(AvFlowModel model, FloorPlanCallout c) {
    switch (c.target) {
      case CalloutTarget.rack:
        for (final r in model.racks) {
          if (r.id == c.targetId) return 'Rack: ${r.name}';
        }
        return c.targetId.isEmpty ? '' : 'Rack (removed)';
      case CalloutTarget.device:
        final node = model.nodesById[c.targetId];
        return node == null
            ? (c.targetId.isEmpty ? '' : 'Device (removed)')
            : 'Device: ${node.label}';
      case CalloutTarget.location:
        final l = model.locationById(c.targetId);
        return l == null
            ? (c.targetId.isEmpty ? '' : 'Location (removed)')
            : 'Location: ${l.name}';
      case CalloutTarget.sheet:
        return c.workbookSheet.isEmpty
            ? 'Workbook sheet'
            : 'Sheet: ${c.workbookSheet}';
      case CalloutTarget.note:
        return '';
    }
  }

  // --- dialogs --------------------------------------------------------------

  Future<void> _showPlanSettings(
    AppStateProvider provider,
    FloorPlan plan,
  ) async {
    final nameController = TextEditingController(text: plan.name);
    // Blank space round the drawing, one box per side. Whole pixels of the
    // plan image, which is the unit everything else on this dialog is in.
    String px(double v) => v <= 0 ? '' : v.round().toString();
    final marginControllers = {
      'Left': TextEditingController(text: px(plan.margins.left)),
      'Top': TextEditingController(text: px(plan.margins.top)),
      'Right': TextEditingController(text: px(plan.margins.right)),
      'Bottom': TextEditingController(text: px(plan.margins.bottom)),
    };
    final scaleController = TextEditingController(
      text: plan.pixelsPerFoot <= 0
          ? ''
          : plan.pixelsPerFoot.toStringAsFixed(2),
    );
    // [FLOOR PLANS - FIT]: how much bigger (or smaller) to draw the drawing,
    // applied on Save. Everything placed keeps its place on the sheet.
    var imageScale = 1.0;

    final result = await showMovableDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Floor plan settings'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: scaleController,
                  decoration: const InputDecoration(
                    labelText: 'Scale (plan pixels per foot)',
                    helperText: 'Leave blank if the plan is not to scale, '
                        'or use Set scale to draw it',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
                const SizedBox(height: 18),
                Text('Blank space round the drawing',
                    style: Theme.of(ctx).textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(
                  'An architectural export draws all the way to its border, so '
                  'the key, the callout list and the notes end up on top of the '
                  'walls. This is paper added round the plan for them to sit '
                  'on. It is part of the sheet, so it is in the exported image '
                  'and in the workbook - and everything already drawn moves '
                  'with the plan rather than sliding off it.',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final side in marginControllers.keys) ...[
                      Expanded(
                        child: TextField(
                          key: ValueKey('plan_margin_${side.toLowerCase()}'),
                          controller: marginControllers[side],
                          decoration: InputDecoration(
                            labelText: side,
                            hintText: '0',
                            isDense: true,
                          ),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      if (side != 'Bottom') const SizedBox(width: 8),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Image: ${plan.imageFile.isEmpty ? '(none)' : plan.imageFile}'
                  '\n${(plan.imageSize.width * imageScale).round()} × '
                  '${(plan.imageSize.height * imageScale).round()} px'
                  '${imageScale == 1 ? '' : ' (${(imageScale * 100).round()}% of now)'}',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                // [FLOOR PLANS - FIT]: the drawing bigger or smaller, keeping
                // its shape - for a drawing that does not reach everything
                // placed on the sheet, or one drawn too big.
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Drawing size',
                        style: Theme.of(ctx).textTheme.labelLarge),
                    OutlinedButton(
                      key: const ValueKey('plan_scale_down'),
                      onPressed: imageScale <= 0.2
                          ? null
                          : () => setLocal(() => imageScale =
                              ((imageScale - 0.1) * 100).round() / 100),
                      child: const Text('- 10%'),
                    ),
                    OutlinedButton(
                      key: const ValueKey('plan_scale_up'),
                      onPressed: () => setLocal(() => imageScale =
                          ((imageScale + 0.1) * 100).round() / 100),
                      child: const Text('+ 10%'),
                    ),
                    FilledButton.tonal(
                      key: const ValueKey('plan_scale_fit'),
                      onPressed: plan.scaleToFitContent <= 1
                          ? null
                          : () => setLocal(
                              () => imageScale = plan.scaleToFitContent),
                      child: const Text('Enlarge to fit everything'),
                    ),
                    if (imageScale != 1)
                      TextButton(
                        onPressed: () => setLocal(() => imageScale = 1),
                        child: const Text('Undo size'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('remove'),
              child: Text(
                'Remove the plan',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('cancel'),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop('save'),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (result == null || result == 'cancel') return;
    if (result == 'remove') {
      provider.removeAvFloorPlan(plan.id);
      _syncImage(provider);
      return;
    }
    provider.updateAvFloorPlan(
      plan.withImageScaled(imageScale).copyWith(
        name: nameController.text.trim().isEmpty
            ? plan.name
            : nameController.text.trim(),
        // A calibration follows the drawing when it is resized.
        pixelsPerFoot:
            (double.tryParse(scaleController.text.trim()) ?? 0) * imageScale,
      ),
    );
    if (imageScale != 1) _syncImage(provider);
    // Through its own call: growing the left or top margin has to shift what
    // is already drawn by the same amount, which is not something copyWith
    // can do for itself.
    double margin(String side) =>
        double.tryParse(marginControllers[side]!.text.trim()) ?? 0;
    provider.setAvPlanMargins(
      plan.id,
      EdgeInsets.fromLTRB(
        margin('Left'),
        margin('Top'),
        margin('Right'),
        margin('Bottom'),
      ),
    );
  }

  Future<void> _showCalloutEditor(
    AppStateProvider provider,
    AvFlowModel model,
    FloorPlan plan,
    FloorPlanCallout callout,
  ) async {
    final tagController = TextEditingController(text: callout.tag);
    final refController = TextEditingController(text: callout.workbookRef);
    final noteController = TextEditingController(text: callout.note);
    CalloutTarget target = callout.target;
    String targetId = callout.targetId;
    String sheet = callout.workbookSheet;

    final result = await showMovableDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          // The choices for the current target kind. Rebuilt per target so
          // switching from "rack" to "device" cannot leave a rack id selected
          // in a device dropdown.
          final options = switch (target) {
            CalloutTarget.rack => [
              for (final r in model.racks) (id: r.id, label: r.name),
            ],
            CalloutTarget.device => [
              for (final n in model.nodes) (id: n.id, label: n.label),
            ],
            CalloutTarget.location => [
              for (final l in model.locations) (id: l.id, label: l.displayName),
            ],
            _ => const <({String id, String label})>[],
          };
          final known = {for (final o in options) o.id};
          final safeTarget = known.contains(targetId) ? targetId : '';

          return AlertDialog(
            title: Text('Callout ${callout.tag}'),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'A marker on the plan and the thing it points at. The name '
                    'is resolved from the room, so renaming a rack cannot '
                    'leave the plan pointing at a name that no longer exists.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: tagController,
                          decoration: const InputDecoration(labelText: 'Tag'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<CalloutTarget>(
                          initialValue: target,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Refers to',
                          ),
                          items: [
                            for (final t in CalloutTarget.values)
                              DropdownMenuItem(
                                value: t,
                                child: Text(
                                  kCalloutTargetLabels[t] ?? t.name,
                                ),
                              ),
                          ],
                          onChanged: (v) => setLocal(() {
                            target = v ?? target;
                            targetId = '';
                          }),
                        ),
                      ),
                    ],
                  ),
                  if (options.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: safeTarget.isEmpty ? null : safeTarget,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Which ${kCalloutTargetLabels[target]
                            ?.toLowerCase()}',
                      ),
                      items: [
                        for (final o in options)
                          DropdownMenuItem(value: o.id, child: Text(o.label)),
                      ],
                      onChanged: (v) => setLocal(() => targetId = v ?? ''),
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: sheet.isEmpty ? '' : sheet,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Workbook sheet',
                      helperText:
                          'Which tab of the exported room workbook describes '
                          'this',
                    ),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('None')),
                      for (final s in kFloorPlanWorkbookSheets)
                        DropdownMenuItem(value: s, child: Text(s)),
                    ],
                    onChanged: (v) => setLocal(() => sheet = v ?? ''),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: refController,
                    decoration: const InputDecoration(
                      labelText: 'Reference on that sheet',
                      hintText: 'e.g. Rack Inventory, cable C12, row 40',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: noteController,
                    decoration: const InputDecoration(labelText: 'Note'),
                    maxLines: 2,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('delete'),
                child: Text(
                  'Remove',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('cancel'),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop('save'),
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );

    if (result == null || result == 'cancel') return;
    if (result == 'delete') {
      provider.removeAvCallout(plan.id, callout.id);
      return;
    }
    provider.updateAvCallout(
      plan.id,
      callout.copyWith(
        tag: tagController.text.trim().isEmpty
            ? callout.tag
            : tagController.text.trim(),
        target: target,
        targetId: targetId,
        workbookSheet: sheet,
        workbookRef: refController.text.trim(),
        note: noteController.text.trim(),
      ),
    );
  }
}

/// What clicking the plan does.
/// One cable run as it lands on a plan sheet, already routed.
typedef _PlanRun = ({
  String id,

  /// The pair of markers this run joins, so runs sharing an edge can be
  /// captioned as one block instead of one caption on top of another.
  String edgeKey,
  List<Offset> route,
  Color color,
  String label,

  /// How the line is stroked, over and above its color: runs sharing a pair
  /// of markers each get their own dash pattern, because a fan of three
  /// parallel lines is only readable while the colors can be told apart.
  RunLineStyle style,

  /// True when the run carries on past this sheet — to the IDF, or simply to
  /// a location nobody has placed on this drawing. Drawn as a squiggle
  /// heading off the page rather than a line that stops for no reason.
  bool offSheet,

  /// What the run lands on at each end, printed beside that end of the line.
  /// Empty prints nothing — see [CablingBundle.fromLabel].
  String fromLabel,
  String toLabel,

  /// The marker at each end, so an end label can be anchored just clear of the
  /// dot the run lands on rather than on top of it.
  Rect? fromDot,
  Rect? toDot,
});

/// Draws the cable runs over the plan, each in the color the cabling drawing
/// gives it and labeled with what it carries.
///
/// Two things a cabling sheet has to get right, and neither is the line
/// itself:
///
///   * THE ROUTE goes round the markers and callouts between its two ends —
///     computed upstream, in [_FloorPlanViewState._runsOnPlan], because a
///     lattice search is not something to repeat on every hover.
///
///   * THE CAPTION goes somewhere nothing else already is. Runs sharing a pair
///     of markers get ONE stacked block, and a block that would land on a
///     location's name, a callout or another caption is walked clear of it.
///     A drawing whose labels cover each other is a drawing that under-reports
///     the job, which is the one thing this sheet exists not to do.
class _PlanCablePainter extends CustomPainter {
  final List<_PlanRun> runs;

  /// The caption blocks, laid out by [_planCaptions] before the frame so the
  /// drawing and the drag targets over it cannot disagree about where a label
  /// is.
  final List<_PlanCaption> captions;

  /// The markers and callouts already printed on the sheet.
  final List<Rect> keepClear;

  final bool dark;

  /// What this sheet prints cable-run text in. See [PlanLabelStyle]: an unset
  /// style leaves the theme's own plate, which is what every sheet drawn
  /// before this existed still gets.
  final PlanLabelStyle style;

  const _PlanCablePainter({
    required this.runs,
    required this.captions,
    required this.keepClear,
    required this.dark,
    this.style = PlanLabelStyle.unset,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Each run hops over the ones already down. On a plan the lines cross
    // constantly — that is what a room looks like from above — and two lines
    // meeting at a point is indistinguishable from two lines joining at one
    // unless the drawing says which is on top.
    final drawn = <List<Offset>>[];
    for (final run in runs) {
      if (run.route.length < 2) continue;
      paintRun(
        canvas: canvas,
        route: run.route,
        color: run.color,
        strokeWidth: 3,
        style: run.style,
        hops: run.offSheet ? const [] : routeCrossings(run.route, drawn),
        offSheet: run.offSheet,
      );
      drawn.add(run.route);
    }

    // The caption blocks were laid out before the frame — see [_planCaptions] —
    // so the boxes drawn here are the same boxes the tab put drag targets on.
    // Drawn after every line is down, so a block sits over its own run rather
    // than under the next one.
    final taken = [...keepClear];
    for (final caption in captions) {
      _paintCaption(canvas, caption);
      taken.add(caption.box);
    }

    // The end labels last, so what a run TERMINATES INTO is on top of the
    // lines rather than under the next one drawn. Each dodges everything
    // already down, the run captions included.
    //
    // Anchored clear of the marker the run lands on — a dot here rather than
    // the wide box the cabling sheet has, so the walk stops almost at once and
    // the label sits right at the end, which is where it belongs on a plan.
    for (final run in runs) {
      for (final end in [
        (text: run.fromLabel, atStart: true, dot: run.fromDot),
        (text: run.toLabel, atStart: false, dot: run.toDot),
      ]) {
        if (end.text.trim().isEmpty) continue;
        final anchor = runEndAnchor(
          run.route,
          atStart: end.atStart,
          clearOf: end.dot,
        );
        if (anchor == null) continue;
        final placed = paintRunEndLabel(
          canvas: canvas,
          text: end.text,
          at: anchor.at,
          towards: anchor.towards,
          color: run.color,
          dark: dark,
          taken: taken,
          background: style.background == 0 ? null : Color(style.background),
          ink: style.ink == 0 ? null : Color(style.ink),
        );
        if (placed != null) taken.add(placed);
      }
    }
  }

  /// Draws one caption block where [_planCaptions] put it.
  void _paintCaption(Canvas canvas, _PlanCaption caption) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(caption.box, const Radius.circular(3)),
      // The plan underneath is a drawing, not a background — the label needs
      // something solid behind it or it lands on top of a wall line.
      Paint()
        ..color = planLabelBackground(
          style,
          dark ? const Color(0xE6202428) : const Color(0xE6FFFFFF),
        ),
    );

    double y = caption.box.top + _kCaptionPad;
    final left = caption.box.left + _kCaptionPad;
    for (final row in caption.rows) {
      // The dash is the key: it is what ties "6x Cat 6a" to the line it names
      // when three run side by side — in that run's own pattern as well as its
      // color, so the tie survives a black-and-white print.
      paintRunSpecimen(
        canvas: canvas,
        from: Offset(left, y + row.text.height / 2),
        to: Offset(left + _kCaptionDash, y + row.text.height / 2),
        color: row.color,
        style: row.style,
      );
      row.text.paint(canvas, Offset(left + _kCaptionDash + _kCaptionGap, y));
      y += row.text.height + _kCaptionRowGap;
    }
  }

  @override
  bool shouldRepaint(_PlanCablePainter old) =>
      old.runs != runs ||
      old.captions != captions ||
      old.keepClear != keepClear ||
      old.dark != dark ||
      old.style.background != style.background ||
      old.style.ink != style.ink;
}

/// The padding, dash and gaps a caption block is laid out with. Shared by the
/// layout below and the painter, which is the only way the box a label is
/// dragged by can be the box it is drawn in.
const double _kCaptionPad = 3;
const double _kCaptionDash = 13;
const double _kCaptionGap = 4;
const double _kCaptionRowGap = 2;

/// One caption block: the runs it names, and the box it occupies.
typedef _PlanCaption = ({
  /// The pair of markers this block belongs to — [_PlanRun.edgeKey] — which is
  /// what a moved label is remembered under.
  String edgeKey,
  Rect box,

  /// True when somebody put this one where it is. The sheet then leaves it
  /// exactly there instead of walking it clear of what it overlaps: a label
  /// moved by hand has been moved for a reason the drawing cannot see.
  bool moved,
  List<({TextPainter text, Color color, RunLineStyle style})> rows,
});

/// Where every run caption goes on the sheet.
///
/// One block per pair of markers: six Cat 6a and five Cat 5e between the same
/// two places is one stack of two lines, not two labels on top of each other.
/// Each block dodges the markers, the callouts and everything captioned before
/// it — unless it carries a nudge in [nudges], in which case it goes exactly
/// where it was put and the ones after it dodge IT.
///
/// Laid out here rather than inside paint() for the same reason the routes
/// are: the tab needs the boxes to put drag targets over, and a label the user
/// grabs has to be the label they can see.
List<_PlanCaption> _planCaptions({
  required List<_PlanRun> runs,
  required List<Rect> keepClear,
  required Map<String, Offset> nudges,
  required bool dark,
  PlanLabelStyle style = PlanLabelStyle.unset,
  /// Edge keys whose caption is not printed. Held against the RUN rather than
  /// the sheet, so a label taken off the cabling drawing is off this one too:
  /// it is the same cable, and a label that reappears on the other sheet is a
  /// label somebody has to hide twice.
  Set<String> hiddenLabels = const {},
}) {
  final byEdge = <String, List<_PlanRun>>{};
  for (final run in runs) {
    if (hiddenLabels.contains(run.edgeKey)) continue;
    byEdge.putIfAbsent(run.edgeKey, () => []).add(run);
  }

  final out = <_PlanCaption>[];
  final taken = [...keepClear];
  for (final entry in byEdge.entries) {
    final group = entry.value;
    final rows = <({TextPainter text, Color color, RunLineStyle style})>[];
    for (final run in group) {
      rows.add((
        color: run.color,
        style: run.style,
        text: TextPainter(
          text: TextSpan(
            text: run.label,
            style: TextStyle(
              color: planLabelInk(style, dark ? Colors.white : Colors.black87),
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
      ));
    }
    if (rows.isEmpty) continue;

    double width = 0;
    double height = 0;
    for (final row in rows) {
      final w = _kCaptionDash + _kCaptionGap + row.text.width;
      if (w > width) width = w;
      height += row.text.height + _kCaptionRowGap;
    }
    height -= _kCaptionRowGap;

    final anchor = polylineMidpoint(group.first.route);
    final wanted = Offset(anchor.dx - width / 2, anchor.dy - height - 6);
    final nudge = nudges[entry.key] ?? Offset.zero;
    final inner = nudge == Offset.zero
        ? _freeCaptionBox(Size(width, height), wanted, taken)
        : Rect.fromLTWH(
            wanted.dx + nudge.dx,
            wanted.dy + nudge.dy,
            width,
            height,
          );
    final box = inner.inflate(_kCaptionPad);
    taken.add(box);
    out.add((
      edgeKey: entry.key,
      box: box,
      moved: nudge != Offset.zero,
      rows: rows,
    ));
  }
  return out;
}

/// [wanted] if nothing is already there, else the nearest spot that is clear.
///
/// Steps straight up and down first — a caption belongs ON its own run, and
/// sliding it along the line keeps it pointing at the right cable — then out
/// to the sides. Gives up and uses the original spot rather than flinging a
/// label across the sheet to somewhere it explains nothing.
Rect _freeCaptionBox(Size size, Offset wanted, List<Rect> taken) {
  Rect at(Offset o) => Rect.fromLTWH(o.dx, o.dy, size.width, size.height);
  bool free(Rect r) {
    final padded = r.inflate(_kCaptionPad);
    for (final other in taken) {
      if (padded.overlaps(other)) return false;
    }
    return true;
  }

  if (free(at(wanted))) return at(wanted);

  const step = 15.0;
  for (int ring = 1; ring <= 14; ring++) {
    for (final d in const [
      Offset(0, -1),
      Offset(0, 1),
      Offset(-1, 0),
      Offset(1, 0),
      Offset(-1, -1),
      Offset(1, -1),
    ]) {
      final candidate = at(wanted + d * (ring * step));
      if (free(candidate)) return candidate;
    }
  }
  return at(wanted);
}

/// The short specimen of a run drawn beside its name in the key — the same
/// color, the same dash pattern, the same squiggle. Painted rather than built
/// out of widgets so it goes through exactly the code the drawing does: a
/// legend drawn a second way is a legend that eventually disagrees.
class _RunSpecimenPainter extends CustomPainter {
  final Color color;
  final RunLineStyle style;
  final bool offSheet;

  const _RunSpecimenPainter({
    required this.color,
    required this.style,
    required this.offSheet,
  });

  @override
  void paint(Canvas canvas, Size size) {
    paintRunSpecimen(
      canvas: canvas,
      from: Offset(0, size.height / 2),
      to: Offset(size.width, size.height / 2),
      color: color,
      style: style,
      strokeWidth: 2.4,
      offSheet: offSheet,
    );
  }

  @override
  bool shouldRepaint(_RunSpecimenPainter old) =>
      old.color != color || old.style != style || old.offSheet != offSheet;
}

enum _PlanTool {
  none,
  location,
  callout,
  notation,
  device,
  scale,
  measure,
  walls,
  viewer,
}

/// Sentinels for [_FloorPlanViewState._cableLayer]. Not cable types, so they
/// are spelled in a way no cable ever will be.
///
/// WRITTEN AS AN ESCAPE, not as the byte itself. The value is identical
/// either way, but a NUL sitting in the source makes the whole FILE binary
/// as far as the tools are concerned: grep answers 'binary file matches'
/// instead of the line, so every search anybody runs over this file — the
/// longest one in the project — comes back with nothing useful.
const String _kLayerOff = '\u0000off';
const String _kLayerAll = '\u0000all';

/// How wide the key panel is drawn, and how much of that the swatch column
/// takes. Fixed, because a legend whose width follows its longest cable name
/// jumps around the drawing every time somebody retypes one.
const double _kPlanKeyWidth = 226;
const double _kPlanKeySwatch = 22;

/// How many lines a section of the key prints before it says how many it left
/// out. A panel taller than the drawing is clipped by the sheet, and a key
/// clipped at the bottom looks complete when it is not.
const int _kPlanKeyMaxRows = 12;

/// Added to a bundle id for the stub drawn when only ONE of its ends is on the
/// sheet — see [_FloorPlanViewState._offSheetRuns]. Keeps the stub from
/// colliding with the real run's id if both ever appear at once.
const String _kOffSheetSuffix = '\u0000off-sheet';

/// How near a tap has to land to count as hitting a run.
///
/// A 2px line is not something a mouse can be asked to hit. It stays under
/// half [kCablingLaneStep] so the slack cannot reach the pull fanned out
/// beside it: clicking between two runs picks the nearer, never the wrong one
/// of a pair.
const double kRunTapSlack = 7;

/// Readable from, on the sheet: green where a seat reads the content picked,
/// within [kReadableHalfAngle] either side; amber out to 8 image heights,
/// where it can be watched but not read; a dashed arc, named, where each
/// other content type stops reading; and the line to the seat picked.
class _ReadablePainter extends CustomPainter {
  final Offset center;
  final double rotation;

  /// Radii in plan pixels.
  final double readable;
  final double watchable;

  /// The other content types: where each stops reading, and its name.
  final List<(double, String)> rings;
  final Offset? spot;
  final String label;
  final bool ok;

  const _ReadablePainter({
    required this.center,
    required this.rotation,
    required this.readable,
    required this.watchable,
    this.rings = const [],
    this.spot,
    this.label = '',
    this.ok = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Rotation is clockwise from the top; canvas angles start at 3 o'clock.
    final start = (rotation - kReadableHalfAngle - 90) * math.pi / 180;
    final sweep = kReadableHalfAngle * 2 * math.pi / 180;
    Rect circle(double r) => Rect.fromCircle(center: center, radius: r);
    final near = Path()
      ..moveTo(center.dx, center.dy)
      ..arcTo(circle(readable), start, sweep, false)
      ..close();
    final far = Path()
      ..arcTo(circle(watchable), start, sweep, true)
      ..arcTo(circle(readable), start + sweep, -sweep, false)
      ..close();
    canvas.drawPath(
        far, Paint()..color = _kReadableWatch.withValues(alpha: 0.12));
    canvas.drawPath(
        near, Paint()..color = _kReadableOk.withValues(alpha: 0.16));
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawPath(far, edge..color = _kReadableWatch);
    canvas.drawPath(near, edge..color = _kReadableOk);

    // Dashed, so they read as marks rather than more zones.
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = _kReadableRing;
    for (final (r, name) in rings) {
      if (r <= 0) continue;
      final dash = 6 / r;
      for (var a = 0.0; a < sweep; a += dash * 2) {
        canvas.drawArc(
            circle(r), start + a, math.min(dash, sweep - a), false, ring);
      }
      // Named a little in from one end, clear of the line to a seat.
      final angle = start + sweep * 0.12;
      final at = center + Offset(math.cos(angle), math.sin(angle)) * r;
      final text = TextPainter(
        text: TextSpan(
          text: name,
          style: const TextStyle(
            fontSize: 10,
            color: _kReadableRing,
            backgroundColor: Color(0xCCFFFFFF),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, at - Offset(text.width / 2, text.height / 2));
    }

    final at = spot;
    if (at == null) return;
    final color = ok ? _kReadableOk : _kReadableNo;
    canvas.drawLine(
      center,
      at,
      Paint()
        ..color = color
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(at, 6, Paint()..color = color);
    canvas.drawCircle(
      at,
      6,
      Paint()
        ..color = Colors.black
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    if (label.isEmpty) return;
    final text = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontSize: 12,
          color: ok ? Colors.black : Colors.white,
          backgroundColor: color,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, at - Offset(text.width / 2, text.height + 10));
  }

  @override
  bool shouldRepaint(_ReadablePainter old) =>
      old.center != center ||
      old.rotation != rotation ||
      old.readable != readable ||
      old.watchable != watchable ||
      !listEquals(old.rings, rings) ||
      old.spot != spot ||
      old.label != label ||
      old.ok != ok;
}

const Color _kReadableOk = Color(0xFF43A047);
const Color _kReadableWatch = Color(0xFFFFA000);
const Color _kReadableNo = Color(0xFFE53935);
const Color _kReadableRing = Color(0xFF1565C0);

/// Which drawn run a click at [at] landed on: the id whose route passes
/// nearest, or '' when nothing is within [slack].
///
/// [routes] is id -> the polyline actually drawn for it, dodges and all, so
/// this answers against the line on the page rather than the straight one
/// between its two ends.
String runIdNearest(
  Map<String, List<Offset>> routes,
  Offset at, {
  double slack = kRunTapSlack,
}) {
  String hit = '';
  double best = slack;
  for (final entry in routes.entries) {
    final route = entry.value;
    for (int i = 0; i < route.length - 1; i++) {
      final d = distanceToSegment(at, route[i], route[i + 1]);
      if (d < best) {
        best = d;
        hit = entry.key;
      }
    }
  }
  return hit;
}

/// The sheets a callout can point into. The room workbook's four, plus the
/// location sheet this tab adds — named rather than indexed so adding a tab
/// to the book cannot repoint every callout in every saved room.
const List<String> kFloorPlanWorkbookSheets = [
  'Control',
  'AV Flow',
  'Racks',
  'Cost Estimate',
  'Locations',
];

// ---------------------------------------------------------------------------
//  THE COUNTS
// ---------------------------------------------------------------------------

/// Runs and jacks per location, live across the top of the plan.
///
/// This is the number that gets ordered against — back boxes, conduit,
/// terminations — and it is here rather than only in the export because a
/// figure you have to run a report to see is a figure nobody checks while
/// there is still time to change it.
class _CountStrip extends StatelessWidget {
  final AvFlowModel model;

  const _CountStrip({required this.model});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tallies = countLinesByLocation(model);

    if (tallies.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Text(
          model.locations.isEmpty
              ? 'No locations yet - add some under "Locations" and set them on '
                    'each device, and the jack and cable counts appear here.'
              : 'Nothing is recorded at any location yet.',
          style: theme.textTheme.bodySmall,
        ),
      );
    }

    return SizedBox(
      height: 92,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [
          for (final tally in tallies)
            Card(
              margin: const EdgeInsets.only(right: 8),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(
                          kRoomZoneIcons[tally.zone] ?? Icons.place,
                          size: 15,
                        ),
                        const SizedBox(width: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 220),
                          child: Text(
                            tally.name,
                            style: theme.textTheme.titleSmall,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${tally.jacks} jack${tally.jacks == 1 ? '' : 's'} · '
                      '${tally.lines} line${tally.lines == 1 ? '' : 's'}',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 2),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: Text(
                        tally.bySignal.entries
                            .map(
                              (e) =>
                                  '${kSignalCodes[e.key] ?? e.key.name} '
                                  '×${e.value}',
                            )
                            .join('  '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One location's tallies for the strip.
typedef LocationTally = ({
  String id,
  String name,
  RoomZone zone,
  int jacks,
  int lines,
  Map<SignalType, int> bySignal,
});

/// Jack and line counts per location, in zone order, leaving out places where
/// nothing has landed.
///
/// Shares its counting rule with the report's Line Counts by Location: a run
/// counts at both ends when they are in different places, once when they are
/// in the same one. The two must agree — a strip that says four and a report
/// that says six is a strip nobody trusts again.
List<LocationTally> countLinesByLocation(AvFlowModel model) {
  final byId = model.nodesById;
  final signalCounts = <String, Map<SignalType, int>>{};

  void bump(String locationId, SignalType signal) {
    if (locationId.isEmpty) return;
    signalCounts.putIfAbsent(locationId, () => {});
    signalCounts[locationId]![signal] =
        (signalCounts[locationId]![signal] ?? 0) + 1;
  }

  for (final c in model.cables) {
    final from = byId[c.fromNodeId]?.locationId ?? kNoLocationId;
    final to = byId[c.toNodeId]?.locationId ?? kNoLocationId;
    bump(from, c.signal);
    if (to != from) bump(to, c.signal);
  }

  final out = <LocationTally>[];
  for (final zone in RoomZone.values) {
    for (final location in model.locations.where((l) => l.zone == zone)) {
      final jacks = model.nodes
          .where((n) => n.isJackField && n.locationId == location.id)
          .fold(0, (sum, n) => sum + n.ports.length);
      final bySignal = signalCounts[location.id] ?? const <SignalType, int>{};
      final lines = bySignal.values.fold(0, (a, b) => a + b);
      if (jacks == 0 && lines == 0) continue;
      out.add((
        id: location.id,
        name: location.displayName,
        zone: location.zone,
        jacks: jacks,
        lines: lines,
        bySignal: Map.fromEntries(
          bySignal.entries.toList()
            ..sort((a, b) => math.max(-1, b.value.compareTo(a.value))),
        ),
      ));
    }
  }
  return out;
}

/// The line drawn to set a sheet's scale, with its length in pixels.
/// The room's walls: the outline, which one is the front, the two lengths
/// and the area. [preview] is the outline being drawn.
class _WallsPainter extends CustomPainter {
  final PlanWalls walls;
  final double pixelsPerFoot;
  final Color ink;
  final bool preview;

  const _WallsPainter({
    required this.walls,
    required this.pixelsPerFoot,
    required this.ink,
    this.preview = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final r = walls.rect;
    canvas.drawRect(
      r,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = preview ? 2 : 3,
    );
    final ppf = pixelsPerFoot;
    String len(double px) => ppf > 0 ? formatFeetInches(px / ppf) : '${px.round()} px';
    void label(String text, Offset at, {bool bold = false}) {
      final t = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: 12,
            color: preview ? Colors.black : ink,
            backgroundColor: preview ? ink : null,
            fontWeight: bold ? FontWeight.bold : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      t.paint(canvas, at - Offset(t.width / 2, t.height / 2));
    }

    // Lengths along the top and the left.
    label(len(r.width), Offset(r.center.dx, r.top - 10));
    label(len(r.height), Offset(r.left - 28, r.center.dy));
    if (preview) return;
    final frontAt = switch (walls.front) {
      PlanWallSide.top => Offset(r.center.dx, r.top + 12),
      PlanWallSide.bottom => Offset(r.center.dx, r.bottom - 12),
      PlanWallSide.left => Offset(r.left + 40, r.center.dy),
      PlanWallSide.right => Offset(r.right - 40, r.center.dy),
    };
    label('Front wall', frontAt, bold: true);
    final area = walls.squareFeet(ppf);
    if (area > 0) {
      label(
        '${area.round()} sq ft'
        '${walls.ceilingFt > 0 ? ' · ${formatFeetInches(walls.ceilingFt)} ceiling' : ''}',
        Offset(r.center.dx, r.bottom + 12),
      );
    }
  }

  @override
  bool shouldRepaint(_WallsPainter old) =>
      old.walls.rect != walls.rect ||
      old.walls.front != walls.front ||
      old.walls.ceilingFt != walls.ceilingFt ||
      old.pixelsPerFoot != pixelsPerFoot ||
      old.ink != ink ||
      old.preview != preview;
}

class _ScaleLinePainter extends CustomPainter {
  final Offset start;
  final Offset end;

  /// The sheet's scale, to label the line in feet and inches. 0 labels it
  /// in pixels, for setting the scale.
  final double pixelsPerFoot;

  const _ScaleLinePainter({
    required this.start,
    required this.end,
    this.pixelsPerFoot = 0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const color = Color(0xFFFFC107);
    final line = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(start, end, line);
    for (final p in [start, end]) {
      canvas.drawCircle(p, 5, Paint()..color = color);
      canvas.drawCircle(
        p,
        5,
        Paint()
          ..color = Colors.black
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
    final px = (end - start).distance;
    if (px < 1) return;
    final text = TextPainter(
      text: TextSpan(
        text: pixelsPerFoot > 0
            ? measureLabel(px / pixelsPerFoot)
            : '${px.round()} px',
        style: const TextStyle(
          fontSize: 12,
          color: Colors.black,
          backgroundColor: color,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final mid = Offset.lerp(start, end, 0.5)!;
    text.paint(canvas, mid - Offset(text.width / 2, text.height + 6));
  }

  @override
  bool shouldRepaint(_ScaleLinePainter old) =>
      old.start != start ||
      old.end != end ||
      old.pixelsPerFoot != pixelsPerFoot;
}

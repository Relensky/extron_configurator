import 'package:material_ui/material_ui.dart';
import 'form_factor.dart' show isMobileDevice;
import 'edge_tab.dart';

/// ============================================================================
///  THE PANES DOWN EITHER SIDE
/// ============================================================================
///  Every page in this app is a drawing with a column of controls beside it —
///  the navigation rail on the left, the device palette, the sheet list, the
///  location list on the right — and every one of those columns was a fixed
///  width nobody could argue with. On a laptop that is most of the window
///  spent on a list of names; on a 34" panel it is a 320-pixel strip beside a
///  meter of empty canvas.
///
///  This is the one widget both sides use, so a pane behaves the same wherever
///  it turns up:
///
///    * DRAG THE EDGE to resize it. The divider between the pane and the page
///      IS the handle — there is no second thing to aim at — and the cursor
///      changes over it so it can be found without being told about.
///    * FOLD IT AWAY with the tab on that edge. A folded pane leaves its
///      tab, naming it, because
///      a control that vanishes completely is a control nobody finds again;
///      click it or pull it out to bring the pane back.
///
///  The width and the folded state live in this widget's own State: they are
///  about the window in front of somebody right now, not about the room, and
///  writing them into the room's sidecar would put a colleague's screen size
///  in the project file. They survive tab switches through [storageKey], which
///  is what a [PageStorage] bucket is for.
/// ============================================================================

enum PaneSide { left, right }

/// The same idea across the bottom of a page: a panel whose TOP edge is the
/// handle.
///
/// Its own class rather than a fourth [PaneSide], because a bottom pane is a
/// Column where a side pane is a Row and sharing that through a flag makes
/// both harder to read than either is apart.
///
/// No fold button here: the pages that use one already show it only while
/// something is being edited, so "hide it" is the switch that put it there.
class BottomPane extends StatefulWidget {
  final Widget child;

  /// Remembers the height across rebuilds of the page.
  final String storageKey;

  final double initialHeight;
  final double minHeight;
  final double maxHeight;

  const BottomPane({
    super.key,
    required this.child,
    required this.storageKey,
    this.initialHeight = 190,
    this.minHeight = 90,
    this.maxHeight = 620,
  });

  @override
  State<BottomPane> createState() => _BottomPaneState();
}

class _BottomPaneState extends State<BottomPane> {
  late double _height = widget.initialHeight;
  bool _restored = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restored) return;
    _restored = true;
    final stored = PageStorage.maybeOf(context)?.readState(
      context,
      identifier: 'bottom_pane_${widget.storageKey}',
    );
    if (stored is num) {
      _height = stored.toDouble().clamp(widget.minHeight, widget.maxHeight);
    }
  }

  void _remember() => PageStorage.maybeOf(context)?.writeState(
        context,
        _height,
        identifier: 'bottom_pane_${widget.storageKey}',
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        MouseRegion(
          cursor: SystemMouseCursors.resizeUpDown,
          child: GestureDetector(
            key: ValueKey('pane_grip_${widget.storageKey}'),
            behavior: HitTestBehavior.opaque,
            // Dragging the top edge UP makes the panel taller, which is the
            // direction the edge itself moves.
            onVerticalDragUpdate: (d) {
              setState(() {
                _height = (_height - d.delta.dy)
                    .clamp(widget.minHeight, widget.maxHeight);
              });
              _remember();
            },
            onDoubleTap: () {
              setState(() => _height = widget.initialHeight);
              _remember();
            },
            child: Tooltip(
              message: 'Drag to resize · double-click for the default height',
              child: SizedBox(
                height: 9,
                width: double.infinity,
                child: Center(
                  child: Container(
                    height: 3,
                    width: 44,
                    decoration: BoxDecoration(
                      color: theme.dividerColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: _height, child: widget.child),
      ],
    );
  }
}

/// How wide the strip left behind when a pane is folded away.
double get kFoldedPaneWidth => EdgeTab.room(shown: false);

class SidePane extends StatefulWidget {
  final PaneSide side;

  /// Named on the header bar and on the folded strip, so a folded pane still
  /// says what is inside it.
  final String title;

  final Widget child;

  final double initialWidth;
  final double minWidth;
  final double maxWidth;

  /// Starts folded. The default is open: a pane somebody has to go and find on
  /// first use is a pane they never find.
  final bool initiallyOpen;

  /// Remembers the width and the fold across rebuilds of the page — pass
  /// something stable per pane ('floor_plan_side').
  final String storageKey;

  /// A window narrower than this shows the pane at [minWidth], whatever width
  /// it was given; the given width comes back when the window widens. Null:
  /// the width is the width.
  final double? narrowBelow;

  const SidePane({
    super.key,
    required this.side,
    required this.title,
    required this.child,
    required this.storageKey,
    this.initialWidth = 320,
    this.minWidth = 180,
    this.maxWidth = 620,
    this.initiallyOpen = true,
    this.narrowBelow,
  });

  @override
  State<SidePane> createState() => _SidePaneState();
}

class _SidePaneState extends State<SidePane> {
  late double _width = widget.initialWidth;
  // iPad / iPhone: a pane beside a drawing starts folded - on a tablet held
  // upright it took a third of the screen off the sheet it is about. One tap
  // on the strip opens it, and that is kept.
  late bool _open = widget.initiallyOpen &&
      !(widget.side == PaneSide.right &&
          isMobileDevice);

  /// Restored on the first build, once there is a [PageStorage] to read.
  bool _restored = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restored) return;
    _restored = true;
    final stored = PageStorage.maybeOf(context)?.readState(
      context,
      identifier: 'side_pane_${widget.storageKey}',
    );
    if (stored is Map) {
      final w = (stored['w'] as num?)?.toDouble();
      if (w != null) _width = w.clamp(widget.minWidth, widget.maxWidth);
      _open = stored['open'] != false;
    }
  }

  void _remember() {
    PageStorage.maybeOf(context)?.writeState(
      context,
      {'w': _width, 'open': _open},
      identifier: 'side_pane_${widget.storageKey}',
    );
  }

  /// How far a folded pane's tab has been pulled out.
  double _pulled = 0;

  /// [delta] turned into growth: dragging the right pane's edge LEFT makes
  /// it wider, which is the opposite of the left pane.
  double _grow(double delta) =>
      widget.side == PaneSide.right ? -delta : delta;

  void _resize(double delta) {
    setState(() {
      _width = (_width + _grow(delta)).clamp(widget.minWidth, widget.maxWidth);
    });
    _remember();
  }

  void _toggle() {
    setState(() => _open = !_open);
    _remember();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!_open) return _folded(theme);

    // iPhone: a pane beside the drawing opens across nearly the whole
    // screen - at its desktop width it left the drawing a sliver and itself
    // a column of words. Its chevron (or the drawing's edge) puts it away.
    final phone = widget.side == PaneSide.right &&
        isMobileDevice &&
        MediaQuery.sizeOf(context).shortestSide < 600;
    final below = widget.narrowBelow;
    final narrow =
        below != null && MediaQuery.sizeOf(context).width < below;
    final pane = SizedBox(
      width: phone
          ? (MediaQuery.sizeOf(context).width - 24).clamp(200.0, 2000.0)
          : narrow
          ? widget.minWidth
          : _width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(theme),
          const Divider(height: 1),
          Expanded(child: widget.child),
        ],
      ),
    );

    final grip = _grip(theme);
    return Row(
      children: widget.side == PaneSide.right ? [grip, pane] : [pane, grip],
    );
  }

  /// The divider between the pane and the page, which is also the handle,
  /// with the pane's tab hung on it. [EDGE TABS]: the tab drags too, so a
  /// click on it folds the pane and a drag resizes it.
  Widget _grip(ThemeData theme) {
    final right = widget.side == PaneSide.right;
    final edge = right ? Alignment.centerRight : Alignment.centerLeft;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        key: ValueKey('pane_grip_${widget.storageKey}'),
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (d) => _resize(d.delta.dx),
        child: SizedBox(
          width: EdgeTab.room(shown: true),
          child: Stack(
            children: [
              // Back to the width it opened at, on the edge but off the tab
              // (a double-click there would hold up the tab's own click). A
              // pane dragged to a silly size needs a way back that is not
              // "guess where it was".
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onDoubleTap: () {
                    setState(() => _width = widget.initialWidth);
                    _remember();
                  },
                  child: Tooltip(
                    message:
                        'Drag to resize · double-click for the default width',
                    child: Align(
                      alignment: edge,
                      child: Container(width: 1, color: theme.dividerColor),
                    ),
                  ),
                ),
              ),
              Align(
                alignment: edge,
                child: EdgeTab(
                  key: ValueKey('pane_fold_${widget.storageKey}'),
                  shown: true,
                  hang: right ? TabHang.left : TabHang.right,
                  label: widget.title,
                  tooltip: 'Hide ${widget.title} · drag to resize',
                  onPressed: _toggle,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(ThemeData theme) => SizedBox(
        height: 30,
        child: Row(
          children: [
            const SizedBox(width: 6),
            // Shrunk to fit rather than cut to "T..." - the tab rail at its
            // narrowest left only a letter of "Tabs".
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.title,
                  style: theme.textTheme.labelMedium,
                  maxLines: 1,
                ),
              ),
            ),
            const SizedBox(width: 6),
          ],
        ),
      );

  /// What is left when the pane is folded: its tab, naming it, on the
  /// window's edge. A click or a pull outward brings the pane back.
  Widget _folded(ThemeData theme) {
    final right = widget.side == PaneSide.right;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => _pulled = 0,
        onHorizontalDragUpdate: (d) {
          _pulled += _grow(d.delta.dx);
          if (_pulled > 24 && !_open) _toggle();
        },
        child: SizedBox(
          width: EdgeTab.room(shown: false),
          child: Align(
            alignment: right ? Alignment.centerRight : Alignment.centerLeft,
            child: EdgeTab(
              key: ValueKey('pane_unfold_${widget.storageKey}'),
              shown: false,
              hang: right ? TabHang.left : TabHang.right,
              label: widget.title,
              tooltip: 'Show ${widget.title}',
              onPressed: _toggle,
            ),
          ),
        ),
      ),
    );
  }
}

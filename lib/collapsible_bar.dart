import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:material_ui/material_ui.dart';

import 'edge_tab.dart';
import 'form_factor.dart' show isMobileDevice, isPhone;

/// ============================================================================
///  BARS THAT FOLD AWAY, AND A HEADER THAT SCROLLS
/// ============================================================================
///  At a large Interface Size the button rows over a drawing can fill the
///  page and leave the drawing no height at all. Two tools for that:
///
///    * [CollapsibleBar] folds one row of controls to its name.
///    * [ScrollingHeader] caps everything above the page's body at a share of
///      the height and scrolls it with a visible scrollbar past that.
///
///  Fold states last while the app runs, so a tab switch does not undo them.
/// ============================================================================

/// Which bars are folded, by id.
class BarFolds {
  BarFolds._();

  static final Set<String> _folded = {};

  /// Fires on every fold or unfold, for bars drawn outside a page's state.
  static final ValueNotifier<int> changes = ValueNotifier(0);

  static bool isFolded(String id) => _folded.contains(id);

  static void setFolded(String id, bool folded) {
    final changed = folded ? _folded.add(id) : _folded.remove(id);
    if (changed) changes.value++;
  }

  static void toggle(String id) => setFolded(id, !isFolded(id));

  /// Folds or unfolds every bar in [ids] at once.
  static void setAll(Iterable<String> ids, bool folded) {
    var changed = false;
    for (final id in ids) {
      changed = (folded ? _folded.add(id) : _folded.remove(id)) || changed;
    }
    if (changed) changes.value++;
  }

  static bool allFolded(Iterable<String> ids) => ids.every(_folded.contains);
}

/// A page's name, smaller once its controls are folded away.
class PageTitle extends StatelessWidget {
  final String text;
  final bool folded;

  const PageTitle(this.text, {super.key, required this.folded});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    // Two lines before an ellipsis: squeezed onto one, a phone cut "Device
    // Editor" to "De...".
    return Text(
      text,
      style: folded ? theme.titleSmall : theme.titleLarge,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// Collapse all and Expand all, as one outlined pair: fold or unfold every
/// bar on a page. [onChanged]
/// runs after either, for pages that keep folds of their own.
class FoldAllButtons extends StatelessWidget {
  final String page;
  final List<String> ids;
  final void Function(bool folded)? onChanged;

  const FoldAllButtons({
    super.key,
    required this.page,
    required this.ids,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final line = scheme.outlineVariant;
    // One outlined pair, split down the middle and labeled. A phone keeps
    // the icons only, finger-sized, so the title keeps its line.
    final phone = isPhone(context);
    final touch = isMobileDevice;
    final height = touch ? 34.0 : 26.0;
    Widget half(bool fold) => Tooltip(
          message: fold ? 'Collapse all' : 'Expand all',
          child: InkWell(
            key: ValueKey('${page}_${fold ? 'collapse' : 'expand'}_all'),
            mouseCursor: SystemMouseCursors.click,
            hoverColor: edgeTabAccent(theme).withValues(alpha: 0.12),
            onTap: () {
              BarFolds.setAll(ids, fold);
              onChanged?.call(fold);
            },
            child: SizedBox(
              height: height,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: phone ? 10 : 7),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      fold ? Icons.unfold_less : Icons.unfold_more,
                      size: touch ? 20 : 16,
                      color: scheme.onSurfaceVariant,
                    ),
                    if (!phone) ...[
                      const SizedBox(width: 4),
                      Text(
                        fold ? 'Collapse' : 'Expand',
                        maxLines: 1,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
    return Material(
      type: MaterialType.transparency,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: BorderSide(color: line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          half(true),
          SizedBox(
              width: 1,
              height: height * 0.6,
              child: ColoredBox(color: line)),
          half(false),
        ],
      ),
    );
  }
}

/// [EDGE TABS]: the tab that folds or unfolds bar [id], hung under a page's
/// toolbar and naming it ([name]) while folded. [resizable]: it hangs on a
/// [ScrollingHeader]'s edge, which drags.
EdgeTab foldTab({
  required String id,
  required String name,
  VoidCallback? onChanged,
  bool resizable = true,
}) {
  final folded = BarFolds.isFolded(id);
  final what = name.toLowerCase();
  return EdgeTab(
    key: ValueKey('fold_$id'),
    shown: !folded,
    hang: TabHang.down,
    label: name,
    tooltip: [
      folded ? 'Show the $what' : 'Hide the $what',
      if (resizable) 'drag to resize',
    ].join(' · '),
    onPressed: () {
      BarFolds.toggle(id);
      onChanged?.call();
    },
  );
}

/// Buttons that belong together, boxed with their name, so a long toolbar
/// reads as a few groups rather than one row. The Floor Plan and AV Flow
/// toolbars, and the Floor Plan's selected-device bar.
class ToolGroup extends StatelessWidget {
  final Widget header;
  final List<Widget> children;
  const ToolGroup({super.key, required this.header, required this.children});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [header, ...children],
      ),
    );
  }
}

/// A [ToolGroup]'s name.
class ToolGroupName extends StatelessWidget {
  final String name;
  const ToolGroupName(this.name, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      name.toUpperCase(),
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.bold,
        letterSpacing: 0.6,
      ),
    );
  }
}

/// A row of controls with a chevron in front that folds it to [title].
class CollapsibleBar extends StatelessWidget {
  final String id;
  final String title;
  final Widget child;
  final EdgeInsetsGeometry padding;

  const CollapsibleBar({
    super.key,
    required this.id,
    required this.title,
    required this.child,
    this.padding = const EdgeInsets.only(left: 8),
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: BarFolds.changes,
      builder: (context, _, _) {
        final folded = BarFolds.isFolded(id);
        final toggle = Tooltip(
          message: folded ? 'Show $title' : 'Hide $title',
          child: InkWell(
            key: ValueKey('collapse_$id'),
            borderRadius: BorderRadius.circular(4),
            onTap: () => BarFolds.toggle(id),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // One chevron that turns, not two glyphs swapped.
                  AnimatedRotation(
                    turns: folded ? 0 : 0.25,
                    duration: const Duration(milliseconds: 150),
                    child: Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: theme.hintColor,
                    ),
                  ),
                  if (folded)
                    Text(
                      title,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.hintColor,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
        return Padding(
          padding: padding,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(padding: const EdgeInsets.only(top: 6), child: toggle),
              if (!folded) Expanded(child: child),
            ],
          ),
        );
      },
    );
  }
}

/// [header] over [body], with the header held to [maxFraction] of the height
/// and scrolled, with its scrollbar showing, when it needs more.
///
/// The grip under the header drags it taller or shorter, like a side pane;
/// a double-click puts it back. The height is kept per [id] while the app
/// runs. [tab], when given, hangs in the grip's middle and drags with it -
/// a click on it folds, a drag resizes.
class ScrollingHeader extends StatefulWidget {
  final String id;
  final Widget header;
  final Widget body;
  final double maxFraction;
  final EdgeTab? tab;

  const ScrollingHeader({
    super.key,
    required this.id,
    required this.header,
    required this.body,
    this.maxFraction = 0.5,
    this.tab,
  });

  /// Heights dragged to, by [id]. Absent is the default share.
  static final Map<String, double> _heights = {};

  /// Least the header can be dragged down to, and least the page keeps.
  static const double minHeader = 32;
  static const double minBody = 80;

  /// The drag grip under the header.
  static const double grip = 7;

  @override
  State<ScrollingHeader> createState() => _ScrollingHeaderState();
}

class _ScrollingHeaderState extends State<ScrollingHeader> {
  final ScrollController _scroll = ScrollController();
  final GlobalKey _headerKey = GlobalKey();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  double _shown() =>
      (_headerKey.currentContext?.findRenderObject() as RenderBox?)
          ?.size
          .height ??
      ScrollingHeader.minHeader;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tab = widget.tab;
    final gripHeight =
        tab == null ? ScrollingHeader.grip : EdgeTab.room(shown: tab.shown);
    void reset() => setState(() => ScrollingHeader._heights.remove(widget.id));
    final hint = Tooltip(
      message: 'Drag to resize the controls · double-click for '
          'the default height',
      waitDuration: const Duration(milliseconds: 600),
      child: SizedBox(
        height: ScrollingHeader.grip,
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
    );
    return LayoutBuilder(
      builder: (context, box) {
        final finite = box.maxHeight.isFinite;
        final most = finite
            ? math.max(
                ScrollingHeader.minHeader,
                box.maxHeight - ScrollingHeader.minBody - gripHeight,
              )
            : double.infinity;
        final dragged = ScrollingHeader._heights[widget.id];
        final cap = dragged != null
            ? dragged.clamp(ScrollingHeader.minHeader, most)
            : finite
                ? math.max(48.0, box.maxHeight * widget.maxFraction)
                : double.infinity;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              key: _headerKey,
              constraints: BoxConstraints(maxHeight: cap),
              child: Scrollbar(
                controller: _scroll,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: _scroll,
                  child: widget.header,
                ),
              ),
            ),
            MouseRegion(
              cursor: SystemMouseCursors.resizeUpDown,
              child: GestureDetector(
                key: ValueKey('header_grip_${widget.id}'),
                behavior: HitTestBehavior.opaque,
                // Counted from where the pointer went down, so the edge
                // keeps up with it.
                dragStartBehavior: DragStartBehavior.down,
                // From what is shown now, so the edge follows the pointer
                // even when the header was shorter than its cap.
                onVerticalDragStart: (_) =>
                    ScrollingHeader._heights[widget.id] = _shown(),
                onVerticalDragUpdate: (d) => setState(() {
                  final now =
                      ScrollingHeader._heights[widget.id] ?? _shown();
                  ScrollingHeader._heights[widget.id] = (now + d.delta.dy)
                      .clamp(ScrollingHeader.minHeader, most);
                }),
                onDoubleTap: tab == null ? reset : null,
                child: tab == null
                    ? hint
                    // The double-click is off the tab, so the tab's own
                    // click is not held up waiting for a second one.
                    : SizedBox(
                        height: gripHeight,
                        width: double.infinity,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onDoubleTap: reset,
                                child: const SizedBox.expand(),
                              ),
                            ),
                            Align(
                              alignment: Alignment.topCenter,
                              child: tab,
                            ),
                          ],
                        ),
                      ),
              ),
            ),
            Expanded(child: widget.body),
          ],
        );
      },
    );
  }
}

/// Several [CollapsibleBar]s, one under another - except that on an iPad or
/// iPhone the folded ones share ONE row as small chips, instead of each
/// taking a full-width line to say its name. An open bar keeps its own row.
class CollapsibleBarGroup extends StatelessWidget {
  final List<CollapsibleBar> bars;

  /// Line the folded chips up in a row. Off, this is a plain column - the
  /// desktop, where there is room.
  final bool compact;

  const CollapsibleBarGroup({
    super.key,
    required this.bars,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    if (!compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: bars,
      );
    }
    final theme = Theme.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: BarFolds.changes,
      builder: (context, _, _) {
        final folded = [for (final b in bars) if (BarFolds.isFolded(b.id)) b];
        final open = [for (final b in bars) if (!BarFolds.isFolded(b.id)) b];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (folded.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final b in folded)
                      ActionChip(
                        key: ValueKey('collapse_${b.id}'),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize:
                            MaterialTapTargetSize.shrinkWrap,
                        avatar: Icon(Icons.chevron_right,
                            size: 16, color: theme.hintColor),
                        label: Text(b.title,
                            style: theme.textTheme.labelSmall),
                        tooltip: 'Show ${b.title}',
                        onPressed: () => BarFolds.toggle(b.id),
                      ),
                  ],
                ),
              ),
            ...open,
          ],
        );
      },
    );
  }
}

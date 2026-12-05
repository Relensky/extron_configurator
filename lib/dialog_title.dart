import 'package:material_ui/material_ui.dart';

/// A dialog title with a close X in its top right corner, in place of a
/// Close button at the bottom. [actions] sit before the X (full screen, say).
class DialogTitle extends StatelessWidget {
  final Widget title;
  final List<Widget> actions;

  /// What the X does; pops the dialog (with no result) when null.
  final VoidCallback? onClose;

  /// Turns the X off, for a dialog that may not close yet.
  final bool canClose;
  final String closeTooltip;
  final Key? closeKey;

  const DialogTitle(
    this.title, {
    super.key,
    this.actions = const [],
    this.onClose,
    this.canClose = true,
    this.closeTooltip = 'Close',
    this.closeKey,
  });

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: title),
          ...actions,
          IconButton(
            key: closeKey ?? const ValueKey('dialog_close'),
            tooltip: closeTooltip,
            icon: const Icon(Icons.close),
            onPressed: !canClose
                ? null
                : onClose ?? () => Navigator.of(context).maybePop(),
          ),
        ],
      );
}

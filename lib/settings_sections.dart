import 'package:material_ui/material_ui.dart';

import 'contrast.dart';

/// The shared look of the System page and each device page: a title, a
/// search bar with Expand all and Collapse all beside it, and the settings in
/// collapsible section cards.

/// Page title, with a line under it and the page's own actions to the right.
class SettingsPageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  const SettingsPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: theme.textTheme.headlineSmall?.copyWith(
            color: scheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ],
    );
    // A phone puts the actions under the title.
    return LayoutBuilder(builder: (context, box) {
      if (actions.isEmpty) return heading;
      if (box.maxWidth < 700) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading,
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: actions,
            ),
          ],
        );
      }
      return Row(
        children: [
          Expanded(child: heading),
          const SizedBox(width: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          ),
        ],
      );
    });
  }
}

/// Search, then Expand all and Collapse all, always together. [below] sits
/// under them in the same panel (the System page's jump chips).
class SettingsToolbar extends StatelessWidget {
  final TextEditingController search;
  final ValueChanged<String> onSearch;
  final VoidCallback onExpandAll;
  final VoidCallback onCollapseAll;
  final String hint;

  /// Prefix for the widget keys: `<prefix>_filter`, `<prefix>_expand_all`,
  /// `<prefix>_collapse_all`.
  final String keyPrefix;
  final Widget? below;

  const SettingsToolbar({
    super.key,
    required this.search,
    required this.onSearch,
    required this.onExpandAll,
    required this.onCollapseAll,
    required this.keyPrefix,
    this.hint = 'Find a setting',
    this.below,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final field = TextField(
      key: ValueKey('${keyPrefix}_filter'),
      controller: search,
      onChanged: onSearch,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: scheme.surface,
        prefixIcon: const Icon(Icons.search, size: 20),
        hintText: hint,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        suffixIcon: search.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear the search',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () {
                  search.clear();
                  onSearch('');
                },
              ),
      ),
    );
    // Wraps: on a phone at a large text size the pair is wider than the page.
    final fold = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          key: ValueKey('${keyPrefix}_expand_all'),
          icon: const Icon(Icons.unfold_more, size: 18),
          label: const Text('Expand all'),
          onPressed: onExpandAll,
        ),
        OutlinedButton.icon(
          key: ValueKey('${keyPrefix}_collapse_all'),
          icon: const Icon(Icons.unfold_less, size: 18),
          label: const Text('Collapse all'),
          onPressed: onCollapseAll,
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(builder: (context, box) {
            // A narrow window stacks the buttons under the search.
            if (box.maxWidth < 560) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [field, const SizedBox(height: 8), fold],
              );
            }
            return Row(
              children: [
                Expanded(child: field),
                const SizedBox(width: 12),
                fold,
              ],
            );
          }),
          if (below != null) ...[
            const SizedBox(height: 10),
            below!,
          ],
        ],
      ),
    );
  }
}

/// One collapsible section: an icon, the title, a count, the section's own
/// action, and its settings when open.
class SettingsSectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final int? count;
  final bool open;
  final VoidCallback onToggle;
  final Widget? trailing;
  final Widget child;

  /// On the tappable header, for tests and jumps.
  final Key? headerKey;

  const SettingsSectionCard({
    super.key,
    required this.title,
    required this.icon,
    required this.open,
    required this.onToggle,
    required this.child,
    this.count,
    this.trailing,
    this.headerKey,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final badge = scheme.primaryContainer;
    final countFill = scheme.surfaceContainerHighest;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: headerKey,
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: badge,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(icon, size: 18, color: foregroundOn(scheme, badge)),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (count != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: countFill,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$count',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: readableOn(countFill,
                              prefer: [scheme.onSurfaceVariant]),
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  ?trailing,
                  AnimatedRotation(
                    turns: open ? 0.25 : 0,
                    duration: const Duration(milliseconds: 150),
                    child: Icon(Icons.chevron_right,
                        color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(width: 6),
                ],
              ),
            ),
          ),
          if (open) ...[
            Divider(height: 1, color: scheme.outlineVariant),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: child,
            ),
          ],
        ],
      ),
    );
  }
}

/// Fields in reading order, two columns on a wide window. A [wide] field
/// takes the whole row.
Widget settingsGrid(List<(Widget, bool)> fields) =>
    LayoutBuilder(builder: (context, box) {
      const gap = 24.0;
      final twoColumns = box.maxWidth >= 900;
      final half = (box.maxWidth - gap) / 2;
      return Wrap(
        spacing: gap,
        children: [
          for (final (field, wide) in fields)
            SizedBox(
              width: twoColumns && !wide ? half : box.maxWidth,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: field,
              ),
            ),
        ],
      );
    });

/// An icon for a section, from the words in its title.
IconData settingsIconFor(String title) {
  final t = title.toLowerCase();
  const byWord = <String, IconData>{
    'model': Icons.memory,
    'build': Icons.inventory_2_outlined,
    'schedule': Icons.event_outlined,
    'astra': Icons.event_outlined,
    'metric': Icons.insights_outlined,
    'environment': Icons.developer_board_outlined,
    'room': Icons.meeting_room_outlined,
    'name': Icons.badge_outlined,
    'touch': Icons.touch_app_outlined,
    'panel': Icons.touch_app_outlined,
    'camera': Icons.videocam_outlined,
    'preset': Icons.videocam_outlined,
    'volume': Icons.volume_up_outlined,
    'audio': Icons.volume_up_outlined,
    'mic': Icons.mic_none_outlined,
    'input': Icons.input,
    'source': Icons.input,
    'output': Icons.output,
    'display': Icons.tv_outlined,
    'power': Icons.power_outlined,
    'relay': Icons.electrical_services_outlined,
    'connection': Icons.lan_outlined,
    'network': Icons.lan_outlined,
    'processor': Icons.developer_board_outlined,
    'notification': Icons.notifications_none,
    'teams': Icons.notifications_none,
    'reboot': Icons.restart_alt,
    'timing': Icons.timer_outlined,
    'switch': Icons.swap_horiz,
  };
  for (final e in byWord.entries) {
    if (t.contains(e.key)) return e.value;
  }
  return Icons.tune;
}

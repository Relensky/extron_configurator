import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'app_state.dart';
import 'build_section.dart';
import 'config_maintenance.dart';
import 'schema_field_builder.dart';
import 'ui_schema.dart' show SystemGroup;
import 'responsive.dart' show kFloatingButtonClearance;

/// SCHEMA-DRIVEN: every field on this tab is rendered from the loaded
/// UiSchema (ui_schema.json). Add a key to config.json and an entry in
/// ui_schema.json and it appears here with the right widget, label,
/// description and dropdown options, no rebuild required.
///
/// SYSTEM_SETUP is split under the headings in ui_schema.json's
/// "system_groups" (display only: no key moves); a key no heading names goes
/// under Other. Every other top-level block that is not a numbered device
/// (ENVIRONMENT, METRICS_CONFIG, ROOM_SCHEDULE...) is a heading of its own,
/// with its own Check Defaults. Within a heading, rows are sorted A-Z by the
/// label shown.
class SystemSettingsView extends StatefulWidget {
  const SystemSettingsView({super.key});

  @override
  State<SystemSettingsView> createState() => _SystemSettingsViewState();
}

/// One heading on the tab and the keys under it.
class _Group {
  /// Stable id: 'SYSTEM_SETUP:<label>' for a SYSTEM_SETUP heading, else the
  /// block's own key.
  final String id;
  final String title;
  final String sectionKey;
  final List<String> keys;
  final String? description;

  const _Group({
    required this.id,
    required this.title,
    required this.sectionKey,
    required this.keys,
    this.description,
  });

  bool get isSystem => sectionKey == 'SYSTEM_SETUP';
}

class _SystemSettingsViewState extends State<SystemSettingsView> {
  final TextEditingController _filter = TextEditingController();
  final Set<String> _collapsed = {};
  final Map<String, GlobalKey> _cardKeys = {};

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  /// The headings, in order, each with its keys sorted A-Z by label.
  List<_Group> _groups(AppStateProvider provider) {
    final schema = provider.uiSchema;
    final config = provider.roomConfig;
    final setup = config['SYSTEM_SETUP'] as Map<String, dynamic>;

    String labelOf(String section, String key) {
      final map = config[section];
      return schema.editorLabelFor(key,
              map is Map<String, dynamic> ? map : const {},
              sectionKey: section) ??
          key;
    }

    List<String> sorted(String section, Iterable<String> keys) =>
        keys.toList()
          ..sort((a, b) => labelOf(section, a)
              .toLowerCase()
              .compareTo(labelOf(section, b).toLowerCase()));

    // dev_ hardware counts stay owned by the Setup Wizard tab.
    final groups = schema.systemGroups;
    final buckets = List.generate(groups.length + 1, (_) => <String>[]);
    for (final key in setup.keys) {
      if (key.startsWith('dev_')) continue;
      final at = schema.systemGroupOf(key);
      buckets[at < 0 ? groups.length : at].add(key);
    }

    final blocks = [
      for (final e in config.entries)
        if (e.value is Map && schema.isExtraSection(e.key)) e.key,
    ];
    final placed = <String>{};
    final out = <_Group>[];

    void addBlock(String section) {
      if (!blocks.contains(section) || !placed.add(section)) return;
      final spec = schema.specFor(section);
      out.add(_Group(
        id: section,
        title: spec?.label ?? section,
        sectionKey: section,
        keys: section == kBuildSection
            ? const []
            : sorted(section,
                (config[section] as Map).keys.map((k) => k.toString())),
        description: spec?.description,
      ));
    }

    void addSystem(String title, List<String> keys) {
      if (keys.isEmpty) return;
      out.add(_Group(
        id: 'SYSTEM_SETUP:$title',
        title: title,
        sectionKey: 'SYSTEM_SETUP',
        keys: sorted('SYSTEM_SETUP', keys),
      ));
    }

    for (var i = 0; i < groups.length; i++) {
      final SystemGroup g = groups[i];
      addSystem(g.label, buckets[i]);
      g.sections.forEach(addBlock);
    }
    // No headings in the schema: one System Settings heading, as before.
    addSystem(groups.isEmpty ? 'System Settings' : 'Other',
        buckets[groups.length]);
    blocks.forEach(addBlock);
    return out;
  }

  /// [group] narrowed to the rows matching the filter text.
  _Group _filtered(AppStateProvider provider, _Group group, String query) {
    if (query.isEmpty || group.title.toLowerCase().contains(query)) {
      return group;
    }
    final map = provider.roomConfig[group.sectionKey];
    final section = map is Map<String, dynamic> ? map : <String, dynamic>{};
    bool hit(String key) {
      final label = provider.uiSchema
              .editorLabelFor(key, section, sectionKey: group.sectionKey) ??
          key;
      return key.toLowerCase().contains(query) ||
          label.toLowerCase().contains(query);
    }

    return _Group(
      id: group.id,
      title: group.title,
      sectionKey: group.sectionKey,
      keys: group.keys.where(hit).toList(),
      description: group.description,
    );
  }

  void _jumpTo(String id) {
    setState(() => _collapsed.remove(id));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _cardKeys[id]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(ctx,
            duration: const Duration(milliseconds: 250));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final systemSetup =
        provider.roomConfig['SYSTEM_SETUP'] as Map<String, dynamic>?;

    if (systemSetup == null || systemSetup.isEmpty) {
      return const Center(
          child: Text('No SYSTEM_SETUP found in the current config.'));
    }

    final theme = Theme.of(context);
    // In widget keys, so every row is rebuilt fresh when the theme flips.
    final brightness = theme.brightness;
    final width = MediaQuery.sizeOf(context).width;
    final pad = width < 600 ? 16.0 : 32.0;
    final query = _filter.text.trim().toLowerCase();

    final all = _groups(provider);
    final shown = [
      for (final g in all) _filtered(provider, g, query),
    ].where((g) => query.isEmpty || g.keys.isNotEmpty).toList();

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, pad, pad, kFloatingButtonClearance),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _topBar(context, provider, all, brightness),
          const SizedBox(height: 16),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text('No setting matches "${_filter.text.trim()}".',
                  textAlign: TextAlign.center),
            ),
          for (final g in shown)
            _card(context, provider, g, brightness,
                open: query.isNotEmpty || !_collapsed.contains(g.id)),
        ],
      ),
    );
  }

  /// Title, filter, Check Defaults for SYSTEM_SETUP, and a jump button per
  /// heading.
  Widget _topBar(BuildContext context, AppStateProvider provider,
      List<_Group> groups, Brightness brightness) {
    final theme = Theme.of(context);
    return Column(
      key: ValueKey('sys_settings_title_SYSTEM_SETUP_$brightness'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Wraps: on a phone the controls drop under the title.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text(
              'System Settings',
              style: theme.textTheme.headlineMedium
                  ?.copyWith(color: theme.colorScheme.onSurface),
            ),
            // A Wrap too: on a phone the button drops under the search.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 240,
                  child: TextField(
                    key: const ValueKey('sys_settings_filter'),
                    controller: _filter,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Icons.search, size: 20),
                      hintText: 'Find a setting',
                      border: const OutlineInputBorder(),
                      suffixIcon: _filter.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear',
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () =>
                                  setState(() => _filter.clear()),
                            ),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.playlist_add_check),
                  label: const Text('Check Defaults'),
                  onPressed: () => showCheckDefaultsDialog(
                      context, provider, 'SYSTEM_SETUP'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final g in groups)
              ActionChip(
                key: ValueKey('sys_settings_jump_${g.id}'),
                visualDensity: VisualDensity.compact,
                label: Text(g.title),
                onPressed: () => _jumpTo(g.id),
              ),
            if (groups.length > 1)
              TextButton(
                onPressed: () => setState(() {
                  if (_collapsed.isEmpty) {
                    _collapsed.addAll(groups.map((g) => g.id));
                  } else {
                    _collapsed.clear();
                  }
                }),
                child: Text(_collapsed.isEmpty ? 'Collapse all' : 'Expand all'),
              ),
          ],
        ),
      ],
    );
  }

  /// One heading as a card: title, count, Check Defaults for a block, and
  /// its rows (two columns on a wide window).
  Widget _card(BuildContext context, AppStateProvider provider, _Group g,
      Brightness brightness, {required bool open}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isBuild = g.sectionKey == kBuildSection;
    final count = isBuild ? '' : ' (${g.keys.length})';
    return Card(
      key: _cardKeys.putIfAbsent(g.id, GlobalKey.new),
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: ValueKey('sys_settings_title_${g.id}_$brightness'),
            onTap: () => setState(() =>
                _collapsed.contains(g.id)
                    ? _collapsed.remove(g.id)
                    : _collapsed.add(g.id)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(
                children: [
                  Icon(open ? Icons.expand_more : Icons.chevron_right,
                      color: scheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${g.title}$count',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  // Blocks diff against their own defaults.
                  if (!g.isSystem && !isBuild)
                    TextButton.icon(
                      icon: const Icon(Icons.playlist_add_check, size: 18),
                      label: const Text('Check Defaults'),
                      onPressed: () => showCheckDefaultsDialog(
                          context, provider, g.sectionKey),
                    ),
                ],
              ),
            ),
          ),
          if (open) ...[
            Divider(height: 1, color: scheme.outlineVariant),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: isBuild
                  ? _buildSummary(provider, g, brightness)
                  : _rows(context, provider, g, brightness),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSummary(
      AppStateProvider provider, _Group g, Brightness brightness) {
    final build = BuildInfo.from(provider.roomConfig[g.sectionKey]);
    return Padding(
      key: ValueKey('sys_settings_build_summary_$brightness'),
      padding: const EdgeInsets.only(bottom: 16),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.inventory_2_outlined),
        title: Text(build == null || build.blank
            ? 'Not built yet'
            : build.describe),
        subtitle: Text(g.description ??
            'Written by local_build.py. Don\'t edit it by hand.'),
      ),
    );
  }

  Widget _rows(BuildContext context, AppStateProvider provider, _Group g,
      Brightness brightness) {
    final section = provider.roomConfig[g.sectionKey];
    final fields = <(Widget, bool)>[];
    for (final key in g.keys) {
      final value = section is Map ? section[key] : null;
      // One call handles text/int/double/bool/dropdown/combo/hidden.
      final field = SchemaFieldBuilder.buildField(
        context: context,
        provider: provider,
        sectionKey: g.sectionKey,
        fieldKey: key,
        value: value,
        // Every system setting can be removed (confirmed); Check Defaults
        // adds it back later if needed.
        onDelete: () =>
            confirmRemoveConfigKey(context, provider, g.sectionKey, key),
      );
      // Hidden by the schema (e.g. gui_tab_type, written by gui_inputs).
      if (field == null) continue;
      final wide = provider.uiSchema
              .specFor(key, sectionKey: g.sectionKey)
              ?.type ==
          'combo';
      fields.add((
        KeyedSubtree(
          // Section + key + brightness: a clean rebuild of every row when
          // the theme toggles, and no slot reuse showing a neighbor's state.
          key: ValueKey('${g.sectionKey}.${key}_$brightness'),
          child: field,
        ),
        wide,
      ));
    }
    return LayoutBuilder(builder: (context, box) {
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
  }
}

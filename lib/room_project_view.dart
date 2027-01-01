import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

import 'app_logger.dart';
import 'app_state.dart';
import 'csdu_processor.dart';
import 'dialog_title.dart';
import 'extron_device_types.dart';
import 'room_project.dart';
import 'room_sidecar.dart';

/// The Room JSON tab: the open room's Extron project (`<Room>.json`, the file
/// CSDU deploys) and its RoomConfig.json addresses, made or edited here and
/// kept in step with the room's config, processors.json and the touch
/// panels' WhereUsed sheets.
class RoomProjectView extends StatefulWidget {
  const RoomProjectView({super.key});

  @override
  State<RoomProjectView> createState() => _RoomProjectViewState();
}

class _RoomProjectViewState extends State<RoomProjectView> {
  RoomProjectFiles? _files;
  RoomProject? _project;
  bool _dirty = false;
  String _status = '';

  /// Bumped on load, so every field takes its value afresh.
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final p = context.read<AppStateProvider>();
    _files = roomProjectFilesFor(p.currentConfigPath);
    _project = _files != null && _files!.exists ? RoomProject.load(_files!) : null;
    _dirty = false;
    _gen++;
  }

  void _changed(VoidCallback f) => setState(() {
        f();
        _dirty = true;
      });

  Future<void> _save() async {
    final p = context.read<AppStateProvider>();
    final files = _files!, project = _project!;
    try {
      final backups = await saveRoomProject(
        project,
        files,
        backupDir: path.join(roomFolderPath(p.currentConfigPath), 'room_json_backups'),
      );
      AppLogger.logInfo('Saved ${files.projectFile}'
          '${backups.isEmpty ? '' : ' (backed up: ${backups.join(', ')})'}');
      setState(() {
        _dirty = false;
        _status = 'Saved ${path.basename(files.projectFile)} and '
            '${path.basename(files.dataFile(project))}'
            '${backups.isEmpty ? '' : '; the old ones are backed up'}';
      });
    } catch (e) {
      AppLogger.logError('Could not save ${files.projectFile}', e);
      setState(() => _status = 'Could not save: $e');
    }
  }

  Future<void> _create(String? modelRoom) async {
    final files = _files!;
    RoomProject? model;
    if (modelRoom != null) {
      final f = modelProjects(files)[modelRoom];
      if (f != null) {
        model = RoomProject.load(RoomProjectFiles(path.dirname(f), modelRoom, f));
      }
    }
    final p = context.read<AppStateProvider>();
    final project = newRoomProject(files.room, model: model);
    _fillProcessorIp(project, p);
    setState(() {
      _project = project;
      _dirty = true;
      _gen++;
      _status = 'New ${path.basename(files.projectFile)}'
          '${modelRoom == null ? '' : ' from $modelRoom'}: fill in its '
          'addresses, then Save';
    });
  }

  /// The processor's LAN address from processors.json, where empty.
  void _fillProcessorIp(RoomProject project, AppStateProvider p) {
    final ip = processorForRoom(p.processors, _files!.room)?.ip ?? '';
    if (ip.isEmpty) return;
    final primary = project.system('primary_device_alias');
    for (final d in project.devices.where((d) => RoomProject.alias(d) == primary)) {
      for (final i in RoomProject.interfaces(d)) {
        if ('${i['type']}' == 'LAN' && project.addressOf(i).isEmpty) {
          project.setAddress(i, ip);
        }
      }
    }
  }

  /// Applies the fix [problem] offers.
  void _fix(ProjectProblem problem, AppStateProvider p) {
    final project = _project!, files = _files!;
    final primary = project.system('primary_device_alias');
    if (problem.fixLabel!.startsWith('Set processor1')) {
      p.updateDeviceValue('SYSTEM_SETUP', 'processor1', primary);
      setState(() => _status = 'The room config\'s processor1 is now $primary '
          '(save the room to keep it)');
      return;
    }
    _changed(() {
      if (problem.fixLabel!.startsWith('Name it')) {
        project.setSystem('name', files.room);
      } else if (problem.fixLabel!.startsWith('Use ')) {
        final ip = processorForRoom(p.processors, files.room)?.ip ?? '';
        for (final d in project.devices.where((d) => RoomProject.alias(d) == primary)) {
          for (final i in RoomProject.interfaces(d)) {
            if ('${i['type']}' == 'LAN') project.setAddress(i, ip);
          }
        }
        _gen++;
      }
    });
  }

  /// Renames [dev]'s alias, and the room config's processor/spdevice entries
  /// that named it.
  void _rename(Map<String, dynamic> dev, String to, AppStateProvider p) {
    final from = RoomProject.alias(dev);
    if (to == from || to.isEmpty) return;
    _changed(() => _project!.renameAlias(dev, to));
    final setup = p.roomConfig['SYSTEM_SETUP'];
    if (setup is Map) {
      for (final e in setup.entries.toList()) {
        if (RegExp(r'^(processor|spdevice)\d+$').hasMatch('${e.key}') &&
            '${e.value}' == from) {
          p.updateDeviceValue('SYSTEM_SETUP', '${e.key}', to);
        }
      }
    }
    final sheet = whereUsedNameFor(to);
    setState(() => _status = 'Renamed $from to $to'
        '${dev['ui'] is Map ? '. Its WhereUsed sheet must now be named $sheet' : ''}');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AppStateProvider>();
    final theme = Theme.of(context);
    final files = _files;
    if (files == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'This room\'s config isn\'t in a ControlScript code folder '
            '(<Room>/code/upload_to_root/config.json), so it has no project '
            'JSON to make or edit here.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final project = _project;
    return Scaffold(
      body: ListView(
        key: const ValueKey('room_json_view'),
        padding: const EdgeInsets.fromLTRB(16, 16, 28, 16),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${files.room} project JSON',
                        style: theme.textTheme.titleLarge),
                    SelectableText(files.projectFile,
                        style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              if (project != null) ...[
                TextButton.icon(
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Reload'),
                  onPressed: () => setState(() {
                    _load();
                    _status = files.exists ? 'Reloaded from disk' : '';
                  }),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  key: const ValueKey('room_json_save'),
                  icon: const Icon(Icons.save, size: 18),
                  label: Text(files.exists ? 'Save' : 'Create file'),
                  onPressed: _dirty || !files.exists ? _save : null,
                ),
              ],
            ],
          ),
          if (_status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_status, key: const ValueKey('room_json_status')),
            ),
          const SizedBox(height: 12),
          if (project == null) _createCard(theme, files) else ...[
            _problems(theme, project, files, p),
            _systemCard(theme, project),
            const SizedBox(height: 12),
            for (final d in project.devices) _deviceCard(theme, project, files, d, p),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const ValueKey('room_json_add_device'),
                icon: const Icon(Icons.add),
                label: const Text('Add device'),
                onPressed: () => _addDevice(files),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _createCard(ThemeData theme, RoomProjectFiles files) {
    final models = modelProjects(files).keys.toList();
    String? model = models.isEmpty ? null : models.first;
    return StatefulBuilder(
      builder: (context, refresh) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${path.basename(files.projectFile)} doesn\'t exist yet.',
                  style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              const Text(
                'Start from another room\'s project or from a processor and a '
                'touch panel. Another room\'s project brings its settings, '
                'devices and touch panel layouts, renamed for this room, and '
                'leaves this room\'s own LAN addresses for you to fill in.',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (models.isNotEmpty) ...[
                    DropdownButton<String>(
                      key: const ValueKey('room_json_model'),
                      value: model,
                      items: [
                        for (final m in models)
                          DropdownMenuItem(value: m, child: Text(m)),
                      ],
                      onChanged: (v) => refresh(() => model = v),
                    ),
                    FilledButton(
                      key: const ValueKey('room_json_create_from'),
                      onPressed: () => _create(model),
                      child: const Text('Start from this room'),
                    ),
                  ],
                  OutlinedButton(
                    key: const ValueKey('room_json_create_blank'),
                    onPressed: () => _create(null),
                    child: const Text('Start with a processor and a panel'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _problems(ThemeData theme, RoomProject project, RoomProjectFiles files,
      AppStateProvider p) {
    final setup = p.roomConfig['SYSTEM_SETUP'];
    final list = projectProblems(
      project,
      files,
      systemSetup: setup is Map ? Map<String, dynamic>.from(setup) : null,
      processorIp: processorForRoom(p.processors, files.room)?.ip,
    );
    // The GUI python against the panels' WhereUsed sheets.
    final panels = [
      for (final d in project.devices)
        if (d['ui'] is Map)
          TouchPanel(RoomProject.alias(d),
              '${(d['ui'] as Map)['layout_file'] ?? ''}'),
    ];
    final sheets = whereUsedForPanels(
        panels, files.codeDir, files.templateRoot ?? '');
    final bad = uiSheetMismatches(readUiNames(files.codeDir), {
      for (final f in sheets.values.nonNulls.toSet()) f: readWhereUsed(f),
    });
    list.addAll([
      for (final x in bad.take(8)) ProjectProblem('src/ui: $x'),
      if (bad.length > 8)
        ProjectProblem('src/ui: ${bad.length - 8} more names out of step '
            'with the WhereUsed sheet'),
    ]);
    if (list.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            Icon(Icons.check_circle, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            const Text('In step with the room config, processors.json and the '
                'WhereUsed sheets'),
          ],
        ),
      );
    }
    return Card(
      key: const ValueKey('room_json_problems'),
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final x in list)
              Row(
                children: [
                  Icon(Icons.warning_amber, size: 18, color: theme.colorScheme.error),
                  const SizedBox(width: 8),
                  Expanded(child: Text(x.text)),
                  if (x.fixLabel != null)
                    TextButton(
                      onPressed: () => _fix(x, p),
                      child: Text(x.fixLabel!),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _field(String label, String value, ValueChanged<String> onChanged,
      {Key? key, double width = 240, ValueChanged<String>? onCommit}) {
    return SizedBox(
      width: width,
      child: TextFormField(
        key: key ?? ValueKey('$label$_gen'),
        initialValue: value,
        decoration: InputDecoration(labelText: label, isDense: true),
        onChanged: onChanged,
        onFieldSubmitted: onCommit,
      ),
    );
  }

  Widget _systemCard(ThemeData theme, RoomProject project) {
    final aliases = project.devices.map(RoomProject.alias).where((a) => a.isNotEmpty).toSet().toList();
    final primary = project.system('primary_device_alias');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('System', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                _field('Name', project.system('name'),
                    (v) => _changed(() => project.setSystem('name', v)),
                    key: ValueKey('room_json_name$_gen')),
                _field('System ID', project.system('system_id'),
                    (v) => _changed(() => project.setSystem('system_id', v)),
                    width: 120),
                _field('Version', project.system('version'),
                    (v) => _changed(() => project.setSystem('version', v)),
                    width: 120),
                _field('Author', project.author,
                    (v) => _changed(() => project.setAuthor(name: v))),
                _field('Email', project.email,
                    (v) => _changed(() => project.setAuthor(email: v)),
                    width: 260),
                SizedBox(
                  width: 240,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('room_json_primary$_gen$primary'),
                    initialValue: aliases.contains(primary) ? primary : null,
                    decoration: const InputDecoration(
                        labelText: 'Primary device', isDense: true),
                    items: [
                      for (final a in aliases)
                        DropdownMenuItem(value: a, child: Text(a)),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        _changed(() => project.setSystem('primary_device_alias', v));
                      }
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _deviceCard(ThemeData theme, RoomProject project, RoomProjectFiles files,
      Map<String, dynamic> d, AppStateProvider p) {
    final alias = RoomProject.alias(d);
    final kind = RoomProject.kindOf(d);
    final type = deviceTypeForPart('${d['part_number'] ?? ''}');
    final ui = d['ui'];
    final layouts = layoutFiles(files);
    return Card(
      key: ValueKey('room_json_device_$alias'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(switch (kind) {
                  ExtronDeviceKind.processor => Icons.memory,
                  ExtronDeviceKind.panel => Icons.tablet_mac,
                  ExtronDeviceKind.ebus => Icons.settings_input_component,
                  _ => Icons.devices_other,
                }),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$alias  ·  ${type?.title ?? d['part_number'] ?? ''}'
                    '${project.system('primary_device_alias') == alias ? '  (primary)' : ''}',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Remove this device',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _changed(() => project.removeDevice(d)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                // The alias renames on Enter or leaving the field, so the
                // data file and the room config follow it once, not per key.
                _AliasField(
                  key: ValueKey('room_json_alias_$alias$_gen'),
                  alias: alias,
                  onCommit: (v) => _rename(d, v.trim(), p),
                ),
                _field('Name', '${d['name'] ?? ''}',
                    (v) => _changed(() => d['name'] = v),
                    width: 300),
                SizedBox(
                  width: 320,
                  child: _PartPicker(
                    key: ValueKey('room_json_part_$alias$_gen'),
                    part: '${d['part_number'] ?? ''}',
                    onPicked: (t) => _changed(() => d['part_number'] = t.part),
                  ),
                ),
                if (d.containsKey('ebus_id'))
                  _field('eBUS ID', '${d['ebus_id']}', (v) {
                    final n = int.tryParse(v.trim());
                    if (n != null) _changed(() => d['ebus_id'] = n);
                  }, width: 100),
                if (d['network'] is Map &&
                    (d['network'] as Map).containsKey('host_network_type'))
                  SizedBox(
                    width: 160,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('host_$alias$_gen'),
                      initialValue: '${(d['network'] as Map)['host_network_type']}',
                      decoration: const InputDecoration(
                          labelText: 'Host network', isDense: true),
                      items: [
                        for (final t in {'LAN', 'AVLAN', '${(d['network'] as Map)['host_network_type']}'})
                          DropdownMenuItem(value: t, child: Text(t)),
                      ],
                      onChanged: (v) => _changed(
                          () => (d['network'] as Map)['host_network_type'] = v),
                    ),
                  ),
              ],
            ),
            for (final i in RoomProject.interfaces(d)) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 120,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('type_${alias}_${i['type']}$_gen'),
                      initialValue: '${i['type']}',
                      decoration: const InputDecoration(
                          labelText: 'Interface', isDense: true),
                      items: [
                        for (final t in {'LAN', 'AVLAN', 'NAV', 'OOB', '${i['type']}'})
                          DropdownMenuItem(value: t, child: Text(t)),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          _changed(() {
                            project.setInterfaceType(d, i, v);
                            _gen++;
                          });
                        }
                      },
                    ),
                  ),
                  _field('Address', project.addressOf(i),
                      (v) => _changed(() => project.setAddress(i, v.trim())),
                      key: ValueKey('room_json_addr_${alias}_${i['type']}$_gen'),
                      width: 200),
                  FilterChip(
                    label: const Text('Kept in RoomConfig.json'),
                    tooltip: 'The project refers to ${addressRef(alias, '${i['type']}')} '
                        'and the address is kept in the data file',
                    selected: project.isRef(i),
                    onSelected: (v) => _changed(() => project.keepInData(d, i, v)),
                  ),
                ],
              ),
            ],
            if (ui is Map) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 16,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  SizedBox(
                    width: 280,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('room_json_layout_$alias$_gen'),
                      initialValue: '${ui['layout_file'] ?? ''}'.isEmpty
                          ? null
                          : '${ui['layout_file']}',
                      decoration: const InputDecoration(
                          labelText: 'Layout (.gdl)', isDense: true),
                      items: [
                        for (final l in {...layouts, if ('${ui['layout_file'] ?? ''}'.isNotEmpty) '${ui['layout_file']}'})
                          DropdownMenuItem(value: l, child: Text(l)),
                      ],
                      onChanged: (v) => _changed(() => ui['layout_file'] = v ?? ''),
                    ),
                  ),
                  _field('Control web ID', '${d['extron_control_web_id'] ?? ''}',
                      (v) => _changed(() => d['extron_control_web_id'] = v),
                      width: 160),
                  Text(
                    'WhereUsed sheet: ${whereUsedNameFor(alias)}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _addDevice(RoomProjectFiles files) async {
    final t = await showDialog<ExtronDeviceType>(
      context: context,
      builder: (ctx) => const _DeviceTypeDialog(),
    );
    if (t == null || !mounted) return;
    _changed(() {
      _project!.addDevice(t, files.room);
      _gen++;
    });
  }
}

/// The alias, renamed only when committed.
class _AliasField extends StatefulWidget {
  final String alias;
  final ValueChanged<String> onCommit;
  const _AliasField({super.key, required this.alias, required this.onCommit});

  @override
  State<_AliasField> createState() => _AliasFieldState();
}

class _AliasFieldState extends State<_AliasField> {
  late final _c = TextEditingController(text: widget.alias);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) widget.onCommit(_c.text);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 200,
        child: TextField(
          key: const ValueKey('alias_text'),
          controller: _c,
          focusNode: _focus,
          decoration: const InputDecoration(
            labelText: 'Alias',
            helperText: 'Enter to rename',
            isDense: true,
          ),
          onSubmitted: widget.onCommit,
        ),
      );
}

/// A part number, picked from the ControlScript extension's device list.
class _PartPicker extends StatelessWidget {
  final String part;
  final ValueChanged<ExtronDeviceType> onPicked;
  const _PartPicker({super.key, required this.part, required this.onPicked});

  @override
  Widget build(BuildContext context) {
    final now = deviceTypeForPart(part);
    return Autocomplete<ExtronDeviceType>(
      initialValue: TextEditingValue(
          text: now == null ? part : '${now.title} (${now.part})'),
      displayStringForOption: (t) => '${t.title} (${t.part})',
      optionsBuilder: (v) {
        final q = v.text.toLowerCase();
        return kExtronDeviceTypes.where((t) =>
            q.isEmpty ||
            t.title.toLowerCase().contains(q) ||
            t.part.toLowerCase().contains(q));
      },
      onSelected: onPicked,
      fieldViewBuilder: (context, c, f, submit) => TextField(
        controller: c,
        focusNode: f,
        decoration: const InputDecoration(labelText: 'Model / part number', isDense: true),
      ),
    );
  }
}

/// Picks a device type to add.
class _DeviceTypeDialog extends StatefulWidget {
  const _DeviceTypeDialog();

  @override
  State<_DeviceTypeDialog> createState() => _DeviceTypeDialogState();
}

class _DeviceTypeDialogState extends State<_DeviceTypeDialog> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final list = kExtronDeviceTypes
        .where((t) =>
            _q.isEmpty ||
            t.title.toLowerCase().contains(_q) ||
            t.part.toLowerCase().contains(_q))
        .toList();
    return AlertDialog(
      title: const DialogTitle(Text('Add a device'), closeTooltip: 'Cancel'),
      content: SizedBox(
        width: 520,
        height: 480,
        child: Column(
          children: [
            TextField(
              key: const ValueKey('room_json_type_search'),
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Search models and part numbers',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _q = v.toLowerCase()),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final t in list)
                    ListTile(
                      dense: true,
                      title: Text(t.title),
                      subtitle: Text('${t.part}  ·  ${t.kind.name}'),
                      onTap: () => Navigator.of(context).pop(t),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

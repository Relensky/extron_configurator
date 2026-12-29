import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as path;

import '../app_logger.dart';
import '../app_state.dart';
import '../build_section.dart' show UploadBuildChoice, reportBuiltRoom;
import '../csdu_processor.dart' show processorKey;
import '../deploy_build.dart'
    show
        LocalBuildRunner,
        RoomBuildStatus,
        controlScriptRootOf,
        copyBuiltRoom,
        isControlScriptRoot,
        kLocalBuildScript,
        localBuildArgs,
        parseLocalBuild,
        runLocalBuild,
        templateRoomOf,
        templateRooms;
import '../av_device_library.dart';
import '../building_project.dart';
import '../changelog.dart';
import '../cost_estimate.dart';
import '../quote_check.dart';
import '../quote_check_view.dart'
    show readQuoteFile, readQuoteFileWithText;
import '../quote_export.dart';
import '../quote_lines.dart';
import '../quote_scanner_view.dart' show guessQuoteRfq;
import '../vendor_rfq_view.dart' show resolveVendorQuoteFile;
import '../room_sidecar.dart' show roomConfigDisplayName, roomConfigPathIn;
import '../av_flow_model.dart';
import '../av_flow_routing.dart' show autoDrawRoutingFromConfig;
import '../av_flow_view.dart' show seedAvFlowFromConfig;
import '../control_prefill.dart' show applyControlSide, planControlSide;
import '../device_start_wizard.dart' show CatalogPick, placeCatalogDevices;
import '../install_windows.dart' show InstallWindow;
import '../procurement_log.dart' show ProcurementEntry;
import '../project_budget.dart' show BudgetLine;
import '../project_estimate.dart' show MasterPartLine;
import '../responsibility_matrix.dart' show ResponsibilityItem;
import '../room_presets.dart' show RoomPreset;
import '../save_actions.dart' show buildNewRoom;

part 'agent_room_commands.dart';
part 'agent_project_commands.dart';
part 'agent_deploy_commands.dart';

/// The agent API's commands: what an agent can read and fill in, each one
/// calling the provider method the matching screen calls, so every tab,
/// undo history and unsaved-work check sees the change the same way.
///
/// No HTTP here - see agent_api_server.dart. Documented for agents in
/// documentation/AGENT_API.md; keep the two in step.

/// A refused call: a bad argument, or a state the command can't act in.
class AgentApiError implements Exception {
  final String message;
  final int status;
  const AgentApiError(this.message, {this.status = 400});
  @override
  String toString() => message;
}

/// One argument a command takes.
class AgentParam {
  final String name;

  /// string, number, integer, boolean, object, any.
  final String type;
  final bool required;
  final String description;
  const AgentParam(this.name, this.type, this.description,
      {this.required = false});

  Map<String, dynamic> toJson() => {
        'name': name,
        'type': type,
        'required': required,
        'description': description,
      };
}

typedef AgentHandler = Future<Object?> Function(
    AppStateProvider provider, AgentArgs args);

class AgentCommand {
  final String name;
  final String summary;
  final List<AgentParam> params;

  /// Changes something the person would see or save.
  final bool writes;
  final AgentHandler run;
  const AgentCommand({
    required this.name,
    required this.summary,
    required this.run,
    this.params = const [],
    this.writes = false,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'summary': summary,
        'writes': writes,
        'params': [for (final p in params) p.toJson()],
      };
}

/// Typed access to a call's arguments, with the error an agent can act on.
class AgentArgs {
  final Map<String, dynamic> raw;
  const AgentArgs(this.raw);

  bool has(String name) => raw.containsKey(name) && raw[name] != null;

  String string(String name) {
    final v = raw[name];
    if (v == null || (v is String && v.trim().isEmpty)) {
      throw AgentApiError('"$name" is required.');
    }
    if (v is! String) throw AgentApiError('"$name" must be a string.');
    return v;
  }

  String? optString(String name) {
    final v = raw[name];
    if (v == null) return null;
    if (v is! String) throw AgentApiError('"$name" must be a string.');
    return v;
  }

  double? optNumber(String name) {
    final v = raw[name];
    if (v == null) return null;
    if (v is num) return v.toDouble();
    if (v is String && double.tryParse(v) != null) return double.parse(v);
    throw AgentApiError('"$name" must be a number.');
  }

  int integer(String name) {
    final v = raw[name];
    if (v is int) return v;
    if (v is num && v == v.roundToDouble()) return v.toInt();
    if (v is String && int.tryParse(v) != null) return int.parse(v);
    throw AgentApiError('"$name" must be a whole number.');
  }

  bool? optBool(String name) {
    final v = raw[name];
    if (v == null) return null;
    if (v is bool) return v;
    throw AgentApiError('"$name" must be true or false.');
  }

  bool flag(String name) => optBool(name) ?? false;

  Map<String, dynamic> object(String name) {
    final v = raw[name];
    if (v is Map) return Map<String, dynamic>.from(v);
    throw AgentApiError('"$name" must be a JSON object.');
  }
}

/// Runs [name] with [args]. Throws [AgentApiError] for an unknown command
/// or a refused call.
Future<Object?> runAgentCommand(
  AppStateProvider provider,
  String name,
  Map<String, dynamic> args,
) async {
  final command = agentCommandsByName[name];
  if (command == null) {
    throw AgentApiError('Unknown command "$name". GET /api lists them.',
        status: 404);
  }
  return await command.run(provider, AgentArgs(args));
}

final Map<String, AgentCommand> agentCommandsByName = {
  for (final c in agentCommands) c.name: c,
};

// --- helpers ----------------------------------------------------------------

void _needRoom(AppStateProvider p) {
  if (p.roomConfig.isEmpty) {
    throw const AgentApiError('No room is open. Call room.open first.',
        status: 409);
  }
}

Map<String, dynamic> _section(AppStateProvider p, String key) {
  _needRoom(p);
  final s = p.roomConfig[key];
  if (s is! Map) {
    throw AgentApiError('The room has no "$key" section. room.sections '
        'lists them.');
  }
  return Map<String, dynamic>.from(s);
}

/// Refuses to throw away unsaved work unless the agent says it means to.
void _guardUnsaved(AppStateProvider p, AgentArgs a, {required bool room}) {
  if (a.flag('discardUnsaved')) return;
  final dirty = room
      ? (p.roomNeverSaved || p.roomHasUnsavedChanges)
      : p.projectDirty;
  if (dirty) {
    throw AgentApiError(
      room
          ? 'The open room has unsaved changes. Call room.save first, or '
              'pass "discardUnsaved": true.'
          : 'The open project has unsaved changes. Call project.save first, '
              'or pass "discardUnsaved": true.',
      status: 409,
    );
  }
}

Map<String, dynamic> _statusOf(AppStateProvider p) => {
      'app': 'Room Config Builder',
      'version': kAppVersion,
      'room': {
        'open': p.roomConfig.isNotEmpty,
        'path': p.currentConfigPath,
        'name': p.currentConfigPath.isEmpty
            ? ''
            : roomConfigDisplayName(p.currentConfigPath),
        'neverSaved': p.roomNeverSaved,
        'unsaved': p.roomConfig.isNotEmpty && p.roomHasUnsavedChanges,
      },
      'project': {
        'open': p.hasOpenProject,
        'path': p.currentProjectPath,
        'name': p.hasOpenProject ? p.projectDisplayName : '',
        'rooms': p.project.rooms.length,
        'unsaved': p.projectDirty,
      },
      'unsavedWork': p.unsavedWorkSummary,
    };

Map<String, dynamic> _costLineJson(CostLine l) => {
      'key': l.key,
      'description': l.description,
      if (l.model.isNotEmpty) 'model': l.model,
      if (l.manufacturer.isNotEmpty) 'manufacturer': l.manufacturer,
      if (l.partNumber.isNotEmpty) 'partNumber': l.partNumber,
      if (l.category.isNotEmpty) 'category': l.category,
      'qty': l.qty,
      'unitPrice': l.unitPrice,
      'total': l.total,
      'taxable': l.taxable,
      if (l.spare) 'spare': true,
      if (l.furnishedBy != null) 'furnishedBy': l.furnishedBy,
    };

/// The four lists of typed lines on a room's estimate, by API name.
const _lineLists = ['other', 'equipment', 'hardware', 'cable'];

List<CostLineItem> _listOf(RoomCostSettings c, String list) => switch (list) {
      'other' => c.items,
      'equipment' => c.extraEquipment,
      'hardware' => c.extraHardware,
      'cable' => c.extraCables,
      _ => throw AgentApiError(
          '"list" must be one of ${_lineLists.join(', ')}.'),
    };

({String list, CostLineItem item}) _findLine(AppStateProvider p, String id) {
  for (final list in _lineLists) {
    for (final item in _listOf(p.avCost, list)) {
      if (item.id == id) return (list: list, item: item);
    }
  }
  throw AgentApiError('No typed estimate line has id "$id". estimate.get '
      'lists them under "lines".');
}

Map<String, dynamic> _templateJson(AppStateProvider p, AvDeviceTemplate t) {
  final priced = t.priceForTier(p.pricingTier);
  return {
    'model': t.model,
    if (t.manufacturer.isNotEmpty) 'manufacturer': t.manufacturer,
    if (t.partNumber.isNotEmpty) 'partNumber': t.partNumber,
    if (t.category.isNotEmpty) 'category': t.category,
    'price': priced.price,
    'priceTier': p.pricingTier.name,
    if (t.rackUnits > 0) 'rackUnits': t.rackUnits,
  };
}

ProjectRoomRef _projectRoom(AppStateProvider p, String id) {
  for (final r in p.project.rooms) {
    if (r.id == id) return r;
  }
  throw AgentApiError('The project has no room with id "$id". project.get '
      'lists them.');
}

// --- the commands -----------------------------------------------------------

/// Every command, in the order GET /api lists them.
final List<AgentCommand> agentCommands = [
  ..._coreCommands,
  ..._roomBuildCommands,
  ..._projectEditCommands,
  ..._deployCommands,
];

final List<AgentCommand> _coreCommands = [
  // General.
  AgentCommand(
    name: 'status',
    summary: 'What is open: the room, the project, and any unsaved work.',
    run: (p, a) async => _statusOf(p),
  ),

  // Room configuration (config.json).
  AgentCommand(
    name: 'room.open',
    summary: 'Opens a room config file into the editor, with its drawings '
        'and estimate.',
    writes: true,
    params: const [
      AgentParam('path', 'string', 'Absolute path to the config .json.',
          required: true),
      AgentParam('discardUnsaved', 'boolean',
          'Open even though the current room has unsaved changes.'),
    ],
    run: (p, a) async {
      final file = a.string('path');
      _guardUnsaved(p, a, room: true);
      if (!File(file).existsSync()) {
        throw AgentApiError('There is no file at $file.', status: 404);
      }
      final ok = await p.openConfigAtPath(file);
      if (!ok) {
        throw AgentApiError(p.lastOpenError.isNotEmpty
            ? p.lastOpenError
            : 'Could not open $file - see the log.');
      }
      p.loadSchematicLayoutForCurrentConfig();
      p.loadAvFlowForCurrentConfig();
      p.roomConfigChanged();
      return _statusOf(p);
    },
  ),
  AgentCommand(
    name: 'room.save',
    summary: 'Saves the open room to its file (a backup is taken first), '
        'or to "path" as Save As.',
    writes: true,
    params: const [
      AgentParam('path', 'string',
          'Save As: write the room here and keep editing that file.'),
    ],
    run: (p, a) async {
      _needRoom(p);
      final to = a.optString('path') ?? '';
      if (to.isNotEmpty) {
        // Save As writes no backup, so it never lands on another room.
        if (File(to).existsSync() && !_samePath(to, p.currentConfigPath)) {
          throw AgentApiError('There is already a file at $to. Save As '
              'somewhere new, or call room.save with no path to save in '
              'place.', status: 409);
        }
        if (!await p.saveRoomConfigTo(to)) {
          throw AgentApiError(p.lastRoomSaveError.isNotEmpty
              ? p.lastRoomSaveError
              : 'Could not save to $to - see the log.');
        }
        return {'saved': p.currentConfigPath};
      }
      final result = await p.saveRoomInPlace();
      if (result.startsWith('Error') || !File(result).existsSync()) {
        throw AgentApiError(result, status: 409);
      }
      return {'saved': result};
    },
  ),
  AgentCommand(
    name: 'room.close',
    summary: 'Closes the open room.',
    writes: true,
    params: const [
      AgentParam('discardUnsaved', 'boolean',
          'Close even though it has unsaved changes.'),
    ],
    run: (p, a) async {
      _guardUnsaved(p, a, room: true);
      p.closeRoom();
      return _statusOf(p);
    },
  ),
  AgentCommand(
    name: 'room.get',
    summary: 'The open room\'s config, whole or one section.',
    params: const [
      AgentParam('section', 'string',
          'One section, such as SYSTEM_SETUP or PROJECTORDEVICE_1.'),
    ],
    run: (p, a) async {
      _needRoom(p);
      final key = a.optString('section');
      if (key == null || key.isEmpty) return p.roomConfig;
      return _section(p, key);
    },
  ),
  AgentCommand(
    name: 'room.sections',
    summary: 'Every section of the open room, with its model and module.',
    run: (p, a) async {
      _needRoom(p);
      return [
        for (final e in p.roomConfig.entries)
          if (e.value is Map)
            {
              'section': e.key,
              if (p.uiSchema.deviceTypeForSection(e.key) case final t?)
                'family': t.countKey,
              if ((e.value as Map)['model'] case final m? when '$m'.isNotEmpty)
                'model': '$m',
              if ((e.value as Map)['module'] case final m? when '$m'.isNotEmpty)
                'module': '$m',
              'keys': (e.value as Map).length,
            },
      ];
    },
  ),
  AgentCommand(
    name: 'room.families',
    summary: 'The device families (projectors, cameras, ...) with how many '
        'of each the room has and may have.',
    run: (p, a) async {
      _needRoom(p);
      final setup = p.roomConfig['SYSTEM_SETUP'];
      return [
        for (final t in p.uiSchema.deviceTypes)
          {
            'family': t.countKey,
            'label': t.label,
            'prefix': t.prefix,
            'max': t.maxCount,
            'count': int.tryParse(
                    setup is Map ? '${setup[t.countKey] ?? 0}' : '0') ??
                0,
          },
      ];
    },
  ),
  AgentCommand(
    name: 'room.setDeviceCount',
    summary: 'Sets how many devices of a family the room has, as the '
        'Wizard\'s count does. Rebuilds that family\'s blocks from defaults.',
    writes: true,
    params: const [
      AgentParam('family', 'string',
          'The family key from room.families, such as dev_projectors.',
          required: true),
      AgentParam('count', 'integer', '0 up to the family\'s max.',
          required: true),
    ],
    run: (p, a) async {
      _needRoom(p);
      final family = a.string('family');
      final count = a.integer('count');
      final spec = p.uiSchema.deviceTypes
          .where((t) => t.countKey == family)
          .firstOrNull;
      if (spec == null) {
        throw AgentApiError('Unknown family "$family". room.families '
            'lists them.');
      }
      if (count < 0 || count > spec.maxCount) {
        throw AgentApiError(
            '"count" must be 0 to ${spec.maxCount} for $family.');
      }
      if (p.roomConfig['SYSTEM_SETUP'] is! Map) {
        throw const AgentApiError('The room has no SYSTEM_SETUP section.');
      }
      p.setDeviceCount(
          family, spec.prefix, count, p.getDefaultDeviceBlock(spec.prefix));
      p.refreshConfigViews();
      return {
        'family': family,
        'count': count,
        'sections': [
          for (final k in p.roomConfig.keys)
            if (k.startsWith(spec.prefix)) k,
        ],
      };
    },
  ),
  AgentCommand(
    name: 'room.set',
    summary: 'Sets one or more values in a section, as typing in the form '
        'does. A key not in the section is added.',
    writes: true,
    params: const [
      AgentParam('section', 'string', 'The section, such as SYSTEM_SETUP.',
          required: true),
      AgentParam('property', 'string', 'One key to set (with "value").'),
      AgentParam('value', 'any', 'The value for "property".'),
      AgentParam('values', 'object',
          'Several keys at once: {"key": value, ...}.'),
    ],
    run: (p, a) async {
      final key = a.string('section');
      _section(p, key);
      final values = <String, dynamic>{
        if (a.has('values')) ...a.object('values'),
        if (a.has('property')) a.string('property'): a.raw['value'],
      };
      if (values.isEmpty) {
        throw const AgentApiError(
            'Give "property" and "value", or "values".');
      }
      for (final e in values.entries) {
        if (e.key == 'model') {
          throw const AgentApiError('Set "model" with room.applyModel, '
              'which also picks the module and its defaults.');
        }
        p.updateDeviceValue(key, e.key, e.value);
      }
      p.refreshConfigViews();
      return _section(p, key);
    },
  ),
  AgentCommand(
    name: 'room.removeKey',
    summary: 'Removes a key from a section, as the field\'s delete does.',
    writes: true,
    params: const [
      AgentParam('section', 'string', 'The section.', required: true),
      AgentParam('property', 'string', 'The key to remove.', required: true),
    ],
    run: (p, a) async {
      final key = a.string('section');
      _section(p, key);
      p.removeConfigKey(key, a.string('property'));
      p.refreshConfigViews();
      return _section(p, key);
    },
  ),
  AgentCommand(
    name: 'room.models',
    summary: 'The models offered for a device section (its Model list).',
    params: const [
      AgentParam('section', 'string', 'A device section, such as '
          'PROJECTORDEVICE_1.', required: true),
    ],
    run: (p, a) async {
      final key = a.string('section');
      _section(p, key);
      return p.availableModelsFor(key);
    },
  ),
  AgentCommand(
    name: 'room.applyModel',
    summary: 'Picks a model for a device section and writes its module and '
        'module defaults, as "Apply module defaults" does.',
    writes: true,
    params: const [
      AgentParam('section', 'string', 'The device section.', required: true),
      AgentParam('model', 'string', 'A model from room.models.',
          required: true),
    ],
    run: (p, a) async {
      final key = a.string('section');
      _section(p, key);
      final applied = p.applyModuleDefaults(key, a.string('model'));
      p.refreshConfigViews();
      return {'applied': applied, 'section': _section(p, key)};
    },
  ),
  AgentCommand(
    name: 'room.replace',
    summary: 'Replaces the whole config, as Apply in the raw JSON editor '
        'does. Prefer room.set for small changes.',
    writes: true,
    params: const [
      AgentParam('config', 'object', 'The complete config.',
          required: true),
    ],
    run: (p, a) async {
      _needRoom(p);
      final config = a.object('config');
      if (config['SYSTEM_SETUP'] is! Map) {
        throw const AgentApiError(
            'The config has no SYSTEM_SETUP section, so it was refused.');
      }
      p.updateConfigFromRawJson(jsonEncode(config));
      return {'sections': p.roomConfig.length};
    },
  ),
  AgentCommand(
    name: 'room.undo',
    summary: 'Undoes the newest room edit (config, drawing or estimate).',
    writes: true,
    run: (p, a) async {
      final label = p.undoRoom();
      if (label.isNotEmpty) p.refreshConfigViews();
      return {'undone': label};
    },
  ),
  AgentCommand(
    name: 'room.redo',
    summary: 'Puts back what room.undo took away.',
    writes: true,
    run: (p, a) async {
      final label = p.redoRoom();
      if (label.isNotEmpty) p.refreshConfigViews();
      return {'redone': label};
    },
  ),

  // The room's estimate - its bill of materials.
  AgentCommand(
    name: 'estimate.get',
    summary: 'The open room\'s estimate: every priced line and the totals, '
        'plus the typed lines you can edit.',
    run: (p, a) async {
      _needRoom(p);
      final e = p.roomCost;
      return {
        'currency': e.currency,
        'priceTier': e.tier.name,
        'equipment': [for (final l in e.equipment) _costLineJson(l)],
        'hardware': [for (final l in e.hardware) _costLineJson(l)],
        'cabling': [for (final l in e.cabling) _costLineJson(l)],
        'other': [for (final l in e.extras) _costLineJson(l)],
        'totals': {
          'equipment': e.equipmentTotal,
          'hardware': e.hardwareTotal,
          'cabling': e.cablingTotal,
          'other': e.extrasTotal,
          'labor': e.laborTotal,
          'shipping': e.shippingTotal,
          'fees': e.feeTotal,
          'subtotal': e.subtotal,
          'taxPercent': e.taxPercent,
          'tax': e.tax,
          'grandTotal': e.grandTotal,
        },
        'lines': {
          for (final list in _lineLists)
            list: [for (final i in _listOf(p.avCost, list)) i.toJson()],
        },
        'scopeOfWork': p.avCost.scopeOfWork,
        'notes': p.avCost.notes,
        'title': p.avCost.documentTitle,
        'subtitle': p.avCost.documentSubtitle,
        'taxLabel': p.avCost.taxLabel,
        'ownTaxRate': p.avCost.ownTaxRate,
        'fees': [for (final f in p.avCost.fees) f.toJson()],
        'showShipping': p.avCost.showShipping,
        'shippingTaxable': p.avCost.shippingTaxable,
        'optional': p.avCost.optionalLines.toList(),
        if (p.avCost.laborCharges.isNotEmpty)
          'laborCharges': p.avCost.laborCharges,
        if (p.avCost.lineNames.isNotEmpty) 'lineNames': p.avCost.lineNames,
      };
    },
  ),
  AgentCommand(
    name: 'estimate.addLine',
    summary: 'Adds a part to the estimate that is not on the drawing. '
        'Give "model" to price it from the catalog, or a description and '
        'unitPrice for a part typed by hand.',
    writes: true,
    params: const [
      AgentParam('list', 'string',
          'equipment, hardware, cable or other (default equipment).'),
      AgentParam('model', 'string', 'A catalog model (catalog.search).'),
      AgentParam('description', 'string', 'What it is.'),
      AgentParam('manufacturer', 'string', 'Who makes it.'),
      AgentParam('partNumber', 'string', 'What it is ordered as.'),
      AgentParam('category', 'string', 'Grouping (not for cable).'),
      AgentParam('qty', 'number', 'How many (default 1).'),
      AgentParam('unitPrice', 'number',
          'Price each; a catalog model\'s own price wins.'),
      AgentParam('taxable', 'boolean', 'Only for "other" (default true).'),
    ],
    run: (p, a) async {
      _needRoom(p);
      final list = a.optString('list') ?? 'equipment';
      final model = a.optString('model') ?? '';
      if (model.isNotEmpty &&
          p.avDeviceLibrary.templateForModel(model) == null) {
        throw AgentApiError('"$model" is not in the catalog. Use '
            'catalog.search, or leave "model" out and give a description.');
      }
      final description = a.optString('description') ?? '';
      if (model.isEmpty && description.trim().isEmpty) {
        throw const AgentApiError('Give "model" or "description".');
      }
      final manufacturer = a.optString('manufacturer') ?? '';
      final partNumber = a.optString('partNumber') ?? '';
      final category = a.optString('category') ?? '';
      final qty = a.optNumber('qty') ?? 1;
      final unitPrice = a.optNumber('unitPrice') ?? 0;
      if (qty <= 0) throw const AgentApiError('"qty" must be above 0.');
      final CostLineItem item = switch (list) {
        'equipment' => p.addAvCostExtraEquipment(
            catalogModel: model,
            manufacturer: manufacturer,
            partNumber: partNumber,
            description: description,
            category: category,
            qty: qty,
            unitPrice: unitPrice),
        'hardware' => p.addAvCostExtraHardware(
            catalogModel: model,
            manufacturer: manufacturer,
            partNumber: partNumber,
            description: description,
            category: category,
            qty: qty,
            unitPrice: unitPrice),
        'cable' => p.addAvCostExtraCable(
            catalogModel: model,
            manufacturer: manufacturer,
            partNumber: partNumber,
            description: description,
            qty: qty,
            unitPrice: unitPrice),
        'other' => p.addAvCostItem(
            catalogModel: model,
            manufacturer: manufacturer,
            partNumber: partNumber,
            description: description,
            category: category,
            qty: qty,
            unitPrice: unitPrice,
            taxable: a.optBool('taxable') ?? true),
        _ => throw AgentApiError(
            '"list" must be one of ${_lineLists.join(', ')}.'),
      };
      return {'list': list, 'line': item.toJson()};
    },
  ),
  AgentCommand(
    name: 'estimate.updateLine',
    summary: 'Changes a typed estimate line. Fields left out are kept.',
    writes: true,
    params: const [
      AgentParam('id', 'string', 'The line\'s id (estimate.get "lines").',
          required: true),
      AgentParam('description', 'string', ''),
      AgentParam('manufacturer', 'string', ''),
      AgentParam('partNumber', 'string', ''),
      AgentParam('category', 'string', ''),
      AgentParam('qty', 'number', ''),
      AgentParam('unitPrice', 'number', ''),
      AgentParam('taxable', 'boolean', ''),
      AgentParam('spare', 'boolean', 'Bought for the shelf, not the room.'),
    ],
    run: (p, a) async {
      _needRoom(p);
      final found = _findLine(p, a.string('id'));
      final qty = a.optNumber('qty');
      if (qty != null && qty <= 0) {
        throw const AgentApiError('"qty" must be above 0.');
      }
      final next = found.item.copyWith(
        description: a.optString('description'),
        manufacturer: a.optString('manufacturer'),
        partNumber: a.optString('partNumber'),
        category: a.optString('category'),
        qty: qty,
        unitPrice: a.optNumber('unitPrice'),
        taxable: a.optBool('taxable'),
        spare: a.optBool('spare'),
      );
      switch (found.list) {
        case 'equipment':
          p.updateAvCostExtraEquipment(next);
        case 'hardware':
          p.updateAvCostExtraHardware(next);
        case 'cable':
          p.updateAvCostExtraCable(next);
        default:
          p.updateAvCostItem(next);
      }
      return {'list': found.list, 'line': _findLine(p, next.id).item.toJson()};
    },
  ),
  AgentCommand(
    name: 'estimate.removeLine',
    summary: 'Removes a typed estimate line.',
    writes: true,
    params: const [
      AgentParam('id', 'string', 'The line\'s id.', required: true),
    ],
    run: (p, a) async {
      _needRoom(p);
      final found = _findLine(p, a.string('id'));
      switch (found.list) {
        case 'equipment':
          p.removeAvCostExtraEquipment(found.item.id);
        case 'hardware':
          p.removeAvCostExtraHardware(found.item.id);
        case 'cable':
          p.removeAvCostExtraCable(found.item.id);
        default:
          p.removeAvCostItem(found.item.id);
      }
      return {'removed': found.item.id};
    },
  ),
  AgentCommand(
    name: 'estimate.setPrice',
    summary: 'Sets this room\'s price for any estimate line (by its "key"), '
        'or clears it back to the catalog price with null.',
    writes: true,
    params: const [
      AgentParam('key', 'string', 'The line key from estimate.get.',
          required: true),
      AgentParam('price', 'number', 'Price each, or null to clear.'),
    ],
    run: (p, a) async {
      _needRoom(p);
      final price = a.optNumber('price');
      if (price != null && price < 0) {
        throw const AgentApiError('"price" can\'t be negative.');
      }
      p.setAvCostPrice(a.string('key'), price);
      return {'key': a.string('key'), 'price': price};
    },
  ),
  AgentCommand(
    name: 'estimate.setText',
    summary: 'Fills in the estimate\'s words: scope of work, notes, title '
        'and subtitle. Fields left out are kept.',
    writes: true,
    params: const [
      AgentParam('scopeOfWork', 'string', ''),
      AgentParam('notes', 'string', ''),
      AgentParam('title', 'string', 'Blank goes back to the default.'),
      AgentParam('subtitle', 'string', 'Blank goes back to the room name.'),
    ],
    run: (p, a) async {
      _needRoom(p);
      if (a.optString('scopeOfWork') case final s?) {
        p.setAvCostScopeOfWork(s);
      }
      if (a.optString('notes') case final s?) p.setAvCostNotes(s);
      if (a.optString('title') case final s?) p.setAvCostDocumentTitle(s);
      if (a.optString('subtitle') case final s?) {
        p.setAvCostDocumentSubtitle(s);
      }
      return {
        'scopeOfWork': p.avCost.scopeOfWork,
        'notes': p.avCost.notes,
        'title': p.avCost.documentTitle,
        'subtitle': p.avCost.documentSubtitle,
      };
    },
  ),

  // The equipment catalog - read only.
  AgentCommand(
    name: 'catalog.search',
    summary: 'Searches the equipment catalog, priced at this PC\'s tier.',
    params: const [
      AgentParam('query', 'string', 'Words to match: maker, model, part '
          'number, category.', required: true),
      AgentParam('limit', 'integer', 'Most results (default 25, max 200).'),
    ],
    run: (p, a) async {
      final limit = a.has('limit') ? a.integer('limit').clamp(1, 200) : 25;
      return [
        for (final t in searchCatalog(
            p.avDeviceLibrary.active, a.string('query'),
            limit: limit))
          _templateJson(p, t),
      ];
    },
  ),
  AgentCommand(
    name: 'catalog.get',
    summary: 'One catalog entry, whole.',
    params: const [
      AgentParam('model', 'string', 'The model.', required: true),
    ],
    run: (p, a) async {
      final t = p.avDeviceLibrary.templateForModel(a.string('model'));
      if (t == null) {
        throw AgentApiError('"${a.string('model')}" is not in the catalog.',
            status: 404);
      }
      return {...t.toJson(), ..._templateJson(p, t)};
    },
  ),

  // Quotes.
  AgentCommand(
    name: 'quote.list',
    summary: 'The packages out to quote and each vendor\'s answer: price, '
        'attached file, and whether it has been read.',
    run: (p, a) async {
      _needProject(p);
      return {
        'packages': [
          for (final r in p.project.rfqs)
            {
              'id': r.id,
              'name': r.name,
              'stage': r.stage.name,
              'bids': [
                for (final b in r.bids)
                  {
                    'vendorId': b.vendorId,
                    'vendor': p.project.vendorById(b.vendorId)?.name ?? '',
                    'quotedOn': b.quotedOn?.toIso8601String(),
                    'amount': b.amount,
                    'reference': b.reference,
                    'file': b.filePath,
                    'declined': b.declined,
                    'read': b.reading != null,
                    if (b.reading != null) 'balances': b.reading!.balances,
                  },
              ],
            },
        ],
      };
    },
  ),
  AgentCommand(
    name: 'quote.read',
    summary: 'Reads a vendor\'s quote PDF line by line and stores it on the '
        'bid. Text reading, no AI, unless "ai" is true.',
    writes: true,
    params: const [
      AgentParam('rfq', 'string', 'Package id or name.', required: true),
      AgentParam('vendor', 'string', 'Vendor id or name.', required: true),
      AgentParam('file', 'string',
          'Absolute path to the PDF. Default: the file already attached. A '
          'new file also records the quote (today, its total, its number).'),
      AgentParam('ai', 'boolean',
          'Read with Azure OpenAI instead. Sends the PDF to Azure.'),
    ],
    run: (p, a) async {
      final (rfq, bid) = _bidOf(p, a);
      final given = a.optString('file')?.trim() ?? '';
      final abs = given.isNotEmpty
          ? given
          : resolveVendorQuoteFile(p, bid.filePath);
      if (abs.isEmpty) {
        throw const AgentApiError(
            'No file given and none attached to this bid.');
      }
      if (!File(abs).existsSync()) {
        throw AgentApiError('There is no file at $abs.', status: 404);
      }
      final QuoteReading reading;
      try {
        reading = await readQuoteFile(abs, ai: a.flag('ai'));
      } catch (e) {
        throw AgentApiError('Could not read it: $e', status: 422);
      }
      if (given.isNotEmpty || bid.quotedOn == null) {
        p.setBidQuote(
          rfq.id,
          bid.vendorId,
          quotedOn: bid.quotedOn ?? DateTime.now(),
          amount: bid.amount > 0
              ? bid.amount
              : (reading.total ?? reading.subtotal ?? 0),
          reference: bid.reference.isNotEmpty
              ? bid.reference
              : reading.quoteNumber,
          filePath: given.isNotEmpty ? given : bid.filePath,
          expectedOn: bid.expectedOn,
          notes: bid.notes,
        );
      }
      p.setBidReading(rfq.id, bid.vendorId, reading);
      final stored = p.project.rfqById(rfq.id)!.bidFor(bid.vendorId)!;
      return {
        'reading': stored.reading!.toJson(),
        'balances': reading.balances,
        'check': _quoteCheckJson(p, rfq, stored),
      };
    },
  ),
  AgentCommand(
    name: 'quote.scan',
    summary: 'Reads a quote PDF into lines and totals without storing '
        'anything. No project needed. "format" also returns it as csv, tsv '
        'or text.',
    params: const [
      AgentParam('file', 'string', 'Absolute path to the PDF.',
          required: true),
      AgentParam('ai', 'boolean',
          'Read with Azure OpenAI instead. Sends the PDF to Azure.'),
      AgentParam('format', 'string', 'csv, tsv or text.'),
    ],
    run: (p, a) async {
      final file = a.string('file').trim();
      if (!File(file).existsSync()) {
        throw AgentApiError('There is no file at $file.', status: 404);
      }
      final QuoteReading reading;
      try {
        reading = await readQuoteFile(file, ai: a.flag('ai'));
      } catch (e) {
        throw AgentApiError('Could not read it: $e', status: 422);
      }
      final format = (a.optString('format') ?? '').trim().toLowerCase();
      return {
        'reading': reading.toJson(),
        'balances': reading.balances,
        'linesTotal': reading.linesTotal,
        if (format == 'csv') 'csv': quoteLinesCsv(reading),
        if (format == 'tsv') 'tsv': quoteLinesTsv(reading),
        if (format == 'text')
          'text': quoteReadingText(reading, currency: p.currencySymbol),
      };
    },
  ),
  AgentCommand(
    name: 'quote.add',
    summary: 'Adds a quote PDF to the project in one step: reads it, puts it '
        'on the package and vendor given (or guessed), inviting or making '
        'the vendor if need be, and returns the check.',
    writes: true,
    params: const [
      AgentParam('file', 'string', 'Absolute path to the PDF.',
          required: true),
      AgentParam('rfq', 'string',
          'Package id or name. Default: the one the quote matches best.'),
      AgentParam('vendor', 'string',
          'Vendor id or name. Default: guessed from the file name and '
          'letterhead. A name not on the job makes a new vendor.'),
      AgentParam('ai', 'boolean',
          'Read with Azure OpenAI instead. Sends the PDF to Azure.'),
    ],
    run: (p, a) async {
      _needProject(p);
      final file = a.string('file').trim();
      if (!File(file).existsSync()) {
        throw AgentApiError('There is no file at $file.', status: 404);
      }
      final QuoteReading reading;
      final String text;
      try {
        (reading, text) = await readQuoteFileWithText(file, ai: a.flag('ai'));
      } catch (e) {
        throw AgentApiError('Could not read it: $e', status: 422);
      }
      final wantVendor = a.optString('vendor')?.trim() ?? '';
      var vendorId = '';
      var newName = '';
      if (wantVendor.isNotEmpty) {
        final w = wantVendor.toLowerCase();
        for (final v in p.project.vendors) {
          if (v.id.toLowerCase() == w || v.name.toLowerCase() == w) {
            vendorId = v.id;
          }
        }
        if (vendorId.isEmpty) newName = wantVendor;
      } else {
        vendorId = guessQuoteVendor(
              fileName: file.split(RegExp(r'[\\/]')).last,
              text: text,
              vendors: p.project.vendors,
            ) ??
            '';
        if (vendorId.isEmpty) {
          throw const AgentApiError(
              'Could not tell which vendor this is from. Give "vendor".',
              status: 422);
        }
      }
      final wantRfq = a.optString('rfq')?.trim() ?? '';
      final rfq = wantRfq.isNotEmpty
          ? _rfqOf(p, wantRfq)
          : p.project.rfqById(
                  guessQuoteRfq(p, reading, vendorId: vendorId) ?? '') ??
              (throw const AgentApiError(
                  'Could not tell which package this answers. Give "rfq".',
                  status: 422));
      final id = p.addQuoteToRfq(
        rfq.id,
        vendorId: vendorId,
        newVendorName: newName,
        filePath: file,
        reading: reading,
      );
      if (id.isEmpty) {
        throw const AgentApiError('The quote could not be added.');
      }
      final bid = p.project.rfqById(rfq.id)!.bidFor(id)!;
      return {
        'rfq': rfq.id,
        'package': rfq.name,
        'vendorId': id,
        'vendor': p.project.vendorById(id)?.name ?? '',
        'amount': bid.amount,
        'balances': reading.balances,
        'check': _quoteCheckJson(p, rfq, bid),
      };
    },
  ),
  AgentCommand(
    name: 'quote.check',
    summary: 'Checks a read quote against its package: missing, short and '
        'extra parts, prices against the estimate, and the quote\'s math.',
    params: const [
      AgentParam('rfq', 'string', 'Package id or name.', required: true),
      AgentParam('vendor', 'string', 'Vendor id or name.', required: true),
    ],
    run: (p, a) async {
      final (rfq, bid) = _bidOf(p, a);
      if (bid.reading == null) {
        throw const AgentApiError(
            'This quote has not been read. Call quote.read first.',
            status: 409);
      }
      return _quoteCheckJson(p, rfq, bid);
    },
  ),
  AgentCommand(
    name: 'quote.compare',
    summary: 'Ranks the priced quotes on a package, best first. Read quotes '
        'rank like for like; typed ones on their total.',
    params: const [
      AgentParam('rfq', 'string', 'Package id or name.', required: true),
    ],
    run: (p, a) async {
      final rfq = _rfqOf(p, a.string('rfq'));
      final parts = _partsOf(p, rfq);
      final ranked = rankBids(rfq, parts);
      return {
        'package': rfq.name,
        'estimate': parts.fold(0.0, (x, c) => x + c.qty * c.unitPrice),
        'bids': [
          for (final s in ranked)
            {
              'vendorId': s.bid.vendorId,
              'vendor': p.project.vendorById(s.bid.vendorId)?.name ?? '',
              'figure': s.figure,
              'likeForLike': s.likeForLike,
              'typedTotal': s.bid.amount,
              if (s.check != null) ...{
                'missing': s.check!.missing.length,
                'missingAtEstimate': s.check!.missingAtEstimate,
                'clean': s.check!.clean,
              },
            },
        ],
      };
    },
  ),
  AgentCommand(
    name: 'quote.match',
    summary: 'Ties one line of a read quote to a package part by hand.',
    writes: true,
    params: const [
      AgentParam('rfq', 'string', 'Package id or name.', required: true),
      AgentParam('vendor', 'string', 'Vendor id or name.', required: true),
      AgentParam('line', 'integer', 'The line\'s index in the reading, from 0.',
          required: true),
      AgentParam('part', 'string',
          'The part key from quote.check, "-" for not on the job, or "" to '
          'match automatically again.',
          required: true),
    ],
    run: (p, a) async {
      final (rfq, bid) = _bidOf(p, a);
      final reading = bid.reading;
      if (reading == null) {
        throw const AgentApiError('This quote has not been read.',
            status: 409);
      }
      final i = a.integer('line');
      if (i < 0 || i >= reading.lines.length) {
        throw AgentApiError('There is no line $i.', status: 404);
      }
      final part = a.raw['part']?.toString() ?? '';
      final parts = _partsOf(p, rfq);
      if (part.isNotEmpty && part != '-' && !parts.any((c) => c.key == part)) {
        throw AgentApiError('No part "$part" on ${rfq.name}.', status: 404);
      }
      p.setQuotedLineMatch(rfq.id, bid.vendorId, i, part);
      return _quoteCheckJson(
          p, rfq, p.project.rfqById(rfq.id)!.bidFor(bid.vendorId)!);
    },
  ),

  // The project (building job).
  AgentCommand(
    name: 'project.get',
    summary: 'The open project, as its file holds it.',
    run: (p, a) async => {
      'path': p.currentProjectPath,
      'unsaved': p.projectDirty,
      'project': p.project.toJson(),
    },
  ),
  AgentCommand(
    name: 'project.new',
    summary: 'Starts a new project. It has no file until project.save is '
        'given a path.',
    writes: true,
    params: const [
      AgentParam('name', 'string', 'The job\'s name.'),
      AgentParam('building', 'string', 'The building.'),
      AgentParam('discardUnsaved', 'boolean',
          'Start even though the open project has unsaved changes.'),
    ],
    run: (p, a) async {
      _guardUnsaved(p, a, room: false);
      p.newProject(
          name: a.optString('name') ?? '',
          building: a.optString('building') ?? '');
      return _statusOf(p);
    },
  ),
  AgentCommand(
    name: 'project.open',
    summary: 'Opens a project file.',
    writes: true,
    params: const [
      AgentParam('path', 'string', 'Absolute path to the project .json.',
          required: true),
      AgentParam('discardUnsaved', 'boolean',
          'Open even though the open project has unsaved changes.'),
    ],
    run: (p, a) async {
      final file = a.string('path');
      _guardUnsaved(p, a, room: false);
      if (!File(file).existsSync()) {
        throw AgentApiError('There is no file at $file.', status: 404);
      }
      final error = await p.openProject(file);
      if (error.isNotEmpty) throw AgentApiError(error);
      return _statusOf(p);
    },
  ),
  AgentCommand(
    name: 'project.save',
    summary: 'Saves the project to its file, or to "path".',
    writes: true,
    params: const [
      AgentParam('path', 'string',
          'Save As; needed the first time a new project is saved.'),
    ],
    run: (p, a) async {
      if (!p.hasOpenProject) {
        throw const AgentApiError('No project is open.', status: 409);
      }
      var to = a.optString('path') ?? '';
      if (to.isNotEmpty && !to.toLowerCase().endsWith('.json')) to += '.json';
      final error = await p.saveProject(to: to);
      if (error.isNotEmpty) throw AgentApiError(error, status: 409);
      return {'saved': p.currentProjectPath};
    },
  ),
  AgentCommand(
    name: 'project.set',
    summary: 'Fills in the job details, dates, budget and job-wide '
        'switches. Fields left out are kept; null clears a date or rate.',
    writes: true,
    params: const [
      AgentParam('name', 'string', ''),
      AgentParam('building', 'string', 'One or more, comma separated.'),
      AgentParam('projectNumber', 'string', ''),
      AgentParam('stakeholder', 'string', ''),
      AgentParam('notes', 'string', ''),
      AgentParam('currency', 'string', 'Symbol, such as \$.'),
      AgentParam('buildDate', 'string', 'YYYY-MM-DD the job is built.'),
      AgentParam('deadline', 'string',
          'YYYY-MM-DD everything has to be delivered by.'),
      AgentParam('taxPercent', 'number',
          'The job\'s tax rate; null goes back to the app default.'),
      AgentParam('budget', 'number', 'What the job has to spend.'),
      AgentParam('budgetLocked', 'boolean',
          'Locked, the budget is the fixed maximum and can\'t be changed.'),
      AgentParam('spareCoverTarget', 'number',
          'Share of what is installed to hold spare, 0 to 1 (0.1 = 10%).'),
      AgentParam('includeLaborCharges', 'boolean',
          'The total counts the rooms\' labor charges.'),
      AgentParam('includeOptional', 'boolean',
          'The total counts the rooms\' optional upgrades.'),
      AgentParam('noSpares', 'boolean', 'The job buys no spares.'),
    ],
    run: (p, a) async {
      _needProject(p);
      final buildDate = _optDate(a, 'buildDate');
      final deadline = _optDate(a, 'deadline');
      final tax = a.optNumber('taxPercent');
      final budget = a.optNumber('budget');
      final cover = a.optNumber('spareCoverTarget');
      if (tax != null && tax < 0) {
        throw const AgentApiError('"taxPercent" can\'t be negative.');
      }
      if (budget != null && budget < 0) {
        throw const AgentApiError('"budget" can\'t be negative.');
      }
      if (cover != null && (cover < 0 || cover > 1)) {
        throw const AgentApiError(
            '"spareCoverTarget" is a fraction from 0 to 1 (0.1 = 10%).');
      }
      final lock = a.optBool('budgetLocked');
      if (budget != null &&
          p.project.budgetLocked &&
          lock != false &&
          (budget - p.project.budget).abs() > 1e-9) {
        throw const AgentApiError('The budget is locked. Pass '
            '"budgetLocked": false with it only if the person said to change '
            'the fixed maximum.', status: 409);
      }
      p.setProjectField(
        name: a.optString('name'),
        building: a.optString('building'),
        projectNumber: a.optString('projectNumber'),
        stakeholder: a.optString('stakeholder'),
        notes: a.optString('notes'),
        currency: a.optString('currency'),
      );
      if (buildDate.given) p.setProjectBuildDate(buildDate.value);
      if (deadline.given) p.setProjectDeadline(deadline.value);
      if (a.raw.containsKey('taxPercent')) p.setProjectTaxPercent(tax);
      if (lock == false) p.setProjectBudgetLocked(false);
      if (budget != null) p.setProjectBudget(budget);
      if (lock == true) p.setProjectBudgetLocked(true);
      if (cover != null) p.setSpareCoverTarget(cover);
      if (a.optBool('includeLaborCharges') case final v?) {
        p.setProjectIncludeLaborCharges(v);
      }
      if (a.optBool('includeOptional') case final v?) {
        p.setProjectIncludeOptional(v);
      }
      if (a.optBool('noSpares') case final v?) p.setProjectNoSpares(v);
      return _projectDetails(p);
    },
  ),
  AgentCommand(
    name: 'project.addRoom',
    summary: 'Adds a room config file to the project.',
    writes: true,
    params: const [
      AgentParam('path', 'string', 'Absolute path to the room config.',
          required: true),
      AgentParam('label', 'string', 'What the room is called on the job.'),
    ],
    run: (p, a) async {
      if (!p.hasOpenProject) {
        throw const AgentApiError('No project is open.', status: 409);
      }
      final error =
          p.addRoomToProject(a.string('path'), label: a.optString('label') ?? '');
      if (error.isNotEmpty) throw AgentApiError(error);
      final added = p.project.rooms.last;
      return {'id': added.id, 'configPath': added.configPath};
    },
  ),
  AgentCommand(
    name: 'project.updateRoom',
    summary: 'Changes a project room\'s label, notes, or whether it counts.',
    writes: true,
    params: const [
      AgentParam('id', 'string', 'The room id from project.get.',
          required: true),
      AgentParam('label', 'string', ''),
      AgentParam('notes', 'string', ''),
      AgentParam('included', 'boolean', 'Counted in the job total.'),
    ],
    run: (p, a) async {
      final id = a.string('id');
      _projectRoom(p, id);
      p.updateProjectRoom(id,
          label: a.optString('label'),
          notes: a.optString('notes'),
          included: a.optBool('included'));
      final r = _projectRoom(p, id);
      return {
        'id': r.id,
        'label': r.label,
        'notes': r.notes,
        'included': r.included,
      };
    },
  ),
  AgentCommand(
    name: 'project.removeRoom',
    summary: 'Takes a room off the project. Its file is not touched.',
    writes: true,
    params: const [
      AgentParam('id', 'string', 'The room id.', required: true),
    ],
    run: (p, a) async {
      final id = a.string('id');
      _projectRoom(p, id);
      p.removeRoomFromProject(id);
      return {'removed': id};
    },
  ),
  AgentCommand(
    name: 'project.openRoom',
    summary: 'Opens one of the project\'s rooms into the editor.',
    writes: true,
    params: const [
      AgentParam('id', 'string', 'The room id.', required: true),
      AgentParam('discardUnsaved', 'boolean',
          'Open even though the current room has unsaved changes.'),
    ],
    run: (p, a) async {
      final ref = _projectRoom(p, a.string('id'));
      _guardUnsaved(p, a, room: true);
      final error = await p.openProjectRoomRef(ref);
      if (error.isNotEmpty) throw AgentApiError(error);
      return _statusOf(p);
    },
  ),
  AgentCommand(
    name: 'project.undo',
    summary: 'Undoes the newest project edit.',
    writes: true,
    run: (p, a) async => {'undone': p.undoProject()},
  ),
  AgentCommand(
    name: 'project.redo',
    summary: 'Puts back what project.undo took away.',
    writes: true,
    run: (p, a) async => {'redone': p.redoProject()},
  ),
];

void _needProject(AppStateProvider p) {
  if (!p.hasOpenProject) {
    throw const AgentApiError('No project is open.', status: 409);
  }
}

bool _samePath(String a, String b) =>
    a.replaceAll('/', '\\').toLowerCase() ==
    b.replaceAll('/', '\\').toLowerCase();

/// A date argument: [given] when the key was sent at all, so null clears.
({bool given, DateTime? value}) _optDate(AgentArgs a, String name) {
  if (!a.raw.containsKey(name)) return (given: false, value: null);
  final v = a.raw[name];
  if (v == null || (v is String && v.trim().isEmpty)) {
    return (given: true, value: null);
  }
  final d = v is String ? DateTime.tryParse(v.trim()) : null;
  if (d == null) {
    throw AgentApiError('"$name" must be a date, YYYY-MM-DD, or null.');
  }
  return (given: true, value: d);
}

Map<String, dynamic> _projectDetails(AppStateProvider p) {
  final j = p.project;
  return {
    'name': j.name,
    'building': j.building,
    'projectNumber': j.projectNumber,
    'stakeholder': j.stakeholder,
    'notes': j.notes,
    'currency': j.currency,
    'buildDate': j.buildDate == null ? null : formatIsoDate(j.buildDate!),
    'deadline': j.deliveryDeadline == null
        ? null
        : formatIsoDate(j.deliveryDeadline!),
    'taxPercent': j.taxPercent,
    'budget': j.budget,
    'budgetLocked': j.budgetLocked,
    'spareCoverTarget': j.spareCoverTarget,
    'includeLaborCharges': j.includeLaborCharges,
    'includeOptional': j.includeOptional,
    'noSpares': j.noSpares,
  };
}

/// A vendor on the job, by id or name.
ProjectVendor _vendorOf(AppStateProvider p, String idOrName) {
  _needProject(p);
  final want = idOrName.trim().toLowerCase();
  for (final v in p.project.vendors) {
    if (v.id.toLowerCase() == want || v.name.toLowerCase() == want) return v;
  }
  throw AgentApiError('No vendor "$idOrName" on this project. project.list '
      'with "collection": "vendors" lists them.', status: 404);
}

ProjectRfq _rfqOf(AppStateProvider p, String idOrName) {
  _needProject(p);
  final want = idOrName.trim().toLowerCase();
  for (final r in p.project.rfqs) {
    if (r.id.toLowerCase() == want || r.name.toLowerCase() == want) return r;
  }
  throw AgentApiError('No package "$idOrName" on this project.', status: 404);
}

(ProjectRfq, RfqBid) _bidOf(AppStateProvider p, AgentArgs a) {
  final rfq = _rfqOf(p, a.string('rfq'));
  final want = a.string('vendor').trim().toLowerCase();
  for (final b in rfq.bids) {
    final name = p.project.vendorById(b.vendorId)?.name.toLowerCase() ?? '';
    if (b.vendorId.toLowerCase() == want || name == want) return (rfq, b);
  }
  throw AgentApiError('"${a.string('vendor')}" is not on ${rfq.name}.',
      status: 404);
}

List<CheckPart> _partsOf(AppStateProvider p, ProjectRfq rfq) =>
    partsForPackage(
      project: p.project,
      rfq: rfq,
      package: p.priceProject().packageFor(rfq.id),
      library: p.avDeviceLibrary,
      tier: p.pricingTier,
    );

Map<String, dynamic> _quoteCheckJson(
    AppStateProvider p, ProjectRfq rfq, RfqBid bid) {
  final check = checkQuote(bid.reading!, _partsOf(p, rfq));
  final currency = p.project.currency;
  return {
    ...check.toJson(),
    'clean': check.clean,
    'issues': check.issues((v) => formatMoney(v, currency)),
  };
}

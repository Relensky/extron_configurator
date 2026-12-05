/// A room's Extron project JSON - the file CSDU deploys (`<Room>.json` in the
/// room's code folder) - and its data file (`RoomConfig.json`), which holds
/// the addresses the project refers to as `/<alias>/address/<type>`.
///
/// Read and written as plain maps, so keys this does not know survive a save.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'csdu_processor.dart';
import 'extron_device_types.dart';

/// What a device in a project is to the program.
enum ExtronDeviceKind { processor, panel, ebus, spdevice, adapter, other }

/// One device type the ControlScript extension knows: its title, part
/// number, and what its project entry carries.
class ExtronDeviceType {
  final String title;
  final String part;
  final ExtronDeviceKind kind;

  /// The network interfaces a new entry starts with, and their addresses.
  final List<String> interfaceTypes;
  final List<String> addresses;
  final bool hostNetwork;
  final bool webId;
  const ExtronDeviceType(
    this.title,
    this.part,
    this.kind,
    this.interfaceTypes,
    this.addresses, {
    this.hostNetwork = false,
    this.webId = false,
  });
}

/// The type with [part] (exact, else ignoring a trailing letter such as the
/// C of a LinkLicense part).
ExtronDeviceType? deviceTypeForPart(String part) {
  final p = part.trim().toUpperCase();
  if (p.isEmpty) return null;
  for (final t in kExtronDeviceTypes) {
    if (t.part.toUpperCase() == p) return t;
  }
  final bare = p.replaceFirst(RegExp(r'[A-Z]$'), '');
  for (final t in kExtronDeviceTypes) {
    if (t.part.toUpperCase() == bare) return t;
  }
  return null;
}

/// Where one room's project files are.
class RoomProjectFiles {
  /// The room's code folder: `rooms/<Room>/code`, or a project's root.
  final String codeDir;
  final String room;

  /// The project JSON, which may not exist yet.
  final String projectFile;
  const RoomProjectFiles(this.codeDir, this.room, this.projectFile);

  bool get exists => File(projectFile).existsSync();

  /// The template root above `rooms/<Room>/code`, if this is in one.
  String? get templateRoot {
    final roomsDir = path.dirname(path.dirname(codeDir));
    return path.basename(path.dirname(codeDir)) == room &&
            path.basename(roomsDir) == 'rooms'
        ? path.dirname(roomsDir)
        : null;
  }

  /// The data file the project names (default RoomConfig.json).
  String dataFile(RoomProject? p) => path.join(
        codeDir,
        (p?.system('data_file_path') ?? '').isEmpty
            ? 'RoomConfig.json'
            : p!.system('data_file_path'),
      );
}

/// The project files for the room whose config is [configPath]
/// (`<code>/upload_to_root/config.json`); null if it is not in a code folder.
RoomProjectFiles? roomProjectFilesFor(String configPath) {
  if (configPath.isEmpty) return null;
  final up = path.dirname(configPath);
  if (path.basename(up).toLowerCase() != 'upload_to_root') return null;
  final code = path.dirname(up);
  final room = path.basename(code).toLowerCase() == 'code'
      ? path.basename(path.dirname(code))
      : path.basename(code);
  final named = path.join(code, '$room.json');
  if (File(named).existsSync()) return RoomProjectFiles(code, room, named);
  // A project whose JSON is named otherwise (FAEC.json in its own repo).
  try {
    for (final f in Directory(code).listSync().whereType<File>()) {
      if (!f.path.toLowerCase().endsWith('.json')) continue;
      final d = _readJson(f.path);
      if (d is Map && d['system'] is Map && d['devices'] is List) {
        return RoomProjectFiles(code, room, f.path);
      }
    }
  } catch (_) {}
  return RoomProjectFiles(code, room, named);
}

Object? _readJson(String file) {
  try {
    var t = File(file).readAsStringSync();
    if (t.startsWith('﻿')) t = t.substring(1);
    return jsonDecode(t);
  } catch (_) {
    return null;
  }
}

/// `/<alias>/address/<type>`: an address kept in the data file.
String addressRef(String alias, String type) => '/$alias/address/$type';

final _ref = RegExp(r'^/([^/]+)/address/([^/]+)$');

/// An alias the program and CSDU accept: letters, digits, - and _.
bool validAlias(String a) => RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(a);

class RoomProject {
  final Map<String, dynamic> doc;

  /// RoomConfig.json: alias -> {"address": {type: value}}.
  final Map<String, dynamic> data;
  RoomProject(this.doc, this.data);

  static RoomProject? load(RoomProjectFiles files) {
    final d = _readJson(files.projectFile);
    if (d is! Map) return null;
    final p = RoomProject(Map<String, dynamic>.from(d), {});
    final data = _readJson(files.dataFile(p));
    if (data is Map) p.data.addAll(Map<String, dynamic>.from(data));
    return p;
  }

  Map<String, dynamic> get _system =>
      (doc['system'] ??= <String, dynamic>{}) as Map<String, dynamic>;

  String system(String key) => '${_system[key] ?? ''}';

  void setSystem(String key, String value) => _system[key] = value;

  String get author => '${(_system['author'] as Map?)?['name'] ?? ''}';
  String get email => '${(_system['author'] as Map?)?['email'] ?? ''}';

  void setAuthor({String? name, String? email}) {
    final a = (_system['author'] ??= <String, dynamic>{}) as Map;
    if (name != null) a['name'] = name;
    if (email != null) a['email'] = email;
  }

  List<Map<String, dynamic>> get devices {
    final list = (doc['devices'] ??= <dynamic>[]) as List;
    for (var i = 0; i < list.length; i++) {
      if (list[i] is! Map<String, dynamic> && list[i] is Map) {
        list[i] = Map<String, dynamic>.from(list[i] as Map);
      }
    }
    return list.whereType<Map<String, dynamic>>().toList();
  }

  static String alias(Map<String, dynamic> d) => '${d['alias'] ?? ''}';

  static ExtronDeviceKind kindOf(Map<String, dynamic> d) {
    if (d['ui'] is Map) return ExtronDeviceKind.panel;
    if (d.containsKey('ebus_id')) return ExtronDeviceKind.ebus;
    return deviceTypeForPart('${d['part_number'] ?? ''}')?.kind ??
        ExtronDeviceKind.other;
  }

  /// [d]'s network interfaces, created if [create].
  static List<Map<String, dynamic>> interfaces(Map<String, dynamic> d,
      {bool create = false}) {
    final net = d['network'];
    if (net is! Map) {
      if (!create) return const [];
      d['network'] = <String, dynamic>{'interfaces': <dynamic>[]};
    }
    final n = d['network'] as Map;
    final list = (n['interfaces'] ??= <dynamic>[]) as List;
    for (var i = 0; i < list.length; i++) {
      if (list[i] is! Map<String, dynamic> && list[i] is Map) {
        list[i] = Map<String, dynamic>.from(list[i] as Map);
      }
    }
    return list.whereType<Map<String, dynamic>>().toList();
  }

  /// The address interface [i] reaches: a data-file reference followed, or
  /// the literal address.
  String addressOf(Map<String, dynamic> iface) {
    final a = '${iface['address'] ?? ''}';
    final m = _ref.firstMatch(a);
    if (m == null) return a;
    return '${((data[m.group(1)] as Map?)?['address'] as Map?)?[m.group(2)] ?? ''}';
  }

  bool isRef(Map<String, dynamic> iface) =>
      _ref.hasMatch('${iface['address'] ?? ''}');

  /// Sets what [iface] reaches: into the data file when it refers there.
  void setAddress(Map<String, dynamic> iface, String value) {
    final m = _ref.firstMatch('${iface['address'] ?? ''}');
    if (m == null) {
      iface['address'] = value;
      return;
    }
    final entry = (data[m.group(1)!] ??= <String, dynamic>{}) as Map;
    final addr = (entry['address'] ??= <String, dynamic>{}) as Map;
    addr[m.group(2)!] = value;
  }

  /// Keeps [iface]'s address in the data file ([keep]) or in the project.
  void keepInData(Map<String, dynamic> dev, Map<String, dynamic> iface,
      bool keep) {
    final value = addressOf(iface);
    if (keep == isRef(iface)) return;
    if (keep) {
      iface['address'] = addressRef(alias(dev), '${iface['type'] ?? 'LAN'}');
      setAddress(iface, value);
    } else {
      final m = _ref.firstMatch('${iface['address']}')!;
      ((data[m.group(1)] as Map?)?['address'] as Map?)?.remove(m.group(2));
      _dropEmpty(m.group(1)!);
      iface['address'] = value;
    }
  }

  /// Changes an interface's type, moving its data-file entry with it.
  void setInterfaceType(
      Map<String, dynamic> dev, Map<String, dynamic> iface, String type) {
    if (isRef(iface)) {
      final value = addressOf(iface);
      final m = _ref.firstMatch('${iface['address']}')!;
      ((data[m.group(1)] as Map?)?['address'] as Map?)?.remove(m.group(2));
      iface['type'] = type;
      iface['address'] = addressRef(alias(dev), type);
      setAddress(iface, value);
    } else {
      iface['type'] = type;
    }
  }

  void _dropEmpty(String a) {
    final e = data[a];
    if (e is Map && (e['address'] is! Map || (e['address'] as Map).isEmpty) &&
        e.keys.every((k) => k == 'address')) {
      data.remove(a);
    }
  }

  /// Renames a device's alias everywhere the project refers to it: the
  /// primary device, the data file and every address reference.
  void renameAlias(Map<String, dynamic> dev, String to) {
    final from = alias(dev);
    if (from == to) return;
    dev['alias'] = to;
    if (system('primary_device_alias') == from) {
      setSystem('primary_device_alias', to);
    }
    if (data.containsKey(from) && !data.containsKey(to)) {
      data[to] = data.remove(from);
    }
    for (final d in devices) {
      for (final i in interfaces(d)) {
        final m = _ref.firstMatch('${i['address'] ?? ''}');
        if (m != null && m.group(1) == from) {
          i['address'] = addressRef(to, m.group(2)!);
        }
      }
    }
  }

  /// A new device of [type], named and aliased for [room], with its
  /// addresses in the data file.
  Map<String, dynamic> addDevice(ExtronDeviceType type, String room,
      {String? alias}) {
    final taken = devices.map(RoomProject.alias).toSet();
    var a = alias ?? defaultAlias(type.kind);
    if (taken.contains(a)) {
      var n = 2;
      while (taken.contains('$a$n')) {
        n++;
      }
      a = '$a$n';
    }
    final d = <String, dynamic>{
      if (type.kind == ExtronDeviceKind.ebus) 'ebus_id': _nextEbusId(),
      'name': '$room - ${defaultName(type)}',
      'part_number': type.part,
      'alias': a,
    };
    if (type.interfaceTypes.isNotEmpty) {
      d['network'] = <String, dynamic>{
        if (type.hostNetwork)
          'host_network_type':
              type.kind == ExtronDeviceKind.panel ? 'AVLAN' : 'LAN',
        'interfaces': <dynamic>[
          for (final t in type.kind == ExtronDeviceKind.panel
              ? ['AVLAN']
              : type.interfaceTypes)
            <String, dynamic>{'address': addressRef(a, t), 'type': t},
        ],
      };
      for (final i in interfaces(d)) {
        setAddress(i, '');
      }
    }
    if (type.kind == ExtronDeviceKind.panel) {
      d['ui'] = <String, dynamic>{
        'layout_file': '',
        'enable_click_sound': true,
        'click_sound_file': 'Touch.wav',
        'press_feedback': 'none',
        'thumb_change_report_interval': 0.1,
        'thumb_to_fill_sync_time': 0.1,
      };
      d['extron_control_web_id'] = 'ui';
    }
    (doc['devices'] as List).add(d);
    if (system('primary_device_alias').isEmpty &&
        type.kind == ExtronDeviceKind.processor) {
      setSystem('primary_device_alias', a);
    }
    return d;
  }

  int _nextEbusId() {
    final used = devices.map((d) => d['ebus_id']).whereType<int>().toSet();
    var n = 1;
    while (used.contains(n)) {
      n++;
    }
    return n;
  }

  void removeDevice(Map<String, dynamic> dev) {
    (doc['devices'] as List).remove(dev);
    final a = alias(dev);
    if (!devices.any((d) => alias(d) == a)) data.remove(a);
  }

  String encode() => '${const JsonEncoder.withIndent('    ').convert(doc)}\n';
  String encodeData() =>
      '${const JsonEncoder.withIndent('    ').convert(data)}\n';
}

/// The alias the template uses for a first device of [kind].
String defaultAlias(ExtronDeviceKind kind) => switch (kind) {
      ExtronDeviceKind.processor => 'MainProcessor',
      ExtronDeviceKind.panel => 'MainTLP',
      ExtronDeviceKind.ebus => 'eBUS',
      ExtronDeviceKind.spdevice => 'MainNAV',
      ExtronDeviceKind.adapter => 'Adapter',
      ExtronDeviceKind.other => 'Device',
    };

/// What the template calls a device of [type] after the room's name.
String defaultName(ExtronDeviceType type) => switch (type.kind) {
      ExtronDeviceKind.processor => 'Controller',
      ExtronDeviceKind.panel => 'TLP',
      _ => type.title,
    };

/// A new project for [room], from [model] (another room's project) when
/// given: its settings and devices, renamed for [room], with the addresses
/// left to fill in. Otherwise a processor and a touch panel.
RoomProject newRoomProject(String room, {RoomProject? model}) {
  if (model != null) {
    final from = model.system('name');
    final doc = jsonDecode(jsonEncode(model.doc)) as Map<String, dynamic>;
    final p = RoomProject(doc, {});
    p.setSystem('name', room);
    for (final d in p.devices) {
      final n = '${d['name'] ?? ''}';
      // "BSS108 - TLP" -> "<room> - TLP"
      final dash = n.indexOf(' - ');
      if (dash > 0) {
        d['name'] = '$room${n.substring(dash)}';
      } else if (from.isNotEmpty && n.startsWith(from)) {
        d['name'] = '$room${n.substring(from.length)}';
      }
      for (final i in RoomProject.interfaces(d)) {
        if (p.isRef(i)) {
          p.setAddress(i, '');
        } else if ('${i['type']}' == 'LAN') {
          // A room's own LAN address is never another room's.
          i['address'] = addressRef(RoomProject.alias(d), 'LAN');
          p.setAddress(i, '');
        } else {
          // The private AVLAN addresses are the same in every room.
          final v = model.addressOf(i);
          if (model.isRef(i)) p.setAddress(i, v);
        }
      }
    }
    // Private addresses the model kept in its data file.
    for (final d in p.devices) {
      for (final i in RoomProject.interfaces(d)) {
        if (p.isRef(i) && '${i['type']}' != 'LAN') {
          final src = model.devices.where(
              (m) => RoomProject.alias(m) == RoomProject.alias(d));
          for (final m in src) {
            for (final mi in RoomProject.interfaces(m)) {
              if ('${mi['type']}' == '${i['type']}') {
                p.setAddress(i, model.addressOf(mi));
              }
            }
          }
        }
      }
    }
    return p;
  }
  final p = RoomProject(<String, dynamic>{
    'schemaVersion': '1.0.0',
    'system': <String, dynamic>{
      'name': room,
      'code_folder_path': 'src',
      'code_entry_file': 'main.py',
      'layout_folder_path': 'layout',
      'rfile_folder_path': 'rfile',
      'irfile_folder_path': 'ir',
      'sound_folder_path': 'sound',
      'system_id': '0001',
      'data_file_path': 'RoomConfig.json',
      'author': <String, dynamic>{'name': '', 'email': ''},
      'version': '1.0.0',
      'primary_device_alias': '',
    },
    'devices': <dynamic>[],
  }, {});
  p.addDevice(deviceTypeForPart('60-1919-01')!, room);
  p.addDevice(deviceTypeForPart('60-1562-02')!, room);
  return p;
}

/// Something to fix before the project is deployed: what, and the fix when
/// there is one to apply.
class ProjectProblem {
  final String text;
  final String? fixLabel;
  const ProjectProblem(this.text, {this.fixLabel});
}

/// What is out of step in [p]: within the project, against the room's
/// config ([systemSetup], its SYSTEM_SETUP), its processor in
/// processors.json ([processorIp]) and the touch panels' WhereUsed sheets
/// and layouts.
List<ProjectProblem> projectProblems(
  RoomProject p,
  RoomProjectFiles files, {
  Map<String, dynamic>? systemSetup,
  String? processorIp,
  bool whereUsed = true,
}) {
  final out = <ProjectProblem>[];
  final devs = p.devices;
  final aliases = devs.map(RoomProject.alias).toList();
  for (final a in aliases.toSet()) {
    if (a.isEmpty) {
      out.add(const ProjectProblem('A device has no alias'));
    } else if (!validAlias(a)) {
      out.add(ProjectProblem('Alias "$a" may only use letters, digits, - and _'));
    }
    if (aliases.where((x) => x == a).length > 1) {
      out.add(ProjectProblem('Alias "$a" is used more than once'));
    }
  }
  final primary = p.system('primary_device_alias');
  if (!aliases.contains(primary)) {
    out.add(ProjectProblem(
        'The primary device "$primary" is not one of the devices'));
  }
  if (p.system('name').isEmpty) {
    out.add(const ProjectProblem('The system has no name'));
  } else if (processorKey(p.system('name')) != processorKey(files.room)) {
    out.add(ProjectProblem(
        'The system name "${p.system('name')}" is not the room ${files.room}; '
        'processors.json and the deploy queue match rooms by name',
        fixLabel: 'Name it ${files.room}'));
  }
  for (final d in devs) {
    final a = RoomProject.alias(d);
    for (final i in RoomProject.interfaces(d)) {
      if (p.addressOf(i).trim().isEmpty) {
        out.add(ProjectProblem('$a has no ${i['type'] ?? ''} address'));
      }
    }
  }
  // The room's config names the processor by its alias.
  if (systemSetup != null) {
    final p1 = '${systemSetup['processor1'] ?? ''}';
    if (primary.isNotEmpty && p1 != primary) {
      out.add(ProjectProblem(
          'The room config\'s processor1 is "$p1", not the primary device '
          '"$primary"',
          fixLabel: 'Set processor1 to $primary'));
    }
    for (final e in systemSetup.entries) {
      final k = e.key;
      final v = '${e.value ?? ''}';
      // processor1 against the primary is said once, above.
      if (k == 'processor1' && primary.isNotEmpty) continue;
      if (RegExp(r'^(processor|spdevice)\d+$').hasMatch(k) &&
          v.isNotEmpty &&
          !aliases.contains(v)) {
        out.add(ProjectProblem(
            'The room config\'s $k is "$v", which no device here is'));
      }
    }
  }
  // The processor's LAN address against processors.json.
  if (processorIp != null && processorIp.isNotEmpty) {
    final pd = devs.where((d) => RoomProject.alias(d) == primary);
    for (final d in pd) {
      for (final i in RoomProject.interfaces(d)) {
        if ('${i['type']}' == 'LAN' && p.addressOf(i) != processorIp) {
          out.add(ProjectProblem(
              '$primary\'s LAN address is "${p.addressOf(i)}" but '
              'processors.json says $processorIp',
              fixLabel: 'Use $processorIp'));
        }
      }
    }
  }
  // Each touch panel: its layout file and its WhereUsed sheet.
  final panels = [
    for (final d in devs)
      if (d['ui'] is Map)
        TouchPanel(RoomProject.alias(d),
            '${(d['ui'] as Map)['layout_file'] ?? ''}'),
  ];
  final sheets = whereUsedForPanels(
      panels, files.codeDir, files.templateRoot ?? '');
  for (final d in devs.where((d) => d['ui'] is Map)) {
    final layout = '${(d['ui'] as Map)['layout_file'] ?? ''}';
    if (panelLayoutMismatch('${d['part_number'] ?? ''}', layout)
        case final why?) {
      out.add(ProjectProblem('${RoomProject.alias(d)}: $why'));
    }
  }
  for (final pn in panels) {
    if (pn.layout.isEmpty) {
      out.add(ProjectProblem('${pn.alias} has no layout file'));
    } else if (!layoutFiles(files).contains(pn.layout)) {
      out.add(ProjectProblem(
          '${pn.alias}\'s layout ${pn.layout} is not in the room\'s or the '
          'template\'s layout folder'));
    }
    if (whereUsed && sheets[pn.alias] == null) {
      out.add(ProjectProblem(
          '${pn.alias} has no ${whereUsedNameFor(pn.alias)} in the room\'s '
          'upload_to_root or the template base'));
    }
  }
  return out;
}

/// Why [layout] looks made for another panel than [part]: the model in its
/// name (725, 1025M) is not the panel's. Null when they agree or either
/// says no model.
String? panelLayoutMismatch(String part, String layout) {
  final type = deviceTypeForPart(part);
  if (type == null || layout.isEmpty) return null;
  final m = RegExp(r'\b(\d{3,4})([A-Z]?)\b').firstMatch(type.title);
  final l = RegExp(r'^(\d{3,4})([A-Za-z]?)(?=[_\s.-])')
      .firstMatch(path.basename(layout));
  if (m == null || l == null) return null;
  final pLetter = m.group(2)!, lLetter = l.group(2)!.toUpperCase();
  if (m.group(1) == l.group(1) &&
      (pLetter.isEmpty || lLetter.isEmpty || pLetter == lLetter)) {
    return null;
  }
  return 'the panel is a ${type.title} but its layout $layout looks made '
      'for a ${l.group(1)}$lLetter';
}

/// The .gdl files the room can use: its own layout folder and the
/// template's base one.
List<String> layoutFiles(RoomProjectFiles files) {
  final out = <String>{};
  for (final dir in [
    path.join(files.codeDir, 'layout'),
    if (files.templateRoot != null)
      path.join(files.templateRoot!, 'base', 'assets', 'layout'),
  ]) {
    try {
      for (final f in Directory(dir).listSync().whereType<File>()) {
        if (f.path.toLowerCase().endsWith('.gdl')) out.add(path.basename(f.path));
      }
    } catch (_) {}
  }
  return out.toList()..sort();
}

/// The other rooms' projects in the template, to start a new one from.
Map<String, String> modelProjects(RoomProjectFiles files) {
  final root = files.templateRoot;
  if (root == null) return const {};
  final out = <String, String>{};
  try {
    final dirs = Directory(path.join(root, 'rooms')).listSync().whereType<Directory>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final d in dirs) {
      final r = path.basename(d.path);
      if (r == files.room) continue;
      final f = File(path.join(d.path, 'code', '$r.json'));
      if (f.existsSync()) out[r] = f.path;
    }
  } catch (_) {}
  return out;
}

/// Writes the project and its data file, each backed up first into
/// [backupDir] when it already exists. Returns the backups made.
Future<List<String>> saveRoomProject(
  RoomProject p,
  RoomProjectFiles files, {
  required String backupDir,
  DateTime? now,
}) async {
  final stamp = (now ?? DateTime.now())
      .toIso8601String()
      .split('.')
      .first
      .replaceAll(':', '-');
  final backups = <String>[];
  for (final (file, text) in [
    (files.projectFile, p.encode()),
    if (p.data.isNotEmpty || File(files.dataFile(p)).existsSync())
      (files.dataFile(p), p.encodeData()),
  ]) {
    final f = File(file);
    if (f.existsSync()) {
      if (f.readAsStringSync() == text) continue;
      await Directory(backupDir).create(recursive: true);
      final to = path.join(backupDir, '${path.basename(file)}.$stamp.bak');
      await f.copy(to);
      backups.add(to);
    }
    await f.parent.create(recursive: true);
    await f.writeAsString(text);
  }
  return backups;
}

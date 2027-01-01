import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'csdu_processor.dart' show processorKey;
import 'deploy_build.dart' show controlScriptRootOf, templateRoomOf;

/// ============================================================================
///  THE BUILD SECTION
/// ============================================================================
///  The template's local_build.py writes a `BUILD` section into the built
///  copy of a room's config
///  (`<template>/dist/<Room>/upload_to_root/config.json`) only:
///
///    "BUILD": {
///      "device_modules_pruned": true,
///      "device_modules": ["avr_TR311", "epsn_vp_Powerlite"],
///      "built_at": "2026-12-28T21:30:00",
///      "built_by": "local_build.py"
///    }
///
///  `device_modules` are the drivers shipped, without `modules.device.`;
///  with --all-modules it is empty and `device_modules_pruned` false. The
///  touch panel's config editor refuses model, module and dev_ count changes
///  while the drivers are pruned. Upload to Processor copies the section
///  from the dist build so the processor knows what was deployed.
/// ============================================================================

const String kBuildSection = 'BUILD';
const String kDeviceModulePrefix = 'modules.device.';

/// One BUILD section, read leniently.
class BuildInfo {
  final bool pruned;
  final List<String> modules;
  final String builtAt;
  final String builtBy;

  /// The section as it was read, kept whole so unknown keys survive a copy.
  final Map<String, dynamic> raw;

  const BuildInfo({
    required this.pruned,
    required this.modules,
    this.builtAt = '',
    this.builtBy = '',
    this.raw = const {},
  });

  /// Null when [section] is not a map.
  static BuildInfo? from(Object? section) {
    if (section is! Map) return null;
    final m = Map<String, dynamic>.from(section);
    final list = m['device_modules'];
    return BuildInfo(
      pruned: m['device_modules_pruned'] == true,
      modules: [
        if (list is List)
          for (final v in list)
            if (v is String && v.trim().isNotEmpty) _stripPrefix(v.trim()),
      ],
      builtAt: '${m['built_at'] ?? ''}',
      builtBy: '${m['built_by'] ?? ''}',
      raw: m,
    );
  }

  /// True when nothing has filled it in (the template's blank defaults).
  bool get blank => !pruned && modules.isEmpty && builtAt.isEmpty;

  /// "Drivers pruned: 2 kept (a, b)" or "All drivers".
  String get summary => pruned
      ? 'Drivers pruned: ${modules.length} kept'
          '${modules.isEmpty ? '' : ' (${modules.join(', ')})'}'
      : 'All drivers';

  /// [summary] with when and by what, for status lines.
  String get describe {
    if (blank) return 'never built (blank BUILD section)';
    final when = builtAt.isEmpty ? '' : ', built $builtAt';
    final by = builtBy.isEmpty ? '' : ' by $builtBy';
    return '$summary$when$by';
  }
}

String _stripPrefix(String s) => s.startsWith(kDeviceModulePrefix)
    ? s.substring(kDeviceModulePrefix.length)
    : s;

/// The driver names [config] asks for by module path, the way
/// local_build.py finds them: every string starting `modules.device.`, plus
/// `keep_device_modules`. A model mapped through device_dictionary.py is not
/// followed here.
Set<String> modulesNamedIn(Map<String, dynamic> config) {
  final out = <String>{};
  void walk(Object? v) {
    if (v is String) {
      if (v.startsWith(kDeviceModulePrefix) &&
          v.length > kDeviceModulePrefix.length) {
        out.add(v.substring(kDeviceModulePrefix.length));
      }
    } else if (v is Map) {
      v.forEach((k, x) {
        if (k == kBuildSection) return;
        walk(x);
      });
    } else if (v is List) {
      v.forEach(walk);
    }
  }

  walk(config);
  final keep = config['keep_device_modules'];
  if (keep is List) {
    for (final k in keep) {
      if (k is String && k.trim().isNotEmpty) out.add(_stripPrefix(k.trim()));
    }
  }
  return out;
}

/// Modules [config] names that a pruned [build] did not ship, sorted. Empty
/// for an all-drivers build.
List<String> modulesMissingFromBuild(
    Map<String, dynamic> config, BuildInfo build) {
  if (!build.pruned) return const [];
  final shipped = build.modules.map((m) => m.toLowerCase()).toSet();
  return [
    for (final m in modulesNamedIn(config))
      if (!shipped.contains(m.toLowerCase())) m,
  ]..sort();
}

/// A built room's `upload_to_root/config.json`.
String distConfigPath(String builtRoomDir) =>
    path.join(builtRoomDir, 'upload_to_root', 'config.json');

/// The BUILD section of the built room in [builtRoomDir], or null when the
/// build has none or cannot be read.
BuildInfo? readBuiltBuild(String builtRoomDir) {
  final f = File(distConfigPath(builtRoomDir));
  if (!f.existsSync()) return null;
  try {
    final doc = jsonDecode(f.readAsStringSync());
    return doc is Map ? BuildInfo.from(doc[kBuildSection]) : null;
  } catch (_) {
    return null;
  }
}

/// The dist build for a room config at [configPath]: the template root found
/// from the path, then `dist/<Room>` with the room's folder from the path
/// (`rooms/<Room>/...`), else from [roomName] (processors.json's name,
/// matched as `THMA 130` = `THMA130`). Null when there is no built config.
String? builtRoomDirFor(String configPath, {String roomName = ''}) {
  final root = controlScriptRootOf(configPath);
  if (root == null) return null;
  final dist = Directory(path.join(root, 'dist'));
  if (!dist.existsSync()) return null;
  final wanted = <String>[
    templateRoomOf(configPath, root),
    roomName,
  ].where((s) => s.trim().isNotEmpty).toList();
  final folders = dist.listSync().whereType<Directory>().toList();
  for (final want in wanted) {
    final exact = Directory(path.join(dist.path, want));
    if (File(distConfigPath(exact.path)).existsSync()) return exact.path;
    final key = processorKey(want);
    final hits = [
      for (final d in folders)
        if (processorKey(path.basename(d.path)) == key &&
            File(distConfigPath(d.path)).existsSync())
          d.path,
    ];
    if (hits.length == 1) return hits.single;
  }
  return null;
}

/// The WhereUsed sheet a built room ships at its root, for [alias] (the
/// touch panel's alias, e.g. MainTLP) when given, else the only one there.
String? builtWhereUsedFor(String builtRoomDir, {String alias = ''}) {
  final up = Directory(path.join(builtRoomDir, 'upload_to_root'));
  if (!up.existsSync()) return null;
  final sheets = [
    for (final f in up.listSync().whereType<File>())
      if (path.basename(f.path).endsWith('_WhereUsedReportSheet.csv')) f.path,
  ]..sort();
  if (alias.isNotEmpty) {
    final named = path.join(up.path, '${alias}_WhereUsedReportSheet.csv');
    for (final s in sheets) {
      if (path.equals(s, named)) return s;
    }
  }
  if (sheets.length == 1) return sheets.single;
  final main = sheets
      .where((s) => path.basename(s) == 'MainTLP_WhereUsedReportSheet.csv');
  return main.isEmpty ? null : main.first;
}

/// Where an upload's BUILD section came from.
enum UploadBuildSource { dist, config, none }

/// The BUILD section an upload sends, and why.
class UploadBuildChoice {
  final UploadBuildSource source;
  final BuildInfo? build;

  /// The room's dist build folder, when one was found.
  final String? builtDir;

  /// Modules the open config names that the dist build did not ship.
  final List<String> missing;

  const UploadBuildChoice({
    required this.source,
    this.build,
    this.builtDir,
    this.missing = const [],
  });

  Map<String, dynamic> toJson() => {
        'source': source.name,
        if (builtDir != null) 'builtDir': builtDir,
        if (build != null) 'BUILD': build!.raw,
        if (build != null) 'summary': build!.describe,
        if (missing.isNotEmpty) 'missingModules': missing,
      };
}

/// What a finished build shipped for one room, from its dist config.
class BuiltRoomReport {
  /// Null when the built config has no BUILD section (an older
  /// local_build.py).
  final BuildInfo? build;

  /// Modules the built config names that the build did not ship.
  final List<String> missing;

  const BuiltRoomReport(this.build, this.missing);

  String get summary => build?.summary ?? 'No BUILD section in the built '
      'config (the template\'s local_build.py doesn\'t write one yet)';

  /// The lines Build for Deployment logs for [room].
  List<String> lines(String room) => [
        '[$room] $summary',
        if (missing.isNotEmpty)
          '[$room] WARNING: the config names ${missing.join(', ')}, which '
              'the build did not ship. That shouldn\'t happen, so check '
              'local_build.py\'s output above before deploying.',
      ];
}

/// Null when [builtRoomDir] has no readable upload_to_root/config.json.
BuiltRoomReport? reportBuiltRoom(String builtRoomDir) {
  final f = File(distConfigPath(builtRoomDir));
  if (!f.existsSync()) return null;
  try {
    final doc = jsonDecode(f.readAsStringSync());
    if (doc is! Map) return null;
    final config = Map<String, dynamic>.from(doc);
    final build = BuildInfo.from(config[kBuildSection]);
    return BuiltRoomReport(
        build, build == null ? const [] : modulesMissingFromBuild(config, build));
  } catch (_) {
    return null;
  }
}

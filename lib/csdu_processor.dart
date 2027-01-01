import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:path/path.dart' as path;

/// ============================================================================
///  DEPLOY WITH CSDU: THE PROCESSOR SIDE
/// ============================================================================
///  Around each room's CSDU deployment:
///   * before: config.json and the WhereUsed sheet go to the processor's root
///     over SFTP (the program reads them when it starts, and the deployment
///     restarts it);
///   * after: once the program has had time to start, its program logs and
///     debug logs written since the deployment are pulled into the room's
///     build folder and scanned for errors.
///  The processor's address and admin password come from the room's entry in
///  processors.json, as for the dashboard and the config upload.
/// ============================================================================

/// The processors.json entry a room deploys to.
class ProcessorTarget {
  final String roomName;
  final String ip;
  final String password;
  const ProcessorTarget(this.roomName, this.ip, this.password);
}

/// A room name as processors.json and a build folder can both write it:
/// `BSS 108`, `bss-108` and `BSS_108` are all `BSS108`.
String processorKey(String s) =>
    s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// The one processors.json entry named [room], or null when none or more
/// than one match: a guess about where files go is not made.
ProcessorTarget? processorForRoom(List<dynamic> processors, String room) {
  final key = processorKey(room);
  if (key.isEmpty) return null;
  final hits = [
    for (final p in processors)
      if (p is Map && processorKey('${p['roomName'] ?? ''}') == key) p,
  ];
  if (hits.length != 1) return null;
  final p = hits.single;
  final ip =
      '${p['ipAddress'] ?? p['ip'] ?? p['ip_address'] ?? p['address'] ?? p['host'] ?? ''}'
          .trim();
  return ProcessorTarget('${p['roomName']}', ip, '${p['password'] ?? ''}');
}

/// What goes to a processor's root before its room deploys: the room's
/// `upload_to_root/config.json`, and its WhereUsed sheet(s) — the room's own
/// in `upload_to_root`, else the template's in `base/assets/upload_to_root`.
class RootFiles {
  final String? config;
  final List<String> whereUsed;
  const RootFiles(this.config, this.whereUsed);

  List<String> get all => [?config, ...whereUsed];
}

RootFiles rootFilesFor(String builtRoomDir, String templateRoot) {
  List<String> whereUsedIn(String dir) {
    final d = Directory(dir);
    if (!d.existsSync()) return [];
    return [
      for (final f in d.listSync().whereType<File>())
        if (RegExp(r'whereused.*\.csv$', caseSensitive: false)
            .hasMatch(path.basename(f.path)))
          f.path,
    ]..sort();
  }

  final roomUp = path.join(builtRoomDir, 'upload_to_root');
  final config = File(path.join(roomUp, 'config.json'));
  var whereUsed = whereUsedIn(roomUp);
  if (whereUsed.isEmpty && templateRoot.isNotEmpty) {
    whereUsed =
        whereUsedIn(path.join(templateRoot, 'base', 'assets', 'upload_to_root'));
  }
  return RootFiles(config.existsSync() ? config.path : null, whereUsed);
}

/// The end of every WhereUsed sheet's name. The program takes the panel's
/// alias from the rest: MainTLP_WhereUsedReportSheet.csv is MainTLP's.
const kWhereUsedSuffix = '_WhereUsedReportSheet.csv';

/// The only name the program reads as [alias]'s sheet.
String whereUsedNameFor(String alias) => '$alias$kWhereUsedSuffix';

/// The panel alias [file] is named for, if it is named as a sheet.
String? whereUsedAliasOf(String file) {
  final b = path.basename(file);
  return b.endsWith(kWhereUsedSuffix) && b.length > kWhereUsedSuffix.length
      ? b.substring(0, b.length - kWhereUsedSuffix.length)
      : null;
}

/// Why [file] will not be read as [alias]'s sheet, or null when it will.
String? whereUsedNameProblem(String file, String alias) {
  final want = whereUsedNameFor(alias);
  final got = path.basename(file);
  if (got == want) return null;
  if (got.toLowerCase() == want.toLowerCase()) {
    return '$got must be named exactly $want (capitals count)';
  }
  return '$got is not named $want, so the program will not read it for '
      '$alias';
}

/// A touch panel in a room's project JSON: a device with a "ui" layout.
class TouchPanel {
  final String alias;

  /// Its GUI file, e.g. 725_Template.gdl.
  final String layout;
  const TouchPanel(this.alias, this.layout);
}

/// The touch panels in [projectJson] (the room's `<Room>.json`), in its
/// order; none if it cannot be read.
List<TouchPanel> touchPanelsOf(String projectJson) {
  try {
    var text = File(projectJson).readAsStringSync();
    if (text.startsWith('﻿')) text = text.substring(1);
    final devices = (jsonDecode(text) as Map)['devices'];
    if (devices is! List) return const [];
    return [
      for (final d in devices)
        if (d is Map &&
            d['ui'] is Map &&
            d['alias'] is String &&
            (d['alias'] as String).isNotEmpty)
          TouchPanel(d['alias'] as String,
              '${(d['ui'] as Map)['layout_file'] ?? ''}'),
    ];
  } catch (_) {
    return const [];
  }
}

/// Each of [panels]' sheet: [chosen] (alias to file) where still there, else
/// one named for it in the room's upload_to_root, else in the template base.
/// Null when there is none.
Map<String, String?> whereUsedForPanels(
  List<TouchPanel> panels,
  String builtRoomDir,
  String templateRoot, {
  Map<String, String> chosen = const {},
}) {
  String? found(String alias) {
    for (final dir in [
      path.join(builtRoomDir, 'upload_to_root'),
      if (templateRoot.isNotEmpty)
        path.join(templateRoot, 'base', 'assets', 'upload_to_root'),
    ]) {
      final f = File(path.join(dir, whereUsedNameFor(alias)));
      if (f.existsSync()) return f.path;
    }
    return null;
  }

  return {
    for (final pn in panels)
      pn.alias: switch (chosen[pn.alias]) {
        final c? when File(c).existsSync() => c,
        _ => found(pn.alias),
      },
  };
}

/// One control in a WhereUsed sheet: "ID","Type","Name","Page",...
class WhereUsedRow {
  final String id;
  final String type;
  final String name;
  final String page;
  const WhereUsedRow(this.id, this.type, this.name, this.page);

  @override
  String toString() => '$type "$name" on page "$page"';
}

/// The rows of a WhereUsed sheet; none if it cannot be read.
List<WhereUsedRow> readWhereUsed(String csvPath) {
  final List<String> lines;
  try {
    lines = File(csvPath).readAsLinesSync();
  } catch (_) {
    return const [];
  }
  final rows = <WhereUsedRow>[];
  for (final l in lines.skip(1)) {
    final c = _csvFields(l);
    if (c.length >= 4) rows.add(WhereUsedRow(c[0], c[1], c[2], c[3]));
  }
  return rows;
}

/// One CSV line, quoted fields and "" escapes allowed.
List<String> _csvFields(String line) {
  final out = <String>[];
  final b = StringBuffer();
  var quoted = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < line.length && line[i + 1] == '"') {
          b.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        b.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == ',') {
      out.add(b.toString());
      b.clear();
    } else {
      b.write(ch);
    }
  }
  out.add(b.toString());
  return out.map((f) => f.trim()).toList();
}

/// A control ID named in the room's python (src/ui/tlp.py and the like).
class UiName {
  final String name;
  final String id;

  /// The file it is in, e.g. tlp.py.
  final String file;
  const UiName(this.name, this.id, this.file);
}

/// Every `Name = 123` at the top of the built room's src/ui files.
/// ALL-CAPS names (constants such as STATE_IDLE) are left out.
List<UiName> readUiNames(String builtRoomDir) {
  final dir = Directory(path.join(builtRoomDir, 'src', 'ui'));
  if (!dir.existsSync()) return const [];
  final line = RegExp(r'^([A-Za-z]\w*)\s*=\s*(\d+)\s*(#.*)?$');
  final out = <UiName>[];
  final files = dir.listSync().whereType<File>().where((f) =>
      f.path.endsWith('.py') && path.basename(f.path) != 'ui_setup.py').toList()
    ..sort((x, y) => x.path.compareTo(y.path));
  for (final f in files) {
    List<String> lines;
    try {
      lines = f.readAsLinesSync();
    } catch (_) {
      continue;
    }
    for (final l in lines) {
      final m = line.firstMatch(l);
      if (m == null) continue;
      final name = m.group(1)!;
      if (name == name.toUpperCase()) continue;
      out.add(UiName(name, m.group(2)!, path.basename(f.path)));
    }
  }
  return out;
}

/// The name prefix the python uses for each control type.
const _typePrefix = {
  'Button': 'Btn_',
  'Label': 'Lbl_',
  'Level': 'Lvl_',
  'Slider': 'Sld_',
  'Knob': 'Knb_',
};

/// Everything known about control [query] (an ID or a name), optionally of
/// [type]: its python name and where the sheet has it. The first line is a
/// heading; the rest are indented.
List<String> describeControl(
  String query, {
  String? type,
  required List<WhereUsedRow> sheet,
  String sheetName = 'the WhereUsed sheet',
  required List<UiName> ui,
}) {
  final q = query.trim();
  final byId = RegExp(r'^\d+$').hasMatch(q);
  final prefix = type == null ? null : _typePrefix[type];
  var py = ui
      .where((u) => byId ? u.id == q : u.name.toLowerCase() == q.toLowerCase())
      .toList();
  if (prefix != null && py.any((u) => u.name.startsWith(prefix))) {
    py = py.where((u) => u.name.startsWith(prefix)).toList();
  }
  final out = <String>['${type == null ? '' : '$type '}$q'];
  if (py.isEmpty) {
    out.add('  python: ${byId ? 'no name has ID $q' : 'no $q'} in src/ui');
  }
  for (final u in py) {
    out.add('  python: ${u.name} = ${u.id} (${u.file})');
  }
  // What the sheet has at that ID.
  final ids = byId ? {q} : py.map((u) => u.id).toSet();
  for (final id in ids) {
    final rows = sheet.where((r) => r.id == id).toList();
    if (rows.isEmpty) {
      out.add('  $sheetName: no ID $id');
    }
    for (final r in rows) {
      out.add('  $sheetName: ID $id is $r'
          '${type != null && r.type != type ? ' - not a $type' : ''}');
    }
  }
  // Where the sheet has the python's name, if at another ID.
  final names = {...py.map((u) => u.name), if (!byId && py.isEmpty) q};
  for (final n in names) {
    final want = py.where((u) => u.name == n).map((u) => u.id).toSet();
    final named =
        sheet.where((r) => r.name.toLowerCase() == n.toLowerCase()).toList();
    if (named.isEmpty && sheet.isNotEmpty) {
      out.add('  $sheetName: no control named $n');
    }
    for (final r in named) {
      if (want.contains(r.id)) continue;
      out.add('  $sheetName: ${r.name} is ID ${r.id} ($r)'
          '${want.isEmpty ? '' : ' - the python says ${want.join(', ')}, so '
              'src/ui is out of date with the sheet'}');
    }
  }
  return out;
}

/// "__WhereUsed: Button 131 not found for MainTLP".
final _whereUsedMissing =
    RegExp(r'__WhereUsed: (\w+) (\S+) not found for ([\w.-]+)');

/// The sheet in [sheets] for [panel]: named for it, else starting with its
/// alias, else the first.
String whereUsedSheetFor(String panel, List<String> sheets) {
  for (final s in sheets) {
    if (path.basename(s) == whereUsedNameFor(panel)) return s;
  }
  return sheets.firstWhere(
    (s) => path.basename(s).toLowerCase().startsWith(panel.toLowerCase()),
    orElse: () => sheets.isEmpty ? '' : sheets.first,
  );
}

/// Each WhereUsed "not found" in [errors], explained by [describeControl]
/// from the sheets sent and the room's python names [ui].
List<String> explainWhereUsed(
  Iterable<String> errors,
  List<String> sheets, {
  List<UiName> ui = const [],
}) {
  final seen = <String>{};
  final out = <String>[];
  final cache = <String, List<WhereUsedRow>>{};
  for (final e in errors) {
    final m = _whereUsedMissing.firstMatch(e);
    if (m == null) continue;
    final type = m.group(1)!, id = m.group(2)!, panel = m.group(3)!;
    if (!seen.add('$panel $type $id')) continue;
    final sheet = whereUsedSheetFor(panel, sheets);
    final d = describeControl(
      id,
      type: type,
      sheet: sheet.isEmpty ? const [] : cache[sheet] ??= readWhereUsed(sheet),
      sheetName: sheet.isEmpty ? 'no sheet sent' : path.basename(sheet),
      ui: ui,
    );
    out.add('${d.first} on $panel');
    out.addAll(d.skip(1));
  }
  return out;
}

/// Controls whose ID in the room's python ([ui], from src/ui) is not the
/// one the WhereUsed [sheets] (path -> rows) give that name: src/ui is out
/// of date with the GUI, and the program will not find them.
List<String> uiSheetMismatches(
    List<UiName> ui, Map<String, List<WhereUsedRow>> sheets) {
  final out = <String>[];
  for (final u in ui) {
    final named = [
      for (final MapEntry(key: f, value: rows) in sheets.entries)
        for (final r in rows)
          if (r.name == u.name) (path.basename(f), r),
    ];
    if (named.isEmpty || named.any((x) => x.$2.id == u.id)) continue;
    final (f, r) = named.first;
    out.add('${u.name} is ${u.id} in ${u.file} but ${r.id} in $f '
        '(${r.type} on page "${r.page}")');
  }
  return out;
}

/// What a scan of the logs found.
class LogFindings {
  /// Distinct error lines, oldest first.
  final List<String> errors;

  /// How many distinct warning lines.
  final int warnings;

  /// Where the pulled logs were saved.
  final List<String> files;

  /// Why the logs could not be checked, when they could not.
  final String? problem;

  /// The newest time-stamped line in the logs, and when it was written.
  final DateTime? newest;
  final String? newestLine;

  /// The program got to "System is running" (or loaded its script).
  final bool running;

  /// The program stopped on a traceback or exception.
  final bool crashed;

  const LogFindings({
    this.errors = const [],
    this.warnings = 0,
    this.files = const [],
    this.problem,
    this.newest,
    this.newestLine,
    this.running = false,
    this.crashed = false,
  });

  /// The program got as far as it will: running, or stopped on an error.
  bool get settled => running || crashed;

  bool get clean => problem == null && errors.isEmpty;

  String get summary {
    if (problem != null) return 'Logs not checked: $problem';
    final w = warnings == 0 ? '' : ', $warnings warning${warnings == 1 ? '' : 's'}';
    return errors.isEmpty
        ? 'Logs: no errors$w'
        : 'Logs: ${errors.length} error${errors.length == 1 ? '' : 's'}$w';
  }
}

// Errors in either log: a Python traceback or exception, a program-log line
// at ERROR or CRITICAL (`2026-12-04 10:55:09 ERROR root ...`), or a debug-log
// CSV row whose level column says error or critical.
final _errorPattern = RegExp(
  r'Traceback \(most recent call last\)|EXCEPTION|\b\w*Error:|'
  r'^\d{4}-\d{2}-\d{2}[ T][\d:.]+\s+(ERROR|CRITICAL)\b',
);
final _errorLevel = RegExp(
  r'^[^,]*,[^,]*,\s*(error|critical)\s*,',
  caseSensitive: false,
);
final _warningPattern =
    RegExp(r'\bWARNING\b|^[^,]*,[^,]*,\s*warning\s*,', caseSensitive: false);
final _stamp = RegExp(r'^(\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}:\d{2})');
final _csvRow = RegExp(r'^\d{4}-\d{2}-\d{2}[ T][\d:.]+,');
final _timePrefix = RegExp(r'^\d{4}-\d{2}-\d{2}[ T][\d:.]+\s+');

/// What one log line is, for showing it.
enum LogLineKind { error, warning, other }

/// [line] as [scanLogText] counts it.
LogLineKind logLineKind(String line) => _errorPattern.hasMatch(line) ||
        _errorLevel.hasMatch(line)
    ? LogLineKind.error
    : _warningPattern.hasMatch(line)
    ? LogLineKind.warning
    : LogLineKind.other;

/// A deployment's folder name: when it started, sorting by date
/// (`2026-12-04 11-38-29`).
String deploymentStamp(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} '
      '${two(t.hour)}-${two(t.minute)}-${two(t.second)}';
}

/// Scans [text] (a program log or a debug-log CSV) for errors and warnings.
/// Debug-log rows carry a time; with [since], rows before it are left out —
/// unless the newest row is far from [now], which means the processor's
/// clock disagrees with this PC's, and then the whole text counts.
LogFindings scanLogText(String text, {DateTime? since, DateTime? now}) {
  final lines = const LineSplitter().convert(text);
  DateTime? at(String l) {
    final m = _stamp.firstMatch(l);
    return m == null ? null : DateTime.tryParse(m.group(1)!.replaceFirst(' ', 'T'));
  }

  var filter = since != null;
  if (filter) {
    final newest = lines.map(at).whereType<DateTime>().fold<DateTime?>(
        null, (a, b) => a == null || b.isAfter(a) ? b : a);
    final ref = now ?? DateTime.now();
    if (newest == null || newest.difference(ref).abs() > const Duration(minutes: 15)) {
      filter = false;
    }
  }
  final errors = <String>{};
  final warnings = <String>{};
  var running = false;
  var crashed = false;
  // Without a usable time, only the latest start of the program counts.
  final lastStart =
      filter ? 0 : lines.lastIndexWhere(_programStart.hasMatch).clamp(0, lines.length);
  for (var n = 0; n < lines.length; n++) {
    final l = lines[n];
    if (filter) {
      final t = at(l);
      if (t != null && t.isBefore(since!)) continue;
    }
    if (n >= lastStart) {
      if (_programRunning.hasMatch(l)) running = true;
      if (_programCrash.hasMatch(l)) crashed = true;
    }
    // The message without its time - and for a CSV row without its level and
    // source columns too, so a message logged twice (Print and Logger)
    // counts once.
    final key = (_csvRow.hasMatch(l)
            ? l.replaceFirst(RegExp(r'^[^,]*,[^,]*,[^,]*,'), '')
            : l.replaceFirst(_timePrefix, ''))
        .trim();
    // A program log's traceback header says nothing its last line
    // (`SomeError: ...`) does not.
    if (key.isEmpty || key == 'Traceback (most recent call last):') continue;
    if (_errorPattern.hasMatch(l) || _errorLevel.hasMatch(l)) {
      errors.add(key.length > 300 ? '${key.substring(0, 300)}...' : key);
    } else if (_warningPattern.hasMatch(l)) {
      warnings.add(key);
    }
  }
  DateTime? newest;
  String? newestLine;
  for (final l in lines) {
    final t = at(l);
    if (t != null && (newest == null || !t.isBefore(newest))) {
      newest = t;
      newestLine = l;
    }
  }
  return LogFindings(
    errors: errors.toList(),
    warnings: warnings.length,
    newest: newest,
    newestLine: newestLine,
    running: running,
    crashed: crashed,
  );
}

final _programStart = RegExp(r'Start primary API version|loading script:');
final _programRunning =
    RegExp(r'System is running|successfully loaded script', caseSensitive: false);
final _programCrash = RegExp(r'Traceback \(most recent call last\)|'
    r'failed to load script|Error loading script|\b\w+Error: ');

/// Whether [f] shows the program writing its log after [quietSince] (with
/// the processor's clock near this PC's).
bool roomLooksRunning(LogFindings f, DateTime quietSince, {DateTime? now}) {
  final newest = f.newest;
  return newest != null &&
      newest.difference(now ?? DateTime.now()).abs() <=
          const Duration(minutes: 15) &&
      newest.isAfter(quietSince);
}

/// [configJson] with the program's debug logging on
/// (SYSTEM_SETUP.active_debug_server), written as `config.json` in [dir].
/// Null if it cannot be read as a config.
Future<String?> debugConfigCopy(String configJson, String dir) async {
  try {
    var text = await File(configJson).readAsString();
    if (text.startsWith('﻿')) text = text.substring(1);
    final doc = jsonDecode(text);
    if (doc is! Map) return null;
    final setup = doc['SYSTEM_SETUP'];
    if (setup is Map) {
      setup['active_debug_server'] = true;
    } else {
      doc['SYSTEM_SETUP'] = {'active_debug_server': true};
    }
    await Directory(dir).create(recursive: true);
    final out = File(path.join(dir, 'config.json'));
    await out.writeAsString(
        '${const JsonEncoder.withIndent('    ').convert(doc)}\n');
    return out.path;
  } catch (_) {
    return null;
  }
}

/// Whether a room's program looks to be running after a deployment CSDU
/// gave up on, from its logs [f]: anything written after CSDU went quiet
/// ([quietSince]) means it is.
String roomStateAfterStall(LogFindings f, DateTime quietSince, {DateTime? now}) {
  // Could not reach the processor or read its logs (not: wrote nothing).
  if (f.problem != null && f.problem!.startsWith('could not')) {
    return 'Could not tell whether the program is running: ${f.problem}. '
        'Check the room, and deploy it again if it isn\'t working.';
  }
  final newest = f.newest;
  if (newest == null) {
    return 'Nothing in the processor\'s logs since the deployment began: the '
        'program is probably not running. Deploy this room again.';
  }
  if (newest.difference(now ?? DateTime.now()).abs() >
      const Duration(minutes: 15)) {
    return 'The processor\'s clock doesn\'t match this PC\'s, so its logs can\'t '
        'tell you whether the program is running. Check the room.';
  }
  if (newest.isAfter(quietSince)) {
    return 'The program is writing its log again (latest: ${f.newestLine}): '
        'the project looks loaded and running. Check the room anyway, '
        'because CSDU never said the deployment finished.';
  }
  return 'Nothing in the processor\'s logs since CSDU went quiet (latest: '
      '${f.newestLine}): the program is probably not running. Deploy this '
      'room again.';
}

/// SFTP to one processor, as the work around a deployment needs it. An
/// interface, so tests can stand in for the processor.
abstract class ProcessorFiles {
  /// Writes [localPath] to [remotePath] on [target].
  Future<void> upload(ProcessorTarget target, String localPath, String remotePath);

  /// Every file in [remoteDir] changed at or after [since], downloaded into
  /// [localDir]; returns the local paths.
  Future<List<String>> downloadChangedSince(
    ProcessorTarget target,
    String remoteDir,
    DateTime since,
    String localDir,
  );
}

/// [ProcessorFiles] over SFTP with dartssh2 (Extron: port 22022, admin).
class SftpProcessorFiles implements ProcessorFiles {
  final String username;
  final int port;
  final Duration timeout;
  const SftpProcessorFiles({
    this.username = 'admin',
    this.port = 22022,
    this.timeout = const Duration(seconds: 60),
  });

  Future<T> _with<T>(ProcessorTarget t, Future<T> Function(SftpClient) job) async {
    final client = SSHClient(
      await SSHSocket.connect(t.ip, port, timeout: const Duration(seconds: 10)),
      username: username,
      onPasswordRequest: () => t.password,
      onUserInfoRequest: (r) => r.prompts.map((_) => t.password).toList(),
    );
    try {
      final sftp = await client.sftp().timeout(timeout);
      return await job(sftp).timeout(timeout);
    } finally {
      client.close();
    }
  }

  @override
  Future<void> upload(ProcessorTarget target, String localPath, String remotePath) =>
      _with(target, (sftp) async {
        final bytes = await File(localPath).readAsBytes();
        try {
          await sftp.remove(remotePath);
        } catch (_) {}
        final f = await sftp.open(
          remotePath,
          mode: SftpFileOpenMode.create |
              SftpFileOpenMode.write |
              SftpFileOpenMode.truncate,
        );
        try {
          await f.writeBytes(bytes);
        } finally {
          await f.close();
        }
      });

  @override
  Future<List<String>> downloadChangedSince(
    ProcessorTarget target,
    String remoteDir,
    DateTime since,
    String localDir,
  ) =>
      _with(target, (sftp) async {
        final cut = since.millisecondsSinceEpoch ~/ 1000;
        List<SftpName> listed;
        try {
          listed = await sftp.listdir(remoteDir);
        } on SftpStatusError catch (e) {
          // A processor without debug logging has no /DebugLogs/ at all.
          if (e.code == SftpStatusCode.noSuchFile) return const [];
          rethrow;
        }
        final items = listed
            .where((i) =>
                i.filename != '.' &&
                i.filename != '..' &&
                (i.attr.modifyTime ?? 0) >= cut)
            .toList()
          ..sort((a, b) => a.filename.compareTo(b.filename));
        await Directory(localDir).create(recursive: true);
        final out = <String>[];
        for (final i in items) {
          final f = await sftp.open('${remoteDir.endsWith('/') ? remoteDir : '$remoteDir/'}${i.filename}');
          try {
            final local = path.join(localDir, i.filename);
            await File(local).writeAsBytes(await f.readBytes());
            out.add(local);
          } finally {
            await f.close();
          }
        }
        return out;
      });
}

/// Sends [files] to the root of [target]'s processor - the config.json with
/// [config], the WhereUsed sheet(s) with [whereUsed] - logging each through
/// [onLine]. A file asked for but missing from the build sends nothing.
/// Returns false (after saying why) on the first failure.
Future<bool> pushRootFiles(
  ProcessorFiles sftp,
  ProcessorTarget target,
  RootFiles files, {
  required void Function(String line) onLine,
  bool config = true,
  bool whereUsed = true,
}) async {
  if (config && files.config == null) {
    onLine('No upload_to_root/config.json in the build; nothing was sent');
    return false;
  }
  if (whereUsed && files.whereUsed.isEmpty) {
    onLine('No WhereUsed sheet in the build\'s upload_to_root or the '
        'template\'s base/assets/upload_to_root; nothing was sent');
    return false;
  }
  for (final f in [
    if (config) ?files.config,
    if (whereUsed) ...files.whereUsed,
  ]) {
    final remote = '/${path.basename(f)}';
    try {
      await sftp.upload(target, f, remote);
      onLine('Sent $remote to ${target.ip}');
    } catch (e) {
      onLine('Could not send $remote to ${target.ip}: $e');
      return false;
    }
  }
  return true;
}

/// Pulls [target]'s program logs and debug logs changed since [since] into
/// [logDir] and scans them. Never throws: a failure is the findings' problem.
Future<LogFindings> checkProcessorLogs(
  ProcessorFiles sftp,
  ProcessorTarget target,
  DateTime since,
  String logDir, {
  required void Function(String line) onLine,
}) async {
  final files = <String>[];
  final errors = <String>[];
  var warnings = 0;
  DateTime? newest;
  String? newestLine;
  var running = false;
  var crashed = false;
  // A minute of slack for a processor clock a little behind this PC's.
  final from = since.subtract(const Duration(minutes: 1));
  for (final dir in ['/ProgramLogs/', '/DebugLogs/']) {
    List<String> got;
    try {
      got = await sftp.downloadChangedSince(target, dir, from, logDir);
    } catch (e) {
      return LogFindings(problem: 'could not read $dir from ${target.ip}: $e');
    }
    onLine('Pulled ${got.length} file${got.length == 1 ? '' : 's'} from $dir');
    for (final f in got) {
      files.add(f);
      String text;
      try {
        text = utf8.decode(await File(f).readAsBytes(), allowMalformed: true);
      } catch (_) {
        continue;
      }
      final r = scanLogText(text, since: since);
      for (final e in r.errors) {
        if (!errors.contains(e)) errors.add(e);
      }
      warnings += r.warnings;
      running = running || r.running;
      crashed = crashed || r.crashed;
      if (r.newest != null && (newest == null || r.newest!.isAfter(newest))) {
        newest = r.newest;
        newestLine = r.newestLine;
      }
    }
  }
  if (files.isEmpty) {
    return const LogFindings(
      problem: 'the processor wrote no program or debug log since the deployment',
    );
  }
  return LogFindings(
    errors: errors,
    warnings: warnings,
    files: files,
    newest: newest,
    newestLine: newestLine,
    running: running,
    crashed: crashed,
  );
}

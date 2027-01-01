import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart' show FileType;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

import 'app_logger.dart';
import 'app_state.dart';
import 'build_section.dart';
import 'csdu_background.dart';
import 'csdu_deploy.dart';
import 'csdu_processor.dart';
import 'room_project.dart';
import 'deploy_schedule.dart';
import 'dialog_title.dart';
import 'export_tools.dart' show roomFileStem;
import 'file_dialogs.dart';

/// ============================================================================
///  BUILD FOR DEPLOYMENT
/// ============================================================================
///  Runs the ControlScript template's own local_build.py for the rooms picked,
///  so a build from here is the same build as one from a terminal or CI: base
///  assets, the room's layout, the room's overlay, device drivers pruned to
///  the ones the room's config names, superseded configs and workbooks left
///  out of upload_to_root, and the Python platform check of every file
///  against the room's processor (Pro 3.5 or Pro xi 3.11).
///
///  The script builds into `<template>/dist/<Room>`. Rooms that build and pass
///  their check are then copied to the distribution folder, when one is set.
/// ============================================================================

/// The script, at the template folder's top.
const String kLocalBuildScript = 'local_build.py';

/// The ControlScript template folder [file] sits in: the nearest folder up
/// holding local_build.py and a rooms folder. Null when there is none.
String? controlScriptRootOf(String file) {
  if (file.isEmpty) return null;
  var dir = path.normalize(path.absolute(file));
  if (!Directory(dir).existsSync()) dir = path.dirname(dir);
  while (true) {
    if (isControlScriptRoot(dir)) return dir;
    final up = path.dirname(dir);
    if (up == dir) return null;
    dir = up;
  }
}

/// True when [dir] has local_build.py and a rooms folder.
bool isControlScriptRoot(String dir) =>
    dir.isNotEmpty &&
    File(path.join(dir, kLocalBuildScript)).existsSync() &&
    Directory(path.join(dir, 'rooms')).existsSync();

/// The template room [file] belongs to - `rooms/<Room>/...` - or ''.
String templateRoomOf(String file, String root) {
  if (file.isEmpty || root.isEmpty) return '';
  final rooms = path.join(root, 'rooms');
  if (!path.isWithin(rooms, file)) return '';
  return path.split(path.relative(file, from: rooms)).first;
}

/// A room name with only its letters and digits, lowercase: 'THMA_130' and
/// 'THMA130' both give 'thma130'.
String roomCodeKey(String name) =>
    name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

/// The open room's code ('thma130'), from its building and room number; ''
/// when the room has no number.
String openRoomCode(AppStateProvider p) {
  final setup = p.roomConfig['SYSTEM_SETUP'];
  if (setup is! Map || '${setup['gve_room'] ?? ''}'.trim().isEmpty) return '';
  return roomCodeKey(roomFileStem(p, ''));
}

/// The folder in [rooms] for room [code], or ''.
String templateRoomFor(String code, List<String> rooms) {
  if (code.isEmpty) return '';
  for (final r in rooms) {
    if (roomCodeKey(r) == code) return r;
  }
  return '';
}

/// Template folders beside [near] (and [near] itself) that hold room
/// [code], with the room's folder name there. Each template once.
List<({String root, String room})> templatesWithRoom(
  String code,
  Iterable<String> near,
) {
  if (code.isEmpty) return const [];
  final seen = <String>{};
  final found = <({String root, String room})>[];
  void check(String dir) {
    if (!seen.add(path.normalize(dir).toLowerCase())) return;
    if (!isControlScriptRoot(dir)) return;
    final room = templateRoomFor(code, templateRooms(dir));
    if (room.isNotEmpty) found.add((root: dir, room: room));
  }

  for (final n in near) {
    if (n.isEmpty) continue;
    check(n);
    final parent = Directory(path.dirname(n));
    try {
      for (final d in parent.listSync().whereType<Directory>()) {
        check(d.path);
      }
    } catch (_) {
      // Unreadable parent: only [n] itself.
    }
  }
  return found;
}

/// Every room in the template, by name.
List<String> templateRooms(String root) {
  final dir = Directory(path.join(root, 'rooms'));
  if (!dir.existsSync()) return const [];
  return dir
      .listSync()
      .whereType<Directory>()
      .map((d) => path.basename(d.path))
      .toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}

/// local_build.py's arguments for [rooms]. Rooms and options always given,
/// so the script never stops to ask.
List<String> localBuildArgs(
  List<String> rooms, {
  bool prune = true,
  bool skipCheck = false,
}) => [
  '-u',
  kLocalBuildScript,
  ...rooms,
  prune ? '--prune-modules' : '--all-modules',
  if (skipCheck) '--skip-check',
];

/// How a room came out of local_build.py.
enum RoomBuildStatus {
  ready('Built and checked'),
  unchecked('Built, platform check skipped'),
  notSafe('Built, but NOT safe to upload'),
  failed('Build failed');

  final String label;
  const RoomBuildStatus(this.label);

  bool get shippable => this == ready || this == unchecked;
}

/// Each room's outcome, from local_build.py's [output] and exit code. The
/// script names the rooms that failed in its closing summary; every other
/// room it was asked for came out fine.
Map<String, RoomBuildStatus> parseLocalBuild(
  String output,
  List<String> rooms,
  int exitCode, {
  bool skipCheck = false,
}) {
  Set<String> named(String prefix) {
    for (final line in const LineSplitter().convert(output)) {
      final t = line.trim();
      if (t.startsWith(prefix)) {
        return t
            .substring(prefix.length)
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toSet();
      }
    }
    return const {};
  }

  final failed = named('Build failed:');
  final notSafe = named('Built, but NOT safe to upload:');
  // A non-zero exit naming nobody - Python missing a module, a crash before
  // the summary - is a failure of the lot.
  final crashed = exitCode != 0 && failed.isEmpty && notSafe.isEmpty;
  return {
    for (final r in rooms)
      r: crashed || failed.contains(r)
          ? RoomBuildStatus.failed
          : notSafe.contains(r)
          ? RoomBuildStatus.notSafe
          : skipCheck
          ? RoomBuildStatus.unchecked
          : RoomBuildStatus.ready,
  };
}

/// What sits in a built room's upload_to_root besides the two files the
/// program reads there (config.json and the panel's where-used sheet):
/// anything local_build.py did not leave out. Paths relative to
/// upload_to_root.
List<String> extraRootFiles(String builtRoom) {
  final root = Directory(path.join(builtRoom, 'upload_to_root'));
  if (!root.existsSync()) return const [];
  bool runtime(String rel) =>
      rel == 'config.json' || rel.endsWith('_WhereUsedReportSheet.csv');
  return root
      .listSync(recursive: true)
      .whereType<File>()
      .map((f) => path.relative(f.path, from: root.path))
      .where((rel) => !runtime(rel))
      .toList()
    ..sort();
}

/// Copies the built [room] from the template's dist into [dest], replacing
/// what an earlier build left there. Returns the copy's folder.
Future<String> copyBuiltRoom(String root, String room, String dest) async {
  final from = Directory(path.join(root, 'dist', room));
  final to = Directory(path.join(dest, room));
  if (path.equals(from.path, to.path)) return to.path;
  if (await to.exists()) await to.delete(recursive: true);
  await for (final e in from.list(recursive: true, followLinks: false)) {
    final target = path.join(to.path, path.relative(e.path, from: from.path));
    if (e is Directory) {
      await Directory(target).create(recursive: true);
    } else if (e is File) {
      await Directory(path.dirname(target)).create(recursive: true);
      await e.copy(target);
    }
  }
  return to.path;
}

/// Runs local_build.py in [root] with [args], handing each line of output
/// to [onLine]. Returns the exit code. [started] gets the process, so it
/// can be stopped.
typedef LocalBuildRunner = Future<int> Function(
  String root,
  List<String> args,
  void Function(String line) onLine,
  void Function(Process process) started,
);

/// The real runner: `python`, else the `py -3` launcher.
Future<int> runLocalBuild(
  String root,
  List<String> args,
  void Function(String line) onLine,
  void Function(Process process) started,
) async {
  Process? process;
  for (final (exe, pre) in const [
    ('python', <String>[]),
    ('py', ['-3']),
  ]) {
    try {
      process = await Process.start(
        exe,
        [...pre, ...args],
        workingDirectory: root,
        environment: const {
          'PYTHONIOENCODING': 'utf-8',
          'PYTHONUNBUFFERED': '1',
        },
      );
      onLine('> $exe ${[...pre, ...args].join(' ')}');
      break;
    } on ProcessException {
      continue;
    }
  }
  if (process == null) {
    onLine('Couldn\'t find Python. Install Python 3 so "python" or "py" '
        'runs from a command prompt, then build again.');
    return -1;
  }
  started(process);
  // stdin is never read: rooms and options are always on the command line.
  unawaited(process.stdin.close());
  final done = [
    for (final s in [process.stdout, process.stderr])
      s
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(onLine)
          .asFuture<void>(),
  ];
  final code = await process.exitCode;
  await Future.wait(done);
  return code;
}

/// Where one room of a CSDU queue is.
enum _RoomStage {
  queued,
  sending,
  loading,
  deploying,
  logWait,
  readingLogs,
  done,
  failed,
  skipped,
}

/// The building a room is in: the letters its name starts with, in capitals
/// (`BSS108` and `bss 108` are both `BSS`); '' for a name with none.
String buildingOf(String room) =>
    RegExp(r'^[A-Za-z]+').firstMatch(room.trim())?.group(0)?.toUpperCase() ??
    '';

/// The buildings among [rooms], sorted, each once.
List<String> buildingsOf(Iterable<String> rooms) =>
    {for (final r in rooms) buildingOf(r)}.where((b) => b.isNotEmpty).toList()
      ..sort();

/// Opens Build for Deployment. [runner] stands in for Python and
/// [csduRunner] / [csduAvailable] for the ControlScript Deployment Utility in
/// tests.
Future<void> showDeployBuildDialog(
  BuildContext context, {
  LocalBuildRunner runner = runLocalBuild,
  CsduRunner csduRunner = runCsduDeploy,
  bool Function() csduAvailable = csduInstalled,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final minimized = ValueNotifier(false);
  try {
    await navigator.push(_DeployBuildRoute(
      context: context,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      minimized: minimized,
      builder: (_) => DeployBuildDialog(
        runner: runner,
        csduRunner: csduRunner,
        csduAvailable: csduAvailable,
        minimized: minimized,
      ),
    ));
  } finally {
    minimized.dispose();
  }
}

/// The build window's route. Minimized, it has no barrier: clicks and typing
/// reach the app beneath while the build runs in the corner panel.
class _DeployBuildRoute extends DialogRoute<void> {
  final ValueNotifier<bool> minimized;

  _DeployBuildRoute({
    required super.context,
    required super.builder,
    super.themes,
    required this.minimized,
  }) : super(barrierDismissible: false) {
    minimized.addListener(changedInternalState);
  }

  @override
  Widget buildModalBarrier() => minimized.value
      ? const IgnorePointer(child: SizedBox.expand())
      : super.buildModalBarrier();

  @override
  void dispose() {
    minimized.removeListener(changedInternalState);
    super.dispose();
  }
}

class DeployBuildDialog extends StatefulWidget {
  final LocalBuildRunner runner;
  final CsduRunner csduRunner;
  final bool Function() csduAvailable;

  /// Runs a room on the hidden desktop (Run in the background).
  final CsduRunner csduBackgroundRunner;

  /// SFTP to the processors; null builds one from App Config's user and port.
  final ProcessorFiles? processorFiles;

  /// How long a deployed program gets to start before its logs are read.
  final Duration logWait;

  /// The pause after a room before the next one goes to CSDU.
  final Duration roomPause;

  /// How long CSDU may say nothing during a deployment before the room is
  /// taken as stuck and you are asked, and how long that question waits for
  /// an answer before the room is stopped.
  final Duration stallAfter;
  final Duration stallAnswer;

  /// Shows a desktop notification (title, body).
  final Future<void> Function(String title, String body) notify;

  /// CSDU's process ids, and closing the ones the background queue started.
  final Future<Set<int>> Function() csduPids;
  final Future<int> Function(Set<int> before) closeCsdu;

  /// Every running CSDU process, and stopping some of them by id.
  final Future<List<CsduProc>> Function() csduProcs;
  final Future<int> Function(Iterable<int> ids) killCsdu;

  /// CSDU's errors in the Windows Application log since a time.
  final Future<List<String>> Function(DateTime since) windowsErrors;

  /// How long a question about closing CSDU waits before the app closes it
  /// itself (so a scheduled run carries on), and how long after closing it
  /// before the rooms go again.
  final Duration csduAskTimeout;
  final Duration csduRetryWait;

  /// After [logWait], the logs are read again every [logRecheck] until the
  /// program is running or has stopped on an error, for up to [logWaitMax]
  /// in all on a full deployment (a touch panel's GUI takes a while to
  /// sync) and [logWaitCodeOnly] on a code-only one.
  final Duration logRecheck;
  final Duration logWaitMax;
  final Duration logWaitCodeOnly;

  const DeployBuildDialog({
    super.key,
    this.runner = runLocalBuild,
    this.csduRunner = runCsduDeploy,
    this.csduAvailable = csduInstalled,
    this.csduBackgroundRunner = runCsduDeployInBackground,
    this.processorFiles,
    this.logWait = const Duration(seconds: 60),
    this.roomPause = const Duration(seconds: 20),
    this.stallAfter = const Duration(minutes: 5),
    this.stallAnswer = const Duration(minutes: 2),
    this.notify = notifyDesktop,
    this.csduPids = csduProcessIds,
    this.closeCsdu = closeBackgroundCsdu,
    this.csduProcs = csduProcesses,
    this.killCsdu = killCsduProcesses,
    this.windowsErrors = windowsCsduErrors,
    this.csduAskTimeout = const Duration(minutes: 2),
    this.csduRetryWait = const Duration(seconds: 30),
    this.logRecheck = const Duration(seconds: 30),
    this.logWaitMax = const Duration(minutes: 5),
    this.logWaitCodeOnly = const Duration(minutes: 2),
    this.minimized,
  });

  /// Shared with the route, so a minimized window lets the app be used.
  final ValueNotifier<bool>? minimized;

  @override
  State<DeployBuildDialog> createState() => _DeployBuildDialogState();
}

class _DeployBuildDialogState extends State<DeployBuildDialog> {
  /// Shrunk to the corner panel.
  late final ValueNotifier<bool> _minimized =
      widget.minimized ?? ValueNotifier(false);

  /// The rooms of the build running (or last run), for its progress.
  List<String> _buildRooms = const [];
  String _root = '';
  List<String> _rooms = const [];
  final Set<String> _picked = {};
  String _openRoom = '';

  /// The open room's code ('thma130'); '' with none.
  String _roomCode = '';

  /// Other template folders holding the open room, when this one doesn't.
  List<({String root, String room})> _otherTemplates = const [];
  String _filter = '';
  bool _prune = true;
  bool _skipCheck = false;

  bool _running = false;
  Process? _process;
  final List<String> _log = [];
  final ScrollController _logScroll = ScrollController();
  Map<String, RoomBuildStatus> _results = const {};

  /// Each built room's BUILD section and any module it did not ship.
  final Map<String, BuiltRoomReport> _builtReports = {};
  final Map<String, String> _copiedTo = {};
  final Map<String, List<String>> _extras = {};
  String _copyError = '';

  // Deploy with CSDU.
  bool _csduCodeOnly = false;
  bool _csduStopOnFailure = true;
  bool _deploying = false;
  bool _stopDeploy = false;
  bool _deployWasDryRun = false;
  Process? _csduProcess;
  final Map<String, CsduDeployStatus> _deployResults = {};

  // Silent deployment and the processor side.
  bool _csduBackground = true;
  bool _csduCheckLogs = true;

  /// A room CSDU stalled on whose program is not running gets one more try,
  /// with the program's debug logging on.
  bool _csduRetryStalled = true;

  /// Rooms on that second try, and the stalled rooms found not running.
  final Set<String> _debugRooms = {};
  final Set<String> _notRunning = {};

  /// What goes to each processor's root before CSDU runs.
  bool _csduSendConfig = true;
  bool _csduSendWhereUsed = true;

  /// WhereUsed sheets chosen per touch panel alias for every room, and per
  /// room ("BSS108/MainTLP"). Neither: each room's own. Kept in the settings.
  Map<String, String> get _whereUsedAll =>
      context.read<AppStateProvider>().deployWhereUsedAll;

  Map<String, String> get _whereUsedRoom =>
      context.read<AppStateProvider>().deployWhereUsedRooms;

  /// [room]'s project JSON: its build, else the template's code folder.
  String _projectOf(String room) {
    for (final d in [
      _copiedTo[room],
      path.join(_dest(context.read<AppStateProvider>()), room),
    ]) {
      if (d == null) continue;
      final f = csduProjectFile(d);
      if (f != null) return f;
    }
    return path.join(_root, 'rooms', room, 'code', '$room.json');
  }

  /// What in [room] is out of step, before it is built or deployed: its
  /// project JSON against its config.json, processors.json and its touch
  /// panels' layouts, and its GUI python (src/ui) against the WhereUsed
  /// sheets it sends. Each line starts with the room.
  List<String> _roomMismatches(AppStateProvider p, String room) {
    final out = <String>[];
    final config = path.join(_root, 'rooms', room, 'code', 'upload_to_root',
        'config.json');
    final files = roomProjectFilesFor(config);
    final project = files == null ? null : RoomProject.load(files);
    if (files != null && project == null) {
      out.add(files.exists
          ? '${path.basename(files.projectFile)} could not be read'
          : 'there is no project JSON (${path.basename(files.projectFile)})');
    } else if (files != null && project != null) {
      Map<String, dynamic>? setup;
      try {
        var t = File(config).readAsStringSync();
        if (t.startsWith('\uFEFF')) t = t.substring(1);
        final c = jsonDecode(t);
        if (c is Map && c['SYSTEM_SETUP'] is Map) {
          setup = Map<String, dynamic>.from(c['SYSTEM_SETUP'] as Map);
        }
      } catch (_) {}
      for (final x in projectProblems(
        project,
        files,
        systemSetup: setup,
        processorIp: processorForRoom(p.processors, room)?.ip,
        // The sheets are checked against what is chosen to send instead.
        whereUsed: false,
      )) {
        out.add(x.text);
      }
    }
    final proj = _projectOf(room);
    if (File(proj).existsSync()) {
      final bad = uiSheetMismatches(readUiNames(path.dirname(proj)), {
        for (final f in _sentWhereUsed(room, proj)) f: readWhereUsed(f),
      });
      out.addAll(bad.take(8));
      if (bad.length > 8) {
        out.add('and ${bad.length - 8} more names in src/ui out of step with '
            'the WhereUsed sheet');
      }
    }
    return [for (final x in out) '$room: $x'];
  }

  /// [rooms]' mismatches into the log.
  void _logMismatches(List<String> found) {
    for (final x in found) {
      _line('Mismatch: $x');
    }
  }

  /// Plain Build: warns of mismatches first. False: not now.
  Future<bool> _okToBuild(AppStateProvider p) async {
    final rooms = _rooms.where(_picked.contains).toList();
    final found = [for (final r in rooms) ..._roomMismatches(p, r)];
    if (found.isEmpty) return true;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('deploy_build_mismatch'),
        title: const DialogTitle(Text('Out of step before building'),
            closeTooltip: 'Cancel'),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(child: _mismatchList(ctx, found)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('deploy_build_mismatch_go'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Build anyway'),
          ),
        ],
      ),
    );
    return go == true;
  }

  Widget _mismatchList(BuildContext ctx, List<String> found) {
    final error = Theme.of(ctx).colorScheme.error;
    return Column(
      key: const ValueKey('csdu_confirm_mismatches'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'These don\'t match the room\'s project JSON, config, '
          'processors.json, GUI or WhereUsed sheet:',
          style: TextStyle(fontWeight: FontWeight.bold, color: error),
        ),
        for (final x in found) Text(x, style: TextStyle(color: error)),
      ],
    );
  }

  /// The sheets chosen for [room]'s [panels], by alias.
  Map<String, String> _chosenFor(String room, List<TouchPanel> panels) => {
        for (final pn in panels)
          pn.alias: ?(_whereUsedRoom['$room/${pn.alias}'] ??
              _whereUsedAll[pn.alias]),
      };

  /// Each touch panel's sheet for [room] (project from its build, else the
  /// template), by alias; null where there is none.
  Map<String, String?> _panelSheets(String room, {String? project}) {
    project ??= _projectOf(room);
    final panels = touchPanelsOf(project);
    return whereUsedForPanels(panels, path.dirname(project), _root,
        chosen: _chosenFor(room, panels));
  }

  /// What is wrong with [room]'s WhereUsed sheets: a panel with none, one
  /// not named for its panel, or a chosen sheet that has gone.
  List<String> _whereUsedProblems(String room, {String? project}) {
    project ??= _projectOf(room);
    final panels = touchPanelsOf(project);
    final chosen = _chosenFor(room, panels);
    final sheets = whereUsedForPanels(panels, path.dirname(project), _root,
        chosen: chosen);
    return [
      for (final pn in panels) ...[
        if (chosen[pn.alias] case final c? when !File(c).existsSync())
          '$room ${pn.alias}: the chosen sheet is gone ($c)',
        switch (sheets[pn.alias]) {
          null => '$room ${pn.alias}: no ${whereUsedNameFor(pn.alias)} in '
              'the room or the template base',
          final s => switch (whereUsedNameProblem(s, pn.alias)) {
              null => '',
              final why => '$room ${pn.alias}: $why',
            },
        },
      ],
    ].where((x) => x.isNotEmpty).toList();
  }

  /// Buildings folded open, or shut, by hand. Otherwise a building is open
  /// while one of its rooms is picked, or while the room filter has text.
  final Set<String> _openedBuildings = {};
  final Set<String> _closedBuildings = {};

  bool _buildingOpen(String b, List<String> rooms) {
    if (_filter.isNotEmpty || _openedBuildings.contains(b)) return true;
    if (_closedBuildings.contains(b)) return false;
    return rooms.any(_picked.contains);
  }

  /// One building in the room list: a header (fold, pick all, full name,
  /// how many picked) and, while open, its rooms.
  List<Widget> _buildingGroup(
    ThemeData theme,
    AppStateProvider p,
    String b,
    List<String> rooms,
  ) {
    final small = theme.textTheme.bodySmall;
    final open = _buildingOpen(b, rooms);
    final picked = rooms.where(_picked.contains).length;
    final name = p.fullBuildingNameForCode(b);
    final label = b.isEmpty ? 'Other rooms' : name.isEmpty ? b : '$b - $name';
    return [
      InkWell(
        key: ValueKey('deploy_build_expand_$b'),
        onTap: () => setState(() {
          if (open) {
            _openedBuildings.remove(b);
            _closedBuildings.add(b);
          } else {
            _closedBuildings.remove(b);
            _openedBuildings.add(b);
          }
        }),
        child: Row(
          children: [
            Icon(open ? Icons.expand_more : Icons.chevron_right, size: 20),
            Checkbox(
              key: ValueKey('deploy_build_building_$b'),
              tristate: true,
              value: picked == 0 ? false : picked == rooms.length ? true : null,
              onChanged: _busy
                  ? null
                  : (_) => setState(() => picked == rooms.length
                        ? _picked.removeAll(rooms)
                        : _picked.addAll(rooms)),
            ),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text('$picked of ${rooms.length}', style: small),
            const SizedBox(width: 4),
          ],
        ),
      ),
      if (open)
        Padding(
          padding: const EdgeInsets.fromLTRB(44, 0, 0, 6),
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final r in rooms)
                FilterChip(
                  key: ValueKey('deploy_build_room_$r'),
                  label: Text(r == _openRoom ? '$r (open)' : r),
                  selected: _picked.contains(r),
                  onSelected: _busy
                      ? null
                      : (v) => setState(
                          () => v ? _picked.add(r) : _picked.remove(r),
                        ),
                ),
            ],
          ),
        ),
    ];
  }

  /// The files sent first, as words ('' when neither).
  String get _rootFilesWhat => [
    if (_csduSendConfig) 'config.json',
    if (_csduSendWhereUsed) 'the WhereUsed sheet',
  ].join(' and ');
  final Map<String, LogFindings> _logFindings = {};

  /// CSDU's processes before a background queue, so the ones it started can
  /// be closed after.
  Set<int> _csduBefore = {};

  /// A background CSDU was left running (a room was stopped or timed out
  /// while CSDU may still be deploying it).
  bool _hiddenCsduLeft = false;

  /// This deployment's folder (`<dist>/deployments/<date time>`), once a
  /// real deployment has started; null for a dry run.
  String? _runDir;

  /// The rooms of the running (or last) queue, in order, and where each is.
  List<String> _queue = const [];
  final Map<String, _RoomStage> _stage = {};

  /// CSDU messages seen per room while it deploys, to move its bar along.
  final Map<String, int> _csduMsgs = {};

  /// Seconds left before a deployed room's logs are read.
  final Map<String, int> _logLeft = {};

  /// The pause before the next room: which room, and seconds left.
  String _pauseFor = '';
  int _pauseLeft = 0;

  /// How far along [room] is, 0 to 1.
  double _roomProgress(String room) {
    switch (_stage[room]) {
      case null || _RoomStage.queued:
        return 0;
      case _RoomStage.sending:
        return 0.1;
      case _RoomStage.loading:
        return 0.2;
      case _RoomStage.deploying:
        // CSDU tells a whole deployment in about a dozen lines.
        final n = (_csduMsgs[room] ?? 0).clamp(0, 12);
        return 0.3 + 0.45 * n / 12;
      case _RoomStage.logWait:
        final total = widget.logWait.inSeconds;
        final left = _logLeft[room] ?? total;
        return total <= 0 ? 0.95 : 0.8 + 0.15 * (1 - left / total);
      case _RoomStage.readingLogs:
        return 0.97;
      case _RoomStage.done || _RoomStage.failed || _RoomStage.skipped:
        return 1;
    }
  }

  /// What [room] is doing, for its row.
  String _stageText(String room) {
    final s = _deployResults[room];
    return switch (_stage[room]) {
      null || _RoomStage.queued => 'Waiting its turn',
      _RoomStage.sending => 'Sending ${_rootFilesWhat.isEmpty ? 'files' : _rootFilesWhat} to the processor',
      _RoomStage.loading => 'Opening in CSDU',
      _RoomStage.deploying =>
        '${_deployWasDryRun ? 'Loading' : 'Deploying'} '
            '(${_csduMsgs[room] ?? 0} CSDU message${(_csduMsgs[room] ?? 0) == 1 ? '' : 's'})',
      _RoomStage.logWait =>
        '${s?.label ?? 'Deployed'} - reading its logs in ${_logLeft[room] ?? widget.logWait.inSeconds} s',
      _RoomStage.readingLogs => '${s?.label ?? 'Deployed'} - reading its logs',
      _ => s?.label ?? '',
    };
  }

  /// Counts [d] down a second at a time through [tick]; false if Stop was
  /// pressed (or the dialog closed) first.
  Future<bool> _countdown(Duration d, void Function(int left) tick) async {
    final end = DateTime.now().add(d);
    var shown = -1;
    while (true) {
      if (_stopDeploy || !mounted) return false;
      final left = end.difference(DateTime.now());
      if (left <= Duration.zero) break;
      final secs = (left.inMilliseconds / 1000).ceil();
      if (secs != shown) {
        shown = secs;
        tick(secs);
      }
      await Future<void>.delayed(
        left < const Duration(milliseconds: 250)
            ? left
            : const Duration(milliseconds: 250),
      );
    }
    tick(0);
    return true;
  }

  /// Writes [room]'s lines of the output to its deploy.log in this
  /// deployment's folder. Never throws.
  void _saveRoomLog(String room) {
    final dir = _runDir;
    if (dir == null) return;
    try {
      final f = File(path.join(dir, room, 'deploy.log'));
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(
        '${_log.where((l) => l.contains('[$room]')).join('\n')}\n',
      );
    } catch (e) {
      AppLogger.logInfo('Could not save the deploy log of $room: $e');
    }
  }

  /// Writes the whole run's deployment.log and summary.txt. Never throws.
  void _saveRun(
    AppStateProvider p,
    Map<String, CsduDeployStatus> results,
    DateTime started, {
    required bool codeOnly,
    required bool background,
  }) {
    final dir = _runDir;
    if (dir == null) return;
    try {
      File(path.join(dir, 'deployment.log'))
          .writeAsStringSync('${_log.join('\n')}\n');
      final b = StringBuffer()
        ..writeln('Deployment started ${deploymentStamp(started)}, ended '
            '${deploymentStamp(DateTime.now())}')
        ..writeln('${codeOnly ? 'Code only' : 'Whole project'}; '
            '${background ? 'in the background' : 'CSDU on screen'}; '
            'sent first: ${_rootFilesWhat.isEmpty ? 'nothing' : _rootFilesWhat}; '
            'logs ${_csduCheckLogs ? 'checked' : 'not checked'}')
        ..writeln();
      for (final MapEntry(key: room, value: s) in results.entries) {
        final ip = processorForRoom(p.processors, room)?.ip ?? '';
        b.writeln('$room${ip.isEmpty ? '' : ' ($ip)'}: ${s.label}');
        if (_logFindings[room] case final f?) {
          b.writeln('  ${f.summary}');
          for (final e in f.errors) {
            b.writeln('    $e');
          }
        }
      }
      File(path.join(dir, 'summary.txt')).writeAsStringSync(b.toString());
      _line('Saved this deployment in $dir');
    } catch (e) {
      _line('Could not save this deployment in $dir: $e');
    }
  }

  /// [room]'s saved logs in this deployment's folder: its deploy.log first,
  /// then what was pulled from its processor.
  List<File> _roomLogFiles(String room) {
    final dir = _runDir;
    if (dir == null) return const [];
    final d = Directory(path.join(dir, room));
    if (!d.existsSync()) return const [];
    final files = d.listSync().whereType<File>().toList()
      ..sort((a, b) {
        final ad = path.basename(a.path) == 'deploy.log';
        final bd = path.basename(b.path) == 'deploy.log';
        if (ad != bd) return ad ? -1 : 1;
        return a.path.compareTo(b.path);
      });
    return files;
  }

  /// Shows [room]'s saved logs, one at a time, errors in red and warnings
  /// in orange.
  Future<void> _viewRoomLogs(String room) async {
    final files = _roomLogFiles(room);
    if (files.isEmpty) return;
    var at = 0;
    var full = false;
    // Dragged size; null until the grip is used.
    Size? size;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final theme = Theme.of(ctx);
          String text;
          try {
            text = utf8.decode(files[at].readAsBytesSync(), allowMalformed: true);
          } catch (e) {
            text = 'Couldn\'t read ${files[at].path}: $e';
          }
          final mono = theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace');
          final screen = MediaQuery.sizeOf(ctx);
          final maxW = screen.width - 72;
          final maxH = screen.height - 180;
          final w = full ? maxW : (size?.width ?? screen.width * 0.8).clamp(320.0, maxW);
          final h = full ? maxH : (size?.height ?? screen.height * 0.7).clamp(200.0, maxH);
          return AlertDialog(
            key: ValueKey('csdu_room_logs_$room'),
            // Room for full screen: 12 + 24 padding each side, as in maxW.
            insetPadding: const EdgeInsets.all(12),
            title: DialogTitle(
              Text('$room logs'),
              closeKey: const ValueKey('csdu_room_logs_close'),
              actions: [
                IconButton(
                  key: const ValueKey('csdu_room_logs_full'),
                  tooltip: full ? 'Exit full screen' : 'Full screen',
                  icon: Icon(full ? Icons.fullscreen_exit : Icons.fullscreen),
                  onPressed: () => set(() => full = !full),
                ),
              ],
            ),
            content: SizedBox(
              key: const ValueKey('csdu_room_logs_body'),
              width: w,
              height: h,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    children: [
                      for (var i = 0; i < files.length; i++)
                        ChoiceChip(
                          label: Text(path.basename(files[i].path)),
                          selected: i == at,
                          onSelected: (_) => set(() => at = i),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      color: theme.colorScheme.surfaceContainerHighest,
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(right: 12),
                        child: SelectableText.rich(
                          TextSpan(
                            style: mono,
                            children: [
                              for (final l in const LineSplitter().convert(text))
                                TextSpan(
                                  text: '$l\n',
                                  style: switch (logLineKind(l)) {
                                    LogLineKind.error => TextStyle(
                                      color: theme.colorScheme.error,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    LogLineKind.warning => TextStyle(
                                      color: Colors.orange.shade800,
                                    ),
                                    LogLineKind.other => null,
                                  },
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Drag to make the viewer bigger or smaller. The dialog
                  // stays centered, so it grows on both sides.
                  if (!full)
                    Align(
                      alignment: Alignment.bottomRight,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeDownRight,
                        child: Listener(
                          key: const ValueKey('csdu_room_logs_resize'),
                          onPointerMove: (e) => set(() => size = Size(
                                (w + e.delta.dx * 2).clamp(320.0, maxW),
                                (h + e.delta.dy * 2).clamp(200.0, maxH),
                              )),
                          child: Tooltip(
                            message: 'Drag to resize',
                            child: Icon(Icons.open_in_full,
                                size: 18, color: theme.colorScheme.outline),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton.icon(
                icon: const Icon(Icons.folder_open, size: 16),
                label: const Text('Open folder'),
                onPressed: () => context
                    .read<AppStateProvider>()
                    .openInDesktop(path.join(_runDir!, room)),
              ),
            ],
          );
        },
      ),
    );
  }

  bool get _busy =>
      _running || _deploying || _scheduledRunning || _scheduled.isNotEmpty;

  /// The room CSDU is deploying, when it last said anything and what, and
  /// when you were asked whether it is stuck. Each new CSDU line resets it.
  String? _watchRoom;
  DateTime _lastNews = DateTime.now();
  String _lastNewsText = '';
  DateTime? _stallAskedAt;
  Duration _stallLimit = Duration.zero;
  Timer? _stallTimer;

  /// Ends the room's wait for its runner, as a stall (exit 9).
  Completer<int>? _stallEnd;

  /// When each stalled room's CSDU last said anything.
  final Map<String, DateTime> _quietSince = {};

  /// CSDU said something for [room].
  void _heard(String room, String text) {
    _lastNews = DateTime.now();
    if (text.isNotEmpty) _lastNewsText = text;
    if (_stallAskedAt != null && _watchRoom == room) {
      _stallAskedAt = null;
      _line('[$room] CSDU is moving again');
    }
  }

  void _startStallWatch() {
    _stallTimer?.cancel();
    _stallTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      final room = _watchRoom;
      if (!mounted || room == null || _stage[room] != _RoomStage.deploying) {
        return;
      }
      final now = DateTime.now();
      final asked = _stallAskedAt;
      if (asked == null) {
        if (now.difference(_lastNews) < _stallLimit) return;
        setState(() => _stallAskedAt = now);
        _line('[$room] CSDU has said nothing for '
            '${_clock(now.difference(_lastNews))} (last: $_lastNewsText). '
            'Stopping this room in ${_clock(widget.stallAnswer)} unless you '
            'keep waiting.');
        unawaited(widget.notify(
          '$room may be stuck in CSDU',
          'Nothing from CSDU for ${_clock(now.difference(_lastNews))}. Choose '
              'to keep waiting in Build for deployment within '
              '${_clock(widget.stallAnswer)}, or the room gets stopped.',
        ));
        return;
      }
      if (now.difference(asked) >= widget.stallAnswer) {
        _stopStalledRoom(room, byUser: false);
      } else {
        setState(() {});
      }
    });
  }

  void _endStallWatch() {
    _stallTimer?.cancel();
    _stallTimer = null;
    _watchRoom = null;
    _stallAskedAt = null;
  }

  /// Gives [room] another [DeployBuildDialog.stallAfter].
  void _keepWaiting(String room) {
    setState(() {
      _stallAskedAt = null;
      _lastNews = DateTime.now();
      _stallLimit = widget.stallAfter;
    });
    _line('[$room] Waiting another ${_clock(widget.stallAfter)} for CSDU');
  }

  /// Stops the stuck room: ends its helper and, in the background, closes
  /// the stuck CSDU so the next room starts fresh. The queue goes on.
  Future<void> _stopStalledRoom(String room, {required bool byUser}) async {
    final end = _stallEnd;
    if (end == null || end.isCompleted) return;
    _quietSince[room] = _lastNews;
    setState(() => _stallAskedAt = null);
    _line('[$room] ${byUser ? 'Stopped by you' : 'No answer, so stopped'}: '
        'CSDU said nothing for ${_clock(DateTime.now().difference(_lastNews))}');
    _csduProcess?.kill();
    stopCsduBackgroundHelper();
    if (_csduBackground) {
      final n = await widget.closeCsdu(_csduBefore);
      if (n > 0) {
        _line('[$room] Closed the stuck background CSDU, so the next room '
            'starts fresh');
      }
    } else {
      _line('[$room] CSDU is left open on the desktop for you to check');
    }
    end.complete(9);
  }

  /// "4:05", "1:02:09".
  static String _clock(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final s = d.inSeconds;
    return s >= 3600
        ? '${s ~/ 3600}:${two(s ~/ 60 % 60)}:${two(s % 60)}'
        : '${s ~/ 60}:${two(s % 60)}';
  }

  /// The question while a room seems stuck.
  Widget _stallBanner(ThemeData theme) {
    final room = _watchRoom!;
    final now = DateTime.now();
    final left = widget.stallAnswer - now.difference(_stallAskedAt!);
    return Card(
      key: const ValueKey('csdu_stall_banner'),
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            Icon(Icons.hourglass_empty, color: theme.colorScheme.error),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '$room may be stuck: CSDU has said nothing for '
                '${_clock(now.difference(_lastNews))}'
                '${_lastNewsText.isEmpty ? '' : ' (last: $_lastNewsText)'}.\n'
                'Stopping this room in '
                '${_clock(left.isNegative ? Duration.zero : left)} unless you '
                'keep waiting.',
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
            ),
            TextButton(
              key: const ValueKey('csdu_stall_wait'),
              onPressed: () => _keepWaiting(room),
              child: Text('Wait ${_clock(widget.stallAfter)} more'),
            ),
            FilledButton(
              key: const ValueKey('csdu_stall_stop'),
              onPressed: () => _stopStalledRoom(room, byUser: true),
              child: const Text('Stop this room'),
            ),
          ],
        ),
      ),
    );
  }

  /// Deployments waiting for their start times, soonest first. Each is
  /// already confirmed; one that comes due while another runs waits for it.
  final List<ScheduledRun> _scheduled = [];
  Timer? _scheduleTimer;

  /// Asks when (for all the rooms, each building or each room), confirms,
  /// then waits in this window for those times.
  Future<void> _schedule(AppStateProvider p, {required bool build}) async {
    final projects = build ? const <String, String>{} : _deployProjects(p);
    final rooms = build
        ? _rooms.where(_picked.contains).toList()
        : projects.keys.toList();
    if (rooms.isEmpty) return;
    final plan = await showDialog<List<ScheduledRun>>(
      context: context,
      builder: (ctx) => ScheduleDialog(rooms: rooms, build: build),
    );
    if (plan == null || plan.isEmpty || !mounted) return;
    plan.sort((x, y) => x.at.compareTo(y.at));
    if (!await _confirmDeploy(
      rooms,
      build: build,
      where: _where(p, rooms),
      at: plan.length == 1 ? plan.single.at : null,
      plan: plan.length == 1
          ? const []
          : [for (final s in plan) '${_when(s.at)}: ${s.rooms.join(', ')}'],
    )) {
      return;
    }
    if (!mounted) return;
    setState(() {
      for (final s in plan) {
        _scheduled.add(ScheduledRun(
          s.label,
          s.at,
          s.rooms,
          build: build,
          projects: {
            for (final r in s.rooms)
              if (projects[r] != null) r: projects[r]!,
          },
        ));
      }
      _scheduled.sort((x, y) => x.at.compareTo(y.at));
    });
    for (final s in plan) {
      _line('Scheduled ${build ? 'build and deploy' : 'deploy'} of '
          '${s.rooms.join(', ')} for ${_when(s.at)}');
    }
    _scheduleTimer ??=
        Timer.periodic(const Duration(seconds: 1), (_) => _tickSchedule(p));
  }

  bool _toldWaiting = false;

  /// A scheduled run is under way, from its start to its end (a deploy
  /// checks for a CSDU left running before it counts as deploying).
  bool _scheduledRunning = false;

  /// Starts the first scheduled run that is due, once nothing else runs.
  void _tickSchedule(AppStateProvider p) {
    if (!mounted) return;
    if (_scheduled.isEmpty) {
      _scheduleTimer?.cancel();
      _scheduleTimer = null;
      return;
    }
    final run = _scheduled.first;
    if (DateTime.now().isBefore(run.at)) {
      setState(() {});
      return;
    }
    if (_running || _deploying || _scheduledRunning) {
      if (!_toldWaiting) {
        _toldWaiting = true;
        _line('${run.label} is due; waiting for the run before it to finish');
      }
      setState(() {});
      return;
    }
    _toldWaiting = false;
    setState(() {
      _scheduled.removeAt(0);
      _scheduledRunning = true;
    });
    _line('Scheduled time reached for ${run.label}; starting');
    final Future<void> going;
    if (run.build) {
      _picked
        ..clear()
        ..addAll(run.rooms.where(_rooms.contains));
      going = _buildAndDeploy(p, confirmed: true, keepLog: true);
    } else {
      going = _deploy(p, dryRun: false, projects: run.projects, keepLog: true);
    }
    going.whenComplete(() {
      if (mounted) setState(() => _scheduledRunning = false);
    });
  }

  /// Build then deploy, or deploy what is already built.
  Future<void> _askScheduleKind(AppStateProvider p,
      {required bool canDeploy}) async {
    final build = await showDialog<bool>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const DialogTitle(Text('At the scheduled time')),
        children: [
          SimpleDialogOption(
            key: const ValueKey('csdu_schedule_build'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Build, then deploy what builds and passes'),
          ),
          if (canDeploy)
            SimpleDialogOption(
              key: const ValueKey('csdu_schedule_deploy'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Deploy the builds already made'),
            ),
        ],
      ),
    );
    if (build == null || !mounted) return;
    await _schedule(p, build: build);
  }

  void _cancelSchedule([ScheduledRun? run]) {
    setState(() {
      if (run == null) {
        _scheduled.clear();
      } else {
        _scheduled.remove(run);
      }
    });
    if (_scheduled.isEmpty) {
      _scheduleTimer?.cancel();
      _scheduleTimer = null;
    }
    _line(run == null
        ? 'Scheduled deployments cancelled'
        : 'Scheduled deployment of ${run.label} cancelled');
  }

  static String _when(DateTime t) => scheduleWhen(t);

  /// "2d 5h 03m", "4h 12m 09s".
  static String _waitLeft(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    if (d.inDays > 0) {
      return '${d.inDays}d ${d.inHours % 24}h ${two(d.inMinutes % 60)}m';
    }
    return '${d.inHours}h ${two(d.inMinutes % 60)}m ${two(d.inSeconds % 60)}s';
  }

  Widget _scheduleBanner(ThemeData theme) {
    final now = DateTime.now();
    String row(ScheduledRun run) {
      final left = run.at.difference(now);
      final n = run.rooms.length;
      return '${run.build ? 'Build and deploy' : 'Deploy'} '
          '${run.label == run.rooms.join(', ') ? run.label : '${run.label} ($n room${n == 1 ? '' : 's'})'}'
          ' on ${_when(run.at)}: in '
          '${_waitLeft(left.isNegative ? Duration.zero : left)}';
    }

    return Card(
      key: const ValueKey('csdu_schedule_banner'),
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final run in _scheduled)
              Row(
                children: [
                  const Icon(Icons.schedule, size: 18),
                  const SizedBox(width: 10),
                  Expanded(child: Text(row(run))),
                  TextButton(
                    key: ValueKey('csdu_schedule_cancel_${run.label}'),
                    onPressed: () => _cancelSchedule(run),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Leave the app and this window open and the PC awake '
                    '(not asleep or shut down).',
                  ),
                ),
                if (_scheduled.length > 1)
                  TextButton(
                    key: const ValueKey('csdu_schedule_cancel'),
                    onPressed: _cancelSchedule,
                    child: const Text('Cancel all'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    final p = context.read<AppStateProvider>();
    _roomCode = openRoomCode(p);
    // This room's own folders first; then, as before, the last one used
    // wins over the template the room's file sits in.
    final forRoom = p.deployFoldersByRoom[_roomCode]?['template'];
    final remembered =
        forRoom != null && isControlScriptRoot(forRoom) ? forRoom : null;
    final saved = isControlScriptRoot(p.deployTemplatePath)
        ? p.deployTemplatePath
        : null;
    final fromOpen = controlScriptRootOf(p.currentConfigPath);
    _setRoot(remembered ?? saved ?? fromOpen ?? '');
    if (_rooms.contains(_openRoom)) _picked.add(_openRoom);
    // Nothing saved yet: remember the open room's, for next time.
    if (saved == null && fromOpen != null) {
      WidgetsBinding.instance.addPostFrameCallback(
          (_) => p.updateSetting('deployTemplatePath', fromOpen));
    }
  }

  @override
  void dispose() {
    _process?.kill();
    _csduProcess?.kill();
    _scheduleTimer?.cancel();
    _stallTimer?.cancel();
    _logScroll.dispose();
    if (widget.minimized == null) _minimized.dispose();
    super.dispose();
  }

  /// The log's height while its bar is dragged; saved on release.
  double? _logHeight;

  /// Where a drag of the bar began: the pointer and the log's height then.
  double? _dragFromY;
  double _dragFromHeight = 0;
  bool _barHot = false;
  final _logBarKey = GlobalKey();

  /// Drag to make the log taller or shorter. A raw pointer, measured from
  /// where the drag began, so the bar moves at once and keeps under the
  /// pointer instead of lagging or drifting.
  Widget _logResizeBar(ThemeData theme, AppStateProvider p) {
    final active = _barHot || _dragFromY != null;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeRow,
      onEnter: (_) => setState(() => _barHot = true),
      onExit: (_) => setState(() => _barHot = false),
      child: Listener(
        key: const ValueKey('deploy_build_log_resize'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => setState(() {
          _dragFromY = e.position.dy;
          _dragFromHeight = _logHeight ?? p.deployLogHeight;
        }),
        onPointerMove: (e) {
          final from = _dragFromY;
          if (from == null) return;
          setState(() => _logHeight =
              (_dragFromHeight + e.position.dy - from).clamp(100.0, 2000.0));
          // Scroll the window along, so the bar stays in sight.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final c = _logBarKey.currentContext;
            if (c != null && c.mounted) {
              Scrollable.ensureVisible(c,
                  alignmentPolicy:
                      ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
            }
          });
        },
        onPointerUp: (_) => _endLogDrag(p),
        onPointerCancel: (_) => _endLogDrag(p),
        child: SizedBox(
          key: _logBarKey,
          height: 20,
          width: double.infinity,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: active ? 72 : 48,
              height: active ? 6 : 4,
              decoration: BoxDecoration(
                color: active
                    ? theme.colorScheme.primary
                    : theme.colorScheme.outline,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _endLogDrag(AppStateProvider p) {
    setState(() => _dragFromY = null);
    final h = _logHeight;
    if (h != null && h != p.deployLogHeight) p.setDeployLogHeight(h);
  }

  Future<String?> _pickWhereUsed(String title) async {
    final picked = await pickFilesCompat(
      dialogTitle: title,
      initialDirectory: _root.isEmpty ? null : _root,
      type: FileType.custom,
      allowedExtensions: const ['csv'],
    );
    return picked?.files.single.path;
  }

  /// A sheet for [alias], warning when its name is not the one the program
  /// reads for that panel. Null if nothing was picked.
  Future<String?> _pickWhereUsedFor(String alias, String title) async {
    while (true) {
      final f = await _pickWhereUsed(title);
      if (f == null || !mounted) return null;
      final why = whereUsedNameProblem(f, alias);
      if (why == null) return f;
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const ValueKey('csdu_where_used_name_warning'),
          icon: const Icon(Icons.warning_amber),
          title: const Text('That sheet will not be read'),
          content: Text(
            '$why.\n\nThe program finds each touch panel\'s sheet by its '
            'name: the panel\'s alias from the room\'s JSON, then '
            '$kWhereUsedSuffix. Rename the file to '
            '${whereUsedNameFor(alias)}, or choose another.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('cancel'),
              child: const Text('Cancel'),
            ),
            TextButton(
              key: const ValueKey('csdu_where_used_use_anyway'),
              onPressed: () => Navigator.of(ctx).pop('use'),
              child: const Text('Use it anyway'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop('again'),
              child: const Text('Choose another'),
            ),
          ],
        ),
      );
      if (choice == 'use') return f;
      if (choice != 'again') return null;
    }
  }

  /// Every touch panel alias in the template's rooms.
  List<String> _allAliases() => {
        for (final r in _rooms)
          for (final pn in touchPanelsOf(_projectOf(r))) pn.alias,
      }.toList()
        ..sort();

  /// Which panel a sheet is for: asked only when there is a choice.
  Future<String?> _askAlias(List<String> aliases) async {
    if (aliases.isEmpty) return null;
    if (aliases.length == 1) return aliases.single;
    return showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Which touch panel is the sheet for?'),
        children: [
          for (final a in aliases)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(a),
              child: Text(a),
            ),
        ],
      ),
    );
  }

  /// Which WhereUsed sheets go out: one per touch panel for all rooms,
  /// changed per room.
  Widget _whereUsedRow(ThemeData theme) {
    final small = theme.textTheme.bodySmall;
    final p = context.read<AppStateProvider>();
    final all = _whereUsedAll;
    final changed = _whereUsedRoom.length;
    final problems = [
      for (final r in _rooms.where(_picked.contains)) ..._whereUsedProblems(r),
    ];
    return Padding(
      padding: const EdgeInsets.only(left: 16, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'One sheet per touch panel, named <alias>$kWhereUsedSuffix. '
                'All rooms: ${all.isEmpty ? 'each room\'s own' : [
                    for (final e in all.entries)
                      '${e.key} ${path.basename(e.value)}',
                  ].join(', ')}'
                '${changed == 0 ? '' : ' ($changed changed per room)'}',
                style: small,
              ),
              TextButton(
                key: const ValueKey('csdu_where_used_all'),
                onPressed: _busy
                    ? null
                    : () async {
                        final alias = await _askAlias(_allAliases());
                        if (alias == null || !mounted) return;
                        final f = await _pickWhereUsedFor(
                            alias, '$alias WhereUsed sheet for every room');
                        if (f == null || !mounted) return;
                        await p.setDeployWhereUsedAll(alias, f);
                        if (mounted) setState(() {});
                      },
                child: const Text('Choose for all'),
              ),
              if (all.isNotEmpty)
                TextButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          for (final a in all.keys.toList()) {
                            await p.setDeployWhereUsedAll(a, null);
                          }
                          if (mounted) setState(() {});
                        },
                  child: const Text('Use each room\'s own'),
                ),
              TextButton(
                key: const ValueKey('csdu_where_used_lookup'),
                onPressed: _rooms.isEmpty ? null : _whereUsedLookup,
                child: const Text('Look up...'),
              ),
              TextButton(
                key: const ValueKey('csdu_where_used_rooms'),
                onPressed: _busy || _picked.isEmpty ? null : _whereUsedPerRoom,
                child: const Text('Per room...'),
              ),
            ],
          ),
          for (final x in problems)
            Text(
              x,
              key: ValueKey('csdu_where_used_problem_$x'),
              style: small?.copyWith(color: theme.colorScheme.error),
            ),
        ],
      ),
    );
  }

  /// Where [room]'s python and sheets are read from: its build, else the
  /// template's base.
  String _lookupDir(String room) {
    final built = _copiedTo[room] ??
        path.join(_dest(context.read<AppStateProvider>()), room);
    return Directory(path.join(built, 'src', 'ui')).existsSync()
        ? built
        : path.join(_root, 'base', 'assets');
  }

  /// Look up a control by ID or name in a room's python and one of its
  /// touch panels' WhereUsed sheet.
  Future<void> _whereUsedLookup() async {
    var room = _rooms.firstWhere(_picked.contains, orElse: () => _rooms.first);
    String? panel;
    String? type;
    final query = TextEditingController();
    var result = <String>[];
    var from = '';
    var panels = <String>[];
    void run(void Function(void Function()) refresh) {
      final dir = _lookupDir(room);
      final sheets = _panelSheets(room);
      panels = sheets.keys.toList();
      if (!panels.contains(panel)) panel = panels.firstOrNull;
      final sheet = panel == null
          ? whereUsedSheetFor('', _sentWhereUsed(room, _projectOf(room)))
          : sheets[panel] ?? '';
      refresh(() {
        from = '${path.basename(dir) == 'assets' ? 'Template base' : 'Build'}: '
            '$dir${sheet.isEmpty ? '\nNo WhereUsed sheet' : '\nSheet: $sheet'}';
        result = query.text.trim().isEmpty
            ? const []
            : describeControl(
                query.text,
                type: type,
                sheet: sheet.isEmpty ? const [] : readWhereUsed(sheet),
                sheetName: sheet.isEmpty ? 'no sheet' : path.basename(sheet),
                ui: readUiNames(dir),
              );
      });
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final theme = Theme.of(ctx);
          if (from.isEmpty) run(refresh);
          return AlertDialog(
            key: const ValueKey('csdu_where_used_lookup_dialog'),
            title: Row(
              children: [
                const Expanded(child: Text('WhereUsed look-up')),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            content: SizedBox(
              width: 680,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      DropdownButton<String>(
                        value: room,
                        items: [
                          for (final r in _rooms)
                            DropdownMenuItem(value: r, child: Text(r)),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          room = v;
                          run(refresh);
                        },
                      ),
                      if (panels.length > 1)
                        DropdownButton<String>(
                          key: const ValueKey('csdu_where_used_panel'),
                          value: panel,
                          items: [
                            for (final a in panels)
                              DropdownMenuItem(value: a, child: Text(a)),
                          ],
                          onChanged: (v) {
                            panel = v;
                            run(refresh);
                          },
                        ),
                      DropdownButton<String?>(
                        value: type,
                        items: [
                          const DropdownMenuItem(
                              value: null, child: Text('Any type')),
                          for (final t in [
                            'Button', 'Label', 'Level', 'Slider', 'Knob',
                          ])
                            DropdownMenuItem(value: t, child: Text(t)),
                        ],
                        onChanged: (v) {
                          type = v;
                          run(refresh);
                        },
                      ),
                    ],
                  ),
                  TextField(
                    key: const ValueKey('csdu_where_used_query'),
                    controller: query,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'ID or name',
                      hintText: '131 or Btn_Main_SwitchCam',
                    ),
                    onChanged: (_) => run(refresh),
                  ),
                  const SizedBox(height: 8),
                  if (from.isNotEmpty)
                    Text(from, style: theme.textTheme.bodySmall),
                  const SizedBox(height: 8),
                  SelectableText(
                    result.join('\n'),
                    key: const ValueKey('csdu_where_used_result'),
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontFamily: 'monospace'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    query.dispose();
  }

  /// The picked rooms' touch panels, each with the sheet it would send and a
  /// way to change it.
  Future<void> _whereUsedPerRoom() async {
    final p = context.read<AppStateProvider>();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final theme = Theme.of(ctx);
          List<Widget> roomTiles(String r) {
            final project = _projectOf(r);
            final panels = touchPanelsOf(project);
            final sheets = _panelSheets(r, project: project);
            if (panels.isEmpty) {
              return [
                ListTile(
                  dense: true,
                  title: Text(r),
                  subtitle: Text('No touch panel in ${path.basename(project)}'),
                ),
              ];
            }
            return [
              for (final pn in panels)
                () {
                  final key = '$r/${pn.alias}';
                  final own = _whereUsedRoom[key];
                  final sheet = sheets[pn.alias];
                  final why =
                      sheet == null ? null : whereUsedNameProblem(sheet, pn.alias);
                  final source = sheet == null
                      ? 'none found'
                      : '${path.basename(sheet)} (${own != null ? 'this room' : _whereUsedAll[pn.alias] != null ? 'all rooms' : sheet.contains('${path.separator}base${path.separator}') ? 'template base' : 'room'})';
                  return ListTile(
                    key: ValueKey('csdu_where_used_$key'),
                    dense: true,
                    title: Text('$r  ${pn.alias}'
                        '${pn.layout.isEmpty ? '' : '  (${pn.layout})'}'),
                    subtitle: Text(
                      why == null && sheet != null
                          ? source
                          : '$source\n${why ?? 'needs ${whereUsedNameFor(pn.alias)}'}',
                      style: why == null && sheet != null
                          ? null
                          : TextStyle(color: theme.colorScheme.error),
                    ),
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        TextButton(
                          onPressed: () async {
                            final f = await _pickWhereUsedFor(
                                pn.alias, '${pn.alias} WhereUsed sheet for $r');
                            if (f == null || !mounted) return;
                            await p.setDeployWhereUsedRoom(r, pn.alias, f);
                            if (mounted) setState(() {});
                            refresh(() {});
                          },
                          child: const Text('Change'),
                        ),
                        if (own != null)
                          TextButton(
                            onPressed: () {
                              p.setDeployWhereUsedRoom(r, pn.alias, null);
                              setState(() {});
                              refresh(() {});
                            },
                            child: const Text('Reset'),
                          ),
                      ],
                    ),
                  );
                }(),
            ];
          }

          return AlertDialog(
            title: const DialogTitle(Text('WhereUsed sheet per touch panel')),
            content: SizedBox(
              width: 640,
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final r in _rooms.where(_picked.contains))
                    ...roomTiles(r),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _setRoot(String root) {
    _root = root;
    _rooms = root.isEmpty ? const [] : templateRooms(root);
    _picked.removeWhere((r) => !_rooms.contains(r));
    final p = context.read<AppStateProvider>();
    _openRoom = templateRoomOf(p.currentConfigPath, _root);
    if (_openRoom.isEmpty) _openRoom = templateRoomFor(_roomCode, _rooms);
    // Not here: look for the open room in the templates beside this one.
    _otherTemplates = _openRoom.isNotEmpty || _roomCode.isEmpty
        ? const []
        : templatesWithRoom(_roomCode, {
            ?controlScriptRootOf(p.currentConfigPath),
            _root,
            p.deployTemplatePath,
          }).where((t) => !path.equals(t.root, _root)).toList();
  }

  /// Where built rooms go to be sent out: this room's own folder, else the
  /// last one picked, else the template's dist.
  String _dest(AppStateProvider p) {
    final forRoom = p.deployFoldersByRoom[_roomCode]?['output'] ?? '';
    if (forRoom.isNotEmpty) return forRoom;
    return p.deployOutputPath.isNotEmpty
        ? p.deployOutputPath
        : path.join(_root, 'dist');
  }

  /// Switches to [root] and remembers it, for this room too.
  Future<void> _useRoot(AppStateProvider p, String root) async {
    setState(() {
      _setRoot(root);
      if (_rooms.contains(_openRoom)) _picked.add(_openRoom);
    });
    await p.updateSetting('deployTemplatePath', root);
    await p.setDeployFoldersForRoom(_roomCode, template: root);
  }

  Future<void> _pickRoot(AppStateProvider p) async {
    final dir = await getDirectoryPathCompat(
      dialogTitle: 'The ControlScript template folder (with local_build.py)',
      initialDirectory: _root.isEmpty ? null : _root,
    );
    if (dir == null || !mounted) return;
    if (!isControlScriptRoot(dir)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('That folder has no local_build.py and rooms folder.'),
      ));
      return;
    }
    await _useRoot(p, dir);
  }

  Future<void> _pickDest(AppStateProvider p) async {
    final dir = await getDirectoryPathCompat(
      dialogTitle: 'Where built rooms are copied to send out',
      initialDirectory: _dest(p),
    );
    if (dir == null || !mounted) return;
    final isDist =
        _root.isNotEmpty && path.equals(dir, path.join(_root, 'dist'));
    await p.updateSetting('deployOutputPath', isDist ? '' : dir);
    await p.setDeployFoldersForRoom(_roomCode, output: isDist ? '' : dir);
    setState(() {});
  }

  void _line(String line) {
    if (!mounted) return;
    // While deploying, every line says when it happened.
    if (_deploying) {
      final t = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      line = '${two(t.hour)}:${two(t.minute)}:${two(t.second)} $line';
    }
    setState(() => _log.add(line));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logScroll.hasClients) {
        _logScroll.jumpTo(_logScroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _build(AppStateProvider p, {bool keepLog = false}) async {
    final rooms = _rooms.where(_picked.contains).toList();
    final root = _root;
    final dest = _dest(p);
    setState(() {
      _running = true;
      _buildRooms = rooms;
      if (!keepLog) _log.clear();
      _results = const {};
      _copiedTo.clear();
      _extras.clear();
      _builtReports.clear();
      _copyError = '';
    });
    _logMismatches([for (final r in rooms) ..._roomMismatches(p, r)]);
    AppLogger.logInfo('Build for deployment: ${rooms.join(', ')} in $root');
    int code;
    try {
      code = await widget.runner(
        root,
        localBuildArgs(rooms, prune: _prune, skipCheck: _skipCheck),
        _line,
        (proc) => _process = proc,
      );
    } catch (e, stack) {
      AppLogger.logError('Build for deployment failed to run', e, stack);
      _line('Could not run $kLocalBuildScript: $e');
      code = -1;
    }
    _process = null;
    if (!mounted) return;
    final results = parseLocalBuild(
      _log.join('\n'),
      rooms,
      code,
      skipCheck: _skipCheck,
    );
    for (final r in rooms) {
      if (results[r] == RoomBuildStatus.failed) continue;
      final report = reportBuiltRoom(path.join(root, 'dist', r));
      if (report == null) continue;
      _builtReports[r] = report;
      report.lines(r).forEach(_line);
    }
    for (final r in rooms) {
      if (!results[r]!.shippable) continue;
      _extras[r] = extraRootFiles(path.join(root, 'dist', r));
      try {
        _copiedTo[r] = await copyBuiltRoom(root, r, dest);
      } catch (e, stack) {
        AppLogger.logError('Copy of built $r to $dest failed', e, stack);
        _copyError = 'Couldn\'t copy $r to $dest: $e';
      }
    }
    AppLogger.logInfo('Build for deployment done (exit $code): '
        '${results.entries.map((e) => '${e.key} ${e.value.name}').join(', ')}');
    if (!mounted) return;
    setState(() {
      _running = false;
      _results = results;
    });
  }

  /// The picked rooms' built project descriptors in the distribution folder,
  /// in room order: what Deploy with CSDU sends. Rooms with no build there
  /// are left out.
  Map<String, String> _deployProjects(AppStateProvider p) {
    final dest = _dest(p);
    return {
      for (final r in _rooms.where(_picked.contains))
        r: ?csduProjectFile(path.join(dest, r)),
    };
  }

  /// One output line of [room]'s CSDU run, for the log.
  static final _csduMessageLine = RegExp(r'\] CSDU [^:\s]+: ');

  /// A line [_csduLogLine] made from one of CSDU's own messages.
  static bool _isCsduMessage(String line) => _csduMessageLine.hasMatch(line);

  /// The log as shown: CSDU's messages only if asked for. Saved logs keep all.
  List<String> _shownLog(AppStateProvider p) => p.deployShowCsduMessages
      ? _log
      : _log.where((l) => !_isCsduMessage(l)).toList();

  String _csduLogLine(String room, String raw) => switch (CsduLine.parse(raw)) {
    CsduStep(:final text) => '[$room] $text',
    CsduMessage(:final severity, :final message) =>
      '[$room] CSDU $severity: $message',
    CsduResult(:final text) => '[$room] => $text',
    CsduText(:final text) => '[$room] $text',
  };

  /// Asks before anything goes to the processors: [rooms] by name, and
  /// whether they are built first ([build]).
  Future<bool> _confirmDeploy(
    List<String> rooms, {
    bool build = false,
    Map<String, String> where = const {},
    DateTime? at,
    List<String> plan = const [],
  }) async {
    final what = rooms.length == 1 ? rooms.single : '${rooms.length} rooms';
    final listed = [
      for (final r in rooms) where[r] == null ? r : '$r (${where[r]})',
    ].join(', ');
    final problems = _csduSendWhereUsed
        ? [for (final r in rooms) ..._whereUsedProblems(r)]
        : const <String>[];
    final found = [
      for (final r in rooms)
        ..._roomMismatches(context.read<AppStateProvider>(), r),
    ];
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('csdu_deploy_confirm'),
        title: Text('${build ? 'Build and deploy' : 'Deploy'} $what'
            '${at == null ? '' : ' on ${_when(at)}'}?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (plan.isNotEmpty) ...[
                const Text('Scheduled:',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                for (final x in plan) Text(x),
                const SizedBox(height: 12),
              ],
        Text(
          '${build ? 'Each room is built first; the ones that build and pass '
                    'their check then go out. ' : ''}'
          'The ControlScript Deployment Utility will send '
          '${_csduCodeOnly ? 'the code' : 'the whole project'} of each '
          'room to its processors, one room after another, and restart '
          'their programs:\n\n$listed\n\n'
          '${_rootFilesWhat.isEmpty ? '' : '${_rootFilesWhat[0].toUpperCase()}${_rootFilesWhat.substring(1)} go${_csduSendConfig && _csduSendWhereUsed ? '' : 'es'} to each processor first. '}'
          '${_csduCheckLogs ? 'Afterwards each processor\'s program and debug '
                    'logs are read for errors. ' : ''}'
          '${_csduRetryStalled ? 'A room CSDU stalls on is checked and, if its '
                    'program is not running, tried once more with debug '
                    'logging on. ' : ''}'
          '${_csduBackground ? 'CSDU runs out of sight, so you can keep using '
                    'the PC; problems show as Windows notifications.' : 'Leave CSDU alone while it runs.'}',
        ),
              if (found.isNotEmpty) ...[
                const SizedBox(height: 12),
                _mismatchList(ctx, found),
              ],
              if (problems.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  'WhereUsed sheets the program will not read:',
                  key: const ValueKey('csdu_confirm_where_used_problems'),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Theme.of(ctx).colorScheme.error,
                  ),
                ),
                for (final x in problems)
                  Text(x,
                      style:
                          TextStyle(color: Theme.of(ctx).colorScheme.error)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('csdu_deploy_confirm_go'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(build ? 'Build and deploy' : 'Deploy'),
          ),
        ],
      ),
    );
    return go == true && mounted;
  }

  /// The queue in one go: asks once, builds the picked rooms, then deploys
  /// through CSDU the ones that built and passed (or skipped) their check
  /// and were copied to the distribution folder.
  Future<void> _buildAndDeploy(AppStateProvider p,
      {bool confirmed = false, bool keepLog = false}) async {
    final rooms = _rooms.where(_picked.contains).toList();
    if (rooms.isEmpty ||
        !confirmed &&
            !await _confirmDeploy(rooms, build: true, where: _where(p, rooms))) {
      return;
    }
    await _build(p, keepLog: keepLog);
    if (!mounted) return;
    final projects = {
      for (final r in rooms)
        if ((_results[r]?.shippable ?? false) && _copiedTo[r] != null)
          r: ?csduProjectFile(_copiedTo[r]!),
    };
    final left = rooms.where((r) => !projects.containsKey(r)).toList();
    if (left.isNotEmpty) {
      _line('Not deployed (no shippable build): ${left.join(', ')}');
    }
    if (projects.isEmpty) return;
    await _deploy(p,
        dryRun: false, projects: projects, keepLog: true, checked: true);
  }

  /// Sends [projects] (by default the picked rooms' builds) to their
  /// processors through CSDU, one room after another. A real deployment asks
  /// first unless [projects] were already confirmed; [dryRun] only loads each
  /// project in CSDU.
  Future<void> _deploy(
    AppStateProvider p, {
    required bool dryRun,
    Map<String, String>? projects,
    bool keepLog = false,
    bool checked = false,
  }) async {
    final confirmed = projects != null;
    projects ??= _deployProjects(p);
    if (projects.isEmpty) return;
    if (!dryRun &&
        !confirmed &&
        !await _confirmDeploy(
          projects.keys.toList(),
          where: _where(p, projects.keys),
        )) {
      return;
    }
    if (!await _clearCsduBeforeRun() || !mounted) return;
    setState(() {
      _deploying = true;
      _stopDeploy = false;
      _deployWasDryRun = dryRun;
      _deployResults.clear();
      _logFindings.clear();
      _hiddenCsduLeft = false;
      _queue = projects!.keys.toList();
      _stage
        ..clear()
        ..addAll({for (final r in _queue) r: _RoomStage.queued});
      _csduMsgs.clear();
      _logLeft.clear();
      _pauseFor = '';
      _pauseLeft = 0;
      if (!keepLog) _log.clear();
    });
    // Built just now: the build already said.
    if (!checked) {
      _logMismatches([for (final r in projects.keys) ..._roomMismatches(p, r)]);
    }
    // Log checks run beside the next room; the queue waits for them at the
    // end.
    final logChecks = <Future<void>>[];
    final background = _csduBackground;
    if (background) _csduBefore = await widget.csduPids();
    final sftp = widget.processorFiles ??
        SftpProcessorFiles(username: p.sftpUsername, port: p.effectiveSftpPort);
    final startedAt = <String, DateTime>{};
    // Each real deployment gets a folder of its own, by date: the whole
    // run's log and summary, and a folder per room with its deploy.log and
    // the logs pulled from its processor.
    final runStarted = DateTime.now();
    _runDir = null;
    if (!dryRun) {
      final dir = path.join(_dest(p), 'deployments', deploymentStamp(runStarted));
      try {
        await Directory(dir).create(recursive: true);
        _runDir = dir;
      } catch (e) {
        _line('Could not make the deployment folder $dir: $e');
      }
    }
    AppLogger.logInfo(
      '${dryRun ? 'CSDU dry run' : 'CSDU deploy'}'
      '${_csduCodeOnly ? ' (code only)' : ''}: ${projects.keys.join(', ')}',
    );
    final base = background ? widget.csduBackgroundRunner : widget.csduRunner;
    // Each room ends with its helper, or as a stall when CSDU goes quiet.
    Future<int> watched(
      String project, {
      required bool codeOnly,
      required bool dryRun,
      required void Function(String line) onLine,
      required void Function(Process process) started,
    }) {
      final end = _stallEnd = Completer<int>();
      _stallLimit = widget.stallAfter;
      _stallAskedAt = null;
      _lastNews = DateTime.now();
      _lastNewsText = '';
      final run = base(project,
          codeOnly: codeOnly,
          dryRun: dryRun,
          onLine: onLine,
          started: started);
      return Future.any([run, end.future]).whenComplete(() {
        if (!end.isCompleted) end.complete(0);
      });
    }

    _startStallWatch();
    _debugRooms.clear();
    _notRunning.clear();
    Future<Map<String, CsduDeployStatus>> runQueue(
            Map<String, String> queue) =>
        deployRoomsWithCsdu(
      queue,
      runner: watched,
      codeOnly: _csduCodeOnly,
      dryRun: dryRun,
      stopOnFailure: _csduStopOnFailure,
      onLine: (room, l) {
        final end = _stallEnd;
        // A stopped room's helper may still be talking; it no longer counts.
        if (end != null && end.isCompleted && _watchRoom == room) {
          return;
        }
        if (mounted) {
          setState(() {
            switch (CsduLine.parse(l)) {
              case CsduStep(:final text):
                if (text.startsWith('Deploying')) {
                  _stage[room] = _RoomStage.deploying;
                  _watchRoom = room;
                  _heard(room, text);
                } else if (_stage[room] == _RoomStage.queued ||
                    _stage[room] == _RoomStage.sending) {
                  _stage[room] = _RoomStage.loading;
                }
              case CsduMessage(:final message):
                if (_stage[room] == _RoomStage.deploying) {
                  _csduMsgs[room] = (_csduMsgs[room] ?? 0) + 1;
                  _heard(room, message);
                }
              default:
            }
          });
        }
        _line(_csduLogLine(room, l));
      },
      onRoom: (room, s) {
        if (mounted) {
          setState(() {
            _deployResults[room] = s;
            _stage[room] = switch (s) {
              CsduDeployStatus.deployed when _csduCheckLogs && !dryRun =>
                _RoomStage.logWait,
              CsduDeployStatus.skipped || CsduDeployStatus.stopped =>
                _RoomStage.skipped,
              _ when s.ok => _RoomStage.done,
              _ => _RoomStage.failed,
            };
          });
        }
        _saveRoomLog(room);
        if (!s.ok &&
            s != CsduDeployStatus.skipped &&
            s != CsduDeployStatus.stopped) {
          unawaited(widget.notify('$room was not deployed', s.label));
        }
        // What Windows logged about CSDU while it ran.
        if (const {
          CsduDeployStatus.failed,
          CsduDeployStatus.needsInput,
          CsduDeployStatus.timedOut,
          CsduDeployStatus.stalled,
          CsduDeployStatus.notRun,
          CsduDeployStatus.busy,
        }.contains(s)) {
          logChecks.add(_windowsLogFor(room, startedAt[room] ?? runStarted));
        }
        // CSDU gave up partway: see from the processor's logs whether the
        // project loaded anyway, while the queue goes on.
        final project = queue[room];
        if (s == CsduDeployStatus.stalled && !dryRun && project != null) {
          logChecks.add(_stateCheck(p, sftp, room, project,
              _quietSince[room] ?? DateTime.now()));
        }
      },
      started: (proc) => _csduProcess = proc,
      shouldStop: () => _stopDeploy || !mounted,
      before: (room, project) async {
        startedAt[room] = DateTime.now();
        final debug = _debugRooms.contains(room);
        final what = debug
            ? 'config.json with debug logging on'
                '${_csduSendWhereUsed ? ' and the WhereUsed sheet' : ''}'
            : _rootFilesWhat;
        if (what.isEmpty) return true;
        if (mounted) setState(() => _stage[room] = _RoomStage.sending);
        final target = processorForRoom(p.processors, room);
        if (target == null || target.ip.isEmpty) {
          _line('[$room] Not in processors.json (or no IP there): cannot send '
              '$what');
          return false;
        }
        _line('[$room] Sending $what to ${target.ip}');
        if (_csduSendWhereUsed) {
          for (final x in _whereUsedProblems(room, project: project)) {
            _line('[$room] WhereUsed warning: $x');
          }
        }
        var config = rootFilesFor(path.dirname(project), _root).config;
        if (debug && config != null) {
          config = await debugConfigCopy(
            config,
            path.join(_runDir ?? path.dirname(project), room, 'debug_config'),
          );
          if (config == null) {
            _line('[$room] Could not turn on debug logging in config.json');
          }
        }
        return pushRootFiles(
          sftp,
          target,
          RootFiles(config, _sentWhereUsed(room, project)),
          onLine: (l) => _line('[$room] $l'),
          config: _csduSendConfig || debug,
          whereUsed: _csduSendWhereUsed,
        );
      },
      // The log check runs on its own, so the next room goes out meanwhile.
      after: (room, project) async {
        if (!_csduCheckLogs) return;
        logChecks.add(_logCheck(p, sftp, room, project, startedAt[room]));
      },
      between: (next) async {
        if (widget.roomPause <= Duration.zero) return;
        _line('Waiting ${widget.roomPause.inSeconds} s before $next');
        await _countdown(widget.roomPause, (left) {
          if (mounted) {
            setState(() {
              _pauseFor = left > 0 ? next : '';
              _pauseLeft = left;
            });
          }
        });
      },
    );
    final results = await runQueue(projects);
    // CSDU was busy (or open on the desktop) and the queue halted on it:
    // close CSDU and send those rooms and the ones skipped after them again.
    final blocked = results.values.any((s) =>
        s == CsduDeployStatus.busy || s == CsduDeployStatus.csduOpen);
    if (blocked && !_stopDeploy && mounted) {
      final again = [
        for (final e in results.entries)
          if (e.value == CsduDeployStatus.busy ||
              e.value == CsduDeployStatus.csduOpen ||
              e.value == CsduDeployStatus.skipped)
            e.key,
      ];
      final procs = await widget.csduProcs();
      final close = !mounted
          ? false
          : await _askOrDo(
              key: const ValueKey('csdu_busy_retry'),
              title: 'CSDU was busy',
              text: 'CSDU was busy${procs.isEmpty ? '' : ' (${describeCsdu(procs)})'}, '
                  'so ${again.join(', ')} didn\'t go out. Close CSDU and try '
                  '${again.length == 1 ? 'it' : 'them'} again '
                  'in ${widget.csduRetryWait.inSeconds} s?',
              yes: 'Close CSDU and try again',
              no: 'Leave it',
            );
      if (close == true && mounted && !_stopDeploy) {
        await _killAllCsdu('it was busy');
        _line('Trying again in ${widget.csduRetryWait.inSeconds} s: '
            '${again.join(', ')}');
        if (await _countdown(widget.csduRetryWait, (left) {
          if (mounted) {
            setState(() {
              _pauseFor = again.first;
              _pauseLeft = left;
            });
          }
        })) {
          if (mounted) {
            setState(() {
              _pauseFor = '';
              _pauseLeft = 0;
              for (final r in again) {
                _stage[r] = _RoomStage.queued;
                _deployResults.remove(r);
              }
            });
          }
          results.addAll(
              await runQueue({for (final r in again) r: projects[r]!}));
        }
      }
    }
    // CSDU stalled and the program is not running: one more try each, with
    // the program's debug logging on, once their room checks are in.
    final stalled = [
      for (final e in results.entries)
        if (e.value == CsduDeployStatus.stalled) e.key,
    ];
    if (_csduRetryStalled && !dryRun && stalled.isNotEmpty && !_stopDeploy) {
      await Future.wait(logChecks);
      final again = stalled.where(_notRunning.contains).toList();
      if (again.isNotEmpty && mounted && !_stopDeploy) {
        _line('Trying again with debug logging on: ${again.join(', ')}');
        _debugRooms.addAll(again);
        setState(() {
          for (final r in again) {
            _stage[r] = _RoomStage.queued;
            _deployResults.remove(r);
          }
        });
        results.addAll(await runQueue({for (final r in again) r: projects[r]!}));
        _debugRooms.clear();
      }
    }
    _endStallWatch();
    _csduProcess = null;
    if (logChecks.isNotEmpty) {
      _line('Waiting for the last log check${logChecks.length == 1 ? '' : 's'} to finish');
      await Future.wait(logChecks);
    }
    if (background) await _closeBackgroundCsdu(results);
    _saveRun(p, results, runStarted, codeOnly: _csduCodeOnly, background: background);
    if (!dryRun) {
      final ok = results.values.where((s) => s.ok).length;
      final logIssues = _logFindings.values.where((f) => !f.clean).length;
      final bad = results.length - ok;
      unawaited(widget.notify(
        bad == 0 && logIssues == 0
            ? 'Deployment finished'
            : 'Deployment finished with problems',
        '$ok of ${results.length} room${results.length == 1 ? '' : 's'} '
        'deployed${bad == 0 ? '' : ', $bad not'}'
        '${logIssues == 0 ? '' : ', $logIssues with log problems'}.',
      ));
    }
    AppLogger.logInfo(
      'CSDU ${dryRun ? 'dry run' : 'deploy'} done: '
      '${results.entries.map((e) => '${e.key} ${e.value.name}').join(', ')}',
    );
    if (!mounted) return;
    setState(() {
      _deploying = false;
    });
  }

  void _stopDeploying() {
    setState(() => _stopDeploy = true);
    _csduProcess?.kill();
    stopCsduBackgroundHelper();
  }

  /// Where each room deploys, from processors.json, for the confirmation.
  Map<String, String> _where(AppStateProvider p, Iterable<String> rooms) => {
    for (final r in rooms)
      if (processorForRoom(p.processors, r) case final t?)
        if (t.ip.isNotEmpty) r: t.ip,
  };

  /// [room]'s log check as one job: waits, reads, shows and notifies.
  Future<void> _logCheck(
    AppStateProvider p,
    ProcessorFiles sftp,
    String room,
    String project,
    DateTime? since,
  ) async {
    LogFindings? f;
    try {
      f = await _checkLogs(p, sftp, room, project, since);
    } catch (e) {
      f = LogFindings(problem: '$e');
    }
    if (!mounted) return;
    setState(() {
      if (f != null) _logFindings[room] = f;
      _stage[room] = _RoomStage.done;
    });
    if (f == null) return;
    _line('[$room] ${f.summary}');
    for (final e in f.errors.take(5)) {
      _line('[$room]   $e');
    }
    // Each WhereUsed "not found", looked up in the sheet that was sent.
    final explained = explainWhereUsed(
      f.errors,
      _sentWhereUsed(room, project),
      ui: readUiNames(path.dirname(project)),
    );
    if (explained.isNotEmpty) {
      _line('[$room] WhereUsed check:');
      for (final x in explained) {
        _line('[$room]   $x');
      }
    }
    _saveRoomLog(room);
    if (!f.clean) {
      unawaited(widget.notify(
        '$room deployed - check its logs',
        f.errors.isEmpty ? f.summary : '${f.summary}. ${f.errors.first}',
      ));
    }
  }

  /// The WhereUsed sheets [room] sends to its processor: one per touch panel
  /// in its JSON, or with no panels there, every sheet found as before.
  List<String> _sentWhereUsed(String room, String project) {
    if (touchPanelsOf(project).isEmpty) {
      return rootFilesFor(path.dirname(project), _root).whereUsed;
    }
    return _panelSheets(room, project: project)
        .values
        .nonNulls
        .toSet()
        .toList();
  }

  /// After a stall: waits, reads [room]'s logs and says whether its program
  /// looks to be running (written to since [quietSince]) or not.
  Future<void> _stateCheck(
    AppStateProvider p,
    ProcessorFiles sftp,
    String room,
    String project,
    DateTime quietSince,
  ) async {
    if (mounted) setState(() => _stage[room] = _RoomStage.logWait);
    LogFindings? f;
    try {
      f = await _checkLogs(p, sftp, room, project, quietSince);
    } catch (e) {
      f = LogFindings(problem: '$e');
    }
    if (!mounted) return;
    setState(() {
      if (f != null) _logFindings[room] = f;
      _stage[room] = _RoomStage.failed;
    });
    if (f == null) return;
    final state = roomStateAfterStall(f, quietSince);
    if (!roomLooksRunning(f, quietSince)) _notRunning.add(room);
    _line('[$room] Room check: $state');
    for (final e in f.errors.take(5)) {
      _line('[$room]   $e');
    }
    _saveRoomLog(room);
    unawaited(widget.notify('$room: room check after CSDU stalled', state));
  }

  /// Waits [DeployBuildDialog.logWait] for [room]'s program to start (Stop
  /// ends the wait), then reads its logs written since [since].
  Future<LogFindings?> _checkLogs(
    AppStateProvider p,
    ProcessorFiles sftp,
    String room,
    String project,
    DateTime? since,
  ) async {
    final target = processorForRoom(p.processors, room);
    if (target == null || target.ip.isEmpty) {
      return const LogFindings(problem: 'the room is not in processors.json');
    }
    _line('[$room] Waiting ${widget.logWait.inSeconds} s for the program to '
        'start, then reading its logs');
    final waited = await _countdown(widget.logWait, (left) {
      if (mounted) setState(() => _logLeft[room] = left);
    });
    if (!waited) return null;
    if (mounted) setState(() => _stage[room] = _RoomStage.readingLogs);
    // Beside the room's deploy.log in this deployment's folder.
    final dir = _runDir == null
        ? path.join(path.dirname(project), 'logs', deploymentStamp(since ?? DateTime.now()))
        : path.join(_runDir!, room);
    final from = since ?? DateTime.now().subtract(widget.logWait);
    final max = _csduCodeOnly ? widget.logWaitCodeOnly : widget.logWaitMax;
    var elapsed = widget.logWait;
    while (true) {
      final f = await checkProcessorLogs(sftp, target, from, dir,
          onLine: (l) => _line('[$room] $l'));
      if (f.problem == null && f.running) {
        _line('[$room] The program says it is running');
      } else if (f.crashed) {
        _line('[$room] The program stopped on an error');
      }
      // Not running yet, and no error that ends it: a GUI still syncing.
      if (f.settled ||
          elapsed >= max ||
          widget.logRecheck <= Duration.zero ||
          !mounted) {
        if (!f.settled && f.problem == null) {
          _line('[$room] The program had not said it was running after '
              '${_clock(elapsed)}');
        }
        return f;
      }
      _line('[$room] The program is not running yet; reading the logs again '
          'in ${widget.logRecheck.inSeconds} s');
      if (mounted) setState(() => _stage[room] = _RoomStage.logWait);
      if (!await _countdown(widget.logRecheck, (left) {
        if (mounted) setState(() => _logLeft[room] = left);
      })) {
        return f;
      }
      elapsed += widget.logRecheck;
      if (mounted) setState(() => _stage[room] = _RoomStage.readingLogs);
    }
  }

  /// Closes the CSDU a background queue started - unless a room was stopped
  /// or timed out, when CSDU may still be deploying it out of sight.
  Future<void> _closeBackgroundCsdu(
    Map<String, CsduDeployStatus> results,
  ) async {
    final unsure = results.values.any(
      (s) => s == CsduDeployStatus.stopped || s == CsduDeployStatus.timedOut,
    );
    if (unsure) {
      if (mounted) setState(() => _hiddenCsduLeft = true);
      _line('CSDU is still open out of sight, in case a deployment is still '
          'running in it. Use Close background CSDU once it has had time to '
          'finish.');
      unawaited(widget.notify(
        'CSDU left running in the background',
        'A room was stopped or timed out. Use Close background CSDU in Build '
        'for deployment once it has had time to finish.',
      ));
      return;
    }
    final n = await widget.closeCsdu(_csduBefore);
    if (n > 0) _line('Closed the background CSDU.');
  }

  /// Asks a yes-or-no question that answers itself yes after
  /// [DeployBuildDialog.csduAskTimeout], so a scheduled run with nobody at
  /// the PC goes on. Null when the X cancels it.
  Future<bool?> _askOrDo({
    required Key key,
    required String title,
    required String text,
    required String yes,
    required String no,
  }) async {
    var left = widget.csduAskTimeout.inSeconds;
    Timer? tick;
    final answer = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
        tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
          if (!ctx.mounted) return;
          if (--left <= 0) {
            tick?.cancel();
            Navigator.of(ctx).pop(true);
          } else {
            set(() {});
          }
        });
        return AlertDialog(
          key: key,
          title: DialogTitle(Text(title),
              closeTooltip: 'Cancel', closeKey: const ValueKey('csdu_ask_close')),
          content: SizedBox(
            width: 480,
            child: Text('$text\n\nWith no answer, "$yes" happens in '
                '${_clock(Duration(seconds: left))}.'),
          ),
          actions: [
            TextButton(
              key: const ValueKey('csdu_ask_no'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(no),
            ),
            FilledButton(
              key: const ValueKey('csdu_ask_yes'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(yes),
            ),
          ],
        );
      }),
    );
    tick?.cancel();
    return answer;
  }

  /// Stops every CSDU process and waits for them to go.
  Future<void> _killAllCsdu(String why) async {
    final procs = await widget.csduProcs();
    if (procs.isEmpty) return;
    final n = await widget.killCsdu(procs.map((c) => c.id));
    _line('Closed CSDU ($why): $n process${n == 1 ? '' : 'es'}');
    _csduBefore = await widget.csduPids();
    if (mounted) setState(() => _hiddenCsduLeft = false);
  }

  /// A CSDU already running blocks the run: a hidden one always (a deployment
  /// left running, or stuck), one on the desktop when running in the
  /// background. Asks to close it first. False: the run is cancelled.
  Future<bool> _clearCsduBeforeRun() async {
    final procs = await widget.csduProcs();
    final hidden = procs.any((c) => !c.onDesktop);
    final desk = procs.any((c) => c.onDesktop);
    if (!hidden && !(desk && _csduBackground)) return true;
    if (!mounted) return false;
    final close = await _askOrDo(
      key: const ValueKey('csdu_already_running'),
      title: 'CSDU is already running',
      text: 'CSDU is running (${describeCsdu(procs)}). It may be left over '
          'from a deployment that stopped or got stuck. CSDU runs one copy '
          'at a time, so this deployment would find it busy.',
      yes: 'Close CSDU and deploy',
      no: 'Deploy anyway',
    );
    if (close == null) return false;
    if (close) {
      await _killAllCsdu('it was already running');
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    return true;
  }

  /// The Windows Application log's CSDU errors since [since], into the log.
  Future<void> _windowsLogFor(String room, DateTime since) async {
    try {
      final errs = await widget.windowsErrors(
          since.subtract(const Duration(minutes: 1)));
      if (errs.isEmpty) {
        _line('[$room] Windows log: no CSDU errors');
      } else {
        for (final e in errs) {
          _line('[$room] Windows log: $e');
        }
      }
    } catch (e) {
      _line('[$room] Could not read the Windows log: $e');
    }
  }

  Future<void> _closeLeftCsdu() async {
    final n = await widget.closeCsdu(_csduBefore);
    _line(n > 0 ? 'Closed the background CSDU.' : 'No background CSDU was open.');
    if (mounted) setState(() => _hiddenCsduLeft = false);
  }

  /// The open room isn't in this template: says so, and offers the
  /// template folders beside it that have it.
  Widget _roomNotHere(BuildContext context, AppStateProvider p) {
    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.bodySmall;
    final name = roomFileStem(p, '').replaceAll('_', ' ');
    return Container(
      key: const ValueKey('deploy_build_room_not_here'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _otherTemplates.isEmpty
                ? '$name is not in this template folder.'
                : '$name is not in this template folder. Recommended:',
            style: small?.copyWith(color: scheme.onTertiaryContainer),
          ),
          for (final t in _otherTemplates)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: ValueKey('deploy_build_use_${t.root}'),
                onPressed: _busy ? null : () => _useRoot(p, t.root),
                icon: const Icon(Icons.folder_open, size: 18),
                label: Text('Use ${path.basename(t.root)} (${t.room})'),
              ),
            ),
        ],
      ),
    );
  }

  void _minimize() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _minimized.value = true);
  }

  void _restore() => setState(() => _minimized.value = false);

  /// Closes the window, even when another dialog was opened over it.
  void _close() {
    final route = ModalRoute.of(context);
    final navigator = Navigator.of(context);
    if (route == null || route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  /// The corner panel's line and bar value (null: no measure yet).
  (String, double?) _miniStatus() {
    if (_running) {
      final total = _buildRooms.length;
      final room = _log.reversed
          .map(_buildingRoomRe.firstMatch)
          .firstWhere((m) => m != null, orElse: () => null)
          ?.group(1);
      final at = room == null ? -1 : _buildRooms.indexOf(room);
      if (at < 0 || total == 0) return ('Starting the build...', null);
      return ('Building $room (${at + 1} of $total)', at / total);
    }
    if (_deploying && _queue.isNotEmpty) {
      final done = _queue.where((r) => _roomProgress(r) >= 1).length;
      final value =
          _queue.map(_roomProgress).reduce((a, b) => a + b) / _queue.length;
      return ('Deploying: $done of ${_queue.length} rooms done', value);
    }
    if (_scheduledRunning || _scheduled.isNotEmpty) {
      return ('Deployment scheduled', 0);
    }
    if (_results.isNotEmpty) {
      final ok = _results.values.where((s) => s.shippable).length;
      return ('Build done: $ok of ${_results.length} ready', 1);
    }
    return ('Nothing running', 0);
  }

  static final RegExp _buildingRoomRe =
      RegExp(r'--- Building room: (.+?) ---');
  static final RegExp _errorRe = RegExp(
    r'error|traceback|exception|failed|not safe',
    caseSensitive: false,
  );

  /// The log's error lines, newest last, at most 20.
  List<String> _errorLines() {
    final found = [
      for (final l in _log)
        if (_errorRe.hasMatch(l)) l.trim(),
      if (_copyError.isNotEmpty) _copyError,
    ];
    return found.length > 20 ? found.sublist(found.length - 20) : found;
  }

  /// Minimized: progress and errors in the bottom-right corner. Only the
  /// panel takes clicks; the rest of the window goes to the app.
  Widget _miniPanel(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final small = theme.textTheme.bodySmall;
    final (status, value) = _miniStatus();
    final errors = _errorLines();
    return Stack(
      children: [
        Positioned(
          right: 16,
          bottom: 16,
          width: 380,
          child: Material(
            key: const ValueKey('deploy_build_mini'),
            elevation: 8,
            borderRadius: BorderRadius.circular(8),
            color: scheme.surfaceContainerHigh,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.build, size: 18, color: scheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          status,
                          key: const ValueKey('deploy_build_mini_status'),
                          style: theme.textTheme.titleSmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('deploy_build_restore'),
                        tooltip: 'Open the build window',
                        icon: const Icon(Icons.open_in_full, size: 18),
                        onPressed: _restore,
                      ),
                      if (!_busy)
                        IconButton(
                          key: const ValueKey('deploy_build_mini_close'),
                          tooltip: 'Close',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: _close,
                        ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: LinearProgressIndicator(
                      key: const ValueKey('deploy_build_mini_progress'),
                      value: value,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    key: const ValueKey('deploy_build_mini_errors'),
                    margin: const EdgeInsets.only(right: 8),
                    constraints: const BoxConstraints(maxHeight: 100),
                    width: double.infinity,
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: errors.isEmpty
                          ? scheme.surfaceContainerHighest
                          : scheme.errorContainer,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: errors.isEmpty
                        ? Text('No errors', style: small)
                        : ListView(
                            shrinkWrap: true,
                            reverse: true,
                            children: [
                              for (final e in errors.reversed)
                                Text(
                                  e,
                                  style: small?.copyWith(
                                    fontFamily: 'monospace',
                                    color: scheme.onErrorContainer,
                                  ),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AppStateProvider>();
    if (_minimized.value) return _miniPanel(context);
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final shown = _rooms
        .where((r) => r.toLowerCase().contains(_filter.toLowerCase()))
        .toList();
    final openUnsaved = _picked.contains(_openRoom) && p.roomHasUnsavedChanges;

    Widget folderRow(String label, String value, VoidCallback onChange,
            {Key? key}) =>
        Row(
          children: [
            SizedBox(width: 130, child: Text(label, style: small)),
            Expanded(
              child: SelectableText(
                value.isEmpty ? 'Not set' : value,
                key: key,
                style: small?.copyWith(fontFamily: 'monospace'),
              ),
            ),
            TextButton(
              onPressed: _busy ? null : onChange,
              child: const Text('Change...'),
            ),
          ],
        );

    // Full screen fills the whole window at any Interface Size; the choice
    // is kept.
    final full = p.deployBuildFullScreen;
    final title = Row(
        children: [
          const Expanded(child: Text('Build for deployment')),
          IconButton(
            key: const ValueKey('deploy_build_minimize'),
            tooltip: 'Minimize: keep working while it runs',
            icon: const Icon(Icons.minimize),
            onPressed: _minimize,
          ),
          IconButton(
            key: const ValueKey('deploy_build_full_screen'),
            tooltip: full ? 'Restore' : 'Full screen',
            icon: Icon(full ? Icons.fullscreen_exit : Icons.fullscreen),
            onPressed: () => p.setDeployBuildFullScreen(!full),
          ),
          IconButton(
            key: const ValueKey('deploy_build_close'),
            // Not mid-run, nor while a scheduled deployment waits.
            tooltip: _busy ? 'Stop or cancel first' : 'Close',
            icon: const Icon(Icons.close),
            onPressed: _busy ? null : _close,
          ),
        ],
      );
    final body = SingleChildScrollView(
          // Room for the scroll bar, so it does not sit on the content.
          padding: const EdgeInsets.only(right: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Runs the template\'s $kLocalBuildScript: base assets, the '
                'room\'s layout and files, its device drivers, and the '
                'Python check of every file against the room\'s processor.',
                style: small,
              ),
              const SizedBox(height: 12),
              folderRow(
                'Template folder',
                _root,
                () => _pickRoot(p),
                key: const ValueKey('deploy_build_root'),
              ),
              folderRow(
                'Distribution folder',
                _root.isEmpty ? '' : _dest(p),
                () => _pickDest(p),
                key: const ValueKey('deploy_build_dest'),
              ),
              if (_roomCode.isNotEmpty && _openRoom.isEmpty && _root.isNotEmpty)
                _roomNotHere(context, p),
              if (_root.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Pick the ControlScript template folder: the one with '
                    '$kLocalBuildScript and a rooms folder.',
                    style: small?.copyWith(color: theme.colorScheme.error),
                  ),
                ),
              if (_rooms.isNotEmpty) ...[
                const Divider(height: 24),
                Row(
                  children: [
                    Text('Rooms (${_picked.length} of ${_rooms.length})',
                        style: theme.textTheme.titleSmall),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 180,
                      child: TextField(
                        key: const ValueKey('deploy_build_filter'),
                        decoration: const InputDecoration(
                          isDense: true,
                          prefixIcon: Icon(Icons.search, size: 18),
                          hintText: 'Find a room',
                        ),
                        onChanged: (t) => setState(() => _filter = t),
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      key: const ValueKey('deploy_build_all'),
                      onPressed: _busy
                          ? null
                          : () => setState(() => _picked.addAll(shown)),
                      child: const Text('All'),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() => _picked.removeAll(shown)),
                      child: const Text('None'),
                    ),
                  ],
                ),
                // Rooms grouped by building, each building under its full
                // name from buildings.json, folding open and shut. Its
                // checkbox picks or clears every room in it, so Build and
                // deploy can send a whole building.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: p.deployBuildFullScreen
                        ? (MediaQuery.sizeOf(context).height * 0.45)
                            .clamp(300.0, double.infinity)
                        : 300,
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(right: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final b in [
                          ...buildingsOf(shown),
                          if (shown.any((r) => buildingOf(r).isEmpty)) '',
                        ])
                          ..._buildingGroup(theme, p, b, [
                            for (final r in shown)
                              if (buildingOf(r) == b) r,
                          ]),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  key: const ValueKey('deploy_build_prune'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Only the device drivers each room uses'),
                  subtitle: const Text(
                    'Turn it off to copy every driver. Do that if a device '
                    'fails to load after a pruned build.',
                  ),
                  value: _prune,
                  onChanged:
                      _busy ? null : (v) => setState(() => _prune = v),
                ),
                SwitchListTile(
                  key: const ValueKey('deploy_build_skip_check'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Skip the Python platform check'),
                  subtitle: Text(
                    'It\'s your only warning before a blocked import or newer '
                    'syntax stops the room on its processor.',
                    style: _skipCheck
                        ? small?.copyWith(color: theme.colorScheme.error)
                        : null,
                  ),
                  value: _skipCheck,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _skipCheck = v),
                ),
                if (openUnsaved)
                  Text(
                    '$_openRoom has unsaved changes. The build uses what is '
                    'saved: save first to send them out.',
                    key: const ValueKey('deploy_build_unsaved'),
                    style: small?.copyWith(color: theme.colorScheme.error),
                  ),
              ],
              if (_busy) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
              if (_results.isNotEmpty) ...[
                const Divider(height: 24),
                for (final MapEntry(key: r, value: s) in _results.entries)
                  _resultRow(theme, r, s),
                if (_copyError.isNotEmpty)
                  Text(_copyError,
                      style: small?.copyWith(color: theme.colorScheme.error)),
              ],
              if (Platform.isWindows && _rooms.isNotEmpty)
                _csduSection(theme, p),
              if (_log.isNotEmpty) ...[
                const SizedBox(height: 12),
                if (_log.any(_isCsduMessage))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: FilterChip(
                      key: const ValueKey('deploy_build_show_csdu'),
                      label: const Text('Show CSDU messages'),
                      selected: p.deployShowCsduMessages,
                      onSelected: p.setDeployShowCsduMessages,
                    ),
                  ),
                Container(
                  height: _logHeight ?? p.deployLogHeight,
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: SingleChildScrollView(
                    controller: _logScroll,
                    child: SelectableText(
                      _shownLog(p).join('\n'),
                      key: const ValueKey('deploy_build_log'),
                      style: small?.copyWith(fontFamily: 'monospace'),
                    ),
                  ),
                ),
                _logResizeBar(theme, p),
              ],
            ],
          ),
        );
    final actions = <Widget>[
        if (_log.isNotEmpty && !_busy)
          TextButton.icon(
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy output'),
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: _shownLog(p).join('\n'))),
          ),
        if (_copiedTo.isNotEmpty && !_busy)
          TextButton.icon(
            key: const ValueKey('deploy_build_open_dest'),
            icon: const Icon(Icons.folder_open, size: 16),
            label: const Text('Open distribution folder'),
            onPressed: () => p.openInDesktop(_dest(p)),
          ),
        if (_running)
          TextButton(
            onPressed: () => _process?.kill(),
            child: const Text('Stop'),
          )
        else if (_deploying)
          TextButton(
            key: const ValueKey('csdu_deploy_stop'),
            onPressed: _stopDeploy ? null : _stopDeploying,
            child: Text(_stopDeploy ? 'Stopping...' : 'Stop'),
          ),
        FilledButton.icon(
          key: const ValueKey('deploy_build_go'),
          icon: const Icon(Icons.build, size: 18),
          label: Text(_picked.length > 1
              ? 'Build ${_picked.length} rooms'
              : 'Build'),
          onPressed: _busy || _root.isEmpty || _picked.isEmpty
              ? null
              : () async {
                  if (await _okToBuild(p) && mounted) await _build(p);
                },
        ),
      ];
    if (full) {
      // Edge to edge over the whole window, sized by layout rather than by
      // window-size arithmetic, so it fills at every Interface Size.
      final dialogTheme = DialogTheme.of(context);
      return Dialog.fullscreen(
        key: const ValueKey('deploy_build_dialog'),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DefaultTextStyle(
                  style: dialogTheme.titleTextStyle ??
                      theme.textTheme.headlineSmall!,
                  child: title,
                ),
                const SizedBox(height: 12),
                Expanded(child: body),
                const SizedBox(height: 12),
                OverflowBar(
                  alignment: MainAxisAlignment.end,
                  spacing: 8,
                  overflowAlignment: OverflowBarAlignment.end,
                  children: actions,
                ),
              ],
            ),
          ),
        ),
      );
    }
    return AlertDialog(
      key: const ValueKey('deploy_build_dialog'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      title: title,
      content: SizedBox(width: 760, child: body),
      actions: actions,
    );
  }

  /// Deploy with CSDU: options, the picked rooms' builds, the buttons and
  /// each room's outcome.
  Widget _csduSection(ThemeData theme, AppStateProvider p) {
    final small = theme.textTheme.bodySmall;
    final installed = widget.csduAvailable();
    final projects = _deployProjects(p);
    final unbuilt = _rooms
        .where((r) => _picked.contains(r) && !projects.containsKey(r))
        .toList();
    final canRun = installed && !_busy && projects.isNotEmpty;
    return Column(
      key: const ValueKey('csdu_deploy_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 24),
        Text('Deploy with CSDU', style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          'Sends each picked room\'s build in the distribution folder to its '
          'processors through the ControlScript Deployment Utility, one room '
          'after another (CSDU runs one at a time). CSDU must be signed in, '
          'and each project needs its credential and certification files.',
          style: small,
        ),
        if (!installed)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'The ControlScript Deployment Utility isn\'t installed on this '
              'PC.',
              key: const ValueKey('csdu_not_installed'),
              style: small?.copyWith(color: theme.colorScheme.error),
            ),
          ),
        if (installed && unbuilt.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'No build in the distribution folder yet for '
              '${unbuilt.join(', ')}. Build and deploy builds '
              '${unbuilt.length == 1 ? 'it' : 'them'} and sends '
              '${unbuilt.length == 1 ? 'it' : 'them'} out in one go. Deploy '
              'only sends builds already made.',
              key: const ValueKey('csdu_unbuilt'),
              style: small?.copyWith(color: Colors.orange.shade800),
            ),
          ),
        SwitchListTile(
          key: const ValueKey('csdu_code_only'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Code only'),
          subtitle: const Text(
            'CSDU\'s Deploy Code Only: the Python changes, without the whole '
            'project.',
          ),
          value: _csduCodeOnly,
          onChanged: _busy ? null : (v) => setState(() => _csduCodeOnly = v),
        ),
        SwitchListTile(
          key: const ValueKey('csdu_stop_on_failure'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Stop at the first room that fails'),
          value: _csduStopOnFailure,
          onChanged: _busy
              ? null
              : (v) => setState(() => _csduStopOnFailure = v),
        ),
        SwitchListTile(
          key: const ValueKey('csdu_background'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Run in the background'),
          subtitle: const Text(
            'CSDU works on a hidden desktop, so the PC stays free to use. '
            'Close CSDU first if it\'s open. Problems show up as Windows '
            'notifications.',
          ),
          value: _csduBackground,
          onChanged: _busy ? null : (v) => setState(() => _csduBackground = v),
        ),
        // Whichever of these is on goes first: a room's program reads them
        // when the deployment restarts it, and CSDU only starts once they
        // arrive.
        SwitchListTile(
          key: const ValueKey('csdu_send_config'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Send config.json first'),
          subtitle: const Text(
            'From the room\'s upload_to_root to the processor\'s root over '
            'SFTP, with the address and password in processors.json.',
          ),
          value: _csduSendConfig,
          onChanged: _busy ? null : (v) => setState(() => _csduSendConfig = v),
        ),
        SwitchListTile(
          key: const ValueKey('csdu_send_where_used'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Send the WhereUsed sheet first'),
          subtitle: const Text(
            'From the room\'s upload_to_root, else the template\'s '
            'base/assets/upload_to_root.',
          ),
          value: _csduSendWhereUsed,
          onChanged: _busy
              ? null
              : (v) => setState(() => _csduSendWhereUsed = v),
        ),
        if (_csduSendWhereUsed) _whereUsedRow(theme),
        SwitchListTile(
          key: const ValueKey('csdu_check_logs'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Check the program and debug logs afterwards'),
          subtitle: Text(
            'Waits ${widget.logWait.inSeconds} s for the program to start, then '
            'pulls the logs written since the deployment into the room\'s '
            'build folder (logs) and looks for errors.',
          ),
          value: _csduCheckLogs,
          onChanged: _busy ? null : (v) => setState(() => _csduCheckLogs = v),
        ),
        SwitchListTile(
          key: const ValueKey('csdu_retry_stalled'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('If CSDU stalls, check the room and try once more'),
          subtitle: Text(
            'If CSDU goes quiet on a room for ${_clock(widget.stallAfter)}, '
            'the room is stopped (you\'re asked first) and its logs show '
            'whether the program is running. If it isn\'t, the room is '
            'deployed once more after the queue, with debug logging turned on '
            'in the config.json sent to it.',
          ),
          value: _csduRetryStalled,
          onChanged: _busy ? null : (v) => setState(() => _csduRetryStalled = v),
        ),
        Wrap(
          spacing: 8,
          children: [
            OutlinedButton.icon(
              key: const ValueKey('csdu_dry_run'),
              icon: const Icon(Icons.fact_check_outlined, size: 18),
              label: const Text('Load in CSDU only'),
              onPressed: canRun ? () => _deploy(p, dryRun: true) : null,
            ),
            Tooltip(
              message: projects.isEmpty
                  ? 'Nothing built yet: use Build and deploy'
                  : 'Sends the builds already in the distribution folder',
              child: FilledButton.icon(
                key: const ValueKey('csdu_deploy_go'),
                icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                label: Text(
                  projects.length > 1
                      ? 'Deploy ${projects.length} rooms'
                      : 'Deploy',
                ),
                onPressed: canRun ? () => _deploy(p, dryRun: false) : null,
              ),
            ),
            FilledButton.icon(
              key: const ValueKey('csdu_build_and_deploy'),
              icon: const Icon(Icons.playlist_play, size: 18),
              label: Text(
                _picked.length > 1
                    ? 'Build and deploy ${_picked.length} rooms'
                    : 'Build and deploy',
              ),
              onPressed:
                  installed && !_busy && _root.isNotEmpty && _picked.isNotEmpty
                  ? () => _buildAndDeploy(p)
                  : null,
            ),
            OutlinedButton.icon(
              key: const ValueKey('csdu_schedule'),
              icon: const Icon(Icons.schedule, size: 18),
              label: const Text('Schedule...'),
              onPressed:
                  installed && !_busy && _root.isNotEmpty && _picked.isNotEmpty
                  ? () => _askScheduleKind(p, canDeploy: canRun)
                  : null,
            ),
          ],
        ),
        if (_scheduled.isNotEmpty) ...[
          const SizedBox(height: 8),
          _scheduleBanner(theme),
        ],
        if (_deploying && _watchRoom != null && _stallAskedAt != null) ...[
          const SizedBox(height: 8),
          _stallBanner(theme),
        ],
        if (_queue.isNotEmpty) ...[
          const SizedBox(height: 8),
          // The whole queue, then each room.
          Row(
            children: [
              Expanded(
                child: LinearProgressIndicator(
                  key: const ValueKey('csdu_overall_progress'),
                  value: _queue.map(_roomProgress).reduce((a, b) => a + b) /
                      _queue.length,
                  minHeight: 8,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${_queue.where((r) => _roomProgress(r) >= 1).length} of '
                '${_queue.length} room${_queue.length == 1 ? '' : 's'} done',
                key: const ValueKey('csdu_overall_text'),
                style: small,
              ),
            ],
          ),
          if (_pauseFor.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Next room, $_pauseFor, in $_pauseLeft s',
                key: const ValueKey('csdu_pause'),
                style: small,
              ),
            ),
        ],
        for (final r in _queue)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                switch (_stage[r]) {
                  _RoomStage.done => Icon(
                    (_deployResults[r]?.ok ?? true)
                        ? Icons.check_circle
                        : Icons.cancel,
                    size: 18,
                    color: (_deployResults[r]?.ok ?? true)
                        ? Colors.green
                        : theme.colorScheme.error,
                  ),
                  _RoomStage.failed => Icon(Icons.cancel,
                      size: 18, color: theme.colorScheme.error),
                  _RoomStage.skipped => Icon(Icons.remove_circle_outline,
                      size: 18, color: theme.disabledColor),
                  null || _RoomStage.queued => Icon(Icons.schedule,
                      size: 18, color: theme.disabledColor),
                  _ => const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                },
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$r: ${_stageText(r)}',
                        key: ValueKey('csdu_deploy_result_$r'),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: LinearProgressIndicator(
                          key: ValueKey('csdu_progress_$r'),
                          value: _roomProgress(r),
                          color: _stage[r] == _RoomStage.failed
                              ? theme.colorScheme.error
                              : null,
                        ),
                      ),
                      if (_logFindings[r] case final f?) ...[
                        Text(
                          f.summary,
                          key: ValueKey('csdu_logs_$r'),
                          style: small?.copyWith(
                            color: f.clean
                                ? null
                                : f.errors.isEmpty
                                ? Colors.orange.shade800
                                : theme.colorScheme.error,
                          ),
                        ),
                        for (final e in f.errors.take(3))
                          Text(
                            e,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: small?.copyWith(fontFamily: 'monospace'),
                          ),
                      ],
                    ],
                  ),
                ),
                if (_roomLogFiles(r).isNotEmpty)
                  TextButton.icon(
                    key: ValueKey('csdu_view_logs_$r'),
                    icon: const Icon(Icons.article_outlined, size: 16),
                    label: const Text('Logs'),
                    onPressed: () => _viewRoomLogs(r),
                  ),
              ],
            ),
          ),
        if (_runDir != null && !_busy)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('csdu_open_run'),
              icon: const Icon(Icons.folder_open, size: 16),
              label: const Text('Open this deployment\'s folder'),
              onPressed: () => p.openInDesktop(_runDir!),
            ),
          ),
        if (_hiddenCsduLeft && !_busy)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: OutlinedButton.icon(
              key: const ValueKey('csdu_close_hidden'),
              icon: const Icon(Icons.close, size: 18),
              label: const Text('Close background CSDU'),
              onPressed: _closeLeftCsdu,
            ),
          ),
      ],
    );
  }

  Widget _resultRow(ThemeData theme, String room, RoomBuildStatus s) {
    final small = theme.textTheme.bodySmall;
    final ok = s == RoomBuildStatus.ready;
    final extras = _extras[room] ?? const [];
    final built = _builtReports[room];
    final copied = _copiedTo[room];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            ok
                ? Icons.check_circle
                : s.shippable
                ? Icons.warning_amber
                : Icons.cancel,
            size: 18,
            color: ok
                ? Colors.green
                : s.shippable
                ? Colors.orange
                : theme.colorScheme.error,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$room: ${s.label}',
                  key: ValueKey('deploy_build_result_$room'),
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                if (copied != null)
                  Text('Ready to send: $copied', style: small),
                if (built != null)
                  Tooltip(
                    message: built.build?.modules.join('\n') ?? '',
                    child: Text(
                      built.summary,
                      key: ValueKey('deploy_build_drivers_$room'),
                      style: small,
                    ),
                  ),
                if (built != null && built.missing.isNotEmpty)
                  Text(
                    'Not shipped but named in the config: '
                    '${built.missing.join(', ')}',
                    key: ValueKey('deploy_build_missing_$room'),
                    style: small?.copyWith(color: theme.colorScheme.error),
                  ),
                if (s == RoomBuildStatus.notSafe)
                  Text(
                    'Not copied out. The check\'s findings are in the '
                    'output below and dist/$room-platform-check.log.',
                    style: small,
                  ),
                if (extras.isNotEmpty)
                  Tooltip(
                    message: extras.join('\n'),
                    child: Text(
                      'upload_to_root also holds ${extras.length} file(s) '
                      'the program doesn\'t read (${_folders(extras)}). '
                      'Check them before sending.',
                      key: ValueKey('deploy_build_extras_$room'),
                      style: small?.copyWith(color: Colors.orange.shade800),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The top-level names in [files]: "room_files, .editing".
  static String _folders(List<String> files) =>
      {for (final f in files) path.split(f).first}.join(', ');
}

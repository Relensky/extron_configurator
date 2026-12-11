import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as path;

import 'app_logger.dart';
import 'app_paths.dart';
import 'module_sheet_pdf.dart';
import 'report_pdf.dart';

/// ============================================================================
///  EXTRON DRIVER CONVERSION: .pkp TO A PYTHON MODULE, AND BACK
/// ============================================================================
///  The converter is extron-driver-convert (Apache-2.0), standard-library
///  Python, shipped in assets/driver_convert with driver_manual.py, which
///  reads a .pkp's models, commands and embedded comm sheet PDF. It runs on the
///  machine's own Python, so Windows and Mac only.
///
///  The way back is pkp_newdriver.py (ours): a .pkp carries Global
///  Configurator's own driver script (a BaseDriver class per model), not a
///  ControlScript module, so the original's script is taken out to edit and
///  built into a new driver with its own unused number and renamed models.
///
///  Each conversion writes into a scratch folder first; nothing lands in the
///  modules or documentation folder until [installConverted], which keeps a
///  copy of any file it replaces in the user's own app data.
/// ============================================================================

/// Where Python can be started: Windows and Mac.
bool get kCanConvertDrivers => Platform.isWindows || Platform.isMacOS;

/// The bundled files, in assets/driver_convert. The scripts are bundled
/// gzipped, as packed/name.py.gz ([driverConvertAsset]), and written out as
/// name.py: App Store Connect rejects an iOS upload carrying plain Python
/// text ("Code object is not signed at all"), whatever the file is called,
/// even though iOS never runs it. tool/pack_driver_convert.sh packs them.
const List<String> kDriverConvertFiles = [
  'pkp_dump.py',
  'pkp2cs.py',
  'pkp_build.py',
  'nrbf_write.py',
  'pkp_validate.py',
  'driver_manual.py',
  'pkp_newdriver.py',
  'LICENSE',
];

/// Where [name] (from [kDriverConvertFiles]) is bundled, in
/// assets/driver_convert.
String driverConvertAsset(String name) =>
    name.endsWith('.py') ? 'packed/$name.gz' : name;

/// The oldest Python the converter runs on (it uses ast.unparse).
const (int, int) kMinPython = (3, 9);

/// Copies the bundled converter into the app's own folder (or [into]) and
/// returns it. Files already there and unchanged are left alone.
Future<String> prepareDriverTools({String? into}) async {
  final dir = Directory(into ??
      path.join(userDataDirOrNull() ?? Directory.systemTemp.path,
          'driver_convert'));
  await dir.create(recursive: true);
  for (final name in kDriverConvertFiles) {
    final data =
        await rootBundle.load('assets/driver_convert/${driverConvertAsset(name)}');
    final stored =
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    final bytes = name.endsWith('.py') ? gzip.decode(stored) : stored;
    final file = File(path.join(dir.path, name));
    if (await file.exists() && _sameBytes(await file.readAsBytes(), bytes)) {
      continue;
    }
    await file.writeAsBytes(bytes, flush: true);
  }
  return dir.path;
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// A Python that can be started, and how.
class PythonCommand {
  final String exe;
  final List<String> pre;
  final String version;
  const PythonCommand(this.exe, this.pre, this.version);

  @override
  String toString() => [exe, ...pre].join(' ');
}

/// The Pythons to try, in order. A Mac app started from the Finder does not
/// get the shell's PATH, so Homebrew's and python.org's come by full path;
/// Apple's /usr/bin/python3 is last because, without the developer tools,
/// it offers to install them instead of running.
List<(String, List<String>)> pythonCandidates({bool? windows}) {
  if (windows ?? Platform.isWindows) {
    return const [
      ('python', <String>[]),
      ('py', ['-3']),
      ('python3', <String>[]),
    ];
  }
  return const [
    ('/opt/homebrew/bin/python3', <String>[]),
    ('/usr/local/bin/python3', <String>[]),
    ('/Library/Frameworks/Python.framework/Versions/Current/bin/python3',
        <String>[]),
    ('python3', <String>[]),
    ('python', <String>[]),
    ('/usr/bin/python3', <String>[]),
  ];
}

/// True for a "major.minor" at or above [kMinPython].
bool pythonVersionOk(String version) {
  final m = RegExp(r'^(\d+)\.(\d+)').firstMatch(version.trim());
  if (m == null) return false;
  final major = int.parse(m.group(1)!);
  final minor = int.parse(m.group(2)!);
  return major > kMinPython.$1 ||
      (major == kMinPython.$1 && minor >= kMinPython.$2);
}

PythonCommand? _python;

/// The first Python new enough to run the converter, or null. Remembered
/// once found.
Future<PythonCommand?> findPython() async {
  if (_python != null) return _python;
  for (final (exe, pre) in pythonCandidates()) {
    if (path.isAbsolute(exe) && !File(exe).existsSync()) continue;
    try {
      final r = await Process.run(
        exe,
        [...pre, '-c', 'import sys; print("%d.%d" % sys.version_info[:2])'],
      ).timeout(const Duration(seconds: 20));
      final version = r.stdout.toString().trim();
      if (r.exitCode == 0 && pythonVersionOk(version)) {
        return _python = PythonCommand(exe, pre, version);
      }
    } on ProcessException {
      continue;
    } on TimeoutException {
      continue;
    }
  }
  return null;
}

/// What to tell somebody with no usable Python.
String get noPythonMessage => Platform.isMacOS
    ? 'Python ${kMinPython.$1}.${kMinPython.$2} or later was not found. '
        'Install it from python.org (or Homebrew), then try again.'
    : 'Python ${kMinPython.$1}.${kMinPython.$2} or later was not found. '
        'Install it from python.org with "Add python.exe to PATH" ticked, '
        'then try again.';

/// One run of a converter script.
class ToolRun {
  final int exitCode;
  final String output;
  const ToolRun(this.exitCode, this.output);
  bool get ok => exitCode == 0;
  List<String> get lines => const LineSplitter()
      .convert(output)
      .where((l) => l.trim().isNotEmpty)
      .toList();
}

/// The converter, unpacked, and the Python that runs it.
class DriverTools {
  final String dir;
  final PythonCommand python;
  const DriverTools(this.dir, this.python);

  /// How long one script may run before it is stopped.
  static const Duration limit = Duration(minutes: 5);

  Future<ToolRun> run(String script, List<String> args) async {
    final process = await Process.start(
      python.exe,
      [
        ...python.pre,
        '-B', // no __pycache__ beside the scripts
        '-X', 'utf8',
        // The embedded drivers are old Python; their '\d' strings only warn.
        '-W', 'ignore::SyntaxWarning',
        path.join(dir, script),
        ...args,
      ],
      environment: const {'PYTHONIOENCODING': 'utf-8'},
    );
    unawaited(process.stdin.close());
    const text = Utf8Codec(allowMalformed: true);
    final out = process.stdout.transform(text.decoder).join();
    final err = process.stderr.transform(text.decoder).join();
    var stopped = false;
    final code = await process.exitCode.timeout(limit, onTimeout: () {
      stopped = true;
      process.kill();
      return -1;
    });
    final output = [await out, await err]
        .where((s) => s.trim().isNotEmpty)
        .join('\n');
    if (stopped) {
      return ToolRun(code, '$output\n$script was stopped after '
          '${limit.inMinutes} minutes.');
    }
    return ToolRun(code, output);
  }

  /// What [pkp] holds; [pdfOut] also gets its comm sheet, when it has one.
  /// Each of [modules] (.py files) gets a [ModuleSheet] in the answer.
  Future<(DriverInfo?, ToolRun)> describe(String pkp,
      {String? pdfOut, List<String> modules = const []}) async {
    final scratch = await Directory.systemTemp.createTemp('rcb_driver_');
    try {
      final json = path.join(scratch.path, 'driver.json');
      final run = await this.run('driver_manual.py', [
        pkp,
        '-o', json,
        if (pdfOut != null) ...['--pdf', pdfOut],
        for (final m in modules) ...['--module', m],
      ]);
      if (!run.ok || !File(json).existsSync()) return (null, run);
      final map = jsonDecode(await File(json).readAsString());
      return (map is Map ? DriverInfo.fromJson(map) : null, run);
    } finally {
      await _deleteQuietly(scratch);
    }
  }
}

/// One parameter of a driver command.
class DriverParam {
  final String name;
  final String kind; // enum, decimal, string
  final List<String> states;
  final String min;
  final String max;
  final String step;
  final String suffix;

  const DriverParam({
    required this.name,
    required this.kind,
    this.states = const [],
    this.min = '',
    this.max = '',
    this.step = '',
    this.suffix = '',
  });

  factory DriverParam.fromJson(Map j) => DriverParam(
        name: '${j['name'] ?? ''}',
        kind: '${j['kind'] ?? ''}',
        states: [for (final s in (j['states'] as List? ?? const [])) '$s'],
        min: '${j['min'] ?? ''}',
        max: '${j['max'] ?? ''}',
        step: '${j['step'] ?? ''}',
        suffix: '${j['suffix'] ?? ''}',
      );

  /// "Input: 1, 2, 3" or "Value: -24 to 12 dB".
  String describe() {
    final unit = suffix.isEmpty ? '' : ' $suffix';
    final values = switch (kind) {
      'enum' => states.join(', '),
      'decimal' => min.isNotEmpty && max.isNotEmpty
          ? '$min to $max${step.isEmpty ? '' : ' in steps of $step'}$unit'
          : min.isNotEmpty
              ? '$min or more$unit'
              : max.isNotEmpty
                  ? 'up to $max$unit'
                  : 'number$unit',
      'string' => 'text',
      _ => kind,
    };
    return values.isEmpty ? name : '$name: $values';
  }
}

/// One command a driver offers.
class DriverCommand {
  final String name;
  final String script;
  final String description;
  final List<DriverParam> params;

  const DriverCommand({
    required this.name,
    required this.script,
    this.description = '',
    this.params = const [],
  });

  factory DriverCommand.fromJson(Map j) => DriverCommand(
        name: '${j['name'] ?? ''}',
        script: '${j['script'] ?? ''}',
        description: '${j['description'] ?? ''}',
        params: [
          for (final p in (j['params'] as List? ?? const []))
            if (p is Map) DriverParam.fromJson(p),
        ],
      );
}

/// One command of a ControlScript module, as its command sheet lists it.
class ModuleCommand {
  final String name;

  /// Has a Set method.
  final bool canSet;

  /// Has an Update method.
  final bool canUpdate;

  /// Listed under Status Available: has Update, or is status only.
  final bool hasStatus;
  final DriverParam? value;

  /// The qualifier keys, each with its allowed values as [DriverParam.states].
  final List<DriverParam> qualifiers;

  const ModuleCommand({
    required this.name,
    this.canSet = false,
    this.canUpdate = false,
    this.hasStatus = false,
    this.value,
    this.qualifiers = const [],
  });

  factory ModuleCommand.fromJson(Map j) => ModuleCommand(
        name: '${j['name'] ?? ''}',
        canSet: j['set'] == true,
        canUpdate: j['update'] == true,
        hasStatus: j['status'] == true,
        value: j['value'] is Map ? DriverParam.fromJson(j['value'] as Map) : null,
        qualifiers: [
          for (final q in (j['qualifiers'] as List? ?? const []))
            if (q is Map) DriverParam.fromJson(q),
        ],
      );
}

/// What a ControlScript module offers, for its command sheet.
class ModuleSheet {
  /// The module's file name.
  final String file;
  final List<String> models;

  /// Its connection classes: (name, how to make one).
  final List<(String, String)> classes;
  final List<ModuleCommand> commands;

  const ModuleSheet({
    required this.file,
    this.models = const [],
    this.classes = const [],
    this.commands = const [],
  });

  factory ModuleSheet.fromJson(Map j) => ModuleSheet(
        file: '${j['file'] ?? ''}',
        models: [for (final m in (j['models'] as List? ?? const [])) '$m'],
        classes: [
          for (final c in (j['classes'] as List? ?? const []))
            if (c is Map) ('${c['name'] ?? ''}', '${c['example'] ?? ''}'),
        ],
        commands: [
          for (final c in (j['commands'] as List? ?? const []))
            if (c is Map) ModuleCommand.fromJson(c),
        ],
      );
}

/// What driver_manual.py read from a .pkp.
class DriverInfo {
  final String file;
  final String name;
  final String manufacturer;
  final String deviceType;
  final String version;
  final List<String> models;
  final List<String> transports;
  final List<String> scripts;
  final String? commSheet;
  final List<DriverCommand> commands;

  /// The modules asked about, read with the driver's command details.
  final List<ModuleSheet> modules;

  const DriverInfo({
    required this.file,
    this.name = '',
    this.manufacturer = '',
    this.deviceType = '',
    this.version = '',
    this.models = const [],
    this.transports = const [],
    this.scripts = const [],
    this.commSheet,
    this.commands = const [],
    this.modules = const [],
  });

  factory DriverInfo.fromJson(Map j) {
    final d = j['driver'] is Map ? j['driver'] as Map : const {};
    List<String> strings(Object? v) =>
        [for (final s in (v as List? ?? const [])) '$s'];
    return DriverInfo(
      file: '${j['file'] ?? ''}',
      name: '${d['name'] ?? ''}',
      manufacturer: '${d['manufacturer'] ?? ''}',
      deviceType: '${d['deviceType'] ?? ''}',
      version: '${d['version'] ?? ''}',
      models: strings(j['models']),
      transports: strings(j['transports']),
      scripts: strings(j['scripts']),
      commSheet: j['commSheet'] as String?,
      commands: [
        for (final c in (j['commands'] as List? ?? const []))
          if (c is Map) DriverCommand.fromJson(c),
      ],
      modules: [
        for (final m in (j['modules'] as List? ?? const []))
          if (m is Map) ModuleSheet.fromJson(m),
      ],
    );
  }
}

/// A command list for a driver whose .pkp carries no comm sheet.
Future<Uint8List> buildDriverCommandsPdf(DriverInfo info,
    {bool compress = true}) {
  final who = [info.manufacturer, info.models.join(', ')]
      .where((s) => s.isNotEmpty)
      .join(' ');
  return buildReportSectionsPdf(
    title: who.isEmpty ? info.file : '$who - commands',
    landscape: false,
    compress: compress,
    sections: [
      (
        title: 'Driver',
        header: ['Item', 'Value'],
        rows: [
          ['Driver file', info.file],
          if (info.manufacturer.isNotEmpty) ['Manufacturer', info.manufacturer],
          if (info.deviceType.isNotEmpty) ['Device type', info.deviceType],
          if (info.version.isNotEmpty) ['Version', info.version],
          if (info.models.isNotEmpty) ['Models', info.models.join(', ')],
          if (info.transports.isNotEmpty)
            ['Connections', info.transports.join(', ')],
        ],
      ),
      (
        title: 'Commands',
        header: ['Command', 'Script name', 'Parameters'],
        rows: [
          for (final c in info.commands)
            [
              c.description.isEmpty ? c.name : '${c.name}\n${c.description}',
              c.script,
              c.params.map((p) => p.describe()).join('\n'),
            ],
        ],
      ),
    ],
  );
}

/// A converted file in the scratch folder, and where it is to go.
class ConvertedFile {
  final String from;
  final String to;
  const ConvertedFile(this.from, this.to);

  /// True when [to] exists and holds something else.
  bool get replaces {
    final dest = File(to);
    if (!dest.existsSync()) return false;
    try {
      return !_sameBytes(dest.readAsBytesSync(), File(from).readAsBytesSync());
    } catch (_) {
      return true;
    }
  }
}

/// What a conversion made, before any of it is saved.
class Conversion {
  final bool ok;
  final List<String> log;
  final List<ConvertedFile> files;

  /// The module stems made (.pkp to Python only).
  final List<String> modules;

  /// The scratch folder; [discard] removes it.
  final String scratch;

  const Conversion({
    required this.ok,
    required this.log,
    this.files = const [],
    this.modules = const [],
    this.scratch = '',
  });

  Future<void> discard() async {
    if (scratch.isNotEmpty) await _deleteQuietly(Directory(scratch));
  }
}

Future<void> _deleteQuietly(Directory dir) async {
  try {
    if (await dir.exists()) await dir.delete(recursive: true);
  } catch (_) {
    // A scratch folder left in temp costs nothing.
  }
}

/// The PDFs for a conversion, in [scratch]: for each of [modules], a command
/// sheet laid out like Extron's module sheets (or, for a module it cannot
/// read, the comm sheet the .pkp carries, else a list of the driver's
/// commands); and that comm sheet itself, when there is one.
Future<({Map<String, String> sheets, String? commSheet})> _manualsFor(
  DriverTools tools,
  String pkp,
  String scratch,
  List<String> log,
  List<String> modules,
) async {
  final comm = path.join(scratch, 'comm_sheet.pdf');
  final (info, run) =
      await tools.describe(pkp, pdfOut: comm, modules: modules);
  if (info == null) {
    log
      ..add('No manual PDF: the driver could not be read.')
      ..addAll(run.lines);
    return (sheets: <String, String>{}, commSheet: null);
  }
  final hasComm = info.commSheet != null && File(comm).existsSync();
  final sheets = <String, String>{};
  String? fallback;
  for (final m in modules) {
    final file = path.basename(m);
    final sheet = info.modules.where((s) => s.file == file).firstOrNull;
    if (sheet != null && sheet.commands.isNotEmpty) {
      final out = path.join(scratch, 'sheets', '${path.basenameWithoutExtension(m)}.pdf');
      await Directory(path.dirname(out)).create(recursive: true);
      await File(out).writeAsBytes(await buildModuleSheetPdf(info, sheet));
      sheets[m] = out;
      final sets = sheet.commands.where((c) => c.canSet).length;
      final statuses = sheet.commands.where((c) => c.hasStatus).length;
      log.add('Command sheet PDF for $file: $sets Set commands and '
          '$statuses status commands, with their values and qualifiers.');
      continue;
    }
    if (fallback == null) {
      if (hasComm) {
        fallback = comm;
      } else {
        fallback = path.join(scratch, 'commands.pdf');
        await File(fallback).writeAsBytes(await buildDriverCommandsPdf(info));
      }
    }
    sheets[m] = fallback;
    log.add(hasComm
        ? 'No commands could be read from $file, so its manual PDF is '
            '${info.commSheet}, from the driver.'
        : 'No commands could be read from $file, so its manual PDF lists '
            'the driver\'s ${info.commands.length} commands.');
  }
  if (hasComm) log.add('Comm sheet PDF: ${info.commSheet}, from the driver.');
  return (sheets: sheets, commSheet: hasComm ? comm : null);
}

/// The name a module's copy of the driver's comm sheet is saved under.
String commSheetName(String stem) => '${stem}_comm_sheet.pdf';

/// True when [folder] is a Global Configurator driver library, which it
/// re-reads on start.
bool isDriverLibrary(String folder) =>
    File(path.join(folder, 'DriverLookup.dat')).existsSync();

/// Global Configurator's driver library on this machine, or null.
String? gcDriverLibrary() {
  if (!Platform.isWindows) return null;
  final public = Platform.environment['PUBLIC'] ?? r'C:\Users\Public';
  final dir = path.join(public, 'Documents', 'extron', 'driver3');
  return Directory(dir).existsSync() ? dir : null;
}

/// Where a driver built from [donor] is saved: beside it, or in [elsewhere]
/// when its folder is a driver library (installing is the user's step, with
/// Global Configurator closed).
String newDriverFolder(String donor, {required String elsewhere}) {
  final folder = path.dirname(donor);
  return isDriverLibrary(folder) ? elsewhere : folder;
}

/// The driver's own script [script], taken out of [donor] to edit, for
/// [outPy].
Future<Conversion> extractDriverScript(
  DriverTools tools, {
  required String donor,
  required String script,
  required String outPy,
}) async {
  final log = <String>[
    'Taking $script out of ${path.basename(donor)}...',
  ];
  final scratch = (await Directory.systemTemp.createTemp('rcb_driver_')).path;
  final made = path.join(scratch, path.basename(outPy));
  final run = await tools.run(
      'pkp_newdriver.py', ['extract', donor, '--key', script, '-o', made]);
  log.addAll(run.lines);
  if (!run.ok || !File(made).existsSync()) {
    log.add('The script could not be taken out.');
    await _deleteQuietly(Directory(scratch));
    return Conversion(ok: false, log: log);
  }
  log.add('Edit it, then build it into a new driver.');
  return Conversion(
    ok: true,
    log: log,
    scratch: scratch,
    files: [ConvertedFile(made, outPy)],
  );
}

/// Pulls the "wrote x.pkp" name out of pkp_newdriver.py's output.
String? builtDriverName(List<String> lines) {
  for (final l in lines) {
    final m = RegExp(r'^wrote (\S+\.pkp)$').firstMatch(l.trim());
    if (m != null) return m.group(1);
  }
  return null;
}

/// The user's Documents folder, where a new driver goes when beside the
/// original will not do. The home folder when there is no Documents.
String documentsDir() {
  final env = Platform.environment;
  final home = (Platform.isWindows ? env['USERPROFILE'] : env['HOME']) ?? '';
  if (home.isEmpty) return Directory.systemTemp.path;
  final docs = path.join(home, 'Documents');
  return Directory(docs).existsSync() ? docs : home;
}

/// .pkp to Python: the module(s) for [moduleDir] and, for each, its manual
/// PDF for [manualDir] under the module's name.
Future<Conversion> convertPkpToPython(
  DriverTools tools, {
  required String pkp,
  required String moduleDir,
  required String manualDir,
}) async {
  final scratch = (await Directory.systemTemp.createTemp('rcb_driver_')).path;
  final log = <String>['Converting ${path.basename(pkp)} to Python...'];
  final out = path.join(scratch, 'modules');
  final run = await tools.run('pkp2cs.py', ['-o', out, pkp]);
  // "wrote <scratch>\modules\x.py" reads as "wrote x.py".
  log.addAll(run.lines.map((l) => l.replaceAll('$out${path.separator}', '')));
  final made = Directory(out).existsSync()
      ? (Directory(out)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.py'))
          .map((f) => f.path)
          .toList()
        ..sort())
      : <String>[];
  if (!run.ok || made.isEmpty) {
    log.add('The driver could not be converted.');
    await _deleteQuietly(Directory(scratch));
    return Conversion(ok: false, log: log);
  }
  final manuals = await _manualsFor(tools, pkp, scratch, log, made);
  String stem(String m) => path.basenameWithoutExtension(m);
  return Conversion(
    ok: true,
    log: log,
    scratch: scratch,
    modules: [for (final m in made) stem(m)],
    files: [
      for (final m in made) ConvertedFile(m, path.join(moduleDir, path.basename(m))),
      for (final m in made)
        if (manuals.sheets[m] case final sheet?)
          ConvertedFile(sheet, path.join(manualDir, '${stem(m)}.pdf')),
      // The comm sheet too, for its wiring and notes, unless it is already
      // the module's manual.
      if (manuals.commSheet case final comm?)
        for (final m in made)
          if (manuals.sheets[m] != comm)
            ConvertedFile(comm, path.join(manualDir, commSheetName(stem(m)))),
    ],
  );
}

/// The donor script [py] replaces: the only one, or the one of its name.
String? pickScriptKey(List<String> keys, String py) {
  if (keys.length == 1) return keys.single;
  final name = path.basename(py).toLowerCase();
  for (final k in keys) {
    if (k.toLowerCase() == name) return k;
  }
  return null;
}

/// A driver script back into a .pkp: a new driver made from [donor] with
/// [py] in place of its [script], saved in [outDir] under a number not used
/// there nor in [avoid] (Global Configurator's library), its models named
/// "name [tag]" at version 1.0, with its manual PDF beside it. [py] must be
/// Global Configurator's kind of script, a BaseDriver class per model.
/// [manufacturer], when given, is the vendor it is listed under; blank keeps
/// the donor's.
Future<Conversion> convertPythonToPkp(
  DriverTools tools, {
  required String py,
  required String donor,
  required String script,
  required String outDir,
  String tag = 'Custom',
  String manufacturer = '',
  List<String> avoid = const [],
}) async {
  final log = <String>[
    'Building ${path.basename(py)} into a new driver from '
        '${path.basename(donor)}, in place of $script...',
  ];
  if (isDriverLibrary(outDir)) {
    log.add('Save the new driver outside Global Configurator\'s driver '
        'library, then copy it in with Global Configurator closed.');
    return Conversion(ok: false, log: log);
  }
  final scratch = (await Directory.systemTemp.createTemp('rcb_driver_')).path;
  // Typed values go as --name=value: "--tag -CSU" reads -CSU as an option.
  final run = await tools.run('pkp_newdriver.py', [
    'build', donor,
    '--script', py,
    '--key=$script',
    '--tag=$tag',
    if (manufacturer.trim().isNotEmpty) '--manufacturer=${manufacturer.trim()}',
    '--out-dir', scratch,
    '--avoid', outDir,
    for (final a in avoid) ...['--avoid', a],
  ]);
  log.addAll(run.lines);
  final name = builtDriverName(run.lines);
  final built = name == null ? '' : path.join(scratch, name);
  if (!run.ok || name == null || !File(built).existsSync()) {
    log.add('The driver could not be built.');
    await _deleteQuietly(Directory(scratch));
    return Conversion(ok: false, log: log);
  }
  final out = path.join(outDir, name);
  if (File(out).existsSync() ||
      File(path.setExtension(out, '.pdf')).existsSync()) {
    log.add('$name is already in ${path.basename(outDir)}, so nothing was '
        'saved.');
    await _deleteQuietly(Directory(scratch));
    return Conversion(ok: false, log: log);
  }
  String short(String l) => l.replaceAll('$scratch${path.separator}', '');
  final check = await tools.run('pkp_validate.py', [built]);
  // Its closing note names a convert.py command that is not shipped here.
  log.addAll(check.lines.where((l) => !l.startsWith('note: valid')).map(short));
  if (!check.ok) {
    log.add('The new driver did not pass the check, so it was not saved.');
    await _deleteQuietly(Directory(scratch));
    return Conversion(ok: false, log: log);
  }
  log.add('Passed the converter\'s copy of Extron\'s driver check. To try '
      'it, close Global Configurator, back up DataFile.dat and '
      'DriverLookup.dat in its driver library, copy the driver in, and '
      'start it again.');
  final pdf = await _newDriverManual(tools, built, scratch, log);
  return Conversion(
    ok: true,
    log: log,
    scratch: scratch,
    files: [
      ConvertedFile(built, out),
      if (pdf != null) ConvertedFile(pdf, path.setExtension(out, '.pdf')),
    ],
  );
}

/// The new driver's manual PDF: the comm sheet it carries, else a list of
/// its commands. Null when it cannot be read.
Future<String?> _newDriverManual(
    DriverTools tools, String pkp, String scratch, List<String> log) async {
  final comm = path.join(scratch, 'comm_sheet.pdf');
  final (info, run) = await tools.describe(pkp, pdfOut: comm);
  if (info == null) {
    log
      ..add('No manual PDF: the new driver could not be read.')
      ..addAll(run.lines);
    return null;
  }
  if (info.commSheet != null && File(comm).existsSync()) {
    log.add('Manual PDF: ${info.commSheet}, from the original driver.');
    return comm;
  }
  final list = path.join(scratch, 'commands.pdf');
  await File(list).writeAsBytes(await buildDriverCommandsPdf(info));
  log.add('Manual PDF: a list of its ${info.commands.length} commands.');
  return list;
}

/// How many dated backup folders are kept.
const int kDriverBackupsKept = 30;

/// Where replaced files are kept: the user's own app data, not the share.
String driverBackupDir() => path.join(
    userDataDirOrNull() ?? Directory.systemTemp.path, 'driver_backups');

/// Saves [files]: a copy of each one it replaces goes into a dated folder
/// under [backupDir] first. Returns the paths written. Throws when a file
/// cannot be written; those before it stay written.
Future<List<String>> installConverted(
  List<ConvertedFile> files, {
  required String backupDir,
  DateTime? at,
}) async {
  final when = at ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final stamp = '${when.year}${two(when.month)}${two(when.day)}-'
      '${two(when.hour)}${two(when.minute)}${two(when.second)}';
  final keep = Directory(path.join(backupDir, stamp));
  final written = <String>[];
  for (final f in files) {
    final dest = File(f.to);
    if (await dest.exists()) {
      if (!f.replaces) continue; // already the same
      await keep.create(recursive: true);
      final copy = path.join(keep.path, path.basename(f.to));
      await dest.copy(copy);
      AppLogger.logInfo('Driver conversion: kept ${f.to} as $copy');
    }
    await Directory(path.dirname(f.to)).create(recursive: true);
    await File(f.from).copy(f.to);
    written.add(f.to);
  }
  _pruneBackups(backupDir);
  return written;
}

void _pruneBackups(String backupDir) {
  try {
    final dir = Directory(backupDir);
    if (!dir.existsSync()) return;
    final dated = dir.listSync().whereType<Directory>().toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    for (final old in dated.skip(kDriverBackupsKept)) {
      old.deleteSync(recursive: true);
    }
  } catch (_) {
    // Old backups left behind cost nothing.
  }
}

/// The config `module` value for a module file in [modulesPath]: its dotted
/// path below it, or null when the file is not in it.
String? moduleValueFor(String file, String modulesPath) {
  if (modulesPath.isEmpty || !path.isWithin(modulesPath, file)) return null;
  final rel = path.withoutExtension(path.relative(file, from: modulesPath));
  return rel.split(RegExp(r'[\\/]')).join('.');
}

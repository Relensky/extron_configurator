import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;

import 'package:extron_configurator/app_logger.dart';
import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/driver_convert.dart';
import 'package:extron_configurator/driver_convert_dialog.dart';
import 'package:extron_configurator/module_sheet_pdf.dart';

/// The Convert driver button's work: .pkp to a Python module with its manual
/// PDF, and back. The last group runs the bundled converter on a driver from
/// Global Configurator's library, when this machine has both.
void main() {
  late Directory tmp;

  // Apart from tmp: the open log file would stop it being deleted.
  setUpAll(() => AppLogger.logFolderForTest =
      Directory.systemTemp.createTempSync('driver_convert_logs_').path);

  setUp(() => tmp = Directory.systemTemp.createTempSync('driver_convert_test_'));

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  testWidgets('the dialog offers both ways, with the device\'s module',
      (tester) async {
    final modules = Directory(path.join(tmp.path, 'devices'))..createSync();
    File(path.join(modules.path, 'extr_17_3288.py')).writeAsStringSync('#');
    final provider = AppStateProvider(autoLoadSettings: false)
      ..modulesPath = modules.path;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDriverConvertDialog(context, provider,
                currentModule: 'modules.device.extr_17_3288'),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('driver_convert_dialog')), findsOneWidget);
    expect(find.text('Extron driver (.pkp)'), findsOneWidget);
    expect(find.text(modules.path), findsOneWidget);
    ElevatedButton run() => tester.widget<ElevatedButton>(
        find.byKey(const ValueKey('driver_convert_run')));
    expect(run().onPressed, isNull); // no driver picked yet

    await tester.tap(find.text('Driver script to .pkp'));
    await tester.pumpAndSettle();
    expect(find.text('Original driver (.pkp)'), findsOneWidget);
    // The device's ControlScript module cannot go into a .pkp, so it is not
    // filled in.
    expect(find.text(path.join(modules.path, 'extr_17_3288.py')), findsNothing);
    expect(find.text('Custom'), findsOneWidget);
    expect(
        tester
            .widget<OutlinedButton>(
                find.byKey(const ValueKey('driver_convert_extract')))
            .onPressed,
        isNull); // no driver picked yet
    expect(run().onPressed, isNull);
  });

  test('the converter ships in the app bundle', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final into = path.join(tmp.path, 'driver_convert');
    expect(await prepareDriverTools(into: into), into);
    for (final name in kDriverConvertFiles) {
      expect(File(path.join(into, name)).readAsBytesSync(),
          File(path.join('assets', 'driver_convert', name)).readAsBytesSync(),
          reason: '$name (run tool/pack_driver_convert.sh)');
    }
    // A second time leaves them be.
    final before = File(path.join(into, 'pkp2cs.py')).lastModifiedSync();
    await prepareDriverTools(into: into);
    expect(File(path.join(into, 'pkp2cs.py')).lastModifiedSync(), before);
  });

  group('finding Python', () {
    test('3.9 or later will do', () {
      expect(pythonVersionOk('3.9'), isTrue);
      expect(pythonVersionOk('3.13'), isTrue);
      expect(pythonVersionOk('4.0'), isTrue);
      expect(pythonVersionOk('3.8'), isFalse);
      expect(pythonVersionOk('2.7'), isFalse);
      expect(pythonVersionOk(''), isFalse);
    });

    test('a Mac tries Homebrew first and Apple\'s python3 last', () {
      final mac = [for (final (exe, _) in pythonCandidates(windows: false)) exe];
      expect(mac.first, '/opt/homebrew/bin/python3');
      expect(mac.last, '/usr/bin/python3');
      final win = pythonCandidates(windows: true);
      expect(win.first.$1, 'python');
      expect(win.any((c) => c.$1 == 'py' && c.$2.contains('-3')), isTrue);
    });
  });

  group('choosing what to replace', () {
    test('the only script, or the one the module is named after', () {
      expect(pickScriptKey(['a.py'], '/x/anything.py'), 'a.py');
      expect(
          pickScriptKey(['nec_serial.py', 'nec_ethernet.py'],
              '/x/NEC_Ethernet.py'),
          'nec_ethernet.py');
      expect(pickScriptKey(['a.py', 'b.py'], '/x/c.py'), isNull);
      expect(pickScriptKey([], '/x/c.py'), isNull);
    });

    test('a module in the modules folder gets its dotted name', () {
      final modules = path.join(tmp.path, 'devices');
      expect(moduleValueFor(path.join(modules, 'extr_17_3288.py'), modules),
          'extr_17_3288');
      expect(
          moduleValueFor(path.join(modules, 'nec', 'nec_10_170.py'), modules),
          'nec.nec_10_170');
      expect(moduleValueFor(path.join(tmp.path, 'x.py'), modules), isNull);
    });

    test('the new driver goes beside the original, out of GC\'s library',
        () {
      final drivers = Directory(path.join(tmp.path, 'drivers'))..createSync();
      final donor = path.join(drivers.path, 'extr_17_3288_v1_2_4.pkp');
      final docs = path.join(tmp.path, 'docs');
      expect(newDriverFolder(donor, elsewhere: docs), drivers.path);
      // Global Configurator's own library re-reads its folder on start.
      File(path.join(drivers.path, 'DriverLookup.dat')).writeAsStringSync('');
      expect(isDriverLibrary(drivers.path), isTrue);
      expect(newDriverFolder(donor, elsewhere: docs), docs);
    });

    test('reads the new driver\'s name from the build', () {
      expect(
          builtDriverName([
            'wrote extr_17_90003_v1_0_0.pkp',
            'model IN1608 xi Custom, version 1.0',
          ]),
          'extr_17_90003_v1_0_0.pkp');
      expect(builtDriverName(['wrote in1608.py: extr_17_3288.py']), isNull);
    });

    test('never saves into GC\'s driver library', () async {
      final library = Directory(path.join(tmp.path, 'driver3'))..createSync();
      File(path.join(library.path, 'DriverLookup.dat')).writeAsStringSync('');
      final result = await convertPythonToPkp(
        const DriverTools('', PythonCommand('python', [], '3.13')),
        py: path.join(tmp.path, 'm.py'),
        donor: path.join(library.path, 'd.pkp'),
        script: 'd.py',
        outDir: library.path,
      );
      expect(result.ok, isFalse);
      expect(result.log.last, contains('outside Global Configurator'));
    });
  });

  group('the manual', () {
    final info = DriverInfo.fromJson(jsonDecode('''
      {"file": "extr_17_3288_v1_2_4.pkp",
       "driver": {"name": "extr_17_3288", "manufacturer": "Extron",
                  "deviceType": "Scaler", "version": "1.2.4"},
       "models": ["IN1608 xi", "IN1608 xi SA"],
       "transports": ["Ethernet", "Serial"],
       "scripts": ["extr_17_3288.py"],
       "commSheet": null,
       "commands": [
        {"name": "Line Input Gain", "script": "LineInputGain",
         "params": [
          {"name": "Input", "kind": "enum", "states": ["1", "2"]},
          {"name": "Value", "kind": "decimal", "min": "-24", "max": "12",
           "step": "0.1", "suffix": "dB"}]},
        {"name": "Device Name", "script": "DeviceName",
         "params": [{"name": "Value", "kind": "string"}]}],
       "modules": [
        {"file": "extr_17_3288.py", "models": ["IN1608 xi"],
         "classes": [{"name": "SerialClass",
          "example": "InterfaceName = ModuleName.SerialClass(ProcessorName, 'COM1', Model='IN1608 xi')"}],
         "commands": [
          {"name": "ConnectionStatus", "set": false, "update": false,
           "status": true, "qualifiers": [],
           "value": {"name": "Value", "kind": "enum",
                     "states": ["Connected", "Disconnected"]}},
          {"name": "LineInputGain", "set": true, "update": true,
           "status": true,
           "value": {"name": "Value", "kind": "decimal", "min": "-24",
                     "max": "12", "step": "0.1", "suffix": "dB"},
           "qualifiers": [{"name": "Input", "kind": "enum",
                           "states": ["1", "2", "3", "4", "Mic 1"]}]},
          {"name": "AutoImage", "set": true, "update": false,
           "status": false, "qualifiers": [],
           "value": {"name": "Value", "kind": "enum",
                     "states": ["Execute", "Execute and Fill"]}}]}]}
    ''') as Map);

    test('reads what driver_manual.py writes', () {
      expect(info.manufacturer, 'Extron');
      expect(info.models, ['IN1608 xi', 'IN1608 xi SA']);
      expect(info.commSheet, isNull);
      expect(info.commands.first.params.map((p) => p.describe()),
          ['Input: 1, 2', 'Value: -24 to 12 in steps of 0.1 dB']);
      expect(info.commands.last.params.single.describe(), 'Value: text');
      final sheet = info.modules.single;
      expect(sheet.file, 'extr_17_3288.py');
      expect(sheet.classes.single.$1, 'SerialClass');
      expect([for (final c in sheet.commands) c.name],
          ['ConnectionStatus', 'LineInputGain', 'AutoImage']);
      expect(sheet.commands[1].canUpdate, isTrue);
      expect(sheet.commands[1].qualifiers.single.name, 'Input');
    });

    test('values and examples read as in Extron\'s module sheets', () {
      final gain = info.modules.single.commands[1];
      expect(sheetValues(gain.value), ['-24 to 12 in steps of 0.1 dB']);
      expect(sheetValues(gain.qualifiers.single),
          ["'1' to '4'", "'Mic 1'"]);
      expect(sheetValues(const DriverParam(
              name: 'Input', kind: 'enum', states: ['1', '2'])),
          ["'1'", "'2'"]);
      expect(sheetValues(const DriverParam(
              name: 'Value', kind: 'enum', states: ["Don't"])),
          [r"'Don\'t'"]);
      expect(sheetExample(gain, status: false), [
        '# LineInputGain example',
        "InterfaceName.Set('LineInputGain', 12, {'Input': '1'})",
      ]);
      expect(sheetExample(gain, status: true), [
        '# LineInputGain examples',
        "InterfaceName.Update('LineInputGain', {'Input': '1'})",
        "Value = InterfaceName.ReadStatus('LineInputGain', {'Input': '1'})",
        "InterfaceName.SubscribeStatus('LineInputGain', None, FeedbackHandler)",
      ]);
      // No Update for ConnectionStatus.
      expect(sheetExample(info.modules.single.commands.first, status: true), [
        '# ConnectionStatus examples',
        "Value = InterfaceName.ReadStatus('ConnectionStatus')",
        "InterfaceName.SubscribeStatus('ConnectionStatus', None, FeedbackHandler)",
      ]);
    });

    test('a module gets a command sheet with Set and status commands',
        () async {
      final bytes = await buildModuleSheetPdf(info, info.modules.single,
          made: DateTime(2026, 12, 8), systemFont: false, compress: false);
      final text = latin1.decode(bytes);
      expect(text, startsWith('%PDF'));
      // The writer sets each word on its own.
      for (final word in ['(Specifications)', '(Commands)', '(Available)',
          '(Sheet)', '(12/8/2026)', '(LineInputGain)', '(Qualifier)',
          '(AutoImage)', '(ConnectionStatus)', '(SerialClass)',
          '(extr_17_3288_v1_2_4.pkp)', '(FeedbackHandler\\))']) {
        expect(text, contains(word));
      }
    });

    test('a range with one end, or none', () {
      expect(const DriverParam(name: 'V', kind: 'decimal', min: '0')
          .describe(), 'V: 0 or more');
      expect(const DriverParam(name: 'V', kind: 'decimal', max: '9',
          suffix: 'Hours').describe(), 'V: up to 9 Hours');
      expect(const DriverParam(name: 'V', kind: 'decimal').describe(),
          'V: number');
    });

    test('a driver with no comm sheet gets a command list', () async {
      final bytes = await buildDriverCommandsPdf(info, compress: false);
      // The writer sets each word on its own.
      final text = latin1.decode(bytes);
      expect(text, startsWith('%PDF'));
      for (final word in ['(COMMANDS)', '(LineInputGain)', '(-24)', '(dB)',
          '(DeviceName)', '(Scaler)', '(SA)']) {
        expect(text, contains(word));
      }
    });
  });

  group('saving', () {
    File write(String p, String s) =>
        File(p)..createSync(recursive: true)..writeAsStringSync(s);

    test('keeps a copy of what it replaces, and skips what is the same',
        () async {
      final scratch = path.join(tmp.path, 'scratch');
      final dest = path.join(tmp.path, 'devices');
      final backups = path.join(tmp.path, 'backups');
      write(path.join(scratch, 'new.py'), 'new');
      write(path.join(scratch, 'same.py'), 'same');
      write(path.join(scratch, 'old.py'), 'replacement');
      write(path.join(dest, 'same.py'), 'same');
      write(path.join(dest, 'old.py'), 'original');

      final files = [
        for (final n in ['new.py', 'same.py', 'old.py'])
          ConvertedFile(path.join(scratch, n), path.join(dest, n)),
      ];
      expect([for (final f in files) f.replaces], [false, false, true]);

      final written = await installConverted(files,
          backupDir: backups, at: DateTime(2026, 12, 8, 14, 5, 9));
      expect(written, [path.join(dest, 'new.py'), path.join(dest, 'old.py')]);
      expect(File(path.join(dest, 'old.py')).readAsStringSync(), 'replacement');
      expect(
          File(path.join(backups, '20261208-140509', 'old.py'))
              .readAsStringSync(),
          'original');
      expect(Directory(path.join(backups, '20261208-140509')).listSync(),
          hasLength(1));
    });

    test('keeps only the newest backups', () async {
      final backups = path.join(tmp.path, 'backups');
      for (var i = 0; i < kDriverBackupsKept + 5; i++) {
        Directory(path.join(backups, '20260101-0000${i.toString().padLeft(2, '0')}'))
            .createSync(recursive: true);
      }
      final from = write(path.join(tmp.path, 's', 'm.py'), 'b');
      write(path.join(tmp.path, 'd', 'm.py'), 'a');
      await installConverted(
          [ConvertedFile(from.path, path.join(tmp.path, 'd', 'm.py'))],
          backupDir: backups,
          at: DateTime(2026, 12, 8));
      final left = Directory(backups).listSync().map((e) => path.basename(e.path));
      expect(left, hasLength(kDriverBackupsKept));
      expect(left, contains('20261208-000000'));
      expect(left, isNot(contains('20260101-000000')));
    });
  });

  // A real driver from Global Configurator's library, read-only.
  const library = r'C:\Users\Public\Documents\extron\driver3';
  final pkp = path.join(library, 'extr_17_3288_v1_2_4.pkp');
  final python = _pythonSync();
  final canRun = python != null && File(pkp).existsSync();

  group('the bundled converter', () {
    late DriverTools tools;
    setUp(() => tools = DriverTools(
        path.join(Directory.current.path, 'assets', 'driver_convert'),
        python!));

    test('reads a driver: models, scripts and its comm sheet', () async {
      final pdf = path.join(tmp.path, 'sheet.pdf');
      final (info, run) = await tools.describe(pkp, pdfOut: pdf);
      expect(run.ok, isTrue, reason: run.output);
      expect(info!.manufacturer, 'Extron');
      expect(info.models, contains('IN1608 xi'));
      expect(info.scripts, ['extr_17_3288.py']);
      expect(info.commSheet, 'extr_17_3288_v1_2_4.pdf');
      final gain = info.commands.firstWhere((c) => c.script == 'LineInputGain');
      expect(gain.params.map((p) => p.name), ['Type', 'Input', 'Value']);
      expect(gain.params.last.describe(),
          'Value: -18 to 24 in steps of 0.1 dB');
      expect(File(pdf).readAsBytesSync().take(5), utf8.encode('%PDF-'));
    });

    test('its own script out, edited, and into a new driver', () async {
      final work = Directory(path.join(tmp.path, 'work'))..createSync();
      final py = path.join(work.path, 'in1608_script.py');
      final out = await extractDriverScript(tools,
          donor: pkp, script: 'extr_17_3288.py', outPy: py);
      expect(out.ok, isTrue, reason: out.log.join('\n'));
      await installConverted(out.files,
          backupDir: path.join(tmp.path, 'backups'));
      await out.discard();
      final source = File(py).readAsStringSync();
      expect(source, contains('from Extron2.BaseDriver import BaseDriver'));
      File(py).writeAsStringSync('# edited\r\n$source');

      // A number already in the folder is skipped.
      final drivers = Directory(path.join(tmp.path, 'drivers'))..createSync();
      File(path.join(drivers.path, 'extr_31_90001_v1_0_0.pkp'))
          .writeAsStringSync('x');
      final built = await convertPythonToPkp(tools,
          py: py,
          donor: pkp,
          script: 'extr_17_3288.py',
          outDir: drivers.path,
          tag: 'Test');
      expect(built.ok, isTrue, reason: built.log.join('\n'));
      expect(built.log, contains('wrote extr_17_90002_v1_0_0.pkp'));
      expect(built.log, contains('model IN1608 xi Test, version 1.0'));
      expect(built.log, contains(startsWith('Valid')));
      final newPkp = path.join(drivers.path, 'extr_17_90002_v1_0_0.pkp');
      expect([for (final f in built.files) f.to],
          [newPkp, path.setExtension(newPkp, '.pdf')]);
      await installConverted(built.files,
          backupDir: path.join(tmp.path, 'backups'));
      await built.discard();

      final (info, run) = await tools.describe(newPkp);
      expect(run.ok, isTrue, reason: run.output);
      expect(info!.models, contains('IN1608 xi SA Test'));
      expect(info.models.where((m) => !m.endsWith(' Test')), isEmpty);
      final list = await tools.run('pkp_build.py', [newPkp, '--hashes']);
      expect(list.output, contains('extr_17_3288.py'));
      expect(list.output, isNot(contains('MISMATCH')));
      // No vendor given: the donor's.
      expect(info.manufacturer, 'Extron');

      // A second build takes the next number, under a vendor of its own.
      // A tag starting with a dash is a value, not an option.
      final again = await convertPythonToPkp(tools,
          py: py,
          donor: pkp,
          script: 'extr_17_3288.py',
          outDir: drivers.path,
          tag: '-CSU',
          manufacturer: 'Chico State AV');
      expect(again.ok, isTrue, reason: again.log.join('\n'));
      expect(again.log, contains('wrote extr_17_90003_v1_0_0.pkp'));
      expect(again.log, contains('manufacturer Chico State AV'));
      expect(again.log, contains(startsWith('Valid')));
      await installConverted(again.files,
          backupDir: path.join(tmp.path, 'backups'));
      await again.discard();
      final (vendored, _) = await tools
          .describe(path.join(drivers.path, 'extr_17_90003_v1_0_0.pkp'));
      expect(vendored!.manufacturer, 'Chico State AV');
      expect(vendored.models, contains('IN1608 xi -CSU'));
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('a ControlScript module is refused', () async {
      final module = File(path.join(tmp.path, 'extr_17_3288.py'))
        ..writeAsStringSync('from extronlib.interface import SerialInterface\n'
            'class DeviceClass:\n    pass\n');
      final result = await convertPythonToPkp(tools,
          py: module.path,
          donor: pkp,
          script: 'extr_17_3288.py',
          outDir: tmp.path);
      expect(result.ok, isFalse);
      expect(result.log, contains(contains('not a Global Configurator driver')));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('.pkp to Python', () async {
      final modules = path.join(tmp.path, 'devices');
      final docs = path.join(tmp.path, 'documentation');
      final toPy = await convertPkpToPython(tools,
          pkp: pkp, moduleDir: modules, manualDir: docs);
      expect(toPy.ok, isTrue, reason: toPy.log.join('\n'));
      expect(toPy.modules, ['extr_17_3288']);
      expect(toPy.log, contains(startsWith('wrote extr_17_3288.py')));
      await installConverted(toPy.files,
          backupDir: path.join(tmp.path, 'backups'));
      await toPy.discard();
      expect(Directory(toPy.scratch).existsSync(), isFalse);

      final module = File(path.join(modules, 'extr_17_3288.py'));
      expect(module.readAsStringSync(), contains('class DeviceClass'));
      // The module's own command sheet, and Extron's comm sheet beside it.
      final manual = File(path.join(docs, 'extr_17_3288.pdf'));
      expect(manual.readAsBytesSync().take(5), utf8.encode('%PDF-'));
      expect(toPy.log, contains(startsWith('Command sheet PDF for extr_17_3288.py')));
      final comm = File(path.join(docs, commSheetName('extr_17_3288')));
      expect(comm.lengthSync(), isNot(manual.lengthSync()));

      final (info, run) = await tools.describe(pkp, modules: [module.path]);
      expect(run.ok, isTrue, reason: run.output);
      final sheet = info!.modules.single;
      expect([for (final (c, _) in sheet.classes) c],
          ['SerialClass', 'SerialOverEthernetClass', 'SSHClass']);
      expect(sheet.classes.last.$2, contains("('192.168.254.254', 22023, "));
      final gain = sheet.commands.firstWhere((c) => c.name == 'LineInputGain');
      expect(gain.canSet && gain.canUpdate, isTrue);
      expect([for (final q in gain.qualifiers) q.name], ['Type', 'Input']);
      expect(sheetValues(gain.value), ['-18 to 24 in steps of 0.1 dB']);
      final connection =
          sheet.commands.firstWhere((c) => c.name == 'ConnectionStatus');
      expect(connection.hasStatus && !connection.canSet, isTrue);
    }, timeout: const Timeout(Duration(minutes: 3)));
  }, skip: canRun ? false : 'needs Python and $pkp');
}

/// A Python this machine can run, found without waiting on a future.
PythonCommand? _pythonSync() {
  for (final (exe, pre) in pythonCandidates()) {
    try {
      final r = Process.runSync(exe, [...pre, '--version']);
      final v = '${r.stdout}${r.stderr}'.replaceFirst('Python ', '').trim();
      if (r.exitCode == 0 && pythonVersionOk(v)) {
        return PythonCommand(exe, pre, v);
      }
    } on ProcessException {
      continue;
    }
  }
  return null;
}

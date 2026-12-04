import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/csdu_background.dart';
import 'package:extron_configurator/csdu_deploy.dart';
import 'package:extron_configurator/csdu_processor.dart';
import 'package:extron_configurator/deploy_build.dart';

/// Deploy with CSDU: built rooms sent out through the ControlScript
/// Deployment Utility, one after another. Nothing here touches CSDU: the
/// runner is a fake.
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('csdu_deploy_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('a built room\'s project descriptor is <Room>/<Room>.json', () {
    final room = path.join(tmp.path, 'ARTS115');
    expect(csduProjectFile(room), isNull);
    File(path.join(room, 'ARTS115.json')).createSync(recursive: true);
    expect(csduProjectFile(room), path.join(room, 'ARTS115.json'));
  });

  test('the helper\'s lines and exit codes are read', () {
    expect((CsduLine.parse('STEP Deploying') as CsduStep).text, 'Deploying');
    final m =
        CsduLine.parse('MSG Error|BSS104 - Project deployment failed.')
            as CsduMessage;
    expect(m.severity, 'Error');
    expect(m.message, 'BSS104 - Project deployment failed.');
    expect(m.isError, isTrue);
    expect((CsduLine.parse('MSG no bar') as CsduMessage).severity, '?');
    final r =
        CsduLine.parse('RESULT 2 CSDU reported the deployment failed')
            as CsduResult;
    expect(r.code, 2);
    expect(CsduLine.parse('At line:1 char:1'), isA<CsduText>());

    expect(CsduDeployStatus.fromExitCode(0), CsduDeployStatus.deployed);
    expect(
      CsduDeployStatus.fromExitCode(0, dryRun: true),
      CsduDeployStatus.loaded,
    );
    expect(CsduDeployStatus.fromExitCode(2), CsduDeployStatus.failed);
    expect(CsduDeployStatus.fromExitCode(3), CsduDeployStatus.needsInput);
    expect(CsduDeployStatus.fromExitCode(4), CsduDeployStatus.timedOut);
    expect(CsduDeployStatus.fromExitCode(6), CsduDeployStatus.noProject);
    expect(CsduDeployStatus.fromExitCode(7), CsduDeployStatus.wrongSystem);
    expect(CsduDeployStatus.fromExitCode(8), CsduDeployStatus.csduOpen);
    expect(CsduDeployStatus.fromExitCode(1), CsduDeployStatus.notRun);
  });

  test(
    'the helper script is a single PowerShell file with every exit path',
    () async {
      expect(kCsduDeployScript, contains('param('));
      for (final code in [
        'Exit-With 0',
        'Exit-With 2',
        'Exit-With 3',
        'Exit-With 4',
        'Exit-With 5',
        'Exit-With 6',
        'Exit-With 7',
      ]) {
        expect(kCsduDeployScript, contains(code));
      }
      // CSDU's own endings, a whole project's and Deploy Code Only's - the
      // code-only one was missed once, and the queue sat out its timeout.
      for (final s in [
        'Project deployment started',
        'Project deployment completed|Deploy code only is successfully completed',
        'Project deployment failed|Deploy code only failed|Project Validation not successfully completed',
      ]) {
        expect(kCsduDeployScript, contains(s));
      }
      // The guards against deploying a project CSDU had loaded before.
      expect(kCsduDeployScript, contains('Get-LoadedProject'));
      expect(kCsduDeployScript, contains('Send-Nudge'));
      expect(kCsduDeployScript, contains(r'$settleSec'));
      // A file dialog that stays open is cancelled, never trusted.
      expect(kCsduDeployScript, contains('did not take the file'));
      expect(kCsduDeployScript, contains('-NoDeploy'.substring(1)));
      final f = await writeCsduScript();
      final bytes = File(f).readAsBytesSync();
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
    },
  );

  group('rooms go one after another', () {
    Future<(Map<String, CsduDeployStatus>, List<String>)> run(
      Map<String, int> codes, {
      bool stopOnFailure = true,
      bool dryRun = false,
      bool Function()? shouldStop,
    }) async {
      final order = <String>[];
      final results = await deployRoomsWithCsdu(
        {for (final r in codes.keys) r: '$r.json'},
        runner:
            (
              project, {
              required codeOnly,
              required dryRun,
              required onLine,
              required started,
            }) async {
              order.add(project);
              onLine('STEP Deploying');
              return codes[path.basenameWithoutExtension(project)]!;
            },
        dryRun: dryRun,
        stopOnFailure: stopOnFailure,
        onLine: (_, _) {},
        shouldStop: shouldStop,
      );
      return (results, order);
    }

    test('all deploy, in order', () async {
      final (r, order) = await run({'A': 0, 'B': 0, 'C': 0});
      expect(order, ['A.json', 'B.json', 'C.json']);
      expect(r.values, everyElement(CsduDeployStatus.deployed));
    });

    test('a failure skips the rest unless told to go on', () async {
      final (r, order) = await run({'A': 0, 'B': 2, 'C': 0});
      expect(order, ['A.json', 'B.json']);
      expect(r, {
        'A': CsduDeployStatus.deployed,
        'B': CsduDeployStatus.failed,
        'C': CsduDeployStatus.skipped,
      });
      final (r2, order2) = await run({
        'A': 0,
        'B': 3,
        'C': 0,
      }, stopOnFailure: false);
      expect(order2, ['A.json', 'B.json', 'C.json']);
      expect(r2['B'], CsduDeployStatus.needsInput);
      expect(r2['C'], CsduDeployStatus.deployed);
    });

    test('a deployment of the wrong system always ends the queue', () async {
      final (r, order) = await run({'A': 7, 'B': 0}, stopOnFailure: false);
      expect(order, ['A.json']);
      expect(r['A'], CsduDeployStatus.wrongSystem);
      expect(r['B'], CsduDeployStatus.skipped);
    });

    test('Stop ends the run between rooms', () async {
      var n = 0;
      final (r, order) = await run({
        'A': 0,
        'B': 0,
        'C': 0,
      }, shouldStop: () => n++ >= 2);
      expect(order, ['A.json']);
      expect(r['B'], CsduDeployStatus.stopped);
      expect(r['C'], CsduDeployStatus.stopped);
    });

    test('a dry run only loads', () async {
      final (r, _) = await run({'A': 0}, dryRun: true);
      expect(r['A'], CsduDeployStatus.loaded);
    });

    test('a pause comes before every room after the first one run', () async {
      final events = <String>[];
      await deployRoomsWithCsdu(
        {'A': 'A.json', 'B': 'B.json', 'C': 'C.json'},
        runner:
            (
              project, {
              required codeOnly,
              required dryRun,
              required onLine,
              required started,
            }) async {
              events.add('run $project');
              return 0;
            },
        onLine: (_, _) {},
        onRoom: (r, s) => events.add('$r ${s.name}'),
        after: (r, _) async => events.add('after $r'),
        between: (next) async => events.add('pause $next'),
      );
      expect(events, [
        'run A.json', 'A deployed', 'after A',
        'pause B',
        'run B.json', 'B deployed', 'after B',
        'pause C',
        'run C.json', 'C deployed', 'after C',
      ]);
      // No pause after a failure that ends the queue.
      final halted = <String>[];
      await deployRoomsWithCsdu(
        {'A': 'A.json', 'B': 'B.json'},
        runner:
            (
              project, {
              required codeOnly,
              required dryRun,
              required onLine,
              required started,
            }) async => 2,
        onLine: (_, _) {},
        between: (next) async => halted.add(next),
      );
      expect(halted, isEmpty);
    });

    test('CSDU open on the desktop always ends the queue', () async {
      final (r, order) = await run({'A': 8, 'B': 0}, stopOnFailure: false);
      expect(order, ['A.json']);
      expect(r['A'], CsduDeployStatus.csduOpen);
      expect(r['B'], CsduDeployStatus.skipped);
    });

    test('a failed push skips CSDU for that room; after runs on success', () async {
      final ran = <String>[];
      final after = <String>[];
      final r = await deployRoomsWithCsdu(
        {'A': 'A.json', 'B': 'B.json', 'C': 'C.json'},
        runner:
            (
              project, {
              required codeOnly,
              required dryRun,
              required onLine,
              required started,
            }) async {
              ran.add(project);
              return 0;
            },
        stopOnFailure: false,
        onLine: (_, _) {},
        before: (room, _) async {
          if (room == 'C') throw StateError('no network');
          return room != 'B';
        },
        after: (room, _) async => after.add(room),
      );
      expect(ran, ['A.json']);
      expect(after, ['A']);
      expect(r['B'], CsduDeployStatus.pushFailed);
      expect(r['C'], CsduDeployStatus.pushFailed);
    });
  });

  group('the processor side', () {
    test('a room finds its one processors.json entry', () {
      final list = [
        {'roomName': 'BSS 108', 'ipAddress': '10.0.0.8', 'password': 'pw'},
        {'roomName': 'ARTS 115', 'ipAddress': '10.0.0.15', 'password': 'a'},
        {'roomName': 'ARTS-115', 'ipAddress': '10.0.0.16', 'password': 'b'},
      ];
      final t = processorForRoom(list, 'BSS108')!;
      expect((t.roomName, t.ip, t.password), ('BSS 108', '10.0.0.8', 'pw'));
      // Two entries for one room: no guess about where files go.
      expect(processorForRoom(list, 'ARTS115'), isNull);
      expect(processorForRoom(list, 'CRSC101'), isNull);
    });

    test('a WhereUsed "not found" is explained from the python and the sheet',
        () {
      final room = path.join(tmp.path, 'dist', 'BSS108');
      final sheet = path.join(
          room, 'upload_to_root', 'MainTLP_WhereUsedReportSheet.csv');
      File(sheet)
        ..createSync(recursive: true)
        ..writeAsStringSync('"ID","Type","Name","Page","Description"\n'
            '"131","Label","Lbl_Select_Source","Source_Nav, Huddle",""\n'
            '"20","Button","Btn_Back","Main",""\n');
      File(path.join(room, 'src', 'ui', 'tlp.py'))
        ..createSync(recursive: true)
        ..writeAsStringSync('"""Generated."""\n'
            'Btn_Main_SwitchCam = 131\n'
            'Lbl_Select_Source = 673\n'
            'Btn_Back = 20  # back\n'
            'STATE_IDLE = 1\n'
            '    Indented = 5\n');
      final ui = readUiNames(room);
      expect(ui.map((u) => '${u.name}=${u.id} ${u.file}'), [
        'Btn_Main_SwitchCam=131 tlp.py',
        'Lbl_Select_Source=673 tlp.py',
        'Btn_Back=20 tlp.py',
      ]);
      final out = explainWhereUsed([
        '2026-12-04 10:55:09 ERROR root __WhereUsed: Button 131 not found for MainTLP',
        '2026-12-04 10:55:10 ERROR root __WhereUsed: Button 131 not found for MainTLP',
        '2026-12-04 10:55:09 ERROR root __WhereUsed: Label 673 not found for MainTLP',
        'Traceback: something else',
      ], [sheet], ui: ui);
      const csv = 'MainTLP_WhereUsedReportSheet.csv';
      expect(out, [
        'Button 131 on MainTLP',
        '  python: Btn_Main_SwitchCam = 131 (tlp.py)',
        '  $csv: ID 131 is Label "Lbl_Select_Source" on page "Source_Nav, Huddle" - not a Button',
        '  $csv: no control named Btn_Main_SwitchCam',
        'Label 673 on MainTLP',
        '  python: Lbl_Select_Source = 673 (tlp.py)',
        '  $csv: no ID 673',
        '  $csv: Lbl_Select_Source is ID 131 (Label "Lbl_Select_Source" on page "Source_Nav, Huddle") - the python says 673, so src/ui is out of date with the sheet',
      ]);
      // Looked up by name, as the Look up... box does.
      expect(
        describeControl('btn_back',
            sheet: readWhereUsed(sheet), sheetName: csv, ui: ui),
        [
          'btn_back',
          '  python: Btn_Back = 20 (tlp.py)',
          '  $csv: ID 20 is Button "Btn_Back" on page "Main"',
        ],
      );
    });

    test('config.json from the room; WhereUsed from the room, else base', () {
      final template = path.join(tmp.path, 'tpl');
      final base = path.join(template, 'base', 'assets', 'upload_to_root');
      File(path.join(base, 'MainTLP_WhereUsedReportSheet.csv'))
          .createSync(recursive: true);
      final room = path.join(tmp.path, 'dist', 'BSS108');
      final up = path.join(room, 'upload_to_root');
      File(path.join(up, 'config.json')).createSync(recursive: true);
      var f = rootFilesFor(room, template);
      expect(f.config, path.join(up, 'config.json'));
      expect(f.whereUsed, [path.join(base, 'MainTLP_WhereUsedReportSheet.csv')]);
      File(path.join(up, 'MainTLP_WhereUsedReportSheet.csv')).createSync();
      f = rootFilesFor(room, template);
      expect(f.whereUsed, [path.join(up, 'MainTLP_WhereUsedReportSheet.csv')]);
      expect(rootFilesFor(path.join(tmp.path, 'none'), template).config, isNull);
      // A sheet chosen for all rooms, or for this one, replaces the found one.
      expect(withWhereUsed(f, null).whereUsed, f.whereUsed);
      final chosen = withWhereUsed(f, 'C:/x/Other_WhereUsed.csv');
      expect(chosen.whereUsed, ['C:/x/Other_WhereUsed.csv']);
      expect(chosen.config, f.config);
    });

    test('nothing is sent without a config.json', () async {
      final sftp = _FakeProcessor();
      final lines = <String>[];
      final ok = await pushRootFiles(
        sftp,
        const ProcessorTarget('BSS 108', '10.0.0.8', 'pw'),
        const RootFiles(null, ['w.csv']),
        onLine: lines.add,
      );
      expect(ok, isFalse);
      expect(sftp.uploads, isEmpty);
      expect(lines.single, contains('config.json'));
    });

    test('config.json and the WhereUsed sheet can each be left out', () async {
      const t = ProcessorTarget('BSS 108', '10.0.0.8', 'pw');
      const files = RootFiles('c/config.json', ['c/Main_WhereUsed.csv']);
      Future<List<String>> send({bool config = true, bool whereUsed = true}) async {
        final sftp = _FakeProcessor();
        expect(
          await pushRootFiles(sftp, t, files,
              onLine: (_) {}, config: config, whereUsed: whereUsed),
          isTrue,
        );
        return [for (final u in sftp.uploads) u.$3];
      }

      expect(await send(), ['/config.json', '/Main_WhereUsed.csv']);
      expect(await send(whereUsed: false), ['/config.json']);
      expect(await send(config: false), ['/Main_WhereUsed.csv']);
      expect(await send(config: false, whereUsed: false), isEmpty);
      // Left out, a missing file is no failure; asked for, it is.
      final sftp = _FakeProcessor();
      expect(
        await pushRootFiles(sftp, t, const RootFiles('c/config.json', []),
            onLine: (_) {}, whereUsed: false),
        isTrue,
      );
      expect(
        await pushRootFiles(sftp, t, const RootFiles('c/config.json', []),
            onLine: (_) {}),
        isFalse,
      );
    });

    test('log scan: errors and warnings, once each, since the deploy', () {
      const csv =
          "2026-12-04 09:00:00.1,Logger,error,'Old error before the deploy'\n"
          "2026-12-04 10:00:01.1,DEBUG,Print,'WARNING: Email is off'\n"
          "2026-12-04 10:00:01.2,Logger,warning,'Email is off'\n"
          "2026-12-04 10:00:02.1,DEBUG,Print,'EXCEPTION:VirtualUI:Traceback (most recent call last):\\nAttributeError: x'\n"
          "2026-12-04 10:00:03.1,Logger,error,'Switcher did not answer'\n"
          "2026-12-04 10:00:04.1,Logger,info,'command_source_error_event skipped'\n";
      final since = DateTime(2026, 12, 4, 10);
      final now = DateTime(2026, 12, 4, 10, 2);
      var r = scanLogText(csv, since: since, now: now);
      expect(r.errors, hasLength(2));
      expect(r.errors.last, contains('Switcher did not answer'));
      expect(r.warnings, 2);
      // The processor's clock is hours off this PC's: the whole log counts.
      r = scanLogText(csv, since: since, now: DateTime(2026, 12, 4, 18));
      expect(r.errors, hasLength(3));

      const program =
          'Program started\n'
          'Traceback (most recent call last):\n'
          '  File "/var/nortxe/proj/eup/system.py", line 616, in startup\n'
          "NameError: name 'x' is not defined\n";
      r = scanLogText(program);
      expect(r.errors, ["NameError: name 'x' is not defined"]);
      expect(LogFindings(errors: r.errors).summary, 'Logs: 1 error');

      // A processor's program log, as BSS108 wrote it on 2026-12-04.
      const levels =
          '2026-12-04 10:55:04 INFO root Environment Check: traceback_allowed = True\n'
          '2026-12-04 10:55:09 ERROR root __WhereUsed: Button 131 not found for MainTLP\n'
          '2026-12-04 10:55:10 ERROR root __WhereUsed: Label 673 not found for MainTLP\n'
          '2026-12-04 10:55:30 WARNING root TLP Status (MainTLP): Offline\n';
      r = scanLogText(levels);
      expect(r.errors, [
        'ERROR root __WhereUsed: Button 131 not found for MainTLP',
        'ERROR root __WhereUsed: Label 673 not found for MainTLP',
      ]);
      expect(r.warnings, 1);
    });

    test('logs are pulled from both folders and scanned', () async {
      final sftp = _FakeProcessor(
        logs: {
          '/ProgramLogs/': {'ProgramLog-1.log': 'ok\n'},
          '/DebugLogs/': {
            'DebugLog-1.csv':
                "${DateTime.now().toIso8601String().replaceFirst('T', ' ')},Logger,error,'Boom'\n",
          },
        },
      );
      final f = await checkProcessorLogs(
        sftp,
        const ProcessorTarget('BSS 108', '10.0.0.8', 'pw'),
        DateTime.now().subtract(const Duration(minutes: 1)),
        path.join(tmp.path, 'logs'),
        onLine: (_) {},
      );
      expect(f.files, hasLength(2));
      expect(f.errors.single, contains('Boom'));
      final none = await checkProcessorLogs(
        _FakeProcessor(),
        const ProcessorTarget('BSS 108', '10.0.0.8', 'pw'),
        DateTime.now(),
        path.join(tmp.path, 'logs2'),
        onLine: (_) {},
      );
      expect(none.problem, contains('no program or debug log'));
      final down = await checkProcessorLogs(
        _FakeProcessor(fail: true),
        const ProcessorTarget('BSS 108', '10.0.0.8', 'pw'),
        DateTime.now(),
        path.join(tmp.path, 'logs3'),
        onLine: (_) {},
      );
      expect(down.problem, contains('could not read'));
      expect(down.clean, isFalse);
    });

    test('the background launcher hides CSDU and reports CSDU open', () {
      expect(kCsduBackgroundScript, contains('CreateDesktop'));
      expect(kCsduBackgroundScript, contains('RESULT 8'));
      expect(kCsduBackgroundScript, contains('Out-Line "PID'));
      expect(kCsduDeployScript, contains(r'[string]$LogFile'));
    });
  });

  testWidgets('picked rooms queue up: built, then deployed only after asking', (
    tester,
  ) async {
    final root = path.join(tmp.path, 'ControlScript-Template');
    File(path.join(root, kLocalBuildScript)).createSync(recursive: true);
    for (final r in ['ARTS107', 'BSS108', 'CRSC101']) {
      File(
        path.join(root, 'rooms', r, 'code', 'upload_to_root', 'config.json'),
      ).createSync(recursive: true);
    }
    File(
      path.join(root, 'base', 'assets', 'upload_to_root',
          'MainTLP_WhereUsedReportSheet.csv'),
    ).createSync(recursive: true);
    final dest = path.join(tmp.path, 'send');
    final p = AppStateProvider(autoLoadSettings: false)
      ..deployTemplatePath = root
      ..deployOutputPath = dest
      ..processors = [
        {'roomName': 'ARTS 107', 'ipAddress': '10.0.0.7', 'password': 'pw'},
        {'roomName': 'CRSC 101', 'ipAddress': '10.0.0.101', 'password': 'pw'},
      ];
    // Written after the deployment starts, as a real error would be.
    final now = DateTime.now()
        .add(const Duration(minutes: 1))
        .toIso8601String()
        .replaceFirst('T', ' ');
    final processor = _FakeProcessor(
      logs: {
        '/DebugLogs/': {
          'DebugLog-1.csv': "$now,Logger,error,'Display did not answer'\n",
        },
      },
    );
    final notes = <String>[];

    final built = <List<String>>[];
    Future<int> build(
      String at,
      List<String> args,
      void Function(String) onLine,
      void Function(Process) started,
    ) async {
      final rooms = args
          .where((a) => !a.startsWith('-') && a != kLocalBuildScript)
          .toList();
      built.add(rooms);
      for (final r in rooms) {
        for (final f in ['$r.json', 'src/main.py', 'upload_to_root/config.json']) {
          File(path.join(root, 'dist', r, f)).createSync(recursive: true);
        }
      }
      onLine('Built, but NOT safe to upload: BSS108');
      return 1;
    }

    final deployed = <String>[];
    Future<int> csdu(
      String project, {
      required bool codeOnly,
      required bool dryRun,
      required void Function(String) onLine,
      required void Function(Process) started,
    }) async {
      deployed.add('${path.basename(project)}${dryRun ? ' (dry)' : ''}');
      onLine('MSG Info|x - Project deployment completed.');
      onLine('RESULT 0 Deployment completed');
      return 0;
    }

    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppStateProvider>.value(
        value: p,
        child: MaterialApp(
          home: Scaffold(
            body: DeployBuildDialog(
              runner: build,
              csduRunner: csdu,
              csduAvailable: () => true,
              csduBackgroundRunner: csdu,
              processorFiles: processor,
              logWait: Duration.zero,
              roomPause: Duration.zero,
              notify: (t, b) async => notes.add('$t: $b'),
              csduPids: () async => <int>{},
              closeCsdu: (_) async => 0,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('csdu_deploy_section')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('deploy_build_all')));
    await tester.pump();
    // Nothing is built yet, so only Build and deploy can start.
    expect(find.byKey(const ValueKey('csdu_unbuilt')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('csdu_deploy_go')))
          .onPressed,
      isNull,
    );

    Future<void> settle() async {
      await tester.runAsync(() async {
        for (var i = 0; i < 100; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await tester.pump();
          if (find.byType(LinearProgressIndicator).evaluate().isEmpty &&
              find
                  .byKey(const ValueKey('csdu_deploy_confirm'))
                  .evaluate()
                  .isEmpty &&
              i > 5) {
            break;
          }
        }
      });
      await tester.pumpAndSettle();
    }

    // Cancel: nothing is built or deployed.
    await tester.ensureVisible(
      find.byKey(const ValueKey('csdu_build_and_deploy')),
    );
    await tester.tap(find.byKey(const ValueKey('csdu_build_and_deploy')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('csdu_deploy_confirm')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('csdu_deploy_confirm')),
        matching: find.textContaining(
          'ARTS107 (10.0.0.7), BSS108, CRSC101 (10.0.0.101)',
        ),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(built, isEmpty);
    expect(deployed, isEmpty);

    // Go: all three built; BSS108 fails its check and is not deployed.
    await tester.tap(find.byKey(const ValueKey('csdu_build_and_deploy')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('csdu_deploy_confirm_go')));
      await tester.pump();
    });
    await settle();
    expect(built, [
      ['ARTS107', 'BSS108', 'CRSC101'],
    ]);
    expect(deployed, ['ARTS107.json', 'CRSC101.json']);
    expect(find.text('ARTS107: Deployed'), findsOneWidget);
    expect(find.text('CRSC101: Deployed'), findsOneWidget);
    // A bar for each room and one for them all, every one full.
    expect(find.text('2 of 2 rooms done'), findsOneWidget);
    for (final k in ['csdu_overall_progress', 'csdu_progress_ARTS107', 'csdu_progress_CRSC101']) {
      expect(
        tester.widget<LinearProgressIndicator>(find.byKey(ValueKey(k))).value,
        1.0,
      );
    }
    expect(
      find.byKey(const ValueKey('csdu_deploy_result_BSS108')),
      findsNothing,
    );
    expect(
      find.textContaining('Not deployed (no shippable build): BSS108'),
      findsOneWidget,
    );
    // config.json and the WhereUsed sheet (from base) went to each processor
    // first; each processor's logs were read after.
    expect(processor.uploads, [
      ('10.0.0.7', 'config.json', '/config.json'),
      ('10.0.0.7', 'MainTLP_WhereUsedReportSheet.csv',
          '/MainTLP_WhereUsedReportSheet.csv'),
      ('10.0.0.101', 'config.json', '/config.json'),
      ('10.0.0.101', 'MainTLP_WhereUsedReportSheet.csv',
          '/MainTLP_WhereUsedReportSheet.csv'),
    ]);
    expect(find.byKey(const ValueKey('csdu_logs_ARTS107')), findsOneWidget);
    expect(find.text('Logs: 1 error'), findsNWidgets(2));
    expect(find.textContaining('Display did not answer'), findsWidgets);
    expect(notes, contains(startsWith('ARTS107 deployed - check its logs')));
    expect(notes.last, startsWith('Deployment finished with problems'));

    // The deployment is kept in a folder by date: the run's log and summary,
    // and per room its deploy.log beside the logs pulled from its processor.
    final runs = Directory(path.join(dest, 'deployments')).listSync();
    expect(runs, hasLength(1));
    final run = runs.single.path;
    expect(path.basename(run), matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}-\d{2}-\d{2}$')));
    expect(File(path.join(run, 'deployment.log')).existsSync(), isTrue);
    final summaryText = File(path.join(run, 'summary.txt')).readAsStringSync();
    expect(summaryText, contains('ARTS107 (10.0.0.7): Deployed'));
    expect(summaryText, contains('Display did not answer'));
    for (final r in ['ARTS107', 'CRSC101']) {
      final log = File(path.join(run, r, 'deploy.log')).readAsStringSync();
      expect(log, contains('[$r] Sending config.json and the WhereUsed sheet'));
      // Every line says when it happened, and the log check's result is in.
      expect(
        log.trim().split('\n'),
        everyElement(matches(RegExp(r'^\d\d:\d\d:\d\d \['))),
      );
      expect(log, contains('[$r] Logs: '));
      expect(File(path.join(run, r, 'DebugLog-1.csv')).existsSync(), isTrue);
    }
    expect(Directory(path.join(run, 'BSS108')).existsSync(), isFalse);

    // Each room's logs open in the dialog, deploy.log first.
    await tester.ensureVisible(
      find.byKey(const ValueKey('csdu_view_logs_ARTS107')),
    );
    await tester.tap(find.byKey(const ValueKey('csdu_view_logs_ARTS107')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('csdu_room_logs_ARTS107')), findsOneWidget);
    expect(find.text('deploy.log'), findsOneWidget);
    await tester.tap(find.text('DebugLog-1.csv'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Display did not answer', findRichText: true),
        findsWidgets);
    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('csdu_room_logs_ARTS107')),
      matching: find.text('Close'),
    ));
    await tester.pumpAndSettle();

    // The dry run loads every room built into the distribution folder (not
    // BSS108, which was never copied out) and asks nothing.
    deployed.clear();
    await tester.ensureVisible(find.byKey(const ValueKey('csdu_dry_run')));
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('csdu_dry_run')));
      await tester.pump();
    });
    await settle();
    expect(find.byKey(const ValueKey('csdu_deploy_confirm')), findsNothing);
    expect(deployed, ['ARTS107.json (dry)', 'CRSC101.json (dry)']);
    // A dry run sends nothing and reads no logs.
    expect(processor.uploads, hasLength(4));
    expect(tester.takeException(), isNull);
  }, skip: !Platform.isWindows);
}

/// A processor for the tests: records uploads and serves [logs]
/// (folder -> file name -> text), or fails every call with [fail].
class _FakeProcessor implements ProcessorFiles {
  final Map<String, Map<String, String>> logs;
  final bool fail;
  final List<(String, String, String)> uploads = [];
  _FakeProcessor({this.logs = const {}, this.fail = false});

  @override
  Future<void> upload(
    ProcessorTarget target,
    String localPath,
    String remotePath,
  ) async {
    if (fail) throw const SocketException('unreachable');
    uploads.add((target.ip, path.basename(localPath), remotePath));
  }

  @override
  Future<List<String>> downloadChangedSince(
    ProcessorTarget target,
    String remoteDir,
    DateTime since,
    String localDir,
  ) async {
    if (fail) throw const SocketException('unreachable');
    final out = <String>[];
    for (final MapEntry(key: name, value: text)
        in (logs[remoteDir] ?? const {}).entries) {
      final f = File(path.join(localDir, name))..createSync(recursive: true);
      f.writeAsStringSync(text);
      out.add(f.path);
    }
    return out;
  }
}

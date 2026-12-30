import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/deploy_build.dart';

/// Build for Deployment: the template's local_build.py, run from the app.
void main() {
  late Directory tmp;
  late String root;

  /// A template: local_build.py, two rooms, and ARTS107's config.
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('deploy_build_');
    root = path.join(tmp.path, 'ControlScript-Template');
    File(path.join(root, kLocalBuildScript)).createSync(recursive: true);
    for (final r in ['BSS108', 'ARTS107']) {
      File(path.join(root, 'rooms', r, 'code', 'upload_to_root', 'config.json'))
          .createSync(recursive: true);
    }
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  String config(String room) =>
      path.join(root, 'rooms', room, 'code', 'upload_to_root', 'config.json');

  /// What local_build.py leaves in dist for [room].
  void built(String room, {List<String> extras = const []}) {
    for (final f in [
      'main.py',
      'upload_to_root/config.json',
      'upload_to_root/MainTLP_WhereUsedReportSheet.csv',
      ...extras,
    ]) {
      File(path.join(root, 'dist', room, f)).createSync(recursive: true);
    }
  }

  test('the template and room are found from the open config', () {
    expect(controlScriptRootOf(config('ARTS107')), root);
    expect(controlScriptRootOf(root), root);
    expect(controlScriptRootOf(tmp.path), isNull);
    expect(controlScriptRootOf(''), isNull);
    expect(templateRoomOf(config('ARTS107'), root), 'ARTS107');
    expect(templateRoomOf(path.join(tmp.path, 'x.json'), root), '');
    expect(templateRooms(root), ['ARTS107', 'BSS108']);
  });

  test('the script always gets its rooms and options, so it never asks', () {
    expect(localBuildArgs(['A', 'B']),
        ['-u', 'local_build.py', 'A', 'B', '--prune-modules']);
    expect(localBuildArgs(['A'], prune: false, skipCheck: true),
        ['-u', 'local_build.py', 'A', '--all-modules', '--skip-check']);
  });

  test('each room\'s outcome is read from the script\'s summary', () {
    const rooms = ['A', 'B', 'C', 'D'];
    expect(
      parseLocalBuild('All 4 room(s) built and passed', rooms, 0).values,
      everyElement(RoomBuildStatus.ready),
    );
    final mixed = parseLocalBuild(
      '1 of 4 room(s) OK.\n'
      'Build failed: B\n'
      'Built, but NOT safe to upload: C, D\n'
      '   Per-room detail: dist/<Room>-platform-check.log',
      rooms,
      1,
    );
    expect(mixed, {
      'A': RoomBuildStatus.ready,
      'B': RoomBuildStatus.failed,
      'C': RoomBuildStatus.notSafe,
      'D': RoomBuildStatus.notSafe,
    });
    // Died before its summary: nothing came out.
    expect(
      parseLocalBuild('Traceback ...', rooms, 1).values,
      everyElement(RoomBuildStatus.failed),
    );
    expect(parseLocalBuild('', ['A'], 0, skipCheck: true),
        {'A': RoomBuildStatus.unchecked});
    expect(RoomBuildStatus.unchecked.shippable, isTrue);
    expect(RoomBuildStatus.notSafe.shippable, isFalse);
  });

  test('a built room is copied out whole, replacing the last one', () async {
    built('ARTS107', extras: [
      'upload_to_root/room_files/ARTS107_cost.json',
      'upload_to_root/.editing/config.json/me@pc.json',
    ]);
    expect(extraRootFiles(path.join(root, 'dist', 'ARTS107')), [
      path.join('.editing', 'config.json', 'me@pc.json'),
      path.join('room_files', 'ARTS107_cost.json'),
    ]);
    final dest = path.join(tmp.path, 'send');
    File(path.join(dest, 'ARTS107', 'stale.py')).createSync(recursive: true);
    final to = await copyBuiltRoom(root, 'ARTS107', dest);
    expect(to, path.join(dest, 'ARTS107'));
    expect(File(path.join(to, 'main.py')).existsSync(), isTrue);
    expect(File(path.join(to, 'upload_to_root', 'config.json')).existsSync(),
        isTrue);
    expect(File(path.join(to, 'stale.py')).existsSync(), isFalse);
    // Into the template's own dist: already there.
    expect(await copyBuiltRoom(root, 'ARTS107', path.join(root, 'dist')),
        path.join(root, 'dist', 'ARTS107'));
  });

  test('WhereUsed choices for all rooms and per room are kept', () async {
    final p = AppStateProvider(autoLoadSettings: false);
    const main = 'C:/wu/MainTLP_WhereUsedReportSheet.csv';
    await p.setDeployWhereUsedAll('MainTLP', main);
    await p.setDeployWhereUsedAll('PodiumTLP', 'C:/wu/p.csv');
    await p.setDeployWhereUsedAll('PodiumTLP', null);
    await p.setDeployWhereUsedRoom('BSS108', 'MainTLP', 'C:/b/MainTLP.csv');
    await p.setDeployWhereUsedRoom('BSS108', 'PodiumTLP', 'C:/b/Pod.csv');
    await p.setDeployWhereUsedRoom('ARTS107', 'MainTLP', 'C:/a/x.csv');
    await p.setDeployWhereUsedRoom('ARTS107', 'MainTLP', null);
    final saved = p.settingsAsJson();
    expect(saved['deployWhereUsedAll'], {'MainTLP': main});
    expect(saved['deployWhereUsedRooms'], {
      'BSS108/MainTLP': 'C:/b/MainTLP.csv',
      'BSS108/PodiumTLP': 'C:/b/Pod.csv',
    });
  });

  testWidgets('the saved template and dist folder win over the open room\'s', (
    tester,
  ) async {
    final other = path.join(tmp.path, 'Other-Template');
    File(path.join(other, kLocalBuildScript)).createSync(recursive: true);
    Directory(path.join(other, 'rooms', 'CRSC101')).createSync(recursive: true);
    final dest = path.join(tmp.path, 'send');
    final p = AppStateProvider(autoLoadSettings: false)
      ..currentConfigPath = config('ARTS107')
      ..deployTemplatePath = other
      ..deployOutputPath = dest;
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppStateProvider>.value(
        value: p,
        child: const MaterialApp(home: Scaffold(body: DeployBuildDialog())),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<SelectableText>(
          find.byKey(const ValueKey('deploy_build_root'))).data,
      other,
    );
    expect(p.deployTemplatePath, other);
    expect(p.deployOutputPath, dest);
    expect(find.textContaining(dest), findsWidgets);
    // An X at the top right, by full screen; no Close at the bottom.
    expect(find.byKey(const ValueKey('deploy_build_close')), findsOneWidget);
    expect(find.text('Close'), findsNothing);
  });

  testWidgets('with nothing built yet, only Deploy waits for a build', (
    tester,
  ) async {
    // No distribution folder at all.
    final dest = path.join(tmp.path, 'not_made_yet');
    final p = AppStateProvider(autoLoadSettings: false)
      ..currentConfigPath = config('ARTS107')
      ..deployOutputPath = dest;
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppStateProvider>.value(
        value: p,
        child: MaterialApp(
          home: Scaffold(
            body: DeployBuildDialog(csduAvailable: () => true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    bool on(String key) {
      final w = tester.widget(find.byKey(ValueKey(key)));
      return switch (w) {
        ButtonStyleButton(:final onPressed) => onPressed != null,
        _ => throw StateError('not a button: $key'),
      };
    }

    expect(on('deploy_build_go'), isTrue);
    expect(on('csdu_build_and_deploy'), isTrue);
    expect(on('csdu_schedule'), isTrue);
    expect(on('csdu_deploy_go'), isFalse);
    expect(on('csdu_dry_run'), isFalse);
    expect(find.byKey(const ValueKey('csdu_unbuilt')), findsOneWidget);
  });

  testWidgets('the open room builds and lands in the distribution folder', (
    tester,
  ) async {
    final dest = path.join(tmp.path, 'send');
    final p = AppStateProvider(autoLoadSettings: false)
      ..currentConfigPath = config('ARTS107')
      ..deployOutputPath = dest;
    List<String>? ran;
    var exit = 0;
    var summary = 'All 1 room(s) built and passed their platform checks.';
    Future<int> fake(
      String at,
      List<String> args,
      void Function(String) onLine,
      void Function(Process) started,
    ) async {
      expect(at, root);
      ran = args;
      for (final r in args.where((a) => !a.startsWith('-') && a != kLocalBuildScript)) {
        built(r, extras: ['upload_to_root/room_files/x.json']);
      }
      onLine('--- Building room ---');
      onLine(summary);
      return exit;
    }

    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppStateProvider>.value(
        value: p,
        child: MaterialApp(
          home: Scaffold(body: DeployBuildDialog(runner: fake)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.widget<SelectableText>(
          find.byKey(const ValueKey('deploy_build_root'))).data,
      root,
    );
    expect(
      tester.widget<FilterChip>(
          find.byKey(const ValueKey('deploy_build_room_ARTS107'))).selected,
      isTrue,
    );
    // Rooms sit under their building; one with nothing picked starts folded.
    expect(find.byKey(const ValueKey('deploy_build_room_BSS108')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('deploy_build_expand_BSS')));
    await tester.pump();
    expect(
      tester.widget<FilterChip>(
          find.byKey(const ValueKey('deploy_build_room_BSS108'))).selected,
      isFalse,
    );
    // The building's box picks every room in it, and clears them again.
    await tester.tap(find.byKey(const ValueKey('deploy_build_building_BSS')));
    await tester.pump();
    expect(
      tester.widget<FilterChip>(
          find.byKey(const ValueKey('deploy_build_room_BSS108'))).selected,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('deploy_build_building_BSS')));
    await tester.pump();
    expect(
      tester.widget<FilterChip>(
          find.byKey(const ValueKey('deploy_build_room_BSS108'))).selected,
      isFalse,
    );
    expect(buildingOf('bss 108'), 'BSS');
    expect(buildingsOf(['BSS108', 'ARTS107', 'BSS104', '123']), ['ARTS', 'BSS']);

    // Full screen, kept in the settings.
    expect(p.deployBuildFullScreen, isFalse);
    await tester.tap(find.byKey(const ValueKey('deploy_build_full_screen')));
    await tester.pump();
    expect(p.deployBuildFullScreen, isTrue);
    expect(p.settingsAsJson()['deployBuildFullScreen'], isTrue);
    // Edge to edge: the whole window, not a box sized by arithmetic.
    expect(tester.getSize(find.byKey(const ValueKey('deploy_build_dialog'))),
        const Size(1400, 1200));
    await tester.tap(find.byKey(const ValueKey('deploy_build_full_screen')));
    await tester.pump();
    expect(p.deployBuildFullScreen, isFalse);

    // The template found from the open room is remembered.
    expect(p.deployTemplatePath, root);

    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('deploy_build_go')));
      await tester.pump();
      // The rooms have no project JSON: warned first, then built anyway.
      expect(find.textContaining('there is no project JSON'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('deploy_build_mismatch_go')));
      await tester.pump();
      for (var i = 0; i < 50 && find.byType(LinearProgressIndicator)
          .evaluate().isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    expect(ran, ['-u', 'local_build.py', 'ARTS107', '--prune-modules']);
    expect(find.text('ARTS107: Built and checked'), findsOneWidget);
    expect(File(path.join(dest, 'ARTS107', 'main.py')).existsSync(), isTrue);
    expect(find.byKey(const ValueKey('deploy_build_extras_ARTS107')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('deploy_build_open_dest')),
        findsOneWidget);

    // Its bar drags the log taller, and the height is kept.
    double logHeight() => tester
        .getSize(find.ancestor(
            of: find.byKey(const ValueKey('deploy_build_log')),
            matching: find.byType(Container)).first)
        .height;
    expect(logHeight(), 220);
    await tester.ensureVisible(
        find.byKey(const ValueKey('deploy_build_log_resize')));
    await tester.pumpAndSettle();
    await tester.drag(
        find.byKey(const ValueKey('deploy_build_log_resize')),
        const Offset(0, 100));
    await tester.pump();
    // No drag slop: the bar keeps under the pointer.
    expect(logHeight(), 320);
    expect(p.deployLogHeight, logHeight());
    expect(p.settingsAsJson()['deployLogHeight'], p.deployLogHeight);

    // Both rooms; BSS108 fails its check and is not copied out.
    await tester.ensureVisible(find.byKey(const ValueKey('deploy_build_all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('deploy_build_all')));
    await tester.pump();
    exit = 1;
    summary = 'Built, but NOT safe to upload: BSS108';
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('deploy_build_go')));
      await tester.pump();
      // The rooms have no project JSON: warned first, then built anyway.
      expect(find.textContaining('there is no project JSON'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('deploy_build_mismatch_go')));
      await tester.pump();
      for (var i = 0; i < 50 && find.byType(LinearProgressIndicator)
          .evaluate().isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    expect(ran, [
      '-u', 'local_build.py', 'ARTS107', 'BSS108', '--prune-modules',
    ]);
    expect(find.text('BSS108: Built, but NOT safe to upload'), findsOneWidget);
    expect(Directory(path.join(dest, 'BSS108')).existsSync(), isFalse);
    expect(tester.takeException(), isNull);
  });

  group('folders per room', () {
    test('room codes match however the name is spelled', () {
      expect(roomCodeKey('THMA_130'), 'thma130');
      expect(roomCodeKey('SCI126A_B'), roomCodeKey('SCI 126A/B'));
      expect(templateRoomFor('arts107', ['BSS108', 'ARTS107']), 'ARTS107');
      expect(templateRoomFor('', ['ARTS107']), '');
    });

    test('templates beside one are searched for the room', () {
      final other = path.join(tmp.path, 'Other-Template');
      File(path.join(other, kLocalBuildScript)).createSync(recursive: true);
      Directory(path.join(other, 'rooms', 'CRSC101'))
          .createSync(recursive: true);
      final found = templatesWithRoom('arts107', [other]);
      expect(found.map((t) => (t.root, t.room)), [(root, 'ARTS107')]);
      expect(templatesWithRoom('nope1', [other]), isEmpty);
    });

    test('each room keeps its own template and distribution folders',
        () async {
      final p = AppStateProvider(autoLoadSettings: false);
      await p.setDeployFoldersForRoom('thma130', template: 'C:/t');
      await p.setDeployFoldersForRoom('thma130', output: 'C:/out');
      await p.setDeployFoldersForRoom('sci124', template: 'C:/s');
      await p.setDeployFoldersForRoom('sci124', template: '');
      expect(p.settingsAsJson()['deployFoldersByRoom'], {
        'thma130': {'template': 'C:/t', 'output': 'C:/out'},
      });
    });

    testWidgets('a room missing from the template gets a recommendation',
        (tester) async {
      final other = path.join(tmp.path, 'Other-Template');
      File(path.join(other, kLocalBuildScript)).createSync(recursive: true);
      Directory(path.join(other, 'rooms', 'CRSC101'))
          .createSync(recursive: true);
      final p = AppStateProvider(autoLoadSettings: false)
        ..currentConfigPath = path.join(tmp.path, 'ARTS_107_config.json')
        ..deployTemplatePath = other;
      p.roomConfig = {
        'SYSTEM_SETUP': {'gve_bldg': 'ARTS', 'gve_room': '107'},
      };
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      Future<void> open() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          ChangeNotifierProvider<AppStateProvider>.value(
            value: p,
            child:
                const MaterialApp(home: Scaffold(body: DeployBuildDialog())),
          ),
        );
        await tester.pumpAndSettle();
      }

      String shownRoot() => tester
          .widget<SelectableText>(
              find.byKey(const ValueKey('deploy_build_root')))
          .data!;

      await open();
      expect(shownRoot(), other);
      expect(find.byKey(const ValueKey('deploy_build_room_not_here')),
          findsOneWidget);
      await tester.tap(find.text('Use ControlScript-Template (ARTS107)'));
      await tester.pumpAndSettle();
      expect(shownRoot(), root);
      expect(find.byKey(const ValueKey('deploy_build_room_not_here')),
          findsNothing);
      expect(p.deployFoldersByRoom['arts107'], {'template': root});

      // Another room's template used since: this room still gets its own.
      p.deployTemplatePath = other;
      await open();
      expect(shownRoot(), root);
    });
  });

  testWidgets('minimized, the build runs in a corner panel and the app is '
      'usable', (tester) async {
    final p = AppStateProvider(autoLoadSettings: false)
      ..currentConfigPath = config('ARTS107');
    final finish = Completer<int>();
    Future<int> fake(
      String at,
      List<String> args,
      void Function(String) onLine,
      void Function(Process) started,
    ) {
      onLine('--- Building room: ARTS107 ---');
      onLine('ERROR: module foo not found');
      return finish.future;
    }

    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final typed = TextEditingController();
    await tester.pumpWidget(
      ChangeNotifierProvider<AppStateProvider>.value(
        value: p,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  TextField(key: const ValueKey('beneath'), controller: typed),
                  TextButton(
                    onPressed: () =>
                        showDeployBuildDialog(context, runner: fake),
                    child: const Text('Open'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('deploy_build_go')));
    await tester.pumpAndSettle();
    final mismatch = find.byKey(const ValueKey('deploy_build_mismatch_go'));
    if (mismatch.evaluate().isNotEmpty) {
      await tester.tap(mismatch);
      await tester.pump();
    }
    await tester.tap(find.byKey(const ValueKey('deploy_build_minimize')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('deploy_build_dialog')), findsNothing);
    expect(
      tester.widget<Text>(
          find.byKey(const ValueKey('deploy_build_mini_status'))).data,
      'Building ARTS107 (1 of 1)',
    );
    expect(find.text('ERROR: module foo not found'), findsOneWidget);
    // Busy: no close on the panel.
    expect(find.byKey(const ValueKey('deploy_build_mini_close')), findsNothing);

    // The app beneath takes clicks and typing.
    await tester.tap(find.byKey(const ValueKey('beneath')));
    await tester.enterText(find.byKey(const ValueKey('beneath')), 'edited');
    await tester.pump();
    expect(typed.text, 'edited');

    finish.complete(1);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('deploy_build_mini_close')),
        findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('deploy_build_restore')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('deploy_build_dialog')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('deploy_build_close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('deploy_build_dialog')), findsNothing);
  });
}

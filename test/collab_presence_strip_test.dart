import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/collab/collab_controller.dart';
import 'package:extron_configurator/collab/collab_widgets.dart';
import 'package:extron_configurator/collab/presence.dart';

/// Who else is editing, on the top bar: a few chips, the rest in a list, and
/// where each of them is.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('presence_strip_'));
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('five editors: three chips and the rest in a list, with where',
      (tester) async {
    final p = AppStateProvider(
      autoLoadSettings: false,
      collabIdentity: const CollabIdentity(user: 'me', machine: 'MY-PC'),
    )..collab.enabled = true;
    final file = path.join(dir.path, 'Job_project.json');
    await tester.runAsync(() async {
      p.newProject(name: 'Job');
      await p.saveProject(to: file);
      final now = DateTime.now();
      for (final (i, user) in ['ann', 'ben', 'cat', 'dee', 'eve'].indexed) {
        await PresenceBoard(file).announce(EditorPresence(
          user: user,
          machine: '$user-PC',
          since: now,
          heartbeat: now,
          unsaved: true,
          room: 'BSS 10$i',
          tab: 'Cost',
        ));
      }
      await p.collab.tick();
    });
    expect(p.collab.othersOn(CollabDocKind.project), hasLength(5));

    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppStateProvider>.value(
        value: p,
        child: const MaterialApp(
          home: Scaffold(
            body: Center(child: CollabPresenceStrip(tab: AppTab.project)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CollabEditorAvatar), findsNWidgets(kCollabChipsShown));
    // The room each is in, on the chip.
    expect(find.text('ann · BSS 100'), findsOneWidget);
    expect(find.text('+2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('collab_more_editors')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('collab_more_dee')), findsOneWidget);
    expect(find.byKey(const ValueKey('collab_more_eve')), findsOneWidget);
    expect(find.textContaining('BSS 104, on Cost'), findsOneWidget);
    p.dispose();
  });

  testWidgets('a full bar shows editors as icons, names on hover',
      (tester) async {
    final p = AppStateProvider(
      autoLoadSettings: false,
      collabIdentity: const CollabIdentity(user: 'me', machine: 'MY-PC'),
    )..collab.enabled = true;
    final file = path.join(dir.path, 'Job_project.json');
    await tester.runAsync(() async {
      p.newProject(name: 'Job');
      await p.saveProject(to: file);
      final now = DateTime.now();
      for (final user in ['ann', 'ben']) {
        await PresenceBoard(file).announce(EditorPresence(
          user: user,
          machine: '$user-PC',
          since: now,
          heartbeat: now,
          room: 'BSS 100',
          tab: 'Cost',
        ));
      }
      await p.collab.tick();
    });

    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> pumpAt(double shareWidth) => tester.pumpWidget(
          ChangeNotifierProvider<AppStateProvider>.value(
            value: p,
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: CollabPresenceStrip(
                    tab: AppTab.project,
                    shareWidth: shareWidth,
                  ),
                ),
              ),
            ),
          ),
        );

    // Plenty of room: names on the chips.
    await pumpAt(1200);
    await tester.pumpAndSettle();
    expect(find.text('ann · BSS 100'), findsOneWidget);
    expect(find.byKey(const ValueKey('collab_editor_compact_ann')),
        findsNothing);

    // Crowded: icons only, the rest in the hover.
    await pumpAt(400);
    await tester.pumpAndSettle();
    expect(find.text('ann · BSS 100'), findsNothing);
    expect(find.byKey(const ValueKey('collab_editor_compact_ann')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('collab_editor_compact_ben')),
        findsOneWidget);
    final tip = tester.widget<Tooltip>(find
        .ancestor(
          of: find.byKey(const ValueKey('collab_editor_compact_ann')),
          matching: find.byType(Tooltip),
        )
        .first);
    expect(tip.richMessage!.toPlainText(), contains('ann on ann-PC'));
    expect(tip.richMessage!.toPlainText(), contains('BSS 100, on Cost'));
    p.dispose();
  });

  testWidgets('on a phone the strip stays in its slot, beside the export '
      'button', (tester) async {
    final p = AppStateProvider(
      autoLoadSettings: false,
      collabIdentity: const CollabIdentity(user: 'me', machine: 'MY-PC'),
    )..collab.enabled = true;
    final file = path.join(dir.path, 'Job_project.json');
    await tester.runAsync(() async {
      p.newProject(name: 'Job');
      await p.saveProject(to: file);
      final now = DateTime.now();
      for (final user in ['zp', 'ann', 'ben', 'cat']) {
        await PresenceBoard(file).announce(EditorPresence(
          user: user,
          machine: '$user-PC',
          since: now,
          heartbeat: now,
          room: 'BSS 100',
          tab: 'Cost',
        ));
      }
      await p.collab.tick();
    });

    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The banner's phone slot: the strip, scaled down to fit, then the
    // export button - see the project bar in main.dart.
    const slot = 120.0;
    await tester.pumpWidget(
      ChangeNotifierProvider<AppStateProvider>.value(
        value: p,
        child: MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                SizedBox(
                  width: slot,
                  child: LayoutBuilder(
                    builder: (context, box) => Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: CollabPresenceStrip(
                          tab: AppTab.project,
                          shareWidth: box.maxWidth,
                          ownLine: true,
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('export'),
                  icon: const Icon(Icons.ios_share),
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // None of the slot is kept for a name that is on its own line: as many
    // faces as fit, then '+N' for the rest.
    final faces = find.byType(CollabEditorAvatar).evaluate().length;
    expect(faces, collabCompactFit(
      shareWidth: slot, otherChips: 1, nameRoom: 0, atLeast: 0));
    expect(find.text('+${4 - faces}'), findsOneWidget);

    // And it ends before the export button starts.
    final strip = tester.getRect(
        find.byKey(const ValueKey('collab_presence_strip')));
    final export = tester.getRect(find.byKey(const ValueKey('export')));
    expect(strip.right, lessThanOrEqualTo(export.left + 0.5));
    p.dispose();
  });

  test('with no room for a face, a phone lists everyone under +N', () {
    expect(
      collabCompactFit(
          shareWidth: 90, otherChips: 1, nameRoom: 0, atLeast: 0),
      0,
    );
    // The desktop still shows at least one.
    expect(collabCompactFit(shareWidth: 90, otherChips: 1), 1);
  });

  test('this copy says which room and tab it is on', () async {
    final p = AppStateProvider(
      autoLoadSettings: false,
      collabIdentity: const CollabIdentity(user: 'me', machine: 'MY-PC'),
    )..collab.enabled = true;
    final config = path.join(dir.path, 'BSS_103', 'config.json');
    Directory(path.dirname(config)).createSync(recursive: true);
    File(config).writeAsStringSync(jsonEncode({
      'SYSTEM_SETUP': {'gve_bldg': 'BSS', 'gve_room': '103'},
    }));
    await p.openConfigAtPath(config);
    p.selectTab(AppTab.cost.index);
    await p.collab.tick();

    final mine = File(PresenceBoard(config).fileFor(p.collab.me));
    final note = EditorPresence.fromJson(jsonDecode(mine.readAsStringSync()))!;
    expect(note.room, 'BSS 103');
    expect(note.tab, isNotEmpty);
    p.dispose();
  });
}

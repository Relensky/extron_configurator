import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/room_project_view.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('room_json_view_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  testWidgets('Room JSON: made for the room, fixed against its config, saved',
      (tester) async {
    final code = path.join(tmp.path, 'tpl', 'rooms', 'BSS108', 'code');
    final config = path.join(code, 'upload_to_root', 'config.json');
    File(config).createSync(recursive: true);
    final p = AppStateProvider(autoLoadSettings: false)
      ..currentConfigPath = config
      ..roomConfig = {
        'SYSTEM_SETUP': {'processor1': 'Proc'},
      }
      ..processors = [
        {'roomName': 'BSS 108', 'ipAddress': '10.248.132.237', 'password': 'pw'},
      ];
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppStateProvider>.value(
        value: p,
        child: const MaterialApp(home: RoomProjectView()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('room_json_create_blank')));
    await tester.pumpAndSettle();
    // The processor's address came from processors.json; processor1 is off.
    expect(find.textContaining('processor1 is "Proc"'), findsOneWidget);
    expect(find.textContaining('processors.json says'), findsNothing);
    await tester.tap(find.text('Set processor1 to MainProcessor'));
    await tester.pumpAndSettle();
    expect(p.roomConfig['SYSTEM_SETUP']['processor1'], 'MainProcessor');

    // On the real clock, so the file writes finish.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('room_json_save')));
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
        if (find.textContaining('Saved BSS108.json').evaluate().isNotEmpty) {
          break;
        }
      }
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('Saved BSS108.json'), findsOneWidget);
    final saved = jsonDecode(
        File(path.join(code, 'BSS108.json')).readAsStringSync()) as Map;
    expect(saved['system']['name'], 'BSS108');
    final data = jsonDecode(
        File(path.join(code, 'RoomConfig.json')).readAsStringSync()) as Map;
    expect(data['MainProcessor']['address']['LAN'], '10.248.132.237');
  });
}

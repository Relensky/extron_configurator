import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/dynamic_devices_view.dart';
import 'package:extron_configurator/ui_schema.dart';

/// A device page: its settings under headings, with a search and Expand all
/// and Collapse all above them, as on the System page.
void main() {
  late UiSchema schema;
  setUpAll(() async {
    schema = await UiSchema.load(explicitPath: 'ui_schema.json');
  });
  tearDown(DeviceSettingsFold.instance.reset);

  test('keys go under the heading that fits them', () {
    expect(deviceSettingsGroupOf('ip_address'), 'Connection');
    expect(deviceSettingsGroupOf('keep_alive_interval'), 'Connection');
    expect(deviceSettingsGroupOf('alias'), 'Names & IDs');
    expect(deviceSettingsGroupOf('volume_max'), 'Audio');
    expect(deviceSettingsGroupOf('group_mic_mute'), 'Audio');
    expect(deviceSettingsGroupOf('source_follow'), 'Sources');
    expect(deviceSettingsGroupOf('ptz_speeds'), 'Camera');
    expect(deviceSettingsGroupOf('relay_port_up'), 'Relays');
    expect(deviceSettingsGroupOf('warm_up_time'), 'Timing');
    expect(deviceSettingsGroupOf('something_new'), 'Other');
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final p = AppStateProvider(autoLoadSettings: false)..uiSchema = schema;
    p.roomConfig = {
      'SYSTEM_SETUP': {'dev_projectors': '1'},
      'PROJECTORDEVICE_1': {
        'name': 'Projector 1',
        'alias': 'Proj_1',
        'ip_address': '10.0.0.5',
        'net_port': 23,
        'warm_up_time': 30,
      },
    };
    await tester.pumpWidget(ChangeNotifierProvider<AppStateProvider>.value(
      value: p,
      child: const MaterialApp(
        home: Scaffold(
            body: DeviceConfigurationForm(deviceKey: 'PROJECTORDEVICE_1')),
      ),
    ));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Finder heading(String g) => find.byKey(ValueKey('device_section_$g'));
  Finder label(String key) => find.textContaining(key, findRichText: true);

  testWidgets('headings start open; Collapse all and Expand all fold them',
      (tester) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('device_settings_filter')), findsOneWidget);
    expect(heading('Model & Module'), findsOneWidget);
    expect(heading('Connection'), findsOneWidget);
    expect(heading('Names & IDs'), findsOneWidget);
    expect(heading('Timing'), findsOneWidget);
    expect(label('ip_address'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('device_settings_collapse_all')));
    await settle(tester);
    expect(label('ip_address'), findsNothing);
    expect(label('warm_up_time'), findsNothing);
    expect(heading('Connection'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('device_settings_expand_all')));
    await settle(tester);
    expect(label('ip_address'), findsWidgets);

    // One heading folds on its own.
    await tester.tap(heading('Connection'));
    await settle(tester);
    expect(label('ip_address'), findsNothing);
    expect(label('warm_up_time'), findsWidgets);
  });

  testWidgets('the search narrows the page to what matches', (tester) async {
    await pump(tester);
    await tester.enterText(
        find.byKey(const ValueKey('device_settings_filter')), 'warm');
    await settle(tester);
    expect(label('warm_up_time'), findsWidgets);
    expect(label('ip_address'), findsNothing);
    expect(heading('Connection'), findsNothing);
    expect(heading('Model & Module'), findsNothing);

    await tester.enterText(
        find.byKey(const ValueKey('device_settings_filter')), 'nothing like it');
    await settle(tester);
    expect(find.textContaining('No setting matches'), findsOneWidget);
  });
}

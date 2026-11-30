import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/dynamic_devices_view.dart';
import 'package:extron_configurator/ui_schema.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// The Keep Alive Command field read its module's commands in its build, so
// every rebuild started again with a spinner - which on an iPad, rebuilding
// with every sync, never settled and drew as a moving line across the row.
void main() {
  late UiSchema schema;
  setUpAll(() async {
    schema = await UiSchema.load(explicitPath: 'ui_schema.json');
  });

  testWidgets('the keep alive field is a dropdown, not a spinner, through '
      'rebuilds', (tester) async {
    final p = AppStateProvider(autoLoadSettings: false)..uiSchema = schema;
    p.roomConfig = {
      'SYSTEM_SETUP': {'dev_projectors': '1'},
      'PROJECTORDEVICE_1': {
        'model': 'E868',
        // Not on this machine: the read finds nothing, as on an iPad whose
        // share copy has no modules folder.
        'module': 'modules.device.no_such_driver_v1_0_0_0',
        'keep_alive_command': 'Power',
      },
    };
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppStateProvider>.value(
        value: p,
        child: const MaterialApp(
          home: Scaffold(
            body: DeviceConfigurationForm(deviceKey: 'PROJECTORDEVICE_1'),
          ),
        ),
      ),
    );
    final field = find.byKey(
        const ValueKey('PROJECTORDEVICE_1.keep_alive_command'));
    for (var i = 0; i < 6; i++) {
      expect(field, findsOneWidget);
      // Never a spinner in the slot - not even while the module is read.
      expect(
        find.descendant(
            of: field, matching: find.byType(CircularProgressIndicator)),
        findsNothing,
      );
      expect(
        find.descendant(of: field, matching: find.text('Keep Alive Command')),
        findsOneWidget,
      );
      // The page redrawing, as a sync or a presence tick does.
      p.roomConfigChanged();
      await tester.pump(const Duration(milliseconds: 50));
    }
    // The value is shown throughout.
    expect(find.descendant(of: field, matching: find.text('Power')),
        findsOneWidget);
  });
}

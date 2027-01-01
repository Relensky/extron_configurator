import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/system_settings_view.dart';
import 'package:extron_configurator/ui_schema.dart';

/// System tab headings: ui_schema.json's "system_groups", display only.
void main() {
  late UiSchema schema;
  setUp(() {
    schema = UiSchema.fromDoc(
        jsonDecode(File('ui_schema.json').readAsStringSync())
            as Map<String, dynamic>);
  });

  String groupOf(String key) {
    final i = schema.systemGroupOf(key);
    return i < 0 ? 'Other' : schema.systemGroups[i].label;
  }

  test('keys land under the right heading; exact and longer patterns win',
      () {
    expect(groupOf('gve_bldg'), 'Room & Processor');
    expect(groupOf('gui_tab'), 'Touch Panel');
    // gui_preset_name_* beats gui_*; gui_mic_mix (exact) beats gui_*.
    expect(groupOf('gui_preset_name_aud_2'), 'Camera Presets');
    expect(groupOf('gui_mic_mix'), 'Volume & Audio');
    // input_sub_switcher (exact) beats input_*.
    expect(groupOf('input_sub_switcher'), 'Sub Switcher');
    expect(groupOf('input_pc'), 'Inputs');
    expect(groupOf('power1_outlet_3_reboot_only'), 'Power Outlets');
    expect(groupOf('astra_schedule'), 'Astra Room Schedule');
    expect(groupOf('something_new'), 'Other');
    final astra =
        schema.systemGroups.firstWhere((g) => g.label == 'Astra Room Schedule');
    expect(astra.sections, ['ROOM_SCHEDULE']);
  });

  test('every template SYSTEM_SETUP key has a heading and a label', () {
    final config = jsonDecode(File('config.json').readAsStringSync())
        as Map<String, dynamic>;
    final setup = config['SYSTEM_SETUP'] as Map<String, dynamic>;
    for (final key in setup.keys.where((k) => !k.startsWith('dev_'))) {
      expect(schema.systemGroupOf(key), isNot(-1), reason: key);
      expect(schema.editorLabelFor(key, setup), isNotNull, reason: key);
    }
  });

  test('port keys get an editor label but no schema label', () {
    // Reports and the schematic name ports from the schema label.
    for (final key in const ['input_doc_cam', 'output_proj_1', 'conf_display_2']) {
      expect(schema.labelFor(key, const {}), isNull, reason: key);
    }
    expect(schema.editorLabelFor('input_doc_cam', const {}),
        'Document Camera Input (input_doc_cam)');
    expect(schema.editorLabelFor('output_cc2', const {}),
        'Capture Card 2 Output (output_cc2)');
    expect(schema.editorLabelFor('conf_display_1', const {}),
        'Conference Display 1 Input (conf_display_1)');
    expect(schema.editorLabelFor('output_audio_ald', const {}),
        'Assisted Listening Output (output_audio_ald)');
    expect(schema.editorLabelFor('input_usb', {'gui_usb_or_vga': 'VGA'}), 'VGA');
    expect(schema.editorLabelFor('gui_demo_mode', const {}),
        'Demo Mode (every device faked) (gui_demo_mode)');
  });

  test('a pattern label takes the number its key carries', () {
    expect(schema.labelFor('power1_outlet_3', const {}),
        'Power Outlet 3 Name (power1_outlet_3)');
    expect(schema.labelFor('power1_outlet_7_supports_reboot', const {}),
        'Power Outlet 7 Supports Reboot (power1_outlet_7_supports_reboot)');
    expect(schema.labelFor('spdevice5', const {}),
        'SP Device 5 Alias (spdevice5)');
  });

  Future<AppStateProvider> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final p = AppStateProvider(autoLoadSettings: false)..uiSchema = schema;
    p.roomConfig = {
      'SYSTEM_SETUP': {
        'gve_room': '130',
        'gve_bldg': 'THMA',
        'gui_full_room_name': 'Theatre 130',
        'input_pc': 1,
        'input_hdmi': 2,
        'brand_new_key': 'x',
      },
      'ENVIRONMENT': {'controlscript_profile': 'Pro'},
    };
    await tester.pumpWidget(ChangeNotifierProvider<AppStateProvider>.value(
      value: p,
      child: const MaterialApp(home: Scaffold(body: SystemSettingsView())),
    ));
    await tester.pumpAndSettle();
    return p;
  }

  testWidgets('every heading starts folded; Expand all and Collapse all '
      'sit beside the search', (tester) async {
    await pump(tester);
    final light = Brightness.light;
    Finder row(String key) => find.byKey(ValueKey('SYSTEM_SETUP.${key}_$light'));
    expect(find.byKey(const ValueKey('sys_settings_filter')), findsOneWidget);
    expect(row('gve_room'), findsNothing);
    expect(row('input_pc'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('sys_settings_expand_all')));
    await tester.pumpAndSettle();
    expect(row('gve_room'), findsOneWidget);
    expect(row('input_pc'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('sys_settings_collapse_all')));
    await tester.pumpAndSettle();
    expect(row('gve_room'), findsNothing);

    // A search opens what it finds, folded or not.
    await tester.enterText(
        find.byKey(const ValueKey('sys_settings_filter')), 'hdmi');
    await tester.pumpAndSettle();
    expect(row('input_hdmi'), findsOneWidget);
  });

  testWidgets('headings show in order, rows A-Z by label, and the filter '
      'narrows them', (tester) async {
    await pump(tester);
    final light = Brightness.light;
    Finder heading(String id) =>
        find.byKey(ValueKey('sys_settings_title_${id}_$light'));
    expect(heading('SYSTEM_SETUP:Room & Processor'), findsOneWidget);
    expect(heading('SYSTEM_SETUP:Inputs'), findsOneWidget);
    expect(heading('SYSTEM_SETUP:Other'), findsOneWidget);
    expect(heading('ENVIRONMENT'), findsOneWidget);
    expect(
        find.descendant(
            of: heading('SYSTEM_SETUP:Room & Processor'),
            matching: find.text('3')),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sys_settings_expand_all')));
    await tester.pumpAndSettle();

    // Reading order: row by row, left to right (two columns when wide).
    double order(String key) {
      final at = tester
          .getTopLeft(find.byKey(ValueKey('SYSTEM_SETUP.${key}_$light')));
      return at.dy * 10000 + at.dx;
    }

    // Building Code, Full Room Name, Room Number.
    expect(order('gve_bldg'), lessThan(order('gui_full_room_name')));
    expect(order('gui_full_room_name'), lessThan(order('gve_room')));
    // Headings in schema order, blocks after.
    expect(tester.getTopLeft(heading('SYSTEM_SETUP:Room & Processor')).dy,
        lessThan(tester.getTopLeft(heading('SYSTEM_SETUP:Inputs')).dy));
    expect(tester.getTopLeft(heading('SYSTEM_SETUP:Other')).dy,
        lessThan(tester.getTopLeft(heading('ENVIRONMENT')).dy));

    await tester.enterText(
        find.byKey(const ValueKey('sys_settings_filter')), 'hdmi');
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('SYSTEM_SETUP.input_hdmi_$light')),
        findsOneWidget);
    expect(find.byKey(ValueKey('SYSTEM_SETUP.input_pc_$light')), findsNothing);
    expect(heading('SYSTEM_SETUP:Room & Processor'), findsNothing);

    // Collapsing a heading hides its rows.
    await tester.enterText(
        find.byKey(const ValueKey('sys_settings_filter')), '');
    await tester.pumpAndSettle();
    await tester.tap(heading('SYSTEM_SETUP:Inputs'));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('SYSTEM_SETUP.input_pc_$light')), findsNothing);
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/schema_field_builder.dart';
import 'package:extron_configurator/ui_schema.dart';

/// Astra has no API keys: the processor signs in with an account. The key
/// fields are gone, api_user/api_password take their place, and the
/// password is masked.
void main() {
  late UiSchema schema;
  late Map<String, dynamic> doc;

  setUpAll(() async {
    schema = await UiSchema.load(explicitPath: 'ui_schema.json');
    doc = jsonDecode(File('ui_schema.json').readAsStringSync())
        as Map<String, dynamic>;
  });

  test('the schema has the account fields and no key fields', () {
    final fields = (doc['section_fields'] as Map)['ROOM_SCHEDULE'] as Map;
    final defaults = (doc['section_defaults'] as Map)['ROOM_SCHEDULE'] as Map;
    for (final gone in ['api_key', 'api_key_header', 'api_key_prefix']) {
      expect(fields.containsKey(gone), isFalse, reason: gone);
      expect(defaults.containsKey(gone), isFalse, reason: gone);
    }
    expect(defaults['api_user'], '');
    expect(defaults['api_password'], '');
    expect((fields['api_user'] as Map)['label'],
        'Astra API Account (api_user)');
    expect((fields['api_password'] as Map)['label'],
        'Astra API Password (api_password)');
    expect(
        schema.specFor('api_password', sectionKey: 'ROOM_SCHEDULE')?.secret,
        isTrue);
    expect(schema.specFor('api_user', sectionKey: 'ROOM_SCHEDULE')?.secret,
        isFalse);
    expect(jsonEncode(doc), isNot(contains('with api_key')));
  });

  test('room files and plain-Python HTTPS are in the schema', () {
    final fields = (doc['section_fields'] as Map)['ROOM_SCHEDULE'] as Map;
    final defaults = (doc['section_defaults'] as Map)['ROOM_SCHEDULE'] as Map;
    expect(defaults['files_url'], '');
    expect(defaults['files_max_age_minutes'], 120);
    expect(defaults['tls_probe'], false);
    expect((fields['transport'] as Map)['options'],
        ['auto', 'files', 'direct', 'tls', 'relay']);
    spec(String k) => schema.specFor(k, sectionKey: 'ROOM_SCHEDULE');
    expect(spec('files_url')?.label, 'Room Files Address (files_url)');
    expect(spec('files_max_age_minutes')?.type, 'int');
    expect(spec('tls_probe')?.type, 'bool');
    // Pro processors are no longer told they need the relay.
    expect(jsonEncode(doc), isNot(contains('Pro processor needs relay_url')));
  });

  test('opening an old config drops api_key* and adds the account',
      () async {
    final dir = Directory.systemTemp.createTempSync('astra_account_');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final f = path.join(dir.path, 'BSS_103', 'config.json');
    Directory(path.dirname(f)).createSync(recursive: true);
    File(f).writeAsStringSync(jsonEncode({
      'SYSTEM_SETUP': {'gve_bldg': 'BSS', 'gve_room': '103'},
      'ROOM_SCHEDULE': {
        'transport': 'direct',
        'api_key': 'abc',
        'api_key_header': 'Authorization',
        'api_key_prefix': 'Bearer ',
      },
    }));
    final p = AppStateProvider(autoLoadSettings: false)..uiSchema = schema;
    expect(await p.openConfigAtPath(f), isTrue);
    final rs = p.roomConfig['ROOM_SCHEDULE'] as Map;
    expect(rs.keys, isNot(contains('api_key')));
    expect(rs.keys, isNot(contains('api_key_header')));
    expect(rs.keys, isNot(contains('api_key_prefix')));
    expect(rs['api_user'], '');
    expect(rs['api_password'], '');
    expect(rs['transport'], 'direct');
    expect(
        p.systemLogs.where((l) => l.contains('Astra has no API keys')).length,
        3);
  });

  testWidgets('api_password is masked until Show', (tester) async {
    final p = AppStateProvider(autoLoadSettings: false)..uiSchema = schema;
    p.roomConfig
      ..clear()
      ..addAll(<String, dynamic>{
        'SYSTEM_SETUP': <String, dynamic>{},
        'ROOM_SCHEDULE': {'api_password': 'hunter2', 'api_user': 'svc'},
      });
    Future<void> pump(String key) async {
      await tester.pumpWidget(
        ChangeNotifierProvider<AppStateProvider>.value(
          value: p,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => SchemaFieldBuilder.buildField(
                  context: context,
                  provider: p,
                  sectionKey: 'ROOM_SCHEDULE',
                  fieldKey: key,
                  value: p.roomConfig['ROOM_SCHEDULE'][key],
                )!,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    EditableText editable() =>
        tester.widget<EditableText>(find.byType(EditableText));

    await pump('api_password');
    expect(editable().obscureText, isTrue);
    await tester.tap(find.byTooltip('Show'));
    await tester.pumpAndSettle();
    expect(editable().obscureText, isFalse);

    await pump('api_user');
    expect(editable().obscureText, isFalse);
    expect(find.byTooltip('Show'), findsNothing);
  });
}

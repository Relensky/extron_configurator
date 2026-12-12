import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

import 'package:extron_configurator/agent_api/agent_api_server.dart';
import 'package:extron_configurator/agent_api/agent_commands.dart';
import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/av_device_library.dart';

/// The agent API: each command does what the screen it stands for does,
/// refuses what it should, and the server answers only with the token.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('agent_api_'));
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  String writeRoom(String name) {
    final config = path.join(dir.path, name, 'config.json');
    Directory(path.dirname(config)).createSync(recursive: true);
    File(config).writeAsStringSync(jsonEncode({
      'SYSTEM_SETUP': {'gui_full_room_name': name, 'dev_projectors': '1'},
      'PROJECTORDEVICE_1': {'ip_address': '', 'btn_name': 'Projector'},
    }));
    return config;
  }

  AppStateProvider provider() {
    final p = AppStateProvider(autoLoadSettings: false);
    p.applyUiSchemaDoc({
      'fields': <String, dynamic>{},
      'device_types': {
        'dev_projectors': {
          'prefix': 'PROJECTORDEVICE_',
          'label': 'Projectors / Displays',
          'max': 4,
        },
      },
    });
    p.avDeviceLibrary = AvDeviceLibrary.empty()
      ..upsert(const AvDeviceTemplate(
        model: 'Wall Mount WM-1',
        manufacturer: 'Acme',
        category: 'Mount',
        price: 250,
        ports: [],
      ));
    return p;
  }

  Future<Object?> run(AppStateProvider p, String name,
          [Map<String, dynamic> args = const {}]) =>
      runAgentCommand(p, name, args);

  test('every command is listed with a summary', () {
    expect(agentCommands, isNotEmpty);
    final names = agentCommands.map((c) => c.name).toSet();
    expect(names.length, agentCommands.length, reason: 'names are unique');
    for (final c in agentCommands) {
      expect(c.summary, isNotEmpty, reason: c.name);
    }
  });

  test('the guide names every command', () {
    final doc =
        File(path.join('documentation', 'AGENT_API.md')).readAsStringSync();
    for (final c in agentCommands) {
      expect(doc, contains('`${c.name}`'), reason: c.name);
    }
  });

  test('an unknown command and a missing room are refused', () async {
    final p = provider();
    await expectLater(run(p, 'nope'), throwsA(isA<AgentApiError>()));
    await expectLater(run(p, 'room.get'),
        throwsA(isA<AgentApiError>().having((e) => e.status, 'status', 409)));
  });

  test('fills in a room, and the change is unsaved and on Undo', () async {
    final p = provider();
    final file = writeRoom('BSS110');
    await run(p, 'room.open', {'path': file});
    expect(p.currentConfigPath, isNotEmpty);
    final revision = p.configRevision;

    await run(p, 'room.set', {
      'section': 'PROJECTORDEVICE_1',
      'values': {'ip_address': '10.0.0.5', 'btn_name': 'Left'},
    });
    expect(p.roomConfig['PROJECTORDEVICE_1']['ip_address'], '10.0.0.5');
    expect(p.roomConfig['PROJECTORDEVICE_1']['btn_name'], 'Left');
    expect(p.configRevision, greaterThan(revision),
        reason: 'the forms rebuild from the new values');
    expect(p.roomHasUnsavedChanges, isTrue);

    final status = await run(p, 'status') as Map;
    expect((status['room'] as Map)['unsaved'], isTrue);

    // Opening another room now would lose that.
    await expectLater(run(p, 'room.open', {'path': writeRoom('BSS111')}),
        throwsA(isA<AgentApiError>().having((e) => e.status, 'status', 409)));

    await run(p, 'room.undo');
    expect(p.roomConfig['PROJECTORDEVICE_1']['ip_address'], '');
  });

  test('model is refused on room.set', () async {
    final p = provider();
    await run(p, 'room.open', {'path': writeRoom('A')});
    await expectLater(
        run(p, 'room.set', {
          'section': 'PROJECTORDEVICE_1',
          'property': 'model',
          'value': 'X',
        }),
        throwsA(isA<AgentApiError>()));
  });

  test('saves in place, with what was filled in', () async {
    final p = provider();
    final file = writeRoom('SCI248');
    await run(p, 'room.open', {'path': file});
    await run(p, 'room.set', {
      'section': 'SYSTEM_SETUP',
      'property': 'gui_full_room_name',
      'value': 'Science 248',
    });
    final saved = await run(p, 'room.save') as Map;
    final onDisk =
        jsonDecode(File(saved['saved'] as String).readAsStringSync()) as Map;
    expect((onDisk['SYSTEM_SETUP'] as Map)['gui_full_room_name'],
        'Science 248');
    expect(p.roomHasUnsavedChanges, isFalse);
  });

  test('device counts follow the family limits', () async {
    final p = provider();
    await run(p, 'room.open', {'path': writeRoom('B')});
    final families = await run(p, 'room.families') as List;
    expect((families.single as Map)['count'], 1);
    await expectLater(
        run(p, 'room.setDeviceCount', {'family': 'dev_projectors', 'count': 9}),
        throwsA(isA<AgentApiError>()));
    final out = await run(p, 'room.setDeviceCount',
        {'family': 'dev_projectors', 'count': 2}) as Map;
    expect(out['sections'], ['PROJECTORDEVICE_1', 'PROJECTORDEVICE_2']);
    expect(p.roomConfig['SYSTEM_SETUP']['dev_projectors'], '2');
  });

  test('adds, edits and removes estimate lines', () async {
    final p = provider();
    await run(p, 'room.open', {'path': writeRoom('C')});

    await expectLater(
        run(p, 'estimate.addLine', {'model': 'Not In Catalog'}),
        throwsA(isA<AgentApiError>()));

    final added = await run(p, 'estimate.addLine', {
      'list': 'hardware',
      'model': 'Wall Mount WM-1',
      'qty': 2,
    }) as Map;
    final id = (added['line'] as Map)['id'] as String;
    expect(p.avCost.extraHardware.single.qty, 2);

    final typed = await run(p, 'estimate.addLine', {
      'list': 'other',
      'description': 'Site survey',
      'unitPrice': 400,
    }) as Map;
    expect(p.avCost.items.single.description, 'Site survey');

    await run(p, 'estimate.updateLine', {'id': id, 'qty': 3});
    expect(p.avCost.extraHardware.single.qty, 3);

    await run(p, 'estimate.setText', {'scopeOfWork': 'Install two mounts.'});
    expect(p.avCost.scopeOfWork, 'Install two mounts.');

    final estimate = await run(p, 'estimate.get') as Map;
    expect(((estimate['lines'] as Map)['hardware'] as List).single['id'], id);

    await run(p, 'estimate.removeLine',
        {'id': (typed['line'] as Map)['id']});
    expect(p.avCost.items, isEmpty);
  });

  test('searches the catalog', () async {
    final p = provider();
    final hits = await run(p, 'catalog.search', {'query': 'mount'}) as List;
    expect((hits.single as Map)['model'], 'Wall Mount WM-1');
    expect((hits.single as Map)['price'], 250);
  });

  test('builds a project and saves it', () async {
    final p = provider();
    await run(p, 'project.new', {'name': 'Refresh', 'building': 'BSS'});
    await run(p, 'project.set', {'projectNumber': 'P-42'});
    final room = await run(p, 'project.addRoom',
        {'path': writeRoom('D'), 'label': 'Room D'}) as Map;
    await run(p, 'project.updateRoom',
        {'id': room['id'], 'notes': 'Ceiling mount'});
    expect(p.project.rooms.single.notes, 'Ceiling mount');

    final target = path.join(dir.path, 'job');
    final saved = await run(p, 'project.save', {'path': target}) as Map;
    expect(saved['saved'], '$target.json');
    final json = jsonDecode(File('$target.json').readAsStringSync()) as Map;
    expect(json['projectNumber'], 'P-42');
  });

  group('the server', () {
    late AppStateProvider p;
    final server = AgentApiServer.instance;
    setUp(() async {
      p = provider();
      expect(await server.start(p, port: 0, writeConnectionFile: false),
          isEmpty);
    });
    tearDown(() => server.stop());

    Future<(int, Map<String, dynamic>)> send(String method, String route,
        {Object? body, String? token, Map<String, String> headers = const {}}) async {
      final client = HttpClient();
      try {
        final req = await client.openUrl(
            method, Uri.parse('${server.url}$route'));
        if (token != null) req.headers.set('authorization', 'Bearer $token');
        headers.forEach(req.headers.set);
        if (body != null) {
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode(body));
        }
        final res = await req.close();
        final text = await utf8.decoder.bind(res).join();
        return (res.statusCode, jsonDecode(text) as Map<String, dynamic>);
      } finally {
        client.close(force: true);
      }
    }

    test('answers health without a token, and nothing else', () async {
      expect((await send('GET', '/api/health')).$1, 200);
      expect((await send('GET', '/api')).$1, 401);
      expect((await send('GET', '/api', token: 'wrong')).$1, 401);
    });

    test('refuses a web page', () async {
      final (status, _) = await send('GET', '/api',
          token: server.token, headers: {'origin': 'https://example.com'});
      expect(status, 403);
    });

    test('lists commands and runs calls and batches', () async {
      final (s1, list) = await send('GET', '/api', token: server.token);
      expect(s1, 200);
      expect((list['commands'] as List).length, agentCommands.length);

      final file = writeRoom('E');
      final (s2, opened) = await send('POST', '/api/call',
          token: server.token,
          body: {'command': 'room.open', 'args': {'path': file}});
      expect(s2, 200, reason: '$opened');

      final (s3, batch) = await send('POST', '/api/batch',
          token: server.token,
          body: {
            'calls': [
              {
                'command': 'room.set',
                'args': {
                  'section': 'SYSTEM_SETUP',
                  'property': 'gui_full_room_name',
                  'value': 'Room E',
                },
              },
              {'command': 'room.get', 'args': {'section': 'NOPE'}},
              {'command': 'status'},
            ],
          });
      expect(s3, 200);
      final results = batch['results'] as List;
      expect(results.length, 2, reason: 'stops at the refusal');
      expect(results[0]['ok'], isTrue);
      expect(results[1]['ok'], isFalse);
      expect(p.roomConfig['SYSTEM_SETUP']['gui_full_room_name'], 'Room E');

      final (s4, bad) = await send('POST', '/api/call',
          token: server.token, body: {'command': 'room.get',
              'args': {'section': 'NOPE'}});
      expect(s4, 400);
      expect(bad['error'], contains('NOPE'));
    });
  });
}

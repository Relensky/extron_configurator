import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

import 'package:extron_configurator/agent_api/agent_commands.dart';
import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/av_device_library.dart';
import 'package:extron_configurator/av_flow_model.dart';

/// The agent API making rooms and editing projects: each command goes
/// through the step the screen uses, and refuses what it should.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('agent_build_'));
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  const hdmiOut = AvPort(
    id: 'out_hdmi_1',
    label: 'HDMI Out',
    signal: SignalType.hdmi,
    direction: PortDirection.output,
    side: PortSide.right,
  );
  const hdmiIn = AvPort(
    id: 'in_hdmi_1',
    label: 'HDMI In',
    signal: SignalType.hdmi,
    direction: PortDirection.input,
    side: PortSide.left,
  );

  AppStateProvider provider() {
    final template = path.join(dir.path, 'template', 'config.json');
    Directory(path.dirname(template)).createSync(recursive: true);
    File(template).writeAsStringSync(jsonEncode({
      'SYSTEM_SETUP': {
        'gve_bldg': '',
        'gve_room': '',
        'gui_full_room_name': '',
        'dev_projectors': '0',
      },
    }));
    final p = AppStateProvider(autoLoadSettings: false)
      ..rootFolderPath = dir.path
      ..templateFilePath = template;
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
      ))
      ..upsert(const AvDeviceTemplate(
        model: 'Laptop Input LI-1',
        manufacturer: 'Acme',
        category: 'Source',
        price: 100,
        ports: [hdmiOut],
      ))
      ..upsert(const AvDeviceTemplate(
        model: 'Display D-55',
        manufacturer: 'Acme',
        category: 'Display',
        price: 1200,
        ports: [hdmiIn],
      ));
    return p;
  }

  Future<dynamic> run(AppStateProvider p, String name,
          [Map<String, dynamic> args = const {}]) =>
      runAgentCommand(p, name, args);

  Matcher refused([int? status]) => throwsA(status == null
      ? isA<AgentApiError>()
      : isA<AgentApiError>().having((e) => e.status, 'status', status));

  group('making rooms', () {
    test('lists room types and makes a room from one, saved onto the job',
        () async {
      final p = provider();
      final presets = await run(p, 'room.presets') as List;
      expect(presets, isNotEmpty, reason: 'the built-in types are written');
      final name = (presets.first as Map)['name'] as String;

      await run(p, 'project.new', {'name': 'Refresh'});
      final out = await run(p, 'room.new', {
        'preset': name,
        'building': 'BSS',
        'room': '110',
        'folder': path.join(dir.path, 'rooms'),
        'addToProject': true,
        'label': 'Lecture',
      }) as Map;

      expect(out['preset'], name);
      expect((out['drawn'] as Map)['devices'], greaterThan(0));
      final saved = out['saved'] as String;
      expect(File(saved).existsSync(), isTrue);
      expect(p.roomConfig['SYSTEM_SETUP']['gve_bldg'], 'BSS');
      expect(p.roomConfig['SYSTEM_SETUP']['gve_room'], '110');
      expect(p.avNodes, isNotEmpty);
      expect(p.project.rooms.single.label, 'Lecture');
      expect(out['projectRoomId'], p.project.rooms.single.id);
    });

    test('refuses an unknown room type and an existing file', () async {
      final p = provider();
      await expectLater(run(p, 'room.new', {'preset': 'No such type'}),
          refused(404));
      final taken = path.join(dir.path, 'taken.json');
      File(taken).writeAsStringSync('{}');
      await expectLater(run(p, 'room.new', {'path': taken}), refused(409));
      await expectLater(
          run(p, 'room.new', {'path': path.join(dir.path, 'x.json'),
              'addToProject': true}),
          refused(409),
          reason: 'no project is open');
    });

    test('an empty estimate room starts unsaved, then guards its work',
        () async {
      final p = provider();
      final out = await run(p, 'room.new', {'mode': 'estimate'}) as Map;
      expect(out['mode'], 'estimate');
      expect(p.isEstimateRoom, isTrue);
      expect(((out['status'] as Map)['room'] as Map)['open'], isTrue);
      await expectLater(run(p, 'room.new'), refused(409),
          reason: 'the open room has never been saved');
      await run(p, 'room.setMode', {'mode': 'programmed'});
      expect(p.isEstimateRoom, isFalse);
    });

    test('draws catalog devices, wires them and takes one off', () async {
      final p = provider();
      await run(p, 'room.new', {'mode': 'estimate'});
      await expectLater(
          run(p, 'room.addDevices', {'model': 'Not In Catalog'}), refused());

      final added = await run(p, 'room.addDevices', {
        'devices': [
          {'model': 'Laptop Input LI-1', 'label': 'Lectern laptop'},
          {'model': 'Display D-55', 'qty': 2},
        ],
      }) as Map;
      final placed = (added['placed'] as List).cast<Map>();
      expect(placed.length, 3);
      // The displays get control blocks, so they take the blocks' names.
      final laptop = placed.firstWhere((n) => n['label'] == 'Lectern laptop')['id']
          as String;
      final displays =
          placed.where((n) => n['model'] == 'Display D-55').toList();
      expect(displays.length, 2);
      expect(added['blocks'], 2);
      final display = displays.first['id'] as String;
      final one = await run(p, 'room.devices', {'id': display}) as Map;
      expect([for (final port in one['ports'] as List) port['id']],
          contains('in_hdmi_1'));

      final cable = await run(p, 'room.addCable', {
        'from': laptop,
        'fromPort': 'out_hdmi_1',
        'to': display,
        'toPort': 'in_hdmi_1',
      }) as Map;
      expect(cable['signal'], 'hdmi');
      await expectLater(
          run(p, 'room.addCable', {
            'from': laptop,
            'fromPort': 'out_hdmi_1',
            'to': display,
            'toPort': 'in_hdmi_1',
          }),
          refused(409),
          reason: 'already drawn');
      await expectLater(
          run(p, 'room.addCable', {
            'from': laptop,
            'fromPort': 'nope',
            'to': display,
            'toPort': 'in_hdmi_1',
          }),
          refused(404));

      await run(p, 'room.updateDevice', {'id': laptop, 'label': 'PC'});
      expect(p.avNodeById(laptop)!.label, 'PC');

      final estimate = await run(p, 'estimate.get') as Map;
      final models = [
        for (final l in estimate['equipment'] as List) (l as Map)['model'],
      ];
      expect(models, containsAll(['Laptop Input LI-1', 'Display D-55']));

      await run(p, 'room.removeDevice', {'id': display});
      expect(p.avNodeById(display), isNull);
      expect(p.avCables, isEmpty, reason: 'its cable goes with it');
    });

    test('sets fees, tax, shipping and line options', () async {
      final p = provider();
      await run(p, 'room.new', {'mode': 'estimate'});
      final fee = await run(p, 'estimate.addFee',
          {'name': 'Freight', 'percent': 5, 'taxable': true}) as Map;
      expect(p.avCost.fees.single.taxable, isTrue);
      await run(p, 'estimate.updateFee', {'id': fee['id'], 'percent': 7});
      expect(p.avCost.fees.single.percent, 7);

      await run(p, 'estimate.setTax', {'percent': 8.25, 'label': 'Sales tax'});
      expect(p.avCost.ownTaxRate, isTrue);
      expect(p.avCost.taxLabel, 'Sales tax');
      await run(p, 'estimate.setTax', {'percent': null});
      expect(p.avCost.ownTaxRate, isFalse);

      final line = await run(p, 'estimate.addLine',
          {'list': 'hardware', 'model': 'Wall Mount WM-1'}) as Map;
      final key = (line['line'] as Map)['id'] as String;
      final set = await run(p, 'estimate.setLine', {
        'key': key,
        'optional': true,
        'qty': 3,
        'furnishedBy': 'Facilities',
      }) as Map;
      expect(set['optional'], isTrue);
      expect(p.avCost.extraHardware.single.qty, 3);
      expect(p.avCost.furnishedLines[key], 'Facilities');
      await expectLater(
          run(p, 'estimate.setLine', {'key': 'nope', 'optional': true}),
          refused(404));

      await run(p, 'estimate.setShipping',
          {'show': true, 'key': key, 'each': 12});
      expect(p.avCost.showShipping, isTrue);
      expect(p.avCost.shippingEach[key], 12);

      await run(p, 'estimate.removeFee', {'id': fee['id']});
      expect(p.avCost.fees, isEmpty);
    });
  });

  group('editing projects', () {
    test('every collection is listed and lists', () async {
      final p = provider();
      await run(p, 'project.new', {'name': 'Job'});
      final collections = await run(p, 'project.collections') as List;
      expect(collections.length, greaterThan(10));
      for (final c in collections) {
        final items = await run(p, 'project.list',
            {'collection': (c as Map)['collection']});
        expect(items, isA<List>(), reason: '${c['collection']}');
      }
      await expectLater(
          run(p, 'project.list', {'collection': 'nope'}), refused(404));
    });

    test('adds, changes and removes vendors, refusing a bad field',
        () async {
      final p = provider();
      await run(p, 'project.new', {'name': 'Job'});
      final added = await run(p, 'project.add', {
        'collection': 'vendors',
        'fields': {'name': 'AV Supply Co', 'contact': 'sales@example.com'},
      }) as Map;
      final id = added['id'] as String;
      expect(p.project.vendorById(id)!.contact, 'sales@example.com');

      await run(p, 'project.update', {
        'collection': 'vendors',
        'id': id,
        'fields': {'notes': 'Net 30'},
      });
      expect(p.project.vendorById(id)!.notes, 'Net 30');

      final before = p.project.vendors.length;
      await expectLater(
          run(p, 'project.update', {
            'collection': 'vendors',
            'id': id,
            'fields': {'nmae': 'typo'},
          }),
          refused());
      await expectLater(
          run(p, 'project.add', {
            'collection': 'vendors',
            'fields': {'name': 'Half made', 'nmae': 'typo'},
          }),
          refused());
      expect(p.project.vendors.length, before,
          reason: 'a refused add leaves nothing behind');

      await run(p, 'project.remove', {'collection': 'vendors', 'id': id});
      expect(p.project.vendorById(id), isNull);
      expect(p.projectDirty, isTrue);
    });

    test('runs a package from invite to award', () async {
      final p = provider();
      await run(p, 'project.new', {'name': 'Job'});
      final v = await run(p, 'project.add',
          {'collection': 'vendors', 'fields': {'name': 'Acme AV'}}) as Map;
      final pkg = await run(p, 'project.add',
          {'collection': 'packages', 'fields': {'title': 'Displays'}}) as Map;
      final rfq = pkg['id'] as String;

      await expectLater(
          run(p, 'project.update', {
            'collection': 'packages',
            'id': rfq,
            'fields': {'poNumber': 'PO-1'},
          }),
          refused(),
          reason: 'the award goes through package.award');

      await run(p, 'package.invite', {'rfq': 'Displays', 'vendor': 'Acme AV'});
      await run(p, 'package.markSent', {'rfq': rfq});
      expect(p.project.rfqById(rfq)!.bidFor(v['id'])!.sentOn, isNotNull);

      await run(p, 'package.setBid', {
        'rfq': rfq,
        'vendor': v['id'],
        'amount': 15000,
        'reference': 'Q-77',
      });
      final bid = p.project.rfqById(rfq)!.bidFor(v['id'])!;
      expect(bid.amount, 15000);
      expect(bid.reference, 'Q-77');

      await run(p, 'package.award',
          {'rfq': rfq, 'vendor': 'Acme AV', 'poNumber': 'PO-1'});
      expect(p.project.rfqById(rfq)!.awardedVendorId, v['id']);
      expect(p.project.poByNumber('PO-1'), isNotNull);
      await expectLater(
          run(p, 'package.uninvite', {'rfq': rfq, 'vendor': 'Acme AV'}),
          refused(409));
      await run(p, 'package.clearAward', {'rfq': rfq});
      expect(p.project.rfqById(rfq)!.awardedVendorId, isEmpty);
    });

    test('job details, budget lock, budget lines, to-dos and windows',
        () async {
      final p = provider();
      await run(p, 'project.new', {'name': 'Job'});
      await run(p, 'project.set', {
        'buildDate': '2027-06-01',
        'deadline': '2027-05-15',
        'budget': 50000,
        'budgetLocked': true,
        'taxPercent': 7.25,
      });
      expect(p.project.budget, 50000);
      expect(p.project.buildDate, DateTime(2027, 6, 1));
      expect(p.project.deliveryDeadline, DateTime(2027, 5, 15));
      await expectLater(run(p, 'project.set', {'budget': 60000}),
          refused(409));
      await run(p, 'project.set', {'taxPercent': null});
      expect(p.project.taxPercent, isNull);

      final line = await run(p, 'project.add', {
        'collection': 'budgetLines',
        'fields': {'item': 'Projectors', 'amount': 12000},
      }) as Map;
      expect(p.project.budgetLines.single.item, 'Projectors');
      expect(p.project.budgetLines.single.amount, 12000);
      expect(line['id'], p.project.budgetLines.single.id);

      final todo = await run(p, 'project.add', {
        'collection': 'todos',
        'fields': {'text': 'Order mounts', 'due': '2027-04-01'},
      }) as Map;
      await run(p, 'project.update', {
        'collection': 'todos',
        'id': todo['id'],
        'fields': {'state': 'done'},
      });
      final t = p.project.todos.single;
      expect(t.state.name, 'done');
      expect(t.due, DateTime(2027, 4, 1));

      final room = path.join(dir.path, 'r', 'config.json');
      Directory(path.dirname(room)).createSync(recursive: true);
      File(room).writeAsStringSync(jsonEncode({'SYSTEM_SETUP': {}}));
      final r = await run(p, 'project.add', {
        'collection': 'rooms',
        'fields': {'path': room, 'label': 'R', 'priority': 2},
      }) as Map;
      expect(p.project.rooms.single.priority, 2);

      final w = await run(p, 'project.add', {
        'collection': 'installWindows',
        'fields': {
          'roomId': r['id'],
          'day': '2027-01-04',
          'start': 480,
          'end': 720,
        },
      }) as Map;
      expect(p.project.installWindows.single.startMinutes, 480);
      await run(p, 'project.remove',
          {'collection': 'installWindows', 'id': w['id']});
      expect(p.project.installWindows, isEmpty);
    });

    test('a patch sets a field no command covers, and is on Undo', () async {
      final p = provider();
      await run(p, 'project.new', {'name': 'Job'});
      await expectLater(
          run(p, 'project.patch', {'fields': {'history': []}}), refused());
      await expectLater(
          run(p, 'project.patch', {'fields': {'rooms': []}}), refused());
      await expectLater(
          run(p, 'project.patch', {'fields': {'notAField': 1}}), refused());

      await run(p, 'project.patch', {
        'fields': {'onlineFolder': r'C:\Sync\Job'},
      });
      expect(p.project.onlineFolder, r'C:\Sync\Job');
      expect(p.project.history.last.field, 'Project data');
      await run(p, 'project.undo');
      expect(p.project.onlineFolder, isEmpty);
    });

    test('closing guards unsaved work', () async {
      final p = provider();
      await run(p, 'project.new', {'name': 'Job'});
      await run(p, 'project.set', {'stakeholder': 'Dean'});
      await expectLater(run(p, 'project.close'), refused(409));
      await run(p, 'project.close', {'discardUnsaved': true});
      expect(p.hasOpenProject, isFalse);
    });
  });
}

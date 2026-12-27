import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/av_device_library.dart';
import 'package:extron_configurator/av_flow_model.dart';
import 'package:extron_configurator/cost_estimate.dart';
import 'package:extron_configurator/labor_rates.dart';
import 'package:extron_configurator/project_estimate.dart';

/// Pricing a job once per change instead of once per frame.
///
/// The Project tab asks for the estimate on every build, and it rebuilds on
/// every keystroke. A forty-room job is about a thousand priced lines merged
/// onto one master list, so the tab was pricing the whole building several
/// times a second while somebody typed its name into a box.
///
/// The failure this guards is the other one: a cached answer that outlives the
/// change that invalidated it. A quote that is fast and wrong is worse than a
/// quote that is slow.
void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('rcb_estimate_cache'));
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  String writeRoom(String stem, String name) {
    final configPath = path.join(dir.path, '${stem}_config.json');
    File(configPath).writeAsStringSync(jsonEncode({
      'SYSTEM_SETUP': {'gui_full_room_name': name},
    }));
    File(path.join(dir.path, '${stem}_config_av_flow.json'))
        .writeAsStringSync(jsonEncode({
      'nodes': [
        AvNode(
          id: 'd1',
          label: 'Lectern TX',
          model: 'DTP2 T 211',
          pos: Offset.zero,
          ports: const [],
        ).toJson(),
      ],
    }));
    return configPath;
  }

  AppStateProvider withProject() {
    final p = AppStateProvider(autoLoadSettings: false);
    p.avDeviceLibrary = AvDeviceLibrary.empty()
      ..upsert(const AvDeviceTemplate(
        model: 'DTP2 T 211',
        manufacturer: 'Extron',
        partNumber: '60-1439-13',
        category: 'Transmitter',
        price: 500,
        ports: [],
      ));
    p.newProject(name: 'Bessey refresh', building: 'BSS');
    p.addRoomToProject(writeRoom('a', 'Bessey 101'));
    return p;
  }

  group('incremental room pricing', () {
    void checkFresh(AppStateProvider p) {
      final cached = p.priceProject();
      final fresh = computeProjectEstimate(
        project: p.project,
        projectPath: p.currentProjectPath,
        library: p.avDeviceLibrary,
        rates: p.laborRates,
        baseCosts: p.baseCosts,
        tier: p.pricingTier,
        defaultTaxPercent: p.defaultTaxPercent,
      );
      expect(cached.grandTotal, fresh.grandTotal);
      expect(cached.optionalTotal, fresh.optionalTotal);
      expect(cached.rooms.map((r) => r.total), fresh.rooms.map((r) => r.total));
      expect(cached.master.map((m) => (m.key, m.qty, m.total)),
          fresh.master.map((m) => (m.key, m.qty, m.total)));
    }

    test('live edits preserve other prices and a refresh replaces them', () async {
      final p = withProject();
      p.addRoomToProject(writeRoom('b', 'Bessey 102'));
      await p.openProjectRoomRef(p.project.rooms.first);
      final before = p.priceProject();
      final key = before.rooms.first.estimate!.equipment.single.key;
      p.setAvCostPrice(key, 725);
      final after = p.priceProject();
      expect(after.grandTotal, before.grandTotal + 225);
      expect(after.rooms.last.estimate, same(before.rooms.last.estimate));
      expect(after.rooms.first.estimate, isNot(same(before.rooms.first.estimate)));
      await p.refreshProjectRoomsInBackground();
      final refreshed = p.priceProject();
      expect(refreshed.rooms.last.estimate, isNot(same(after.rooms.last.estimate)));
      expect(refreshed.grandTotal, after.grandTotal);
    });

    test('filter and RFQ changes reuse costs but rebuild the master list', () {
      final p = withProject();
      p.addRoomToProject(writeRoom('b', 'Bessey 102'));
      final first = p.priceProject();
      p.pinProjectPart(first.master.first.key, p.project.rfqs.last.id);
      final retagged = p.priceProject();
      expect(retagged.rooms.first.estimate, same(first.rooms.first.estimate));
      expect(retagged.master.first.rfq?.id, p.project.rfqs.last.id);
      p.setProjectBuildingShown('OTHER', false);
      expect(p.priceProjectShown().rooms.last.estimate, same(first.rooms.last.estimate));
      checkFresh(p);
    });

    test('priority edits recost only rooms using that scope', () {
      final p = withProject();
      p.addRoomToProject(writeRoom('b', 'Bessey 102'));
      p.project.rooms[0] = p.project.rooms.first.copyWith(priority: 2);
      final before = p.priceProject();
      p.setPriorityBuysOnly(2, ['Camera']);
      final scoped = p.priceProject();
      expect(scoped.rooms.first.total, 0);
      expect(scoped.rooms.last.estimate, same(before.rooms.last.estimate));
      checkFresh(p);
      p.setPriorityAddOns(2, [(model: 'DTP2 T 211', description: 'Extra', qty: 2.0)]);
      checkFresh(p);
      p.project.priorityBuysOnly[2]!.clear();
      p.notifyListeners();
      checkFresh(p);
      p.setProjectRoomWhole(p.project.rooms.first.id, true);
      checkFresh(p);
    });

    test('rates, tiers, catalog, tax and partial options match a fresh quote', () {
      final p = withProject();
      final settings = RoomCostSettings()
        ..labor.add(const LaborLine(id: 'L1', rateId: 'cts3', hours: 2))
        ..extraEquipment.addAll([
          const CostLineItem(id: 'EQP_1', description: 'A', unitPrice: 120),
          const CostLineItem(id: 'EQP_2', description: 'B', unitPrice: 90),
        ])
        ..optionalLines.addAll(['EQP_1', 'EQP_2']);
      File(path.join(dir.path, 'a_config_cost.json'))
          .writeAsStringSync(jsonEncode({'cost': settings.toJson()}));
      checkFresh(p);
      p.setProjectIncludeOptional(true);
      checkFresh(p);
      p.setProjectRoomOptionLine(p.project.rooms.first.id, 'EQP_2', false,
          allKeys: settings.optionalLines);
      checkFresh(p);
      p.setProjectTaxPercent(8.25);
      checkFresh(p);
      p.laborRates.upsert(const LaborRate(id: 'cts3', name: 'Tech', hourlyRate: 125));
      p.notifyListeners();
      checkFresh(p);
      p.avDeviceLibrary.upsert(const AvDeviceTemplate(
        model: 'DTP2 T 211', category: 'Transmitter',
        price: 900, educationPrice: 650, ports: [],
      ));
      p.notifyListeners();
      checkFresh(p);
      p.pricingTier = PricingTier.education;
      p.notifyListeners();
      checkFresh(p);
      final before = p.priceProject().rooms.first.estimate;
      p.baseCosts.aliases['New alias'] = 'Display';
      p.notifyListeners();
      expect(p.priceProject().rooms.first.estimate, isNot(same(before)));
      checkFresh(p);
    });
  });

  test('asking twice with nothing in between is asking once', () {
    final p = withProject();
    final first = p.priceProject();
    // The same object, not an equal one: the tab asks for this on every build
    // and the point is that no work happened the second time.
    expect(identical(p.priceProject(), first), isTrue);
  });

  test('typing a job name does not re-price the building', () {
    final p = withProject();
    final first = p.priceProject();

    p.setProjectField(name: 'Bessey Hall AV refresh');
    // The estimate holds the project itself, so the new name is already on the
    // cached answer — there is nothing to recompute and nothing stale.
    final after = p.priceProject();
    expect(identical(after, first), isTrue);
    expect(after.project.name, 'Bessey Hall AV refresh');
  });

  test('display and metadata changes preserve room models and pricing', () {
    final p = withProject();
    final model = p.avFlowModel;
    final cost = p.roomCost;
    final estimate = p.priceProject();
    final revision = p.revision;
    var events = 0;
    p.addListener(() => events++);
    p.setProjectField(name: 'Updated');
    p.setProjectPartFiltersOpen(!p.projectPartFiltersOpen);
    p.setProjectBuildingShown('BSS', false);
    expect(events, 3);
    expect(p.revision, revision);
    expect(p.avFlowModel, same(model));
    expect(p.roomCost, same(cost));
    expect(p.priceProject(), same(estimate));
    final drawing = p.cablingDrawing;
    p.setAvCostPrice('test', 123);
    expect(p.avFlowModel, same(model));
    expect(p.cablingDrawing, same(drawing));
    expect(p.priceProject(), isNot(same(estimate)));
    expect(p.roomCost, isNot(same(cost)));
    expect(p.revision, greaterThan(revision));
  });

  test('preload reports each room and ignores a replaced project', () async {
    final p = withProject();
    for (var i = 0; i < 8; i++) {
      p.addRoomToProject(writeRoom('room$i', 'Room $i'));
    }
    final progress = <int>[];
    await p.preloadProjectRooms(onProgress: (done, _) => progress.add(done));
    expect(progress, List.generate(10, (i) => i));
    final refresh = p.refreshProjectRoomsInBackground();
    p.newProject(name: 'Other');
    expect(await refresh, 0);
    expect(p.priceProject().rooms, isEmpty);
  });

  test('queued refreshes stop when the provider is disposed', () async {
    final p = withProject();
    final first = p.refreshProjectRoomsInBackground();
    final second = p.refreshProjectRoomsInBackground();
    p.dispose();
    expect(await first, 0);
    expect(await second, 0);
  });

  test('changing the currency does re-price it', () {
    final p = withProject();
    final first = p.priceProject();

    p.setProjectField(currency: '€');
    final after = p.priceProject();
    // Every money figure on the estimate was formatted with the old symbol.
    expect(identical(after, first), isFalse);
    expect(after.currency, '€');
  });

  group('a change that moves a number is never served from the cache', () {
    test('a second room', () {
      final p = withProject();
      final before = p.priceProject().grandTotal;
      p.addRoomToProject(writeRoom('b', 'Bessey 103'));
      expect(p.priceProject().grandTotal, greaterThan(before));
    });

    test('a room taken off the job', () {
      final p = withProject();
      expect(p.priceProject().grandTotal, greaterThan(0));

      p.updateProjectRoom(p.project.rooms.first.id, included: false);
      expect(p.priceProject().grandTotal, 0);
    });

    test('a room renamed on the job', () {
      final p = withProject();
      expect(p.priceProject().rooms.first.name, 'Bessey 101');

      // Room refs are immutable and a label edit replaces one, so a cached
      // estimate would go on holding the ref it was built with.
      p.updateProjectRoom(
        p.project.rooms.first.id,
        label: 'Bessey 101 (phase 2)',
      );
      expect(p.priceProject().rooms.first.name, 'Bessey 101 (phase 2)');
    });

    test('a part pinned to another package', () {
      final p = withProject();
      final line = p.priceProject().master.first;
      final rfq = p.project.rfqs.last;

      p.pinProjectPart(line.key, rfq.id, partName: line.description);
      expect(p.priceProject().master.first.rfq?.id, rfq.id);
    });

    test('saving the open room re-reads that room and no other', () async {
      final p = withProject();
      final second = writeRoom('b', 'Bessey 103');
      p.addRoomToProject(second);
      expect(
        [for (final r in p.priceProject().rooms) r.name],
        ['Bessey 101', 'Bessey 103'],
      );

      // The open room, edited and saved.
      await p.openConfigAtPath(p.project.rooms.first.configPath);
      final setup = p.roomConfig['SYSTEM_SETUP'] as Map;
      setup['gui_full_room_name'] = 'Bessey 101 West';
      // Somebody else's window moved the OTHER room while this one was being
      // saved. It stays cached: a save is not a Refresh, and re-reading forty
      // files to learn that one of them moved is what this replaced.
      writeRoom('b', 'Bessey 103 Annex');

      await p.saveCurrentConfigToFile();

      final after = [for (final r in p.priceProject().rooms) r.name];
      expect(after.first, 'Bessey 101 West', reason: 'the room that changed');
      expect(after[1], 'Bessey 103', reason: 'still the cached read');

      // And Refresh is still the thing that picks the other one up.
      p.refreshProjectRooms();
      expect(p.priceProject().rooms[1].name, 'Bessey 103 Annex');
    });

    test('Refresh reads every room again in the background', () async {
      final p = withProject();
      expect(p.priceProject().rooms.first.name, 'Bessey 101');
      writeRoom('a', 'Bessey 101 West');
      // The old figures stay until the new ones are in.
      final reading = p.refreshProjectRoomsInBackground();
      expect(p.priceProject().rooms.first.name, 'Bessey 101');
      expect(await reading, greaterThan(0));
      expect(p.priceProject().rooms.first.name, 'Bessey 101 West');
    });

    test('a written room is read again when the job is replaced mid-refresh',
        () async {
      final p = withProject();
      final ref = p.project.rooms.first;
      expect(p.priceProject().rooms.first.name, 'Bessey 101');
      // A price written into the room's files, then a colleague's save merged
      // in while the refresh is still reading.
      final written = writeRoom('a', 'Bessey 101 West');
      final reading = p.refreshProjectRoomsInBackground(
        writtenPaths: {ref.id: written},
      );
      p.replaceProjectDocument(p.project.toJson(), clean: true);
      expect(await reading, 0);
      expect(p.priceProject().rooms.first.name, 'Bessey 101 West');
    });

    test('the rooms being re-read off disk', () {
      final p = withProject();
      expect(p.priceProject().rooms.first.name, 'Bessey 101');

      // Somebody else's window saved the room. Refresh is the only thing that
      // can know, and the estimate has to follow it.
      writeRoom('a', 'Bessey 101 West');
      p.refreshProjectRooms();
      expect(p.priceProject().rooms.first.name, 'Bessey 101 West');
    });
  });
}

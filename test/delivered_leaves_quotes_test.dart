import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/av_device_library.dart';
import 'package:extron_configurator/av_flow_model.dart';
import 'package:extron_configurator/building_project.dart';
import 'package:extron_configurator/project_estimate.dart';

/// A part that is all delivered before it was ever quoted leaves every
/// package, and stays on the job.
void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('rcb_delivered_rfq'));
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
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
          id: 'PROJECTORDEVICE_1',
          label: 'Projector',
          model: 'PowerLite L610U',
          pos: Offset.zero,
          ports: const [],
        ).toJson(),
      ],
    }));
    return configPath;
  }

  ({AppStateProvider p, String rfqId, String key}) job({int rooms = 1}) {
    final p = AppStateProvider(autoLoadSettings: false);
    p.avDeviceLibrary = AvDeviceLibrary.empty()
      ..upsert(const AvDeviceTemplate(
        model: 'PowerLite L610U',
        manufacturer: 'Epson',
        category: 'Projector',
        price: 1000,
        ports: [],
      ));
    p.newProject(name: 'Bessey refresh', building: 'BSS');
    final rfq = p.addProjectRfq(title: 'Epson package');
    p.updateProjectRfq(rfq.copyWith(manufacturers: const ['Epson']));
    final vendor = p.addProjectVendor(name: 'Epson Direct');
    p.inviteVendorToRfq(rfq.id, vendor.id);
    for (var i = 0; i < rooms; i++) {
      p.addRoomToProject(writeRoom('r$i', 'Bessey 10$i'));
    }
    final key = p.priceProject().master
        .firstWhere((l) => l.manufacturer == 'Epson')
        .key;
    return (p: p, rfqId: rfq.id, key: key);
  }

  MasterPartLine lineOf(AppStateProvider p, String key) =>
      p.priceProject().master.firstWhere((l) => l.key == key);

  test('delivered in full off a draft package: out of the package, still on '
      'the job', () {
    final (:p, :rfqId, :key) = job();
    expect(lineOf(p, key).rfq?.id, rfqId);

    p.addProjectDelivery(partKey: key, qty: 1);

    final line = lineOf(p, key);
    expect(line.rfq, isNull);
    expect(line.qty, 1);
    expect(p.project.partRfqs[key], kRfqUntaggedPin);
    expect(p.project.orderForPart(key)!.withoutQuote, isTrue);
    expect(
      p.priceProject().packages.where((v) => v.rfq?.id == rfqId),
      isEmpty,
    );
  });

  test('part delivered: the rest still goes out for quotes', () {
    final (:p, :rfqId, :key) = job(rooms: 2);
    p.addProjectDelivery(partKey: key, qty: 1);
    expect(lineOf(p, key).rfq?.id, rfqId);
    expect(p.project.partRfqs[key], isNull);
  });

  test('a package already sent out keeps the part', () {
    final (:p, :rfqId, :key) = job();
    p.markRfqSent(rfqId);
    p.addProjectDelivery(partKey: key, qty: 1);
    expect(lineOf(p, key).rfq?.id, rfqId);
    expect(p.project.orderForPart(key)!.withoutQuote, isFalse);
  });

  test('a part off the list is named, never shown as its key', () {
    final job = BuildingProject(name: 'Bessey');
    expect(job.partNameOffList('equipment|model:pt-req15lbug'), 'pt-req15lbug');
    expect(job.partNameOffList('equipment|pn:ab-12'), 'AB-12');
    expect(job.partNameOffList('misc|desc:acme~wall plate'), 'acme wall plate');
    job.addDelivery(
      partKey: 'equipment|model:pt-req15lbug',
      itemName: 'PT-REQ15LBUG',
      qty: 1,
    );
    expect(job.partNameOffList('equipment|model:pt-req15lbug'), 'PT-REQ15LBUG');
  });

  test('a one-off purchase leaves the package alone', () {
    final (:p, :rfqId, :key) = job();
    p.addProjectDelivery(partKey: key, qty: 1, oneOff: true);
    expect(lineOf(p, key).rfq?.id, rfqId);
  });
}

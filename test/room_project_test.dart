import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:extron_configurator/csdu_processor.dart';
import 'package:extron_configurator/room_project.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('room_project_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  RoomProjectFiles roomAt(String room) {
    final code = path.join(tmp.path, 'tpl', 'rooms', room, 'code');
    Directory(path.join(code, 'upload_to_root')).createSync(recursive: true);
    return roomProjectFilesFor(
        path.join(code, 'upload_to_root', 'config.json'))!;
  }

  test('files are found from the config path', () {
    final f = roomAt('BSS108');
    expect(f.room, 'BSS108');
    expect(path.basename(f.projectFile), 'BSS108.json');
    expect(f.exists, isFalse);
    expect(f.templateRoot, path.join(tmp.path, 'tpl'));
    expect(roomProjectFilesFor(path.join(tmp.path, 'x', 'config.json')),
        isNull);
  });

  test('a new project has a processor and a panel, addresses in the data',
      () {
    final p = newRoomProject('BSS108');
    expect(p.system('name'), 'BSS108');
    expect(p.devices.map(RoomProject.alias), ['MainProcessor', 'MainTLP']);
    expect(p.system('primary_device_alias'), 'MainProcessor');
    final lan = RoomProject.interfaces(p.devices.first).first;
    expect(lan['address'], '/MainProcessor/address/LAN');
    p.setAddress(lan, '10.1.2.3');
    expect(p.data['MainProcessor']['address']['LAN'], '10.1.2.3');
    expect(p.addressOf(lan), '10.1.2.3');
  });

  test('renaming an alias follows it into the primary, data and refs', () {
    final p = newRoomProject('R');
    final proc = p.devices.first;
    p.setAddress(RoomProject.interfaces(proc).first, '10.0.0.1');
    p.renameAlias(proc, 'Proc');
    expect(p.system('primary_device_alias'), 'Proc');
    expect(p.data.containsKey('MainProcessor'), isFalse);
    expect(RoomProject.interfaces(proc).first['address'],
        '/Proc/address/LAN');
    expect(p.addressOf(RoomProject.interfaces(proc).first), '10.0.0.1');
  });

  test('a second panel gets a new alias', () {
    final p = newRoomProject('R');
    final d = p.addDevice(deviceTypeForPart('60-1562-02')!, 'R');
    expect(RoomProject.alias(d), 'MainTLP2');
    expect(RoomProject.kindOf(d), ExtronDeviceKind.panel);
  });

  test('keeping an address in the project and back', () {
    final p = newRoomProject('R');
    final proc = p.devices.first;
    final i = RoomProject.interfaces(proc).first;
    p.setAddress(i, '10.0.0.9');
    p.keepInData(proc, i, false);
    expect(i['address'], '10.0.0.9');
    expect(p.data.containsKey('MainProcessor'), isFalse);
    p.keepInData(proc, i, true);
    expect(p.isRef(i), isTrue);
    expect(p.addressOf(i), '10.0.0.9');
  });

  test('a project from a model is renamed and its LAN blanked', () {
    final model = newRoomProject('BSS108');
    model.setAddress(RoomProject.interfaces(model.devices.first).first,
        '10.248.132.237');
    model.setAddress(RoomProject.interfaces(model.devices[1]).first,
        '192.168.254.250');
    final p = newRoomProject('ARTS115', model: model);
    expect(p.system('name'), 'ARTS115');
    expect(p.devices.first['name'], 'ARTS115 - Controller');
    expect(p.addressOf(RoomProject.interfaces(p.devices.first).first), '');
    expect(p.addressOf(RoomProject.interfaces(p.devices[1]).first),
        '192.168.254.250');
    // The model is untouched.
    expect(model.system('name'), 'BSS108');
  });

  test('problems: name, processor1, IP, WhereUsed and layout', () {
    final f = roomAt('BSS108');
    final p = newRoomProject('Other');
    p.setAddress(RoomProject.interfaces(p.devices.first).first, '10.0.0.1');
    final texts = projectProblems(p, f,
            systemSetup: {'processor1': 'Proc', 'spdevice1': 'Nope'},
            processorIp: '10.0.0.2')
        .map((e) => e.text)
        .join('\n');
    expect(texts, contains('is not the room BSS108'));
    expect(texts, contains('processor1 is "Proc"'));
    expect(texts, contains('spdevice1 is "Nope"'));
    expect(texts, contains('processors.json says 10.0.0.2'));
    expect(texts, contains('MainTLP has no layout file'));
    expect(texts, contains('MainTLP_WhereUsedReportSheet.csv'));
  });

  test('saving backs up what was there', () async {
    final f = roomAt('R');
    File(f.projectFile).writeAsStringSync('{"old": true}');
    final p = newRoomProject('R');
    final backups = await saveRoomProject(p, f,
        backupDir: path.join(tmp.path, 'bak'), now: DateTime(2026, 12, 4));
    expect(backups, hasLength(1));
    expect(File(backups.first).readAsStringSync(), '{"old": true}');
    final again = RoomProject.load(f)!;
    expect(again.devices, hasLength(2));
    expect(jsonDecode(File(f.dataFile(again)).readAsStringSync()),
        contains('MainProcessor'));
    // Nothing changed: no new backup.
    expect(await saveRoomProject(again, f, backupDir: path.join(tmp.path, 'bak')),
        isEmpty);
  });

  test('a panel whose layout is made for another model', () {
    // 60-1562-02 is a TLP Pro 725T.
    expect(deviceTypeForPart('60-1562-02')!.title, contains('725'));
    expect(panelLayoutMismatch('60-1562-02', '725_Template_SWITCH_CAM.gdl'),
        isNull);
    expect(panelLayoutMismatch('60-1562-02', '725T_Main.gdl'), isNull);
    expect(panelLayoutMismatch('60-1562-02', '1025M_NAV.gdl'),
        contains('looks made for a 1025M'));
    expect(panelLayoutMismatch('60-1562-02', '725M_Main.gdl'),
        contains('725M'));
    // No model in the name, or an unknown part: nothing to say.
    expect(panelLayoutMismatch('60-1562-02', 'Main.gdl'), isNull);
    expect(panelLayoutMismatch('99-9999-99', '1025M_NAV.gdl'), isNull);
  });

  test('src/ui names out of step with the WhereUsed sheet', () {
    final ui = [
      const UiName('Lbl_Select_Source', '673', 'tlp.py'),
      const UiName('Btn_Main_Power', '10', 'tlp.py'),
      const UiName('Btn_Not_In_Sheet', '99', 'tlp.py'),
    ];
    final bad = uiSheetMismatches(ui, {
      r'C:\x\MainTLP_WhereUsedReportSheet.csv': [
        const WhereUsedRow('131', 'Label', 'Lbl_Select_Source', 'Main'),
        const WhereUsedRow('10', 'Button', 'Btn_Main_Power', 'Main'),
      ],
    });
    expect(bad, [
      'Lbl_Select_Source is 673 in tlp.py but 131 in '
          'MainTLP_WhereUsedReportSheet.csv (Label on page "Main")',
    ]);
  });
}

import 'dart:io';

import 'package:extron_configurator/building_project.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

// A job saved on a PC can point at a file on that PC's own disk (a plan in
// Box). Off Windows that path must never be joined onto the job's folder.
void main() {
  final job = '/Volumes/ATEC/CTS/StaffFiles/Classroom Technology/Projects/'
      'TestProject/TestProject.json';

  test('a C: path is not put under the job folder', () {
    final r = BuildingProject.resolvePath(
        r'C:\Users\someone\Documents\plans.pdf', job);
    if (Platform.isWindows) return;
    expect(r, isNot(contains('TestProject/C:')));
    expect(r, r'C:/Users/someone/Documents/plans.pdf');
  });

  test('a Box path comes across to Box Drive on a Mac', () {
    final home = Directory.systemTemp.createTempSync('rcb_home').path;
    addTearDown(() => Directory(home).deleteSync(recursive: true));
    expect(
      BuildingProject.windowsDrivePathHere(
          'C:/Users/dstanley/Box/BSS/BSS Conformed Plans.pdf',
          home: home),
      path.join(home, 'Library', 'CloudStorage', 'Box-Box', 'BSS',
          'BSS Conformed Plans.pdf'),
    );
    // An older Box Drive, with only ~/Box there.
    Directory(path.join(home, 'Box')).createSync();
    expect(
      BuildingProject.windowsDrivePathHere('C:/Users/x/Box/a.pdf', home: home),
      path.join(home, 'Box', 'a.pdf'),
    );
  });
}

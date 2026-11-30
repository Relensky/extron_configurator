import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

import 'package:extron_configurator/project_responsibility_view.dart';

/// A CUTSHEET ON THE MATRIX OPENS ON EVERY DEVICE THE MATRIX IS READ ON.
///
/// The BSS test job's screen cutsheet was stored as a path into one PC's Box
/// folder on its C: drive, and opened on that PC and nowhere else. A file
/// chosen from outside the job folder is now copied into it, and a link that
/// was stored the old way finds the file by name in that folder.
void main() {
  late Directory dir;
  late String project;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('rcb_cutsheet');
    project = path.join(dir.path, 'job', 'BSS_project.json');
    Directory(path.dirname(project)).createSync(recursive: true);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  File write(String at, String text) =>
      File(at)..createSync(recursive: true)..writeAsStringSync(text);

  test('a file from outside the job is copied into its Cutsheets folder', () async {
    final outside = write(path.join(dir.path, 'Box', 'spec.pdf'), 'one');
    final stored = await importCutsheet(outside.path, project);
    expect(stored, path.join(kCutsheetFolder, 'spec.pdf'));
    expect(
      File(path.join(dir.path, 'job', kCutsheetFolder, 'spec.pdf'))
          .readAsStringSync(),
      'one',
    );
  });

  test('picked twice it is one copy; a different file of that name is not '
      'overwritten', () async {
    final a = write(path.join(dir.path, 'a', 'spec.pdf'), 'one');
    final b = write(path.join(dir.path, 'b', 'spec.pdf'), 'other');
    expect(await importCutsheet(a.path, project),
        path.join(kCutsheetFolder, 'spec.pdf'));
    expect(await importCutsheet(a.path, project),
        path.join(kCutsheetFolder, 'spec.pdf'));
    expect(await importCutsheet(b.path, project),
        path.join(kCutsheetFolder, 'spec (2).pdf'));
  });

  test('a file already in the job folder is stored relative, not copied', () async {
    final inside = write(path.join(dir.path, 'job', 'docs', 'spec.pdf'), 'x');
    expect(await importCutsheet(inside.path, project),
        path.join('docs', 'spec.pdf'));
    expect(Directory(path.join(dir.path, 'job', kCutsheetFolder)).existsSync(),
        isFalse);
  });

  test("a link into one PC's C: drive finds the file in the job's Cutsheets "
      'folder', () {
    const link =
        r'C:\Users\someone\Box\BSS\Spec_Sheets\Screens\84327LS_Spec Data.pdf';
    expect(isLocalDrivePath(link), isTrue);
    final copy = write(
      path.join(dir.path, 'job', kCutsheetFolder, '84327LS_Spec Data.pdf'),
      'x',
    );
    expect(findCutsheet(link, project), copy.path);
  });

  test('a link to a file that is there is left alone', () {
    final there = write(path.join(dir.path, 'job', 'spec.pdf'), 'x');
    expect(findCutsheet('spec.pdf', project), there.path);
    expect(isLocalDrivePath('spec.pdf'), isFalse);
  });
}

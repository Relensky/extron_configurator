import 'dart:io';

import 'package:extron_configurator/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

// An iPhone once sent its own Python Modules Path - a folder above the
// modules, under its own SMB mount - to the shared settings. An iPad took it
// and found no modules, so its module lists, keep-alive commands and device
// manuals were empty. A chosen folder with no modules gives way to
// <root>/devices when that has them.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('modules_fallback_'));
  tearDown(() => dir.deleteSync(recursive: true));

  String folder(String name, {bool withModule = false}) {
    final d = Directory(path.join(dir.path, name))..createSync(recursive: true);
    if (withModule) {
      File(path.join(d.path, 'nec_display_E868.py')).writeAsStringSync('');
    }
    return d.path;
  }

  test('a chosen folder with no modules gives way to the root\'s', () {
    final chosen = folder('Classroom Technology');
    final root = folder('Configurator_Files/devices', withModule: true);
    expect(AppStateProvider.modulesFolderMisses(chosen, root), isTrue);
  });

  test('a chosen folder that is not on this device gives way too', () {
    final root = folder('Configurator_Files/devices', withModule: true);
    expect(
      AppStateProvider.modulesFolderMisses(
          '/private/var/mobile/Library/LiveFiles/elsewhere', root),
      isTrue,
    );
  });

  test('a chosen folder with modules is kept', () {
    final chosen = folder('my_modules', withModule: true);
    final root = folder('Configurator_Files/devices', withModule: true);
    expect(AppStateProvider.modulesFolderMisses(chosen, root), isFalse);
  });

  test('nothing better to fall back to: the choice stands', () {
    final chosen = folder('empty_a');
    final root = folder('empty_b');
    expect(AppStateProvider.modulesFolderMisses(chosen, root), isFalse);
  });
}

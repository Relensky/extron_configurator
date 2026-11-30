import 'dart:async';
import 'dart:io';

import 'package:extron_configurator/team/folder_watch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('folder_watch_test');
  });

  tearDown(() async {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  });

  test('reports a file written in the folder', () async {
    final got = Completer<String>();
    final sub = watchFolderInBackground(dir.path).listen((p) {
      if (p.endsWith('note.json') && !got.isCompleted) got.complete(p);
    });
    // The watch starts in another isolate; keep writing until it is seen.
    final writer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      File('${dir.path}${Platform.pathSeparator}note.json')
          .writeAsStringSync('${DateTime.now()}');
    });
    try {
      final path = await got.future.timeout(const Duration(seconds: 10));
      expect(path, endsWith('note.json'));
    } finally {
      writer.cancel();
      await sub.cancel();
    }
  });

  test('a folder that does not exist ends with an error', () async {
    final missing = '${dir.path}${Platform.pathSeparator}nope';
    final errors = <Object>[];
    final done = Completer<void>();
    watchFolderInBackground(missing).listen((_) {},
        onError: errors.add, onDone: done.complete);
    await done.future.timeout(const Duration(seconds: 10));
    expect(errors, isNotEmpty);
  });

  test('cancelling right away is safe', () async {
    final sub = watchFolderInBackground(dir.path).listen((_) {});
    await sub.cancel();
  });
}

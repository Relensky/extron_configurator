import 'dart:io';

import 'package:extron_configurator/team/folder_watch.dart';
import 'package:flutter_test/flutter_test.dart';

// [iOS NO WATCH]: where folder watching is missing (iOS) the stream ends
// quietly instead of carrying an error nothing catches.
void main() {
  test('a folder watch never errors where watching is not supported', () async {
    final dir = Directory.systemTemp.createTempSync('watch_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final stream = watchFolderInBackground(dir.path);
    if (FileSystemEntity.isWatchSupported) {
      final sub = stream.listen((_) {});
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await sub.cancel();
    } else {
      expect(await stream.toList(), isEmpty);
    }
  });
}

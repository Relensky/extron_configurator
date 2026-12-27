import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:extron_configurator/team/team_chat.dart';
import 'package:extron_configurator/team/team_presence.dart';

// Ported from the dashboard's team_presence_chat_test.dart (1.72.29): read
// and closed markers are saved in order, so a close survives a restart.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('team_marks_'));
  tearDown(() => dir.deleteSync(recursive: true));

  const ann = TeamIdentity(user: 'ann', machine: 'PC-1');
  const bob = TeamIdentity(user: 'bob', machine: 'PC-2');

  test('rapid read and close updates persist the latest snapshot', () async {
    final store = ChatStore(dir.path);
    final marks = {'room': DateTime(2026, 12, 1)};
    final first = store.writeMarks('bob', marks);
    marks['closed:room'] = DateTime(2026, 12, 2);
    final second = store.writeMarks('bob', marks);
    final expected = Map.of(marks);
    marks.clear();
    await Future.wait([first, second]);
    expect(await store.readMarks('bob'), expected);
  });

  test('a closed thread stays closed on the next start', () async {
    final a = TeamChat(identity: ann);
    final b = TeamChat(identity: bob);
    await a.attach(dir.path);
    await b.attach(dir.path);
    await a.post('lamp out', to: roomChannel('ARTS 209'));
    await b.poll();
    expect(b.channels.map((c) => c.label), contains('ARTS 209'));

    final saved = b.closeChannel(roomChannel('ARTS 209'));
    expect(b.channels.map((c) => c.label), isNot(contains('ARTS 209')));

    await saved;
    final again = TeamChat(identity: bob);
    await again.attach(dir.path);
    expect(again.channels.map((c) => c.label), isNot(contains('ARTS 209')));

    await Future.delayed(const Duration(milliseconds: 5));
    await a.post('fixed now', to: roomChannel('ARTS 209'));
    await again.poll();
    expect(again.channels.map((c) => c.label), contains('ARTS 209'));
    a.dispose();
    b.dispose();
    again.dispose();
  });
}

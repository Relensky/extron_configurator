import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:extron_configurator/team/team_presence.dart';

void main() {
  late Directory team;

  setUp(() => team = Directory.systemTemp.createTempSync('team_presence_'));
  tearDown(() => team.deleteSync(recursive: true));

  void note(String user, String machine, String app) {
    final now = DateTime.now().toUtc().toIso8601String();
    final dir = Directory('${team.path}/presence')..createSync(recursive: true);
    File('${dir.path}/$user@$machine@$app.json').writeAsStringSync(
      jsonEncode({
        'user': user,
        'machine': machine,
        'since': now,
        'heartbeat': now,
        'app': app,
      }),
    );
  }

  test('my apps on another computer are mine, not another person', () async {
    // The same login on a Windows PC (dashboard) and this Mac (this app),
    // plus someone else.
    note('DStanley', 'DSNPC3', 'dashboard');
    note('zpearse', 'ZHP-DESKTOP', 'dashboard');
    final board = TeamPresenceBoard(
      identity: const TeamIdentity(user: 'dstanley', machine: 'MAC1'),
      version: 'test',
      watch: false,
    );
    addTearDown(board.dispose);
    await board.attach(team.path);
    await board.beat();

    expect(board.others.map((p) => p.machine), contains('DSNPC3'));
    expect(board.myOtherComputers.map((p) => p.machine), ['DSNPC3']);
    expect(board.otherPeople.map((p) => p.user), ['zpearse']);
  });
}

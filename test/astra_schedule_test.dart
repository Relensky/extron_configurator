import 'dart:convert';

import 'package:extron_configurator/astra_api.dart';
import 'package:extron_configurator/astra_schedule.dart';
import 'package:extron_configurator/class_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers every calendar call with [rows], and counts the calls.
class _FakeAstra implements AstraTransport {
  _FakeAstra(this.rows);
  final List<List<Object?>> rows;
  final urls = <String>[];

  @override
  Future<String> get(String url) async {
    urls.add(url);
    return jsonEncode({'fields': kAstraFields.join(','), 'data': rows});
  }
}

List<Object?> _row(String name, String day, int from, int to,
        {int type = 2, String section = '', String end = ''}) =>
    ['id-$name', name, '${day}T00:00:00', '${end.isEmpty ? day : end}T00:00:00',
      from, to, type, 'BSS', '103', false, '', section];

// ACCT 201 meets Mon/Wed 9:00-9:50 in BSS 103 through the spring.
const _csv = '"TERM","CLASS_SUBJECT","CLASS_NUMBER","CLASS_TITLE",'
    '"START_TIME1","END_TIME1","DAYS1","BUILDING","ROOM",'
    '"CLASS_START_DATE","CLASS_END_DATE"\n'
    '"2272","ACCT","201","Accounting","09:00","09:50","MW","BSS","103",'
    '"19-JAN-27","15-MAY-27"\n';

void main() {
  test('astraRoomOf splits a room code', () {
    expect(astraRoomOf('BSS 103'), ('BSS', '103'));
    expect(astraRoomOf('bss-103a'), ('BSS', '103A'));
    expect(astraRoomOf('PHSC116'), ('PHSC', '116'));
    expect(astraRoomOf('103'), isNull);
  });

  test('a class the CSV has is dropped; events and make-ups are added',
      () async {
    final schedule = ClassScheduleIndex.parse(_csv);
    final fake = _FakeAstra([
      // Monday 2027-02-01: the CSV's own meeting, 5 minutes off.
      _row('ACCT 201 01', '2027-02-01', 545, 595, type: 1,
          section: 'ACCT 201 01'),
      // Tuesday: a make-up the CSV does not have.
      _row('ACCT 201 01', '2027-02-02', 600, 700, type: 1,
          section: 'ACCT 201 01'),
      // Thursday: an event.
      _row('Speech tournament', '2027-02-04', 780, 960),
      // Fri-Sat: runs past midnight, blocks both days.
      _row('Lock-in', '2027-02-05', 1200, 120, end: '2027-02-06'),
    ]);
    final astra = AstraBookings(transport: fake);
    final r = await addAstraTo(schedule, astra, ['BSS 103'],
        DateTime(2027, 2, 1), DateTime(2027, 2, 7));
    expect(r.status, contains('3 bookings'));
    final merged = schedule.withAstra(r.added);
    final all = merged.classesIn('bss103');
    expect(all, hasLength(4)); // the CSV section and 3 from Astra
    expect(merged.csvClassesIn('BSS 103'), hasLength(1));
    final astraRows = all.where((c) => c.term == kAstraTerm).toList();
    expect(astraRows.map((c) => c.label),
        ['ACCT 201', 'Speech tournament', 'Lock-in']);
    expect(astraRows.last.days, 'MTWRFSU');
    expect(astraRows.last.endMinutes, 24 * 60);

    // The finder sees Thursday afternoon taken.
    final days = findRoomDays(all,
        from: DateTime(2027, 2, 4), to: DateTime(2027, 2, 4));
    expect(days.single.free, isFalse);

    // The call asked for that room only, URL-encoded.
    expect(fake.urls.single, contains('calendarList'));
    expect(Uri.decodeComponent(fake.urls.single),
        contains('(BuildingCode=="BSS")&&(RoomNumber=="103")'));

    // Inside the range, again soon: from memory.
    await addAstraTo(schedule, astra, ['BSS 103'],
        DateTime(2027, 2, 2), DateTime(2027, 2, 3));
    expect(fake.urls, hasLength(1));
  });

  test('a build without the account adds nothing and says so', () async {
    final schedule = ClassScheduleIndex.parse(_csv);
    final r = await addAstraTo(schedule, AstraBookings(), ['BSS 103'],
        DateTime(2027, 2, 1), DateTime(2027, 2, 7));
    expect(r.added, isEmpty);
    expect(r.status, contains('not set up'));
  });

  test('a failed room is named, others still merge', () async {
    final schedule = ClassScheduleIndex.parse(_csv);
    final r = await addAstraTo(
        schedule,
        AstraBookings(transport: _Failing()),
        ['BSS 103'],
        DateTime(2027, 2, 1),
        DateTime(2027, 2, 7));
    expect(r.added, isEmpty);
    expect(r.status, contains('BSS 103 not pulled'));
    expect(schedule.withAstra(r.added).classesIn('BSS 103'), hasLength(1));
  });
}

class _Failing implements AstraTransport {
  @override
  Future<String> get(String url) async => throw const AstraBusy();
}

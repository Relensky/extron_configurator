// ============================================================================
// [FEATURE - ASTRA SCHEDULE]: Astra's room bookings, merged with the class
// schedule from the share (FacilitiesLinkClassScheduleDaily.csv).
//
// The CSV has class sections only; Astra also has events, make-ups, finals
// and same-day moves. The job's rooms are pulled one request each over the
// dates asked for (a room is far under Astra's 5000-row limit), and kept in
// memory for [kAstraFresh].
//
// [astraOnlyClasses] is the merge, as in instructor_contact_flutter: a class
// booking that matches a CSV meeting (same course, that day, start within 10
// minutes) is already in the schedule and dropped; everything else becomes a
// one-day ScheduledClass with term 'Astra'. A booking that runs past
// midnight blocks every day it touches, all day.
// ============================================================================

import 'dart:async';

import 'astra_api.dart';
import 'class_schedule.dart';

/// How old a room's bookings may get before they are pulled again.
const Duration kAstraFresh = Duration(minutes: 15);

/// Rooms pulled at once.
const int kAstraParallel = 4;

/// The term shown for a booking that came from Astra.
const String kAstraTerm = 'Astra';

/// "BSS 103" -> (BSS, 103): the building letters, then the rest. Null when
/// [code] has no room part.
(String, String)? astraRoomOf(String code) {
  final m = RegExp(r'^\s*([A-Za-z]+)[\s\-]*(\S.*?)\s*$').firstMatch(code);
  if (m == null) return null;
  return (m.group(1)!.toUpperCase(), m.group(2)!.toUpperCase());
}

/// The course an Astra class booking is for: "ACCT 201 08" -> (ACCT, 201).
(String, String)? astraCourseOf(AstraEvent e) {
  final src = e.section.isNotEmpty ? e.section : e.name;
  final parts = src.trim().split(RegExp(r'\s+'));
  if (parts.length < 2) return null;
  return (parts[0].toUpperCase(), parts[1].toUpperCase());
}

bool _inCsv(AstraEvent e, List<ScheduledClass> csv) {
  if (!e.isClass) return false;
  final course = astraCourseOf(e);
  if (course == null) return false;
  for (final c in csv) {
    if (c.subject.toUpperCase() != course.$1) continue;
    if (c.number.toUpperCase() != course.$2) continue;
    if (!c.meetsOn(e.date)) continue;
    if ((c.startMinutes - e.startMinute).abs() <= 10) return true;
  }
  return false;
}

/// The bookings in [events] (one room's) that the room's CSV classes [csv]
/// do not have, as schedule rows.
List<ScheduledClass> astraOnlyClasses(
  List<AstraEvent> events,
  List<ScheduledClass> csv,
) {
  final out = <ScheduledClass>[];
  for (final e in events) {
    if (!e.hasRoom) continue;
    if (_inCsv(e, csv)) continue;
    final multiDay = e.endDate.isAfter(e.date);
    if (!multiDay && e.endMinute <= e.startMinute) continue;
    final course = e.isClass ? astraCourseOf(e) : null;
    out.add(ScheduledClass(
      term: kAstraTerm,
      subject: course?.$1 ?? '',
      number: course?.$2 ?? '',
      title: e.name,
      building: e.building.trim().toUpperCase(),
      room: e.room.trim().toUpperCase(),
      days: multiDay ? 'MTWRFSU' : scheduleDayLetter(e.date),
      startMinutes: multiDay ? 0 : e.startMinute,
      endMinutes: multiDay ? 24 * 60 : e.endMinute,
      startDate: e.date,
      endDate: e.endDate,
    ));
  }
  return out;
}

typedef _Held = ({DateTime from, DateTime to, DateTime at, List<AstraEvent> events});

/// Astra's bookings for the rooms asked about, kept for [kAstraFresh].
class AstraBookings {
  AstraBookings({AstraTransport? transport, this.log})
      : _transport = transport ??
            (AstraAccount.fromBuild == null
                ? null
                : AstraHttpTransport(
                    account: () => AstraAccount.fromBuild,
                    log: log,
                  ));

  final AstraTransport? _transport;
  final void Function(String message)? log;

  /// Whether this build can pull from Astra (secrets.json had the account).
  bool get configured => _transport != null;

  final Map<String, _Held> _held = {};

  /// The bookings in [building] [room] from [from] to [to] (whole days).
  /// Served from memory when a fresh pull covers the range.
  Future<List<AstraEvent>> room(
    String building,
    String room,
    DateTime from,
    DateTime to,
  ) async {
    final t = _transport;
    if (t == null) {
      throw const AstraSignInNeeded(
        'No Astra API account in this build (secrets.json)',
      );
    }
    final first = DateTime(from.year, from.month, from.day);
    final last = DateTime(to.year, to.month, to.day);
    final key = scheduleRoomKey('$building$room');
    final h = _held[key];
    if (h != null &&
        !first.isBefore(h.from) &&
        !last.isAfter(h.to) &&
        DateTime.now().difference(h.at) < kAstraFresh) {
      return [
        for (final e in h.events)
          if (!e.endDate.isBefore(first) && !e.date.isAfter(last)) e,
      ];
    }
    final body = await t.get(astraCalendarUrl(
      first,
      days: last.difference(first).inDays + 1,
      building: building,
      room: room,
    ));
    final events = parseAstraCalendarList(body);
    _held[key] = (from: first, to: last, at: DateTime.now(), events: events);
    return events;
  }

  /// Forgets every pull, so the next asks Astra again.
  void clear() => _held.clear();
}

/// What [addAstraTo] found: each room's bookings the CSV lacks (by
/// [scheduleRoomKey]), for [ClassScheduleIndex.withAstra], and one line for
/// the screen.
typedef AstraMerge = ({Map<String, List<ScheduledClass>> added, String status});

/// Pulls each of [roomCodes] from [from] to [to]: the bookings [schedule]'s
/// CSV lacks. A room that fails is left out, so it keeps what it had.
Future<AstraMerge> addAstraTo(
  ClassScheduleIndex schedule,
  AstraBookings astra,
  List<String> roomCodes,
  DateTime from,
  DateTime to,
) async {
  if (!astra.configured) {
    return (
      added: const <String, List<ScheduledClass>>{},
      status: 'Astra: not set up in this build (no Astra API account).',
    );
  }
  final added = <String, List<ScheduledClass>>{};
  final failed = <String>[];
  String? why;
  var count = 0;
  final codes = {
    for (final c in roomCodes)
      if (c.trim().isNotEmpty) scheduleRoomKey(c): c,
  };
  final queue = codes.entries.toList();
  Future<void> one(MapEntry<String, String> r) async {
    final csv = schedule.csvClassesIn(r.value);
    // The CSV's own spelling of the room, when it has one.
    final split = csv.isNotEmpty
        ? (csv.first.building, csv.first.room)
        : astraRoomOf(r.value);
    if (split == null) return;
    try {
      final events = await astra.room(split.$1, split.$2, from, to);
      final mine = astraOnlyClasses(events, csv);
      added[r.key] = mine;
      count += mine.length;
    } catch (e) {
      failed.add(r.value);
      why ??= '$e';
      astra.log?.call('Astra pull for ${r.value} failed: $e');
    }
  }

  for (var i = 0; i < queue.length; i += kAstraParallel) {
    await Future.wait(queue.skip(i).take(kAstraParallel).map(one));
  }
  final rooms = added.length;
  final s = count == 1 ? '' : 's';
  final status = failed.isEmpty
      ? 'Astra: $count booking$s not in the class schedule, in $rooms '
          'room${rooms == 1 ? '' : 's'}.'
      : 'Astra: ${failed.join(', ')} not pulled ($why)'
          '${rooms == 0 ? '' : '; $count booking$s added for the rest'}.';
  return (added: added, status: status);
}

import 'dart:io';
import 'dart:isolate';

/// ============================================================================
///  WHEN IS THE ROOM FREE - install windows off the class schedule
/// ============================================================================
///  The Facilities export (FacilitiesLinkClassScheduleDaily.csv, the same file
///  the CTS-Dashboard reads) lists every class section: term, the room, the
///  days it meets, the start and end times, and the dates the section runs.
///  A classroom can only be worked on when nothing is meeting in it, so an
///  install is planned into the GAPS: the hours between classes on a teaching
///  day, and the whole days with nothing booked - weekends, breaks, the weeks
///  between terms.
///
///  The parsing is ported from the dashboard's `_parseScheduleCsvInBackground`
///  (term codes, `23-JAN-23` dates, 24-hour `HH:MM` times, online / TBA rows
///  dropped) so both apps read the export the same way.
/// ============================================================================

/// One class section that meets in a room.
class ScheduledClass {
  final String term;
  final String subject;
  final String number;
  final String title;
  final String building;
  final String room;

  /// Meeting days as the export writes them: `MWF`, `TR`. R is Thursday,
  /// S Saturday, U Sunday.
  final String days;

  /// Minutes after midnight.
  final int startMinutes;
  final int endMinutes;

  /// The first and last day the section meets.
  final DateTime startDate;
  final DateTime endDate;

  const ScheduledClass({
    required this.term,
    required this.subject,
    required this.number,
    required this.title,
    required this.building,
    required this.room,
    required this.days,
    required this.startMinutes,
    required this.endMinutes,
    required this.startDate,
    required this.endDate,
  });

  String get roomLabel => '$building $room';

  String get courseLabel =>
      [subject, number].where((s) => s.isNotEmpty).join(' ');

  /// The course, or the title for an Astra event with no course.
  String get label => courseLabel.isEmpty ? title : courseLabel;

  /// Whether it meets on [day].
  bool meetsOn(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    if (d.isBefore(startDate) || d.isAfter(endDate)) return false;
    return days.contains(scheduleDayLetter(d));
  }
}

/// The export's day letter for a date: M T W R F S U.
String scheduleDayLetter(DateTime d) =>
    const ['M', 'T', 'W', 'R', 'F', 'S', 'U'][d.weekday - 1];

/// `BSS 103`, `bss-103` and `BSS103` are one room.
String scheduleRoomKey(String s) =>
    s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// CSU term codes: `2242` is Spring 2024 (2 = Spring, 6 = Summer, 8 = Fall,
/// 1 = Winter). Anything else is returned as it was.
String formatCsuTerm(String code) {
  final c = code.trim();
  if (c.length == 4 && c.startsWith('2')) {
    final year = 2000 + (int.tryParse(c.substring(1, 3)) ?? 0);
    final season = switch (c.substring(3)) {
      '1' => 'Winter',
      '2' => 'Spring',
      '6' => 'Summer',
      '8' => 'Fall',
      _ => '',
    };
    if (season.isNotEmpty) return '$season $year';
  }
  return c;
}

const _months = {
  'JAN': 1, 'FEB': 2, 'MAR': 3, 'APR': 4, 'MAY': 5, 'JUN': 6,
  'JUL': 7, 'AUG': 8, 'SEP': 9, 'OCT': 10, 'NOV': 11, 'DEC': 12,
};

/// `23-JAN-23` or `24-JAN-2022`. Null for anything else.
DateTime? parseScheduleDate(String raw) {
  final parts = raw.trim().split('-');
  if (parts.length != 3) return null;
  final day = int.tryParse(parts[0]);
  final month = _months[parts[1].toUpperCase()];
  var year = int.tryParse(parts[2]);
  if (day == null || month == null || year == null) return null;
  if (year < 100) year += 2000;
  return DateTime(year, month, day);
}

/// `14:30` as minutes after midnight.
int? parseScheduleMinutes(String raw) {
  final parts = raw.trim().split(':');
  if (parts.length < 2) return null;
  final h = int.tryParse(parts[0].trim());
  final m = int.tryParse(parts[1].trim());
  if (h == null || m == null) return null;
  return h * 60 + m;
}

/// `14:30` -> `2:30 pm`.
String formatScheduleMinutes(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  final suffix = h >= 12 ? 'pm' : 'am';
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12:${m.toString().padLeft(2, '0')} $suffix';
}

/// A small, quote-aware CSV reader - enough for the Facilities export, which
/// quotes every field and doubles embedded quotes.
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        field.write(c);
      }
      continue;
    }
    switch (c) {
      case '"':
        quoted = true;
      case ',':
        row.add(field.toString());
        field.clear();
      case '\n':
        row.add(field.toString());
        field.clear();
        rows.add(row);
        row = <String>[];
      case '\r':
        break;
      default:
        field.write(c);
    }
  }
  if (field.isNotEmpty || row.isNotEmpty) {
    row.add(field.toString());
    rows.add(row);
  }
  return rows;
}

/// Every in-person class in the export, by room.
class ClassScheduleIndex {
  final Map<String, List<ScheduledClass>> _byRoom;

  /// The file it was read from.
  final String source;

  /// Terms in the file, newest last.
  final List<String> terms;

  /// Astra's bookings the CSV lacks, by room key (astra_schedule.dart).
  final Map<String, List<ScheduledClass>> _astra;

  ClassScheduleIndex._(this._byRoom, this.source, this.terms,
      [this._astra = const {}]);

  static final empty = ClassScheduleIndex._(const {}, '', const []);

  bool get isEmpty =>
      _byRoom.isEmpty && _astra.values.every((l) => l.isEmpty);

  int get roomCount => _byRoom.length;

  /// How many Astra bookings are merged in.
  int get astraCount => _astra.values.fold(0, (n, l) => n + l.length);

  /// The classes that meet in [room] (`BSS 103`, any spelling), Astra's
  /// bookings included.
  List<ScheduledClass> classesIn(String room) {
    final key = scheduleRoomKey(room);
    final csv = _byRoom[key] ?? const <ScheduledClass>[];
    final astra = _astra[key];
    return astra == null || astra.isEmpty ? csv : [...csv, ...astra];
  }

  /// Only the CSV's classes in [room].
  List<ScheduledClass> csvClassesIn(String room) =>
      _byRoom[scheduleRoomKey(room)] ?? const [];

  bool hasRoom(String room) {
    final key = scheduleRoomKey(room);
    return _byRoom.containsKey(key) || (_astra[key]?.isNotEmpty ?? false);
  }

  /// This schedule with [added]'s rooms' Astra bookings put in (replacing
  /// what those rooms had).
  ClassScheduleIndex withAstra(Map<String, List<ScheduledClass>> added) =>
      added.isEmpty
          ? this
          : ClassScheduleIndex._(_byRoom, source, terms, {..._astra, ...added});

  /// Read and parsed in a background isolate: the campus export is several
  /// MB, and parsing it on the UI thread froze the app for seconds.
  static Future<ClassScheduleIndex> load(String file) => Isolate.run(
      () => parse(File(file).readAsStringSync(), source: file));

  /// Reads the export. Online, TBA and unscheduled rows are dropped: they
  /// never occupy a room.
  static ClassScheduleIndex parse(String csv, {String source = ''}) {
    final rows = parseCsv(csv);
    if (rows.length <= 1) return ClassScheduleIndex._({}, source, const []);
    final header = [for (final h in rows.first) h.toLowerCase().trim()];
    int col(String name, [String? alt]) {
      final i = header.indexOf(name);
      return i != -1 || alt == null ? i : header.indexOf(alt);
    }

    final termI = col('term');
    final subjI = col('class_subject');
    final numI = col('class_number', 'catalog_number');
    final titleI = col('class_title');
    final startI = col('start_time1');
    final endI = col('end_time1');
    final daysI = col('days1');
    final bldgI = col('building');
    final roomI = col('room');
    final fromI = col('class_start_date');
    final toI = col('class_end_date');
    String at(List<String> r, int i) => i >= 0 && i < r.length ? r[i].trim() : '';

    final byRoom = <String, List<ScheduledClass>>{};
    final termCodes = <String>{};
    for (final r in rows.skip(1)) {
      final bldg = at(r, bldgI).toUpperCase();
      final room = at(r, roomI).toUpperCase();
      final days = at(r, daysI).toUpperCase();
      if (bldg.isEmpty || room.isEmpty || bldg == 'WWW' || room == 'ONLINE') {
        continue;
      }
      if (days.isEmpty || days == 'TBA') continue;
      final sm = parseScheduleMinutes(at(r, startI));
      final em = parseScheduleMinutes(at(r, endI));
      final from = parseScheduleDate(at(r, fromI));
      final to = parseScheduleDate(at(r, toI));
      if (sm == null || em == null || from == null || to == null) continue;
      if (em <= sm) continue;
      final code = at(r, termI);
      termCodes.add(code);
      final cls = ScheduledClass(
        term: formatCsuTerm(code),
        subject: at(r, subjI).replaceAll(' ', ''),
        number: at(r, numI).replaceAll(' ', ''),
        title: at(r, titleI),
        building: bldg,
        room: room,
        days: days,
        startMinutes: sm,
        endMinutes: em,
        startDate: from,
        endDate: to,
      );
      (byRoom[scheduleRoomKey('$bldg$room')] ??= []).add(cls);
    }
    final sortedCodes = termCodes.toList()..sort();
    return ClassScheduleIndex._(
      byRoom,
      source,
      [for (final c in sortedCodes) formatCsuTerm(c)],
    );
  }
}

/// One stretch of time a room is free.
class InstallGap {
  final DateTime day;
  final int startMinutes;
  final int endMinutes;

  /// True when nothing meets in the room all day.
  final bool wholeDay;

  const InstallGap({
    required this.day,
    required this.startMinutes,
    required this.endMinutes,
    this.wholeDay = false,
  });

  int get minutes => endMinutes - startMinutes;

  String get timeLabel => wholeDay
      ? 'All day'
      : '${formatScheduleMinutes(startMinutes)} - '
          '${formatScheduleMinutes(endMinutes)}';
}

/// One day in a room: the classes that meet in it and the free stretches.
class RoomDay {
  final DateTime day;

  /// Sorted by start time.
  final List<ScheduledClass> classes;

  /// The windows long enough to count, in time order.
  final List<InstallGap> gaps;

  const RoomDay(this.day, this.classes, this.gaps);

  bool get free => classes.isEmpty;
}

/// A room's days between [from] and [to] (inclusive), with the free
/// stretches inside the working day [dayStart]..[dayEnd] (minutes after
/// midnight) no shorter than [minMinutes].
///
/// A day with no classes at all is one whole-day window. [skipWeekends]
/// leaves Saturdays and Sundays out when they have no classes - most installs
/// are planned into weekdays, and a list with every weekend on it buries the
/// breaks between terms, which are the windows worth finding.
List<RoomDay> findRoomDays(
  List<ScheduledClass> classes, {
  required DateTime from,
  required DateTime to,
  int dayStart = 7 * 60,
  int dayEnd = 22 * 60,
  int minMinutes = 120,
  bool skipWeekends = true,
}) {
  final first = DateTime(from.year, from.month, from.day);
  final last = DateTime(to.year, to.month, to.day);

  // Bucket once by weekday, keeping only sections that run in the range, so
  // each day checks a handful of classes instead of every term's.
  final byWeekday = List.generate(7, (_) => <ScheduledClass>[]);
  for (final c in classes) {
    if (c.endDate.isBefore(first) || c.startDate.isAfter(last)) continue;
    for (var w = 0; w < 7; w++) {
      if (c.days.contains(const ['M', 'T', 'W', 'R', 'F', 'S', 'U'][w])) {
        byWeekday[w].add(c);
      }
    }
  }
  for (final list in byWeekday) {
    list.sort((a, b) => a.startMinutes.compareTo(b.startMinutes));
  }

  final out = <RoomDay>[];
  for (var day = first;
      !day.isAfter(last);
      day = DateTime(day.year, day.month, day.day + 1)) {
    final meeting = [
      for (final c in byWeekday[day.weekday - 1])
        if (!day.isBefore(c.startDate) && !day.isAfter(c.endDate)) c,
    ];
    if (meeting.isEmpty) {
      if (skipWeekends && day.weekday >= DateTime.saturday) continue;
      out.add(RoomDay(day, meeting, [
        InstallGap(
          day: day,
          startMinutes: dayStart,
          endMinutes: dayEnd,
          wholeDay: true,
        ),
      ]));
      continue;
    }
    final gaps = <InstallGap>[];
    var cursor = dayStart;
    for (final c in meeting) {
      final s = c.startMinutes.clamp(dayStart, dayEnd);
      final e = c.endMinutes.clamp(dayStart, dayEnd);
      if (s - cursor >= minMinutes) {
        gaps.add(InstallGap(day: day, startMinutes: cursor, endMinutes: s));
      }
      if (e > cursor) cursor = e;
    }
    if (dayEnd - cursor >= minMinutes) {
      gaps.add(InstallGap(day: day, startMinutes: cursor, endMinutes: dayEnd));
    }
    out.add(RoomDay(day, meeting, gaps));
  }
  return out;
}

/// Free days in a row from [findRoomDays]: each run's dates. With
/// [skipWeekends] a weekend neither counts nor breaks a run, even one with
/// a class in it.
List<List<DateTime>> freeDayRuns(List<RoomDay> days,
    {bool skipWeekends = true}) {
  final out = <List<DateTime>>[];
  var run = <DateTime>[];
  for (final d in days) {
    if (skipWeekends && d.day.weekday >= DateTime.saturday) continue;
    if (d.free) {
      run.add(d.day);
    } else if (run.isNotEmpty) {
      out.add(run);
      run = <DateTime>[];
    }
  }
  if (run.isNotEmpty) out.add(run);
  return out;
}

/// A stretch of free days worth planning into.
class FreeDayPick {
  /// Longest stretch, First full week, Soonest, Most rooms free together.
  final String title;

  /// The room, or '' for several rooms together.
  final String roomId;

  /// The days, in order.
  final List<DateTime> days;

  /// Why: "5 days free in a row".
  final String why;

  const FreeDayPick(this.title, this.roomId, this.days, this.why);

  DateTime get from => days.first;
  DateTime get to => days.last;
}

/// The stretches to suggest from [runsByRoom] (room id -> its
/// [freeDayRuns]): the longest, the first whole Monday to Friday, the
/// soonest, and, with several rooms, the [together] searched days in a row
/// when the most rooms are free each day. [searched] is every day looked
/// at, in order.
List<FreeDayPick> recommendFreeDays(
  Map<String, List<List<DateTime>>> runsByRoom, {
  required List<DateTime> searched,
  required DateTime today,
  int together = 5,
}) {
  final runs = [
    for (final e in runsByRoom.entries)
      for (final r in e.value) (room: e.key, days: r),
  ];
  if (runs.isEmpty) return const [];
  final out = <FreeDayPick>[];
  final seen = <String>{};
  void add(FreeDayPick p) {
    if (seen.add('${p.roomId}|${p.from}|${p.to}')) out.add(p);
  }

  String n(int d) => '$d day${d == 1 ? '' : 's'}';
  final longest = runs.reduce((a, b) => b.days.length > a.days.length ||
          (b.days.length == a.days.length &&
              b.days.first.isBefore(a.days.first))
      ? b
      : a);
  final soonest = runs.reduce((a, b) => b.days.first.isBefore(a.days.first) ||
          (b.days.first == a.days.first && b.days.length > a.days.length)
      ? b
      : a);
  add(FreeDayPick('Longest stretch', longest.room, longest.days,
      '${n(longest.days.length)} free in a row'));

  // A whole Monday to Friday with nothing booked.
  final byStart = [...runs]
    ..sort((a, b) => a.days.first.compareTo(b.days.first));
  FreeDayPick? week;
  for (final r in byStart) {
    final dates = r.days.toSet();
    for (final d in r.days) {
      if (d.weekday != DateTime.monday) continue;
      final five = [
        for (var i = 0; i < 5; i++) DateTime(d.year, d.month, d.day + i),
      ];
      if (five.every(dates.contains)) {
        week = FreeDayPick('First full week', r.room, five,
            'Monday to Friday, nothing booked');
        break;
      }
    }
    if (week != null) break;
  }
  if (week != null) add(week);

  add(FreeDayPick('Soonest', soonest.room, soonest.days,
      '${n(soonest.days.length)} free, starting '
      '${relativeDay(soonest.days.first, today)}'));

  final rooms = runsByRoom.length;
  if (rooms > 1 && searched.isNotEmpty) {
    final free = <DateTime, int>{};
    for (final r in runs) {
      for (final d in r.days) {
        free[d] = (free[d] ?? 0) + 1;
      }
    }
    final len = together.clamp(1, searched.length);
    (int, int, int)? best; // worst day, total, start
    for (var i = 0; i + len <= searched.length; i++) {
      var worst = 1 << 30, total = 0;
      for (var j = i; j < i + len; j++) {
        final c = free[searched[j]] ?? 0;
        if (c < worst) worst = c;
        total += c;
      }
      if (best == null ||
          worst > best.$1 ||
          (worst == best.$1 && total > best.$2)) {
        best = (worst, total, i);
      }
    }
    if (best != null && best.$1 > 0) {
      add(FreeDayPick(
        'Most rooms free together',
        '',
        searched.sublist(best.$3, best.$3 + len),
        best.$1 == rooms
            ? 'every room free each day'
            : 'at least ${best.$1} of $rooms rooms free each day',
      ));
    }
  }
  return out;
}

/// "today", "tomorrow", "in 5 days", "in 3 weeks".
String relativeDay(DateTime d, DateTime today) {
  // UTC, so a clock change between them does not lose a day.
  final days = DateTime.utc(d.year, d.month, d.day)
      .difference(DateTime.utc(today.year, today.month, today.day))
      .inDays;
  if (days < 0) return '${-days} day${days == -1 ? '' : 's'} ago';
  if (days == 0) return 'today';
  if (days == 1) return 'tomorrow';
  if (days < 14) return 'in $days days';
  return 'in ${(days / 7).round()} weeks';
}

/// Just the free stretches of [findRoomDays], in order.
List<InstallGap> findInstallGaps(
  List<ScheduledClass> classes, {
  required DateTime from,
  required DateTime to,
  int dayStart = 7 * 60,
  int dayEnd = 22 * 60,
  int minMinutes = 120,
  bool skipWeekends = true,
}) =>
    [
      for (final d in findRoomDays(
        classes,
        from: from,
        to: to,
        dayStart: dayStart,
        dayEnd: dayEnd,
        minMinutes: minMinutes,
        skipWeekends: skipWeekends,
      ))
        ...d.gaps,
    ];

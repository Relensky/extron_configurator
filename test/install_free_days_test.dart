import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/class_schedule.dart';
import 'package:extron_configurator/install_window_finder.dart';

/// The finder's Free days view: each room's free stretches as small week
/// calendars, and the stretches worth planning into recommended on top.
void main() {
  // BSS 103 meets MW from 25 Jan 2027; CLSA 100A only on Tue 9 Feb.
  const csv = '"TERM","COURSE_ID","CLASS_SUBJECT","CLASS_NUMBER",'
      '"CLASS_SECTION","ASSOCIATED_CLASS_NUMBER","CLASS_TITLE",'
      '"UNITS_COURSE_MAXIMUM","COMPONENT","CLASS_START_DATE","CLASS_END_DATE",'
      '"START_TIME1","END_TIME1","DAYS1","INSTRUCTOR1_EMPLID","ENROLLED_TOTAL",'
      '"ENROLLMENT_MAX","BUILDING","ROOM","COLLEGE_ID","COLLEGE",'
      '"DEPARTMENT_ID","DEPARTMENT_SDESC"\n'
      '"2272","1","SOCI"," 101","01","1","Intro Sociology","3.00","LEC",'
      '"25-JAN-27","21-MAY-27","09:00","10:15","MW","1","30","35","BSS","103",'
      '"31","BSS","1","SOCI"\n'
      '"2272","4","CHEM"," 999","01","1","Lab day","0.00","LAB","09-FEB-27",'
      '"09-FEB-27","07:30","16:30","T","1","1","1","CLSA","100A","1","X","1",'
      '"X"\n';

  DateTime day(int m, int d) => DateTime(2027, m, d);

  group('free day runs', () {
    final idx = ClassScheduleIndex.parse(csv);
    final days = findRoomDays(idx.classesIn('BSS 103'),
        from: day(1, 18), to: day(2, 5));

    test('weekdays in a row run together; a class day breaks them', () {
      final runs = freeDayRuns(days);
      expect(runs.first, [
        for (var d = 18; d <= 22; d++) day(1, d),
      ], reason: 'the week before term, Mon to Fri');
      // Then Tue 26 alone, and Thu 28 - Fri 29 (Mon 1 Feb has a class).
      expect(runs[1], [day(1, 26)]);
      expect(runs[2], [day(1, 28), day(1, 29)]);
    });

    test('a weekend does not break a run when weekends are skipped', () {
      final weekdays = findRoomDays(idx.classesIn('CLSA 100A'),
          from: day(1, 4), to: day(1, 15));
      final runs = freeDayRuns(weekdays);
      expect(runs.single.length, 10);
    });
  });

  group('recommendations', () {
    final today = day(1, 1);
    List<DateTime> range(DateTime a, DateTime b) => [
          for (var d = a;
              !d.isAfter(b);
              d = DateTime(d.year, d.month, d.day + 1))
            if (d.weekday < DateTime.saturday) d,
        ];

    test('longest, first full week, soonest, and rooms together', () {
      final searched = range(day(1, 4), day(2, 26));
      final picks = recommendFreeDays({
        'a': [
          [day(1, 5), day(1, 6)],
          range(day(1, 18), day(1, 29)),
        ],
        'b': [range(day(1, 25), day(2, 26))],
      }, searched: searched, today: today);
      final byTitle = {for (final p in picks) p.title: p};

      expect(byTitle['Longest stretch']!.roomId, 'b');
      expect(byTitle['First full week']!.roomId, 'a');
      expect(byTitle['First full week']!.days,
          [for (var d = 18; d <= 22; d++) day(1, d)]);
      expect(byTitle['Soonest']!.from, day(1, 5));
      expect(byTitle['Soonest']!.why, contains('in 4 days'));
      final together = byTitle['Most rooms free together']!;
      expect(together.roomId, '');
      expect(together.days, [for (var d = 25; d <= 29; d++) day(1, d)]);
      expect(together.why, 'every room free each day');
    });

    test('nothing free, nothing recommended', () {
      expect(
          recommendFreeDays({'a': []}, searched: [day(1, 4)], today: today),
          isEmpty);
    });

    test('relative days', () {
      expect(relativeDay(day(1, 1), today), 'today');
      expect(relativeDay(day(1, 2), today), 'tomorrow');
      expect(relativeDay(day(1, 10), today), 'in 9 days');
      // Across the spring clock change.
      expect(relativeDay(DateTime(2027, 3, 29), DateTime(2027, 3, 1)),
          'in 4 weeks');
    });
  });

  testWidgets('the Free days view: calendars, picks, and putting days on',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final p = AppStateProvider(autoLoadSettings: false)
      ..classSchedule = ClassScheduleIndex.parse(csv);
    p.newProject(name: 'Job');
    final bss = p.addProjectManualRoom(name: 'BSS 103');
    p.addProjectManualRoom(name: 'CLSA 100A');

    await tester.pumpWidget(
      ChangeNotifierProvider<AppStateProvider>.value(
        value: p,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showInstallWindowFinder(context, from: day(1, 18)),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('install_view_free_days')));
    await tester.pumpAndSettle();

    expect(find.text('Recommended'), findsOneWidget);
    for (final t in [
      'Longest stretch',
      'First full week',
      'Soonest',
      'Most rooms free together',
    ]) {
      expect(find.byKey(ValueKey('install_pick_$t')), findsOneWidget,
          reason: t);
    }
    expect(
        find.byKey(ValueKey('install_run_${bss.id}_2027-1-18')), findsOneWidget);

    // A free day goes on as a whole-day window, and comes off again.
    final tue = find.byKey(ValueKey('install_free_day_${bss.id}_2027-1-19'));
    await tester.tap(tue);
    await tester.pumpAndSettle();
    final w = p.project.installWindows.single;
    expect((w.roomId, w.day, w.wholeDay), (bss.id, day(1, 19), true));
    await tester.tap(tue);
    await tester.pumpAndSettle();
    expect(p.project.installWindows, isEmpty);

    // The first full week: all five days at once, then all off.
    final plan =
        find.byKey(const ValueKey('install_pick_plan_First full week'));
    await tester.tap(plan);
    await tester.pumpAndSettle();
    expect(p.project.installWindows.map((w) => w.day.day).toList()..sort(),
        [18, 19, 20, 21, 22]);
    expect(find.text('Take off the timeline'), findsOneWidget);
    await tester.tap(plan);
    await tester.pumpAndSettle();
    expect(p.project.installWindows, isEmpty);

    // Days not searched are drawn but cannot be put on.
    expect(find.byKey(ValueKey('install_free_day_${bss.id}_2027-1-23')),
        findsNothing);

    // The screenshot draws the same view, without the buttons.
    await tester.tap(find.byKey(const ValueKey('install_finder_screenshot')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Recommended'), findsNWidgets(2));
    expect(find.text('Put on the timeline'), findsNWidgets(4),
        reason: 'only the finder behind the picture has them');
  });
}

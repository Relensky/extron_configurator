import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:extron_configurator/deploy_schedule.dart';

void main() {
  const rooms = ['BSS108', 'BSS110', 'ARTS115', 'ARTS116', '1st floor'];

  test('rooms split together, per building and per room', () {
    expect(scheduleGroups(rooms, ScheduleBy.together),
        {'All 5 rooms': rooms});
    expect(scheduleGroups(['BSS108'], ScheduleBy.together), {
      'BSS108': ['BSS108'],
    });
    expect(scheduleGroups(rooms, ScheduleBy.building), {
      'BSS': ['BSS108', 'BSS110'],
      'ARTS': ['ARTS115', 'ARTS116'],
      // No building letters: on its own.
      '1st floor': ['1st floor'],
    });
    expect(scheduleGroups(rooms, ScheduleBy.room).keys, rooms);
    expect(scheduleWhen(DateTime(2026, 12, 5, 3)), 'Sat 12/5 3:00 AM');
  });

  testWidgets('a time per building, each starting at the current hour',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    List<ScheduledRun>? got;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => got = await showDialog<List<ScheduledRun>>(
              context: context,
              builder: (_) => ScheduleDialog(
                rooms: rooms.take(4).toList(),
                build: true,
                now: () => DateTime(2026, 12, 4, 16, 20),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // Together, at the current hour: 4:00 PM today, already passed.
    expect(find.text('4:00 PM'), findsOneWidget);
    expect(find.text('Fri 12/4'), findsOneWidget);
    expect(find.textContaining('already passed'), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('csdu_schedule_ok')))
            .onPressed,
        isNull);

    await tester.tap(find.byKey(const ValueKey('csdu_schedule_by_building')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('csdu_schedule_row_BSS')), findsOneWidget);
    expect(find.byKey(const ValueKey('csdu_schedule_row_ARTS')), findsOneWidget);
    expect(find.text('4:00 PM'), findsNWidgets(2));

    // BSS at 11:30 PM, ARTS at 10:00 PM, typed into the time pickers.
    Future<void> setTime(String g, String h, String m) async {
      await tester.tap(find.byKey(ValueKey('csdu_schedule_time_$g')));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), h);
      await tester.enterText(fields.at(1), m);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }

    await setTime('BSS', '11', '30');
    await setTime('ARTS', '10', '00');
    expect(find.text('11:30 PM'), findsOneWidget);
    expect(find.text('10:00 PM'), findsOneWidget);
    expect(find.textContaining('already passed'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('csdu_schedule_ok')));
    await tester.pumpAndSettle();
    expect(got!.map((r) => '${r.label} ${r.at} ${r.rooms.join(',')}'), [
      'BSS ${DateTime(2026, 12, 4, 23, 30)} BSS108,BSS110',
      'ARTS ${DateTime(2026, 12, 4, 22)} ARTS115,ARTS116',
    ]);
    expect(got!.every((r) => r.build), isTrue);
  });
}

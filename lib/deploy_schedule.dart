import 'package:material_ui/material_ui.dart';

import 'deploy_build.dart' show buildingOf;
import 'dialog_title.dart';

/// One scheduled deployment: [rooms] at [at], under [label] (the building,
/// the room, or "All N rooms"). [projects] are the builds to send when it
/// does not [build] first.
class ScheduledRun {
  final String label;
  final DateTime at;
  final List<String> rooms;
  final bool build;
  final Map<String, String> projects;
  const ScheduledRun(
    this.label,
    this.at,
    this.rooms, {
    this.build = true,
    this.projects = const {},
  });
}

/// How the picked rooms are split into scheduled runs.
enum ScheduleBy {
  together('All together'),
  building('Per building'),
  room('Per room');

  final String label;
  const ScheduleBy(this.label);
}

/// [rooms] in their runs for [by]: label -> rooms, in order.
Map<String, List<String>> scheduleGroups(List<String> rooms, ScheduleBy by) {
  switch (by) {
    case ScheduleBy.together:
      return {
        rooms.length == 1 ? rooms.single : 'All ${rooms.length} rooms': rooms,
      };
    case ScheduleBy.room:
      return {for (final r in rooms) r: [r]};
    case ScheduleBy.building:
      final out = <String, List<String>>{};
      for (final r in rooms) {
        final b = buildingOf(r);
        (out[b.isEmpty ? r : b] ??= []).add(r);
      }
      return out;
  }
}

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "Sat 12/6 3:00 AM".
String scheduleWhen(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '${_days[t.weekday - 1]} ${t.month}/${t.day} '
      '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// Picks a date and time for the [rooms] together, per building or per
/// room. Each starts at the current hour today. Pops the runs.
class ScheduleDialog extends StatefulWidget {
  final List<String> rooms;
  final bool build;

  /// The clock, for tests.
  final DateTime Function() now;

  const ScheduleDialog({
    super.key,
    required this.rooms,
    required this.build,
    this.now = DateTime.now,
  });

  @override
  State<ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<ScheduleDialog> {
  ScheduleBy _by = ScheduleBy.together;
  late DateTime _start;

  /// Times set so far, by run label; a label not set takes [_start].
  final Map<String, DateTime> _at = {};

  @override
  void initState() {
    super.initState();
    final n = widget.now();
    _start = DateTime(n.year, n.month, n.day, n.hour);
  }

  Future<void> _pickDay(String label) async {
    final at = _at[label] ?? _start;
    final n = widget.now();
    final day = await showDatePicker(
      context: context,
      helpText: '$label: deploy on',
      initialDate: at.isBefore(n) ? n : at,
      firstDate: DateTime(n.year, n.month, n.day),
      lastDate: n.add(const Duration(days: 60)),
    );
    if (day == null || !mounted) return;
    setState(() =>
        _at[label] = DateTime(day.year, day.month, day.day, at.hour, at.minute));
  }

  Future<void> _pickTime(String label) async {
    final at = _at[label] ?? _start;
    final time = await showTimePicker(
      context: context,
      helpText: '$label: deploy at',
      initialTime: TimeOfDay.fromDateTime(at),
    );
    if (time == null || !mounted) return;
    setState(() => _at[label] =
        DateTime(at.year, at.month, at.day, time.hour, time.minute));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final groups = scheduleGroups(widget.rooms, _by);
    final n = widget.now();
    final past = {
      for (final g in groups.keys)
        if (!(_at[g] ?? _start).isAfter(n)) g,
    };
    return AlertDialog(
      key: const ValueKey('csdu_schedule_dialog'),
      title: DialogTitle(Text(widget.build
          ? 'Schedule build and deploy'
          : 'Schedule deploy')),
      content: SizedBox(
        width: 620,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<ScheduleBy>(
              key: const ValueKey('csdu_schedule_by'),
              segments: [
                for (final b in ScheduleBy.values)
                  ButtonSegment(
                    value: b,
                    label: Text(b.label, key: ValueKey('csdu_schedule_by_${b.name}')),
                  ),
              ],
              selected: {_by},
              onSelectionChanged: (v) => setState(() => _by = v.first),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final MapEntry(key: g, value: rooms) in groups.entries)
                    ListTile(
                      key: ValueKey('csdu_schedule_row_$g'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(g),
                      subtitle: Text(
                        [
                          if (rooms.length > 1 || rooms.single != g)
                            rooms.join(', '),
                          if (past.contains(g)) 'That time has already passed',
                        ].join('\n'),
                        style: past.contains(g)
                            ? TextStyle(color: theme.colorScheme.error)
                            : null,
                      ),
                      trailing: Wrap(
                        spacing: 6,
                        children: [
                          OutlinedButton.icon(
                            key: ValueKey('csdu_schedule_date_$g'),
                            icon: const Icon(Icons.calendar_today, size: 16),
                            label: Text(scheduleWhen(_at[g] ?? _start)
                                .split(' ')
                                .take(2)
                                .join(' ')),
                            onPressed: () => _pickDay(g),
                          ),
                          OutlinedButton.icon(
                            key: ValueKey('csdu_schedule_time_$g'),
                            icon: const Icon(Icons.access_time, size: 16),
                            label: Text(scheduleWhen(_at[g] ?? _start)
                                .split(' ')
                                .skip(2)
                                .join(' ')),
                            onPressed: () => _pickTime(g),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          key: const ValueKey('csdu_schedule_ok'),
          onPressed: past.isNotEmpty
              ? null
              : () => Navigator.of(context).pop([
                    for (final MapEntry(key: g, value: rooms)
                        in groups.entries)
                      ScheduledRun(g, _at[g] ?? _start, rooms,
                          build: widget.build),
                  ]),
          child: const Text('Schedule'),
        ),
      ],
    );
  }
}

import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

import 'file_dialogs.dart';
import 'app_snack.dart';
import 'app_state.dart';
import 'building_project.dart' show compareRoomNames;
import 'class_schedule.dart';
import 'install_windows.dart';
import 'project_schedule.dart' show formatScheduleDate;
import 'report_pdf_preview.dart';
import 'report_tools.dart';
import 'screenshot_tools.dart';
import 'xlsx_writer.dart';

/// ============================================================================
///  FINDING INSTALL WINDOWS - the job's rooms against the class schedule
/// ============================================================================
///  Pick the job's rooms, a date range and how long a window has to be. The
///  Timeline view draws each day as a row, classes as blocks and the free
///  stretches between them (the same picture as the debugger's Room
///  Timeline); the List view lists the free stretches by day. Clicking a
///  window puts it on the project's timeline, and clicking it again takes it
///  off.
/// ============================================================================

/// A room on the job, as the class schedule knows it.
class InstallRoom {
  final String id;
  final String label;

  /// Building code and room number - `BSS 103` - the key into the schedule.
  final String code;

  const InstallRoom({required this.id, required this.label, required this.code});
}

/// Every room on the open job, drawn ones first then line items.
List<InstallRoom> projectInstallRooms(AppStateProvider provider) {
  final out = <InstallRoom>[];
  final estimate = provider.priceProject();
  for (final r in estimate.rooms) {
    final code = r.room.roomCode.isNotEmpty ? r.room.roomCode : r.ref.label;
    final title = r.room.title.trim();
    out.add(InstallRoom(
      id: r.ref.id,
      code: code,
      label: title.isEmpty || title == code ? code : '$code - $title',
    ));
  }
  for (final m in provider.project.manualRooms) {
    out.add(InstallRoom(id: m.id, code: m.name, label: m.name));
  }
  // Alphabetical, so a room is found by its name on a list of thirty.
  return out..sort((a, b) => compareRoomNames(a.label, b.label));
}

enum _FinderView { timeline, list, freeDays }

/// The view, kept for the session.
_FinderView _sessionView = _FinderView.timeline;

bool get _sessionTimeline => _sessionView == _FinderView.timeline;

/// Weeks shown under a free stretch before "+N more dates".
const int _kRunWeeksShown = 4;

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _dayLabel(DateTime d) =>
    '${_weekdays[d.weekday - 1]} ${formatScheduleDate(d)}';

/// `1 Feb` - the row labels, where the room header already gives the year.
String _shortDay(DateTime d) =>
    '${_weekdays[d.weekday - 1]} ${formatScheduleDate(d).replaceFirst(RegExp(r' \d{4}$'), '')}';

String _hm(int mins) {
  final h = mins ~/ 60, m = mins % 60;
  if (h == 0) return '${m}m';
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}

String _clock(int mins) {
  final h = mins ~/ 60;
  final h12 = h % 12 == 0 ? 12 : h % 12;
  return '$h12${h < 12 ? 'a' : 'p'}';
}

/// [from] starts the date range somewhere other than today.
Future<void> showInstallWindowFinder(BuildContext context,
    {DateTime? from}) async {
  final provider = context.read<AppStateProvider>();
  if (provider.classSchedule.isEmpty) {
    // A few seconds off the share: say so rather than look stuck.
    final nav = Navigator.of(context, rootNavigator: true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        key: ValueKey('class_schedule_loading'),
        content: Row(
          children: [
            SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 3)),
            SizedBox(width: 16),
            Flexible(child: Text('Reading the class schedule...')),
          ],
        ),
      ),
    );
    try {
      await provider.loadClassSchedule();
    } finally {
      nav.pop();
    }
  }
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => Dialog.fullscreen(child: _InstallWindowFinder(from: from)),
  );
}

class _InstallWindowFinder extends StatefulWidget {
  final DateTime? from;

  const _InstallWindowFinder({this.from});

  @override
  State<_InstallWindowFinder> createState() => _InstallWindowFinderState();
}

class _InstallWindowFinderState extends State<_InstallWindowFinder> {
  late DateTime _from;
  late DateTime _to;
  int _minMinutes = 120;
  int _dayStart = 7 * 60;
  int _dayEnd = 22 * 60;
  bool _weekends = false;
  bool _wholeDaysOnly = false;
  final Set<String> _selected = {};
  String _error = '';

  /// What the last Astra pull added, or why it did not.
  String _astra = '';
  bool _astraBusy = false;

  /// Each room's days, worked out once per set of choices rather than on
  /// every rebuild - adding a window rebuilds the whole finder.
  Object? _daysKey;
  final Map<String, List<RoomDay>> _days = {};

  @override
  void initState() {
    super.initState();
    final start = widget.from ?? DateTime.now();
    _from = DateTime(start.year, start.month, start.day);
    _to = _from.add(const Duration(days: 90));
    final provider = context.read<AppStateProvider>();
    // Every room the schedule knows about starts ticked.
    for (final r in projectInstallRooms(provider)) {
      if (provider.classSchedule.hasRoom(r.code)) _selected.add(r.id);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _pullAstra());
  }

  /// Merges Astra's bookings for the job's rooms over the dates shown.
  Future<void> _pullAstra() async {
    if (!mounted) return;
    final provider = context.read<AppStateProvider>();
    if (!provider.astraBookings.configured) {
      setState(() => _astra = 'Astra: this build isn\'t set up for it.');
      return;
    }
    setState(() => _astraBusy = true);
    final status = await provider.addAstraBookings(
        [for (final r in projectInstallRooms(provider)) r.code], _from, _to);
    if (!mounted) return;
    setState(() {
      _astraBusy = false;
      _astra = status;
      for (final r in projectInstallRooms(provider)) {
        if (provider.classSchedule.hasRoom(r.code)) _selected.add(r.id);
      }
    });
  }

  void _selectAll(List<InstallRoom> rooms, bool on) => setState(() {
    _selected.clear();
    if (on) _selected.addAll(rooms.map((r) => r.id));
  });

  /// The rooms as a drop-down checklist. It stays open while rooms are
  /// ticked, so picking six of thirty is six clicks rather than six menus.
  Widget _roomPicker(List<InstallRoom> rooms, ClassScheduleIndex schedule) {
    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          key: const ValueKey('install_rooms_menu_all'),
          closeOnActivate: false,
          leadingIcon: const Icon(Icons.done_all, size: 18),
          onPressed: () => _selectAll(rooms, true),
          child: const Text('Select all'),
        ),
        MenuItemButton(
          key: const ValueKey('install_rooms_menu_none'),
          closeOnActivate: false,
          leadingIcon: const Icon(Icons.remove_done, size: 18),
          onPressed: () => _selectAll(rooms, false),
          child: const Text('Deselect all'),
        ),
        const Divider(height: 1),
        for (final r in rooms)
          CheckboxMenuButton(
            key: ValueKey('install_room_${r.id}'),
            closeOnActivate: false,
            value: _selected.contains(r.id),
            onChanged: (v) => setState(
              () => v == true ? _selected.add(r.id) : _selected.remove(r.id),
            ),
            trailingIcon: schedule.hasRoom(r.code)
                ? null
                : Tooltip(
                    message: '${r.code} isn\'t in the class schedule, so it '
                        'shows as free every day.',
                    child: const Icon(Icons.help_outline, size: 16),
                  ),
            child: Text(r.label),
          ),
      ],
      builder: (context, controller, _) => OutlinedButton.icon(
        key: const ValueKey('install_rooms_menu'),
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Icons.meeting_room_outlined, size: 18),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Rooms: ${_selected.length} of ${rooms.length}'),
            const Icon(Icons.arrow_drop_down, size: 20),
          ],
        ),
      ),
    );
  }

  List<RoomDay> _roomDays(InstallRoom r, ClassScheduleIndex schedule) {
    final key =
        (schedule, _from, _to, _dayStart, _dayEnd, _minMinutes, _weekends);
    if (key != _daysKey) {
      _days.clear();
      _daysKey = key;
    }
    return _days[r.id] ??= findRoomDays(
      schedule.classesIn(r.code),
      from: _from,
      to: _to,
      dayStart: _dayStart,
      dayEnd: _dayEnd,
      minMinutes: _minMinutes,
      skipWeekends: !_weekends,
    );
  }

  /// The days on screen for [r]: all of them, or only the free ones.
  List<RoomDay> _shownDays(InstallRoom r, ClassScheduleIndex schedule) {
    final days = _roomDays(r, schedule);
    return _wholeDaysOnly ? days.where((d) => d.free).toList() : days;
  }

  Future<void> _pickDate(bool start) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: start ? _from : _to,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _from = picked;
        if (_to.isBefore(_from)) _to = _from;
      } else {
        _to = picked.isBefore(_from) ? _from : picked;
      }
    });
    await _pullAstra();
  }

  /// Any clock time for the day's start or end, to the minute.
  Future<int?> _pickClock(int initial) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial ~/ 60, minute: initial % 60),
    );
    return picked == null ? null : picked.hour * 60 + picked.minute;
  }

  /// Any length for "At least", in hours and minutes.
  Future<int?> _pickLength() async {
    var h = _minMinutes ~/ 60, m = _minMinutes % 60;
    return showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setInner) => AlertDialog(
          title: const Text('Window length'),
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButton<int>(
                key: const ValueKey('install_length_hours'),
                value: h,
                items: [
                  for (var i = 0; i <= 16; i++)
                    DropdownMenuItem(value: i, child: Text('$i h')),
                ],
                onChanged: (v) => setInner(() => h = v ?? h),
              ),
              const SizedBox(width: 16),
              DropdownButton<int>(
                key: const ValueKey('install_length_minutes'),
                value: m,
                items: [
                  for (var i = 0; i < 60; i += 5)
                    DropdownMenuItem(value: i, child: Text('$i m')),
                ],
                onChanged: (v) => setInner(() => m = v ?? m),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey('install_length_ok'),
              onPressed: h * 60 + m < 5
                  ? null
                  : () => Navigator.pop(ctx, h * 60 + m),
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _chooseFile(AppStateProvider provider) async {
    final picked = await pickFilesCompat(
      dialogTitle: 'Choose the class schedule export',
      type: FileType.custom,
      allowedExtensions: const ['csv'],
    );
    final file = picked?.files.single.path;
    if (file == null) return;
    await provider.updateSetting('classSchedulePath', file);
    final error = await provider.loadClassSchedule();
    if (!mounted) return;
    setState(() {
      _error = error;
      for (final r in projectInstallRooms(provider)) {
        if (provider.classSchedule.hasRoom(r.code)) _selected.add(r.id);
      }
    });
    await _pullAstra();
  }

  static String _slotKey(String roomId, DateTime d, int s, int e) =>
      '$roomId|${d.year}-${d.month}-${d.day}|$s|$e';

  void _toggle(AppStateProvider provider, InstallRoom r, InstallGap g,
      InstallWindow? existing) {
    if (existing != null) {
      provider.removeInstallWindow(existing.id);
    } else {
      provider.addInstallWindow(
        InstallWindow.create(
          roomId: r.id,
          roomLabel: r.label,
          day: g.day,
          startMinutes: g.startMinutes,
          endMinutes: g.endMinutes,
          wholeDay: g.wholeDay,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final theme = Theme.of(context);
    final schedule = provider.classSchedule;
    final rooms = projectInstallRooms(provider);

    // Picked windows by slot, so each gap is looked up once, not scanned for.
    final added = <String, InstallWindow>{
      for (final w in provider.project.installWindows)
        _slotKey(w.roomId, w.day, w.startMinutes, w.endMinutes): w,
    };
    InstallWindow? addedFor(InstallRoom r, InstallGap g) =>
        added[_slotKey(r.id, g.day, g.startMinutes, g.endMinutes)];

    Widget dropdown<T>(String label, T value, Map<T, String> options,
            Future<void> Function(T) onChanged) =>
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$label ', style: theme.textTheme.bodyMedium),
            DropdownButton<T>(
              value: value,
              items: [
                for (final e in options.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) {
                if (v != null) onChanged(v);
              },
            ),
          ],
        );

    // -1 opens a picker for a value off the list.
    const other = -1;
    Map<int, String> clockOptions(int current) => {
          for (var h = 5; h <= 23; h++) h * 60: formatScheduleMinutes(h * 60),
          if (current % 60 != 0 || current < 5 * 60 || current > 23 * 60)
            current: formatScheduleMinutes(current),
          other: 'Other time...',
        };
    final lengths = <int, String>{
      60: '1 hour',
      120: '2 hours',
      180: '3 hours',
      240: '4 hours',
      360: '6 hours',
    };
    if (!lengths.containsKey(_minMinutes)) {
      lengths[_minMinutes] = _hm(_minMinutes);
    }
    lengths[other] = 'Other length...';
    Future<void> setDayStart(int v) async {
      if (v == other) {
        final picked = await _pickClock(_dayStart);
        if (picked == null) return;
        v = picked;
      }
      if (!mounted) return;
      setState(() {
        _dayStart = v.clamp(0, 23 * 60);
        if (_dayEnd <= _dayStart) _dayEnd = _dayStart + 60;
      });
    }

    Future<void> setDayEnd(int v) async {
      if (v == other) {
        final picked = await _pickClock(_dayEnd);
        if (picked == null) return;
        v = picked;
      }
      if (!mounted) return;
      setState(() => _dayEnd = v <= _dayStart ? _dayStart + 60 : v);
    }

    Future<void> setLength(int v) async {
      if (v == other) {
        final picked = await _pickLength();
        if (picked == null) return;
        v = picked;
      }
      if (!mounted) return;
      setState(() => _minMinutes = v);
    }

    final items = _items(rooms, schedule);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Find maintenance windows'),
        leading: IconButton(
          key: const ValueKey('install_finder_close'),
          icon: const Icon(Icons.close),
          tooltip: 'Close',
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          IconButton(
            key: const ValueKey('install_finder_screenshot'),
            icon: const Icon(Icons.photo_camera_outlined),
            tooltip: 'Screenshot the whole timeline (copy or annotate & save)',
            onPressed: _selected.isEmpty
                ? null
                : () => _showCapture(rooms, addedFor),
          ),
          PopupMenuButton<String>(
            key: const ValueKey('install_finder_export'),
            tooltip: 'Export',
            enabled: _selected.isNotEmpty,
            icon: const Icon(Icons.ios_share),
            onSelected: (v) => _export(v, rooms, provider),
            itemBuilder: (_) => const [
              PopupMenuItem(
                key: ValueKey('install_export_pdf'),
                value: 'pdf',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.picture_as_pdf_outlined),
                  title: Text('PDF (preview, then save)'),
                ),
              ),
              PopupMenuItem(
                key: ValueKey('install_export_xlsx'),
                value: 'xlsx',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.grid_on),
                  title: Text('Save for Excel (.xlsx)'),
                ),
              ),
              PopupMenuItem(
                key: ValueKey('install_export_txt'),
                value: 'txt',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.description_outlined),
                  title: Text('Save as plain text (.txt)'),
                ),
              ),
              PopupMenuItem(
                key: ValueKey('install_export_copy'),
                value: 'copy',
                child: ListTile(
                  dense: true,
                  leading: Icon(Icons.content_copy),
                  title: Text('Copy to the clipboard'),
                ),
              ),
            ],
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<_FinderView>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                      visualDensity: VisualDensity.compact),
                  segments: const [
                    ButtonSegment(
                      value: _FinderView.timeline,
                      icon: Icon(Icons.view_timeline_outlined, size: 18),
                      label: Text('Timeline',
                          key: ValueKey('install_view_timeline')),
                    ),
                    ButtonSegment(
                      value: _FinderView.list,
                      icon: Icon(Icons.view_list_outlined, size: 18),
                      label:
                          Text('List', key: ValueKey('install_view_list')),
                    ),
                    ButtonSegment(
                      value: _FinderView.freeDays,
                      icon: Icon(Icons.calendar_month_outlined, size: 18),
                      label: Text('Free days',
                          key: ValueKey('install_view_free_days')),
                    ),
                  ],
                  selected: {_sessionView},
                  onSelectionChanged: (v) =>
                      setState(() => _sessionView = v.first),
                ),
                Text(
                  schedule.isEmpty
                      ? 'No class schedule loaded'
                      : 'Class schedule: ${schedule.roomCount} rooms, '
                          '${schedule.terms.isEmpty ? '' : '${schedule.terms.first} to ${schedule.terms.last}'}',
                  style: theme.textTheme.bodySmall,
                ),
                OutlinedButton.icon(
                  key: const ValueKey('install_finder_file'),
                  icon: const Icon(Icons.upload_file, size: 18),
                  label: const Text('Class schedule file...'),
                  onPressed: () => _chooseFile(provider),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.event, size: 18),
                  label: Text('From ${formatScheduleDate(_from)}'),
                  onPressed: () => _pickDate(true),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.event, size: 18),
                  label: Text('To ${formatScheduleDate(_to)}'),
                  onPressed: () => _pickDate(false),
                ),
                dropdown<int>('At least', _minMinutes, lengths, setLength),
                dropdown<int>(
                    'Day from', _dayStart, clockOptions(_dayStart), setDayStart),
                dropdown<int>('to', _dayEnd, clockOptions(_dayEnd), setDayEnd),
                FilterChip(
                  label: const Text('Whole free days only'),
                  selected: _wholeDaysOnly,
                  onSelected: (v) => setState(() => _wholeDaysOnly = v),
                ),
                FilterChip(
                  label: const Text('Include weekends'),
                  selected: _weekends,
                  onSelected: (v) => setState(() => _weekends = v),
                ),
              ],
            ),
          ),
          if (_error.isNotEmpty || schedule.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                _error.isNotEmpty
                    ? _error
                    : 'Choose the Facilities export '
                        '(FacilitiesLinkClassScheduleDaily.csv) to see when '
                        'each room is free.',
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          if (_astraBusy || _astra.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                _astraBusy ? 'Astra: pulling room bookings...' : _astra,
                key: const ValueKey('install_finder_astra'),
                style: theme.textTheme.bodySmall,
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _roomPicker(rooms, schedule),
                TextButton(
                  key: const ValueKey('install_rooms_all'),
                  onPressed: _selected.length == rooms.length
                      ? null
                      : () => _selectAll(rooms, true),
                  child: const Text('Select all'),
                ),
                TextButton(
                  key: const ValueKey('install_rooms_none'),
                  onPressed: _selected.isEmpty
                      ? null
                      : () => _selectAll(rooms, false),
                  child: const Text('Deselect all'),
                ),
              ],
            ),
          ),
          if (_sessionTimeline && rooms.isNotEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: _Legend(),
            ),
          const Divider(height: 16),
          Expanded(
            child: rooms.isEmpty
                ? const Center(child: Text('This project has no rooms yet.'))
                : LayoutBuilder(builder: (context, c) {
                    // The timeline needs room for its hours; below that it
                    // scrolls sideways rather than squeezing the blocks.
                    const minW = 760.0;
                    final width = math.max(c.maxWidth, minW);
                    final list = ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      itemCount: items.length,
                      itemBuilder: (context, i) => _buildItem(
                        items[i],
                        chartW: width - 32 - _labelW,
                        addedFor: addedFor,
                        provider: provider,
                      ),
                    );
                    if (!_sessionTimeline || c.maxWidth >= minW) return list;
                    return Scrollbar(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(width: width, child: list),
                      ),
                    );
                  }),
          ),
        ],
      ),
    );
  }

  /// The rows of the list, flattened across rooms so only what is on screen
  /// is built - three months of days for several rooms runs to hundreds.
  List<_Item> _items(List<InstallRoom> rooms, ClassScheduleIndex schedule) {
    if (_sessionView == _FinderView.freeDays) return _freeDayItems(rooms, schedule);
    final out = <_Item>[];
    for (final r in rooms) {
      if (!_selected.contains(r.id)) continue;
      final days = _shownDays(r, schedule);
      final windows = days.fold(0, (n, d) => n + d.gaps.length);
      final sections = {for (final d in days) ...d.classes}.length;
      out.add(_RoomHeader(r, sections, windows));

      if (!_sessionTimeline) {
        final withGaps = days.where((d) => d.gaps.isNotEmpty).toList();
        if (withGaps.isEmpty) {
          out.add(const _Note('No free windows that long in this range.'));
        }
        for (final d in withGaps) {
          out.add(_DayItem(r, d));
        }
        continue;
      }

      if (days.isEmpty) {
        out.add(const _Note('No days to show in this range.'));
        continue;
      }
      // Axis: the working day, widened to whole hours to fit any class
      // outside it.
      var from = _dayStart, to = _dayEnd;
      for (final d in days) {
        for (final c in d.classes) {
          from = math.min(from, c.startMinutes);
          to = math.max(to, c.endMinutes);
        }
      }
      final axis = _Axis((from ~/ 60) * 60, ((to + 59) ~/ 60) * 60);
      out.add(_AxisItem(axis));
      // Free days in a row - a break, the weeks between terms - share one
      // row rather than taking one each.
      for (var i = 0; i < days.length;) {
        if (!days[i].free) {
          out.add(_DayItem(r, days[i], axis));
          i++;
          continue;
        }
        var j = i;
        while (j < days.length && days[j].free) {
          j++;
        }
        out.add(j - i == 1
            ? _DayItem(r, days[i], axis)
            : _FreeRun(r, days.sublist(i, j)));
        i = j;
      }
    }
    return out;
  }

  /// Free days view: the recommendations, then each room's free stretches
  /// as small calendars.
  List<_Item> _freeDayItems(
      List<InstallRoom> rooms, ClassScheduleIndex schedule) {
    final shown = [for (final r in rooms) if (_selected.contains(r.id)) r];
    final runsByRoom = <String, List<List<DateTime>>>{
      for (final r in shown)
        r.id: freeDayRuns(_roomDays(r, schedule), skipWeekends: !_weekends),
    };
    final searched = <DateTime>[
      for (var d = _from;
          !d.isAfter(_to);
          d = DateTime(d.year, d.month, d.day + 1))
        if (_weekends || d.weekday < DateTime.saturday) d,
    ];
    final picks = recommendFreeDays(runsByRoom,
        searched: searched, today: DateTime.now());
    final out = <_Item>[if (picks.isNotEmpty) _PicksItem(picks)];
    for (final r in shown) {
      final runs = runsByRoom[r.id]!;
      final days = _roomDays(r, schedule);
      final sections = {for (final d in days) ...d.classes}.length;
      out.add(_RoomHeader(r, sections, runs.fold(0, (n, x) => n + x.length),
          freeDays: true));
      if (runs.isEmpty) {
        out.add(const _Note('No whole free days in this range.'));
      }
      for (final run in runs) {
        out.add(_RunCalendar(r, run));
      }
    }
    return out;
  }

  /// Free stretches opened past their first weeks.
  final Set<String> _openRuns = {};

  /// The day's whole-day window for [r], or null when [day] is not free.
  InstallGap? _wholeDayGap(InstallRoom r, DateTime day) {
    final schedule = context.read<AppStateProvider>().classSchedule;
    for (final d in _roomDays(r, schedule)) {
      if (d.day == day) return d.free && d.gaps.isNotEmpty ? d.gaps.first : null;
    }
    return null;
  }

  /// Puts every free day of [pick] on the project's timeline - or takes
  /// them all off when they are all there already.
  void _planPick(FreeDayPick pick, List<InstallRoom> rooms,
      InstallWindow? Function(InstallRoom, InstallGap) addedFor) {
    final provider = context.read<AppStateProvider>();
    final targets = pick.roomId.isEmpty
        ? [for (final r in rooms) if (_selected.contains(r.id)) r]
        : [for (final r in rooms) if (r.id == pick.roomId) r];
    final slots = <(InstallRoom, InstallGap)>[
      for (final r in targets)
        for (final d in pick.days)
          if (_wholeDayGap(r, d) case final g?) (r, g),
    ];
    final allIn = slots.every((s) => addedFor(s.$1, s.$2) != null);
    for (final (r, g) in slots) {
      final existing = addedFor(r, g);
      if (allIn) {
        provider.removeInstallWindow(existing!.id);
      } else if (existing == null) {
        _toggle(provider, r, g, null);
      }
    }
  }

  static const double _labelW = 124, _laneH = 26, _rowPad = 5, _axisH = 22;

  Widget _buildItem(
    _Item item, {
    required double chartW,
    required InstallWindow? Function(InstallRoom, InstallGap) addedFor,
    required AppStateProvider provider,
    bool picture = false,
  }) {
    final theme = Theme.of(context);
    switch (item) {
      case _RoomHeader(
          :final room,
          :final sections,
          :final windows,
          :final freeDays
        ):
        final what = freeDays ? 'free day' : 'window';
        return Padding(
          key: ValueKey('install_section_${room.id}'),
          padding: const EdgeInsets.only(top: 16, bottom: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(room.label, style: theme.textTheme.titleMedium),
              Text(
                '$sections class section${sections == 1 ? '' : 's'} meet '
                'here in this range · $windows $what'
                '${windows == 1 ? '' : 's'}'
                // The picture is read outside the app.
                '${picture ? '' : '. Click a $what to put it on the timeline'}.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        );
      case _PicksItem(:final picks):
        return _picksRow(picks, addedFor, provider, picture: picture);
      case _RunCalendar(:final room, :final days):
        return _runCalendar(room, days, addedFor, provider, picture: picture);
      case _Note(:final text):
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(text),
        );
      case _AxisItem(:final axis):
        return _axisRow(axis, chartW);
      case _DayItem(:final room, :final day, :final axis):
        return axis == null
            ? _listRow(room, day, addedFor, provider)
            : _timelineRow(room, day, axis, chartW, addedFor, provider);
      case _FreeRun(:final room, :final days):
        return _freeRunRow(room, days, addedFor, provider);
    }
  }

  // --- screenshot and export ------------------------------------------------

  String get _rangeLabel =>
      '${formatScheduleDate(_from)} to ${formatScheduleDate(_to)}';

  String _reportTitle(AppStateProvider provider) {
    final job = provider.project.name.trim();
    return 'Maintenance windows${job.isEmpty ? '' : ' - $job'} - $_rangeLabel';
  }

  String _fileStem(AppStateProvider provider) {
    final job = provider.project.name.trim();
    return '${job.isEmpty ? 'project' : job}_install_windows_'
            '${_from.toIso8601String().split('T').first}'
        .replaceAll(RegExp(r'[^\w\-]+'), '_');
  }

  /// The picked windows first, then one section per room with every class
  /// and free window in time order.
  List<ReportSection> _reportSections(
      List<InstallRoom> rooms, AppStateProvider provider) {
    final schedule = provider.classSchedule;
    final picked = <String>{
      for (final w in provider.project.installWindows)
        _slotKey(w.roomId, w.day, w.startMinutes, w.endMinutes),
    };
    String day(DateTime d) => _weekdays[d.weekday - 1];
    final shown = [for (final r in rooms) if (_selected.contains(r.id)) r];
    final planned = [
      for (final w in provider.project.installWindows)
        if (shown.any((r) => r.id == w.roomId)) w,
    ]..sort((a, b) => a.start.compareTo(b.start));

    List<List<String>> roomRows(InstallRoom r) {
      final rows = <List<String>>[];
      for (final d in _shownDays(r, schedule)) {
        final date = formatScheduleDate(d.day);
        final events = <(int, List<String>)>[
          for (final c in d.classes)
            (
              c.startMinutes,
              [
                date,
                day(d.day),
                'Class',
                formatScheduleMinutes(c.startMinutes),
                formatScheduleMinutes(c.endMinutes),
                _hm(c.endMinutes - c.startMinutes),
                c.courseLabel,
                c.title,
                c.term,
              ],
            ),
          for (final g in d.gaps)
            (
              g.startMinutes,
              [
                date,
                day(d.day),
                picked.contains(
                        _slotKey(r.id, g.day, g.startMinutes, g.endMinutes))
                    ? 'Planned maintenance window'
                    : g.wholeDay
                        ? 'Free all day'
                        : 'Free',
                formatScheduleMinutes(g.startMinutes),
                formatScheduleMinutes(g.endMinutes),
                _hm(g.minutes),
                '',
                '',
                '',
              ],
            ),
        ]..sort((a, b) => a.$1.compareTo(b.$1));
        rows.addAll([for (final e in events) e.$2]);
      }
      return rows;
    }

    return [
      if (planned.isNotEmpty)
        (
          title: 'Planned maintenance windows',
          header: const ['Room', 'Date', 'Day', 'Start', 'End', 'Length'],
          rows: [
            for (final w in planned)
              [
                w.roomLabel,
                formatScheduleDate(w.day),
                day(w.day),
                w.wholeDay ? 'All day' : formatScheduleMinutes(w.startMinutes),
                w.wholeDay ? '' : formatScheduleMinutes(w.endMinutes),
                _hm(w.endMinutes - w.startMinutes),
              ],
          ],
        ),
      for (final r in shown)
        (
          title: r.label,
          header: const [
            'Date', 'Day', 'Type', 'Start', 'End', 'Length', 'Class', //
            'Title', 'Term',
          ],
          rows: roomRows(r),
        ),
    ];
  }

  Future<void> _export(
      String what, List<InstallRoom> rooms, AppStateProvider provider) async {
    final messenger = ScaffoldMessenger.of(context);
    final theme = Theme.of(context);
    final title = _reportTitle(provider);
    final sections = _reportSections(rooms, provider);
    if (what == 'pdf') {
      await previewReportPdf(
        context,
        title: title,
        sections: sections,
        fileName: _fileStem(provider),
        what: 'Maintenance windows',
      );
      return;
    }
    if (what == 'copy') {
      await Clipboard.setData(
          ClipboardData(text: renderTextReport(title, sections)));
      messenger.showSnackBar(const SnackBar(
          content: Text('Maintenance windows copied to the clipboard.')));
      return;
    }
    final ext = what == 'xlsx' ? 'xlsx' : 'txt';
    String? file = await saveFileCompat(
      dialogTitle: 'Save maintenance windows',
      fileName: '${_fileStem(provider)}.$ext',
      type: FileType.custom,
      allowedExtensions: [ext],
    );
    if (file == null) return;
    if (!file.toLowerCase().endsWith('.$ext')) file += '.$ext';
    try {
      if (ext == 'xlsx') {
        await File(file).writeAsBytes(buildXlsx([
          buildStackedReportSheet(
            sheetName: 'Maintenance windows',
            title: title,
            sections: sections,
          ),
        ]));
      } else {
        await File(file).writeAsString(renderTextReport(title, sections));
      }
      showSavedSnackBar(
        messenger: messenger,
        theme: theme,
        provider: provider,
        message: 'Maintenance windows saved as ${path.basename(file)}',
        savedPath: file,
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        content: Text('Couldn\'t save the maintenance windows: $e'),
        backgroundColor: snackErrorFillOn(messenger),
      ));
    }
  }

  /// The whole timeline - every room and day, unscrolled - in a preview
  /// with Copy Image and Annotate & Save, like the app's other pictures.
  Future<void> _showCapture(List<InstallRoom> rooms,
      InstallWindow? Function(InstallRoom, InstallGap) addedFor) async {
    final provider = context.read<AppStateProvider>();
    final items = _items(rooms, provider.classSchedule);
    final boundaryKey = GlobalKey();
    const width = 1400.0;
    // A long range makes a tall picture: keep it inside what a GPU texture
    // can hold.
    final ratio = (16000 / (items.length * 46 + 200)).clamp(0.75, 2.0);
    final fileName = '${_fileStem(provider)}.png';
    final title = _reportTitle(provider);
    final subtitle = '$_rangeLabel · ${_selected.length} room'
        '${_selected.length == 1 ? '' : 's'} · generated ${reportTimestamp()}';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final isDark = theme.brightness == Brightness.dark;
        Future<void> copy() async {
          final bytes = await captureBoundary(boundaryKey, pixelRatio: ratio);
          if (!dialogContext.mounted) return;
          await copyPictureToClipboard(dialogContext, bytes,
              what: 'The timeline');
        }

        void annotate() => captureAndAnnotate(dialogContext, boundaryKey,
            defaultFileName: fileName, pixelRatio: ratio);

        return Dialog(
          insetPadding: const EdgeInsets.all(24),
          child: Column(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: isDark ? Colors.black26 : Colors.grey[200],
              // Narrow windows get icon-only buttons so they still fit.
              child: LayoutBuilder(builder: (context, c) {
                final compact = c.maxWidth < 700;
                return Row(children: [
                  const Icon(Icons.photo_camera_outlined, size: 18),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Timeline screenshot',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  if (compact) ...[
                    IconButton(
                        icon: const Icon(Icons.copy),
                        tooltip: 'Copy Image',
                        onPressed: copy),
                    IconButton(
                        icon: const Icon(Icons.draw),
                        tooltip: 'Annotate & Save PNG',
                        onPressed: annotate),
                  ] else ...[
                    OutlinedButton.icon(
                      key: const ValueKey('install_capture_copy'),
                      onPressed: copy,
                      icon: const Icon(Icons.copy, size: 16),
                      label: const Text('Copy Image'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      key: const ValueKey('install_capture_annotate'),
                      onPressed: annotate,
                      icon: const Icon(Icons.draw, size: 16),
                      label: const Text('Annotate & Save PNG'),
                    ),
                  ],
                  IconButton(
                    key: const ValueKey('install_capture_close'),
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(dialogContext).pop(),
                  ),
                ]);
              }),
            ),
            Expanded(
              child: ZoomablePicturePreview(
                keyPrefix: 'install_capture',
                backdrop: isDark ? Colors.black45 : Colors.grey[350],
                child: RepaintBoundary(
                  key: boundaryKey,
                  // A picture: its windows are not buttons.
                  child: IgnorePointer(
                    child: Container(
                      width: width + 40,
                      color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(title,
                              style: theme.textTheme.titleLarge
                                  ?.copyWith(fontWeight: FontWeight.bold)),
                          Text(subtitle, style: theme.textTheme.bodySmall),
                          const SizedBox(height: 8),
                          if (_sessionTimeline) const _Legend(picture: true),
                          for (final item in items)
                            _buildItem(
                              item,
                              chartW: width - _labelW,
                              addedFor: addedFor,
                              provider: provider,
                              picture: true,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ]),
        );
      },
    );
  }

  // --- list view -------------------------------------------------------------

  Widget _listRow(
    InstallRoom r,
    RoomDay d,
    InstallWindow? Function(InstallRoom, InstallGap) addedFor,
    AppStateProvider provider,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(width: 150, child: Text(_dayLabel(d.day))),
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final g in d.gaps)
                  _gapChip(r, g, g.timeLabel, addedFor(r, g), provider),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _gapChip(InstallRoom r, InstallGap g, String label,
      InstallWindow? existing, AppStateProvider provider) {
    return FilterChip(
      key: ValueKey(
        'install_gap_${r.id}_${g.day.toIso8601String()}_${g.startMinutes}',
      ),
      label: Text(label),
      selected: existing != null,
      showCheckmark: true,
      tooltip: existing != null
          ? 'On the timeline. Click to take it off'
          : 'Add this window to the timeline',
      onSelected: (_) => _toggle(provider, r, g, existing),
    );
  }

  // --- timeline view ---------------------------------------------------------

  Widget _axisRow(_Axis a, double chartW) {
    final muted = Theme.of(context).textTheme.bodySmall?.color;
    final px = chartW / (a.to - a.from);
    return SizedBox(
      height: _axisH,
      child: Stack(children: [
        for (var m = a.from; m <= a.to; m += 60)
          Positioned(
            left: _labelW + (m - a.from) * px - 14,
            top: 4,
            width: 28,
            child: Text(_clock(m),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: muted)),
          ),
      ]),
    );
  }

  Widget _timelineRow(
    InstallRoom r,
    RoomDay d,
    _Axis a,
    double chartW,
    InstallWindow? Function(InstallRoom, InstallGap) addedFor,
    AppStateProvider provider,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final grid = isDark ? Colors.white12 : Colors.black12;
    final muted = theme.textTheme.bodySmall?.color;
    final px = chartW / (a.to - a.from);
    double x(int m) => _labelW + (m - a.from) * px;

    // Overlapping sections (a half-term one sharing a slot, a cross-listed
    // course) stack in lanes rather than drawing over each other.
    final lanes = <int>[];
    final laneOf = <int>[];
    for (final c in d.classes) {
      var lane = lanes.indexWhere((end) => end <= c.startMinutes);
      if (lane == -1) {
        lane = lanes.length;
        lanes.add(c.endMinutes);
      } else {
        lanes[lane] = c.endMinutes;
      }
      laneOf.add(lane);
    }
    final h = math.max(40.0, math.max(1, lanes.length) * _laneH + _rowPad * 2);
    final classMins =
        d.classes.fold(0, (n, c) => n + c.endMinutes - c.startMinutes);
    final today = DateUtils.isSameDay(d.day, DateTime.now());
    final off = isDark ? Colors.white.withValues(alpha: 0.04) : Colors.black.withValues(alpha: 0.04);

    return Container(
      height: h,
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: grid))),
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: _labelW,
          child: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_shortDay(d.day),
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: today ? theme.colorScheme.error : null)),
                  Text(
                    d.free
                        ? 'free all day'
                        : '${d.classes.length} class'
                            '${d.classes.length == 1 ? '' : 'es'} · ${_hm(classMins)}',
                    style: TextStyle(fontSize: 10, color: muted),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Outside the working day: shaded, never a window.
        if (a.from < _dayStart)
          Positioned(
            left: x(a.from),
            width: (_dayStart - a.from) * px,
            top: 0,
            bottom: 0,
            child: ColoredBox(color: off),
          ),
        if (a.to > _dayEnd)
          Positioned(
            left: x(_dayEnd),
            width: (a.to - _dayEnd) * px,
            top: 0,
            bottom: 0,
            child: ColoredBox(color: off),
          ),
        for (var m = a.from; m <= a.to; m += 60)
          Positioned(
            left: x(m),
            top: 0,
            bottom: 0,
            child: Container(width: 1, color: grid),
          ),
        for (final g in d.gaps)
          Positioned(
            key: ValueKey(
              'install_gap_${r.id}_${g.day.toIso8601String()}_${g.startMinutes}',
            ),
            left: x(g.startMinutes) + 1,
            width: math.max(2.0, (g.endMinutes - g.startMinutes) * px - 2),
            top: _rowPad,
            bottom: _rowPad,
            child: _GapBlock(
              gap: g,
              added: addedFor(r, g) != null,
              wide: (g.endMinutes - g.startMinutes) * px,
              onTap: () => _toggle(provider, r, g, addedFor(r, g)),
            ),
          ),
        for (final (i, c) in d.classes.indexed)
          Positioned(
            left: x(c.startMinutes) + 1,
            width: math.max(2.0, (c.endMinutes - c.startMinutes) * px - 2),
            top: _rowPad + laneOf[i] * _laneH + 2,
            height: _laneH - 4,
            child: _ClassBlock(cls: c),
          ),
        if (today)
          Builder(builder: (context) {
            final now = DateTime.now();
            final m = now.hour * 60 + now.minute;
            if (m < a.from || m > a.to) return const SizedBox.shrink();
            return Positioned(
              left: x(m),
              top: 0,
              bottom: 0,
              child: Container(width: 2, color: theme.colorScheme.error),
            );
          }),
      ]),
    );
  }

  /// Several free days in a row: one row, a toggle for each day.
  Widget _freeRunRow(
    InstallRoom r,
    List<RoomDay> days,
    InstallWindow? Function(InstallRoom, InstallGap) addedFor,
    AppStateProvider provider,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final grid = isDark ? Colors.white12 : Colors.black12;
    final ink = _freeInk(isDark);
    return Container(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: grid))),
      padding: const EdgeInsets.symmetric(vertical: _rowPad),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: _labelW,
            child: Padding(
              padding: const EdgeInsets.only(right: 6, top: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${_shortDay(days.first.day)} -',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(_shortDay(days.last.day),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('${days.length} free days',
                      style: TextStyle(
                          fontSize: 10,
                          color: theme.textTheme.bodySmall?.color)),
                ],
              ),
            ),
          ),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: _freeFill(isDark),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: ink.withValues(alpha: 0.45)),
              ),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final d in days)
                    for (final g in d.gaps)
                      _gapChip(r, g, _shortDay(d.day), addedFor(r, g),
                          provider),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _span(DateTime from, DateTime to) => from == to
      ? _dayLabel(from)
      : '${_dayLabel(from)} - ${_dayLabel(to)}';

  /// The recommended stretches as cards; each puts its days on the timeline.
  Widget _picksRow(
    List<FreeDayPick> picks,
    InstallWindow? Function(InstallRoom, InstallGap) addedFor,
    AppStateProvider provider, {
    bool picture = false,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final green = _freeInk(theme.brightness == Brightness.dark);
    final rooms = projectInstallRooms(provider);
    final labels = {for (final r in rooms) r.id: r.label};
    IconData icon(String title) => switch (title) {
          'Longest stretch' => Icons.star_rounded,
          'First full week' => Icons.view_week,
          'Soonest' => Icons.bolt,
          _ => Icons.groups,
        };
    bool planned(FreeDayPick p) {
      final targets = p.roomId.isEmpty
          ? [for (final r in rooms) if (_selected.contains(r.id)) r]
          : [for (final r in rooms) if (r.id == p.roomId) r];
      var any = false;
      for (final r in targets) {
        for (final d in p.days) {
          final g = _wholeDayGap(r, d);
          if (g == null) continue;
          any = true;
          if (addedFor(r, g) == null) return false;
        }
      }
      return any;
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.recommend_outlined, size: 18, color: scheme.primary),
            const SizedBox(width: 6),
            Text('Recommended',
                style: TextStyle(
                    fontWeight: FontWeight.bold, color: scheme.primary)),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final p in picks)
              Container(
                key: ValueKey('install_pick_${p.title}'),
                width: 260,
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
                decoration: BoxDecoration(
                  color: green.withValues(alpha: 0.07),
                  border: Border.all(color: green.withValues(alpha: 0.5)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon(p.title), size: 20, color: green),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.title,
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: green)),
                          Text(_span(p.from, p.to),
                              style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.bold)),
                          Text(
                            '${p.roomId.isEmpty ? 'All ${_selected.length} rooms' : labels[p.roomId] ?? p.roomId}'
                            ' · ${p.why}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 11.5,
                                color: scheme.onSurfaceVariant),
                          ),
                          if (!picture)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                key: ValueKey('install_pick_plan_${p.title}'),
                                style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    minimumSize: const Size(0, 28)),
                                icon: Icon(
                                    planned(p)
                                        ? Icons.event_busy
                                        : Icons.event_available,
                                    size: 16),
                                label: Text(planned(p)
                                    ? 'Take off the timeline'
                                    : 'Put on the timeline'),
                                onPressed: () =>
                                    _planPick(p, rooms, addedFor),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ]),
        ],
      ),
    );
  }

  /// [days] of [r] as its weeks, Monday to Sunday: the free days green
  /// (each puts that day on the timeline), the days not searched grey.
  Widget _runCalendar(
    InstallRoom r,
    List<DateTime> days,
    InstallWindow? Function(InstallRoom, InstallGap) addedFor,
    AppStateProvider provider, {
    bool picture = false,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final green = _freeInk(isDark);
    final muted = theme.colorScheme.onSurfaceVariant;
    final grid = isDark ? Colors.white12 : Colors.black12;
    final from = days.first, to = days.last;
    final free = days.toSet();
    final runKey = '${r.id}|$from';
    final open = _openRuns.contains(runKey);
    final first = DateTime(from.year, from.month, from.day - (from.weekday - 1));
    final weeks = <DateTime>[
      for (var m = first;
          !m.isAfter(to);
          m = DateTime(m.year, m.month, m.day + 7))
        m,
    ];
    final shownWeeks = open ? weeks : weeks.take(_kRunWeeksShown).toList();
    final hidden = weeks.length > shownWeeks.length
        ? free.where((d) => !d.isBefore(weeks[shownWeeks.length])).length
        : 0;
    final span = DateTime.utc(to.year, to.month, to.day)
            .difference(DateTime.utc(from.year, from.month, from.day))
            .inDays +
        1;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    const cellW = 50.0, cellH = 34.0;
    bool searched(DateTime d) => _weekends || d.weekday < DateTime.saturday;

    Widget cell(DateTime d) {
      final gap = free.contains(d) ? _wholeDayGap(r, d) : null;
      final isFree = gap != null;
      final added = isFree ? addedFor(r, gap) : null;
      final inRun = !d.isBefore(from) && !d.isAfter(to);
      final firstOfMonth = d.day == 1 || d == first;
      final ink = added != null
          ? (isDark ? Colors.black : Colors.white)
          : isFree
              ? green
              : muted.withValues(alpha: inRun ? 0.9 : 0.45);
      final box = Container(
        width: cellW - 4,
        height: cellH - 4,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: added != null
              ? green
              : isFree
                  ? green.withValues(alpha: 0.13)
                  : inRun && !searched(d)
                      ? muted.withValues(alpha: 0.08)
                      : null,
          border: Border.all(
              color: d == today
                  ? theme.colorScheme.primary
                  : isFree
                      ? green.withValues(alpha: 0.55)
                      : muted.withValues(alpha: inRun ? 0.25 : 0.1),
              width: d == today ? 1.5 : 1),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (firstOfMonth)
            Text(_kMonthShort[d.month - 1],
                style: TextStyle(fontSize: 9, height: 1, color: ink)),
          Text('${d.day}',
              style: TextStyle(
                  fontSize: 13,
                  height: 1.1,
                  fontWeight: isFree ? FontWeight.bold : null,
                  color: ink)),
        ]),
      );
      Widget child = box;
      if (!picture) {
        child = isFree
            ? Tooltip(
                message: added != null
                    ? '${_dayLabel(d)}: on the timeline. Click to take it off'
                    : '${_dayLabel(d)}: free all day. Click to put it on '
                        'the timeline',
                child: InkWell(
                  key: ValueKey('install_free_day_${r.id}_'
                      '${d.year}-${d.month}-${d.day}'),
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _toggle(provider, r, gap, added),
                  child: box,
                ),
              )
            : Tooltip(
                message: inRun && !searched(d)
                    ? '${_dayLabel(d)}: not searched'
                    : _dayLabel(d),
                child: box,
              );
      }
      return SizedBox(
          width: cellW, height: cellH, child: Center(child: child));
    }

    return Container(
      key: ValueKey('install_run_${r.id}_${from.year}-${from.month}-${from.day}'),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: grid))),
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('${_span(from, to)}, ${to.year}',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600)),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                    color: green.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10)),
                child: Text(
                    '${days.length} day${days.length == 1 ? '' : 's'} free'
                    '${span != days.length ? ' · $span calendar days' : ''}',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: green)),
              ),
              Text('starts ${relativeDay(from, today)}',
                  style: TextStyle(fontSize: 12, color: muted)),
            ],
          ),
          const SizedBox(height: 6),
          Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < 7; i++)
              SizedBox(
                width: cellW,
                child: Text(_weekdays[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: _weekends || i < 5
                            ? muted
                            : muted.withValues(alpha: 0.5))),
              ),
          ]),
          for (final m in shownWeeks)
            Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < 7; i++)
                cell(DateTime(m.year, m.month, m.day + i)),
            ]),
          if (weeks.length > _kRunWeeksShown)
            picture
                ? Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('+$hidden more dates',
                        style: TextStyle(fontSize: 12, color: muted)),
                  )
                : TextButton(
                    key: ValueKey('install_run_more_$runKey'),
                    style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 26)),
                    onPressed: () => setState(() =>
                        open ? _openRuns.remove(runKey) : _openRuns.add(runKey)),
                    child: Text(open ? 'Fewer dates' : '+$hidden more dates'),
                  ),
        ],
      ),
    );
  }
}

const _kMonthShort = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

Color _freeInk(bool isDark) => isDark ? Colors.greenAccent : Colors.green[800]!;

Color _freeFill(bool isDark) => isDark
    ? Colors.greenAccent.withValues(alpha: 0.12)
    : Colors.green.withValues(alpha: 0.10);

const List<MaterialColor> _palette = [
  Colors.blue,
  Colors.purple,
  Colors.teal,
  Colors.orange,
  Colors.indigo,
  Colors.pink,
  Colors.cyan,
  Colors.brown,
];

/// A subject keeps its color from row to row, so a course reads down the
/// weeks.
Color _subjectColor(String subject, bool isDark) {
  final c = _palette[subject.hashCode.abs() % _palette.length];
  return isDark ? c.shade300 : c.shade600;
}

class _Axis {
  final int from;
  final int to;
  const _Axis(this.from, this.to);
}

sealed class _Item {
  const _Item();
}

class _RoomHeader extends _Item {
  final InstallRoom room;
  final int sections;

  /// Windows, or whole free days when [freeDays].
  final int windows;
  final bool freeDays;
  const _RoomHeader(this.room, this.sections, this.windows,
      {this.freeDays = false});
}

class _PicksItem extends _Item {
  final List<FreeDayPick> picks;
  const _PicksItem(this.picks);
}

/// A stretch of free days in a room, drawn as its weeks.
class _RunCalendar extends _Item {
  final InstallRoom room;
  final List<DateTime> days;
  const _RunCalendar(this.room, this.days);
}

class _Note extends _Item {
  final String text;
  const _Note(this.text);
}

class _AxisItem extends _Item {
  final _Axis axis;
  const _AxisItem(this.axis);
}

/// A day: a list row when [axis] is null, a timeline row otherwise.
class _DayItem extends _Item {
  final InstallRoom room;
  final RoomDay day;
  final _Axis? axis;
  const _DayItem(this.room, this.day, [this.axis]);
}

class _FreeRun extends _Item {
  final InstallRoom room;
  final List<RoomDay> days;
  const _FreeRun(this.room, this.days);
}

/// A class meeting in the room.
class _ClassBlock extends StatelessWidget {
  final ScheduledClass cls;

  const _ClassBlock({required this.cls});

  @override
  Widget build(BuildContext context) {
    final color = _subjectColor(
        cls.subject, Theme.of(context).brightness == Brightness.dark);
    final fg = ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black87;
    return Tooltip(
      message: '${cls.label}'
          '${cls.title.isEmpty || cls.title == cls.label ? '' : ' - ${cls.title}'}\n'
          '${formatScheduleMinutes(cls.startMinutes)} - '
          '${formatScheduleMinutes(cls.endMinutes)} · ${cls.days} · ${cls.term}',
      child: Container(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(4),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        alignment: Alignment.centerLeft,
        child: Text(
          cls.label,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.clip,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
        ),
      ),
    );
  }
}

/// A free stretch: green while open, the theme's primary once it is on the
/// project's timeline.
class _GapBlock extends StatelessWidget {
  final InstallGap gap;
  final bool added;

  /// Its width in pixels, to decide whether a label fits.
  final double wide;
  final VoidCallback onTap;

  const _GapBlock({
    required this.gap,
    required this.added,
    required this.wide,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = added ? scheme.onPrimary : _freeInk(isDark);
    final label = gap.wholeDay ? 'All day' : _hm(gap.minutes);
    return Tooltip(
      message: '${gap.timeLabel} (${_hm(gap.minutes)})\n'
          '${added ? 'On the timeline. Click to take it off' : 'Click to add it to the timeline'}',
      child: Material(
        color: added ? scheme.primary : _freeFill(isDark),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: BorderSide(
            color: added ? scheme.primary : _freeInk(isDark).withValues(alpha: 0.45),
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: Center(
            child: wide < 36
                ? null
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (added && wide > 64) ...[
                        Icon(Icons.check, size: 13, color: ink),
                        const SizedBox(width: 3),
                      ],
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.clip,
                          style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: ink),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  /// Worded for a screenshot, which is read outside the app.
  final bool picture;

  const _Legend({this.picture = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Widget swatch(Color fill, Color border, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 16,
              height: 10,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(2),
                border: Border.all(color: border),
              ),
            ),
            const SizedBox(width: 6),
            Text(text, style: const TextStyle(fontSize: 12)),
          ],
        );
    final cls = _subjectColor('SOCI', isDark);
    return Wrap(
      spacing: 16,
      runSpacing: 4,
      children: [
        swatch(cls, cls, 'Class'),
        swatch(_freeFill(isDark), _freeInk(isDark).withValues(alpha: 0.45),
            picture ? 'Free' : 'Free - click to add'),
        swatch(scheme.primary, scheme.primary,
            picture ? 'Planned maintenance window' : 'On the timeline'),
      ],
    );
  }
}

/// The picked windows, on the Timeline pane.
class InstallWindowsCard extends StatelessWidget {
  const InstallWindowsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final theme = Theme.of(context);
    final windows = [...provider.project.installWindows]
      ..sort((a, b) => a.start.compareTo(b.start));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Card(
        key: const ValueKey('install_windows_card'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // A Wrap, so a narrow window drops the button under the title
              // rather than running it off the card.
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.event_available),
                      const SizedBox(width: 8),
                      Text('Maintenance windows',
                          style: theme.textTheme.titleMedium),
                    ],
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('find_install_windows'),
                    icon: const Icon(Icons.search, size: 18),
                    label: const Text('Find maintenance windows...'),
                    onPressed: () => showInstallWindowFinder(context),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (windows.isEmpty)
                Text(
                  'None yet. Find maintenance windows reads the class schedule '
                  'and shows when each room on this job is free. Click a '
                  'window to put it here.',
                  style: theme.textTheme.bodySmall,
                ),
              for (final w in windows)
                ListTile(
                  key: ValueKey('install_window_${w.id}'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    w.wholeDay ? Icons.event_available : Icons.schedule,
                    size: 20,
                  ),
                  title: Text(w.roomLabel),
                  subtitle: Text('${_dayLabel(w.day)} · ${w.timeLabel}'),
                  trailing: IconButton(
                    tooltip: 'Take this window off the timeline',
                    icon: const Icon(Icons.close),
                    onPressed: () => provider.removeInstallWindow(w.id),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

import 'form_factor.dart' show isMobileDevice, isPhone;
import 'file_dialogs.dart';
import 'app_snack.dart';
import 'app_state.dart';
import 'project_backups.dart';
import 'assumed_cycle_bar.dart';
import 'av_flow_model.dart' show formatEquipmentDate;
import 'building_project.dart' show kProjectFileSuffix;
import 'project_room_picker.dart' show confirmLeavingRoom;
import 'campus_file.dart';
import 'campus_lifecycle.dart';
import 'manual_rooms_dialog.dart';
import 'model_standards_view.dart';
import 'online_copy_dialog.dart' show publishCampusCopy;
import 'recent_files.dart';
import 'room_sidecar.dart' show roomStem;
import 'contrast.dart';
import 'equipment_lifecycle.dart';
import 'lifecycle_export.dart';
import 'report_pdf_preview.dart';
import 'lifecycle_picture.dart';
import 'lifecycle_spend_chart.dart';
import 'lifecycle_view.dart'
    show
        EquipmentTimingKey,
        LifecycleEverythingChunk,
        equipmentConditionColor,
        equipmentTimingColor,
        equipmentTimingFill;
import 'pinned_grid.dart';
import 'undo_history.dart';
import 'save_actions.dart'
    show closeProjectFile, closeRoomFile, confirmLeavingProject, openProjectAtPath;

/// ============================================================================
///  THE CAMPUS VIEW
/// ============================================================================
///  Several jobs on one calendar: which building, which year, how much.
///
///  WHY IT IS A SCREEN OF ITS OWN AND NOT A TAB. Every tab in this app is about
///  the room or the job that is OPEN. This is about neither - it reads jobs off
///  disk without opening any of them, and closing it leaves the session exactly
///  where it was. A tab would have to answer "which of these am I editing", and
///  the answer is none of them.
///
///  WHAT IT IS READ FOR, in the order the questions get asked in the meeting:
///
///    1. WHAT DOES THE ESTATE NEED NOW, and how much of that is already late.
///    2. WHICH YEAR IS THE SPIKE. A phased refresh exists to flatten one bad
///       year, and it cannot be flattened until somebody can see it - which is
///       why the totals row carries a bar as well as a figure.
///    3. WHICH BUILDING IS DRIVING IT. The grid answers that by reading down
///       the column: one row per job, so the year that is frightening can be
///       traced to the two buildings that make it up.
///    4. WHAT IS THE WHOLE ESTATE WORTH replacing, which is the number a
///       ten-year budget is sized against.
/// ============================================================================

/// Opens the campus overview for the job that is open.
///
/// THE SHEET THE JOB IS ON, IF IT IS ON ONE. A building saved onto a named
/// campus remembers which one - see [BuildingProject.campusFile] - and Campus
/// opens THAT: the whole estate, re-read off disk, with this building on it.
/// It used to open a sheet of one and leave somebody to find the other
/// thirty-three, which on an estate that size is most of the work of asking
/// the question.
///
/// A REMEMBERED CAMPUS THAT IS GONE IS NOT AN ERROR. Folders get renamed and
/// jobs get copied out of them, and the honest answer then is the sheet this
/// button always gave - this job, and an Open button - with one line saying
/// why. See [AppStateProvider.projectCampusFile], which is what decides the
/// file is actually there.
Future<void> showCampusLifecycle(BuildContext context) async {
  final provider = context.read<AppStateProvider>();
  final remembered = provider.projectCampusFile;
  if (remembered.isNotEmpty) {
    try {
      final campus = await CampusFile.load(remembered);
      provider.backUpCampusForMe(remembered);
      if (!context.mounted) return;
      await showCampusLifecycleFile(context, campus);
      return;
    } catch (e) {
      if (!context.mounted) return;
      showTimedSnackBar(
        ScaffoldMessenger.of(context),
        SnackBar(
          content: Text(
            'This job is on ${path.basename(remembered)}, which couldn\'t be '
            'read: $e',
          ),
        ),
      );
    }
  }
  if (!context.mounted) return;
  await showNewCampus(context);
}

/// A new, empty campus. A campus is a file somebody builds by adding rooms
/// and projects to it, so nothing is put on it for them - not even the open
/// job.
Future<void> showNewCampus(BuildContext context) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => Dialog.fullscreen(child: _CampusView(initial: const [])),
);

/// Opens the campus SAVED AT [file] - the list of jobs somebody assembled once
/// and named, re-read off disk so the plan is today's.
///
/// Its own entry point because a campus is a document now: Open File hands one
/// here the same way it hands a project to [openProjectAtPath], and a campus
/// opened that way has to be the campus opened from the button.
Future<void> showCampusLifecycleFile(
  BuildContext context,
  CampusFile campus,
) async {
  // THE FIRST TIME, AND ONLY THE FIRST TIME. A job that is on the sheet being
  // opened and does not yet know it belongs to any campus is told - in memory,
  // saved with the job's next Save - so pressing Campus again comes straight
  // back here. A job that already names a DIFFERENT campus is left alone:
  // repointing somebody's estate because they glanced at another one is the
  // sort of quiet edit nobody would think to look for. Saving a campus is how
  // that is changed on purpose - see [_CampusViewState._saveCampus].
  // Opening a campus does not change the open job. It learns which campus
  // it is on only when a campus with it on is saved.
  rememberCampusAsRecent(context, campus);
  final closed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Dialog.fullscreen(
      child: _CampusView(
        initial: campus.projects,
        name: campus.name,
        savedAt: campus.file,
      ),
    ),
  );
  // CLOSE, NOT BACK: the X puts away what is open under the campus too - the
  // job, then its room - each with its own save prompt. The Campus button
  // beside it still just steps back to the job.
  if (closed == true && context.mounted) {
    final provider = context.read<AppStateProvider>();
    if (provider.hasOpenProject) {
      await closeProjectFile(context, provider);
    } else if (provider.currentConfigPath.isNotEmpty ||
        provider.roomConfig.isNotEmpty) {
      await closeRoomFile(context, provider);
    }
  }
}

/// Puts a campus that has just been opened or written on the recent list.
///
/// Every door calls it - Open File hands one to [showCampusLifecycleFile], the
/// Open button inside the sheet replaces the estate in place without going
/// through that, and [_CampusViewState._saveCampus] is how an estate somebody
/// assembled by hand gets a file in the first place. A campus is a campus
/// whichever way they came in.
///
/// A campus nobody has saved has no file to point at, and is skipped.
void rememberCampusAsRecent(BuildContext context, CampusFile campus) {
  if (campus.file.trim().isEmpty) return;
  // ignore: unawaited_futures
  context
      .read<AppStateProvider>()
      .rememberRecentFile(RecentKind.campus, campus.file, name: campus.name);
}

/// Tells the OPEN job which campus sheet it is on, when it is on this one and
/// does not already name another. See [BuildingProject.campusFile].
void rememberCampusOnOpenProject(BuildContext context, CampusFile campus) {
  if (campus.file.trim().isEmpty) return;
  final provider = context.read<AppStateProvider>();
  if (provider.currentProjectPath.isEmpty) return;
  if (provider.project.campusFile.trim().isNotEmpty) return;
  if (!campusListsProject(campus, provider.currentProjectPath)) return;
  provider.setProjectCampusFile(campus.file);
}

class _CampusView extends StatefulWidget {
  final List<String> initial;

  /// What this estate is called, when it came out of a campus file.
  final String name;

  /// The campus file it came out of, so saving again goes back to it.
  final String savedAt;

  const _CampusView({
    required this.initial,
    this.name = '',
    this.savedAt = '',
  });

  @override
  State<_CampusView> createState() => _CampusViewState();
}

class _CampusViewState extends State<_CampusView> {
  /// The project files on the sheet, in the order they were added. A Set would
  /// lose that order, and the order is how somebody keeps track of what they
  /// have added on an estate of thirty.
  late final List<String> _paths = [...widget.initial];

  /// What this estate is called, and the file it is saved in - both empty
  /// until somebody saves it or opens one.
  late String _name = widget.name;
  late String _file = widget.savedAt;

  /// The estate as it was read off disk. Nothing on screen uses this
  /// directly - see [_campus], which is this seen through whatever cycle is
  /// being modelled.
  CampusLifecycle? _read;
  bool _reading = false;

  /// THE CYCLE THE ESTATE IS BEING LOOKED AT ON, or null for the plan as
  /// recorded. See the note above [kAssumedCycleYears].
  ///
  /// HELD ON THE SCREEN rather than in the campus file, because it is a way of
  /// looking and not a fact about the estate: a campus that reopened on
  /// somebody's twelve-year what-if would be a plan that reads differently for
  /// two people, and the second of them would have no idea.
  int? _cycle;

  /// The estate as everything on this screen reads it: the jobs off disk,
  /// restated on [_cycle]. Every figure, grid, chart, picture and spreadsheet
  /// comes through here, so none of them can disagree about what is being
  /// assumed.
  CampusLifecycle? get _campus => _read?.onCycle(_cycle);

  /// Which files on the sheet are rooms rather than projects, as of the last
  /// read. A room has no line items to type in.
  Set<String> _roomFiles = const {};

  // -------------------------------------------------------------------------
  //  UNDO FOR THE ASSEMBLY
  // -------------------------------------------------------------------------
  //  A campus is a list somebody builds by hand out of four folders, and until
  //  now the only way back from a wrong Remove was to remember which of eleven
  //  files it had been and go and find it again. The document is small — a name
  //  and a list of paths — so its history is the same shape as every other one
  //  in the app and sixty deep like all of them, see [kUndoDepth].
  //
  //  RECORDED ON THE GESTURE, not on a timer. Adding and removing jobs are
  //  discrete presses rather than typing, so there is no burst to settle: each
  //  one is its own step, which is what somebody expects from a list.
  final DocumentHistory _history = DocumentHistory();

  /// The assembly, encoded — the two things a campus file holds.
  String _snapshot() => jsonEncode({'name': _name, 'projects': _paths});

  /// Runs [change] and files it as one undoable step called [label].
  void _step(String label, void Function() change) {
    change();
    _history.record(label, _snapshot());
  }

  /// Puts [state] back on screen and re-reads every job on it.
  void _restore(String state) {
    final doc = jsonDecode(state) as Map<String, dynamic>;
    setState(() {
      _name = doc['name']?.toString() ?? '';
      _paths
        ..clear()
        ..addAll([for (final p in (doc['projects'] as List? ?? [])) '$p']);
      _read = null;
    });
    // The sheet holds no figures of its own — every one is derived from the
    // jobs — so a list that changed has to be read again rather than patched.
    // See the note at the head of campus_file.dart.
    if (_paths.isEmpty) return;
    _reread();
  }

  void _undoCampus() {
    final label = _history.undoLabel;
    final state = _history.undo();
    if (state == null) return;
    _restore(state);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Undid: $label')),
      );
    }
  }

  void _redoCampus() {
    final label = _history.redoLabel;
    final state = _history.redo();
    if (state == null) return;
    _restore(state);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Redid: $label')),
      );
    }
  }

  /// True while the sheet is being drawn off screen for a spreadsheet.
  bool _exporting = false;

  /// WHICH OF THE TWO QUESTIONS THIS ESTATE IS BEING ASKED.
  ///
  /// The plan answers WHEN - which room falls due in which year, and what that
  /// year comes to. The current-models tab answers WHAT WE WOULD BUY, which is
  /// the number every figure on the plan is made of and had nowhere to be
  /// decided. Two readings of one estate rather than two documents, so they
  /// share the assembly, the read and the exports.
  bool _standards = false;

  @override
  void initState() {
    super.initState();
    _history.begin(_snapshot());
    if (_paths.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reread());
    }
  }

  /// Re-prices and re-ages every job on the sheet.
  ///
  /// WHOLESALE, not incrementally. Reading eleven jobs takes a moment and
  /// doing it again costs the same moment; keeping a per-job cache would save
  /// that and cost the guarantee that every figure on the sheet came from the
  /// same pass over the same disk.
  Future<void> _reread() async {
    setState(() => _reading = true);
    final provider = context.read<AppStateProvider>();
    final campus = await readCampus(provider: provider, projectPaths: _paths);
    final rooms = {
      for (final p in _paths)
        if (isRoomConfigFile(p)) p,
    };
    if (!mounted) return;
    setState(() {
      _read = campus;
      _roomFiles = rooms;
      _reading = false;
    });
  }

  /// THE ROOMS NOBODY HAS DRAWN, on the building they belong to.
  ///
  /// Most of an estate has never been through this app, and a refresh plan
  /// that covered only the rooms that have is a plan for a fraction of the
  /// building. Typing those rooms in is the difference between a plan and a
  /// sample of one - see [showManualRoomsDialog], which writes them into the
  /// JOB rather than into the campus, because the room belongs to the building
  /// and the campus is a list that gets thrown away.
  Future<void> _manualRooms(String file, String name) async {
    final provider = context.read<AppStateProvider>();
    final saved = await showManualRoomsDialog(
      context,
      provider,
      file,
      buildingName: name,
    );
    if (!saved || !mounted) return;
    // Re-read rather than patch: every figure on this sheet came from one pass
    // over disk, and one row updated in place would be the only one that did
    // not.
    await _reread();
  }

  Future<void> _addFiles() async {
    final picked = await pickFilesCompat(
      dialogTitle: 'Which rooms and projects belong to this campus?',
      initialDirectory:
          context.read<AppStateProvider>().openDialogStartFolder,
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    final files = [
      for (final f in picked?.files ?? const <PlatformFile>[])
        if (f.path != null) f.path!,
    ];
    if (files.isEmpty) return;
    _add(files);
  }

  Future<void> _addFolder() async {
    final folder = await getDirectoryPathCompat(
      dialogTitle: 'Which folder holds the campus?',
    );
    if (folder == null) return;
    final found = projectFilesUnder(folder);
    if (found.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No project files under ${path.basename(folder)}. A project is a '
            'file ending in $kProjectFileSuffix.',
          ),
        ),
      );
      return;
    }
    _add(found);
  }

  /// Adds what is not already on the sheet, and says how many were skipped.
  ///
  /// A JOB TWICE IS A TOTAL THAT IS WRONG BY ONE BUILDING, and wrong in the
  /// direction nobody checks - the figure is bigger, which is what somebody
  /// scanning a refresh request half expects it to be.
  void _add(List<String> files) {
    final before = _paths.length;
    _step(
      files.length == 1
          ? 'Add ${roomStem(files.single)}'
          : 'Add ${files.length} jobs',
      () {
        for (final f in files) {
          if (!_paths.any((p) => path.equals(p, f))) _paths.add(f);
        }
      },
    );
    final added = _paths.length - before;
    final skipped = files.length - added;
    if (skipped > 0 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$skipped ${skipped == 1 ? 'job was' : 'jobs were'} already on the '
            'campus.',
          ),
        ),
      );
    }
    if (added > 0) _reread();
  }

  // -------------------------------------------------------------------------
  //  THE CAMPUS AS A DOCUMENT
  // -------------------------------------------------------------------------
  //  An assembled campus was worth nothing the moment the window closed: the
  //  next person to want the same estate picked the same eleven files out of
  //  the same four folders from memory, and got a different eleven. Saving it
  //  keeps the LIST - never the figures, which are re-read off disk every time
  //  it is opened, so a campus saved in March opens in June showing June.

  /// Writes the campus, asking for a name the first time and a folder every
  /// time it is saved somewhere new.
  Future<void> _saveCampus() async {
    final messenger = ScaffoldMessenger.of(context);
    var name = _name;
    if (name.trim().isEmpty) {
      final asked = await _askName();
      if (asked == null || !mounted) return;
      name = asked;
    }
    final campus = CampusFile(name: name, projects: _paths);
    final picked = await saveFileCompat(
      dialogTitle: 'Save this campus',
      fileName: _file.isNotEmpty
          ? path.basename(_file)
          : '${campus.fileStem}$kCampusFileSuffix',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (picked == null) return;
    // Named the way this app names its own documents, so the campus and the
    // projects beside it are told apart in a folder listing and by
    // [CampusFile.looksLikeCampus].
    final target = picked.toLowerCase().endsWith('.json')
        ? picked
        : '$picked$kCampusFileSuffix';
    try {
      backUpCampusFile(target);
      await campus.save(target);
      if (!mounted) return;
      context.read<AppStateProvider>().backUpCampusForMe(target);
      setState(() {
        _name = name;
        _file = target;
      });
      // AN ESTATE ASSEMBLED BY HAND HAS NEVER BEEN OPENED. Saving it is the
      // moment it becomes a document, so it is the moment it goes on the list.
      rememberCampusAsRecent(
        context,
        CampusFile(name: name, projects: _paths, file: target),
      );
      showSavedFileSnack(context, context.read<AppStateProvider>(),
          'The campus', target);
      if (mounted) await _rememberInEveryJob(target);
    } catch (e) {
      showTimedSnackBar(
        messenger,
        SnackBar(
          content: Text('The campus couldn\'t be saved: $e'),
          backgroundColor: snackErrorFillOn(messenger),
        ),
      );
    }
  }

  /// Points every job on this sheet back at it, so Campus opens the estate
  /// from any of the buildings on it rather than a sheet of one.
  ///
  /// AFTER THE CAMPUS IS SAVED, NEVER BEFORE. These are other people's files;
  /// they are only worth touching once the assembly they would point at is
  /// actually on disk. See [stampCampusIntoProjects], which does the reading
  /// and writing and skips the job this session has open - that one is told in
  /// memory, so unsaved work in front of it is neither lost nor overwritten.
  Future<void> _rememberInEveryJob(String target) async {
    final messenger = ScaffoldMessenger.of(context);
    final provider = context.read<AppStateProvider>();
    final open = provider.currentProjectPath;

    final result = await stampCampusIntoProjects(
      campusPath: target,
      projects: _paths,
      skip: open,
    );

    if (!mounted) return;
    if (open.isNotEmpty && _paths.any((p) => path.equals(p, open))) {
      provider.setProjectCampusFile(target);
    }
    if (result.failed.isEmpty && result.written == 0) return;

    showTimedSnackBar(
      messenger,
      SnackBar(
        duration: const Duration(seconds: 5),
        content: Text(
          [
            if (result.written > 0)
              '${result.written} job${result.written == 1 ? '' : 's'} now open '
                  'this campus from their own Campus button.',
            if (result.failed.isNotEmpty)
              'These couldn\'t be told: ${result.failed.join(', ')}.',
          ].join(' '),
        ),
      ),
    );
  }

  /// Opens a saved campus over this one.
  Future<void> _openCampus() async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await pickFilesCompat(
      dialogTitle: 'Open a campus',
      initialDirectory:
          context.read<AppStateProvider>().openDialogStartFolder,
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    final file = picked?.files.single.path;
    if (file == null || !mounted) return;
    try {
      final campus = await CampusFile.load(file);
      if (!mounted) return;
      context.read<AppStateProvider>().backUpCampusForMe(file);
      rememberCampusAsRecent(context, campus);
      setState(() {
        _paths
          ..clear()
          ..addAll(campus.projects);
        _name = campus.name;
        _file = campus.file;
        _read = null;
      });
      // A DIFFERENT DOCUMENT, so a new history. Carrying the last campus's
      // steps across would let Undo paste an estate somebody had finished with
      // over the one they just opened.
      _history.begin(_snapshot());
      await _reread();
    } catch (e) {
      showTimedSnackBar(
        messenger,
        SnackBar(
          content: Text('${path.basename(file)} is not a campus: $e'),
          backgroundColor: snackErrorFillOn(messenger),
        ),
      );
    }
  }

  /// Asks what the estate is called. A campus with no name is a file called
  /// campus.json in a folder of them.
  Future<String?> _askName() async {
    final controller = TextEditingController(text: _name);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('campus_name_dialog'),
        title: const Text('What is this campus called?'),
        content: SizedBox(
          width: 380,
          child: TextField(
            key: const ValueKey('campus_name'),
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Called',
              hintText: 'Chico campus',
              helperText: 'It heads the sheet and names the file.',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('campus_name_ok'),
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  /// Opens one of the buildings as the job it is, and leaves the campus.
  ///
  /// THE WAY IN FROM THE OVERVIEW. The campus answers "which year is
  /// frightening and which buildings make it up"; the answer to both is a job
  /// somebody then has to work on, and going and finding that job on disk
  /// again is the step this removes. Same prompt about unsaved edits and same
  /// briefing as every other way of opening a project - see
  /// [openProjectAtPath].
  /// [pane] is which pane of the Project tab to land on, '' for the usual one.
  /// Asked for only once the job is actually open: a request made before the
  /// unsaved-work prompt would move the pane of the job somebody chose to KEEP.
  Future<void> _openJob(String file, {String pane = ''}) async {
    final provider = context.read<AppStateProvider>();
    // A room on the campus opens as the room.
    if (_roomFiles.contains(file)) {
      if (!await confirmLeavingRoom(context, provider)) return;
      if (!mounted) return;
      if (!await provider.openConfigAtPath(file)) {
        if (!mounted) return;
        showTimedSnackBar(
          ScaffoldMessenger.of(context),
          SnackBar(
            content: Text(
              provider.lastOpenError.isNotEmpty
                  ? provider.lastOpenError
                  : '${path.basename(file)} couldn\'t be opened.',
            ),
          ),
        );
        return;
      }
      if (!mounted) return;
      provider.selectTab(AppTab.cost.index);
      Navigator.of(context).pop();
      return;
    }
    if (!await confirmLeavingProject(context, provider)) return;
    if (!mounted) return;
    final opened = await openProjectAtPath(context, provider, file);
    // Only on the way in: a job that would not open leaves the campus where
    // it was, with the message about why on top of it.
    if (!opened || !mounted) return;
    if (pane.isNotEmpty) provider.requestProjectPane(pane);
    Navigator.of(context).pop();
  }

  /// Opens one job ON ITS REPLACEMENT PLAN - what a figure on this calendar is
  /// asking about.
  ///
  /// A cell on the campus grid says "SCI owes 84,000 in 2031". Everything a
  /// reader wants next is one level down: which rooms make that up, what is
  /// already overdue, what the year either side looks like. Opening the job on
  /// the Rooms pane - which is what every other route into a project does -
  /// handed them a list of config files and left them to find the plan.
  ///
  /// The same load as [_openJob], with the pane said out loud. See
  /// [AppStateProvider.requestProjectPane].
  Future<void> _openJobPlan(String file) => _openJob(file, pane: 'lifecycle');

  void _remove(String file) {
    _step(
      'Remove ${roomStem(file)}',
      () => _paths.removeWhere((p) => path.equals(p, file)),
    );
    if (_paths.isEmpty) {
      setState(() => _read = null);
    } else {
      _reread();
    }
  }

  // -------------------------------------------------------------------------
  //  WHAT LEAVES THE SCREEN
  // -------------------------------------------------------------------------

  /// The campus as it is read, laid out flat so it can be photographed whole.
  Widget _sheetAt(bool expanded) =>
      CampusPlanSheet(campus: _campus!, expanded: expanded);

  /// The workbook's illustration: one line per building, which is the level
  /// its own tables are at.
  Widget get _sheet => _sheetAt(false);

  /// The file both documents are named after.
  ///
  /// The campus has no name of its own - it is whichever jobs somebody put on
  /// the sheet this afternoon - so it is dated instead. Two exports on
  /// different days are two different documents and have to be filed as such.
  String get _fileStem {
    final at = _campus?.asOf ?? DateTime.now();
    final month = at.month.toString().padLeft(2, '0');
    final day = at.day.toString().padLeft(2, '0');
    // A campus that has been saved HAS a name, and a folder of exports called
    // after four different estates beats a folder of dates.
    final named = _name.trim().isEmpty
        ? ''
        : '${CampusFile(name: _name, projects: const []).fileStem}_';
    // A WHAT-IF IS ITS OWN DOCUMENT. Two exports of one estate on two cycles
    // are two different plans, and a name that did not say which would let
    // the second quietly replace the first in the folder they are both filed
    // in - and there is no way to tell them apart once it has.
    final cycle = _cycle == null ? '' : '_${_cycle}yr_cycle';
    return '${named}campus_refresh_plan_${at.year}-$month-$day$cycle';
  }

  /// The published copy's name, WITHOUT the date [_fileStem] carries.
  ///
  /// A published file keeps its name for ever, because a share link points at
  /// a file: dating it would mean a new link every time it went out, which is
  /// the emailed-spreadsheet problem this exists to end. The date belongs on a
  /// saved export, where two of them are two documents to file.
  String get _onlineStem => _name.trim().isEmpty
      ? 'campus'
      : CampusFile(name: _name, projects: const []).fileStem;

  void _picture() => showLifecycleSheetPicture(
    context,
    dialogTitle: 'The campus plan as a picture',
    fileStem: _fileStem,
    what: 'The campus refresh plan',
    sheetBuilder: _sheetAt,
    detailLabel: 'Every room',
    // Buildings only, which is how this sheet has always been pictured and
    // what a budget meeting asks for. An estate of eleven jobs opened out is
    // several hundred rooms.
    startExpanded: false,
  );

  /// The campus, into the folder everything else publishes into.
  ///
  /// The same workbook the Spreadsheet item saves, written to the synced
  /// folder under a name that never changes — so a budget meeting can be sent
  /// one link in March and open the current plan in June. See
  /// online_copy.dart.
  Future<void> _publishOnline() async {
    final campus = _campus;
    if (campus == null) return;
    final provider = context.read<AppStateProvider>();
    setState(() => _exporting = true);
    Uint8List? picture;
    try {
      if (!campus.isEmpty) {
        picture = await captureOffscreenSheet(context, _sheet);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
    if (!mounted) return;
    await publishCampusCopy(
      context,
      provider,
      workbook: buildCampusLifecycleXlsx(campus: campus, picture: picture),
      stem: _onlineStem,
      campusFilePath: _file,
      name: _name,
      // The jobs by the path each was read from - what the folder's index
      // joins this campus to them by. Every job on the sheet, including the
      // ones that would not read: a campus of eleven where one file has moved
      // has to say so, here as much as on the sheet itself.
      jobs: [for (final j in campus.jobs) (path: j.path, name: j.name)],
    );
  }

  /// The campus tables as a PDF, the calendar drawn after them, shown before
  /// it is saved.
  Future<void> _pdf() async {
    final campus = _campus;
    if (campus == null) return;
    await previewReportPdf(
      context,
      title: _name,
      sections: campusLifecycleSections(campus),
      fileName: _fileStem,
      what: 'Campus refresh plan',
      images: () async {
        if (campus.isEmpty) return const [];
        setState(() => _exporting = true);
        try {
          return [?await captureOffscreenSheet(context, _sheet)];
        } finally {
          if (mounted) setState(() => _exporting = false);
        }
      },
    );
  }

  Future<void> _spreadsheet() async {
    final campus = _campus;
    if (campus == null) return;
    setState(() => _exporting = true);
    Uint8List? picture;
    try {
      // Only when there is something to draw. A campus where every job failed
      // to read still writes a book - it has to, that is the sheet that says
      // WHY - but there is no calendar to illustrate it with.
      if (!campus.isEmpty) {
        picture = await captureOffscreenSheet(context, _sheet);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
    if (!mounted) return;
    await saveLifecycleWorkbook(
      context,
      fileStem: _fileStem,
      what: 'The campus refresh plan',
      bytes: buildCampusLifecycleXlsx(campus: campus, picture: picture),
    );
  }

  /// What the cycle in force is doing to the estate, or nothing at all when
  /// the calendar is the calendar as recorded.
  ///
  /// THE THREE FIGURES A CAPITAL PLANNING MEETING ARGUES OVER: what is being
  /// asked for now, the worst single year on the calendar, and when the first
  /// money lands. Each printed as it stands and as it would be, so the
  /// restatement can be checked rather than believed.
  Widget _cycleNote(CampusLifecycle campus) {
    final asRead = _read;
    if (_cycle == null || asRead == null) return const SizedBox.shrink();
    final currency = campus.currency;
    String money(double v) =>
        v <= 0 ? '${currency}0' : formatLifecycleMoney(v, currency);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AssumedCycleNote(
        keyPrefix: 'campus',
        assumed: _cycle,
        scope: 'every room on this campus',
        shifts: [
          (
            label: 'Recommended now',
            was: money(asRead.toReplaceCost),
            now: money(campus.toReplaceCost),
          ),
          (
            label: 'Worst single year',
            was: money(asRead.peakYear),
            now: money(campus.peakYear),
          ),
          (
            label: 'First year with money in it',
            was: '${_firstSpendYear(asRead) ?? '-'}',
            now: '${_firstSpendYear(campus) ?? '-'}',
          ),
        ],
      ),
    );
  }

  /// The earliest year the estate has anything falling due in, or null when it
  /// has nothing. The date a restatement moves first, and the one somebody
  /// actually has to put in a budget cycle.
  static int? _firstSpendYear(CampusLifecycle campus) {
    for (final year in campus.allYears) {
      if (campus.totalIn(year) > 0) return year;
    }
    return null;
  }

  /// The estate's money, year by year, with each job named in the readout.
  Widget _budgetChart(CampusLifecycle campus) {
    final spend = <SpendYear>[
      for (final year in campus.yearsThroughDue())
        (
          year: year,
          amount: campus.totalIn(year),
          parts: [
            for (final job in campus.ok)
              if (campus.costIn(job, year) > 0)
                (name: job.name, amount: campus.costIn(job, year)),
          ],
        ),
    ];
    return LifecycleSpendChart(
      key: const ValueKey('campus_budget_chart'),
      years: spend,
      currency: campus.currency,
      asOfYear: campus.asOf.year,
      // Every year, so overdue money the window drops still counts.
      levelAmount: LifecycleSpendChart.levelSpendFor([
        for (final year in campus.allYears)
          (year: year, amount: campus.totalIn(year), parts: const []),
      ], campus.asOf.year),
      title: 'THE BUDGET, YEAR BY YEAR',
      height: 240,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final campus = _campus;
    // THE LABELS GIVE WAY BEFORE THE BUTTONS DO. The bar carries the mode
    // strip and four controls, and on a laptop the four of them with their
    // labels on ran off the right-hand edge - which is a button that cannot
    // be pressed on a screen that had room for it.
    final compact = MediaQuery.sizeOf(context).width < 1300;
    final tools = _tools(campus, compact);

    return Scaffold(
      appBar: AppBar(
        // WHICH MODE THIS SESSION IS IN, said the same way the banner says it
        // one level down. The strip under the title bar reads Room when a room
        // is open and Project when a job is; while the campus is up it reads
        // CAMPUS, and pressing it drops back to the job - the same shape, the
        // same size, the same X beside it, so closing goes campus, project,
        // room without anybody having to learn a second control.
        titleSpacing: 12,
        leadingWidth: 0,
        leading: const SizedBox.shrink(),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FilledButton.icon(
              key: const ValueKey('banner_campus'),
              icon: const Icon(Icons.location_city, size: 22),
              label: const Text('Campus'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                minimumSize: const Size(0, 44),
                textStyle: theme.textTheme.titleMedium,
              ),
              // A toggle rather than a label: it is lit because the campus is
              // what is open, and pressing it is how you stop being in it.
              onPressed: () => Navigator.of(context).pop(),
            ),
            IconButton(
              key: const ValueKey('campus_close'),
              icon: const Icon(Icons.close, size: 18),
              iconSize: 18,
              visualDensity: VisualDensity.compact,
              tooltip: 'Close the campus, and the project and room open '
                  'under it',
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
        // iPad and iPhone: the controls on a line of their own under the
        // Campus button - beside it they ran under it.
        actions: isMobileDevice ? null : tools,
        bottom: isMobileDevice
            ? PreferredSize(
                preferredSize: const Size.fromHeight(48),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SingleChildScrollView(
                    key: const ValueKey('campus_tools_line'),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(left: 4),
                    child: IconTheme.merge(
                      data: const IconThemeData(size: 24),
                      child: Row(children: tools),
                    ),
                  ),
                ),
              )
            : null,
      ),
      body: _body(campus),
    );
  }

  /// The app bar's controls - see [build].
  List<Widget> _tools(CampusLifecycle? campus, bool compact) => [
          // FOUR CONTROLS, NOT SIX. The bar carries the mode strip as well
          // now, and six full-width buttons beside it ran off the edge of a
          // laptop - so the two ways of adding jobs share a menu, and so do
          // the two documents the sheet can be turned into.
          PopupMenuButton<String>(
            key: const ValueKey('campus_add'),
            enabled: !_reading,
            tooltip: 'Put jobs on this campus',
            onSelected: (v) => v == 'files' ? _addFiles() : _addFolder(),
            itemBuilder: (_) => const [
              PopupMenuItem(
                key: ValueKey('campus_add_files'),
                value: 'files',
                child: Text('Add projects…'),
              ),
              PopupMenuItem(
                key: ValueKey('campus_add_folder'),
                value: 'folder',
                child: Text('Add a folder…'),
              ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.note_add_outlined, size: 18),
                  if (!compact) ...[
                    const SizedBox(width: 6),
                    const Text('Add jobs…'),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          // BACK ONE STEP, on the list itself. A job removed by mistake used
          // to mean remembering which of eleven files it was and going to find
          // it again, which is the kind of small loss that stops people
          // pressing Remove at all.
          IconButton(
            key: const ValueKey('campus_undo'),
            onPressed: _reading || !_history.canUndo ? null : _undoCampus,
            icon: const Icon(Icons.undo, size: 18),
            tooltip: _history.canUndo
                ? 'Undo on this campus: ${_history.undoLabel}'
                : 'Nothing to undo on this campus',
          ),
          IconButton(
            key: const ValueKey('campus_redo'),
            onPressed: _reading || !_history.canRedo ? null : _redoCampus,
            icon: const Icon(Icons.redo, size: 18),
            tooltip: _history.canRedo
                ? 'Redo on this campus: ${_history.redoLabel}'
                : 'Nothing to redo on this campus',
          ),
          const SizedBox(width: 8),
          // THE ASSEMBLY ITSELF, KEPT. See [_saveCampus].
          if (compact) ...[
            IconButton(
              key: const ValueKey('campus_open'),
              onPressed: _reading ? null : _openCampus,
              icon: const Icon(Icons.folder_open_outlined, size: 18),
              tooltip: 'Open a campus…',
            ),
            IconButton(
              key: const ValueKey('campus_save'),
              onPressed: _reading || _paths.isEmpty ? null : _saveCampus,
              icon: const Icon(Icons.save_outlined, size: 18),
              tooltip: 'Save the campus…',
            ),
          ] else ...[
            TextButton.icon(
              key: const ValueKey('campus_open'),
              onPressed: _reading ? null : _openCampus,
              icon: const Icon(Icons.folder_open_outlined, size: 18),
              label: const Text('Open a campus…'),
            ),
            TextButton.icon(
              key: const ValueKey('campus_save'),
              onPressed: _reading || _paths.isEmpty ? null : _saveCampus,
              icon: const Icon(Icons.save_outlined, size: 18),
              label: const Text('Save the campus…'),
            ),
          ],
          const SizedBox(width: 8),
          // WHAT LEAVES THE ROOM. This view exists to be quoted at a budget
          // meeting, and until now the only way to quote it was to describe
          // it: nothing on it could be attached to a mail or pasted onto a
          // slide. Disabled until there is a campus to picture.
          PopupMenuButton<String>(
            key: const ValueKey('campus_export'),
            enabled: !_reading &&
                !_exporting &&
                campus != null &&
                !campus.isEmpty,
            tooltip: 'Hand this campus over',
            onSelected: (v) => switch (v) {
              'picture' => _picture(),
              'online' => _publishOnline(),
              'pdf' => _pdf(),
              _ => _spreadsheet(),
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                key: ValueKey('campus_picture'),
                value: 'picture',
                child: Text('Picture…'),
              ),
              PopupMenuItem(
                key: ValueKey('campus_pdf'),
                value: 'pdf',
                child: Text('PDF…'),
              ),
              PopupMenuItem(
                key: ValueKey('campus_spreadsheet'),
                value: 'spreadsheet',
                child: Text('Spreadsheet…'),
              ),
              // Into the synced folder, beside the jobs it lists and the rooms
              // in them, under a name that never changes.
              PopupMenuItem(
                key: ValueKey('campus_online'),
                value: 'online',
                child: Text('Online copy'),
              ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.ios_share, size: 18),
                  if (!compact || _exporting) ...[
                    const SizedBox(width: 6),
                    Text(_exporting ? 'Drawing…' : 'Hand over…'),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
        ];

  Widget _body(CampusLifecycle? campus) {
    final theme = Theme.of(context);
    return _reading && campus == null
          ? const Center(child: CircularProgressIndicator())
          : campus == null || campus.jobs.isEmpty
              ? _EmptyCampus(onAddFiles: _addFiles, onAddFolder: _addFolder)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    if (_reading)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: LinearProgressIndicator(),
                      ),
                    // WHAT THIS ESTATE IS CALLED, where a heading has room
                    // to be one. The app bar carries the mode control and the
                    // five things a campus can be done to; a long name up
                    // there pushed the lot off the edge.
                    if (_name.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          _name.trim(),
                          style: theme.textTheme.headlineSmall,
                        ),
                      ),
                    _CampusHeadline(campus: campus),
                    const SizedBox(height: 12),
                    // THE TWO QUESTIONS AN ESTATE GETS ASKED - see
                    // [_standards]. A segmented pair rather than tabs, the
                    // same control the project tab uses for its panes, so
                    // switching reading is the same gesture everywhere.
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SegmentedButton<bool>(
                        key: const ValueKey('campus_pane'),
                        segments: const [
                          ButtonSegment(
                            value: false,
                            icon: Icon(Icons.calendar_month, size: 18),
                            label: Text('The plan'),
                          ),
                          ButtonSegment(
                            value: true,
                            icon: Icon(Icons.inventory_2_outlined, size: 18),
                            label: Text('Current models'),
                          ),
                        ],
                        selected: {_standards},
                        showSelectedIcon: false,
                        onSelectionChanged: (v) =>
                            setState(() => _standards = v.first),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_standards)
                      CampusModelStandards(
                        campus: campus,
                        onChanged: _reread,
                        // The same restatement the calendar offers. The lump
                        // sums do not move on it; what each kind of thing
                        // costs the estate A YEAR does.
                        headerAction: AssumedCycleControl(
                          keyPrefix: 'campus_standards',
                          assumed: _cycle,
                          onChanged: (years) =>
                              setState(() => _cycle = years),
                        ),
                      )
                    else ...[
                      const EquipmentTimingKey(),
                      const SizedBox(height: 12),
                      // WHAT IF THE ESTATE WERE REFRESHED ON A DIFFERENT
                      // CYCLE. The picker rides on the calendar's own header
                      // row and costs no height; this is the line that says
                      // what is being assumed and what it moved, and it draws
                      // nothing at all until somebody has asked something.
                      _cycleNote(campus),
                      CampusYearGrid(
                        campus: campus,
                        onOpenJob: _openJobPlan,
                        headerAction: AssumedCycleControl(
                          keyPrefix: 'campus',
                          assumed: _cycle,
                          onChanged: (years) =>
                              setState(() => _cycle = years),
                        ),
                      ),
                      const SizedBox(height: 16),
                      // THE BUDGET LINE, AND WHAT IT WOULD COST TO FLATTEN IT.
                      //
                      // UNDER THE CALENDAR RATHER THAN OVER IT. The calendar
                      // is the document a budget meeting is sent and has to
                      // own the first screen - over it, the chart pushed the
                      // job list clean off a laptop window. This is the same
                      // figures as a shape: one point per year, hover it to
                      // see which buildings are in it, and a dashed line
                      // showing what the estate costs a year if the spikes
                      // are pushed off and the plan spread evenly from here
                      // to the end. The gap between the two is the size of
                      // the deferral being proposed.
                      _budgetChart(campus),
                      const SizedBox(height: 16),
                      _JobList(
                        campus: campus,
                        onRemove: _remove,
                        onOpen: _openJob,
                        onManualRooms: _manualRooms,
                        roomFiles: _roomFiles,
                      ),
                    ],
                    if (campus.failed.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        'COULD NOT BE READ',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      for (final j in campus.failed)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '${j.name} - ${j.error}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: errorTextOn(
                                theme.colorScheme,
                                theme.scaffoldBackgroundColor,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ],
                );
  }
}

/// What to do on a campus with nothing on it yet.
class _EmptyCampus extends StatelessWidget {
  final VoidCallback onAddFiles;
  final VoidCallback onAddFolder;

  const _EmptyCampus({required this.onAddFiles, required this.onAddFolder});

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Put some jobs on the campus.\n\n'
            'Every project you add is read off disk, priced and aged just like '
            'its own Project tab would do it, and laid on one calendar beside '
            'the others. Nothing here opens a job or writes to one.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            children: [
              FilledButton.icon(
                onPressed: onAddFiles,
                icon: const Icon(Icons.note_add_outlined, size: 18),
                label: const Text('Add projects…'),
              ),
              OutlinedButton.icon(
                onPressed: onAddFolder,
                icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                label: const Text('Add a folder…'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// The four figures the meeting opens with.
class _CampusHeadline extends StatelessWidget {
  final CampusLifecycle campus;

  const _CampusHeadline({required this.campus});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currency = campus.currency;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 28,
          runSpacing: 10,
          children: [
            _Figure(
              label: 'Buildings',
              value: '${campus.ok.length} · ${campus.rooms} rooms',
            ),
            if (campus.toReplaceCount > 0)
              _Figure(
                key: const ValueKey('campus_now'),
                label: 'Recommended now',
                value: formatEquipmentBand(
                  campus.toReplaceCount,
                  campus.toReplaceCost,
                  currency,
                ),
                color: equipmentConditionColor(
                  context,
                  campus.overdueCost > 0
                      ? EquipmentCondition.overdue
                      : EquipmentCondition.aging,
                ),
              ),
            if (campus.overdueCost > 0)
              _Figure(
                label: 'Past its life today',
                value: formatLifecycleMoney(campus.overdueCost, currency),
                color: equipmentConditionColor(
                  context,
                  EquipmentCondition.overdue,
                ),
              ),
            // The year a phased plan exists to flatten.
            if (campus.peakYear > 0)
              _Figure(
                label: 'Worst single year',
                value: formatLifecycleMoney(campus.peakYear, currency),
              ),
            // AND THEN A GAP, AND THE WHOLE-ESTATE FIGURE BEHIND A RULE.
            //
            // Everything to the left of the rule is money somebody is being
            // asked to find. This is not an ask at all - it is what the estate
            // is worth in replacement terms - and it is always the biggest
            // number on the screen. Read along the same unbroken row as the
            // asks, the biggest number reads as the biggest ask.
            if (campus.items.isNotEmpty)
              LifecycleEverythingChunk(
                key: const ValueKey('campus_everything'),
                items: campus.items.length,
                cost: campus.refreshCost,
                currency: currency,
                scope: 'this campus',
                undated: campus.undated,
              ),
          ],
        ),
        // The survey's own to-do list, said out loud: a campus plan built on an
        // estate that is half surveyed reads far better than the estate is.
        if (campus.undated > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '${campus.undated} item${campus.undated == 1 ? '' : 's'} across '
              'the campus have no install date, so they don\'t fall due in any year on '
              'this sheet and aren\'t in any of these figures.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;

  const _Figure({super.key, required this.label, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(value, style: theme.textTheme.titleMedium?.copyWith(color: color)),
      ],
    );
  }
}

/// The calendar: a building a row, a year a column, and the campus total under
/// it as a figure AND as a bar.
/// THE CALENDAR ITSELF: one row per building, one column per year.
///
/// Public, and built from a [CampusLifecycle] rather than from a list of paths,
/// for the same reason [CampusPlanSheet] and [LifecycleYearGrid] are: reading
/// the estate off disk and DRAWING it are two jobs, and a grid that did its own
/// reading could only ever be looked at by opening the whole screen. Handed the
/// figures, it can be put on a page on its own - which is what a test does, and
/// what the export sheet does with the flat version.
class CampusYearGrid extends StatefulWidget {
  final CampusLifecycle campus;

  /// Opens one building on its own replacement plan - see
  /// [_CampusViewState._openJobPlan]. Null leaves the figures as figures,
  /// which is what a picture of the sheet wants.
  final ValueChanged<String>? onOpenJob;

  /// Something the CALENDAR is controlled by, on its own header row beside the
  /// zoom stepper - see [LifecycleYearGrid.headerAction], which carries the
  /// reasoning. Null on a picture of the sheet, which has no controls at all.
  final Widget? headerAction;

  const CampusYearGrid({
    super.key,
    required this.campus,
    this.onOpenJob,
    this.headerAction,
  });

  @override
  State<CampusYearGrid> createState() => _CampusYearGridState();
}

class _CampusYearGridState extends State<CampusYearGrid> {
  /// How big the calendar is being read at. See [GridZoomControls].
  double _zoom = kGridZoomNormal;

  /// Whether the size is taken from the window rather than from the steps -
  /// see [_LifecycleYearGridState], which does the same for one building and
  /// carries the reasoning for opening fitted.
  // A phone opens it at full size, scrolled sideways: fitted to a phone's
  // width the years and figures were shrunk past reading.
  late bool _fit = !isPhone(context);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => _calendar(context, box.maxWidth),
  );

  Widget _calendar(BuildContext context, double available) {
    final campus = widget.campus;
    final theme = Theme.of(context);
    // A fitted calendar keeps the window it opens with and only changes size,
    // or every year it let in would be another column to fit.
    final years = _fit
        ? campus.yearsThroughDue()
        : campus.yearsWithin(gridYearWindow(kCampusMaxYears, _zoom));
    final jobs = campus.ok;
    if (years.isEmpty || jobs.isEmpty) return const SizedBox.shrink();

    // THE NAME COLUMN IS AS WIDE AS THE NAMES. Buildings are called things
    // like 'Farm Agricultural Education Center', and a column sized for a room
    // number turned every one of them into three words and an ellipsis. See
    // [PinnedGrid.frozenWidthFor] - measured at the natural size so the fit
    // below is worked out against the sheet that will actually be drawn.
    final naturalName = PinnedGrid.frozenWidthFor(
      context,
      [for (final j in jobs) j.name, 'CAMPUS'],
      theme.textTheme.bodyMedium,
      min: gridMetric(context, 210),
      max: gridMetric(context, 420),
    );

    final zoom = _fit
        ? gridFitZoom(
            natural: naturalName + gridMetric(context, 92) * years.length,
            available: available - 8,
          )
        : _zoom;

    // The reader's display scale, and then the reader's own zoom on top of it
    // - see [LifecycleYearGrid] for why those are two different questions.
    final yearColumn = gridMetric(context, 92) * zoom;
    // iPhone: a building's name on two lines, the rows tall enough for
    // them - in the third of the width the name column gets, one line cut
    // every name to its first word.
    final phone = isPhone(context);
    final rowHeight = gridMetric(context, phone ? 50 : 30) * zoom;
    final nameColumn = naturalName * zoom;
    final headHeight = gridMetric(context, 26) * zoom;
    final barRow = gridMetric(context, 46) * zoom;
    final thisYear = campus.asOf.year;
    final peak = campus.peakYear;

    final zoomed = zoomedTextTheme(theme, zoom);
    final headStyle = zoomed.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // A Wrap rather than a Row with a Spacer - see the same header on the
        // building's own plan. The heading and two controls do not fit a
        // half-width window at 130% text, and the answer is another line
        // rather than a control off the edge.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: gridMetric(context, 12),
          runSpacing: gridMetric(context, 4),
          children: [
            Text(
              'REPLACEMENT YEAR, ACROSS THE CAMPUS',
              style: headStyle?.copyWith(fontWeight: FontWeight.bold),
            ),
            // Wrapped too, so on an iPhone the zoom buttons drop under the
            // Cycle picker rather than off the edge.
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: gridMetric(context, 12),
              runSpacing: gridMetric(context, 4),
              children: [
                ?widget.headerAction,
                GridZoomControls(
                  keyPrefix: 'campus',
                  zoom: zoom,
                  fitted: _fit,
                  onChanged: (z) => setState(() {
                    _zoom = z;
                    _fit = false;
                  }),
                  onFit: () => setState(() {
                    if (_fit) _zoom = zoom;
                    _fit = !_fit;
                  }),
                ),
              ],
            ),
          ],
        ),
        SizedBox(height: gridMetric(context, 4)),
        Text(
          'What each building has falling due in each year, and the campus '
          'total under it. The bar shows that total against the worst year on '
          'the sheet. That\'s the year a phased plan is there to flatten.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        SizedBox(height: gridMetric(context, 8)),
        PinnedGrid(
          frozenWidth: nameColumn,
          // iPhone: nearly half the width for the names, on two lines.
          maxFrozenShare: phone ? 0.46 : 0.34,
          headerHeight: headHeight,
          bodyWidth: yearColumn * years.length,
          bodyHeight: rowHeight * (jobs.length + 1) + barRow,
          corner: Align(
            alignment: Alignment.bottomLeft,
            child: Text('BUILDING', style: headStyle),
          ),
          header: Row(
            children: [
              for (final y in years)
                SizedBox(
                  width: yearColumn,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Text(
                      '$y',
                      style: headStyle?.copyWith(
                        fontWeight: y == thisYear
                            ? FontWeight.bold
                            : FontWeight.normal,
                        color: y == thisYear
                            ? theme.colorScheme.onSurface
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          frozen: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final j in jobs)
                SizedBox(
                  height: rowHeight,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      // Clear of the frame's own edge, so a name never runs
                      // under the bar the cells beside it are scrolled with.
                      padding: const EdgeInsets.only(right: 12),
                      child: Tooltip(
                        // A name too long even for the widened column still
                        // says itself in full on hover.
                        message: j.name,
                        child: Text(
                          j.name,
                          maxLines: phone ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: zoomed.bodyMedium,
                        ),
                      ),
                    ),
                  ),
                ),
              SizedBox(
                height: rowHeight,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'CAMPUS',
                    style: zoomed.labelMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: barRow,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Text(
                    'against ${formatLifecycleMoney(peak, campus.currency)}',
                    style: zoomed.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          ),
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final j in jobs)
                SizedBox(
                  height: rowHeight,
                  child: Row(
                    children: [
                      for (final y in years)
                        _MoneyCell(
                          width: yearColumn,
                          height: rowHeight,
                          money: campus.costIn(j, y),
                          year: y,
                          asOf: campus.asOf,
                          currency: campus.currency,
                          tooltip: '${j.name} - $y',
                          label: zoomed.labelMedium,
                          // DOUBLE-CLICK GOES TO THE PLAN BEHIND THE FIGURE.
                          //
                          // A cell is one building in one year, which is
                          // exactly the row of that building's replacement
                          // plan - so the figure opens the plan it came from.
                          // Double rather than single: this closes the campus
                          // and swaps the open job, which is far too big a
                          // move for a stray click on a grid somebody is
                          // reading across.
                          onOpen: widget.onOpenJob == null
                              ? null
                              : () => widget.onOpenJob!(j.path),
                          openLabel: j.name,
                        ),
                    ],
                  ),
                ),
              // THE LINE THE BUDGET IS ACTUALLY SET FROM.
              SizedBox(
                height: rowHeight,
                child: Row(
                  children: [
                    for (final y in years)
                      _MoneyCell(
                        width: yearColumn,
                        height: rowHeight,
                        money: campus.totalIn(y),
                        year: y,
                        asOf: campus.asOf,
                        currency: campus.currency,
                        bold: true,
                        tooltip: 'The whole campus in $y',
                        label: zoomed.labelMedium,
                      ),
                  ],
                ),
              ),
              // THE SAME NUMBERS AS A SHAPE. A row of figures says what each
              // year costs; it does not say which year is twice the one beside
              // it, and that is the only thing a phased plan is trying to fix.
              SizedBox(
                height: barRow,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final y in years)
                      _YearBar(
                        width: yearColumn,
                        height: barRow,
                        money: campus.totalIn(y),
                        peak: peak,
                        year: y,
                        asOf: campus.asOf,
                        currency: campus.currency,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One building's money in one year.
///
/// Colored on the same ramp the building sheets use, read against TODAY: a
/// year already gone is red because that money is late, and a year twenty
/// years out is green because it is somebody else's problem yet.
class _MoneyCell extends StatelessWidget {
  final double width, height, money;
  final int year;
  final DateTime asOf;
  final String currency;
  final String tooltip;
  final bool bold;

  /// The type the money is set in, handed down rather than read off the theme:
  /// the calendar on screen zooms, and the figure has to move with the box it
  /// is in. Null takes the theme's own - the flat sheet a picture is made from
  /// does not zoom.
  final TextStyle? label;

  /// Double-clicked: opens the building this figure belongs to, on its own
  /// replacement plan. Null on the campus total row, which is not any one
  /// building, and on the flat export sheet, which is a picture.
  final VoidCallback? onOpen;

  /// What that would open, for the tooltip. A gesture nothing announces is a
  /// gesture nobody uses.
  final String openLabel;

  const _MoneyCell({
    required this.width,
    required this.height,
    required this.money,
    required this.year,
    required this.asOf,
    required this.currency,
    required this.tooltip,
    this.bold = false,
    this.label,
    this.onOpen,
    this.openLabel = '',
  });

  @override
  Widget build(BuildContext context) {
    if (money <= 0) return SizedBox(width: width, height: height);
    final theme = Theme.of(context);
    final timing = timingFor(
      yearsRemaining: (year - asOf.year).toDouble(),
      lifeYears: kDefaultEquipmentLifeYears,
    );

    final cell = Container(
      width: width - 2,
      height: height - 2,
      margin: const EdgeInsets.only(right: 2, bottom: 2),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: equipmentTimingFill(context, timing),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Text(
        formatLifecycleMoney(money, currency),
        overflow: TextOverflow.ellipsis,
        style: (label ?? theme.textTheme.labelMedium)?.copyWith(
          color: equipmentTimingColor(context, timing),
          fontWeight: bold ? FontWeight.bold : null,
        ),
      ),
    );

    return Tooltip(
      message: [
        tooltip,
        formatLifecycleMoney(money, currency),
        if (onOpen != null)
          'Double-click to open '
              '${openLabel.isEmpty ? 'this building' : openLabel} on its '
              'replacement plan',
      ].join('\n'),
      child: onOpen == null
          ? cell
          : MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                key: ValueKey('campus_cell_${openLabel}_$year'),
                behavior: HitTestBehavior.opaque,
                onDoubleTap: onOpen,
                child: cell,
              ),
            ),
    );
  }
}

/// One year of the campus total, as a bar against the worst year on the sheet.
class _YearBar extends StatelessWidget {
  final double width, height, money, peak;
  final int year;
  final DateTime asOf;
  final String currency;

  const _YearBar({
    required this.width,
    required this.height,
    required this.money,
    required this.peak,
    required this.year,
    required this.asOf,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    if (money <= 0 || peak <= 0) return SizedBox(width: width, height: height);
    final timing = timingFor(
      yearsRemaining: (year - asOf.year).toDouble(),
      lifeYears: kDefaultEquipmentLifeYears,
    );
    // A floor of three pixels: a year that is one per cent of the worst one is
    // still a year with money in it, and a bar of nothing says there is none.
    final tall = (height - 8) * (money / peak);

    return Tooltip(
      message: '$year: ${formatLifecycleMoney(money, currency)}',
      child: SizedBox(
        width: width,
        height: height,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            width: width * 0.55,
            height: tall < 3 ? 3 : tall,
            margin: const EdgeInsets.only(bottom: 4),
            decoration: BoxDecoration(
              color: equipmentTimingFill(context, timing, alpha: 0.9),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// THE WHOLE CAMPUS CALENDAR AT ITS FULL SIZE, for a picture of it.
///
/// [_CampusGrid] is the version for reading: it scrolls in its own frame with
/// the building names and the year headings pinned, and a photograph of that
/// is a photograph of the frame - four buildings and six years of an estate of
/// eleven. This is the same sheet laid out flat, nothing scrolling and nothing
/// clipped, with its own heading and figures so it can be understood in a
/// document that has no app around it.
///
/// The cells and the bars are the SAME widgets the screen draws, so the
/// picture cannot come out saying something the sheet does not.
class CampusPlanSheet extends StatelessWidget {
  final CampusLifecycle campus;

  /// Whether each building is opened out into a line per room, or is the one
  /// row carrying the whole job's figures.
  ///
  /// False is how this sheet has always been pictured, and is the one a budget
  /// meeting wants: eleven buildings, one line each, and the campus total
  /// under them. True is the copy somebody takes back to a building to say
  /// WHICH rooms are the years that hurt - the same question the building's
  /// own plan answers, asked across the estate.
  final bool expanded;

  const CampusPlanSheet({
    super.key,
    required this.campus,
    this.expanded = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // EVERY YEAR, not the window the screen uses - see [CampusLifecycle.years]
    // for why the on-screen grid caps its own and a picture must not.
    final years = campus.allYears;
    final jobs = campus.ok;
    final currency = campus.currency;
    final thisYear = campus.asOf.year;
    final peak = campus.peakYear;

    final yearColumn = gridMetric(context, 92);
    final rowHeight = gridMetric(context, 30);
    final nameColumn = gridMetric(context, 210);
    final barRow = gridMetric(context, 46);

    final headStyle = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Material(
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Campus refresh plan', style: theme.textTheme.titleLarge),
            // WHAT THIS PICTURE IS DRAWN ON, when it is not drawn on the
            // record. A photographed what-if that does not say it is one is
            // the single most dangerous thing this screen can produce: it
            // looks exactly like the plan and is not. Under the title, in the
            // ink the control uses, before any figure it explains.
            if (campus.assumedLifeYears != null) ...[
              const SizedBox(height: 4),
              Text(
                assumedCycleNote(campus.assumedLifeYears),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.tertiary,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
            const SizedBox(height: 2),
            Text(
              'As of ${formatEquipmentDate(campus.asOf)}  ·  '
              '${jobs.length} building${jobs.length == 1 ? '' : 's'}  ·  '
              '${campus.rooms} room${campus.rooms == 1 ? '' : 's'}  ·  '
              '${campus.items.length} item'
              '${campus.items.length == 1 ? '' : 's'}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 28,
              runSpacing: 6,
              children: [
                if (campus.toReplaceCount > 0)
                  _SheetFigure(
                    label: 'Recommended now',
                    value: formatEquipmentBand(
                      campus.toReplaceCount,
                      campus.toReplaceCost,
                      currency,
                    ),
                    color: equipmentConditionColor(
                      context,
                      campus.overdueCost > 0
                          ? EquipmentCondition.overdue
                          : EquipmentCondition.aging,
                    ),
                  ),
                if (campus.overdueCost > 0)
                  _SheetFigure(
                    label: 'Past its life today',
                    value: formatLifecycleMoney(campus.overdueCost, currency),
                    color: equipmentConditionColor(
                      context,
                      EquipmentCondition.overdue,
                    ),
                  ),
                if (peak > 0)
                  _SheetFigure(
                    label: 'Worst single year',
                    value: formatLifecycleMoney(peak, currency),
                  ),
                _SheetFigure(
                  label: 'Everything, whatever its age',
                  value: formatEquipmentBand(
                    campus.items.length,
                    campus.refreshCost,
                    currency,
                  ),
                ),
              ],
            ),
            if (campus.undated > 0) ...[
              const SizedBox(height: 6),
              Text(
                '${campus.undated} item${campus.undated == 1 ? '' : 's'} '
                'across the campus have no install date, so they don\'t fall due in '
                'any year on this sheet and aren\'t in any of the figures above.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 12),
            const EquipmentTimingKey(),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SizedBox(
                  width: nameColumn,
                  child: Text('BUILDING', style: headStyle),
                ),
                for (final y in years)
                  SizedBox(
                    width: yearColumn,
                    child: Center(
                      child: Text(
                        '$y',
                        style: headStyle?.copyWith(
                          fontWeight: y == thisYear
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: y == thisYear
                              ? theme.colorScheme.onSurface
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Divider(height: 1, color: theme.colorScheme.outlineVariant),
            const SizedBox(height: 2),
            // EVERY OTHER BUILDING WASHED. The calendar is seventy years
            // across on an estate with anything old on it, and a row is read
            // by running a finger from the name on the left to a figure four
            // feet to the right - on paper, with no pointer to follow. The
            // wash is what a ruled ledger did about that.
            for (final (i, job) in jobs.indexed)
              SheetBand(
                // The building AND its rooms under one wash. Shading a room at
                // a time would cut a building of six rooms into six buildings
                // of one - the same reason the building's own plan bands a
                // room at a time rather than a line at a time.
                shaded: i.isOdd,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: nameColumn,
                          height: rowHeight,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Text(
                                job.name,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          ),
                        ),
                        for (final y in years)
                          _MoneyCell(
                            width: yearColumn,
                            height: rowHeight,
                            money: campus.costIn(job, y),
                            year: y,
                            asOf: campus.asOf,
                            currency: currency,
                            tooltip: '${job.name} - $y',
                          ),
                      ],
                    ),
                    // WHICH ROOMS THE BUILDING'S BAD YEAR IS. The row above
                    // says a building needs $80k in 2031 and does not say
                    // whether that is one lecture hall or twelve seminar
                    // rooms - which is the first thing anybody asks, and the
                    // difference between a plan that can be phased and one
                    // that cannot.
                    if (expanded)
                      for (final room in job.lifecycle?.rooms ?? const [])
                        Row(
                          children: [
                            SizedBox(
                              width: nameColumn,
                              height: rowHeight,
                              child: Padding(
                                // Indented under the building it belongs to,
                                // exactly as a due-date line is indented under
                                // its room on the building's own plan.
                                padding: const EdgeInsets.only(
                                  left: 12,
                                  right: 8,
                                ),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    room.roomName,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color:
                                          theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            for (final y in years)
                              _MoneyCell(
                                width: yearColumn,
                                height: rowHeight,
                                money: room.costDueIn(y),
                                year: y,
                                asOf: campus.asOf,
                                currency: currency,
                                tooltip: '${job.name} - ${room.roomName} - $y',
                              ),
                          ],
                        ),
                  ],
                ),
              ),
            // THE LINE THE BUDGET IS ACTUALLY SET FROM, and the same figures
            // as a shape under it: a row of numbers says what each year costs
            // and does not say which year is twice the one beside it.
            Row(
              children: [
                SizedBox(
                  width: nameColumn,
                  height: rowHeight,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'CAMPUS',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                for (final y in years)
                  _MoneyCell(
                    width: yearColumn,
                    height: rowHeight,
                    money: campus.totalIn(y),
                    year: y,
                    asOf: campus.asOf,
                    currency: currency,
                    bold: true,
                    tooltip: 'The whole campus in $y',
                  ),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SizedBox(
                  width: nameColumn,
                  height: barRow,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Text(
                      'against ${formatLifecycleMoney(peak, currency)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                for (final y in years)
                  _YearBar(
                    width: yearColumn,
                    height: barRow,
                    money: campus.totalIn(y),
                    peak: peak,
                    year: y,
                    asOf: campus.asOf,
                    currency: currency,
                  ),
              ],
            ),
            // A JOB THAT COULD NOT BE READ IS STILL ON THE PICTURE. The whole
            // value of the sheet is that the total is complete, and a picture
            // that quietly leaves out the building nobody could open is a
            // picture that overstates how complete it is.
            if (campus.failed.isNotEmpty) ...[
              const SizedBox(height: 14),
              Text(
                'COULD NOT BE READ',
                style: theme.textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              for (final job in campus.failed)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    '${job.name} - ${job.error}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: errorTextOn(
                        theme.colorScheme,
                        theme.colorScheme.surface,
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One figure in a sheet's heading block: the screen's [_Figure] with no
/// interaction behind it.
class _SheetFigure extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;

  const _SheetFigure({required this.label, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(value, style: theme.textTheme.titleMedium?.copyWith(color: color)),
      ],
    );
  }
}

/// The jobs on the sheet, with what each one is asking for and a way off.
class _JobList extends StatelessWidget {
  final CampusLifecycle campus;
  final ValueChanged<String> onRemove;

  /// Opens one of them as the job it is - see [_CampusViewState._openJob].
  final ValueChanged<String> onOpen;

  /// Types rooms into one of them - see [_CampusViewState._manualRooms].
  final void Function(String path, String name) onManualRooms;

  /// The rows that are single rooms, which have no line items to add.
  final Set<String> roomFiles;

  const _JobList({
    required this.campus,
    required this.onRemove,
    required this.onOpen,
    required this.onManualRooms,
    this.roomFiles = const {},
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'ON THIS CAMPUS',
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        for (final j in campus.jobs)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(j.name, style: theme.textTheme.titleSmall),
                      Text(
                        j.error.isNotEmpty
                            ? j.error
                            : [
                                '${j.rooms} room${j.rooms == 1 ? '' : 's'}',
                                if (j.lifecycle!.toReplaceCount > 0)
                                  'now: ${formatEquipmentBand(
                                    j.lifecycle!.toReplaceCount,
                                    j.lifecycle!.toReplaceCost,
                                    campus.currency,
                                  )}',
                                'everything: '
                                    '${formatLifecycleMoney(
                                  j.lifecycle!.refreshCost,
                                  campus.currency,
                                )}',
                                path.basename(j.path),
                              ].join('  ·  '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: j.error.isEmpty
                              ? theme.colorScheme.onSurfaceVariant
                              : errorTextOn(
                                  theme.colorScheme,
                                  theme.scaffoldBackgroundColor,
                                ),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                // The way from the overview into the job it is about. Only
                // on a job that could be read - a file that failed to open
                // as a campus entry will not open as a project either.
                if (j.error.isEmpty && !roomFiles.contains(j.path))
                  IconButton(
                    key: ValueKey('campus_rooms_${path.basename(j.path)}'),
                    tooltip: 'Rooms with no config: add them to this building '
                        'so they\'re on the plan',
                    icon: const Icon(Icons.add_home_outlined, size: 18),
                    onPressed: () => onManualRooms(j.path, j.name),
                  ),
                if (j.error.isEmpty)
                  TextButton.icon(
                    key: ValueKey('campus_open_${path.basename(j.path)}'),
                    onPressed: () => onOpen(j.path),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('Open'),
                  ),
                IconButton(
                  key: ValueKey('campus_remove_${path.basename(j.path)}'),
                  tooltip: 'Take it off the campus (the file is untouched)',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => onRemove(j.path),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

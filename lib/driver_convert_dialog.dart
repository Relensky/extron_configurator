import 'dart:io';

import 'package:file_picker/file_picker.dart' show FileType;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;

import 'app_logger.dart';
import 'app_state.dart';
import 'driver_convert.dart';
import 'file_dialogs.dart';

/// Converts an Extron .pkp driver to a Python module (with its manual PDF),
/// or builds a driver's own script, edited, into a new .pkp. See
/// driver_convert.dart.
///
/// [onUseModule] gets the config `module` value when "Use for this device"
/// is pressed after a .pkp is converted into the modules folder.
Future<void> showDriverConvertDialog(
  BuildContext context,
  AppStateProvider provider, {
  String currentModule = '',
  void Function(String module)? onUseModule,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _DriverConvertDialog(
        provider: provider,
        currentModule: currentModule,
        onUseModule: onUseModule,
      ),
    );

enum _Way { toPython, toPkp }

class _DriverConvertDialog extends StatefulWidget {
  final AppStateProvider provider;
  final String currentModule;
  final void Function(String module)? onUseModule;

  const _DriverConvertDialog({
    required this.provider,
    required this.currentModule,
    this.onUseModule,
  });

  @override
  State<_DriverConvertDialog> createState() => _DriverConvertDialogState();
}

class _DriverConvertDialogState extends State<_DriverConvertDialog> {
  _Way _way = _Way.toPython;
  bool _busy = false;
  final List<String> _log = [];
  final ScrollController _logScroll = ScrollController();
  DriverTools? _tools;

  // .pkp to Python.
  String _pkp = '';
  late String _moduleDir;
  late String _manualDir;

  /// Config `module` values of the modules just saved into the modules
  /// folder, for "Use for this device".
  List<String> _saved = const [];

  // Driver script to .pkp.
  String _py = '';
  String _donor = '';
  String _outDir = '';

  /// The user picked [_outDir]; otherwise it is filled in from the original.
  bool _outChosen = false;
  List<String> _donorScripts = const [];
  String? _script;
  final TextEditingController _tag = TextEditingController(text: 'Custom');
  // Blank keeps the original driver's.
  final TextEditingController _vendor = TextEditingController();

  AppStateProvider get _provider => widget.provider;

  @override
  void initState() {
    super.initState();
    _moduleDir = _provider.effectiveModulesPath;
    _manualDir = _provider.effectiveDocumentationPath;
  }

  @override
  void dispose() {
    _logScroll.dispose();
    _tag.dispose();
    _vendor.dispose();
    super.dispose();
  }

  void _say(Iterable<String> lines) {
    if (!mounted) return;
    setState(() => _log.addAll(lines));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logScroll.hasClients) {
        _logScroll.jumpTo(_logScroll.position.maxScrollExtent);
      }
    });
  }

  /// The converter, unpacked, with a Python to run it; null (said why) when
  /// there is none.
  Future<DriverTools?> _getTools() async {
    if (_tools != null) return _tools;
    final python = await findPython();
    if (python == null) {
      _say([noPythonMessage]);
      return null;
    }
    try {
      final dir = await prepareDriverTools();
      return _tools = DriverTools(dir, python);
    } catch (e, stack) {
      AppLogger.logError('Driver conversion: could not unpack the converter',
          e, stack);
      _say(['The converter couldn\'t be unpacked: $e']);
      return null;
    }
  }

  Future<void> _pickPkp(void Function(String) set,
      {String? initialDirectory}) async {
    final r = await pickFilesCompat(
      dialogTitle: 'Extron driver',
      initialDirectory: initialDirectory,
      type: FileType.custom,
      allowedExtensions: ['pkp'],
    );
    final p = r?.files.single.path;
    if (p != null) set(p);
  }

  Future<void> _pickFolder(String current, void Function(String) set) async {
    final p = await getDirectoryPathCompat(
      initialDirectory: current.isEmpty ? null : current,
    );
    if (p != null) setState(() => set(p));
  }

  Future<void> _pickPy() async {
    final r = await pickFilesCompat(
      dialogTitle: 'Driver script',
      initialDirectory: _py.isNotEmpty
          ? path.dirname(_py)
          : _outDir.isNotEmpty
              ? _outDir
              : documentsDir(),
      type: FileType.custom,
      allowedExtensions: ['py'],
    );
    final p = r?.files.single.path;
    if (p == null) return;
    setState(() {
      _py = p;
      _script = pickScriptKey(_donorScripts, p) ?? _script;
    });
  }

  /// Reads the original driver's scripts, so the right one is replaced.
  Future<void> _setDonor(String donor) async {
    setState(() {
      _donor = donor;
      _donorScripts = const [];
      _script = null;
      _busy = true;
    });
    final tools = await _getTools();
    if (tools == null) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    final (info, run) = await tools.describe(donor);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _donorScripts = info?.scripts ?? const [];
      _script = pickScriptKey(_donorScripts, _py);
      if (!_outChosen) {
        _outDir = newDriverFolder(donor, elsewhere: documentsDir());
      }
    });
    if (info == null) {
      _say(['${path.basename(donor)} couldn\'t be read.', ...run.lines]);
    } else if (_donorScripts.isEmpty) {
      _say(['${path.basename(donor)} has no Python script to replace.']);
    }
  }

  /// Saves the original's script where the user says, to edit, and picks it.
  Future<void> _extract() async {
    final script = _script;
    if (script == null) return;
    final p = await saveFileCompat(
      fileName: '${path.basenameWithoutExtension(_donor)}_script.py',
      dialogTitle: 'Save the driver\'s script as',
      initialDirectory: _outDir.isNotEmpty ? _outDir : documentsDir(),
      type: FileType.custom,
      allowedExtensions: ['py'],
    );
    if (p == null) return;
    final outPy = p.toLowerCase().endsWith('.py') ? p : '$p.py';
    setState(() {
      _busy = true;
      _log.clear();
    });
    try {
      final tools = await _getTools();
      if (tools == null) return;
      final result = await extractDriverScript(tools,
          donor: _donor, script: script, outPy: outPy);
      _say(result.log);
      if (!result.ok) return;
      try {
        await _save(result);
      } finally {
        await result.discard();
      }
      if (mounted && File(outPy).existsSync()) setState(() => _py = outPy);
    } catch (e, stack) {
      AppLogger.logError('Driver script extract failed', e, stack);
      _say(['Stopped: $e']);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool get _ready => switch (_way) {
        _Way.toPython =>
          _pkp.isNotEmpty && _moduleDir.isNotEmpty && _manualDir.isNotEmpty,
        _Way.toPkp => _py.isNotEmpty &&
            _donor.isNotEmpty &&
            _script != null &&
            _outDir.isNotEmpty &&
            _tag.text.trim().isNotEmpty,
      };

  Future<void> _convert() async {
    setState(() {
      _busy = true;
      _log.clear();
      _saved = const [];
    });
    try {
      final tools = await _getTools();
      if (tools == null) return;
      final result = _way == _Way.toPython
          ? await convertPkpToPython(tools,
              pkp: _pkp, moduleDir: _moduleDir, manualDir: _manualDir)
          : await convertPythonToPkp(tools,
              py: _py,
              donor: _donor,
              script: _script!,
              outDir: _outDir,
              tag: _tag.text.trim(),
              manufacturer: _vendor.text.trim(),
              avoid: [?gcDriverLibrary()]);
      _say(result.log);
      if (!result.ok) return;
      try {
        await _save(result);
      } finally {
        await result.discard();
      }
    } catch (e, stack) {
      AppLogger.logError('Driver conversion failed', e, stack);
      _say(['Stopped: $e']);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Asks before replacing anything, then saves.
  Future<void> _save(Conversion result) async {
    final replacing = [
      for (final f in result.files)
        if (f.replaces) f.to,
    ];
    if (replacing.isNotEmpty && mounted) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Replace ${replacing.length} '
              'file${replacing.length == 1 ? '' : 's'}?'),
          content: SizedBox(
            width: 560,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final p in replacing) SelectableText(p),
                const SizedBox(height: 12),
                Text('A copy of each is kept in ${driverBackupDir()}.'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (yes != true) {
        _say(['Nothing was saved.']);
        return;
      }
    }
    final written =
        await installConverted(result.files, backupDir: driverBackupDir());
    final unchanged = result.files.length - written.length;
    _say([
      for (final p in written) 'Saved $p',
      if (unchanged > 0)
        '$unchanged file${unchanged == 1 ? ' was' : 's were'} already the same.',
    ]);
    AppLogger.logInfo('Driver conversion saved: ${written.join(', ')}');
    // Another driver build takes the next unused number by itself.
    if (_way != _Way.toPython) return;
    // The new module in the dropdowns, and ready to pick.
    final modulesPath = _provider.effectiveModulesPath;
    final values = [
      for (final s in result.modules)
        moduleValueFor(path.join(_moduleDir, '$s.py'), modulesPath),
    ].whereType<String>().toList();
    if (values.isNotEmpty) await _provider.reloadModules();
    if (!mounted) return;
    setState(() => _saved = values);
    if (values.isEmpty) {
      _say(['These are outside the Python Modules folder, so the app '
          'doesn\'t offer them on this page.']);
    }
  }

  Future<void> _use() async {
    final module = _saved.length == 1
        ? _saved.single
        : await showDialog<String>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: const Text('Which module?'),
              children: [
                for (final m in _saved)
                  SimpleDialogOption(
                    onPressed: () => Navigator.of(ctx).pop(m),
                    child: Text(m),
                  ),
              ],
            ),
          );
    if (module == null || !mounted) return;
    widget.onUseModule?.call(module);
    Navigator.of(context).pop();
  }

  Widget _pathRow(String label, String value, String button,
      VoidCallback? onPressed, {Key? key}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: label,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              child: Text(
                value.isEmpty ? 'Not chosen' : value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            key: key,
            onPressed: _busy ? null : onPressed,
            child: Text(button),
          ),
        ],
      ),
    );
  }

  List<Widget> _toPythonFields() => [
        _pathRow('Extron driver (.pkp)', _pkp, 'Pick...',
            key: const ValueKey('driver_convert_pick_pkp'),
            () => _pickPkp((p) => setState(() => _pkp = p))),
        _pathRow('Save the Python module to', _moduleDir, 'Change...',
            () => _pickFolder(_moduleDir, (p) => _moduleDir = p)),
        _pathRow('Save the manual PDF to', _manualDir, 'Change...',
            () => _pickFolder(_manualDir, (p) => _manualDir = p)),
      ];

  List<Widget> _toPkpFields() => [
        _pathRow('Original driver (.pkp)', _donor, 'Pick...',
            key: const ValueKey('driver_convert_pick_donor'),
            () => _pickPkp(_setDonor,
                initialDirectory: _donor.isEmpty ? null : path.dirname(_donor))),
        if (_donorScripts.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: DropdownButtonFormField<String>(
              initialValue: _script,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Script it replaces',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: [
                for (final k in _donorScripts)
                  DropdownMenuItem(value: k, child: Text(k)),
              ],
              onChanged: _busy ? null : (v) => setState(() => _script = v),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey('driver_convert_extract'),
              icon: const Icon(Icons.file_download_outlined, size: 18),
              label: const Text('Save its script to edit...'),
              onPressed: _busy || _script == null ? null : _extract,
            ),
          ),
        ),
        _pathRow('Edited driver script (.py)', _py, 'Pick...', _pickPy),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            key: const ValueKey('driver_convert_tag'),
            controller: _tag,
            enabled: !_busy,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Added to each model name',
              helperText: 'IN1608 xi becomes "IN1608 xi Custom", so nobody '
                  'mistakes it for the original.',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(
            key: const ValueKey('driver_convert_vendor'),
            controller: _vendor,
            enabled: !_busy,
            decoration: const InputDecoration(
              labelText: 'Vendor (manufacturer)',
              helperText: 'The maker Global Configurator lists it under. '
                  'Leave blank to keep the original driver\'s.',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        _pathRow('Save the new driver in', _outDir, 'Change...',
            key: const ValueKey('driver_convert_pick_out'),
            _donor.isEmpty
                ? null
                : () => _pickFolder(_outDir, (p) {
                      _outDir = p;
                      _outChosen = true;
                    })),
      ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey('driver_convert_dialog'),
      title: const Text('Convert driver'),
      content: SizedBox(
        width: 760,
        // Scrolls on a short window: the script way has more fields.
        child: SingleChildScrollView(
         child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<_Way>(
              segments: const [
                ButtonSegment(
                  value: _Way.toPython,
                  icon: Icon(Icons.arrow_forward),
                  label: Text('.pkp to Python module'),
                ),
                ButtonSegment(
                  value: _Way.toPkp,
                  icon: Icon(Icons.arrow_back),
                  label: Text('Driver script to .pkp'),
                ),
              ],
              selected: {_way},
              onSelectionChanged: _busy
                  ? null
                  : (s) => setState(() {
                        _way = s.first;
                        _log.clear();
                        _saved = const [];
                      }),
            ),
            const SizedBox(height: 14),
            ...(_way == _Way.toPython ? _toPythonFields() : _toPkpFields()),
            Text(
              _way == _Way.toPython
                  ? 'Makes a ControlScript module from the driver, and a PDF '
                      'of its commands with their values and qualifiers, laid '
                      'out like Extron\'s module sheets, under the module\'s '
                      'name so the Module manual button opens it. The comm '
                      'sheet that comes with the driver is saved beside it as '
                      '<module>_comm_sheet.pdf.'
                  : 'Makes a new driver from the original with your edited '
                      'copy of its own script (a ControlScript module can\'t '
                      'go into a .pkp). It gets a driver number that isn\'t used '
                      'here or in Global Configurator\'s library, the model '
                      'names above at version 1.0, and its manual PDF beside '
                      'it. The original stays as it is.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 240,
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                  borderRadius: BorderRadius.circular(4),
                ),
                padding: const EdgeInsets.all(8),
                child: _busy && _log.isEmpty
                    ? const Center(child: CircularProgressIndicator())
                    : SingleChildScrollView(
                        controller: _logScroll,
                        child: SelectableText(
                          _log.join('\n'),
                          key: const ValueKey('driver_convert_log'),
                          style: theme.textTheme.bodySmall
                              ?.copyWith(fontFamily: 'monospace'),
                        ),
                      ),
              ),
            ),
            if (_busy && _log.isNotEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: LinearProgressIndicator(),
              ),
          ],
         ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        if (_saved.isNotEmpty && widget.onUseModule != null)
          OutlinedButton(
            key: const ValueKey('driver_convert_use'),
            onPressed: _busy ? null : _use,
            child: const Text('Use for this device'),
          ),
        ElevatedButton(
          key: const ValueKey('driver_convert_run'),
          onPressed: _busy || !_ready ? null : _convert,
          child: const Text('Convert'),
        ),
      ],
    );
  }
}

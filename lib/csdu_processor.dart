import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:path/path.dart' as path;

/// ============================================================================
///  DEPLOY WITH CSDU: THE PROCESSOR SIDE
/// ============================================================================
///  Around each room's CSDU deployment:
///   * before: config.json and the WhereUsed sheet go to the processor's root
///     over SFTP (the program reads them when it starts, and the deployment
///     restarts it);
///   * after: once the program has had time to start, its program logs and
///     debug logs written since the deployment are pulled into the room's
///     build folder and scanned for errors.
///  The processor's address and admin password come from the room's entry in
///  processors.json, as for the dashboard and the config upload.
/// ============================================================================

/// The processors.json entry a room deploys to.
class ProcessorTarget {
  final String roomName;
  final String ip;
  final String password;
  const ProcessorTarget(this.roomName, this.ip, this.password);
}

/// A room name as processors.json and a build folder can both write it:
/// `BSS 108`, `bss-108` and `BSS_108` are all `BSS108`.
String processorKey(String s) =>
    s.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// The one processors.json entry named [room], or null when none or more
/// than one match: a guess about where files go is not made.
ProcessorTarget? processorForRoom(List<dynamic> processors, String room) {
  final key = processorKey(room);
  if (key.isEmpty) return null;
  final hits = [
    for (final p in processors)
      if (p is Map && processorKey('${p['roomName'] ?? ''}') == key) p,
  ];
  if (hits.length != 1) return null;
  final p = hits.single;
  final ip =
      '${p['ipAddress'] ?? p['ip'] ?? p['ip_address'] ?? p['address'] ?? p['host'] ?? ''}'
          .trim();
  return ProcessorTarget('${p['roomName']}', ip, '${p['password'] ?? ''}');
}

/// What goes to a processor's root before its room deploys: the room's
/// `upload_to_root/config.json`, and its WhereUsed sheet(s) — the room's own
/// in `upload_to_root`, else the template's in `base/assets/upload_to_root`.
class RootFiles {
  final String? config;
  final List<String> whereUsed;
  const RootFiles(this.config, this.whereUsed);

  List<String> get all => [?config, ...whereUsed];
}

RootFiles rootFilesFor(String builtRoomDir, String templateRoot) {
  List<String> whereUsedIn(String dir) {
    final d = Directory(dir);
    if (!d.existsSync()) return [];
    return [
      for (final f in d.listSync().whereType<File>())
        if (RegExp(r'whereused.*\.csv$', caseSensitive: false)
            .hasMatch(path.basename(f.path)))
          f.path,
    ]..sort();
  }

  final roomUp = path.join(builtRoomDir, 'upload_to_root');
  final config = File(path.join(roomUp, 'config.json'));
  var whereUsed = whereUsedIn(roomUp);
  if (whereUsed.isEmpty && templateRoot.isNotEmpty) {
    whereUsed =
        whereUsedIn(path.join(templateRoot, 'base', 'assets', 'upload_to_root'));
  }
  return RootFiles(config.existsSync() ? config.path : null, whereUsed);
}

/// [files] with [chosen] as its WhereUsed sheet, when one was chosen.
RootFiles withWhereUsed(RootFiles files, String? chosen) =>
    chosen == null ? files : RootFiles(files.config, [chosen]);

/// What a scan of the logs found.
class LogFindings {
  /// Distinct error lines, oldest first.
  final List<String> errors;

  /// How many distinct warning lines.
  final int warnings;

  /// Where the pulled logs were saved.
  final List<String> files;

  /// Why the logs could not be checked, when they could not.
  final String? problem;

  const LogFindings({
    this.errors = const [],
    this.warnings = 0,
    this.files = const [],
    this.problem,
  });

  bool get clean => problem == null && errors.isEmpty;

  String get summary {
    if (problem != null) return 'Logs not checked: $problem';
    final w = warnings == 0 ? '' : ', $warnings warning${warnings == 1 ? '' : 's'}';
    return errors.isEmpty
        ? 'Logs: no errors$w'
        : 'Logs: ${errors.length} error${errors.length == 1 ? '' : 's'}$w';
  }
}

// Errors in either log: a Python traceback or exception, a program-log line
// at ERROR or CRITICAL (`2026-12-04 10:55:09 ERROR root ...`), or a debug-log
// CSV row whose level column says error or critical.
final _errorPattern = RegExp(
  r'Traceback \(most recent call last\)|EXCEPTION|\b\w*Error:|'
  r'^\d{4}-\d{2}-\d{2}[ T][\d:.]+\s+(ERROR|CRITICAL)\b',
);
final _errorLevel = RegExp(
  r'^[^,]*,[^,]*,\s*(error|critical)\s*,',
  caseSensitive: false,
);
final _warningPattern =
    RegExp(r'\bWARNING\b|^[^,]*,[^,]*,\s*warning\s*,', caseSensitive: false);
final _stamp = RegExp(r'^(\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}:\d{2})');
final _csvRow = RegExp(r'^\d{4}-\d{2}-\d{2}[ T][\d:.]+,');
final _timePrefix = RegExp(r'^\d{4}-\d{2}-\d{2}[ T][\d:.]+\s+');

/// What one log line is, for showing it.
enum LogLineKind { error, warning, other }

/// [line] as [scanLogText] counts it.
LogLineKind logLineKind(String line) => _errorPattern.hasMatch(line) ||
        _errorLevel.hasMatch(line)
    ? LogLineKind.error
    : _warningPattern.hasMatch(line)
    ? LogLineKind.warning
    : LogLineKind.other;

/// A deployment's folder name: when it started, sorting by date
/// (`2026-12-04 11-38-29`).
String deploymentStamp(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} '
      '${two(t.hour)}-${two(t.minute)}-${two(t.second)}';
}

/// Scans [text] (a program log or a debug-log CSV) for errors and warnings.
/// Debug-log rows carry a time; with [since], rows before it are left out —
/// unless the newest row is far from [now], which means the processor's
/// clock disagrees with this PC's, and then the whole text counts.
LogFindings scanLogText(String text, {DateTime? since, DateTime? now}) {
  final lines = const LineSplitter().convert(text);
  DateTime? at(String l) {
    final m = _stamp.firstMatch(l);
    return m == null ? null : DateTime.tryParse(m.group(1)!.replaceFirst(' ', 'T'));
  }

  var filter = since != null;
  if (filter) {
    final newest = lines.map(at).whereType<DateTime>().fold<DateTime?>(
        null, (a, b) => a == null || b.isAfter(a) ? b : a);
    final ref = now ?? DateTime.now();
    if (newest == null || newest.difference(ref).abs() > const Duration(minutes: 15)) {
      filter = false;
    }
  }
  final errors = <String>{};
  final warnings = <String>{};
  for (final l in lines) {
    if (filter) {
      final t = at(l);
      if (t != null && t.isBefore(since!)) continue;
    }
    // The message without its time - and for a CSV row without its level and
    // source columns too, so a message logged twice (Print and Logger)
    // counts once.
    final key = (_csvRow.hasMatch(l)
            ? l.replaceFirst(RegExp(r'^[^,]*,[^,]*,[^,]*,'), '')
            : l.replaceFirst(_timePrefix, ''))
        .trim();
    // A program log's traceback header says nothing its last line
    // (`SomeError: ...`) does not.
    if (key.isEmpty || key == 'Traceback (most recent call last):') continue;
    if (_errorPattern.hasMatch(l) || _errorLevel.hasMatch(l)) {
      errors.add(key.length > 300 ? '${key.substring(0, 300)}...' : key);
    } else if (_warningPattern.hasMatch(l)) {
      warnings.add(key);
    }
  }
  return LogFindings(errors: errors.toList(), warnings: warnings.length);
}

/// SFTP to one processor, as the work around a deployment needs it. An
/// interface, so tests can stand in for the processor.
abstract class ProcessorFiles {
  /// Writes [localPath] to [remotePath] on [target].
  Future<void> upload(ProcessorTarget target, String localPath, String remotePath);

  /// Every file in [remoteDir] changed at or after [since], downloaded into
  /// [localDir]; returns the local paths.
  Future<List<String>> downloadChangedSince(
    ProcessorTarget target,
    String remoteDir,
    DateTime since,
    String localDir,
  );
}

/// [ProcessorFiles] over SFTP with dartssh2 (Extron: port 22022, admin).
class SftpProcessorFiles implements ProcessorFiles {
  final String username;
  final int port;
  final Duration timeout;
  const SftpProcessorFiles({
    this.username = 'admin',
    this.port = 22022,
    this.timeout = const Duration(seconds: 60),
  });

  Future<T> _with<T>(ProcessorTarget t, Future<T> Function(SftpClient) job) async {
    final client = SSHClient(
      await SSHSocket.connect(t.ip, port, timeout: const Duration(seconds: 10)),
      username: username,
      onPasswordRequest: () => t.password,
      onUserInfoRequest: (r) => r.prompts.map((_) => t.password).toList(),
    );
    try {
      final sftp = await client.sftp().timeout(timeout);
      return await job(sftp).timeout(timeout);
    } finally {
      client.close();
    }
  }

  @override
  Future<void> upload(ProcessorTarget target, String localPath, String remotePath) =>
      _with(target, (sftp) async {
        final bytes = await File(localPath).readAsBytes();
        try {
          await sftp.remove(remotePath);
        } catch (_) {}
        final f = await sftp.open(
          remotePath,
          mode: SftpFileOpenMode.create |
              SftpFileOpenMode.write |
              SftpFileOpenMode.truncate,
        );
        try {
          await f.writeBytes(bytes);
        } finally {
          await f.close();
        }
      });

  @override
  Future<List<String>> downloadChangedSince(
    ProcessorTarget target,
    String remoteDir,
    DateTime since,
    String localDir,
  ) =>
      _with(target, (sftp) async {
        final cut = since.millisecondsSinceEpoch ~/ 1000;
        List<SftpName> listed;
        try {
          listed = await sftp.listdir(remoteDir);
        } on SftpStatusError catch (e) {
          // A processor without debug logging has no /DebugLogs/ at all.
          if (e.code == SftpStatusCode.noSuchFile) return const [];
          rethrow;
        }
        final items = listed
            .where((i) =>
                i.filename != '.' &&
                i.filename != '..' &&
                (i.attr.modifyTime ?? 0) >= cut)
            .toList()
          ..sort((a, b) => a.filename.compareTo(b.filename));
        await Directory(localDir).create(recursive: true);
        final out = <String>[];
        for (final i in items) {
          final f = await sftp.open('${remoteDir.endsWith('/') ? remoteDir : '$remoteDir/'}${i.filename}');
          try {
            final local = path.join(localDir, i.filename);
            await File(local).writeAsBytes(await f.readBytes());
            out.add(local);
          } finally {
            await f.close();
          }
        }
        return out;
      });
}

/// Sends [files] to the root of [target]'s processor - the config.json with
/// [config], the WhereUsed sheet(s) with [whereUsed] - logging each through
/// [onLine]. A file asked for but missing from the build sends nothing.
/// Returns false (after saying why) on the first failure.
Future<bool> pushRootFiles(
  ProcessorFiles sftp,
  ProcessorTarget target,
  RootFiles files, {
  required void Function(String line) onLine,
  bool config = true,
  bool whereUsed = true,
}) async {
  if (config && files.config == null) {
    onLine('No upload_to_root/config.json in the build; nothing was sent');
    return false;
  }
  if (whereUsed && files.whereUsed.isEmpty) {
    onLine('No WhereUsed sheet in the build\'s upload_to_root or the '
        'template\'s base/assets/upload_to_root; nothing was sent');
    return false;
  }
  for (final f in [
    if (config) ?files.config,
    if (whereUsed) ...files.whereUsed,
  ]) {
    final remote = '/${path.basename(f)}';
    try {
      await sftp.upload(target, f, remote);
      onLine('Sent $remote to ${target.ip}');
    } catch (e) {
      onLine('Could not send $remote to ${target.ip}: $e');
      return false;
    }
  }
  return true;
}

/// Pulls [target]'s program logs and debug logs changed since [since] into
/// [logDir] and scans them. Never throws: a failure is the findings' problem.
Future<LogFindings> checkProcessorLogs(
  ProcessorFiles sftp,
  ProcessorTarget target,
  DateTime since,
  String logDir, {
  required void Function(String line) onLine,
}) async {
  final files = <String>[];
  final errors = <String>[];
  var warnings = 0;
  // A minute of slack for a processor clock a little behind this PC's.
  final from = since.subtract(const Duration(minutes: 1));
  for (final dir in ['/ProgramLogs/', '/DebugLogs/']) {
    List<String> got;
    try {
      got = await sftp.downloadChangedSince(target, dir, from, logDir);
    } catch (e) {
      return LogFindings(problem: 'could not read $dir from ${target.ip}: $e');
    }
    onLine('Pulled ${got.length} file${got.length == 1 ? '' : 's'} from $dir');
    for (final f in got) {
      files.add(f);
      String text;
      try {
        text = utf8.decode(await File(f).readAsBytes(), allowMalformed: true);
      } catch (_) {
        continue;
      }
      final r = scanLogText(text, since: since);
      for (final e in r.errors) {
        if (!errors.contains(e)) errors.add(e);
      }
      warnings += r.warnings;
    }
  }
  if (files.isEmpty) {
    return const LogFindings(
      problem: 'the processor wrote no program or debug log since the deployment',
    );
  }
  return LogFindings(errors: errors, warnings: warnings, files: files);
}

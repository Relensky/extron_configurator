import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'csdu_deploy.dart';

/// ============================================================================
///  DEPLOY WITH CSDU IN THE BACKGROUND
/// ============================================================================
///  Runs the CSDU helper (see csdu_deploy.dart) on a hidden Windows desktop.
///  CSDU and its file dialog then open there, so they never take the screen,
///  keyboard or mouse from the person at the PC, who can keep working while
///  the rooms go out.
///
///  CSDU runs one copy at a time. A CSDU open on the person's own desktop
///  would stop the hidden one from starting, so that is reported (exit 8)
///  rather than waited out. The hidden CSDU is closed when the queue ends,
///  except while a deployment may still be running in it.
///
///  Problems are also sent as Windows notifications ([notifyDesktop]), since
///  nobody is watching the dialog.
/// ============================================================================

/// Writes [kCsduBackgroundScript] to the temp folder (again when it changed)
/// and returns its path.
Future<String> writeCsduBackgroundScript() =>
    writeTempScript('rcb_csdu_background.ps1', kCsduBackgroundScript);

/// The helper's process on the hidden desktop, while one runs: stopping the
/// launcher alone would leave it watching CSDU.
int? _backgroundHelperPid;

/// Stops the helper of the room running in the background, if any. CSDU
/// itself is left alone: a deployment it has started finishes there.
void stopCsduBackgroundHelper() {
  final pid = _backgroundHelperPid;
  _backgroundHelperPid = null;
  if (pid != null) Process.killPid(pid);
}

/// A [CsduRunner] that runs the helper on the hidden desktop.
Future<int> runCsduDeployInBackground(
  String project, {
  required bool codeOnly,
  required bool dryRun,
  required void Function(String line) onLine,
  required void Function(Process process) started,
}) async {
  if (!Platform.isWindows) {
    onLine('RESULT 5 CSDU deploy needs Windows');
    return 5;
  }
  final helper = await writeCsduScript();
  final launcher = await writeCsduBackgroundScript();
  final process = await Process.start('powershell.exe', [
    '-NoProfile',
    '-NonInteractive',
    '-ExecutionPolicy',
    'Bypass',
    '-File',
    launcher,
    '-Helper',
    helper,
    '-Project',
    project,
    if (codeOnly) '-CodeOnly',
    if (dryRun) '-NoDeploy',
  ]);
  started(process);
  unawaited(process.stdin.close());
  void line(String l) {
    final pid = RegExp(r'^PID (\d+)$').firstMatch(l.trim());
    if (pid != null) {
      _backgroundHelperPid = int.parse(pid.group(1)!);
      return;
    }
    onLine(l);
  }

  final done = [
    for (final s in [process.stdout, process.stderr])
      s
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(line)
          .asFuture<void>(),
  ];
  final code = await process.exitCode;
  await Future.wait(done);
  _backgroundHelperPid = null;
  return code;
}

/// The process ids of every running CSDU process (empty off Windows).
Future<Set<int>> csduProcessIds() async {
  if (!Platform.isWindows) return {};
  try {
    final r = await Process.run('tasklist', [
      '/FO',
      'CSV',
      '/NH',
      '/FI',
      'IMAGENAME eq ControlScript Deployment Utility.exe',
    ]);
    return {
      for (final m in RegExp(r'^"[^"]*","(\d+)"', multiLine: true)
          .allMatches('${r.stdout}'))
        int.parse(m.group(1)!),
    };
  } catch (_) {
    return {};
  }
}

/// Closes the CSDU the background queue started: every CSDU process that is
/// not in [before] (the ones running before the queue). Returns how many
/// were stopped.
Future<int> closeBackgroundCsdu(Set<int> before) async {
  final ids = (await csduProcessIds()).difference(before);
  for (final id in ids) {
    Process.killPid(id);
  }
  return ids.length;
}

/// One running CSDU process.
class CsduProc {
  final int id;
  final DateTime? started;

  /// Has a window on the person's desktop (not the hidden one).
  final bool onDesktop;
  const CsduProc(this.id, {this.started, this.onDesktop = false});
}

/// The running CSDU processes, with when each started and whether it shows
/// on the desktop (empty off Windows or on error).
Future<List<CsduProc>> csduProcesses() async {
  if (!Platform.isWindows) return const [];
  try {
    final r = await Process.run('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      r"Get-Process -Name 'ControlScript Deployment Utility' -ErrorAction "
          r"SilentlyContinue | ForEach-Object { '{0}|{1}|{2}' -f $_.Id, "
          r"$_.StartTime.ToString('o'), [int]($_.MainWindowHandle -ne 0) }",
    ]);
    return parseCsduProcesses('${r.stdout}');
  } catch (_) {
    return const [];
  }
}

/// Reads [csduProcesses]' `id|start|window` lines.
List<CsduProc> parseCsduProcesses(String text) => [
      for (final l in const LineSplitter().convert(text))
        if (RegExp(r'^(\d+)\|([^|]*)\|([01])\s*$').firstMatch(l)
            case final m?)
          CsduProc(int.parse(m.group(1)!),
              started: DateTime.tryParse(m.group(2)!),
              onDesktop: m.group(3) == '1'),
    ];

/// "hidden since 3:44 PM, on your desktop since 9:02 AM".
String describeCsdu(List<CsduProc> procs) {
  String at(DateTime? t) {
    if (t == null) return '';
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return ' since $h:${t.minute.toString().padLeft(2, '0')} '
        '${t.hour < 12 ? 'AM' : 'PM'}';
  }

  // CSDU runs as several processes; the oldest says when it started.
  String group(bool desk, String name) {
    final g = procs.where((c) => c.onDesktop == desk).toList();
    if (g.isEmpty) return '';
    final first = g
        .map((c) => c.started)
        .whereType<DateTime>()
        .fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
    return '$name${at(first)}';
  }

  return [group(false, 'hidden'), group(true, 'on your desktop')]
      .where((x) => x.isNotEmpty)
      .join(', ');
}

/// Stops the CSDU processes [ids]; returns how many it asked to stop.
Future<int> killCsduProcesses(Iterable<int> ids) async {
  var n = 0;
  for (final id in ids) {
    if (Process.killPid(id)) n++;
  }
  return n;
}

/// Errors and warnings about CSDU in the Windows Application log since
/// [since]: crashes, hangs and .NET errors, one line each. Empty off Windows.
Future<List<String>> windowsCsduErrors(DateTime since) async {
  if (!Platform.isWindows) return const [];
  try {
    final r = await Process.run('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      "\$s = [DateTime]::Parse('${since.toIso8601String()}'); "
          r"Get-WinEvent -FilterHashtable @{LogName='Application'; "
          r"Level=1,2,3; StartTime=$s} -ErrorAction SilentlyContinue | "
          r"Where-Object { $_.Message -match 'ControlScript Deployment' } | "
          r"Select-Object -First 20 | ForEach-Object { '{0:HH:mm:ss} {1} "
          r"{2}: {3}' -f $_.TimeCreated, $_.ProviderName, $_.Id, "
          r"(($_.Message -split '\r?\n' | Where-Object { $_.Trim() } | "
          r"Select-Object -First 3) -join ' | ') }",
    ]);
    return const LineSplitter()
        .convert('${r.stdout}')
        .where((l) => l.trim().isNotEmpty)
        .toList();
  } catch (_) {
    return const [];
  }
}

/// Shows a Windows notification ([title], [body]); does nothing elsewhere
/// and never throws. Used for problems in a background deployment.
Future<void> notifyDesktop(String title, String body) async {
  if (!Platform.isWindows) return;
  try {
    await Process.run(
      'powershell.exe',
      [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-Command',
        kToastScript,
      ],
      environment: {'RCB_TOAST_TITLE': title, 'RCB_TOAST_BODY': body},
    );
  } catch (_) {}
}

/// Shows a toast from RCB_TOAST_TITLE / RCB_TOAST_BODY, under Windows
/// PowerShell's app id (registered on every Windows 10/11 PC).
const String kToastScript = r'''
$ErrorActionPreference = 'Stop'
[void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
$x = [Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent([Windows.UI.Notifications.ToastTemplateType]::ToastText02)
$t = $x.GetElementsByTagName('text')
[void]$t.Item(0).AppendChild($x.CreateTextNode($env:RCB_TOAST_TITLE))
[void]$t.Item(1).AppendChild($x.CreateTextNode($env:RCB_TOAST_BODY))
$n = New-Object Windows.UI.Notifications.ToastNotification $x
[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe').Show($n)
''';

/// Writes [text] to `%TEMP%\[name]` as UTF-8 with a BOM (so Windows
/// PowerShell 5 reads it as UTF-8), only when the bytes changed, and returns
/// its path.
Future<String> writeTempScript(String name, String text) async {
  final f = File(path.join(Directory.systemTemp.path, name));
  final bytes = [0xEF, 0xBB, 0xBF, ...utf8.encode(text)];
  if (!await f.exists() || !_same(await f.readAsBytes(), bytes)) {
    await f.writeAsBytes(bytes, flush: true);
  }
  return f.path;
}

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The background launcher. Same output and exit codes as the helper, plus
/// a `PID <n>` line and exit 8 when CSDU is open on the person's desktop.
const String kCsduBackgroundScript = r"""
# Runs the CSDU deploy helper on a hidden Windows desktop, so CSDU and its
# file dialog never take the screen, keyboard or mouse from the person at the
# PC. The helper's lines are relayed to stdout as they arrive, and this exits
# with the helper's exit code.
#
# Extra lines: PID <n> (the helper's process, so the caller can stop it).
# Extra exit code: 8 CSDU is open on the person's desktop. CSDU runs one copy
# at a time, so the hidden one could not start while that one is open.
param(
  [Parameter(Mandatory = $true)][string]$Helper,
  [Parameter(Mandatory = $true)][string]$Project,
  [switch]$CodeOnly,
  [switch]$NoDeploy,
  [string]$Desktop = 'RCB_CSDU'
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
function Out-Line([string]$s) { [Console]::Out.WriteLine($s); [Console]::Out.Flush() }
trap { Out-Line "RESULT 5 Background launcher error: $($_.Exception.Message)"; exit 5 }

# Windows on another desktop have no main window handle here, so a CSDU with
# one is open on the person's own desktop.
$open = @(Get-Process -Name 'ControlScript Deployment Utility' -ErrorAction SilentlyContinue |
    Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero })
if ($open.Count -gt 0) {
  Out-Line 'RESULT 8 CSDU is open on your desktop. Close it to deploy in the background, or turn off Run in the background.'
  exit 8
}

Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class RcbHidden {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  struct SI { public int cb; public string r; public string desk; public string title; public int x, y, w, h, cx, cy, fill, flags; public short show, r2; public IntPtr r3, i, o, e; }
  [StructLayout(LayoutKind.Sequential)] struct PI { public IntPtr hp, ht; public int pid, tid; }
  [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
  static extern IntPtr CreateDesktop(string name, IntPtr dev, IntPtr mode, int flags, uint access, IntPtr sa);
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
  static extern bool CreateProcess(string app, string cmd, IntPtr pa, IntPtr ta, bool inherit, int flags, IntPtr env, string dir, ref SI si, out PI pi);
  [DllImport("kernel32.dll")] static extern uint WaitForSingleObject(IntPtr h, uint ms);
  [DllImport("kernel32.dll")] static extern bool GetExitCodeProcess(IntPtr h, out uint code);
  [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
  // The desktop handle stays open for this process's life, so the desktop
  // lives as long as the run.
  static IntPtr desk;
  public static IntPtr Start(string desktop, string cmd, out int pid) {
    if (desk == IntPtr.Zero) {
      desk = CreateDesktop(desktop, IntPtr.Zero, IntPtr.Zero, 0, 0x10000000 /*GENERIC_ALL*/, IntPtr.Zero);
      if (desk == IntPtr.Zero) throw new Exception("CreateDesktop failed: " + Marshal.GetLastWin32Error());
    }
    var si = new SI(); si.cb = Marshal.SizeOf(si); si.desk = "WinSta0\\" + desktop; PI pi;
    if (!CreateProcess(null, cmd, IntPtr.Zero, IntPtr.Zero, false, 0x08000000 /*CREATE_NO_WINDOW*/, IntPtr.Zero, null, ref si, out pi))
      throw new Exception("CreateProcess failed: " + Marshal.GetLastWin32Error());
    CloseHandle(pi.ht);
    pid = pi.pid;
    return pi.hp;
  }
  public static bool Wait(IntPtr h, uint ms) { return WaitForSingleObject(h, ms) == 0; }
  public static int Code(IntPtr h) { uint c; GetExitCodeProcess(h, out c); CloseHandle(h); return (int)c; }
}
'@

$log = [IO.Path]::Combine([IO.Path]::GetTempPath(), 'rcb_csdu_' + [guid]::NewGuid().ToString('N') + '.txt')
[IO.File]::WriteAllText($log, '')
$cmd = 'powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -Project "{1}" -LogFile "{2}"{3}{4}' -f `
  $Helper, $Project, $log, $(if ($CodeOnly) { ' -CodeOnly' } else { '' }), $(if ($NoDeploy) { ' -NoDeploy' } else { '' })
$helperPid = 0
$h = [RcbHidden]::Start($Desktop, $cmd, [ref]$helperPid)
Out-Line "PID $helperPid"

# Relays whole lines added to the log since [pos]; returns the new position.
$utf8 = New-Object Text.UTF8Encoding $false
function Send-NewLines([long]$pos) {
  $fs = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite, Delete')
  try {
    if ($fs.Length -le $pos) { return $pos }
    [void]$fs.Seek($pos, 'Begin')
    $buf = New-Object byte[] ($fs.Length - $pos)
    $n = $fs.Read($buf, 0, $buf.Length)
    $last = [Array]::LastIndexOf($buf, [byte]10, $n - 1)
    if ($last -lt 0) { return $pos }
    foreach ($l in $utf8.GetString($buf, 0, $last + 1).Split("`n")) { if ($l.Trim()) { Out-Line $l.TrimEnd("`r") } }
    return $pos + $last + 1
  } finally { $fs.Dispose() }
}
$pos = 0L
while (-not [RcbHidden]::Wait($h, 500)) { $pos = Send-NewLines $pos }
$pos = Send-NewLines $pos
$code = [RcbHidden]::Code($h)
Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
exit $code
""";

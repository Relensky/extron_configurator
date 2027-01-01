import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

/// ============================================================================
///  DEPLOY WITH CSDU
/// ============================================================================
///  Sends built rooms to their processors through the installed ControlScript
///  Deployment Utility (CSDU), one room after another. CSDU itself does the
///  deployment - its sign-in, project certification and encrypted
///  credentials all apply as when it is used by hand - and this drives its
///  window with Windows UI Automation: Browse to the room's project
///  descriptor, press Deploy (or Deploy Code Only), and read its Messages
///  table until it says the project deployment completed or failed.
///
///  Before Deploy is pressed, CSDU must show this project's path and its
///  Deploy button must have stayed on for a few seconds: CSDU's page only
///  takes a picked file in after an event inside the page, so the helper
///  nudges it with focus moves. When CSDU then says which system it started
///  deploying, that must be this project's system, or the queue stops.
///
///  CSDU runs one copy at a time, so rooms go strictly one after another.
///  The helper is [kCsduDeployScript], written to the temp folder and run
///  with Windows PowerShell for each room.
/// ============================================================================

/// Where CSDU installs (per machine, 64-bit).
const String kCsduExe =
    r'C:\Program Files\Extron\ControlScript Deployment Utility\ControlScript Deployment Utility.exe';

/// True when CSDU is installed here.
bool csduInstalled() => Platform.isWindows && File(kCsduExe).existsSync();

/// The project descriptor CSDU opens for a built room: `<Room>/<Room>.json`
/// in [builtRoomDir]. Null when the build has none.
String? csduProjectFile(String builtRoomDir) {
  final f = File(
    path.join(builtRoomDir, '${path.basename(builtRoomDir)}.json'),
  );
  return f.existsSync() ? f.path : null;
}

/// How a room came out of a CSDU run - from the helper's exit code.
enum CsduDeployStatus {
  deployed('Deployed', true),
  loaded('Loaded in CSDU, not deployed (dry run)', true),
  failed('CSDU reported the deployment failed', false),
  needsInput('CSDU is waiting for input. Finish it in CSDU', false),
  timedOut('No result from CSDU in time', false),
  stalled(
    'CSDU went quiet partway through the deployment, so the room was '
    'stopped. It may need deploying again',
    false,
  ),
  notRun('Couldn\'t drive CSDU', false),
  noProject('No built project to deploy', false),
  wrongSystem(
    'CSDU started deploying a different system, so the queue was '
    'stopped. Check CSDU',
    false,
  ),
  csduOpen(
    'CSDU is open on your desktop. Close it to deploy in the background, '
    'or turn off Run in the background',
    false,
  ),
  busy(
    'CSDU was busy with another deployment (one left running?). Close it '
    'and deploy again',
    false,
  ),
  pushFailed(
    'Couldn\'t send config.json and the WhereUsed sheet to the processor, '
    'so it wasn\'t deployed',
    false,
  ),
  stopped('Stopped', false),
  skipped('Skipped after an earlier failure', false);

  final String label;
  final bool ok;
  const CsduDeployStatus(this.label, this.ok);

  /// The status for the helper's exit [code]; [dryRun] turns success into
  /// [loaded].
  static CsduDeployStatus fromExitCode(int code, {bool dryRun = false}) =>
      switch (code) {
        0 => dryRun ? loaded : deployed,
        2 => failed,
        3 => needsInput,
        4 => timedOut,
        9 => stalled,
        6 => noProject,
        7 => wrongSystem,
        8 => csduOpen,
        10 => busy,
        _ => notRun,
      };
}

/// One line of the helper's output.
sealed class CsduLine {
  const CsduLine();

  /// Reads [line]: `STEP <text>`, `MSG <severity>|<message>` or
  /// `RESULT <code> <text>`. Anything else (a PowerShell error) is [CsduText].
  static CsduLine parse(String line) {
    final t = line.trimRight();
    if (t.startsWith('STEP ')) return CsduStep(t.substring(5));
    if (t.startsWith('MSG ')) {
      final body = t.substring(4);
      final bar = body.indexOf('|');
      return bar < 0
          ? CsduMessage('?', body)
          : CsduMessage(body.substring(0, bar), body.substring(bar + 1));
    }
    final m = RegExp(r'^RESULT (-?\d+) ?(.*)$').firstMatch(t);
    if (m != null) return CsduResult(int.parse(m.group(1)!), m.group(2)!);
    return CsduText(t);
  }
}

class CsduStep extends CsduLine {
  final String text;
  const CsduStep(this.text);
}

/// A line of CSDU's own Messages table.
class CsduMessage extends CsduLine {
  final String severity;
  final String message;
  const CsduMessage(this.severity, this.message);

  bool get isError => severity.toLowerCase().startsWith('err');
}

class CsduResult extends CsduLine {
  final int code;
  final String text;
  const CsduResult(this.code, this.text);
}

class CsduText extends CsduLine {
  final String text;
  const CsduText(this.text);
}

/// Runs the helper for one [project]: hands each output line to [onLine],
/// gives the process to [started] so it can be stopped, and returns the exit
/// code.
typedef CsduRunner =
    Future<int> Function(
      String project, {
      required bool codeOnly,
      required bool dryRun,
      required void Function(String line) onLine,
      required void Function(Process process) started,
    });

/// Writes [kCsduDeployScript] to the temp folder (again when it changed) and
/// returns its path.
Future<String> writeCsduScript() async {
  final f = File(path.join(Directory.systemTemp.path, 'rcb_csdu_deploy.ps1'));
  // UTF-8 with a BOM, so Windows PowerShell 5 reads it as UTF-8.
  final bytes = [0xEF, 0xBB, 0xBF, ...utf8.encode(kCsduDeployScript)];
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

/// The real runner: Windows PowerShell with the helper script. CSDU is a
/// Windows app, so on macOS and iOS nothing runs and the room is not run.
Future<int> runCsduDeploy(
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
  final script = await writeCsduScript();
  final process = await Process.start('powershell.exe', [
    '-NoProfile',
    '-NonInteractive',
    '-ExecutionPolicy',
    'Bypass',
    '-File',
    script,
    '-Project',
    project,
    if (codeOnly) '-CodeOnly',
    if (dryRun) '-NoDeploy',
  ]);
  started(process);
  unawaited(process.stdin.close());
  final done = [
    for (final s in [process.stdout, process.stderr])
      s
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(onLine)
          .asFuture<void>(),
  ];
  final code = await process.exitCode;
  await Future.wait(done);
  return code;
}

/// Deploys [projects] (room -> project descriptor) one after another with
/// [runner]. [onLine] gets each room's output lines, [onRoom] each room's
/// status as it lands. With [stopOnFailure] the rooms after a failure are
/// [CsduDeployStatus.skipped]; once [shouldStop] says so, the room running
/// ends as [CsduDeployStatus.stopped] (unless it already succeeded) and so do
/// the rest.
///
/// [before] runs ahead of each room's deployment (not on a dry run); a false
/// answer makes the room [CsduDeployStatus.pushFailed] and CSDU is not run
/// for it. [after] runs once a room is deployed (its status already given to
/// [onRoom]), before the next one starts. [between] runs before each room
/// after the first one CSDU ran, unless the queue is halting or stopping.
Future<Map<String, CsduDeployStatus>> deployRoomsWithCsdu(
  Map<String, String> projects, {
  required CsduRunner runner,
  bool codeOnly = false,
  bool dryRun = false,
  bool stopOnFailure = true,
  required void Function(String room, String line) onLine,
  void Function(String room, CsduDeployStatus status)? onRoom,
  void Function(Process process)? started,
  bool Function()? shouldStop,
  Future<bool> Function(String room, String project)? before,
  Future<void> Function(String room, String project)? after,
  Future<void> Function(String nextRoom)? between,
}) async {
  final results = <String, CsduDeployStatus>{};
  bool stopping() => shouldStop?.call() ?? false;
  var halt = false;
  var ranOne = false;
  for (final MapEntry(key: room, value: project) in projects.entries) {
    CsduDeployStatus s;
    // A pause between rooms, so CSDU and the last processor settle first.
    if (ranOne && !halt && !stopping() && between != null) {
      try {
        await between(room);
      } catch (_) {}
    }
    if (stopping()) {
      s = CsduDeployStatus.stopped;
    } else if (halt) {
      s = CsduDeployStatus.skipped;
    } else if (!dryRun && before != null && !await _ask(before, room, project, onLine)) {
      s = stopping() ? CsduDeployStatus.stopped : CsduDeployStatus.pushFailed;
      if (stopOnFailure) halt = true;
    } else {
      ranOne = true;
      int code;
      try {
        code = await runner(
          project,
          codeOnly: codeOnly,
          dryRun: dryRun,
          onLine: (l) => onLine(room, l),
          started: started ?? (_) {},
        );
      } catch (e) {
        onLine(room, 'Could not run the CSDU helper: $e');
        code = -1;
      }
      s = stopping() && code != 0
          ? CsduDeployStatus.stopped
          : CsduDeployStatus.fromExitCode(code, dryRun: dryRun);
      // A deployment of the wrong system always ends the queue, and so does
      // a CSDU open on the desktop: every room after would meet it too.
      if (!s.ok &&
          (stopOnFailure ||
              s == CsduDeployStatus.wrongSystem ||
              s == CsduDeployStatus.csduOpen ||
              s == CsduDeployStatus.busy)) {
        halt = true;
      }
      results[room] = s;
      onRoom?.call(room, s);
      if (s == CsduDeployStatus.deployed && after != null) {
        try {
          await after(room, project);
        } catch (e) {
          onLine(room, 'After the deployment: $e');
        }
      }
      continue;
    }
    results[room] = s;
    onRoom?.call(room, s);
  }
  return results;
}

Future<bool> _ask(
  Future<bool> Function(String room, String project) before,
  String room,
  String project,
  void Function(String room, String line) onLine,
) async {
  try {
    return await before(room, project);
  } catch (e) {
    onLine(room, 'Before the deployment: $e');
    return false;
  }
}

/// The UI Automation helper. Exit codes: 0 deployed (or loaded, with
/// -NoDeploy), 2 CSDU reported failure, 3 CSDU wants input, 4 timed out,
/// 5 CSDU or a control not found, 6 project file missing, 7 CSDU named
/// another system when it started deploying, 10 CSDU is busy with another
/// deployment.
const String kCsduDeployScript = r"""
# Deploys one ControlScript project through the installed ControlScript
# Deployment Utility (CSDU) by driving its window with Windows UI Automation.
# CSDU runs one copy at a time, so projects are deployed one after another.
#
# Output lines (stdout), for the caller to parse:
#   STEP <text>                 progress
#   MSG <severity>|<message>    a new line in CSDU's Messages table
#   RESULT <code> <text>        last line; code matches the exit code
# Exit codes: 0 deployed (or loaded, with -NoDeploy), 2 CSDU reported failure,
#   3 CSDU wants input (a dialog opened), 4 timed out, 5 CSDU or a control
#   not found, 6 project file missing, 7 CSDU named another system when it
#   started deploying (stop the queue), 10 CSDU is busy with another
#   deployment.
param(
  [Parameter(Mandatory = $true)][string]$Project,
  [switch]$CodeOnly,
  [switch]$NoDeploy,
  [int]$TimeoutSec = 1200,
  [string]$CsduExe = 'C:\Program Files\Extron\ControlScript Deployment Utility\ControlScript Deployment Utility.exe',
  # Also append every output line here: the background launcher reads it,
  # since a helper on a hidden desktop has no console the app can read.
  [string]$LogFile = ''
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$AE = [System.Windows.Automation.AutomationElement]
$Scope = [System.Windows.Automation.TreeScope]
$Title = 'ControlScript Deployment Utility'
Add-Type -TypeDefinition @'
using System; using System.Text; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class CsduDlg {
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p, EnumProc f, IntPtr l);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, string l);
  [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  static string Cls(IntPtr h) { var s = new StringBuilder(256); GetClassName(h, s, 256); return s.ToString(); }
  // Visible #32770 dialogs owned by process [pid].
  public static IntPtr[] Dialogs(uint pid) {
    var list = new List<IntPtr>();
    EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p);
      if (p == pid && IsWindowVisible(h) && Cls(h) == "#32770") list.Add(h); return true; }, IntPtr.Zero);
    return list.ToArray();
  }
  // Puts [path] in the dialog's File name edit (control 1148 or the Edit inside it) and presses Open (IDOK).
  public static bool Open(IntPtr dlg, string path) {
    IntPtr edit = IntPtr.Zero;
    EnumChildWindows(dlg, (h, l) => {
      if (Cls(h) == "Edit") { // the Edit sits in ComboBox(1148) in ComboBoxEx32(1148)
        if (GetDlgCtrlID(h) == 1148 || GetDlgCtrlID(GetParentSafe(h)) == 1148) { edit = h; return false; } }
      return true; }, IntPtr.Zero);
    if (edit == IntPtr.Zero) return false;
    SendMessage(edit, 0x000C /*WM_SETTEXT*/, IntPtr.Zero, path);
    // Tell the dialog the name changed, as typing would, then click Open
    // itself (BM_CLICK) so the dialog takes the name through its normal path.
    IntPtr combo = GetParent(edit);
    IntPtr notifyTo = GetDlgCtrlID(edit) == 1148 ? dlg : combo;
    SendMessage(notifyTo, 0x0111 /*WM_COMMAND*/, (IntPtr)((0x0300 /*EN_CHANGE*/ << 16) | (GetDlgCtrlID(edit) & 0xFFFF)), edit);
    IntPtr ok = GetDlgItem(dlg, 1);
    if (ok != IntPtr.Zero) PostMessage(ok, 0x00F5 /*BM_CLICK*/, IntPtr.Zero, IntPtr.Zero);
    else PostMessage(dlg, 0x0111 /*WM_COMMAND*/, (IntPtr)1 /*IDOK*/, IntPtr.Zero);
    return true;
  }
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  // Brings [h] to the front, so Chromium does not treat it as hidden and
  // pause its page. Returns whether it is now the foreground window.
  public static bool Front(IntPtr h) {
    if (IsIconic(h)) ShowWindow(h, 9 /*SW_RESTORE*/);
    uint pid;
    uint fg = GetWindowThreadProcessId(GetForegroundWindow(), out pid);
    uint me = GetCurrentThreadId();
    // A tap of Alt lets this process move the foreground (Windows' rule).
    keybd_event(0x12, 0, 0, UIntPtr.Zero); keybd_event(0x12, 0, 2, UIntPtr.Zero);
    AttachThreadInput(me, fg, true);
    BringWindowToTop(h); SetForegroundWindow(h);
    AttachThreadInput(me, fg, false);
    return GetForegroundWindow() == h;
  }
  public static void Cancel(IntPtr dlg) { PostMessage(dlg, 0x0111, (IntPtr)2 /*IDCANCEL*/, IntPtr.Zero); }
  [DllImport("user32.dll")] static extern IntPtr GetParent(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetDlgItem(IntPtr h, int id);
  static IntPtr GetParentSafe(IntPtr h) { return GetParent(h); }
}
'@

function Out-Line([string]$s) {
  [Console]::Out.WriteLine($s); [Console]::Out.Flush()
  if ($LogFile) { [IO.File]::AppendAllText($LogFile, $s + "`n", (New-Object Text.UTF8Encoding $false)) }
}
# Anything unexpected still ends with a RESULT line the caller can read.
trap { Out-Line "RESULT 5 Helper error: $($_.Exception.Message)"; exit 5 }
function Exit-With([int]$code, [string]$text) { Out-Line "RESULT $code $text"; exit $code }

function Find-ById($parent, [string]$id) {
  $parent.FindFirst($Scope::Descendants,
    (New-Object System.Windows.Automation.PropertyCondition($AE::AutomationIdProperty, $id)))
}
function Find-ByName($parent, [string]$name, $scope = $Scope::Descendants) {
  $parent.FindFirst($scope,
    (New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, $name)))
}
function Invoke-El($el) {
  $el.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
}
function Wait-For([scriptblock]$probe, [int]$seconds) {
  $end = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $end) {
    $r = & $probe
    if ($r) { return $r }
    Start-Sleep -Milliseconds 500
  }
  return $null
}

# The main window: a top-level CSDU window holding the Browse button (the
# splash screen has the same title but no web content).
function Get-MainWindow {
  $wins = $AE::RootElement.FindAll($Scope::Children,
    (New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, $Title)))
  foreach ($w in $wins) { if (Find-ById $w 'deploy-browse-btn') { return $w } }
  return $null
}

# Every Messages row as @{ Key; Severity; Message }. Rows are the table's
# children after its header row (CSDU lists the newest first). Each row's
# texts are read: a severity word is the severity, a date/time is skipped,
# and the longest of the rest is the message. Key is the whole row's text,
# so a row is told apart from an identical message at another time.
$TimePattern = '^\d{1,4}[/.-]\d{1,2}[/.-]\d{1,4}|^\d{1,2}:\d{2}'
function Get-Messages($win) {
  $table = $win.FindFirst($Scope::Descendants,
    (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::Table)))
  if (-not $table) { return @() }
  $out = @()
  $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
  $row = $walker.GetFirstChild($table)
  while ($row) {
    if ($row.Current.AutomationId -ne 'message-table-header-row') {
      $texts = @(@($row.Current.Name) + @($row.FindAll($Scope::Descendants, [System.Windows.Automation.Condition]::TrueCondition) |
        ForEach-Object { $_.Current.Name }) | Where-Object { $_ -and $_.Trim() } | ForEach-Object { $_.Trim() } | Select-Object -Unique)
      $sev = ($texts | Where-Object { $_ -match '^(info|information|warning|warn|error|debug|success)$' } | Select-Object -First 1)
      $rest = @($texts | Where-Object { $_ -ne $sev -and $_ -notmatch $TimePattern })
      $msg = ($rest | Sort-Object Length -Descending | Select-Object -First 1)
      if ($msg) {
        $out += [pscustomobject]@{
          Key      = ($texts -join ' | ')
          Severity = $(if ($sev) { $sev } else { '?' })
          Message  = $msg
        }
      }
    }
    $row = $walker.GetNextSibling($row)
  }
  # Oldest first.
  [array]::Reverse($out)
  return $out
}

# A dialog CSDU opened inside its page (credentials, certify, confirmations).
# A native file picker (#32770) is not one: CSDU sometimes opens a second,
# stray Open picker after loading a project. Picking nothing changes nothing,
# so a stray picker is cancelled and passed over.
function Get-PageDialog($win) {
  $all = $win.FindAll($Scope::Descendants,
    (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::Window)))
  foreach ($d in $all) {
    if ($d.Current.ClassName -eq '#32770') {
      try { [CsduDlg]::Cancel([IntPtr]$d.Current.NativeWindowHandle) } catch { }
      continue
    }
    return $d
  }
  return $null
}

# The project file CSDU has loaded: the page text that is a full path to a
# .json or .cspp file (shown above its File Path label). '' when none.
function Get-LoadedProject($win) {
  $texts = $win.FindAll($Scope::Descendants,
    (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::Text)))
  foreach ($t in $texts) {
    $n = $t.Current.Name
    if ($n -match '^[A-Za-z]:\\.+\.(json|cspp)$' -or $n -match '^\\\\.+\.(json|cspp)$') { return $n }
  }
  return ''
}

# A system name as CSDU's messages may write it: spaces and case ignored.
function Get-NameKey([string]$s) { ($s -replace '\s', '').ToLowerInvariant() }

# --- start ------------------------------------------------------------------
$Project = [IO.Path]::GetFullPath($Project)
if (-not (Test-Path -LiteralPath $Project -PathType Leaf)) { Exit-With 6 "Project file not found: $Project" }
# The system CSDU must name when it deploys this project.
$SystemName = ''
try { $SystemName = [string]((Get-Content -LiteralPath $Project -Raw -Encoding UTF8 | ConvertFrom-Json).system.name) } catch { }
if (-not $SystemName) { $SystemName = [IO.Path]::GetFileNameWithoutExtension($Project) }
$SystemKey = Get-NameKey $SystemName

$win = Get-MainWindow
if (-not $win) {
  if (-not (Test-Path -LiteralPath $CsduExe)) { Exit-With 5 "CSDU is not installed at $CsduExe" }
  Out-Line 'STEP Starting the ControlScript Deployment Utility'
  Start-Process -FilePath $CsduExe | Out-Null
  $win = Wait-For { Get-MainWindow } 120
  if (-not $win) { Exit-With 5 'CSDU did not open its main window (is someone signed in?)' }
}
# Chromium pauses a page whose window is covered, and CSDU then acts on a
# file pick only later; keep its window in front while it is driven.
$hwnd = [IntPtr]$win.Current.NativeWindowHandle
[void][CsduDlg]::Front($hwnd)

$browse = Find-ById $win 'deploy-browse-btn'
if (-not $browse) { Exit-With 5 'Browse button not found' }
if (-not $browse.Current.IsEnabled) { Exit-With 10 'CSDU is busy (Browse is off): is a deployment still running?' }

# --- open the project through CSDU's Browse dialog ---------------------------
Out-Line "STEP Opening $Project (system $SystemName)"
# Electron opens its file dialog asynchronously, so Invoke returns at once.
# The Windows file dialog's classic controls (File name, Open) are not
# reachable through UI Automation, so it is filled with plain Win32 messages,
# only in dialogs that belong to CSDU's own processes.
$preKeys = New-Object 'System.Collections.Generic.HashSet[string]'
foreach ($m in (Get-Messages $win)) { [void]$preKeys.Add($m.Key) }
$csduPids = @(Get-Process -Name 'ControlScript Deployment Utility' -ErrorAction SilentlyContinue | ForEach-Object { [uint32]$_.Id })
$before = @(foreach ($p in $csduPids) { [CsduDlg]::Dialogs($p) })
Invoke-El $browse
$dialog = Wait-For {
  foreach ($p in $csduPids) { foreach ($d in [CsduDlg]::Dialogs($p)) { if ($before -notcontains $d) { return $d } } }
} 20
if (-not $dialog) { Exit-With 5 'The Browse file dialog did not open' }
Start-Sleep -Milliseconds 500
if (-not [CsduDlg]::Open($dialog, $Project)) {
  [CsduDlg]::Cancel($dialog)
  Exit-With 5 'File name box not found in the Browse dialog'
}

[void][CsduDlg]::Front($hwnd)

# CSDU's page (Angular) only refreshes after an event inside the page, and
# the file picked in the native dialog arrives from outside it. Nudge it with
# focus moves - into the IP Address box and back to Browse - which change
# nothing, until it shows the project.
function Send-Nudge {
  foreach ($id in 'proj-download-landing-input-address', 'deploy-browse-btn') {
    $e = Find-ById $win $id
    if ($e) { try { $e.SetFocus() } catch { } }
    Start-Sleep -Milliseconds 200
  }
}
$closed = Wait-For { -not (& { foreach ($p in $csduPids) { if ([CsduDlg]::Dialogs($p) | Where-Object { $_ -eq $dialog }) { $true } } }) } 10
# A dialog that stays open did not take the file, and CSDU may still show an
# older project with the same path, so stop here rather than trust the page.
if (-not $closed) {
  [CsduDlg]::Cancel($dialog)
  Exit-With 5 'The Browse dialog did not take the file (it stayed open); it was cancelled'
}

# CSDU loads the project asynchronously, and its Deploy button may still be
# on from the project loaded before. Wait until CSDU shows this project's
# path, then until the button has stayed on for a few seconds in a row, so
# Deploy can only act on this project.
$shown = Wait-For { Send-Nudge; $l = Get-LoadedProject $win; if ($l -and [string]::Equals($l, $Project, [StringComparison]::OrdinalIgnoreCase)) { $l } } 30
if (-not $shown) { Exit-With 5 "CSDU did not switch to $Project (it shows '$(Get-LoadedProject $win)')" }

$buttonId = if ($CodeOnly) { 'deploy-code-only-btn' } else { 'deploy-deploy-btn' }
$settleSec = 5
$deploy = $null
$onSince = $null
$end = (Get-Date).AddSeconds(90)
while ((Get-Date) -lt $end) {
  $b = Find-ById $win $buttonId
  if ($b -and $b.Current.IsEnabled) {
    if (-not $onSince) { $onSince = Get-Date }
    if (((Get-Date) - $onSince).TotalSeconds -ge $settleSec) { $deploy = $b; break }
  } else {
    $onSince = $null
  }
  if (Get-PageDialog $win) { break }
  Start-Sleep -Milliseconds 250
}
$loadMsgs = @(Get-Messages $win)
foreach ($m in $loadMsgs) { if (-not $preKeys.Contains($m.Key)) { Out-Line ("MSG {0}|{1}" -f $m.Severity, $m.Message) } }
if (-not $deploy) {
  if (Get-PageDialog $win) { Exit-With 3 'CSDU opened a dialog while loading the project; finish it in CSDU' }
  Exit-With 5 "CSDU did not accept the project (the $(if ($CodeOnly) {'Deploy Code Only'} else {'Deploy'}) button stayed off)"
}
# Still this project, right before pressing Deploy.
$l = Get-LoadedProject $win
if (-not [string]::Equals($l, $Project, [StringComparison]::OrdinalIgnoreCase)) {
  Exit-With 5 "CSDU switched away from $Project before Deploy (it shows '$l')"
}
if ($NoDeploy) { Exit-With 0 'Project loaded; not deployed (dry run)' }

# --- deploy and watch the Messages table -------------------------------------
# Start from an empty Messages table, so only this deployment's lines count.
$clear = Find-ByName $win 'Clear all'
if ($clear -and $clear.Current.IsEnabled) { try { Invoke-El $clear } catch { } ; Start-Sleep -Milliseconds 500 }
$seen = New-Object 'System.Collections.Generic.HashSet[string]'
foreach ($m in (Get-Messages $win)) { [void]$seen.Add($m.Key) }

Out-Line "STEP Deploying $SystemName$(if ($CodeOnly) {' (code only)'})"
Invoke-El $deploy
$started = $false
$end = (Get-Date).AddSeconds($TimeoutSec)
while ((Get-Date) -lt $end) {
  Start-Sleep -Seconds 2
  # The page shows new messages only after an event inside it (see Send-Nudge).
  Send-Nudge
  foreach ($m in (Get-Messages $win)) {
    if (-not $seen.Add($m.Key)) { continue }
    Out-Line ("MSG {0}|{1}" -f $m.Severity, $m.Message)
    $t = $m.Message
    # CSDU's own wording (from its app.asar). A whole-project deployment says
    # started / completed / failed; Deploy Code Only has no started line and
    # ends "Deploy code only is successfully completed." or "Deploy code only
    # failed. ..."; a project that fails validation says so instead.
    $state = $null
    if ($t -match '^(.+?) - Project deployment started\.') { $state = 'started' }
    elseif ($t -match '^(.+?) - (Project deployment completed|Deploy code only is successfully completed)\.') { $state = 'completed' }
    elseif ($t -match '^(.+?) - (Project deployment failed|Deploy code only failed|Project Validation not successfully completed)') { $state = 'failed' }
    if ($state) {
      $who = Get-NameKey $Matches[1]
      if ($who -ne $SystemKey) {
        Exit-With 7 "CSDU is deploying '$($Matches[1])', not $SystemName. Stop the queue and check CSDU."
      }
      switch ($state) {
        'started' { $started = $true }
        'completed' { Exit-With 0 "Deployment of $SystemName completed" }
        'failed' { Exit-With 2 "CSDU reported the deployment of $SystemName failed: $t" }
      }
    }
  }
  if (Get-PageDialog $win) { Exit-With 3 'CSDU opened a dialog during deployment (credentials or certification?); finish it in CSDU' }
}
Exit-With 4 "No result from CSDU after $TimeoutSec seconds$(if (-not $started -and -not $CodeOnly) {' (it never said the deployment started)'})"
""";

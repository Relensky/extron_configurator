// ============================================================================
// [MAC SHARE]: the \\doit-files share on a Mac.
//
// The Root Folder, the team folder, room paths inside jobs and the app's
// built-in defaults are all Windows share paths (\\doit-files\ATEC\CTS\...).
// A Mac reaches the same share once it is connected in Finder (Go > Connect
// to Server > smb://doit-files.csuchico.edu/ATEC), which mounts it under
// /Volumes - usually /Volumes/ATEC, or ATEC-1 when that name was taken.
//
// [restore] finds the mount (and asks macOS to connect it when it isn't
// there yet); [translate] turns a \\doit-files\ATEC\... path into the same
// file under the mount and [toUnc] turns it back, so what is written into a
// shared file (a job's room paths) still opens on a PC. Both are applied by
// sharePath / uncPath in ios_share.dart, which every share access already
// goes through for the iPad. Needs the campus network or VPN, like the share
// does on Windows.
//
// Same as the CTS Dashboard's lib/services/mac_share.dart.
// ============================================================================

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

class MacShare {
  MacShare._();

  /// The share, as Finder connects to it.
  static const String smbUrl = 'smb://doit-files.csuchico.edu/ATEC';

  /// The share's top as the Windows apps write it.
  static const String shareUnc = r'\\doit-files\ATEC';

  /// A folder every copy of the share has, below its top, to recognise it.
  static const String _marker =
      'CTS/StaffFiles/Classroom Technology/Projects/Configurator_Files';

  /// Where the ATEC share is mounted (e.g. /Volumes/ATEC), or null.
  static String? mountRoot;

  /// True on a Mac with the share mounted.
  static bool get active => mountRoot != null;

  /// Why the share isn't in use, for the log; null when it is.
  static String? problem;

  /// Called once a share that wasn't mounted at start-up has been connected.
  static void Function()? onMounted;

  static final RegExp _uncTop = RegExp(
      r'^[\\/]{2}doit-files(?:\.csuchico\.edu)?[\\/]+atec(?=$|[\\/])',
      caseSensitive: false);

  /// [path] with a \\doit-files\ATEC prefix replaced by the mount. Anything
  /// else (or any path while the share isn't mounted) comes back as it is.
  static String translate(String path) {
    final String? root = mountRoot;
    if (root == null) return path;
    final Match? m = _uncTop.firstMatch(path);
    if (m == null) return path;
    final String rest = path
        .substring(m.end)
        .replaceAll('\\', '/')
        .replaceFirst(RegExp(r'^/+'), '');
    return rest.isEmpty ? root : '$root/$rest';
  }

  /// The reverse of [translate]: a path under the mount as its
  /// \\doit-files\ATEC\... path; anything else as it was.
  static String toUnc(String path) {
    final String? root = mountRoot;
    if (root == null || path.isEmpty) return path;
    if (path == root) return shareUnc;
    if (!path.startsWith('$root/')) return path;
    final String rest = path.substring(root.length).replaceAll('/', '\\');
    return '$shareUnc$rest';
  }

  /// Finds the mounted share. When it isn't mounted, asks macOS to connect
  /// it in the background (which may show the usual sign-in dialog) and calls
  /// [onMounted] if that works. Never holds start-up for more than a few
  /// seconds. Does nothing off macOS.
  static Future<void> restore() async {
    if (!Platform.isMacOS || Platform.environment.containsKey('FLUTTER_TEST')) {
      return;
    }
    mountRoot = await _find();
    if (mountRoot != null) {
      problem = null;
      return;
    }
    problem = 'The CTS share is not connected. On campus Wi-Fi or the VPN, '
        'connect to $smbUrl in Finder (Go > Connect to Server).';
    if (!simulateNoShare) unawaited(_mountInBackground());
  }

  /// For trying the offline copy without ejecting the share (other apps
  /// may be using it): RCB_SIMULATE_NO_SHARE=1 in the environment makes the
  /// app act as if it were not mounted.
  static bool get simulateNoShare =>
      Platform.environment['RCB_SIMULATE_NO_SHARE'] == '1';

  static Future<String?> _find() async {
    if (simulateNoShare) return null;
    try {
      final Directory volumes = Directory('/Volumes');
      final List<FileSystemEntity> all = await volumes
          .list(followLinks: false)
          .toList()
          .timeout(const Duration(seconds: 3));
      // ATEC first, then ATEC-1 and the rest: a stale mount point can be left
      // behind under the plain name.
      all.sort((a, b) => _rank(a.path).compareTo(_rank(b.path)));
      for (final FileSystemEntity v in all) {
        if (v is! Directory) continue;
        try {
          if (await Directory('${v.path}/$_marker')
              .exists()
              .timeout(const Duration(seconds: 3))) {
            return v.path;
          }
        } catch (_) {
          // A volume that doesn't answer (a sleeping server) is skipped.
        }
      }
    } catch (_) {}
    return null;
  }

  /// Where the share is mounted right now, or null; [mountRoot] follows.
  /// Quick when it isn't: only /Volumes is listed.
  static Future<String?> findMount() async {
    if (!Platform.isMacOS) return null;
    return mountRoot = await _find();
  }

  /// Asks macOS to connect the share now (Finder's sign-in when it has to)
  /// and waits for it. The mount, or null when it couldn't be connected.
  static Future<String?> mountNow() async {
    if (!Platform.isMacOS) return null;
    final String? already = await findMount();
    if (already != null || simulateNoShare) return already;
    try {
      final ProcessResult r = await Process.run(
              'osascript', ['-e', 'mount volume "$smbUrl"'])
          .timeout(const Duration(minutes: 2));
      if (r.exitCode != 0) return null;
    } catch (_) {
      return null;
    }
    return findMount();
  }

  static int _rank(String path) {
    final String name = path.split('/').last.toLowerCase();
    if (name == 'atec') return 0;
    if (name.startsWith('atec')) return 1;
    return 2;
  }

  static bool _mounting = false;

  static Future<void> _mountInBackground() async {
    if (_mounting) return;
    _mounting = true;
    try {
      // "mount volume" uses the Kerberos ticket or the keychain when it can,
      // and the standard Finder sign-in dialog when it can't.
      final ProcessResult r = await Process.run(
              'osascript', ['-e', 'mount volume "$smbUrl"'])
          .timeout(const Duration(minutes: 2));
      if (r.exitCode != 0) return;
      final String? found = await _find();
      if (found == null) return;
      mountRoot = found;
      problem = null;
      onMounted?.call();
    } catch (_) {
      // Off campus, cancelled, or timed out: the app carries on without it.
    } finally {
      _mounting = false;
    }
  }

  /// For a test: the share mounted at [root], or not at all.
  @visibleForTesting
  static void useForTest(String? root) => mountRoot = root;
}

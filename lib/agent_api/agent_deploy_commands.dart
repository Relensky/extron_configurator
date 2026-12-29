part of 'agent_commands.dart';

// Deploying: build rooms with the template's local_build.py, and upload the
// open room's config to its processor. Agents call these only when the
// person asked for a build or an upload (see documentation/AGENT_API.md).

/// Runs local_build.py for room.build; tests put a fake here.
@visibleForTesting
LocalBuildRunner agentLocalBuildRunner = runLocalBuild;

/// Keys room.upload never takes: the address and password come from the app.
const _uploadForbidden = {
  'ip', 'ipAddress', 'ip_address', 'address', 'host', 'password', 'pass',
};

/// The processors.json entry named [room], matched as `THMA 130` =
/// `thma-130`. Exactly one, or a 400.
Map<String, dynamic> _processorEntry(AppStateProvider p, String room) {
  final key = processorKey(room);
  final hits = [
    for (final e in p.processors)
      if (e is Map && key.isNotEmpty &&
          processorKey('${e['roomName'] ?? ''}') == key)
        Map<String, dynamic>.from(e),
  ];
  if (hits.isEmpty) {
    throw AgentApiError('No room "$room" in processors.json. Pass its '
        'roomName, such as "THMA 130".');
  }
  if (hits.length > 1) {
    throw AgentApiError('More than one processors.json entry is named '
        '"$room"; upload it from the dialog.');
  }
  return hits.single;
}

/// One processors.json entry's address, under any of the names it uses.
String _ipOf(Map<String, dynamic> e) =>
    '${e['ipAddress'] ?? e['ip'] ?? e['ip_address'] ?? e['address'] ?? e['host'] ?? ''}'
        .trim();

/// [lines] with [secret] (the processor's address) replaced by [room].
List<String> _scrub(List<String> lines, String secret, String room) => [
      for (final l in lines)
        secret.isEmpty ? l : l.replaceAll(secret, room),
    ];

/// The template folder a build of [rooms] runs in: the one Build for
/// Deployment remembers, else the open room's, as long as it holds every
/// room asked for.
String _buildRootFor(AppStateProvider p, List<String> rooms) {
  final candidates = <String>[
    if (isControlScriptRoot(p.deployTemplatePath)) p.deployTemplatePath,
    ?controlScriptRootOf(p.currentConfigPath),
  ];
  if (candidates.isEmpty) {
    throw const AgentApiError('No ControlScript template folder is known. '
        'Open a room from the template, or pick the folder once in Build '
        'for Deployment.', status: 409);
  }
  for (final root in candidates) {
    final have = templateRooms(root).map((r) => r.toLowerCase()).toSet();
    if (rooms.every((r) => have.contains(r.toLowerCase()))) return root;
  }
  final have = templateRooms(candidates.first);
  final unknown = [
    for (final r in rooms)
      if (!have.any((h) => h.toLowerCase() == r.toLowerCase())) r,
  ];
  throw AgentApiError('No room ${unknown.join(', ')} in '
      '${path.join(candidates.first, 'rooms')}.');
}

/// [rooms] spelled as their folders are.
List<String> _roomFolders(String root, List<String> rooms) {
  final have = templateRooms(root);
  return [
    for (final r in rooms)
      have.firstWhere((h) => h.toLowerCase() == r.toLowerCase()),
  ];
}

/// Splits local_build.py's output at each "--- Building room: X ---".
Map<String, List<String>> _logByRoom(List<String> lines, List<String> rooms) {
  final out = {for (final r in rooms) r: <String>[]};
  final start = RegExp(r'^--- Building room: (.+) ---$');
  String? current;
  for (final l in lines) {
    final m = start.firstMatch(l.trim());
    if (m != null) {
      final name = m.group(1)!.trim();
      current = rooms
          .where((r) => r.toLowerCase() == name.toLowerCase())
          .firstOrNull;
    }
    if (current != null) out[current]!.add(l);
  }
  return out;
}

List<String> _tail(List<String> lines, int n) =>
    lines.length <= n ? lines : lines.sublist(lines.length - n);

final List<AgentCommand> _deployCommands = [
  AgentCommand(
    name: 'room.upload',
    summary: 'Uploads the open, saved room to its processor as Upload to '
        'Processor does: /config.json with the last build\'s BUILD '
        'section, plus the build\'s WhereUsed sheet. Only when the person '
        'asked for an upload.',
    writes: true,
    params: const [
      AgentParam('room', 'string',
          'The processors.json roomName, such as "THMA 130". The address '
          'and the saved password come from the app; never pass them.',
          required: true),
      AgentParam('extraFile', 'string',
          'A file to send to the processor root too. Left out: the dist '
          'build\'s WhereUsed sheet, if there is one. "" sends config.json '
          'alone.'),
    ],
    run: (p, a) async {
      final forbidden =
          a.raw.keys.where((k) => _uploadForbidden.contains(k)).toList();
      if (forbidden.isNotEmpty) {
        throw AgentApiError('room.upload takes no ${forbidden.join(', ')}: '
            'the address comes from processors.json and the password from '
            'the app. Pass "room" only.');
      }
      final room = a.string('room');
      _needRoom(p);
      if (p.roomNeverSaved || p.roomHasUnsavedChanges) {
        throw const AgentApiError('The open room has unsaved changes. Call '
            'room.save first: the upload sends what is saved.', status: 409);
      }
      final entry = _processorEntry(p, room);
      final roomName = '${entry['roomName']}';
      final setup = p.roomConfig['SYSTEM_SETUP'];
      final bldg = setup is Map ? '${setup['gve_bldg'] ?? ''}'.trim() : '';
      final num = setup is Map ? '${setup['gve_room'] ?? ''}'.trim() : '';
      if (processorKey('$bldg$num') != processorKey(roomName)) {
        throw AgentApiError('The open room is "$bldg $num" (gve_bldg and '
            'gve_room), not $roomName. Open that room\'s config, or fix '
            'its gve_bldg and gve_room.');
      }
      final ip = _ipOf(entry);
      if (ip.isEmpty) {
        throw AgentApiError('$roomName has no address in processors.json.');
      }
      final password = p.autofillProcessorPassword;
      if (password.isEmpty) {
        throw const AgentApiError('No saved processor password: the person '
            'turns on the default processor password in App Config, or '
            'uploads from the dialog.', status: 409);
      }
      String? extra;
      if (a.has('extraFile')) {
        final f = a.optString('extraFile')!.trim();
        if (f.isNotEmpty) {
          if (!File(f).existsSync()) {
            throw AgentApiError('There is no file at $f.');
          }
          extra = f;
        }
      } else {
        extra = p.uploadDefaultExtraFile(roomName: roomName);
      }

      p.selectProcessor(entry); // as the dialog does
      final lines = <String>[];
      UploadBuildChoice? choice;
      final ok = await p.uploadConfigToProcessor(
        ipAddress: ip,
        password: password,
        onStatusUpdate: lines.add,
        extraFilePath: extra,
        roomName: roomName,
        onBuildChosen: (c) => choice = c,
      );
      final log = _scrub(lines, ip, roomName);
      if (!ok) {
        throw AgentApiError('The upload to $roomName failed: '
            '${_tail(log, 4).join(' | ')}', status: 502);
      }
      return {
        'uploaded': true,
        'room': roomName,
        'config': p.sftpRemoteConfigPath,
        if (extra != null) 'extraFile': path.basename(extra),
        'build': choice?.toJson() ?? const {'source': 'none'},
        'log': log,
      };
    },
  ),
  AgentCommand(
    name: 'room.build',
    summary: 'Builds rooms with the template\'s local_build.py, as Build for '
        'Deployment does. Each room\'s status, log tail and BUILD section. '
        'Only when the person asked for a build.',
    writes: true,
    params: const [
      AgentParam('rooms', 'any',
          'Template room folders, such as ["THMA130"] (a single string is '
          'one room).', required: true),
      AgentParam('prune', 'boolean',
          'Ship only the drivers each room names (default true); false '
          'ships every driver.'),
      AgentParam('skipCheck', 'boolean',
          'Skip the platform check (default false). Rooms then come back '
          '"unchecked".'),
    ],
    run: (p, a) async {
      final raw = a.raw['rooms'];
      final asked = <String>[
        if (raw is String && raw.trim().isNotEmpty) raw.trim(),
        if (raw is List)
          for (final r in raw)
            if (r is String && r.trim().isNotEmpty) r.trim(),
      ];
      if (asked.isEmpty) {
        throw const AgentApiError('"rooms" must name at least one template '
            'room, such as ["THMA130"].');
      }
      final prune = a.optBool('prune') ?? true;
      final skipCheck = a.flag('skipCheck');
      final root = _buildRootFor(p, asked);
      final rooms = _roomFolders(root, asked);
      final open = templateRoomOf(p.currentConfigPath, root);
      if (rooms.contains(open) &&
          (p.roomNeverSaved || p.roomHasUnsavedChanges)) {
        throw AgentApiError('$open is open with unsaved changes. Call '
            'room.save first: the build reads the saved files.', status: 409);
      }

      final lines = <String>[];
      int code;
      try {
        code = await agentLocalBuildRunner(
          root,
          localBuildArgs(rooms, prune: prune, skipCheck: skipCheck),
          lines.add,
          (_) {},
        );
      } catch (e) {
        lines.add('Could not run $kLocalBuildScript: $e');
        code = -1;
      }
      final results =
          parseLocalBuild(lines.join('\n'), rooms, code, skipCheck: skipCheck);
      final byRoom = _logByRoom(lines, rooms);
      final dest = p.deployOutputPath.isNotEmpty
          ? p.deployOutputPath
          : path.join(root, 'dist');
      final out = <Map<String, dynamic>>[];
      for (final r in rooms) {
        final status = results[r]!;
        final built = path.join(root, 'dist', r);
        final report =
            status == RoomBuildStatus.failed ? null : reportBuiltRoom(built);
        String? copied;
        String copyError = '';
        if (status.shippable) {
          try {
            copied = await copyBuiltRoom(root, r, dest);
          } catch (e) {
            copyError = 'Could not copy $r to $dest: $e';
          }
        }
        out.add({
          'room': r,
          'status': status.name,
          'label': status.label,
          if (report != null) 'drivers': report.summary,
          if (report?.build != null) 'BUILD': report!.build!.raw,
          if (report != null && report.missing.isNotEmpty)
            'missingModules': report.missing,
          'readyAt': ?copied,
          if (copyError.isNotEmpty) 'copyError': copyError,
          'logTail': _tail(
              byRoom[r]!.isEmpty ? lines : byRoom[r]!, 40),
        });
      }
      AppLogger.logInfo('Agent build (exit $code): '
          '${out.map((r) => '${r['room']} ${r['status']}').join(', ')}');
      return {
        'template': root,
        'exitCode': code,
        'prune': prune,
        'skipCheck': skipCheck,
        'rooms': out,
        'summaryTail': _tail(lines, 6),
      };
    },
  ),
];

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

import 'package:extron_configurator/agent_api/agent_commands.dart';
import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/build_section.dart';
import 'package:extron_configurator/deploy_build.dart' show runLocalBuild;
import 'package:extron_configurator/sftp_client.dart';

/// One upload the fake SFTP client was asked for.
class _Sent {
  final String ip;
  final String password;
  final String remote;
  final String content;
  _Sent(this.ip, this.password, this.remote, this.content);
}

/// Records uploads instead of connecting to anything.
class _FakeSftp extends SftpLogger {
  final List<_Sent> sent;
  final bool succeed;
  _FakeSftp(this.sent, {this.succeed = true});

  @override
  Future<bool> uploadFileToProcessor({
    required String ipAddress,
    required String password,
    required String inputPath,
    required String remoteFilename,
    required Function(String) onStatusUpdate,
    String username = 'admin',
    int port = 22022,
  }) async {
    onStatusUpdate('System: Connecting to SFTP on $ipAddress:$port...');
    sent.add(_Sent(ipAddress, password, remoteFilename,
        File(inputPath).readAsStringSync()));
    return succeed;
  }
}

/// room.upload and room.build, with SFTP and Python faked: nothing here
/// talks to a processor or runs local_build.py.
void main() {
  late Directory dir;
  late String tpl;
  late List<_Sent> sent;
  late LocalBuildRunnerHolder runner;

  const builtBuild = {
    'device_modules_pruned': true,
    'device_modules': ['avr_TR311', 'epsn_vp_Powerlite'],
    'built_at': '2026-12-28T21:30:00',
    'built_by': 'local_build.py',
  };

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agent_deploy_');
    tpl = path.join(dir.path, 'ControlScript-Template');
    Directory(path.join(tpl, 'rooms')).createSync(recursive: true);
    File(path.join(tpl, 'local_build.py')).writeAsStringSync('# fake');
    sent = [];
    runner = LocalBuildRunnerHolder();
  });
  tearDown(() {
    agentLocalBuildRunner = runLocalBuild;
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Map<String, dynamic> roomConfig({Map<String, dynamic>? build}) => {
        'SYSTEM_SETUP': {
          'gve_bldg': 'THMA',
          'gve_room': '130',
          'dev_projectors': '1',
        },
        'PROJECTORDEVICE_1': {
          'model': 'PowerLite',
          'module': 'modules.device.epsn_vp_Powerlite',
        },
        'BUILD': ?build,
      };

  /// The room's source config, in the template like the real ones.
  String writeRoom({Map<String, dynamic>? build, String room = 'THMA130'}) {
    final f = path.join(
        tpl, 'rooms', room, 'code', 'upload_to_root', 'config.json');
    Directory(path.dirname(f)).createSync(recursive: true);
    File(f).writeAsStringSync(jsonEncode(roomConfig(build: build)));
    return f;
  }

  /// A finished build of [room] in dist, with [build] as its BUILD section.
  void writeDist(Map<String, dynamic>? build,
      {String room = 'THMA130', bool sheet = true}) {
    final up = path.join(tpl, 'dist', room, 'upload_to_root');
    Directory(up).createSync(recursive: true);
    File(path.join(up, 'config.json'))
        .writeAsStringSync(jsonEncode(roomConfig(build: build)));
    if (sheet) {
      File(path.join(up, 'MainTLP_WhereUsedReportSheet.csv'))
          .writeAsStringSync('a,b\n');
    }
  }

  AppStateProvider provider({String password = 'pw'}) {
    final p = AppStateProvider(autoLoadSettings: false);
    p.applyUiSchemaDoc({
      'fields': <String, dynamic>{},
      'device_types': {
        'dev_projectors': {
          'prefix': 'PROJECTORDEVICE_',
          'label': 'Projectors / Displays',
          'max': 4,
        },
      },
    });
    p.processors = [
      {'roomName': 'THMA 130', 'ipAddress': '10.1.2.3'},
      {'roomName': 'BSS 103', 'ipAddress': '10.9.9.9'},
    ];
    p.useDefaultProcessorPassword = password.isNotEmpty;
    p.defaultProcessorPassword = password;
    p.sftpClientFactory = () => _FakeSftp(sent);
    return p;
  }

  Future<Object?> run(AppStateProvider p, String name,
          [Map<String, dynamic> args = const {}]) =>
      runAgentCommand(p, name, args);

  Matcher refused(int status) => throwsA(
      isA<AgentApiError>().having((e) => e.status, 'status', status));

  Future<AppStateProvider> opened({Map<String, dynamic>? build}) async {
    final p = provider();
    await run(p, 'room.open', {'path': writeRoom(build: build)});
    if (p.roomHasUnsavedChanges || p.roomNeverSaved) await run(p, 'room.save');
    return p;
  }

  Map<String, dynamic> uploadedConfig() => jsonDecode(
          sent.firstWhere((s) => s.remote == '/config.json').content)
      as Map<String, dynamic>;

  group('room.upload', () {
    test('sends the dist build\'s BUILD and its WhereUsed sheet', () async {
      final p = await opened(build: {
        'device_modules_pruned': false,
        'device_modules': <String>[],
        'built_at': '',
        'built_by': '',
      });
      writeDist(builtBuild);
      final out = await run(p, 'room.upload', {'room': 'THMA 130'}) as Map;

      expect(sent.map((s) => s.remote),
          ['/config.json', '/MainTLP_WhereUsedReportSheet.csv']);
      expect(sent.first.ip, '10.1.2.3');
      expect(sent.first.password, 'pw');
      expect(uploadedConfig()['BUILD'], builtBuild);
      expect((out['build'] as Map)['source'], 'dist');
      expect(out['extraFile'], 'MainTLP_WhereUsedReportSheet.csv');
      // The open config keeps its own BUILD; only the upload carries the
      // build's.
      expect((p.roomConfig['BUILD'] as Map)['device_modules_pruned'], false);
      // No address in the answer.
      expect(jsonEncode(out), isNot(contains('10.1.2.3')));
      expect((out['log'] as List).join('\n'), contains('BUILD from the last '
          'build'));
      expect(p.selectedProcessor?['roomName'], 'THMA 130');
    });

    test('keeps the config\'s own BUILD when there is no dist build',
        () async {
      final own = {...builtBuild, 'built_at': '2026-11-01T08:00:00'};
      final p = await opened(build: own);
      final out = await run(p, 'room.upload', {'room': 'thma-130'}) as Map;
      expect(uploadedConfig()['BUILD'], own);
      expect((out['build'] as Map)['source'], 'config');
      expect(sent.map((s) => s.remote), ['/config.json'],
          reason: 'no build, so no WhereUsed sheet is offered');
    });

    test('sends no BUILD when neither has one', () async {
      final p = await opened();
      final out = await run(p, 'room.upload', {'room': 'THMA 130'}) as Map;
      expect(uploadedConfig().containsKey('BUILD'), isFalse);
      expect((out['build'] as Map)['source'], 'none');
    });

    test('a dist build with no BUILD leaves the config\'s own', () async {
      final own = {...builtBuild};
      final p = await opened(build: own);
      writeDist(null);
      final out = await run(p, 'room.upload', {'room': 'THMA 130'}) as Map;
      expect(uploadedConfig()['BUILD'], own);
      expect((out['build'] as Map)['source'], 'config');
    });

    test('warns when the config names a driver the build did not ship',
        () async {
      final p = await opened();
      writeDist({
        ...builtBuild,
        'device_modules': ['avr_TR311'],
      });
      final out = await run(p, 'room.upload', {'room': 'THMA 130'}) as Map;
      expect((out['build'] as Map)['missingModules'], ['epsn_vp_Powerlite']);
      expect((out['log'] as List).join('\n'), contains('did not ship'));
    });

    test('extraFile: a path is sent, "" sends config.json alone', () async {
      final p = await opened();
      writeDist(builtBuild);
      final extra = path.join(dir.path, 'Other.csv');
      File(extra).writeAsStringSync('x');
      await run(p, 'room.upload', {'room': 'THMA 130', 'extraFile': extra});
      expect(sent.map((s) => s.remote), ['/config.json', '/Other.csv']);
      sent.clear();
      await run(p, 'room.upload', {'room': 'THMA 130', 'extraFile': ''});
      expect(sent.map((s) => s.remote), ['/config.json']);
    });

    test('refuses with no room open, or unsaved changes (409)', () async {
      await expectLater(
          run(provider(), 'room.upload', {'room': 'THMA 130'}), refused(409));
      final p = await opened();
      p.updateDeviceValue('PROJECTORDEVICE_1', 'model', 'Other');
      expect(p.roomHasUnsavedChanges, isTrue);
      await expectLater(
          run(p, 'room.upload', {'room': 'THMA 130'}), refused(409));
      expect(sent, isEmpty);
    });

    test('refuses an unknown room, another room, a missing file, an address '
        'or a password (400)', () async {
      final p = await opened();
      await expectLater(
          run(p, 'room.upload', {'room': 'XYZ 999'}), refused(400));
      await expectLater(
          run(p, 'room.upload', {'room': 'BSS 103'}), refused(400),
          reason: 'gve_bldg + gve_room say THMA 130');
      await expectLater(
          run(p, 'room.upload', {
            'room': 'THMA 130',
            'extraFile': path.join(dir.path, 'missing.csv'),
          }),
          refused(400));
      await expectLater(
          run(p, 'room.upload', {'room': 'THMA 130', 'ip': '10.1.2.3'}),
          refused(400));
      await expectLater(
          run(p, 'room.upload', {'room': 'THMA 130', 'password': 'x'}),
          refused(400));
      await expectLater(run(p, 'room.upload'), refused(400));
      expect(sent, isEmpty);
    });

    test('refuses with no saved password (409)', () async {
      final p = provider(password: '');
      await run(p, 'room.open', {'path': writeRoom()});
      if (p.roomHasUnsavedChanges) await run(p, 'room.save');
      await expectLater(
          run(p, 'room.upload', {'room': 'THMA 130'}), refused(409));
      expect(sent, isEmpty);
    });

    test('a failed transfer is a 502 without the address', () async {
      final p = await opened();
      p.sftpClientFactory = () => _FakeSftp(sent, succeed: false);
      await expectLater(
          run(p, 'room.upload', {'room': 'THMA 130'}),
          throwsA(isA<AgentApiError>()
              .having((e) => e.status, 'status', 502)
              .having((e) => e.message, 'message',
                  isNot(contains('10.1.2.3')))));
    });

    test('is marked as a write', () {
      expect(agentCommandsByName['room.upload']!.writes, isTrue);
      expect(agentCommandsByName['room.build']!.writes, isTrue);
    });
  });

  group('room.build', () {
    test('passes the options and returns each room\'s BUILD', () async {
      writeRoom();
      final p = await opened();
      runner.onRun = (args, onLine) async {
        onLine('--- Building room: THMA130 ---');
        writeDist(builtBuild);
        onLine('Success! Built files are available in dist');
        onLine('All 1 room(s) built and passed their platform checks.');
        return 0;
      };
      agentLocalBuildRunner = runner.call;
      final out = await run(p, 'room.build', {'rooms': ['thma130']}) as Map;
      expect(runner.args, contains('--prune-modules'));
      expect(runner.args, contains('THMA130'));
      expect(runner.root, tpl);
      final room = (out['rooms'] as List).single as Map;
      expect(room['status'], 'ready');
      expect(room['BUILD'], builtBuild);
      expect(room['drivers'],
          'Drivers pruned: 2 kept (avr_TR311, epsn_vp_Powerlite)');
      expect((room['logTail'] as List).first,
          '--- Building room: THMA130 ---');
    });

    test('all modules and skipped check come back unchecked', () async {
      final p = await opened();
      runner.onRun = (args, onLine) async {
        writeDist({
          'device_modules_pruned': false,
          'device_modules': <String>[],
          'built_at': '2026-12-28T21:30:00',
          'built_by': 'local_build.py',
        });
        return 0;
      };
      agentLocalBuildRunner = runner.call;
      final out = await run(p, 'room.build', {
        'rooms': 'THMA130',
        'prune': false,
        'skipCheck': true,
      }) as Map;
      expect(runner.args, containsAll(['--all-modules', '--skip-check']));
      final room = (out['rooms'] as List).single as Map;
      expect(room['status'], 'unchecked');
      expect(room['drivers'], 'All drivers');
    });

    test('not safe and failed rooms', () async {
      writeRoom(room: 'BSS103');
      final p = await opened();
      runner.onRun = (args, onLine) async {
        writeDist(builtBuild);
        onLine('Build failed: BSS103');
        onLine('Built, but NOT safe to upload: THMA130');
        return 1;
      };
      agentLocalBuildRunner = runner.call;
      final out =
          await run(p, 'room.build', {'rooms': ['THMA130', 'BSS103']}) as Map;
      final byRoom = {
        for (final r in out['rooms'] as List) (r as Map)['room']: r,
      };
      expect(byRoom['THMA130']!['status'], 'notSafe');
      expect(byRoom['BSS103']!['status'], 'failed');
      expect(byRoom['BSS103']!.containsKey('BUILD'), isFalse);
    });

    test('refuses no rooms, an unknown room, and unsaved changes', () async {
      final p = await opened();
      agentLocalBuildRunner = runner.call;
      await expectLater(run(p, 'room.build', {'rooms': []}), refused(400));
      await expectLater(
          run(p, 'room.build', {'rooms': ['NOPE1']}), refused(400));
      p.updateDeviceValue('PROJECTORDEVICE_1', 'model', 'Other');
      await expectLater(
          run(p, 'room.build', {'rooms': ['THMA130']}), refused(409));
      expect(runner.args, isNull, reason: 'Python never ran');
    });
  });

  group('BUILD section', () {
    test('summaries and missing drivers', () {
      final b = BuildInfo.from(builtBuild)!;
      expect(b.summary,
          'Drivers pruned: 2 kept (avr_TR311, epsn_vp_Powerlite)');
      expect(BuildInfo.from({'device_modules_pruned': false})!.summary,
          'All drivers');
      expect(
          modulesMissingFromBuild({
            'A': {'module': 'modules.device.avr_TR311'},
            'B': {'module': 'modules.device.extr_sw_DXP'},
            'keep_device_modules': ['modules.device.foo'],
          }, b),
          ['extr_sw_DXP', 'foo']);
    });

    test('the dist build is found from the config path or the room name',
        () {
      final cfg = writeRoom();
      writeDist(builtBuild);
      expect(builtRoomDirFor(cfg), path.join(tpl, 'dist', 'THMA130'));
      final loose = path.join(tpl, 'elsewhere', 'config.json');
      Directory(path.dirname(loose)).createSync(recursive: true);
      File(loose).writeAsStringSync('{}');
      expect(builtRoomDirFor(loose), isNull);
      expect(builtRoomDirFor(loose, roomName: 'THMA 130'),
          path.join(tpl, 'dist', 'THMA130'));
    });

    test('the build report flags drivers named but not shipped', () {
      writeDist({...builtBuild, 'device_modules': ['avr_TR311']});
      final r = reportBuiltRoom(path.join(tpl, 'dist', 'THMA130'))!;
      expect(r.missing, ['epsn_vp_Powerlite']);
      expect(r.lines('THMA130').last, contains('WARNING'));
    });

    test('opening and saving keeps BUILD as it came and does not flag it',
        () async {
      // The repo's own schema and template, as the app loads them.
      final schema = jsonDecode(File('ui_schema.json').readAsStringSync())
          as Map<String, dynamic>;
      final p = AppStateProvider(autoLoadSettings: false)
        ..templateFilePath = path.absolute('config.json');
      p.applyUiSchemaDoc(schema);
      final f = writeRoom(build: builtBuild);
      expect(await p.openConfigAtPath(f), isTrue);
      expect(p.roomConfig['BUILD'], builtBuild);
      final flagged =
          p.systemLogs.where((l) => l.contains('BUILD')).toList();
      expect(flagged, isEmpty, reason: flagged.join('\n'));

      // A template without BUILD: still not flagged (runtime_written).
      p.systemLogs.clear();
      p.flagUnknownKeys({'SYSTEM_SETUP': <String, dynamic>{}});
      expect(p.systemLogs.where((l) => l.contains("'BUILD")), isEmpty);

      p.updateDeviceValue('PROJECTORDEVICE_1', 'btn_name', 'Proj');
      final saved = await p.saveRoomInPlace();
      expect(File(saved).existsSync(), isTrue, reason: saved);
      final back = jsonDecode(File(f).readAsStringSync()) as Map;
      expect(back['BUILD'], builtBuild);
    });

    test('the template carries a blank BUILD and the schema describes it',
        () {
      final template = jsonDecode(File('config.json').readAsStringSync())
          as Map<String, dynamic>;
      expect(template['BUILD'], {
        'built_at': '',
        'built_by': '',
        'device_modules': <String>[],
        'device_modules_pruned': false,
      });
      final schema = jsonDecode(File('ui_schema.json').readAsStringSync())
          as Map<String, dynamic>;
      final fields = (schema['section_fields'] as Map)['BUILD'] as Map;
      for (final k in [
        'device_modules_pruned',
        'device_modules',
        'built_at',
        'built_by',
      ]) {
        final f = fields[k] as Map;
        expect(f['label'], isNotEmpty, reason: k);
        expect(f['description'], contains('do not edit'), reason: k);
        expect(f['helperText'], isNotEmpty, reason: k);
      }
      expect(((schema['fields'] as Map)['BUILD'] as Map)['label'],
          isNotEmpty);
    });
  });
}

/// A stand-in for local_build.py that records what it was asked.
class LocalBuildRunnerHolder {
  String? root;
  List<String>? args;
  Future<int> Function(List<String> args, void Function(String) onLine)?
      onRun;

  Future<int> call(String root, List<String> args,
      void Function(String line) onLine, void Function(Process) started) async {
    this.root = root;
    this.args = args;
    return await onRun?.call(args, onLine) ?? 0;
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as path;

import '../app_logger.dart';
import '../app_paths.dart';
import '../app_state.dart';
import '../changelog.dart';
import 'agent_commands.dart';

/// The agent API: a small JSON server on this PC only, so an agent (Claude
/// Code, a script) can read and fill in the open room, its estimate and the
/// project through the running app. Off unless turned on in App Config.
///
///   GET  /api            the commands and their arguments
///   GET  /api/docs       documentation/AGENT_API.md's text
///   GET  /api/status     same as the status command
///   POST /api/call       {"command": "room.set", "args": {...}}
///   POST /api/batch      {"calls": [{"command": ..., "args": ...}, ...]}
///
/// Every request but GET /api/health needs `Authorization: Bearer <token>`.
/// The token is new each start and is written, with the address, to
/// agent_api.json in the app's settings folder - see [connectionFile].
class AgentApiServer {
  AgentApiServer._();
  static final AgentApiServer instance = AgentApiServer._();

  static const int defaultPort = 47821;

  HttpServer? _server;
  AppStateProvider? _provider;
  String _token = '';

  /// One call at a time, in arrival order: a save waiting on disk must not
  /// have another agent's edit land in the middle of it.
  Future<void> _queue = Future.value();

  /// The newest call, for App Config's status line and the snack.
  final ValueNotifier<AgentApiActivity?> lastCall = ValueNotifier(null);

  /// Told of every call that changed something - main.dart shows it.
  void Function(AgentApiActivity activity)? onWrite;

  bool get running => _server != null;
  int get port => _server?.port ?? 0;
  String get token => _token;
  String get url => 'http://127.0.0.1:$port';

  /// Where the address and token are written for agents to read.
  static String? get connectionFile {
    final dir = userDataDirOrNull();
    return dir == null ? null : path.join(dir, 'agent_api.json');
  }

  /// Starts listening on 127.0.0.1:[port] (0 picks a free one). Returns ''
  /// or why it could not start.
  Future<String> start(AppStateProvider provider,
      {int port = defaultPort, bool writeConnectionFile = true}) async {
    await stop();
    _provider = provider;
    try {
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    } catch (e) {
      final why = 'Agent API could not listen on port $port: $e';
      unawaited(AppLogger.logInfo(why));
      return why;
    }
    _token = _newToken();
    _server!.listen(_handle, onError: (Object e) {
      unawaited(AppLogger.logInfo('Agent API connection error: $e'));
    });
    if (writeConnectionFile) await _writeConnectionFile();
    unawaited(AppLogger.logInfo('Agent API listening on $url.'));
    return '';
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    if (s == null) return;
    await s.close(force: true);
    final file = connectionFile;
    if (file != null) {
      try {
        final f = File(file);
        if (f.existsSync()) await f.delete();
      } catch (_) {}
    }
    unawaited(AppLogger.logInfo('Agent API stopped.'));
  }

  String _newToken() {
    final r = Random.secure();
    return [for (var i = 0; i < 32; i++) r.nextInt(256)]
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  Future<void> _writeConnectionFile() async {
    final file = connectionFile;
    if (file == null) return;
    try {
      await File(file).writeAsString(const JsonEncoder.withIndent('  ')
          .convert({
        'url': url,
        'port': port,
        'token': _token,
        'pid': pid,
        'version': kAppVersion,
        'docs': '$url/api/docs',
      }));
    } catch (e) {
      unawaited(AppLogger.logInfo('Agent API could not write $file: $e'));
    }
  }

  Future<void> _handle(HttpRequest request) async {
    final res = request.response;
    try {
      // A web page can reach 127.0.0.1 too; it always sends Origin, an
      // agent doesn't. And a name that isn't this PC is DNS rebinding.
      final host = (request.headers.host ?? '').toLowerCase();
      if (request.headers.value('origin') != null ||
          (host != '127.0.0.1' && host != 'localhost')) {
        return await _send(res, 403, {'ok': false, 'error': 'Refused.'});
      }
      final route = request.uri.path.replaceAll(RegExp(r'/+$'), '');
      if (request.method == 'GET' && route == '/api/health') {
        return await _send(res, 200, {'ok': true, 'version': kAppVersion});
      }
      final auth = request.headers.value('authorization') ?? '';
      if (auth != 'Bearer $_token') {
        return await _send(res, 401, {
          'ok': false,
          'error': 'Send "Authorization: Bearer <token>"; the token is in '
              '${connectionFile ?? 'agent_api.json'}.',
        });
      }
      switch ((request.method, route)) {
        case ('GET', '/api'):
          return await _send(res, 200, {
            'ok': true,
            'version': kAppVersion,
            'commands': [for (final c in agentCommands) c.toJson()],
          });
        case ('GET', '/api/docs'):
          res.headers.contentType = ContentType('text', 'markdown',
              charset: 'utf-8');
          res.write(await agentApiDocs());
          await res.close();
          return;
        case ('GET', '/api/status'):
          return await _send(res, 200, await _serial('status', const {}));
        case ('POST', '/api/call'):
          final body = await _readJson(request);
          final call = _callFrom(body);
          final out = await _serial(call.$1, call.$2);
          return await _send(res, out['ok'] == true ? 200 : out['status'] as int,
              out..remove('status'));
        case ('POST', '/api/batch'):
          final body = await _readJson(request);
          if (body is! Map) throw const AgentApiError('Send a JSON object.');
          final calls = body['calls'];
          if (calls is! List) {
            throw const AgentApiError('"calls" must be a list.');
          }
          final stopOnError = body['stopOnError'] != false;
          final results = <Map<String, dynamic>>[];
          for (final c in calls) {
            final call = _callFrom(c);
            final out = await _serial(call.$1, call.$2)
              ..remove('status');
            results.add({'command': call.$1, ...out});
            if (out['ok'] != true && stopOnError) break;
          }
          return await _send(res, 200, {
            'ok': results.every((r) => r['ok'] == true),
            'results': results,
          });
      }
      return await _send(res, 404, {
        'ok': false,
        'error': 'No such route. GET /api lists the commands.',
      });
    } on AgentApiError catch (e) {
      return await _send(res, e.status, {'ok': false, 'error': e.message});
    } catch (e, stack) {
      unawaited(AppLogger.logError('Agent API request failed', e, stack));
      return await _send(res, 500, {'ok': false, 'error': '$e'});
    }
  }

  Future<void> _send(
      HttpResponse res, int status, Map<String, dynamic> body) async {
    res.statusCode = status;
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(body));
    await res.close();
  }

  (String, Map<String, dynamic>) _callFrom(Object? body) {
    if (body is! Map) throw const AgentApiError('Send a JSON object.');
    final name = body['command'];
    if (name is! String || name.isEmpty) {
      throw const AgentApiError('"command" is required.');
    }
    final args = body['args'] ?? const <String, dynamic>{};
    if (args is! Map) throw const AgentApiError('"args" must be an object.');
    return (name, Map<String, dynamic>.from(args));
  }

  Future<Object?> _readJson(HttpRequest request) async {
    final text = await utf8.decoder.bind(request).join();
    if (text.length > 8 * 1024 * 1024) {
      throw const AgentApiError('The request is too large.', status: 413);
    }
    try {
      return jsonDecode(text);
    } catch (_) {
      throw const AgentApiError('The body is not valid JSON.');
    }
  }

  /// Runs one command after any still running; never throws.
  Future<Map<String, dynamic>> _serial(
      String name, Map<String, dynamic> args) {
    final done = Completer<Map<String, dynamic>>();
    _queue = _queue.then((_) async {
      done.complete(await call(name, args));
    });
    return done.future;
  }

  /// Runs one command against the app, outside HTTP too (the tests use it).
  Future<Map<String, dynamic>> call(
      String name, Map<String, dynamic> args) async {
    final provider = _provider;
    if (provider == null) {
      return {'ok': false, 'status': 503, 'error': 'The app is not ready.'};
    }
    final command = agentCommandsByName[name];
    try {
      final result = await runAgentCommand(provider, name, args);
      final activity = AgentApiActivity(name, DateTime.now(), ok: true);
      lastCall.value = activity;
      if (command?.writes == true) {
        unawaited(AppLogger.logInfo('Agent API: $name ${_brief(args)}'));
        onWrite?.call(activity);
      }
      return {'ok': true, 'result': result};
    } on AgentApiError catch (e) {
      lastCall.value =
          AgentApiActivity(name, DateTime.now(), ok: false, error: e.message);
      return {'ok': false, 'status': e.status, 'error': e.message};
    } catch (e, stack) {
      unawaited(AppLogger.logError('Agent API: $name failed', e, stack));
      lastCall.value =
          AgentApiActivity(name, DateTime.now(), ok: false, error: '$e');
      return {'ok': false, 'status': 500, 'error': '$e'};
    }
  }

  /// The arguments for the log, short: a whole config is not a log line.
  String _brief(Map<String, dynamic> args) {
    final s = jsonEncode(args);
    return s.length > 200 ? '${s.substring(0, 200)}...' : s;
  }

  /// For tests: points calls at [provider] without listening.
  @visibleForTesting
  void attachForTest(AppStateProvider provider) => _provider = provider;
}

/// One call, for the status line.
class AgentApiActivity {
  final String command;
  final DateTime at;
  final bool ok;
  final String error;
  const AgentApiActivity(this.command, this.at,
      {required this.ok, this.error = ''});
}

/// What GET /api/docs serves: documentation/AGENT_API.md, bundled with
/// the app as an asset.
Future<String> agentApiDocs() async {
  try {
    return await rootBundle.loadString('documentation/AGENT_API.md');
  } catch (_) {
    return '# Room Config Builder agent API\n\n'
        'GET /api lists every command with its arguments.\n';
  }
}

import 'dart:async';
import 'dart:io';
import 'dart:isolate';

/// [FREEZES]: `Directory(folder).watch()`, but run in a background isolate.
///
/// On Windows, dart:io handles every change event by running a
/// synchronous `FileSystemEntity.isDirectory` stat on the changed path
/// (`_WatchedPath.addEvent` -> `_isDirectoryIgnoringLinksSync`) on the
/// isolate that called watch(). On the UI isolate, a share that is slow to
/// answer that stat froze the window for 12-39 s (1.71.0, 2026-11-30: the
/// watchdog's stack sat in GetFileAttributesExW under the team presence
/// watcher). Here the stat blocks only the watcher's own isolate.
///
/// Emits the changed path of each event. An error from the watch is sent
/// on as a [FileSystemException] and ends the stream; the watch ending
/// ends the stream. Cancelling the subscription kills the isolate.
Stream<String> watchFolderInBackground(String folder) {
  // [iOS NO WATCH]: iOS has no folder watching. watch() used to throw at
  // once on the UI isolate, inside the caller's try/catch, and the caller's
  // poll timer did the work; from the isolate the same error arrived later
  // on the stream, where nothing caught it, and was logged as an ERROR on
  // every start. No events at all is what the callers expect here.
  if (!FileSystemEntity.isWatchSupported) return const Stream<String>.empty();
  late final StreamController<String> out;
  ReceivePort? port;
  Isolate? isolate;
  var cancelled = false;

  void finish() {
    port?.close();
    if (!out.isClosed) unawaited(out.close());
  }

  out = StreamController<String>(
    onListen: () async {
      final p = port = ReceivePort();
      p.listen((Object? msg) {
        if (msg is String) {
          out.add(msg);
        } else if (msg is List && msg.isNotEmpty) {
          // ['error', text] from _watchMain, or [error, stack] when the
          // isolate itself threw.
          final text = msg[0] == 'error' && msg.length > 1 ? msg[1] : msg[0];
          if (!out.isClosed) {
            out.addError(FileSystemException('$text', folder));
          }
          finish();
        } else {
          // null: the isolate exited (watch done, or it died).
          finish();
        }
      });
      try {
        final iso = await Isolate.spawn<(String, SendPort)>(
          _watchMain,
          (folder, p.sendPort),
          onExit: p.sendPort,
          onError: p.sendPort,
          errorsAreFatal: true,
          debugName: 'folder watch',
        );
        if (cancelled) {
          iso.kill(priority: Isolate.immediate);
        } else {
          isolate = iso;
        }
      } catch (e) {
        if (!cancelled && !out.isClosed) {
          out.addError(e);
          finish();
        }
      }
    },
    onCancel: () {
      cancelled = true;
      isolate?.kill(priority: Isolate.immediate);
      isolate = null;
      port?.close();
    },
  );
  return out.stream;
}

void _watchMain((String, SendPort) args) {
  final (folder, out) = args;
  Directory(folder).watch().listen(
        (e) => out.send(e.path),
        onError: (Object e) {
          out.send(['error', '$e']);
          Isolate.exit();
        },
        onDone: Isolate.exit,
        cancelOnError: true,
      );
}

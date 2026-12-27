import 'dart:async';
import 'dart:math' as math;

import '../building_project.dart';
import '../project_estimate.dart';
import '../room_sidecar.dart';

/// Disk snapshots for the active project. The editor supplies the live room.
/// Keep reads staged until a batch finishes so observers never see half a job.
class ProjectRoomStore {
  final rooms = <String, LoadedRoom>{};
  final stamps = <String, DateTime?>{};

  // LoadedRoom consumes only these sidecars. Flow also handles legacy files
  // that combined all parts. Keep checking timestamps on the whole document.
  static Future<LoadedRoom> _read(String path) => readRoomFromDiskAsync(
    path,
    parts: const {
      RoomSidecarPart.flow,
      RoomSidecarPart.racks,
      RoomSidecarPart.cost,
    },
  );

  static Future<(Map<String, LoadedRoom>, Map<String, DateTime?>)> readAll(
    BuildingProject job,
    String file,
    void Function(int, int) progress,
  ) async {
    final read = <String, LoadedRoom>{};
    final stamps = <String, DateTime?>{};
    progress(0, job.rooms.length);
    await _readInBatches(job.rooms, (ref) async {
      final absolute = BuildingProject.resolvePath(ref.configPath, file);
      // A save during the read must still be visible on the next check.
      stamps[ref.id] = await roomFilesModified(absolute);
      read[ref.id] = await _read(absolute);
      progress(read.length, job.rooms.length);
    });
    return (read, stamps);
  }

  /// Bound both metadata probes and file reads on network shares.
  static const int kRoomReadsAtOnce = 6;

  static Future<void> _readInBatches<T>(
    List<T> items,
    Future<void> Function(T) read,
  ) async {
    var next = 0;
    Future<void> worker() async {
      while (next < items.length) {
        await read(items[next++]);
      }
    }

    await Future.wait([
      for (var i = 0; i < math.min(items.length, kRoomReadsAtOnce); i++)
        worker(),
    ]);
  }

  // A targeted refresh must never cancel another batch's unrelated rooms.
  // Queue batches, while allowing concurrent reads within each one.
  Future<void>? _pendingRoomReads;
  bool _disposed = false;

  void dispose() => _disposed = true;

  Future<int> refresh({
    required BuildingProject job,
    required String file,
    required bool Function() isCurrent,
    required String Function() openPath,
    required bool Function(String, String) samePath,
    required void Function() onChanged,
    bool all = false,
    bool missingOnly = false,
    Map<String, String>? writtenPaths,
    void Function(int done, int total)? onProgress,
  }) async {
    bool stale() => _disposed || !isCurrent();
    // Written files changed whether or not this read finishes. Forget their
    // cached reads so the next price reads them from disk.
    int abandon() {
      if (writtenPaths == null || _disposed) return 0;
      var dropped = 0;
      for (final id in writtenPaths.keys) {
        stamps.remove(id);
        if (rooms.remove(id) != null) dropped++;
      }
      if (dropped > 0) onChanged();
      return 0;
    }

    final previous = _pendingRoomReads;
    final finished = Completer<void>();
    _pendingRoomReads = finished.future;
    try {
      if (previous != null) await previous;
      if (stale()) return abandon();
      final refs = <ProjectRoomRef>[];
      for (final ref in job.rooms) {
        if (missingOnly && rooms.containsKey(ref.id)) continue;
        final absolute = BuildingProject.resolvePath(ref.configPath, file);
        if (openPath().isNotEmpty && samePath(absolute, openPath())) {
          continue;
        }
        if (writtenPaths != null) {
          final saved = writtenPaths[ref.id];
          if (saved == null || !samePath(absolute, saved)) continue;
        }
        refs.add(ref);
      }
      var done = 0;
      onProgress?.call(0, refs.length);
      final updates = <String, (LoadedRoom, DateTime?)>{};
      await _readInBatches(refs, (ref) async {
        if (stale()) return;
        final absolute = BuildingProject.resolvePath(ref.configPath, file);
        final stamp = await roomFilesModified(absolute);
        if (stale()) return;
        if (all ||
            !rooms.containsKey(ref.id) ||
            !stamps.containsKey(ref.id) ||
            stamps[ref.id] != stamp) {
          updates[ref.id] = (await _read(absolute), stamp);
        }
        if (!stale()) onProgress?.call(++done, refs.length);
      });
      if (stale()) return abandon();
      if (updates.isEmpty) return 0;

      var applied = 0;
      for (final ref in job.rooms) {
        final update = updates[ref.id];
        if (update == null) continue;
        final (room, stamp) = update;
        final absolute = BuildingProject.resolvePath(ref.configPath, file);
        if (!samePath(absolute, room.configPath) ||
            (openPath().isNotEmpty && samePath(absolute, openPath()))) {
          continue;
        }
        rooms[ref.id] = room;
        stamps[ref.id] = stamp;
        applied++;
      }
      if (applied > 0) onChanged();
      return applied;
    } finally {
      if (identical(_pendingRoomReads, finished.future)) {
        _pendingRoomReads = null;
      }
      finished.complete();
    }
  }
}

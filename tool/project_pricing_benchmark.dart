// Run with flutter test --no-pub -r expanded tool/project_pricing_benchmark.dart
// Set PRICING_BENCH_DIR to an existing private scratch folder to also exercise
// a share. Only a unique temporary child of that directory is used.
import 'dart:convert';
import 'dart:io';

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/av_device_library.dart';
import 'package:extron_configurator/av_flow_model.dart';
import 'package:extron_configurator/building_project.dart';
import 'package:extron_configurator/project_estimate.dart';
import 'package:extron_configurator/room_sidecar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

void main() {
  final share = Platform.environment['PRICING_BENCH_DIR'];
  for (final (storage, root) in [
    ('local', Directory.systemTemp),
    if (share != null && share.isNotEmpty) ('share', Directory(share)),
  ]) {
    for (final count in [10, 50, 100]) {
      test('$storage $count rooms', () async {
        final dir = await root.createTemp('rcb_bench_');
        addTearDown(() => dir.delete(recursive: true));
        final p = AppStateProvider(autoLoadSettings: false);
        addTearDown(p.dispose);
        p.newProject(name: 'Benchmark');
        p.avDeviceLibrary = AvDeviceLibrary.empty();
        final nodes = <AvNode>[];
        for (var n = 0; n < 25; n++) {
          final model = 'Model $n';
          p.avDeviceLibrary.upsert(
            AvDeviceTemplate(
              model: model,
              category: 'Display',
              price: 100,
              ports: const [],
            ),
          );
          nodes.add(
            AvNode(
              id: 'D$n',
              label: 'Display $n',
              model: model,
              pos: Offset.zero,
              ports: const [],
            ),
          );
        }
        final flow = jsonEncode({
          'nodes': nodes.map((n) => n.toJson()).toList(),
        });
        for (var i = 0; i < count; i++) {
          final file = path.join(dir.path, 'r${i}_config.json');
          File(file).writeAsStringSync(
            jsonEncode({
              'SYSTEM_SETUP': {
                'gve_bldg': i.isEven ? 'A' : 'B',
                'gui_full_room_name': 'Room $i',
              },
            }),
          );
          File(roomSidecarPath(file, RoomSidecarPart.flow))
            ..createSync(recursive: true)
            ..writeAsStringSync(flow);
          p.project.rooms.add(ProjectRoomRef(id: 'r$i', configPath: file));
        }
        p.currentConfigPath = p.project.rooms.first.configPath;
        p.roomConfig = jsonDecode(File(p.currentConfigPath).readAsStringSync());
        p.loadAvFlowForCurrentConfig();
        p.notifyListeners();
        final expected = count * 2500;
        await p.preloadProjectRooms();
        expect(p.priceProject().grandTotal, expected);

        void report(String action, List<int> samples) {
          samples.sort();
          stdout.writeln(
            'BENCH $storage $count $action n=${samples.length} '
            'median_us=${samples[samples.length ~/ 2]} '
            'p90_us=${samples[(samples.length * .9).ceil() - 1]}',
          );
        }

        void measure(
          String name,
          double Function(int) run,
          double Function(int) target,
        ) {
          final times = <int>[];
          for (var i = 0; i < 36; i++) {
            final timer = Stopwatch()..start();
            final actual = run(i);
            timer.stop();
            expect(actual, closeTo(target(i), .001));
            if (i >= 5) times.add(timer.elapsedMicroseconds);
          }
          report(name, times);
        }

        measure('edit', (i) {
          p.setAvCostPrice('model:model 0', 100.0 + i);
          return p.priceProject().grandTotal;
        }, (i) => expected + i.toDouble());
        p.setAvCostPrice('model:model 0', null);
        p.priceProject();
        measure('filter', (i) {
          p.setProjectBuildingShown(i.isEven ? 'B' : 'A', true);
          p.setProjectBuildingShown(i.isEven ? 'A' : 'B', false);
          return p.priceProjectShown().grandTotal;
        }, (_) => expected / 2);
        p.showAllProjectBuildings();
        measure('catalog', (i) {
          p.avDeviceLibrary.upsert(
            AvDeviceTemplate(
              model: 'Model 0',
              category: 'Display',
              price: 100.0 + i,
              ports: const [],
            ),
          );
          p.notifyListeners();
          return p.priceProject().grandTotal;
        }, (i) => expected + count * i.toDouble());

        final times = <int>[];
        for (var i = 0; i < 6; i++) {
          final timer = Stopwatch()..start();
          final read = await p.refreshProjectRoomsInBackground();
          final total = p.priceProject().grandTotal;
          timer.stop();
          expect(read, count - 1);
          expect(total, expected + count * 35);
          if (i > 0) times.add(timer.elapsedMicroseconds);
        }
        report('refresh', times);

        // Alternate which implementation runs first to reduce drift from
        // JIT warm-up, GC and other processes. Both see the same snapshots.
        // File I/O, editing, and building the room map are outside this timer.
        final cache = ProjectRoomPriceCache();
        for (final action in ['edit', 'filter', 'catalog']) {
          final uncached = <int>[];
          final cached = <int>[];
          for (var i = 0; i < 36; i++) {
            final hidden = <String>{};
            if (action == 'edit') {
              p.setAvCostPrice('model:model 0', 150.0 + i);
            } else if (action == 'filter') {
              hidden.add(i.isEven ? 'A' : 'B');
            } else {
              p.avDeviceLibrary.upsert(
                AvDeviceTemplate(
                  model: 'Model 0',
                  category: 'Display',
                  price: 100.0 + i,
                  ports: const [],
                ),
              );
              p.notifyListeners();
            }
            final rooms = {
              for (final r in p.projectRoomsUnpriced()) r.ref.id: r.room,
            };
            ProjectEstimate run(bool reuse) {
              final timer = Stopwatch()..start();
              final result = computeProjectEstimate(
                project: p.project,
                projectPath: p.currentProjectPath,
                library: p.avDeviceLibrary,
                rates: p.laborRates,
                baseCosts: p.baseCosts,
                tier: p.pricingTier,
                defaultTaxPercent: p.defaultTaxPercent,
                moduleForModel: p.moduleForModel,
                deviceCountMap: p.uiSchema.deviceCountMap,
                hiddenBuildings: hidden,
                rooms: rooms,
                roomPrices: reuse ? cache : null,
              );
              timer.stop();
              if (i >= 5) {
                (reuse ? cached : uncached).add(timer.elapsedMicroseconds);
              }
              return result;
            }

            final first = run(i.isEven);
            final second = run(i.isOdd);
            expect(first.grandTotal, second.grandTotal);
            expect(
              first.rooms.map((r) => r.total),
              second.rooms.map((r) => r.total),
            );
            expect(
              first.master.map((l) => (l.key, l.qty, l.total)),
              second.master.map((l) => (l.key, l.qty, l.total)),
            );
          }
          report('${action}_uncached', uncached);
          report('${action}_cached', cached);
          p.setAvCostPrice('model:model 0', null);
          p.priceProject();
        }
      }, timeout: const Timeout(Duration(minutes: 5)));
    }
  }
}

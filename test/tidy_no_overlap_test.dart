import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/av_device_library.dart';
import 'package:extron_configurator/av_flow_layout.dart';
import 'package:extron_configurator/av_flow_model.dart';
import 'package:extron_configurator/av_flow_routing.dart';
import 'package:extron_configurator/av_flow_view.dart';
import 'package:extron_configurator/schematic_layout.dart';
import 'package:extron_configurator/schematic_view.dart';
import 'package:extron_configurator/ui_schema.dart';

/// After Tidy layout no two lines lie on top of each other: on the AV Flow
/// no two runs share a stretch of line, and on the schematic no two lines
/// cross or run through a box.
void main() {
  late UiSchema schema;
  late AvDeviceLibrary library;

  setUpAll(() async {
    schema = await UiSchema.load(explicitPath: 'ui_schema.json');
    library = await AvDeviceLibrary.load(explicitPath: 'av_devices.json');
  });

  /// Pairs of runs with a stretch of line within [kRunMinGap] of each other.
  /// Runs off the same connector are allowed to meet there.
  List<String> overlaps(
    Map<String, List<Offset>> routes,
    List<AvCable> cables,
  ) {
    final byId = {for (final c in cables) c.id: c};
    final found = <String>[];
    final ids = routes.keys.toList();
    for (var i = 0; i < ids.length; i++) {
      for (var j = i + 1; j < ids.length; j++) {
        final a = byId[ids[i]]!, b = byId[ids[j]]!;
        if ((a.fromNodeId == b.fromNodeId && a.fromPortId == b.fromPortId) ||
            (a.toNodeId == b.toNodeId && a.toPortId == b.toPortId)) {
          continue;
        }
        final p = routes[ids[i]]!, q = routes[ids[j]]!;
        var hit = false;
        for (var s = 0; s + 1 < p.length && !hit; s++) {
          for (var t = 0; t + 1 < q.length && !hit; t++) {
            final (a1, a2, b1, b2) = (p[s], p[s + 1], q[t], q[t + 1]);
            final ah = (a1.dy - a2.dy).abs() < 0.5;
            final bh = (b1.dy - b2.dy).abs() < 0.5;
            final av = (a1.dx - a2.dx).abs() < 0.5;
            final bv = (b1.dx - b2.dx).abs() < 0.5;
            if (ah && bh) {
              hit = (a1.dy - b1.dy).abs() < kRunMinGap &&
                  math.min(math.max(a1.dx, a2.dx), math.max(b1.dx, b2.dx)) -
                          math.max(math.min(a1.dx, a2.dx),
                              math.min(b1.dx, b2.dx)) >
                      6;
            } else if (av && bv) {
              hit = (a1.dx - b1.dx).abs() < kRunMinGap &&
                  math.min(math.max(a1.dy, a2.dy), math.max(b1.dy, b2.dy)) -
                          math.max(math.min(a1.dy, a2.dy),
                              math.min(b1.dy, b2.dy)) >
                      6;
            }
          }
        }
        if (hit) found.add('${ids[i]} / ${ids[j]}');
      }
    }
    return found;
  }

  /// A room drawn from its config: a PC, laptop plates, a doc cam and a
  /// camera into a DTP matrix, two projectors, a power controller.
  AppStateProvider configRoom() {
    final p = AppStateProvider(autoLoadSettings: false)
      ..uiSchema = schema
      ..avDeviceLibrary = library;
    p.roomConfig['SYSTEM_SETUP'] = <String, dynamic>{
      'dev_projectors': '2',
      'dev_switchers': '1',
      'dev_power_controllers': '1',
      'input_pc': '1',
      'input_hdmi': '4',
      'input_doc_cam': '6',
      'input_inst_cam': '7',
      'output_proj_1': '3B',
      'output_proj_2': '1A',
      'dev_usb_switchers': '1',
      'power1_outlet_1': 'PC',
      'power1_outlet_2': 'Switch',
      'power1_outlet_6': 'Doc\\rCam',
    };
    p.roomConfig['CAMERADEVICE_1'] = <String, dynamic>{
      'name': 'Camera - TR311',
      'model': 'TR311',
      'com_type': 'Network',
    };
    p.roomConfig['POWERDEVICE_1'] = <String, dynamic>{
      'name': 'Power Controller - APC AP7900B',
      'model': 'AP7900B',
      'com_type': 'Network',
    };
    for (final i in [1, 2]) {
      p.roomConfig['PROJECTORDEVICE_$i'] = <String, dynamic>{
        'name': 'Projector $i - PowerLite L630U',
        'model': 'PowerLite L630U',
        'input': 'HDMI',
        'com_type': 'Network',
      };
    }
    p.roomConfig['SWITCHERDEVICE_1'] = <String, dynamic>{
      'name': 'Switcher - DTP CrossPoint 84 4K IPCP MA 70',
      'model': 'DTP CrossPoint 84 4K IPCP MA 70',
      'com_type': 'Network',
    };
    p.roomConfig['USBDEVICE_1'] = <String, dynamic>{
      'name': 'USB Switcher - Toggle',
      'model': 'Toggle',
      'com_type': 'Serial',
    };
    var y = 0.0;
    for (final key in const [
      'SWITCHERDEVICE_1',
      'PROJECTORDEVICE_1',
      'PROJECTORDEVICE_2',
      'CAMERADEVICE_1',
      'POWERDEVICE_1',
      'USBDEVICE_1',
    ]) {
      final dev = p.roomConfig[key] as Map;
      final template = p.avDeviceLibrary
          .resolve(configKey: key, model: dev['model'].toString());
      p.addAvNode(AvNode(
        id: key,
        label: dev['name'].toString(),
        model: dev['model'].toString(),
        pos: Offset(40, y += 40),
        ports: withPowerInlet(template.ports, template.powerInput),
        fromConfig: true,
      ));
    }
    autoDrawRoutingFromConfig(p, evenForEstimate: true);
    return p;
  }

  /// A switcher with [inputs] sources and [outputs] displays, each display
  /// and source also on a power controller.
  AppStateProvider handRoom(int inputs, int outputs) {
    final p = AppStateProvider(autoLoadSettings: false)
      ..uiSchema = schema
      ..avDeviceLibrary = library;
    AvPort port(String id, PortDirection dir, PortSide side,
            [SignalType s = SignalType.hdmi]) =>
        AvPort(id: id, label: id, signal: s, direction: dir, side: side);
    final power = powerInletPort(PowerInput.mains);
    p.addAvNode(AvNode(
      id: 'SWITCHERDEVICE_1',
      label: 'Switcher',
      model: '',
      pos: Offset.zero,
      ports: [
        for (var i = 1; i <= inputs; i++)
          port('in$i', PortDirection.input, PortSide.left),
        for (var i = 1; i <= outputs; i++)
          port('out$i', PortDirection.output, PortSide.right),
        power,
      ],
    ), recordUndo: false);
    p.addAvNode(AvNode(
      id: 'POWERDEVICE_1',
      label: 'Power',
      model: '',
      pos: Offset.zero,
      ports: [
        for (var i = 1; i <= inputs + outputs + 1; i++)
          port('ac$i', PortDirection.output, PortSide.right,
              SignalType.power),
      ],
    ), recordUndo: false);
    for (var i = 1; i <= inputs; i++) {
      p.addAvNode(AvNode(
        id: 'AVSOURCE_INPUT_$i',
        label: 'Source $i',
        model: '',
        pos: Offset(0, i * 30.0),
        ports: [port('out', PortDirection.output, PortSide.right), power],
      ), recordUndo: false);
    }
    for (var i = 1; i <= outputs; i++) {
      p.addAvNode(AvNode(
        id: 'PROJECTORDEVICE_$i',
        label: 'Display $i',
        model: '',
        pos: Offset(0, i * 30.0),
        ports: [port('in', PortDirection.input, PortSide.left), power],
      ), recordUndo: false);
    }
    var n = 0;
    void cable(String from, String fp, String to, String tp,
        [SignalType s = SignalType.hdmi]) {
      p.avCables.add(AvCable(
        id: 'C${++n}',
        fromNodeId: from,
        fromPortId: fp,
        toNodeId: to,
        toPortId: tp,
        signal: s,
      ));
    }

    for (var i = 1; i <= inputs; i++) {
      cable('AVSOURCE_INPUT_$i', 'out', 'SWITCHERDEVICE_1', 'in$i');
    }
    for (var i = 1; i <= outputs; i++) {
      cable('SWITCHERDEVICE_1', 'out$i', 'PROJECTORDEVICE_$i', 'in');
    }
    var ac = 0;
    for (final id in [
      'SWITCHERDEVICE_1',
      for (var i = 1; i <= inputs; i++) 'AVSOURCE_INPUT_$i',
      for (var i = 1; i <= outputs; i++) 'PROJECTORDEVICE_$i',
    ]) {
      cable('POWERDEVICE_1', 'ac${++ac}', id, kPowerPortId, SignalType.power);
    }
    return p;
  }

  List<String> tidyThenOverlaps(AppStateProvider p) {
    p.arrangeAvNodes(tidyAvLayout(p.avNodes, library, cables: p.avCables));
    final model = buildAvFlowModel(p);
    final routes = routeAvRuns(model);
    // Every run on the page, none drawn off its edge.
    for (final e in routes.entries) {
      for (final q in e.value) {
        expect(q.dx, inInclusiveRange(0, model.canvasSize.width),
            reason: e.key);
        expect(q.dy, inInclusiveRange(0, model.canvasSize.height),
            reason: e.key);
      }
    }
    return overlaps(routes, model.cables);
  }

  group('AV Flow tidy', () {
    test('a room drawn from its config has no runs on top of each other',
        () {
      final p = configRoom();
      expect(p.avCables.length, greaterThan(6));
      expect(tidyThenOverlaps(p), isEmpty);
    });

    for (final (ins, outs) in [(4, 2), (8, 4), (12, 8)]) {
      test('$ins sources and $outs displays on power: no runs overlap', () {
        expect(tidyThenOverlaps(handRoom(ins, outs)), isEmpty);
      });
    }

    test('two runs in one corridor are spread onto tracks of their own', () {
      // Both drawn down x = 100 over the same stretch.
      final routes = {
        'A': const [
          Offset(0, 0),
          Offset(18, 0),
          Offset(100, 0),
          Offset(100, 200),
          Offset(182, 200),
          Offset(200, 200),
        ],
        'B': const [
          Offset(0, 50),
          Offset(18, 50),
          Offset(100, 50),
          Offset(100, 250),
          Offset(182, 250),
          Offset(200, 250),
        ],
      };
      final out = spreadOverlappingRuns(routes);
      final xa = out['A']![1].dx, xb = out['B']![1].dx;
      expect((xa - xb).abs(), greaterThanOrEqualTo(kRunMinGap));
      // Ends stay on their connectors.
      expect(out['A']!.first, routes['A']!.first);
      expect(out['B']!.last, routes['B']!.last);
    });

    test('a spread never pushes a run off the page', () {
      // Four runs down the far left edge, x = 12.
      final routes = {
        for (var i = 0; i < 4; i++)
          'R$i': [
            Offset(60, 20.0 + i * 30),
            Offset(42, 20.0 + i * 30),
            Offset(12, 20.0 + i * 30),
            Offset(12, 400.0 + i * 30),
            Offset(42, 400.0 + i * 30),
            Offset(60, 400.0 + i * 30),
          ],
      };
      const page = Rect.fromLTWH(0, 0, 800, 600);
      final out = spreadOverlappingRuns(routes, bounds: page);
      final xs = {for (final r in out.values) r[2].dx};
      expect(xs, hasLength(4));
      for (final x in xs) {
        expect(x, greaterThanOrEqualTo(page.left + kRunPageMargin));
      }
    });

    test('a spread never pushes a run into a box', () {
      final routes = {
        'A': const [
          Offset(0, 0),
          Offset(100, 0),
          Offset(100, 200),
          Offset(200, 200),
        ],
        'B': const [
          Offset(0, 50),
          Offset(100, 50),
          Offset(100, 250),
          Offset(200, 250),
        ],
      };
      // A box hard against the right of the corridor.
      const box = Rect.fromLTRB(103, -50, 180, 300);
      final out = spreadOverlappingRuns(routes, obstacles: const [box]);
      for (final r in out.values) {
        for (var i = 1; i + 2 < r.length; i++) {
          expect(r[i].dx, lessThan(box.left));
        }
      }
    });
  });

  group('Schematic tidy', () {
    SchematicNode node(String id, ConnType conn) => SchematicNode(
          id: id,
          title: id,
          subtitle: '',
          icon: Icons.device_hub,
          conn: conn,
          pos: Offset.zero,
        );
    SchematicEdge edge(String from, String to) =>
        SchematicEdge(fromId: from, toId: to, color: const Color(0xFF000000));

    /// A room: [network] devices on the IDF, [serial] on the processor, a
    /// touch panel, and [soe] devices on the first network device (the
    /// switcher).
    (List<SchematicNode>, List<SchematicEdge>) room(
        int network, int serial, int soe) {
      final nodes = [
        node(kSchematicProcessor, ConnType.network),
        node(kSchematicIdf, ConnType.network),
        node(kSchematicTouchPanel, ConnType.touchpanel),
        for (var i = 1; i <= network; i++) node('NET_$i', ConnType.network),
        for (var i = 1; i <= serial; i++) node('SER_$i', ConnType.serial),
        for (var i = 1; i <= soe; i++) node('SOE_$i', ConnType.soe),
      ];
      final edges = [
        edge(kSchematicIdf, kSchematicProcessor),
        edge(kSchematicTouchPanel, kSchematicIdf),
        for (var i = 1; i <= network; i++) edge('NET_$i', kSchematicIdf),
        for (var i = 1; i <= serial; i++)
          edge('SER_$i', kSchematicProcessor),
        for (var i = 1; i <= soe; i++) edge('SOE_$i', 'NET_1'),
      ];
      return (nodes, edges);
    }

    /// Lines that cross another line or pass through a box not their own.
    List<String> problems(
      List<SchematicNode> nodes,
      List<SchematicEdge> edges,
      Map<String, Offset> at,
    ) {
      Offset centre(String id) =>
          at[id]! + const Offset(kNodeWidth / 2, kNodeHeight / 2);
      Rect box(String id) => (at[id]! & const Size(kNodeWidth, kNodeHeight));
      bool cross(Offset a, Offset b, Offset c, Offset d) {
        double turn(Offset p, Offset q, Offset r) =>
            (q.dx - p.dx) * (r.dy - p.dy) - (q.dy - p.dy) * (r.dx - p.dx);
        return turn(c, d, a) * turn(c, d, b) < 0 &&
            turn(a, b, c) * turn(a, b, d) < 0;
      }

      final out = <String>[];
      for (final e in edges) {
        final a = centre(e.fromId), b = centre(e.toId);
        for (final n in nodes) {
          if (n.id == e.fromId || n.id == e.toId) continue;
          final r = box(n.id).inflate(6);
          for (var k = 1; k < 48; k++) {
            if (r.contains(Offset.lerp(a, b, k / 48)!)) {
              out.add('${e.autoId} through ${n.id}');
              break;
            }
          }
        }
      }
      for (var i = 0; i < edges.length; i++) {
        for (var j = i + 1; j < edges.length; j++) {
          final e = edges[i], f = edges[j];
          if ({e.fromId, e.toId}.intersection({f.fromId, f.toId}).isNotEmpty) {
            continue;
          }
          if (cross(centre(e.fromId), centre(e.toId), centre(f.fromId),
              centre(f.toId))) {
            out.add('${e.autoId} crosses ${f.autoId}');
          }
        }
      }
      return out;
    }

    for (final (net, ser, soe) in [
      (4, 3, 0),
      (6, 4, 2),
      (10, 6, 3),
      (24, 10, 4),
      (40, 2, 0),
    ]) {
      test('$net network, $ser serial, $soe SoE: no line crosses or overlaps',
          () {
        final (nodes, edges) = room(net, ser, soe);
        final at = tidySchematic(nodes, edges);
        expect(at.keys.toSet(), nodes.map((n) => n.id).toSet());
        final rects = [
          for (final p in at.values)
            p & const Size(kNodeWidth, kNodeHeight),
        ];
        for (var i = 0; i < rects.length; i++) {
          for (var j = i + 1; j < rects.length; j++) {
            expect(rects[i].overlaps(rects[j]), isFalse);
          }
        }
        expect(problems(nodes, edges, at), isEmpty);
        // Nothing off the top or left of the page.
        for (final p in at.values) {
          expect(p.dx, greaterThanOrEqualTo(0));
          expect(p.dy, greaterThanOrEqualTo(0));
        }
      });
    }

    test('a box with no line goes in a row underneath', () {
      final (nodes, edges) = room(3, 2, 0);
      final loose = node('EXTRA_1', ConnType.network);
      final at = tidySchematic([...nodes, loose], edges);
      final lowest = [
        for (final n in nodes) at[n.id]!.dy,
      ].reduce(math.max);
      expect(at['EXTRA_1']!.dy, greaterThan(lowest));
    });
  });
}

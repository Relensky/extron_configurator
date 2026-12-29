import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'app_state.dart' show kSchematicProcessor;
import 'schematic_view.dart';

/// ============================================================================
///  TIDY SCHEMATIC
/// ============================================================================
///  The control schematic is a tree: the processor at the root, the IDF and
///  the serial devices on it, the network devices on the IDF, the SoE devices
///  on their switcher. Tidy draws it as fans: each box's devices spread round
///  it in a wedge of their own, facing away from the line that feeds it.
///
///  Every subtree sits in its own wedge and its own circle, so no line
///  crosses another and none runs through a box. A hub with many devices puts
///  them on two staggered rings, each line passing between the boxes of the
///  inner ring, so a big room stays compact.
///
///  Boxes with no line to the processor (related equipment) go in a row
///  underneath.
/// ============================================================================

/// Space between two boxes.
const double kSchematicGap = 50;

/// Leaves on a hub before they are worth staggering on two rings.
const int _kTwoRingMin = 6;

/// Where each box goes: id -> new top-left. [edges] are the lines drawn; the
/// hand-drawn ones do not shape the layout. Without any, every box hangs off
/// the processor.
Map<String, Offset> tidySchematic(
  List<SchematicNode> nodes, [
  List<SchematicEdge> edges = const [],
]) {
  const w = kNodeWidth, h = kNodeHeight, margin = 40.0;
  final halfDiag = math.sqrt(w * w + h * h) / 2;
  // A leaf box with half a gap round it.
  final r0 = halfDiag + kSchematicGap / 2;

  final byId = {for (final n in nodes) n.id: n};
  final root = byId[kSchematicProcessor];

  // --- the tree ---------------------------------------------------------
  final children = <String, List<String>>{};
  final inTree = <String>{};
  if (root != null) {
    final parentOf = <String, String>{};
    if (edges.isEmpty) {
      for (final n in nodes) {
        if (n.id != root.id) parentOf[n.id] = root.id;
      }
    } else {
      for (final e in edges) {
        if (e.custom || e.fromId == e.toId || e.fromId == root.id) continue;
        if (!byId.containsKey(e.fromId) || !byId.containsKey(e.toId)) continue;
        parentOf.putIfAbsent(e.fromId, () => e.toId);
      }
    }
    bool reachesRoot(String id) {
      final seen = <String>{};
      var at = id;
      while (at != root.id) {
        if (!seen.add(at)) return false;
        final up = parentOf[at];
        if (up == null) return false;
        at = up;
      }
      return true;
    }

    inTree.add(root.id);
    for (final n in nodes) {
      if (n.id == root.id || !reachesRoot(n.id)) continue;
      inTree.add(n.id);
      children.putIfAbsent(parentOf[n.id]!, () => []).add(n.id);
    }
    // Like with like: the serial devices together, the network ones...
    for (final list in children.values) {
      list.sort((x, y) {
        final a = byId[x]!, b = byId[y]!;
        final byConn = a.conn.index.compareTo(b.conn.index);
        if (byConn != 0) return byConn;
        if (a.related != b.related) return a.related ? 1 : -1;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    }
  }

  // --- how much room each subtree needs -------------------------------
  final plans = <String, _Fan>{};
  _Fan plan(String id, bool isRoot) {
    final cached = plans[id];
    if (cached != null) return cached;
    final kids = children[id] ?? const <String>[];
    final leaves = [
      for (final k in kids)
        if ((children[k] ?? const []).isEmpty) k,
    ];
    final subs = [
      for (final k in kids)
        if ((children[k] ?? const []).isNotEmpty) k,
    ];
    final subRadius = {for (final s in subs) s: plan(s, false).radius};
    final arc = isRoot ? 2 * math.pi : 1.5 * math.pi;
    final tMin = r0 + halfDiag + kSchematicGap / 2;

    _Fan build(bool twoRing) {
      double distance(String s, double t) =>
          math.max(t, subRadius[s]! + halfDiag + kSchematicGap / 2);
      double leafPitch(double t) => twoRing
          ? math.asin(math.min(1, r0 / t))
          : 2 * math.asin(math.min(1, r0 / t));
      double need(double t) {
        var a = leaves.isEmpty
            ? 0.0
            : leafPitch(t) * (leaves.length + (twoRing ? 1 : 0));
        for (final s in subs) {
          a += 2 * math.asin(math.min(1, subRadius[s]! / distance(s, t)));
        }
        return a;
      }

      var t = tMin;
      if (need(t) > arc) {
        var lo = tMin, hi = tMin * 2;
        while (need(hi) > arc) {
          hi *= 2;
        }
        for (var i = 0; i < 60; i++) {
          final mid = (lo + hi) / 2;
          if (need(mid) > arc) {
            lo = mid;
          } else {
            hi = mid;
          }
        }
        t = hi;
      }
      var radius = halfDiag;
      if (leaves.isNotEmpty) {
        radius = math.max(radius, t + (twoRing ? 2 * r0 : 0) + r0);
      }
      for (final s in subs) {
        radius = math.max(radius, distance(s, t) + subRadius[s]!);
      }
      return _Fan(
        leaves: leaves,
        subs: subs,
        twoRing: twoRing,
        ring: t,
        leafPitch: leaves.isEmpty ? 0 : leafPitch(t),
        distance: {for (final s in subs) s: distance(s, t)},
        wedge: {
          for (final s in subs)
            s: 2 * math.asin(math.min(1, subRadius[s]! / distance(s, t))),
        },
        need: need(t),
        arc: arc,
        radius: radius,
      );
    }

    var best = build(false);
    if (leaves.length >= _kTwoRingMin) {
      final staggered = build(true);
      if (staggered.radius < best.radius) best = staggered;
    }
    return plans[id] = best;
  }

  // --- placing it --------------------------------------------------------
  final centres = <String, Offset>{};
  Offset toward(double angle, double distance) =>
      Offset(math.cos(angle) * distance, math.sin(angle) * distance);

  void place(String id, Offset centre, double away, bool isRoot) {
    centres[id] = centre;
    final p = plan(id, isRoot);
    if (p.need <= 0) return;
    // Spare room spread evenly; round a hub, not so far the fan turns back
    // toward the line feeding it.
    final scale = isRoot ? p.arc / p.need : math.min(p.arc / p.need, 1.4);
    final pitch = p.leafPitch * scale;
    final pad = p.twoRing ? pitch / 2 : 0.0;
    final leafSpan =
        p.leaves.isEmpty ? 0.0 : pitch * p.leaves.length + 2 * pad;
    final wedges = [for (final s in p.subs) p.wedge[s]! * scale];

    // The processor's subtrees (the IDF) on the left, its own devices on
    // the right; any other hub fans out facing away from its feed.
    double a;
    if (isRoot) {
      a = wedges.isNotEmpty
          ? math.pi - wedges.first / 2
          : -math.pi / 2 - pitch / 2;
    } else {
      a = away - (leafSpan + wedges.fold<double>(0, (s, x) => s + x)) / 2;
    }
    for (final (i, s) in p.subs.indexed) {
      final angle = a + wedges[i] / 2;
      place(s, centre + toward(angle, p.distance[s]!), angle, false);
      a += wedges[i];
    }
    a += pad;
    for (final (i, leaf) in p.leaves.indexed) {
      final angle = a + pitch * (i + 0.5);
      final distance = p.twoRing && i.isOdd ? p.ring + 2 * r0 : p.ring;
      centres[leaf] = centre + toward(angle, distance);
    }
  }

  if (root != null) place(root.id, Offset.zero, 0, true);

  // --- onto the page -----------------------------------------------------
  final out = <String, Offset>{};
  if (centres.isNotEmpty) {
    var left = double.infinity, top = double.infinity;
    for (final c in centres.values) {
      left = math.min(left, c.dx - w / 2);
      top = math.min(top, c.dy - h / 2);
    }
    for (final e in centres.entries) {
      out[e.key] = e.value -
          const Offset(w / 2, h / 2) -
          Offset(left, top) +
          const Offset(margin, margin);
    }
  }

  // Boxes with no line to the processor: a row underneath.
  var bottom = margin - kSchematicGap;
  for (final p in out.values) {
    bottom = math.max(bottom, p.dy + h);
  }
  var x = margin;
  for (final n in nodes) {
    if (inTree.contains(n.id)) continue;
    out[n.id] = Offset(x, bottom + kSchematicGap);
    x += w + kSchematicGap;
  }
  return out;
}

/// How one hub lays out its devices.
class _Fan {
  final List<String> leaves;
  final List<String> subs;
  final bool twoRing;

  /// Distance from the hub to its (inner) ring of leaves.
  final double ring;

  /// Angle between neighboring leaves before spare room is shared out.
  final double leafPitch;

  /// Distance from the hub to each subtree's hub, and the wedge it needs.
  final Map<String, double> distance;
  final Map<String, double> wedge;

  /// Angle the whole fan needs, and the most it may have.
  final double need;
  final double arc;

  /// The circle round the hub everything in it fits inside.
  final double radius;

  const _Fan({
    required this.leaves,
    required this.subs,
    required this.twoRing,
    required this.ring,
    required this.leafPitch,
    required this.distance,
    required this.wedge,
    required this.need,
    required this.arc,
    required this.radius,
  });
}

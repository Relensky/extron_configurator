import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'cabling_schematic.dart';
import 'room_locations.dart';

/// ============================================================================
///  AV SIGNAL FLOW — DATA MODEL
/// ============================================================================
///  The Schematic tab documents how devices talk to the PROCESSOR (control:
///  network / serial / SoE / relay). This model documents the other half of
///  the room: how video and audio actually get from source to destination.
///
///  The room config carries no AV data at all — a device block knows its
///  ip_address and com_type, not that it has four HDMI inputs — so the AV
///  diagram is built from three layers:
///
///    1. NODES seeded from the config's active device blocks (same dev_ count
///       logic the Devices and Schematic tabs use), plus nodes the user adds
///       by hand for gear the control config never sees (displays, wall
///       plates, speakers, patch panels).
///    2. PORTS resolved per node from [AvDeviceLibrary] — an av_devices.json
///       model lookup with family-generic fallbacks — and overridable per
///       node in the port editor.
///    3. CABLES drawn by the user, port to port, colored by signal type.
///
///  Everything here is pure data + geometry: no widgets, no provider. The
///  view (av_flow_view.dart) and the reports (av_flow_report.dart) both read
///  the same anchor math so a cable is painted exactly where its port is
///  drawn and hit-tested.
/// ============================================================================

// ---------------------------------------------------------------------------
//  SIGNAL TYPES
// ---------------------------------------------------------------------------

/// Where the AV Flow's key sits and the note printed under it.
class AvLegendSettings {
  /// How far it was dragged from its place under the drawing.
  final Offset offset;
  final String note;

  const AvLegendSettings({this.offset = Offset.zero, this.note = ''});

  bool get isDefault => offset == Offset.zero && note.isEmpty;

  Map<String, dynamic> toJson() => {
    if (offset != Offset.zero) 'dx': offset.dx,
    if (offset != Offset.zero) 'dy': offset.dy,
    if (note.isNotEmpty) 'note': note,
  };

  factory AvLegendSettings.fromJson(Object? json) {
    if (json is! Map) return const AvLegendSettings();
    double read(String k) {
      final v = (json[k] as num?)?.toDouble() ?? 0;
      return v.isFinite ? v : 0;
    }

    return AvLegendSettings(
      offset: Offset(read('dx'), read('dy')),
      note: json['note']?.toString() ?? '',
    );
  }
}

/// What travels down a cable. Drives the line color, the legend, and the
/// compatibility check when two ports are joined.
enum SignalType {
  // Video
  hdmi,
  hdbaset,
  displayPort,
  usbC,
  sdi,
  vga,
  // Audio
  analogAudio,
  digitalAudio,
  dante,
  micLine,
  speaker,
  // Support
  usbData,
  network,
  ir,
  serial,
  power,
  other,
}

/// Line color per signal type. Video runs cool (blues/violets), audio runs
/// warm (greens/ambers), support signals stay muted so they read as
/// infrastructure rather than program signal.
const Map<SignalType, Color> kSignalColors = {
  SignalType.hdmi: Color(0xFF42A5F5), // blue
  SignalType.hdbaset: Color(0xFF5C6BC0), // indigo
  SignalType.displayPort: Color(0xFF7E57C2), // deep purple
  SignalType.usbC: Color(0xFF26C6DA), // cyan
  SignalType.sdi: Color(0xFF29B6F6), // light blue
  SignalType.vga: Color(0xFF8D6E63), // brown (legacy)
  SignalType.analogAudio: Color(0xFF66BB6A), // green
  SignalType.digitalAudio: Color(0xFF26A69A), // teal
  SignalType.dante: Color(0xFF9CCC65), // light green
  SignalType.micLine: Color(0xFFFFA726), // orange
  SignalType.speaker: Color(0xFFEF5350), // red
  SignalType.usbData: Color(0xFFEC407A), // pink
  SignalType.network: Color(0xFF78909C), // blue gray
  SignalType.ir: Color(0xFFFFEE58), // yellow
  SignalType.serial: Color(0xFFAB47BC), // purple
  SignalType.power: Color(0xFF616161), // gray
  SignalType.other: Color(0xFF90A4AE), // pale blue gray
};

/// Legend text.
const Map<SignalType, String> kSignalLabels = {
  SignalType.hdmi: 'HDMI',
  SignalType.hdbaset: 'HDBaseT / DTP',
  SignalType.displayPort: 'DisplayPort',
  SignalType.usbC: 'USB-C (video)',
  SignalType.sdi: 'SDI',
  SignalType.vga: 'VGA / Analog video',
  SignalType.analogAudio: 'Analog audio',
  SignalType.digitalAudio: 'Digital audio (AES/SPDIF)',
  SignalType.dante: 'Dante / AES67',
  SignalType.micLine: 'Mic / Line',
  SignalType.speaker: 'Speaker level',
  SignalType.usbData: 'USB (data)',
  SignalType.network: 'Network',
  SignalType.ir: 'IR',
  SignalType.serial: 'Serial',
  SignalType.power: 'Power',
  SignalType.other: 'Other',
};

/// Short code used in the cable schedule so the column stays narrow.
const Map<SignalType, String> kSignalCodes = {
  SignalType.hdmi: 'HDMI',
  SignalType.hdbaset: 'HDBT',
  SignalType.displayPort: 'DP',
  SignalType.usbC: 'USBC',
  SignalType.sdi: 'SDI',
  SignalType.vga: 'VGA',
  SignalType.analogAudio: 'AAUD',
  SignalType.digitalAudio: 'DAUD',
  SignalType.dante: 'DANTE',
  SignalType.micLine: 'MIC',
  SignalType.speaker: 'SPKR',
  SignalType.usbData: 'USB',
  SignalType.network: 'NET',
  SignalType.ir: 'IR',
  SignalType.serial: 'SER',
  SignalType.power: 'PWR',
  SignalType.other: 'OTHER',
};

/// Signal types that carry a picture — used to group the legend and to decide
/// whether a mismatch is worth warning about (HDMI into DisplayPort is an
/// adapter; HDMI into a speaker terminal is a mistake).
const Set<SignalType> kVideoSignals = {
  SignalType.hdmi,
  SignalType.hdbaset,
  SignalType.displayPort,
  SignalType.usbC,
  SignalType.sdi,
  SignalType.vga,
};

const Set<SignalType> kAudioSignals = {
  SignalType.analogAudio,
  SignalType.digitalAudio,
  SignalType.dante,
  SignalType.micLine,
  SignalType.speaker,
};

// ---------------------------------------------------------------------------
//  CABLE FAMILIES
// ---------------------------------------------------------------------------

/// The AV signals that travel down STRUCTURED CABLE — the same Cat 5e/6 the
/// network runs on.
///
/// These are the runs a cabling drawing has to be explicit about, because on
/// the drawing they look exactly like the network runs beside them and get
/// pulled, terminated and tested by the same people. Calling all of them "AV
/// cabling" and naming the signal underneath is how a rough-in sheet stops a
/// DTP run being landed on a data switch.
const Set<SignalType> kAvCablingSignals = {
  SignalType.hdbaset,
  SignalType.dante,
};

/// What a run gets FILED under on a cabling sheet, as opposed to what signal
/// it carries.
enum CableFamily {
  /// DTP / HDBaseT and Dante — see [kAvCablingSignals].
  avCabling,

  /// The data runs back to the telecom room.
  network,

  /// Everything that is its own thing: HDMI, speaker level, USB.
  other,
}

const Map<CableFamily, String> kCableFamilyLabels = {
  CableFamily.avCabling: 'AV cabling',
  CableFamily.network: 'Network',
  CableFamily.other: 'Other cabling',
};

CableFamily cableFamilyFor(SignalType s) => kAvCablingSignals.contains(s)
    ? CableFamily.avCabling
    : s == SignalType.network
    ? CableFamily.network
    : CableFamily.other;

/// The heading a run of [s] is listed under: "AV cabling" for the structured
/// AV signals, the signal's own name for everything else.
///
/// Nothing calls [kSignalLabels] directly when it is naming a CABLE, so the
/// family name and the sub-heading below it can never drift apart.
String cableTypeLabel(SignalType s) {
  final family = cableFamilyFor(s);
  if (family == CableFamily.other) return kSignalLabels[s] ?? s.name;
  return kCableFamilyLabels[family]!;
}

/// The sub-heading under [cableTypeLabel] — which signal the family name
/// covers. Empty when the heading already names the signal, so a table never
/// prints "Network / Network".
String cableSignalSubLabel(SignalType s) {
  final label = kSignalLabels[s] ?? s.name;
  return label == cableTypeLabel(s) ? '' : label;
}

// ---------------------------------------------------------------------------
//  CABLE LENGTHS
// ---------------------------------------------------------------------------

/// The made-up lead lengths this shop stocks, in feet - the picks offered
/// beside a typed length (see cable_length_field.dart). Runs pulled to length
/// in conduit leave the length unset, which the counts report as its own
/// column.
const List<double> kCableLengthsFt = [1, 3, 6, 7, 15, 20, 25];

/// "6ft", or '' when the length was never set.
String formatCableLength(double feet) {
  if (feet <= 0) return '';
  return feet == feet.roundToDouble()
      ? '${feet.round()}ft'
      : '${feet.toStringAsFixed(1)}ft';
}

/// The color a signal type is drawn in, honoring the room's palette.
///
/// [kSignalColors] is only the factory default. A room can recolor any type
/// — see `avSignalColors` in app_state.dart — and when it does, EVERY cable,
/// port dot and legend entry of that type has to move together, or the key
/// stops describing the drawing. So nothing reads [kSignalColors] directly
/// except this function.
Color signalColor(SignalType s, [Map<SignalType, Color>? palette]) =>
    palette?[s] ?? kSignalColors[s] ?? kSignalColors[SignalType.other]!;

SignalType signalFromName(String? name) {
  if (name == null) return SignalType.other;
  final key = name.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  for (final s in SignalType.values) {
    if (s.name.toLowerCase() == key) return s;
  }
  // Friendlier spellings people actually write in av_devices.json.
  const aliases = {
    'dtp': SignalType.hdbaset,
    'hdbt': SignalType.hdbaset,
    'dp': SignalType.displayPort,
    'usbcvideo': SignalType.usbC,
    'audio': SignalType.analogAudio,
    'analog': SignalType.analogAudio,
    'line': SignalType.analogAudio,
    'aes': SignalType.digitalAudio,
    'spdif': SignalType.digitalAudio,
    'aes67': SignalType.dante,
    'mic': SignalType.micLine,
    'micline': SignalType.micLine,
    'usb': SignalType.usbData,
    'lan': SignalType.network,
    'ethernet': SignalType.network,
    'rs232': SignalType.serial,
  };
  return aliases[key] ?? SignalType.other;
}

// ---------------------------------------------------------------------------
//  PORTS
// ---------------------------------------------------------------------------

/// What a box on the canvas represents.
///
/// [jackField] and [patchPanel] both hold numbered jacks rather than a device's
/// connectors, so the report can say which device landed on which jack number.
/// They differ only in SHAPE, because the two things do not look alike on a
/// wall: a wall box is a small square plate with its jacks stacked down both
/// sides, and a patch panel is a rack-width strip with every outlet in one
/// horizontal row. Drawing the panel as a box was the single thing that made a
/// rack elevation and the flow diagram disagree about what the same part was.
/// The life on a position that is NEVER replaced on a cycle — a bracket, a
/// pole, a rack frame. See [AvNode.lifeYears].
///
/// A number rather than a flag because a life already has three answers and
/// this is the third: so many years, nobody has said, and never. A second
/// field would let a position be both eight years and never at once.
const int kNeverReplacedLife = -1;

enum AvNodeKind { device, jackField, patchPanel }

AvNodeKind nodeKindFromName(String? name) {
  switch (name?.trim().toLowerCase()) {
    case 'jackfield':
      return AvNodeKind.jackField;
    case 'patchpanel':
      return AvNodeKind.patchPanel;
    default:
      return AvNodeKind.device;
  }
}

/// Where a device gets its mains from. Recorded per device so the power
/// report can separate "on the APC, outlet 3" from "straight into the wall"
/// from "PoE off the switch" — the three answers an installer needs.
enum PowerSource { unspecified, controller, wall, poe, none }

const Map<PowerSource, String> kPowerSourceLabels = {
  PowerSource.unspecified: 'Not recorded',
  PowerSource.controller: 'Power controller outlet',
  PowerSource.wall: 'Wall / building outlet',
  PowerSource.poe: 'PoE',
  PowerSource.none: 'No mains needed',
};

PowerSource powerSourceFromName(String? name) {
  switch (name?.trim().toLowerCase()) {
    case 'controller':
      return PowerSource.controller;
    case 'wall':
      return PowerSource.wall;
    case 'poe':
      return PowerSource.poe;
    case 'none':
      return PowerSource.none;
    default:
      return PowerSource.unspecified;
  }
}

/// How a CATALOG entry takes power — the fact about the model, as opposed to
/// [PowerSource], which is where this room happens to plug it in.
///
/// Every device gets a power inlet unless it is genuinely passive (a speaker,
/// a cable, a blanking plate), because a device with no recorded inlet is a
/// device the rack load quietly forgets. [PowerInput.poe] is the toggle for
/// gear fed off the network switch instead of a mains outlet: it still has a
/// power inlet on the drawing, it just doesn't land on the room's circuit.
enum PowerInput { mains, poe, none }

const Map<PowerInput, String> kPowerInputLabels = {
  PowerInput.mains: 'Mains (AC)',
  PowerInput.poe: 'PoE',
  PowerInput.none: 'None (passive)',
};

PowerInput powerInputFromName(String? name) {
  switch (name?.trim().toLowerCase()) {
    case 'poe':
      return PowerInput.poe;
    case 'none':
      return PowerInput.none;
    default:
      return PowerInput.mains;
  }
}

/// The room-level power source a catalog entry implies. Mains stays
/// [PowerSource.unspecified] on purpose: the model can't know whether this
/// room puts it on the controller or straight into the wall.
PowerSource powerSourceForInput(PowerInput input) => switch (input) {
  PowerInput.poe => PowerSource.poe,
  PowerInput.none => PowerSource.none,
  PowerInput.mains => PowerSource.unspecified,
};

/// The id every power inlet uses, so adding one twice is impossible and the
/// toggle can always find the one already there.
const String kPowerPortId = 'in_power';

/// Watts to BTU/hr. Electrical power becomes heat essentially one for one, so
/// the conversion is just the unit change — 1 W = 3.412 BTU/hr.
const double kWattsToBtu = 3.412;

/// A device's power inlet, on the bottom edge so it stays clear of the signal
/// columns down either side.
AvPort powerInletPort(PowerInput input) => AvPort(
  id: kPowerPortId,
  label: input == PowerInput.poe ? 'POWER (PoE)' : 'POWER',
  signal: SignalType.power,
  direction: PortDirection.input,
  side: PortSide.bottom,
);

/// [ports] with exactly the power inlet [input] calls for: one added when it
/// is missing, relabeled when the toggle moves, removed when the device is
/// passive. Everything else keeps its order.
List<AvPort> withPowerInlet(List<AvPort> ports, PowerInput input) {
  final others = ports
      .where(
        (p) =>
            p.id != kPowerPortId &&
            !(p.signal == SignalType.power && p.isInput),
      )
      .toList();
  if (input == PowerInput.none) return others;
  return [...others, powerInletPort(input)];
}

enum PortDirection { input, output, bidirectional }

/// Which edge of the node box a port sits on. Inputs default to the left and
/// outputs to the right so signal reads left-to-right across the page.
enum PortSide { left, right, top, bottom }

PortDirection directionFromName(String? name) {
  switch (name?.trim().toLowerCase()) {
    case 'out':
    case 'output':
      return PortDirection.output;
    case 'bidi':
    case 'both':
    case 'bidirectional':
      return PortDirection.bidirectional;
    default:
      return PortDirection.input;
  }
}

PortSide sideFromName(String? name, PortDirection direction) {
  switch (name?.trim().toLowerCase()) {
    case 'left':
      return PortSide.left;
    case 'right':
      return PortSide.right;
    case 'top':
      return PortSide.top;
    case 'bottom':
      return PortSide.bottom;
  }
  return direction == PortDirection.output ? PortSide.right : PortSide.left;
}

/// What separates a connector's catalog name from what THIS room has on it —
/// `OUTLET 3 · Via`.
///
/// The catalog knows a power controller has eight outlets and nothing about
/// which is which; the room's config knows outlet 3 is called Via, because
/// that name is printed on the touch panel's power page. A port label carries
/// both, so the drawing, the tooltip and the power schedule all say which
/// outlet a lead comes out of AND what the room calls it.
const String kPortNoteSeparator = ' · ';

/// A port label with any room note taken off — `OUTLET 3 · Via` is `OUTLET 3`.
///
/// Everything that reads a label for what the CONNECTOR is (its number, its
/// bus) goes through this, so adding a note to one can never change which
/// socket it resolves to.
String basePortLabel(String label) {
  final at = label.indexOf(kPortNoteSeparator);
  return at < 0 ? label.trim() : label.substring(0, at).trim();
}

/// The room note on a port label, or '' — `OUTLET 3 · Via` is `Via`.
String portLabelNote(String label) {
  final at = label.indexOf(kPortNoteSeparator);
  return at < 0 ? '' : label.substring(at + kPortNoteSeparator.length).trim();
}

/// [label] carrying [note], with whatever note it had replaced. An empty
/// [note] strips one, which is what an outlet the room has since un-named
/// wants.
String portLabelWithNote(String label, String note) {
  final base = basePortLabel(label);
  return note.trim().isEmpty ? base : '$base$kPortNoteSeparator${note.trim()}';
}

/// One connector on a device.
class AvPort {
  /// Stable within its device ('in_hdmi_1'). Cables reference this, so
  /// renaming a port's [label] never breaks existing cabling.
  final String id;
  final String label;
  final SignalType signal;
  final PortDirection direction;
  final PortSide side;

  const AvPort({
    required this.id,
    required this.label,
    required this.signal,
    required this.direction,
    required this.side,
  });

  bool get isOutput => direction == PortDirection.output;
  bool get isInput => direction == PortDirection.input;

  /// The device's mains (or PoE) inlet rather than a signal connector. Kept
  /// out of the in/out counts and the connector-utilization report, where
  /// counting it would overstate every device by one input.
  bool get isPowerInlet =>
      signal == SignalType.power && direction != PortDirection.output;

  AvPort copyWith({
    String? id,
    String? label,
    SignalType? signal,
    PortDirection? direction,
    PortSide? side,
  }) => AvPort(
    id: id ?? this.id,
    label: label ?? this.label,
    signal: signal ?? this.signal,
    direction: direction ?? this.direction,
    side: side ?? this.side,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'signal': signal.name,
    'direction': direction.name,
    'side': side.name,
  };

  factory AvPort.fromJson(Map<String, dynamic> json) {
    final direction = directionFromName(json['direction']?.toString());
    return AvPort(
      id: json['id']?.toString() ?? '',
      label: json['label']?.toString() ?? json['id']?.toString() ?? '',
      signal: signalFromName(json['signal']?.toString()),
      direction: direction,
      side: sideFromName(json['side']?.toString(), direction),
    );
  }
}

/// The expansion bus a connector belongs to, or null for an ordinary socket.
///
/// An Extron matrix links to its DSP over the DMP expansion bus, and the
/// signal type cannot say so: the catalog spells that socket `network` on most
/// CrossPoints, `dante` on the 84 4K IPCP MA 70, and `dante` again on the DMP
/// 64 Plus C AT at the far end. Matching on the signal therefore let `DMP EXP`
/// pair with every LAN socket and every Dante channel in the room, and a lead
/// drawn from the expansion bus to a network switch is a lead that will never
/// carry anything.
///
/// The label is the only place the fact is recorded, so the label is what this
/// reads. `EXP BUS` is the same socket under the name the non-IPCP DTP3 622 /
/// 642 / 662 give it.
///
/// Other kinds of expansion connector — the AXI's `EXP INPUT` / `EXP THRU`,
/// the Quantum's `EXP A/B/C` — are different buses on different products and
/// are deliberately not folded in here: they would then mate with a DMP EXP,
/// which is the mistake this exists to stop.
String? expansionBusFor(String label) {
  final flat = label.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
  if (flat == 'DMPEXP' || flat == 'EXPBUS') return 'dmp';
  return null;
}

/// How one model's connectors line up with another's, as old port id -> new
/// port id. Used when the model under a box is swapped for a different one and
/// the box already has cables on it.
///
/// A lead drawn to "HDMI 3" is a lead drawn to HDMI 3, and it should still be
/// there after the IN1608 under it becomes an IN1804. Three passes, each
/// claiming a new connector at most once and each weaker than the last:
///
///   1. the same port id — Extron entries share ids like `in_hdmi_1` across a
///      whole product line, so this alone carries most swaps;
///   2. the same label of the same kind, punctuation and case ignored;
///   3. the nth connector of that signal and direction onto the nth of the
///      same kind — input 3 stays input 3 even when the two boxes spell it
///      differently.
///
/// An old port with no counterpart is simply absent from the map, and its
/// cables are the caller's problem to report: silently re-landing a run on a
/// connector that is not its equivalent is worse than saying it could not be
/// carried across.
Map<String, String> remapPorts(List<AvPort> from, List<AvPort> to) {
  final out = <String, String>{};
  final claimed = <String>{};

  String flat(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

  // Every pass insists on the same direction. An output is not an input
  // however alike the two are otherwise, and both ends of a DTP pair spell
  // their HDMI socket 'hdmi' — one taking the signal in, one sending it out.
  for (final old in from) {
    final match = to
        .where((p) =>
            p.id == old.id &&
            p.direction == old.direction &&
            !claimed.contains(p.id))
        .firstOrNull;
    if (match == null) continue;
    out[old.id] = match.id;
    claimed.add(match.id);
  }

  for (final old in from) {
    if (out.containsKey(old.id)) continue;
    final key = flat(old.label);
    final match = to
        .where((p) =>
            !claimed.contains(p.id) &&
            p.direction == old.direction &&
            p.signal == old.signal &&
            flat(p.label) == key)
        .firstOrNull;
    if (match == null) continue;
    out[old.id] = match.id;
    claimed.add(match.id);
  }

  /// The ports of one signal and direction, in the order the box lists them.
  List<AvPort> kind(List<AvPort> ports, AvPort like) => ports
      .where((p) => p.signal == like.signal && p.direction == like.direction)
      .toList();

  for (final old in from) {
    if (out.containsKey(old.id)) continue;
    final index = kind(from, old).indexWhere((p) => p.id == old.id);
    if (index < 0) continue;
    final sameKind = kind(to, old);
    if (index >= sameKind.length) continue;
    final match = sameKind[index];
    if (claimed.contains(match.id)) continue;
    out[old.id] = match.id;
    claimed.add(match.id);
  }

  return out;
}

/// The outcome of checking whether two ports may be cabled together.
enum PortMatch {
  /// Same signal type, output into input — draw it.
  ok,

  /// Output into input but the signal types differ. Real rooms are full of
  /// adapters, so this is a confirm, not a refusal.
  signalMismatch,

  /// Two outputs, two inputs, the same port twice, or the same device twice.
  invalid,
}

/// Whether [from] may feed [to]. Bidirectional ports (USB-C, Dante, network)
/// satisfy either role.
PortMatch checkPortMatch(
  AvNode fromNode,
  AvPort from,
  AvNode toNode,
  AvPort to,
) {
  if (fromNode.id == toNode.id && from.id == to.id) return PortMatch.invalid;
  final fromCanSource = from.direction != PortDirection.input;
  final toCanSink = to.direction != PortDirection.output;
  if (!fromCanSource || !toCanSink) return PortMatch.invalid;

  // An expansion bus only ever meets its own kind — see [expansionBusFor].
  final fromBus = expansionBusFor(from.label);
  final toBus = expansionBusFor(to.label);
  if (fromBus != null || toBus != null) {
    if (fromBus != toBus) return PortMatch.invalid;
    // Both ends are the same bus, so this IS the lead — no confirm, whatever
    // the two catalog entries happen to call the signal. That disagreement is
    // in the catalog, not in the room.
    return PortMatch.ok;
  }

  if (from.signal == to.signal) return PortMatch.ok;
  // USB-C and USB are one family: the lead is a USB-C to USB-A (or B) cable,
  // not an adapter. See [usbCableName].
  if (isUsbSignal(from.signal) && isUsbSignal(to.signal)) return PortMatch.ok;
  // Dante rides the network: a Dante port on a switch port is the normal run.
  if ({from.signal, to.signal}.containsAll(
      const {SignalType.dante, SignalType.network})) {
    return PortMatch.ok;
  }
  return PortMatch.signalMismatch;
}

/// USB-C or USB data.
bool isUsbSignal(SignalType s) => s == SignalType.usbC || s == SignalType.usbData;

/// The plug a USB port takes: USB-C, USB-B, Micro-USB, Mini-USB or USB-A.
/// Null for a port that is not USB.
String? usbConnectorOf(AvPort port) {
  if (!isUsbSignal(port.signal)) return null;
  final label = port.label.toLowerCase();
  if (port.signal == SignalType.usbC ||
      RegExp(r'usb[\s-]?c\b|type[\s-]?c\b').hasMatch(label)) {
    return 'USB-C';
  }
  if (label.contains('micro')) return 'Micro-USB';
  if (label.contains('mini')) return 'Mini-USB';
  if (RegExp(r'usb[\s-]?b\b|type[\s-]?b\b').hasMatch(label)) return 'USB-B';
  return 'USB-A';
}

/// The lead a USB run needs when its two ends take different plugs, as in
/// "USB-C to USB-A". '' for anything else.
String usbCableName(AvPort from, AvPort to) {
  final a = usbConnectorOf(from);
  final b = usbConnectorOf(to);
  if (a == null || b == null || a == b) return '';
  return '$a to $b';
}

/// What [cable] carries, as listed: "USB-C to USB-A" for a USB run between
/// different plugs, the signal's name otherwise.
String cableSignalName(AvCable cable, Map<String, AvNode> byId) {
  final from = byId[cable.fromNodeId]?.portById(cable.fromPortId);
  final to = byId[cable.toNodeId]?.portById(cable.toPortId);
  final usb = from == null || to == null ? '' : usbCableName(from, to);
  return usb.isNotEmpty ? usb : kSignalLabels[cable.signal] ?? cable.signal.name;
}

// ---------------------------------------------------------------------------
//  NODES
// ---------------------------------------------------------------------------

/// Box geometry. Unlike the control schematic's fixed kNodeWidth/kNodeHeight,
/// an AV node grows with its port count and label lengths.
const double kAvNodeMinWidth = 190;
const double kAvNodeMaxWidth = 300;
const double kAvNodeHeaderHeight = 42;

/// The extra line in a box's header that says where it is.
const double kAvNodeLocationLine = 12;
const double kAvPortRowHeight = 22;
const double kAvNodeMinBodyHeight = 20;
const double kAvNodePadBottom = 10;

/// The narrowest a box can be drawn by hand with Edit shape.
const double kAvNodeMinShapeWidth = 120;

/// ---------------------------------------------------------------------------
///  THE GRID THE AUTOMATIC PASSES LAY OUT ON
/// ---------------------------------------------------------------------------
/// Four passes place boxes without being asked — the first-visit seed, "Place
/// all from config", Auto-arrange and the routing pass — and they all have to
/// agree on the same grid or one drops a box on top of another's.
///
/// The pitch used to be 340 against a box allowed to be [kAvNodeMaxWidth]
/// wide, which left a 40px corridor for EVERY run between two columns to
/// share: eight cables a lane apart do not fit in 40px, so they came out drawn
/// on top of each other and across the boxes. The pitch is now the widest box
/// plus room for a dozen lanes and the labels riding on them.
const double kAvAutoColumnPitch = 500;

/// Vertical gap between two boxes stacked in one column. Wide enough that a
/// run crossing the column has somewhere to pass BETWEEN them — at 30px it
/// had to go through one or squeeze against the ports.
const double kAvAutoRowGap = 70;

/// What kind of device a config key names, in words: SWITCHERDEVICE_1 ->
/// "Switcher device 1", POWERDEVICE_2 -> "Power device 2". '' for a key
/// that is not a config device's.
String configDeviceTypeLabel(String key) {
  final m = RegExp(r'^([A-Z]+)DEVICE_(\d+)$').firstMatch(key.toUpperCase());
  if (m != null) {
    final family = m.group(1)!.toLowerCase();
    return '${family[0].toUpperCase()}${family.substring(1)} device '
        '${m.group(2)}';
  }
  final source = RegExp(r'^AVSOURCE_(INPUT|OUTPUT)_(\d+)$')
      .firstMatch(key.toUpperCase());
  if (source != null) {
    return '${source.group(1) == 'INPUT' ? 'Source input' : 'Display output'} '
        '${source.group(2)}';
  }
  return '';
}

/// How far the AV Flow zooms out: far enough that any room fits the
/// window, however small. The magnifier reads it from there.
const double kAvMinZoom = 0.005;

/// How far it zooms in.
const double kAvMaxZoom = 3.0;

/// Where the top-left box of an automatic layout goes.
const double kAvAutoOriginX = 40;
const double kAvAutoOriginY = 60;

/// Radius of the round port handle drawn on the node edge.
const double kAvPortHandleRadius = 5.5;

/// Horizontal spacing between the outlets of a patch panel. Wide enough for a
/// six-digit jack number underneath the dot without the numbers colliding.
const double kAvPatchJackPitch = 46;

/// A panel keeps growing sideways rather than wrapping — that is what the part
/// looks like — but not forever; past this the jacks compress instead.
const double kAvPatchPanelMaxWidth = 1600;

/// Header aside, a panel is one strip: room for the jack numbers and the row
/// of outlets along the bottom edge.
const double kAvPatchPanelBodyHeight = 34;

/// Below this much room per outlet the jack numbers stop being drawn: a
/// 48-port panel compressed to fit is a row of dots, and printing six-digit
/// numbers under them at 12px apart produces a smear rather than a label. The
/// numbers are still on every outlet's tooltip.
const double kAvPatchLabelMinPitch = 26;

// ---------------------------------------------------------------------------
//  HOW OLD THE GEAR IS
// ---------------------------------------------------------------------------

/// One unit that used to be in a position, and is not any more.
///
/// A room's equipment list says what is in it TODAY. The question a refresh
/// plan is built from is a different one — how long has that been true — and
/// nothing in the drawing answered it: swap the projector and the room simply
/// starts claiming the new model has always been there, which makes the age of
/// everything in the building unknowable the first time anything is replaced.
///
/// So a swap does not overwrite the position's history, it ADDS to it. The unit
/// coming out is written down with the day it went in and the day it came out,
/// and the position starts a fresh life for the unit going in. That is the
/// whole record a replacement cycle needs: how long the last one lasted, and
/// how long this one has been in.
class EquipmentSwap {
  /// The model that came out. Blank when the position was never given one,
  /// which is worth recording as blank rather than guessing.
  final String model;

  /// When that unit was installed, or null when nobody ever recorded it.
  final DateTime? installedOn;

  /// The day it came out — which is the day the replacement went in.
  final DateTime removedOn;

  /// Why: 'failed', 'end of life', 'room refresh'. Free text, because the
  /// reason is the part somebody actually wants to read back in five years.
  final String reason;

  const EquipmentSwap({
    required this.model,
    required this.removedOn,
    this.installedOn,
    this.reason = '',
  });

  /// How long that unit lasted, in whole years, or null when it went in on a
  /// day nobody wrote down.
  double? get servedYears => installedOn == null
      ? null
      : removedOn.difference(installedOn!).inDays / 365.2425;

  Map<String, dynamic> toJson() => {
    if (model.isNotEmpty) 'model': model,
    if (installedOn != null) 'installedOn': formatEquipmentDate(installedOn!),
    'removedOn': formatEquipmentDate(removedOn),
    if (reason.isNotEmpty) 'reason': reason,
  };

  factory EquipmentSwap.fromJson(Map<String, dynamic> json) => EquipmentSwap(
    model: json['model']?.toString() ?? '',
    installedOn: parseEquipmentDate(json['installedOn']),
    // A record with no removal date is not a swap at all; today is the only
    // honest fallback and it keeps a hand-edited file loadable.
    removedOn: parseEquipmentDate(json['removedOn']) ?? DateTime.now(),
    reason: json['reason']?.toString() ?? '',
  );
}

/// `YYYY-MM-DD`, which is how every date in this app's files is written.
///
/// Its own pair here rather than the project's [formatIsoDate] so the drawing
/// model stays free of the project layer — av_flow_model.dart is imported by
/// the headless report code and by tests that never build a project.
String formatEquipmentDate(DateTime when) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${when.year}-${two(when.month)}-${two(when.day)}';
}

/// The date in [value], with any time of day dropped, or null.
///
/// Midnight local, because an install date is a DAY. Carrying a clock reading
/// around is what turns "installed on the 3rd" into "installed on the 2nd"
/// for anybody east of the person who typed it.
DateTime? parseEquipmentDate(Object? value) {
  final text = value?.toString().trim() ?? '';
  if (text.isEmpty) return null;
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  return DateTime(parsed.year, parsed.month, parsed.day);
}

/// One piece of equipment on the AV canvas.
class AvNode {
  /// Config section key ('SWITCHERDEVICE_1') for seeded devices, or
  /// `AVNODE_<n>` for anything the user added by hand.
  final String id;
  final String label;
  final String model;

  /// Top-left on the canvas.
  final Offset pos;
  final List<AvPort> ports;

  /// True when this node mirrors a config device block. Seeded nodes vanish
  /// when the device is removed from the config; manual nodes never do.
  final bool fromConfig;

  /// Rack height; 0 means "not rack mounted" and keeps it out of the racks.
  final int rackUnits;

  /// Estimated draw in watts, seeded from the device catalog and overridable
  /// here — the same box can sit on a different power supply room to room.
  /// 0 means "not recorded", which the power report counts rather than
  /// totalling as zero.
  final double powerWatts;

  /// Heat output in BTU/hr. 0 means "derive it from [powerWatts]", which is
  /// right for almost everything — a box turns its input power into heat. It
  /// is a separate field because it isn't always: an amplifier's rated draw
  /// goes partly out of the speaker terminals as sound, and a manufacturer
  /// who publishes a BTU figure should be believed over the arithmetic.
  final double btuPerHour;

  /// Device or numbered jack field (wall box / floor box / patch panel).
  final AvNodeKind kind;

  /// Where this device's mains comes from.
  final PowerSource powerSource;

  /// Free-text note carried into the pack list.
  final String note;

  /// Keep this device off the cost estimate.
  ///
  /// Not everything on the diagram is being bought. A display the room already
  /// has, a codec the stakeholder is supplying, the building's network switch, a
  /// box somebody else's contract covers — all of them have to be DRAWN,
  /// because the signal goes through them and the cable schedule and the rack
  /// elevation are wrong without them, and none of them belongs on the quote.
  ///
  /// Deleting them from the canvas to keep the total honest was the only way
  /// to do this before, and it costs the drawing the very connections it
  /// exists to record. The estimate leaves these out and says how many it left
  /// out, so a total that reads low reads low for a stated reason.
  ///
  /// They still count everywhere else — power, heat, rack space and the pack
  /// list are facts about the room, not about the invoice.
  final bool excludeFromCost;

  /// Drawn, in the room, and deliberately NOT a device the control system
  /// drives — so it should never have a config block.
  ///
  /// The other half of [excludeFromCost], and the same argument. Rooms are
  /// full of boxes the processor has no business talking to: the building's
  /// network switch, a codec another department manages, an owner-furnished
  /// display, a passive splitter. They belong on the drawing because the
  /// signal goes through them, and several belong on the quote because
  /// somebody is buying them — but a config block for one is a block nobody
  /// will ever fill in, and an app that keeps asking for it is an app whose
  /// warnings get ignored.
  ///
  /// Saying so once takes the device off every "this is missing from the
  /// config" list — the estimate's flag, the prefill, the missing-module
  /// report — and changes nothing else. It is still drawn, still selectable,
  /// still cabled, still racked, still priced.
  final bool excludeFromControl;

  /// Which of the room's [RoomLocation]s this box physically sits in, or ''
  /// when nobody has said.
  ///
  /// An id rather than a name so renaming "Front floor box" to "FB-1" moves
  /// every device, every jack count and every cable endpoint with it, instead
  /// of stranding the ones typed before the rename under the old spelling —
  /// which is exactly what makes a per-location count untrustworthy.
  final String locationId;

  /// The day the unit currently in this position went in, or null when nobody
  /// has recorded one.
  ///
  /// THE POSITION'S DATE, NOT THE PRODUCT'S. "Projector 1" is a place in the
  /// room that has held three projectors over twelve years; this is when the
  /// one in it now was hung. Swapping the model under the box moves the old
  /// date into [swaps] and starts this one again — see [withSwapRecorded] —
  /// because the whole point of the figure is to answer "how long has THIS
  /// unit been running", and a date that survived the swap would answer it
  /// wrongly and confidently.
  ///
  /// Null is a real answer and reads as one everywhere: a room whose install
  /// dates were never entered is reported as unknown rather than as new, which
  /// is the difference between a refresh plan that is incomplete and one that
  /// is wrong.
  final DateTime? installedOn;

  /// How many years this position's equipment is expected to last, 0 to use
  /// the default for its kind, or -1 for a position that is never replaced on
  /// a cycle at all.
  ///
  /// Per-position rather than per-product because that is where the answer
  /// actually varies: the same display lasts twice as long on a boardroom wall
  /// as it does in a lecture hall running eight hours a day, and a lectern PC
  /// in a lab is replaced on a schedule that has nothing to do with the model
  /// number. Left at 0 for nearly everything, which takes
  /// [kDefaultEquipmentLifeYears].
  ///
  /// -1 IS A DIFFERENT ANSWER FROM A LONG LIFE. A wall bracket, a mounting
  /// pole, a rack frame: these come out when the room is rebuilt and never on
  /// a schedule of their own, so a plan that counted them among the things
  /// falling due in 2031 would be inventing work. They are hidden from the
  /// replacement plan rather than deleted from it — the room still has them,
  /// and the plan can still be asked to show them.
  final int lifeYears;

  /// Every unit that has been in this position before the one in it now,
  /// oldest first.
  ///
  /// See [EquipmentSwap]. Empty for the overwhelming majority of boxes, which
  /// is why it costs nothing to carry: an empty list is not written to the
  /// file at all.
  final List<EquipmentSwap> swaps;

  /// Size set by hand with Edit shape; 0 sizes the box to its ports.
  final double customWidth;
  final double customHeight;

  const AvNode({
    required this.id,
    required this.label,
    required this.model,
    required this.pos,
    required this.ports,
    this.fromConfig = false,
    this.rackUnits = 0,
    this.powerWatts = 0,
    this.btuPerHour = 0,
    this.kind = AvNodeKind.device,
    this.powerSource = PowerSource.unspecified,
    this.note = '',
    this.excludeFromCost = false,
    this.excludeFromControl = false,
    this.locationId = kNoLocationId,
    this.installedOn,
    this.lifeYears = 0,
    this.swaps = const [],
    this.customWidth = 0,
    this.customHeight = 0,
  });

  /// Numbered jacks rather than a device's connectors — a wall box OR a patch
  /// panel. The jack schedule and the connector-utilization report both key off
  /// this, and a panel is exactly as much a jack field as a wall plate is.
  bool get isJackField =>
      kind == AvNodeKind.jackField || kind == AvNodeKind.patchPanel;

  /// Drawn as a rack-width strip with its outlets in one horizontal row.
  bool get isPatchPanel => kind == AvNodeKind.patchPanel;

  /// Heat this device puts into the room: its own BTU figure when somebody
  /// recorded one, otherwise the watts converted. 0 when neither is known —
  /// which the reports count rather than adding in as "runs cold".
  double get effectiveBtu =>
      btuPerHour > 0 ? btuPerHour : powerWatts * kWattsToBtu;

  /// The same device under a different id.
  ///
  /// [copyWith] deliberately cannot change the id — it is the node's identity
  /// — but adding a node has to re-key one whose id is taken. That rebuild
  /// lives HERE, next to the fields, rather than in the provider: twice now a
  /// new field (watts, then BTU) was added to the class and silently dropped
  /// by a field-by-field rebuild somewhere else in the app.
  AvNode withId(String newId) => AvNode(
    id: newId,
    label: label,
    model: model,
    pos: pos,
    ports: ports,
    fromConfig: fromConfig,
    rackUnits: rackUnits,
    powerWatts: powerWatts,
    btuPerHour: btuPerHour,
    kind: kind,
    powerSource: powerSource,
    note: note,
    excludeFromCost: excludeFromCost,
    excludeFromControl: excludeFromControl,
    locationId: locationId,
    installedOn: installedOn,
    lifeYears: lifeYears,
    swaps: swaps,
    customWidth: customWidth,
    customHeight: customHeight,
  );

  AvNode copyWith({
    String? label,
    String? model,
    Offset? pos,
    List<AvPort>? ports,
    bool? fromConfig,
    int? rackUnits,
    double? powerWatts,
    double? btuPerHour,
    AvNodeKind? kind,
    PowerSource? powerSource,
    String? note,
    bool? excludeFromCost,
    bool? excludeFromControl,
    String? locationId,
    DateTime? installedOn,
    int? lifeYears,
    List<EquipmentSwap>? swaps,
    double? customWidth,
    double? customHeight,

    /// Takes the install date OFF, which `installedOn: null` cannot say —
    /// a null there means "leave it alone", the same as every other field
    /// here. Clearing it is a real edit: somebody who typed the wrong year has
    /// to be able to get back to "nobody knows".
    bool clearInstalledOn = false,
  }) => AvNode(
    id: id,
    label: label ?? this.label,
    model: model ?? this.model,
    pos: pos ?? this.pos,
    ports: ports ?? this.ports,
    fromConfig: fromConfig ?? this.fromConfig,
    rackUnits: rackUnits ?? this.rackUnits,
    powerWatts: powerWatts ?? this.powerWatts,
    btuPerHour: btuPerHour ?? this.btuPerHour,
    kind: kind ?? this.kind,
    powerSource: powerSource ?? this.powerSource,
    note: note ?? this.note,
    excludeFromCost: excludeFromCost ?? this.excludeFromCost,
    excludeFromControl: excludeFromControl ?? this.excludeFromControl,
    locationId: locationId ?? this.locationId,
    installedOn:
        clearInstalledOn ? null : (installedOn ?? this.installedOn),
    lifeYears: lifeYears ?? this.lifeYears,
    swaps: swaps ?? this.swaps,
    customWidth: customWidth ?? this.customWidth,
    customHeight: customHeight ?? this.customHeight,
  );

  /// This position with [model] swapped in on [on]: the outgoing unit filed in
  /// [swaps] and the clock started again for the new one.
  ///
  /// The one place a swap's bookkeeping happens, so the Signal Flow tab's
  /// swap, the Devices tab's, the rack's, the cost estimate's and the project's
  /// swap-across-every-room all record it the same way. Everything else about
  /// the box — its connectors, height, watts — is the caller's business; this
  /// only moves the dates.
  ///
  /// A position that was never given a model and never given a date has nothing
  /// to file, so nothing is filed: a box somebody drew this morning and
  /// immediately re-pointed at a different product should not grow a history
  /// entry saying a blank was removed.
  AvNode withSwapRecorded({
    required DateTime on,
    String reason = '',
  }) {
    final day = DateTime(on.year, on.month, on.day);
    final nothingToRecord = model.trim().isEmpty && installedOn == null;
    return copyWith(
      swaps: nothingToRecord
          ? swaps
          : [
              ...swaps,
              EquipmentSwap(
                model: model,
                installedOn: installedOn,
                removedOn: day,
                reason: reason,
              ),
            ],
      // The new unit went in today, which is the only date anybody knows at
      // the moment of the swap. It is editable afterwards like any other, for
      // the case where the swap is being recorded weeks after the van left.
      installedOn: day,
    );
  }

  List<AvPort> get leftPorts =>
      ports.where((p) => p.side == PortSide.left).toList();
  List<AvPort> get rightPorts =>
      ports.where((p) => p.side == PortSide.right).toList();
  List<AvPort> get topPorts =>
      ports.where((p) => p.side == PortSide.top).toList();
  List<AvPort> get bottomPorts =>
      ports.where((p) => p.side == PortSide.bottom).toList();

  AvPort? portById(String portId) {
    for (final p in ports) {
      if (p.id == portId) return p;
    }
    return null;
  }

  /// Width driven by the longest label that has to fit inside the box: the
  /// title, and the widest left+right port label pair sharing a row.
  double get width {
    if (customWidth > 0) return math.max(customWidth, kAvNodeMinShapeWidth);
    return autoWidth;
  }

  /// The width the box takes from its labels and ports.
  double get autoWidth {
    // A panel is as wide as its outlet row needs and no taller than a strip;
    // the general clamp would squash twenty-four jacks into 300px.
    if (isPatchPanel) {
      final w = kAvPatchJackPitch * (ports.length + 1);
      return math.max(kAvNodeMinWidth, math.min(w, kAvPatchPanelMaxWidth));
    }
    // ~6.2px per character at the 11px port font, ~7px at the 13px title.
    double w = 24 + label.length * 7.0;
    final left = leftPorts, right = rightPorts;
    for (int i = 0; i < math.max(left.length, right.length); i++) {
      final l = i < left.length ? left[i].label.length : 0;
      final r = i < right.length ? right[i].label.length : 0;
      w = math.max(w, 34 + (l + r) * 6.2);
    }
    if (model.isNotEmpty) w = math.max(w, 24 + model.length * 6.0);
    return w.clamp(kAvNodeMinWidth, kAvNodeMaxWidth);
  }

  double get height {
    if (customHeight > 0) return math.max(customHeight, autoHeight);
    return autoHeight;
  }

  /// The header's height: a line taller when the box says where it is.
  double get headerHeight =>
      kAvNodeHeaderHeight + (locationId.isEmpty ? 0 : kAvNodeLocationLine);

  /// The height the box takes from its port rows. A box drawn by hand is never
  /// shorter, so every side port stays on it.
  double get autoHeight {
    // Header, one strip of room for the jack numbers, and the outlet row.
    if (isPatchPanel) return headerHeight + kAvPatchPanelBodyHeight;
    final rows = math.max(leftPorts.length, rightPorts.length);
    final body = math.max(kAvNodeMinBodyHeight, rows * kAvPortRowHeight);
    // Top/bottom ports ride the edges and need a little breathing room.
    final edgePad =
        (topPorts.isEmpty ? 0.0 : 6.0) + (bottomPorts.isEmpty ? 0.0 : 6.0);
    return headerHeight + body + kAvNodePadBottom + edgePad;
  }

  Size get size => Size(width, height);

  Rect get rect => pos & size;

  Offset get center => pos + Offset(width / 2, height / 2);

  /// Where a port's handle sits, in canvas coordinates. This is THE source of
  /// truth: the node widget positions its handles with the same math (via
  /// [localAnchorOf]) so painted cables land on the drawn dots.
  Offset anchorOf(String portId) => pos + localAnchorOf(portId);

  /// Port handle position relative to the node's top-left.
  Offset localAnchorOf(String portId) {
    final w = width;
    for (final (list, side) in [
      (leftPorts, PortSide.left),
      (rightPorts, PortSide.right),
      (topPorts, PortSide.top),
      (bottomPorts, PortSide.bottom),
    ]) {
      final index = list.indexWhere((p) => p.id == portId);
      if (index < 0) continue;
      switch (side) {
        case PortSide.left:
          return Offset(0, _rowCenterY(index));
        case PortSide.right:
          return Offset(w, _rowCenterY(index));
        case PortSide.top:
          return Offset(_edgeX(index, list.length, w), 0);
        case PortSide.bottom:
          return Offset(_edgeX(index, list.length, w), height);
      }
    }
    // Unknown port: fall back to the box center so nothing paints off-screen.
    return Offset(w / 2, height / 2);
  }

  /// Direction a cable should leave/enter this port, so routes exit outward
  /// instead of cutting back across the box.
  Offset normalOf(String portId) {
    final port = portById(portId);
    switch (port?.side) {
      case PortSide.left:
        return const Offset(-1, 0);
      case PortSide.top:
        return const Offset(0, -1);
      case PortSide.bottom:
        return const Offset(0, 1);
      default:
        return const Offset(1, 0);
    }
  }

  double _rowCenterY(int index) {
    final top = headerHeight + (topPorts.isEmpty ? 0.0 : 6.0);
    return top + index * rowPitch + rowPitch / 2;
  }

  /// Spacing of the side port rows: the standard row, spread out to fill a
  /// box drawn taller by hand.
  double get rowPitch {
    final rows = math.max(leftPorts.length, rightPorts.length);
    if (customHeight <= 0 || rows == 0 || isPatchPanel) return kAvPortRowHeight;
    final extra = height - autoHeight;
    return kAvPortRowHeight + extra / rows;
  }

  static double _edgeX(int index, int count, double w) =>
      w * (index + 1) / (count + 1);

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'model': model,
    'x': pos.dx,
    'y': pos.dy,
    'fromConfig': fromConfig,
    'rackUnits': rackUnits,
    if (powerWatts > 0) 'powerWatts': powerWatts,
    if (btuPerHour > 0) 'btuPerHour': btuPerHour,
    if (kind != AvNodeKind.device) 'kind': kind.name,
    if (powerSource != PowerSource.unspecified) 'power': powerSource.name,
    if (note.isNotEmpty) 'note': note,
    if (excludeFromCost) 'excludeFromCost': true,
    if (excludeFromControl) 'excludeFromControl': true,
    if (locationId.isNotEmpty) 'location': locationId,
    if (installedOn != null) 'installedOn': formatEquipmentDate(installedOn!),
    if (lifeYears != 0) 'lifeYears': lifeYears,
    if (swaps.isNotEmpty) 'swaps': [for (final s in swaps) s.toJson()],
    if (customWidth > 0) 'width': customWidth,
    if (customHeight > 0) 'height': customHeight,
    'ports': ports.map((p) => p.toJson()).toList(),
  };

  /// A life read off a file, held to the three answers the app has: a positive
  /// number of years, 0 for unrecorded, or [kNeverReplacedLife].
  static int _sanitizeLifeYears(int raw) =>
      raw < kNeverReplacedLife ? 0 : raw;

  factory AvNode.fromJson(Map<String, dynamic> json) => AvNode(
    id: json['id']?.toString() ?? '',
    label: json['label']?.toString() ?? '',
    model: json['model']?.toString() ?? '',
    pos: Offset(
      (json['x'] as num?)?.toDouble() ?? 0,
      (json['y'] as num?)?.toDouble() ?? 0,
    ),
    fromConfig: json['fromConfig'] == true,
    rackUnits: (json['rackUnits'] as num?)?.toInt() ?? 0,
    powerWatts: (json['powerWatts'] as num?)?.toDouble() ?? 0,
    btuPerHour: (json['btuPerHour'] as num?)?.toDouble() ?? 0,
    kind: nodeKindFromName(json['kind']?.toString()),
    powerSource: powerSourceFromName(json['power']?.toString()),
    note: json['note']?.toString() ?? '',
    excludeFromCost: json['excludeFromCost'] == true,
    excludeFromControl: json['excludeFromControl'] == true,
    locationId: json['location']?.toString() ?? kNoLocationId,
    installedOn: parseEquipmentDate(json['installedOn']),
    // Anything below -1 is not a life anybody meant: read as unrecorded
    // rather than as a position that falls due before it was installed.
    lifeYears: _sanitizeLifeYears((json['lifeYears'] as num?)?.toInt() ?? 0),
    customWidth: (json['width'] as num?)?.toDouble() ?? 0,
    customHeight: (json['height'] as num?)?.toDouble() ?? 0,
    swaps: [
      for (final s in (json['swaps'] as List? ?? []))
        if (s is Map) EquipmentSwap.fromJson(Map<String, dynamic>.from(s)),
    ],
    ports: [
      for (final p in (json['ports'] as List? ?? []))
        if (p is Map) AvPort.fromJson(Map<String, dynamic>.from(p)),
    ],
  );
}

// ---------------------------------------------------------------------------
//  CABLES
// ---------------------------------------------------------------------------

/// A run named by the two connectors it joins, whichever way round they were
/// drawn.
///
/// The cable's own id is no use for remembering a run across a redraw — it is
/// handed out by a counter, so the same lead drawn again is a different id.
/// The pair of sockets is the run: there is only ever one lead between two
/// connectors. Sorted so that A→B and B→A are one key, because they are one
/// cable.
String avCableKey(
  String fromNodeId,
  String fromPortId,
  String toNodeId,
  String toPortId,
) {
  final a = '$fromNodeId.$fromPortId';
  final b = '$toNodeId.$toPortId';
  return a.compareTo(b) <= 0 ? '$a>$b' : '$b>$a';
}

/// One cable run between two ports.
class AvCable {
  final String id;
  final String fromNodeId;
  final String fromPortId;
  final String toNodeId;
  final String toPortId;

  /// Defaults to the source port's signal; overridable so a run through an
  /// adapter can be labeled for what it physically is.
  final SignalType signal;

  /// Cable ID / note shown on the line and in the schedule.
  final String label;

  /// Where the label sits relative to where the route would put it — the
  /// midpoint of the run's longest leg. Zero, the normal case, means "leave
  /// it where it lands", so a run that is later rerouted takes its label with
  /// it instead of stranding it over open canvas.
  ///
  /// Dragged on the AV Flow page, the same way a floor-plan callout and a
  /// cabling-schematic run label are moved.
  final Offset labelOffset;

  /// How long the lead is, in feet — typed or one of [kCableLengthsFt], or 0 when
  /// nobody has said. Zero rather than null so a room saved before lengths
  /// existed reads back as "not set" rather than as a one-foot patch lead.
  final double lengthFt;

  /// Manual route overrides. Empty means "use the automatic route".
  final List<Offset> waypoints;

  /// Paints this one run in a color of its own instead of the signal type's.
  /// Null — the normal case — means "follow the signal type", so a later
  /// change to the palette still reaches it.
  final Color? colorOverride;

  const AvCable({
    required this.id,
    required this.fromNodeId,
    required this.fromPortId,
    required this.toNodeId,
    required this.toPortId,
    required this.signal,
    this.label = '',
    this.labelOffset = Offset.zero,
    this.lengthFt = 0,
    this.waypoints = const [],
    this.colorOverride,
  });

  /// [clearColorOverride] exists because passing null to [colorOverride]
  /// cannot be told apart from "leave it alone" in a copyWith.
  /// The four endpoint fields are here so one end of a drawn run can be moved
  /// to another connector without deleting it: a lead that turned out to be on
  /// input 4 rather than input 3 is the same lead, with the same id, label and
  /// length, and redrawing it loses all three.
  AvCable copyWith({
    String? fromNodeId,
    String? fromPortId,
    String? toNodeId,
    String? toPortId,
    SignalType? signal,
    String? label,
    Offset? labelOffset,
    double? lengthFt,
    List<Offset>? waypoints,
    Color? colorOverride,
    bool clearColorOverride = false,
  }) => AvCable(
    id: id,
    fromNodeId: fromNodeId ?? this.fromNodeId,
    fromPortId: fromPortId ?? this.fromPortId,
    toNodeId: toNodeId ?? this.toNodeId,
    toPortId: toPortId ?? this.toPortId,
    signal: signal ?? this.signal,
    label: label ?? this.label,
    labelOffset: labelOffset ?? this.labelOffset,
    lengthFt: lengthFt ?? this.lengthFt,
    waypoints: waypoints ?? this.waypoints,
    colorOverride: clearColorOverride
        ? null
        : (colorOverride ?? this.colorOverride),
  );

  /// The color this run is actually drawn in: its own override if it has
  /// one, otherwise whatever the room's palette says its signal type is.
  Color colorFor([Map<SignalType, Color>? palette]) =>
      colorOverride ?? signalColor(signal, palette);

  /// True when this run is drawn in something other than its signal color —
  /// the legend calls those out so it doesn't quietly lie about the diagram.
  bool get hasCustomColor => colorOverride != null;

  Map<String, dynamic> toJson() => {
    'id': id,
    'fromNode': fromNodeId,
    'fromPort': fromPortId,
    'toNode': toNodeId,
    'toPort': toPortId,
    'signal': signal.name,
    if (label.isNotEmpty) 'label': label,
    if (labelOffset != Offset.zero)
      'labelOffset': {'x': labelOffset.dx, 'y': labelOffset.dy},
    if (lengthFt > 0) 'lengthFt': lengthFt,
    if (colorOverride != null)
      'color': (colorOverride!.toARGB32() & 0xFFFFFF)
          .toRadixString(16)
          .padLeft(6, '0'),
    if (waypoints.isNotEmpty)
      'waypoints': [
        for (final w in waypoints) {'x': w.dx, 'y': w.dy},
      ],
  };

  factory AvCable.fromJson(Map<String, dynamic> json) {
    final rawColor = json['color']?.toString();
    final parsed = rawColor == null ? null : int.tryParse(rawColor, radix: 16);
    return AvCable(
      id: json['id']?.toString() ?? '',
      fromNodeId: json['fromNode']?.toString() ?? '',
      fromPortId: json['fromPort']?.toString() ?? '',
      toNodeId: json['toNode']?.toString() ?? '',
      toPortId: json['toPort']?.toString() ?? '',
      signal: signalFromName(json['signal']?.toString()),
      label: json['label']?.toString() ?? '',
      labelOffset: json['labelOffset'] is Map
          ? Offset(
              (json['labelOffset']['x'] as num?)?.toDouble() ?? 0,
              (json['labelOffset']['y'] as num?)?.toDouble() ?? 0,
            )
          : Offset.zero,
      lengthFt: (json['lengthFt'] as num?)?.toDouble() ?? 0,
      colorOverride: parsed == null ? null : Color(0xFF000000 | parsed),
      waypoints: [
        for (final w in (json['waypoints'] as List? ?? []))
          if (w is Map)
            Offset(
              (w['x'] as num?)?.toDouble() ?? 0,
              (w['y'] as num?)?.toDouble() ?? 0,
            ),
      ],
    );
  }
}

/// What a run is called on the diagram when nobody has typed a cable ID for
/// it: the box at each end, source first.
///
/// [AvCable.label] is the run's ID — 'AV-01', the number printed on the
/// sleeve — and the cable schedule counts the runs that have none, so this is
/// deliberately NOT written into that field. It is what the canvas draws in
/// its place, because an unlabeled line on a page of forty is a line nobody
/// can follow: the two ends are the one thing you want to read off it without
/// tracing it back through the crossings.
String defaultCableLabel(AvNode from, AvNode to) =>
    '${shortNodeLabel(from.label)} → ${shortNodeLabel(to.label)}';

/// A box's name cut to something that fits on a cable without covering the
/// diagram. The long ones are all `<thing> — <what it feeds>`, and the head
/// of that is the part that identifies it.
String shortNodeLabel(String label) {
  final flat = label.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (flat.length <= 24) return flat;
  return '${flat.substring(0, 23).trimRight()}…';
}

/// Colors offered when recoloring a single run. The signal palette first —
/// so "make this one look like Dante" is one click — then a few neutrals that
/// aren't spoken for.
const List<Color> kCableSwatches = [
  Color(0xFF42A5F5),
  Color(0xFF5C6BC0),
  Color(0xFF7E57C2),
  Color(0xFF26C6DA),
  Color(0xFF66BB6A),
  Color(0xFF26A69A),
  Color(0xFF9CCC65),
  Color(0xFFFFA726),
  Color(0xFFEF5350),
  Color(0xFFEC407A),
  Color(0xFF78909C),
  Color(0xFFFFEE58),
  Color(0xFFAB47BC),
  Color(0xFF8D6E63),
  Color(0xFF616161),
  Color(0xFFECEFF1),
];

// ---------------------------------------------------------------------------
//  THE CANVAS BACKDROP
// ---------------------------------------------------------------------------

/// A picture laid behind the signal flow.
///
/// This used to be the room's floor plan, and only ever the floor plan. That
/// was the wrong picture in almost every case: a signal flow is laid out by
/// signal, not by geometry, so a plan behind it lines up with nothing, and the
/// drawings people actually wanted behind it — a title block, a riser sketch,
/// a marked-up screenshot of the last revision — were unreachable. So the
/// backdrop is now any image, chosen here and belonging to this canvas.
///
/// The file is referenced by NAME and copied in beside the config, on exactly
/// the same terms as a floor plan sheet: a room folder is the unit that gets
/// zipped and mailed, and an image referenced off somebody's desktop is a
/// broken picture the moment it leaves this machine.
class DiagramBackground {
  /// File name relative to the config's folder, or an absolute path. Empty
  /// means there is no backdrop, which is the default.
  final String imageFile;

  /// Natural pixel size, recorded on import so the canvas can lay out before
  /// the bytes have been decoded.
  final Size imageSize;

  /// 1 is opaque. The default is faint enough that the diagram still reads
  /// over it — a backdrop is there to be referred to, not looked at.
  final double opacity;

  /// How much of the canvas width the picture is drawn across, as a fraction.
  /// 1 fills it; less leaves it at the top-left as a reference panel.
  final double scale;

  const DiagramBackground({
    this.imageFile = '',
    this.imageSize = const Size(1200, 900),
    this.opacity = 0.35,
    this.scale = 1.0,
  });

  bool get hasImage => imageFile.trim().isNotEmpty;

  DiagramBackground copyWith({
    String? imageFile,
    Size? imageSize,
    double? opacity,
    double? scale,
  }) => DiagramBackground(
    imageFile: imageFile ?? this.imageFile,
    imageSize: imageSize ?? this.imageSize,
    opacity: opacity ?? this.opacity,
    scale: scale ?? this.scale,
  );

  Map<String, dynamic> toJson() => {
    if (imageFile.isNotEmpty) 'image': imageFile,
    'width': imageSize.width,
    'height': imageSize.height,
    'opacity': opacity,
    'scale': scale,
  };

  factory DiagramBackground.fromJson(Map<String, dynamic> json) =>
      DiagramBackground(
        imageFile: json['image']?.toString() ?? '',
        imageSize: Size(
          (json['width'] as num?)?.toDouble() ?? 1200,
          (json['height'] as num?)?.toDouble() ?? 900,
        ),
        opacity: ((json['opacity'] as num?)?.toDouble() ?? 0.35)
            .clamp(0.05, 1.0),
        scale: ((json['scale'] as num?)?.toDouble() ?? 1.0).clamp(0.1, 3.0),
      );
}

// ---------------------------------------------------------------------------
//  RACKS
// ---------------------------------------------------------------------------

enum RackFace { front, rear }

/// What kind of frame this is. Purely descriptive — it doesn't change the
/// geometry, it just tells whoever reads the elevation where the thing lives.
/// The list is a starting point; [RackFrame.kindLabel] carries free text so a
/// room can call it whatever it actually is.
const List<String> kRackKinds = [
  'Free-standing rack',
  'Wall-mounted rack',
  'Lectern built-in rack',
  'Credenza / cabinet rack',
  'Under-table rack',
  'Equipment room rack',
];

/// How many devices share one rail position, and which slice this one is.
///
/// A rail is divided into [columns] equal slices and this device sits in
/// slice [column]. Alone on a U that's 1 slice of 1 — the whole width. Drop a
/// second box on the same U and both become halves; a third makes thirds.
/// That is how a shelf of small gear actually gets recorded: a Revolabs
/// receiver, a DTP receiver and a micro PC all on the same 2U.
class RackColumn {
  final int column;
  final int columns;

  const RackColumn({this.column = 0, this.columns = 1});

  static const RackColumn full = RackColumn();

  /// Fraction of the rail this slice starts at and ends at, used for the
  /// overlap test — fractions compare correctly even when two neighboring
  /// rows are split a different number of ways.
  double get start => column / columns;
  double get end => (column + 1) / columns;

  bool overlaps(RackColumn other) => start < other.end && other.start < end;

  RackColumn copyWith({int? column, int? columns}) => RackColumn(
    column: column ?? this.column,
    columns: columns ?? this.columns,
  );

  /// How this reads in a report: "1 of 3 (left)" is noise, "1/3" is not.
  String get label => columns <= 1 ? 'Full' : '${column + 1}/$columns';
}

/// Most rails are split at most this many ways; beyond it the labels stop
/// being readable and it stops being a rack elevation.
const int kMaxRackColumns = 4;

/// A rack frame on the elevation page.
class RackFrame {
  final String id;
  final String name;
  final int heightU;

  /// What sort of frame it is — "Lectern built-in rack", "Wall-mounted rack",
  /// and so on. Free text, so a room isn't limited to [kRackKinds]. This used
  /// to be baked into the height presets ("12U wall"), which was wrong: a 12U
  /// frame is just as likely to be under a lectern.
  final String kind;

  /// Left edge on the elevation page; frames sit side by side.
  final double x;

  const RackFrame({
    required this.id,
    required this.name,
    required this.heightU,
    this.kind = '',
    this.x = 0,
  });

  RackFrame copyWith({String? name, int? heightU, String? kind, double? x}) =>
      RackFrame(
        id: id,
        name: name ?? this.name,
        heightU: heightU ?? this.heightU,
        kind: kind ?? this.kind,
        x: x ?? this.x,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'heightU': heightU,
    if (kind.isNotEmpty) 'kind': kind,
    'x': x,
  };

  factory RackFrame.fromJson(Map<String, dynamic> json) => RackFrame(
    id: json['id']?.toString() ?? '',
    name: json['name']?.toString() ?? 'Rack',
    heightU: (json['heightU'] as num?)?.toInt() ?? 42,
    kind: json['kind']?.toString() ?? '',
    x: (json['x'] as num?)?.toDouble() ?? 0,
  );
}

/// Rack presets offered when adding a frame.
/// Common heights offered as one-click shortcuts. Heights only — where the
/// frame lives is [RackFrame.kind], not something to infer from its size.
const List<int> kRackHeightPresets = [42, 24, 18, 12, 8, 6, 4, 2];

/// Where one device sits in a rack. Keyed by node id in the state map, so a
/// device can only be in one place — which is the physical truth.
class RackSlot {
  final String rackId;

  /// 1-based U of the device's BOTTOM rail, counting up from the floor, which
  /// is how rack elevations are actually numbered.
  final int startU;
  final RackFace face;

  /// Which slice of the rail this device takes; the whole width by default.
  final RackColumn slice;

  const RackSlot({
    required this.rackId,
    required this.startU,
    this.face = RackFace.front,
    this.slice = RackColumn.full,
  });

  RackSlot copyWith({
    String? rackId,
    int? startU,
    RackFace? face,
    RackColumn? slice,
  }) => RackSlot(
    rackId: rackId ?? this.rackId,
    startU: startU ?? this.startU,
    face: face ?? this.face,
    slice: slice ?? this.slice,
  );

  Map<String, dynamic> toJson() => {
    'rack': rackId,
    'startU': startU,
    'face': face.name,
    if (slice.columns > 1) 'column': slice.column,
    if (slice.columns > 1) 'columns': slice.columns,
  };

  factory RackSlot.fromJson(Map<String, dynamic> json) {
    // 'half' is the older two-slice format (left/right). Read it so diagrams
    // saved before rails could be split any number of ways still open.
    final legacyHalf = json['half']?.toString().trim().toLowerCase();
    final RackColumn slice;
    if (json['columns'] != null) {
      final columns = ((json['columns'] as num?)?.toInt() ?? 1).clamp(
        1,
        kMaxRackColumns,
      );
      final column = ((json['column'] as num?)?.toInt() ?? 0).clamp(
        0,
        columns - 1,
      );
      slice = RackColumn(column: column, columns: columns);
    } else if (legacyHalf == 'left') {
      slice = const RackColumn(column: 0, columns: 2);
    } else if (legacyHalf == 'right') {
      slice = const RackColumn(column: 1, columns: 2);
    } else {
      slice = RackColumn.full;
    }

    return RackSlot(
      rackId: json['rack']?.toString() ?? '',
      startU: (json['startU'] as num?)?.toInt() ?? 1,
      face: json['face']?.toString() == 'rear' ? RackFace.rear : RackFace.front,
      slice: slice,
    );
  }
}

// ---------------------------------------------------------------------------
//  RACK HARDWARE
// ---------------------------------------------------------------------------

/// The categories a piece of rack hardware falls into. Free text underneath —
/// [RackItem.category] is a String — but these are the ones with a button in
/// the rack editor, and the ones the estimate groups by.
const List<String> kRackItemCategories = [
  'Vent plate',
  'Blank plate',
  'Plate',
  'Shelf',
  'Clamping shelf',
  'Drawer',
  'Cable management',
  'Rack hardware',
];

/// Kinds offered for a rack occupant that is a BOX rather than a rack part —
/// the Cisco switch, the owner-furnished appliance, the mini PC on the shelf.
/// Free text underneath, like [kRackItemCategories]; what matters is that none
/// of these is in that list, because a category outside it is what puts the
/// item on the Equipment section of the estimate instead of Rack hardware.
const List<String> kRackDeviceCategories = [
  'Network switch',
  'Computer',
  'Appliance',
  'Amplifier',
  'Power',
  'Other equipment',
];

/// True when [category] describes a rack PART (a plate, a shelf, a lacing bar)
/// rather than a box. An empty category counts as a part: everything written
/// before there was anything else to be was a plate or a shelf.
bool isRackHardwareCategory(String category) {
  final name = category.trim();
  return name.isEmpty || kRackItemCategories.contains(name);
}

/// A vent plate, blank plate, shelf or drawer sitting in a rack.
///
/// Not an [AvNode]: none of these carry signal, and putting them on the signal
/// flow canvas would fill it with boxes nothing is ever cabled to. They occupy
/// rack units exactly as a device does — they share [RackSlot] and the same
/// placement rules — and they carry a price, so what the rack actually costs
/// includes the twelve blanks nobody remembers to quote.
///
/// [catalogModel] points back at the catalog entry it was taken from, so a
/// price revised on the parts list re-costs every rack that uses it. The local
/// copies of the height and price are what the rack was BUILT with and still
/// stand when the entry is gone.
class RackItem {
  /// `RACKITEM_<n>`, and the key it is stored under in the rack slot map.
  final String id;

  /// Catalog model this came from ('' for a one-off typed in by hand).
  final String catalogModel;

  final String label;
  final String category;
  final String partNumber;
  final int rackUnits;

  /// Unit price at the time it was placed; the catalog's price wins when the
  /// entry is still there — see `rackItemUnitPrice` in cost_estimate.dart.
  final double price;

  final String notes;

  const RackItem({
    required this.id,
    this.catalogModel = '',
    required this.label,
    this.category = '',
    this.partNumber = '',
    this.rackUnits = 1,
    this.price = 0,
    this.notes = '',
  });

  /// The same item under a different id — the rack editor's "add another".
  RackItem withId(String newId) => RackItem(
    id: newId,
    catalogModel: catalogModel,
    label: label,
    category: category,
    partNumber: partNumber,
    rackUnits: rackUnits,
    price: price,
    notes: notes,
  );

  RackItem copyWith({
    String? catalogModel,
    String? label,
    String? category,
    String? partNumber,
    int? rackUnits,
    double? price,
    String? notes,
  }) => RackItem(
    id: id,
    catalogModel: catalogModel ?? this.catalogModel,
    label: label ?? this.label,
    category: category ?? this.category,
    partNumber: partNumber ?? this.partNumber,
    rackUnits: rackUnits ?? this.rackUnits,
    price: price ?? this.price,
    notes: notes ?? this.notes,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    if (catalogModel.isNotEmpty) 'catalogModel': catalogModel,
    'label': label,
    if (category.isNotEmpty) 'category': category,
    if (partNumber.isNotEmpty) 'partNumber': partNumber,
    'rackUnits': rackUnits,
    if (price > 0) 'price': price,
    if (notes.isNotEmpty) 'notes': notes,
  };

  factory RackItem.fromJson(Map<String, dynamic> json) => RackItem(
    id: json['id']?.toString() ?? '',
    catalogModel: json['catalogModel']?.toString() ?? '',
    label: json['label']?.toString() ?? 'Rack item',
    category: json['category']?.toString() ?? '',
    partNumber: json['partNumber']?.toString() ?? '',
    rackUnits: (json['rackUnits'] as num?)?.toInt() ?? 1,
    price: (json['price'] as num?)?.toDouble() ?? 0,
    notes: json['notes']?.toString() ?? '',
  );
}

// ---------------------------------------------------------------------------
//  CABLE ROUTING
// ---------------------------------------------------------------------------

/// Builds the polyline for [cable] between two nodes.
///
/// Manual waypoints win outright. Otherwise the route is orthogonal: it steps
/// out of the source port along its normal, runs down a vertical lane, and
/// steps into the destination port along its normal. [lane] shifts that
/// vertical leg so cables sharing a corridor don't stack on one line.
///
/// When the quick shapes all cut through something, a real pathfinder takes
/// over ([latticeRoute]), so a run cannot end up drawn behind a device.
List<Offset> routeCable({
  required AvNode fromNode,
  required AvNode toNode,
  required AvCable cable,
  double lane = 0,
  List<Rect> obstacles = const [],
  Rect? bounds,
}) {
  final start = fromNode.anchorOf(cable.fromPortId);
  final end = toNode.anchorOf(cable.toPortId);

  // Hand-placed bends say where the run should GO; they don't license it to
  // cut through a device on the way. Each leg between consecutive bends is
  // kept exactly as drawn when it's clear, and routed around when it isn't,
  // so the shape the user asked for survives without the line crossing a box.
  if (cable.waypoints.isNotEmpty) {
    return routeThrough([start, ...cable.waypoints, end], obstacles);
  }

  const stub = 18.0;
  final sN = fromNode.normalOf(cable.fromPortId);
  final eN = toNode.normalOf(cable.toPortId);
  final a = start + Offset(sN.dx * stub, sN.dy * stub);
  final b = end + Offset(eN.dx * stub, eN.dy * stub);

  List<Offset> full(List<Offset> middle) => [start, ...middle, end];

  // Check the WHOLE run, stubs included. The stub leaves its port straight
  // out of the box face, but a neighbor parked right against that face can
  // still be in the way — checking only the middle is how runs kept ending
  // up drawn across a device.
  // A route is only usable if it stays ON THE PAGE. The detour lanes are
  // worked out from the boxes they are getting past — "just above the topmost
  // one", "150px to the left" — and near the edges of the drawing that lands
  // outside the canvas, where the run is simply not drawn: the line leaves one
  // port, disappears, and comes back at the other. Every candidate is checked
  // against the page as well as against the boxes.
  bool onPage(List<Offset> points) {
    final page = bounds;
    if (page == null) return true;
    for (final p in points) {
      if (p.dx < page.left ||
          p.dx > page.right ||
          p.dy < page.top ||
          p.dy > page.bottom) {
        return false;
      }
    }
    return true;
  }

  bool clear(List<Offset> middle) {
    final points = full(middle);
    return onPage(points) && !polylineHitsAny(points, obstacles);
  }

  // --- the quick shapes, tried nearest-to-ideal first --------------------
  final candidates = <List<Offset>>[];

  if (sN.dy == 0 && eN.dy == 0) {
    if ((a.dy - b.dy).abs() < 1) candidates.add([a, b]);
    final ideal = (a.dx + b.dx) / 2 + lane;
    for (final shift in _kDetourShifts) {
      final midX = ideal + shift;
      candidates.add([a, Offset(midX, a.dy), Offset(midX, b.dy), b]);
    }
    final band = _clearBand(obstacles, a, b, horizontal: true, bounds: bounds);
    if (band != null) {
      candidates.add([a, Offset(a.dx, band), Offset(b.dx, band), b]);
    }
  } else if (sN.dx == 0 && eN.dx == 0) {
    if ((a.dx - b.dx).abs() < 1) candidates.add([a, b]);
    final ideal = (a.dy + b.dy) / 2 + lane;
    for (final shift in _kDetourShifts) {
      final midY = ideal + shift;
      candidates.add([a, Offset(a.dx, midY), Offset(b.dx, midY), b]);
    }
    final band =
        _clearBand(obstacles, a, b, horizontal: false, bounds: bounds);
    if (band != null) {
      candidates.add([a, Offset(band, a.dy), Offset(band, b.dy), b]);
    }
  } else {
    candidates
        .add([a, sN.dy == 0 ? Offset(b.dx, a.dy) : Offset(a.dx, b.dy), b]);
    candidates
        .add([a, sN.dy == 0 ? Offset(a.dx, b.dy) : Offset(b.dx, a.dy), b]);
  }

  for (final middle in candidates) {
    if (clear(middle)) return full(middle);
  }

  // --- nothing simple fits: find an actual way through -------------------
  // First keeping the tidy stubs, since a run that leaves its port squarely
  // reads far better than one that sets off at the first opportunity.
  final viaStubs = latticeRoute(a, b, obstacles, bounds: bounds);
  if (viaStubs != null && clear(viaStubs)) return full(viaStubs);

  // The stub itself is fouled by something parked against the port, so let
  // the search start at the port instead of 18px out from it.
  final direct = latticeRoute(start, end, obstacles, bounds: bounds);
  if (direct != null && !polylineHitsAny(direct, obstacles)) return direct;

  // Genuinely nowhere to go (a port walled in on every side). Draw the
  // straight run rather than nothing, so the connection is still visible.
  return full([a, b]);
}

/// Every run drawn on its own line where two of them share a corridor.
///
/// The router works one cable at a time, and two cables with the same problem
/// get the same answer: the lane over a block of boxes, the channel the
/// pathfinder found, the leg into a port from directly above — all of them are
/// the SAME coordinate for every run that needs them, so six cables come out
/// drawn as one. On the page that is not a tidy diagram, it is a diagram that
/// under-reports the job: five of the six leads are invisible, and the one you
/// can see is whichever was drawn last.
///
/// The cabling sheet has always fanned runs sharing an edge onto their own
/// lanes ([kCablingLaneStep]); this is the same idea applied to a router that
/// produces polylines rather than straight edges. Legs that lie on top of each
/// other are found, grouped, and slid apart — a horizontal leg in y, a
/// vertical leg in x — leaving the ports they start and end on exactly where
/// they are.
///
/// Only INTERIOR legs move. The first and last leg of a run is its stub off
/// the port face: it is 18px long, it lands on a connector somebody has to be
/// able to point at, and moving it would take the line off its own socket.
///
/// The spread is deliberately small — a few pixels either side, never more
/// than [_kFanMaxSpread] in total. The router keeps its routes 10px clear of
/// every box, so a nudge inside that margin cannot push a run into a device,
/// and a fan wide enough to be obvious is a fan that no longer reads as one
/// bundle going the same way.
Map<String, List<Offset>> fanOverlappingRuns(
  Map<String, List<Offset>> routes,
) {
  // Straightened first: a route arrives as its stub plus the shape the router
  // chose, and the stub is often in line with the leg after it. Two points
  // describing one straight leg would have the fan treat half of it as
  // interior and the other half as the piece that lands on the port, and slide
  // them apart from each other — a kink in the middle of a straight run.
  final merged = {
    for (final e in routes.entries) e.key: _mergeCollinear(e.value),
  };

  // Every interior leg on the page: which run it belongs to, where in that
  // run's point list it is, and the line it lies on.
  final legs = <_Leg>[];
  merged.forEach((id, points) {
    for (int i = 1; i < points.length - 2; i++) {
      final a = points[i], b = points[i + 1];
      final horizontal = (a.dy - b.dy).abs() < 0.5;
      final vertical = (a.dx - b.dx).abs() < 0.5;
      if (horizontal == vertical) continue; // diagonal, or a zero-length hop
      // Both neighbors have to be square to this leg. Sliding a leg moves
      // the two corners it shares, which only lengthens a perpendicular
      // neighbor — but would tilt a parallel one, and a diagonal line on an
      // orthogonal drawing reads as a mistake.
      if (!_squareTo(points[i - 1], points[i], horizontal) ||
          !_squareTo(points[i + 1], points[i + 2], horizontal)) {
        continue;
      }
      legs.add(_Leg(
        id: id,
        index: i,
        horizontal: horizontal,
        at: horizontal ? a.dy : a.dx,
        from: horizontal ? math.min(a.dx, b.dx) : math.min(a.dy, b.dy),
        to: horizontal ? math.max(a.dx, b.dx) : math.max(a.dy, b.dy),
      ));
    }
  });
  if (legs.length < 2) return merged;

  // Legs on the same line that actually overlap along it. Two runs crossing
  // the same corridor at different heights are not on top of each other and
  // are left alone.
  final groups = <List<_Leg>>[];
  final taken = List<bool>.filled(legs.length, false);
  for (int i = 0; i < legs.length; i++) {
    if (taken[i]) continue;
    final group = [legs[i]];
    taken[i] = true;
    for (int j = i + 1; j < legs.length; j++) {
      if (taken[j]) continue;
      if (!legs[i].sharesLineWith(legs[j])) continue;
      // Against the FIRST member, so a chain of legs each overlapping the
      // next does not walk across the page one lane at a time.
      if (!legs[i].overlaps(legs[j])) continue;
      group.add(legs[j]);
      taken[j] = true;
    }
    if (group.length > 1) groups.add(group);
  }
  if (groups.isEmpty) return merged;

  final out = {for (final e in merged.entries) e.key: [...e.value]};
  for (final group in groups) {
    // Stable order, so a run does not swap lanes between repaints.
    group.sort((a, b) => a.id.compareTo(b.id));
    final step = math.min(
      _kFanStep,
      _kFanMaxSpread / math.max(1, group.length - 1),
    );
    for (int i = 0; i < group.length; i++) {
      final shift = (i - (group.length - 1) / 2) * step;
      if (shift == 0) continue;
      final leg = group[i];
      final points = out[leg.id]!;
      // Moving both ends of the leg slides the leg itself; the legs either
      // side of it are perpendicular, so the same move only makes them a few
      // pixels longer or shorter. That is what keeps the run joined up.
      for (final at in [leg.index, leg.index + 1]) {
        points[at] = leg.horizontal
            ? Offset(points[at].dx, points[at].dy + shift)
            : Offset(points[at].dx + shift, points[at].dy);
      }
    }
  }
  return out;
}

/// Runs closer than this along a shared stretch read as one line.
const double kRunMinGap = 6;

/// How close to the page edge [spreadOverlappingRuns] may move a run.
const double kRunPageMargin = 8;

/// Track spacings [spreadOverlappingRuns] tries, widest first.
const List<double> _kSpreadSteps = [12, 10, 8, 6];

/// Every run on a line of its own: legs that lie on or within [kRunMinGap]
/// of each other are moved onto evenly spaced tracks.
///
/// Unlike [fanOverlappingRuns], which keeps every nudge inside the router's
/// clearance, this checks each move against [obstacles] and the other runs,
/// so it can open a bundle out as wide as the corridor allows. The order of
/// the tracks is the one that crosses the fewest lines. A bundle with no
/// room for even the narrowest spacing gets the small fan instead.
///
/// A moved leg stays at least [kRunPageMargin] inside [bounds], so no run is
/// pushed off the edge of the page.
Map<String, List<Offset>> spreadOverlappingRuns(
  Map<String, List<Offset>> routes, {
  List<Rect> obstacles = const [],
  Rect? bounds,
}) {
  final out = {
    for (final e in routes.entries) e.key: _mergeCollinear(e.value),
  };
  final ids = out.keys.toList()..sort();

  // The leg of run [id] from point [i] to [i + 1], if it can be slid: an
  // interior leg, square to both neighbors.
  _Leg? legAt(String id, int i) {
    final points = out[id]!;
    if (i < 1 || i > points.length - 3) return null;
    final a = points[i], b = points[i + 1];
    final horizontal = (a.dy - b.dy).abs() < 0.5;
    final vertical = (a.dx - b.dx).abs() < 0.5;
    if (horizontal == vertical) return null;
    if (!_squareTo(points[i - 1], points[i], horizontal) ||
        !_squareTo(points[i + 1], points[i + 2], horizontal)) {
      return null;
    }
    return _Leg(
      id: id,
      index: i,
      horizontal: horizontal,
      at: horizontal ? a.dy : a.dx,
      from: horizontal ? math.min(a.dx, b.dx) : math.min(a.dy, b.dy),
      to: horizontal ? math.max(a.dx, b.dx) : math.max(a.dy, b.dy),
    );
  }

  // Every straight piece of every run, as a leg (movable or not).
  List<_Leg> allSegments() => [
        for (final id in ids)
          for (int i = 0; i + 1 < out[id]!.length; i++)
            if (_straight(out[id]![i], out[id]![i + 1]) case final h?)
              _Leg(
                id: id,
                index: i,
                horizontal: h,
                at: h ? out[id]![i].dy : out[id]![i].dx,
                from: h
                    ? math.min(out[id]![i].dx, out[id]![i + 1].dx)
                    : math.min(out[id]![i].dy, out[id]![i + 1].dy),
                to: h
                    ? math.max(out[id]![i].dx, out[id]![i + 1].dx)
                    : math.max(out[id]![i].dy, out[id]![i + 1].dy),
              ),
      ];

  // Two runs leaving or reaching the same connector meet there.
  bool shareEnd(String a, String b) {
    final p = out[a]!, q = out[b]!;
    return (p.first - q.first).distance < 0.5 ||
        (p.last - q.last).distance < 0.5;
  }

  bool tooClose(_Leg a, _Leg b) =>
      a.id != b.id &&
      a.horizontal == b.horizontal &&
      (a.at - b.at).abs() < kRunMinGap &&
      a.overlaps(b);

  // The leg and its two neighbors with the leg moved to [v].
  List<(Offset, Offset)> segmentsAt(_Leg leg, double v) {
    final p = out[leg.id]!;
    Offset moved(Offset q) =>
        leg.horizontal ? Offset(q.dx, v) : Offset(v, q.dy);
    final a = moved(p[leg.index]), b = moved(p[leg.index + 1]);
    return [(p[leg.index - 1], a), (a, b), (b, p[leg.index + 2])];
  }

  // [leg] at [v] keeps its distance from every other line in [others].
  bool clearOf(List<_Leg> others, _Leg leg, double v, Set<String> skip) {
    for (final o in others) {
      if (o.horizontal != leg.horizontal) continue;
      if (skip.contains('${o.id}#${o.index}')) continue;
      if (o.id == leg.id && (o.index - leg.index).abs() <= 1) continue;
      if ((o.at - v).abs() >= kRunMinGap) continue;
      if (math.min(o.to, leg.to) - math.max(o.from, leg.from) > 6) {
        return false;
      }
    }
    return true;
  }

  // The leg can sit at [v]: its neighbors keep their direction and length,
  // and nothing new runs into a box.
  bool fits(_Leg leg, double v) {
    final page = bounds;
    if (page != null) {
      final lo = (leg.horizontal ? page.top : page.left) + kRunPageMargin;
      final hi = (leg.horizontal ? page.bottom : page.right) - kRunPageMargin;
      if (v < lo || v > hi) return false;
    }
    final p = out[leg.id]!;
    final last = p.length - 1;
    for (final (corner, other, otherIndex) in [
      (p[leg.index], p[leg.index - 1], leg.index - 1),
      (p[leg.index + 1], p[leg.index + 2], leg.index + 2),
    ]) {
      final o = leg.horizontal ? other.dy : other.dx;
      final was = leg.at - o, now = v - o;
      final stub = otherIndex == 0 || otherIndex == last;
      if (was.sign != now.sign || now.abs() < (stub ? 8 : 3)) return false;
      // Longer than before: the added piece must be clear.
      if (now.abs() > was.abs()) {
        final grown =
            leg.horizontal ? Offset(corner.dx, v) : Offset(v, corner.dy);
        if (_segmentBlocked(corner, grown, obstacles)) return false;
      }
    }
    final (a, b) = segmentsAt(leg, v)[1];
    return !_segmentBlocked(a, b, obstacles);
  }

  void move(_Leg leg, double v) {
    final p = out[leg.id]!;
    for (final k in [leg.index, leg.index + 1]) {
      p[k] = leg.horizontal ? Offset(p[k].dx, v) : Offset(v, p[k].dy);
    }
  }

  // --- 1. bundles: legs on (nearly) the same line, put on tracks ---------
  final legs = [
    for (final id in ids)
      for (int i = 1; i < out[id]!.length - 2; i++) ?legAt(id, i),
  ];
  final parent = List<int>.generate(legs.length, (i) => i);
  int find(int i) {
    while (parent[i] != i) {
      parent[i] = parent[parent[i]];
      i = parent[i];
    }
    return i;
  }

  for (int i = 0; i < legs.length; i++) {
    for (int j = i + 1; j < legs.length; j++) {
      if (tooClose(legs[i], legs[j])) parent[find(i)] = find(j);
    }
  }
  final bundles = <int, List<_Leg>>{};
  for (int i = 0; i < legs.length; i++) {
    bundles.putIfAbsent(find(i), () => []).add(legs[i]);
  }

  int crossings(List<(Offset, Offset)> s, List<(Offset, Offset)> t) {
    var n = 0;
    for (final (a, b) in s) {
      for (final (c, d) in t) {
        if (_segmentsCross(a, b, c, d)) n++;
      }
    }
    return n;
  }

  for (final bundle in bundles.values) {
    if (bundle.length < 2) continue;
    final n = bundle.length;
    final keys = {for (final l in bundle) '${l.id}#${l.index}'};
    final centre = bundle.fold<double>(0, (s, l) => s + l.at) / n;
    final others = allSegments();

    // Track order: by where they are now, then swapped while that crosses
    // fewer lines.
    final order = [...bundle]..sort((a, b) {
        final c = a.at.compareTo(b.at);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    int cost(_Leg low, _Leg high) => crossings(
          segmentsAt(low, centre - 5),
          segmentsAt(high, centre + 5),
        );
    for (var pass = 0; pass < n; pass++) {
      var swapped = false;
      for (int i = 0; i + 1 < n; i++) {
        if (cost(order[i + 1], order[i]) < cost(order[i], order[i + 1])) {
          final t = order[i];
          order[i] = order[i + 1];
          order[i + 1] = t;
          swapped = true;
        }
      }
      if (!swapped) break;
    }

    // Tracks laid one at a time, each on the first clear line at least a
    // step past the last. Centred on the bundle first, then started lower
    // so a box hard against one side can be stepped round.
    List<double>? tracks;
    search:
    for (final step in _kSpreadSteps) {
      for (int k = 0; k <= math.min(n, 8); k++) {
        final start = centre - ((n - 1) / 2 + k) * step;
        final at = <double>[];
        var next = start;
        for (final leg in order) {
          double? found;
          for (var v = next; v <= next + 150; v += 3) {
            if (fits(leg, v) && clearOf(others, leg, v, keys)) {
              found = v;
              break;
            }
          }
          if (found == null) break;
          at.add(found);
          next = found + step;
        }
        if (at.length == n) {
          tracks = at;
          break search;
        }
      }
    }
    // No room anywhere: the small fan, inside the router's clearance.
    tracks ??= [
      for (int i = 0; i < n; i++)
        centre +
            (i - (n - 1) / 2) *
                math.min(_kFanStep, _kFanMaxSpread / math.max(1, n - 1)),
    ];
    for (int i = 0; i < n; i++) {
      var v = tracks[i];
      // Never off the page, even in the small fan.
      if (bounds case final page?) {
        final horizontal = order[i].horizontal;
        v = v.clamp(
          (horizontal ? page.top : page.left) + 2,
          math.max(
            (horizontal ? page.top : page.left) + 2,
            (horizontal ? page.bottom : page.right) - 2,
          ),
        );
      }
      move(order[i], v);
    }
  }

  // --- 2. end to end: one run's last leg on another's first --------------
  // Neither can slide off its connector, so a corner beside one of them is
  // moved to shorten it until the two no longer share a stretch.
  for (var round = 0; round < 40; round++) {
    final segs = allSegments();
    var fixed = false;
    outer:
    for (int i = 0; i < segs.length; i++) {
      for (int j = i + 1; j < segs.length; j++) {
        final s = segs[i], t = segs[j];
        if (!tooClose(s, t) || shareEnd(s.id, t.id)) continue;
        for (final (x, y) in [(s, t), (t, s)]) {
          final p = out[x.id]!;
          for (final end in [x.index, x.index + 1]) {
            // The leg square to x at that end.
            final leg = legAt(x.id, end == x.index ? end - 1 : end);
            if (leg == null) continue;
            final xe = x.horizontal ? p[end].dx : p[end].dy;
            final shrinkDown = xe >= x.to - 0.5;
            final target =
                shrinkDown ? y.from - kRunMinGap - 1 : y.to + kRunMinGap + 1;
            for (var d = 0.0; d <= 60; d += 3) {
              final v = shrinkDown ? target - d : target + d;
              final rest = shrinkDown ? v - x.from : x.to - v;
              if (rest < 3) break;
              if (fits(leg, v) && clearOf(segs, leg, v, const {})) {
                move(leg, v);
                fixed = true;
                break outer;
              }
            }
          }
        }
      }
    }
    if (!fixed) break;
  }
  return out;
}

/// True for a horizontal piece, false for a vertical one, null for a slant
/// or a point.
bool? _straight(Offset a, Offset b) {
  final horizontal = (a.dy - b.dy).abs() < 0.5;
  final vertical = (a.dx - b.dx).abs() < 0.5;
  return horizontal == vertical ? null : horizontal;
}

/// True when segments [a]-[b] and [c]-[d] properly cross.
bool _segmentsCross(Offset a, Offset b, Offset c, Offset d) {
  double turn(Offset p, Offset q, Offset r) =>
      (q.dx - p.dx) * (r.dy - p.dy) - (q.dy - p.dy) * (r.dx - p.dx);
  final d1 = turn(c, d, a), d2 = turn(c, d, b);
  final d3 = turn(a, b, c), d4 = turn(a, b, d);
  return d1 * d2 < 0 && d3 * d4 < 0;
}

/// How far apart runs sharing a corridor are fanned, and the widest the whole
/// fan is allowed to open. Inside the 10px clearance the router keeps around
/// every box, so a fanned run cannot end up drawn into a device.
const double _kFanStep = 5;
const double _kFanMaxSpread = 16;

/// True when the leg [a] -> [b] runs square to a leg of the given direction.
bool _squareTo(Offset a, Offset b, bool horizontal) =>
    horizontal ? (a.dx - b.dx).abs() < 0.5 : (a.dy - b.dy).abs() < 0.5;

/// One straight leg of a routed run, for [fanOverlappingRuns].
class _Leg {
  final String id;
  final int index;
  final bool horizontal;

  /// The line it lies on: its y for a horizontal leg, its x for a vertical.
  final double at;

  /// Where it starts and ends along that line.
  final double from;
  final double to;

  const _Leg({
    required this.id,
    required this.index,
    required this.horizontal,
    required this.at,
    required this.from,
    required this.to,
  });

  /// Same orientation, same line — within a hair, since two routes computed
  /// separately land on the same coordinate to the pixel but not always to
  /// the fraction.
  bool sharesLineWith(_Leg other) =>
      horizontal == other.horizontal && (at - other.at).abs() < 1.5;

  /// And actually on top of each other rather than end to end. The margin
  /// stops two legs that merely touch at a corner from being fanned.
  bool overlaps(_Leg other) =>
      math.min(to, other.to) - math.max(from, other.from) > 6;
}

/// How far sideways the router will slide a leg looking for a clear line,
/// nearest first so a diagram that doesn't need detours never gets one.
const List<double> _kDetourShifts = [
  0, 30, -30, 60, -60, 100, -100, 150, -150, 210, -210,
];

/// A coordinate just outside every obstacle between [a] and [b] — the lane a
/// cable can take to get over or under (or left or right of) the whole
/// obstruction in one go. Returns the nearer of the two sides.
double? _clearBand(
  List<Rect> obstacles,
  Offset a,
  Offset b, {
  required bool horizontal,
  Rect? bounds,
}) {
  if (obstacles.isEmpty) return null;
  const margin = 26.0;

  double lo = double.infinity, hi = -double.infinity;
  for (final r in obstacles) {
    lo = math.min(lo, horizontal ? r.top : r.left);
    hi = math.max(hi, horizontal ? r.bottom : r.right);
  }
  if (lo == double.infinity) return null;

  final over = lo - margin;
  final under = hi + margin;
  // A lane off the top (or off the left) of the page is no lane at all — the
  // run drawn along it is invisible. The far side is tried instead, and when
  // neither is on the page there is no band and the caller falls through to
  // the pathfinder.
  final low = horizontal ? bounds?.top : bounds?.left;
  final high = horizontal ? bounds?.bottom : bounds?.right;
  final overOk = (low == null || over >= low) && (high == null || over <= high);
  final underOk =
      (low == null || under >= low) && (high == null || under <= high);
  if (!overOk && !underOk) return null;
  if (!overOk) return under;
  if (!underOk) return over;

  final from = horizontal ? a.dy : a.dx;
  final to = horizontal ? b.dy : b.dx;
  final mid = (from + to) / 2;
  return (mid - over).abs() <= (mid - under).abs() ? over : under;
}

// ---------------------------------------------------------------------------
//  GUARANTEED ORTHOGONAL ROUTING
// ---------------------------------------------------------------------------

/// Clearance kept between a route and the boxes it passes.
const double _kLatticeMargin = 14.0;

/// Ceilings on the search, so a very busy page can never stall a repaint.
const int _kMaxLatticeNodes = 22000;
const int _kMaxExpansions = 60000;

/// An orthogonal path from [a] to [b] that touches none of [obstacles], or
/// null when there genuinely isn't one.
///
/// A* over the lattice formed by the obstacle edges: every useful turning
/// point in an orthogonal layout lies on a line just outside some box, so
/// searching only those coordinates finds a route when one exists without
/// paying for a fine pixel grid. This is the backstop behind the quick shapes
/// in [routeCable] — those handle the common cases, this one guarantees the
/// result is never drawn through a device.
List<Offset>? latticeRoute(
  Offset a,
  Offset b,
  List<Rect> allObstacles, {
  Rect? bounds,
}) {
  // A box that swallows one of the stub points can't be respected — there
  // would be no way out of it — so it is dropped for this run rather than
  // making the whole search fail and fall back to a straight line.
  bool swallows(Rect r, Offset p) =>
      p.dx > r.left && p.dx < r.right && p.dy > r.top && p.dy < r.bottom;
  final obstacles = [
    for (final r in allObstacles)
      if (!swallows(r, a) && !swallows(r, b)) r,
  ];
  if (obstacles.isEmpty) return [a, b];

  // Candidate turning coordinates: the two endpoints, plus a channel just
  // outside every box on all four sides.
  final xs = <double>{a.dx, b.dx};
  final ys = <double>{a.dy, b.dy};
  // A channel outside the page is not a channel the run can use: it would be
  // drawn where the canvas is not. The endpoints are always kept — they are
  // ports on real boxes, and a route has to reach them wherever they are.
  bool xOnPage(double v) =>
      bounds == null || (v >= bounds.left && v <= bounds.right);
  bool yOnPage(double v) =>
      bounds == null || (v >= bounds.top && v <= bounds.bottom);
  for (final r in obstacles) {
    for (final x in [r.left - _kLatticeMargin, r.right + _kLatticeMargin]) {
      if (xOnPage(x)) xs.add(x);
    }
    for (final y in [r.top - _kLatticeMargin, r.bottom + _kLatticeMargin]) {
      if (yOnPage(y)) ys.add(y);
    }
  }

  final xList = xs.toList()..sort();
  final yList = ys.toList()..sort();
  final nx = xList.length, ny = yList.length;
  if (nx * ny > _kMaxLatticeNodes) return null;

  int nearest(List<double> values, double v) {
    int best = 0;
    double bestGap = double.infinity;
    for (int i = 0; i < values.length; i++) {
      final gap = (values[i] - v).abs();
      if (gap < bestGap) {
        bestGap = gap;
        best = i;
      }
    }
    return best;
  }

  final startI = nearest(xList, a.dx);
  final startJ = nearest(yList, a.dy);
  final goalI = nearest(xList, b.dx);
  final goalJ = nearest(yList, b.dy);

  // State carries the direction it arrived from, so turns can be charged for
  // and the result comes out with as few bends as the geometry allows.
  // 0 = start (no direction yet), 1 = horizontal, 2 = vertical.
  int key(int i, int j, int dir) => (i * ny + j) * 3 + dir;

  final gScore = <int, double>{};
  final cameFrom = <int, int>{};
  final open = _MinHeap();

  double heuristic(int i, int j) =>
      (xList[i] - xList[goalI]).abs() + (yList[j] - yList[goalJ]).abs();

  final startKey = key(startI, startJ, 0);
  gScore[startKey] = 0;
  open.push(startKey, heuristic(startI, startJ));

  const turnPenalty = 30.0;
  int expansions = 0;
  int? goalKey;

  while (!open.isEmpty) {
    final current = open.pop();
    final ci = current ~/ 3 ~/ ny;
    final cj = (current ~/ 3) % ny;
    final cdir = current % 3;

    if (ci == goalI && cj == goalJ) {
      goalKey = current;
      break;
    }
    if (++expansions > _kMaxExpansions) return null;

    final g = gScore[current]!;
    for (int step = 0; step < 4; step++) {
      final ni = ci + (step == 0 ? 1 : (step == 1 ? -1 : 0));
      final nj = cj + (step == 2 ? 1 : (step == 3 ? -1 : 0));
      if (ni < 0 || ni >= nx || nj < 0 || nj >= ny) continue;

      final from = Offset(xList[ci], yList[cj]);
      final to = Offset(xList[ni], yList[nj]);
      if (_segmentBlocked(from, to, obstacles)) continue;

      final ndir = step < 2 ? 1 : 2;
      final cost =
          (to - from).distance + (cdir != 0 && cdir != ndir ? turnPenalty : 0);
      final nKey = key(ni, nj, ndir);
      final tentative = g + cost;
      if (tentative < (gScore[nKey] ?? double.infinity)) {
        gScore[nKey] = tentative;
        cameFrom[nKey] = current;
        open.push(nKey, tentative + heuristic(ni, nj));
      }
    }
  }

  if (goalKey == null) return null;

  final points = <Offset>[];
  int? cursor = goalKey;
  while (cursor != null) {
    final i = cursor ~/ 3 ~/ ny;
    final j = (cursor ~/ 3) % ny;
    points.add(Offset(xList[i], yList[j]));
    cursor = cameFrom[cursor];
  }
  final route = points.reversed.toList();

  // The lattice snapped the ends to the nearest coordinate; put the real stub
  // points back so the run meets its ports exactly.
  route.first = a;
  route.last = b;
  return _mergeCollinear(route);
}

/// The line through [guide] — two ends with any hand-placed bends between
/// them — kept exactly as drawn where it is clear, and routed around what is
/// in the way where it is not.
///
/// Hand-placed bends say where the run should GO; they do not license it to
/// cut through a device on the way. Each leg is checked on its own, so the
/// shape somebody asked for survives without the line crossing a box.
///
/// Shared by the signal flow, the cabling drawing and the floor plan: all
/// three let a run be steered by hand, and a bend that behaved differently
/// depending on which sheet it was dragged on would be three features.
List<Offset> routeThrough(List<Offset> guide, List<Rect> obstacles) {
  if (guide.length < 2) return guide;
  if (obstacles.isEmpty) return _mergeCollinear(guide);

  final out = <Offset>[guide.first];
  for (int i = 0; i < guide.length - 1; i++) {
    final p = guide[i], q = guide[i + 1];
    if (!_segmentBlocked(p, q, obstacles)) {
      out.add(q);
      continue;
    }
    final detour = latticeRoute(p, q, obstacles);
    if (detour == null) {
      out.add(q); // nowhere to go; the straight leg is the best on offer
      continue;
    }
    out.addAll(detour.skip(1));
  }
  return _mergeCollinear(out);
}

/// Where a new bend belongs in [waypoints]: the leg of the guide line
/// ([start], the bends, [end]) that [at] sits nearest to.
///
/// Worked out against the GUIDE rather than the drawn path, whose detours
/// round obstacles carry points nobody placed — insert against those and the
/// new bend lands in the wrong slot as soon as a leg has been re-routed.
int bendInsertIndex(
  Offset start,
  List<Offset> waypoints,
  Offset end,
  Offset at,
) {
  final guide = [start, ...waypoints, end];
  double best = double.infinity;
  int index = waypoints.length;
  for (int i = 0; i < guide.length - 1; i++) {
    final d = distanceToSegmentPoint(at, guide[i], guide[i + 1]);
    if (d < best) {
      best = d;
      index = i;
    }
  }
  return index.clamp(0, waypoints.length);
}

/// Distance from [p] to the segment [a]-[b].
double distanceToSegmentPoint(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return (p - a).distance;
  final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

/// Drops points sitting in the middle of a straight run, so the painter
/// doesn't round a corner that isn't there.
List<Offset> _mergeCollinear(List<Offset> points) {
  if (points.length < 3) return points;
  final out = <Offset>[points.first];
  for (int i = 1; i < points.length - 1; i++) {
    final prev = out.last, here = points[i], next = points[i + 1];
    final straight =
        ((prev.dx - here.dx).abs() < 0.01 &&
                (here.dx - next.dx).abs() < 0.01) ||
            ((prev.dy - here.dy).abs() < 0.01 &&
                (here.dy - next.dy).abs() < 0.01);
    if (!straight) out.add(here);
  }
  out.add(points.last);
  return out;
}

bool _segmentBlocked(Offset p, Offset q, List<Rect> obstacles) {
  for (final r in obstacles) {
    if (segmentHitsRect(p, q, r)) return true;
  }
  return false;
}

/// True when the segment [p]->[q] passes through the INTERIOR of [r].
///
/// Exact (Liang-Barsky clipping) rather than sampled: a sampled test can step
/// straight over a thin sliver of a box and call a blocked run clear, which
/// is exactly how cables ended up drawn behind devices.
///
/// Touching an edge is allowed — routes are meant to run along the channel
/// just outside a box — so only a genuine crossing of the inside counts.
bool segmentHitsRect(Offset p, Offset q, Rect r) {
  if (r.width <= 0 || r.height <= 0) return false;

  const eps = 0.01;
  final inner = Rect.fromLTRB(
    r.left + eps,
    r.top + eps,
    r.right - eps,
    r.bottom - eps,
  );
  if (inner.width <= 0 || inner.height <= 0) return false;

  double t0 = 0, t1 = 1;
  final dx = q.dx - p.dx, dy = q.dy - p.dy;

  for (int edge = 0; edge < 4; edge++) {
    final double pp, qq;
    switch (edge) {
      case 0:
        pp = -dx;
        qq = p.dx - inner.left;
      case 1:
        pp = dx;
        qq = inner.right - p.dx;
      case 2:
        pp = -dy;
        qq = p.dy - inner.top;
      default:
        pp = dy;
        qq = inner.bottom - p.dy;
    }
    if (pp == 0) {
      if (qq < 0) return false; // parallel to this edge and outside it
      continue;
    }
    final t = qq / pp;
    if (pp < 0) {
      if (t > t1) return false;
      if (t > t0) t0 = t;
    } else {
      if (t < t0) return false;
      if (t < t1) t1 = t;
    }
  }
  return t0 < t1;
}

/// True when any leg of [route] crosses a box. Exact, so "clear" means clear.
bool polylineHitsAny(List<Offset> route, List<Rect> obstacles) {
  if (obstacles.isEmpty) return false;
  for (int i = 0; i < route.length - 1; i++) {
    if (_segmentBlocked(route[i], route[i + 1], obstacles)) return true;
  }
  return false;
}

/// Minimal binary heap — Dart has no priority queue in the core library and
/// the routing search wants one.
class _MinHeap {
  final List<int> _items = [];
  final List<double> _priorities = [];

  bool get isEmpty => _items.isEmpty;

  void push(int item, double priority) {
    _items.add(item);
    _priorities.add(priority);
    int i = _items.length - 1;
    while (i > 0) {
      final parent = (i - 1) ~/ 2;
      if (_priorities[parent] <= _priorities[i]) break;
      _swap(i, parent);
      i = parent;
    }
  }

  int pop() {
    final top = _items.first;
    final lastItem = _items.removeLast();
    final lastPriority = _priorities.removeLast();
    if (_items.isNotEmpty) {
      _items[0] = lastItem;
      _priorities[0] = lastPriority;
      int i = 0;
      while (true) {
        final l = i * 2 + 1, r = i * 2 + 2;
        int smallest = i;
        if (l < _items.length && _priorities[l] < _priorities[smallest]) {
          smallest = l;
        }
        if (r < _items.length && _priorities[r] < _priorities[smallest]) {
          smallest = r;
        }
        if (smallest == i) break;
        _swap(i, smallest);
        i = smallest;
      }
    }
    return top;
  }

  void _swap(int i, int j) {
    final item = _items[i];
    _items[i] = _items[j];
    _items[j] = item;
    final priority = _priorities[i];
    _priorities[i] = _priorities[j];
    _priorities[j] = priority;
  }
}

/// Assigns each cable a lane offset so runs sharing the same corridor are
/// drawn a few pixels apart instead of on top of each other. Cables are
/// grouped by the rounded midpoint of their vertical leg; within a group they
/// fan out symmetrically around the ideal route.
Map<String, double> assignCableLanes(
  List<AvCable> cables,
  Map<String, AvNode> nodesById,
) {
  const laneStep = 20.0;
  final groups = <int, List<String>>{};
  for (final c in cables) {
    final from = nodesById[c.fromNodeId];
    final to = nodesById[c.toNodeId];
    if (from == null || to == null || c.waypoints.isNotEmpty) continue;
    final a = from.anchorOf(c.fromPortId);
    final b = to.anchorOf(c.toPortId);
    final key = (((a.dx + b.dx) / 2) / 40).round();
    groups.putIfAbsent(key, () => []).add(c.id);
  }

  final lanes = <String, double>{};
  for (final ids in groups.values) {
    // Stable order: whatever order the cables were created in.
    for (int i = 0; i < ids.length; i++) {
      lanes[ids[i]] = (i - (ids.length - 1) / 2) * laneStep;
    }
  }
  return lanes;
}

// ---------------------------------------------------------------------------
//  THE RESOLVED DIAGRAM
// ---------------------------------------------------------------------------

/// Everything the view and the reports need for one render pass.
class AvFlowModel {
  final List<AvNode> nodes;
  final List<AvCable> cables;
  final List<RackFrame> racks;
  final Map<String, RackSlot> rackSlots;

  /// Vent plates, blanks, shelves and drawers in those racks. Keyed into
  /// [rackSlots] by their own ids, alongside the devices.
  final List<RackItem> rackItems;

  final Size canvasSize;
  final String roomTitle;

  /// Config devices that exist but haven't been placed on the canvas yet —
  /// the palette lists these.
  final List<AvUnplacedDevice> unplaced;

  /// Where things are in the room, in the order the user arranged them.
  final List<RoomLocation> locations;

  /// Screen / shade control runs, which have two ends and no signal.
  final List<ScreenSwitch> screenSwitches;

  /// Floor plans with their callouts.
  final List<FloorPlan> floorPlans;

  /// What was moved, renamed or typed on the cabling drawing. The drawing
  /// itself is derived from [cables] and [locations] every time it is built,
  /// so only the edits travel — see cabling_schematic.dart.
  ///
  /// Nullable so this class can keep its const constructor: the overrides hold
  /// mutable maps and cannot be a const default. Read it through [cablingEdits].
  final CablingOverrides? cabling;

  /// The edits, or an empty set when a room has none.
  CablingOverrides get cablingEdits => cabling ?? CablingOverrides();

  const AvFlowModel({
    required this.nodes,
    required this.cables,
    required this.racks,
    required this.rackSlots,
    required this.canvasSize,
    required this.roomTitle,
    required this.unplaced,
    this.rackItems = const [],
    this.locations = const [],
    this.screenSwitches = const [],
    this.floorPlans = const [],
    this.cabling,
  });

  Map<String, AvNode> get nodesById => {for (final n in nodes) n.id: n};

  Map<String, RoomLocation> get locationsById => {
    for (final l in locations) l.id: l,
  };

  RoomLocation? locationById(String id) {
    for (final l in locations) {
      if (l.id == id) return l;
    }
    return null;
  }

  /// What a report prints in a location column for whatever is at [nodeId]:
  /// the location's display name, or a blank when nobody said where it is.
  ///
  /// Blank rather than "unknown" on purpose — a column of "unknown" reads as
  /// an error in the export, where an empty cell reads as a question nobody
  /// has answered yet, which is what it is.
  String locationNameOf(String nodeId) {
    final id = nodesById[nodeId]?.locationId ?? kNoLocationId;
    if (id.isEmpty) return '';
    return locationById(id)?.displayName ?? '';
  }

  /// The zone whatever is at [nodeId] sits in.
  RoomZone zoneOf(String nodeId) {
    final id = nodesById[nodeId]?.locationId ?? kNoLocationId;
    if (id.isEmpty) return RoomZone.unspecified;
    return locationById(id)?.zone ?? RoomZone.unspecified;
  }

  AvNode? nodeById(String id) {
    for (final n in nodes) {
      if (n.id == id) return n;
    }
    return null;
  }

  /// Signal types the legend can honestly speak for: those with at least one
  /// run actually drawn in the type's own color. A run the user recolored
  /// by hand is not evidence that "HDMI is blue" on this page.
  List<SignalType> get usedSignals {
    final used = <SignalType>{
      for (final c in cables)
        if (!c.hasCustomColor) c.signal,
    };
    return SignalType.values.where(used.contains).toList();
  }

  /// True when at least one run is drawn off-palette, so the legend can say
  /// so instead of quietly under-describing the page.
  bool get hasCustomCableColors => cables.any((c) => c.hasCustomColor);

  /// Cables that reference a node or port that no longer exists. The view
  /// drops these from the canvas; the edit panel reports them so a user can
  /// see why a run vanished after a device swap.
  static bool cableIsResolvable(AvCable c, Map<String, AvNode> byId) =>
      byId[c.fromNodeId]?.portById(c.fromPortId) != null &&
      byId[c.toNodeId]?.portById(c.toPortId) != null;
}

// ---------------------------------------------------------------------------
//  JACK NUMBERING
// ---------------------------------------------------------------------------

/// Where one jack label is already in use.
typedef JackUse = ({String nodeId, String nodeLabel, String portId});

/// Every jack label already spoken for in [nodes], keyed by the normalized
/// label, with the box each one is on.
///
/// Jack numbers are the room's addressing scheme: an installer at the wall
/// plate finds "111004" on the report and expects exactly one thing at the
/// other end of it. Two boxes numbered the same is not a cosmetic problem —
/// it is a patch that gets made to the wrong jack, found at commissioning.
///
/// Only jack fields and patch panels count. A device's HDMI 1 is not a jack
/// number, and every switcher in the room having one is not a clash.
Map<String, List<JackUse>> jackLabelIndex(Iterable<AvNode> nodes) {
  final index = <String, List<JackUse>>{};
  for (final node in nodes) {
    if (!node.isJackField) continue;
    for (final port in node.ports) {
      final key = normalizeJackLabel(port.label);
      if (key.isEmpty) continue;
      index
          .putIfAbsent(key, () => [])
          .add((nodeId: node.id, nodeLabel: node.label, portId: port.id));
    }
  }
  return index;
}

/// The form two jack labels are compared in.
///
/// Case and separators are dropped because "AV-01", "av 01" and "AV01" are one
/// jack written three ways, and a duplicate check that misses those is a check
/// nobody can rely on. Leading zeros are KEPT: 01 and 1 are genuinely different
/// labels in a scheme that pads, and silently merging them would refuse a
/// legitimate number.
String normalizeJackLabel(String label) =>
    label.trim().toLowerCase().replaceAll(RegExp(r'[\s\-_./]'), '');

/// The labels in [candidates] that are already used somewhere in [nodes],
/// ignoring anything on [exceptNodeId] — which is what an EDIT of an existing
/// box needs, since its own current numbers must not read as clashes with
/// themselves.
///
/// Also catches duplicates WITHIN [candidates]: a badly chosen prefix and
/// start number can collide a new box with itself before it ever reaches the
/// canvas.
List<({String label, String usedBy})> duplicateJackLabels(
  Iterable<String> candidates,
  Iterable<AvNode> nodes, {
  String exceptNodeId = '',
}) {
  final index = jackLabelIndex(nodes);
  final clashes = <({String label, String usedBy})>[];
  final seen = <String, String>{};

  for (final label in candidates) {
    final key = normalizeJackLabel(label);
    if (key.isEmpty) continue;

    if (seen.containsKey(key)) {
      clashes.add((label: label, usedBy: 'twice in this box'));
      continue;
    }
    seen[key] = label;

    final uses = (index[key] ?? const <JackUse>[])
        .where((u) => u.nodeId != exceptNodeId)
        .toList();
    if (uses.isNotEmpty) {
      clashes.add((
        label: label,
        usedBy: uses.map((u) => u.nodeLabel).toSet().join(', '),
      ));
    }
  }
  return clashes;
}

/// The first number at or after [start] that gives [count] consecutive jack
/// labels none of which clash, or null when there isn't one within a sane
/// search.
///
/// This is what makes the duplicate check usable rather than merely correct:
/// being told "111001 is taken" and left to guess is worse than being offered
/// the next free block outright.
int? nextFreeJackStart({
  required String prefix,
  required int start,
  required int count,
  required int width,
  required Iterable<AvNode> nodes,
  String exceptNodeId = '',
}) {
  final index = jackLabelIndex(nodes);
  bool free(int first) {
    for (int i = 0; i < count; i++) {
      final label = '$prefix${'${first + i}'.padLeft(width, '0')}';
      final uses = (index[normalizeJackLabel(label)] ?? const <JackUse>[])
          .where((u) => u.nodeId != exceptNodeId);
      if (uses.isNotEmpty) return false;
    }
    return true;
  }

  // Far enough to step over any plausible existing numbering, and bounded so a
  // pathological prefix can't spin the UI.
  for (int first = start; first < start + 2000; first++) {
    if (free(first)) return first;
  }
  return null;
}

/// A config device that has ports available but isn't on the canvas yet.
class AvUnplacedDevice {
  final String key; // config section key
  final String label;
  final String model;

  /// True when this device was taken OFF the canvas by hand. It still belongs
  /// to the room, so the palette keeps listing it — marked, so it is obvious
  /// why the automatic seed leaves it alone — rather than hiding it and
  /// leaving no way back short of editing the sidecar.
  final bool dismissed;

  const AvUnplacedDevice({
    required this.key,
    required this.label,
    required this.model,
    this.dismissed = false,
  });
}

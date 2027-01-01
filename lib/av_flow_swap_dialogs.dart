import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'av_device_library.dart';
import 'control_prefill.dart' show moveControlBlockToFamily;
import 'av_flow_model.dart';
import 'model_swap.dart';
import 'responsive.dart';

/// ============================================================================
///  CHANGING YOUR MIND ABOUT A BOX OR A LEAD
/// ============================================================================
///  Two pickers, and the same complaint behind both: everything on this page
///  could be created and deleted and nothing could be CHANGED.
///
///  A run drawn to input 3 that turns out to be on input 4 had to be deleted
///  and drawn again, which loses its cable id, its label and its length — the
///  three things somebody had actually done work on. And a box put down as the
///  wrong model had to be deleted and replaced, which loses every cable on it.
///  Both are the same edit: keep the thing, move what it points at.
/// ============================================================================

/// One end of a cable, as the node and connector it lands on.
typedef CableEnd = ({String nodeId, String portId});

/// Picks a new connector for one end of a drawn run: the device first, from
/// a list you can type into, then one of its connectors.
///
/// Only connectors that would actually make a cable are offered, judged by
/// [checkPortMatch] against the end that is NOT moving — so an output end is
/// offered outputs, and a DMP EXP lead is offered nothing but other DMP EXP
/// sockets. Devices with none of those are left out of the device list.
///
/// [signalMismatch] entries are still listed. Real rooms are full of adapters,
/// and the canvas asks about those rather than refusing them; this marks them
/// instead, so the choice is informed rather than blocked.
Future<CableEnd?> pickCableEnd(
  BuildContext context,
  AppStateProvider provider, {
  /// True when the OUTPUT end is being moved — the end the signal leaves by.
  required bool movingSource,

  /// The end staying where it is.
  required AvNode fixedNode,
  required AvPort fixedPort,
  required CableEnd current,
}) {
  // Every connector this end could legally move to, by device, with the
  // mismatch flag so the list can say which ones need an adapter.
  final byNode = <String, List<({AvPort port, bool mismatch})>>{};
  final nodes = <AvNode>[];
  for (final node in provider.avNodes) {
    final ports = <({AvPort port, bool mismatch})>[];
    for (final port in node.ports) {
      final match = movingSource
          ? checkPortMatch(node, port, fixedNode, fixedPort)
          : checkPortMatch(fixedNode, fixedPort, node, port);
      if (match == PortMatch.invalid) continue;
      ports.add((port: port, mismatch: match == PortMatch.signalMismatch));
    }
    if (ports.isEmpty) continue;
    byNode[node.id] = ports;
    nodes.add(node);
  }
  nodes.sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));

  CableEnd? selected = current;
  var nodeId = byNode.containsKey(current.nodeId)
      ? current.nodeId
      : nodes.firstOrNull?.id;
  String title(AvNode n) =>
      n.model.isEmpty ? n.label : '${n.label} (${n.model})';

  return showDialog<CableEnd>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final theme = Theme.of(ctx);
        final node = nodes.where((n) => n.id == nodeId).firstOrNull;
        final options = node == null
            ? const <({AvPort port, bool mismatch})>[]
            : byNode[node.id]!;

        return AlertDialog(
          title: Text(movingSource
              ? 'Move the output end'
              : 'Move the input end'),
          content: SizedBox(
            width: 560,
            height: math.min(520, MediaQuery.of(ctx).size.height - 200),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'The other end stays on ${fixedNode.label} · '
                  '${fixedPort.label}.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                if (nodes.isEmpty)
                  Expanded(
                    child: Center(
                      child: Text(
                        'No connector on the canvas can take this end. '
                        'A cable runs from an output to an input, and an '
                        'expansion bus only meets its own kind.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  )
                else ...[
                  // Type to narrow the list, or open it and pick.
                  DropdownMenu<String>(
                    key: const ValueKey('cable_end_device'),
                    initialSelection: nodeId,
                    width: 528,
                    menuHeight: 320,
                    enableFilter: true,
                    requestFocusOnTap: true,
                    label: const Text('Device'),
                    leadingIcon: const Icon(Icons.search, size: 20),
                    dropdownMenuEntries: [
                      for (final n in nodes)
                        DropdownMenuEntry(
                          value: n.id,
                          label: title(n),
                        ),
                    ],
                    onSelected: (id) {
                      if (id == null) return;
                      setLocal(() => nodeId = id);
                    },
                  ),
                  const SizedBox(height: 10),
                  Text(
                    movingSource ? 'Output' : 'Input',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: ListView.builder(
                      itemCount: options.length,
                      itemBuilder: (ctx, i) {
                        final o = options[i];
                        final isCurrent = node!.id == selected?.nodeId &&
                            o.port.id == selected?.portId;
                        return ListTile(
                          key: ValueKey('cable_end_${node.id}_${o.port.id}'),
                          dense: true,
                          selected: isCurrent,
                          leading: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: provider.avSignalColor(o.port.signal),
                              shape: BoxShape.circle,
                            ),
                          ),
                          title: Text(
                            o.port.label,
                            style: const TextStyle(fontSize: 13),
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            [
                              kSignalLabels[o.port.signal] ??
                                  o.port.signal.name,
                              if (o.mismatch) 'needs an adapter',
                            ].join(' · '),
                            style: TextStyle(
                              fontSize: 11,
                              color: o.mismatch
                                  ? theme.colorScheme.error
                                  : null,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => setLocal(() => selected =
                              (nodeId: node.id, portId: o.port.id)),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              key: const ValueKey('cable_end_apply'),
              onPressed: selected == null
                  ? null
                  : () => Navigator.of(ctx).pop(selected),
              child: const Text('Move it here'),
            ),
          ],
        );
      },
    ),
  );
}

/// Picks a catalog model, by search.
///
/// A dropdown of a thousand Extron models is unusable and the names are
/// exactly the sort people mistype, so this matches the way the rest of the
/// app does: spaces, dashes and case ignored on both sides, so "dtpcross108"
/// finds "DTP CrossPoint 108".
///
/// Retired entries are left out. Choosing a model is specifying what to build,
/// and the Catalog tab is where a discontinued part stays visible.
Future<AvDeviceTemplate?> pickCatalogModel(
  BuildContext context,
  AppStateProvider provider, {
  required String title,
  required String actionLabel,
  String? currentModel,
  String? note,

  /// The slice of the catalog to offer. Defaults to everything active — the
  /// canvas can put any entry under a box. The estimate narrows it to the
  /// boxes, because a quote line for a switcher is not going to become a
  /// spool of Cat6.
  List<AvDeviceTemplate>? only,
}) {
  final searchController = TextEditingController();
  AvDeviceTemplate? selected;
  final entries = only ?? provider.avDeviceLibrary.active;

  return showDialog<AvDeviceTemplate>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) {
        final matches = searchCatalog(entries, searchController.text);
        final theme = Theme.of(ctx);
        return AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 560,
            height: math.min(560, MediaQuery.of(ctx).size.height - 200),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (currentModel != null && currentModel.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('Currently $currentModel',
                        style: theme.textTheme.bodySmall),
                  ),
                TextField(
                  key: const ValueKey('catalog_swap_search'),
                  controller: searchController,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Search the catalog',
                    hintText: 'model, part number or maker',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    helperText: 'Spaces and dashes are ignored, so '
                        '"dtpcross108" finds "DTP CrossPoint 108".',
                    suffixIcon: ClearFieldButton(
                      controller: searchController,
                      onCleared: () => setLocal(() {}),
                    ),
                  ),
                  onChanged: (_) => setLocal(() {}),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: matches.isEmpty
                      ? Center(
                          child: Text(
                            searchController.text.trim().isEmpty
                                ? 'The catalog is empty.'
                                : 'No model matches. Add it on the Catalog '
                                    'tab first.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall,
                          ),
                        )
                      : ListView.builder(
                          itemCount: matches.length,
                          itemBuilder: (ctx, i) {
                            final t = matches[i];
                            return ListTile(
                              key: ValueKey('catalog_swap_${t.model}'),
                              dense: true,
                              selected: t.model == selected?.model,
                              title: Text(
                                t.model,
                                style: const TextStyle(fontSize: 13),
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                [
                                  if (t.manufacturer.isNotEmpty)
                                    t.manufacturer,
                                  if (t.partNumber.isNotEmpty) t.partNumber,
                                  '${t.inputCount} in / ${t.outputCount} out',
                                  if (t.rackUnits > 0) '${t.rackUnits}U',
                                ].join(' · '),
                                style: const TextStyle(fontSize: 11),
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => setLocal(() => selected = t),
                            );
                          },
                        ),
                ),
                if (note != null) ...[
                  const SizedBox(height: 6),
                  Text(note, style: theme.textTheme.bodySmall),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              key: const ValueKey('catalog_swap_apply'),
              onPressed: selected == null
                  ? null
                  : () => Navigator.of(ctx).pop(selected),
              child: Text(actionLabel),
            ),
          ],
        );
      },
    ),
  );
}


/// Points the control blocks named by [deviceKeys] at [model].
///
/// The other half of [applyModelSwap]: the drawing knows what the box IS, the
/// config knows how the room talks to it, and a swap that moved one without
/// the other left a room commissioning the wrong device off a drawing of the
/// right one.
///
/// Three cases, in the order they matter:
///
///   * NO MODULE CLAIMS THE NEW MODEL — the model goes on the block and the
///     module comes OFF it. A block naming the old box's driver under the new
///     box's name reads as configured and commissions the room as the wrong
///     device; an empty module reads as the open question it is, and the
///     Devices tab shows it in red until somebody answers it.
///   * [applyDefaults] — the new module's DEVICE_INFO defaults, for a device
///     being specified fresh.
///   * otherwise the room keeps what it has set. An IP address, a port and a
///     control ID are facts about this install, and the box in front of them
///     changing is not a reason to throw them away.
///
/// The block's name follows last, so a name the new module supplied on the way
/// past wins over the rename — see [AppStateProvider.renameDeviceForModel].
void applyControlSwap(
  AppStateProvider provider,
  Iterable<String> deviceKeys,
  String model, {
  bool applyDefaults = false,

  /// A name to give every block outright; '' keeps the model-part rename.
  String name = '',
}) {
  final module = provider.moduleForModel(model);
  // HIGHEST NUMBER FIRST. A block that changes family is removed from the one
  // it left, and that family is renumbered behind it — so walking a list of
  // ['DSPDEVICE_1', 'DSPDEVICE_2'] upwards would move the first, slide the
  // second down onto _1, and then look for a _2 that is no longer there.
  // Descending, nothing a later step needs has moved yet.
  final keys = deviceKeys.toList()
    ..sort((a, b) => _sectionIndex(b).compareTo(_sectionIndex(a)));

  for (final key in keys) {
    final block = provider.roomConfig[key];
    if (block is! Map) continue;
    // The block's OWN record of what it is, read before the setter below
    // rewrites it — that is the name to look for in the device's name, and it
    // is not always the model the drawing or the estimate grouped on.
    final was = block['model']?.toString().trim() ?? '';

    // THE FAMILY CAN CHANGE UNDER A SWAP. Trading a DSP for a switcher is a
    // question somebody asks with this button, and rewriting the model in
    // place would leave a switcher sitting in DSPDEVICE_1 — the wrong fields
    // on the Devices tab, the wrong count in the Setup Wizard, and a room
    // reporting a DSP it does not have. Moving it is a new block in the right
    // family, so it does its own naming and its own module and there is
    // nothing left here to rewrite.
    final moved = moveControlBlockToFamily(
      provider,
      key,
      model,
      applyDefaults: applyDefaults,
    );
    if (moved.isNotEmpty) {
      if (name.trim().isNotEmpty) {
        provider.updateDeviceValue(moved, 'name', name.trim());
      }
      continue;
    }

    if (module.isEmpty) {
      provider.setModelWithoutModule(key, model);
    } else if (applyDefaults) {
      provider.applyModuleDefaults(key, model);
    } else {
      provider.keepSettingsSwitchModule(key, model);
    }
    if (name.trim().isNotEmpty) {
      provider.updateDeviceValue(key, 'name', name.trim());
    } else {
      provider.renameDeviceForModel(key, was, model);
    }
  }
}

/// The number on the end of a section key ('DSPDEVICE_2' -> 2), or 0 when
/// there isn't one — which sorts a key with no index first and costs nothing,
/// since a key with no index names no family either.
int _sectionIndex(String sectionKey) {
  final match = RegExp(r'(\d+)$').firstMatch(sectionKey);
  return match == null ? 0 : (int.tryParse(match.group(1)!) ?? 0);
}

/// ============================================================================
///  PUTTING A DIFFERENT PRODUCT UNDER A BOX
/// ============================================================================

/// What a swap did to the runs already drawn on the box.
typedef ModelSwapResult = ({int carried, int dropped});

/// Replaces the model under [node] with [template], in one go.
///
/// The box keeps its position, its rack slot and its place in the config —
/// everything that is a fact about THIS ROOM. What comes off the catalog entry
/// is what the product is: its connectors, its rack height, its power draw and
/// its heat.
///
/// Its NAME is kept too, except for the part of it that was the old model's
/// name: see [AppStateProvider.renamedForModel].
///
/// Cables already drawn are moved onto the new box's counterpart connectors by
/// [remapPorts]; a run whose connector has no counterpart is removed, because
/// leaving it pointing at a socket that no longer exists is a run the canvas
/// silently stops drawing. The count of both comes back so the caller can say
/// what happened rather than making somebody notice.
///
/// The node editor on the Signal Flow tab does the same thing the long way
/// round — it has to defer, because the connectors can be hand-edited in the
/// same dialog before Save. Anywhere the swap is the whole edit, this is it.
ModelSwapResult applyModelSwap(
  AppStateProvider provider,
  AvNode node,
  AvDeviceTemplate template, {

  /// False for the second and later boxes of a multi-unit swap, so the whole
  /// swap is one press of Undo rather than one per box.
  bool recordUndo = true,

  /// A name to give the box outright; '' keeps the model-part rename.
  String label = '',
}) {
  // The arithmetic is in model_swap.dart, shared with the project's
  // swap-across-every-room. This half is only the writing: through the
  // provider, so the room on screen gets its undo entry and its repaint.
  final plan = planModelSwap(
    node: node,
    cables: provider.avCables,
    template: template,
    config: provider.roomConfig,
    label: label,
  );

  provider.updateAvNode(plan.node, recordUndo: recordUndo);

  final byId = {for (final c in provider.avCables) c.id: c};
  for (final entry in plan.moved.entries) {
    if (!byId.containsKey(entry.key)) continue;
    provider.updateAvCable(entry.value, recordUndo: false);
  }
  for (final id in plan.dropped) {
    provider.removeAvCable(id);
  }

  return (carried: plan.carried, dropped: plan.dropped.length);
}

/// Puts [model] on the drawn box for config device [deviceKey], if there is
/// one — the Devices tab's half of a model change.
///
/// The estimate counts the BOXES ON THE DIAGRAM, so a model picked on the
/// Devices tab that stopped at the config block left the room saying two
/// things at once: the control side commissioning a PT-MZ682BU8 while the
/// drawing, the rack elevation and the quote all still described the L630U it
/// replaced. Whichever tab the change is made on, the room has to move
/// together.
///
/// Two depths, because the two catalogs are not the same catalog:
///
///   * the AV catalog HAS this model — the full swap, with connectors, rack
///     height, power, heat, and the runs already drawn carried across;
///   * it does not — the model and the name are still corrected, and the
///     connectors are left exactly as they are. A driver's model list is much
///     longer than the AV catalog, and throwing away a box's ports because
///     nobody has entered its connectors yet would be a poor trade.
///
/// Returns null when no box on the diagram belongs to that device.
({bool full, int carried, int dropped, String label})? syncDrawnDeviceToModel(
  AppStateProvider provider,
  String deviceKey,
  String model,
) {
  final node = provider.avNodeById(deviceKey);
  if (node == null) return null;
  if (node.model.trim().toLowerCase() == model.trim().toLowerCase()) {
    return (full: false, carried: 0, dropped: 0, label: node.label);
  }

  final template = provider.avDeviceLibrary.templateForModel(model);
  if (template != null) {
    final result = applyModelSwap(provider, node, template);
    return (
      full: true,
      carried: result.carried,
      dropped: result.dropped,
      label: provider.avNodeById(deviceKey)?.label ?? node.label,
    );
  }

  final label = AppStateProvider.renamedForModel(node.label, node.model, model);
  provider.updateAvNode(node.copyWith(model: model, label: label));
  return (full: false, carried: 0, dropped: 0, label: label);
}

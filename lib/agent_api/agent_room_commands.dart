part of 'agent_commands.dart';

// Making rooms: room types, a new room, the drawing's devices and cables,
// and the estimate settings the Cost tab sets.

RoomPreset _presetOf(AppStateProvider p, String name) {
  final want = name.trim().toLowerCase();
  final presets = p.availableRoomPresets();
  for (final r in presets) {
    if (r.name.trim().toLowerCase() == want) return r;
  }
  for (final r in presets) {
    if (r.sourceName.trim().toLowerCase() == want) return r;
  }
  throw AgentApiError('No room type "$name". room.presets lists them.',
      status: 404);
}

RoomMode _modeOf(String? raw) => switch ((raw ?? '').trim().toLowerCase()) {
      '' || 'programmed' || 'full' => RoomMode.full,
      'estimate' => RoomMode.estimate,
      _ => throw const AgentApiError(
          '"mode" must be "programmed" or "estimate".'),
    };

String _modeName(RoomMode m) => m == RoomMode.full ? 'programmed' : 'estimate';

AvNode _nodeOf(AppStateProvider p, String id) {
  _needRoom(p);
  final n = p.avNodeById(id);
  if (n == null) {
    throw AgentApiError('The drawing has no device "$id". room.devices '
        'lists them.', status: 404);
  }
  return n;
}

AvPort _portOf(AvNode n, String id) {
  for (final port in n.ports) {
    if (port.id == id) return port;
  }
  throw AgentApiError('${n.label} has no port "$id". room.devices with '
      '"ports": true lists them.', status: 404);
}

/// A location by id or name; '' for none.
String _locationIdOf(AppStateProvider p, String idOrName) {
  final want = idOrName.trim().toLowerCase();
  if (want.isEmpty) return '';
  for (final l in p.avLocations) {
    if (l.id.toLowerCase() == want || l.name.toLowerCase() == want) {
      return l.id;
    }
  }
  throw AgentApiError('No location "$idOrName" in this room. room.devices '
      'lists them under "locations".', status: 404);
}

Map<String, dynamic> _nodeJson(AppStateProvider p, AvNode n,
    {bool ports = false}) {
  final location = n.locationId.isEmpty
      ? null
      : p.avLocations.where((l) => l.id == n.locationId).firstOrNull;
  return {
    'id': n.id,
    'label': n.label,
    if (n.model.isNotEmpty) 'model': n.model,
    if (location != null) 'location': location.name,
    if (n.fromConfig) 'fromConfig': true,
    if (n.note.isNotEmpty) 'note': n.note,
    if (n.excludeFromCost) 'notOnEstimate': true,
    if (ports)
      'ports': [
        for (final port in n.ports)
          {
            'id': port.id,
            'label': port.label,
            'signal': port.signal.name,
            'direction': port.direction.name,
          },
      ],
  };
}

Map<String, dynamic> _cableJson(AvCable c) => {
      'id': c.id,
      'label': c.label,
      'from': c.fromNodeId,
      'fromPort': c.fromPortId,
      'to': c.toNodeId,
      'toPort': c.toPortId,
      'signal': c.signal.name,
    };

CostFee _feeOf(AppStateProvider p, String id) {
  _needRoom(p);
  for (final f in p.avCost.fees) {
    if (f.id == id) return f;
  }
  throw AgentApiError('No fee "$id". estimate.get lists them under "fees".',
      status: 404);
}

final List<AgentCommand> _roomBuildCommands = [
  AgentCommand(
    name: 'room.presets',
    summary: 'The room types a new room can start from, with what each '
        'brings.',
    run: (p, a) async => [
      for (final r in p.availableRoomPresets())
        {
          'name': r.name,
          if (r.description.isNotEmpty) 'description': r.description,
          if (r.sourceName.isNotEmpty) 'sourceName': r.sourceName,
          'builtIn': r.builtIn,
          'devices': r.deviceCount,
          'jacks': r.jackCount,
          'runs': r.cables.length,
        },
    ],
  ),
  AgentCommand(
    name: 'room.new',
    summary: 'Makes a new room as New Room does: the template, then a room '
        'type if given, with its drawing and control blocks. Saved and put '
        'on the open project when asked.',
    writes: true,
    params: const [
      AgentParam('preset', 'string',
          'A room type from room.presets. Default: start empty.'),
      AgentParam('mode', 'string',
          'programmed (default) or estimate (priced only, not programmed).'),
      AgentParam('building', 'string', 'Building code, such as BSS.'),
      AgentParam('room', 'string', 'Room number, such as 110.'),
      AgentParam('path', 'string',
          'Save it to this new config .json. Refused if a file is there.'),
      AgentParam('folder', 'string',
          'Or save it in its own folder under this one, named the way the '
          'app names rooms.'),
      AgentParam('addToProject', 'boolean',
          'Put it on the open project. Needs path or folder.'),
      AgentParam('label', 'string', 'Its name on the project.'),
      AgentParam('discardUnsaved', 'boolean',
          'Start even though the open room has unsaved changes.'),
    ],
    run: (p, a) async {
      final mode = _modeOf(a.optString('mode'));
      final presetName = a.optString('preset')?.trim() ?? '';
      final preset = presetName.isEmpty ? null : _presetOf(p, presetName);
      final file = a.optString('path')?.trim() ?? '';
      final folder = a.optString('folder')?.trim() ?? '';
      final add = a.flag('addToProject');
      if (file.isNotEmpty && folder.isNotEmpty) {
        throw const AgentApiError('Give "path" or "folder", not both.');
      }
      if (add) {
        _needProject(p);
        if (file.isEmpty && folder.isEmpty) {
          throw const AgentApiError('A project points at files: give "path" '
              'or "folder" to put the room on it.');
        }
      }
      if (file.isNotEmpty && File(file).existsSync()) {
        throw AgentApiError('There is already a file at $file.', status: 409);
      }
      _guardUnsaved(p, a, room: true);
      final built = await buildNewRoom(
        p,
        mode: mode,
        preset: preset,
        building: a.optString('building') ?? '',
        room: a.optString('room') ?? '',
      );
      if (built == null) {
        throw AgentApiError('No room template at '
            '${p.effectiveTemplateFilePath}. Ask the person to set a Template '
            'file in App Config.', status: 404);
      }
      p.refreshConfigViews();
      final out = <String, dynamic>{
        'mode': _modeName(mode),
        if (preset != null) 'preset': preset.name,
        if (built.preset case final s?)
          'drawn': {
            'devices': s.devices,
            'jacks': s.jacks,
            'runs': s.cables,
            'racks': s.racks,
            'locations': s.locations,
          },
        if (built.control case final c?)
          'control': {
            'blocks': c.blocks,
            'settings': c.settings,
            'withoutModule': c.withoutModule,
          },
      };
      if (file.isEmpty && folder.isEmpty) {
        return {...out, 'status': _statusOf(p)};
      }
      final target = file.isNotEmpty
          ? (file.toLowerCase().endsWith('.json') ? file : '$file.json')
          : roomConfigPathIn(folder, p.defaultRoomFolderName);
      if (File(target).existsSync()) {
        throw AgentApiError('The room was made but not saved: there is '
            'already a file at $target. Call room.save with a new "path".',
            status: 409);
      }
      if (!await p.saveRoomConfigTo(target)) {
        throw AgentApiError('The room was made but not saved: '
            '${p.lastRoomSaveError.isNotEmpty ? p.lastRoomSaveError : 'see '
                'the log'}.');
      }
      out['saved'] = p.currentConfigPath;
      if (add) {
        final error =
            p.addRoomToProject(target, label: a.optString('label') ?? '');
        if (error.isNotEmpty) {
          throw AgentApiError('The room was saved to $target but is not on '
              'the project: $error');
        }
        out['projectRoomId'] = p.project.rooms.last.id;
      }
      return {...out, 'status': _statusOf(p)};
    },
  ),
  AgentCommand(
    name: 'room.setIdentity',
    summary: 'Sets the building and room number, and the full room name '
        'made from them, as the Wizard does.',
    writes: true,
    params: const [
      AgentParam('building', 'string', 'Building code.'),
      AgentParam('room', 'string', 'Room number.'),
    ],
    run: (p, a) async {
      _section(p, 'SYSTEM_SETUP');
      final building = a.optString('building') ?? '';
      final room = a.optString('room') ?? '';
      if (building.trim().isEmpty && room.trim().isEmpty) {
        throw const AgentApiError('Give "building", "room" or both.');
      }
      p.setRoomIdentity(building: building, room: room);
      p.refreshConfigViews();
      final s = _section(p, 'SYSTEM_SETUP');
      return {
        'building': s['gve_bldg'],
        'room': s['gve_room'],
        'name': s['gui_full_room_name'],
      };
    },
  ),
  AgentCommand(
    name: 'room.setMode',
    summary: 'Turns an estimate-only room into a programmed one (building '
        'control blocks for what is drawn), or back.',
    writes: true,
    params: const [
      AgentParam('mode', 'string', 'programmed or estimate.', required: true),
    ],
    run: (p, a) async {
      _needRoom(p);
      final mode = _modeOf(a.string('mode'));
      var blocks = 0;
      var withoutModule = 0;
      if (mode == RoomMode.full && p.isEstimateRoom) {
        final plan = planControlSide(p);
        if (plan.creatable.isNotEmpty) {
          final r = applyControlSide(p, plan);
          blocks = r.created;
          withoutModule = r.withoutModule;
        }
      }
      p.setRoomMode(mode);
      p.refreshConfigViews();
      return {
        'mode': _modeName(p.roomMode),
        'blocks': blocks,
        'withoutModule': withoutModule,
      };
    },
  ),
  AgentCommand(
    name: 'room.devices',
    summary: 'The devices drawn on the AV Flow, and the room\'s locations.',
    params: const [
      AgentParam('ports', 'boolean', 'Include each device\'s ports.'),
      AgentParam('id', 'string', 'Just this device, with its ports.'),
    ],
    run: (p, a) async {
      _needRoom(p);
      final id = a.optString('id') ?? '';
      if (id.isNotEmpty) return _nodeJson(p, _nodeOf(p, id), ports: true);
      final ports = a.flag('ports');
      return {
        'devices': [
          for (final n in p.avNodes) _nodeJson(p, n, ports: ports),
        ],
        'locations': [
          for (final l in p.avLocations) {'id': l.id, 'name': l.name},
        ],
      };
    },
  ),
  AgentCommand(
    name: 'room.addDevices',
    summary: 'Draws catalog devices on the AV Flow, as the device picker '
        'does: priced on the estimate, with control blocks for the ones a '
        'device family claims.',
    writes: true,
    params: const [
      AgentParam('devices', 'object',
          'A list: [{"model": ..., "qty"?: 1, "label"?: ...}]. Or give '
          '"model", "qty" and "label" for one.'),
      AgentParam('model', 'string', 'A catalog model (catalog.search).'),
      AgentParam('qty', 'integer', 'How many (default 1).'),
      AgentParam('label', 'string', 'The box\'s name (default the model).'),
    ],
    run: (p, a) async {
      _needRoom(p);
      final raw = a.raw['devices'];
      final list = raw is List
          ? raw
          : [
              {
                'model': a.optString('model'),
                'qty': a.raw['qty'],
                'label': a.optString('label'),
              },
            ];
      final picks = <CatalogPick>[];
      for (final d in list) {
        if (d is! Map) {
          throw const AgentApiError('Each device must be a JSON object.');
        }
        final one = AgentArgs(Map<String, dynamic>.from(d));
        final model = one.string('model');
        final t = p.avDeviceLibrary.templateForModel(model);
        if (t == null) {
          throw AgentApiError('"$model" is not in the catalog. Use '
              'catalog.search, or estimate.addLine for a part typed by hand.');
        }
        final qty = one.has('qty') ? one.integer('qty') : 1;
        if (qty < 1 || qty > 100) {
          throw const AgentApiError('"qty" must be 1 to 100.');
        }
        picks.add((template: t, qty: qty, label: one.optString('label') ?? ''));
      }
      if (picks.isEmpty) throw const AgentApiError('Give at least one device.');
      // Read back off the drawing: a box given a control block takes its
      // section's id.
      final before = {for (final n in p.avNodes) n.id};
      final r = placeCatalogDevices(p, picks, belowExisting: true);
      p.refreshConfigViews();
      return {
        'placed': [
          for (final n in p.avNodes)
            if (!before.contains(n.id)) _nodeJson(p, n),
        ],
        'blocks': r.blocks,
        'withoutModule': r.withoutModule,
      };
    },
  ),
  AgentCommand(
    name: 'room.updateDevice',
    summary: 'Renames a drawn device, moves it to a location, or changes its '
        'note.',
    writes: true,
    params: const [
      AgentParam('id', 'string', 'The device id (room.devices).',
          required: true),
      AgentParam('label', 'string', 'Its new name.'),
      AgentParam('location', 'string', 'Location id or name; "" for none.'),
      AgentParam('note', 'string', ''),
    ],
    run: (p, a) async {
      final n = _nodeOf(p, a.string('id'));
      final label = a.optString('label');
      if (label != null && label.trim().isEmpty) {
        throw const AgentApiError('"label" can\'t be blank.');
      }
      final location = a.optString('location');
      final where = location == null ? null : _locationIdOf(p, location);
      if (label != null) p.renameAvDevice(n.id, label);
      if (where != null) p.setAvNodeLocation(n.id, where);
      if (a.optString('note') case final note?) {
        final now = _nodeOf(p, n.id);
        if (now.note != note) p.updateAvNode(now.copyWith(note: note));
      }
      return _nodeJson(p, _nodeOf(p, n.id));
    },
  ),
  AgentCommand(
    name: 'room.removeDevice',
    summary: 'Takes a device off the drawing, with its cables. A device '
        'from the config keeps its config section (use room.setDeviceCount).',
    writes: true,
    params: const [
      AgentParam('id', 'string', 'The device id.', required: true),
      AgentParam('keepOnEstimate', 'boolean',
          'Leave it priced as a typed line, as deleting it on the drawing '
          'does. Default false: off the estimate too.'),
    ],
    run: (p, a) async {
      final n = _nodeOf(p, a.string('id'));
      if (a.flag('keepOnEstimate')) {
        final kept = p.removeAvNodeKeepCost(n.id);
        return {'removed': n.id, if (kept != null) 'line': kept.toJson()};
      }
      p.removeAvNode(n.id);
      return {'removed': n.id};
    },
  ),
  AgentCommand(
    name: 'room.cables',
    summary: 'The cables drawn on the AV Flow.',
    run: (p, a) async {
      _needRoom(p);
      return [for (final c in p.avCables) _cableJson(c)];
    },
  ),
  AgentCommand(
    name: 'room.addCable',
    summary: 'Draws a cable between two ports on the AV Flow.',
    writes: true,
    params: const [
      AgentParam('from', 'string', 'Device id the signal leaves.',
          required: true),
      AgentParam('fromPort', 'string', 'Its port id (room.devices).',
          required: true),
      AgentParam('to', 'string', 'Device id the signal arrives at.',
          required: true),
      AgentParam('toPort', 'string', 'Its port id.', required: true),
      AgentParam('signal', 'string',
          'Signal type, such as hdmi. Default: the from port\'s.'),
      AgentParam('label', 'string', 'Cable number (default its id).'),
    ],
    run: (p, a) async {
      final from = _nodeOf(p, a.string('from'));
      final to = _nodeOf(p, a.string('to'));
      final fromPort = _portOf(from, a.string('fromPort'));
      final toPort = _portOf(to, a.string('toPort'));
      final signal = a.has('signal')
          ? signalFromName(a.string('signal'))
          : fromPort.signal;
      final c = p.addAvCable(
        fromNodeId: from.id,
        fromPortId: fromPort.id,
        toNodeId: to.id,
        toPortId: toPort.id,
        signal: signal,
        label: a.optString('label') ?? '',
      );
      if (c == null) {
        throw const AgentApiError('That cable is already drawn.',
            status: 409);
      }
      return _cableJson(c);
    },
  ),
  AgentCommand(
    name: 'room.removeCable',
    summary: 'Takes a cable off the AV Flow.',
    writes: true,
    params: const [
      AgentParam('id', 'string', 'The cable id (room.cables).',
          required: true),
    ],
    run: (p, a) async {
      _needRoom(p);
      final id = a.string('id');
      if (!p.avCables.any((c) => c.id == id)) {
        throw AgentApiError('No cable "$id".', status: 404);
      }
      p.removeAvCable(id);
      return {'removed': id};
    },
  ),
  AgentCommand(
    name: 'room.drawFromConfig',
    summary: 'Draws the config\'s devices on the AV Flow and the cabling the '
        'config states, as the AV Flow tab does. Run it after changing '
        'device counts or models so the estimate counts them.',
    writes: true,
    params: const [
      AgentParam('all', 'boolean',
          'Also put back devices taken off the drawing by hand, as "Place '
          'all from config" does.'),
    ],
    run: (p, a) async {
      _needRoom(p);
      if (p.isEstimateRoom) {
        throw const AgentApiError('An estimate-only room has nothing in its '
            'config to draw. Use room.addDevices.', status: 409);
      }
      if (a.flag('all')) p.clearAvDismissedDevices();
      final placed = seedAvFlowFromConfig(p, skipDismissed: !a.flag('all'));
      final routed = autoDrawRoutingFromConfig(p);
      return {
        'placed': placed + routed.nodesAdded,
        'cables': routed.cablesDrawn,
        'unresolved': routed.unresolved,
      };
    },
  ),

  // The estimate's settings.
  AgentCommand(
    name: 'estimate.setTax',
    summary: 'Sets this room\'s own tax rate and label. "percent": null puts '
        'it back on the project\'s (or the app\'s) rate.',
    writes: true,
    params: const [
      AgentParam('percent', 'number', 'Tax %, or null for the base rate.'),
      AgentParam('label', 'string', 'What the tax line says.'),
    ],
    run: (p, a) async {
      _needRoom(p);
      final percent = a.optNumber('percent');
      if (percent != null && percent < 0) {
        throw const AgentApiError('"percent" can\'t be negative.');
      }
      if (a.raw.containsKey('percent')) {
        percent == null
            ? p.clearAvCostOwnTax()
            : p.setAvCostTax(percent: percent);
      }
      if (a.optString('label') case final l?) p.setAvCostTax(label: l);
      return {
        'percent': p.avCost.taxPercent,
        'ownRate': p.avCost.ownTaxRate,
        'label': p.avCost.taxLabel,
      };
    },
  ),
  AgentCommand(
    name: 'estimate.addFee',
    summary: 'Adds a percentage fee to the estimate, such as freight.',
    writes: true,
    params: const [
      AgentParam('name', 'string', 'What it is called.', required: true),
      AgentParam('percent', 'number', 'Percent of the parts.',
          required: true),
      AgentParam('taxable', 'boolean', 'Taxed too.'),
    ],
    run: (p, a) async {
      _needRoom(p);
      final percent = a.optNumber('percent') ?? 0;
      if (percent < 0) throw const AgentApiError('"percent" can\'t be negative.');
      var fee = p.addAvCostFee(name: a.string('name'), percent: percent);
      if (a.optBool('taxable') case final t? when t != fee.taxable) {
        fee = fee.copyWith(taxable: t);
        p.updateAvCostFee(fee);
      }
      return fee.toJson();
    },
  ),
  AgentCommand(
    name: 'estimate.updateFee',
    summary: 'Changes a fee. Fields left out are kept.',
    writes: true,
    params: const [
      AgentParam('id', 'string', 'The fee id (estimate.get "fees").',
          required: true),
      AgentParam('name', 'string', ''),
      AgentParam('percent', 'number', ''),
      AgentParam('taxable', 'boolean', ''),
    ],
    run: (p, a) async {
      final fee = _feeOf(p, a.string('id'));
      final percent = a.optNumber('percent');
      if (percent != null && percent < 0) {
        throw const AgentApiError('"percent" can\'t be negative.');
      }
      final next = fee.copyWith(
          name: a.optString('name'),
          percent: percent,
          taxable: a.optBool('taxable'));
      p.updateAvCostFee(next);
      return next.toJson();
    },
  ),
  AgentCommand(
    name: 'estimate.removeFee',
    summary: 'Takes a fee off the estimate.',
    writes: true,
    params: const [
      AgentParam('id', 'string', 'The fee id.', required: true),
    ],
    run: (p, a) async {
      final fee = _feeOf(p, a.string('id'));
      p.removeAvCostFee(fee.id);
      return {'removed': fee.id};
    },
  ),
  AgentCommand(
    name: 'estimate.setShipping',
    summary: 'Shows or hides shipping, says whether it is taxed, and sets '
        'shipping per unit on one line.',
    writes: true,
    params: const [
      AgentParam('show', 'boolean', 'Show shipping on the estimate.'),
      AgentParam('taxable', 'boolean', 'Shipping is taxed.'),
      AgentParam('key', 'string', 'A line key from estimate.get.'),
      AgentParam('each', 'number', 'Shipping per unit on that line; 0 '
          'clears it.'),
    ],
    run: (p, a) async {
      _needRoom(p);
      if (a.optBool('show') case final v?) p.setAvCostShowShipping(v);
      if (a.optBool('taxable') case final v?) p.setAvCostShippingTaxable(v);
      final each = a.optNumber('each');
      if (each != null) {
        if (each < 0) throw const AgentApiError('"each" can\'t be negative.');
        p.setAvCostShipping(a.string('key'), each);
      }
      return {
        'show': p.avCost.showShipping,
        'taxable': p.avCost.shippingTaxable,
        'each': p.avCost.shippingEach,
      };
    },
  ),
  AgentCommand(
    name: 'estimate.setLine',
    summary: 'Sets things about any estimate line by its key: quantity, '
        'name, optional upgrade, who furnishes it, and the crew it is '
        'charged to.',
    writes: true,
    params: const [
      AgentParam('key', 'string', 'The line key from estimate.get.',
          required: true),
      AgentParam('qty', 'number',
          'How many to buy. For a drawn device, the drawing\'s count again '
          'clears the typed quantity.'),
      AgentParam('name', 'string',
          'What the line is called; "" goes back to the drawing\'s names.'),
      AgentParam('optional', 'boolean',
          'An optional upgrade, not part of the room\'s price.'),
      AgentParam('furnishedBy', 'any',
          'Who supplies it instead of this job ("" for others); null or '
          'false and this job buys it again.'),
      AgentParam('laborCrew', 'string',
          'A crew id to charge the line to; "" for none.'),
    ],
    run: (p, a) async {
      _needRoom(p);
      final key = a.string('key');
      final e = p.roomCost;
      final known = <String>{
        for (final l in [...e.equipment, ...e.hardware, ...e.cabling, ...e.extras])
          l.key,
      };
      if (!known.contains(key)) {
        throw AgentApiError('No estimate line "$key". estimate.get lists '
            'the keys.', status: 404);
      }
      final qty = a.optNumber('qty');
      if (qty != null) {
        if (qty < 0) throw const AgentApiError('"qty" can\'t be negative.');
        await p.setCostQtysInRoom(p.currentConfigPath, {key: qty});
      }
      if (a.optString('name') case final n?) p.setAvCostLineName(key, n);
      if (a.optBool('optional') case final o?) p.setAvCostOptional(key, o);
      if (a.raw.containsKey('furnishedBy')) {
        final f = a.raw['furnishedBy'];
        if (f == null || f == false) {
          p.setAvCostFurnished(key, null);
        } else if (f is String) {
          p.setAvCostFurnished(key, f);
        } else {
          throw const AgentApiError(
              '"furnishedBy" must be a name, "", null or false.');
        }
      }
      if (a.optString('laborCrew') case final c?) {
        p.setAvCostLaborCharge(key, c);
      }
      final line = [
        ...p.roomCost.equipment,
        ...p.roomCost.hardware,
        ...p.roomCost.cabling,
        ...p.roomCost.extras,
      ].where((l) => l.key == key).firstOrNull;
      return {
        if (line != null) ..._costLineJson(line),
        'optional': p.avCost.optionalLines.contains(key),
        'laborCrew': ?p.avCost.laborCharges[key],
      };
    },
  ),
];

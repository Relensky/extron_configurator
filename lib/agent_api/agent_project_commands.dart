part of 'agent_commands.dart';

// Editing projects: every list on the job (vendors, packages, budget lines,
// spares, to-dos ...) through one set of commands, the buying steps on a
// package, the parts and totals, and a guarded catch-all.

typedef _Fields = Map<String, dynamic>;

/// One list on the job and the provider methods that change it.
class _Collection {
  final String name;
  final String summary;

  /// The fields project.add takes, in words.
  final String add;

  /// The fields project.update takes, in words.
  final String update;
  final List<Map<String, dynamic>> Function(BuildingProject j) items;

  /// Makes one; returns its id.
  final String Function(AppStateProvider p, _Fields f) create;
  final void Function(AppStateProvider p, String id, _Fields f) change;
  final void Function(AppStateProvider p, String id) delete;

  const _Collection({
    required this.name,
    required this.summary,
    required this.add,
    required this.update,
    required this.items,
    required this.create,
    required this.change,
    required this.delete,
  });

  Map<String, dynamic> item(BuildingProject j, String id) {
    for (final i in items(j)) {
      if ('${i['id']}' == id) return i;
    }
    throw AgentApiError('No $name item "$id". project.list with '
        '"collection": "$name" lists them.', status: 404);
  }
}

_Collection _collectionOf(String name) {
  final want = name.trim().toLowerCase();
  for (final c in _collections) {
    if (c.name.toLowerCase() == want) return c;
  }
  throw AgentApiError('No collection "$name". project.collections lists '
      'them: ${_collections.map((c) => c.name).join(', ')}.', status: 404);
}

// --- field checks -----------------------------------------------------------

bool _blank(Object? v) =>
    v == null ||
    v == '' ||
    v == false ||
    v == 0 ||
    (v is List && v.isEmpty) ||
    (v is Map && v.isEmpty);

bool _sameJson(Object? a, Object? b) {
  if (a is num && b is num) return (a - b).abs() < 1e-9;
  if (a is String && b is String) {
    if (a.trim() == b.trim()) return true;
    final da = DateTime.tryParse(a.trim());
    final db = DateTime.tryParse(b.trim());
    return da != null && db != null && da.isAtSameMomentAs(db);
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    final keys = {...a.keys, ...b.keys};
    for (final k in keys) {
      final x = a[k], y = b[k];
      if (!(a.containsKey(k) && b.containsKey(k)
          ? _sameJson(x, y)
          : _blank(x) && _blank(y))) {
        return false;
      }
    }
    return true;
  }
  return a == b;
}

/// The keys of [fields] that did not come through as given - a misspelled
/// field, or a value in the wrong form.
List<String> _notTaken(_Fields fields, Map<String, dynamic> after) => [
      for (final e in fields.entries)
        if (!(after.containsKey(e.key)
            ? _sameJson(after[e.key], e.value)
            : _blank(e.value)))
          e.key,
    ];

/// Builds the next version of an item from its JSON and [fields], refusing
/// what doesn't fit, then hands it to [apply].
void _updateByJson<T>(
  String what,
  Map<String, dynamic> was,
  _Fields fields,
  T Function(Map<String, dynamic>) fromJson,
  Map<String, dynamic> Function(T) toJson,
  void Function(T) apply, {
  Map<String, String> refused = const {},
}) {
  for (final k in fields.keys) {
    if (k == 'id') throw const AgentApiError('"id" can\'t be changed.');
    if (refused[k] case final why?) throw AgentApiError('"$k": $why');
  }
  final T next;
  try {
    next = fromJson({...was, ...fields, 'id': was['id']});
  } catch (e) {
    throw AgentApiError('Those fields don\'t fit a $what: $e');
  }
  final missed = _notTaken(fields, toJson(next));
  if (missed.isNotEmpty) {
    throw AgentApiError('Not taken: ${missed.join(', ')}. Not a $what field, '
        'or not in its form - project.list shows the fields as stored.');
  }
  apply(next);
}

/// Refuses keys a list edits only through its own setters.
void _onlyKeys(String what, _Fields fields, Set<String> allowed) {
  final bad = fields.keys.where((k) => !allowed.contains(k)).toList();
  if (bad.isNotEmpty) {
    throw AgentApiError('A $what can\'t take ${bad.join(', ')}. It takes: '
        '${allowed.join(', ')}.');
  }
}

/// Makes an item, then sets the rest of [fields] on it; takes it away again
/// if the rest is refused, so nothing half-made is left.
String _createThen(
  AppStateProvider p,
  _Collection c,
  _Fields rest,
  String Function() make,
) {
  final id = make();
  if (rest.isEmpty) return id;
  try {
    c.change(p, id, rest);
  } catch (_) {
    c.delete(p, id);
    rethrow;
  }
  return id;
}

_Fields _without(_Fields f, Iterable<String> keys) =>
    {...f}..removeWhere((k, _) => keys.contains(k));

String _str(_Fields f, String k, [String fallback = '']) {
  final v = f[k];
  if (v == null) return fallback;
  if (v is! String) throw AgentApiError('"$k" must be a string.');
  return v;
}

double _num(_Fields f, String k, [double fallback = 0]) {
  final v = f[k];
  if (v == null) return fallback;
  if (v is num) return v.toDouble();
  throw AgentApiError('"$k" must be a number.');
}

DateTime? _date(_Fields f, String k) => _optDate(AgentArgs(f), k).value;

/// The four funding fields a room or line item sets through the budget
/// check, out of [f]; refuses a target over the budget.
_Fields _applyFunding(AppStateProvider p, _Fields f,
    {String roomId = '', String manualId = ''}) {
  const keys = {'priority', 'funding', 'department', 'targetPrice'};
  if (!f.keys.any(keys.contains)) return f;
  final a = AgentArgs(f);
  final error = p.setRoomFunding(
    roomId: roomId,
    manualId: manualId,
    priority: a.has('priority') ? a.integer('priority') : null,
    funding: a.optString('funding'),
    department: a.optString('department'),
    targetPrice: a.optNumber('targetPrice'),
  );
  if (error.isNotEmpty) throw AgentApiError(error, status: 409);
  return _without(f, keys);
}

/// Package fields changed only by the buying steps.
const _bidFields = {
  'bids': 'use package.invite, package.setBid and package.decline.',
  'awardedVendorId': 'use package.award or package.clearAward.',
  'awardedOn': 'use package.award or package.clearAward.',
  'poNumber': 'use package.award or package.clearAward.',
};

ProjectTodoState _todoState(String raw) {
  for (final s in ProjectTodoState.values) {
    if (s.name == raw.trim().toLowerCase()) return s;
  }
  throw AgentApiError('"state" must be one of '
      '${ProjectTodoState.values.map((s) => s.name).join(', ')}.');
}

DeliveryState _deliveryState(String raw) {
  for (final s in DeliveryState.values) {
    if (s.name.toLowerCase() == raw.trim().toLowerCase()) return s;
  }
  throw AgentApiError('"state" must be one of '
      '${DeliveryState.values.map((s) => s.name).join(', ')}.');
}

/// What to call a job room or line item in its install window.
String _roomLabelOf(AppStateProvider p, String id) {
  if (p.project.rooms.any((r) => r.id == id)) return p.projectRoomLogName(id);
  for (final m in p.project.manualRooms) {
    if (m.id == id) return m.name;
  }
  throw AgentApiError('No room or line item "$id" on the job.', status: 404);
}

MasterPartLine? _partLine(AppStateProvider p, String key) =>
    p.priceProject().master.where((l) => l.key == key).firstOrNull;

// --- the lists --------------------------------------------------------------

final List<_Collection> _collections = [
  _Collection(
    name: 'rooms',
    summary: 'The room config files on the job.',
    add: 'path (required: an existing config), label, then any update field',
    update: 'label, notes, included, priority, funding, department, '
        'targetPrice',
    items: (j) => [for (final r in j.rooms) r.toJson()],
    create: (p, f) {
      final c = _collectionOf('rooms');
      final path = _str(f, 'path');
      if (path.trim().isEmpty) throw const AgentApiError('"path" is required.');
      return _createThen(p, c, _without(f, ['path', 'label']), () {
        final error = p.addRoomToProject(path, label: _str(f, 'label'));
        if (error.isNotEmpty) throw AgentApiError(error);
        return p.project.rooms.last.id;
      });
    },
    change: (p, id, f) {
      _onlyKeys('room', f, {
        'label', 'notes', 'included', //
        'priority', 'funding', 'department', 'targetPrice',
      });
      final rest = _applyFunding(p, f, roomId: id);
      final a = AgentArgs(rest);
      if (rest.isNotEmpty) {
        p.updateProjectRoom(id,
            label: a.optString('label'),
            notes: a.optString('notes'),
            included: a.optBool('included'));
      }
    },
    delete: (p, id) => p.removeRoomFromProject(id),
  ),
  _Collection(
    name: 'manualRooms',
    summary: 'Line items on the refresh plan: rooms counted and budgeted '
        'with no config file.',
    add: 'name, then any field',
    update: 'any field project.list shows (name, installedOn, lifeYears, '
        'replacementCost, category, notes, roomType, equipment ...) and '
        'priority, funding, department, targetPrice',
    items: (j) => [for (final r in j.manualRooms) r.toJson()],
    create: (p, f) => _createThen(p, _collectionOf('manualRooms'),
        _without(f, ['name']),
        () => p.addProjectManualRoom(name: _str(f, 'name')).id),
    change: (p, id, f) {
      final rest = _applyFunding(p, f, manualId: id);
      if (rest.isEmpty) return;
      final was = _collectionOf('manualRooms').item(p.project, id);
      _updateByJson('line item', was, rest, ManualRoom.fromJson,
          (ManualRoom r) => r.toJson(), p.updateProjectManualRoom);
    },
    delete: (p, id) => p.removeProjectManualRoom(id),
  ),
  _Collection(
    name: 'vendors',
    summary: 'The companies the job buys from.',
    add: 'name, then any field',
    update: 'any field project.list shows (name, contact, notes ...)',
    items: (j) => [for (final v in j.vendors) v.toJson()],
    create: (p, f) => _createThen(
        p,
        _collectionOf('vendors'),
        _without(f, ['name']),
        () => p.addProjectVendor(name: _str(f, 'name', 'New vendor')).id),
    change: (p, id, f) => _updateByJson(
        'vendor',
        _collectionOf('vendors').item(p.project, id),
        f,
        ProjectVendor.fromJson,
        (ProjectVendor v) => v.toJson(),
        p.updateProjectVendor),
    delete: (p, id) => p.removeProjectVendor(id),
  ),
  _Collection(
    name: 'packages',
    summary: 'The buying packages put out to quote. Bids and awards go '
        'through the package.* commands.',
    add: 'title, then any field',
    update: 'title, scope, dueBy, manufacturers, categories, color ... (not '
        'bids or the award)',
    items: (j) => [for (final r in j.rfqs) r.toJson()],
    create: (p, f) {
      final title = _str(f, 'title', _str(f, 'name', 'New package'));
      return _createThen(p, _collectionOf('packages'),
          _without(f, ['title', 'name']),
          () => p.addProjectRfq(title: title).id);
    },
    change: (p, id, f) {
      final fields = {...f};
      if (fields.containsKey('name') && !fields.containsKey('title')) {
        fields['title'] = fields.remove('name');
      }
      _updateByJson(
          'package',
          _collectionOf('packages').item(p.project, id),
          fields,
          ProjectRfq.fromJson,
          (ProjectRfq r) => r.toJson(),
          p.updateProjectRfq,
          refused: _bidFields);
    },
    delete: (p, id) => p.removeProjectRfq(id),
  ),
  _Collection(
    name: 'budgetLines',
    summary: 'What has been planned, committed or spent against the budget.',
    add: 'any field project.list shows (item, amount, status ...)',
    update: 'the same',
    items: (j) => [for (final l in j.budgetLines) l.toJson()],
    create: (p, f) {
      final blank = BudgetLine.create();
      late BudgetLine line;
      _updateByJson('budget line', blank.toJson(), f, BudgetLine.fromJson,
          (BudgetLine l) => l.toJson(), (l) => line = l);
      return p.addBudgetLine(line);
    },
    change: (p, id, f) => _updateByJson(
        'budget line',
        _collectionOf('budgetLines').item(p.project, id),
        f,
        BudgetLine.fromJson,
        (BudgetLine l) => l.toJson(),
        p.updateBudgetLine),
    delete: (p, id) => p.removeBudgetLine(id),
  ),
  _Collection(
    name: 'spares',
    summary: 'Spares the job buys, for a room or for the building.',
    add: 'partKey (required, from project.parts), qty, roomId (blank for '
        'the building), note; description, model, manufacturer, partNumber '
        'default from the part',
    update: 'qty, note',
    items: (j) => [for (final s in j.spares) s.toJson()],
    create: (p, f) {
      _onlyKeys('spare', f, {
        'partKey', 'qty', 'roomId', 'note', 'description', 'model', //
        'manufacturer', 'partNumber',
      });
      final key = _str(f, 'partKey');
      if (key.trim().isEmpty) {
        throw const AgentApiError('"partKey" is required. project.parts '
            'lists the keys.');
      }
      final roomId = _str(f, 'roomId');
      if (roomId.isNotEmpty && !p.project.rooms.any((r) => r.id == roomId)) {
        throw AgentApiError('No room "$roomId" on the job.', status: 404);
      }
      final part = _partLine(p, key);
      final qty = _num(f, 'qty', 1);
      if (qty <= 0) throw const AgentApiError('"qty" must be above 0.');
      return p
          .addProjectSpare(
            partKey: key,
            description: _str(f, 'description', part?.description ?? key),
            model: _str(f, 'model', part?.model ?? ''),
            manufacturer: _str(f, 'manufacturer', part?.manufacturer ?? ''),
            partNumber: _str(f, 'partNumber', part?.partNumber ?? ''),
            qty: qty,
            roomId: roomId,
            note: _str(f, 'note'),
          )
          .id;
    },
    change: (p, id, f) {
      _onlyKeys('spare', f, {'qty', 'note'});
      if (f.containsKey('qty')) {
        final qty = _num(f, 'qty');
        if (qty <= 0) {
          throw const AgentApiError('"qty" must be above 0; use project.remove '
              'to drop the spare.');
        }
        p.setProjectSpareQty(id, qty);
      }
      if (f.containsKey('note')) p.setProjectSpareNote(id, _str(f, 'note'));
    },
    delete: (p, id) => p.removeProjectSpare(id),
  ),
  _Collection(
    name: 'todos',
    summary: 'The job\'s list of things to do.',
    add: 'text (required), roomId, scopeLabel, due, state',
    update: 'text, state (open, blocked, done), roomId, scopeLabel, due, '
        'waitingNote, resolution',
    items: (j) => [for (final t in j.todos) t.toJson()],
    create: (p, f) {
      final text = _str(f, 'text');
      if (text.trim().isEmpty) throw const AgentApiError('"text" is required.');
      _onlyKeys('to-do', f, {'text', 'roomId', 'scopeLabel', 'due', 'state'});
      return _createThen(p, _collectionOf('todos'),
          _without(f, ['text', 'roomId', 'scopeLabel']), () {
        final before = p.project.todos.length;
        p.addProjectTodo(text,
            roomId: _str(f, 'roomId'), scopeLabel: _str(f, 'scopeLabel'));
        if (p.project.todos.length == before) {
          throw const AgentApiError('The to-do was not added.');
        }
        return p.project.todos.last.id;
      });
    },
    change: (p, id, f) {
      _onlyKeys('to-do', f, {
        'text', 'state', 'roomId', 'scopeLabel', 'due', 'waitingNote', //
        'resolution',
      });
      final state = f.containsKey('state') ? _todoState(_str(f, 'state')) : null;
      final due = _optDate(AgentArgs(f), 'due');
      if (f.containsKey('text')) {
        final text = _str(f, 'text');
        if (text.trim().isEmpty) {
          throw const AgentApiError('"text" can\'t be blank.');
        }
        p.setProjectTodoText(id, text);
      }
      if (state != null) p.setProjectTodoState(id, state);
      if (f.containsKey('roomId')) p.setProjectTodoRoom(id, _str(f, 'roomId'));
      if (f.containsKey('scopeLabel')) {
        p.setProjectTodoScopeLabel(id, _str(f, 'scopeLabel'));
      }
      if (due.given) p.setProjectTodoDue(id, due.value);
      if (f.containsKey('waitingNote')) {
        p.setProjectTodoWaitingNote(id, _str(f, 'waitingNote'));
      }
      if (f.containsKey('resolution')) {
        p.setProjectTodoResolution(id, _str(f, 'resolution'));
      }
    },
    delete: (p, id) => p.removeProjectTodo(id),
  ),
  _Collection(
    name: 'tracks',
    summary: 'The phases the job delivers in, each with a deadline.',
    add: 'name (required), deadline, then any field',
    update: 'any field project.list shows (name, deadline, completedOn ...)',
    items: (j) => [for (final t in j.tracks) t.toJson()],
    create: (p, f) {
      final name = _str(f, 'name');
      if (name.trim().isEmpty) throw const AgentApiError('"name" is required.');
      final deadline = _date(f, 'deadline');
      return _createThen(p, _collectionOf('tracks'),
          _without(f, ['name', 'deadline']),
          () => p.addProjectTrack(name, deadline: deadline).id);
    },
    change: (p, id, f) => _updateByJson(
        'track',
        _collectionOf('tracks').item(p.project, id),
        f,
        ProjectTrack.fromJson,
        (ProjectTrack t) => t.toJson(),
        p.updateProjectTrack),
    delete: (p, id) => p.removeProjectTrack(id),
  ),
  _Collection(
    name: 'purchaseOrders',
    summary: 'The purchase orders raised on the job.',
    add: 'number (required), vendor (id or name), issuedOn, expectedOn, '
        'amount, then any field',
    update: 'any field project.list shows',
    items: (j) => [for (final po in j.purchaseOrders) po.toJson()],
    create: (p, f) {
      final number = _str(f, 'number');
      if (number.trim().isEmpty) {
        throw const AgentApiError('"number" is required.');
      }
      final vendor = _str(f, 'vendor', _str(f, 'vendorId'));
      final vendorId = vendor.isEmpty ? '' : _vendorOf(p, vendor).id;
      final issuedOn = _date(f, 'issuedOn');
      final expectedOn = _date(f, 'expectedOn');
      return _createThen(
          p,
          _collectionOf('purchaseOrders'),
          _without(f, [
            'number', 'vendor', 'vendorId', 'issuedOn', 'expectedOn', //
            'amount',
          ]),
          () => p
              .addProjectPo(
                number: number,
                vendorId: vendorId,
                issuedOn: issuedOn,
                expectedOn: expectedOn,
                amount: _num(f, 'amount'),
              )
              .id);
    },
    change: (p, id, f) => _updateByJson(
        'purchase order',
        _collectionOf('purchaseOrders').item(p.project, id),
        f,
        ProjectPo.fromJson,
        (ProjectPo po) => po.toJson(),
        p.updateProjectPo),
    delete: (p, id) => p.removeProjectPo(id),
  ),
  _Collection(
    name: 'deliveries',
    summary: 'What has arrived, one row per lot.',
    add: 'itemName or partKey, qty, poNumber, deliveredOn, state, location, '
        'roomId, installedOn, note, oneOff',
    update: 'any field project.list shows',
    items: (j) => [for (final d in j.deliveries) d.toJson()],
    create: (p, f) {
      _onlyKeys('delivery', f, {
        'partKey', 'itemName', 'poNumber', 'oneOff', 'qty', 'deliveredOn', //
        'state', 'location', 'roomId', 'installedOn', 'note',
      });
      final a = AgentArgs(f);
      return p
          .addProjectDelivery(
            partKey: _str(f, 'partKey'),
            itemName: _str(f, 'itemName'),
            poNumber: _str(f, 'poNumber'),
            oneOff: a.flag('oneOff'),
            qty: _num(f, 'qty'),
            deliveredOn: _date(f, 'deliveredOn'),
            state: f.containsKey('state')
                ? _deliveryState(_str(f, 'state'))
                : DeliveryState.delivered,
            location: _str(f, 'location'),
            roomId: _str(f, 'roomId'),
            installedOn: _date(f, 'installedOn'),
            note: _str(f, 'note'),
          )
          .id;
    },
    change: (p, id, f) => _updateByJson(
        'delivery',
        _collectionOf('deliveries').item(p.project, id),
        f,
        ProjectDelivery.fromJson,
        (ProjectDelivery d) => d.toJson(),
        p.updateProjectDelivery),
    delete: (p, id) => p.removeProjectDelivery(id),
  ),
  _Collection(
    name: 'responsibility',
    summary: 'The responsibility matrix: who furnishes, installs and does '
        'each piece of scope.',
    add: 'scope, then any field',
    update: 'any field project.list shows',
    items: (j) => [for (final r in j.responsibility) r.toJson()],
    create: (p, f) => _createThen(p, _collectionOf('responsibility'),
        _without(f, ['scope']),
        () => p.addResponsibilityItem(_str(f, 'scope')).id),
    change: (p, id, f) => _updateByJson(
        'responsibility item',
        _collectionOf('responsibility').item(p.project, id),
        f,
        ResponsibilityItem.fromJson,
        (ResponsibilityItem r) => r.toJson(),
        p.updateResponsibilityItem),
    delete: (p, id) => p.removeResponsibilityItem(id),
  ),
  _Collection(
    name: 'procurement',
    summary: 'The AV procurement log issued to the contractor.',
    add: 'any field project.list shows',
    update: 'the same',
    items: (j) => [for (final e in j.procurement) e.toJson()],
    create: (p, f) {
      late ProcurementEntry entry;
      _updateByJson(
          'procurement line',
          const ProcurementEntry(id: '').toJson(),
          f,
          ProcurementEntry.fromJson,
          (ProcurementEntry e) => e.toJson(),
          (e) => entry = e);
      return p.addProcurementEntry(entry).id;
    },
    change: (p, id, f) => _updateByJson(
        'procurement line',
        _collectionOf('procurement').item(p.project, id),
        f,
        ProcurementEntry.fromJson,
        (ProcurementEntry e) => e.toJson(),
        p.updateProcurementEntry),
    delete: (p, id) {
      final entry = p.project.procurement.where((e) => e.id == id).first;
      p.removeProcurementEntry(entry);
    },
  ),
  _Collection(
    name: 'installWindows',
    summary: 'When each room can be worked on.',
    add: 'roomId (required: a room or line item id), day (YYYY-MM-DD), start '
        'and end (minutes after midnight) or wholeDay, notes',
    update: 'nothing - remove it and add it again',
    items: (j) => [for (final w in j.installWindows) w.toJson()],
    create: (p, f) {
      _onlyKeys('window', f, {'roomId', 'day', 'start', 'end', 'wholeDay', //
          'notes'});
      final roomId = _str(f, 'roomId');
      final day = _date(f, 'day');
      if (day == null) throw const AgentApiError('"day" is required.');
      final a = AgentArgs(f);
      final whole = a.flag('wholeDay');
      final start = whole ? 0 : a.integer('start');
      final end = whole ? 24 * 60 : a.integer('end');
      if (start < 0 || end > 24 * 60 || end <= start) {
        throw const AgentApiError('"start" and "end" are minutes after '
            'midnight, start before end.');
      }
      final w = InstallWindow.create(
        roomId: roomId,
        roomLabel: _roomLabelOf(p, roomId),
        day: day,
        startMinutes: start,
        endMinutes: end,
        wholeDay: whole,
      ).copyWith(notes: _str(f, 'notes'));
      p.addInstallWindow(w);
      return w.id;
    },
    change: (p, id, f) => throw const AgentApiError(
        'An install window can\'t be changed. Remove it and add it again.'),
    delete: (p, id) => p.removeInstallWindow(id),
  ),
  _Collection(
    name: 'plans',
    summary: 'The building\'s drawings, as files the job points at.',
    add: 'path (required: an existing file), label, notes',
    update: 'label, notes',
    items: (j) => [for (final pl in j.plans) pl.toJson()],
    create: (p, f) {
      _onlyKeys('plan', f, {'path', 'label', 'notes'});
      return _createThen(p, _collectionOf('plans'), _without(f, ['path', 'label']),
          () {
        final error =
            p.addPlanToProject(_str(f, 'path'), label: _str(f, 'label'));
        if (error.isNotEmpty) throw AgentApiError(error);
        return p.project.plans.last.id;
      });
    },
    change: (p, id, f) {
      _onlyKeys('plan', f, {'label', 'notes'});
      p.updateProjectPlan(id,
          label: f.containsKey('label') ? _str(f, 'label') : null,
          notes: f.containsKey('notes') ? _str(f, 'notes') : null);
    },
    delete: (p, id) => p.removePlanFromProject(id),
  ),
];

// --- the commands -----------------------------------------------------------

AgentParam _collectionParam() => const AgentParam('collection', 'string',
    'Which list: project.collections names them.',
    required: true);

Map<String, dynamic> _partJson(AppStateProvider p, MasterPartLine l) {
  final j = p.project;
  return {
    'key': l.key,
    'description': l.description,
    if (l.model.isNotEmpty) 'model': l.model,
    if (l.manufacturer.isNotEmpty) 'manufacturer': l.manufacturer,
    if (l.partNumber.isNotEmpty) 'partNumber': l.partNumber,
    if (l.category.isNotEmpty) 'category': l.category,
    'qty': l.qty,
    if (l.spareQty > 0) 'spareQty': l.spareQty,
    'unitPrice': l.unitPrice,
    'total': l.total,
    if (l.rfq != null) 'package': {'id': l.rfq!.id, 'name': l.rfq!.name},
    if (l.vendor != null) 'vendor': l.vendor!.name,
    'leadDays': ?(j.partLeadTimes[l.key] ?? l.catalogLeadDays),
    if (j.partNeedBy[l.key] case final d?) 'needBy': formatIsoDate(d),
    'track': ?j.partTracks[l.key],
  };
}

final List<AgentCommand> _projectEditCommands = [
  AgentCommand(
    name: 'project.collections',
    summary: 'The lists on a job that project.list, project.add, '
        'project.update and project.remove work on, with the fields each '
        'takes.',
    run: (p, a) async => [
      for (final c in _collections)
        {
          'collection': c.name,
          'summary': c.summary,
          'add': c.add,
          'update': c.update,
          if (p.hasOpenProject) 'count': c.items(p.project).length,
        },
    ],
  ),
  AgentCommand(
    name: 'project.list',
    summary: 'Every item in one of the job\'s lists, as the project file '
        'holds it.',
    params: [_collectionParam()],
    run: (p, a) async {
      _needProject(p);
      return _collectionOf(a.string('collection')).items(p.project);
    },
  ),
  AgentCommand(
    name: 'project.add',
    summary: 'Adds an item to one of the job\'s lists, through the same step '
        'the Project tab uses.',
    writes: true,
    params: [
      _collectionParam(),
      const AgentParam('fields', 'object',
          'The new item\'s fields (project.collections says which).'),
    ],
    run: (p, a) async {
      _needProject(p);
      final c = _collectionOf(a.string('collection'));
      final fields = a.has('fields') ? a.object('fields') : <String, dynamic>{};
      final id = c.create(p, fields);
      return {'id': id, 'item': c.item(p.project, id)};
    },
  ),
  AgentCommand(
    name: 'project.update',
    summary: 'Changes an item in one of the job\'s lists. Fields left out '
        'are kept; a field that doesn\'t fit is refused, changing nothing.',
    writes: true,
    params: [
      _collectionParam(),
      const AgentParam('id', 'string', 'The item\'s id (project.list).',
          required: true),
      const AgentParam('fields', 'object', 'The fields to change.',
          required: true),
    ],
    run: (p, a) async {
      _needProject(p);
      final c = _collectionOf(a.string('collection'));
      final id = a.string('id');
      c.item(p.project, id);
      final fields = a.object('fields');
      if (fields.isEmpty) throw const AgentApiError('"fields" is empty.');
      c.change(p, id, fields);
      return {'item': c.item(p.project, id)};
    },
  ),
  AgentCommand(
    name: 'project.remove',
    summary: 'Takes an item off one of the job\'s lists. A room\'s file is '
        'not touched.',
    writes: true,
    params: [
      _collectionParam(),
      const AgentParam('id', 'string', 'The item\'s id.', required: true),
    ],
    run: (p, a) async {
      _needProject(p);
      final c = _collectionOf(a.string('collection'));
      final id = a.string('id');
      c.item(p.project, id);
      c.delete(p, id);
      return {'removed': id};
    },
  ),
  AgentCommand(
    name: 'project.moveRoom',
    summary: 'Moves a room up or down the job\'s list, the order the quote '
        'reads in.',
    writes: true,
    params: const [
      AgentParam('id', 'string', 'The room id.', required: true),
      AgentParam('delta', 'integer', '-1 up one, 1 down one.',
          required: true),
    ],
    run: (p, a) async {
      final id = a.string('id');
      _projectRoom(p, id);
      p.moveProjectRoom(id, a.integer('delta'));
      return {'rooms': [for (final r in p.project.rooms) r.id]};
    },
  ),
  AgentCommand(
    name: 'project.parts',
    summary: 'The job\'s master parts list: every part across its rooms, '
        'with the key the spares, package and schedule commands take.',
    params: const [
      AgentParam('query', 'string', 'Only parts whose words match.'),
    ],
    run: (p, a) async {
      _needProject(p);
      final q = (a.optString('query') ?? '').trim().toLowerCase();
      final lines = p.priceProject().master.where((l) =>
          q.isEmpty ||
          [l.key, l.description, l.model, l.manufacturer, l.partNumber,
                  l.category]
              .any((s) => s.toLowerCase().contains(q)));
      return {
        if (p.pricingOffBuiltInCatalog)
          'warning': 'Priced off the catalog built into the app, not the '
              'shared one; these prices are not the job\'s.',
        'parts': [for (final l in lines) _partJson(p, l)],
      };
    },
  ),
  AgentCommand(
    name: 'project.estimate',
    summary: 'The job\'s totals: each room, the packages, and the grand '
        'total against the budget.',
    run: (p, a) async {
      _needProject(p);
      final e = p.priceProject();
      return {
        if (p.pricingOffBuiltInCatalog)
          'warning': 'Priced off the catalog built into the app, not the '
              'shared one; these totals are not the job\'s.',
        'currency': e.currency,
        'grandTotal': e.grandTotal,
        'equipment': e.equipmentTotal,
        'hardware': e.hardwareTotal,
        'cabling': e.cablingTotal,
        'other': e.extrasTotal,
        'labor': e.laborTotal,
        'shipping': e.shippingTotal,
        'fees': e.feeTotal,
        'tax': e.taxTotal,
        'projectSpares': e.projectSpareTotal,
        'budget': p.project.budget,
        'targetTotal': p.project.targetTotal,
        'failedRooms': e.failedRooms,
        'unpricedParts': e.unpricedParts,
        'rooms': [
          for (final r in e.rooms)
            {
              'id': r.ref.id,
              'name': r.name,
              'included': r.ref.included,
              'total': r.total,
              if (!r.ok) 'error': r.room.error,
            },
        ],
        'packages': [
          for (final pk in e.packages)
            {
              'id': pk.rfq?.id ?? '',
              'name': pk.rfq?.name ?? 'Untagged',
              'total': pk.total,
              'parts': pk.lines.length,
              if (pk.awardedVendor != null) 'awardedTo': pk.awardedVendor!.name,
            },
        ],
      };
    },
  ),
  AgentCommand(
    name: 'project.setPart',
    summary: 'Sets one part\'s lead time, need-by date, delivery track or '
        'package.',
    writes: true,
    params: const [
      AgentParam('part', 'string', 'The part key (project.parts).',
          required: true),
      AgentParam('leadDays', 'integer',
          'Calendar days it takes to arrive; null for not known.'),
      AgentParam('needBy', 'string',
          'YYYY-MM-DD it is wanted by, ahead of the job; null for with '
          'everything else.'),
      AgentParam('track', 'string', 'A track id; "" for the whole job.'),
      AgentParam('package', 'string',
          'A package id or name; "" back to the package rules.'),
    ],
    run: (p, a) async {
      _needProject(p);
      final key = a.string('part');
      final line = _partLine(p, key);
      if (line == null) {
        throw AgentApiError('No part "$key" on the job. project.parts lists '
            'the keys.', status: 404);
      }
      final needBy = _optDate(a, 'needBy');
      final track = a.optString('track');
      if (track != null &&
          track.isNotEmpty &&
          !p.project.tracks.any((t) => t.id == track)) {
        throw AgentApiError('No track "$track". project.list with '
            '"collection": "tracks" lists them.', status: 404);
      }
      final pkg = a.optString('package');
      final rfq = pkg == null || pkg.trim().isEmpty ? null : _rfqOf(p, pkg);
      if (a.raw.containsKey('leadDays')) {
        final days = a.has('leadDays') ? a.integer('leadDays') : null;
        if (days != null && days < 0) {
          throw const AgentApiError('"leadDays" can\'t be negative.');
        }
        p.setProjectPartLeadTime(key, days, partName: line.description);
      }
      if (needBy.given) {
        p.setProjectPartNeedBy(key, needBy.value, partName: line.description);
      }
      if (track != null) {
        p.setProjectPartTrack(key, track, partName: line.description);
      }
      if (pkg != null) {
        p.movePartsToRfq([key],
            toRfqId: rfq?.id ?? '', partNames: {key: line.description});
      }
      final now = _partLine(p, key);
      return now == null ? {'key': key} : _partJson(p, now);
    },
  ),
  AgentCommand(
    name: 'project.patch',
    summary: 'Last resort: sets top-level fields of the project file '
        'directly, for anything no other command covers. One Undo step.',
    writes: true,
    params: const [
      AgentParam('fields', 'object',
          'Top-level keys as project.get shows them, with their new values.',
          required: true),
    ],
    run: (p, a) async {
      _needProject(p);
      final fields = a.object('fields');
      if (fields.isEmpty) throw const AgentApiError('"fields" is empty.');
      for (final k in fields.keys) {
        if (k == 'history') {
          throw const AgentApiError('The project\'s log can\'t be written.');
        }
        if (k == 'rooms') {
          throw const AgentApiError('Change rooms with project.add, '
              'project.update and project.remove on "rooms".');
        }
        if (k.endsWith('Counter')) {
          throw AgentApiError('"$k" keeps ids unique and can\'t be set.');
        }
      }
      final doc = {...p.project.toJson(), ...fields};
      final Map<String, dynamic> after;
      try {
        after = BuildingProject.fromJson(
                Map<String, dynamic>.from(jsonDecode(jsonEncode(doc)) as Map))
            .toJson();
      } catch (e) {
        throw AgentApiError('Those fields don\'t fit a project: $e');
      }
      final missed = _notTaken(fields, after);
      if (missed.isNotEmpty) {
        throw AgentApiError('Not taken: ${missed.join(', ')}. Not project '
            'fields, or not in their form - project.get shows them as '
            'stored. Nothing was changed.');
      }
      p.applyProjectEdit(doc, summary: '${fields.keys.join(', ')} set');
      return {'set': fields.keys.toList()};
    },
  ),
  AgentCommand(
    name: 'project.close',
    summary: 'Closes the project.',
    writes: true,
    params: const [
      AgentParam('discardUnsaved', 'boolean',
          'Close even though it has unsaved changes.'),
    ],
    run: (p, a) async {
      _guardUnsaved(p, a, room: false);
      p.closeProject();
      return _statusOf(p);
    },
  ),

  // Buying: who is asked to quote a package, what they quoted, the award.
  AgentCommand(
    name: 'package.invite',
    summary: 'Invites a vendor to quote a package.',
    writes: true,
    params: const [
      AgentParam('rfq', 'string', 'Package id or name.', required: true),
      AgentParam('vendor', 'string', 'Vendor id or name.', required: true),
    ],
    run: (p, a) async {
      final rfq = _rfqOf(p, a.string('rfq'));
      final v = _vendorOf(p, a.string('vendor'));
      p.inviteVendorToRfq(rfq.id, v.id);
      return p.project.rfqById(rfq.id)!.toJson();
    },
  ),
  AgentCommand(
    name: 'package.uninvite',
    summary: 'Takes a vendor off a package. Refused once they have won it.',
    writes: true,
    params: const [
      AgentParam('rfq', 'string', 'Package id or name.', required: true),
      AgentParam('vendor', 'string', 'Vendor id or name.', required: true),
    ],
    run: (p, a) async {
      final (rfq, bid) = _bidOf(p, a);
      if (rfq.awardedVendorId == bid.vendorId) {
        throw const AgentApiError('They won this package. Call '
            'package.clearAward first.', status: 409);
      }
      p.removeVendorFromRfq(rfq.id, bid.vendorId);
      return p.project.rfqById(rfq.id)!.toJson();
    },
  ),
  AgentCommand(
    name: 'package.markSent',
    summary: 'Records that the request went out: to one vendor, or to every '
        'vendor on the package.',
    writes: true,
    params: const [
      AgentParam('rfq', 'string', 'Package id or name.', required: true),
      AgentParam('vendor', 'string', 'One vendor; default all of them.'),
      AgentParam('sentOn', 'string',
          'YYYY-MM-DD (default today); null takes one vendor\'s date off.'),
    ],
    run: (p, a) async {
      final rfq = _rfqOf(p, a.string('rfq'));
      final sent = _optDate(a, 'sentOn');
      final when = sent.given ? sent.value : DateTime.now();
      if (a.has('vendor')) {
        final (_, bid) = _bidOf(p, a);
        p.setBidSent(rfq.id, bid.vendorId, when);
      } else {
        if (when == null) {
          throw const AgentApiError('Give "vendor" to take a date off.');
        }
        p.markRfqSent(rfq.id, sentOn: when);
      }
      return p.project.rfqById(rfq.id)!.toJson();
    },
  ),
  AgentCommand(
    name: 'package.setBid',
    summary: 'Records a vendor\'s quote on a package by hand: date, total, '
        'quote number, file, expected date, notes. Fields left out are kept.',
    writes: true,
    params: const [
      AgentParam('rfq', 'string', 'Package id or name.', required: true),
      AgentParam('vendor', 'string', 'Vendor id or name (invited first).',
          required: true),
      AgentParam('quotedOn', 'string', 'YYYY-MM-DD.'),
      AgentParam('amount', 'number', 'The quote\'s total.'),
      AgentParam('reference', 'string', 'The quote number.'),
      AgentParam('file', 'string', 'Absolute path to the quote.'),
      AgentParam('expectedOn', 'string', 'YYYY-MM-DD it is expected.'),
      AgentParam('notes', 'string', ''),
    ],
    run: (p, a) async {
      final (rfq, bid) = _bidOf(p, a);
      final quoted = _optDate(a, 'quotedOn');
      final expected = _optDate(a, 'expectedOn');
      final amount = a.optNumber('amount');
      if (amount != null && amount < 0) {
        throw const AgentApiError('"amount" can\'t be negative.');
      }
      final file = a.optString('file')?.trim();
      if (file != null && file.isNotEmpty && !File(file).existsSync()) {
        throw AgentApiError('There is no file at $file.', status: 404);
      }
      p.setBidQuote(
        rfq.id,
        bid.vendorId,
        quotedOn: quoted.given ? quoted.value : (bid.quotedOn ?? DateTime.now()),
        amount: amount ?? bid.amount,
        reference: a.optString('reference') ?? bid.reference,
        filePath: file ?? bid.filePath,
        expectedOn: expected.given ? expected.value : bid.expectedOn,
        notes: a.optString('notes') ?? bid.notes,
      );
      return p.project.rfqById(rfq.id)!.bidFor(bid.vendorId)!.toJson();
    },
  ),
  AgentCommand(
    name: 'package.decline',
    summary: 'Marks a vendor as having declined to quote, or not.',
    writes: true,
    params: const [
      AgentParam('rfq', 'string', 'Package id or name.', required: true),
      AgentParam('vendor', 'string', 'Vendor id or name.', required: true),
      AgentParam('declined', 'boolean', 'Default true.'),
    ],
    run: (p, a) async {
      final (rfq, bid) = _bidOf(p, a);
      p.setBidDeclined(rfq.id, bid.vendorId, a.optBool('declined') ?? true);
      return p.project.rfqById(rfq.id)!.bidFor(bid.vendorId)!.toJson();
    },
  ),
  AgentCommand(
    name: 'package.award',
    summary: 'Awards a package to a vendor on a PO, as Award does: the PO is '
        'recorded and the package\'s parts are marked ordered on it.',
    writes: true,
    params: const [
      AgentParam('rfq', 'string', 'Package id or name.', required: true),
      AgentParam('vendor', 'string', 'Vendor id or name.', required: true),
      AgentParam('poNumber', 'string', 'The PO number.', required: true),
      AgentParam('awardedOn', 'string', 'YYYY-MM-DD ordered.'),
      AgentParam('expectedOn', 'string', 'YYYY-MM-DD expected.'),
      AgentParam('amount', 'number', 'The PO\'s amount.'),
      AgentParam('file', 'string', 'Absolute path to the PO.'),
    ],
    run: (p, a) async {
      final rfq = _rfqOf(p, a.string('rfq'));
      final v = _vendorOf(p, a.string('vendor'));
      final number = a.string('poNumber').trim();
      final amount = a.optNumber('amount') ?? 0;
      if (amount < 0) throw const AgentApiError('"amount" can\'t be negative.');
      final file = a.optString('file')?.trim() ?? '';
      if (file.isNotEmpty && !File(file).existsSync()) {
        throw AgentApiError('There is no file at $file.', status: 404);
      }
      final lines = p.priceProject().packageFor(rfq.id)?.lines ??
          const <MasterPartLine>[];
      final parts = p.awardRfq(
        rfq.id,
        vendorId: v.id,
        poNumber: number,
        awardedOn: _optDate(a, 'awardedOn').value ?? DateTime.now(),
        expectedOn: _optDate(a, 'expectedOn').value,
        amount: amount,
        filePath: file.isEmpty
            ? ''
            : BuildingProject.storePath(file, p.currentProjectPath),
        partKeys: [for (final l in lines) l.key],
        partNames: {for (final l in lines) l.key: l.description},
      );
      return {
        'package': p.project.rfqById(rfq.id)!.toJson(),
        'partsOrdered': parts,
      };
    },
  ),
  AgentCommand(
    name: 'package.clearAward',
    summary: 'Takes an award back. The PO it raised is left standing.',
    writes: true,
    params: const [
      AgentParam('rfq', 'string', 'Package id or name.', required: true),
    ],
    run: (p, a) async {
      final rfq = _rfqOf(p, a.string('rfq'));
      p.clearRfqAward(rfq.id);
      return p.project.rfqById(rfq.id)!.toJson();
    },
  ),
  AgentCommand(
    name: 'package.moveParts',
    summary: 'Pins parts to a package by hand, or back to the package rules.',
    writes: true,
    params: const [
      AgentParam('parts', 'object', 'A list of part keys (project.parts).',
          required: true),
      AgentParam('to', 'string',
          'Package id or name; "" back to the package rules.',
          required: true),
    ],
    run: (p, a) async {
      _needProject(p);
      final raw = a.raw['parts'];
      if (raw is! List || raw.isEmpty || raw.any((k) => k is! String)) {
        throw const AgentApiError('"parts" must be a list of part keys.');
      }
      final keys = raw.cast<String>();
      final master = {for (final l in p.priceProject().master) l.key: l};
      final unknown = keys.where((k) => !master.containsKey(k)).toList();
      if (unknown.isNotEmpty) {
        throw AgentApiError('Not parts on the job: ${unknown.join(', ')}.',
            status: 404);
      }
      final to = a.optString('to') ?? '';
      final rfq = to.trim().isEmpty ? null : _rfqOf(p, to);
      final moved = p.movePartsToRfq(keys,
          toRfqId: rfq?.id ?? '',
          partNames: {for (final k in keys) k: master[k]!.description});
      return {'moved': moved};
    },
  ),
];

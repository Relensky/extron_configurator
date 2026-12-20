import 'package:flutter/foundation.dart' show listEquals, mapEquals, setEquals;

import '../av_device_library.dart';
import '../av_flow_model.dart';
import '../base_costs.dart';
import '../building_project.dart';
import '../cost_estimate.dart';
import '../labor_rates.dart';

typedef _Price = (CostEstimate, double?);

/// One price per room model. Replacing a disk snapshot or rebuilding the live
/// model makes its old entry unreachable without a separate eviction list.
class ProjectRoomPriceCache {
  var _prices = Expando<_Entry>();
  AvDeviceLibrary? _library;
  int? _revision;
  PricingTier? _tier;
  List<LaborRate>? _rates;
  List<BaseCost>? _costs;
  Map<String, String>? _aliases;

  // Compare the books once per rollup. Their entries are immutable, but
  // editing a rate or category replaces an entry in a mutable collection.
  void _prepare(ProjectRoomPricing inputs) {
    final library = inputs.library;
    final rates = inputs.rates?.rates;
    final costs = inputs.baseCosts?.costs;
    final aliases = inputs.baseCosts?.aliases;
    if (identical(_library, library) &&
        _revision == library.revision &&
        _tier == inputs.tier &&
        listEquals(_rates, rates) &&
        listEquals(_costs, costs) &&
        mapEquals(_aliases, aliases)) {
      return;
    }
    _prices = Expando<_Entry>();
    _library = library;
    _revision = library.revision;
    _tier = inputs.tier;
    _rates = rates?.toList();
    _costs = costs?.toList();
    _aliases = aliases == null ? null : Map.of(aliases);
  }
}

class _Entry {
  final RoomCostSettings settings;
  final double tax;
  final bool labor;
  final bool options;
  final Set<String> linesOff;
  final int priority;
  final List<String> categories;
  final List<PriorityAddOn> addOns;
  final _Price price;

  _Entry(
    this.settings,
    this.tax,
    this.labor,
    this.options,
    this.linesOff,
    this.priority,
    this.categories,
    this.addOns,
    this.price,
  );
}

/// One pass through a project's rooms. Rollup metadata such as room labels,
/// inclusion and RFQ awards is kept outside the price cache.
class ProjectRoomPricing {
  final BuildingProject project;
  final AvDeviceLibrary library;
  final LaborRateBook? rates;
  final BaseCostBook? baseCosts;
  final PricingTier tier;
  final double defaultTaxPercent;
  final ProjectRoomPriceCache? cache;

  ProjectRoomPricing({
    required this.project,
    required this.library,
    required this.rates,
    required this.baseCosts,
    required this.tier,
    required this.defaultTaxPercent,
    this.cache,
  }) {
    cache?._prepare(this);
  }

  /// Returns the estimate and, for partially counted options, the total
  /// with all options removed.
  (CostEstimate, double?) priceRoom(
    ProjectRoomRef ref,
    AvFlowModel model,
    RoomCostSettings original,
  ) {
    final baseTax = project.taxPercent ?? defaultTaxPercent;
    // No rate on the job and none on this PC: the rate the room was last
    // saved at, so the job reads the same here as for whoever set one.
    final roomBase = project.taxPercent == null && defaultTaxPercent <= 0
        ? original.fileBaseTax
        : baseTax;
    // Optional upgrades count as the project says, not as the room's own
    // Cost tab is showing them: all of them, none, or the ones not left
    // out line by line.
    final optional = original.optionalLines;
    final counted = optional.isNotEmpty && project.optionsCounted(ref);
    final linesOff = counted
        ? {
            for (final k in ref.optionalLinesOff)
              if (optional.contains(k)) k,
          }
        : const <String>{};
    final prices = cache?._prices;
    if (prices == null) {
      return _compute(ref, model, original, roomBase, counted, linesOff);
    }
    final priority = ref.wholeRoom ? 0 : ref.priority;
    final categories = project.buysOnlyFor(priority);
    final addOns = project.addOnsFor(priority);
    final labor = project.includeLaborCharges;
    final previous = prices[model];
    if (previous != null &&
        identical(previous.settings, original) &&
        previous.tax == roomBase &&
        previous.labor == labor &&
        previous.options == counted &&
        previous.priority == priority &&
        setEquals(previous.linesOff, linesOff) &&
        listEquals(previous.categories, categories) &&
        listEquals(previous.addOns, addOns)) {
      return previous.price;
    }
    final result = _compute(ref, model, original, roomBase, counted, linesOff);
    prices[model] = _Entry(
      original,
      roomBase,
      labor,
      counted,
      linesOff,
      priority,
      categories.isEmpty ? const [] : categories.toList(),
      addOns.isEmpty ? const [] : addOns.toList(),
      result,
    );
    return result;
  }

  _Price _compute(
    ProjectRoomRef ref,
    AvFlowModel model,
    RoomCostSettings original,
    double roomBase,
    bool counted,
    Set<String> linesOff,
  ) {
    // The room may be cached or live, so it is not touched: the job's rate
    // goes on a copy.
    var settings = original.ownTaxRate || original.taxPercent == roomBase
        ? original
        : (RoomCostSettings()
            ..readJson(original.toJson())
            ..taxPercent = roomBase);
    // The labor charges count as the project says.
    if (settings.laborCharges.isNotEmpty &&
        settings.includeLaborCharges != project.includeLaborCharges) {
      settings = copyCostSettings(settings)
        ..includeLaborCharges = project.includeLaborCharges;
    }

    CostEstimate price(RoomCostSettings settings) {
      final estimate = computeRoomCost(
        model: model,
        library: library,
        settings: settings,
        rates: rates,
        baseCosts: baseCosts,
        tier: tier,
      );
      // A priority that buys only some categories, or adds items: priced
      // again as the job buys it, unless the room has been set to quote
      // whole. The room's own file is not touched.
      final scoped = ref.wholeRoom
          ? null
          : projectScopedSettings(
              project: project,
              priority: ref.priority,
              estimate: estimate,
              settings: settings,
              library: library,
            );
      return scoped == null
          ? estimate
          : computeRoomCost(
              model: model,
              library: library,
              settings: scoped,
              rates: rates,
              baseCosts: baseCosts,
              tier: tier,
            );
    }

    double? withoutAllOptions;
    CostEstimate estimate;
    if (original.optionalLines.isEmpty) {
      estimate = price(settings);
    } else if (linesOff.isEmpty) {
      estimate = price(
        settings.includeOptional == counted
            ? settings
            : (copyCostSettings(settings)..includeOptional = counted),
      );
    } else {
      // Some counted, some not: the counted ones priced as ordinary lines,
      // and the room priced again with none for the total without options.
      final partial = copyCostSettings(settings)..includeOptional = false;
      partial.optionalLines
        ..clear()
        ..addAll(linesOff);
      estimate = price(partial);
      withoutAllOptions = price(
        copyCostSettings(settings)..includeOptional = false,
      ).grandWithoutOptions;
    }

    return (estimate, withoutAllOptions);
  }
}

/// [settings] with every line of [estimate] whose category is not in
/// [buysOnly] left off as existing equipment that stays in place, or null
/// when that changes nothing. See [RoomCostSettings.outOfScope].
RoomCostSettings? scopeToCategories(
  CostEstimate estimate,
  RoomCostSettings settings,
  List<String> buysOnly,
) {
  final bought = {for (final c in buysOnly) c.trim().toLowerCase()};
  final keys = [
    for (final line in [
      ...estimate.equipment,
      ...estimate.hardware,
      ...estimate.cabling,
      ...estimate.extras,
    ])
      // A category or one item by its model, or a line flagged by hand.
      if (!bought.contains(line.category.trim().toLowerCase()) &&
          !bought.contains(line.model.trim().toLowerCase()) &&
          !settings.projectBuys.contains(line.key) &&
          !line.key.startsWith('addon:'))
        line.key,
  ];
  if (keys.isEmpty) return null;
  return copyCostSettings(settings)..outOfScope.addAll(keys);
}

/// [settings] as [project] buys a room at [priority], given the room's
/// full [estimate]: a priority that buys only some categories leaves the
/// rest of the room off as existing equipment that stays, and its add-ons
/// are quoted like lines typed on the room's Cost tab. Null when the
/// priority buys everything and adds nothing.
///
/// The project's quote and the room's own Cost tab both price from this, so
/// the two never disagree about what the job buys.
RoomCostSettings? projectScopedSettings({
  required BuildingProject project,
  required int priority,
  required CostEstimate estimate,
  required RoomCostSettings settings,
  required AvDeviceLibrary library,
}) {
  final buysOnly = project.buysOnlyFor(priority);
  final addOns = project.addOnsFor(priority);
  if (buysOnly.isEmpty && addOns.isEmpty) return null;
  var scoped = buysOnly.isEmpty
      ? null
      : scopeToCategories(estimate, settings, buysOnly);
  // After the scope is worked out, so an add-on is never taken back off as
  // existing.
  if (addOns.isNotEmpty) {
    scoped ??= copyCostSettings(settings);
    // Under Other items, with the mounts and licenses typed on a room.
    scoped.items.addAll(
      projectAddOnItems(
        project: project,
        priority: priority,
        settings: settings,
        library: library,
      ),
    );
  }
  return scoped;
}

/// The project's add-ons for a room at [priority], as the room's Other items
/// lines - less the ones taken off it. See [BuildingProject.priorityAddOns].
List<CostLineItem> projectAddOnItems({
  required BuildingProject project,
  required int priority,
  required RoomCostSettings settings,
  required AvDeviceLibrary library,
}) {
  final addOns = project.addOnsFor(priority);
  return [
    for (var i = 0; i < addOns.length; i++)
      if (!settings.droppedAddOns.contains(projectAddOnId(priority, i)))
        CostLineItem(
          id: projectAddOnId(priority, i),
          description: addOns[i].description.trim().isNotEmpty
              ? addOns[i].description.trim()
              : addOns[i].model,
          category: library.templateForModel(addOns[i].model)?.category ?? '',
          // A count typed on the room's Cost tab - two mounts for a room
          // with two projectors - stands in for the project's.
          qty:
              settings.qtyOverrides[projectAddOnId(priority, i)] ??
              addOns[i].qty,
          catalogModel: addOns[i].model,
        ),
  ];
}

/// The id the [n]th add-on of [priority] is quoted under in each room.
String projectAddOnId(int priority, int n) => 'addon:$priority:$n';

/// A copy of [settings] to change without touching the room's own.
///
/// Through toJson, which writes no rate for a room on the job's rate - so the
/// rate is put back, or a scoped room quotes untaxed.
RoomCostSettings copyCostSettings(RoomCostSettings settings) =>
    RoomCostSettings()
      ..readJson(settings.toJson())
      ..taxPercent = settings.taxPercent;

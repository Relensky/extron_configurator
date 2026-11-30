import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'file_dialogs.dart';
import 'app_snack.dart';
import 'app_state.dart';
import 'building_project.dart';
import 'contrast.dart';
import 'cost_estimate.dart' show formatMoney, trimNumber;
import 'hover_chart.dart';
import 'install_window_finder.dart' show InstallWindowsCard;
import 'name_colors.dart' show projectRfqColor;
import 'project_deliveries_view.dart' show PoFileButtons, showPoPartsDialog;
import 'equipment_lifecycle.dart'
    show RoomLifecycle, buildProjectLifecycle, formatLifecycleMoney;
import 'pinned_grid.dart'
    show
        GridZoomControls,
        gridMetric,
        kGridZoomNormal,
        kTimelineZoomSteps;
import 'project_estimate.dart';
import 'project_history_view.dart' show ItemHistory;
import 'project_reminders.dart';
import 'project_schedule.dart';
import 'project_walkthroughs.dart' show WalkthroughsCard;
import 'stepped_date_picker.dart';
import 'timeline_export_view.dart' show TimelineExportBar, TimelineJobList;
import 'vendor_rfq_view.dart';

/// ============================================================================
///  THE DELIVERY TIMELINE
/// ============================================================================
///  The Core Components list answers "what does this job need and who sells
///  it". This answers the question that comes next and used to live entirely in
///  somebody's head: WHEN does each of those have to be bought.
///
///  One date drives it — the day the building has to be finished — and one
///  figure per part: how long that part takes to arrive. Everything on screen
///  is the subtraction between them (see project_schedule.dart), so moving the
///  deadline moves every order date with it.
///
///  THE EXCEPTION IS THE POINT. A job does not need everything on the same day:
///  screens, mounts, floor boxes and conduit go in while the walls are still
///  open, weeks before the rack is delivered. Those parts carry their OWN need-
///  by date, and the schedule prefers it over the project's — which is why the
///  order-by column can show a part being bought two months before a job whose
///  deadline is in June.
///
///  READ AS A LIST OF DAYS, not a list of parts. An order date is a trip to the
///  purchasing office, and eleven parts sharing one is one trip; grouping them
///  is what turns a hundred-row table into the half-dozen dates somebody
///  actually has to put in a calendar.
/// ============================================================================

/// The timeline for a job that has a replacement plan and no parts.
///
/// Everything here comes off the SAME lifecycle the plan is drawn from - see
/// [buildProjectLifecycle] - so the year a room is listed under here and the
/// year its cell is colored in there can never disagree.
List<Widget> _lifecycleSlivers(
  BuildContext context,
  ProjectEstimate estimate,
  ProjectSchedule schedule,
) {
  final theme = Theme.of(context);
  final provider = context.watch<AppStateProvider>();
  final building = buildProjectLifecycle(
    estimate: estimate,
    library: provider.avDeviceLibrary,
    baseCosts: provider.baseCosts,
    tier: provider.pricingTier,
  );

  // One entry per year anything is due, earliest first. A room with no date is
  // not on a year and is counted separately - it is a survey to do, not a year
  // to budget.
  final byYear = <int, List<RoomLifecycle>>{};
  var undated = 0;
  for (final room in building.rooms) {
    final year = room.firstDueYear;
    if (year == null) {
      undated++;
      continue;
    }
    byYear.putIfAbsent(year, () => []).add(room);
  }
  final years = byYear.keys.toList()..sort();

  return [
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Text(
          'This building is on the plan and not yet drawn, so there is nothing '
          'to order and no lead times to work back from. What it does have is '
          'a year per room. Set the phases below to break the refresh up; the '
          'order dates appear as rooms get built.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ),
    // The dates a refresh plan does have - its phases and its delivery date -
    // on the same rail the priced jobs get. It draws nothing until there are
    // two of them, so a plan nobody has dated is unchanged.
    SliverToBoxAdapter(
      child: ProjectDateGraph(
        schedule: schedule,
        project: provider.project,
        currency: estimate.currency,
      ),
    ),
    // THE PHASES, which are the thing a refresh is actually planned in and the
    // one part of this pane that never needed a part to exist.
    SliverToBoxAdapter(child: _TrackStrip(schedule: schedule)),
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 12, 16, 4),
        child: Text(
          'DUE BY YEAR',
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    ),
    SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      sliver: SliverList.builder(
        itemCount: years.length,
        itemBuilder: (context, index) => _DueYearCard(
          year: years[index],
          rooms: byYear[years[index]]!,
          currency: building.currency,
          thisYear: building.asOf.year,
          first: index == 0,
          last: index == years.length - 1,
        ),
      ),
    ),
    if (undated > 0)
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Text(
            '$undated room${undated == 1 ? '' : 's'} on this job '
            '${undated == 1 ? 'has' : 'have'} no date, so nothing can be said '
            'about when ${undated == 1 ? 'it falls' : 'they fall'} due. Put a '
            'last-done date on the line item and it lands on a year here.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    const SliverToBoxAdapter(child: SizedBox(height: 24)),
  ];
}

/// One year of the replacement plan: what falls due, and what it comes to.
///
/// Deliberately the shape of an [_OrderDayCard] - a date, a total, and the
/// things that land on it - because it is read for the same reason: this is
/// the year somebody has to find the money in.
class _DueYearCard extends StatelessWidget {
  final int year;
  final List<RoomLifecycle> rooms;
  final String currency;
  final int thisYear;
  final bool first;
  final bool last;

  const _DueYearCard({
    required this.year,
    required this.rooms,
    required this.currency,
    required this.thisYear,
    required this.first,
    required this.last,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = rooms.fold<double>(0, (sum, r) => sum + r.costDueIn(year));
    // A year already gone is money that is late, and reads as late.
    final overdue = year < thisYear;
    final ink = overdue
        ? errorTextOn(theme.colorScheme, theme.cardColor)
        : theme.colorScheme.onSurface;

    return Card(
      key: ValueKey('timeline_due_$year'),
      margin: EdgeInsets.fromLTRB(0, first ? 4 : 2, 0, last ? 4 : 2),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  overdue ? Icons.warning_amber : Icons.event,
                  size: 18,
                  color: ink,
                ),
                const SizedBox(width: 8),
                Text(
                  '$year',
                  style: theme.textTheme.titleMedium?.copyWith(color: ink),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${rooms.length} room${rooms.length == 1 ? '' : 's'}'
                    '${overdue ? '  ·  already past' : ''}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Text(
                  formatLifecycleMoney(total, currency),
                  style: theme.textTheme.titleSmall?.copyWith(color: ink),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final room in rooms)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    label: Text(
                      '${room.roomName}  '
                      '${formatLifecycleMoney(room.costDueIn(year), currency)}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The project deadline, as a chip that sets it.
///
/// In the header strip beside the money because every other date on the tab is
/// derived from this one, and a deadline that has to be navigated to is a
/// deadline that stays unset.
class DeadlineChip extends StatelessWidget {
  final ProjectEstimate estimate;
  const DeadlineChip({super.key, required this.estimate});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final theme = Theme.of(context);
    final deadline = provider.project.deliveryDeadline;
    final schedule = buildProjectSchedule(estimate: estimate);
    final late = schedule.lateCount;

    // The chip earns a warning fill only when something is actually behind.
    // A deadline that has not been set yet is not an error — most projects are
    // quoted before a date exists — so it reads as an invitation instead.
    final warn = late > 0;
    final fill = warn ? theme.colorScheme.errorContainer : null;
    final ink = warn
        ? foregroundOn(theme.colorScheme, theme.colorScheme.errorContainer)
        : null;

    final chip = Tooltip(
      message: deadline == null
          ? 'Set the date this job has to be delivered by. Every order-by '
              'date on the Timeline is worked back from it.'
          : warn
              ? '$late ${late == 1 ? 'part is' : 'parts are'} already past '
                  'the date they had to be ordered on.\nClick to change the '
                  'deadline.'
              : 'Everything on this job has to be on site by this date.\n'
                  'Click to change it.',
      child: ActionChip(
        key: const ValueKey('project_deadline'),
        avatar: Icon(
          warn ? Icons.event_busy : Icons.event,
          size: 18,
          color: ink,
        ),
        label: Text(
          deadline == null
              ? 'Set deadline'
              : 'Due ${formatScheduleDate(deadline)}',
          style: TextStyle(color: ink),
        ),
        backgroundColor: fill,
        onPressed: () => _pickDeadline(context, provider),
      ),
    );

    // Nothing to clear until there is a deadline, so the × only appears once
    // there is one — and never inside the picker, where Escape would hit it.
    if (deadline == null) return chip;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        chip,
        ClearDateButton(
          buttonKey: const ValueKey('project_deadline_clear'),
          tooltip: 'Clear the delivery deadline',
          onPressed: () => provider.setProjectDeadline(null),
        ),
      ],
    );
  }

  Future<void> _pickDeadline(
    BuildContext context,
    AppStateProvider provider,
  ) async {
    final picked = await showProjectDatePicker(
      context,
      initial: provider.project.deliveryDeadline,
      title: 'Delivery deadline',
    );
    if (picked == null) return;
    provider.setProjectDeadline(picked.date);
  }
}

/// What [showProjectDatePicker] came back with: a date, or an explicit clear.
///
/// Null-for-cancel and null-for-cleared are two different answers and a bare
/// `DateTime?` cannot tell them apart — the difference between leaving a
/// deadline alone and deleting it.
class PickedDate {
  final DateTime? date;
  final bool cleared;
  const PickedDate.on(DateTime this.date) : cleared = false;
  const PickedDate.cleared() : date = null, cleared = true;
}

/// Picks a date. Returns null when the user backed out, and never clears
/// anything on its own.
///
/// CLEARING IS NOT PART OF THIS DIALOG, deliberately. The Material picker has
/// exactly one dismissal — Cancel, Escape and a tap outside all come back as
/// the same null — so a picker that treated "no date chosen" as "delete the
/// date" would wipe a deadline every time somebody hit Escape, which is the
/// one thing a person does when they open a dialog by accident. Clearing is a
/// separate control on the thing that owns the date; see [ClearDateButton].
Future<PickedDate?> showProjectDatePicker(
  BuildContext context, {
  required DateTime? initial,
  required String title,
}) async {
  final now = today();
  // NOT the Material picker. Almost every date on this tab is months or years
  // out — an order date worked back from a delivery next spring, a phase in
  // the summer after this one — and Material's only shortcut out of the month
  // grid is a year list that drops back onto the same month number in the new
  // year. This one narrows: year, then month, then day. See
  // stepped_date_picker.dart.
  final picked = await showSteppedDatePicker(
    context,
    initialDate: initial ?? now,
    // A job can be scheduled against a date that has already gone — a project
    // picked up halfway through is the ordinary case, and a picker that
    // refuses last month makes recording what actually happened impossible.
    firstDate: DateTime(now.year - 5, 1, 1),
    // THE LAST DAY OF THE LAST YEAR, not the first.
    //
    // `DateTime(y)` is the 1st of January, so a range ending at
    // `DateTime(now.year + 10)` offered a final year in which exactly one day
    // — New Year's Day — could be picked, and eleven months that the grid
    // grayed out with no explanation. A picker whose last year refuses almost
    // every cell in it reads as a picker that has stopped working.
    lastDate: DateTime(now.year + 10, 12, 31),
    helpText: title,
    confirmText: 'Set',
  );
  return picked == null ? null : PickedDate.on(dateOnly(picked));
}

/// The small × that takes a date back off, beside whatever shows it.
///
/// Its own control rather than a button inside the picker, so that backing out
/// of the picker and deleting the date can never be the same gesture.
class ClearDateButton extends StatelessWidget {
  final String tooltip;
  final VoidCallback onPressed;
  final Key? buttonKey;

  const ClearDateButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    this.buttonKey,
  });

  @override
  Widget build(BuildContext context) => IconButton(
    key: buttonKey,
    tooltip: tooltip,
    visualDensity: VisualDensity.compact,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
    icon: const Icon(Icons.close, size: 14),
    onPressed: onPressed,
  );
}

/// The color a status reads in. Kept in one place because the chip, the row
/// and the timeline all have to agree — three shades of "late" would read as
/// three different states.
Color orderStatusColor(BuildContext context, OrderStatus status) {
  final theme = Theme.of(context);
  switch (status) {
    case OrderStatus.late:
    // Bought and still going to be late. It reads as a problem because it is
    // one — nothing on the ordering side can fix it now.
    case OrderStatus.arrivingLate:
      return errorTextOn(theme.colorScheme, theme.cardColor);
    case OrderStatus.dueSoon:
      return theme.colorScheme.tertiary;
    case OrderStatus.onTrack:
    // Bought and on its way: the same settled color as a part with time in
    // hand, because from here neither needs anybody to do anything.
    case OrderStatus.ordered:
    case OrderStatus.received:
      return theme.colorScheme.primary;
    case OrderStatus.unknown:
    case OrderStatus.noDeadline:
      return theme.colorScheme.onSurfaceVariant;
  }
}

IconData orderStatusIcon(OrderStatus status) => switch (status) {
  OrderStatus.late => Icons.error_outline,
  OrderStatus.dueSoon => Icons.schedule,
  OrderStatus.onTrack => Icons.check_circle_outline,
  OrderStatus.unknown => Icons.help_outline,
  OrderStatus.noDeadline => Icons.event_note,
  OrderStatus.arrivingLate => Icons.running_with_errors,
  OrderStatus.ordered => Icons.local_shipping_outlined,
  OrderStatus.received => Icons.inventory_2,
};

/// The timeline pane, as slivers for the project tab's one scroll view.
List<Widget> timelineSlivers(BuildContext context, ProjectEstimate estimate) {
  final theme = Theme.of(context);
  final provider = context.watch<AppStateProvider>();
  final schedule = buildProjectSchedule(estimate: estimate);

  if (estimate.master.isEmpty) {
    // A JOB CAN HAVE A CALENDAR AND NO PARTS.
    //
    // The order dates on this pane are worked back from lead times, and a lead
    // time is a fact about a part - so a building whose rooms are all line
    // items has nothing to order and this pane said "nothing to schedule".
    // Which was true about the parts and quite wrong about the job: a refresh
    // plan is the one kind of work that is ALL calendar, and the year each
    // room falls due is the only date anybody is planning against.
    //
    // So when there are no parts but there is a replacement plan, the pane
    // shows the plan: the phases, which are what a refresh gets broken into,
    // and the rooms under the year they come due. The deadline chip in the
    // header still sets the job's date, and both survive the first room being
    // drawn - at which point the parts arrive and the order dates with them.
    if (provider.project.manualRooms.isEmpty) {
      return [
        SliverToBoxAdapter(child: TimelineExportBar(estimate: estimate)),
        SliverToBoxAdapter(child: TimelineJobList(estimate: estimate)),
        const SliverToBoxAdapter(child: WalkthroughsCard()),
        // Draws only once there is a date on it, e.g. an install window.
        SliverToBoxAdapter(
          child: ProjectDateGraph(
            schedule: schedule,
            project: provider.project,
            currency: estimate.currency,
          ),
        ),
        // When each room can be worked on - see install_window_finder.dart.
        const SliverToBoxAdapter(child: InstallWindowsCard()),
        const SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Nothing to schedule yet.\n\n'
                'The timeline is built from the Equipment list - add '
                'rooms that have equipment on them, or add line items on the '
                'Rooms pane and this becomes the replacement calendar.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ];
    }
    return [
      SliverToBoxAdapter(child: TimelineExportBar(estimate: estimate)),
      SliverToBoxAdapter(child: TimelineJobList(estimate: estimate)),
      const SliverToBoxAdapter(child: WalkthroughsCard()),
      const SliverToBoxAdapter(child: InstallWindowsCard()),
      ..._lifecycleSlivers(context, estimate, schedule),
    ];
  }

  return [
    // Spreadsheet, list and picture - see timeline_export_view.dart.
    SliverToBoxAdapter(child: TimelineExportBar(estimate: estimate)),
    // THE WHOLE JOB AS ONE LINE, before the counts and the cards it is made
    // of. See [ProjectDateGraph]: the dates below are a list, and a list is
    // the one shape that cannot show how far apart two dates are.
    SliverToBoxAdapter(
      child: ProjectDateGraph(
        schedule: schedule,
        project: provider.project,
        currency: estimate.currency,
      ),
    ),
    SliverToBoxAdapter(
      child: _TimelineSummary(schedule: schedule, provider: provider),
    ),
    // Every note on the job list, dated or not.
    SliverToBoxAdapter(child: TimelineJobList(estimate: estimate)),
    // When the building was last walked through, and what was found.
    const SliverToBoxAdapter(child: WalkthroughsCard()),
    // WHEN EACH ROOM CAN BE WORKED ON, off the class schedule - see
    // install_window_finder.dart.
    const SliverToBoxAdapter(child: InstallWindowsCard()),
    SliverToBoxAdapter(
      child: _ReminderBar(estimate: estimate, schedule: schedule),
    ),
    // WHAT HAS ALREADY GONE, before the dates that have not. See
    // [_QuoteRequests] and [_PlacedOrders]: the rest of this pane is a list of
    // deadlines, and an RFQ that went out last week is not a deadline.
    SliverToBoxAdapter(child: _QuoteRequests(estimate: estimate)),
    SliverToBoxAdapter(child: _PlacedOrders(estimate: estimate)),
    // The phases, each with its own delivery date, laid out one after the
    // other — the reading this exists for: whether the infrastructure order
    // going in months before the tech order actually lines up.
    SliverToBoxAdapter(child: _TrackStrip(schedule: schedule)),
    if (schedule.hasNoDates)
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'No deadline yet.\n\n'
                'Set the delivery deadline in the header, then put a lead '
                'time on the parts that matter - the Equipment list has '
                'a Lead time column. Anything that has to arrive earlier than '
                'the rest (screens, mounts, floor boxes) gets its own date on '
                'the same editor.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ),
        ),
      )
    else ...[
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 4, 16, 4),
          child: Text(
            'ORDER BY',
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        sliver: SliverList.builder(
          itemCount: schedule.orderDays.length,
          itemBuilder: (context, index) {
            final day = schedule.orderDays[index];
            return _OrderDayCard(
              day: day,
              asOf: schedule.asOf,
              first: index == 0,
              last: index == schedule.orderDays.length - 1,
            );
          },
        ),
      ),
    ],
    if (schedule.unknownCount > 0)
      SliverToBoxAdapter(
        child: _UnknownLeadTimes(schedule: schedule),
      ),
    const SliverToBoxAdapter(child: SizedBox(height: 24)),
  ];
}

// ---------------------------------------------------------------------------
//  WHAT IS OUT WITH THE VENDORS
// ---------------------------------------------------------------------------
//  A quote request is a DATE somebody is waiting on, which makes it the same
//  kind of thing as everything else on this pane and it was on none of it. The
//  Packages pane knows perfectly well that the Extron request went out on the
//  4th to three vendors and two have never answered; the timeline - the screen
//  somebody opens to ask "what is late" - did not, so the answer to "are we
//  waiting on anybody" was a second pane and a memory of who was asked.
//
//  So every package whose request has gone ANYWHERE is here: out and
//  unanswered, part-quoted, fully quoted and undecided, or awarded. It is the
//  PACKAGE's story, and the count of who is still owed is the point of it. The
//  block under it is the PURCHASE ORDER's, which is a different question with
//  a different answer - a PO raised outside any package is there and not here,
//  and a package whose PO was renumbered is here and not there.

/// One package's quote round, with what the job thinks it is worth.
typedef _QuoteRequest = ({
  ProjectRfq rfq,
  Color tint,
  VendorPackage? package,

  /// The date the row is READ BY: the latest thing that happened to it. What
  /// the sort runs on.
  DateTime? on,
});

/// The latest thing that happened to a package, which is the date its row is
/// read by.
DateTime? _rfqLatestDate(ProjectRfq rfq) {
  if (rfq.awardedOn != null) return rfq.awardedOn;
  DateTime? latest;
  void take(DateTime? d) {
    if (d == null) return;
    if (latest == null || d.isAfter(latest!)) latest = d;
  }

  for (final b in rfq.bids) {
    take(b.quotedOn);
  }
  if (latest != null) return latest;
  for (final b in rfq.bids) {
    take(b.sentOn);
  }
  return latest;
}

/// Every package with a request out, the one that needs looking at first at
/// the top.
///
/// OUT BEFORE PART-QUOTED BEFORE QUOTED BEFORE AWARDED, and inside each,
/// OLDEST FIRST. The order is the question being asked: a request sent three
/// weeks ago that nobody has answered is the thing to chase, and a set of
/// quotes that all came back a month ago and has not been awarded is the thing
/// going stale. Newest-first - which is the right sort for the order log
/// below, where the question is "what just happened" - would bury both.
List<_QuoteRequest> _quoteRequests(
  BuildingProject project,
  ProjectEstimate estimate,
) {
  final rows = <_QuoteRequest>[];
  for (final rfq in project.rfqs) {
    if (rfq.stage == RfqStage.draft) continue;
    rows.add((
      rfq: rfq,
      tint: projectRfqColor(rfq),
      package: estimate.packageFor(rfq.id),
      on: _rfqLatestDate(rfq),
    ));
  }
  rows.sort((a, b) {
    final byStage = a.rfq.stage.index.compareTo(b.rfq.stage.index);
    if (byStage != 0) return byStage;
    final ad = a.on;
    final bd = b.on;
    // A stage with no date on it has not really happened yet as far as the
    // paperwork goes, so it sorts last rather than reading as the oldest.
    if (ad == null && bd == null) {
      return a.rfq.name.toLowerCase().compareTo(b.rfq.name.toLowerCase());
    }
    if (ad == null) return 1;
    if (bd == null) return -1;
    final byDate = ad.compareTo(bd);
    return byDate != 0
        ? byDate
        : a.rfq.name.toLowerCase().compareTo(b.rfq.name.toLowerCase());
  });
  return rows;
}

/// The block of quote requests that are out with somebody.
class _QuoteRequests extends StatelessWidget {
  final ProjectEstimate estimate;

  const _QuoteRequests({required this.estimate});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.watch<AppStateProvider>();
    final rows = _quoteRequests(provider.project, estimate);
    // Nothing has gone out yet, which is the ordinary state of a job being
    // priced. A heading over an empty box would be one more thing to read.
    if (rows.isEmpty) return const SizedBox.shrink();

    // Vendors still owed an answer, across every package - which is the
    // number somebody is chasing, and is no longer the same as the number of
    // packages.
    final waiting = rows.fold(0, (n, r) => n + r.rfq.outstanding.length);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 0, 4),
            child: Text(
              waiting == 0
                  ? 'QUOTE REQUESTS (${rows.length})'
                  : 'QUOTE REQUESTS (${rows.length}) - $waiting UNANSWERED',
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final row in rows)
            _QuoteRequestCard(row: row, estimate: estimate),
        ],
      ),
    );
  }
}

class _QuoteRequestCard extends StatelessWidget {
  final _QuoteRequest row;
  final ProjectEstimate estimate;

  const _QuoteRequestCard({required this.row, required this.estimate});

  /// How long this has been sitting, said the way somebody says it out loud.
  static String _waited(DateTime since, DateTime asOf) {
    final days = asOf.difference(since).inDays;
    if (days <= 0) return 'today';
    if (days == 1) return '1 day';
    if (days < 21) return '$days days';
    return '${(days / 7).floor()} weeks';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.read<AppStateProvider>();
    final muted = theme.colorScheme.onSurfaceVariant;
    final rfq = row.rfq;
    final stage = rfq.stage;
    final package = row.package;
    final winner = provider.project.vendorById(rfq.awardedVendorId);
    final owed = rfq.outstanding.length;
    // Cheapest first — the order a comparison is read in.
    final priced = [
      for (final b in rfq.bids)
        if (b.hasPrice) b,
    ]..sort((a, b) => a.amount.compareTo(b.amount));

    // THE WAIT, on the stages where waiting is the question being asked. An
    // order that went in four months ago is not "119 days out" - it is
    // delivered or it is late, and the blocks below answer that.
    //
    // The date it is measured from differs by stage on purpose: while anybody
    // is still owed an answer the clock runs from the OLDEST unanswered
    // request, because that is the one going stale; once they are all in it
    // runs from the LAST one, because that is when the decision became
    // possible.
    DateTime? oldest(Iterable<DateTime?> dates) {
      DateTime? out;
      for (final d in dates) {
        if (d == null) continue;
        if (out == null || d.isBefore(out)) out = d;
      }
      return out;
    }

    DateTime? newest(Iterable<DateTime?> dates) {
      DateTime? out;
      for (final d in dates) {
        if (d == null) continue;
        if (out == null || d.isAfter(out)) out = d;
      }
      return out;
    }

    final since = switch (stage) {
      RfqStage.out ||
      RfqStage.partial => oldest(rfq.outstanding.map((b) => b.sentOn)),
      RfqStage.quoted => newest(rfq.bids.map((b) => b.quotedOn)),
      _ => null,
    };
    final waited = since == null
        ? ''
        : stage == RfqStage.quoted
        ? 'all in ${_waited(since, today())}, not awarded'
        : 'out ${_waited(since, today())} with '
              '$owed answer${owed == 1 ? '' : 's'} still owed';

    return Card(
      key: ValueKey('timeline_rfq_${rfq.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      // The card wears the package's color, the same one its parts carry on
      // the master list and its order carries below - so the three lists are
      // visibly the same four packages rather than three to cross-reference by
      // name.
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: row.tint.withValues(alpha: 0.85), width: 1.4),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(rfqIcon(stage), size: 18, color: muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        // The WINNER once there is one, with the package it
                        // came off - which is what somebody reading a timeline
                        // after an award is actually looking for.
                        winner == null
                            ? rfq.name
                            : '${winner.name} - ${rfq.name}',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      // The whole story as one sentence, said exactly the way
                      // the package card says it - see [rfqSentence].
                      Text(
                        rfqSentence(
                          rfq,
                          awardedVendorName: winner?.name ?? '',
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(color: muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                VendorRfqChip(
                  rfq: rfq,
                  awardedVendorName: winner?.name ?? '',
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              [
                if (waited.isNotEmpty) waited,
                if (package != null)
                  '${package.lines.length} part'
                      '${package.lines.length == 1 ? '' : 's'} - '
                      '${formatMoney(package.total, estimate.currency)} at the '
                      'job\'s own prices'
                else
                  'nothing on the job is in this package',
              ].join('  ·  '),
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            // THE PRICES, SIDE BY SIDE. The reason this block exists at all
            // is that there is now more than one answer per package, and a
            // timeline that showed a single figure would be picking one of
            // them without saying which. Cheapest first; the winner marked.
            //
            // The paper is one press from each price, which is where somebody
            // reading "why is that one four hundred more" wants it.
            if (priced.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final b in priced)
                    _BidPill(
                      key: ValueKey('timeline_bid_${rfq.id}_${b.vendorId}'),
                      name:
                          provider.project.vendorById(b.vendorId)?.name ??
                          '(removed)',
                      amount: formatMoney(b.amount, estimate.currency),
                      won: rfq.awardedVendorId == b.vendorId,
                      lowest: rfq.lowestBid?.vendorId == b.vendorId,
                      quotePath: b.filePath.trim(),
                      onOpenQuote: b.filePath.trim().isEmpty
                          ? null
                          : () => openVendorQuoteFile(
                              context,
                              provider,
                              stored: b.filePath.trim(),
                              vendorName:
                                  provider.project
                                      .vendorById(b.vendorId)
                                      ?.name ??
                                  'the vendor',
                            ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One vendor's price on a package, as a pill: who, how much, and the quote
/// itself where there is one.
///
/// Small on purpose. Four of these in a row IS the comparison at timeline
/// altitude - the question here is "are these close together or miles apart",
/// and the table that answers "why" lives on the Packages pane.
class _BidPill extends StatelessWidget {
  final String name;
  final String amount;
  final bool won;
  final bool lowest;
  final String quotePath;
  final VoidCallback? onOpenQuote;

  const _BidPill({
    super.key,
    required this.name,
    required this.amount,
    required this.won,
    required this.lowest,
    required this.quotePath,
    this.onOpenQuote,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final ink = won
        ? foregroundOn(theme.colorScheme, theme.cardColor)
        : muted;
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (won)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Icon(Icons.check_circle_outline, size: 14, color: ink),
          ),
        Text(
          '$name  $amount',
          style: theme.textTheme.labelSmall?.copyWith(
            color: ink,
            fontWeight: won ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        // The lowest price is marked even when it did not win - especially
        // then. "We did not take the cheapest" is the decision that gets
        // asked about, and hiding which one it was does not make it go away.
        if (lowest && !won)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              'low',
              style: theme.textTheme.labelSmall?.copyWith(
                color: muted,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        if (quotePath.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Icon(
              quoteDrawableHere(quotePath)
                  ? Icons.picture_as_pdf
                  : Icons.description_outlined,
              size: 14,
              color: muted,
            ),
          ),
      ],
    );
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: won
              ? ink.withValues(alpha: 0.7)
              : theme.dividerColor,
          width: won ? 1.4 : 1,
        ),
      ),
      child: label,
    );
    if (onOpenQuote == null) return chip;
    return Tooltip(
      message: "Open $name's quote",
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onOpenQuote,
        child: chip,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
//  WHAT HAS ALREADY BEEN BOUGHT
// ---------------------------------------------------------------------------
//  Everything else on this pane is a date in the FUTURE: order by the 4th, or
//  the job is late. That is the right shape for planning and it says nothing
//  at all about the half of the job that has already gone out, which on a live
//  project is most of the anxiety - "did the Extron order actually go, and what
//  was on it".
//
//  So the orders that HAVE been placed get a block of their own at the top,
//  before the ones that have not. One row per purchase order: the number, who
//  it went to, when, what it was raised for, how many parts are on it - and the
//  two ways in that were missing entirely, which are the equipment it bought
//  and the order itself as a document.
//
//  IT IS BUILT FROM THE PURCHASE ORDERS, not from the vendor rows. A PO raised
//  from the Deliveries pane, one marked from a vendor card, and one typed onto
//  a single part all end up as the same row - see [ProjectPo] on why the LINK
//  is the number rather than a row id.

/// The purchase orders on the job, newest first, with what each one holds.
///
/// A record rather than a class: it is a row on a summary, it is rebuilt every
/// time the pane is drawn, and nothing stores it.
typedef _PlacedOrder = ({
  ProjectPo po,

  /// Who it went to, resolved: the vendor on the job's list, or whatever was
  /// typed on the PO.
  String vendorName,

  /// The vendor's color, so the row is marked the same way its parts are on
  /// the master list. Null when the PO went somewhere that is not one of the
  /// job's vendors.
  Color? tint,

  /// Part keys bought on it, and how many of those are marked arrived.
  int parts,
  int received,
});

List<_PlacedOrder> _placedOrders(BuildingProject project) {
  final rows = <_PlacedOrder>[];
  for (final po in project.purchaseOrders) {
    final parts = project.partsOnPo(po.number);
    final vendor = po.vendorId.isEmpty ? null : project.vendorById(po.vendorId);
    rows.add((
      po: po,
      vendorName: vendor?.name.trim() ?? po.vendor.trim(),
      // The PACKAGE's color, so a purchase order matches the parts it bought
      // on the master list. A PO typed in outside any package has none, and
      // gets no border rather than a borrowed one.
      tint: () {
        final rfq = project.rfqByPoNumber(po.number);
        return rfq == null ? null : projectRfqColor(rfq);
      }(),
      parts: parts.length,
      received: [
        for (final key in parts)
          if (project.orderForPart(key)?.isReceived == true) key,
      ].length,
    ));
  }
  // Newest first: an order log is read from the top, and what went out this
  // week is what somebody is asking about. A PO with no date on it has not
  // been raised yet as far as the paperwork goes, so it sorts last rather
  // than first.
  rows.sort((a, b) {
    final ad = a.po.issuedOn;
    final bd = b.po.issuedOn;
    if (ad == null && bd == null) return b.po.id.compareTo(a.po.id);
    if (ad == null) return 1;
    if (bd == null) return -1;
    final byDate = bd.compareTo(ad);
    return byDate != 0 ? byDate : b.po.id.compareTo(a.po.id);
  });
  return rows;
}

/// The block of orders that have already gone.
class _PlacedOrders extends StatelessWidget {
  final ProjectEstimate estimate;

  const _PlacedOrders({required this.estimate});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.watch<AppStateProvider>();
    final rows = _placedOrders(provider.project);
    // Nothing has been ordered yet, which is the ordinary state of a job being
    // planned. A heading over an empty box would be one more thing to read.
    if (rows.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 0, 4),
            child: Text(
              'ORDERED (${rows.length})',
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final row in rows)
            _PlacedOrderCard(row: row, estimate: estimate),
        ],
      ),
    );
  }
}

class _PlacedOrderCard extends StatelessWidget {
  final _PlacedOrder row;
  final ProjectEstimate estimate;

  const _PlacedOrderCard({required this.row, required this.estimate});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.read<AppStateProvider>();
    final muted = theme.colorScheme.onSurfaceVariant;
    final po = row.po;
    final tint = row.tint;

    return Card(
      key: ValueKey('timeline_order_${po.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      // The card wears the vendor's color, the same one its parts carry on
      // the master list - so this block and that list are visibly the same
      // four orders rather than two lists to cross-reference by name.
      shape: tint == null
          ? null
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: tint.withValues(alpha: 0.85), width: 1.4),
            ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.receipt_long, size: 18, color: muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        po.number.trim().isEmpty ? 'PO' : po.number.trim(),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        [
                          if (row.vendorName.isNotEmpty) row.vendorName,
                          if (po.issuedOn != null)
                            'ordered ${formatScheduleDate(po.issuedOn!)}',
                          if (po.expectedOn != null)
                            'promised ${formatScheduleDate(po.expectedOn!)}',
                          if (po.amount > 0)
                            formatMoney(po.amount, estimate.currency),
                        ].join('  ·  '),
                        style: theme.textTheme.bodySmall?.copyWith(color: muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              row.parts == 0
                  ? 'Nothing on the job points at this PO yet. Open it to tick '
                        'the equipment it bought.'
                  : '${row.parts} part${row.parts == 1 ? '' : 's'} bought on it '
                        '- ${row.received} marked arrived.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // THE LINK BACK TO THE EQUIPMENT. The whole reason this block
                // is on the timeline rather than only on the Deliveries pane:
                // a PO number that cannot be followed to what it bought is a
                // number, not a record.
                OutlinedButton.icon(
                  key: ValueKey('timeline_order_parts_${po.id}'),
                  icon: const Icon(Icons.playlist_add_check, size: 18),
                  label: Text(
                    row.parts == 0
                        ? 'Put equipment on this PO'
                        : 'Equipment on this PO (${row.parts})',
                  ),
                  onPressed: () => showPoPartsDialog(
                    context,
                    provider: provider,
                    estimate: estimate,
                    po: po,
                  ),
                ),
                PoFileButtons(po: po, provider: provider),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Getting the order dates out of this app and into the calendar that will
/// actually remind somebody.
///
/// The timeline is read by whoever is building the job; the purchase order is
/// raised by somebody who lives in Outlook and will never open this. A date
/// that is not in their calendar is a date that gets missed, so the schedule
/// exports as an ICS: one all-day event per order date, with an alarm a week
/// before. See project_reminders.dart.
class _ReminderBar extends StatelessWidget {
  final ProjectEstimate estimate;
  final ProjectSchedule schedule;

  const _ReminderBar({required this.estimate, required this.schedule});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final theme = Theme.of(context);
    final tracks = provider.project.tracks;
    final dated = schedule.orderDays.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilledButton.tonalIcon(
            key: const ValueKey('timeline_export_ics'),
            icon: const Icon(Icons.event_available, size: 18),
            label: Text(
              dated == 0
                  ? 'Calendar reminders'
                  : 'Calendar reminders ($dated dates)',
            ),
            onPressed: dated == 0
                ? null
                : () => exportOrderReminders(context, provider, estimate),
          ),
          // A purchasing office running the infrastructure order and the tech
          // order as two jobs wants two calendars, not one with both in it.
          for (final t in tracks)
            if (schedule.linesForTrack(t.id).any((l) => l.orderBy != null))
              OutlinedButton.icon(
                key: ValueKey('timeline_export_ics_${t.id}'),
                icon: const Icon(Icons.alt_route, size: 16),
                label: Text('${t.name} only'),
                onPressed: () => exportOrderReminders(
                  context,
                  provider,
                  estimate,
                  trackId: t.id,
                  trackName: t.name,
                ),
              ),
          Text(
            'Imports into Outlook, Gmail or Apple Calendar. Each date reminds '
            '$kReminderLeadDays days ahead.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Writes the order dates out as a calendar file.
///
/// Re-exporting the same project UPDATES the events already imported rather
/// than duplicating them — the uids are stable and the sequence number rises —
/// so moving a deadline and exporting again is a supported thing to do rather
/// than something that leaves two sets of dates in somebody's calendar.
Future<void> exportOrderReminders(
  BuildContext context,
  AppStateProvider provider,
  ProjectEstimate estimate, {
  String trackId = '',
  String trackName = '',
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final export = buildOrderReminders(
    estimate: estimate,
    sequence: provider.nextReminderSequence(),
    trackId: trackId,
  );
  if (export.isEmpty) {
    showTimedSnackBar(
      messenger,
      const SnackBar(
        content: Text(
          'Nothing has an order date yet - set a delivery deadline and some '
          'lead times first.',
        ),
      ),
    );
    return;
  }

  final picked = await saveFileCompat(
    dialogTitle: 'Save the order reminders',
    fileName:
        '${reminderFileStem(provider.project, trackName: trackName)}.ics',
    type: FileType.custom,
    allowedExtensions: const ['ics'],
  );
  if (picked == null) return;
  final target = picked.toLowerCase().endsWith('.ics') ? picked : '$picked.ics';

  try {
    await File(target).writeAsString(export.ics);
  } catch (e) {
    showTimedSnackBar(
      messenger,
      SnackBar(
        content: Text('The calendar could not be written: $e'),
        backgroundColor: snackErrorFillOn(messenger),
      ),
    );
    return;
  }
  if (!context.mounted) return;

  // What could not be scheduled is said out loud rather than left out: a
  // calendar quietly missing the parts nobody has a lead time for reads as a
  // complete schedule, which is the one thing it must not do.
  showSavedFileSnack(
    context,
    provider,
    export.skipped.isEmpty
        ? '${export.events} order date'
              '${export.events == 1 ? '' : 's'}'
        : '${export.events} order date'
              '${export.events == 1 ? '' : 's'} '
              '(${export.skipped.length} part'
              '${export.skipped.length == 1 ? '' : 's'} could not be dated)',
    target,
  );
}

/// Whether this part has been bought, and what the vendor promised.
///
/// Four facts, all of which somebody already has written down: the PO it went
/// out on, the day it went, the date promised, and the day it turned up. This
/// is a record of a decision, not a procurement system.
///
/// THE ORDER DATE IS WHAT COUNTS. A PO number with no date cannot be measured
/// against a deadline, so a part is only treated as bought once there is a day
/// on it — see [PartOrder.isOrdered].
class _OrderBlock extends StatefulWidget {
  final PartOrder order;

  /// The day this part is actually needed, so a promised date landing after it
  /// can be called out here rather than discovered later.
  final DateTime? needBy;

  final ValueChanged<PartOrder> onChanged;

  /// The PO numbers this job already mentions - see
  /// [BuildingProject.poNumbersInUse]. Offered beside the field so a number
  /// that has already been typed on nine other parts is picked rather than
  /// retyped, which is how one PO ends up on a job under three spellings.
  final List<String> poNumbers;

  const _OrderBlock({
    required this.order,
    required this.needBy,
    required this.onChanged,
    this.poNumbers = const [],
  });

  @override
  State<_OrderBlock> createState() => _OrderBlockState();
}

class _OrderBlockState extends State<_OrderBlock> {
  /// Its own controller, built once. A TextEditingController rebuilt on every
  /// keystroke puts the caret back to the start, which is what typing into a
  /// PO number felt like the first time this was written.
  late final TextEditingController _po = TextEditingController(
    text: widget.order.poNumber,
  );

  @override
  void dispose() {
    _po.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final order = widget.order;
    final arrivingLate = order.arrivesLate(widget.needBy);
    final alarm = errorTextOn(theme.colorScheme, theme.cardColor);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              order.isReceived
                  ? Icons.inventory_2
                  : order.isOrdered
                  ? Icons.local_shipping_outlined
                  : Icons.shopping_cart_checkout,
              size: 18,
              color: muted,
            ),
            const SizedBox(width: 8),
            Text('Bought?', style: theme.textTheme.labelMedium),
            const Spacer(),
            // The one-click case. The paperwork usually catches up later, and
            // a record that demands a PO number before it will believe the
            // order went in is one nobody fills in on the day.
            if (!order.isOrdered)
              FilledButton.tonal(
                key: const ValueKey('part_mark_ordered'),
                onPressed: () =>
                    widget.onChanged(order.copyWith(orderedOn: today())),
                child: const Text('Ordered today'),
              )
            else if (!order.isReceived)
              FilledButton.tonal(
                key: const ValueKey('part_mark_received'),
                onPressed: () =>
                    widget.onChanged(order.copyWith(receivedOn: today())),
                child: const Text('Arrived today'),
              )
            else
              TextButton(
                key: const ValueKey('part_clear_received'),
                onPressed: () =>
                    widget.onChanged(order.copyWith(clearReceivedOn: true)),
                child: const Text('Not arrived after all'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('part_po_number'),
                controller: _po,
                decoration: InputDecoration(
                  labelText: 'PO number',
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: widget.poNumbers.isEmpty
                      ? null
                      : PopupMenuButton<String>(
                          key: const ValueKey('part_po_pick'),
                          tooltip: 'Pick a purchase order on the job',
                          icon: const Icon(Icons.arrow_drop_down),
                          itemBuilder: (_) => [
                            for (final n in widget.poNumbers)
                              PopupMenuItem(value: n, child: Text(n)),
                          ],
                          onSelected: (n) {
                            _po.text = n;
                            widget.onChanged(order.copyWith(poNumber: n));
                          },
                        ),
                ),
                onChanged: (v) => widget.onChanged(order.copyWith(poNumber: v)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _DateButton(
                label: 'Ordered',
                value: order.orderedOn,
                buttonKey: const ValueKey('part_ordered_on'),
                onPick: (d) => widget.onChanged(
                  d == null
                      ? order.copyWith(clearOrderedOn: true)
                      : order.copyWith(orderedOn: d),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _DateButton(
                label: 'Vendor promised',
                value: order.expectedOn,
                buttonKey: const ValueKey('part_expected_on'),
                warn: arrivingLate,
                onPick: (d) => widget.onChanged(
                  d == null
                      ? order.copyWith(clearExpectedOn: true)
                      : order.copyWith(expectedOn: d),
                ),
              ),
            ),
          ],
        ),
        if (order.isReceived)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Arrived ${formatScheduleDate(order.receivedOn!)}. This part is '
              'finished with - it is off the order schedule.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          )
        else if (arrivingLate) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Icon(Icons.running_with_errors, size: 16, color: alarm),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'The vendor is promising it AFTER the day it is needed. It '
                  'is bought - but the room will not have it in time.',
                  key: const ValueKey('part_arriving_late'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: alarm,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// What of this part is on site, and how much of that is in a room.
///
/// Nothing when no arrival has been logged against it: a job that does not
/// track deliveries should not grow a line on this dialog saying it has none.
class _DeliveredHere extends StatelessWidget {
  final AppStateProvider provider;
  final String partKey;

  /// How many the job is buying, so 'on site' can be read against something.
  final double ordered;

  const _DeliveredHere({
    required this.provider,
    required this.partKey,
    required this.ordered,
  });

  @override
  Widget build(BuildContext context) {
    final project = provider.project;
    final rows = project.deliveriesForPart(partKey);
    if (rows.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final here = project.deliveredQty(partKey);
    final installed = project.installedQty(partKey);
    final waiting = here - installed;

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.inventory, size: 18, color: muted),
              const SizedBox(width: 8),
              Text('On site', style: theme.textTheme.labelMedium),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [
              '${formatUnits(here)} of ${formatUnits(ordered)} arrived',
              if (installed > 0) '${formatUnits(installed)} installed',
              if (waiting > 0) '${formatUnits(waiting)} not in a room yet',
            ].join('  ·  '),
            key: const ValueKey('part_delivered_summary'),
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          for (final row in rows.take(4))
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                [
                  if (row.deliveredOn != null)
                    formatScheduleDate(row.deliveredOn!),
                  if (formatUnits(row.qty).isNotEmpty)
                    '${formatUnits(row.qty)} units',
                  // The code on the door - 'BSS 103' - the way every other
                  // pane names a room, rather than the config's file stem.
                  row.state == DeliveryState.installed &&
                          provider.projectRoomCode(row.roomId).isNotEmpty
                      ? 'installed in '
                            '${provider.projectRoomCode(row.roomId)}'
                      : row.whereText,
                ].join(' - '),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
          if (rows.length > 4)
            Text(
              '+${rows.length - 4} more on the Deliveries pane',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
        ],
      ),
    );
  }
}

/// A labeled date, picked or cleared.
class _DateButton extends StatelessWidget {
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onPick;
  final Key? buttonKey;
  final bool warn;

  const _DateButton({
    required this.label,
    required this.value,
    required this.onPick,
    this.buttonKey,
    this.warn = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = warn
        ? errorTextOn(theme.colorScheme, theme.cardColor)
        : theme.colorScheme.onSurfaceVariant;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            key: buttonKey,
            onPressed: () async {
              final picked = await showProjectDatePicker(
                context,
                initial: value,
                title: label,
              );
              if (picked == null) return;
              onPick(picked.date);
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(color: ink),
                ),
                Text(
                  value == null ? 'not set' : formatScheduleDate(value!),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: warn ? ink : null,
                    fontWeight: warn ? FontWeight.w600 : null,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (value != null)
          ClearDateButton(
            tooltip: 'Clear $label',
            onPressed: () => onPick(null),
          ),
      ],
    );
  }
}

/// The job's delivery phases, side by side.
///
/// A building is not finished on one date — the conduit and the mounts go in
/// while the walls are open, the racks months later — and until a job says so,
/// every order date is worked back from one deadline that can only be right for
/// one of them. See [ProjectTrack].
class _TrackStrip extends StatelessWidget {
  final ProjectSchedule schedule;
  const _TrackStrip({required this.schedule});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final theme = Theme.of(context);
    final project = provider.project;

    if (project.tracks.isEmpty) {
      // Offered rather than imposed: a job delivered in one go is a real job
      // and should not have to dismiss a structure it does not want.
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'This job delivers on one date. If the infrastructure goes in '
                'before the tech does, split it into phases and each gets its '
                'own delivery date.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              key: const ValueKey('timeline_add_starter_tracks'),
              icon: const Icon(Icons.alt_route, size: 18),
              label: const Text('Split into phases'),
              onPressed: provider.addStarterProjectTracks,
            ),
          ],
        ),
      );
    }

    final byTrack = {
      for (final entry in schedule.byTrack(project))
        entry.track?.id ?? '': entry.parts,
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // HOW THE PHASES ARE ORDERED, and the two dates that can order them.
          // The order is a decision - the work happens in a sequence, which is
          // not always the sequence of the dates - so dragging is the primary
          // way and the sorts are one press that rewrites it.
          if (project.tracks.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.drag_indicator,
                    size: 15,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Drag a phase by its handle to reorder',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 12),
                  TextButton.icon(
                    key: const ValueKey('timeline_sort_delivery'),
                    onPressed: () =>
                        provider.sortProjectTracks(byCompletion: false),
                    icon: const Icon(Icons.event, size: 16),
                    label: const Text('By delivery date'),
                  ),
                  TextButton.icon(
                    key: const ValueKey('timeline_sort_completion'),
                    onPressed: () =>
                        provider.sortProjectTracks(byCompletion: true),
                    icon: const Icon(Icons.flag_outlined, size: 16),
                    label: const Text('By completion date'),
                  ),
                ],
              ),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, track) in project.tracks.indexed)
                _DraggablePhase(
                  index: i,
                  onMove: provider.moveProjectTrack,
                  child: _TrackCard(
                    track: track,
                    parts: byTrack[track.id] ?? const [],
                    asOf: schedule.asOf,
                    dragIndex: project.tracks.length > 1 ? i : null,
                  ),
                ),
              // Not draggable and not a drop target: it is not a phase, it is
              // everything nobody put on one, and it has no place in an order
              // somebody arranged.
              if ((byTrack[''] ?? const []).isNotEmpty)
                _TrackCard(
                  track: null,
                  parts: byTrack['']!,
                  asOf: schedule.asOf,
                ),
              // Whatever this job is actually divided into — "Phase 2",
              // "Furniture", "Owner-furnished".
              ActionChip(
                key: const ValueKey('timeline_add_track'),
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('Add a phase'),
                onPressed: () => _addTrack(context, provider),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _addTrack(
    BuildContext context,
    AppStateProvider provider,
  ) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add a delivery phase'),
        content: SizedBox(
          width: 380,
          child: TextField(
            key: const ValueKey('track_name'),
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Called',
              hintText: 'Phase 2',
              helperText: 'Give it a delivery date once it exists.',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (v) => Navigator.of(ctx).pop(v),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('track_add'),
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (name == null) return;
    provider.addProjectTrack(name);
  }
}

/// One phase card, as something that can be picked up and dropped on another.
///
/// A [Draggable] on a HANDLE rather than on the whole card: the card carries a
/// menu button and a date, and a card that started a drag anywhere on itself
/// would make those two controls a lottery on a trackpad. The whole card is a
/// drop TARGET though - the thing being aimed at is the phase, and asking
/// somebody to hit a 16-pixel handle with a card already in hand is a drop
/// that misses.
class _DraggablePhase extends StatefulWidget {
  final int index;
  final void Function(int from, int to) onMove;
  final Widget child;

  const _DraggablePhase({
    required this.index,
    required this.onMove,
    required this.child,
  });

  @override
  State<_DraggablePhase> createState() => _DraggablePhaseState();
}

class _DraggablePhaseState extends State<_DraggablePhase> {
  /// Whether a phase is hovering over this one, so the card can say where the
  /// drop would land before it lands.
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DragTarget<int>(
      onWillAcceptWithDetails: (d) {
        if (d.data == widget.index) return false;
        setState(() => _over = true);
        return true;
      },
      onLeave: (_) => setState(() => _over = false),
      onAcceptWithDetails: (d) {
        setState(() => _over = false);
        widget.onMove(d.data, widget.index);
      },
      builder: (context, candidate, rejected) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: _over ? theme.colorScheme.primary : Colors.transparent,
            width: 2,
          ),
        ),
        // The card as it is. What STARTS a drag is the handle inside it - see
        // [_TrackCard.dragIndex].
        child: widget.child,
      ),
    );
  }
}

/// One phase: its date, what is on it, and when its first order goes in.
class _TrackCard extends StatelessWidget {
  /// Null for the parts delivered with the job rather than on a phase — they
  /// still have to be shown, or they vanish off the timeline.
  final ProjectTrack? track;
  final List<PartScheduleLine> parts;
  final DateTime asOf;

  /// Where this phase sits in the timeline, when it is one that can be moved.
  /// Null on the "with the job" card and on a job with a single phase, and
  /// then no handle is drawn - a control that cannot do anything is one more
  /// thing to try.
  final int? dragIndex;

  const _TrackCard({
    required this.track,
    required this.parts,
    required this.asOf,
    this.dragIndex,
  });

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final theme = Theme.of(context);
    final t = track;

    DateTime? firstOrder;
    var late = 0;
    for (final p in parts) {
      if (p.status == OrderStatus.late) late++;
      final d = p.orderBy;
      if (d == null) continue;
      if (firstOrder == null || d.isBefore(firstOrder)) firstOrder = d;
    }
    final deadline = t?.deadline ?? provider.project.deliveryDeadline;
    final warn = late > 0;
    final ink = warn
        ? errorTextOn(theme.colorScheme, theme.cardColor)
        : theme.colorScheme.onSurface;

    return SizedBox(
      width: 252,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (dragIndex != null)
                    Draggable<int>(
                      data: dragIndex,
                      dragAnchorStrategy: pointerDragAnchorStrategy,
                      feedback: _DragLabel(name: t?.name ?? ''),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: Tooltip(
                          message: 'Drag to move this phase',
                          child: Icon(
                            Icons.drag_indicator,
                            key: ValueKey('track_drag_${t?.id ?? ''}'),
                            size: 16,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  Icon(
                    t == null ? Icons.work_outline : Icons.alt_route,
                    size: 15,
                    color: ink,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      t?.name ?? 'With the job',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: ink,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (t != null)
                    PopupMenuButton<String>(
                      key: ValueKey('track_menu_${t.id}'),
                      tooltip: 'This phase',
                      padding: EdgeInsets.zero,
                      icon: const Icon(Icons.more_vert, size: 16),
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'date',
                          child: Text('Set the delivery date…'),
                        ),
                        if (t.deadline != null)
                          const PopupMenuItem(
                            value: 'cleardate',
                            child: Text('Use the job deadline'),
                          ),
                        const PopupMenuItem(
                          value: 'done',
                          child: Text('Set the completion date…'),
                        ),
                        if (t.completion != null)
                          const PopupMenuItem(
                            value: 'cleardone',
                            child: Text('Clear the completion date'),
                          ),
                        const PopupMenuItem(
                          value: 'remove',
                          child: Text('Remove this phase'),
                        ),
                      ],
                      onSelected: (v) async {
                        if (v == 'remove') {
                          provider.removeProjectTrack(t.id);
                          return;
                        }
                        if (v == 'cleardate') {
                          provider.setProjectTrackDeadline(t.id, null);
                          return;
                        }
                        if (v == 'cleardone') {
                          provider.setProjectTrackCompletion(t.id, null);
                          return;
                        }
                        if (v == 'done') {
                          final done = await showProjectDatePicker(
                            context,
                            initial: t.completion,
                            title: '${t.name} - finished by',
                          );
                          if (done == null) return;
                          provider.setProjectTrackCompletion(t.id, done.date);
                          return;
                        }
                        final picked = await showProjectDatePicker(
                          context,
                          initial: t.deadline,
                          title: '${t.name} - on site by',
                        );
                        if (picked == null) return;
                        provider.setProjectTrackDeadline(t.id, picked.date);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 2),
              _line(
                theme,
                Icons.event,
                deadline == null
                    ? 'no delivery date'
                    : 'on site ${formatScheduleDate(deadline)}'
                          '${t?.deadline == null ? ' (job)' : ''}',
              ),
              _line(
                theme,
                Icons.play_arrow,
                firstOrder == null
                    ? 'nothing scheduled yet'
                    : 'first order ${formatScheduleDate(firstOrder)}',
              ),
              // The other end of the phase. Only once somebody has committed
              // to one: a line saying "no completion date" on every phase of
              // every job is a line nobody reads.
              if (t?.completion != null)
                _line(
                  theme,
                  Icons.flag_outlined,
                  'finished ${formatScheduleDate(t!.completion!)}',
                ),
              _line(
                theme,
                Icons.inventory_2_outlined,
                '${parts.length} part${parts.length == 1 ? '' : 's'}'
                '${late > 0 ? '  ·  $late late' : ''}',
                color: warn ? ink : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _line(ThemeData theme, IconData icon, String text, {Color? color}) =>
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(
          children: [
            Icon(
              icon,
              size: 12,
              color: color ?? theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: color ?? theme.colorScheme.onSurfaceVariant,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      );
}


// ---------------------------------------------------------------------------
//  THE DATES, ON ONE LINE
// ---------------------------------------------------------------------------
//  Everything else on this tab is a LIST: the order days down the page, a card
//  each, a phase strip across the top. That is the right shape for working
//  FROM - a card is a trip to the purchasing office - and the wrong shape for
//  the question that gets asked first, which is when this job actually
//  happens. Nine cards do not say whether the first order is next week or in
//  March, nor whether the infrastructure phase lands before the walls close,
//  because a list has no distance in it: two dates a fortnight apart and two a
//  year apart are one row apart either way.
//
//  So the same dates are drawn once, in order, on one rail: today, the first
//  order, every order date as a dot, each phase's on-site day, and the day the
//  job is due. NOTHING HERE IS A NEW FACT - every date on it is one of the
//  cards below - which is exactly the point. It is the same schedule seen from
//  far enough away to have a shape.

/// One date the graph points at, the words that go beside it, and what the
/// thing on that date is - shown when its card is tapped.
typedef _DateMark = ({
  DateTime date,
  String label,
  Color color,
  List<String> details,
});

/// A callout's size before the reader's text size is applied, the lanes they
/// stack in, and the gap that counts as clear.
///
/// Constants because the painter and the callouts have to agree to the pixel:
/// a stem drawn to a lane no card is in is a line pointing at nothing.
const double _kMarkWidth = 128;
const double _kMarkHeight = 44;

/// AS MANY LANES AS THE DATES NEED. A fixed ceiling meant that on a
/// six-vendor job, where the RFQ dates cluster in one week, the cards past the
/// last lane were printed over the ones already there - and two dates on the
/// SAME day always were, since no lane is ever clear of one. The rail grows
/// downwards instead: every callout gets a lane to itself, and the card is
/// taller by however many that took.
const double _kMarkGap = 6;

/// How much rail one month label needs to itself before the months thin out.
const double _kMonthLabelWidth = 56;

/// HOW FAR APART THINGS ON THE SAME DAY ARE DRAWN.
///
/// Same date means same x, so the stems up to them were four lines drawn down
/// one pixel: the last one painted covered the rest, and a day carrying an
/// RFQ going out, a package awarded and a phase landing read as one colored
/// line. The stems FAN instead. They still meet the rail on the true date -
/// which is the fact the rail is asserting - and separate on the way up, so
/// every card has its own line in its own color running to it. The cards step
/// across with their stems, which is also what says at a glance that the four
/// of them are one day rather than four days close together.
const double _kSameDayFan = 7;

/// What the rail calls the day the reader is standing on. A string because
/// two places have to agree about it: the mark [_ProjectDateGraphState._marks]
/// adds, and [_ProjectDateGraphState._nextDue], which must not offer 'today'
/// as the next thing coming.
const String _kTodayLabel = 'Today';

/// The whole schedule as one line, above the cards it is made of.
///
/// Hidden rather than empty when there is nothing to draw. A rail with one
/// date on it is not a graph - it is a date with a line through it - so the
/// graph appears once there are two, which is also the first moment the
/// distance between them means anything.
class ProjectDateGraph extends StatefulWidget {
  final ProjectSchedule schedule;
  final BuildingProject project;

  /// What the money on the commitment curve is said in. Passed in rather than
  /// read off the provider, because the rail is drawn in tests that have a
  /// schedule and no application state behind it.
  final String currency;

  const ProjectDateGraph({
    super.key,
    required this.schedule,
    required this.project,
    this.currency = r'$',
  });

  @override
  State<ProjectDateGraph> createState() => _ProjectDateGraphState();
}

/// ============================================================================
///  A RAIL THAT IS SIX YEARS LONG AND HAS TO BE READ BY THE WEEK
/// ============================================================================
///  The rail always fitted the whole job into the width of the card, which is
///  the right default and was for a long time the only thing it did. On a
///  campus refresh that runs three years, one pixel of it is four days: every
///  order date in a fortnight is one dot, the four RFQs that went out in March
///  are one dot, and the question somebody actually has - "does the conduit
///  order go in before or after the walls close" - is a question about a gap
///  narrower than the dot drawn over it.
///
///  So the rail zooms. FITTED IS STILL THE DEFAULT and still the whole job;
///  from there it goes in as far as thirty-two times, at which point three
///  years of rail is about six weeks in the frame, and it scrolls sideways
///  under a bar. See [kTimelineZoomSteps].
///
///  ZOOMING HOLDS THE MIDDLE OF THE FRAME. A zoom that jumped back to January
///  every time would make the arrows useless for the thing they are for, which
///  is looking harder at the fortnight already on screen.
class _ProjectDateGraphState extends State<ProjectDateGraph>
    with TickerProviderStateMixin {
  /// How far in the rail is read at. 1 is the whole job in the frame - see
  /// [kTimelineZoomSteps], which does not go below it.
  double _zoom = kGridZoomNormal;

  final ScrollController _scroll = ScrollController();

  /// The date the 'Take me there' button last ran to, so the card for it can
  /// be lit while the reader is looking at it. Null until somebody presses.
  DateTime? _focus;

  /// THE RAIL DRAWING ITSELF, LEFT TO RIGHT.
  ///
  /// A schedule is read in one direction - today first, the deadline last -
  /// and a rail that arrives complete states all of it at once. Played, the
  /// order of the job is the order it appears in, and the eye is walked to
  /// the far end rather than dropped there.
  ///
  /// ONCE ON ARRIVAL, and again when the dates change: a phase somebody has
  /// just dated animates onto the rail instead of appearing in it. Never on a
  /// scroll or a zoom, which are the reader moving, not the job.
  late final AnimationController _draw;

  /// The pulse under the card 'Take me there' just ran to. Finite - two beats
  /// and out - because a light that never stops blinking is one nobody reads
  /// twice.
  late final AnimationController _flash;

  /// What the rail is currently a picture of. A change here is a change to
  /// the job and worth replaying; anything else is not.
  String _drawn = '';

  bool _started = false;

  ProjectSchedule get schedule => widget.schedule;
  BuildingProject get project => widget.project;

  @override
  void initState() {
    super.initState();
    _draw = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _flash = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Whether to animate at all is a MediaQuery question, and initState is
    // too early to ask one.
    if (_started) return;
    _started = true;
    _drawn = _signature();
    _play();
  }

  @override
  void didUpdateWidget(ProjectDateGraph old) {
    super.didUpdateWidget(old);
    final now = _signature();
    if (now == _drawn) return;
    _drawn = now;
    _play();
  }

  /// The dates the rail is drawn from, as one string.
  String _signature() {
    final b = StringBuffer(formatIsoDate(schedule.asOf));
    for (final day in schedule.orderDays) {
      b.write('|${formatIsoDate(day.date)}');
    }
    for (final track in project.tracks) {
      b.write('|${track.deadline}|${track.completion}');
    }
    b.write('|${schedule.deadline}|${project.rfqs.length}');
    for (final walk in project.walkthroughs) {
      b.write('|w${formatIsoDate(walk.date)}');
    }
    for (final w in project.installWindows) {
      b.write('|${w.id}');
    }
    return b.toString();
  }

  void _play() {
    // Reduce motion means 'show me the schedule', not 'show me a slower one'.
    if (MediaQuery.disableAnimationsOf(context)) {
      _draw.value = 1;
      return;
    }
    _draw.forward(from: 0);
  }

  /// How far out of the sweep something [fraction] along the rail is: 0 until
  /// the playhead reaches it, 1 once it has caught up. Everything is 1 at the
  /// end of the run, so a settled rail is the rail as it always was.
  double _reveal(double fraction) {
    final t = _draw.value;
    if (t >= 1) return 1;
    const lead = 0.55;
    final out = (t - fraction.clamp(0.0, 1.0) * lead) / (1 - lead);
    return Curves.easeOutCubic.transform(out.clamp(0.0, 1.0));
  }

  @override
  void dispose() {
    _scroll.dispose();
    _draw.dispose();
    _flash.dispose();
    super.dispose();
  }

  /// Where the middle of the frame is, as a fraction of the whole rail. What a
  /// zoom is anchored on.
  double _centerFraction() {
    if (!_scroll.hasClients) return 0;
    final view = _scroll.position.viewportDimension;
    final whole = view + _scroll.position.maxScrollExtent;
    if (whole <= 0) return 0;
    return ((_scroll.offset + view / 2) / whole).clamp(0.0, 1.0);
  }

  /// Puts [fraction] of the rail back under the middle of the frame.
  void _centerOn(double fraction) {
    if (!_scroll.hasClients) return;
    final view = _scroll.position.viewportDimension;
    final whole = view + _scroll.position.maxScrollExtent;
    _scroll.jumpTo(
      (fraction * whole - view / 2).clamp(0.0, _scroll.position.maxScrollExtent),
    );
  }

  void _setZoom(double zoom) {
    // Read BEFORE the rail changes width, put back AFTER it has been laid out
    // at the new one.
    final center = _centerFraction();
    setState(() => _zoom = zoom);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _centerOn(center);
    });
  }

  /// THE NEXT THING WITH A DATE ON IT, from today forwards.
  ///
  /// Every mark on the rail except today itself, and every order date as well
  /// - because what somebody has to do next is as often a trip to the
  /// purchasing office as it is a phase landing, and a 'next up' that only
  /// counted the phases would quietly skip the order that has to go in first.
  ///
  /// Null when the whole job is behind: a plan with nothing left in front of
  /// it has no next date, and a box saying so would be a box saying nothing.
  ({DateTime date, List<String> labels, int parts, double cost})? _nextDue(
    List<_DateMark> marks,
  ) {
    final today = schedule.asOf;
    DateTime? best;
    void consider(DateTime date) {
      if (date.isBefore(today)) return;
      if (best == null || date.isBefore(best!)) best = date;
    }

    for (final mark in marks) {
      if (mark.label == _kTodayLabel) continue;
      consider(mark.date);
    }
    for (final day in schedule.orderDays) {
      consider(day.date);
    }
    if (best == null) return null;

    final on = formatIsoDate(best!);
    // EVERYTHING THAT LANDS ON IT, not just the first thing found. The day the
    // conduit order goes in is very often also the day a quote is due back,
    // and a box that named one of them would send somebody to the wrong
    // meeting.
    final labels = <String>[
      for (final mark in marks)
        if (mark.label != _kTodayLabel && formatIsoDate(mark.date) == on)
          mark.label,
    ];
    var parts = 0;
    var cost = 0.0;
    for (final day in schedule.orderDays) {
      if (formatIsoDate(day.date) != on) continue;
      parts += day.parts.length;
      for (final part in day.parts) {
        cost += part.line.total;
      }
    }
    return (date: best!, labels: labels, parts: parts, cost: cost);
  }

  /// THE RAIL, RUN ALONG UNTIL [date] IS IN THE MIDDLE OF THE FRAME.
  ///
  /// FITTED, THE PRESS ZOOMS IN FIRST. With the whole job on screen there is
  /// nothing to scroll, and "take me to it" on a six-year rail means "show me
  /// that fortnight" - not "confirm the date is somewhere in this line".
  ///
  /// IT RUNS RATHER THAN JUMPS because the distance is the information: a
  /// reader who watches eight months go past under the frame has learnt
  /// something a rail that blinked to the right answer would not have told
  /// them. Reduce motion turns it back into a jump.
  void _goToDate(DateTime date, DateTime first, int span) {
    final fraction =
        span <= 0 ? 0.0 : (daysBetween(first, date) / span).clamp(0.0, 1.0);
    final jump = MediaQuery.disableAnimationsOf(context);
    setState(() {
      _focus = date;
      if (_zoom == kGridZoomNormal) _zoom = _closeEnoughZoom(span);
    });
    // The card is lit for as long as the reader is on it; the beat is what
    // says WHICH of the cards now in the frame the button meant.
    if (jump) {
      _flash.value = 0;
    } else {
      _flash.forward(from: 0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final view = _scroll.position.viewportDimension;
      final whole = view + _scroll.position.maxScrollExtent;
      final to = (fraction * whole - view / 2)
          .clamp(0.0, _scroll.position.maxScrollExtent);
      if (jump) {
        _scroll.jumpTo(to);
      } else {
        _scroll.animateTo(
          to,
          duration: const Duration(milliseconds: 520),
          curve: Curves.easeInOutCubic,
        );
      }
    });
  }

  /// The step that puts about a season in the frame, which is the reading
  /// 'what is next' is asked at. A job already short enough stays fitted.
  static double _closeEnoughZoom(int span) {
    if (span <= 120) return kGridZoomNormal;
    for (final step in kTimelineZoomSteps) {
      if (span / step <= 120) return step;
    }
    return kTimelineZoomSteps.last;
  }

  /// The whole job back in the frame, from wherever somebody had got to.
  void _fitAll() {
    _flash.stop();
    setState(() {
      _zoom = kGridZoomNormal;
      _focus = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  /// The dates worth a label. Order days are on the rail as dots - there can
  /// be thirty of them and a name on each is a graph nobody can read - so what
  /// gets named is the handful somebody actually diarizes.
  List<String> _trackDetails(ProjectTrack track) => [
    if (track.deadline != null)
      'On site by ${formatScheduleDate(track.deadline!)}',
    if (track.completion != null)
      'Finished by ${formatScheduleDate(track.completion!)}',
    if (track.notes.trim().isNotEmpty) track.notes.trim(),
  ];

  List<String> _rfqDetails(ProjectRfq rfq) {
    final winner = project.vendorById(rfq.awardedVendorId);
    return [
      '${rfq.stage.label}${winner == null ? '' : ' to ${winner.name}'}',
      for (final b in rfq.bids)
        [
          project.vendorById(b.vendorId)?.name ?? 'A vendor',
          if (b.sentOn != null) 'sent ${formatScheduleDate(b.sentOn!)}',
          if (b.quotedOn != null) 'quoted ${formatScheduleDate(b.quotedOn!)}',
          if (b.amount > 0) formatMoney(b.amount, widget.currency),
        ].join(' · '),
    ];
  }

  /// EVERYTHING ON ONE DAY, from tapping any card on it: what each thing is,
  /// and the parts that have to be ordered that day. The card says a name and
  /// a date; this says what the name is.
  Future<void> _showDay(BuildContext context, DateTime day) {
    final key = formatIsoDate(day);
    final marks = [
      for (final m in _marks(context))
        if (formatIsoDate(m.date) == key && m.label != _kTodayLabel) m,
    ];
    final orders = [
      for (final l in schedule.lines)
        if (l.orderBy != null &&
            formatIsoDate(l.orderBy!) == key &&
            !l.isBought)
          l,
    ];
    return showDialog<void>(
      context: context,
      builder: (_) => _DayDialog(day: day, marks: marks, orders: orders),
    );
  }

  List<_DateMark> _marks(BuildContext context) {
    final theme = Theme.of(context);
    final out = <_DateMark>[
      (
        date: schedule.asOf,
        label: _kTodayLabel,
        color: theme.colorScheme.onSurfaceVariant,
        details: const <String>[],
      ),
    ];

    // The day the job starts, as opposed to the day it is due. Colored by
    // what that order actually is: a first order already behind is the whole
    // reading, and a rail that drew it in the same ink as the rest would bury
    // it.
    final firstOrder = schedule.firstOrderDate;
    if (firstOrder != null) {
      out.add((
        date: firstOrder,
        label: 'First order',
        color: orderStatusColor(
          context,
          schedule.lateCount > 0
              ? OrderStatus.late
              : schedule.dueSoonCount > 0
                  ? OrderStatus.dueSoon
                  : OrderStatus.onTrack,
        ),
        details: [
          'The earliest day a part on this job has to be ordered by.',
          if (schedule.lateCount > 0)
            '${schedule.lateCount} part${schedule.lateCount == 1 ? ' is' : 's are'} '
                'already late to order.',
        ],
      ));
    }

    // THE PHASES, each on its own day. The reading this graph exists for: the
    // infrastructure going in months before the tech, and whether the two
    // actually line up with when the walls close.
    for (final track in project.tracks) {
      final deadline = track.deadline;
      if (deadline != null) {
        out.add((
          date: deadline,
          label: '${track.name} on site',
          color: theme.colorScheme.tertiary,
          details: _trackDetails(track),
        ));
      }
      final done = track.completion;
      if (done != null) {
        out.add((
          date: done,
          label: '${track.name} finished',
          color: theme.colorScheme.primary,
          details: _trackDetails(track),
        ));
      }
    }

    // Each walkthrough of the building, on the day it was (or will be).
    for (final walk in project.walkthroughs) {
      out.add((
        date: walk.date,
        label: 'Walkthrough',
        color: theme.colorScheme.secondary,
        details: [
          if (walk.by.trim().isNotEmpty) 'By ${walk.by.trim()}',
          if (walk.notes.trim().isNotEmpty) walk.notes.trim(),
        ],
      ));
    }

    final deadline = schedule.deadline;
    if (deadline != null) {
      out.add((
        date: deadline,
        label: 'Delivery deadline',
        color: schedule.lateCount > 0
            ? errorTextOn(theme.colorScheme, theme.cardColor)
            : theme.colorScheme.primary,
        details: [
          'Everything on the job is due on site by this day.',
          '${schedule.toBuyLines.length} of ${schedule.lines.length} parts '
              'still to order; ${schedule.receivedCount} arrived.',
        ],
      ));
    }

    // WHERE EACH PACKAGE HAS GOT TO, ON THE SAME RAIL AS EVERYTHING ELSE.
    //
    // A quote request is a date somebody is waiting on, and the block below
    // reads it as a list - which has the failing every list on this pane has:
    // no distance in it. "The Extron quotes came in on the 11th and the
    // conduit order goes in on the 14th" is three days or three months apart
    // depending on the year, and the list says the same thing either way.
    //
    // ONE MARK PER PACKAGE, on its LATEST date, because that is where the
    // package actually is - the same reading the QUOTE REQUESTS block gives.
    // A mark per BID would be four cards on one week saying what one card
    // says, and the rail is the one place on this pane with no room for it.
    //
    // IN THE PACKAGE'S OWN COLOR, the one its parts carry on the master list
    // and its order carries below. The callout draws the color as a fill at
    // 12% behind text in onSurface, so it is a second way to read the rail and
    // never the only one - the words say which package it is too.
    for (final rfq in project.rfqs) {
      final tint = projectRfqColor(rfq);
      final name = rfq.name;
      switch (rfq.stage) {
        case RfqStage.draft:
          break;
        case RfqStage.out:
        case RfqStage.partial:
          final sent = [
            for (final b in rfq.bids)
              if (b.sentOn != null) b.sentOn!,
          ];
          if (sent.isNotEmpty) {
            final first = sent.reduce((a, b) => a.isBefore(b) ? a : b);
            final n = rfq.bids.where((b) => b.isSent).length;
            out.add((
              date: first,
              label: '$name out to $n',
              color: tint,
              details: _rfqDetails(rfq),
            ));
          }
        case RfqStage.quoted:
          // The LAST quote in, because that is the day the decision became
          // possible - which is what a rail reader is measuring from.
          final back = [
            for (final b in rfq.bids)
              if (b.quotedOn != null) b.quotedOn!,
          ];
          if (back.isNotEmpty) {
            out.add((
              date: back.reduce((a, b) => a.isAfter(b) ? a : b),
              label: '$name quoted',
              color: tint,
              details: _rfqDetails(rfq),
            ));
          }
        case RfqStage.awarded:
          // An awarded package without a date is one somebody typed a PO
          // number against - real, and not a point on a calendar.
          final on = rfq.awardedOn;
          if (on != null) {
            out.add((
              date: on,
              label: '$name awarded',
              color: tint,
              details: _rfqDetails(rfq),
            ));
          }
      }
    }

    // Install windows picked off the class schedule, one card per room per
    // day - see install_window_finder.dart.
    for (final w in project.installWindows) {
      out.add((
        date: w.day,
        label: 'Maintenance - ${w.roomCode}',
        // The finder's free-time green.
        color: theme.brightness == Brightness.dark
            ? Colors.greenAccent
            : Colors.green[800]!,
        details: [
          w.roomLabel.trim().isEmpty ? w.roomCode : w.roomLabel.trim(),
          w.timeLabel,
          if (w.notes.trim().isNotEmpty) w.notes.trim(),
        ],
      ));
    }

    // To-dos that have a due date and are not done: a date somebody has
    // committed to belongs on the same line as the rest of them.
    for (final todo in project.todos) {
      final due = todo.due;
      if (due == null || !todo.isOpen) continue;
      final text = todo.text.trim().replaceAll(RegExp(r'\s+'), ' ');
      out.add((
        date: due,
        label: 'To do - '
            '${text.length > 48 ? '${text.substring(0, 47)}...' : text}',
        color: theme.brightness == Brightness.dark
            ? Colors.orangeAccent
            : Colors.orange[900]!,
        details: [
          // The whole of it: the card cuts it at 48 characters.
          todo.text.trim(),
          if (todo.scopeLabel.trim().isNotEmpty) todo.scopeLabel.trim(),
        ],
      ));
    }

    // The same date under the same name twice is one card, not two on top of
    // each other.
    final seen = <String>{};
    return [
      for (final mark in out)
        if (seen.add('${formatIsoDate(mark.date)}|${mark.label}')) mark,
    ]..sort((a, b) => a.date.compareTo(b.date));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final marks = _marks(context);
    final days = schedule.orderDays;

    var first = schedule.asOf;
    var last = schedule.asOf;
    for (final date in [
      for (final m in marks) m.date,
      for (final d in days) d.date,
    ]) {
      if (date.isBefore(first)) first = date;
      if (date.isAfter(last)) last = date;
    }
    final span = daysBetween(first, last);
    if (span <= 0 || marks.length < 2) return const SizedBox.shrink();
    final nextDue = _nextDue(marks);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Card(
        key: const ValueKey('timeline_date_graph'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'THE DATES',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${formatScheduleDate(first)}  to  '
                      '${formatScheduleDate(last)}'
                      '${days.isEmpty ? '' : '  ·  ${days.length} order '
                          'date${days.length == 1 ? '' : 's'}'}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  // The run again, for somebody who arrived mid-sweep or
                  // wants the order of the job put back in front of them.
                  IconButton(
                    key: const ValueKey('timeline_graph_replay'),
                    onPressed: _play,
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    tooltip: 'Run the dates through again',
                    icon: const Icon(Icons.replay),
                  ),
                  // HOW FAR IN THE RAIL IS READ AT, said as a stretch of time
                  // rather than as a multiplier: '6 weeks' is the number
                  // somebody wants off a calendar, and '800%' is the number
                  // they would have to divide the job by to get it.
                  GridZoomControls(
                    keyPrefix: 'timeline_graph',
                    zoom: _zoom,
                    steps: kTimelineZoomSteps,
                    levelLabel: _spanLabel(span, _zoom),
                    zoomOutTooltip: 'A longer stretch of the job in the frame',
                    zoomInTooltip: 'A shorter stretch, read closer',
                    fitted: _zoom == kGridZoomNormal,
                    onFit: _fitAll,
                    onChanged: _setZoom,
                  ),
                ],
              ),
              // WHAT IS COMING, IN THE BIGGEST TYPE ON THE CARD.
              //
              // The rail says everything at once, which is what it is for and
              // also its one weakness: the date somebody has to act on this
              // week is the same size as the phase that lands in 2029. So the
              // next one is lifted off the rail and printed - and the button
              // beside it runs the rail along to it, because a date read in a
              // box and then hunted for in a line is a date read twice.
              if (nextDue != null) ...[
                const SizedBox(height: 8),
                _NextDueBox(
                  next: nextDue,
                  asOf: schedule.asOf,
                  onGo: () => _goToDate(nextDue.date, first, span),
                ),
              ],
              const SizedBox(height: 6),
              // THE RAIL SCROLLS ONCE IT IS LONGER THAN THE CARD. Fitted it
              // never is, and the bar stays out of the way; zoomed it is the
              // only way to reach March, so the bar is always shown rather
              // than fading in on a gesture nobody made yet.
              LayoutBuilder(
                builder: (context, box) {
                  final plotWidth = box.maxWidth * _zoom;
                  final plot = _plot(
                    context,
                    width: plotWidth,
                    marks: marks,
                    first: first,
                    span: span,
                  );
                  if (_zoom == kGridZoomNormal) return plot;
                  // The bar is drawn here, UNDER the dates, off the scroll
                  // itself - not a Scrollbar over the rail. On an iPhone that
                  // one was left painted where the rail's bottom had been
                  // before Take me there zoomed it, halfway up the cards.
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SingleChildScrollView(
                        controller: _scroll,
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(width: plotWidth, child: plot),
                      ),
                      const SizedBox(height: 4),
                      _RailThumb(
                        key: const ValueKey('timeline_rail_thumb'),
                        controller: _scroll,
                      ),
                    ],
                  );
                },
              ),
              // WHAT IT COMES TO, AND BY WHEN. The rail above says which days
              // matter; this says how much money each of them commits, and is
              // the one thing on the card that can be asked a question - hover
              // any point and it names the parts on that date. See
              // [HoverLineChart].
              ..._commitmentCurve(context, first, span),
            ],
          ),
        ),
      ),
    );
  }

  /// The money the job has to have committed by each order date, as a line
  /// with a readout on it.
  ///
  /// CUMULATIVE rather than per-day, because the question purchasing is
  /// actually asked is "how much has to be spent by March" - a per-day chart
  /// answers a question about one trip, and the trips are already the cards
  /// below. The per-day figure is in the readout, where it costs nothing.
  ///
  /// Nothing is drawn at all under two order dates, or when nothing on the job
  /// is priced: a flat line at zero is a chart that says the job is free.
  List<Widget> _commitmentCurve(BuildContext context, DateTime first, int span) {
    final theme = Theme.of(context);
    final days = schedule.orderDays;
    if (days.length < 2) return const [];

    final currency = widget.currency;
    final points = <HoverPoint>[];
    var running = 0.0;
    for (final day in days) {
      var spend = 0.0;
      for (final part in day.parts) {
        spend += part.line.total;
      }
      running += spend;
      final worst =
          day.parts.map((p) => p.status).reduce((a, b) => a.index < b.index ? a : b);
      points.add(HoverPoint(
        x: daysBetween(first, day.date).toDouble(),
        y: running,
        axisLabel: formatScheduleDate(day.date),
        title: '${formatScheduleDate(day.date)}  ·  ${kOrderStatusLabels[worst] ?? ''}',
        color: orderStatusColor(context, worst),
        rows: [
          (
            label: 'Parts to order',
            value: '${day.parts.length}',
          ),
          if (spend > 0)
            (label: 'That day', value: formatMoney(spend, currency)),
          (label: 'Committed by then', value: formatMoney(running, currency)),
          // THE PARTS THEMSELVES, up to a readout's worth. This is the whole
          // reason to hover: 'what is the spike in March' is answered by the
          // names, not by the figure.
          for (final part in day.parts.take(6))
            (
              label: '· ${part.line.description.isEmpty ? part.line.model : part.line.description}',
              value: trimNumber(part.line.qty),
            ),
          if (day.parts.length > 6)
            (label: '· and ${day.parts.length - 6} more', value: ''),
        ],
      ));
    }
    if (running <= 0) return const [];

    return [
      const SizedBox(height: 10),
      Text(
        'WHAT HAS TO BE COMMITTED, AND BY WHEN',
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.bold,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 4),
      HoverLineChart(
        key: const ValueKey('timeline_commitment_chart'),
        points: points,
        lineColor: theme.colorScheme.primary,
        formatY: (v) => shortMoney(v, currency),
        markerX: daysBetween(first, schedule.asOf).toDouble(),
        markerXLabel: _kTodayLabel,
        height: 200,
      ),
    ];
  }

  /// HOW MUCH OF THE JOB IS IN FRONT OF SOMEBODY, in the unit they would say
  /// it in. Kept to four characters or so, because it sits in a fixed box
  /// between two arrows that must not shuffle sideways as it changes.
  static String _spanLabel(int span, double zoom) {
    final days = (span / zoom).round();
    if (days <= 0) return '1 d';
    if (days < 21) return '$days d';
    if (days < 120) return '${(days / 7).round()} wk';
    if (days < 730) return '${(days / 30.44).round()} mo';
    final years = days / 365.25;
    return '${years.toStringAsFixed(years < 10 ? 1 : 0)} yr';
  }

  /// The rail and everything on it, at the height this particular job needs.
  ///
  /// SIZED FROM WHAT IT HOLDS rather than from the worst case. A job with a
  /// deadline and one order date needs one lane of cards; reserving three on
  /// every job would put two empty lanes of white above the commonest rail
  /// there is, at the top of a tab whose first screen is the point.
  Widget _plot(
    BuildContext context, {
    required double width,
    required List<_DateMark> marks,
    required DateTime first,
    required int span,
  }) {
    final theme = Theme.of(context);
    final markWidth = gridMetric(context, _kMarkWidth);
    final markHeight = gridMetric(context, _kMarkHeight);
    final lane = markHeight + _kMarkGap;

    // The rail stops short of both edges, so a dot on the last day is a dot on
    // the rail rather than half a dot over the border.
    const pad = 10.0;
    final plot = (width - pad * 2).clamp(1.0, double.infinity);
    double xOf(DateTime date) =>
        pad + (daysBetween(first, date) / span).clamp(0.0, 1.0) * plot;

    // WHICH LANE EACH CALLOUT SITS IN, worked out left to right: a card takes
    // the first lane whose last card has already finished, so two dates a week
    // apart stack instead of printing over each other. Lane 0 ends up nearest
    // the rail, which is where the commonest case - a rail that needs one lane
    // - should be.
    //
    // NOTHING OVERLAPS. When every lane so far is still occupied - a cluster
    // of RFQs in one week, or several dates on the same day - a new lane is
    // opened rather than a card dropped on top of another, and the plot is
    // that much taller.
    // SEVERAL THINGS ON ONE DAY, EACH VISIBLE - see [_kSameDayFan]. Counted
    // first so the fan can be centered on the true date: a day with one thing
    // on it must not move, and a day with three must not drift right.
    final perDay = <String, int>{};
    for (final mark in marks) {
      final on = formatIsoDate(mark.date);
      perDay[on] = (perDay[on] ?? 0) + 1;
    }
    final placedToday = <String, int>{};

    final used = <double>[];
    final placed =
        <({_DateMark mark, double left, double stemX, int lane})>[];
    for (final mark in marks) {
      final on = formatIsoDate(mark.date);
      final sharing = perDay[on]!;
      final nth = placedToday[on] = (placedToday[on] ?? -1) + 1;
      final fan = sharing < 2 ? 0.0 : (nth - (sharing - 1) / 2) * _kSameDayFan;

      final left = (xOf(mark.date) + fan - markWidth / 2)
          .clamp(0.0, (width - markWidth).clamp(0.0, width));
      var slot = used.indexWhere((end) => end < left - _kMarkGap);
      if (slot < 0) {
        slot = used.length;
        used.add(0);
      }
      used[slot] = left + markWidth;
      placed.add((
        mark: mark,
        left: left,
        // Where the stem ENDS. It still starts on the rail at the true date.
        stemX: (xOf(mark.date) + fan).clamp(pad, pad + plot),
        lane: slot,
      ));
    }

    final lanes = placed.fold<int>(1, (m, p) => p.lane + 1 > m ? p.lane + 1 : m);
    // Lane 0 nearest the rail, counting up from it.
    double topOf(int slot) => (lanes - 1 - slot) * lane;
    final railY = lanes * lane + 2;
    final ticks = _monthTicks(first, span, plot, xOf);

    // Where along the rail a thing sits, which is what paces it onto the
    // screen: the sweep runs in the direction the job does.
    double alongOf(double x) =>
        plot <= 0 ? 0 : ((x - pad) / plot).clamp(0.0, 1.0);

    return SizedBox(
      height: railY + gridMetric(context, 26),
      child: AnimatedBuilder(
        animation: Listenable.merge([_draw, _flash]),
        builder: (context, _) {
          // The playhead leads the reveal: the rail is already at March while
          // February's cards are still settling in behind it.
          final head = (_draw.value / 0.55).clamp(0.0, 1.0);
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _DateGraphPainter(
                    railY: railY,
                    startX: pad,
                    endX: pad + plot,
                    todayX: xOf(schedule.asOf),
                    axis: theme.colorScheme.outlineVariant,
                    gone: theme.colorScheme.onSurfaceVariant
                        .withValues(alpha: 0.45),
                    today: theme.colorScheme.onSurfaceVariant,
                    ground: theme.cardColor,
                    head: head,
                    todayAt: _reveal(alongOf(xOf(schedule.asOf))),
                    phase: _draw.value,
                    dots: [
                      for (final day in schedule.orderDays)
                        (
                          x: xOf(day.date),
                          color: orderStatusColor(
                            context,
                            day.parts
                                .map((p) => p.status)
                                .reduce((a, b) => a.index < b.index ? a : b),
                          ),
                          at: _reveal(alongOf(xOf(day.date))),
                        ),
                    ],
                    stems: [
                      for (final p in placed)
                        (
                          x: xOf(p.mark.date),
                          topX: p.stemX,
                          top: topOf(p.lane) + markHeight,
                          color: p.mark.color,
                          at: _reveal(alongOf(xOf(p.mark.date))),
                        ),
                    ],
                    ticks: [for (final t in ticks) t.x],
                  ),
                ),
              ),
              // The months under the rail. What turns a row of dots into a
              // distance: without them the gap between two dates is a gap,
              // and with them it is three months.
              for (final tick in ticks)
                Positioned(
                  top: railY + 6,
                  left: tick.x - _kMonthLabelWidth / 2,
                  width: _kMonthLabelWidth,
                  child: Opacity(
                    opacity: _reveal(alongOf(tick.x)),
                    child: Text(
                      tick.label,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              for (final p in placed)
                _placedCallout(
                  p,
                  at: _reveal(alongOf(xOf(p.mark.date))),
                  top: topOf(p.lane),
                  markWidth: markWidth,
                  markHeight: markHeight,
                ),
            ],
          );
        },
      ),
    );
  }

  /// One callout, in the state this frame of the sweep has it in.
  ///
  /// UP ONTO ITS STEM rather than in from nowhere: the card arrives from the
  /// date it belongs to, which is the one direction that says anything.
  Widget _placedCallout(
    ({_DateMark mark, double left, double stemX, int lane}) p, {
    required double at,
    required double top,
    required double markWidth,
    required double markHeight,
  }) {
    final lit = _focus != null &&
        formatIsoDate(_focus!) == formatIsoDate(p.mark.date);
    return Positioned(
      top: top,
      left: p.left,
      width: markWidth,
      height: markHeight,
      child: Opacity(
        opacity: at,
        child: Transform.translate(
          offset: Offset(0, (1 - at) * 12),
          child: Transform.scale(
            scale: 0.92 + 0.08 * at,
            alignment: Alignment.bottomCenter,
            child: _DateCallout(
              markKey: ValueKey('timeline_date_mark_${p.mark.label}'),
              onTap: () => _showDay(context, p.mark.date),
              label: p.mark.label,
              date: p.mark.date,
              color: p.mark.color,
              // Lit while the reader is looking at where the button took
              // them, so the box above and the card on the rail are visibly
              // the same date.
              focused: lit,
              // Two beats on arrival, and only under the card the button
              // actually meant.
              beat: lit ? _flash.value : 0,
            ),
          ),
        ),
      ),
    );
  }

  /// A tick on the first of every nth month, thinned until each label has
  /// [_kMonthLabelWidth] of rail to itself. Months printed over each other are
  /// worse than no months at all.
  List<({double x, String label})> _monthTicks(
    DateTime first,
    int span,
    double plot,
    double Function(DateTime) xOf,
  ) {
    final last = addDays(first, span);
    final months =
        (last.year - first.year) * 12 + (last.month - first.month) + 1;
    final room = (plot / _kMonthLabelWidth).floor().clamp(1, 24);
    final step = (months / room).ceil().clamp(1, 120);

    final out = <({double x, String label})>[];
    // The first of the month the rail starts in is behind the rail; the tick
    // goes on the next one.
    var when = DateTime(first.year, first.month);
    if (when.isBefore(first)) when = DateTime(first.year, first.month + 1);
    while (!when.isAfter(last)) {
      out.add((
        x: xOf(when),
        // The year only where it changes: 'Jan 2026' on every tick is four
        // characters repeated the width of the page.
        label: out.isEmpty || when.month == 1
            ? '${formatScheduleMonth(when)} ${when.year}'
            : formatScheduleMonth(when),
      ));
      when = DateTime(when.year, when.month + step);
    }
    return out;
  }
}

/// WHAT IS COMING, IN THE BIGGEST TYPE ON THE CARD.
///
/// The rail's own weakness, said plainly: everything on it is drawn the same
/// size, so the order that has to go in on Thursday looks exactly like the
/// phase that lands in 2029. This is the one date somebody has to do something
/// about, printed large, with everything that shares the day named under it.
///
/// AND A BUTTON TO GO THERE. A date read in a box and then hunted for in a
/// six-year line is a date read twice; the button runs the rail along until
/// the card for it is in the middle of the frame - zooming in first when the
/// whole job is still fitted, because at that reading the fortnight in
/// question is four pixels wide.
class _NextDueBox extends StatelessWidget {
  final ({DateTime date, List<String> labels, int parts, double cost}) next;
  final DateTime asOf;
  final VoidCallback onGo;

  const _NextDueBox({
    required this.next,
    required this.asOf,
    required this.onGo,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final days = daysBetween(asOf, next.date);
    // COLORED THE WAY THE REST OF THE TAB COLORS A DEADLINE, so the box agrees
    // with the dots on the rail under it rather than inventing a third scheme.
    final tint = orderStatusColor(
      context,
      days <= 0
          ? OrderStatus.late
          : days <= kOrderDueSoonDays
              ? OrderStatus.dueSoon
              : OrderStatus.onTrack,
    );

    final what = <String>[
      ...next.labels,
      if (next.parts > 0)
        '${next.parts} part${next.parts == 1 ? '' : 's'} to order',
    ];

    // Reduce motion means 'show me the date', not 'show me it arriving'.
    final still = MediaQuery.disableAnimationsOf(context);

    return AnimatedContainer(
      key: const ValueKey('timeline_next_due'),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        // Weighted towards the rule it carries, so the box leans on the color
        // that says how urgent it is rather than sitting in a flat panel of
        // it. Late, due soon and on track look different across the whole
        // width now, not only at the left edge.
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            tint.withValues(alpha: 0.16),
            tint.withValues(alpha: 0.04),
          ],
        ),
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: tint, width: 4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'NEXT UP',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                // THE DATE ITSELF, LARGE. The whole reason for the box.
                //
                // SWAPPED RATHER THAN REPLACED. Dating a phase or placing an
                // order moves what is next, and a figure that changed between
                // two frames is a figure nobody noticed changing.
                AnimatedSwitcher(
                  duration: Duration(milliseconds: still ? 0 : 300),
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween(
                        begin: const Offset(0, 0.35),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  ),
                  child: Text(
                    formatScheduleDate(next.date),
                    key: ValueKey(formatIsoDate(next.date)),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                // How far off, in the words somebody would say it in. The
                // date alone is a fact; the gap is the thing that decides
                // whether it matters this week.
                //
                // COUNTED UP TO rather than printed: the run is short, and it
                // is what draws the eye to the one number on the card that
                // changes every morning.
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: days.toDouble()),
                  duration: Duration(milliseconds: still ? 0 : 520),
                  curve: Curves.easeOutCubic,
                  builder: (context, run, _) {
                    // The WORDS come off the real gap and only the figure is
                    // counted, so the line never empties and shoves the card
                    // about on its way to the answer.
                    final n = run.round();
                    return Text(
                      days == 0
                          ? 'Today'
                          : days < 0
                              ? '${-n} day${n == -1 ? '' : 's'} ago'
                              : 'in $n day${n == 1 ? '' : 's'}',
                      style: theme.textTheme.titleSmall?.copyWith(color: tint),
                    );
                  },
                ),
                if (what.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    what.join('  ·  '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (next.cost > 0)
                  Text(
                    '${formatMoney(next.cost)} to commit',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          FilledButton.tonalIcon(
            key: const ValueKey('timeline_next_due_go'),
            onPressed: onGo,
            icon: const Icon(Icons.my_location, size: 18),
            label: const Text('Take me there'),
          ),
        ],
      ),
    );
  }
}

/// One named date, as it sits over the rail.
class _DateCallout extends StatelessWidget {
  final Key markKey;
  final String label;
  final DateTime date;
  final Color color;

  /// True when this is the date the reader was just taken to.
  final bool focused;

  /// How far through the arrival beat this card is, 0 to 1. Only ever nonzero
  /// on the card 'Take me there' just ran to.
  final double beat;

  /// Shows what is on this date.
  final VoidCallback? onTap;

  const _DateCallout({
    required this.markKey,
    required this.label,
    required this.date,
    required this.color,
    this.focused = false,
    this.beat = 0,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // TWO BEATS, FADING OUT. A sine that dies with the run, so the card
    // finishes at exactly the lit state it will sit in - no snap at the end.
    final glow = beat <= 0 || beat >= 1
        ? 0.0
        : math.sin(beat * math.pi * 4).abs() * (1 - beat);
    final fill = (focused ? 0.24 : 0.12) + 0.16 * glow;

    return Tooltip(
      message:
          '$label  ·  ${formatScheduleDate(date)}'
          '${onTap == null ? '' : '\nTap to see what is on this day.'}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: MouseRegion(
          cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
          child: Transform.scale(
            scale: 1 + 0.05 * glow,
            child: Container(
              key: markKey,
              padding: const EdgeInsets.fromLTRB(6, 3, 6, 3),
              decoration: BoxDecoration(
                // A wash that fades to the right, so a lane of cards reads as
                // cards rather than as a row of colored blocks.
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    color.withValues(alpha: fill),
                    color.withValues(alpha: fill * 0.3),
                  ],
                ),
                borderRadius: BorderRadius.circular(5),
                // The color is a second way to read the rail, never the only one -
                // this tab gets printed and photographed. The words say it too.
                //
                // Lit, the card is ringed rather than given a heavier left edge: a
                // rounded box can only carry a border of ONE color, so a thick left
                // rule and three thin sides is not a border Flutter will paint.
                border: focused
                    ? Border.fromBorderSide(BorderSide(color: color, width: 2))
                    : Border(left: BorderSide(color: color, width: 2.5)),
                boxShadow: glow <= 0
                    ? null
                    : [
                        BoxShadow(
                          color: color.withValues(alpha: 0.45 * glow),
                          blurRadius: 6 + 10 * glow,
                        ),
                      ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  Text(
                    formatScheduleDate(date),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What is on one day of the rail - see [_ProjectDateGraphState._showDay].
class _DayDialog extends StatelessWidget {
  final DateTime day;
  final List<_DateMark> marks;
  final List<PartScheduleLine> orders;

  const _DayDialog({
    required this.day,
    required this.marks,
    required this.orders,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    Widget entry(Color color, String title, List<String> lines) => Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(10, 6, 8, 6),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: color, width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleSmall),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                line,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
        ],
      ),
    );

    return AlertDialog(
      key: const ValueKey('timeline_day_dialog'),
      title: Text(formatScheduleDate(day)),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final m in marks) entry(m.color, m.label, m.details),
              if (orders.isNotEmpty)
                entry(
                  orderStatusColor(context, orders.first.status),
                  'Order by this day: ${orders.length} '
                  'part${orders.length == 1 ? '' : 's'}',
                  [
                    for (final o in orders)
                      '${trimNumber(o.line.qty)} × ${o.line.description}'
                          '${o.line.partNumber.trim().isEmpty ? '' : ' (${o.line.partNumber.trim()})'}',
                  ],
                ),
              if (marks.isEmpty && orders.isEmpty)
                Text(
                  'Nothing else is on this day.',
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

/// The rail, the days already gone, the order dates on it, and the stems up to
/// the cards.
///
/// EVERYTHING IS DRAWN AT A REVEAL. The sweep runs left to right - see
/// [_ProjectDateGraphState._draw] - so each thing carries how far out it is,
/// and a settled rail is every reveal at 1.
class _DateGraphPainter extends CustomPainter {
  final double railY;
  final double startX, endX, todayX;
  final Color axis, gone, today, ground;

  /// How far the rail itself has been drawn, 0 to 1. The playhead.
  final double head;

  /// How far out today's rule is, which trails the playhead like everything
  /// else standing on the rail.
  final double todayAt;

  /// Where the whole run has got to. Only the repaint check reads it: the
  /// reveals keep moving after the playhead has reached the end, so the head
  /// alone is not enough to know the picture has changed.
  final double phase;

  /// One per order date, in the color the worst part on that day reads in.
  final List<({double x, Color color, double at})> dots;

  /// Up from the rail to the bottom of each callout. [x] is where it meets
  /// the rail - the true date - and [topX] where it meets the card, which
  /// differs when several things share a day. See [_kSameDayFan].
  final List<({double x, double topX, double top, Color color, double at})>
      stems;

  /// Where the month labels are, so the rail can carry a tick under each.
  final List<double> ticks;

  const _DateGraphPainter({
    required this.railY,
    required this.startX,
    required this.endX,
    required this.todayX,
    required this.axis,
    required this.gone,
    required this.today,
    required this.ground,
    required this.head,
    required this.todayAt,
    required this.phase,
    required this.dots,
    required this.stems,
    required this.ticks,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // How far along the rail the sweep has got. Nothing right of it is drawn
    // at all, which is what makes the run read as one movement rather than as
    // a dozen things fading in together.
    final drawn = startX + (endX - startX) * head;

    // TIME ALREADY SPENT, AS GROUND RATHER THAN AS A LINE. The part of the
    // job behind the reader is the part no decision can be taken about any
    // more, and shading it says so under every card standing in it.
    final pastX = todayX < drawn ? todayX : drawn;
    if (pastX > startX) {
      final past = Rect.fromLTRB(startX, 0, pastX, railY);
      canvas.drawRect(
        past,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              gone.withValues(alpha: 0.02),
              gone.withValues(alpha: 0.12),
            ],
          ).createShader(past),
      );
    }

    // The months, carried up the plot at a weight that structures the cards
    // without being read as a mark on the rail.
    for (final x in ticks) {
      if (x > drawn) continue;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, railY),
        Paint()
          ..color = axis.withValues(alpha: 0.35)
          ..strokeWidth = 1,
      );
    }

    // THE RAIL. Lightest where the job starts and fullest where it ends, so
    // the line itself leans in the direction it is read.
    if (drawn > startX) {
      final rail = Rect.fromLTRB(startX, railY - 1.5, drawn, railY + 1.5);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rail, const Radius.circular(1.5)),
        Paint()
          ..shader = LinearGradient(
            colors: [
              axis.withValues(alpha: 0.4),
              axis,
            ],
          ).createShader(Rect.fromLTRB(startX, railY - 1.5, endX, railY + 1.5)),
      );
    }

    // Where the rail has got to, while it is still getting there.
    if (head > 0 && head < 1) {
      canvas.drawCircle(
        Offset(drawn, railY),
        4,
        Paint()
          ..color = axis.withValues(alpha: 0.5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );
    }

    if (pastX > startX) {
      canvas.drawLine(
        Offset(startX, railY),
        Offset(pastX, railY),
        Paint()
          ..color = gone
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round,
      );
    }

    for (final x in ticks) {
      if (x > drawn) continue;
      canvas.drawLine(
        Offset(x, railY - 3),
        Offset(x, railY + 3),
        Paint()
          ..color = axis
          ..strokeWidth = 1,
      );
    }

    // THE STEMS, EACH GROWING OUT OF ITS OWN DATE. Curved rather than
    // slanted: a day carrying four things fans four lines that stay clearly
    // separate all the way up, and a curve says 'this card belongs to that
    // point' where a diagonal only points near it.
    for (final stem in stems) {
      if (stem.at <= 0) continue;
      final top = railY + (stem.top - railY) * stem.at;
      final topX = stem.x + (stem.topX - stem.x) * stem.at;
      final path = Path()
        ..moveTo(stem.x, railY)
        ..cubicTo(
          stem.x,
          railY + (top - railY) * 0.45,
          topX,
          railY + (top - railY) * 0.55,
          topX,
          top,
        );
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              stem.color.withValues(alpha: 0.75 * stem.at),
              stem.color.withValues(alpha: 0.12 * stem.at),
            ],
          ).createShader(
            Rect.fromLTRB(stem.x, top, stem.x + 1, railY),
          ),
      );
      // Where the stem meets the rail, in the mark's own color. A named date
      // had no mark on the rail at all before this - only a line leaving it.
      canvas.drawCircle(
        Offset(stem.x, railY),
        2.5 * stem.at,
        Paint()..color = stem.color.withValues(alpha: 0.9),
      );
    }

    // THE ORDER DATES. Each is punched out of the rail first, so eleven dates
    // in one fortnight read as eleven dates rather than as one thick smear -
    // and each lands with a ring that settles onto it.
    for (final dot in dots) {
      if (dot.at <= 0) continue;
      final pop = Curves.easeOutBack.transform(dot.at);
      canvas.drawCircle(
        Offset(dot.x, railY),
        6.5 * pop,
        Paint()..color = dot.color.withValues(alpha: 0.18 * dot.at),
      );
      canvas.drawCircle(Offset(dot.x, railY), 5 * pop, Paint()..color = ground);
      canvas.drawCircle(
        Offset(dot.x, railY),
        3.5 * pop,
        Paint()..color = dot.color,
      );
    }

    // WHERE TODAY IS: a rule rather than a dot, because every other mark on
    // the rail is read against it. Dashed and fading upwards, so it separates
    // the plot without competing with the dates standing in it.
    if (todayAt > 0) {
      final reach = railY * todayAt;
      final line = Paint()
        ..color = today.withValues(alpha: 0.45)
        ..strokeWidth = 1;
      for (var y = railY; y > railY - reach; y -= 6) {
        final to = y - 3.5;
        canvas.drawLine(
          Offset(todayX, y),
          Offset(todayX, to < railY - reach ? railY - reach : to),
          line
            ..color = today.withValues(
              alpha: 0.12 + 0.33 * (y - (railY - reach)) / (reach + 1),
            ),
        );
      }
      canvas.drawCircle(
        Offset(todayX, railY),
        7 * todayAt,
        Paint()..color = today.withValues(alpha: 0.15),
      );
      canvas.drawCircle(
        Offset(todayX, railY),
        4 * todayAt,
        Paint()..color = today,
      );
    }
  }

  @override
  bool shouldRepaint(_DateGraphPainter old) =>
      old.railY != railY ||
      old.todayX != todayX ||
      old.startX != startX ||
      old.endX != endX ||
      old.head != head ||
      old.phase != phase ||
      old.todayAt != todayAt ||
      old.dots.length != dots.length ||
      old.stems.length != stems.length ||
      old.ticks.length != ticks.length;
}

/// The three counts the timeline exists to surface, above the dates.
class _TimelineSummary extends StatelessWidget {
  final ProjectSchedule schedule;
  final AppStateProvider provider;

  const _TimelineSummary({required this.schedule, required this.provider});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final deadline = schedule.deadline;
    final firstOrder = schedule.firstOrderDate;

    Widget stat(String label, String value, {Color? color, IconData? icon}) =>
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 14, color: color),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: color ?? theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          stat(
            'Delivery deadline',
            deadline == null ? 'not set' : formatScheduleDate(deadline),
            icon: Icons.event,
          ),
          stat(
            'First order due',
            firstOrder == null ? '-' : formatScheduleDate(firstOrder),
            icon: Icons.play_arrow,
          ),
          if (schedule.lateCount > 0)
            stat(
              'Order date passed',
              '${schedule.lateCount}',
              icon: Icons.error_outline,
              color: errorTextOn(theme.colorScheme, theme.cardColor),
            ),
          if (schedule.dueSoonCount > 0)
            stat(
              'Order now',
              '${schedule.dueSoonCount}',
              icon: Icons.schedule,
              color: theme.colorScheme.tertiary,
            ),
          if (schedule.unknownCount > 0)
            stat(
              'No lead time',
              '${schedule.unknownCount}',
              icon: Icons.help_outline,
            ),
        ],
      ),
    );
  }
}

/// One order date, and everything that has to be bought on it.
class _OrderDayCard extends StatelessWidget {
  final ({DateTime date, List<PartScheduleLine> parts}) day;
  final DateTime asOf;
  final bool first;
  final bool last;

  const _OrderDayCard({
    required this.day,
    required this.asOf,
    required this.first,
    required this.last,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The worst status on the day decides the day's color: a date with one
    // part already late is a late date, however healthy the other ten are.
    final status = day.parts
        .map((p) => p.status)
        .reduce((a, b) => a.index < b.index ? a : b);
    final color = orderStatusColor(context, status);
    final gap = daysBetween(asOf, day.date);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The spine: a dot on the date, a line between the dates. Drawn with
          // boxes rather than a painter so it inherits the theme and survives
          // a text-scale change without measuring anything.
          SizedBox(
            width: 24,
            child: Column(
              children: [
                SizedBox(
                  height: 18,
                  child: Center(
                    child: Container(
                      width: 2,
                      color: first
                          ? Colors.transparent
                          : theme.dividerColor,
                    ),
                  ),
                ),
                Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                Expanded(
                  child: Center(
                    child: Container(
                      width: 2,
                      color: last ? Colors.transparent : theme.dividerColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(orderStatusIcon(status), size: 16, color: color),
                        const SizedBox(width: 6),
                        Text(
                          formatScheduleDate(day.date),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: color,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatDayGap(gap),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: color,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${day.parts.length} '
                          '${day.parts.length == 1 ? 'part' : 'parts'}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final part in day.parts) _partLine(context, part),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _partLine(BuildContext context, PartScheduleLine part) {
    final theme = Theme.of(context);
    final needBy = part.needBy;
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(
              '${trimNumber(part.line.qty)} × ${part.line.description}',
              style: theme.textTheme.bodySmall,
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              part.line.vendor?.name ?? 'no vendor',
              style: theme.textTheme.bodySmall?.copyWith(
                color: part.line.vendor == null
                    ? errorTextOn(theme.colorScheme, theme.cardColor)
                    : theme.colorScheme.onSurfaceVariant,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              needBy == null
                  ? ''
                  // The part's own date is called out, because a delivery
                  // ahead of the job's deadline is the thing somebody has to
                  // remember and the reason this row is where it is.
                  : part.needByIsOwn
                      ? 'on site ${formatScheduleDate(needBy)} (early)'
                      : 'on site ${formatScheduleDate(needBy)}',
              textAlign: TextAlign.right,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontStyle: part.needByIsOwn ? FontStyle.italic : null,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 76,
            child: Text(
              formatLeadTime(part.leadDays),
              textAlign: TextAlign.right,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The parts that cannot be scheduled, listed rather than left out.
///
/// A timeline that silently omits the eleven parts nobody has a lead time for
/// reads as complete while being the exact opposite, so these get a card of
/// their own at the foot with the way to fix them on it.
class _UnknownLeadTimes extends StatelessWidget {
  final ProjectSchedule schedule;
  const _UnknownLeadTimes({required this.schedule});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = schedule.unknownLines;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.help_outline, size: 16),
                  const SizedBox(width: 6),
                  Text(
                    'Not on the timeline - no lead time recorded '
                    '(${lines.length})',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'These cannot be scheduled until somebody asks the vendor how '
                'long they take. Set it in the Lead time column on Core '
                'Components.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              for (final l in lines)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${trimNumber(l.line.qty)} × ${l.line.description}',
                          style: theme.textTheme.bodySmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        l.line.vendor?.name ?? 'no vendor',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
//  SETTING A PART'S LEAD TIME AND ITS OWN DATE
// ---------------------------------------------------------------------------

/// Sets the lead time and the early-delivery date for one core component.
///
/// Both on one dialog because they are one decision — "this takes six weeks
/// and it has to be in before the walls close" is a single thing somebody
/// learns from a single phone call, and splitting it across two menus would
/// mean opening two of them every time.
Future<void> showPartScheduleDialog(
  BuildContext context,
  AppStateProvider provider,
  MasterPartLine line,
) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _PartScheduleDialog(provider: provider, line: line),
  );
}

class _PartScheduleDialog extends StatefulWidget {
  final AppStateProvider provider;
  final MasterPartLine line;

  const _PartScheduleDialog({required this.provider, required this.line});

  @override
  State<_PartScheduleDialog> createState() => _PartScheduleDialogState();
}

class _PartScheduleDialogState extends State<_PartScheduleDialog> {
  late final TextEditingController _days = TextEditingController(
    text: widget.provider.project.partLeadTimes[widget.line.key]?.toString() ??
        '',
  );
  late DateTime? _needBy = widget.provider.project.partNeedBy[widget.line.key];
  late String _trackId =
      widget.provider.project.partTracks[widget.line.key] ?? '';
  late PartOrder _order =
      widget.provider.project.orderForPart(widget.line.key) ??
      const PartOrder();

  @override
  void dispose() {
    _days.dispose();
    super.dispose();
  }

  void _save() {
    final text = _days.text.trim();
    // Blank means "nobody has asked yet" and is a real answer — it puts the
    // part back on the unscheduled list rather than pretending it is in stock.
    final days = text.isEmpty ? null : int.tryParse(text);
    // The part's DESCRIPTION goes with each entry, so the history still reads
    // correctly after the part is renamed or drops off the job.
    final name = widget.line.description;
    widget.provider.setProjectPartLeadTime(
      widget.line.key,
      days,
      partName: name,
    );
    widget.provider.setProjectPartNeedBy(
      widget.line.key,
      _needBy,
      partName: name,
    );
    widget.provider.setProjectPartTrack(
      widget.line.key,
      _trackId,
      partName: name,
    );
    widget.provider.setProjectPartOrder(
      widget.line.key,
      _order,
      partName: name,
    );
    // A PO NUMBER TYPED HERE JOINS THE JOB'S PO LIST. Otherwise the list is
    // only ever as complete as somebody's memory of entering it twice, and
    // "what is on PO-1188" answers nothing for the PO that was only ever
    // typed onto a part. Adding one that is already there is a no-op - see
    // [BuildingProject.addPo].
    if (_order.poNumber.trim().isNotEmpty) {
      widget.provider.addProjectPo(number: _order.poNumber);
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The date this part actually works back from, in the same order the
    // schedule resolves it: its own, then its phase's, then the job's.
    final track = widget.provider.project.trackById(_trackId);
    final deadline =
        track?.deadline ?? widget.provider.project.deliveryDeadline;
    final typed = int.tryParse(_days.text.trim());
    final effectiveNeed = _needBy ?? deadline;
    final preview = (typed != null && effectiveNeed != null)
        ? addDays(effectiveNeed, -typed)
        : null;

    return AlertDialog(
      title: const Text('Lead time & delivery date'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.line.description,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            if (widget.line.model.isNotEmpty ||
                widget.line.partNumber.isNotEmpty)
              Text(
                [
                  if (widget.line.manufacturer.isNotEmpty)
                    widget.line.manufacturer,
                  if (widget.line.model.isNotEmpty) widget.line.model,
                  if (widget.line.partNumber.isNotEmpty)
                    'PN ${widget.line.partNumber}',
                ].join('  ·  '),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('part_lead_days'),
              controller: _days,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Lead time (calendar days)',
                hintText: 'blank = nobody has asked the vendor yet',
                helperText: '0 means it is on the shelf. 42 is six weeks.',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _save(),
            ),
            // Which delivery phase this part rides on. Above the date,
            // because picking a phase usually ANSWERS the date question —
            // most parts want their phase's date, not one of their own.
            if (widget.provider.project.tracks.isNotEmpty) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                key: const ValueKey('part_track'),
                initialValue: _trackId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Delivered in',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('With the job'),
                  ),
                  for (final t in widget.provider.project.tracks)
                    DropdownMenuItem(
                      value: t.id,
                      child: Text(
                        t.deadline == null
                            ? t.name
                            : '${t.name} - ${formatScheduleDate(t.deadline!)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _trackId = v ?? ''),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'Has to be on site by',
              style: theme.textTheme.labelMedium,
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('part_need_by'),
                    icon: const Icon(Icons.event, size: 18),
                    label: Text(
                      _needBy != null
                          ? formatScheduleDate(_needBy!)
                          : deadline != null
                          ? 'With ${track?.name ?? 'the job'} - '
                                '${formatScheduleDate(deadline)}'
                          : 'With ${track?.name ?? 'the job'} '
                                '(no deadline set)',
                    ),
                    onPressed: () async {
                      final picked = await showProjectDatePicker(
                        context,
                        initial: _needBy ?? deadline,
                        title: 'On site by',
                      );
                      if (picked == null) return;
                      setState(() => _needBy = picked.date);
                    },
                  ),
                ),
                // Its own control, so backing out of the picker can never be
                // mistaken for taking the part's early date off.
                if (_needBy != null)
                  TextButton(
                    key: const ValueKey('part_need_by_clear'),
                    onPressed: () => setState(() => _needBy = null),
                    child: const Text('Use the job deadline'),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Leave this on the job deadline unless the part has to arrive '
              'earlier than everything else - a screen or a mount that goes '
              'in before the walls close.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.shopping_cart_outlined,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    preview == null
                        ? 'Order by - needs a lead time and a delivery date.'
                        : 'Order by ${formatScheduleDate(preview)}'
                            '  ·  ${formatDayGap(daysBetween(today(), preview))}',
                    key: const ValueKey('part_order_preview'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: preview == null ? null : FontWeight.w600,
                      color: preview == null
                          ? theme.colorScheme.onSurfaceVariant
                          : null,
                    ),
                  ),
                ),
              ],
            ),

            // --- and whether it has actually been bought -------------------
            //
            // On the same dialog as the lead time, because they are the two
            // halves of one question. Once this is filled in the part stops
            // being scheduled at all: it is bought, and the only thing left is
            // whether the vendor's date still clears the day it is needed.
            const SizedBox(height: 8),
            const Divider(),
            const SizedBox(height: 8),
            _OrderBlock(
              order: _order,
              needBy: effectiveNeed,
              poNumbers: widget.provider.project.poNumbersInUse,
              onChanged: (o) => setState(() => _order = o),
            ),

            // WHAT OF IT IS ACTUALLY HERE. The order record says it was
            // bought and the arrival date says it landed; neither says where
            // it went, which on a part spread over five rooms is the question
            // that follows straight after. See project_deliveries_view.dart.
            _DeliveredHere(
              provider: widget.provider,
              partKey: widget.line.key,
              ordered: widget.line.qty,
            ),

            // WHAT HAS HAPPENED TO THIS PART. The question people actually
            // ask — "it said eight weeks in March, who changed it" — and the
            // one a flat log across a nine-room job cannot answer.
            ItemHistory(
              entries: widget.provider.project.historyFor(
                AppStateProvider.projectPartItemKey(widget.line.key),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('part_schedule_save'),
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
//  ONE ANSWER, MANY PARTS
// ---------------------------------------------------------------------------

/// Sets one lead time - and one on-site date, and one phase - across a whole
/// selection of parts.
///
/// WHY THIS EXISTS. A lead time is learned one phone call at a time and it is
/// almost never learned about one PART: the answer that comes back is "six to
/// eight weeks on anything of ours", for a vendor with nineteen lines on the
/// job. Typed one row at a time that is nineteen dialogs, and what actually
/// happened is that the first three got the figure and the rest stayed blank -
/// which reads on the timeline as sixteen parts nobody has to think about.
///
/// EVERY FIELD IS OPTIONAL, AND UNTOUCHED MEANS UNTOUCHED. A bulk edit that
/// wrote all three fields whether or not they were filled in would quietly
/// wipe the early on-site date somebody set on the two screens in the
/// selection, and there is nothing on the screen afterwards that would say so.
Future<void> showBulkPartScheduleDialog(
  BuildContext context,
  AppStateProvider provider,
  List<MasterPartLine> lines, {
  /// What the selection IS, when it is a group rather than a hand-picked set -
  /// 'Extron', 'Parts with no lead time'. Shown so the dialog says what it is
  /// about to change rather than only how many.
  String scopeLabel = '',
}) async {
  if (lines.isEmpty) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _BulkPartScheduleDialog(
      provider: provider,
      lines: lines,
      scopeLabel: scopeLabel,
    ),
  );
}

class _BulkPartScheduleDialog extends StatefulWidget {
  final AppStateProvider provider;
  final List<MasterPartLine> lines;
  final String scopeLabel;

  const _BulkPartScheduleDialog({
    required this.provider,
    required this.lines,
    required this.scopeLabel,
  });

  @override
  State<_BulkPartScheduleDialog> createState() =>
      _BulkPartScheduleDialogState();
}

class _BulkPartScheduleDialogState extends State<_BulkPartScheduleDialog> {
  /// Which of the three fields this edit is about.
  ///
  /// The lead time is on, because it is what somebody opened this for. The
  /// other two are off: they are the fields a bulk edit can do real damage
  /// with, and each one has to be asked for.
  bool _setLead = true;
  bool _setNeedBy = false;
  bool _setTrack = false;

  final TextEditingController _days = TextEditingController();
  DateTime? _needBy;
  String _trackId = '';

  @override
  void dispose() {
    _days.dispose();
    super.dispose();
  }

  /// True when at least one field is armed - what Apply is gated on.
  bool get _anything => _setLead || _setNeedBy || _setTrack;

  int get _count => widget.lines.length;

  void _apply() {
    final text = _days.text.trim();
    // Blank means "nobody has asked the vendor yet", exactly as it does on the
    // single-part dialog: it puts them back on the unscheduled list rather
    // than pretending they are in stock.
    final days = text.isEmpty ? null : int.tryParse(text);

    for (final line in widget.lines) {
      // The part's DESCRIPTION goes into each history entry, so the trail
      // still reads correctly after the part is renamed or drops off the job.
      final name = line.description;
      if (_setLead) {
        widget.provider.setProjectPartLeadTime(line.key, days, partName: name);
      }
      if (_setNeedBy) {
        widget.provider.setProjectPartNeedBy(line.key, _needBy, partName: name);
      }
      if (_setTrack) {
        widget.provider.setProjectPartTrack(line.key, _trackId, partName: name);
      }
    }
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final project = widget.provider.project;
    final track = _setTrack ? project.trackById(_trackId) : null;
    final deadline = track?.deadline ?? project.deliveryDeadline;
    final typed = int.tryParse(_days.text.trim());
    final effectiveNeed = (_setNeedBy ? _needBy : null) ?? deadline;
    final preview = (_setLead && typed != null && effectiveNeed != null)
        ? addDays(effectiveNeed, -typed)
        : null;
    final plural = _count == 1 ? '' : 's';

    /// One armed field: the box that turns it on, and the control it turns on.
    ///
    /// Grayed rather than hidden, so the dialog does not resize itself under
    /// the pointer every time a box is ticked - and so somebody can see what
    /// the other two fields WOULD do before deciding to use them.
    Widget field({
      required String label,
      required bool on,
      required ValueChanged<bool> onChanged,
      required Widget child,
      Key? boxKey,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Checkbox(
              key: boxKey,
              value: on,
              onChanged: (v) => setState(() => onChanged(v ?? false)),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.labelMedium),
                const SizedBox(height: 4),
                IgnorePointer(
                  ignoring: !on,
                  child: Opacity(opacity: on ? 1 : 0.45, child: child),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return AlertDialog(
      key: const ValueKey('bulk_part_schedule_dialog'),
      title: Text('Lead time for $_count part$plural'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // WHAT IS ABOUT TO CHANGE, NAMED. A bulk edit whose scope is
              // only a count is one nobody can check before pressing it, and
              // this one writes to every part on the list at once.
              if (widget.scopeLabel.trim().isNotEmpty)
                Text(
                  widget.scopeLabel.trim(),
                  key: const ValueKey('bulk_scope_label'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                _named,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              field(
                label: 'Lead time (calendar days)',
                on: _setLead,
                boxKey: const ValueKey('bulk_lead_on'),
                onChanged: (v) => _setLead = v,
                child: TextField(
                  key: const ValueKey('bulk_lead_days'),
                  controller: _days,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    hintText: 'blank puts them all back to "not asked"',
                    helperText: '0 means on the shelf. 42 is six weeks.',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              field(
                label: 'Has to be on site by',
                on: _setNeedBy,
                boxKey: const ValueKey('bulk_needby_on'),
                onChanged: (v) => _setNeedBy = v,
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const ValueKey('bulk_need_by'),
                        icon: const Icon(Icons.event, size: 18),
                        label: Text(
                          _needBy != null
                              ? formatScheduleDate(_needBy!)
                              : 'Back to the job deadline',
                        ),
                        onPressed: () async {
                          final picked = await showProjectDatePicker(
                            context,
                            initial: _needBy ?? deadline,
                            title: 'On site by',
                          );
                          if (picked == null) return;
                          setState(() => _needBy = picked.date);
                        },
                      ),
                    ),
                    if (_needBy != null)
                      TextButton(
                        key: const ValueKey('bulk_need_by_clear'),
                        onPressed: () => setState(() => _needBy = null),
                        child: const Text('Use the deadline'),
                      ),
                  ],
                ),
              ),
              if (project.tracks.isNotEmpty)
                field(
                  label: 'Delivered in',
                  on: _setTrack,
                  boxKey: const ValueKey('bulk_track_on'),
                  onChanged: (v) => _setTrack = v,
                  child: DropdownButtonFormField<String>(
                    key: const ValueKey('bulk_track'),
                    initialValue: _trackId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('With the job'),
                      ),
                      for (final t in project.tracks)
                        DropdownMenuItem(
                          value: t.id,
                          child: Text(
                            t.deadline == null
                                ? t.name
                                : '${t.name} - '
                                      '${formatScheduleDate(t.deadline!)}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() => _trackId = v ?? ''),
                  ),
                ),
              const Divider(),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.shopping_cart_outlined,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      preview == null
                          ? 'Order by - needs a lead time and a delivery date.'
                          : 'Ordered by ${formatScheduleDate(preview)}'
                                '  ·  '
                                '${formatDayGap(daysBetween(today(), preview))}',
                      key: const ValueKey('bulk_order_preview'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: preview == null ? null : FontWeight.w600,
                        color: preview == null
                            ? theme.colorScheme.onSurfaceVariant
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              // The parts carrying their OWN on-site date do not land on that
              // date, and saying so here is cheaper than somebody finding it
              // out from the timeline afterwards.
              if (!_setNeedBy)
                Text(
                  'Parts that carry their own on-site date keep it, so those '
                  'order earlier than the date above.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('bulk_part_schedule_save'),
          onPressed: _anything ? _apply : null,
          child: Text('Apply to $_count part$plural'),
        ),
      ],
    );
  }

  /// The first few by name, then a count.
  ///
  /// NAMED RATHER THAN COUNTED. "19 parts" is a number somebody has to trust;
  /// four names and "and 15 more" is a selection they can recognize as the one
  /// they meant to make.
  String get _named {
    const shown = 4;
    final names = widget.lines.take(shown).map((l) => l.description).join(', ');
    if (_count <= shown) return names;
    return '$names, and ${_count - shown} more';
  }
}

/// What a phase looks like under the pointer while it is being moved.
///
/// A label rather than the card itself: the card is 252 wide and carries three
/// lines of dates, and a full-size copy of it following the cursor covers the
/// phases it is being dropped between.
class _DragLabel extends StatelessWidget {
  final String name;

  const _DragLabel({required this.name});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: Colors.transparent,
      child: Opacity(
        opacity: 0.9,
        child: Chip(
          avatar: const Icon(Icons.alt_route, size: 16),
          label: Text(name),
          backgroundColor: theme.colorScheme.secondaryContainer,
        ),
      ),
    );
  }
}


/// Where a zoomed rail is scrolled to, as a thin bar under it that can be
/// dragged.
class _RailThumb extends StatelessWidget {
  final ScrollController controller;

  const _RailThumb({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return SizedBox(
      height: 8,
      child: LayoutBuilder(
        builder: (context, box) => AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            if (!controller.hasClients ||
                !controller.position.hasContentDimensions) {
              return const SizedBox.shrink();
            }
            final p = controller.position;
            final whole = p.viewportDimension + p.maxScrollExtent;
            if (whole <= 0 || p.maxScrollExtent <= 0) {
              return const SizedBox.shrink();
            }
            final track = box.maxWidth;
            final thumb =
                (track * p.viewportDimension / whole).clamp(24.0, track);
            final at = (p.pixels / p.maxScrollExtent).clamp(0.0, 1.0) *
                (track - thumb);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragUpdate: (d) {
                final room = track - thumb;
                if (room <= 0) return;
                controller.jumpTo((p.pixels +
                        d.delta.dx / room * p.maxScrollExtent)
                    .clamp(0.0, p.maxScrollExtent));
              },
              child: Stack(
                children: [
                  Positioned(
                    left: at,
                    width: thumb,
                    top: 2,
                    height: 4,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

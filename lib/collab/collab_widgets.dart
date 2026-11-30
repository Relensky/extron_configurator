import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_state.dart';
import '../av_device_library.dart' show CatalogPullChange;
import 'collab_controller.dart';
import 'combine_details.dart';
import 'combine_history.dart';
import 'json_merge.dart';
import 'merge_labels.dart';
import 'presence.dart';

/// ============================================================================
///  WHO ELSE IS IN HERE - on screen
/// ============================================================================
///  A person icon with the Windows sign-in name for everybody else who has the
///  document open, and - when one of them has saved - a button that brings
///  their work in. Save does the same merge on its own; the button is for
///  seeing it now rather than at the next save.
/// ============================================================================

/// The documents a page edits, most specific first.
List<CollabDocKind> collabKindsForTab(AppTab tab) => switch (tab) {
      AppTab.project => const [CollabDocKind.project],
      AppTab.deviceEditor => const [CollabDocKind.catalog],
      AppTab.appConfig ||
      AppTab.schemaEditor ||
      AppTab.flowRules =>
        const [],
      _ => const [CollabDocKind.room, CollabDocKind.project],
    };

/// The initials drawn in the avatar: `jsmith` -> `JS`, `Jane.Smith` -> `JS`.
String collabInitials(String user) {
  final parts = user
      .split(RegExp(r'[\s._\\-]+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) {
    final p = parts.first;
    return (p.length >= 2 ? p.substring(0, 2) : p).toUpperCase();
  }
  return (parts.first[0] + parts.last[0]).toUpperCase();
}

/// A steady color per person, so the same colleague is the same color on
/// every machine.
Color collabColorFor(String user) {
  const palette = [
    Color(0xFF1565C0),
    Color(0xFF2E7D32),
    Color(0xFF6A1B9A),
    Color(0xFFC62828),
    Color(0xFF00838F),
    Color(0xFFEF6C00),
    Color(0xFF4E342E),
    Color(0xFFAD1457),
  ];
  var h = 0;
  for (final c in user.toLowerCase().codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return palette[h % palette.length];
}

String _clock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// True when [presence] has changed the document since opening it: work
/// not saved yet, or a save made after they opened it.
bool collabHasChanged(EditorPresence presence) =>
    presence.unsaved ||
    (presence.savedAt != null && presence.savedAt!.isAfter(presence.since));

/// How many editors get a chip of their own before the rest go in a list.
const int kCollabChipsShown = 3;

/// The editors with no room on the bar: '+2', opening a list of who they
/// are and where.
class _MoreEditors extends StatelessWidget {
  final List<({EditorPresence presence, CollabDocKind kind})> editors;

  const _MoreEditors({super.key, required this.editors});

  @override
  Widget build(BuildContext context) {
    final provider = context.read<AppStateProvider>();
    return PopupMenuButton<void>(
      key: const ValueKey('collab_more_editors'),
      tooltip: '${editors.length} more editing',
      position: PopupMenuPosition.under,
      itemBuilder: (_) => [
        for (final e in editors)
          PopupMenuItem<void>(
            enabled: false,
            child: ListTile(
              key: ValueKey('collab_more_${e.presence.user}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: CollabAvatarCircle(
                user: e.presence.user,
                picture: provider.avatarFileFor(e.presence.user),
              ),
              // The row is not pressable, but the name is not disabled.
              title: Text(
                e.presence.user,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              subtitle: Text(
                [
                  e.presence.whereText.isEmpty
                      ? 'the ${collabDocNoun(e.kind)}'
                      : e.presence.whereText,
                  if (e.presence.unsaved) 'unsaved changes',
                ].join(' - '),
              ),
            ),
          ),
      ],
      child: Chip(
        visualDensity: VisualDensity.compact,
        avatar: const Icon(Icons.group_outlined, size: 16),
        label: Text('+${editors.length}'),
      ),
    );
  }
}

/// The width the document name keeps beside the strip; below it, editors
/// shrink to their icon.
const double kCollabNameRoom = 240;

/// True when editor chips with [labels] would leave the name less than
/// [kCollabNameRoom] of [shareWidth]. [otherChips] are the busy, incoming
/// and '+N' chips, which keep their size.
bool collabStripCompact({
  required double shareWidth,
  required List<String> labels,
  required int otherChips,
  TextStyle? style,
  TextScaler textScaler = TextScaler.noScaling,
  double nameRoom = kCollabNameRoom,
}) {
  var needed = 12.0 + otherChips * 100;
  for (final label in labels) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    // Avatar, chip padding and border, and the gap before it.
    needed += painter.width + 60;
    painter.dispose();
  }
  return shareWidth - needed < nameRoom;
}

/// What an editor shrunk to its icon takes on the bar: the circle, its
/// ring and the gap before it.
const double kCollabCompactWidth = 34;

/// How many editors fit on the bar as icons beside [otherChips], leaving the
/// name [nameRoom]. At least [atLeast] - one, unless the bar has asked for
/// none when even one does not fit (a phone: see [CollabPresenceStrip]).
int collabCompactFit({
  required double shareWidth,
  required int otherChips,
  double nameRoom = kCollabNameRoom,
  int atLeast = 1,
}) {
  final room = shareWidth - nameRoom - 12 - otherChips * 100;
  return math.max(atLeast, (room / kCollabCompactWidth).floor());
}

/// The label on an editor's chip: their name, and the room they are in.
String collabEditorLabel(EditorPresence presence) =>
    presence.room.trim().isEmpty
        ? presence.user
        : '${presence.user} · ${presence.room.trim()}';

/// The people and pending saves for the page on screen, on the banner.
class CollabPresenceStrip extends StatelessWidget {
  final AppTab tab;

  /// The width the strip shares with the document name. When the full chips
  /// would crowd the name, editors show only their icon. Null: always full.
  final double? shareWidth;

  /// False: the "saved - Combine" chips are left off, for a phone that
  /// shows them on their own line - see [CollabIncomingRow].
  final bool showIncoming;

  /// [PHONE]: the name is on a line of its own, so [shareWidth] is the
  /// strip's alone - none of it is kept for the name - and when not even one
  /// face fits beside the '+N' chip, everyone goes in its list. Before, it
  /// still kept 240 points for a name that was not there and always showed
  /// at least one face, and the strip ran over the export button.
  final bool ownLine;

  const CollabPresenceStrip({
    super.key,
    required this.tab,
    this.shareWidth,
    this.showIncoming = true,
    this.ownLine = false,
  });

  @override
  Widget build(BuildContext context) {
    final provider = context.read<AppStateProvider>();
    final collab = provider.collab;
    return ListenableBuilder(
      listenable: collab,
      builder: (context, _) {
        if (!collab.enabled) return const SizedBox.shrink();
        final chips = <Widget>[
          // The queue at work: merges and saves, one at a time.
          if (collab.queued > 0)
            _BusyChip(
              key: const ValueKey('collab_busy_chip'),
              waiting: collab.queued - 1,
            ),
        ];
        // Each person once, on the first document they are editing.
        final editors = <({EditorPresence presence, CollabDocKind kind})>[];
        final seen = <CollabIdentity>{};
        // A save to the open room or project is flagged on every tab, not
        // only the tab that edits it.
        final tabKinds = collabKindsForTab(tab);
        if (showIncoming) chips.addAll(_incomingChips(collab, tab));
        // Everybody with the room, the job or this page's document open:
        // at full strength once they have changed something, dimmed while
        // they are only looking - see [CollabEditorAvatar].
        for (final kind in {...tabKinds, CollabDocKind.room, CollabDocKind.project}) {
          for (final other in collab.othersOn(kind)) {
            if (!seen.add(other.identity)) continue;
            editors.add((presence: other, kind: kind));
          }
        }
        // Editors first.
        editors.sort((a, b) => (collabHasChanged(b.presence) ? 1 : 0)
            .compareTo(collabHasChanged(a.presence) ? 1 : 0));
        // EVERYONE ON THE BAR while they fit: full chips, then icons with
        // the names on hover, and only then a few icons and a '+N' list.
        // With no width to measure, a few chips and the rest in a list.
        final width = shareWidth;
        final nameRoom = ownLine ? 0.0 : kCollabNameRoom;
        final atLeast = ownLine ? 0 : 1;
        var shown = editors.take(kCollabChipsShown).toList();
        var compact = false;
        if (width != null && editors.isNotEmpty) {
          shown = editors;
          compact = collabStripCompact(
            shareWidth: width,
            labels: [for (final e in editors) collabEditorLabel(e.presence)],
            otherChips: chips.length,
            style: Theme.of(context).textTheme.labelMedium,
            textScaler: MediaQuery.textScalerOf(context),
            nameRoom: nameRoom,
          );
          if (compact) {
            final all = collabCompactFit(
              shareWidth: width,
              otherChips: chips.length,
              nameRoom: nameRoom,
              atLeast: atLeast,
            );
            if (editors.length > all) {
              shown = editors
                  .take(collabCompactFit(
                    shareWidth: width,
                    otherChips: chips.length + 1,
                    nameRoom: nameRoom,
                    atLeast: atLeast,
                  ))
                  .toList();
            }
          }
        }
        for (final e in shown) {
          chips.add(CollabEditorAvatar(
            key: ValueKey('collab_editor_chip_${e.presence.user}@${e.presence.machine}'),
            presence: e.presence,
            kind: e.kind,
            compact: compact,
          ));
        }
        if (editors.length > shown.length) {
          chips.add(_MoreEditors(
            key: const ValueKey('collab_more_chip'),
            editors: editors.skip(shown.length).toList(),
          ));
        }
        if (chips.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(
            key: const ValueKey('collab_presence_strip'),
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final c in chips)
                Padding(
                  // Keyed, so a chip keeps its place in the tree when the
                  // busy chip appears in front of it.
                  key: c.key,
                  padding: const EdgeInsets.only(left: 4),
                  child: c,
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The "saved - Combine" chips for [tab]: a save to the open room or
/// project is flagged on every tab, not only the tab that edits it.
List<Widget> _incomingChips(CollabController collab, AppTab tab) => [
      for (final kind in {
        ...collabKindsForTab(tab),
        CollabDocKind.room,
        CollabDocKind.project,
      })
        if (collab.incomingOn(kind) case final incoming?)
          _IncomingChip(
            key: ValueKey('collab_incoming_chip_${kind.name}'),
            kind: kind,
            incoming: incoming,
          ),
    ];

/// A phone's line for the "saved - Combine" chips, under the project bar,
/// so they do not cover the bar's Save and share buttons. Nothing when no
/// save is waiting.
class CollabIncomingRow extends StatelessWidget {
  final AppTab tab;

  const CollabIncomingRow({super.key, required this.tab});

  @override
  Widget build(BuildContext context) {
    final collab = context.read<AppStateProvider>().collab;
    return ListenableBuilder(
      listenable: collab,
      builder: (context, _) {
        if (!collab.enabled) return const SizedBox.shrink();
        final chips = _incomingChips(collab, tab);
        if (chips.isEmpty) return const SizedBox.shrink();
        return Padding(
          key: const ValueKey('collab_incoming_row'),
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
          child: Wrap(spacing: 6, runSpacing: 4, children: chips),
        );
      },
    );
  }
}

/// The theme's tooltip box with no see-through, so the page does not show
/// behind a tall hover box.
Decoration _solidTooltipBox(BuildContext context) {
  final themed = TooltipTheme.of(context).decoration;
  if (themed is BoxDecoration && themed.color != null) {
    return themed.copyWith(color: themed.color!.withValues(alpha: 1));
  }
  if (themed != null) return themed;
  // The stock tooltip colors, at full strength.
  final dark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    color: dark ? Colors.white : Colors.grey[700],
    borderRadius: const BorderRadius.all(Radius.circular(4)),
  );
}

/// One other editor: their initials in a colored circle, and their Windows
/// user name beside it. [compact]: the circle alone, the rest on hover.
class CollabEditorAvatar extends StatelessWidget {
  final EditorPresence presence;
  final CollabDocKind kind;
  final bool compact;

  const CollabEditorAvatar({
    super.key,
    required this.presence,
    required this.kind,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = collabColorFor(presence.user);
    final noun = collabDocNoun(kind);
    final picture = context.read<AppStateProvider>().avatarFileFor(
      presence.user,
    );
    final about = '${presence.user} on ${presence.machine} has this $noun '
        'open (since ${_clock(presence.since)}).'
        '${presence.whereText.isEmpty ? '' : '\nNow in ${presence.whereText}.'}'
        '${presence.unsaved ? '\nThey have changes they have not saved yet '
            '- when they save, you will be offered their changes to combine.' : ''}'
        '${presence.savedAt != null ? '\nLast saved at ${_clock(presence.savedAt!)}.' : ''}';
    // A pencil on the circle while they have unsaved work.
    final badged = Stack(
      clipBehavior: Clip.none,
      children: [
        CollabAvatarCircle(user: presence.user, picture: picture),
        if (presence.unsaved)
          Positioned(
            right: -2,
            bottom: -2,
            child: Icon(
              Icons.edit,
              size: 11,
              color: theme.colorScheme.tertiary,
            ),
          ),
      ],
    );
    return Tooltip(
      decoration: _solidTooltipBox(context),
      // Their picture, large, above the words - so who it is can be seen,
      // not only read.
      richMessage: picture == null
          ? TextSpan(text: about)
          : TextSpan(
              children: [
                WidgetSpan(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: CollabAvatarCircle(
                      key: ValueKey('collab_avatar_hover_${presence.user}'),
                      user: presence.user,
                      picture: picture,
                      radius: 48,
                    ),
                  ),
                ),
                TextSpan(text: '\n$about'),
              ],
            ),
      child: Opacity(
        // Only looking: dimmed, so the people actually editing stand out.
        opacity: collabHasChanged(presence) ? 1 : 0.55,
        child: compact
            // Their color as a ring, where the chip's border was.
            ? Container(
                key: ValueKey('collab_editor_compact_${presence.user}'),
                padding: const EdgeInsets.all(1.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: color, width: 1.5),
                ),
                child: badged,
              )
            : Chip(
                key: ValueKey('collab_editor_${presence.user}'),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 2),
                avatar: badged,
                // The room they are in beside the name, when they are in one.
                label: Text(
                  collabEditorLabel(presence),
                  style: theme.textTheme.labelMedium,
                ),
                side: BorderSide(color: color, width: 1.5),
              ),
      ),
    );
  }
}

/// Shown while the queue of merges and saves is working, with how many are
/// waiting.
class _BusyChip extends StatelessWidget {
  final int waiting;

  const _BusyChip({super.key, required this.waiting});

  @override
  Widget build(BuildContext context) => Chip(
    key: const ValueKey('collab_busy'),
    visualDensity: VisualDensity.compact,
    avatar: const SizedBox(
      width: 14,
      height: 14,
      child: CircularProgressIndicator(strokeWidth: 2),
    ),
    label: Text(waiting > 0 ? 'Syncing ($waiting waiting)' : 'Syncing…'),
  );
}

/// Somebody's avatar: their picture when they have set one, else their
/// initials in their color.
class CollabAvatarCircle extends StatelessWidget {
  final String user;
  final String? picture;
  final double radius;

  const CollabAvatarCircle({
    super.key,
    required this.user,
    this.picture,
    this.radius = 12,
  });

  @override
  Widget build(BuildContext context) {
    final color = collabColorFor(user);
    final file = picture;
    if (file != null) {
      return CircleAvatar(
        key: ValueKey('collab_avatar_picture_$user'),
        radius: radius,
        backgroundColor: color,
        backgroundImage: FileImage(File(file)),
        // A picture that cannot be read shows the initials instead.
        onBackgroundImageError: (_, _) {},
      );
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: color,
      child: Text(
        collabInitials(user),
        style: TextStyle(
          color: Colors.white,
          fontSize: radius * 0.85,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

class _IncomingChip extends StatelessWidget {
  final CollabDocKind kind;
  final IncomingChange incoming;

  const _IncomingChip({
    super.key,
    required this.kind,
    required this.incoming,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = collabDocName(context.read<AppStateProvider>(), kind);
    return Tooltip(
      message: '${incoming.who} saved '
          '${name.isEmpty ? 'this ${collabDocNoun(kind)}' : name} at '
          '${_clock(incoming.at)}. Press to combine their changes with '
          'yours now - nothing of either of yours is lost, and anything you '
          'both changed is shown for you to choose. Saving combines them too.',
      // The badge: a save is waiting to be brought in.
      child: Badge(
        key: ValueKey('collab_incoming_badge_${kind.name}'),
        smallSize: 10,
        backgroundColor: theme.colorScheme.error,
        child: ActionChip(
          key: ValueKey('collab_incoming_${kind.name}'),
          visualDensity: VisualDensity.compact,
          avatar: Icon(Icons.sync, color: theme.colorScheme.onTertiary),
          backgroundColor: theme.colorScheme.tertiary,
          label: Text(
            '${incoming.who} saved ${name.isEmpty ? 'the ${collabDocNoun(kind)}' : name} - Combine',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium
                ?.copyWith(color: theme.colorScheme.onTertiary),
          ),
          onPressed: () => mergeIncomingNow(
            context,
            context.read<AppStateProvider>(),
            kind,
          ),
        ),
      ),
    );
  }
}

/// Brings somebody else's saved changes into this copy, asking about anything
/// both of you changed. Returns false when the person backed out.
///
/// Queued behind any other merge or save - see [CollabController.enqueue].
Future<bool> mergeIncomingNow(
  BuildContext context,
  AppStateProvider provider,
  CollabDocKind kind,
) {
  // The button pressed may be rebuilt away while the merge waits its turn,
  // so the dialog and the snack bar hang off the navigator, which stays.
  final host = Navigator.maybeOf(context, rootNavigator: true)?.context;
  final messenger = ScaffoldMessenger.maybeOf(context);
  return provider.collab.enqueue(() async {
    // Merged already while it waited - a second press, or a save that
    // folded it in. Nothing left to bring in.
    if (provider.collab.incomingOn(kind) == null) return true;
    // A frame for the busy chip before the work starts.
    await Future<void>.delayed(const Duration(milliseconds: 16));
    final on = host != null && host.mounted ? host : context;
    if (!on.mounted) return false;
    return _mergeNow(on, provider, kind, messenger: messenger);
  });
}

Future<bool> _mergeNow(
  BuildContext context,
  AppStateProvider provider,
  CollabDocKind kind, {
  bool beforeSave = false,
  ScaffoldMessengerState? messenger,
}) async {
  final collab = provider.collab;
  messenger ??= ScaffoldMessenger.maybeOf(context);
  // Read before the merge clears it.
  final incoming = collab.incomingOn(kind);
  final who = incoming?.who ?? 'the other editor';
  final preview = collab.previewMerge(kind);
  // Which room, job, campus and file, whose save and when.
  final details = await combineContextRows(provider, kind, incoming);
  if (!context.mounted) return false;

  // The catalog settles itself field by field: what it will take is listed
  // first, model by model.
  var catalogChanges = const <CatalogPullChange>[];
  if (kind == CollabDocKind.catalog) {
    catalogChanges = await provider.avDeviceLibrary.previewPullFromDisk();
    if (!context.mounted) return false;
    if (catalogChanges.isNotEmpty &&
        await showCatalogMergeDialog(context,
                who: who, changes: catalogChanges, beforeSave: beforeSave) !=
            true) {
      return false;
    }
    if (!context.mounted) return false;
  }

  // ALWAYS SHOWN FIRST: what their save brings in, before anything moves -
  // each change ticked to be taken, or unticked to leave it out.
  var declined = <String>{};
  // Only re-priced room totals differ: taken without asking.
  final onlyBookkeeping = preview != null &&
      preview.changes.every((c) => isBookkeepingMergePath(c.path)) &&
      preview.conflicts.every((c) => isBookkeepingMergePath(c.path));
  final asked = [
    for (final c in preview?.conflicts ?? const <MergeConflict>[])
      if (!isBookkeepingMergePath(c.path)) c,
  ];
  if (preview != null && !onlyBookkeeping) {
    if (!context.mounted) return false;
    final picked = await showMergeReviewDialog(
      context,
      kind: kind,
      who: who,
      preview: preview,
      doc: collab.currentOf(kind),
      beforeSave: beforeSave,
      name: collabDocName(provider, kind),
      details: details,
      fileFor: (path) => fileForMergePath(provider, kind, path),
    );
    if (picked == null) return false;
    declined = picked;
    if (!context.mounted) return false;
  }

  Map<String, MergeSide>? choices;
  if (asked.isNotEmpty) {
    choices = await showMergeConflictDialog(
      context,
      kind: kind,
      conflicts: asked,
      who: collab.incomingOn(kind)?.who ?? 'Someone else',
      beforeSave: beforeSave,
      doc: collab.currentOf(kind),
    );
    if (choices == null) return false;
  }
  // The file as it was before the combine, kept with a timestamp.
  final backup = await provider.backupBeforeCombine(kind);
  final doc = collab.currentOf(kind);
  MergeSide side(MergeConflict c) => isBookkeepingMergePath(c.path)
      ? MergeSide.mine
      : choices?[c.path] ?? (c.canKeepBoth ? MergeSide.both : MergeSide.mine);
  final outcome = await collab.mergeIncoming(
    kind,
    // Anything not asked about - the file moved again since the question was
    // put - keeps both where it can, so nobody's work goes unseen.
    resolve: side,
    declined: declined,
  );
  if (outcome.merged && catalogChanges.isNotEmpty) {
    unawaited(provider.recordCombine(
      kind: kind,
      from: who,
      backup: backup,
      items: catalogHistoryItems(catalogChanges),
    ));
  }
  if (outcome.merged && preview != null && !onlyBookkeeping) {
    // Every line, approved or left out, on the combine history - written in
    // the background, so a save waiting on this combine is not held up.
    unawaited(provider.recordCombine(
      kind: kind,
      from: who,
      backup: backup,
      items: combineHistoryItems(preview, declined, side, doc),
    ));
  }
  if (outcome.merged && messenger != null && messenger.mounted) {
    final n = outcome.takenFromTheirs;
    final parts = [
      if (n > 0) '$n change${n == 1 ? '' : 's'} from $who added',
      if (outcome.renumbered > 0)
        '${outcome.renumbered} item${outcome.renumbered == 1 ? '' : 's'} you '
            'both added kept as separate items',
      if (outcome.conflicts.isNotEmpty)
        '${outcome.conflicts.length} place'
            '${outcome.conflicts.length == 1 ? '' : 's'} you both changed '
            'settled as you chose',
    ];
    messenger.showSnackBar(SnackBar(
      content: Text(
        parts.isEmpty
            ? 'Combined with the saved ${collabDocNoun(kind)}.'
            : 'Combined with the saved ${collabDocNoun(kind)}: '
                  '${parts.join('; ')}.',
      ),
    ));
  }
  return true;
}

/// Before a save: if somebody else saved the file since this copy read it,
/// fold their changes in first so the save does not write over them. Returns
/// false when the person canceled. Called from inside the save's own place in
/// the queue - see [CollabController.enqueue].
Future<bool> reconcileBeforeSave(
  BuildContext context,
  AppStateProvider provider,
  CollabDocKind kind,
) async {
  final collab = provider.collab;
  if (!collab.enabled) return true;
  final preview = collab.previewMerge(kind);
  if (preview == null) return true;
  return _mergeNow(context, provider, kind, beforeSave: true);
}

/// The lines of one combine for the history: each change from their save,
/// approved unless its key is in [declined], then each place both changed
/// with what was kept.
List<CombineHistoryItem> combineHistoryItems(
  JsonMergeResult preview,
  Set<String> declined,
  MergeSide Function(MergeConflict) side,
  Object? doc,
) => [
  for (final c in preview.changes)
    if (!isBookkeepingMergePath(c.path))
    CombineHistoryItem(
      place: describeMergeChangePlace(c.path, c.before, c.after, doc),
      path: c.path,
      // A row or list changed in place says what in it changed.
      before: c.before == null || _inPlace(c) ? '' : describeMergeValue(c.before),
      after: c.after == null
          ? '(removed)'
          : _inPlace(c)
              ? describeMergeChange(c.before, c.after)
              : describeMergeValue(c.after),
      approved: !declined.contains(c.key),
    ),
  for (final c in preview.conflicts)
    if (!isBookkeepingMergePath(c.path))
    CombineHistoryItem(
      place: describeMergePlace(c.path, doc),
      path: c.path,
      before: c.mine == null ? '' : describeMergeValue(c.mine),
      after: switch (side(c)) {
        MergeSide.mine => 'kept yours',
        MergeSide.theirs =>
          c.theirs == null ? '(removed)' : describeMergeValue(c.theirs),
        MergeSide.both => 'kept both',
      },
      conflict: true,
    ),
];

bool _inPlace(MergeChange c) =>
    (c.before is Map && c.after is Map) || (c.before is List && c.after is List);

/// A catalog field's value as a person reads it; null is its default.
String describeCatalogValue(Object? v) =>
    v == null ? '(not set)' : describeMergeValue(v);

/// The lines of a catalog combine for the history: one per field taken, one
/// per model added.
List<CombineHistoryItem> catalogHistoryItems(List<CatalogPullChange> changes) =>
    [
      for (final c in changes)
        if (c.added)
          CombineHistoryItem(
            place: 'Catalog > ${c.model}',
            path: 'devices[model=${c.model}]',
            after: 'added',
          )
        else
          for (final f in c.fields)
            CombineHistoryItem(
              place: 'Catalog > ${c.model} > ${describeMergeField(f.field)}',
              path: 'devices[model=${c.model}].${f.field}',
              before: describeCatalogValue(f.mine),
              after: describeCatalogValue(f.theirs),
            ),
    ];

/// Every catalog entry a combine with [who]'s save brings in - each model,
/// and each field with yours and theirs - before any of it is taken. True to
/// combine.
Future<bool?> showCatalogMergeDialog(
  BuildContext context, {
  required String who,
  required List<CatalogPullChange> changes,
  bool beforeSave = false,
}) {
  final added = changes.where((c) => c.added).length;
  final edited = changes.length - added;
  final fields = changes.fold<int>(0, (n, c) => n + c.fields.length);
  String count(int n, String word) => '$n $word${n == 1 ? '' : 's'}';
  return showDialog<bool>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final muted = theme.colorScheme.onSurfaceVariant;
      final small = theme.textTheme.bodySmall;
      return AlertDialog(
        key: const ValueKey('catalog_merge_dialog'),
        title: Text('Combine the catalog with $who\'s save'),
        content: SizedBox(
          width: 620,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  if (edited > 0)
                    '${count(edited, 'model')} changed '
                        '(${count(fields, 'field')})',
                  if (added > 0) '${count(added, 'model')} added',
                ].join(', '),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'Only fields you have not changed yourself are taken; yours '
                'stay as they are.',
                style: small?.copyWith(color: muted),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.55,
                  ),
                  child: ListView(
                    key: const ValueKey('catalog_merge_list'),
                    shrinkWrap: true,
                    children: [
                      for (final c in changes) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 8, bottom: 2),
                          child: Row(
                            children: [
                              Icon(
                                c.added ? Icons.add_circle_outline : Icons.edit,
                                size: 16,
                                color: muted,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  c.model,
                                  style: theme.textTheme.titleSmall,
                                ),
                              ),
                              Text(
                                [
                                  if (c.added) 'New model',
                                  if (c.by.isNotEmpty) 'by ${c.by}',
                                ].join(' '),
                                style: small?.copyWith(color: muted),
                              ),
                            ],
                          ),
                        ),
                        for (final f in c.fields)
                          Padding(
                            padding: const EdgeInsets.only(left: 22, top: 2),
                            child: SelectableText.rich(
                              TextSpan(
                                style: small,
                                children: [
                                  TextSpan(
                                    text: '${describeMergeField(f.field)}: ',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600),
                                  ),
                                  TextSpan(
                                    text: describeCatalogValue(f.mine),
                                    style: TextStyle(color: muted),
                                  ),
                                  const TextSpan(text: '  →  '),
                                  TextSpan(text: describeCatalogValue(f.theirs)),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('catalog_merge_go'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(beforeSave ? 'Combine and save' : 'Combine'),
          ),
        ],
      );
    },
  );
}

/// What combining would bring in from [who]'s save - every change, in words,
/// each with a box to approve it - and how many places you both changed.
/// Returns the [MergeChange.key]s left unticked (empty: take them all), or
/// null when canceled.
Future<Set<String>?> showMergeReviewDialog(
  BuildContext context, {
  required CollabDocKind kind,
  required String who,
  required JsonMergeResult preview,
  Object? doc,
  bool beforeSave = false,
  String name = '',
  List<(String, String)> details = const [],
  String Function(String path)? fileFor,
}) {
  final noun = collabDocNoun(kind);
  // Grouped under the thing each belongs to, in the file's order.
  final places = {
    for (final c in preview.changes)
      c.key: describeMergeChangePlace(c.path, c.before, c.after, doc),
  };
  // THE TAX RATE IS ASKED ON ITS OWN, at the top: taking it reprices
  // everything, so it is a choice made on purpose rather than one tick
  // among thirty.
  final taxChanges = [
    for (final c in preview.changes)
      if (isTaxMergePath(c.path)) c,
  ];
  var takeTheirTax = true;
  // Re-priced room totals are taken without a line each.
  // Sorted by group but kept in the file's order inside one - a history
  // reads oldest first.
  final order = {for (final (i, c) in preview.changes.indexed) c.key: i};
  final changes = [
    for (final c in preview.changes)
      if (!isTaxMergePath(c.path) && !isBookkeepingMergePath(c.path)) c,
  ]..sort((a, b) {
      final g = mergePlaceGroup(places[a.key]!)
          .compareTo(mergePlaceGroup(places[b.key]!));
      return g != 0 ? g : order[a.key]!.compareTo(order[b.key]!);
    });
  final approved = {for (final c in changes) c.key};
  final open = <String>{};
  // The rate on each side, read off the change that carries it.
  MergeChange? rateChange;
  for (final c in taxChanges) {
    final leaf = c.path.split('.').last;
    if (leaf == 'taxPercent' || (rateChange == null && leaf == 'taxBase')) {
      rateChange = c;
    }
  }
  rateChange ??= taxChanges.firstOrNull;
  final yourRate = describeTaxRate(rateChange?.before);
  final theirRate = describeTaxRate(rateChange?.after);
  // Each change's line by line description, worked out once.
  final whats = <String, String>{};
  return showDialog<Set<String>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final theme = Theme.of(ctx);
        final muted = theme.colorScheme.onSurfaceVariant;
        String what(MergeChange c) => whats.putIfAbsent(
            c.key, () => describeMergeChangeLine(c.before, c.after));

        return AlertDialog(
          key: const ValueKey('collab_review_dialog'),
          title: Text(name.isEmpty
              ? 'Combine the changes $who saved to this $noun?'
              : 'Combine the changes $who saved to $name?'),
          content: SizedBox(
            width: 680,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CombineContextTable(rows: details),
                if (details.isNotEmpty) const SizedBox(height: 8),
                if (taxChanges.isNotEmpty) ...[
                  Card(
                    key: const ValueKey('collab_review_tax'),
                    color: theme.colorScheme.tertiaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Tax rate: yours is $yourRate, $who\'s save has '
                            '$theirRate.',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: theme.colorScheme.onTertiaryContainer,
                            ),
                          ),
                          RadioGroup<bool>(
                            groupValue: takeTheirTax,
                            onChanged: (v) =>
                                setState(() => takeTheirTax = v ?? true),
                            child: Column(
                              children: [
                                RadioListTile<bool>(
                                  key: const ValueKey('collab_tax_theirs'),
                                  dense: true,
                                  value: true,
                                  title: Text('Use $who\'s: $theirRate'),
                                  subtitle: Text(
                                    'Overwrites your tax rate of $yourRate. '
                                    'Every price in this $noun is taxed at '
                                    '$theirRate.',
                                    style: TextStyle(
                                      color:
                                          theme.colorScheme.onTertiaryContainer,
                                    ),
                                  ),
                                ),
                                RadioListTile<bool>(
                                  key: const ValueKey('collab_tax_mine'),
                                  dense: true,
                                  value: false,
                                  title: Text('Keep yours: $yourRate'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Text(
                  changes.isEmpty && taxChanges.isNotEmpty
                      ? 'Nothing else of theirs is new to this copy.'
                      : changes.isEmpty
                      ? 'Nothing of theirs is new to this copy.'
                      : '${changes.length} change'
                          '${changes.length == 1 ? '' : 's'} from $who. Tick '
                          'the ones to take - anything left unticked keeps '
                          'what you have. Your own changes are kept. Open '
                          'a line for its file, its place and the whole '
                          'value before and after.',
                  style: theme.textTheme.bodyMedium,
                ),
                if (preview.conflicts.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    '${preview.conflicts.length} '
                    'place${preview.conflicts.length == 1 ? '' : 's'} you '
                    'both changed will be shown next, for you to choose.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.tertiary),
                  ),
                ],
                if (changes.length > 1)
                  // A Wrap, not a Row: on a phone the count and both
                  // buttons are wider than the dialog, and Approve none ran
                  // off its edge. The buttons go under the count instead.
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${approved.length} of ${changes.length} approved',
                        style:
                            theme.textTheme.bodySmall?.copyWith(color: muted),
                      ),
                      Wrap(
                        children: [
                          TextButton(
                            key: const ValueKey('collab_review_all'),
                            onPressed: () => setState(() => approved
                              ..clear()
                              ..addAll(changes.map((c) => c.key))),
                            child: const Text('Approve all'),
                          ),
                          TextButton(
                            key: const ValueKey('collab_review_none'),
                            onPressed: () => setState(approved.clear),
                            child: const Text('Approve none'),
                          ),
                        ],
                      ),
                    ],
                  ),
                if (changes.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Flexible(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.of(ctx).size.height * 0.5,
                      ),
                      child: ListView(
                        key: const ValueKey('collab_review_list'),
                        shrinkWrap: true,
                        children: [
                          for (final (i, c) in changes.indexed) ...[
                            // A heading whenever the thing changes.
                            if (mergePlaceGroup(places[c.key]!).isNotEmpty &&
                                (i == 0 ||
                                    mergePlaceGroup(places[c.key]!) !=
                                        mergePlaceGroup(
                                            places[changes[i - 1].key]!)))
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(8, 10, 8, 2),
                                child: Text(
                                  mergePlaceGroup(places[c.key]!),
                                  style: theme.textTheme.labelMedium
                                      ?.copyWith(fontWeight: FontWeight.bold),
                                ),
                              ),
                            CheckboxListTile(
                              key: ValueKey('collab_review_item_${c.key}'),
                              dense: true,
                              controlAffinity: ListTileControlAffinity.leading,
                              value: approved.contains(c.key),
                              onChanged: (v) => setState(() => v == true
                                  ? approved.add(c.key)
                                  : approved.remove(c.key)),
                              secondary: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    c.added
                                        ? Icons.add_circle_outline
                                        : c.removed
                                            ? Icons.remove_circle_outline
                                            : Icons.edit_outlined,
                                    size: 18,
                                    color: muted,
                                  ),
                                  IconButton(
                                    key: ValueKey(
                                        'collab_review_open_${c.key}'),
                                    tooltip: open.contains(c.key)
                                        ? 'Hide the details'
                                        : 'File, place, and the whole value '
                                            'before and after',
                                    icon: Icon(
                                      open.contains(c.key)
                                          ? Icons.expand_less
                                          : Icons.expand_more,
                                      size: 18,
                                    ),
                                    onPressed: () => setState(() =>
                                        open.contains(c.key)
                                            ? open.remove(c.key)
                                            : open.add(c.key)),
                                  ),
                                ],
                              ),
                              title: Text(mergePlaceLeaf(places[c.key]!)),
                              subtitle: Text(
                                what(c),
                                style: theme.textTheme.bodySmall
                                    ?.copyWith(color: muted),
                              ),
                            ),
                            if (open.contains(c.key))
                              MergeChangeDetails(
                                change: c,
                                place: places[c.key]!,
                                file: fileFor?.call(c.path) ?? '',
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(beforeSave ? 'Cancel the save' : 'Not now'),
            ),
            FilledButton(
              key: const ValueKey('collab_review_confirm'),
              onPressed: () => Navigator.pop(ctx, {
                for (final c in changes)
                  if (!approved.contains(c.key)) c.key,
                if (!takeTheirTax)
                  for (final c in taxChanges) c.key,
              }),
              child: Text(preview.conflicts.isNotEmpty
                  ? 'Next'
                  : beforeSave
                      ? 'Combine and save'
                      : 'Combine'),
            ),
          ],
        );
      },
    ),
  );
}

/// Lists every place both people changed, in words, each with a choice.
/// Returns the choices by conflict path, or null when canceled.
///
/// NOBODY'S WORK GOES BY DEFAULT. Where both can be kept - two pieces of
/// text, or a thing one of you deleted and the other changed - Keep both is
/// already chosen. Where they cannot, nothing is chosen, and Combine waits
/// until each one has been decided by a person looking at both.
Future<Map<String, MergeSide>?> showMergeConflictDialog(
  BuildContext context, {
  required CollabDocKind kind,
  required List<MergeConflict> conflicts,
  required String who,
  bool beforeSave = false,
  Object? doc,
}) {
  final choices = <String, MergeSide?>{
    for (final c in conflicts) c.path: c.canKeepBoth ? MergeSide.both : null,
  };
  final noun = collabDocNoun(kind);
  return showDialog<Map<String, MergeSide>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final theme = Theme.of(ctx);
        final muted = theme.colorScheme.onSurfaceVariant;
        final undecided = choices.values.where((v) => v == null).length;

        String side(Object? value, String person) => value == null
            ? '$person deleted it'
            : '$person: ${describeMergeValue(value)}';

        return AlertDialog(
          key: const ValueKey('collab_conflict_dialog'),
          title: Text('$who saved this $noun while you were working on it'),
          content: SizedBox(
            width: 680,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Everything else from both of you is already combined - '
                  'new items either of you added are all kept. '
                  '${conflicts.length == 1 ? 'One thing was' : '${conflicts.length} '
                      'things were'} changed by both of you, differently. '
                  'Choose what to keep for '
                  '${conflicts.length == 1 ? 'it' : 'each'}.'
                  '${beforeSave ? ' Your save goes ahead once you combine.' : ''}',
                  style: theme.textTheme.bodyMedium,
                ),
                // ONE SIDE FOR THE LOT: a sync from the share can bring a
                // dozen of these at once, and choosing them one by one when
                // the answer is "the share's, all of it" is busywork. It only
                // ticks the choices - Combine is still pressed by a person.
                if (conflicts.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        OutlinedButton.icon(
                          key: const ValueKey('collab_conflict_all_theirs'),
                          icon: const Icon(Icons.cloud_download_outlined,
                              size: 18),
                          label: Text(who.toLowerCase().startsWith('the ')
                              ? 'Take all from ${who.toLowerCase()}'
                              : 'Take all of $who\'s'),
                          onPressed: () => setState(() {
                            for (final c in conflicts) {
                              choices[c.path] = MergeSide.theirs;
                            }
                          }),
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('collab_conflict_all_mine'),
                          icon: const Icon(Icons.person_outline, size: 18),
                          label: const Text('Keep all of yours'),
                          onPressed: () => setState(() {
                            for (final c in conflicts) {
                              choices[c.path] = MergeSide.mine;
                            }
                          }),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final c in conflicts)
                        Card(
                          key: ValueKey('collab_conflict_${c.path}'),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  describeMergePlace(c.path, doc),
                                  style: theme.textTheme.titleSmall,
                                ),
                                if (c.base != null)
                                  Text(
                                    'Before either of you changed it: '
                                    '${describeMergeValue(c.base)}',
                                    style: theme.textTheme.bodySmall
                                        ?.copyWith(color: muted),
                                  ),
                                RadioGroup<MergeSide>(
                                  groupValue: choices[c.path],
                                  onChanged: (v) =>
                                      setState(() => choices[c.path] = v),
                                  child: Column(
                                    children: [
                                      if (c.canKeepBoth)
                                        RadioListTile<MergeSide>(
                                          key: ValueKey(
                                            'collab_both_${c.path}',
                                          ),
                                          dense: true,
                                          value: MergeSide.both,
                                          title: const Text('Keep both'),
                                          subtitle: Text(
                                            c.mine == null || c.theirs == null
                                                ? 'Keeps it, with the change '
                                                      'that was made to it'
                                                : 'Keeps both versions, one '
                                                      'after the other',
                                          ),
                                        ),
                                      RadioListTile<MergeSide>(
                                        key: ValueKey('collab_mine_${c.path}'),
                                        dense: true,
                                        value: MergeSide.mine,
                                        title: Text(side(c.mine, 'Yours')),
                                      ),
                                      RadioListTile<MergeSide>(
                                        key: ValueKey(
                                          'collab_theirs_${c.path}',
                                        ),
                                        dense: true,
                                        value: MergeSide.theirs,
                                        title: Text(
                                          side(c.theirs, '$who\'s'),
                                        ),
                                        subtitle: isTaxMergePath(c.path)
                                            ? Text(
                                                'Overwrites your tax rate of '
                                                '${describeTaxRate(c.mine)}.',
                                                style: TextStyle(
                                                  color: theme
                                                      .colorScheme.tertiary,
                                                ),
                                              )
                                            : null,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (undecided > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '$undecided still to choose.',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(beforeSave ? 'Cancel the save' : 'Not now'),
            ),
            FilledButton(
              key: const ValueKey('collab_conflict_apply'),
              onPressed: undecided > 0
                  ? null
                  : () => Navigator.pop(ctx, {
                      for (final e in choices.entries) e.key: e.value!,
                    }),
              child: Text(beforeSave ? 'Combine and save' : 'Combine'),
            ),
          ],
        );
      },
    ),
  );
}

/// Shows the controller's notices - somebody opened this, somebody saved -
/// as snack bars. Wrapped once round the page.
class CollabNoticeListener extends StatefulWidget {
  final Widget child;

  const CollabNoticeListener({super.key, required this.child});

  @override
  State<CollabNoticeListener> createState() => _CollabNoticeListenerState();
}

class _CollabNoticeListenerState extends State<CollabNoticeListener> {
  StreamSubscription<CollabNotice>? _sub;

  /// When each message was last shown: the same words again within a couple
  /// of minutes are left to the chips at the top.
  final Map<String, DateTime> _shown = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sub ??= context.read<AppStateProvider>().collab.notices.listen((n) {
      if (!mounted) return;
      final now = DateTime.now();
      final last = _shown[n.message];
      if (last != null && now.difference(last) < const Duration(minutes: 2)) {
        return;
      }
      _shown[n.message] = now;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 6),
          content: Row(
            children: [
              const Icon(Icons.people_alt_outlined, color: Colors.white70),
              const SizedBox(width: 12),
              Expanded(child: Text(n.message)),
            ],
          ),
        ),
      );
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

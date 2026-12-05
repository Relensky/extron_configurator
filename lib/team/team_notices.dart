import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'chat_format.dart';
import 'team_chat.dart';
import 'team_host.dart';
import 'team_widgets.dart';

// ============================================================================
// [TEAM KIT - NOTICES]: what a new message looks like when the chat is shut,
// and the chat's icon - the same in every app.
//
//   showTeamMessageNotice  a floating card: the writer's picture, name and
//                          app, where it was posted, two lines of it, Reply
//   TeamUnreadIcon         the chat icon: a bubble, a count that pulses while
//                          there is something unread, a red @ for a mention
// ============================================================================

/// Where [m] was posted, for a notice: '' for this app's own conversation,
/// ' in All CTS apps' / ' in <another app>', ' (direct)', ' in <group>',
/// ' about <room / topic>'.
String teamWhereText(TeamChat chat, TeamMessage m) =>
    m.channel == appChannel(TeamHost.appId)
        ? ''
        : m.channel == kChatAllApps || appOfChannel(m.channel) != null
            ? ' in ${chat.labelOf(m.channel)}'
            : m.channel.startsWith('dm:')
                ? ' (direct)'
                : m.channel.startsWith('group:')
                    ? ' in ${chat.labelOf(m.channel)}'
                    : ' about ${chat.labelOf(m.channel)}';

/// Shows [m] as a floating card over the app. [onReply] opens the chat on
/// its thread.
void showTeamMessageNotice(
  BuildContext context,
  TeamChat chat,
  TeamMessage m, {
  required VoidCallback onReply,
  Duration duration = const Duration(seconds: 7),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final forMe = chat.isForMe(m);
  final words = m.text.isNotEmpty
      ? ChatFormat.plain(m.text)
      : (m.attachments.isNotEmpty ? 'Sent a picture' : '');
  final where = teamWhereText(chat, m).trim();
  final accent = forMe ? scheme.error : scheme.primary;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      key: const ValueKey('team_message_notice'),
      behavior: SnackBarBehavior.floating,
      width: 480,
      duration: duration,
      elevation: 8,
      padding: EdgeInsets.zero,
      backgroundColor: scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: accent.withValues(alpha: 0.6), width: 1.5),
      ),
      content: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(clipBehavior: Clip.none, children: [
              TeamAvatar(m.user, size: 36),
              if (forMe)
                Positioned(
                  right: -4,
                  bottom: -4,
                  child: CircleAvatar(
                    radius: 9,
                    backgroundColor: scheme.error,
                    child: Icon(
                        m.channel.startsWith('dm:')
                            ? Icons.mail
                            : Icons.alternate_email,
                        size: 11,
                        color: scheme.onError),
                  ),
                ),
            ]),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(m.who,
                          style: theme.textTheme.titleSmall?.copyWith(
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w700)),
                      TeamAppTag(m.app),
                      if (where.isNotEmpty)
                        Text(where,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(words,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: scheme.onSurface)),
                  const SizedBox(height: 6),
                  FilledButton.tonalIcon(
                    key: const ValueKey('team_message_reply'),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () {
                      messenger.hideCurrentSnackBar();
                      onReply();
                    },
                    icon: const Icon(Icons.reply, size: 16),
                    label: const Text('Reply'),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Dismiss',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close, size: 18, color: scheme.onSurfaceVariant),
              onPressed: messenger.hideCurrentSnackBar,
            ),
          ],
        ),
      ),
    ));
  TeamHost.log('[TEAM] notice: ${m.who}${teamWhereText(chat, m)}');
}

/// The color opposite [accent] on the color wheel, for the unread count on
/// a button filled with [accent]: it stands out from the button whatever
/// accent a host picks, where white on a light accent all but vanished. A
/// gray accent has no hue to turn, so it gets the opposite lightness.
Color teamComplementOf(Color accent) {
  final hsl = HSLColor.fromColor(accent);
  if (hsl.saturation < 0.15) {
    return hsl.withLightness(hsl.lightness > 0.5 ? 0.25 : 0.8).toColor();
  }
  return hsl
      .withHue((hsl.hue + 180) % 360)
      .withSaturation(hsl.saturation < 0.6 ? 0.6 : hsl.saturation)
      .withLightness(hsl.lightness.clamp(0.45, 0.6))
      .toColor();
}

/// Black or white, whichever reads on [fill].
Color teamInkOn(Color fill) =>
    ThemeData.estimateBrightnessForColor(fill) == Brightness.dark
        ? Colors.white
        : Colors.black;

/// The chat's icon: a bubble; with unread messages a bubble with lines and
/// a count; with a mention a red @ and its count.
/// [CHAT ICON 1.71.28]: rounded icons (Material Symbols, weight 600) like the
/// top bar's, and a small count in a cut-out ring of [badgeBorder] (the
/// colour behind it) instead of the white-edged, glowing pill. The count
/// pops once when it appears or goes up, then holds still.
class TeamUnreadIcon extends StatefulWidget {
  const TeamUnreadIcon({
    super.key,
    required this.unread,
    required this.mentions,
    this.open = false,
    this.active = false,
    this.color,
    this.badgeBorder,
    this.pillColor,
    this.onPillColor,
    this.size = 24,
  });

  final int unread;
  final int mentions;

  /// The chat is showing: a close icon instead (the floating button).
  final bool open;

  /// The chat is showing: the bubble filled in (a top bar button, which
  /// takes its colour from the button's style).
  final bool active;
  final Color? color;

  /// The colour behind the icon, for the ring around the count. Null: the
  /// page's background.
  final Color? badgeBorder;

  /// The count's fill and ink, for a host that colors the button
  /// itself; null keeps amber, or red for a mention.
  final Color? pillColor;
  final Color? onPillColor;
  final double size;

  @override
  State<TeamUnreadIcon> createState() => _TeamUnreadIconState();
}

class _TeamUnreadIconState extends State<TeamUnreadIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 600));

  bool get _counting =>
      !widget.open && !widget.active && (widget.unread > 0 || widget.mentions > 0);

  int _seenUnread = 0;
  int _seenMentions = 0;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant TeamUnreadIcon old) {
    super.didUpdateWidget(old);
    _sync();
  }

  /// One pop when the count appears or goes up. (It used to pulse for as
  /// long as anything was unread - an app left open overnight with one
  /// unread message drew 60 frames a second all night for it.)
  void _sync() {
    final bool more = widget.unread > _seenUnread ||
        widget.mentions > _seenMentions;
    _seenUnread = widget.unread;
    _seenMentions = widget.mentions;
    if (_counting && more) {
      _pop.forward(from: 0);
    } else if (!_counting) {
      _pop
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mention = widget.mentions > 0;
    // A mention is the bubble with lines too; its count says "@" (an @ icon
    // under an "@1" said it twice).
    // [CHAT LINES 1.71.28]: with something unread the bubble has lines in
    // it - drawn here rather than the font's "chat" glyph, so that they can
    // write themselves in, one after another, as a message comes in.
    final lines = !widget.open &&
        !widget.active &&
        (widget.unread > 0 || mention);
    final icon =
        widget.open ? Symbols.close_rounded : Symbols.chat_bubble_rounded;
    final count = mention ? widget.mentions : widget.unread;
    // On a red button (a mention on the floating chat button) a red count
    // would vanish: white with red writing there.
    final onRed = mention && widget.color == Colors.white;
    final pill = widget.pillColor ??
        (onRed
            ? Colors.white
            : mention
                ? scheme.error
                : const Color(0xFFFFB300));
    final onPill = widget.onPillColor ??
        (onRed
            ? scheme.error
            : mention
                ? scheme.onError
                : Colors.black);
    final ring = widget.badgeBorder ?? Theme.of(context).scaffoldBackgroundColor;
    return SizedBox(
      width: widget.size + 12,
      height: widget.size + 8,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          // [CHAT NUDGE 1.71.28]: the bubble hops and tips side to side as
          // a new message comes in.
          AnimatedBuilder(
            animation: _pop,
            builder: (context, child) {
              final t = _pop.value;
              if (t == 0 || t == 1) return child!;
              final fade = 1 - t;
              return Transform.translate(
                offset: Offset(0, -3.0 * math.sin(math.pi * t)),
                child: Transform.rotate(
                    angle: math.sin(t * math.pi * 4) * 0.18 * fade,
                    child: child),
              );
            },
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: widget.active ? 1.0 : 0.0),
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              builder: (context, fill, _) {
                final glyph = Icon(icon,
                    size: widget.size,
                    weight: 600,
                    fill: fill,
                    color: widget.color);
                if (!lines) return glyph;
                return AnimatedBuilder(
                  animation: _pop,
                  child: glyph,
                  builder: (context, child) => CustomPaint(
                    foregroundPainter: _ChatLinesPainter(
                      // Still (or before any message came in): all there.
                      _pop.isAnimating ? _pop.value : 1,
                      widget.color ??
                          IconTheme.of(context).color ??
                          Colors.black,
                    ),
                    child: child,
                  ),
                );
              },
            ),
          ),
          if (_counting)
            Positioned(
              right: -1,
              top: -3,
              child: ScaleTransition(
                // Up to 130% and back in one go.
                scale: TweenSequence([
                  TweenSequenceItem(
                      tween: Tween(begin: 1.0, end: 1.3)
                          .chain(CurveTween(curve: Curves.easeOut)),
                      weight: 35),
                  TweenSequenceItem(
                      tween: Tween(begin: 1.3, end: 1.0)
                          .chain(CurveTween(curve: Curves.easeInOut)),
                      weight: 65),
                ]).animate(_pop),
                child: Container(
                  constraints: const BoxConstraints(minWidth: 17),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 0.5),
                  decoration: BoxDecoration(
                    color: pill,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: ring, width: 1.5),
                  ),
                  child: Text(
                    count > 99 ? '99+' : (mention ? '@$count' : '$count'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: onPill,
                        fontSize: 9.5,
                        height: 1.25,
                        fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// [CHAT LINES 1.71.28]: the three lines of the font's "chat" glyph (on a
/// 24 grid: 1.5 thick, centred at y 6.75 / 10.05 / 13.25, x 6-18 with the
/// last stopping at 13.8, round ends), each drawn left to right in turn as
/// [t] goes 0 to 1.
class _ChatLinesPainter extends CustomPainter {
  final double t;
  final Color color;
  _ChatLinesPainter(this.t, this.color);

  static const _lines = [
    (6.75, 6.0, 18.0),
    (10.05, 6.0, 18.0),
    (13.25, 6.0, 13.8),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.shortestSide / 24;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5 * u
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < _lines.length; i++) {
      // Each line takes 40% of the time, starting 20% after the last.
      final p = Curves.easeOut
          .transform(((t - i * 0.2) / 0.4).clamp(0.0, 1.0));
      if (p == 0) continue;
      final (y, x0, x1) = _lines[i];
      final a = x0 + 0.75; // the round end reaches back to x0
      final b = a + (x1 - 0.75 - a) * p;
      canvas.drawLine(Offset(a * u, y * u), Offset(b * u, y * u), paint);
    }
  }

  @override
  bool shouldRepaint(_ChatLinesPainter old) =>
      old.t != t || old.color != color;
}

/// [TEAM WAVE 1.71.28]: the Team button's people. When [waves] goes up
/// (the count of others online: someone came online) they wave: two little hops with a tilt from
/// side to side, settling back.
class WavingSymbol extends StatefulWidget {
  final Widget child;
  final int waves;
  const WavingSymbol({super.key, required this.waves, required this.child});

  @override
  State<WavingSymbol> createState() => _WavingSymbolState();
}

class _WavingSymbolState extends State<WavingSymbol>
    with SingleTickerProviderStateMixin {
  static const Duration duration = Duration(milliseconds: 800);
  late final AnimationController _c =
      AnimationController(vsync: this, duration: duration);

  @override
  void didUpdateWidget(covariant WavingSymbol old) {
    super.didUpdateWidget(old);
    if (widget.waves > old.waves) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (context, child) {
          final t = _c.value;
          if (t == 0 || t == 1) return child!;
          final fade = 1 - t;
          // Two hops up (3 pt) ...
          final hop = -3.0 * math.sin(t * math.pi * 2).abs() * fade;
          // ... and a tilt one way then the other, like a wave.
          final tilt = math.sin(t * math.pi * 4) * 0.22 * fade;
          return Transform.translate(
            offset: Offset(0, hop),
            child: Transform.rotate(angle: tilt, child: child),
          );
        },
      );
}

/// [TEAM KIT - NOTICES]: shows [showTeamMessageNotice] for messages that are
/// for this person (a mention, a direct or group message) or about the room
/// on screen ([hereRoom]), while the chat is not showing their thread. Wrap
/// the page in it, under the Scaffold. An app that handles
/// [TeamChat.onIncoming] itself (the dashboard) does not need it.
class TeamNoticeListener extends StatefulWidget {
  const TeamNoticeListener({super.key, required this.child, this.hereRoom});

  final Widget child;
  final String Function()? hereRoom;

  @override
  State<TeamNoticeListener> createState() => _TeamNoticeListenerState();
}

class _TeamNoticeListenerState extends State<TeamNoticeListener> {
  TeamChat? _hooked;

  @override
  void initState() {
    super.initState();
    _hook();
  }

  /// The chat may start after the page does: looked for again until it is
  /// there.
  void _hook() {
    if (!mounted) return;
    final chat = Team.chat;
    if (chat == null) {
      // Never under a test: the chat does not start there, and a waiting
      // timer fails the test.
      if (!Platform.environment.containsKey('FLUTTER_TEST')) {
        Future<void>.delayed(const Duration(seconds: 2), _hook);
      }
      return;
    }
    if (identical(chat, _hooked)) return;
    _hooked = chat;
    chat.onIncoming = _onMessage;
  }

  void _onMessage(TeamMessage m) {
    final chat = _hooked;
    if (!mounted || chat == null) return;
    final here = widget.hereRoom?.call() ?? '';
    final forMe = chat.isForMe(m);
    final aboutHere = here.isNotEmpty && m.channel == roomChannel(here);
    if (!forMe && !aboutHere) return;
    if (TeamChatPanel.instance.isOpen && chat.channel == m.channel) return;
    showTeamMessageNotice(context, chat, m,
        onReply: () =>
            TeamChatPanel.instance.open(context, channel: m.channel));
  }

  @override
  void dispose() {
    if (_hooked?.onIncoming == _onMessage) _hooked?.onIncoming = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

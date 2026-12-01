// ============================================================================
// [MAC APP LINKS]: roomconfigbuilder://openProject?file=<path>&room=<id>
//
// On Windows the other CTS apps start or reach this program with a request
// (lib/team/team_app_launch.dart): 'openProject' {file, room} from a project
// tag, 'openRoom' {room, file} from the CTS Dashboard's Working on list. A
// Mac can't start another app's program that way, so there they open this
// link instead and macOS brings this app to the front with it - the same as
// ctsdashboard:// and instructorcontact:// for the other two.
//
// The native side (macos/Runner/AppDelegate.swift, AppLinksPlugin) keeps links
// that arrive before Dart is listening; [listen] takes those, then is told
// of each later one. Every link becomes the same (action, args) a desktop
// request carries, so one handler serves both.
// ============================================================================

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

class AppLinks {
  AppLinks._();

  static const MethodChannel _channel = MethodChannel('rcb/links');

  /// The link scheme this app answers to.
  static const String scheme = 'roomconfigbuilder';

  /// The requests a link can carry, in their real case.
  static const List<String> knownActions = ['openProject', 'openRoom', 'open'];

  /// Calls [onRequest] with (action, args) for each link this app is opened
  /// with - the one that started it included. Does nothing off iOS.
  static Future<void> listen(
    void Function(String action, Map<String, String> args) onRequest,
  ) async {
    // [MAC APP LINKS]: a Mac gets them too (macos/Runner/AppDelegate.swift).
    if (!Platform.isIOS && !Platform.isMacOS) return;
    void handle(Object? link) {
      final request = parse('$link');
      if (request != null) onRequest(request.$1, request.$2);
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open') handle(call.arguments);
    });
    try {
      final pending =
          await _channel.invokeListMethod<String>('takePending') ?? const [];
      pending.forEach(handle);
    } catch (_) {
      // No native side (a test): nothing was waiting.
    }
  }

  /// roomconfigbuilder://openroom?room=BSS%20110 -> ('openRoom', {room:
  /// 'BSS 110'}); null for anything else.
  static (String, Map<String, String>)? parse(String link) {
    final uri = Uri.tryParse(link.trim());
    if (uri == null || uri.scheme.toLowerCase() != scheme) return null;
    // Uri lower-cases the host ('openroom'), and the actions are camelCase
    // ('openRoom'), so the action is read from the link as typed.
    final typed = RegExp(r'^[^:]+://([^/?#]+)').firstMatch(link.trim())?[1];
    final action = uri.host.isNotEmpty
        ? (typed ?? uri.host)
        : uri.pathSegments.firstOrNull ?? '';
    if (action.isEmpty) return null;
    // The other apps build the link with Uri, which lower-cases the host
    // ('openroom'): the known actions are matched without case.
    final known = [
      for (final a in knownActions)
        if (a.toLowerCase() == action.toLowerCase()) a,
    ];
    return (
      known.isEmpty ? action : known.first,
      Map<String, String>.of(uri.queryParameters),
    );
  }
}

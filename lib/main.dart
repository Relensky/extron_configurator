import 'dart:math' as math;
import 'notes_window.dart';
import 'team/team_claims_widgets.dart';
import 'team/team_app_launch.dart';
import 'services/app_links.dart';
import 'team/team_host.dart' show TeamHost;
import 'team/team_notices.dart';
import 'team/team_widgets.dart';
import 'team_setup.dart';
import 'hover_fade.dart';
import 'collapsible_bar.dart';
import 'edge_tab.dart';
import 'form_factor.dart';
import 'phone_tab_bar.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'third_party/auris/auris.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:path/path.dart' as path;

import 'file_dialogs.dart';
import 'app_logger.dart';
import 'agent_api/agent_api_server.dart';
import 'app_snack.dart';
import 'app_updates.dart';
import 'log_viewer/log_viewer.dart';
import 'log_viewer/log_viewer_platform.dart' show describeOperatingSystem;
import 'settings_kit/settings_kit.dart';
import 'settings_roaming_ui.dart';
// The settings page's cards, for code and tests that reached them here.
export 'settings_kit/settings_kit.dart' show SettingsSection;
import 'updater/update_widgets.dart';
import 'campus_file.dart';
import 'recent_files.dart' show RecentKind;
import 'recent_files_menu.dart';
import 'campus_lifecycle_view.dart'
    show showCampusLifecycle, showCampusLifecycleFile, showNewCampus;
import 'app_activity.dart';
import 'app_scale.dart';
import 'session_end_guard.dart';
import 'responsive.dart';
import 'room_review.dart' show RoomReviewMenu;
import 'app_state.dart';
import 'preset_library_panel.dart';
import 'room_preset_save_dialog.dart';
import 'avatar_settings.dart';
import 'cost_estimate.dart' show trimNumber;
import 'changelog.dart';
import 'av_device_library.dart';
import 'av_only_notice.dart';
import 'av_flow_view.dart';
import 'contrast.dart';
import 'pinned_grid.dart' show gridMetric;
import 'error_reporting.dart';
import 'conversion_preview_view.dart';
import 'cost_estimate_view.dart';
import 'cost_estimate_actions.dart';
import 'collab/collab_widgets.dart';
import 'delivery_locations_dialog.dart';
import 'deploy_build.dart';
import 'vendor_book_dialog.dart';
import 'device_editor_view.dart';
import 'device_info_editor.dart';
import 'flow_rules_view.dart';
import 'schema_editor_view.dart';
import 'device_start_wizard.dart';
import 'cabling_view.dart';
import 'color_wheel_picker.dart';
import 'floor_plan_view.dart';
import 'wall_elevation_view.dart';
import 'model_defaults_dialog.dart';
import 'online_copy_dialog.dart';
import 'in_app_browser.dart';
import 'app_paths.dart' show userDataDirOrNull;
import 'ios_file_browser.dart';
import 'ios_share_button.dart';
import 'ios_seed.dart';
import 'mobile_sign_in.dart';
import 'services/ios_share.dart';
import 'services/mac_share.dart';
import 'trackpad_pinch_zoom.dart';
import 'settings_kit/settings_kit_platform.dart' as kit_platform;
import 'services/share_sync.dart';
import 'project_search.dart';
import 'google_sheets_export.dart' show kBuiltInGoogleClientId;
import 'title_bar_style.dart';
import 'undo_bar.dart'
    show ToolbarUndoButtons, ToolbarUndoTarget, toolbarUndoTarget;
import 'nav_rail.dart';
import 'project_room_picker.dart';
import 'project_history_view.dart' show showHistoryDialog;
import 'estimate_settings_section.dart';
import 'display_watch.dart';
import 'help_view.dart';
import 'find_in_page.dart';
import 'keyboard_shortcuts.dart';
import 'keyboard_shortcuts_settings.dart';
import 'quote_scanner_view.dart' show showQuoteScanner;
import 'project_view.dart';
import 'new_room_dialog.dart';
import 'rack_tab_view.dart';
import 'room_photos_view.dart';
import 'room_project_view.dart';
import 'csdu_background.dart' show csduProcesses, describeCsdu, killCsduProcesses;
import 'dialog_title.dart';
import 'settings_path_field.dart';
import 'device_manuals.dart' show kDashboardManualsFolder;
import 'recovery_dialog.dart';
import 'save_actions.dart';
import 'dynamic_devices_view.dart';
import 'schematic_view.dart';
import 'setup_wizard_view.dart';
import 'json_editor_view.dart';
import 'legible_theme.dart';
import 'theme_polish.dart';
import 'lifecycle_view.dart';
import 'screenshot_tools.dart';
import 'search_match.dart';
import 'side_pane.dart';
import 'system_settings_view.dart';
import 'tab_export.dart';
import 'workbook_export.dart';

Future<void> main(List<String> args) async {
  // FIRST, before anything that could throw. See error_reporting.dart: without
  // these, an unhandled error in a release build goes to a console that a
  // double-clicked .exe does not have, and the log this app asks people to send
  // in never hears about it.
  installGlobalErrorHandlers();
  // THE NOTES WINDOW is this app started again with its own flag - see
  // notes_window.dart. It runs nothing else: no log session, no team
  // requests, no second copy of the app's state.
  if (args.length >= 2 && args.first == kNotesPopoutFlag) {
    await runNotesPopout(args[1]);
    return;
  }
  // iOS: the shipped data files go into the app's Documents folder before
  // anything reads them - see ios_seed.dart. Does nothing on the desktop.
  seedIosDocuments();
  // macOS: the CTS share as Finder mounts it (/Volumes/ATEC), so the
  // \\doit-files paths the app holds open there. See services/mac_share.dart.
  if (Platform.isMacOS) await MacShare.restore();
  // The settings kit's "is it there" checks (App Config, first-run setup)
  // look where this device reaches the share.
  kit_platform.kitPathOnThisDevice = sharePath;
  // iOS: the CTS share picked on an earlier run (or its offline copy), then
  // who is using the device - both before the app state is made, which takes
  // its paths and its identity when it is created. See services/ios_share.dart
  // and mobile_sign_in.dart.
  // macOS: the Finder mount found above, or - with no share - the copy of it
  // kept on this Mac, the same offline copy and sync as the iPad's.
  if (Platform.isIOS || Platform.isMacOS) {
    WidgetsFlutterBinding.ensureInitialized();
    await IosShare.restore();
    if (Platform.isIOS) {
      await ensureMobileSignIn();
      IosFileBrowser.contextOf =
          () => RoomConfigApp.navigatorKey.currentContext;
    }
    // Files changed here and on the share are held, not combined: say so,
    // with the way to review them.
    // A FILE WAITING FOR ITS COMBINE IS SAID ONCE. The sync runs every
    // minute and held the file again each time, so the same message came back
    // over and over. Now it shows when a file is first held, when that file is
    // opened, and when it is changed here again (saved) - and otherwise the
    // red count on the cloud button is the reminder.
    final heldTold = <String, DateTime?>{};
    DateTime? copyTime(String rel) {
      try {
        return File(path.join(IosShare.mirrorRoot, rel)).statSync().modified;
      } catch (_) {
        return null;
      }
    }
    void tellHeld(List<String> rels) {
      final context = RoomConfigApp.navigatorKey.currentContext;
      if (context == null || !context.mounted || rels.isEmpty) return;
      for (final r in rels) {
        heldTold[r] = copyTime(r);
      }
      final n = rels.length;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        duration: const Duration(seconds: 12),
        content: Text('$n file${n == 1 ? ' was' : 's were'} changed on this '
            'device and on the share. Nothing was combined - review '
            '${n == 1 ? 'it' : 'them'} to decide.'),
        action: SnackBarAction(
          label: 'Review',
          onPressed: () => showIosSharePanel(context),
        ),
      ));
    }
    ShareSync.onSynced = (result) {
      // Reviewed or gone: forget it, so a new clash is told again.
      heldTold.removeWhere((r, _) => !ShareSync.status.value.held.contains(r));
      tellHeld([
        for (final r in result.held)
          if (!heldTold.containsKey(r) || heldTold[r] != copyTime(r)) r,
      ]);
    };
    ShareSync.onHeldOpened = tellHeld;
    ShareSync.start();
    // The page toolbars start folded to their names on a tablet: open, they
    // filled the top half of the screen and the floor plan under them could
    // not be read. Each opens with a tap, and stays open while the app runs.
    if (Platform.isIOS) BarFolds.setAll(kMobileStartFolded, true);
    _syncOnResume = AppLifecycleListener(onResume: ShareSync.resumed);
  }
  // [TEAM KIT]: lib/team/ (shared with the CTS Dashboard and Instructor
  // Contact) plugged in - see team_setup.dart.
  setUpTeamKit();
  // [TEAM KIT - WORKING ON]: a room tag on the team page opens that room
  // when it is on the open project (see openTeamRoomTag); other kinds (the
  // dashboard's tickets) stay plain text here.
  TeamHost.canOpenClaim = (kind) => kind.toLowerCase() == 'room';
  TeamHost.openClaim = (kind, id, label) {
    final context = RoomConfigApp.navigatorKey.currentContext;
    if (context == null || kind.toLowerCase() != 'room') return;
    openTeamRoomTag(context, id);
  };
  // [TEAM KIT - APP REQUESTS]: the other CTS apps ask this one to open a
  // project file - a project tag's link on their team page, or this app's
  // own (teamOpenProject): 'openProject' {file, room}. Handed to the running
  // copy, or this copy started with `--request` - or with a project file on
  // its own on the command line.
  // 'openRoom' {room, file}: a room tag made here, from the dashboard's
  // "Working on" list - its project or room configuration file, or the room
  // found by name (openTeamRoomRequest).
  TeamHost.onAppRequest = (action, args) {
    if (action == 'openRoom') {
      _whenAppReady((context) => openTeamRoomRequest(
          context, args['room'] ?? '',
          file: args['file'] ?? ''));
      return;
    }
    if (action != 'openProject') return;
    _whenAppReady((context) => openTeamProjectFile(
        context, args['file'] ?? '',
        roomId: args['room'] ?? ''));
  };
  TeamAppLaunch.listen(startupArgs: args);
  // An agent's edits say so on screen - see lib/agent_api.
  AgentApiServer.instance.onWrite = _showAgentWrite;
  // [MAC APP LINKS]: on a Mac the same requests arrive as links -
  // roomconfigbuilder://openProject?file=... (services/app_links.dart).
  unawaited(
    AppLinks.listen((action, a) {
      unawaited(AppLogger.logInfo('Link from another app: $action $a'));
      TeamHost.onAppRequest?.call(action, a);
    }),
  );
  final startupFile = _projectFileArg(args);
  if (startupFile != null) {
    TeamHost.onAppRequest?.call('openProject', {'file': startupFile});
  }
  // One log file per session, with a header, a heartbeat and an audit of the
  // last session. See app_logger.dart.
  AppLogger.startSession();
  // Marks where each session starts in the log. Crashes the Dart handlers
  // cannot see are logged by windows/runner/crash_log.cpp.
  // The OS as people know it: Platform.operatingSystemVersion says "Windows
  // 10" on every Windows 11 machine. See lib/log_viewer/os_name.dart.
  unawaited(AppLogger.logInfo(
      'Room Config Builder $kAppVersion started on ${describeOperatingSystem()}.'));
  if (Platform.isMacOS) {
    unawaited(AppLogger.logInfo(MacShare.active
        ? 'Mac share: ${MacShare.mountRoot}'
        : 'Mac share not in use: ${MacShare.problem ?? 'unknown'}'));
    if (IosShare.active) {
      unawaited(AppLogger.logInfo(IosShare.offline
          ? 'Mac share: working offline from ${IosShare.mirrorRoot}'
          : 'Mac share: offline copy kept in ${IosShare.mirrorRoot}'));
    }
    // Connected after start-up (the Finder sign-in): the share again, and
    // what was changed here meanwhile goes up with the next sync.
    MacShare.onMounted = () async {
      final root = MacShare.mountRoot;
      unawaited(AppLogger.logInfo('Mac share connected: $root'));
      if (root == null || !await IosShare.useMacMount(root)) return;
      AppStateProvider.forgetShareChecks();
      unawaited(ShareSync.syncNow());
      final context = RoomConfigApp.navigatorKey.currentContext;
      if (context == null || !context.mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
        duration: Duration(seconds: 8),
        content: Text('Connected to the CTS share. Changes you made offline '
            'are on their way to it now.'),
      ));
    };
  }
  // Sign-ins made in the built-in browser are kept here, per user.
  final dataDir = userDataDirOrNull();
  if (dataDir != null) {
    InAppBrowser.userDataFolder = path.join(dataDir, 'WebView2');
  }
  runApp(
    ChangeNotifierProvider(
      create: (_) => AppStateProvider(),
      child: const RoomConfigApp(),
    ),
  );
  // Notes stalls, slow frames, screen changes and the key before a close -
  // a screen that froze or went black left nothing in the log otherwise.
  DisplayWatch.instance.start();
  // Minimized, hidden or locked: background polling pauses - see
  // app_activity.dart.
  AppActivity.instance.start();
  // Holds the interface size through a window drag - see app_scale.dart.
  AppScale.listenForWindowMoves();
  // Looks for a newer release just after launch, and again every half hour
  // once the user is not in the middle of an edit. See app_updates.dart.
  unawaited(appUpdater.start());
  UserActivityWatcher(appUpdater).start();
}

/// iOS: syncs the offline copy when the app comes back to the front.
// ignore: unused_element
AppLifecycleListener? _syncOnResume;

/// A project file named on its own on the command line (`room_config_builder
/// <file>.json`), or null.
String? _projectFileArg(List<String> args) {
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (a.startsWith('--')) {
      if (a == TeamAppRequest.flag) i++;
      continue;
    }
    if (a.toLowerCase().endsWith('.json') && File(a).existsSync()) return a;
  }
  return null;
}

/// Runs [run] once the window is up and its settings read (no first-run or
/// settings-sync question still to come) - for a request that arrives at
/// start-up. Gives up after two minutes.
void _whenAppReady(void Function(BuildContext context) run, [int tries = 0]) {
  final context = RoomConfigApp.navigatorKey.currentContext;
  if (context != null && context.mounted) {
    final provider = context.read<AppStateProvider>();
    if (provider.settingsLoaded &&
        !provider.firstRunSetupNeeded &&
        !provider.settingsRoamingChoicePending) {
      run(context);
      return;
    }
  }
  if (tries >= 240) return;
  Future.delayed(const Duration(milliseconds: 500),
      () => _whenAppReady(run, tries + 1));
}

class RoomConfigApp extends StatelessWidget {
  const RoomConfigApp({super.key});

  /// The app's one navigator, so a shortcut registered ABOVE it can still open
  /// a dialog inside it — see [_helpShortcuts].
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  /// The Ctrl+F find bar, opened from [_helpShortcuts].
  static final GlobalKey<FindInPageState> findKey =
      GlobalKey<FindInPageState>();

  /// The swatches offered by the Auris accent picker. Amber first (the
  /// package's canonical accent), then HUD-intensity alternates.
  static const List<Color> aurisSwatches = [
    Color(0xFFF0A500), // amber (Auris default)
    Color(0xFF35E0C0), // teal
    Color(0xFFE0409A), // magenta
    Color(0xFFE84838), // red
    Color(0xFF6AB880), // green
    Color(0xFF4FC3F7), // blue
    Color(0xFFB388FF), // violet
    Color(0xFF8AABB0), // slate
  ];

  /// The swatches offered by the Classic color picker (App Config and the
  /// first-run setup dialog). Material primaries, stored as RRGGBB hex.
  static const List<Color> classicSwatches = [
    Color(0xFFF44336), // red
    Color(0xFFE91E63), // pink
    Color(0xFF9C27B0), // purple
    Color(0xFF673AB7), // deep purple
    Color(0xFF3F51B5), // indigo
    Color(0xFF2196F3), // blue
    Color(0xFF03A9F4), // light blue
    Color(0xFF00BCD4), // cyan
    Color(0xFF009688), // teal
    Color(0xFF4CAF50), // green
    Color(0xFF8BC34A), // light green
    Color(0xFFFFC107), // amber
    Color(0xFFFF9800), // orange
    Color(0xFFFF5722), // deep orange
    Color(0xFF795548), // brown
    Color(0xFF607D8B), // blue gray
  ];

  /// Parses a stored RRGGBB hex into a Color (falls back to [fallback]).
  static Color parseHexColor(String hex,
      {Color fallback = const Color(0xFF2196F3)}) {
    final v = int.tryParse(hex, radix: 16);
    return v == null ? fallback : Color(0xFF000000 | v);
  }

  /// Resolves the active ThemeData from the Theme Style chosen in App Config
  /// ('classic' | 'auris') plus the dark/light toggle. 'classic' (the
  /// default) is a Material theme generated by flex_color_scheme around the
  /// user's chosen accent color; 'auris' is the sci-fi HUD look built around
  /// its own accent swatch. Classic also takes an optional secondary
  /// element color ('' = Auto, let the theme derive it).
  ///
  /// Whatever comes back is put through [legibleTheme] before it is used.
  /// Both families are generated around a color somebody picked out of a
  /// wheel and neither measures the result — see legible_theme.dart for what
  /// that costs and which pairings it repairs.
  static ThemeData themeFor(String style, bool isDark, String classicColor,
      String aurisColor, String classicSecondary) {
    // Measuring a theme walks many tones; the same settings give the same
    // theme, so the last one is kept.
    final key = (style, isDark, classicColor, aurisColor, classicSecondary);
    if (key == _lastThemeKey) return _lastTheme!;
    final theme = legibleTheme(
      rawThemeFor(style, isDark, classicColor, aurisColor, classicSecondary),
    );
    _lastThemeKey = key;
    return _lastTheme = theme;
  }

  static Object? _lastThemeKey;
  static ThemeData? _lastTheme;

  /// The theme as its generator hands it over, BEFORE it is measured.
  ///
  /// Public for one reason: the contrast test measures this as well as the
  /// finished theme, so the repair pass has to keep proving it is repairing
  /// something. Nothing in the app should paint from it.
  static ThemeData rawThemeFor(String style, bool isDark,
      String classicColor, String aurisColor, String classicSecondary) {
    switch (style) {
      case 'auris':
        // The canonical amber look comes from the package default (null
        // accent) — passing the amber swatch explicitly would re-derive its
        // rungs instead of using the hand-tuned originals.
        final Color? accent = aurisColor.toUpperCase() == 'F0A500'
            ? null
            : parseHexColor(aurisColor, fallback: const Color(0xFFF0A500));
        return polishAuris(isDark
            ? AurisTheme.dark(accent: accent)
            : AurisTheme.light(accent: accent));
      case 'classic':
      default:
        final scheme = FlexSchemeColor.from(
          primary: parseHexColor(classicColor),
          secondary: classicSecondary.isEmpty
              ? null
              : parseHexColor(classicSecondary),
        );
        return polishClassic(isDark
            ? FlexThemeData.dark(colors: scheme.toDark())
            : FlexThemeData.light(colors: scheme));
    }
  }

  @override
  Widget build(BuildContext context) {
    // THE SIX SETTINGS THIS WIDGET IS MADE OF, and nothing else.
    //
    // This is the root MaterialApp: rebuilding it reconciles the entire app
    // below it. Watching the whole provider did that on every announcement it
    // makes — every keystroke in the wizard, every box dropped on a drawing,
    // every price typed into the estimate — to rebuild a theme out of six
    // values that only App Config can change. Selected as a record, which
    // compares by value, so the app is rebuilt when the LOOK of it changes.
    final theme = context.select((AppStateProvider p) => (
          style: p.themeStyle,
          dark: p.isDarkMode,
          classic: p.classicColor,
          auris: p.aurisColor,
          secondary: p.classicSecondary,
          textScale: p.textScale,
          uiScale: p.uiScale,
        ));

    return MaterialApp(
      // Remount the whole tree when crossing the Auris <-> Classic boundary.
      // Auris text styles use inherit: true while Classic's Material
      // defaults use inherit: false, and TextStyle.lerp throws on that
      // mismatch. themeAnimationDuration covers MaterialApp's own
      // cross-fade, but individual widgets (button labels, tab labels)
      // also animate their text styles — a remount skips every in-flight
      // animation. Auris accent changes and the dark/light toggle keep
      // the same key, so those still switch without losing UI state.
      key: ValueKey(theme.style == 'classic'),
      title: 'Deployment Configurator',
      // Style comes from App Config (Classic with a pickable accent color —
      // the default — or the Auris amber/teal/magenta variants); the
      // sun/moon toggle still switches dark <-> light within any style.
      theme: themeFor(
          theme.style,
          theme.dark,
          theme.classic,
          theme.auris,
          theme.secondary),
      themeAnimationDuration: Duration.zero,
      // App-wide text size (App Config > Text Size): scale every text style
      // by wrapping the whole app in a MediaQuery text scaler.
      navigatorKey: navigatorKey,
      // A trackpad pinch (MacBook, precision touchpad) changes the Interface
      // Size; see trackpad_pinch_zoom.dart.
      builder: (context, child) => TrackpadPinchZoom(
        scale: theme.uiScale,
        onScale: (z) => context
            .read<AppStateProvider>()
            .updateSetting('uiScale', '$z'),
        child: _mobileSafeArea(context, AppScale(
        scale: theme.uiScale,
        fitToMonitor: Platform.isWindows &&
            !Platform.environment.containsKey('FLUTTER_TEST'),
        followDevice: isMobileDevice,
        // macOS: its own display scaling, like every other Mac app.
        followSystem: Platform.isMacOS &&
            !Platform.environment.containsKey('FLUTTER_TEST'),
        child: Builder(builder: (scaled) => MediaQuery(
        // Read from INSIDE the scaler (and, on iPad / iPhone, the safe area),
        // so pages and dialogs see the window's size at this Interface Size,
        // as the CTS Dashboard's AppScaleFrame hands down. The outer copy gave
        // the desktop the unscaled size: full-screen dialogs overran or fell
        // short of the window once Interface Size was off 100%.
        data: MediaQuery.of(scaled)
            .copyWith(
          textScaler: TextScaler.linear(theme.textScale),
        ),
        // The "update available" card sits over every tab and never blocks
        // anything; see app_updates.dart.
        child: UpdateNoticeHost(
          updater: appUpdater,
          // fl_chart still reads the theme from package:flutter/material;
          // this hands it the app's colors and text. Drop it once fl_chart
          // moves to material_ui.
          child: _helpShortcuts(
            scaled.select((AppStateProvider p) => p.shortcuts),
            // Ctrl+F's bar sits over every page; see find_in_page.dart.
            FindInPage(
              key: findKey,
              // Away (locked or minimized): every animation stops.
              child: ListenableBuilder(
                listenable: AppActivity.instance,
                builder: (context, child) =>
                    TickerMode(enabled: !AppActivity.away, child: child!),
                // iPhone: dialogs reach nearly edge to edge - the default
                // 40-point margin each side left a phone's dialogs a narrow
                // column of wrapped words.
                // ignore: deprecated_member_use
                child: MaterialUiCompatibilityBridge(
                  child: isPhone(context)
                      ? Theme(
                          data: Theme.of(context).copyWith(
                            dialogTheme: Theme.of(context).dialogTheme.copyWith(
                                  insetPadding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 24),
                                ),
                          ),
                          child: child!,
                        )
                      : child!,
                ),
              ),
            ),
          ),
        ),
      ),
      )))),
      home: const MainDashboard(),
    );
  }

  /// iPad and iPhone: keeps the whole app clear of the status bar, the camera
  /// housing and the home indicator, which the top bar otherwise sits under.
  /// The strip it leaves takes the page's own background. A desktop window has
  /// no such insets, so it is left exactly as it was.
  static Widget _mobileSafeArea(BuildContext context, Widget child) {
    if (!Platform.isIOS && !Platform.isAndroid) return child;
    // SafeArea takes the insets off the padding but leaves the size at the
    // whole screen, and [AppScale] lays the app out at that size - so the
    // bottom of every page ran under the home indicator and was clipped. The
    // size handed down is the space actually left.
    final mq = MediaQuery.of(context);
    final inset = mq.padding;
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: MediaQuery(
          data: MediaQuery.of(context).removePadding(
            removeLeft: true,
            removeTop: true,
            removeRight: true,
            removeBottom: true,
          ).copyWith(
            size: Size(
              (mq.size.width - inset.horizontal).clamp(0, double.infinity),
              (mq.size.height - inset.vertical).clamp(0, double.infinity),
            ),
          ),
          child: child,
        ),
      ),
    );
  }

  /// F1, FROM ANYWHERE, ON EVERY TAB.
  ///
  /// ============================================================================
  ///  WHY IT IS UP HERE AND NOT WITH THE OTHER SHORTCUTS
  /// ============================================================================
  ///  The save and undo keys are bound inside the page, which means they only
  ///  fire once something in the page has taken focus - a field, a button,
  ///  anything clicked. That is fine for them: nobody presses Ctrl+Z before
  ///  they have touched the thing they want undone.
  ///
  ///  Help is the opposite. It is pressed by somebody who has just arrived,
  ///  has not clicked anything, and does not know what to click - which is
  ///  precisely the state in which the primary focus is still the route's own
  ///  scope, an ANCESTOR of the page. A binding inside the page would never see
  ///  the key.
  ///
  ///  MaterialApp's builder inserts above the Navigator, so the key event
  ///  bubbling up out of that scope passes through here. The dialog still has
  ///  to open INSIDE the navigator, which is what [navigatorKey] is for.
  ///
  /// The text-box keys (App Config > Keyboard shortcuts > In a text box) are
  /// bound here too. Below WidgetsApp's own text keys, so these win; with no
  /// text box focused nothing answers them and the key carries on up.
  static Widget _helpShortcuts(KeyboardShortcuts keys, Widget child) =>
      Shortcuts(
    shortcuts: {
      ...textBoxShortcuts(keys),
      for (final k in keys.bindingsFor(Shortcut.help))
        for (final a in k.activators) a: const _OpenHelpIntent(),
      for (final k in keys.bindingsFor(Shortcut.find))
        for (final a in k.activators) a: const _OpenFindIntent(),
      // Undo and redo for when nothing in the page has focus - after
      // clicking a toolbar button like Tidy layout, which does not take it.
      // The page's own binding answers first whenever it can.
      for (final k in keys.bindingsFor(Shortcut.undo))
        for (final a in k.activators) a: const _UndoIntent(redo: false),
      for (final k in keys.bindingsFor(Shortcut.redo))
        for (final a in k.activators) a: const _UndoIntent(redo: true),
    },
    child: Actions(
      actions: {
        ...textBoxActions,
        _UndoIntent: _UndoAction(),
        _OpenFindIntent: CallbackAction<_OpenFindIntent>(
          onInvoke: (_) => findKey.currentState?.open(),
        ),
        _OpenHelpIntent: CallbackAction<_OpenHelpIntent>(
          onInvoke: (_) {
            final context = navigatorKey.currentContext;
            if (context != null) showHelpBook(context);
            return null;
          },
        ),
      },
      child: child,
    ),
  );
}

/// Ctrl+Z / Ctrl+Y with nothing in the page focused - see
/// [RoomConfigApp._helpShortcuts].
class _UndoIntent extends Intent {
  final bool redo;
  const _UndoIntent({required this.redo});
}

class _UndoAction extends Action<_UndoIntent> {
  /// Off in a text box (a dialog's, say), so the key goes on up to the
  /// box's own undo of the typing.
  @override
  bool isEnabled(_UndoIntent intent) =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<EditableText>() ==
      null;

  @override
  Object? invoke(_UndoIntent intent) {
    final context = RoomConfigApp.navigatorKey.currentContext;
    if (context == null) return null;
    _MainDashboardState._undoOnCurrentTab(
      context,
      context.read<AppStateProvider>(),
      redo: intent.redo,
    );
    return null;
  }
}

/// Press F1 - see [RoomConfigApp._helpShortcuts].
class _OpenHelpIntent extends Intent {
  const _OpenHelpIntent();
}

/// Press Ctrl+F - see [FindInPage].
class _OpenFindIntent extends Intent {
  const _OpenFindIntent();
}

class MainDashboard extends StatefulWidget {
  const MainDashboard({super.key});

  @override
  State<MainDashboard> createState() => _MainDashboardState();
}

class _MainDashboardState extends State<MainDashboard> {
  bool _setupDialogShown = false; // Prompt at most once per app session
  bool _roamingDialogShown = false; // [SETTINGS ROAMING]: likewise

  /// Wraps the main content area so it can be captured to an image for the
  /// screenshot annotator.
  final GlobalKey _captureKey = GlobalKey();

  /// The whole window - the bars, the rail, the page and a docked chat -
  /// for the screenshot button. [_captureKey] is the page alone.
  final GlobalKey _screenKey = GlobalKey();

  /// THE WINDOW'S X BUTTON, INTERCEPTED.
  ///
  /// Flutter's desktop embedders ask the app before the window closes, and
  /// [AppLifecycleListener.onExitRequested] is where that question arrives.
  /// Answering [ui.AppExitResponse.cancel] keeps the window open, which is
  /// what makes an "are you sure" possible at all — without it the config,
  /// four drawings and an estimate go with the window, and the first anybody
  /// knows about it is the next morning.
  ///
  /// Only ever asks when there is something to lose: a session with everything
  /// saved closes as immediately as it always did.
  AppLifecycleListener? _lifecycle;

  /// Guards against the second question. A user who takes ten seconds over the
  /// dialog can press the X again behind it, and two stacked copies of the
  /// same prompt is how somebody ends up answering "close without saving" to a
  /// dialog they thought they had already dismissed.
  bool _exitPromptOpen = false;

  /// The recovery copy this session has already asked about.
  ///
  /// The prompt is raised from [build] rather than from each of the four
  /// places a room can be opened from — by hand, from the start screen, from
  /// the project's room picker, off a processor — because a check that has to
  /// be added to a new open path is a check that will one day be missing from
  /// one. Keyed on the slot's folder so the NEXT room's recovery copy still
  /// gets its own prompt.
  String _recoveryAsked = '';

  // UNSAVED WORK NO LONGER HOLDS THE UPDATE CHECKS BACK. It used to mark the
  // updater busy until everything was saved, and in this app something is
  // unsaved for most of a working session - so the half-hourly check never
  // ran and a release sat unnoticed until the next launch, while the
  // dashboard beside it had offered its own within the half hour. Nothing is
  // at risk from the offer: installing asks about unsaved work before the
  // app closes (confirmClose in app_updates.dart), and the card still waits
  // out typing and clicking (UserActivityWatcher).

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onExitRequested: _onExitRequested);
    // Sign-out and shutdown skip the X button; the runner holds them up while
    // anything is unsaved. Cheap checks only - this runs on every change.
    if (SessionEndGuard.supported) {
      final provider = context.read<AppStateProvider>();
      _sessionEnd = SessionEndGuard(
        listenable: provider,
        unsaved: () =>
            provider.roomNeverSaved ||
            provider.roomShowsUnsaved ||
            provider.projectDirty,
        onSessionEnding: _onSessionEnding,
      )..start();
    }
    // A project picked in the chat search opens the way the File menu opens
    // one, unsaved-work question and all.
    projectSearchOpenProject = (file) async {
      if (!mounted) return;
      await _openDocumentAtPath(
          context, context.read<AppStateProvider>(), file);
    };
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    _sessionEnd?.dispose();
    super.dispose();
  }

  SessionEndGuard? _sessionEnd;

  /// Windows is signing out or shutting down and the runner has held it up:
  /// copy the work to recovery now, in case it is forced anyway, then ask the
  /// same question as the X button.
  Future<void> _onSessionEnding() async {
    if (!mounted || _exitPromptOpen) return;
    final provider = context.read<AppStateProvider>();
    AppLogger.logInfo(
      'Windows asked to sign out or shut down with unsaved work - held up '
      'to ask about saving.',
    );
    await provider.writeAutosaveSnapshot(force: true);
    unawaited(
      const MethodChannel('rcb/window_chrome')
          .invokeMethod<void>('focus')
          .catchError((_) {}),
    );
    if (!mounted) return;
    final response = await _exitResponse();
    if (response != ui.AppExitResponse.exit) return;
    await AppLogger.logInfo('Closed for a Windows sign-out or shutdown.');
    AppLogger.endSession();
    await ServicesBinding.instance.exitApplication(ui.AppExitType.required);
  }

  Future<ui.AppExitResponse> _onExitRequested() async {
    final response = await _exitResponse();
    // Closing on purpose: the clean-exit marker keeps the next run from
    // reporting this session as a crash.
    if (response == ui.AppExitResponse.exit) {
      await AppLogger.logInfo(
        'Window closed${DisplayWatch.instance.lastKeyNote()}.',
      );
      AppLogger.endSession();
    }
    return response;
  }

  Future<ui.AppExitResponse> _exitResponse() async {
    if (!mounted) return ui.AppExitResponse.exit;
    // A second X while the first prompt is still up must not stack another
    // dialog on top of it.
    if (_exitPromptOpen) return ui.AppExitResponse.cancel;

    _exitPromptOpen = true;
    try {
      final provider = context.read<AppStateProvider>();
      if (provider.hasUnsavedWork &&
          !await confirmCloseWithUnsavedWork(context, provider)) {
        return ui.AppExitResponse.cancel;
      }
      return await _askAboutCsdu()
          ? ui.AppExitResponse.exit
          : ui.AppExitResponse.cancel;
    } finally {
      _exitPromptOpen = false;
    }
  }

  /// CSDU still running (a deployment's hidden copy, say): asks whether to
  /// close it with the app. False: the X cancels closing.
  Future<bool> _askAboutCsdu() async {
    final procs = await csduProcesses();
    if (procs.isEmpty || !mounted) return true;
    final close = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('exit_csdu_running'),
        title: DialogTitle(const Text('CSDU is still running'),
            closeTooltip: 'Keep the app open'),
        content: Text('The ControlScript Deployment Utility is running '
            '(${describeCsdu(procs)}). If a deployment is still going, '
            'closing it will stop it. Close it too?'),
        actions: [
          TextButton(
            key: const ValueKey('exit_csdu_leave'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Leave it running'),
          ),
          FilledButton(
            key: const ValueKey('exit_csdu_close'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Close CSDU'),
          ),
        ],
      ),
    );
    if (close == null) return false;
    if (close) {
      final n = await killCsduProcesses(procs.map((c) => c.id));
      await AppLogger.logInfo('Closed CSDU on exit ($n processes).');
    }
    return true;
  }

  /// Captures the whole window (or, with [pageOnly], the page under the
  /// bars) and opens the annotation editor. The default file name embeds the
  /// active tab + date.
  void _takeScreenshot(BuildContext context, int selectedIndex,
      {bool pageOnly = false}) {
    final tabToken =
        (selectedIndex >= 0 && selectedIndex < AppTab.values.length)
            ? AppTab.values[selectedIndex].token
            : 'view';
    final dateToken = DateTime.now().toLocal().toIso8601String().split('T').first;
    // [TITLE BAR STYLE 0.5.288]: the camera gives a shutter, and shows the
    // editor open while it is. (The picture is taken before the next frame,
    // so the shutter is not in it.)
    screenshotShots.value++;
    screenshotOpen.value = true;
    captureAndAnnotate(context, pageOnly ? _captureKey : _screenKey,
            defaultFileName: '${tabToken}_screenshot_$dateToken.png')
        .whenComplete(() => screenshotOpen.value = false);
  }

  /// Creates a new config from the template. Shared by the toolbar button
  /// (always available) and the landing screen button: asks for confirmation
  /// first when a config is already loaded, and routes to App Config with an
  /// explanation when no template can be found.
  Future<void> _createNewConfig(
      BuildContext context, AppStateProvider provider) async {
    if (provider.roomConfig.isNotEmpty) {
      final bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Create New Config?'),
          content: const Text(
              'This swaps the config you have open for a fresh one from the '
              'template. Anything you haven\'t saved will be lost.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Create New'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    if (!context.mounted) return;

    // Two questions that change what the rest of the session looks like: is
    // there a control system yet, and are the devices coming from the cost
    // estimator? Both default to the old behavior.
    final NewRoomChoice? choice = await showNewRoomDialog(context);
    if (choice == null || !context.mounted) return;

    // The room itself — template, mode and room-type preset — is shared with
    // the project picker's "New room on this project", so the two routes
    // cannot drift into producing different rooms. See [createRoomFromChoice].
    final bool success = await createRoomFromChoice(context, provider, choice);
    if (!context.mounted) return;
    if (success) {
      if (choice.startFromEstimator) {
        final started = await showDeviceStartWizard(context, provider);
        if (!context.mounted) return;
        if (started.placed > 0) {
          // Straight to the estimate: the list was just priced, and the
          // numbers are what the wizard was opened for.
          provider.selectTab(AppTab.cost.index);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              duration: const Duration(seconds: 7),
              content: Text(
                [
                  '${started.placed} device'
                      '${started.placed == 1 ? '' : 's'} added. They\'re on '
                      'the Signal Flow canvas and priced here',
                  // What the Wizard tab and the Devices tab will now show, so
                  // the blocks are not a silent side effect.
                  if (started.blocks > 0)
                    '${started.blocks} device block'
                        '${started.blocks == 1 ? '' : 's'} written to the '
                        'config',
                  // Devices is hidden on an estimate.
                  if (started.withoutModule > 0 &&
                      choice.mode != RoomMode.estimate)
                    '${started.withoutModule} still need a python module '
                        '(they\'re red on the Devices tab)',
                ].join('. '),
              ),
            ),
          );
          return;
        }
      }

      // An estimate starts on the Cost tab, where its building and room
      // number are set.
      if (choice.mode == RoomMode.estimate) {
        provider.selectTab(AppTab.cost.index);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            choice.mode == RoomMode.estimate
                ? 'New estimate created. Set the building and room number, '
                      'then add your equipment.'
                : 'New config created from template.',
          ),
        ),
      );
    } else {
      // createRoomFromChoice has already said what was missing; this is the
      // one thing it cannot do, which is send somebody to the setting.
      provider.selectTab(AppTab.appConfig.index);
    }
  }


  /// Puts the working file back the way it was before the last save, after
  /// showing exactly what that costs.
  ///
  /// The dialog lists the differences between the backup and the config on
  /// screen — which is more than the save wrote, because any editing done
  /// since is in there too and goes with it. That list is the whole point of
  /// the confirmation: "undo a save" is easy to press expecting only the last
  /// thing you typed to come back.


  Future<void> _undoLastSave(
      BuildContext context, AppStateProvider provider) async {
    final List<ConfigDelta> deltas = await provider.undoDeltas();
    if (!context.mounted) return;

    if (deltas.isEmpty) {
      // SAYS WHICH QUESTION IT ANSWERED. "Nothing to undo" sent people
      // looking for a broken Undo button; the room genuinely does match its
      // backup, and the edits they wanted back are on the real history.
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
          'This room already matches the saved backup, so there\'s nothing to '
          'revert to. To step back through your edits, use Undo (Ctrl+Z) or '
          'the Undo button on the page you\'re editing.',
        ),
      ));
      return;
    }

    final String backupName =
        provider.saveBackupPath.split(Platform.pathSeparator).last;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        // NAMED FOR WHAT IT DOES, like the button that opens it. A box titled
        // "Undo Last Save" over a list of everything about to be discarded is
        // the wrong promise: Undo steps back one edit, and this replaces the
        // room with a file.
        title: Row(children: [
          Icon(Icons.settings_backup_restore, color: statusOrange(context)),
          const SizedBox(width: 10),
          Expanded(
              child: Text('Revert to the saved backup',
                  style: Theme.of(ctx).textTheme.titleLarge)),
        ]),
        content: SizedBox(
          width: 560,
          height: 340,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Restoring $backupName rewrites both the file and what is '
                  'on screen. ${deltas.length} propert'
                  '${deltas.length == 1 ? 'y' : 'ies'} would change, '
                  'including anything you\'ve edited since that save:'),
              const SizedBox(height: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Theme.of(ctx).dividerColor),
                  ),
                  child: ListView.builder(
                    itemCount: deltas.length,
                    itemBuilder: (context, index) => Padding(
                      padding: const EdgeInsets.only(bottom: 6.0),
                      child: Text(deltas[index].summary,
                          style: const TextStyle(
                              fontFamily: 'monospace', fontSize: 12)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.settings_backup_restore, size: 18),
            label: const Text('Restore Backup'),
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final bool ok = await provider.undoLastSave();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok
          ? 'Restored $backupName. The file and the editor are back to the '
              'previous save.'
          : 'Couldn\'t restore $backupName. Nothing was changed.'),
      backgroundColor: ok ? Colors.green.shade800 : Colors.orange.shade800,
    ));
  }

  /// Brings the schematic in line with the config that was just opened.
  ///
  /// A saved `<config>_control_schematic.json` belongs to the config file, so
  /// loaded from that folder as soon as the config is — no need to visit the
  /// Schematic tab first. The one case that isn't obvious is a session that has
  /// already arranged a diagram of its own: then the user is asked whether to
  /// take the saved one or discard it and keep what's on screen.
  Future<void> _syncSchematicAfterLoad(
      BuildContext context, AppStateProvider provider) async {
    if (!provider.schematicLayoutNeedsChoice) {
      provider.loadSchematicLayoutForCurrentConfig();
      return;
    }
    final bool? loadSaved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Saved control schematic found'),
        content: Text(
            'This config has a saved control schematic beside it:\n\n'
            '${provider.schematicSidecarPath}\n\n'
            'You also have a control schematic arranged in this session. '
            'Load the saved one, or discard it and keep yours?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Discard saved, keep mine'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Load saved control schematic'),
          ),
        ],
      ),
    );
    // Dismissed without answering: the file's own layout is the safe default.
    if (loadSaved == false) {
      provider.keepSchematicLayoutForCurrentConfig();
    } else {
      provider.loadSchematicLayoutForCurrentConfig();
    }
  }

  /// The AV Flow equivalent of [_syncSchematicAfterLoad], for the
  /// `<config>_av_flow.json` sidecar. Same rule: load it silently unless the
  /// session already has a diagram of its own worth protecting.
  Future<void> _syncAvFlowAfterLoad(
      BuildContext context, AppStateProvider provider) async {
    if (!provider.avFlowNeedsChoice) {
      provider.loadAvFlowForCurrentConfig();
      return;
    }
    final bool? loadSaved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Saved AV flow found'),
        content: Text('This config has a saved AV signal flow beside it:\n\n'
            '${provider.avFlowSidecarPath}\n\n'
            'You also have an AV flow drawn in this session. Load the saved '
            'one, or discard it and keep yours?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Discard saved, keep mine'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Load saved AV flow'),
          ),
        ],
      ),
    );
    if (loadSaved == false) {
      provider.keepAvFlowForCurrentConfig();
    } else {
      provider.loadAvFlowForCurrentConfig();
    }
  }

  /// Both diagrams belong to the config file, so both sidecars are picked up
  /// together whenever a config is opened or downloaded.
  Future<void> _syncDiagramsAfterLoad(
      BuildContext context, AppStateProvider provider) async {
    await _syncSchematicAfterLoad(context, provider);
    if (!context.mounted) return;
    await _syncAvFlowAfterLoad(context, provider);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final hasConfig = provider.roomConfig.isNotEmpty;
    // Selected tab lives in the provider so it survives the remount that a
    // theme-family change (Auris <-> Classic) forces via the MaterialApp key.
    final int selectedIndex = provider.selectedTabIndex;

    // A recovery copy that outlived the session that wrote it — see
    // recovery_dialog.dart. Post-frame, like the first-run dialog below it,
    // because this runs during a build.
    final recovery = provider.pendingRecovery;
    if (recovery != null && _recoveryAsked != recovery.folder) {
      _recoveryAsked = recovery.folder;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showRecoveryDialog(context, context.read<AppStateProvider>());
      });
    }

    // FIRST-RUN CHECK: once the saved settings have been read, show the
    // one-time setup dialog asking where each file is located. When setup
    // was completed on an earlier launch this is bypassed entirely.
    // [SETTINGS ROAMING]: settings for this login are on the share and this
    // PC has never synced with them - asked before first-run setup, which
    // taking them usually makes unnecessary.
    if (provider.settingsLoaded &&
        provider.settingsRoamingChoicePending &&
        !_roamingDialogShown) {
      _roamingDialogShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final choice = await showSettingsRoamingChoice(
            context, provider.settingsRoaming,
            appName: 'Room Config Builder');
        if (choice != null) {
          await provider.applySettingsRoamingChoice(choice);
        } else {
          provider.settingsRoamingChoicePending = false;
        }
        if (mounted) setState(() {});
      });
    }
    if (provider.settingsLoaded &&
        provider.firstRunSetupNeeded &&
        !provider.settingsRoamingChoicePending &&
        !_setupDialogShown) {
      _setupDialogShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // A first launch starts on the desktop's light or dark; the dialog
        // asks, and changing it there applies at once.
        final bool desktopDark = desktopThemeMode() == ThemeMode.dark;
        if (provider.isDarkMode != desktopDark) provider.toggleTheme();
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (_) => const FirstRunSetupDialog(),
        );
      });
    }

    // CTRL+S, WHEREVER YOU ARE STANDING.
    //
    // Wrapped around the whole page rather than hung off the toolbar button: a
    // shortcut is dispatched up from whatever has focus, so from here it
    // reaches a field on the wizard, a box on a drawing and a cell on the
    // estimate alike. What it saves is the tab's own scope — the same answer
    // the toolbar's Save gives, so the key and the button can never mean two
    // different files.
    final saveScope = saveScopeForTab(
      (selectedIndex >= 0 && selectedIndex < AppTab.values.length)
          ? AppTab.values[selectedIndex]
          : AppTab.wizard,
    );

    final currentTab =
        (selectedIndex >= 0 && selectedIndex < AppTab.values.length)
            ? AppTab.values[selectedIndex]
            : AppTab.wizard;
    final onCost = currentTab == AppTab.cost && hasConfig;

    // THE DOCUMENT ROW: Convert, and Save in its right-hand corner. The file
    // transfers went into the File menu and the exports onto the Export
    // button in the lower right.
    // Convert is about the ROOM's file, so it shows only on a room's own
    // pages - not on the Project tab, the catalog or Settings.
    final onRoomPage = hasConfig && !currentTab.worksWithoutConfig;
    final documentActions = <Widget>[
      // CONVERT: the migration a legacy file needs, on demand. The load
      // already ran the conversion in memory — this is where it gets
      // reviewed, accepted or thrown away. Grayed out when the loaded
      // file had nothing to migrate, so its state is also the answer to
      // "does this room need converting?".
      if (onRoomPage)
      IconButton(
        key: const ValueKey('convert_button'),
        icon: Badge(
          key: const ValueKey('conversion_badge'),
          isLabelVisible: provider.conversionNeedsAttention,
          label: Text('${provider.conversionChanges.length}'),
          child: const Icon(Icons.compare_arrows),
        ),
        tooltip: provider.conversionSkipped
            ? 'Opened as saved - press to run the conversion again'
            : switch ((
                provider.lastLoadHadChanges,
                provider.conversionAcknowledged,
              )) {
                (false, _) => provider.lastLoadHadNotes
                    ? 'Nothing to convert - open the notes on this file'
                    : 'Nothing to convert in this file',
                (true, false) => 'Convert - review the changes this file needs',
                (true, true) => 'Conversion reviewed - open the log again',
              },
        onPressed: provider.conversionSkipped
            ? () => _convertSavedRoom(context, provider)
            : provider.lastLoadHadChanges || provider.lastLoadHadNotes
                ? () => _showMigrationLogDialog(context, provider.systemLogs)
                : null,
      ),
      // EXPORT, beside Convert: every way a document leaves the app.
      _ExportButton(selectedIndex: selectedIndex, hasConfig: hasConfig),
      // SAVE, AND EVERY OTHER WAY OF SAVING, in the corner of this row. One
      // button that writes whatever document the tab on screen belongs to,
      // with a dot when it is behind its file and a menu beside it - see
      // save_actions.dart.
      const SaveToolbar(),
    ];

    final phone = isPhone(context);
    // An iPad: the bars' buttons finger-sized - see [isTablet].
    final tablet = isTablet(context);
    // A phone on its side: the screen is about 400 high, so the bars give
    // their height back to the page - see [phoneLandscape].
    final flat = phoneLandscape(context);
    final page = Theme(
      data: flat
          ? Theme.of(context).copyWith(
              visualDensity: const VisualDensity(horizontal: -4, vertical: -4),
              iconButtonTheme: IconButtonThemeData(
                style: IconButton.styleFrom(
                  iconSize: 20,
                  padding: const EdgeInsets.all(4),
                  minimumSize: const Size(32, 32),
                ),
              ),
            )
          : Theme.of(context),
      child: Scaffold(
      appBar: AppBar(
        // THE FILE MENU AND THE STEPS AT THE LEFT, THE APP AT THE RIGHT.
        //
        // The hamburger holds everything that starts, opens or transfers a
        // document; Undo, Redo and the history sit beside it. The far corner
        // has the screenshot and the chat, then you - whose menu holds
        // light/dark, Help and Settings. Export sits on the row below, by
        // Convert.
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _FileMenu(
                      onNewRoom: () => _createNewConfig(context, provider),
                      onNewProject: () => startNewProject(context, provider),
                      onNewCampus: () => showNewCampus(context),
                      onOpen: (title) =>
                          _openExistingConfig(context, provider, title: title),
                      onOpenPath: (file) =>
                          _openDocumentAtPath(context, provider, file),
                      onDownload: () => _downloadFromProcessor(context, provider),
                      onUpload: () => showDialog(
                        context: context,
                        barrierDismissible: false,
                        builder: (context) =>
                            const ProcessorSftpDialog(isUpload: true),
                      ),
                    ),
                    // BACK ONE STEP ON WHATEVER THIS PAGE EDITS. Nothing at
                    // all on the pages that carry their own pair - see
                    // [toolbarUndoTarget].
                    ToolbarUndoButtons(tab: currentTab),
                    // WHO CHANGED WHAT, from wherever you are standing.
                    // (iPad and iPhone: in your avatar's menu - see [_MobileProfileButton].)
                    if (!isMobileDevice)
                    IconButton(
                      key: const ValueKey('show_history'),
                      style: titleBarButtonStyle(context),
                      icon: titleBarIcon(Symbols.history_rounded),
                      tooltip: 'History - what has been changed on this room '
                          'and this job',
                      onPressed: () => showHistoryDialog(context),
                    ),
                    // REVERT TO THE SAVED BACKUP: put back the
                    // '<name>_previous.json' copy the save took of the file
                    // beforehand. Not Undo - it reads a FILE off disk and
                    // replaces the room with it.
                    if (!isMobileDevice)
                    IconButton(
                      key: const ValueKey('revert_to_backup'),
                      style: titleBarButtonStyle(context),
                      icon: titleBarIcon(Symbols.settings_backup_restore_rounded),
                      tooltip: provider.canUndoLastSave
                          ? 'Revert to the saved backup: replace this room '
                              'with '
                              '${provider.saveBackupPath.split(Platform.pathSeparator).last}'
                              ', the copy taken before the last save. It isn\'t '
                              'Undo. It throws away everything since that '
                              'save.'
                          : 'Revert to the saved backup (nothing\'s been '
                              'saved over a local file yet)',
                      onPressed: provider.canUndoLastSave
                          ? () => _undoLastSave(context, provider)
                          : null,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            if (!projectIsOpen(provider) && !phone) ...const [
              Flexible(
                child: Text(
                  'Room Config Builder',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              SizedBox(width: 16),
            ],
            // iPhone: the room picker has a row of its own under the bars on
            // the Project page - squeezed in here it read "No...".
            if (!phone) const Flexible(child: ProjectRoomPicker()),
            // [TEAM KIT - WORKING ON]: who is working on the open room - the
            // same tag the CTS Dashboard's Room Hub shows for it.
            if (provider.teamRoomId.isNotEmpty) ...[
              const SizedBox(width: 8),
              TeamWorkingOn(
                kind: 'room',
                id: provider.teamRoomId,
                label: '${provider.teamRoomId} (room configuration)',
                noun: 'this room',
                // [TEAM KIT - PROJECTS]: the tag links to this job's file
                // on everyone's team page - or, with no job open, to the
                // room's own configuration file, which the CTS Dashboard's
                // link then opens here (openTeamRoomRequest). A copy on
                // this PC links to the shared room instead (team_tag_file).
                file: provider.teamTagTarget.file,
                project: provider.teamTagTarget.project,
              ),
              if (provider.teamTagTarget.note.isNotEmpty)
                Tooltip(
                  key: const ValueKey('team_tag_local_note'),
                  message: provider.teamTagTarget.note,
                  // A touch screen has no hover: a tap says it.
                  child: InkWell(
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Team tag'),
                        content: Text(provider.teamTagTarget.note),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('OK'),
                          ),
                        ],
                      ),
                    ),
                    child: Icon(
                    provider.teamTagTarget.file.isEmpty
                        ? Icons.warning_amber
                        : Icons.info_outline,
                    size: 18,
                    color: provider.teamTagTarget.file.isEmpty
                        ? Colors.orange
                        : null,
                  ),
                  ),
                ),
              // [TEAM KIT - APPS]: this room in the CTS Dashboard's Room
              // Hub - started, or brought to the front.
              IconButton(
                key: const ValueKey('open_room_in_dashboard'),
                tooltip: 'Open ${provider.teamRoomId} in the CTS Dashboard '
                    'Room Hub',
                style: titleBarButtonStyle(context),
                icon: titleBarIcon(Symbols.dashboard_rounded, size: 20),
                // On an iPhone or iPad this is the dashboard's link
                // (team_app_launch.dart, kTeamAppLinkSchemes).
                onPressed: () => teamOpenInApp(context, 'dashboard',
                    action: 'openRoom', args: {'room': provider.teamRoomId}),
              ),
              // Ready for review / review complete.
              RoomReviewMenu(roomId: provider.teamRoomId),
            ],
          ],
        ),
        titleSpacing: 4,
        // A tablet's bar is the height of its buttons, not a desktop
        // window's title bar.
        // An iPad's are finger-sized: taller, with bigger icons.
        toolbarHeight: flat ? 34 : (tablet ? 56 : (_isMobile ? 44 : null)),
        iconTheme: tablet ? const IconThemeData(size: 28) : null,
        actionsIconTheme: tablet ? const IconThemeData(size: 28) : null,
        actions: [
          // On a phone too: it is the only way to Annotate the screen.
          if (!provider.settingsOpen)
            _ScreenshotButton(
              onCost: onCost,
              onScreen: () => _takeScreenshot(context, selectedIndex),
              onPage: () =>
                  _takeScreenshot(context, selectedIndex, pageOnly: true),
            ),
          if (!provider.settingsOpen)
            const SizedBox(width: kQuietButtonGap),
          if (!isMobileDevice)
          IconButton(
            key: const ValueKey('global_search'),
            tooltip: 'Search every chat and project',
            style: titleBarButtonStyle(context),
            icon: titleBarIcon(Symbols.manage_search_rounded),
            onPressed: () => showProjectSearch(context),
          ),
          if (!isMobileDevice) const SizedBox(width: kQuietButtonGap),
          // [TEAM KIT]: who is online in any CTS app, and the team chat
          // shared with the CTS Dashboard and Instructor Contact - the ONE
          // chat: each project is a thread in it (Projects in its sidebar,
          // and a button in its header for the project open here).
          // The chat's button hovers in the page's corner
          // (TeamChatHoverButton), or sits here with "Team chat in the top
          // bar" on in App Config.
          // iPad and iPhone have the Team button in your avatar's menu -
          // see [_MobileProfileButton].
          TeamToolbarButtons(
            onTeam: () => showTeamPage(context),
            onChat: () => TeamChatPanel.instance.toggle(context),
            showChat: provider.teamChatInTopBar,
            showTeam: !isMobileDevice,
            buttonStyle: teamBarButtonStyle(context),
            activeButtonStyle: teamBarButtonStyle(context, open: true),
            compactBadge: true,
            gap: kQuietButtonGap,
            badgeBorder: Theme.of(context).appBarTheme.backgroundColor ??
                Theme.of(context).colorScheme.surface,
          ),
          // iOS: the CTS share, the offline copy and its sync - see
          // ios_share_button.dart. Nothing on the desktop.
          const IosShareButton(),
          // YOU, in the corner - and the way into Settings, Help and the
          // light/dark switch. See [ProfileButton]. iPad and iPhone: Team,
          // Search, Find, Notes, History and Revert are in its menu too, so
          // the bar keeps Undo and Redo whole and has room for finger-sized
          // buttons.
          if (isMobileDevice)
            _MobileProfileButton(
              onTeam: () => showTeamPage(context),
              onSearch: () => showProjectSearch(context),
              onFind: () => RoomConfigApp.findKey.currentState?.open(),
              onNotes: () {
                NotesHost.instance.dockContext =
                    () => RoomConfigApp.navigatorKey.currentContext;
                NotesPanel.toggle(context);
              },
              onHistory: () => showHistoryDialog(context),
              onRevert: provider.canUndoLastSave
                  ? () => _undoLastSave(context, provider)
                  : null,
            )
          else
            const ProfileButton(),
          const SizedBox(width: 4),
        ],
      ),
      // SETTINGS FILLS THE WINDOW under the title bar - the rail and the
      // page step aside while it is open, and its one scroll view spans the
      // full width, so the wheel and the scrollbar work wherever the pointer
      // is. Its X or Esc put the page back. See [_SettingsWindow].
      body: provider.settingsOpen
          ? const _SettingsWindow(child: AppSettingsView())
          : Column(
        children: [
          // The job and the gear, above every tab rather than among them.
          // Folds to a thin strip for room at a large Interface Size.
          ValueListenableBuilder<int>(
            valueListenable: BarFolds.changes,
            builder: (context, _, _) => BarFolds.isFolded(topBarFoldId(context))
                ? _TopBarFolded(strip: phone)
                : TopLevelBar(
                    selectedIndex: selectedIndex,
                    onSelect: provider.selectTab,
                    actions: documentActions,
                  ),
          ),
          // iPhone, with a job open: which room, full width, on every tab -
          // on the room's own tabs it is the only way to switch to another
          // room without going back to the Project page.
          if (phone && provider.hasOpenProject)
            Material(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ProjectRoomPicker(key: ValueKey('phone_room_picker')),
                ),
              ),
            ),
          Expanded(
            child: Row(
        children: [
          // Inside a [SidePane] so the whole rail can be narrowed to icons or
          // folded away entirely: on a laptop, a drawing is worth more than a
          // column of labels, and the tab you are on is the only one you are
          // reading. The scrolling and the label sizing that make that
          // survivable live in [AppNavRail].
          // iPhone: no rail at all - the tabs are the bar along the bottom.
          if (!phone)
          SidePane(
            side: PaneSide.left,
            title: 'Tabs',
            storageKey: 'nav_rail',
            // iPad / iPhone: icons only to start with - the screen is too
            // narrow to give a column of labels the room. Widened by hand,
            // the width is kept.
            initialWidth: isMobileDevice ? 72 : 108,
            minWidth: 72,
            maxWidth: 220,
            // A smaller window: down to icons, so the page keeps the room.
            narrowBelow: 1400,
            // Its own layer, so the rail's animations repaint only the rail.
            child: RepaintBoundary(
              child: AppNavRail(
              selectedIndex: selectedIndex,
              onDestinationSelected: provider.selectTab,
              tabs: visibleNavTabs(estimateOnly: provider.isEstimateRoom),
              // The room's own tabs wait until there is a room - opened, or
              // a new one started - and then drop in.
              hidden: hasConfig ? const {} : kRoomTabs,
              // And the start page - new file, project or campus - in their
              // place.
              showStart: !hasConfig,
              // Big buttons and a scrollbar at a large size, not tiny ones.
              keepFullSize: provider.uiScale > 1.25,
              // A dot on each page whose part of the room is not saved.
              unsaved: hasConfig ? provider.unsavedRoomTabsShown : const {},
            ),
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  // A row of its own for the project bar's tab, shown or
                  // folded, so it never covers the page.
                  child: ValueListenableBuilder<int>(
                  valueListenable: BarFolds.changes,
                  builder: (context, _, page) => Padding(
                    padding: EdgeInsets.only(
                        top: phone
                            ? 0
                            : EdgeTab.room(
                                shown: !BarFolds.isFolded(
                                    topBarFoldId(context)))),
                    child: page,
                  ),
                  // A new tab fades in briefly; outside the capture
                  // boundary so a screenshot never catches it half drawn.
                  child: FadeInPage(
                    key: ValueKey('page_${selectedIndex}_$hasConfig'),
                    child: RepaintBoundary(
              key: _captureKey,
              // A floor under every page: narrower than this and the page
              // scrolls sideways with a scrollbar instead of being cut off.
              child: MinWidthScroll(
                // iPhone: the page is laid out to the phone's own width.
                minWidth: phone ? 0 : 640,
                // Lists scroll clear of the hovering chat button.
                child: ChatButtonClearance(
                  child: ChatButtonScrollWatch(
                  child: (!hasConfig && !_tabWorksWithoutConfig(selectedIndex))
                      ? _buildLandingScreen(context, provider)
                      : _buildMainContent(
                          selectedIndex,
                          provider.configRevision,
                          provider.isEstimateRoom,
                        ),
                  ),
                ),
              ),
                    ),
                  ),
                  ),
                ),
                // The project bar's tab, over the page's top edge and
                // centered on it rather than on the whole window.
                if (!phone) const _TopBarTab(),
                // [TEAM KIT]: the team chat, hovering bottom-right as in the
                // CTS Dashboard.
                const TeamChatHoverButton(),
              ],
            ),
          )
        ],
      ),
          ),
        ],
      ),
      // iPhone: the tabs, along the bottom where a thumb reaches them - as
      // the Scaffold's own bottom bar, so a message pops up ABOVE it rather
      // than over the tabs.
      bottomNavigationBar: phone
          ? PhoneTabBar(
              selectedIndex: selectedIndex,
              onSelect: provider.selectTab,
              hasConfig: hasConfig,
              estimateOnly: provider.isEstimateRoom,
            )
          : null,
    ),
    );

    // The keys come from the shortcut list (App Config > Keyboard
    // shortcuts), so a changed key works here the moment it is picked.
    final keys = provider.shortcuts;
    Map<ShortcutActivator, VoidCallback> bind(String id, VoidCallback run) => {
      for (final k in keys.bindingsFor(id))
        for (final a in k.activators) a: run,
    };
    return CallbackShortcuts(
      bindings: {
        ...bind(Shortcut.save, () {
          // runSave already opens the "where should this go" dialog for a
          // document that has no file yet, so there is one branch here, not
          // two.
          if (saveBlockedReason(provider, saveScope).isEmpty) {
            runSave(context, provider, saveScope);
          }
        }),
        // SAVE ALL - every open document that is behind its file, the room
        // and the job together.
        ...bind(Shortcut.saveAll, () => saveEverything(context, provider)),
        // The floating notes - see notes_window.dart.
        ...bind(Shortcut.notes, () {
          NotesHost.instance.dockContext =
              () => RoomConfigApp.navigatorKey.currentContext;
          NotesPanel.toggle(context);
        }),
        ...bind(Shortcut.saveAs, () {
          if (saveScopeSupportsSaveAs(saveScope)) {
            runSave(context, provider, saveScope, saveAs: true);
          }
        }),
        // UNDO AND REDO ON WHATEVER THIS PAGE EDITS, by the same rule the save
        // keys follow: the shortcut acts on the document the tab in front of
        // you belongs to. Every room page now answers that with the ROOM, so
        // Ctrl+Z on the estimate takes back the last thing done in this room
        // wherever it was done — and, like the button, moves the view to it.
        ...bind(
          Shortcut.undo,
          () => _undoOnCurrentTab(context, provider, redo: false),
        ),
        // Redo starts on both spellings, Ctrl+Y and Ctrl+Shift+Z, because
        // both are muscle memory.
        ...bind(
          Shortcut.redo,
          () => _undoOnCurrentTab(context, provider, redo: true),
        ),
      },
      // The screenshot button's picture: everything in the window.
      child: RepaintBoundary(
        key: _screenKey,
        child: CollabNoticeListener(
          // [TEAM KIT]: the team chat (shared with the other CTS apps) keeps
          // its own room when docked, and its notices. The project chat is
          // a thread in it.
          child: TeamChatInset(
              child: TeamNoticeListener(
                  hereRoom: () => provider.teamRoomId,
                  child: InAppBrowserInset(child: page)))),
      ),
    );
  }

  /// Ctrl+Z / Ctrl+Y on the document the current tab edits.
  ///
  /// Always the same document the pair in the title bar acts on, read from the
  /// same place: a shortcut that meant something other than the button beside
  /// it would be the worst of both.
  static void _undoOnCurrentTab(
    BuildContext context,
    AppStateProvider provider, {
    required bool redo,
  }) {
    final index = provider.selectedTabIndex;
    if (index < 0 || index >= AppTab.values.length) return;
    final tab = AppTab.values[index];
    final target = toolbarUndoTarget(tab);
    if (target == null) return;

    // Raw JSON steps through its own typing first.
    final said = tab == AppTab.rawJson
        ? provider.undoOnRawJson(redo: redo)
        : switch ((target, redo)) {
      (ToolbarUndoTarget.project, false) => provider.undoProject(),
      (ToolbarUndoTarget.project, true) => provider.redoProject(),
      (ToolbarUndoTarget.room, false) => provider.undoRoom(),
      (ToolbarUndoTarget.room, true) => provider.redoRoom(),
      (ToolbarUndoTarget.catalog, final r) =>
        r ? provider.redoAppData(AppDataDocument.catalog)
          : provider.undoAppData(AppDataDocument.catalog),
      (ToolbarUndoTarget.schema, final r) =>
        r ? provider.redoAppData(AppDataDocument.schema)
          : provider.undoAppData(AppDataDocument.schema),
      (ToolbarUndoTarget.flowRules, final r) =>
        r ? provider.redoAppData(AppDataDocument.flowRules)
          : provider.undoAppData(AppDataDocument.flowRules),
    };
    if (said.isEmpty || !context.mounted) return;
    showTimedSnackBar(
      ScaffoldMessenger.of(context),
      SnackBar(content: Text('${redo ? 'Redid' : 'Undid'}: $said')),
    );
  }

  /// The three helpers behind the per-tab export button, each guarding the
  /// same thing: [selectedTabIndex] is an int, and an int can be out of range
  /// for a moment while the rail is rebuilt.
  static bool _tabExports(int index) =>
      index >= 0 &&
      index < AppTab.values.length &&
      tabCanExport(AppTab.values[index]);

  static String _tabExportLabel(int index) =>
      index >= 0 && index < AppTab.values.length
          ? tabExportLabel(AppTab.values[index])
          : 'This tab';

  static bool _tabWorksWithoutConfig(int index) =>
      index >= 0 &&
      index < AppTab.values.length &&
      AppTab.values[index].worksWithoutConfig;

  /// THE START SCREEN — the two questions a session actually begins with.
  ///
  /// A job is a building, and a building is a list of rooms. So the project
  /// comes first and the room file second, each as a card. The old screen
  /// offered only the room half, which is why people who had a project on disk
  /// started by opening a room from it and then went looking for where the job
  /// itself lived.
  ///
  /// MAKING IS PER CARD; OPENING IS NOT. A new document has to be told which
  /// kind it is - the two Create buttons are the whole of that question. But
  /// opening one does not: the file on disk already knows whether it is a
  /// room, a job or a campus, and [_openExistingConfig] reads it and does the
  /// right thing. Two Open buttons asked the reader to classify a file the app
  /// classifies better, and a reader who guessed wrong was told their campus
  /// was not a project - about a file that opens perfectly well. So there is
  /// ONE Open, under both cards, and it names all three.
  ///
  /// The cards are in a [Wrap], so on a narrow window they stack instead of
  /// being clipped, and the whole thing scrolls — at 150% text two cards side
  /// by side are taller than a laptop screen.
  Widget _buildLandingScreen(BuildContext context, AppStateProvider provider) {
    final theme = Theme.of(context);
    // A project counts as open once it has a file or any rooms on it — the two
    // ways somebody ends up with a job in front of them.
    // The same question the banner asks, asked the same way — a start screen
    // that thought a job was open while the banner did not (or the other way
    // round) would be two answers to "what am I working on".
    final projectOpen = provider.hasOpenProject;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.account_tree, size: 64, color: theme.disabledColor),
            const SizedBox(height: 16),
            Text('Room Config Builder',
                style: theme.textTheme.headlineMedium,
                textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              projectOpen
                  ? '${provider.projectDisplayName} is open. Pick one of its '
                      'rooms from the Project tab, or start a new file here.'
                  : 'Start with the job, or go straight to a room.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.disabledColor),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),
            // THE TWO BUTTONS SIT ON ONE LINE.
            //
            // They did not. Each card was as tall as its own words, and the
            // two blurbs are different lengths - so Start a New Project sat a
            // line below Create a New File. Two buttons that do the same KIND
            // of thing, at two different heights, read as a mistake before
            // they read as anything else.
            //
            // Making the CARDS equal height does not fix it, which is the
            // trap: the slack then lands wherever the column happens to put
            // it, and the subtitles wrap to different line counts too, so the
            // buttons move apart again from below. What has to match is
            // everything ABOVE the button, and everything below it, exactly.
            //
            // So the two variable blocks are MEASURED - at the width they will
            // be drawn at, in the reader's own text size - and both cards
            // reserve the taller. Every row of both cards is then the same
            // height as its opposite number, which puts the buttons on one
            // line at any scale and makes the cards the same height into the
            // bargain. See [_startCardTextWidth] and [_tallestBlock].
            Builder(
              builder: (context) {
                // THE PROJECT HALF ONLY WHEN THERE IS NO PROJECT.
                //
                // Somebody with a job already open is not looking for a way to
                // start one — they are here because the room slot is empty,
                // and "Start a New Project" next to that is an invitation to
                // throw away the job they just opened. The Project button in
                // the banner is still one click away; what this screen owes
                // them is the room.
                const projectBlurb =
                    'A building and the rooms in it, with the vendor split '
                    'and the totals across the whole job.';
                const projectSub = 'No project open';
                const roomBlurb =
                    'One room: its config, its drawings, its rack and its '
                    'estimate.';
                const roomSub =
                    'New files start from the template in App Config';

                // Only over the cards actually on screen: reserving room for a
                // blurb nobody can see would leave a hole in the one card that
                // is left.
                final blurbs = [roomBlurb, if (!projectOpen) projectBlurb];
                final subs = [roomSub, if (!projectOpen) projectSub];
                final subStyle = theme.textTheme.bodySmall
                    ?.copyWith(color: theme.disabledColor);
                final blurbHeight =
                    _tallestBlock(context, blurbs, theme.textTheme.bodyMedium);
                final subtitleHeight =
                    _tallestBlock(context, subs, subStyle);

                return Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 24,
                  runSpacing: 24,
                  children: [
                    if (!projectOpen)
                      _StartCard(
                        icon: Icons.account_tree,
                        title: 'Project',
                        blurb: projectBlurb,
                        primaryLabel: 'Start a New Project',
                        primaryIcon: Icons.create_new_folder,
                        onPrimary: () => startNewProject(context, provider),
                        subtitle: projectSub,
                        blurbHeight: blurbHeight,
                        subtitleHeight: subtitleHeight,
                      ),
                    _StartCard(
                      icon: Icons.description,
                      title: 'Room file',
                      blurb: roomBlurb,
                      primaryLabel: 'Create a New File',
                      primaryIcon: Icons.note_add,
                      onPrimary: () => _createNewConfig(context, provider),
                      subtitle: roomSub,
                      blurbHeight: blurbHeight,
                      subtitleHeight: subtitleHeight,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 24),
            // THE ONE DOOR IN, FOR ANY OF THE THREE.
            //
            // Under both cards rather than inside either, because it belongs to
            // neither: it is the same button as the folder in the title bar,
            // and it takes whichever of the three documents it is handed. Sized
            // to the pair of cards on a wide window so it reads as the floor
            // under them, and it says the three out loud - a reader who does
            // not know a campus is a file it will take is a reader who never
            // finds out.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 704),
              child: Column(
                children: [
                  FilledButton.tonalIcon(
                    key: const ValueKey('start_open_any'),
                    icon: const Icon(Icons.folder_open),
                    label: const Text(
                      'Open a File',
                      textAlign: TextAlign.center,
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    onPressed: () => _openExistingConfig(context, provider),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'A room config, a project or a campus. It reads the file '
                    'and opens whichever it is.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.disabledColor),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            // WHAT THIS MACHINE WAS WORKING ON, on the screen somebody lands
            // on. The title bar has the same list a click away, but a start
            // screen is read by somebody who has just launched the app and is
            // deciding — and for them the answer to "where was I" should not
            // be behind a button. Draws nothing at all on a cold install.
            if (provider.recentFiles.isNotEmpty) ...[
              RecentFilesPanel(
                onOpen: (file) => _openDocumentAtPath(context, provider, file),
              ),
              const SizedBox(height: 28),
            ],
            // The recovery copies, mentioned exactly where somebody who has
            // just lost a session would look for them.
            Text(
              autosaveStatusLine(provider),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.disabledColor),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  /// Fetches config.json off a processor - the File menu's Download.
  Future<void> _downloadFromProcessor(
      BuildContext context, AppStateProvider provider) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => const ProcessorSftpDialog(isUpload: false),
    );
    if (result != true || !context.mounted) return;
    // Working copy on disk now — pick up any schematic beside it.
    await _syncDiagramsAfterLoad(context, provider);
    if (!context.mounted) return;
    // A processor's config is a programmed room, and it opens on the Wizard.
    provider.setRoomMode(RoomMode.full);
    provider.selectTab(AppTab.wizard.index);
    // Same as a local open: the download lands, and Convert offers the
    // migration when the user is ready for it.
    if (provider.lastLoadHadChanges && context.mounted) {
      _announceConversionAvailable(context);
    }
  }

  /// Opening a room file, from the start screen and from the toolbar — the
  /// same load, the same sidecar sync, the same conversion notice, so which
  /// button was pressed cannot change what a room comes back as.
  Future<void> _openExistingConfig(
      BuildContext context, AppStateProvider provider,
      {String title = 'Open a room config, a project or a campus'}) async {
    // ONE OPEN BUTTON, EITHER DOCUMENT. Both a room and a job are a .json in
    // the same folder, and somebody who picks the job out of that folder means
    // to open the job — being told it is not a room config would be the app
    // refusing to do the obvious thing.
    final picked = await pickFilesCompat(
      dialogTitle: title,
      // The Projects folder on the file server, every time.
      initialDirectory: provider.openDialogStartFolder,
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    final file = picked?.files.single.path;
    if (file == null || !context.mounted) return;
    await _openDocumentAtPath(context, provider, file);
  }

  /// Opens whichever of the three documents [file] is - everything
  /// [_openExistingConfig] does once the picker has closed.
  ///
  /// Its own method because the picker is no longer the only way in: Open
  /// Recent hands a path straight here, and a room opened off that menu has to
  /// be the same room as one picked out of the dialog - same conversion
  /// notice, same sidecars, same message when the file turns out not to be
  /// what it says it is.
  Future<void> _openDocumentAtPath(
      BuildContext context, AppStateProvider provider, String file) async {
    // THREE DOCUMENTS, ONE BUTTON. A campus is a list of jobs somebody
    // assembled and named - see campus_file.dart - and opening it here rather
    // than only from inside the campus view means the file behaves like the
    // document it is: double-click-ish, from the same place as the other two.
    if (CampusFile.looksLikeCampus(file)) {
      try {
        final campus = await CampusFile.load(file);
        if (!context.mounted) return;
        context.read<AppStateProvider>().backUpCampusForMe(file);
        await showCampusLifecycleFile(context, campus);
      } catch (e) {
        if (!context.mounted) return;
        showTimedSnackBar(
          ScaffoldMessenger.of(context),
          SnackBar(
            content: Text('${path.basename(file)} is not a campus: $e'),
          ),
        );
      }
      return;
    }

    if (isProjectFile(file)) {
      if (!await confirmLeavingProject(context, provider)) return;
      if (!context.mounted) return;
      await openProjectAtPath(context, provider, file);
      return;
    }

    final bool loaded = await provider.openConfigAtPath(file);
    if (!context.mounted) return;
    if (!loaded) {
      if (provider.lastOpenError.isNotEmpty) {
        final messenger = ScaffoldMessenger.of(context);
        showTimedSnackBar(
          messenger,
          SnackBar(
            key: const ValueKey('open_failed_snack'),
            duration: const Duration(seconds: 12),
            backgroundColor: snackErrorFillOn(messenger),
            content: Text(provider.lastOpenError),
          ),
        );
      }
      return;
    }
    await _syncDiagramsAfterLoad(context, provider);
    // The conversion is NOT shown here. Opening a file should open the file; a
    // migration dialog in front of it makes every load of a legacy room a
    // dialog to dismiss before any work starts. The Convert button in the
    // toolbar lights up instead.
    if (provider.lastLoadHadChanges && context.mounted) {
      _announceConversionAvailable(context);
    }
  }

  /// The active tab's view. [configRevision] identifies the loaded room: the
  /// config-driven tabs are keyed on it so replacing the config (New from
  /// template, opening a file, a download) rebuilds their fields from scratch.
  /// Text fields and autocompletes read `initialValue` once per element, so
  /// without this the previous room's name and number stayed on screen until
  /// the user switched tabs and came back. App Config is left unkeyed — its
  /// fields are application settings and have nothing to do with the room.
  Widget _buildMainContent(
      int selectedIndex, int configRevision, bool estimateOnly) {
    final key = ValueKey('tab_${selectedIndex}_cfg_$configRevision');
    if (selectedIndex < 0 || selectedIndex >= AppTab.values.length) {
      return const Center(child: Text("Select a category"));
    }
    final tab = AppTab.values[selectedIndex];
    // Hidden from the rail, but still reachable from links elsewhere.
    if (estimateOnly && kEstimateHiddenTabs.contains(tab)) {
      return ControlSystemPlaceholder(
        key: key,
        tabName: 'the ${navTabLabel(tab)} tab',
      );
    }
    switch (tab) {
      case AppTab.wizard:
        return SetupWizardView(key: key);
      case AppTab.devices:
        return DynamicDevicesTabsView(key: key);
      case AppTab.system:
        return SystemSettingsView(key: key);
      case AppTab.schematic:
        return SchematicView(key: key);
      case AppTab.avFlow:
        // Keep the child stable on dashboard rebuilds. A new config still
        // replaces the subtree, and the drawing watches its own revision.
        return KeyedSubtree(key: key, child: const AvFlowView());
      case AppTab.floorPlan:
        return KeyedSubtree(key: key, child: const FloorPlanView());
      case AppTab.walls:
        return WallElevationView(key: key);
      case AppTab.cabling:
        return CablingView(key: key);
      case AppTab.racks:
        return RackTabView(key: key);
      case AppTab.photos:
        return RoomPhotosView(key: key);
      case AppTab.cost:
        return CostEstimateView(key: key);
      case AppTab.lifecycle:
        return LifecycleView(key: key);
      case AppTab.project:
        // Unkeyed, like the catalog: a project spans rooms, so opening a
        // different room must not throw away the job somebody is quoting.
        return const ProjectView();
      case AppTab.deviceEditor:
        // Unkeyed: the catalog is application data, not room data, so it must
        // not be thrown away and rebuilt when a different room is opened.
        return const DeviceEditorView();
      case AppTab.roomJson:
        return RoomProjectView(key: key);
      case AppTab.rawJson:
        // Unkeyed on purpose: the raw editor already re-reads the config in
        // didChangeDependencies, and remounting it mid-Apply would cut off its
        // own "applied/saved" feedback.
        return const JsonEditorView();
      case AppTab.schemaEditor:
        // Unkeyed, like the catalog: the schema is application data, and a
        // half-finished field definition must not be thrown away because
        // somebody opened a different room.
        return const SchemaEditorView();
      case AppTab.flowRules:
        return const FlowRulesView();
      case AppTab.appConfig:
        // A window over the page, with its own close button - see
        // [_SettingsWindow].
        return const _SettingsWindow(child: AppSettingsView());
    }
  }
}

/// One half of the start screen: a document, what it holds, and the only two
/// things anybody ever does with one.
///
/// Both actions are full-width buttons rather than a button and a link,
/// because "open the one I already have" is not the lesser of the two — for
/// everybody past their first week it is the commoner one. The new-document
/// button is filled and the open button outlined only so the pair can be told
/// apart at a glance.
class _StartCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String blurb;
  final String subtitle;
  final IconData primaryIcon;
  final String primaryLabel;
  final VoidCallback onPrimary;

  /// ONE BUTTON PER CARD, and it is the one that MAKES something.
  ///
  /// The card used to carry an Open under its Create. Opening moved out to the
  /// single button under both cards - see [_buildLandingScreen] - because the
  /// file on disk already knows which of the three documents it is, and asking
  /// the reader to classify it first was asking a question the app answers
  /// better.
  /// How much room to leave for the blurb and for the subtitle, whatever this
  /// card's own words need.
  ///
  /// Handed DOWN rather than worked out here, because the question is not
  /// about this card: it is "how tall is the tallest of the cards on screen",
  /// and only the screen that lays them out knows the others. See
  /// [_tallestBlock] and the layout in [_buildLandingScreen].
  final double blurbHeight;
  final double subtitleHeight;

  const _StartCard({
    required this.icon,
    required this.title,
    required this.blurb,
    required this.subtitle,
    required this.primaryIcon,
    required this.primaryLabel,
    required this.onPrimary,
    required this.blurbHeight,
    required this.subtitleHeight,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: _startCardWidth(context),
      child: Card(
        elevation: 2,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(icon, size: 28, color: theme.colorScheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(title, style: theme.textTheme.titleLarge),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Reserved rather than natural, so a three-line blurb and a
              // two-line one leave their buttons at the same height. Top
              // aligned - the spare line belongs under the words, not around
              // them.
              SizedBox(
                height: blurbHeight,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Text(blurb, style: theme.textTheme.bodyMedium),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                icon: Icon(primaryIcon),
                label: Text(primaryLabel, textAlign: TextAlign.center),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: onPrimary,
              ),
              const SizedBox(height: 14),
              // Reserved for the same reason, so the cards END level too.
              SizedBox(
                height: subtitleHeight,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Text(
                    subtitle,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.disabledColor),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// How wide a start card is, and how wide the words inside it get to be.
///
/// The text width is the card less the [Card]'s own margin and the padding
/// around its column, and it has to be right: it is what the blocks below are
/// measured at, and a measurement taken at the wrong width reserves the wrong
/// number of lines.
///
/// GROWN WITH THE READER'S TYPE. Fixed at 340 the card was the first screen of
/// the application reading 'Create a New Fi...' on any display above 100% -
/// the blurbs reserved their lines properly and the one control on the card
/// did not, which is the wrong half to get right. See [gridMetric].
/// 368 rather than the 340 it was: the card's one button reads 'Create a New
/// File', and at 340 the label wanted twenty-two pixels the card did not have
/// even at 100%. A card is sized by the longest thing on it, and the longest
/// thing on this one is the control.
double _startCardWidth(BuildContext context) => gridMetric(context, 368);

double _startCardTextWidth(BuildContext context) =>
    _startCardWidth(context) - 8 - 48;

/// The height of the tallest of [blocks] when wrapped inside a start card.
///
/// Measured rather than guessed at a line count: the same sentence is three
/// lines at normal size and five at 200%, and a card that reserved three would
/// clip the reader who most needs to read it. Everything that affects the
/// answer - the style, the reader's text scale, the width - goes into the
/// painter, so the number is the one the [Text] will actually take.
double _tallestBlock(
  BuildContext context,
  Iterable<String> blocks,
  TextStyle? style,
) {
  var tallest = 0.0;
  for (final block in blocks) {
    final painter = TextPainter(
      text: TextSpan(text: block, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: _startCardTextWidth(context));
    if (painter.height > tallest) tallest = painter.height;
    painter.dispose();
  }
  return tallest;
}

//// THE TWO THINGS THAT ARE NOT VIEWS OF A ROOM.
///
/// A banner across the top of the page, under the title, holding the job and
/// the gear. Both used to be rows in the left rail, in among Racks, Cabling
/// and Flow Rules — which said they were fifteenth and fourteenth of the same
/// kind of thing, and they are not the same kind of thing at all:
///
///   * THE PROJECT is what the room belongs to. It is one level up from every
///     tab in the rail, so it sits above them rather than among them, and it
///     carries the job's name so "which building am I in" is answered without
///     opening anything.
///   * APP CONFIG is not a place in the work either. It is settings, and
///     settings are a gear, in the corner, where every other application on
///     the machine keeps them.
///
/// Outside the [SidePane] on purpose: the rail folds away to give a drawing
/// the width, and the way back to the job must not fold away with it.
class TopLevelBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  /// The document's own buttons — convert, the two SFTP transfers and the
  /// exports — led by the theme toggle and the screenshot. Handed in rather
  /// than built here because they need the dashboard's own methods, and most
  /// of them live on THIS row because they are about the document the job is
  /// made of, not about the application; the two app-level ones are here
  /// because they are pressed while working rather than while setting up.
  final List<Widget> actions;

  const TopLevelBar({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onProject = selectedIndex == AppTab.project.index;

    // Whether the page underneath is about the ROOM. Every tab that needs a
    // config is one, which is the same question the start screen asks to
    // decide whether it has anything to show - see [AppTab.worksWithoutConfig].
    // Worked out before the selection below because the name in the strip
    // reads differently on a room tab, and this comes off the widget rather
    // than off the provider.
    final onRoomTab = selectedIndex >= 0 &&
        selectedIndex < AppTab.values.length &&
        !AppTab.values[selectedIndex].worksWithoutConfig;

    // THREE FLAGS AND A NAME, watched instead of the whole provider. This
    // strip is on screen on every tab for the whole session, and a plain watch
    // rebuilt it on everything the provider announces — a box moved on a
    // drawing, a price typed into the estimate — to redraw a line that had not
    // changed. The name is built inside the selection rather than out here so
    // it stays live: it carries the room name the wizard is being typed into,
    // and a record compares by value, so this rebuilds when that line would
    // actually read differently. See the same reasoning at the root
    // MaterialApp.
    final state = context.select((AppStateProvider p) {
      final hasProject = p.hasOpenProject;
      final hasRoom =
          p.roomConfig.isNotEmpty || p.currentConfigPath.isNotEmpty;
      return (
        hasProject: hasProject,
        hasRoom: hasRoom,
        projectDirty: p.projectDirty,
        documentName: _bannerDocumentName(
          p,
          hasProject: hasProject,
          hasRoom: hasRoom,
          onRoomTab: onRoomTab,
        ),
      );
    });

    // WHICH DOCUMENT THIS STRIP IS ABOUT, which is not always a job.
    //
    // A session that has only ever opened one room has no job in front of it,
    // and the way in to the Project tab used to be offered anyway - leading to
    // an empty room list that answered a question nobody had asked. Worse, it
    // said "Project" beside a room, which is the app telling somebody they are
    // working on something they are not.
    //
    // So the strip names what is actually open: the JOB when there is one, the
    // ROOM when there is only a room, and nothing at all on a cold start. A
    // job is started from New Project or Open Project - see the title bar -
    // and never by pressing something that was already on screen.
    final hasProject = state.hasProject;
    final hasRoom = state.hasRoom;

    // THE STRIP IS A DIFFERENT COLOR IN EACH MODE.
    //
    // Room and project are the two states this app is ever in, and until now
    // the only thing that said which was a button somebody had to read. A
    // tint is read without being looked at - it is the same trick as a
    // terminal that changes color when you are root, and it is worth more
    // than the label, because the mistake it prevents (working on a room
    // believing it is on the job, or the other way round) is one nobody makes
    // deliberately.
    //
    // Blended rather than picked: the accent is a color somebody chose out of
    // a wheel, so a tint of it is a hint of THIS theme rather than a color
    // that could clash with it. Everything painted on it is measured against
    // whichever fill is in use - see the ink below.
    final bannerFill = hasProject
        ? theme.colorScheme.surfaceContainerHighest
        : roomModeBannerFill(theme);

    // The ink every button on this strip is painted in, held to the icon bar
    // rather than the body one — see the group at the end of the row.
    final actionInk = readableOn(
      bannerFill,
      prefer: [
        theme.textTheme.bodySmall?.color ?? theme.colorScheme.onSurfaceVariant,
        theme.colorScheme.onSurface,
      ],
      minRatio: kContrastLarge,
    );

    final phone = isPhone(context);
    final tablet = isTablet(context);
    final Widget nameText = Text(
      // The name of whatever this strip is about - see
      // [_bannerDocumentName].
      state.documentName,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.titleSmall?.copyWith(
        color: hasProject && state.projectDirty
            // The banner is a fill, so the container answer
            // — but held to the small-text bar, because
            // "— unsaved" is the smallest and most
            // important red on the page.
            ? legibleTone(
                errorOn(theme.colorScheme, bannerFill),
                bannerFill)
            : readableOn(
                bannerFill,
                prefer: [
                  theme.textTheme.bodySmall?.color ??
                      theme.colorScheme.onSurfaceVariant,
                  theme.colorScheme.onSurface,
                ],
              ),
      ),
    );

    final bar = Material(
      color: bannerFill,
      // Tight on purpose. Every pixel this takes is a pixel off the drawing
      // below it, and on a laptop the drawing is what somebody is here for.
      //
      // No padding on the right: the last button belongs in the corner, and an
      // IconButton already carries its own margin, so twelve more pixels only
      // left it floating short of the edge.
      child: Padding(
        // iPad: a small gap under the top row's buttons.
        // No bottom padding on a desktop: the tab strip under the bar
        // spaces it from the page.
        padding: EdgeInsets.fromLTRB(
            0, tablet ? 6 : (_isMobile ? 0 : 4), 0, tablet ? 2 : 0),
        child: Theme(
          // Tablet: the strip shrinks to its buttons' compact size.
          data: phoneLandscape(context)
              ? theme.copyWith(
                  visualDensity:
                      const VisualDensity(horizontal: -4, vertical: -4),
                  iconTheme: theme.iconTheme.copyWith(size: 18),
                  textTheme: theme.textTheme.copyWith(
                    titleMedium: theme.textTheme.titleSmall,
                  ),
                )
              // An iPad: finger-sized, so the standard density and a bigger
              // icon. A phone: compact, for the room.
              : tablet
              ? theme.copyWith(iconTheme: theme.iconTheme.copyWith(size: 26))
              : _isMobile
              ? theme.copyWith(visualDensity: VisualDensity.compact)
              : theme,
          // A phone puts the "saved - Combine" chips on a line of their
          // own under the bar, so they do not cover its buttons.
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          Row(
          children: [
            // [EDGE TABS]: the hide button is a tab under the bar's middle -
            // see the end of this build.
            const SizedBox(width: 8),
            // THE WAY UP AND OUT OF THE ROOM — only when there is somewhere to
            // go. Pushed out rather than flat: it should read as a different
            // kind of control from the tabs below it.
            if (hasProject) ...[
              // BIGGER THAN THE BUTTONS IT SITS AMONG, on purpose. This is
              // the way out of a room and back to the job, and it is the one
              // control on the strip that changes which of the two modes the
              // session is in - so it should be the first thing the eye lands
              // on in the corner rather than one more small button in a row
              // of them. Its own text style rather than the default label
              // size, because a button that is only taller reads as a
              // mis-sized button rather than a more important one.
              (onProject ? FilledButton.icon : FilledButton.tonalIcon)(
                key: const ValueKey('banner_project'),
                icon: Icon(Icons.apartment, size: tablet ? 24 : 22),
                // iPhone: the icon says it; the word took a third of the bar.
                label: Text(isPhone(context) ? '' : 'Project'),
                // iPad: the desktop's size and more - it is a finger's
                // target, and the one that changes mode.
                style: FilledButton.styleFrom(
                  padding: EdgeInsets.symmetric(
                      horizontal: tablet ? 20 : (_isMobile ? 14 : 24)),
                  minimumSize: Size(0, tablet ? 40 : (_isMobile ? 34 : 44)),
                  textStyle: theme.textTheme.titleMedium,
                ),
                onPressed: () => onSelect(AppTab.project.index),
              ),
              // THE WAY BACK OUT, beside the way in. Closing a job is the only
              // thing that returns this session to room mode, and it used to
              // be a button on the Project tab - which is to say, inside the
              // mode you were trying to leave.
              IconButton(
                key: const ValueKey('banner_project_close'),
                icon: Icon(Icons.close, size: tablet ? 26 : 18),
                iconSize: tablet ? 26 : 18,
                visualDensity: VisualDensity.compact,
                tooltip: 'Close the project and go back to the room',
                color: readableOn(
                  bannerFill,
                  prefer: [
                    theme.textTheme.bodySmall?.color ??
                        theme.colorScheme.onSurfaceVariant,
                    theme.colorScheme.onSurface,
                  ],
                  minRatio: kContrastLarge,
                ),
                onPressed: () => closeProjectFile(context, context.read<AppStateProvider>()),
              ),
              // AND THE ROOM'S OWN WAY OUT, whenever a room is open - on the
              // Project tab too, so the room in the background can be put
              // away from the job. A job stays open behind it - closing means
              // the room, not everything on screen.
              if (hasRoom)
                _BannerClose(
                  keyValue: 'banner_room_close',
                  tooltip: 'Close the room (the job stays open)',
                  fill: bannerFill,
                  icon: Icons.meeting_room_outlined,
                  onPressed: () => closeRoomFile(context, context.read<AppStateProvider>()),
                ),
              // ONE LEVEL UP FROM THE JOB. The campus is the same session in a
              // wider frame - this job and the others on one calendar - and it
              // is reached from here rather than only from a button inside the
              // Lifecycle pane, so the three levels read as three levels:
              // campus over project over room, each with its own way out.
              // Only on a job that is on a saved campus: a campus is a file
              // somebody builds, never the job itself.
              if (context
                  .watch<AppStateProvider>()
                  .projectCampusFile
                  .isNotEmpty)
              TextButton.icon(
                key: const ValueKey('banner_campus_open'),
                icon: const Icon(Icons.location_city, size: 18),
                label: const Text('Campus'),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: readableOn(
                    bannerFill,
                    prefer: [
                      theme.textTheme.bodySmall?.color ??
                          theme.colorScheme.onSurfaceVariant,
                      theme.colorScheme.onSurface,
                    ],
                    minRatio: kContrastLarge,
                  ),
                ),
                onPressed: () => showCampusLifecycle(context),
              ),
              const SizedBox(width: 8),
            ] else if (hasRoom) ...[
              // A ROOM ON ITS OWN. Said, not offered: there is nothing to
              // press, because the only thing that could be pressed would be a
              // way into a job that does not exist. Starting one is New
              // Project in the title bar, and opening one is Open File - which
              // takes a project as readily as a room.
              // Sized to match the Project button opposite it, because the
              // two of them say the same kind of thing - which mode this
              // session is in - and a mode that is announced in small print
              // is one somebody reads only after getting it wrong.
              Chip(
                key: const ValueKey('banner_room'),
                avatar: const Icon(Icons.meeting_room_outlined, size: 22),
                label: Text(isPhone(context) ? '' : 'Room',
                    style: theme.textTheme.titleMedium),
                padding: EdgeInsets.symmetric(
                    horizontal: 10, vertical: _isMobile ? 2 : 8),
              ),
              // THE WAY OUT OF A ROOM, beside the way it is named - the same
              // place, and the same shape, as the job's own close one mode up.
              // A job could be closed and a room could only ever be swapped for
              // another, so the empty session this app starts on could not be
              // got back to without restarting it. See [closeRoomFile].
              _BannerClose(
                keyValue: 'banner_room_close',
                tooltip: 'Close the room and go back to the start screen',
                fill: bannerFill,
                onPressed: () => closeRoomFile(context, context.read<AppStateProvider>()),
              ),
              const SizedBox(width: 12),
            ],
            // Which job, and whether it is on disk. Flexible so a long job name
            // ellipsizes instead of pushing the gear off the end.
            //
            // Measured against the banner's own fill rather than taking the
            // page's ink: this strip is a container color, and in the Classic
            // theme container colors are tinted from an accent somebody picks
            // out of a wheel. The "unsaved" red gets the same check — the error
            // color is the one that fails first on a dark accent.
            // Expanded, not Flexible-plus-Spacer. Both are flex:1, so the two
            // of them SPLIT the free width — and because a Flexible is loose,
            // the half the short job name did not use was left over at the end
            // of the row, which is to say to the RIGHT of the gear. That is
            // how a corner button ends up sitting in the middle of the window.
            // One tight child that eats everything going puts it back in the
            // corner, and the name still ellipsizes when it is long.
            // The name and WHO ELSE HAS THIS OPEN share this slot, so the
            // strip can see how much room is left and drop to icons only
            // when the bar fills. See collab/collab_widgets.dart.
            Expanded(
              child: LayoutBuilder(
                builder: (context, slot) {
                  final strip = selectedIndex >= 0 &&
                          selectedIndex < AppTab.values.length
                      ? CollabPresenceStrip(
                          tab: AppTab.values[selectedIndex],
                          shareWidth: slot.maxWidth,
                          // iPad and iPhone: on a line of its own, below.
                          showIncoming: !_isMobile,
                          // A phone's name is on its own line too.
                          ownLine: phone,
                        )
                      : null;
                  // A phone gives the name a line of its own, under this row
                  // - beside the buttons it had no room - and the strip the
                  // whole slot, scaled down rather than left to run on: wider
                  // than the slot, it painted over the export button.
                  if (phone) {
                    return Align(
                      alignment: Alignment.centerRight,
                      child: strip == null
                          ? null
                          : FittedBox(fit: BoxFit.scaleDown, child: strip),
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: nameText),
                      ?strip,
                    ],
                  );
                },
              ),
            ),
            // THE DOCUMENT'S BUTTONS, MEASURED AGAINST THE STRIP THEY SIT ON.
            //
            // Same reasoning as [_BannerClose] and the job name above it: this
            // row is a CONTAINER color, and in the Classic theme container
            // colors are tinted from an accent somebody picks out of a wheel.
            // Taking the page's own icon ink meant these were the one block on
            // the banner nobody had checked — a tinted fill can leave
            // onSurfaceVariant at 2:1 on the strip, which is a row of icons
            // you can find only by knowing where they are.
            //
            // Two wrappers because the group is not all one widget: the icon
            // buttons take the ink through [IconButtonTheme], and the export
            // menu's icon reads [IconTheme] directly. Both are handed the same
            // color, so which one wins does not matter.
            //
            // The disabled entry is that ink faded rather than the theme's own
            // disabled gray, for the same reason: Convert and the exports
            // spend most of a session grayed out, and "grayed out" should mean
            // a fainter version of the row's ink and not a color picked
            // against a surface this row is not.
            IconButtonTheme(
              data: IconButtonThemeData(
                style: ButtonStyle(
                  foregroundColor: WidgetStateProperty.resolveWith(
                    (states) => states.contains(WidgetState.disabled)
                        ? actionInk.withValues(alpha: 0.38)
                        : actionInk,
                  ),
                ),
              ),
              child: IconTheme.merge(
                data: IconThemeData(color: actionInk),
                // A plain Row, so the group lays out exactly as the spread it
                // replaced: every one of these is a fixed-size button, and
                // none of them was ever flexible.
                child: Row(mainAxisSize: MainAxisSize.min, children: actions),
              ),
            ),
          ],
        ),
          if (phone && state.documentName.isNotEmpty)
            Padding(
              key: const ValueKey('banner_name_line'),
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
              child: DefaultTextStyle.merge(
                maxLines: 2,
                child: nameText,
              ),
            ),
          // iPad and iPhone: "saved - Combine" on a line of its own, so it
          // never covers the bar's buttons.
          if (_isMobile &&
              selectedIndex >= 0 &&
              selectedIndex < AppTab.values.length)
            CollabIncomingRow(tab: AppTab.values[selectedIndex]),
          ],
        ),
        ),
      ),
    );
    // [EDGE TABS]: hides this bar for more room. Off a phone the tab hangs
    // over the page, centered on it like every page's own tabs - see
    // [_TopBarTab].
    if (!phone) return bar;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [bar, EdgeTabStrip(tab: _topBarHideTab(context))],
    );
  }
}

/// The tab that hides the project bar, filled to match it.
EdgeTab _topBarHideTab(BuildContext context) {
  final theme = Theme.of(context);
  final hasProject =
      context.select((AppStateProvider p) => p.hasOpenProject);
  return EdgeTab(
    key: const ValueKey('top_bar_hide'),
    shown: true,
    hang: TabHang.down,
    label: 'Project bar',
    tooltip: 'Hide the project bar for more room',
    fill: hasProject
        ? theme.colorScheme.surfaceContainerHighest
        : roomModeBannerFill(theme),
    onPressed: () => BarFolds.setFolded(topBarFoldId(context), true),
  );
}

/// iPad or iPhone.
bool get _isMobile => isMobileDevice;

/// The [BarFolds] id of the project bar.
const String kTopBarFoldId = 'top_bar';

/// The project bar's fold on a phone turned on its side - kept apart from
/// the upright one and folded to start with, since in landscape the screen
/// is about 400 high. Unfolding it there leaves it open until it is folded.
const String kTopBarFlatFoldId = 'top_bar_flat';

/// Which fold the project bar follows right now - see [kTopBarFlatFoldId].
String topBarFoldId(BuildContext context) =>
    phoneLandscape(context) ? kTopBarFlatFoldId : kTopBarFoldId;

/// The page toolbars that start folded on iPad and iPhone - see main().
const List<String> kMobileStartFolded = [
  'plan_toolbar', 'plan_sheets', 'plan_off_sheet', 'plan_cable_runs',
  'plan_locations', 'cabling_toolbar', 'schematic_toolbar', 'rack_header',
  'walls_header', 'av_toolbar', 'flow_rules_toolbar', 'schema_toolbar',
  'catalog_filters', kTopBarFlatFoldId,
];

/// The project bar folded: its tab, now naming it, hung from the top of
/// the page where the bar was.
class _TopBarFolded extends StatelessWidget {
  /// The tab gets a strip of its own (iPhone, where the room picker sits
  /// right under it); otherwise [_TopBarTab] sets it above the page.
  final bool strip;
  const _TopBarFolded({required this.strip});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 1),
        if (strip)
          SizedBox(
            width: double.infinity,
            height: EdgeTab.room(shown: false),
            child: const Align(
              alignment: Alignment.topCenter,
              child: _FoldedTopBarTabs(),
            ),
          ),
      ],
    );
  }
}

/// The hidden project bar, shrunk to one hanging tab: the way to the job
/// (in a job, off its page), the way to show the bar again in the middle,
/// and Save on the right, where the bar keeps it.
class _FoldedTopBarTabs extends StatelessWidget {
  const _FoldedTopBarTabs();

  @override
  Widget build(BuildContext context) {
    final (provider, toProject, scope, blocked, dirty) = context.select(
      (AppStateProvider p) {
        final index = p.selectedTabIndex;
        final tab = index >= 0 && index < AppTab.values.length
            ? AppTab.values[index]
            : AppTab.wizard;
        final scope = saveScopeForTab(tab);
        return (
          p,
          p.hasOpenProject && index != AppTab.project.index,
          scope,
          saveBlockedReason(p, scope),
          saveScopeIsDirty(p, scope),
        );
      },
    );
    final noun = saveScopeNoun(scope);
    return EdgeTabGroup(items: [
      if (toProject)
        EdgeTabItem(
          key: const ValueKey('top_bar_project'),
          icon: Icons.apartment,
          label: 'Project',
          tooltip: 'Open the project',
          onPressed: () => provider.selectTab(AppTab.project.index),
        ),
      EdgeTabItem(
        key: const ValueKey('top_bar_show'),
        icon: Icons.expand_more,
        label: 'Project bar',
        tooltip: 'Show the project bar',
        onPressed: () => BarFolds.setFolded(topBarFoldId(context), false),
      ),
      EdgeTabItem(
        key: const ValueKey('top_bar_save'),
        icon: Icons.save_outlined,
        label: 'Save',
        tooltip: blocked.isNotEmpty
            ? 'Save $noun - $blocked'
            : 'Save $noun (${shortcutText('Ctrl+S')})',
        dot: dirty,
        onPressed: blocked.isNotEmpty
            ? null
            : () => runSave(context, provider, scope),
      ),
    ]);
  }
}

/// The project bar's tab, top center over the page so it lines up with each
/// page's own tabs: the hide arrow in a gap of its own while the bar shows,
/// the shrunk bar in a row above the page while it is hidden.
class _TopBarTab extends StatelessWidget {
  const _TopBarTab();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: BarFolds.changes,
        builder: (context, _, _) => Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Align(
            alignment: Alignment.topCenter,
            child: BarFolds.isFolded(topBarFoldId(context))
                ? const _FoldedTopBarTabs()
                : _topBarHideTab(context),
          ),
        ),
      );
}

/// One of the banner's close buttons, measured against the strip it sits on.
///
/// Its own widget because there are now three of them - the job's, the room's,
/// and the room's again on a job - and a close that was a different size or a
/// different ink on one of them would read as a different kind of action.
class _BannerClose extends StatelessWidget {
  final String keyValue;
  final String tooltip;
  final Color fill;
  final IconData icon;
  final VoidCallback onPressed;

  const _BannerClose({
    required this.keyValue,
    required this.tooltip,
    required this.fill,
    required this.onPressed,
    this.icon = Icons.close,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IconButton(
      key: ValueKey(keyValue),
      icon: Icon(icon, size: isTablet(context) ? 26 : 18),
      iconSize: isTablet(context) ? 26 : 18,
      visualDensity: VisualDensity.compact,
      tooltip: tooltip,
      // The strip is a container color, and in the Classic theme container
      // colors are tinted from an accent somebody picks out of a wheel.
      color: readableOn(
        fill,
        prefer: [
          theme.textTheme.bodySmall?.color ?? theme.colorScheme.onSurfaceVariant,
          theme.colorScheme.onSurface,
        ],
        minRatio: kContrastLarge,
      ),
      onPressed: onPressed,
    );
  }
}

/// What the banner is about, in one line.
///
/// THE JOB IS NOT ALWAYS THE ANSWER. With a job open the strip named the job
/// and nothing else, on every tab - so a reader who opened a building and then
/// went to a room page was looking at a drawing with the BUILDING's name over
/// it. On a job whose rooms have never been drawn - the refresh imports, where
/// every room is a line item and there is no config anywhere - that page was a
/// room editor with nothing on it and nothing saying so.
///
/// So on a page that is about the room, the room is named too: the job first,
/// because that is the wider thing and it is what a reader checks they are
/// still inside of, then the room. A job with no room open says so out loud,
/// rather than leaving its own name standing over an empty page as though that
/// were the document on screen.
///
/// With no job it is the room alone, and on a cold start it is nothing at all -
/// naming a project that does not exist is how somebody ends up believing their
/// room is on one.
String _bannerDocumentName(
  AppStateProvider provider, {
  required bool hasProject,
  required bool hasRoom,
  required bool onRoomTab,
}) {
  if (!hasProject) return hasRoom ? _roomFileName(provider) : '';
  final job = provider.projectDirty
      ? '${provider.projectDisplayName} - unsaved'
      : provider.projectDisplayName;
  if (!onRoomTab) return job;
  final room = hasRoom ? _roomFileName(provider) : 'no room open';
  return '$job  \u00b7  $room';
}

/// What the banner calls the open room when there is no job to name.
///
/// THE ROOM'S NAME FIRST, THEN ITS FILE. The file alone answers "which
/// document am I looking at" and nothing else - and a folder full of rooms is
/// a folder full of files called config.json, so the one thing the line was
/// for is the one thing it could not do. The wizard's generated full room name
/// is what the room is CALLED ("Bessey Hall 103"), which is how somebody knows
/// at a glance which room this window is on; the file name stays after it,
/// because it is still the thing they will look for on disk.
///
/// The name is dropped when the wizard has not filled it in yet rather than
/// leaving a dangling separator, and on a room that has been created but never
/// saved there is no file to name - so it says so rather than going blank,
/// which would read as nothing being open.
String _roomFileName(AppStateProvider provider) {
  final file = provider.currentConfigPath;
  final String fileLabel =
      file.isEmpty ? 'Unsaved room' : file.split(Platform.pathSeparator).last;

  final setup = provider.roomConfig['SYSTEM_SETUP'];
  final String roomName =
      (setup is Map ? setup['gui_full_room_name']?.toString() : '')?.trim() ??
          '';
  if (roomName.isEmpty) return fileLabel;
  return '$roomName - $fileLabel';
}

/// The banner's fill while the session is on a ROOM rather than a job.
///
/// A tint of the theme's own tertiary over the strip's ordinary color, at an
/// alpha low enough to stay a background and high enough to be seen without
/// being looked for. Tertiary because it is the role this app already uses for
/// "a fact about this document" and the one least likely to be read as a
/// warning.
///
/// Its own function so the contrast test can measure what the banner paints
/// rather than a color written down twice.
Color roomModeBannerFill(ThemeData theme) => Color.alphaBlend(
      theme.colorScheme.tertiary.withValues(alpha: 0.14),
      theme.colorScheme.surfaceContainerHighest,
    );

// A quiet nudge that the file needed migrating, pointing at the Convert
/// button rather than opening it. The whole point of the change is that the
/// user decides when to deal with the conversion.
void _announceConversionAvailable(BuildContext context) {
  // Shown right after a load, and its CONVERT action opens a dialog over the
  // top of it — both of which are how a snack bar ends up stuck. See
  // showTimedSnackBar: it keeps a timer outside the widget tree so the notice
  // goes away regardless.
  showTimedSnackBar(
    ScaffoldMessenger.of(context),
    SnackBar(
      duration: const Duration(seconds: 8),
      content: const Text(
        'This file needs converting to the current format. The changes are '
        'ready in memory. Press Convert in the toolbar to look them over.',
      ),
      action: SnackBarAction(
        label: 'CONVERT',
        onPressed: () {
          final provider = context.read<AppStateProvider>();
          _showMigrationLogDialog(context, provider.systemLogs);
        },
      ),
    ),
  );
}

/// Convert on a room that opened as saved: runs the conversion now, then
/// shows its log like a first load's.
Future<void> _convertSavedRoom(
    BuildContext context, AppStateProvider provider) async {
  await provider.convertOpenRoom();
  if (!context.mounted) return;
  if (provider.lastLoadHadChanges || provider.lastLoadHadNotes) {
    _showMigrationLogDialog(context, provider.systemLogs);
    return;
  }
  showTimedSnackBar(
    ScaffoldMessenger.of(context),
    const SnackBar(content: Text('Nothing to convert in this file.')),
  );
}

/// Displays a scrollable log of actions taken to make an older config compatible
void _showMigrationLogDialog(BuildContext context, List<String> logs) {
  showDialog(
    context: context,
    builder: (ctx) {
      // Theme-aware palette: keep the dark terminal feel in dark mode, use a
      // bordered light panel with high-contrast text in light mode.
      final bool isDark = Theme.of(ctx).brightness == Brightness.dark;
      final Color panelColor = isDark ? Colors.black87 : const Color(0xFFF5F5F5);
      final Color normalText = isDark ? Colors.greenAccent : Colors.green.shade800;
      final Color headerText = isDark ? Colors.orangeAccent : Colors.deepOrange.shade700;
      final Color warnText = isDark ? Colors.redAccent.shade100 : Colors.red.shade700;

      // Severity color per line so warnings stand out in the acknowledgement
      Color lineColor(String line, bool isHeader) {
        if (line.startsWith('WARNING') ||
            line.startsWith('CRITICAL') ||
            line.startsWith('COUNT WARNING') ||
            line.startsWith('CONFLICT') ||
            line.startsWith('FLAGGED') ||
            line.contains('SKIPPED')) {
          return warnText;
        }
        return isHeader ? headerText : normalText;
      }

      return AlertDialog(
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: statusOrange(context)),
            const SizedBox(width: 10),
            const Text('Legacy Config Updated'),
          ],
        ),
        content: SizedBox(
          width: 500,
          height: 300,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                  "This file was missing fields the current template needs, "
                  "so these defaults were filled in (in memory only). "
                  "\"Use Original\" throws away every change and lets you edit "
                  "the file exactly as it is on disk:"),
              const SizedBox(height: 16),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: panelColor,
                    borderRadius: BorderRadius.circular(4),
                    border: isDark
                        ? null
                        : Border.all(color: Colors.grey.shade400), // Define the panel in light mode
                  ),
                  child: ListView.builder(
                    itemCount: logs.length,
                    itemBuilder: (context, index) {
                      bool isHeader = index == 0;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6.0),
                        child: Text(
                          logs[index],
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 13,
                            color: lineColor(logs[index], isHeader),
                            fontWeight: isHeader ? FontWeight.bold : FontWeight.normal,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 10),
              const Text("These changes are only in memory for now. Save the config to keep them.", 
                style: TextStyle(fontStyle: FontStyle.italic, fontSize: 12)),
            ],
          ),
        ),
        actions: [
          // The log above says WHAT changed; the preview shows the converted
          // config itself, colored by where each value came from, and lets
          // individual changes be rejected.
          if (ctx.read<AppStateProvider>().hasConversionPreview)
            TextButton.icon(
              icon: const Icon(Icons.compare_arrows, size: 18),
              label: const Text('Review Conversion'),
              onPressed: () async {
                final provider = ctx.read<AppStateProvider>();
                final applied =
                    await showConversionPreviewDialog(ctx, provider);
                // Choices are applied inside the preview; closing the
                // acknowledgement too avoids re-confirming the same load.
                if (applied == true) {
                  provider.acknowledgeConversion();
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  // The same question Acknowledge asks. Reading the conversion
                  // in detail must not be the path that skips it: the preview
                  // says what the CONVERSION did, and this says where what it
                  // did disagrees with the driver — which is exactly the
                  // question somebody who opened the preview is asking.
                  if (context.mounted) {
                    await offerModelDefaults(context, provider);
                  }
                }
              },
            ),
          // DENY: throw away the key-mapping/migration changes and reload the
          // file exactly as it sits on disk (the disk copy was never touched).
          TextButton(
            onPressed: () async {
              final provider = ctx.read<AppStateProvider>();
              final messenger = ScaffoldMessenger.of(context);
              final bool ok = await provider.revertToOriginalLoad();
              if (ctx.mounted) Navigator.of(ctx).pop();
              messenger.showSnackBar(SnackBar(
                content: Text(ok
                    ? 'Changes discarded. You\'re editing the original file as it was.'
                    : 'Couldn\'t reload the original file, so the converted '
                        'version is still loaded.'),
                backgroundColor: ok ? null : snackErrorFillOn(messenger),
              ));
            },
            child: const Text('Use Original (discard changes)'),
          ),
          ElevatedButton(
            onPressed: () async {
              // Acknowledging IS dealing with it: the changes stay, and the
              // toolbar stops flagging them.
              final provider = ctx.read<AppStateProvider>();
              provider.acknowledgeConversion();
              Navigator.of(ctx).pop();
              // ...and then the one question the conversion itself cannot
              // answer: the family defaults it filled in are right for the
              // family and wrong for the exceptions, and only the model's own
              // driver knows which this is.
              await offerModelDefaults(context, provider);
            },
            child: const Text('Acknowledge'),
          ),
        ],
      );
    },
  );
}

/// Swatch grid for a theme color. Used for the primary accent and the
/// secondary element color of both styles in App Config (and in the
/// first-run setup dialog); tapping a swatch persists it immediately and
/// the theme rebuilds live. With [allowAuto], an extra first swatch clears
/// the setting so the theme derives the color itself. The last swatch opens
/// the color wheel for anything off the grid.
class AccentColorPicker extends StatelessWidget {
  /// Which provider setting the picker writes: 'classicColor' |
  /// 'aurisColor' | 'classicSecondary' | 'estimateAccent'.
  final String settingKey;
  final List<Color> swatches;
  final bool allowAuto;
  final String autoLabel;

  /// Fills the auto swatch when auto stands for one known color.
  final Color? autoColor;

  const AccentColorPicker(
      {super.key,
      required this.settingKey,
      required this.swatches,
      this.allowAuto = false,
      this.autoLabel = 'Auto (theme default)',
      this.autoColor});

  String _currentHex(AppStateProvider p) {
    switch (settingKey) {
      case 'aurisColor':
        return p.aurisColor;
      case 'classicSecondary':
        return p.classicSecondary;
      case 'estimateAccent':
        return p.estimateAccent;
      default:
        return p.classicColor;
    }
  }

  static String _hexOf(Color c) =>
      (c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

  Widget _swatch(BuildContext context,
      {required bool selected,
      required VoidCallback onTap,
      Color? color,
      Widget? child}) {
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: selected
              ? Border.all(
                  color: Theme.of(context).colorScheme.onSurface, width: 3)
              : Border.all(color: Theme.of(context).colorScheme.outline),
        ),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final String hexNow = _currentHex(provider);
    final Color current = RoomConfigApp.parseHexColor(hexNow);

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        // AUTO: clear the setting so the theme derives this color itself
        if (allowAuto)
          Tooltip(
            message: autoLabel,
            child: _swatch(
              context,
              selected: hexNow.isEmpty,
              color: autoColor,
              onTap: () => provider.updateSetting(settingKey, ''),
              child: Icon(Icons.auto_fix_normal,
                  size: 18,
                  color: autoColor != null
                      ? readableOn(autoColor!)
                      : Theme.of(context).colorScheme.onSurface),
            ),
          ),
        ...swatches.map((color) {
          final bool selected =
              hexNow.isNotEmpty && color.toARGB32() == current.toARGB32();
          return _swatch(
            context,
            selected: selected,
            color: color,
            onTap: () => provider.updateSetting(settingKey, _hexOf(color)),
            child: selected
                ? Icon(Icons.check, size: 18, color: readableOn(color))
                : null,
          );
        }),
        // WHEEL: any color. Filled with the current one when it is off-grid.
        Builder(builder: (context) {
          final bool custom = hexNow.isNotEmpty &&
              !swatches.any((c) => c.toARGB32() == current.toARGB32());
          return Tooltip(
            message: 'Pick from the color wheel',
            child: _swatch(
              context,
              selected: custom,
              color: custom ? current : null,
              onTap: () async {
                final picked = await showColorWheelDialog(context,
                    initial: hexNow.isEmpty
                        ? autoColor ?? swatches.first
                        : current,
                    title: 'Pick a color');
                if (picked != null) {
                  provider.updateSetting(settingKey, _hexOf(picked));
                }
              },
              child: Icon(Icons.palette_outlined,
                  size: 18,
                  color: custom
                      ? readableOn(current)
                      : Theme.of(context).colorScheme.onSurface),
            ),
          );
        }),
      ],
    );
  }
}

/// One Theme Style dropdown entry: a colored accent swatch + label.
DropdownMenuItem<String> _themeStyleItem(
    String value, String label, Color swatch) {
  return DropdownMenuItem<String>(
    value: value,
    child: Row(
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(color: swatch, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Text(label),
      ],
    ),
  );
}

/// ============================================================================
///  SEARCHABLE ROOM / BUILDING PICKER
/// ============================================================================
///  One searchable dropdown over the rooms in processors.json, with the full
///  building name resolved from buildings.json — so 'AGYM 129' is found by
///  typing 'acker', 'AGYM', '129', or its IP address. Used everywhere a room
///  is selected: the File menu's Deployment Target and both the SFTP
///  Upload and Download dialogs.
/// ============================================================================
class ProcessorSearchField extends StatelessWidget {
  final String label;
  final String? helperText;
  final void Function(Map<String, dynamic> processor) onSelected;
  /// Room shown when the field opens (usually the Active Deployment Target).
  final Map<String, dynamic>? initialProcessor;
  final bool enabled;

  /// Fired the moment the user engages with the search — focusing it or typing
  /// in it — BEFORE any room is chosen. The SFTP dialog uses this to drop the
  /// connection details belonging to the outgoing room, so nothing stale is on
  /// screen while a new one is being picked. [onSelected] then supplies the
  /// replacement.
  final VoidCallback? onInteracted;

  /// Called when the X inside the field clears it - for a field whose
  /// choice should go too, like the Active Deployment Target.
  final VoidCallback? onCleared;
  final String clearTooltip;

  const ProcessorSearchField({
    super.key,
    required this.label,
    required this.onSelected,
    this.helperText,
    this.initialProcessor,
    this.enabled = true,
    this.onInteracted,
    this.onCleared,
    this.clearTooltip = 'Clear',
  });

  /// IP/hostname of one processors.json entry (same fallbacks as the
  /// provider's selectedProcessorIp).
  static String ipOf(Map<String, dynamic> p) =>
      (p['ip'] ?? p['ipAddress'] ?? p['ip_address'] ?? p['address'] ?? p['host'] ?? '')
          .toString();

  /// Display line for one room: "AGYM 129 — Acker Gymnasium (10.248.129.8)".
  /// The building code is the first word of roomName; unknown codes just
  /// show the room name and IP.
  static String displayFor(AppStateProvider provider, Map<String, dynamic> p) {
    final String roomName = p['roomName']?.toString() ?? '';
    final String code = roomName.split(' ').first;
    final String fullName = provider.fullBuildingNameForCode(code);
    final String ip = ipOf(p);
    final String suffix = ip.isEmpty ? '' : ' ($ip)';
    return fullName.isEmpty
        ? '$roomName$suffix'
        : '$roomName - $fullName$suffix';
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();

    // Display string -> processor entry, in processors.json order
    final Map<String, Map<String, dynamic>> byDisplay = {};
    for (final proc in provider.processors) {
      if (proc is Map) {
        final p = Map<String, dynamic>.from(proc);
        byDisplay[displayFor(provider, p)] = p;
      }
    }

    final String initialText = initialProcessor == null
        ? ''
        : displayFor(provider, Map<String, dynamic>.from(initialProcessor!));

    FocusNode? fieldFocus;
    return Autocomplete<String>(
      // Remount when the selection changes elsewhere (e.g. Clear button)
      // so initialValue re-applies; stable while typing.
      key: ValueKey('procsearch_${initialProcessor?['roomId']}_${byDisplay.length}'),
      initialValue: TextEditingValue(text: initialText),
      optionsBuilder: (TextEditingValue textEditingValue) {
        final String text = textEditingValue.text;
        // Show the FULL list while the field still holds the current
        // selection, otherwise it filters itself down to one entry.
        if (text.isEmpty || text == initialText) return byDisplay.keys;
        // Separator-insensitive: "BSS103", "BSS 103" and "bss-103" all find
        // the same room, and an IP can be typed with or without its dots.
        // Best match first: the rooms of the building whose code was typed,
        // then the rest - see searchByBuilding.
        return searchByBuilding(
          byDisplay.keys,
          text,
          codeOf: (d) => d.split(' ').first,
          leadOf: (d) => d.split(' - ').first.split(' (').first,
        );
      },
      onSelected: (String selection) {
        fieldFocus?.unfocus(); // Close the options overlay
        final p = byDisplay[selection];
        if (p != null) onSelected(p);
      },
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
        fieldFocus = focusNode;
        return Focus(
          // Gaining focus counts as engaging with the search, so clicking into
          // the box is enough — the caller doesn't have to wait for a keystroke.
          onFocusChange: (hasFocus) {
            if (hasFocus) onInteracted?.call();
          },
          child: TextFormField(
            controller: controller,
            focusNode: focusNode,
            enabled: enabled,
            decoration: InputDecoration(
              labelText: label,
              helperText: helperText,
              helperMaxLines: 2,
              border: const OutlineInputBorder(),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: enabled
                  ? ClearFieldButton(
                      key: const ValueKey('processor_search_clear'),
                      controller: controller,
                      onCleared: onCleared,
                      tooltip: clearTooltip,
                    )
                  : null,
            ),
            // Typing counts too, for anyone who tabs in or pastes.
            onChanged: (_) => onInteracted?.call(),
            // ENTER PICKS THE HIGHLIGHTED ROOM. Autocomplete hands the
            // field builder this callback and does nothing with the key
            // itself, so a custom fieldViewBuilder that drops it - as this
            // one did - leaves the list navigable by arrow key but only
            // selectable by mouse. Wiring it through means Enter chooses
            // the highlighted entry (the top match until the arrows move
            // it) and fires onSelected, which is what fills the IP and
            // password below.
            onFieldSubmitted: (_) => onFieldSubmitted(),
          ),
        );
      },
    );
  }
}

/// View for mapping application paths and selecting the active deployment room
/// HOW WIDE THE BUTTON ON THE END OF A PATH ROW IS, at the reader's own text
/// size.
///
/// Every file-path row on the settings tab is a field that stretches and a
/// button that does not, and the button used to be exactly as wide as its own
/// label. So 'Reload Rules' was narrower than 'Reload Catalog', the field
/// beside it was correspondingly longer, and five rows that are the same row
/// ended in five different places down the page - which reads as five
/// different kinds of row rather than one kind repeated.
///
/// One width, set from the longest label there is, puts every field on the
/// same right-hand edge and makes every button the same size.
///
/// A BOX THAT DOES NOT GROW IS A LABEL THAT GETS CUT. Fixed at 264 this was a
/// tidy column on the machine it was written on and 'Re-read Mod...' on a
/// display at 150%, where the type is half again as big and the box was not -
/// the one failure mode this app cares most about, because the people reading
/// these screens in meeting rooms are exactly the ones with their text turned
/// up. It is grown the way the type inside it is grown; see [gridMetric],
/// which is how every other fixed dimension in the app handles the same
/// question.
const double _kSettingsActionWidth = 280;
const double _kSettingsActionHeight = 56;

/// The button on the end of a path row, at the one size they all share.
///
/// The height tracks an [OutlineInputBorder] text field, so the button sits
/// square with the field rather than floating above its helper text.
Widget _settingsAction(BuildContext context, Widget button) => SizedBox(
      width: gridMetric(context, _kSettingsActionWidth),
      height: gridMetric(context, _kSettingsActionHeight),
      child: button,
    );

/// YOU, IN THE CORNER: your avatar. Pressed, it shows your name and email,
/// opens your profile, and is the way into Application Configuration - the
/// same menu the debugger app has.
class ProfileButton extends StatelessWidget {
  /// More entries, at the top of the menu under who you are - the top bar's
  /// lesser buttons on iPad and iPhone. See [_MobileProfileButton].
  final List<ProfileMenuExtra> extras;

  /// A green count on the avatar - the team online, when [extras] holds
  /// Team. Nothing at 0.
  final int badge;

  const ProfileButton({super.key, this.extras = const [], this.badge = 0});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final user = provider.collab.me.user;
    final picture = provider.myAvatarFile;
    final email = provider.userEmail.trim();
    final scheme = Theme.of(context).colorScheme;
    final subtle = TextStyle(color: scheme.onSurfaceVariant, fontSize: 12);
    return PopupMenuButton<String>(
      key: const ValueKey('profile_button'),
      // The hover card below says who this is; the button's own tooltip
      // would stack a second one on it.
      tooltip: '',
      offset: const Offset(0, 44),
      // Wide enough for a whole campus address - the menu's own width cut
      // dstanley@csuchico.edu off on a phone.
      constraints: BoxConstraints(
        minWidth: math.min(340, MediaQuery.sizeOf(context).width - 24),
        maxWidth: math.max(340, MediaQuery.sizeOf(context).width - 24),
      ),
      onSelected: (v) {
        if (v == 'profile') showProfileDialog(context);
        if (v == 'settings' && !provider.settingsOpen) {
          provider.toggleSettings();
        }
        if (v == 'theme') provider.toggleTheme();
        if (v == 'help') showHelpBook(context);
        if (v == 'scan_quotes') showQuoteScanner(context, pick: true);
        if (v.startsWith('extra_')) {
          extras[int.parse(v.substring(6))].onTap?.call();
        }
      },
      itemBuilder: (context) => [
        // Who you are, in full ink - a disabled item greyed the name and
        // address out - and a tap on it opens your profile.
        PopupMenuItem<String>(
          value: 'profile',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CollabAvatarCircle(
              user: user,
              picture: picture,
              radius: 32,
            ),
            title: Text(provider.profileName),
            subtitle: Text(
              email.isEmpty ? 'No email set' : email,
              softWrap: true,
            ),
          ),
        ),
        const PopupMenuDivider(),
        for (var i = 0; i < extras.length; i++) ...[
          if (extras[i].dividerBefore) const PopupMenuDivider(),
          PopupMenuItem<String>(
            value: 'extra_$i',
            enabled: extras[i].onTap != null,
            child: ListTile(
              key: ValueKey(extras[i].key),
              contentPadding: EdgeInsets.zero,
              enabled: extras[i].onTap != null,
              leading: Icon(extras[i].icon),
              title: Text(extras[i].label),
            ),
          ),
          if (i == extras.length - 1) const PopupMenuDivider(),
        ],
        const PopupMenuItem<String>(
          value: 'profile',
          child: ListTile(
            key: ValueKey('profile_menu_profile'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.manage_accounts_outlined),
            title: Text('Your profile'),
          ),
        ),
        PopupMenuItem<String>(
          value: 'theme',
          child: ListTile(
            key: const ValueKey('toggle_theme'),
            contentPadding: EdgeInsets.zero,
            leading:
                Icon(provider.isDarkMode ? Icons.light_mode : Icons.dark_mode),
            title: Text(provider.isDarkMode
                ? 'Switch to light mode'
                : 'Switch to dark mode'),
          ),
        ),
        const PopupMenuItem<String>(
          value: 'scan_quotes',
          child: ListTile(
            key: ValueKey('profile_menu_scan_quotes'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.document_scanner_outlined),
            title: Text('Scan quote PDFs'),
            subtitle: Text('Lines to copy, Excel or CSV'),
          ),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
          value: 'settings',
          child: ListTile(
            key: ValueKey('profile_menu_settings'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.settings),
            title: Text('Application Configuration'),
          ),
        ),
        const PopupMenuItem<String>(
          value: 'help',
          child: ListTile(
            key: ValueKey('open_help'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.help_outline),
            title: Text('Help'),
            subtitle: Text('Every feature, searchable (F1)'),
          ),
        ),
      ],
      // Your picture in the top bar, with a card on hover - the CTS
      // Dashboard's. The card takes the theme's own surface and text colors;
      // the default tooltip is light in dark mode. Only App Config's avatar
      // grows on hover.
      child: Tooltip(
        key: const ValueKey('profile_hover_card'),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Theme.of(context).dividerColor),
          boxShadow: const [
            BoxShadow(
                blurRadius: 8, color: Colors.black26, offset: Offset(0, 2)),
          ],
        ),
        richMessage: WidgetSpan(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CollabAvatarCircle(user: user, picture: picture, radius: 36),
                const SizedBox(width: 12),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(provider.profileName,
                        style: TextStyle(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.bold,
                            fontSize: 14)),
                    if (email.isNotEmpty) Text(email, style: subtle),
                    if (user.isNotEmpty && user != provider.profileName)
                      Text('Signed in as $user', style: subtle),
                    const SizedBox(height: 2),
                    Text(
                        'Profile, settings and help are in this menu',
                        style: subtle.copyWith(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant
                                .withValues(alpha: 0.8))),
                  ],
                ),
              ],
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Badge(
            isLabelVisible: badge > 0,
            backgroundColor: Colors.green.shade800,
            label: Text('$badge'),
            child:
                CollabAvatarCircle(user: user, picture: picture, radius: 15),
          ),
        ),
      ),
    );
  }
}

/// One more entry in [ProfileButton]'s menu.
class ProfileMenuExtra {
  final String key;
  final IconData icon;
  final String label;

  /// Null: shown greyed out.
  final VoidCallback? onTap;

  /// A line above this one.
  final bool dividerBefore;

  const ProfileMenuExtra(this.key, this.icon, this.label, this.onTap,
      {this.dividerBefore = false});
}

/// Your profile: name, email and avatar, how the app looks to you, and what
/// goes on your estimate PDFs.
Future<void> showProfileDialog(BuildContext context) => showDialog<void>(
  context: context,
  builder: (_) => const _ProfileDialog(),
);

class _ProfileDialog extends StatefulWidget {
  const _ProfileDialog();

  @override
  State<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<_ProfileDialog> {
  /// Filling the window, from the button by the title.
  bool _max = false;
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final theme = Theme.of(context);
    final screen = MediaQuery.of(context).size;
    return AlertDialog(
      key: const ValueKey('profile_dialog'),
      insetPadding: _max || isPhone(context)
          ? const EdgeInsets.all(12)
          : const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      title: DialogTitle(
        const Text('Your profile'),
        actions: [
          IconButton(
            key: const ValueKey('profile_maximize'),
            tooltip: _max ? 'Restore' : 'Make it larger',
            icon: Icon(_max ? Icons.fullscreen_exit : Icons.fullscreen),
            onPressed: () => setState(() => _max = !_max),
          ),
        ],
      ),
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 4, 0),
      content: SizedBox(
        width: _max ? screen.width - 32 : 820,
        height: _max ? screen.height - 200 : null,
        // The bar runs in a lane of its own right of the content, so it
        // never sits on the estimate settings' text.
        child: Scrollbar(
          controller: _scroll,
          thumbVisibility: true,
          child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.only(right: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${Platform.isIOS ? 'Signed in' : Platform.isMacOS ? 'Signed in to this Mac' : 'Signed in to Windows'} as '
                '${provider.collab.me.user} on '
                '${provider.collab.me.machine}.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('profile_name'),
                initialValue: provider.userDisplayName,
                decoration: InputDecoration(
                  labelText: 'Name',
                  hintText: provider.collab.me.user,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (v) => provider.updateSetting('userDisplayName', v),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('profile_email'),
                initialValue: provider.userEmail,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  hintText: 'name@csuchico.edu',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => provider.updateSetting('userEmail', v),
              ),
              const SizedBox(height: 20),
              const AvatarSettingsSection(),
              const SizedBox(height: 20),
              SettingsSection(
                id: 'appearance',
                title: 'Appearance',
                summary: 'Theme, accent color, and interface and text size',
                icon: Icons.palette_outlined,
                children: const [AppearanceSettings()],
              ),
              SettingsSection(
                id: 'estimate_pdf',
                title: 'Estimate PDF',
                summary: 'Who prepared it, the notice, logo and accent color',
                icon: Icons.picture_as_pdf_outlined,
                children: const [EstimateSettingsSection()],
              ),
              const SizedBox(height: 4),
            ],
          ),
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.settings, size: 18),
          label: const Text('Application Configuration'),
          onPressed: () {
            Navigator.of(context).pop();
            if (!provider.settingsOpen) provider.toggleSettings();
          },
        ),
      ],
    );
  }
}

/// Theme, colors, and interface and text size - the profile's Appearance.
class AppearanceSettings extends StatelessWidget {
  const AppearanceSettings({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // --- THEME STYLE ---
        // Two styles, each with its own accent swatch picker below:
        // Classic (flex_color_scheme, the default) and Auris (sci-fi HUD).
        // Dark/light stays on the toolbar toggle.
        DropdownButtonFormField<String>(
          decoration: const InputDecoration(
            labelText: 'Theme Style',
            helperText:
                'Both styles use the accent color you pick below. The sun/moon '
                'button still switches between dark and light.',
            border: OutlineInputBorder(),
          ),
          initialValue: provider.themeStyle,
          items: [
            _themeStyleItem('classic', 'Classic (Default)',
                RoomConfigApp.parseHexColor(provider.classicColor)),
            _themeStyleItem(
                'auris',
                'Auris (Sci-Fi)',
                RoomConfigApp.parseHexColor(provider.aurisColor,
                    fallback: const Color(0xFFF0A500))),
          ],
          onChanged: (val) {
            if (val != null) provider.updateSetting('themeStyle', val);
          },
        ),
        const SizedBox(height: 12),

        // --- ACCENT COLOR PICKER (swatches follow the selected style) ---
        Text(
            provider.themeStyle == 'auris'
                ? 'Auris Accent Color'
                : 'Classic Accent Color',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        provider.themeStyle == 'auris'
            ? const AccentColorPicker(
                settingKey: 'aurisColor',
                swatches: RoomConfigApp.aurisSwatches)
            : const AccentColorPicker(
                settingKey: 'classicColor',
                swatches: RoomConfigApp.classicSwatches),
        const SizedBox(height: 16),

        // --- SECONDARY ELEMENT COLOR (Classic only; Auto = theme-derived).
        // Auris bakes its own slate secondary, so it has no picker here.
        if (provider.themeStyle == 'classic') ...[
          Text('Classic Secondary Color (other elements)',
              style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            'Colors highlights, chips and toggles. Auto works it out from the accent color.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          const AccentColorPicker(
              settingKey: 'classicSecondary',
              swatches: RoomConfigApp.classicSwatches,
              allowAuto: true),
        ],
        const SizedBox(height: 20),

        // --- INTERFACE SIZE ---
        // The whole window's scale on top of the fit to the monitor, not
        // Windows' display scaling. See [AppScale].
        Builder(builder: (context) {
          final Map<String, String> sizes = {
            '0': Platform.isWindows ? 'Follow Windows' : 'Follow the system',
            '0.5': '50%',
            '0.6': '60%',
            '0.7': '70%',
            '0.75': '75%',
            '0.8': '80%',
            '0.9': '90%',
            '1.0': '100%',
            '1.1': '110%',
            '1.25': '125%',
            '1.5': '150%',
            '1.75': '175%',
            '2.0': '200%',
          };
          final String current = sizes.keys.firstWhere(
              (k) => double.parse(k) == provider.uiScale,
              orElse: () => '');
          return DropdownButtonFormField<String>(
            key: const ValueKey('ui_scale'),
            decoration: InputDecoration(
              labelText: 'Interface Size',
              helperText: Platform.isMacOS
                  ? 'Makes the whole app smaller or larger than macOS '
                      'draws it. You can pinch on the trackpad too.'
                  : 'The app already fits itself to the screen, whatever your '
                      'Windows display scaling is. This makes it smaller or '
                      'larger on top of that. You can pinch on a touchpad too.',
              border: OutlineInputBorder(),
            ),
            initialValue: (current.isNotEmpty) ? current : null,
            items: sizes.entries
                .map((e) =>
                    DropdownMenuItem(value: e.key, child: Text(e.value)))
                .toList(),
            onChanged: (val) {
              if (val != null) provider.updateSetting('uiScale', val);
            },
          );
        }),
        const SizedBox(height: 20),

        // --- TEXT SIZE ---
        // App-wide text scale, applied via the MediaQuery text scaler that
        // wraps the MaterialApp. Persisted like every other setting.
        Builder(builder: (context) {
          const Map<String, String> sizes = {
            '0.7': 'Tiny (70%)',
            '0.85': 'Small (85%)',
            '1.0': 'Normal (100%)',
            '1.15': 'Large (115%)',
            '1.3': 'Extra Large (130%)',
            '1.5': 'Huge (150%)',
            '1.75': '175%',
            '2.0': '200%',
          };
          // Match the stored double back to an option key; null (no
          // selection shown) if it was hand-set to something unlisted.
          final String current = sizes.keys.firstWhere(
              (k) => double.parse(k) == provider.textScale,
              orElse: () => '');
          return DropdownButtonFormField<String>(
            decoration: const InputDecoration(
              labelText: 'Text Size',
              helperText: 'Scales all text in the app.',
              border: OutlineInputBorder(),
            ),
            initialValue: (current.isNotEmpty) ? current : null,
            items: sizes.entries
                .map((e) =>
                    DropdownMenuItem(value: e.key, child: Text(e.value)))
                .toList(),
            onChanged: (val) {
              if (val != null) provider.updateSetting('textScale', val);
            },
          );
        }),
      ],
    );
  }
}
class AppSettingsView extends StatelessWidget {
  const AppSettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();

    return ListView(
      padding: const EdgeInsets.all(32.0),
      children: [
        // A Wrap rather than a Row: the heading and the button together are
        // wider than a half-width window at 130% text, and a Row would run the
        // button off the edge behind the overflow stripes. Here it drops onto
        // its own line instead.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 8,
          children: [
            Text('Application Configuration', style: Theme.of(context).textTheme.headlineMedium),
            // Re-opens the same dialog shown on the very first launch, for
            // fixing paths guided-style instead of field by field.
            OutlinedButton.icon(
              icon: const Icon(Icons.tune),
              label: const Text('Run First-Time Setup'),
              onPressed: () => showDialog(
                context: context,
                barrierDismissible: false,
                builder: (_) => const FirstRunSetupDialog(),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        // All settings on this tab persist to a plain JSON file that travels
        // with the app, replacing the old hidden OS preference store.
        Text(
          'Settings are saved automatically to ${provider.settingsFilePath}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 22),
        // --- APPLICATION UPDATES ---
        // [SETTINGS KIT]: first in every CTS app. New versions come from the
        // release folder on the file share; see app_updates.dart.
        AppUpdatesSettingsSection(
          updater: appUpdater,
          pickFolder: () => getDirectoryPathCompat(
            dialogTitle: 'Select the release folder',
          ),
        ),
        // --- APPLICATION LOGS ---
        // [SETTINGS KIT]: second in every CTS app: View logs, the time zone
        // and Open log folder, then where this app writes them.
        AppLogsSettingsSection(
          config: configuratorLogViewerConfig(),
          logLocation: AppLogger.logFolder,
          children: [
        const SizedBox(height: 10),
        Text(
          'Each session writes a log, and it\'s kept for 30 days in '
          '${AppLogger.logFolder}.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        // Where the session logs go. Blank is the per-user default, which is
        // also where native crashes are always logged.
        TextFormField(
          key: ValueKey('logFolderPath_${provider.logFolderPath}'),
          initialValue: provider.logFolderPath,
          decoration: InputDecoration(
            labelText: 'Log Folder',
            hintText: AppLogger.defaultLogFolder,
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: const Icon(Icons.folder_open),
              tooltip: 'Choose the log folder',
              onPressed: () async {
                final picked = await getDirectoryPathCompat(
                  dialogTitle: 'Choose where the logs are written',
                  initialDirectory: AppLogger.logFolder,
                );
                if (picked != null) {
                  provider.updateSetting('logFolderPath', picked);
                }
              },
            ),
          ),
          onFieldSubmitted: (v) => provider.updateSetting('logFolderPath', v),
        ),
          ]
        ),

        // --- AUTOSAVE ---
        // Recovery copies on a timer. Read the header comment on
        // AppStateProvider.writeAutosaveSnapshot for why this never writes
        // over the user's own files: an autosave that saved would make "close
        // without saving" impossible to honor, and would make the warning on
        // exit a lie.
        SettingsSection(
          id: 'autosave',
          title: 'Autosave and recovery',
          summary: 'Recovery copies of unsaved work, and where they are kept',
          icon: Icons.backup_outlined,
          children: [
        SwitchListTile(
          key: const ValueKey('autosave_enabled'),
          title: const Text('Keep a recovery copy of unsaved work'),
          subtitle: const Text(
              'While a room or project has unsaved changes, the app keeps a '
              'working copy of it (config, drawings, racks, plans and '
              'estimate) in its own folder. It never writes to your files. '
              'Only Save does that, and saving deletes the copy. If the app '
              'closes before you save, you\'ll get the copy back the next '
              'time you open that file, with a list of every difference.'),
          value: provider.autosaveEnabled,
          onChanged: (val) => provider.setAutosaveEnabled(val),
        ),
        // The catalog saves for real - see AppStateProvider.autosaveCatalog.
        SwitchListTile(
          key: const ValueKey('catalog_autosave'),
          title: const Text('Save the catalog automatically'),
          subtitle: Text([
            'Saves the device catalog on the same clock whenever it has '
                'changes, so you don\'t have to press Save. It merges with '
                'whatever others have saved, just like Save. If a changed '
                'entry has no category it waits, so Save can ask you for one.',
            if (provider.catalogAutosaveNote.isNotEmpty)
              provider.catalogAutosaveNote
            else if (provider.lastCatalogAutosaveAt != null)
              'Last saved automatically at '
                  '${TimeOfDay.fromDateTime(provider.lastCatalogAutosaveAt!).format(context)}.',
          ].join('\n')),
          value: provider.catalogAutosave,
          onChanged: (val) => provider.setCatalogAutosave(val),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 16,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 240,
              child: DropdownButtonFormField<int>(
                key: const ValueKey('autosave_interval'),
                initialValue:
                    AppStateProvider.kAutosaveIntervals
                            .contains(provider.autosaveMinutes)
                        ? provider.autosaveMinutes
                        : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'How often',
                  helperText: 'Recovery copies and catalog saves; only '
                      'when there is unsaved work',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final m in AppStateProvider.kAutosaveIntervals)
                    DropdownMenuItem(
                      value: m,
                      child: Text('Every $m minute${m == 1 ? '' : 's'}'),
                    ),
                ],
                onChanged: provider.autosaveEnabled || provider.catalogAutosave
                    ? (val) {
                        if (val != null) provider.setAutosaveMinutes(val);
                      }
                    : null,
              ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.backup_outlined),
              label: const Text('Copy unsaved work now'),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final folder =
                    await provider.writeAutosaveSnapshot(force: true);
                showTimedSnackBar(
                  messenger,
                  SnackBar(
                    duration: const Duration(seconds: 6),
                    content: Text(folder.isEmpty
                        ? (provider.lastAutosaveError.isEmpty
                            ? 'Everything\'s saved, so there\'s nothing for a '
                                'recovery copy to hold.'
                            : 'The recovery copy failed: '
                                '${provider.lastAutosaveError}')
                        : 'Recovery copy written to $folder'),
                    backgroundColor: provider.lastAutosaveError.isEmpty
                        ? null
                        : snackErrorFillOn(messenger),
                  ),
                );
              },
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.folder_open),
              label: const Text('Open recovery folder'),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final error = await provider.openAutosaveFolder();
                if (error != null) {
                  showTimedSnackBar(
                    messenger,
                    SnackBar(content: Text(error)),
                  );
                }
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '${autosaveStatusLine(provider)}\n'
          'Recovery copies live in ${provider.autosaveFolder}, one folder '
          'per file. Each one\'s deleted as soon as you save its document.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
          ],
        ),

        SettingsSection(
          id: 'data',
          title: 'Data files',
          summary: 'Buildings, template, schema, catalog, flow rules, key map '
              'and processors',
          icon: Icons.description_outlined,
          children: [
        // Buildings JSON Path
        SettingsPathField(
          provider: provider,
          settingKey: 'buildingsFilePath',
          value: provider.buildingsFilePath,
          decoration: InputDecoration(
            labelText: 'Buildings JSON File Path',
            // Blank = buildings.json in the Root Folder
            hintText: provider.effectiveBuildingsFilePath,
            helperText: 'Blank = buildings.json in the Root Folder',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: const Icon(Icons.file_open),
              tooltip: 'Select JSON File',
              onPressed: () async {
                FilePickerResult? result = await pickFilesCompat(
                  type: FileType.custom, 
                  allowedExtensions: ['json']
                );
                if (result != null) {
                  // updateSetting reloads the buildings list itself
                  provider.updateSetting('buildingsFilePath', result.files.single.path!);
                }
              },
            ),
          ),
        ),
        const SizedBox(height: 20),

        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Default config.json Template Path
            Expanded(
              child: SettingsPathField(
                provider: provider,
                settingKey: 'templateFilePath',
                value: provider.templateFilePath,
                decoration: InputDecoration(
                  labelText: 'Default config.json Template Path',
                  // Blank = config.json in the Root Folder
                  hintText: provider.effectiveTemplateFilePath,
                  helperText: 'Blank = config.json in the Root Folder',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.file_open),
                    tooltip: 'Select JSON File',
                    onPressed: () async {
                      FilePickerResult? result = await pickFilesCompat(
                        type: FileType.custom, 
                        allowedExtensions: ['json']
                      );
                      if (result != null) {
                        provider.updateSetting('templateFilePath', result.files.single.path!);
                      }
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            _settingsAction(
              context,
              ElevatedButton.icon(
                icon: const Icon(Icons.upload_file),
                label: const Text('Load Template'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue.shade700,
                  foregroundColor: Colors.white, // FIX: label/icon were unreadable in light mode
                ),
                onPressed: () async {
                  // Validates & registers the template only. The file is not
                  // opened into the editor until 'Create New Config' is pressed.
                  // A blank field validates the default: config.json in the
                  // Root Folder / working directory.
                  bool valid = await provider
                      .validateConfigTemplate(provider.effectiveTemplateFilePath);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(valid
                          ? 'Template validated & saved as default. Use "Create New Config" to start from it.'
                          : 'No valid template at ${provider.effectiveTemplateFilePath} (missing or invalid JSON).'),
                      backgroundColor: valid ? Colors.green.shade800 : Colors.red.shade700,
                    ));
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // UI Schema (GUI field definitions) Path
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SettingsPathField(
                provider: provider,
                settingKey: 'uiSchemaPath',
                value: provider.uiSchemaPath,
                decoration: InputDecoration(
                  labelText: 'UI Schema File Path (ui_schema.json)',
                  hintText: 'Blank = ui_schema.json in the Root Folder / next to the app',
                  helperText: 'Active schema: ${provider.uiSchema.source} - ${provider.uiSchema.fieldCount} field definitions',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.file_open),
                    tooltip: 'Select JSON File',
                    onPressed: () async {
                      FilePickerResult? result = await pickFilesCompat(
                        type: FileType.custom,
                        allowedExtensions: ['json'],
                      );
                      if (result != null) {
                        provider.updateSetting('uiSchemaPath', result.files.single.path!);
                      }
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            _settingsAction(
              context,
              ElevatedButton.icon(
                icon: const Icon(Icons.refresh),
                label: const Text('Reload Schema'),
                onPressed: () async {
                  // Pull in edits made to ui_schema.json without restarting
                  await provider.loadUiSchema();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text('Schema reloaded: ${provider.uiSchema.source} '
                          '(${provider.uiSchema.fieldCount} field definitions)'),
                    ));
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // Device Catalog (av_devices.json) Path
        //
        // The one worth pointing at a SHARE: the catalog is the department's
        // price list, and a save merges another editor's changes rather than
        // overwriting them, so several people can keep it up to date at once.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SettingsPathField(
                provider: provider,
                settingKey: 'avDevicesFilePath',
                value: provider.avDevicesFilePath,
                key: ValueKey(
                    'avDevicesFilePath_${provider.avDevicesFilePath}'),
                decoration: InputDecoration(
                  labelText: 'Device Catalog File Path (av_devices.json)',
                  hintText:
                      'Blank = av_devices.json in the Root Folder / next to the app',
                  helperText:
                      'Active catalog: ${provider.avDeviceLibrary.source} - '
                      '${provider.avDeviceLibrary.customCount} priced entries. '
                      'Put it on a shared drive and everyone works from one '
                      'price list. Saves merge, so nobody overwrites anybody.',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.file_open),
                    tooltip: 'Select JSON File',
                    onPressed: () async {
                      FilePickerResult? result = await pickFilesCompat(
                        type: FileType.custom,
                        allowedExtensions: ['json'],
                      );
                      if (result != null) {
                        provider.updateSetting(
                            'avDevicesFilePath', result.files.single.path!);
                      }
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            _settingsAction(
              context,
              ElevatedButton.icon(
                icon: const Icon(Icons.refresh),
                label: const Text('Reload Catalog'),
                onPressed: () async {
                  // Pick up what a colleague has saved to the share since
                  // this copy read it — and reset the baseline a merge
                  // measures against, so the next save is weighed against
                  // what is actually in the file now.
                  await provider.loadAvDeviceLibrary();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(
                          'Catalog reloaded: ${provider.avDeviceLibrary.source} '
                          '(${provider.avDeviceLibrary.customCount} entries)'),
                    ));
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // AV Flow Rules (av_flow_rules.json) Path
        //
        // Worth pointing at the same share as the catalog, and for the same
        // reason: the rules are a description of how this shop builds rooms —
        // which box a config key means, what goes between two ends that do not
        // take the same cable, what hangs off the USB switcher — and two
        // engineers drawing the same room should draw it the same way.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SettingsPathField(
                provider: provider,
                settingKey: 'flowRulesFilePath',
                value: provider.flowRulesFilePath,
                key: ValueKey(
                    'flowRulesFilePath_${provider.flowRulesFilePath}'),
                decoration: InputDecoration(
                  labelText: 'AV Flow Rules File Path (av_flow_rules.json)',
                  hintText:
                      'Blank = av_flow_rules.json in the Root Folder / next to '
                      'the app',
                  helperText:
                      'Active rules: ${provider.flowRules.source}. You edit them on '
                      'the Flow Rules tab. With no file at all, the app draws '
                      'with its built-in rules.',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.file_open),
                    tooltip: 'Select JSON File',
                    onPressed: () async {
                      FilePickerResult? result = await pickFilesCompat(
                        type: FileType.custom,
                        allowedExtensions: ['json'],
                      );
                      if (result != null) {
                        provider.updateSetting(
                            'flowRulesFilePath', result.files.single.path!);
                      }
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            _settingsAction(
              context,
              ElevatedButton.icon(
                icon: const Icon(Icons.refresh),
                label: const Text('Reload Rules'),
                onPressed: () async {
                  await provider.loadFlowRules();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(
                          'Flow rules reloaded: ${provider.flowRules.source}'),
                    ));
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // Legacy Key Map (key_map.json) Path
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SettingsPathField(
                provider: provider,
                settingKey: 'keyMapPath',
                value: provider.keyMapPath,
                decoration: InputDecoration(
                  labelText: 'Legacy Key Map File Path (key_map.json)',
                  hintText: 'Blank = key_map.json in the Root Folder / next to the app',
                  helperText: 'Active map: ${provider.keyMap.source} - ${provider.keyMap.ruleCount} rules. '
                      'Applied automatically when a config is loaded.',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.file_open),
                    tooltip: 'Select JSON File',
                    onPressed: () async {
                      FilePickerResult? result = await pickFilesCompat(
                        type: FileType.custom,
                        allowedExtensions: ['json'],
                      );
                      if (result != null) {
                        provider.updateSetting('keyMapPath', result.files.single.path!);
                      }
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            _settingsAction(
              context,
              ElevatedButton.icon(
                icon: const Icon(Icons.refresh),
                label: const Text('Reload Key Map'),
                onPressed: () async {
                  // Pull in edits made to key_map.json without restarting
                  await provider.loadKeyMap();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text('Key map reloaded: ${provider.keyMap.source} '
                          '(${provider.keyMap.ruleCount} rules)'),
                    ));
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // Processors JSON Path
        SettingsPathField(
          provider: provider,
          settingKey: 'processorsFilePath',
          value: provider.processorsFilePath,
          decoration: InputDecoration(
            labelText: 'Processors JSON File Path',
            // Blank = processors.json in the Root Folder; read automatically on boot
            hintText: provider.effectiveProcessorsFilePath,
            helperText: 'Blank = processors.json in the Root Folder. Read automatically on startup.',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: const Icon(Icons.file_open),
              tooltip: 'Select JSON File',
              onPressed: () async {
                FilePickerResult? result = await pickFilesCompat(
                  type: FileType.custom, 
                  allowedExtensions: ['json']
                );
                if (result != null) {
                  // updateSetting reloads the processors list itself
                  provider.updateSetting('processorsFilePath', result.files.single.path!);
                }
              },
            ),
          ),
        ),
        const SizedBox(height: 20),
        
        Align(
          alignment: Alignment.centerLeft,
          child: ElevatedButton.icon(
            icon: const Icon(Icons.sync),
            label: const Text('Load Processors Data'),
            onPressed: () => provider.loadProcessorsList(),
          ),
        ),
        const SizedBox(height: 20),

          ],
        ),

        // Appearance and the estimate PDF are in the profile - see
        // [_ProfileDialog].
        SettingsSection(
          id: 'behavior',
          title: 'Editing behavior',
          summary: 'Device defaults on load, delete confirmation, and finding '
              'rooms in a folder',
          icon: Icons.tune,
          children: [
        // --- DEVICE DEFAULTS ON LOAD ---
        // Load-time counterpart of ui_schema.json "device_defaults": also
        // fill missing baseline properties when opening an existing config.
        SwitchListTile(
          title: const Text('Fill missing device defaults when loading'),
          subtitle: const Text(
              'Adds properties from ui_schema.json "device_defaults" that a '
              'loaded config\'s devices are missing (DSP audio groups, for example). '
              'You\'ll see them listed when the file loads, and nothing\'s '
              'saved until you export or apply.'),
          value: provider.fillDeviceDefaultsOnLoad,
          onChanged: (val) => provider.setFillDeviceDefaultsOnLoad(val),
        ),
        const SizedBox(height: 8),

        // --- DELETE CONFIRMATION ---
        // Gate for the trash buttons on the Devices/System tabs: off =
        // one-click removal with no dialog (Check Defaults restores mistakes).
        SwitchListTile(
          title: const Text('Confirm before deleting settings'),
          subtitle: const Text(
              'Asks before a trash button removes a property from the config '
              '(Devices & System tabs), and before the Delete key removes a '
              'device from the signal flow. Turn it off for one-click deletes. '
              'If you remove something by mistake, "Check Defaults" can add it back.'),
          value: provider.confirmBeforeDelete,
          onChanged: (val) => provider.setConfirmBeforeDelete(val),
        ),

        SwitchListTile(
          key: const ValueKey('briefing_on_open_switch'),
          title: const Text('Show where a project stands when it opens'),
          subtitle: const Text(
              'Pops up when something is late or due soon. The "Where it '
              'stands" button on the Project tab shows it any time.'),
          value: provider.briefingOnProjectOpen,
          onChanged: provider.setBriefingOnProjectOpen,
        ),
        const SizedBox(height: 20),

        // --- HOW DEEP A ROOM SCAN LOOKS ---
        // "Find rooms in a folder…" on the new-project screen walks down from
        // the folder it is pointed at. Two levels is what this app writes; a
        // site whose configs come off the processor keeps them further down
        // (BSS 101/code/upload_to_root/config.json is four), and there is no
        // depth that is right for both — too shallow finds nothing, too deep
        // starts returning archived copies as if they were rooms.
        Text('Finding rooms in a folder',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 12),
        SizedBox(
          width: 320,
          child: DropdownButtonFormField<int>(
            key: const ValueKey('room_scan_depth'),
            initialValue: AppStateProvider.kRoomScanDepths
                    .contains(provider.roomScanDepth)
                ? provider.roomScanDepth
                : null,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'How deep to look for room configs',
              helperText:
                  'Sub-folders under the folder you point at. Raise it if '
                  'each room keeps its config further down (like '
                  '101/code/upload_to_root). Lower it if a scan comes back '
                  'with backup copies.',
              helperMaxLines: 4,
              border: OutlineInputBorder(),
            ),
            items: [
              for (final d in AppStateProvider.kRoomScanDepths)
                DropdownMenuItem(
                  value: d,
                  child: Text(d == 1
                      ? 'The folder itself only'
                      : '$d folders down'),
                ),
            ],
            onChanged: (val) {
              if (val != null) provider.setRoomScanDepth(val);
            },
          ),
        ),
          ],
        ),

        // --- FILES AND FOLDERS ---
        // Where everything is read from. The Root Folder first: every blank
        // path below falls back to it.
        SettingsSection(
          id: 'files',
          title: 'Files and folders',
          summary: 'The Root Folder, modules, manuals, and the data files the '
              'app reads',
          icon: Icons.folder_outlined,
          children: [
        _rootFolderField(context, provider),
        const SizedBox(height: 20),

        // Python Modules Path
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SettingsPathField(
                provider: provider,
                settingKey: 'modulesPath',
                value: provider.modulesPath,
                decoration: InputDecoration(
                  labelText: 'Python Modules Path',
                  // Blank = the "devices" sub-folder of the Root Folder
                  hintText: provider.effectiveModulesPath,
                  helperText:
                      'Blank = "devices" sub-folder of the Root Folder. '
                      '${provider.availableModules.length} module'
                      '${provider.availableModules.length == 1 ? '' : 's'} '
                      'read. Drivers are only parsed once, so re-read them after '
                      'you edit one.',
                  helperMaxLines: 3,
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.folder),
                    tooltip: 'Select Directory',
                    onPressed: () async {
                      String? selectedDirectory =
                          await getDirectoryPathCompat();
                      if (selectedDirectory != null) {
                        provider.updateSetting(
                            'modulesPath', selectedDirectory);
                      }
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            // A DRIVER EDITED WHILE THE APP IS OPEN is a driver the app does
            // not know about: every .py is parsed once and the answer kept.
            // This re-reads the folder and then puts the open config back to
            // the drivers as they are NOW - see [offerModuleRecheck].
            _settingsAction(
              context,
              ElevatedButton.icon(
                key: const ValueKey('reload_python_modules'),
                icon: const Icon(Icons.refresh),
                label: const Text('Re-read Modules'),
                onPressed: () => offerModuleRecheck(context, provider),
              ),
            ),
          ],
        ),
        // A DRIVER WITH NO DEVICE_INFO IS SILENT, NOT BROKEN: it loads, it
        // answers, and its models simply never reach the Model dropdown -
        // which reads as the app not supporting the product. This is where
        // that is seen and fixed; see device_info_editor.dart.
        //
        // ON ITS OWN LINE, not on the row above. Every path row on this tab
        // is one field and one button of one fixed width, so the fields all
        // end on the same edge - see settings_path_rows_test.dart. A second
        // button in that row pushes one field short of the column.
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const ValueKey('edit_device_info'),
            icon: const Icon(Icons.description),
            label: const Text('What each driver declares…'),
            onPressed: () => showDeviceInfoEditor(context),
          ),
        ),
        const SizedBox(height: 20),

        // Build for Deployment folders, ready as soon as the app opens
        SettingsPathField(
          provider: provider,
          settingKey: 'deployTemplatePath',
          value: provider.deployTemplatePath,
          decoration: InputDecoration(
            labelText: 'Deployment Template Folder',
            helperText: 'The ControlScript template (with local_build.py). It\'s also picked up from the open room.',
            helperMaxLines: 2,
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: const Icon(Icons.folder),
              tooltip: 'Select Directory',
              onPressed: () async {
                final dir = await getDirectoryPathCompat();
                if (dir != null) {
                  provider.updateSetting('deployTemplatePath', dir);
                }
              },
            ),
          ),
        ),
        const SizedBox(height: 20),
        SettingsPathField(
          provider: provider,
          settingKey: 'deployOutputPath',
          value: provider.deployOutputPath,
          decoration: InputDecoration(
            labelText: 'Deployment Distribution Folder',
            helperText: 'Where built rooms and deployment logs go. '
                'Blank = the dist folder in the template.',
            helperMaxLines: 2,
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: const Icon(Icons.folder),
              tooltip: 'Select Directory',
              onPressed: () async {
                final dir = await getDirectoryPathCompat();
                if (dir != null) {
                  provider.updateSetting('deployOutputPath', dir);
                }
              },
            ),
          ),
        ),
        const SizedBox(height: 20),
        // Documentation Path (per-module PDF manuals)
        SettingsPathField(
          provider: provider,
          settingKey: 'documentationPath',
          value: provider.documentationPath,
          decoration: InputDecoration(
            labelText: 'Documentation Path (PDF manuals)',
            // Blank = the "documentation" sub-folder of the Root Folder
            hintText: provider.effectiveDocumentationPath,
            helperText: 'Blank = "documentation" sub-folder of the '
                'Root Folder. Each manual is '
                'named after its python module, like '
                'extr_dsp_DMP_64_Plus_Series.pdf',
            helperMaxLines: 3,
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: const Icon(Icons.folder),
              tooltip: 'Select Directory',
              onPressed: () async {
                String? selectedDirectory = await getDirectoryPathCompat();
                if (selectedDirectory != null) {
                  provider.updateSetting('documentationPath', selectedDirectory);
                }
              },
            ),
          ),
        ),
        const SizedBox(height: 20),

        // SPEC SHEETS - one shared folder, so a sheet attached to a catalog
        // entry on one machine opens on every other. See spec_sheets.dart.
        SettingsPathField(
          provider: provider,
          settingKey: 'specSheetFolder',
          value: provider.specSheetFolder,
          decoration: InputDecoration(
            labelText: 'Spec Sheet Folder (shared)',
            hintText: provider.effectiveSpecSheetFolder,
            helperText: 'Blank = "spec_sheets" sub-folder of the Root Folder. '
                'Point it at a shared folder: the Catalog tab files each sheet '
                'as <maker>/<model>.pdf and stores the name relative to here.',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: const Icon(Icons.folder_shared),
              tooltip: 'Select Directory',
              onPressed: () async {
                final dir = await getDirectoryPathCompat();
                if (dir != null) provider.updateSetting('specSheetFolder', dir);
              },
            ),
          ),
        ),
        const SizedBox(height: 20),

        // DEVICE MANUALS - the Manuals catalog the CTS Dashboard reads.
        // See device_manuals.dart.
        SettingsPathField(
          provider: provider,
          settingKey: 'manualsFolder',
          value: provider.manualsFolder,
          decoration: InputDecoration(
            labelText: 'Manuals Folder (device manuals)',
            hintText: provider.effectiveManualsFolder,
            helperText: 'Blank = the file share, or the Root Folder\'s manuals '
                'folder when the share can\'t be reached. Holds '
                'catalog\\manuals.json and files\\.',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: const Icon(Icons.menu_book),
              tooltip: 'Select Directory',
              onPressed: () async {
                final dir = await getDirectoryPathCompat();
                if (dir != null) provider.updateSetting('manualsFolder', dir);
              },
            ),
          ),
        ),
        // The file share, by its path: the button says where it goes.
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('manuals_use_file_share'),
            icon: const Icon(Icons.folder_shared, size: 16),
            label: const Text('Use the file share'),
            onPressed: () => provider.updateSetting(
                'manualsFolder', kDashboardManualsFolder),
          ),
        ),
        const SizedBox(height: 20),

        // [TEAM KIT]: the team folder - presence, the team chat and the
        // "working on" tags, shared with the CTS Dashboard and Instructor
        // Contact. Blank = the dashboard's own team folder on the share.
        SettingsPathField(
          provider: provider,
          settingKey: 'teamFolderPath',
          value: provider.teamFolderPath,
          decoration: InputDecoration(
            labelText: 'Team Folder (team chat, who is online, working-on tags)',
            hintText: provider.effectiveTeamFolder,
            helperText: 'Blank = the CTS Dashboard\'s team folder, so the chat '
                'and who is online are the same in every CTS app.',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: const Icon(Icons.folder_shared),
              tooltip: 'Select Directory',
              onPressed: () async {
                final dir = await getDirectoryPathCompat();
                if (dir != null) provider.updateSetting('teamFolderPath', dir);
              },
            ),
          ),
        ),
        const SizedBox(height: 20),

        // [SHARED ROOMS]: where room edits are kept on the share - Save Room
        // As starts here, and each save leaves a copy here.
        SettingsPathField(
          provider: provider,
          settingKey: 'sharedRoomsFolder',
          value: provider.sharedRoomsFolder,
          decoration: InputDecoration(
            labelText: 'Shared Rooms Folder (room edits on the share)',
            hintText: provider.effectiveSharedRoomsFolder,
            helperText: 'Blank = "Rooms" in the shared Projects folder. Save '
                'Room As starts here; each save copies the room to '
                '<folder>\\<BLDG_ROOM>.',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: const Icon(Icons.folder_shared),
              tooltip: 'Select Directory',
              onPressed: () async {
                final dir = await getDirectoryPathCompat();
                if (dir != null) {
                  provider.updateSetting('sharedRoomsFolder', dir);
                }
              },
            ),
          ),
        ),
        SwitchListTile(
          key: const ValueKey('copyRoomsToShare'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Copy each saved room to the Shared Rooms Folder'),
          subtitle: const Text('So the latest edit of every room is in one '
              'place on the share, wherever it was saved.'),
          value: provider.copyRoomsToShare,
          onChanged: provider.setCopyRoomsToShare,
        ),
        const SizedBox(height: 20),

        // THE CLASS SCHEDULE - where install windows are read from. See
        // class_schedule.dart.
        SettingsPathField(
          provider: provider,
          settingKey: 'classSchedulePath',
          value: provider.classSchedulePath,
          decoration: InputDecoration(
            labelText: 'Class Schedule (Facilities export .csv)',
            hintText: provider.effectiveClassSchedulePath,
            helperText: 'FacilitiesLinkClassScheduleDaily.csv - the same file '
                'the CTS-Dashboard reads. Used by Project > Timeline > Find '
                'maintenance windows. Blank = the Calendar folder on the file '
                'server, else that name in the Root Folder.',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              icon: const Icon(Icons.upload_file),
              tooltip: 'Select File',
              onPressed: () async {
                final picked = await pickFilesCompat(
                  type: FileType.custom,
                  allowedExtensions: const ['csv'],
                );
                final file = picked?.files.single.path;
                if (file != null) {
                  provider.updateSetting('classSchedulePath', file);
                }
              },
            ),
          ),
        ),
          ],
        ),

        // --- KEYBOARD SHORTCUTS ---
        // Every shortcut in the app, documented, and changeable. See
        // keyboard_shortcuts.dart.
        const SettingsSection(
          id: 'shortcuts',
          title: 'Keyboard shortcuts',
          summary: 'Save, undo, and the keys that delete, move and turn what '
              'is selected on a drawing',
          icon: Icons.keyboard_outlined,
          children: [KeyboardShortcutsSettings()],
        ),

        // The deployment target is on the File menu - see
        // [showDeploymentTargetDialog].

        // --- PRICING ---
        // Currency and which of a catalog entry's two prices the estimates
        // cost from. Both are app-wide: a shop bills in one currency, and
        // whether a job is quoted at list or at education pricing is a
        // decision about the job, not about each device.
        SettingsSection(
          id: 'pricing',
          title: 'Pricing and estimates',
          summary: 'Currency, default tax rate, and price tier',
          icon: Icons.request_quote_outlined,
          children: [
        // Wrap, not Row: three controls plus their explanation is more than a
        // narrow window has room for on one line, and this tab is read at
        // whatever width the app happens to be open at.
        Wrap(
          spacing: 16,
          runSpacing: 16,
          crossAxisAlignment: WrapCrossAlignment.start,
          children: [
            SizedBox(
              width: 240,
              child: DropdownButtonFormField<String>(
                initialValue: kCurrencySymbols.contains(provider.currencySymbol)
                    ? provider.currencySymbol
                    : null,
                // A dropdown sizes itself to its WIDEST item, not the selected
                // one, so without this the box wants the width of "New Zealand
                // dollar" and overflows whatever it is put in.
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Currency symbol',
                  helperText: 'Shown in front of every figure',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final c in kCurrencySymbols)
                    DropdownMenuItem(
                      value: c,
                      child: Text('$c   ${kCurrencyNames[c] ?? ''}'),
                    ),
                ],
                onChanged: (val) {
                  if (val != null) provider.updateSetting('currencySymbol', val);
                },
              ),
            ),
            // Anything not on the list — a currency code, a local symbol.
            SizedBox(
              width: 200,
              child: TextFormField(
                key: ValueKey('currencySymbol_${provider.currencySymbol}'),
                decoration: const InputDecoration(
                  labelText: 'Or type one',
                  helperText: 'Blank resets to \$',
                  border: OutlineInputBorder(),
                ),
                initialValue: provider.currencySymbol,
                onChanged: (val) =>
                    provider.updateSetting('currencySymbol', val),
              ),
            ),
            SizedBox(
              width: 200,
              child: TextFormField(
                decoration: InputDecoration(
                  labelText: 'Default tax rate',
                  helperText: 'New projects start with it',
                  suffixText: '%',
                  border: const OutlineInputBorder(),
                  enabledBorder: provider.defaultTaxPercent == 0
                      ? OutlineInputBorder(
                          borderSide: BorderSide(
                              color: Theme.of(context).colorScheme.error,
                              width: 2))
                      : null,
                ),
                initialValue: provider.defaultTaxPercent == 0
                    ? ''
                    : trimNumber(provider.defaultTaxPercent),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (val) =>
                    provider.updateSetting('defaultTaxPercent', val),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Estimate prices',
                    style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 6),
                // Short labels: two full names side by side is wider than a
                // narrow window, and a SegmentedButton does not wrap.
                SegmentedButton<PricingTier>(
                  segments: [
                    for (final t in PricingTier.values)
                      ButtonSegment(
                        value: t,
                        label: Text(kPricingTierShort[t] ?? t.name),
                        tooltip: kPricingTierLabels[t],
                      ),
                  ],
                  selected: {provider.pricingTier},
                  onSelectionChanged: (s) => provider.setPricingTier(s.first),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'Every catalog entry has both prices. A price you type on a room '
          'still beats either one. If the catalog can only price a line at the '
          'other tier, the estimate flags it instead of quietly costing it.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
          ],
        ),

        SettingsSection(
          id: 'processor',
          title: 'Processor connection',
          summary: 'SFTP settings and the saved processor password',
          icon: Icons.lan_outlined,
          children: [
        const Text(
            'SFTP settings used for every processor transfer. The defaults are '
            'Extron\'s standards. Only change them for nonstandard hardware.'),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                decoration: const InputDecoration(
                  labelText: 'SFTP Username',
                  helperText: 'Default: admin',
                  border: OutlineInputBorder(),
                ),
                initialValue: provider.sftpUsername,
                onChanged: (val) => provider.updateSetting('sftpUsername', val),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: TextFormField(
                decoration: const InputDecoration(
                  labelText: 'SFTP Port',
                  helperText: 'Default: 22022 (Extron secure file transfer)',
                  border: OutlineInputBorder(),
                ),
                initialValue: provider.sftpPort,
                keyboardType: TextInputType.number,
                onChanged: (val) => provider.updateSetting('sftpPort', val),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: TextFormField(
                decoration: const InputDecoration(
                  labelText: 'Remote config path',
                  helperText: 'Default: /config.json',
                  border: OutlineInputBorder(),
                ),
                initialValue: provider.sftpRemoteConfigPath,
                onChanged: (val) =>
                    provider.updateSetting('sftpRemoteConfigPath', val),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // --- DEFAULT PROCESSOR PASSWORD (opt-in) ---
        // Rooms are typically all on one standard admin credential, so the
        // password is the only thing retyped on every transfer. Unlike every
        // other value on this tab it never reaches app_config.json — it goes to
        // the OS keystore (DPAPI on Windows), encrypted for the logged-in
        // account. Still opt-in: storing a credential at all is the user's call.
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: provider.useDefaultProcessorPassword,
          onChanged: (val) => provider.setUseDefaultProcessorPassword(val),
          title: const Text('Autofill the processor password'),
          subtitle: const Text(
              'Fills in the password in the SFTP upload/download dialogs. '
              'It\'s kept in the Windows credential store, not in app_config.json, '
              'and turning this off deletes it.'),
        ),
        if (provider.useDefaultProcessorPassword) ...[
          const SizedBox(height: 8),
          _DefaultPasswordField(provider: provider),
        ],
          ],
        ),

        // [SETTINGS ROAMING]
        SettingsRoamingSection(
          roaming: provider.settingsRoaming,
          appName: 'Room Config Builder',
          applyChoice: provider.applySettingsRoamingChoice,
        ),

        SettingsSection(
          id: 'lists',
          title: 'Shared lists',
          summary: 'Delivery locations, default vendors, room and cost '
              'presets',
          icon: Icons.list_alt,
          children: [
        // Delivery Locations (delivery_locations.json) Path
        //
        // The docks kit is dropped at and the rooms gear is held in.
        // Worth pointing at the same share as the catalog, and for the same
        // reason: a loading dock is a fact about the estate, and one list of
        // names is what makes "everything at Central Stores" a question a job
        // can answer.
        Text('Delivery locations',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Text(
          'Set the places up once and you can file every delivery on every job '
          'against one of them in a click, instead of typing the same dock '
          'four different ways. You can still log a delivery somewhere '
          'that isn\'t on the list.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SettingsPathField(
                provider: provider,
                settingKey: 'deliveryLocationsFilePath',
                value: provider.deliveryLocationsFilePath,
                key: ValueKey(
                    'deliveryLocationsFilePath_${provider.deliveryLocationsFilePath}'),
                decoration: InputDecoration(
                  labelText:
                      'Delivery Locations File Path (delivery_locations.json)',
                  hintText:
                      'Blank = delivery_locations.json in the Root Folder / '
                      'next to the app',
                  helperText:
                      'Active list: ${provider.deliveryLocations.source.isEmpty ? 'none' : provider.deliveryLocations.source} - '
                      '${provider.deliveryLocations.count} place'
                      '${provider.deliveryLocations.count == 1 ? '' : 's'}. '
                      'Put it on a shared drive to give the whole shop one set '
                      'of names.',
                  helperMaxLines: 3,
                  border: const OutlineInputBorder(),
                  // RE-READING THE FILE IS A FIELD ACTION, so it lives on the
                  // field beside the button that picks the file, rather than
                  // as a second button on the end of the row. That is what
                  // keeps this row on the same grid as every other path row -
                  // see [_kSettingsActionWidth].
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.refresh),
                        tooltip: 'Re-read the file',
                        onPressed: () async {
                          // Pick up what a colleague has saved to the share
                          // since this copy read it.
                          await provider.loadDeliveryLocations();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text('Delivery locations reloaded: '
                                  '${provider.deliveryLocations.count} places'),
                            ));
                          }
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.file_open),
                        tooltip: 'Select JSON File',
                        onPressed: () async {
                          FilePickerResult? result =
                              await pickFilesCompat(
                            type: FileType.custom,
                            allowedExtensions: ['json'],
                          );
                          if (result != null) {
                            provider.updateSetting('deliveryLocationsFilePath',
                                result.files.single.path!);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            _settingsAction(
              context,
              ElevatedButton.icon(
                key: const ValueKey('edit_delivery_locations'),
                icon: const Icon(Icons.warehouse_outlined),
                label: const Text('Edit Locations'),
                onPressed: () => showDeliveryLocationsDialog(context),
              ),
            ),
          ],
        ),
        // Default Vendors (vendor_list.json) Path
        //
        // Who the shop asks to quote. Same reason to share it as the delivery
        // locations: the spelling of a company name and the rep behind it are
        // facts about the department, and one directory is what keeps three
        // jobs from comparing quotes from three different 'Extron's.
        const SizedBox(height: 20),
        Text('Default vendors', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Text(
          'Set the companies up once and every new job starts with them on '
          'its Quotes tab, so you aren\'t retyping the same directory for each '
          'building. A job can still add, rename or drop any vendor it likes.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SettingsPathField(
                provider: provider,
                settingKey: 'vendorListFilePath',
                value: provider.vendorListFilePath,
                key: ValueKey(
                    'vendorListFilePath_${provider.vendorListFilePath}'),
                decoration: InputDecoration(
                  labelText: 'Default Vendor List File Path (vendor_list.json)',
                  hintText:
                      'Blank = vendor_list.json in the Root Folder / next to '
                      'the app',
                  helperText:
                      'Active list: ${provider.vendorBook.source.isEmpty ? 'none' : provider.vendorBook.source} - '
                      '${provider.vendorBook.count} vendor'
                      '${provider.vendorBook.count == 1 ? '' : 's'}. '
                      'Put it on a shared drive to give the whole shop one '
                      'directory.',
                  helperMaxLines: 3,
                  border: const OutlineInputBorder(),
                  // Re-reading the file is a field action - see the delivery
                  // locations row above.
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.refresh),
                        tooltip: 'Re-read the file',
                        onPressed: () async {
                          // Pick up what a colleague has saved to the share
                          // since this copy read it.
                          await provider.loadVendorBook();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text('Default vendors reloaded: '
                                  '${provider.vendorBook.count} vendors'),
                            ));
                          }
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.file_open),
                        tooltip: 'Select JSON File',
                        onPressed: () async {
                          FilePickerResult? result =
                              await pickFilesCompat(
                            type: FileType.custom,
                            allowedExtensions: ['json'],
                          );
                          if (result != null) {
                            provider.updateSetting('vendorListFilePath',
                                result.files.single.path!);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            _settingsAction(
              context,
              ElevatedButton.icon(
                key: const ValueKey('edit_default_vendors'),
                icon: const Icon(Icons.store_outlined),
                label: const Text('Edit Vendors'),
                onPressed: () => showVendorBookDialog(context),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        // The room and cost presets on the share - see
        // preset_library_panel.dart.
        PresetLibraryPanel(
          key: ValueKey('presets_${provider.effectiveRootFolder}'),
          provider: provider,
        ),
          ],
        ),

        // EDITING TOGETHER - see collab/collab_controller.dart.
        SettingsSection(
          id: 'together',
          title: 'Working together',
          summary: 'Seeing who else has a file open, and Google Sheets',
          icon: Icons.groups_outlined,
          children: [
        SwitchListTile(
          key: const ValueKey('collab_enabled_switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Show who else is editing a shared file'),
          subtitle: Text(
            'While a room, project or the catalog is open, a small note in a '
            '".editing" folder beside it tells other copies of the app you '
            'have it open (as ${provider.collab.me.user}). Their names show up '
            'on the banner, and when one of them saves, you\'re offered their '
            'changes to merge. Save merges them too.',
          ),
          value: provider.collabEnabled,
          onChanged: provider.setCollabEnabled,
        ),
        const SizedBox(height: 12),
        // TEAM CHAT - shared with the CTS Dashboard and Instructor Contact.
        Text('Team chat and project threads',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          "Each project's chat is a thread in the team chat, named by the "
          'project and seen in every CTS app. Open the team chat (top '
          "right) and pick it under Projects, or press the open project's "
          'button at the top of the chat. A '
          "project's older chat (its <project>_chat folder) is copied in the "
          'first time the project opens.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        TeamFeaturesSwitch(onChanged: provider.startTeam),
        SwitchListTile(
          key: const ValueKey('team_chat_top_bar'),
          title: const Text('Team chat in the top bar'),
          subtitle: const Text(
              'A chat button beside the team count, top right, instead of '
              'the hover button at the bottom right.'),
          value: provider.teamChatInTopBar,
          onChanged: provider.setTeamChatInTopBar,
        ),
        const SizedBox(height: 20),

        // AGENT API - see lib/agent_api.
        const _AgentApiSettings(),
        const SizedBox(height: 20),

        // GOOGLE SHEETS - see google_sheets_export.dart.
        Text('Google Sheets', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          'Sign in with your Google account to upload workbooks to Google '
          'Sheets and to publish a project to its live Google Sheet and read '
          'changes back. It only touches Sheets this app made or that are '
          'shared with you.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        const _GoogleSignInRow(),
        SwitchListTile(
          key: const ValueKey('use_built_in_browser'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Open Google Sheets in the built-in browser'),
          subtitle: const Text(
            'A floating window inside the app you can drag, resize and fill '
            'the screen with. Off opens them in your default browser.',
          ),
          value: provider.useBuiltInBrowser,
          onChanged: provider.setUseBuiltInBrowser,
        ),
        const SizedBox(height: 4),
        ExpansionTile(
          key: const ValueKey('googleClient_advanced'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          title: Text(
            'Advanced: your own Google Cloud client',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          subtitle: Text(
            provider.googleClientId.trim().isNotEmpty
                ? 'In use instead of the built-in sign-in'
                : kBuiltInGoogleClientId.isNotEmpty
                    ? 'Not needed. Leave it blank to use the built-in sign-in'
                    : 'Needed, because this copy has no built-in sign-in',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          children: [
        Text(
          'A Google Cloud OAuth client of type "Desktop app", with the Google '
          'Drive and Google Sheets APIs enabled on its project. Blank uses '
          'the sign-in built into the app.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const ValueKey('googleClient_load'),
            icon: const Icon(Icons.file_open_outlined, size: 18),
            label: const Text('Load from Google\'s JSON file'),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              final picked = await pickFilesCompat(
                dialogTitle: 'The client_secret JSON downloaded from Google '
                    'Cloud',
                type: FileType.custom,
                allowedExtensions: const ['json'],
              );
              final file = picked?.files.singleOrNull?.path;
              if (file == null) return;
              final problem = await provider.loadGoogleClientFile(file);
              showTimedSnackBar(
                messenger,
                SnackBar(
                  duration: const Duration(seconds: 6),
                  content: Text(
                    problem.isEmpty ? 'Google client loaded.' : problem,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey('googleClientId_field_${provider.googleClientRevision}'),
          decoration: const InputDecoration(
            labelText: 'Google OAuth client ID',
            border: OutlineInputBorder(),
          ),
          initialValue: provider.googleClientId,
          onChanged: (val) => provider.updateSetting('googleClientId', val),
        ),
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey(
            'googleClientSecret_field_${provider.googleClientRevision}',
          ),
          decoration: const InputDecoration(
            labelText: 'Google OAuth client secret',
            helperText: 'Google issues one to desktop-app clients. It isn\'t a '
                'password, so it\'s stored with the other settings.',
            border: OutlineInputBorder(),
          ),
          initialValue: provider.googleClientSecret,
          onChanged: (val) => provider.updateSetting('googleClientSecret', val),
        ),
          ],
        ),
          ],
        ),
        const SizedBox(height: 30),
      ],
    );
  }

  /// The Root Folder: the base every blank path on this page falls back to.
  static Widget _rootFolderField(
    BuildContext context,
    AppStateProvider provider,
  ) => SettingsPathField(
    provider: provider,
    settingKey: 'rootFolderPath',
    value: provider.rootFolderPath,
    decoration: InputDecoration(
      labelText: 'Root Folder Path (default base for every blank path below)',
      hintText: provider.effectiveRootFolder,
      helperText: 'Blank = the app\'s own folder. Blank paths below default '
          'to files in this folder (config.json, processors.json, '
          'buildings.json, ui_schema.json, key_map.json, av_flow_rules.json, '
          'and the "devices" and "documentation" sub-folders).',
      helperMaxLines: 3,
      border: const OutlineInputBorder(),
      suffixIcon: IconButton(
        icon: const Icon(Icons.folder),
        tooltip: 'Select Directory',
        onPressed: () async {
          final selectedDirectory = await getDirectoryPathCompat();
          if (selectedDirectory != null) {
            provider.updateSetting('rootFolderPath', selectedDirectory);
          }
        },
      ),
    ),
  );
}

/// The saved processor password field on App Config.
///
/// Stateful only for the show/hide eye: the value itself lives in the provider.
/// Obscured by default so it isn't sitting readable on a settings tab that gets
/// screen-shared, with a reveal for checking a typo.
class _DefaultPasswordField extends StatefulWidget {
  final AppStateProvider provider;
  const _DefaultPasswordField({required this.provider});

  @override
  State<_DefaultPasswordField> createState() => _DefaultPasswordFieldState();
}

class _DefaultPasswordFieldState extends State<_DefaultPasswordField> {
  bool _visible = false;

  /// Set when the keystore refused the write, so a password that did NOT get
  /// saved never looks like it did.
  bool _saveFailed = false;

  Future<void> _save(String value) async {
    final ok = await widget.provider.setDefaultProcessorPassword(value);
    if (mounted && ok == _saveFailed) setState(() => _saveFailed = !ok);
  }

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      initialValue: widget.provider.defaultProcessorPassword,
      obscureText: !_visible,
      decoration: InputDecoration(
        labelText: 'Default Processor Password',
        helperText: _saveFailed
            ? 'Couldn\'t save to the Windows credential store, so the password '
                'only lasts for this session.'
            : 'Stored in the Windows credential store, encrypted for your user '
                'account. It\'s never written to app_config.json.',
        helperMaxLines: 2,
        helperStyle:
            _saveFailed ? TextStyle(color: Colors.red.shade400) : null,
        border: const OutlineInputBorder(),
        suffixIcon: IconButton(
          icon: Icon(_visible ? Icons.visibility_off : Icons.visibility),
          tooltip: _visible ? 'Hide' : 'Show',
          onPressed: () => setState(() => _visible = !_visible),
        ),
      ),
      onChanged: _save,
    );
  }
}

/// A dialog that handles both SFTP directions with the processor:
///  - Upload:   pushes the in-memory config to /config.json on the processor
///  - Download: pulls /config.json, backs it up, prompts for a new working file
/// The IP is pre-filled from the Active Deployment Target (App Config tab);
/// when no room is selected, the user is prompted for it as before.
class ProcessorSftpDialog extends StatefulWidget {
  final bool isUpload;
  const ProcessorSftpDialog({super.key, required this.isUpload});

  @override
  State<ProcessorSftpDialog> createState() => _ProcessorSftpDialogState();
}

class _ProcessorSftpDialogState extends State<ProcessorSftpDialog> {
  final TextEditingController _ipController = TextEditingController();
  final TextEditingController _passController = TextEditingController();
  
  String _statusText = '';
  bool _isBusy = false;
  String _targetRoomName = '';

  /// Room chosen in this dialog's searchable picker (pre-filled from the
  /// Active Deployment Target). Feeds the IP field and backup naming.
  Map<String, dynamic>? _selectedProcessor;

  /// Optional additional file to push alongside config.json (upload mode
  /// only). Stays blank unless the user picks one — e.g. Whereused.csv.
  String _extraFilePath = '';

  /// True while [_extraFilePath] is the dist build's WhereUsed sheet, filled
  /// in rather than picked, so a new target can replace it.
  bool _extraFromBuild = false;

  /// Pending auto-close of a successful upload. Held so [dispose] can cancel
  /// it — a timer that fires after the dialog is gone is what turned a late
  /// Cancel into a black window.
  Timer? _autoCloseTimer;

  @override
  void initState() {
    super.initState();
    // Pre-fill from the Active Deployment Target if one is selected
    final provider = context.read<AppStateProvider>();
    final ip = provider.selectedProcessorIp;
    if (ip.isNotEmpty) {
      _ipController.text = ip;
      _selectedProcessor = provider.selectedProcessor;
      _targetRoomName = provider.selectedProcessor?['roomName']?.toString() ?? '';
    }
    // Saved default password, when App Config has one and the toggle is on.
    _passController.text = provider.autofillProcessorPassword;
    if (widget.isUpload) _offerBuiltSheet(provider);
    _statusText = widget.isUpload
        ? 'Enter processor details to upload config.json'
        : 'Enter processor details to download config.json';
  }

  @override
  void dispose() {
    _autoCloseTimer?.cancel();
    _ipController.dispose();
    _passController.dispose();
    super.dispose();
  }

  /// Called as soon as the room search is touched (focus or a keystroke).
  ///
  /// The IP is cleared the moment the search is in play, so the field can never
  /// sit showing the previous room's address while a different one is being
  /// picked — that stale pairing is how a transfer ends up at the wrong
  /// processor. It's filled back in by [_applyTarget] when a room is actually
  /// selected. Typing an IP by hand still works: this only fires from the
  /// search box.
  void _clearTargetForSearch() {
    if (_ipController.text.isEmpty && _targetRoomName.isEmpty) return;
    setState(() {
      _ipController.clear();
      _targetRoomName = '';
      _selectedProcessor = null;
      _statusText = 'Pick a room to fill in its IP.';
    });
    context.read<AppStateProvider>().selectProcessor(null);
  }

  /// A room was picked: fill the IP in and make it the Active Deployment
  /// Target. The password is left as it stands — either the App Config default
  /// or whatever was typed — since it's the same admin credential room to room.
  void _applyTarget(Map<String, dynamic> proc) {
    setState(() {
      _selectedProcessor = proc;
      _ipController.text = ProcessorSearchField.ipOf(proc);
      _targetRoomName = proc['roomName']?.toString() ?? '';
      _statusText = 'Target set to $_targetRoomName.';
      if (widget.isUpload) _offerBuiltSheet(context.read<AppStateProvider>());
    });
    context.read<AppStateProvider>().selectProcessor(proc);
  }

  /// With no file picked, offers the WhereUsed sheet the room's dist build
  /// ships. A file picked by hand is never replaced.
  void _offerBuiltSheet(AppStateProvider provider) {
    if (_extraFilePath.isNotEmpty && !_extraFromBuild) return;
    final sheet = provider.uploadDefaultExtraFile(roomName: _targetRoomName);
    _extraFilePath = sheet ?? '';
    _extraFromBuild = sheet != null;
  }

  Future<void> _startTransfer() async {
    // Basic validation
    if (_ipController.text.isEmpty || _passController.text.isEmpty) {
      setState(() => _statusText = "Error: IP and Password are required.");
      return;
    }

    setState(() {
      _isBusy = true;
      _statusText = "Initializing...";
    });

    final provider = context.read<AppStateProvider>();
    
    bool success;
    if (widget.isUpload) {
      success = await provider.uploadConfigToProcessor(
        ipAddress: _ipController.text.trim(),
        password: _passController.text,
        onStatusUpdate: (status) => setState(() => _statusText = status),
        // Blank = upload only config.json (the default behavior)
        extraFilePath: _extraFilePath.isNotEmpty ? _extraFilePath : null,
        roomName: _targetRoomName,
      );
    } else {
      success = await provider.downloadConfigFromProcessor(
        ipAddress: _ipController.text.trim(),
        password: _passController.text,
        onStatusUpdate: (status) {
          if (mounted) setState(() => _statusText = status);
        },
      );
    }

    if (!mounted) return;
    setState(() => _isBusy = false);

    if (success) {
      if (widget.isUpload) {
        scheduleUploadAutoClose();
      } else {
        // Close immediately and signal success so the audit dialog can be shown
        Navigator.of(context).pop(true);
      }
    }
  }

  /// Leaves the upload's success message up for a moment, then closes.
  ///
  /// The delay races the Cancel button, which is live again now that _isBusy is
  /// false. Cancel pops this dialog, but the State stays mounted until the
  /// route finishes its exit animation — so a Cancel in the last fraction of
  /// the wait used to find `mounted` still true here and pop a SECOND time,
  /// taking the route UNDERNEATH the dialog with it. That left an empty
  /// navigator: the black window.
  ///
  /// Hence both guards: a timer [dispose] can cancel, and a check that the
  /// thing being popped is still this dialog.
  @visibleForTesting
  void scheduleUploadAutoClose() {
    final route = ModalRoute.of(context);
    _autoCloseTimer?.cancel();
    _autoCloseTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      if (route == null || !route.isCurrent) return; // already dismissed
      Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.isUpload
          ? 'Upload Config to Processor'
          : 'Download Config from Processor'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_targetRoomName.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12.0),
                child: Text(
                  'Active Deployment Target: $_targetRoomName',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),

            // --- SEARCHABLE ROOM PICKER ---
            // Same searchable building/room dropdown as App Config: rooms
            // from processors.json, full building names from buildings.json.
            // Selecting a room fills the IP below and becomes the Active
            // Deployment Target (drives backup naming on download). Typing
            // an IP manually still works exactly as before.
            ProcessorSearchField(
              label: 'Search Room / Building',
              helperText: 'Search by building name, code, room number, or IP.',
              initialProcessor: _selectedProcessor,
              enabled: !_isBusy,
              onInteracted: _clearTargetForSearch,
              onSelected: _applyTarget,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _ipController,
              decoration: const InputDecoration(
                labelText: 'Processor IP / Hostname',
                border: OutlineInputBorder(),
              ),
              enabled: !_isBusy,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _passController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Admin Password',
                border: OutlineInputBorder(),
              ),
              enabled: !_isBusy,
            ),

            // --- ADDITIONAL FILE (upload only, optional) ---
            // Leave blank to upload just config.json. Typically used to push
            // a Whereused.csv along with the config in one connection.
            if (widget.isUpload) ...[
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade600),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Additional File (optional)',
                        style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(height: 4),
                    Text(
                      _extraFilePath.isEmpty
                          ? 'None selected, so only config.json will be uploaded.'
                          : 'Will also upload: ${_extraFilePath.split(Platform.pathSeparator).last}'
                              '${_extraFromBuild ? ' (from the last build)' : ''}',
                      style: TextStyle(
                        fontSize: 12,
                        color: _extraFilePath.isEmpty ? Colors.grey : null,
                        fontStyle: _extraFilePath.isEmpty ? FontStyle.italic : null,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          icon: const Icon(Icons.attach_file, size: 18),
                          label: Text(_extraFilePath.isEmpty ? 'Add File' : 'Change File'),
                          onPressed: _isBusy
                              ? null
                              : () async {
                                  // Any file type: Whereused.csv is typical,
                                  // but module .py files etc. work too.
                                  final result = await pickFilesCompat();
                                  if (result != null && mounted) {
                                    setState(() {
                                      _extraFilePath =
                                          result.files.single.path ?? '';
                                      _extraFromBuild = false;
                                    });
                                  }
                                },
                        ),
                        if (_extraFilePath.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          TextButton.icon(
                            icon: const Icon(Icons.clear, size: 18),
                            label: const Text('Clear'),
                            onPressed: _isBusy
                                ? null
                                : () => setState(() {
                                      _extraFilePath = '';
                                      _extraFromBuild = false;
                                    }),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),
            
            // Status read-out container (contrast-safe in both themes)
            Builder(builder: (context) {
              final bool isDark = Theme.of(context).brightness == Brightness.dark;
              final Color boxColor = isDark ? Colors.black26 : const Color(0xFFF0F0F0);
              final TextStyle statusStyle = TextStyle(
                fontFamily: 'monospace',
                color: isDark ? Colors.white70 : Colors.black87,
              );
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: boxColor,
                  borderRadius: BorderRadius.circular(4),
                  border: isDark ? null : Border.all(color: Colors.grey.shade400),
                ),
                height: 80,
                alignment: Alignment.centerLeft,
                child: _isBusy && _statusText.contains("Connecting")
                    ? Row(
                        children: [
                          const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                          const SizedBox(width: 16),
                          Expanded(child: Text(_statusText, style: statusStyle)),
                        ],
                      )
                    : Text(_statusText, style: statusStyle),
              );
            }),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isBusy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          icon: Icon(widget.isUpload ? Icons.cloud_upload : Icons.cloud_download),
          label: Text(widget.isUpload ? 'Upload Config' : 'Download Config'),
          onPressed: _isBusy ? null : _startTransfer,
        ),
      ],
    );
  }
}

/// ============================================================================
///  FIRST-RUN SETUP DIALOG
/// ============================================================================
///  Shown ONCE on the very first launch (before any settings are saved),
///  asking where each external file is located. Finishing (or skipping)
///  persists 'initialSetupComplete', so the check is bypassed on every
///  later launch. Can be re-opened any time from the App Config tab.
///
///  Pick the Root Folder first: every file found inside it is detected
///  automatically (green check). Browse individually only for files that
///  live somewhere else. Every Browse choice is saved immediately.
/// ============================================================================
/// Whether a path exists, checked once in the background and remembered.
/// [changed] ticks when an answer lands.
class _PathPresence {
  static final ValueNotifier<int> changed = ValueNotifier(0);
  static final Map<String, bool> _known = {};

  static bool of(String p, {bool dir = false}) {
    if (p.isEmpty) return false;
    final known = _known[p];
    if (known != null) return known;
    _known[p] = false;
    (dir ? Directory(p).exists() : File(p).exists()).then((ok) {
      _known[p] = ok;
      changed.value++;
    }, onError: (_) {});
    return false;
  }
}

class FirstRunSetupDialog extends StatelessWidget {
  const FirstRunSetupDialog({super.key});

  /// Stands in for asking the network whether the file server is there.
  @visibleForTesting
  static bool? fileServerReachableForTest;

  Future<void> _finish(BuildContext context, AppStateProvider provider) async {
    await provider.completeFirstRunSetup();
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    // watch: rows refresh live as paths are picked (updateSetting notifies)
    final provider = context.watch<AppStateProvider>();

    // Checked in the background, once per path: this rebuilds on every
    // change, and ten checks on a share each time held the window.
    return ValueListenableBuilder<int>(
      valueListenable: _PathPresence.changed,
      builder: (context, _, _) => _buildDialog(
        context,
        provider,
        rootExists: _PathPresence.of(provider.effectiveRootFolder, dir: true),
        templateExists: _PathPresence.of(provider.effectiveTemplateFilePath),
        processorsExists:
            _PathPresence.of(provider.effectiveProcessorsFilePath),
        buildingsExists: _PathPresence.of(provider.effectiveBuildingsFilePath),
        schemaExists: _PathPresence.of(provider.effectiveUiSchemaPath),
        keyMapExists: _PathPresence.of(provider.effectiveKeyMapPath),
        flowRulesExists: _PathPresence.of(provider.effectiveFlowRulesPath),
        avDevicesExists: _PathPresence.of(provider.effectiveAvDevicesPath),
        modulesExists:
            _PathPresence.of(provider.effectiveModulesPath, dir: true),
        documentationExists:
            _PathPresence.of(provider.effectiveDocumentationPath, dir: true),
      ),
    );
  }

  Widget _buildDialog(
    BuildContext context,
    AppStateProvider provider, {
    required bool rootExists,
    required bool templateExists,
    required bool processorsExists,
    required bool buildingsExists,
    required bool schemaExists,
    required bool keyMapExists,
    required bool flowRulesExists,
    required bool avDevicesExists,
    required bool modulesExists,
    required bool documentationExists,
  }) {
    return AlertDialog(
      title: Row(
        children: const [
          Icon(Icons.tune),
          SizedBox(width: 10),
          Expanded(child: Text('First-Time Setup - Locate Your Files')),
        ],
      ),
      content: SizedBox(
        width: 696,
        child: SingleChildScrollView(
          // A lane of its own for the scroll bar, clear of the Browse buttons.
          padding: const EdgeInsets.only(right: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'The Root Folder starts as the shared Configurator_Files folder on '
                'the file server if it can be reached, or the app\'s own folder if not. '
                'Press Set to file server to use the shared files the whole team edits, '
                'or pick another Root '
                'Folder and the app finds every file inside it. Use '
                'Browse on any row where a file lives somewhere else. '
                'Green means it was found where shown, red means it wasn\'t (you can still '
                'finish and set it later in App Config). Your choices save right away, '
                'and you won\'t see this dialog again once you finish.',
              ),
              const SizedBox(height: 14),
              const _FileServerBox(),
              const SizedBox(height: 18),
              // --- PREFERRED ACCENT COLOR ---
              // Follows the ACTIVE theme style, so re-running setup while
              // Auris is selected offers the Auris swatches (which actually
              // apply) instead of the Classic ones. Saved instantly, and
              // changeable any time under App Config > Theme Style.
              const Text('Preferred accent color',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(height: 4),
              Text(
                provider.themeStyle == 'auris'
                    ? 'Pick the accent for the Auris theme. You can change it '
                        'later in App Config.'
                    : 'Pick the color the app theme is built around. You can '
                        'change it later in App Config.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              provider.themeStyle == 'auris'
                  ? const AccentColorPicker(
                      settingKey: 'aurisColor',
                      swatches: RoomConfigApp.aurisSwatches)
                  : const AccentColorPicker(
                      settingKey: 'classicColor',
                      swatches: RoomConfigApp.classicSwatches),
              const SizedBox(height: 18),
              // --- LIGHT OR DARK ---
              // [SETTINGS KIT]: the same question every CTS app asks on a
              // first start. Opens on the desktop's own setting.
              const Text('Theme',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(height: 4),
              Text(
                'Light or dark. You can change it later from your profile '
                'menu.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              ThemeModeChoice(
                value: provider.isDarkMode ? ThemeMode.dark : ThemeMode.light,
                onChanged: (m) {
                  if ((m == ThemeMode.dark) != provider.isDarkMode) {
                    provider.toggleTheme();
                  }
                },
              ),
              const Divider(height: 24),
              _pathRow(context, provider,
                  label: 'Root Folder (default base for everything below)',
                  value: provider.effectiveRootFolder,
                  exists: rootExists,
                  isDirectory: true,
                  settingKey: 'rootFolderPath'),
              const Divider(height: 18),
              _pathRow(context, provider,
                  label: 'Template config.json',
                  value: provider.effectiveTemplateFilePath,
                  exists: templateExists,
                  settingKey: 'templateFilePath'),
              _pathRow(context, provider,
                  label: 'processors.json (deployment targets - read on startup)',
                  value: provider.effectiveProcessorsFilePath,
                  exists: processorsExists,
                  settingKey: 'processorsFilePath'),
              _pathRow(context, provider,
                  label: 'buildings.json (building names & abbreviations)',
                  value: provider.effectiveBuildingsFilePath,
                  exists: buildingsExists,
                  settingKey: 'buildingsFilePath'),
              _pathRow(context, provider,
                  label: 'ui_schema.json (GUI field definitions - optional)',
                  value: provider.effectiveUiSchemaPath,
                  exists: schemaExists,
                  settingKey: 'uiSchemaPath'),
              _pathRow(context, provider,
                  label: 'key_map.json (legacy key translation - optional)',
                  value: provider.effectiveKeyMapPath,
                  exists: keyMapExists,
                  settingKey: 'keyMapPath'),
              _pathRow(context, provider,
                  label: 'av_devices.json (device catalog & price list - put '
                      'it on a share to keep one between you)',
                  value: provider.effectiveAvDevicesPath,
                  exists: avDevicesExists,
                  settingKey: 'avDevicesFilePath'),
              _pathRow(context, provider,
                  label: 'av_flow_rules.json (how a room draws itself - '
                      'optional)',
                  value: provider.effectiveFlowRulesPath,
                  exists: flowRulesExists,
                  settingKey: 'flowRulesFilePath'),
              _pathRow(context, provider,
                  label: 'Python modules folder (default: "devices" sub-folder)',
                  value: provider.effectiveModulesPath,
                  exists: modulesExists,
                  isDirectory: true,
                  settingKey: 'modulesPath'),
              _pathRow(context, provider,
                  label: 'Documentation folder (PDF manuals - default: "documentation" sub-folder)',
                  value: provider.effectiveDocumentationPath,
                  exists: documentationExists,
                  isDirectory: true,
                  settingKey: 'documentationPath'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          // Skipping also completes setup, so the app never nags again;
          // everything runs on the defaults shown above.
          onPressed: () => _finish(context, provider),
          child: const Text('Skip - use the defaults shown'),
        ),
        ElevatedButton.icon(
          icon: const Icon(Icons.check),
          label: const Text('Finish Setup'),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.green.shade800,
            foregroundColor: Colors.white,
          ),
          onPressed: () => _finish(context, provider),
        ),
      ],
    );
  }

  /// One row: found/missing icon, label, resolved path, Browse button.
  Widget _pathRow(BuildContext context, AppStateProvider provider,
      {required String label,
      required String value,
      required bool exists,
      bool isDirectory = false,
      required String settingKey}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            exists ? Icons.check_circle : Icons.error_outline,
            color: exists ? statusGreen(context) : errorTextOn(Theme.of(context).colorScheme, Theme.of(context).colorScheme.surface),
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13)),
                Text(
                  value,
                  style: Theme.of(context).textTheme.bodySmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton.icon(
            icon: Icon(isDirectory ? Icons.folder_open : Icons.file_open,
                size: 18),
            label: const Text('Browse'),
            onPressed: () async {
              if (isDirectory) {
                String? dir = await getDirectoryPathCompat();
                if (dir != null) {
                  // Persisted immediately; updateSetting also reloads
                  // whatever depends on this path.
                  provider.updateSetting(settingKey, dir);
                }
              } else {
                FilePickerResult? result = await pickFilesCompat(
                  type: FileType.custom,
                  allowedExtensions: ['json'],
                );
                if (result != null) {
                  provider.updateSetting(
                      settingKey, result.files.single.path!);
                }
              }
            },
          ),
        ],
      ),
    );
  }
}

/// The file server, offered at the top of First-Time Setup: its path, and a
/// button that points every setting at it.
class _FileServerBox extends StatefulWidget {
  const _FileServerBox();

  @override
  State<_FileServerBox> createState() => _FileServerBoxState();
}

class _FileServerBoxState extends State<_FileServerBox> {
  bool _busy = false;

  /// Whether the server answered: null while asking, which on a computer off
  /// the network can take a few seconds - so it is asked in the background.
  bool? _reachable;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    var there = false;
    final forTest = FirstRunSetupDialog.fileServerReachableForTest;
    if (forTest != null) {
      setState(() => _reachable = forTest);
      return;
    }
    try {
      there = await Directory(sharePath(AppStateProvider.kSharedRootFolder))
          .exists()
          .timeout(const Duration(seconds: 8), onTimeout: () => false);
    } catch (_) {}
    if (mounted) setState(() => _reachable = there);
  }

  Future<void> _use(AppStateProvider provider) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final reachable =
        await Directory(sharePath(AppStateProvider.kSharedRootFolder)).exists();
    await provider.useSharedFolderForAll();
    if (!mounted) return;
    setState(() => _busy = false);
    if (!reachable) {
      showTimedSnackBar(
        messenger,
        const SnackBar(
          content: Text(
            'Set to the file server, but it can\'t be reached right now. '
            'Check your network connection.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final scheme = Theme.of(context).colorScheme;
    // As this device reaches the share: /Volumes/ATEC/... on a Mac.
    final onServer = path.equals(
      provider.effectiveRootFolder,
      sharePath(AppStateProvider.kSharedRootFolder),
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      // A PHONE puts the button under the words: beside them, the path
      // wrapped a few letters a line in a strip down the left.
      child: LayoutBuilder(
        builder: (context, box) {
          final info = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'File server',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
                SelectableText(
                  AppStateProvider.kSharedRootFolder,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
                Text(
                  key: const ValueKey('first_run_file_server_status'),
                  onServer
                      ? 'The app is reading everything from here.'
                      : _reachable == null
                      ? 'Checking whether this computer can reach it...'
                      : _reachable!
                      ? 'Reachable. The app works from its own folder until '
                            'you set this.'
                      : 'Not reachable from this computer. The app works '
                            'from its own folder for now. Set this once you\'re on '
                            'the network.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ],
            );
          final action = onServer
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.check_circle, color: statusGreen(context)),
                    const SizedBox(width: 6),
                    const Text('In use'),
                  ],
                )
              : FilledButton.icon(
                  key: const ValueKey('first_run_use_file_server'),
                  // Only once the server has answered: a root on a share
                  // nobody can reach is an app with nothing to read.
                  onPressed: _busy || _reachable != true
                      ? null
                      : () => _use(provider),
                  icon: const Icon(Icons.folder_shared, size: 18),
                  label: const Text('Set to file server'),
                );
          final icon = Icon(
            Icons.dns_outlined,
            color: scheme.onSecondaryContainer,
          );
          if (box.maxWidth < 480) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    icon,
                    const SizedBox(width: 12),
                    Expanded(child: info),
                  ],
                ),
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerRight, child: action),
              ],
            );
          }
          return Row(
            children: [
              icon,
              const SizedBox(width: 12),
              Expanded(child: info),
              const SizedBox(width: 12),
              action,
            ],
          );
        },
      ),
    );
  }
}

/// What App Config's log viewer shows: the session logs, and the native
/// crash log, which stays in the default folder whatever Settings names.
LogViewerConfig configuratorLogViewerConfig() => LogViewerConfig(
  appName: 'Room Config Builder',
  version: kAppVersion,
  sources: [
    LogSource.folder(
      AppLogger.logFolder,
      label: 'Log',
      include: (name) => name.toLowerCase().endsWith('.txt'),
    ),
    if (!path.equals(AppLogger.logFolder, AppLogger.defaultLogFolder))
      LogSource.folder(
        AppLogger.defaultLogFolder,
        label: 'Crash',
        include: (name) =>
            name.toLowerCase() == 'deployment_app_error_log.txt',
      ),
  ],
  chooseSavePath: (name) => saveFileCompat(
    dialogTitle: 'Export logs',
    fileName: name,
    initialDirectory: desktopFolder(),
    type: FileType.custom,
    allowedExtensions: ['txt'],
  ),
);

/// THE FILE MENU - the hamburger in the top-left corner.
///
/// Everything that starts, opens or moves a document: New and Open for each
/// of the three (room, project, campus), the recent files in a menu that
/// opens to the side, and the two transfers to and from a processor.
class _FileMenu extends StatelessWidget {
  final VoidCallback onNewRoom;
  final VoidCallback onNewProject;
  final VoidCallback onNewCampus;
  final void Function(String dialogTitle) onOpen;
  final Future<void> Function(String file) onOpenPath;
  final VoidCallback onDownload;
  final VoidCallback onUpload;

  const _FileMenu({
    required this.onNewRoom,
    required this.onNewProject,
    required this.onNewCampus,
    required this.onOpen,
    required this.onOpenPath,
    required this.onDownload,
    required this.onUpload,
  });

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final recents = provider.recentFiles;
    final target =
        provider.selectedProcessor?['roomName']?.toString().trim() ?? '';

    Widget item(String key, IconData icon, String label, VoidCallback onTap) =>
        MenuItemButton(
          key: ValueKey(key),
          leadingIcon: Icon(icon, size: 20),
          onPressed: onTap,
          child: _MenuLabel(label),
        );

    final recentItems = <Widget>[];
    for (final kind in RecentKind.values) {
      final list = recents[kind];
      if (list.isEmpty) continue;
      recentItems.add(Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
        child: Text(
          kind.heading.toUpperCase(),
          style: Theme.of(context).textTheme.labelSmall,
        ),
      ));
      for (final entry in list) {
        recentItems.add(MenuItemButton(
          leadingIcon: Icon(recentKindIcon(kind), size: 20),
          onPressed: () => openRecentFile(context, kind, entry, onOpenPath),
          // The name, and under it the whole folder - two rooms called
          // "Conference Room" on two jobs are told apart by where they live.
          // Held to the screen: on a phone the full folder ran the menu
          // off the right edge. The end of a long path is cut, not the menu.
          child: MediaQuery.sizeOf(context).width < 600
              ? ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width - 120,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(entry.label,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(
                        path.dirname(entry.file),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _MenuLabel(entry.label),
                    _MenuLabel(
                      path.dirname(entry.file),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
        ));
      }
    }
    if (recentItems.isNotEmpty) {
      recentItems
        ..add(const Divider(height: 8))
        ..add(MenuItemButton(
          key: const ValueKey('file_recent_clear'),
          leadingIcon: const Icon(Icons.playlist_remove, size: 20),
          onPressed: provider.clearRecentFiles,
          child: const _MenuLabel('Clear the list'),
        ));
    }

    return MenuAnchor(
      builder: (context, controller, _) => IconButton(
        key: const ValueKey('file_menu'),
        style: titleBarButtonStyle(context),
        icon: _MenuToggleIcon(open: controller.isOpen),
        tooltip: 'File - new, open, recent files, processor transfers',
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
      ),
      menuChildren: [
        SubmenuButton(
          key: const ValueKey('file_new'),
          leadingIcon: const Icon(Icons.add_circle_outline, size: 20),
          menuChildren: [
            item('file_new_room', Icons.note_add, 'New Room', onNewRoom),
            item('file_new_project', Icons.create_new_folder, 'New Project',
                onNewProject),
            item('file_new_campus', Icons.location_city, 'New Campus',
                onNewCampus),
          ],
          child: const _MenuLabel('New'),
        ),
        SubmenuButton(
          key: const ValueKey('file_open'),
          leadingIcon: const Icon(Icons.folder_open, size: 20),
          menuChildren: [
            item('file_open_room', Icons.meeting_room_outlined, 'Open Room...',
                () => onOpen('Open a room config')),
            item('file_open_project', Icons.account_tree_outlined,
                'Open Project...', () => onOpen('Open a project')),
            item('file_open_campus', Icons.location_city, 'Open Campus...',
                () => onOpen('Open a campus')),
            item('file_restore_project', Icons.settings_backup_restore,
                'Restore Project from Workbook...',
                () => restoreProjectFromWorkbookFile(context, provider)),
          ],
          child: const _MenuLabel('Open'),
        ),
        SubmenuButton(
          key: const ValueKey('file_recent'),
          leadingIcon: const Icon(Icons.schedule, size: 20),
          menuChildren: recentItems.isEmpty
              ? [
                  const MenuItemButton(
                    onPressed: null,
                    child: _MenuLabel('Nothing opened or saved yet'),
                  ),
                ]
              : recentItems,
          child: const _MenuLabel('Open Recent'),
        ),
        const Divider(height: 8),
        // The whole room as a room type - see room_preset_save_dialog.dart.
        MenuItemButton(
          key: const ValueKey('file_save_room_preset'),
          leadingIcon: const Icon(Icons.bookmark_add_outlined, size: 20),
          onPressed: provider.roomConfig.isEmpty
              ? null
              : () => showSaveRoomPresetDialog(context, provider),
          child: const _MenuLabel('Save Room as Preset...'),
        ),
        const Divider(height: 8),
        item('file_download', Icons.cloud_download, 'Download Config',
            onDownload),
        item('file_upload', Icons.cloud_upload, 'Upload Config', onUpload),
        // Which room those two talk to, named on the line when one is set.
        item(
          'file_deployment_target',
          Icons.router_outlined,
          target.isEmpty ? 'Deployment Target...' : 'Deployment Target: $target',
          () => showDeploymentTargetDialog(context),
        ),
        // The template's local_build.py, rooms built into a folder to send.
        item('file_build_deployment', Icons.build_outlined,
            'Build for Deployment...', () => showDeployBuildDialog(context)),
        const Divider(height: 8),
        item('file_use_shared_folder', Icons.folder_shared,
            'Use Shared Folder for All Settings',
            () => _useSharedFolder(context, provider)),
      ],
    );
  }
}

/// The Active Deployment Target: which room the next upload or download
/// talks to. Opened from the File menu.
Future<void> showDeploymentTargetDialog(BuildContext context) =>
    showDialog<void>(
      context: context,
      builder: (_) => const _DeploymentTargetDialog(),
    );

class _DeploymentTargetDialog extends StatelessWidget {
  const _DeploymentTargetDialog();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    return AlertDialog(
      key: const ValueKey('deployment_target_dialog'),
      title: const DialogTitle(Text('Deployment target')),
      content: SizedBox(
        width: 640,
        // The X that clears the target sits inside the field, so it cannot be
        // taken for the window's close button.
        child: ProcessorSearchField(
          label: 'Select Room Deployment',
          helperText:
              'Search by building name, code, room number or IP. '
              'Rooms come from processors.json, names from buildings.json. '
              'The X in the field clears the target.',
          initialProcessor: provider.selectedProcessor,
          onSelected: (proc) => provider.selectProcessor(proc),
          onCleared: () => provider.selectProcessor(null),
          clearTooltip: 'Clear the deployment target',
        ),
      ),
    );
  }
}

/// Asks, then points every file and folder setting at the shared folder.
Future<void> _useSharedFolder(
  BuildContext context,
  AppStateProvider provider,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Use the shared folder for all settings?'),
      content: const Text(
        'The Root Folder is set to\n\n'
        '${AppStateProvider.kSharedRootFolder}\n\n'
        'and every file and folder chosen elsewhere in Settings (modules, '
        'catalog, processors, buildings, template, rules, vendors, delivery '
        'locations, manuals, spec sheets, class schedule) is cleared so it\'s '
        'read from there. Labor rates and base costs reload from it too. '
        'The log folder stays as it is.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('use_shared_folder_confirm'),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Use shared folder'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final reachable = await Directory(sharePath(AppStateProvider.kSharedRootFolder)).exists();
  await provider.useSharedFolderForAll();
  showTimedSnackBar(
    messenger,
    SnackBar(
      content: Text(reachable
          ? 'All settings now use the shared folder.'
          : 'All settings now use the shared folder, but it can\'t be '
              'reached right now. Check your network connection.'),
    ),
  );
}

/// [TITLE BAR STYLE 0.5.288]: screenshots taken (each gives the camera a
/// shutter), and whether the annotation editor is open (the camera shows it).
final ValueNotifier<int> screenshotShots = ValueNotifier(0);
final ValueNotifier<bool> screenshotOpen = ValueNotifier(false);

/// The File menu's hamburger, turning into a close mark while the menu is open.
class _MenuToggleIcon extends StatefulWidget {
  final bool open;
  const _MenuToggleIcon({required this.open});

  @override
  State<_MenuToggleIcon> createState() => _MenuToggleIconState();
}

class _MenuToggleIconState extends State<_MenuToggleIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
    value: widget.open ? 1 : 0,
  );

  @override
  void didUpdateWidget(_MenuToggleIcon old) {
    super.didUpdateWidget(old);
    if (widget.open != old.open) {
      widget.open ? _turn.forward() : _turn.reverse();
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  // [TITLE BAR STYLE 0.5.288]: the Dashboard's hamburger, its bottom line
  // shorter, folding into an X.
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _turn,
        builder: (context, _) => ThinMenuIcon(progress: _turn.value),
      );
}

/// One line of the File menu, shown in full.
///
/// A menu is exactly as wide as its widest line, measured once - and with the
/// Windows fonts that measurement can come out a fraction of a pixel short of
/// what the line then needs. A label allowed to wrap then drops its last word
/// onto a second line the item has no room for, and "Open Project..." reads
/// as "Open". So the label never wraps, and carries a little room of its own.
class _MenuLabel extends StatelessWidget {
  final String text;
  final TextStyle? style;

  const _MenuLabel(this.text, {this.style});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 12),
        child: Text(
          text,
          style: style,
          softWrap: false,
          maxLines: 1,
          overflow: TextOverflow.visible,
        ),
      );
}

/// SETTINGS AS A WINDOW OVER THE WHOLE APP. It fills everything under the
/// title bar, with its own title strip and close button; Esc and the X close
/// it and put you back on the page you came from.
class _SettingsWindow extends StatelessWidget {
  final Widget child;

  const _SettingsWindow({required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.read<AppStateProvider>();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): provider.closeSettings,
      },
      child: Focus(
        autofocus: true,
        child: Material(
          key: const ValueKey('settings_window'),
          color: theme.colorScheme.surface,
          child: Column(
            children: [
              Container(
                color: theme.colorScheme.surfaceContainerHigh,
                padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                child: Row(
                  children: [
                    const Icon(Icons.settings, size: 20),
                    const SizedBox(width: 8),
                    Text('Settings', style: theme.textTheme.titleMedium),
                    const Spacer(),
                    IconButton(
                      key: const ValueKey('settings_close'),
                      icon: const Icon(Icons.close),
                      tooltip: 'Close Settings (Esc)',
                      onPressed: provider.closeSettings,
                    ),
                  ],
                ),
              ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

/// SCREENSHOT, on the top bar - a menu, because there are two pictures
/// somebody means: the screen as it is, and on the Cost tab the whole
/// estimate rendered as a dated quote.
class _ScreenshotButton extends StatelessWidget {
  final bool onCost;

  /// The whole window: the bars, the rail and the page.
  final VoidCallback onScreen;

  /// The page alone, under the bars.
  final VoidCallback onPage;

  const _ScreenshotButton({
    required this.onCost,
    required this.onScreen,
    required this.onPage,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([screenshotShots, screenshotOpen]),
      builder: (context, _) => PopupMenuButton<String>(
      key: const ValueKey('screenshot_menu'),
      style: quietTopBarActiveStyle(context, screenshotOpen.value),
      tooltip: onCost
          ? 'Screenshot - the screen, or the estimate as a picture'
          : 'Screenshot & annotate',
      position: PopupMenuPosition.under,
      icon: ShutterSymbol(Symbols.photo_camera_rounded,
          shots: screenshotShots.value, active: screenshotOpen.value),
      onSelected: (v) {
        switch (v) {
          case 'screen':
            onScreen();
          case 'page':
            onPage();
          case 'estimate_light':
            CostEstimateActions.current?.screenshot(Brightness.light);
          case 'estimate_dark':
            CostEstimateActions.current?.screenshot(Brightness.dark);
        }
      },
      itemBuilder: (ctx) => [
        const PopupMenuItem(
          key: ValueKey('screenshot_screen'),
          value: 'screen',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.photo_camera),
            title: Text('Screenshot & annotate'),
            subtitle: Text('The whole screen, bars and all'),
          ),
        ),
        const PopupMenuItem(
          key: ValueKey('screenshot_page'),
          value: 'page',
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.crop),
            title: Text('Just the page'),
            subtitle: Text('Without the bars and the tabs'),
          ),
        ),
        if (onCost && CostEstimateActions.current != null) ...const [
          PopupMenuDivider(),
          PopupMenuItem(
            key: ValueKey('screenshot_estimate_light'),
            value: 'estimate_light',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.light_mode),
              title: Text('Estimate as a picture - light'),
              subtitle: Text('The whole quote, dated, controls hidden'),
            ),
          ),
          PopupMenuItem(
            key: ValueKey('screenshot_estimate_dark'),
            value: 'estimate_dark',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.dark_mode),
              title: Text('Estimate as a picture - dark'),
              subtitle: Text('For a dark slide deck'),
            ),
          ),
        ],
      ],
    ),
    );
  }
}

/// EXPORT, on the document row beside Convert.
///
/// It lists what is actually open: the room's workbook when a room is, the
/// job's when a job is, the campus when the job has one - each once - then
/// Google Sheets and the online copy for the same documents, and the page's
/// own tables (on the Cost tab, the estimate as PDF, Excel, text or
/// clipboard).
class _ExportButton extends StatelessWidget {
  final int selectedIndex;
  final bool hasConfig;

  const _ExportButton({required this.selectedIndex, required this.hasConfig});

  @override
  Widget build(BuildContext context) {
    final (provider, hasProject, hasCampus) = context.select(
      (AppStateProvider p) => (
        p,
        p.hasOpenProject,
        p.hasOpenProject && p.projectCampusFile.isNotEmpty,
      ),
    );
    final tab = (selectedIndex >= 0 && selectedIndex < AppTab.values.length)
        ? AppTab.values[selectedIndex]
        : AppTab.wizard;
    if (tab == AppTab.appConfig) return const SizedBox.shrink();

    final hasRoom = hasConfig;
    // The Cost tab's own exports (PDF, Excel, text, clipboard) come from the
    // page, which registers them as it mounts - a moment AFTER this button is
    // built. So the menu is only decided when it is opened (see buildItems),
    // and here "on the Cost tab" is enough.
    final onCost = tab == AppTab.cost && hasConfig;
    final tabExports = !onCost &&
        _MainDashboardState._tabExports(selectedIndex) &&
        (hasConfig || _MainDashboardState._tabWorksWithoutConfig(selectedIndex));
    final tabLabel = _MainDashboardState._tabExportLabel(selectedIndex);

    PopupMenuItem<String> item(
      String value,
      IconData icon,
      String title,
      String subtitle,
    ) =>
        PopupMenuItem<String>(
          key: ValueKey('export_item_$value'),
          value: value,
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Icon(icon),
            title: Text(title),
            subtitle: Text(subtitle),
          ),
        );

    List<PopupMenuEntry<String>> buildItems() {
      final estimate = onCost && CostEstimateActions.current != null;
      final items = <PopupMenuEntry<String>>[
        if (hasRoom)
          item('room_workbook', Icons.meeting_room_outlined,
              'Export the room', 'Every tab of this room, one .xlsx'),
        if (hasProject)
          item('project_workbook', Icons.domain, 'Export the project',
              'The whole job, one .xlsx'),
        if (hasCampus)
          item('campus', Icons.location_city, 'Export the campus',
              'Opens the campus refresh plan to export it'),
        if (hasRoom || hasProject) ...[
          const PopupMenuDivider(),
          if (hasRoom)
            item('sheets_room', Icons.table_chart_outlined,
                'Room to Google Sheets', _sheetsHint(provider)),
          if (hasProject)
            item('sheets_project', Icons.table_chart_outlined,
                'Project to Google Sheets', _sheetsHint(provider)),
          if (hasRoom)
            item('publish_room', Icons.cloud_sync_outlined,
                'Publish the room online',
                'Into the synced folder other people read from'),
          if (hasProject)
            item('publish_project', Icons.cloud_sync_outlined,
                'Publish the project online',
                'To the synced folder, a live Google Sheet, or both'),
        ],
        if (estimate) ...[
          const PopupMenuDivider(),
          item('cost_preview', Icons.visibility_outlined,
              'Preview the cost estimate', 'The PDF full screen, then save'),
          item('cost_pdf', Icons.picture_as_pdf_outlined,
              'Cost estimate as PDF', 'The quote, ready to send'),
          item('cost_xlsx', Icons.grid_on, 'Cost estimate as Excel (.xlsx)',
              'Every line, to sum and sort'),
          item('cost_txt', Icons.description_outlined,
              'Cost estimate as plain text (.txt)', 'For a ticket or a note'),
          item('cost_copy', Icons.content_copy,
              'Copy the cost estimate to the clipboard', 'To paste in an email'),
        ],
        if (tabExports) ...[
          const PopupMenuDivider(),
          item('tab_pdf', Icons.picture_as_pdf_outlined,
              '$tabLabel as PDF', 'Previewed full screen, then save'),
          item('tab_xlsx', Icons.grid_on, '$tabLabel as a spreadsheet (.xlsx)',
              'This tab\'s tables'),
          item('tab_txt', Icons.description_outlined,
              '$tabLabel as plain text (.txt)', 'This tab\'s tables'),
          item('tab_copy', Icons.content_copy,
              'Copy ${tabLabel.toLowerCase()} to the clipboard',
              'This tab\'s tables'),
        ],
      ];
      // Drop a leading divider when nothing sits above it.
      while (items.isNotEmpty && items.first is PopupMenuDivider) {
        items.removeAt(0);
      }
      return items;
    }

    if (!hasRoom && !hasProject && !onCost && !tabExports) {
      return const SizedBox.shrink();
    }

    return PopupMenuButton<String>(
      key: const ValueKey('export_menu'),
      tooltip: 'Export',
      position: PopupMenuPosition.under,
      icon: const Icon(Icons.ios_share),
      onSelected: (v) async {
        switch (v) {
          case 'room_workbook':
            await exportRoomWorkbook(context, provider);
          case 'project_workbook':
            await exportProjectWorkbook(context, provider);
          case 'campus':
            await showCampusLifecycle(context);
          case 'sheets_room':
            await exportWorkbookToGoogleSheets(context, provider,
                scope: WorkbookScope.room);
          case 'sheets_project':
            await exportWorkbookToGoogleSheets(context, provider,
                scope: WorkbookScope.project);
          case 'publish_room':
            await publishRoomCopy(context, provider);
          case 'publish_project':
            await showOnlineCopyDialog(context, provider);
          case 'tab_pdf':
          case 'tab_xlsx':
          case 'tab_txt':
          case 'tab_copy':
            await exportTabReport(context, provider, tab, v.substring(4));
          case 'cost_preview':
          case 'cost_pdf':
          case 'cost_xlsx':
          case 'cost_txt':
          case 'cost_copy':
            await CostEstimateActions.current?.export(context, v.substring(5));
        }
      },
      itemBuilder: (ctx) => buildItems(),
    );
  }

  static String _sheetsHint(AppStateProvider provider) =>
      !provider.hasGoogleClient
          ? 'Saves the .xlsx and opens Google Sheets to import it'
          : 'Straight into your Google Drive, as a Sheet';
}

/// App Config's agent API switch, port and status - see lib/agent_api.
class _AgentApiSettings extends StatefulWidget {
  const _AgentApiSettings();

  @override
  State<_AgentApiSettings> createState() => _AgentApiSettingsState();
}

class _AgentApiSettingsState extends State<_AgentApiSettings> {
  late final TextEditingController _port;

  @override
  void initState() {
    super.initState();
    _port = TextEditingController(
        text: '${context.read<AppStateProvider>().agentApiPort}');
  }

  @override
  void dispose() {
    _port.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final server = AgentApiServer.instance;
    final small = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Agent API', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          'Lets an AI agent or script on this PC read and fill in the open '
          'room, its estimate and the project, as if you\'d typed it here. Only this '
          'PC can connect, and only with the key in agent_api.json in the '
          'settings folder. Guide: documentation/AGENT_API.md.',
          style: small,
        ),
        SwitchListTile(
          key: const ValueKey('agent_api_enabled'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Allow agents to use this app'),
          subtitle: Text(provider.agentApiError.isNotEmpty
              ? provider.agentApiError
              : server.running
                  ? 'Listening on ${server.url}'
                  : 'Off'),
          value: provider.agentApiEnabled,
          onChanged: (v) => provider.setAgentApiEnabled(v),
        ),
        Row(
          children: [
            SizedBox(
              width: 120,
              child: TextField(
                key: const ValueKey('agent_api_port'),
                controller: _port,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: 'Port',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (v) {
                  final n = int.tryParse(v);
                  if (n != null) provider.setAgentApiPort(n);
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ValueListenableBuilder<AgentApiActivity?>(
                valueListenable: server.lastCall,
                builder: (context, last, _) => Text(
                  last == null
                      ? 'No calls yet.'
                      : 'Last call: ${last.command} at '
                          '${TimeOfDay.fromDateTime(last.at).format(context)}'
                          '${last.ok ? '' : ' - refused: ${last.error}'}',
                  style: small,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Tells the person, at most every few seconds, that an agent changed
/// something - the change itself is already on screen.
void _showAgentWrite(AgentApiActivity activity) {
  final now = DateTime.now();
  if (now.difference(_lastAgentSnack) < const Duration(seconds: 8)) return;
  _lastAgentSnack = now;
  final context = RoomConfigApp.navigatorKey.currentContext;
  if (context == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  showTimedSnackBar(
    messenger,
    SnackBar(
      key: const ValueKey('agent_api_write_snack'),
      duration: const Duration(seconds: 4),
      content: Text('An agent is editing through the agent API '
          '(${activity.command}). Undo takes its changes back.'),
    ),
  );
}

DateTime _lastAgentSnack = DateTime.fromMillisecondsSinceEpoch(0);

/// Whether this copy is signed in to Google, and the button to change that.
class _GoogleSignInRow extends StatefulWidget {
  const _GoogleSignInRow();

  @override
  State<_GoogleSignInRow> createState() => _GoogleSignInRowState();
}

class _GoogleSignInRowState extends State<_GoogleSignInRow> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Fresh each time: an upload or publish may have signed in since.
    context.read<AppStateProvider>().refreshGoogleSignedIn();
  }

  Future<void> _signIn(AppStateProvider provider) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final problem = await provider.signInToGoogle();
    if (!mounted) return;
    setState(() => _busy = false);
    showTimedSnackBar(
      messenger,
      SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(problem.isEmpty ? 'Signed in to Google.' : problem),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final signedIn = provider.googleSignedIn ?? false;
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(
          signedIn ? Icons.check_circle : Icons.account_circle_outlined,
          size: 20,
          color: signedIn ? statusGreen(context) : theme.disabledColor,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            !provider.hasGoogleClient
                ? 'Google sign-in isn\'t available in this copy. See '
                    'Advanced below.'
                : signedIn
                    ? 'Signed in to Google.'
                    : _busy
                        ? 'Finish signing in in your browser...'
                        : 'Not signed in.',
            style: theme.textTheme.bodyMedium,
          ),
        ),
        if (signedIn)
          TextButton(
            key: const ValueKey('google_sign_out'),
            onPressed: _busy ? null : provider.signOutOfGoogle,
            child: const Text('Sign out'),
          ),
        const SizedBox(width: 8),
        FilledButton.icon(
          key: const ValueKey('google_sign_in'),
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.login, size: 18),
          label: Text(signedIn ? 'Switch account' : 'Sign in with Google'),
          onPressed:
              _busy || !provider.hasGoogleClient ? null : () => _signIn(provider),
        ),
      ],
    );
  }
}



/// iPad and iPhone: [ProfileButton] with the top bar's lesser buttons in
/// its menu - Team (its online count on the avatar), Search every chat and
/// project, Find on this page (Ctrl+F on the desktop), Notes (Ctrl+N),
/// History and Revert to the saved backup - so the bar fits Undo and Redo
/// whole and its buttons can be finger-sized. The desktop keeps a button
/// each.
class _MobileProfileButton extends StatelessWidget {
  final VoidCallback onTeam;
  final VoidCallback onSearch;
  final VoidCallback onFind;
  final VoidCallback onNotes;
  final VoidCallback onHistory;

  /// Null when nothing has been saved over a file yet.
  final VoidCallback? onRevert;
  const _MobileProfileButton({
    required this.onTeam,
    required this.onSearch,
    required this.onFind,
    required this.onNotes,
    required this.onHistory,
    required this.onRevert,
  });

  @override
  Widget build(BuildContext context) {
    final presence = Team.presence;
    final teamOn = presence != null && presence.active;
    return ListenableBuilder(
      listenable: presence ?? const _NoChanges(),
      builder: (context, _) {
        final online = teamOn ? teamPeople(presence.others).length : 0;
        return ProfileButton(
          badge: online,
          extras: [
            if (teamOn)
              ProfileMenuExtra(
                'team_button',
                Icons.groups_outlined,
                online == 0
                    ? 'Team - nobody else online'
                    : 'Team - $online online',
                onTeam,
              ),
            ProfileMenuExtra('global_search', Icons.manage_search,
                'Search every chat and project', onSearch),
            ProfileMenuExtra('find_in_page_button',
                Icons.find_in_page_outlined, 'Find on this page', onFind),
            ProfileMenuExtra('notes_button', Icons.sticky_note_2_outlined,
                'Notes', onNotes),
            ProfileMenuExtra('show_history', Icons.history, 'History',
                onHistory, dividerBefore: true),
            ProfileMenuExtra('revert_to_backup', Icons.settings_backup_restore,
                'Revert to the saved backup', onRevert),
          ],
        );
      },
    );
  }
}

/// A [Listenable] that never fires - for [_MobileProfileButton] with no team.
class _NoChanges implements Listenable {
  const _NoChanges();
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}

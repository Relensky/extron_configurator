import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:extron_configurator/app_scale.dart';
import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/av_device_library.dart';
import 'package:extron_configurator/av_flow_model.dart';
import 'package:extron_configurator/cost_estimate_view.dart';

/// The add dialogs at the largest Interface Size (200%) on a 1080p window:
/// the catalog list has items, its scrollbar shows, and every box and button
/// can be reached.
void main() {
  AppStateProvider estimate() {
    final p = AppStateProvider(autoLoadSettings: false)
      ..roomConfig = {
        'SYSTEM_SETUP': {'gui_full_room_name': 'Test Room'},
      };
    p.loadAvFlowForCurrentConfig();
    p.avDeviceLibrary = AvDeviceLibrary.empty()
      ..upsert(const AvDeviceTemplate(
        model: 'Display X',
        category: 'Display',
        price: 1000,
        ports: [],
      ))
      ..upsert(const AvDeviceTemplate(
        model: 'Vent plate',
        category: kCategoryRackHardware,
        rackUnits: 1,
        price: 20,
        ports: [],
      ));
    // Enough equipment that the list has to scroll.
    for (var i = 1; i <= 30; i++) {
      p.avDeviceLibrary.upsert(AvDeviceTemplate(
        model: 'Display $i',
        category: 'Display',
        price: 100.0 + i,
        ports: const [],
      ));
    }
    p.addAvNode(const AvNode(
      id: 'D1',
      label: 'Display',
      model: 'Display X',
      pos: Offset.zero,
      ports: [],
    ));
    p.addAvRack('Rack 1', 12);
    return p;
  }

  const window = Size(1920, 1040);

  bool onScreen(WidgetTester tester, Finder f) {
    final r = tester.getRect(f);
    return r.top >= 0 &&
        r.left >= 0 &&
        r.bottom <= window.height + 0.5 &&
        r.right <= window.width + 0.5;
  }

  for (final button in const [
    'Add equipment',
    'Add hardware',
    'Add cable',
    'Add other items',
  ]) {
    testWidgets('$button at Interface Size 200%', (tester) async {
      tester.view.physicalSize = window;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider<AppStateProvider>.value(
          value: estimate(),
          child: MaterialApp(
            builder: (context, child) => AppScale(
              scale: 2.0,
              fitToMonitor: false,
              child: child!,
            ),
            home: const Scaffold(body: CostEstimateView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final open = find.widgetWithText(TextButton, button);
      await tester.scrollUntilVisible(
        open,
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first,
      );
      // Pressed directly: the scaled page can leave a hit test short.
      tester.widget<TextButton>(open).onPressed!();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget);
      expect(onScreen(tester, dialog), isTrue, reason: 'the dialog fits');
      for (final label in const ['Cancel', 'Add']) {
        final b = find.descendant(of: dialog, matching: find.text(label));
        expect(onScreen(tester, b), isTrue, reason: '$label is on screen');
      }

      // Every catalog item, so each kind has something to list.
      await tester.tap(find.byKey(const ValueKey('add_show_all')));
      await tester.pumpAndSettle();

      final list = find.byKey(const ValueKey('add_part_list'));
      // Short dialog: the notes fold into the (i) by the title.
      expect(find.byKey(const ValueKey('add_part_about')), findsOneWidget);
      expect(find.byKey(const ValueKey('add_part_note')), findsNothing);
      expect(tester.getSize(list).height, greaterThanOrEqualTo(160));
      expect(onScreen(tester, list), isTrue,
          reason: 'the whole list shows without scrolling the dialog');
      final firstItem =
          find.descendant(of: list, matching: find.byType(ListTile)).first;
      expect(firstItem.hitTestable(), findsOneWidget,
          reason: 'catalog items show in the list');
      expect(onScreen(tester, firstItem), isTrue);

      // The list's own scrollbar, and the dialog's.
      final listBar =
          find.descendant(of: list, matching: find.byType(Scrollbar));
      expect(listBar, findsOneWidget, reason: 'the list has a scrollbar');
      expect(onScreen(tester, listBar), isTrue,
          reason: 'the list scrollbar is inside the window');
      expect(
        find.descendant(of: dialog, matching: find.byType(Scrollbar)),
        findsNWidgets(2),
        reason: 'the dialog scrolls too',
      );

      // The boxes under the list can be scrolled to.
      final stock = find.byKey(const ValueKey('add_from_stock'));
      await tester.ensureVisible(stock);
      await tester.pumpAndSettle();
      expect(onScreen(tester, stock), isTrue, reason: 'In kind is reachable');
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }
}

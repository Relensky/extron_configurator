import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/av_device_library.dart';
import 'package:extron_configurator/collapsible_bar.dart';
import 'package:extron_configurator/device_editor_view.dart';

/// The Catalog's buttons over the list: the bar under them drags them
/// shorter and taller, on the tab and beside it.
void main() {
  Future<AppStateProvider> open(WidgetTester tester) async {
    BarFolds.setFolded('catalog_buttons', false);
    final p = AppStateProvider(autoLoadSettings: false)
      ..avDeviceLibrary = (AvDeviceLibrary.empty()
        ..upsert(const AvDeviceTemplate(model: 'Switcher Y', ports: [])));
    // Short, so the buttons wrap and fill their share.
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ChangeNotifierProvider<AppStateProvider>.value(
      value: p,
      child: const MaterialApp(home: Scaffold(body: DeviceEditorView())),
    ));
    await tester.pumpAndSettle();
    return p;
  }

  final grip = find.byKey(const ValueKey('header_grip_catalog'));
  double gripTop(WidgetTester tester) => tester.getTopLeft(grip).dy;

  testWidgets('dragging the tab up shrinks the buttons', (tester) async {
    await open(tester);
    final before = gripTop(tester);
    await tester.drag(
      find.byKey(const ValueKey('fold_catalog_buttons')),
      const Offset(0, -120),
    );
    await tester.pumpAndSettle();
    expect(gripTop(tester), lessThan(before - 60));
    expect(BarFolds.isFolded('catalog_buttons'), isFalse,
        reason: 'a drag resizes, it does not fold');
  });

  testWidgets('dragging the bar beside the tab shrinks them too',
      (tester) async {
    await open(tester);
    final before = gripTop(tester);
    final bar = tester.getRect(grip);
    await tester.dragFrom(
      Offset(bar.left + 30, bar.center.dy),
      const Offset(0, -120),
    );
    await tester.pumpAndSettle();
    expect(gripTop(tester), lessThan(before - 60));
  });
}

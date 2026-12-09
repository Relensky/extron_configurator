import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/collapsible_bar.dart';
import 'package:extron_configurator/rack_tab_view.dart';

/// The Racks page has ONE toolbar: Edit, Save and Export by the title, and
/// the rack buttons under them, all folded by the one Toolbar tab.
void main() {
  testWidgets('the Toolbar tab folds every rack button at once', (
    tester,
  ) async {
    final p = AppStateProvider(autoLoadSettings: false)
      ..roomConfig = {
        'SYSTEM_SETUP': {'gui_full_room_name': 'Test Room'},
      };
    p.loadAvFlowForCurrentConfig();
    p.addAvRack('Rack 1', 12);
    BarFolds.setFolded('rack_header', false);
    addTearDown(() => BarFolds.setFolded('rack_header', false));
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppStateProvider>.value(
        value: p,
        child: const MaterialApp(home: Scaffold(body: RackTabView())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Export PNG'), findsOneWidget);
    expect(find.text('Add rack'), findsOneWidget);
    // No second fold of its own for the rack buttons.
    expect(find.byKey(const ValueKey('collapse_rack_tools')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('fold_rack_header')));
    await tester.pumpAndSettle();
    expect(find.text('Export PNG'), findsNothing);
    expect(find.text('Add rack'), findsNothing);
    expect(find.text('Rack Elevations'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('fold_rack_header')));
    await tester.pumpAndSettle();
    expect(find.text('Add rack'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

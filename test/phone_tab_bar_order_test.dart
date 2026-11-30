import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/nav_rail.dart';
import 'package:extron_configurator/phone_tab_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// The iPhone's bottom bar lists the tabs in the side rail's order, the same
// place to look as on the desktop and the iPad.
void main() {
  testWidgets('with a room open, the bar is in the rail\'s order',
      (tester) async {
    tester.view.physicalSize = const Size(4000, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final p = AppStateProvider(autoLoadSettings: false);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppStateProvider>.value(
        value: p,
        child: MaterialApp(
          home: Scaffold(
            bottomNavigationBar: PhoneTabBar(
              selectedIndex: AppTab.cost.index,
              onSelect: (_) {},
              hasConfig: true,
              estimateOnly: false,
            ),
          ),
        ),
      ),
    );
    final shown = [
      for (final t in kNavTabs)
        if (find.text(t.label).evaluate().isNotEmpty) t.label,
    ];
    expect(shown, [for (final t in kNavTabs) t.label]);
    // Left to right in the same order.
    final xs = [
      for (final t in kNavTabs) tester.getCenter(find.text(t.label)).dx,
    ];
    expect(xs, [...xs]..sort());
  });
}

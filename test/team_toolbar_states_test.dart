// [TEAM KIT - TOP BAR STATES]: the team and chat buttons' open look and
// their notification animations (from the CTS Dashboard 1.71.28).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:extron_configurator/team/team_notices.dart';
import 'package:extron_configurator/team/team_widgets.dart';

Widget host(Widget child) =>
    MaterialApp(home: Scaffold(body: Center(child: child)));

void main() {
  testWidgets('an open button sits on an accent square', (tester) async {
    late ButtonStyle open;
    await tester.pumpWidget(host(Builder(builder: (c) {
      open = teamOpenButtonStyle(c, null);
      return const SizedBox();
    })));
    expect(open.backgroundColor!.resolve({}), isNot(Colors.transparent));
  });

  testWidgets('the team icon fills in while the team page is open',
      (tester) async {
    await tester.pumpWidget(host(const TeamPeopleIcon(open: true)));
    await tester.pumpAndSettle();
    expect(tester.widget<Icon>(find.byType(Icon)).fill, 1);
    await tester.pumpWidget(host(const TeamPeopleIcon()));
    await tester.pumpAndSettle();
    expect(tester.widget<Icon>(find.byType(Icon)).fill, 0);
  });

  testWidgets('the people wave when someone comes online, not when one goes',
      (tester) async {
    Widget wave(int n) =>
        host(WavingSymbol(waves: n, child: const Icon(Icons.groups)));
    await tester.pumpWidget(wave(1));
    await tester.pumpWidget(wave(2));
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    await tester.pumpWidget(wave(1));
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a new message pops the count and writes the lines in, once',
      (tester) async {
    await tester.pumpWidget(host(const TeamUnreadIcon(unread: 0, mentions: 0)));
    await tester.pumpWidget(host(const TeamUnreadIcon(unread: 2, mentions: 0)));
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a mention is a red @ count; an open chat shows no count',
      (tester) async {
    await tester.pumpWidget(host(const TeamUnreadIcon(unread: 0, mentions: 1)));
    await tester.pumpAndSettle();
    expect(find.text('@1'), findsOneWidget);
    await tester.pumpWidget(
        host(const TeamUnreadIcon(unread: 0, mentions: 1, active: true)));
    await tester.pumpAndSettle();
    expect(find.text('@1'), findsNothing);
  });
}

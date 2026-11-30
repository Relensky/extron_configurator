import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:extron_configurator/settings_kit/settings_kit.dart';

void main() {
  setUp(() => FirstRunSetupDialog.pathsExistForTest = false);
  tearDown(() => FirstRunSetupDialog.pathsExistForTest = null);

  testWidgets('First-Time Setup fits an iPhone SE screen', (tester) async {
    tester.view.physicalSize = const Size(750, 1334);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FirstRunSetupDialog(
            appName: 'Instructor Contact System',
            onFinish: () async {},
            dataSource: FirstRunDataSource(
              title: 'CTS share (Files)',
              location: r'\\doit-files\ATEC\CTS\StaffFiles\Classroom Technology',
              inUse: () => false,
              use: () async {},
              buttonLabel: 'Choose folder in Files',
            ),
            paths: [
              for (final label in ['Schedule CSV', 'AD export', 'Shared folder'])
                FirstRunPath(
                  label: label,
                  value: () => r'\\doit-files\ATEC\CTS\StaffFiles\x\y.csv',
                  onChanged: (_) {},
                  browse: () async => null,
                ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    // The share's title on one line, not one letter a line.
    final title = tester.getSize(find.text('CTS share (Files)'));
    expect(title.height, lessThan(40));
    expect(find.text('Choose folder in Files'), findsOneWidget);
  });
}

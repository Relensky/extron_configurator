import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/json_editor_view.dart';
import 'package:extron_configurator/main.dart';
import 'package:extron_configurator/text_undo_history.dart';

/// Raw JSON: Undo and Redo step through the typing in the box, and Format
/// lays the JSON out.
void main() {
  group('TextUndoHistory', () {
    TextEditingValue v(String t) => TextEditingValue(text: t);

    test('quick edits group; undo and redo walk the steps', () {
      final h = TextUndoHistory();
      TextEditingValue? applied;
      h.onApply = (x) => applied = x;
      h.record(v(''));
      h.record(v('a')); // joins the first step
      expect(h.canUndo, isTrue);
      expect(h.undo(v('ab')), isTrue);
      expect(applied!.text, '');
      expect(h.canUndo, isFalse);
      expect(h.redo(v('')), isTrue);
      expect(applied!.text, 'ab');
    });

    test('an ungrouped edit is its own step; new typing drops redo', () {
      final h = TextUndoHistory()..onApply = (_) {};
      h.record(v('a'));
      h.record(v('ab'), group: false);
      expect(h.undo(v('abc')), isTrue);
      expect(h.canUndo, isTrue);
      h.record(v('ab'));
      expect(h.canRedo, isFalse);
    });
  });

  Future<AppStateProvider> pumpRawJson(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final p = AppStateProvider(autoLoadSettings: false);
    p.newProject(name: 'Bessey Hall');
    p.currentConfigPath = 'BSS_103_config.json';
    p.roomConfig = {
      'SYSTEM_SETUP': {'gui_full_room_name': 'Bessey 103'},
      'DISPLAY_1': {'model': 'NEC C651Q'},
    };
    p.settingsLoaded = true;
    p.firstRunSetupNeeded = false;
    p.selectTab(AppTab.rawJson.index);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppStateProvider>.value(
        value: p,
        child: const RoomConfigApp(),
      ),
    );
    await tester.pumpAndSettle();
    return p;
  }

  Finder box() => find.descendant(
        of: find.byType(JsonEditorView),
        matching: find.byType(TextField),
      );
  String text(WidgetTester tester) =>
      tester.widget<TextField>(box()).controller!.text;

  Future<void> chord(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  testWidgets('Ctrl+Z and Ctrl+Y undo and redo typing in the box',
      (tester) async {
    final p = await pumpRawJson(tester);
    final original = text(tester);
    final edited = original.replaceFirst('NEC C651Q', 'Sony FW-65');

    await tester.enterText(box(), edited);
    await tester.pumpAndSettle();
    expect(p.roomConfig['DISPLAY_1']['model'], 'Sony FW-65');

    await chord(tester, LogicalKeyboardKey.keyZ);
    expect(text(tester), original);
    expect(p.roomConfig['DISPLAY_1']['model'], 'NEC C651Q');

    await chord(tester, LogicalKeyboardKey.keyY);
    expect(text(tester), edited);
    expect(p.roomConfig['DISPLAY_1']['model'], 'Sony FW-65');
  });

  testWidgets('the title bar pair steps the typing too, invalid JSON included',
      (tester) async {
    final p = await pumpRawJson(tester);
    final original = text(tester);

    await tester.enterText(box(), '{ "half": ');
    await tester.pumpAndSettle();
    expect(p.roomConfig.containsKey('DISPLAY_1'), isTrue); // never applied

    await tester.tap(find.byKey(const ValueKey('toolbar_undo')));
    await tester.pumpAndSettle();
    expect(text(tester), original);

    await tester.tap(find.byKey(const ValueKey('toolbar_redo')));
    await tester.pumpAndSettle();
    expect(text(tester), '{ "half": ');
  });

  testWidgets('a room undo shows in the box even while it has focus',
      (tester) async {
    final p = await pumpRawJson(tester);
    await tester.tap(box());
    await tester.pumpAndSettle();

    p.roomConfig['DISPLAY_1']['model'] = 'Sony FW-65';
    p.notifyListeners();
    await tester.pumpAndSettle(const Duration(seconds: 2));

    await chord(tester, LogicalKeyboardKey.keyZ);
    await tester.pumpAndSettle(const Duration(seconds: 6));
    expect(p.roomConfig['DISPLAY_1']['model'], 'NEC C651Q');
    expect(text(tester), contains('NEC C651Q'));
    expect(text(tester), isNot(contains('Sony FW-65')));
  });

  testWidgets('Format lays the JSON out in the chosen indent, and undoes',
      (tester) async {
    final p = await pumpRawJson(tester);
    await tester.enterText(box(), jsonEncode(p.roomConfig));
    await tester.pumpAndSettle();
    final squashed = text(tester);

    await tester.tap(find.byKey(const ValueKey('raw_json_indent')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2 spaces').last);
    await tester.pumpAndSettle();

    expect(
      text(tester),
      const JsonEncoder.withIndent('  ').convert(jsonDecode(squashed)),
    );

    await tester.tap(find.byKey(const ValueKey('toolbar_undo')));
    await tester.pumpAndSettle();
    expect(text(tester), squashed);
  });
}

import 'package:extron_configurator/keyboard_shortcuts.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => debugMacShortcuts = null);

  test('on a Mac a Ctrl binding also answers to Command, shown as ⌘', () {
    debugMacShortcuts = true;
    const save = KeyBinding(LogicalKeyboardKey.keyS, control: true, shift: true);
    expect([
      for (final a in save.activators)
        (a.trigger, a.control, a.meta, a.shift),
    ], [
      (LogicalKeyboardKey.keyS, true, false, true),
      (LogicalKeyboardKey.keyS, false, true, true),
    ]);
    expect(save.label, '⌘⇧S');
    expect(shortcutText('Ctrl+Alt+S'), '⌘⌥S');
    // A key with no Ctrl gets nothing extra.
    expect(const KeyBinding(LogicalKeyboardKey.f1).activators.length, 1);
  });

  test('off a Mac nothing changes', () {
    debugMacShortcuts = false;
    const save = KeyBinding(LogicalKeyboardKey.keyS, control: true);
    expect(save.activators.length, 1);
    expect(save.label, 'Ctrl+S');
    expect(shortcutText('Ctrl+Shift+S'), 'Ctrl+Shift+S');
  });
}

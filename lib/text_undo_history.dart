import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show TextEditingValue;

/// Typing history for one text box: the Raw JSON editor's.
///
/// The room's own undo records whole config states as they settle, so it
/// can't step back a keystroke or a half-typed (invalid) edit. This one can.
/// Quick typing is grouped into one step; a pause or a new line starts the
/// next.
class TextUndoHistory extends ChangeNotifier {
  /// Puts a value back in the text box. Set by the box that owns this.
  void Function(TextEditingValue value)? onApply;

  final List<TextEditingValue> _undo = [];
  final List<TextEditingValue> _redo = [];
  DateTime _lastEdit = DateTime(0);

  static const Duration groupWindow = Duration(milliseconds: 800);
  static const int maxSteps = 500;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// Files [before] as a step. With [group], an edit that follows the last
  /// one quickly joins its step instead.
  void record(TextEditingValue before, {bool group = true}) {
    final now = DateTime.now();
    final joins = group &&
        _undo.isNotEmpty &&
        _redo.isEmpty &&
        now.difference(_lastEdit) < groupWindow;
    _redo.clear();
    _lastEdit = now;
    if (joins) return;
    _undo.add(before);
    if (_undo.length > maxSteps) _undo.removeAt(0);
    notifyListeners();
  }

  /// Ends the current group, so the next edit is a step of its own.
  void breakGroup() => _lastEdit = DateTime(0);

  /// Steps back from [current]. False when there was nothing to undo.
  bool undo(TextEditingValue current) =>
      _step(from: _undo, to: _redo, current: current);

  /// Steps forward from [current]. False when there was nothing to redo.
  bool redo(TextEditingValue current) =>
      _step(from: _redo, to: _undo, current: current);

  bool _step({
    required List<TextEditingValue> from,
    required List<TextEditingValue> to,
    required TextEditingValue current,
  }) {
    if (from.isEmpty) return false;
    final value = from.removeLast();
    to.add(current);
    breakGroup();
    onApply?.call(value);
    notifyListeners();
    return true;
  }

  /// Forgets every step: the text was replaced from outside the box.
  void clear() {
    if (_undo.isEmpty && _redo.isEmpty) return;
    _undo.clear();
    _redo.clear();
    breakGroup();
    notifyListeners();
  }
}

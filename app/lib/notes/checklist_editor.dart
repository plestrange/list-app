import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderEditable;
import 'package:flutter/widgets.dart';

import 'checklist_edit.dart';
import 'markdown_tasks.dart';

// What a pasted line may bring along: a bullet or number, a box, or both.
final _pastedMark = RegExp(
  r'^\s*(?:(?:[-*+•]|\d+[.)])\s+(?:\[[ xX]\](?:\s+|$))?|\[[ xX]\](?:\s+|$))',
);

/// Which checklist item of a note is being edited, and the field editing it.
/// Items are named by task index (as `scanTasks` numbers them) within [shown].
///
/// A blank new item is kept here, not in the note, until it has text. Text
/// goes from the field to the note only: writing back while someone types
/// would disturb the keyboard's half-typed word.
class ChecklistEditor extends ChangeNotifier {
  /// [read] gives the note's text and [write] replaces it; `now` asks for it to
  /// be saved without waiting for a pause.
  ChecklistEditor({required this._read, required this._write}) {
    field.addListener(_fieldChanged);
    focus.addListener(_focusChanged);
  }

  final String Function() _read;
  final void Function(String body, {required bool now}) _write;

  /// The item's text after a guard: one space, not part of the item. Phone
  /// keyboards may say nothing when Backspace is pressed in an empty field, but
  /// they do delete the guard. A space, so the first letter is still
  /// capitalised.
  final TextEditingController field = _GuardedText();
  final focus = FocusNode();

  /// Keeps one field as it moves between rows, so the keyboard stays up.
  final fieldKey = GlobalKey();

  static const _guard = ' ';

  /// The note with a blank new item in it.
  String? _overlay;
  int? _editing;

  /// The field's text as last seen, to tell typing from cursor moves.
  String _last = _guard;

  /// How far across the screen the arrow keys are moving the cursor, kept while
  /// they pass shorter items, and where in the text they last put it: once it is
  /// anywhere else, the column is forgotten.
  double? _column;
  int? _columnAt;

  /// The editor is changing the field itself.
  bool _setting = false;

  /// The note's text, with the blank new item if there is one.
  String get shown => _overlay ?? _read();

  /// The item being edited.
  int? get editing => _editing;

  bool get canIndent => _canMove(indentItem);
  bool get canOutdent => _canMove(outdentItem);

  @override
  void dispose() {
    field.dispose();
    focus.dispose();
    super.dispose();
  }

  /// Edits item [index], the cursor at its end.
  void edit(int index) {
    if (index == _editing) return;
    _begin(_settle(index)!);
  }

  /// The field on screen, if there is one. Until the next field is built, the
  /// focus still points at the last one, which may have gone.
  EditableTextState? get _fieldState {
    final context = focus.context;
    return context == null || !context.mounted
        ? null
        : context.findAncestorStateOfType<EditableTextState>();
  }

  RenderEditable? get _editable => _fieldState?.renderEditable;

  /// Whether an arrow key would leave the item: the cursor is on its last line
  /// for [down], or else its first. Not while text is selected, or a word is
  /// being composed, when the arrows may be picking a suggestion.
  bool leaves({required bool down}) {
    final (value, editable) = (field.value, _editable);
    if (_editing == null || editable == null) return false;
    if (!value.selection.isValid || !value.selection.isCollapsed) return false;
    if (value.composing.isValid && !value.composing.isCollapsed) return false;
    final cursor = editable.getLocalRectForCaret(value.selection.extent);
    final edge = editable.getLocalRectForCaret(
      TextPosition(offset: down ? value.text.length : 0),
    );
    return (cursor.center.dy - edge.center.dy).abs() < cursor.height / 2;
  }

  /// Edits item [index], coming from the one above it, or from below when not
  /// [down], with the cursor in the column it was in.
  void step(int index, {required bool down}) {
    final from = _editable;
    final x =
        _column ??
        from
            ?.localToGlobal(
              from.getLocalRectForCaret(field.selection.extent).center,
            )
            .dx;
    edit(index);
    if (x == null) return;
    _column = x;
    _columnAt = field.selection.extentOffset;
    // Once the field is in its new row.
    final (item, value) = (_editing, field.value);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final to = _editable;
      if (to == null || _editing != item || field.value != value) return;
      final line = to
          .getLocalRectForCaret(
            TextPosition(offset: down ? 0 : value.text.length),
          )
          .center
          .dy;
      final at = to.getPositionForPoint(
        Offset(x, to.localToGlobal(Offset(0, line)).dy),
      );
      final selection = TextSelection.fromPosition(
        at.offset < _guard.length ? const TextPosition(offset: 1) : at,
      );
      _columnAt = selection.extentOffset;
      _setField(value.copyWith(selection: selection));
    });
  }

  /// Edits the nearest item in the open part of the checklists after the one
  /// holding item [index], or before it when not [down], if there is one.
  void stepOut(int index, {required bool down}) {
    final open = [
      for (final part in splitForView(shown))
        if (part is ChecklistRun && !part.items.any((t) => t.index == index))
          for (final at in part.open) part.items[at].index,
    ];
    final next = down
        ? open.where((i) => i > index).firstOrNull
        : open.where((i) => i < index).lastOrNull;
    if (next != null) step(next, down: down);
  }

  /// Adds a blank item to the end of the checklist holding item [index], or to
  /// its top when [atTop], and edits it.
  void add(int index, {bool atTop = false}) {
    var other = index;
    if (index == _editing && _isBlank) {
      // This line is about to go: name the checklist by another of its items.
      final run = findInRun(shown, index)!.run;
      // It's the only one, so it's already what was asked for.
      if (run.items.length == 1) return;
      other = run.items.firstWhere((item) => item.index != index).index;
    }
    // Settling may change the note, so it comes before reading it.
    final settled = _settle(other)!;
    final added = addItem(_read(), settled, atTop: atTop);
    _overlay = added.body;
    _begin(added.index);
  }

  /// Edits item [index] of [body], a changed version of the note.
  void open(String body, int index) {
    _settle(null);
    // A blank line the note already has isn't kept back: it's removed from the
    // note if it stays blank, like any item that was cleared.
    if (body != _read()) {
      if (itemText(body, index).trim().isEmpty) {
        _overlay = body;
      } else {
        _write(body, now: true);
      }
    }
    _begin(index);
  }

  /// Splits the item at the cursor; moves a blank one out a level, or finishes.
  void enter() {
    final text = _text;
    final cursor = field.selection.isValid ? field.selection.start - 1 : null;
    final at = (cursor ?? text.length).clamp(0, text.length);
    _split(text.substring(0, at), text.substring(at));
  }

  void indent() => _move(indentItem);
  void outdent() => _move(outdentItem);

  /// Ticks or unticks item [index], ending any editing.
  void tick(int index) {
    final settled = _settle(index);
    if (settled != null) _write(tickItem(_read(), settled), now: true);
    _stop();
  }

  /// Moves item [index] to above the open item [before] (null: to the end of
  /// its checklist), ending any editing.
  void move(int index, {required int? before}) {
    var target = before;
    if (_editing case final edited? when _isBlank && target != null) {
      if (target == edited) {
        // The blank item is about to go: land above what follows it.
        final (:run, :at) = findInRun(shown, edited)!;
        final next = run.open.where((k) => k > at).firstOrNull;
        target = next == null ? null : run.items[next].index;
      }
      if (target != null && target > edited) target--;
    }
    final settled = _settle(index);
    if (settled != null) {
      final next = moveItem(_read(), settled, before: target);
      if (next != _read()) _write(next, now: true);
    }
    _stop();
  }

  /// Hides the cursor's handle and the copy and paste menu, which can't follow
  /// an item being dragged.
  void hideHandles() {
    _fieldState?.hideToolbar();
  }

  /// Ends editing, removing the item if it's blank.
  void finish() {
    if (_editing == null) return;
    _settle(null);
    _stop();
  }

  /// Ends editing and writes nothing: the note's text was replaced.
  void reset() {
    _overlay = null;
    _stop();
  }

  /// What's in the field, without the guard.
  String get _text =>
      field.text.startsWith(_guard) ? field.text.substring(1) : field.text;

  bool get _isBlank => _text.trim().isEmpty;

  bool _isOpen(int index) {
    final found = findInRun(shown, index);
    return found != null && found.run.isOpen(found.at);
  }

  bool _canMove(ItemEdit? Function(String, int) change) {
    final index = _editing;
    return index != null && _isOpen(index) && change(shown, index) != null;
  }

  void _move(ItemEdit? Function(String, int) change) {
    if (!_canMove(change)) return;
    final next = change(shown, _editing!)!;
    if (_overlay != null) {
      _overlay = next.body;
    } else {
      _write(next.body, now: true);
    }
    _editing = next.index;
    // The cursor has moved across with its item.
    _column = null;
    notifyListeners();
  }

  void _begin(int index, {bool atStart = false}) {
    _editing = index;
    _column = null;
    final text = _guard + itemText(shown, index);
    _setField(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: atStart ? 1 : text.length),
      ),
    );
    final hadFocus = focus.hasFocus;
    focus.requestFocus();
    notifyListeners();
    if (hadFocus) _showKeyboard();
  }

  /// Asks for the keyboard once the field is in its new row. Focusing a field
  /// that already has the focus doesn't, and Android's Back may have hidden it.
  void _showKeyboard() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_editing == null) return;
      _fieldState?.requestKeyboard();
    });
  }

  void _stop() {
    _editing = null;
    focus.unfocus();
    notifyListeners();
  }

  /// Ends the current edit, removing a blank item, and gives [index]'s number
  /// once that item's line is gone; null for the removed item itself.
  int? _settle(int? index) {
    final edited = _editing;
    if (edited == null) return index;
    final blank = _isBlank;
    if (_overlay != null) {
      _overlay = null;
    } else if (blank) {
      _write(removeItem(_read(), edited).body, now: true);
    }
    _editing = null;
    if (!blank || index == null || index < edited) return index;
    return index == edited ? null : index - 1;
  }

  void _setField(TextEditingValue value) {
    _setting = true;
    field.value = value;
    _setting = false;
    _last = value.text;
  }

  void _focusChanged() {
    if (!focus.hasFocus) finish();
  }

  void _fieldChanged() {
    if (_setting || _editing == null) return;
    final value = field.value;
    // Compared by place: a browser may report the same one back slightly
    // differently.
    if (value.text != _last ||
        !value.selection.isCollapsed ||
        value.selection.extentOffset != _columnAt) {
      _column = null;
    }
    if (value.text == _last) {
      // Only the cursor moved.
      final selection = value.selection;
      if (selection.isValid && selection.start < _guard.length) {
        _setField(
          value.copyWith(
            selection: selection.copyWith(
              baseOffset: math.max(selection.baseOffset, _guard.length),
              extentOffset: math.max(selection.extentOffset, _guard.length),
            ),
          ),
        );
      }
      return;
    }
    final before = _last;
    _last = value.text;
    if (!value.text.startsWith(_guard)) {
      if (before == _guard && value.text.isEmpty) {
        _backspaceBlank();
        return;
      }
      _restoreGuard(value);
    }
    final text = _text;
    final breakAt = text.indexOf('\n');
    if (breakAt < 0) {
      _typed(text);
      return;
    }
    // Enter leaves what followed the cursor as it was. The keyboard may have
    // corrected the word before it at the same time.
    final (first, rest) = (
      text.substring(0, breakAt),
      text.substring(breakAt + 1),
    );
    // Whether the new text begins the item, rather than following some of it.
    final old = before.substring(_guard.length);
    final begins = old.trim().isEmpty || !first.startsWith(old[0]);
    final isEnter =
        !rest.contains('\n') &&
        before.endsWith(rest) &&
        !(begins && _pastedMark.hasMatch(first));
    isEnter ? _split(first, rest) : _paste(text, begins: begins);
  }

  void _restoreGuard(TextEditingValue value) {
    final (selection, composing) = (value.selection, value.composing);
    _setField(
      TextEditingValue(
        text: _guard + value.text,
        selection: selection.isValid
            ? selection.copyWith(
                baseOffset: selection.baseOffset + 1,
                extentOffset: selection.extentOffset + 1,
              )
            : selection,
        composing: composing.isValid
            ? TextRange(start: composing.start + 1, end: composing.end + 1)
            : composing,
      ),
    );
  }

  void _typed(String text) {
    // A new item still blank stays out of the note.
    if (_overlay != null && text.trim().isEmpty) return;
    final next = setItemText(shown, _editing!, text);
    _overlay = null;
    if (next != _read()) _write(next, now: false);
    notifyListeners();
  }

  void _split(String before, String after) {
    final index = _editing;
    if (index == null) return;
    if (!_isOpen(index)) {
      _typed(before + after);
      finish();
    } else if ((before + after).trim().isEmpty) {
      if (!canOutdent) return finish();
      outdent();
      // Clears a line break the keyboard may have put in the field.
      _begin(_editing!);
    } else if (before.trim().isEmpty || after.trim().isEmpty) {
      // One side is a new blank item, so the note only takes the text.
      final text = before + after;
      _typed(text);
      final next = before.trim().isEmpty
          ? splitItem(_read(), index, '', text)
          : splitItem(_read(), index, text, '');
      _overlay = next.body;
      _begin(next.index);
    } else {
      final next = splitItem(
        shown,
        index,
        before.trimRight(),
        after.trimLeft(),
      );
      _overlay = null;
      _write(next.body, now: true);
      _begin(next.index, atStart: true);
    }
  }

  void _paste(String text, {required bool begins}) {
    final lines = [
      for (final (i, line) in text.split('\n').indexed)
        i == 0 && !begins
            ? line.trimRight()
            : line.trim().replaceFirst(_pastedMark, ''),
    ].where((line) => line.trim().isNotEmpty).toList();
    if (lines.isEmpty) {
      _begin(_editing!);
      return;
    }
    var next = (
      body: setItemText(shown, _editing!, lines.first),
      index: _editing!,
    );
    for (var i = 1; i < lines.length; i++) {
      next = splitItem(next.body, next.index, lines[i - 1], lines[i]);
    }
    _overlay = null;
    _write(next.body, now: true);
    _begin(next.index);
  }

  void _backspaceBlank() {
    final index = _editing!;
    final removed = removeItem(shown, index);
    if (_overlay != null) {
      _overlay = null;
    } else {
      _write(removed.body, now: true);
    }
    final above = removed.index;
    above == null ? _stop() : _begin(above);
  }
}

/// Draws the guard without any width: as wide as a space, it would push only the
/// first line of an item in, and not as far as where the item is shown.
class _GuardedText extends TextEditingController {
  static const _hidden = TextStyle(fontSize: 0.01, letterSpacing: 0);

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    const guard = ChecklistEditor._guard;
    if (!text.startsWith(guard)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final composing = value.composing;
    // As the plain controller does: the word being composed is underlined.
    final underlined =
        withComposing &&
        value.isComposingRangeValid &&
        composing.start >= guard.length;
    return TextSpan(
      style: style,
      children: [
        const TextSpan(text: guard, style: _hidden),
        if (underlined) ...[
          TextSpan(text: text.substring(guard.length, composing.start)),
          TextSpan(
            text: composing.textInside(text),
            style: const TextStyle(decoration: TextDecoration.underline),
          ),
          TextSpan(text: composing.textAfter(text)),
        ] else
          TextSpan(text: text.substring(guard.length)),
      ],
    );
  }
}

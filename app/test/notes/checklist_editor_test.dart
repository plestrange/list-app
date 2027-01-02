import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/notes/checklist_editor.dart';

/// A note's text and the editor on it, recording what the editor writes.
class _Note {
  _Note(this.body) {
    editor = ChecklistEditor(
      read: () => body,
      write: (next, {required now}) {
        body = next;
        writes.add((next, now));
      },
    );
    addTearDown(editor.dispose);
  }

  String body;
  final writes = <(String, bool)>[];
  late final ChecklistEditor editor;

  /// The field after the keyboard changed it to [text], the cursor at [at]
  /// (default: the end).
  void set(String text, {int? at}) => editor.field.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: at ?? text.length),
  );

  /// Types [text] at the end of the field.
  void type(String text) => set(editor.field.text + text);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a new item is written once it has text', () {
    final note = _Note('- [ ] a');
    note.editor.add(0);
    expect(note.writes, isEmpty);
    expect(note.editor.shown, '- [ ] a\n- [ ] ');
    expect(note.editor.editing, 1);
    note.type('b');
    expect(note.writes, [('- [ ] a\n- [ ] b', false)]);
    expect(note.editor.editing, 1);
  });

  test('leaving a new item blank writes nothing', () {
    final note = _Note('- [ ] a');
    note.editor.add(0);
    note.type('  ');
    note.editor.finish();
    expect(note.writes, isEmpty);
    expect(note.editor.editing, isNull);
    expect(note.editor.shown, '- [ ] a');
  });

  test('Enter twice adds then finishes', () {
    final note = _Note('- [ ] a');
    note.editor.add(0);
    note.type('b');
    note.editor.enter();
    expect(note.editor.editing, 2);
    expect(note.editor.field.text, ' ');
    note.editor.enter();
    expect(note.editor.editing, isNull);
    expect(note.body, '- [ ] a\n- [ ] b');
  });

  test('Enter on a blank sub-item moves it out', () {
    final note = _Note('- [ ] a\n  - [ ] b');
    note.editor.edit(1);
    note.editor.enter();
    note.editor.enter();
    expect(note.editor.shown, '- [ ] a\n  - [ ] b\n- [ ] ');
    expect(note.editor.editing, 2);
    expect(note.writes, isEmpty);
  });

  test('Enter in the middle splits at the cursor', () {
    final note = _Note('- [ ] ab');
    note.editor.edit(0);
    note.editor.field.selection = const TextSelection.collapsed(offset: 2);
    note.editor.enter();
    expect(note.writes, [('- [ ] a\n- [ ] b', true)]);
    expect(note.editor.editing, 1);
    expect(note.editor.field.text, ' b');
    expect(note.editor.field.selection.baseOffset, 1);
  });

  test('Enter at the start opens a blank item above', () {
    final note = _Note('- [ ] a');
    note.editor.edit(0);
    note.editor.field.selection = const TextSelection.collapsed(offset: 1);
    note.editor.enter();
    expect(note.editor.shown, '- [ ] \n- [ ] a');
    expect(note.editor.editing, 0);
    note.type('z');
    expect(note.body, '- [ ] z\n- [ ] a');
  });

  test('a line break from the keyboard is Enter', () {
    final note = _Note('- [ ] a');
    note.editor.edit(0);
    note.type('\n');
    expect(note.editor.shown, '- [ ] a\n- [ ] ');
    expect(note.editor.editing, 1);
    expect(note.writes, isEmpty);
  });

  test('Enter in the fold finishes', () {
    final note = _Note('- [x] a\n- [ ] b');
    note.editor.edit(0);
    note.editor.enter();
    expect(note.editor.editing, isNull);
    expect(note.editor.shown, '- [x] a\n- [ ] b');
  });

  test('deleting the guard removes a blank item', () {
    final note = _Note('- [ ] a');
    note.editor.add(0);
    note.set('');
    expect(note.editor.editing, 0);
    expect(note.editor.field.text, ' a');
    expect(note.editor.field.selection.baseOffset, 2);
    expect(note.writes, isEmpty);
  });

  test('deleting the guard of a cleared item removes its line', () {
    final note = _Note('- [ ] a\n- [ ] b');
    note.editor.edit(1);
    note.set(' ');
    note.set('');
    expect(note.body, '- [ ] a');
    expect(note.editor.editing, 0);
  });

  test('deleting the guard before text keeps the text', () {
    final note = _Note('- [ ] a');
    note.editor.edit(0);
    note.set('a', at: 0);
    expect(note.body, '- [ ] a');
    expect(note.editor.field.text, ' a');
    expect(note.editor.field.selection.baseOffset, 1);
    expect(note.editor.editing, 0);
  });

  test('replacing everything, guard included, keeps the new text', () {
    final note = _Note('- [ ] a');
    note.editor.edit(0);
    note.set('z');
    expect(note.body, '- [ ] z');
    expect(note.editor.field.text, ' z');
    expect(note.editor.field.selection.baseOffset, 2);
  });

  test('the cursor stays after the guard', () {
    final note = _Note('- [ ] a');
    note.editor.edit(0);
    note.editor.field.selection = const TextSelection.collapsed(offset: 0);
    expect(note.editor.field.selection.baseOffset, 1);
  });

  test('clearing an item then finishing removes its line', () {
    final note = _Note('- [ ] a\n- [ ] b');
    note.editor.edit(0);
    note.set(' ');
    note.editor.finish();
    expect(note.body, '- [ ] b');
    expect(note.writes.last.$2, isTrue);
  });

  test('ticking a later item while a blank one is open ticks the right '
      'one', () {
    final note = _Note('- [ ] a\n  - [ ] b\n- [ ] c');
    note.editor.edit(0);
    note.editor.enter();
    expect(note.editor.shown, '- [ ] a\n  - [ ] \n  - [ ] b\n- [ ] c');
    note.editor.tick(3);
    expect(note.body, '- [ ] a\n  - [ ] b\n- [x] c');
    expect(note.editor.editing, isNull);
  });

  test('editing a later item while a blank one is open edits the right '
      'one', () {
    final note = _Note('- [ ] a\n  - [ ] b\n- [ ] c');
    note.editor.edit(0);
    note.editor.enter();
    note.editor.edit(3);
    expect(note.editor.editing, 2);
    expect(note.editor.field.text, ' c');
  });

  test('ticking the blank item itself just drops it', () {
    final note = _Note('- [ ] a');
    note.editor.add(0);
    note.editor.tick(1);
    expect(note.editor.shown, '- [ ] a');
    expect(note.writes, isEmpty);
  });

  test('Add item with a blank one already open keeps one blank item', () {
    final note = _Note('- [ ] a');
    note.editor.add(0);
    note.editor.add(0);
    expect(note.editor.shown, '- [ ] a\n- [ ] ');
    expect(note.editor.editing, 1);
    // The blank item is the whole checklist.
    final fresh = _Note('');
    fresh.editor.open('- [ ] ', 0);
    fresh.editor.add(0);
    expect(fresh.editor.shown, '- [ ] ');
    expect(fresh.editor.editing, 0);
  });

  test('Add item after clearing another drops the cleared one', () {
    final note = _Note('- [ ] a\n- [ ] b');
    note.editor.edit(1);
    note.set(' ');
    note.editor.add(0);
    expect(note.editor.shown, '- [ ] a\n- [ ] ');
    expect(note.body, '- [ ] a');
  });

  test('adding at the top, then Enter, keeps the order typed', () {
    final note = _Note('- [ ] a\n- [ ] b');
    note.editor.add(0, atTop: true);
    expect(note.writes, isEmpty);
    expect(note.editor.shown, '- [ ] \n- [ ] a\n- [ ] b');
    expect(note.editor.editing, 0);
    note.type('x');
    note.editor.enter();
    note.type('y');
    expect(note.body, '- [ ] x\n- [ ] y\n- [ ] a\n- [ ] b');
  });

  test('adding at the top and at the end keeps one blank item', () {
    final note = _Note('- [ ] a');
    note.editor.add(0, atTop: true);
    note.editor.add(0, atTop: true);
    expect(note.editor.shown, '- [ ] \n- [ ] a');
    expect(note.editor.editing, 0);
    note.editor.add(0);
    expect(note.editor.shown, '- [ ] a\n- [ ] ');
    expect(note.editor.editing, 1);
    note.editor.add(0, atTop: true);
    expect(note.editor.shown, '- [ ] \n- [ ] a');
    note.editor.finish();
    expect(note.body, '- [ ] a');
    expect(note.writes, isEmpty);
  });

  test('pasting lines makes items', () {
    final note = _Note('- [ ] a');
    note.editor.add(0);
    note.type('- [ ] x\n* y\n\n3. z\n');
    expect(note.body, '- [ ] a\n- [ ] x\n- [ ] y\n- [ ] z');
    expect(note.editor.editing, 3);
    expect(note.editor.field.text, ' z');
  });

  test('pasting lines into an item keeps the text around them', () {
    final note = _Note('- [ ] ad');
    note.editor.edit(0);
    note.set(' ab\ncd', at: 5);
    expect(note.body, '- [ ] ab\n- [ ] cd');
    expect(note.editor.field.text, ' cd');
  });

  test('pasting a list with an empty box in it keeps every item', () {
    final note = _Note('- [ ] a');
    note.editor.add(0);
    note.type('- [ ] milk\n- [ ] \n- [ ]\n- [ ] eggs');
    expect(note.body, '- [ ] a\n- [ ] milk\n- [ ] eggs');
  });

  test('two lines pasted over a longer selection are a paste', () {
    final note = _Note('- [ ] something quite long to replace');
    note.editor.edit(0);
    note.set(' - [ ] milk\n- [ ] eggs');
    expect(note.body, '- [ ] milk\n- [ ] eggs');
  });

  test('Enter that also corrects the word is still Enter', () {
    final note = _Note('- [ ] teh');
    note.editor.edit(0);
    note.set(' the best\n');
    expect(note.editor.shown, '- [ ] the best\n- [ ] ');
    expect(note.editor.editing, 1);
  });

  test('a line break on a blank sub-item moves it out and is gone', () {
    final note = _Note('- [ ] a\n  - [ ] b');
    note.editor.edit(1);
    note.editor.enter();
    note.type('\n');
    expect(note.editor.field.text, ' ');
    note.type('c');
    expect(note.body, '- [ ] a\n  - [ ] b\n- [ ] c');
    expect(note.editor.editing, 2);
  });

  test('opening a blank line already in the note edits that line', () {
    for (final act in <void Function(_Note)>[
      (note) => note.editor.tick(2),
      (note) => note.editor.finish(),
    ]) {
      final note = _Note('- [ ] A\n- [ ] \n- [ ] B');
      note.editor.open(note.body, 1);
      act(note);
      expect(
        note.body,
        note.body.contains('x') ? '- [ ] A\n- [x] B' : '- [ ] A\n- [ ] B',
      );
      expect(note.editor.editing, isNull);
    }
    final note = _Note('- [ ] A\n- [ ] \n- [ ] B');
    note.editor.open(note.body, 1);
    note.editor.edit(2);
    expect(note.editor.field.text, ' B');
    expect(note.editor.shown, '- [ ] A\n- [ ] B');
  });

  test('Add item works when the first item is the blank one', () {
    final note = _Note('- [ ] a\n- [ ] b\n- [ ] c');
    note.editor.edit(0);
    note.set(' ');
    note.editor.add(0);
    expect(note.editor.shown, '- [ ] b\n- [ ] c\n- [ ] ');
    expect(note.editor.editing, 2);
  });

  test('indenting a blank new item writes nothing until typed', () {
    final note = _Note('- [ ] a');
    note.editor.add(0);
    expect(note.editor.canIndent, isTrue);
    expect(note.editor.canOutdent, isFalse);
    note.editor.indent();
    expect(note.writes, isEmpty);
    expect(note.editor.canIndent, isFalse);
    expect(note.editor.canOutdent, isTrue);
    note.type('b');
    expect(note.body, '- [ ] a\n  - [ ] b');
  });

  test('indenting and outdenting an item save at once', () {
    final note = _Note('- [ ] a\n- [ ] b');
    note.editor.edit(1);
    note.editor.indent();
    note.editor.outdent();
    expect(note.writes, [
      ('- [ ] a\n  - [ ] b', true),
      ('- [ ] a\n- [ ] b', true),
    ]);
    expect(note.editor.field.text, ' b');
  });

  test('an item in the fold can\'t be indented', () {
    final note = _Note('- [ ] a\n- [x] b');
    note.editor.edit(1);
    expect(note.editor.canIndent, isFalse);
  });

  test('moving saves at once, and not at all when nothing changes', () {
    final note = _Note('- [ ] a\n- [ ] b\n- [ ] c');
    note.editor.move(2, before: 0);
    expect(note.writes, [('- [ ] c\n- [ ] a\n- [ ] b', true)]);
    note.editor.move(0, before: 1);
    expect(note.writes, hasLength(1));
  });

  test('moving while a blank item is open moves the right one', () {
    _Note open() {
      final note = _Note('- [ ] a\n- [ ] b\n- [ ] c');
      note.editor.edit(0);
      note.editor.enter();
      expect(note.editor.shown, '- [ ] a\n- [ ] \n- [ ] b\n- [ ] c');
      return note;
    }

    final up = open()..editor.move(3, before: 2);
    expect(up.body, '- [ ] a\n- [ ] c\n- [ ] b');
    expect(up.editor.editing, isNull);
    // Landing above the blank item means above what follows it.
    final onBlank = open()..editor.move(3, before: 1);
    expect(onBlank.body, '- [ ] a\n- [ ] c\n- [ ] b');
    final blank = open()..editor.move(1, before: 0);
    expect(blank.writes, isEmpty);
    expect(blank.editor.shown, '- [ ] a\n- [ ] b\n- [ ] c');
  });

  test('reset stops without writing', () {
    final note = _Note('- [ ] a\n- [ ] b');
    note.editor.edit(1);
    note.body = 'theirs';
    note.editor.reset();
    expect(note.editor.editing, isNull);
    expect(note.editor.shown, 'theirs');
    expect(note.writes, isEmpty);
  });

  test('open keeps a blank item back and writes one with text', () {
    final blank = _Note('');
    blank.editor.open('- [ ] ', 0);
    expect(blank.writes, isEmpty);
    expect(blank.editor.shown, '- [ ] ');
    blank.type('milk');
    expect(blank.body, '- [ ] milk');

    final text = _Note('milk');
    text.editor.open('- [ ] milk', 0);
    expect(text.writes, [('- [ ] milk', true)]);
    expect(text.editor.field.text, ' milk');
  });

  test('a half-typed word keeps its composing range', () {
    final note = _Note('- [ ] a');
    note.editor.edit(0);
    const composing = TextEditingValue(
      text: ' a mil',
      selection: TextSelection.collapsed(offset: 6),
      composing: TextRange(start: 3, end: 6),
    );
    note.editor.field.value = composing;
    expect(note.editor.field.value, composing);
    expect(note.body, '- [ ] a mil');
  });

  testWidgets('losing focus with a blank item writes nothing', (tester) async {
    final note = _Note('- [ ] a');
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: TextField(
            controller: note.editor.field,
            focusNode: note.editor.focus,
          ),
        ),
      ),
    );
    note.editor.add(0);
    await tester.pump();
    expect(note.editor.focus.hasFocus, isTrue);
    note.editor.focus.unfocus();
    await tester.pump();
    expect(note.editor.editing, isNull);
    expect(note.writes, isEmpty);
  });
}

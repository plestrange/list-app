import 'package:flutter_test/flutter_test.dart';
import 'package:lists/notes/checklist_edit.dart';
import 'package:lists/notes/markdown_tasks.dart';

void main() {
  test('ticking takes sub-items along; unticking takes them and the '
      'parents', () {
    const open = '- [ ] a\n  - [ ] b\n    - [x] c\n- [ ] d';
    const done = '- [x] a\n  - [x] b\n    - [x] c\n- [ ] d';
    expect(tickItem(open, 0), done);
    expect(tickItem(done, 0), '- [ ] a\n  - [ ] b\n    - [ ] c\n- [ ] d');
    expect(
      tickItem('- [x] a\n  - [x] b\n  - [x] c', 1),
      '- [ ] a\n  - [ ] b\n  - [x] c',
    );
    expect(tickItem('- [ ] a\n  - [ ] b', 1), '- [ ] a\n  - [x] b');
  });

  test('a task outside a checklist run only flips its own box', () {
    expect(tickItem('1. [ ] a\n   - [ ] b', 0), '1. [x] a\n   - [ ] b');
  });

  test('addItem goes last, after ticked items, at the top level', () {
    expect(addItem('- [ ] a\n  - [ ] b\n- [x] c\n\nText', 0), (
      body: '- [ ] a\n  - [ ] b\n- [x] c\n- [ ] \n\nText',
      index: 3,
    ));
  });

  test('addItem at the top goes above everything, at the top level', () {
    expect(addItem('Text\n\n- [x] a\n  - [ ] b\n- [ ] c', 1, atTop: true), (
      body: 'Text\n\n- [ ] \n- [x] a\n  - [ ] b\n- [ ] c',
      index: 0,
    ));
    // The second checklist's own top, with its marker.
    expect(addItem('- [ ] a\n\nText\n\n* [ ] b', 1, atTop: true), (
      body: '- [ ] a\n\nText\n\n* [ ] \n* [ ] b',
      index: 1,
    ));
    expect(addItem('- [ ] a\r\n- [ ] b', 1, atTop: true), (
      body: '- [ ] \r\n- [ ] a\r\n- [ ] b',
      index: 0,
    ));
  });

  test('splitItem', () {
    expect(splitItem('- [ ] ab\n- [ ] c', 0, 'a', 'b'), (
      body: '- [ ] a\n- [ ] b\n- [ ] c',
      index: 1,
    ));
    expect(splitItem('- [ ] a', 0, '', 'a'), (
      body: '- [ ] \n- [ ] a',
      index: 0,
    ));
    // Open sub-items stay with their parent; the new one matches their indent.
    expect(splitItem('- [ ] a\n    - [ ] b', 0, 'a', ''), (
      body: '- [ ] a\n    - [ ] \n    - [ ] b',
      index: 1,
    ));
    // Only ticked sub-items: a sibling, after the group.
    expect(splitItem('- [ ] a\n  - [x] b', 0, 'a', 'c'), (
      body: '- [ ] a\n  - [x] b\n- [ ] c',
      index: 2,
    ));
    expect(splitItem('* [ ] a', 0, 'a', 'b'), (
      body: '* [ ] a\n* [ ] b',
      index: 1,
    ));
  });

  test('removeItem moves sub-items out a level', () {
    expect(removeItem('- [ ] a\n- [ ] \n  - [ ] c', 1), (
      body: '- [ ] a\n- [ ] c',
      index: 0,
    ));
    expect(removeItem('- [ ] ', 0), (body: '', index: null));
    expect(removeItem('- [ ] a\n- [x] x\n- [ ] ', 2), (
      body: '- [ ] a\n- [x] x',
      index: 0,
    ));
  });

  test('indentItem', () {
    expect(indentItem('- [ ] a\n- [ ] b\n  - [ ] c', 1), (
      body: '- [ ] a\n  - [ ] b\n    - [ ] c',
      index: 1,
    ));
    // Goes under the item above it on screen, not the ticked one between.
    expect(indentItem('- [ ] a\n- [x] x\n- [ ] b', 2), (
      body: '- [ ] a\n  - [ ] b\n- [x] x',
      index: 1,
    ));
    expect(indentItem('- [ ] a\n    - [ ] b\n- [ ] c', 2), (
      body: '- [ ] a\n    - [ ] b\n    - [ ] c',
      index: 2,
    ));
    expect(indentItem('- [ ] a', 0), null);
    expect(indentItem('- [ ] a\n  - [ ] b', 1), null);
    expect(indentItem('- [x] x\n- [ ] a', 1), null);
  });

  test('outdentItem leaves the siblings below with their parent', () {
    expect(outdentItem('- [ ] a\n  - [ ] b\n  - [ ] c', 1), (
      body: '- [ ] a\n  - [ ] c\n- [ ] b',
      index: 2,
    ));
    expect(outdentItem('- [ ] a', 0), null);
  });

  test('two checklists: only the one named changes', () {
    expect(addItem('- [ ] a\n\nText\n\n- [ ] b', 0), (
      body: '- [ ] a\n- [ ] \n\nText\n\n- [ ] b',
      index: 1,
    ));
  });

  test(r'\r\n endings are kept', () {
    expect(itemText('- [ ] a\r\n- [ ] b', 0), 'a');
    expect(setItemText('- [ ] a\r\n- [ ] b', 0, 'z'), '- [ ] z\r\n- [ ] b');
    expect(
      splitItem('- [ ] ab\r\n- [ ] c\r\n', 0, 'a', 'b').body,
      '- [ ] a\r\n- [ ] b\r\n- [ ] c\r\n',
    );
    // The last line has no ending of its own.
    expect(addItem('- [ ] a\r\n- [ ] b', 0), (
      body: '- [ ] a\r\n- [ ] b\r\n- [ ] ',
      index: 2,
    ));
  });

  test('every edit leaves each checklist a checklist, at sound depths', () {
    List<ChecklistRun> runs(String body) => [
      ...splitForView(body).whereType<ChecklistRun>(),
    ];
    for (final body in [
      '- [ ] a\n  - [ ] b\n- [x] c\n\nText',
      '- [ ] a\n    - [ ] b\n  - [ ] c\n- [ ] d',
      '- [ ] a\n\t- [ ] b\n\t\t- [ ] c\n\t- [x] d\n- [ ] e',
      '-   [ ] a\n    - [ ] b\n  - [ ] c\n* [ ] d',
      '- [ ] a\n   - [ ] b\n    - [ ] c\n     - [ ] d\n- [ ] e',
      '- [ ] a\n\nText\n\n- [ ] b\n  - [x] c',
    ]) {
      for (final task in scanTasks(body)) {
        final i = task.index;
        void check(String name, String? after, int change) {
          if (after == null) return;
          final reason = '$name $i of $body gave $after';
          expect(runs(after).length, runs(body).length, reason: reason);
          expect(
            scanTasks(after).length,
            scanTasks(body).length + change,
            reason: reason,
          );
          final before = [for (final t in scanTasks(body)) t.text.trim()]
            ..sort();
          final now = [
            for (final t in scanTasks(after))
              if (t.text.trim().isNotEmpty) t.text.trim(),
          ]..sort();
          if (change == 0) expect(now, before, reason: reason);
        }

        check('add', addItem(body, i).body, 1);
        check('add at the top', addItem(body, i, atTop: true).body, 1);
        check('split', splitItem(body, i, task.text, '').body, 1);
        check('indent', indentItem(body, i)?.body, 0);
        check('outdent', outdentItem(body, i)?.body, 0);

        final (:run, at: _) = findInRun(body, i)!;
        for (final before in [
          null,
          for (final at in run.open) run.items[at].index,
        ]) {
          final moved = moveItem(body, i, before: before);
          check('move above $before,', moved, 0);
          // The first line is always at the top level.
          expect([
            for (final r in runs(moved)) r.depths.first,
          ], everyElement(0));
        }

        // The item's own depth moves by one, and its group's with it.
        List<int> depthsFrom(String text, int index) {
          final (run: r, :at) = findInRun(text, index)!;
          return r.depths.sublist(at, r.groupEnd(at));
        }

        final group = depthsFrom(body, i);
        for (final (edit, by) in [
          (indentItem(body, i), 1),
          (outdentItem(body, i), -1),
        ]) {
          if (edit == null) continue;
          expect(depthsFrom(edit.body, edit.index), [
            for (final depth in group) depth + by,
          ], reason: 'task $i of $body, by $by, gave ${edit.body}');
        }
        final added = addItem(body, i);
        expect(depthsFrom(added.body, added.index), [0]);
      }
    }
  });

  test('moveItem takes the group and the level of what it lands above', () {
    const body = '- [ ] a\n- [ ] b\n  - [x] b1\n- [ ] c\n  - [ ] c1';
    expect(
      moveItem(body, 1, before: 0),
      '- [ ] b\n  - [x] b1\n- [ ] a\n- [ ] c\n  - [ ] c1',
    );
    expect(
      moveItem(body, 1, before: 4),
      '- [ ] a\n- [ ] c\n  - [ ] b\n    - [x] b1\n  - [ ] c1',
    );
    expect(
      moveItem(body, 4, before: 0),
      '- [ ] c1\n- [ ] a\n- [ ] b\n  - [x] b1\n- [ ] c',
    );
    expect(
      moveItem(body, 0, before: null),
      '- [ ] b\n  - [x] b1\n- [ ] c\n  - [ ] c1\n- [ ] a',
    );
  });

  test('dropping an item where it was changes nothing, its level '
      'included', () {
    const body = '- [ ] a\n  - [ ] b\n- [x] x\n- [ ] c\n  - [ ] d';
    expect(moveItem(body, 1, before: 3), body);
    expect(moveItem(body, 4, before: null), body);
    expect(moveItem(body, 0, before: 1), body);
  });

  test('ticked items elsewhere stay put', () {
    expect(
      moveItem('- [x] x\n- [ ] a\n- [x] y\n- [ ] b', 3, before: 1),
      '- [x] x\n- [ ] b\n- [ ] a\n- [x] y',
    );
  });

  test('landingBefore reads the row numbers a list reports', () {
    // Rows: a, a1, a2, b, c. Task indexes match, bar the ticked one at 3.
    final run =
        splitForView(
              '- [ ] a\n  - [ ] a1\n  - [ ] a2\n  - [x] a3\n- [ ] b\n- [ ] c',
            ).single
            as ChecklistRun;
    final (b, c) = (4, 5);
    // Among its own sub-items: its old place, or a step past b.
    expect(landingBefore(run, 0, 1, dragged: true), b);
    expect(landingBefore(run, 0, 0, dragged: true), b);
    expect(landingBefore(run, 0, 1, dragged: false), c);
    expect(landingBefore(run, 0, 3, dragged: true), c);
    expect(landingBefore(run, 0, 4, dragged: true), null);
    expect(landingBefore(run, 3, 1, dragged: true), 1);
    expect(landingBefore(run, 4, 0, dragged: false), 0);
  });

  test('landingBefore goes a step past the next item with one sub-item', () {
    final run =
        splitForView('- [ ] a\n  - [ ] a1\n- [ ] b\n- [ ] c').single
            as ChecklistRun;
    expect(landingBefore(run, 0, 1, dragged: false), 3);
    expect(landingBefore(run, 0, 1, dragged: true), 2);
    expect(landingBefore(run, 0, 3, dragged: false), null);
    expect(landingBefore(run, 2, 3, dragged: false), null);
    expect(landingBefore(run, 3, 2, dragged: false), 2);
  });
}

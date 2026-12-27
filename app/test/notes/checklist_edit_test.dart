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
        check('split', splitItem(body, i, task.text, '').body, 1);
        check('indent', indentItem(body, i)?.body, 0);
        check('outdent', outdentItem(body, i)?.body, 0);

        // The item's own depth moves by one, and its group's with it.
        List<int> depthsFrom(String text, int index) {
          final (:run, :at) = findInRun(text, index)!;
          return run.depths.sublist(at, run.groupEnd(at));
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
}

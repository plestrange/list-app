import 'package:flutter_test/flutter_test.dart';
import 'package:lists/notes/markdown_tasks.dart';

void main() {
  test('toggles the second task only', () {
    expect(toggleTask('- [ ] a\n- [ ] b', 1), '- [ ] a\n- [x] b');
  });

  test('unchecks [X] and numbered tasks', () {
    expect(toggleTask('1. [X] a', 0), '1. [ ] a');
    expect(toggleTask('2) [x] a', 0), '2) [ ] a');
  });

  test('handles *, + and indented tasks', () {
    expect(toggleTask('* [ ] a\n  + [ ] b', 1), '* [ ] a\n  + [x] b');
  });

  test('ignores tasks inside fenced code', () {
    expect(
      toggleTask('```\n- [ ] no\n```\n- [ ] yes', 0),
      '```\n- [ ] no\n```\n- [x] yes',
    );
    expect(
      toggleTask('~~~~\n- [ ] no\n~~~\n- [ ] still code\n~~~~\n- [ ] yes', 0),
      '~~~~\n- [ ] no\n~~~\n- [ ] still code\n~~~~\n- [x] yes',
    );
  });

  test('a bracket that is not a list task is not counted', () {
    expect(toggleTask('[ ] plain\n- [ ] task', 0), '[ ] plain\n- [x] task');
    expect(toggleTask('-[ ] tight\n- [ ] task', 0), '-[ ] tight\n- [x] task');
  });

  test('a box with no space or tab after it is not a task (no checkbox is '
      'drawn)', () {
    expect(toggleTask('- [ ]\n- [ ] b', 0), '- [ ]\n- [x] b');
    expect(toggleTask('- [x]milk\n- [ ] b', 0), '- [x]milk\n- [x] b');
    expect(toggleTask('- [ ]\tb', 0), '- [x]\tb');
  });

  test('a task in a blockquote is counted, as it is drawn', () {
    expect(toggleTask('> - [ ] a\n- [ ] b', 0), '> - [x] a\n- [ ] b');
    expect(toggleTask('> > 1. [x] a', 0), '> > 1. [ ] a');
  });

  test('out of range leaves the body alone', () {
    expect(toggleTask('- [ ] a', 1), '- [ ] a');
    expect(toggleTask('- [ ] a', -1), '- [ ] a');
    expect(toggleTask('no tasks', 0), 'no tasks');
  });

  group('scanTasks', () {
    const body =
        '- [ ] eggs\n'
        '- [X] jam\n'
        '> - [ ] quoted\n'
        '```\n- [ ] fake\n```\n'
        '3. [x] numbered';

    test('finds every task with its line, index and state', () {
      final tasks = scanTasks(body);
      expect([for (final t in tasks) t.line], [0, 1, 2, 6]);
      expect([for (final t in tasks) t.index], [0, 1, 2, 3]);
      expect([for (final t in tasks) t.checked], [false, true, false, true]);
      expect([for (final t in tasks) t.quoted], [false, false, true, false]);
      expect(
        [for (final t in tasks) t.text],
        ['eggs', 'jam', 'quoted', 'numbered'],
      );
    });

    test('every scanned index toggles that same line', () {
      final lines = body.split('\n');
      for (final t in scanTasks(body)) {
        final after = toggleTask(body, t.index).split('\n');
        for (var i = 0; i < lines.length; i++) {
          expect(after[i] == lines[i], i != t.line, reason: 'task ${t.index}');
        }
      }
    });
  });

  group('splitForView', () {
    List<String> linesOf(ViewSegment s) => switch (s) {
      MarkdownSegment(:final text) => text.split('\n'),
      ChecklistRun(:final lines) => lines,
    };

    test('text, run, text; the pieces rebuild the body', () {
      const body = '# Shop\nmilk\n- [ ] eggs\n- [x] jam\n\nAfter';
      final parts = splitForView(body);
      expect(parts.length, 3);
      expect((parts[0] as MarkdownSegment).text, '# Shop\nmilk');
      final run = parts[1] as ChecklistRun;
      expect([for (final t in run.items) t.text], ['eggs', 'jam']);
      expect([for (final t in run.items) t.index], [0, 1]);
      expect((parts[2] as MarkdownSegment).text, '\nAfter');
      expect([for (final p in parts) ...linesOf(p)], body.split('\n'));
    });

    test('a quoted task stays in its Markdown segment with its index', () {
      final parts = splitForView('- [ ] a\n> - [ ] q\n- [ ] b');
      expect(parts.length, 3);
      final quoted = parts[1] as MarkdownSegment;
      expect(quoted.text, '> - [ ] q');
      expect(quoted.taskIndexes, [1]);
      expect((parts[2] as ChecklistRun).items.single.index, 2);
    });

    test('indented tasks join the run', () {
      final parts = splitForView('- [ ] a\n  - [x] b\n- [ ] c');
      expect(parts.length, 1);
      expect((parts.single as ChecklistRun).items.length, 3);
    });

    test('a task in fenced code is not a run', () {
      final parts = splitForView('```\n- [ ] no\n```');
      expect(parts.single, isA<MarkdownSegment>());
    });

    test('no tasks gives one Markdown segment equal to the body', () {
      final parts = splitForView('# Title\n\nJust text');
      expect((parts.single as MarkdownSegment).text, '# Title\n\nJust text');
      expect((parts.single as MarkdownSegment).taskIndexes, isEmpty);
    });
  });
}

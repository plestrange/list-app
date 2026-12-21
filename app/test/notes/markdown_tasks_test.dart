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
}

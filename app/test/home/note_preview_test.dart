import 'package:flutter_test/flutter_test.dart';
import 'package:lists/home/note_preview.dart';

void main() {
  test('checklist runs show unticked items then + N checked', () {
    expect(
      notePreview('- [ ] milk\n- [x] eggs\n* [X] jam'),
      '☐ milk\n+ 2 checked',
    );
  });

  test('a run that is all ticked shows only + N checked', () {
    expect(
      notePreview('Shop\n- [x] eggs\n\nAfter'),
      'Shop\n+ 1 checked\n\nAfter',
    );
  });

  test('heading, bullet and quote marks are dropped; numbers kept', () {
    expect(
      notePreview('# Soup\n  - carrot\n+ leek\n> hot\n1. boil'),
      'Soup\ncarrot\nleek\nhot\n1. boil',
    );
  });

  test('blank runs collapse and ends trim', () {
    expect(notePreview('\n\na\n\n\n\nb\n\n'), 'a\n\nb');
  });

  test('empty stays empty', () {
    expect(notePreview(''), '');
  });

  test('a checklist that stays Markdown shows its boxes in place', () {
    expect(notePreview('1. [ ] boil\n2. [x] drain'), '1. ☐ boil\n2. ☑ drain');
  });

  test('sub-items count too; a ticked item with an open one under it '
      'stays', () {
    expect(notePreview('- [ ] Party\n  - [x] cake'), '☐ Party\n+ 1 checked');
    expect(notePreview('- [x] a\n  - [ ] b'), '☑ a\n☐ b');
  });

  test('ticked tasks in fenced code are not counted as checked', () {
    expect(notePreview('```\n- [x] code\n```'), '```\n☑ code\n```');
  });

  test('a box with no list marker is plain text, as in the note view', () {
    expect(notePreview('[ ] maybe'), '[ ] maybe');
    expect(notePreview('[x](https://example.com)'), '[x](https://example.com)');
  });
}

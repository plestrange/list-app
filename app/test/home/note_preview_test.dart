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
}

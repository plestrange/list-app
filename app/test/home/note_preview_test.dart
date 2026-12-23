import 'package:flutter_test/flutter_test.dart';
import 'package:lists/home/note_preview.dart';

void main() {
  test('checkboxes become ☐ and ☑', () {
    expect(
      notePreview('- [ ] milk\n- [x] eggs\n* [X] jam'),
      '☐ milk\n☑ eggs\n☑ jam',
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

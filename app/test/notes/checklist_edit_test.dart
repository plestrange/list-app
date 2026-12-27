import 'package:flutter_test/flutter_test.dart';
import 'package:lists/notes/checklist_edit.dart';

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
}

import 'package:flutter_test/flutter_test.dart';
import 'package:lists/shopping/convert_note.dart';

void main() {
  group('readChecklist', () {
    for (final (what, lines, toBuy, remembered, leftBehind) in [
      (
        'ticked lines are only remembered',
        ['- [ ] milk', '- [x] eggs', '- [X] tea'],
        ['milk'],
        ['eggs', 'tea'],
        0,
      ),
      (
        'headings and text stay behind, blank lines not counted',
        ['# Costco', '', 'call first', '- [ ] milk'],
        ['milk'],
        <String>[],
        2,
      ),
      (
        'the same thing twice is one item, as first written',
        ['- [ ] Red onions', '- [ ] red onion'],
        ['Red onions'],
        <String>[],
        0,
      ),
      (
        'something still to buy is not also a ticked one',
        ['- [x] milk', '- [ ] Milk', '- [x] milk'],
        ['Milk'],
        <String>[],
        0,
      ),
      (
        'a ticked thing twice is remembered once',
        ['- [x] Eggs', '- [x] egg'],
        <String>[],
        ['Eggs'],
        0,
      ),
      (
        'a box without text is nothing',
        ['- [ ]   ', '- [ ] milk'],
        ['milk'],
        <String>[],
        0,
      ),
      (
        'sub-items, numbered and quoted ones count',
        ['- [ ] fruit', '  - [ ] apples', '1. [ ] rice', '> - [ ] salt'],
        ['fruit', 'apples', 'rice', 'salt'],
        <String>[],
        0,
      ),
      (
        'a code block stays behind',
        ['```', '- [ ] no', '```', '- [ ] yes'],
        ['yes'],
        <String>[],
        3,
      ),
      (
        'Windows line ends',
        ['- [ ] milk\r', '- [ ] eggs\r', ''],
        ['milk', 'eggs'],
        <String>[],
        0,
      ),
      ('an empty note', [''], <String>[], <String>[], 0),
    ]) {
      test(what, () {
        final read = readChecklist(lines.join('\n'));
        expect(read.toBuy, toBuy);
        expect(read.remembered, remembered);
        expect(read.leftBehind, leftBehind);
      });
    }
  });
}

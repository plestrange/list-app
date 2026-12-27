import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/notes/raw_checklist.dart';

/// A value from [text], the cursor where it has a `|`.
TextEditingValue _at(String text) {
  final offset = text.indexOf('|');
  return TextEditingValue(
    text: text.replaceFirst('|', ''),
    selection: TextSelection.collapsed(offset: offset),
  );
}

void main() {
  test('startChecklist', () {
    for (final (body, offset, expected) in [
      ('', 0, (body: '- [ ] ', index: 0, cursor: 6)),
      (
        'Plan\nmilk\nAfter',
        7,
        (body: 'Plan\n- [ ] milk\n\nAfter', index: 0, cursor: 15),
      ),
      (
        '- apple\nmilk',
        10,
        (body: '- apple\n\n- [ ] milk', index: 0, cursor: 19),
      ),
      (
        '- apple\nmilk\nAfter',
        10,
        (body: '- apple\n\n- [ ] milk\n\nAfter', index: 0, cursor: 19),
      ),
      (
        '- apple\n- pear',
        14,
        (body: '- apple\n- [ ] pear', index: null, cursor: 18),
      ),
      ('- pear', 6, (body: '- [ ] pear', index: 0, cursor: 10)),
      ('  milk', 6, (body: '- [ ] milk', index: 0, cursor: 10)),
      (
        '- [ ] a\nmilk',
        12,
        (body: '- [ ] a\n- [ ] milk', index: 1, cursor: 18),
      ),
      ('1. boil', 7, (body: '1. [ ] boil', index: null, cursor: 11)),
      ('> hi', 4, (body: '> - [ ] hi', index: null, cursor: 10)),
      ('```\nx\n```', 5, (body: '```\nx\n```', index: null, cursor: 5)),
      ('```\nx\n```', 1, (body: '```\nx\n```', index: null, cursor: 3)),
      ('- [x] a', 7, (body: '- [x] a', index: 0, cursor: 7)),
      (
        'milk\r\nAfter',
        2,
        (body: '- [ ] milk\r\n\nAfter', index: 0, cursor: 10),
      ),
    ]) {
      expect(
        startChecklist(body, offset),
        expected,
        reason: '$body at $offset',
      );
    }
  });

  group('Enter in the raw text', () {
    TextEditingValue enter(String before, {String typed = '\n'}) {
      final old = _at(before);
      final at = old.selection.baseOffset;
      return ChecklistEnterFormatter().formatEditUpdate(
        old,
        TextEditingValue(
          text: old.text.replaceRange(at, at, typed),
          selection: TextSelection.collapsed(offset: at + typed.length),
        ),
      );
    }

    test('starts the next item at the same indent, unticked', () {
      expect(enter('  - [x] a|'), _at('  - [x] a\n  - [ ] |'));
      expect(enter('* [ ] a|\nmore'), _at('* [ ] a\n* [ ] |\nmore'));
    });

    test('on a blank item removes the box', () {
      expect(enter('- [ ] a\n- [ ] |'), _at('- [ ] a\n|'));
      expect(enter('- [ ] a\n  - [ ] |\nmore'), _at('- [ ] a\n|\nmore'));
    });

    test('is a plain new line anywhere else', () {
      for (final (before, after) in [
        ('- [ ] a|b', '- [ ] a\n|b'),
        ('- a|', '- a\n|'),
        ('1. [ ] a|', '1. [ ] a\n|'),
        ('> - [ ] a|', '> - [ ] a\n|'),
        ('```\n- [ ] a|\n```', '```\n- [ ] a\n|\n```'),
      ]) {
        expect(enter(before), _at(after));
      }
      expect(enter('- [ ] a|', typed: '\nb'), _at('- [ ] a\nb|'));
    });
  });
}

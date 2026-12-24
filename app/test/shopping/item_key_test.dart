import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lists/shopping/item_key.dart';

/// The frozen contract: these keys are document IDs on people's lists. Rows may be
/// added, never changed. Also run on Chrome, where strings behave differently.
const _keys = {
  // Case, spaces, plural.
  'Red onions': 'i-red onion',
  '  red \t  ONION ': 'i-red onion',
  'tomatoes': 'i-tomato',
  'Tomato': 'i-tomato',
  'peaches': 'i-peach',
  'radishes': 'i-radish',
  'boxes': 'i-box',
  'berries': 'i-berry',
  'berry': 'i-berry',
  // Both forms meet; the key is never shown.
  'cookies': 'i-cooky',
  'cookie': 'i-cooky',
  'pies': 'i-pie',
  'pie': 'i-pie',
  // The word list.
  'leaves': 'i-leaf',
  'loaves': 'i-loaf',
  'knives': 'i-knife',
  'halves': 'i-half',
  'quiches': 'i-quiche',
  'brioches': 'i-brioche',
  'canoes': 'i-canoe',
  'olives': 'i-olive',
  'chives': 'i-chive',
  // Not plurals, or would clash with another thing.
  'hummus': 'i-hummus',
  'asparagus': 'i-asparagus',
  'glasses': 'i-glasses',
  'glass': 'i-glass',
  'molasses': 'i-molasses',
  'Swiss': 'i-swiss',
  'gas': 'i-gas',
  // Only the last word changes.
  'green beans': 'i-green bean',
  'greens beans': 'i-greens bean',
  // No letter before the s.
  "Lay's": "i-lay's",
  // Some keyboards type a curly apostrophe.
  'Lay\u2019s': "i-lay's",
  // Composed and decomposed accents.
  'cafe\u0301': 'i-caf\u00e9',
  'caf\u00e9': 'i-caf\u00e9',
  'jalape\u00f1os': 'i-jalape\u00f1o',
  // Lowercased differently on the phone and the web.
  '\u0130': 'i-i',
  'I\u0307': 'i-i',
  '\u039f\u0394\u039f\u03a3': 'i-\u03bf\u03b4\u03bf\u03c3',
  '\u03bf\u03b4\u03bf\u03c2': 'i-\u03bf\u03b4\u03bf\u03c3',
  // Escaped into a valid document ID.
  'half/half': 'i-half%2Fhalf',
  '2% milk': 'i-2%25 milk',
  '.': 'i-.',
  '..': 'i-..',
  '__x__': 'i-__x__',
};

void main() {
  for (final MapEntry(key: name, value: key) in _keys.entries) {
    test('the key of "$name"', () => expect(itemKey(name), key));
  }

  test('a long name is cut to 400 bytes on a character boundary', () {
    final long = itemKey('\u00e9' * 300);
    expect(long, 'i-${'\u00e9' * 199}');
    expect(utf8.encode(long).length, 400);
    // An escape is never split.
    expect(itemKey('${'\u00e9' * 198}//'), 'i-${'\u00e9' * 198}');
    // Nor is a character outside the basic plane (4 bytes, two UTF-16 units).
    expect(itemKey('\u{1F34B}' * 150), 'i-${'\u{1F34B}' * 99}');
  });
}

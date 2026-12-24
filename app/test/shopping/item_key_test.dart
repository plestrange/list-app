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
  'quiches': 'i-quich',
  'brioches': 'i-brioch',
  // Trimmed to one stem, so the singular meets the plural.
  'canoes': 'i-cano',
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
  // Apostrophes are dropped, straight or curly.
  "Lay's": 'i-lay',
  'Lay\u2019s': 'i-lay',
  "'": "i-'",
  // So is punctuation at the end, unless there is nothing else.
  'eggs.': 'i-egg',
  'eggs!': 'i-egg',
  'eggs\u2026': 'i-egg',
  // Pasted text: other apostrophes, and characters that don't show.
  'Lay\u2018s': 'i-lay',
  'Lay`s': 'i-lay',
  'Lay\u00b4s': 'i-lay',
  'eggs\u200b': 'i-egg',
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

/// Singular and plural: one item.
const _pairs = [
  ('chili', 'chilies'),
  ('chili', 'chilis'),
  ('chilli', 'chillies'),
  ('shelf', 'shelves'),
  ('bookshelf', 'bookshelves'),
  ('scarf', 'scarves'),
  ('lens', 'lenses'),
  ('brie', 'bries'),
  ('ceviche', 'ceviches'),
  ('quiche', 'quiches'),
  ('mousse', 'mousses'),
  ('axe', 'axes'),
  ('bus', 'buses'),
  ('gas', 'gases'),
  ('citrus', 'citruses'),
  ('canvas', 'canvases'),
  ('thermos', 'thermoses'),
  ('trellis', 'trellises'),
  ('horseshoe', 'horseshoes'),
  ('canoe', 'canoes'),
  ('shoe', 'shoes'),
  ('headache', 'headaches'),
  ('cheese', 'cheeses'),
  ('hose', 'hoses'),
  ('fuse', 'fuses'),
  ('pie', 'pies'),
  ('bell pepper', 'bell peppers'),
  ('wine glass', 'wine glasses'),
  ('2x4', '2x4s'),
  ("M&M's", 'M&Ms'),
  ("Lay's", 'Lays'),
  ("Reese's", 'Reeses'),
  ('TV', 'TVs'),
  ('CD', 'CDs'),
  ('menu', 'menus'),
  ('yuzu', 'yuzus'),
  ('quiz', 'quizzes'),
  ('meatloaf', 'meatloaves'),
  ('pocketknife', 'pocketknives'),
  ('penknife', 'penknives'),
  ('jackknife', 'jackknives'),
  ('tofu', 'tofus'),
  ('tiramisu', 'tiramisus'),
  ('tutu', 'tutus'),
  ('clematis', 'clematises'),
  ('amaryllis', 'amaryllises'),
  ('mouse', 'mice'),
  ('AA', 'AAs'),
  ('PJ', 'PJs'),
];

/// Different things: two items.
const _apart = [
  ('pepper', 'peppers'),
  ('glass', 'glasses'),
  ('mint', 'mints'),
  ('valve', 'half'),
  ('mousse', 'mouse'),
  ('base', 'bass'),
  ('cloth', 'clothes'),
];

void main() {
  for (final (a, b) in _pairs) {
    test('"$a" and "$b" are one item', () => expect(itemKey(a), itemKey(b)));
  }
  for (final (a, b) in _apart) {
    test('"$a" and "$b" are two items', () {
      expect(itemKey(a), isNot(itemKey(b)));
    });
  }

  test('names that never merge with their singular or plural', () {
    for (final name in [
      'pepper',
      ' Peppers ',
      'glass',
      'Glasses',
      'mint',
      'mints',
    ]) {
      expect(isOwnItem(name), isTrue, reason: name);
    }
    expect(isOwnItem('bell peppers'), isFalse);
    expect(isOwnItem('wine glasses'), isFalse);
    expect(isOwnItem('onions'), isFalse);
  });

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

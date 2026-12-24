// Asset loading never completes under `flutter test --platform chrome`, and
// the file's contents are the same everywhere, so this runs on the VM.
@TestOn('vm')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:lists/shopping/aisle_rules.dart';

// Runs over the shipped file, so a bad one-line edit to it fails CI.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AisleRules rules;
  setUpAll(() async => rules = await AisleRules.load());

  test('keys and names are the starter set, in order', () {
    expect(
      [for (final a in rules.aisles) (a.key, a.name)],
      [
        ('produce', 'Produce'),
        ('meat-seafood', 'Meat & seafood'),
        ('dairy-eggs', 'Dairy & eggs'),
        ('bakery', 'Bakery'),
        ('frozen', 'Frozen'),
        ('pantry', 'Pantry'),
        ('snacks', 'Snacks'),
        ('beverages', 'Beverages'),
        ('household', 'Household'),
        ('personal-care', 'Personal care'),
      ],
    );
  });

  test('every aisle has at least 20 phrases', () {
    for (final a in rules.aisles) {
      expect(a.phrases.length, greaterThanOrEqualTo(20), reason: a.key);
    }
  });

  test('no phrase is in two aisles', () {
    final clashes = <String>[];
    final all = [
      for (final a in rules.aisles)
        for (final p in a.phrases) (a.key, p),
    ];
    for (var i = 0; i < all.length; i++) {
      for (var j = i + 1; j < all.length; j++) {
        final (ka, pa) = all[i];
        final (kb, pb) = all[j];
        if (ka != kb && sameName(pa, pb)) {
          clashes.add('"$pa" ($ka) and "$pb" ($kb)');
        }
      }
    }
    expect(clashes, isEmpty);
  });

  test('phrases are trimmed and unique within their aisle', () {
    final problems = <String>[];
    for (final a in rules.aisles) {
      for (var i = 0; i < a.phrases.length; i++) {
        final p = a.phrases[i];
        if (p != p.trim()) problems.add('"$p" (${a.key}) has spaces');
        for (var j = i + 1; j < a.phrases.length; j++) {
          if (sameName(p, a.phrases[j])) {
            problems.add('"$p" and "${a.phrases[j]}" (${a.key})');
          }
        }
      }
    }
    expect(problems, isEmpty);
  });

  test('spot checks', () {
    const expected = {
      'bananas': 'produce',
      'red onions': 'produce',
      'Onion, yellow': 'produce',
      'cilantro': 'produce',
      'baby spinach': 'produce',
      'onion powder': 'pantry',
      'olive oil': 'pantry',
      'rice': 'pantry',
      'milk': 'dairy-eggs',
      'eggs': 'dairy-eggs',
      'cheddar cheese': 'dairy-eggs',
      'chicken thighs': 'meat-seafood',
      'salmon': 'meat-seafood',
      'sourdough bread': 'bakery',
      'bagels': 'bakery',
      'frozen peas': 'frozen',
      'ice cream': 'frozen',
      'potato chips': 'snacks',
      'crackers': 'snacks',
      'sparkling water': 'beverages',
      'coffee': 'beverages',
      'paper towels': 'household',
      'dish soap': 'household',
      'toothpaste': 'personal-care',
      'shampoo': 'personal-care',
      // Fresh peppers are produce; the spice is pantry (review round 1).
      'red peppers': 'produce',
      'jalapeño peppers': 'produce',
      'black pepper': 'pantry',
      'salt and pepper': 'pantry',
      'Salt & Pepper': 'pantry',
      'ground pepper': 'pantry',
      'red pepper flakes': 'pantry',
      'lemon pepper': 'pantry',
      // Frozen and canned versions of fresh foods (review round 1).
      'frozen broccoli': 'frozen',
      'frozen strawberries': 'frozen',
      'frozen chicken nuggets': 'frozen',
      'cheese pizza': 'frozen',
      'canned corn': 'pantry',
      'canned tuna': 'pantry',
      // A bare "pepper" is the spice; "frozen" and "canned" decide (owner).
      'pepper': 'pantry',
      'Pepper': 'pantry',
      'peppers': 'produce',
      'bell pepper': 'produce',
      'red pepper': 'produce',
      'frozen mango chunks': 'frozen',
      'frozen orange juice': 'frozen',
      'Peas, frozen': 'frozen',
      'canned peaches': 'pantry',
      'canned chicken': 'pantry',
      // Flavour words need no rule: the rightmost match wins.
      'strawberry yogurt': 'dairy-eggs',
      'tomato soup': 'pantry',
      'tomato paste': 'pantry',
      'Dr Pepper': 'beverages',
      'ginger ale': 'beverages',
      'hash browns': 'frozen',
      'egg rolls': 'frozen',
      'whipping cream': 'dairy-eggs',
      'hand cream': 'personal-care',
      'shaving cream': 'personal-care',
      'half&half': 'dairy-eggs',
      "M & M's": 'snacks',
      'lemon juice': 'pantry',
    };
    expected.forEach((name, key) {
      expect(rules.match(name), key, reason: name);
    });
  });
}

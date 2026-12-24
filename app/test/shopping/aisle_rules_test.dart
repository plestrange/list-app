import 'package:flutter_test/flutter_test.dart';
import 'package:lists/shopping/aisle_rules.dart';

Map<String, Object?> _file(List<Map<String, Object?>> aisles) => {
  'version': 1,
  'aisles': aisles,
};

void main() {
  final fixture = _file([
    {
      'key': 'produce',
      'name': 'Produce',
      'phrases': [
        'onion',
        'apples',
        'grape',
        'berry',
        'tomatoes',
        'peach',
        'corn',
        'jalapeños',
        'strawberries',
      ],
    },
    {
      'key': 'meat-seafood',
      'name': 'Meat & seafood',
      'phrases': ['ground beef', 'corned beef'],
    },
    {
      'key': 'dairy-eggs',
      'name': 'Dairy & eggs',
      'phrases': ['crème fraîche', 'half and half', 'milk', 'yogurt'],
    },
    {
      'key': 'pantry',
      'name': 'Pantry',
      'phrases': ['onion powder', 'bay leaf'],
    },
    {
      'key': 'snacks',
      'name': 'Snacks',
      'phrases': ['cookies', "M&M's", 'chips'],
    },
    {
      'key': 'beverages',
      'name': 'Beverages',
      'phrases': ['juice'],
    },
  ]);
  final rules = AisleRules.fromJson(fixture);

  test('ignores case and plurals', () {
    expect(rules.match('Red Onions'), 'produce');
    expect(rules.match('ONION'), 'produce');
  });

  test('looks at words, not order or commas', () {
    expect(rules.match('Onion, yellow'), 'produce');
  });

  test('the longest rule wins', () {
    expect(rules.match('onion powder'), 'pantry');
    expect(rules.match('corned beef'), 'meat-seafood');
    // A shorter phrase further right still loses to a longer one.
    expect(rules.match('onion powder cookies'), 'pantry');
  });

  test('plural endings', () {
    expect(rules.match('berries'), 'produce');
    expect(rules.match('tomatoes'), 'produce');
    expect(rules.match('peaches'), 'produce');
    expect(rules.match('cookie'), 'snacks');
    expect(rules.match('apple'), 'produce');
    expect(rules.match('bay leaves'), 'pantry');
  });

  test("a word inside another word doesn't match", () {
    expect(rules.match('grapefruit'), isNull);
  });

  test('accents are ignored', () {
    expect(rules.match('jalapeno'), 'produce');
    expect(rules.match('Jalapeños'), 'produce');
    expect(rules.match('creme fraiche'), 'dairy-eggs');
    expect(rules.match('jalapen\u0303os'), 'produce');
  });

  test('punctuation and quantities', () {
    expect(rules.match('2 lbs ground beef'), 'meat-seafood');
    expect(rules.match('half-and-half'), 'dairy-eggs');
    expect(rules.match('M&Ms'), 'snacks');
    expect(rules.match('m&m'), 'snacks');
    expect(rules.match('Half & Half'), 'dairy-eggs');
  });

  test('between equal-length rules, the rightmost wins', () {
    expect(rules.match('apple juice'), 'beverages');
    expect(rules.match('strawberry yogurt'), 'dairy-eggs');
    expect(rules.match('tortilla chips'), 'snacks');
  });

  test('no match', () {
    expect(rules.match('lumber'), isNull);
    expect(rules.match(''), isNull);
    expect(rules.match('   '), isNull);
  });

  test('catalog keeps phrases as written, in order', () {
    expect(rules.catalog.first, (phrase: 'onion', aisleKey: 'produce'));
    expect(rules.catalog, contains((phrase: "M&M's", aisleKey: 'snacks')));
    final total = rules.aisles.fold(0, (n, a) => n + a.phrases.length);
    expect(rules.catalog.length, total);
  });

  test('aisles keep file order and can be looked up by key', () {
    expect(rules.aisles.first.key, 'produce');
    expect(rules.aisle('pantry')?.name, 'Pantry');
    expect(rules.aisle('lumber'), isNull);
  });

  test('rejects a bad file', () {
    Map<String, Object?> aisle(String key, Object? phrases) => {
      'key': key,
      'name': key,
      'phrases': phrases,
    };
    for (final bad in [
      _file([
        aisle('a', ['x']),
        aisle('a', ['y']),
      ]),
      _file([
        aisle('a', ['--']),
      ]),
      _file([
        aisle('a', ['x', 3]),
      ]),
      _file([aisle('a', 'x')]),
    ]) {
      expect(() => AisleRules.fromJson(bad), throwsFormatException);
    }
  });

  test('same phrase in two aisles: the first aisle wins', () {
    final twice = AisleRules.fromJson(
      _file([
        {
          'key': 'produce',
          'name': 'Produce',
          'phrases': ['corn'],
        },
        {
          'key': 'snacks',
          'name': 'Snacks',
          'phrases': ['corn'],
        },
      ]),
    );
    expect(twice.match('corn'), 'produce');
  });

  test('sameWord follows the plural rule', () {
    expect(sameWord('berries', 'berry'), isTrue);
    expect(sameWord('glass', 'glas'), isFalse);
    expect(sameWord('grape', 'grapefruit'), isFalse);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/shopping_models.dart';
import 'package:lists/shopping/aisle_rules.dart';
import 'package:lists/shopping/item_key.dart';
import 'package:lists/shopping/suggestions.dart';

RememberedItem _item(
  String name, [
  String? aisleId,
  List<String> storeIds = const [],
]) => RememberedItem(
  key: itemKey(name),
  name: name,
  aisleId: aisleId,
  lastUsed: null,
  storeIds: storeIds,
);

ShoppingEntry _entry(String name, {bool checked = false}) => ShoppingEntry(
  id: name,
  name: name,
  aisleId: '',
  note: '',
  checked: checked,
  checkedAt: null,
  position: 0,
  addedBy: 'u1',
  checkedBy: checked ? 'u1' : '',
  createdAt: null,
);

void main() {
  final rules = AisleRules.fromJson({
    'aisles': [
      {
        'key': 'produce',
        'name': 'Produce',
        'phrases': ['onions', 'tomatoes', 'peppers', 'jalapeños', 'lemons'],
      },
      {
        'key': 'pantry',
        'name': 'Pantry',
        'exact': ['pepper'],
        'phrases': ['onion powder', 'rice'],
      },
      {
        'key': 'snacks',
        'name': 'Snacks',
        'phrases': ['chips'],
      },
    ],
  });
  // Produce is renamed; Snacks isn't on this list.
  const aisles = [
    Aisle(id: 'a1', name: 'Veg', ruleAisle: 'produce'),
    Aisle(id: 'a2', name: 'Pantry', ruleAisle: 'pantry'),
    Aisle(id: 'a3', name: 'Mine', ruleAisle: null),
  ];

  group('storeIdsFor', () {
    test("gives the exact item's tags, deleted stores included", () {
      expect(
        storeIdsFor('Milk', [
          _item('milk', null, ['s1', 'gone']),
        ]),
        ['s1', 'gone'],
      );
      expect(storeIdsFor('milk', []), isEmpty);
    });
    test('a plural the key misses still finds the tags', () {
      expect(
        storeIdsFor('wives', [
          _item('wife', null, ['s1']),
          _item('wifes', null, ['s2']),
        ]),
        ['s1'],
      );
    });
    test('an exact item without tags means any store', () {
      expect(
        storeIdsFor('wives', [
          _item('wife', null, ['s1']),
          _item('wives'),
        ]),
        isEmpty,
      );
    });
    test('pepper and peppers keep their own tags', () {
      final pepper = _item('pepper', null, ['s1']);
      expect(storeIdsFor('peppers', [pepper]), isEmpty);
      expect(storeIdsFor('pepper', [pepper]), ['s1']);
    });
  });

  group('aisleFor', () {
    String aisle(
      String name, [
      List<RememberedItem> remembered = const [],
      AisleRules? using,
    ]) => aisleFor(
      name,
      remembered: remembered,
      aisles: aisles,
      rules: using ?? rules,
    );

    test('a remembered choice beats a rule', () {
      expect(aisle('Onion', [_item('onions', 'a3')]), 'a3');
    });
    test('choosing Other is remembered too', () {
      expect(aisle('onions', [_item('onions', '')]), '');
    });
    test('never chosen: the rules decide, through a rename', () {
      expect(aisle('onions', [_item('onions')]), 'a1');
      expect(aisle('red onions'), 'a1');
    });
    test('a remembered aisle that is gone: the rules decide', () {
      expect(aisle('onions', [_item('onions', 'gone')]), 'a1');
      expect(aisle('screws', [_item('screws', 'gone')]), '');
    });
    test('a rule whose aisle is not on the list means Other', () {
      expect(aisle('chips'), '');
    });
    test('no rule, or no rules at all, means Other', () {
      expect(aisle('screws'), '');
      expect(
        aisleFor('onions', remembered: [], aisles: aisles, rules: null),
        '',
      );
    });

    test('a plural the key misses still finds the choice', () {
      expect(itemKey('wives'), isNot(itemKey('wife')));
      expect(aisle('wives', [_item('wife', 'a3')]), 'a3');
      // The newest first.
      expect(aisle('wives', [_item('wife', 'a2'), _item('wifes', 'a3')]), 'a2');
      // An unchosen one doesn't hide it.
      expect(aisle('wives', [_item('wives'), _item('wife', 'a3')]), 'a3');
    });
    test('the exact item beats a looser match', () {
      expect(aisle('wives', [_item('wife', 'a3'), _item('wives', 'a2')]), 'a2');
    });
    test('pepper and peppers, glass and glasses never share a choice', () {
      expect(aisle('peppers', [_item('pepper', 'a3')]), 'a1');
      expect(aisle('pepper', [_item('peppers', 'a3')]), 'a2');
      expect(aisle('glasses', [_item('glass', 'a3')]), '');
      expect(aisle('glass', [_item('glasses', 'a3')]), '');
    });
  });

  group('suggest', () {
    List<Suggestion> run(
      String query, {
      List<RememberedItem> remembered = const [],
      List<ShoppingEntry> entries = const [],
      int limit = 8,
    }) => suggest(
      query,
      remembered: remembered,
      entries: entries,
      aisles: aisles,
      rules: rules,
      limit: limit,
    );
    List<String> names(List<Suggestion> s) => [for (final x in s) x.name];

    test('nothing typed, nothing suggested', () {
      expect(run('  ', remembered: [_item('Milk')]), isEmpty);
      expect(run('!', remembered: [_item('Milk')]), isEmpty);
    });
    test('typing finds the start of any word', () {
      expect(names(run('on', remembered: [_item('Red onions')])), [
        'Red onions',
        'onions',
        'onion powder',
      ]);
      expect(names(run('red on', remembered: [_item('Red onions')])), [
        'Red onions',
      ]);
    });
    test('plurals and accents do not matter', () {
      expect(names(run('tomatoes', remembered: [_item('Tomato')])), ['Tomato']);
      expect(names(run('jalapeno')), ['jalapeños']);
    });
    test('remembered items first, in the order given, then the catalog', () {
      final s = run('r', remembered: [_item('Rags'), _item('Red onions')]);
      expect(names(s), ['Rags', 'Red onions', 'rice']);
    });
    test('a remembered item is not repeated from the catalog', () {
      expect(names(run('rice', remembered: [_item('Rice')])), ['Rice']);
    });
    test('pepper and peppers are both offered', () {
      final s = run('pepper', remembered: [_item('Peppers')]);
      expect(names(s), ['Peppers', 'pepper']);
      expect([for (final x in s) x.aisleId], ['a1', 'a2']);
    });
    test('each carries its aisle', () {
      final s = run('onion', remembered: [_item('Onion', 'a3')]);
      expect([for (final x in s) x.aisleId], ['a3', 'a2']);
    });
    test('only something still to buy is on the list', () {
      final s = run(
        'r',
        remembered: [_item('Rags'), _item('Red onions')],
        entries: [_entry('red onion'), _entry('Rags', checked: true)],
      );
      expect([for (final x in s) x.onList], [false, true, false]);
    });
    test('never more than the limit', () {
      final many = [for (var i = 0; i < 20; i++) _item('rag $i')];
      expect(run('rag', remembered: many), hasLength(8));
      expect(run('rag', remembered: many, limit: 3), hasLength(3));
    });
    test('works without rules', () {
      final s = suggest(
        'r',
        remembered: [_item('Rice')],
        entries: [],
        aisles: aisles,
        rules: null,
      );
      expect(names(s), ['Rice']);
    });
  });
}

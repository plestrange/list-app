import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/models.dart';
import 'package:lists/data/shopping_models.dart';
import 'package:lists/shopping/list_sections.dart';

Page _page(
  List<String> order, [
  Map<String, List<String>> storeOrders = const {},
]) => Page(
  id: 'l',
  kind: PageKind.shopping,
  title: '',
  ownerUid: 'u1',
  sharedWith: const [],
  folderPos: const {},
  newFor: const [],
  body: '',
  saveId: '',
  lastSaveBy: const {},
  createdAt: null,
  updatedAt: null,
  deletedAt: null,
  inTrash: false,
  defaultAisleOrder: order,
  storeAisleOrders: storeOrders,
);

ShoppingEntry _entry(
  String name,
  String aisleId, {
  String? id,
  double position = 0,
  bool checked = false,
}) => ShoppingEntry(
  id: id ?? name,
  name: name,
  aisleId: aisleId,
  note: '',
  checked: checked,
  checkedAt: null,
  position: position,
  addedBy: '',
  checkedBy: '',
  createdAt: null,
);

Aisle _aisle(String id, String name) =>
    Aisle(id: id, name: name, ruleAisle: null);

void main() {
  /// Each section as "aisle: entry IDs".
  List<String> shown(List<ListSection> sections) => [
    for (final s in sections)
      '${s.aisle?.name ?? 'Other'}: '
          '${[for (final e in s.entries) e.id].join(', ')}',
  ];

  test("aisles follow the page's order, unlisted ones after it by name", () {
    final aisles = [
      _aisle('a', 'Apples'),
      _aisle('z', 'Zebra'),
      _aisle('m', 'mango'),
      _aisle('b', 'Bread'),
    ];
    final s = sectionsOf(_page(['b', 'gone', 'a']), aisles, [
      for (final a in aisles) _entry(a.id, a.id),
    ]);
    expect(shown(s), ['Bread: b', 'Apples: a', 'mango: m', 'Zebra: z']);
  });

  test('aisles missing from the order come in the order they were added', () {
    Aisle added(String id, DateTime? at) =>
        Aisle(id: id, name: id, ruleAisle: null, createdAt: at);
    final shown = orderedAisles(
      ['b'],
      [
        added('Mango', null), // still waiting for the server's time
        added('Apples', DateTime(2026, 1, 2)),
        added('Zebra', DateTime(2026)),
        added('b', DateTime(2026, 1, 3)),
      ],
    );
    expect([for (final a in shown) a.id], ['b', 'Zebra', 'Apples', 'Mango']);
  });

  test("uses the store's own aisle order, else the list's", () {
    final page = _page(
      ['a', 'b'],
      {
        's1': ['b', 'a'],
      },
    );
    List<String> at(String? storeId) => shown(
      sectionsOf(
        page,
        [_aisle('a', 'A'), _aisle('b', 'B')],
        [_entry('x', 'a'), _entry('y', 'b')],
        storeId: storeId,
      ),
    );
    expect(at('s1'), ['B: y', 'A: x']);
    expect(at('s2'), ['A: x', 'B: y']);
    expect(at(null), ['A: x', 'B: y']);
  });

  test('reorderAisles moves one aisle, and IDs not shown keep their place', () {
    List<String> move(String order, String shown, int from, int to) =>
        reorderAisles(
          order.split(' ').where((id) => id.isNotEmpty).toList(),
          [for (final id in shown.split(' ')) _aisle(id, id)],
          from,
          to,
        );
    expect(move('a b c', 'a b c', 2, 0), ['c', 'a', 'b']);
    expect(move('a gone b c', 'a b c', 2, 0), ['c', 'gone', 'a', 'b']);
    expect(move('a', 'a x', 1, 0), ['x', 'a'], reason: 'x was not in it');
    expect(move('', 'a b', 0, 1), ['b', 'a']);
    expect(move('a a b', 'a b', 1, 0), ['b', 'a'], reason: 'a was in twice');
  });

  test('empty aisles are left out; Other is last, with unknown aisles', () {
    final s = sectionsOf(
      _page(['a', 'b']),
      [_aisle('a', 'A'), _aisle('b', 'B')],
      [_entry('x', ''), _entry('y', 'gone'), _entry('z', 'b')],
    );
    expect(shown(s), ['B: z', 'Other: x, y']);
  });

  test('checked entries are left out', () {
    final s = sectionsOf(
      _page(['a']),
      [_aisle('a', 'A')],
      [_entry('x', 'a', checked: true), _entry('y', '', checked: true)],
    );
    expect(s, isEmpty);
  });

  test('alphabetical within an aisle, ignoring case and accents', () {
    final s = sectionsOf(
      _page(['a']),
      [_aisle('a', 'A')],
      [
        _entry('milk', 'a', position: 1),
        _entry('Eggs', 'a', position: 2),
        _entry('Éclairs', 'a', position: 3),
        _entry('apples', 'a', position: 4),
      ],
    );
    expect(shown(s), ['A: apples, Éclairs, Eggs, milk']);
  });

  test('the same name twice is ordered by ID', () {
    final two = [_entry('milk', '', id: '2'), _entry('Milk', '', id: '1')];
    for (final entries in [two, two.reversed.toList()]) {
      expect(shown(sectionsOf(_page([]), [], entries)), ['Other: 1, 2']);
    }
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/models.dart';
import 'package:lists/data/shopping_models.dart';
import 'package:lists/home/list_preview.dart';

const _page = Page(
  id: 'p',
  kind: PageKind.shopping,
  title: 'Groceries',
  ownerUid: 'u',
  sharedWith: [],
  folderPos: {},
  newFor: [],
  body: '',
  saveId: '',
  lastSaveBy: {},
  createdAt: null,
  updatedAt: null,
  deletedAt: null,
  inTrash: false,
  defaultAisleOrder: ['z', 'a'],
);

const _aisles = [
  Aisle(id: 'a', name: 'Apples', ruleAisle: null),
  Aisle(id: 'z', name: 'Zebras', ruleAisle: null),
];

ShoppingEntry _entry(String name, {String aisle = '', bool checked = false}) =>
    ShoppingEntry(
      id: name,
      name: name,
      aisleId: aisle,
      note: '',
      checked: checked,
      checkedAt: null,
      position: 0,
      addedBy: '',
      checkedBy: '',
      createdAt: null,
    );

void main() {
  (List<String>, int) preview(List<ShoppingEntry> entries) {
    final (:names, :more) = listPreview(_page, _aisles, entries);
    return (names, more);
  }

  test('six items all show', () {
    final (names, more) = preview([
      for (final n in 'abcdef'.split('')) _entry(n),
    ]);
    expect(names, hasLength(6));
    expect(more, 0);
  });

  test('of seven, five show, and checked ones never count', () {
    final (names, more) = preview([
      for (final n in 'abcdefg'.split('')) _entry(n),
      _entry('0', checked: true),
    ]);
    expect(names, ['a', 'b', 'c', 'd', 'e']);
    expect(more, 2);
  });

  test("in the aisles' order, then Other, alphabetical within each", () {
    final (names, _) = preview([
      _entry('b'),
      _entry('a'),
      _entry('d', aisle: 'a'),
      _entry('f', aisle: 'z'),
      _entry('e', aisle: 'z'),
    ]);
    expect(names, ['e', 'f', 'd', 'a', 'b']);
  });
}

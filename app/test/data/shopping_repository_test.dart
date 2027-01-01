import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/models.dart';
import 'package:lists/data/pending_deletes.dart';
import 'package:lists/data/shopping_models.dart';
import 'package:lists/data/shopping_repository.dart';
import 'package:lists/shopping/aisle_rules.dart';

const uid = 'u1';
const list = 'l1';
const _entries = 'pages/$list/shoppingEntries';
const _remembered = 'pages/$list/rememberedItems';

/// Exactly what the rules accept on an unchecked entry.
const _entryKeys = {
  'name',
  'aisleId',
  'note',
  'checked',
  'position',
  'addedBy',
  'checkedBy',
  'createdAt',
  'updatedAt',
};

/// Records how many documents each batch writes, and to which collections.
class _CountedBatches extends FakeFirebaseFirestore {
  final batches = <List<String>>[];

  @override
  WriteBatch batch() {
    final paths = <String>[];
    batches.add(paths);
    return _CountedBatch(super.batch(), paths);
  }
}

class _CountedBatch implements WriteBatch {
  _CountedBatch(this._batch, this._paths);

  final WriteBatch _batch;
  final List<String> _paths;

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    _paths.add(document.parent.id);
    _batch.set(document, data, options);
  }

  @override
  Future<void> commit() => _batch.commit();

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Refuses a batch that makes a page already shared, as the rules do when one of its
/// people has left the household.
class _RefusesShared extends FakeFirebaseFirestore {
  @override
  WriteBatch batch() => _RefusingBatch(super.batch());
}

class _RefusingBatch implements WriteBatch {
  _RefusingBatch(this._batch);

  final WriteBatch _batch;
  bool _refused = false;

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    if (data case {'sharedWith': List(isNotEmpty: true)}) _refused = true;
    _batch.set(document, data, options);
  }

  @override
  Future<void> commit() async {
    if (_refused) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
    }
    await _batch.commit();
  }

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakeFirebaseFirestore db;
  late PendingDeletes pending;
  late ShoppingRepository repo;

  setUp(() {
    db = FakeFirebaseFirestore();
    pending = PendingDeletes();
    repo = ShoppingRepository(db, pending: pending);
  });

  Future<Map<String, Object?>?> data(String path) async {
    await pumpEventQueue();
    return (await db.doc(path).get()).data();
  }

  Future<ShoppingEntry> entry(String id) async =>
      (await repo.watchEntries(list).first).singleWhere((e) => e.id == id);

  group('createList', () {
    const placement = Placement(folderId: 'f1', position: 2048);

    test('writes the page and its starter aisles, in order', () async {
      final id = repo.createList(
        uid,
        placement: placement,
        title: 'Grocery',
        starterAisles: const [
          RuleAisle(key: 'produce', name: 'Produce', phrases: []),
          RuleAisle(key: 'dairy-eggs', name: 'Dairy & eggs', phrases: []),
        ],
      );
      final page = (await data('pages/$id'))!;
      // Exactly the fields the rules accept.
      expect(page.keys.toSet(), {
        'kind',
        'title',
        'ownerUid',
        'sharedWith',
        'folderPos',
        'newFor',
        'defaultAisleOrder',
        'createdAt',
        'updatedAt',
      });
      expect(page['kind'], 'shopping');
      expect(page['title'], 'Grocery');
      expect(page['ownerUid'], uid);
      expect(page['folderPos'], {
        uid: {'folderId': 'f1', 'position': 2048},
      });
      final order = Page.fromSnapshot(await db.doc('pages/$id').get())
          .defaultAisleOrder;
      final aisles = {
        for (final a in await repo.watchAisles(id).first) a.id: a,
      };
      expect(aisles, hasLength(2));
      expect(
        [for (final a in order) (aisles[a]!.name, aisles[a]!.ruleAisle)],
        [('Produce', 'produce'), ('Dairy & eggs', 'dairy-eggs')],
      );
      expect((await data('pages/$id/aisles/${order.first}'))!.keys.toSet(), {
        'name',
        'ruleAisle',
        'createdAt',
        'updatedAt',
      });
    });

    const aisles = [
      RuleAisle(key: 'produce', name: 'Produce', phrases: []),
      RuleAisle(key: 'dairy-eggs', name: 'Dairy & eggs', phrases: []),
      RuleAisle(key: 'pantry', name: 'Pantry', phrases: []),
    ];

    test("with items puts each in its rule's aisle", () async {
      final id = repo.createList(
        uid,
        placement: placement,
        starterAisles: aisles,
        toBuy: const [
          (name: 'milk', ruleAisle: 'dairy-eggs'),
          (name: 'rags', ruleAisle: null),
        ],
        remembered: const ['eggs'],
      );
      await pumpEventQueue();
      final dairy = (await repo.watchAisles(id).first).singleWhere(
        (a) => a.ruleAisle == 'dairy-eggs',
      );
      final entries = await repo.watchEntries(id).first;
      expect(
        {for (final e in entries) e.name: e.aisleId},
        {'milk': dairy.id, 'rags': ''},
      );
      for (final e in entries) {
        final written = (await data('pages/$id/shoppingEntries/${e.id}'))!;
        expect(written.keys.toSet(), _entryKeys);
        expect((written['checked'], written['addedBy']), (false, uid));
      }
      final remembered = await db.collection('pages/$id/rememberedItems').get();
      expect([
        for (final d in remembered.docs) d['name'],
      ], unorderedEquals(['milk', 'rags', 'eggs']));
      for (final d in remembered.docs) {
        expect(d.data().keys.toSet(), {'name', 'lastUsed'});
      }
    });

    test("a rule aisle the list doesn't have means Other", () async {
      final id = repo.createList(
        uid,
        placement: placement,
        toBuy: const [(name: 'milk', ruleAisle: 'dairy-eggs')],
      );
      await pumpEventQueue();
      expect((await repo.watchEntries(id).first).single.aisleId, '');
    });

    test('450 items all arrive, in batches of at most 200', () async {
      final counted = _CountedBatches();
      final id = ShoppingRepository(counted).createList(
        uid,
        placement: placement,
        starterAisles: aisles,
        toBuy: [
          for (var i = 0; i < 450; i++) (name: 'item $i', ruleAisle: null),
        ],
      );
      await pumpEventQueue();
      expect([for (final b in counted.batches) b.length], [200, 200, 54]);
      expect(counted.batches.first.take(4), [
        'pages',
        'aisles',
        'aisles',
        'aisles',
      ]);
      final page = counted.doc('pages/$id');
      for (final name in ['shoppingEntries', 'rememberedItems']) {
        final docs = (await page.collection(name).get()).docs;
        expect({for (final d in docs) d['name']}, hasLength(450), reason: name);
      }
    });

    test('with no starter aisles has none', () async {
      final id = repo.createList(uid, placement: placement);
      expect((await data('pages/$id'))!['defaultAisleOrder'], isEmpty);
      expect(await repo.watchAisles(id).first, isEmpty);
    });
  });

  group('addEntry', () {
    test('writes the entry and remembers the name, not the aisle', () async {
      final id = repo.addEntry(
        list,
        uid,
        name: '  Red onions ',
        position: 1024,
        aisleId: 'a1',
        note: '2 lb',
      );
      final d = (await data('$_entries/$id'))!;
      expect(d.keys.toSet(), _entryKeys);
      expect(d['name'], 'Red onions');
      expect(d['aisleId'], 'a1');
      expect(d['note'], '2 lb');
      expect(d['checked'], false);
      expect(d['position'], 1024);
      expect(d['addedBy'], uid);
      expect(d['checkedBy'], '');
      final r = (await data('$_remembered/i-red onion'))!;
      expect(r.keys.toSet(), {'name', 'lastUsed'});
      expect(r['name'], 'Red onions');
    });

    test('again keeps the remembered aisle and makes a second entry', () async {
      final first = repo.addEntry(list, uid, name: 'Milk', position: 1024);
      await pumpEventQueue();
      repo.setEntryAisle(list, await entry(first), 'a1', position: 1024);
      await pumpEventQueue();
      final second = repo.addEntry(list, uid, name: 'milk', position: 2048);
      expect(second, isNot(first));
      expect((await data('$_remembered/i-milk'))!['aisleId'], 'a1');
      expect(await repo.watchEntries(list).first, hasLength(2));
      expect(await repo.watchRememberedItems(list).first, hasLength(1));
    });

    test("doesn't wait for the server, and counts as pending until its writes "
        'land', () async {
      final id = repo.addEntry(list, uid, name: 'Milk', position: 1024);
      expect(id, isNotEmpty);
      expect(pending.any, isTrue);
      await pumpEventQueue();
      expect(pending.any, isFalse);
    });

    test('with a blank name throws and writes nothing', () async {
      expect(
        () => repo.addEntry(list, uid, name: '  ', position: 1),
        throwsArgumentError,
      );
      expect(() => repo.renameEntry(list, 'e', ' '), throwsArgumentError);
      await pumpEventQueue();
      expect((await db.collection(_entries).get()).docs, isEmpty);
      expect((await db.collection(_remembered).get()).docs, isEmpty);
    });
  });

  group('store tags', () {
    Future<Object?> entryTags(String id) async =>
        (await data('$_entries/$id'))!['storeIds'];
    Future<Object?> rememberedTags([String key = 'i-milk']) async =>
        (await data('$_remembered/$key'))!['storeIds'];

    /// An entry and its remembered item as the database holds them.
    Future<ShoppingEntry> seedMilk(List<String> storeIds) async {
      await db.doc('$_entries/e').set({'name': 'Milk', 'storeIds': storeIds});
      await db.doc('$_remembered/i-milk').set({
        'name': 'Milk',
        'aisleId': 'a1',
        'storeIds': storeIds,
      });
      return entry('e');
    }

    test('addEntry with no stores leaves storeIds out of the entry and the '
        'remembered item', () async {
      final id = repo.addEntry(list, uid, name: 'Milk', position: 1);
      expect((await data('$_entries/$id'))!.keys.toSet(), _entryKeys);
      expect(
        (await data('$_remembered/i-milk'))!.keys,
        isNot(contains('storeIds')),
      );
      expect((await entry(id)).storeIds, isEmpty);
    });

    test('addEntry while filtered tags the entry and remembers the '
        'store', () async {
      await seedMilk(['s1']);
      final id = repo.addEntry(
        list,
        uid,
        name: 'Milk',
        position: 1,
        storeIds: ['s1'],
        filterStoreId: 's2',
      );
      expect(await entryTags(id), ['s1', 's2']);
      expect(await rememberedTags(), ['s1', 's2']);
      expect((await entry(id)).storeIds, ['s1', 's2']);
      final item = (await repo.watchRememberedItems(list).first).single;
      expect(item.storeIds, ['s1', 's2']);
      expect(item.aisleId, 'a1');
    });

    test('addEntry while filtered tags an item that was set to any '
        'store', () async {
      await seedMilk([]);
      final id = repo.addEntry(
        list,
        uid,
        name: 'Milk',
        position: 1,
        filterStoreId: 's2',
      );
      expect(await entryTags(id), ['s2']);
      expect(await rememberedTags(), ['s2']);
    });

    test("a filter store already among the tags isn't doubled", () async {
      final id = repo.addEntry(
        list,
        uid,
        name: 'Milk',
        position: 1,
        storeIds: ['s1', 's2'],
        filterStoreId: 's1',
      );
      expect(await entryTags(id), ['s1', 's2']);
    });

    test("restored tags alone aren't remembered again", () async {
      final id = repo.addEntry(
        list,
        uid,
        name: 'Milk',
        position: 1,
        storeIds: ['s1'],
      );
      expect(await entryTags(id), ['s1']);
      expect(
        (await data('$_remembered/i-milk'))!.keys,
        isNot(contains('storeIds')),
      );
    });

    test('changeEntryStores adds and removes on the entry and the remembered '
        'item', () async {
      final e = await seedMilk(['s1', 'gone']);
      repo.changeEntryStores(list, e, add: ['s2'], remove: ['s1']);
      expect(await entryTags('e'), ['gone', 's2']);
      expect(await rememberedTags(), ['gone', 's2']);
      expect((await data('$_entries/e'))!['updatedAt'], isA<Timestamp>());
      expect((await data('$_remembered/i-milk'))!['aisleId'], 'a1');
    });

    test('changeEntryStores with remember: false leaves the remembered item '
        'alone', () async {
      final e = await seedMilk(['s1']);
      repo.changeEntryStores(list, e, add: ['s2'], remember: false);
      expect(await entryTags('e'), ['s1', 's2']);
      expect(await rememberedTags(), ['s1']);
    });

    test('changeEntryStores with nothing to change writes nothing', () async {
      final e = await seedMilk(['s1']);
      repo.changeEntryStores(list, e);
      expect(pending.any, isFalse);
      expect((await data('$_entries/e'))!.keys, isNot(contains('updatedAt')));
      expect(
        (await data('$_remembered/i-milk'))!.keys,
        isNot(contains('lastUsed')),
      );
    });

    test("another phone's tag survives", () async {
      final e = await seedMilk([]);
      for (final path in ['$_entries/e', '$_remembered/i-milk']) {
        await db.doc(path).update({
          'storeIds': ['s1'],
        });
      }
      repo.changeEntryStores(list, e, add: ['s2']);
      expect(await entryTags('e'), ['s1', 's2']);
      expect(await rememberedTags(), ['s1', 's2']);
    });

    test('editing an entry keeps its tags unless given others', () async {
      final e = await seedMilk(['s1']);
      ShoppingEntry edit({List<String>? storeIds}) =>
          e.edited(name: 'Oat', note: '', aisleId: '', storeIds: storeIds);
      expect(edit().storeIds, ['s1']);
      expect(edit(storeIds: []).storeIds, isEmpty);
    });
  });

  test("setStoreAisleOrder changes that store's order only", () async {
    await db.doc('pages/$list').set({
      'kind': 'shopping',
      'defaultAisleOrder': ['a', 'b'],
      'storeAisleOrders': {
        's1': ['b', 'a'],
      },
    });
    repo.setStoreAisleOrder(list, 's2', ['b']);
    expect(pending.any, isTrue);
    final d = (await data('pages/$list'))!;
    expect(d['storeAisleOrders'], {
      's1': ['b', 'a'],
      's2': ['b'],
    });
    expect(d['defaultAisleOrder'], ['a', 'b']);
    expect(d['updatedAt'], isA<Timestamp>());
  });

  group('aisles', () {
    const page = 'pages/$list';
    const orders = {
      's1': ['a2', 'a1'],
      's2': ['a1', 'a2'],
    };

    setUp(() async {
      await db.doc(page).set({
        'kind': 'shopping',
        'defaultAisleOrder': ['a1', 'a2'],
        'storeAisleOrders': orders,
      });
      final at = Timestamp.fromDate(DateTime(2026, 1, 2));
      await db.doc('$page/aisles/a1').set({
        'name': 'Produce',
        'ruleAisle': 'produce',
        'createdAt': at,
        'updatedAt': at,
      });
      await db.doc('$page/aisles/a2').set({
        'name': 'Lumber',
        'createdAt': at,
        'updatedAt': at,
      });
    });

    Future<Aisle> aisle(String id) async =>
        (await repo.watchAisles(list).first).singleWhere((a) => a.id == id);

    test("createAisle adds the aisle, last in the list's order", () async {
      final id = repo.createAisle(list, ' Deli ');
      expect(pending.any, isTrue);
      final d = (await data('$page/aisles/$id'))!;
      expect(d.keys.toSet(), {'name', 'createdAt', 'updatedAt'});
      expect(d['name'], 'Deli');
      final p = (await data(page))!;
      expect(p['defaultAisleOrder'], ['a1', 'a2', id]);
      expect(p['storeAisleOrders'], orders);
      expect(p['updatedAt'], isA<Timestamp>());
    });

    test('createAisle records the rule aisle when given', () async {
      final id = repo.createAisle(list, 'Frozen', ruleAisle: 'frozen');
      expect((await aisle(id)).ruleAisle, 'frozen');
    });

    test(
      'a blank aisle name throws ArgumentError and writes nothing',
      () async {
        expect(() => repo.createAisle(list, ' '), throwsArgumentError);
        expect(() => repo.renameAisle(list, 'a1', ' '), throwsArgumentError);
        expect(await repo.watchAisles(list).first, hasLength(2));
        expect((await aisle('a1')).name, 'Produce');
      },
    );

    test('renameAisle keeps the rule aisle', () async {
      repo.renameAisle(list, 'a1', ' Veg ');
      await pumpEventQueue();
      final a = await aisle('a1');
      expect((a.name, a.ruleAisle), ('Veg', 'produce'));
    });

    test('deleteAisle then restoreAisle gives back the same aisle', () async {
      await db.doc('$_entries/e').set({'name': 'Milk', 'aisleId': 'a1'});
      for (final id in ['a1', 'a2']) {
        final before = (await data('$page/aisles/$id'))!;
        final a = await aisle(id);
        repo.deleteAisle(list, id);
        expect(await data('$page/aisles/$id'), isNull);
        expect((await data('$_entries/e'))!['aisleId'], 'a1');
        repo.restoreAisle(list, a);
        final after = (await data('$page/aisles/$id'))!;
        expect(after..remove('updatedAt'), before..remove('updatedAt'));
      }
      final p = (await data(page))!;
      expect(p['defaultAisleOrder'], ['a1', 'a2']);
      expect(p['storeAisleOrders'], orders);
    });

    test("setAisleOrder changes only the list's order", () async {
      repo.setAisleOrder(list, ['a2', 'a1']);
      final p = (await data(page))!;
      expect(p['defaultAisleOrder'], ['a2', 'a1']);
      expect(p['storeAisleOrders'], orders);
      expect(p['updatedAt'], isA<Timestamp>());
    });

    test("clearStoreAisleOrder removes that store's order only", () async {
      repo.clearStoreAisleOrder(list, 's1');
      final p = (await data(page))!;
      expect(p['storeAisleOrders'], {
        's2': ['a1', 'a2'],
      });
      expect(p['defaultAisleOrder'], ['a1', 'a2']);
    });
  });

  test('setEntryAisle moves the entry and remembers the aisle', () async {
    final id = repo.addEntry(list, uid, name: 'Milk', position: 1024);
    await pumpEventQueue();
    repo.setEntryAisle(list, await entry(id), 'a2', position: 4096);
    final d = (await data('$_entries/$id'))!;
    expect(d['aisleId'], 'a2');
    expect(d['position'], 4096);
    final r = (await data('$_remembered/i-milk'))!;
    expect(r.keys.toSet(), {'name', 'lastUsed', 'aisleId'});
    expect(r['aisleId'], 'a2');
  });

  test('choosing Other is remembered as a choice, unlike never '
      'choosing', () async {
    final id = repo.addEntry(list, uid, name: 'Batteries', position: 1024);
    await pumpEventQueue();
    Future<String?> remembered() async =>
        (await repo.watchRememberedItems(list).first).single.aisleId;
    expect(await remembered(), isNull);
    repo.setEntryAisle(list, await entry(id), '', position: 1024);
    await pumpEventQueue();
    expect(await remembered(), '');
  });

  test('renameEntry remembers the new name and leaves the old item', () async {
    final id = repo.addEntry(list, uid, name: 'Milk', position: 1024);
    await pumpEventQueue();
    repo.renameEntry(list, id, ' Oat milk ');
    expect((await data('$_entries/$id'))!['name'], 'Oat milk');
    expect((await data('$_remembered/i-oat milk'))!['name'], 'Oat milk');
    expect((await data('$_remembered/i-milk'))!['name'], 'Milk');
  });

  test('setEntryNote and setEntryPosition change their field only', () async {
    final id = repo.addEntry(list, uid, name: 'Milk', position: 1024);
    await pumpEventQueue();
    repo
      ..setEntryNote(list, id, '2 cans')
      ..setEntryPosition(list, id, 512);
    final d = (await data('$_entries/$id'))!;
    expect(d.keys.toSet(), _entryKeys);
    expect((d['note'], d['position'], d['name']), ('2 cans', 512, 'Milk'));
  });

  test('checkEntry records who and when; undoCheck clears all three', () async {
    final id = repo.addEntry(list, uid, name: 'Milk', position: 1024);
    await pumpEventQueue();
    repo.checkEntry(list, id, 'u2');
    var d = (await data('$_entries/$id'))!;
    expect(d['checked'], true);
    expect(d['checkedAt'], isA<Timestamp>());
    expect(d['checkedBy'], 'u2');
    repo.undoCheck(list, id);
    d = (await data('$_entries/$id'))!;
    expect(d.keys.toSet(), _entryKeys);
    expect((d['checked'], d['checkedBy']), (false, ''));
  });

  test('undoCheck on a deleted entry does nothing', () async {
    repo.undoCheck(list, 'gone');
    expect(await data('$_entries/gone'), isNull);
    expect(pending.any, isFalse);
  });

  test('restoreEntry gives a deleted entry back as it was', () async {
    final id = repo.addEntry(
      list,
      uid,
      name: 'Milk',
      position: 1024,
      aisleId: 'a1',
      note: 'oat',
      storeIds: ['s1'],
    );
    final before = (await data('$_entries/$id'))!;
    final e = await entry(id);
    repo.deleteEntry(list, id);
    expect(await data('$_entries/$id'), isNull);
    repo.restoreEntry(list, e, addedBy: uid);
    final after = (await data('$_entries/$id'))!;
    expect(after..remove('updatedAt'), before..remove('updatedAt'));
    expect(after['storeIds'], ['s1']);
  });

  test("restoreEntry writes the addedBy it's given", () async {
    final id = repo.addEntry(list, uid, name: 'Milk', position: 1024);
    await pumpEventQueue();
    final e = await entry(id);
    repo.deleteEntry(list, id);
    repo.restoreEntry(list, e, addedBy: 'u2');
    expect((await data('$_entries/$id'))!['addedBy'], 'u2');
  });

  test('createList with sharedWith puts the same people in newFor', () async {
    final id = repo.createList(
      uid,
      placement: const Placement(folderId: null, position: 1024),
      sharedWith: ['u2'],
    );
    final d = (await data('pages/$id'))!;
    expect(d['sharedWith'], ['u2']);
    expect(d['newFor'], ['u2']);
  });

  test(
    'createList makes the list private and shares it after, so that it never '
    'depends on the sharing',
    () async {
      db = _RefusesShared();
      final id = ShoppingRepository(db).createList(
        uid,
        placement: const Placement(folderId: null, position: 1024),
        toBuy: const [(name: 'milk', ruleAisle: null)],
        sharedWith: ['u2'],
      );
      final d = await data('pages/$id');
      expect(d?['sharedWith'], ['u2']);
      expect(d?['newFor'], ['u2']);
      final entries = await db.collection('pages/$id/shoppingEntries').get();
      expect([for (final e in entries.docs) e['name']], ['milk']);
    },
  );

  test('restoreEntry gives an untagged entry back without storeIds', () async {
    final id = repo.addEntry(list, uid, name: 'Milk', position: 1024);
    await pumpEventQueue();
    final e = await entry(id);
    repo.deleteEntry(list, id);
    await pumpEventQueue();
    repo.restoreEntry(list, e, addedBy: uid);
    expect((await data('$_entries/$id'))!.keys.toSet(), _entryKeys);
  });

  test('entries come in position order, ties by ID, and remembered items '
      'newest first', () async {
    for (final (id, at) in [('c', 2.0), ('b', 1.0), ('a', 2.0)]) {
      await db.doc('$_entries/$id').set({'name': id, 'position': at});
    }
    expect(
      [for (final e in await repo.watchEntries(list).first) e.id],
      ['b', 'a', 'c'],
    );
    for (final (key, day) in [('i-old', 1), ('i-new', 9), ('i-mid', 5)]) {
      await db.doc('$_remembered/$key').set({
        'name': key,
        'lastUsed': Timestamp.fromDate(DateTime(2026, 1, day)),
      });
    }
    // Still waiting for its server time: just used.
    await db.doc('$_remembered/i-now').set({'name': 'x', 'lastUsed': null});
    expect(
      [for (final r in await repo.watchRememberedItems(list).first) r.key],
      ['i-now', 'i-new', 'i-mid', 'i-old'],
    );
  });

  test('documents with missing or mistyped fields still read', () async {
    await db.doc('$_entries/e').set({
      'name': 7,
      'position': 'x',
      'checked': 1,
      'storeIds': 'x',
    });
    await db.doc('$_remembered/i-x').set({
      'name': 7,
      'aisleId': 7,
      'storeIds': 'x',
    });
    await db.doc('pages/$list/aisles/a').set({'name': 7, 'ruleAisle': 7});
    final e = await entry('e');
    expect((e.name, e.aisleId, e.checked, e.checkedAt), ('', '', false, null));
    expect(e.storeIds, isEmpty);
    final r = (await repo.watchRememberedItems(list).first).single;
    expect((r.name, r.aisleId, r.lastUsed), ('', null, null));
    expect(r.storeIds, isEmpty);
    final a = (await repo.watchAisles(list).first).single;
    expect((a.name, a.ruleAisle), ('', null));
  });

  group('deleteOldChecked', () {
    final now = DateTime(2026, 6, 2, 12);
    Future<void> seed(String id, {bool checked = true, Duration? ago}) =>
        db.doc('$_entries/$id').set({
          'name': id,
          'checked': checked,
          'checkedAt': ago == null
              ? null
              : Timestamp.fromDate(now.subtract(ago)),
        });

    test('deletes only entries confirmed checked over a day ago', () async {
      await seed('old', ago: const Duration(hours: 25));
      await seed('recent', ago: const Duration(hours: 23));
      await seed('pending');
      await seed('unchecked', checked: false);
      expect(await repo.deleteOldChecked(list, now: now), 1);
      await pumpEventQueue();
      final left = (await db.collection(_entries).get()).docs;
      expect(left.map((d) => d.id).toSet(), {'recent', 'pending', 'unchecked'});
    });

    test('takes more than one batch in its stride', () async {
      for (var i = 0; i < 250; i++) {
        await seed('e$i', ago: const Duration(days: 2));
      }
      expect(await repo.deleteOldChecked(list, now: now), 250);
      await pumpEventQueue();
      expect((await db.collection(_entries).get()).docs, isEmpty);
    });
  });
}

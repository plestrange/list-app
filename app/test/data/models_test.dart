import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/models.dart';

Future<Page> _page(
  FakeFirebaseFirestore db,
  String id,
  Map<String, Object?> data,
) async {
  await db.collection('pages').doc(id).set({
    'kind': 'note',
    'title': 'T',
    'ownerUid': 'u1',
    'sharedWith': <String>[],
    'newFor': <String>[],
    'folderPos': <String, Object?>{},
    'body': '',
    'saveId': 's',
    ...data,
  });
  return Page.fromSnapshot(await db.collection('pages').doc(id).get());
}

void main() {
  test(
    'a pending note with null timestamps parses and sorts first by updated',
    () async {
      final db = FakeFirebaseFirestore();
      final old = await _page(db, 'a', {
        'updatedAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
      });
      final pending = await _page(db, 'b', {'updatedAt': null});
      expect(pending.updatedAt, isNull);
      final sorted = sortPages([old, pending], SortMode.updated, 'u1');
      expect(sorted.map((p) => p.id), ['b', 'a']);
    },
  );

  test('missing sortMode and unknown values parse as manual', () async {
    expect(SortMode.parse(null), SortMode.manual);
    expect(SortMode.parse('sideways'), SortMode.manual);
    expect(SortMode.parse('title'), SortMode.title);
    final db = FakeFirebaseFirestore();
    await db.collection('folders').doc('f').set({
      'ownerUid': 'u1',
      'name': 'W',
      'position': 1024,
    });
    final folder = Folder.fromSnapshot(
      await db.collection('folders').doc('f').get(),
    );
    expect(folder.sortMode, SortMode.manual);
    expect(folder.position, 1024.0);
  });

  test('folderPos with folderId null is Unfiled; no entry is Unfiled after '
      'positioned pages', () async {
    final db = FakeFirebaseFirestore();
    final none = await _page(db, 'a', {});
    final low = await _page(db, 'b', {
      'folderPos': {
        'u1': {'folderId': null, 'position': 2048},
      },
    });
    final high = await _page(db, 'c', {
      'folderPos': {
        'u1': {'folderId': null, 'position': 4096},
      },
    });
    expect(low.placementFor('u1')!.folderId, isNull);
    expect(none.placementFor('u1'), isNull);
    expect(none.folderIdFor('u1', {'f1'}), isNull);
    final sorted = sortPages([none, high, low], SortMode.manual, 'u1');
    expect(sorted.map((p) => p.id), ['b', 'c', 'a']);
  });

  test('a folderPos entry naming a folder that no longer exists counts as '
      'Unfiled', () async {
    final db = FakeFirebaseFirestore();
    final page = await _page(db, 'a', {
      'folderPos': {
        'u1': {'folderId': 'gone', 'position': 1024},
      },
    });
    expect(page.folderIdFor('u1', {'other'}), isNull);
    expect(page.folderIdFor('u1', {'gone'}), 'gone');
    expect(page.folderIdFor('someoneElse', {'gone'}), isNull);
  });

  test('an empty title displays as Untitled', () async {
    final db = FakeFirebaseFirestore();
    expect((await _page(db, 'a', {'title': ''})).displayTitle, 'Untitled');
    expect((await _page(db, 'b', {'title': 'Soup'})).displayTitle, 'Soup');
  });

  test(
    'trash is a deletedAt on the page; title and created sorts work',
    () async {
      final db = FakeFirebaseFirestore();
      final a = await _page(db, 'a', {
        'title': 'banana',
        'createdAt': Timestamp.fromDate(DateTime(2026, 1, 2)),
        'deletedAt': Timestamp.fromDate(DateTime(2026, 2, 1)),
      });
      final b = await _page(db, 'b', {
        'title': 'Apple',
        'createdAt': Timestamp.fromDate(DateTime(2026, 1, 3)),
      });
      expect(a.inTrash, isTrue);
      expect(b.inTrash, isFalse);
      expect(sortPages([a, b], SortMode.title, 'u1').map((p) => p.id), [
        'b',
        'a',
      ]);
      expect(sortPages([a, b], SortMode.created, 'u1').map((p) => p.id), [
        'b',
        'a',
      ]);
    },
  );

  test("a store without its own aisle order follows the list's", () async {
    final db = FakeFirebaseFirestore();
    final own = {
      's1': ['b', 'a'],
    };
    final page = await _page(db, 'a', {
      'kind': 'shopping',
      'defaultAisleOrder': ['a', 'b'],
      'storeAisleOrders': own,
    });
    expect(page.aisleOrderFor('s1'), ['b', 'a']);
    expect(page.aisleOrderFor('s2'), ['a', 'b']);
    expect(page.aisleOrderFor(null), ['a', 'b']);
    final later = await _page(db, 'a', {
      'kind': 'shopping',
      'defaultAisleOrder': ['c', 'a', 'b'],
      'storeAisleOrders': own,
    });
    expect(later.aisleOrderFor('s1'), ['b', 'a']);
    expect(later.aisleOrderFor('s2'), ['c', 'a', 'b']);
  });

  test('a missing or mistyped storeAisleOrders reads as empty', () async {
    final db = FakeFirebaseFirestore();
    expect((await _page(db, 'a', {})).storeAisleOrders, isEmpty);
    for (final bad in [
      'x',
      {'s1': 'x'},
    ]) {
      final page = await _page(db, 'a', {'storeAisleOrders': bad});
      expect(page.storeAisleOrders, isEmpty);
    }
  });

  test('who a page belongs to, is new for, and is shared with', () async {
    final db = FakeFirebaseFirestore();
    final page = await _page(db, 'a', {
      'sharedWith': ['u2', 'u3'],
      'newFor': ['u3'],
    });
    expect(page.isOwnedBy('u1'), isTrue);
    expect(page.isOwnedBy('u2'), isFalse);
    expect(page.isNewFor('u3'), isTrue);
    expect(page.isNewFor('u2'), isFalse);
    expect(page.othersOn('u1'), ['u2', 'u3']);
    expect(page.othersOn('u2'), ['u1', 'u3']);
    expect((await _page(db, 'b', {})).othersOn('u1'), isEmpty);
  });

  test("a page in its owner's Trash shows only for the other person, until "
      'its 30 days are up', () async {
    final db = FakeFirebaseFirestore();
    final now = DateTime(2026, 6, 1);
    Future<Page> shared(String id, [Map<String, Object?> trash = const {}]) =>
        _page(db, id, {
          'sharedWith': ['u2'],
          ...trash,
        });
    Future<Page> trashed(String id, int days) => shared(id, {
      'deletedAt': Timestamp.fromDate(now.subtract(Duration(days: days))),
    });
    final live = await shared('live');
    expect(live.showsFor('u1', now), isTrue);
    expect(live.showsFor('u2', now), isTrue);
    final recent = await trashed('recent', 29);
    expect(recent.showsFor('u1', now), isFalse);
    expect(recent.showsFor('u2', now), isTrue);
    expect((await trashed('old', 31)).showsFor('u2', now), isFalse);
    // Its server time is still on the way: just deleted.
    final pending = await shared('pending', {'deletedAt': null});
    expect(pending.showsFor('u1', now), isFalse);
    expect(pending.showsFor('u2', now), isTrue);
  });

  test('a page of an unknown kind is not a note', () async {
    final db = FakeFirebaseFirestore();
    final page = await _page(db, 'a', {'kind': 'pantry'});
    expect(page.kind, PageKind.unknown);
    expect(PageKind.parse('note'), PageKind.note);
    expect(PageKind.parse(null), PageKind.unknown);
    expect(PageKind.parse('unknown'), PageKind.unknown);
  });
}

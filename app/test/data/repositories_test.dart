import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/auth/auth_service.dart';
import 'package:lists/data/folder_repository.dart';
import 'package:lists/data/models.dart';
import 'package:lists/data/page_repository.dart';
import 'package:lists/data/pending_deletes.dart';
import 'package:lists/data/user_repository.dart';

const uid = 'u1';

Future<Map<String, Object?>> _data(
  FakeFirebaseFirestore db,
  String path,
) async => (await db.doc(path).get()).data()!;

/// The repository, its query for pages shared with me answered by [shared].
class _SharedAnswer extends PageRepository {
  _SharedAnswer(super.db, this.shared);

  final Stream<QuerySnapshot<Map<String, Object?>>> shared;

  @override
  Stream<QuerySnapshot<Map<String, Object?>>> sharedSnapshots(
    String uid, {
    bool includeMetadataChanges = false,
  }) => shared;
}

Stream<QuerySnapshot<Map<String, Object?>>> _fails(String code) =>
    Stream.error(FirebaseException(plugin: 'cloud_firestore', code: code));

/// A query's answer that says only whether it has writes on their way.
class _Pending implements QuerySnapshot<Map<String, Object?>> {
  _Pending(this._pending);

  final bool _pending;

  @override
  SnapshotMetadata get metadata => _PendingMetadata(_pending);

  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PendingMetadata implements SnapshotMetadata {
  _PendingMetadata(this.hasPendingWrites);

  @override
  final bool hasPendingWrites;

  @override
  bool get isFromCache => false;
}

void _silenceLog() {
  final original = debugPrint;
  debugPrint = (message, {wrapWidth}) {};
  addTearDown(() => debugPrint = original);
}

void main() {
  late FakeFirebaseFirestore db;
  late PageRepository pages;
  late FolderRepository folders;
  late UserRepository users;

  setUp(() {
    db = FakeFirebaseFirestore();
    pages = PageRepository(db);
    folders = FolderRepository(db);
    users = UserRepository(db);
  });

  test('createNote writes kind note, an empty body, a saveId with baseSaveId '
      'equal to it and lastSaveBy {me: it}, empty sharedWith and newFor, and '
      'folderPos with the placement', () async {
    final id = await pages.createNote(
      uid,
      placement: const Placement(folderId: 'f1', position: 2048),
    );
    await pumpEventQueue();
    final d = await _data(db, 'pages/$id');
    final saveId = d['saveId']! as String;
    expect(saveId, isNotEmpty);
    expect(d['kind'], 'note');
    expect(d['ownerUid'], uid);
    expect(d['title'], '');
    expect(d['body'], '');
    expect(d['baseSaveId'], saveId);
    expect(d['lastSaveBy'], {uid: saveId});
    expect(d['sharedWith'], isEmpty);
    expect(d['newFor'], isEmpty);
    expect(d['folderPos'], {
      uid: {'folderId': 'f1', 'position': 2048},
    });
    expect(d.containsKey('deletedAt'), isFalse);
    expect(d['createdAt'], isNotNull);
    expect(d['updatedAt'], isNotNull);
  });

  test('the first save of a new note is accepted (rules) and needs no '
      'conflicted copy', () async {
    final id = await pages.createNote(
      uid,
      placement: const Placement(folderId: null, position: 1024),
    );
    await pumpEventQueue();
    final first = await _data(db, 'pages/$id');
    final s1 = pages.newSaveId();
    await pages.saveNoteBody(
      id,
      'hello',
      uid: uid,
      baseSaveId: first['saveId']! as String,
      saveId: s1,
    );
    final d = await _data(db, 'pages/$id');
    expect(d['body'], 'hello');
    expect(d['saveId'], s1);
    expect(d['baseSaveId'], first['saveId']);
    expect(d['lastSaveBy'], {uid: s1});
  });

  test('setPlacement and setTitle use update() on their field only, leaving '
      'other folderPos entries alone', () async {
    await db.collection('pages').doc('p').set({
      'kind': 'note',
      'title': 'Old',
      'ownerUid': uid,
      'body': 'keep',
      'sharedWith': <String>[],
      'newFor': <String>[],
      'folderPos': {
        'u2': {'folderId': 'theirs', 'position': 5},
      },
    });
    await pages.setPlacement(
      'p',
      uid,
      const Placement(folderId: 'f1', position: 1024),
    );
    await pages.setTitle('p', 'New');
    final d = await _data(db, 'pages/p');
    expect(d['title'], 'New');
    expect(d['body'], 'keep');
    expect(d['folderPos'], {
      'u2': {'folderId': 'theirs', 'position': 5},
      uid: {'folderId': 'f1', 'position': 1024},
    });
  });

  test('filing a page (setPlacement, deleteFolder, restoreFolder) leaves its '
      'updatedAt alone', () async {
    final stamp = Timestamp.fromDate(DateTime(2026, 1, 2, 3, 4, 5));
    await db.collection('pages').doc('p').set({
      'kind': 'note',
      'title': 'T',
      'ownerUid': uid,
      'body': '',
      'sharedWith': <String>[],
      'newFor': <String>[],
      'folderPos': {
        uid: {'folderId': 'f1', 'position': 1024},
      },
      'createdAt': stamp,
      'updatedAt': stamp,
    });
    await db.collection('folders').doc('f1').set({
      'ownerUid': uid,
      'name': 'F',
      'position': 1024,
      'sortMode': 'manual',
      'createdAt': stamp,
      'updatedAt': stamp,
    });
    Future<Object?> updatedAt() async =>
        (await _data(db, 'pages/p'))['updatedAt'];
    final page = Page.fromSnapshot(await db.doc('pages/p').get());
    final folder = Folder.fromSnapshot(await db.doc('folders/f1').get());

    await pages.setPlacement(
      'p',
      uid,
      const Placement(folderId: 'f1', position: 2048),
    );
    expect(await updatedAt(), stamp);

    unawaited(folders.deleteFolder(uid, folder, [page]));
    await pumpEventQueue();
    expect(
      ((await _data(db, 'pages/p'))['folderPos']! as Map)[uid]['folderId'],
      isNull,
    );
    expect(await updatedAt(), stamp);

    unawaited(folders.restoreFolder(uid, folder, [page]));
    await pumpEventQueue();
    expect(
      ((await _data(db, 'pages/p'))['folderPos']! as Map)[uid]['folderId'],
      'f1',
    );
    expect(await updatedAt(), stamp);
  });

  test('setPlacement on a page deleted meanwhile fails instead of recreating '
      'it', () async {
    await expectLater(
      pages.setPlacement(
        'missing',
        uid,
        const Placement(folderId: null, position: 1),
      ),
      throwsA(anything),
    );
    expect((await db.doc('pages/missing').get()).exists, isFalse);
  });

  test('watchMyPages returns only my pages, trashed included', () async {
    for (final (id, owner, trashed) in [
      ('a', uid, false),
      ('b', uid, true),
      ('c', 'u2', false),
    ]) {
      await db.collection('pages').doc(id).set({
        'kind': 'note',
        'title': id,
        'ownerUid': owner,
        'sharedWith': <String>[],
        'newFor': <String>[],
        'folderPos': <String, Object?>{},
        'body': '',
        'saveId': 's',
        if (trashed) 'deletedAt': Timestamp.now(),
      });
    }
    final list = await pages.watchMyPages(uid).first;
    expect(list.map((p) => p.id).toSet(), {'a', 'b'});
  });

  group('shared pages', () {
    final stamp = Timestamp.fromDate(DateTime(2026, 1, 2, 3, 4, 5));
    const theirPlace = {'folderId': 'theirs', 'position': 5};

    Future<void> seed(
      String id, {
      String owner = uid,
      List<String> sharedWith = const [],
      List<String> newFor = const [],
    }) => db.collection('pages').doc(id).set({
      'kind': 'note',
      'title': id,
      'ownerUid': owner,
      'sharedWith': sharedWith,
      'newFor': newFor,
      'folderPos': {'u2': theirPlace},
      'body': '',
      'saveId': 's',
      'createdAt': stamp,
      'updatedAt': stamp,
    });

    Set<String> ids(List<Page> list) => {for (final p in list) p.id};

    test('watchMyPages gives my pages and those shared with me, each once, '
        'and nothing until both queries have answered', () async {
      await seed('mine');
      await seed('lent', sharedWith: ['u2']);
      await seed('theirs', owner: 'u2', sharedWith: [uid]);
      await seed('private', owner: 'u2');
      final list = await pages.watchMyPages(uid).first;
      expect(list, hasLength(3));
      expect(ids(list), {'mine', 'lent', 'theirs'});

      final shared = StreamController<QuerySnapshot<Map<String, Object?>>>();
      final seen = <List<Page>>[];
      final sub = _SharedAnswer(
        db,
        shared.stream,
      ).watchMyPages(uid).listen(seen.add);
      await pumpEventQueue();
      expect(seen, isEmpty);
      // An answer naming one of mine again doesn't list it twice.
      shared.add(await db.collection('pages').get());
      await pumpEventQueue();
      expect(seen.single, hasLength(4));
      await sub.cancel();
      expect(shared.hasListener, isFalse);
    });

    test('a page unshared from me drops out; one shared with me '
        'appears', () async {
      await seed('a', owner: 'u2', sharedWith: [uid]);
      await seed('b', owner: 'u2');
      final seen = <Set<String>>[];
      final sub = pages.watchMyPages(uid).listen((l) => seen.add(ids(l)));
      await pumpEventQueue();
      expect(seen.last, {'a'});
      await pages.unsharePage('a', uid);
      await pages.sharePage('b', uid);
      await pumpEventQueue();
      expect(seen.last, {'b'});
      await sub.cancel();
    });

    test('a refused shared query counts as no shared pages; another error '
        'passes on', () async {
      _silenceLog();
      await seed('mine');
      PageRepository refused() =>
          _SharedAnswer(db, _fails('permission-denied'));
      expect(ids(await refused().watchMyPages(uid).first), {'mine'});
      final errors = <Object>[];
      final sub = refused()
          .watchPendingWrites(uid)
          .listen((_) {}, onError: errors.add);
      await pumpEventQueue();
      expect(errors, isEmpty);
      await sub.cancel();
      await expectLater(
        _SharedAnswer(db, _fails('internal')).watchMyPages(uid),
        emitsThrough(emitsError(isA<FirebaseException>())),
      );
    });

    test('share, unshare, leave and open write only sharedWith and '
        'newFor', () async {
      await seed('p');
      final before = await _data(db, 'pages/p');
      Future<void> expectSharing(
        List<String> sharedWith,
        List<String> newFor,
      ) async {
        await pumpEventQueue();
        expect(await _data(db, 'pages/p'), {
          ...before,
          'sharedWith': sharedWith,
          'newFor': newFor,
        });
      }

      await pages.sharePage('p', 'u2');
      await expectSharing(['u2'], ['u2']);
      await pages.markOpened('p', 'u2');
      await expectSharing(['u2'], []);
      await pages.sharePage('p', 'u3');
      await pages.unsharePage('p', 'u2');
      await expectSharing(['u3'], ['u3']);
      pages.leavePage('p', 'u3');
      await expectSharing([], []);
    });

    test('leaving is tracked until confirmed, though the page is gone from '
        'the list', () async {
      await seed('p', owner: 'u2', sharedWith: [uid]);
      final flips = <bool>[];
      final sub = pages.deletes.changes.listen(flips.add);
      pages.leavePage('p', uid);
      expect(pages.deletes.any, isTrue);
      await pumpEventQueue();
      expect(flips, [true, false]);
      expect(await pages.watchMyPages(uid).first, isEmpty);
      await sub.cancel();
    });

    test('the sync mark is on while a write to a shared page is '
        'pending', () async {
      final shared = StreamController<QuerySnapshot<Map<String, Object?>>>();
      final seen = <bool>[];
      final sub = _SharedAnswer(
        db,
        shared.stream,
      ).watchPendingWrites(uid).listen(seen.add);
      shared.add(_Pending(true));
      await pumpEventQueue();
      expect(seen.last, isTrue);
      shared.add(_Pending(false));
      await pumpEventQueue();
      expect(seen.last, isFalse);
      await sub.cancel();
    });

    test('createNote with sharedWith puts the same people in newFor', () async {
      final id = await pages.createNote(
        uid,
        placement: const Placement(folderId: null, position: 1024),
        sharedWith: ['u2'],
      );
      await pumpEventQueue();
      final d = await _data(db, 'pages/$id');
      expect(d['sharedWith'], ['u2']);
      expect(d['newFor'], ['u2']);
      expect((d['folderPos']! as Map).keys, [uid]);
    });
  });

  test('watchMyPages returns pages of every kind; myPagesProvider only those '
      'this build has a screen for', () async {
    for (final (id, kind) in [
      ('n', 'note'),
      ('s', 'shopping'),
      ('r', 'recipe'),
      ('x', 'pantry'), // a kind only a later build knows
    ]) {
      await db.collection('pages').doc(id).set({
        'kind': kind,
        'title': id,
        'ownerUid': uid,
        'sharedWith': <String>[],
        'newFor': <String>[],
        'folderPos': <String, Object?>{},
      });
    }
    final all = await pages.watchMyPages(uid).first;
    expect(all.map((p) => p.id).toSet(), {'n', 's', 'r', 'x'});

    final container = ProviderContainer(
      overrides: [
        allMyPagesProvider.overrideWith((ref) => pages.watchMyPages(uid)),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(myPagesProvider, (_, _) {});
    await container.read(allMyPagesProvider.future);
    expect(sub.read().value!.map((p) => p.id).toSet(), {'n', 's'});
    expect(PageKind.note.isSupported, isTrue);
    expect(PageKind.shopping.isSupported, isTrue);
    expect(PageKind.recipe.isSupported, isFalse);
    expect(PageKind.unknown.isSupported, isFalse);
  });

  test('deleteFolder moves its pages to Unfiled keeping their positions; '
      'restoreFolder undoes both', () async {
    final fid = await folders.createFolder(uid, 'Wood', position: 1024);
    await db.collection('pages').doc('p1').set({
      'kind': 'note',
      'title': 'In',
      'ownerUid': uid,
      'sharedWith': <String>[],
      'newFor': <String>[],
      'folderPos': {
        uid: {'folderId': fid, 'position': 3072},
        'u2': {'folderId': 'theirs', 'position': 7},
      },
      'body': '',
      'saveId': 's',
    });
    final folder = (await folders.watchFolders(uid).first).single;
    final inFolder = [
      Page.fromSnapshot(await db.collection('pages').doc('p1').get()),
      // a page removed meanwhile must not stop the rest
      Page.fromSnapshot(
        await (() async {
          await db.collection('pages').doc('gone').set({
            'kind': 'note',
            'title': 'Gone',
            'ownerUid': uid,
            'sharedWith': <String>[],
            'newFor': <String>[],
            'folderPos': {
              uid: {'folderId': fid, 'position': 1},
            },
            'body': '',
            'saveId': 's',
          });
          final snap = await db.collection('pages').doc('gone').get();
          await db.collection('pages').doc('gone').delete();
          return snap;
        })(),
      ),
    ];

    // The page removed meanwhile is logged and skipped; keep the output clean.
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) {};
    addTearDown(() => debugPrint = original);
    // Not awaited on purpose: the writes are issued without waiting for the server
    // (offline, a write's Future never completes). fake_cloud_firestore can't hold
    // a write back, so this checks they all land, not the ordering.
    unawaited(folders.deleteFolder(uid, folder, inFolder));
    await pumpEventQueue();
    expect((await db.doc('folders/$fid').get()).exists, isFalse);
    var p1 = await _data(db, 'pages/p1');
    expect((p1['folderPos']! as Map)[uid], {
      'folderId': null,
      'position': 3072,
    });
    expect((p1['folderPos']! as Map)['u2'], {
      'folderId': 'theirs',
      'position': 7,
    });

    unawaited(folders.restoreFolder(uid, folder, inFolder));
    await pumpEventQueue();
    final restored = await _data(db, 'folders/$fid');
    expect(restored['name'], 'Wood');
    expect(restored['ownerUid'], uid);
    p1 = await _data(db, 'pages/p1');
    expect((p1['folderPos']! as Map)[uid], {'folderId': fid, 'position': 3072});
    expect((await db.doc('pages/gone').get()).exists, isFalse);
  });

  test('folder writes: create, rename, reposition and sort mode, sorted by '
      'position', () async {
    final b = await folders.createFolder(uid, 'B', position: 2048);
    final a = await folders.createFolder(uid, 'A', position: 1024);
    await folders.rename(b, 'B2');
    await folders.setSortMode(b, SortMode.title);
    var list = await folders.watchFolders(uid).first;
    expect(list.map((f) => f.id), [a, b]);
    expect(list.last.name, 'B2');
    expect(list.last.sortMode, SortMode.title);
    await folders.setPosition(b, 512);
    list = await folders.watchFolders(uid).first;
    expect(list.map((f) => f.id), [b, a]);
  });

  test(
    'ensureUser creates once and keeps createdAt on the next sign-in',
    () async {
      const user = AppUser(uid: uid, name: 'Pat', email: 'p@example.com');
      await users.ensureUser(user);
      final first = await _data(db, 'users/$uid');
      expect(first['name'], 'Pat');
      expect(first['email'], 'p@example.com');
      expect(first['createdAt'], isNotNull);

      await users.ensureUser(
        const AppUser(uid: uid, name: 'Patrick', email: 'p2@example.com'),
      );
      final second = await _data(db, 'users/$uid');
      expect(second['name'], 'Patrick');
      expect(second['email'], 'p2@example.com');
      expect(second['createdAt'], first['createdAt']);
    },
  );

  test(
    'serverNow writes updatedAt and returns what the server stored',
    () async {
      final long = Timestamp.fromDate(DateTime(2026, 1, 1));
      await db.doc('users/$uid').set({'name': 'Pat', 'updatedAt': long});
      final now = await users.serverNow(uid);
      final stored = await _data(db, 'users/$uid');
      expect(stored['updatedAt'], isNot(long));
      expect(now, (stored['updatedAt']! as Timestamp).toDate());
      expect(stored['name'], 'Pat');
    },
  );

  test('the unfiled sort is stored under views.unfiled.sort', () async {
    await users.ensureUser(
      const AppUser(uid: uid, name: 'Pat', email: 'p@example.com'),
    );
    expect(await users.watchUnfiledSort(uid).first, SortMode.manual);
    await users.setUnfiledSort(uid, SortMode.title);
    expect(await users.watchUnfiledSort(uid).first, SortMode.title);
    final d = await _data(db, 'users/$uid');
    expect((d['views']! as Map)['unfiled'], {'sort': 'title'});
    expect(d['name'], 'Pat');
  });

  group('watchPendingWrites', () {
    test('is true from startup until waitForPendingWrites completes, and a '
        'delete changing between call and listen is not missed', () async {
      final startup = Completer<void>();
      final deletes = PendingDeletes(startupSync: startup.future);
      final repo = PageRepository(db, deletes: deletes);
      final stream = repo.watchPendingWrites(uid);
      final other = Completer<void>();
      deletes.track(other.future);
      final seen = <bool>[];
      final sub = stream.listen(seen.add);
      await pumpEventQueue();
      expect(seen.last, isTrue);
      startup.complete();
      await pumpEventQueue();
      expect(seen.last, isTrue);
      other.complete();
      await pumpEventQueue();
      expect(seen.last, isFalse);
      await sub.cancel();
    });

    test('is true while a tracked delete is unconfirmed, false after it '
        'completes or fails', () async {
      final deletes = PendingDeletes();
      final repo = PageRepository(db, deletes: deletes);
      final seen = <bool>[];
      final sub = repo.watchPendingWrites(uid).listen(seen.add);
      await pumpEventQueue();
      expect(seen.last, isFalse);

      final confirm = Completer<void>();
      deletes.track(confirm.future);
      await pumpEventQueue();
      expect(seen.last, isTrue);
      confirm.complete();
      await pumpEventQueue();
      expect(seen.last, isFalse);

      final refused = Completer<void>();
      deletes.track(refused.future);
      await pumpEventQueue();
      expect(seen.last, isTrue);
      final silence = debugPrint;
      debugPrint = (message, {wrapWidth}) {};
      refused.completeError('permission-denied');
      await pumpEventQueue();
      debugPrint = silence;
      expect(seen.last, isFalse);
      await sub.cancel();
    });

    test('stays true until every tracked delete is confirmed', () async {
      final deletes = PendingDeletes();
      final a = Completer<void>();
      final b = Completer<void>();
      deletes
        ..track(a.future)
        ..track(b.future);
      final seen = <bool>[];
      final sub = PageRepository(
        db,
        deletes: deletes,
      ).watchPendingWrites(uid).listen(seen.add);
      await pumpEventQueue();
      expect(seen.last, isTrue);
      a.complete();
      await pumpEventQueue();
      expect(seen.last, isTrue);
      b.complete();
      await pumpEventQueue();
      expect(seen.last, isFalse);
      await sub.cancel();
    });

    test(
      'anyPending is true while any query says pending or a delete is '
      'unconfirmed, emits only changes, and passes on query errors',
      () async {
        final deletes = PendingDeletes();
        final folders = StreamController<bool>();
        final pagesQuery = StreamController<bool>();
        final seen = <bool>[];
        final errors = <Object>[];
        final sub = PageRepository.anyPending(deletes, [
          folders.stream,
          pagesQuery.stream,
        ]).listen(seen.add, onError: errors.add);
        await pumpEventQueue();
        expect(seen, [false]);

        pagesQuery.add(true);
        await pumpEventQueue();
        expect(seen, [false, true]);
        folders.add(true);
        pagesQuery.add(false);
        await pumpEventQueue();
        expect(seen, [false, true], reason: 'folders still pending');
        folders.add(false);
        await pumpEventQueue();
        expect(seen, [false, true, false]);

        final confirm = Completer<void>();
        deletes.track(confirm.future);
        await pumpEventQueue();
        expect(seen.last, isTrue);
        folders.add(false);
        await pumpEventQueue();
        expect(seen.last, isTrue, reason: 'the delete is still unconfirmed');
        confirm.complete();
        await pumpEventQueue();
        expect(seen, [false, true, false, true, false]);

        pagesQuery.addError(StateError('offline'));
        await pumpEventQueue();
        expect(errors, hasLength(1));
        await sub.cancel();
        expect(folders.hasListener, isFalse);
        expect(pagesQuery.hasListener, isFalse);
      },
    );

    test(
      'watchPendingWrites on a database with nothing pending is false',
      () async {
        await pages.createNote(
          uid,
          placement: const Placement(folderId: null, position: 1024),
        );
        expect(await pages.watchPendingWrites(uid).first, isFalse);
      },
    );

    test('a folder delete is tracked by the shared tracker', () async {
      final deletes = PendingDeletes();
      final repo = FolderRepository(db, deletes: deletes);
      final id = await repo.createFolder(uid, 'F', position: 1024);
      await pumpEventQueue();
      final folder = (await repo.watchFolders(uid).first).single;
      expect(folder.id, id);
      final flips = <bool>[];
      final sub = deletes.changes.listen(flips.add);
      await repo.deleteFolder(uid, folder, const []);
      await pumpEventQueue();
      expect(flips, [true, false]);
      expect(deletes.any, isFalse);
      await sub.cancel();
    });
  });
}

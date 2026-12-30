import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_service.dart';
import 'firestore.dart';
import 'models.dart';
import 'pending_deletes.dart';
import 'shopping_repository.dart' show maxBatchWrites;

/// A note save the rules refused: someone else saved first, or the save was based
/// on a version that is no longer current.
class NoteConflict implements Exception {
  const NoteConflict();

  @override
  String toString() => 'NoteConflict';
}

/// pages/{id}. Writes to an existing page use update() with dotted field paths and
/// name only the fields they change.
class PageRepository {
  PageRepository(this._db, {PendingDeletes? deletes})
    : deletes = deletes ?? PendingDeletes();

  final FirebaseFirestore _db;

  /// Deletes issued through this repository go through [PendingDeletes.track].
  final PendingDeletes deletes;

  CollectionReference<Map<String, Object?>> get _pages =>
      _db.collection('pages');

  /// A fresh random ID for a save of a note's body. The caller makes it so it can
  /// keep it on the device before the save is sent.
  String newSaveId() => _pages.doc().id;

  /// My pages of every kind, trashed ones included (the app separates Trash on
  /// the device). Kinds this build has no screen for are in it too, because
  /// positions and folder deletes have to count them; what is shown comes from
  /// [myPagesProvider]. Stage 5 merges in a second query, `sharedWith
  /// array-contains uid`.
  Stream<List<Page>> watchMyPages(String uid) => _pages
      .where('ownerUid', isEqualTo: uid)
      .snapshots()
      .map((snap) => [for (final d in snap.docs) Page.fromSnapshot(d)]);

  /// Makes a note and returns its ID at once: the write queues when offline.
  Future<String> createNote(
    String uid, {
    required Placement placement,
    String title = '',
    String body = '',
  }) async {
    final (id, written) = createNoteWithAck(
      uid,
      placement: placement,
      title: title,
      body: body,
    );
    unawaited(
      written.catchError((Object e) => debugPrint('Could not create note: $e')),
    );
    return id;
  }

  /// [createNote], also returning the write's Future: it completes when the
  /// server confirms the note (never, while offline) and fails if refused.
  /// [id] picks the document ID (default: a random one), so making the same
  /// note twice writes one document.
  (String id, Future<void> written) createNoteWithAck(
    String uid, {
    String? id,
    required Placement placement,
    String title = '',
    String body = '',
  }) {
    final ref = _pages.doc(id);
    final saveId = newSaveId();
    final written = ref.set({
      'kind': PageKind.note.name,
      'title': title,
      'ownerUid': uid,
      'body': body,
      'saveId': saveId,
      'baseSaveId': saveId,
      'lastSaveBy': {uid: saveId},
      'sharedWith': <String>[],
      'newFor': <String>[],
      'folderPos': {uid: placement.toMap()},
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return (ref.id, written);
  }

  Future<void> setTitle(String id, String title) => _pages.doc(id).update({
    'title': title,
    'updatedAt': FieldValue.serverTimestamp(),
  });

  /// Saves a note's text. [baseSaveId] is the save this text was edited from and
  /// [saveId] names this one; the rules refuse the write unless [baseSaveId] is
  /// still the stored one, which is how two edits never silently overwrite each
  /// other. Throws [NoteConflict] when refused.
  Future<void> saveNoteBody(
    String id,
    String body, {
    required String uid,
    required String baseSaveId,
    required String saveId,
  }) async {
    try {
      await _pages.doc(id).update({
        'body': body,
        'baseSaveId': baseSaveId,
        'saveId': saveId,
        'lastSaveBy.$uid': saveId,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') throw const NoteConflict();
      rethrow;
    }
  }

  /// The page as the server has it now (not the offline cache), or null when it
  /// doesn't exist. Throws when offline, or permission-denied when it can't be
  /// read (unshared).
  Future<Page?> fetchFromServer(String id) async {
    final snap = await _pages
        .doc(id)
        .get(const GetOptions(source: Source.server));
    return snap.exists ? Page.fromSnapshot(snap) : null;
  }

  /// Completes once every write queued so far has reached the server, which
  /// happens only online.
  Future<void> waitForPendingWrites() => _db.waitForPendingWrites();

  /// Files the page for [uid] only: touches `folderPos.<uid>` and nothing else,
  /// `updatedAt` included (filing a page isn't a change to the page).
  Future<void> setPlacement(String id, String uid, Placement placement) =>
      _pages.doc(id).update({'folderPos.$uid': placement.toMap()});

  /// Moves the page to Trash. `deletedAt` is a server timestamp, which reads
  /// back as null until the server answers; [Page.inTrash] goes by the field
  /// being present, so the page leaves its lists at once, offline too. Not an
  /// edit to the page, so `updatedAt` stays (same as [setPlacement]).
  Future<void> trashPage(String id) =>
      _pages.doc(id).update({'deletedAt': FieldValue.serverTimestamp()});

  /// Takes the page out of Trash: the field is deleted, never set to null.
  Future<void> restorePage(String id) =>
      _pages.doc(id).update({'deletedAt': FieldValue.delete()});

  /// Permanently deletes [uid]'s own pages that have been in Trash 30 days or
  /// more before [now], and returns how many. [now] is the server's time
  /// ([UserRepository.serverNow]): by a phone's wrong clock a list could lose its
  /// items while it can still be restored. A pending (null) `deletedAt` is
  /// never purged. If the app stops partway, the next start finishes the job.
  /// Pages of a kind this build doesn't support are left for a build that
  /// knows their subcollections. A shopping list goes through [purgeList]; one
  /// that fails (offline, say) is left for the next start.
  Future<int> purgeExpired(String uid, {required DateTime now}) async {
    final cutoff = now.subtract(trashKeep);
    final snap = await _pages.where('ownerUid', isEqualTo: uid).get();
    var count = 0;
    final lists = <String>[];
    for (final d in snap.docs) {
      final page = Page.fromSnapshot(d);
      final at = page.deletedAt;
      if (!page.kind.isSupported ||
          page.ownerUid != uid ||
          at == null ||
          at.isAfter(cutoff)) {
        continue;
      }
      if (page.kind == PageKind.shopping) {
        lists.add(page.id);
        continue;
      }
      deletes.track(d.reference.delete());
      count++;
    }
    for (final id in lists) {
      try {
        if (await purgeList(id, cutoff)) count++;
      } on Object catch (e) {
        debugPrint('Could not empty list $id from Trash: $e');
      }
    }
    return count;
  }

  /// Permanently deletes the shopping list [id] if the server still has it in
  /// Trash since [cutoff] or before, and says whether it did. Everything under
  /// it goes first and the page last, in a write of its own, so when this stops
  /// partway the page is still in Trash and the next start finishes.
  ///
  /// The list may be restored on another device at any time, and deleting its
  /// items couldn't be undone. So this reads only from the server, and each batch
  /// is a transaction that first checks the list is still in Trash.
  @visibleForTesting
  Future<bool> purgeList(String id, DateTime cutoff) async {
    bool expired(Page? page) {
      final at = page?.deletedAt;
      return at != null && !at.isAfter(cutoff);
    }

    if (!expired(await fetchFromServer(id))) return false;
    final page = _pages.doc(id);
    // Goes round again until a whole pass finds nothing, as something may be
    // added under the list meanwhile.
    var found = true;
    while (found) {
      found = false;
      for (final name in ['aisles', 'rememberedItems', 'shoppingEntries']) {
        while (true) {
          final docs =
              (await page
                      .collection(name)
                      .limit(maxBatchWrites)
                      .get(const GetOptions(source: Source.server)))
                  .docs;
          if (docs.isEmpty) break;
          found = true;
          final deleted = await _db.runTransaction((tx) async {
            if (!expired(Page.fromSnapshot(await tx.get(page)))) return false;
            for (final d in docs) {
              tx.delete(d.reference);
            }
            return true;
          });
          if (!deleted) return false;
        }
      }
    }
    deletes.track(page.delete());
    return true;
  }

  /// True while a write to my folders or pages hasn't reached the server: a
  /// query with pending writes, or a delete not yet confirmed (see
  /// [PendingDeletes]).
  Stream<bool> watchPendingWrites(String uid) {
    Stream<bool> pendingIn(Query<Map<String, Object?>> query) => query
        .where('ownerUid', isEqualTo: uid)
        .snapshots(includeMetadataChanges: true)
        .map((snap) => snap.metadata.hasPendingWrites);
    return anyPending(deletes, [
      pendingIn(_db.collection('folders')),
      pendingIn(_pages),
    ]);
  }

  /// True while [deletes] has any unconfirmed or any of [queries] last said
  /// true; emits only changes, starting with the value on listen. A query
  /// counts as false until its first event. [watchPendingWrites] without the
  /// database, for tests.
  @visibleForTesting
  static Stream<bool> anyPending(
    PendingDeletes deletes,
    List<Stream<bool>> queries,
  ) {
    late final StreamController<bool> controller;
    final subscriptions = <StreamSubscription<Object?>>[];
    final pending = [for (final _ in queries) false, deletes.any];
    final del = queries.length;
    var last = false;
    void update(int i, bool value) {
      pending[i] = value;
      final now = pending.any((p) => p);
      if (now != last) {
        last = now;
        controller.add(now);
      }
    }

    controller = StreamController<bool>(
      onListen: () {
        // Read on listen, not on call: a delete may change it in between.
        pending[del] = deletes.any;
        last = deletes.any;
        controller.add(last);
        subscriptions.add(deletes.changes.listen((v) => update(del, v)));
        for (final (i, query) in queries.indexed) {
          subscriptions.add(
            query.listen((v) => update(i, v), onError: controller.addError),
          );
        }
      },
      onCancel: () async {
        for (final s in subscriptions) {
          await s.cancel();
        }
      },
    );
    return controller.stream;
  }
}

final pageRepositoryProvider = Provider<PageRepository>(
  (ref) => PageRepository(
    ref.watch(firestoreProvider),
    deletes: ref.watch(pendingDeletesProvider),
  ),
);

/// The signed-in person's own pages of every kind, trashed ones included: for
/// working out positions and moving a folder's pages. To show pages, use
/// [myPagesProvider].
final allMyPagesProvider = StreamProvider<List<Page>>((ref) {
  final uid = ref.watch(currentUserProvider.select((u) => u.value?.uid));
  if (uid == null) return Stream.value(const []);
  return ref.watch(pageRepositoryProvider).watchMyPages(uid);
});

/// The signed-in person's own pages that this build can show
/// ([PageKind.isSupported]), trashed ones included. It updates a frame after
/// [allMyPagesProvider]: fine to show, not to compare with a write just confirmed.
final myPagesProvider = Provider<AsyncValue<List<Page>>>(
  (ref) => ref
      .watch(allMyPagesProvider)
      .whenData(
        (pages) => [
          for (final p in pages)
            if (p.kind.isSupported) p,
        ],
      ),
);

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_service.dart';
import 'firestore.dart';
import 'models.dart';
import 'positions.dart';

/// folders/{id}: each person's own folders.
class FolderRepository {
  FolderRepository(this._db);

  final FirebaseFirestore _db;

  DocumentReference<Map<String, Object?>> _doc(String id) =>
      _db.collection('folders').doc(id);

  Stream<List<Folder>> watchFolders(String uid) => _db
      .collection('folders')
      .where('ownerUid', isEqualTo: uid)
      .snapshots()
      .map(
        (snap) => [for (final d in snap.docs) Folder.fromSnapshot(d)]
          ..sort(
            (a, b) => comparePositioned(a.position, a.id, b.position, b.id),
          ),
      );

  /// Makes a folder and returns its ID at once: the write queues when offline.
  Future<String> createFolder(
    String uid,
    String name, {
    required double position,
  }) async {
    final ref = _db.collection('folders').doc();
    _logFailure(
      ref.set({
        'ownerUid': uid,
        'name': name,
        'position': position,
        'sortMode': SortMode.manual.name,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }),
    );
    return ref.id;
  }

  Future<void> rename(String id, String name) =>
      _doc(id)
          .update({'name': name, 'updatedAt': FieldValue.serverTimestamp()});

  Future<void> setPosition(String id, double position) => _doc(
    id,
  ).update({'position': position, 'updatedAt': FieldValue.serverTimestamp()});

  Future<void> setSortMode(String id, SortMode mode) => _doc(
    id,
  ).update({'sortMode': mode.name, 'updatedAt': FieldValue.serverTimestamp()});

  /// Deletes [folder] and moves each of [pages] placed in it to Unfiled, keeping
  /// its position. Not a batch: one write for the folder, then one `update()` per
  /// placement, so a page removed meanwhile can't make the folder change fail. A
  /// placement that fails is harmless (a missing folder counts as Unfiled).
  Future<void> deleteFolder(String uid, Folder folder, List<Page> pages) async {
    await _doc(folder.id).delete();
    await _setFolderId(uid, folder.id, pages, null);
  }

  /// Undoes [deleteFolder]: makes the folder again under its old ID and puts
  /// [pages] back into it.
  Future<void> restoreFolder(
    String uid,
    Folder folder,
    List<Page> pages,
  ) async {
    await _doc(folder.id).set({
      'ownerUid': folder.ownerUid,
      'name': folder.name,
      'position': folder.position,
      'sortMode': folder.sortMode.name,
      'createdAt': folder.createdAt == null
          ? FieldValue.serverTimestamp()
          : Timestamp.fromDate(folder.createdAt!),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await _setFolderId(uid, folder.id, pages, folder.id);
  }

  Future<void> _setFolderId(
    String uid,
    String fromFolderId,
    List<Page> pages,
    String? toFolderId,
  ) async {
    for (final page in pages) {
      if (page.placementFor(uid)?.folderId != fromFolderId) continue;
      try {
        await _db.collection('pages').doc(page.id).update({
          'folderPos.$uid.folderId': toFolderId,
        });
      } catch (e) {
        debugPrint('Could not move page ${page.id}: $e');
      }
    }
  }

  void _logFailure(Future<void> write) {
    write.catchError((Object e) => debugPrint('Folder write failed: $e'));
  }
}

final folderRepositoryProvider = Provider<FolderRepository>(
  (ref) => FolderRepository(ref.watch(firestoreProvider)),
);

/// The signed-in person's folders, in order.
final foldersProvider = StreamProvider<List<Folder>>((ref) {
  final uid = ref.watch(currentUserProvider.select((u) => u.value?.uid));
  if (uid == null) return Stream.value(const []);
  return ref.watch(folderRepositoryProvider).watchFolders(uid);
});

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/models.dart';
import 'package:lists/data/page_repository.dart';
import 'package:lists/notes/draft_store.dart';

import '../folders/helpers.dart';

/// Drafts kept in memory, for tests.
class MemoryDraftStore implements DraftStore {
  final drafts = <String, NoteDraft>{};

  @override
  Future<NoteDraft?> read(String pageId) async => drafts[pageId];

  @override
  Future<void> write(NoteDraft draft) async => drafts[draft.pageId] = draft;

  @override
  Future<void> delete(String pageId) async => drafts.remove(pageId);

  @override
  Future<List<NoteDraft>> all() async => [...drafts.values];
}

/// The real repository on a fake database, except that body saves go to
/// [onSave] (default: they succeed without writing), so a test can refuse them
/// or hold them as if offline. Every save is recorded in [saves]. A save to a rescued
/// note is made for real, and isn't.
class ScriptedPages extends PageRepository {
  ScriptedPages(super.db);

  final saves = <({String body, String baseSaveId, String saveId})>[];
  Future<void> Function(int index)? onSave;

  /// When set, a created note's write completes when this does (and fails if
  /// it throws), instead of when the fake database confirms it.
  Future<void> Function()? onCreateWritten;

  /// When set, answers each write of a new note's document in place of the
  /// database's own confirmation; the document is written only if it completes.
  Future<void> Function(Map<String, Object?> fields)? onWriteNew;

  /// When set, answers each sharing of a page; it is shared only if this completes.
  Future<void> Function()? onShare;

  @override
  Future<void> sharePage(String id, String uid) async {
    await onShare?.call();
    await super.sharePage(id, uid);
  }

  /// The IDs of notes created, in order.
  final created = <String>[];

  @override
  Future<void> writeNew(
    DocumentReference<Map<String, Object?>> page,
    Map<String, Object?> fields,
  ) async {
    await onWriteNew?.call(fields);
    await super.writeNew(page, fields);
  }

  @override
  (String, Future<void>) createNoteWithAck(
    String uid, {
    String? id,
    required Placement placement,
    String title = '',
    String body = '',
    List<String> sharedWith = const [],
  }) {
    final (made, written) = super.createNoteWithAck(
      uid,
      id: id,
      placement: placement,
      title: title,
      body: body,
      sharedWith: sharedWith,
    );
    created.add(made);
    final hook = onCreateWritten;
    return (made, hook == null ? written : written.then((_) => hook()));
  }

  @override
  Future<void> saveNoteBody(
    String id,
    String body, {
    required String uid,
    required String baseSaveId,
    required String saveId,
  }) {
    if (id.startsWith('rescue-')) {
      return super.saveNoteBody(
        id,
        body,
        uid: uid,
        baseSaveId: baseSaveId,
        saveId: saveId,
      );
    }
    saves.add((body: body, baseSaveId: baseSaveId, saveId: saveId));
    return onSave?.call(saves.length - 1) ?? Future.value();
  }
}

/// Seeds a note owned by [owner] with the fields saves care about.
Future<void> seedNote(
  FakeFirebaseFirestore db,
  String id, {
  String title = '',
  String body = '',
  String saveId = 's0',
  Map<String, String>? lastSaveBy,
  String? folderId,
  double position = 1024,
  String owner = uid,
  List<String> sharedWith = const [],
  List<String> newFor = const [],
}) => db.collection('pages').doc(id).set({
  'kind': 'note',
  'title': title,
  'ownerUid': owner,
  'body': body,
  'saveId': saveId,
  'baseSaveId': saveId,
  'lastSaveBy': lastSaveBy ?? {owner: saveId},
  'sharedWith': sharedWith,
  'newFor': newFor,
  'folderPos': {
    uid: {'folderId': folderId, 'position': position},
  },
  'createdAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
  'updatedAt': Timestamp.fromDate(DateTime(2026, 1, 1)),
});

Future<Page> loadPage(FakeFirebaseFirestore db, String id) async =>
    Page.fromSnapshot(await db.collection('pages').doc(id).get());

/// Every page whose title is [title].
Future<List<Map<String, Object?>>> pagesTitled(
  FakeFirebaseFirestore db,
  String title,
) async {
  final snap = await db
      .collection('pages')
      .where('title', isEqualTo: title)
      .get();
  return [for (final d in snap.docs) d.data()];
}

FirebaseException firebaseError(String code) =>
    FirebaseException(plugin: 'cloud_firestore', code: code);

/// A [Timer] that runs only when a test calls [fire].
class FakeTimer implements Timer {
  FakeTimer(this.delay, this._callback);

  final Duration delay;
  final void Function() _callback;
  bool _active = true;

  /// Runs the callback now, as if [delay] had passed.
  void fire() {
    expect(_active, isTrue);
    _active = false;
    _callback();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}

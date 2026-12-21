import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_service.dart';
import '../data/models.dart';
import '../data/page_repository.dart';
import '../data/positions.dart';
import 'draft_store.dart';

/// A refused save whose text was saved as a conflicted copy, named [title].
class ConflictCopied implements Exception {
  const ConflictCopied(this.copyId, this.title);

  final String copyId;
  final String title;

  @override
  String toString() => 'ConflictCopied($title)';
}

/// A body over [NoteSaver.maxBodyBytes]: not saved.
class NoteTooLong implements Exception {
  const NoteTooLong();

  @override
  String toString() => 'NoteTooLong';
}

/// Saves note bodies so that no edit is lost: each save's text is kept on the
/// device (a [NoteDraft]) until the server confirms it, a refused save becomes a
/// conflicted copy, and [reconcile] settles drafts left by an earlier run.
class NoteSaver {
  NoteSaver(
    this.pages,
    this.drafts,
    this.uid, {
    Future<void> Function()? waitForPendingWrites,
    Future<Page?> Function(String id)? fetchFromServer,
  }) : _waitForPendingWrites =
           waitForPendingWrites ?? pages.waitForPendingWrites,
       _fetchFromServer = fetchFromServer ?? pages.fetchFromServer;

  final PageRepository pages;
  final DraftStore drafts;
  final String uid;
  final Future<void> Function() _waitForPendingWrites;
  final Future<Page?> Function(String id) _fetchFromServer;

  /// A document holds up to 1 MiB; this leaves room for the other fields.
  static const maxBodyBytes = 900000;

  static bool isTooLong(String body) => utf8.encode(body).length > maxBodyBytes;

  /// Draft reads and writes run one at a time, in the order asked, so a check
  /// and the delete that follows it can't straddle another save's write.
  Future<void> _queue = Future.value();

  Future<T> _serial<T>(Future<T> Function() step) {
    final result = _queue.then((_) => step());
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// Saves [body] as save [saveId], edited from save [baseSaveId]. Completes
  /// when the server confirms it (never, while offline). Throws [NoteTooLong]
  /// without saving; [ConflictCopied] when refused and this call made the copy;
  /// rethrows other failures, keeping the draft. A refused save whose draft is
  /// already gone (an earlier refusal in the same chain made the copy) completes
  /// quietly.
  Future<void> save(
    Page page,
    String body, {
    required String baseSaveId,
    required String saveId,
  }) async {
    if (isTooLong(body)) throw const NoteTooLong();
    await _serial(
      () => drafts.write(
        NoteDraft(
          pageId: page.id,
          body: body,
          baseSaveId: baseSaveId,
          saveId: saveId,
        ),
      ),
    );
    try {
      await pages.saveNoteBody(
        page.id,
        body,
        uid: uid,
        baseSaveId: baseSaveId,
        saveId: saveId,
      );
    } on NoteConflict {
      final copy = await _serial(() async {
        final draft = await drafts.read(page.id);
        if (draft == null) return null;
        final copy = await _copy(page, draft.body);
        await drafts.delete(page.id);
        return copy;
      });
      if (copy != null) throw copy;
      return;
    }
    await _serial(() async {
      // A newer save may have replaced the draft; it is still unconfirmed,
      // even when its text is the same as this one's.
      if ((await drafts.read(page.id))?.saveId == saveId) {
        await drafts.delete(page.id);
      }
    });
  }

  /// Settles the drafts an earlier run left, once online and every queued write
  /// has settled: a save that landed drops its draft, one that didn't becomes a
  /// conflicted copy, and the text of a page that is gone or unshared becomes a
  /// new private note in Unfiled. A draft whose page can't be fetched is kept.
  Future<void> reconcile() async {
    if ((await drafts.all()).isEmpty) return;
    await _waitForPendingWrites();
    for (final draft in await drafts.all()) {
      final Page? server;
      try {
        server = await _fetchFromServer(draft.pageId);
      } on FirebaseException catch (e) {
        if (e.code != 'permission-denied') continue;
        await _settle(draft, () => _newUnfiled(draft.body));
        continue;
      } on Object {
        continue;
      }
      if (server == null) {
        await _settle(draft, () => _newUnfiled(draft.body));
      } else if (server.lastSaveBy[uid] == draft.saveId ||
          server.body == draft.body) {
        await _settle(draft, () async {});
      } else {
        await _settle(draft, () => _copy(server!, draft.body));
      }
    }
  }

  /// Runs [action] and deletes [draft], unless a save since replaced it (that
  /// save settles itself).
  Future<void> _settle(NoteDraft draft, Future<void> Function() action) =>
      _serial(() async {
        if ((await drafts.read(draft.pageId))?.saveId != draft.saveId) return;
        await action();
        await drafts.delete(draft.pageId);
      });

  /// "<title> (conflicted copy)" holding [body], right after [original] in its
  /// folder for this user.
  Future<ConflictCopied> _copy(Page original, String body) async {
    final title = '${original.displayTitle} (conflicted copy)';
    final at = original.placementFor(uid);
    final siblings = await _positionsIn(at?.folderId, except: original.id);
    final double position;
    if (at == null) {
      position = positionAfter(siblings.isEmpty ? null : siblings.last);
    } else {
      final next = siblings.where((p) => p > at.position).firstOrNull;
      position = next == null
          ? positionAfter(at.position)
          : positionBetween(at.position, next) ?? at.position;
    }
    final id = await pages.createNote(
      uid,
      placement: Placement(folderId: at?.folderId, position: position),
      title: title,
      body: body,
    );
    return ConflictCopied(id, title);
  }

  /// A page's text with nowhere to go back to: a new private note at the end of
  /// Unfiled.
  Future<void> _newUnfiled(String body) async {
    final positions = await _positionsIn(null);
    await pages.createNote(
      uid,
      placement: Placement(
        folderId: null,
        position: positionAfter(positions.isEmpty ? null : positions.last),
      ),
      title: 'Untitled (conflicted copy)',
      body: body,
    );
  }

  /// The positions of my pages filed in [folderId] (null = Unfiled), ascending.
  Future<List<double>> _positionsIn(String? folderId, {String? except}) async {
    final mine = await pages.watchMyPages(uid).first;
    return [
      for (final p in mine)
        if (p.placementFor(uid) case final at?
            when p.id != except && at.folderId == folderId)
          at.position,
    ]..sort();
  }
}

/// The signed-in person's saver.
final noteSaverProvider = Provider<NoteSaver>((ref) {
  final uid =
      ref.watch(currentUserProvider.select((u) => u.value?.uid)) ??
      ref.read(authServiceProvider).current?.uid ??
      '';
  return NoteSaver(
    ref.watch(pageRepositoryProvider),
    ref.watch(draftStoreProvider),
    uid,
  );
});

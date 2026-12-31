import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_service.dart';
import '../data/models.dart';
import '../data/page_repository.dart';
import '../data/positions.dart';
import 'draft_store.dart';

/// A refused save whose text was saved as a conflicted copy, named [title].
class ConflictCopied implements Exception {
  const ConflictCopied(this.pageId, this.draftSaveId, this.copyId, this.title);

  /// The page whose save was refused.
  final String pageId;

  /// The save whose draft the copy holds: the copy has every edit up to it.
  final String draftSaveId;

  final String copyId;
  final String title;

  @override
  String toString() => 'ConflictCopied($title)';
}

/// A refused save whose copy couldn't be made yet ([cause]: offline, or the
/// copy was refused). Its text stays on the device; a later retry or
/// [NoteSaver.reconcile] makes the copy and announces it on
/// [NoteSaver.copies].
class CopyNotMade implements Exception {
  const CopyNotMade(this.cause);

  final Object cause;

  @override
  String toString() => 'CopyNotMade($cause)';
}

/// A save not made because the page's draft is from another chain of saves
/// (its saveId isn't the save's base): writing over it would lose its text.
/// The save's text is kept as [copy] instead; the editor should switch to
/// [draft]'s text and base.
class DraftPending implements Exception {
  const DraftPending(this.draft, {this.copy});

  final NoteDraft draft;

  /// The conflicted copy [NoteSaver.save] made of the text it didn't save;
  /// null when that text was the draft's.
  final ConflictCopied? copy;

  @override
  String toString() => 'DraftPending(${draft.saveId})';
}

/// A refused save whose page is gone or no longer shared with me: its text is in a
/// private note of mine.
class NoteRescued implements Exception {
  const NoteRescued();

  @override
  String toString() => 'NoteRescued';
}

/// A body over [NoteSaver.maxBodyBytes]: not saved.
class NoteTooLong implements Exception {
  const NoteTooLong();

  @override
  String toString() => 'NoteTooLong';
}

/// Makes the note, under the given ID, that keeps a draft's text: what to announce
/// (a conflicted copy) and the write.
typedef _Keep = Future<(ConflictCopied?, Future<void>)> Function(
  NoteDraft draft,
  String id,
);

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
    Timer Function(Duration, void Function())? startTimer,
  }) : _waitForPendingWrites =
           waitForPendingWrites ?? pages.waitForPendingWrites,
       _fetchFromServer = fetchFromServer ?? pages.fetchFromServer,
       _startTimer = startTimer ?? Timer.new {
    unawaited(
      _countDrafts().catchError(
        (Object e) => debugPrint('Could not list drafts: $e'),
      ),
    );
  }

  final PageRepository pages;
  final DraftStore drafts;
  final String uid;
  final Future<void> Function() _waitForPendingWrites;
  final Future<Page?> Function(String id) _fetchFromServer;
  final Timer Function(Duration, void Function()) _startTimer;

  /// The first wait before retrying a [reconcile] that couldn't reach the
  /// server; each retry doubles it, up to [maxRetryDelay].
  static const firstRetryDelay = Duration(seconds: 5);
  static const maxRetryDelay = Duration(minutes: 5);

  /// A document holds up to 1 MiB; this leaves room for the other fields.
  static const maxBodyBytes = 900000;

  /// What a rescued note is called ([NoteRescued]).
  static const rescuedTitle = 'Untitled (conflicted copy)';

  static bool isTooLong(String body) => utf8.encode(body).length > maxBodyBytes;

  /// Draft reads and writes run one at a time, in the order asked, so a check
  /// and the delete that follows it can't straddle another save's write.
  Future<void> _queue = Future.value();

  Future<T> _serial<T>(Future<T> Function() step) {
    final result = _queue.then((_) => step());
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// The saveIds of drafts whose copy is written but not yet confirmed: their
  /// drafts stay until it is, and nothing else settles them meanwhile.
  final _settling = <String>{};

  /// Page ID to the end of the latest [_settle] of its drafts: they take turns, so
  /// that a rescue finds the one before it.
  final _turns = <String, Future<void>>{};

  /// The saves of this run, each with the save it was edited from.
  final _bases = <String, String>{};

  /// The rescued notes of this run, by the save each last took its text from.
  final _rescued = <String, ({String id, String body})>{};

  Future<void>? _reconciling;
  Timer? _retry;
  Duration _retryDelay = firstRetryDelay;
  bool _disposed = false;

  /// The pages with a draft, kept as each draft is written and deleted.
  final _draftPages = <String>{};
  final _hasDrafts = ValueNotifier(false);

  /// True while any of this account's note text is only on the device: a
  /// draft exists, whether its save is on its way, refused, failed, or left
  /// by an earlier run. Starts from the store's drafts.
  ValueListenable<bool> get hasDrafts => _hasDrafts;

  void _draftsChanged() => _hasDrafts.value = _draftPages.isNotEmpty;

  /// Reads which pages have a draft, in turn with the draft writes and deletes, so
  /// none is missed. The saver from before a sign-out may have cleared some of the
  /// same account's.
  Future<void> _countDrafts() => _serial(() async {
    final kept = {for (final d in await drafts.all()) d.pageId};
    _draftPages
      ..clear()
      ..addAll(kept);
    _draftsChanged();
  });

  /// Every draft write and delete goes through these two (inside [_serial]).
  Future<void> _writeDraft(NoteDraft draft) async {
    // Counted before the write starts: a draft half-written is still unsynced.
    _draftPages.add(draft.pageId);
    _draftsChanged();
    await drafts.write(draft);
  }

  Future<void> _deleteDraft(String pageId) async {
    await drafts.delete(pageId);
    _draftPages.remove(pageId);
    _draftsChanged();
  }

  final _copies = StreamController<ConflictCopied>.broadcast();
  final _landed =
      StreamController<({String pageId, String saveId})>.broadcast();

  /// Each draft that [reconcile] found had landed (the server has its save)
  /// and cleared: an editor based on that save is the server's again.
  Stream<({String pageId, String saveId})> get landed => _landed.stream;

  /// Every conflicted copy this saver makes, whichever path made it (a refused
  /// save, a retry, or [reconcile]), once the copy is confirmed. A copy made by
  /// [save] is also thrown from it.
  Stream<ConflictCopied> get copies => _copies.stream;

  /// Saves [body] as save [saveId], edited from save [baseSaveId]. Completes
  /// when the server confirms it (never, while offline).
  ///
  /// The page's draft is overwritten only by text that grew from it: there
  /// must be no draft, or the draft must be save [baseSaveId]. Otherwise
  /// throws [DraftPending] and saves nothing, keeping [body] as a conflicted
  /// copy (unless it is the draft's text).
  ///
  /// Also throws, keeping the draft unless said otherwise:
  /// - [NoteTooLong]: nothing saved;
  /// - [ConflictCopied]: refused, and this call made the copy (the draft goes);
  /// - [CopyNotMade]: refused, and the copy couldn't be made yet; a retry or
  ///   [reconcile] makes it and announces it on [copies];
  /// - [NoteRescued]: refused because the page is gone or no longer shared with me,
  ///   and this call put its text in a private note (the draft goes);
  /// - any other failure of the save itself, rethrown.
  ///
  /// A refused save whose draft is already gone, or being settled (an earlier
  /// refusal in the same chain keeps its text), completes quietly.
  Future<void> save(
    Page page,
    String body, {
    required String baseSaveId,
    required String saveId,
  }) async {
    if (isTooLong(body)) throw const NoteTooLong();
    final sending = Completer<void>();
    _unsent.add(sending.future);
    void sent() {
      if (_unsent.remove(sending.future)) sending.complete();
    }

    try {
      await _save(
        page,
        body,
        baseSaveId: baseSaveId,
        saveId: saveId,
        onSent: sent,
      );
    } finally {
      sent();
    }
  }

  /// The saves not sent yet: each writes its draft first.
  final _unsent = <Future<void>>{};

  /// Completes once every [save] made so far has been sent, or couldn't be. A write to
  /// the page made right after a save would otherwise overtake it.
  Future<void> sent() => Future.wait([..._unsent]);

  /// [save], calling [onSent] once the save is on its way.
  Future<void> _save(
    Page page,
    String body, {
    required String baseSaveId,
    required String saveId,
    required void Function() onSent,
  }) async {
    // The draft is written first, with nothing awaited before it but the
    // check that it may be (an app closing may give it only moments).
    final pending = await _serial(() async {
      final draft = await drafts.read(page.id);
      if (draft != null && draft.saveId != baseSaveId) return draft;
      _bases[saveId] = baseSaveId;
      await _writeDraft(
        NoteDraft(
          pageId: page.id,
          body: body,
          baseSaveId: baseSaveId,
          saveId: saveId,
        ),
      );
      return null;
    });
    if (pending != null) {
      // Kept here, not by the editor, which may be closing.
      final copy = body == pending.body ? null : await copyText(page, body);
      throw DraftPending(pending, copy: copy);
    }
    try {
      final written = pages.saveNoteBody(
        page.id,
        body,
        uid: uid,
        baseSaveId: baseSaveId,
        saveId: saveId,
      );
      onSent();
      await written;
    } on NoteConflict {
      // Any draft is fine here: a newer one in the same chain is refused too.
      final ConflictCopied? copy;
      var rescued = false;
      try {
        copy = await _settle(
          page.id,
          null,
          keep: () async {
            final current = await _fetchReadable(page.id);
            rescued = current == null;
            return _keepFor(current);
          },
        );
      } catch (e) {
        // The draft is kept. Unless refused outright, the signal likely
        // dropped: settle it with reconcile's retry.
        if (!_isRefusal(e)) _scheduleRetry();
        throw CopyNotMade(e);
      }
      if (copy != null) throw copy;
      if (rescued) throw const NoteRescued();
      return;
    }
    await _serial(() async {
      // A newer save may have replaced the draft; it is still unconfirmed,
      // even when its text is the same as this one's.
      if ((await drafts.read(page.id))?.saveId == saveId) {
        await _deleteDraft(page.id);
      }
    });
  }

  /// [pageId]'s draft, read in turn with the saves' draft writes, so a save
  /// still being made is seen.
  Future<NoteDraft?> draftFor(String pageId) =>
      _serial(() => drafts.read(pageId));

  /// Settles the drafts left unconfirmed (by an earlier run, or by saves that
  /// got no answer), once online and every write queued before has settled: a
  /// save that landed drops its draft, one that didn't becomes a conflicted
  /// copy, and the text of a page that is gone or unshared becomes a new
  /// private note in Unfiled. A draft whose page can't be fetched is kept and
  /// tried again later, waiting longer each time. Only one runs at a time.
  Future<void> reconcile() =>
      _reconciling ??= _reconcile().whenComplete(() => _reconciling = null);

  Future<void> _reconcile() async {
    _retry?.cancel();
    _retry = null;
    // Only drafts from before the wait: saves made during it may not be
    // answered yet, and they settle themselves.
    final pending = await drafts.all();
    if (pending.isEmpty) {
      await _countDrafts();
      _retryDelay = firstRetryDelay;
      return;
    }
    await _waitForPendingWrites();
    var unreachable = false;
    for (final draft in pending) {
      Page? server;
      try {
        server = await _fetchReadable(draft.pageId);
      } on Object {
        unreachable = true;
        continue;
      }
      final current = server;
      try {
        if (current != null &&
            (current.lastSaveBy[uid] == draft.saveId ||
                current.body == draft.body)) {
          await _settle(draft.pageId, draft.saveId); // it landed
        } else {
          await _settle(
            draft.pageId,
            draft.saveId,
            keep: () async => _keepFor(current),
          );
        }
      } on Object catch (e) {
        // The draft is kept. Offline meanwhile, it waits for a retry; refused,
        // for the next reconcile.
        if (e is FirebaseException && !_isRefusal(e)) {
          unreachable = true;
        } else {
          debugPrint('Could not settle the draft for ${draft.pageId}: $e');
        }
      }
    }
    // Drafts written since the list was taken (a refused save whose copy
    // failed, while a retry joined this run) aren't settled by it: try again.
    await _countDrafts();
    final known = {for (final d in pending) d.saveId};
    final newer = (await drafts.all()).any((d) => !known.contains(d.saveId));
    if (unreachable || newer) {
      _scheduleRetry();
    } else {
      _retryDelay = firstRetryDelay;
    }
  }

  static bool _isRefusal(Object e) =>
      e is FirebaseException && e.code == 'permission-denied';

  /// Runs [reconcile] after [_retryDelay], then doubles the delay (up to
  /// [maxRetryDelay]). Does nothing if a retry is already waiting.
  void _scheduleRetry() {
    if (_disposed || _retry != null) return;
    _retry = _startTimer(_retryDelay, () {
      _retry = null;
      unawaited(
        reconcile().catchError(
          (Object e) => debugPrint('Could not settle drafts: $e'),
        ),
      );
    });
    final doubled = _retryDelay * 2;
    _retryDelay = doubled > maxRetryDelay ? maxRetryDelay : doubled;
  }

  /// Stops retrying (sign-out, or another account).
  void dispose() {
    _disposed = true;
    unawaited(_copies.close());
    unawaited(_landed.close());
    _retry?.cancel();
    _retry = null;
  }

  /// Settles [pageId]'s draft, if it is still save [saveId] (any save, when
  /// null) and isn't already being settled.
  ///
  /// [keep] says how to make the note that keeps its text (none, when the save
  /// landed): its ID is `<prefix>-<the draft's saveId>`, so the same draft always
  /// makes the same note. It is asked only once the draft is ours to settle. If
  /// that note already exists (an earlier run's write landed after it closed),
  /// nothing is made. The draft is deleted once the note is confirmed, and only if
  /// no newer save replaced it meanwhile. If the check or the write fails, the
  /// draft is kept for the next [reconcile] and the error is thrown. Returns the
  /// conflicted copy, if one was made.
  Future<ConflictCopied?> _settle(
    String pageId,
    String? saveId, {
    Future<(String prefix, _Keep write)> Function()? keep,
  }) async {
    final draft = await _serial(() async {
      final draft = await drafts.read(pageId);
      if (draft == null ||
          _settling.contains(draft.saveId) ||
          (saveId != null && draft.saveId != saveId)) {
        return null;
      }
      if (keep == null) {
        await _deleteDraft(pageId);
        if (!_disposed) _landed.add((pageId: pageId, saveId: draft.saveId));
        return null;
      }
      // Marked before the first await, so a refusal arriving meanwhile skips it.
      _settling.add(draft.saveId);
      return draft;
    });
    if (draft == null || keep == null) return null;
    final before = _turns[pageId];
    final turn = Completer<void>();
    _turns[pageId] = turn.future;
    try {
      await before;
      // Outside the queue: these wait on the server, and later saves mustn't.
      final (prefix, write) = await keep();
      final id = '$prefix-${draft.saveId}';
      ConflictCopied? copy;
      if (!await _existsOnServer(id)) {
        final (made, written) = await write(draft, id);
        copy = made;
        await written;
        if (made != null && !_disposed) _copies.add(made);
      }
      await _serial(() async {
        if ((await drafts.read(pageId))?.saveId == draft.saveId) {
          await _deleteDraft(pageId);
        }
      });
      return copy;
    } finally {
      _settling.remove(draft.saveId);
      turn.complete();
      if (_turns[pageId] == turn.future) _turns.remove(pageId)?.ignore();
    }
  }

  /// Page [id] as the server has it, or null when it is gone or I may not read it
  /// (unshared; the rules refuse reading a page that isn't there, too). Throws when
  /// offline.
  Future<Page?> _fetchReadable(String id) async {
    try {
      return await _fetchFromServer(id);
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') return null;
      rethrow;
    }
  }

  Future<bool> _existsOnServer(String id) async =>
      await _fetchReadable(id) != null;

  /// How to keep a draft whose page is [current] on the server: as a conflicted copy
  /// beside it, or, when I can't read it (null), as a private note.
  (String prefix, _Keep write) _keepFor(Page? current) => current == null
      ? ('rescue', _rescue)
      : ('copy', (draft, id) => _copy(current, draft, id));

  /// "<title> (conflicted copy)" holding [draft]'s text, right after
  /// [original] in its folder for this user, and shared with everyone else on it.
  Future<(ConflictCopied?, Future<void>)> _copy(
    Page original,
    NoteDraft draft,
    String id,
  ) async {
    final title = _copyTitle(original);
    final (_, written) = pages.createNoteWithAck(
      uid,
      id: id,
      placement: await _placementAfter(original),
      title: title,
      body: draft.body,
      sharedWith: original.othersOn(uid),
    );
    return (ConflictCopied(original.id, draft.saveId, id, title), written);
  }

  /// Saves [body], text that has no draft, as a conflicted copy of [original]
  /// (placed and shared as [_copy] does). The write queues in the offline cache,
  /// so the text is kept even before the server has it. For [DraftPending]: the
  /// editor's text that the waiting draft is about to replace.
  Future<ConflictCopied> copyText(Page original, String body) async {
    final title = _copyTitle(original);
    Placement placement;
    try {
      placement = await _placementAfter(original)
          .timeout(const Duration(seconds: 2));
    } on Object {
      // Its text must still be kept: right after the original, unchecked.
      final at = original.placementFor(uid);
      placement = Placement(
        folderId: at?.folderId,
        position: positionAfter(at?.position),
      );
    }
    final id = await pages.createNote(
      uid,
      placement: placement,
      title: title,
      body: body,
      sharedWith: original.othersOn(uid),
    );
    return ConflictCopied(original.id, '', id, title);
  }

  static String _copyTitle(Page original) =>
      '${original.displayTitle} (conflicted copy)';

  /// Right after [original] in its folder for this user (between it and the
  /// next page), or at the end of Unfiled if it has no place yet.
  Future<Placement> _placementAfter(Page original) async {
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
    return Placement(folderId: at?.folderId, position: position);
  }

  /// Keeps [draft]'s text, which has nowhere to go back to: in the note that an
  /// earlier save of the same typing was rescued to, or in a new one.
  Future<(ConflictCopied?, Future<void>)> _rescue(
    NoteDraft draft,
    String id,
  ) async {
    Future<void> kept(String noteId, Future<void> written) async {
      await written;
      _rescued[draft.saveId] = (id: noteId, body: draft.body);
    }

    final earlier = _rescuedBefore(draft);
    if (earlier != null) {
      final note = await _fetchReadable(earlier.id);
      // Not if I have changed it since, or thrown it away.
      if (note != null && !note.inTrash && note.body == earlier.body) {
        final written = pages.saveNoteBody(
          note.id,
          draft.body,
          uid: uid,
          baseSaveId: note.saveId,
          saveId: pages.newSaveId(),
        );
        return (null, kept(note.id, written));
      }
    }
    return (null, kept(id, _newUnfiled(draft.body, id)));
  }

  /// The rescued note holding the text that [draft] was typed on from.
  ({String id, String body})? _rescuedBefore(NoteDraft draft) {
    String? save = draft.baseSaveId;
    while (save != null) {
      if (_rescued[save] case final note?) return note;
      save = _bases[save];
    }
    return null;
  }

  /// A new private note at the end of Unfiled.
  Future<void> _newUnfiled(String body, String id) async {
    final positions = await _positionsIn(null);
    final (_, written) = pages.createNoteWithAck(
      uid,
      id: id,
      placement: Placement(
        folderId: null,
        position: positionAfter(positions.isEmpty ? null : positions.last),
      ),
      title: rescuedTitle,
      body: body,
    );
    await written;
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
  final saver = NoteSaver(
    ref.watch(pageRepositoryProvider),
    ref.watch(draftStoreProvider),
    uid,
  );
  ref.onDispose(saver.dispose);
  return saver;
});

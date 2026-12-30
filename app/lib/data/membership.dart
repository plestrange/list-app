import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_service.dart';
import '../notes/note_saver.dart';
import 'page_repository.dart';
import 'firestore.dart';
import 'household_repository.dart';
import 'user_repository.dart';

/// Whether the signed-in account is on the allowlist (a document at members/{uid}).
/// [unknown] means the answer is still on its way: a missing document in the
/// offline cache proves nothing.
enum Membership { member, notMember, unknown }

Stream<Membership> watchMembership(FirebaseFirestore db, String uid) => db
    .collection('members')
    .doc(uid)
    .snapshots(includeMetadataChanges: true)
    .map(
      (snap) => snap.exists
          ? Membership.member
          : snap.metadata.isFromCache
          ? Membership.unknown
          : Membership.notMember,
    )
    .distinct();

/// Membership of whoever is signed in; [Membership.unknown] when no one is.
final membershipProvider = StreamProvider<Membership>((ref) {
  final uid = ref.watch(currentUserProvider.select((u) => u.value?.uid));
  if (uid == null) return Stream.value(Membership.unknown);
  return watchMembership(ref.watch(firestoreProvider), uid);
});

/// The household [uid]'s members document names, or null when it names none that can
/// be used.
Stream<String?> watchHouseholdId(FirebaseFirestore db, String uid) =>
    householdIdsFrom(
      db
          .collection('members')
          .doc(uid)
          .snapshots(includeMetadataChanges: true)
          .map(
            (snap) => (
              exists: snap.exists,
              fromCache: snap.metadata.isFromCache,
              householdId: snap.data()?['householdId'],
            ),
          ),
    );

/// The household IDs in [snaps] of a members document. Says nothing while the
/// document is only missing from the offline cache, as in [watchMembership]. The ID is
/// typed by hand in the console: one that can't be a document ID gives null, as does
/// one with stray spaces, which would quietly make a household of its own.
@visibleForTesting
Stream<String?> householdIdsFrom(
  Stream<({bool exists, bool fromCache, Object? householdId})> snaps,
) => snaps.where((snap) => snap.exists || !snap.fromCache).map((snap) {
  final id = snap.householdId;
  final usable =
      id is String &&
      id.isNotEmpty &&
      id == id.trim() &&
      !id.contains('/') &&
      id != '.' &&
      id != '..';
  return usable ? id : null;
}).distinct();

/// The household of whoever is signed in; null when no one is, or they have none.
final householdIdProvider = StreamProvider<String?>((ref) {
  final uid = ref.watch(currentUserProvider.select((u) => u.value?.uid));
  if (uid == null) return Stream.value(null);
  return watchHouseholdId(ref.watch(firestoreProvider), uid);
});

/// The one place for what the app does once per sign-in, as soon as the account is
/// known to be a member (and never before: every write needs the membership).
/// Watched by the app's root widget.
final postMembershipProvider = Provider<void>((ref) {
  ref.listen(membershipProvider, (previous, next) {
    if (next.value != Membership.member ||
        previous?.value == Membership.member) {
      return;
    }
    final user = ref.read(authServiceProvider).current;
    if (user == null) return;
    // Later stages add their startup writes here, each kept off the others' way.
    final users = ref.read(userRepositoryProvider);
    final userSaved = users
        .ensureUser(user)
        .catchError(
          (Object e) => debugPrint('Could not save the user document: $e'),
        );
    // Note text left unconfirmed by an earlier run; waits until online.
    unawaited(
      ref
          .read(noteSaverProvider)
          .reconcile()
          .catchError((Object e) => debugPrint('Could not settle drafts: $e')),
    );
    // Empties my Trash of pages deleted 30 or more days ago by the server's clock,
    // which is read through the user document. Offline this waits.
    final pages = ref.read(pageRepositoryProvider);
    Future<void> emptyTrash() async {
      try {
        await userSaved;
        await pages.purgeExpired(
          user.uid,
          now: await users.serverNow(user.uid),
        );
      } on Object catch (e) {
        debugPrint('Could not empty Trash: $e');
      }
    }

    unawaited(emptyTrash());
  }, fireImmediately: true);
  // Joins the household, also when its ID is added while the app is open. An ID
  // comes from the members document, so whoever has one is a member.
  ref.listen(householdIdProvider, (previous, next) {
    final hid = next.value;
    if (hid == null || hid == previous?.value) return;
    final user = ref.read(authServiceProvider).current;
    if (user == null) return;
    unawaited(
      ref
          .read(householdRepositoryProvider)
          .join(hid, user.uid)
          .catchError(
            (Object e) => debugPrint('Could not join the household: $e'),
          ),
    );
  }, fireImmediately: true);
});

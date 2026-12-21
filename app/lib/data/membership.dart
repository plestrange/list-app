import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_service.dart';
import '../notes/note_saver.dart';
import 'page_repository.dart';
import 'firestore.dart';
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
    unawaited(
      ref
          .read(userRepositoryProvider)
          .ensureUser(user)
          .catchError(
            (Object e) => debugPrint('Could not save the user document: $e'),
          ),
    );
    // Note text left unconfirmed by an earlier run; waits until online.
    unawaited(
      ref
          .read(noteSaverProvider)
          .reconcile()
          .catchError((Object e) => debugPrint('Could not settle drafts: $e')),
    );
    // Empties my Trash of pages deleted 30 or more days ago.
    unawaited(
      ref
          .read(pageRepositoryProvider)
          .purgeExpired(user.uid)
          .then<void>((_) {})
          .catchError((Object e) => debugPrint('Could not empty Trash: $e')),
    );
  }, fireImmediately: true);
});

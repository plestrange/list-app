import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/home/collapsed_sections.dart';
import 'package:lists/auth/auth_service.dart';
import 'package:lists/data/firestore.dart';
import 'package:lists/data/pending_deletes.dart';
import 'package:lists/main.dart';
import 'package:lists/notes/draft_store.dart';

import 'notes/helpers.dart';

/// An [AuthService] for tests: starts with [user] signed in (or no one), and
/// answers the next sign-in with [nextResult].
class FakeAuth implements AuthService {
  FakeAuth({this.user, this.nextResult = SignInResult.signedIn});

  static const signedInUser = AppUser(
    uid: 'u1',
    name: 'Pat',
    email: 'p@example.com',
  );

  AppUser? user;
  SignInResult nextResult;
  final _changes = StreamController<AppUser?>.broadcast();

  @override
  AppUser? get current => user;

  @override
  Stream<AppUser?> get changes => _changes.stream;

  @override
  Future<SignInResult> signIn() async {
    if (nextResult == SignInResult.signedIn) {
      user = signedInUser;
      _changes.add(user);
    }
    return nextResult;
  }

  @override
  Future<void> signOut() async {
    user = null;
    _changes.add(null);
  }
}

/// Runs the app on [auth] and [db]. By default [db] is empty except for a members
/// document for the signed-in user (or for [FakeAuth.signedInUser], for a test
/// that signs in), so they get past the members gate. [settle] false pumps once,
/// for screens with a spinner that never stops. Unsaved note text goes to
/// [drafts], by default a fresh in-memory store.
Future<void> pumpApp(
  WidgetTester tester,
  FakeAuth auth, {
  FakeFirebaseFirestore? db,
  List<Override> overrides = const [],
  DraftStore? drafts,
  CollapsedStore? collapsed,
  bool settle = true,
}) async {
  if (db == null) {
    db = FakeFirebaseFirestore();
    await db
        .collection('members')
        .doc((auth.user ?? FakeAuth.signedInUser).uid)
        .set({'name': 'Test', 'householdId': 'home'});
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authServiceProvider.overrideWithValue(auth),
        firestoreProvider.overrideWithValue(db),
        // The fake database has no waitForPendingWrites for the startup sync.
        pendingDeletesProvider.overrideWithValue(PendingDeletes()),
        draftStoreProvider.overrideWithValue(drafts ?? MemoryDraftStore()),
        collapsedStoreProvider.overrideWithValue(
          collapsed ?? MemoryCollapsedStore(),
        ),
        ...overrides,
      ],
      child: const ListsApp(),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

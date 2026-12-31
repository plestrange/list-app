import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/home/collapsed_sections.dart';
import 'package:lists/home/home_tab.dart';
import 'package:lists/home/reorder_tip.dart';
import 'package:lists/auth/auth_service.dart';
import 'package:lists/data/firestore.dart';
import 'package:lists/data/pending_deletes.dart';
import 'package:lists/main.dart';
import 'package:lists/notes/draft_store.dart';
import 'package:lists/shopping/aisle_rules.dart';
import 'package:lists/shopping/list_providers.dart';
import 'package:lists/shopping/store_filter.dart';
import 'package:lists/theme_choice.dart';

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

/// A small stand-in for the shipped aisle rules.
final testRules = AisleRules.fromJson({
  'aisles': [
    {
      'key': 'produce',
      'name': 'Produce',
      'phrases': ['onions', 'peppers', 'apples'],
    },
    {
      'key': 'dairy-eggs',
      'name': 'Dairy & eggs',
      'phrases': ['milk', 'eggs'],
    },
    {
      'key': 'pantry',
      'name': 'Pantry',
      'exact': ['pepper'],
      'phrases': ['rice', 'onion powder'],
    },
  ],
});

/// Runs the app on [auth] and [db]. By default [db] is empty except for a members
/// document for the signed-in user (or for [FakeAuth.signedInUser], for a test
/// that signs in), so they get past the members gate. [settle] false pumps once,
/// for screens with a spinner that never stops. Unsaved note text goes to
/// [drafts], by default a fresh in-memory store. The aisle rules are [testRules],
/// or missing when [aisleRules] is false.
Future<void> pumpApp(
  WidgetTester tester,
  FakeAuth auth, {
  FakeFirebaseFirestore? db,
  List<Override> overrides = const [],
  DraftStore? drafts,
  CollapsedStore? collapsed,
  FilterStore? filter,
  TabStore? tab,
  ThemeStore? theme,
  ThemeMode startTheme = ThemeMode.system,
  TipStore? tip,
  bool settle = true,
  bool aisleRules = true,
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
        tabStoreProvider.overrideWithValue(tab ?? MemoryTabStore()),
        startThemeProvider.overrideWithValue(startTheme),
        // Already dismissed, unless a test is about it.
        tipStoreProvider.overrideWithValue(
          tip ?? MemoryTipStore(wasSeen: true),
        ),
        themeStoreProvider.overrideWithValue(theme ?? MemoryThemeStore()),
        filterStoreProvider.overrideWithValue(filter ?? MemoryFilterStore()),
        // Assets never load under `flutter test --platform chrome`.
        aisleRulesProvider.overrideWith((ref) => aisleRules ? testRules : null),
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

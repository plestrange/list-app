import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/auth/auth_service.dart';
import 'package:lists/data/membership.dart';

import 'fake_auth.dart';

void main() {
  testWidgets('a signed-in non-member sees the not-set-up screen with their '
      'account ID', (t) async {
    final db = FakeFirebaseFirestore();
    await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser), db: db);
    expect(find.text("This account isn't set up for Lists"), findsOneWidget);
    expect(find.text(FakeAuth.signedInUser.uid), findsOneWidget);
    expect(find.text('Unfiled'), findsNothing);
    expect((await db.doc('users/u1').get()).exists, isFalse);
  });

  testWidgets('signing out from the not-set-up screen returns to sign-in', (
    t,
  ) async {
    await pumpApp(
      t,
      FakeAuth(user: FakeAuth.signedInUser),
      db: FakeFirebaseFirestore(),
    );
    await t.tap(find.text('Sign out'));
    await t.pumpAndSettle();
    expect(find.text('Sign in with Google'), findsOneWidget);
  });

  testWidgets('unknown membership shows a spinner, not the not-set-up screen', (
    t,
  ) async {
    await pumpApp(
      t,
      FakeAuth(user: FakeAuth.signedInUser),
      overrides: [
        membershipProvider.overrideWith(
          (ref) => Stream.value(Membership.unknown),
        ),
      ],
      settle: false,
    );
    await t.pump();
    await t.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text("This account isn't set up for Lists"), findsNothing);
    expect(find.text('Unfiled'), findsNothing);
  });

  testWidgets('a member reaches home, and their user document is made once', (
    t,
  ) async {
    final db = FakeFirebaseFirestore();
    await db.doc('members/u1').set({'name': 'Pat', 'householdId': 'home'});
    await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser), db: db);
    expect(find.text('Unfiled'), findsOneWidget);
    final user = await db.doc('users/u1').get();
    expect(user.data()!['name'], 'Pat');
    expect(user.data()!['email'], 'p@example.com');
  });

  testWidgets('a member who signs in from the sign-in screen reaches home', (
    t,
  ) async {
    await pumpApp(t, FakeAuth(user: null));
    await t.tap(find.text('Sign in with Google'));
    await t.pumpAndSettle();
    expect(find.text('Unfiled'), findsOneWidget);
  });

  testWidgets('a member joins the household their members document names', (
    t,
  ) async {
    final db = FakeFirebaseFirestore();
    await db.doc('members/u1').set({'name': 'Pat', 'householdId': 'home'});
    await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser), db: db);
    final home = await db.doc('households/home').get();
    expect(home.data()?['memberUids'], ['u1']);
  });

  testWidgets('a householdId added while the app is open is joined without a '
      'restart', (t) async {
    final db = FakeFirebaseFirestore();
    await db.doc('members/u1').set({'name': 'Pat'});
    await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser), db: db);
    expect((await db.collection('households').get()).docs, isEmpty);
    await db.doc('members/u1').update({'householdId': 'home'});
    await t.pumpAndSettle();
    final home = await db.doc('households/home').get();
    expect(home.data()?['memberUids'], ['u1']);
  });

  testWidgets('a corrected householdId is joined without a restart', (t) async {
    final db = FakeFirebaseFirestore();
    await db.doc('members/u1').set({'name': 'Pat', 'householdId': 'hoem'});
    await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser), db: db);
    await db.doc('members/u1').update({'householdId': 'home'});
    await t.pumpAndSettle();
    for (final hid in ['hoem', 'home']) {
      final household = await db.doc('households/$hid').get();
      expect(household.data()?['memberUids'], ['u1'], reason: hid);
    }
  });

  testWidgets('without a usable householdId the app opens and joins '
      'nothing', (t) async {
    final db = FakeFirebaseFirestore();
    await db.doc('members/u1').set({'name': 'Pat', 'householdId': 'a/b'});
    await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser), db: db);
    expect(find.text('Unfiled'), findsOneWidget);
    expect((await db.collection('households').get()).docs, isEmpty);
  });

  testWidgets('a second person signing in on the same phone joins too', (
    t,
  ) async {
    final db = FakeFirebaseFirestore();
    for (final uid in ['u1', 'u2']) {
      await db.doc('members/$uid').set({'name': uid, 'householdId': 'home'});
    }
    final auth = FakeAuth(
      user: const AppUser(uid: 'u2', name: 'Sam', email: 's@example.com'),
    );
    await pumpApp(t, auth, db: db);
    await auth.signOut();
    await t.pumpAndSettle();
    await auth.signIn();
    await t.pumpAndSettle();
    final home = await db.doc('households/home').get();
    expect(home.data()?['memberUids'], ['u2', 'u1']);
  });
}

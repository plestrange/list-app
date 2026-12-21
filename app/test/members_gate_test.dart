import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/membership.dart';

import 'fake_auth.dart';

void main() {
  testWidgets('a signed-in non-member sees the not-set-up screen with their '
      'account ID', (t) async {
    final db = FakeFirebaseFirestore();
    await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser), db: db);
    expect(find.text("This account isn't set up for Lists"), findsOneWidget);
    expect(find.text(FakeAuth.signedInUser.uid), findsOneWidget);
    expect(find.text('Nothing here yet'), findsNothing);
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
    expect(find.text('Nothing here yet'), findsNothing);
  });

  testWidgets('a member reaches home, and their user document is made once', (
    t,
  ) async {
    final db = FakeFirebaseFirestore();
    await db.doc('members/u1').set({'name': 'Pat', 'householdId': 'home'});
    await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser), db: db);
    expect(find.text('Nothing here yet'), findsOneWidget);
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
    expect(find.text('Nothing here yet'), findsOneWidget);
  });
}

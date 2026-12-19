import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/auth/auth_service.dart';

import 'fake_auth.dart';

void main() {
  testWidgets('signed out shows the sign-in screen', (t) async {
    await pumpApp(t, FakeAuth(user: null));
    expect(find.text('Sign in with Google'), findsOneWidget);
  });

  testWidgets('signed in shows home with the user name in the menu', (t) async {
    await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser));
    expect(find.text('Nothing here yet'), findsOneWidget);
    await t.tap(find.byTooltip('Account'));
    await t.pumpAndSettle();
    expect(find.text('Pat'), findsOneWidget);
  });

  testWidgets('signing in goes to home', (t) async {
    await pumpApp(t, FakeAuth(user: null));
    await t.tap(find.text('Sign in with Google'));
    await t.pumpAndSettle();
    expect(find.text('Nothing here yet'), findsOneWidget);
  });

  testWidgets('cancelling sign-in stays on sign-in with no error', (t) async {
    await pumpApp(t, FakeAuth(user: null, nextResult: SignInResult.cancelled));
    await t.tap(find.text('Sign in with Google'));
    await t.pumpAndSettle();
    expect(find.text('Sign in with Google'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('failed sign-in (e.g. offline) shows a message', (t) async {
    await pumpApp(t, FakeAuth(user: null, nextResult: SignInResult.failed));
    await t.tap(find.text('Sign in with Google'));
    await t.pumpAndSettle();
    expect(
      find.text("Couldn't sign in. Check your connection and try again."),
      findsOneWidget,
    );
  });

  testWidgets('a blocked popup asks to allow pop-ups', (t) async {
    await pumpApp(
      t,
      FakeAuth(user: null, nextResult: SignInResult.popupBlocked),
    );
    await t.tap(find.text('Sign in with Google'));
    await t.pumpAndSettle();
    expect(
      find.text(
        'Your browser blocked the sign-in window. '
        'Allow pop-ups for this site and try again.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('sign out returns to the sign-in screen', (t) async {
    await pumpApp(t, FakeAuth(user: FakeAuth.signedInUser));
    await t.tap(find.byTooltip('Account'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sign out'));
    await t.pumpAndSettle();
    expect(find.text('Sign in with Google'), findsOneWidget);
  });
}

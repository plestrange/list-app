import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/auth/sign_in_screen.dart';
import 'package:lists/data/page_repository.dart';
import 'package:lists/sync_mark.dart';

import 'fake_auth.dart';
import 'folders/helpers.dart';

/// Has writes that reach the server only when [sent] completes.
class _Unsent extends PageRepository {
  _Unsent(super.db, this.sent);

  final Future<void> sent;

  @override
  Future<void> waitForPendingWrites() => sent;
}

void main() {
  testWidgets('home opens on Everything, with an Unfiled row', (tester) async {
    await pumpApp(tester, FakeAuth(user: FakeAuth.signedInUser));
    expect(find.widgetWithText(AppBar, 'Everything'), findsOneWidget);
    expect(find.text('Unfiled'), findsOneWidget);
  });

  group('signing out', () {
    Future<void> signOut(WidgetTester tester, {required bool notSynced}) async {
      await pumpApp(
        tester,
        FakeAuth(user: FakeAuth.signedInUser),
        overrides: [notSyncedProvider.overrideWithValue(notSynced)],
      );
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
    }

    final question = find.text('Sign out?');

    testWidgets('happens at once when everything is synced', (tester) async {
      await signOut(tester, notSynced: false);
      expect(question, findsNothing);
      expect(find.byType(SignInScreen), findsOneWidget);
    });

    testWidgets('asks first when something is not synced', (tester) async {
      await signOut(tester, notSynced: true);
      expect(question, findsOneWidget);
      expect(
        find.text(
          "Some changes haven't synced yet. They stay on this device and sync "
          'when you sign in here again.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(SignInScreen), findsNothing);
      expect(question, findsNothing);
    });

    testWidgets('asks when only a list item is not synced', (tester) async {
      // Which notSyncedProvider, watching pages and folders, doesn't see.
      final sent = Completer<void>();
      await pumpApp(
        tester,
        FakeAuth(user: FakeAuth.signedInUser),
        overrides: [
          pageRepositoryProvider.overrideWithValue(
            _Unsent(await memberDb(), sent.future),
          ),
        ],
      );
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(question, findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
    });

    testWidgets('goes ahead once confirmed', (tester) async {
      await signOut(tester, notSynced: true);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
      await tester.pumpAndSettle();
      expect(find.byType(SignInScreen), findsOneWidget);
    });
  });
}

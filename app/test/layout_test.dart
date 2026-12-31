import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/page_column.dart';

import 'fake_auth.dart';

void main() {
  Future<void> pumpAt(WidgetTester t, Size size, FakeAuth auth) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await pumpApp(t, auth);
  }

  testWidgets('a wide laptop window shows a centred column', (t) async {
    await pumpAt(
      t,
      const Size(1400, 900),
      FakeAuth(user: FakeAuth.signedInUser),
    );
    final screen = t.getRect(find.byType(Scaffold).first);
    expect(screen.width, PageColumn.maxWidth);
    expect(screen.center.dx, 700);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets(
    'a phone turned sideways still uses the full width',
    (t) async {
      await pumpAt(
        t,
        const Size(900, 400),
        FakeAuth(user: FakeAuth.signedInUser),
      );
      expect(t.getRect(find.byType(Scaffold).first).width, 900);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('a phone uses the full width', (t) async {
    await pumpAt(
      t,
      const Size(400, 800),
      FakeAuth(user: FakeAuth.signedInUser),
    );
    expect(t.getRect(find.byType(Scaffold).first).width, 400);
  });

  testWidgets('the sign-in button stays button-sized on a wide window', (
    t,
  ) async {
    await pumpAt(t, const Size(1400, 900), FakeAuth(user: null));
    final button = t.getRect(
      find.widgetWithText(FilledButton, 'Sign in with Google'),
    );
    expect(button.width, lessThanOrEqualTo(400));
  });

  testWidgets('a phone has the tabs along the bottom', (t) async {
    await pumpAt(
      t,
      const Size(400, 800),
      FakeAuth(user: FakeAuth.signedInUser),
    );
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });

  testWidgets('a wide window has them down the side', (t) async {
    await pumpAt(
      t,
      const Size(1400, 900),
      FakeAuth(user: FakeAuth.signedInUser),
    );
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(t.getRect(find.byType(Scaffold).first).width, PageColumn.maxWidth);
  }, variant: TargetPlatformVariant.desktop());

  testWidgets('a small phone turned sideways fits the tabs', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpAt(
      t,
      const Size(640, 320),
      FakeAuth(user: FakeAuth.signedInUser),
    );
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  group('beside the column of a wide window, a click closes', () {
    // Left of the column, which starts at 340.
    const beside = Offset(60, 450);

    Future<void> open(WidgetTester t) =>
        pumpAt(t, const Size(1400, 900), FakeAuth(user: FakeAuth.signedInUser));

    testWidgets('a menu', (t) async {
      await open(t);
      await t.tap(find.byTooltip('Section menu'));
      await t.pumpAndSettle();
      expect(find.text('Sort'), findsOneWidget);
      await t.tapAt(beside);
      await t.pumpAndSettle();
      expect(find.text('Sort'), findsNothing);
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('a dialog', (t) async {
      await open(t);
      await t.tap(find.byTooltip('Section menu'));
      await t.pumpAndSettle();
      await t.tap(find.text('Sort'));
      await t.pumpAndSettle();
      expect(find.text('Sort by'), findsOneWidget);
      await t.tapAt(beside);
      await t.pumpAndSettle();
      expect(find.text('Sort by'), findsNothing);
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('the + menu', (t) async {
      await open(t);
      await t.tap(find.byTooltip('New'));
      await t.pumpAndSettle();
      expect(find.text('New note'), findsOneWidget);
      await t.tapAt(beside);
      await t.pumpAndSettle();
      expect(find.text('New note'), findsNothing);
    }, variant: TargetPlatformVariant.desktop());
  });

  testWidgets('other screens keep to the column too', (t) async {
    await pumpAt(
      t,
      const Size(1400, 900),
      FakeAuth(user: FakeAuth.signedInUser),
    );
    for (final screen in ['Search', 'Trash']) {
      await t.tap(find.byTooltip(screen));
      await t.pumpAndSettle();
      final page = t.getRect(find.byType(Scaffold).last);
      expect(page.width, PageColumn.maxWidth, reason: screen);
      expect(page.center.dx, 700, reason: screen);
      await t.pageBack();
      await t.pumpAndSettle();
    }
  }, variant: TargetPlatformVariant.desktop());
}

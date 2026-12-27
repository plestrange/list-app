import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/main.dart';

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
    expect(screen.width, ListsApp.maxContentWidth);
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
    expect(
      t.getRect(find.byType(Scaffold).first).width,
      ListsApp.maxContentWidth,
    );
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
}

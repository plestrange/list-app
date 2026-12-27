import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_auth.dart';

void main() {
  testWidgets('home opens on Everything, with an Unfiled row', (tester) async {
    await pumpApp(tester, FakeAuth(user: FakeAuth.signedInUser));
    expect(find.widgetWithText(AppBar, 'Everything'), findsOneWidget);
    expect(find.text('Unfiled'), findsOneWidget);
  });
}

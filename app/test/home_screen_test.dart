import 'package:flutter_test/flutter_test.dart';

import 'fake_auth.dart';

void main() {
  testWidgets('home shows the app title and Unfiled row', (tester) async {
    await pumpApp(tester, FakeAuth(user: FakeAuth.signedInUser));
    expect(find.text('Lists'), findsOneWidget);
    expect(find.text('Unfiled'), findsOneWidget);
  });
}

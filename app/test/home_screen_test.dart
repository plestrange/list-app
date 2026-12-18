import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/main.dart';

void main() {
  testWidgets('home shows the app title and empty state', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: ListsApp()));
    expect(find.text('Lists'), findsOneWidget);
    expect(find.text('Nothing here yet'), findsOneWidget);
  });
}

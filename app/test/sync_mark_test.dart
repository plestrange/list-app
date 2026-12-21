import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/page_repository.dart';
import 'package:lists/theme.dart';

import 'fake_auth.dart';
import 'folders/helpers.dart';

class _Pending extends PageRepository {
  _Pending(super.db, this.stream);

  final Stream<bool> stream;

  @override
  Stream<bool> watchPendingWrites(String uid) => stream;
}

void main() {
  testWidgets('the sync mark shows "Not synced yet" while writes are pending '
      'and hides after', (tester) async {
    final db = await memberDb();
    final pending = StreamController<bool>.broadcast();
    addTearDown(() => unawaited(pending.close()));
    await pumpApp(
      tester,
      signedIn(),
      db: db,
      overrides: [
        pageRepositoryProvider.overrideWithValue(_Pending(db, pending.stream)),
      ],
    );
    expect(find.byTooltip('Not synced yet'), findsNothing);

    pending.add(true);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Not synced yet'), findsOneWidget);
    final icon = tester.widget<Icon>(find.byIcon(Icons.cloud_upload_outlined));
    final sync = Theme.of(
      tester.element(find.byIcon(Icons.cloud_upload_outlined)),
    ).extension<SyncColors>()!;
    expect(icon.color, sync.pending);

    pending.add(false);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Not synced yet'), findsNothing);
  });
}

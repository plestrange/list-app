import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lists/data/page_repository.dart';
import 'package:lists/main.dart';
import 'package:lists/notes/draft_store.dart';
import 'package:lists/notes/note_saver.dart';
import 'package:lists/theme.dart';

import 'fake_auth.dart';
import 'folders/helpers.dart';
import 'notes/helpers.dart';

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

  testWidgets('the sync mark shows while a note draft is only on the device '
      'and Firestore has nothing pending, and hides when the draft goes', (
    tester,
  ) async {
    final db = await memberDb();
    await seedNote(db, 'p1', body: 'old');
    final pages = ScriptedPages(db);
    final answer = Completer<void>();
    pages.onSave = (_) => answer.future; // held, as if offline
    await pumpApp(
      tester,
      signedIn(),
      db: db,
      overrides: [pageRepositoryProvider.overrideWithValue(pages)],
    );
    expect(find.byTooltip('Not synced yet'), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ListsApp)),
    );
    // Body saves don't reach the fake database: nothing pending in Firestore.

    final saving = container
        .read(noteSaverProvider)
        .save(await loadPage(db, 'p1'), 'new', baseSaveId: 's0', saveId: 's1');
    await tester.pumpAndSettle();
    expect(find.byTooltip('Not synced yet'), findsOneWidget);

    var saved = false;
    unawaited(saving.then((_) => saved = true));
    answer.complete();
    await tester.pumpAndSettle();
    expect(saved, isTrue);
    expect(find.byTooltip('Not synced yet'), findsNothing);
  });

  testWidgets('a draft left by an earlier run shows the sync mark from '
      'startup', (tester) async {
    final drafts = MemoryDraftStore();
    await drafts.write(
      const NoteDraft(
        pageId: 'p1',
        body: 'kept',
        baseSaveId: 's0',
        saveId: 's1',
      ),
    );
    final db = await memberDb();
    await seedNote(db, 'p1', body: 'old');
    final silence = debugPrint;
    debugPrint = (message, {wrapWidth}) {}; // reconcile can't finish on a fake
    await pumpApp(tester, signedIn(), db: db, drafts: drafts);
    debugPrint = silence;
    expect(find.byTooltip('Not synced yet'), findsOneWidget);
  });
}

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/data/page_repository.dart';
import 'package:lists/home_screen.dart';
import 'package:lists/notes/note_screen.dart';

import '../fake_auth.dart';
import '../folders/helpers.dart';
import '../notes/helpers.dart';
import '../shopping/helpers.dart' show open;
import 'helpers.dart';

/// Records the order in which saves and leaving are sent.
class _LoggedPages extends PageRepository {
  _LoggedPages(super.db);

  final log = <String>[];

  @override
  Future<void> saveNoteBody(
    String id,
    String body, {
    required String uid,
    required String baseSaveId,
    required String saveId,
  }) {
    log.add('save $body');
    return super.saveNoteBody(
      id,
      body,
      uid: uid,
      baseSaveId: baseSaveId,
      saveId: saveId,
    );
  }

  @override
  Future<void> setTitle(String id, String title) {
    log.add('title $title');
    return super.setTitle(id, title);
  }

  @override
  void leavePage(String id, String uid) {
    log.add('leave');
    super.leavePage(id, uid);
  }
}

/// A draft store whose writes take a moment, as a phone's do.
class _SlowDrafts extends MemoryDraftStore {
  @override
  Future<void> write(draft) async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await super.write(draft);
  }
}

void main() {
  late FakeFirebaseFirestore db;
  setUp(() async => db = await memberDb());

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Future<void> openMenu(
    WidgetTester t,
    Kind kind, {
    List<Override> overrides = const [],
  }) async {
    await pumpApp(t, signedIn(), db: db, overrides: overrides);
    await open(t, kind.path);
    await tap(t, find.byTooltip(kind.menu));
  }

  final share = find.textContaining('Share with');
  final leave = find.text('Leave');

  for (final kind in Kind.values) {
    group('on a ${kind.name}:', () {
      testWidgets('mine and private, it can be shared', (t) async {
        await seedSam(db);
        await kind.seed(db);
        await openMenu(t, kind);
        expect(find.textContaining('Stop sharing'), findsNothing);
        expect(leave, findsNothing);
        await tap(t, find.text('Share with Sam'));
        final page = await sharedDoc(db);
        expect(
          [page['sharedWith'], page['newFor']],
          [
            [sam],
            [sam],
          ],
        );
        expect(find.text('Shared with Sam'), findsOneWidget);
      });

      testWidgets('mine and shared, sharing can stop, and Undo shares it '
          'again', (t) async {
        await seedSam(db);
        await kind.seed(db, sharedWith: [sam]);
        await openMenu(t, kind);
        expect(share, findsNothing);
        expect(leave, findsNothing);
        await tap(t, find.text('Stop sharing with Sam'));
        expect((await sharedDoc(db))['sharedWith'], isEmpty);
        expect(find.text('No longer shared with Sam'), findsOneWidget);
        await tap(t, find.text('Undo'));
        expect((await sharedDoc(db))['sharedWith'], [sam]);
      });

      testWidgets('theirs, it can be filed and left, but not shared, '
          'converted or deleted', (t) async {
        await seedSam(db);
        await kind.seed(db, owner: sam, sharedWith: [uid]);
        await openMenu(t, kind);
        expect(leave, findsOneWidget);
        expect(find.text('Move to folder'), findsOneWidget);
        expect(find.textContaining('haring'), findsNothing);
        expect(share, findsNothing);
        expect(find.text('Delete'), findsNothing);
        expect(find.text('Convert to shopping list'), findsNothing);
        if (kind == Kind.list) {
          expect(find.text('Rename'), findsOneWidget);
          return;
        }
        await t.tapAt(const Offset(5, 500));
        await t.pumpAndSettle();
        expect(find.byTooltip('Edit'), findsOneWidget);
        await t.enterText(find.byKey(NoteScreen.titleFieldKey), 'Food');
        await t.pump(NoteScreen.titlePause);
        expect((await sharedDoc(db))['title'], 'Food');
      });

      testWidgets('leaving asks first; Cancel changes nothing', (t) async {
        await seedSam(db);
        await kind.seed(db, owner: sam, sharedWith: [uid]);
        await openMenu(t, kind);
        final before = await sharedDoc(db);
        await tap(t, leave);
        expect(find.text('Leave "Grocery"?'), findsOneWidget);
        expect(
          find.text(
            'It goes from your pages. Only Sam can share it with you again.',
          ),
          findsOneWidget,
        );
        await tap(t, find.text('Cancel'));
        expect(await sharedDoc(db), before);
        expect(find.byType(HomeScreen), findsNothing);
      });

      testWidgets('leaving takes me off and goes home', (t) async {
        await seedSam(db);
        await kind.seed(db, owner: sam, sharedWith: [uid], newFor: [uid]);
        await openMenu(t, kind);
        await tap(t, leave);
        await tap(t, find.widgetWithText(FilledButton, 'Leave'));
        final page = await sharedDoc(db);
        expect([page['sharedWith'], page['newFor']], [isEmpty, isEmpty]);
        expect(find.byType(HomeScreen), findsOneWidget);
        expect(find.text('You left "Grocery"'), findsOneWidget);
        expect(find.text('Undo'), findsNothing);
        expect(find.text('Grocery'), findsNothing);
      });

      testWidgets('alone in the household there is no one to share with', (
        t,
      ) async {
        await db.doc('households/home').set({
          'memberUids': [uid],
        });
        await kind.seed(db);
        await openMenu(t, kind);
        expect(find.text('Move to folder'), findsOneWidget);
        expect(share, findsNothing);
      });

      testWidgets('someone without a name is Someone', (t) async {
        await seedSam(db, name: null);
        await kind.seed(db);
        await openMenu(t, kind);
        expect(find.text('Share with Someone'), findsOneWidget);
      });

      testWidgets('it can stop being shared with someone who left the '
          'household', (t) async {
        await kind.seed(db, sharedWith: [sam]);
        await openMenu(t, kind);
        await tap(t, find.text('Stop sharing with Someone'));
        expect((await sharedDoc(db))['sharedWith'], isEmpty);
      });
    });
  }

  testWidgets('leaving a note sends what was typed first', (t) async {
    await seedSam(db);
    await Kind.note.seed(db, owner: sam, sharedWith: [uid]);
    final pages = _LoggedPages(db);
    await pumpApp(
      t,
      signedIn(),
      db: db,
      drafts: _SlowDrafts(),
      overrides: [pageRepositoryProvider.overrideWithValue(pages)],
    );
    await open(t, Kind.note.path);
    await t.enterText(find.byKey(NoteScreen.titleFieldKey), 'Food');
    await tap(t, find.text('Add item').last);
    // The field's first space is a guard, not part of the item.
    await t.enterText(find.byKey(NoteScreen.itemFieldKey), ' tea');
    await t.pump();
    for (final next in [
      find.byTooltip('Note menu'),
      leave,
      find.widgetWithText(FilledButton, 'Leave'),
    ]) {
      await t.tap(next);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
    }
    await t.pumpAndSettle();
    expect(pages.log, hasLength(3), reason: '${pages.log}');
    expect(pages.log.last, 'leave', reason: '${pages.log}');
    expect(pages.log, contains('title Food'));
    expect(pages.log, contains(matches(RegExp(r'^save [^]*tea'))));
    expect((await sharedDoc(db))['body'], contains('tea'));
    expect(find.byType(HomeScreen), findsOneWidget);
  });
}

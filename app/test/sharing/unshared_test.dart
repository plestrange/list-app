import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart' hide Page;
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/auth/sign_in_screen.dart';
import 'package:lists/data/models.dart';
import 'package:lists/data/page_repository.dart';
import 'package:lists/home_screen.dart';
import 'package:lists/notes/note_saver.dart';
import 'package:lists/notes/note_screen.dart';
import 'package:lists/shopping/add_box.dart';
import 'package:lists/shopping/aisles_screen.dart';
import 'package:lists/shopping/entry_sheet.dart';
import 'package:lists/shopping/shopping_list_screen.dart';
import 'package:lists/stores/stores_screen.dart';

import '../fake_auth.dart';
import '../folders/helpers.dart';
import '../notes/helpers.dart';
import '../shopping/helpers.dart' show open, seedEntry;
import 'helpers.dart';

/// Refuses every save, and once [denied] reading page "shared" from the server.
class _RefusingPages extends ScriptedPages {
  _RefusingPages(super.db) {
    onSave = (_) async => throw const NoteConflict();
  }

  bool denied = false;

  @override
  Future<Page?> fetchFromServer(String id) async => denied && id == 'shared'
      ? throw firebaseError('permission-denied')
      : await super.fetchFromServer(id);
}

void main() {
  late FakeFirebaseFirestore db;
  setUp(() async {
    db = await memberDb();
    await seedSam(db);
  });

  final message = find.text('"Grocery" is no longer shared with you');
  final keptMessage = find.text(
    '"Grocery" is no longer shared with you. '
    'What you typed is in "Untitled (conflicted copy)".',
  );
  final anyMessage = find.textContaining('no longer shared');

  Future<void> unshare() => db.doc('pages/shared').update({
    'sharedWith': <String>[],
    'newFor': <String>[],
  });

  /// Home shows, with the message once and nothing queued behind it: with [kept], the
  /// one that says where my typing is.
  Future<void> expectClosed(WidgetTester t, {bool kept = false}) async {
    await t.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    for (final screen in [NoteScreen, ShoppingListScreen, AislesScreen]) {
      expect(find.byType(screen), findsNothing);
    }
    expect(message, kept ? findsNothing : findsOneWidget);
    expect(keptMessage, kept ? findsOneWidget : findsNothing);
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  }

  for (final kind in Kind.values) {
    group('a ${kind.name}:', () {
      testWidgets('unshared while open, it closes and says so', (t) async {
        await kind.seed(db, owner: sam, sharedWith: [uid]);
        await pumpHome(t, db);
        await open(t, kind.path);
        await unshare();
        await expectClosed(t);
      });

      testWidgets("opened from a link, it closes too, and one I can't open "
          'says nothing', (t) async {
        await kind.seed(db, owner: sam);
        await pumpHome(t, db);
        await open(t, kind.path);
        expect(find.textContaining('not found'), findsOneWidget);
        expect(anyMessage, findsNothing);
      });

      testWidgets('my own going missing stays as it was', (t) async {
        await kind.seed(db, sharedWith: [sam]);
        await pumpHome(t, db);
        await open(t, kind.path);
        await db.doc('pages/shared').delete();
        await t.pumpAndSettle();
        expect(find.byType(HomeScreen), findsNothing);
        expect(anyMessage, findsNothing);
      });

      testWidgets('leaving it shows only that I left', (t) async {
        await kind.seed(db, owner: sam, sharedWith: [uid]);
        await pumpHome(t, db);
        await open(t, kind.path);
        await t.tap(find.byTooltip(kind.menu));
        await t.pumpAndSettle();
        await t.tap(find.text('Leave'));
        await t.pumpAndSettle();
        await t.tap(find.widgetWithText(FilledButton, 'Leave'));
        for (var i = 0; i < 20; i++) {
          await t.pump(const Duration(milliseconds: 50));
          expect(anyMessage, findsNothing);
          expect(find.textContaining('not found'), findsNothing);
        }
        expect(find.text('You left "Grocery"'), findsOneWidget);
      });

      testWidgets('signing out says nothing about sharing', (t) async {
        await kind.seed(db, owner: sam, sharedWith: [uid]);
        final auth = signedIn();
        await pumpApp(t, auth, db: db);
        await open(t, kind.path);
        await auth.signOut();
        await t.pump();
        expect(anyMessage, findsNothing);
        await t.pumpAndSettle();
        expect(find.byType(SignInScreen), findsOneWidget);
        expect(anyMessage, findsNothing);
      });
    });
  }

  group('a list closes with', () {
    setUp(() async {
      await Kind.list.seed(db, owner: sam, sharedWith: [uid]);
      await seedEntry(db, 'milk', listId: 'shared');
    });

    testWidgets("an item's sheet over it", (t) async {
      await pumpHome(t, db);
      await open(t, Kind.list.path);
      await t.tap(find.text('milk'));
      await t.pumpAndSettle();
      expect(find.byType(EntrySheet), findsOneWidget);
      await unshare();
      await expectClosed(t);
      expect(find.byType(EntrySheet), findsNothing);
    });

    testWidgets('its aisles over it', (t) async {
      await pumpHome(t, db);
      await open(t, Kind.list.path);
      await open(t, '${Kind.list.path}/aisles');
      expect(find.byType(AislesScreen), findsOneWidget);
      await unshare();
      await expectClosed(t);
    });

    testWidgets('its stores over it', (t) async {
      await pumpHome(t, db);
      await open(t, Kind.list.path);
      await open(t, '/stores');
      expect(find.byType(StoresScreen), findsOneWidget);
      await unshare();
      await expectClosed(t);
      expect(find.byType(StoresScreen), findsNothing);
    });
  });

  group('what I was typing on a list is kept in one private note', () {
    setUp(() async {
      await Kind.list.seed(db, owner: sam, sharedWith: [uid]);
      await seedEntry(db, 'milk', listId: 'shared');
    });

    /// Home shows, saying where my typing is, and the only page I own holds [body].
    Future<void> expectKept(WidgetTester t, String body) async {
      await t.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(
        find.text(
          '"Grocery" is no longer shared with you. '
          'What you typed is in "Typed in Grocery".',
        ),
        findsOneWidget,
      );
      expect(message, findsNothing);
      final mine = await db
          .collection('pages')
          .where('ownerUid', isEqualTo: uid)
          .get();
      final note = mine.docs.single;
      expect(note['kind'], 'note');
      expect(note['title'], 'Typed in Grocery');
      expect(note['body'], body);
      expect(note['sharedWith'], isEmpty);
      expect((note['folderPos'] as Map)[uid], containsPair('folderId', null));
    }

    Future<void> openMilk(WidgetTester t) async {
      await pumpHome(t, db);
      await open(t, Kind.list.path);
      await t.tap(find.text('milk'));
      await t.pumpAndSettle();
    }

    testWidgets("an item's new name and note", (t) async {
      await openMilk(t);
      await t.enterText(find.byKey(EntrySheet.nameFieldKey), 'oat milk');
      await t.enterText(find.byKey(EntrySheet.noteFieldKey), 'two');
      await unshare();
      await expectKept(t, '- [ ] oat milk (two)');
    });

    testWidgets('even once sent, as the app went to the background', (t) async {
      await openMilk(t);
      await t.enterText(find.byKey(EntrySheet.noteFieldKey), 'two');
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(state);
      }
      await unshare();
      await expectKept(t, '- [ ] milk (two)');
    });

    testWidgets('a half-typed item', (t) async {
      await pumpHome(t, db);
      await open(t, Kind.list.path);
      await t.enterText(find.byKey(AddBox.fieldKey), ' brea ');
      await unshare();
      await expectKept(t, '- [ ] brea');
    });

    testWidgets('a half-typed item, with the aisles over the list', (t) async {
      await pumpHome(t, db);
      await open(t, Kind.list.path);
      await t.enterText(find.byKey(AddBox.fieldKey), 'brea');
      await open(t, '${Kind.list.path}/aisles');
      await unshare();
      await expectKept(t, '- [ ] brea');
    });

    testWidgets('an item opened while the one before slides away', (t) async {
      await seedEntry(db, 'eggs', listId: 'shared');
      await openMilk(t);
      await t.tap(find.text('Done'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      await t.tap(find.text('eggs'));
      await t.pump();
      expect(find.byType(EntrySheet), findsNWidgets(2));
      await t.enterText(find.byKey(EntrySheet.noteFieldKey).last, 'two');
      await unshare();
      await expectKept(t, '- [ ] eggs (two)');
    });

    testWidgets('but not when I leave the list', (t) async {
      await pumpHome(t, db);
      await open(t, Kind.list.path);
      await t.enterText(find.byKey(AddBox.fieldKey), 'brea');
      await t.pump();
      await t.tap(find.byTooltip(Kind.list.menu));
      await t.pumpAndSettle();
      await t.tap(find.text('Leave'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Leave'));
      await t.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.text('You left "Grocery"'), findsOneWidget);
      expect(anyMessage, findsNothing);
      final mine = await db
          .collection('pages')
          .where('ownerUid', isEqualTo: uid)
          .get();
      expect(mine.docs, isEmpty);
    });
  });

  group('typing not saved yet becomes one private note', () {
    late _RefusingPages pages;

    Future<void> openNote(WidgetTester t) async {
      await Kind.note.seed(db, owner: sam, sharedWith: [uid]);
      pages = _RefusingPages(db);
      await pumpApp(
        t,
        signedIn(),
        db: db,
        overrides: [pageRepositoryProvider.overrideWithValue(pages)],
      );
      await open(t, Kind.note.path);
      await t.tap(find.byTooltip('Edit'));
      await t.pumpAndSettle();
    }

    Future<void> type(WidgetTester t, String text) async {
      await t.enterText(find.byKey(NoteScreen.bodyFieldKey), text);
      await t.pump();
    }

    /// Everything I own now: only the note that keeps [text].
    Future<void> expectKept(String text) async {
      final mine = await db
          .collection('pages')
          .where('ownerUid', isEqualTo: uid)
          .get();
      final note = mine.docs.single;
      expect(note['title'], 'Untitled (conflicted copy)');
      expect(note['body'], text);
      expect(note['sharedWith'], isEmpty);
    }

    testWidgets('when the page goes first', (t) async {
      await openNote(t);
      await type(t, 'mine');
      pages.denied = true;
      await unshare();
      await expectClosed(t, kept: true);
      await expectKept('mine');
      expect(pages.saves, hasLength(1));
    });

    testWidgets('with earlier saves still on their way', (t) async {
      await openNote(t);
      final refusals = <Completer<void>>[];
      pages.onSave = (_) {
        refusals.add(Completer<void>());
        return refusals.last.future;
      };
      for (final text in ['one', 'one two']) {
        await type(t, text);
        await t.pump(NoteScreen.bodyPause);
      }
      await type(t, 'one two three');
      pages.denied = true;
      await unshare();
      await t.pumpAndSettle();
      expect(refusals, hasLength(3));
      for (final c in refusals) {
        c.completeError(const NoteConflict());
        await t.pumpAndSettle();
      }
      await expectClosed(t, kept: true);
      await expectKept('one two three');
    });

    testWidgets('when the refusal comes before the page goes', (t) async {
      await openNote(t);
      final refusal = Completer<void>();
      pages
        ..denied = true
        ..onSave = (i) => i == 0 ? refusal.future : throw const NoteConflict();
      await type(t, 'one');
      await t.pump(NoteScreen.bodyPause);
      await type(t, 'one two');
      refusal.completeError(const NoteConflict());
      await t.pump();
      await t.pump();
      expect(find.text('- [ ] milk'), findsNothing);
      await expectClosed(t, kept: true);
      // Now it goes from the list as well: nothing more to say.
      await unshare();
      await t.pumpAndSettle();
      expect(anyMessage, findsNothing);
      await expectKept('one two');
    });

    testWidgets('and is announced though I went home before the refusal', (
      t,
    ) async {
      await openNote(t);
      final refusal = Completer<void>();
      pages
        ..denied = true
        ..onSave = (_) => refusal.future;
      await type(t, 'mine');
      await t.pageBack();
      await t.pumpAndSettle();
      expect(anyMessage, findsNothing);
      await unshare();
      refusal.completeError(const NoteConflict());
      await expectClosed(t, kept: true);
      await expectKept('mine');
    });

    testWidgets("but text too long to save isn't said to be kept", (t) async {
      await openNote(t);
      await type(t, 'x' * (NoteSaver.maxBodyBytes + 1));
      pages.denied = true;
      await unshare();
      await expectClosed(t);
    });
  });
}

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lists/notes/draft_store.dart';
import 'package:lists/notes/note_saver.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'helpers.dart';

const _draft = NoteDraft(
  pageId: 'p1',
  body: 'private',
  baseSaveId: 's0',
  saveId: 's1',
);

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('drafts round-trip, one per page', () async {
    final store = PrefsDraftStore('a');
    await store.write(_draft);
    await store.write(
      const NoteDraft(
        pageId: 'p1',
        body: 'newer',
        baseSaveId: 's1',
        saveId: 's2',
      ),
    );
    expect((await store.read('p1'))?.body, 'newer');
    expect(await store.all(), hasLength(1));
    await store.delete('p1');
    expect(await store.read('p1'), isNull);
    expect(await store.all(), isEmpty);
  });

  test('a draft written for one account is not returned or reconciled for '
      'another', () async {
    final a = PrefsDraftStore('a');
    final b = PrefsDraftStore('b');
    await a.write(_draft);
    expect(await b.read('p1'), isNull);
    expect(await b.all(), isEmpty);

    final db = FakeFirebaseFirestore();
    await NoteSaver(
      ScriptedPages(db),
      b,
      'b',
      waitForPendingWrites: () async {},
    ).reconcile();
    expect((await db.collection('pages').get()).docs, isEmpty);
    expect((await a.read('p1'))?.body, 'private');
  });
}

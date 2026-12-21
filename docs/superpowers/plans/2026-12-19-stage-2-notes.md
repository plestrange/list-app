# Stage 2: Notes for one person Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The owner's notes live in the app, on the phone and the web: folders, Unfiled, Markdown notes that never lose an edit, Trash, undo, search and a "not synced yet" mark, all on the decided data model and behind the members allowlist.

**Architecture:** The app reads and writes Firestore directly, with offline persistence on (explicitly on the web). Small repository classes wrap each collection and take a `FirebaseFirestore` from a Riverpod provider, so tests swap in `fake_cloud_firestore`. Security rules open `members`, `users`, `folders` and `pages` to their owner only; sharing waits for stage 5. A note save carries a new `saveId` and the `baseSaveId` it was edited from; the rules refuse a stale one, and the app turns a refused save into a conflicted copy, keeping unsaved text in a local draft store until the save is confirmed.

**Tech Stack:** Flutter/Dart (Riverpod 3, go_router, cloud_firestore, fake_cloud_firestore, flutter_markdown_plus + markdown, shared_preferences, url_launcher), Firestore rules + `@firebase/rules-unit-testing` + vitest.

**Spec:** [docs/superpowers/specs/2026-12-18-list-app-design.md](../specs/2026-12-18-list-app-design.md) · **Data model:** [docs/data-model.md](../../data-model.md) · **Roadmap:** [2026-12-18-list-app-roadmap.md](2026-12-18-list-app-roadmap.md)

## Global Constraints

- Field names, types and meanings exactly as in `docs/data-model.md`. Stage 2 uses `members`, `users`, `folders` and `pages` with `kind: "note"` only.
- Every rule that allows anything also requires `exists(/databases/$(database)/documents/members/$(request.auth.uid))`. No rule allows writing `members/`.
- IDs come from the device: `collection.doc().id`. A `saveId` is also `collection.doc().id`.
- Writes to an existing page or folder use `update()` with dotted field paths (`folderPos.<uid>`, `title`, `body`), never `set()` and never a whole map.
- `ownerUid` is set to the creator and never changes; neither does `kind`.
- `createdAt` / `updatedAt` are `FieldValue.serverTimestamp()` on every write. A pending snapshot reads them as null; models treat null as "now".
- Order is a fractional `position` (double); ties broken by document ID.
- Sort modes: `manual`, `title`, `updated`, `created` (stored as those strings). Title sorts A–Z ignoring case; updated and created sort newest first. Default `manual`.
- Every feature is checked on the phone and the web: `flutter test` and `flutter test --platform chrome` both pass (CI runs both).
- Copy: the non-member screen says exactly "This account isn't set up for Lists"; the sync mark's tooltip is "Not synced yet"; a conflicted copy is titled `"<title> (conflicted copy)"`; an empty title shows as "Untitled".
- Firestore rule changes ship with rules tests in `rules-tests/`. Data/rules, infra and feature work stay in separate PRs (CLAUDE.md).
- Never `flutter install` / `adb install` on the owner's phone; it updates through App Distribution on merge.

## Review Focus

1. **Offline first launch or flaky signal at sign-in:** an unknown membership (the members document not in cache and the server unreachable) shows a waiting state, never the "isn't set up" screen. Tested in Task 5.
2. **App killed while a note save is still pending, and the other copy changed meanwhile:** on the next start the text ends up either saved or in a conflicted copy, never dropped. Tested in Task 7 (`reconcile`).
3. **Pending server timestamps:** a page just created offline has null `createdAt`/`updatedAt`; sorting by updated or created must not throw and puts it first. Tested in Task 5 (models) and Task 6 (sorting).
4. **Deleting a folder while offline:** its pages show in Unfiled at once, in their old manual order, and Undo puts the folder and its pages back. Tested in Task 6.
5. **Two saves queued offline while the other copy changed:** both are refused (the second names a `saveId` that never landed), and one conflicted copy holds the latest text. Tested in Task 5 (rules) and Task 7 (`NoteSaver`).
6. **Many drags into the same gap:** positions run out of room after ~50 halvings; the app respaces the group and keeps the order. Tested in Task 5 (`positions`) and Task 6 (reorder).

---

### Task 5: Data layer, rules and the members gate (PR 5, branch `feat/data-layer`)

**Files:**
- Modify: `app/pubspec.yaml` (add `cloud_firestore`, `shared_preferences`; dev `fake_cloud_firestore`), `app/lib/main.dart` (start Firestore, override `firestoreProvider`), `app/lib/router.dart` (members gate), `app/test/fake_auth.dart` (`pumpApp` takes an optional `FakeFirebaseFirestore`, seeded with a members document for the signed-in user by default)
- Create: `app/lib/data/firestore.dart`, `app/lib/data/positions.dart`, `app/lib/data/models.dart`, `app/lib/data/membership.dart`, `app/lib/data/user_repository.dart`, `app/lib/data/folder_repository.dart`, `app/lib/data/page_repository.dart`, `app/lib/auth/not_member_screen.dart`
- Modify: `firestore.rules`; Create: `rules-tests/members.test.ts`, `rules-tests/users.test.ts`, `rules-tests/folders.test.ts`, `rules-tests/pages.test.ts`; Modify: `rules-tests/helpers.ts`
- Modify: `docs/data-model.md` (one line on `folderPos`, below)
- Test: `app/test/data/positions_test.dart`, `app/test/data/models_test.dart`, `app/test/data/repositories_test.dart`, `app/test/members_gate_test.dart`

**Interfaces:**
- Consumes: `AppUser`, `authServiceProvider`, `currentUserProvider` (stage 1).
- Produces:
  - `final firestoreProvider = Provider<FirebaseFirestore>(...)` (throws unless overridden); `Future<FirebaseFirestore> startFirestore()` sets `Settings(persistenceEnabled: true, cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED)` on every platform.
  - `positions.dart`: `const positionGap = 1024.0`; `double positionAfter(double? last)` (`last + gap`, or `gap` when null); `double positionBefore(double? first)` (`first - gap`, or `gap`); `double? positionBetween(double before, double after)` (the midpoint, or null when it isn't strictly between or `after - before < 1e-9`); `List<double> respaced(int count)` (`gap, 2·gap, …`); `int comparePositioned(double a, String idA, double b, String idB)`.
  - `models.dart`: `enum PageKind { note, shopping, recipe }`, `enum SortMode { manual, title, updated, created }` (with `SortMode.parse(String?)` defaulting to manual); `class Placement { final String? folderId; final double position; }`; `class Folder { id, ownerUid, name, position, sortMode, createdAt, updatedAt }`; `class Page { id, kind, title, ownerUid, sharedWith, Map<String, Placement> folderPos, newFor, body, saveId, createdAt, updatedAt, DateTime? deletedAt; Placement? placementFor(String uid); bool get inTrash; String get displayTitle }`; each with `fromSnapshot(DocumentSnapshot<Map<String, Object?>>)`. `List<Page> sortPages(List<Page> pages, SortMode mode, String uid)`.
  - `membership.dart`: `enum Membership { member, notMember, unknown }`; `Stream<Membership> watchMembership(FirebaseFirestore db, String uid)` (exists → member; missing in a snapshot from the server → notMember; missing in a cache snapshot → unknown); `final membershipProvider = StreamProvider<Membership>(...)`.
  - `UserRepository(FirebaseFirestore db)`: `Future<void> ensureUser(AppUser user)` (creates `users/{uid}` with name, email, createdAt if missing; else updates name, email); `Stream<SortMode> watchUnfiledSort(String uid)` (`views.unfiled.sort`); `Future<void> setUnfiledSort(String uid, SortMode mode)`.
  - `FolderRepository(FirebaseFirestore db)`: `Stream<List<Folder>> watchFolders(String uid)` (sorted by position); `Future<String> createFolder(String uid, String name, {required double position})`; `Future<void> rename(String id, String name)`; `Future<void> setPosition(String id, double position)`; `Future<void> setSortMode(String id, SortMode mode)`; `Future<void> deleteFolder(String uid, Folder folder, List<Page> pages)` and `Future<void> restoreFolder(String uid, Folder folder, List<Page> pages)` (not batched: one write for the folder and one `update()` per page placement, so a page removed meanwhile can't make the folder change fail; a failed placement write is ignored).
  - `PageRepository(FirebaseFirestore db)`: `Stream<List<Page>> watchMyPages(String uid)` (`where ownerUid == uid`, trashed included; stage 5 merges in a second query, `sharedWith array-contains uid`); `Future<String> createNote(String uid, {required Placement placement, String title = '', String body = ''})`; `Future<void> setTitle(String id, String title)`; `Future<void> saveNoteBody(String id, String body, {required String baseSaveId, required String saveId})` (writes `body`, `baseSaveId`, `saveId` and `lastSaveBy.<uid>`; the caller makes `saveId` so it can store it first; throws `NoteConflict` on `permission-denied`); `Future<void> setPlacement(String id, String uid, Placement placement)`; `Stream<bool> watchPendingWrites(String uid)` (true while either the folders or the pages query has `hasPendingWrites`, via `includeMetadataChanges: true`).
  - Providers `userRepositoryProvider`, `folderRepositoryProvider`, `pageRepositoryProvider`, `myPagesProvider` (StreamProvider of `watchMyPages` for the signed-in user), `foldersProvider`.
  - `rules-tests/helpers.ts`: `addMember(env, uid)` (writes `members/{uid}` with rules disabled).

**Ruling carried into the data model:** a page in Unfiled that has a manual position stores `folderPos.{uid} = {folderId: null, position}`. No entry still means Unfiled (a page just shared with you), sorted after positioned ones. Add that sentence to the `folderPos` row of `docs/data-model.md`.

- [ ] **Step 1: Write the failing rules tests**

```ts
// pages.test.ts (members.test.ts, users.test.ts and folders.test.ts follow the same pattern)
test('a member can create and read their own note', ...)            // assertSucceeds
test('a non-member cannot read a page they own', ...)                // ownerUid = them, no members doc: assertFails
test('a member cannot read another person\'s page', ...)             // assertFails
test('a note starts private, new for no one, with a saveId and lastSaveBy {me: saveId}', ...) // sharedWith ['bob'], newFor ['bob'], no saveId or no lastSaveBy entry: assertFails
test('a body save must start from the stored saveId and record lastSaveBy', ...) // baseSaveId == stored saveId, saveId new, lastSaveBy.<uid> == saveId: assertSucceeds; else assertFails
test('a page created with folderPos {}, newFor [] and sharedWith [] can be filed later', ...); // missing fields on create: assertFails
test('the second of two queued saves is refused after another save landed', ...) // A: s0->a1, B: s0->b1 lands, A's s0->a1 fails, A's a1->a2 fails
test('a title-only change needs no saveId', ...)                     // assertSucceeds
test('a stale save with the same body and a new saveId is refused', ...) // assertFails
test('ownerUid and kind never change', ...)                          // assertFails
test('unknown fields are refused', ...)                              // { ..., colour: 'red' }: assertFails
test('a query on your own pages succeeds; a query over all pages is refused', ...)
test('a page can be deleted only by its owner, only while in Trash', ...) // deletedAt set: owner succeeds; not trashed or not owner: assertFails
test('only the owner sets or clears deletedAt', ...)                 // stage 5 adds the partner case; here a second member can't read it at all
// members.test.ts: a member reads their own members doc; cannot read anyone else's; no one writes members/.
// users.test.ts: a member creates and updates users/{self} (name, email, views, timestamps only); cannot touch users/{other}.
// folders.test.ts: owner-only create/read/update/delete; ownerUid can't change.
```

- [ ] **Step 2:** Run `cd rules-tests && npx firebase emulators:exec --only firestore --project demo-lists "npm test"`. Expected: the new tests fail (deny-all).
- [ ] **Step 3:** Write `firestore.rules`: functions `isMember()`, `isSelf(uid)`, `pageKeys()` (the page fields in `docs/data-model.md` plus `createdAt`, `updatedAt`, `deletedAt`); match blocks for `members/{uid}` (read if self), `users/{uid}`, `folders/{id}`, `pages/{id}` as the tests describe; the catch-all deny stays last. The save check: if any of `body`, `saveId`, `baseSaveId` differs from the stored page, then `request.resource.data.baseSaveId == resource.data.saveId && request.resource.data.saveId != resource.data.saveId && request.resource.data.lastSaveBy[request.auth.uid] == request.resource.data.saveId` and only your `lastSaveBy` entry changed; otherwise `lastSaveBy` is unchanged too. `NoteSaver.save` returns without writing when the body equals the page's.
- [ ] **Step 4:** Run the rules tests. Expected: all pass, `deny_all.test.ts` included.
- [ ] **Step 5: Write the failing Dart tests**

```dart
// positions_test.dart
test('between two neighbours is the midpoint', () => expect(positionBetween(1024, 2048), 1536));
test('no room left returns null', () {
  var hi = 2048.0;
  for (var i = 0; i < 60; i++) { final m = positionBetween(1024, hi); if (m == null) return; hi = m; }
  fail('never ran out of room');
});
test('ties sort by id', () => expect(comparePositioned(5, 'b', 5, 'a'), greaterThan(0)));
// models_test.dart
test('a pending note with null timestamps parses and sorts first by updated', ...);
test('missing sortMode and unknown values parse as manual', ...);
test('folderPos with folderId null is Unfiled; no entry is Unfiled after positioned pages', ...);
test('a folderPos entry naming a folder that no longer exists counts as Unfiled', ...);
test('an empty title displays as Untitled', ...);
// repositories_test.dart (FakeFirebaseFirestore)
test('createNote writes kind note, an empty body, a saveId with baseSaveId equal to it and lastSaveBy {me: it}, empty sharedWith and newFor, and folderPos with the placement', ...);
test('the first save of a new note is accepted (rules) and needs no conflicted copy', ...);
test('setPlacement and setTitle use update() on their field only, leaving other folderPos entries alone', ...);
test('deleteFolder moves its pages to Unfiled keeping their positions; restoreFolder undoes both', ...);
test('ensureUser creates once and keeps createdAt on the next sign-in', ...);
// members_gate_test.dart
testWidgets('a signed-in non-member sees the not-set-up screen with their account ID', ...);
testWidgets('unknown membership shows a spinner, not the not-set-up screen', ...);
testWidgets('a member reaches home', ...);
```

- [ ] **Step 6:** Run `cd app && flutter test`. Expected: the new tests fail to compile or fail.
- [ ] **Step 7:** Implement the Interfaces above. The router sends a signed-in user to `/not-member` when `membershipProvider` is `notMember`, shows a centred progress indicator while it's `unknown` or loading, and calls `ensureUser` once membership is `member`. `NotMemberScreen` shows "This account isn't set up for Lists", the account ID as selectable text (for the owner to copy into the console), and Sign out.
- [ ] **Step 8:** Run `flutter analyze && flutter test && flutter test --platform chrome`. Expected: no issues; all pass.
- [ ] **Step 9:** Commit, push, open PR 5 ("feat: data layer, owner-only rules and the members gate"). Read the Opus review, fix, merge when clean. On main: rules deploy succeeds; the phone update still reaches home for the owner (their members document exists).

---

### Task 6: Folders and the home screen (PR 6, branch `feat/folders`)

**Files:**
- Modify: `app/lib/home_screen.dart`, `app/lib/router.dart` (`/folder/:folderId`, with `unfiled` as the Unfiled ID)
- Create: `app/lib/folders/folder_list.dart` (home body), `app/lib/folders/folder_screen.dart`, `app/lib/folders/folder_dialogs.dart` (name, rename, delete confirm), `app/lib/folders/sort_menu.dart`
- Test: `app/test/folders/home_test.dart`, `app/test/folders/folder_screen_test.dart`

**Interfaces:**
- Consumes: `FolderRepository`, `PageRepository`, `UserRepository`, `sortPages`, `positions.dart`, `foldersProvider`, `myPagesProvider` (Task 5).
- Produces: `FolderScreen({required String folderId})` (`'unfiled'` for Unfiled); `Future<void> reorderPages(PageRepository repo, String uid, List<Page> ordered, int from, int to)` (sets one position, or respaces the whole group via `respaced` when `positionBetween` returns null); the same helper shape for folders, `reorderFolders(FolderRepository repo, List<Folder> ordered, int from, int to)`.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('home lists folders in position order, then Unfiled with its page count', ...);
testWidgets('New folder adds it at the end', ...);
testWidgets('dragging a folder to the top saves one position', ...);
testWidgets('rename and sort mode are saved; Unfiled\'s sort goes to users.views.unfiled.sort', ...);
testWidgets('delete folder asks first, moves its pages to Unfiled, and Undo restores folder and pages', ...);
testWidgets('a folder sorted by updated puts a pending page (null updatedAt) first', ...);
test('reorderPages respaces the group when the gap has run out, keeping the new order', ...);
testWidgets('trashed pages are not listed', ...);
```

- [ ] **Step 2:** Run `cd app && flutter test test/folders`. Expected: FAIL.
- [ ] **Step 3:** Build the home body: a `ReorderableListView` of folder rows (name, page count) with a trailing Unfiled row that doesn't move; an app-bar "New folder" action. `FolderScreen` lists the folder's non-trashed pages through `sortPages`, with drag handles only in manual mode, and an app-bar menu for Rename, Sort and Delete (Sort only for Unfiled). Delete confirms ("Delete <name>? Its pages move to Unfiled."), then shows a snackbar "Folder deleted" with Undo calling `restoreFolder`.
- [ ] **Step 4:** Run `flutter analyze && flutter test && flutter test --platform chrome`. Expected: all pass.
- [ ] **Step 5:** Commit, PR 6 ("feat: folders and the home screen"), review, merge.

---

### Task 7: Notes (PR 7, branch `feat/notes`)

**Files:**
- Modify: `app/pubspec.yaml` (add `flutter_markdown_plus`, `markdown`, `url_launcher`), `app/lib/router.dart` (`/note/:pageId`), `app/lib/folders/folder_screen.dart` (New note FAB), `app/lib/main.dart` (run `NoteSaver.reconcile()` once after the members gate passes)
- Create: `app/lib/notes/markdown_tasks.dart`, `app/lib/notes/draft_store.dart`, `app/lib/notes/note_saver.dart`, `app/lib/notes/note_screen.dart`, `app/lib/notes/move_to_folder.dart`
- Test: `app/test/notes/markdown_tasks_test.dart`, `app/test/notes/note_saver_test.dart`, `app/test/notes/note_screen_test.dart`

**Interfaces:**
- Consumes: `PageRepository` (`createNote`, `setTitle`, `saveNoteBody`, `NoteConflict`, `setPlacement`), `Page`, `Placement`, `positionAfter` (Task 5); `FolderScreen` (Task 6).
- Produces:
  - `String toggleTask(String body, int index)`: flips the `index`-th task marker (`[ ]` ↔ `[x]`, `[X]` counts as checked) on lines matching `^\s*([-*+]|\d+[.)])\s+\[( |x|X)\]`, skipping fenced code blocks; returns `body` unchanged when there's no such task.
  - `class NoteDraft { final String pageId; final String body; final String baseSaveId; final String saveId; }`; `abstract interface class DraftStore { Future<NoteDraft?> read(String pageId); Future<void> write(NoteDraft draft); Future<void> delete(String pageId); Future<List<NoteDraft>> all(); }`; `PrefsDraftStore implements DraftStore` (shared_preferences, key `draft.<pageId>`, JSON).
  - `class NoteSaver(PageRepository pages, DraftStore drafts, String uid, {Future<void> Function()? waitForPendingWrites, Future<Page?> Function(String id)? fetchFromServer})`: `Future<void> save(Page page, String body)`; `Future<void> reconcile()`; `final noteSaverProvider`.

**How `save` and `reconcile` behave** (the part the tests can't fully determine):
- The editor holds its own `baseSaveId`: the `saveId` of the version its text was loaded from, then of each of its own saves. It does not follow the newest snapshot while there is unsaved typing; it changes only when the editor's text is replaced with the server's (no unsaved typing, or after a refusal once the copy is made).
- `save`: make a new `saveId`, write the draft (`body`, `baseSaveId: page.saveId`, `saveId`) first; then `saveNoteBody(page.id, body, baseSaveId: page.saveId, saveId: saveId)`. On success, delete the draft only if its body is still `body` (a newer save may have replaced it). On `NoteConflict`: if a draft is still there, create the copy from the draft's body, then delete the draft; if not, another refused write already handled it, so do nothing.
- The copy: `createNote` with title `"<displayTitle> (conflicted copy)"`, the draft's body, and the original's placement for this user, positioned right after the original.
- `reconcile`: runs when the phone is next online (it awaits `waitForPendingWrites()`, which only completes online), then for each draft fetches the page from the server; if the fetch fails, keep the draft; if the server's `lastSaveBy.<uid>` equals the draft's `saveId`, or the bodies match, the save landed: delete the draft; if the page no longer exists or the read is refused (unshared), make a new private note in Unfiled from the draft; otherwise make the copy and delete the draft. A copy that turns out unnecessary is acceptable; a lost edit is not.

- [ ] **Step 1: Write the failing tests**

```dart
// markdown_tasks_test.dart
test('toggles the second task only', () => expect(toggleTask('- [ ] a\n- [ ] b', 1), '- [ ] a\n- [x] b'));
test('unchecks [X] and numbered tasks', () => expect(toggleTask('1. [X] a', 0), '1. [ ] a'));
test('ignores tasks inside fenced code', () => expect(toggleTask('```\n- [ ] no\n```\n- [ ] yes', 0), '```\n- [ ] no\n```\n- [x] yes'));
test('out of range leaves the body alone', ...);
// note_saver_test.dart (fake PageRepository and in-memory DraftStore)
test('a confirmed save clears the draft', ...);
test('a refused save creates "Shopping ideas (conflicted copy)" with the unsaved text, in the same folder, and clears the draft', ...);
test('a chain of five refused autosaves makes one copy, with the latest text', ...);
test('a failure other than permission-denied keeps the draft and reports an error, with no copy', ...);
test('a body over 900,000 UTF-8 bytes is not saved and the editor says so', ...);
test('reconcile after a restart: lastSaveBy[uid] is the draft\'s saveId (even after two later saves by someone else) -> draft cleared, no copy; page gone -> new private note; neither matches and bodies differ -> copy made; offline -> draft kept', ...);
// note_screen_test.dart
testWidgets('a new note opens in edit mode; typing saves after the pause from the page\'s saveId', ...);
testWidgets('the formatted view shows headings, bullets and a table', ...);
testWidgets('tapping the second checkbox saves the body with only that line ticked', ...);
testWidgets('a remote save arriving during unsaved typing does not change the next save\'s baseSaveId', ...);
testWidgets('Move to folder changes this user\'s placement', ...);
```

- [ ] **Step 2:** Run `cd app && flutter test test/notes`. Expected: FAIL.
- [ ] **Step 3:** Implement the Interfaces. `NoteScreen`: a title field (saved with `setTitle` after a 600 ms pause) and the body, shown formatted with `MarkdownBody` (GitHub-flavoured extension set; links open with `url_launcher`; images by URL load as network images) and switching to a raw multi-line `TextField` on tap or with an Edit button. Body saves go through `NoteSaver.save` 800 ms after typing stops and when the screen closes. Checkboxes come from the markdown widget's checkbox builder, numbered in build order, and call `toggleTask`. A remote change shows up when the body isn't being edited; while it is, the editor keeps your text (a refused save becomes the copy). "New note" creates the page in the current folder (or Unfiled) at `positionAfter(last)` and opens it in edit mode.
- [ ] **Step 4:** Run `flutter analyze && flutter test && flutter test --platform chrome`. Expected: all pass.
- [ ] **Step 5:** Commit, PR 7 ("feat: Markdown notes with conflicted copies"), review, merge. On the phone: write a note offline, reconnect, see it on the web.

---

### Task 8: Trash, undo, search and the sync mark (PR 8, branch `feat/trash-search`)

**Files:**
- Modify: `app/lib/data/page_repository.dart` (`trashPage`, `restorePage`, `purgeExpired`), `app/lib/main.dart` (run `purgeExpired` once after the members gate passes), `app/lib/notes/note_screen.dart` (Delete in the menu), `app/lib/folders/folder_screen.dart` (swipe or menu to delete), `app/lib/home_screen.dart` (Search and Trash actions, the sync mark), `app/lib/router.dart` (`/trash`, `/search`)
- Create: `app/lib/trash/trash_screen.dart`, `app/lib/search/search_screen.dart`, `app/lib/search/search.dart`, `app/lib/sync_mark.dart`
- Test: `app/test/trash_test.dart`, `app/test/search_test.dart`, `app/test/sync_mark_test.dart`

**Interfaces:**
- Consumes: `PageRepository`, `myPagesProvider`, `watchPendingWrites` (Task 5); `NoteScreen` (Task 7).
- Produces: `Future<void> trashPage(String id)` (sets `deletedAt: serverTimestamp`); `Future<void> restorePage(String id)` (`FieldValue.delete()` on `deletedAt`, never `null`; no query ever filters on `deletedAt`); `Future<int> purgeExpired(String uid, {DateTime? now})` (permanently deletes the user's pages with `deletedAt` 30 or more days before `now`, returning how many; a comment says stage 4 must delete the page's subcollections first, in batches of 500, and the page last); `List<SearchHit> searchPages(List<Page> pages, String query)` with `class SearchHit { final Page page; final String snippet; }`; `SyncMark` widget.

- [ ] **Step 1: Write the failing tests**

```dart
testWidgets('deleting a note moves it to Trash with a "Moved to Trash" snackbar; Undo restores it', ...);
test('purgeExpired deletes pages trashed 30+ days ago and keeps newer ones and untrashed ones', ...);
testWidgets('Trash lists trashed pages newest first, says "Pages in Trash are deleted after 30 days", and Restore puts one back in its folder', ...);
test('searchPages matches title or body ignoring case, skips trashed pages, and returns a snippet around the first match', ...);
test('an empty query returns nothing', ...);
testWidgets('the sync mark shows "Not synced yet" while writes are pending and hides after', ...);
```

- [ ] **Step 2:** Run `cd app && flutter test`. Expected: the new tests FAIL.
- [ ] **Step 3:** Implement. The sync mark is a small `cloud_upload_outlined` icon in the home app bar, coloured with the theme's `pendingUpload`, tooltip "Not synced yet", shown while `watchPendingWrites` is true. Search filters as you type over `myPagesProvider` (no Firestore query) and opens the note on tap. Trash shows title, folder and how long ago it was deleted.
- [ ] **Step 4:** Run `flutter analyze && flutter test && flutter test --platform chrome`. Expected: all pass.
- [ ] **Step 5:** Commit, PR 8 ("feat: Trash, undo, search and the sync mark"), review, merge. **Milestone: your notes live here.**

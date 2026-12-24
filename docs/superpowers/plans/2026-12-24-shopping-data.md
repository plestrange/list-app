# Shopping data (Stage 4, PR 11a) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The data layer for shopping lists: Firestore rules, models, repository, the remembered-item key, and Trash emptying that handles a list's subcollections. No screens; PR 11 builds those.

**Architecture:**
- The page rules check a shape per `kind`. Rules for the three subcollections look the page up with `getAfter()`, so a list and its aisles can be created in one batch.
- `ShoppingRepository` sends every write at once and never waits for the server. It hands each write to the existing pending tracker, so the "not synced yet" mark covers shopping items too.
- `watchMyPages` returns every kind of page. Screens show only the supported kinds; positions and folder deletes use them all.

**Tech Stack:** Firestore rules, vitest with the Firestore emulator, Dart/Flutter, Riverpod, `fake_cloud_firestore`, and one new dependency, `unorm_dart` (Dart has no built-in NFC).

**Spec:** [Stage 4 design](../specs/2026-12-23-stage-4-shopping-design.md) (the PR table and "Carried over") and [data model](../../data-model.md) (Conventions, Shopping lists).

## Global Constraints

- Every rule that allows anything requires `isMember()`. Pages and their subcollections are owner-only until Stage 5.
- Writes to an existing document are `update()` naming only the changed fields. Remembered items are the exception: always `set(merge)` with `name`, `lastUsed` and, when it changed, `aisleId`; never `createdAt`.
- An entry's write and its remembered item's write are separate, never one batch.
- Every other document has `createdAt` and `updatedAt`, set with `FieldValue.serverTimestamp()`.
- "No aisle" is `aisleId: ''`. An unchecked entry has `checked: false`, `checkedBy: ''` and no `checkedAt` field (Undo uses `FieldValue.delete()`, never null).
- The key function is frozen once shipped, and must give the same result on Android and the web.
- **`maxBatchWrites = 200`.** Measured on the emulator on 2026-12-24 with draft rules: one list's batch passed at every size up to 500 writes, because its page and the member document are each looked up once. A batch touching 10 different lists was refused. So **a batch never spans two lists**. 200 leaves room below 500 because the live service wasn't measured.
- Left for PR 12a, and refused by these rules until then: `storeIds` and `storeAisleOrders`. PR 12a must treat both as optional, since lists made before it won't have them.
- Left for PR 11: stream providers, screens, routes, and hiding checked entries.

## Review Focus

1. **Both people check the same item offline, then one taps Undo:** the other's check stays. Rules refuse checking an already-checked entry, and refuse undoing someone else's check. (Task 2)
2. **A new list opened before the server has it:** the server refuses to let the app listen under a page it doesn't know yet, which ends the stream. The app must listen again, not show an error. (Task 4)
3. **Items added with no signal:** the call returns at once, both writes are queued, and the sync mark stays on until they land. (Task 4)
4. **A list restored on one device while another device's old copy says "30 days in Trash":** its items survive. (Task 6)
5. **The same name typed on the phone and the web** (`İ`, a final `Σ`, composed or decomposed accents, `/`): one key. (Task 3)

---

### Task 1: Page rules per kind

**Files:**
- Modify: `firestore.rules` (the `/pages/{id}` block), `rules-tests/pages.test.ts`
- Commit with it: this plan and the wording fixes already made in the two designs, the roadmap and `docs/data-model.html`

**Interfaces:**
- Produces: a valid shopping page is the common keys (`kind, title, ownerUid, sharedWith, folderPos, newFor, createdAt, updatedAt`, optional `deletedAt`) plus `defaultAisleOrder` (list), and nothing else.

- [ ] **Step 1: Write the failing tests.** Add a `shopping(uid, over)` builder beside `note()`, with `defaultAisleOrder: []`.
  - `a member can create, title, file, trash and restore a shopping list`: each `assertSucceeds`.
  - `a shopping list has no note fields, and a note no shopping fields`: refused are `shopping` with `body: ''`, `shopping` without `defaultAisleOrder`, `shopping` with `defaultAisleOrder: 'x'`, and `note` with `defaultAisleOrder: []`.
  - `a shopping list starts private and not in Trash`: refused with `sharedWith: ['bob']`, `newFor: ['bob']`, `ownerUid: 'bob'` or `deletedAt`.
  - `only the owner reads or changes a shopping list`: bob's get and title update are refused.
  - `kinds this version doesn't know are refused`: creating `recipe` or `pantry` fails.
  - Change `a body is saved only into a note` to seed a stored `shopping` page: the body save fails and a title update succeeds.
- [ ] **Step 2: Run to see them fail.**

  Run: `cd rules-tests && npx firebase emulators:exec --only firestore --project demo-lists "npx vitest run pages.test.ts"`
  Expected: the shopping create test FAILS with PERMISSION_DENIED.
- [ ] **Step 3: Implement.** Split `pageKeys()` into common, note and shopping keys. `pageShape()` checks the common types plus the shape for the page's own `kind`, using both `hasAll` and `hasOnly`; any other kind is refused. The create checks on `saveId`/`baseSaveId`/`lastSaveBy`, and `saveRules()`, apply only when `kind == 'note'`.
- [ ] **Step 4: Run the page tests, then the importer's emulator tests,** which write imported notes through these same rules.

  Run the Step 2 command, then: `cd importer && ../rules-tests/node_modules/.bin/firebase emulators:exec --only firestore --project demo-lists "uv run pytest"`
  Expected: PASS for both.
- [ ] **Step 5: Commit.** `git add firestore.rules rules-tests docs && git commit -m "feat: page rules per kind; shopping lists allowed"`

### Task 2: Rules for aisles, remembered items and entries

**Files:**
- Modify: `firestore.rules`, `docs/data-model.md`, `docs/data-model.html`
- Create: `rules-tests/shopping.test.ts`

**Interfaces:**
- Produces, under `pages/{listId}/`:

| Collection | Required | Optional | Never changes |
|---|---|---|---|
| `aisles/{id}` | `name`, `createdAt`, `updatedAt` | `ruleAisle` (string, set at creation only) | `ruleAisle`, `createdAt` |
| `rememberedItems/{key}` | `name`, `lastUsed` | `aisleId` | |
| `shoppingEntries/{id}` | `name`, `aisleId`, `note`, `checked`, `position`, `addedBy`, `checkedBy`, `createdAt`, `updatedAt` | `checkedAt` | `addedBy`, `createdAt` |

- [ ] **Step 1: Write the failing tests.**

  Access:
  - `the owner reads and writes under a list; another member and a stranger can't`: get, list, create, update and delete in all three collections.
  - `nothing is written under a missing page, or under a note`.
  - `writes under a trashed list still land`.

  Fields:
  - `ruleAisle is set at creation only`: creating with or without it succeeds. Adding, changing or removing it later fails; renaming the aisle succeeds.
  - `unknown fields and wrong types are refused` in each collection, `storeIds` included.
  - `addedBy is me and never changes`; `an entry starts unchecked`.

  Checking (Review Focus 1):

```ts
const check = (uid: string) => ({ checked: true, checkedAt: serverTimestamp(), checkedBy: uid, updatedAt: serverTimestamp() });
const undo = { checked: false, checkedAt: deleteField(), checkedBy: '', updatedAt: serverTimestamp() };
```

  - `check then undo is accepted`; `a checked entry's note can still be edited`.
  - `checking an entry someone else has checked is refused, and so is undoing it`: seed `checkedBy: 'bob'`; alice's `check('alice')` and `undo` both fail.
  - `checkedAt must be the server's time`: `check` with `checkedAt: new Date(0)` fails, as does `checkedBy: 'bob'`.

  Remembered items:
  - `two phones making the same item, either order, keep the aisle`: write `{name, lastUsed, aisleId: 'a1'}` and `{name, lastUsed}` with `{merge: true}` in both orders. Both succeed, and `aisleId` reads back as `'a1'`.
  - `createdAt on a remembered item is refused`.

  Batches at real size, each one `writeBatch`:
  - `a list with its 10 starter aisles` (11 writes).
  - `a converted 100-line note's list` (page, 10 aisles, 100 entries).
  - `50 day-old checked items deleted, 3 already gone`: succeeds, because a delete rule never reads `resource.data`.
  - `a full purge batch of 200 under a trashed list`.
  - `the page and its children can't be deleted in one batch`: fails. Children first and then the page on its own succeeds.
- [ ] **Step 2: Run to see them fail.** The Task 1 command with `shopping.test.ts`. Expected: every `assertSucceeds` FAILS.
- [ ] **Step 3: Implement** the three `match` blocks inside `/pages/{id}`. Reads check the page with `get()`, writes with `getAfter()`. Both require `isMember()`, `kind == 'shopping'` and `ownerUid == request.auth.uid`. Mark them `TODO(stage 5)` for `sharedWith`. The check rule:

```
function checkRules() {
  let d = request.resource.data;
  let old = resource.data;
  return !d.diff(old).affectedKeys().hasAny(['checked', 'checkedAt', 'checkedBy'])
    || (old.checked == false && d.checked == true
      && d.checkedAt == request.time && d.checkedBy == request.auth.uid)
    || (old.checked == true && old.checkedBy == request.auth.uid && unchecked());
}
```

  `unchecked()` is `checked == false`, no `checkedAt`, `checkedBy == ''`; creating an entry uses it too.
- [ ] **Step 4: Update the data model,** in both files:
  - `aisles` gains `ruleAisle` (string): "The starter aisle it was made from, e.g. `produce`, so the aisle rules still find it after a rename. Set only at creation, never changed; absent on aisles you add." Add it to the Mermaid diagram and the page's aisles box.
  - `checkedBy`: replace "Who last checked it" with "Who checked it. If both people check it offline, the first to reach the server counts, and only that person's Undo works".
  - In `data-model.md`'s Trash convention, replace "stage 4 tests batches … sets the app's batch size to what passes" with the measured result: 200 writes, never spanning two lists.
  - Update the "Last updated" date, and add a line to the page's change log.
- [ ] **Step 5: Run the whole rules suite.** `cd rules-tests && npx firebase emulators:exec --only firestore --project demo-lists "npm test"`. Expected: PASS.
- [ ] **Step 6: Commit.** `feat: rules for aisles, remembered items and shopping entries`

### Task 3: The remembered-item key

**Files:**
- Create: `app/lib/shopping/item_key.dart`, `app/test/shopping/item_key_test.dart`
- Modify: `app/pubspec.yaml`, `app/pubspec.lock` (`flutter pub add unorm_dart`)

**Interfaces:**
- Produces: `String itemKey(String name)`. Its doc comment says it is frozen, and that better plural handling belongs in suggestions.

- [ ] **Step 1: Write the failing tests,** as one table of input → exact key. It is the frozen contract: rows may be added, never changed.

| Input | Key | Why |
|---|---|---|
| `Red onions`, `  red   ONION ` | `i-red onion` | case, spaces, plural |
| `tomatoes`, `Tomato` | `i-tomato` | `oes` |
| `peaches`, `radishes`, `boxes` | `i-peach`, `i-radish`, `i-box` | `ches`, `shes`, `xes` |
| `berries`, `berry` | `i-berry` | `ies` |
| `cookies`, `cookie` | `i-cooky` | both forms meet; the key is never shown |
| `pies`, `pie` | `i-pie` | too short for `ies` |
| `leaves`, `loaves`, `knives`, `halves` | `i-leaf`, `i-loaf`, `i-knife`, `i-half` | word list |
| `quiches`, `brioches` | `i-quiche`, `i-brioche` | word list |
| `olives`, `chives` | `i-olive`, `i-chive` | not `ves` → `f` |
| `hummus`, `asparagus`, `glasses`, `molasses`, `Swiss`, `gas` | unchanged, lowercase | not plurals, or would clash |
| `green beans` / `greens beans` | `i-green bean` / `i-greens bean` | only the last word changes |
| `Lay's` | `i-lay's` | no letter before the `s` |
| `cafe\u0301`, `caf\u00e9` | `i-caf\u00e9` | NFC |
| `\u0130`, `I\u0307` | `i-i` | phone and web lowercase `İ` differently |
| `ΟΔΟΣ`, `οδος` | `i-οδοσ` | and a final `Σ` |
| `half/half`, `2% milk` | `i-half%2Fhalf`, `i-2%25 milk` | escaping |
| `.`, `..`, `__x__` | `i-.`, `i-..`, `i-__x__` | reserved IDs |

  - `a long name is cut to 400 bytes on a character boundary`: for `'é' * 300` the key is `i-` plus 199 `é` (400 bytes). For `'é' * 198 + '//'` it's `i-` plus 198 `é` (398 bytes), because `%2F` is never split.
- [ ] **Step 2: Run to see them fail.** `cd app && flutter test test/shopping/item_key_test.dart`. Expected: compile error.
- [ ] **Step 3: Implement,** in this exact order:
  1. NFC; replace `İ` with `i`; `toLowerCase()`; replace `ς` with `σ`; NFC again.
  2. Trim, and collapse each `\s+` to one space.
  3. Make the **last word** singular. The first rule that applies wins:
     1. The word list: `glasses` and `molasses` stay; `leaves→leaf`, `loaves→loaf`, `knives→knife`, `halves→half`, `quiches→quiche`, `brioches→brioche`, `canoes→canoe`.
     2. 3 characters or fewer: stays.
     3. Longer than 4, ending `ies` or `ie`: that ending becomes `y`.
     4. Longer than 5, ending `oes`: drop `es`.
     5. Ending `ches`, `shes`, `xes`, `sses` or `zzes`: drop `es`.
     6. Ending `ss` or `us`: stays.
     7. Ending `s` after a letter (`\p{L}`): drop the `s`.
  4. Escape `%` as `%25` and `/` as `%2F`, and prefix `i-`.
  5. Keep whole characters (an escape counts as one) while the UTF-8 length, prefix included, is at most 400.
- [ ] **Step 4: Run on both platforms.** `flutter test test/shopping/item_key_test.dart && flutter test --platform chrome test/shopping/item_key_test.dart`. Expected: PASS on both.
- [ ] **Step 5: Commit.** `feat: remembered-item key`

### Task 4: Models and the shopping repository

**Files:**
- Create: `app/lib/data/shopping_models.dart`, `app/lib/data/shopping_repository.dart`, `app/lib/data/retry_refused.dart`
- Modify: `app/lib/data/models.dart` (`Page.defaultAisleOrder`), `app/lib/data/pending_deletes.dart` (its comment and log now say "write": it follows any write)
- Test: `app/test/data/shopping_repository_test.dart`, `app/test/data/retry_refused_test.dart`

**Interfaces:**
- Consumes: `itemKey` (Task 3), `RuleAisle`, `Placement`, `PendingDeletes.track`.
- Produces:

```dart
// models.dart: Page gains `final List<String> defaultAisleOrder;`, default const [].
// shopping_models.dart: each has fromSnapshot, and tolerates missing or mistyped fields.
class Aisle { String id, name; String? ruleAisle; }
class RememberedItem { String key, name, aisleId; DateTime? lastUsed; }
class ShoppingEntry { String id, name, aisleId, note, addedBy, checkedBy; bool checked;
  DateTime? checkedAt, createdAt; double position; }

const maxBatchWrites = 200;
class ShoppingRepository {
  ShoppingRepository(FirebaseFirestore db, {PendingDeletes? pending});
  String createList(String uid, {required Placement placement, String title = '',
      List<RuleAisle> starterAisles = const []});
  Stream<List<Aisle>> watchAisles(String listId);
  Stream<List<RememberedItem>> watchRememberedItems(String listId); // newest first, pending first
  Stream<List<ShoppingEntry>> watchEntries(String listId);          // checked included, by position
  String addEntry(String listId, String uid, {required String name, required double position,
      String aisleId = '', String note = ''});
  void setEntryAisle(String listId, ShoppingEntry entry, String aisleId, {required double position});
  void setEntryNote(String listId, String entryId, String note);
  void renameEntry(String listId, String entryId, String name);
  void setEntryPosition(String listId, String entryId, double position);
  void checkEntry(String listId, String entryId, String uid);
  void undoCheck(String listId, String entryId);
  void deleteEntry(String listId, String entryId);
  void restoreEntry(String listId, ShoppingEntry entry); // undo of deleteEntry: same ID and createdAt
                                                         // (server time if createdAt was still pending)
  Future<int> deleteOldChecked(String listId, {DateTime? now});
}
final shoppingRepositoryProvider; // uses firestoreProvider and pendingDeletesProvider

Stream<T> retryRefused<T>(Stream<T> Function() open, Future<void> Function() settled);
```

  Writes return nothing to await: offline, their Futures never complete. Failures are logged by the tracker, which is also how an Undo on a deleted entry is skipped quietly.

- [ ] **Step 1: Write the failing tests.**
  - `createList writes the page and its starter aisles`: the page's keys are exactly Task 1's. Each aisle has its rule's `name`, and its `key` as `ruleAisle`. `defaultAisleOrder` is the aisle IDs in the order given. With no starter aisles it's `[]`.
  - `addEntry writes the entry and remembers the name`: the entry has exactly Task 2's fields, with the name trimmed. The remembered item at `itemKey(name)` has only `name` and `lastUsed`, even when `aisleId` was given: an aisle from a rule isn't your choice.
  - `adding again keeps the remembered aisle and makes a second entry`.
  - `a blank name throws ArgumentError and writes nothing`, for `addEntry` and `renameEntry`.
  - `setEntryAisle changes the entry and remembers the aisle`.
  - `renameEntry remembers the new name and leaves the old item`.
  - `check then undo`: `checkedAt` is present, then absent; `checkedBy` is `uid`, then `''`.
  - `undoCheck on a deleted entry does nothing`: no throw, and no document appears.
  - `deleteEntry then restoreEntry gives back the same entry`.
  - `deleteOldChecked` with `now` fixed: deletes entries checked 25 hours ago. Keeps those checked 23 hours ago, those with a null `checkedAt`, and unchecked ones. Returns the count, and handles 250 entries.
  - `writes don't wait, and count as pending` (Review Focus 3): `addEntry` returns its ID synchronously, `pending.any` is true straight after, and false after `pumpEventQueue()`.
  - `retryRefused` (Review Focus 2), with hand-made streams:
    - permission-denied, then `settled()` completes: opens a second time, and the listener sees only data.
    - refused again: the error is passed on, and it isn't opened a third time.
    - any other error: passed on, with no retry.
    - cancelled while waiting: never reopens.
- [ ] **Step 2: Run to see them fail.** `flutter test test/data/shopping_repository_test.dart test/data/retry_refused_test.dart`. Expected: compile error.
- [ ] **Step 3: Implement.**
  - `createList` is one batch. `addEntry` and `setEntryAisle` make two separate writes.
  - The three `watch` methods go through `retryRefused(…, db.waitForPendingWrites)`.
  - `deleteOldChecked` queries `checked == true` with `Source.server`, so an old cached copy can't delete an entry that Undo has since put back. Offline or refused, it logs and returns 0. It deletes entries whose `checkedAt` is before `now - 24 h`, in batches of `maxBatchWrites`.
- [ ] **Step 4: Run.** The Step 2 command, then `flutter analyze`. Expected: PASS, no issues.
- [ ] **Step 5: Commit.** `feat: shopping repository and models`

### Task 5: Positions and folder deletes see every page

**Files:**
- Modify: `app/lib/data/page_repository.dart`, `app/lib/home/home_sections.dart`, `app/lib/home_screen.dart`, `app/lib/notes/note_screen.dart`
- Test: `app/test/data/repositories_test.dart`, `app/test/folders/home_test.dart`

**Interfaces:**
- Produces:
  - `watchMyPages(uid)` returns all of my pages, whatever their kind.
  - `allMyPagesProvider` (`StreamProvider<List<Page>>`): the same.
  - `myPagesProvider` (`Provider<AsyncValue<List<Page>>>`): only `kind.isSupported`, for anything shown. Existing readers keep working unchanged.

- [ ] **Step 1: Write the failing tests,** using a `recipe` page as the kind with no screen.
  - Change the two `watchMyPages leaves out…` tests: `watchMyPages` returns every kind, and `myPagesProvider` leaves out `recipe` and unknown kinds.
  - `deleting a folder moves a page this version can't show to Unfiled, and Undo puts it back`.
  - `a new note goes after a page this version can't show`: a hidden page at 4096 in Unfiled; the new note's position is 5120.
  - `a page this version can't show has no card and isn't counted`.
- [ ] **Step 2: Run to see them fail.** `flutter test test/data/repositories_test.dart test/folders/home_test.dart`
- [ ] **Step 3: Implement.** Use `allMyPagesProvider` for the pages given to `deleteFolder`/`restoreFolder`, for finding the last position in `newNoteIn` (both the menu and the + button), and for `moveToFolder`. `NoteSaver` already calls `watchMyPages`, so it now sees them all.
- [ ] **Step 4: Run the whole app suite.** `flutter analyze && flutter test`. Expected: PASS.
- [ ] **Step 5: Commit.** `fix: positions and folder deletes count pages of every kind`

### Task 6: Emptying Trash for lists; shopping becomes a supported kind

**Files:**
- Modify: `app/lib/data/models.dart` (`isSupported`), `app/lib/data/page_repository.dart` (`purgeExpired`)
- Test: `app/test/trash_test.dart`, `app/test/data/repositories_test.dart`

**Interfaces:**
- Produces: `PageKind.isSupported` is true for `note` and `shopping`. `purgeExpired(uid, {now})` keeps its signature.

Widening goes last, so no commit can delete a list's page and leave its items behind. Nothing in the app makes a list until PR 11, which adds the screen. Until then a list's card would open the note screen's "not found" state.

- [ ] **Step 1: Write the failing tests.**
  - `purgeExpired deletes an expired list's aisles, remembered items and entries, then the page`: with 250 entries, nothing is left.
  - `a list trashed 29 days ago keeps everything`.
  - `a list restored on another device keeps its items` (Review Focus 4). Put the per-list work in `@visibleForTesting Future<bool> purgeList(String id, DateTime cutoff)`, and call it on a list with no `deletedAt`: returns false, and all documents remain.
  - `a recipe is left alone`: change the existing shopping test to `recipe`.
  - Update the `isSupported` expectations: shopping is now true.
- [ ] **Step 2: Run to see them fail.** `flutter test test/trash_test.dart test/data/repositories_test.dart`
- [ ] **Step 3: Implement.** Notes go first, as today. Then each expired list goes through `purgeList`, with its own try/catch so that one failure (offline, for example) is logged and doesn't stop the rest:
  1. Read the page again with `Source.server`. Stop, returning false, unless it's still in Trash and past the cutoff.
  2. For each subcollection, read up to `maxBatchWrites` documents from the server, delete them in one awaited batch, and repeat until none are left.
  3. Check all three again; if any document has appeared, repeat step 2.
  4. Delete the page in its own write, through `deletes.track`.
- [ ] **Step 4: Run everything CI runs.** In `app/`: `dart format --output=none --set-exit-if-changed lib test && flutter analyze && flutter test && flutter test --platform chrome && flutter build web --release`. Then the full rules suite (Task 2, Step 5) and the importer suite (Task 1, Step 4). Expected: all PASS.
- [ ] **Step 5: Commit.** `feat: Trash empties shopping lists, children first`

## Before pushing

Local review rounds as in CLAUDE.md (at most 3), then one push and the PR. Merging deploys the new rules. That's safe for the version on the phones now: notes keep exactly the same shape.

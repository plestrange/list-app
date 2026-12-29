# Stage 5: Sharing Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Share any note or shopping list with the other person in the household, who can edit it, file it in their own folders, and leave it.

**Architecture:**
- No new collections or fields. Sharing writes `sharedWith`, `newFor` and `folderPos`, which every page already has; the security rules decide who may change what.
- "My pages" becomes two queries merged on the device: pages I own, and pages shared with me. Everything built on `allMyPagesProvider` then sees both.
- The app finds the other person through the household's `memberUids`, and their name in `users/{uid}`.

**Tech Stack:** Firestore rules, vitest with the Firestore emulator, Dart/Flutter, Riverpod, `fake_cloud_firestore`. No new dependencies.

**Spec:** [main design](../specs/2026-12-18-list-app-design.md) (Sharing flow, Deleting, Testing) and [data model](../../data-model.md) (Access, Household, Pages).

## Pull requests

Each is its own branch, merged and deployed before the next starts.

| PR | Tasks | Branch | What changes for you |
|---|---|---|---|
| 13 | 1, 2 | `feat/stage-5-household` | Nothing visible. Your partner can sign in on the web |
| 13a | 3 | `feat/trash-age-rule` | Nothing visible |
| 14a | 4, 5, 6 | `feat/stage-5-sharing-data` | Nothing visible |
| 14b | 7, 8, 9 | `feat/stage-5-sharing-screens` | Share, Stop sharing, Leave, the "New" badge, who added an item |
| 14c | 10, 11 | `feat/stage-5-shared-trash` | The read-only Trash banner, safer links, the sign-out warning |
| 15 | 12 | `fix/two-phone-check`, if needed | Your partner gets the phone app; two-phone check |

The docs commit already on `docs/stage-5-sharing`, with this plan, goes in PR 13.

## Global Constraints

- Every rule that allows anything requires `isMember()`. No rule writes `members/`.
- Writes to an existing page are `update()` with named fields and dotted paths. `sharedWith` and `newFor` change only through `arrayUnion` and `arrayRemove`.
- Sharing, leaving, opening and filing a page don't change its `updatedAt`.
- Only the owner shares, unshares, trashes, restores, converts or deletes a page.
- The household ID is exactly `home`, for both people.
- Rules and app deploy in separate workflows, so a new app can briefly meet the old rules. No text may be lost when that happens.
- Never await a Firestore write before going on: offline it doesn't complete.
- `itemKey` is frozen.
- Names shown: the person's `users` name, else their email, else "Someone".
- Commit messages end with the attribution line; PR descriptions with theirs.

The rules below were tried on the emulator on 2026-12-29 with a draft of these tests, and behaved as described.

## Review Focus

1. **The phone's clock is wrong by a month:** no list loses its items while it could still be restored. (Task 3)
2. **A page is unshared while the other person is typing in it:** the screen closes and their unsaved text becomes one private note, not several. (Tasks 6 and 9)
3. **A conflicted copy can't be shared** (old rules, or the person left the household): it's saved as a private note instead of being lost. (Task 6)
4. **You're the only one in the household, or the other person's name hasn't loaded:** no Share item, or "Someone"; nothing crashes. (Tasks 2 and 7)
5. **Your partner deletes an item you added, then you leave or are unshared before they tap Undo:** the item still comes back. (Task 5)

---

## PR 13: Household

### Task 1: Rules for reading the other person's name

**Files:**
- Modify: `firestore.rules` (top-level functions, `/users/{uid}`), `rules-tests/users.test.ts`

**Interfaces:**
- Produces: rules function `householdOf(uid)`, used by Task 4.

- [ ] **Step 1: Write the failing tests.** Seed carol with `householdId: 'cabin'`, dave and erin with none, and a `users` document for each.
  - `people in one household read each other's user document`: alice gets `users/bob`, and bob gets `users/alice`.
  - `no one else reads it`: refused are alice getting carol's, dave getting erin's (neither has a household), stranger getting bob's, alice getting `users/nobody`, and alice listing `users`.
  - Change the existing `a member cannot touch or read another user's document` to `a member cannot write another user's document`, dropping its `getDoc` line.
- [ ] **Step 2: Run to see the first test fail.**

  Run: `cd rules-tests && npx firebase emulators:exec --only firestore --project demo-lists "npx vitest run users.test.ts"`
  Expected: FAIL with PERMISSION_DENIED on `users/bob`.
- [ ] **Step 3: Implement.** `allow get` on users becomes `isMember() && (isSelf(uid) || sharesMyHousehold())`:

```
// Top level, beside isMember():
function householdOf(uid) {
  return get(/databases/$(database)/documents/members/$(uid)).data.get('householdId', '');
}
// In /users/{uid}. Two people with no household don't share one.
function sharesMyHousehold() {
  return householdOf(request.auth.uid) != ''
    && exists(/databases/$(database)/documents/members/$(uid))
    && householdOf(uid) == householdOf(request.auth.uid);
}
```

- [ ] **Step 4: Run the whole rules suite.** Same command with `"npm test"`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat: rules let a household read each other's names`

### Task 2: The other people in the household

**Files:**
- Modify: `app/lib/data/household_repository.dart`, `docs/superpowers/plans/2026-12-18-list-app-roadmap.md` (split 14b, add 14c)
- Test: `app/test/data/household_repository_test.dart`

**Interfaces:**
- Produces:

```dart
class Person { const Person({required this.uid, required this.name}); final String uid; final String name; }
// HouseholdRepository
Stream<List<Person>> watchOthers(String hid, String uid);
// Providers
final othersProvider = StreamProvider<List<Person>>(...);  // [] without a household
String nameOf(List<Person> others, String uid);            // 'Someone' when not among them
```

- [ ] **Step 1: Write the failing tests.**
  - `watchOthers gives everyone who joined but me, with their names`: `memberUids: ['u1', 'u2']`, `users/u2` named Sam → one `Person('u2', 'Sam')`.
  - `a person who joins or changes name shows without a restart`: start with `['u1']`, expect `[]`; add `u2`, expect Sam; rename, expect the new name.
  - `a missing or blank name falls back to the email, then to Someone` (Review Focus 4): name `''` with an email; then no `users` document at all.
  - `one person whose document can't be read doesn't hide the rest`: an error on one user stream gives "Someone" for that person only.
  - `othersProvider is empty without a household`.
- [ ] **Step 2: Run to see them fail.** Run: `cd app && flutter test test/data/household_repository_test.dart`. Expected: FAIL, `watchOthers` isn't defined.
- [ ] **Step 3: Implement.** Listen to the household document, and to one `users/{uid}` document per other member, adding and cancelling those as `memberUids` changes. Order by uid.
- [ ] **Step 4: Run** `flutter analyze && flutter test`, and `flutter test --platform chrome` on its own. Expected: PASS.
- [ ] **Step 5: Commit** `feat: the app knows who else is in the household`, review, push, merge.
- [ ] **Step 6 (owner, after the deploy): add your partner.**
  1. They sign in at `https://lists-k7m2qp.web.app` and see "This account isn't set up for Lists".
  2. Firebase console → Authentication → Users: copy their User UID.
  3. Firestore → `members` → add a document with that UID as its ID, `name`, and `householdId` = `home` (lowercase, no spaces).
  4. Their screen opens by itself. Check `households/home`: `memberUids` lists both of you.

---

## PR 13a: Trash age

### Task 3: Nothing leaves Trash early, by the server's clock

A rule alone isn't enough: the app deletes a list's items before its page, so with a wrong clock the items would go and only the page would be refused. The app must take the time from the server too.

**Files:**
- Modify: `firestore.rules` (`/pages/{id}`), `rules-tests/pages.test.ts`, `rules-tests/shopping.test.ts`, `app/lib/data/user_repository.dart`, `app/lib/data/page_repository.dart`, `app/lib/data/membership.dart`
- Test: `app/test/trash_test.dart`, `app/test/data/repositories_test.dart`

**Interfaces:**
- Produces: `Future<DateTime> UserRepository.serverNow(String uid)`; `PageRepository.purgeExpired(String uid, {required DateTime now})` (`now` is no longer optional).

- [ ] **Step 1: Write the failing rules tests.** In `pages.test.ts`:
  - `a page is deleted for good only 30 days after it went to Trash`: alice's page with `deletedAt` 29 days ago is refused, 31 days ago succeeds.
  - `deletedAt is the server's time`: `deletedAt: <31 days ago>` is refused, `serverTimestamp()` succeeds, and `deleteField()` succeeds.
  - In the existing delete tests (`a page can be deleted only by its owner…`, and `a list and its children are not deleted in one batch…` in `shopping.test.ts`), seed `deletedAt` 31 days ago.
- [ ] **Step 2: Run them; expected FAIL.** Then implement: delete also requires `request.time >= resource.data.deletedAt + duration.value(30, 'd')`, and update requires `deletedAt` to be absent, unchanged or `request.time`. Expected: the whole suite PASSES.
- [ ] **Step 3: Write the failing app tests.**
  - `serverNow writes updatedAt and returns what the server stored`.
  - `the startup purge goes by the server's time, not the phone's` (Review Focus 1): the server time is 2026-02-10, a list was trashed on 2026-02-01, and the device clock says 2026-06-01. The list, its aisles and its items all stay.
- [ ] **Step 4: Implement.** `serverNow` updates `users/{uid}.updatedAt` with `serverTimestamp()`, awaits it, then reads the document with `Source.server`. In `postMembershipProvider`, the purge runs after `ensureUser` has finished: `serverNow`, then `purgeExpired`. Offline it simply waits; the next start tries again.
- [ ] **Step 5: Run** the rules suite, `flutter analyze`, `flutter test`. Expected: PASS.
- [ ] **Step 6: Commit** `fix: Trash is emptied by the server's clock`, review, push, merge.

---

## PR 14a: Sharing rules and data

### Task 4: Rules for sharing

**Files:**
- Modify: `firestore.rules`, `rules-tests/shopping.test.ts`, `rules-tests/pages.test.ts` (existing tests only where noted)
- Create: `rules-tests/sharing.test.ts`

**Interfaces:**
- Consumes: `householdOf(uid)`.
- Produces, for a page shared with bob by alice:

| Write | Who |
|---|---|
| Share: `{sharedWith: arrayUnion(bob), newFor: arrayUnion(bob)}` | alice, if bob has joined her household |
| Unshare: the same with `arrayRemove` | alice |
| Leave: exactly the unshare write for himself, nothing else in it | bob |
| Opened: `{newFor: arrayRemove(bob)}` | bob |
| `folderPos.<uid>` | each their own |
| Title, body, aisle orders, everything under a list | both |
| `deletedAt`, delete | alice |

- [ ] **Step 1: Write the failing tests** in `sharing.test.ts`. `beforeEach` seeds `households/home` with `['alice', 'bob']`, carol in `cabin`, dave with no household.
  - `sharing lets the other person read, find and edit; unsharing stops it`: before, bob's get is refused. After, his get, `where('sharedWith', 'array-contains', 'bob')`, title change and body save succeed. After unsharing, his get and a late title change are refused.
  - `the shared query is only for yourself`: bob querying `array-contains 'alice'` is refused.
  - `only people who joined my household can be shared with`: adding carol, dave or alice herself is refused; dave sharing his own page with bob is refused, while dave changing its title succeeds.
  - `newFor names only people the page is shared with`: refused is `newFor: arrayUnion('bob')` on an unshared page.
  - `only the owner shares, trashes or deletes`: bob adding carol, setting `deletedAt`, or deleting is refused.
  - `a person can leave, and can't come back by themselves`: bob leaves (opened, and still new). Refused: leaving with a title change in the same write, leaving `sharedWith` but not `newFor`, removing alice's access, and adding himself back. Alice can share again.
  - `leaving works while the page is in the owner's Trash`, and so does a body save queued before he saw it.
  - `each person files only their own copy`: both directions of writing the other's `folderPos` entry are refused, using a value that differs from the stored one. Bob's entry is still there after he leaves.
  - `the owner still edits and unshares after the other person left the household`.
  - `a page can be created already shared`: bob's note with `sharedWith` and `newFor` `['alice']` succeeds; with carol, with bob himself, or with a `folderPos` entry for alice it's refused.
  - `a list created shared, with 199 items, lands in one batch`, and bob can list, add, edit and delete its aisles, items and remembered items.
  - `undoing a delete keeps who added the item`: bob recreates an item with `addedBy: 'alice'`. `addedBy: 'carol'` is refused, and so is `'bob'` on a list he isn't on.
  - `each person undoes only their own checks`.

  In `pages.test.ts`, `a note starts private…` and `a shopping list starts private…` keep passing: with no household seeded there, sharing is refused.
- [ ] **Step 2: Run to see them fail.** The Task 1 command with `sharing.test.ts`. Expected: FAIL.
- [ ] **Step 3: Implement.**

```
// Top level. Everyone in [uids] has joined my household.
function inMyHousehold(uids) {
  return get(/databases/$(database)/documents/households/$(householdOf(request.auth.uid)))
    .data.memberUids.hasAll(uids);
}
// In /pages/{id}:
function isOn(page) {
  return page.ownerUid == request.auth.uid || request.auth.uid in page.sharedWith;
}
function sharingShape() {
  let d = request.resource.data;
  return !(d.ownerUid in d.sharedWith)
    && d.sharedWith.size() == d.sharedWith.toSet().size()
    && d.sharedWith.hasAll(d.newFor);
}
// The household is asked only about people being added, so a page stays editable
// after someone leaves the household.
function ownerChanges() {
  let d = request.resource.data;
  return isOwner()
    && sharingShape()
    && (resource.data.sharedWith.hasAll(d.sharedWith) || inMyHousehold(d.sharedWith));
}
function withoutMe(uids) { return uids.removeAll([request.auth.uid]); }
function otherChanges() {
  let d = request.resource.data;
  let old = resource.data;
  return request.auth.uid in old.sharedWith
    && !d.diff(old).affectedKeys().hasAny(['deletedAt'])
    && ((d.sharedWith == old.sharedWith
        && (d.newFor == old.newFor || d.newFor == withoutMe(old.newFor)))
      || (changesOnly(['sharedWith', 'newFor'])
        && d.sharedWith == withoutMe(old.sharedWith)
        && d.newFor == withoutMe(old.newFor)));
}
```

  - `get, list`: `isMember() && isOn(resource.data)`.
  - `create`: `sharingShape()`, `sharedWith == []` or `inMyHousehold(sharedWith)`, and `folderPos.keys().hasOnly([request.auth.uid])`, in place of the two empty-list checks.
  - `update`: `(ownerChanges() || otherChanges())` in place of `isOwner()`, and the `folderPos` diff's `affectedKeys().hasOnly([request.auth.uid])`. Task 3's `deletedAt` check stays.
  - `isMyList(page)`: `page.kind == 'shopping' && isOn(page)`.
  - Entry create: `addedBy` is the page's `ownerUid` or in its `sharedWith`, read with `getAfter()`.
  - Remove both `TODO(stage 5)` comments and update the opening comment.
- [ ] **Step 4: Run the whole rules suite, then the importer's tests.**

  Run: `cd importer && ../rules-tests/node_modules/.bin/firebase emulators:exec --only firestore --project demo-lists "uv run pytest"` after the rules suite (they use the same emulator port).
  Expected: PASS for both.
- [ ] **Step 5: Commit.** `feat: rules for sharing a page`

### Task 5: Sharing in the repositories

**Files:**
- Modify: `app/lib/data/page_repository.dart`, `app/lib/data/shopping_repository.dart`, `app/lib/data/models.dart`, `app/lib/shopping/entry_sheet.dart`
- Test: `app/test/data/repositories_test.dart`, `app/test/data/shopping_repository_test.dart`, `app/test/data/models_test.dart`

**Interfaces:**
- Produces:

```dart
// PageRepository
Future<void> sharePage(String id, String uid);
Future<void> unsharePage(String id, String uid);  // the owner, for someone else
void leavePage(String id, String uid);            // for yourself; tracked, not awaited
Future<void> markOpened(String id, String uid);
createNote / createNoteWithAck(..., {List<String> sharedWith = const []})  // also fills newFor
// ShoppingRepository
createList(..., {List<String> sharedWith = const []})                      // also fills newFor
void restoreEntry(String listId, ShoppingEntry entry, {required String addedBy});
// Page
bool isOwnedBy(String uid);
bool isNewFor(String uid);
bool showsFor(String uid, DateTime now);  // where it may be listed, below
List<String> othersOn(String uid);        // the owner and sharedWith, minus uid
```

`showsFor`: true when not in Trash; in Trash, true only for someone who isn't the owner, until `trashExpired(now)`.

- [ ] **Step 1: Write the failing tests.**
  - `watchMyPages gives my pages and those shared with me, each once`, and nothing until both queries have answered.
  - `a page unshared from me drops out; one shared with me appears`.
  - `a refused shared query counts as no shared pages` (the app deployed before the rules): my own pages still arrive.
  - `share, unshare, leave and open write only sharedWith and newFor`: `updatedAt` and the other person's `folderPos` are unchanged.
  - `the sync mark is on while a write to a shared page is pending`, and `while leaving is unconfirmed`, though the page is already gone from the list.
  - `purgeExpired never touches a page shared with me`.
  - `createNote and createList with sharedWith put the same people in newFor`.
  - `restoreEntry writes the addedBy it's given`; in the entry sheet, that is the item's own if that person is still on the page, else mine (Review Focus 5).
  - `showsFor`: live; in Trash for the owner; in Trash for the other person at 29 and at 31 days.
- [ ] **Step 2: Run to see them fail.** Run: `cd app && flutter test test/data`. Expected: FAIL.
- [ ] **Step 3: Implement.** In `watchMyPages`, a `permission-denied` on the shared query is logged and counts as an empty list; other errors pass on. `watchPendingWrites` gains the shared query, with the same exception. In the entry sheet, read the page at the time of Undo, from the latest `allMyPagesProvider` value.
- [ ] **Step 4: Use `showsFor`** in `pagesIn` and `searchPages` in place of `!inTrash` (both take `uid` and `now`). `TrashScreen` lists only pages `isOwnedBy` me. Tests: a shared page in its owner's Trash stays in its folder on my home and in search, and isn't in my Trash.
- [ ] **Step 5: Run** `flutter test`. Expected: PASS.
- [ ] **Step 6: Commit.** `feat: pages shared with me are among mine`

### Task 6: Conflicted copies of shared notes

**Files:**
- Modify: `app/lib/notes/note_saver.dart`, `app/lib/data/page_repository.dart`
- Test: `app/test/notes/note_saver_test.dart`, `app/test/notes/helpers.dart` (`ScriptedPages` takes `sharedWith`)

**Interfaces:**
- Consumes: `Page.othersOn`, `createNoteWithAck(sharedWith:)`.
- Produces: `NoteSaver.save` completes quietly when the page is gone or no longer shared with me; its text becomes a rescue note.

- [ ] **Step 1: Write the failing tests.**
  - `a conflicted copy is shared with everyone else on the original`: made by the other person, its `ownerUid` is theirs and its `sharedWith` and `newFor` are the original's owner. Made by the owner, they are the original's `sharedWith`. The same for `copyText` and for copies made by `reconcile`.
  - `a copy of a private note stays private`.
  - `a copy the rules won't share is made private` (Review Focus 3): the shared write fails with `permission-denied`; a note under the same ID, with empty `sharedWith` and `newFor`, holds the text, and the draft goes only once that one lands.
  - `a save refused because I'm no longer on the page becomes one private note` (Review Focus 2): the save is refused and the server fetch is `permission-denied`; one "Untitled (conflicted copy)" in Unfiled, not shared with the old owner.
  - `a save refused while the fetch can't reach the server keeps the draft and retries`.
- [ ] **Step 2: Run to see them fail.** Run: `cd app && flutter test test/notes/note_saver_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - `createNoteWithAck` with a non-empty `sharedWith` retries a `permission-denied` once, without sharing, under the same ID; `written` follows the retry.
  - On `NoteConflict`, fetch the page from the server before settling: gone or refused → the `rescue` path `reconcile` already has; found → the copy, shared like the fetched page.
- [ ] **Step 4: Run** `flutter analyze && flutter test`, then the Chrome suite on its own. Expected: PASS.
- [ ] **Step 5: Commit** `feat: conflicted copies are shared like the original`, review, push, merge.

---

## PR 14b: Sharing screens

### Task 7: Share, Stop sharing and Leave

**Files:**
- Create: `app/lib/sharing/share_menu.dart`
- Modify: `app/lib/notes/note_screen.dart`, `app/lib/shopping/shopping_list_screen.dart`
- Test: `app/test/sharing/share_menu_test.dart`

**Interfaces:**
- Consumes: `othersProvider`, `nameOf`, `sharePage`, `unsharePage`, `leavePage`.
- Produces: `List<PopupMenuEntry<void>> sharingItems(BuildContext context, WidgetRef ref, Page page, {VoidCallback? beforeLeaving})`, used by both screens' menus.

- [ ] **Step 1: Write the failing tests,** each on a note and on a list, with Sam as the other person.
  - Mine, private: the menu has "Share with Sam". Tapping it writes the share and shows "Shared with Sam".
  - Mine, shared: "Stop sharing with Sam". Tapping it unshares and shows "No longer shared with Sam", whose Undo shares it again.
  - Theirs: "Leave" and "Move to folder", but no Share, Delete or Convert. Rename and editing stay.
  - Leave asks first. Title: `Leave "Grocery"?` Text: `It goes from your pages. Only Sam can share it with you again.` Buttons: Cancel, Leave. Cancel writes nothing. Leave writes, goes back home and shows `You left "Grocery"`.
  - Leaving a note with typing not yet saved sends that save first.
  - Alone in the household: no Share item. Name not loaded: "Share with Someone" (Review Focus 4).
- [ ] **Step 2: Run to see them fail.** Run: `cd app && flutter test test/sharing`. Expected: FAIL.
- [ ] **Step 3: Implement.** Use `showListBar` for the bars. The note screen passes `beforeLeaving` to finish the checklist and run `_saveNow()`.
- [ ] **Step 4: Convert keeps the sharing.** `_convert` passes `page.sharedWith`, limited to people in `othersProvider`, to `createList`; Undo unshares the new list before trashing it, so it doesn't stay behind on the other phone. Tests in `convert_test.dart`: the new list is shared with Sam and new for them; after Undo it's shared with no one.
- [ ] **Step 5: Run** `flutter test`. Expected: PASS.
- [ ] **Step 6: Commit.** `feat: share a page, stop sharing it, or leave it`

### Task 8: The "New" badge, the shared mark, and who added an item

**Files:**
- Modify: `app/lib/home/page_card.dart`, `app/lib/home/home_sections.dart`, `app/lib/notes/note_screen.dart`, `app/lib/shopping/shopping_list_screen.dart`, `app/lib/shopping/entry_sheet.dart`
- Test: `app/test/home/page_card_test.dart`, `app/test/folders/home_test.dart`, `app/test/shopping/entry_sheet_test.dart`

**Interfaces:**
- Produces: `PageCard(..., {bool isNew = false})`; the card works out the shared mark from `page.sharedWith`.

- [ ] **Step 1: Write the failing tests.**
  - A page new for me shows "New" on its card in Unfiled; opening it (note or list) writes `markOpened` once, and the badge goes. The owner sees no badge.
  - A page with anyone in `sharedWith` shows a small people icon with the semantic label "Shared", for both people. An untitled one does too.
  - In a shared list's item sheet, under the stores: "Added by Sam, 27 Dec", or "Added by you, 27 Dec". Not shown on a private list, and without the date while `createdAt` is pending.
- [ ] **Step 2: Run to see them fail,** then implement. The badge and icon sit at the card's top right, over the title row, in the theme's primary colour and its muted colour.
- [ ] **Step 3: Render for the owner.** Home with a new, a shared and a private card; the item sheet; the Leave dialog; phone and wide, light and dark, into `tmp/sharing-*.png`. Wide shots use `TargetPlatformVariant.only(macOS)`.
- [ ] **Step 4: Run** `flutter test`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat: new and shared marks on cards, and who added an item`

### Task 9: A page unshared while it's open

**Files:**
- Modify: `app/lib/notes/note_screen.dart`, `app/lib/shopping/shopping_list_screen.dart`, `app/lib/shopping/aisles_screen.dart`
- Test: `app/test/sharing/unshared_test.dart`

- [ ] **Step 1: Write the failing tests** (Review Focus 2).
  - Sam's note is open here and Sam unshares it: the screen closes to home and shows `"Plans" is no longer shared with you`.
  - The same with unsaved typing, the save being refused: exactly one private note holds the text, however many saves were on their way.
  - Sam's list is open, with its item sheet or its Aisles screen on top: all of them close, with the same message.
  - My own page going missing behaves as it does today.
  - Leaving a page myself shows only the "You left" bar.
- [ ] **Step 2: Run to see them fail,** then implement: once a page that isn't mine was shown and then drops out of `allMyPagesProvider`, stop the save timers, save once, and go home.
- [ ] **Step 3: Run** `flutter analyze && flutter test`, then the Chrome suite on its own. Expected: PASS.
- [ ] **Step 4: Commit** `feat: a page that is no longer shared closes`, review, push, merge.
- [ ] **Step 5 (owner, after the deploy):** share one note with your partner on the web, have them open, file and leave it, and share it again. It should return to the folder they chose, marked New.

---

## PR 14c: Shared pages in Trash

### Task 10: Read-only while in the owner's Trash

**Files:**
- Create: `app/lib/sharing/trash_banner.dart`
- Modify: `app/lib/notes/note_screen.dart`, `app/lib/notes/checklist_run_view.dart`, `app/lib/shopping/shopping_list_screen.dart`, `app/lib/home/page_card.dart`
- Test: `app/test/sharing/trash_banner_test.dart`

**Interfaces:**
- Produces: `TrashBanner({required Page page, required String ownerName})`; `ChecklistRunView(..., {bool readOnly = false})`.

- [ ] **Step 1: Write the failing tests,** for a page Sam owns and has trashed.
  - The banner reads "In Sam's Trash, deleted on 27 Dec", or "In Sam's Trash" while the date is pending.
  - Note: no Edit button, a read-only title, no ticking, adding or dragging; tapping the text does nothing. Links still open and long notes still scroll.
  - List: no add box, no checking off, and tapping an item does nothing. The store filter still works.
  - Both menus have only "Move to folder" and "Leave".
  - Trashed while I'm typing: what I typed is saved first, then the page turns read-only. Restored: it's editable again without reopening.
  - Its card on home shows "In Trash".
- [ ] **Step 2: Run to see them fail,** implement, and run `flutter test`. Expected: PASS.
- [ ] **Step 3: Render** a trashed note and list, phone, light and dark, into `tmp/shared-trash-*.png`.
- [ ] **Step 4: Commit.** `feat: a shared page in its owner's Trash is read-only`

### Task 11: Safer links and signing out

Another person can now write into your notes, and signing out with unsynced changes could strand them.

**Files:**
- Modify: `app/lib/notes/note_screen.dart` (`onTapLink`), `app/lib/home_screen.dart` (Sign out)
- Test: `app/test/notes/note_screen_test.dart`, `app/test/home_screen_test.dart`

- [ ] **Step 1: Write the failing tests.**
  - A tapped link opens for `http`, `https` and `mailto`, in any letter case. `tel:`, `intent:`, `javascript:`, `file:` and a link with no scheme don't. A failed launch doesn't throw.
  - Sign out while `notSyncedProvider` is true asks first. Title: `Sign out?` Text: `Some changes haven't synced yet. They stay on this device and sync when you sign in here again.` Buttons: Cancel, Sign out. With everything synced it signs out at once.
- [ ] **Step 2: Check that text is true** before keeping it: with the emulator offline, change a note and a list item, sign out, sign in, go online, and see both land. If either doesn't, the text becomes `Some changes haven't synced yet and may be lost.`
- [ ] **Step 3: Implement,** run `flutter analyze && flutter test`, then the Chrome suite on its own. Expected: PASS.
- [ ] **Step 4: Commit** `fix: links and sign-out are safe with shared pages`, review, push, merge.

---

## PR 15: Two phones

### Task 12: The two-phone check

- [ ] **Step 1 (owner): your partner gets the app.** Add their Google account's address to the testers: `firebase appdistribution:testers:add EMAIL --group-alias phone --project PROJECT` (see `infra/README.md`). They accept the invitation, install from App Tester and sign in. They're already a member.
- [ ] **Step 2 (both of you): run this list** and write down anything odd.

| # | Do | Expect |
|---|---|---|
| 1 | Share the real Grocery list | It appears on their phone, marked New |
| 2 | Both add items | Each shows on the other phone within seconds; the sheet says who added it |
| 3 | Phone B in airplane mode: check off 3, add 2, edit a note on an item. Phone A meanwhile: add 2, check off 1 of the same 3 | After B reconnects, both show the same list and nothing is missing |
| 4 | Both edit one shared note, B in airplane mode | After B reconnects: one text in the note, the other in a "(conflicted copy)" both can see |
| 5 | A trashes a shared note, then restores it | B sees the banner, then can edit again |
| 6 | B leaves a page; A shares it again | It returns to B's folder, marked New |
| 7 | Stores: B adds one | A sees it in the filter: both are in `home` |

- [ ] **Step 3: Fix what it finds,** each with a failing test first, in `fix/two-phone-check`.
- [ ] **Step 4:** Update the roadmap and the data model page: Stage 5 is built. **Milestone: you both switch over from AnyList and Keep.**

## Left out on purpose

- Telling the owner that someone left. The shared mark goes from the card.
- Notifications, and marking a page as changed since you last opened it.
- The deferred minors from Stages 2 and 4 that sharing doesn't touch.

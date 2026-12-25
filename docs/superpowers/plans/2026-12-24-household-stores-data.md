# Household and Stores Data (Stage 4, PR 12a) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The data layer for stores: the household you join on sign-in, its stores, store tags on items, and an aisle order per store. No screens; PR 12 builds those.

**Architecture:**
- Your `members` document's `householdId` decides which household and stores you can use. `memberUids` only records who has joined.
- A new `HouseholdRepository` handles the join and the stores. `ShoppingRepository` gains store tags and per-store aisle orders.
- Tags change with `arrayUnion` and `arrayRemove`, so two people's changes to one item merge.

**Tech Stack:** Firestore rules, vitest with the Firestore emulator, Dart/Flutter, Riverpod, `fake_cloud_firestore`. No new dependencies.

**Spec:** [Stage 4 design](../specs/2026-12-23-stage-4-shopping-design.md) ("Stores and the filter", "Store data", the PR table) and [data model](../../data-model.md) (Household, Shopping lists).

## Global Constraints

- Every rule that allows anything requires `isMember()`. Pages and their subcollections stay owner-only until Stage 5.
- Writes to an existing document are `update()` naming only the changed fields. The exceptions are remembered items and the household join, both `set(merge)`.
- An entry's write and its remembered item's write are separate, never one batch.
- Stores have `createdAt` and `updatedAt`, set with `FieldValue.serverTimestamp()`. A household has `updatedAt` only.
- `storeIds` and `storeAisleOrders` are optional everywhere: lists and items made before this PR don't have them. Absent or empty `storeIds` = any store.
- **Never send an empty `storeIds` when creating an entry; leave the field out.** The rules and the app deploy in separate workflows, so a new app can briefly meet the old rules, which refuse the field and would lose the item.
- The app never removes the ID of a store it doesn't know from an item. Only a person untagging does.
- `searchUrl` on stores is round 2 and refused until then.
- `itemKey` is frozen: no changes to it or its test rows.
- Left for PR 12: screens, the filter, choosing which tags a re-added item gets, adding/renaming/deleting/reordering aisles, and the two fixes listed for it from PR #25's review.

The rules below were tried on the emulator on 2026-12-24 with a draft of these tests, and behaved as described.

## Review Focus

1. **Items already on your lists, with no `storeIds`:** editing, checking off, undoing and tagging all still work. (Task 1)
2. **You and your partner tag the same item with different stores, both offline:** both tags stay, on the item and in what's remembered. (Tasks 1 and 3)
3. **`householdId` is added in the console while the app is open:** the app joins without a restart. (Task 4)
4. **`householdId` is missing, blank, not text, or contains `/`:** lists work as before and there are no stores; nothing crashes. (Task 4)
5. **A store is deleted, then brought back with Undo:** it has the same ID, so every tag and aisle order for it works again. (Task 4)

---

### Task 1: Rules for store tags and per-store aisle orders

**Files:**
- Modify: `firestore.rules` (the `/pages/{id}` block), `rules-tests/pages.test.ts`, `rules-tests/shopping.test.ts`
- Commit with it: this plan and the edits already made to `docs/data-model.md`, `docs/data-model.html`, both designs and the roadmap

**Interfaces:**
- Produces: optional `storeAisleOrders` (map) on shopping pages; optional `storeIds` (list) on `rememberedItems` and `shoppingEntries`. Both are still refused elsewhere.

- [ ] **Step 1: Write the failing tests.**

  In `pages.test.ts`:
  - `a store's aisle order is set by its own path, and leaves the others`: on a seeded shopping page without the field, `updateDoc(ref, {'storeAisleOrders.s1': ['a1'], updatedAt})` succeeds, then the same for `s2`. The page reads back `{s1: ['a1'], s2: ['a1']}`.
  - `storeAisleOrders is a map, on shopping lists only`: refused are `storeAisleOrders: ['a1']` on a list, and `storeAisleOrders: {}` on a note.

  In `shopping.test.ts`:
  - Rename the `unknown fields, storeIds included, …` test to `unknown fields, and a name that isn't text, are refused`, and drop its `storeIds` line.
  - `an aisle has no storeIds`: refused.
  - `storeIds is a list, on entries and remembered items`: `storeIds: ['s1']` and `[]` succeed, `'s1'` fails.
  - `an entry made before stores can still be edited, checked, undone and tagged` (Review Focus 1): seed `entry()`, which has no `storeIds`. A note update, `check('alice')`, `undo`, then `{storeIds: arrayUnion('s1'), updatedAt}` each succeed.
  - `two phones tagging the same thing both keep their tag` (Review Focus 2): on one entry with `updateDoc`, and on one remembered item that doesn't exist yet with `setDoc(…, {merge: true})`, write `arrayUnion('s1')` and then `arrayUnion('s2')`. Both read back `['s1', 's2']`. Then `arrayRemove('s1')` leaves `['s2']`.
- [ ] **Step 2: Run to see them fail.**

  Run: `cd rules-tests && npx firebase emulators:exec --only firestore --project demo-lists "npx vitest run pages.test.ts shopping.test.ts"`
  Expected: the new `assertSucceeds` calls FAIL with PERMISSION_DENIED.
- [ ] **Step 3: Implement.**
  - `hasKeys(kindKeys, optional)` also allows `optional` keys: `[]` for notes, `['storeAisleOrders']` for shopping lists. `kindShape()` checks it's a map when present.
  - Add `storeIdsShape()` beside `canWriteList()`: `!('storeIds' in d) || d.storeIds is list`. `rememberedShape()` and `entryShape()` allow the key and call it.
- [ ] **Step 4: Run the whole rules suite, then the importer's tests,** which write through the page rules.

  Run: `cd rules-tests && npx firebase emulators:exec --only firestore --project demo-lists "npm test"`, then `cd importer && ../rules-tests/node_modules/.bin/firebase emulators:exec --only firestore --project demo-lists "uv run pytest"`
  Expected: PASS for both.
- [ ] **Step 5: Commit.** `git add firestore.rules rules-tests docs && git commit -m "feat: rules for store tags and per-store aisle orders"`

### Task 2: Rules for the household and its stores

**Files:**
- Modify: `firestore.rules` (a new `/households/{hid}` block after `/folders/{id}`)
- Create: `rules-tests/households.test.ts`

**Interfaces:**
- Produces:

| Document | Fields, all required | Who |
|---|---|---|
| `households/{hid}` | `memberUids` (list), `updatedAt` | `get`, and joining, by anyone whose `members` document has `householdId == hid`. No list, no delete |
| `households/{hid}/stores/{id}` | `name` (string), `position` (number), `createdAt`, `updatedAt` | the same people: get, list, create, update, delete. `createdAt` never changes |

- [ ] **Step 1: Write the failing tests.** `addMember` puts alice and bob in `home`. Seed carol with `householdId: 'cabin'` and dave with none; `stranger` has no `members` document. The join, exactly as the app sends it:

```ts
const join = (uid: string, hid = 'home') =>
  setDoc(doc(db(uid), `households/${hid}`), { memberUids: arrayUnion(uid), updatedAt: serverTimestamp() }, { merge: true });
```

  - `the first to sign in creates the household, the other joins, and both may repeat it`: alice, alice, bob, bob, alice all succeed. `memberUids` is `['alice', 'bob']`.
  - `only someone whose members document names the household may join or read it`: carol, dave and stranger are each refused the join and the get.
  - `no one removes a member, adds someone else, or lists one twice`: with both joined, alice is refused `arrayRemove('bob')`, `arrayRemove('alice')`, `arrayUnion('carol')` and `['alice', 'bob', 'bob']`.
  - `a household starts with its creator only, and has no other fields`: creating with `['alice', 'bob']`, with `['bob']`, with `name: 'Home'` added, or without `updatedAt` is refused.
  - `a household can't be listed or deleted`.
  - `both people read and write the stores; others can't`: alice creates; bob gets, lists, renames, moves and deletes. The other three are refused each of these.
  - `stores work before the join has landed`: with no `households/home` document, alice creates and lists.
  - `a store has exactly its fields, and createdAt never changes`: refused are a missing `position`, `name: 7`, `position: '1'`, `searchUrl: 'x'`, and updating `createdAt`.
  - `a deleted store can be made again under its ID`: create, delete, then create with `createdAt: new Date(0)` succeeds.
- [ ] **Step 2: Run to see them fail.** The Task 1 Step 2 command with `households.test.ts`. Expected: every `assertSucceeds` FAILS.
- [ ] **Step 3: Implement.** Access never reads `memberUids`:

```
function isMyHousehold() {
  return isMember()
    && get(/databases/$(database)/documents/members/$(request.auth.uid)).data.get('householdId', '') == hid;
}
// The join, repeated on every sign-in: adds me if I'm missing, and changes nobody else.
function addsOnlyMe() {
  let uids = request.resource.data.memberUids;
  return uids.toSet() == resource.data.memberUids.toSet().union([request.auth.uid].toSet())
    && uids.size() == uids.toSet().size();
}
```

  Creating requires `memberUids == [request.auth.uid]`. Update the file's opening comment to mention the household.
- [ ] **Step 4: Run the whole rules suite.** Expected: PASS.
- [ ] **Step 5: Commit.** `feat: rules for the household and its stores`

### Task 3: Store tags and aisle orders in the app

**Files:**
- Modify: `app/lib/data/models.dart`, `app/lib/data/shopping_models.dart`, `app/lib/data/shopping_repository.dart`
- Test: `app/test/data/models_test.dart`, `app/test/data/shopping_repository_test.dart`

**Interfaces:**
- Produces:

```dart
// models.dart: make _strings public as `readStrings`, for shopping_models.dart. Page gains:
final Map<String, List<String>> storeAisleOrders;   // default const {}
List<String> aisleOrderFor(String? storeId);        // the store's own, else defaultAisleOrder; null = All

// shopping_models.dart: RememberedItem and ShoppingEntry each gain
final List<String> storeIds;                        // default const []; unknown stores' IDs are kept
// ShoppingEntry.edited gains `List<String>? storeIds` (null = unchanged).

// ShoppingRepository
String addEntry(…existing…, {List<String> storeIds = const [], String? filterStoreId});
void changeEntryStores(String listId, ShoppingEntry entry,
    {List<String> add = const [], List<String> remove = const [], bool remember = true});
void rememberItem(String listId, String name,
    {String? aisleId, List<String> addStoreIds = const [], List<String> removeStoreIds = const []});
void setStoreAisleOrder(String listId, String storeId, List<String> aisleIds);
```

  - `addEntry`: `storeIds` are the tags being restored. `filterStoreId` is the store the list is filtered to; it joins the entry's tags and is remembered. `storeIds` alone are not written to the remembered item, as they came from there.
  - One write can't add to and remove from the same array, so a change with both is two writes, add first.

- [ ] **Step 1: Write the failing tests.**

  Models:
  - `a store without its own aisle order follows the list's`: with `defaultAisleOrder: ['a', 'b']` and `storeAisleOrders: {'s1': ['b', 'a']}`, `aisleOrderFor` gives `['b', 'a']` for `s1`, and `['a', 'b']` for `s2` and for null. With a changed default, `s2` gives the new one.
  - `a missing or mistyped storeAisleOrders reads as empty`: absent, `'x'`, and `{'s1': 'x'}` all give `{}`.

  Repository:
  - `addEntry with no stores leaves storeIds out of the entry and the remembered item`. The existing exact-keys test must also still pass unchanged.
  - `addEntry while filtered tags the entry and remembers the store`: `storeIds: ['s1'], filterStoreId: 's2'` gives the entry `['s1', 's2']`. A remembered item that had `['s1']` now has `['s1', 's2']`.
  - `addEntry while filtered tags an item that was set to any store`: the remembered item has `storeIds: []`; afterwards it and the entry have `['s2']`.
  - `a filter store already among the tags isn't doubled`.
  - `restored tags alone aren't remembered again`: `storeIds: ['s1']` with no filter store, on a new name, leaves the remembered item without `storeIds`.
  - `changeEntryStores adds and removes on the entry and the remembered item`: from `['s1', 'gone']`, `add: ['s2'], remove: ['s1']` gives `['gone', 's2']` on both. The remembered `aisleId` is untouched.
  - `changeEntryStores with remember: false leaves the remembered item alone`; `with nothing to change it writes nothing`.
  - `another phone's tag survives` (Review Focus 2): read the entry, add `s1` to it directly in the database, then call `changeEntryStores` with the copy read earlier and `add: ['s2']`. The result is `['s1', 's2']`.
  - `restoreEntry gives the tags back`: extend the existing test with `storeIds: ['s1']`, and check an untagged entry comes back without the field.
  - `setStoreAisleOrder changes that store's order only`: with `s1` set, setting `s2` leaves `s1` and `defaultAisleOrder` alone, and sets `updatedAt`.
  - `storeIds of the wrong type reads as empty`: add `storeIds: 'x'` to the existing mistyped-fields test.
- [ ] **Step 2: Run to see them fail.** `cd app && flutter test test/data/models_test.dart test/data/shopping_repository_test.dart`. Expected: compile error.
- [ ] **Step 3: Implement.** `setStoreAisleOrder` updates `storeAisleOrders.<storeId>` and `updatedAt` on the page. Every write goes through `_pending.track`.
- [ ] **Step 4: Run.** `flutter test && flutter analyze`. Expected: PASS, no issues.
- [ ] **Step 5: Commit.** `feat: store tags and per-store aisle orders`

### Task 4: The household and its stores in the app

**Files:**
- Create: `app/lib/data/household_repository.dart`, `app/test/data/household_repository_test.dart`
- Modify: `app/lib/data/membership.dart`, `app/test/members_gate_test.dart`

**Interfaces:**
- Produces:

```dart
// membership.dart
Stream<String?> watchHouseholdId(FirebaseFirestore db, String uid);
final householdIdProvider;  // StreamProvider<String?>; null = no usable household, or signed out

// household_repository.dart
class Store { String id, name; double position; DateTime? createdAt; }  // Store.fromSnapshot
class HouseholdRepository {
  HouseholdRepository(FirebaseFirestore db, {PendingDeletes? pending});
  Future<void> join(String hid, String uid);
  Stream<List<Store>> watchStores(String hid);   // by position, ties by ID
  String createStore(String hid, String name, {required double position});
  void renameStore(String hid, String storeId, String name);
  void setStorePosition(String hid, String storeId, double position);
  void deleteStore(String hid, String storeId);
  void restoreStore(String hid, Store store);    // undo of deleteStore: same ID and createdAt
}
final householdRepositoryProvider;
final storesProvider;       // StreamProvider<List<Store>>; [] without a household
```

  - `watchHouseholdId` gives null for a value that is absent, not text, blank, `.`, `..`, or contains `/`. It uses `includeMetadataChanges` and says nothing while the document is missing from the offline cache only, as `watchMembership` treats that as unknown. Repeats are dropped.
  - Store writes return at once and go through `pending.track`. `join` isn't tracked: it repeats on every start, and isn't something you did.

- [ ] **Step 1: Write the failing tests.**

  Repository:
  - `join creates the household, repeats, and keeps the other member`: `join('home', 'u1')` twice, then `'u2'`. `memberUids` is `['u1', 'u2']`, and the keys are exactly `memberUids` and `updatedAt`.
  - `createStore writes exactly the rules' fields, trimmed`: keys are `name`, `position`, `createdAt`, `updatedAt`.
  - `a blank store name throws ArgumentError and writes nothing`, for create and rename.
  - `renameStore and setStorePosition change their field only`.
  - `stores come in position order, ties by ID`; `a store with missing or mistyped fields still reads` (name `''`, position `positionGap`).
  - `deleteStore then restoreStore gives back the same store` (Review Focus 5): same ID, name, position and `createdAt`.
  - `store writes don't wait, and count as pending`: as the existing `addEntry` test.
  - `an unusable householdId means no household` (Review Focus 4): absent, `''`, `'  '`, `7`, `'a/b'`, `'.'` and `'..'` each give null from `watchHouseholdId`; `'home'` gives `'home'`.

  App, in `members_gate_test.dart` with `pumpApp`:
  - `a member joins the household their members document names`: `households/home` has `memberUids: ['u1']`.
  - `a householdId added while the app is open is joined without a restart` (Review Focus 3): start with `{'name': 'Pat'}`; no household exists. Update `householdId` to `'home'` and settle; it's joined.
  - `without a usable householdId the app opens and joins nothing` (Review Focus 4): with `'a/b'`, home shows, and the `households` collection is empty.
- [ ] **Step 2: Run to see them fail.** `flutter test test/data/household_repository_test.dart test/members_gate_test.dart`. Expected: compile error.
- [ ] **Step 3: Implement.**
  - `join` is the one merged write from Task 2, with no read first.
  - In `postMembershipProvider`, add a second `ref.listen`, on `householdIdProvider` with `fireImmediately`. It joins when the ID is non-null and differs from the previous one, without waiting, and logs a failure as the other startup writes do. A usable ID implies a `members` document, so it needs no membership check.
- [ ] **Step 4: Run everything.** `flutter test && flutter test --platform chrome && flutter analyze`. Expected: PASS, no issues.
- [ ] **Step 5: Commit.** `feat: join the household on sign-in; stores repository`

---

## Before merging

- **Owner, in the Firebase console:** check that your `members` document has the string field `householdId`, e.g. `home`, and add it if not. In Stage 5 your partner's must be exactly the same, capitals included. Without it lists still work, but there are no stores.
- Run the local review loop, then push once and open the PR (data and rules only).

## After deploying

- Open the app. `households/<your householdId>` appears in the console with your UID in `memberUids`.
- Add an item to an existing list, check it off and undo it, on the phone and the web: nothing should look different.

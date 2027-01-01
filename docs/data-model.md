# Data model

The Firestore layout for Lists: 11 collections in 4 zones, 2 of them for recipes (round 2). Firestore is a document database: collections of documents, documents that can hold maps and arrays, and subcollections under a document. There are no joins, and access is decided one document at a time by the security rules.

This file is the durable, versionable record. The [data model page](https://claude.ai/artifact/UT1vZAzm5YkRacCpjvPTf3) is the working copy used while designing it, with the decisions (Q1 to Q26) and a change log; its source is `docs/data-model.html`. The walkthrough that settled it ran on 2026-12-18 and 2026-12-19.

The diagram is a [Mermaid](https://mermaid.js.org/) `erDiagram`, which GitHub renders. Mermaid can't group collections by zone, so the page has a hand-laid, colour-coded version.

_Last updated: 2027-01-01_

## Conventions

- **Members only.** Every rule that allows anything also requires a document at `members/{uid}`. Only the owner adds those, by hand in the Firebase console; no rule lets anyone write to `members/`. A signed-in stranger sees "This account isn't set up for Lists" and nothing else.
- **IDs are made on the device** (Firestore's random 20-character IDs), so something created offline keeps its identity when it syncs. The exception is `rememberedItems`, whose ID is the item's cleaned-up name (see below).
- **Every document has `createdAt` and `updatedAt`.** Keep's own times carry over on import. These fields are left out of the tables below.
- **A page's `updatedAt` marks a change to the page itself;** filing or reordering it in your own folders (`folderPos`) does not change it.
- **Only pages go to Trash.** Deleting a page sets `deletedAt` on the page alone, and restoring clears it, so both are one atomic write however many documents sit under the page. Only the page's owner can trash, restore or permanently delete it. Writes under a trashed page are still allowed, so the other person's offline edits survive a mistaken delete and come back on restore; the rules refuse writes under a page only once it no longer exists. Emptying needs no server: when the owner's app starts, it permanently deletes each of their pages that has been in Trash for 30 days or more, deleting the subcollections in batches (each a transaction that first checks the page is still in Trash, so restoring it on another device stops the rest), checking again that none are left, and deleting the page last, in a write of its own. From stage 5 the rules also refuse deleting a page less than 30 days after its `deletedAt`, by the server's clock. The app counts the 30 days by the server's clock too, which it reads by updating the person's `users` document, so a phone with a wrong clock can't delete a list's items early; and `deletedAt` itself can only be set to the server's time. Rules on a subcollection check its page with `getAfter()`, which sees the result of the whole batch, so creating a list with its starter aisles (or a recipe with its ingredients) in one batch works. Firestore caps the documents a request's rules may look up (members and page for each child write); every write to one list looks up the same two, which count once, so a batch never spans two lists, and the app keeps each to 200 writes at most (measured on the emulator on 2026-12-24: one list's batch passed at every size up to 500, one touching 10 lists was refused). If the app stops partway, the page is still in Trash and the next start finishes the job; a page past its 30 days is no longer offered for restoring, since some of it may be gone. For the other person, a shared page in Trash stays in their app, read-only, with a banner "In <owner>'s Trash, deleted on <date>" (decided 2026-12-19); the app stops editing it, while the rules still accept edits they queued offline before they saw it. Everything else (a shopping item, an aisle, a remembered item, a folder) is deleted for real, with an undo snackbar. Checked shopping items have no snackbar: they leave the list at once, Undo brings them back, and the app deletes them a day later (stage 4, below). *(Changed 2026-12-19 from a Firestore TTL policy after the PR #10 review: TTL doesn't cascade, and stamping and clearing hundreds of child documents isn't atomic.)*
- **Every page is created with `folderPos`, `newFor` and `sharedWith` present** (usually `{}`, `[]`, `[]`; a conflicted copy of a shared note, or a list converted from one, is made private and shared by a second write, though the rules also allow creating a page already shared), **and every note also with `body` (possibly empty), `saveId`, `baseSaveId` (equal to that `saveId`) and `lastSaveBy: {<your uid>: <that saveId>}`**, so the rules that compare old and new values of those fields always have something to compare.
- **Writes to an existing document change named fields only:** `update()` with dotted paths (`folderPos.<uid>`, `storeAisleOrders.<storeId>`, `title`, `checked`), never `set()` and never a whole map. This holds for pages, shopping entries, stores, aisles and folders alike. Firestore merges concurrent writes to different fields of a document only this way, so one person's change doesn't undo the other's. An `update()` on a document deleted meanwhile fails instead of bringing it back half-empty. Because one failed write refuses its whole batch, a write that might target a document removed or unshared meanwhile goes on its own, never in a batch with others: an entry's change and its remembered item's are separate writes, and deleting a folder is one write for the folder plus one per page placement (a placement that fails is harmless, since a missing folder counts as Unfiled). Batches are kept for documents created together (a list and its starter aisles) and for deletes. Remembered items and households are the exceptions, below.
- **Each shopping item is its own document**, so checking off milk in the store while your partner adds eggs at home never overwrite each other. Firestore merges at the document level.
- **A note is one Markdown text** in `body` on its page. Saves are guarded by `saveId` and `baseSaveId` (below), so two edits of the same note never silently overwrite each other.
- **Order is a `position` number with gaps** (fractional ordering): dragging one thing rewrites one document. The app respaces a group when the gaps run out and breaks ties by document ID. The exception is a list's aisle orders, which stay arrays of aisle IDs: they're short and rarely edited by two people at once.
- **Field names are camelCase.** A field holding another document's ID ends in `Id` (one) or `Ids` (several) and is named after the target: `aisleId → aisles`, `storeIds → stores`. Fields holding user IDs say what the user did: `ownerUid`, `addedBy`, `checkedBy`, `sharedWith`, `memberUids`, `newFor`.

## Diagram

Links to `users` (owner, added by, checked by, shared with) are left out to keep it readable.

```mermaid
erDiagram
    MEMBERS |o--o| HOUSEHOLDS : "names"
    HOUSEHOLDS ||--o{ STORES : holds
    PAGES ||--o{ AISLES : "shopping: has"
    PAGES ||--o{ REMEMBERED_ITEMS : "shopping: remembers"
    PAGES ||--o{ SHOPPING_ENTRIES : "shopping: lists"
    PAGES ||--o{ INGREDIENTS : "recipe: has"
    PAGES ||--o{ STEPS : "recipe: has"
    SHOPPING_ENTRIES }o--o| AISLES : "sits in"
    SHOPPING_ENTRIES }o--o{ STORES : "tagged with"
    SHOPPING_ENTRIES }o..o| REMEMBERED_ITEMS : "matches by name"
    REMEMBERED_ITEMS }o--o| AISLES : "remembers"
    REMEMBERED_ITEMS }o--o{ STORES : "remembers"
    PAGES }o--o{ FOLDERS : "placed in (per person)"

    MEMBERS {
        string name
        string householdId
    }
    USERS {
        string name
        string email
        map views
    }
    HOUSEHOLDS {
        array memberUids
    }
    STORES {
        string name
        number position
        string searchUrl
    }
    PAGES {
        string kind
        string title
        string ownerUid
        array sharedWith
        map folderPos
        timestamp deletedAt
        array newFor
        string body
        string saveId
        string baseSaveId
        map lastSaveBy
        array defaultAisleOrder
        map storeAisleOrders
        number servings
        string sourceUrl
        array tags
    }
    AISLES {
        string name
        string ruleAisle
    }
    REMEMBERED_ITEMS {
        string name
        string aisleId
        array storeIds
        timestamp lastUsed
    }
    SHOPPING_ENTRIES {
        array storeIds
        string name
        string aisleId
        string note
        bool checked
        timestamp checkedAt
        number position
        string addedBy
        string checkedBy
    }
    INGREDIENTS {
        string text
        number amount
        string unit
        string name
        number position
    }
    STEPS {
        string text
        number position
    }
    FOLDERS {
        string ownerUid
        string name
        number position
        string sortMode
    }
```

## Access

### `members/{uid}`

The allowlist. Without a document here, every other rule refuses. Written only by the owner in the Firebase console; readable only by the person it names.

| Field | Type | Notes |
|---|---|---|
| `name` | string | For recognising it in the console |
| `householdId` | string | → `households`. Which home this person belongs to, e.g. `home`. The app ignores one with spaces around it, as a typo would quietly make a second household. On sign-in the app joins it with one write, `set({memberUids: arrayUnion(uid), updatedAt: serverTimestamp}, merge)`, which creates the household if it doesn't exist; no read first, so an empty cache can't make it overwrite the list. Households are the one exception to the timestamp convention: no `createdAt`, and the rules allow only `memberUids` and `updatedAt` |

To add someone: they sign in once, then Firebase console → Authentication → Users, copy their User UID → Firestore → `members` → add a document with that UID as its ID and the two fields. Removing the document removes access.

### `users/{uid}`

Made on first sign-in. Readable by that person and the other member of their household (for names on shared things); writable only by that person.

| Field | Type | Notes |
|---|---|---|
| `name` | string | From the Google account |
| `email` | string | |
| `views` | map | Settings for places with no document of their own, the same on phone and web: `{recipes: {sort, groupByTag}, unfiled: {sort}}`. `recipes.sort` is `title`, `created` or `updated`; `unfiled.sort` takes the folder sort values |

## Household

### `households/{hid}`

One per home. There are no invites: a person may create the household, or add themselves to `memberUids`, only if their own `members` document names it. Readable by the people whose `members` document names it; `memberUids` is a record of who has joined. It doesn't grant access to the household *(changed 2026-12-24)*, but a page can be shared only with the people in it. A create may only be `memberUids: [request.auth.uid]` plus `updatedAt` (exactly what the join write sends), and an update may only add `request.auth.uid` (or leave the list unchanged, since the app repeats the join on every sign-in), never remove anyone; removing someone is done in the console, like `members`: take them out of `memberUids` as well as deleting their `members` document, or the rules would still let a page be shared with them (the app no longer offers them).

| Field | Type | Notes |
|---|---|---|
| `memberUids` | array of string | → `users`. The owner and partner. How the app finds the other person (their name is on `users`), and who a page may be shared with |

### `households/{hid}/stores/{storeId}`

A place you shop, shared by both people and used by every list, private ones included. Readable and writable by the people whose `members` document names the household.

| Field | Type | Notes |
|---|---|---|
| `name` | string | e.g. Safeway, Home Depot |
| `position` | number | Order in the store filter |
| `searchUrl` | string | Round 2. e.g. `https://www.homedepot.com/s/{item}` |

Deleting a store leaves its ID in tags the phone may not be allowed to edit (the other person's private lists). So the app ignores store IDs that no longer exist and leaves them stored: a phone that hasn't yet heard of a store the other person just added would mistake it for a deleted one and erase a good tag, and undoing the delete brings the tags back *(changed 2026-12-24)*. An item tagged only with a deleted store becomes any-store; that list's walking order for the store goes unused.

## Pages

A page is anything opened from the home screen: a note, a shopping list or (round 2) a recipe. Readable and writable by `ownerUid` and anyone in `sharedWith`. Only the owner shares and unshares; someone a page is shared with can leave it, removing only themselves *(changed 2026-12-29)*. `ownerUid` is set to the creator and, like `kind`, never changes.

### `pages/{pageId}`: every kind

| Field | Type | Notes |
|---|---|---|
| `kind` | string | `note`, `shopping` or `recipe` |
| `title` | string | |
| `ownerUid` | string | → `users` |
| `sharedWith` | array of string | → `users`. Empty = private. The owner may add only people in their household's `memberUids` (the rules check), at creation too. Anyone in it may remove themselves, in one `update()` that also takes them out of `newFor`, and change nothing else in it. They can't add themselves back, so the app asks before leaving instead of offering Undo |
| `folderPos` | map | `{uid: {folderId, position}}`: where the page sits for each person. `folderId: null` = Unfiled with a manual position, which is what a page in Unfiled that has one stores as `{folderId: null, position}`; no entry = Unfiled too, after the positioned pages (a page just shared with you). Each person may change only their own entry, so it stays when the page is unshared or left, and sharing again puts the page back where they had it (if that folder still exists). Notes and shopping lists only |
| `deletedAt` | timestamp | Set when the owner moves the page to Trash; absent otherwise (restore uses `FieldValue.delete()`, never `null`). Owner only. Never used in a query: a Firestore filter on a missing field matches nothing, so the app loads your pages and separates Trash on the device. "Your pages" is two queries merged on the device, `ownerUid == you` and `sharedWith array-contains you`, because the rules refuse any query that could return a page you can't read |
| `newFor` | array of string | → `users`. Shared with them and not opened yet, shown with a "new" badge in Unfiled (or the Recipes view). The owner adds the person when sharing, again too, and removes them when unsharing; each person may remove only themselves |

Anyone who can read a page can read all of it, so the other person can see your folder's ID on a shared page (never its name: folders are private).

### Notes: fields on the page when `kind` is `note`

No subcollections.

| Field | Type | Notes |
|---|---|---|
| `body` | string | Markdown: paragraphs, headings, bullets, numbered lists, tables, checkboxes (`- [ ]`, `- [x]`), and images by URL (`![](https://…)`, nothing stored). Capped at 900,000 bytes of UTF-8 (a document holds up to 1 MiB): the editor says so and stops saving past it |
| `saveId` | string | A fresh random ID written with every save of `body`. Required when a note is created (the rules check), so the first save has something to match |
| `baseSaveId` | string | The `saveId` of the version this save was edited from. Any write that changes `body`, `saveId` or `baseSaveId` must change all three as a save: a new `saveId`, `baseSaveId` equal to the stored `saveId`, and `lastSaveBy.<your uid>` set to the new `saveId`. Otherwise the rules refuse it. (The app also skips saves whose body hasn't changed.) |
| `lastSaveBy` | map | `{uid: saveId}`: each person's latest save that landed. The rules require every body save to set `lastSaveBy.<your uid>` to its `saveId`, so the app can tell later whether a save landed however many saves came after it |

Why IDs and not a counter: a phone that saves twice offline queues two writes, each worked out from its own cache. With a counter, if the other phone saved in between, the first queued write is refused but the second (stored + 1) would pass and overwrite. With IDs, the second names a save that never landed, so it's refused too. *(Changed 2026-12-19 from `rev` after the PR #10 review.)*

Only a `permission-denied` refusal counts as a conflict; any other failure (too big, a network error that outlasts retries) keeps the stored text and shows an error on the note. When a save is refused (the other person saved first, or both edited offline), the app saves its text as a new page "Title (conflicted copy)" beside the original, in the same folder and shared the same way. A refused write is rolled back in Firestore's local cache, and the app may have been closed by the time it's refused. So each page's unsaved text is also **stored on the device**, one per page and overwritten by each save, with the `saveId` of the save that carries it, until the save is confirmed. Autosaves queued offline form a chain (each based on the one before), so if the first is refused all the rest are too; they fold into **one** conflicted copy holding the newest text. At startup, the next time the phone is online and its queued writes have settled, the app checks each stored text against the server's copy: if `lastSaveBy.<your uid>` is the stored `saveId`, or the bodies match, the save landed and the stored text is dropped; otherwise it becomes the conflicted copy. If the page is gone (emptied from Trash) or can no longer be read (it was unshared from you), the stored text becomes a new private note in Unfiled.

**Where a save's `baseSaveId` comes from:** the `saveId` of the version the editor's text was loaded from, or of your own last save. It never follows the newest snapshot while you have unsaved typing, because then your autosave would name your partner's save and quietly replace their text. It changes only when the editor's text is replaced with the server's. After a refusal, once the copy is made, the editor switches to the server's text.

A conflicted copy is owned by whoever made it, so "shared the same way" means its `sharedWith` is the original's owner plus the original's `sharedWith`, minus yourself, and those people are also put in its `newFor`, so it shows in their Unfiled with a "new" badge. The copy is made private and shared by a second write queued right behind it, so if the rules refuse the sharing (someone on the original has left the household), the copy stays, private, even if the app was restarted in between. A list converted from a shared note works the same way.

### Shopping lists: fields on the page when `kind` is `shopping`

| Field | Type | Notes |
|---|---|---|
| `defaultAisleOrder` | array of string | → this list's `aisles`. The walking order for All, and for any store without its own. Aisles missing from an order show at the end; IDs of deleted aisles are ignored |
| `storeAisleOrders` | map | `{storeId: [aisleId, …]}`: a store's own walking order on this list. Absent on lists where no store has been rearranged. No entry for a store = it follows `defaultAisleOrder`, later changes included |

### `pages/{pageId}/aisles/{aisleId}`

Each list has its own aisles, so Hardware's Lumber never shows on Grocery. A new list starts with the aisle rules' grocery set, or with none. Access as its page.

| Field | Type | Notes |
|---|---|---|
| `name` | string | e.g. Produce, Lumber |
| `ruleAisle` | string | The starter aisle it was made from, e.g. `produce`, so the aisle rules still find it after a rename. Set only at creation, never changed. An aisle you add gets it only when it has a starter aisle's name and no other aisle on the list has that key *(changed 2026-12-26)* |

### `pages/{pageId}/rememberedItems/{key}`

Everything ever added to this list, kept after its entries are cleared. Used for suggestions and to remember your aisle and store choices. Access as its page.

The document ID is the **cleaned-up name**: Unicode-normalized to NFC (so composed and decomposed accents match), lowercase, apostrophes and punctuation at the end dropped, trimmed, spaces collapsed, and the last word trimmed so that singular and plural meet in one stem ("axe" and "axes" both give `ax`; the key is never shown), with a short exception list. "Pepper" and "peppers", "glass" and "glasses", and "mint" and "mints", are different things and stay apart. The result is escaped into a valid ID (`%` and `/` percent-encoded, an `i-` prefix so `.`, `..` and `__…__` can't occur, then cut to at most 400 bytes on a character boundary, after encoding). **The key function is frozen from PR 11 on:** both phones may run different builds, so changing the rules would give the same thing two keys. Better plural handling goes into how suggestions match, never into the key; a key change would need a migration. A name-based ID means the app can look an item up directly while you type, and two phones adding the same thing offline write to the same document instead of making duplicates.

| Field | Type | Notes |
|---|---|---|
| `name` | string | As last typed, e.g. Red onions |
| `aisleId` | string | → this list's `aisles`. Your choice, which beats the aisle rules; empty = you chose Other, absent = never chosen. Updated whenever you change an entry's aisle |
| `storeIds` | array of string | → `stores`. Updated whenever you change an entry's store tags, or add it while filtered to a store; put on the entry when it's added again. Absent or empty = any store |
| `lastUsed` | timestamp | Suggestions sort by this, newest first |

Notes are not remembered: a picked suggestion starts with an empty note.

Both phones can create the same remembered item offline (same key), and the second create reaches the server as an update. So remembered items are always written with `set(merge)` naming only the fields being changed (`name`, `lastUsed`, plus `aisleId` or `storeIds` when those changed), never `createdAt`; like households, they're exempt from the timestamp convention, and the rules accept the write whether it creates or updates, as long as it touches only those fields. Stage 4 tests two such writes landing in either order.

### `pages/{pageId}/shoppingEntries/{entryId}`

One thing to buy, shown under its aisle. Access as its page.

| Field | Type | Notes |
|---|---|---|
| `storeIds` | array of string | → `stores`. Absent or empty = any store, shown under every filter. Changed one tag at a time (`arrayUnion`, `arrayRemove`), here and on remembered items, so two people's tags both stay |
| `name` | string | Matches a remembered item on this list by its cleaned-up name |
| `aisleId` | string | → this list's `aisles`. Empty, or naming an aisle that no longer exists, = Other |
| `note` | string | Instead of a quantity, e.g. 2 lb, or a brand |
| `checked` | bool | A checked entry leaves the list at once (no Checked group, stage 4). Only Undo sets it back to false; re-adding an item always makes a new entry |
| `checkedAt` | timestamp | `serverTimestamp()` when checked; cleared by Undo. When a list opens, the app deletes entries whose confirmed `checkedAt` is more than a day before the device's clock (never one whose time is still pending) |
| `position` | number | Required, but unused since 2026-12-24: items show alphabetically within their aisle |
| `addedBy` | string | → `users`. Set once. Normally the creator; undoing a delete brings an item back with the `addedBy` it had, so the rules accept the owner or anyone in `sharedWith`. Shown in the item's sheet on a shared list, not on the list's rows |
| `checkedBy` | string | → `users`. Who checked it. If both people check it offline, the first to reach the server counts, and only that person's Undo works. Empty when unchecked: Undo clears `checked`, `checkedAt` and `checkedBy` in one `update()` |

### Recipes (round 2): fields on the page when `kind` is `recipe`

Recipes have their own Recipes view and are never in folders. The view filters by tags (a recipe must have every picked tag), sorts by title, created or updated, and can group under a heading per tag (a recipe appears under each of its tags; untagged ones under "No tag").

| Field | Type | Notes |
|---|---|---|
| `servings` | number | As written; ½×, 1× and 2× scale from this |
| `sourceUrl` | string | The page it was imported from |
| `tags` | array of string | e.g. `baby`, `breakfast`. Plain words, suggested from tags already used so case variants don't split |

### `pages/{pageId}/ingredients/{ingredientId}`

Access as its page. Imported sites give plain lines, so the original is kept and the parts the app can work out sit beside it. A line it can't split still shows as written; it just doesn't scale.

| Field | Type | Notes |
|---|---|---|
| `text` | string | As written, e.g. 2 large cloves garlic, minced |
| `amount` | number | e.g. 2. Empty if it couldn't be worked out |
| `unit` | string | e.g. clove, cup, g |
| `name` | string | e.g. garlic. What goes on the shopping list, with the scaled amount as its note |
| `position` | number | |

### `pages/{pageId}/steps/{stepId}`

Access as its page.

| Field | Type | Notes |
|---|---|---|
| `text` | string | One instruction |
| `position` | number | |

## Personal

### `folders/{folderId}`

Each person's own; never readable by the other. One level only, holding notes and shopping lists. Deleting a folder moves its pages to Unfiled (it sets the owner's `folderPos` entries' `folderId` to null). A `folderPos` entry that names a folder which no longer exists (an offline write from another device, a deletion cut off partway) also counts as Unfiled, the way deleted stores are ignored.

| Field | Type | Notes |
|---|---|---|
| `ownerUid` | string | → `users` |
| `name` | string | e.g. Woodworking |
| `position` | number | Order on the home screen |
| `sortMode` | string | `manual`, `title`, `updated` or `created`. Manual uses each page's `folderPos` position |

## Left for later

- **Web recipe import** (round 2): a browser can't fetch another site's page, so importing on the website needs a small server function, against the no-backend decision. The Android app can import by itself (share a recipe page from Chrome to Lists).
- **Uploaded photos**: would need Firebase Storage, its own rules and probably a billing plan change. Images by URL work now.

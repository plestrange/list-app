# Home cards and collapsible folders Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Home shows every folder as a collapsible section of two-column preview cards, replacing the separate folder screen.

**Architecture:** A pure `notePreview` turns a note's Markdown into card text. A `PageCard` widget shows it. A device-local `CollapsedSections` store (shared_preferences) remembers collapsed sections. `HomeSections`, a `CustomScrollView` of section headers and fixed-height `SliverGrid`s, replaces `FolderList` and `FolderScreen`, and takes over the folder screen's menu actions. Manual-sort reordering uses long-press drag onto a card and reuses `reorderPages`.

**Tech Stack:** Flutter, Riverpod, go_router, shared_preferences (`SharedPreferencesAsync`), fake_cloud_firestore.

**Spec:** [docs/superpowers/specs/2026-12-23-home-cards-design.md](../specs/2026-12-23-home-cards-design.md) · **Roadmap:** [2026-12-18-list-app-roadmap.md](2026-12-18-list-app-roadmap.md)

## Global Constraints

- Display only: no change to Firestore fields, rules or repositories' write shapes. Writes stay `setPlacement`, `setPosition`, `rename`, `setSortMode`, `deleteFolder`/`restoreFolder`, `createNote`, `setUnfiledSort`, exactly as today.
- Copy, verbatim: section count `pageCount(n)` ("1 page" / "N pages"); menu items `New note`, `Rename`, `Sort`, `Delete`, `Reorder folders`; tooltips `Section menu`, `Collapse`, `Expand`, `New note`; empty expanded section `Nothing here yet`; untitled-and-empty card `Untitled`; delete snackbar `Folder deleted` with `Undo` (as today).
- Two cards per row on every width; every card is `cardHeight = 148.0` tall.
- Collapsed state is per device in shared_preferences under `home.collapsed.<uid>` (a string list of folder IDs, `unfiled` for Unfiled). Not synced.
- Every feature passes `flutter test` and `flutter test --platform chrome`; `flutter analyze` is clean.
- Branch `feat/home-cards`, one PR. Never `flutter install` on the phone.

## Review Focus

1. **A very long line with no spaces (a pasted URL):** the card wraps and clips it, with no overflow stripes or errors. Tested in Task 1.
2. **A note with neither title nor text:** the card shows `Untitled`, muted, never blank. Tested in Task 1.
3. **A folder deleted on another device while collapsed here:** a stale ID in the collapsed list is harmless, and that folder's pages show expanded in Unfiled. Tested in Task 3.
4. **Dropping a card on itself, or letting go outside any card:** no write happens. Tested in Task 4.
5. **A page placed in no folder or a missing folder, and pending timestamps:** it appears in Unfiled and sorts as today, with no crash. Tested in Task 3 (the existing tests carried over).

---

### Task 1: Card preview text and the card

**Files:**
- Create: `app/lib/home/note_preview.dart`, `app/lib/home/page_card.dart`
- Test: `app/test/home/note_preview_test.dart`, `app/test/home/page_card_test.dart`

**Interfaces:**
- Produces: `String notePreview(String body)`; `const cardHeight = 148.0`; `class PageCard extends StatelessWidget { const PageCard({super.key, required this.page, required this.onTap}); final Page page; final VoidCallback onTap; }`.
- `notePreview`, line by line: `- [ ] x` / `* [ ] x` → `☐ x`; `- [x] x` / `- [X] x` → `☑ x`; a leading `#{1,6} `, `> `, or bullet `-`/`*`/`+` followed by a space is dropped (after leading whitespace, which is also dropped); numbered lines are kept as they are; runs of blank lines collapse to one; leading and trailing blank lines are trimmed.
- `PageCard`: a `Card` that is `cardHeight` tall and clips its content. A non-blank title shows in `titleSmall` bold with one line and an ellipsis, then the preview in `bodySmall`. A blank title shows the preview from the top. Blank title and empty preview show `Untitled` in `onSurfaceVariant`. Tap calls `onTap`.

- [ ] **Step 1: Write the failing tests:**
  - `note_preview_test.dart`: `test('checkboxes become ☐ and ☑')`: `'- [ ] milk\n- [x] eggs\n* [X] jam'` → `'☐ milk\n☑ eggs\n☑ jam'`; `test('heading, bullet and quote marks are dropped; numbers kept')`: `'# Soup\n  - carrot\n+ leek\n> hot\n1. boil'` → `'Soup\ncarrot\nleek\nhot\n1. boil'`; `test('blank runs collapse and ends trim')`: `'\n\na\n\n\n\nb\n\n'` → `'a\n\nb'`; `test('empty stays empty')`: `''` → `''`
  - `page_card_test.dart` (pump `PageCard` in a 180-wide `SizedBox` under `MaterialApp(theme: appTheme)`): `titled card shows title then preview` (`find.text('Workbench')`, `find.text('Plane\nGlue')`); `untitled card starts with the preview` (no `Untitled` text, preview found); `empty untitled card says Untitled`; `a long unbroken line clips without overflow` (body = `'https://example.com/' + 'a' * 400`; `tester.takeException()` is null and the card's height is `cardHeight`); `tap calls onTap`
- [ ] **Step 2: Run** `cd app && flutter test test/home`. Expected: FAIL (files missing).
- [ ] **Step 3: Implement** `note_preview.dart` and `page_card.dart`.
- [ ] **Step 4: Run** `flutter test test/home`. Expected: PASS.
- [ ] **Step 5: Commit** (`feat: note preview text and page card`).

---

### Task 2: Remembering collapsed sections

**Files:**
- Create: `app/lib/home/collapsed_sections.dart`
- Test: `app/test/home/collapsed_sections_test.dart`
- Modify: `app/test/fake_auth.dart` (`pumpApp` overrides `collapsedSectionsProvider` with an in-memory store by default, the same way it does `draftStoreProvider`)

**Interfaces:**
- Produces: `abstract class CollapsedStore { Future<Set<String>> read(); Future<void> write(Set<String> ids); }`, with `MemoryCollapsedStore` (for tests) and `PrefsCollapsedStore(String uid, [SharedPreferencesAsync? prefs])` (key `home.collapsed.<uid>`); `final collapsedStoreProvider = Provider<CollapsedStore>` (Prefs for the signed-in uid); `final collapsedSectionsProvider = AsyncNotifierProvider<CollapsedSections, Set<String>>` with `Future<void> toggle(String id)` (updates state at once, then writes).

- [ ] **Step 1: Write the failing tests:** `toggle collapses then expands, and writes each time` (with `MemoryCollapsedStore`: state `{}` → `{'f'}` → `{}`; the store reads back the same); `starts from what the store holds` (store seeded `{'unfiled'}` → the provider's first value is `{'unfiled'}`); `PrefsCollapsedStore round-trips under home.collapsed.<uid>` (with `SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty()`, as the draft store test does, if it does; otherwise the package's test helper)
- [ ] **Step 2: Run** `flutter test test/home/collapsed_sections_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.** Make the `pumpApp` override in `fake_auth.dart`.
- [ ] **Step 4: Run** `flutter test`. Expected: PASS (whole suite still green).
- [ ] **Step 5: Commit** (`feat: remember collapsed home sections per device`).

---

### Task 3: Home sections replace the folder screen

**Files:**
- Create: `app/lib/home/home_sections.dart`, `app/lib/home/reorder_folders_dialog.dart`
- Modify: `app/lib/home_screen.dart` (body `HomeSections`; FAB `New note` → Unfiled), `app/lib/router.dart` (drop `/folder/:folderId`), `app/lib/folders/folder_list.dart` (keep `currentUid`, `reorderPages`, `reorderFolders`, `pageCount`; remove `FolderList`; move `unfiledId` and `unfiledSortProvider` here from `folder_screen.dart`), `app/lib/notes/move_to_folder.dart` and `app/lib/notes/note_screen.dart` (import `unfiledId` from `folder_list.dart`)
- Delete: `app/lib/folders/folder_screen.dart`
- Modify tests: `app/test/folders/home_test.dart` (rewritten for sections, below), `app/test/notes/note_screen_test.dart` (`_open` taps the note's card directly; the new-note test uses the section menu), `app/test/trash_test.dart` (open the note from its card; drop `a folder row menu deletes with the same snackbar`, since cards have no menu per the spec)
- Modify: `docs/superpowers/plans/2026-12-18-list-app-roadmap.md` (under Stage 3, add the cards PR; in Stage 4, add bottom tabs and Convert to shopping list per the spec's "Later")

**Interfaces:**
- Consumes: `PageCard`, `cardHeight`, `notePreview` (Task 1); `collapsedSectionsProvider` (Task 2); `foldersProvider`, `myPagesProvider`, `sortPages`, `Page.folderIdFor`, `reorderFolders`, `showRenameDialog`, `showSortDialog`, `confirmDeleteFolder`, `showNewFolderDialog`, `FolderRepository`, `PageRepository.createNote`, `UserRepository.setUnfiledSort`.
- Produces: `class HomeSections extends ConsumerWidget`; section header key `ValueKey('section-<folderId or unfiled>')`; `Future<void> showReorderFoldersDialog(BuildContext context, WidgetRef ref)`; `Future<void> newNoteIn(WidgetRef ref, BuildContext context, String? folderId, List<Page> inFolder)` (creates at `positionAfter(last)` and pushes `/note/<id>?edit=1`, the folder screen's logic moved over).
- Section contents: pages not in Trash with `folderIdFor(uid, ids)` equal to the folder (null for Unfiled), sorted by `sortPages` with the folder's sort mode (Unfiled: `unfiledSortProvider`). Folder `Delete` keeps today's confirm and `Folder deleted` / `Undo` snackbar and stays on home.

- [ ] **Step 1: Rewrite `home_test.dart`, keeping every behaviour the current tests check, now on home sections:**
  - `home shows folder sections in position order, then Unfiled, each with its count` (section header texts in order; `2 pages`, `1 page`)
  - `cards in a section follow its sort mode` (title sort A→Z)
  - `trashed pages are not shown or counted`; `shopping and recipe pages are not shown, counted or found` (carried over)
  - `tapping a section header collapses it and remembers; tapping again expands` (cards gone, then back; the memory store holds `{'f'}` then `{}`)
  - `a stale collapsed ID is ignored and a missing folder's pages show in Unfiled` (store seeded `{'gone'}`; a page placed in folder `gone` shows in the expanded Unfiled)
  - `an expanded empty folder says Nothing here yet`
  - `New folder adds it at the end` (carried over)
  - `Reorder folders: dragging a folder to the top saves one position`; `… downward saves one position between its neighbours` (carried over, through the dialog)
  - `section menu Rename and Sort are saved; Unfiled's sort goes to users.views` (carried over)
  - `section menu Delete asks first, moves its pages to Unfiled, and Undo restores` (carried over; stays on home)
  - `section menu New note creates it at the end of that folder and opens it in edit mode`; `home New note creates it in Unfiled`
  - `a folder sorted by updated puts a pending page first` (carried over)
  - the existing `reorderPages` / `reorderFolders` unit tests, unchanged
- [ ] **Step 2: Run** `flutter test test/folders/home_test.dart`. Expected: FAIL (no sections).
- [ ] **Step 3: Implement** `HomeSections`, the dialog, the home FAB, the router change and the moves and deletions listed above. Update `note_screen_test.dart` and `trash_test.dart`.
- [ ] **Step 4: Run** `flutter analyze`, `flutter test` and `flutter test --platform chrome`. Expected: all pass.
- [ ] **Step 5: Commit** (`feat: home shows folders as collapsible sections of preview cards`).

---

### Task 4: Drag a card to reorder (manual sort)

**Files:**
- Modify: `app/lib/home/home_sections.dart`
- Test: `app/test/folders/home_test.dart`

**Interfaces:**
- Consumes: `reorderPages(repo, uid, ordered, from, to)` (ReorderableListView's unadjusted `to`).
- In a manual-sort section, each card is a `LongPressDraggable<String>` (data: page ID) and a `DragTarget<String>`. Dropping card `from` onto card `t` (with `t != from`) calls `reorderPages(..., from, t > from ? t + 1 : t)`, so the dragged card takes `t`'s place. Other sort modes: no drag.

- [ ] **Step 1: Write the failing tests:** `dragging a card onto a later card saves its folderPos between that card and the next` (cards A,B,C at 1024/2048/3072; drag A onto B → A at 2560); `dragging onto itself or letting go outside a card writes nothing` (the `updatedAt`/`folderPos` of all pages unchanged); `cards in a title-sorted section can't be dragged` (a long-press shows no feedback widget)
- [ ] **Step 2: Run** them. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter analyze`, `flutter test` and `flutter test --platform chrome`. Expected: all pass.
- [ ] **Step 5: Commit** (`feat: drag a card to reorder in manual sort`). Push, open the PR, and read the Opus review.

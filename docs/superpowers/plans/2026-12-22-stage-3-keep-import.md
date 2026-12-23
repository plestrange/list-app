# Stage 3: Keep import Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The owner's active Keep notes move into the app once, in a folder named Imported, and stay editable like any note made in the app.

**Architecture:** Two PRs. PR 9a turns on soft line breaks in the app's formatted note view, so Keep's single line breaks show as new lines. PR 9 adds `importer/`, a Python package that reads the Takeout Keep folder, plans the import (bodies, deterministic IDs, order, skips, drops), and writes with the Firebase Admin SDK under the owner's gcloud login. Because admin writes skip the rules, emulator tests write the same documents as the owner through the real `firestore.rules`.

**Tech Stack:** Flutter (`flutter_markdown_plus`) for 9a; Python 3.12, uv, firebase-admin, google-cloud-firestore, pytest, ruff, mypy, requests (tests only), the Firestore emulator from `rules-tests/`'s firebase-tools.

**Spec:** [docs/superpowers/specs/2026-12-22-keep-importer-design.md](../specs/2026-12-22-keep-importer-design.md) (adds to the main spec's [Keep import](../specs/2026-12-18-list-app-design.md#keep-import) section) · **Data model:** [docs/data-model.md](../../data-model.md) · **Roadmap:** [2026-12-18-list-app-roadmap.md](2026-12-18-list-app-roadmap.md)

## Global Constraints

- A note document has exactly these keys and no others: `kind`, `title`, `ownerUid`, `body`, `saveId`, `baseSaveId`, `lastSaveBy`, `sharedWith`, `newFor`, `folderPos`, `createdAt`, `updatedAt` (the same as `createNoteWithAck` in `app/lib/data/page_repository.dart`). `kind == "note"`, `baseSaveId == saveId`, `lastSaveBy == {uid: saveId}`, `sharedWith == newFor == []`, `folderPos == {uid: {"folderId": <folder id>, "position": <float>}}`, and the timestamps are Firestore timestamps.
- The Imported folder has exactly `ownerUid`, `name` (`"Imported"`), `position` (float), `sortMode` (`"manual"`), `createdAt`, `updatedAt`.
- Doc IDs: notes `keep-<uid>-<createdTimestampUsec>`, folder `imported-<uid>`. Notes are written only with Firestore `create()`, never `set()` or `update()`.
- `saveId`: 20 random characters from `[A-Za-z0-9]` (`secrets`), like a Firestore auto ID.
- Position gap `1024.0`, the same as `app/lib/data/positions.dart`.
- Text goes in as written (only `\r\n` → `\n`). No Markdown escaping.
- Nothing is written without `--write`. The project and account are always named on the command line, and the repo holds no project ID, uid or email.
- Tests use only the emulator project `demo-lists`. Nothing in CI touches a real project.
- Branches and PRs per CLAUDE.md. PR 9a (app) and PR 9 (importer) are separate PRs.

## Review Focus

1. **Takeout clutter:** the Keep folder also holds `.html` files, images, `Labels.txt` and maybe a `.json` file that isn't a note. Non-JSON files are ignored. A JSON file that isn't a Keep note is listed as unreadable, and the run carries on. Tested in Task 2.
2. **What the owner did between runs:** a note was edited, trashed, emptied from Trash, or moved; the Imported folder was renamed or deleted. An edited, trashed or moved note is left alone. An emptied note comes back. A renamed folder is reused; a deleted folder comes back only when a note new to the app is imported, never empty. Tested in Task 4.
3. **Blank checklist items and title-only notes:** Keep stores blank list items. They're dropped rather than written as empty `- [ ] ` lines. A note with a title but no text is imported, and only a note with neither is skipped. Tested in Task 3.
4. **Missing or odd timestamps:** a missing `userEditedTimestampUsec` falls back to the creation time. A missing `createdTimestampUsec` skips the note (it can't be keyed), and the report lists it. Microseconds survive into the timestamp, in UTC. Tested in Task 3.
5. **gcloud login without a quota project:** the user-credential Auth lookup fails with a quota-project error. The script prints the exact fix (`gcloud auth application-default set-quota-project <project>`) instead of a traceback, and does the same when there's no login at all. Tested in Task 5.

---

### Task 1: Line breaks show as new lines (PR 9a, branch `feat/line-breaks`)

**Files:**
- Modify: `app/lib/notes/note_screen.dart` (the `MarkdownBody` near line 586)
- Test: `app/test/notes/note_screen_test.dart`

**Interfaces:** none new.

- [ ] **Step 1: Write the failing test** next to `'the formatted view shows headings, bullets and a table'`, with the same helpers (`memberDb`, `seedFolder`, `seedNote`, `pumpHome`, `_open`):

```dart
testWidgets('a single line break shows as a new line', (tester) async {
  // seed note body: 'eggs\nmilk\n\n- [ ] bread\n- [ ] jam'
  // after opening:
  expect(find.text('eggs\nmilk'), findsOneWidget);
  expect(find.text('eggs milk'), findsNothing);
  expect(find.byType(Checkbox), findsNWidgets(2));
});
```

- [ ] **Step 2: Run it:** `cd app && flutter test test/notes/note_screen_test.dart --plain-name 'single line break'`. Expected: FAIL (the view renders `eggs milk`).
- [ ] **Step 3: Add `softLineBreak: true`** to that `MarkdownBody`. If the rendered text splits differently than `'eggs\nmilk'`, change only the finder so it asserts that two lines are shown, never one joined line.
- [ ] **Step 4: Run** `flutter test` and `flutter test --platform chrome` in `app/`, then `flutter analyze`. Expected: all pass, including the existing checkbox-toggle test.
- [ ] **Step 5: Commit** (`feat: show each line break in a note as a new line`). Open the PR, read the Opus review, and merge once CI is green and the review is clean.

---

### Task 2: Importer package, CI, and reading the Takeout (PR 9, branch `feat/keep-importer`)

**Files:**
- Create: `importer/pyproject.toml`, `importer/uv.lock`, `importer/README.md` (stub, finished in Task 5), `importer/src/keep_import/__init__.py`, `importer/src/keep_import/keep.py`
- Create: `importer/tests/test_keep.py`, `importer/tests/conftest.py`, `importer/tests/fixtures/` (small hand-written Keep JSON files)
- Create: `.github/workflows/importer.yml`; Modify: `.github/dependabot.yml` (add `uv`, directory `/importer`, same security-only shape as the others)

**Interfaces:**
- Produces (`keep_import.keep`):
  - `@dataclass(frozen=True) class ChecklistItem: text: str; checked: bool`
  - `@dataclass(frozen=True) class KeepNote: source: str` (the file name) `; title: str; text: str | None; items: tuple[ChecklistItem, ...] | None; created_usec: int | None; edited_usec: int | None; pinned: bool; archived: bool; trashed: bool; attachment_types: tuple[str, ...]` (mimetypes) `; link_previews: int; color: str; sharees: int; labels: int`
  - `@dataclass(frozen=True) class Unreadable: source: str; reason: str`
  - `class NotAKeepNote(Exception)`
  - `def read_note(path: Path) -> KeepNote` (raises `NotAKeepNote` with a reason)
  - `def load_folder(folder: Path) -> tuple[list[KeepNote], list[Unreadable]]` (every `*.json` directly in `folder`, sorted by name)
- Takeout field mapping: `title`, `textContent`, `listContent[] {text, isChecked}`, `createdTimestampUsec`, `userEditedTimestampUsec`, `isPinned`, `isArchived`, `isTrashed`, `attachments[] {mimetype}`, `annotations[]`, `color`, `sharees[]`, `labels[]`. A file is a Keep note when it parses to a JSON object with boolean `isTrashed` and `isArchived`. `listContent`, when present, wins over `textContent`. Missing optional fields default to empty/false/`"DEFAULT"`/`None`.

- [ ] **Step 1: Scaffold** `importer/` with `uv init --package`: Python `>=3.12`, the console script `keep-import = "keep_import.cli:main"` (cli comes in Task 5), the dependency `firebase-admin`, and dev dependencies `pytest`, `ruff`, `mypy`, `requests`, `types-requests`. Configure ruff (lint and format) and mypy `strict = true` in `pyproject.toml`. Use per-module `ignore_missing_imports` only where a dependency ships no types. Register the pytest marker `emulator`.
- [ ] **Step 2: Write the failing tests** in `tests/test_keep.py`, using fixture files:
  - `test_reads_text_note`: all fields map, and `items is None`
  - `test_reads_checklist`: items keep order and checked state; `listContent` wins over a `textContent` that's also present
  - `test_missing_optional_fields_default`: a file with only `isTrashed`/`isArchived`/`title` → `text is None`, `edited_usec is None`, `color == "DEFAULT"`, empty tuples, zero counts
  - `test_load_folder_ignores_non_json_and_lists_unreadable`: a folder with a note, `Labels.txt`, `note.html`, `pic.png`, `broken.json` (invalid JSON) and `other.json` (`[]`) → one note; two `Unreadable` items with sources `broken.json` and `other.json`
- [ ] **Step 3: Run** `cd importer && uv run pytest tests/test_keep.py -v`. Expected: FAIL (module missing).
- [ ] **Step 4: Implement `keep.py`** to the interfaces above.
- [ ] **Step 5: Run** `uv run pytest -m "not emulator"`, `uv run ruff check`, `uv run ruff format --check` and `uv run mypy src tests`. Expected: all pass.
- [ ] **Step 6: Write `.github/workflows/importer.yml`.** Triggers: push to main and pull_request, on paths `importer/**`, `firestore.rules`, `firebase.json` and `.github/workflows/importer.yml` (the shape tests depend on the rules). Use `rules.yml`'s header-comment style, `permissions: contents: read`, the same concurrency group pattern, and SHA-pinned actions. Add `astral-sh/setup-uv`, pinned by SHA with a version comment, to the actions `rules.yml` already uses. One job, working directory `importer`: `uv sync --locked`, ruff check, ruff format --check, mypy, then `npm ci` in `rules-tests` with Node 24 and Java 25 (as in `rules.yml`), then `../rules-tests/node_modules/.bin/firebase emulators:exec --only firestore --project demo-lists "uv run pytest"`. firebase-tools finds the repo-root `firebase.json` by walking up, so the emulator loads the real `firestore.rules`.
- [ ] **Step 7: Run actionlint** on the new workflow if it's installed locally; otherwise rely on `workflows.yml` in CI.
- [ ] **Step 8: Commit** (`feat(importer): read Keep notes from a Takeout folder; CI`).

---

### Task 3: Planning the import

**Files:**
- Create: `importer/src/keep_import/plan.py`
- Test: `importer/tests/test_plan.py`

**Interfaces:**
- Consumes: `KeepNote`, `ChecklistItem` and `Unreadable` (Task 2).
- Produces (`keep_import.plan`):
  - `def note_body(note: KeepNote) -> str`: for a checklist, one `- [ ] text` / `- [x] text` line per item whose text isn't blank, joined with `\n`, and each item's text stripped of `\r` and newlines (an item's own line break becomes a space); otherwise `text` with `\r\n` → `\n`, or `""`
  - `def markdown_lookalikes(note: KeepNote) -> list[str]`: the lines of the text, or of each item's text, that display differently as Markdown, stripped, in order
  - `def dropped(note: KeepNote) -> dict[str, int]`: keys only when non-zero: `"image"` (mimetype `image/*`, drawings included), `"audio"` (`audio/*`), `"other attachment"`, `"link preview"`, `"colour"` (1 when `color != "DEFAULT"`), `"sharing"` (1 when `sharees > 0`), `"label"` (count)
  - `def note_doc_id(uid: str, created_usec: int) -> str` → `f"keep-{uid}-{created_usec}"`
  - `def usec_to_datetime(usec: int) -> datetime` (timezone-aware UTC, microseconds kept)
  - `@dataclass(frozen=True) class PlannedNote: doc_id: str; source: str; title: str; body: str; created: datetime; edited: datetime; pinned: bool; dropped: dict[str, int]; lookalikes: list[str]`
  - `@dataclass(frozen=True) class Skipped: source: str; title: str; reason: str`
  - `@dataclass(frozen=True) class ImportPlan: found: int; archived: int; trashed: int; notes: list[PlannedNote]; skipped: list[Skipped]; unreadable: list[Unreadable]`
  - `def plan_import(notes: list[KeepNote], unreadable: list[Unreadable], uid: str) -> ImportPlan`
- Lookalike patterns (per line): a heading `^\s{0,3}#{1,6}(\s|$)`; a blockquote `^\s{0,3}>`; a rule or setext underline `^\s{0,3}([-*_=])(\s*\1){2,}\s*$`; indented code `^( {4}|\t)` (not counting list items); emphasis or code `\*\*?\S(.*?\S)?\*\*?`, `(?<!\w)__?\S(.*?\S)?__?(?!\w)` (so `snake_case_words` aren't flagged) or `` `[^`]+` ``; a link `\[[^\]]*\]\([^)]*\)`. List markers (`- `, `* `, `1. `) aren't flagged.
- `plan_import` rules: archived and trashed notes are counted and left out (a note that's both counts as trashed). Active notes are skipped with these reasons, in this order: `"no creation time"` when `created_usec is None`; `"empty after dropping attachments"` when the title and body are both blank; `"same creation time as <other source>"` for every note sharing a `created_usec` (none of them written). `edited` falls back to `created`. `notes` is ordered pinned first, then `edited` newest first, then `doc_id`.

- [ ] **Step 1: Write the failing tests** in `tests/test_plan.py`:
  - `test_text_body_as_written`: `"# Soup\n*hot*\r\nline"` → `"# Soup\n*hot*\nline"`
  - `test_checklist_body`: items `("milk", False), ("  ", False), ("eggs", True)` → `"- [ ] milk\n- [x] eggs"`
  - `test_lookalikes_flags_heading_emphasis_quote_rule_code_link_not_lists`: lines `"# Soup"`, `"*hot*"`, `"> q"`, `"---"`, `"    code"`, `"[a](b)"` are flagged; `"- milk"`, `"1. eggs"`, `"plain text"`, `"5 * 3"`, `"file_name_here"` aren't
  - `test_dropped_counts`: two `image/png` attachments, one `audio/3gp`, one annotation, color `"RED"`, one sharee and two labels → `{"image": 2, "audio": 1, "link preview": 1, "colour": 1, "sharing": 1, "label": 2}`; a plain note → `{}`
  - `test_usec_to_datetime_keeps_microseconds_utc`: `1700000000123456` → `datetime(2023, 11, 14, 22, 13, 20, 123456, tzinfo=UTC)`
  - `test_plan_filters_and_counts`: 1 archived, 1 trashed, 1 both, 2 active → `found == 5`, `archived == 1`, `trashed == 2`, `len(notes) == 2`
  - `test_plan_skips`: no creation time; title and body blank with an image (skipped); title only (imported, body `""`); two notes with the same `created_usec` (both skipped, reasons naming each other's source)
  - `test_plan_order_and_edit_fallback`: pinned old note first, then unpinned newest-edited first; a note without `edited_usec` sorts by its creation time; `doc_id == "keep-u1-<usec>"`
- [ ] **Step 2: Run** `uv run pytest tests/test_plan.py -v`. Expected: FAIL.
- [ ] **Step 3: Implement `plan.py`** to the interfaces and rules above.
- [ ] **Step 4: Run** `uv run pytest -m "not emulator"`, ruff and mypy. Expected: all pass.
- [ ] **Step 5: Commit** (`feat(importer): plan bodies, IDs, order, skips and drops`).

---

### Task 4: Writing to Firestore, checked against the rules

**Files:**
- Create: `importer/src/keep_import/write.py`
- Create: `importer/tests/emulator.py` (helpers), `importer/tests/test_rules_shape.py`, `importer/tests/test_write.py`

**Interfaces:**
- Consumes: `ImportPlan` and `PlannedNote` (Task 3).
- Produces (`keep_import.write`):
  - `FOLDER_NAME = "Imported"`, `POSITION_GAP = 1024.0`
  - `def folder_id(uid: str) -> str` → `f"imported-{uid}"`
  - `def new_save_id() -> str`
  - `def folder_doc(uid: str, position: float, now: datetime) -> dict[str, Any]`
  - `def note_doc(uid: str, note: PlannedNote, folder: str, position: float, save_id: str) -> dict[str, Any]` (`createdAt = note.created`, `updatedAt = note.edited`)
  - `@dataclass class WriteResult: imported: list[PlannedNote]; already: list[PlannedNote]; folder_created: bool`
  - `def import_notes(db: google.cloud.firestore.Client, uid: str, plan: ImportPlan, *, dry_run: bool, save_ids: Callable[[], str] = new_save_id, now: Callable[[], datetime] = <UTC now>) -> WriteResult`
- `import_notes` behaviour: read `folders/imported-<uid>`. If it's missing and at least one planned note isn't among the owner's pages (read below), its position is the owner's highest folder position (query `ownerUid == uid`) plus the gap, or the gap when there are none, and it's created (unless `dry_run`); if every note is already there, no folder is made (`folder_created=False`). Read the owner's pages (`ownerUid == uid`). `last` is the highest `folderPos[uid].position` among pages whose `folderPos[uid].folderId` is the folder, or `0.0`. For each planned note in order: if its ID is among the owner's pages it goes in `already`; otherwise `last += gap` and the note is `create()`d (unless `dry_run`), with an `AlreadyExists`/`Conflict` from `create()` counting as `already`. Only admin access is used.
- `tests/emulator.py`: `PROJECT = "demo-lists"`; `def emulator_host() -> str` (calls `pytest.fail`, never skips, when `FIRESTORE_EMULATOR_HOST` is unset); `def clear() -> None` (DELETE `/emulator/v1/projects/demo-lists/databases/(default)/documents`); `def admin_client() -> firestore.Client`; `def owner_token(uid: str) -> str` (an unsigned JWT, `alg: none`, with `sub`/`user_id` = uid, `aud` = project, `iss = https://securetoken.google.com/demo-lists`, current `iat`/`exp`/`auth_time`, `firebase.sign_in_provider = "google.com"`; the emulator accepts these); `def to_rest(value: object) -> dict[str, object]` (Firestore REST value encoding for str, bool, int, float, dict, list, None and aware datetime); `def rest_create(uid: str, collection: str, doc_id: str, fields: dict[str, Any]) -> requests.Response` (POST `.../documents/<collection>?documentId=<id>` with `Authorization: Bearer <owner_token>`); `def rest_update(uid, collection, doc_id, fields, mask: list[str]) -> requests.Response` (PATCH with `updateMask.fieldPaths` and `currentDocument.exists=true`). Every emulator test is marked `@pytest.mark.emulator`, calls `clear()` first, and seeds `members/<uid>` through `admin_client()`.

- [ ] **Step 1: Write the failing rules-shape tests** in `tests/test_rules_shape.py` (as the owner, through the rules):
  - `test_owner_can_create_imported_folder`: `rest_create(uid, "folders", folder_id(uid), folder_doc(uid, 1024.0, now))` → 200
  - `test_owner_can_create_imported_note`: the same for `note_doc(...)` in `pages` → 200
  - `test_app_save_and_title_change_work_on_imported_note`: after creating it, a save `{body, baseSaveId: <old saveId>, saveId: <new>, lastSaveBy.<uid>: <new>, updatedAt}`, with its mask, → 200; then `{title, updatedAt}` → 200
  - `test_extra_field_is_refused`: `note_doc(...) | {"keepId": "x"}` → 403 (proves these tests would catch a drifting shape)
- [ ] **Step 2: Write the failing admin tests** in `tests/test_write.py` (through `admin_client()`):
  - `test_first_run_creates_folder_and_notes_in_order`: with an existing owner folder at 3072 → Imported at 4096, notes at 1024, 2048, …, in plan order; every doc's keys are exactly the Global Constraints set; `createdAt`/`updatedAt` read back equal to the planned datetimes
  - `test_dry_run_writes_nothing_but_reports`: `dry_run=True` → result says `folder_created=True` and every note in `imported`; the collections stay empty
  - `test_rerun_changes_nothing`: run twice; second result `imported == []`, everything in `already`, docs byte-identical (same `saveId`)
  - `test_rerun_leaves_edited_trashed_and_moved_notes`: edit one note's body, set `deletedAt` on another, move a third to another folder; re-run → all three unchanged
  - `test_rerun_restores_purged_note_after_last`: delete one note doc and re-run → it comes back at last position + 1024 in the folder
  - `test_renamed_folder_is_reused`: rename to "Old Keep" and re-run → no new folder, nothing created
  - `test_deleted_folder_not_recreated_empty`: do what the app's delete does (delete the folder doc and set every note's `folderPos.<uid>.folderId` to null), re-run → `folder_created=False`, no folder doc, notes untouched; then also delete one note doc and re-run → folder recreated (name "Imported") holding only that note
- [ ] **Step 3: Run** the emulator from `importer/`: `../rules-tests/node_modules/.bin/firebase emulators:exec --only firestore --project demo-lists "uv run pytest -m emulator -v"` (run `npm ci` in `rules-tests/` first if needed). Expected: FAIL (module missing).
- [ ] **Step 4: Implement `write.py`.**
- [ ] **Step 5: Run the same command for the whole suite** (`uv run pytest`), then ruff and mypy. Expected: all pass. Running `uv run pytest -m emulator` without the emulator fails loudly instead of skipping.
- [ ] **Step 6: Commit** (`feat(importer): write the Imported folder and notes; rules shape tests`).

---

### Task 5: The command and the report

**Files:**
- Create: `importer/src/keep_import/report.py`, `importer/src/keep_import/cli.py`
- Modify: `importer/README.md`
- Test: `importer/tests/test_report.py`, `importer/tests/test_cli.py`

**Interfaces:**
- Consumes: `load_folder` (Task 2), `plan_import` (Task 3), `import_notes` and `WriteResult` (Task 4).
- Produces:
  - `def format_report(plan: ImportPlan, result: WriteResult, *, dry_run: bool) -> str`
  - `def main(argv: list[str] | None = None) -> int`: arguments `--project` (required), `--email` (required), `--write` (flag), `folder` (positional path). Steps: the folder must exist (exit 2); `load_folder`; `firebase_admin.initialize_app(credentials.ApplicationDefault(), {"projectId": project})`; `auth.get_user_by_email`; `members/<uid>` must exist; `plan_import`; `import_notes(..., dry_run=not write)`; print `format_report`; exit 0.
- Exact copy:
  - Totals: `Found {found} notes: {active} active, {archived} archived, {trashed} trashed.` then `Imported {n}, already in the app {a}, skipped {s}.`, or in a dry run `Would import {n}, already in the app {a}, skipped {s}.`
  - Sections, each printed only when non-empty, in this order: `Unreadable files:`, `Skipped:`, `Dropped:`, `Displays differently (Markdown):`. A section's items are two-space-indented lines naming the note by its quoted title, or `Untitled (<source>)`. Dropped lines read like `"Garden plan": 2 images, 1 link preview, colour`. Lookalike lines read like `"Recipes": # Soup` (at most three lines per note, then `…`).
  - A dry run ends with `Dry run: nothing written. Add --write to import.`
  - Errors go to stderr, exit 2: `No account with email {email} in {project}.`; `That account isn't a member: members/{uid} is missing.`; for `google.auth.exceptions.DefaultCredentialsError`, `No gcloud login found. Run: gcloud auth application-default login`; for an error that mentions a quota project, `Run: gcloud auth application-default set-quota-project {project}`; `No such folder: {path}`.

- [ ] **Step 1: Write the failing tests:**
  - `test_report.py`: `test_dry_run_report` (totals wording, the dry-run last line, sections in order, empty sections absent); `test_written_report` ("Imported", no dry-run line); `test_untitled_names_source`; `test_lookalikes_capped_at_three`
  - `test_cli.py` (Firebase calls monkeypatched at the `keep_import.cli` module level): `test_missing_folder_exits_2`; `test_unknown_email_message`; `test_non_member_refused`, which checks that `import_notes` is never called; `test_no_credentials_message`; `test_quota_project_message`; `test_dry_run_is_default`, which checks `import_notes` gets `dry_run=True` without `--write` and `False` with it
- [ ] **Step 2: Run** `uv run pytest tests/test_report.py tests/test_cli.py -v`. Expected: FAIL.
- [ ] **Step 3: Implement `report.py` and `cli.py`.**
- [ ] **Step 4: Finish `README.md`:** what the script does and doesn't import, and the one-time setup (`gcloud auth application-default login`, then `gcloud auth application-default set-quota-project <project>`). Then: download Keep only from takeout.google.com, unzip, run without `--write`, read the report, and run again with `--write`. Also how to run the tests locally (the emulator command from Task 4) and what re-running does.
- [ ] **Step 5: Run the whole suite** under the emulator, plus ruff and mypy. Expected: all pass.
- [ ] **Step 6: Commit** (`feat(importer): keep-import command and report`). Push, open PR 9, and read the Opus review. CI must be green, including the `Importer` workflow.

---

### Task 6: The real import (owner-run, after PR 9 merges)

No code. This is a production data write, so each step waits for the owner.

- [ ] **Step 1:** The owner downloads a Keep-only Takeout export and unzips it outside the repo, then gives the path.
- [ ] **Step 2: Check the format against the real files.** Confirm there's no note ID field, and that `createdTimestampUsec` and `listContent` are as Task 2 assumes. Read a few files to do this; their contents stay on the laptop. If the format differs, stop and fix it in a follow-up PR first.
- [ ] **Step 3: Dry run** with the owner's project and email, then show the owner the report.
- [ ] **Step 4:** Only on the owner's go-ahead, run it with `--write`, then run it again to show `Imported 0`.
- [ ] **Step 5:** The owner checks the Imported folder on the phone and the web: line breaks, checklists, sort by created and edited, and that editing an imported note saves. **Milestone: Keep can be retired.**

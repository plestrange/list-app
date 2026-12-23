# Keep importer: design (Stage 3, PR 9)

Adds to the spec's [Keep import](2026-12-18-list-app-design.md#keep-import) section, which still holds; this settles what it left open.

## Why

So the owner can retire Google Keep: their active Keep notes move into the app once, in a folder named **Imported**, and editing them afterwards works like any note made in the app.

## Goals, non-goals, anti-goals

- **Goals:** every active note arrives with its title, its text or checklist, and its created and edited times; one run, safe to repeat; a report of what was dropped and what will look different.
- **Non-goals:** keeping in step with Keep after the import (a note edited in Keep after it was imported is not updated on a re-run); importing archived or trashed notes, labels, colours, images, drawings, audio, reminders, Keep sharing.
- **Anti-goals:** an imported note the app can't save afterwards (any field the rules don't expect makes every later save fail); a second copy of a note or of the Imported folder on a re-run; writing over a note already in the app; writing to the wrong account or project.

## Approaches (decided 2026-12-22)

| | Approach | Trade-off |
|---|---|---|
| **A** | **Firebase Admin SDK with the owner's gcloud login (Application Default Credentials)** | **Chosen by the owner.** No key file, no infra change. Admin writes skip the security rules, so the tests carry the shape check (below). |
| B | Sign in as the owner through Google in the browser, write through the rules | The rules check every write live, but it needs a desktop OAuth client in Terraform and more code, for a script run once or twice. |

## Decided by the owner

- **Admin access through gcloud** (above).
- **Text goes in as written** (2026-12-22). Keep text isn't Markdown, so a line starting with `#`, or `*`/`_` around words, displays differently in the app. The script doesn't escape anything; it prints the notes with such lines so the owner can look at them.
- **Every line break shows as a new line** (2026-12-22). Standard Markdown joins lines separated by a single line break into one paragraph, so most multi-line Keep notes (and notes typed in the app) would run together. The app's formatted view turns on `softLineBreak` (flutter_markdown_plus), as GitHub comments, Obsidian and chat apps do. The stored text stays plain Markdown; only the display goes beyond the standard (the owner knows a strict renderer elsewhere would join such lines). This is an app change, so it is its own PR (9a) ahead of the importer.

## Found while looking

- **Takeout's Keep JSON carries no note ID**, so the spec's "keyed by Keep's note ID" can't be done as written. A note is keyed by its creation time instead (below).
- **Confirmed against the owner's export (2026-12-22):** 256 notes, no ID field, the field names and types as below. 28 are active (14 checklists, 4 untitled, 4 with link previews, none pinned or coloured); 228 are archived and stay out (the owner confirmed, having seen the numbers). Two pairs of archived notes share a creation time to the microsecond, so creation time alone wouldn't be unique if archived notes were ever imported; no active notes share one. 32 notes rely on single line breaks.

## The design

**PR 9a, line breaks:** `MarkdownBody(softLineBreak: true, …)` in the note's formatted view (`app/lib/notes/note_screen.dart`), with a widget test that two lines separated by one line break render as two lines. Ticking checkboxes is unaffected.

**Where (PR 9):** `importer/` at the repo root: a Python 3.12 package run with `uv`, plus its own CI workflow (ruff, mypy, pytest, and the emulator tests below), triggered by changes under `importer/` and by changes to `firestore.rules` or `firebase.json`, since the shape tests check the importer's documents against the rules.

**Running it:** `uv run keep-import --project <id> --email <owner's Google email> <path to the Keep folder of the Takeout>`. It looks up the account's uid through Admin Auth and refuses to go on unless `members/{uid}` exists. Without `--write` it only prints the report (a dry run). *Builder's calls: the dry-run default, and naming the project and account explicitly, guard against writing to the wrong place.*

**Which notes:** every `*.json` in the folder with `isTrashed` and `isArchived` false. Pinned notes come in as normal notes.

**Each note** is written exactly as `createNoteWithAck` writes one, and nothing more:

| Field | Value |
|---|---|
| doc ID | `keep-<uid>-<createdTimestampUsec>`: the same on every run, never a random ID |
| `kind` | `note` |
| `title` | Keep's title (may be empty; the app shows "Untitled") |
| `body` | `textContent` as written; or, for a checklist, one `- [ ] text` / `- [x] text` line per item, in Keep's order (nesting flattened) |
| `ownerUid` | the owner's uid |
| `saveId`, `baseSaveId` | one new random ID, the same in both |
| `lastSaveBy` | `{uid: saveId}` |
| `sharedWith`, `newFor` | `[]` |
| `folderPos` | `{uid: {folderId: <Imported folder ID>, position}}` |
| `createdAt`, `updatedAt` | Firestore timestamps from `createdTimestampUsec` and `userEditedTimestampUsec` |

No provenance field such as `keepId`: the rules allow only their own keys, so it would make every later save of the note fail. Provenance lives in the doc ID.

**The Imported folder:** doc ID `imported-<uid>`, with exactly the folder fields (`ownerUid`, `name: "Imported"`, `position` after the owner's last folder, `sortMode: "manual"`, `createdAt`, `updatedAt`). A re-run reuses it, even if the owner renamed it. The folder is created only when at least one note is about to be created: deleting a folder in the app moves its notes to Unfiled, and those notes count as already imported, so a re-run after deleting Imported makes no empty folder (only notes new to the app, such as ones emptied from Trash, bring it back).

**Order in the folder** *(builder's call)*: as Keep shows them, pinned first, then most recently edited first, at positions 1024, 2048, … (the app's gap). A re-run places newly imported notes after the folder's current last position.

**Re-runs:** each note is written with Firestore's create (fails if the document exists), never `set()`. An existing note is counted "already imported" and left alone, whatever happened to it in the app (edited, moved, in Trash). A note emptied from Trash comes back on a re-run.

**Skipped and dropped:**
- A note with no title and no text after dropping (e.g. only an image) is skipped and listed. *Builder's call: an empty "Untitled" note is noise.*
- Per note, the report counts what was dropped: attachments by type (image, audio, other; Takeout stores a drawing as an image, so drawings count as images), link previews (`annotations`; the link text in the note stays), a colour other than the default, Keep sharing (`sharees`), labels.
- Two notes with the same creation time (shouldn't happen) are both reported and neither is written.

**The report:** totals (found, archived, trashed, imported, already imported, skipped), then one line per note that had something dropped or has lines that display differently as Markdown, by title.

**Tests:**
- Unit (pytest): Keep JSON → document fields for text notes, checklists (checked and not), empty titles, the Markdown-lookalike detector, active/archived/trashed filtering, skip rules, ordering, the report.
- **Shape against the real rules:** pytest against the Firestore emulator writes the importer's folder and note documents **as the owner through the rules** (an emulator auth token, not admin), proving the rules' create checks accept them; then makes an app-style save (new `saveId`, `baseSaveId`, `lastSaveBy`, `updatedAt`) and a title change on an imported note, proving later edits work. These tests break if the rules or `createNoteWithAck` gain a field the importer doesn't write.
- **Re-run** against the emulator with admin: a second run creates nothing, leaves an edited note untouched, and reuses the folder.

## Left to the builder

Package layout, Admin SDK client details, how the emulator auth token is made, report formatting, how the CI workflow starts the emulator (`rules.yml` is the model).

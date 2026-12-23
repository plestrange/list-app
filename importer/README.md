# Keep importer

A one-off script that copies your **active** Google Keep notes into Lists, in a folder named **Imported**. Design: [docs/superpowers/specs/2026-12-22-keep-importer-design.md](../docs/superpowers/specs/2026-12-22-keep-importer-design.md).

## What comes in, and what doesn't

- Each active note becomes a note: the title stays the title, text goes in as written, and a checklist becomes `- [ ]` / `- [x]` lines (blank items dropped). Keep's created and edited times become the note's.
- Notes appear in Imported the way Keep shows them: pinned first, then most recently edited first.
- **Left out:** archived and trashed notes; images, drawings and audio; link previews (the link in the text stays); colours, labels and Keep sharing. The report says, for each note, what was dropped.
- Keep text isn't Markdown, so a line like `# 3 screws` or `*important*` shows up formatted in the app. The report lists those lines; nothing is escaped.
- A note with no title and no text (only an image, say) is skipped and listed.

## One-time setup

You need [uv](https://docs.astral.sh/uv/) and the gcloud CLI, signed in as the project's owner:

```sh
gcloud auth application-default login
gcloud auth application-default set-quota-project <project-id>
```

The script uses that login for admin access (no key file). The second command is needed for the account lookup.

## Running it

1. On [takeout.google.com](https://takeout.google.com), deselect everything, select **Keep**, export, and unzip it somewhere outside this repo (or in the repo's git-ignored `tmp/`). If macOS's unzip fails on a note with an emoji in its name, use `python3 -c "import zipfile,sys; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])" takeout.zip out`.
2. Dry run (writes nothing):

   ```sh
   cd importer
   uv run keep-import --project <project-id> --email <your Google email> <path>/Takeout/Keep
   ```

3. Read the report. Then run the same command with `--write`.

The account must already have a `members/<uid>` document (see the roadmap's "Adding a member").

## Re-running

It's safe. Each note's ID comes from its Keep creation time, and notes are only ever created, never overwritten. A note already in the app is left alone, even if you've edited, moved or trashed it since (and edits made in Keep after the import don't come across). A note you've emptied from Trash comes back. If you rename Imported, it's reused. If you delete it, it comes back only when there's a note to put in it.

## Tests

```sh
cd importer
uv run pytest -m "not emulator"      # unit tests
../rules-tests/node_modules/.bin/firebase emulators:exec --only firestore --project demo-lists "uv run pytest"   # everything
```

The emulator tests need `npm ci` in `rules-tests/` and Java 25. They write the importer's documents as the owner through the real `firestore.rules`, because the importer's own admin writes skip the rules. CI (`.github/workflows/importer.yml`) runs everything, including on changes to the rules.

# Short Links Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show a bare URL in a note as its site and a bit of the path, while the text and the link keep the full address.

**Architecture:** One new file, `short_links.dart`, holds the label function and two syntaxes that wrap the `markdown` package's own link syntaxes, so what counts as a link doesn't change. The note view passes the syntaxes to `MarkdownBody`. The card runs the same syntax over a line to find its links, then swaps them in the raw text.

**Tech Stack:** Flutter, flutter_markdown_plus, markdown 7.4. No new dependencies.

**Spec:** [2026-12-27-short-links-design.md](../specs/2026-12-27-short-links-design.md)

**PR:** one, branch `feat/short-links`.

## Global Constraints

- No change to stored data, sync or Firestore rules. Nothing here saves.
- Label: drop `http(s)://`, a leading `www.`, any user name before the site and a lone trailing `/`. Over 32 characters, keep the first 30 and add `…`, but never cut the site.
- Email addresses, URLs in code, images and named links stay as they are.
- No lookbehind in regular expressions (older Safari).
- Each task ends with `dart format lib test`, `flutter analyze` and `flutter test` clean (run in `app/`). The PR also passes `flutter test --platform chrome` and `flutter build web --release`.

## Review Focus

1. **A misleading address** (`https://homedepot.com@example.net/x`): the label names the site that opens, `example.net`. (Task 1)
2. **Several links on one card line, with punctuation after them:** each is shortened and the text between is untouched. (Task 2)
3. **A URL in a fenced code block on a card:** stays whole, and links after the block are still shortened. (Task 2)
4. **An emoji at the cut:** it is kept or dropped whole, never shown as a broken character. (Task 1)
5. **`<https://…>`, which Markdown also makes a link:** shortened in the note too. (Task 1)

---

### Task 1: Short links in the note view

**Files:**
- Create: `app/lib/notes/short_links.dart`, `app/test/notes/short_links_test.dart`
- Modify: `app/lib/notes/note_screen.dart` (the `MarkdownBody` in `_formatted`)
- Test: `app/test/notes/note_screen_test.dart`

**Interfaces — Produces:**
- `String shortLinkLabel(String url)`
- `List<md.InlineSyntax> shortLinkSyntaxes()`: fresh instances, for `MarkdownBody.inlineSyntaxes`
- `class ShortLinkSyntax extends md.AutolinkExtensionSyntax`, with `final List<({int start, int end, String url})> found`: the bare links it met, as offsets in the parsed source

- [ ] **Step 1: Write the failing tests**

`short_links_test.dart`, `shortLinkLabel`:

```dart
const cases = {
  'https://www.homedepot.com/p/DEWALT-20V-Drill/305691122?source=search':
      'homedepot.com/p/DEWALT-20V-Dri…',
  'https://www.youtube.com/watch?v=dQw4w9WgXcQ':
      'youtube.com/watch?v=dQw4w9WgXcQ',
  'https://example.com/': 'example.com',
  'HTTPS://example.com/a/': 'example.com/a/',
  'www.example.com/a': 'example.com/a',
  'https://example.com?q=1': 'example.com?q=1',
  'https://homedepot.com@example.net/x': 'example.net/x',
  'https://a-very-long-shop-name.departments.example.com/x':
      'a-very-long-shop-name.departments.example.com…',
  'https://[bad': 'https://[bad', // can't be read: left alone
};
```

Also: `'https://e.com/${'a' * 22}'` (28 characters without the scheme) and one of exactly 32 stay whole; one of 33 becomes its first 30 plus `…`; with `😀` straddling the 30th code unit, the label has no lone surrogate.

A widget test pumps `MarkdownBody(data:, inlineSyntaxes: shortLinkSyntaxes(), onTapLink:)` and checks:
- `https://www.homedepot.com/p/DEWALT-20V-Drill/305691122?source=search` shows the short label, and tapping it passes the full URL as `href`
- `<https://www.example.com/a>` shows `example.com/a`
- `[drill press](https://www.example.com/a)`, `` `https://www.example.com/a` `` and `me@example.com` show `drill press`, the full URL and the address

`note_screen_test.dart`, with `openNote`:
- `a long link shows short in text and in checklist items`: both places show the label, a ticked item shows it once `✓ N checked` is opened, and the saved body is unchanged with no save made
- `an item being edited shows its whole link`: tap the item beside its link; the field contains the full URL

- [ ] **Step 2: Run them and see them fail**

`flutter test test/notes/short_links_test.dart test/notes/note_screen_test.dart`. Expected: `short_links.dart` doesn't exist; the note tests find the full URL.

- [ ] **Step 3: Implement**

`shortLinkLabel`: parse with `Uri.tryParse` (adding `http://` to a `www.` address). Take the label from the original text, not the `Uri`, which would re-encode it. If the site read from the text differs from `Uri.host` (ignoring case), return `url` unchanged.

The syntaxes: `super.onMatch` gives no way to change the link it adds, so call it with a small `InlineParser` subclass, built from the real parser's `source` and `document`, that forwards `consume` and overrides `addNode` to pass on `Element.text('a', shortLinkLabel(text))` with the same attributes. A `mailto:` link is forwarded as is. `found` is filled there too, from the real parser's `pos`. Do the same for `AutolinkSyntax` (`<https://…>`), without `found`. (Tried against markdown 7.4.0 on 2026-12-27.)

- [ ] **Step 4: Run the tests, then the whole suite.** Expected: all pass.

- [ ] **Step 5: Commit** `feat: show links in notes as their site and a bit of the path`

### Task 2: Short links on home cards

**Files:**
- Modify: `app/lib/notes/short_links.dart`, `app/lib/home/note_preview.dart`
- Test: `app/test/notes/short_links_test.dart`, `app/test/home/note_preview_test.dart`

**Interfaces:**
- Consumes: `shortLinkLabel`, `ShortLinkSyntax.found`
- Produces: `String shortenLinks(String line)`: the raw line with only its bare links replaced

- [ ] **Step 1: Write the failing tests**

```dart
const long = 'https://www.homedepot.com/p/DEWALT-20V-Drill/305691122';
const short = 'homedepot.com/p/DEWALT-20V-Dri…';

expect(shortenLinks('**Buy** $long, or (www.example.com/a).'),
    '**Buy** $short, or (example.com/a).');
expect(shortenLinks('[drill]($long) `$long`'), '[drill]($long) `$long`');

expect(notePreview('see $long'), 'see $short');
expect(notePreview('- [ ] $long\n- [x] b'), '☐ $short\n+ 1 checked');
expect(notePreview('1. [ ] $long'), '1. ☐ $short');
expect(notePreview('```\n$long\n```\n$long'), '```\n$long\n```\n$short');
```

The existing test that `[x](https://example.com)` stays raw still passes.

- [ ] **Step 2: Run them and see them fail**

`flutter test test/notes/short_links_test.dart test/home/note_preview_test.dart`. Expected: `shortenLinks` isn't defined.

- [ ] **Step 3: Implement**

`shortenLinks` returns the line at once if it has neither `://` nor `www.` (ignoring case), since cards rebuild often. Otherwise it parses the line with `md.Document(inlineSyntaxes: [syntax], extensionSet: md.ExtensionSet.gitHubFlavored, encodeHtml: false).parseInline(line)` and replaces the `found` ranges from last to first. `notePreview` applies it to every line's text except inside a fence, following the fence rules in `markdown_tasks.dart` (share them rather than write a second version).

- [ ] **Step 4: Run the tests, then everything in Global Constraints.** Expected: all pass.

- [ ] **Step 5: Commit** `feat: short links on home cards`

### Finish

Run the app on the web or an emulator and look at a note and its card with a long link, in light and dark. Then the local review loop from the owner's instructions (at most 3 rounds), push once, and open the PR.

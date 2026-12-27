# Short links in notes (design)

Status: approved by the owner, 2026-12-27. Plan: [2026-12-27-short-links.md](../plans/2026-12-27-short-links.md).

App code only: no change to stored data, sync or Firestore rules.

## Why

A URL pasted into a note is shown in full, though the whole address isn't needed to follow it. Long ones take several lines in the note and fill the home card.

## Goals, non-goals, anti-goals

- **Goals:** a bare URL takes little space, says where it goes, and still opens the full address. Existing notes benefit too.
- **Non-goals:** page titles, link previews, an "add link" button, shortening through a service, shopping lists, search results.
- **Anti-goals:** changing a note's text; hiding which site a link goes to.

## Approaches

| | Approach | Trade-off |
|---|---|---|
| **A** | **Shorten only what is displayed: site and a bit of the path** | **Label chosen by the owner, 2026-12-27.** Works offline and on existing notes. The full URL still shows while editing. |
| B | Display only the site | Shortest, but several links to one shop look the same. |
| C | Fetch the page's title and save it in the note | Nicest to read, but some sites block it (4 of 12 pages tried, Home Depot's among them), and the web needs a server function. Considered again and dropped by the owner, 2026-12-27. |
| D | Rewrite the URL as `[short](url)` when pasted | Changes the text, makes it longer to edit, and misses existing notes. |

## The design

| In the note's text | Shown as |
|---|---|
| `https://www.homedepot.com/p/DEWALT-20V-Drill/305691122?source=search` | `homedepot.com/p/DEWALT-20V-Dri…` |
| `https://www.youtube.com/watch?v=dQw4w9WgXcQ` | `youtube.com/watch?v=dQw4w9WgXcQ` |
| `https://example.com/` | `example.com` |
| `[drill press](https://…)` | `drill press`, as today |

- **The label:** drop `http(s)://`, a leading `www.`, any user name before the site, and a lone trailing `/`. If more than 32 characters remain, keep the first 30 and add `…`. Text after `?` counts like the rest, since it can be all that tells two links apart.
- **The site is never cut**, even past 30 characters, so a lookalike such as `homedepot.com.example.net` can't pass for the real one.
- **Where:** formatted note text, checklist items (open and checked) and home cards.
- **Tapping** opens the full original address, as today.
- **Editing** shows the full URL, in the raw text and in an open checklist item.
- **Left alone:** URLs in code, email addresses, images, and an address that can't be read as a URL. A card still shows a named link as its raw `[name](url)`.

## Left to the builder

One pure function makes the label, shared by the Markdown view and the card. How it hooks into the Markdown package's link parsing is the plan's choice, as long as what counts as a link doesn't change.

## Tests

- The label: each table row, a long site, a user name before the site, a cut inside the text after `?`, and an unreadable address.
- The note: a short label opens the full URL; code and named links are unchanged; a checklist item shows the short label, and the full URL once opened for editing.
- The card: a bare URL is shortened, a named link isn't.
- Opening a note with links saves nothing.

# Home: preview cards and collapsible folders (design)

Approved by the owner 2026-12-23, after the Keep import. Display only: no data, sync or rules changes.

## Why

Folders open to rows of titles, and many imported notes are untitled, so the owner can't tell what's inside without opening them. They want Keep-like cards with a preview, and folders they can collapse to scan quickly.

## Approaches

| | Approach | Trade-off |
|---|---|---|
| **A** | **Cards and collapsible folder sections now; bottom tabs in Stage 4** | **Chosen.** Until shopping lists exist every page is a note, so tabs now would show the same thing twice. |
| B | Full tab structure now (Everything, Notes, Lists, Recipes) | Two of the tabs would sit empty until Stage 4 and round 2. |
| C | Keep separate folder screens, only turn rows into cards | Doesn't give the collapse-to-scan the owner asked for. |

Keep's staggered grid was ruled out by the owner: cards are all the same size.

## The design

**Home** is one scrolling screen of folder sections, in folder order, Unfiled last. It replaces the separate folder screen (`/folder/:id` goes).
- A section heading shows the folder's name and its page count, and ▾/▸ collapses or expands it. Sections start expanded. Which are collapsed is remembered on each device (phone and browser separately), not synced.
- A heading's ⋮ menu: **New note**, **Rename**, **Sort**, **Delete**, **Reorder folders** (Unfiled: New note, Sort). Reorder folders opens today's drag list of folders in a dialog. *(Builder's call: dragging whole sections on a long screen is fiddly.)*
- Search, Trash, New folder and the account menu stay in the top bar. A **New note** button on home makes a note in Unfiled. *(Builder's call.)*

**Cards:** two per row, all the same height, on the phone and the web.
- A titled note: its title in bold, then the first lines of its text. An untitled note: its text from the top, no "Untitled" heading. A note with neither title nor text: "Untitled", muted.
- The preview is plain text: `- [ ]` / `- [x]` lines show as ☐ / ☑, and heading (`#`), bullet (`-`, `*`, `+`) and quote (`>`) marks at the start of a line are dropped. Numbered lists keep their numbers. A checklist's sub-items are indented (added 2026-12-30). Runs of blank lines become one. Text is cut at the card's edge.
- Tap opens the note. In manual sort, long-press and drag a card onto another to move it there, within its section. Other sort modes order the cards as before. Deleting a note is on the note screen. *(Builder's call: no menu on cards, to keep them clean.)*

**Later:** Stage 4 adds the bottom tabs (Everything, Notes, Lists; Lists shows shopping lists only), shopping-list cards (items still to buy) and **Convert to shopping list** for notes. Round 2 adds the Recipes tab (no folders, tag filter).

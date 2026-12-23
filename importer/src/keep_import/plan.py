"""Plans the import: which notes come in, their bodies, IDs and order, and what is dropped.

Nothing here touches Firestore.
"""

import re
from collections import defaultdict
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta

from keep_import.keep import KeepNote, Unreadable

_EPOCH = datetime(1970, 1, 1, tzinfo=UTC)

# Lines that display differently in the app's formatted view than they read in Keep.
# List markers aren't here: a Keep line starting with "- " or "1. " was meant as a list.
_LOOKALIKES = [
    re.compile(r"^\s{0,3}#{1,6}(\s|$)"),  # heading
    re.compile(r"^\s{0,3}>"),  # blockquote
    re.compile(r"^\s{0,3}([-*_=])(\s*\1){2,}\s*$"),  # rule or setext underline
    re.compile(r"\*\*?\S(.*?\S)?\*\*?"),  # *emphasis* or **strong**
    re.compile(r"(?<!\w)__?\S(.*?\S)?__?(?!\w)"),  # _emphasis_, not snake_case_words
    re.compile(r"`[^`]+`"),  # code
    re.compile(r"\[[^\]]*\]\([^)]*\)"),  # link
]
_INDENTED_CODE = re.compile(r"^( {4}|\t)")
_LIST_ITEM = re.compile(r"^\s*([-*+]|\d+[.)])\s")


@dataclass(frozen=True)
class PlannedNote:
    doc_id: str
    source: str
    title: str
    body: str
    created: datetime
    edited: datetime
    pinned: bool
    dropped: dict[str, int]
    lookalikes: list[str]


@dataclass(frozen=True)
class Skipped:
    source: str
    title: str
    reason: str


@dataclass(frozen=True)
class ImportPlan:
    found: int
    archived: int
    trashed: int
    notes: list[PlannedNote]
    skipped: list[Skipped]
    unreadable: list[Unreadable]


def _one_line(text: str) -> str:
    return " ".join(text.replace("\r\n", "\n").replace("\r", "\n").split("\n"))


def note_body(note: KeepNote) -> str:
    if note.items is not None:
        return "\n".join(
            f"- [{'x' if item.checked else ' '}] {_one_line(item.text)}"
            for item in note.items
            if item.text.strip()
        )
    return (note.text or "").replace("\r\n", "\n")


def _lines(note: KeepNote) -> list[str]:
    if note.items is not None:
        return [_one_line(item.text) for item in note.items if item.text.strip()]
    return (note.text or "").replace("\r\n", "\n").split("\n")


def _looks_like_markdown(line: str) -> bool:
    if _INDENTED_CODE.match(line) and not _LIST_ITEM.match(line):
        return True
    return any(pattern.search(line) for pattern in _LOOKALIKES)


def markdown_lookalikes(note: KeepNote) -> list[str]:
    return [line.strip() for line in _lines(note) if _looks_like_markdown(line)]


def dropped(note: KeepNote) -> dict[str, int]:
    counts: dict[str, int] = defaultdict(int)
    for mimetype in note.attachment_types:
        if mimetype.startswith("image/"):
            counts["image"] += 1
        elif mimetype.startswith("audio/"):
            counts["audio"] += 1
        else:
            counts["other attachment"] += 1
    if note.link_previews:
        counts["link preview"] = note.link_previews
    if note.color != "DEFAULT":
        counts["colour"] = 1
    if note.sharees:
        counts["sharing"] = 1
    if note.labels:
        counts["label"] = note.labels
    return dict(counts)


def note_doc_id(uid: str, created_usec: int) -> str:
    return f"keep-{uid}-{created_usec}"


def usec_to_datetime(usec: int) -> datetime:
    # Integer arithmetic keeps every microsecond (a float timestamp would round them).
    return _EPOCH + timedelta(microseconds=usec)


def plan_import(notes: list[KeepNote], unreadable: list[Unreadable], uid: str) -> ImportPlan:
    trashed = sum(1 for n in notes if n.trashed)
    archived = sum(1 for n in notes if n.archived and not n.trashed)
    active = [n for n in notes if not n.archived and not n.trashed]

    skipped: list[Skipped] = []
    keyed: dict[int, list[KeepNote]] = defaultdict(list)
    for n in active:
        if n.created_usec is None:
            skipped.append(Skipped(n.source, n.title, "no creation time"))
        elif not n.title.strip() and not note_body(n).strip():
            skipped.append(Skipped(n.source, n.title, "empty after dropping attachments"))
        else:
            keyed[n.created_usec].append(n)

    planned: list[PlannedNote] = []
    for created_usec, group in keyed.items():
        if len(group) > 1:
            for n in group:
                others = ", ".join(o.source for o in group if o is not n)
                skipped.append(Skipped(n.source, n.title, f"same creation time as {others}"))
            continue
        n = group[0]
        created = usec_to_datetime(created_usec)
        planned.append(
            PlannedNote(
                doc_id=note_doc_id(uid, created_usec),
                source=n.source,
                title=n.title,
                body=note_body(n),
                created=created,
                edited=usec_to_datetime(n.edited_usec) if n.edited_usec is not None else created,
                pinned=n.pinned,
                dropped=dropped(n),
                lookalikes=markdown_lookalikes(n),
            )
        )

    # As Keep shows them: pinned first, then most recently edited first.
    planned.sort(key=lambda p: p.doc_id)
    planned.sort(key=lambda p: (not p.pinned, -p.edited.timestamp()))
    return ImportPlan(
        found=len(notes),
        archived=archived,
        trashed=trashed,
        notes=planned,
        skipped=skipped,
        unreadable=unreadable,
    )

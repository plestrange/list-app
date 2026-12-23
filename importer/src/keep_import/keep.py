"""Reads Google Keep notes from the Keep folder of a Takeout export.

Each note is one JSON file. The folder also holds an HTML copy of each note, attachments
and Labels.txt; only *.json files are read.
"""

import json
from dataclasses import dataclass
from pathlib import Path
from typing import Any


@dataclass(frozen=True)
class ChecklistItem:
    text: str
    checked: bool


@dataclass(frozen=True)
class KeepNote:
    source: str
    title: str
    text: str | None
    items: tuple[ChecklistItem, ...] | None
    created_usec: int | None
    edited_usec: int | None
    pinned: bool
    archived: bool
    trashed: bool
    attachment_types: tuple[str, ...]
    link_previews: int
    color: str
    sharees: int
    labels: int


@dataclass(frozen=True)
class Unreadable:
    source: str
    reason: str


class NotAKeepNote(Exception):
    pass


def _int_or_none(value: Any) -> int | None:
    return value if isinstance(value, int) and not isinstance(value, bool) else None


def _list(value: Any) -> list[Any]:
    return value if isinstance(value, list) else []


def read_note(path: Path) -> KeepNote:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError) as e:
        raise NotAKeepNote(f"can't read it as JSON ({type(e).__name__})") from e
    if not isinstance(data, dict):
        raise NotAKeepNote("not a Keep note (not a JSON object)")
    if not isinstance(data.get("isTrashed"), bool) or not isinstance(data.get("isArchived"), bool):
        raise NotAKeepNote("not a Keep note (no isTrashed/isArchived)")

    items: tuple[ChecklistItem, ...] | None = None
    text: str | None = None
    if isinstance(data.get("listContent"), list):
        items = tuple(
            ChecklistItem(str(item.get("text") or ""), item.get("isChecked") is True)
            for item in data["listContent"]
            if isinstance(item, dict)
        )
    elif isinstance(data.get("textContent"), str):
        text = data["textContent"]

    title = data.get("title")
    color = data.get("color")
    return KeepNote(
        source=path.name,
        title=title if isinstance(title, str) else "",
        text=text,
        items=items,
        created_usec=_int_or_none(data.get("createdTimestampUsec")),
        edited_usec=_int_or_none(data.get("userEditedTimestampUsec")),
        pinned=data.get("isPinned") is True,
        archived=data["isArchived"],
        trashed=data["isTrashed"],
        attachment_types=tuple(
            str(a.get("mimetype") or "")
            for a in _list(data.get("attachments"))
            if isinstance(a, dict)
        ),
        link_previews=len(_list(data.get("annotations"))),
        color=color if isinstance(color, str) else "DEFAULT",
        sharees=len(_list(data.get("sharees"))),
        labels=len(_list(data.get("labels"))),
    )


def load_folder(folder: Path) -> tuple[list[KeepNote], list[Unreadable]]:
    notes: list[KeepNote] = []
    unreadable: list[Unreadable] = []
    for path in sorted(folder.glob("*.json")):
        try:
            notes.append(read_note(path))
        except NotAKeepNote as e:
            unreadable.append(Unreadable(path.name, str(e)))
    return notes, unreadable

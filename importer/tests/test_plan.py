from dataclasses import replace
from datetime import UTC, datetime

from keep_import.keep import ChecklistItem, KeepNote, Unreadable
from keep_import.plan import (
    dropped,
    markdown_lookalikes,
    note_body,
    note_doc_id,
    plan_import,
    usec_to_datetime,
)

BASE = KeepNote(
    source="n.json",
    title="Title",
    text="text",
    items=None,
    created_usec=1_700_000_000_000_000,
    edited_usec=1_700_000_100_000_000,
    pinned=False,
    archived=False,
    trashed=False,
    attachment_types=(),
    link_previews=0,
    color="DEFAULT",
    sharees=0,
    labels=0,
)


def note(**changes: object) -> KeepNote:
    return replace(BASE, **changes)  # type: ignore[arg-type]


def test_text_body_as_written() -> None:
    assert note_body(note(text="# Soup\n*hot*\r\nline")) == "# Soup\n*hot*\nline"


def test_checklist_body() -> None:
    items = (ChecklistItem("milk", False), ChecklistItem("  ", False), ChecklistItem("eggs", True))
    assert note_body(note(text=None, items=items)) == "- [ ] milk\n- [x] eggs"


def test_checklist_item_line_break_becomes_space() -> None:
    items = (ChecklistItem("two\r\nlines", False),)
    assert note_body(note(text=None, items=items)) == "- [ ] two lines"


def test_no_text_no_items_is_empty_body() -> None:
    assert note_body(note(text=None)) == ""


def test_lookalikes_flags_heading_emphasis_quote_rule_code_link_not_lists() -> None:
    flagged = ["# Soup", "*hot*", "> q", "---", "    code", "[a](b)", "`x`", "__bold__"]
    plain = ["- milk", "1. eggs", "plain text", "5 * 3", "file_name_here", "#hashtag"]
    found = markdown_lookalikes(note(text="\n".join(flagged + plain)))
    assert found == [line.strip() for line in flagged]


def test_lookalikes_checks_checklist_items() -> None:
    items = (ChecklistItem("*best* brand", False), ChecklistItem("milk", False))
    assert markdown_lookalikes(note(text=None, items=items)) == ["*best* brand"]


def test_dropped_counts() -> None:
    busy = note(
        attachment_types=("image/png", "image/jpeg", "audio/3gp"),
        link_previews=1,
        color="RED",
        sharees=1,
        labels=2,
    )
    assert dropped(busy) == {
        "image": 2,
        "audio": 1,
        "link preview": 1,
        "colour": 1,
        "sharing": 1,
        "label": 2,
    }
    assert dropped(note(attachment_types=("application/pdf",))) == {"other attachment": 1}
    assert dropped(BASE) == {}


def test_usec_to_datetime_keeps_microseconds_utc() -> None:
    assert usec_to_datetime(1700000000123456) == datetime(
        2023, 11, 14, 22, 13, 20, 123456, tzinfo=UTC
    )


def test_note_doc_id() -> None:
    assert note_doc_id("u1", 1700000000123456) == "keep-u1-1700000000123456"


def test_plan_filters_and_counts() -> None:
    notes = [
        note(source="a.json", archived=True, created_usec=1),
        note(source="t.json", trashed=True, created_usec=2),
        note(source="b.json", archived=True, trashed=True, created_usec=3),
        note(source="c.json", created_usec=4),
        note(source="d.json", created_usec=5),
    ]
    bad = [Unreadable("x.json", "not a Keep note")]
    plan = plan_import(notes, bad, "u1")
    assert (plan.found, plan.archived, plan.trashed) == (5, 1, 2)
    assert sorted(n.source for n in plan.notes) == ["c.json", "d.json"]
    assert plan.unreadable == bad


def test_plan_skips() -> None:
    notes = [
        note(source="nocreate.json", created_usec=None),
        note(source="image.json", title=" ", text=None, attachment_types=("image/png",)),
        note(source="titleonly.json", title="Only a title", text=None, created_usec=10),
        note(source="dup1.json", created_usec=20),
        note(source="dup2.json", created_usec=20),
    ]
    plan = plan_import(notes, [], "u1")
    reasons = {s.source: s.reason for s in plan.skipped}
    assert reasons == {
        "nocreate.json": "no creation time",
        "image.json": "empty after dropping attachments",
        "dup1.json": "same creation time as dup2.json",
        "dup2.json": "same creation time as dup1.json",
    }
    assert [(n.source, n.body) for n in plan.notes] == [("titleonly.json", "")]


def test_plan_order_and_edit_fallback() -> None:
    notes = [
        note(source="old.json", created_usec=100, edited_usec=200),
        note(source="pinned.json", created_usec=50, edited_usec=60, pinned=True),
        note(source="new.json", created_usec=300, edited_usec=900),
        note(source="noedit.json", created_usec=500, edited_usec=None),
    ]
    plan = plan_import(notes, [], "u1")
    assert [n.source for n in plan.notes] == ["pinned.json", "new.json", "noedit.json", "old.json"]
    noedit = next(n for n in plan.notes if n.source == "noedit.json")
    assert noedit.edited == noedit.created == usec_to_datetime(500)
    assert noedit.doc_id == "keep-u1-500"


def test_planned_note_carries_drops_and_lookalikes() -> None:
    plan = plan_import([note(text="# Head", color="RED")], [], "u1")
    planned = plan.notes[0]
    assert planned.title == "Title"
    assert planned.dropped == {"colour": 1}
    assert planned.lookalikes == ["# Head"]

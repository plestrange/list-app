import shutil
from pathlib import Path

from keep_import.keep import ChecklistItem, load_folder, read_note


def test_reads_text_note(fixtures: Path) -> None:
    note = read_note(fixtures / "text_note.json")
    assert note.source == "text_note.json"
    assert note.title == "Workbench"
    assert note.text == "Plane the boards\nGlue up Saturday"
    assert note.items is None
    assert note.created_usec == 1700000000123456
    assert note.edited_usec == 1700000500000000
    assert note.pinned is True
    assert note.archived is False
    assert note.trashed is False
    assert note.attachment_types == ("image/png", "audio/3gp")
    assert note.link_previews == 1
    assert note.color == "YELLOW"
    assert note.sharees == 1
    assert note.labels == 2


def test_reads_checklist(fixtures: Path) -> None:
    note = read_note(fixtures / "checklist.json")
    assert note.items == (ChecklistItem("milk", False), ChecklistItem("eggs", True))
    assert note.text is None


def test_missing_optional_fields_default(fixtures: Path) -> None:
    note = read_note(fixtures / "minimal.json")
    assert note.title == "Bare"
    assert note.text is None
    assert note.items is None
    assert note.created_usec is None
    assert note.edited_usec is None
    assert note.pinned is False
    assert note.color == "DEFAULT"
    assert note.attachment_types == ()
    assert (note.link_previews, note.sharees, note.labels) == (0, 0, 0)


def test_load_folder_ignores_non_json_and_lists_unreadable(fixtures: Path, tmp_path: Path) -> None:
    shutil.copy(fixtures / "text_note.json", tmp_path / "note.json")
    (tmp_path / "Labels.txt").write_text("Shop\n")
    (tmp_path / "note.html").write_text("<html></html>")
    (tmp_path / "pic.png").write_bytes(b"\x89PNG")
    (tmp_path / "broken.json").write_text("{not json")
    (tmp_path / "other.json").write_text("[]")
    notes, unreadable = load_folder(tmp_path)
    assert [n.source for n in notes] == ["note.json"]
    assert [u.source for u in unreadable] == ["broken.json", "other.json"]
    assert all(u.reason for u in unreadable)

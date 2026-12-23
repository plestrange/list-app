"""The importer's documents, written as the owner through the real firestore.rules.

The importer itself writes with admin access, which skips the rules; these tests are what
stop its documents drifting from what the rules (and so the app's later saves) accept.
"""

from datetime import UTC, datetime

import pytest
from emulator import add_member, clear, rest_create, rest_update

from keep_import.plan import PlannedNote
from keep_import.write import folder_doc, folder_id, new_save_id, note_doc

pytestmark = pytest.mark.emulator

UID = "owner1"
NOW = datetime(2026, 12, 23, 12, 0, 0, 123456, tzinfo=UTC)
PLANNED = PlannedNote(
    doc_id=f"keep-{UID}-1700000000123456",
    source="n.json",
    title="Workbench",
    body="Plane the boards\nGlue up Saturday",
    created=datetime(2023, 11, 14, 22, 13, 20, 123456, tzinfo=UTC),
    edited=datetime(2023, 11, 14, 22, 21, 40, tzinfo=UTC),
    pinned=False,
    dropped={},
    lookalikes=[],
)


@pytest.fixture(autouse=True)
def _fresh() -> None:
    clear()
    add_member(UID)


def _create_note(save_id: str) -> None:
    doc = note_doc(UID, PLANNED, folder_id(UID), 1024.0, save_id)
    response = rest_create(UID, "pages", PLANNED.doc_id, doc)
    assert response.status_code == 200, response.text


def test_owner_can_create_imported_folder() -> None:
    response = rest_create(UID, "folders", folder_id(UID), folder_doc(UID, 1024.0, NOW))
    assert response.status_code == 200, response.text


def test_owner_can_create_imported_note() -> None:
    _create_note(new_save_id())


def test_app_save_and_title_change_work_on_imported_note() -> None:
    old = new_save_id()
    _create_note(old)
    new = new_save_id()
    save = rest_update(
        UID,
        "pages",
        PLANNED.doc_id,
        {
            "body": "Edited in the app",
            "baseSaveId": old,
            "saveId": new,
            "lastSaveBy": {UID: new},
            "updatedAt": NOW,
        },
        ["body", "baseSaveId", "saveId", f"lastSaveBy.{UID}", "updatedAt"],
    )
    assert save.status_code == 200, save.text
    title = rest_update(
        UID, "pages", PLANNED.doc_id, {"title": "Bench", "updatedAt": NOW}, ["title", "updatedAt"]
    )
    assert title.status_code == 200, title.text


def test_extra_field_is_refused() -> None:
    doc = note_doc(UID, PLANNED, folder_id(UID), 1024.0, new_save_id()) | {"keepId": "x"}
    response = rest_create(UID, "pages", PLANNED.doc_id, doc)
    assert response.status_code == 403, response.text

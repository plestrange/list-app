"""import_notes against the emulator with admin access, as the real run does."""

from collections.abc import Iterator
from datetime import UTC, datetime
from typing import Any

import pytest
from emulator import add_member, admin_client, clear
from google.cloud import firestore

from keep_import.plan import ImportPlan, PlannedNote
from keep_import.write import folder_id, import_notes

pytestmark = pytest.mark.emulator

UID = "owner1"
NOTE_KEYS = {
    "kind",
    "title",
    "ownerUid",
    "body",
    "saveId",
    "baseSaveId",
    "lastSaveBy",
    "sharedWith",
    "newFor",
    "folderPos",
    "createdAt",
    "updatedAt",
}
FOLDER_KEYS = {"ownerUid", "name", "position", "sortMode", "createdAt", "updatedAt"}


def planned(n: int) -> PlannedNote:
    return PlannedNote(
        doc_id=f"keep-{UID}-{n}",
        source=f"{n}.json",
        title=f"Note {n}",
        body=f"body {n}",
        created=datetime(2024, 1, n, 8, 0, 0, 123456, tzinfo=UTC),
        edited=datetime(2024, 2, n, 9, 30, 0, 654321, tzinfo=UTC),
        pinned=False,
        dropped={},
        lookalikes=[],
    )


PLAN = ImportPlan(
    found=3,
    archived=0,
    trashed=0,
    notes=[planned(3), planned(2), planned(1)],
    skipped=[],
    unreadable=[],
)


@pytest.fixture
def db() -> Iterator[firestore.Client]:
    clear()
    add_member(UID)
    yield admin_client()


def pages(db: firestore.Client) -> dict[str, dict[str, Any]]:
    return {
        d.id: d.to_dict() or {}
        for d in db.collection("pages")
        .where(filter=firestore.FieldFilter("ownerUid", "==", UID))
        .get()
    }


def folder(db: firestore.Client) -> dict[str, Any] | None:
    return db.collection("folders").document(folder_id(UID)).get().to_dict()


def run(db: firestore.Client, dry_run: bool = False) -> Any:
    return import_notes(db, UID, PLAN, dry_run=dry_run)


def test_first_run_creates_folder_and_notes_in_order(db: firestore.Client) -> None:
    db.collection("folders").document("mine").set(
        {"ownerUid": UID, "name": "Ideas", "position": 3072.0, "sortMode": "manual"}
    )
    result = run(db)
    assert result.folder_created
    assert [n.doc_id for n in result.imported] == [n.doc_id for n in PLAN.notes]
    made = folder(db)
    assert made is not None
    assert set(made) == FOLDER_KEYS
    assert (made["name"], made["position"], made["sortMode"], made["ownerUid"]) == (
        "Imported",
        4096.0,
        "manual",
        UID,
    )
    docs = pages(db)
    for position, note in zip([1024.0, 2048.0, 3072.0], PLAN.notes, strict=True):
        doc = docs[note.doc_id]
        assert set(doc) == NOTE_KEYS
        assert doc["folderPos"] == {UID: {"folderId": folder_id(UID), "position": position}}
        assert doc["kind"] == "note"
        assert (doc["title"], doc["body"]) == (note.title, note.body)
        assert doc["baseSaveId"] == doc["saveId"]
        assert doc["lastSaveBy"] == {UID: doc["saveId"]}
        assert (doc["sharedWith"], doc["newFor"]) == ([], [])
        assert doc["createdAt"] == note.created
        assert doc["updatedAt"] == note.edited


def test_dry_run_writes_nothing_but_reports(db: firestore.Client) -> None:
    result = run(db, dry_run=True)
    assert result.folder_created
    assert len(result.imported) == 3
    assert result.already == []
    assert folder(db) is None
    assert pages(db) == {}


def test_rerun_changes_nothing(db: firestore.Client) -> None:
    run(db)
    before = pages(db), folder(db)
    result = run(db)
    assert result.imported == []
    assert [n.doc_id for n in result.already] == [n.doc_id for n in PLAN.notes]
    assert not result.folder_created
    assert (pages(db), folder(db)) == before


def test_rerun_leaves_edited_trashed_and_moved_notes(db: firestore.Client) -> None:
    run(db)
    ref = db.collection("pages")
    ref.document(f"keep-{UID}-1").update({"body": "edited in the app"})
    ref.document(f"keep-{UID}-2").update({"deletedAt": datetime(2026, 1, 1, tzinfo=UTC)})
    ref.document(f"keep-{UID}-3").update(
        {f"folderPos.{UID}": {"folderId": "other", "position": 1.0}}
    )
    before = pages(db)
    result = run(db)
    assert result.imported == []
    assert pages(db) == before


def test_rerun_restores_purged_note_after_last(db: firestore.Client) -> None:
    run(db)
    db.collection("pages").document(f"keep-{UID}-2").delete()
    result = run(db)
    assert [n.doc_id for n in result.imported] == [f"keep-{UID}-2"]
    assert pages(db)[f"keep-{UID}-2"]["folderPos"][UID]["position"] == 4096.0


def test_renamed_folder_is_reused(db: firestore.Client) -> None:
    run(db)
    db.collection("folders").document(folder_id(UID)).update({"name": "Old Keep"})
    result = run(db)
    assert not result.folder_created
    assert result.imported == []
    assert [d.id for d in db.collection("folders").get()] == [folder_id(UID)]
    made = folder(db)
    assert made is not None and made["name"] == "Old Keep"


def test_deleted_folder_not_recreated_empty(db: firestore.Client) -> None:
    run(db)
    # What the app's folder delete does: the folder goes, its notes move to Unfiled.
    db.collection("folders").document(folder_id(UID)).delete()
    for doc_id in pages(db):
        db.collection("pages").document(doc_id).update({f"folderPos.{UID}.folderId": None})
    before = pages(db)
    result = run(db)
    assert not result.folder_created
    assert folder(db) is None
    assert pages(db) == before

    db.collection("pages").document(f"keep-{UID}-1").delete()
    result = run(db)
    assert result.folder_created
    made = folder(db)
    assert made is not None and made["name"] == "Imported"
    assert [n.doc_id for n in result.imported] == [f"keep-{UID}-1"]
    in_folder = [
        doc_id
        for doc_id, doc in pages(db).items()
        if doc["folderPos"][UID]["folderId"] == folder_id(UID)
    ]
    assert in_folder == [f"keep-{UID}-1"]

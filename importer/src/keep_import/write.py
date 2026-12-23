"""Writes the planned notes, and the Imported folder, to Firestore with admin access.

Admin access skips the security rules, so every document here must be exactly what the
app writes (createNoteWithAck and createFolder): the rules accept only their own keys, and
an extra one would make every later save of the note fail. tests/test_rules_shape.py checks
these documents against the real rules.
"""

import secrets
import string
from collections.abc import Callable
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Any

from google.api_core.exceptions import Conflict
from google.cloud import firestore

from keep_import.plan import ImportPlan, PlannedNote

FOLDER_NAME = "Imported"
POSITION_GAP = 1024.0  # app/lib/data/positions.dart positionGap
_ID_CHARS = string.ascii_letters + string.digits


def folder_id(uid: str) -> str:
    return f"imported-{uid}"


def new_save_id() -> str:
    """20 random characters, like a Firestore auto ID (the app's saveIds are those)."""
    return "".join(secrets.choice(_ID_CHARS) for _ in range(20))


def folder_doc(uid: str, position: float, now: datetime) -> dict[str, Any]:
    return {
        "ownerUid": uid,
        "name": FOLDER_NAME,
        "position": position,
        "sortMode": "manual",
        "createdAt": now,
        "updatedAt": now,
    }


def note_doc(
    uid: str, note: PlannedNote, folder: str, position: float, save_id: str
) -> dict[str, Any]:
    return {
        "kind": "note",
        "title": note.title,
        "ownerUid": uid,
        "body": note.body,
        "saveId": save_id,
        "baseSaveId": save_id,
        "lastSaveBy": {uid: save_id},
        "sharedWith": [],
        "newFor": [],
        "folderPos": {uid: {"folderId": folder, "position": position}},
        "createdAt": note.created,
        "updatedAt": note.edited,
    }


@dataclass
class WriteResult:
    imported: list[PlannedNote]
    already: list[PlannedNote]
    folder_created: bool


def _utc_now() -> datetime:
    return datetime.now(UTC)


def _owned(db: firestore.Client, collection: str, uid: str) -> dict[str, dict[str, Any]]:
    query = db.collection(collection).where(filter=firestore.FieldFilter("ownerUid", "==", uid))
    return {snap.id: snap.to_dict() or {} for snap in query.get()}


def import_notes(
    db: firestore.Client,
    uid: str,
    plan: ImportPlan,
    *,
    dry_run: bool,
    save_ids: Callable[[], str] = new_save_id,
    now: Callable[[], datetime] = _utc_now,
) -> WriteResult:
    fid = folder_id(uid)
    pages = _owned(db, "pages", uid)
    new_notes = [n for n in plan.notes if n.doc_id not in pages]

    # Made only when a note is about to go in it: deleting a folder in the app moves its
    # notes to Unfiled, and those count as already imported, so no empty folder comes back.
    folder_ref = db.collection("folders").document(fid)
    folder_created = False
    if new_notes and not folder_ref.get().exists:
        positions = [
            p
            for data in _owned(db, "folders", uid).values()
            if isinstance(p := data.get("position"), (int, float))
        ]
        position = max(positions) + POSITION_GAP if positions else POSITION_GAP
        if not dry_run:
            folder_ref.create(folder_doc(uid, position, now()))
        folder_created = True

    last = 0.0
    for page in pages.values():
        placement = (page.get("folderPos") or {}).get(uid)
        if isinstance(placement, dict) and placement.get("folderId") == fid:
            stored = placement.get("position")
            if isinstance(stored, (int, float)):
                last = max(last, float(stored))

    imported: list[PlannedNote] = []
    already = [n for n in plan.notes if n.doc_id in pages]
    for note in new_notes:
        position = last + POSITION_GAP
        if not dry_run:
            try:
                db.collection("pages").document(note.doc_id).create(
                    note_doc(uid, note, fid, position, save_ids())
                )
            except Conflict:  # made since the read above
                already.append(note)
                continue
        last = position
        imported.append(note)
    already.sort(key=plan.notes.index)
    return WriteResult(imported=imported, already=already, folder_created=folder_created)

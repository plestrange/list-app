"""Helpers for tests against the Firestore emulator (project demo-lists).

Two ways in: admin_client() skips the rules, as the importer does; rest_create/rest_update
write as a signed-in user through the real firestore.rules, as the app does.
"""

import base64
import json
import os
import time
from datetime import UTC, datetime
from typing import Any

import pytest
import requests
from google.cloud import firestore

PROJECT = "demo-lists"


def emulator_host() -> str:
    host = os.environ.get("FIRESTORE_EMULATOR_HOST")
    if not host:
        pytest.fail("FIRESTORE_EMULATOR_HOST is unset: run under `firebase emulators:exec`")
    return host


def _docs_url() -> str:
    return f"http://{emulator_host()}/v1/projects/{PROJECT}/databases/(default)/documents"


def clear() -> None:
    url = f"http://{emulator_host()}/emulator/v1/projects/{PROJECT}/databases/(default)/documents"
    requests.delete(url, timeout=10).raise_for_status()


def admin_client() -> firestore.Client:
    emulator_host()
    return firestore.Client(project=PROJECT)


def add_member(uid: str) -> None:
    admin_client().collection("members").document(uid).set({"name": "Owner", "householdId": "home"})


def _b64(data: dict[str, Any]) -> str:
    return base64.urlsafe_b64encode(json.dumps(data).encode()).decode().rstrip("=")


def owner_token(uid: str) -> str:
    """An unsigned ID token; the emulator accepts these."""
    now = int(time.time())
    payload = {
        "iss": f"https://securetoken.google.com/{PROJECT}",
        "aud": PROJECT,
        "sub": uid,
        "user_id": uid,
        "iat": now,
        "exp": now + 3600,
        "auth_time": now,
        "firebase": {"sign_in_provider": "google.com", "identities": {}},
    }
    return f"{_b64({'alg': 'none', 'kid': 'fakekid', 'typ': 'JWT'})}.{_b64(payload)}."


def to_rest(value: object) -> dict[str, object]:
    if value is None:
        return {"nullValue": None}
    if isinstance(value, bool):
        return {"booleanValue": value}
    if isinstance(value, int):
        return {"integerValue": str(value)}
    if isinstance(value, float):
        return {"doubleValue": value}
    if isinstance(value, str):
        return {"stringValue": value}
    if isinstance(value, datetime):
        assert value.tzinfo is not None
        return {"timestampValue": value.astimezone(UTC).isoformat().replace("+00:00", "Z")}
    if isinstance(value, dict):
        return {"mapValue": {"fields": {k: to_rest(v) for k, v in value.items()}}}
    if isinstance(value, list):
        return {"arrayValue": {"values": [to_rest(v) for v in value]}}
    raise TypeError(f"no REST encoding for {type(value).__name__}")


def _headers(uid: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {owner_token(uid)}"}


def rest_create(
    uid: str, collection: str, doc_id: str, fields: dict[str, Any]
) -> requests.Response:
    return requests.post(
        f"{_docs_url()}/{collection}",
        params={"documentId": doc_id},
        json={"fields": {k: to_rest(v) for k, v in fields.items()}},
        headers=_headers(uid),
        timeout=10,
    )


def rest_update(
    uid: str, collection: str, doc_id: str, fields: dict[str, Any], mask: list[str]
) -> requests.Response:
    return requests.patch(
        f"{_docs_url()}/{collection}/{doc_id}",
        params=[("updateMask.fieldPaths", path) for path in mask]
        + [("currentDocument.exists", "true")],
        json={"fields": {k: to_rest(v) for k, v in fields.items()}},
        headers=_headers(uid),
        timeout=10,
    )

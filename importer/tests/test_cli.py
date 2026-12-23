"""The command's checks and messages; Firebase calls are replaced at keep_import.cli."""

import shutil
from pathlib import Path
from typing import Any

import pytest
from google.auth.exceptions import DefaultCredentialsError

from keep_import import cli
from keep_import.write import WriteResult


@pytest.fixture
def keep(fixtures: Path, tmp_path: Path) -> Path:
    shutil.copy(fixtures / "checklist.json", tmp_path / "checklist.json")
    return tmp_path


@pytest.fixture
def calls(monkeypatch: pytest.MonkeyPatch) -> dict[str, Any]:
    seen: dict[str, Any] = {}
    monkeypatch.setattr(cli, "connect", lambda project: seen.setdefault("project", project))
    monkeypatch.setattr(cli, "lookup_uid", lambda email: "u1")
    monkeypatch.setattr(cli, "is_member", lambda db, uid: True)

    def fake_import(db: object, uid: str, plan: Any, *, dry_run: bool) -> WriteResult:
        seen["dry_run"] = dry_run
        return WriteResult(imported=list(plan.notes), already=[], folder_created=True)

    monkeypatch.setattr(cli, "import_notes", fake_import)
    return seen


def args(folder: Path, *extra: str) -> list[str]:
    return ["--project", "lists-test", "--email", "me@example.com", *extra, str(folder)]


def test_missing_folder_exits_2(
    calls: dict[str, Any], tmp_path: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    missing = tmp_path / "nope"
    assert cli.main(args(missing)) == 2
    assert capsys.readouterr().err.strip() == f"No such folder: {missing}"
    assert "project" not in calls


def test_unknown_email_message(
    calls: dict[str, Any],
    keep: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    monkeypatch.setattr(cli, "lookup_uid", lambda email: None)
    assert cli.main(args(keep)) == 2
    assert capsys.readouterr().err.strip() == "No account with email me@example.com in lists-test."


def test_non_member_refused(
    calls: dict[str, Any],
    keep: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    monkeypatch.setattr(cli, "is_member", lambda db, uid: False)
    assert cli.main(args(keep)) == 2
    assert capsys.readouterr().err.strip() == "That account isn't a member: members/u1 is missing."
    assert "dry_run" not in calls


def test_no_credentials_message(
    calls: dict[str, Any],
    keep: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    def no_login(project: str) -> None:
        raise DefaultCredentialsError("Your default credentials were not found.")  # type: ignore[no-untyped-call]

    monkeypatch.setattr(cli, "connect", no_login)
    assert cli.main(args(keep)) == 2
    assert (
        capsys.readouterr().err.strip()
        == "No gcloud login found. Run: gcloud auth application-default login"
    )


def test_quota_project_message(
    calls: dict[str, Any],
    keep: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    def needs_quota(email: str) -> str:
        raise RuntimeError(
            "Your application is authenticating by using local Application Default Credentials. "
            "The identitytoolkit.googleapis.com API requires a quota project, which is not set."
        )

    monkeypatch.setattr(cli, "lookup_uid", needs_quota)
    assert cli.main(args(keep)) == 2
    assert (
        capsys.readouterr().err.strip()
        == "Run: gcloud auth application-default set-quota-project lists-test"
    )


def test_dry_run_is_default(
    calls: dict[str, Any], keep: Path, capsys: pytest.CaptureFixture[str]
) -> None:
    assert cli.main(args(keep)) == 0
    assert calls == {"project": "lists-test", "dry_run": True}
    out = capsys.readouterr().out
    assert out.startswith("Found 1 notes: 1 active")
    assert out.rstrip().endswith("Dry run: nothing written. Add --write to import.")

    assert cli.main(args(keep, "--write")) == 0
    assert calls["dry_run"] is False
    assert "Dry run" not in capsys.readouterr().out

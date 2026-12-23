"""keep-import: the command. Reads the Keep folder, checks the account, plans, writes, reports.

Without --write it only reports what it would do.
"""

import argparse
import sys
from pathlib import Path
from typing import Any

import firebase_admin
from firebase_admin import auth, credentials
from firebase_admin import firestore as admin_firestore
from google.auth.exceptions import DefaultCredentialsError

from keep_import.keep import load_folder
from keep_import.plan import plan_import
from keep_import.report import format_report
from keep_import.write import import_notes

# The Firebase calls, at module level so the tests can replace them.


def connect(project: str) -> Any:
    """Admin access with the gcloud login (Application Default Credentials)."""
    firebase_admin.initialize_app(credentials.ApplicationDefault(), {"projectId": project})
    return admin_firestore.client()


def lookup_uid(email: str) -> str | None:
    try:
        return str(auth.get_user_by_email(email).uid)
    except auth.UserNotFoundError:
        return None


def is_member(db: Any, uid: str) -> bool:
    return bool(db.collection("members").document(uid).get().exists)


class _Refused(Exception):
    pass


def _parse(argv: list[str] | None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="keep-import",
        description="Import active Google Keep notes (Takeout) into the Lists app.",
    )
    parser.add_argument("--project", required=True, help="Firebase project ID")
    parser.add_argument("--email", required=True, help="the owner's Google account email")
    parser.add_argument("--write", action="store_true", help="write (default: dry run)")
    parser.add_argument("folder", type=Path, help="the Takeout's Keep folder")
    return parser.parse_args(argv)


def _run(args: argparse.Namespace) -> str:
    if not args.folder.is_dir():
        raise _Refused(f"No such folder: {args.folder}")
    notes, unreadable = load_folder(args.folder)
    db = connect(args.project)
    uid = lookup_uid(args.email)
    if uid is None:
        raise _Refused(f"No account with email {args.email} in {args.project}.")
    if not is_member(db, uid):
        raise _Refused(f"That account isn't a member: members/{uid} is missing.")
    plan = plan_import(notes, unreadable, uid)
    dry_run = not args.write
    result = import_notes(db, uid, plan, dry_run=dry_run)
    return format_report(plan, result, dry_run=dry_run)


def main(argv: list[str] | None = None) -> int:
    args = _parse(argv)
    try:
        print(_run(args))
    except _Refused as e:
        print(e, file=sys.stderr)
        return 2
    except DefaultCredentialsError:
        print("No gcloud login found. Run: gcloud auth application-default login", file=sys.stderr)
        return 2
    except Exception as e:
        if "quota project" not in str(e).lower():
            raise
        print(
            f"Run: gcloud auth application-default set-quota-project {args.project}",
            file=sys.stderr,
        )
        return 2
    return 0

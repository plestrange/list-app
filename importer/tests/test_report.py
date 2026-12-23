from datetime import UTC, datetime

from keep_import.keep import Unreadable
from keep_import.plan import ImportPlan, PlannedNote, Skipped
from keep_import.report import format_report
from keep_import.write import WriteResult


def planned(
    title: str, dropped: dict[str, int] | None = None, lookalikes: list[str] | None = None
) -> PlannedNote:
    when = datetime(2024, 1, 1, tzinfo=UTC)
    return PlannedNote(
        doc_id=f"keep-u-{title}",
        source=f"{title or 'blank'}.json",
        title=title,
        body="",
        created=when,
        edited=when,
        pinned=False,
        dropped=dropped or {},
        lookalikes=lookalikes or [],
    )


GARDEN = planned("Garden plan", dropped={"image": 2, "link preview": 1, "colour": 1})
RECIPES = planned("Recipes", lookalikes=["# Soup"])
PLAIN = planned("Plain")
PLAN = ImportPlan(
    found=10,
    archived=4,
    trashed=1,
    notes=[GARDEN, RECIPES, PLAIN],
    skipped=[Skipped("shed.json", "Shed photo", "empty after dropping attachments")],
    unreadable=[Unreadable("broken.json", "can't read it as JSON (JSONDecodeError)")],
)
RESULT = WriteResult(imported=[GARDEN, RECIPES], already=[PLAIN], folder_created=True)


def test_dry_run_report() -> None:
    report = format_report(PLAN, RESULT, dry_run=True)
    lines = report.splitlines()
    assert lines[0] == "Found 10 notes: 5 active, 4 archived, 1 trashed."
    assert lines[1] == "Would import 2, already in the app 1, skipped 1."
    assert lines[-1] == "Dry run: nothing written. Add --write to import."
    assert '  "Garden plan": 2 images, 1 link preview, colour' in lines
    assert '  "Recipes": # Soup' in lines
    assert "  broken.json: can't read it as JSON (JSONDecodeError)" in lines
    assert '  "Shed photo": empty after dropping attachments' in lines
    headings = [
        "Unreadable files:",
        "Skipped:",
        "Dropped:",
        "Displays differently (Markdown):",
    ]
    assert [line for line in lines if line in headings] == headings
    assert '"Plain"' not in report


def test_written_report() -> None:
    report = format_report(PLAN, RESULT, dry_run=False)
    assert report.splitlines()[1] == "Imported 2, already in the app 1, skipped 1."
    assert "Dry run" not in report


def test_empty_sections_absent() -> None:
    plan = ImportPlan(found=1, archived=0, trashed=0, notes=[PLAIN], skipped=[], unreadable=[])
    result = WriteResult(imported=[PLAIN], already=[], folder_created=False)
    report = format_report(plan, result, dry_run=False)
    assert report.splitlines() == [
        "Found 1 notes: 1 active, 0 archived, 0 trashed.",
        "Imported 1, already in the app 0, skipped 0.",
    ]


def test_untitled_names_source() -> None:
    blank = planned("", dropped={"audio": 1})
    plan = ImportPlan(found=1, archived=0, trashed=0, notes=[blank], skipped=[], unreadable=[])
    report = format_report(plan, WriteResult([blank], [], False), dry_run=False)
    assert "  Untitled (blank.json): 1 audio" in report.splitlines()


def test_lookalikes_capped_at_three() -> None:
    many = planned("Many", lookalikes=["# a", "# b", "# c", "# d", "# e"])
    plan = ImportPlan(found=1, archived=0, trashed=0, notes=[many], skipped=[], unreadable=[])
    lines = format_report(plan, WriteResult([many], [], False), dry_run=False).splitlines()
    assert [line for line in lines if line.startswith('  "Many"')] == [
        '  "Many": # a',
        '  "Many": # b',
        '  "Many": # c',
        '  "Many": … and 2 more',
    ]

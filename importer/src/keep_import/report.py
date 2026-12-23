"""The report printed after a run (or a dry run)."""

from keep_import.plan import ImportPlan, PlannedNote
from keep_import.write import WriteResult

_MAX_LOOKALIKES = 3
# What each dropped thing is called; None means it's shown without a count.
_NAMES: dict[str, tuple[str, str] | None] = {
    "image": ("image", "images"),
    "audio": ("audio", "audio"),
    "other attachment": ("other attachment", "other attachments"),
    "link preview": ("link preview", "link previews"),
    "label": ("label", "labels"),
    "colour": None,
    "sharing": None,
}


def _name(title: str, source: str) -> str:
    return f'"{title.strip()}"' if title.strip() else f"Untitled ({source})"


def _drops(dropped: dict[str, int]) -> str:
    parts = []
    for key, count in dropped.items():
        names = _NAMES.get(key, (key, key))
        parts.append(key if names is None else f"{count} {names[0] if count == 1 else names[1]}")
    return ", ".join(parts)


def _section(heading: str, items: list[str]) -> list[str]:
    return ["", heading, *(f"  {item}" for item in items)] if items else []


def _lookalike_lines(note: PlannedNote) -> list[str]:
    name = _name(note.title, note.source)
    lines = [f"{name}: {line}" for line in note.lookalikes[:_MAX_LOOKALIKES]]
    extra = len(note.lookalikes) - _MAX_LOOKALIKES
    if extra > 0:
        lines.append(f"{name}: … and {extra} more")
    return lines


def format_report(plan: ImportPlan, result: WriteResult, *, dry_run: bool) -> str:
    active = plan.found - plan.archived - plan.trashed
    verb = "Would import" if dry_run else "Imported"
    lines = [
        f"Found {plan.found} notes: {active} active, {plan.archived} archived, "
        f"{plan.trashed} trashed.",
        f"{verb} {len(result.imported)}, already in the app {len(result.already)}, "
        f"skipped {len(plan.skipped)}.",
    ]
    # Drops and lookalikes only for notes coming in now: earlier runs reported the rest.
    lines += _section("Unreadable files:", [f"{u.source}: {u.reason}" for u in plan.unreadable])
    lines += _section("Skipped:", [f"{_name(s.title, s.source)}: {s.reason}" for s in plan.skipped])
    lines += _section(
        "Dropped:",
        [f"{_name(n.title, n.source)}: {_drops(n.dropped)}" for n in result.imported if n.dropped],
    )
    lines += _section(
        "Displays differently (Markdown):",
        [line for n in result.imported for line in _lookalike_lines(n)],
    )
    if dry_run:
        lines += ["", "Dry run: nothing written. Add --write to import."]
    return "\n".join(lines)

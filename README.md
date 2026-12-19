# Lists

A list and notes app for one household's two Android phones, and the web: Google Keep's quick notes and
AnyList's shopping lists in one place, in the look of Dead Bug (the owner's workout app). Notes are
built from text and checklist sections; shopping lists are grouped by aisle, tagged by store
and shared between the two of them, with offline use and sync through Cloud Firestore.

"Lists" is a working name.

## Layout

| Folder | What |
|---|---|
| `app/` | Flutter app for Android and the web |
| `infra/` | Terraform for the GCP / Firebase project |
| `rules-tests/` | Tests for the Firestore security rules (`firestore.rules`), run against the emulator |
| `docs/` | [Design](docs/superpowers/specs/2026-12-18-list-app-design.md), [roadmap](docs/superpowers/plans/2026-12-18-list-app-roadmap.md) and stage plans |

## About

It's a personal project, built around one household's needs. You're welcome to read it, run
it or borrow from it. Issues are welcome; pull requests may not be merged, since the app
follows two people's needs.

To report a vulnerability, see [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE)

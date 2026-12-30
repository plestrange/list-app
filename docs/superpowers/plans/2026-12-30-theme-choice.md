# Theme choice implementation plan

**Goal:** choose Auto, Light or Dark in home's Account menu.
**Spec:** docs/superpowers/specs/2026-12-30-theme-choice-design.md
**Execution:** native, one PR (branch `feat/theme-choice`).

## Task 1: The stored choice

Create `app/lib/theme_choice.dart`; test `app/test/theme_choice_test.dart`.

- `ThemeStore` (`Future<ThemeMode> read()`, `Future<void> write(ThemeMode)`), with `MemoryThemeStore` and `PrefsThemeStore` (key `theme`, the enum's name, no uid). A missing or unknown value reads as `ThemeMode.system`.
- `Future<ThemeMode> readThemeAtStart(ThemeStore)`: `system` if reading throws.
- `themeStoreProvider`, `startThemeProvider` (overridden in `main`), and `themeChoiceProvider` (`Notifier<ThemeMode>`, `pick(ThemeMode)`: at once on screen, then stored; a failed write keeps the choice until restart).

- [ ] Failing tests: round trip; missing and unknown values; a throwing read; a pick is applied and stored; a failed write keeps the pick.
- [ ] Implement.

## Task 2: The app and the menu

Modify `app/lib/main.dart`, `app/lib/home_screen.dart`, `app/test/fake_auth.dart`; test `app/test/theme_choice_test.dart`.

- [ ] Failing tests: the app starts dark from a stored Dark on a light device; Auto follows the device; picking in the menu changes the theme at once, stores it and leaves the menu open; signing out keeps it; the control doesn't overflow at 320 px with double-size text.
- [ ] Implement: the choice is read in `main` before `runApp`; the control is a `SegmentedButton` in its own `PopupMenuEntry`, not a disabled `PopupMenuItem`, which would merge the three buttons for screen readers.
- [ ] `flutter analyze`, `flutter test`, `dart format`; screenshots in `tmp/`, light and dark.
- [ ] Local review loop, then one push and a PR.

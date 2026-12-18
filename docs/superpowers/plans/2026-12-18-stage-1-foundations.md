# Stage 1: Foundations Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An empty, signed-in app in Deadbug's look, installed on the owner's phone through App Distribution, with every CI check, deploy gate and automatic review in place before any feature work.

**Architecture:** Flutter Android app talking to Firebase directly (Auth now, Firestore from stage 2). A new GCP/Firebase project is managed with Terraform. GitHub Actions runs checks on PRs and, on main, deploys Firestore rules and sends a release APK to App Distribution, signing in to Google through Workload Identity Federation (no stored keys).

**Tech Stack:** Flutter/Dart (Riverpod, go_router, firebase_core, firebase_auth, google_sign_in), Terraform (google / google-beta ~> 8.6), Firebase CLI, Node + `@firebase/rules-unit-testing` + vitest for rules tests, GitHub Actions.

**Spec:** [docs/superpowers/specs/2026-12-18-list-app-design.md](../specs/2026-12-18-list-app-design.md) · **Roadmap:** [2026-12-18-list-app-roadmap.md](2026-12-18-list-app-roadmap.md)

**Reference implementation:** Deadbug, checked out next to this repo at `../deadbug` (github.com/plestrange/deadbug). Where a step says "port from Deadbug", copy the named file, then strip what's specific to Deadbug (API, Neon, web hosting, Health Connect, workout colours) and rename identifiers.

## Global Constraints

- Working name **"Lists"**: Dart package `lists`, Android application ID `com.plestrange.lists`, Terraform state prefix `lists`, service account `lists-deployer`, config dir `~/.config/lists/`. *Placeholder: if the owner picks another name before Task 4 merges, rename everywhere; the application ID can't change once installed without losing data.*
- Android only. No web build, no laptop build.
- Theme colours copied exactly from Deadbug `app/lib/theme.dart`: seed/primary `#2E7D6B`, ground/surface `#F5F4EF`, card `#FFFFFF`, ink `#1C1E1D`, muted `#5E625F`, line `#E3E1DA`, soft accent `#E1EFEB`, accent text `#24685A`; font Manrope (weights 400–800). Dark theme as in Deadbug. Drop `PhaseColors`, `resistanceLines*`, `restPanel`, `getReady`, `paused`, `endedEarly`; keep `pendingUpload` (`#8A5A12` light / `#E8B66B` dark) for the stage 2 "not synced yet" mark.
- Theme follows the system light/dark setting (`ThemeMode.system`).
- Analyzer: `flutter_lints` plus `strict-casts`, `strict-inference`, `strict-raw-types`.
- GCP region `us-west1`; Firestore database `(default)` in `us-west1`, native mode, with delete protection on.
- Budget alert $5/month, emails at 50%, 90%, 100%.
- GitHub Actions pinned to commit SHAs (copy the pins from Deadbug's workflows).
- Claude review: Opus 5.5 only (`claude-opus-5-5`), on PR opened / reopened / ready_for_review, `/review` comment re-runs; `@claude` mentions run Opus 5.5.
- Only workflows on `main`, started by push, schedule or workflow_dispatch, may sign in to Google Cloud.
- Secrets and IDs (project ID, Firebase app IDs, signing key) are never committed: `prod.json`, `terraform.tfvars`, `backend.hcl` are gitignored.

## Review Focus

1. **Sign-in cancelled or offline:** closing the Google account picker, or having no signal on first launch, must return to the sign-in screen with a short message, never a crash or a blank screen. Tested in Task 4 step 1.
2. **Release builds signed with an unregistered key:** Google sign-in silently fails on builds whose SHA-1 isn't in `android_sha1_hashes`. Task 2 makes the fingerprint a required Terraform input and Task 4's verification checks sign-in on the installed release build, not a debug build.
3. **Version code not increasing:** the phone refuses an update whose build number isn't higher. Task 4's CI passes `--build-number` from the run number, with an offset above any laptop build; checked by the second CI install.
4. **Rules gate skipped:** a rules deploy that runs when the rules tests failed or were skipped. Task 3 makes the deploy job `needs:` the test job and only run on main; verified by a deliberately failing rule test on a throwaway branch.
5. **Dark mode legibility:** text colours must keep 4.5:1 contrast on the dark surfaces. Tested in Task 1 step 1 (contrast assertion for ink on surface, both themes).

---

### Task 0: Bootstrap the repo (committed straight to main; not a PR)

Lands the review and lint workflows first, because Claude's review skips a PR that changes its own workflow files.

**Files:**
- Create: `.gitignore`, `README.md`, `CLAUDE.md`
- Create: `.github/workflows/workflows.yml` (port Deadbug's; drop the `wait-for-api` script test)
- Create: `.github/workflows/claude-review.yml`, `.github/workflows/claude.yml` (port Deadbug's, Opus-only as they stand now; replace Deadbug-specific wording in the review prompt with this app's: Flutter + Firestore, rules are the only server code)
- Create: `.github/dependabot.yml` (ecosystems: `pub` in `/app`, `github-actions` in `/`, `npm` in `/rules-tests`; weekly, grouped)
- Existing: `docs/superpowers/specs/…`, `docs/superpowers/plans/…`

- [ ] **Step 1:** `git init -b main`. `.gitignore` covers Flutter/Android build outputs, `.dart_tool/`, `node_modules/`, `.terraform/`, `*.tfstate*`, `*.tfplan`, `terraform.tfvars`, `backend.hcl`, `app/prod.json`, `tmp/`, `.claude/settings.local.json`.
- [ ] **Step 2:** `README.md`: one paragraph on what the app is, the folder layout table (`app/`, `infra/`, `rules-tests/`, `docs/`), and a link to the spec. `CLAUDE.md`: the working rules from the spec's "Quality checks" section (branches + PRs, read the Claude review before merging, PR bundling rule, delete merged branches, phones update only via App Distribution, never `adb install` over it).
- [ ] **Step 3:** Run `actionlint` locally (`brew install actionlint` if missing). Expected: no output, exit 0.
- [ ] **Step 4:** Commit: `chore: bootstrap repo with design docs, CI lint and Claude review`.
- [ ] **Step 5 (owner):** create the GitHub repo (private), push `main`, install the Claude GitHub app on it, and add the `CLAUDE_CODE_OAUTH_TOKEN` secret (`claude setup-token`). Turn on "Automatically delete head branches" and CodeQL default setup (Actions). Confirm the Workflows check runs green on main.

---

### Task 1: App skeleton and theme (PR 1)

**Files:**
- Create: `app/` via `flutter create --org com.plestrange --project-name lists --platforms android app`
- Create: `app/lib/theme.dart`, `app/lib/main.dart`, `app/lib/home_screen.dart`
- Create: `app/assets/fonts/Manrope-*.ttf` + `OFL.txt` (copy from Deadbug)
- Modify: `app/pubspec.yaml` (Riverpod `flutter_riverpod`, `go_router`; Manrope font block as in Deadbug), `app/analysis_options.yaml` (Deadbug's)
- Create: `.github/workflows/app.yml` with only the `test` job (`flutter pub get`, `flutter analyze`, `flutter test`), triggered on PRs and pushes to main touching `app/**`, per-PR concurrency cancelling stale runs
- Test: `app/test/theme_test.dart`, `app/test/home_screen_test.dart`

**Interfaces:**
- Produces: `ThemeData buildLightTheme()`, `ThemeData buildDarkTheme()`, `abstract final class AppColors` (the constants in Global Constraints, named `seed, ground, card, ink, muted, line, softAccent, accentText, pendingUpload`), `class SyncColors extends ThemeExtension<SyncColors>` with field `Color pending` (light/dark values from Global Constraints), `class ListsApp extends StatelessWidget` (MaterialApp.router, `themeMode: ThemeMode.system`), `class HomeScreen extends StatelessWidget` (app bar title "Lists", empty-state text "Nothing here yet").

- [ ] **Step 1: Write the failing tests**

```dart
// theme_test.dart
test('light theme uses Deadbug colours and Manrope', () {
  final t = buildLightTheme();
  expect(t.colorScheme.primary, const Color(0xFF2E7D6B));
  expect(t.colorScheme.surface, const Color(0xFFF5F4EF));
  expect(t.colorScheme.onSurface, const Color(0xFF1C1E1D));
  expect(t.textTheme.bodyMedium?.fontFamily, 'Manrope');
  expect(t.extension<SyncColors>()?.pending, const Color(0xFF8A5A12));
});
test('dark theme has the dark pending colour', () {
  expect(buildDarkTheme().extension<SyncColors>()?.pending, const Color(0xFFE8B66B));
});
test('body text keeps 4.5:1 contrast on the surface in both themes', () {
  for (final t in [buildLightTheme(), buildDarkTheme()]) {
    expect(contrastRatio(t.colorScheme.onSurface, t.colorScheme.surface), greaterThanOrEqualTo(4.5));
  }
});

// home_screen_test.dart
testWidgets('home shows the app title and empty state', (tester) async {
  await tester.pumpWidget(const ProviderScope(child: ListsApp()));
  expect(find.text('Lists'), findsOneWidget);
  expect(find.text('Nothing here yet'), findsOneWidget);
});
```

`contrastRatio(Color a, Color b) -> double` is a test helper in `app/test/contrast.dart` (WCAG formula from `computeLuminance()`).

- [ ] **Step 2:** `cd app && flutter test`. Expected: FAIL (theme.dart / ListsApp undefined).
- [ ] **Step 3:** Implement `theme.dart` by porting Deadbug's `buildLightTheme`, `buildDarkTheme`, `_build` (text theme tweaks, card and input styling) without the workout pieces; add `SyncColors`. Implement `ListsApp` with a one-route `GoRouter` (`/` → `HomeScreen`) and `main()` running it in a `ProviderScope`.
- [ ] **Step 4:** `flutter analyze && flutter test`. Expected: "No issues found!" and all tests pass.
- [ ] **Step 5:** Commit on branch `feat/app-skeleton`, push, open PR 1. Expected: App and Workflows checks green; "Review by Opus 5.5" comment appears. Address review, merge, delete branch.

---

### Task 2: Infrastructure (PR 2)

**Files** (port from Deadbug `infra/`, removing Neon, Cloud Run, Artifact Registry, Hosting, web app, database URL secret):
- Create: `infra/versions.tf` (google, google-beta `~> 8.6.0`; GCS backend `prefix = "lists"`), `infra/variables.tf`, `infra/apis.tf`, `infra/firebase.tf`, `infra/firestore.tf`, `infra/phone.tf`, `infra/ci.tf`, `infra/budget.tf`, `infra/backups.tf`, `infra/outputs.tf`, `infra/terraform.tfvars.example`, `infra/backend.hcl.example`, `infra/README.md`
- Create: `app/tool/upload_signing_key.sh` (port; paths under `~/.config/lists/`)
- Modify: `.github/workflows/workflows.yml` to also run `terraform fmt -check` and `terraform validate` (with `-backend=false`) on `infra/**`

**Interfaces:**
- Produces (Terraform outputs used by Task 4's `make_prod_config.sh` and CI): `project_id`, `firebase_android_app_id`, `deployer_service_account`, `workload_identity_provider`.
- Variables: `project_id`, `region` (default `us-west1`), `billing_account`, `budget_email`, `android_sha1_hashes` (list(string), **no default**, validated non-empty), `github_repository`.

Resource decisions:
- `apis.tf`: firebase, firestore, identitytoolkit, firebaseappdistribution, firebaserules, secretmanager, iamcredentials, sts, billingbudgets, cloudresourcemanager, serviceusage.
- `firestore.tf`: `google_firestore_database` `(default)`, `FIRESTORE_NATIVE`, `us-west1`, `delete_protection_state = "DELETE_PROTECTION_ENABLED"`, `deletion_policy = "ABANDON"`.
- `firebase.tf`: Firebase project, Identity Platform config (authorized domains `localhost`, `<project>.firebaseapp.com`), `google_firebase_android_app` `com.plestrange.lists` with `sha1_hashes = var.android_sha1_hashes`.
- `phone.tf`: as Deadbug (App Distribution API, the two signing secrets with `deletion_protection` + `prevent_destroy`, deployer reads them, `roles/firebaseappdistro.admin`).
- `ci.tf`: as Deadbug, with `signing_in_workflows = ["app.yml", "android-build.yml", "rules.yml"]`, service account `lists-deployer`, roles `roles/firebaserules.admin`, `roles/datastore.indexAdmin`, `roles/serviceusage.serviceUsageConsumer`.
- `budget.tf`: `google_billing_budget` $5, thresholds 0.5 / 0.9 / 1.0, email channel to `var.budget_email`.
- `backups.tf`: `google_firestore_backup_schedule` daily, retention `604800s` (7 days).

- [ ] **Step 1:** Write the files. `terraform -chdir=infra fmt -check && terraform -chdir=infra init -backend=false && terraform -chdir=infra validate`. Expected: "Success! The configuration is valid."
- [ ] **Step 2:** `actionlint`. Expected: clean.
- [ ] **Step 3:** Commit on `infra/firebase-project`, open PR 2. Expected: checks green, Opus review read.
- [ ] **Step 4 (owner, guided):** create the GCP project with billing, a state bucket, `terraform.tfvars` and `backend.hcl`; make the release signing key (`keytool`, stored in `~/.config/lists/`), put its SHA-1 in `android_sha1_hashes`; `terraform apply`; run `upload_signing_key.sh`; switch on Google sign-in in the Firebase console; create the App Distribution tester group `phone` with the owner. Expected: apply completes; `terraform output` shows all four outputs.
- [ ] **Step 5:** Merge, delete branch.

---

### Task 3: Firestore rules gate (PR 3)

**Files:**
- Create: `firestore.rules` (deny all reads and writes), `firestore.indexes.json` (empty), `firebase.json` (firestore rules + indexes, emulator port 8080)
- Create: `rules-tests/package.json` (vitest, `@firebase/rules-unit-testing`, `firebase-tools` pinned), `rules-tests/vitest.config.ts`, `rules-tests/deny_all.test.ts`
- Create: `.github/workflows/rules.yml`: job `test` on PRs and main touching `firestore.*`, `firebase.json`, `rules-tests/**` (`npm ci`, `npx firebase emulators:exec --only firestore --project demo-lists "npm test"`); job `deploy` with `needs: test`, `if: github.ref == 'refs/heads/main' && github.event_name != 'pull_request'`, Workload Identity sign-in, `firebase deploy --only firestore --project $PROJECT_ID`

**Interfaces:**
- Produces: `rules-tests/helpers.ts` exporting `setup(): Promise<RulesTestEnvironment>` (project `demo-lists`, reads `../firestore.rules`), reused by every later rules test.

- [ ] **Step 1: Write the failing test**

```ts
test('a signed-out visitor cannot read or write anything', async () => {
  const db = env.unauthenticatedContext().firestore();
  await assertFails(getDoc(doc(db, 'items/x')));
  await assertFails(setDoc(doc(db, 'items/x'), { a: 1 }));
});
test('a signed-in user cannot read or write anything yet', async () => {
  const db = env.authenticatedContext('alice').firestore();
  await assertFails(getDoc(doc(db, 'users/alice')));
  await assertFails(setDoc(doc(db, 'users/alice'), { a: 1 }));
});
```

- [ ] **Step 2:** Before `firestore.rules` exists, run the emulator command above. Expected: FAIL (no rules file).
- [ ] **Step 3:** Write `firestore.rules`: `rules_version = '2'; service cloud.firestore { match /databases/{db}/documents { match /{document=**} { allow read, write: if false; } } }`.
- [ ] **Step 4:** Run again. Expected: 2 tests pass.
- [ ] **Step 5 (gate check):** on a throwaway branch, flip the rule to `if true`, push, open a draft PR. Expected: `test` fails and `deploy` never runs. Close the PR, delete the branch.
- [ ] **Step 6:** Commit on `ci/rules-gate`, open PR 3, read review, merge. Expected on main: `test` then `deploy` succeed; Firebase console shows the deny-all rules. Delete branch.

---

### Task 4: Sign-in and phone delivery (PR 4)

**Files:**
- Create: `app/lib/config.dart` (`String.fromEnvironment` for `FIREBASE_PROJECT_ID`, `FIREBASE_SENDER_ID`, `FIREBASE_ANDROID_API_KEY`, `FIREBASE_ANDROID_APP_ID`, `GOOGLE_SERVER_CLIENT_ID`)
- Create: `app/lib/auth/auth_service.dart`, `app/lib/auth/firebase_auth_service.dart`, `app/lib/auth/sign_in_screen.dart`
- Modify: `app/lib/main.dart` (Firebase init from config), `app/lib/home_screen.dart` (account menu with name + Sign out), router (redirect to `/sign-in` when signed out)
- Create: `app/tool/make_prod_config.sh` (port; only the keys above, Android sdkconfig only), `app/tool/launch_check.sh` (port; drop Health Connect grants; app `com.plestrange.lists`), `app/tool/distribute_phone.sh` (port; `GCP_PROJECT` from `terraform output -raw project_id`)
- Create: `app/android/app/proguard-rules.pro` if R8 needs keep rules; release signing config reading `~/.config/lists/android-upload.*` as Deadbug does
- Create: `.github/workflows/android-build.yml` (port: build once arm64 + x86_64, Gradle cache and memory caps, upload artifact, `launch` job on API 35 emulator, 30-min limits), `.github/workflows/android-pr.yml` (port; path filter `app/android/**`, `app/pubspec.*`, `app/tool/launch_check.sh`, `app/lib/main.dart`)
- Modify: `.github/workflows/app.yml` (add `android` (calls android-build.yml on main) and `phone` (needs android; downloads APK; `distribute_phone.sh`) jobs; build number = `github.run_number + 100`)
- Test: `app/test/sign_in_test.dart`

**Interfaces:**
- Consumes: `ListsApp`, `HomeScreen`, themes (Task 1); Terraform outputs (Task 2).
- Produces:
  - `class AppUser { final String uid; final String name; final String email; }`
  - `abstract interface class AuthService { AppUser? get current; Stream<AppUser?> get changes; Future<SignInResult> signIn(); Future<void> signOut(); }`
  - `enum SignInResult { signedIn, cancelled, failed }`
  - `final authServiceProvider = Provider<AuthService>(...)` (overridden in tests with a fake), `final currentUserProvider = StreamProvider<AppUser?>(...)`
  - `FirebaseAuthService implements AuthService` (google_sign_in 7 with `serverClientId: Config.googleServerClientId`, then `FirebaseAuth.signInWithCredential`)

- [ ] **Step 1: Write the failing tests** (fake `AuthService` in `app/test/fake_auth.dart`)

```dart
testWidgets('signed out shows the sign-in screen', (t) async {
  await pumpApp(t, FakeAuth(user: null));
  expect(find.text('Sign in with Google'), findsOneWidget);
});
testWidgets('signed in shows home with the user name in the menu', (t) async {
  await pumpApp(t, FakeAuth(user: const AppUser(uid: 'u1', name: 'Pat', email: 'p@example.com')));
  expect(find.text('Nothing here yet'), findsOneWidget);
  await t.tap(find.byTooltip('Account'));
  await t.pumpAndSettle();
  expect(find.text('Pat'), findsOneWidget);
});
testWidgets('cancelling sign-in stays on sign-in with no error', (t) async {
  await pumpApp(t, FakeAuth(user: null, nextResult: SignInResult.cancelled));
  await t.tap(find.text('Sign in with Google'));
  await t.pumpAndSettle();
  expect(find.text('Sign in with Google'), findsOneWidget);
  expect(find.byType(SnackBar), findsNothing);
});
testWidgets('failed sign-in (e.g. offline) shows a message', (t) async {
  await pumpApp(t, FakeAuth(user: null, nextResult: SignInResult.failed));
  await t.tap(find.text('Sign in with Google'));
  await t.pumpAndSettle();
  expect(find.text("Couldn't sign in. Check your connection and try again."), findsOneWidget);
});
testWidgets('sign out returns to the sign-in screen', (t) async {
  final auth = FakeAuth(user: const AppUser(uid: 'u1', name: 'Pat', email: 'p@example.com'));
  await pumpApp(t, auth);
  await t.tap(find.byTooltip('Account'));
  await t.pumpAndSettle();
  await t.tap(find.text('Sign out'));
  await t.pumpAndSettle();
  expect(find.text('Sign in with Google'), findsOneWidget);
});
```

- [ ] **Step 2:** `flutter test test/sign_in_test.dart`. Expected: FAIL (AuthService undefined).
- [ ] **Step 3:** Implement the interfaces above; `SignInScreen` uses the theme's filled button labelled "Sign in with Google"; `FirebaseAuthService.signIn` maps a google_sign_in cancellation to `cancelled` and any other exception to `failed`.
- [ ] **Step 4:** `flutter analyze && flutter test`. Expected: clean, all pass.
- [ ] **Step 5:** Locally: `./tool/make_prod_config.sh`, `flutter build apk --release --dart-define-from-file=prod.json --target-platform android-x64`, boot the emulator, `./tool/launch_check.sh build/app/outputs/flutter-apk/app-release.apk`. Expected: "Opened and still running after 20 s."
- [ ] **Step 6:** Add `PROD_CONFIG`, `GCP_PROJECT`, `WIF_PROVIDER`, `DEPLOYER_SA` as repo secrets/variables (port Deadbug's `set_github_variables.sh` into `infra/`). `actionlint`. Commit on `feat/sign-in`, open PR 4. Expected: App, Android (build + launch), Workflows green; review read.
- [ ] **Step 7:** Merge. Expected on main: build → launch → phone jobs succeed. **Owner:** install App Tester, install the build, sign in with Google on the phone. Expected: home screen in Deadbug's look, name in the Account menu.
- [ ] **Step 8:** Push a trivial follow-up change through a PR (e.g. README wording). Expected: the phone offers an update and installs it over the first (version code rose, data kept). Delete branches.

**Stage 1 done when:** the owner's phone runs a release build from main, signed in, and every PR gets checks plus an Opus review.

# Working on this repo

Design: docs/superpowers/specs/2026-12-18-list-app-design.md. Roadmap and stage plans: docs/superpowers/plans/.

- Work on a branch and open a pull request; never commit straight to main.
- Every PR gets an automatic Claude (Opus) review when it opens; `/review` re-runs it. Read the review comments before asking to merge.
- Bundle small housekeeping changes (docs, workflow tweaks, settings) into one PR. Keep changes to data shape, sync, Firestore rules or deploys in their own PRs.
- Firestore rule changes need rules tests in rules-tests/.
- After merging, delete the branch locally and on GitHub.
- Phones get updates only through Firebase App Distribution (push to main). Never `adb install` or `flutter install` over the installed app: a debug build is signed with a different key, so installing it means uninstalling first, which wipes the phone's data.
- Never commit prod.json, terraform.tfvars, backend.hcl or signing keys.

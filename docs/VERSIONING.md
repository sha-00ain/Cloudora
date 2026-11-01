# Versioning

Semantic versioning: `MAJOR.MINOR.PATCH`. `pubspec.yaml` is the single source: `version: X.Y.Z+N`.
`N` (Android `versionCode`) must increase with every release that reaches users.
`lib/app/app_config.dart` carries the same `X.Y.Z` default (a test compares them) and
`scripts/ci/check_release.sh` checks version, notes and documents before a release.

- 0.x: pre-1.0, phases of the master plan. 0.7.0 is the first release candidate.
- 1.0.0: when the manual checklist (`docs/MANUAL_TEST_CHECKLIST.md`) passes on real devices and
  the open gaps in `docs/PHASE6_RELIABILITY_SECURITY.md` are accepted or closed.
- To release: bump pubspec + app_config, add `docs/releases/vX.Y.Z.md`, commit, wait for CI green,
  run the **Release** workflow with the same version.
Database schema versions are independent (`PRAGMA user_version`, currently 3).

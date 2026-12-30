# G8 FUNCTIONS DEPLOYMENT REPORT

- **Date**: 2026-12-29
- **Project**: `aqar-9f3f9`
- **Diff Verified**: Strictly 1 line changed in `functions/representative_policy.js`:
  - `- referralBaseUrl: 'https://aysar93.github.io/aqar-anbar/ref/',`
  - `+ referralBaseUrl: 'https://aqarat-alanbar.web.app/ref/',`
- **Dependency Analysis**: `referralBaseUrl` is consumed by **only one** exported Cloud Function: `promoteUserToRepresentative` (`functions/representative_functions.js:177` → line `307`).
- **Unit Tests**: `node --test functions/representative_policy.test.js` → **6/6 PASS**.
- **Deployment Scope**: Deployed **ONLY** `functions:promoteUserToRepresentative` (with `FUNCTIONS_DISCOVERY_TIMEOUT=60` to avoid the 10s default discovery timeout across 128 functions):
  ```powershell
  $env:FUNCTIONS_DISCOVERY_TIMEOUT="60"
  firebase.cmd deploy --project aqar-9f3f9 --only functions:promoteUserToRepresentative --non-interactive
  ```
- **Result**: `+ functions[promoteUserToRepresentative(us-central1)] Successful update operation.`
- **Firestore Rules / Storage Rules**: **NOT modified / NOT deployed**.
- **Follow-up Note**: `loadSettings(tx)` reads `representative_settings/config` and merges it over `DEFAULT_SETTINGS`. If `representative_settings/config` contains an explicit `referralBaseUrl` field in Firestore, it will override the default and should be updated via the Admin Representative Settings screen or approved Firestore update.

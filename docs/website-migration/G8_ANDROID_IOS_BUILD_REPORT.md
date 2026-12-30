# G8 ANDROID & IOS BUILD REPORT

- **Date**: 2026-12-29
- **App Version (`pubspec.yaml`)**: `1.0.9+33`
- **Signing Config (`android/key.properties`)**: Present (contents kept private).
- **Status**: **BLOCKED (Pre-existing unrelated workspace issue — NOT caused by G1–G8)**

## 1. Android Build Attempts & Exact Root Causes
1. **`flutter build apk --release --no-pub`** (no `--flavor`):
   - Dart AOT compilation & font tree-shaking succeeded (`MaterialIcons` -93.9%, `Font-Awesome-7-Brands` -99.1%).
   - Failed on unrelated diagnostic flavor `:app:compileBookingsLocalDiagnosticReleaseJavaWithJavac` due to `dev.flutter.plugins.integration_test.IntegrationTestPlugin` missing from release classpath.
2. **`flutter build apk --release --flavor production --no-pub`** (`assembleProductionRelease`):
   - Failed on an **unrelated, untracked file** in the workspace:
     - `lib/residential_projects/screens/rp_unit_details_screen.dart` (`??` untracked) imports missing file `'rp_request_appointment_screen.dart'`.
     - Per safety rules ("do not delete or alter unrelated modifications"), this file was **NOT** touched or deleted.
3. **Existing Production APK**: `build/app/outputs/apk/production/release/app-production-release.apk` is from `12/15/2026 8:10:40 PM` (pre-G3, `versionCode=30`).

## 2. iOS Configuration Status (`PASS` — Static Ready)
- `ios/Runner/Runner.entitlements`: Updated with `applinks:aqarat-alanbar.web.app` + legacy `applinks:aysar93.github.io`.
- `ios/Runner/AppDelegate.swift`: Accepts `aqarat-alanbar.web.app` + legacy `aysar93.github.io` Universal Links.
- Live `https://aqarat-alanbar.web.app/.well-known/apple-app-site-association`: `200 | application/json` (`H96JUT8PUM.com.andalus.aqar`).
- Physical iPhone build/test requires macOS/Xcode after resolving the unrelated `rp_unit_details_screen.dart` import.

## 3. Store Uploads
- Google Play upload: **NOT executed** (per instructions).
- App Store upload: **NOT executed** (per instructions).

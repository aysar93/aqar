# G9 OPPO REAL DEVICE TEST REPORT

- **Date**: 2026-12-29
- **Device**: `OPPO CPH2365` (`4724b3cc`, connected via ADB)
- **Existing Installed App**: `com.andalus.aqar` (`versionCode=30`, `versionName=1.0.9`, signed with Play App Signing key `CD:8F:D6:29:...` — fingerprint #6 in `assetlinks.json`).
- **New Built APK**: `com.andalus.aqar` (`versionCode=33`, `versionName=1.0.9`, signed with upload keystore `71:50:41:05:...` — fingerprint #2 in `assetlinks.json`).

## Install Result (`BLOCKED — Safe Non-Destructive Stop`)
```
adb: failed to install app-production-release.apk:
Failure [INSTALL_FAILED_UPDATE_INCOMPATIBLE: Existing package com.andalus.aqar signatures do not match newer version; ignoring!]
```
- **Why**: Updating a Play-Store-signed app (`CD:8F:D6:29:...`) directly in-place with an upload-key-signed APK (`71:50:41:05:...`) is rejected by Android.
- **Safety Decision**: The existing Play Store app on `OPPO CPH2365` was **NOT** uninstalled without explicit user approval (to prevent wiping local session/data).

## Two Safe Options to Complete Live On-Device Tap Verification
1. **Direct USB test**: Approve `adb -s 4724b3cc uninstall com.andalus.aqar` followed by `adb -s 4724b3cc install app-production-release.apk` (note: clears local app data on that phone; both `71:50:41:05:...` and `CD:8F:D6:29:...` are in live `assetlinks.json`, so `aqarat-alanbar.web.app: verified` works immediately).
2. **Play Internal Testing**: Upload AAB/APK signed with upload key (`71:50:41:05:...`) to Google Play Internal Testing so Play re-signs it with `CD:8F:D6:29:...` and updates cleanly in-place with zero data loss.

## Already-Verified Backward Compatibility on Installed Device
- `aysar93.github.io: verified` remains active in `pm get-app-links com.andalus.aqar`.
- `aqar://ref/R-7K9P2`, `aqar://property/prop_test`, and `https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2` resolve to `ResolverActivity`.

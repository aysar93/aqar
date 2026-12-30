# G7 ANDROID & IOS LINK VERIFICATION

## 1. Physical Android Device Verification (`OPPO CPH2365` / `4724b3cc`)
- **Installed Packages**:
  - `com.andalus.aqar` (`versionName=1.0.9`, `versionCode=30`, `lastUpdateTime=2026-12-15`)
  - `com.andalus.aqar.bookingstest` (Staging app)
- **Signing Fingerprint Verified on Device**:
  - `CD:8F:D6:29:9E:C6:B3:F2:7F:69:7A:5C:78:D7:EC:92:A4:EC:13:E7:50:F1:40:DB:1D:1B:8F:DE:96:89:F5:76`
  - **EXACT MATCH** with `https://aqarat-alanbar.web.app/.well-known/assetlinks.json` (and preview).
- **Domain Verification (`pm get-app-links com.andalus.aqar`)**:
  - `aysar93.github.io: verified` (on installed 2026-12-15 APK).
  - `aqarat-alanbar.web.app`: **not yet present** on the old installed APK — will verify automatically once the updated G3 APK is built and installed.
- **Intent Resolution Tests (`cmd package resolve-activity`)**:
  - `aqar://ref/R-7K9P2` → `ResolverActivity` (`com.andalus.aqar` & `com.andalus.aqar.bookingstest`).
  - `aqar://property/prop_test` → `ResolverActivity`.
  - `https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2` → `ResolverActivity` (legacy link still works!).
  - `https://aqarat-alanbar.web.app/ref/?code=R-7K9P2` → `com.android.chrome` (expected until new APK with G3 `AndroidManifest.xml` is built and installed).

## 2. iOS Universal Links Verification (Static / Config Audit)
- Live `https://aqarat-alanbar.web.app/.well-known/apple-app-site-association` returns `200 | application/json` with:
  - `appID`: `H96JUT8PUM.com.andalus.aqar`
  - `paths`: `["NOT /__/auth/action/", "NOT /__/auth/handler/", "NOT /_/*", "/*"]`
- Local `ios/Runner/Runner.entitlements` updated with `applinks:aqarat-alanbar.web.app` + legacy `applinks:aysar93.github.io`.
- Local `ios/Runner/AppDelegate.swift` updated to accept `aqarat-alanbar.web.app` + legacy `aysar93.github.io`.
- **What cannot be proven without a new iOS build**: Live tap-to-open from WhatsApp/Safari on a physical iPhone requires compiling, signing, and installing the updated iOS binary with the new entitlement.

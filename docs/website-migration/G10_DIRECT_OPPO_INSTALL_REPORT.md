# G10 DIRECT OPPO INSTALL REPORT

- **Date**: 2026-12-30
- **Overall Status**: **PASS**
- **Google Play Used?**: **NO** (100% direct local ADB sideload)
- **Production Deploys / Git Commits / Pushes / Merges?**: **NONE**

## 1. Pre-Install Checks
- **Git Branch / HEAD**: `release/g92-candidate-1.0.9-next` @ `e9708c5` (all prior edits, worktrees, and stashes preserved untouched).
- **APK File**: `D:\Projects\aqar\build\app\outputs\flutter-apk\app-production-release.apk` (`135,610,135` bytes / `129.3 MB`, built `2026-12-29 14:49:48`).
- **Package / Version**: `com.andalus.aqar`, `versionName='1.0.9'`, `versionCode='33'`, `compileSdkVersion=36`.
- **APK Signing Certificate (apksigner)**:
  - DN: `CN=aysar, OU=aysar.aliraqe, O=Development, L=Ramadi, ST=Al Anbar, C=IQ`
  - SHA-256: `71:50:41:05:EA:3B:22:93:54:E2:A8:FA:94:2C:88:2E:1E:09:08:42:22:9D:07:B0:0B:5B:55:2F:09:09:22:8E`

## 2. Device & Previous Package
- **Device**: `OPPO CPH2365`, Android **`13`**, ADB serial **`4724b3cc`**.
- **Previously Installed Package**: `com.andalus.aqar` `1.0.9` (`versionCode=30`, Play App Signing key `CD:8F:D6:29:...`).
- **Uninstall Action**: With explicit user approval, uninstalled **only** `com.andalus.aqar` (`Success`) to resolve `INSTALL_FAILED_UPDATE_INCOMPATIBLE`. No other apps or device data were touched.

## 3. Direct Local Install Result
- `adb -s 4724b3cc install -r app-production-release.apk` → **`Performing Streamed Install / Success`**.
- **Verified Installed Version**: `versionName=1.0.9`, `versionCode=33`, `lastUpdateTime=2026-12-30 15:40:27`.
- **Verified Installed Signature**: `71:50:41:05:EA:3B:22:93:54:E2:A8:FA:94:2C:88:2E:1E:09:08:42:22:9D:07:B0:0B:5B:55:2F:09:09:22:8E` (**exact match** with APK and live `assetlinks.json`!).

## 4. App Links & Live Deep-Link Verification
- `pm verify-app-links --re-verify com.andalus.aqar` → **`aqarat-alanbar.web.app: verified`** ✅
- *(Note: `aysar93.github.io: 1024` for upload key `71:50:41:05:...` is expected because the legacy GitHub Pages `assetlinks.json` only lists the Play App Signing key `CD:8F:D6:29:...`. When distributed via Google Play with `CD:8F:D6:29:...`, both hosts verify cleanly.)*
- All 5 new URL patterns (`property`, `office`, `project`, `booking/venue`, `ref`) resolve directly to `com.andalus.aqar` via Android App Links.
- **Launch Test**: `am start -n com.andalus.aqar/.MainActivity` → PID **`8214`**, `topResumedActivity=com.andalus.aqar/.MainActivity`, **`ZERO FATAL CRASHES`**.
- **End-to-End Referral App Link Test**:
  - Fired `am start -a android.intent.action.VIEW -d "https://aqarat-alanbar.web.app/ref/?code=R-7K9P2"`.
  - Delivered straight into `com.andalus.aqar/.MainActivity` (NOT Chrome!).
  - App parsed `R-7K9P2`, queried live `resolveReferralCode`, and cleanly displayed the animated Arabic modal **`"كود الإحالة غير صحيح — يرجى التحقق من الكود والمحاولة مرة أخرى"`** (expected for dummy test code `R-7K9P2`).

## 5. Screenshot Evidence
- Launch: `docs/website-migration/g10_oppo_launch.png` (clean Arabic onboarding screen `"عقارات الانبار ترحب بكم"`).
- Referral App Link: `docs/website-migration/g10_oppo_deeplink_ref.png` (native verified App Link delivery + live server verification modal).

## 6. Safety Confirmation
- Google Play / App Store: **NOT used**.
- Firebase Hosting / Cloud Functions / Firestore Rules / Cloudflare Workers: **NOT modified or deployed in G10**.
- Git commit / push / merge / reset / clean: **NONE executed**.
- All prior workspace modifications remain intact.

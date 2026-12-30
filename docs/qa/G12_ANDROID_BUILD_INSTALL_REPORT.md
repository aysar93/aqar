# G12 ANDROID BUILD & INSTALL REPORT

- **Date**: 2026-12-30
- **Status**: **PASS**
- **Source Worktree**: `D:\Projects\aqar_g162_main` (`main` @ `4975e6c` + local version bump `1.0.9+34`)
- **Output APK**: `D:\Projects\aqar_g162_main\build\app\outputs\flutter-apk\app-production-release.apk` (`136,003,519` bytes / `129.7 MB`)
- **Package / Version**: `com.andalus.aqar`, `versionName='1.0.9'`, `versionCode='34'`, `compileSdkVersion=36`
- **Signing Fingerprint**: `71:50:41:05:EA:3B:22:93:54:E2:A8:FA:94:2C:88:2E:1E:09:08:42:22:9D:07:B0:0B:5B:55:2F:09:09:22:8E` (matches live `assetlinks.json` #2)
- **Install Method**: In-place upgrade via `adb -s 4724b3cc install -r` (NO uninstall, ZERO data loss, NO Google Play)
- **Result**: `Performing Streamed Install / Success`
- **Verified on OPPO CPH2365 (`4724b3cc`)**:
  - `versionCode=34`, `versionName=1.0.9`, `lastUpdateTime=2026-12-30 17:11:50`
  - `aqarat-alanbar.web.app: verified` ✅
  - Launch PID: `29818`, **`ZERO FATAL CRASHES`**
- **Note**: `android/key.properties` and `android/keys/release-key.jks` were copied locally (gitignored) into `D:\Projects\aqar_g162_main\android\` for signing; zero credentials printed or committed.

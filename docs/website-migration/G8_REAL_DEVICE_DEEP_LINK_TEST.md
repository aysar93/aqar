# G8 REAL DEVICE DEEP LINK TEST

- **Device**: `OPPO CPH2365` (`4724b3cc`, connected via ADB)
- **Installed App**: `com.andalus.aqar` (`versionName=1.0.9`, `versionCode=30`, built `2026-12-15` — **pre-G3**)
- **SHA-256 Verified**: `CD:8F:D6:29:9E:C6:B3:F2:7F:69:7A:5C:78:D7:EC:92:A4:EC:13:E7:50:F1:40:DB:1D:1B:8F:DE:96:89:F5:76` (matches live `https://aqarat-alanbar.web.app/.well-known/assetlinks.json`).

## Resolution Results (Pre-G3 Installed Binary)
| Link | Result | Explanation |
|---|---|---|
| `aqar://ref/R-7K9P2` | `ResolverActivity` (`com.andalus.aqar` & `bookingstest`) | Custom scheme works. |
| `aqar://property/prop_test` | `ResolverActivity` | Custom scheme works. |
| `https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2` | `ResolverActivity` (`aysar93.github.io: verified`) | Legacy link still works cleanly. |
| `https://aqarat-alanbar.web.app/ref/?code=R-7K9P2` | `com.android.chrome` | Expected until fresh G3 `production` APK is built (currently blocked by unrelated untracked `rp_unit_details_screen.dart`). |

## What Remains After Fixing `rp_unit_details_screen.dart`
1. Build fresh `flutter build apk --release --flavor production --no-pub`.
2. Install via `adb -s 4724b3cc install -r build/app/outputs/apk/production/release/app-production-release.apk`.
3. Confirm `adb -s 4724b3cc shell pm get-app-links com.andalus.aqar` reports `aqarat-alanbar.web.app: verified`.
4. Tap `https://aqarat-alanbar.web.app/{property,office,project,booking/venue,ref}/...` from WhatsApp and verify cold/warm start routing and referral attribution.

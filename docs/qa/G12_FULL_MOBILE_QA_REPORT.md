# G12 FULL MOBILE QA REPORT

- **Date**: 2026-12-30
- **Overall Status**: **PASS WITH PENDING**
- **Device**: `OPPO CPH2365` (`4724b3cc`, Android `13`)
- **Installed Version**: `com.andalus.aqar` **`1.0.9+34`** (Production `aqar-9f3f9`, updated in-place over `1.0.9+33`)

## Verified Live Results on `1.0.9+34`
| Check | Result | Evidence |
|---|---|---|
| **In-place upgrade (`33` → `34`)** | **PASS** | `Success`, user session & Favorites preserved. |
| **App Links (`aqarat-alanbar.web.app`)** | **PASS** | `aqarat-alanbar.web.app: verified`. |
| **G157 Gold Splash Screen** | **PASS** | [g12_home.png](file:///D:/Projects/aqar_g162_main/docs/qa/g12_home.png) (`عقارات الانبار — المكان المناسب لجميع احتياجاتكم العقارية`). |
| **G11 Favorites Empty Location Fix** | **PASS** | [g12_favorites_fixed.png](file:///D:/Projects/aqar_g162_main/docs/qa/g12_favorites_fixed.png) — Empty location icon & divider cleanly hidden on cards `#57` and `#47`; card `#47` thumbnail loaded cleanly. |
| **Bottom Nav Order & RTL** | **PASS** | `الحجوزات، الريلز، اعلن، المفضلة، الرئيسية`. |
| **Crash Logcat (`logcat -b crash`)** | **PASS** | PID `29818`, **`ZERO FATAL CRASHES`**. |
| **Automated Tests on `main`** | **PASS** | `46/46` passed before commit & push. |
| **Staging Write Flows** | **PENDING** | `bookingsStaging` isolation confirmed (`aqar-bookings-test-20261009`), full interactive write cycles await Staging test account session. |

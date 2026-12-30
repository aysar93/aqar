# G11 FULL MOBILE QA REPORT

- **Date**: 2026-12-30
- **Overall Status**: **PASS WITH PENDING** *(Read-only E2E QA on Production passed cleanly with zero crashes; destructive write flows intentionally NOT executed on Production `aqar-9f3f9`.)*
- **Device**: `OPPO CPH2365`, Android `13`, ADB serial `4724b3cc`
- **Installed App**: `com.andalus.aqar` — `versionName=1.0.9` — `versionCode=33`
- **Signature**: `71:50:41:05:EA:3B:22:93:54:E2:A8:FA:94:2C:88:2E:1E:09:08:42:22:9D:07:B0:0B:5B:55:2F:09:09:22:8E`
- **Actual Firebase Environment Connected**: **PRODUCTION `aqar-9f3f9`** (verified in `lib/firebase_options.dart` and `android/app/google-services.json`).
- **Git Branch / HEAD**: `release/g92-candidate-1.0.9-next` @ `e9708c5`.

## 1. Test Matrix

| Section | Test | Result | Evidence / Notes |
|---|---|---|---|
| **Device & App Links** | `1.0.9+33`, `aqarat-alanbar.web.app: verified` | **PASS** | Confirmed via `dumpsys package` & `pm get-app-links`. |
| **Bottom Navigation & RTL** | Order: الحجوزات، الريلز، اعلن، المفضلة، الرئيسية | **PASS** | Verified via `uiautomator dump` bounds and screenshots (`g11_home.png`). |
| **Home Screen** | Header, logged-in session (`مكتب الاندلس للعقارات`), notification badge (`1`), categories, banners, Featured & Latest properties | **PASS** | `g11_home.png`, `g11_home_scroll.png`. |
| **Offices & Footer** | Verified office card (`مكتب الاندلس للعقارات`, 14 عقار، 16 متابع، 5.0 تقييم), Why Us, Footer | **PASS** | `g11_home_deep2.png`. |
| **Property Requests** | Carousel below properties (`مطلوب بيت للإيجار`, `الفلوجة • المعلمين`) | **PASS** | `g11_home_deep1.png`. |
| **Residential Projects** | Section appears **directly below `طلبات العقارات`** (`الاندلس` — `الرمادي - الجمهوري`, `تحت الإنشاء`) | **PASS** | `g11_home_deep1.png`. |
| **Reels** | `ريلز العقارات` header, vertical video view, `عرض العقار`, mute/quality control, no ad banner inside reels | **PASS** | `uiautomator dump` (`g11_ui_initial.xml`). `aqar-reels-api` health verified in G8. |
| **Favorites** | `العقارات` & `الريلز` tabs, persisted items (`#57`, `#47`), `عرض المزيد (2)` | **PASS (minor UI note)** | `g11_favorites.png` — see Minor Notes below. |
| **Bookings** | `مكان يليق بك`, categories (`الكل`, `شاليه`, `مزرعة`, `قاعة`), Featured empty state, Bookings bottom nav | **PASS (minor UI note)** | `g11_bookings.png` — see Minor Notes below. |
| **Deep Links (G10)** | `https://aqarat-alanbar.web.app/ref/?code=R-7K9P2` opens app directly & rejects dummy code cleanly | **PASS** | `g10_oppo_deeplink_ref.png`. |
| **Crash & Flutter Logcat** | `logcat -d -b crash` & `logcat -d -s flutter` | **PASS** | `PID 8214`, **`ZERO FATAL CRASHES`**, **0 exceptions / 0 `RenderFlex` overflows**. |
| **Write Flows on Prod** | Creating test accounts, fake ads, bookings, appointments, or financial commissions | **NOT TESTED (by safety rule)** | Installed `1.0.9+33` targets **Production `aqar-9f3f9`**. No fake data written to production. |
| **Automated Tests (G5/G9)** | `flutter test` (`46/46` + `30/30`), Workers (`11/11` & `15/15`), `representative_policy` (`6/6`) | **PASS** | Documented in G5/G8/G9 reports. |

## 2. Minor Visual Notes (Non-Blocking)
1. **Favorites (`g11_favorites.png`)**: Cards `#57` and `#47` display the location pin icon next to an empty string (likely missing city/area fields on those legacy property docs). Card `#47` showed a grey placeholder while loading its thumbnail.
2. **Bookings (`g11_bookings.png`)**: The `اضف مكانك` banner displayed a small loading spinner during screenshot capture while fetching its image.
3. **Residential Project Card (`g11_home_deep1.png`)**: Project `الاندلس` shows the building placeholder icon (no cover photo uploaded yet on that production doc).

## 3. Screenshots Captured
- [g11_home.png](file:///d:/Projects/aqar/docs/qa/g11_home.png)
- [g11_home_scroll.png](file:///d:/Projects/aqar/docs/qa/g11_home_scroll.png)
- [g11_home_deep1.png](file:///d:/Projects/aqar/docs/qa/g11_home_deep1.png)
- [g11_home_deep2.png](file:///d:/Projects/aqar/docs/qa/g11_home_deep2.png)
- [g11_favorites.png](file:///d:/Projects/aqar/docs/qa/g11_favorites.png)
- [g11_bookings.png](file:///d:/Projects/aqar/docs/qa/g11_bookings.png)

## 4. Safety Confirmation
- Google Play / App Store: **NOT used**.
- Production Firebase data writes / deploys: **NONE**.
- Git commit / push / merge / reset / clean: **NONE**.
- Prior modifications: **Fully preserved**.

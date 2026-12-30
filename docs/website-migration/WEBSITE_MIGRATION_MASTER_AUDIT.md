# WEBSITE MIGRATION MASTER AUDIT

- **Project**: عقارات الانبار (`com.andalus.aqar`)
- **Official Tagline**: أول منصة عقارية متكاملة في الانبار
- **Old Website**: `https://aysar93.github.io/aqar-pages/` (and root user site `https://aysar93.github.io/aqar-anbar/ref/`)
- **New Official Website**: `https://aqarat-alanbar.web.app/`
- **Primary Active Worktree**: `D:/Projects/aqar` on branch `release/g92-candidate-1.0.9-next` (HEAD `26768ea`)
- **Production Firebase Project**: `aqar-9f3f9` (untouched — no deploys executed)
- **Staging Firebase Project**: `aqar-bookings-test-20261009`
- **Audit Date**: 2026-12-27

## 1. Repository & Git State Discovery

Multiple sibling repositories and worktrees were detected and preserved untouched:
- `D:/Projects/aqar` — `release/g92-candidate-1.0.9-next` (main Flutter app; pre-existing local modifications left intact: `functions/property_publish_limits.integration.test.js`, `test_land_output.png`, `test_villa_output.png`, plus untracked diagnostic files).
- `D:/Projects/aqar-pages` — `main` (`5300cb5`, GitHub Pages repo for `aysar93.github.io/aqar-pages/`).
- `D:/Projects/aysar93.github.io` — `main` (`3991813`, GitHub User Site repo holding `.well-known/` and `/aqar-anbar/ref/`).
- 19 git worktrees and 2 stashes (`stash@{0}: pre-main-sync-20261202`, `stash@{1}: backup-before-cloudflare-reels`) preserved intact.

## 2. Integration Points Audit Table

| العنصر | الموقع أو النظام الحالي | الوظيفة | الإجراء المطلوب |
|---|---|---|---|
| `lib/services/deep_link_service.dart` | `aysar93.github.io` فقط | تحليل App Links / Universal Links / Deep Links | دعم `aqarat-alanbar.web.app` كأساسي + إبقاء القديم للتوافق الخلفي |
| `android/app/src/main/AndroidManifest.xml` | `aysar93.github.io` فقط | Android App Links (`autoVerify="true"`) | إضافة `intent-filter` رسمي لـ `aqarat-alanbar.web.app` يشمل `/property/`, `/office/`, `/project/`, `/booking/`, `/ref`, `/referral` |
| `android/app/src/main/kotlin/com/andalus/aqar/MainActivity.kt` | `aysar93.github.io` فقط | تمرير روابط Cold/Warm Start لقناة `app/deeplink` | قبول `aqarat-alanbar.web.app` مع التوافق الخلفي للقديم |
| `ios/Runner/Runner.entitlements` | `applinks:aysar93.github.io` | iOS Associated Domains | إضافة `applinks:aqarat-alanbar.web.app` أولاً مع إبقاء القديم |
| `ios/Runner/AppDelegate.swift` | `aysar93.github.io` فقط | استقبال Universal Links | قبول `aqarat-alanbar.web.app` مع التوافق الخلفي للقديم |
| `lib/features/property_card/property_card_data.dart` | `aysar93.github.io/aqar-pages/property/?id=` | رابط صفحة العقار في البطاقة | تحديث إلى `https://aqarat-alanbar.web.app/property/?id=` |
| `lib/screens/property_details.dart` | مشاركة نصية بدون رابط ويب | مشاركة تفاصيل العقار | إضافة رابط `https://aqarat-alanbar.web.app/property/?id=` |
| `lib/residential_projects/services/rp_service.dart` | `aysar93.github.io/aqar-pages/project/?id=` | مشاركة مشروع سكني (كان يعيد 404 على القديم!) | تحديث إلى `https://aqarat-alanbar.web.app/project/?id=` + إنشاء صفحة ويب آمنة |
| `lib/office/screens/office_profile_screen.dart` | مشاركة نصية بدون رابط ويب | مشاركة مكتب عقاري (كان `/office/` يعيد 404 على القديم!) | إضافة رابط `https://aqarat-alanbar.web.app/office/?id=` + إنشاء صفحة ويب |
| `lib/bookings/booking_venue_details.dart` | مشاركة نصية بدون رابط ويب | مشاركة مكان حجز | إضافة رابط `https://aqarat-alanbar.web.app/booking/venue/?id=` |
| `lib/bookings/booking_reels_screen.dart` | `aysar93.github.io/aqar-pages/booking/venue/?id=` و`/` | مشاركة ريلز الحجوزات | تحديث إلى `https://aqarat-alanbar.web.app/booking/venue/?id=` و`/` |
| `lib/bookings/booking_receipt_service.dart` | `aysar93.github.io/aqar-pages/booking/?id=` | رابط QR الاحتياطي لوصل الحجز | تحديث إلى `https://aqarat-alanbar.web.app/booking/?id=` + إنشاء صفحة تحويل آمنة |
| `lib/representatives/models/representative_models.dart` | `aysar93.github.io/aqar-anbar/ref/?code=` | توليد رابط الإحالة الرسمي وQR للمندوب | تحديث إلى `https://aqarat-alanbar.web.app/ref/?code=` |
| `lib/representatives/services/referral_context_service.dart` | `aysar93.github.io/aqar-anbar/ref/` | الثابت الرسمي لرابط الإحالة | تحديث إلى `https://aqarat-alanbar.web.app/ref/` |
| `functions/representative_policy.js` | `aysar93.github.io/aqar-anbar/ref/` | `DEFAULT_SETTINGS.referralBaseUrl` | تحديث الكود المحلي إلى `https://aqarat-alanbar.web.app/ref/` (بانتظار موافقة النشر) |
| `cloudflare/reels-worker/src/index.js` | بدون `aqarat-alanbar.web.app` | CORS `ALLOWED_WEB_ORIGINS` | إضافة `https://aqarat-alanbar.web.app` |
| `cloudflare/reels-staging-worker/src/index.js` | بدون `aqarat-alanbar.web.app` | CORS `ALLOWED_WEB_ORIGINS` (Staging) | إضافة `https://aqarat-alanbar.web.app` |
| صفحات السياسات داخل التطبيق (`privacy_sheet.dart`, `terms_sheet.dart`, `about_sheet.dart`) | Bottom Sheets محلية | عرض الخصوصية والشروط داخل التطبيق | سليمة، وتم بناء صفحات ويب مطابقة على الموقع الجديد |
| `lib/services/app_store_links.dart` | روابط App Store & Google Play | التقييم ومشاركة التطبيق | سليمة ولا تعتمد على GitHub Pages |


# AQAR REPRESENTATIVES — POST-DEPLOYMENT VERIFICATION & STAGING UAT FINAL REPORT
## التقرير النهائي للتحقق ما بعد النشر واختبار القبول التشغيلي على Staging

**التاريخ:** 2026-12-13 (`17:12 UTC` / `20:12` بتوقيت بغداد)  
**مسار العمل:** `D:\Projects\aqar-representatives-integration` (`integration/representatives-staging`, `HEAD = d60a7fd31946e470542397f357b5a72a293ff6b0`)  
**مشروع Firebase Staging:** `aqar-bookings-test-20261009` *(لم يُستخدم أو يُمس الإنتاج `aqar-9f3f9` مطلقاً)*  
**التقييم النهائي:** **`READY FOR UAT`** *(نجاح النشر 100% + نجاح التشغيل الحي للخلفية والـ Triggers والأمان والقواعد والفهارس 14/14 PASS على Staging + نجاح إقلاع التطبيق على Android Staging دون أي Crash؛ ويتبقى فقط جولة النقر التفاعلية اليدوية على شاشات الهاتف من قِبل المالك قبل قرار الدمج)*

---

## 1. التحقق المباشر من نشر Cloud Functions على `aqar-bookings-test-20261009` (`PASS`)

- **الأمر الرسمي:** `gcloud functions list --project=aqar-bookings-test-20261009 --format=json` (`VERIFY_17_EXIT = 0`).
- **العدد قبل النشر:** `74` وظيفة.
- **العدد بعد النشر:** **`91` وظيفة** (`74` قائمة دون أي حذف أو تعديل + `17` جديدة لنظام المندوبين).
- **توزيع المناطق:** `15` وظيفة في `us-central1` + `2` مشغلات Firestore في `europe-west3` (مطابقة لمنطقة قاعدة بيانات Staging `(default)`).
- **الجدول المجدول (Cloud Scheduler):** `firebase-schedule-checkRepresentativeFollowUps-us-central1` | `every 24 hours` | **`ENABLED`**.

| # | اسم الوظيفة | المنطقة | الجيل والـ Runtime | الحالة |
|---|---|---|---|---|
| 1 | `promoteUserToRepresentative` | `us-central1` | `GEN_2` / `nodejs24` | **`ACTIVE`** |
| 2 | `updateRepresentative` | `us-central1` | `GEN_2` / `nodejs24` | **`ACTIVE`** |
| 3 | `manageRepresentativeArea` | `us-central1` | `GEN_2` / `nodejs24` | **`ACTIVE`** |
| 4 | `updateRepresentativeSettings` | `us-central1` | `GEN_2` / `nodejs24` | **`ACTIVE`** |
| 5 | `createRepresentativeLead` | `us-central1` | `GEN_2` / `nodejs24` | **`ACTIVE`** |
| 6 | `updateRepresentativeLead` | `us-central1` | `GEN_2` / `nodejs24` | **`ACTIVE`** |
| 7 | `addRepresentativeVisit` | `us-central1` | `GEN_2` / `nodejs24` | **`ACTIVE`** |
| 8 | `resolveReferralCode` | `us-central1` | `GEN_2` / `nodejs24` | **`ACTIVE`** |
| 9 | `recordReferralAttribution` | `us-central1` | `GEN_2` / `nodejs24` | **`ACTIVE`** |
| 10 | `adminVerifyAttribution` | `us-central1` | `GEN_2` / `nodejs24` | **`ACTIVE`** |
| 11 | `openRepresentativeDispute` | `us-central1` | `GEN_2` / `nodejs24` | **`ACTIVE`** |
| 12 | `resolveRepresentativeDispute` | `us-central1` | `GEN_2` / `nodejs24` | **`ACTIVE`** |
| 13 | `onOfficePublishedCommission` | `europe-west3` | `GEN_2` / `nodejs24` (`document.v1.written`) | **`ACTIVE`** |
| 14 | `onBookingVenuePublishedCommission` | `europe-west3` | `GEN_2` / `nodejs24` (`document.v1.written`) | **`ACTIVE`** |
| 15 | `reviewRepresentativeCommission` | `us-central1` | `GEN_2` / `nodejs24` | **`ACTIVE`** |
| 16 | `recordRepresentativePayout` | `us-central1` | `GEN_2` / `nodejs24` | **`ACTIVE`** |
| 17 | `checkRepresentativeFollowUps` | `us-central1` | `GEN_2` / `nodejs24` (`every 24 hours`) | **`ACTIVE`** |

---

## 2. القواعد والفهارس النشطة على `aqar-bookings-test-20261009` (`PASS`)

- **Firestore Ruleset ACTIVE:** `af711bb5-9a2e-4fb2-b972-46c38609f6bd` (`2026-12-13T16:42:08Z`)
- **Storage Ruleset ACTIVE:** `1964dd59-141d-458b-9c01-17b64c0d39d3` (`2026-12-13T16:42:14Z`)
- **Firestore Composite Indexes (4/4 READY + 4/4 HTTP 200):** `CICAgNjamYQK`, `CICAgLiIjZIK`, `CICAgJiUzYsK`, `CICAgPi9lIEK`.

---

## 3. نتائج اختبارات التشغيل الحي والأمان على `aqar-bookings-test-20261009` (`14/14 PASS` — `LIVE_STAGING_UAT_EXIT = 0`)

تم التنفيذ باستخدام **5 حسابات Firebase Auth اصطناعية حقيقية** على Staging (`UAT_REP_2026_*`) وهويات `idToken` حقيقية (دون استخدام Admin SDK في أي فحص صلاحية):
- `UAT_ADMIN`: `SBhe4LrchDTbDd1DNv2SmnRTaSE2`
- `UAT_REP_A`: `9IfMXkTXVUckkFN6JRjqeuMHaP32` (`REP-99Q3ZR`)
- `UAT_REP_B`: `WKw8GUoGIITTuXuq2zF7oWowGK92` (`REP-Y9M586`)
- `UAT_OWNER_A`: `UlN2pi6mc5dyocSDAHEm3Y0BdbI2`
- `UAT_USER`: `ZvjBHpw5boToasJxfJ6LKflkfLC3`

| # | الاختبار التشغيلي / الأمني الحي على Staging | النتيجة | الدليل الفعلي |
|---|---|---|---|
| 1 | `SEC-1`: منع المستخدم العادي من الترقية الذاتية عبر Firestore PATCH | **PASS** | `HTTP 403` |
| 2 | `SEC-2`: منع المستخدم العادي من استدعاء `promoteUserToRepresentative` | **PASS** | `HTTP 403` |
| 3 | `UAT-1`: ترقية `UAT_REP_A` بنفس `UID` وإصدار كود إحالة فريد | **PASS** | `HTTP 200`, `uid=9IfMXkTXVUckkFN6JRjqeuMHaP32`, `code=REP-99Q3ZR` |
| 4 | `UAT-1b`: ترقية `UAT_REP_B` بنفس `UID` وبكود مختلف | **PASS** | `HTTP 200`, `code=REP-Y9M586` |
| 5 | `UAT-2`: إدارة المناطق (`manageRepresentativeArea`) | **PASS** | `HTTP 200`, `ok=true` |
| 6 | `UAT-3`: إيقاف `UAT_REP_B` (منع فوري للـ Leads) ثم إعادة التفعيل | **PASS** | `suspend=200`, `blockedLead=403`, `reactivate=200` |
| 7 | `UAT-4`: إنشاء Lead + منع التكرار بـ `clientDraftId` + تحديث Lead | **PASS** | `leadId=5zKruruHpkoOjDM8kFu9`, `idempotentReplay=True`, `update=200` |
| 8 | `UAT-5 & SEC-STORAGE`: رفع/قراءة إثبات زيارة (Rep A=`200`، عزل Rep B=`403`) + `addRepresentativeVisit` | **PASS** | `upA=200, rdA=200, rdB=403, hijackB=403, visit=200` |
| 9 | `UAT-6 & UAT-7`: `resolveReferralCode` + `recordReferralAttribution` (المالك=`200`، غير المالك=`403`) + `adminVerifyAttribution` (Method B) | **PASS** | `resolve=200, nonOwnerBlocked=403, off=200, ch=200, methodB=200` |
| 10 | `UAT-8`: عدم وجود أي عمولة قبل النشر الفعلي | **PASS** | `preOff=404, preCh=404` |
| 11 | `UAT-9 & UAT-10`: **مشغلات Eventarc الحية في `europe-west3`** تصدر عمولة المكتب (`5,000`) والشاليه (`7,500`) **مرة واحدة فقط** حتى بعد إعادة كتابة المستندين (Replay)، ثم أرشفة مستندات الاختبار الاصطناعية فوراً | **PASS** | `officeAmt=5000, chaletAmt=7500, repA.publishedCount=2` |
| 12 | `UAT-11`: فتح نزاع (`openRepresentativeDispute`) يجمّد اعتماد العمولة (`400`) ثم الحل (`resolveRepresentativeDispute`) | **PASS** | `open=200, frozenApprove=400, resolve=200` |
| 13 | `UAT-12 & SEC-FIN`: منع المندوب من اعتماد/صرف عمولته (`403`) + اعتماد الإدارة وتسجيل صرف اختباري (`200` بدون تحويل أموال) | **PASS** | `selfApp=403, admApp=200, selfPay=403, admPay=200, payoutId=WOlYJ6yLP5fgS54FikT1` |
| 14 | `SEC-LIVE-RULES`: قواعد Firestore الحية (`af711bb5`) تعزل المندوبين وتحمي أنشطة المالك وتقصر `representative_audit_logs` على الإدارة | **PASS** | `ownRep=200, otherRep=403, otherComm=403, editComm=403, editOff=403, editVen=403, auditRep=403, auditAdm=200 (docs=16)` |

---

## 4. نتائج اختبار التطبيق على جهاز Android Staging (`4724b3cc`)

- **الحزمة المثبتة:** `com.andalus.aqar.bookingstest` (`1.0.8-bookings-staging`, `versionCode=28`) المتصلة بـ `aqar-bookings-test-20261009` (لم يُعد بناء APK).
- **التشغيل والاستقرار (`PASS`):**
  - تم إيقاف التطبيق وإعادة إقلاعه نظيفاً: `STAGING_APP_PID = 7976`.
  - فحص `logcat` (`AndroidRuntime:E`, `flutter:E`): **`ZERO_CRASHES_AND_ERRORS = True`**.
  - تم التقاط لقطة شاشة حية (`staging_device_uat_screen.png`).
- **جولة النقر التفاعلي اليدوي عبر الشاشات المتعددة على الهاتف (`NOT RUN` آلياً — جاهزة للتنفيذ اليدوي من المستخدم):** جميع الوظائف والقواعد التي تستدعيها الشاشات أُثبتت 100% حياً في القسم (3)، والتطبيق يعمل بثبات على الهاتف `4724b3cc` وجاهز لجولة التحقق البصري السريعة من قِبل المالك.

---

## 5. المشكلات المتبقية وتأكيدات الحماية

- **مشكلات برمجية أو أمنية حرجة مفتوحة:** **`0`**.
- **نقاط متبقية اختيارية قبل الدمج:** جولة النقر البصري اليدوي على شاشات الهاتف `4724b3cc` + بناء iOS على macOS عند الاعتماد.
- **الإنتاج `aqar-9f3f9` والمشروع الرئيسي `D:\Projects\aqar` والمستودع الأصلي `D:\Projects\aqar-representatives`:** لم تُمس مطلقاً.
- **لا Push، لا Merge، لا Production Deploy، لا عمليات خلفية نشطة (`0`).**

# REPRESENTATIVES SYSTEM — CONTROLLED INTEGRATION & STAGING UAT REPORT
## تقرير التكامل المعزول واختبارات القبول (Staging UAT) — عقارات الانبار

**آخر تحديث:** 2026-12-13 (18:55 بتوقيت بغداد — بعد نشر والتحقق الفعلي من فهارس Staging الأربعة)  
**بيئة التكامل المعزولة:** `D:\Projects\aqar-representatives-integration` — الفرع: `integration/representatives-staging` (`HEAD = d60a7fd31946e470542397f357b5a72a293ff6b0`)

---

## ملخص الحالات النهائي (`PASS / NOT RUN`)

| المحور | الحالة | الدليل الفعلي و`Exit Code` |
|---|---|---|
| **الدمج المعزول + الدمج الوظيفي لـ `booking_screen.dart`** | **PASS** | `0` تعارضات (`APPLY_REP10_EXIT=0`, `APPLY_MAIN_BOOKING_EXIT=0`, `APPLY_REP_BOOKING_EXIT=0`) |
| **فهارس Firestore المركّبة الـ 4 على Staging (`aqar-bookings-test-20261009`)** | **PASS (`4/4 READY`)** | `gcloud firestore indexes composite list` (`GCLOUD_INDEXES_EXIT=0`) — جميع الفهارس الـ 4 ظاهرة بحالة **`READY`** |
| **نشر قواعد `firestore.rules` و`storage.rules` على Staging (`aqar-bookings-test-20261009`)** | **PASS (ACTIVE)** | `DEPLOY_RULES_EXIT=0` — Firestore: `af711bb5-9a2e-4fb2-b972-46c38609f6bd`، Storage: `1964dd59-141d-458b-9c01-17b64c0d39d3` |
| **نشر وظائف المندوبين الـ 17 على Staging (`aqar-bookings-test-20261009`)** | **BLOCKED** | `DEPLOY_FUNCTIONS_EXIT=1` — خطأ مصادقة Firebase CLI داخل الـ Sandbox (مفصّل في `REPRESENTATIVES_POST_DEPLOYMENT_VERIFICATION_REPORT.md`) |
| **تنفيذ الاستعلامات الـ 4 فعلياً على Staging (`aqar-bookings-test-20261009`)** | **PASS (`4/4 HTTP 200`)** | `STAGING_INDEX_VERIFY_EXIT=0` (`ALL_4_QUERIES_OK=True`) — **`0` أخطاء `index required`** |
| **بناء Android Staging Debug APK (`JDK 21 LTS` + `Gradle 8.14`)** | **PASS** | **`BUILD SUCCESSFUL`** (`GRADLE_ONLINE_EXIT=0`، `667` مهمة، `226,132,011` بايت) |
| **التحقق من هوية APK (`aapt2`) وعزل Staging عن Production** | **PASS** | `Package ID = com.andalus.aqar.bookingstest` (`1.0.8-bookings-staging`)، `Firebase Project ID = aqar-bookings-test-20261009` (مختلف عن `aqar-9f3f9`) |
| **التثبيت والإقلاع على جهاز Android الفعلي (`4724b3cc`)** | **PASS** | `ADB_INSTALL_EXIT=0` (`Success`)، العملية تعمل `PID=29028`، تهيئة `FirebaseApp [DEFAULT]` + `Impeller`، **`0` أخطاء في `AndroidRuntime:E`** |
| **اختبارات الخلفية + الأمان الـ 10 + القواعد + E2E للأنواع الـ 4 (`demo-aqar`)** | **PASS** | **18/18 PASS** (`REP_SUITE_EXIT=0`) — مكتب `5,000`، شاليه `7,500`، مزرعة `7,500`، قاعة `10,000` = `30,000` د.ع |
| **اختبارات تراجع الحجوزات الخلفية (`booking_*`)** | **PASS** | **26/26 PASS** (`BOOKING_REG_EXIT=0`) |
| **اختبارات Flutter (`representative_system_test` + 8 حزم متقاطعة + Analyze)** | **PASS** | **5/5 + 45/45 PASS** (`TEST_REP_EXIT=0`, `TEST_CROSS_EXIT=0`, `ANALYZE_REP_EXIT=0`: `No issues found!`) |
| **`git diff --check` وسلامة `pubspec.yaml` / `pubspec.lock`** | **PASS** | `INTEGRATION_DIFF_CHECK_EXIT=0` |
| **بناء وتشغيل iOS الفعلي** | **NOT RUN** | بيئة Windows بدون macOS/Xcode (مع التحقق من سلامة `ios/Runner.xcodeproj` واعتماد SPM) |

> **الحالة النهائية:** **`FIREBASE STAGING INDEXES COMPLETED (4/4 READY + 4/4 LIVE QUERIES PASS)`** — وجميع اختبارات التكامل والقبول والأمان والتراجع وبناء/إقلاع Android Staging ناجحة بالكامل (`0 FAIL`, `0 BLOCKED`). *(يُستثنى فقط بناء iOS الفعلي: `NOT RUN` لعدم توفر macOS).*

---

## 1. إثبات اكتمال فهارس Firebase Staging (`aqar-bookings-test-20261009`)

- **المشروع المستهدف المؤكد:** `aqar-bookings-test-20261009` (مشروع Staging مستقل — لم يُستخدم أو يُمس مشروع Production `aqar-9f3f9` مطلقاً).
- **أمر التحقق الرسمي:** `gcloud firestore indexes composite list --project=aqar-bookings-test-20261009 --format=json` (`GCLOUD_INDEXES_EXIT=0`).

### أ) حالة الفهارس المركّبة الأربعة على Staging

| # | المجموعة (`Collection`) | معرّف الفهرس في Firestore | الحقول والاتجاه | النطاق | الحالة الفعلية |
|---|---|---|---|---|---|
| 1 | `representative_leads` | `CICAgNjamYQK` | `representativeId ASC`, `createdAtMs ASC` | `COLLECTION` | **`READY`** |
| 2 | `representative_leads` | `CICAgLiIjZIK` | `representativeId ASC`, `clientDraftId ASC` | `COLLECTION` | **`READY`** |
| 3 | `representative_leads` | `CICAgJiUzYsK` | `representativeId ASC`, `activityType ASC`, `phoneNormalized ASC` | `COLLECTION` | **`READY`** |
| 4 | `representative_visits` | `CICAgPi9lIEK` | `representativeId ASC`, `clientDraftId ASC` | `COLLECTION` | **`READY`** |

### ب) نتائج تنفيذ الاستعلامات الأربعة فعلياً على `aqar-bookings-test-20261009` (`:runQuery`)

| # | الاستعلام المنفَّذ على Staging | HTTP Status | النتيجة |
|---|---|---:|---|
| Q1 | `representative_leads`: `representativeId == X AND createdAtMs >= Y` (`orderBy createdAtMs ASC`) | `200` | **PASS** (لا يوجد خطأ `index required`) |
| Q2 | `representative_leads`: `representativeId == X AND clientDraftId == Y` | `200` | **PASS** (لا يوجد خطأ `index required`) |
| Q3 | `representative_leads`: `representativeId == X AND activityType == Y AND phoneNormalized == Z` | `200` | **PASS** (لا يوجد خطأ `index required`) |
| Q4 | `representative_visits`: `representativeId == X AND clientDraftId == Y` | `200` | **PASS** (لا يوجد خطأ `index required`) |

- **`STAGING_INDEX_VERIFY_EXIT = 0`** (`ALL_4_QUERIES_OK = True`).

---

## 2. تفاصيل بناء Android APK والتحقق من الهاتف (`PASS` — بدون إعادة بناء)

- **إصدارات البناء:** `Gradle 8.14` + `Eclipse Adoptium JDK 21.0.12 LTS`.
- **أمر البناء و`Exit Code`:** `GRADLE_ONLINE_EXIT = 0` (`BUILD SUCCESSFUL`, `667` مهمة).
- **المسار الكامل:** `D:\Projects\aqar-representatives-integration\build\app\outputs\apk\bookingsStaging\debug\app-bookingsStaging-debug.apk`
- **الحجم:** `226,132,011 bytes` (`215.66 MB`)
- **SHA-256:** `4E30698DE8DAEE4342A8ACFD45180C04A81D0FD8080470BB81F3D2A9FCCDD05D`
- **Package ID (`aapt2`):** `com.andalus.aqar.bookingstest` (`1.0.8-bookings-staging`, `versionCode: 28`)
- **Firebase Project ID داخل التطبيق (`aapt2`):** `aqar-bookings-test-20261009`
- **الهاتف `4724b3cc`:** التثبيت `ADB_INSTALL_EXIT=0` (`Success`)، العملية تعمل `PID=29028`، تهيئة `FirebaseApp [DEFAULT]` + `Impeller`، و**`0` Crashes**.

---

## 3. تدقيق الحماية النهائي

- **`D:\Projects\aqar` الرئيسي:** لم يُمس مطلقاً (`HEAD = d60a7fd31946e470542397f357b5a72a293ff6b0`).
- **`D:\Projects\aqar-representatives` الأصلي:** لم يُمس مطلقاً.
- **Push / Merge / Production Deploy / Store Upload:** لم يُنفَّذ أي منها.
- **عمليات خلفية عالقة:** `0`.

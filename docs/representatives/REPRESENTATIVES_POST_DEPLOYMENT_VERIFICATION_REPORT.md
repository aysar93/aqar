# REPRESENTATIVES SYSTEM — STAGING POST-DEPLOYMENT VERIFICATION REPORT
## تقرير نشر بيئة Staging والتحقق ما بعد النشر — عقارات الانبار

**التاريخ والوقت:** 2026-12-13 (`16:42 UTC` / `19:42` بتوقيت بغداد)  
**بيئة العمل:** `D:\Projects\aqar-representatives-integration` (`integration/representatives-staging`, `HEAD = d60a7fd31946e470542397f357b5a72a293ff6b0`)  
**مشروع Firebase المستهدف:** `aqar-bookings-test-20261009` *(مشروع Staging مستقل — لم يُستخدم أو يُمس `aqar-9f3f9`)*  
**القرار النهائي:** **`PARTIAL`** *(نجح نشر وتفعيل قواعد `firestore.rules` و`storage.rules` بنسبة 100% على Staging، وتوقف نشر الوظائف الـ 17 عند خطأ مصادقة Firebase CLI داخل الـ Sandbox التزاماً بسياسة الفشل والتوقف في القسم 7)*

---

## 1. ملخص الموارد المنشورة وحالتها (`PASS / BLOCKED / NOT RUN`)

| المورد | الحالة | المعرّف / النتيجة الفعلية | وقت التنفيذ (UTC) | `Exit Code` |
|---|---|---|---|---:|
| فحص ما قبل النشر + لقطة التراجع (`staging_rollback_snapshot.json`) | **PASS** | تأكيد `74` دالة قائمة، `0` تعارضات، وحفظ معرّفات Rulesets السابقة | `2026-12-13T16:40Z` | **`0`** |
| **نشر `firestore.rules` على `aqar-bookings-test-20261009`** | **PASS (ACTIVE)** | Ruleset الجديد: **`af711bb5-9a2e-4fb2-b972-46c38609f6bd`** (السابق: `84cb343f-b0e9-41a8-85fc-57156485d446`) | `2026-12-13T16:42:08Z` | **`0`** |
| **نشر `storage.rules` على `aqar-bookings-test-20261009`** | **PASS (ACTIVE)** | Ruleset الجديد: **`1964dd59-141d-458b-9c01-17b64c0d39d3`** (السابق: `8033ae0a-c2a3-4a2d-b631-b55bf1483ceb`) | `2026-12-13T16:42:14Z` | **`0`** |
| **نشر وظائف المندوبين الـ 17 على `aqar-bookings-test-20261009`** | **BLOCKED** | فشل Firebase CLI برسالة `Authentication Error: Your credentials are no longer valid. Please run firebase login --reauth` (تعذر تجديد OAuth لـ `firebase-tools@15.28.1` على `Node v26.7.0` داخل الـ Sandbox) | `2026-12-13T16:43:18Z` | **`1`** |
| **سلامة الوظائف الـ 74 القائمة على Staging** | **PASS** | `0` تعديلات، `0` عمليات حذف، جميع الوظائف الـ 74 كما هي | — | — |
| **اختبارات ما بعد النشر التشغيلية الحية على Staging (القسم 5)** | **NOT RUN (Blocked)** | متوقفة التزاماً بسياسة الفشل حتى تُنشر الوظائف الـ 17 على `aqar-bookings-test-20261009` | — | — |
| **اختبار الهاتف التفاعلي مع Staging Functions (القسم 6)** | **NOT RUN (Blocked)** | نسخة `com.andalus.aqar.bookingstest` مثبتة ومقلعة سابقاً على `4724b3cc` (`PID=29028`, `0` Crashes)، لكن مسارات المندوبين الحية تتطلب نشر الوظائف الـ 17 أولاً | — | — |

---

## 2. حالة الوظائف الـ 17 المطلوبة (`0/17` منشورة حتى الآن — `BLOCKED`)

جميع الوظائف الـ 17 التالية لم تُنشر بعد على `aqar-bookings-test-20261009` بسبب توقف `firebase deploy` عند المصادقة (`DEPLOY_FUNCTIONS_EXIT=1`):
`promoteUserToRepresentative`, `updateRepresentative`, `manageRepresentativeArea`, `updateRepresentativeSettings`, `createRepresentativeLead`, `updateRepresentativeLead`, `addRepresentativeVisit`, `resolveReferralCode`, `recordReferralAttribution`, `adminVerifyAttribution`, `openRepresentativeDispute`, `resolveRepresentativeDispute`, `onOfficePublishedCommission`, `onBookingVenuePublishedCommission`, `reviewRepresentativeCommission`, `recordRepresentativePayout`, `checkRepresentativeFollowUps`.

---

## 3. سياسة الفشل وخطة التراجع الموثقة (القسم 7)

- **الموارد التي تغيرت فعلياً على Staging `aqar-bookings-test-20261009`:**
  1. `cloud.firestore`: `84cb343f-b0e9-41a8-85fc-57156485d446` ⟹ **`af711bb5-9a2e-4fb2-b972-46c38609f6bd`** (`+92` إضافة فقط، `0` حذف، صفر أثر سلبي على الحجوزات والعقارات والمكاتب والمفضلة والمحادثات والريلز والإدارة).
  2. `firebase.storage/aqar-bookings-test-20261009.firebasestorage.app`: `8033ae0a-c2a3-4a2d-b631-b55bf1483ceb` ⟹ **`1964dd59-141d-458b-9c01-17b64c0d39d3`** (نسخة محصنة تحافظ على جميع المسارات القائمة + مساري المندوبين المعزولين).
- **عدم تنفيذ Rollback تلقائي:** التزاماً بالقسم 7، لم يُنفَّذ Rollback تلقائي لأن القواعد الجديدة آمنة ومحصنة ولا تكسر أي خدمة قائمة؛ وفي حال رغبتك بالتراجع الفوري لقواعد Staging فقط، معرّفات الإصدارات السابقة محفوظة في `staging_rollback_snapshot.json` (`84cb343f-b0e9-41a8-85fc-57156485d446` و`8033ae0a-c2a3-4a2d-b631-b55bf1483ceb`).

---

## 4. الخطوة الوحيدة المطلوبة من نافذة CMD عادية على جهازك لإكمال نشر الوظائف الـ 17 على Staging

بعد `firebase login --reauth` (إن لزم)، نفّذ الأمر التالي حصراً على **`aqar-bookings-test-20261009`**:

```powershell
cd D:\Projects\aqar-representatives-integration
firebase deploy --project aqar-bookings-test-20261009 --only functions:promoteUserToRepresentative,functions:updateRepresentative,functions:manageRepresentativeArea,functions:updateRepresentativeSettings,functions:createRepresentativeLead,functions:updateRepresentativeLead,functions:addRepresentativeVisit,functions:resolveReferralCode,functions:recordReferralAttribution,functions:adminVerifyAttribution,functions:openRepresentativeDispute,functions:resolveRepresentativeDispute,functions:onOfficePublishedCommission,functions:onBookingVenuePublishedCommission,functions:reviewRepresentativeCommission,functions:recordRepresentativePayout,functions:checkRepresentativeFollowUps
```

وبمجرد إبلاغي باكتمال نشر الوظائف الـ 17، سأستأنف فوراً القسمين 5 و6 (اختبارات ما بعد النشر التشغيلية الحية + اختبارات Firebase Auth REST Security + اختبار الهاتف `4724b3cc`)!

---

## 5. تأكيدات الحماية النهائية
- **مشروع الإنتاج `aqar-9f3f9`:** لم يُستخدم ولم يُمس مطلقاً.
- **المشروع الرئيسي `D:\Projects\aqar` والمستودع الأصلي `D:\Projects\aqar-representatives`:** لم يُمسا مطلقاً.
- **لا Push، لا Merge، لا Production Deploy، لا إصدار متجر، لا عمليات خلفية نشطة (`0`).**

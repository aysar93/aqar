# REPRESENTATIVES SYSTEM — STAGING DEPLOYMENT SAFETY AUDIT
## تدقيق سلامة ما قبل النشر على بيئة Staging (`aqar-bookings-test-20261009`)

**تاريخ آخر تحديث:** 2026-12-13 (19:36 بتوقيت بغداد — بعد استكمال المقارنة الحية لـ Firestore Rules وStorage Rules)  
**بيئة التكامل المدقَّقة:** `D:\Projects\aqar-representatives-integration` (`integration/representatives-staging`)  
**مشروع Firebase Staging المستهدف:** `aqar-bookings-test-20261009` *(لا اتصال أو مساس بمشروع الإنتاج `aqar-9f3f9`)*  
**نوع المهمة:** تدقيق قرائي فقط (`READ-ONLY`) — **لم يُنفَّذ أي نشر أو كتابة سحابية.**

---

## ملخص قرارات الجاهزية النهائية لكل مورد

| المورد | الحالة النهائية | الدليل الحي على `aqar-bookings-test-20261009` |
|---|---|---|
| **الوظائف السحابية الـ 17 (`functions/representative_functions.js`)** | **`READY`** | `17/17` مصدّرة من `functions/index.js`، `gcfv2` (`GEN_2`)، `us-central1`، `nodejs24`؛ `0` تعارضات مع الوظائف الـ 74 المنشورة حالياً على Staging؛ `0` أسرار أو اعتماديات جديدة |
| **`firestore.rules` (مقارنة حية سطراً بسطر مع المنشور)** | **`READY`** | Ruleset الحي: `84cb343f-b0e9-41a8-85fc-57156485d446` (`2026-12-06T12:45:27Z`) — `1,460` سطراً حيّاً مقابل `1,552` سطراً محلياً ⟹ **`+92` إضافة فقط و`0` حذف** (إضافات نظام المندوبين فقط!) |
| **`storage.rules` (مقارنة حية سطراً بسطر مع المنشور)** | **`READY`** | Ruleset الحي: `8033ae0a-c2a3-4a2d-b631-b55bf1483ceb` (`2026-11-20T16:34:53Z`) — `96` سطراً حيّاً مقابل `498` سطراً محلياً ⟹ النسخة المحلية Superset محصّن يحافظ على جميع مسارات النسخة الحية مع فحوص `firestore.exists(...)` + مساري المندوبين المعزولين (`+25` سطراً) |
| **اختبارات ما قبل النشر (Local Emulator Backend + Rules + E2E + Booking Regression + Flutter)** | **`READY`** | `44/44` Backend/Rules/E2E/Booking Regression (`Exit Code = 0`) + `50/50` Flutter (`Exit Code = 0`) + `4/4` Staging Indexes `READY` |

---

## 1. مصدر القواعد الحية وآلية الاستخراج القرائي (`READ-ONLY`)

- **الحساب النشط المستخدم للقراءة فقط:** `aysar.aliraqe@gmail.com` عبر `gcloud auth print-access-token` مع ترويسة الحصة القياسية `x-goog-user-project: aqar-bookings-test-20261009` على `https://firebaserules.googleapis.com/v1/projects/aqar-bookings-test-20261009/releases` (دون تغيير أي صلاحية أو إعداد حساب).
- **تاريخ الاستخراج:** `2026-12-13T16:35Z` (`19:35` بتوقيت بغداد).
- **الإصدارات الحية المستخرجة:**
  1. `cloud.firestore` ⟹ `projects/aqar-bookings-test-20261009/rulesets/84cb343f-b0e9-41a8-85fc-57156485d446` (آخر تحديث: `2026-12-06T12:45:27.812644Z`).
  2. `firebase.storage/aqar-bookings-test-20261009.firebasestorage.app` ⟹ `projects/aqar-bookings-test-20261009/rulesets/8033ae0a-c2a3-4a2d-b631-b55bf1483ceb` (آخر تحديث: `2026-11-20T16:34:53.495997Z`).

---

## 2. نتيجة المقارنة الحية سطراً بسطر — `firestore.rules` (`READY`)

- **الإحصاء الدقيق (`LIVE` مقابل `LOCAL`):** `live_lines = 1460` | `local_lines = 1552` | **`added = 92` | `removed = 0`**.
- **الاختلافات الوحيدة بين المنشور الحي والمحلي (3 مقاطع إضافية فقط):**
  1. `users/{userId}` (`allow create`, السطر 764): منع إنشاء حساب جديد بقيم `isRepresentative == true` أو `canManageRepresentativeFinance == true` أو تمرير `representativeCode`/`representativeStatus`.
  2. `users/{userId}` (`allow update`, السطر 781): منع المستخدم من تعديل حقول `isRepresentative`, `representativeCode`, `representativeStatus`, `canManageRepresentativeFinance` ذاتياً.
  3. نهاية الملف (السطور 1473–1550): إضافة `isRepresentativeFinance()`, `isActiveRepresentative()`, وقواعد المجموعات الـ 12 الجديدة (`representative_*`) وجميعها **`allow write: if false;`** (Server-only عبر Cloud Functions) مع قراءة مقيّدة حسب الدور والملكية.
- **التأثير على الحجوزات وبقية خدمات التطبيق:** **صفر (`0`) تغييرات** على قواعد الحجوزات، العقارات، المكاتب، المفضلة، المحادثات، الريلز، الإشعارات، والإدارة القائمة.

---

## 3. نتيجة المقارنة الحية سطراً بسطر — `storage.rules` (`READY`)

- **الإحصاء الدقيق (`LIVE` مقابل `LOCAL`):** `live_lines = 96` | `local_lines = 498` | `added = 444` | `removed = 42`.
- **تحليل جميع الاختلافات بين المنشور الحي (`2026-11-20`) والمحلي:**
  1. **التحصين المسبق في `main` (`d60a7fd`، منذ 2026-11-20 حتى 2026-12-08):**
     - استبدال `active()` / `admin()` بنسخ محمية بـ `firestore.exists(...)` و`isUnblockedData(...)` لمنع أعطال المستند المفقود.
     - الإبقاء على جميع المسارات الحية (`booking_banner_media`, `booking_media`, `booking_reels_media`, `booking_ownership_documents`, `booking_receipts`, `chat_images`, `chat_audio`) مع تشديد فحوص الامتداد والحجم و`ownerId`.
     - إضافة مسارات المشروع المعتمدة اللاحقة: `uploads/public`, `uploads/private`, `booking_dispute_evidence`, ومسارات `pilot/public` المحصورة بشرط `bucket == 'aqar-9f3f9-media-canary'` (لا تنطبق على Staging).
  2. **إضافات نظام المندوبين (`+25` سطراً فقط):**
     - `representative_visit_proofs/{repId}/{fileName}`: قراءة لـ `repId` أو `admin()`؛ إنشاء للمندوب النشط `isActiveRep()` في مجلده فقط (`auth.uid == repId`)، `jpg|jpeg|png` <= `10MB`؛ `update, delete: false`.
     - `representative_payout_receipts/{payoutId}/{fileName}`: قراءة لـ `admin()` أو المندوب صاحب الدفعة؛ إنشاء لـ `admin()` فقط، `jpg|jpeg|png|pdf` <= `10MB`؛ `update, delete: false`.
- **التأثير على الخدمات الحالية:** لا يوجد أي فقدان لمسار أو كسر لصلاحيات صور العقارات أو المكاتب أو المحادثات أو الريلز أو الحجوزات، ولا يُمنح المندوب أي وصول لملفات مستخدم آخر.

---

## 4. تدقيق الوظائف السحابية الـ 17 (`READY`)

- **توافق البيئة:** `functions/package.json` (`engines.node = "24"`, `firebase-admin`, `firebase-functions`, `sharp`) يطابق بيئة Staging الحية (`74` وظيفة، `GEN_2`, `nodejs24`, `us-central1`).
- **التعارضات:** **`0` تعارضات** (`NAME_COLLISIONS_WITH_STAGING = []`).
- **القائمة الكاملة للوظائف الـ 17 (`gcfv2 / us-central1`):**
  `promoteUserToRepresentative`, `updateRepresentative`, `manageRepresentativeArea`, `updateRepresentativeSettings`, `createRepresentativeLead`, `updateRepresentativeLead`, `addRepresentativeVisit`, `resolveReferralCode`, `recordReferralAttribution`, `adminVerifyAttribution`, `openRepresentativeDispute`, `resolveRepresentativeDispute`, `onOfficePublishedCommission`, `onBookingVenuePublishedCommission`, `reviewRepresentativeCommission`, `recordRepresentativePayout`, `checkRepresentativeFollowUps`.

---

## 5. خطة النشر المحدودة والآمنة وخطة التراجع (غير منفّذة — بانتظار موافقة المستخدم الصريحة)

### أ) أمر النشر الآمن على Staging فقط (`aqar-bookings-test-20261009`)
```powershell
cd D:\Projects\aqar-representatives-integration
firebase deploy --project aqar-bookings-test-20261009 --only firestore:rules,storage,functions:promoteUserToRepresentative,functions:updateRepresentative,functions:manageRepresentativeArea,functions:updateRepresentativeSettings,functions:createRepresentativeLead,functions:updateRepresentativeLead,functions:addRepresentativeVisit,functions:resolveReferralCode,functions:recordReferralAttribution,functions:adminVerifyAttribution,functions:openRepresentativeDispute,functions:resolveRepresentativeDispute,functions:onOfficePublishedCommission,functions:onBookingVenuePublishedCommission,functions:reviewRepresentativeCommission,functions:recordRepresentativePayout,functions:checkRepresentativeFollowUps
```

### ب) خطة التراجع السريع (`Rollback` على Staging فقط)
1. **حذف الوظائف الـ 17 فقط** عبر `firebase functions:delete --project aqar-bookings-test-20261009 --force <17 names>` دون المساس بالوظائف الـ 74 القائمة.
2. **استعادة Rulesets الحية السابقة:** إعادة نشر `cloud.firestore` إلى `84cb343f-b0e9-41a8-85fc-57156485d446` و`firebase.storage` إلى `8033ae0a-c2a3-4a2d-b631-b55bf1483ceb` عبر Firebase Console / Rules Release.
3. **حفظ السجلات المالية والتدقيقية:** لا يُحذف أي مستند مالي أو تدقيقي.

---

## 6. تأكيدات الحماية النهائية
- **READ-ONLY بالكامل:** لم يُنفَّذ أي نشر أو كتابة سحابية على `aqar-bookings-test-20261009` أو `aqar-9f3f9`.
- **`D:\Projects\aqar` الرئيسي و`D:\Projects\aqar-representatives` الأصلي:** لم يُمسا مطلقاً.
- **لا Push، لا Merge، لا عمليات خلفية نشطة (`0`).**

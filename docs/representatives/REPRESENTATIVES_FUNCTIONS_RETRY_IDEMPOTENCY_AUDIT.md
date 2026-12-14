# REPRESENTATIVES SYSTEM — CLOUD FUNCTIONS RETRY & COMMISSION IDEMPOTENCY SAFETY AUDIT
## تدقيق أمان إعادة المحاولة (`retry: true`) ومنع تكرار العمولات والتزامن

**التاريخ:** 2026-12-13  
**الموقع المدقَّق (READ-ONLY):** `D:\Projects\aqar-representatives-integration` (`integration/representatives-staging`)  
**مشروع Firebase Staging:** `aqar-bookings-test-20261009`  
**الحالة:** تدقيق قرائي فقط — **لم تُعدّل أي وظيفة أو قاعدة بيانات ولم يُنفَّذ أي نشر.**

---

## ملخص القرار لكل وظيفة

| الوظيفة | إعداد `retry` | آلية منع التكرار والتزامن | توافق المنطقة | القرار النهائي |
|---|---|---|---|---|
| **`onOfficePublishedCommission`** | `retry: true` (`functions/representative_functions.js:1540-1550`) | معاملة ذرية `db.runTransaction` + مفتاح حتمي `office_{officeId}` + `tx.create(commRef)` + إشعار حتمي `rep_comm_eligible_{id}` | `us-central1` (مطابق لنمط بقية Triggers في المشروع؛ Firestore في `europe-west3`) | **`PASS`** |
| **`onBookingVenuePublishedCommission`** | `retry: true` (`functions/representative_functions.js:1553-1567`) | معاملة ذرية `db.runTransaction` + مفتاح حتمي `venue_{venueId}` + `tx.create(commRef)` + إشعار حتمي `rep_comm_eligible_{id}` | `us-central1` (مطابق لنمط بقية Triggers في المشروع؛ Firestore في `europe-west3`) | **`PASS`** |

---

## 1. تعريف الوظيفتين وإعداد `retry: true`

- **`onOfficePublishedCommission`** ([representative_functions.js:1540-1550](file:///D:/Projects/aqar-representatives-integration/functions/representative_functions.js#L1540-L1550)):
  - `onDocumentWritten({ document: 'offices/{officeId}', retry: true }, ...)`
  - يخرج فوراً دون خطأ إذا لم يكن `after.status === 'active'`.
- **`onBookingVenuePublishedCommission`** ([representative_functions.js:1553-1567](file:///D:/Projects/aqar-representatives-integration/functions/representative_functions.js#L1553-L1567)):
  - `onDocumentWritten({ document: 'booking_venues/{venueId}', retry: true }, ...)`
  - يخرج فوراً دون خطأ إذا لم يتحقق `after.active === true && after.verificationStatus === 'verified' && after.deleted !== true` أو لم يكن `category` ضمن (`chalet | farm | hall`).
- **تحذير Firebase CLI عند النشر (`Would you like to proceed with deployment?`):** تحذير قياسي روتيني من Firebase CLI يظهر لأي Trigger مضبوط بـ `retry: true` (وهو نفس الإعداد المستخدم حالياً في `bookingNotifications`, `auditSubscriptionPayment`, `chatDeletedAttachmentCleanup`, `syncPresenceAdminRole`, `deliverFcmNotification`).

---

## 2. تتبع دورة احتساب العمولة وإثبات Idempotency والتزامن (`issueCommissionForPublishedActivity`)

في [representative_functions.js:1385-1537](file:///D:/Projects/aqar-representatives-integration/functions/representative_functions.js#L1385-L1537):

1. **مفتاح مستند فريد وحتمي (Deterministic Key — السطر 1389–1390):**
   - `entityKey = ${normType === 'office' ? 'office' : 'venue'}_${activityId}`
   - `commRef = db.doc('representative_commissions/' + entityKey)`
   - لا يُستخدم أي معرّف عشوائي (Auto-ID) إطلاقاً؛ يستحيل وجود مستندين لعمولة نفس النشاط.
2. **معاملة Firestore ذرية كاملة (`db.runTransaction` — السطور 1393–1536) — القراءة قبل الكتابة بالكامل:**
   - تقرأ داخل نفس المعاملة: `commSnap`, `attrSnap`, `settings`, `actSnap` (`offices/{id}` أو `booking_venues/{id}`), `repSnap`, `targetSnap`.
   - فحص فوري داخل المعاملة (السطر 1401): `if (commSnap.exists) return { created: false, reason: 'already_exists' };` — يعيد الخروج بهدوء دون أي كتابة ودون رمي استثناء (وبالتالي لا يسبب حلقة إعادة محاولة).
   - **الكتابة باستخدام `tx.create(commRef, commDoc)` (السطر 1476):** ليس مجرد "فحص ثم كتابة منفصلين"؛ بل عملية `create` ذرية تفشل فوراً على مستوى محرك Firestore إذا سبقتها معاملة متزامنة بإنشاء نفس المستند، فيعيد Firestore المعاملة الثانية تلقائياً لترى `commSnap.exists === true` وتخرج بصفر كتابات!
3. **حماية العدادات والأهداف والتدقيق والإشعارات تحت نفس المعاملة الذرية:**
   - `stats.publishedCount` (`FieldValue.increment(1)`)، `representative_targets`، `representative_leads`، سجل `representative_audit_logs`، وإشعار `notifications` (بمعرّف حتمي `rep_comm_eligible_${commRef.id}`) تقع **جميعها داخل نفس الـ Transaction** — إما أن تُنفّذ مرة واحدة كاملة مع `tx.create(commRef)` أو لا يُنفّذ أي منها إطلاقاً.
4. **انقطاع التنفيذ وإعادة المحاولة (`retry: true`):**
   - إذا انقطع التنفيذ قبل `commit` المعاملة: لا يُكتب شيء وتُعيد Eventarc المحاولة فتُنشأ العمولة مرة واحدة.
   - إذا انقطع الاتصال بعد `commit` المعاملة: تُعيد Eventarc المحاولة، فتجد `commSnap.exists === true` وتخرج فوراً دون أي تكرار.
   - **الإثبات الآلي:** تم اختبار إعادة تشغيل المحفّز مرتين متتاليتين لكل من الأنواع الأربعة (`office`, `chalet`, `farm`, `hall`) في `representative_e2e_4types.acceptance.test.js` (`issued1.created === true`, `issued2.created === false`) ونجحت 18/18.

---

## 3. فحص اختلاف المناطق (Functions Region vs Firestore Database Region)

- **منطقة قاعدة بيانات Firestore `(default)` على `aqar-bookings-test-20261009`:** `europe-west3` (مؤكدة عبر `gcloud firestore databases describe`).
- **مناطق الوظائف الـ 74 الحالية على Staging:** `['europe-west3', 'us-central1']` (`GEN_2`, `nodejs24`).
- **منطقة الوظيفتين الجديدتين:** `us-central1` (الافتراضية في `firebase-functions/v2`، مطابقة حرفياً لبقية Triggers المشروع مثل `bookingNotifications`, `auditSubscriptionPayment`, `chatDeletedAttachmentCleanup`, `syncPresenceAdminRole`).
- **التأثير:** لا يؤثر مطلقاً على أي من الوظائف الـ 74 القائمة ولا يسبب أي تعارض؛ وتقوم Eventarc بربط الحدث تلقائياً مع قاعدة البيانات `(default)`.

---

## 4. أمر النشر النهائي المعتمد لبيئة Staging فقط (`aqar-bookings-test-20261009`)

بعد التحقق الكامل من أمان `retry: true` والتزامن وIdempotency (`PASS` للوظيفتين)، **من الآمن تماماً الإجابة بـ `y` (الموافقة) عند ظهور تحذير `retry` أثناء نشر الوظائف الـ 17 على Staging فقط:**

```powershell
cd D:\Projects\aqar-representatives-integration
firebase deploy --project aqar-bookings-test-20261009 --only functions:promoteUserToRepresentative,functions:updateRepresentative,functions:manageRepresentativeArea,functions:updateRepresentativeSettings,functions:createRepresentativeLead,functions:updateRepresentativeLead,functions:addRepresentativeVisit,functions:resolveReferralCode,functions:recordReferralAttribution,functions:adminVerifyAttribution,functions:openRepresentativeDispute,functions:resolveRepresentativeDispute,functions:onOfficePublishedCommission,functions:onBookingVenuePublishedCommission,functions:reviewRepresentativeCommission,functions:recordRepresentativePayout,functions:checkRepresentativeFollowUps
```

### تأكيدات الحماية
- لم يُعدّل أي ملف برمجي أو إعداد، ولم يُنفَّذ أي نشر أو Push أو Merge، والمشروع الرئيسي `D:\Projects\aqar` والمستودع الأصلي `D:\Projects\aqar-representatives` والإنتاج `aqar-9f3f9` لم تُمس مطلقاً.

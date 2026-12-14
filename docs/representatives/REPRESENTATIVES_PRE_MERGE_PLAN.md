# REPRESENTATIVES SYSTEM — PRE-MERGE READINESS & SAFE INTEGRATION PLAN
## خطة الجاهزية والدمج الآمن لنظام المندوبين — عقارات الانبار

**تاريخ الإعداد:** 2026-12-13  
**المسار المعزول (Source Worktree):** `D:\Projects\aqar-representatives`  
**الفرع (Source Branch):** `feat/representatives-system`  
**الالتزام الأساس (Baseline HEAD):** `d60a7fd31946e470542397f357b5a72a293ff6b0`  
**المشروع الرئيسي (Target — محمي ولم يُمس):** `D:\Projects\aqar` (`main`)  
**حالة التنفيذ:** خطة تخطيط وجاهزية فقط — **لم يُنفَّذ Merge أو Cherry-pick أو Push أو Deploy.**

---

## 1. قائمة الملفات الكاملة (Inventory)

### أ) الملفات الجديدة (`Created` — لا تتعارض مع أي ملف في `main`)
1. **Backend & Tests (`functions/`):**
   - `functions/representative_policy.js`
   - `functions/representative_functions.js`
   - `functions/representative_policy.test.js`
   - `functions/representative_system.integration.test.js`
   - `functions/representative_rules.integration.test.js`
   - `functions/representative_e2e_4types.acceptance.test.js`
2. **Flutter Models, Services, UI & Tests (`lib/representatives/` & `test/`):**
   - `lib/representatives/models/representative_models.dart`
   - `lib/representatives/services/referral_context_service.dart`
   - `lib/representatives/services/representative_service.dart`
   - `lib/representatives/services/representative_export_service.dart`
   - `lib/representatives/admin/admin_representatives_dashboard.dart`
   - `lib/representatives/admin/admin_rep_detail_screen.dart`
   - `lib/representatives/rep/rep_dashboard_screen.dart`
   - `test/representative_system_test.dart`
3. **التوثيق (`docs/representatives/`):**
   - `REPRESENTATIVES_SYSTEM_ARCHITECTURE.md`
   - `REPRESENTATIVES_DATABASE_SCHEMA.md`
   - `REPRESENTATIVES_SECURITY_MATRIX.md`
   - `REPRESENTATIVES_BUSINESS_RULES.md`
   - `REPRESENTATIVES_UI_UX_GUIDE.md`
   - `REPRESENTATIVES_TEST_REPORT.md`
   - `REPRESENTATIVES_IMPLEMENTATION_REPORT.md`
   - `REPRESENTATIVES_ADMIN_GUIDE.md`
   - `REPRESENTATIVES_FINAL_INDEPENDENT_AUDIT.md`
   - `REPRESENTATIVES_PRE_MERGE_PLAN.md`

### ب) الملفات المعدّلة (`Modified` — 11 ملفاً فقط)
| الملف | حجم التعديل | التداخل مع تعديلات `D:\Projects\aqar` غير الملتزمة |
|---|---:|---|
| `functions/index.js` | `+1` | لا يوجد تداخل |
| `firestore.rules` | `+92` | لا يوجد تداخل |
| `storage.rules` | `+25` | لا يوجد تداخل |
| `lib/office/join_office/join_office_screen.dart` | `+12` | لا يوجد تداخل |
| `lib/providers/user_provider.dart` | `+12` | لا يوجد تداخل |
| `lib/screens/admin/admin_dashboard.dart` | `+9` | لا يوجد تداخل |
| `lib/screens/admin/users_management_screen.dart` | `+129` | لا يوجد تداخل |
| `lib/screens/profile_screen.dart` | `+19` | لا يوجد تداخل |
| `lib/services/deep_link_service.dart` | `+26` | لا يوجد تداخل |
| `lib/widgets/app_drawer.dart` | `+20` | لا يوجد تداخل |
| **`lib/bookings/booking_screen.dart`** | **`+10`** | **تداخل على مستوى الملف فقط (لا يوجد تعارض سطري)** |

---

## 2. تحليل التعارضات المحتملة (Conflict Analysis)

تمت مقارنة تعديلات `D:\Projects\aqar` (إصلاح صلاحيات Admin للحجوزات غير الملتزم حالياً) مع تعديلات `D:\Projects\aqar-representatives` سطراً بسطر:

1. **الملف الوحيد المشترك هو `lib/bookings/booking_screen.dart`:**
   - تعديلات المشروع الرئيسي `D:\Projects\aqar` محصورة في:
     - `@@ -352,2 +352,3 @@` (`_BookingScreenState`)
     - `@@ -3346 +3347 @@` (`_BookingDetailsScreenState`)
   - تعديلات `feat/representatives-system` محصورة في:
     - `@@ -45,0 +46 @@` (`import '../representatives/services/referral_context_service.dart';`)
     - `@@ -5644,0 +5646,7 @@` (`_BookingVenueEditorState`: استدعاء `ReferralContextService.attachPendingReferralToActivity`)
     - `@@ -5711,0 +5720,2 @@` (`_BookingVenueEditorState`: إضافة `ReferralAttributionBanner`)
   - **الخلاصة:** المسافة بين المقاطع تتجاوز `2,300` سطر؛ لا يوجد أي تعارض سطري (Zero Line-Level Conflict)، ويجب تنفيذ **الالتزام (Commit) أو أخذ نسخة احتياطية كاملة** لتعديلات الحجوزات في `D:\Projects\aqar` قبل تنفيذ أي دمج مستقبلي، مع دمج المقاطع بوضوح دون استبدال الملف بالكامل.
2. **بقية الملفات الـ 10 المعدّلة (`functions/index.js`, `firestore.rules`, `storage.rules`, `users_management_screen.dart`, `user_provider.dart`, `deep_link_service.dart`, `join_office_screen.dart`, `admin_dashboard.dart`, `app_drawer.dart`, `profile_screen.dart`):** نظيفة تماماً وبنسبة تعارض `0%` مع `HEAD = d60a7fd`.
3. **`pubspec.yaml` و`pubspec.lock`:** غير معدّلين مطلقاً (`0` تغييرات).

---

## 3. استراتيجية وترتيب الدمج المرحلي (Phased Integration Order)

> **شرط مسبق إلزامي قبل الخطوة 1:** أخذ نسخة احتياطية كاملة من `D:\Projects\aqar` + حسم/التزام تعديلات الحجوزات الحالية على `main` في Commit مستقل حتى يكون `git status` نظيفاً.

| المرحلة | النطاق المدموج | التبعيات | بوابة الاختبار الإلزامية قبل الانتقال |
|---|---|---|---|
| **1. Backend Functions** | `functions/representative_policy.js`, `functions/representative_functions.js`, `functions/index.js` | لا توجد | `node --check functions/index.js` + `node --test functions/representative_policy.test.js` (`4/4 PASS`) |
| **2. Firestore Rules + Indexes** | `firestore.rules` + إضافة الفهارس المركّبة الـ 4 في `firestore.indexes.json` | المرحلة 1 | `representative_rules.integration.test.js` (اختبارات Firestore: `3/3 PASS`) |
| **3. Storage Rules** | `storage.rules` (`representative_visit_proofs` + `representative_payout_receipts`) | المرحلة 2 | `representative_rules.integration.test.js` (اختبارات Storage: `1/1 PASS` مع `NO_PROXY`) |
| **4. Models & Services** | `lib/representatives/models/*`, `lib/representatives/services/*`, `lib/providers/user_provider.dart` | المراحل 1–3 | `flutter analyze lib/representatives/models lib/representatives/services lib/providers/user_provider.dart` (`0 issues`) |
| **5. واجهات الإدارة والمندوب** | `lib/representatives/admin/*`, `lib/representatives/rep/*`, `admin_dashboard.dart`, `users_management_screen.dart`, `app_drawer.dart`, `profile_screen.dart` | المرحلة 4 | `flutter analyze lib/representatives` (`0 issues`) + `test/admin_payment_account_settings_test.dart` + `test/theme_toggle_drawer_reels_test.dart` |
| **6. نقاط الإحالة في الأنشطة** | `join_office_screen.dart` + المقاطع الـ 3 فقط في `lib/bookings/booking_screen.dart` | المرحلة 4 | `flutter test test/booking_phase_two_test.dart test/booking_polish_test.dart test/booking_steps_indicator_test.dart test/phase10_booking_favorites_test.dart` |
| **7. Deep Links** | `lib/services/deep_link_service.dart` | المرحلة 4 | `flutter test test/notification_route_coordinator_test.dart` + اختبارات تحليل الروابط في `representative_system_test.dart` |
| **8. اختبارات النظام الكاملة** | `test/representative_system_test.dart` + `functions/representative_*.test.js` | المراحل 1–7 | `flutter test test/representative_system_test.dart` (`5/5 PASS`) + `18/18` Backend/Rules/E2E + `26/26` Booking Regression (`Exit Code = 0`) |

---

## 4. خطة Firebase الآمنة (Staging أولاً — Production لاحقاً بموافقة مستقلة)

| العنصر | التفاصيل الدقيقة | التأثير على الأنظمة الحالية |
|---|---|---|
| **Firestore Rules** | إضافة دوال `isRepresentativeFinance()`, `isActiveRepresentative()`، حماية حقول المندوب/المالية من الترقية الذاتية على `users/{userId}`، وقواعد القراءة ومنع الكتابة المباشرة لـ 12 مجموعة `representative_*` | لا تعدّل قواعد `bookings`, `booking_venues`, `offices`, `properties`, `notifications` القائمة |
| **Storage Rules** | إضافة مسارين معزولين: `representative_visit_proofs/{repId}/{fileName}` و`representative_payout_receipts/{payoutId}/{fileName}` | معزولان تماماً عن `booking_receipts/**` و`uploads/**` |
| **Cloud Functions الجديدة (17 تصديراً)** | 14 Callable (`promoteUserToRepresentative`, `updateRepresentative`, `manageRepresentativeArea`, `updateRepresentativeSettings`, `createRepresentativeLead`, `updateRepresentativeLead`, `addRepresentativeVisit`, `resolveReferralCode`, `recordReferralAttribution`, `adminVerifyAttribution`, `openRepresentativeDispute`, `resolveRepresentativeDispute`, `reviewRepresentativeCommission`, `recordRepresentativePayout`) + 2 Triggers (`onOfficePublishedCommission`, `onBookingVenuePublishedCommission`) + 1 Scheduled (`checkRepresentativeFollowUps`) | لا تعدّل أي دالة حجز أو عقارات أو إشعارات قائمة؛ الـ Triggers تقرأ فقط وتكتب في `representative_*` و`notifications` |
| **المتغيرات والإعدادات** | مستند Firestore واحد: `representative_settings/config` (`rateVersion: 1`, `commissionRates: { office: 5000, chalet: 7500, farm: 7500, hall: 10000 }`, `unverifiedProtectionHours: 48`, `verifiedProtectionDays: 14`). لا يتطلب متغيرات بيئة أو أسرار جديدة | صفر تغيير في مفاتيح أو أسرار المشروع |
| **صلاحيات حسابات الإدارة** | تعتمد على `users/{uid}.isAdmin == true` (موجود مسبقاً) + علم اختياري `canManageRepresentativeFinance == true` (يُمنح من الخادم فقط) | متوافق 100% مع حسابات الإدارة الحالية |
| **الفهارس المركّبة المطلوبة (`firestore.indexes.json`)** | **4 فهارس مركّبة مطلوبة قبل التشغيل على Staging/Production:**<br>1) `representative_leads`: `(representativeId ASC, createdAtMs ASC)`<br>2) `representative_leads`: `(representativeId ASC, clientDraftId ASC)`<br>3) `representative_leads`: `(representativeId ASC, activityType ASC, phoneNormalized ASC)`<br>4) `representative_visits`: `(representativeId ASC, clientDraftId ASC)` | إضافة فهارس فقط لمجموعات جديدة (لا تعديل على فهارس المجموعات الحالية) |
| **التأثير على الحجوزات والإشعارات** | الحجوزات: لا تغيير في دورة الحجز أو المالية أو البوابات. الإشعارات: تستخدم نفس مجموعة `notifications` الحالية (`enqueueNotification`) | متوافق بالكامل وتم إثباته بـ `26/26` Booking Regression و`45/45` Cross-Cutting Flutter Tests |

### آلية اختبار Staging المستقلة تماماً عن Production (`aqar-9f3f9`)
1. استخدام مشروع Firebase Staging المنفصل فقط (`--project <STAGING_PROJECT_ID>` — **ممنوع** استخدام `aqar-9f3f9`).
2. نشر الفهارس + القواعد + وظائف المندوبين الـ 17 حصراً على Staging عبر `--only firestore:indexes,firestore:rules,storage,functions:promoteUserToRepresentative,...`.
3. تشغيل نسخة Flutter Staging المرتبطة بـ Staging فقط دون لمس Production flavor.

---

## 5. خطة التراجع الآمن (`Rollback Plan`)

> **القاعدة الذهبية:** يُمنع حذف أي مستند في `representative_commissions`, `representative_payouts`, `representative_attributions`, `representative_audit_logs` أو أي سجل مالي/تاريخي أثناء التراجع.

1. **تعطيل واجهات النظام فوراً (Zero-Downtime Kill Switch):**
   - إزالة/إخفاء بطاقة «إدارة المندوبين» ورابط «لوحة المندوب» و`ReferralAttributionBanner` عبر التراجع عن Commit الدمج في التطبيق أو عبر تحديث نسخة التطبيق، مع بقاء بقية التطبيق عاملاً بشكل طبيعي.
2. **إعادة وظائف Cloud Functions السابقة:**
   - إيقاف/حذف وظائف المندوبين الـ 17 فقط (`firebase functions:delete ...`) دون لمس وظائف الحجوزات أو العقارات؛ مع بقاء جميع البيانات محفوظة في Firestore.
3. **استعادة Rules السابقة:**
   - إعادة نشر نسخة `firestore.rules` و`storage.rules` من Commit ما قبل الدمج (`d60a7fd`) — عندها تُغلق المجموعات الجديدة تلقائياً بقاعدة الرفض الافتراضي (`allow read, write: if false`).
4. **حماية المستندات المالية والتاريخية ومنع تكرار الصرف:**
   - تبقى جميع العمولات المستحقة (`Eligible`/`Approved`/`Paid`) والدفعات (`representative_payouts`) وسجلات التدقيق (`representative_audit_logs`) محفوظة كما هي في Firestore.
   - بفضل المعرفات الحتمية للعمولات (`${activityType}_${activityId}`) وفحص `status !== 'Paid'` داخل المعاملة الذرية، عند إعادة التفعيل لاحقاً يستحيل تكرار إنشاء أو صرف أي عمولة سابقة.

---

## 6. خطة قبول Staging (`Staging UAT Scenarios`)

يجب اجتياز جميع السيناريوهات الـ 13 التالية عملياً على بيئة Staging قبل التفكير في Production:

1. **ترقية مستخدم حالي إلى مندوب:** من `UsersManagementScreen` ⟹ التحقق من بقاء نفس `Firebase Auth UID` وظهور `لوحة المندوب` له فقط.
2. **آلية إضافة مندوب جديد:** تسجيل حساب مستخدم جديد بالطريقة المعتمدة ثم ترقيته من الإدارة ⟹ الحصول على كود فريد `REP-XXXXXX` ورابط وQR.
3. **إحالة مكتب عقاري (`office`):** فتح الرابط/الكود ⟹ تقديم طلب عبر `JoinOfficeScreen` ⟹ تأكيد المالك للإحالة.
4. **إحالة شاليه (`chalet`):** عبر `BookingVenueEditor` + `ReferralAttributionBanner` ⟹ تأكيد المالك.
5. **إحالة مزرعة (`farm`):** عبر `BookingVenueEditor` ⟹ تأكيد المالك.
6. **إحالة قاعة مناسبات (`hall`):** عبر `BookingVenueEditor` ⟹ تأكيد المالك.
7. **التحقق من عدم نشوء عمولة قبل النشر:** فحص `representative_commissions` أثناء حالة `pending` ⟹ `0` عمولات.
8. **موافقة الإدارة والنشر الفعلي:** نشر الأنشطة الـ 4 ⟹ نشوء عمولة واحدة لكل نشاط (`5,000` / `7,500` / `7,500` / `10,000` د.ع) وعدم تكرارها عند إعادة حفظ النشاط.
9. **مراجعة العمولة وصرفها:** اعتماد العمولات من `AdminRepresentativesDashboard` وتسجيل دفعة صرف (`Payout`) مع رفع إيصال والتحقق من ظهوره للمدير والمندوب فقط.
10. **تصدير التقارير:** تصدير CSV (UTF-8 BOM يُفتح سليماً في Excel بالعربية) وكشف PDF عربي RTL من شاشة تفاصيل المندوب.
11. **اختبار الصلاحيات السلبية:** محاولة المندوب قراءة بيانات مندوب آخر، اعتماد/صرف عمولته، تعديل بيانات نشاط مالك، أو قراءة `booking_receipts` ⟹ مرفوضة جميعاً.
12. **اختبار التجميد وإعادة التفعيل والإنهاء:** تجميد المندوب (منع إضافة ليدات/زيارات فوراً)، إعادة التفعيل، ثم الإنهاء (عودته لمستخدم عادي مع حفظ سجلاته وعمولاته).
13. **اختبار Android + iOS + RTL:** التحقق من اتجاه RTL، عدم انعكاس `LtrTokenText` (الأكواد والهواتف والروابط)، عدم وجود Overflow على شاشات صغيرة (`360px`) وكبيرة، واستمرارية كود الإحالة عبر Deep Links (`aqar://ref/...` و`https://.../ref/?code=...`).

---

## 7. المخاطر المتبقية وقرار الجاهزية

### المخاطر المتبقية (Mitigated / Tracked)
1. **الفهارس المركّبة الـ 4 في `firestore.indexes.json`:** يجب إضافتها ونشرها على Staging/Production قبل تشغيل `createRepresentativeLead`, `addRepresentativeVisit`, `recordReferralAttribution` لتجنب خطأ `FAILED_PRECONDITION: requires an index`.
2. **التعديلات غير الملتزمة في `D:\Projects\aqar`:** يجب التزام/حفظ تعديلات إصلاح صلاحيات Admin للحجوزات على `main` قبل دمج `feat/representatives-system` حتى لا يحدث خلط في `lib/bookings/booking_screen.dart`.
3. **الخطأ القديم في `tool/booking_offline_preview_main.dart:465`:** لا يؤثر على بناء الإنتاج ولا على نظام المندوبين، لكنه يسبب فشل `flutter analyze` العام و5 اختبارات Preview قديمة؛ يُعالج في مهمة منفصلة خارج نطاق المندوبين.

### قرار الجاهزية النهائي
**READY FOR CONTROLLED MERGE & STAGING UAT** — بشرط الالتزام بترتيب المراحل الثماني، حسم تعديلات `main` أولاً، وإضافة الفهارس المركّبة الـ 4 في `firestore.indexes.json` قبل نشر Staging.

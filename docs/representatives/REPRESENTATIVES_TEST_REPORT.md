# REPRESENTATIVES TEST REPORT — عقارات الانبار

**التاريخ:** 2026-12-13  
**بيئة الاختبار:** Worktree معزول `D:\Projects\aqar-representatives` — مشروع محاكي معزول `demo-aqar` (Firestore `127.0.0.1:8185`, Storage `127.0.0.1:9198`).  
**ملاحظة السلامة:** لم يُمس المشروع الرئيسي `D:\Projects\aqar` ولم يُتصل ببيئة الإنتاج `aqar-9f3f9`.

---

## 1. ملخص نتائج الاختبارات المنفذة فعلياً

| المجموعة | الملف | عدد الاختبارات | النتيجة | المدة |
|---|---|---:|---|---|
| سياسات المندوبين (Unit) | `functions/representative_policy.test.js` | 4 | **4/4 PASS** | ~10ms |
| التكامل الكامل (Emulator Integration) | `functions/representative_system.integration.test.js` | 4 | **4/4 PASS** | ~3.3s |
| قواعد Firestore وStorage الحية | `functions/representative_rules.integration.test.js` | 4 | **4/4 PASS** | ~2.3s |
| اختبارات تراجع الحجوزات (Regression) | `booking_policy.test.js`, `booking_recipient_matrix.test.js`, `booking_functions.integration.test.js`, `booking_finance_integrity.integration.test.js` | 26 | **26/26 PASS** | — |
| **إجمالي الخلفية والقواعد (Backend + Rules)** | **7 ملفات اختبار** | **38** | **38/38 PASS (0 FAIL)** | — |

---

## 2. تفاصيل تغطية اختبارات نظام المندوبين (12/12 PASS)

### أ) اختبارات الوحدة (`representative_policy.test.js` — 4/4 PASS)
1. تطبيع أرقام الهواتف العراقية (أرقام عربية/فارسية + صيغ `07`, `+964`, `00964`).
2. كشف التكرار متعدد العوامل: منع نفس النشاط والسماح لنفس المالك بامتلاك عدة أنشطة مستقلة.
3. نوافذ الحماية: 48 ساعة للّيد غير الموثق و14 يوماً للّيد الموثق.
4. تعرفة العمولات المرقّمة بالإصدار للأنواع الأربعة ومنع الانتقالات غير الصالحة في آلة الحالة.

### ب) اختبارات التكامل على المحاكي (`representative_system.integration.test.js` — 4/4 PASS)
1. ترقية مستخدم موجود بنفس `UID`، منع غير المخوّلين، التجميد/إعادة التفعيل/الإنهاء مع بقاء السجلات التاريخية.
2. إدارة الليدز، منع التكرار عند مزامنة المسودات أوفلاين (`clientDraftId`)، كشف التكرار غير المسرّب لبيانات المندوب المنافس، ودعم تعدد الأنشطة للمالك الواحد.
3. الإحالة بالطريقة A، منع الإحالة الذاتية (`Anti-Self-Referral`)، محرك العمولات عند النشر الفعلي فقط (`PUBLISHED`)، عدم التكرار (Idempotency)، وثبات إصدار التعرفة عند التعديل.
4. فتح النزاع وتجميد العمولة تلقائياً، حل النزاع دون عمولة مكررة، واعتماد/صرف العمولات المالية مع التحقق من الصلاحيات.

### ج) اختبارات قواعد الأمان الحية (`representative_rules.integration.test.js` — 4/4 PASS)
1. Firestore Rules: منع غير المسجلين والمستخدمين العاديين من الترقية الذاتية أو قراءة مجموعات المندوبين.
2. Firestore Rules: قراءة المندوب لبياناته فقط، منعه من قراءة بيانات مندوب آخر أو `representative_audit_logs`، ومنع أي كتابة مباشرة من العميل.
3. Firestore Rules: نطاقات قراءة `Admin` و`Finance` و`Owner` مع بقاء الكتابة Server-only.
4. Storage Rules: رفع المندوب النشط لإثبات زيارته وقراءته (`200`)، رفض MIME/امتداد غير مصرح أو مندوب موقوف (`403`)، منع مندوب آخر من الرفع أو القراءة في مجلده (`403`)، منع المندوب من قراءة `booking_receipts` (`403`)، ورفع `Admin` لإيصال الصرف وقراءته للمدير والمندوب المعني فقط.

---

## 3. عيوب حقيقية اكتُشفت وأُصلحت أثناء الاختبار

1. **خطأ Firestore `undefined` في `updateRepresentativeSettings` (`functions/representative_functions.js`):** عند تحديث التعرفة لأول مرة على مستند إعدادات لا يحتوي حقل `commissionRates` مسبقاً، كان `oldValue.commissionRates` يساوي `undefined`. تم إصلاحه بقيمة افتراضية آمنة (`prev.commissionRates ?? policy.DEFAULT_COMMISSION_RATES` و`prev.rateVersion ?? 1`).
2. **توجيه حلقة التخزين في المحاكي (`NO_PROXY`):** كان متغير البيئة `HTTP_PROXY` في بيئة التشغيل يحول اتصالات Storage Emulator الداخلية إلى `127.0.0.1:8185` (Firestore) عبر البروكسي، وتم التحقق من قواعد Storage الحقيقية بعد تمرير `NO_PROXY=127.0.0.1,localhost`.

---

## 4. حالة اختبارات Flutter (`test/representative_system_test.dart`) — إفصاح شفاف

- تم كتابة ملف اختبارات Flutter الكامل `test/representative_system_test.dart` (يغطي النماذج، `LtrTokenText` داخل RTL، `ReferralContextService` وحفظ `SharedPreferences`، و`ReferralAttributionBanner`).
- تم فحص السلامة النحوية لجميع ملفات Dart الجديدة والمعدلة عبر `dart format --output=none`.
- **قيد بيئة التشغيل المعزولة (Sandbox):** ذاكرة Pub Cache المحلية على القرص `C:` تفتقد بعض الحزم المحذوفة أثناء تنظيف `C:` سابقاً (119/229 حزمة من `pubspec.lock`)، ويحجب بروكسي الـ Sandbox الوصول إلى `pub.dev` (TLS error)، لذا لم يُشغّل `flutter pub get && flutter test` من داخل هذه الجلسة المعزولة.
- **الأمر المطلوب تشغيله من نافذة CMD عادية على جهازك:**
  ```powershell
  cd D:\Projects\aqar-representatives
  flutter pub get
  flutter analyze lib/representatives test/representative_system_test.dart
  flutter test test/representative_system_test.dart
  ```

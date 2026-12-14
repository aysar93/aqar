# REPRESENTATIVES BUSINESS RULES — عقارات الانبار

توثّق هذه الوثيقة قواعد العمل المطبقة فعلياً في `functions/representative_policy.js` و`functions/representative_functions.js`.

---

## 1. تطبيع بيانات الإدخال (Normalization)

- **أرقام الهواتف العراقية:** تحويل الأرقام العربية/الفارسية (`٠-٩`, `۰-۹`)، إزالة المسافات والرموز، وتوحيد الصيغ `07XXXXXXXXX`, `7XXXXXXXXX`, `9647XXXXXXXXX`, `009647XXXXXXXXX`, `+9647XXXXXXXXX` إلى الصيغة الموحدة `+9647XXXXXXXXX`.
- **النصوص العربية:** توحيد الهمزات (`أ/إ/آ -> ا`)، التاء المربوطة (`ة -> ه`)، الياء (`ى -> ي`)، إزالة التشكيل والتطويل، وتوحيد المسافات لمطابقة أسماء الأنشطة بدقة.

---

## 2. محرك كشف التكرار متعدد العوامل (Multi-Factor Duplicate Detection)

يُقيّم النظام التكرار بناءً على أربعة عوامل مجتمعة:
1. رقم الهاتف الموحّد (`ownerPhoneNormalized`)
2. نوع النشاط (`activityType`: `office | chalet | farm | hall`)
3. اسم النشاط المطبّع (`businessNameNormalized`)
4. المنطقة (`areaId`)

**القاعدة الذهبية:**
- نفس رقم الهاتف + **نفس** نوع النشاط + (نفس الاسم المطبّع أو نفس المنطقة) داخل نافذة حماية سارية ⟹ **مكرر (Duplicate)** ويُرفض دون كشف هوية المندوب السابق.
- نفس صاحب النشاط (نفس رقم الهاتف) ولكن **نشاط مختلف** (مثلاً: يملك مكتباً عقارياً ومزرعة، أو شاليهين مختلفين باسمين مختلفين) ⟹ **مسموح (Allowed)** ويُعامل كنشاط مستقل بعمولته المستقلة.

---

## 3. نوافذ الحماية (Protection Windows)

- **ليد غير موثّق بزيارة (`unverified`):** محمي لمدة **48 ساعة** (`unverifiedProtectionHours = 48`).
- **ليد موثّق بزيارة أو تفاعل (`visited` / `verified`):** محمي لمدة **14 يوماً** (`verifiedProtectionDays = 14`).
- بعد انتهاء نافذة الحماية دون تسجيل أو نشر، تقوم الوظيفة المجدولة `checkRepresentativeFollowUps` بتحديث الحالة وإرسال تنبيه للمندوب أو تحرير الحجز.

---

## 4. آلية النسب (Attribution — BOTH)

1. **Method A — رابط / كود / QR الإحالة:**
   - صيغ مدعومة: `REP-XXXXXX`، `aqar://ref/REP-XXXXXX`، `https://aysar93.github.io/aqar-pages/ref/?code=REP-XXXXXX`.
   - يُحفظ الكود محلياً في `SharedPreferences` ويبقى مرفقاً أثناء انتقال صاحب النشاط عبر شاشات تسجيل الدخول وإنشاء الحساب حتى تقديم الطلب (`JoinOfficeScreen` أو `BookingVenueEditor`).
   - عند تقديم الطلب، يُستدعى `recordReferralAttribution` لتسجيل الإحالة رسمياً ومنع الإحالة الذاتية.
2. **Method B — التحقق والتوثيق الإداري:**
   - يتيح لـ `Admin` توثيق أو تعديل أو رفض نسب أي نشاط عبر `adminVerifyAttribution` مع إلزامية ذكر السبب، وتُحفظ كل التغييرات في `history` وفي `representative_audit_logs`.

---

## 5. محرك العمولات والتعرفة المرقّمة بالإصدار (Commission Engine)

### 5.1 شرط الاستحقاق الحصري (`PUBLISHED`)
لا تُنشأ العمولة عند إضافة ليد أو تسجيل مستخدم أو إرسال طلب، بل **حصراً** عند النشر الفعلي من طرف الخادم:
- `onOfficePublishedCommission`: عند انتقال `offices/{officeId}.status` إلى `'active'`.
- `onBookingVenuePublishedCommission`: عند تحقق `booking_venues/{venueId}.active === true && verificationStatus === 'verified'`.

### 5.2 التعرفة الافتراضية (Version 1)
| نوع النشاط | القيمة (IQD) |
|---|---|
| مكتب عقاري (`office`) | 5,000 د.ع |
| شاليه (`chalet`) | 7,500 د.ع |
| مزرعة (`farm`) | 7,500 د.ع |
| قاعة مناسبات (`hall`) | 10,000 د.ع |

### 5.3 ثبات الإصدار وعدم التكرار (Idempotency & Rate Versioning)
- معرّف مستند العمولة حتمي: `${activityType}_${activityId}`. إعادة تشغيل الـ Trigger أو إعادة نشر النشاط لا تنشئ عمولة ثانية أبداً.
- عند تحديث التعرفة عبر `updateRepresentativeSettings`، يرتفع `rateVersion`، وتُطبّق الأسعار الجديدة على الأنشطة المنشورة لاحقاً فقط، دون المساس بأي عمولة سابقة.

### 5.4 دورة حياة العمولة (State Machine)
- `Pending -> Approved | Rejected | Frozen`
- `Frozen -> Pending | Approved | Rejected` (بعد حل النزاع من الإدارة)
- `Approved -> Paid | Reversed`
- `Paid -> Reversed` (استرداد إداري استثنائي مع سبب وتدقيق)
- يُمنع صرف عمولة غير معتمدة (`Approved`) أو مجمدة (`Frozen`) أو مدفوعة مسبقاً (`Paid`).

# REPRESENTATIVES SECURITY MATRIX — عقارات الانبار

يعتمد نظام المندوبين على مبدأ **أقل صلاحية ممكنة (Least Privilege)** و**الكتابة من طرف الخادم حصراً (Server-Authoritative Writes)**، وقد تم التحقق من جميع قواعد `firestore.rules` و`storage.rules` فعلياً على محاكي Firebase المعزول (`demo-aqar`).

---

## 1. مصفوفة الصلاحيات في Firestore (`firestore.rules`)

| المجموعة / المستند | غير مسجل | مستخدم عادي | صاحب نشاط (Owner) | مندوب نشط (`active`) | مندوب موقوف/منتهي | مسؤول مالية (`Finance`) | مدير (`Admin`) |
|---|---|---|---|---|---|---|---|
| `users/{uid}` (حقول المندوب/المالية) | قراءة ❌ / كتابة ❌ | تعديل ذاتي ❌ (محظور) | تعديل ذاتي ❌ | تعديل ذاتي ❌ | تعديل ذاتي ❌ | تعديل عبر CF ❌ | عبر CF فقط ✅ |
| `representatives/{repId}` | ❌ | ❌ | ❌ | قراءة ملفه فقط ✅ | قراءة ملفه فقط ✅ | قراءة الكل ✅ | قراءة الكل ✅ |
| `representative_areas/{id}` | ❌ | ❌ | ❌ | قراءة ✅ | ❌ | قراءة ✅ | قراءة ✅ |
| `representative_settings/config` | ❌ | ❌ | ❌ | قراءة ✅ | ❌ | قراءة ✅ | قراءة ✅ |
| `representative_leads/{id}` | ❌ | ❌ | ❌ | قراءة ليداته فقط ✅ | قراءة ليداته فقط ✅ | ❌ | قراءة الكل ✅ |
| `representative_lead_locks/{id}` | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ (Server-only) |
| `representative_visits/{id}` | ❌ | ❌ | ❌ | قراءة زياراته فقط ✅ | قراءة زياراته فقط ✅ | ❌ | قراءة الكل ✅ |
| `representative_referrals/{id}` | ❌ | ❌ | قراءة إحالة نشاطه ✅ | قراءة إحالاته ✅ | قراءة إحالاته ✅ | قراءة ✅ | قراءة الكل ✅ |
| `representative_attributions/{id}` | ❌ | ❌ | قراءة نسب نشاطه ✅ | قراءة نسبه ✅ | قراءة نسبه ✅ | قراءة ✅ | قراءة الكل ✅ |
| `representative_commissions/{id}` | ❌ | ❌ | ❌ | قراءة عمولاته فقط ✅ | قراءة عمولاته فقط ✅ | قراءة الكل ✅ | قراءة الكل ✅ |
| `representative_payouts/{id}` | ❌ | ❌ | ❌ | قراءة دفعاته فقط ✅ | قراءة دفعاته فقط ✅ | قراءة الكل ✅ | قراءة الكل ✅ |
| `representative_disputes/{id}` | ❌ | ❌ | قراءة نزاع نشاطه ✅ | قراءة نزاعاته فقط ✅ | قراءة نزاعاته فقط ✅ | قراءة ✅ | قراءة الكل ✅ |
| `representative_audit_logs/{id}` | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | قراءة الكل ✅ |
| **الكتابة المباشرة من العميل على أي مجموعة** | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ (عبر Cloud Functions فقط) |

---

## 2. مصفوفة الصلاحيات في Storage (`storage.rules`)

| المسار | القراءة (`read`) | الإنشاء (`create`) | التعديل / الحذف (`update, delete`) | القيود الفنية |
|---|---|---|---|---|
| `representative_visit_proofs/{repId}/{fileName}` | المندوب صاحب `repId` أو `Admin` | المندوب النشط (`isActiveRep()`) في مجلده فقط (`auth.uid == repId`) | محظور ❌ (`false`) | الامتداد `jpg\|jpeg\|png`، النوع `image/jpeg\|image/png`، الحجم `<= 10MB`، `resource == null` |
| `representative_payout_receipts/{payoutId}/{fileName}` | `Admin` أو المندوب صاحب الدفعة (`representative_payouts/{payoutId}.representativeId == auth.uid`) | `Admin` فقط (`admin()`) | محظور ❌ (`false`) | الامتداد `jpg\|jpeg\|png\|pdf`، النوع `image/jpeg\|image/png\|application/pdf`، الحجم `<= 10MB`، `resource == null` |
| `booking_receipts/**` (إيصالات الزبائن والملاك) | محظور على المندوبين ❌ | محظور على المندوبين ❌ | محظور ❌ | عزل تام بين بيانات الحجوزات وبيانات المندوبين |

---

## 3. الضوابط الأمنية في Cloud Functions (`representative_functions.js`)

1. **التحقق من الهوية والصلاحية من قاعدة البيانات (Server-Side RBAC):** لا تُقبل أي صلاحية قادمة من التطبيق؛ يتم فحص `users/{uid}` داخل المعاملة (`isAdmin`, `canManageRepresentativeFinance`, `isRepresentative`, `representativeStatus`, `!isBlocked`).
2. **منع الإحالة الذاتية (Anti-Self-Referral):** إذا كان `ownerUid === representativeId` يُرفض النسب وتُمنع العمولة.
3. **منع الترقية الذاتية (Anti-Self-Promotion):** `firestore.rules` يمنع العميل من إدراج أو تعديل `isRepresentative`, `representativeStatus`, `representativeCode`, `canManageRepresentativeFinance` عند إنشاء أو تحديث `users/{uid}`.
4. **منع تسريب بيانات المندوبين المنافسين:** عند اكتشاف ليد مكرر (`duplicate`)، تُرجع الدالة حالة تكرار محايدة دون كشف اسم أو كود أو رقم المندوب الآخر.
5. **تجميد العمولات أثناء النزاع:** فتح نزاع (`openRepresentativeDispute`) يجمّد العمولة تلقائياً (`Frozen`) ويمنع اعتمادها أو صرفها حتى يحلها `Admin`.
6. **سجل تدقيق غير قابل للتعديل:** كل عملية ترقية، تعديل تعرفة، تحقق إداري (Method B)، حل نزاع، اعتماد عمولة، أو صرف مالي تُسجل في `representative_audit_logs`.

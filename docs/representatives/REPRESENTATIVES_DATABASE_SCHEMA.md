# REPRESENTATIVES DATABASE SCHEMA — عقارات الانبار

جميع مجموعات نظام المندوبين الـ 12 محكومة بسياسة **Server-Authoritative Writes** (لا يُسمح للعميل بالكتابة المباشرة عليها في `firestore.rules`؛ كل كتابة تتم عبر Cloud Functions الموثّقة).

---

## 1. الحقول المضافة على `users/{uid}`

| الحقل | النوع | الوصف | حماية الكتابة |
|---|---|---|---|
| `isRepresentative` | `bool` | هل المستخدم مندوب | Server-only (ممنوع تعديله من العميل) |
| `representativeStatus` | `string` | `active` \| `suspended` \| `inactive` \| `terminated` | Server-only |
| `representativeCode` | `string` | كود الإحالة الفريد مثل `REP-XXXXXX` | Server-only |
| `canManageRepresentativeFinance` | `bool` | صلاحية مسؤول مالية المندوبين | Server-only |

---

## 2. المجموعات الـ 12 لنظام المندوبين

### 2.1 `representatives/{uid}`
المستند التعريفي للمندوب (بنفس `uid` حساب المستخدم الأصلي).
- `uid`, `name`, `phone`, `email`, `representativeCode` (`REP-XXXXXX`)
- `status`: `active | suspended | inactive | terminated`
- `assignedAreas`: `string[]` (رموز/معرفات المناطق المسندة)
- `monthlyTarget`: `number` (الهدف الشهري للأنشطة المنشورة)
- `commissionRatesOverride`: `map | null` (تجاوز مخصص إن وُجد)
- `payoutMethod`: `map` (الطريقة المفضلة لاستلام المستحقات)
- `stats`: `{ totalLeads, totalVisits, publishedActivities, totalEarnedIqd, totalPaidIqd }`
- `createdAt`, `createdBy`, `updatedAt`, `terminatedAt`, `terminationReason`

### 2.2 `representative_areas/{areaId}`
توزيع المناطق الجغرافية (الرمادي، الفلوجة، هيت، حديثة، الخالدية، إلخ).
- `areaId`, `nameAr`, `governorate`, `isActive`, `assignedRepIds[]`, `createdAt`, `updatedAt`

### 2.3 `representative_settings/config`
إعدادات التعرفة والنوافذ الزمنية المرقّمة بالإصدار.
- `rateVersion`: `number` (يبدأ من `1` ويزداد تلقائياً عند كل تعديل تعرفة)
- `commissionRates`: `{ office: 5000, chalet: 7500, farm: 7500, hall: 10000 }` (بالدينار العراقي IQD)
- `unverifiedProtectionHours`: `48`
- `verifiedProtectionDays`: `14`
- `updatedAt`, `updatedBy`

### 2.4 `representative_leads/{leadId}`
سجلات الأنشطة المحتملة (Leads) التي يرفعها المندوب.
- `leadId`, `representativeId`, `representativeCode`, `clientDraftId` (لمنع التكرار عند المزامنة أوفلاين)
- `activityType`: `office | chalet | farm | hall`
- `businessName`, `businessNameNormalized`
- `ownerName`, `ownerPhoneRaw`, `ownerPhoneNormalized` (`+9647XXXXXXXXX`)
- `areaId`, `city`, `addressText`, `lat`, `lng`
- `leadStatus`: `new | visited | interested | registered | submitted | published | rejected | duplicate | expired`
- `protectionExpiresAt`: `Timestamp` (48 ساعة أو 14 يوماً)
- `nextFollowUpAt`: `Timestamp | null`
- `linkedActivityId`: `string | null`, `linkedOwnerUid`: `string | null`
- `timeline`: `Array<{ status, note, at, by }>`
- `createdAt`, `updatedAt`

### 2.5 `representative_lead_locks/{lockKey}`
مفاتيح فهرسة داخلية (Server-only) لمنع التكرار متعدد العوامل (`phone_type_name`, `phone_type_area`) دون كشف بيانات المندوبين الآخرين.

### 2.6 `representative_visits/{visitId}`
توثيق الزيارات الميدانية للأنشطة.
- `visitId`, `leadId`, `representativeId`, `visitType`, `notes`, `outcome`
- `proofImagePath`: `string | null` (مسار في `representative_visit_proofs/{repId}/...`)
- `lat`, `lng`, `visitedAt`, `createdAt`

### 2.7 `representative_referrals/{activityKey}` (`${activityType}_${activityId}`)
سجل الإحالة المرتبط بنشاط فعلي منشور أو قيد المراجعة.
- `activityType`, `activityId`, `ownerUid`, `representativeId`, `representativeCode`
- `method`: `referral_link | referral_code | admin_manual`
- `status`: `pending | verified | rejected | disputed`
- `leadId`: `string | null`, `createdAt`, `updatedAt`

### 2.8 `representative_attributions/{activityKey}` (`${activityType}_${activityId}`)
السجل الرسمي النهائي لنسب النشاط (Single Source of Truth للعمولة).
- `activityType`, `activityId`, `ownerUid`, `representativeId`, `representativeCode`
- `attributionMethod`: `method_a_referral | method_b_admin`
- `verifiedBy`, `verifiedAt`, `reason`, `isLocked`, `commissionId`
- `history`: `Array<{ action, fromRepId, toRepId, reason, by, at }>`

### 2.9 `representative_commissions/{activityKey}` (`${activityType}_${activityId}`)
سجل العمولة الذري — مستند واحد فقط لكل نشاط منشور.
- `commissionId` (`${activityType}_${activityId}`), `representativeId`, `activityType`, `activityId`, `ownerUid`
- `commissionAmount`: `number` (IQD), `currency`: `'IQD'`, `commissionRateVersion`: `number`
- `status`: `Pending | Approved | Paid | Rejected | Frozen | Reversed`
- `payoutId`: `string | null`
- `publishedAt`, `approvedAt`, `approvedBy`, `paidAt`, `paidBy`, `rejectionReason`, `createdAt`

### 2.10 `representative_payouts/{payoutId}`
دفعات الصرف المالي للمندوبين.
- `payoutId`, `representativeId`, `commissionIds[]`, `totalAmountIqd`, `currency`: `'IQD'`
- `paymentMethod`, `referenceNumber`, `receiptStoragePath`, `notes`
- `paidBy`, `paidAt`, `createdAt`

### 2.11 `representative_disputes/{disputeId}`
سجل النزاعات على نسب النشاط (تجميد تلقائي لاعتماد/صرف العمولة حتى الحل).
- `disputeId`, `activityType`, `activityId`, `ownerUid`
- `claimedByRepId`, `currentRepId`, `reason`, `evidenceNotes`
- `status`: `open | under_review | resolved_upheld | resolved_reassigned | rejected`
- `resolutionNote`, `resolvedBy`, `resolvedAt`, `createdAt`

### 2.12 `representative_audit_logs/{logId}`
سجل تدقيق غير قابل للتعديل (Immutable Audit Trail) لجميع الإجراءات الإدارية والمالية والحساسة.
- `action`, `actorUid`, `actorRole`, `targetType`, `targetId`, `oldValue`, `newValue`, `reason`, `createdAt`

---

## 3. Storage Paths

- `representative_visit_proofs/{repId}/{fileName}`: صور إثبات الزيارة (`jpg | jpeg | png` حتى 10MB).
- `representative_payout_receipts/{payoutId}/{fileName}`: إيصالات الصرف المالي (`jpg | jpeg | png | pdf` حتى 10MB).

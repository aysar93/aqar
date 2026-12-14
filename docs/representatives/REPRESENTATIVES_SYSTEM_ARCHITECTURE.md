# REPRESENTATIVES SYSTEM ARCHITECTURE — عقارات الانبار

**المسار المعزول:** `D:\Projects\aqar-representatives`  
**الفرع:** `feat/representatives-system`  
**النسخة المعمارية:** 1.0 (Production-Ready Design — Local/Emulator Verified, Not Deployed)

---

## 1. النظرة المعمارية العامة (High-Level Architecture)

تم تصميم **نظام المندوبين المتكامل** كوحدة معزولة ومنظمة داخل بنية تطبيق **عقارات الانبار** دون إعادة تصميم للتطبيق أو تعديل لهويته البصرية (Navy `#0F172A`، Soft Gold `#C5A16B`، Pearl `#F8FAFC`، واجهة عربية RTL بالكامل).

```mermaid
flowchart TB
    subgraph Client["Flutter App (RTL Arabic UI)"]
        AdminUI["Admin Representatives Dashboard<br/>(5 Tabs + Rep Detail Screen)"]
        RepUI["Mobile-First Rep Dashboard<br/>(Home, Leads + Offline Drafts, Activities, Visits, Referrals/QR, Commissions)"]
        OwnerUI["Existing Owner Flows<br/>(JoinOfficeScreen + BookingVenueEditor)<br/>+ ReferralAttributionBanner"]
        Services["RepresentativeService + ReferralContextService + RepresentativeExportService"]
    end

    subgraph Cloud["Firebase Backend (Server-Authoritative)"]
        CF["Cloud Functions (functions/representative_functions.js)<br/>+ Pure Policy (functions/representative_policy.js)"]
        Triggers["Firestore Triggers<br/>onOfficePublishedCommission<br/>onBookingVenuePublishedCommission"]
        Cron["Scheduled Function<br/>checkRepresentativeFollowUps (daily)"]
    end

    subgraph Data["Firestore & Storage (Least Privilege)"]
        FS["12 representative_* Collections + users/{uid} flags<br/>(Direct Client Write = DENIED)"]
        ST["Storage: representative_visit_proofs & representative_payout_receipts"]
    end

    AdminUI --> Services
    RepUI --> Services
    OwnerUI --> Services
    Services -->|HTTPS Callable| CF
    Services -->|Read-Only Streams| FS
    CF -->|Atomic Transactions + Audit Logs| FS
    Triggers -->|Auto Commission on Publish| FS
    Cron -->|Follow-up & Expiry Reminders| FS
    RepUI -->|Visit Proof Upload| ST
    AdminUI -->|Payout Receipt Upload| ST
```

---

## 2. القرارات التشغيلية الصارمة (Hard Operational Decisions)

1. **إدارة الحساب والنشاط (`OWNER`):**
   - صاحب النشاط فقط (صاحب المكتب العقاري، الشاليه، المزرعة، أو القاعة) ينشئ حسابه ويدير بياناته ويرفع طلبه عبر المسارات القائمة (`JoinOfficeScreen` و`BookingVenueEditor`).
   - يُمنع على المندوب تقنياً وأمنياً إنشاء حساب لصاحب النشاط، استلام OTP، تعديل بيانات النشاط أو المالك، أو اعتماد/نشر أي نشاط.
2. **نسب النشاط المزدوج (`BOTH`):**
   - **الطريقة A (الإحالة التلقائية):** كود/رابط/QR فريد لكل مندوب (`REP-XXXXXX`، `aqar://ref/<code>`، `https://aysar93.github.io/aqar-pages/ref/?code=<code>`) محفوظ محلياً عبر `SharedPreferences` (`ReferralContextService`) طوال رحلة التسجيل، مع إمكانية الإدخال اليدوي للكود (`ReferralAttributionBanner`).
   - **الطريقة B (المراجعة والتحقق اليدوي الإداري):** توثيق/تعديل/إلغاء النسب يدوياً من لوحة الإدارة عبر `adminVerifyAttribution` مع إلزامية السبب وتسجيل كامل في `representative_audit_logs`.
3. **استحقاق العمولة عند النشر الفعلي فقط (`PUBLISHED`):**
   - تُنشأ العمولة تلقائياً ومن طرف الخادم فقط عند تحقق حالة النشر الفعلي:
     - المكتب العقاري (`offices/{id}`): `status === 'active'`.
     - الشاليه / المزرعة / القاعة (`booking_venues/{id}`): `active === true && verificationStatus === 'verified'`.
   - معاملة ذرية متكررة الأمان (Atomic & Idempotent): عمولة واحدة فقط لكل نشاط (`${activityType}_${activityId}`)، ولا تؤثر أي تعديلات مستقبلية للتعرفة على العمولات السابقة (`commissionRateVersion`).
4. **ترقية مستخدم موجود بنفس UID (`Promote Existing User`):**
   - تتم الترقية من شاشة إدارة المستخدمين (`UsersManagementScreen`) عبر `promoteUserToRepresentative` باستخدام نفس `Firebase Auth UID` دون إنشاء حساب Auth ثانٍ، مع دعم حالات `active | suspended | inactive | terminated` مع الحفاظ التام على جميع السجلات التاريخية.

---

## 3. توزيع المكونات البرمجية (Module Breakdown)

### Backend (`functions/`)
- `functions/representative_policy.js`: سياسة نقية (Pure Logic) بدون آثار جانبية — تطبيع الأرقام العراقية (`+9647XXXXXXXXX`)، تطبيع النصوص العربية، محرك كشف التكرار متعدد العوامل، نافذة الحماية (48 ساعة / 14 يوماً)، تعرفة العمولات المرقمة بالإصدار، وآلات الحالة (State Machines).
- `functions/representative_functions.js`: 15 وظيفة سحابية (Callable + Firestore Triggers + Scheduled Cron) تغطي دورة حياة المندوب، الليدز، الزيارات، الإحالات، النزاعات، العمولات، الصرف المالي، والتنبيهات.
- `functions/index.js`: ربط وتصدير جميع دوال `representative_functions.js`.

### Security Rules
- `firestore.rules`: حماية منع الترقية الذاتية على `users/{userId}`، صلاحيات `isRepresentativeFinance()` و`isActiveRepresentative()`، قراءة مقيّدة حسب الدور، وحظر تام للكتابة المباشرة من العميل (`allow write: if false;`) على جميع المجموعات الـ 12.
- `storage.rules`: قواعد رفع وقراءة مقيّدة لمساري `representative_visit_proofs/{repId}/{fileName}` و`representative_payout_receipts/{payoutId}/{fileName}`.

### Frontend (`lib/representatives/` & Hooks)
- `lib/representatives/models/representative_models.dart`: النماذج، الثوابت اللونية، الترجمات العربية، ومكوّن `LtrTokenText` لعرض الرموز الإنجليزية والأرقام داخل RTL دون كسر الاتجاه.
- `lib/representatives/services/referral_context_service.dart`: التقاط وحفظ واستهلاك كود الإحالة + ويدجت `ReferralAttributionBanner`.
- `lib/representatives/services/representative_service.dart`: استدعاء Cloud Functions، تدفقات Firestore للقراءة فقط، وقائمة المسودات دون اتصال (Offline Draft Queue) بمعرّف `clientDraftId` لمنع التكرار عند إعادة المزامنة.
- `lib/representatives/services/representative_export_service.dart`: تصدير تقارير CSV متوافقة مع Excel (UTF-8 BOM) وكشوفات PDF عربية RTL باستخدام خطوط التطبيق المضمنة.
- `lib/representatives/admin/admin_representatives_dashboard.dart`: لوحة الإدارة (5 تبويبات: المؤشرات والرسوم البيانية، المندوبون، الليدز والطريقة B، العمولات والصرف المالي، المناطق والتعرفة والنزاعات والتقارير).
- `lib/representatives/admin/admin_rep_detail_screen.dart`: تفاصيل المندوب، رمز QR، تقدم الهدف الشهري، كشف العمولات PDF، وتعديل/تجميد/إنهاء المندوب.
- `lib/representatives/rep/rep_dashboard_screen.dart`: لوحة المندوب المصممة للهاتف (الرئيسية، إضافة ليد + مسودات أوفلاين، أنشطتي مع Timeline، الزيارات، الإحالات + QR + مشاركة، العمولات للقراءة فقط، الملف الشخصي).
- نقاط الدمج القائمة: `user_provider.dart`, `deep_link_service.dart`, `admin_dashboard.dart`, `users_management_screen.dart`, `app_drawer.dart`, `profile_screen.dart`, `join_office_screen.dart`, `booking_screen.dart`.

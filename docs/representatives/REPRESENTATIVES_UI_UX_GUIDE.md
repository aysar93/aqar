# REPRESENTATIVES UI/UX GUIDE — عقارات الانبار

تلتزم جميع شاشات نظام المندوبين بالهوية البصرية المعتمدة لتطبيق **عقارات الانبار** دون أي إعادة تصميم أو مساس بثيم التطبيق أو إعدادات Edge-to-Edge:

- **الكحلي الأساسي (Navy):** `#0F172A`
- **الذهبي الهادئ (Soft Gold):** `#C5A16B`
- **الأبيض اللؤلؤي (Pearl):** `#F8FAFC`
- **الاتجاه:** عربي RTL بالكامل (`Directionality(textDirection: TextDirection.rtl)`).
- **الرموز والأرقام الإنجليزية داخل RTL:** استخدام مكوّن `LtrTokenText` لعرض أكواد الإحالة (`REP-XXXXXX`)، الروابط، وأرقام الهواتف العراقية (`+9647XXXXXXXXX`) بوضوح دون انعكاس بصري.

---

## 1. لوحة الإدارة (`AdminRepresentativesDashboard`)
مسار الملف: `lib/representatives/admin/admin_representatives_dashboard.dart`  
نقطة الدخول: بطاقة «إدارة المندوبين» داخل `AdminDashboard` (`lib/screens/admin/admin_dashboard.dart`).

تضم 5 تبويبات منظمة:
1. **نظرة عامة والمؤشرات (KPIs & Charts):** إجمالي المندوبين النشطين، الأنشطة المنشورة، العمولات المستحقة والمدفوعة، رسوم بيانية للأداء حسب نوع النشاط والمنطقة، وفلاتر زمنية ومنطقية.
2. **المندوبون (Reps List):** قائمة المندوبين مع البحث والفلترة حسب الحالة (`active | suspended | inactive | terminated`) والانتقال إلى `AdminRepDetailScreen` لملف المندوب الكامل، QR، تقدم الهدف الشهري، كشف PDF، وتعديل الحالة أو التجميد/الإنهاء.
3. **الليدز والتحقق اليدوي (Leads & Method B):** استعراض ليدات المندوبين وتنفيذ التوثيق الإداري لنسب الأنشطة (`adminVerifyAttribution`) مع حقل سبب إلزامي.
4. **العمولات والصرف المالي (Finance Console):** اعتماد/رفض العمولات المستحقة (متاح لـ `Admin` و`canManageRepresentativeFinance`)، وتجميع العمولات المعتمدة في دفعة صرف (`recordRepresentativePayout`) مع رقم مرجعي وإيصال مرفق.
5. **المناطق والتعرفة والنزاعات والتقارير:** إدارة المناطق الجغرافية، تعديل تعرفة العمولات المرقّمة بالإصدار، مراجعة وحل النزاعات (`resolveRepresentativeDispute`)، وتصدير تقارير CSV/PDF (`RepresentativeExportService`).

---

## 2. ترقية مستخدم إلى مندوب (`UsersManagementScreen`)
مسار الملف: `lib/screens/admin/users_management_screen.dart`
- زر ترقية مباشر على بطاقة المستخدم الموجود (يستدعي `promoteUserToRepresentative`) لإدخال المناطق والهدف الشهري دون إنشاء حساب Firebase Auth جديد.

---

## 3. لوحة المندوب للهاتف (`RepDashboardScreen`)
مسار الملف: `lib/representatives/rep/rep_dashboard_screen.dart`  
نقاط الدخول: قائمة التطبيق الجانبية (`AppDrawer`) وصفحة الملف الشخصي (`ProfileScreen`) للمستخدمين الذين يحملون `isRepresentative == true`.

تصميم Mobile-First عملي للاستخدام الميداني:
1. **الرئيسية:** ملخص الأداء الشخصي، شريط تقدم الهدف الشهري، وإجمالي الأنشطة المنشورة والعمولات.
2. **إضافة ليد + المسودات دون اتصال (Offline Draft Queue):** نموذج سريع لإضافة مكتب/شاليه/مزرعة/قاعة؛ عند انقطاع الشبكة يُحفظ محلياً في `SharedPreferences` بمعرّف `clientDraftId` وتتم مزامنته بأمان دون تكرار عند عودة الاتصال.
3. **أنشطتي (My Activities & Timeline):** تتبع حالة كل ليد ونشاط زمنياً (`new -> visited -> registered -> submitted -> published`).
4. **الزيارات الميدانية:** تسجيل زيارة مع رفع صورة إثبات مباشرة إلى `representative_visit_proofs/{repId}/`.
5. **الإحالات وQR:** عرض كود الإحالة (`LtrTokenText`)، رمز QR قابل للمسح، وزر مشاركة فورية للرابط عبر واتساب وغيره.
6. **العمولات (للقراءة فقط):** كشف شفاف بالعمولات وحالاتها (`Pending`, `Approved`, `Paid`, `Frozen`) وتفاصيل دفعات الصرف.
7. **الملف الشخصي للمندوب:** المناطق المسندة، حالة الحساب، وبيانات الصرف.

---

## 4. شريط الإحالة لصاحب النشاط (`ReferralAttributionBanner`)
مسار الملف: `lib/representatives/services/referral_context_service.dart`  
نقاط الدمج: `JoinOfficeScreen` و`BookingVenueEditor` داخل `booking_screen.dart` + `DeepLinkService`.
- يلتقط الكود تلقائياً من الروابط العميقة (`aqar://ref/...` أو `https://aysar93.github.io/aqar-pages/ref/?code=...`) أو يتيح لصاحب النشاط إدخال كود المندوب يدوياً مع إمكانية الإزالة قبل إرسال الطلب.

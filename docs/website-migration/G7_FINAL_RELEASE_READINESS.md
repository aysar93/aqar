# G7 FINAL RELEASE READINESS

- **Preview URL**: `https://aqarat-alanbar--g7-preview-toyijyjd.web.app` (expires `2027-01-03 16:55:52`)
- **Production Website Readiness**: **READY FOR HOSTING DEPLOY** (23/23 preview pages passed, 25/25 HTTP/security headers passed, 0 blocking bugs, 0 JS errors, 0 data leaks, `.well-known/*` preserved verbatim).
- **Full App + Backend Production Readiness**: **PASS WITH PENDING** (requires approved live deploy + new Android/iOS build verification).

## Technical Recommendation
**نعم — حزمة الموقع الجديد (`hosting/aqarat-alanbar/`) جاهزة تقنياً للنشر على قناة الإنتاج (`aqarat-alanbar.web.app`)** فور موافقتك الصريحة.
أما الانتقال الكامل للروابط الجديدة داخل التطبيق والخدمات الخلفية فيتطلب تنفيذ الخطوات التالية بالترتيب الآمن:

1. **نشر الموقع على الإنتاج** (`firebase deploy --config firebase.hosting.aqarat-alanbar.json --project aqar-9f3f9 --only hosting:aqarat-alanbar`) — **مع إبقاء `aysar93.github.io` فعالاً مؤقتاً للتوافق الخلفي**.
2. **نشر تحديث CORS لعاملي Cloudflare Reels** (Staging أولاً ثم Production).
3. **نشر `functions/representative_policy.js`** والتحقق من عدم وجود قيمة `referralBaseUrl` قديمة في مستند إعدادات المندوبين داخل Firestore.
4. **بناء وتثبيت نسخة جديدة من Android وiOS** واختبار فتح روابط `https://aqarat-alanbar.web.app/...` مباشرة من WhatsApp على جهاز `OPPO CPH2365` وجهاز iPhone فعلي (`pm get-app-links com.andalus.aqar` يجب أن يعرض `aqarat-alanbar.web.app: verified`).
5. **Commit / Merge / Store Release** بعد اكتمال اختبار النسخة الجديدة على الأجهزة.

## Local Changes Inventory (No Commit / No Live Deploy Yet)
- Website package: `hosting/aqarat-alanbar/` + `firebase.hosting.aqarat-alanbar.json`
- Native deep links: `android/app/src/main/AndroidManifest.xml`, `android/app/src/main/kotlin/com/andalus/aqar/MainActivity.kt`, `ios/Runner/Runner.entitlements`, `ios/Runner/AppDelegate.swift`
- Flutter services & sharing: `lib/services/deep_link_service.dart`, `lib/features/property_card/property_card_data.dart`, `lib/screens/property_details.dart`, `lib/residential_projects/services/rp_service.dart`, `lib/office/screens/office_profile_screen.dart`, `lib/bookings/booking_venue_details.dart`, `lib/bookings/booking_reels_screen.dart`, `lib/bookings/booking_receipt_service.dart`, `lib/representatives/models/representative_models.dart`, `lib/representatives/services/referral_context_service.dart`
- Backend / Edge: `functions/representative_policy.js`, `cloudflare/reels-worker/src/index.js`, `cloudflare/reels-staging-worker/src/index.js`
- Tests: `test/final_closure_gaps_test.dart`, `test/smart_links_referral_test.dart`
- Documentation: `docs/website-migration/` (8 G1–G6 reports + 5 G7 reports)

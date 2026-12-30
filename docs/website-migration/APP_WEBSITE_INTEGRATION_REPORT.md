# APP WEBSITE INTEGRATION REPORT

All application integration points in `D:/Projects/aqar` (`release/g92-candidate-1.0.9-next`) have been updated to use `https://aqarat-alanbar.web.app/` as the official primary destination while maintaining backward compatibility for legacy `https://aysar93.github.io/...` links.

## Modified Files
1. `android/app/src/main/AndroidManifest.xml` — Added `autoVerify="true"` App Links `intent-filter` for `aqarat-alanbar.web.app` (`/property/`, `/office/`, `/project/`, `/booking/`, `/ref`, `/referral`). Kept legacy `aysar93.github.io` filters.
2. `android/app/src/main/kotlin/com/andalus/aqar/MainActivity.kt` — Accepted `aqarat-alanbar.web.app` deep links in `extractSupportedDeepLink` alongside legacy host.
3. `ios/Runner/Runner.entitlements` — Added `applinks:aqarat-alanbar.web.app` before `applinks:aysar93.github.io`.
4. `ios/Runner/AppDelegate.swift` — Accepted `aqarat-alanbar.web.app` Universal Links alongside legacy host.
5. `lib/services/deep_link_service.dart` — Updated `isReferralEndpoint` and `parseLink` to parse `https://aqarat-alanbar.web.app/{property,office,project,booking,booking/venue,ref,referral}` as primary official host, plus backward compatibility for `aysar93.github.io`.
6. `lib/features/property_card/property_card_data.dart` — `publicUrl` updated to `https://aqarat-alanbar.web.app/property/?id=...`.
7. `lib/screens/property_details.dart` — Added `https://aqarat-alanbar.web.app/property/?id=...` to `Share.share`.
8. `lib/residential_projects/services/rp_service.dart` — `projectShareUrl` updated to `https://aqarat-alanbar.web.app/project/?id=...`.
9. `lib/office/screens/office_profile_screen.dart` — Added `https://aqarat-alanbar.web.app/office/?id=...` to `Share.share`.
10. `lib/bookings/booking_venue_details.dart` — Added `https://aqarat-alanbar.web.app/booking/venue/?id=...` to `Share.share`.
11. `lib/bookings/booking_reels_screen.dart` — Updated venue and general reel share URLs to `https://aqarat-alanbar.web.app/...`.
12. `lib/bookings/booking_receipt_service.dart` — Updated fallback QR URL to `https://aqarat-alanbar.web.app/booking/?id=...`.
13. `lib/representatives/models/representative_models.dart` — `effectiveReferralLink` updated to `https://aqarat-alanbar.web.app/ref/?code=...`.
14. `lib/representatives/services/referral_context_service.dart` — `officialReferralBaseUrl` updated to `https://aqarat-alanbar.web.app/ref/`.
15. `functions/representative_policy.js` — `DEFAULT_SETTINGS.referralBaseUrl` updated locally to `https://aqarat-alanbar.web.app/ref/` (**NOT deployed to production**).
16. `cloudflare/reels-worker/src/index.js` — Added `"https://aqarat-alanbar.web.app"` to `ALLOWED_WEB_ORIGINS`.
17. `cloudflare/reels-staging-worker/src/index.js` — Added `"https://aqarat-alanbar.web.app"` to `ALLOWED_WEB_ORIGINS`.
18. `test/final_closure_gaps_test.dart` & `test/smart_links_referral_test.dart` — Updated expectations for official new URL generation while preserving legacy link parsing tests.

## Preserved Unchanged
- Bottom navigation order: الحجوزات، الريلز، أعلن، المفضلة، الرئيسية.
- App name & identity: عقارات الانبار (`com.andalus.aqar`).
- Booking lifecycle, representative commission rates, and referral code formats (`R-XXXXX` and `REP-XXXXXX`).
- Production Firebase project (`aqar-9f3f9`), Firestore Rules, Storage Rules, and GitHub Pages repos.


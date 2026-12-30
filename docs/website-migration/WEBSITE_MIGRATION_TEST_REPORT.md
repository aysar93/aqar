# WEBSITE MIGRATION TEST REPORT

## 1. Automated Flutter Tests (`PASS`)
Command:
```powershell
flutter test test/final_closure_gaps_test.dart test/smart_links_referral_test.dart test/referral_status_overlay_test.dart test/representative_system_test.dart
```
- **Result**: `00:52 +46: All tests passed!` (Exit code `0`, 46/46 passing).
- **Verified Scenarios**:
  - `https://aqarat-alanbar.web.app/property/?id=...` parsing.
  - `https://aqarat-alanbar.web.app/office/?id=...` parsing.
  - `https://aqarat-alanbar.web.app/project/?id=...` parsing.
  - `https://aqarat-alanbar.web.app/booking/?id=...` parsing.
  - `https://aqarat-alanbar.web.app/booking/venue/?id=...` parsing.
  - `https://aqarat-alanbar.web.app/ref/?code=...` parsing and generation (`R-XXXXX` and `REP-XXXXXX`).
  - Legacy `https://aysar93.github.io/aqar-pages/...` and `https://aysar93.github.io/aqar-anbar/ref/...` backward compatibility.
  - Invalid/traversal ID rejection (`../etc/passwd`, missing code, untrusted host, non-HTTPS).
  - Booking receipt QR fallback uses `https://aqarat-alanbar.web.app/booking/?id=...`.
  - Representative attribution overlay & Warm Start widget update tests.

## 2. Static Analysis (`PASS` — zero errors)
Command:
```powershell
flutter analyze --no-pub lib/services/deep_link_service.dart lib/features/property_card/property_card_data.dart lib/residential_projects/services/rp_service.dart lib/representatives/models/representative_models.dart lib/representatives/services/referral_context_service.dart lib/bookings/booking_receipt_service.dart lib/bookings/booking_reels_screen.dart lib/bookings/booking_venue_details.dart lib/office/screens/office_profile_screen.dart lib/screens/property_details.dart
```
- **Result**: 0 errors, 0 issues on any edited lines. 49 pre-existing lint hints (`prefer_const_constructors`, `curly_braces_in_flow_control_structures`, `use_build_context_synchronously`, and 1 pre-existing `unused_local_variable 'order'` at `office_profile_screen.dart:1498`).

## 3. Migrated Website Static Validation (`PASS`)
Directory: `D:/Projects/aqar/hosting/aqarat-alanbar/`
- Remaining references to `aysar93.github.io` or `aqar-pages`: **0**.
- JSON validity: `.well-known/assetlinks.json` (OK), `.well-known/apple-app-site-association` (OK), `site.webmanifest` (OK), `firebase.hosting.aqarat-alanbar.json` (OK).
- `sitemap.xml` URL → local file check: **14/14 EXISTS**.

## 4. Pending Live / Device Tests (Require Hosting Deploy & Explicit Approval)
- Live HTTP verification of newly migrated subpages on `https://aqarat-alanbar.web.app/` (currently only `/` and `/privacy.html` are live on the host until deployed).
- Physical Android & iOS Universal Link / App Link tap tests from WhatsApp after deploying hosting and rebuilding the app.
- Cloud Functions deploy for `functions/representative_policy.js` (`referralBaseUrl`).

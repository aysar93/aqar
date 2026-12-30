# G13 REPRESENTATIVES AND REFERRALS TESTS

- **Date**: 2026-12-30
- **Status**: **PASS WITH PENDING**
- **Node Unit Tests**: `functions/representative_policy.test.js` → **6/6 PASS** (validates Iraqi phone normalization, duplicate detection, 48h/14d protection windows, commission tariff rates, `R-7K9P2` & `REP-99Q3ZR` formats, and tariff versioning).
- **Flutter Tests (inside 90/90 suite)**:
  - `test/representative_system_test.dart`: **PASS**
  - `test/smart_links_referral_test.dart`: **PASS**
  - `test/referral_status_overlay_test.dart`: **PASS**
- **Approved Commission Tariff Confirmed Intact**:
  - Office: `5,000 IQD` | Chalet: `7,500 IQD` | Farm: `7,500 IQD` | Hall: `10,000 IQD`.
- **Live Device Referral App Link Test (G10)**: `https://aqarat-alanbar.web.app/ref/?code=R-7K9P2` opened `com.andalus.aqar` directly and cleanly rejected dummy code.
- **Pending**: Full interactive registration/approval/commission flow using a seeded test representative in Staging.

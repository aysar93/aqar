# G12 STAGING WRITE TESTS REPORT

- **Date**: 2026-12-30
- **Status**: **PASS WITH PENDING** *(Staging isolation verified; full interactive write flows on `com.andalus.aqar.bookingstest` require interactive test account login on device / staging backend seed.)*

## Verified Staging Isolation
- `android/app/src/bookingsStaging/google-services.json`:
  - `project_id`: **`aqar-bookings-test-20261009`**
  - `package_name`: **`com.andalus.aqar.bookingstest`**
- Production (`lib/firebase_options.dart`, `android/app/google-services.json`):
  - `project_id`: **`aqar-9f3f9`**
  - `package_name`: **`com.andalus.aqar`**
- **Cloudflare Staging Worker**: `aqar-reels-staging-api` (`FIREBASE_PROJECT_ID=aqar-bookings-test-20261009`, `15/15` unit tests PASS, CORS `204` verified in G8).
- **Representative Policy Unit Tests**: `6/6` PASS (commission rates intact: Office 5,000 IQD, Chalet 7,500 IQD, Farm 7,500 IQD, Hall 10,000 IQD).
- **Production Write Safety**: Zero test accounts, fake ads, bookings, appointments, or financial transactions written to Production `aqar-9f3f9`.
- **Pending**: Full interactive UI creation/approval/deletion cycles on `com.andalus.aqar.bookingstest` using dedicated Staging test credentials (no fake data left in prod).

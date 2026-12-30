# G13 STAGING ENVIRONMENT AUDIT

- **Date**: 2026-12-30
- **Status**: **PASS (100% Isolated)**
- **Production Firebase**: `aqar-9f3f9` (`com.andalus.aqar`, installed `1.0.9+34` on OPPO CPH2365)
- **Staging Firebase**: `aqar-bookings-test-20261009` (`com.andalus.aqar.bookingstest`, installed `1.0.9-bookings-staging`, `versionCode=33`, updated `2026-12-30 15:06:13`)

## Verified Config Evidence
- `android/app/src/bookingsStaging/google-services.json`:
  - `project_id`: `aqar-bookings-test-20261009`
  - `storage_bucket`: `aqar-bookings-test-20261009.firebasestorage.app`
  - `package_name`: `com.andalus.aqar.bookingstest`
- `cloudflare/reels-staging-worker/wrangler.jsonc`:
  - `ENVIRONMENT`: `staging`
  - `FIREBASE_PROJECT_ID`: `aqar-bookings-test-20261009`
  - `bucket_name`: `aqar-reels-staging`
  - `R2_PUBLIC_BASE_URL`: `https://pub-c5af6f3edd504d9397eeb6921056b9f8.r2.dev`
- **Automated Isolation Tests**: `test/booking_staging_isolation_test.dart` passed inside the 90/90 Flutter suite; `cloudflare/reels-staging-worker` passed `15/15`.
- **On-Device Launch Proof**: [g13_staging_launch.png](file:///D:/Projects/aqar_g162_main/docs/qa/g13_staging_launch.png) clearly shows **`STAGING — اختبار فقط — لا تحوّل أموالاً`**, `PID: 4056`, **`ZERO FATAL CRASHES`**.

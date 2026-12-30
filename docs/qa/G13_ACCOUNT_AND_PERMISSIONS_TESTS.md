# G13 ACCOUNT AND PERMISSIONS TESTS

- **Date**: 2026-12-30
- **Status**: **PASS WITH PENDING**
- **Automated Tests Verified**:
  - `PasswordAuthService` & `IraqiPhoneService` backward compatibility (inside 90/90 suite): **PASS**
  - Role-isolation widget & portal tests (`g115_complete_rp_portals_test.dart` — zero PII leak across Manager/Owner portals, strict Admin-only CRUD): **PASS**
  - Staging login UI verified live on OPPO (`com.andalus.aqar.bookingstest`, `g13_staging_launch.png`): **PASS** (`Admin`, `Owner`, `Customer`, `Reviewer` quick selectors visible; pre-filled `owner.uat.test2026@test.invalid` without saved password).
- **Pending (Requires Staging Test Account Passwords)**: Interactive multi-role account creation, login/logout, and live Firestore Rules rejection tests across all 6 roles on `com.andalus.aqar.bookingstest`. Zero fake accounts created on Production `aqar-9f3f9`.

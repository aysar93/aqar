# G13 RESIDENTIAL PROJECTS TESTS

- **Date**: 2026-12-30
- **Status**: **PASS WITH PENDING**
- **Automated Tests Verified (inside 90/90 suite)**:
  - `test/g59_residential_projects_ui_test.dart`: **PASS** (zero owner PII leak, RTL Light/Dark 360px, free appointment booking with zero deposit)
  - `test/g114_residential_projects_redesign_test.dart`: **PASS**
  - `test/g115_complete_rp_portals_test.dart`: **PASS** (Admin/Manager/Owner portals, Buildings/Floors/Units/Roles/Commission CRUD)
  - `test/g143_residential_ui_redesign_test.dart`: **PASS** (cards, hero, unit details screen, edit unit dialog, mediation log, >=48x48 photo delete/replace targets)
- **Live Device Checks (`OPPO CPH2365`)**:
  - Home placement verified directly below `طلبات العقارات` ([g11_home_deep1.png](file:///D:/Projects/aqar/docs/qa/g11_home_deep1.png)): **PASS**.
  - Admin dashboard (`توثيق المجمعات` empty state: `لا توجد طلبات توثيق مجمعات حالياً.`) captured live ([g13_bookings.png](file:///D:/Projects/aqar_g162_main/docs/qa/g13_bookings.png)): **PASS** *(minor polish note: AppBar title truncates slightly as `إدارة المشاريع الس...`)*.
- **Pending**: Interactive live Staging creation of a complex/building/floor/unit and free viewing appointment flow with Staging test accounts.

# Aqar Al-Anbar — Complete Representatives Management System Report

**Date:** 2026-12-13  
**Worktree:** `D:\Projects\aqar-representatives-integration`  
**Branch:** `integration/representatives-staging`  
**Firebase Staging Project:** `aqar-bookings-test-20261009`  
**Protected Production Project:** `aqar-9f3f9` (untouched)  
**Protected Main Repo:** `D:\Projects\aqar` (`main` @ `d60a7fd31946e470542397f357b5a72a293ff6b0`, untouched)  
**Protected Original Worktree:** `D:\Projects\aqar-representatives` (untouched)  
**Verified Staging APK SHA-256:** `2B53C23F30A10E71E1FE3C90067CB7FA87EA6B3BF984A6AA67134B287C76633B`  
**Physical ADB Test Device:** `4724b3cc` (`1080x2400`, `480 dpi`)

---

## 1. Complete Representative Profile (`AdminRepDetailScreen` & Backend)
- **Personal Data Displayed:** Full name, avatar (network photo or elegant initials avatar via `repInitials`), phone, email (shown only when present — zero invented fallback values), short ID (`effectiveShortId`), referral code, join date, account status (`نشط`, `موقوف مؤقتاً`, `غير نشط`, `منتهي الصفة`, `بانتظار التفعيل`), governorate (default `الأنبار`), primary area, secondary areas, and work scope.
- **Professional KPIs Displayed:** Published activities vs monthly target, conversion rate (`publishedCount / leadsCount`), leads count, visits count, referrals count, total commissions, pending commissions, approved commissions, and paid commissions.
- **Admin Actions:** Full profile & areas editor dialog (`تعديل ملف المندوب` with Iraqi phone validation and mandatory audit reason), direct **اتصال هاتفي** (`tel:`) & **واتساب** (`https://wa.me/...`) buttons when phone is available, QR code, copy code, share referral link, Arabic PDF account statement export, Suspend / Reactivate / Terminate controls, commissions ledger (showing tariff version `vN`), and per-rep activity audit log.
- **Identity Safety:** Promoting an existing user preserves their existing Firebase Auth account and `UID` (`promoteUserToRepresentative` never creates a second Auth user).
- **Files:** `lib/representatives/admin/admin_rep_detail_screen.dart`, `lib/representatives/models/representative_models.dart`, `functions/representative_functions.js`.

---

## 2. Short Unambiguous Representative ID & Code (`R-7K9P2`)
- **Format:** `R-XXXXX` using unambiguous alphabet `23456789ABCDEFGHJKLMNPQRSTUVWXYZ` (excludes `0, O, 1, I, L`).
- **Server-Side Uniqueness & Non-Reuse:** `promoteUserToRepresentative` checks both `representatives` and permanent reservation documents `representative_codes/{code}` so codes are never reused even after termination.
- **Legacy Compatibility:** `validateReferralCodeFormat`, `DeepLinkService.parseLink`, `resolveReferralCode`, and `recordReferralAttribution` support BOTH new short codes (`R-7K9P2`) and legacy codes (`REP-99Q3ZR`, via `representativeCode` and `legacyCodes`).
- **Separation of Concerns:** Internal Firebase `uid`, user-facing `shortId` / `representativeCode`, and deep referral link (`https://aysar93.github.io/aqar-pages/ref/?code=...`) remain cleanly separated.

---

## 3. QR Code, Deep Links & Web Fallback Landing Page
- **Root Cause Found & Fixed in App:** `android/app/src/main/AndroidManifest.xml` was missing BOTH `<data android:scheme="https" android:host="aysar93.github.io" android:pathPrefix="/aqar-pages/ref"/>` AND `<data android:scheme="aqar" android:host="ref"/>` (and `referral`). Both intent filters were added.
- **ADB Deep Link Tests on Real Device (`4724b3cc`):**
  - `aqar://ref/REP-99Q3ZR`: **PASS** — Android resolved & launched `com.andalus.aqar.bookingstest/com.andalus.aqar.MainActivity`.
  - `https://aysar93.github.io/aqar-pages/ref/?code=REP-99Q3ZR`: **PASS** — Android resolved & delivered intent to `MainActivity` (`Status: ok`, `WaitTime: 16ms`).
- **Web Fallback Landing Page & Verification Files Prepared (Not Yet Hosted — Awaiting Separate Approval):**
  - `web/aqar-pages-ref/index.html` — Arabic RTL mobile landing page displaying the validated referral code, 1-tap open-app button (`aqar://ref/CODE`), 1-tap copy-code button, and Google Play (`com.andalus.aqar`) & App Store (`6815804115`) download links.
  - `web/aqar-pages-ref/.well-known/assetlinks.json` — Android App Links verification template (requires real Google Play App Signing SHA-256 fingerprint).
  - `web/aqar-pages-ref/.well-known/apple-app-site-association` — iOS Universal Links verification file (`H96JUT8PUM.com.andalus.aqar`).
- **Second Physical Phone QR Camera Scan:** **NOT RUN / BLOCKED** — Only one Android phone (`4724b3cc`) is connected to this workstation, and `web/aqar-pages-ref/index.html` has not yet been deployed to `aysar93.github.io/aqar-pages/ref/` (per the no-external-deploy rule).

---

## 4. Unified Referrals Across All 4 Activity Types
- **Real Estate Office (`JoinOfficeScreen`):** Verified on device `4724b3cc` (`tour_verify_join_office_banner.png`) — locked Navy/Gold referral attribution banner (`UAT_REP_2026_181713_REP_A / REP-99Q3ZR`) renders cleanly above Step 1 of 5. Backend E2E commission on office publish verified in Staging Live UAT (`office_UAT_REP_2026_181713_OFFICE_DOC`, `5,000 د.ع`).
- **Chalet, Farm & Hall (`BookingScreen` Add Venue Form):** Verified on device `4724b3cc` (`tour_owner_add_venue_banner.png`, `tour_owner_add_venue_banner_applied.png`) — entering `REP-99Q3ZR` resolves live via `resolveReferralCode` and locks the banner. Backend E2E commission on venue publish verified in Staging Live UAT (`7,500 د.ع` chalet) and Emulator 4-type E2E acceptance suite (`representative_e2e_4types.acceptance.test.js`).
- **Owner Independence:** Banner explicitly confirms the owner creates and manages their own account/listing; representative has zero edit/publish permissions.

---

## 5. Commission Tariff Management (`AdminTariffTab` & Backend)
- **Dedicated Admin Tab 5:** `lib/representatives/admin/admin_tariff_tab.dart` («إعدادات التعرفة»).
- **Capabilities:** View current version (`vN`) and rates for all 4 types (`5,000 / 7,500 / 7,500 / 10,000 د.ع`), edit rate per type, enable/disable commission eligibility per type (`enabledTypes`), schedule a future effective start date (`effectiveFromMs`), require mandatory change reason, preview before/after impact dialog, confirm save, and view immutable version history (`tariffHistory` + `representative_settings/tariff_v{N}`).
- **Financial Immutability:** `issueCommissionForPublishedActivity` snapshots `commissionAmount`, `activityType`, `commissionRateVersion`, `eligibleAtMs`, `representativeId`, `activityId` at publish time. Changing the tariff NEVER alters historical or approved commissions. Server-side only; client cannot submit commission amounts; reps cannot edit tariff.

---

## 6. Geographic Areas & Representative Distribution
- **Upgraded Admin Tab 6 («المناطق والتوزيع»):** Displays live coverage KPIs (`مناطق مغطاة` vs `بدون مندوب`), governorate per area, coverage status badge (`مغطاة` / `غير مغطاة`), active/inactive status badge, assigned representative names, **«إسناد مندوب / تغيير التوزيع»** dialog (multi-select reps + primary rep + audit reason), and active/inactive toggle.
- **Backend (`manageRepresentativeArea`):** Supports `upsert`, `toggle`, `assign` (synchronizes affected reps' `assignedAreas`/`primaryArea`/`secondaryAreas` and appends to `history` without ever transferring historical referrals or commissions), and `delete` (blocks hard delete if linked to historical leads or reps, instructing admin to deactivate instead).

---

## 7. Administrative Attribution Verification (Method B)
- **Upgraded Admin Tab 3 & Dialog:** Includes clear plain-Arabic contextual guidance on when to use Method B (missing referral link/code, rep claim, or dispute) and when NOT needed.
- **5 Decisions Supported:** `approve` (اعتماد الإسناد), `reassign` (إعادة إسناد), `needs_info` (يحتاج معلومات إضافية), `dispute` (متنازع عليه — تجميد العمولة تلقائياً), and `reject` (رفض).
- **Evidence & Governance:** Captures `evidenceSummary`, `adminNotes`, and mandatory `reason`, enforces anti-self-referral, freezes commission (`disputeHeld: true`) on dispute, and logs every decision to `representative_audit_logs`.

---

## 8. Rebuilt Audit Logs Console (`AdminAuditLogsTab`)
- **Dedicated Admin Tab 7:** `lib/representatives/admin/admin_audit_logs_tab.dart`.
- **Plain-Arabic Header:** «سجل التدقيق يوثق جميع العمليات الإدارية المهمة، ويساعد على معرفة من غيّر البيانات أو اعتمد العمولة أو نقل المندوب ومتى ولماذا.»
- **Features:** Search by actor/rep/ID/reason, category filters (`الكل`, `مالية وعمولات`, `التعرفة`, `المناطق`, `ملفات المندوبين`, `إسناد ونزاعات`), Arabic action titles, shield highlight for financial/sensitive events, tap-to-inspect detail dialog (`oldValue`, `newValue`, `actorName`, `actorRole`, `entityType/entityId`, `reason`, `auditId`), and CSV export.
- **Security:** Client writes denied in `firestore.rules` (`allow write: if false;`), admin read-only.

---

## 9. Reorganized Admin Dashboard (7 Focused Tabs)
1. **المؤشرات والتقارير** (Overview KPIs, period/type filters, CSV & Arabic PDF export)
2. **المندوبون** (Search by name/phone/code, status filters, direct tap to full `AdminRepDetailScreen`, promote user)
3. **العملاء والإسناد** (Leads & Method B 5-decision verification)
4. **العمولات والمالية** (Commissions review, approve/reject, payout recording)
5. **إعدادات التعرفة** (Commission Tariff Management & version history)
6. **المناطق والتوزيع** (Geographic distribution, covered/uncovered KPIs, rep assignment, disputes)
7. **سجل التدقيق** (Enhanced searchable/filterable immutable Audit Logs + CSV export)

---

## 10. Automated & Live Device Test Results

| Test Suite / Check | Environment | Result | Details |
| :--- | :--- | :---: | :--- |
| `node --check functions/representative_functions.js` | Local | **PASS** | Zero syntax errors |
| `node --test functions/representative_policy.test.js` | Local | **PASS (6/6)** | Covers Iraqi phone, duplicate rules, 48h/14d protection, short code `R-7K9P2` + legacy `REP-99Q3ZR`, tariff versioning + `enabledTypes` + future `effectiveFromMs` |
| `flutter analyze --no-pub lib/representatives test/representative_system_test.dart` | Local | **PASS (0 issues)** | `ANALYZE_EXIT=0` |
| `flutter test --no-pub test/representative_system_test.dart` | Local | **PASS (8/8)** | Models, `R-7K9P2` + `REP-` deep links, `repInitials`, WCAG AA Light & Dark contrast, `RepThemeScope` infinite-width guard, 360px layout tests |
| `.\gradlew.bat assembleBookingsStagingDebug` (JDK 21 LTS) | Local | **PASS** | `BUILD SUCCESSFUL`, SHA-256 `2B53C23F...` |
| ADB Deep Link Test (`aqar://ref/REP-99Q3ZR` & `https://aysar93.github.io/aqar-pages/ref/?code=REP-99Q3ZR`) | Device `4724b3cc` | **PASS (2/2)** | Both intents resolved and delivered cleanly to `MainActivity` |
| ADB Live Admin Visual Tour (Complete Rep Profile, Tariff Tab, Areas Distribution, Enhanced Audit Logs + Detail Dialog) | Device `4724b3cc` + Staging `aqar-bookings-test-20261009` | **PASS (6/6 screenshots)** | Real Staging data rendered, 0 overflow, 0 crashes |
| Live Staging Backend Mutations for NEW Backend Features (short code `R-XXXXX`, tariff `v2` write, area `assign` sync, Method B `needs_info`/`dispute`) | Live Staging Cloud Functions | **NOT RUN (Pending Deploy Approval)** | Newly upgraded `functions/representative_functions.js` is tested locally (`6/6` policy tests) and NOT yet deployed to Staging per Section 12 no-deploy constraint |
| Physical 2nd-Phone Camera QR Scan (Installed & Uninstalled) | External / 2nd Device | **BLOCKED (External)** | Only 1 Android phone connected + `web/aqar-pages-ref/index.html` not yet hosted on `aysar93.github.io/aqar-pages/ref/` |

---

## 11. Captured Visual Verification Screenshots (Device `4724b3cc`)
- `master_01_rep_profile_full.png` — Complete Rep Profile hero, initials avatar (`UA`), QR, copy/share/PDF, personal data card.
- `master_01b_rep_profile_contact_kpis.png` — Call & WhatsApp buttons, 4 professional KPIs (0 overflow), lifecycle controls.
- `master_02_tariff_tab.png` — Dedicated Commission Tariff Management tab (`الإصدار v1`, 4 activity cards & toggles).
- `master_03_areas_distribution.png` — Geographic Areas & Distribution console (`مناطق مغطاة: 0`, `بدون مندوب: 7`, `إسناد مندوب` & `إيقاف`).
- `master_04_audit_logs_enhanced.png` — Enhanced Audit Logs console (plain-Arabic explanation, search, category chips, CSV export, Arabic action labels).
- `master_05_audit_detail_dialog.png` — Audit Log Detail Dialog (`oldValue`/`newValue`, actor, entity, reason, auditId).
- Plus prior verified session screenshots: `tour_admin_tab1_overview.png`..`tour_admin_tab6_audit.png`, `tour_rep_tab1_home.png`..`tour_rep_tab6_profile.png`, `tour_owner_add_venue_banner_applied.png`, `tour_verify_join_office_banner.png`.

---

## 12. External Requirements Pending Separate Approval
1. **Deploy Upgraded Cloud Functions to Staging (`aqar-bookings-test-20261009`):** Re-deploy the upgraded `representative_functions.js` (same 17 function names, zero schema breaking changes, zero `firestore.rules` changes required) so the live Staging backend activates `R-XXXXX` short codes, tariff versioning (`tariff_vN`), area-to-rep distribution sync, and Method B 5-decision handling.
2. **Host QR Web Fallback Page on `aysar93/aqar-pages`:** Publish `web/aqar-pages-ref/index.html` to `/ref/index.html`, plus `.well-known/assetlinks.json` (with Play App Signing SHA-256) and `.well-known/apple-app-site-association` for seamless App Links / Universal Links on installed & uninstalled phones.
3. **2nd Physical Phone QR Camera Scan Test:** Once `/ref/index.html` is live on GitHub Pages, scan the QR from a second Android/iOS phone (both installed and uninstalled) to complete external QR sign-off.

---

## 13. Remaining Items & Honest Readiness Status
- **Remaining:** Only the 3 external deployment/hosting items listed in Section 12 above. Zero compile errors, zero analyze issues, zero UI overflows, zero unauthorized role leaks.
- **Final Readiness Status:** **COMPLETE IN ISOLATED WORKTREE (`D:\Projects\aqar-representatives-integration`) — READY FOR STAGING FUNCTIONS DEPLOY & GITHUB PAGES `/ref/` HOSTING APPROVAL**

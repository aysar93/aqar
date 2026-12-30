# WEBSITE FEATURE MIGRATION REPORT

All missing features identified during the browser comparison were built locally in `D:/Projects/aqar/hosting/aqarat-alanbar/` with a ready-to-review Firebase Hosting config at `D:/Projects/aqar/firebase.hosting.aqarat-alanbar.json`.

**Production (`aqar-9f3f9`) was NOT deployed or modified.**

## Summary of Migrated & Built Files
- **Core Marketing & SEO Pages**: `index.html`, `browse.html`, `ramadi/index.html`, `fallujah/index.html`, `offices/index.html`, `about/index.html`, `contact/index.html`, `properties/{houses-for-sale,land-for-sale,apartments-for-rent}/index.html`.
- **Dynamic Deep-Link Fallback Pages**:
  - `property/index.html` — approved properties only, XSS-escaped, HTTPS-only images, personal phone hidden from public web scraping, Android intent + App Store fallback.
  - `office/index.html` — active offices only (fixes old site 404).
  - `project/index.html` — published & visible `rp_projects` only, **strict mediation rule** (zero owner phone/email/UID exposed).
  - `booking/venue/index.html` — active & verified/approved `booking_venues` only.
  - `booking/index.html` — private booking safe handoff (never queries Firestore on public web).
  - `ref/index.html` — representative referral smart link page (`LIVE_VERIFY_ENABLED = false`, strict regex, clipboard copy, Android intent).
- **Legal & Compliance Pages**: `privacy.html` (updated with account-deletion section), `terms.html`, `delete-account.html`, `data-deletion.html` (fixed app name to عقارات الانبار).
- **Infrastructure & Well-Known**:
  - `.well-known/assetlinks.json` (preserves all 6 SHA-256 fingerprints from live `aqarat-alanbar.web.app`).
  - `.well-known/apple-app-site-association` (preserves live `H96JUT8PUM.com.andalus.aqar` paths).
  - `404.html`, `robots.txt`, `sitemap.xml` (14/14 verified), `site.webmanifest`.
  - `firebase.hosting.aqarat-alanbar.json` (sets `Content-Type: application/json` for AASA & assetlinks, plus security headers `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy: strict-origin-when-cross-origin`).
- **Brand Alignment**: Colors aligned to Navy `#0F172A`, Gold `#C5A16B`, Pearl `#F8FAFC`; fonts Tajawal & Cairo; `lang="ar" dir="rtl"`.


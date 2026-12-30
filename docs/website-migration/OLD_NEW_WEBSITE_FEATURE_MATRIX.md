# OLD vs NEW WEBSITE FEATURE MATRIX

Source: Live browser inspection on desktop (`1214×548`) and mobile (`390×844`) plus HTTP probing of all routes.

| Route / Feature | Old Site (`aysar93.github.io/aqar-pages/`) | Live New Site (`aqarat-alanbar.web.app/`) | Migrated Local Package (`hosting/aqarat-alanbar/`) | Decision |
|---|---|---|---|---|
| `/` (Homepage) | 200 — Full marketing/SEO page (Cairo, `#0F172A`, `#D4AF37`) | 200 — Minimal 148-char launch page (Tajawal, `#1D2027`/`#FFFFFF`) | Complete page migrated, updated to `aqarat-alanbar.web.app` & `#C5A16B` | Migrated & aligned |
| `/privacy.html` | 200 | 200 (missing account-deletion mention) | Rebuilt with account deletion section & brand tokens | Migrated & enhanced |
| `/terms.html` | 200 | 404 | Rebuilt with brand tokens & Iraqi law/mediation terms | Migrated |
| `/delete-account.html` | 200 | 404 | Rebuilt (Play Store / App Store compliant) | Migrated |
| `/data-deletion.html` | 200 (had old name "عقار") | 404 | Rebuilt with official name **عقارات الانبار** | Migrated & fixed |
| `/property/?id=` | 200 (exposed `ownerPhone` on public web) | 404 | Rebuilt (`status == 'approved'` only, no personal phone leak) | Migrated & hardened |
| `/office/?id=` | **404** (listed in old AASA!) | 404 | **Newly created** (`status == 'active'` only) | Fixed & created |
| `/project/?id=` | **404** (used by `rp_service.dart`!) | 404 | **Newly created** (strict mediation: zero owner contact exposed) | Fixed & created |
| `/booking/venue/?id=` | 200 | 404 | Rebuilt (`active == true` & `verified`/`approved`) | Migrated & aligned |
| `/booking/?id=` | **404** (used by receipt QR fallback) | 404 | **Newly created** (private — never queries Firestore; safe app handoff) | Fixed & created |
| `/ref/?code=` | 200 (on `/aqar-anbar/ref/` & `/aqar-pages/ref/`) | 404 | Rebuilt (`LIVE_VERIFY_ENABLED = false`, strict regex, Android intent) | Migrated & hardened |
| `/browse.html` | 200 | 404 | Migrated with canonical updated | Migrated |
| `/ramadi/` | 200 | 404 | Migrated with canonical updated | Migrated |
| `/fallujah/` | 200 | 404 | Migrated with canonical updated | Migrated |
| `/properties/houses-for-sale/` | 200 | 404 | Migrated with canonical updated | Migrated |
| `/properties/land-for-sale/` | 200 | 404 | Migrated with canonical updated | Migrated |
| `/properties/apartments-for-rent/` | 200 | 404 | Migrated with canonical updated | Migrated |
| `/offices/` | 200 | 404 | Migrated with canonical updated | Migrated |
| `/about/` | 200 | 404 | Migrated with canonical updated | Migrated |
| `/contact/` | 200 | 404 | Migrated with canonical updated | Migrated |
| `/404.html` | 200 (redirect only for `/booking/venue/:id`) | 200 (static, no redirect) | Smart redirects for property, office, project, booking, venue, ref | Enhanced |
| `/sitemap.xml` | 200 (14 URLs + 2 videos) | 200 (2 URLs only) | Full 14 URLs + 2 videos on `aqarat-alanbar.web.app` | Migrated |
| `/robots.txt` | 200 | 200 | Points to new sitemap; disallows `/booking/` & `/ref/` | Migrated & hardened |
| `/site.webmanifest` | 200 (`#0f172a`) | 200 (`#1d2027` / `#efeeeb`) | Updated (`#0F172A` / `#F8FAFC`) | Aligned |
| `/.well-known/assetlinks.json` | 200 on root (1 SHA-256) | 200 (6 SHA-256 fingerprints!) | Verbatim copy of all 6 SHA-256 fingerprints | Preserved verbatim |
| `/.well-known/apple-app-site-association` | 200 on root (`octet-stream`) | 200 (`application/json`) | Verbatim copy (`H96JUT8PUM.com.andalus.aqar`) | Preserved verbatim |


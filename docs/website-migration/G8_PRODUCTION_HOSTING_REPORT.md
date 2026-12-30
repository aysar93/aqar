# G8 PRODUCTION HOSTING REPORT

- **Date**: 2026-12-29
- **Project**: `aqar-9f3f9`
- **Site ID**: `aqarat-alanbar`
- **Official Production URL**: `https://aqarat-alanbar.web.app/`
- **Config Used**: `D:/Projects/aqar/firebase.hosting.aqarat-alanbar.json` (`"site": "aqarat-alanbar"`, `"public": "hosting/aqarat-alanbar"`)
- **Files Deployed**: 36/36 files uploaded, finalized, and released strictly to `hosting:aqarat-alanbar`.
- **Command**:
  ```powershell
  firebase.cmd deploy --config firebase.hosting.aqarat-alanbar.json --project aqar-9f3f9 --only hosting:aqarat-alanbar --non-interactive
  ```

## Live Endpoint & Security Header Verification (`25/25 = 200`)
All 25 live endpoints returned HTTP `200` with `X-Content-Type-Options: nosniff` and `X-Frame-Options: DENY`:
- `/.well-known/assetlinks.json` → `200 | application/json` (6 SHA-256 fingerprints preserved verbatim).
- `/.well-known/apple-app-site-association` → `200 | application/json` (`H96JUT8PUM.com.andalus.aqar`).
- `/robots.txt` → `200 | text/plain; charset=utf-8`.
- `/sitemap.xml` → `200 | application/xml` (14/14 routes).
- `/site.webmanifest` → `200 | application/manifest+json`.
- `/`, `/browse.html`, `/ramadi/`, `/fallujah/`, `/offices/`, `/properties/{houses-for-sale,land-for-sale,apartments-for-rent}/`, `/about/`, `/contact/`, `/privacy.html`, `/terms.html`, `/delete-account.html`, `/data-deletion.html`, `/property/?id=invalid_test`, `/office/?id=invalid_test`, `/project/?id=invalid_test`, `/booking/?id=bk_test_123`, `/booking/venue/?id=invalid_test`, `/ref/?code=R-7K9P2` → all `200 | text/html; charset=utf-8`.

## Backward Compatibility (Old Site Preserved)
- `https://aysar93.github.io/aqar-pages/` → **HTTP 200** (untouched, preserved for transition).
- `https://aysar93.github.io/aqar-anbar/ref/?code=R-7K9P2` → **HTTP 200** (untouched, preserved for existing QR/referral links).
- **Note**: Live interactive browser smoke check could not attach to Chrome (`DevToolsActivePort` missing / remote debugging not enabled after server restart); all rendered/JS checks were already passed `23/23` on the exact same 36 files in G7 Preview (`https://aqarat-alanbar--g7-preview-toyijyjd.web.app`).

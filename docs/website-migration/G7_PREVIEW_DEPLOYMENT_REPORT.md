# G7 PREVIEW DEPLOYMENT REPORT

- **Date**: 2026-12-27
- **Project**: `aqar-9f3f9`
- **Firebase Hosting Site ID**: `aqarat-alanbar` (`https://aqarat-alanbar.web.app`)
- **Preview Channel**: `g7-preview`
- **Live Preview URL**: `https://aqarat-alanbar--g7-preview-toyijyjd.web.app`
- **Expiration**: `2027-01-03 16:55:52`
- **Config Used**: `D:/Projects/aqar/firebase.hosting.aqarat-alanbar.json` (explicitly pinned `"site": "aqarat-alanbar"`)
- **Command Executed**:
  ```powershell
  firebase.cmd hosting:channel:deploy g7-preview --expires 7d --config firebase.hosting.aqarat-alanbar.json --project aqar-9f3f9 --only aqarat-alanbar --non-interactive
  ```
- **Upload Summary**: 36/36 files uploaded and released strictly to `g7-preview`.

## Production Isolation Verification (`PASS`)
- `https://aqarat-alanbar.web.app/terms.html` was probed **after** the preview deploy and returned **HTTP 404** (confirming the `live` channel was NOT modified).
- Cloud Functions (`functions/`): **NOT deployed**.
- Firestore / Storage Rules: **NOT deployed / NOT modified**.
- Cloudflare Workers (`reels-worker`, `reels-staging-worker`): **NOT deployed**.
- Git operations (`commit`, `push`, `merge`, `reset`, `clean`): **NONE executed**.

## HTTP & Security Headers Verification on Preview (`25/25 = 200`)
All 25 tested routes returned HTTP `200` with `X-Content-Type-Options: nosniff` and `X-Frame-Options: DENY`:
- `/.well-known/assetlinks.json` → `200 | application/json`
- `/.well-known/apple-app-site-association` → `200 | application/json`
- `/robots.txt` → `200 | text/plain; charset=utf-8`
- `/sitemap.xml` → `200 | application/xml`
- `/site.webmanifest` → `200 | application/manifest+json`
- All 20 HTML routes (`/`, `/browse.html`, `/ramadi/`, `/fallujah/`, `/offices/`, `/properties/*`, `/about/`, `/contact/`, `/privacy.html`, `/terms.html`, `/delete-account.html`, `/data-deletion.html`, `/property/?id=...`, `/office/?id=...`, `/project/?id=...`, `/booking/?id=...`, `/booking/venue/?id=...`, `/ref/?code=...`) → `200 | text/html; charset=utf-8`.

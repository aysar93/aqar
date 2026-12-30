# G12 WEBSITE MIGRATION INTEGRATION REPORT

- **Date**: 2026-12-30
- **Status**: **PASS**
- **Official Site**: `https://aqarat-alanbar.web.app/` (already live from G8, 25/25 endpoints HTTP `200`, zero re-deploys in G12).
- **Legacy Site**: `https://aysar93.github.io/aqar-pages/` & `/aqar-anbar/ref/` (preserved live for backward compatibility).
- **GitHub `main` Sync**: All 36 files under `hosting/aqarat-alanbar/` plus `firebase.hosting.aqarat-alanbar.json`, Android/iOS App Links & Universal Links, Flutter share/referral URLs, `functions/representative_policy.js`, and Cloudflare Workers CORS updates are now integrated in `main` at **`4975e6c6adc3bb808273475bf9d63796cb2fdfc4`**.
- **Production Deploys in G12**: **NONE** (per G12 constraints).

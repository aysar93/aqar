# G8 CLOUDFLARE DEPLOYMENT REPORT

- **Date**: 2026-12-29
- **Diff Verified**: Strictly 1 line added to `ALLOWED_WEB_ORIGINS` (`"https://aqarat-alanbar.web.app"`) in each worker. Zero other functional changes.

## 1. Production Worker (`aqar-reels-api`)
- **URL**: `https://aqar-reels-api.aysar-aliraqe.workers.dev`
- **Version ID**: `bc16787a-4d51-458e-bdec-64cdff3a2eb1`
- **Environment**: `production` (`FIREBASE_PROJECT_ID=aqar-9f3f9`)
- **Unit Tests**: **11/11 PASS**
- **Live `/health`**: `{"ok":true,"service":"aqar-reels-api","environment":"production","firebaseProjectId":"aqar-9f3f9"}`
- **Live CORS Preflight (`OPTIONS /event`, `Origin: https://aqarat-alanbar.web.app`)**: **`204 | Access-Control-Allow-Origin: https://aqarat-alanbar.web.app`**

## 2. Staging Worker (`aqar-reels-staging-api`)
- **URL**: `https://aqar-reels-staging-api.aysar-aliraqe.workers.dev`
- **Version ID**: `87eed880-6cd4-4686-a176-b867654ba434`
- **Environment**: `staging` (`FIREBASE_PROJECT_ID=aqar-bookings-test-20261009`)
- **Unit Tests**: **15/15 PASS**
- **Live `/health`**: `{"ok":true,"service":"aqar-reels-staging-api","environment":"staging","firebaseProjectId":"aqar-bookings-test-20261009"}`
- **Live CORS Preflight (`OPTIONS /event`, `Origin: https://aqarat-alanbar.web.app`)**: **`204 | Access-Control-Allow-Origin: https://aqarat-alanbar.web.app`**

## Rollback Safety
Previous Cloudflare Worker versions remain available in Cloudflare Workers dashboard / `wrangler rollback` if ever needed.

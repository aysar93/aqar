# G7 SECURITY AND INTEGRATION REPORT

## 1. Security Verification Results
| Check | Result | Evidence |
|---|---|---|
| Owner phone / personal data exposure on `/property/` | **PASS** | `property/index.html` checks `status === 'approved'` and directs inquiries into the authenticated app. |
| Residential project mediation rule on `/project/` | **PASS** | `project/index.html` never reads or displays owner phone, email, name, or UID. |
| Private booking protection on `/booking/` | **PASS** | `booking/index.html` never queries Firestore on the public web. |
| Referral validation & no staging leak on `/ref/` | **PASS** | `LIVE_VERIFY_ENABLED = false`; `../../evil` rejected live in browser with `"رابط دعوة غير صالح"`. |
| `.well-known/assetlinks.json` integrity | **PASS** | `200 | application/json`, 6 SHA-256 fingerprints including verified OPPO device cert `CD:8F:D6:29:...`. |
| `.well-known/apple-app-site-association` integrity | **PASS** | `200 | application/json`, `H96JUT8PUM.com.andalus.aqar`, Firebase Auth paths excluded. |
| Security HTTP headers | **PASS** | `X-Content-Type-Options: nosniff` and `X-Frame-Options: DENY` confirmed on all 25 preview endpoints. |
| Production untouched | **PASS** | `https://aqarat-alanbar.web.app/terms.html` still returns `404`. |

## 2. Backend & Service Integration Changes (Still Local — Not Deployed)
- **`functions/representative_policy.js`**: `DEFAULT_SETTINGS.referralBaseUrl` updated locally to `https://aqarat-alanbar.web.app/ref/`. Needs Cloud Functions deploy after approval (note: existing `settings/representatives` doc in Firestore should also be checked in case it overrides the default).
- **`cloudflare/reels-worker/src/index.js`**: Added `"https://aqarat-alanbar.web.app"` to `ALLOWED_WEB_ORIGINS`. **Local unit tests: 11/11 PASS.** Needs production Worker deploy after approval.
- **`cloudflare/reels-staging-worker/src/index.js`**: Added `"https://aqarat-alanbar.web.app"` to `ALLOWED_WEB_ORIGINS`. **Local unit tests: 15/15 PASS.** Needs staging Worker deploy after approval.
- **Flutter app (`lib/`, `android/`, `ios/`, `test/`)**: **46/46 Flutter tests PASS** (verified in G5). Local only; requires new Android/iOS build & install to enable native `aqarat-alanbar.web.app` App Links / Universal Links.

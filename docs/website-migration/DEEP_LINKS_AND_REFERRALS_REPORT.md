# DEEP LINKS AND REFERRALS REPORT

## 1. Official & Backward-Compatible Link Formats
| Type | Official New URL | Legacy URL (Still Supported) | Custom Scheme |
|---|---|---|---|
| Property | `https://aqarat-alanbar.web.app/property/?id=<id>` | `https://aysar93.github.io/aqar-pages/property/?id=<id>` | `aqar://property/<id>` |
| Office | `https://aqarat-alanbar.web.app/office/?id=<id>` | `https://aysar93.github.io/aqar-pages/office/?id=<id>` | `aqar://office/<id>` |
| Residential Project | `https://aqarat-alanbar.web.app/project/?id=<id>` | `https://aysar93.github.io/aqar-pages/project/?id=<id>` | `aqar://project/<id>` |
| Booking | `https://aqarat-alanbar.web.app/booking/?id=<id>` | `https://aysar93.github.io/aqar-pages/booking/?id=<id>` | `aqar://booking/<id>` |
| Booking Venue | `https://aqarat-alanbar.web.app/booking/venue/?id=<id>` | `https://aysar93.github.io/aqar-pages/booking/venue/?id=<id>` | `aqar://venue/<id>` |
| Referral | `https://aqarat-alanbar.web.app/ref/?code=<CODE>` | `https://aysar93.github.io/aqar-anbar/ref/?code=<CODE>` & `/aqar-pages/ref/?code=<CODE>` | `aqar://ref/<CODE>` |

## 2. Live Verification Files on `https://aqarat-alanbar.web.app/`
- **Android Digital Asset Links** (`/.well-known/assetlinks.json`): HTTP 200, `application/json`, package `com.andalus.aqar`, **6 SHA-256 fingerprints** including production fingerprint `CD:8F:D6:29:9E:C6:B3:F2:7F:69:7A:5C:78:D7:EC:92:A4:EC:13:E7:50:F1:40:DB:1D:1B:8F:DE:96:89:F5:76`.
- **iOS Universal Links** (`/.well-known/apple-app-site-association`): HTTP 200, `application/json`, `appID: H96JUT8PUM.com.andalus.aqar`, `paths: ["NOT /__/auth/action/", "NOT /__/auth/handler/", "NOT /_/*", "/*"]`.

## 3. Referral Code Integrity
- Both new short codes (`R-XXXXX`, excluding `0, O, 1, I, L`) and legacy codes (`REP-XXXXXX`) are preserved verbatim.
- `effectiveReferralLink` now outputs `https://aqarat-alanbar.web.app/ref/?code=<CODE>`.
- On the public web page `/ref/`, invalid/malformed codes are rejected before rendering, `LIVE_VERIFY_ENABLED` remains `false` (no staging/production exposure), and users can either open the app directly or copy the code cleanly.
- No commission calculation, attribution window, or Firestore schema was altered.


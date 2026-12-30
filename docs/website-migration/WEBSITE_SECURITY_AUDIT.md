# WEBSITE SECURITY AUDIT

## Findings & Remediations

| Area | Finding | Severity | Status | Action Taken |
|---|---|---|---|---|
| Property Web Page (`property/index.html`) | Old `aqar-pages/property/index.html` displayed raw `ownerPhone` / `publisherPhone` / `officePhone` directly on the public web and did not check `status === 'approved'` in JS. | Medium | Remediated in migrated page | Enforced `status === 'approved'`, XSS escaping (`esc`), HTTPS-only images, and moved direct contact inside the authenticated app. |
| Residential Projects (`project/index.html`) | Mediation rule requires zero direct owner contact between client and project owner. | Critical | Enforced | `project/index.html` never reads or renders owner phone, email, name, or UID; directs users to the app's sales center workflow. |
| Private Bookings (`booking/index.html`) | Firestore rules block unauthenticated access to `/bookings/{id}`. | High | Enforced | `booking/index.html` never queries Firestore on the web; serves only a safe authenticated app handoff. |
| Referral Landing (`ref/index.html`) | Must not query Staging/UAT or leak representative accounts. | High | Enforced | Kept `LIVE_VERIFY_ENABLED = false`, strict regex `^(R-[2-9A-HJ-NP-Z]{4,8}|REP-[A-Z0-9]{4,12})$`, escaped output, Android intent only to `com.andalus.aqar`. |
| Search Engine Indexing | Private/dynamic endpoints should not be indexed. | Low | Enforced | `noindex,nofollow` on dynamic pages + `Disallow: /booking/` and `Disallow: /ref/` in `robots.txt`. |
| HTTP Security Headers | Need clickjacking/MIME-sniffing/referrer protection on Hosting. | Medium | Ready in config | Added `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy: strict-origin-when-cross-origin` in `firebase.hosting.aqarat-alanbar.json`. |
| Secrets / Admin Keys | Checked migrated site for admin keys or service accounts. | Critical | PASS | Only standard public Firebase Web client config (`aqar-9f3f9`) is used; zero admin keys or tokens present. |
| Firestore / Storage Rules | Must not bypass or weaken rules. | Critical | PASS | Zero modifications to `firestore.rules`, `storage.rules`, or `database.rules.json`. |


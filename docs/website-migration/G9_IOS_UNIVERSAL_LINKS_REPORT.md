# G9 IOS UNIVERSAL LINKS REPORT

- **Date**: 2026-12-29
- **Status**: **PASS (Static Configuration Ready — Physical iPhone Build Required for Live Tap Test)**
- **Bundle ID (`project.pbxproj`)**: `com.andalus.aqar` (all 3 build configs link `Runner/Runner.entitlements`).
- **Team ID (AASA)**: `H96JUT8PUM` (`appID: H96JUT8PUM.com.andalus.aqar`; supplied during Codemagic/Xcode signing, not hardcoded in `project.pbxproj`).
- **Associated Domains (`ios/Runner/Runner.entitlements`)**:
  - `applinks:aqarat-alanbar.web.app` (primary official)
  - `applinks:aysar93.github.io` (backward compatibility)
- **Live `https://aqarat-alanbar.web.app/.well-known/apple-app-site-association`**:
  - HTTP `200`, `Content-Type: application/json`
  - `appID`: `H96JUT8PUM.com.andalus.aqar`
  - `paths`: `["NOT /__/auth/action/", "NOT /__/auth/handler/", "NOT /_/*", "/*"]`
- **AppDelegate.swift**: Accepts `aqarat-alanbar.web.app` (`/ref`, `/ref/`, `/referral`, `/property/`, `/office/`, `/project/`, `/booking/`) plus legacy `aysar93.github.io`.
- **Remaining**: Compile, sign, and tap-test on a physical iPhone (macOS/Xcode/Codemagic). No physical iPhone test is claimed here.

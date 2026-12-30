# G7 WEBSITE BROWSER TEST REPORT

- **Preview URL Tested**: `https://aqarat-alanbar--g7-preview-toyijyjd.web.app`
- **Viewports**: Desktop (`1280×720`) & Mobile (`390×844` / narrow mobile screenshot)
- **Overall Result**: **PASS (23/23 pages + 5/5 static/well-known files)**
- **Blocking Bugs**: **0**
- **JS Console Errors**: **0** (only expected HTTP 404 console logs on the two intentional 404 test routes)
- **Horizontal Overflow**: **0** on desktop and mobile

## Page-by-Page Summary
| # | Route | Result | Evidence |
|---|---|---|---|
| 1 | `/` | **PASS** | Full Arabic RTL landing page, hero, search form, phone demo, `discover-app.mp4` & `for-offices.mp4` loaded (200/206), Cairo font loaded, FAQ accordion & WhatsApp button. |
| 2 | `/browse.html` | **PASS** | All 6 city/category cards rendered cleanly. |
| 3 | `/ramadi/` | **PASS** | Neighborhoods list & CTA rendered cleanly. |
| 4 | `/fallujah/` | **PASS** | Search sections & safety notice rendered cleanly. |
| 5 | `/offices/` | **PASS** | Office benefits & WhatsApp/tel CTAs rendered cleanly. |
| 6 | `/properties/houses-for-sale/` | **PASS** | Rendered cleanly, 7/7 requests 200. |
| 7 | `/properties/land-for-sale/` | **PASS** | Rendered cleanly, 7/7 requests 200. |
| 8 | `/properties/apartments-for-rent/` | **PASS** | Rendered cleanly, 7/7 requests 200. |
| 9 | `/about/` | **PASS** | Rendered cleanly, 7/7 requests 200. |
| 10 | `/contact/` | **PASS** | Rendered cleanly. |
| 11 | `/privacy.html` | **PASS** | Includes `"حذف الحساب والبيانات"` section with links to `/delete-account.html` & `/data-deletion.html`. |
| 12 | `/terms.html` | **PASS** | Rendered cleanly. |
| 13 | `/delete-account.html` | **PASS** | Clear instructions + `aysar.aliraqe@gmail.com`. |
| 14 | `/data-deletion.html` | **PASS** | Confirmed official name `"عقارات الانبار"`. |
| 15 | `/property/?id=invalid_test_id` | **PASS** | Clean `"هذا العقار غير متاح حالياً"`, no stack trace, no phone leak. |
| 16 | `/office/?id=invalid_test_id` | **PASS** | Clean `"المكتب غير متاح حالياً"`. |
| 17 | `/project/?id=invalid_test_id` | **PASS** | Clean `"المشروع غير متاح حالياً"`, no owner contact leak. |
| 18 | `/booking/?id=bk_test_123` | **PASS** | Privacy protection notice + `"افتح الحجز في التطبيق"` + store buttons; zero Firestore reads. |
| 19 | `/booking/venue/?id=invalid_test_id` | **PASS** | Clean `"المكان غير متاح حالياً"`. |
| 20 | `/ref/?code=R-7K9P2` | **PASS** | Code `R-7K9P2` rendered, tagline `"أول منصة عقارية متكاملة في الانبار"`, **copy button clicked → `"تم نسخ الكود: R-7K9P2"`**, 0 backend calls. |
| 21 | `/ref/?code=../../evil` | **PASS** | Cleanly rejected with `"رابط دعوة غير صالح"`. |
| 22 | `/nonexistent-page-xyz` | **PASS** | Custom Arabic 404 page with home & download CTAs. |
| 23 | `/property/prop_abc123` | **PASS** | Smart 404 JS redirect navigated to `/property/?id=prop_abc123`. |

## Minor Non-Blocking Polish Items
1. Homepage DevTools issue: 3 search form fields lack explicit `<label>` associations.
2. Mobile sticky bar bidi spacing: `Androidو iPhone` renders slightly tight (easy RTL `<span dir="ltr">` fix).
3. Direct browser hits on raw JSON files (e.g., `assetlinks.json`) trigger a 404 for `/favicon.ico`.
4. Canonical footer links on `/` point to `https://aqarat-alanbar.web.app/...` (expected for production; just worth noting during preview testing).

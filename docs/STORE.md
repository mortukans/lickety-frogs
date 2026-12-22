# Store status — Lickety Frogs (store agent, 2026-12-22)

Site (GitHub Pages, main /docs): https://mortukans.github.io/lickety-frogs/ — `support.html`, `privacy.html`, `terms.html`, `app-ads.txt`.
app-ads.txt that AdMob checks is the domain-root one, https://mortukans.github.io/app-ads.txt (already lists pub-8093231342012061).
AdMob ids: `docs/ADMOB.md`. EU consent message "European regulations message - Lickety Frogs" PUBLISHED (31 extra languages, Do not consent = on). No IDFA message. US-states message not created.

## App Store Connect (app 6850789859, version 1.0) — scripts in tools/asc (all idempotent)
- `listing.mjs`: name, subtitle, description, keywords, promo, support/marketing/privacy URLs, Games › Puzzle + Casual,
  age rating (Advertising YES, crude humor infrequent → **9+**), content rights, copyright, review notes + contact, manual release.
- `subscriptions.mjs`: group "No-Ads Pass" (22741680): `.pass.yearly` €19.99 + 1-week free trial, `.pass.monthly` €3.99.
- `iaps.mjs`: `.removeads.forever` €7.99, `.coins.small` €1.99, `.coins.medium` €4.99, `.coins.large` €9.99.
- All 6 products are **MISSING_METADATA** only because the review screenshots are missing. Save real app screenshots as
  `design-review/store/review-pass.jpg` (No-Ads Pass screen) and `design-review/store/review-shop.jpg` (shop), re-run both scripts.
- `public-link.mjs`: external group "Friends" exists, public link https://testflight.apple.com/join/JdV7Ngcr (active after beta review).
  Run it after the first VALID build: it adds the build and submits for Beta App Review.
- Export compliance: `ITSAppUsesNonExemptEncryption = NO` in project.yml, nothing to do in ASC.

## App Privacy label (web only: App Store Connect → App Privacy) — NOT DONE: Chrome was signed out of ASC
Privacy policy URL: https://mortukans.github.io/lickety-frogs/privacy.html. "Do you collect data?" Yes. Tracking: yes (ATT after level 3).

| Data type | Purposes | Linked | Tracking |
|---|---|---|---|
| Identifiers → Device ID | Third-party advertising, Analytics | Yes | Yes |
| Usage data → Advertising data | Third-party advertising, Analytics | Yes | Yes |
| Usage data → Product interaction | Third-party advertising, Analytics | Yes | Yes |
| Location → Coarse location | Third-party advertising, Analytics | Yes | Yes |
| Diagnostics → Performance data | Third-party advertising, Analytics | Yes | No |
| Diagnostics → Crash data | Analytics | No | No |
Then Publish.

## Owner to do
- Sign in to App Store Connect in Chrome (or fill the App Privacy label above yourself) and publish it.
- Paid Apps Agreement, bank and tax are already needed for products to load (check Business shows "Active").
- EU trader status / address on the store page (Business → trader); name/trademark check for "Lickety Frogs".
- After launch: AdMob → App settings → add App Store link (id 6850789859).

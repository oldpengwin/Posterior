# Posterior — compliance register

**Research date:** 2027-01-01. **Status:** working register, not legal advice.  
**Product profile:** free, MIT, open-source iOS/iPadOS reader; UK developer; no developer backend, no analytics/ads/tracking/IAP; per-forum accounts; user-initiated offline copies; read-only display of forum posts/comments; import of the user's own DRM-free EPUBs; 17+ age rating.

## Bottom line

No one can honestly guarantee an app will never be sued in any country. What follows is the practical map: the regimes that actually touch this product, the ones that do not, and the concrete controls. The largest realistic exposures for Posterior are **Apple App Review/UGC rules, forum terms and trademarks, copyright in offline copies/screenshots, and the privacy notice** — not the dozens of national privacy statutes that mainly regulate backends and data brokers.

## Regimes that apply

| Area | What applies | Posterior exposure | Required control |
|---|---|---|---|
| **Apple App Review** | Guidelines 1.2 (UGC), 2.3 (metadata), 2.5.1 (APIs), 4.1 (copycats), 4.2 (minimum functionality), 4.8 (login services), 5.1 (privacy), 5.1.1(v) (account deletion), 5.2 (IP), 5.6 (developer code of conduct) | The app displays UGC; signs in to a forum account; uses LessWrong/EA/AF names; has an EPUB import. 1.2 reporting/blocking/contact is the concrete gap; 4.8 may not apply because this is the forum's own email/password login, not a social login; 5.1.1(v) depends on whether "sign in" counts as account creation. | In-app **Report on forum** and **Hide/Block author** for comments; **Delete/Close forum account** link; accurate age/metadata; no unauthorized logos; no misleading "affiliated". |
| **Trademark and forum terms** | LessWrong, EA Forum, Alignment Forum names/marks; their ToS/API policies; App Review 5.2 | Nominative use of the names, no official logos (the switcher uses text + an SF Symbol); direct public GraphQL/search use; no developer redistribution. The App Store subtitle uses the forum names. | "Not affiliated" in listing, app, README and Terms; no forum logos without permission; use public API with sane rate limits; no scraping; review each forum's ToS and API terms; avoid implying endorsement. |
| **Copyright (posts, comments, screenshots)** | US DMCA, EU/UK copyright and private-copying rules, App Review 5.2 | Offline copies are user-initiated for personal reading, not distributed by the developer. App Store screenshots and product-page copy may reproduce public post text/titles. | Keep offline storage local/user-initiated; no developer re-hosting; use your own/cleared content in screenshots; add IP/DMCA contact; respond to takedowns. |
| **UK/EU privacy** | UK GDPR, EU GDPR (including Art. 27 representative), PECR; App Store "App Privacy" | The app stores a forum token in Keychain, local feed/library/draft data, local notifications. No developer server. The developer may still be a controller for on-device processing; the forum is a separate controller. | Privacy policy with identity, purposes, lawful basis, categories, retention, recipients, rights, complaints, children, security; "Data Not Collected" in App Privacy; consider an EU representative if the app is offered to EU users and Article 27 applies; ICO/EU privacy contact. |
| **US privacy/children** | CCPA/CPRA, other state privacy laws, COPPA, California AADC (in litigation: NetChoice v. Bonta, 9th Cir. 2026); FTC Act | No sale/share, no analytics; no actual knowledge of children; 17+ rating. The app does not collect to a developer backend. | "Do not sell/share" statement; no sale/share technical path; no children-directed design; age 17+; privacy notice; avoid age-data collection. |
| **Online safety** | UK Online Safety Act (user-to-user/children duties); EU Digital Services Act (intermediary/hosting; trader status); US COPPA | The forums host the UGC; Posterior is a read-only client. The safety duties are not automatically the same as the forum's, but the app must not create new hosting or new risk. The EU DSA **trader** declaration is an App Store Connect form. | No posting/upload of public content; age 17+; report to forum; no re-hosting; complete the DSA trader form; keep the app's privacy/security contact. |
| **Accessibility** | EU Accessibility Act (from 28 June 2025; e-book/reader services), UK Equality Act, App Store accessibility; US ADA considerations | The app is a reading tool; imports EPUB; iOS native controls; some VoiceOver/Dynamic Type support. The microenterprise exemption may apply. | VoiceOver labels, Dynamic Type, contrast, reduce-motion; document accessibility features; EAA review before EU launch at scale. |
| **Product safety (EU)** | Cyber Resilience Act (applies late 2027; open-source rules), Product Liability Directive (software in scope from Dec 2026; free/open-source outside commercial activity excluded), GPSR (consumer products) | Free/open-source, no hardware, no back end. CRA/PLD exposure is low but not zero if the app is deemed commercial. | Security-by-design; vulnerability handling; notices; no claims of absolute safety; track delayed EU rules. |
| **Export/encryption** | US EAR; App Store export compliance; `ITSAppUsesNonExemptEncryption` | HTTPS/system crypto; no custom/proprietary encryption; Info.plist declares non-exempt encryption false. | Keep the declaration; re-check if adding custom crypto or VPN-like features. |
| **Open-source/fonts** | MIT (app, SwiftSoup, ZIPFoundation, KaTeX), ET Book font licence, Apple SF Symbols terms | Licences require notices; the app is MIT. | Add `THIRD_PARTY_NOTICES.md`; retain MIT/font notices; no use of forum logos; attribute correctly. |
| **Consumer/contract** | UK Consumer Rights Act (free app), App Store standard EULA, consumer law | Free, no purchase, no subscription. | Terms of use: no warranty, limitation, governing law, acceptable use, third-party content; App Store EULA applies. |

## Regimes that mostly do not bite this product

- GDPR/CCPA data-broker and sale provisions — no sale, no sharing, no analytics backend.
- COPPA — no developer collection from children; 17+ rating; no child-directed design.
- HIPAA, PCI, financial, gambling, alcohol, health — not applicable.
- Digital Markets Act — developer is not a gatekeeper.
- AI Act — no AI model; system TTS/RSVP/noise are not AI system features as used.
- EU Data Act, interoperability — no connected product or data holder.
- Ad-tech, ATT — no tracking/ads.
- China PIPL/ICP, Russia localization, India DPDP, Brazil LGPD, Japan APPI, Korea PIPA — these matter only to the extent the app is distributed and targets those markets. The app stores data locally; there is no developer collection. China distribution adds ICP/content/App Store-China constraints that a global App Store release does not solve.

## Highest-priority actions

1. **App Review 1.2** — add a report-to-forum action and a hide/block-author control on comments; publish a contact. Without this the App Review can reject a UGC client.
2. **App Review 5.1.1(v)** — add a "Delete/close your forum account" link to the selected forum's account settings, even though Posterior does not create the account.
3. **App Privacy** — set **Data Not Collected** in App Store Connect (the policy and manifest are already consistent: `NSPrivacyTracking=false`, no collected data types). This is web-only; the API cannot set it.
4. **App Store DSA trader** — complete the trader declaration in App Store Connect for EU distribution.
5. **Privacy policy** — add controller identity, lawful bases, rights (access/erasure/portability/objection), retention, recipients (the selected forum/image hosts), children, security, complaints, and whether an EU representative is appointed.
6. **IP/terms** — add Terms, IP/DMCA contact, third-party notices, and the "not affiliated" statement; review the three forums' API/ToS terms; do not use their logos.
7. **Screenshots** — none are in App Store Connect yet (`appScreenshotSets` returns empty). Use the app's own UI; avoid personal data; clear any third-party content.
8. **Accessibility** — document VoiceOver/Dynamic Type/contrast and verify before claiming EAA compliance.
9. **EU representative/UK ICO** — check Article 27/ICO registration based on the actual controller and EU/UK offering; this is a legal-entity decision, not a code one.
10. **Lawyer review** before App Store submission if the app is to be global: a short review of privacy policy, Terms, trademark use, and UGC reporting is the cheapest insurance.

## Sources

- Apple App Review Guidelines, including 1.2 UGC, 4.8 login, 5.1.1(v), 5.2 IP: https://developer.apple.com/app-store/review/guidelines/
- Apple 5.1.1(v) account deletion: https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion
- Apple App Privacy: https://developer.apple.com/app-store/app-privacy-details/
- Apple EU DSA trader requirements: https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/
- Apple encryption export: https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations
- UK Online Safety Act 2023: https://www.legislation.gov.uk/ukpga/2023/50/schedule/1/part/1/2024-08-23/data.xml
- Ofcom children's safety duties: https://www.ofcom.org.uk/online-safety/protecting-children/protection-of-children-duties-under-the-online-safety-act
- EU Digital Services Act: https://eur-lex.europa.eu/eli/reg/2022/2065/oj
- GDPR Article 27 (EU representative): https://www.legislation.gov.uk/eur/2016/679/article/27
- European Accessibility Act (overview and first-year update): https://www.taylorwessing.com/de/insights-and-events/insights/2026/06/the-eaa-and-bfsg-recap-and-update
- EU Cyber Resilience Act: https://eur-lex.europa.eu/eli/reg/2024/2847/oj
- EU Product Liability Directive 2024/2853: https://eur-lex.europa.eu/eli/dir/2024/2853/oj
- COPPA: https://www.ftc.gov/legal-library/browse/rules/childrens-online-privacy-protection-rule-coppa
- CCPA/CPRA: https://oag.ca.gov/privacy/ccpa
- NetChoice v. Bonta (9th Cir. 2026, California AADC): https://cdn.ca9.uscourts.gov/datastore/opinions/2026/03/12/25-2366.pdf
- LessWrong FAQ (site/terms starting point): https://www.lesswrong.com/posts/2rWKkWuPrgTMpLRbp/lesswrong-faq

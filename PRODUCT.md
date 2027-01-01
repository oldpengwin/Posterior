# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Stack

Native SwiftUI application for iPhone and iPad, deployment target iOS 18.0. The core logic is a local Swift package, `PosteriorCore`. HTML is sanitized with SwiftSoup; EPUB containers are read with ZIPFoundation. The app is built on GitHub-hosted macOS runners with Xcode 26 and has a direct TestFlight route. There is no developer-operated backend.

## Users

Readers of LessWrong, the EA Forum, and the Alignment Forum who want one private iPhone/iPad reader with each site’s own reading language, no developer account, no analytics, and no reading-history server. They read offline, listen with the screen locked, write in their own forum accounts, and want their saved copies to expire on the window they chose.

## Product Purpose

Posterior is a local-first, multi-forum reader. It signs directly into the reader’s own LessWrong, EA Forum, or Alignment Forum account, follows each site’s feed and article presentation, and keeps the feed, drafts, credentials, reading state, and offline library on the device. Success means a reader can switch from LessWrong to the EA Forum to the Alignment Forum without leaving the app, read each in its own visual language, save an article for 3, 7, or 30 days, listen with the phone locked in text, focus, or captions mode, speed-read with RSVP, play reading noise, and write a draft while the developer operates no server and collects no data.

## Positioning

A native, open-source, native-tab-bar reader that follows each source’s own interface rather than flattening three communities into one invented feed. The app is small enough to audit, stores no user data on a developer service, and lets people keep only compressed copies of the pages they choose. Hacker News is a considered fourth source; it enters only if its feed, comments, search, and offline behavior can meet the same contract.

## Operating Context

- The app runs on iPhones and iPads, in portrait and landscape, online and offline.
- Sources: LessWrong, EA Forum, and Alignment Forum. Each is a ForumMagnum site with its own host and account session.
- The source switcher is the first control on Home: the selected forum’s wordmark/menu on the left and native segmented source tabs in the centre. The bottom navigation remains a native `TabView` tab bar.
- The app must be usable without signing in for public reading. Signing in is required for drafts in that forum’s account and is independent per forum.
- The device is the renderer: saved pages are compressed local archives rendered by the app’s WebKit template with the source’s typography and palette.
- The library is shared across sources; drafts, sessions, and identities are per source.

## Capabilities and Constraints

- iPhone and iPad only. iOS 18.0 is the minimum, with forward compatibility for iOS 27.
- Follow Apple HIG for navigation, controls, touch targets, Dynamic Type, accessibility, sheets, safe areas, and platform motion. Native tab bar and native controls; no custom global navigation.
- Per-source interfaces verified from the live sites: LessWrong cream/moss editorial rows with ET Book headings and New York body; EA Forum white/teal card grid with sans headings; Alignment Forum cream/indigo editorial treatment. The reader CSS carries each source’s page, accent, and heading voice.
- LessWrong’s open-source hot/time-decay ranking is implemented in PosteriorCore; the server’s `magic` feed supplies the candidate set for Recommended, with per-forum decay parameters and a precomputed local sort.
- Feed modes: Recommended, Recent, and Top; the EA Forum maps these to Featured and New & upvoted. Server ordering is preserved where the site’s ranking depends on account activity.
- Read posts, save them offline, read top-level comments online, and share a post. Karma, score, comment count, and the reading typography carry the LessWrong aesthetic.
- Offline archives contain sanitized HTML, extracted reading text, and locally stored images. Metadata and text are compressed. A real ZIM container is not used; the chosen path is rendered Markdown/HTML, stored as a smaller native archive that WebKit renders offline.
- The save control offers an explicit 3, 7, or 30-day window. Saved articles expire at the end of that window. Local notifications are scheduled at the chosen window’s countdown milestones, the Library shows the remaining time, and expired archives are removed. “Keep Longer” offers the same three windows and restarts the countdown.
- Text-to-speech uses the system speech synthesizer and the best installed Apple voice by default. Enhanced and Premium voices can be selected. It supports background playback while the phone is locked, lock-screen controls, full-text word highlighting, a single-word focus view, and a captions view.
- RSVP is a silent reader with a draggable words-per-minute slider, an optimal-recognition-point highlight, punctuation pauses, and a native pause control.
- White, grey (inverse A-weighting), and brown noise are generated as seamless on-device loops and play as a reading bed, with volume and a timer. Noise and narration do not play over each other.
- EPUB import supports DRM-free reflowable EPUBs and renders them through the same reader template.
- Profile search and profile reading, feed browsing, and drafts use each source’s own online surface. Search is an online action; the offline library and saved posts remain usable without it.
- Fully free. No advertising, subscriptions, analytics, tracking, or in-app purchases.
- Anonymous public reading is available. Account credentials are exchanged directly with the selected source; only the returned token is stored in the device Keychain. The developer never receives it.
- The repository is public and licensed MIT. Project and app authorship use the name **Frost**; Apple’s legal seller identity is controlled by Apple and may display the account’s legal name.

## Brand Commitments

- Product name: Posterior. The maker and repository author name is Frost.
- App mark: the supplied stacked-folio scrolls with orange bookmark on deep teal, supplied by the owner and used as the app icon and brand mark. No substituted or invented icon.
- Visual authority is each site’s own reading interface, not a generic reading-app theme. The app shell uses SF Pro and native materials; content uses the source’s type and colour.
- The app must not look like a generic AI-generated “calm reading app” or a purple-gradient productivity tool.
- Use Apple’s system iconography and controls. Where a site control has no native equivalent, prefer the native control.
- Open source, free, and local-first are binding product commitments.

## Evidence on Hand

- Live LessWrong: <https://www.lesswrong.com> and GraphQL <https://www.lesswrong.com/graphql>, fetched 2027-01-01.
- EA Forum: <https://forum.effectivealtruism.org>; source UI inspected in a real browser on 2027-01-01. GraphQL endpoint `/graphql`.
- Alignment Forum: <https://www.alignmentforum.org>; source UI inspected in a real browser on 2027-01-01. GraphQL endpoint `/graphql`.
- LessWrong source: `ForumMagnum/ForumMagnum` at `master`, 2027-01-01. Ranking is in `packages/lesswrong/lib/scoring.ts`; feed query example in `components/posts/HomePostsList.tsx`; login mutation in the generated schema.
- App ID: `com.oxfrost.posterior`, created through the App Store Connect API on 2027-01-01 under seed `H7D7784WHB`.
- Repository: <https://github.com/oldpengwin/Posterior>, public.
- CI: GitHub Actions on macOS; the current fast compile/test route is `macos-15-intel` with Xcode 26 and an automatically chosen iPhone simulator.
- App Store Connect API does not permit creating the app record (`/v1/apps` returned 403 CREATE). The record must be created in App Store Connect for the upload to complete.
- TestFlight route: the team’s existing GitHub Actions + App Store Connect API + `altool` route, as used by ReMusic; no Codemagic.

## Product Principles

1. The device owns the data. The developer owns no server, database, or analytics account for this app.
2. Each forum remains the source of truth for its public identity and account state.
3. Reading is the product. Chrome recedes; the post, the saved library, and the voice come first.
4. Every feature must work without a connection or state clearly why it cannot.
5. Native behavior over website imitation, except where the visual identity requires the site’s own materials.
6. A source is only present when its own UI and content contract are respected.

## Accessibility & Inclusion

- WCAG contrast targets for text and controls in both themes.
- Dynamic Type up to the largest accessibility sizes for native UI.
- VoiceOver labels on every control, including custom feed rows and the RSVP transport.
- 44×44 pt minimum touch targets.
- Reduce Motion respected; no custom transitions that fight the system.
- Background audio, word-level highlight, one-word focus, and captions provide multiple ways to consume the same article.

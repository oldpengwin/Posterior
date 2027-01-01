# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Stack

delegated: native SwiftUI application for iPhone and iPad, deployment target iOS 18.0, built with Xcode 27 on a GitHub-hosted macOS runner. Core logic is a local Swift package (`Packages/LessWrongCore`). HTML is sanitized with SwiftSoup; EPUB containers are read with ZIPFoundation. There is no developer-operated backend.

## Users

LessWrong readers who want the site's reading experience on their own iPhone or iPad without a central account or reading-history store. They read while commuting or offline, listen to long posts while the phone is locked, and want to write drafts in the same account.

## Product Purpose

A local-first LessWrong client. It signs directly into the reader's own LessWrong account, compares the site, and keeps each person's feed, drafts, credentials, reading state, and offline library on their device. Success means a reader can open the app, read the hot feed, save an article for offline reading, listen to it with the screen off, and write a draft, while the developer operates no server and collects no data.

## Positioning

A native, open-source reader that mirrors LessWrong's own UI rather than inventing a competing reading product. The app is small enough to audit, stores no user data on a developer service, and lets people keep only compressed copies of the posts they choose, with a three-day offline window.

## Operating Context

- The app is used on iPhones and iPads, in portrait and landscape, online and offline.
- LessWrong is the source of truth for accounts, feed data, posts, comments, profiles, and server drafts.
- The app must be usable without signing in for public reading. Signing in is required for personal drafts.
- The device is the renderer: saved articles are stored in a compressed local archive and rendered by the app's WebKit reader template.

## Capabilities and Constraints

- iPhone and iPad only. iOS 18.0 is the minimum; the build must remain compatible with iOS 27.
- Follow Apple HIG for navigation, controls, touch targets, Dynamic Type, accessibility, sheets, safe areas, and platform motion.
- Reproduce LessWrong's visual vocabulary: cream paper, dark charcoal dark mode, moss-green accent, serif reading text, dense editorial feed rows.
- Public hot feed using LessWrong's classic Hacker News-style time-decay algorithm, plus Recent and Top orderings.
- Read posts, save them offline, read top-level comments online, and share a post.
- Offline archives contain sanitized HTML, extracted reading text, and locally stored images. Metadata and text are compressed. A real ZIM container is not used because the user allowed a rendered Markdown/HTML path; the app instead builds a smaller native archive that WebKit renders offline.
- Saved offline articles expire after 72 hours. The app schedules local notifications at 24, 48, and 72 hours, shows the remaining time in the Library, and removes expired archives. "Keep longer" resets the 72-hour window explicitly.
- Text-to-speech uses the system speech synthesizer and installed Apple voices. It supports background playback while the phone is locked, lock-screen controls, full-text word highlighting, a single-word focus view, and a captions view.
- RSVP is a silent reader with a draggable words-per-minute slider, an optimal-recognition-point highlight, punctuation pauses, and a native pause control.
- White, grey, and brown noise are generated on device and play as a looping reading bed. Noise pauses while narration plays.
- EPUB import supports DRM-free reflowable EPUBs and renders them through the same reader template.
- Profile search and profile reading, feed browsing, and drafts use LessWrong's own online surface. Search is an online action; the offline library and saved posts remain usable without it.
- Fully free. No advertising, subscriptions, analytics, tracking, or in-app purchases.
- Anonymous public reading is available. Account credentials are exchanged directly with LessWrong; only the returned token is stored in the device Keychain. The developer never receives it.
- The repository is public and licensed MIT. The project and app authorship use the name **Frost**; Apple's legal seller identity is controlled by Apple and may still display the account's legal name.

## Brand Commitments

- Product name: LessWrong Reader. The maker and repository author name is Frost.
- The visual authority is LessWrong.com's own reading interface: serif editorial content, cream paper, moss green, restrained panels, clear typographic hierarchy.
- The app must not look like a generic AI-generated "calm reading app" or a purple-gradient productivity tool.
- Use Apple's system iconography and controls. Where a site control has no native equivalent, prefer the native control.
- Open source, free, and local-first are binding product commitments.

## Evidence on Hand

- Live site: <https://www.lesswrong.com> (fetched 2027-01-01).
- Live GraphQL endpoint: <https://www.lesswrong.com/graphql> — post, user, comment, login, and draft schema introspected on 2027-01-01.
- LessWrong source checkout: ForumMagnum/ForumMagnum at `master` on 2027-01-01 (ranking code in `packages/lesswrong/lib/scoring.ts`; feed query in `components/posts/HomePostsList.tsx`; login mutation in the generated GraphQL schema).
- App ID: `com.LessWrong.Reader`, Apple seed ID `H7D7784WHB` (repository owner's team).
- TestFlight route: GitHub Actions on an Xcode 27 runner, following the owner's already-shipped ReMusic pipeline; no Codemagic.

## Product Principles

1. The device owns the data. The developer owns no server, database, or analytics account for this app.
2. LessWrong remains the source of truth for the reader's public identity and account state.
3. Reading is the product. Chrome recedes; the post, the saved library, and the voice come first.
4. Every feature must work without a connection or state clearly why it cannot.
5. Native behavior over website imitation, except where the visual identity requires the site's own materials.

## Accessibility & Inclusion

- WCAG contrast targets for text and controls in both themes.
- Dynamic Type up to the largest accessibility sizes for native UI.
- VoiceOver labels on every control, including custom feed rows and the RSVP transport.
- 44×44 pt minimum touch targets.
- Reduce Motion respected; no custom transitions that fight the system.
- Background audio, word-level highlight, one-word focus, and captions provide multiple ways to consume the same article.

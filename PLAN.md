# LessWrong Reader — plan and evidence

Updated 2027-01-01.

## Goal

Ship a native iPhone/iPad LessWrong client to TestFlight, open source, local-first, with the complete reading/offline/audio/RSVP/library feature set. The acceptance check is a TestFlight build that launched, plus a repository a stranger can clone.

## Constraints

- iOS/iPadOS 18.0 minimum; compatible with iOS 27.
- Apple HIG.
- LessWrong's own UI language, not a new brand world.
- No developer backend, analytics, ads, or in-app purchases.
- The reader's own account and data.
- Free and open source.
- TestFlight delivery with GitHub CLI and GitHub Actions; no Codemagic.

## Steps

1. **Green-light the delivery route.** GitHub repo exists and is public; App ID exists; API/GraphQL access verified; Xcode 27 runner label confirmed.
   - Check: `gh repo view oldpengwin/Lesswrong-Reader` returns public; `com.LessWrong.Reader` lookup returns `W7V32HXMKK`.
2. **Write product and design contracts.** PRODUCT.md, DESIGN.md, license, repository basics.
   - Check: all three files exist; design tokens match the live site values.
3. **Build pure Swift core.** Hot ranking, expiry policy, RSVP timing/tokenization, narration segmentation, archive metadata.
   - Check: `swift test` in `Packages/LessWrongCore` passes and a deliberately failing test proves the harness.
4. **Build network/auth layer.** GraphQL client, login mutation, keychain token, user/post/comment/profile/draft queries, bounded errors.
   - Check: Xcode unit tests decode live-shaped fixtures; token never enters logs or UserDefaults.
5. **Build storage and offline.** Compressed HTML/text archives, image download and resize, 72-hour expiry, notifications, background cleanup, feed cache.
   - Check: core expiry tests pass; Xcode test measures archive compression and rejects path traversal.
6. **Build reader UI.** Tabs, feed, post WebKit reader, comments, profiles, search, library, drafts, settings, login.
   - Check: simulator launch survives; screenshots of home/post/library in light, dark, and iPad.
7. **Build audio and RSVP.** Background TTS with lock-screen controls and three display modes; RSVP; noise generator/feature.
   - Check: verbatim unit tests for timing; simulator screenshot of narration and RSVP; Info.plist audio mode verified.
8. **Build EPUB import.** DRM-free reflowable EPUB parsing, path traversal refusal, cap enforcement, reader rendering.
   - Check: fixture EPUB round-trip test; hostile archive test rejects.
9. **Build delivery pipeline.** XcodeGen project, AppStore export, TestFlight workflow, App Store Connect metadata, signing material, TestFlight group.
   - Check: GitHub Actions archive + export + upload succeeds; `asc` returns VALID build.
10. **Verify and close.** CI tests, simulator screenshots, App Store Connect build state, README and privacy/support pages, independent security review.
    - Check: TestFlight build appears in the internal group; repository contains no secrets; `task_review.py --phase review` passes.

## Current evidence (measured)

- GitHub repository: public, `https://github.com/oldpengwin/Lesswrong-Reader`.
- GitHub account identity: `oldpengwin` / display name “Frost (pengwin)”, user id 271764855.
- App ID: `W7V32HXMKK`, `com.LessWrong.Reader`, universal, seed `H7D7784WHB`.
- App Store Connect API key: `whoami` returned `{"ok": true, "bundle_ids": 5}`.
- Live GraphQL: `posts`, `post`, `users`, `comments`, `currentUser` selectors exist; login mutation returned by schema; public `posts` query returned real data.
- Ranking source: `packages/lesswrong/lib/scoring.ts` uses `Math.round((baseScore / Math.pow(ageInHours + 2, 1.15))*1e6)/1e6` for the classic HN score.
- Site palette: page `#F8F4EE` / `#262626`; paper `#fff` / `#000`; primary `#5F9B65`; link `#327E09` / `#788E6A`.
- Xcode 27 is GA on GitHub via runner label `xcode-27` (annex issue 15397); stable `macos-26` image currently lists Xcode 26.6 and iOS 26.5.
- TestFlight route: `macos-15-intel` / Xcode 26 / manual distribution signing in the owner's ReMusic repo; no Mac on desk.

## Open facts to verify in the build

- Draft revision submission exact type conversion (markdown vs HTML) — verify by code reading; live draft write needs the owner's credentials.
- Profile directory search provider — confirm whether LessWrong's GraphQL has a native path or the search route must be used.
- App Store Connect certificate availability and profile creation.
- Real TTS background behavior on iPhone hardware; the simulator cannot prove locked-screen audio.

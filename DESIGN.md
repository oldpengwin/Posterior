# Posterior — Design

## World

**A quiet native reader with three editorial worlds inside it.** Posterior is the shell: a native iOS tab bar, a source switcher, system sheets and controls, and a shared offline library. LessWrong, the EA Forum, and the Alignment Forum remain visibly themselves. LessWrong is cream stock and moss ink with ET Book headings and New York reading text; the EA Forum is a white/teal card world with sans headings; the Alignment Forum is cream and indigo editorial paper. The app does not flatten them into one invented theme. Hacker News is a considered fourth world; it is not shown until its interface and content contract are complete.

The supplied mark — stacked ivory scrolls with an orange bookmark on deep teal — is Posterior’s app icon and brand mark. It sits at the top of the You tab as the product identity and on the home screen through the system icon mask.

## Source palette and type

| Role | LessWrong | EA Forum | Alignment Forum |
|---|---|---|---|
| Page | `#F8F4EE` / `#262626` | `#F7F8FA` / `#101416` | `#F8F5EE` / `#191713` |
| Paper | `#FFFFFF` / `#000000` | `#FFFFFF` / `#191F21` | `#FFFFFF` / `#24211B` |
| Accent | `#426C46` / `#869F8A` | `#0C8799` / `#65C7D4` | `#4250B1` / `#A6ABFF` |
| Link | `#327E09` / `#9DBE90` | `#0C8799` / `#7CD9E5` | `#4250B1` / `#A6ABFF` |
| Type | `#1A1A1ADE` / `#FFFFFFDE` | `#0B1D19` / `#F1F5F4` | `#1A1A1A` / `#F3EFE6` |
| Muted | `#1A1A1A99` / `#FFFFFF99` | `#5A6A6D` / `#AAB6B9` | `#5C5C5C` / `#B0ACA3` |
| Headings | ET Book | SF Pro, bold | ET Book |
| Reading body | New York | New York | New York |
| Feed | Cream editorial rows | White/teal card grid | Cream/indigo editorial rows |

Rules:

- Each source owns its page ground, accent, link colour, heading voice, and feed shape. Do not tint an article with another source’s accent.
- The tab bar and system chrome use the selected source’s accent. Native materials stay for bars and sheets.
- Red is reserved for errors and destructive actions. There is no decorative colour.
- White text on a source accent is allowed only where measured contrast passes; the play/pause button is a large shape, not body text.

## Typography

- **UI:** SF Pro through the system text styles and Dynamic Type.
- **LessWrong / Alignment reading:** ET Book for article and feed titles and display moments; New York for long-form body text.
- **EA Forum:** SF Pro bold for headings; New York for article body and excerpts.
- **Code and measurements:** SF Mono / `ui-monospace`.
- **Scale:** article body 19 px at normal size, 1.65 line height, 68–72 character measure. Post title 32–38 px. Feed titles 20–22 px. UI labels 15–17 px.
- The site’s proprietary Warnock Pro, Freight Sans Pro, and Gill Sans Nova are not shipped; system faces carry their roles. ET Book is shipped under its own licence.

## Composition

- **Home:** a source switcher at the very top: the selected forum’s wordmark/menu on the left, segmented source tabs in the centre. The feed mode control sits below. LessWrong and the Alignment Forum use dense editorial rows in a paper panel; the EA Forum uses a two-column adaptive card grid with preview images, title, author, read time, karma, and comment count. No card grid for LessWrong.
- **Post:** one article column in the source’s own reading surface. The top bar holds back, share, save, and comments. A bottom safe-area bar holds Listen, RSVP, and Noise.
- **Library:** inset grouped list, Offline then Drafts. Each offline row shows source, title, author, size, remaining time, and a progress indicator over the window the reader chose. Swipe to remove or Keep Longer. Drafts are scoped to the selected forum.
- **Search:** profile search for the selected forum with monogram, display name, handle, karma, and a short bio.
- **You:** the Posterior mark, the selected forum’s account, and listening settings. Settings are grouped rows, not cards.
- **Narration:** full-bleed source surface. Text, Focus, and Captions share one transport. Focus places one word at optical centre with the ORP in the source accent.
- **RSVP:** full-screen source surface. One large word, ORP in the source accent, thin progress line, a draggable WPM slider, back/forward five, and one play control.
- **Noise:** compact sheet: White / Grey / Brown, volume, timer, one play control. It continues while the phone is locked and pauses narration.
- **EPUB:** same article surface and reader settings; import through the native document picker.

On iPad, the native tab bar adapts across the top. Feed and article measure stay centred; the page ground extends full-bleed.

## Source switcher

The source switcher is part of the page top, not a second tab bar:

- Left: a `Menu` labelled with the currently selected forum’s wordmark or mark. It opens a dropdown listing LessWrong, Effective Altruism, and Alignment Forum.
- Centre: a native segmented `Picker` with LessWrong, EA Forum, and Alignment.
- Selecting either control changes the API host, account session, feed, search, drafts, and reader palette. The feed source and account never mix.
- The switcher is rendered in the selected source’s colour. Each option keeps its own name; no invented umbrella brand replaces a forum.

## Native controls

- `TabView` with `Tab` and `.tabViewStyle(.automatic)` for Home, Library, Search, and You.
- `NavigationStack` per tab. Large titles on the Library, Search, and You roots; the Home source switcher is pinned at the top.
- Sheets for sign-in, comments, save options, and noise. Full-screen covers for RSVP and the immersive narration player.
- `.searchable` for profile search; system `List`, `Section`, `Picker`, `Slider`, `Toggle`, `alert`, and `confirmationDialog`.
- SF Symbols only. `house`, `bookmark`, `magnifyingglass`, `person`, `play.fill`, `pause.fill`, `text.alignleft`, `waveform`, `bubble.right`, `book.pages`, `bell`, `square.and.arrow.up`, `plus`.
- No custom back gesture. No overlay on the leading edge. No custom tab bar.

## Reader Web Template

- Semantic article HTML; max width 720 px; 20 px side padding; 19 px body; 1.65 line height.
- ET Book headings on LessWrong and the Alignment Forum; sans headings on the EA Forum.
- Links take the source accent; blockquotes use its 2 px bar and tint.
- Images are full measure, rounded 6 px, with captions in secondary text.
- Footnotes follow the site’s compact pattern; superscript links stay legible.
- Math uses the bundled KaTeX distribution from the app’s local assets.
- Code uses system mono on a tinted panel.
- The template respects both colour schemes and the app’s light/dark setting.
- The page carries the source’s palette and heading voice; unknown site classes and inline styles are removed by sanitization.

## Motion

- System push, sheet, and tab transitions only.
- RSVP word changes use a short opacity transition that honours Reduce Motion.
- The listening mode switch crossfades content. No parallax, no confetti, no ambient animation.
- Haptics only on save and on RSVP play/pause.

## App Icon

The supplied mark: stacked ivory scrolls with an orange bookmark on a deep teal field. The app icon is rebuilt as a full-bleed opaque square from the supplied 1254 px master, so iOS applies its own mask. The original master and the derived icon are in `Brand/`; `tools/make_icon.py` reproduces the asset. No substituted icon.

## Voice

Plain, calm, specific. “Saved for 7 days.” “1 day left.” “Narration continues while your phone is locked.” Errors say what happened and what to do. No marketing voice inside the app.

## Avoid

- Purple gradients, glass cards, or soft neon as an app-wide theme.
- Flattening the three forums into one colour or one invented typeface.
- Web navigation bars or website footer links inside the app.
- Card grids of icon + heading + paragraph.
- Emoji as icons or unicode symbols standing in for SF Symbols.
- A fake waveform, fake progress ring, or decorative chart.
- Hiding LessWrong’s serif reading voice behind all-SF type.
- Custom modals where a system sheet or alert is right.

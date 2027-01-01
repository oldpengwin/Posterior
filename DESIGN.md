# LessWrong Reader — Design

## World

**LessWrong on paper.** The site's reading surface, moved to a pocket-sized native app: warm cream stock, one moss-green ink, charcoal dark mode, editorial serif for the argument, and a compact sans for navigation. The app keeps LessWrong's density and typography but uses Apple's navigation, sheets, controls, and motion. We are not building a new brand world; LessWrong is the world, and Frost is the maker.

The site's live palette was read from the homepage CSS on 2027-01-01. The site's proprietary Warnock Pro, Freight Sans Pro, and Gill Sans Nova are replaced with system New York for reading and SF Pro for UI. This preserves the editorial voice and stays inside Apple's typography rules and open-source licensing.

## Color

| Role | Light | Dark | Source |
|---|---|---|---|
| Page | `#F8F4EE` | `#262626` | `--lw-background-color-default` |
| Paper / cards | `#FFFFFF` | `#000000` | `--lw-background-color-paper` |
| Primary text | `rgba(0,0,0,0.87)` | `rgba(255,255,255,0.87)` | `--lw-text-color-normal` |
| Secondary text | `rgba(0,0,0,0.60)` | `rgba(255,255,255,0.60)` | site text dim tiers |
| Hairline | `rgba(0,0,0,0.08)` | `rgba(255,255,255,0.08)` | site panel darken |
| Moss ink | `#426C46` | `#869F8A` | site primary dark / tertiary |
| Moss fill | `#5F9B65` | `#5F9B65` | site primary main |
| Link | `#327E09` | `#788E6A` | site link color |
| Reading highlight | `rgba(95,155,101,0.20)` | `rgba(134,159,138,0.28)` | site primary-translucent |

Rules:

- Page ground and paper carry the surface. Moss is an accent, not a wash.
- Text on moss fills uses a dark ink or a verified dark enough moss. Never white on `#5F9B65` at body size without checking contrast.
- The reader uses site colors, not pure system backgrounds. System materials stay for bars and sheets.
- Red is reserved for errors and destructive actions. There is no decorative color.

## Typography

- **UI:** SF Pro through `.font(.body)`, `.headline`, `.title`, `.title2`, `.title3`, `.caption`, `.footnote`; Dynamic Type throughout.
- **Reading:** New York through `Font.system(..., design: .serif)`. In WebKit: `font-family: ui-serif, "New York", "Iowan Old Style", Georgia, serif`.
- **Code and measurements:** SF Mono / `ui-monospace`.
- **Wordmark:** serif, uppercase, tracked, slim. It is a text lockup, not a copied logo asset.
- **Scale:** article body 19 px at normal size, 1.65 line height, 68–72 character measure. Post title 32–38 px serif. Feed titles 20–22 px serif. UI labels 15–17 px sans.
- The site's type scale was read on 2027-01-01; system equivalents are used at each role.

## Composition

- **Home:** compact wordmark header, tabbed feed switcher, then dense editorial rows. Score rail on the left; title, byline, age, tags, and comment count to the right. No card grid. A quiet "Quick takes" prompt is not included in the first release.
- **Post:** the article is one column with the title in the page, not a floating card. A bottom safe-area control bar holds Listen, RSVP, and Noise. Top bar holds back, share, and save.
- **Library:** inset grouped list: Offline, then Drafts. Each offline row shows title, author, age left, size, and a 3-day progress indicator. Swipe to remove. Expired rows never remain visible.
- **Search:** native search field. Profile results are rows with monogram, display name, handle, karma, and a short bio. Empty and error states carry instructions, not decoration.
- **You:** account identity, sign-in state, and settings. Settings are grouped rows, not cards.
- **Narration:** full-bleed paper panel. Three modes — Text, Focus, Captions — share one transport. Mode switching is a native segmented control. The Focus word sits at optical centre with the ORP in moss.
- **RSVP:** full-screen paper. One large word, ORP in moss, thin progress line, draggable WPM slider, pause button. No cards.
- **Noise:** a compact sheet with three plain labels (White, Grey, Brown), volume, a timer, and one play control. No animated waveform.
- **EPUB:** same article surface and same reader settings. Import is a native document picker.

On iPad, the app can present the top-level sections as a sidebar. Feed and article measure stay centred; the page ground extends full-bleed.

## Native Controls

- `TabView` with `Tab` and `.tabViewStyle(.sidebarAdaptable)` for the four sections.
- `NavigationStack` per tab. Large titles where they fit; inline title on the article and narration views.
- Sheets for sign-in, settings, save options, and noise. Full-screen cover for RSVP because it is an immersive reading mode.
- `.searchable` for profile search; system `List`, `Section`, `Picker`, `Slider`, `Toggle`, `alert`, and `confirmationDialog`.
- SF Symbols only. Proposed: `house`, `bookmark`, `magnifyingglass`, `person`, `play.fill`, `pause.fill`, `text.alignleft`, `captions.bubble`, `circle.grid.2x2`, `book.pages`, `bell`, `square.and.arrow.up`, `plus`.
- No custom back gesture. No overlay on the leading edge. No custom tab bar.

## Reader Web Template

- Semantic article HTML; max width 720 px; 20 px side padding; 19 px body; 1.65 line height.
- Headings New York/serif, tight tracking, extra space above.
- Links moss with a 1 px underline offset.
- Blockquotes have a 2 px moss bar and tinted background.
- Images: full measure, rounded 6 px, `max-height: none`. Captions use secondary text.
- Footnotes use the site's compact pattern; superscript links stay legible.
- Math uses a bundled KaTeX distribution, loaded only from the app's local assets.
- Code uses system mono on a tinted panel.
- A sticky `%` progress line is not added; the WebKit scrollbar is enough.
- The template respects both color schemes and the app's light/dark setting.
- Unknown classes and inline styles from the site are removed by sanitization; only the app's controlled typography remains.

## Motion

- System push, sheet, and tab transitions only.
- One authored moment: the RSVP word enters with a 120 ms fade and 0.97→1 scale; it honours Reduce Motion and becomes instant.
- The listening mode switch crossfades content. No parallax, no confetti, no ambient animation.
- Haptics only on save and on RSVP play/pause.

## App Icon

A cream square with a deep moss serif **L** whose stem becomes a bookmark ribbon. No gradients, no glow, no small text. It reads at 60 px on the home screen and at 1024 px in the store. Background is opaque.

## Voice

Plain, calm, specific. "Saved for 3 days." "2 days left." "Narration continues while your phone is locked." Errors say what happened and what to do. No marketing voice inside the app.

## Avoid

- Purple gradients, glass cards, or soft neon.
- Web navigation bars or website footer links inside the app.
- Card grids of icon + heading + paragraph.
- Emoji as icons or unicode symbols standing in for SF Symbols.
- A fake waveform, fake progress ring, or decorative chart.
- Hiding LessWrong's serif reading voice behind all-SF type.
- Custom modals where a system sheet or alert is right.

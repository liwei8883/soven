# Soven brand

Decided 2026-12-22. The app icon and visual identity reflect Soven (*Sovereign* + *Haven*): calm,
legible, and understated.

## The mark

The **Soven** wordmark in clean neo-grotesque charcoal (`#1C1C1E`), centered on a soft diagonal
gradient tile that transitions from pale sky blue (`#A8C7F5`) through misty ice (`#DCE9F7`) to
warm ivory cream (`#FCEFE2`).

- Source of truth: `assets/brand/soven-icon-source-1024.png` (1024 × 1024 full-bleed square tile).
- `assets/brand/soven-mark.svg`: the wordmark alone as a single compound `M/L/C/Z` path, viewBox
  `0 0 100 100` in tile coordinates, `#1C1C1E` fill.
- `assets/brand/soven-icon.svg`: rounded squircle tile (`rx=27`, hairline `#D4DAE3` edge) +
  sky-to-ivory gradient + wordmark. This is the app icon and favicon.
- `assets/brand/soven-icon-on-blue.svg`: the tile framed on a soft sky backdrop for store listings
  and splash art.
- `assets/brand/soven-mark-rgba-688.png`: transparent 688 px raster fallback of the wordmark.
- `assets/brand/soven-cover.png` / `assets/brand/soven-cover.svg`: wide README hero banner.
- `docs/app-icon.png`: 512 px rounded-squircle RGBA icon with a hairline edge.

The icon is **not** the agent's chat avatar. The default face is the bundled **dragon**
(`web/public/avatars/`, Android `avatar/`); users can pick an emoji or create one in the avatar
studio.

## Colour

Sampled from the icon tile and wordmark.

| Token | Value | Use |
|---|---|---|
| `brand.tile.start` | `#A8C7F5` | top-left sky blue of the tile gradient |
| `brand.tile.mid` | `#DCE9F7` | misty ice center transition |
| `brand.tile.end` | `#FCEFE2` | bottom-right warm ivory cream |
| `brand.ink` | `#1C1C1E` | wordmark fill on light surfaces |
| `brand.dark.tile` | `#141D2E` | dark-mode icon backdrop |

### Light theme

| Token | Value | Contrast | Use |
|---|---|---|---|
| `primary` | `#015CFB` | 5.35 on white | links, primary buttons (white text), status line |
| `primary.container` | `#E5F0FF` | — | selected rows, chips |
| `ink` | `#000000` | 21 on white | your message pill (white text), the send button and the scroll-to-latest disc (white arrow), the selected tab's disc |
| `pill` | `#F2F2F7` |  | the agent's message pill |
| `primary.tint` | `#EEF5FF` | — | subtle highlighted surfaces |
| `bg` | `#FFFFFF` |  | the chat, the pill bar, the menus and the drawer |
| `bg.grouped` | `#F2F2F7` | — | the settings pages (unchanged from OpenMinis) |
| `surface` | `#FFFFFF` | — | cards, input |

### Dark theme

| Token | Value | Contrast | Use |
|---|---|---|---|
| `primary` | `#58A6FF` | 8.3 on `#000`, 6.7 on `#1C1C1E` | links, buttons (black text), status line |
| `primary.container` | `#1A2B4A` | — | selected rows, chips |
| `ink` | `#FFFFFF` | 21 on `#000` | your message pill (black text), the send button and the scroll-to-latest disc (black arrow), the selected tab's disc |
| `pill` | `#1C1C1E` |  | the agent's message pill |
| `bg` / `surface` / `surface.2` | `#000000` / `#1C1C1E` / `#2C2C2E` | — | unchanged from OpenMinis |

Rules: one accent hue only. Code blocks, thinking text and links that OpenMinis coloured with
iOS blue, orange and green become `primary` plus neutrals. The conversation itself is
monochrome: your pill, the send button and the selected tab are the ink colour on the
canvas, and the blue is left to links and the status line (`ChatColors.kt`, written by
`scripts/rebrand.py`). The dragon's own colours stay inside the avatar; they are not UI
colours.

## Android mapping (done in S1)

- Adaptive icon: background layer = solid `#FFFFFF`; foreground layer = the mark as a
  `VectorDrawable` whose `fillColor` is the two-stop linear gradient above; monochrome layer =
  the same path with a flat fill (Android tints it).
- Icon skins (activity aliases kept from OpenMinis): *Auto* = white tile; *Light* = white tile;
  *Dark* = `#0F1B33` tile with a white mark.
- Notification small icon: the mark, flat white, 24 dp.
- Never ship the old OpenMinis icon, name or the letter-n drafts.

## Don'ts

- Don't recolour the mark outside the blue gradient / flat white / flat black.
- Don't rotate, outline, or add a shadow to the stroke.
- Don't place the mark on the brand blue without the white tile (contrast).
- Don't use another product's mark, name or blue as an asset; the only mark is ours.

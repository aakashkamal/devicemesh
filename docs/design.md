# DeviceMesh — design system

The look I went for is calm and physical, a bit like smart-home hardware: a warm grey background, frosted glass
tiles, and one coffee-brown accent that only marks what is live or active. Display type is large. I kept away
from decorative gradients, heavy shadows and the stock Material look.

## Color
| Token | Value | Use |
|---|---|---|
| bgTop / bgBottom | `#EDECE9` → `#D8D7D3` | screen background (vertical), plus a soft white radial glow top-left (opacity .6, radius 0.9) |
| glass | white @ 52% + BackdropFilter blur σ=24 | tiles, sheets, dock |
| glassBorder | white @ 75% (top-left) → white @ 15% (bottom-right), 1px | tile edge highlight |
| shadow | `0 14 34 rgba(20,20,20,.08)` + `0 2 6 rgba(20,20,20,.04)` | tiles only |
| ink | `#141414` | primary text, active dock button fill, toggle "on" track |
| ink2 | `#5E5E5A` | secondary text |
| ink3 | `#9A9994` | captions, disabled |
| accentFill (latte) | `#E8D5BE` | THE accent surface: the one active tile, primary button |
| accentInk (espresso) | `#2B1A10` | text/icons on latte (~12:1 contrast) |
| accent (roast) | `#8B5E3C` | thin data marks only: packets, progress arcs, bars — never behind text |
| accentLight (light roast) | `#D6B896` | marks on dark surfaces (scanner brackets) |
| ok | `#4F9D69` | alive dot |
| warn | `#D9A23B` | suspect / low battery |
| bad | `#D2553F` | dead / rejected |

The accent appears at most on ONE tile per screen + data marks. Status colors only as small dots/rings, never as fills.

## Type (bundled fonts, offline)
- Display: **Inter Tight 800**, letter-spacing −4%, 56 / 40 / 32. Used for the giant word behind hero art, big numbers.
- Title: Inter Tight 600, 22 / 18, −1%.
- Body: Inter 400, 15 / 14, line-height 1.35.
- Caption: Inter 500, 12, ink2/ink3. Sentence case. Never all caps.
- All live numbers: `FontFeature.tabularFigures()` so they don't jitter.

## Shape & spacing
- 4pt grid; spacing 4 · 8 · 12 · 16 · 20 · 24 · 32. Screen padding 20.
- Radius: tile 28, sheet 32 (top), small control 16, pill 999.
- Tile anatomy (from the reference): round 40px icon badge top-left (white glass; espresso circle with latte icon on the accent tile), control (toggle / chevron) top-right, title + caption bottom-left. Min tile height 148.
- Pill chips: height 32, glass, Inter 500 13.
- Icon buttons: 44px circles, glass.
- Dock: floating pill, 20 from bottom, glass, 4 circular 52px buttons; active = ink fill + white icon, others glass + ink icon. Icons: Lucide-style 1.75px stroke (use `lucide_icons` package), never filled Material icons.
- Toggle: custom, 52×30 track; off = white glass with ink3 knob; on = ink track, white knob. Knob moves with spring.

## Motion (purposeful only)
- Press: scale 0.97, spring (stiffness 420, damping 28). Every tappable tile/button.
- Entrance: tiles stagger 45 ms, fade + translateY 18 → 0, 460 ms easeOutCubic. Once per screen visit.
- Page transitions: shared-axis fade-through (animations package) 320 ms; tile → detail uses Hero on the tile surface.
- Numbers: count tween 300 ms when values change (AnimatedFlipCounter style, tabular).
- Topology: nodes "breathe" (scale 1 → 1.035, 2.4 s, offset phase per node); each ChunkAssigned spawns a coffee packet travelling coordinator → node along a slight curve (550 ms easeInOutCubic), each ChunkCompleted a small ink packet back. Dead node: ring turns bad red with one 600 ms pulse, orb desaturates to 30%, edge becomes dashed; its packets visibly re-route. Rejoin: expanding ok-green ripple.
- Haptics: selection on toggle, medium on node join, heavy on node dead.
- Respect `MediaQuery.disableAnimations` (reduce to fades).

## States
Every data screen designs loading (skeleton shimmer in glass), empty (one line + action), error (bad-colored dot + plain sentence + retry) states. Copy is short and human: "Looking for meshes on this Wi-Fi…", not "Scanning network nodes".

## Accessibility
Contrast ≥ 4.5:1 for text on glass (ink/ink2 only, never ink3 for essential text). Tap targets ≥ 44. Semantics labels on custom painters (topology announces "3 nodes, 1 offline").

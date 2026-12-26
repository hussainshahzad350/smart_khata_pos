# Build Spec v1: Splash, Home, Sell/Buy, Receipt

Place at `docs/redesign/BUILD_SPEC_V1.md`. This turns the approved mockups ("Smart Khata, visual system v1.1") into measurements. Where this spec gives a number, build that number. Values are dp/sp unless noted. Screenshots of the mockups should be attached as the visual reference.

## 0. Scope

Build exactly these: **Splash**, **Home**, **Sell and Buy** (search, line items, sticky total bar, collapsed extras, search results and empty state restyled), **Receipt screen and receipt card**. Shared components these need (money text, activity row, date band, brand mark) are in scope.

Not in scope: Stock, Product, Cash, Opening, Existing stock, Reports, Backup, Settings, and any ledger, posting, validation, below-cost, idempotency or schema logic. Shared components also used by History and the legacy screens must stay backward compatible; History inherits the new activity row and date band, so verify it with goldens.

Behaviour never changes: draft logic, operation IDs, below-cost acknowledgement, cash guard, cancellation, share logic.

## 1. Tokens (additive; do not remove existing tokens)

Map to existing roles wherever one exists. Existing roles used: surface, canvas, ink, grey, violet, border/divider, positive (+ tint), caution (+ tint), info tint.

New tokens to add:

| Token | Light | Dark |
|---|---|---|
| heroFill | #4B3FC9 | #3F34A8 (existing primary deep) |
| onHero | #FFFFFF | #FFFFFF |
| onHeroMuted | white at 80% | white at 80% |
| heroPanel | white at 14% | white at 14% |
| bandFill (date band) | #F8F9FC | slightly lighter than dark surface (derive from existing dark palette) |

Text styles to add (Roboto, tabular figures on all numbers via `FontFeature.tabularFigures()`):
- `micro`: 11 / w600, letterSpacing 0.8, uppercase (apply `toUpperCase()` in the widget), grey.
- `numHero`: 34 / w700 (line height 1.15).
- `numLarge`: 26 / w700.
- `numRow`: 15 / w700. `numStat`: 15 / w600.
- `title15`: 15 / w600. `wordmark`: 18 / w700, letterSpacing -0.2.

Shapes: radius 12 (cards, buttons, search), radius 10 (stepper, price field, hero stat panel), radius 6 (tag), pill (chips). Dividers: 1 dp hairline in the existing divider color.

Allowed raw dp values in these screens: use the numbers in this spec only. Any other number must be a named token.

Money format everywhere in these screens: thousands separators, no ".00" (paisa only if non-zero), "PKR" at 50% font size before the number with a 3 dp gap in hero/total/stat values, and at 11 sp in row amounts. Signed row amounts read "PKR +1,400" and "PKR −1,800" (small PKR, then sign, then number; Unicode minus). Amounts never wrap: `softWrap: false`, with scale-down to fit if needed.

## 2. Shared components

**BrandMark** (`LedgerMark`): rounded square, "K". Use the existing branding asset/widget if it renders the K tile; otherwise draw the K as a vector. Sizes: 32 (app bar), 64 inside the splash tile, 14 (receipt footer). Corner radius = 25% of size.

**AmountText**: single money widget for everything in these screens. Props: paisa, size style, color, showSign, wholeRupees.

**ActivityTile** (shared with History): height 56, horizontal padding 16, 12 gap.
- Avatar: 36 circle. Sale: positive tint + positive icon (bag). Purchase: caution tint + caution icon (download arrow). Other records: info tint + violet icon.
- Title: `title15`, 1 line, ellipsis. Subtitle: 12 sp grey, 1 line: "{Type} · {time}", for example "Sale · 8:56 PM".
- Amount (right): `numRow`, positive color for money in, caution color for money out, none for stock-only rows.
- Title content: first product name for sale/purchase ("Airpod ANC/ENC Double Dark"; several products: "Logitech Silent M220 + 1 more"). Other record types keep their existing titles (for example "Expense · Transport", "Existing stock added").
- Whole row is the tap target; bottom hairline except the last row.

**DateBand** (shared): height 28, horizontal padding 16, `bandFill`, `micro` label ("TODAY", "YESTERDAY", "5 NOV"), bottom hairline.

**ActivityCard**: surface, 1 dp border, radius 12, clips children; groups DateBand + tiles.

## 3. Splash (new, `BrandSplash`)

- Full screen `heroFill`. Centre column, 12 gap: 96x96 white tile, radius 24, brand mark 64 in `heroFill` strokes; 12 below it, wordmark text "Smart Khata" at 34 / w700 white (letterSpacing -0.3); tagline "Stock, sales and cash. Always clear." 16 sp, white 88%, centered, max width 240, line height 1.4.
- Footer: 48 from the bottom, `micro` style, white 80%: "OFFLINE · SIMPLE · YOURS".
- Use: show while the first snapshot loads (replace the first-load skeleton in `ShopHome`). No artificial delay; it disappears when data is ready. The welcome page for unopened shops stays.

## 4. Home (`home_redesign.dart` and shell)

Top to bottom, 16 side padding:

1. **App bar**, 56, surface, bottom hairline. Left: BrandMark 32, 10 gap, wordmark "Smart " in ink and "Khata" in violet. No other icons.
2. **Info strip** (only when needed, existing behaviour), 40, restyled with tokens.
3. **Hero card**, margin top 12, padding 16, radius 12, `heroFill`, text `onHero`:
   - Row: business name `title15` white (left), date "Wed, 11 Nov" 12 sp `onHeroMuted` (right), baseline aligned, 12 below.
   - `micro` "CASH AVAILABLE" in `onHeroMuted`; below it `numHero` amount (PKR at 50%).
   - Stat panel, margin top 14, padding 10 vertical and 12 horizontal, radius 10, `heroPanel`; three equal columns each with a `micro` label and a `numStat` value 2 below: SALES TODAY, PROFIT TODAY, STOCK AT COST.
   - Profit label has an eye icon button (icon 14) after it. Tap area 48x48 using an expanded hit target that does not add height. Hidden state shows "••••". Persisted choice (existing provider).
   - Whole-rupee values on Home (existing `wholeRupees`).
4. **Actions**, margin top 12, gap 12: Sell filled (violet, white text) and Buy outlined (1.5 dp violet border, violet text on surface). Height 48, radius 12, text 16 / w600, plus icon 20 with 6 gap.
5. **Section header**, margin top 20, bottom 8: "Recent activity" 16 / w700; "See all" 14 / w600 violet on the right.
6. **ActivityCard** with latest 6 records grouped by day (date bands).

Space target: at 360x800 the card shows 6 rows without scrolling when there is no info strip.

## 5. Sell and Buy

**App bar**: 56, back button 40x40 (icon 24, -8 left margin), title "Sell" or "Buy" 20 / w700.
**Search field**: height 48, margin top 12, surface fill, 1 dp border, radius 12, search icon 20, 10 gap, hint 15 sp grey.
**Items header** (when the cart has items): margin 16 top and 8 bottom, `micro` "ITEMS · {n}".
**Line list card**: surface, border, radius 12; lines separated by a hairline. Each **line item** has padding 12/16:
- Row 1, height 36: product name `title15` (flex, 1 line, ellipsis); tag "IN STOCK {n}" (`micro`, fill canvas, radius 6, padding 4x8); remove icon button 36x36 (icon 20, grey) with -8 right margin. The remove action keeps its existing Undo behaviour.
- Row 2, margin top 6, gap 12:
  - Stepper: 112 wide, 40 high, 1 dp border, radius 10; buttons 36 wide (violet icon 18); centre value 15 / w700. The plus button turns grey (#B6BBCB equivalent, use a disabled token) at the stock limit on Sell.
  - Price field (Buy: cost field): flex, 40 high, canvas fill, border, radius 10, padding 10; left a `micro` prefix "PKR" at 10 sp, right the value 15 / w600 (formatted as you type).
  - Line total: width 64, right-aligned, `numRow`.
- Buy only: below row 2, 6 gap, helper "Last cost PKR {x}" 12 sp grey (existing data; never shown if none).
- Inline errors (for example "Only 2 pieces in stock") appear under row 2 in the error color at 12 sp; no layout jump on lines without errors.
**More details (Sell) / Extras (Buy)** row: 48 high, margin 8 vertical and 20 horizontal, grey 14 sp text, chevron 20. Expanded fields: 12 gap, 8 top padding, last field clears the sticky bar.
**Sticky bar**: 80 high, surface, top hairline, 16 padding. Left: `micro` "TOTAL" and `numLarge` amount. Right: primary button 168x48 ("Review sale" / "Review purchase"). When disabled show the existing specific reason as a 12 sp line above the button area, without changing the bar height (the bar grows only when the reason is shown, by 20).
**Search results** (not in mockup, same system): rows 56 in an ActivityCard-style surface: name `title15` + tag "IN STOCK {n}" (or "OUT OF STOCK", greyed and not tappable), price `numRow` right. Existing behaviour unchanged.
**Empty state**: hint "Search or tap a recent item to start." in 14 sp grey; Recently used chips restyled: height 40, surface, 1 dp border, pill, 14 sp, horizontal scroll, shown only while the cart is empty.
**Confirm sheets** keep the Phase A fixes and use the same tokens (name left, amount right, "×").

## 6. Receipt screen and card

**Screen**: app bar 56 with back and "Receipt"; background canvas. Card margin 24. Bottom actions: margin 16 horizontal and 24 bottom: "Share receipt" filled 48 (radius 12, 16 / w600), 8 gap, "Share as text" text button 44 high (violet 15 / w600).

**ReceiptCard** (this exact widget is also captured for the shared image): surface white, radius 16, shadow (0, 2) blur 12 at ink 10%, padding 24 top, 20 horizontal, 16 bottom, centered column:
- Business name 22 / w700.
- Meta 12 grey, 4 below: "Receipt S010 · 11 Nov 2026, 8:56 PM" (date formatter from Phase A).
- Dashed divider (1.5 dp, divider color), 16 vertical margin.
- Item rows, left aligned, 12 gap, 12 between rows: name `title15`, "{qty} × PKR {unit}" 12 grey beneath, amount right `numRow`.
- Total band, margin top 16, padding 12/14, radius 10, info tint: `micro` "TOTAL" left, amount right at 24 / w700 with PKR at 12.
- "Paid in cash" pill, margin top 14: positive tint fill, positive text 12 / w600, padding 5x12, pill shape. A cancelled sale shows a "Cancelled" pill in the error tint instead, and Share stays disabled (existing behaviour).
- "Thank you" 15 / w600, margin top 14.
- Footer, margin top 18: BrandMark 14, 6 gap, "Receipt by Smart Khata" 11 sp grey, centered.

**Export image**: always light theme colors regardless of app theme; render the card at logical width 360 with 24 outer padding on a #F4F5FA background, pixel ratio 3, so the shared PNG looks like a card. Text share contains the same facts. ReceiptData stays unchanged: no cost, profit, freight, stock or cash balance, ever.

## 7. Dark theme

Derive from the existing dark palette: surfaces, ink, grey and the dark positive/caution roles. Hero uses `heroFill` dark. Splash is identical in both themes. The receipt card and export are always light. Check contrast 4.5:1 for all text in both themes.

## 8. Tests required

- Golden tests at 360x800, light and dark, and at 200% text scale: Splash, Home (with info strip and without), Sell with two lines (one at stock limit), Buy with one line and helper, Sell empty state, search results, Receipt (1 and 6 items, normal and cancelled).
- Widget tests for sizes: activity row 56, date band 28, buttons 48, sticky bar 80, stepper 112x40, eye tap target at least 48x48, no `RenderFlex` overflow at 320 dp and 200% text.
- Unit tests: money formatter (signs, no ".00", whole rupees), activity title/subtitle mapping, hidden-profit persistence.
- Existing 149 tests must keep passing. History golden must be regenerated only after you confirm in the report that the change is the intended new row and band style.

## 9. Milestones (commit after each; analyze + test green)

1. Tokens, text styles, BrandMark, AmountText, DateBand, ActivityTile, ActivityCard (+ goldens). `feat(ui): visual tokens and core components`
2. Home. `feat(home): branded header, hero card, dated activity`
3. Sell and Buy line items, search, sticky bar, extras. `feat(trade): compact line list and sticky bar`
4. Receipt card, screen and export. `feat(receipt): branded shareable card`
5. Splash and first-load integration. `feat(splash): brand splash on first load`
6. QA: contrast, 200% text, 320 dp, dark theme, History regression. `chore: build QA for v1 screens`

## 10. Acceptance checklist

1. Each screen matches the measurements above (tests assert the key ones).
2. No raw colors, font sizes or numbers outside tokens except those listed here.
3. Amounts never wrap and use one format; signed row amounts read "PKR +1,400".
4. Home shows 6 rows at 360x800 with no strip; eye toggles and persists.
5. Sell and Buy behaviour unchanged (below-cost, cash guard, stock limits, remove with Undo, idempotent save).
6. Receipt image and text contain no cost, profit, freight, stock or cash fields.
7. Splash shows only during real loading; no artificial delay.
8. Light and dark pass contrast; History and legacy screens still render correctly (goldens reviewed).
9. `flutter analyze` clean and all tests pass.

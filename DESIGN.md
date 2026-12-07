---
name: rbxcache
description: Roblox Cache Explorer, run like a match broadcast in pirxcy's purple.
colors:
  rail-purple: "#2A1250"
  rail-purple-hover: "#341960"
  rail-purple-active: "#3D1E70"
  rail-ink: "#CDBFE6"
  rail-dim: "#AA98CE"
  accent-violet: "#B79BFF"
  highlight-lilac: "#D9C9F7"
  on-air-lime: "#C6F432"
  live-red: "#FF3B47"
  warn-amber: "#F0B24C"
  danger-coral: "#FF636B"
  danger-coral-hover: "#FF8A90"
  ground: "#0E0B14"
  panel: "#17121F"
  surface: "#1F182A"
  field: "#211A2E"
  raised: "#261D35"
  raised-hover: "#34284A"
  border: "#342A46"
  text: "#F4F1FA"
  muted: "#B9B2C6"
  dim: "#968DA8"
  kind-image: "#56CCAA"
  kind-audio: "#F4AE5C"
  kind-mesh: "#68AAFF"
  kind-model: "#B28EFF"
  kind-video: "#F680BE"
  kind-font: "#6ED6E8"
typography:
  display:
    fontFamily: "Barlow Condensed, sans-serif"
    fontSize: "58px"
    fontWeight: 800
    letterSpacing: "0.01em"
  title:
    fontFamily: "Barlow Condensed, sans-serif"
    fontSize: "26px"
    fontWeight: 700
    letterSpacing: "0.02em"
  headline:
    fontFamily: "Barlow Condensed, sans-serif"
    fontSize: "20px"
    fontWeight: 700
    letterSpacing: "0.04em"
  nav:
    fontFamily: "Barlow Condensed, sans-serif"
    fontSize: "18px"
    fontWeight: 600
    letterSpacing: "0.05em"
  score:
    fontFamily: "Barlow Condensed, sans-serif"
    fontSize: "19px"
    fontWeight: 700
    letterSpacing: "0.03em"
    fontFeature: "tnum"
  button:
    fontFamily: "Barlow Condensed, sans-serif"
    fontSize: "16px"
    fontWeight: 700
    letterSpacing: "0.1em"
  label:
    fontFamily: "Barlow Condensed, sans-serif"
    fontSize: "13px"
    fontWeight: 600
    letterSpacing: "0.12em"
  lede:
    fontFamily: "Barlow, sans-serif"
    fontSize: "16px"
    fontWeight: 400
  body:
    fontFamily: "Barlow, sans-serif"
    fontSize: "15px"
    fontWeight: 400
  small:
    fontFamily: "Barlow, sans-serif"
    fontSize: "12.5px"
    fontWeight: 400
  mono:
    fontFamily: "monospace"
    fontSize: "13px"
    fontWeight: 400
  wordmark:
    fontFamily: "Manrope, sans-serif"
    fontSize: "38px"
    fontWeight: 800
    letterSpacing: "-1.3px"
rounded:
  none: "0px"
spacing:
  hair: "2px"
  xs: "4px"
  sm: "8px"
  card-gap: "10px"
  md: "14px"
  lg: "24px"
  page: "40px"
components:
  button-primary:
    backgroundColor: "{colors.text}"
    textColor: "{colors.ground}"
    typography: "{typography.button}"
    rounded: "{rounded.none}"
    height: "38px"
    padding: "0 18px"
  button-primary-hover:
    backgroundColor: "{colors.highlight-lilac}"
    textColor: "{colors.ground}"
  button-primary-active:
    backgroundColor: "{colors.accent-violet}"
    textColor: "{colors.ground}"
  button-outline:
    backgroundColor: "transparent"
    textColor: "{colors.text}"
    typography: "{typography.button}"
    rounded: "{rounded.none}"
    height: "38px"
  button-outline-hover:
    backgroundColor: "{colors.raised-hover}"
    textColor: "{colors.text}"
  button-outline-active:
    backgroundColor: "{colors.text}"
    textColor: "{colors.ground}"
  button-secondary:
    backgroundColor: "{colors.raised}"
    textColor: "{colors.text}"
    rounded: "{rounded.none}"
    height: "32px"
    padding: "0 14px"
  button-secondary-hover:
    backgroundColor: "{colors.raised-hover}"
    textColor: "{colors.text}"
  button-danger:
    backgroundColor: "{colors.raised}"
    textColor: "{colors.danger-coral}"
    rounded: "{rounded.none}"
    height: "32px"
    padding: "0 14px"
  button-danger-active:
    backgroundColor: "{colors.danger-coral}"
    textColor: "{colors.ground}"
  button-destroy:
    backgroundColor: "{colors.danger-coral}"
    textColor: "{colors.ground}"
    typography: "{typography.button}"
    rounded: "{rounded.none}"
    height: "38px"
    padding: "0 18px"
  button-destroy-hover:
    backgroundColor: "{colors.danger-coral-hover}"
    textColor: "{colors.ground}"
  button-destroy-active:
    backgroundColor: "{colors.text}"
    textColor: "{colors.ground}"
  card:
    backgroundColor: "{colors.panel}"
    rounded: "{rounded.none}"
    padding: "18px 24px"
  nav-row:
    backgroundColor: "{colors.rail-purple}"
    textColor: "{colors.rail-ink}"
    typography: "{typography.nav}"
    height: "40px"
    width: "232px"
  nav-row-hover:
    backgroundColor: "{colors.rail-purple-hover}"
    textColor: "{colors.text}"
  nav-row-active:
    backgroundColor: "{colors.rail-purple-active}"
    textColor: "{colors.text}"
  tag:
    backgroundColor: "{colors.rail-purple}"
    textColor: "{colors.highlight-lilac}"
    padding: "4px 7px"
  change-chip:
    backgroundColor: "{colors.ground}"
    textColor: "{colors.muted}"
    typography: "{typography.label}"
    padding: "4px 8px"
  pick-cell:
    backgroundColor: "{colors.rail-purple}"
    textColor: "{colors.text}"
    width: "72px"
  pick-cell-on-air:
    backgroundColor: "{colors.on-air-lime}"
    textColor: "{colors.ground}"
  scorebug-segment:
    backgroundColor: "{colors.panel}"
    textColor: "{colors.text}"
    height: "44px"
  switch:
    backgroundColor: "{colors.raised}"
    size: "40px 20px"
  switch-on:
    backgroundColor: "{colors.on-air-lime}"
  field:
    backgroundColor: "{colors.field}"
    textColor: "{colors.text}"
    height: "32px"
  toast:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.text}"
    padding: "12px 18px"
---

# Design System: rbxcache

## Overview

**Creative North Star: "The Broadcast Scorebug"**

rbxcache is drawn like a match broadcast's graphics package. What is live on the player's client sits in a scorebug across the top of every page; packs are lower-third rows with a numbered PICK cell; a pick that goes on air gets a lime band. The colour is flat broadcast colour: pirxcy's deep purple for the rail and tags, a near-black violet ground, solid panels one step up, and white condensed capitals for everything that names, labels, counts or acts.

Density is that of a working tool, not a landing page. Pages sit in a column up to 1040px wide, 40px from the rail; hierarchy comes from type scale and weight, not from boxes, colour or shadow. Every control state is its own mark: flat at rest, lighter with a white outline under the pointer, inverted while pressed, ringed when focused, faded when disabled.

Motion is a handful of short fades plus two broadcast moments, the scorebug flash and the ON AIR wipe. All of it drops out when Windows has animation effects off or the app's own animations are off.

**Key Characteristics:**
- Flat colour only: no gradients, glow or rounded corners anywhere in the window.
- Barlow Condensed capitals, letterspaced, for names, labels, numbers and buttons; Barlow for prose.
- Lime means on air, and nothing else is lime.
- One cut corner, used on the scorebug's last segment and the ON AIR band only.
- The lowercase "pirxcy" wordmark in Manrope ExtraBold, on the rail, the splash and the Info page.

## Colors

A purple-black broadcast palette: one brand purple for structure, white for ink and primary action, and four signal colours that each carry exactly one meaning.

### Primary
- **Rail Purple** (#2A1250): the navigation rail, the scorebug's YOUR CLIENT lead, game tags, an off-air PICK cell, the splash progress track. Its hover (#341960) and active (#3D1E70) steps mark rail rows; the active step is also the Browse table's focus highlight and the text selection.
- **Rail Ink** (#CDBFE6) and **Rail Dim** (#AA98CE): rail row names at rest, and the counts and words at the right of a row.
- **Highlight Lilac** (#D9C9F7): ink on purple (tags, the scorebug lead) and the primary button under the pointer.
- **Accent Violet** (#B79BFF): links, the sort arrow on the active column, the 2px focus ring on blocks and tiles, and the primary button while pressed.

### Secondary (signals)
- **On-Air Lime** (#C6F432): on air, applied, on. The ON AIR band, an applied pack's PICK cell, the applied sky's tile, a non-zero configs score, the lime square in tallies and toasts, a switch that is on, the scorebug's 600ms flash.
- **Live Red** (#FF3B47): the filled dot that says Roblox is running. Nothing else.
- **Warn Amber** (#F0B24C): caution ink. Locked sections, a sky that is still applying, egui's warning text.
- **Danger Coral** (#FF636B): errors and destructive actions. Danger buttons, the solid Destroy button, error toasts, missing or empty entries. Its lighter step (#FF8A90) is the Destroy button under the pointer.

### Tertiary (data encoding)
- **Kind hues**: image teal (#56CCAA), audio orange (#F4AE5C), mesh blue (#68AAFF), model violet (#B28EFF), video pink (#F680BE), font cyan (#6ED6E8); anything else falls back to Muted. They encode file type in the Browse tabs' squares and the type pills in the table, and only there.

### Neutral
- **Ground** (#0E0B14): the window and the dark ink on lime, white and violet fills.
- **Panel** (#17121F): cards, pack rows, scorebug segments, sky tiles at rest.
- **Surface** (#1F182A): floating layers (menus, dialogs, toasts).
- **Field** (#211A2E): text fields, slider rails and scroll tracks, a step above the ground so an empty field shows.
- **Raised** (#261D35) and **Raised Hover** (#34284A): controls at rest and under the pointer.
- **Border** (#342A46): hairlines, field edges, a list tab's hover bar.
- **Text** (#F4F1FA), **Muted** (#B9B2C6), **Dim** (#968DA8): ink, prose, and small labels (scorebug keys, column heads, counts).

### Named Rules
**The On-Air Rule.** Lime marks something that is on air, applied or switched on. A lime element that is not live is a lie on the scorebug.

**The One-Meaning Signal Rule.** Red is only for Roblox running, coral for errors and destructive actions, amber for caution. No signal colour stands in for another or decorates.

**The Contrast Floor Rule.** Every ink reads at 4.5:1 or better on every ground it sits on, and the unit test in theme.rs checks it. A new ink or ground joins that test.

## Typography

**Display Font:** Barlow Condensed SemiBold, Bold and ExtraBold, with tabular digits built in
**Body Font:** Barlow Regular and Medium
**Wordmark:** Manrope ExtraBold, for the "pirxcy" wordmark only
**Mono:** egui's monospace (13px), for IDs, hashes and raw text

**Character:** condensed capitals talk like broadcast graphics: names, scores, keys, all set in caps and spread out. Barlow is the same family's plain voice, so prose explains in the same accent.

### Hierarchy
- **Display** (Condensed 800, 58px, 0.01em, caps): the page title, with a tally of counts at its right.
- **Title** (Condensed 700, 26px, 0.02em, caps): a pack's name.
- **Headline** (Condensed 700, 20px, 0.04em, caps): a card's heading. Empty states go to 24px.
- **Nav** (Condensed 600, 18px, 0.05em, caps): rail rows.
- **Score** (Condensed 700, 19px, 0.03em, caps): scorebug values. Numbers in blocks and the PICK digits go up to Condensed 800 (22-30px).
- **Button** (Condensed 700, 16px, 0.1em, caps): primary and outline buttons. Secondary and danger buttons use Condensed 600 at 15px, 0.08em.
- **Label** (Condensed 600-700, 12-15px, 0.1-0.16em, caps): scorebug keys, column heads, tags, pills, the change chips, tally labels.
- **Lede** (Barlow 400, 16px): the line under a page title, in Muted.
- **Body** (Barlow 400, 15px): prose and table cells. Small text is 12.5px.

### Named Rules
**The Caps Voice Rule.** Anything that names, labels, counts or acts is Barlow Condensed in capitals with positive tracking (about 0.05em for names, 0.12em for small labels). Sentences are Barlow in sentence case.

**The Wordmark Rule.** Manrope ExtraBold sets the lowercase "pirxcy" wordmark and the app icon's letter, and no other text.

**The Tabular Figures Rule.** Counts and scores use the tabular digits frozen into the bundled Barlow files, so live numbers do not jitter.

## Layout

A fixed purple rail (232px wide) on the left; the page to its right. The rail holds the wordmark and version, then three groups of 40px rows with 2px between them: Packs, Skies, Configs; Browse cache, Live, IDs, Lab; and Account, Guide, Info pinned to the foot. Under 600px of height the group gaps shrink from 18px to 8px, and if the foot group no longer fits it follows the rest.

The scorebug runs across the top of every page, 44px tall. When the window is too narrow it drops its YOUR CLIENT lead, then scales to 0.8.

Pages are a single column, 40px from the rail and at most 1040px wide (320px minimum). The title block is followed by 24px, cards are separated by 10px, and the column ends with 64px of runout. The base item gap is 8px. Controls share a 32px row: fields (the search field pads 7px top and bottom, 10px at the sides), combos, menus, and Secondary and Danger blocks. Primary, Outline and Destroy blocks stand 38px. Pack rows put their actions beside the text from 560px of inner width and below it under that. Sky tiles flow into as many columns of at least 220px as fit, 8px apart. The Browse table uses 28px rows.

## Elevation & Depth

The page is flat: depth comes from tonal steps (ground, panel, raised, surface), not from shadows. Soft shadows appear only on layers that float above the page: menus, dialogs and toasts. A dialog also dims the window behind it.

### Shadow Vocabulary
- **Window** (`0 12px 32px rgba(0,0,0,0.59)`): egui windows.
- **Popup** (`0 6px 18px rgba(0,0,0,0.51)`): menus and combo boxes.
- **Modal** (`0 16px 48px rgba(0,0,0,0.59)`, backdrop `rgba(0,0,0,0.55)`): dialogs.
- **Toast** (`0 8px 24px rgba(0,0,0,0.55)`): the toast at the foot of the page.

### Named Rules
**The Flat Page Rule.** Nothing on the page casts a shadow or glows. Shadows belong to floating layers.

## Shapes

Every corner is square (0px): buttons, cards, tags, pills, fields, switches and their knobs, tiles, rail rows, menus and dialogs. Status marks follow the same logic: a lime square means on, a hollow ring means off, a filled red circle means live.

The one exception is a 45-degree cut corner: on the scorebug's last segment (22px across its 44px height) and on the right end of the ON AIR band (18px). The app icon (a lime "p" on a rounded near-black tile) keeps the pirxcy site's form. It is an OS asset, not window chrome.

### Named Rules
**The One Cut Rule.** The cut corner belongs to the scorebug and the ON AIR band. Other surfaces stay rectangular.

## Components

### Buttons
Flat blocks of condensed capitals. Every state has its own mark.
- **Shape:** square (0px). Primary, Outline and Destroy are 38px tall with 16px caps (700, 0.1em) and a 2px edge; Secondary and Danger are 32px tall, matching combos and menus, with 15px caps (600, 0.08em) and a 1px edge.
- **Primary:** a white block with dark ink, at least 120px wide. Lilac under the pointer, violet while pressed. One per row or page.
- **Outline:** a white 2px outline with white ink beside a primary action. Raised Hover fill under the pointer; inverts to white when pressed.
- **Secondary:** a Raised block with white ink, for any other action. Raised Hover plus a white outline under the pointer; inverts when pressed.
- **Danger:** a Raised block with coral ink. A coral outline under the pointer; solid coral with dark ink while pressed.
- **Destroy:** the confirm button of a dialog that deletes. Solid coral with dark ink, the lighter coral (#FF8A90) under the pointer, white with dark ink while pressed. Use it only there.
- **Focus / Disabled:** a 2px Accent Violet ring 3px outside the block. Disabled fades the fill and edge to 30% and the ink to 55%.

### Chips
- **List tabs (Browse):** 34px tall, an 8px square in the kind's hue, the name in 16px condensed caps and the count in Dim. Muted at rest; white under the pointer with a 2px Border bar; the open tab is white with a 3px white bar under it.
- **Change chips (pack rows):** Ground-filled blocks with 13px Muted caps, saying what a pack changes. They show information and do nothing when clicked.
- **Tags:** Rail Purple with Lilac 12px caps (a pack's game, "pirxcy's pick").
- **Pills:** caps in a kind's hue on a 16% tint of it: the type badge in the Browse table.

### Cards / Containers
- **Corner Style:** square (0px).
- **Background:** Panel, flat on the ground.
- **Shadow Strategy:** none (see The Flat Page Rule).
- **Border:** none.
- **Internal Padding:** 18px vertical, 24px horizontal; 10px between cards. They fade in with the page.
- **Loading:** skeleton cards are Raised bars with a faint white band sweeping across the whole block.

### Inputs / Fields
- **Style:** Field-coloured, square, 32px tall (the search field pads 7px by 10px to sit on that row), with a white 2px cursor.
- **Switch:** a 40x20 flat bar with a 12px square knob. Raised with a Dim knob when off; lime with a Ground knob when on. It slides over 150ms and is outlined white under hover or focus.

### Navigation
- **Rail:** Rail Purple. Rows are 40px with 18px condensed caps 14px in, and a count or word in 15px condensed at the right. At rest they use Rail Ink; under the pointer they get the hover step and white ink; the open page gets the active step and white ink. Focus is a 1px white line inside the row.
- **Menu bar:** egui's native menus on Surface, square, with the popup shadow.

### Scorebug (signature)
A strip of Panel segments 2px apart, led by a Rail Purple "YOUR CLIENT" cell: Roblox, Sky, Configs, Watching. Each segment has a Dim key, a mark (a hollow ring for off, a red dot for live, a lime square for on, or a score block that is lime with dark digits when non-zero), a white value and an optional tail ("Applied" in lime, "Applying" in amber). Segments that do something lighten to Raised Hover under the pointer. A value that changes flashes its segment with a lime wash that fades over 600ms. The last segment ends in the cut corner.

### Pack Row (signature lower third)
A Panel row with a 72px PICK cell at the left: Rail Purple with a Lilac "PICK" and a white two-digit number, or lime with dark ink while the pack is on air. Next come the name (Title), game tag, author, prose description and change chips, with actions at the right (Apply, or Switch off/on with Update). An applied pack has the lime ON AIR band above it ("ON AIR" plus "APPLIED TO YOUR CLIENT" in dark ink, cut at the right), which wipes in from the left over 300ms with an ease-out curve.

### Sky Tiles
Flat Panel blocks in a grid, with the name in condensed caps and an optional tag at the right. Under the pointer: Raised Hover with a white outline. Pressed: white with dark ink. The sky on air is a lime tile with an ON AIR tag in lime on Ground. Focus is the 2px violet ring.

### Toast and Dialogs
- **Toast:** Surface with a 10px square mark (lime for success, coral for an error) and white body text, centred under the page. It rises 12px and fades in over 180ms, holds for 4s, and fades out over 250ms.
- **Dialog:** Surface, 24px padding, 400px wide, over a dimmed window. It fades and rises 8px over 150ms.
- **Splash:** the whole window in Ground, the wordmark scaled to the window (52-120px), a condensed caps caption, a Muted detail line and a 320x4 progress bar (a white fill on Rail Purple). It fades in over 150ms and out over 200ms.

## Do's and Don'ts

### Do:
- **Do** keep every surface flat and square: solid fills, 0px corners, no gradients.
- **Do** give each control state its own mark: flat at rest, lighter with a white outline under the pointer, inverted while pressed, a 2px violet ring when focused, faded to 30% when disabled.
- **Do** set names, labels, counts and actions in Barlow Condensed capitals with positive tracking, and prose in Barlow.
- **Do** keep motion short (150-300ms, ease-out), and drop every fade, flash and wipe when reduced motion or the app's animation setting is off.
- **Do** add any new ink or ground to the contrast test in theme.rs (4.5:1 minimum).
- **Do** use the kind hues only to say what type a file is.

### Don't:
- **Don't** use lime for anything that is not on air, applied or on.
- **Don't** use red (#FF3B47) for errors; errors and destructive actions use coral, and red means Roblox is running.
- **Don't** round corners, add gradients, or make anything on the page glow or cast a shadow.
- **Don't** use the cut corner outside the scorebug and the ON AIR band.
- **Don't** set any text but the "pirxcy" wordmark in Manrope.

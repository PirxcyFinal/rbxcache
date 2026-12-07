---
version: 1
slug: "src-gui-rs"
primary_target: "src/gui.rs"
related_targets: ["src/theme.rs","src/anim.rs","src/motion.rs"]
---

## Scope

The whole rbxcache desktop window (egui), every page; mode Operate. Audience: Rivals players applying packs and skies, with power users browsing the cache. Constraints: native egui widgets and window decorations, the pirxcy wordmark (Manrope ExtraBold) and purple kept, every function and page kept.

## Direction contract

THESIS: rbxcache runs like a match broadcast: what is live on your client always sits in a scorebug, and every pack or sky is a pick that goes on air. It refuses the category default of a dark grey settings app with a glowing accent, and the old purple gradient with wave dividers.

OWN-WORLD: flat broadcast colour, no gradients, glow or rounded corners. Rail #2A1250, ground #0E0B14, panels #17121F, text #F4F1FA, muted #B9B2C6 and #8F86A0, signal lime #C6F432 only for on air / applied, red #FF3B47 only for Roblox running. Barlow Condensed caps (600-800, letterspaced) for names, labels, numbers and buttons; Barlow for prose. One cut corner, on the scorebug and the ON AIR band only.

STORY: a player opens the app, sees at once what is on their client, picks a pack or sky, sees what it changes, applies it, and watches it go on air.

FIRST VIEWPORT: purple rail at left (wordmark, rbxcache version, Packs, Skies, Configs, then Browse cache with its count, Live, IDs, Lab; Account, Guide, Info at the foot). Content: the scorebug strip top left (YOUR CLIENT, ROBLOX, SKY, CONFIGS, WATCHING), then a 58px condensed page title with a tally on the right, the lede, and the packs as lower-third rows: a numbered PICK cell, name, RIVALS tag, prose, chips of what it changes, and Apply at the right; the applied pack carries the lime ON AIR band and Switch off.

FORM: Broadcast Scorebug, candidate 3 of 7 on the grounded list; seed:d32ca5d7490a4bb2. Raises: flat colour only (from Guide Map); every control state a distinct mark (from Centre-Rail Edition); hierarchy by type scale and weight (from Type Specimen). Signature interaction: the scorebug updates live with Roblox, sky, configs and watching state, and a pick going on air wipes its lime band in.

FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance

## Chosen sketch

.impeccable/mocks/decision/assigned.html

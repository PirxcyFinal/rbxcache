# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

<!-- Not a web page: a native desktop window drawn with Rust's egui (immediate mode). "web" is the closest of the schema's values; there are no native OS widgets to follow. -->

## Users

Rivals players from pirxcy's community. They open rbxcache to change how Roblox looks and sounds on their own machine: they apply a pack (sounds, music, fonts, rank icons, skyboxes), switch configs on and off, and put an animated sky in. Most of them rarely browse the raw cache. A smaller group of power users browses, previews, exports and replaces cache entries by hand and looks asset IDs up.

## Product Purpose

A viewer and editor for the asset cache the Roblox client keeps on disk. It swaps assets by editing files Roblox has already saved, so a pack or config applies without touching the client or its traffic. Switching a config off puts back what it replaced. Success is a player getting the pack or sky they want into the game quickly and safely, and getting back to the game.

## Positioning

The safest way to do what Fleasion does: no proxy, no certificate, no traffic interception, no cookie read on its own. It only edits files on disk, so nothing runs inside Roblox, nothing costs frames and nothing adds lag. It reads Fleasion's config format.

## Operating Context

- Used alongside Roblox: often opened before a session, left in the tray while playing (it follows the cache live and re-applies configs to new downloads), and reopened between matches.
- Applying a sky closes Roblox; the player restarts it and joins a game.
- Packs come from a known list in the app (currently all for Rivals) or from config files the player has.
- Windows first; macOS and Linux builds exist. Skies are Windows only.

## Capabilities and Constraints

- Areas: Browse (the cache table with tabs per asset kind and a preview pane), Live, Configs, Packs, IDs (asset lookup), Account (optional cookie sign-in, needed for sounds and ID fetching), Lab, Skies, Guide, Info.
- Skies: a list of animated skies split into best looking and work in progress, a GIF sky, Turn off, and Rivals skybox removal. Applying rewrites shader packs in every Roblox client and closes Roblox.
- The window is egui: everything is drawn by the app each frame; motion costs repaints, so it must earn them.
- Command line mirrors most actions.

## Brand Commitments

- The lowercase "pirxcy" wordmark (splash, sidebar, Info page) stays.
- Purple stays the brand colour.
- The product name is rbxcache; the window title is "Roblox Cache Explorer".
- Voice: plain, direct British English; says exactly what happens and what is risky, never hype.

## Evidence on Hand

- Real packs in the in-app list (DETERMINATION, Mirc's 5k Pack, Minecraft Classic variants), all tagged RIVALS.
- Rendered sky previews: `docs/skies.jpg`.
- No testimonials, user counts or benchmarks exist; do not invent them.

## Product Principles

1. The player's goal is in the game, not in the app: the shortest path from opening to "applied" wins.
2. Say what will happen before it happens (what a pack changes, that a sky closes Roblox), and make every change reversible.
3. Packs and skies are the front door; the cache browser is the power tool behind them.
4. Safety is the product's claim; warnings are precise and calm, never alarming for show.

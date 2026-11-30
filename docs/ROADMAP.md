# CHUD roadmap (written 2026-11-29)

State at this point: CHUD works with Path Guidance switched off, which is the default. Path Guidance (walking routes), its minimap path and the tuning window are experiments, found in the Experiments panel (button at the bottom of the right-click marker menu).

## Goal 1: our own walking data (replaces the SPF maps, last step)

Why: the SPF maps have 8 yd cells and heights in 2 yd steps (error about 1 yd), the engine applies no slope limit for this map format, and routes in Duskwood and Stormwind still pointed up steep ground or into buildings. We could not tell a data fault from a routing fault because we did not produce the data.

Plan, in this order; SPF stays selectable until the new layer beats it on the same test captures:
1. Dump terrain heights from the player's own WoW Forever install (OpenMap's MIT reader, `tools/casc/casc.py` and `tools/map-caves/wmo.py`, already reads ADT heights and WMO models), for tiles around logged gathering spots first (Duskwood, Elwynn), then wider. Source data is Blizzard's: bake locally, keep the output out of public repos, ship only the generator.
2. Rasterise to a 4 yd grid (native ADT resolution is about 4.2 yd, 2.9 yd effective). Compute slope per cell. Rough size: about 15 to 25 MB per two continents delta-coded; a 2-bit walkable class per cell is about 5 MB.
3. Add building footprints and doors from the WMO models (the step that keeps routes out of buildings). Unverified: whether this client's collision data can be read the way emulator extractors expect; test on a few tiles before committing.
4. Add a data layer the engine can switch to; add a slope limit in `Search.lua relax()`.
5. Compare against the test captures (Duskwood Tin Vein / Cold Iron at map 37.9, 69.1; Stormwind to Goldshire). Make it the default only when it wins. Remove the SPF data last, if at all. The engine code stays GPL-derived from SPF regardless (see NOTICE.md).

Validation set: record real walked tracks and gather spots; trace every failure to a data cause or a routing cause.

## Goal 2: Next Node knows about height

- Price every ground layer at a node's cell and take the cheapest reachable one (`Nav.FindManySync`, tested offline: the base layer was cheapest in the sample). Needs one change in `Route.lua`.
- Candidate pricing (`Nav.FindMany`) currently takes no goal height; gathering nodes are planned without one.

## Goal 3: flight paths in our own routing

- Plan turn-ins as walk to flight master, fly, walk on. No replans during a flight (done: `UnitOnTaxi`).
- Needs: flight master positions, connections and which ones the player has unlocked, and a cost rule for fly versus walk. Open: what the client exposes outside the flight map, and what SPF's flight data (credited to InFlight, MIT) contains.

## Goal 4: housekeeping before a release

- NOTICE.md: provenance gaps (Heights, IdleSpawns, RareData/GPL permission, Polestar). README mention of Path Guidance as experimental.
- Decide whether "no data compression" applies to the zlib-packed SPF maps.
- Remove or rewire the Icon Update Rate slider; clean stale comments; delete device `.pre-*` backups and `_to_delete/` (needs delete permission).
- Verify in game after `/reload`: the Experiments panel, Party Class Colors, game icon colors, player arrow over the minimap trail after a full restart.

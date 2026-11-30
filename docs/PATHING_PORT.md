# Path guidance: what was ported and what changed

CHUD's walking-route code is derived from ShortestPathForever (SPF) by cjber, version 1.50.4, which is GPL-3.0-or-later.
This file lists what was taken, what was changed, and what has and has not been tested, so the port can be checked.

## What came over

| CHUD file | From SPF | Purpose |
|---|---|---|
| `Nav/Ceiling.lua` | `Routing/PathCeiling.lua` | Decodes ceiling heights stored with the maps |
| `Nav/Grid.lua` | `Routing/PathGrid.lua` | Decodes the baked terrain, memory ceilings, string pulling |
| `Nav/Search.lua` | `Routing/Path.lua` | The walking search over the terrain |
| `Nav/Jobs.lua` | `Routing/PathJobs.lua` | Runs searches a few milliseconds per frame |
| `Nav/Maps/*.lua`, `Nav/Maps.xml` | `Nav/*.lua`, `Nav/Nav.xml` | Baked walking maps: map 0 (Eastern Kingdoms), map 1 (Kalimdor), map 2991 |

`Nav/Route.lua` is new CHUD code.

## What changed in the ported files

1. The ForeverCore wrapper (`ForeverCoreHostChunk`) is removed from every file. The code runs as an ordinary addon file and
   needs no other addon.
2. Everything lives under CHUD's own `ns` table (`ns.Nav`, `ns.NavGrid`, `ns.NavSearch`, `ns.NavCeilingAt`,
   `ns.NavDecodeCeilings`, `ns.NavData`). The global `ShortestPathForeverPathData` is gone, so the walking maps are no longer
   readable by other addons and cannot collide with SPF if both are installed.
3. The `ns.broken` guards and the `ns.core.RecordError` call (now the game's error handler) are removed. The Band hook in
   `Search.lua` is kept and reads `ns.NavBand`.
4. `Walks`, `WalkZones`, `ZoneCells`, `Zones` and `Heights` are not shipped yet; they feed SPF's journey planner and its
   zone/town avoidance, neither of which is ported. `RoadCells` and `RoadEdges` are shipped: SPF's "Follow roads" is on by
   default and changes routes (Stormwind to Goldshire 774 -> 830 weighted yards, 44 -> 71 route points), so a port without
   it does not behave like SPF. `Nav/Hazards.lua` builds the profile the search takes: roads on, an off-road yard weighted
   1.5 (SPF's default 50% detour; `ns.db.roadDetour` / `ns.db.followRoads` override it). Zone and town hooks answer "nothing
   to avoid" until that part is ported.
5. `Floor.lua` and `Band.lua` are ported (`Nav/Floor.lua`, `Nav/Band.lua`, data `Nav/IdleSpawns.lua`, `Nav/SpellTargets.lua`).
   Floor follows which surface you are standing on as you move; Band bounds your height from range checks to nearby NPCs.
   A route starts on your floor (`from.z`) or in your band instead of from every surface at your spot. SPF samples on its
   travel clock and hooks lifts (`NearestDockSpot`, `IsObservingRide`); CHUD samples from the guidance tick
   (`R.AimTarget`) and has no lift hook yet, so those calls are skipped.
6. Guidance takes these rules from SPF's Arrow.lua and Journey.lua (`Nav/Route.lua`): a route is stale only when you are more
   than 30 yards from every stretch of it (SPF's `offPathTolerance` is 15; CHUD follows the route more loosely, so it replans less often and its replans are less likely to start from a wrong guess), in two dimensions only: SPF's floor test (`OnWalk`) treated a stretch that climbs as another floor and made a walker on the route look off it, which caused replans every few seconds near the goal; a
   plan with no known floor starts at the height of the route being walked when you are within 25 yards of it (CHUD
   addition). SPF's `SightAim` (aim up to four bends ahead when the line of sight is clear) is not used: its choice changes
   from frame to frame with your position and the compass swung between the next bends. `/chud debug` lists the last six
   plans: why each was made, where it started and on which floor, its length against the straight line, how far it ends from
   the goal, and a LONG DETOUR flag with the length of the same trip searched without a start floor.

The search itself, the terrain decoding and the data are otherwise unchanged. No attempt was made to rewrite the search; its
output is checked against the original instead (see Testing).

## New in CHUD (`Nav/Route.lua` and `Markers.lua`)

1. **Route follower.** One walking route per followed goal (Next Node, tracked quest, map waypoint), planned once in the
   background and then walked. It is planned again only when the goal changes, or when you are more than 30 yards from
   every stretch of the route (at most every 4 seconds), and not for 12 seconds after a failed plan. Walking back along
   the route rejoins the nearest earlier stretch. An earlier version replanned every 30 yards; that flipped routes.
2. **Aim.** The compass aims at the point 5 yards ahead along the route (`R.Ahead`), so the bearing changes continuously
   along a bend instead of jumping from vertex to vertex. A vertex counts as passed inside 10 yards (SPF uses 25), or once
   you have passed the end of its stretch. The route is followed to the goal; the straight line is used only while no route
   exists. After a search the route is simplified (`tidy`): bends within 3.5 yards of a straight line on one floor are
   merged, because a road-weighted route zigzags a few yards at a time (71 points became 22 on a Stormwind test route).
   The shown bearing and walking distance approach the aim with an exponential average (0.3 s time constant, shorter
   inside 40 yards of the goal), at the icon update rate: the pointer and the primary marker are updated at that rate at any
   distance (`FastTick` in `Markers.lua`; before, only icons within 150 yards were, so beyond that the bearing moved four
   times a second). Its state is kept in `Route.lua` under the goal's key, not on the marker table, because `Markers.lua` builds new marker tables at every rebuild and a bearing kept on one restarted from the straight line each time (a jump of up to 55 degrees every few seconds in simulation). The average also covers the straight-line fallback, so the bearing never jumps when its source changes.
3. **Walking distance.** Markers that follow a route show the walking yards left (tooltips show both the walking and the
   straight-line distance). The Next Node is still reached by straight-line distance, as before.
4. **Next Node by walking distance.** The nearest 12 eligible nodes by straight line are priced by one batch search and the
   shortest walk wins. A node priced as unreachable on foot is skipped. Until a batch arrives, a node's cost is its straight
   distance times 1.25. The "keep the current node" rule (15% plus 10 yards) now compares walking yards.
5. **Axis check.** The search works in the game's world frame (x north, y west). CHUD compares the first long routes against
   the map's own east and north and picks the matching axis order, so a wrong assumption about the frame cannot send the
   compass the wrong way. `/chud debug` reports whether the frame is confirmed.
6. **Settings.** Path Guidance (`mk_nav`, on by default) in the marker menu turns all of the above off. Path On Minimap
   (`mk_navMap`, off by default) draws the followed routes on the minimap for checking them (`Nav/Minimap.lua`).

## Not done

- Routes across continents or by boat, zeppelin, tram, flight path or portal. The cross-zone planner is a separate, later step.
  A goal on another continent keeps its straight-line pointer.
- Hazard avoidance (SPF's avoid-high-level-zones option and hostile towns).
- Screen-space marker using the camera.
- The SPF arrow display.

## Testing

Run offline with the real map data, under Lua through `lupa` (not in the game):

- Ten routes (Eastern Kingdoms and Kalimdor, 600 to 7,200 yards) give the same point count, cost and number of expansions in the
  ported code as in the original SPF files (`~/pathrig/base.py`, `rig2.py`).
- `Route.lua` plans a route in about 30 frames, advances the aim and falls the remaining distance along it, prices several
  candidates in one batch, and calibrates the axis frame (`t_route.py`, `t_aim.py`).

Not tested: any of it in the game. Memory use and frame time with 30 MB of map text loaded, the first plan after login, and
the real feel of the compass aim all need testing there.

## Tuning menu and world-map overlay (hidden)

- `/chud navtune` opens a movable window with every follower constant (smoothing on/off and time, near-node strengthening and its range, aim-ahead, vertex reach, replan distance and spacing, simplify on/off and tolerance, curve amount / point spacing / stray limit, update rate, update-every-frame, road preference). Values live in `ns.db.nv_*` and apply at once through `NavRoute.Apply()`; "Reset all" restores `NavRoute.DEFAULTS`.
- Smoothing time constant is `SMOOTH * (1 + (NEAR_MULT-1) * clamp(1 - d/NEAR_RANGE, 0, 1))`, d being the yards to the next vertex. This replaces the earlier rule that shortened the time constant near the goal.
- Curve step: Catmull-Rom points are added between the simplified vertices, blended by the curve amount and clamped to the stray limit from the straight stretch (deviation from SPF, which draws straight stretches).
- Path On Minimap now also draws on the world map (red discs with dark rims, next vertex green with white rim, end gold).

## Goal floor (Nav/Heights.lua)

- Quest data carries no height, so a route to a goal that sits over or under another walkable surface ended on the cheapest surface there. In Stormwind that was the ground under the street: the compass led through the city's walls. ShortestPathForever's `Data/Heights.lua` (`ns.SpawnHeights`) records the floor of every quest, NPC and object spawn that has another floor near it; `ns.SpawnHeight` in its `Journey/JourneyInput.lua` looks one up. Both are ported (`Nav/Heights.lua`, `NavRoute.SpawnHeight`), and each plan gives the engine the goal's height (`z`), so the route ends on the spawn's own floor.
- Deviation: SPF takes a spawn within 8 yards of a Questie icon. CHUD uses 12 by default (slider "Goal floor reach" in `/chud navtune`, 0 = off). The reproduction that motivated it: goal (-8807, 812) had its nearest listed spawn 10.4 yd away, on the street floor (z 100); the goal cell has a street layer (about 100) and a layer under it (60). With no height the plan took the 60 layer (122 yd, through the foundations); with the street height it is 835 yd round by the stairs.
- The plan log now shows the goal height, the engine's line (vertices, heights, grid check) for checking a route against the walking data offline.

## Goal floor only for quest and NPC goals; no route inside reach

- ShortestPathForever sets a goal height (`ns.SpawnHeight`) only on Questie icons and API stops. CHUD followed that for quest goals but also applied it to gathering nodes, so a chest 1.4 yd from a spawn recorded at the foot of a cliff got that low floor and the route (332 yd for 45 yd) went round the hill, though the hilltop is walkable. Gathering nodes and other recorded spots now get no goal height, so the search ends on whichever floor is cheapest to reach from where you stand. Reproduced offline on the Duskwood case: 272 yd with the forced floor, 48 to 136 yd without, from the start points tried.
- Inside 12 yd of the goal (the same reach radius `VISIT_R` in `Markers.lua`) the route is dropped and the compass points straight at the goal, and the distance label shows the straight line. SPF stops showing the arrow and shows an arrival pin once you are inside a stop's area; this is the CHUD counterpart.

## Straighten route (CHUD addition, `shortcut` in `Nav/Route.lua`)

The engine pulls its line taut only where a straight segment is no slower by its own pace model, so a route over open ground came out as 8-yard steps along the grid and a diagonal (Duskwood: 180 yd for 169 straight, same without road preference, so not the roads). After the search, a straight stretch between two route points replaces the points between them when it stands on walkable ground the whole way (checked every 2 yd on the walking map, ground within 5 yd of the line's height, cells not decoded yet refuse) and the walk it replaces is at most 1.25x the straight line, so a detour round a building or cliff is never cut. At most 14 points are skipped per stretch. Setting `nv_shortcut` (default on, `/chud navtune` "Straighten route"). Offline on the baked maps: 180 → 170 yd, 83 → 73 yd (hilltop chest), 5 points instead of 19. The plan line in `/chud debug markers` shows "after shortcut N".

`sightSkip` (same file) applies the same test from the player's position every 0.3 s while a route is followed: the farthest later vertex that can be reached in a straight line over walkable ground replaces the vertices before it. Vertices are only removed, never added. Inside 6 yd of the goal the route is no longer used for the aim. The shown distance moves from the straight line (at 6 yd) to the full route length (at 24 yd) as a function of distance to the goal, so it is continuous where the route stops being used; before, it stepped from the route's yards to the straight yards (20 to 12 in a user report).

Shortcuts (both `shortcut` and `sightSkip`) are refused on steep ground: a straight stretch may climb or fall at most 0.3 yd per yd (about 17 degrees) and the ground must stay within 3 yd of the line's height. Steeper ground keeps the engine's own line, which respects the slope limits the map was baked with. The check samples cells for walkable ground but does not check the climb between cells, which is why the slope cap is needed (a mountain route went straight up a face the engine had zigzagged round).

## Shortcut safeguards and the flight recorder (added 2026-11-29)

- **Missing heights.** Start and goal points often have no height. `withZ` lends them the nearest known height on the route so the slope cap (0.3) and the 3 yd height tolerance in `lineClear` always run. Before this, a shortcut between two height-less points skipped both checks and could cut across a gully or ridge.
- **Hug the engine line.** `SHORT_DEV` = 4.5 yd: every sample of a shortcut must lie within 4.5 yd of the engine's own line (`nearPoly`). The engine line goes round walls and buildings that the 8 yd grid cannot show (a thin wall between two walkable cells passes a 2 yd sampling check), so shortcuts only trim its zigzags. This applies to both the plan-time `shortcut` and the live `sightSkip`.
- **Plan log.** Each plan line also reports the steepest slope on the engine line and where it is.
- **Flight recorder.** `R.trail` keeps the last 10 s of pointer samples (4 per second per followed target): position, straight and shown distance, shown/aimed/straight bearing, aim point, vertex index, plan count. `/chud debug trail` prints it and flags `DISTANCE JUMP`, `BEARING JUMP`, `NEW PLAN`.
- **One command.** `/chud debug` now runs trail, facing, probe, markers, gm, soft and the path self-test (`/chud navtest` without its fake marker) and opens the log window when the self-test has reported. `/chud navtest` alone still works and places the fake Goldshire marker.

Known weak spots: the Next Node candidate costs (`Nav.FindMany`) take no goal height; gathering nodes are planned without a goal height (a nearby quest spawn height forced a wrong floor); the baked map allows some links steeper than 1.0 (about 2% of neighbour pairs near Duskwood (-10960,-190)).

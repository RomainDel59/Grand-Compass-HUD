-- CHUD navigation: route follower. Sits between the walking engine (Nav/Search.lua, Nav/Jobs.lua) and the compass markers.
-- It asks the engine for walking routes in the background and answers three questions for Markers.lua:
--   1. Aim: which direction should the compass point so that following it actually walks the shortest path?
--   2. Remaining: how many yards of walking are left to a goal, going around cliffs, water and buildings?
--   3. Costs: which of several candidate nodes is nearest by walking, not by straight line?
-- Everything here works in world coordinates (the walking engine's frame: x north, y west, per continent).

local _, ns = ...
local Nav = ns.Nav
local R = {}
ns.NavRoute = R

local sqrt, huge, min, max, sin, cos, deg, pi, exp, floor = math.sqrt, math.huge, math.min, math.max, math.sin, math.cos, math.deg, math.pi, math.exp, math.floor
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
local abs = math.abs
local GetTime = GetTime

-- Tunables (yards and seconds).
local REACH = 8        -- a route vertex counts as reached inside this many yards (SPF uses 25; closer keeps the compass on a corner longer), or once the player has passed its end
local REJOIN_Z = 25     -- yards from the old route within which a replan inherits the route's floor height
local TIDY_DEV, TIDY_DZ, TIDY_AHEAD = 3.5, 5, 14  -- yards a simplified route may stray from the searched one, the height spread of one floor, and how many points ahead one jump may reach
local ARRIVE = 6       -- yards: closer than this to the goal (straight line) the compass points straight at it and the route is dropped
local BLEND = 18       -- yards beyond ARRIVE over which the shown distance moves from the straight line (at ARRIVE) to the full route length (at ARRIVE + BLEND)
local AHEAD = 18          -- yards ahead along the route the compass aims (see R.Ahead): short, so the bearing does not turn into a bend early
local REJOIN_GAIN = 3  -- an earlier stretch must be this many yards nearer than the current one before the follower steps back to it
local OFF_ROUTE = 10    -- farther than this from every stretch of the route and it is stale: plan again from where the player is (SPF uses 15; a looser route is followed less tightly and replanned less often)
local LOST = 150        -- farther than this from the route and there is nothing to follow: the marker points straight at the goal
local MIN_GAP = 2       -- seconds between two plans for the same goal
local RETRY_FAIL = 12   -- seconds before asking again after the engine found no route
local COST_MOVE = 25    -- candidate costs are refreshed after the player moves this far
local COST_AGE = 3      -- ... or after this many seconds
local LOST_HOLD = 2      -- seconds a target keeps easing toward the straight line after its route is gone
local SMOOTH = 0.6       -- seconds: time constant of the exponential average on the compass bearing and route distance
local SMOOTH_ON = true   -- false: the compass shows the raw aim every update
local NEAR_MULT = 2    -- the time constant grows to SMOOTH * this as the next vertex gets close (0 .. 1 over NEAR_RANGE yards)
local NEAR_RANGE = 79    -- yards from the next vertex at which the strengthening starts
local SPAWN_REACH = 12  -- yards from a goal within which a listed spawn's floor is taken as the goal's (SPF uses 8 for Questie icons; 12 here, see docs/PATHING_PORT.md)
local TIDY_ON = true     -- simplify the searched route (see tidy)
local SHORT_ON = true    -- straighten it first (see shortcut)
local CURVE, CURVE_STEP, CURVE_MAX = 0.3, 16, 3   -- route smoothing: share of a Catmull-Rom curve blended in (0..1), yards between added points, most a point may leave the straight line

-- Reads the tuning settings (ns.db.nv_*, set by /chud navtune) into the constants above. Called on first use and after any change.
R.DEFAULTS = {
  nv_smoothOn = true, nv_smooth = 0.6, nv_nearMult = 2, nv_nearRange = 79, nv_ahead = 18, nv_reach = 8, nv_offRoute = 10, nv_minGap = 2,
  nv_tidyOn = true, nv_tidyDev = 3.5, nv_curve = 0.3, nv_curveStep = 16, nv_curveMax = 3, nv_spawnReach = 12,
  nv_shortcut = true,   -- straighten the engine's line wherever a straight stretch stands on walkable ground (see shortcut)
  nv_mapStyle = 1,   -- how the minimap and world map draw the route (Nav/Minimap.lua): 1 gold dashes, 2 copper beads, 3 red discs
}
local applied = false
function R.Apply()
  applied = true
  local db, D = ns.db or {}, R.DEFAULTS
  local function v(k) if db[k] == nil then return D[k] end return db[k] end
  SMOOTH_ON, SMOOTH, NEAR_MULT, NEAR_RANGE = v("nv_smoothOn") ~= false, v("nv_smooth"), v("nv_nearMult"), max(1, v("nv_nearRange"))
  AHEAD, REACH, OFF_ROUTE, MIN_GAP = v("nv_ahead"), v("nv_reach"), v("nv_offRoute"), v("nv_minGap")
  SHORT_ON = v("nv_shortcut") ~= false
  TIDY_ON, TIDY_DEV = v("nv_tidyOn") == true, v("nv_tidyDev")
  CURVE, CURVE_STEP, CURVE_MAX = v("nv_curve"), max(1, v("nv_curveStep")), v("nv_curveMax")
  SPAWN_REACH = v("nv_spawnReach")
end

-- Coordinates ---------------------------------------------------------------------------------------------------

-- The world point (continent id, x, y) of a position on a map, or nil when the client cannot place it.
-- uiMap: map id; mx, my: 0-1 map fractions.
function R.World(uiMap, mx, my)
  if not (uiMap and mx and my and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
  local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, uiMap, CreateVector2D(mx, my))
  if not (ok and cont and pos) then return nil end
  local ok2, x, y = pcall(pos.GetXY, pos)
  if not (ok2 and x and y) then return nil end
  if issecretvalue and (issecretvalue(x) or issecretvalue(y) or issecretvalue(cont)) then return nil end
  return cont, x, y
end

-- The height of the quest, NPC or object spawn nearest (x, y) on a continent, within radius yards, when it stands over or under
-- another walkable surface (Nav/Heights.lua, from ShortestPathForever's Data/Heights.lua; port of ns.SpawnHeight in its
-- Journey/JourneyInput.lua). Quest data has no heights, so a route to such a spot ended on the cheapest surface there: in a
-- city, the ground under the street rather than the street. With this height the walk ends on the spawn's own floor. A spawn
-- with one surface around it is not listed and needs none. Returns nil when there is no such spawn.
function R.SpawnHeight(map, x, y, radius)
  local heights = ns.SpawnHeights and ns.SpawnHeights[map]
  local Grid = ns.NavGrid
  local st = heights and Grid and Grid.State(map)
  if not st then return nil end
  -- A list is one Nav cluster's; the box's corners name every cluster it reaches.
  local best, gap, seen = nil, radius * radius, {}
  for _, dx in ipairs({ -radius, radius }) do
    for _, dy in ipairs({ -radius, radius }) do
      local k = Grid.locate(st, x + dx, y + dy)
      if k and not seen[k] then
        seen[k] = true
        for sx, sy, sz in (heights[k + 1] or ""):gmatch("(%S+) (%S+) (%S+)") do
          local d = (tonumber(sx) - x) ^ 2 + (tonumber(sy) - y) ^ 2
          if d <= gap then best, gap = tonumber(sz), d end
        end
      end
    end
  end
  return best
end

-- True when the engine has walking data for this continent.
function R.HasData(cont)
  return cont ~= nil and Nav and Nav.HasData and Nav.HasData(cont) and true or false
end

-- Frame ----------------------------------------------------------------------------------------------------------

-- How a world offset (dx, dy) becomes the compass's east and north. The engine's frame is x north, y west, so the first entry is
-- expected to be right; the others exist because the game's two position APIs have disagreed about axis order before, and a
-- wrong pick would send the compass the wrong way. R.Calibrate compares against the map's own east and north and keeps the best.
-- Each entry: east = sE * (dE == 1 and dx or dy), north = sN * (dN == 1 and dx or dy).
local FRAMES = {
  { 2, -1, 1, 1 }, { 2, 1, 1, 1 }, { 2, -1, 1, -1 }, { 2, 1, 1, -1 },
  { 1, 1, 2, 1 }, { 1, -1, 2, 1 }, { 1, 1, 2, -1 }, { 1, -1, 2, -1 },
}
local frame, votes = 1, 0
local calibrated = false

-- Converts a world offset into east and north under the current frame.
function R.Vec(dx, dy)
  local f = FRAMES[frame]
  return f[2] * (f[1] == 1 and dx or dy), f[4] * (f[3] == 1 and dx or dy)
end

-- Compares a world offset with the same offset measured on the map (east, north in yards) and settles the frame once two
-- far-apart samples agree. Only offsets longer than 150 yards count: shorter ones are too noisy to tell axes apart.
function R.Calibrate(dx, dy, east, north)
  if calibrated then return end
  local len = sqrt(east * east + north * north)
  if len < 150 then return end
  local best, bestCos = nil, 0.97
  for i = 1, #FRAMES do
    local f = FRAMES[i]
    local e = f[2] * (f[1] == 1 and dx or dy)
    local n = f[4] * (f[3] == 1 and dx or dy)
    local c = (e * east + n * north) / (sqrt(e * e + n * n) * len)
    if c > bestCos then best, bestCos = i, c end
  end
  if not best then return end
  if best == frame and votes >= 1 then calibrated = true; return end
  if best == frame then votes = votes + 1 else frame, votes = best, 1 end
end

-- Whether the frame has been confirmed against the map (for the debug report).
function R.Frame() return frame, calibrated end

-- Following one goal ---------------------------------------------------------------------------------------------

-- One entry per followed goal, keyed by the caller (a marker key).
local follow = {}

-- Squared and plain distance between two points with x and y fields.
local function dist(ax, ay, bx, by)
  local dx, dy = ax - bx, ay - by
  return sqrt(dx * dx + dy * dy)
end

-- The shown bearing and distance of each goal, { b, t, r, lost }, kept here under the goal's key and not on the marker: Markers.lua
-- builds new marker tables at every rebuild, and a bearing kept on one would start over from the straight line each time.
local shown = {}

-- Drops what is known about a goal (it was reached, or the pointer moved on).
function R.Forget(key)
  local f = follow[key]
  if f and f.job then Nav.Cancel(f.job) end
  follow[key] = nil
  shown[key] = nil
end

-- Forgets every goal that is not in `keep` (a set of keys). Called after each rebuild so abandoned goals free their jobs.
function R.Prune(keep)
  for key in pairs(follow) do
    if not keep[key] then R.Forget(key) end
  end
  for key in pairs(shown) do
    if not keep[key] then shown[key] = nil end
  end
end

-- Where a search starts: the player's world position with the floor Floor.lua follows (z), or, while the floor is not
-- known, the height band the range checks to nearby NPCs allow (Band.lua). With neither the search starts from every
-- surface at the spot and keeps the cheapest, which is how a route can begin on the ground under a city street.
local function here(cont, px, py)
  local F, B = ns.NavFloor, ns.NavBand
  local z, band
  if F then
    F.Sample(cont, px, py)
    z = F.Height(cont, px, py)
  end
  if z == nil and B then band = B.At(cont, px, py) end
  return { x = px, y = py, z = z, band = band }
end

R.Here = here

-- Removes the small zigzags a road-weighted route makes (it hugs road cells, so its bends are a few yards apart). From each
-- kept point the route jumps to the farthest later point such that every vertex between lies within TIDY_DEV yards of the
-- straight line and within TIDY_DZ yards of its height (one floor: heights on a slope differ by a few yards from cell to
-- cell, so the engine's exact-height line of sight cannot be used here). TIDY_DEV is under half a cell (about 8 yards), the
-- resolution of the walking map itself, so the route moves less than the map can tell. The compass then stops swinging at
-- every cell-sized bend. Returns the new list.
local function tidy(points)
  local n = #points
  if n < 3 then return points end
  local out = { points[1] }
  local i = 1
  while i < n do
    local a = points[i]
    local reach = i + 1
    for j = min(n, i + TIDY_AHEAD), i + 2, -1 do
      local b = points[j]
      local dx, dy = b.x - a.x, b.y - a.y
      local len2 = dx * dx + dy * dy
      local ok = len2 > 0 and (not (a.z and b.z) or math.abs(b.z - a.z) <= TIDY_DZ)
      for m = i + 1, j - 1 do
        if not ok then break end
        local p = points[m]
        local t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2
        if t < 0 or t > 1 or ((p.x - a.x) - t * dx) ^ 2 + ((p.y - a.y) - t * dy) ^ 2 > TIDY_DEV * TIDY_DEV
          or (a.z and p.z and math.abs(p.z - a.z) > TIDY_DZ) then ok = false end
      end
      if ok then reach = j; break end
    end
    out[#out + 1] = points[reach]
    i = reach
  end
  return out
end
R.Tidy = tidy

-- Adds points between the route's vertices along a Catmull-Rom curve through them, so the line (and the bearing taken along it)
-- turns gradually instead of in steps at each vertex. CURVE blends from the straight line (0) to the full curve (1); no added
-- point is allowed more than CURVE_MAX yards from the straight line, so the curve cannot swing into a wall the straight
-- stretch cleared. Heights are interpolated along the straight stretch. The original vertices are all kept.
local function curve(points)
  local n = #points
  if CURVE <= 0 or n < 3 then return points end
  local out = { points[1] }
  for i = 1, n - 1 do
    local p1, p2 = points[i], points[i + 1]
    local p0, p3 = points[i > 1 and i - 1 or i], points[i + 2] or p2
    local len = sqrt((p2.x - p1.x) ^ 2 + (p2.y - p1.y) ^ 2)
    local cnt = floor(len / CURVE_STEP)
    for s = 1, cnt - 1 do
      local t = s / cnt
      local t2, t3 = t * t, t * t * t
      local cx = 0.5 * (2 * p1.x + (p2.x - p0.x) * t + (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2 + (3 * p1.x - p0.x - 3 * p2.x + p3.x) * t3)
      local cy = 0.5 * (2 * p1.y + (p2.y - p0.y) * t + (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2 + (3 * p1.y - p0.y - 3 * p2.y + p3.y) * t3)
      local lx, ly = p1.x + (p2.x - p1.x) * t, p1.y + (p2.y - p1.y) * t
      local dx, dy = (cx - lx) * CURVE, (cy - ly) * CURVE
      local d = sqrt(dx * dx + dy * dy)
      if d > CURVE_MAX then dx, dy = dx * CURVE_MAX / d, dy * CURVE_MAX / d end
      out[#out + 1] = { x = lx + dx, y = ly + dy, z = p1.z and p2.z and p1.z + (p2.z - p1.z) * t or p1.z }
    end
    out[#out + 1] = p2
  end
  return out
end
R.Curve = curve

-- For the debug report: walks the line in 2-yard steps and asks the walking map whether each step stands on a cell that has
-- walkable ground at the line's height. Reports how many steps are over cells with none, and where the first is, so a route
-- through a wall can be told apart from a wall the map does not know about. Cells not decoded yet are not counted.
local function wallProbe(cont, points)
  local Grid = ns.NavGrid
  if not (Grid and Grid.State and Grid.locate and Grid.standing and Grid.Ready) then return "" end
  local ok, text = pcall(function()
    local st = Grid.State(cont)
    if not st then return "" end
    local total, blocked, unread, first, offLevel, firstOff = 0, 0, 0, nil, 0, nil
    for i = 1, #points - 1 do
      local a, b = points[i], points[i + 1]
      local len = sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
      for d = 0, len, 2 do
        local t = len > 0 and d / len or 0
        local x, y = a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t
        local z = a.z and b.z and a.z + (b.z - a.z) * t or a.z
        local k, lc = Grid.locate(st, x, y)
        if k and Grid.Ready(st, k) then
          total = total + 1
          local node, gap = Grid.standing(st, k, lc, z)
          if not node then
            blocked = blocked + 1
            first = first or string.format("%.0f,%.0f on stretch %d", x, y, i)
          elseif z and gap and gap > (Grid.ZTOL or 3) then
            offLevel = offLevel + 1   -- walkable ground, but at another height: a ledge or wall top, not the floor the line is on
            firstOff = firstOff or string.format("%.0f,%.0f on stretch %d, %.0f yd off", x, y, i, gap)
          end
        else
          unread = unread + 1
        end
      end
    end
    local verts = {}
    for i = 1, #points do verts[i] = string.format("%.0f,%.0f,%s", points[i].x, points[i].y, points[i].z and string.format("%.0f", points[i].z) or "?") end
    return string.format("; grid check: %d of %d steps over cells with no walkable ground%s, %d at another height than the line%s%s; line x,y,z: %s",
      blocked, total, first and (" (first at " .. first .. ")") or "", offLevel, firstOff and (" (first at " .. firstOff .. ")") or "",
      unread > 0 and string.format(", %d not read yet", unread) or "", table.concat(verts, " "))
  end)
  return ok and text or ("; grid check failed: " .. tostring(text))
end

-- The engine's string-pulling refuses a straight segment when walking the zigzag it replaces would be quicker by its own pace
-- model, so a route over open ground still comes out as 8-yard steps along the grid and a diagonal. For the compass and the
-- map line that is the wrong measure: if a straight line between two route points stands on walkable ground the whole way, at
-- the height the route is at, it replaces everything between them. Checked every 2 yards on the walking map; a cell that is not
-- decoded yet or has no ground at that height ends the attempt, so the result is never less safe than the engine's line.
R.trail = {}   -- flight recorder samples (see R.AimTarget)
local TRAIL_SECONDS, TRAIL_EVERY = 10, 0.25
local SHORT_SLOPE = 0.3   -- a straight shortcut may climb or fall at most this many yards per yard (about 17 degrees); steeper ground keeps the engine's own line, which respects the slope limits the map was baked with
local SHORT_STEP, SHORT_DZ, SHORT_REACH, SHORT_RATIO = 2, 3, 14, 1.25   -- yards between checks, the most the ground may sit off the line's height, the most route points one shortcut may skip, the most the walk it replaces may exceed the straight line (a bigger detour goes round something the map may not fully describe, such as a building)
local HUG = 3   -- yards the final route may stray from the engine's line after Simplify and Curve
local SHORT_DEV = 3   -- a shortcut may stray at most this far from the engine's own line: that line already goes round walls and buildings the 8-yd grid cannot show, so shortcuts only trim its zigzags
local function nearPoly(poly, x, y)
  local best = huge
  for m = 1, #poly - 1 do
    local p, q = poly[m], poly[m + 1]
    local ex, ey = q.x - p.x, q.y - p.y
    local len2 = ex * ex + ey * ey
    local t = len2 > 0 and ((x - p.x) * ex + (y - p.y) * ey) / len2 or 0
    t = t < 0 and 0 or (t > 1 and 1 or t)
    local d = dist(x, y, p.x + ex * t, p.y + ey * t)
    if d < best then best = d end
  end
  return best
end
local function lineClear(st, a, b, poly)
  local Grid = ns.NavGrid
  local dx, dy = b.x - a.x, b.y - a.y
  local len = sqrt(dx * dx + dy * dy)
  if a.z and b.z and math.abs(b.z - a.z) > len * SHORT_SLOPE then return false end
  local steps = math.max(1, math.ceil(len / SHORT_STEP))
  for s = 0, steps do
    local t = s / steps
    local x, y = a.x + dx * t, a.y + dy * t
    if poly and nearPoly(poly, x, y) > SHORT_DEV then return false end
    local z = a.z and b.z and a.z + (b.z - a.z) * t or a.z or b.z
    local k, lc = Grid.locate(st, x, y)
    if not (k and Grid.Ready(st, k)) then return false end
    local node, gap = Grid.standing(st, k, lc, z)
    if not node or (z and gap and gap > SHORT_DZ) then return false end
  end
  return true
end
-- Start and goal points often carry no height (the player's floor or the goal height is unknown); the slope cap would then be skipped
-- for exactly the stretch that matters. Use the nearest point that has a height for the check (the point itself is left alone).
local function withZ(points, m)
  local p = points[m]
  if p.z then return p end
  for d = 1, #points do
    local q = points[m - d] or points[m + d]
    if points[m - d] and points[m - d].z then q = points[m - d] elseif points[m + d] and points[m + d].z then q = points[m + d] else q = nil end
    if q then return { x = p.x, y = p.y, z = q.z } end
  end
  return p
end
local function shortcut(cont, points)
  local Grid = ns.NavGrid
  if #points < 3 or not (Grid and Grid.State and Grid.locate and Grid.standing and Grid.Ready) then return points end
  local ok, out = pcall(function()
    local st = Grid.State(cont)
    if not st then return points end
    local res, i, n = { points[1] }, 1, #points
    while i < n do
      local j = math.min(n, i + SHORT_REACH)
      local walked = {}   -- walked[m]: length of the route from point i to point m
      do
        local acc = 0
        walked[i] = 0
        for m = i + 1, j do
          acc = acc + sqrt((points[m].x - points[m - 1].x) ^ 2 + (points[m].y - points[m - 1].y) ^ 2)
          walked[m] = acc
        end
      end
      while j > i + 1 do
        local a, b = points[i], points[j]
        local straight = sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
        if walked[j] <= straight * SHORT_RATIO and lineClear(st, withZ(points, i), withZ(points, j), { unpack(points, i, j) }) then break end
        j = j - 1
      end
      res[#res + 1] = points[j]
      i = j
    end
    return res
  end)
  return ok and out or points
end

-- The same straightening from where the player stands, as the player moves: the farthest later vertex that can be reached in a
-- straight line over walkable ground (same checks and 25% limit as shortcut) replaces the vertices before it, so the compass and
-- the map line go straight at it instead of through bends the route had from where the plan began. Vertices are only ever removed.
local SIGHT_EVERY = 0.3   -- seconds between checks of one route
local function sightSkip(f, i, px, py)
  local Grid = ns.NavGrid
  if not (Grid and Grid.State) then return end
  local now = GetTime()
  if now - (f.sightAt or -huge) < SIGHT_EVERY then return end
  f.sightAt = now
  pcall(function()
    local st = Grid.State(f.cont)
    local pts = f.points
    if not (st and pts[i + 2]) then return end
    local me = { x = px, y = py, z = pts[i].z or pts[i + 1].z }
    local jmax = math.min(#pts, i + 1 + SHORT_REACH)
    local walked, acc = {}, dist(px, py, pts[i + 1].x, pts[i + 1].y)
    walked[i + 1] = acc
    for m = i + 2, jmax do acc = acc + dist(pts[m - 1].x, pts[m - 1].y, pts[m].x, pts[m].y); walked[m] = acc end
    for j = jmax, i + 2, -1 do
      local straight = dist(px, py, pts[j].x, pts[j].y)
      if walked[j] <= straight * SHORT_RATIO and lineClear(st, me, withZ(pts, j), { me, unpack(pts, i + 1, j) }) then
        for _ = i + 1, j - 1 do table.remove(pts, i + 1) end
        return
      end
    end
  end)
end

-- Starts a plan for f from the player's position.
local function plan(f, px, py, now)
  if f.job then Nav.Cancel(f.job) end
  local why = f.points and (f.why or "stale") or (f.failedAt and "retry after no route" or "first plan for this goal")
  f.lastPlan, f.stale, f.why = now, false, nil
  -- The goal's own floor, when a listed spawn is near. Only for quest and NPC goals, as in ShortestPathForever (it sets a height
  -- only on quest icons and API stops). A gathering node or other recorded spot gets none: the search then ends on whichever floor
  -- there is cheapest to reach from where you stand. Forcing a nearby spawn's floor sent a route round the foot of a hill to a
  -- chest that can be walked up to (Duskwood, 332 yd for 45 yd).
  f.gz = (SPAWN_REACH > 0 and not f.noGz) and R.SpawnHeight(f.cont, f.gx, f.gy, SPAWN_REACH) or nil
  local from = here(f.cont, px, py)
  -- Floor unknown: the route being walked knows which floor it ran on. Starting the next plan at that height keeps a replan
  -- off the ground under a city street, which is the cheapest surface when every one at the spot is allowed.
  if not from.z and f.points and not from.band then
    local pts, best, bz = f.points, REJOIN_Z, nil
    for j = 1, #pts - 1 do
      local p, q = pts[j], pts[j + 1]
      local ex, ey = q.x - p.x, q.y - p.y
      local len2 = ex * ex + ey * ey
      local t = len2 > 0 and ((px - p.x) * ex + (py - p.y) * ey) / len2 or 0
      t = t < 0 and 0 or (t > 1 and 1 or t)
      local d = dist(px, py, p.x + ex * t, p.y + ey * t)
      local z = p.z and q.z and (p.z + t * (q.z - p.z)) or p.z or q.z
      if z and d < best then best, bz = d, z end
    end
    from.z = bz
  end
  local job
  job = Nav.Find(f.cont, from, { x = f.gx, y = f.gy, z = f.gz }, function(points, cost)
    if f.job ~= job then return end   -- replaced or cancelled meanwhile
    f.job = nil
    if points and #points >= 2 then
      if not applied then R.Apply() end
      local rawN, zlo, zhi = #points, huge, -huge   -- the engine's own line: already pulled taut with grid line-of-sight checks
      for j = 1, rawN do local z = points[j].z; if z then zlo, zhi = min(zlo, z), max(zhi, z) end end
      local steep, steepAt = 0, nil   -- steepest stretch of the engine line, for /chud debug
      for j = 1, rawN - 1 do
        local p, q = points[j], points[j + 1]
        if p.z and q.z then
          local run = dist(p.x, p.y, q.x, q.y)
          if run > 2 then local sl = math.abs(q.z - p.z) / run; if sl > steep then steep, steepAt = sl, q end end
        end
      end
      local engine = points
      if SHORT_ON then points = shortcut(f.cont, points) end
      local shortN = #points
      local trimmed = points
      if TIDY_ON then points = tidy(points) end
      points = curve(points)
      -- Simplify and Curve may only smooth, never cut corners: the line may not leave the engine's own line (which goes round walls and
      -- buildings) by more than HUG yards. If it does, the straightened line (itself within SHORT_DEV of the engine line) is used as it is.
      local hugged = true
      for j = 1, #points do if nearPoly(engine, points[j].x, points[j].y) > HUG then hugged = false; break end end
      if not hugged then
        points = trimmed
        for j = 1, #points do if nearPoly(engine, points[j].x, points[j].y) > HUG then points = engine; break end end
      end
      f.points, f.cost, f.from, f.at, f.idx, f.failedAt = points, cost, from, GetTime(), 1, nil
      f.baseOff = nil   -- how far the player stood from this route when it first became current (set by R.Aim)
      -- Kept for /chud debug: where each of the last plans started and how long it came out.
      local len = 0
      for j = 1, #points - 1 do len = len + dist(points[j].x, points[j].y, points[j + 1].x, points[j + 1].y) end
      local log = f.log or {}
      f.log = log
      local last = points[#points]
      local straight = dist(px, py, f.gx, f.gy)
      log[#log + 1] = string.format("plan %d (%s): from %.0f,%.0f %s%s -> %d points, %.0f yd for %.0f yd straight (%.1fx)%s; ends %.0f yd from the goal%s",
        (f.plans or 0) + 1, why, px, py,
        from.z and string.format("floor %.0f", from.z) or "floor unknown", from.band and string.format(" band %.0f..%.0f", from.band.lo, from.band.hi) or "",
        #points, len, straight, len / max(straight, 1), last.z and string.format(", end height %.0f", last.z) or "",
        dist(last.x, last.y, f.gx, f.gy), len > straight * 2.5 + 30 and "  <-- LONG DETOUR" or "")
      log[#log] = log[#log] .. wallProbe(f.cont, points)
      log[#log] = log[#log] .. string.format("; goal height %s; engine line %d points%s, steepest %.2f at %s, after shortcut %d, after tidy/curve %d", f.gz and string.format("%.0f", f.gz) or "unknown", rawN, zhi >= zlo and string.format(", heights %.0f..%.0f", zlo, zhi) or "", steep, steepAt and string.format("%.0f,%.0f", steepAt.x, steepAt.y) or "-", shortN, #points)
      f.plans = (f.plans or 0) + 1
      if #log > 6 then table.remove(log, 1) end
      -- A detour this long is often a start on the wrong floor. For the debug report only, search the same trip with no start
      -- floor and note how long that comes out; the route in use is not changed.
      if from.z and len > straight * 2.5 + 30 then
        local entry = #log
        Nav.Find(f.cont, { x = px, y = py }, { x = f.gx, y = f.gy, z = f.gz }, function(alt)
          if not (alt and #alt >= 2 and log[entry]) then return end
          local altLen = 0
          for j = 1, #alt - 1 do altLen = altLen + dist(alt[j].x, alt[j].y, alt[j + 1].x, alt[j + 1].y) end
          log[entry] = log[entry] .. string.format("  [same trip with no start floor: %.0f yd]", altLen)
        end, false, ns.NavHazards.Get(), true)
      end
    else
      f.failedAt, f.reason = GetTime(), tostring(cost)
      f.points = nil
    end
  end, false, ns.NavHazards.Get(), true)
  f.job = job
end

-- Keeps a route to the goal. The route is planned once and then walked: it is only planned again when the goal changes or
-- Aim finds the player more than OFF_ROUTE yards off it (and then at most every MIN_GAP seconds). Call every tick.
-- cont, gx, gy: the goal in world coordinates; px, py: the player's.
-- Returns true when a route exists (now or planned earlier), false when none is known.
function R.Follow(key, cont, gx, gy, px, py, noGoalHeight)
  if not (R.HasData(cont) and gx and px) then return false end
  local now = GetTime()
  local f = follow[key]
  if not f or f.cont ~= cont or f.gx ~= gx or f.gy ~= gy then
    if f and f.job then Nav.Cancel(f.job) end
    f = { cont = cont, gx = gx, gy = gy }
    follow[key] = f
  end
  f.noGz = noGoalHeight
  if f.job then return f.points ~= nil end
  if f.failedAt and now - f.failedAt < RETRY_FAIL then return false end
  if now - (f.lastPlan or -huge) < MIN_GAP then return f.points ~= nil end
  -- On a flight path the position changes by hundreds of yards in the air, over ground the walking map has no use for: no plan
  -- (and no replan) until you land; the route you had is kept and replanned from where you set down.
  if UnitOnTaxi and UnitOnTaxi("player") then return f.points ~= nil end
  if not f.points or f.stale then plan(f, px, py, now) end
  return f.points ~= nil
end

-- The compass aim for a followed goal: the next vertex of the route, and the walking yards left. The route's straight stretches
-- are each walkable from one vertex to the next, so aiming at the next vertex (never beyond it, which would cut a corner through a
-- wall) is always a direction you can walk. A vertex counts as reached inside REACH yards, or once you have passed the end of
-- its stretch, and the aim moves to the next one. Returns nil when there is no route, or you are LOST yards from it.
function R.Aim(key, px, py)
  local f = follow[key]
  local pts = f and f.points
  if not pts then return nil end
  local n = #pts
  local i = f.idx
  -- On the walk means within OFF_ROUTE yards of ANY stretch of it, not just the one being walked, so cutting a corner on the way to
  -- the next vertex is not "off the route". Heights are not compared: a stretch that climbs stairs or a ramp passes more than
  -- the floor tolerance above the player's reading for most of its length, and that made a walker on the route look off it.
  local off, bestJ, curOff = huge, nil, huge
  for j = 1, n - 1 do
    local p, q = pts[j], pts[j + 1]
    local ex, ey = q.x - p.x, q.y - p.y
    local len2 = ex * ex + ey * ey
    local t = len2 > 0 and ((px - p.x) * ex + (py - p.y) * ey) / len2 or 0
    t = t < 0 and 0 or (t > 1 and 1 or t)
    local d = dist(px, py, p.x + ex * t, p.y + ey * t)
    if d < off then off = d; bestJ = j end
    if j == i then curOff = d end
  end
  f.off, f.px, f.py = off, px, py
  -- Walked back along the route (or turned round): rejoin the nearest earlier stretch, as SPF rejoins a walk at its nearest
  -- point, so the aim is the vertex ahead of where you now are rather than one you already passed.
  if bestJ and bestJ < i and off < curOff - REJOIN_GAIN then
    f.idx = bestJ
    i = bestJ
  end
  -- Move on past every vertex already reached.
  while i < n - 1 do
    local a, b = pts[i], pts[i + 1]
    local dx, dy = b.x - a.x, b.y - a.y
    local len2 = dx * dx + dy * dy
    local t = len2 > 0 and ((px - a.x) * dx + (py - a.y) * dy) / len2 or 1
    if dist(px, py, b.x, b.y) < REACH or t >= 1 then i = i + 1 else break end
  end
  f.idx = i
  sightSkip(f, i, px, py)
  n = #pts
  local b = pts[i + 1]
  -- A plan can start away from where the player stands (the search snaps a start that is not walkable to the nearest cell that
  -- is). Measured against that first distance, only walking farther from the route than it began counts as leaving it: otherwise
  -- a route that began 30+ yards away would be replanned every MIN_GAP seconds for as long as the player stood there, and each
  -- new plan could aim differently.
  if f.baseOff == nil then f.baseOff = off end
  if off > OFF_ROUTE and off > f.baseOff + 10 then f.stale, f.why = true, string.format("%.0f yd from the route (%.0f when planned)", off, f.baseOff) end
  if off > LOST then return nil end
  local remain = dist(px, py, b.x, b.y)
  for j = i + 1, n - 1 do remain = remain + dist(pts[j].x, pts[j].y, pts[j + 1].x, pts[j + 1].y) end
  local ax, ay = R.Ahead(pts, i, px, py)
  return ax, ay, remain, dist(px, py, b.x, b.y)
end

-- The point AHEAD yards along the route from where the player is (the player's nearest point on the stretch being walked). The
-- aim moves continuously along the route instead of jumping from one vertex to the next, so the compass does not swing at
-- every bend; it never leaves the route's own line, and AHEAD is short enough that the line to it cannot cut a corner by much.
function R.Ahead(pts, i, px, py)
  local n = #pts
  local a, b = pts[i], pts[i + 1]
  local dx, dy = b.x - a.x, b.y - a.y
  local len2 = dx * dx + dy * dy
  local t = len2 > 0 and ((px - a.x) * dx + (py - a.y) * dy) / len2 or 0
  t = t < 0 and 0 or (t > 1 and 1 or t)
  local cx, cy = a.x + dx * t, a.y + dy * t
  local left = AHEAD
  for j = i + 1, n do
    local q = pts[j]
    local d = dist(cx, cy, q.x, q.y)
    if d >= left then
      local k = left / d
      return cx + (q.x - cx) * k, cy + (q.y - cy) * k
    end
    left = left - d
    cx, cy = q.x, q.y
  end
  return cx, cy
end

-- Marks every followed route stale so it is planned again from where the player stands (the tuning menu uses this after a
-- setting that shapes the route changes). Plans still keep the MIN_GAP spacing.
function R.Replan()
  for _, f in pairs(follow) do f.stale, f.why = true, "tuning changed" end
end

-- Calls fn(key, points, idx) for every route that exists (the debug minimap overlay draws from this).
function R.Each(fn)
  for key, f in pairs(follow) do
    if f.points then fn(key, f.points, f.idx, f.primary, f.kind) end
  end
end

-- The route's known length in yards from the player (nil when none), for tooltips and debugging.
function R.Remaining(key, px, py)
  local _, _, remain = R.Aim(key, px, py)
  return remain
end

-- True while a plan for this goal is being computed.
function R.Busy(key)
  local f = follow[key]
  return f ~= nil and f.job ~= nil
end

-- Nearest by walking ---------------------------------------------------------------------------------------------

-- The walking cost of the latest batch, by key: { [key] = yards or false }, with the player's position it was computed from.
local batch = { costs = {}, px = nil, py = nil, at = -huge, cont = nil, job = nil, sig = nil }

-- Walking yards to a candidate from the last batch, or nil when it was not part of it (or is unreachable, then false).
function R.Cost(key)
  return batch.costs[key]
end

-- Asks for the walking cost from the player to every candidate in one search. goals: array of { key, x, y } in world coordinates
-- (at most 24 are worth sending: the engine expands outward from the player, so far goals are the expensive ones).
-- A new batch is only started when the candidate set changed, the player moved COST_MOVE yards, or COST_AGE seconds passed.
-- Returns true while the costs in R.Cost are current enough to use.
function R.Costs(cont, goals, px, py)
  if not (R.HasData(cont) and #goals > 0 and px) then return false end
  local now = GetTime()
  local parts = {}
  for i = 1, #goals do parts[i] = goals[i].key end
  table.sort(parts)
  local sig = cont .. ":" .. table.concat(parts, "|")
  local fresh = batch.sig == sig and batch.cont == cont and batch.px
    and dist(px, py, batch.px, batch.py) < COST_MOVE and now - batch.at < COST_AGE
  if fresh or batch.job and batch.sig == sig then return batch.px ~= nil and batch.sig == sig end
  if batch.job then Nav.Cancel(batch.job); batch.job = nil end
  local targets = {}
  for i = 1, #goals do targets[i] = { x = goals[i].x, y = goals[i].y } end
  local job
  local from = here(cont, px, py)
  job = Nav.FindMany(cont, from, targets, function(costs)
    if batch.job ~= job then return end
    batch.job = nil
    local map = {}
    for i = 1, #goals do
      local c = costs and costs[i]
      map[goals[i].key] = type(c) == "number" and c or false
    end
    batch.costs, batch.px, batch.py, batch.at, batch.cont, batch.sig = map, px, py, GetTime(), cont, sig
    if R.onCosts then R.onCosts() end
  end, false, false, nil, ns.NavHazards.Get())
  batch.job, batch.sig = job, sig
  return false
end

-- Drops the candidate costs (the node list changed under them, or the pointer was reset).
function R.ResetCosts()
  if batch.job then Nav.Cancel(batch.job) end
  batch.costs, batch.px, batch.py, batch.at, batch.cont, batch.job, batch.sig = {}, nil, nil, -huge, nil, nil, nil
end

-- Helpers for Markers.lua ------------------------------------------------------------------------------------------

local NAV_CANDIDATES = 12   -- nodes sent to the walking search: the nearest by straight line (a farther one is rarely nearer by foot)
R.DETOUR = 1.25             -- stand-in walking cost for a node the search has not priced yet: its straight distance times this

-- True when path guidance is switched on and the walking data is loaded.
function R.On()
  return ns.db ~= nil and ns.db.mk_nav ~= false
end

-- The player's world position (continent, x, y) for a position on map pm; kept while the position is unchanged.
local pw = {}
function R.PlayerWorld(pm, px, py)
  if pw.pm ~= pm or pw.px ~= px or pw.py ~= py then
    pw.pm, pw.px, pw.py = pm, px, py
    pw.cont, pw.x, pw.y = R.World(pm, px, py)
  end
  return pw.cont, pw.x, pw.y
end

-- A target's world position (continent, x, y), worked out once and kept on the target until it moves.
function R.TargetWorld(t)
  if t.wsrc ~= t.mapID or t.wx0 ~= t.x or t.wy0 ~= t.y then
    t.wsrc, t.wx0, t.wy0 = t.mapID, t.x, t.y
    t.wcont, t.wx, t.wy = R.World(t.mapID, t.x, t.y)
  end
  return t.wcont, t.wx, t.wy
end

-- The key a target's route is kept under.
function R.Key(t) return t.key or t.label or t.kind or "?" end

-- Points a target's bearing along its walking route instead of straight at it, and sets t.pdist to the walking yards left. The
-- route is planned in the background; until one exists the target keeps its straight-line bearing (t.east, t.north, t.dist).
function R.AimTarget(t, pm, px, py)
  t.pdist = nil
  t.sbearing = deg(atan2(t.east, t.north)) % 360   -- the straight line to the target, kept for anything that asks where the target really is (Highlight.lua)
  if not applied then R.Apply() end
  local nextD   -- yards to the vertex the compass is heading for
  local aimx, aimy, wx, wy
  local east, north, rem = t.east, t.north, nil   -- the straight line, until a route gives an aim
  local key = R.Key(t)
  if R.On() then
    local cont, pwx, pwy = R.PlayerWorld(pm, px, py)
    wx, wy = pwx, pwy
    if cont then
      -- Follow the floor you stand on at every tick (cheap when you stay in a cell), so a plan starts on it.
      if ns.NavFloor then ns.NavFloor.Sample(cont, pwx, pwy) end
      local gc, gx, gy = R.TargetWorld(t)
      if gc == cont then
        R.Calibrate(gx - pwx, gy - pwy, t.east, t.north)
        -- Inside the reach radius of the goal the route is not used: the straight line to it is the answer, and a long route
        -- to a spot you are standing next to only misleads. The shown values glide over, so the distance label does not jump.
        local arrived = t.dist and t.dist < ARRIVE
        if arrived then
          rem = t.dist   -- east and north stay the straight line; the shown bearing and distance glide there from the route's numbers
        elseif R.Follow(key, cont, gx, gy, pwx, pwy, t.gather or t.nodeKind) then
          follow[key].kind = t.kind
          follow[key].primary = t.kind ~= "gnext"   -- the focused quest or tracked waypoint, as opposed to the Next Node (the minimap draws one or the other)
          local ax, ay, r, dn = R.Aim(key, pwx, pwy)
          if ax then
            east, north = R.Vec(ax - pwx, ay - pwy); nextD = dn; aimx, aimy = ax, ay
            -- The distance shown comes in from the straight line to the route length as you leave the goal, so it is continuous
            -- where the route stops being used at ARRIVE (a bend near the goal made it step from the route's yards to the straight yards).
            local d = t.dist or r
            rem = d + max(0, r - d) * max(0, min(1, (d - ARRIVE) / BLEND))
          end
        end
      end
    end
  end
  local now = GetTime()
  local st = shown[key]
  -- Never followed (or not for a while): the plain straight-line bearing stands, as it always did.
  if rem == nil then
    if not st then return end
    st.lost = st.lost or now
    if now - st.lost > LOST_HOLD then shown[key] = nil; return end
  elseif st then
    st.lost = nil
  end
  -- The aim jumps when it moves on to the next vertex, a new route is planned, or the pointer changes goal, and the bearing
  -- falls back to the straight line while no route is known (a plan pending, a changed goal). So the shown bearing and
  -- route distance approach whatever they should be asymptotically: an exponential average with time constant SMOOTH
  -- seconds, rising near each vertex (below). The route is
  -- followed all the way to the goal: switching to the straight line inside some distance would swing the bearing back and
  -- forth for anyone walking across that distance, because the route bends round what the straight line crosses. The step
  -- comes from the elapsed time, so it feels the same at any update rate. The first value is the straight-line bearing.
  -- A bearing not updated for a while (standing still, where the markers are only re-aimed when something changes) is kept, not
  -- started over from the straight line: starting over made the pointer swing toward the goal and ease back at every rebuild.
  if not st or now - st.t > 60 then
    st = { b = deg(atan2(t.east, t.north)) % 360, t = now, r = rem }
    shown[key] = st
  end
  -- Smoothing grows stronger as the next vertex nears: the time constant rises from SMOOTH to SMOOTH * NEAR_MULT over the last
  -- NEAR_RANGE yards, because that is where the bearing to a vertex swings fastest and sideways drift shows most.
  local k = 1
  if SMOOTH_ON and SMOOTH > 0 then
    local tau = SMOOTH
    if nextD then tau = SMOOTH * (1 + (NEAR_MULT - 1) * max(0, min(1, 1 - nextD / NEAR_RANGE))) end
    k = 1 - exp(-min(now - st.t, 0.5) / max(tau, 0.01))
  end
  local want = deg(atan2(east, north)) % 360
  local b = (st.b + ((want - st.b + 540) % 360 - 180) * k) % 360
  if rem then
    st.r = (st.r or rem) + (rem - (st.r or rem)) * k
    t.pdist = st.r
  else
    st.r = nil
  end
  st.b, st.t = b, now
  st.gap = abs((want - b + 540) % 360 - 180)   -- degrees still to ease (see R.Settling)
  -- Flight recorder for /chud debug: the last TRAIL_SECONDS of what the pointer did, four samples a second per target.
  if rem and now - (st.rec or -huge) >= TRAIL_EVERY then
    st.rec = now
    local f = follow[key]
    local tr = R.trail
    tr[#tr + 1] = { at = now, key = key, kind = t.kind, wx = wx, wy = wy, dist = t.dist, shownDist = st.r, straight = t.sbearing,
      shownBearing = b, want = want, aimx = aimx, aimy = aimy, nextD = nextD, idx = f and f.idx, n = f and f.points and #f.points, plans = f and f.plans }
    while tr[1] and now - tr[1].at > TRAIL_SECONDS do table.remove(tr, 1) end
  end
  local len = sqrt(east * east + north * north)
  local rad = b * pi / 180
  t.east, t.north = sin(rad) * len, cos(rad) * len
end

-- /chud debug trail: the recorded samples, oldest first, one line each, with the jumps worth a look flagged.
function R.TrailReport()
  local tr = R.trail
  if #tr == 0 then print("  nothing recorded: no target was followed in the last " .. TRAIL_SECONDS .. " s (track a quest or walk towards a node first)"); return end
  local t0 = tr[#tr].at
  print(format("  last %d s, %d samples. t = seconds before the newest; dist = straight yards; shown = yards on the label; hdg = shown bearing; aim = bearing to the vertex aimed at; str = straight bearing", TRAIL_SECONDS, #tr))
  local prev
  for _, e in ipairs(tr) do
    local flags = ""
    if prev and prev.key == e.key then
      if e.shownDist and prev.shownDist and abs(e.shownDist - prev.shownDist) > 6 then flags = flags .. "  <-- DISTANCE JUMP" end
      if abs((e.shownBearing - prev.shownBearing + 540) % 360 - 180) > 40 then flags = flags .. "  <-- BEARING JUMP" end
      if e.plans ~= prev.plans then flags = flags .. "  <-- NEW PLAN" end
    end
    print(format("  t-%4.1f %s %s world %.0f,%.0f | dist %s shown %s | hdg %.0f aim %.0f str %.0f | aim pt %s | vertex %s/%s next %s yd%s",
      t0 - e.at, e.kind or "?", tostring(e.key):sub(1, 22), e.wx or 0, e.wy or 0, e.dist and format("%.0f", e.dist) or "-", e.shownDist and format("%.0f", e.shownDist) or "-",
      e.shownBearing, e.want, e.straight, e.aimx and format("%.0f,%.0f", e.aimx, e.aimy) or "-", tostring(e.idx or "-"), tostring(e.n or "-"), e.nextD and format("%.0f", e.nextD) or "-", flags))
    prev = e
  end
end

-- True while any shown bearing is still easing toward its aim. The markers keep updating then even though you stand still, so
-- the pointer finishes its glide smoothly instead of freezing part-way or creeping on at the slow tick rate.
function R.Settling()
  for _, st in pairs(shown) do
    if st.gap and st.gap > 0.3 then return true end
  end
  return false
end

-- The nearest few candidates by straight line, kept sorted in R.topT / R.topD / R.topN (reused, so a pick allocates nothing).
R.topT, R.topD, R.topN = {}, {}, 0
function R.TopReset() R.topN = 0 end
function R.TopAdd(t, d)
  local topT, topD, n = R.topT, R.topD, R.topN
  if n >= NAV_CANDIDATES and d >= topD[n] then return end
  local i = (n < NAV_CANDIDATES) and n + 1 or n
  R.topN = i
  while i > 1 and topD[i - 1] > d do topT[i], topD[i] = topT[i - 1], topD[i - 1]; i = i - 1 end
  topT[i], topD[i] = t, d
end

-- One line per followed goal and for the candidate batch, for the hidden debug report.
function R.Status()
  local out = { string.format("frame %d (%s)", frame, calibrated and "confirmed against the map" or "default, not confirmed yet") }
  for key, f in pairs(follow) do
    local state = f.job and "planning" or (f.points and string.format("route of %d points, %.0f yd", #f.points, f.cost or 0))
      or (f.failedAt and ("no route: " .. tostring(f.reason))) or "waiting"
    out[#out + 1] = string.format("%s: %s", tostring(key), state)
    if f.points and f.off then
      out[#out + 1] = string.format("  now: stretch %d of %d, %.0f yd from the route, %d plans so far, last plan %.0f s ago, floor %s", f.idx or 0, #f.points - 1, f.off,
        f.plans or 0, GetTime() - (f.lastPlan or GetTime()), ns.NavFloor and ns.NavFloor.Height(f.cont, f.px or 0, f.py or 0) and string.format("%.0f", ns.NavFloor.Height(f.cont, f.px, f.py)) or "unknown")
    end
    for _, line in ipairs(f.log or {}) do out[#out + 1] = "  " .. line end
  end
  local n = 0
  for _ in pairs(batch.costs) do n = n + 1 end
  out[#out + 1] = string.format("candidate costs: %d priced%s", n, batch.job and ", more being priced" or "")
  return out
end

-- R.onCosts, when set, is called each time a batch of candidate costs arrives (Markers.lua re-picks the Next Node then).

-- Test and debug access.
R._follow = follow

-- Walking routes come from another addon. This file asks whichever of Grand Navigator, Shortest Path Forever or PathLab is
-- installed (Grand Navigator first) for two things: how far a node is to walk, so the Next Node can be the shortest walk, and
-- which way to head, so the pointer aims along the route. The addons are optional. Without one, everything points in a straight line.
-- Nothing is planned here: no map data, no search, no route code.
local _, ns = ...
local L = ns.L

local P = {}
ns.Path = P

local sqrt, atan2, deg, exp = math.sqrt, math.atan2, math.deg, math.exp
local floor, min, max = math.floor, math.min, math.max

-- Providers in order of preference. `addon` is the folder name the game knows the addon by; `get` returns its API table or nil.
local PROVIDERS = {
  { id = "gn", addon = "GrandNavigator", label = "Grand Navigator", url = "curseforge.com/wow/addons/grand-navigator",
    get = function() local a = _G.GrandNavigatorAPI; return type(a) == "table" and a.version == 1 and a or nil end },
  { id = "spf", addon = "ShortestPathForever", label = "Shortest Path Forever", url = "curseforge.com/wow/addons/shortest-path-forever",
    get = function()
      local core = _G.ForeverCore
      local kit = type(core) == "table" and core.APIKit
      if not (kit and kit.Addons) then return nil end
      local ok, list = pcall(kit.Addons)
      if not (ok and type(list) == "table") then return nil end
      for _, e in ipairs(list) do if e.name == "ShortestPathForever" then return e.api end end
    end },
  { id = "pathlab", addon = "Pathlab", label = "PathLab", url = "curseforge.com/wow/addons/pathlab-precision-pathfinding",
    get = function() local a = _G.PathlabAPI; return type(a) == "table" and a or nil end },
}
P.providers = PROVIDERS

local WALK_SPEED = 7        -- yards per second, only to turn Shortest Path Forever's walking seconds into comparable yards
P.DETOUR = 1.3              -- a guess for a node with no price yet: straight yards times this, so it still ranks
local CANDIDATES = 4        -- the nearest few nodes by straight line are priced
local PRICE_AGE = 8         -- seconds before a price is asked for again
local ARRIVE = 6            -- yards: this close to the goal the straight line is the answer
local SMOOTH = 0.25         -- seconds: time constant of the pointer's glide toward its aim
local AHEAD = 14            -- yards ahead of you on a PathLab route that the pointer aims at

-- Which addons are on ----------------------------------------------------------------------------------------------------

-- Whether the game has this addon switched on for the current character.
local function Enabled(name)
  if not (C_AddOns and C_AddOns.GetAddOnEnableState) then return false end
  local ok, st = pcall(C_AddOns.GetAddOnEnableState, name, UnitName("player"))
  return ok and type(st) == "number" and st > 0
end

-- Providers that are switched on and have loaded their API.
function P.Available()
  local out = {}
  for _, p in ipairs(PROVIDERS) do
    if Enabled(p.addon) and p.get() then out[#out + 1] = p end
  end
  return out
end

-- The provider in use: the player's pick when it is available, else the first available one. nil when none or when pathing is off.
function P.Active()
  local choice = ns.db and ns.db.pathProvider or "auto"
  if choice == "off" then return nil end
  local list = P.Available()
  if choice ~= "auto" then
    for _, p in ipairs(list) do if p.id == choice then return p end end
  end
  return list[1]
end

-- Whether routes are being asked for at all.
function P.On() return P.Active() ~= nil end

-- Says once per login when more than one provider is switched on, since each draws its own line and waypoint.
local function WarnMany()
  if not ns.db or ns.db.pathWarn == false then return end
  local on = {}
  for _, p in ipairs(PROVIDERS) do if Enabled(p.addon) then on[#on + 1] = p.label end end
  if #on < 2 then return end
  local use = P.Active()
  print("|cffffd100Grand Compass HUD:|r " .. format(L["%s are all switched on. Using %s for the compass. Each of them draws its own line and waypoint, so switch off the ones you do not need."],
    table.concat(on, ", "), use and use.label or L["none"]))
end

-- World positions -------------------------------------------------------------------------------------------------------------

-- The world point (continent id, x, y) of a position on a map, or nil when the client cannot place it.
function P.World(uiMap, mx, my)
  if not (uiMap and mx and my and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
  local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, uiMap, CreateVector2D(mx, my))
  if not (ok and cont and pos) then return nil end
  local ok2, x, y = pcall(pos.GetXY, pos)
  if not (ok2 and x and y) then return nil end
  if issecretvalue and (issecretvalue(x) or issecretvalue(y) or issecretvalue(cont)) then return nil end
  return cont, x, y
end

-- The map fractions of a world point on map `uiMap`, or nil.
local function MapPos(cont, wx, wy, uiMap)
  if not (C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
  local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, cont, CreateVector2D(wx, wy), uiMap)
  if not (ok and pos) then return nil end
  local ok2, x, y = pcall(pos.GetXY, pos)
  if ok2 and x and y then return x, y end
end

local pw = {}
-- The player's world position, worked out once per position.
function P.PlayerWorld(pm, px, py)
  if pw.pm ~= pm or pw.px ~= px or pw.py ~= py then
    pw.pm, pw.px, pw.py = pm, px, py
    pw.cont, pw.x, pw.y = P.World(pm, px, py)
  end
  return pw.cont, pw.x, pw.y
end

-- A target's world position (continent, x, y), kept on the target until it moves.
function P.TargetWorld(t)
  if t.wsrc ~= t.mapID or t.wx0 ~= t.x or t.wy0 ~= t.y then
    t.wsrc, t.wx0, t.wy0 = t.mapID, t.x, t.y
    t.wcont, t.wx, t.wy = P.World(t.mapID, t.x, t.y)
  end
  return t.wcont, t.wx, t.wy
end

-- The key a target's route is kept under.
function P.Key(t) return t.key or t.label or t.kind or "?" end

-- East and north yards from the player to a world point, read off the map so no world axis convention is assumed.
local function EastNorth(cont, wx, wy, pm, px, py)
  local u, v = MapPos(cont, wx, wy, pm)
  local w, h = C_Map.GetMapWorldSize(pm)
  if not (u and w and h) then return nil end
  return (u - px) * w, -(v - py) * h
end

-- Nearest nodes ---------------------------------------------------------------------------------------------------------------

-- The nearest few candidates by straight line, kept sorted in P.topT / P.topD / P.topN (reused, so a pick allocates nothing).
P.topT, P.topD, P.topN = {}, {}, 0
function P.TopReset() P.topN = 0 end
function P.TopAdd(t, d)
  local topT, topD, n = P.topT, P.topD, P.topN
  if n >= CANDIDATES and d >= topD[n] then return end
  local i = (n < CANDIDATES) and n + 1 or n
  P.topN = i
  while i > 1 and topD[i - 1] > d do topT[i], topD[i] = topT[i - 1], topD[i - 1]; i = i - 1 end
  topT[i], topD[i] = t, d
end

-- Prices -----------------------------------------------------------------------------------------------------------------------

local prices = {}   -- key -> { v = yards | false (unreachable), at = GetTime(), pending = bool }
P.onPrice = nil     -- set by Markers: called when a price arrives, so the Next Node is picked again

-- The price of a node: walking yards, false when the provider says there is no way on foot, nil when unknown.
function P.Cost(key)
  local e = prices[key]
  return e and e.v
end

-- Stores an answer for a node and tells Markers.
local function Priced(key, v)
  local e = prices[key]
  if not e then return end
  e.pending, e.at, e.v = nil, GetTime(), v
  if P.onPrice then P.onPrice() end
end

-- Asks the active provider for the walking distance to each goal ({ key, x, y, m, u, v }: world yards on continent `cont`, and the same spot as map `m`, fractions `u`, `v`), from the
-- player's world position (wx, wy). Answers arrive later through P.Cost and P.onPrice. Goals priced recently are left alone.
function P.Costs(cont, goals, wx, wy, pm, px, py)
  local prov = P.Active()
  if not prov then return end
  local api, now = prov.get(), GetTime()
  for i = 1, #goals do
    local g = goals[i]
    local e = prices[g.key]
    if not e then e = {}; prices[g.key] = e end
    if not e.pending and (not e.at or now - e.at > PRICE_AGE) then
      e.pending = true
      local key = g.key
      if prov.id == "gn" then
        local ok = pcall(api.Route, { map = cont, x = wx, y = wy }, { map = cont, x = g.x, y = g.y }, { audit = false, log = false },
          function(res) Priced(key, (res and res.ok and tonumber(res.length)) or false) end)
        if not ok then e.pending = nil end
      elseif prov.id == "pathlab" then
        local ok, started = pcall(api.FindWorldPath, cont, wx, wy, g.x, g.y,
          function(path) Priced(key, path and tonumber(path.length) or false) end)
        if not (ok and started ~= false) then e.pending = nil end
      elseif prov.id == "spf" then
        -- Shortest Path Forever takes a map and 0-1 fractions on it, so the node's own map position is passed.
        local ok, secs = pcall(api.Estimate, pm, px, py, g.m, g.u, g.v)
        if ok and type(secs) == "number" then Priced(key, secs * WALK_SPEED)
        else e.pending, e.at = nil, now end
      end
    end
  end
end

-- Aiming ---------------------------------------------------------------------------------------------------------------------

local shown = {}    -- key -> { b = shown bearing, t = last update, gap = degrees still to glide, lost = time the route went missing }
local aimed = {}    -- key -> per-goal state: Grand Navigator's tracked id, or PathLab's planned line

-- Forgets everything kept for goals that are no longer followed. `keep` is a set of keys.
function P.Prune(keep)
  for key in pairs(aimed) do
    if not keep[key] then
      local prov = P.Active()
      if prov and prov.id == "gn" and aimed[key].tracked then pcall(prov.get().Untrack, "GCH:" .. key) end
      aimed[key] = nil
    end
  end
  for key in pairs(shown) do if not keep[key] then shown[key] = nil end end
end

-- Where PathLab's planned line says to head from (wx, wy): the point AHEAD yards on from the nearest part of the line, and the
-- yards left to the end. nil when the line has fewer than two points.
local function LineAim(pts, wx, wy)
  local n = #pts
  if n < 2 then return nil end
  local bi, bd = 1, math.huge
  for i = 1, n do
    local d = (pts[i].x - wx) ^ 2 + (pts[i].y - wy) ^ 2
    if d < bd then bi, bd = i, d end
  end
  local left, ax, ay = 0, pts[n].x, pts[n].y
  local gone, found = 0, false
  for i = bi, n - 1 do
    local seg = sqrt((pts[i + 1].x - pts[i].x) ^ 2 + (pts[i + 1].y - pts[i].y) ^ 2)
    if not found then
      gone = gone + seg
      if sqrt((pts[i + 1].x - wx) ^ 2 + (pts[i + 1].y - wy) ^ 2) >= AHEAD then ax, ay, found = pts[i + 1].x, pts[i + 1].y, true end
    end
    left = left + seg
  end
  return ax, ay, left + sqrt(bd)
end

-- Asks for an aim on this goal from the active provider: returns east, north (yards) and yards left, or nil.
local function Follow(prov, key, t, cont, gx, gy, wx, wy, pm, px, py)
  local api = prov.get()
  local st = aimed[key]
  if not st or st.gx ~= gx or st.gy ~= gy or st.prov ~= prov.id then
    if st and st.tracked and st.prov == "gn" then pcall(api.Untrack, "GCH:" .. key) end
    st = { gx = gx, gy = gy, prov = prov.id }
    aimed[key] = st
  end
  if prov.id == "gn" then
    if not st.tracked then
      local ok, r = pcall(api.Track, "GCH:" .. key, { map = cont, x = gx, y = gy }, {})
      if not (ok and r) then return nil end
      st.tracked = true
    end
    local ok, a = pcall(api.Aim, "GCH:" .. key)
    if ok and type(a) == "table" and a.east and a.north then return a.east, a.north, a.left or a.dist end
    return nil
  elseif prov.id == "pathlab" then
    local now = GetTime()
    local far = st.pts and st.px and ((wx - st.px) ^ 2 + (wy - st.py) ^ 2) > 30 * 30
    if not st.pending and (not st.pts or far or now - (st.at or 0) > 20) then
      st.pending, st.px, st.py = true, wx, wy
      local ok, started = pcall(api.FindWorldPath, cont, wx, wy, gx, gy, function(path)
        st.pending, st.at = nil, GetTime()
        st.pts = path and path.points or nil
      end)
      if not (ok and started ~= false) then st.pending = nil; st.at = now end
    end
    if not st.pts then return nil end
    local ax, ay, left = LineAim(st.pts, wx, wy)
    if not ax then return nil end
    local e, n = EastNorth(cont, ax, ay, pm, px, py)
    if e then return e, n, left end
  end
  return nil
end

-- Points a target's bearing along a walking route instead of straight at it, and sets t.pdist to the walking yards left. Until a
-- route exists the target keeps its straight-line bearing (t.east, t.north, t.dist).
function P.AimTarget(t, pm, px, py)
  t.pdist = nil
  t.sbearing = deg(atan2(t.east, t.north)) % 360   -- the straight line, for anything that asks where the target really is
  local prov = P.Active()
  local key = P.Key(t)
  local east, north, rem
  if prov and not (t.dist and t.dist < ARRIVE) then
    local cont, wx, wy = P.PlayerWorld(pm, px, py)
    local gc, gx, gy = P.TargetWorld(t)
    if cont and gc == cont then
      local e, n, left = Follow(prov, key, t, cont, gx, gy, wx, wy, pm, px, py)
      if e then east, north, rem = e, n, left end
    end
  elseif t.dist and t.dist < ARRIVE then
    rem = t.dist
  end
  local now = GetTime()
  local st = shown[key]
  if rem == nil then
    if st then shown[key] = nil end
    return
  end
  local want = deg(atan2(east or t.east, north or t.north)) % 360
  if not st or now - st.t > 60 then
    st = { b = t.sbearing, t = now }
    shown[key] = st
  end
  local k = 1 - exp(-min(now - st.t, 0.5) / SMOOTH)
  local b = (st.b + ((want - st.b + 540) % 360 - 180) * k) % 360
  st.b, st.t = b, now
  st.gap = math.abs((want - b + 540) % 360 - 180)
  t.pdist = rem
  local len = sqrt((east or t.east) ^ 2 + (north or t.north) ^ 2)
  local rad = math.rad(b)
  t.east, t.north = math.sin(rad) * len, math.cos(rad) * len
end

-- True while any shown bearing is still gliding to its aim, so the markers keep updating while you stand still.
function P.Settling()
  for _, st in pairs(shown) do
    if st.gap and st.gap > 0.3 then return true end
  end
  return false
end

-- Status and the login warning ---------------------------------------------------------------------------------------------

-- One line per provider for the debug report and the settings page.
function P.Status()
  local lines = {}
  local use = P.Active()
  for _, p in ipairs(PROVIDERS) do
    local on, api = Enabled(p.addon), p.get() ~= nil
    lines[#lines + 1] = format("%s: %s%s", p.label, on and (api and "on" or "on, not ready") or "off or not installed", use == p and "  <- in use" or "")
  end
  return lines
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self)
  self:UnregisterAllEvents()
  C_Timer.After(6, WarnMany)   -- after the other addons have loaded their APIs
end)

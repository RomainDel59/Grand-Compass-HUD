-- CHUD navigation: route overlay on the minimap and world map. It draws the route Nav/Route.lua follows for the focused quest (or,
-- while no quest is focused, for the Next Node) and never both. Three looks, picked in the hidden /chud navtune window
-- (nv_mapStyle): 1 gold dashes with a dark casing, 2 small copper beads, 3 the earlier red discs. On the minimap a gold arrow sits
-- where the route crosses the minimap's edge. Switched on by the Path On Minimap setting (Experiments panel), and for 90 seconds by /chud navtest.

local _, ns = ...
local R = ns.NavRoute

local sqrt, sin, cos, atan2 = math.sqrt, math.sin, math.cos, math.atan2

local STEP = 4            -- yards between the small dots along a route on the minimap
local WSTEP = 10          -- ... and on the world map
local MAX_DOTS = 260      -- the most dots drawn at once on each surface
local EDGE = 0.94         -- dots beyond this fraction of the minimap's radius are not drawn
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local RED, EDGE_C = { 0.95, 0.12, 0.12 }, { 0.08, 0.02, 0.02 }   -- route dots: red discs with a dark rim, easy to read on any map

-- A pool of round markers on one surface (the minimap or the world map). Each marker is a dark disc with a smaller colored disc on
-- top, both cut round with a mask, so it keeps a visible rim on light and dark terrain alike.
local function NewPool() return { frame = nil, dots = {}, used = 0, lines = {}, nl = 0 } end
local mini, world = NewPool(), NewPool()

local function Clear(pool)
  for i = 1, pool.used do pool.dots[i].border:Hide(); pool.dots[i].fill:Hide(); pool.dots[i].hi:Hide() end
  pool.used = 0
  for i = 1, pool.nl do pool.lines[i].case:Hide(); pool.lines[i].gold:Hide() end
  pool.nl = 0
  if pool.arrow then pool.arrow:Hide() end
end

-- Adds a marker at (x, y) pixels from the surface's top-left (or centre when centred), size in pixels, fill color, rim color.
local function Mark(pool, centred, x, y, size, c, rim, hi)
  if pool.used >= MAX_DOTS then return end
  pool.used = pool.used + 1
  local d = pool.dots[pool.used]
  if not d then
    d = { border = pool.frame:CreateTexture(nil, "OVERLAY", nil, 1), fill = pool.frame:CreateTexture(nil, "OVERLAY", nil, 2), hi = pool.frame:CreateTexture(nil, "OVERLAY", nil, 3) }
    if pool.frame.CreateMaskTexture then
      for _, tex in pairs(d) do
        tex:SetTexture(WHITE)
        local m = pool.frame:CreateMaskTexture()
        m:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        m:SetAllPoints(tex)
        tex:AddMaskTexture(m)
      end
    end
    pool.dots[pool.used] = d
  end
  local r = rim or EDGE_C
  d.border:SetVertexColor(r[1], r[2], r[3], 1)
  d.fill:SetVertexColor(c[1], c[2], c[3], 1)
  local rimPx = math.max(1, size * 0.2)
  for _, tex in pairs(d) do tex:ClearAllPoints() end
  local anchor = centred and "CENTER" or "TOPLEFT"
  d.border:SetSize(size, size)
  d.border:SetPoint("CENTER", pool.frame, anchor, x, y)
  d.fill:SetSize(size - 2 * rimPx, size - 2 * rimPx)
  d.fill:SetPoint("CENTER", pool.frame, anchor, x, y)
  d.border:Show(); d.fill:Show()
  if hi then   -- a small light spot toward the top left makes the disc read as a raised metal bead
    d.hi:SetVertexColor(hi[1], hi[2], hi[3], 1)
    d.hi:SetSize(size * 0.34, size * 0.34)
    d.hi:SetPoint("CENTER", pool.frame, anchor, x - size * 0.14, y + size * 0.14)
    d.hi:Show()
  else
    d.hi:Hide()
  end
end

-- True while the overlay should be drawing.
local function Enabled()
  local db = ns.db
  return db ~= nil and (db.mk_navMap == true or GetTime() < (ns.navMapUntil or 0))
end

local NEXT_C, END_C, AIM_C = { 0.3, 1, 0.3 }, { 1, 0.8, 0.1 }, { 0.3, 1, 0.3 }
local WHITE_RIM = { 1, 1, 1 }
-- Gold and copper look (styles 1 and 2).
local GOLD, CASE = { 1, 0.82, 0.22 }, { 0.08, 0.05, 0.02 }
local RED_LINE = { 1, 0.15, 0.12 }   -- the way back to your corpse
local BEAD, BEAD_RIM, BEAD_HI = { 0.82, 0.5, 0.18 }, { 0.28, 0.13, 0.04 }, { 1, 0.9, 0.6 }
local DASH, GAP = 7, 5          -- pixels: length of a dash and the gap after it, on the minimap
local BEAD_STEP = 9             -- pixels between beads on the minimap
local MAX_LINES = 220
local GAP_START = 11        -- pixels clear of the player arrow before the trail starts
local ARROW_FILE = "Interface\\AddOns\\CHUD\\media\\icon_next.tga"
local ARROW_SIZE = 26

ns.NavMapStyles = { "Gold dashes", "Copper beads", "Red discs (old)" }
local function Style()
  local s = ns.db and ns.db.nv_mapStyle
  if s == nil and R.DEFAULTS then s = R.DEFAULTS.nv_mapStyle end
  return s or 1
end

-- Calls fn(points, idx, isCorpse) for the routes to draw: the focused quest's (or the tracked waypoint's), and only when there is none the
-- Next Node's. Drawing both made the minimap look as if the way were split in two.
local function EachDrawn(fn)
  -- A ghost sees one line only: the way back to its corpse, in red. Alive, the corpse never shows.
  if UnitIsGhost and UnitIsGhost("player") then
    R.Each(function(_, pts, idx, _, kind)
      if kind == "corpse" and pts[idx + 1] then fn(pts, idx, true) end
    end)
    return
  end
  local any = false
  R.Each(function(_, pts, idx, primary, kind) if primary and kind ~= "corpse" and pts[idx + 1] then any = true end end)
  R.Each(function(_, pts, idx, primary, kind)
    if kind ~= "corpse" and pts[idx + 1] and (primary or not any) then fn(pts, idx, false) end
  end)
end

-- Length and a "point at distance s" function (s must only grow between calls) for a pixel polyline {{x, y}, ...}.
local function Walker(poly)
  local n = #poly
  local cum = { 0 }
  for i = 2, n do cum[i] = cum[i - 1] + sqrt((poly[i][1] - poly[i - 1][1]) ^ 2 + (poly[i][2] - poly[i - 1][2]) ^ 2) end
  local seg = 1
  return cum[n], function(s)
    while seg < n - 1 and cum[seg + 1] < s do seg = seg + 1 end
    local a, b = poly[seg], poly[seg + 1]
    local len = cum[seg + 1] - cum[seg]
    local t = len > 0 and (s - cum[seg]) / len or 0
    if t > 1 then t = 1 end
    return a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t
  end
end

-- One dash: a dark wider line under a gold one, both ending flat.
local function Dash(pool, x0, y0, x1, y1, red)
  if pool.nl >= MAX_LINES then return end
  pool.nl = pool.nl + 1
  local d = pool.lines[pool.nl]
  if not d then
    d = { case = pool.frame:CreateLine(nil, "OVERLAY", nil, 1), gold = pool.frame:CreateLine(nil, "OVERLAY", nil, 2) }
    d.case:SetColorTexture(CASE[1], CASE[2], CASE[3], 0.9); d.case:SetThickness(5)
    d.gold:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1); d.gold:SetThickness(2.5)
    pool.lines[pool.nl] = d
  end
  local c = red and RED_LINE or GOLD
  d.gold:SetColorTexture(c[1], c[2], c[3], 1)
  d.gold:SetThickness(red and 3.5 or 2.5); d.case:SetThickness(red and 6.5 or 5)
  local dx, dy = x1 - x0, y1 - y0
  local len = sqrt(dx * dx + dy * dy)
  local ex, ey = 0, 0
  if len > 0 then ex, ey = dx / len, dy / len end   -- the casing reaches one pixel past each end of the gold
  d.case:ClearAllPoints(); d.gold:ClearAllPoints()
  d.case:SetStartPoint("CENTER", pool.frame, x0 - ex, y0 - ey); d.case:SetEndPoint("CENTER", pool.frame, x1 + ex, y1 + ey)
  d.gold:SetStartPoint("CENTER", pool.frame, x0, y0); d.gold:SetEndPoint("CENTER", pool.frame, x1, y1)
  d.case:Show(); d.gold:Show()
end

-- Draws one frame of the minimap overlay.
local function DrawMini(wx, wy)
  Clear(mini)
  local okR, radius = pcall(C_Minimap.GetViewRadius)
  if not (okR and type(radius) == "number" and radius > 0) then return end
  local facing = 0
  if GetCVar("rotateMinimap") == "1" then facing = GetPlayerFacing() or 0 end
  local cf, sf = cos(facing), sin(facing)
  local square = GetMinimapShape and GetMinimapShape() == "SQUARE"
  local hw, hh = mini.frame:GetWidth() / 2, mini.frame:GetHeight() / 2
  -- A world point to pixels from the minimap's centre (not clipped).
  local function Raw(x, y)
    local east, north = R.Vec(x - wx, y - wy)
    return (east * cf + north * sf) / radius * hw, (-east * sf + north * cf) / radius * hh
  end
  -- Whether a pixel position lies on the minimap's face.
  local function Inside(px, py)
    local u, v = px / hw, py / hh
    if square then return u <= EDGE and u >= -EDGE and v <= EDGE and v >= -EDGE end
    return u * u + v * v <= EDGE * EDGE
  end
  local style = Style()
  EachDrawn(function(pts, idx, corpse)
    if style == 3 then
      -- The earlier look: green dots to the next vertex, red discs along the route, white-rimmed vertices.
      local function Project(x, y)
        local px, py = Raw(x, y)
        if Inside(px, py) then return px, py end
      end
      local nx, ny = pts[idx + 1].x, pts[idx + 1].y
      local len = sqrt((nx - wx) ^ 2 + (ny - wy) ^ 2)
      for s = STEP, len, STEP do
        local x, y = Project(wx + (nx - wx) * s / len, wy + (ny - wy) * s / len)
        if x then Mark(mini, true, x, y, 4, AIM_C, EDGE_C) end
      end
      for i = idx + 1, #pts - 1 do
        local a, b = pts[i], pts[i + 1]
        local seg = sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
        for s = STEP, seg - 1, STEP do
          local x, y = Project(a.x + (b.x - a.x) * s / seg, a.y + (b.y - a.y) * s / seg)
          if x then Mark(mini, true, x, y, 5, RED) end
        end
        local x, y = Project(a.x, a.y)
        if x then
          if i == idx + 1 then Mark(mini, true, x, y, 12, NEXT_C, WHITE_RIM) else Mark(mini, true, x, y, 8, RED, WHITE_RIM) end
        end
      end
      local last = pts[#pts]
      local x, y = Project(last.x, last.y)
      if x then Mark(mini, true, x, y, 12, END_C, EDGE_C) end
      return
    end
    -- Gold dashes or copper beads: the route as one pixel polyline from you along every vertex ahead.
    local poly = { { 0, 0 } }
    for i = idx + 1, #pts do local px, py = Raw(pts[i].x, pts[i].y); poly[#poly + 1] = { px, py } end
    if #poly < 2 then return end
    local total, at = Walker(poly)
    local maxS = math.min(total, 6 * hw)
    if style == 1 then
      for s0 = GAP_START, maxS, DASH + GAP do
        local x0, y0 = at(s0)
        local x1, y1 = at(math.min(s0 + DASH, total))
        if Inside(x0, y0) and Inside(x1, y1) then Dash(mini, x0, y0, x1, y1, corpse) end
      end
    else
      for s = GAP_START + 2, maxS, BEAD_STEP do
        local x, y = at(s)
        if Inside(x, y) then
          if corpse then Mark(mini, true, x, y, 7, RED_LINE, EDGE_C, { 1, 0.7, 0.65 }) else Mark(mini, true, x, y, 6, BEAD, BEAD_RIM, BEAD_HI) end
        end
      end
    end
    local last = poly[#poly]
    if Inside(last[1], last[2]) then
      if corpse then Mark(mini, true, last[1], last[2], 11, RED_LINE, EDGE_C, { 1, 0.7, 0.65 }) else Mark(mini, true, last[1], last[2], 10, GOLD, BEAD_RIM, BEAD_HI) end
    end
    -- The arrow: where the route first leaves the minimap's face, pointing along the route there.
    for i = 1, #poly - 1 do
      local a, b = poly[i], poly[i + 1]
      if Inside(a[1], a[2]) and not Inside(b[1], b[2]) then
        local lo, hi = 0, 1
        for _ = 1, 14 do
          local m = (lo + hi) / 2
          if Inside(a[1] + (b[1] - a[1]) * m, a[2] + (b[2] - a[2]) * m) then lo = m else hi = m end
        end
        local ax, ay = a[1] + (b[1] - a[1]) * lo, a[2] + (b[2] - a[2]) * lo
        if not mini.arrow then
          mini.arrow = mini.top:CreateTexture(nil, "OVERLAY", nil, 7)
          mini.arrow:SetTexture(ARROW_FILE)
          mini.arrow:SetSize(ARROW_SIZE, ARROW_SIZE)
        end
        mini.arrow:ClearAllPoints()
        mini.arrow:SetPoint("CENTER", mini.top, "CENTER", ax, ay)
        if corpse then mini.arrow:SetVertexColor(1, 0.3, 0.25) else mini.arrow:SetVertexColor(1, 1, 1) end
        mini.arrow:SetRotation(atan2(-(b[1] - a[1]), b[2] - a[2]))   -- the art points up; positive turns counter-clockwise
        mini.arrow:Show()
        break
      end
    end
  end)
end

-- Draws one frame of the world map overlay: the same route, placed through the client's own world-to-map conversion.
local function DrawWorld(cont, wx, wy)
  Clear(world)
  local wm = WorldMapFrame
  if not (wm and wm:IsShown() and wm.GetMapID) then return end
  local mapID = wm:GetMapID()
  local canvas = wm.GetCanvas and wm:GetCanvas()
  if not (mapID and canvas) then return end
  local cw, ch = canvas:GetWidth(), canvas:GetHeight()
  local scale = (wm.GetCanvasScale and wm:GetCanvasScale()) or 1
  if not (cw and ch and cw > 0 and scale > 0) then return end
  world.frame:SetFrameLevel(canvas:GetFrameLevel() + 30)
  local function Project(x, y)
    local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, cont, CreateVector2D(x, y), mapID)
    if not (ok and pos) then return nil end
    local u, v = pos:GetXY()
    if not (u and v) or u < 0 or u > 1 or v < 0 or v > 1 then return nil end
    return u * cw, -v * ch
  end
  local px = 1 / scale   -- one screen pixel in canvas units, so markers keep their size while zooming
  local legacy = Style() == 3
  EachDrawn(function(pts, idx, corpse)
    for i = idx + 1, #pts - 1 do
      local a, b = pts[i], pts[i + 1]
      local seg = sqrt((b.x - a.x) ^ 2 + (b.y - a.y) ^ 2)
      for s = WSTEP, seg - 1, WSTEP do
        local x, y = Project(a.x + (b.x - a.x) * s / seg, a.y + (b.y - a.y) * s / seg)
        if x then
          if legacy or corpse then Mark(world, false, x, y, 6 * px, RED_LINE, EDGE_C) else Mark(world, false, x, y, 6 * px, BEAD, BEAD_RIM, BEAD_HI) end
        end
      end
      if legacy then
        local x, y = Project(a.x, a.y)
        if x then
          if i == idx + 1 then Mark(world, false, x, y, 14 * px, NEXT_C, WHITE_RIM) else Mark(world, false, x, y, 10 * px, RED, WHITE_RIM) end
        end
      end
    end
    local last = pts[#pts]
    local x, y = Project(last.x, last.y)
    if x then
      if corpse then Mark(world, false, x, y, 14 * px, RED_LINE, EDGE_C) elseif legacy then Mark(world, false, x, y, 14 * px, END_C, EDGE_C) else Mark(world, false, x, y, 12 * px, GOLD, BEAD_RIM, BEAD_HI) end
    end
  end)
end

-- Creates the world map's overlay frame once the map's canvas exists.
local function EnsureWorld()
  if world.frame or not (WorldMapFrame and WorldMapFrame.GetCanvas) then return end
  local canvas = WorldMapFrame:GetCanvas()
  if not canvas then return end
  world.frame = CreateFrame("Frame", nil, canvas)
  world.frame:SetAllPoints(canvas)
  world.frame:EnableMouse(false)
  world.frame:SetShown(Enabled())
end

-- The game draws the player's arrow inside the minimap itself, which puts it under every frame laid over the minimap, our trail
-- included. While the overlay is on, the game's arrow is swapped for a clear texture and the same arrow is drawn on the top frame.
local CLEAR = "Interface\\AddOns\\CHUD\\media\\clear.tga"
local origPlayerTex
local function PlayerArrow(on, facing)
  if not (Minimap and Minimap.SetPlayerTexture) then return end
  if on then
    if not origPlayerTex then
      local ok, t = false, nil
      if Minimap.GetPlayerTexture then ok, t = pcall(Minimap.GetPlayerTexture, Minimap) end
      origPlayerTex = (ok and t) or "Interface\\Minimap\\MinimapArrow"
      Minimap:SetPlayerTexture(CLEAR)
    end
    if not mini.me then
      mini.me = mini.top:CreateTexture(nil, "OVERLAY", nil, 6)
      mini.me:SetSize(32, 32)
      mini.me:SetPoint("CENTER", mini.top, "CENTER", 0, 0)
    end
    mini.me:SetTexture(origPlayerTex)
    mini.me:SetRotation(facing or 0)
    mini.me:Show()
  else
    if mini.me then mini.me:Hide() end
    if origPlayerTex then Minimap:SetPlayerTexture(origPlayerTex); origPlayerTex = nil end
  end
end

local function Draw()
  EnsureWorld()
  local pm = C_Map.GetBestMapForUnit("player")
  local pos = pm and C_Map.GetPlayerMapPosition(pm, "player")
  local px, py
  if pos then px, py = pos:GetXY() end
  if not (px and py) or (issecretvalue and (issecretvalue(px) or issecretvalue(py))) then Clear(mini); Clear(world); return end
  local cont, wx, wy = R.PlayerWorld(pm, px, py)
  if not cont then Clear(mini); Clear(world); return end
  DrawMini(wx, wy)
  PlayerArrow(true, GetCVar("rotateMinimap") == "1" and 0 or (GetPlayerFacing() or 0))
  if world.frame and world.frame:IsVisible() then DrawWorld(cont, wx, wy) else Clear(world) end
end

local elapsed = 0

-- Shows or hides the overlay to match the setting (called when it changes and by /chud navtest).
function ns.NavMinimapChanged()
  if not mini.frame then
    mini.frame = CreateFrame("Frame", nil, Minimap)
    mini.frame:SetAllPoints(Minimap)
    mini.frame:SetFrameLevel(Minimap:GetFrameLevel() + 6)
    mini.frame:EnableMouse(false)
    mini.top = CreateFrame("Frame", nil, mini.frame)   -- above the game's own minimap pins, for the arrow
    mini.top:SetAllPoints(Minimap)
    mini.top:SetFrameLevel(Minimap:GetFrameLevel() + 40)
    mini.top:EnableMouse(false)
    mini.frame:SetScript("OnUpdate", function(_, dt)
      elapsed = elapsed + dt
      if elapsed < 0.033 then return end   -- about 30 redraws a second, so the overlay keeps up with turning the camera
      elapsed = 0
      if not Enabled() then Clear(mini); Clear(world); PlayerArrow(false); return end
      local ok, err = pcall(Draw)
      if not ok then ns.navMapUntil, ns.db.mk_navMap = 0, false; PlayerArrow(false); print("CHUD: path overlay stopped: " .. tostring(err)) end
    end)
  end
  EnsureWorld()
  mini.frame:SetShown(Enabled())
  if not Enabled() then PlayerArrow(false) end
  if world.frame then world.frame:SetShown(Enabled()) end
  if ns.navMapUntil then C_Timer.After(91, function() if mini.frame then mini.frame:SetShown(Enabled()) end if not Enabled() then PlayerArrow(false) end if world.frame then world.frame:SetShown(Enabled()) end end) end
end

-- Restore the overlay at login when the setting is on.
local login = CreateFrame("Frame")
login:RegisterEvent("PLAYER_LOGIN")
login:SetScript("OnEvent", function() if ns.db and ns.db.mk_navMap then ns.NavMinimapChanged() end end)

-- CHUD navigation tuning menu (hidden: /chud navtune). Every number that shapes how the compass follows a walking route, in one
-- small movable window, applied the moment it changes so you can walk and adjust. Values are saved as ns.db.nv_* (route follower,
-- Nav/Route.lua) and mk_rate / mk_everyFrame (how often the pointer is re-aimed, Markers.lua). "Reset all" restores the defaults.

local _, ns = ...
local R = ns.NavRoute

local format = string.format
local frame

local function Sec(v) return format("%.2f s", v) end
local function Yd(v) return format("%.1f yd", v) end
local function Mult(v) return format("%.1fx", v) end
local function Pct(v) return format("%d%%", v * 100 + 0.5) end
local function Rate(v) return format("%d /s", v) end

local function Build()
  local UI = ns.UI
  local f = CreateFrame("Frame", "CHUDNavTune", UIParent, "BackdropTemplate")
  f:SetSize(600, 670); f:SetPoint("CENTER"); f:SetFrameStrata("DIALOG")
  f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  f:SetBackdropColor(0.05, 0.05, 0.05, 0.95); f:SetBackdropBorderColor(unpack(UI.BORDER))
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSetPoint or f.StopMovingOrSizing)
  f:SetClampedToScreen(true)
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", -2, -2)
  UI.Label(f, "Path Tuning", 16, -12, "GameFontNormalLarge")

  local function Apply() R.Apply() end
  local function Num(key, text, x, y, lo, hi, step, fmt, tip, replan, scale)
    local s = UI.Slider(f, text, x, y, 150, lo, hi, step,
      function() local v = ns.db[key]; if v == nil then v = R.DEFAULTS[key] end return v end,
      function(v) ns.db[key] = v; Apply(); if replan then R.Replan() end end, fmt, true, scale, nil, R.DEFAULTS[key])
    UI.Tip(s, text, tip)
    return s
  end
  local function Tog(key, text, x, y, tip, replan)
    local c = UI.Check(f, text, x, y,
      function() local v = ns.db[key]; if v == nil then v = R.DEFAULTS[key] end return v == true or (v == nil and R.DEFAULTS[key] ~= false) end,
      function(v) ns.db[key] = v; Apply(); if replan then R.Replan() end end)
    UI.Tip(c, text, tip)
    return c
  end

  local L, Rr = 16, 316
  UI.Header(f, "Compass smoothing", L, -40, 270)
  Tog("nv_smoothOn", "Smoothing on", L, -70, "Off shows the raw aim every update: the compass jumps whenever the aim does. On eases the shown bearing toward the aim as an exponential average.")
  Num("nv_smooth", "Smoothing time", L, -98, 0.02, 1.5, 0.02, Sec,
    "Time constant of the average. Larger is smoother and lags more; the bearing closes about two thirds of the gap to the aim in this long.")
  Num("nv_nearMult", "Stronger near a node", L, -152, 0.2, 6, 0.1, Mult,
    "As the next route vertex gets close, the smoothing time rises to this multiple of Smoothing time. 1x is no change. Higher calms the sideways swing as you reach a node.")
  Num("nv_nearRange", "Near-node range", L, -206, 5, 80, 1, Yd,
    "How many yards from the next vertex the strengthening begins. It builds up smoothly from nothing at this distance to the full multiple at the vertex.")

  UI.Header(f, "Following the route", Rr, -40, 270)
  Num("nv_ahead", "Aim ahead", Rr, -70, 0, 30, 0.5, Yd,
    "Yards along the route, from the nearest point, that the compass aims at. Short stays on the line, longer turns into a bend earlier.")
  Num("nv_reach", "Vertex reached at", Rr, -124, 2, 30, 1, Yd,
    "A route vertex counts as reached inside this many yards, and the aim moves on to the next. Smaller keeps the compass on a corner longer.")
  Num("nv_offRoute", "Replan beyond", Rr, -178, 8, 80, 1, Yd,
    "Farther than this from every part of the route and the route is planned again from where you stand.")
  Num("nv_minGap", "Replan spacing", Rr, -232, 1, 15, 1, function(v) return format("%d s", v) end,
    "Fewest seconds between two plans for the same goal.")

  UI.Header(f, "Route shape", L, -290, 270)
  Tog("nv_shortcut", "Straighten route", L + 150, -320, "On by default. The engine pulls its line taut only where that is no slower by its own pace model, so open ground still comes out as 8-yard steps along the grid. With this on, a straight stretch between two route points replaces the steps between them when it stands on walkable ground the whole way (checked every 2 yd, ground within 5 yd of the line's height, and the walk replaced no more than 25% longer than the straight line). Applies to the next plan.", true)
  Tog("nv_tidyOn", "Simplify route", L, -320, "On by default. Merges small zigzags, moving the line up to the tolerance away from the engine's own line, which the engine checked against the walkable grid. The merge is not checked against walls. Applies to the next plan.", true)
  Num("nv_tidyDev", "Simplify tolerance", L, -348, 0.5, 8, 0.5, Yd,
    "How far the simplified route may stray from the searched one. Larger gives straighter, longer stretches.", true)
  Num("nv_curve", "Curve amount", L, -402, 0, 1, 0.05, Pct,
    "Rounds the corners with extra points on a smooth curve. Those points are not checked against walls, so keep the stray limit small. 0% is the engine's straight lines.", true, 100)
  Num("nv_curveStep", "Point spacing", L, -456, 1, 16, 1, Yd,
    "Yards between the added curve points. Smaller is a smoother line with more points. Performance is not a limit here.", true)
  Num("nv_curveMax", "Curve stray limit", L, -510, 0.5, 8, 0.5, Yd,
    "No added point may sit farther than this from the straight stretch, so rounding a corner cannot cut across a wall.", true)

  UI.Header(f, "Pointer and display", Rr, -290, 270)
  Num("mk_rate", "Update rate", Rr, -320, 4, 60, 2, Rate,
    "How many times per second the pointer and close icons are re-aimed while you move. 30 or 60 match a screen; higher costs a little more CPU.")
  Tog("mk_everyFrame", "Update every frame", Rr, -374, "Re-aims on every rendered frame, whatever Update rate says. Smoothest possible; the smoothing time keeps it the same speed at any frame rate.")
  local c1 = UI.Check(f, "Path guidance", Rr + 0, -400, function() return ns.db.mk_nav ~= false end, function(v) ns.db.mk_nav = v end)
  UI.Tip(c1, "Path Guidance", "Follow walking routes. Off points straight at the goal.")
  local c2 = UI.Check(f, "Path on minimap and world map", Rr, -426, function() return ns.db.mk_navMap == true end,
    function(v) ns.db.mk_navMap = v; if ns.NavMinimapChanged then ns.NavMinimapChanged() end end)
  UI.Tip(c2, "Path overlay", "Draws the route on the minimap and the world map: the focused quest's, or the Next Node's when no quest is focused. The button beside it cycles the look: gold dashes, copper beads, the old red discs.")
  local styleBtn
  local function StyleText() return "Map path: " .. (ns.NavMapStyles[ns.db.nv_mapStyle or R.DEFAULTS.nv_mapStyle] or "?") end
  styleBtn = UI.Button(f, StyleText(), Rr + 170, -398, 100, function()
    local n = (ns.db.nv_mapStyle or R.DEFAULTS.nv_mapStyle) % #ns.NavMapStyles + 1
    ns.db.nv_mapStyle = n
    if styleBtn.SetText then styleBtn:SetText(StyleText()) end
  end)
  local c3 = UI.Check(f, "Prefer roads", Rr, -452, function() return ns.db.followRoads ~= false end, function(v) ns.db.followRoads = v; R.Replan() end)
  UI.Tip(c3, "Prefer roads", "Routes favor roads where there are any. Applies to the next plan.")
  local rd = UI.Slider(f, "Road detour", Rr, -480, 150, 0, 200, 5,
    function() return ns.db.roadDetour or 50 end, function(v) ns.db.roadDetour = v; R.Replan() end,
    function(v) return format("%d%%", v) end, true, nil, nil, 50)
  UI.Tip(rd, "Road detour", "How much longer than the shortest way a road route may be, in percent. Applies to the next plan.")

  Num("nv_spawnReach", "Goal floor reach", Rr, -538, 0, 30, 1, Yd,
    "A goal inside a city or building can sit over or under another walkable floor, and the route would end on the cheapest one (often the ground under the street). If a known quest or NPC spawn with a recorded floor is within this many yards of the goal, the route ends on that floor. 0 turns it off. ShortestPathForever uses 8.", true)

  UI.Button(f, "Replan now", L, -590, 120, function() R.Replan() end)
  UI.Button(f, "Reset all", L + 130, -590, 120, function()
    for k in pairs(R.DEFAULTS) do ns.db[k] = nil end
    ns.db.mk_rate, ns.db.mk_everyFrame = 40, true
    R.Apply(); R.Replan(); ns.RefreshSettings()
    f:Hide(); f:Show()
  end)
  UI.Label(f, "Changes apply at once and are saved.", L, -628, "GameFontHighlightSmall")
  f:Hide()
  return f
end

-- /chud navtune: shows or hides the window.
function ns.NavTune()
  if not (ns.UI and ns.UI.Slider and ns.db) then print("CHUD: the settings are not ready yet."); return end
  if not frame then frame = Build() end
  R.Apply()
  frame:SetShown(not frame:IsShown())
  if frame:IsShown() and ns.RefreshSettings then ns.RefreshSettings() end
end

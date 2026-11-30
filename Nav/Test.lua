-- CHUD navigation self-test: /chud navtest. Plans real walking routes from where you stand to three places in Elwynn Forest and
-- Westfall, prints what it found with the result to expect, and puts one fake quest marker on the compass for 90 seconds so the
-- route aiming can be seen. It changes no setting and does not touch your quests or map waypoint.

local _, ns = ...
local R = ns.NavRoute
local Nav = ns.Nav

local sqrt, floor, deg = math.sqrt, math.floor, math.deg
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

-- Known places on Eastern Kingdoms (continent 0), in world coordinates (x north, y west).
local PLACES = {
  { "Goldshire", -9464, 62 },
  { "Northshire Abbey", -8949, -133 },
  { "Sentinel Hill", -10513, 1032 },
}
local MARKER_SECONDS = 90
local PLAN_LIMIT = 8   -- seconds a plan may take before the test calls it too slow

-- Prints one line of the report.
local lines, pending, onDone, quiet = {}, false, nil, false
local function say(fmt, ...)
  local text = format(fmt, ...)
  lines[#lines + 1] = (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  print("|cff66ccffCHUD navtest:|r " .. text)
end
-- Hands the finished report to the /chud debug log (when that exists) and calls whoever asked for the test.
local function finish()
  pending = false
  if ns.LogAdd then ns.LogAdd("navtest", lines) end
  local cb = onDone; onDone = nil
  if cb then cb() end
end

-- Compass heading in degrees (0 = north, clockwise) of a world offset, through the frame Route.lua has settled on.
local function heading(dx, dy)
  local east, north = R.Vec(dx, dy)
  return deg(atan2(east, north)) % 360
end

-- The point `ahead` yards along a route from its start (the same 30-yard lookahead the compass uses).
local function lookahead(points, ahead)
  local need, cx, cy = ahead, points[1].x, points[1].y
  for i = 2, #points do
    local seg = sqrt((points[i].x - cx) ^ 2 + (points[i].y - cy) ^ 2)
    if seg >= need and seg > 0 then
      local k = need / seg
      return cx + (points[i].x - cx) * k, cy + (points[i].y - cy) * k
    end
    need = need - seg
    cx, cy = points[i].x, points[i].y
  end
  return cx, cy
end

-- Length of a route drawn through its points, in yards.
local function length(points)
  local len = 0
  for i = 2, #points do len = len + sqrt((points[i].x - points[i - 1].x) ^ 2 + (points[i].y - points[i - 1].y) ^ 2) end
  return len
end

-- Shows a fake quest marker at a world point for MARKER_SECONDS, then removes it. Returns false when the game cannot place it.
local function ShowMarker(label, x, y)
  local uiMap, pos = C_Map.GetMapPosFromWorldPos(0, CreateVector2D(x, y))
  if not (uiMap and pos) then return false end
  local mx, my = pos:GetXY()
  local t = { kind = "tracked", primary = true, mapID = uiMap, x = mx, y = my, key = "navtest", label = "Test: " .. label,
    sub = "Fake marker from /chud navtest" }
  ns.navTestT = t
  ns.navMapUntil = GetTime() + MARKER_SECONDS
  if ns.NavMinimapChanged then ns.NavMinimapChanged() end
  ns.MarkersChanged()
  C_Timer.After(MARKER_SECONDS, function()
    if ns.navTestT == t then ns.navTestT = nil; ns.MarkersChanged() end
  end)
  return true
end

-- Runs the test. Output is a handful of chat lines; the compass marker stays up for MARKER_SECONDS.
local function Run()
  local pm = C_Map.GetBestMapForUnit("player")
  local pos = pm and C_Map.GetPlayerMapPosition(pm, "player")
  local px, py
  if pos then px, py = pos:GetXY() end
  if not (px and py) or (issecretvalue and (issecretvalue(px) or issecretvalue(py))) then
    say("FAIL: the game did not give your position (are you in combat or an instance?). Try again outside.")
    return
  end
  local cont, wx, wy = R.World(pm, px, py)
  say("You are at world %.0f, %.0f on continent %s. Path Guidance is %s.", wx or 0, wy or 0, tostring(cont), R.On() and "on" or "OFF")
  if not R.On() then say("FAIL: tick Path Guidance in the Experiments panel (marker menu, bottom left) first."); return end
  if cont ~= 0 then say("This test uses places in Eastern Kingdoms. Stand in Stormwind or Elwynn and run it again."); return end
  if not R.HasData(cont) then say("FAIL: no walking data is loaded for this continent. The Nav folder is missing or did not load."); return end
  say("Expect for each place: a walking distance equal to or a bit above the straight line (about 1.0x to 1.5x), a route found within a second or two.")

  local from = R.Here(cont, wx, wy)
  say("Start: %s, %s.", from.z and format("floor height %.0f known", from.z) or "floor height not known yet (the search tries every surface here)", from.band and format("height band %.0f to %.0f", from.band.lo, from.band.hi) or "no range-check band")
  local started = GetTime()
  pending = true
  local waiting, passed, total = #PLACES, 0, 0
  local single = {}   -- walking cost per place from the single-route search, to compare with the batch search
  local straight = {}

  -- Counts a check and prints it.
  local function check(ok, text)
    total = total + 1
    if ok then passed = passed + 1 end
    say("%s %s", ok and "|cff44ff44PASS|r" or "|cffff4444FAIL|r", text)
  end

  -- Called once every route is in: prices all places in one batch (what the Next Node does) and prints the verdict.
  local function Batch()
    local targets = {}
    for i, p in ipairs(PLACES) do targets[i] = { x = p[2], y = p[3] } end
    Nav.FindMany(0, from, targets, function(costs)
      local byWalk, byLine = 1, 1
      for i = 1, #PLACES do
        local c = costs and costs[i]
        if type(c) == "number" and single[i] then
          check(math.abs(c - single[i]) <= 0.05 * single[i] + 5, format("%s: batch search says %.0f yd, single route says %.0f yd (should agree within 5%%)", PLACES[i][1], c, single[i]))
        else
          check(false, format("%s: batch search gave no cost", PLACES[i][1]))
        end
        if type(c) == "number" and type(costs[byWalk]) == "number" and c < costs[byWalk] then byWalk = i end
        if straight[i] < straight[byLine] then byLine = i end
      end
      say("Nearest by straight line: %s. Nearest by walking: %s. (They differ only when terrain makes the straight-line one a longer walk.)", PLACES[byLine][1], PLACES[byWalk][1])
      say("Result: %d of %d checks passed.", passed, total)
      if quiet then
        say("(fake compass marker skipped: this run came from /chud debug)")
      elseif ShowMarker("Goldshire", PLACES[1][2], PLACES[1][3]) then
        say("Minimap: the route is drawn on your minimap for the same time: cyan dots are the path, white dots its vertices, the big green dot the vertex the compass aims at, a green dotted line from you to it, and a red dot the end.")
        say("Compass: a quest marker named \"Test: Goldshire\" is on the bar for %d seconds. Walk and watch it:", MARKER_SECONDS)
        say("  - Its distance should read the WALKING yards (hover it: it also shows the straight-line distance). It should be at least the straight distance.")
        say("  - Its bearing follows the route, so it can differ from the straight direction near walls and buildings, and should settle on Goldshire as you leave the city.")
        say("  - It keeps following the route all the way to the goal, easing smoothly with no jump at any distance. Run /chud debug afterwards: frame should say \"confirmed against the map\".")
      else
        say("Could not place the fake marker on the compass (the game gave no map position for Goldshire).")
      end
      finish()
    end, false, false, nil, ns.NavHazards.Get())
  end

  for i, p in ipairs(PLACES) do
    straight[i] = sqrt((p[2] - wx) ^ 2 + (p[3] - wy) ^ 2)
    Nav.Find(0, from, { x = p[2], y = p[3] }, function(points, cost)
      local took = GetTime() - started
      if points and #points >= 2 then
        local len = length(points)
        local ax, ay = lookahead(points, 30)
        single[i] = tonumber(cost)
        say("%s: straight line %.0f yd, walking %.0f yd (%.2fx), %d route points, first heading %.0f degrees (straight would be %.0f).",
          p[1], straight[i], len, len / math.max(straight[i], 1), #points, heading(ax - wx, ay - wy), heading(p[2] - wx, p[3] - wy))
        check(len >= straight[i] * 0.98, format("%s: walking distance is not shorter than the straight line", p[1]))
        check(len <= straight[i] * 3, format("%s: walking distance is under 3x the straight line", p[1]))
        check(took <= PLAN_LIMIT, format("%s: route found in %.1f s (limit %d s)", p[1], took, PLAN_LIMIT))
      else
        check(false, format("%s: no route found (%s). From inside a building or off the map this can happen; move to a street and retry.", p[1], tostring(cost)))
      end
      waiting = waiting - 1
      if waiting == 0 then Batch() end
    end, false, ns.NavHazards.Get(), true)
  end
end

-- /chud navtest. From /chud debug it is called with quiet = true (no fake marker) and a callback for when the report is complete.
function ns.NavTest(isQuiet, done)
  lines, quiet, onDone, pending = {}, isQuiet and true or false, done, false
  local ok, err = pcall(Run)
  if not ok then say("error: %s", tostring(err)) end
  if not pending then finish() end   -- stopped before any search started
  if pending then
    C_Timer.After(15, function() if pending then say("FAIL: no answer from the search within 15 s"); finish() end end)
  end
end

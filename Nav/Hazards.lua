-- CHUD navigation: the walking-cost profile the search is given. Derived from ShortestPathForever's
-- Journey/Hazards.lua (cjber, GPL-3.0-or-later); see NOTICE.md and docs/PATHING_PORT.md.
--
-- What it does: "Follow roads". A yard off the roads costs `roadFactor` times a yard on one (SPF's default detour of 50%
-- makes that 1.5), so routes follow streets, bridges and trails instead of cutting across open ground and through
-- building lots. The search's displayed cost stays real yards; only the choice of route is weighted.
-- Not ported yet: SPF's avoidance of high-level zones and of the other faction's towns. Those hooks (Point, Charged,
-- Near, Chord, ConnectorWalk) answer "nothing to avoid", which is what the search expects from a profile without them.
local _, ns = ...

local H = {}
ns.NavHazards = H

local ROAD_DETOUR_MAX = 200
local profile

local function none() return false end
local function one() return 1 end

-- The profile for the current settings. ns.db.followRoads (default on) and ns.db.roadDetour (percent, default 50).
function H.Get()
  local db = ns.db or {}
  local on = db.followRoads ~= false
  local detour = db.roadDetour
  if type(detour) ~= "number" or detour ~= detour then detour = 50 end
  local factor = on and (1 + math.max(0, math.min(ROAD_DETOUR_MAX, detour)) / 100) or nil
  if profile and profile.roadFactor == factor then return profile end
  profile = {
    key = "chud" .. (factor and (":roads:" .. factor) or ""),
    Point = one, Charged = none, Near = none, Chord = one, Segment = one,
    Direct = one, TransportNear = none, ConnectorWalk = none,
    roads = factor and true or nil,
    roadFactor = factor,
    zones = {}, cities = {}, towns = {},
  }
  return profile
end

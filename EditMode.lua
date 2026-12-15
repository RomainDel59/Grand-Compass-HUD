-- Blizzard Edit Mode support: while the game's Edit Mode is open, the bar gets the same blue box as the game's own elements.
-- Click it to select it (yellow), drag it to move it. The new position is saved like a drag with the bar unlocked.
-- Only post-hooks on Blizzard's frames are used. Blizzard functions are never called from here, so nothing of Grand Compass HUD's runs inside
-- the game's protected Edit Mode code and nothing is tainted.
local _, ns = ...

local selection

-- Builds the selection box on the bar once, from the game's own template so it looks like the other boxes. Returns it, or nil
-- when the template is missing (a client without it simply gets no box).
local function Build()
  if selection then return selection end
  local ok, f = pcall(CreateFrame, "Frame", nil, ns.root, "EditModeSystemSelectionTemplate")
  if not ok or not f then return nil end
  f.parent = ns.root
  f.system = { GetSystemName = function() return "Grand Compass HUD" end }   -- the template needs a system name for its label
  f:SetAllPoints(ns.root)
  f:Hide()
  f:SetScript("OnMouseDown", function(self)
    self:ShowSelected(true)
  end)
  f:SetScript("OnDragStart", function() ns.root:StartMoving() end)
  f:SetScript("OnDragStop", function()
    local drop = ns.root:GetScript("OnDragStop")   -- the bar's own drop handler stops the move and saves db.x and db.y
    if drop then drop(ns.root) end
  end)
  selection = f
  return f
end

-- Shows the blue (unselected) box while Edit Mode is open.
local function Enter()
  local f = Build()
  if f then f:ShowHighlighted() end
end

-- Hides the box when Edit Mode closes.
local function Leave()
  if selection then selection:Hide(); selection.isSelected = false end
end

-- Hooks Edit Mode's show and hide, and turns the box blue again whenever the game selects one of its own elements.
local function Hook()
  local m = _G.EditModeManagerFrame
  if not m or ns.editModeHooked then return end
  ns.editModeHooked = true
  m:HookScript("OnShow", Enter)
  m:HookScript("OnHide", Leave)
  hooksecurefunc(m, "SelectSystem", function() if selection and selection:IsShown() then selection:ShowHighlighted() end end)
  if m:IsShown() then Enter() end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(_, event, name)
  if event == "ADDON_LOADED" and name ~= "Blizzard_EditMode" then return end
  if ns.root and pcall(Hook) and ns.editModeHooked then ev:UnregisterAllEvents() end
end)

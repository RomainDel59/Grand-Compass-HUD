local ADDON, ns = ...
local L = ns.L

local refreshers = {}
-- Re-reads every control from the saved settings. An error in one control is reported but does not stop the rest.
local function Refresh()
  for _, f in ipairs(refreshers) do
    local ok, err = pcall(f)
    if not ok then geterrorhandler()(err) end   -- report it, but keep refreshing the rest
  end
end
ns.RefreshSettings = Refresh

local BORDER = { 0.6, 0.5, 0.3, 1 }
local RULE = { 0.55, 0.42, 0.24, 0.8 }

-- Widgets ----------------------------------------------------------------------
local function Label(parent, text, x, y, template)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
  fs:SetPoint("TOPLEFT", x, y); fs:SetText(text); fs:SetJustifyH("LEFT")
  return fs
end

-- A section heading with a thin rule under it.
local function Header(parent, text, x, y, w)
  Label(parent, text, x, y, "GameFontNormalLarge")
  local line = parent:CreateTexture(nil, "ARTWORK")
  line:SetPoint("TOPLEFT", x, y - 22); line:SetSize(w, 1); line:SetColorTexture(unpack(RULE))
end

-- A checkbox with a label. get and set read and write the setting; Dim(true) greys it out.
local function Check(parent, text, x, y, get, set)
  local b = CreateFrame("CheckButton", nil, parent)
  b:SetSize(18, 18); b:SetPoint("TOPLEFT", x + 2, y - 2)
  local border = b:CreateTexture(nil, "BACKGROUND", nil, -1)
  border:SetPoint("TOPLEFT", -1, 1); border:SetPoint("BOTTOMRIGHT", 1, -1); border:SetColorTexture(unpack(BORDER))
  local bg = b:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.08, 0.08, 0.08, 1)
  b:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
  b:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight", "ADD")
  local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  fs:SetPoint("LEFT", b, "RIGHT", 6, 0); fs:SetText(text)
  b.label = fs
  b:SetHitRectInsets(0, -(fs:GetStringWidth() + 6), 0, 0)   -- hovering or clicking the label counts too
  b:SetScript("OnClick", function(self) set(self:GetChecked() and true or false); Refresh() end)
  refreshers[#refreshers + 1] = function() b:SetChecked(get()) end
  b.Dim = function(off)   -- grey out and block clicks (used for options that need something else enabled)
    b:SetEnabled(not off)
    local v = off and 0.45 or 1
    fs:SetTextColor(v, v, v)
  end
  return b
end

-- A standard button.
local function Button(parent, text, x, y, w, fn)
  local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  btn:SetSize(w, 24); btn:SetPoint("TOPLEFT", x, y); btn:SetText(text)
  btn:SetScript("OnClick", fn)
  return btn
end

-- Plain hover tooltip for a control: a white title and a wrapped grey explanation.
local function HoverTip(w, title, body, anchor)
  w:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, anchor or "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 1, 1)
    GameTooltip:AddLine(body, 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
  end)
  w:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Shared with the setup tour.
ns.UI = { Label = Label, Header = Header, Check = Check, Button = Button, Tip = HoverTip, BORDER = BORDER, RULE = RULE }

-- Slider with optional title above it. When `editable`, the value sits in a box: click the box,
-- type a number and press Enter. `scale` is 100 for percent sliders (typed 55 = 0.55).
-- `maxFn` lets the slider's upper bound follow something dynamic (e.g. the screen width).
-- The idle value is a plain FontString (reliable to render); an EditBox only appears while typing.
local function Slider(parent, text, x, y, width, minv, maxv, step, get, set, fmt, editable, scale, maxFn, default)
  scale = scale or 1
  local title = text and Label(parent, text, x, y, "GameFontNormal")
  local s = CreateFrame("Slider", nil, parent)
  s:SetOrientation("HORIZONTAL"); s:SetSize(width, 14)
  s:SetPoint("TOPLEFT", x, text and (y - 20) or y)
  local track = s:CreateTexture(nil, "BACKGROUND")
  track:SetPoint("LEFT"); track:SetPoint("RIGHT"); track:SetHeight(4); track:SetColorTexture(0.25, 0.25, 0.25, 1)
  s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
  s:GetThumbTexture():SetSize(14, 22)
  s:SetMinMaxValues(minv, maxFn and maxFn() or maxv); s:SetValueStep(step); s:SetObeyStepOnDrag(true)

  local val, box, edit, setBorder
  if editable then
    box = CreateFrame("Button", nil, parent)
    box:SetSize(50, 20); box:SetPoint("LEFT", s, "RIGHT", 8, 0)
    local border = box:CreateTexture(nil, "BACKGROUND", nil, -1)
    border:SetPoint("TOPLEFT", -1, 1); border:SetPoint("BOTTOMRIGHT", 1, -1)
    local fill = box:CreateTexture(nil, "BACKGROUND"); fill:SetAllPoints(); fill:SetColorTexture(0.08, 0.08, 0.08, 1)
    setBorder = function(c) border:SetColorTexture(c[1], c[2], c[3], c[4]) end
    setBorder(BORDER)
    val = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    val:SetPoint("CENTER")

    edit = CreateFrame("EditBox", nil, box)
    edit:SetAllPoints(box); edit:SetAutoFocus(false); edit:SetFontObject("GameFontHighlightSmall")
    edit:SetJustifyH("CENTER"); edit:SetMaxLetters(8); edit:Hide()
    local ef = edit:CreateTexture(nil, "BACKGROUND"); ef:SetAllPoints(); ef:SetColorTexture(0.12, 0.12, 0.12, 1)

    box:SetScript("OnEnter", function(self)
      setBorder({ 1, 0.82, 0, 1 })
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(L["Click To Type A Value"], 1, 1, 1)
      if default ~= nil then GameTooltip:AddLine(format(L["Default: %s"], fmt(default)), 0.7, 0.7, 0.7) end
      GameTooltip:Show()
    end)
    box:SetScript("OnLeave", function()
      if not edit:IsShown() then setBorder(BORDER) end
      GameTooltip:Hide()
    end)
  else
    val = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    val:SetPoint("LEFT", s, "RIGHT", 8, 0)
  end

  local function show() val:SetText(fmt(get())) end
  local refreshing = false
  s:SetScript("OnValueChanged", function(_, v)
    val:SetText(fmt(v))
    if refreshing then return end
    set(v)
  end)

  if editable then
    box:SetScript("OnClick", function()
      val:Hide()
      edit:SetText(format("%d", scale == 100 and (get() * 100 + 0.5) or get()))
      edit:Show(); edit:SetFocus(); edit:HighlightText()
      setBorder({ 1, 0.82, 0, 1 })
    end)
    edit:SetScript("OnEnterPressed", function(self)
      local n = tonumber((self:GetText() or ""):match("[%d%.]+"))
      if n then
        local lo, hi = s:GetMinMaxValues()
        n = n / scale
        n = math.max(lo, math.min(hi, floor(n / step + 0.5) * step))   -- clamp, then snap to step
        s:SetValue(n)                                                   -- fires OnValueChanged -> set()
      end
      self:ClearFocus()
    end)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEditFocusLost", function(self)
      self:Hide(); val:Show(); show(); setBorder(BORDER)
    end)
  end
  show()
  refreshers[#refreshers + 1] = function()
    refreshing = true
    if maxFn then s:SetMinMaxValues(minv, maxFn()) end
    s:SetValue(get()); show()
    refreshing = false
  end
  s.Dim = function(off)   -- grey out and block input
    local a = off and 0.4 or 1
    s:SetAlpha(a); s:EnableMouse(not off)
    if title then title:SetAlpha(a) end
    if box then box:SetAlpha(a); box:EnableMouse(not off) else val:SetAlpha(a) end
  end
  return s
end

-- Value formatters for sliders: a whole number, pixels and a percent.
ns.UI.Slider = Slider
local function Plain(v) return format("%d", v) end
local function Px(v) return format("%.1f px", v) end
local function Pct(v) return format("%d%%", v * 100 + 0.5) end

-- What each color setting colors, shown when you hover its swatch.
local COLOR_TIPS = {
  bgSolid = L["The flat plate behind the bar. Used when the background is Solid."],
  bgCenter = L["The color in the middle of the background. Used when the background is Gradient."],
  bgEdge = L["The color at the left and right ends of the background. Used when the background is Gradient."],
  textColor = L["The color of the number labels and other text on the bar."],
  cardinalColor = L["The color of the E, S and W letters."],
  northColor = L["The color of the N letter."],
  tickColor = L["The color of the tick marks."],
  markerColor = L["The color of the center marker."],
  degreeColor = L["The color of the degree readout."],
  xpColor = L["The color of the XP fill."],
  edgeColor = L["The color of the thin lines along the top and bottom edges of the bar."],
}
-- Color swatch + label + opacity slider on one row.
local function ColorRow(parent, text, key, x, y, noAlpha)
  local sw = CreateFrame("Button", nil, parent)
  sw:SetSize(18, 18); sw:SetPoint("TOPLEFT", x + 2, y - 2)   -- same size and inset as the checkboxes
  local border = sw:CreateTexture(nil, "BACKGROUND"); border:SetPoint("TOPLEFT", -1, 1); border:SetPoint("BOTTOMRIGHT", 1, -1)
  border:SetColorTexture(unpack(BORDER))
  local tex = sw:CreateTexture(nil, "ARTWORK"); tex:SetAllPoints()
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  fs:SetPoint("LEFT", sw, "RIGHT", 8, 0); fs:SetWidth(108); fs:SetJustifyH("LEFT"); fs:SetText(text)
  if COLOR_TIPS[key] then HoverTip(sw, text, COLOR_TIPS[key] .. " " .. L["Click to pick a color; the slider sets its opacity."]) end
  sw:SetScript("OnClick", function()
    local c = ns.db[key]
    local prev = { c[1], c[2], c[3] }
    -- The marker menu sits in FULLSCREEN_DIALOG; lift the picker above it so it can be clicked.
    ColorPickerFrame:SetFrameStrata("FULLSCREEN_DIALOG"); ColorPickerFrame:SetToplevel(true); ColorPickerFrame:Raise()
    ColorPickerFrame:SetupColorPickerAndShow({
      r = c[1], g = c[2], b = c[3], hasOpacity = false,
      swatchFunc = function() c[1], c[2], c[3] = ColorPickerFrame:GetColorRGB(); Refresh(); ns.Apply(); if ns.TipColorsChanged then ns.TipColorsChanged() end end,
      cancelFunc = function() c[1], c[2], c[3] = prev[1], prev[2], prev[3]; Refresh(); ns.Apply(); if ns.TipColorsChanged then ns.TipColorsChanged() end end,
    })
  end)
  refreshers[#refreshers + 1] = function() local c = ns.db[key]; tex:SetColorTexture(c[1], c[2], c[3], 1) end
  local op = noAlpha and { Dim = function() end } or Slider(parent, nil, x + 144, y - 4, 44, 0, 1, 0.05,
    function() return ns.db[key][4] end,
    function(v) ns.db[key][4] = v; ns.Apply() end, Pct, false)
  if not noAlpha and COLOR_TIPS[key] then HoverTip(op, format(L["%s Opacity"], text), L["How solid this color is. 100% is fully opaque, 0% hides it."]) end
  sw.Dim = function(off)   -- locked while Daylight controls the colors
    sw:SetEnabled(not off); sw:SetAlpha(off and 0.4 or 1)
    local v = off and 0.45 or 1
    fs:SetTextColor(v, v, v)
    op.Dim(off)
  end
  return sw
end

-- Font dropdown -----------------------------------------------------------------
-- WoW cannot enumerate font files, so the list is the stock fonts plus whatever other
-- addons registered with LibSharedMedia. Each entry previews in its own typeface.
local fontTest
-- Every font the game offers, for the font picker.
local function FontList()
  local list, seen = {}, {}
  fontTest = fontTest or UIParent:CreateFontString(nil, "OVERLAY")
  local function add(name, path)
    if not name or not path or path == "" then return end
    local key = path:lower()
    if seen[key] then return end
    local ok = pcall(function() return fontTest:SetFont(path, 12, "") end)
    if not ok or fontTest:SetFont(path, 12, "") == false then return end   -- skip unusable files
    seen[key] = true
    list[#list + 1] = { name = name, path = path }
  end
  add("Default (Game Font)", STANDARD_TEXT_FONT)
  add("Friz Quadrata", "Fonts\\FRIZQT__.TTF")
  add("Arial Narrow", "Fonts\\ARIALN.TTF")
  add("Morpheus", "Fonts\\MORPHEUS.ttf")
  local LSM = LibStub and LibStub("LibSharedMedia-3.0", true)
  if LSM then
    for _, n in ipairs(LSM:List("font")) do add(n, LSM:Fetch("font", n)) end
  end
  return list
end

-- A font picker with a scrolling list that previews each font.
local function FontDropdown(parent, x, y, width)
  Label(parent, L["Font"], x, y, "GameFontNormal")
  local btn = CreateFrame("Button", nil, parent)
  HoverTip(btn, L["Font"], L["The font for the text on the bar and in the XP tooltip. The list holds the game's own fonts plus any that other addons register with LibSharedMedia."])
  btn:SetSize(width, 24); btn:SetPoint("TOPLEFT", x, y - 20)
  local border = btn:CreateTexture(nil, "BACKGROUND", nil, -1)
  border:SetPoint("TOPLEFT", -1, 1); border:SetPoint("BOTTOMRIGHT", 1, -1); border:SetColorTexture(unpack(BORDER))
  local bg = btn:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.08, 0.08, 0.08, 1)
  btn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
  local arrow = btn:CreateTexture(nil, "ARTWORK")
  arrow:SetSize(18, 18); arrow:SetPoint("RIGHT", -3, 0)
  arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
  local text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  text:SetPoint("LEFT", 8, 0); text:SetPoint("RIGHT", arrow, "LEFT", -2, 0); text:SetJustifyH("LEFT")

  -- Popup list: scrollable, lives above the settings window, closes on outside click / Esc.
  local ROW = 22
  local popup = CreateFrame("Frame", "GCHFontPopup", UIParent)
  popup:SetSize(width, 300); popup:SetFrameStrata("FULLSCREEN_DIALOG"); popup:SetClampedToScreen(true)
  popup:Hide()
  local pb = popup:CreateTexture(nil, "BACKGROUND", nil, -1)
  pb:SetPoint("TOPLEFT", -1, 1); pb:SetPoint("BOTTOMRIGHT", 1, -1); pb:SetColorTexture(unpack(BORDER))
  local pg = popup:CreateTexture(nil, "BACKGROUND"); pg:SetAllPoints(); pg:SetColorTexture(0.06, 0.06, 0.07, 0.98)
  tinsert(UISpecialFrames, "GCHFontPopup")
  local scroll = CreateFrame("ScrollFrame", nil, popup, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 4, -4); scroll:SetPoint("BOTTOMRIGHT", -26, 4)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(width - 32, 10); scroll:SetScrollChild(child)

  local catcher = CreateFrame("Frame", nil, UIParent)
  catcher:SetAllPoints(UIParent); catcher:SetFrameStrata("FULLSCREEN"); catcher:EnableMouse(true); catcher:Hide()
  catcher:SetScript("OnMouseDown", function() popup:Hide() end)
  popup:SetScript("OnShow", function() catcher:Show() end)
  popup:SetScript("OnHide", function() catcher:Hide() end)

  local rows = {}
  local function Populate()
    local list = FontList()
    child:SetHeight(math.max(#list * ROW, 10))
    for i, f in ipairs(list) do
      local r = rows[i]
      if not r then
        r = CreateFrame("Button", nil, child)
        r:SetSize(width - 32, ROW); r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
        r:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        r.sel = r:CreateTexture(nil, "BACKGROUND"); r.sel:SetAllPoints(); r.sel:SetColorTexture(1, 0.82, 0, 0.15)
        -- Sample of what the compass draws (a letter, digits, degree sign) in the row's own font,
        -- so a font missing a glyph is obvious before you pick it.
        r.sample = r:CreateFontString(nil, "OVERLAY")
        r.sample:SetPoint("RIGHT", -4, 0); r.sample:SetJustifyH("RIGHT"); r.sample:SetWidth(46)
        r.fs = r:CreateFontString(nil, "OVERLAY")
        r.fs:SetPoint("LEFT", 6, 0); r.fs:SetPoint("RIGHT", r.sample, "LEFT", -4, 0); r.fs:SetJustifyH("LEFT")
        r:SetScript("OnClick", function(self)
          ns.db.fontName, ns.db.fontPath = self.name, self.path
          ns.Apply(); Refresh(); popup:Hide()
        end)
        rows[i] = r
      end
      r.name, r.path = f.name, f.path
      if r.fs:SetFont(f.path, 13, "") == false then r.fs:SetFont(STANDARD_TEXT_FONT, 13, "") end
      if r.sample:SetFont(f.path, 13, "") == false then r.sample:SetFont(STANDARD_TEXT_FONT, 13, "") end
      r.fs:SetText(f.name); r.fs:SetTextColor(1, 1, 1)
      r.sample:SetText("N 90\194\176"); r.sample:SetTextColor(0.85, 0.85, 0.85)
      r.sel:SetShown(f.name == ns.db.fontName)
      r:Show()
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    popup:SetHeight(math.min(#list * ROW + 8, 300))
  end

  btn:SetScript("OnClick", function()
    if popup:IsShown() then popup:Hide() return end
    Populate()
    popup:ClearAllPoints(); popup:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -2)
    scroll:SetVerticalScroll(0)
    popup:Show()
  end)
  refreshers[#refreshers + 1] = function()
    local path = (ns.db.fontPath ~= "" and ns.db.fontPath) or STANDARD_TEXT_FONT
    if text:SetFont(path, 12, "") == false then text:SetFont(STANDARD_TEXT_FONT, 12, "") end
    text:SetText(ns.db.fontName)
  end
  return btn, popup
end

-- Modal dialog (used for naming a theme and confirming a delete) ------------------------
local dialog
-- The shared popup used for naming and confirming (created on first use).
local function GetDialog()
  if dialog then return dialog end
  local f = CreateFrame("Frame", "GCHDialog", UIParent)
  f:SetSize(320, 140); f:SetPoint("CENTER", 0, 80)
  f:SetFrameStrata("FULLSCREEN_DIALOG"); f:SetToplevel(true); f:EnableMouse(true); f:Hide()
  local b = f:CreateTexture(nil, "BACKGROUND", nil, -1)
  b:SetPoint("TOPLEFT", -1, 1); b:SetPoint("BOTTOMRIGHT", 1, -1); b:SetColorTexture(unpack(BORDER))
  local g = f:CreateTexture(nil, "BACKGROUND"); g:SetAllPoints(); g:SetColorTexture(0.06, 0.06, 0.07, 0.98)
  tinsert(UISpecialFrames, "GCHDialog")

  f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.text:SetPoint("TOP", 0, -14); f.text:SetWidth(290)

  local e = CreateFrame("EditBox", nil, f)
  e:SetSize(280, 22); e:SetPoint("TOP", f.text, "BOTTOM", 0, -10)
  e:SetAutoFocus(false); e:SetFontObject("GameFontHighlight"); e:SetMaxLetters(24); e:SetTextInsets(6, 6, 0, 0)
  local eb = e:CreateTexture(nil, "BACKGROUND", nil, -1)
  eb:SetPoint("TOPLEFT", -1, 1); eb:SetPoint("BOTTOMRIGHT", 1, -1); eb:SetColorTexture(unpack(BORDER))
  local ef = e:CreateTexture(nil, "BACKGROUND"); ef:SetAllPoints(); ef:SetColorTexture(0.08, 0.08, 0.08, 1)
  f.edit = e

  f.err = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.err:SetPoint("TOP", e, "BOTTOM", 0, -6); f.err:SetWidth(290); f.err:SetTextColor(1, 0.35, 0.3)

  local function accept()
    local msg = f.onYes and f.onYes(e:GetText() or "")
    if msg then f.err:SetText(msg) else f:Hide() end
  end
  f.yes = Button(f, L["OK"], 0, 0, 100, accept)
  f.yes:ClearAllPoints(); f.yes:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -6, 14)
  f.no = Button(f, L["Cancel"], 0, 0, 100, function() f:Hide() end)
  f.no:ClearAllPoints(); f.no:SetPoint("BOTTOMLEFT", f, "BOTTOM", 6, 14)
  e:SetScript("OnEnterPressed", accept)
  e:SetScript("OnEscapePressed", function() f:Hide() end)

  -- Full-screen click blocker so the dialog is modal.
  local c = CreateFrame("Frame", nil, UIParent)
  c:SetAllPoints(UIParent); c:SetFrameStrata("FULLSCREEN"); c:EnableMouse(true); c:Hide()
  f:SetScript("OnShow", function() c:Show() end)
  f:SetScript("OnHide", function() c:Hide() end)
  dialog = f
  return f
end

-- opts: text, edit (show a text box), default, yes (button label), onYes(text) -> error string or nil
local function ShowDialog(opts)
  local f = GetDialog()
  f.text:SetText(opts.text)
  f.onYes = opts.onYes
  f.pendingOverwrite = nil
  f.err:SetText("")
  f.edit:SetMaxLetters(opts.maxLetters or 24)   -- set before the text: theme codes are long
  f.yes:SetText(opts.yes or L["OK"])
  local h = 14 + f.text:GetStringHeight() + 10 + 16 + 24 + 14
  if opts.edit then
    f.edit:Show(); f.edit:SetText(opts.default or ""); h = h + 22 + 6 + 14
  else
    f.edit:Hide()
  end
  f:SetHeight(h)
  f:Show()
  if opts.edit then f.edit:SetFocus(); f.edit:HighlightText() end
end

-- Generic scrolling dropdown. getItems() -> { {text, value, selected, header}, ... }
local function ListDropdown(parent, x, y, width, getLabel, getItems, onPick, popupName, popupWidth)
  local pw = popupWidth or width   -- the list can be wider than the button so long names stay on one line
  local btn = CreateFrame("Button", nil, parent)
  btn:SetSize(width, 24); btn:SetPoint("TOPLEFT", x, y)
  local border = btn:CreateTexture(nil, "BACKGROUND", nil, -1)
  border:SetPoint("TOPLEFT", -1, 1); border:SetPoint("BOTTOMRIGHT", 1, -1); border:SetColorTexture(unpack(BORDER))
  local bg = btn:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.08, 0.08, 0.08, 1)
  btn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
  local arrow = btn:CreateTexture(nil, "ARTWORK")
  arrow:SetSize(18, 18); arrow:SetPoint("RIGHT", -3, 0)
  arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
  local text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  text:SetPoint("LEFT", 8, 0); text:SetPoint("RIGHT", arrow, "LEFT", -2, 0); text:SetJustifyH("LEFT"); text:SetWordWrap(false)

  local ROW = 22
  local popup = CreateFrame("Frame", popupName, UIParent)
  popup:SetSize(pw, 200); popup:SetFrameStrata("FULLSCREEN_DIALOG"); popup:SetClampedToScreen(true); popup:Hide()
  local pb = popup:CreateTexture(nil, "BACKGROUND", nil, -1)
  pb:SetPoint("TOPLEFT", -1, 1); pb:SetPoint("BOTTOMRIGHT", 1, -1); pb:SetColorTexture(unpack(BORDER))
  local pg = popup:CreateTexture(nil, "BACKGROUND"); pg:SetAllPoints(); pg:SetColorTexture(0.06, 0.06, 0.07, 0.98)
  tinsert(UISpecialFrames, popupName)
  local scroll = CreateFrame("ScrollFrame", nil, popup, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 4, -4); scroll:SetPoint("BOTTOMRIGHT", -26, 4)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(pw - 32, 10); scroll:SetScrollChild(child)
  local catcher = CreateFrame("Frame", nil, UIParent)
  catcher:SetAllPoints(UIParent); catcher:SetFrameStrata("FULLSCREEN"); catcher:EnableMouse(true); catcher:Hide()
  catcher:SetScript("OnMouseDown", function() popup:Hide() end)
  popup:SetScript("OnShow", function() catcher:Show() end)
  popup:SetScript("OnHide", function() catcher:Hide() end)

  local rows = {}
  local function Populate()
    local items = getItems()
    child:SetHeight(math.max(#items * ROW, 10))
    for i, it in ipairs(items) do
      local r = rows[i]
      if not r then
        r = CreateFrame("Button", nil, child)
        r:SetSize(pw - 32, ROW); r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
        r:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        r.sel = r:CreateTexture(nil, "BACKGROUND"); r.sel:SetAllPoints(); r.sel:SetColorTexture(1, 0.82, 0, 0.15)
        r.fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.fs:SetPoint("LEFT", 6, 0); r.fs:SetPoint("RIGHT", -4, 0); r.fs:SetJustifyH("LEFT"); r.fs:SetWordWrap(false)
        r:SetScript("OnClick", function(self)
          if self.value ~= nil then onPick(self.value); popup:Hide() end
        end)
        rows[i] = r
      end
      r.value = it.value
      r.fs:SetText(it.text)
      if it.header then
        r.fs:SetFontObject("GameFontNormalSmall"); r.fs:SetTextColor(0.7, 0.6, 0.3)
        r:EnableMouse(false); r.sel:Hide()
      else
        r.fs:SetFontObject("GameFontHighlight")
        r:EnableMouse(true); r.sel:SetShown(it.selected and true or false)
      end
      r:Show()
    end
    for i = #items + 1, #rows do rows[i]:Hide() end
    popup:SetHeight(math.min(#items * ROW + 8, 300))
  end

  btn:SetScript("OnClick", function()
    if popup:IsShown() then popup:Hide() return end
    Populate()
    popup:ClearAllPoints(); popup:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -2)
    scroll:SetVerticalScroll(0)
    popup:Show()
  end)
  local function update() text:SetText(getLabel()) end
  update()
  return btn, popup, update
end

-- Panel ----------------------------------------------------------------------------
-- Marker menu ----------------------------------------------------------------------------
-- Opens when the compass is right-clicked: checkboxes for what to point at, plus icon size and range.
local markerMenu
-- Builds the right-click marker menu (quick toggles, data sources) and the options panel beside it.
local function BuildMarkerMenu()
  local f = CreateFrame("Frame", "GCHMarkerMenu", UIParent)
  f:SetSize(500, 806); f:SetFrameStrata("FULLSCREEN_DIALOG"); f:SetToplevel(true)
  f:EnableMouse(true); f:SetClampedToScreen(true); f:Hide()
  -- Drag the menu by any empty part of it. Once moved it stays where you put it until you reload.
  f:SetMovable(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); self.userMoved = true end)
  local b = f:CreateTexture(nil, "BACKGROUND", nil, -1)
  b:SetPoint("TOPLEFT", -1, 1); b:SetPoint("BOTTOMRIGHT", 1, -1); b:SetColorTexture(unpack(BORDER))
  local g = f:CreateTexture(nil, "BACKGROUND"); g:SetAllPoints(); g:SetColorTexture(0.06, 0.06, 0.07, 0.97)
  tinsert(UISpecialFrames, "GCHMarkerMenu")   -- Esc closes it

  -- Full-screen catcher behind the menu: a click anywhere else closes it.
  local c = CreateFrame("Button", nil, UIParent)
  c:SetAllPoints(UIParent); c:SetFrameStrata("FULLSCREEN"); c:Hide()
  c:SetScript("OnClick", function() f:Hide() end)
  f:SetScript("OnShow", function() c:Show(); Refresh() end)
  f:SetScript("OnHide", function() c:Hide() end)
  -- Everything below the quick toggles lives on `adv`, shown by the Advanced button.
  local adv = CreateFrame("Frame", nil, f)
  -- A second panel to the left of the menu, with two columns of its own.
  adv:SetPoint("TOPRIGHT", f, "TOPLEFT", -6, 0); adv:SetSize(500, 670)
  adv:EnableMouse(true); adv:RegisterForDrag("LeftButton")   -- empty parts of the panel catch clicks and drag the whole menu
  adv:SetScript("OnDragStart", function() f:StartMoving() end)
  adv:SetScript("OnDragStop", function() f:StopMovingOrSizing(); f.userMoved = true end)
  do
    local ab = adv:CreateTexture(nil, "BACKGROUND", nil, -1)
    ab:SetPoint("TOPLEFT", -1, 1); ab:SetPoint("BOTTOMRIGHT", 1, -1); ab:SetColorTexture(unpack(BORDER))
    local ag = adv:CreateTexture(nil, "BACKGROUND"); ag:SetAllPoints(); ag:SetColorTexture(0.06, 0.06, 0.07, 0.97)
    local at = adv:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); at:SetPoint("TOPLEFT", 14, -12); at:SetText(L["ADVANCED"])
    local ar = adv:CreateTexture(nil, "ARTWORK")
    ar:SetPoint("TOPLEFT", 14, -36); ar:SetSize(472, 1); ar:SetColorTexture(unpack(RULE))
  end

  -- Hover explanation for an option: what data it uses and when it shows up.
  -- `extra` (optional) is called when the tooltip opens and may return one more paragraph, shown in orange.
  local function Tip(w, title, text, extra)
    w:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(f, "ANCHOR_NONE")
      GameTooltip:SetPoint("TOPLEFT", f, "TOPRIGHT", 6, 0)
      GameTooltip:AddLine(title, 1, 0.82, 0)
      GameTooltip:AddLine(text, 1, 1, 1, true)
      local more = extra and extra()
      if more then GameTooltip:AddLine(" "); GameTooltip:AddLine(more, 1, 0.55, 0.3, true) end
      GameTooltip:Show()
    end)
    w:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  local function opt(key)
    return function() return ns.db[key] end,
      function(v)
        ns.db[key] = v; ns.MarkersChanged()
      end
  end
  -- The everyday switches sit in a grid at the top: key -> { column, row, short label }.
  local QUICK = {
    mk_tracked = { 14, -76, L["Tracked Quest"] }, mk_objectives = { 14, -99, L["Objectives"] }, mk_givers = { 14, -122, L["Quest Givers"] },
    mk_party = { 176, -76, L["Party"] }, mk_corpse = { 176, -99, L["Corpse"] },
    mk_rares = { 14, -176, L["Rare NPCs"] }, mk_treasures = { 176, -176, L["Map Treasures"] },
    mk_herbs = { 14, -232, L["Herbs"] }, mk_ore = { 176, -232, L["Ore"] }, mk_containers = { 338, -232, L["Chests"] },
    mk_gnextOnly = { 176, -255, L["Only Next Node"] }, mk_switchToast = { 338, -255, L["Switch Message"] },   -- the Next Node check itself sits at the left of this row
  }
  -- When a marker kind has no data behind it, say so: the toggle's label turns orange and its tooltip explains what is missing.
  local WARN_KIND = { mk_herbs = "herb", mk_ore = "ore", mk_containers = "box", mk_rares = "rare" }
  local function DataWarn(kind)
    if kind == "rare" then
      local _, readable = ns.RareStatus()
      if not readable then return L["Grand Compass HUD's rare NPC data did not load. Reinstall Grand Compass HUD."] end
      return nil
    end
    local s = ns.GatherSources()
    local n = (s.built and s.built.counts and s.built.counts[kind] or 0) + (s.own and s.own.counts and s.own.counts[kind] or 0)
    if n > 0 then return nil end
    return L["Grand Compass HUD's data has no entries for this, so nothing will show except spots you gather yourself. Reinstall Grand Compass HUD, or press Refresh Gathering Data in this menu if GatherLite or GatherMate2 is installed."]
  end
  local function C(text, key, y, tip, extra)
    local g2, s2 = opt(key)
    local kind = WARN_KIND[key]
    if kind then
      local inner = extra
      extra = function() return DataWarn(kind) or (inner and inner()) end
    end
    local q = QUICK[key]
    local b
    if q then
      b = Check(f, q[3], q[1], q[2], g2, s2)
      b:SetHitRectInsets(0, -110, 0, 0)
    else
      b = Check(adv, text, 14, y, g2, s2)
      b:SetHitRectInsets(0, -190, 0, 0)
    end
    Tip(b, text, tip, extra)
    if kind then
      refreshers[#refreshers + 1] = function()
        if DataWarn(kind) then b.label:SetTextColor(1, 0.7, 0.3) else b.label:SetTextColor(1, 1, 1) end
      end
    end
    return b
  end

  -- Questie's own settings can hide a kind of icon before Grand Compass HUD ever sees it. Grand Compass HUD only reads Questie and never
  -- changes its settings, so the matching option greys out and its tooltip says which Questie option to turn on.
  local function QuestieHides(kind)
    local Qe = _G.Questie
    if not (Qe and ns.db.mk_questie ~= false and type(Qe.db) == "table" and type(Qe.db.profile) == "table") then return end
    local p = Qe.db.profile
    if p.enabled == false then return L["Questie's icons are turned off. In Questie's options (/questie), Icons tab, tick Enable Icons."] end
    if p.enableMapIcons == false and p.enableMiniMapIcons == false then
      return L["Questie's map and minimap icons are both turned off. In Questie's options (/questie), Icons tab, tick Enable Map Icons or Enable Minimap Icons."]
    end
    if kind == "giver" and (p.enableAvailable == false or p.showAvailableQuests == false) then
      return L["Questie is hiding available quests, so Grand Compass HUD never receives them. In Questie's options (/questie), Icons tab, tick Available Normal Quests."]
    end
    if kind == "objective" and p.enableObjectives == false then return L["Questie is hiding quest objectives. In Questie's options (/questie), Icons tab, tick Objectives."] end
    if kind == "turnin" and p.enableTurnins == false then return L["Questie is hiding turn-ins. In Questie's options (/questie), Icons tab, tick Completed Quests."] end
  end
  local function Section(text, y) Header(adv, text, 14, y, 224) end

  Label(f, "GRAND COMPASS HUD", 14, -12, "GameFontNormalLarge")
  local rule = f:CreateTexture(nil, "ARTWORK")
  rule:SetPoint("TOPLEFT", 14, -36); rule:SetSize(472, 1); rule:SetColorTexture(unpack(RULE))

  Header(f, L["Quests & Party"], 14, -50, 472)
  Header(f, L["Rares & Treasures"], 14, -150, 472)
  Header(f, L["Gathering"], 14, -206, 472)
  Header(f, L["Highlight Node"], 14, -350, 472)
  C(L["Tracked Quest / Waypoint"], "mk_tracked", -86,
    L["Points to the quest you are tracking (click a quest in the tracker or quest log to track it) or the map waypoint you are tracking. It shows whenever the game provides a position for it, and sticks to the edge of the bar when it is off to the side, so you know which way to turn. Not available in dungeons."])
  local objB = C(L["Quest Objectives & Turn-Ins"], "mk_objectives", -109,
    L["Quests in your log that have a marker on this zone's map: objective areas, and turn-in spots for quests you have completed. The positions come from the same data as the world map's quest markers, so a quest with no map marker will not show. Updates when your quest log changes. Limited by Max Distance."], function() return QuestieHides("objective") or QuestieHides("turnin") end)
  local giverB = C(L["Quest Givers"], "mk_givers", -132,
    L["Quests you could pick up in this zone (the same ones the world map marks). Only quest givers the map shows will appear. Limited by Max Distance."], function() return QuestieHides("giver") end)
  C(L["Rare NPCs"], "mk_rares", -200,
    L["Rare elites on the bar. Two sources: the game's own live markers (the same ones as the minimap, shown while the game reports them), and the rare spawn points and patrol paths built into Grand Compass HUD. Grand Compass HUD hides rares you kill for 30 minutes (a guess; there is no published respawn figure), and honors RareScanner's kill records too when it is installed. Limited by Max Distance."])
  C(L["Map Treasures (game-reported)"], "mk_treasures", -223,
    L["Treasure markers the game itself is reporting nearby right now, the same kind of live marker as rare elites. They are not saved or imported. Chests from your gathering data are the separate Chests toggle. Limited by Max Distance."])
  C(L["Corpse"], "mk_corpse", -246,
    L["Points to your body while you are a ghost, so a corpse run has a heading on the bar. It sticks to the edge of the bar when your body is off to the side, and disappears when you come back to life. Uses the game's own corpse position, so it only shows when the game reports one."])
  C(L["Party Members"], "mk_party", -269,
    L["One icon per online party member, chosen by role (tank, healer, damage) when the game reports roles, otherwise by class. Offline members are hidden. Names show under the icon only when Icons Outside Bar is on. Shown at any distance unless Party Respects Max Distance is on. Not used in raids."])
  local partyLim = C(L["Party Respects Max Distance"], "mk_partyLimit", -300,
    L["Off (default): party members show at any distance, whenever they are in front of you. On: party members farther away than Max Distance are hidden, like other markers."])
  local smoothB = C(L["Smooth Party Movement"], "mk_partySmooth", -323,
    L["Party member positions only arrive from the game in jumps, so their icons would hop. This makes each icon glide to its newest position instead. A member who teleports or changes zone is shown at once. Turn it off to show the game's raw positions."])
  refreshers[#refreshers + 1] = function() partyLim.Dim(not ns.db.mk_party) end
  -- these two belong with the right column, under the icon style
  Header(adv, L["Party"], 262, -432, 224)
  for i, w in ipairs({ partyLim, smoothB }) do
    w:ClearAllPoints(); w:SetPoint("TOPLEFT", adv, "TOPLEFT", 264, -468 - (i - 1) * 23)
  end
  C(L["Herbs"], "mk_herbs", -360,
    L["Herb node positions built into Grand Compass HUD (see Data Sources), plus any a refresh added, plus spots where you gathered herbs yourself. The nearest 8 show on the bar and grow as you get closer. The game gives addons no way to see live nodes, so a spot can be empty until the node respawns. Limited by Max Distance. With Next Node on, the nearest one is drawn as the large pointer instead."])
  C(L["Ore"], "mk_ore", -383,
    L["Ore vein positions built into Grand Compass HUD (see Data Sources), plus any a refresh added, plus spots where you mined yourself. The nearest 8 show on the bar and grow as you get closer. The game gives addons no way to see live veins, so a spot can be empty until the vein respawns. Limited by Max Distance. With Next Node on, the nearest one is drawn as the large pointer instead."])
  C(L["Chests / Containers"], "mk_containers", -406,
    L["Chest and container positions built into Grand Compass HUD plus spots where you opened something with the Opening cast. The nearest 8 show on the bar and grow as you get closer. A chest you have opened comes back after 20 minutes. Limited by Max Distance. With Next Node on, the nearest one is drawn as the large pointer instead."])
  C(L["Only Show Next Node"], "mk_gnextOnly", -429,
    L["Hides every herb, ore and chest icon except the large Next Node pointer, for a cleaner bar. It does nothing while Next Node is off. The pointer still moves on to the next closest node once you reach or skip one."])
  C(L["Switch Message"], "mk_switchToast", -452,
    L["Shows \"Switching to nearer node\" beside the bar when the Next Node pointer moves off a node you had not reached because a nearer one turned up (at most every 3 seconds). It does nothing while Next Node is off."])
  Section(L["Questie"], -50)
  local qs = Label(adv, "", 14, -76, "GameFontHighlightSmall")
  refreshers[#refreshers + 1] = function()
    if _G.Questie then qs:SetText(L["Questie detected"]); qs:SetTextColor(0.4, 0.9, 0.4)
    else qs:SetText(L["Questie not detected"]); qs:SetTextColor(0.65, 0.65, 0.65) end
  end
  local useQ = C(L["Use Questie Markers"], "mk_questie", -94,
    L["When Questie is installed, quest objectives, turn-ins and quest givers come from Questie's map icons instead of the game's. Turned on automatically once Questie is detected. Untick it to go back to the game's own quest markers. Quest Objectives and Quest Givers above still decide which kinds show."])
  local focusOnly = C(L["Focused Quest Only"], "mk_qFocusOnly", -117,
    L["Shows Questie icons only for the quest you have focused (click a quest icon on the bar, or focus it in Questie's tracker or the quest log). Every other quest icon is hidden."])
  local qr = Slider(adv, L["Questie Max Distance"], 14, -150, 130, 20, 2200, 20,
    function() return ns.db.mk_qRange end, function(v) ns.db.mk_qRange = v; ns.MarkersChanged() end,
    function(v) return format(L["%d yd"], v) end, true)
  Tip(qr, L["Questie Max Distance"], L["Questie icons farther away than this are hidden. Questie draws one icon per spawn, so only the nearest icon of each quest is shown. The focused quest's marker ignores this and always shows."])
  -- These only mean something with Questie: grey them out when it is missing or turned off.
  refreshers[#refreshers + 1] = function()
    local installed = _G.Questie ~= nil
    local active = installed and ns.db.mk_questie ~= false
    useQ.Dim(not installed); focusOnly.Dim(not active); qr.Dim(not active)
    -- Greyed out when Questie's own settings hide everything this option would show.
    objB.Dim(QuestieHides("objective") ~= nil and QuestieHides("turnin") ~= nil)
    giverB.Dim(QuestieHides("giver") ~= nil)
  end
  local orng = Slider(adv, L["Objective Fade Distance"], 14, -198, 130, 20, 2200, 20,
    function() return ns.db.mk_objRange end, function(v) ns.db.mk_objRange = v; ns.MarkersStyle() end,
    function(v) return format(L["%d yd"], v) end, true)
  Tip(orng, L["Objective Fade Distance"], L["Quest objective icons get smaller and more transparent the farther away they are. This is the distance at which they are smallest and faintest. Lower it to fade them sooner; raise it to keep them strong for longer. The focused quest's large marker never fades."])
  local gr = Slider(adv, L["Giver Fade Distance"], 14, -246, 130, 20, 2200, 20,
    function() return ns.db.mk_giverRange end, function(v) ns.db.mk_giverRange = v; ns.MarkersStyle() end,
    function(v) return format(L["%d yd"], v) end, true)
  local gs = Slider(adv, L["Next Node Size"], 14, -474, 130, 1, 2.5, 0.1,
    function() return ns.db.mk_gnextScale or 1.6 end, function(v) ns.db.mk_gnextScale = v; ns.MarkersStyle() end,
    function(v) return format("%d%%", v * 100 + 0.5) end, true)
  Tip(gs, L["Next Node Size"], L["How large the Next Node pointer is compared with other icons on the bar. 100% is the normal icon size."])
  Tip(gr, L["Giver Fade Distance"], L["Quest giver icons are the least urgent, so they get smaller and more transparent the farther away they are. This is the distance at which they are smallest and faintest. Lower it to fade them sooner; raise it to keep them strong for longer."])
  local advBtn
  local function SetAdvanced(on)
    ns.db.mk_advanced = on and true or false
    adv:SetShown(on)
    f:SetClampRectInsets(on and -506 or 0, 0, 0, 0)
    if advBtn then advBtn:SetText(on and L["Advanced <"] or L["Advanced"]) end
  end
  advBtn = Button(f, L["Advanced"], 232, -8, 92, function() SetAdvanced(not (ns.db.mk_advanced == true)) end)
  Tip(advBtn, L["Advanced"], L["Shows or hides the second panel beside this menu: Questie, display, icon style, party, fading and the option to delete Grand Compass HUD's imported gathering data. Most players only need this menu."])
  Tip(Button(f, L["Theme Settings"], 330, -8, 100, function()
    f:Hide()
    if ns.categoryID then Settings.OpenToCategory(ns.categoryID) end
  end), L["Theme Settings"], L["Closes this menu and opens Grand Compass HUD's main settings page: size, fonts, colors, themes and the experience bar."])
  Tip(Button(f, L["Close"], 434, -8, 52, function() f:Hide() end), L["Close"], L["Closes this menu. Esc or a click outside it works too."])

  -- Right column: display options and icon style. Style settings are saved with themes.
  local X = 262    -- right column of the options panel (icon style)
  local DX = 14    -- left column (Questie, then display)
  local function CR(text, key, y, tip)
    local g2, s2 = opt(key)
    local b = Check(adv, text, DX, y, g2, s2)
    b:SetHitRectInsets(0, -190, 0, 0)
    Tip(b, text, tip)
  end
  local function StyleCheck(text, key, y, tip)
    local b = Check(adv, text, X, y, function() return ns.db[key] end,
      function(v) ns.db[key] = v; ns.MarkersStyle() end)
    b:SetHitRectInsets(0, -190, 0, 0)
    Tip(b, text, tip)
  end
  Header(adv, L["Display"], DX, -300, 224)
  CR(L["Show Distance"], "mk_distance", -336, L["Shows the distance in yards under the main icons: the tracked quest or waypoint, your corpse and the Next Node pointer."])
  local unlock = Check(adv, L["Unlock (Drag To Move)"], DX, -359, function() return not ns.db.locked end,
    function(v) ns.db.locked = not v; ns.Apply() end)
  unlock:SetHitRectInsets(0, -190, 0, 0)
  Tip(unlock, L["Unlock (Drag To Move)"], L["Lets you drag Grand Compass HUD to a new position with the left mouse button. The same as /gcompass unlock and /gcompass lock. Untick it to lock the position again."])
  Tip(Button(adv, L["Center"], DX, -388, 108, function() ns.CenterHorizontal() end),
    L["Center"], L["Moves the bar to the horizontal middle of the screen and keeps its height."])
  Tip(Button(adv, L["Reset Position"], DX + 116, -388, 108, function() ns.ResetPosition() end),
    L["Reset Position"], L["Puts the bar back at its default spot. Nothing else is changed."])
  local rg = Slider(adv, L["Max Distance"], DX, -424, 130, 100, 2200, 50,
    function() return ns.db.mk_range end, function(v) ns.db.mk_range = v; ns.MarkersChanged() end,
    function(v) return format(L["%d yd"], v) end, true)
  Tip(rg, L["Max Distance"], L["Markers farther away than this are hidden. The tracked quest or waypoint marker ignores this and always shows. Questie icons use their own Questie Max Distance."])

  Header(adv, L["Icon Style"], X, -50, 224)
  local sz = Slider(adv, L["Icon Size"], X, -86, 130, 10, 28, 1,
    function() return ns.db.mk_size end, function(v) ns.db.mk_size = v; ns.MarkersStyle() end, Plain, true)
  Tip(sz, L["Icon Size"], L["How big the marker icons are, in pixels. Icon style is saved with themes."])
  local sw = ColorRow(adv, L["Icon Color"], "mk_color", X, -140)
  Tip(sw, L["Icon Color"], L["Tints every marker icon. The slider sets opacity. New themes start with their accent color here."])
  StyleCheck(L["Original Icon Colors"], "mk_native", -170,
    L["Keeps the game's own icon colors (gold quest marks, skulls, etc.) instead of tinting them with Icon Color."])
  local sa = Slider(adv, L["Shadow Opacity (0 = Off)"], X, -202, 130, 0, 1, 0.05,
    function() return ns.db.mk_shadowAlpha end, function(v) ns.db.mk_shadowAlpha = v; ns.MarkersStyle() end, Pct, true, 100)
  Tip(sa, L["Shadow Opacity"], L["How dark the drop shadow under each icon is. 0 turns it off."])
  local sd = Slider(adv, L["Shadow Distance"], X, -252, 130, 0, 4, 0.5,
    function() return ns.db.mk_shadowDist end, function(v) ns.db.mk_shadowDist = v; ns.MarkersStyle() end, Px, true)
  Tip(sd, L["Shadow Distance"], L["How far the shadow is offset down and to the right of the icon, in pixels."])
  StyleCheck(L["Smaller When Far"], "mk_depth", -308,
    L["Icons shrink the farther away they are, down to 60% of Icon Size at the edge of their range. Herb, ore and chest nodes and quest icons size themselves by their own distance rules instead. The focused quest's icon is always the largest, and no icon makes the bar taller."])
  StyleCheck(L["Icons Outside Bar"], "mk_outside", -331,
    L["Puts the marker icons just outside the bar instead of inside its edge. They go below the bar when it is in the upper half of the screen and above it when it is in the lower half, so they never leave the screen."])
  StyleCheck(L["Party Class Colors"], "t_partyColor", -514,
    L["Party icons take their class color, so each member is easy to tell apart. It works with the game's own icon colors and with a tint. The minimap shows party members as colored dots; this uses the class color for the same purpose."])
  local rate = Slider(adv, L["Icon Update Rate"], X, -384, 130, 4, 60, 2,
    function() return ns.db.mk_rate end, function(v) ns.db.mk_rate = v end,
    function(v) return format("%d /s", v) end, true)
  Tip(rate, L["Icon Update Rate"], L["How many times per second icons close to you are re-aimed while you move. Higher is smoother, lower uses a little less CPU. Icons farther than about 150 yards, and every icon while you stand still, cost nothing extra. 4 is the old, steppy behavior."])
  if ns.QuestAreaSupported and ns.QuestAreaSupported() then
    StyleCheck(L["Glow In Quest Area"], "mk_areaGlow", -354,
      L["The focused quest's icon pulses with a soft glow while you are inside that quest's area (the blue zone on the map)."])
  end

  -- Fading: see Fade.lua. Master Opacity always applies; the rest only matters while Fade Out When Idle is on.
  Header(adv, L["Fading"], DX, -526, 224)
  local fadeChk = Check(adv, L["Fade Out When Idle"], DX, -562, function() return ns.db.fadeOn == true end,
    function(v) ns.db.fadeOn = v end)
  fadeChk:SetHitRectInsets(0, -190, 0, 0)
  Tip(fadeChk, L["Fade Out When Idle"], L["Off by default. When on, the bar fades to Faded Opacity unless something ticked in Show When is happening. It comes back quickly and fades out slowly, about 1.5 seconds after the last reason to show it ends. The bar stays fully shown while this menu or the settings are open and while the bar is unlocked, so you can set it up."])
  local FADE_WHEN = {
    { "fadeCombat", L["In combat"] }, { "fadeMap", L["Map or quest log open"] }, { "fadeMouse", L["Mouse over the bar or minimap"] },
    { "fadeRun", L["Running (keys or mouse held)"] }, { "fadeAuto", L["Autorun, follow or flight path"] }, { "fadeDead", L["Dead or a ghost"] },
  }
  local whenBtn
  local whenPop = CreateFrame("Frame", nil, adv)
  whenPop:SetSize(250, #FADE_WHEN * 23 + 12); whenPop:SetPoint("BOTTOMLEFT", adv, "TOPLEFT", DX, -586)   -- opens upward from the button, so it stays inside the screen
  whenPop:SetFrameStrata("FULLSCREEN_DIALOG"); whenPop:SetFrameLevel(adv:GetFrameLevel() + 20); whenPop:EnableMouse(true); whenPop:Hide()
  do
    local pb = whenPop:CreateTexture(nil, "BACKGROUND", nil, -1)
    pb:SetPoint("TOPLEFT", -1, 1); pb:SetPoint("BOTTOMRIGHT", 1, -1); pb:SetColorTexture(unpack(BORDER))
    local pg = whenPop:CreateTexture(nil, "BACKGROUND"); pg:SetAllPoints(); pg:SetColorTexture(0.06, 0.06, 0.07, 1)
  end
  for i, w in ipairs(FADE_WHEN) do
    local key = w[1]
    local cb = Check(whenPop, w[2], 6, -6 - (i - 1) * 23, function() return ns.db[key] == true end, function(v) ns.db[key] = v end)
    cb:SetHitRectInsets(0, -220, 0, 0)
  end
  whenBtn = Button(adv, "", DX, -590, 224, function() whenPop:SetShown(not whenPop:IsShown()) end)
  Tip(whenBtn, L["Show When"], L["Opens a list of situations that keep the bar fully shown while Fade Out When Idle is on: in combat, the map or quest log open, the mouse over the bar or minimap, running by hand, autorunning (which also covers following another player and flight paths), and dead or a ghost. Running and autorun are separate, so you can keep the bar up for one and fade it for the other. The game has no autorun check, so autorun means moving with no movement key or mouse steering held. Hovering the bar is how you bring it back when it has faded."])
  adv:HookScript("OnHide", function() whenPop:Hide() end)
  refreshers[#refreshers + 1] = function()
    local n = 0
    for _, w in ipairs(FADE_WHEN) do if ns.db[w[1]] then n = n + 1 end end
    whenBtn:SetText(n > 0 and format(L["Show When: %d selected"], n) or L["Show When: None"])
    whenBtn:SetEnabled(ns.db.fadeOn == true)
    if not ns.db.fadeOn then whenPop:Hide() end
  end
  local masterS = Slider(adv, L["Master Opacity"], X, -548, 130, 0.2, 1, 0.05,
    function() return ns.db.masterAlpha or 1 end, function(v) ns.db.masterAlpha = v end, Pct, true, 100, nil, ns.defaults.masterAlpha)
  Tip(masterS, L["Master Opacity"], L["How solid the whole bar is, markers and XP fill included. It applies all the time, whether or not fading is on. Background Opacity in the settings page only changes the background."])
  local fadedS = Slider(adv, L["Faded Opacity"], X, -596, 130, 0, 1, 0.05,
    function() return ns.db.fadeAlpha or 0 end, function(v) ns.db.fadeAlpha = v end, Pct, true, 100, nil, ns.defaults.fadeAlpha)
  Tip(fadedS, L["Faded Opacity"], L["How solid the bar is while it is faded out. 0% hides it completely until something in Show When happens, or until you move the mouse over where it sits. It never goes above Master Opacity."])
  refreshers[#refreshers + 1] = function() fadedS.Dim(not ns.db.fadeOn) end

  -- Data sources: the node and rare data that ship with Grand Compass HUD, and the optional addons a refresh can add to it.
  Header(f, L["Data Sources"], 14, -500, 472)
  local srcRows = {}
  for i = 1, 3 do srcRows[i] = Label(f, "", 14, -526 - (i - 1) * 16, "GameFontHighlightSmall") end
  local rsChk = Check(f, L["Known Spawns"], 330, -555, function() return ns.db.mk_rsData ~= false end,
    function(v) ns.db.mk_rsData = v; ns.MarkersChanged() end)
  rsChk:SetHitRectInsets(0, -100, 0, 0)
  Tip(rsChk, L["Known Rare Spawns"], L["Rare NPCs on the bar come from two places. The game's own live markers appear only while the game reports a rare nearby. This option adds the spawn points and patrol paths built into Grand Compass HUD, so you can see where rares can be before the game shows them. Turn it off if you only want the live markers, or if the list feels cluttered. Rares you kill are hidden for 30 minutes (a guess, there is no published respawn time), and RareScanner's kill records are honored too when it is installed. Needs Rare NPCs ticked above."])
  local note = Label(f, "", 14, -578, "GameFontHighlightSmall")
  note:SetWidth(472); note:SetJustifyH("LEFT"); note:SetWordWrap(true)
  local own = Label(f, "", 14, -612, "GameFontHighlightSmall")
  own:SetWidth(238); own:SetJustifyH("LEFT"); own:SetWordWrap(true)
  local importBtn = Button(f, L["Refresh Gathering Data"], 262, -608, 224, function()
    for _, line in ipairs(ns.ImportGatherDataSafe()) do print("|cffd9bf4dGrand Compass HUD:|r " .. line) end
    Refresh()
  end)
  Tip(importBtn, L["Refresh Gathering Data"], L["Grand Compass HUD ships with herb, ore and chest positions already built in, so this is optional. Pressing it reads the nodes GatherLite and GatherMate2 (with GatherMate2_Data) hold on your computer and saves the ones the built-in data does not have, such as nodes you found yourself or newer than this release. Nothing is removed, and GatherLite and GatherMate2 are never changed. If a GatherLite tracking type is off, it is switched on only while the nodes are read and then put back. Nothing imports by itself: the setup tour (/gcompass install) or this button does it."],
    function() local s = ns.GatherSources(); if not (s.gm2 or s.gl) then return L["Neither GatherLite nor GatherMate2 was detected, so there is nothing to add."] end end)
  StaticPopupDialogs["GCH_DELETE_GATHER"] = {
    text = L["Delete the extra herb, ore and chest nodes a refresh added? The data that ships with Grand Compass HUD, GatherLite and GatherMate2 are not touched, and Refresh Gathering Data brings them back."],
    button1 = DELETE or L["Delete"], button2 = CANCEL or L["Cancel"],
    OnAccept = function() ns.ClearGatherData(); Refresh() end,
    OnShow = function(self) self:SetFrameStrata("TOOLTIP"); self:Raise() end,   -- the settings menus sit in FULLSCREEN_DIALOG, above the popup's own strata
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  local deleteBtn = Button(adv, L["Delete Refreshed Gathering Data"], 14, -636, 224, function() StaticPopup_Show("GCH_DELETE_GATHER") end)
  Tip(deleteBtn, L["Delete Refreshed Data"], L["Erases the extra herb, ore and chest nodes a Refresh Gathering Data added to your saved data. The data that ships with Grand Compass HUD stays, so the markers keep working. Nodes inside GatherLite and GatherMate2 are never touched. Press Refresh Gathering Data to add them again."])
  refreshers[#refreshers + 1] = function() deleteBtn:SetEnabled(ns.db.gdata ~= nil) end
  local nextChk = Check(f, L["Next Node"], 14, -255, function() return ns.db.mk_gnext ~= false end,
    function(v) ns.db.mk_gnext = v; ns.MarkersChanged() end)
  nextChk:SetHitRectInsets(0, -110, 0, 0)
  Tip(nextChk, L["Next Node Pointer"], L["Draws the nearest herb, ore or chest you have not visited as a large pointer; the other nearby nodes stay on the bar as smaller icons. Once the game confirms the object in front of you it counts as visited and the pointer moves on; if you stay within 9 yards for half a second without it, the node is settled (Node Not Here when you face an empty spot). Visited and skipped nodes come back after 10 minutes (chests 20). Right-click a node to skip it. When the pointer is off the bar it stays pinned to the bar's edge, pointing the way. The Pointer button below limits it to one kind."])
  local hlChk = Check(f, L["Highlight Node"], 14, -376, function() return ns.db.mk_hl ~= false end,
    function(v)
      ns.db.mk_hl = v; if ns.HighlightChanged then ns.HighlightChanged() end
      if v then ns.HighlightWarn() end
    end)
  hlChk:SetHitRectInsets(0, -110, 0, 0)
  Tip(hlChk, L["Highlight Node"], L["When you get within about 15 yards, lights up the real herb, ore vein or chest with brackets and a ring, using the game's own interact targeting. Once the game confirms the object in front of you, the Next Node counts as visited and the pointer moves on. If you stay within 9 yards for half a second without it and you are facing the spot, a Node Not Here effect plays. It needs a few of the game's targeting settings (the same ones Lueur uses): Grand Compass HUD changes only the ones that differ, and gives them back when you turn this off or log out. If Lueur is also drawing a highlight you will see both; turn one off. |cffffb347Side effect: the game's soft interact targeting also puts a nameplate on nearby NPCs you can interact with while this is on. Turn this off to stop that; your own settings are put back.|r"])
  local KIND_CYCLE = { { nil, L["Pointer: Any Node"] }, { "herb", L["Pointer: Herbs Only"] }, { "ore", L["Pointer: Ore Only"] }, { "box", L["Pointer: Chests Only"] } }
  local kindBtn = Button(f, "", 14, -283, 238, function()
    local cur = 1
    for i, k in ipairs(KIND_CYCLE) do if k[1] == ns.db.mk_gnextKind then cur = i end end
    ns.db.mk_gnextKind = KIND_CYCLE[cur % #KIND_CYCLE + 1][1]
    ns.MarkersChanged(); Refresh()
  end)
  Tip(kindBtn, L["Pointer Kind"], L["Which nodes the Next Node pointer walks to. Chests Only skips every herb and ore node. Click to switch to the next option."])
  local hint = Label(f, L["Right-click a node on the bar to skip it. Reached and skipped nodes come back by themselves (herbs and ore after 10 minutes, chests after 20)."], 14, -313, "GameFontHighlightSmall")
  hint:SetWidth(472); hint:SetJustifyH("LEFT"); hint:SetWordWrap(true); hint:SetTextColor(0.65, 0.65, 0.65)
  local hlHint = Label(f, L["Lights up the real herb, ore or chest when you arrive. The game also shows nameplates on nearby NPCs while this is on."], 14, -398, "GameFontHighlightSmall")
  hlHint:SetWidth(472); hlHint:SetJustifyH("LEFT"); hlHint:SetWordWrap(true); hlHint:SetTextColor(1, 0.7, 0.3)
  refreshers[#refreshers + 1] = function()
    local s = ns.GatherSources()
    local function Row(i, text, state, good)
      srcRows[i]:SetText(text .. "  " .. state)
      if good then srcRows[i]:SetTextColor(0.4, 0.9, 0.4) else srcRows[i]:SetTextColor(0.65, 0.65, 0.65) end
    end
    local b = s.built
    Row(1, b and format(L["Node data (built in, %s)"], b.at) or L["Node data (built in)"], b and format(L["%d herbs, %d ore, %d chests"], b.counts.herb, b.counts.ore, b.counts.box) or L["missing"], b ~= nil)
    local _, readable, count = ns.RareStatus()
    Row(2, L["Rare NPC data (built in)"], readable and format(L["%d rares"], count) or L["missing"], readable)
    local found = {}
    if s.gl then found[#found + 1] = "GatherLite" end
    if s.gm2 and s.data then found[#found + 1] = "GatherMate2" elseif s.gm2 then found[#found + 1] = L["GatherMate2 (no GatherMate2_Data)"] end
    Row(3, L["Optional refresh sources"], #found > 0 and format(L["%s found"], table.concat(found, ", ")) or L["none found"], #found > 0)
    rsChk:SetShown(readable)
    local lines = {}
    if s.gl and (s.gm2 or s.data) then
      lines[#lines + 1] = L["|cffffb347GatherLite and GatherMate2 overlap and can interfere with each other. Consider disabling GatherMate2 in the AddOns list.|r"]
    end
    note:SetText(table.concat(lines, "\n"))
    local g = s.own
    if g then
      own:SetText(format(L["Refreshed extras: %d herbs, %d ore, %d chests (%s)"], g.counts.herb, g.counts.ore, g.counts.box, g.at)); own:SetTextColor(0.4, 0.9, 0.4)
    else
      own:SetText(L["No extras added. Refresh Gathering Data is optional."]); own:SetTextColor(0.65, 0.65, 0.65)
    end
    if s.gm2 or s.gl then importBtn:Enable() else importBtn:Disable() end
    local label = KIND_CYCLE[1][2]
    for _, k in ipairs(KIND_CYCLE) do if k[1] == ns.db.mk_gnextKind then label = k[2] end end
    kindBtn:SetText(label)
  end

  -- Walking routes: the Next Node and the tracked quest can follow a walking route from another addon. Part of Data Sources.
  local PROV = { { "auto", L["Route addon: Auto"] }, { "gn", L["Route addon: Grand Navigator"] }, { "spf", L["Route addon: Shortest Path Forever"] },
    { "pathlab", L["Route addon: PathLab"] }, { "off", L["Route addon: Off (straight lines)"] } }
  local provStatus = Label(f, "", 14, -678, "GameFontHighlightSmall")
  provStatus:SetWidth(472); provStatus:SetJustifyH("LEFT"); provStatus:SetTextColor(0.65, 0.65, 0.65)
  local provBtn
  provBtn = Button(f, "", 14, -648, 238, function()
    local cur = 1
    for i, p in ipairs(PROV) do if p[1] == (ns.db.pathProvider or "auto") then cur = i end end
    ns.db.pathProvider = PROV[cur % #PROV + 1][1]
    ns.MarkersChanged(); Refresh()
  end)
  HoverTip(provBtn, L["Walking route addon"], L["Where walking routes come from. Auto uses Grand Navigator when it is on, then Shortest Path Forever, then PathLab. With one in use, the Next Node is the node with the shortest walk instead of the nearest in a straight line, and the Next Node and the tracked quest aim the compass along the route. Grand Navigator and PathLab also show the walking yards left. With none, or Off, everything points in a straight line. Grand Compass HUD plans no routes itself and does not draw them. Click to switch to the next option."], "ANCHOR_RIGHT")
  local warnChk = Check(f, L["Warn when several are on"], 262, -650, function() return ns.db.pathWarn ~= false end,
    function(v) ns.db.pathWarn = v end)
  warnChk:SetHitRectInsets(0, -200, 0, 0)
  HoverTip(warnChk, L["Warn when several are on"], L["Prints one line in chat at login when more than one of Grand Navigator, Shortest Path Forever and PathLab is switched on. Each of them draws its own line and waypoint, so running two at once is rarely what you want."], "ANCHOR_RIGHT")
  refreshers[#refreshers + 1] = function()
    local choice = ns.db.pathProvider or "auto"
    for _, p in ipairs(PROV) do if p[1] == choice then provBtn:SetText(p[2]) end end
    provStatus:SetText(table.concat(ns.Path.Status(), "\n"))
  end

  -- Copy URL: the game cannot open a browser or write to the clipboard, so each button shows the CurseForge address in a box that
  -- is already selected; Ctrl+C copies it.
  Label(f, L["Copy URL:"], 14, -724, "GameFontHighlightSmall"):SetTextColor(0.65, 0.65, 0.65)
  local function UrlButton(label, url, x, y)
    local b = Button(f, label, x, y, 154, function()
      ShowDialog({ text = format(L["%s: press Ctrl+C to copy the CurseForge address, then paste it into a browser."], label), edit = true, default = url,
        maxLetters = 200, yes = L["Close"], onYes = function() return nil end })
    end)
    HoverTip(b, format(L["Copy URL: %s"], label), format(L["Shows the CurseForge address of %s in a box with the text already selected. Press Ctrl+C to copy it and paste it into a browser. Nothing is downloaded or changed."], label), "ANCHOR_RIGHT")
  end
  UrlButton("GatherLite", "https://www.curseforge.com/wow/addons/gatherlite", 14, -742)
  UrlButton("GatherMate2", "https://www.curseforge.com/wow/addons/gathermate2", 171, -742)
  UrlButton("GatherMate2_Data", "https://www.curseforge.com/wow/addons/gathermate2_data", 328, -742)
  for i, p in ipairs(ns.Path.providers) do UrlButton(p.label, "https://www." .. p.url, 14 + (i - 1) * 157, -770) end

  -- The advanced panel is hidden until the player asks for it; the choice is remembered.
  SetAdvanced(ns.db.mk_advanced == true)
  return f
end

-- Opens or closes the marker menu, placing it next to the bar.
function ns.ToggleMarkerMenu()
  if not ns.db then return end
  markerMenu = markerMenu or BuildMarkerMenu()
  if markerMenu:IsShown() then markerMenu:Hide(); return end
  if markerMenu.userMoved then markerMenu:Show(); return end   -- the player dragged it somewhere: leave it there
  markerMenu:ClearAllPoints()
  -- Leave room under the bar (the icons and their distance text sit there) so size and style changes can be watched
  -- live. When the bar is in the lower half of the screen the menu opens above it instead.
  local _, cy = ns.root:GetCenter()
  if type(cy) == "number" and cy < UIParent:GetHeight() / 2 then
    markerMenu:SetPoint("BOTTOM", ns.root, "TOP", 0, 60)
  else
    markerMenu:SetPoint("TOP", ns.root, "BOTTOM", 0, -60)
  end
  markerMenu:Show()
end

-- Builds Grand Compass HUD's page in the game's settings window.
function ns.BuildSettings()
  local panel = CreateFrame("Frame")
  panel.name = "Grand Compass HUD"
  local db = ns.db
  local function bind(key) return function() return db[key] end, function(v) db[key] = v; ns.Apply() end end

  Label(panel, L["Theme Settings"], 16, -14, "GameFontNormalHuge")
  local cmds = Label(panel, "/gcompass [unlock | lock | center | reset | install]",
    16, -44, "GameFontHighlightSmall")
  cmds:SetWidth(210); cmds:SetJustifyH("LEFT"); cmds:SetWordWrap(true)   -- two lines, so the Daylight checkbox beside it never overlaps

  -- Theme row: dropdown + Save + Delete -------------------------------------------------
  Label(panel, L["Theme"], 236, -17, "GameFontNormal")
  local themeBtn, themePopup, themeUpdate
  local saveBtn, delBtn
  local function tip(btn, title, body, anchor)
    btn:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, anchor or "ANCHOR_BOTTOM")
      GameTooltip:SetText(title, 1, 1, 1)
      GameTooltip:AddLine(body, 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  themeBtn, themePopup, themeUpdate = ListDropdown(panel, 316, -12, 124,
    function()
      if ns.DaylightOn() then return L["Daylight (Auto Colors)"] end
      local match = ns.MatchTheme()
      return match and ns.ThemeLabel(match) or L["Custom (Unsaved)"]
    end,
    function()
      local match = ns.MatchTheme()
      local items = {}
      local user = ns.UserThemeNames()
      if #user > 0 then
        items[#items + 1] = { text = L["Saved"], header = true }
        for _, n in ipairs(user) do items[#items + 1] = { text = n, value = n, selected = (n == match) } end
      end
      items[#items + 1] = { text = L["Built-In"], header = true }
      for _, n in ipairs(ns.BuiltinNames) do items[#items + 1] = { text = ns.ThemeLabel(n), value = n, selected = (n == match) } end
      return items
    end,
    function(name) ns.ApplyTheme(name) end,
    "GCHThemePopup", 210)
  tip(themeBtn, L["Theme"], L["A theme sets colors, layout, fonts and icon style together. The ones you saved come first, then the built-in themes. \"Custom (Unsaved)\" means your settings match no theme; Save keeps them as a new one."])

  saveBtn = Button(panel, L["Save"], 472, -12, 70, function()
    if ns.MatchTheme() then return end    -- identical to an existing theme: nothing to save
    ShowDialog({
      text = L["Name your new theme:"], edit = true, default = "", yes = L["Save"],
      onYes = function(name)
        name = strtrim(name)
        if name == "" then return L["Enter a name."] end
        if ns.IsBuiltin(name) then return L["That name belongs to a built-in theme."] end
        local f = GetDialog()
        if ns.db.themes[name] and f.pendingOverwrite ~= name then
          f.pendingOverwrite = name
          return L["A theme with that name exists. Press Save again to overwrite it."]
        end
        ns.SaveTheme(name)
        Refresh()
      end,
    })
  end)
  tip(saveBtn, L["Save Theme"], L["Saves the current look as a new theme. Disabled while your settings already match a theme, and while Daylight is on (its colors change with the clock)."])

  delBtn = Button(panel, L["Delete"], 546, -12, 76, function()
    local name = ns.MatchTheme()
    if not name or ns.IsBuiltin(name) then return end
    ShowDialog({
      text = format(L['Delete theme "%s"?'], name), yes = L["Delete"],
      onYes = function() ns.DeleteTheme(name); Refresh() end,
    })
  end)
  tip(delBtn, L["Delete Theme"], L["Deletes the selected saved theme. Built-in themes cannot be deleted."])

  -- Import and Export share a theme as a line of text.
  local exportBtn = Button(panel, L["Export"], 546, -40, 76, function()
    local name = ns.MatchTheme()
    ShowDialog({
      text = format(L["%s: press Ctrl+C to copy this code, then share it."], name and format(L['Theme "%s"'], ns.ThemeLabel(name)) or L["Your current look"]),
      edit = true, default = ns.ExportTheme(name), yes = L["Done"], maxLetters = 0,
      onYes = function() return nil end,
    })
  end)
  tip(exportBtn, L["Export Theme"], L["Shows a code for the selected theme (or your current look if it matches no theme). Copy it with Ctrl+C to share it. Anyone can paste it into Import."])
  local importBtn = Button(panel, L["Import"], 472, -40, 70, function()
    ShowDialog({
      text = L["Paste a theme code (Ctrl+V):"], edit = true, default = "", yes = L["Import"], maxLetters = 0,
      onYes = function(code)
        local name, err = ns.ImportTheme(code)
        if not name then return err end
        Refresh()
        print("|cffd9bf4dGrand Compass HUD:|r " .. format(L["Imported theme \"%s\". Pick it from the Theme list to use it."], name))
      end,
    })
  end)
  tip(importBtn, L["Import Theme"], L["Adds a theme from a code someone shared. It is saved to your Saved list; pick it there to use it. Fonts are not imported, since they may not exist on your computer."])

  -- Previous / Next walk the whole list (built-in, then saved) and wrap around.
  local function StepTheme(dir)
    local all = {}
    for _, n in ipairs(ns.UserThemeNames()) do all[#all + 1] = n end
    for _, n in ipairs(ns.BuiltinNames) do all[#all + 1] = n end
    local cur = ns.MatchTheme()
    local idx = 0
    for i, n in ipairs(all) do if n == cur then idx = i end end
    if idx == 0 then idx = (dir > 0) and 0 or 1 end   -- unsaved look: Next starts at the first theme, Previous at the last
    ns.ApplyTheme(all[(idx - 1 + dir) % #all + 1])
  end
  tip(Button(panel, "<", 290, -12, 24, function() StepTheme(-1) end), L["Previous Theme"], L["Applies the theme before this one in the list. Wraps around at the start."])
  tip(Button(panel, ">", 444, -12, 24, function() StepTheme(1) end), L["Next Theme"], L["Applies the next theme in the list. Wraps around at the end."])

  local function themeRefresh()
    themeUpdate()
    local match = ns.MatchTheme()
    if match or ns.DaylightOn() then saveBtn:Disable() else saveBtn:Enable() end
    if match and not ns.IsBuiltin(match) then delBtn:Enable() else delBtn:Disable() end
  end
  refreshers[#refreshers + 1] = themeRefresh
  ns.OnSettingsChanged = themeRefresh

  -- Daylight: colors follow the game's clock; every color control is locked while it is on.
  local colorRows = {}
  local dayChk
  dayChk = Check(panel, L["Daylight: Auto Colors"], 236, -46, function() return ns.DaylightOn() end,
    function(v) ns.SetDaylight(v) end)
  dayChk:SetHitRectInsets(0, -200, 0, 0)
  tip(dayChk, L["Daylight: Auto Colors"], L["Colors follow the game's clock, changing every half hour: pale blue noon, warm golden hour, purple dusk, deep blue night. While it is on, every color control is greyed out and the theme list shows Daylight. Layout, fonts and icons are unaffected. Untick it to get your previous colors back. Picking a theme also turns it off."], "ANCHOR_BOTTOM")
  refreshers[#refreshers + 1] = function()
    dayChk.label:SetText(ns.DaylightOn() and L["Daylight On: Colors Locked"] or L["Daylight: Auto Colors"])
    local on = ns.DaylightOn()
    for _, r in ipairs(colorRows) do r.Dim(on) end
    dayChk.label:SetTextColor(on and 1 or 1, on and 0.82 or 1, on and 0.2 or 1)
  end

  -- The settings canvas is ~650 units wide and ~610 tall; columns are sized to fit, with the
  -- vertical space spread out so nothing feels compressed.
  -- Column A: size, font, fade ---------------------------------------------------
  local ax, y = 16, -72
  Header(panel, L["Size & Fade"], ax, y, 196)
  local _, popup = FontDropdown(panel, ax, -108, 196)
  y = -164
  local function S(text, key, a, b, step, fmt, maxFn, tipText)
    local g, set = bind(key)
    fmt = fmt or Plain
    local sl = Slider(panel, text, ax, y, 132, a, b, step, g, set, fmt, true, (fmt == Pct) and 100 or 1, maxFn, ns.defaults[key])
    HoverTip(sl, text, tipText, "ANCHOR_RIGHT")
    y = y - 48
  end
  -- Width's upper bound is the real UI width, so it can span the whole top of the screen.
  S(L["Width"], "width", 200, 1200, 10, Plain, function() return math.max(400, floor(UIParent:GetWidth())) end,
    L["How wide the bar is, in pixels. The largest value is the width of your screen."])
  S(L["Height"], "height", 20, 80, 1, nil, nil, L["How tall the bar is, in pixels. Marker icons are never drawn taller than the bar."])
  S(L["Visible Degrees"], "span", 60, 360, 10, nil, nil, L["How many degrees of the compass fit across the bar. A smaller number zooms in (marks and icons spread out); 360 shows the whole circle at once."])
  S(L["Font Size"], "fontSize", 8, 24, 1, nil, nil, L["The size of the letters and numbers on the bar."])
  S(L["Edge Fade Amount"], "fadeAmount", 0.05, 1, 0.05, Pct, nil, L["How far in from each end the fade reaches, as a share of the bar. Only has an effect while Fade Edges is on."])
  S(L["Background Opacity"], "bgOpacity", 0, 1, 0.05, Pct, nil, L["How solid the bar's background is. 0% hides it completely."])
  S(L["XP Fill Strength"], "xpFillStrength", 0, 1, 0.05, Pct, nil, L["How strong the XP fill's color is. Only has an effect while the XP Bar is on."])
  S(L["Text Outline (0 = Off)"], "outlineWidth", 0, 2, 1, Plain, nil, L["The thickness of the dark outline around text, in pixels. 0 turns the outline off."])

  -- Column B: display toggles + position -----------------------------------------
  local ROW = 24   -- vertical step for every checkbox and color row, in all columns, so the spacing matches
  local bx = 228
  Header(panel, L["Display"], bx, -72, 170)
  y = -108
  local function C(text, key, tipText)
    local g, set = bind(key); local b = Check(panel, text, bx, y, g, set); y = y - ROW
    tip(b, text, tipText, "ANCHOR_RIGHT")
    return b
  end
  C(L["Show Degree Readout"], "showDegrees", L["Shows your heading as a number of degrees (0 to 359, 0 = north) at the center of the bar."])
  C(L["Degrees Inside Bar"], "degreeInline", L["Draws the degree readout inside the bar and shifts the letters to make room. Only matters while Show Degree Readout is on."])
  C(L["Show NE/SE/SW/NW"], "showIntercardinals", L["Shows the diagonal letters between N, E, S and W. Turn off for a cleaner bar."])
  C(L["Show Tick Marks"], "showTicks", L["Draws the small marks along the bar that show degrees between the letters."])
  C(L["Show Number Labels"], "showNumbers", L["Adds degree numbers (30, 60, 120 and so on) between the letters."])
  C(L["Flip Ticks / Letters"], "flipTicks", L["Swaps the sides: letters below and ticks above. Marker icons inside the bar move to the opposite edge too."])
  C(L["Fade Edges (Bar + BG)"], "fadeEdges", L["Fades the letters, ticks and icons out toward the left and right ends of the bar. Edge Fade Amount sets how far in the fade reaches."])
  C(L["Edge Hairlines"], "edgeLines", L["Draws thin lines along the top and bottom edges of the bar, in the Edge Lines color."])
  C(L["Original Icon Colors"], "mk_native", L["Keeps the game's own icon colors (gold quest marks, skulls and so on) on the marker icons instead of tinting them with the icon color. The same setting is in the marker menu under Icon Style."])
  C(L["Glitch Effect In Dungeons"], "glitchFx", L["Plays a short glitch animation when the compass becomes unavailable or comes back. The game withholds your facing inside some instances, so the bar shows a notice there."])
  C(L["Low-CPU Rendering"], "optimize", L["Only redraws the bar when your heading or a marker actually changes, instead of every frame. Leave it on unless you see something not updating."])
  -- Turning the right-click menu off needs a confirmation: unlocking the bar and every marker option live there.
  local rcm = Check(panel, L["Right-Click Menu"], bx, y, function() return db.rightClickMenu ~= false end,
    function(v)
      if v then db.rightClickMenu = true; return end
      ShowDialog({
        text = L["Warning: very important functionality is locked behind the right-click menu: unlocking and moving the bar, centering it, and every quest, rare, treasure and gathering marker option.\n\nIf you turn it off, /gcompass unlock, /gcompass lock, /gcompass center and /gcompass menu still work."],
        yes = L["Disable"],
        onYes = function() db.rightClickMenu = false; Refresh() end,
      })
    end)   -- cancelling leaves the setting unchanged, and the Refresh after this click re-ticks the box
  tip(rcm, L["Right-Click Menu"], L["Right-clicking the bar opens the marker menu: unlock and center the bar and every quest, rare, treasure and gathering option. Turning it off asks for confirmation. /gcompass menu still opens it."], "ANCHOR_RIGHT")
  y = y - ROW

  -- Everything about the XP fill in one place.
  Header(panel, L["Experience Bar"], bx, y - 12, 170)
  y = y - 48
  C(L["XP Bar + Hover Tooltip"], "xpBar", L["Fills the bar with your experience progress toward the next level. Hover the bar to see the numbers."])
  local pulse = Check(panel, L["XP Bar Pulse On Gain"], bx, y, function() return db.xpPulse end,
    function(v) db.xpPulse = v; ns.Apply(); if v then ns.PreviewXPPulse() end end)   -- plays once so you can see it
  tip(pulse, L["XP Bar Pulse On Gain"], L["Briefly brightens the XP fill whenever you gain experience. Ticking it plays the pulse once as a preview."], "ANCHOR_RIGHT")
  y = y - ROW
  local wave = Check(panel, L["XP Edge Wave"], bx, y, function() return db.xpWave ~= false end,
    function(v) db.xpWave = v; ns.UpdateXP() end)
  tip(wave, L["XP Edge Wave"], L["A small liquid ripple along the leading edge of the XP fill. Applies to horizontal bars. Also toggled with /gcompass xpwave."], "ANCHOR_RIGHT")
  y = y - ROW
  -- Style and direction have several states, so each is one button that cycles (a checkbox group
  -- would let you tick two or none).
  local function Cycler(list, key, x, yy, title, body)
    local btn = Button(panel, "", x, yy, 170, function()
      local cur = 1
      for i, f in ipairs(list) do if f[1] == db[key] then cur = i end end
      db[key] = list[cur % #list + 1][1]
      ns.Apply(); Refresh()
    end)
    refreshers[#refreshers + 1] = function()
      local label = list[1][2]
      for _, f in ipairs(list) do if f[1] == db[key] then label = f[2] end end
      btn:SetText(label)
    end
    tip(btn, title, body .. " " .. L["Click to switch to the next option."], "ANCHOR_RIGHT")
    return btn
  end
  Cycler({ { "fadeCenter", L["Style: Fade From Center"] }, { "fadeBottom", L["Style: Fade From Bottom"] }, { "fadeTop", L["Style: Fade From Top"] },
    { "band", L["Style: Short Band"] }, { "full", L["Style: Full Height"] } },
    "xpFillStyle", bx, y, L["XP Fill Style"], L["How the XP color is shaded vertically: fading from the center, bottom or top, as a short band, or filling the full height. XP Fill Strength sets how strong it is."])
  y = y - 28   -- 24 px button + 4 px gap
  Cycler({ { "left", L["Fill: Left To Right"] }, { "edges", L["Fill: From Both Edges"] }, { "center", L["Fill: From Center"] },
    { "up", L["Fill: Bottom To Top"] }, { "down", L["Fill: Top To Bottom"] } },
    "xpFillMode", bx, y, L["XP Fill Direction"], L["Which way the XP fill grows as you gain experience: left to right, from both edges, from the center, bottom to top or top to bottom."])

  -- Column C: colors -------------------------------------------------------------
  local cx = 412
  Header(panel, L["Background"], cx, -72, 232)
  tip(Check(panel, L["Solid"], cx, -108, function() return db.bgMode == "solid" end,
    function() db.bgMode = "solid"; ns.Apply() end), L["Solid Background"], L["A flat plate behind the bar, in the Solid Color."], "ANCHOR_RIGHT")
  tip(Check(panel, L["Gradient"], cx + 84, -108, function() return db.bgMode == "gradient" end,
    function() db.bgMode = "gradient"; ns.Apply() end), L["Gradient Background"], L["A background that is strongest in the middle and fades out toward the ends, using the Gradient Center and Gradient Edge colors."], "ANCHOR_RIGHT")
  local function CRow(...) local r = ColorRow(...); colorRows[#colorRows + 1] = r; return r end
  CRow(panel, L["Solid Color"], "bgSolid", cx, -108 - ROW)
  CRow(panel, L["Gradient Center"], "bgCenter", cx, -108 - 2 * ROW)
  CRow(panel, L["Gradient Edge"], "bgEdge", cx, -108 - 3 * ROW)

  y = -108 - 3 * ROW - 28
  Header(panel, L["Elements"], cx, y, 232)
  y = y - 36
  for _, r in ipairs({
    { L["Text / Numbers"], "textColor" }, { L["E / S / W"], "cardinalColor" }, { L["North"], "northColor" },
    { L["Tick Marks"], "tickColor" }, { L["Center Marker"], "markerColor" }, { L["Degree Readout"], "degreeColor" },
  }) do
    CRow(panel, r[1], r[2], cx, y); y = y - ROW
  end

  -- Marker style: two checkboxes that act as a pair (one is always on).
  tip(Check(panel, L["Marker: Short"], cx, y, function() return db.markerStyle ~= "notch" end,
    function() db.markerStyle = "short"; ns.Apply() end), L["Short Marker"], L["The center marker is a short vertical line over the tick area."], "ANCHOR_RIGHT")
  tip(Check(panel, L["Marker: Notch"], cx + 116, y, function() return db.markerStyle == "notch" end,
    function() db.markerStyle = "notch"; ns.Apply() end), L["Notch Marker"], L["The center marker is a small triangle at the edge of the bar, with no full-height line."], "ANCHOR_RIGHT")
  y = y - ROW - 4

  Header(panel, L["XP & Edge Colors"], cx, y, 232)
  y = y - 36
  CRow(panel, L["XP Bar"], "xpColor", cx, y)
  CRow(panel, L["Edge Lines"], "edgeColor", cx, y - ROW)
  y = y - 2 * ROW - 4
  do
    local g, set = bind("scanlines")
    local sc = Check(panel, L["Scanlines (Bar + Tooltip)"], cx, y, g, set)
    sc:SetHitRectInsets(0, -170, 0, 0)
    tip(sc, L["Scanlines"], L["Thin dark horizontal lines over the bar background and inside the XP tooltip. They drift slowly down. One switch covers both."], "ANCHOR_RIGHT")
    tip(Button(panel, L["Tooltip Colors..."], cx, y - ROW - 4, 232, function() ns.ToggleTipColors() end),
      L["Tooltip Colors"], L["Opens the XP tooltip color panel. By default the tooltip colors follow the theme; there you can pick your own."], "ANCHOR_RIGHT")
  end

  -- Bottom bar: resets -------------------------------------------------------------
  local rule = panel:CreateTexture(nil, "ARTWORK")
  rule:SetPoint("TOPLEFT", 16, -576); rule:SetSize(628, 1); rule:SetColorTexture(unpack(RULE))
  local resetColors = Button(panel, L["Reset Colors"], 16, -588, 120, function() ns.ResetColors() end)
  tip(resetColors, L["Reset Colors"], L["Puts every color, the background opacity, the icon color and the tooltip colors back to the defaults for your faction. Layout, fonts and markers are untouched. Disabled while Daylight is on."], "ANCHOR_TOP")
  refreshers[#refreshers + 1] = function() if ns.DaylightOn() then resetColors:Disable() else resetColors:Enable() end end
  tip(Button(panel, L["Reset Layout/Behavior"], 142, -588, 160, function() ns.ResetBehavior() end),
    L["Reset Layout/Behavior"], L["Puts size, fonts, toggles, XP bar options and icon style back to the defaults (this also locks the bar again). Colors and position are untouched."], "ANCHOR_TOP")
  tip(Button(panel, L["Reset All Settings"], 308, -588, 130, function() ns.Reset() end),
    L["Reset All Settings"], L["Puts every Grand Compass HUD setting back to the defaults, including Daylight and marker options. Your saved themes, recorded gathering spots and Grand Compass HUD's imported gathering data are kept."], "ANCHOR_TOP")
  local xpBtn
  xpBtn = Button(panel, "", 444, -588, 190, function()
    if not ns.BlizzXPFound() then print("|cffd9bf4dGrand Compass HUD:|r " .. L["could not find the default XP bar on this client."]); return end
    ns.db.hideBlizzXP = not ns.db.hideBlizzXP
    ns.ApplyBlizzXP()
    Refresh()
  end)
  refreshers[#refreshers + 1] = function() xpBtn:SetText(format(L["Default XP Bar: %s"], ns.db.hideBlizzXP and L["Hidden"] or L["Shown"])) end
  tip(xpBtn, L["Default XP Bar"], L["Shows or hides the game's own experience bar at the bottom of the screen. Grand Compass HUD includes its own XP tracker (the fill on the bar, with the numbers when you hover it; see XP Bar + Hover Tooltip), so hiding the default one avoids showing the same thing twice. Keep that option on if you hide this bar."], "ANCHOR_TOP")

  panel:SetScript("OnShow", Refresh)
  panel:SetScript("OnHide", function()
    popup:Hide(); themePopup:Hide()
    if dialog then dialog:Hide() end
  end)
  local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
  Settings.RegisterAddOnCategory(category)
  ns.categoryID = category:GetID()
  Refresh()
end


-- Tooltip colors panel ------------------------------------------------------------------------------------------
-- Opened from the main settings. By default the XP tooltip colors follow the theme (with contrast checks);
-- switching "Match Theme Colors" off lets you pick them. A sample tooltip stays up beside it while it is open.
local tipColors
-- Builds the tooltip colors window.
local function BuildTipColors()
  local f = CreateFrame("Frame", "GCHTipColors", UIParent)
  f:SetSize(300, 360); f:SetPoint("CENTER", UIParent, "CENTER", 0, -160)
  f:SetFrameStrata("FULLSCREEN_DIALOG"); f:SetToplevel(true); f:EnableMouse(true); f:SetClampedToScreen(true)
  f:SetMovable(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  f:Hide()
  local b = f:CreateTexture(nil, "BACKGROUND", nil, -1)
  b:SetPoint("TOPLEFT", -1, 1); b:SetPoint("BOTTOMRIGHT", 1, -1); b:SetColorTexture(unpack(BORDER))
  local g = f:CreateTexture(nil, "BACKGROUND"); g:SetAllPoints(); g:SetColorTexture(0.06, 0.06, 0.07, 0.97)
  tinsert(UISpecialFrames, "GCHTipColors")
  f:SetScript("OnHide", function() if ns.TipHide then ns.TipHide(true) end end)
  f:SetScript("OnShow", function() Refresh(); if ns.TipPreview then ns.TipPreview(true) end end)

  Label(f, L["TOOLTIP COLORS"], 14, -12, "GameFontNormalLarge")
  local rule = f:CreateTexture(nil, "ARTWORK")
  rule:SetPoint("TOPLEFT", 14, -36); rule:SetSize(272, 1); rule:SetColorTexture(unpack(RULE))

  local rows = {}
  local auto = Check(f, L["Match Theme Colors"], 14, -50,
    function() return ns.db.tipAuto ~= false end,
    function(v)
      if not v and ns.TipAutoColors then   -- start the custom colors from what the theme gives now
        local a = ns.TipAutoColors()
        ns.db.tipGood = { a.good[1], a.good[2], a.good[3], 1 }
        ns.db.tipRest = { a.rest[1], a.rest[2], a.rest[3], 1 }
        ns.db.tipBg, ns.db.tipEdge, ns.db.tipAccent, ns.db.tipTitle, ns.db.tipText =
          { a.bg[1], a.bg[2], a.bg[3], 1 }, { a.edge[1], a.edge[2], a.edge[3], 1 }, { a.accent[1], a.accent[2], a.accent[3], 1 },
          { a.title[1], a.title[2], a.title[3], 1 }, { a.text[1], a.text[2], a.text[3], 1 }
      end
      ns.db.tipAuto = v
      Refresh(); if ns.TipPreview then ns.TipPreview(false) end
    end)
  auto:SetHitRectInsets(0, -170, 0, 0)
  local note = Label(f, L["On: colors follow the theme and are adjusted so the text stays readable."], 40, -74, "GameFontHighlightSmall")
  note:SetWidth(246); note:SetWordWrap(true); note:SetTextColor(0.65, 0.65, 0.65)
  local y = -112
  for _, r in ipairs({ { L["Background"], "tipBg" }, { L["Border Lines"], "tipEdge" }, { L["Accent / Glow"], "tipAccent" },
    { L["Level Title"], "tipTitle" }, { L["Text"], "tipText" },
    { L["Remaining"], "tipGood" }, { L["Rested"], "tipRest" } }) do
    rows[#rows + 1] = ColorRow(f, r[1], r[2], 14, y, true); y = y - 28
  end
  refreshers[#refreshers + 1] = function()
    local on = ns.db.tipAuto ~= false
    for _, r in ipairs(rows) do r.Dim(on) end
  end
  Button(f, L["Replay Sample"], 14, y - 8, 130, function() if ns.TipPreview then ns.TipPreview(true) end end)
  Button(f, L["Close"], 156, y - 8, 130, function() f:Hide() end)
  f:SetHeight(-y + 44)
  return f
end
-- Refreshes the tooltip colors window's preview after a setting changes.
function ns.TipColorsChanged() if tipColors and tipColors:IsShown() and ns.TipPreview then ns.TipPreview(false) end end
-- Opens or closes the tooltip colors window.
function ns.ToggleTipColors()
  tipColors = tipColors or BuildTipColors()
  if tipColors:IsShown() then tipColors:Hide() else tipColors:Show() end
end

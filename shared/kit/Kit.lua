-- Aurelia UI kit. Every Aurelia addon carries this same file (addon-hub keeps the copies equal),
-- so the addons never depend on each other. Square frames, 1px hairlines, gold corner ticks,
-- underline inputs and flat buttons. No XML templates and no libraries: the same code runs on
-- Retail, Classic and WoW Forever.
-- The suite part at the end gives all installed Aurelia addons ONE round minimap button and ONE
-- /aurelia command. Each addon keeps its own copy of the shared settings in its own
-- SavedVariables; at login the newest copy (by stamp) wins and is written back to all of them.
local ADDON, ns = ...
local K = {}
ns.K = K

local floor, max, min = math.floor, math.max, math.min

-- Angle of the point (x, y) in degrees, 0 to 360. Some clients have no math.atan2.
local function Angle(y, x)
  if x == 0 then return (y >= 0) and 90 or 270 end
  local a = math.deg(math.atan(y / x))
  if x < 0 then
    a = a + 180
  elseif y < 0 then
    a = a + 360
  end
  return a
end
K.Angle = Angle

K.retail = WOW_PROJECT_ID ~= nil and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE
K.ICON = "Interface\\AddOns\\" .. ADDON .. "\\media\\aurelia"

local S = _G.AureliaSuite
if type(S) ~= "table" then
  S = { addons = {}, state = { stamp = -1 } }
  _G.AureliaSuite = S
end
ns.badEvents = ns.badEvents or {}

K.C = {
  bg = { 0.03, 0.03, 0.04, 0.95 },
  panel = { 0.08, 0.08, 0.095, 0.95 },
  line = { 0.78, 0.64, 0.38, 0.45 },
  gold = { 0.92, 0.78, 0.48, 1 },
  text = { 0.92, 0.9, 0.86, 1 },
  dim = { 0.62, 0.6, 0.57, 1 },
  hover = { 1, 0.85, 0.5, 0.1 },
  bad = { 0.95, 0.4, 0.35, 1 },
  good = { 0.5, 0.85, 0.5, 1 },
}
local C = K.C

-- data helpers ------------------------------------------------------------------------------
function K.Defaults(t, d)
  if type(t) ~= "table" then t = {} end
  for k, v in pairs(d) do
    if type(v) == "table" then
      t[k] = K.Defaults(t[k], v)
    elseif t[k] == nil then
      t[k] = v
    end
  end
  return t
end

-- Registers events; one that this client does not have is skipped (and listed in /aurelia test).
function K.On(frame, ...)
  local ok = {}
  for i = 1, select("#", ...) do
    local ev = select(i, ...)
    if pcall(frame.RegisterEvent, frame, ev) then
      ok[ev] = true
    else
      ns.badEvents[#ns.badEvents + 1] = ev
    end
  end
  return ok
end

function K.Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cffe6c77a" .. (ns.title or ADDON) .. ":|r " .. tostring(msg))
end

function K.Secret(v)
  return issecretvalue ~= nil and issecretvalue(v) or false
end

-- A table that may be read. Midnight and WoW Forever can hand out secret tables, and indexing
-- one raises an error.
function K.Readable(t)
  if type(t) ~= "table" then return false end
  if K.Secret(t) then return false end
  if canaccesstable == nil then return true end
  local ok, yes = pcall(canaccesstable, t)
  return ok and yes == true
end

function K.Hex(r, g, b)
  return format("ff%02x%02x%02x", floor((r or 1) * 255 + 0.5), floor((g or 1) * 255 + 0.5), floor((b or 1) * 255 + 0.5))
end

function K.ClassHex(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c then return K.Hex(c.r, c.g, c.b) end
  return "ffd0d0d0"
end

function K.Colored(text, hex)
  return "|c" .. hex .. tostring(text) .. "|r"
end

function K.Plain(s)
  s = tostring(s or "")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
  s = s:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
  return s
end

function K.Money(copper)
  copper = floor(tonumber(copper) or 0)
  local neg = copper < 0
  if neg then copper = -copper end
  local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
  local gs = tostring(g):reverse():gsub("(%d%d%d)", "%1,"):reverse()
  gs = gs:gsub("^,", "")
  local out
  if g > 0 then
    out = format("|cffffd24a%sg|r |cffc8c8d0%ds|r", gs, s)
  elseif s > 0 then
    out = format("|cffc8c8d0%ds|r |cffd09060%dc|r", s, c)
  else
    out = format("|cffd09060%dc|r", c)
  end
  return neg and ("-" .. out) or out
end

function K.Duration(sec)
  sec = floor(tonumber(sec) or 0)
  if sec < 0 then sec = 0 end
  local d, h, m = floor(sec / 86400), floor(sec / 3600) % 24, floor(sec / 60) % 60
  if d > 0 then return format("%dd %dh", d, h) end
  if h > 0 then return format("%dh %dm", h, m) end
  if m > 0 then return format("%dm", m) end
  return format("%ds", sec)
end

function K.CharKey()
  local name = UnitName("player")
  return tostring(name) .. "-" .. tostring(GetRealmName())
end

function K.ItemInfo(x)
  if C_Item and C_Item.GetItemInfo then return C_Item.GetItemInfo(x) end
  if GetItemInfo then return GetItemInfo(x) end
end

function K.ItemInstant(x)
  if C_Item and C_Item.GetItemInfoInstant then return C_Item.GetItemInfoInstant(x) end
  if GetItemInfoInstant then return GetItemInfoInstant(x) end
end

function K.IDFromLink(link)
  if type(link) ~= "string" then return nil end
  return tonumber(link:match("item:(%d+)"))
end

function K.NameFromLink(link)
  if type(link) ~= "string" then return nil end
  return link:match("%[(.-)%]")
end

-- Turns a Blizzard format string ("You receive loot: %s.") into a Lua pattern.
function K.Pattern(fmt)
  if type(fmt) ~= "string" then return nil end
  local p = fmt:gsub("%%(%d)%$", "%%")
  p = p:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
  p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. p .. "$"
end

-- Calls fn(tooltip, itemID, data) for every item tooltip, on every client. When the client
-- hides the tooltip data from addons, the item comes from the tooltip itself.
function K.HookItemTooltip(fn)
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
      if not tt then return end
      local id = K.Readable(data) and data.id or nil
      if type(id) == "number" and not K.Secret(id) then
        fn(tt, id, data)
        return
      end
      if not tt.GetItem then return end
      local ok, _, link = pcall(tt.GetItem, tt)
      if ok and not K.Secret(link) then
        local other = K.IDFromLink(link)
        if other then fn(tt, other) end
      end
    end)
    return
  end
  local key = "__aurelia" .. ADDON
  local function hook(tt)
    if not tt or not tt.HookScript then return end
    tt:HookScript("OnTooltipSetItem", function(self)
      if self[key] then return end
      local _, link = self:GetItem()
      if K.Secret(link) then return end
      local id = K.IDFromLink(link)
      if id then
        self[key] = true
        fn(self, id)
      end
    end)
    tt:HookScript("OnTooltipCleared", function(self) self[key] = nil end)
  end
  hook(GameTooltip)
  hook(ItemRefTooltip)
end

function K.TooltipLines(tt, data)
  local out = {}
  if K.Readable(data) and K.Readable(data.lines) then
    for _, l in ipairs(data.lines) do
      if K.Readable(l) then
        local t = l.leftText
        if type(t) == "string" and not K.Secret(t) then out[#out + 1] = t end
      end
    end
    if #out > 0 then return out end
  end
  local name = tt and tt.GetName and tt:GetName()
  if name then
    for i = 1, (tt:NumLines() or 0) do
      local fs = _G[name .. "TextLeft" .. i]
      local t = fs and fs:GetText()
      if type(t) == "string" and not K.Secret(t) then out[#out + 1] = t end
    end
  end
  return out
end

-- Asks the game for /played without the two chat lines it prints. Shared by all Aurelia addons
-- through one global, so two of them asking at login never leave a chat function swapped.
-- Classic prints through ChatFrame_DisplayTimePlayed, Midnight through ChatFrameUtil.
function K.RequestPlayed()
  if not RequestTimePlayed then return end
  local P = _G.AureliaPlayedHush
  if type(P) ~= "table" then
    P = {}
    _G.AureliaPlayedHush = P
  end
  if (P.until_ or 0) > GetTime() then return end
  P.until_ = GetTime() + 5
  if not P.saved then
    local saved, stub = {}, function() end
    local function hush(tbl, key)
      if type(tbl) == "table" and type(tbl[key]) == "function" then
        saved[#saved + 1] = { tbl, key, tbl[key] }
        tbl[key] = stub
      end
    end
    hush(_G, "ChatFrame_DisplayTimePlayed")
    hush(_G.ChatFrameUtil, "DisplayTimePlayed")
    if #saved > 0 then
      P.saved = saved
      C_Timer.After(3, function()
        for _, s in ipairs(saved) do
          if s[1][s[2]] == stub then s[1][s[2]] = s[3] end
        end
        P.saved = nil
      end)
    end
  end
  RequestTimePlayed()
end

-- widgets ------------------------------------------------------------------------------------
function K.Tex(parent, layer, c)
  local t = parent:CreateTexture(nil, layer or "BACKGROUND")
  t:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
  return t
end

function K.Fill(f, c)
  local t = K.Tex(f, "BACKGROUND", c)
  t:SetAllPoints(f)
  return t
end

function K.Border(f, c, ticks)
  c = c or C.line
  local top = K.Tex(f, "BORDER", c)
  top:SetHeight(1)
  top:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  top:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  local bottom = K.Tex(f, "BORDER", c)
  bottom:SetHeight(1)
  bottom:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  bottom:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  local left = K.Tex(f, "BORDER", c)
  left:SetWidth(1)
  left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  local right = K.Tex(f, "BORDER", c)
  right:SetWidth(1)
  right:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  if ticks then
    for _, p in ipairs({ "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT" }) do
      local h = K.Tex(f, "ARTWORK", C.gold)
      h:SetSize(10, 2)
      h:SetPoint(p, f, p, 0, 0)
      local v = K.Tex(f, "ARTWORK", C.gold)
      v:SetSize(2, 10)
      v:SetPoint(p, f, p, 0, 0)
    end
  end
end

function K.Text(parent, size, color, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  fs:SetFont(STANDARD_TEXT_FONT, size or 12, "")
  local c = color or C.text
  fs:SetTextColor(c[1], c[2], c[3], c[4] or 1)
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  return fs
end

function K.Tip(w, title, text)
  w:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local t = type(title) == "function" and title(self) or title
    GameTooltip:SetText(t or "", C.gold[1], C.gold[2], C.gold[3])
    local body = type(text) == "function" and text(self) or text
    if body then GameTooltip:AddLine(body, C.text[1], C.text[2], C.text[3], true) end
    GameTooltip:Show()
  end)
  w:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function K.Button(parent, label, w, h, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w or 90, h or 22)
  b.bg = K.Fill(b, C.panel)
  K.Border(b, C.line)
  local hl = K.Tex(b, "HIGHLIGHT", C.hover)
  hl:SetAllPoints(b)
  b.label = K.Text(b, 12, C.text, "CENTER")
  b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.label:SetText(label or "")
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  if onClick then
    b:SetScript("OnClick", function(self, btn) onClick(self, btn) end)
  end
  return b
end

function K.Enable(b, on)
  if on then b:Enable() else b:Disable() end
  local c = on and C.text or C.dim
  b.label:SetTextColor(c[1], c[2], c[3], 1)
end

function K.Check(parent, label, get, set, tip)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(14, 14)
  K.Fill(b, C.panel)
  K.Border(b, C.line)
  local mark = K.Tex(b, "ARTWORK", C.gold)
  mark:SetPoint("TOPLEFT", b, "TOPLEFT", 3, -3)
  mark:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -3, 3)
  b.label = K.Text(b, 12)
  b.label:SetPoint("LEFT", b, "RIGHT", 6, 0)
  b.label:SetText(label or "")
  b:SetHitRectInsets(0, -((b.label:GetStringWidth() or 100) + 8), -3, -3)
  function b.Refresh() mark:SetShown(get() and true or false) end
  b:SetScript("OnClick", function()
    set(not get())
    b.Refresh()
  end)
  if tip then K.Tip(b, label, tip) end
  b.Refresh()
  return b
end

function K.Input(parent, w, placeholder, onChange)
  local e = CreateFrame("EditBox", nil, parent)
  e:SetSize(w or 160, 20)
  e:SetAutoFocus(false)
  e:SetFont(STANDARD_TEXT_FONT, 12, "")
  e:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
  e:SetTextInsets(2, 2, 0, 0)
  e:SetMaxLetters(200)
  local u = K.Tex(e, "BORDER", C.line)
  u:SetHeight(1)
  u:SetPoint("BOTTOMLEFT", e, "BOTTOMLEFT", 0, 0)
  u:SetPoint("BOTTOMRIGHT", e, "BOTTOMRIGHT", 0, 0)
  e.ph = K.Text(e, 12, C.dim)
  e.ph:SetPoint("LEFT", e, "LEFT", 2, 0)
  e.ph:SetText(placeholder or "")
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  e:SetScript("OnTextChanged", function(self, user)
    self.ph:SetShown(self:GetText() == "")
    if onChange then onChange(self:GetText(), user) end
  end)
  return e
end

-- the one dropdown of this addon (K.Menu) and the full-screen click catcher behind it
local menu, catcher
function K.CloseMenu()
  if menu then menu:Hide() end
  if catcher then catcher:Hide() end
end

function K.Window(name, title, w, h, pos)
  local f = CreateFrame("Frame", name, UIParent)
  f:SetSize(w, h)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if pos then
      local p, _, rp, x, y = self:GetPoint(1)
      pos.p, pos.rp, pos.x, pos.y = p, rp, x, y
    end
  end)
  -- Escape or x closes the window: an open dropdown must not stay behind and eat the next click
  f:HookScript("OnHide", function() K.CloseMenu() end)
  f:ClearAllPoints()
  if pos and pos.p then
    f:SetPoint(pos.p, UIParent, pos.rp or pos.p, pos.x or 0, pos.y or 0)
  else
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  end
  K.Fill(f, C.bg)
  K.Border(f, C.line, true)
  f.title = K.Text(f, 14, C.gold)
  f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
  f.title:SetText(title)
  f.close = K.Button(f, "x", 22, 20, function() f:Hide() end)
  f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -8)
  local rule = K.Tex(f, "BORDER", C.line)
  rule:SetHeight(1)
  rule:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -36)
  rule:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -36)
  if name and UISpecialFrames then tinsert(UISpecialFrames, name) end
  f:Hide()
  return f
end

function K.Tabs(parent, names, onSelect, y)
  local tabs = {}
  local x = 12
  for i, n in ipairs(names) do
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(22)
    b.fs = K.Text(b, 12, C.dim, "CENTER")
    b.fs:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.fs:SetText(n)
    b:SetWidth(max(64, (b.fs:GetStringWidth() or 50) + 20))
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y or -42)
    x = x + b:GetWidth() + 4
    b.line = K.Tex(b, "ARTWORK", C.gold)
    b.line:SetHeight(2)
    b.line:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
    b.line:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
    local hl = K.Tex(b, "HIGHLIGHT", C.hover)
    hl:SetAllPoints(b)
    b:SetScript("OnClick", function() tabs.Select(i) end)
    tabs[i] = b
  end
  function tabs.Select(i)
    for j, b in ipairs(tabs) do
      local on = j == i
      b.line:SetShown(on)
      local c = on and C.gold or C.dim
      b.fs:SetTextColor(c[1], c[2], c[3], 1)
    end
    tabs.current = i
    onSelect(i)
  end
  return tabs
end

-- A scrolling list that reuses a fixed set of row frames. update(row, item, index) fills a row.
function K.List(parent, rowH, makeRow, update)
  local L = CreateFrame("Frame", nil, parent)
  L.rows, L.data, L.offset, L.visible = {}, {}, 0, 0
  L:EnableMouseWheel(true)
  local bar = CreateFrame("Slider", nil, L)
  bar:SetWidth(8)
  bar:SetPoint("TOPRIGHT", L, "TOPRIGHT", 0, 0)
  bar:SetPoint("BOTTOMRIGHT", L, "BOTTOMRIGHT", 0, 0)
  bar:SetOrientation("VERTICAL")
  bar:SetMinMaxValues(0, 0)
  bar:SetValueStep(1)
  if bar.SetObeyStepOnDrag then bar:SetObeyStepOnDrag(true) end
  K.Fill(bar, C.panel)
  local thumb = bar:CreateTexture(nil, "OVERLAY")
  thumb:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 0.7)
  thumb:SetSize(8, 28)
  bar:SetThumbTexture(thumb)
  L.bar = bar
  function L.Layout()
    local n = max(1, floor((L:GetHeight() or 0) / rowH))
    for i = #L.rows + 1, n do
      local r = makeRow(L, i)
      r:SetHeight(rowH)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", L, "TOPLEFT", 0, -(i - 1) * rowH)
      r:SetPoint("RIGHT", bar, "LEFT", -4, 0)
      L.rows[i] = r
    end
    L.visible = n
    L.Refresh()
  end
  function L.SetData(data)
    L.data = data or {}
    L.Refresh()
  end
  function L.Refresh()
    local n, data = L.visible, L.data
    local maxo = max(0, #data - n)
    if L.offset > maxo then L.offset = maxo end
    if L.offset < 0 then L.offset = 0 end
    bar:SetMinMaxValues(0, maxo)
    bar:SetValue(L.offset)
    bar:SetShown(maxo > 0)
    for i, r in ipairs(L.rows) do
      local item = data[L.offset + i]
      if i <= n and item ~= nil then
        r:Show()
        update(r, item, L.offset + i)
      else
        r:Hide()
      end
    end
  end
  bar:SetScript("OnValueChanged", function(_, v)
    v = floor((v or 0) + 0.5)
    if v ~= L.offset then
      L.offset = v
      L.Refresh()
    end
  end)
  L:SetScript("OnMouseWheel", function(_, d) bar:SetValue(L.offset - (d or 0) * 3) end)
  L:SetScript("OnSizeChanged", function() L.Layout() end)
  L:SetScript("OnShow", function() L.Layout() end)
  return L
end

function K.Row(parent)
  local r = CreateFrame("Button", nil, parent)
  local hl = K.Tex(r, "HIGHLIGHT", C.hover)
  hl:SetAllPoints(r)
  local rule = K.Tex(r, "BORDER", { C.line[1], C.line[2], C.line[3], 0.12 })
  rule:SetHeight(1)
  rule:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
  rule:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
  return r
end

function K.Menu(anchor, items)
  if not menu then
    catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN")
    catcher:Hide()
    menu = CreateFrame("Frame", nil, UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    K.Fill(menu, C.bg)
    K.Border(menu, C.line)
    menu.buttons = {}
    menu:Hide()
    catcher:SetScript("OnClick", function() K.CloseMenu() end)
  end
  local w = 140
  for i, it in ipairs(items) do
    local b = menu.buttons[i]
    if not b then
      b = CreateFrame("Button", nil, menu)
      b:SetHeight(20)
      local hl = K.Tex(b, "HIGHLIGHT", C.hover)
      hl:SetAllPoints(b)
      b.fs = K.Text(b, 12)
      b.fs:SetPoint("LEFT", b, "LEFT", 8, 0)
      menu.buttons[i] = b
    end
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", menu, "TOPLEFT", 1, -1 - (i - 1) * 20)
    b:SetPoint("RIGHT", menu, "RIGHT", -1, 0)
    b.fs:SetText((it.checked and "|cffe6c77a+|r " or "  ") .. tostring(it.text))
    b:SetScript("OnClick", function()
      K.CloseMenu()
      if it.func then it.func() end
    end)
    b:Show()
    w = max(w, (b.fs:GetStringWidth() or 0) + 24)
  end
  for i = #items + 1, #menu.buttons do menu.buttons[i]:Hide() end
  menu:SetSize(w, #items * 20 + 2)
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  catcher:Show()
  menu:Show()
end

-- options() returns { { value = v, text = "..." }, ... }
function K.Select(parent, w, options, get, set)
  local b = K.Button(parent, "", w, 22)
  b.label:ClearAllPoints()
  b.label:SetPoint("LEFT", b, "LEFT", 8, 0)
  b.label:SetPoint("RIGHT", b, "RIGHT", -18, 0)
  b.label:SetJustifyH("LEFT")
  local arrow = K.Text(b, 10, C.gold, "RIGHT")
  arrow:SetPoint("RIGHT", b, "RIGHT", -6, 0)
  arrow:SetText("v")
  function b.Refresh()
    local v, txt = get(), nil
    for _, o in ipairs(options()) do
      if o.value == v then txt = o.text end
    end
    b.label:SetText(txt or tostring(v or "-"))
  end
  b:SetScript("OnClick", function(self)
    local items = {}
    for _, o in ipairs(options()) do
      local val = o.value
      items[#items + 1] = { text = o.text, checked = val == get(), func = function()
        set(val)
        b.Refresh()
      end }
    end
    K.Menu(self, items)
  end)
  b.Refresh()
  return b
end

function K.Confirm(text, onAccept)
  local key = ADDON:upper() .. "_CONFIRM"
  if not StaticPopupDialogs[key] then
    StaticPopupDialogs[key] = {
      text = "%s", button1 = YES, button2 = NO, timeout = 0, whileDead = 1, hideOnEscape = 1, preferredIndex = 3,
      OnAccept = function(self, data) if type(data) == "function" then data() end end,
    }
  end
  StaticPopup_Show(key, text, nil, onAccept)
end

local copy
function K.CopyBox(title, text)
  if not copy then
    copy = K.Window(ADDON .. "CopyBox", title, 560, 400)
    copy:SetFrameStrata("DIALOG")
    local hint = K.Text(copy, 11, C.dim)
    hint:SetPoint("BOTTOMLEFT", copy, "BOTTOMLEFT", 14, 10)
    hint:SetText("Ctrl+A, Ctrl+C to copy. Esc closes.")
    local sf = CreateFrame("ScrollFrame", nil, copy)
    sf:SetPoint("TOPLEFT", copy, "TOPLEFT", 14, -46)
    sf:SetPoint("BOTTOMRIGHT", copy, "BOTTOMRIGHT", -14, 28)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetFont(STANDARD_TEXT_FONT, 12, "")
    eb:SetTextColor(C.text[1], C.text[2], C.text[3], 1)
    eb:SetWidth(530)
    eb:SetMaxLetters(0)
    eb:SetScript("OnEscapePressed", function() copy:Hide() end)
    sf:SetScrollChild(eb)
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, d)
      local v = self:GetVerticalScroll() - (d or 0) * 40
      v = max(0, min(v, self:GetVerticalScrollRange() or 0))
      self:SetVerticalScroll(v)
    end)
    copy.eb = eb
  end
  copy.title:SetText(title)
  copy.eb:SetText(text or "")
  copy:Show()
  copy.eb:SetFocus()
  copy.eb:HighlightText()
end

-- suite: one round minimap button and /aurelia for every Aurelia addon ------------------------
local function Short(title)
  return (tostring(title or ""):gsub("^Aurelia:%s*", ""))
end

local function SuiteApply()
  local st = S.state
  for _, e in ipairs(S.addons) do
    e.opt.angle, e.opt.hide, e.opt.stamp = st.angle, st.hide, st.stamp
  end
  if S.button then
    S.button.place()
    S.button:SetShown(not st.hide)
  end
end

local function SuiteSet(key, value)
  if S.state[key] == value then return end
  S.state[key] = value
  S.state.stamp = time()
  SuiteApply()
end

local function SuiteMenu(owner, btn)
  local list = S.addons
  if #list == 1 then
    list[1].click(btn)
    return
  end
  local items = {}
  for _, e in ipairs(list) do
    items[#items + 1] = { text = Short(e.title), func = function() e.click(btn) end }
  end
  K.Menu(owner, items)
end

local function SuiteTooltip(self)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:SetText("Aurelia", C.gold[1], C.gold[2], C.gold[3])
  for _, e in ipairs(S.addons) do
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(Short(e.title), C.gold[1], C.gold[2], C.gold[3])
    local body = e.tip
    if type(body) == "function" then
      local ok, v = pcall(body)
      body = ok and v or nil
    end
    if type(body) == "string" then
      body = body:gsub("%s*Click to open%. Drag to move%.", "")
      if body ~= "" then GameTooltip:AddLine(body, C.text[1], C.text[2], C.text[3], true) end
    end
  end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Click: open an addon.  Drag: move.  /aurelia", C.dim[1], C.dim[2], C.dim[3], true)
  GameTooltip:Show()
end

-- The button is the Aurelia sigil itself: the gold ring is in the picture, no Blizzard border.
function K.SuiteButton()
  local b = CreateFrame("Button", "AureliaSuiteMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  local ic = b:CreateTexture(nil, "ARTWORK")
  ic:SetTexture(K.ICON)
  ic:SetAllPoints(b)
  b.icon = ic
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetTexture(K.ICON)
  hl:SetAllPoints(b)
  if hl.SetBlendMode then hl:SetBlendMode("ADD") end
  if hl.SetAlpha then hl:SetAlpha(0.3) end
  function b.place()
    local a = math.rad(S.state.angle or 210)
    local r = (Minimap:GetWidth() or 140) / 2 + 6
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
  end
  -- a small press, like the game's own minimap buttons
  b:SetScript("OnMouseDown", function()
    ic:ClearAllPoints()
    ic:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    ic:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
  end)
  b:SetScript("OnMouseUp", function()
    ic:ClearAllPoints()
    ic:SetAllPoints(b)
  end)
  b:SetScript("OnDragStart", function(self)
    GameTooltip:Hide()
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local s = Minimap:GetEffectiveScale() or 1
      if mx and my and cx and cy and s > 0 then
        SuiteSet("angle", floor(Angle(cy / s - my, cx / s - mx) + 0.5) % 360)
      end
    end)
  end)
  b:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    ic:ClearAllPoints()
    ic:SetAllPoints(b)
  end)
  b:SetScript("OnClick", function(self, btn)
    GameTooltip:Hide()
    SuiteMenu(self, btn)
  end)
  b:SetScript("OnEnter", SuiteTooltip)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  S.button = b
  return b
end

-- Checks every installed Aurelia addon in the real client: opens and closes each window, builds
-- each tooltip line, and lists events this client does not have. The report can be copied.
function K.SelfTest()
  local out, okc, total = {}, 0, 0
  local function check(name, fn)
    total = total + 1
    local ok, err = pcall(fn)
    if ok then
      okc = okc + 1
      out[#out + 1] = "ok    " .. name
    else
      out[#out + 1] = "FAIL  " .. name .. ": " .. tostring(err)
    end
  end
  local okb, ver, build, _, iface = pcall(GetBuildInfo)
  local head = { format("client %s (%s), interface %s", tostring(okb and ver), tostring(okb and build), tostring(okb and iface)) }
  check("minimap button", function() assert(S.button, "no button") end)
  check("minimap angle", function()
    assert(floor(Angle(1, 0)) == 90 and floor(Angle(0, -1)) == 180 and floor(Angle(-1, 0)) == 270, "angle math")
  end)
  for _, e in ipairs(S.addons) do
    local t = Short(e.title)
    check(t .. ": open window", function() e.click("LeftButton") end)
    check(t .. ": close window", function() e.click("LeftButton") end)
    if type(e.tip) == "function" then
      check(t .. ": minimap tooltip", function() assert(type(e.tip()) == "string", "no text") end)
    end
    if e.bad and #e.bad > 0 then
      out[#out + 1] = "info  " .. t .. ": not on this client (skipped): " .. table.concat(e.bad, ", ")
    end
  end
  tinsert(head, 1, format("Aurelia self-test: %d of %d checks ok", okc, total))
  K.Print(head[1] .. ((okc == total) and "" or "  (copy the report and send it)"))
  K.CopyBox("Aurelia self-test", table.concat(head, "\n") .. "\n\n" .. table.concat(out, "\n"))
end

function K.SuiteCommand(msg)
  local cmd = strtrim(tostring(msg or "")):lower()
  if cmd == "test" then
    K.SelfTest()
  elseif cmd == "minimap" then
    SuiteSet("hide", not S.state.hide)
  else
    local names = {}
    for _, e in ipairs(S.addons) do names[#names + 1] = Short(e.title) end
    K.Print("installed: " .. (#names > 0 and table.concat(names, ", ") or "-"))
    K.Print("/aurelia test  check every Aurelia addon in this game")
    K.Print("/aurelia minimap  the Aurelia minimap button on/off")
  end
end

if SlashCmdList and not SlashCmdList.AURELIASUITE then
  SLASH_AURELIASUITE1 = "/aurelia"
  SlashCmdList.AURELIASUITE = function(msg) K.SuiteCommand(msg) end
end

-- Every addon calls this once. There is only one button for the whole suite; the value returned
-- answers :SetShown/:Show/:Hide/:IsShown like a button and changes the shared setting.
function K.MinimapButton(icon, opt, onClick, tipTitle, tipText)
  if type(opt) ~= "table" then opt = {} end
  local e = { addon = ADDON, title = tipTitle or ns.title or ADDON, tip = tipText, click = onClick, opt = opt, bad = ns.badEvents }
  for i = #S.addons, 1, -1 do
    if S.addons[i].addon == ADDON then table.remove(S.addons, i) end
  end
  S.addons[#S.addons + 1] = e
  table.sort(S.addons, function(a, b) return Short(a.title) < Short(b.title) end)
  local st = tonumber(opt.stamp) or 0
  if st > (S.state.stamp or -1) then
    S.state = { angle = tonumber(opt.angle) or 210, hide = opt.hide and true or false, stamp = st }
  end
  if not S.button and Minimap then K.SuiteButton() end
  SuiteApply()
  local proxy = {}
  function proxy:SetShown(v) SuiteSet("hide", not v) end
  function proxy:Show() SuiteSet("hide", false) end
  function proxy:Hide() SuiteSet("hide", true) end
  function proxy:IsShown() return not S.state.hide end
  return proxy
end

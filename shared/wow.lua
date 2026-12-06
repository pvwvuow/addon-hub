-- Aurelia CI: a small fake World of Warcraft client for Lua 5.1 (no game needed).
--   lua wow.lua smoke          load the addon in the current folder (its .toc), log in, run every
--                              slash command, run every widget handler, fire every event it uses
--   lua wow.lua tests/t1.lua   same login, then run that test file (the harness is the global W)
-- FLAVOR=retail|classic decides which APIs exist, so both code paths of an addon get exercised.
-- Strict on purpose: unknown widget methods, unknown events, bad SetPoint anchors, non-string
-- SetText, frame templates and leaked globals all fail the run, like they would break in game.
local FLAVOR = os.getenv("FLAVOR") or "retail"
local RETAIL = FLAVOR == "retail"
W = {
  flavor = FLAVOR, retail = RETAIL, now = 1765000000, clock = 1000, chat = {}, frames = {},
  timers = {}, tickers = {}, popups = {}, reloaded = false, sounds = 0, warnings = {}, meta = {},
  fired = 0, screens = 0, playedRequests = 0, ttHooks = {}, bankOpen = false, cvars = { scriptProfile = "0" },
}
local W = W
local unpack = unpack or table.unpack

function W.ok(c, msg) if not c then error("check failed: " .. tostring(msg), 2) end end
function W.eq(a, b, msg) if a ~= b then error("check failed: " .. tostring(msg) .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")", 2) end end

-- Lua helpers the game provides --------------------------------------------------------------
format = string.format
tinsert = table.insert
tremove = table.remove
sort = table.sort
strlower, strupper, strsub, strlen, strrep = string.lower, string.upper, string.sub, string.len, string.rep
strfind, strmatch, gsub, strbyte, strchar = string.find, string.match, string.gsub, string.byte, string.char
floor, ceil, abs, max, min = math.floor, math.ceil, math.abs, math.max, math.min
mod = math.fmod
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function strtrim(s) s = tostring(s or ""); return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function strjoin(sep, ...) return table.concat({ ... }, sep) end
function strsplit(sep, s, limit)
  local out, start = {}, 1
  while true do
    if limit and #out == limit - 1 then out[#out + 1] = s:sub(start); break end
    local i, j = s:find(sep, start, true)
    if not i then out[#out + 1] = s:sub(start); break end
    out[#out + 1] = s:sub(start, i - 1)
    start = j + 1
  end
  return unpack(out)
end
function tContains(t, v) for _, x in pairs(t) do if x == v then return true end end return false end
function CopyTable(t) local o = {} for k, v in pairs(t) do o[k] = type(v) == "table" and CopyTable(v) or v end return o end
function date(f, t) return os.date(f, t or W.now) end
function time(t) if t then return os.time(t) end return W.now end
function GetServerTime() return W.now end
function GetTime() return W.clock end
function debugprofilestop() return W.clock * 1000 end
if RETAIL then function issecretvalue() return false end end

-- widgets -----------------------------------------------------------------------------------
local POINTS = { TOPLEFT = 1, TOPRIGHT = 1, BOTTOMLEFT = 1, BOTTOMRIGHT = 1, TOP = 1, BOTTOM = 1, LEFT = 1, RIGHT = 1, CENTER = 1 }
local STRATA = { BACKGROUND = 1, LOW = 1, MEDIUM = 1, HIGH = 1, DIALOG = 1, FULLSCREEN = 1, FULLSCREEN_DIALOG = 1, TOOLTIP = 1 }
local LAYERS = { BACKGROUND = 1, BORDER = 1, ARTWORK = 1, OVERLAY = 1, HIGHLIGHT = 1 }
local SCRIPTS = {}
for s in ([[OnEvent OnUpdate OnShow OnHide OnClick OnEnter OnLeave OnMouseDown OnMouseUp OnMouseWheel
  OnDragStart OnDragStop OnSizeChanged OnValueChanged OnTextChanged OnEnterPressed OnEscapePressed
  OnEditFocusGained OnEditFocusLost OnTabPressed OnChar OnKeyDown OnKeyUp OnTooltipSetItem
  OnTooltipCleared OnDoubleClick OnCursorChanged OnEnable OnDisable OnVerticalScroll
  OnScrollRangeChanged OnLoad OnHyperlinkClick OnHyperlinkEnter OnHyperlinkLeave]]):gmatch("%S+") do SCRIPTS[s] = true end
local FTYPES = { Frame = 1, Button = 1, CheckButton = 1, EditBox = 1, ScrollFrame = 1, Slider = 1, StatusBar = 1,
  GameTooltip = 1, Cooldown = 1, MessageFrame = 1, ScrollingMessageFrame = 1, Model = 1, PlayerModel = 1 }

local Widget = {}
local WMT = { __index = function(t, k)
  local m = Widget[k]
  if m ~= nil then return m end
  if type(k) == "string" and k:find("^[A-Z]") then
    error("widget method " .. k .. " does not exist on " .. tostring(rawget(t, "_otype")), 2)
  end
end }

local function New(otype, name, parent)
  local o = setmetatable({ _otype = otype, _name = name, _parent = parent, _shown = true, _w = 0, _h = 0,
    _scripts = {}, _events = {}, _points = {}, _enabled = true, _value = 0, _min = 0, _max = 0,
    _lines = {}, _checked = false }, WMT)
  W.frames[#W.frames + 1] = o
  if name then _G[name] = o end
  return o
end
W.New = New

local function noop() end
for n in ([[SetFrameStrata SetToplevel SetClampedToScreen EnableMouse EnableMouseWheel SetMovable
  RegisterForDrag RegisterForClicks StartMoving StopMovingOrSizing SetUserPlaced SetAlpha SetScale
  SetFontObject SetJustifyH SetJustifyV SetWordWrap SetNonSpaceWrap SetMaxLines SetTexture SetTexCoord
  SetDrawLayer SetBlendMode SetDesaturated SetAutoFocus SetFocus ClearFocus SetMaxLetters SetNumeric
  SetMultiLine SetCursorPosition HighlightText SetTextInsets SetValueStep SetObeyStepOnDrag SetOrientation
  SetHitRectInsets SetHorizontalScroll UpdateScrollChildRect SetID SetAttribute SetMouseClickEnabled
  SetMouseMotionEnabled SetPropagateKeyboardInput EnableKeyboard Raise Lower SetResizable SetResizeBounds
  StartSizing SetClipsChildren SetIgnoreParentAlpha SetAtlas SetRotation SetSnapToPixelGrid
  SetTexelSnappingBias SetFading SetHistoryLines SetNormalFontObject SetHighlightFontObject
  SetDisabledFontObject SetNormalTexture SetHighlightTexture SetPushedTexture SetDisabledTexture
  SetShadowOffset SetShadowColor SetSpacing SetIndentedWordWrap SetFixedFrameStrata SetFixedFrameLevel
  SetDontSavePosition SetDuration SetLooping Play Stop SetFromAlpha SetToAlpha SetMinResize SetMaxResize
  SetTimeVisible SetInsertMode SetFrameLevel SetBackdrop SetBackdropColor SetBackdropBorderColor]]):gmatch("%S+") do
  Widget[n] = noop
end

local function num(v, what, lvl) if type(v) ~= "number" then error(what .. " must be a number (got " .. type(v) .. ")", lvl or 3) end end
local function checkText(t)
  local ty = type(t)
  if t ~= nil and ty ~= "string" and ty ~= "number" then error("SetText needs a string (got " .. ty .. ")", 3) end
end

function Widget:Run(s, ...) local fn = self._scripts[s]; if fn then return fn(self, ...) end end
function Widget:GetObjectType() return self._otype end
function Widget:IsObjectType(t) return self._otype == t end
function Widget:GetName() return self._name end
function Widget:GetParent() return self._parent end
function Widget:SetParent(p) self._parent = p end
function Widget:GetFrameLevel() return 1 end
function Widget:SetScript(s, fn)
  if not SCRIPTS[s] then error("unknown script handler " .. tostring(s), 2) end
  if s == "OnTooltipSetItem" and RETAIL then error("OnTooltipSetItem does not exist on Retail (use TooltipDataProcessor)", 2) end
  if fn ~= nil and type(fn) ~= "function" then error("SetScript needs a function or nil", 2) end
  self._scripts[s] = fn
end
function Widget:GetScript(s) return self._scripts[s] end
function Widget:HookScript(s, fn)
  if not SCRIPTS[s] then error("unknown script handler " .. tostring(s), 2) end
  if s == "OnTooltipSetItem" and RETAIL then error("OnTooltipSetItem does not exist on Retail (use TooltipDataProcessor)", 2) end
  local old = self._scripts[s]
  if old then self._scripts[s] = function(...) old(...); fn(...) end else self._scripts[s] = fn end
end
function Widget:RegisterEvent(ev)
  if not W.EVENTS[ev] then error("Attempt to register unknown event \"" .. tostring(ev) .. "\"", 2) end
  self._events[ev] = true
end
function Widget:RegisterUnitEvent(ev) return self:RegisterEvent(ev) end
function Widget:UnregisterEvent(ev) self._events[ev] = nil end
function Widget:UnregisterAllEvents() self._events = {} end
function Widget:IsEventRegistered(ev) return self._events[ev] == true end
function Widget:Show() if not self._shown then self._shown = true; self:Run("OnShow") end end
function Widget:Hide() if self._shown then self._shown = false; self:Run("OnHide") end end
function Widget:SetShown(v) if v then self:Show() else self:Hide() end end
function Widget:IsShown() return self._shown end
function Widget:IsVisible()
  local o = self
  while o do if not o._shown then return false end; o = o._parent end
  return true
end
function Widget:SetPoint(p, a, b, c, d)
  if not POINTS[p] then error("SetPoint: bad point " .. tostring(p), 2) end
  local rel, rp, x, y
  if a == nil or type(a) == "number" then
    x, y = a, b
  else
    rel = a
    if type(rel) == "string" then rel = _G[rel] end
    if type(rel) ~= "table" then error("SetPoint: bad relative frame", 2) end
    if rel == self then error("SetPoint: a frame cannot be anchored to itself", 2) end
    if type(b) == "string" then
      if not POINTS[b] then error("SetPoint: bad relative point " .. b, 2) end
      rp, x, y = b, c, d
    else
      rp, x, y = p, b, c
    end
  end
  if x ~= nil and type(x) ~= "number" then error("SetPoint: x must be a number", 2) end
  if y ~= nil and type(y) ~= "number" then error("SetPoint: y must be a number", 2) end
  self._points[#self._points + 1] = { p, rel, rp or p, x or 0, y or 0 }
end
function Widget:ClearAllPoints() self._points = {} end
function Widget:SetAllPoints(rel) self._points = { { "TOPLEFT", rel, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", rel, "BOTTOMRIGHT", 0, 0 } } end
function Widget:GetNumPoints() return #self._points end
function Widget:GetPoint(i) local q = self._points[i or 1]; if q then return q[1], q[2], q[3], q[4], q[5] end end
function Widget:SetWidth(w) num(w, "SetWidth"); self._w = w end
function Widget:SetHeight(h) num(h, "SetHeight"); self._h = h end
function Widget:SetSize(w, h) num(w, "SetSize width"); num(h, "SetSize height"); self._w, self._h = w, h end
function Widget:GetWidth() if self._w > 0 then return self._w end; if self._parent then return self._parent:GetWidth() end; return 800 end
function Widget:GetHeight() if self._h > 0 then return self._h end; if self._parent then return self._parent:GetHeight() end; return 600 end
function Widget:GetSize() return self:GetWidth(), self:GetHeight() end
function Widget:GetCenter() return 500, 400 end
function Widget:GetLeft() return 100 end
function Widget:GetRight() return 900 end
function Widget:GetTop() return 700 end
function Widget:GetBottom() return 100 end
function Widget:GetEffectiveScale() return 1 end
function Widget:GetScale() return 1 end
function Widget:GetAlpha() return 1 end
function Widget:GetRegions() end
function Widget:GetChildren() end
function Widget:CreateTexture(name, layer)
  if layer ~= nil and not LAYERS[layer] then error("CreateTexture: bad layer " .. tostring(layer), 2) end
  return New("Texture", name, self)
end
function Widget:CreateFontString(name, layer)
  if layer ~= nil and not LAYERS[layer] then error("CreateFontString: bad layer " .. tostring(layer), 2) end
  return New("FontString", name, self)
end
function Widget:CreateAnimationGroup() return New("AnimationGroup", nil, self) end
function Widget:CreateAnimation() return New("Animation", nil, self) end
function Widget:IsPlaying() return false end
function Widget:SetColorTexture(r, g, b, a) num(r, "SetColorTexture r"); num(g, "SetColorTexture g"); num(b, "SetColorTexture b") end
function Widget:SetVertexColor(r, g, b, a) num(r, "SetVertexColor r"); num(g, "SetVertexColor g"); num(b, "SetVertexColor b") end
function Widget:SetTextColor(r, g, b, a) num(r, "SetTextColor r"); num(g, "SetTextColor g"); num(b, "SetTextColor b") end
function Widget:SetFont(path, size, flags)
  if type(path) ~= "string" then error("SetFont: font path must be a string", 2) end
  num(size, "SetFont size")
  if flags ~= nil and type(flags) ~= "string" then error("SetFont: flags must be a string", 2) end
  return true
end
function Widget:SetText(t)
  checkText(t)
  self._text = t ~= nil and tostring(t) or nil
  if self._otype == "EditBox" then self:Run("OnTextChanged", false) end
end
function Widget:SetFormattedText(f, ...) self:SetText(format(f, ...)) end
function Widget:GetText() if self._otype == "EditBox" then return self._text or "" end; return self._text end
function Widget:GetNumber() return tonumber(self._text) or 0 end
function Widget:GetStringWidth() return #(self._text or "") * 6 end
function Widget:GetStringHeight() return 12 end
function Widget:HasFocus() return false end
function Widget:SetMinMaxValues(a, b) num(a, "SetMinMaxValues min"); num(b, "SetMinMaxValues max"); self._min, self._max = a, b; if self._value < a then self:SetValue(a) elseif self._value > b then self:SetValue(b) end end
function Widget:GetMinMaxValues() return self._min, self._max end
function Widget:SetValue(v)
  num(v, "SetValue")
  if v < self._min then v = self._min end
  if v > self._max then v = self._max end
  if v ~= self._value then self._value = v; self:Run("OnValueChanged", v, false) end
end
function Widget:GetValue() return self._value end
function Widget:SetThumbTexture(t) self._thumb = t end
function Widget:GetThumbTexture() return self._thumb end
function Widget:SetChecked(v) self._checked = v and true or false end
function Widget:GetChecked() return self._checked end
function Widget:Enable() self._enabled = true end
function Widget:Disable() self._enabled = false end
function Widget:SetEnabled(v) self._enabled = v and true or false end
function Widget:IsEnabled() return self._enabled end
function Widget:Click(btn) if self._enabled then self:Run("OnClick", btn or "LeftButton", false) end end
function Widget:SetFontString(fs) self._fs = fs end
function Widget:GetFontString() return self._fs end
function Widget:SetScrollChild(c) self._child = c end
function Widget:GetScrollChild() return self._child end
function Widget:SetVerticalScroll(v) num(v, "SetVerticalScroll"); self._vs = v end
function Widget:GetVerticalScroll() return self._vs or 0 end
function Widget:GetVerticalScrollRange() return 0 end
-- tooltip
function Widget:SetOwner(owner, anchor) if type(owner) ~= "table" then error("SetOwner needs a frame", 2) end; self._owner = owner end
function Widget:IsOwned(f) return self._owner == f end
function Widget:GetOwner() return self._owner end
function Widget:AddLine(t, r, g, b, wrap) checkText(t); self._lines[#self._lines + 1] = t and tostring(t) or "" end
function Widget:AddDoubleLine(l, r) checkText(l); checkText(r); self._lines[#self._lines + 1] = tostring(l or "") .. "  " .. tostring(r or "") end
function Widget:ClearLines() self._lines = {}; self._itemName, self._itemLink = nil, nil; self:Run("OnTooltipCleared") end
function Widget:NumLines() return #self._lines end
function Widget:GetItem() return self._itemName, self._itemLink end
function Widget:SetItemByID(id) num(id, "SetItemByID"); W.showItem(self, id) end
function Widget:SetHyperlink(link) local id = tonumber(tostring(link):match("item:(%d+)")); if id then W.showItem(self, id) end end
function Widget:AddMessage(t) checkText(t); W.chat[#W.chat + 1] = tostring(t) end

function CreateFrame(t, name, parent, template)
  if not FTYPES[t] then error("CreateFrame: unknown frame type " .. tostring(t), 2) end
  if template ~= nil and template ~= "BackdropTemplate" then
    error("CreateFrame: template " .. tostring(template) .. " is not allowed (templates differ between game clients)", 2)
  end
  if parent ~= nil and type(parent) ~= "table" then error("CreateFrame: bad parent", 2) end
  if name ~= nil and type(name) ~= "string" then error("CreateFrame: name must be a string", 2) end
  return New(t, name, parent)
end

UIParent = New("Frame", "UIParent")
UIParent._w, UIParent._h = 1920, 1080
Minimap = New("Frame", "Minimap", UIParent)
Minimap._w, Minimap._h = 140, 140
WorldFrame = New("Frame", "WorldFrame")
GameTooltip = New("GameTooltip", "GameTooltip", UIParent)
ItemRefTooltip = New("GameTooltip", "ItemRefTooltip", UIParent)
for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
  for i = 1, 30 do
    local fs = New("FontString", tt._name .. "TextLeft" .. i, tt)
    local tip = tt
    rawset(fs, "GetText", function() return tip._lines[i] end)
  end
end
DEFAULT_CHAT_FRAME = New("ScrollingMessageFrame", "ChatFrame1", UIParent)
UIErrorsFrame = New("MessageFrame", "UIErrorsFrame", UIParent)
RaidWarningFrame = New("MessageFrame", "RaidWarningFrame", UIParent)
for _, n in ipairs({ "GameFontNormal", "GameFontHighlight", "GameFontNormalSmall", "GameFontHighlightSmall",
  "GameFontDisable", "GameFontNormalLarge", "ChatFontNormal", "NumberFontNormal" }) do _G[n] = New("Font", nil) end
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
UISpecialFrames = {}
SlashCmdList = {}
StaticPopupDialogs = {}
YES, NO, OKAY, CANCEL, ACCEPT, CLOSE = "Yes", "No", "Okay", "Cancel", "Accept", "Close"
function StaticPopup_Show(which, a, b, data)
  local d = StaticPopupDialogs[which]
  if type(d) ~= "table" then error("StaticPopup_Show: no dialog " .. tostring(which), 2) end
  local f = New("Frame", nil, UIParent)
  W.popups[#W.popups + 1] = { which = which, data = data, frame = f, text = a }
  return f
end
function StaticPopup_Hide() end
function W.acceptPopups()
  for _ = 1, 3 do
    local list = W.popups
    W.popups = {}
    if #list == 0 then return end
    for _, p in ipairs(list) do
      local d = StaticPopupDialogs[p.which]
      if d.OnAccept then d.OnAccept(p.frame, p.data) end
    end
  end
end
function ReloadUI() W.reloaded = true end
function PlaySound(id) num(id, "PlaySound id", 2); W.sounds = W.sounds + 1 end
function PlaySoundFile() W.sounds = W.sounds + 1 end
SOUNDKIT = { RAID_WARNING = 8959, IG_MAINMENU_OPEN = 850, IG_MAINMENU_CLOSE = 851, U_CHAT_SCROLL_BUTTON = 1115 }
ChatTypeInfo = { RAID_WARNING = { r = 1, g = 0.28, b = 0 }, SYSTEM = { r = 1, g = 1, b = 0 } }
function RaidNotice_AddMessage(frame, text, info)
  checkText(text)
  if type(info) ~= "table" or type(info.r) ~= "number" then error("RaidNotice_AddMessage needs a color table", 2) end
  W.warnings[#W.warnings + 1] = text
end
function Screenshot() W.screens = W.screens + 1 end
function InCombatLockdown() return false end
function IsShiftKeyDown() return false end
function IsControlKeyDown() return false end
function IsAltKeyDown() return false end
function GetCursorPosition() return 560, 420 end
function GetLocale() return "enUS" end
function GetCurrentRegion() return 3 end
WOW_PROJECT_MAINLINE, WOW_PROJECT_CLASSIC = 1, 2
WOW_PROJECT_ID = RETAIL and 1 or 2
function GetBuildInfo() if RETAIL then return "12.1.7", "60000", "Dec 1 2026", 120107 end return "1.60.1", "60000", "Dec 1 2026", 16001 end
function GetCVar(k) return W.cvars[k] end
function SetCVar(k, v) W.cvars[k] = tostring(v); return true end
C_CVar = { GetCVar = GetCVar, SetCVar = SetCVar }

-- timers ------------------------------------------------------------------------------------
local function handle(t) t.Cancel = function(self) self.cancelled = true end; t.IsCancelled = function(self) return self.cancelled == true end; return t end
C_Timer = {
  After = function(d, fn) num(d, "C_Timer.After delay", 2); if type(fn) ~= "function" then error("C_Timer.After needs a function", 2) end; W.timers[#W.timers + 1] = handle({ fn = fn }) end,
  NewTimer = function(d, fn) num(d, "C_Timer.NewTimer delay", 2); local t = handle({ fn = fn }); W.timers[#W.timers + 1] = t; return t end,
  NewTicker = function(d, fn, n) num(d, "C_Timer.NewTicker delay", 2); if type(fn) ~= "function" then error("C_Timer.NewTicker needs a function", 2) end; local t = handle({ fn = fn }); W.tickers[#W.tickers + 1] = t; return t end,
}
function W.flush(rounds)
  for _ = 1, rounds or 6 do
    local list = W.timers
    W.timers = {}
    if #list == 0 then return end
    for _, t in ipairs(list) do if not t.cancelled then t.fn(t) end end
  end
end
function W.tick(n)
  for _ = 1, n or 1 do
    W.now, W.clock = W.now + 1, W.clock + 1
    local list = {}
    for _, t in ipairs(W.tickers) do list[#list + 1] = t end
    for _, t in ipairs(list) do if not t.cancelled then t.fn(t) end end
  end
end

-- the character ----------------------------------------------------------------------------
W.level, W.money, W.zone, W.subzone, W.guild = 60, 1234567, "Elwynn Forest", "Goldshire", nil
function UnitName(u) if u == "player" then return "Testchar", nil end return nil end
function UnitClass() return "Mage", "MAGE", 8 end
function UnitLevel() return W.level end
function UnitRace() return "Human", "Human", 1 end
function UnitFactionGroup() return "Alliance", "Alliance" end
function UnitGUID(u) if u == "player" then return "Player-1-00000001" end end
function UnitSex() return 2 end
function UnitIsDeadOrGhost() return false end
function GetRealmName() return "Testrealm" end
function GetNormalizedRealmName() return "Testrealm" end
function GetMoney() return W.money end
function IsInInstance() return false, "none" end
function GetZoneText() return W.zone end
function GetRealZoneText() return W.zone end
function GetSubZoneText() return W.subzone end
function GetMinimapZoneText() return W.subzone end
function GetGuildInfo() return W.guild end
function IsInGuild() return W.guild ~= nil end
function GetMaxPlayerLevel() return RETAIL and 90 or 60 end
C_Map = { GetBestMapForUnit = function() return 1429 end, GetMapInfo = function() return { name = W.zone } end }
RAID_CLASS_COLORS = {}
for c, v in pairs({ MAGE = { 0.25, 0.78, 0.92 }, WARRIOR = { 0.78, 0.61, 0.43 }, PRIEST = { 1, 1, 1 }, ROGUE = { 1, 0.96, 0.41 },
  HUNTER = { 0.67, 0.83, 0.45 }, WARLOCK = { 0.53, 0.53, 0.93 }, DRUID = { 1, 0.49, 0.04 }, PALADIN = { 0.96, 0.55, 0.73 },
  SHAMAN = { 0, 0.44, 0.87 }, DEATHKNIGHT = { 0.77, 0.12, 0.23 }, MONK = { 0, 1, 0.6 }, DEMONHUNTER = { 0.64, 0.19, 0.79 }, EVOKER = { 0.2, 0.58, 0.5 } }) do
  RAID_CLASS_COLORS[c] = { r = v[1], g = v[2], b = v[3], colorStr = format("ff%02x%02x%02x", v[1] * 255, v[2] * 255, v[3] * 255) }
end
function RequestTimePlayed() W.playedRequests = W.playedRequests + 1 end
function ChatFrame_DisplayTimePlayed() W.playedPrinted = (W.playedPrinted or 0) + 1 end
W.origPlayed = ChatFrame_DisplayTimePlayed

-- items, bags, mail -------------------------------------------------------------------------
W.items = {
  [6948] = { name = "Hearthstone", q = 1, class = 15 },
  [2589] = { name = "Linen Cloth", q = 1, class = 7 },
  [14047] = { name = "Runecloth", q = 1, class = 7 },
  [14468] = { name = "Pattern: Runecloth Bag", q = 2, class = 9, lines = { "Requires Tailoring (260)", "Use: Teaches you how to sew a Runecloth Bag." } },
  [14046] = { name = "Runecloth Bag", q = 2, class = 1 },
  [19019] = { name = "Thunderfury, Blessed Blade of the Windseeker", q = 5, class = 2 },
  [2770] = { name = "Copper Ore", q = 1, class = 7 },
}
local QHEX = { [0] = "ff9d9d9d", "ffffffff", "ff1eff00", "ff0070dd", "ffa335ee", "ffff8000" }
function W.link(id)
  local it = W.items[id] or { name = "Item " .. id, q = 1 }
  return format("|c%s|Hitem:%d::::::::60:::::|h[%s]|h|r", QHEX[it.q or 1], id, it.name)
end
local function itemArg(x)
  if type(x) == "number" then return x end
  if type(x) == "string" then return tonumber(x:match("item:(%d+)")) or tonumber(x) end
end
local function ItemInfo(x)
  local id = itemArg(x)
  local it = id and W.items[id]
  if not it then return nil end
  return it.name, W.link(id), it.q or 1, 60, 1, "Type", "Sub", 20, "", 134400, 0, it.class or 0, it.sub or 0
end
local function ItemInstant(x)
  local id = itemArg(x)
  local it = id and W.items[id]
  if not it then return nil end
  return id, "Type", "Sub", "", 134400, it.class or 0, it.sub or 0
end
if RETAIL then
  C_Item = { GetItemInfo = ItemInfo, GetItemInfoInstant = ItemInstant, GetItemCount = function() return 0 end,
    GetItemIconByID = function() return 134400 end, GetItemNameByID = function(id) local it = W.items[id]; return it and it.name end }
else
  GetItemInfo = ItemInfo
  GetItemInfoInstant = ItemInstant
  function GetItemCount() return 0 end
  function GetItemIcon() return 134400 end
end
function W.showItem(tt, id)
  tt:ClearLines()
  local it = W.items[id]
  tt._itemName, tt._itemLink = it and it.name or ("Item " .. id), W.link(id)
  tt._lines[1] = tt._itemName
  if it and it.lines then for _, l in ipairs(it.lines) do tt._lines[#tt._lines + 1] = l end end
  if RETAIL then
    local data = { type = 0, id = id, lines = {} }
    for i, l in ipairs(tt._lines) do data.lines[i] = { leftText = l } end
    for _, fn in ipairs(W.ttHooks[0] or {}) do fn(tt, data) end
  else
    tt:Run("OnTooltipSetItem")
  end
  return tt._lines
end
if RETAIL then
  Enum = {
    TooltipDataType = { Item = 0, Spell = 1, Unit = 2 },
    PlayerInteractionType = { Banker = 8, MailInfo = 17, AccountBanker = 68 },
    AddOnProfilerMetric = { SessionAverageTime = 0, RecentAverageTime = 1, EncounterAverageTime = 2, LastTime = 3, PeakTime = 4 },
    BagIndex = { Backpack = 0, Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4, ReagentBag = 5,
      CharacterBankTab_1 = 6, CharacterBankTab_2 = 7, CharacterBankTab_3 = 8, CharacterBankTab_4 = 9, CharacterBankTab_5 = 10, CharacterBankTab_6 = 11,
      AccountBankTab_1 = 12, AccountBankTab_2 = 13, AccountBankTab_3 = 14, AccountBankTab_4 = 15, AccountBankTab_5 = 16 },
  }
  TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn)
    if type(fn) ~= "function" then error("AddTooltipPostCall needs a function", 2) end
    W.ttHooks[kind] = W.ttHooks[kind] or {}
    table.insert(W.ttHooks[kind], fn)
  end }
else
  Enum = {}
  BANK_CONTAINER, NUM_BAG_SLOTS, NUM_BANKBAGSLOTS = -1, 4, 6
end
W.bagSlots = RETAIL and { [0] = 16, [1] = 12, [6] = 98, [12] = 98 } or { [0] = 16, [1] = 12, [-1] = 24, [5] = 10 }
W.bagItems = RETAIL and {
  [0] = { [1] = { 6948, 1 }, [3] = { 2589, 20 } }, [1] = { [2] = { 14047, 7 } },
  [6] = { [1] = { 2589, 100 } }, [12] = { [5] = { 2770, 40 } },
} or {
  [0] = { [1] = { 6948, 1 }, [3] = { 2589, 20 } }, [1] = { [2] = { 14047, 7 } },
  [-1] = { [1] = { 2589, 100 } }, [5] = { [4] = { 14468, 1 } },
}
local function isBank(bag) if RETAIL then return bag >= 6 end return bag == -1 or bag >= 5 end
local function numSlots(bag)
  num(bag, "bag id", 3)
  if isBank(bag) and not W.bankOpen then return 0 end
  return W.bagSlots[bag] or 0
end
local function slotItem(bag, slot)
  num(slot, "slot", 3)
  local b = W.bagItems[bag]
  local s = b and b[slot]
  if s and numSlots(bag) >= slot then return s[1], s[2] end
end
if RETAIL then
  C_Container = {
    GetContainerNumSlots = function(b) return numSlots(b) end,
    GetContainerItemInfo = function(b, s)
      local id, n = slotItem(b, s)
      if id then return { itemID = id, stackCount = n, hyperlink = W.link(id), iconFileID = 134400, quality = 1 } end
    end,
  }
else
  function GetContainerNumSlots(b) return numSlots(b) end
  function GetContainerItemInfo(b, s)
    local id, n = slotItem(b, s)
    if id then return 134400, n, false, 1, false, false, W.link(id), false, false, id end
  end
end
W.equip = { [16] = 19019 }
function GetInventoryItemID(u, slot) num(slot, "inventory slot", 2); return W.equip[slot] end
function GetInventoryItemLink(u, slot) local id = W.equip[slot]; return id and W.link(id) end
W.mail = { { days = 2.5, items = { { 2589, 10 } } }, { days = 29, items = {} } }
ATTACHMENTS_MAX_RECEIVE = 16
function GetInboxNumItems() return #W.mail, #W.mail end
function GetInboxHeaderInfo(i)
  local m = W.mail[i]
  if not m then return nil end
  return nil, nil, "Sender", "Subject", 0, 0, m.days, (#m.items > 0) and #m.items or nil, false, false, false, true, false
end
function GetInboxItem(i, a)
  local m = W.mail[i]
  local it = m and m.items[a]
  if not it then return nil end
  local info = W.items[it[1]] or {}
  return info.name, it[1], 134400, it[2], info.q or 1, true
end
function GetInboxItemLink(i, a) local m = W.mail[i]; local it = m and m.items[a]; return it and W.link(it[1]) end

-- addons ------------------------------------------------------------------------------------
W.addons = {
  { name = "Bagnon", title = "Bagnon", loaded = true, enabled = true, mem = 2400, cpu = 0.8 },
  { name = "AdiBags", title = "|cff00ff00AdiBags|r", loaded = true, enabled = true, mem = 1800, cpu = 0.5 },
  { name = "Details", title = "Details! Damage Meter", loaded = true, enabled = true, mem = 9000, cpu = 1.4 },
  { name = "Recount", title = "Recount", loaded = false, enabled = false, mem = 0, reason = "DISABLED" },
  { name = "Ace3", title = "Ace3", loaded = true, enabled = true, mem = 300 },
  { name = "Blizzard_Test", title = "Load on demand", loaded = false, enabled = true, lod = true, mem = 0 },
}
local function findAddon(x)
  if type(x) == "number" then return W.addons[x] end
  for _, a in ipairs(W.addons) do if a.name == x then return a end end
end
local function needAddon(x, what)
  local a = findAddon(x)
  if not a then error(what .. ": unknown addon " .. tostring(x) .. " (wrong argument order?)", 3) end
  return a
end
local AO = {
  GetNumAddOns = function() return #W.addons end,
  GetAddOnInfo = function(x)
    local a = needAddon(x, "GetAddOnInfo")
    return a.name, a.title, "Notes for " .. a.name, a.enabled, a.reason, "INSECURE", false
  end,
  IsAddOnLoaded = function(x) local a = needAddon(x, "IsAddOnLoaded"); return a.loaded, a.loaded end,
  EnableAddOn = function(x, char) needAddon(x, "EnableAddOn").enabled = true end,
  DisableAddOn = function(x, char) needAddon(x, "DisableAddOn").enabled = false end,
  GetAddOnMetadata = function(x, field)
    local a = needAddon(x, "GetAddOnMetadata")
    if type(field) ~= "string" then error("GetAddOnMetadata: field must be a string", 2) end
    if field == "Version" then return "1.0" end
    if field == "Author" then return "Someone" end
  end,
  IsAddOnLoadOnDemand = function(x) return needAddon(x, "IsAddOnLoadOnDemand").lod == true end,
  GetAddOnDependencies = function(x) needAddon(x, "GetAddOnDependencies"); return nil end,
  SaveAddOns = function() end,
}
if RETAIL then
  C_AddOns = AO
  C_AddOns.GetAddOnEnableState = function(x, char)
    local a = needAddon(x, "C_AddOns.GetAddOnEnableState(name, character)")
    return a.enabled and 2 or 0
  end
  C_AddOnProfiler = {
    IsEnabled = function() return true end,
    GetAddOnMetric = function(name, metric) num(metric, "GetAddOnMetric metric", 2); local a = needAddon(name, "GetAddOnMetric"); return a.cpu or 0 end,
  }
else
  for k, v in pairs(AO) do _G[k] = v end
  function GetAddOnEnableState(char, x)
    local a = needAddon(x, "GetAddOnEnableState(character, name)")
    return a.enabled and 2 or 0
  end
  function UpdateAddOnCPUUsage() end
  function GetAddOnCPUUsage(x) return needAddon(x, "GetAddOnCPUUsage").cpu or 0 end
end
function UpdateAddOnMemoryUsage() end
function GetAddOnMemoryUsage(x) return needAddon(x, "GetAddOnMemoryUsage").mem or 0 end

-- resets, lockouts, calendar ----------------------------------------------------------------
W.daily, W.weekly = 36000, 200000
function GetQuestResetTime() return W.daily end
C_DateAndTime = { GetCurrentCalendarTime = function()
  local t = os.date("*t", W.now)
  return { year = t.year, month = t.month, monthDay = t.day, weekday = t.wday, hour = t.hour, minute = t.min }
end }
if RETAIL then
  C_DateAndTime.GetSecondsUntilDailyReset = function() return W.daily end
  C_DateAndTime.GetSecondsUntilWeeklyReset = function() return W.weekly end
end
W.saved = { { name = "Molten Core", reset = 300000, total = 10, done = 4 }, { name = "Onyxia's Lair", reset = 90000, total = 1, done = 1 } }
function GetNumSavedInstances() return #W.saved end
function GetSavedInstanceInfo(i)
  local s = W.saved[i]
  if not s then return nil end
  return s.name, 1234, s.reset, 9, true, false, 0, true, 40, "40 Player", s.total, s.done
end
function RequestRaidInfo() end
C_Calendar = {
  OpenCalendar = function() end,
  SetAbsMonth = function(m, y) num(m, "SetAbsMonth month", 2); num(y, "SetAbsMonth year", 2) end,
  GetMonthInfo = function() local t = os.date("*t", W.now); return { month = t.month, year = t.year, numDays = 31, firstWeekday = 3 } end,
  GetNumDayEvents = function(off, day) num(off, "GetNumDayEvents offset", 2); num(day, "GetNumDayEvents day", 2); return (day % 7 == 0) and 1 or 0 end,
  GetDayEvent = function(off, day, i)
    return { title = "Feast of Winter Veil", calendarType = "HOLIDAY", sequenceType = "ONGOING",
      startTime = { year = 2026, month = 12, monthDay = 16, hour = 10, minute = 0 }, endTime = { year = 2027, month = 1, monthDay = 2, hour = 6, minute = 0 } }
  end,
}
CalendarFrame = nil

-- professions ------------------------------------------------------------------------------
ITEM_MIN_SKILL = "Requires %s (%d)"
W.trade = { { name = "Tailoring", kind = "header" }, { name = "Runecloth Bag", kind = "optimal", item = 14046 }, { name = "Bolt of Linen Cloth", kind = "trivial", item = 2996 } }
if RETAIL then
  function GetProfessions() return 1, 2, nil, nil, 3 end
  local P = { { "Tailoring", 265, 300 }, { "Enchanting", 120, 300 }, { "Cooking", 50, 300 } }
  function GetProfessionInfo(i) local p = P[i]; if p then return p[1], 134400, p[2], p[3], 10, 0, 197 + i, 0, 0, 0, p[1] end end
  C_TradeSkillUI = {
    IsTradeSkillLinked = function() return false end, IsTradeSkillGuild = function() return false end,
    IsNPCCrafting = function() return false end, IsTradeSkillReady = function() return true end,
    GetBaseProfessionInfo = function() return { professionName = "Tailoring", skillLevel = 265, maxSkillLevel = 300, professionID = 197 } end,
    GetChildProfessionInfo = function() return { professionName = "Midnight Tailoring", skillLevel = 40, maxSkillLevel = 100, professionID = 2900 } end,
    GetAllRecipeIDs = function() return { 1001, 1002, 1003 } end,
    GetRecipeInfo = function(id)
      local r = { [1001] = { name = "Runecloth Bag", learned = true }, [1002] = { name = "Bolt of Linen Cloth", learned = true }, [1003] = { name = "Not Learned Yet", learned = false } }
      local x = r[id]
      if x then x.recipeID = id end
      return x
    end,
    GetRecipeOutputItemData = function(id) if id == 1001 then return { itemID = 14046 } end return {} end,
  }
else
  W.skills = { { "Professions", true }, { "Tailoring", false, 265, 300 }, { "Enchanting", false, 120, 300 }, { "Weapon Skills", true }, { "Swords", false, 280, 300 } }
  function GetNumSkillLines() return #W.skills end
  function GetSkillLineInfo(i) local s = W.skills[i]; if s then return s[1], s[2], true, s[3] or 0, 0, 0, s[4] or 0 end end
  function GetTradeSkillLine() return "Tailoring", 265, 300 end
  function GetNumTradeSkills() return #W.trade end
  function GetTradeSkillInfo(i) local t = W.trade[i]; if t then return t.name, t.kind, 0, true end end
  function GetTradeSkillItemLink(i) local t = W.trade[i]; return t and t.item and W.link(t.item) end
  function GetCraftDisplaySkillLine() return "Enchanting", 120, 300 end
  function GetNumCrafts() return 1 end
  function GetCraftInfo(i) if i == 1 then return "Enchant Bracer - Minor Health", "", "optimal", 0, true end end
  function GetCraftItemLink(i) if i == 1 then return "|cffffffff|Henchant:7418|h[Enchant Bracer - Minor Health]|h|r" end end
  function GetTitleText() return "The Fargodeep Mine" end
  W.cleu = { 1, "SWING_DAMAGE", false, "Creature-1", "Kobold Miner", 0, 0, "Player-1-00000001", "Testchar", 0, 0, 12 }
  function CombatLogGetCurrentEventInfo() return unpack(W.cleu) end
end

-- journal bits ------------------------------------------------------------------------------
LOOT_ITEM_SELF = "You receive loot: %s."
LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
LOOT_ITEM_PUSHED_SELF = "You receive item: %s."
LOOT_ITEM_PUSHED_SELF_MULTIPLE = "You receive item: %sx%d."
LOOT_ITEM = "%s receives loot: %s."
if RETAIL then
  function GetAchievementInfo(id) return id, "Level 10", 10, true end
  C_MountJournal = { GetMountInfoByID = function(id) return "Swift White Steed", 23227, 134400 end }
  C_PetJournal = { GetPetInfoByPetID = function(g) return 1, nil, 1, 0, 100, 0, false, "Squirrel" end }
  C_QuestLog = { GetTitleForQuestID = function(id) return "A Threat Within" end }
end

-- events -----------------------------------------------------------------------------------
W.EVENTS = {}
for e in ([[ADDON_LOADED PLAYER_LOGIN PLAYER_LOGOUT PLAYER_ENTERING_WORLD PLAYER_MONEY BAG_UPDATE
  BAG_UPDATE_DELAYED BANKFRAME_OPENED BANKFRAME_CLOSED PLAYERBANKSLOTS_CHANGED PLAYERBANKBAGSLOTS_CHANGED
  MAIL_SHOW MAIL_INBOX_UPDATE MAIL_CLOSED TIME_PLAYED_MSG PLAYER_LEVEL_UP UNIT_INVENTORY_CHANGED
  PLAYER_EQUIPMENT_CHANGED UPDATE_INSTANCE_INFO TRADE_SKILL_SHOW TRADE_SKILL_UPDATE TRADE_SKILL_CLOSE
  SKILL_LINES_CHANGED PLAYER_DEAD ZONE_CHANGED_NEW_AREA ZONE_CHANGED QUEST_TURNED_IN QUEST_COMPLETE
  ENCOUNTER_END CHAT_MSG_LOOT PLAYER_GUILD_UPDATE CALENDAR_UPDATE_EVENT_LIST PLAYER_REGEN_DISABLED
  PLAYER_REGEN_ENABLED PLAYER_XP_UPDATE]]):gmatch("%S+") do W.EVENTS[e] = true end
if RETAIL then
  for e in ([[TRADE_SKILL_LIST_UPDATE TRADE_SKILL_DATA_SOURCE_CHANGED ACHIEVEMENT_EARNED NEW_MOUNT_ADDED
    NEW_PET_ADDED PLAYER_INTERACTION_MANAGER_FRAME_SHOW PLAYER_INTERACTION_MANAGER_FRAME_HIDE]]):gmatch("%S+") do W.EVENTS[e] = true end
else
  for e in ([[CRAFT_SHOW CRAFT_UPDATE CRAFT_CLOSE COMBAT_LOG_EVENT_UNFILTERED]]):gmatch("%S+") do W.EVENTS[e] = true end
end
W.ARGS = {
  PLAYER_ENTERING_WORLD = { false, true }, PLAYER_LEVEL_UP = { 61, 10, 0, 0, 0, 0, 0, 0, 0 },
  TIME_PLAYED_MSG = { 720000, 3600 }, QUEST_TURNED_IN = { 176, 1200, 500 }, ENCOUNTER_END = { 663, "Lucifron", 9, 40, 1 },
  CHAT_MSG_LOOT = { "You receive loot: " .. W.link(19019) .. ".", "Testchar", "", "", "Testchar" },
  ACHIEVEMENT_EARNED = { 6, false }, NEW_MOUNT_ADDED = { 6 }, NEW_PET_ADDED = { "BattlePet-0-000001" },
  PLAYER_GUILD_UPDATE = { "player" }, BAG_UPDATE = { 0 }, PLAYER_EQUIPMENT_CHANGED = { 16, false },
  PLAYERBANKSLOTS_CHANGED = { 1 }, PLAYER_INTERACTION_MANAGER_FRAME_SHOW = { 8 }, PLAYER_INTERACTION_MANAGER_FRAME_HIDE = { 8 },
  UNIT_INVENTORY_CHANGED = { "player" }, ZONE_CHANGED_NEW_AREA = {},
}
W.BEFORE = {
  BANKFRAME_OPENED = function() W.bankOpen = true end,
  PLAYER_INTERACTION_MANAGER_FRAME_SHOW = function() W.bankOpen = true end,
  ZONE_CHANGED_NEW_AREA = function() W.zone = "Westfall" end,
  PLAYER_MONEY = function() W.money = 1000000 * 10000 end,
  PLAYER_GUILD_UPDATE = function() W.guild = "Aurelia Testers" end,
}
function W.fire(ev, ...)
  if not W.EVENTS[ev] then error("the test fired an unknown event " .. tostring(ev), 2) end
  W.fired = W.fired + 1
  for i = 1, #W.frames do
    local f = W.frames[i]
    if f._events[ev] then
      local fn = f._scripts.OnEvent
      if fn then fn(f, ev, ...) end
    end
  end
end

-- addon loading ------------------------------------------------------------------------------
local function lines(cmd)
  local p = io.popen(cmd)
  local out = {}
  for l in p:lines() do out[#out + 1] = l end
  p:close()
  return out
end
local function readToc()
  local tocs = lines("ls *.toc 2>/dev/null")
  if #tocs ~= 1 then error("need exactly one .toc in the repo root") end
  local addon = tocs[1]:gsub("%.toc$", "")
  local files, sv = {}, {}
  for line in io.lines(tocs[1]) do
    line = line:gsub("\r", "")
    local k, v = line:match("^##%s*([^:]+):%s*(.-)%s*$")
    if k then
      W.meta[k] = v
      if k == "SavedVariables" or k == "SavedVariablesPerCharacter" then
        for n in v:gmatch("[^,%s]+") do sv[#sv + 1] = n end
      end
    elseif line:match("%S") and not line:match("^%s*#") then
      files[#files + 1] = (line:gsub("\\", "/"):gsub("^%s+", ""):gsub("%s+$", ""))
    end
  end
  return addon, files, sv
end
function W.load()
  for _, f in ipairs(lines("find . -name '*.lua' -not -path './.git/*' | sort")) do
    local chunk, err = loadfile(f)
    if not chunk then error("Lua 5.1 syntax error: " .. tostring(err)) end
  end
  local addon, files, sv = readToc()
  W.addon, W.sv, W.ns = addon, sv, {}
  W.snapshot = {}
  for k in pairs(_G) do W.snapshot[k] = true end
  for _, f in ipairs(files) do
    local chunk, err = loadfile(f)
    if not chunk then error("cannot load " .. f .. ": " .. tostring(err)) end
    chunk(addon, W.ns)
  end
end
function W.login()
  W.load()
  W.fire("ADDON_LOADED", "Blizzard_SomethingElse")
  W.fire("ADDON_LOADED", W.addon)
  W.fire("PLAYER_LOGIN")
  W.fire("PLAYER_ENTERING_WORLD", true, false)
  W.flush()
end
function W.slashes()
  local out = {}
  for k, v in pairs(_G) do
    if type(k) == "string" and k:match("^SLASH_") and type(v) == "string" then
      local key = k:match("^SLASH_(.-)%d+$")
      if key and SlashCmdList[key] then out[#out + 1] = v end
    end
  end
  table.sort(out)
  return out
end
function W.slash(text)
  local cmd, rest = text:match("^(%S+)%s*(.-)$")
  for k, v in pairs(_G) do
    if type(k) == "string" and k:match("^SLASH_") and type(v) == "string" and v:lower() == cmd:lower() then
      local key = k:match("^SLASH_(.-)%d+$")
      local fn = SlashCmdList[key]
      if type(fn) ~= "function" then error("slash " .. cmd .. " has no SlashCmdList." .. tostring(key)) end
      return fn(rest, DEFAULT_CHAT_FRAME)
    end
  end
  error("no slash command " .. cmd)
end
function W.findText(s)
  for _, f in ipairs(W.frames) do
    if f._otype == "FontString" and type(f._text) == "string" and f._text:find(s, 1, true) then return f end
  end
end
function W.chatHas(s)
  for _, l in ipairs(W.chat) do if l:find(s, 1, true) then return true end end
  return false
end
local HANDLERS = {
  { "OnEnter", false }, { "OnLeave" }, { "OnClick", "LeftButton", false }, { "OnClick", "RightButton", false },
  { "OnMouseWheel", 1 }, { "OnMouseWheel", -1 }, { "OnValueChanged", 1, true }, { "OnTextChanged", true },
  { "OnEnterPressed" }, { "OnEditFocusLost" }, { "OnEscapePressed" }, { "OnDragStart", "LeftButton" },
  { "OnUpdate", 0.05 }, { "OnDragStop" }, { "OnMouseDown", "LeftButton" }, { "OnMouseUp", "LeftButton" },
  { "OnSizeChanged", 300, 200 }, { "OnDoubleClick", "LeftButton" }, { "OnHyperlinkEnter", "item:6948", "[Hearthstone]" },
  { "OnHyperlinkLeave" }, { "OnHyperlinkClick", "item:6948", "[Hearthstone]", "LeftButton" },
}
function W.monkey(from)
  local n, count = #W.frames, 0
  for i = from or 1, n do
    local f = W.frames[i]
    if f._otype == "EditBox" then f._text = "Linen" end
    for _, h in ipairs(HANDLERS) do
      local fn = f._scripts[h[1]]
      if fn then count = count + 1; fn(f, h[2], h[3], h[4]) end
    end
  end
  return count
end
function W.checkLeaks()
  local allowed = {}
  for _, n in ipairs(W.sv) do allowed[n] = true end
  local bad = {}
  for k in pairs(_G) do
    if type(k) == "string" and not W.snapshot[k] and not allowed[k] and not k:match("^SLASH_")
      and not k:match("^BINDING_") and not k:match("^Aurelia") then bad[#bad + 1] = k end
  end
  if #bad > 0 then table.sort(bad); error("the addon leaked globals: " .. table.concat(bad, ", ")) end
  if ChatFrame_DisplayTimePlayed ~= W.origPlayed then error("ChatFrame_DisplayTimePlayed was not restored") end
  for _, n in ipairs(W.sv) do
    if _G[n] ~= nil and type(_G[n]) ~= "table" then error("saved variable " .. n .. " is not a table") end
  end
end

local function smoke()
  W.login()
  local cmds = W.slashes()
  if #cmds == 0 then error("the addon has no slash command") end
  for _, c in ipairs(cmds) do W.slash(c .. " help"); W.slash(c) end
  local runs = W.monkey(1)
  W.acceptPopups()
  W.flush()
  local evs = {}
  for _, f in ipairs(W.frames) do for ev in pairs(f._events) do evs[ev] = true end end
  local list = {}
  for ev in pairs(evs) do list[#list + 1] = ev end
  table.sort(list)
  for _, ev in ipairs(list) do
    if ev ~= "ADDON_LOADED" and ev ~= "PLAYER_LOGIN" and ev ~= "PLAYER_LOGOUT" then
      if W.BEFORE[ev] then W.BEFORE[ev]() end
      W.fire(ev, unpack(W.ARGS[ev] or {}))
    end
  end
  W.flush()
  W.tick(40)
  W.flush()
  for _, c in ipairs(cmds) do W.slash(c) end
  for _, c in ipairs(cmds) do W.slash(c) end
  runs = runs + W.monkey(1)
  W.acceptPopups()
  W.flush()
  W.tick(5)
  for id in pairs(W.items) do
    GameTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    GameTooltip:SetItemByID(id)
  end
  W.fire("PLAYER_LOGOUT")
  W.flush()
  W.checkLeaks()
  print(format("smoke ok: %s on %s (%d widgets, %d events, %d handlers run, %d chat lines)",
    W.addon, W.flavor, #W.frames, W.fired, runs, #W.chat))
end

local mode = arg and arg[1] or "smoke"
local ok, err = xpcall(function()
  if mode == "smoke" then
    smoke()
  else
    W.login()
    dofile(mode)
    W.flush()
    W.checkLeaks()
    print("test ok: " .. mode .. " on " .. W.flavor)
  end
end, debug.traceback)
if not ok then
  print("FAILED on " .. W.flavor .. ": " .. tostring(err))
  os.exit(1)
end

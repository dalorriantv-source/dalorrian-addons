-- Dalorrian's Kill Counter: pick a mob and a number, and a small counter on screen keeps track of your kills.
-- Target a mob and type /kills 100 (or /kills 100 Rock Elemental). /kills help for settings.
--
-- How it counts (WoW: Forever doesn't let addons read the combat log):
--   1) your target and every enemy nameplate are watched; a mob you or your group tagged that goes from alive
--      to dead is a kill (each mob counts once, so clicking its corpse again adds nothing)
--   2) the "<mob> dies, you gain ... experience" line counts any kill the first way missed (a mob that died
--      with no nameplate showing). Grey mobs give no experience, so for those keep enemy nameplates on.

local ADDON, ns = ...
-- (Forever) in dungeons and raids the game hides some values from addons ("secret values"), and touching one
-- is an error. These stand-ins hand back nil instead, so the addon quietly skips what it isn't allowed to see.
local issecretvalue = issecretvalue or function() return false end
local function Unsecret(a, b, c, d, e, ...)
  if issecretvalue(a) then a = nil end
  if issecretvalue(b) then b = nil end
  if issecretvalue(c) then c = nil end
  if issecretvalue(d) then d = nil end
  if issecretvalue(e) then e = nil end
  if select("#", ...) > 0 then return a, b, c, d, e, ... end
  return a, b, c, d, e
end
local function SafeApi(f) return f and function(...) return Unsecret(f(...)) end end
local UnitExists, UnitGUID, UnitName, UnitIsDead, UnitIsPlayer, UnitCanAttack, UnitIsTapDenied, UnitAffectingCombat, UnitPlayerControlled =
  SafeApi(UnitExists), SafeApi(UnitGUID), SafeApi(UnitName), SafeApi(UnitIsDead), SafeApi(UnitIsPlayer), SafeApi(UnitCanAttack),
  SafeApi(UnitIsTapDenied), SafeApi(UnitAffectingCombat), SafeApi(UnitPlayerControlled)

local DB, CDB
local W = "Interface\\Buttons\\WHITE8X8"
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local GOLD = { 1, 0.82, 0 }
local DEFAULTS = { sound = true, scale = 1, shown = true }
local P = ns.print or print
local Tr = ns.Tr or function(s) return s end
local function Say(msg) P("|cffffd100Kill Counter:|r " .. msg) end
local NewFrame = ns.CreateFrame or CreateFrame
local Refresh

local function Key(name) return type(name) == "string" and name:lower():gsub("^%s+", ""):gsub("%s+$", "") or nil end
local function Goals() CDB.goals = CDB.goals or {}; return CDB.goals end
local function Find(name)
  local k = Key(name)
  if not k then return end
  for i, g in ipairs(Goals()) do if Key(g.name) == k then return g, i end end
end

---------------------------------------------------------------------------
-- counting
---------------------------------------------------------------------------
local seen = {}      -- guid -> { name, alive, mine } for mobs we've watched
local counted = {}   -- guid -> true once counted
local recent = {}    -- name key -> list of times a kill was counted one way, so the other way skips it
local function Push(k, how) recent[k] = recent[k] or {}; table.insert(recent[k], { t = GetTime(), how = how }) end
local function Pop(k, how)
  local list = recent[k]
  if not list then return false end
  local now = GetTime()
  for i = #list, 1, -1 do
    if now - list[i].t > 4 then table.remove(list, i)
    elseif list[i].how ~= how then table.remove(list, i); return true end
  end
  return false
end

local function Chime()
  if not DB.sound then return end
  pcall(PlaySound, 888, "Master")   -- the level-up fanfare
end

local function AddKill(name)
  local g = Find(name)
  if not g then return end
  g.count = (g.count or 0) + 1
  if g.count == g.goal then
    Chime()
    Say(string.format(Tr("%s: %d of %d, goal reached!"), g.name, g.count, g.goal))
    if Refresh then Refresh(g) end
  elseif Refresh then Refresh() end
end

-- way 1: a watched mob died
local function Check(unit)
  if not UnitExists(unit) or UnitIsPlayer(unit) then return end
  local guid, name = UnitGUID(unit), UnitName(unit)
  if not guid or not name or counted[guid] then return end
  if not Find(name) then return end
  local s = seen[guid]
  local dead = UnitIsDead(unit)
  if not s then
    if dead then return end   -- already dead the first time we saw it: not a kill we watched
    s = { alive = true }
    seen[guid] = s
  end
  -- yours (or your group's) if it isn't tapped by someone else and it got into a fight
  if UnitIsTapDenied(unit) == false and UnitAffectingCombat(unit) then s.fought = true end
  if dead and s.alive then
    s.alive = false
    if not s.fought and UnitAffectingCombat("player") then s.fought = true end   -- died in one hit, mid-fight
    if s.fought and UnitIsTapDenied(unit) == false and not UnitPlayerControlled(unit) then
      counted[guid] = true
      local k = Key(name)
      if not Pop(k, "death") then Push(k, "death"); AddKill(name) end
    end
  end
end

-- way 2: "<mob> dies, you gain 120 experience."
local xpPattern
local function XpPattern()
  if xpPattern ~= nil then return xpPattern end
  local s = COMBATLOG_XPGAIN_FIRSTPERSON or "%s dies, you gain %d experience."
  s = s:gsub("%%%d+%$", "%%")                                  -- "%1$s" style placeholders
  s = s:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")             -- the text's own dots and brackets, as plain text
  s = s:gsub("%%s", "(.+)"):gsub("%%d", "%%d+")
  xpPattern = "^" .. s
  return xpPattern
end
local function OnXp(msg)
  if type(msg) ~= "string" or issecretvalue(msg) then return end
  local name = msg:match(XpPattern())
  if not name or not Find(name) then return end
  local k = Key(name)
  if not Pop(k, "xp") then Push(k, "xp"); AddKill(name) end
end

---------------------------------------------------------------------------
-- the counter on screen
---------------------------------------------------------------------------
local box = NewFrame("Frame", "KillCounterFrame", UIParent, "BackdropTemplate")
box:SetSize(230, 30)
box:SetFrameStrata("MEDIUM")
box:SetClampedToScreen(true)
box:SetMovable(true)
box:RegisterForDrag("LeftButton")
box:SetScript("OnDragStart", function(self) if DB and not DB.locked then self:StartMoving() end end)
box:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  local p, _, rp, x, y = self:GetPoint()
  DB.pos = { p, rp, x, y }
end)
box:SetBackdrop({ bgFile = W, edgeFile = W, edgeSize = 1 })
box:SetBackdropColor(0.05, 0.05, 0.07, 0.7)
box:SetBackdropBorderColor(0.25, 0.26, 0.3, 0.9)
box:Hide()
local title = box:CreateFontString(nil, "OVERLAY")
title:SetFont(FONT, 11, "OUTLINE")
title:SetPoint("TOPLEFT", 8, -6)
title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
title:SetText("Kill Counter")
local rows = {}
local armed

local function Row(i)
  if rows[i] then return rows[i] end
  local r = CreateFrame("Button", nil, box)
  r:SetSize(214, 22)
  r:SetPoint("TOPLEFT", 8, -22 - (i - 1) * 24)
  r:RegisterForClicks("RightButtonUp")
  r:RegisterForDrag("LeftButton")
  r:SetScript("OnDragStart", function() box:GetScript("OnDragStart")(box) end)
  r:SetScript("OnDragStop", function() box:GetScript("OnDragStop")(box) end)
  r.name = r:CreateFontString(nil, "OVERLAY")
  r.name:SetFont(FONT, 12, "OUTLINE")
  r.name:SetPoint("TOPLEFT", 0, 0)
  r.name:SetWidth(150); r.name:SetJustifyH("LEFT")
  if r.name.SetWordWrap then r.name:SetWordWrap(false) end
  r.num = r:CreateFontString(nil, "OVERLAY")
  r.num:SetFont(FONT, 12, "OUTLINE")
  r.num:SetPoint("TOPRIGHT", 0, 0)
  r.num:SetJustifyH("RIGHT")
  r.track = r:CreateTexture(nil, "BACKGROUND")
  r.track:SetTexture(W); r.track:SetVertexColor(0.15, 0.16, 0.2, 1)
  r.track:SetPoint("BOTTOMLEFT", 0, 2); r.track:SetPoint("BOTTOMRIGHT", 0, 2); r.track:SetHeight(4)
  r.fill = r:CreateTexture(nil, "ARTWORK")
  r.fill:SetTexture(W)
  r.fill:SetPoint("BOTTOMLEFT", 0, 2); r.fill:SetHeight(4)
  r:SetScript("OnClick", function(self)
    -- right-click twice to take a goal off the list
    local g = self.goal
    if not g then return end
    if armed == g then
      armed = nil
      local _, idx = Find(g.name)
      if idx then table.remove(Goals(), idx) end
      Say(string.format(Tr("stopped counting %s"), g.name))
    else
      armed = g
      C_Timer.After(4, function() if armed == g then armed = nil; Refresh() end end)
    end
    Refresh()
  end)
  r:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(self.goal and self.goal.name or "", 1, 1, 1)
    GameTooltip:AddLine(Tr("Right-click twice to remove"), 0.7, 0.7, 0.7)
    if DB and not DB.locked then GameTooltip:AddLine(Tr("Drag to move"), 0.7, 0.7, 0.7) end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  rows[i] = r
  return r
end

local flash
Refresh = function(done)
  if not DB then return end
  local list = Goals()
  if not DB.shown or #list == 0 then box:Hide(); return end
  box:SetScale(DB.scale or 1)
  box:EnableMouse(not DB.locked)
  for i, g in ipairs(list) do
    local r = Row(i)
    r.goal = g
    r:Show()
    local c, goal = g.count or 0, g.goal or 1
    local finished = c >= goal
    r.name:SetText(armed == g and ("|cffff6060" .. Tr("Right-click again to remove") .. "|r") or g.name)
    r.num:SetText(finished and ("|cff40ff40" .. c .. "/" .. goal .. "|r") or (c .. "/" .. goal))
    r.fill:SetWidth(math.max(1, 214 * math.min(1, c / goal)))
    if finished then r.fill:SetVertexColor(0.25, 0.9, 0.3, 1) else r.fill:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0.85) end
    if done == g then
      -- a quick glow on the row that just reached its goal
      flash = flash or box:CreateTexture(nil, "BACKGROUND")
      flash:SetTexture(W); flash:SetVertexColor(0.25, 0.9, 0.3, 0.35)
      flash:ClearAllPoints(); flash:SetPoint("TOPLEFT", r, "TOPLEFT", -6, 2); flash:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 6, -1)
      flash:Show()
      C_Timer.After(1.5, function() if flash then flash:Hide() end end)
    end
  end
  for i = #list + 1, #rows do rows[i]:Hide(); rows[i].goal = nil end
  box:SetHeight(26 + #list * 24)
  box:Show()
end

local function Place()
  box:ClearAllPoints()
  local p = DB and DB.pos
  if p and p[1] then box:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
  else box:SetPoint("RIGHT", UIParent, "RIGHT", -260, 120) end
end

---------------------------------------------------------------------------
-- events
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, e, a1, ...)
  if issecretvalue(a1) then return end
  if e == "ADDON_LOADED" then
    if a1 ~= ADDON then return end
    KillCounterDB = KillCounterDB or {}
    DB = KillCounterDB
    for k, v in pairs(DEFAULTS) do if DB[k] == nil then DB[k] = v end end
    KillCounterCharDB = KillCounterCharDB or {}
    CDB = KillCounterCharDB
    Goals()
  elseif e == "PLAYER_LOGIN" then
    Place(); Refresh()
    ev:RegisterEvent("PLAYER_TARGET_CHANGED")
    ev:RegisterEvent("UNIT_HEALTH")
    ev:RegisterEvent("UNIT_FLAGS")
    ev:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    ev:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
    ev:RegisterEvent("CHAT_MSG_COMBAT_XP_GAIN")
  elseif e == "CHAT_MSG_COMBAT_XP_GAIN" then
    pcall(OnXp, a1)
  elseif e == "PLAYER_TARGET_CHANGED" then
    pcall(Check, "target")
  elseif type(a1) == "string" and (a1 == "target" or a1:find("^nameplate%d")) then
    if #Goals() > 0 then pcall(Check, a1) end
  end
end)
-- a light check twice a second too, in case the game skips a health update on the killing blow
local acc = 0
ev:SetScript("OnUpdate", function(_, el)
  acc = acc + el
  if acc < 0.5 then return end
  acc = 0
  if not CDB or #Goals() == 0 then return end
  pcall(Check, "target")
  if C_NamePlate and C_NamePlate.GetNamePlates then
    local ok, plates = pcall(C_NamePlate.GetNamePlates)
    if ok and plates then
      for _, plate in ipairs(plates) do
        local u = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
        if u and not issecretvalue(u) then pcall(Check, u) end
      end
    end
  end
end)
-- forget old mobs now and then so the list doesn't grow all session
C_Timer.NewTicker(300, function()
  local n = 0
  for _ in pairs(seen) do n = n + 1 end
  if n > 2000 then seen, counted = {}, {} end
end)

---------------------------------------------------------------------------
-- settings (Settings & Help window) and /kills
---------------------------------------------------------------------------
local function SetGoal(n, name)
  if not name or name == "" then
    local ok = UnitExists("target") and not UnitIsPlayer("target") and UnitCanAttack("player", "target")
    name = ok and UnitName("target") or nil
    if not name then Say(Tr("target the mob first, or type its name: /kills 100 Rock Elemental")); return end
  end
  local g = Find(name)
  if g then
    g.goal = n
    Say(string.format(Tr("%s: goal is now %d (%d so far)"), g.name, n, g.count or 0))
  else
    table.insert(Goals(), { name = name, goal = n, count = 0 })
    Say(string.format(Tr("counting %s kills: 0 of %d"), name, n))
  end
  DB.shown = true
  Refresh()
end

ns.HelpConfig = {
  title = "Kill Counter",
  tag = "Kill Counter",
  settings = {
    { header = "Counter" },
    { label = "Show Counter", choices = { { "Show", "show" }, { "Hide", "hide" } },
      get = function() return DB.shown and "show" or "hide" end,
      set = function(v) DB.shown = (v == "show"); Refresh() end },
    { label = "Position", choices = { { "Locked", "lock" }, { "Move It", "move" } },
      tip = "Pick Move It, then drag the counter where you want it.",
      get = function() return DB.locked and "lock" or "move" end,
      set = function(v) DB.locked = (v == "lock") or nil; Refresh() end },
    { label = "Size", choices = { { "Small", 0.85 }, { "Normal", 1 }, { "Big", 1.25 } },
      get = function() return DB.scale or 1 end, set = function(v) DB.scale = v; Refresh() end },
    { header = "Goal Reached" },
    { label = "Sound", choices = { { "On", "on" }, { "Off", "off" } },
      tip = "The level-up fanfare plays when a counter reaches its goal.",
      get = function() return DB.sound and "on" or "off" end,
      set = function(v) DB.sound = (v == "on"); if DB.sound then Chime() end end },
    { header = "General" },
  },
  notes = {
    { v = "1.0.0", "First release: target a mob and type /kills 100, and a small counter on screen keeps track of your kills, with a sound when you reach your goal. Count several mobs at once; right-click a row twice to remove it" },
  },
  report = function()
    local parts = {}
    for _, g in ipairs(Goals()) do parts[#parts + 1] = g.name .. " " .. (g.count or 0) .. "/" .. (g.goal or 0) end
    return { "Goals: " .. (#parts > 0 and table.concat(parts, ", ") or "none") }
  end,
}

function KillCounter_OnCompartmentClick() if ns.OpenHelp then ns.OpenHelp() end end

local function Help()
  Say(Tr("count your kills of any mob."))
  P("  /kills 100   (" .. Tr("target a mob first: count 100 of them") .. ")")
  P("  /kills 100 Rock Elemental   (" .. Tr("or name the mob") .. ")")
  P("  /kills reset Rock Elemental   (" .. Tr("back to 0") .. ")")
  P("  /kills remove Rock Elemental   (" .. Tr("stop counting it") .. ")")
  P("  /kills clear   (" .. Tr("remove every counter") .. ")")
  P("  /kills show | hide | help")
end

SLASH_KILLCOUNTER1 = "/kills"
SLASH_KILLCOUNTER2 = "/killcounter"
SlashCmdList.KILLCOUNTER = function(msg)
  if not DB then return end
  msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local cmd, rest = msg:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local n = tonumber(cmd)
  if n and n >= 1 then
    SetGoal(math.floor(n), rest)
  elseif cmd == "reset" then
    local g = Find(rest ~= "" and rest or UnitName("target"))
    if g then g.count = 0; Say(string.format(Tr("%s back to 0"), g.name)); Refresh() else Say(Tr("no counter for that mob")) end
  elseif cmd == "remove" or cmd == "delete" then
    local g, idx = Find(rest ~= "" and rest or UnitName("target"))
    if idx then table.remove(Goals(), idx); Say(string.format(Tr("stopped counting %s"), g.name)); Refresh() else Say(Tr("no counter for that mob")) end
  elseif cmd == "clear" then
    CDB.goals = {}; Say(Tr("all counters removed")); Refresh()
  elseif cmd == "show" then
    DB.shown = true; Refresh()
  elseif cmd == "hide" then
    DB.shown = false; Refresh()
  elseif cmd == "help" or cmd == "settings" or cmd == "options" then
    if ns.OpenHelp then ns.OpenHelp() end
  else
    Help()
  end
end

-- Dalorrian's Kill Counter: pick a mob and a number, and a small counter on screen keeps track of your kills.
-- Target a mob and type /kills 100 (or /kills 100 Rock Elemental). /kills help for settings.
-- (1.1.0) /kills plan: the Leveling Plan, where to grind for your level and how many kills to the next one.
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
local planRecent = {}   -- (1.1.0) the same, for Leveling Plan kills
-- true the first time a kill is seen; false when the other way (death or experience line) already counted it
local function Once(tbl, k, how)
  local list = tbl[k]
  if list then
    local now = GetTime()
    for i = #list, 1, -1 do
      if now - list[i].t > 4 then table.remove(list, i)
      elseif list[i].how ~= how then table.remove(list, i); return false end
    end
  end
  tbl[k] = tbl[k] or {}
  table.insert(tbl[k], { t = GetTime(), how = how })
  return true
end
local Plan = {}   -- (1.1.0) Leveling Plan, filled in below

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
  local planMob = Plan.IsMob and Plan.IsMob(guid, name)
  if not planMob and not Find(name) then return end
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
      if Find(name) and Once(recent, k, "death") then AddKill(name) end
      if planMob and Once(planRecent, k, "death") then Plan.Kill() end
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
  if not name then return end
  local k = Key(name)
  if Plan.IsName and Plan.IsName(name) then
    Plan.Sample(msg, name)
    if Once(planRecent, k, "xp") then Plan.Kill() end
  end
  if Find(name) and Once(recent, k, "xp") then AddKill(name) end
end

---------------------------------------------------------------------------
-- the counter on screen
---------------------------------------------------------------------------
local box = NewFrame("Frame", "KillCounterFrame", UIParent, "BackdropTemplate")
-- (1.1.1) bigger and easier to read: a header bar with buttons, a Leveling Plan card, then your kill goals
local BW, PAD = 300, 10
local IW = BW - PAD * 2
box:SetSize(BW, 40)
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
box:SetBackdropColor(0.04, 0.04, 0.06, 0.88)
box:SetBackdropBorderColor(0.3, 0.3, 0.36, 1)
box:Hide()
local band = box:CreateTexture(nil, "BORDER")
band:SetTexture(W); band:SetVertexColor(0.1, 0.1, 0.14, 1)
band:SetPoint("TOPLEFT", 1, -1); band:SetPoint("TOPRIGHT", -1, -1); band:SetHeight(28)
local title = box:CreateFontString(nil, "OVERLAY")
title:SetFont(FONT, 14, "OUTLINE")
title:SetPoint("TOPLEFT", PAD, -8)
title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
title:SetText("Kill Counter")

-- a small flat button
local function Btn(parent, w, h, text, size)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(w, h)
  b:SetBackdrop({ bgFile = W, edgeFile = W, edgeSize = 1 })
  b:SetBackdropColor(0.13, 0.14, 0.19, 1)
  b:SetBackdropBorderColor(0.32, 0.33, 0.4, 1)
  b.text = b:CreateFontString(nil, "OVERLAY")
  b.text:SetFont(FONT, size or 12, "")
  b.text:SetPoint("CENTER")
  b.text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
  b.text:SetText(text)
  b:SetScript("OnEnter", function(self)
    self:SetBackdropColor(0.2, 0.21, 0.28, 1); self:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 0.8)
    if self.tip then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(self.tip, 1, 1, 1, true)
      GameTooltip:Show()
    end
  end)
  b:SetScript("OnLeave", function(self)
    self:SetBackdropColor(0.13, 0.14, 0.19, 1); self:SetBackdropBorderColor(0.32, 0.33, 0.4, 1)
    GameTooltip:Hide()
  end)
  return b
end
local function Label(parent, size, flags)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  fs:SetFont(FONT, size, flags or "")
  fs:SetJustifyH("LEFT")
  if fs.SetWordWrap then fs:SetWordWrap(false) end
  return fs
end
local gear = Btn(box, 22, 20, "?", 13)
gear:SetPoint("TOPRIGHT", -5, -4)
gear.tip = Tr("Settings & Help")
gear:SetScript("OnClick", function() if ns.OpenHelp then ns.OpenHelp() end end)
local goalsHead = Label(box, 10)
goalsHead:SetTextColor(0.6, 0.6, 0.65)
goalsHead:SetText(Tr("KILL GOALS"))

local rows = {}
local armed

local function Row(i)
  if rows[i] then return rows[i] end
  local r = CreateFrame("Button", nil, box)
  r:SetSize(IW, 30)
  r:RegisterForClicks("RightButtonUp")
  r:RegisterForDrag("LeftButton")
  r:SetScript("OnDragStart", function() box:GetScript("OnDragStart")(box) end)
  r:SetScript("OnDragStop", function() box:GetScript("OnDragStop")(box) end)
  r.hl = r:CreateTexture(nil, "BACKGROUND")
  r.hl:SetTexture(W); r.hl:SetVertexColor(1, 1, 1, 0.05)
  r.hl:SetPoint("TOPLEFT", -4, 1); r.hl:SetPoint("BOTTOMRIGHT", 4, -1); r.hl:Hide()
  r.name = Label(r, 14, "OUTLINE")
  r.name:SetPoint("TOPLEFT", 0, -2)
  r.name:SetWidth(IW - 80)
  r.num = r:CreateFontString(nil, "OVERLAY")
  r.num:SetFont(FONT, 14, "OUTLINE")
  r.num:SetPoint("TOPRIGHT", 0, -2)
  r.num:SetJustifyH("RIGHT")
  r.track = r:CreateTexture(nil, "BORDER")
  r.track:SetTexture(W); r.track:SetVertexColor(0.16, 0.17, 0.22, 1)
  r.track:SetPoint("BOTTOMLEFT", 0, 4); r.track:SetPoint("BOTTOMRIGHT", 0, 4); r.track:SetHeight(6)
  r.fill = r:CreateTexture(nil, "ARTWORK")
  r.fill:SetTexture(W)
  r.fill:SetPoint("BOTTOMLEFT", 0, 4); r.fill:SetHeight(6)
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
    self.hl:Show()
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(self.goal and self.goal.name or "", 1, 1, 1)
    GameTooltip:AddLine(Tr("Right-click twice to remove"), 0.7, 0.7, 0.7)
    if DB and not DB.locked then GameTooltip:AddLine(Tr("Drag to move"), 0.7, 0.7, 0.7) end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
  rows[i] = r
  return r
end

local flash
Refresh = function(done)
  if not DB then return end
  local list = Goals()
  local planH = Plan.Draw and Plan.Draw() or 0
  if not DB.shown or (#list == 0 and planH == 0) then box:Hide(); return end
  box:SetScale(DB.scale or 1)
  box:EnableMouse(not DB.locked)
  local y = -36 - planH
  if #list > 0 and planH > 0 then
    goalsHead:ClearAllPoints(); goalsHead:SetPoint("TOPLEFT", PAD, y); goalsHead:Show()
    y = y - 16
  else
    goalsHead:Hide()
  end
  for i, g in ipairs(list) do
    local r = Row(i)
    r.goal = g
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", PAD, y)
    y = y - 32
    r:Show()
    local c, goal = g.count or 0, g.goal or 1
    local finished = c >= goal
    r.name:SetText(armed == g and ("|cffff6060" .. Tr("Right-click again to remove") .. "|r") or g.name)
    r.name:SetTextColor(1, 1, 1)
    r.num:SetText(finished and ("|cff40ff40" .. c .. " / " .. goal .. "|r") or (c .. " |cff9a9a9a/ " .. goal .. "|r"))
    r.fill:SetWidth(math.max(1, IW * math.min(1, c / goal)))
    if finished then r.fill:SetVertexColor(0.25, 0.9, 0.3, 1) else r.fill:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0.9) end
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
  box:SetHeight(-y + 4)
  box:Show()
end

local function Place()
  box:ClearAllPoints()
  local p = DB and DB.pos
  if p and p[1] then box:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
  else box:SetPoint("RIGHT", UIParent, "RIGHT", -260, 120) end
end

---------------------------------------------------------------------------
-- (1.1.0) Leveling Plan: where to grind for your level (Plan.lua), how many kills to the next level and how
-- long that takes. Kills left come from your real experience bar and rested, and from what your kills there
-- actually give you, so it counts down as you go. Click the place for a pin on your map.
---------------------------------------------------------------------------
-- experience to the next level, levels 1-59 (the same as Classic)
local XPMAX = { 400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400, 16000,
  17700, 19400, 21300, 23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400, 50800, 54500,
  58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700, 95800, 101000, 106300, 111800, 117500, 123200, 129100,
  135100, 141200, 147500, 153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800 }
local function ZeroDiff(l)
  if l <= 7 then return 5 elseif l <= 9 then return 6 elseif l <= 11 then return 7 elseif l <= 15 then return 8
  elseif l <= 19 then return 9 elseif l <= 29 then return 10 elseif l <= 39 then return 11 elseif l <= 44 then return 12
  elseif l <= 49 then return 13 elseif l <= 54 then return 14 end
  return 15
end
-- what one kill gives (no rested): the game's formula for a mob of level m at your level p
local function KillXP(p, m)
  local base = p * 5 + 45
  if m >= p then return base * (1 + 0.05 * math.min(m - p, 4)) end
  return math.max(0, base * (1 - (p - m) / ZeroDiff(p)))
end

local function Mine(s)
  local who = s.who
  if who == "Both" then return 1 end
  if who == (UnitFactionGroup("player")) then return 2 end
  local _, race = UnitRace("player")
  if race and (" " .. who .. " "):find(" " .. race .. " ", 1, true) then return 3 end
end
-- the spot for a level: your race's start area, then your faction's, then the shared ones
function Plan.Spot(level)
  level = level or UnitLevel("player")
  if not level or level < 1 or level >= 60 or not ns.PLAN then return end
  local best, rank
  for _, s in ipairs(ns.PLAN) do
    local m = Mine(s)
    if m and level >= s.lo and level < s.hi and (not rank or m > rank) then best, rank = s, m end
  end
  return best
end
function Plan.Route()
  local out, last = {}, nil
  for l = 1, 59 do
    local s = Plan.Spot(l)
    if s and s ~= last then out[#out + 1] = { s = s, from = l }; last = s end
    if s then out[#out].to = l + 1 end
  end
  return out
end

local localName = {}   -- npc id -> its name on this client, learned as you see them
local function NpcID(guid)
  if type(guid) ~= "string" then return end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind ~= "Creature" then return end
  return tonumber(id)
end
local function HasID(s, id) for _, x in ipairs(s.ids) do if x == id then return true end end end
function Plan.IsMob(guid, name)
  if not DB or not DB.plan then return end
  local s, id = Plan.Spot(), NpcID(guid)
  if not s or not id or not HasID(s, id) then return end
  localName[id] = name
  return true
end
function Plan.IsName(name)
  if not DB or not DB.plan then return end
  local s, k = Plan.Spot(), Key(name)
  if not s or not k then return end
  for _, m in ipairs(s.mobs) do if Key(m) == k then return true end end
  for _, id in ipairs(s.ids) do if localName[id] and Key(localName[id]) == k then return true end end
end
local function MidLevel(s) return (s.ml + s.mh) / 2 end
-- how much your kills really give compared to the formula (groups, Forever's changes, gear): the middle of the last few
local function Ratio()
  local list = CDB and CDB.planRatio
  if not list or #list == 0 then return 1, false end
  local t = {}
  for i, v in ipairs(list) do t[i] = v end
  table.sort(t)
  return t[math.ceil(#t / 2)], true
end
-- "Mob dies, you gain 240 experience. (+120 exp Rested bonus)": the first number is the whole gain, a second one is rested
function Plan.Sample(msg, name)
  local s, level = Plan.Spot(), UnitLevel("player")
  if not s or not level then return end
  local rest = msg:sub(#name + 1)
  local nums = {}
  for d in rest:gmatch("%d+") do nums[#nums + 1] = tonumber(d) end
  local gain = nums[1]
  if not gain or gain <= 0 then return end
  local base = gain
  if nums[2] and (GetXPExhaustion and GetXPExhaustion() or 0) > 0 then base = gain - nums[2] end   -- the rested part
  local f = KillXP(level, MidLevel(s))
  if f <= 0 or base <= 0 then return end
  local r = base / f
  if r < 0.2 or r > 3 then return end   -- a quest or something odd mixed in
  CDB.planRatio = CDB.planRatio or {}
  table.insert(CDB.planRatio, r)
  while #CDB.planRatio > 9 do table.remove(CDB.planRatio, 1) end
end
function Plan.Kill()
  local now = GetTime()
  CDB.planKills = (CDB.planKills or 0) + 1
  if Plan.lastKill and now - Plan.lastKill < 180 then
    CDB.planPace = CDB.planPace or {}
    table.insert(CDB.planPace, now - Plan.lastKill)
    while #CDB.planPace > 20 do table.remove(CDB.planPace, 1) end
  end
  Plan.lastKill = now
  if Refresh then Refresh() end
end
-- seconds a kill takes you, resting and walking included (about 35 until you've killed a few)
local function Pace()
  local list = CDB and CDB.planPace
  if not list or #list < 3 then return 35 end
  local sum = 0
  for _, v in ipairs(list) do sum = sum + v end
  return math.max(8, sum / #list)
end
local function Kills(need, rested, per)
  if per <= 0 then return end
  rested = math.max(0, rested or 0)
  if rested >= need / 2 then return math.ceil(need / (2 * per)), true end
  return math.ceil(rested / per + (need - 2 * rested) / per), rested > 0
end
local function Time(sec)
  local m = sec / 60
  if m < 60 then return string.format(Tr("%d min"), math.max(1, math.floor(m + 0.5))) end
  return string.format(Tr("%.1f hr"), m / 60)
end
local function ZoneName(s)
  local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(s.map)
  return info and info.name or ""
end
local EN = (GetLocale and (GetLocale() == "enUS" or GetLocale() == "enGB")) or false
local function MobText(s)
  local names = {}
  for i, id in ipairs(s.ids) do
    local n = localName[id] or (EN and s.mobs[i]) or nil
    if n and not tContains(names, n) then names[#names + 1] = n end
  end
  if #names == 0 then for _, m in ipairs(s.mobs) do names[#names + 1] = m end end
  if #names > 2 then return names[1] .. ", " .. names[2] .. " +" .. (#names - 2) end
  return table.concat(names, ", ")
end
local COIN = " |TInterface\\MoneyFrame\\UI-GoldIcon:11:11:0:0|t"

function Plan.Pin(s)
  s = s or Plan.Spot()
  if not s then return end
  local done = false
  if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
    done = pcall(function()
      C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(s.map, s.x / 100, s.y / 100))
      if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
    end)
  end
  if TomTom and TomTom.AddWaypoint then
    pcall(TomTom.AddWaypoint, TomTom, s.map, s.x / 100, s.y / 100, { title = MobText(s), from = "Kill Counter" })
    done = true
  end
  local where = string.format("%s %.1f, %.1f", ZoneName(s), s.x, s.y)
  if done then Say(string.format(Tr("pin set on your map: %s"), where)) else Say(where) end
end

-- the Leveling Plan card at the top of the counter
local pf = CreateFrame("Frame", nil, box)
pf:SetPoint("TOPLEFT", PAD, -36)
pf:SetSize(IW, 150)
pf:Hide()
pf:EnableMouse(false)
pf.head = Label(pf, 10); pf.head:SetPoint("TOPLEFT", 0, 0); pf.head:SetTextColor(0.6, 0.6, 0.65)
pf.lvl = Label(pf, 10); pf.lvl:SetPoint("TOPRIGHT", 0, 0); pf.lvl:SetJustifyH("RIGHT"); pf.lvl:SetTextColor(0.6, 0.6, 0.65)
pf.mob = Label(pf, 15, "OUTLINE"); pf.mob:SetPoint("TOPLEFT", 0, -15); pf.mob:SetWidth(IW); pf.mob:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
pf.zone = Label(pf, 12); pf.zone:SetPoint("TOPLEFT", 0, -36); pf.zone:SetWidth(IW - 80); pf.zone:SetTextColor(0.92, 0.92, 0.92)
pf.xy = Label(pf, 12); pf.xy:SetPoint("TOPRIGHT", 0, -36); pf.xy:SetJustifyH("RIGHT"); pf.xy:SetTextColor(0.5, 0.78, 1)
pf.big = Label(pf, 26, "OUTLINE"); pf.big:SetPoint("TOPLEFT", 0, -56); pf.big:SetTextColor(1, 1, 1)
pf.bigSub = Label(pf, 12); pf.bigSub:SetPoint("BOTTOMLEFT", pf.big, "BOTTOMRIGHT", 6, 3); pf.bigSub:SetTextColor(0.75, 0.75, 0.78)
pf.time = Label(pf, 13); pf.time:SetPoint("BOTTOMRIGHT", pf, "TOPRIGHT", 0, -80); pf.time:SetJustifyH("RIGHT"); pf.time:SetTextColor(0.75, 0.75, 0.78)
-- experience bar: purple is what you have, blue is rested
pf.track = pf:CreateTexture(nil, "BORDER"); pf.track:SetTexture(W); pf.track:SetVertexColor(0.16, 0.17, 0.22, 1)
pf.track:SetPoint("TOPLEFT", 0, -88); pf.track:SetSize(IW, 8)
pf.rest = pf:CreateTexture(nil, "ARTWORK"); pf.rest:SetTexture(W); pf.rest:SetVertexColor(0.25, 0.5, 1, 0.55)
pf.rest:SetPoint("TOPLEFT", pf.track, "TOPLEFT"); pf.rest:SetHeight(8)
pf.fill = pf:CreateTexture(nil, "OVERLAY"); pf.fill:SetTexture(W); pf.fill:SetVertexColor(0.62, 0.3, 0.95, 1)
pf.fill:SetPoint("TOPLEFT", pf.track, "TOPLEFT"); pf.fill:SetHeight(8)
pf.info = Label(pf, 11); pf.info:SetPoint("TOPLEFT", 0, -101); pf.info:SetWidth(IW); pf.info:SetTextColor(0.75, 0.75, 0.78)
pf.pin = Btn(pf, (IW - 6) / 2, 24, Tr("Map Pin"), 12)
pf.pin:SetPoint("TOPLEFT", 0, -119)
pf.pin.tip = Tr("Click the place for a pin on your map.")
pf.pin:SetScript("OnClick", function() Plan.Pin() end)
pf.route = Btn(pf, (IW - 6) / 2, 24, Tr("Full Route"), 12)
pf.route:SetPoint("TOPRIGHT", 0, -119)
pf.route.tip = Tr("the whole 1-60 route")
pf.route:SetScript("OnClick", function() if Plan.List then Plan.List() end end)
-- hovering the card explains the spot
pf.hover = CreateFrame("Frame", nil, pf)
pf.hover:EnableMouse(true)
pf.hover:SetPoint("TOPLEFT", 0, 0); pf.hover:SetPoint("BOTTOMRIGHT", pf, "TOPRIGHT", 0, -112)
pf.hover:SetScript("OnEnter", function(self)
  local s = Plan.Spot()
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:AddLine(Tr("Leveling Plan"), GOLD[1], GOLD[2], GOLD[3])
  if s then
    GameTooltip:AddLine(table.concat(s.mobs, ", "), 1, 1, 1, true)
    GameTooltip:AddLine(string.format(Tr("levels %d-%d, mobs level %d-%d"), s.lo, s.hi, s.ml, s.mh), 0.8, 0.8, 0.8)
    if s.gold then GameTooltip:AddLine(Tr("good gold: they drop coin and items to sell"), 1, 0.82, 0) end
  end
  GameTooltip:Show()
end)
pf.hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
pf.hover:RegisterForDrag("LeftButton")
pf.hover:SetScript("OnDragStart", function() box:GetScript("OnDragStart")(box) end)
pf.hover:SetScript("OnDragStop", function() box:GetScript("OnDragStop")(box) end)
Plan.pf = pf
ns.Plan = Plan

-- what one kill gives you here now: your real kills if you've made some, the formula if not
local function PerKill(s, level)
  local r = Ratio()
  return KillXP(level, MidLevel(s)) * r
end

function Plan.Draw()
  if not DB or not DB.plan then pf:Hide(); return 0 end
  local level = UnitLevel("player")
  local s = Plan.Spot(level)
  if not s then pf:Hide(); return 0 end
  local xp, max = UnitXP("player") or 0, UnitXPMax("player") or 1
  local restXP = GetXPExhaustion and GetXPExhaustion() or 0
  local need = max - xp
  local k, rested = Kills(need, restXP, PerKill(s, level))
  pf.head:SetText(Tr("LEVELING PLAN"))
  pf.lvl:SetText(Tr("Levels") .. string.format(" %d-%d", s.lo, s.hi))
  pf.mob:SetText(MobText(s) .. (s.gold and COIN or ""))
  pf.zone:SetText(ZoneName(s) .. (EN and ("  |cff9a9a9a" .. s.place .. "|r") or ""))
  pf.xy:SetText(string.format("%.1f, %.1f", s.x, s.y))
  if k then
    pf.big:SetText(k)
    pf.bigSub:SetText(string.format(Tr("kills to level %d"), level + 1))
    pf.time:SetText("~" .. Time(k * Pace()))
  else
    pf.big:SetText("")
    pf.bigSub:SetText(Tr("these mobs give no experience at your level"))
    pf.time:SetText("")
  end
  pf.fill:SetWidth(math.max(1, IW * math.min(1, xp / max)))
  pf.rest:SetWidth(math.max(1, IW * math.min(1, (xp + restXP) / max)))
  pf.rest:SetShown(restXP > 0)
  local info = {}
  if rested then info[#info + 1] = "|cff7fb2ff" .. Tr("rested") .. "|r" end
  info[#info + 1] = string.format(Tr("%d killed"), CDB.planKills or 0)
  info[#info + 1] = string.format("%d%%", math.floor(xp / max * 100))
  pf.info:SetText(table.concat(info, "  |cff55555f|||r  "))
  pf:Show()
  return 150
end

-- the whole route in one window
local lw
local COLS = { { "Levels", 0, 58 }, { "Zone", 62, 150 }, { "Map", 216, 70 }, { "Mobs", 290, 230 }, { "Kills", 524, 64, "RIGHT" }, { "Time", 594, 62, "RIGHT" } }
function Plan.List()
  if not lw then
    lw = NewFrame("Frame", "KillCounterRoute", UIParent, "BackdropTemplate")
    lw:SetSize(680, 80)
    lw:SetPoint("CENTER")
    lw:SetFrameStrata("DIALOG")
    lw:SetClampedToScreen(true)
    lw:SetMovable(true); lw:EnableMouse(true); lw:RegisterForDrag("LeftButton")
    lw:SetScript("OnDragStart", lw.StartMoving); lw:SetScript("OnDragStop", lw.StopMovingOrSizing)
    lw:SetBackdrop({ bgFile = W, edgeFile = W, edgeSize = 1 })
    lw:SetBackdropColor(0.04, 0.04, 0.06, 0.96)
    lw:SetBackdropBorderColor(0.3, 0.3, 0.36, 1)
    local band = lw:CreateTexture(nil, "BORDER")
    band:SetTexture(W); band:SetVertexColor(0.1, 0.1, 0.14, 1)
    band:SetPoint("TOPLEFT", 1, -1); band:SetPoint("TOPRIGHT", -1, -1); band:SetHeight(34)
    lw.title = Label(lw, 16, "OUTLINE"); lw.title:SetPoint("TOPLEFT", 12, -10)
    lw.title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
    lw.sub = Label(lw, 12); lw.sub:SetPoint("LEFT", lw.title, "RIGHT", 12, -1); lw.sub:SetTextColor(0.6, 0.6, 0.65)
    local x = Btn(lw, 24, 22, "X", 12)
    x:SetPoint("TOPRIGHT", -6, -6)
    x:SetScript("OnClick", function() lw:Hide() end)
    for _, c in ipairs(COLS) do
      local fs = Label(lw, 11)
      fs:SetPoint("TOPLEFT", 12 + c[2], -44); fs:SetWidth(c[3]); fs:SetJustifyH(c[4] or "LEFT")
      fs:SetTextColor(0.6, 0.6, 0.65); fs:SetText(Tr(c[1]))
    end
    lw.foot = Label(lw, 12); lw.foot:SetPoint("BOTTOMLEFT", 12, 12); lw.foot:SetTextColor(0.75, 0.75, 0.78)
    lw.rows = {}
    tinsert(UISpecialFrames, "KillCounterRoute")
  end
  lw.title:SetText(Tr("Leveling Plan"))
  lw.sub:SetText(Tr("click a row for a map pin"))
  local level = UnitLevel("player") or 1
  local r = Ratio()
  local totalK = 0
  local route = Plan.Route()
  for i, e in ipairs(route) do
    local row = lw.rows[i]
    if not row then
      row = CreateFrame("Button", nil, lw)
      row:SetSize(656, 22)
      row:SetPoint("TOPLEFT", 12, -60 - (i - 1) * 23)
      row.bg = row:CreateTexture(nil, "BACKGROUND"); row.bg:SetPoint("TOPLEFT", -4, 0); row.bg:SetPoint("BOTTOMRIGHT", 4, 0); row.bg:SetTexture(W)
      row.mark = row:CreateTexture(nil, "BORDER"); row.mark:SetTexture(W); row.mark:SetVertexColor(0.4, 1, 0.4, 1)
      row.mark:SetPoint("TOPLEFT", -4, 0); row.mark:SetPoint("BOTTOMLEFT", -4, 0); row.mark:SetWidth(3)
      row.cells = {}
      for j, c in ipairs(COLS) do
        local fs = Label(row, 13)
        fs:SetPoint("LEFT", c[2], 0); fs:SetWidth(c[3]); fs:SetJustifyH(c[4] or "LEFT")
        row.cells[j] = fs
      end
      row:SetScript("OnClick", function(self) Plan.Pin(self.spot) end)
      row:SetScript("OnEnter", function(self)
        self.bg:SetVertexColor(1, 1, 1, 0.1)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(table.concat(self.spot.mobs, ", "), 1, 1, 1, true)
        GameTooltip:AddLine(string.format(Tr("levels %d-%d, mobs level %d-%d"), self.spot.lo, self.spot.hi, self.spot.ml, self.spot.mh), 0.8, 0.8, 0.8)
        if self.spot.gold then GameTooltip:AddLine(Tr("good gold: they drop coin and items to sell"), 1, 0.82, 0) end
        GameTooltip:AddLine(Tr("click a row for a map pin"), 0.6, 0.6, 0.65)
        GameTooltip:Show()
      end)
      row:SetScript("OnLeave", function(self) self.bg:SetVertexColor(1, 1, 1, self.base or 0); GameTooltip:Hide() end)
      lw.rows[i] = row
    end
    local s = e.s
    local k = 0
    for l = e.from, e.to - 1 do
      local per = KillXP(l, MidLevel(s)) * r
      if per > 0 then k = k + XPMAX[l] / per end
    end
    k = math.floor(k + 0.5)
    totalK = totalK + k
    row.spot = s
    local now, done = level >= e.from and level < e.to, level >= e.to
    local vals = { e.from .. "-" .. e.to, ZoneName(s), string.format("%.0f, %.0f", s.x, s.y), MobText(s) .. (s.gold and COIN or ""), k, Time(k * Pace()) }
    local col = now and { 0.45, 1, 0.45 } or done and { 0.45, 0.45, 0.48 } or { 0.92, 0.92, 0.92 }
    for j, fs in ipairs(row.cells) do
      fs:SetText(vals[j])
      if j == 3 and not done then fs:SetTextColor(0.5, 0.78, 1) else fs:SetTextColor(col[1], col[2], col[3]) end
    end
    row.base = now and 0.09 or (i % 2 == 0 and 0.03 or 0)
    row.bg:SetVertexColor(1, 1, 1, row.base)
    row.mark:SetShown(now)
    row:Show()
  end
  for i = #route + 1, #lw.rows do lw.rows[i]:Hide() end
  lw.foot:SetText(string.format(Tr("1-60 by grinding: about %d kills, %s with no rested."), totalK, Time(totalK * Pace())))
  lw:SetHeight(92 + #route * 23)
  lw:Show()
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
    ev:RegisterEvent("PLAYER_XP_UPDATE")
    ev:RegisterEvent("PLAYER_LEVEL_UP")
    ev:RegisterEvent("UPDATE_EXHAUSTION")
  elseif e == "PLAYER_LEVEL_UP" then
    CDB.planKills = 0
    C_Timer.After(0.5, Refresh)
  elseif e == "PLAYER_XP_UPDATE" or e == "UPDATE_EXHAUSTION" then
    if DB.plan then Refresh() end
  elseif e == "CHAT_MSG_COMBAT_XP_GAIN" then
    pcall(OnXp, a1)
  elseif e == "PLAYER_TARGET_CHANGED" then
    pcall(Check, "target")
  elseif type(a1) == "string" and (a1 == "target" or a1:find("^nameplate%d")) then
    if #Goals() > 0 or DB.plan then pcall(Check, a1) end
  end
end)
-- a light check twice a second too, in case the game skips a health update on the killing blow
local acc = 0
ev:SetScript("OnUpdate", function(_, el)
  acc = acc + el
  if acc < 0.5 then return end
  acc = 0
  if not CDB or (#Goals() == 0 and not DB.plan) then return end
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
    { header = "Leveling Plan" },
    { label = "Leveling Plan", choices = { { "Show", "show" }, { "Hide", "hide" } },
      tip = "Shows where to grind for your level, how many kills to the next level, and how long. Click the place for a map pin, or type /kills plan list for the whole route.",
      get = function() return DB.plan and "show" or "hide" end,
      set = function(v) DB.plan = (v == "show") or nil; if DB.plan then DB.shown = true end; Refresh() end },
    { header = "General" },
  },
  notes = {
    { v = "1.1.1", "Bigger, easier to read counter. The Leveling Plan is a card with the mob, zone and coordinates, a big kills-left number, your experience bar with rested, and Map Pin and Full Route buttons. The route window has columns and highlights where you are now" },
    { v = "1.1.0", "Leveling Plan: where to grind for your level (both factions, no dungeons), how many kills to the next level counting down as you go, rested included, and a map pin. Turn it on in settings or type /kills plan; /kills plan list shows the whole 1-60 route" },
    { v = "1.0.0", "First release: target a mob and type /kills 100, and a small counter on screen keeps track of your kills, with a sound when you reach your goal. Count several mobs at once; right-click a row twice to remove it" },
  },
  report = function()
    local parts = {}
    for _, g in ipairs(Goals()) do parts[#parts + 1] = g.name .. " " .. (g.count or 0) .. "/" .. (g.goal or 0) end
    local sp = Plan.Spot and Plan.Spot()
    return { "Goals: " .. (#parts > 0 and table.concat(parts, ", ") or "none"),
      "Plan: " .. (DB.plan and "on" or "off") .. (sp and (" " .. sp.lo .. "-" .. sp.hi .. " " .. sp.place) or "") .. " ratio " .. string.format("%.2f", (CDB.planRatio and #CDB.planRatio > 0) and CDB.planRatio[#CDB.planRatio] or 1) }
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
  P("  /kills plan   (" .. Tr("Leveling Plan on or off") .. ")")
  P("  /kills plan list   (" .. Tr("the whole 1-60 route") .. ")")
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
  elseif cmd == "plan" or cmd == "route" then
    if rest:lower() == "list" or cmd == "route" then Plan.List(); return end
    if rest:lower() == "pin" then Plan.Pin(); return end
    DB.plan = (not DB.plan) or nil
    if DB.plan then DB.shown = true end
    Say(DB.plan and Tr("Leveling Plan on") or Tr("Leveling Plan off"))
    Refresh()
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

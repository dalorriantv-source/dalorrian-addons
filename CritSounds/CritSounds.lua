-- Dalorrian's Crit Numbers (folder CritSounds): a big number, and an optional sound, every time you crit.
-- The number pops over the mob you hit (keep enemy nameplates on), or in the middle of the screen when it can't
-- find the mob's nameplate (heals, nameplates off). /crits for options.

local ADDON, ns = ...
-- (Forever) in dungeons and raids the game hides some values from addons ("secret values"), and touching one
-- is an error. These stand-ins hand back nil instead, so the addon quietly skips what it isn't allowed to see.
local issecretvalue = issecretvalue or function() return false end
local function AnySecret(...)
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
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
local UnitExists, UnitGUID, UnitIsUnit = SafeApi(UnitExists), SafeApi(UnitGUID), SafeApi(UnitIsUnit)
local CombatLogGetCurrentEventInfo = CombatLogGetCurrentEventInfo and function()
  local t = { CombatLogGetCurrentEventInfo() }
  for i = 1, #t do if issecretvalue(t[i]) then return end end
  return unpack(t)
end
local DB
local FONT = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local NUMFONT = DAMAGE_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local DEFAULTS = { sound = true, pack = nil, volume = 100, numbers = true, size = 48, shake = 1, heals = true, pet = true, gap = 0, replace = true }
local P = ns.print or print
local function Say(msg) P("|cffffd100Dalorrian's Crit Numbers:|r " .. msg) end
local Tip = ns.Tip or GameTooltip
local issecret = issecretvalue or function() return false end

---------------------------------------------------------------------------
-- sound packs. Crit sounds come from outside the game: CC0 sounds and clips Dalorrian records.
-- Other addons add packs with:
--   CritSounds_AddPack("Label", "Interface\\AddOns\\YourAddon\\Sounds\\folder", { "clip1", "clip2" }, { "streak2", "streak3" })
-- clip names without .ogg/.mp3. The optional streak list plays in order when crits come close together
-- (the 2nd crit within 4 seconds plays the first one, the 3rd the second, and so on).
-- For the Volume slider, put quieter copies in folder\v10 .. folder\v90 (same names).
---------------------------------------------------------------------------
local PACKS = {}   -- { label, key, path, clips, streak }
local soundSetting
function CritSounds_AddPack(label, path, clips, streak)
  if type(label) ~= "string" or type(path) ~= "string" or type(clips) ~= "table" or #clips == 0 then return end
  local key = label:lower():gsub("[^%w]+", "_")
  for _, p in ipairs(PACKS) do if p.key == key then return end end
  PACKS[#PACKS + 1] = { label = label, key = key, path = path, clips = clips, streak = type(streak) == "table" and streak or nil }
  if soundSetting then table.insert(soundSetting.choices, #soundSetting.choices + 1, { label, key }) end
end
-- (1.1.0) the Dalorrian Pack ships with the addon: Dalorrian's own crit lines
CritSounds_AddPack("Dalorrian Pack", "Interface\\AddOns\\CritSounds\\Sounds\\dalorrian", { "all_day", "boing", "boom", "booty",
  "crit_snozeberries", "critcritcrit", "damage", "gewww", "ho_yeh", "nice", "schwing", "skeet" })
CritSounds_AddPack("Halo Pack", "Interface\\AddOns\\CritSounds\\Sounds\\DALOHCRIT", { "DACLONICE", "DALCOITY", "DALCOOVER", "DALCOUNF", "DALOAC", "DALOCOKIL", "DALOCTRIPPLE", "DALODOUBLE", "DALOEX", "DALOGAM", "DALOYO" })
CritSounds_AddPack("Wow Pack", "Interface\\AddOns\\CritSounds\\Sounds\\DALOWOW", { "DALOW2024", "DALOW292", "DALOWOW", "DALOWOW2", "DALOWOW3", "DALOWOWWW" })
-- (1.4.1) packs made of the game's own sounds: every player already has them, one at random each crit.
-- Names are looked up in SOUNDKIT when it has them; the numbers are the same sounds by id.
local function AddGamePack(label, sounds)
  local key = label:lower():gsub("[^%w]+", "_")
  for _, p in ipairs(PACKS) do if p.key == key then return end end
  PACKS[#PACKS + 1] = { label = label, key = key, game = sounds, clips = sounds }
  if soundSetting then table.insert(soundSetting.choices, #soundSetting.choices + 1, { label, key }) end
end
AddGamePack("Coin Pack", { "LOOT_WINDOW_COIN_SOUND", "MONEY_FRAME_OPEN", "MONEY_FRAME_CLOSE", 120, 891, 892 })
AddGamePack("Fanfare Pack", { "LEVEL_UP", "UI_EPICLOOT_TOAST", 888, 73277, 77003, 54125 })
AddGamePack("Alert Pack", { "RAID_WARNING", "READY_CHECK", 8959, 8960, 37666, 17317 })
AddGamePack("Boom Pack", { 97598, 97597, 44292, 8459 })
local function Pack(key)
  for _, p in ipairs(PACKS) do if p.key == key then return p end end
  return PACKS[1]   -- the saved pack is gone (its addon is off): the first one there is
end

local playing, lastSound, lastClip = nil, 0, {}
local streakN, streakT = 0, 0
local function PlayFile(path)
  if not PlaySoundFile then return end
  local ok, played, handle = pcall(PlaySoundFile, path .. ".ogg", "Master")
  if not (ok and played) then ok, played, handle = pcall(PlaySoundFile, path .. ".mp3", "Master") end
  if ok and played then playing = handle; return true end
end
local function GameIds(p)
  if p.ids then return p.ids end
  local ids, seen = {}, {}
  for _, s in ipairs(p.game) do
    local id = s
    if type(s) == "string" then id = SOUNDKIT and SOUNDKIT[s] end
    if type(id) == "number" and not seen[id] then seen[id] = true; ids[#ids + 1] = id end
  end
  p.ids = ids
  return ids
end
local function PlayGame(p)
  local ids = GameIds(p)
  local n = #ids
  if n == 0 or not PlaySound then return end
  local pick = math.random(n)
  if n > 1 and pick == lastClip[p.key] then pick = pick % n + 1 end   -- never the same one twice in a row
  lastClip[p.key] = pick
  for i = 0, n - 1 do   -- a sound this version of the game doesn't have: the next one instead
    local ok, played, handle = pcall(PlaySound, ids[(pick + i - 1) % n + 1], "Master")
    if ok and played then playing = handle; return end
  end
end
local function Play(p, clip)
  if playing and StopSound then pcall(StopSound, playing, 0) end   -- the new crit cuts the old sound off
  playing = nil
  if p.game then PlayGame(p); return end
  local vol = DB.volume or 100
  if vol >= 100 or not PlayFile(p.path .. "\\v" .. vol .. "\\" .. clip) then PlayFile(p.path .. "\\" .. clip) end
end
local function Sound(preview)
  local p = Pack(DB.pack)
  if not p then return end
  local now = GetTime()
  if not preview and (now - lastSound) < (DB.gap or 0) then return end
  lastSound = now
  -- a streak: crits close together climb the pack's streak list
  if not preview and p.streak and now - streakT <= 4 then streakN = streakN + 1 else streakN = 1 end
  streakT = now
  if not preview and p.streak and streakN >= 2 then
    Play(p, p.streak[math.min(streakN - 1, #p.streak)])
    return
  end
  if p.game then Play(p); return end
  local n = #p.clips
  local pick = math.random(n)
  if n > 1 and pick == lastClip[p.key] then pick = pick % n + 1 end   -- never the same one twice in a row
  lastClip[p.key] = pick
  Play(p, p.clips[pick])
end

---------------------------------------------------------------------------
-- the big numbers: pop in large, shake, float up and fade
---------------------------------------------------------------------------
local holder = CreateFrame("Frame", "CritSoundsFrame", UIParent)
holder:SetAllPoints()
holder:SetFrameStrata("HIGH")
local pool, live = {}, {}
local function Commas(n)
  if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
  local s = tostring(n)
  while true do
    local t, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
    s = t
    if k == 0 then return s end
  end
end
-- (1.4.7) in some fights the game hides the amount from addons (a "secret" number). Addons can't do math
-- on it, but the game still lets it be shown, so it goes on screen as it is, just without the commas.
local function NumText(amount)
  if issecret(amount) then return amount end
  local ok, txt = pcall(function() return Commas(math.floor(amount + 0.5)) end)
  if ok and type(txt) == "string" then return txt end
end
local function GetNum()
  local f = table.remove(pool)
  if f then return f end
  f = CreateFrame("Frame", nil, holder)
  f:SetSize(10, 10)
  f.text = f:CreateFontString(nil, "OVERLAY")
  f.text:SetPoint("CENTER")
  f.text:SetShadowColor(0, 0, 0, 1)
  f.text:SetShadowOffset(2, -2)
  return f
end
local SHAKE = { [0] = 0, [1] = 7, [2] = 14 }
local LIFE = 1.3
local function Tick(f, el)
  f.t = f.t + el
  local t = f.t
  if f.small then   -- (1.3.0) a normal hit: drifts up and fades, the way the game's own numbers do
    if t >= 1.1 then
      f:SetScript("OnUpdate", nil); f:Hide(); f:ClearAllPoints(); f.small = nil
      live[f] = nil; pool[#pool + 1] = f
      return
    end
    f:SetScale(1)
    f:SetAlpha(t > 0.6 and math.max(0, 1 - (t - 0.6) / 0.5) or 1)
    f:ClearAllPoints()
    f:SetPoint("BOTTOM", f.anchor, f.anchor == holder and "CENTER" or "TOP", f.x, f.y + 24 + t * 55)
    return
  end
  if t >= LIFE then
    f:SetScript("OnUpdate", nil); f:Hide(); f:ClearAllPoints()
    live[f] = nil; pool[#pool + 1] = f
    return
  end
  -- pop: starts big and snaps down to size in the first moment
  local pop = t < 0.12 and (1.7 - (t / 0.12) * 0.7) or 1
  f:SetScale(math.max(0.01, pop))
  -- shake: strong at first, dying out by 0.45 seconds
  local amp = 0   -- (1.3.3) no shaking: the number pops in big and floats away
  local dx = amp > 0 and (math.random() * 2 - 1) * amp or 0
  local dy = amp > 0 and (math.random() * 2 - 1) * amp or 0
  -- float up and fade once the shaking is done
  local rise = t > 0.45 and (t - 0.45) * 40 or 0
  f:SetAlpha(t > 0.8 and math.max(0, 1 - (t - 0.8) / (LIFE - 0.8)) or 1)
  f:ClearAllPoints()
  f:SetPoint("BOTTOM", f.anchor, f.anchor == holder and "CENTER" or "TOP", (f.x + dx) / pop, (f.y + 24 + rise + dy) / pop)
end
local function PlateFor(guid)
  if not (guid and C_NamePlate and C_NamePlate.GetNamePlates) then return end
  for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
    local u = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
    if u and UnitGUID(u) == guid and not (plate.IsForbidden and plate:IsForbidden()) then return plate end
  end
end
-- (1.3.10) crit colors to pick from in Settings & Help (red is damage you take, pink is experience, green is heals)
local CRIT_COLORS = { purple = { 0.72, 0.4, 1 }, orange = { 1, 0.6, 0.1 }, gold = { 1, 0.82, 0 },
  cyan = { 0.3, 0.9, 1 }, red = { 1, 0.2, 0.2 }, pink = { 1, 0.35, 0.8 }, white = { 1, 1, 1 }, lime = { 0.6, 1, 0.2 } }
local function ShowNumber(amount, heal, guid, isPet)
  -- (1.4.6) everything that can fail happens before a number frame leaves the pool: a frame taken and then
  -- dropped on an error never came back, one lost frame per hit
  if not holder:IsVisible() then return end   -- UI hidden (Alt+Z): numbers can't play out, so none are made
  local txt = NumText(amount)
  if txt == nil then return end
  local okP, plate = pcall(PlateFor, guid)
  if not okP then plate = nil end
  local f = GetNum()
  f.anchor = plate or holder
  -- crits on the same mob stack upward a little so they don't sit on top of each other
  local same = 0
  for o in pairs(live) do if o.anchor == f.anchor then same = same + 1 end end
  f.x = (math.random() * 2 - 1) * 18
  f.y = (plate and 0 or 120) + math.min(same, 4) * ((DB.size or 64) * 0.6)
  f.text:SetFont(NUMFONT, DB.size or 64, "THICKOUTLINE")
  if heal then f.text:SetTextColor(0.3, 1, 0.35)
  elseif isPet then f.text:SetTextColor(unpack(CRIT_COLORS[DB.petColor or "orange"] or CRIT_COLORS.orange))   -- (1.4.16) Pet Crit Color
  else f.text:SetTextColor(unpack(CRIT_COLORS[DB.critColor or "purple"] or CRIT_COLORS.purple)) end   -- (1.3.10) Crit Color
  if not pcall(f.text.SetText, f.text, txt) then f:Hide(); pool[#pool + 1] = f; return end
  f.small = nil
  f.t = 0
  live[f] = true
  f:SetAlpha(1)
  f:Show()
  Tick(f, 0)
  f:SetScript("OnUpdate", Tick)
end

-- (1.3.0) a normal hit, small and plain like the game's: white for weapon hits, yellow for spells
local function ShowSmall(amount, guid, school)
  -- (1.4.6) everything that can fail happens before a number frame leaves the pool: a frame taken and then
  -- dropped on an error never came back, one lost frame per hit
  if not holder:IsVisible() then return end   -- UI hidden (Alt+Z): numbers can't play out, so none are made
  local txt = NumText(amount)
  if txt == nil then return end
  local okP, plate = pcall(PlateFor, guid)
  if not okP then plate = nil end
  local f = GetNum()
  f.anchor = plate or holder
  f.small = true
  f.x = (math.random() * 2 - 1) * 26
  f.y = plate and 0 or 120
  f.text:SetFont(NUMFONT, DB.hitSize or 28, "OUTLINE")   -- (1.3.6) Hit Number Size
  if school and school ~= 1 then f.text:SetTextColor(1, 0.88, 0.25) else f.text:SetTextColor(1, 1, 1) end
  if not pcall(f.text.SetText, f.text, txt) then f:Hide(); f.small = nil; pool[#pool + 1] = f; return end
  f.t = 0
  live[f] = true
  f:SetAlpha(1)
  f:Show()
  Tick(f, 0)
  f:SetScript("OnUpdate", Tick)
end

-- (1.4.26) a miss, dodge, parry and the like: the game's own word for it, small and grey. Switching the game's
-- damage numbers off took its "Miss" text with them, so your misses showed nothing at all
local MISSES = { MISS = true, DODGE = true, PARRY = true, BLOCK = true, RESIST = true, EVADE = true, IMMUNE = true, DEFLECT = true, ABSORB = true }
local function ShowWord(action, guid)
  if not holder:IsVisible() then return end
  local word = (type(_G[action]) == "string" and _G[action] ~= "") and _G[action] or (action:sub(1, 1) .. action:sub(2):lower())
  local okP, plate = pcall(PlateFor, guid)
  if not okP then plate = nil end
  local f = GetNum()
  f.anchor = plate or holder
  f.small = true
  f.x = (math.random() * 2 - 1) * 26
  f.y = plate and 0 or 120
  f.text:SetFont(NUMFONT, DB.hitSize or 28, "OUTLINE")
  f.text:SetTextColor(0.75, 0.75, 0.78)
  if not pcall(f.text.SetText, f.text, word) then f:Hide(); f.small = nil; pool[#pool + 1] = f; return end
  f.t = 0
  live[f] = true
  f:SetAlpha(1)
  f:Show()
  Tick(f, 0)
  f:SetScript("OnUpdate", Tick)
end

-- (1.3.0) Crit Sounds draws every hit, so the game's own damage numbers are switched off (they'd show twice).
-- Your old setting is kept and put back if you pick The Game's, or turn Crit Sounds or its numbers off.
-- (1.4.5) in a group the game draws your normal hits (it only ever shows yours): Forever doesn't tell addons
-- whose hit a mob took, and with party members on the same mob there's no telling yours from theirs
local function Grouped() local ok, g = pcall(IsInGroup); return ok and g and true or false end
-- (1.4.8) your pick holds everywhere. It used to hand normal hits back to the game whenever you were in a
-- group, so the numbers flipped between the game's and these every time a group formed or broke up
local function Replacing() return DB and DB.replace and DB.numbers and not DB.off end
-- (1.3.4) newer clients keep these under "_v2" names, and DoT ticks and pet hits have their own: all of them
-- go off, or your numbers show twice
local FCT = { "floatingCombatTextCombatDamage", "floatingCombatTextCombatLogPeriodicSpells" }
-- (1.4.15) your pet's numbers stay with the game: Crit Numbers can't tell its hits from your group's in dungeons,
-- and switching them off left you with no pet numbers at all. Turned back on for anyone 1.3.4 to 1.4.14 switched off.
local PET_FCT = { "floatingCombatTextPetMeleeDamage", "floatingCombatTextPetSpellDamage" }
local function GameNumbers()
  local get = (C_CVar and C_CVar.GetCVar) or GetCVar
  local set = (C_CVar and C_CVar.SetCVar) or SetCVar
  if not (get and set) then return end
  if type(DB.savedFCT) ~= "table" then   -- 1.3.0 kept one value
    local old = DB.savedFCT
    DB.savedFCT = nil
    if old ~= nil then DB.savedFCT = { floatingCombatTextCombatDamage = old, floatingCombatTextCombatDamage_v2 = old } end
  end
  for _, base in ipairs(PET_FCT) do
    for _, name in ipairs({ base, base .. "_v2" }) do
      local was = DB.savedFCT and DB.savedFCT[name]
      if was ~= nil then pcall(set, name, was ~= "0" and was or "1"); DB.savedFCT[name] = nil
      else
        local ok, v = pcall(get, name)
        if ok and tostring(v) == "0" and not DB.petFixed then pcall(set, name, "1") end
      end
    end
  end
  DB.petFixed = true
  if Replacing() then
    local saved = DB.savedFCT or {}
    for _, base in ipairs(FCT) do
      for _, name in ipairs({ base, base .. "_v2" }) do
        local ok, v = pcall(get, name)
        if ok and v ~= nil then
          if saved[name] == nil then saved[name] = tostring(v) end
          pcall(set, name, "0")
          local okB, now = pcall(get, name)   -- (1.4.7) did it stick? Some clients don't let addons change it
          if okB and now ~= nil and tostring(now) ~= "0" then ns.stuck = name end
        end
      end
    end
    DB.savedFCT = saved
  elseif DB.savedFCT then
    for name, v in pairs(DB.savedFCT) do pcall(set, name, v) end
    DB.savedFCT = nil
  end
end

-- (1.3.2) Screen Shake is gone: the big number still shakes on its own

---------------------------------------------------------------------------
-- watching for crits
---------------------------------------------------------------------------
local me, pet
local function Crit(amount, heal, dest, isPet)
  if not DB or DB.off then return end
  local secret = issecret(amount)
  local readable = not secret and type(amount) == "number" and pcall(function() return amount > 0 end)   -- (1.2.2) the game can hide the number
  if readable and amount <= 0 then return end
  if heal and not DB.heals then return end
  -- (1.4.12) the sound goes first, so a number that can't be shown never takes the sound with it
  if DB.sound then pcall(Sound) end
  if DB.numbers and (readable or secret) then pcall(ShowNumber, amount, heal, dest, isPet) end   -- (1.4.7) hidden amounts show too
end
local seen = { hits = 0, crits = 0 }   -- (1.1.1) for /crits debug
local function OnCombat()
  local _, sub, _, src, _, _, _, dest = CombatLogGetCurrentEventInfo()
  if not src then return end
  me = me or UnitGUID("player")
  if src ~= me and not (DB.pet and pet and src == pet) then return end
  if sub == "SWING_DAMAGE" or sub == "RANGE_DAMAGE" or sub == "SPELL_DAMAGE" then
    seen.hits = seen.hits + 1
    local c = select(sub == "SWING_DAMAGE" and 18 or 21, CombatLogGetCurrentEventInfo())
    if c then seen.crits = seen.crits + 1 end
    seen.last = sub .. " " .. tostring(select(sub == "SWING_DAMAGE" and 12 or 15, CombatLogGetCurrentEventInfo())) .. " crit=" .. tostring(c)
  end
  local isPet = src ~= me
  if sub == "SWING_DAMAGE" then
    local amount, _, _, _, _, _, crit = select(12, CombatLogGetCurrentEventInfo())
    if crit then Crit(amount, false, dest, isPet) end
  elseif sub == "RANGE_DAMAGE" or sub == "SPELL_DAMAGE" or sub == "SPELL_PERIODIC_DAMAGE" then
    local amount, _, _, _, _, _, crit = select(15, CombatLogGetCurrentEventInfo())
    if crit then Crit(amount, false, dest, isPet) end
  elseif sub == "SPELL_HEAL" or sub == "SPELL_PERIODIC_HEAL" then
    local amount, _, _, crit = select(15, CombatLogGetCurrentEventInfo())
    if crit then Crit(amount, true, dest) end
  end
end

---------------------------------------------------------------------------
-- (1.2.1) WoW: Forever doesn't let addons read the combat log events at all, so crits are read from the
-- combat log lines the game writes in your chat ("Your Arcane Shot hit Boar 56 Arcane. (Critical)").
-- Only lines that start with You/Your count, so crits on you or from other players never set it off.
---------------------------------------------------------------------------
local CRIT_MARK = TEXT_MODE_A_STRING_RESULT_CRITICAL or "(Critical)"
local CRIT_SPELL = TEXT_MODE_A_STRING_RESULT_CRITICAL_SPELL
local YOU = { UNIT_YOU_SOURCE_POSSESSIVE or "Your", UNIT_YOU_SOURCE or "You" }
local HEALS = { "heal", "Heal" }
local function Clean(t)
  t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", "")
  return (t:gsub("^%s+", ""))
end
local lastLine, lastAt = nil, 0
local function ReadLine(text)
  if type(text) ~= "string" then return end
  seen.lines = (seen.lines or 0) + 1
  local t = Clean(text)
  t = t:gsub("^%[?%d%d?:%d%d[:%d]*%s*[AaPp]?%.?[Mm]?%.?%]?%s*", "")   -- (1.4.14) a chat timestamp in front
  -- (1.4.14) the last line that looks like a hit, for /crits debug
  if t:find("%d") and (t:find(" hit", 1, true) or t:lower():find("crit", 1, true)) then seen.sample = t:sub(1, 120) end
  local at = t:find(CRIT_MARK, 1, true) or (CRIT_SPELL and t:find(CRIT_SPELL, 1, true))
    or t:find("^You crit ") or t:find("^Your .- crits? ")
  if not at then return end
  local mine = false
  for _, y in ipairs(YOU) do if t:sub(1, #y) == y and t:sub(#y + 1, #y + 1):match("[%s']") then mine = true end end
  if not mine then return end
  -- one line can show up in two chat windows: count it once
  local now = GetTime()
  if t == lastLine and now - lastAt < 0.2 then return end
  lastLine, lastAt = t, now
  local body = t:sub(1, (t:find(CRIT_MARK, 1, true) or #t + 1) - 1):gsub("%b()", "")
  local amount
  for n in body:gmatch("%d[%d,%.]*") do amount = n end
  amount = amount and tonumber((amount:gsub("[,%.]", "")))
  if not amount then return end
  local heal = false
  for _, h in ipairs(HEALS) do if body:find(h, 1, true) then heal = true end end
  seen.hits = seen.hits + 1; seen.crits = seen.crits + 1
  seen.chat = (seen.chat or 0) + 1
  seen.last = t
  local guid
  pcall(function() guid = UnitExists("target") and UnitGUID("target") or nil end)
  Crit(amount, heal, guid)
end
local hooked = {}
local function HookChat()
  for i = 1, (NUM_CHAT_WINDOWS or 10) do
    local f = _G["ChatFrame" .. i]
    if f and not hooked[f] and f.AddMessage then
      hooked[f] = true
      hooksecurefunc(f, "AddMessage", function(_, text)
        if DB and not DB.off then
          local ok = pcall(ReadLine, text)
          if not ok then seen.secret = (seen.secret or 0) + 1 end
        end
      end)
    end
  end
end

-- (1.2.2) the other way in: the game tells unit frames when your target takes a crit (the same feed as the
-- numbers on a target portrait). Used when the chat lines can't be read. In a group it only counts while
-- you're attacking or just cast something, so other players' crits mostly stay quiet.
local acted = 0
-- (1.2.4) this client keeps these checks under C_Spell; the old names always said "no"
local function On(f, id)
  if not f then return false end
  local ok, v = pcall(f, id)
  return ok and v and true or false
end
local function Acting()
  if GetTime() - acted < 1.5 then return true end
  local cur = (C_Spell and C_Spell.IsCurrentSpell) or IsCurrentSpell
  local rep = (C_Spell and C_Spell.IsAutoRepeatSpell) or IsAutoRepeatSpell
  return On(cur, 6603) or On(rep, 75) or On(rep, 5019)   -- auto attack, Auto Shot, Shoot
end
-- (1.3.1) every mob with a nameplate counts too, not just your target, so AoE (Consecration, Multi-Shot,
-- Arcane Explosion) gets numbers. Keep enemy nameplates on to see them.
local function Which(unit)
  if unit == "target" then return "target" end
  if type(unit) == "string" and unit:match("^nameplate%d+$") then
    local same = false
    pcall(function() same = UnitIsUnit(unit, "target") end)
    if not same then pcall(function() same = UnitGUID(unit) == UnitGUID("target") end) end
    if same then return nil end   -- your target already reported this hit
    return unit
  end
end
-- (1.3.4) the same hit can come in twice (as your target and as its nameplate): the second one is dropped
local recentHits = {}
local function Repeat(amount, flag, unit)
  local now = GetTime()
  local who = unit
  pcall(function() who = UnitGUID(unit) or unit end)
  local key = tostring(who) .. ":" .. tostring(amount) .. ":" .. tostring(flag)
  for k, t in pairs(recentHits) do if now - t > 0.15 then recentHits[k] = nil end end
  if recentHits[key] then return true end
  recentHits[key] = now
  return false
end
-- (1.4.5) whose fight is it? Asked of the mob's threat list, the way other combat text addons on Forever do it.
--   "yes"  you or your pet are on it and nobody else in your group is
--   "wait" nobody is on it yet (the first hit of a pull)
--   "shared" someone else in your group is on it too (or the game hid the answer): your own swings and casts decide
--   "no"   someone outside your group tagged it
local function Get(f, ...)
  if not f then return nil end
  local ok, v = pcall(f, ...)
  if not ok then return nil end
  if issecretvalue and issecretvalue(v) then return "secret" end
  return v
end
local fights = {}   -- the last answer for each mob, for the killing blow (a dead mob has no threat list)
local function Whose(unit, guid, second)
  local now = GetTime()
  local last = guid and fights[guid]
  if Get(UnitIsDead, unit) == true then
    if last and last.v ~= "wait" and now - last.t < 10 then return last.v end
    if Get(UnitIsTapDenied, unit) == true then return "no" end
    return Grouped() and "shared" or "yes"
  end
  if last and now - last.t < 0.5 and last.v ~= "wait" then return last.v end
  local v
  if Get(UnitIsTapDenied, unit) == true then
    v = "no"
  else
    local mine, hidden = false, false
    for _, who in ipairs({ "player", "pet" }) do
      local s = Get(UnitThreatSituation, who, unit)
      if s == "secret" then hidden = true elseif s ~= nil then mine = true end
    end
    local others = false
    if Grouped() then
      local raid = IsInRaid and IsInRaid()
      local n = raid and (GetNumGroupMembers() or 0) or 4
      for i = 1, n do
        for _, who in ipairs(raid and { "raid" .. i, "raidpet" .. i } or { "party" .. i, "partypet" .. i }) do
          if Get(UnitExists, who) == true and Get(UnitIsUnit, who, "player") ~= true and Get(UnitIsUnit, who, "pet") ~= true then
            local s = Get(UnitThreatSituation, who, unit)
            if s == "secret" then hidden = true elseif s ~= nil then others = true end
          end
          if others then break end
        end
        if others then break end
      end
    end
    if others then v = "shared"
    elseif hidden then v = (not Grouped() and unit == "target") and "yes" or "shared"   -- solo, your own target is yours
    elseif mine then v = "yes"
    else v = second and "shared" or "wait" end
  end
  if guid then
    fights[guid] = { v = v, t = now }
    for k, f in pairs(fights) do if now - f.t > 30 then fights[k] = nil end end
  end
  return v
end
-- (1.4.5) on a mob your group shares, a hit is yours when one of your own actions lines up with it, the way
-- the other crit addons on Forever do it, with each action owning one hit:
--   * a melee swing (the game says when you swing) owns one physical hit on your target that lands within a
--     second, plus a same-moment proc like a Seal
--   * a spell you or your pet cast owns one hit of its school on the mob it was cast at: right away for melee
--     abilities, within 3 seconds for anything that flies. An instant area spell owns a hit on every mob it lands on
--   * while you channel, hits of the channel's school on its target are yours
-- A party member's hit that lands in the same instant can still slip through, but never more than one per
-- action of yours.
local swings, casts, channel = {}, {}, nil
local function Prune(list, now, keep) while list[1] and now - list[1].t > keep do table.remove(list, 1) end end
local MAGIC = { 2, 4, 8, 16, 32, 64 }   -- holy, fire, nature, frost, shadow, arcane
-- which magic schools a spell's text names, in the client's language ("Fire damage", "Feuerschaden")
local function Schools(desc)
  local found = {}
  if type(desc) ~= "string" or desc == "" or not (C_Spell and C_Spell.GetSchoolString) then return found end
  for _, m in ipairs(MAGIC) do
    local okS, word = pcall(C_Spell.GetSchoolString, m)
    if okS and type(word) == "string" and word ~= "" and desc:find(word, 1, true) then found[m] = true end
  end
  return found
end
-- a spell that names a magic school can't own a hit of another one
local function SchoolFits(c, school)
  if not next(c.schools) then return true end
  if school == nil or (issecretvalue and issecretvalue(school)) then return true end   -- (1.4.25) hidden school: can't rule it out
  return c.schools[school] == true
end
-- (1.4.22) channels that rain on an area: every rank of Blizzard, Rain of Fire, Hurricane and Volley (physical)
local AREA_CHANNEL = { [10] = 16, [6141] = 16, [8427] = 16, [10185] = 16, [10186] = 16, [10187] = 16,
                       [5740] = 4, [6219] = 4, [11677] = 4, [11678] = 4,
                       [16914] = 8, [17401] = 8, [17402] = 8,
                       [1510] = 1, [14294] = 1, [14295] = 1 }
local areaNames
local function AreaChannel(id)
  if id == nil or (issecretvalue and issecretvalue(id)) then return false end
  local school = AREA_CHANNEL[id]
  if not school then
    -- WoW: Forever can give a spell its own id: match it by name (in the client's language)
    if not areaNames then
      areaNames = {}
      for sid, sc in pairs(AREA_CHANNEL) do
        local n
        pcall(function() n = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(sid)) or (GetSpellInfo and GetSpellInfo(sid)) end)
        if type(n) == "string" and n ~= "" then areaNames[n] = sc end
      end
    end
    local n
    pcall(function() n = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)) or (GetSpellInfo and GetSpellInfo(id)) end)
    if type(n) == "string" and not (issecretvalue and issecretvalue(n)) then school = areaNames[n] end
  end
  if not school then return false end
  return true, school == 1
end
-- (1.4.23) what you're channeling right now, straight from the game (by id, then by name); a channel the game
-- won't name at all counts as an area channel for its magic ticks. seen.chan is the /crits debug line.
local function LiveChannel()
  if not channel or channel.area or channel.live then return end
  local name, id
  pcall(function()
    local r = { UnitChannelInfo("player") }
    name, id = r[1], r[8]
  end)
  local nameOK = type(name) == "string" and not (issecretvalue and issecretvalue(name))
  local idOK = id ~= nil and not (issecretvalue and issecretvalue(id))
  local area, phys = false, false
  if idOK then area, phys = AreaChannel(id) end
  if not area and nameOK then
    AreaChannel(-1)   -- builds the name list
    local sc = areaNames and areaNames[name]
    if sc then area, phys = true, sc == 1 end
  end
  if area then
    channel.area, channel.physical, channel.how = true, phys, "live"
  elseif not nameOK and not idOK and (name ~= nil or channel.hidden) then
    channel.area, channel.physical, channel.how = true, false, "hidden"   -- the game won't say: magic ticks count
  end
  if area or nameOK or idOK or channel.area then channel.live = true end   -- an answer: no need to ask again
  seen.chan = (nameOK and name or "hidden") .. ", area " .. (channel.area and ("yes (" .. channel.how .. ")") or "no")
end
local PHYS_RANGED = { HUNTER = true, WARRIOR = true, ROGUE = true }
local lastSwingAt = 0
-- (1.4.24) are you close enough to your target to be hitting it? (Attack's own range; when the game won't say,
-- only if you really swung in the last few seconds)
local function InMelee()
  local r
  pcall(function()
    if C_Spell and C_Spell.IsSpellInRange then r = C_Spell.IsSpellInRange(6603, "target") end
    if r == nil and IsSpellInRange and GetSpellInfo then r = IsSpellInRange(GetSpellInfo(6603), "target") end
  end)
  if issecretvalue and issecretvalue(r) then r = nil end
  if r == true or r == 1 then return true end
  if r == false or r == 0 then return false end
  return GetTime() - lastSwingAt < 4
end
local function OnCast(unit, id)
  if id == nil or (issecretvalue and issecretvalue(id)) then return end
  local now = GetTime()
  Prune(casts, now, 3)
  local harmful, desc, ranged = false, nil, false
  pcall(function() harmful = C_Spell.IsSpellHarmful(id) and true or false end)
  pcall(function() desc = C_Spell.GetSpellDescription(id) end)
  pcall(function() local i = C_Spell.GetSpellInfo(id); ranged = i ~= nil and (i.maxRange or 0) > 5 end)
  if issecretvalue and (issecretvalue(harmful) or issecretvalue(desc) or issecretvalue(ranged)) then harmful, desc, ranged = true, nil, true end
  local schools = Schools(desc)
  -- Arcane Explosion and the like aren't cast at anything: they own same-moment hits of their school.
  -- Spells that are neither harmful nor name a school (buffs, totems, mounts) aren't attacks.
  local area = not harmful
  if area and not next(schools) then return end
  local at
  if not area then pcall(function() at = UnitGUID(unit == "pet" and "pettarget" or "target") end) end
  if issecretvalue and issecretvalue(at) then at = nil end
  -- (1.4.24) a ranged spell from a class with no ranged weapon attacks (a druid's Wrath, a priest's Smite) never owns
  -- a physical hit: that was a party hunter's crit showing up as yours when the spell's school was hidden
  local cls
  pcall(function() cls = select(2, UnitClass("player")) end)
  if issecretvalue and issecretvalue(cls) then cls = nil end
  local magicOnly = ranged and unit ~= "pet" and cls ~= nil and not PHYS_RANGED[cls]
  -- (1.4.25) a wand's Shoot: its hits are magic, but in dungeons the game can hide the school (so they look
  -- physical). It's your auto attack, never a spell that should turn those hits away
  local wand = id == 5019
  if wand then magicOnly = false; seen.wandShots = (seen.wandShots or 0) + 1 end
  casts[#casts + 1] = { t = now, guid = at, schools = schools, ranged = ranged, area = area, hit = {}, magicOnly = magicOnly, auto = wand or nil }
end
local function OnRangedSwing()
  local now = GetTime()
  Prune(casts, now, 3)
  local at
  pcall(function() at = UnitGUID("target") end)
  casts[#casts + 1] = { t = now, guid = at, schools = { }, ranged = true, hit = {}, auto = true }   -- Auto Shot or Shoot: it still has to fly
end
local function OnSwing(...)
  local ranged = (Enum and Enum.PlayerSwingType and Enum.PlayerSwingType.Ranged) or 2
  local hidden = false
  seen.swings = (seen.swings or 0) + 1
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if issecretvalue(v) then hidden = true elseif v == ranged then return OnRangedSwing() end
  end
  -- (1.4.13) in dungeons the game can hide which kind of swing it was: Auto Shot or Shoot running means ranged
  if hidden then
    seen.swingHidden = (seen.swingHidden or 0) + 1
    local auto = false
    pcall(function() auto = (IsAutoRepeatSpell and (IsAutoRepeatSpell(GetSpellInfo and GetSpellInfo(75) or "Auto Shot")
      or IsAutoRepeatSpell(GetSpellInfo and GetSpellInfo(5019) or "Shoot"))) and true or false end)
    if auto == true then return OnRangedSwing() end
  end
  local now = GetTime()
  Prune(swings, now, 1.5)
  swings[#swings + 1] = { t = now }
  lastSwingAt = now
end
local function CastOwns(c, guid, physical, school, t, sameOnly)
  local age = t - c.t
  if age < -0.15 then return false end
  local same = age <= 0.05
  if sameOnly and not same then return false end
  if not same and age > (c.ranged and 3 or 0.4) then return false end
  if not SchoolFits(c, school) then return false end
  -- (1.4.24) a caster's ranged spell never owns a physical hit. (1.4.25) only a hit the game says is physical:
  -- in dungeons it often hides the school, and turning those away hid your own Smite and Mind Blast numbers
  if school == 1 and c.magicOnly then return false end
  local key = guid or "?"
  if c.hit[key] then return false end
  if c.area then
    if physical or not same then return false end
  elseif not (guid ~= nil and guid == c.guid and not c.used) then
    if not (same and not physical) then return false end   -- an instant spell landing on more than one mob
  end
  c.hit[key] = true
  if guid ~= nil and guid == c.guid then c.used = true end
  return true
end
local lastAuto = 0
-- (1.4.15) is your auto attack or Auto Shot going, and how often does it fire? (seconds, or nil when neither is on)
local function AutoOn()
  local cur = (C_Spell and C_Spell.IsCurrentSpell) or IsCurrentSpell
  local rep = (C_Spell and C_Spell.IsAutoRepeatSpell) or IsAutoRepeatSpell
  local function on(f, id)
    if not f then return false end
    local ok, v = pcall(f, id)
    if ok and v == true then return true end
    local n = GetSpellInfo and GetSpellInfo(id)
    if n then ok, v = pcall(f, n); return ok and v == true end
    return false
  end
  if on(cur, 6603) then   -- Auto Attack
    local speed = 2
    pcall(function() local s1 = UnitAttackSpeed("player"); if type(s1) == "number" and s1 > 0.5 then speed = s1 end end)
    return speed, true
  end
  if on(rep, 75) then     -- Auto Shot
    local speed = 2.8
    pcall(function() local s1 = UnitRangedDamage("player"); if type(s1) == "number" and s1 > 0.5 then speed = s1 end end)
    return speed
  end
  if on(rep, 5019) then   -- (1.4.25) a wand's Shoot: its hits are magic (or hidden), so it's checked for any school
    local speed = 1.5
    pcall(function() local s1 = UnitRangedDamage("player"); if type(s1) == "number" and s1 > 0.5 then speed = s1 end end)
    return speed, false, true
  end
end
local function Claim(guid, onTarget, school, t)
  local physical = school == 1 or school == nil
  -- (1.4.23) a hidden mob id (Forever hides them in some fights) can't be compared: that error used to end this
  -- whole check, so channel ticks were never yours
  local plain = guid ~= nil and not (issecretvalue and issecretvalue(guid))
  if channel and t <= channel.stop + 1 and not physical and plain and channel.guid and guid == channel.guid and SchoolFits(channel, school) then
    return true
  end
  -- (1.4.22) an area channel (Blizzard, Rain of Fire, Hurricane, Volley) lands on every mob in it, not just your
  -- target: one tick of its school on each mob, about once a second, is yours
  -- (1.4.23) not known at the start? Ask the game what you're channeling right now; and when it won't say at all,
  -- a magic channel's ticks count the same way
  if channel and not channel.area and t <= channel.stop + 1.2 then pcall(LiveChannel) end
  if channel and channel.area and t <= channel.stop + 1.2 and SchoolFits(channel, school) and (not physical or channel.physical) then
    local key = plain and guid or ("?" .. tostring(t))
    local last = channel.hit[key]
    if not last or t - last >= 0.6 then channel.hit[key] = t; seen.areaClaims = (seen.areaClaims or 0) + 1; return true end
  end
  -- 1) a spell from this very instant (Sinister Strike, Arcane Explosion)
  for i = #casts, 1, -1 do if CastOwns(casts[i], guid, physical, school, t, true) then if casts[i].auto then lastAuto = t end return true end end
  -- 2) a melee swing
  if onTarget then
    for _, w in ipairs(swings) do
      if t - w.t >= -0.4 and t - w.t <= 1 then
        if physical and not w.used then w.used = t; lastAuto = t return true end
        if not physical and w.used and math.abs(w.used - t) <= 0.05 and not w.proc then w.proc = true return true end   -- a Seal riding the swing
      end
    end
  end
  -- 3) a spell still on its way, newest first
  for i = #casts, 1, -1 do if CastOwns(casts[i], guid, physical, school, t, false) then if casts[i].auto then lastAuto = t end return true end end
  -- 4) (1.4.14) in dungeons the game doesn't report every swing: while your auto attack is on, one physical hit
  -- on your target per swing of your weapon is taken as yours (never more than one a swing, counting the ones above)
  -- (1.4.24) only when you're actually in melee range: a caster with auto attack left on, standing back, used to
  -- get one of a party member's hits per swing (with the crit sound)
  -- (1.4.25) a wand counts too, for any school: in dungeons the game often doesn't report the shot at all,
  -- so wand hits on your target were never yours and no numbers showed while wanding in a group
  local speed, melee, isWand = nil, nil, false
  if onTarget then
    local s1, m1, wand = AutoOn()
    if physical or wand then speed, melee, isWand = s1, m1, wand and true or false end
  end
  if speed and melee and not InMelee() then speed = nil; seen.notMelee = (seen.notMelee or 0) + 1 end
  if speed then
    if t - lastAuto >= speed * 0.8 then lastAuto = t; seen.autoClaims = (seen.autoClaims or 0) + 1; if isWand then seen.wandClaims = (seen.wandClaims or 0) + 1 end; return true end
  end
  return false
end
local Mine
local function OnUnitCombat(unit, action, flag, amount, school)
  seen.uc = (seen.uc or 0) + 1
  local u = Which(unit)
  if not u then return end
  if u ~= "target" then seen.plates = (seen.plates or 0) + 1 end
  local ok, hit, crit = pcall(function() return action == "WOUND", flag == "CRITICAL" end)
  if not ok then seen.ucHidden = (seen.ucHidden or 0) + 1 return end
  -- (1.4.26) your misses show too (Misses setting, on by default like the game's own text)
  local word
  if not hit then
    pcall(function() if MISSES[action] then word = action end end)
    if not (word and Replacing() and not DB.noMiss) then return end
    crit = false
  end
  local okR, dup = pcall(Repeat, amount, flag, unit)
  if okR and dup then return end
  -- (1.4.5) only hits on a mob that only you (and your pet) are fighting count. Forever doesn't say who
  -- hit it, so the mob's threat list decides: anyone else on it, and the hit could be theirs.
  local guid
  pcall(function() guid = UnitGUID(u) end)
  local okW, whose = pcall(Whose, u, guid)
  if not okW then whose = "shared" end
  if whose == "no" then seen.notMine = (seen.notMine or 0) + 1 return end
  local t = GetTime()
  local function Shared()
    -- checked a moment later, once every swing and cast from this instant has come in
    -- (1.4.14) a quarter second: in dungeons your swing can be reported a moment after the hit it made
    C_Timer.After(0.25, function()
      local okC, mine = pcall(Claim, guid, u == "target", school, t)
      if okC and mine then seen.claimed = (seen.claimed or 0) + 1; pcall(Mine, u, guid, crit, amount, school, word)
      else seen.notMine = (seen.notMine or 0) + 1 end
    end)
  end
  if whose == "shared" then Shared() return end
  if whose == "wait" then
    -- the first hit of a pull can land before the threat list catches up: look again in a moment
    C_Timer.After(0.2, function()
      local same = false
      pcall(function() same = guid ~= nil and UnitGUID(u) == guid end)   -- a nameplate can belong to another mob by now
      if not same then return end
      local ok2, again = pcall(Whose, u, guid, true)
      if ok2 and again == "yes" then pcall(Mine, u, guid, crit, amount, school, word)
      elseif ok2 and again == "shared" then
        local okC, mine = pcall(Claim, guid, u == "target", school, t)
        if okC and mine then seen.claimed = (seen.claimed or 0) + 1; pcall(Mine, u, guid, crit, amount, school, word)
        else seen.notMine = (seen.notMine or 0) + 1 end
      else seen.notMine = (seen.notMine or 0) + 1 end
    end)
    return
  end
  Mine(u, guid, crit, amount, school, word)
end
Mine = function(u, guid, crit, amount, school, word)
  if word then seen.misses = (seen.misses or 0) + 1; pcall(ShowWord, word, guid); return end
  if not crit then
    if Replacing() then
      pcall(ShowSmall, amount, guid, school)
    end
    return
  end
  seen.ucCrits = (seen.ucCrits or 0) + 1
  if (seen.chat or 0) > 0 then return end   -- the chat lines work this session: they're exact, use those
  seen.hits = seen.hits + 1; seen.crits = seen.crits + 1
  local shown = "?"
  pcall(function() shown = tostring(amount) end)
  seen.last = u .. " crit " .. shown
  Crit(amount, false, guid)
end
local feed = CreateFrame("Frame")
feed:SetScript("OnEvent", function(_, e, unit, a, b, c, d)
  -- (1.4.11) only a hidden unit is skipped. The damage amount is hidden from addons on Forever everywhere, and
  -- this part already handles that (1.4.7 shows hidden amounts); 1.4.9 skipped every hit for it, so no numbers showed
  -- (1.4.13) a swing's first value is the kind of swing, not a unit: in dungeons the game hides it, and skipping
  -- it here lost every melee swing there, so your plain white hits never showed in a group
  if e == "PLAYER_SWING" then if DB and not DB.off then pcall(OnSwing, unit, a, b) end return end
  if issecretvalue(unit) then return end
  if not DB or DB.off then return end
  if e == "UNIT_SPELLCAST_SUCCEEDED" then
    if unit == "player" then acted = GetTime() end
    pcall(OnCast, unit, b)   -- unit, cast, spell
    return
  elseif e == "UNIT_SPELLCAST_CHANNEL_START" then
    -- (1.4.23) every read here is guarded: a hidden spell text or target used to stop the channel being noted at all
    local desc, at
    pcall(function() desc = C_Spell.GetSpellDescription(b) end)
    if issecretvalue(desc) then desc = nil end
    pcall(function() at = UnitGUID("target") end)
    if issecretvalue(at) then at = nil end
    local schools = {}
    pcall(function() schools = Schools(desc) end)
    channel = { stop = math.huge, schools = schools, guid = at, hit = {}, hidden = issecretvalue(b) or b == nil }
    pcall(function() channel.area, channel.physical = AreaChannel(b) end)
    if channel.area then channel.how = "id"; seen.chan = "by id, area yes" else pcall(LiveChannel) end
    return
  elseif e == "UNIT_SPELLCAST_CHANNEL_STOP" then
    if channel then channel.stop = GetTime() end
    return
  end
  local ok = pcall(OnUnitCombat, unit, a, b, c, d)
  if not ok then seen.ucHidden = (seen.ucHidden or 0) + 1 end
end)
local function WatchTarget()
  pcall(feed.RegisterEvent, feed, "UNIT_COMBAT")   -- every unit: your target and every nameplate
  if feed.RegisterUnitEvent then
    pcall(feed.RegisterUnitEvent, feed, "UNIT_SPELLCAST_SUCCEEDED", "player", "pet")
    pcall(feed.RegisterUnitEvent, feed, "UNIT_SPELLCAST_CHANNEL_START", "player")
    pcall(feed.RegisterUnitEvent, feed, "UNIT_SPELLCAST_CHANNEL_STOP", "player")
  end
  pcall(feed.RegisterEvent, feed, "PLAYER_SWING")   -- (1.4.5) your own melee swings
end

-- (1.4.15) your pet's numbers, read from the game's own damage meter: each time your pet's total for an ability goes
-- up, that step is one of its hits, exactly (the meter is read for your pet alone, so a party member's hits never
-- show). They float up from your target, small and white, while Crit Numbers draws your numbers.
local petMeter = { last = {}, started = false, shown = 0, hl = {}, crits = 0 }
-- (1.4.16) a pet hit well above that ability's usual hit is a crit (the game hides the crit flag): 1.7x to 2.6x the
-- middle of its last plain hits. More than 2.6x is two hits added together, so it stays a plain number
local function PetCrit(id, step)
  local list = petMeter.hl[id]
  if not list then list = {}; petMeter.hl[id] = list end
  local crit = false
  if #list >= 3 then
    local t = {}
    for i, v in ipairs(list) do t[i] = v end
    table.sort(t)
    local mid = t[math.floor((#t + 1) / 2)]
    local r = mid > 0 and step / mid or 0
    crit = r >= 1.7 and r <= 2.6
  end
  if not crit then
    table.insert(list, step)
    if #list > 15 then table.remove(list, 1) end
  end
  return crit
end
-- (1.4.19) how much of one meter line is your pet's. Its details can be one table or a list of them (one per who hit):
-- true = all pet, false = all yours, "part" = shared, with the pet's amount
-- (1.4.20) your pet's abilities by name, from its spellbook (Claw, Bite, Growl...): on Forever its hits sit in your
-- meter line without being marked as the pet's, so a line whose ability is one of these is the pet's
local petBook, petBookAt = {}, -100
local function PetBook()
  if GetTime() - petBookAt < 10 then return petBook end
  petBookAt = GetTime()
  local book = {}
  pcall(function()
    local SB = C_SpellBook
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Pet
    local n = (SB and SB.HasPetSpells and SB.HasPetSpells()) or (HasPetSpells and HasPetSpells()) or 0
    for i = 1, (type(n) == "number" and n or 0) do
      local name
      if SB and SB.GetSpellBookItemName and bank then name = SB.GetSpellBookItemName(i, bank)
      elseif GetSpellBookItemName then name = GetSpellBookItemName(i, BOOKTYPE_PET or "pet") end
      if type(name) == "string" and not issecretvalue(name) then book[name] = true end
    end
  end)
  petBook = book
  return book
end
local function MeterName(id)
  if C_Spell and C_Spell.GetSpellName then local ok, n = pcall(C_Spell.GetSpellName, id); if ok and type(n) == "string" and not issecretvalue(n) then return n end end
  if GetSpellInfo then local ok, n = pcall(GetSpellInfo, id); if ok and type(n) == "string" and not issecretvalue(n) then return n end end
end
local function PetPart(sp)
  local d = sp.combatSpellDetails
  local petName = UnitName and UnitName("pet")
  if issecretvalue(petName) then petName = nil end
  if type(d) == "table" then
    if d.isPet ~= nil then if d.isPet == true then return true end
    else
      local pet, n, all = 0, 0, 0
      for _, x in ipairs(d) do
        if type(x) == "table" then
          all = all + 1
          if x.isPet == true or (petName and x.unitName == petName) then n = n + 1; if type(x.amount) == "number" then pet = pet + x.amount end end
        end
      end
      if n > 0 then if n == all then return true end return "part", pet end
    end
    if petName and d.unitName == petName then return true end
  end
  -- the pet's own abilities (Claw, Bite...), named in its spellbook
  local name = MeterName(sp.spellID)
  if name and PetBook()[name] then return true end
  return false
end
local function PetTick()
  if not (DB and DB.pet and Replacing()) then petMeter.why = "Pet Crits or Damage Numbers is off" return end
  local DM, E = C_DamageMeter, Enum
  if not (DM and DM.GetCombatSessionSourceFromType and E and E.DamageMeterSessionType and E.DamageMeterType) then petMeter.why = "no damage meter" return end
  local pg = UnitGUID("pet")
  if not pg then petMeter.why = "no pet out"; wipe(petMeter.last) return end
  if issecretvalue(pg) then petMeter.why = "the game hides your pet's ID"; petMeter.hiddenID = (petMeter.hiddenID or 0) + 1 return end
  -- a new fight starts the meter over
  local okS, sess = pcall(DM.GetCombatSessionFromType, E.DamageMeterSessionType.Current, E.DamageMeterType.DamageDone)
  if okS and type(sess) == "table" and not issecretvalue(sess) then
    local sid = sess.sessionID or sess.combatSessionID or sess.id
    if not issecretvalue(sid) and sid ~= nil then
      -- (1.4.21) out of combat a new session only learns where the totals stand (it showed whole-fight totals as hits)
      if petMeter.sess ~= nil and sid ~= petMeter.sess then wipe(petMeter.last); if not InCombatLockdown() then petMeter.started = false end end
      petMeter.sess = sid
    end
  end
  local ok, src = pcall(DM.GetCombatSessionSourceFromType, E.DamageMeterSessionType.Current, E.DamageMeterType.DamageDone, pg)
  if not ok then petMeter.why = "meter error: " .. tostring(src) return end
  if type(src) ~= "table" then petMeter.why = "meter has no line for your pet" return end
  if issecretvalue(src) or issecretvalue(src.combatSpells) then petMeter.why = "the game hides your pet's meter line"; petMeter.hidden = (petMeter.hidden or 0) + 1 return end
  -- (1.4.19) each pet ability's total, added up across every line the meter lists it on (one per mob it hit).
  -- Your pet's own line first; on Forever its hits sit in YOUR line instead, marked as the pet's
  local totals, from, n = {}, "pet's line", 0
  local function Add(id, amt) if not totals[id] then n = n + 1 end; totals[id] = (totals[id] or 0) + amt end
  for _, sp in ipairs(src.combatSpells or {}) do
    local id, total = sp.spellID, sp.totalAmount
    if issecretvalue(id) or issecretvalue(total) then petMeter.hiddenNum = (petMeter.hiddenNum or 0) + 1
    elseif type(id) == "number" and type(total) == "number" then Add(id, total) end
  end
  if n == 0 then
    local okP, mine = pcall(DM.GetCombatSessionSourceFromType, E.DamageMeterSessionType.Current, E.DamageMeterType.DamageDone, UnitGUID("player"))
    if okP and type(mine) == "table" and not issecretvalue(mine) and not issecretvalue(mine.combatSpells) then
      from = "your line"
      for _, sp in ipairs(mine.combatSpells or {}) do
        local id, total = sp.spellID, sp.totalAmount
        if not issecretvalue(id) and not issecretvalue(total) and type(id) == "number" and type(total) == "number" then
          local ok, isPet, petAmt = pcall(PetPart, sp)
          if ok and isPet == true then Add(id, total)
          elseif ok and isPet == "part" and type(petAmt) == "number" and petAmt > 0 then Add(id, petAmt) end
        end
      end
    elseif okP and type(mine) == "table" then
      petMeter.why = "the game hides your meter line"; petMeter.hidden = (petMeter.hidden or 0) + 1 return
    end
  end
  petMeter.why = "reading fine (" .. n .. " pet abilities, " .. from .. ")"
  local tg
  pcall(function() tg = UnitGUID("target") end)
  for id, total in pairs(totals) do
    do
      local was = petMeter.last[id]
      if was == nil and petMeter.started then was = 0 end   -- an ability the pet hasn't used yet this fight
      petMeter.last[id] = total
      -- (1.4.20) a smaller total is a mob leaving the meter: noted, never shown as one giant hit
      -- (1.4.21) your pet only hits in combat: a jump after the fight is the meter catching up, never a new hit or crit
      if was and total > was and petMeter.started and InCombatLockdown() then
        petMeter.shown = petMeter.shown + 1
        local step = math.floor(total - was + 0.5)
        local okC, isCrit = pcall(PetCrit, id, step)
        if okC and isCrit then petMeter.crits = petMeter.crits + 1; pcall(Crit, step, false, tg, true)
        else pcall(ShowSmall, step, tg, 1) end
      end
    end
  end
  petMeter.started = true   -- the first look only learns where the totals stand
end
local petFrame = CreateFrame("Frame")
local petAcc = 0
petFrame:SetScript("OnUpdate", function(_, el)
  petAcc = petAcc + el
  if petAcc < 0.1 then return end
  petAcc = 0
  pcall(PetTick)
end)

local MinimapButton   -- made further down, after the settings
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("UNIT_PET")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
-- older clients still hand addons the combat log; Forever (which has C_DamageMeter) blocks asking for it
if not C_DamageMeter then ev:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED") end
ev:SetScript("OnEvent", function(_, e, a1)
  if AnySecret(a1) then return end   -- (Forever) a hidden value: nothing to do with it
  if e == "COMBAT_LOG_EVENT_UNFILTERED" then
    if DB then OnCombat() end
  elseif e == "ADDON_LOADED" then
    if a1 ~= ADDON then return end
    CritSoundsDB = CritSoundsDB or {}
    DB = CritSoundsDB
    for k, v in pairs(DEFAULTS) do if DB[k] == nil then DB[k] = v end end
    -- (1.4.5) an early 1.4.5 test build switched Damage Numbers to the game's: put it back
    if DB.gameNumbers145 then DB.gameNumbers145 = nil; DB.replace = true end
    -- (1.3.6) crit sizes went up a step: move an older pick up with them
    if not DB.size2 then
      DB.size2 = true
      local up = { [36] = 48, [48] = 64, [64] = 80 }
      DB.size = up[DB.size or 48] or 64
    end
  elseif e == "PLAYER_LOGIN" then
    me, pet = UnitGUID("player"), UnitGUID("pet")
    if not DB.pack and PACKS[1] then DB.pack = PACKS[1].key end
    pcall(MinimapButton)
    if C_DamageMeter then HookChat(); WatchTarget() end
    pcall(GameNumbers)
    if ns.stuck and Replacing() then
      Say("the game won't let addons switch its own damage numbers off. Turn them off in the game's Options, under Combat, so only Dalorrian's show.")
    end
  elseif e == "UNIT_PET" then
    pet = UnitGUID("pet")
  elseif e == "GROUP_ROSTER_UPDATE" or e == "PLAYER_REGEN_ENABLED" then
    if DB then pcall(GameNumbers) end   -- (1.4.5) joined or left a group: who draws your normal hits
  end
end)

local function Test()
  if not DB then return end
  local n = 0
  local function One()
    n = n + 1
    local heal = n == 3
    local amount = heal and math.random(300, 900) or math.random(400, 2400)
    local guid = UnitExists("target") and UnitGUID("target") or nil
    if DB.numbers then ShowNumber(amount, heal, guid) end
    if DB.sound then Sound() end
    if n < 3 then C_Timer.After(0.7, One) end
  end
  One()
end

---------------------------------------------------------------------------
-- Settings & Help (Help.lua, shared by Dalorrian's addons) and a minimap button
---------------------------------------------------------------------------
local OnOff = { { "On", true }, { "Off", false } }
ns.HelpConfig = {
  title = "Dalorrian's Crit Numbers",
  tag = "Dalorrian's Crit Numbers",
  settings = {
    { label = "Addon", choices = { { "On", "on" }, { "Off", "off" } },
      get = function() return DB.off and "off" or "on" end,
      set = function(v) DB.off = (v == "off") or nil; pcall(GameNumbers) end },
    { label = "Sound", cycle = true,
      choices = { { "Off", "off" } },
      get = function() return DB.sound and (Pack(DB.pack) and Pack(DB.pack).key) or "off" end,
      set = function(v)
        if v == "off" then DB.sound = false else DB.sound = true; DB.pack = v; Sound(true) end   -- you hear it as you pick it
      end },
    { label = "Volume", slider = { 10, 100, 10 }, format = function(v) return v .. "%" end,
      get = function() return DB.volume or 100 end,
      set = function(v) DB.volume = v end,
      release = function() if DB.sound then Sound(true) end end },
    { label = "Sound Gap", choices = { { "None", 0 }, { "1 Sec", 1 }, { "3 Sec", 3 } },
      get = function() return DB.gap or 0 end, set = function(v) DB.gap = v end },
    { label = "Big Numbers", choices = OnOff,
      get = function() return DB.numbers and true or false end, set = function(v) DB.numbers = v; pcall(GameNumbers) end },
    { label = "Damage Numbers", choices = { { "Dalorrian's", true }, { "The Game's", false } },
      get = function() return DB.replace and true or false end, set = function(v) DB.replace = v; pcall(GameNumbers) end },
    -- (1.3.6) bigger crits, and the size of normal hits is yours to pick too
    { label = "Crit Number Size", choices = { { "Big", 48 }, { "Bigger", 64 }, { "Huge", 80 } },
      get = function() return DB.size or 64 end, set = function(v) DB.size = v; ShowNumber(math.random(400, 2400), false) end },
    -- (1.3.11) one button that steps through every color: your crits, your pick
    { label = "Crit Color", cycle = true, choices = { { "Purple", "purple" }, { "Orange", "orange" }, { "Gold", "gold" },
      { "Cyan", "cyan" }, { "Red", "red" }, { "Pink", "pink" }, { "White", "white" }, { "Lime", "lime" } },
      get = function() return DB.critColor or "purple" end, set = function(v) DB.critColor = v; ShowNumber(math.random(400, 2400), false) end },
    -- (1.4.16) your pet's crits get their own color
    { label = "Pet Crit Color", cycle = true, choices = { { "Orange", "orange" }, { "Purple", "purple" }, { "Gold", "gold" },
      { "Cyan", "cyan" }, { "Red", "red" }, { "Pink", "pink" }, { "White", "white" }, { "Lime", "lime" } },
      get = function() return DB.petColor or "orange" end, set = function(v) DB.petColor = v; ShowNumber(math.random(200, 1200), false, nil, true) end },
    -- (1.4.26) on by default: the game's own "Miss" went away with its damage numbers
    { label = "Misses", choices = { { "Show", "show" }, { "Hide", "hide" } },
      get = function() return DB.noMiss and "hide" or "show" end,
      set = function(v) DB.noMiss = (v == "hide") or nil; if v == "show" then ShowWord("MISS") end end },
    { label = "Hit Number Size", choices = { { "Small", 22 }, { "Medium", 28 }, { "Large", 36 } },
      get = function() return DB.hitSize or 28 end, set = function(v) DB.hitSize = v; ShowSmall(math.random(40, 240), nil, 1) end },
    { label = "Heal Crits", choices = OnOff,
      get = function() return DB.heals and true or false end, set = function(v) DB.heals = v end },
    { label = "Pet Crits", choices = OnOff,
      get = function() return DB.pet and true or false end, set = function(v) DB.pet = v end },
  },
  notes = {
    { v = "1.4.26", "Your misses show again: Miss, Dodge, Parry, Resist and the like pop up small and grey on the mob, the way the game shows them. They went missing because the game's own damage numbers (and its Miss text with them) are switched off while Crit Numbers draws your hits. New setting, Misses: Show (the default) or Hide" },
    { v = "1.4.25", "Wands: your wand hits show again in dungeons and groups, crits and all. The game often hides the wand shot (and its damage school) there, so the hits on your target weren't counted as yours. Now while Shoot is on, one hit on your target per shot of your wand is yours", "Groups: your Smite, Mind Blast and other spells show again when the game hides their school (1.4.24 was turning those away along with a party member's physical hits)" },
    { v = "1.4.24", "Groups: party members' hits no longer show as yours. A caster with auto attack left on (standing back and casting) was getting a party member's melee or ranged hit, crit sound and all, and a ranged spell like Wrath could take a hunter's crit when the game hid the spell's school. Thanks AvistoGaming for the report" },
    { v = "1.4.23", "Blizzard, Rain of Fire, Hurricane and Volley in a group, second try: the game hiding the spell or your target no longer stops the channel being noticed, it's also checked by what you're channeling right now, and a channel the game won't name at all counts too. /crits debug shows the last channel it saw. Thanks wrik for the debug" },
    { v = "1.4.22", "Blizzard, Rain of Fire, Hurricane and Volley show their numbers on every mob they hit (keep enemy nameplates on), not just your target. Thanks wrik for the report" },
    { v = "1.4.21", "No more fake pet crits when a fight ends: the damage meter catches up after the last hit, and that jump used to show as a big pet crit. Pet numbers now only show while you're in combat" },
    { v = "1.4.20", "Your pet's numbers, take three: WoW: Forever puts your pet's hits in your own line of the damage meter without saying they're the pet's, so Crit Numbers now knows them by name from your pet's spellbook (Claw, Bite and the rest)" },
    { v = "1.4.19", "Your pet's numbers, take two: the damage meter lists each pet ability once per mob it hit, and when the pet shares a line with you only its part counts. Those are added up now, so each pet hit shows once at its real size" },
    { v = "1.4.18", "Your pet's numbers show up again: on WoW: Forever the game keeps your pet's hits in your own line of the damage meter, and Crit Numbers now reads them from there" },
    { v = "1.4.17", "/crits debug now says why your pet's numbers aren't showing (no pet out, or what the game is hiding), to find the cause in dungeons" },
    { v = "1.4.16", "Your pet's crits now show big, with their own color: pick it under Pet Crit Color in Settings (orange to start). The game hides whether a pet hit crit, so a pet hit well above that ability's usual hit counts as a crit" },
    { v = "1.4.15", "Hunters get their Auto Shot numbers in dungeons too: while Auto Shot is on, one physical hit on your target per shot is taken as yours", "Your pet's damage numbers are back, small and white, read from the game's own damage meter so a party member's hits never show as your pet's" },
    { v = "1.4.14", "Your white hits show in dungeons again: the addon now waits a moment for your swing to be reported, and while your auto attack is on it takes one hit on your target per swing as yours" },
    { v = "1.4.13", "Your plain white hits show in dungeons again: the game hides which kind of swing it was there, and those swings were skipped" },
    { v = "1.4.12", "The Halo Pack and Wow Pack sounds are back: their sound files were missing from the download, so picking either one played nothing. Crit sounds also play even if the big number can't be shown" },
    { v = "1.4.11", "Fixed Dalorrian's crit numbers not showing at all (since 1.4.9). The game's own numbers were unaffected" },
    { v = "1.4.10", "More dungeon and raid fixes: a few more details the game hides there (like whether someone is away) are now skipped quietly instead of causing errors" },
    { v = "1.4.9", "Works in dungeons and raids without errors. WoW: Forever hides some details from addons there, and this addon now quietly skips them" },
    { v = "1.4.8", "Damage Numbers sticks to what you picked, in a group too. Before, joining or leaving a group switched between the game's numbers and these" },
    { v = "1.4.7", "Big crit numbers show again when the game hides the amount from addons (they used to be skipped, only the sound played)",
      "If the game won't let the addon switch its own damage numbers off, it tells you once so you can turn them off in Options" },
    { v = "1.4.6", "Fixed a memory leak: number frames could be lost on hits where the game hides the damage amount" },
    { v = "1.4.5", "Only your hits and your pet's hits get numbers now. Forever doesn't tell addons who hit a mob, so Crit Numbers checks the mob's threat list: if anyone else is fighting it, their hits stay off your screen",
      "In a group, your normal hits use the game's own numbers (they only ever show yours). Big crit numbers and crit sounds still play in dungeons: on a mob your group shares, a crit counts when it lines up with your own swing or spell" },
    { v = "1.4.4", "New sound packs from Dalorrian under Sound: Halo Pack and Wow Pack" },
    { v = "1.4.3", "Crit Number Size now reads Big, Bigger and Huge" },
    { v = "1.4.2", "Shows up everywhere as Dalorrian's Crit Numbers (window, minimap button and chat)" },
    { v = "1.4.1", "More sound packs to pick from under Sound: Coin, Fanfare, Alert and Boom, made of the game's own sounds. Each plays one at random every crit, like the Dalorrian Pack" },
    { v = "1.4.0", "Crit Sounds is now Crit Numbers: the big numbers are the main event, and the sounds are optional. Your settings and /crits stay the same" },
    { v = "1.3.11", "Crit Color has more to pick from: Purple, Orange, Gold, Cyan, Red, Pink, White and Lime. Click it to step through them and see each one" },
    { v = "1.3.10", "Pick your crit color under Crit Color: Purple, Orange or Gold. Purple to start (pink was too close to the game's experience numbers)" },
    { v = "1.3.9", "Crit numbers are hot pink, so a crit can't be mistaken for anything else" },
    { v = "1.3.8", "Crit numbers are back to the game's gold" },
    { v = "1.3.7", "Crit numbers are orange, so they stand apart from white weapon hits and yellow spell hits" },
    { v = "1.3.6", "Crit numbers are bigger (Big, Huge or Massive under Crit Number Size), and Hit Number Size sets normal hits to Small, Medium or Large" },
    { v = "1.3.5", "Normal hit numbers are a bit bigger" },
    { v = "1.3.4", "Fixed numbers still showing twice: the game's damage numbers (including DoT ticks and pet hits) are all switched off now, and a hit that comes in twice is only drawn once" },
    { v = "1.3.3", "No more shaking: the Shake setting is gone and crit numbers just pop in big and float away" },
    { v = "1.3.2", "Removed Screen Shake. The big crit number still shakes" },
    { v = "1.3.1", "Numbers and crit sounds on every mob with a nameplate, not just your target, so AoE shows too. Keep enemy nameplates on" },
    { v = "1.3.0", "No more doubled numbers: Crit Sounds now draws every hit on your target, small like the game's, with crits big and shaking. The game's own damage numbers are switched off while it does (Damage Numbers in Settings & Help puts them back)" },
    { v = "1.2.4", "In a group, your Auto Shot and auto attack crits are heard again (they were being skipped)" },
    { v = "1.2.3", "Screen Shake works in combat now: it's a quick camera wiggle. WoW doesn't let addons move the game world during a fight" },
    { v = "1.2.2", "A second way to catch your crits on WoW: Forever, from your target, for when the combat log lines can't be read" },
    { v = "1.2.1", "Crits work again on WoW: Forever. The game stopped letting addons read combat events, so crits are now read from the combat log lines in your chat. Keep the Combat Log tab (it's there by default)" },
    { v = "1.2.0", "Screen Shake: the world jolts for a moment when you crit (off by default, pick Small or Big)" },
    { v = "1.1.1", "/crits debug shows how many of your hits were crits this session" },
    { v = "1.1.0", "The Dalorrian Pack: 12 crit lines from Dalorrian, one at random every crit" },
    { v = "1.0.0", "First release: a sound and a big shaking number every time you crit, with sound packs, a Volume slider and crit streaks" },
  },
  report = function()
    local p = Pack(DB.pack)
    return { "Sound " .. (DB.sound and (p and p.key or "none") or "off") .. ", volume " .. tostring(DB.volume) ..
      ", numbers " .. tostring(DB.numbers) .. ", packs " .. #PACKS .. (DB.off and ", turned off" or "") }
  end,
}
for _, st in ipairs(ns.HelpConfig.settings) do if st.label == "Sound" then soundSetting = st end end
for _, p in ipairs(PACKS) do soundSetting.choices[#soundSetting.choices + 1] = { p.label, p.key } end

MinimapButton = function()
  if not Minimap or _G.CritSoundsMinimapButton then return end
  local b = CreateFrame("Button", "CritSoundsMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetTexture("Interface\\Icons\\Ability_CriticalStrike")
  b.icon:SetSize(20, 20); b.icon:SetPoint("CENTER", 0, 1); b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53); border:SetPoint("TOPLEFT")
  local function Spot()
    local a = math.rad(DB.minimapAngle or 205)
    local r = (Minimap:GetWidth() or 140) / 2 + 5
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
  end
  b:SetScript("OnClick", function(_, button)
    if button == "RightButton" then SlashCmdList.CRITSOUNDS("off")
    elseif ns.OpenHelp then ns.OpenHelp() end
  end)
  b:SetScript("OnEnter", function(self)
    Tip:SetOwner(self, "ANCHOR_LEFT")
    Tip:AddLine("Dalorrian's Crit Numbers")
    Tip:AddLine("Left-click: Settings & Help", 1, 1, 1)
    Tip:AddLine(DB.off and "Right-click: turn it on" or "Right-click: turn it off", 1, 1, 1)
    Tip:AddLine("Drag to move", 0.6, 0.6, 0.6)
    Tip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local sc = Minimap:GetEffectiveScale()
      DB.minimapAngle = math.deg((math.atan2 or math.atan)(cy / sc - my, cx / sc - mx))
      Spot()
    end)
  end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  Spot()
end
function CritSounds_OnCompartmentClick() if ns.OpenHelp then ns.OpenHelp() end end

SLASH_CRITSOUNDS1 = "/crits"
SLASH_CRITSOUNDS2 = "/critsounds"
SlashCmdList.CRITSOUNDS = function(msg)
  local cmd = (msg or ""):lower():match("^(%S*)")
  if cmd == "debug" then
    local p = Pack(DB.pack)
    local sample = seen.sample   -- before this readout's own lines replace it
    print("|cffffd100Dalorrian's Crit Numbers debug|r")
    print("  this session: " .. seen.hits .. " hits from you, " .. seen.crits .. " of them crits")
    print("  last crit: " .. tostring(seen.last))
    print("  chat lines read " .. (seen.lines or 0) .. ", unreadable " .. (seen.secret or 0) .. ", combat log tab " ..
      ((ChatFrame2 and ChatFrame2.IsShown and "found") or "missing") .. ", crits from chat " .. (seen.chat or 0))
    print("  target feed: events " .. (seen.uc or 0) .. ", from nameplates " .. (seen.plates or 0) .. ", crits " .. (seen.ucCrits or 0) .. ", hidden " .. (seen.ucHidden or 0) .. ", yours on shared mobs " .. (seen.claimed or 0) .. ", not yours " .. (seen.notMine or 0) .. ", area channel ticks " .. (seen.areaClaims or 0))
    print("  last channel: " .. (seen.chan or "none yet"))
    print("  last combat line: " .. tostring(sample))
    print("  pet numbers from the damage meter: " .. petMeter.shown .. ", pet crits " .. petMeter.crits)
    local names = {}
    pcall(function()
      local E = Enum
      local ok, mine = pcall(C_DamageMeter.GetCombatSessionSourceFromType, E.DamageMeterSessionType.Current, E.DamageMeterType.DamageDone, UnitGUID("player"))
      for _, sp in ipairs(ok and mine and mine.combatSpells or {}) do
        local nm = MeterName(sp.spellID) or tostring(sp.spellID)
        local okP, p = pcall(PetPart, sp)
        names[#names + 1] = nm .. ((okP and p) and "(pet)" or "")
        if #names >= 12 then break end
      end
    end)
    local bk = {}
    for n in pairs(PetBook()) do bk[#bk + 1] = n end
    print("  your meter line: " .. (#names > 0 and table.concat(names, ", ") or "nothing"))
    print("  pet spellbook: " .. (#bk > 0 and table.concat(bk, ", ") or "nothing"))
    print("  pet meter: " .. tostring(petMeter.why or "not checked yet") .. "  (hidden ID " .. (petMeter.hiddenID or 0) .. ", hidden line " .. (petMeter.hidden or 0) .. ", hidden numbers " .. (petMeter.hiddenNum or 0) .. ")")
    print("  your swings seen " .. (seen.swings or 0) .. " (kind hidden " .. (seen.swingHidden or 0) .. "), auto attack hits taken " .. (seen.autoClaims or 0) .. ", skipped (not in melee) " .. (seen.notMelee or 0))
    print("  wand: shots seen " .. (seen.wandShots or 0) .. ", wand hits taken " .. (seen.wandClaims or 0))
    print("  on " .. tostring(not DB.off) .. ", sound " .. tostring(DB.sound) .. " (" .. (p and p.key or "no pack") .. "), numbers " ..
      tostring(DB.numbers) .. ", packs " .. #PACKS .. ", you " .. tostring(me))
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    local okC, cv = pcall(get, "floatingCombatTextCombatDamage")
    local okV, cv2 = pcall(get, "floatingCombatTextCombatDamage_v2")
    print("  replacing " .. tostring(Replacing()) .. ", grouped " .. tostring(Grouped()) .. ", game numbers " ..
      tostring(okC and cv) .. "/" .. tostring(okV and cv2) .. ", stuck " .. tostring(ns.stuck))
    return
  elseif cmd == "test" then
    Test(); Say("three sample crits" .. ".")
  elseif cmd == "off" then
    DB.off = not DB.off or nil; pcall(GameNumbers); Say(DB.off and "turned off" or "turned on")
  elseif cmd == "" then
    Say("a sound and a big shaking number every time you crit" .. ".")
    P("  /crits help   (" .. "all settings, and how to report a bug" .. ")")
    P("  /crits test   (" .. "three sample crits" .. ")")
  elseif ns.OpenHelp then
    ns.OpenHelp()
  end
end

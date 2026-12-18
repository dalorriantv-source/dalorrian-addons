-- Dalorrian's Beast Training Fix: the Available filter in Beast Training still listed skills your pet already
-- knows. This hides what's already learned (and anything else the filter says to hide), so Available shows only
-- what your pet can actually learn.
--
-- How: the window asks the game for its list one row at a time (row 1, row 2, ...). This addon answers those
-- questions with the learned rows taken out, and turns a row number back into the game's own number whenever
-- the window selects or trains a skill. Works for the Beast Training window and for trainer windows.

local ADDON, ns = ...
local DB
local P = ns.print or print
local Tr = ns.Tr or function(s) return s end
local function Say(msg) P("|cffffd100Beast Training Fix:|r " .. msg) end

local function On() return not DB or DB.on ~= false end

---------------------------------------------------------------------------
-- a filtered view over one list API: map[i] = the game's row for our row i
---------------------------------------------------------------------------
local function View(def)
  local real = {}
  for _, name in ipairs(def.all) do real[name] = _G[name] end
  for _, name in ipairs(def.byIndex) do real[name] = _G[name] end
  if not (real[def.count] and real[def.info]) then return end
  local map, back, stamp = nil, nil, -1
  local function Active() return On() and (not def.when or def.when()) end
  local function Build()
    local now = GetTime and GetTime() or 0
    if map and now == stamp then return end
    stamp = now
    map, back = {}, {}
    local n = real[def.count]() or 0
    if def.prepare then def.prepare(real, n) end
    for i = 1, n do
      if not def.hide(real[def.info], i) then map[#map + 1] = i; back[i] = #map end
    end
  end
  local function Real(i)
    if not Active() or type(i) ~= "number" then return i end
    Build()
    return map[i] or i
  end
  _G[def.count] = function(...)
    if not Active() then return real[def.count](...) end
    map = nil; Build()
    return #map
  end
  for _, name in ipairs(def.byIndex) do
    if real[name] then _G[name] = function(i, ...) return real[name](Real(i), ...) end end
  end
  for _, sel in ipairs(def.selections or { def.selection }) do
    real[sel] = real[sel] or _G[sel]
    if real[sel] then
      _G[sel] = function(...)
        local r = real[sel](...)
        if not Active() or type(r) ~= "number" then return r end
        Build()
        return back[r] or 0
      end
    end
  end
  -- (1.0.1) row numbers that go through tables and tooltips too
  for _, t in ipairs(def.methods or {}) do
    local obj, key = t[1], t[2]
    local f = obj and obj[key]
    if type(f) == "function" then
      if t[3] then obj[key] = function(self, i, ...) return f(self, Real(i), ...) end
      else obj[key] = function(i, ...) return f(Real(i), ...) end end
    end
  end
  return true
end

local function Learned(kind) return kind == "used" end

-- the Beast Training window (a craft window)
local craftOK = View({
  count = "GetNumCrafts", info = "GetCraftInfo", selection = "GetCraftSelectionIndex",
  all = { "GetNumCrafts", "GetCraftInfo", "GetCraftSelectionIndex" },
  byIndex = { "GetCraftInfo", "GetCraftIcon", "GetCraftDescription", "GetCraftNumReagents", "GetCraftReagentInfo",
    "GetCraftReagentItemLink", "GetCraftItemLink", "GetCraftSpellFocus", "SelectCraft", "DoCraft",
    "ExpandCraftSkillLine", "CollapseCraftSkillLine", "GetCraftNumMade", "GetCraftRecipeLink" },
  when = function() return CraftIsPetTraining and CraftIsPetTraining() end,
  hide = function(info, i)
    local _, _, kind = info(i)
    return Learned(kind)
  end,
})

-- (1.0.1) WoW: Forever's Beast Training is the trainer window (C_Trainer says it's a Pet trainer). Its rows
-- report skills your pet already knows as available, so we ask the pet's spellbook instead, and a rank is
-- also learned when the pet knows a higher rank of it.
local function IsPetTrainer()
  if not (C_Trainer and C_Trainer.GetTrainerType and Enum and Enum.TrainerType) then return false end
  local ok, t = pcall(C_Trainer.GetTrainerType)
  return ok and t == Enum.TrainerType.Pet
end
local SpellBank = Enum and Enum.SpellBookSpellBank
local function PetKnows(id)
  if not id then return false end
  if C_SpellBook and C_SpellBook.IsSpellInSpellBook and SpellBank and SpellBank.Pet then
    local ok, v = pcall(C_SpellBook.IsSpellInSpellBook, id, SpellBank.Pet, false)
    if ok and v then return true end
  end
  if IsSpellKnown then
    local ok, v = pcall(IsSpellKnown, id, true)
    if ok and v then return true end
  end
  return false
end
local realTipInfo = C_TooltipInfo and C_TooltipInfo.GetTrainerService
local function RowSpell(i)
  if not realTipInfo then return end
  local ok, d = pcall(realTipInfo, i)
  return ok and d and d.id or nil
end
local function RankNum(r) return type(r) == "string" and tonumber(r:match("(%d+)")) or nil end
local learned = {}
local trainerOK = View({
  count = "GetNumTrainerServices", info = "GetTrainerServiceInfo",
  selections = { "GetTrainerSelectionIndex", "GetTrainerServiceStepIndex" },
  all = { "GetNumTrainerServices", "GetTrainerServiceInfo" },
  byIndex = { "GetTrainerServiceInfo", "GetTrainerServiceIcon", "GetTrainerServiceCost", "GetTrainerServiceDescription",
    "GetTrainerServiceSkillReq", "GetTrainerServiceLevelReq", "GetTrainerServiceNumAbilityReq", "GetTrainerServiceAbilityReq",
    "GetTrainerServiceItemLink", "GetTrainerServiceSkillLine", "SelectTrainerService", "BuyTrainerService",
    "ExpandTrainerSkillLine", "CollapseTrainerSkillLine", "IsTrainerServiceLearnSpell" },
  methods = { { C_TooltipInfo, "GetTrainerService" }, { GameTooltip, "SetTrainerService", true } },
  when = IsPetTrainer,
  prepare = function(real, n)
    learned = {}
    local top = {}
    local rows = {}
    for i = 1, n do
      local name, kind, _, _, rank = real.GetTrainerServiceInfo(i)
      local known = kind == "used" or PetKnows(RowSpell(i))
      local r = RankNum(rank)
      rows[i] = { name = name, r = r }
      if known then
        learned[i] = true
        if name and r and (not top[name] or r > top[name]) then top[name] = r end
      end
    end
    -- a lower rank of something the pet knows at a higher rank is learned too
    for i, row in ipairs(rows) do
      if not learned[i] and row.name and row.r and top[row.name] and row.r < top[row.name] then learned[i] = true end
    end
  end,
  hide = function(_, i) return learned[i] == true end,
})

-- redraw an open window after a change
local function Redraw()
  if CraftFrame and CraftFrame:IsShown() and CraftFrame_Update then pcall(CraftFrame_Update) end
  if ClassTrainerFrame and ClassTrainerFrame:IsShown() and ClassTrainerFrame_Update then pcall(ClassTrainerFrame_Update) end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(_, e, a1)
  if a1 == ADDON then
    BeastTrainingFixDB = BeastTrainingFixDB or {}
    DB = BeastTrainingFixDB
    if DB.on == nil then DB.on = true end
  end
end)

ns.HelpConfig = {
  title = "Beast Training Fix",
  tag = "Beast Training Fix",
  settings = {
    { header = "Filter" },
    { label = "Hide Learned", choices = { { "On", "on" }, { "Off", "off" } },
      tip = "Beast Training's Available filter still listed skills your pet already knows. On hides them, so you only see what your pet can learn.",
      get = function() return On() and "on" or "off" end,
      set = function(v) DB.on = (v == "on"); Redraw() end },
    { header = "General" },
  },
  report = function()
    return { "Craft view " .. tostring(craftOK) .. ", trainer view " .. tostring(trainerOK) .. ", on " .. tostring(On()) .. ", pet trainer " .. tostring(IsPetTrainer()) }
  end,
  notes = {
    { v = "1.0.1", "Works with WoW: Forever's Beast Training window: skills your pet already knows, and lower ranks of them, are hidden" },
    { v = "1.0.0", "First release: the Available filter in Beast Training now hides skills your pet already knows. Type /btfix" },
  },
}

SLASH_BEASTTRAININGFIX1 = "/btfix"
SlashCmdList.BEASTTRAININGFIX = function(msg)
  msg = (msg or ""):lower()
  if msg == "debug" then
    local n = GetNumTrainerServices and GetNumTrainerServices() or 0
    P("pet trainer " .. tostring(IsPetTrainer()) .. ", rows shown " .. n)
    return
  elseif msg == "on" or msg == "off" then
    DB.on = (msg == "on"); Redraw()
    Say(DB.on and Tr("learned skills are hidden") or Tr("learned skills are shown"))
  elseif ns.OpenHelp then
    ns.OpenHelp()
  end
end
function BeastTrainingFix_OnCompartmentClick() if ns.OpenHelp then ns.OpenHelp() end end

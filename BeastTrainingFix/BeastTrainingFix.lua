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
  if def.selection and real[def.selection] then
    _G[def.selection] = function(...)
      local r = real[def.selection](...)
      if not Active() or type(r) ~= "number" then return r end
      Build()
      return back[r] or 0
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

-- trainer windows (Available / Unavailable / Already Known filter)
local function FilterOn(t)
  if not GetTrainerServiceTypeFilter then return true end
  local ok, v = pcall(GetTrainerServiceTypeFilter, t)
  return not ok or v == nil or v == true or v == 1
end
local trainerOK = View({
  count = "GetNumTrainerServices", info = "GetTrainerServiceInfo", selection = "GetTrainerSelectionIndex",
  all = { "GetNumTrainerServices", "GetTrainerServiceInfo", "GetTrainerSelectionIndex" },
  byIndex = { "GetTrainerServiceInfo", "GetTrainerServiceIcon", "GetTrainerServiceCost", "GetTrainerServiceDescription",
    "GetTrainerServiceSkillReq", "GetTrainerServiceLevelReq", "GetTrainerServiceNumAbilityReq", "GetTrainerServiceAbilityReq",
    "GetTrainerServiceItemLink", "GetTrainerServiceSkillLine", "SelectTrainerService", "BuyTrainerService",
    "ExpandTrainerSkillLine", "CollapseTrainerSkillLine", "IsTrainerServiceLearnSpell", "GetTrainerServiceStepIndex" },
  hide = function(info, i)
    local _, _, kind = info(i)
    if kind == "used" then return not FilterOn("used") end
    if kind == "available" then return not FilterOn("available") end
    if kind == "unavailable" then return not FilterOn("unavailable") end
    return false
  end,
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
    return { "Craft view " .. tostring(craftOK) .. ", trainer view " .. tostring(trainerOK) .. ", on " .. tostring(On()) }
  end,
  notes = {
    { v = "1.0.0", "First release: the Available filter in Beast Training now hides skills your pet already knows. Type /btfix" },
  },
}

SLASH_BEASTTRAININGFIX1 = "/btfix"
SlashCmdList.BEASTTRAININGFIX = function(msg)
  msg = (msg or ""):lower()
  if msg == "on" or msg == "off" then
    DB.on = (msg == "on"); Redraw()
    Say(DB.on and Tr("learned skills are hidden") or Tr("learned skills are shown"))
  elseif ns.OpenHelp then
    ns.OpenHelp()
  end
end
function BeastTrainingFix_OnCompartmentClick() if ns.OpenHelp then ns.OpenHelp() end end

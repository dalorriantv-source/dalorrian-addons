-- Dalorrian's Lore Mount: one macro (and a key binding) that calls a different mount each time, picked from the
-- mounts you have and fitting where you are: a frostsaber in Winterspring, a ram in Dun Morogh, a kodo in Mulgore,
-- a skeletal horse in the Plaguelands. Filter by speed (normal or fast), favorites, or turn the lore off for pure random.
--
-- How it works: the next mount is picked ahead of time (out of combat) and written into the "LoreMount" macro and the
-- key binding's button. Click it to ride; once you're up, the next one is picked. Changing zones picks again.

local ADDON, ns = ...
local issecretvalue = issecretvalue or function() return false end
local DB
local DEFAULTS = { lore = true, slow = true, fast = true, fav = false, why = true, minimap = true }
local P = ns.print or print
local Tr = ns.Tr or function(s) return s end
local function Say(msg) P("|cffffd100Lore Mount:|r " .. msg) end
local MACRO = "LoreMount"

---------------------------------------------------------------------------
-- (1.1.0) the lore: each kind of mount, where it belongs and a few lines about it from the game's own history.
-- The line shows in chat when you mount up (Lore Line in settings). Zones are map IDs; zoneNames match a zone's
-- English name for WoW: Forever's new zones.
---------------------------------------------------------------------------
local KALIMDOR, EASTERN = 1414, 1415
local FAMILY = {
  horse  = { cont = EASTERN,  race = "Human",    zones = { 1429, 1436, 1433, 1431, 1453, 1424, 1417, 1461 },
    lore = { "Stormwind bred these horses for the long roads of Elwynn, and the long roads have outlived better kings.",
             "The Westfall farmers fed horses like this one before the Defias burned the fields. A horse remembers who fed it. So do men.",
             "Elwynn grass, Stormwind iron, and a saddle worn smooth by riders who never came home. Ride it well." } },
  ram    = { cont = EASTERN,  race = "Dwarf",    zones = { 1426, 1455, 1432, 1437, 1416, 1459, 1418, 1427 },
    lore = { "The rams of Dun Morogh climb where no horse dares, and the dwarves of Ironforge never trusted a beast that fears the cold.",
             "Bred in the shadow of the Great Forge, it smells of snow and smoke. It will carry you through both.",
             "A ram does not ask where the road goes. It asks only how steep." } },
  mech   = { cont = EASTERN,  race = "Gnome",    zones = { 1426, 1455, 1418, 1427, 1446 },
    lore = { "Gnomeregan fell to its own poisoned air, but its tinkers saved what they could carry. They carried this.",
             "No hay, no fear, and no mercy for a poorly greased gear. The gnomes call it progress." } },
  saber  = { cont = KALIMDOR, race = "NightElf", zones = { 1438, 1457, 1439, 1440, 1452, 1450, 1448, 1442 },
    lore = { "The Sentinels ride these cats through moonlit woods where the trees are older than any kingdom of men.",
             "Frostsabers hunt the snows of Winterspring, where the snow keeps every secret. This one keeps yours.",
             "Elune watches the night. The saber watches everything else." } },
  wolf   = { cont = KALIMDOR, race = "Orc",      zones = { 1411, 1454, 1413, 1440, 1416, 1459, 1460, 1442 },
    lore = { "The orcs rode wolves out of a dying world and into this one. They have not forgotten the debt, and neither have the wolves.",
             "In Durotar a wolf is not a mount. It is a brother who runs on four legs and bites first.",
             "The Frostwolves say a warrior is only as loyal as his wolf. Few warriors measure up." } },
  raptor = { cont = KALIMDOR, race = "Troll",    zones = { 1411, 1454, 1413, 1434, 1449, 1445, 1437, 1425 },
    lore = { "The Darkspear raised raptors on the Echo Isles, where a clever beast eats and a slow one is eaten.",
             "Trolls say every raptor remembers the taste of its first rider. It is better not to ask how they know.",
             "Out of the green dark of Stranglethorn it came, all teeth and hunger, and it chose to carry you instead of eating you. For now." } },
  kodo   = { cont = KALIMDOR, race = "Tauren",   zones = { 1412, 1456, 1413, 1443, 1441, 1444, 1445 },
    lore = { "The kodo walked the plains of Mulgore before the tauren had a name for the sky. Slow, patient, and very hard to kill.",
             "When a kodo grows old it walks alone to the Kodo Graveyard in Desolace. None know how it finds the way. It always does.",
             "The Earth Mother made the kodo heavy so the wind could not take it. The tauren say the same of a good heart." } },
  undead = { cont = EASTERN,  race = "Scourge",  zones = { 1420, 1458, 1421, 1422, 1423, 1430, 1419 },
    lore = { "It died once, in the plague years of Lordaeron. The Forsaken raised it as they raised themselves, and gave it no choice in the matter.",
             "It does not tire, it does not eat, and it does not love you. In Tirisfal, that passes for loyalty.",
             "Bone, old leather and the cold green light of the Undercity. The living give it a wide road." } },
  fel    = { zones = { 1419, 1428, 1448, 1423, 1430, 1427 },
    lore = { "Bound from the Twisting Nether by a warlock's will. Loosen that will for a heartbeat and it will remember what it is.",
             "It leaves scorched hoofprints that the grass will not grow back over. Some roads are better left unremembered." } },
  qiraji = { cont = KALIMDOR, zones = { 1451, 1446 },
    lore = { "Bred by the Qiraji to carry the armies of Ahn'Qiraj. The Scarab Gong rang once, and Silithus has not slept since.",
             "The sands of Silithus gave it up only after a war. They still hum when it passes." } },
  tiger  = { zones = { 1434, 1435, 1444, 1449 },
    lore = { "The Gurubashi kept their great cats in the jungles of Stranglethorn, and the jungle kept the Gurubashi. Neither was ever truly tame." } },
  turtle = { zones = { 1446, 1447, 1434, 1445 },
    lore = { "Slower than gossip and older than most grudges. The sea gave it up, and one day the sea will want it back." } },
  gale   = { zoneNames = { "Zephras Isle" },
    lore = { "Galestriders are sold at the Fairweather Stables on Zephras Isle. Genn Fairweather swears they choose their riders. He sells them anyway.",
             "Long-legged and storm-colored, it walks as if the ground were an afterthought." } },
  devil  = { cont = KALIMDOR, zones = { 1449 },
    lore = { "In Un'Goro the devilsaur is king, and kings do not ask leave. Whoever first saddled this one was braver than you.",
             "The ground shakes before it arrives. Wise beasts are gone before it does." } },
  warden = { cont = KALIMDOR, race = "NightElf", zones = { 1440, 1448, 1452, 1438, 1457, 1439 },
    lore = { "The Wardens hunt the night elves' worst betrayers to the ends of the world. Their sabers do not stop for walls." } },
  druid  = { cont = KALIMDOR, zones = { 1450, 1448, 1452, 1440 },
    lore = { "The druids of Moonglade say such beasts carry the Emerald Dream on their antlers. Ride gently, and it may share a little." } },
  spirit = { zones = { 1452, 1416, 1459 },
    lore = { "Made of spirit and cold starlight, it leaves no prints in the snow. The dead ride such things. So, it seems, do you.",
             "Some say the spirit beasts remember the world before the Sundering. They are not telling." } },
  rooster = { zones = { 1429, 1436, 1413 },
    lore = { "Every farm from Goldshire to the Crossroads has a rooster who believes himself a warlord. This one was right." } },
  ravasaur = { cont = KALIMDOR, zones = { 1449, 1413, 1411 },
    lore = { "Venomhide ravasaurs hunt the green deeps of Un'Goro, and their bite sours the blood. The trolls who tamed them lost fingers. Some lost more." } },
  paladin = { zones = {},
    lore = { "Earned on the road of the Light, not bought in any market. The Silver Hand gave such horses only to those who bled for them." } },
}
for _, f in pairs(FAMILY) do
  f.set = {}; for _, z in ipairs(f.zones or {}) do f.set[z] = true end
  f.names = {}; for _, n in ipairs(f.zoneNames or {}) do f.names[n:lower()] = true end
end
-- a few mounts with a story of their own (spell ID or a word in the name): their own line and their own places
local SPECIAL = {
  { spell = 17481, words = { "deathcharger", "rivendare" }, zones = { 1423, 1422 },
    lore = "Baron Rivendare rode this beast through the burning streets of Stratholme. He is dead now. It is not." },
  { spell = 23509, words = { "frostwolf" }, zones = { 1459, 1416 },
    lore = "Bred in the snows of Alterac Valley, where the Frostwolf clan has held its ground against the Stormpike longer than either will admit." },
  { spell = 23510, words = { "stormpike" }, zones = { 1459, 1416 },
    lore = "The Stormpike dwarves ride these rams up the frozen passes of Alterac Valley. Fewer come down than went up." },
  { spell = 17229, words = { "winterspring frostsaber" }, zones = { 1452 },
    lore = "Earned from the Wintersaber Trainers of Frostsaber Rock after long, cold service. They do not give them freely, and they do not give them twice." },
  { spell = 24242, words = { "razzashi" }, zones = { 1434 },
    lore = "Taken from Zul'Gurub, where Hakkar's priests bred raptors for the Blood God. The Blood God wanted it back. He did not get it." },
  { spell = 24252, words = { "zulian" }, zones = { 1434 },
    lore = "Taken from Zul'Gurub, where Hakkar's priests kept the great tigers. The Blood God wanted it back. He did not get it." },
  { spells = { 22717, 22718, 22719, 22720, 22721, 22722, 22723, 22724 }, words = { "black war" }, zones = { 1460, 1461, 1459, 1416, 1417, 1440 },
    lore = "Bought with blood on the fields of Warsong, Arathi and Alterac. Every scar on its hide is a story someone did not live to tell." },
  { words = { "pack kodo", "caravan kodo" }, zones = { 1413, 1433 },
    lore = "The traders of the Barrens load the pack kodo until it groans, and still it outwalks them. Merchant's favor, earned one crate at a time." },
  { words = { "wolf pack" }, zones = { 1459, 1416, 1452 },
    lore = "The pack runs together or not at all. Call your friends close; the spirits are listening." },
}
local SPEC_BY_SPELL = {}
for _, s in ipairs(SPECIAL) do
  s.set = {}; for _, z in ipairs(s.zones) do s.set[z] = true end
  if s.spell then SPEC_BY_SPELL[s.spell] = s end
  for _, id in ipairs(s.spells or {}) do SPEC_BY_SPELL[id] = s end
end
local function SpecialOf(spell, name)
  if SPEC_BY_SPELL[spell] then return SPEC_BY_SPELL[spell] end
  local n = type(name) == "string" and name:lower() or ""
  for _, s in ipairs(SPECIAL) do
    for _, w in ipairs(s.words or {}) do if n:find(w, 1, true) then return s end end
  end
end

-- mount spells -> family (Classic mounts); anything else is sorted by its name, or rides anywhere
local SPELL = {}
local function Fam(f, ...) for _, id in ipairs({ ... }) do SPELL[id] = f end end
Fam("horse", 458, 470, 472, 6648, 16082, 16083, 23227, 23228, 23229, 22717)
Fam("paladin", 13819, 23214)
Fam("ram", 6777, 6898, 6899, 23238, 23239, 23240, 22720, 17460, 17461, 23510)
Fam("mech", 10873, 10969, 15779, 15780, 17453, 17454, 23222, 23223, 23225, 22719, 17459)
Fam("saber", 8394, 10789, 10793, 23219, 23221, 23338, 22723, 16055, 16056, 17229, 10790)
Fam("wolf", 459, 578, 579, 580, 581, 6653, 6654, 16080, 16081, 22724, 23250, 23251, 23252, 23509)
Fam("raptor", 8395, 10795, 10796, 10799, 16084, 17450, 22721, 23241, 23242, 23243, 24242)
Fam("kodo", 18989, 18990, 18991, 18992, 22718, 23247, 23248, 23249)
Fam("undead", 8980, 17462, 17463, 17464, 17465, 22722, 23246, 17481)
Fam("fel", 5784, 23161)
Fam("qiraji", 25863, 25953, 26054, 26055, 26056, 26655)
Fam("tiger", 24252)
Fam("turtle", 30174)
-- by name, for WoW: Forever's own mounts and anything else (checked in this order)
local WORDS = {
  { "galestrider", "gale" }, { "devilsaur", "devil" }, { "ravasaur", "ravasaur" }, { "warden", "warden" },
  { "moose", "druid" }, { "stag", "druid" }, { "spectral", "spirit" }, { "rooster", "rooster" },
  { "forsaken", "undead" }, { "skeletal", "undead" }, { "deathcharger", "undead" }, { "dreadsteed", "fel" }, { "felsteed", "fel" },
  { "qiraji", "qiraji" }, { "kodo", "kodo" }, { "mechanostrider", "mech" }, { "battlestrider", "mech" },
  { "saber", "saber" }, { "prideclaw", "saber" }, { "wolf", "wolf" }, { "howler", "wolf" }, { "raptor", "raptor" }, { "ram", "ram" },
  { "tiger", "tiger" }, { "panther", "tiger" }, { "turtle", "turtle" },
  { "horse", "horse" }, { "stallion", "horse" }, { "steed", "horse" }, { "mare", "horse" }, { "palomino", "horse" },
  { "pinto", "horse" }, { "charger", "horse" },
}
local function FamilyOf(spell, name)
  if SPELL[spell] then return SPELL[spell] end
  local n = type(name) == "string" and name:lower() or ""
  for _, w in ipairs(WORDS) do
    if n:find("%f[%a]" .. w[1]) then return w[2] end
  end
end

---------------------------------------------------------------------------
-- Speed: from the spell's own text (60% or 100%), else its name
---------------------------------------------------------------------------
local GetDesc = (C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription
local function Speed(spell, name)
  DB.speed = DB.speed or {}
  if DB.speed[spell] then return DB.speed[spell] end
  local ok, d = false, ""
  if GetDesc and spell then ok, d = pcall(GetDesc, spell) end
  if type(d) ~= "string" or issecretvalue(d) then d = "" end
  local best
  for n in d:gmatch("(%d+)%%") do
    n = tonumber(n)
    if n == 60 or n == 100 then best = math.max(best or 0, n) end
  end
  if not best and d ~= "" then
    local low = d:lower()
    if low:find("very fast") then best = 100 elseif low:find("fast") then best = 60 end
  end
  if best then DB.speed[spell] = best; return best end
  local n = type(name) == "string" and name:lower() or ""
  if n:find("swift") or n:find("war ") or n:find("battle") or n:find("deathcharger") or n:find("dreadsteed") or n:find("qiraji") or n:find("howler") or spell == 23214 or spell == 17229 then
    return 100
  end
  return 60
end

---------------------------------------------------------------------------
-- What you have: the mount journal if the game has one, then mount items in your bags, then class mounts
---------------------------------------------------------------------------
local SpellName = (C_Spell and C_Spell.GetSpellName) or function(id) return (GetSpellInfo(id)) end
local SpellIcon = (C_Spell and C_Spell.GetSpellTexture) or GetSpellTexture
local function Collect()
  local list, seen = {}, {}
  local J = C_MountJournal
  if J and J.GetMountIDs and J.GetMountInfoByID then
    local ok, ids = pcall(J.GetMountIDs)
    for _, id in ipairs(ok and ids or {}) do
      local ok2, name, spell, icon, _, usable, _, fav, _, _, hide, collected = pcall(J.GetMountInfoByID, id)
      if ok2 and collected and not hide and type(spell) == "number" and not seen[spell] then
        seen[spell] = true
        list[#list + 1] = { spell = spell, name = name, icon = icon, usable = usable, fav = fav, cast = SpellName(spell) or name }
      end
    end
  end
  -- mount items (horns, whistles, reins) in your bags
  local C = C_Container
  local NumSlots = (C and C.GetContainerNumSlots) or GetContainerNumSlots
  local ItemID = (C and C.GetContainerItemID) or GetContainerItemID
  local GetItemSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell
  if NumSlots and ItemID and GetItemSpell then
    for bag = 0, 4 do
      for slot = 1, (NumSlots(bag) or 0) do
        local item = ItemID(bag, slot)
        if item then
          local sname, spell = GetItemSpell(item)
          if spell and not seen[spell] and (SPELL[spell] or ns.MOUNT_SPELLS[spell]) then
            seen[spell] = true
            local iname = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(item)) or (GetItemInfo(item)) or sname
            local usable = IsUsableItem and IsUsableItem(item)
            if C_Item and C_Item.IsUsableItem then usable = C_Item.IsUsableItem(item) end
            list[#list + 1] = { spell = spell, name = sname or iname, icon = GetItemIcon and GetItemIcon(item), usable = usable ~= false, item = item }
          end
        end
      end
    end
  end
  -- class mounts you know (Warhorse, Charger, Felsteed, Dreadsteed)
  for _, spell in ipairs({ 13819, 23214, 5784, 23161 }) do
    if not seen[spell] and IsSpellKnown and IsSpellKnown(spell) then
      seen[spell] = true
      list[#list + 1] = { spell = spell, name = SpellName(spell), icon = SpellIcon and SpellIcon(spell), usable = true, cast = SpellName(spell) }
    end
  end
  return list
end

---------------------------------------------------------------------------
-- Where you are
---------------------------------------------------------------------------
local function Here()
  local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local chain = {}
  local guard = 0
  while map and map > 0 and guard < 8 do
    chain[#chain + 1] = map
    local info = C_Map.GetMapInfo(map)
    if info and type(info.name) == "string" then chain.names = chain.names or {}; chain.names[info.name:lower()] = true end
    map = info and info.parentMapID
    guard = guard + 1
  end
  return chain
end
local function Score(m, chain, race)
  local sp = m.special
  if sp then for _, id in ipairs(chain) do if sp.set[id] then return 4, FAMILY[m.fam or ""] end end end
  local f = FAMILY[m.fam or ""]
  if not f then return 0, nil end
  for _, id in ipairs(chain) do
    if f.set[id] then return 3, f end
  end
  for n in pairs(chain.names or {}) do if f.names[n] then return 3, f end end
  local s = 0
  for _, id in ipairs(chain) do if f.cont and f.cont == id then s = 1 end end
  if f.race and f.race == race then s = s + 0.5 end
  return s, f
end

---------------------------------------------------------------------------
-- Pick the next mount
---------------------------------------------------------------------------
local nextMount, why
local function Pick()
  local all = Collect()
  local pool = {}
  for _, m in ipairs(all) do
    if m.usable ~= false then
      m.fam = FamilyOf(m.spell, m.name)
      m.special = SpecialOf(m.spell, m.name)
      m.speed = Speed(m.spell, m.name)
      local okSpeed = (m.speed >= 100 and DB.fast) or (m.speed < 100 and DB.slow)
      local okFav = not DB.fav or m.fav or m.item   -- bag mounts can't be favorites
      if okSpeed and okFav then pool[#pool + 1] = m end
    end
  end
  if #pool == 0 then
    -- the filters left nothing: ride anything you can
    for _, m in ipairs(all) do if m.usable ~= false then pool[#pool + 1] = m end end
  end
  if #pool == 0 then nextMount, why = nil, nil; return end
  local choices = pool
  if DB.lore then
    local chain = Here()
    local _, race = UnitRace("player")
    local best = -1
    for _, m in ipairs(pool) do m.score, m.f = Score(m, chain, race); if m.score > best then best = m.score end end
    choices = {}
    for _, m in ipairs(pool) do if m.score >= best then choices[#choices + 1] = m end end
    -- only one fits and you just rode it: let the next closest ones in too, so it isn't the same mount every time
    if #choices == 1 and choices[1].spell == DB.last and #pool > 1 then
      local second = -1
      for _, m in ipairs(pool) do if m.score < best and m.score > second then second = m.score end end
      for _, m in ipairs(pool) do if m.score == second then choices[#choices + 1] = m end end
    end
  end
  -- not the same one twice in a row, when there's a choice
  if #choices > 1 then
    local keep = {}
    for _, m in ipairs(choices) do if m.spell ~= DB.last then keep[#keep + 1] = m end end
    if #keep > 0 then choices = keep end
  end
  nextMount = choices[math.random(#choices)]
  -- its lore line: its own story if it has one, else one of its kind's
  local f = FAMILY[nextMount.fam or ""]
  if nextMount.special then why = nextMount.special.lore
  elseif f and f.lore then why = f.lore[math.random(#f.lore)]
  else why = "Its lineage is not written in any book in Azeroth. Perhaps you will be the one to write it." end
end

---------------------------------------------------------------------------
-- Write it into the macro and the key binding's button (only out of combat)
---------------------------------------------------------------------------
local btn = CreateFrame("Button", "DalorrianLoreMountButton", UIParent, "SecureActionButtonTemplate")
btn:SetAttribute("type", "macro")
btn:Hide()
local function Body()
  if not nextMount then return "/run print(\"Lore Mount: no mount to ride yet\")" end
  if nextMount.item then
    return "/dismount [mounted]\n/stopmacro [mounted]\n/use item:" .. nextMount.item
  end
  return "/dismount [mounted]\n/stopmacro [mounted]\n/cast " .. nextMount.cast
end
---------------------------------------------------------------------------
-- (1.0.1) minimap button, right-click is Settings & Help, drag to move it around the map
-- (1.0.2) left-click puts the LoreMount macro on your cursor to drop on a bar (it used to try to ride, which
-- a minimap button can't do reliably); its icon is the mount you'll get next
---------------------------------------------------------------------------
local mm
local function MinimapButton()
  if mm or not Minimap then return mm end
  mm = CreateFrame("Button", "LoreMountMinimapButton", Minimap)
  mm:SetSize(31, 31)
  mm:SetFrameStrata("MEDIUM")
  mm:SetFrameLevel(8)
  mm:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  mm:RegisterForDrag("LeftButton")
  mm:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  mm.icon = mm:CreateTexture(nil, "ARTWORK")
  mm.icon:SetTexture("Interface\\Icons\\Ability_Mount_RidingHorse")
  mm.icon:SetSize(20, 20); mm.icon:SetPoint("CENTER", 0, 1); mm.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  local border = mm:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53); border:SetPoint("TOPLEFT")
  local function Spot()
    if InCombatLockdown() then return end
    local a = math.rad(DB.minimapAngle or 235)
    local r = (Minimap:GetWidth() or 140) / 2 + 5
    mm:ClearAllPoints()
    mm:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
  end
  mm.Spot = Spot
  mm:SetScript("OnClick", function(_, button)
    if button == "RightButton" then
      if ns.OpenHelp then ns.OpenHelp() end
    elseif ns.MakeMacro then
      ns.MakeMacro()
    end
  end)
  mm:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Lore Mount")
    GameTooltip:AddLine(Tr("Left-click: get the macro to drop on a bar"), 1, 1, 1)
    GameTooltip:AddLine(Tr("Right-click: Settings & Help"), 1, 1, 1)
    GameTooltip:AddLine(Tr("Drag to move"), 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  mm:SetScript("OnLeave", function() GameTooltip:Hide() end)
  mm:SetScript("OnDragStart", function(self)
    if InCombatLockdown() then return end
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local sc = Minimap:GetEffectiveScale()
      DB.minimapAngle = math.deg((math.atan2 or math.atan)(cy / sc - my, cx / sc - mx))
      Spot()
    end)
  end)
  mm:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  Spot()
  return mm
end
local function ShowMinimap()
  if InCombatLockdown() then return end
  local b = MinimapButton()
  if b then b:SetShown(DB.minimap and true or false) end
end

local pending
local function Write()
  if InCombatLockdown() then pending = true; return end
  pending = nil
  local body = Body()
  btn:SetAttribute("macrotext", body)
  if mm then
  end
  local idx = GetMacroIndexByName(MACRO)
  if idx and idx > 0 then
    pcall(EditMacro, idx, MACRO, "Ability_Mount_RidingHorse", body)
  end
end
local function Reroll()
  if InCombatLockdown() then pending = true; return end
  Pick()
  Write()
end
ns.Reroll = Reroll

local function MakeMacro()
  if InCombatLockdown() then Say(Tr("can't make the macro in combat")); return end
  local idx = GetMacroIndexByName(MACRO)
  if not idx or idx == 0 then
    local ok, made = pcall(CreateMacro, MACRO, "Ability_Mount_RidingHorse", Body(), true)
    if not ok or not made then ok, made = pcall(CreateMacro, MACRO, "Ability_Mount_RidingHorse", Body(), false) end
    if not ok or not made then Say(Tr("no room for a new macro: delete one in /macro and try again")); return end
    idx = made
  end
  Write()
  PickupMacro(idx)
  Say(Tr("the LoreMount macro is on your cursor: drop it on an action bar"))
end
ns.MakeMacro = MakeMacro

local function Tell(m, line)
  m, line = m or nextMount, line or why
  if not m then Say(Tr("no mount to ride yet")); return end
  P("|cffffd100" .. (m.name or "?") .. ":|r |cffe8dcc0" .. Tr(line or "") .. "|r")
end

---------------------------------------------------------------------------
-- events
---------------------------------------------------------------------------
local wasMounted
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, e, a1)
  if e == "ADDON_LOADED" then
    if a1 ~= ADDON then return end
    LoreMountDB = LoreMountDB or {}
    DB = LoreMountDB
    for k, v in pairs(DEFAULTS) do if DB[k] == nil then DB[k] = v end end
    -- (1.1.0) the lore line is the point now: on for everyone once, then it's your choice
    if not DB.lore110 then DB.lore110 = true; DB.why = true end
  elseif e == "PLAYER_LOGIN" then
    btn:RegisterForClicks((GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")) and "AnyDown" or "AnyUp")
    for _, x in ipairs({ "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_ENABLED", "PLAYER_MOUNT_DISPLAY_CHANGED", "UNIT_AURA",
      "NEW_MOUNT_ADDED", "COMPANION_LEARNED", "BAG_UPDATE_DELAYED", "LEARNED_SPELL_IN_TAB", "PLAYER_ENTERING_WORLD" }) do
      pcall(ev.RegisterEvent, ev, x)
    end
    wasMounted = IsMounted and IsMounted()
    ShowMinimap()
    C_Timer.After(3, Reroll)
  elseif e == "PLAYER_REGEN_ENABLED" then
    if pending then Reroll() end
  elseif e == "UNIT_AURA" or e == "PLAYER_MOUNT_DISPLAY_CHANGED" then
    if e == "UNIT_AURA" and a1 ~= "player" then return end
    local now = IsMounted and IsMounted()
    if issecretvalue(now) then return end
    if now and not wasMounted then
      -- you just got on the picked mount: remember it, say why if asked, and pick the nextMount one
      if nextMount then
        DB.last = nextMount.spell
        if DB.why then Tell(nextMount, why) end
      end
      C_Timer.After(0.5, Reroll)
    end
    wasMounted = now
  elseif e == "BAG_UPDATE_DELAYED" then
    if not nextMount then Reroll() end
  else
    C_Timer.After(1, Reroll)
  end
end)

-- key binding (Key Bindings > AddOns)
BINDING_HEADER_DALORRIANLOREMOUNT = "Dalorrian's Lore Mount"
_G["BINDING_NAME_CLICK DalorrianLoreMountButton:LeftButton"] = "Ride a lore mount"

---------------------------------------------------------------------------
-- settings
---------------------------------------------------------------------------
local function Set(k) return function(v) DB[k] = (v == "on"); Reroll() end end
local function Get(k) return function() return DB[k] and "on" or "off" end end
ns.HelpConfig = {
  title = "Lore Mount",
  tag = "Lore Mount",
  settings = {
    { header = "Macro" },
    { label = "Action Bar", choices = { { "Get the Macro", "get" } },
      tip = "Puts the LoreMount macro on your cursor. Drop it on an action bar. You can also bind a key in Key Bindings, AddOns.",
      get = function() return nil end, set = function() MakeMacro() end },
    { header = "Picking" },
    { label = "Lore", choices = { { "Fit the Zone", "on" }, { "Fully Random", "off" } },
      tip = "Fit the Zone picks a mount that belongs where you are: a frostsaber in Winterspring, a kodo in Mulgore, a ram in Dun Morogh. Fully Random ignores where you are.",
      get = Get("lore"), set = Set("lore") },
    { label = "Normal Mounts", choices = { { "On", "on" }, { "Off", "off" } },
      tip = "Normal speed mounts (60%, Apprentice riding).",
      get = Get("slow"), set = Set("slow") },
    { label = "Fast Mounts", choices = { { "On", "on" }, { "Off", "off" } },
      tip = "Fast mounts (100%, Journeyman riding).",
      get = Get("fast"), set = Set("fast") },
    { label = "Favorites Only", choices = { { "On", "on" }, { "Off", "off" } },
      tip = "Only mounts you marked as favorites in your mount collection.",
      get = Get("fav"), set = Set("fav") },
    { label = "Lore Line", choices = { { "Show", "on" }, { "Hide", "off" } },
      tip = "When you mount up, a line in chat tells that mount's story from the history of Azeroth.",
      get = Get("why"), set = Set("why") },
    { header = "General" },
    { label = "Minimap Button", choices = { { "Show", "on" }, { "Hide", "off" } },
      tip = "Left-click it to get the macro, right-click for Settings & Help.",
      get = Get("minimap"), set = function(v) DB.minimap = (v == "on"); ShowMinimap() end },
  },
  report = function()
    local n = #Collect()
    return { "Mounts found: " .. n .. ", next: " .. (nextMount and (nextMount.name or "?") .. " " .. (nextMount.spell or "") or "none"),
      "Lore " .. tostring(DB.lore) .. ", normal " .. tostring(DB.slow) .. ", fast " .. tostring(DB.fast) .. ", fav " .. tostring(DB.fav) }
  end,
  notes = {
    { v = "1.1.0", "Every mount now has its lore: when you mount up, a line in chat tells its story from the history of Azeroth, and that story helps pick where it belongs. WoW: Forever's own mounts (galestriders, devilsaurs, warden sabers, spectral mounts and more) are known too. The macro and minimap button keep one mount picture instead of showing the next mount" },
    { v = "1.0.2", "Minimap button: left-click now puts the LoreMount macro on your cursor so you can drop it on a bar. Right-click is still Settings & Help" },
    { v = "1.0.1", "Minimap button: left-click to ride, right-click for Settings & Help, drag to move it. Its icon is the mount you'll get next. Hide it in Settings" },
    { v = "1.0.0", "First release: one macro that calls a different mount each time, picked from the mounts you have and fitting the zone you're in. Filter by normal or fast mounts and favorites, or go fully random. Type /loremount" },
  },
}

---------------------------------------------------------------------------
-- slash commands
---------------------------------------------------------------------------
SLASH_LOREMOUNT1 = "/loremount"
SLASH_LOREMOUNT2 = "/lmount"
SlashCmdList.LOREMOUNT = function(msg)
  local cmd = (msg or ""):lower():match("^%s*(%S*)")
  if cmd == "macro" then MakeMacro()
  elseif cmd == "next" or cmd == "why" then Tell()
  elseif cmd == "reroll" or cmd == "new" then Reroll(); Tell()
  elseif cmd == "help" or cmd == "" then
    if cmd == "" and ns.OpenHelp then ns.OpenHelp() return end
    P("|cffffd100Lore Mount|r")
    P("  /loremount macro   (" .. Tr("put the macro on your cursor") .. ")")
    P("  /loremount next   (" .. Tr("which mount is next and why") .. ")")
    P("  /loremount reroll   (" .. Tr("pick a different one") .. ")")
    P("  /loremount   (" .. Tr("Settings & Help") .. ")")
  else
    if ns.OpenHelp then ns.OpenHelp() end
  end
end
function LoreMount_OnCompartmentClick() if ns.OpenHelp then ns.OpenHelp() end end

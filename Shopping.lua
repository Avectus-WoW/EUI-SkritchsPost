-------------------------------------------------------------------------------
--  Skritch's Post - Shopping Reminders
--
--  Shopping reminders: while you are in a major city, a bar of icons (moved
--  in EllesmereUI's Unlock Mode) shows what to buy. Each section has its own
--  settings on the plugin's EUI page:
--    * Ammo (hunters): your quiver or ammo pouch has more than X empty slots
--      (default 2). Without one, your bags' free slots count.
--    * Water (anyone with mana): you carry X or fewer drinks of your level's
--      vendor water or better, conjured water not counted (default 0).
--    * Reagents: the vendor reagents of the highest rank you know of each
--      class spell that takes one, at X or fewer (default 0). Skipped when
--      you have WoW Forever's Legacy perk Reagent Economy.
--    * Poisons (rogues): each poison has its own toggle; the highest rank
--      you know of it, at X or fewer (default 0).
--    * My Items: any item you add, each with its own "remind at or below"
--      amount. The search finds items in your bags and in EllesmereUI
--      Bags' saved inventory (every character's bags and bank); an item ID
--      or a Shift-clicked item link adds anything else.
--  Ranks are what is in your spell book: nothing to set per rank.
--
--  CPU: no OnUpdate and no polling. Where you are is read on zone events
--  only; the bag, equipment and power events are registered only while you
--  are in a city and dropped as you leave. Known ranks are worked out again
--  only after a spell is learned or you level, and only once you are in a
--  city. Bursts of events become one refresh.
-------------------------------------------------------------------------------
local ADDON, ns = ...

if not (EllesmereUI and EllesmereUI.RegisterPlugin) then return end

local _, CLASS = UnitClass("player")
local issecret = issecretvalue or function() return false end
local MANA = Enum and Enum.PowerType and Enum.PowerType.Mana or 0

local SS = {}

local DEFAULTS = {
    enabled = true,
    ammo = true, ammoFreeSlots = 2,
    water = true, waterAtOrBelow = 0,
    reagents = true,
    poisons = true, poisonsAtOrBelow = 0,
    poisonInstant = true, poisonDeadly = true, poisonCrippling = true,
    poisonMindNumbing = true, poisonWound = true,
    customItems = true,
    iconSize = 36, showLabels = true,
    minimapShown = true,
}

local db

-------------------------------------------------------------------------------
--  Data
-------------------------------------------------------------------------------
-- Major cities (uiMapIDs). A map inside one counts through its parents.
local CITY_MAPS = {
    [1453] = true, -- Stormwind City
    [1454] = true, -- Orgrimmar
    [1455] = true, -- Ironforge
    [1456] = true, -- Thunder Bluff
    [1457] = true, -- Darnassus
    [1458] = true, -- Undercity
    [1947] = true, -- The Exodar
    [1954] = true, -- Silvermoon City
    [1955] = true, -- Shattrath City
}

-- Vendor water by required level. A drink counts when its level is at
-- least your vendor tier's and you can drink it. Conjured water never
-- counts: it is no substitute for water you buy.
local VENDOR_WATER = {
    { 159, 1, "Refreshing Spring Water" }, { 1179, 5, "Ice Cold Milk" },
    { 1205, 15, "Melon Juice" }, { 1708, 25, "Sweet Nectar" },
    { 1645, 35, "Moonberry Juice" }, { 8766, 45, "Morning Glory Dew" },
}

-- Class spells that take a vendor reagent, each with its own toggle and
-- amount (settings rg_<key> and rgAt_<key>). ranks: highest first; items:
-- the reagent of each rank, or item: one for all of them. Lists that are
-- several spells (portals, teleports, Greater Blessings) need it as soon as
-- you know any one of them.
local REAGENTS = {
    MAGE = {
        { key = "arcaneBrilliance", label = "Arcane Brilliance", ranks = { 23028 }, item = 17020 },
        { key = "portals", label = "Portals", ranks = { 10059, 11416, 11417, 11418, 11419, 11420 }, item = 17032 },
        { key = "teleports", label = "Teleports", ranks = { 3561, 3562, 3563, 3565, 3566, 3567 }, item = 17031 },
        { key = "slowFall", label = "Slow Fall", ranks = { 130 }, item = 17056 },
    },
    PRIEST = {
        { key = "prayerFortitude", label = "Prayer of Fortitude", ranks = { 21564, 21562 }, items = { 17029, 17028 } },
        { key = "prayerSpirit", label = "Prayer of Spirit", ranks = { 27681 }, item = 17029 },
        { key = "prayerShadow", label = "Prayer of Shadow Protection", ranks = { 27683 }, item = 17029 },
        { key = "levitate", label = "Levitate", ranks = { 1706 }, item = 17056 },
    },
    DRUID = {
        { key = "giftOfTheWild", label = "Gift of the Wild", ranks = { 21850, 21849 }, items = { 17026, 17021 } },
        { key = "rebirth", label = "Rebirth", ranks = { 20748, 20747, 20742, 20739, 20484 },
          items = { 17038, 17037, 17036, 17035, 17034 } },
    },
    PALADIN = {
        { key = "greaterBlessings", label = "Greater Blessings",
          ranks = { 25918, 25894, 25916, 25782, 25898, 25895, 25890, 25899 }, item = 21177 },
        { key = "divineIntervention", label = "Divine Intervention", ranks = { 19752 }, item = 17033 },
    },
    SHAMAN = {
        { key = "reincarnation", label = "Reincarnation", ranks = { 20608 }, item = 17030 },
    },
    WARLOCK = {
        { key = "inferno", label = "Inferno", ranks = { 1122 }, item = 5565 },
        { key = "ritualOfDoom", label = "Ritual of Doom", ranks = { 18540 }, item = 16583 },
    },
    ROGUE = {
        { key = "vanish", label = "Vanish", ranks = { 1857, 1856 }, item = 5140 },
    },
}
-- Every spell's toggle (on) and amount (0) defaults, whatever your class.
for _, list in pairs(REAGENTS) do
    for _, fam in ipairs(list) do
        DEFAULTS["rg_" .. fam.key] = true
        DEFAULTS["rgAt_" .. fam.key] = 0
    end
end

-- Names for items the client has not cached yet.
local ITEM_NAMES = {
    [17020] = "Arcane Powder", [17031] = "Rune of Teleportation", [17032] = "Rune of Portals",
    [17056] = "Light Feather", [17029] = "Sacred Candle", [17028] = "Holy Candle",
    [17026] = "Wild Thornroot", [17021] = "Wild Berries", [17034] = "Maple Seed",
    [17035] = "Stranglethorn Seed", [17036] = "Ashwood Seed", [17037] = "Hornbeam Seed",
    [17038] = "Ironwood Seed", [21177] = "Symbol of Kings", [17033] = "Symbol of Divinity",
    [17030] = "Ankh", [5565] = "Infernal Stone", [16583] = "Demonic Figurine",
    [5140] = "Flash Powder",
}

-- WoW Forever's Legacy perk Reagent Economy, and the hidden class auras it
-- puts on you (see Manners/GroupBuffs.lua).
local REAGENT_ECONOMY = 1225503
local REAGENT_ECONOMY_AURAS = { 1262636, 1262638, 1262643, 1262647, 1262650, 1262654, 1262662 }

-- Rogue poisons: { craft spell, item } highest rank first.
local POISONS = {
    { opt = "poisonInstant", label = "Instant Poison",
      ranks = { { 11343, 8928 }, { 11342, 8927 }, { 11341, 8926 }, { 8691, 6950 }, { 8687, 6949 }, { 8681, 6947 } } },
    { opt = "poisonDeadly", label = "Deadly Poison",
      ranks = { { 25347, 20844 }, { 11358, 8985 }, { 11357, 8984 }, { 2837, 2893 }, { 2835, 2892 } } },
    { opt = "poisonCrippling", label = "Crippling Poison",
      ranks = { { 3421, 3776 }, { 3420, 3775 } } },
    { opt = "poisonMindNumbing", label = "Mind-numbing Poison",
      ranks = { { 11400, 9186 }, { 8694, 6951 }, { 5763, 5237 } } },
    { opt = "poisonWound", label = "Wound Poison",
      ranks = { { 13230, 10922 }, { 13229, 10921 }, { 13228, 10920 }, { 13220, 10918 } } },
}

local QUIVER_BITS = 0x0003 -- bag family: 1 Quiver, 2 Ammo Pouch
local ARROW_ICON = "Interface\\Icons\\INV_Ammo_Arrow_02"
local BULLET_ICON = "Interface\\Icons\\INV_Ammo_Bullet_02"

-------------------------------------------------------------------------------
--  Reading the game
-------------------------------------------------------------------------------
local function Known(sid)
    if IsPlayerSpell(sid) then return true end
    return C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(sid) or false
end

local function Count(item)
    local n = C_Item.GetItemCount(item)
    return (type(n) == "number" and not issecret(n)) and n or 0
end

local function ItemName(item)
    local n = C_Item.GetItemNameByID and C_Item.GetItemNameByID(item)
    if n and not issecret(n) then return n end
    return ITEM_NAMES[item] or ("Item " .. item)
end

local function ItemIcon(item)
    return (C_Item.GetItemIconByID and C_Item.GetItemIconByID(item)) or 134400
end

local function InCity()
    if IsInInstance() then return false end
    local map = C_Map.GetBestMapForUnit("player")
    for _ = 1, 6 do
        if not map or issecret(map) then return false end
        if CITY_MAPS[map] then return true end
        local info = C_Map.GetMapInfo(map)
        map = info and info.parentMapID
        if map == 0 then return false end
    end
    return false
end

local function HasReagentEconomy()
    if IsPlayerSpell(REAGENT_ECONOMY) then return true end
    local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
    if get then
        for _, id in ipairs(REAGENT_ECONOMY_AURAS) do
            local a = get(id)
            if a ~= nil and not issecret(a) then return true end
        end
    end
    return false
end

-------------------------------------------------------------------------------
--  Known ranks: worked out once per learn / level-up, in a city
-------------------------------------------------------------------------------
local ranksDirty = true
local knownReagents = {}  -- { item, spell, fam } per spell you know that takes one
local knownPoisons = {}   -- { opt, label, item }
local reagentEconomy = false

local function RebuildKnown()
    ranksDirty = false
    wipe(knownReagents)
    wipe(knownPoisons)
    reagentEconomy = HasReagentEconomy()
    for _, fam in ipairs(REAGENTS[CLASS] or {}) do
        for i, sid in ipairs(fam.ranks) do
            if Known(sid) then
                local item = fam.items and fam.items[i] or fam.item
                if item then
                    knownReagents[#knownReagents + 1] = { item = item, spell = sid, fam = fam }
                end
                break
            end
        end
    end
    if CLASS == "ROGUE" then
        for _, p in ipairs(POISONS) do
            for _, r in ipairs(p.ranks) do
                if Known(r[1]) then
                    knownPoisons[#knownPoisons + 1] = { opt = p.opt, label = p.label, item = r[2] }
                    break
                end
            end
        end
    end
end

-------------------------------------------------------------------------------
--  What to buy
-------------------------------------------------------------------------------
local needs = {} -- { icon, label, count, tip }

local function Need(icon, label, count, tip)
    needs[#needs + 1] = { icon = icon, label = label, count = count, tip = tip }
end

local function CollectAmmo()
    if CLASS ~= "HUNTER" or not db.ammo then return end
    local ranged = GetInventoryItemID("player", 18)
    if not ranged then return end
    local _, _, _, _, _, classID, subID = C_Item.GetItemInfoInstant(ranged)
    local icon, what
    if classID == 2 and (subID == 2 or subID == 18) then icon, what = ARROW_ICON, "Arrows"
    elseif classID == 2 and subID == 3 then icon, what = BULLET_ICON, "Bullets"
    else return end -- thrown and wands take no ammo
    local quiverFree, bagFree, hasQuiver = 0, 0, false
    for bag = 0, 4 do
        local free, family = C_Container.GetContainerNumFreeSlots(bag)
        if type(free) == "number" then
            if type(family) == "number" and family ~= 0 and bit.band(family, QUIVER_BITS) ~= 0 then
                hasQuiver = true
                quiverFree = quiverFree + free
            elseif family == 0 then
                bagFree = bagFree + free
            end
        end
    end
    local free = hasQuiver and quiverFree or bagFree
    if free > db.ammoFreeSlots then
        Need(icon, "Buy " .. what, free,
            ("%d empty %s slots (more than %d)."):format(free, hasQuiver and "quiver" or "bag", db.ammoFreeSlots))
    end
end

local function CollectWater()
    if not db.water then return end
    local maxMana = UnitPowerMax("player", MANA)
    if issecret(maxMana) or type(maxMana) ~= "number" or maxMana <= 0 then return end
    local level = UnitLevel("player")
    local tier
    for _, w in ipairs(VENDOR_WATER) do
        if w[2] <= level then tier = w end
    end
    if not tier then return end
    local have = 0
    for _, w in ipairs(VENDOR_WATER) do
        if w[2] >= tier[2] and w[2] <= level then have = have + Count(w[1]) end
    end
    if have <= db.waterAtOrBelow then
        Need(ItemIcon(tier[1]), "Buy " .. ItemName(tier[1]), have,
            ("%d drinks of your level or better (at or below %d)."):format(have, db.waterAtOrBelow))
    end
end

local function SpellUsable(sid)
    local ok = C_Spell and C_Spell.IsSpellUsable and C_Spell.IsSpellUsable(sid)
    return ok == true
end

-- Each spell is checked against its own amount. Spells that share a
-- reagent (a priest's Sacred Candle) make one icon, naming every spell
-- that wants more.
local reagentNeed, reagentOrder = {}, {}
local function CollectReagents()
    if not db.reagents or reagentEconomy then return end
    wipe(reagentNeed)
    wipe(reagentOrder)
    for _, r in ipairs(knownReagents) do
        local key = r.fam.key
        if db["rg_" .. key] then
            local have = Count(r.item)
            local at = db["rgAt_" .. key] or 0
            -- With none in the bags and the spell still castable, something
            -- waives the reagent (the perk read failed): nothing to buy.
            local waived = have == 0 and SpellUsable(r.spell)
            if not waived and have <= at then
                local n = reagentNeed[r.item]
                if not n then
                    n = { have = have, spells = {} }
                    reagentNeed[r.item] = n
                    reagentOrder[#reagentOrder + 1] = r.item
                end
                n.spells[#n.spells + 1] = ("%s (at or below %d)"):format(r.fam.label, at)
            end
        end
    end
    for _, item in ipairs(reagentOrder) do
        local n = reagentNeed[item]
        Need(ItemIcon(item), "Buy " .. ItemName(item), n.have,
            ("%d in your bags. For: %s."):format(n.have, table.concat(n.spells, ", ")))
    end
end

local function CollectPoisons()
    if not db.poisons then return end
    for _, p in ipairs(knownPoisons) do
        if db[p.opt] then
            local have = Count(p.item)
            if have <= db.poisonsAtOrBelow then
                Need(ItemIcon(p.item), ItemName(p.item), have,
                    ("%d in your bags (at or below %d)."):format(have, db.poisonsAtOrBelow))
            end
        end
    end
end

-- db.custom = { { id = itemID, at = remind at or below }, ... }
local function CollectCustom()
    if not db.customItems then return end
    for _, c in ipairs(db.custom) do
        local have = Count(c.id)
        if have <= c.at then
            Need(ItemIcon(c.id), "Buy " .. ItemName(c.id), have,
                ("%d in your bags (at or below %d). One of your items."):format(have, c.at))
        end
    end
end

local function Collect()
    wipe(needs)
    if ranksDirty then RebuildKnown() end
    CollectAmmo()
    CollectWater()
    CollectReagents()
    CollectPoisons()
    CollectCustom()
end

-------------------------------------------------------------------------------
--  The bar
-------------------------------------------------------------------------------
local anchor
local icons = {}
local shownCount = 0
local SPACING = 8

local function OnEnter(btn)
    local n = btn.need
    if not n then return end
    GameTooltip:SetOwner(btn, "ANCHOR_TOP")
    GameTooltip:AddLine(n.label, 1, 0.82, 0)
    GameTooltip:AddLine(n.tip, 1, 1, 1, true)
    GameTooltip:AddLine("Shopping reminder from Skritch's Post.", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function Icon(i)
    local btn = icons[i]
    if btn then return btn end
    btn = CreateFrame("Frame", nil, anchor)
    btn:EnableMouse(true)
    btn:SetScript("OnEnter", OnEnter)
    btn:SetScript("OnLeave", GameTooltip_Hide)
    local tex = btn:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints()
    tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    btn.tex = tex
    local PP = EllesmereUI.PP
    if PP and PP.CreateBorder then PP.CreateBorder(btn, 0, 0, 0, 1, 1, "OVERLAY", 7) end
    local count = btn:CreateFontString(nil, "OVERLAY")
    count:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 2)
    btn.count = count
    local label = btn:CreateFontString(nil, "OVERLAY")
    label:SetPoint("TOP", btn, "BOTTOM", 0, -2)
    label:SetTextColor(1, 1, 1)
    btn.label = label
    icons[i] = btn
    return btn
end

local function Font(fs, size)
    if EllesmereUI.ApplyModuleFont then
        EllesmereUI.ApplyModuleFont(fs, nil, size)
    else
        fs:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
    end
end

local function BarSize()
    local sz = db.iconSize
    local n = math.max(shownCount, 2) -- an empty bar stays grabbable in Unlock Mode
    return n * sz + (n - 1) * SPACING, sz + (db.showLabels and 14 or 0)
end

local function Layout()
    local sz = db.iconSize
    local w, h = BarSize()
    anchor:SetSize(w, h)
    local total = shownCount * sz + math.max(shownCount - 1, 0) * SPACING
    local x = -total / 2
    for i = 1, shownCount do
        local btn = icons[i]
        btn:SetSize(sz, sz)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", anchor, "TOP", x + (i - 1) * (sz + SPACING), 0)
    end
end

local function ApplyPos()
    if not anchor then return end
    local p = db.pos
    anchor:ClearAllPoints()
    if p and p.point then
        anchor:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
    else
        anchor:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
    end
end

local function Paint()
    for i, n in ipairs(needs) do
        local btn = Icon(i)
        btn.need = n
        btn.tex:SetTexture(n.icon)
        Font(btn.count, math.max(9, math.floor(db.iconSize * 0.32)))
        btn.count:SetText(n.count)
        Font(btn.label, 11)
        btn.label:SetText(n.label)
        btn.label:SetShown(db.showLabels)
        btn:Show()
    end
    for i = #needs + 1, #icons do
        icons[i].need = nil
        icons[i]:Hide()
    end
    shownCount = #needs
    Layout()
    EllesmereUI.SetElementVisibility(anchor, shownCount > 0)
end

-------------------------------------------------------------------------------
--  Refresh and events
-------------------------------------------------------------------------------
local inCity = false
local refreshQueued = false

local function Refresh()
    refreshQueued = false
    if not (db and anchor) then return end
    if db.enabled and inCity then
        Collect()
    else
        wipe(needs)
    end
    Paint()
end

local function QueueRefresh()
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.2, Refresh)
end
SS.QueueRefresh = QueueRefresh

-- Events only a city needs: registered as you enter, dropped as you leave.
local CITY_EVENTS = { "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "UNIT_MAXPOWER" }

local events = CreateFrame("Frame")

local function EventValid(e)
    return not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(e)
end

local function SetCityEvents(on)
    for _, e in ipairs(CITY_EVENTS) do
        if EventValid(e) then
            if on then
                if e == "UNIT_MAXPOWER" then events:RegisterUnitEvent(e, "player") else events:RegisterEvent(e) end
            else
                events:UnregisterEvent(e)
            end
        end
    end
end

local function CheckZone()
    local now = db and db.enabled and InCity() or false
    if now ~= inCity then
        inCity = now
        SetCityEvents(now)
    end
    QueueRefresh()
end
SS.CheckZone = CheckZone

local function InitDB()
    SkritchsPostDB = type(SkritchsPostDB) == "table" and SkritchsPostDB or {}
    db = SkritchsPostDB
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = v end
    end
    if type(db.custom) ~= "table" then db.custom = {} end
end

local function CreateBar()
    anchor = CreateFrame("Frame", "SkritchsPostReminderBar", UIParent)
    anchor:SetFrameStrata("MEDIUM")
    anchor:SetSize(1, 1)
    anchor:EnableMouse(false)
    ApplyPos()
    anchor:Show()
    EllesmereUI.SetElementVisibility(anchor, false)

    if EllesmereUI.RegisterUnlockElements and EllesmereUI.MakeUnlockElement then
        EllesmereUI:RegisterUnlockElements({
            EllesmereUI.MakeUnlockElement({
                key = "SkritchsPost_Reminders",
                label = "Shopping Reminders",
                group = "Skritch's Post",
                order = 650,
                noAnchorTarget = true, -- its width follows the reminder count
                noResize = true,       -- size comes from the Icon Size slider
                getFrame = function() return anchor end,
                getSize = function()
                    local w, h = BarSize()
                    anchor:SetSize(w, h)
                    return w, h
                end,
                savePos = function(_, point, relPoint, x, y)
                    db.pos = { point = point, relPoint = relPoint, x = x, y = y }
                    ApplyPos() -- the spot unlock mode just put it, so a no-op there
                end,
                loadPos = function() return db.pos end,
                clearPos = function() db.pos = nil end,
                applyPos = ApplyPos,
            }),
        }, ADDON)
    end
end

events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "SPELLS_CHANGED",
                     "LEARNED_SPELL_IN_SKILL_LINE", "PLAYER_LEVEL_UP" }) do
    if EventValid(e) then events:RegisterEvent(e) end
end

events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON then InitDB() end
        return
    elseif event == "PLAYER_LOGIN" then
        CreateBar()
        SS.SetupMinimap()
        return
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        CheckZone()
        return
    elseif event == "SPELLS_CHANGED" or event == "LEARNED_SPELL_IN_SKILL_LINE" or event == "PLAYER_LEVEL_UP" then
        -- Ranks are read again on the next refresh in a city, not now.
        ranksDirty = true
        if inCity then QueueRefresh() end
        return
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        if arg1 == 18 then QueueRefresh() end -- ranged slot: arrows or bullets
        return
    end
    -- City-only events: BAG_UPDATE_DELAYED, UNIT_MAXPOWER.
    QueueRefresh()
end)

-------------------------------------------------------------------------------
--  Minimap button
-------------------------------------------------------------------------------
local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
local DBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
local MINIMAP_NAME = "SkritchsPost"

function SS.SetMinimapShown(show)
    db.minimapShown = show and true or false
    db.minimap = db.minimap or {}
    db.minimap.hide = not show
    if not DBIcon then return end
    if show then DBIcon:Show(MINIMAP_NAME) else DBIcon:Hide(MINIMAP_NAME) end
end

-- Works anywhere: what a city would remind you of. Refresh puts the bar
-- back to what it shows here (nothing outside a city).
local function PrintNeeds()
    Collect()
    if #needs == 0 then
        print("|cffffd100Skritch's Post:|r nothing to buy.")
    else
        print("|cffffd100Skritch's Post:|r to buy:")
        for _, n in ipairs(needs) do print(("  %s (have %d)"):format(n.label, n.count)) end
    end
    Refresh()
end

function SS.SetupMinimap()
    if not (LDB and DBIcon) then return end
    db.minimap = db.minimap or {}
    db.minimap.hide = not db.minimapShown
    local launcher = LDB:NewDataObject(MINIMAP_NAME, {
        type = "launcher",
        text = "Skritch's Post",
        icon = "Interface\\Icons\\INV_Misc_Bag_10",
        OnClick = function(_, button)
            if button == "RightButton" then
                db.enabled = not db.enabled
                print("|cffffd100Skritch's Post:|r shopping reminders " .. (db.enabled and "on." or "off."))
                CheckZone()
            elseif IsShiftKeyDown() then
                PrintNeeds()
            else
                EllesmereUI.OpenPlugin(ADDON)
            end
        end,
        OnTooltipShow = function(tt)
            tt:AddLine("Skritch's Post", 1, 0.82, 0)
            tt:AddLine("Shopping reminders " .. (db.enabled and "on" or "off")
                .. (inCity and ", you are in a major city." or "; they show in major cities."), 1, 1, 1, true)
            tt:AddLine(" ")
            tt:AddLine("Click: options", 0.2, 1, 0.2)
            tt:AddLine("Shift-click: list what to buy in chat", 0.2, 1, 0.2)
            tt:AddLine("Right-click: turn the reminders " .. (db.enabled and "off" or "on"), 0.2, 1, 0.2)
            tt:AddLine("Drag: move this button", 0.2, 1, 0.2)
        end,
    })
    DBIcon:Register(MINIMAP_NAME, launcher, db.minimap)
end

-------------------------------------------------------------------------------
--  EllesmereUI options page
-------------------------------------------------------------------------------
local function Changed()
    QueueRefresh()
end

-------------------------------------------------------------------------------
--  My Items: search
--
--  The index is built when the search box is first used on a page open,
--  never at login: your bags, read live, and EllesmereUI Bags' saved
--  inventory (EllesmereUIBagsInventoryDB, read only; it fills while that
--  addon's offline bank or tooltip counts are on). Names the client has
--  not cached are asked for, and the results update as they arrive; that
--  listener runs only while the box has focus.
-------------------------------------------------------------------------------
local MAX_RESULTS = 8
local searchIndex          -- [itemID] = { count, chars = { [name] = true } }
local searchBox, resultRows = nil, {}
local nameWait = CreateFrame("Frame")

local function IdOf(s)
    if type(s) ~= "string" then return nil end
    return tonumber(s:match("item:(%d+)") or s:match("^(%d+)$"))
end

local function IndexAdd(id, n, who)
    if not id then return end
    local e = searchIndex[id]
    if not e then
        e = { count = 0, chars = {} }
        searchIndex[id] = e
    end
    e.count = e.count + (n or 1)
    if who then e.chars[who] = true end
end

local function IndexContainers(list, who)
    if type(list) ~= "table" then return end
    for _, c in ipairs(list) do
        if type(c) == "table" and type(c.items) == "table" then
            local counts = type(c.counts) == "table" and c.counts or {}
            for slot, str in pairs(c.items) do
                IndexAdd(IdOf(str), counts[slot] or 1, who)
            end
        end
    end
end

local function BuildIndex()
    searchIndex = {}
    local me = UnitName("player")
    for bag = 0, 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID and not issecret(info.itemID) then
                IndexAdd(info.itemID, info.stackCount, me)
            end
        end
    end
    local inv = _G.EllesmereUIBagsInventoryDB
    if type(inv) == "table" and type(inv.chars) == "table" then
        for _, ch in pairs(inv.chars) do
            if type(ch) == "table" then
                local who = type(ch.name) == "string" and ch.name or nil
                IndexContainers(ch.bags, who)
                IndexContainers(ch.bank, who)
            end
        end
    end
end

local function IsTracked(id)
    for _, c in ipairs(db.custom) do
        if c.id == id then return true end
    end
    return false
end

local function AddCustom(id)
    if not id or IsTracked(id) then return end
    db.custom[#db.custom + 1] = { id = id, at = 0 }
    QueueRefresh()
    if searchBox then searchBox:SetText("") end
    EllesmereUI:RefreshPage(true)
end

local function RemoveCustom(id)
    for i, c in ipairs(db.custom) do
        if c.id == id then table.remove(db.custom, i) break end
    end
    QueueRefresh()
    EllesmereUI:RefreshPage(true)
end

local RunSearch

local function WaitForNames(on)
    if on then
        nameWait:RegisterEvent("ITEM_DATA_LOAD_RESULT")
    else
        nameWait:UnregisterEvent("ITEM_DATA_LOAD_RESULT")
    end
end
local nameRetry = false
nameWait:SetScript("OnEvent", function()
    -- One re-search for a burst of names.
    if nameRetry then return end
    nameRetry = true
    C_Timer.After(0.2, function()
        nameRetry = false
        if searchBox and searchBox:HasFocus() then RunSearch() end
    end)
end)

local function ShowResults(list)
    for i = 1, MAX_RESULTS do
        local row, r = resultRows[i], list[i]
        if row then
            if r then
                row.id = r.id
                row.icon:SetTexture(ItemIcon(r.id))
                local where = ""
                local n = 0
                for _ in pairs(r.chars or {}) do n = n + 1 end
                if r.count then
                    where = ("  |cff999999x%d%s|r"):format(r.count, n > 1 and (" on " .. n .. " characters") or "")
                end
                row.text:SetText((r.name or ("Item " .. r.id)) .. where
                    .. (IsTracked(r.id) and "  |cff33ff33(added)|r" or ""))
                row:Show()
            else
                row.id = nil
                row:Hide()
            end
        end
    end
end

RunSearch = function()
    if not searchBox then return end
    local text = searchBox:GetText() or ""
    local list = {}
    -- An item ID or a Shift-clicked link: that item, owned or not.
    local direct = IdOf(text) or tonumber(text:match("|Hitem:(%d+)") or "")
    if direct then
        local e = searchIndex and searchIndex[direct]
        list[1] = { id = direct, name = C_Item.GetItemNameByID(direct),
                    count = e and e.count, chars = e and e.chars }
        if not list[1].name then C_Item.RequestLoadItemDataByID(direct) end
    elseif #text >= 2 then
        if not searchIndex then BuildIndex() end
        local needle = text:lower()
        for id, e in pairs(searchIndex) do
            local name = C_Item.GetItemNameByID(id)
            if not name then
                C_Item.RequestLoadItemDataByID(id)
            elseif not issecret(name) and name:lower():find(needle, 1, true) then
                list[#list + 1] = { id = id, name = name, count = e.count, chars = e.chars }
            end
        end
        table.sort(list, function(a, b) return a.name < b.name end)
    end
    ShowResults(list)
end

-- Shift-clicking an item while the box has focus puts its link there.
local linkHooked = false
local function HookLinks()
    if linkHooked or not ChatEdit_InsertLink then return end
    linkHooked = true
    hooksecurefunc("ChatEdit_InsertLink", function(link)
        if searchBox and searchBox:HasFocus() and type(link) == "string" then
            local id = tonumber(link:match("|Hitem:(%d+)"))
            if id then
                searchBox:SetText(tostring(id))
                RunSearch()
            end
        end
    end)
end

local function Backdrop(f)
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    f:SetBackdropColor(0.05, 0.05, 0.05, 0.8)
    f:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
end

-- The search box and its result rows, drawn on the page itself (EUI's
-- widgets have no text box). Made once and moved onto each new build of
-- the page, so a page rebuild never leaves copies behind.
local function MakeSearch()
    local box = CreateFrame("EditBox", nil, UIParent, "BackdropTemplate")
    Backdrop(box)
    box:SetHeight(26)
    box:SetAutoFocus(false)
    box:SetTextInsets(8, 8, 0, 0)
    Font(box, 12)
    box:SetTextColor(1, 1, 1)
    local hint = box:CreateFontString(nil, "OVERLAY")
    Font(hint, 12)
    hint:SetPoint("LEFT", box, "LEFT", 8, 0)
    hint:SetTextColor(0.5, 0.5, 0.5)
    hint:SetText("Search your items, type an item ID, or Shift-click an item")
    box:SetScript("OnTextChanged", function(self)
        hint:SetShown((self:GetText() or "") == "")
        RunSearch()
    end)
    box:SetScript("OnEditFocusGained", function()
        searchIndex = nil -- your bags may have changed since the last open
        WaitForNames(true)
    end)
    box:SetScript("OnEditFocusLost", function() WaitForNames(false) end)
    box:SetScript("OnEscapePressed", box.ClearFocus)
    box:SetScript("OnEnterPressed", function(self)
        local first = resultRows[1]
        if first and first:IsShown() and first.id then AddCustom(first.id) end
        self:ClearFocus()
    end)
    box:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Add an item", 1, 1, 1)
        GameTooltip:AddLine("Type part of a name to search your bags and the inventory "
            .. "EllesmereUI Bags saved for your characters (bags and bank). Type an item "
            .. "ID, or Shift-click an item while this box has focus, to add any item. "
            .. "Click a result (or press Enter for the first) to add it.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    box:SetScript("OnLeave", GameTooltip_Hide)
    searchBox = box
    HookLinks()

    for i = 1, MAX_RESULTS do
        local row = CreateFrame("Button", nil, box, "BackdropTemplate")
        Backdrop(row)
        row:SetHeight(24)
        row:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -2 - (i - 1) * 24)
        row:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -2 - (i - 1) * 24)
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(18, 18)
        row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.text = row:CreateFontString(nil, "OVERLAY")
        Font(row.text, 12)
        row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
        row.text:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        row.text:SetJustifyH("LEFT")
        row:SetScript("OnClick", function(self) if self.id then AddCustom(self.id) end end)
        row:SetScript("OnEnter", function(self)
            self:SetBackdropBorderColor(0.05, 0.82, 0.62, 1)
            if not self.id then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(self.id)
            GameTooltip:AddLine(IsTracked(self.id) and "Already in your items." or "Click to add to your items.", 0.2, 1, 0.2)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function(self)
            self:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)
            GameTooltip:Hide()
        end)
        row:Hide()
        resultRows[i] = row
    end
end

-- Puts the search on this build of the page. Returns the height used.
local function BuildSearch(parent, y)
    if not searchBox then MakeSearch() end
    local pad = (EllesmereUI.CONTENT_PAD or 20) + 20
    local box = searchBox
    box:SetParent(parent)
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", parent, "TOPLEFT", pad, y - 8)
    box:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -pad, y - 8)
    -- Results float over the rows below while shown.
    box:SetFrameLevel(parent:GetFrameLevel() + 20)
    box:SetText("")
    box:ClearFocus()
    box:Show()
    ShowResults({})
    return 8 + 26 + 8
end

local function BuildPage(_, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset
    local _, h
    local function Toggle(label, key, tip, after)
        _, h = W:Toggle(parent, label, y,
            function() return db and db[key] end,
            function(v) db[key] = v and true or false; (after or Changed)() end,
            tip); y = y - h
    end
    local function Slider(label, key, lo, hi, tip)
        _, h = W:Slider(parent, label, y, lo, hi, 1,
            function() return db and db[key] end,
            function(v) db[key] = math.floor(v + 0.5); Changed() end,
            tip); y = y - h
    end
    local function Gap()
        _, h = W:Spacer(parent, y, 20); y = y - h
    end

    _, h = W:SectionHeader(parent, "SHOPPING REMINDERS", y); y = y - h
    Toggle("Show Shopping Reminders", "enabled",
        "Shows a bar of what to buy while you are in a major city (Stormwind, "
        .. "Ironforge, Darnassus, Orgrimmar, Thunder Bluff, Undercity). Move it in "
        .. "EllesmereUI's Unlock Mode under Skritch's Post.", CheckZone)
    Slider("Icon Size", "iconSize", 16, 64, "Size of each reminder icon.")
    Toggle("Show Labels", "showLabels", "Writes what to buy under each icon.")
    Toggle("Show the Minimap Button", "minimapShown",
        "Click opens these options, Shift-click lists what to buy in chat, "
        .. "right-click turns the reminders on or off.",
        function() SS.SetMinimapShown(db.minimapShown) end)
    Gap()

    if CLASS == "HUNTER" then
        _, h = W:SectionHeader(parent, "AMMO", y); y = y - h
        Toggle("Remind Me to Buy Ammo", "ammo",
            "Arrows for a bow or crossbow, bullets for a gun, when your quiver or "
            .. "ammo pouch has more empty slots than the number below. Without a "
            .. "quiver or pouch, your bags' free slots count.")
        Slider("Remind When Empty Slots Are More Than", "ammoFreeSlots", 0, 20,
            "The reminder shows once more than this many slots are empty.")
        Gap()
    end

    _, h = W:SectionHeader(parent, "WATER", y); y = y - h
    Toggle("Remind Me to Buy Water", "water",
        "For characters with mana: the vendor water of your level, when you carry "
        .. "this many or fewer bought drinks of that level or better. Conjured "
        .. "water doesn't count.")
    Slider("Remind at or Below", "waterAtOrBelow", 0, 100,
        "The reminder shows when you have this many drinks or fewer. 0: only when you have none.")
    Gap()

    if REAGENTS[CLASS] then
        _, h = W:SectionHeader(parent, "REAGENTS", y); y = y - h
        Toggle("Remind Me to Buy Reagents", "reagents",
            "The vendor reagent of the highest rank you know of each spell below, "
            .. "each with its own amount. Off by itself when your account has the "
            .. "Legacy perk Reagent Economy.")
        for _, fam in ipairs(REAGENTS[CLASS]) do
            local items = {}
            for i = 1, #fam.ranks do
                local item = fam.items and fam.items[i] or fam.item
                local name = ItemName(item)
                if not items[name] then items[name] = true; items[#items + 1] = name end
            end
            local reagent = table.concat(items, " or ")
            Toggle(fam.label, "rg_" .. fam.key,
                "Remind you to buy " .. reagent .. " for " .. fam.label
                .. " (the reagent of the highest rank you know).")
            Slider(fam.label .. ": Remind at or Below", "rgAt_" .. fam.key, 0, 100,
                "The reminder for " .. fam.label .. " shows when you carry this many "
                .. reagent .. " or fewer. 0: only when you have none.")
        end
        Gap()
    end

    if CLASS == "ROGUE" then
        _, h = W:SectionHeader(parent, "POISONS", y); y = y - h
        Toggle("Remind Me About Poisons", "poisons",
            "The highest rank you know of each poison switched on below.")
        Slider("Remind at or Below", "poisonsAtOrBelow", 0, 100,
            "The reminder shows when you have this many of a poison or fewer. 0: only when you have none.")
        for _, p in ipairs(POISONS) do
            Toggle(p.label, p.opt, "Remind you about " .. p.label .. ".")
        end
        Gap()
    end

    _, h = W:SectionHeader(parent, "MY ITEMS", y); y = y - h
    Toggle("Remind Me About My Items", "customItems",
        "Any items you add below, each with its own amount: the reminder shows "
        .. "when you carry that many or fewer.")
    if not EllesmereUI.IsSearchPrebuild() then
        y = y - BuildSearch(parent, y)
    end
    for _, c in ipairs(db and db.custom or {}) do
        local id = c.id
        local name = ItemName(id)
        _, h = W:Slider(parent, name .. ": Remind at or Below", y, 0, 200, 1,
            function() return c.at end,
            function(v) c.at = math.floor(v + 0.5); Changed() end,
            "The reminder for " .. name .. " shows when you carry this many or fewer. "
            .. "0: only when you have none."); y = y - h
        _, h = W:Button(parent, "Remove " .. name, y, function() RemoveCustom(id) end); y = y - h
    end

    return math.abs(y)
end

ns.AddModule({
    key = "Shopping",
    title = "Shopping Reminders",
    description = "What to buy, shown while you are in a major city.",
    pages = { "General" },
    buildPage = BuildPage,
    onReset = function()
        if not db then return end
        local keepPos, keepMap, keepCustom = db.pos, db.minimap, db.custom
        for k, v in pairs(DEFAULTS) do db[k] = v end
        db.pos, db.minimap, db.custom = keepPos, keepMap, keepCustom
        SS.SetMinimapShown(db.minimapShown)
        CheckZone()
        local key = EllesmereUI.GetPluginModuleKey(ADDON, "Shopping")
        if key and EllesmereUI.GetActiveModule and EllesmereUI:GetActiveModule() == key then
            EllesmereUI:RefreshPage(true)
        end
    end,
})

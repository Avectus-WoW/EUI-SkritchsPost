-------------------------------------------------------------------------------
--  Skritch's Post - Inventory Enhancements
--
--  Blizzard Sort in OneBag: EllesmereUI Bags' OneBag view sorts with its own
--  item mover. With this on, the Sort button there runs Blizzard's
--  C_Container.SortBags() instead, the same sort the MultiBag view uses.
--  Every other view's Sort is left exactly as EllesmereUI does it.
--
--  How: EllesmereUI Bags has no public API for this. Its namespace is reached
--  through EllesmereUI._ModuleNS (the registry EUI's own options use):
--    * the current view: Bags keeps a list of setters it calls with the view
--      index on every change (_bagsInternals.categoryIndexSetters; -1 is
--      OneBag). We add one more and remember the value.
--    * the Sort button (EUI_Bags._sortBtn): its OnClick is wrapped. In OneBag
--      with the option on, ours runs; otherwise EUI's original does.
--  The header is built the first time the bags open, so the wrap is tried at
--  login and after every bag open until it takes. Every step is guarded: if
--  an EUI update moves something, the button keeps EUI's own sort.
-------------------------------------------------------------------------------
local ADDON, ns = ...

if not (EllesmereUI and EllesmereUI.RegisterPlugin) then return end

local ONEBAG = -1

local DEFAULTS = {
    blizzSortOneBag = false, -- off: EllesmereUI's own sort, as without this plugin
}

local db
local view          -- the bag view index Bags last reported; nil until it does
local viewHooked = false
local wrapped       -- the sort button we wrapped, once done
local origClick     -- EUI's own OnClick for it

local function BagsNS()
    local reg = EllesmereUI._ModuleNS
    return type(reg) == "table" and rawget(reg, "EllesmereUIBags") or nil
end

-- _bagsInternals errors on unknown keys (a metatable __index), so read raw.
local function Internals()
    local bns = BagsNS()
    local I = type(bns) == "table" and rawget(bns, "_bagsInternals")
    return type(I) == "table" and I or nil
end

-------------------------------------------------------------------------------
--  Following the view
-------------------------------------------------------------------------------
local function HookView()
    if viewHooked then return true end
    local I = Internals()
    local list = I and rawget(I, "categoryIndexSetters")
    if type(list) ~= "table" then return false end
    -- Bags' fan-out replays the current value to a setter added late, and
    -- calls every setter in the list on each change.
    list[#list + 1] = function(v) view = v end
    viewHooked = true
    return true
end

-------------------------------------------------------------------------------
--  The sort
-------------------------------------------------------------------------------
-- What EUI's own MultiBag sort does, minus its private button lock:
-- "Sort to Bottom" through Blizzard's fill direction, and the Hold
-- (gap-free repaint) when it is on.
local function BlizzardSort()
    if InCombatLockdown() then return end
    if not (C_Container and C_Container.SortBags) then return false end
    PlaySound(SOUNDKIT.UI_BAG_SORTING_01)

    local bns = BagsNS()
    local hold = type(bns) == "table" and rawget(bns, "Hold")
    local held = false
    if type(hold) == "table" and type(hold.On) == "function" then
        local ok, on = pcall(hold.On, "bags")
        if ok and on and type(hold.BeginSort) == "function" then
            local ok2, began = pcall(hold.BeginSort, "bags")
            held = ok2 and began and true or false
            if held and EUI_Bags and EUI_Bags.RefreshInventory then
                pcall(EUI_Bags.RefreshInventory, EUI_Bags)
            end
        end
    end

    local p = EllesmereUI._bagsDB and EllesmereUI._bagsDB.profile
    if p and p.bagSortToBottom and C_Container.SetSortBagsRightToLeft then
        C_Container.SetSortBagsRightToLeft(false)
    end
    C_Container.SortBags()

    if held and type(hold.EndSort) == "function" then
        C_Timer.After(3, function() pcall(hold.EndSort, "bags") end)
    end
    return true
end

local function OnSortClick(self, ...)
    if db and db.blizzSortOneBag and view == ONEBAG then
        if BlizzardSort() ~= false then return end
    end
    if origClick then return origClick(self, ...) end
end

-- Wraps the sort button once it exists. True when done.
local function WrapSort()
    local btn = EUI_Bags and rawget(EUI_Bags, "_sortBtn")
    if not (btn and btn.GetScript) then return false end
    if btn == wrapped then return true end
    local orig = btn:GetScript("OnClick")
    if type(orig) ~= "function" or orig == OnSortClick then return false end
    if not HookView() then return false end -- without the view we can't tell OneBag
    origClick, wrapped = orig, btn
    btn:SetScript("OnClick", OnSortClick)
    return true
end

-------------------------------------------------------------------------------
--  Attaching: at login, then after bag opens until the header exists
-------------------------------------------------------------------------------
local bagHooksSet = false
local function TryLater()
    if wrapped then return end
    C_Timer.After(0, WrapSort)
end

local function HookBagOpens()
    if bagHooksSet then return end
    bagHooksSet = true
    for _, name in ipairs({ "ToggleAllBags", "OpenAllBags", "ToggleBackpack", "OpenBackpack" }) do
        if type(_G[name]) == "function" then hooksecurefunc(name, TryLater) end
    end
end

local function InitDB()
    SkritchsPostDB = type(SkritchsPostDB) == "table" and SkritchsPostDB or {}
    if type(SkritchsPostDB.inventory) ~= "table" then SkritchsPostDB.inventory = {} end
    db = SkritchsPostDB.inventory
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = v end
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON then InitDB() end
        return
    end
    -- PLAYER_LOGIN
    if not WrapSort() then HookBagOpens() end
end)

-------------------------------------------------------------------------------
--  Options
-------------------------------------------------------------------------------
-- Why the option can't work right now, or nil.
local function Problem()
    if not BagsNS() then return "EllesmereUI Bags isn't loaded." end
    if not Internals() then return "This EllesmereUI Bags version can't be read; the Sort button keeps its own sort." end
    if not wrapped and EUI_Bags and rawget(EUI_Bags, "_sortBtn") then
        return "Couldn't attach to the Sort button; it keeps EllesmereUI's own sort."
    end
    return nil
end

local function BuildPage(_, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset
    local _, h

    _, h = W:SectionHeader(parent, "BAG SORTING", y); y = y - h

    local tip = "Checked: in EllesmereUI Bags' OneBag view, the Sort button runs Blizzard's own "
        .. "bag sort (the one the MultiBag view and the default bags use) instead of "
        .. "EllesmereUI's. Sort to Bottom is still honored. Other views are unchanged: "
        .. "their Sort only reorders the display.\n\n"
        .. "Unchecked: EllesmereUI's own OneBag sort, as without this plugin."
    local problem = Problem()
    if problem then tip = tip .. "\n\n|cffff6060" .. problem .. "|r" end

    _, h = W:Toggle(parent, "Use Blizzard Sort Instead of EllesmereUI Sort", y,
        function() return db and db.blizzSortOneBag end,
        function(v)
            db.blizzSortOneBag = v and true or false
            if v then WrapSort() end
        end,
        tip); y = y - h

    return math.abs(y)
end

local function ResetInventory()
    if not db then return end
    for k, v in pairs(DEFAULTS) do db[k] = v end
end

ns.AddModule({
    key = "Inventory",
    title = "Inventory Enhancements",
    description = "Bag tweaks for EllesmereUI Bags: Blizzard's sort in the OneBag view.",
    pages = { "Bags" },
    buildPage = BuildPage,
    onReset = ResetInventory,
})

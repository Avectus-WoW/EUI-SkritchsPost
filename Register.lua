-------------------------------------------------------------------------------
--  Skritch's Post: the EUI section, with every row the feature files added.
-------------------------------------------------------------------------------
local ADDON, ns = ...

if not (EllesmereUI and EllesmereUI.RegisterPlugin) then return end
if #ns.modules == 0 then return end

EllesmereUI.RegisterPlugin(ADDON, {
    label = "Skritch's Post",
    modules = ns.modules,
})

-- /skritch opens the section; /skritch druid (or /druidthings) the druid row.
local function Open(msg)
    msg = (msg or ""):lower()
    if msg == "debug" then
        if ns.DruidDebug then ns.DruidDebug() else print("|cffffd100Skritch's Post:|r nothing to debug on this class.") end
        return
    end
    if msg:find("druid") and EllesmereUI.GetPluginModuleKey(ADDON, "Druid") then
        EllesmereUI.OpenPlugin(ADDON, "Druid")
    else
        EllesmereUI.OpenPlugin(ADDON)
    end
end

SLASH_SKRITCHSPOST1 = "/skritch"
SLASH_SKRITCHSPOST2 = "/skritchspost"
SlashCmdList.SKRITCHSPOST = Open
SLASH_SKRITCHSPOSTDRUID1 = "/druidthings"
SlashCmdList.SKRITCHSPOSTDRUID = function() Open("druid") end

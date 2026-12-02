-- luacheck config for EUI-SkritchsPost (WoW Forever, Interface 16001)
-- Run from this folder:  luacheck .
std = "lua51"
max_line_length = false
exclude_files = { ".luacheckrc", "Libs/" }

-- Globals this addon defines (saved variables, slash commands)
globals = {
    "SkritchsPostDB", "SkritchsPostCharDB",
    "SLASH_SKRITCHSPOST1", "SLASH_SKRITCHSPOST2", "SLASH_SKRITCHSPOSTDRUID1",
    "SlashCmdList",
}

-- WoW API and addon globals the addon reads. Add new ones here as the
-- code starts using them; anything not listed is flagged as a typo/leak.
read_globals = {
    -- Namespaces
    "C_EventUtils", "C_Item", "C_Map", "C_Container", "C_Spell", "C_SpellBook",
    "C_UnitAuras", "C_Timer", "Enum",

    -- Frames and UI
    "CreateFrame", "UIParent", "GameTooltip", "GameTooltip_Hide", "STANDARD_TEXT_FONT",
    "IsShiftKeyDown", "ChatEdit_InsertLink", "hooksecurefunc", "InCombatLockdown", "PlaySound", "SOUNDKIT", "EUI_Bags",

    -- Player
    "UnitClass", "UnitLevel", "UnitPowerMax", "UnitPower", "IsPlayerSpell", "IsInInstance",
    "GetInventoryItemID", "UnitName", "UnitExists", "UnitIsUnit",
    "UnitDetailedThreatSituation", "UnitThreatSituation", "IsInRaid", "GetNumGroupMembers",
    "GetShapeshiftFormID", "GetShapeshiftForm", "GetShapeshiftFormInfo", "GetNumShapeshiftForms",

    -- Action bars
    "GetActionInfo", "GetMacroSpell",

    -- Lua extensions
    "issecretvalue", "wipe", "bit", "_G", "C_CurveUtil", "AbbreviateNumbers",

    -- Libraries and addons
    "LibStub", "EllesmereUI",
}

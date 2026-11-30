-------------------------------------------------------------------------------
--  Skritch's Post - an EllesmereUI plugin
--
--  One EUI sidebar section, "Skritch's Post", with a row per feature file:
--    Shopping Reminders (Shopping.lua) - everyone
--    Druid Things (Druid.lua)          - druids only; its tabs are Bear Form,
--                                        Unsafe Shift and Shift Count
--  Each feature file adds its row with ns.AddModule; Register.lua, loaded
--  last, registers the section with them in load order.
-------------------------------------------------------------------------------
local _, ns = ...

ns.modules = {}

function ns.AddModule(spec)
    ns.modules[#ns.modules + 1] = spec
end

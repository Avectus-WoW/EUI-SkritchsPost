-------------------------------------------------------------------------------
--  Skritch's Post - Druid Things (druids only: nothing here runs for any
--  other class, and the Druid Things row is not added to the EUI section)
--
--  Three features: Bear Form tank threat (below), an "unsafe shift"
--  warning on the Cooldown Manager's Innervate and Rebirth icons, and Shift
--  Count (a movable Shifting Power icon showing shifts left before OOM); each
--  has its own section.
--
--  Bear Form tank threat: while you are in Bear Form or Dire Bear Form, your
--  target's nameplate threat text reads ">ME< (78%)" while you hold aggro,
--  where 78% is the next highest threat on the table (group members and
--  pets) as a percent of yours. While you don't hold aggro it shows your own
--  threat % as usual. Being in bear counts as tanking, whatever role the
--  group gave you. Leaving bear puts everything back.
--
--  How: EllesmereUI Nameplates has a "Threat Gap" mode whose target-plate
--  text comes from ns.NP_PaintThreatGap(fontString); when that returns false
--  EUI paints the plain threat % instead. In bear this plugin switches the
--  mode on and supplies its own painter, and restores both on leaving bear.
--  EllesmereUI has no public API for this, so the module is reached through
--  EllesmereUI._ModuleNS (the registry EUI's own options use). Every step is
--  guarded: if a future EUI update moves something, the feature does nothing
--  instead of erroring.
--
--  Threat values can be secret in restricted content. A secret read means
--  the painter returns false and EUI shows your plain threat % (which it
--  paints without reading the value). Nothing secret is compared or stored.
--
--  The user's own Nameplates values are kept in SkritchsPostCharDB.saved while
--  bear has them overridden, so a logout or /reload in bear still restores
--  them.
-------------------------------------------------------------------------------
local ADDON, ns = ...

local _, CLASS = UnitClass("player")
if CLASS ~= "DRUID" then return end
if not (EllesmereUI and EllesmereUI.RegisterPlugin) then return end

local DT = {}
local issecret = issecretvalue or function() return false end

-- Shapeshift form IDs: Bear Form and Dire Bear Form.
local BEAR_FORMS = { [5] = true, [8] = true }

local DEFAULTS = {
    bearTank = true,     -- ">ME< (next%)" on the target's plate while in bear
    bearShowText = true, -- also turn the threat text on while in bear if it is off
    innervateWarn = true,  -- red dashed border on the CDM Innervate icon when shifting is unsafe
    rebirthWarn = true,    -- the same on the CDM Rebirth icon
    innervateLabel = true, -- with an UNSAFE label on the icon
    shiftCount = true,     -- the movable Shifting Power icon with shifts left before OOM
    shiftSize = 36,        -- its size
}

local db
local overriding = false -- our values are in the Nameplates profile right now

local function InitDB()
    SkritchsPostCharDB = type(SkritchsPostCharDB) == "table" and SkritchsPostCharDB or {}
    db = SkritchsPostCharDB
    db.bearGap = nil -- 1.0.0 name of bearTank
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = v end
    end
    -- A saved restore point means the last session ended in bear.
    overriding = type(db.saved) == "table"
end

-- The EllesmereUI Nameplates module and its live profile, or nil.
local function Nameplates()
    local reg = EllesmereUI._ModuleNS
    local np = type(reg) == "table" and reg.EllesmereUINameplates
    if type(np) ~= "table" or type(np.RefreshThreatPct) ~= "function" then return nil end
    -- NP_GetProfile is the very table the threat text reads; db.profile is
    -- what EUI's options page edits (the same table once Nameplates is set up).
    local profile = type(np.NP_GetProfile) == "function" and np.NP_GetProfile()
    if type(profile) ~= "table" then profile = type(np.db) == "table" and np.db.profile end
    if type(profile) ~= "table" then return nil end
    return np, profile
end

local function InBear()
    local form = GetShapeshiftFormID()
    return form ~= nil and BEAR_FORMS[form] == true
end

-------------------------------------------------------------------------------
--  The target-plate painter
-------------------------------------------------------------------------------
-- The group's own tokens, the same set EUI's Threat Gap scans: raidN and
-- raidpetN in a raid, else pet, partyN and partypetN.
local RAID, RAIDPET, PARTY, PARTYPET = {}, {}, {}, {}
for i = 1, 40 do RAID[i] = "raid" .. i; RAIDPET[i] = "raidpet" .. i end
for i = 1, 4 do PARTY[i] = "party" .. i; PARTYPET[i] = "partypet" .. i end

-- Raw threat of one unit on the target. Returns ok=false on a secret read.
local function ThreatOf(unit, best)
    if not UnitExists(unit) then return true, best end
    local me = UnitIsUnit(unit, "player")
    if issecret(me) then return false end
    if me then return true, best end
    local _, _, _, _, r = UnitDetailedThreatSituation(unit, "target")
    if issecret(r) then return false end
    if type(r) == "number" and r > best then best = r end
    return true, best
end

-- Highest raw threat on the target among everyone but you, or nil when a
-- value reads secret.
local function RunnerUpThreat()
    local best, ok = 0, true
    local function Check(unit)
        if ok then ok, best = ThreatOf(unit, best) end
    end
    if IsInRaid() then
        for i = 1, math.min(GetNumGroupMembers(), 40) do
            Check(RAID[i]); Check(RAIDPET[i])
        end
    else
        Check("pet")
        for i = 1, math.min(math.max(GetNumGroupMembers() - 1, 0), 4) do
            Check(PARTY[i]); Check(PARTYPET[i])
        end
    end
    return ok and best or nil
end

-- Stands in for ns.NP_PaintThreatGap while in bear. True when it painted;
-- false hands the plate back to EUI's plain threat %.
local function PaintTankThreat(fs)
    local isTanking, status, _, _, raw = UnitDetailedThreatSituation("player", "target")
    if issecret(isTanking) or issecret(status) or issecret(raw) then return false end
    if isTanking ~= true or type(raw) ~= "number" or raw <= 0 then return false end
    local other = RunnerUpThreat()
    if not other then return false end
    local pct = other * 100 / raw
    -- EUI's own paint gives the text your Nameplates threat colors; the
    -- text is then replaced with the tank readout.
    local _, profile = Nameplates()
    if EllesmereUI.PaintThreatPct then
        EllesmereUI.PaintThreatPct(fs, pct, status, isTanking, profile and profile.threatPctColorByThreat)
    end
    fs:SetFormattedText(">ME< (%.0f%%)", pct)
    return true
end

local euiPainter -- EUI's own NP_PaintThreatGap while ours is installed

local function InstallPainter(np)
    if np.NP_PaintThreatGap == PaintTankThreat then return false end
    if type(np.NP_PaintThreatGap) ~= "function" then return false end
    euiPainter = np.NP_PaintThreatGap
    np.NP_PaintThreatGap = PaintTankThreat
    return true
end

local function RemovePainter(np)
    if np.NP_PaintThreatGap ~= PaintTankThreat then return false end
    np.NP_PaintThreatGap = euiPainter
    euiPainter = nil
    return true
end

-------------------------------------------------------------------------------
--  Switching on bear
-------------------------------------------------------------------------------
-- Puts the Nameplates threat text where it should be for the current form
-- and settings. Safe to call any time, combat included: it only changes
-- settings values and repaints font strings.
function DT.Apply()
    if not db then return end
    local np, profile = Nameplates()
    if not np then return end

    if db.bearTank and InBear() then
        if not overriding then
            db.saved = { mode = profile.threatPctMode, enabled = profile.threatPctEnabled }
            overriding = true
        end
        local changed = InstallPainter(np)
        if profile.threatPctMode ~= "gap" then
            profile.threatPctMode = "gap"
            changed = true
        end
        if db.bearShowText and profile.threatPctEnabled ~= true then
            profile.threatPctEnabled = true
            changed = true
        elseif not db.bearShowText and type(db.saved) == "table"
           and profile.threatPctEnabled ~= db.saved.enabled then
            -- "Turn on threat text" was just switched off while in bear.
            profile.threatPctEnabled = db.saved.enabled
            changed = true
        end
        if changed then pcall(np.RefreshThreatPct) end
    else
        local changed = RemovePainter(np)
        if overriding then
            local saved = db.saved
            if type(saved) == "table" then
                profile.threatPctMode = saved.mode
                profile.threatPctEnabled = saved.enabled
            end
            db.saved = nil
            overriding = false
            changed = true
        end
        if changed then pcall(np.RefreshThreatPct) end
    end
end

-------------------------------------------------------------------------------
--  Unsafe shift: warning on the Innervate and Rebirth Cooldown Manager icons
--
--  Casting Innervate or Rebirth from an animal form drops you to caster.
--  The shift is unsafe when either:
--    * you are in Bear or Dire Bear Form and tanking something
--      (UnitThreatSituation status 2 or 3), or
--    * your mana is below that spell's cost plus the cost of shifting back
--      into the form you are in now.
--  While it is unsafe, the spell's icon on EllesmereUI's Cooldown Manager
--  gets an animated red dashed border and an UNSAFE label. Each spell has
--  its own toggle and its own cost (your highest known rank).
--
--  How: after every placement pass the CDM calls ns.ReapplyOverrideRanges
--  (EUI_CDM_HookReanchor.lua); a hooksecurefunc on it finds the icons whose
--  frame cache (ns._ecmeFC) says Innervate. The border is our own frame
--  parented to the icon, so EUI's styling never touches it. Like the bear
--  feature, every internal access is guarded.
--
--  A secret threat or mana read counts as "safe" for that check: no warning
--  rather than a guess.
-------------------------------------------------------------------------------
-- The spells warned on: base spell ID (any rank matches by name) and the
-- setting that switches each one.
local WARN_SPELLS = {
    { key = "innervate", id = 29166, opt = "innervateWarn" },
    { key = "rebirth",   id = 20484, opt = "rebirthWarn" },
}
local MANA = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
-- Forms these spells shift you out of: Cat, Travel, Aquatic, Bear, Dire Bear,
-- Flight, Swift Flight. Caster, Moonkin and Tree are left alone.
local SHIFT_FORMS = { [1] = true, [3] = true, [4] = true, [5] = true, [8] = true, [27] = true, [29] = true }

local DASH_THICK = 2   -- px
local DASH_PERIOD = 10 -- px of dash + gap
local DASH_FILL = 0.6  -- share of the period that is dash
local DASH_SPEED = 18  -- px per second, clockwise

local CDM                                      -- the CDM module ns once hooked
local overlays = setmetatable({}, { __mode = "k" }) -- [icon] = our border frame
local warnIcons = {}                           -- [icon] = warn spell entry, this pass
local seen = {}
local warnOf = {}                              -- [spellID] = warn spell entry or false, cached
local unsafe = {}                              -- [warn key] = true while that cast is unsafe
local costBack = 0                             -- shifting back; nil = secret read

-- Names are read once at load, so any rank matches.
local function ResolveWarnSpells()
    for _, w in ipairs(WARN_SPELLS) do
        w.name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(w.id)
        if issecret(w.name) then w.name = nil end
    end
end

-- The warn spell entry an icon's spell is, or false.
local function WarnSpellOf(sid)
    if type(sid) ~= "number" or issecret(sid) or sid <= 0 then return false end
    local v = warnOf[sid]
    if v == nil then
        v = false
        local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(sid)
        if issecret(name) then name = nil end
        for _, w in ipairs(WARN_SPELLS) do
            if sid == w.id or (name and name == w.name) then v = w; break end
        end
        warnOf[sid] = v
    end
    return v
end

-- True when this warn spell's toggle is on.
local function WarnOn(w)
    return w and db and db[w.opt] and true or false
end

-- The spell's mana cost: 0 when it has none, nil when the read is secret.
local function ManaCost(spellID)
    if not spellID or issecret(spellID) or not (C_Spell and C_Spell.GetSpellPowerCost) then return 0 end
    local costs = C_Spell.GetSpellPowerCost(spellID)
    if type(costs) ~= "table" then return 0 end
    for i = 1, #costs do
        local c = costs[i]
        if issecret(c.type) or issecret(c.cost) then return nil end
        if c.type == MANA then return type(c.cost) == "number" and c.cost or 0 end
    end
    return 0
end

-- GetSpellPowerCost allocates, so costs are read on form and spell changes
-- rather than on every mana tick.
local function ReadCosts()
    for _, w in ipairs(WARN_SPELLS) do
        -- Your highest known rank is what a cast uses; the name finds it.
        local info = w.name and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(w.name)
        local sid = info and not issecret(info.spellID) and info.spellID or w.id
        w.cost = ManaCost(sid)
    end
    costBack = 0
    local idx = GetShapeshiftForm()
    if idx and idx > 0 then
        local _, _, _, formSpell = GetShapeshiftFormInfo(idx)
        costBack = ManaCost(formSpell)
    end
end

-------------------------------------------------------------------------------
--  Secret mana. In an animal form WoW Forever hands addons your mana as a
--  secret value: Lua can't compare it or do arithmetic on it. Two client
--  helpers work on it without Lua ever reading the number:
--    * a step curve maps mana to 1 below a threshold and 0 at or above it;
--      the result goes straight to SetAlpha, so the border (or the red copy
--      of a count) fades in by itself when mana drops under the line;
--    * AbbreviateNumbers with one band whose divisor is a spell's cost and
--      no decimals writes floor(mana / cost) as text (EUI's unit frames
--      format secret values the same way).
--  Every call is protected: a client that refuses one leaves that piece off
--  rather than erroring. /skritch debug says which pieces work.
-------------------------------------------------------------------------------
local curves = {}    -- ["b"/"a" .. threshold] = step curve
local divCfg = {}    -- [cost] = AbbreviateNumbers config dividing by it
local secretOK = { alpha = nil, count = nil } -- last result of each helper

-- A step curve: `below` under x, `above` from x on.
local function StepCurve(x, below, above)
    local key = (below == 1 and "b" or "a") .. x
    local c = curves[key]
    if c == nil then
        c = false
        if C_CurveUtil and C_CurveUtil.CreateCurve and Enum.LuaCurveType then
            local ok, made = pcall(function()
                local k = C_CurveUtil.CreateCurve()
                k:SetType(Enum.LuaCurveType.Step)
                k:AddPoint(0, below)
                k:AddPoint(x, above)
                return k
            end)
            if ok then c = made end
        end
        curves[key] = c
    end
    return c or nil
end

-- 1 while mana is under `threshold`, else 0 (pass `invert` for the other
-- way round). Possibly secret: hand it only to SetAlpha. nil when the
-- client won't do it.
local function ManaAlpha(threshold, invert)
    local curve = StepCurve(threshold, invert and 0 or 1, invert and 1 or 0)
    if not curve then secretOK.alpha = false; return nil end
    local mana = UnitPower("player", MANA)
    local ok, v = pcall(curve.Evaluate, curve, mana)
    secretOK.alpha = ok and v ~= nil
    if ok then return v end
    return nil
end

-- floor(mana / cost) as text, mana secret or not. nil when refused.
local function CountText(mana, cost)
    if not AbbreviateNumbers then secretOK.count = false; return nil end
    local cfg = divCfg[cost]
    if not cfg then
        cfg = { breakpointData = { { breakpoint = 0, abbreviation = "", significandDivisor = cost,
            fractionDivisor = 1, abbreviationIsGlobal = false } } }
        divCfg[cost] = cfg
    end
    local ok, txt = pcall(AbbreviateNumbers, mana, cfg)
    secretOK.count = ok and txt ~= nil
    if ok then return txt end
    return nil
end

-- SetAlpha with a possibly secret value; `fallback` when the client
-- refuses it (0 for a warning, so a refusal never shows a false one).
local function SafeAlpha(frame, a, fallback)
    if not pcall(frame.SetAlpha, frame, a) then frame:SetAlpha(fallback) end
end

-- Fills out[key] for each warn spell (false when switched off). True when
-- any of them changed. A state is true (unsafe), false, or "mana": your
-- mana is secret, so the border shows and its alpha follows mana through
-- ManaAlpha.
local function ShiftUnsafe(out)
    local form = GetShapeshiftFormID()
    local shifting = form and SHIFT_FORMS[form]
    local tanking = false
    local mana
    if shifting then
        if BEAR_FORMS[form] then
            local status = UnitThreatSituation("player")
            tanking = not issecret(status) and type(status) == "number" and status >= 2
        end
        if not tanking and costBack then
            mana = UnitPower("player", MANA)
            if issecret(mana) then mana = "secret"
            elseif type(mana) ~= "number" then mana = nil end
        end
    end
    local changed = false
    for _, w in ipairs(WARN_SPELLS) do
        local now = false
        if shifting and WarnOn(w) then
            if tanking then
                now = true
            elseif mana == "secret" then
                now = w.cost ~= nil and "mana" or false
            elseif mana ~= nil and w.cost ~= nil then
                now = mana < w.cost + costBack
            end
        end
        if (out[w.key] or false) ~= now then
            out[w.key] = now
            changed = true
        end
    end
    return changed
end

-- Marching ants with no per-frame Lua. Each edge is a clipping frame
-- holding a strip of evenly spaced dashes one period longer than the edge
-- at each end; a looping Translation animation (run by the client, not by
-- Lua) slides the strip one period clockwise, and since the pattern repeats
-- every period the loop restart is invisible. Lua only lays the dashes out
-- when the icon's size changes.
local EDGES = {
    -- clip anchor, horizontal, animation offset per period (clockwise)
    { "TOPLEFT", true, 1, 0 },      -- top: moves right
    { "TOPRIGHT", false, 0, -1 },   -- right: moves down
    { "BOTTOMLEFT", true, -1, 0 },  -- bottom: moves left
    { "TOPLEFT", false, 0, 1 },     -- left: moves up
}
local DASH_MIN_PERIOD = 6 -- small icons get shorter dashes so a 16px edge still shows a few

-- UNSAFE in the largest size from 9pt down to 6pt that fits the icon's
-- width; an icon too narrow for that gets a red "!" in its corner instead.
local function FitLabel(ov, w, h)
    local label = ov.label
    label:ClearAllPoints()
    label:SetText("UNSAFE")
    for size = 9, 6, -1 do
        label:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
        if label:GetStringWidth() <= w - 2 then
            label:SetPoint("TOP", ov, "TOP", 0, -DASH_THICK - 1)
            return
        end
    end
    label:SetFont(STANDARD_TEXT_FONT, math.max(8, math.min(14, math.floor(h * 0.6))), "OUTLINE")
    label:SetText("!")
    label:SetPoint("TOPLEFT", ov, "TOPLEFT", DASH_THICK + 1, -DASH_THICK)
end

local function LayoutDashes(ov)
    local w, h = ov:GetSize()
    if not (w and h and w > 0 and h > 0) then return end
    if ov.laidW == w and ov.laidH == h then return end
    ov.laidW, ov.laidH = w, h
    FitLabel(ov, w, h)
    local period = math.max(DASH_MIN_PERIOD, math.min(DASH_PERIOD, math.floor(math.min(w, h) * 0.5)))
    local dashLen = period * DASH_FILL
    for e, spec in ipairs(EDGES) do
        local edge = ov.edges[e]
        local horiz = spec[2]
        local len = horiz and w or h
        if horiz then edge.clip:SetSize(w, DASH_THICK) else edge.clip:SetSize(DASH_THICK, h) end
        local stripLen = len + 2 * period
        local strip = edge.strip
        strip:ClearAllPoints()
        if horiz then
            strip:SetSize(stripLen, DASH_THICK)
            strip:SetPoint("LEFT", edge.clip, "LEFT", -period, 0)
        else
            strip:SetSize(DASH_THICK, stripLen)
            strip:SetPoint("TOP", edge.clip, "TOP", 0, period)
        end
        local count = math.ceil(stripLen / period)
        for i = 1, count do
            local t = edge.dashes[i]
            if not t then
                t = strip:CreateTexture(nil, "OVERLAY")
                t:SetColorTexture(1, 0.12, 0.12, 1)
                edge.dashes[i] = t
            end
            t:ClearAllPoints()
            local off = (i - 1) * period
            if horiz then
                t:SetSize(dashLen, DASH_THICK)
                t:SetPoint("LEFT", strip, "LEFT", off, 0)
            else
                t:SetSize(DASH_THICK, dashLen)
                t:SetPoint("TOP", strip, "TOP", 0, -off)
            end
            t:Show()
        end
        for i = count + 1, #edge.dashes do edge.dashes[i]:Hide() end
        -- The slide is one period, so the loop stays seamless at any size.
        if edge.period ~= period then
            edge.period = period
            local playing = edge.ag:IsPlaying()
            if playing then edge.ag:Stop() end
            edge.move:SetOffset(spec[3] * period, spec[4] * period)
            edge.move:SetDuration(period / DASH_SPEED)
            if playing then edge.ag:Play() end
        end
    end
end

local function Overlay(icon)
    local ov = overlays[icon]
    if not ov then
        ov = CreateFrame("Frame", nil, icon)
        ov:SetAllPoints(icon)
        ov:EnableMouse(false)
        ov.edges = {}
        for e, spec in ipairs(EDGES) do
            local clip = CreateFrame("Frame", nil, ov)
            clip:SetPoint(spec[1], ov, spec[1], 0, 0)
            clip:SetClipsChildren(true)
            local strip = CreateFrame("Frame", nil, clip)
            local ag = strip:CreateAnimationGroup()
            local move = ag:CreateAnimation("Translation")
            ag:SetLooping("REPEAT")
            ov.edges[e] = { clip = clip, strip = strip, ag = ag, move = move, dashes = {} }
        end
        local label = ov:CreateFontString(nil, "OVERLAY")
        label:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
        label:SetTextColor(1, 0.2, 0.2)
        ov.label = label -- text, size and spot are set by FitLabel
        -- The animations run only while the border shows.
        ov:SetScript("OnShow", function(self)
            LayoutDashes(self)
            for _, edge in ipairs(self.edges) do edge.ag:Play() end
        end)
        ov:SetScript("OnHide", function(self)
            for _, edge in ipairs(self.edges) do edge.ag:Stop() end
        end)
        ov:SetScript("OnSizeChanged", LayoutDashes)
        ov:Hide()
        overlays[icon] = ov
    end
    -- Above the icon's swipe and text; the reparent can move the icon's level.
    local level = icon:GetFrameLevel() + 20
    ov:SetFrameLevel(level)
    -- Set the dash frames' levels too, so they are never left under the
    -- icon's own cooldown, border and glow layers.
    for _, edge in ipairs(ov.edges) do
        edge.clip:SetFrameLevel(level + 1)
        edge.strip:SetFrameLevel(level + 2)
    end
    return ov
end

-- Shows or hides the border on each warned icon from the current state.
local previewing = false -- Preview Warning: every warned icon shows, for a few seconds

function DT.RefreshInnervate()
    local fcs = CDM and CDM._ecmeFC
    for icon, ov in pairs(overlays) do
        -- A pooled frame can take another spell between placement passes.
        local w = warnIcons[icon]
        local fc = w and fcs and fcs[icon]
        local state = w and unsafe[w.key]
        if fc and WarnSpellOf(fc.spellID) == w and WarnOn(w) and (state or previewing) then
            ov.label:SetShown(db.innervateLabel and true or false)
            if state == "mana" and not previewing then
                local a = ManaAlpha(w.cost + (costBack or 0))
                if a == nil then
                    ov:Hide() -- the client won't map secret mana: no guess
                else
                    SafeAlpha(ov, a, 0)
                    ov:Show()
                end
            else
                ov:SetAlpha(1)
                ov:Show()
            end
        else
            ov:Hide()
        end
    end
end

-------------------------------------------------------------------------------
--  Shift Count: a movable Shifting Power icon with the shifts you have left
--
--  One frame of its own (moved in EllesmereUI's Unlock Mode as "Shift Count"
--  under Skritch's Post): Shifting Power's icon, and in its lower right
--  how many more shifts your mana allows: floor(mana / the cost of a shift),
--  red at 0. Bear, Dire Bear, Cat and Shifting Power (a WoW Forever spell,
--  found by name) all cost the same; Travel is the outlier and isn't
--  counted. It always shows while the setting is on.
--
--  Secret mana (any animal form): the count is written by CountText and its
--  red/blue swap follows ManaAlpha, so Lua never reads the number.
--  CPU: one frame, repainted on mana changes; nothing scans any buttons.
-------------------------------------------------------------------------------
local SHIFTING_POWER = "Shifting Power"
local spID, spCost       -- your Shifting Power and its mana cost (nil: unknown / free)
local countFrame

-- Bear, Dire Bear, Cat and Shifting Power all cost the same mana (Travel is
-- the outlier, and isn't counted), so the first of them you know gives the
-- cost of a shift.
local SHIFT_COUNT_ICON = 538514 -- the Shift Count frame's icon (a fixed file ID)
local SHIFT_COST_FROM = { 9634, 5487, 768 } -- Dire Bear, Bear, Cat Form

local function Learned(id)
    return IsPlayerSpell(id)
        or (C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(id)) or false
end

local function ResolveShiftingPower()
    spID, spCost = nil, nil
    local info = C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(SHIFTING_POWER)
    local id = info and info.spellID
    if type(id) == "number" and not issecret(id) and Learned(id) then spID = id end
    local from = spID
    if not from then
        for _, f in ipairs(SHIFT_COST_FROM) do
            if Learned(f) then from = f break end
        end
    end
    local cost = from and ManaCost(from)
    spCost = (cost and cost > 0) and cost or nil
end

local function CountSize()
    return (db and db.shiftSize) or DEFAULTS.shiftSize
end

local function ApplyShiftPos()
    if not countFrame then return end
    local p = db and db.shiftPos
    countFrame:ClearAllPoints()
    if p and p.point then
        countFrame:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
    else
        countFrame:SetPoint("CENTER", UIParent, "CENTER", 0, -160)
    end
end

-- Sizes the frame and its count text from the Icon Size setting.
local function LayoutCount()
    local sz = CountSize()
    countFrame:SetSize(sz, sz)
    local font = math.max(8, math.floor(sz * 0.45 + 0.5))
    local inset = sz < 28 and 1 or 2
    for _, t in ipairs({ countFrame.count, countFrame.red }) do
        t:SetFont(STANDARD_TEXT_FONT, font, "OUTLINE")
        t:ClearAllPoints()
        t:SetPoint("BOTTOMRIGHT", countFrame, "BOTTOMRIGHT", -inset, inset)
    end
end

local function CreateCountFrame()
    local f = CreateFrame("Frame", "SkritchsPostShiftCount", UIParent)
    f:SetFrameStrata("MEDIUM")
    f:EnableMouse(false)
    local tex = f:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints()
    tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    f.tex = tex
    local PP = EllesmereUI.PP
    if PP and PP.CreateBorder then PP.CreateBorder(f, 0, 0, 0, 1, 1, "OVERLAY", 7) end
    f.count = f:CreateFontString(nil, "OVERLAY")
    f.count:SetTextColor(0.45, 0.75, 1)
    f.red = f:CreateFontString(nil, "OVERLAY")
    f.red:SetTextColor(1, 0.2, 0.2)
    f.red:Hide()
    countFrame = f
    LayoutCount()
    ApplyShiftPos()
    f:Show()
    EllesmereUI.SetElementVisibility(f, false)

    if EllesmereUI.RegisterUnlockElements and EllesmereUI.MakeUnlockElement then
        EllesmereUI:RegisterUnlockElements({
            EllesmereUI.MakeUnlockElement({
                key = "SkritchsPost_ShiftCount",
                label = "Shift Count",
                group = "Skritch's Post",
                order = 651,
                noResize = true, -- size comes from the Icon Size slider
                getFrame = function() return countFrame end,
                getSize = function()
                    local sz = CountSize()
                    return sz, sz
                end,
                savePos = function(_, point, relPoint, x, y)
                    db.shiftPos = { point = point, relPoint = relPoint, x = x, y = y }
                    ApplyShiftPos()
                end,
                loadPos = function() return db.shiftPos end,
                clearPos = function() db.shiftPos = nil end,
                applyPos = ApplyShiftPos,
            }),
        }, ADDON)
    end
end

-- Shows the frame while it is switched on and you know Shifting Power, and
-- writes the count. A plain mana value that didn't move skips the repaint.
local lastMana
function DT.UpdateCounts(force)
    local f = countFrame
    if not f then return end
    if not (db and db.shiftCount) then
        EllesmereUI.SetElementVisibility(f, false)
        lastMana = nil
        return
    end
    if force then
        f.tex:SetTexture(SHIFT_COUNT_ICON)
    end
    EllesmereUI.SetElementVisibility(f, true)
    if not spCost then
        -- No form learned yet, or its cost can't be read: the icon alone.
        f.count:Hide(); f.red:Hide()
        return
    end
    local mana = UnitPower("player", MANA)
    if not issecret(mana) then
        if type(mana) ~= "number" then f.count:Hide(); f.red:Hide(); return end
        if not force and mana == lastMana then return end
        lastMana = mana
        local n = math.floor(mana / spCost)
        f.count:SetText(n); f.red:SetText(n)
        f.count:SetAlpha(1); f.red:SetAlpha(1)
        f.count:SetShown(n > 0)
        f.red:SetShown(n == 0)
        return
    end
    lastMana = nil
    local txt = CountText(mana, spCost)
    if txt == nil then f.count:Hide(); f.red:Hide(); return end
    f.count:SetText(txt); f.red:SetText(txt)
    -- Red under one cast's worth of mana, blue from there on.
    local redA, blueA = ManaAlpha(spCost), ManaAlpha(spCost, true)
    f.count:Show()
    if redA == nil or blueA == nil then
        f.count:SetAlpha(1)
        f.red:Hide()
    else
        SafeAlpha(f.count, blueA, 1)
        SafeAlpha(f.red, redA, 0)
        f.red:Show()
    end
end

-- After every CDM placement pass: find the icons that show Innervate and
-- Rebirth now.
local function SyncInnervateIcons()
    local lists, fcs = CDM and CDM.cdmBarIcons, CDM and CDM._ecmeFC
    if type(lists) ~= "table" or type(fcs) ~= "table" then return end
    wipe(seen)
    for _, list in pairs(lists) do
        if type(list) == "table" then
            for i = 1, #list do
                local icon = list[i]
                local fc = icon and fcs[icon]
                local w = fc and WarnSpellOf(fc.spellID)
                if w and WarnOn(w) then
                    seen[icon] = w
                    Overlay(icon)
                end
            end
        end
    end
    wipe(warnIcons)
    for icon, w in pairs(seen) do warnIcons[icon] = w end
    DT.RefreshInnervate()
end
DT.SyncCDM = SyncInnervateIcons

local function UpdateUnsafe(manaTick)
    -- Switched off: no threat or mana reads at all.
    local changed = ShiftUnsafe(unsafe)
    if not changed and manaTick then
        -- Secret mana: the borders' alpha follows each mana change.
        for _, w in ipairs(WARN_SPELLS) do
            if unsafe[w.key] == "mana" then changed = true; break end
        end
    end
    if changed then DT.RefreshInnervate() end
end

local function Say(msg) print("|cffffd100Skritch's Post:|r " .. msg) end

-- Preview Warning: the border on every Innervate and Rebirth icon for 5
-- seconds, whatever your form or mana, to check the look and placement.
function DT.PreviewWarning()
    if not CDM then
        Say("couldn't reach the EllesmereUI Cooldown Manager, so there is nothing to draw on.")
        return
    end
    SyncInnervateIcons()
    local n = 0
    for _ in pairs(warnIcons) do n = n + 1 end
    if n == 0 then
        Say("no Innervate or Rebirth icon is on a Cooldown Manager bar (or both warnings are off).")
        return
    end
    previewing = true
    DT.RefreshInnervate()
    Say(("showing the warning on %d icon(s) for 5 seconds."):format(n))
    C_Timer.After(5, function()
        previewing = false
        DT.RefreshInnervate()
    end)
end

-- /skritch debug: every input the warning decides on.
function DT.Debug()
    SyncInnervateIcons()
    Say("unsafe shift warning state:")
    print("  Cooldown Manager hooked: " .. tostring(CDM ~= nil))
    local per = {}
    for _, w in pairs(warnIcons) do per[w.key] = (per[w.key] or 0) + 1 end
    for _, w in ipairs(WARN_SPELLS) do
        print(("  %s: setting %s, icons found %d, cost %s, unsafe now %s"):format(
            w.name or w.key, tostring(WarnOn(w)), per[w.key] or 0,
            tostring(w.cost), tostring(unsafe[w.key] or false)))
    end
    local form = GetShapeshiftFormID()
    print(("  form ID %s (%s)"):format(tostring(form),
        (form and SHIFT_FORMS[form]) and "an animal form: warnings can show"
        or "not an animal form: no warning"))
    local status = UnitThreatSituation("player")
    print("  threat status " .. (issecret(status) and "secret" or tostring(status))
        .. " (2 or 3 in bear = tanking)")
    local mana = UnitPower("player", MANA)
    print(("  mana %s, shift back costs %s"):format(issecret(mana) and "secret" or tostring(mana), tostring(costBack)))
    print(("  Shift Count: setting %s, Shifting Power %s, cost of a shift %s"):format(
        tostring(db and db.shiftCount), spID and ("known (" .. spID .. ")") or "not found in your spellbook",
        tostring(spCost)))
    if issecret(mana) then
        ManaAlpha(1000)
        CountText(mana, 100)
        print(("  secret mana: border fade %s, shift count text %s"):format(
            secretOK.alpha and "works" or "refused by the client",
            secretOK.count and "works" or "refused by the client"))
    end
end

local function HookCDM()
    if CDM then return end
    local reg = EllesmereUI._ModuleNS
    local cdm = type(reg) == "table" and reg.EllesmereUICooldownManager
    if type(cdm) ~= "table" or type(cdm.cdmBarIcons) ~= "table" or type(cdm._ecmeFC) ~= "table" then return end
    -- Each of these runs once at the end of every placement pass.
    for _, name in ipairs({ "ReapplyOverrideRanges", "CDM_CdBuffStacksPlaced", "CDM_LinkedAuraPlaced" }) do
        if type(cdm[name]) == "function" then
            hooksecurefunc(cdm, name, SyncInnervateIcons)
            CDM = cdm
            SyncInnervateIcons()
            return
        end
    end
end

-------------------------------------------------------------------------------
--  Events
-------------------------------------------------------------------------------
local function EventValid(event)
    return not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid(event)
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
if EventValid("UPDATE_SHAPESHIFT_FORM") then events:RegisterEvent("UPDATE_SHAPESHIFT_FORM") end
for _, e in ipairs({ "SPELLS_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED" }) do
    if EventValid(e) then events:RegisterEvent(e) end
end
if EventValid("UNIT_POWER_UPDATE") then events:RegisterUnitEvent("UNIT_POWER_UPDATE", "player") end
if EventValid("UNIT_MAXPOWER") then events:RegisterUnitEvent("UNIT_MAXPOWER", "player") end
if EventValid("UNIT_THREAT_SITUATION_UPDATE") then
    events:RegisterUnitEvent("UNIT_THREAT_SITUATION_UPDATE", "player")
end
events:RegisterEvent("PLAYER_LOGIN")
if EventValid("LEARNED_SPELL_IN_SKILL_LINE") then events:RegisterEvent("LEARNED_SPELL_IN_SKILL_LINE") end

local lastBear, lastForm
events:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON then
            InitDB()
            ResolveWarnSpells()
            HookCDM()
        end
        return
    elseif event == "PLAYER_LOGIN" then
        CreateCountFrame()
        ResolveShiftingPower()
        DT.UpdateCounts(true)
        return
    end

    -- Mana ticks are frequent: the warning check runs only while a warning
    -- could show; the count repaints one frame.
    if event == "UNIT_POWER_UPDATE" or event == "UNIT_MAXPOWER" then
        if arg2 == nil or arg2 == "MANA" then
            if next(warnIcons) then UpdateUnsafe(true) end
            if db and db.shiftCount then DT.UpdateCounts() end
        end
        return
    elseif event == "PLAYER_REGEN_ENABLED" then
        UpdateUnsafe()
        return
    elseif event == "UNIT_THREAT_SITUATION_UPDATE" or event == "PLAYER_REGEN_DISABLED" then
        UpdateUnsafe()
        return
    elseif event == "SPELLS_CHANGED" or event == "PLAYER_LEVEL_UP" or event == "LEARNED_SPELL_IN_SKILL_LINE" then
        wipe(warnOf)
        ReadCosts()
        ResolveShiftingPower()
        UpdateUnsafe()
        if CDM then SyncInnervateIcons() end
        DT.UpdateCounts(true)
        return
    end
    -- PLAYER_ENTERING_WORLD and UPDATE_SHAPESHIFT_FORM
    -- UPDATE_SHAPESHIFT_FORM fires for more than form changes: the costs
    -- and the scan only redo when the form did change.
    local form = GetShapeshiftFormID() or 0
    local formChanged = form ~= lastForm
    lastForm = form
    HookCDM()
    if formChanged or event == "PLAYER_ENTERING_WORLD" then ReadCosts() end
    UpdateUnsafe()
    if event == "PLAYER_ENTERING_WORLD" or formChanged then
        DT.UpdateCounts(true)
    end

    if event == "UPDATE_SHAPESHIFT_FORM" then
        -- Fires for more than form changes; act only when bear flips.
        local bear = InBear()
        if bear == lastBear then return end
        lastBear = bear
    else
        lastBear = InBear()
    end
    DT.Apply()
end)

-------------------------------------------------------------------------------
--  EllesmereUI options page
-------------------------------------------------------------------------------
local function BuildPage(_, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset
    local _, h

    _, h = W:SectionHeader(parent, "BEAR FORM", y); y = y - h

    _, h = W:Toggle(parent, "Tank Threat in Bear Form", y,
        function() return db and db.bearTank end,
        function(v) db.bearTank = v and true or false; DT.Apply() end,
        "While you are in Bear or Dire Bear Form and hold aggro, your target's "
        .. "nameplate reads >ME< (78%): the next highest threat on the table as "
        .. "a percent of yours. Without aggro it shows your own threat % as usual. "
        .. "Bear form counts as tanking whatever your group role is."); y = y - h

    _, h = W:Toggle(parent, "Turn On Threat Text in Bear Form", y,
        function() return db and db.bearShowText end,
        function(v) db.bearShowText = v and true or false; DT.Apply() end,
        "Shows the nameplate threat text while you are in bear form even when "
        .. "you have it switched off in the Nameplates settings."); y = y - h

    return math.abs(y)
end

local function BuildInnervatePage(_, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset
    local _, h

    _, h = W:SectionHeader(parent, "UNSAFE SHIFT", y); y = y - h

    local function WarnToggle(label, opt, spell)
        _, h = W:Toggle(parent, label, y,
            function() return db and db[opt] end,
            function(v)
                db[opt] = v and true or false
                UpdateUnsafe()
                if DT.SyncCDM then DT.SyncCDM() end
                DT.RefreshInnervate()
            end,
            "Puts an animated red dashed border on the " .. spell .. " icon in the "
            .. "EllesmereUI Cooldown Manager when casting it would be an unsafe shift "
            .. "out of form: you are tanking something in Bear or Dire Bear Form, or "
            .. "your mana is below " .. spell .. "'s cost plus the cost of shifting "
            .. "back into your current form. Needs " .. spell .. " on a Cooldown "
            .. "Manager bar."); y = y - h
    end
    WarnToggle("Innervate Unsafe Shift Warning", "innervateWarn", "Innervate")
    WarnToggle("Rebirth Unsafe Shift Warning", "rebirthWarn", "Rebirth")

    _, h = W:Button(parent, "Preview Warning", y, function() DT.PreviewWarning() end); y = y - h

    _, h = W:Toggle(parent, "Show UNSAFE Label", y,
        function() return db and db.innervateLabel end,
        function(v) db.innervateLabel = v and true or false; DT.RefreshInnervate() end,
        "Also writes UNSAFE across the top of the warned icon while the border "
        .. "shows (a red ! on icons too small for the word)."); y = y - h

    return math.abs(y)
end

local function ApplyShiftCount()
    if countFrame then LayoutCount() end
    DT.UpdateCounts(true)
end

local function BuildShiftCountPage(_, parent, yOffset)
    local W = EllesmereUI.Widgets
    local y = yOffset
    local _, h

    _, h = W:SectionHeader(parent, "SHIFT COUNT", y); y = y - h

    _, h = W:Toggle(parent, "Show Shift Count", y,
        function() return db and db.shiftCount end,
        function(v) db.shiftCount = v and true or false; ApplyShiftCount() end,
        "A Shifting Power icon of its own with, in its lower right, how many "
        .. "more shifts into Bear, Cat or Shifting Power your mana allows (they "
        .. "all cost the same; Travel isn't counted). Red at 0. It always shows "
        .. "while this is on; move it in EllesmereUI's "
        .. "Unlock Mode under Skritch's Post. Works while WoW hides your mana "
        .. "from addons in an animal form."); y = y - h

    _, h = W:Slider(parent, "Icon Size", y, 16, 64, 1,
        function() return CountSize() end,
        function(v) db.shiftSize = math.floor(v + 0.5); ApplyShiftCount() end,
        "Size of the Shift Count icon."); y = y - h

    return math.abs(y)
end

-- Druid Things' reset: every druid setting back to its default.
local function ResetDruid()
    if not db then return end
    local keepPos = db.shiftPos
    for k, v in pairs(DEFAULTS) do db[k] = v end
    db.shiftPos = keepPos
    DT.Apply()
    UpdateUnsafe()
    DT.RefreshInnervate()
    ApplyShiftCount()
    local key = EllesmereUI.GetPluginModuleKey(ADDON, "Druid")
    if key and EllesmereUI.GetActiveModule and EllesmereUI:GetActiveModule() == key then
        EllesmereUI:RefreshPage(true)
    end
end

local PAGES = {
    ["Bear Form"] = BuildPage,
    ["Unsafe Shift"] = BuildInnervatePage,
    ["Shift Count"] = BuildShiftCountPage,
}

ns.AddModule({
    key = "Druid",
    title = "Druid Things",
    description = "Bear Form tank threat, the unsafe shift warning on Innervate and "
        .. "Rebirth, and casts left before OOM on form buttons.",
    pages = { "Bear Form", "Unsafe Shift", "Shift Count" },
    buildPage = function(page, parent, yOffset)
        local build = PAGES[page] or BuildPage
        return build(page, parent, yOffset)
    end,
    onReset = ResetDruid,
})

-- /skritch debug (Register.lua)
ns.DruidDebug = DT.Debug

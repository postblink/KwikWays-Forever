-- KwikMaps: live Hearthstone bind location, teleport cooldowns/reagents and travel-speed detection.
local addonName, Kwik = ...
local Tracker = {}
Kwik.Tracker = Tracker

local huge, max = math.huge, math.max
local C, IDS = Kwik.Constants, Kwik.IDs

local function Now() return (GetTime and GetTime()) or 0 end

-- Remaining seconds on a (start, duration) cooldown pair; the GCD is ignored.
local function Remaining(start, duration)
    if not start or not duration or start <= 0 or duration <= C.GCD_THRESHOLD then return 0 end
    return max(0, start + duration - Now())
end
Tracker.Remaining = Remaining

local function ItemCount(id)
    if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id) or 0 end
    if GetItemCount then return GetItemCount(id) or 0 end
    return 0
end

local function ItemCooldown(id)
    if C_Container and C_Container.GetItemCooldown then return C_Container.GetItemCooldown(id) end
    if GetItemCooldown then return GetItemCooldown(id) end
    return 0, 0
end

local function SpellCooldown(id)
    if C_Spell and C_Spell.GetSpellCooldown then
        local info = C_Spell.GetSpellCooldown(id)
        if type(info) == "table" then return info.startTime, info.duration end
    end
    if GetSpellCooldown then return GetSpellCooldown(id) end
    return 0, 0
end

local function KnowsSpell(id)
    if IsPlayerSpell and IsPlayerSpell(id) then return true end
    if IsSpellKnown and IsSpellKnown(id) then return true end
    return false
end
Tracker.KnowsSpell = KnowsSpell

-- Teleport sources this character can use, keyed by spell/item ID.
-- name, kind ("item"/"spell"), to (node id or "BIND"), reagent item ID (or nil)
function Tracker:Sources()
    local list = {}
    for _, t in ipairs(Kwik.Data.Teleports) do
        local usable
        if t.kind == "item" then
            usable = ItemCount(t.id) > 0
        else
            usable = KnowsSpell(t.id)
        end
        if usable then list[#list + 1] = t end
    end
    return list
end

-- Cost in seconds for a teleport/hearth edge: 10 when ready, remaining + 10 on cooldown,
-- math.huge when unknown/unowned or the reagent (Rune of Teleportation) is missing.
function Tracker:GetTeleportCost(spellOrItemID)
    local entry
    for _, t in ipairs(Kwik.Data.Teleports) do
        if t.id == spellOrItemID then entry = t break end
    end
    if not entry then return huge end
    local start, duration
    if entry.kind == "item" then
        if ItemCount(entry.id) <= 0 then return huge end
        start, duration = ItemCooldown(entry.id)
    else
        if not KnowsSpell(entry.id) then return huge end
        if entry.reagent and ItemCount(entry.reagent) <= 0 then return huge end
        start, duration = SpellCooldown(entry.id)
    end
    local remaining = Remaining(start, duration)
    return remaining + C.TELEPORT_BASE, remaining
end

function Tracker:GetBindLocation()
    return GetBindLocation and GetBindLocation() or nil
end

local function Norm(s)
    return s and s:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
end

-- Resolve GetBindLocation() (an inn subzone such as "Valley of Strength" or a town name such as
-- "Booty Bay") to a qualified inn or zone node, when one exists.
function Tracker:ResolveBindNode(bind)
    bind = Norm(bind or self:GetBindLocation())
    if bind == "" then return nil end
    local nodes = Kwik.Data.Nodes
    for _, n in ipairs(nodes) do
        if n.bind then
            for _, b in ipairs(n.bind) do
                if Norm(b) == bind then return n.id end
            end
        end
    end
    for _, n in ipairs(nodes) do
        if n.kind == "inn" and Norm(n.name) == bind .. " inn" then return n.id end
    end
    for _, n in ipairs(nodes) do
        if n.kind == "zone" and Norm(n.name) == bind then
            -- a zone-level bind: prefer an inn inside that zone
            for _, i in ipairs(nodes) do
                if i.kind == "inn" and i.m == n.m then return i.id end
            end
            return n.id
        end
    end
    for _, n in ipairs(nodes) do
        if n.kind == "inn" then
            for _, b in ipairs(n.bind) do
                local nb = Norm(b)
                if nb:find(bind, 1, true) or bind:find(nb, 1, true) then return n.id end
            end
        end
    end
    return nil
end

-- Riding skill rank from the skill-line list (Classic: "Riding", "Horse Riding", "Wolf Riding", ...).
local function RidingMultiplier()
    if not GetNumSkillLines or not GetSkillLineInfo then return 1 end
    local best = 1
    for i = 1, GetNumSkillLines() do
        local name, isHeader, _, rank = GetSkillLineInfo(i)
        if name and not isHeader and rank and name:find("Riding") then
            local mult = (rank >= 150 and Kwik.RidingSkill[150]) or (rank >= 75 and Kwik.RidingSkill[75]) or 1
            if mult > best then best = mult end
        end
    end
    return best
end

-- Highest overland travel multiplier available: settings override, live run speed (already mounted/shifted),
-- learned riding skill, Ghost Wolf, Travel Form, Aspect of the Cheetah.
function Tracker:GetSpeedMultiplier()
    local override = Kwik.db and Kwik.db.settings.speedOverride
    if type(override) == "number" and override > 0 then return override, "override" end
    local best, source = 1, "walk"
    if GetUnitSpeed then
        local _, runSpeed = GetUnitSpeed("player")
        if runSpeed and runSpeed > 0 then
            local live = runSpeed / C.RUN_SPEED
            if live > best then best, source = live, "current" end
        end
    end
    local riding = RidingMultiplier()
    if riding > best then best, source = riding, (riding >= 2 and "mount100" or "mount60") end
    local forms = {
        { IDS.GHOST_WOLF, C.SPEED.GHOST_WOLF, "ghostwolf" },
        { IDS.TRAVEL_FORM, C.SPEED.TRAVEL_FORM, "travelform" },
        { IDS.ASPECT_CHEETAH, C.SPEED.CHEETAH, "cheetah" },
    }
    for _, f in ipairs(forms) do
        if f[2] > best and KnowsSpell(f[1]) then best, source = f[2], f[3] end
    end
    return best, source
end

local SOURCE_LABEL = {
    walk = "On foot", current = "Current speed", override = "Manual override",
    mount60 = "60% mount", mount100 = "100% mount", ghostwolf = "Ghost Wolf",
    travelform = "Travel Form", cheetah = "Aspect of the Cheetah",
}
function Tracker:SpeedLabel(source) return SOURCE_LABEL[source] or source end

-- Human-readable status for /kw status
function Tracker:StatusLines()
    local lines = {}
    local bind = self:GetBindLocation()
    local node = self:ResolveBindNode(bind)
    lines[#lines + 1] = string.format("Hearth bind: %s%s", tostring(bind or "none"),
        node and (" -> " .. Kwik.Data.byId[node].name) or " (unmatched)")
    for _, t in ipairs(self:Sources()) do
        local cost, remaining = self:GetTeleportCost(t.id)
        local state
        if cost == huge then state = KWIK_RED .. "unavailable" .. KWIK_RESET
        elseif remaining and remaining > 0 then state = KWIK_TAN .. Kwik.FormatTime(remaining) .. " cooldown" .. KWIK_RESET
        else state = KWIK_GREEN .. "ready" .. KWIK_RESET end
        lines[#lines + 1] = string.format("%s: %s", t.name, state)
    end
    local mult, source = self:GetSpeedMultiplier()
    lines[#lines + 1] = string.format("Speed: x%.2f (%s)", mult, self:SpeedLabel(source))
    return lines
end

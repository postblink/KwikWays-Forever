-- KwikMaps: brand palette, travel constants, spell/item IDs and SavedVariables defaults.
local addonName, Kwik = ...

-- Exact Kwik brand colour tokens (shared with KwikFire / KwikHybrid; identical values, so re-assigning is safe)
KWIK_GOLD  = "|cFFFFD100"
KWIK_TAN   = "|cFFD2B48C"
KWIK_BROWN = "|cFF8B5A2B"
KWIK_GREEN = "|cFF00FF96"
KWIK_RED   = KWIK_RED or "|cFFFF4444"
KWIK_GRAY  = KWIK_GRAY or "|cFF888888"
KWIK_RESET = "|r"

Kwik.name = addonName
Kwik.Colors = {
    GOLD = KWIK_GOLD, TAN = KWIK_TAN, BROWN = KWIK_BROWN, GREEN = KWIK_GREEN,
    RED = KWIK_RED, GRAY = KWIK_GRAY, RESET = KWIK_RESET,
    RGB = {
        GOLD  = { 1.0, 0.82, 0.0 },
        TAN   = { 0.82, 0.71, 0.55 },
        BROWN = { 0.55, 0.35, 0.17 },
        GREEN = { 0.0, 1.0, 0.59 },
        PANEL = { 0.08, 0.06, 0.04 },
    },
}

Kwik.Constants = {
    TAG_PREFIX       = KWIK_GOLD .. "[KwikWays]" .. KWIK_RESET,
    ADDON_PREFIX     = "KWIKMAPS",
    PROTOCOL         = "KM1",

    -- Speeds (yards per second / multipliers of base run speed)
    RUN_SPEED        = 7.0,
    FLIGHT_SPEED     = 32.0,          -- fallback taxi speed when no recorded duration exists
    WALK_DETOUR      = 1.2,           -- straight-line yards x this = walked yards (roads, terrain)
    SPEED = {
        WALK      = 1.0,
        CHEETAH   = 1.3,
        GHOST_WOLF = 1.4,
        TRAVEL_FORM = 1.4,
        MOUNT_SLOW = 1.6,             -- 60% mount (riding 75)
        MOUNT_FAST = 2.0,             -- 100% mount (riding 150)
    },

    -- Teleport timing: 10 s cast + load screen, per spec
    TELEPORT_BASE    = 10,
    GCD_THRESHOLD    = 1.5,           -- cooldowns at or below this are the global cooldown, not a real lockout

    -- Graph construction
    HUB_LINKS        = 3,             -- virtual origin/destination link to this many nearest hubs
    ARRIVE_RADIUS    = 35,            -- yards: a leg counts as reached within this distance
    DOCK_RADIUS      = 60,            -- yards: transit observation radius around docks/towers
    MAX_FLIGHT_SAMPLE = 3600,
    MIN_FLIGHT_SAMPLE = 2,
}

Kwik.IDs = {
    HEARTHSTONE      = 6948,
    ASTRAL_RECALL    = 556,
    TELEPORT_MOONGLADE = 18960,
    RUNE_OF_TELEPORTATION = 17031,
    GHOST_WOLF       = 2645,
    TRAVEL_FORM      = 783,
    ASPECT_CHEETAH   = 5118,
    MAGE_TELEPORTS   = { 3561, 3562, 3563, 3565, 3566, 3567 },
}

-- Riding skill value -> speed multiplier (Classic: 75 = 60% mounts, 150 = 100% mounts)
Kwik.RidingSkill = { [75] = 1.6, [150] = 2.0 }

Kwik.Defaults = {
    version = 1,
    settings = {
        hud = true,
        minimap = true,
        polestarArrow = false,
        walkingPaths = false,
        observeNPCs = false,          -- local vendor/trainer window observations only
        hudCollapsed = false,
        hudPoint = { "TOP", "TOP", 0, -120 },
        speedOverride = nil,          -- number forces a multiplier; nil = detect

        panel = true,
    },
    TravelSurvey = {},                            -- local, firsthand directed journeys; never merged from a legacy addon
    Observations = {},                           -- bounded, local-only interaction positions
}

local function CopyDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            CopyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end
Kwik.CopyDefaults = CopyDefaults

local anchors = { TOP=true, BOTTOM=true, LEFT=true, RIGHT=true, CENTER=true,
    TOPLEFT=true, TOPRIGHT=true, BOTTOMLEFT=true, BOTTOMRIGHT=true }

local function ImportSettings(source, appearance, finite)
    local out = {}
    if type(source) ~= "table" then return out end
    for _, key in ipairs({"hud", "minimap", "minimapButton", "hudCollapsed", "polestarArrow",
        "walkingPaths", "observeNPCs", "panel"}) do
        if type(source[key]) == "boolean" then out[key] = source[key] end
    end
    local p = source.hudPoint
    if type(p) == "table" and anchors[p[1]] and anchors[p[2]] and finite(p[3]) and finite(p[4]) then
        out.hudPoint = {p[1], p[2], p[3], p[4]}
    end
    local speed = source.speedOverride
    if finite(speed) and speed >= 0.5 and speed <= 5 then out.speedOverride = speed end
    if finite(source.minimapButtonAngle) then out.minimapButtonAngle = source.minimapButtonAngle end
    if appearance.themes[source.appearanceTheme] then out.appearanceTheme = source.appearanceTheme end
    if type(source.appearance) == "table" then
        for key in pairs(appearance.defaults) do
            local c = source.appearance[key]
            if appearance.ValidColor(c) then
                out.appearance = out.appearance or {}
                out.appearance[key] = {c[1], c[2], c[3], c[4]}
            end
        end
    end
    return out
end

function Kwik:InitDB()
    if type(KwikWaysNativeDB) ~= "table" then KwikWaysNativeDB = {} end
    local db = KwikWaysNativeDB
    local legacy = KwikWaysDB -- same addon's old account-wide save; never mutate it
    local upgrade = type(legacy) == "table" and db.legacyUpgrade ~= true
    if upgrade and type(db.settings) ~= "table" then
        db.settings = ImportSettings(legacy.settings, self.Appearance, self.Data.Finite)
    end
    CopyDefaults(db, self.Defaults)
    if upgrade then
        self.Observations:ImportLegacy(db.Observations, legacy.Observations)
        db.legacyUpgrade = true
    end
    self.db = db
    return self.db
end

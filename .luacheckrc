-- luacheck configuration for KwikWays (WoW: Forever addon, Lua 5.1)
std = "lua51"

-- Long data and tooltip strings are intentional.
max_line_length = false

-- Only the addon folder is shipped; lint that.
include_files = { "KwikWays/**/*.lua" }

-- Globals this addon writes.
globals = {
    -- SavedVariables (KwikWays.toc)
    "KwikWaysDB",
    "KwikWaysNativeDB",
    -- Slash commands and key bindings
    "SlashCmdList",
    "SLASH_KWIKMAPS1", "SLASH_KWIKMAPS2", "SLASH_KWIKMAPS3", "SLASH_KWIKMAPS4",
    "BINDING_HEADER_KWIKMAPS",
    "BINDING_NAME_KWIKMAPSTOGGLEGPS",
    "KwikMapsToggleGPS",
    -- Shared color codes (Config.lua)
    "KWIK_BROWN", "KWIK_GOLD", "KWIK_GRAY", "KWIK_GREEN", "KWIK_RED", "KWIK_RESET", "KWIK_TAN",
}

-- Globals read from the game client, or from optional addons when installed.
read_globals = {
    -- WoW Lua extensions
    "date", "time", "debugprofilestop", "issecretvalue", "hooksecurefunc",

    -- Frames and UI
    "CreateFrame", "UIParent", "Minimap", "WorldMapFrame", "WorldMapButton",
    "DEFAULT_CHAT_FRAME", "RegisterStateDriver", "CreateVector2D",

    -- Namespaced APIs
    "C_AddOns", "C_Container", "C_EncounterJournal", "C_Item", "C_Map", "C_Minimap",
    "C_NamePlate", "C_Spell", "C_TaxiMap", "C_Timer", "Enum",

    -- Unit, player and input state
    "UnitClass", "UnitFactionGroup", "UnitGUID", "UnitIsDeadOrGhost", "UnitName",
    "UnitOnTaxi", "GetUnitSpeed", "GetPlayerFacing", "GetRaidTargetIndex",
    "InCombatLockdown", "IsInInstance", "IsAltKeyDown", "IsModifierKeyDown",
    "GetCursorPosition",

    -- Spells, items, skills
    "IsPlayerSpell", "IsSpellKnown", "GetSpellCooldown", "GetItemCount",
    "GetItemCooldown", "GetNumSkillLines", "GetSkillLineInfo",

    -- Maps, travel, client info
    "GetCurrentMapAreaID", "GetBindLocation", "GetTaxiMapID", "TakeTaxiNode",
    "GetBuildInfo", "GetCVar", "GetTime",

    -- Optional integrations (separately installed addons)
    "Polestar", "TomTom", "WaypointUIAPI",
}

-- Intentional patterns:
--   212/self       methods defined with `:` that don't use self
--   212/frame      script handlers that ignore the frame argument
--   211/addonName  `local addonName, ns = ...` where only ns is used
ignore = { "212/self", "212/frame", "211/addonName" }

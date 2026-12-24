-- KwikWays lifecycle, route display and commands.
local addonName, Kwik = ...

_G.KwikWays = Kwik

local C = Kwik.Constants
local floor, huge = math.floor, math.huge

function Kwik:Print(msg)
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage(C.TAG_PREFIX .. " " .. tostring(msg))
    else
        print(C.TAG_PREFIX .. " " .. tostring(msg))
    end
end

-- 95 -> "1:35", 3725 -> "1:02:05"
function Kwik.FormatTime(sec)
    if not sec or sec == huge then return "--" end
    sec = floor(sec + 0.5)
    local h, m, s = floor(sec / 3600), floor(sec % 3600 / 60), sec % 60
    if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
    return string.format("%d:%02d", m, s)
end

-- 272 -> "4m 32s"
function Kwik.FormatETA(sec)
    if not sec or sec == huge then return "--" end
    sec = floor(sec + 0.5)
    local h, m, s = floor(sec / 3600), floor(sec % 3600 / 60), sec % 60
    if h > 0 then return string.format("%dh %dm", h, m) end
    if m > 0 then return string.format("%dm %ds", m, s) end
    return string.format("%ds", s)
end


-- Route lifecycle --------------------------------------------------------------------------------------------

function Kwik:SetRoute(route)
    if self.WalkingPath then self.WalkingPath:Clear() end
    self.activeRoute = route
    if self.Overlay then self.Overlay:Render(route) end
    if self.HUD then self.HUD:SetRoute(route) end
    if self.MinimapGuide then self.MinimapGuide:Update() end
    if self.PolestarArrow then self.PolestarArrow:Sync() end
end

function Kwik:ClearRoute()
    self:SetRoute(nil)
end

function Kwik:PrintRoute(route)
    local timing=route.unknownWait and "includes sample; boat wait unknown" or ("Est. "..Kwik.FormatETA(route.cost))
    self:Print(string.format("%sEstimated Route%s (%s)", KWIK_TAN, KWIK_RESET, timing))
    for i, leg in ipairs(route.legs) do
        local text, t = self.Engine:LegText(leg, route)
        self:Print(string.format("%s%d.%s %s %s(%s)%s", KWIK_GOLD, i, KWIK_RESET, text, KWIK_TAN, t, KWIK_RESET))
    end
end

-- Route from the player to a destination spec (see Engine:FindShortestPath); prints and displays it.
function Kwik:RouteTo(target, opts)
    local route, err = self.Engine:FindShortestPath(nil, target, opts)
    if not route then
        self:Print(KWIK_RED .. tostring(err) .. KWIK_RESET)
        return nil, err
    end
    route.arrivalNPC = opts and opts.arrivalNPC
    self:SetRoute(route)
    self:PrintRoute(route)
    return route
end

-- Events -----------------------------------------------------------------------------------------------------

local frame = CreateFrame("Frame", "KwikMapsEventFrame")
Kwik.frame = frame
local handlers = {}

function handlers.ADDON_LOADED(name)
    if name ~= addonName then return end
    Kwik:InitDB()
end

function handlers.PLAYER_LOGIN()
    if not Kwik.db then Kwik:InitDB() end
    Kwik.Engine:Rebuild()
    if Kwik.Overlay then Kwik.Overlay:Init() end
    if Kwik.HUD then Kwik.HUD:Init() end
    if Kwik.Options then Kwik.Options:Init() end
    if hooksecurefunc and TakeTaxiNode then
        hooksecurefunc("TakeTaxiNode", function(index) Kwik.Survey:TakeTaxi(index) end)
    end
end

function handlers.TAXIMAP_OPENED()
    if not Kwik.db then return end
    Kwik.Engine:Rebuild()
    Kwik.Survey:TaxiOpened()
end
function handlers.TAXIMAP_CLOSED() Kwik.Survey:TaxiClosed() end
function handlers.PLAYER_DEAD() Kwik.Survey.active=nil; Kwik.Survey.taxi=nil end

function handlers.PLAYER_ENTERING_WORLD()
    if Kwik.HUD then Kwik.HUD:Refresh() end
end

frame:SetScript("OnEvent", function(_, event, ...)
    local h = handlers[event]
    if h then h(...) end
end)
for event in pairs(handlers) do frame:RegisterEvent(event) end
Kwik.handlers = handlers

local tickElapsed = 0
frame:SetScript("OnUpdate", function(_, elapsed)
    tickElapsed = tickElapsed + (elapsed or 0)
    if tickElapsed < .25 then return end
    tickElapsed = 0
    Kwik.Survey:Tick()
end)

-- Slash commands ---------------------------------------------------------------------------------------------

local HELP = {
    "/kw config  - open addon configuration",
    "/kw gps  - open the trip planner (also available in key bindings)",
    "/kw route <destination>  - estimated route (search name or '<uiMapID> <x> <y>')",
    "Alt+Right-Click the World Map - route to that spot",
    "/kw clear  - clear the active route",
    "/kw export <waypointui|tomtom>  - export a passive destination pin",
    "/kw hud  - toggle the HUD tracker",
    "/kw minimap  - toggle minimap waypoint guidance",
    "/kw polestar <on|off|status>  - opt-in Polestar arrow",
    "/kw walkpath <on|off|status||retry>  - experimental terrain-aware guidance",
    "/kw speed <auto|multiplier>  - override travel speed (e.g. 1.6, 2)",
    "/kw survey  - record a firsthand flight or boat sample locally",
    "/kw status  - bind location, teleport cooldowns, speed, graph size",
}

function Kwik:HandleSlash(input)
    input = (input or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = input:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    if cmd == "route" or cmd == "go" or cmd == "to" then
        if rest == "" then self:Print("Usage: /kw route <destination>") return end
        return self:RouteTo(rest)
    elseif cmd == "config" then
        if self.Options then self.Options:Open() end
    elseif cmd == "gps" then
        if self.GPSPanel then self.GPSPanel:Toggle() end
    elseif cmd == "export" then
        local provider = rest:lower()
        if provider ~= "waypointui" and provider ~= "tomtom" then self:Print("Usage: /kw export <waypointui|tomtom>"); return end
        return self:ExportDestination(provider)
    elseif cmd == "clear" then
        self:ClearRoute()
        self:Print("Route cleared.")
    elseif cmd == "hud" then
        self.db.settings.hud = not self.db.settings.hud
        if self.HUD then self.HUD:Refresh() end
        self:Print("HUD " .. (self.db.settings.hud and "shown." or "hidden."))
    elseif cmd == "minimap" then
        self.db.settings.minimap = not self.db.settings.minimap
        if self.MinimapGuide then self.MinimapGuide:Update() end
        self:Print("Minimap guidance " .. (self.db.settings.minimap and "shown." or "hidden."))
    elseif cmd == "polestar" then
        local mode = rest:lower()
        if mode == "on" or mode == "off" then
            self.db.settings.polestarArrow = mode == "on"
            if mode == "on" and self.PolestarArrow then self.PolestarArrow:Reset() end
        elseif mode ~= "" and mode ~= "status" then
            self:Print("Usage: /kw polestar <on|off|status>"); return
        end
        if self.PolestarArrow then self.PolestarArrow:Sync() end
        self:Print("Polestar arrow: " .. (self.PolestarArrow and self.PolestarArrow.status or "unavailable"))
    elseif cmd == "walkpath" then
        local mode=rest:lower()
        if mode=="on" or mode=="off" or mode=="retry" then
            if mode~="retry" then self.db.settings.walkingPaths=mode=="on" end
            if self.WalkingPath then self.WalkingPath:Clear(); self.WalkingPath.loadTried=false end
            if self.HUD then self.HUD:Update() end
            if self.MinimapGuide then self.MinimapGuide:Update() end
            if self.PolestarArrow then self.PolestarArrow:Sync() end
        elseif mode~="" and mode~="status" then
            self:Print("Usage: /kw walkpath <on|off|status||retry>"); return
        end
        if not self.db.settings.walkingPaths then
            self:Print("Walking path off: straight-line guidance is not terrain-verified.")
        else
            self:Print("Walking path: " .. (self.WalkingPath and self.WalkingPath.status or "unavailable")
                .. ". If the provider is unavailable, native guidance is a straight line, not terrain-verified.")
        end
    elseif cmd == "speed" then
        local v = tonumber(rest)
        if rest == "auto" or rest == "" then
            self.db.settings.speedOverride = nil
            self:Print("Speed: auto-detect.")
        elseif v and v >= 0.5 and v <= 5 then
            self.db.settings.speedOverride = v
            self:Print(string.format("Speed override: x%.2f", v))
        else
            self:Print("Usage: /kw speed <auto|0.5-5>")
        end
    elseif cmd == "survey" then
        local ok,message=self.Survey:Command(rest)
        if message then self:Print(message) end
        return ok,message
    elseif cmd == "status" then
        for _, line in ipairs(self.Tracker:StatusLines()) do self:Print(line) end
        local s = self.Engine:Stats()
        self:Print(string.format("Graph: %d nodes, %d edges; %d local samples", s.nodes, s.edges, #self.db.TravelSurvey))
    else
        for _, line in ipairs(HELP) do self:Print(line) end
    end
end

SLASH_KWIKMAPS1, SLASH_KWIKMAPS2, SLASH_KWIKMAPS3, SLASH_KWIKMAPS4 = "/kw", "/kwikmaps", "/kwikways", "/km"
SlashCmdList.KWIKMAPS = function(input) Kwik:HandleSlash(input) end

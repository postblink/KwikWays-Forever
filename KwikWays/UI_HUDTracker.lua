-- KwikMaps: compact, collapsible on-screen tracker - active leg, arrow + distance to the next hub, total ETA.
local addonName, Kwik = ...
local HUD = {}
Kwik.HUD = HUD

local C, RGB = Kwik.Constants, Kwik.Colors.RGB
local huge, floor = math.huge, math.floor
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
local UPDATE_INTERVAL = 0.2
local ARRIVED_LINGER = 8

local function locked() return InCombatLockdown and InCombatLockdown() end
local function readable(v) return not (issecretvalue and issecretvalue(v)) end

local function npcGUID(unit, id)
    if not UnitGUID then return nil end
    local ok, guid = pcall(UnitGUID, unit)
    if not ok or not readable(guid) or type(guid) ~= "string" then return nil end
    if tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-[%x]+$")) == id then return guid end
end

local function findNPCUnit(id)
    local guid = npcGUID("target", id)
    if guid then return "target", guid end
    if not (C_NamePlate and C_NamePlate.GetNamePlates) then return nil end
    local unit, found
    for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
        local token = plate.namePlateUnitToken
        if readable(token) and type(token) == "string" and token:match("^nameplate%d+$") then
            guid = npcGUID(token, id)
            if guid then
                if found and guid ~= found then return nil end
                unit, found = token, guid
            end
        end
    end
    return unit, found
end

function HUD:HideArrivalAction()
    self.arrivalAttempt = nil
    if self.arrivalActionRoute and not locked() then
        self.arrivalButton:Hide()
        self.arrivalButton:SetAttribute("macrotext1", nil)
        self.arrivalActionRoute = nil
    end
end

function HUD:ArrivalConfirmed(route)
    local attempt = self.arrivalAttempt
    if not attempt or attempt.route ~= route or not attempt.guid or not GetRaidTargetIndex or locked() then return false end
    local guid = npcGUID("target", route.arrivalNPC.id)
    if guid ~= attempt.guid then return false end
    local ok, mark = pcall(GetRaidTargetIndex, "target")
    return ok and readable(mark) and type(mark) == "number" and mark >= 1 and mark <= 8
end

function HUD:ShowArrivalAction(route)
    local npc = route.arrivalNPC
    if locked() then return false end
    if not npc or not readable(npc.id) or type(npc.id) ~= "number" or npc.id <= 0 or npc.id % 1 ~= 0
        or not readable(npc.name) or type(npc.name) ~= "string" or #npc.name > 200 or not npc.name:find("%S")
        or npc.name:find("[%c%[%];/|]") or not Kwik.db.settings.hud or Kwik.db.settings.hudCollapsed
        or self.dragging or not self.frame:IsShown() or type(RegisterStateDriver) ~= "function" then
        self:HideArrivalAction()
        return false
    end
    local b = self.arrivalButton
    if not b then
        -- Separate from the moving HUD: protected descendants would lock the HUD in combat.
        local holder = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
        holder:SetSize(300, 64)
        holder:SetFrameStrata("MEDIUM")
        holder:SetFrameLevel(self.frame:GetFrameLevel()+2)
        holder:SetClampedToScreen(true)
        RegisterStateDriver(holder, "visibility", "[combat] hide; show")
        b = CreateFrame("Button", nil, holder, "SecureActionButtonTemplate")
        b:SetPoint("TOPLEFT", holder, "TOPLEFT", 44, -23)
        b:SetSize(248, 17)
        local text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        text:SetPoint("LEFT"); text:SetPoint("RIGHT"); text:SetJustifyH("LEFT"); text:SetWordWrap(false)
        text:SetTextColor(1, 0.82, 0.2)
        b:SetFontString(text)
        b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
        b:SetAttribute("useOnKeyDown", false)
        b:SetAttribute("type1", "macro")
        b:HookScript("PreClick", function(button, mouse, down)
            if locked() or down or mouse ~= "LeftButton" then return end
            self.arrivalAttempt = nil
            button:SetAttribute("macrotext1", nil)
            local current = self.arrivalActionRoute
            if not current or self.route ~= current or Kwik.activeRoute ~= current
                or not self.state or not self.state.arrived or not self.frame:IsShown() or Kwik.db.settings.hudCollapsed
                or self.dragging or (IsModifierKeyDown and IsModifierKeyDown()) then return end
            local target = current.arrivalNPC
            local ok, unit, guid = pcall(findNPCUnit, target.id)
            local macro = "/targetexact " .. target.name
            if ok and unit then
                -- Mark only the verified token, before changing target (which fires callbacks).
                macro = "/tm [@" .. unit .. ",exists] ~8"
                if unit ~= "target" then macro = macro .. "\n/target [@" .. unit .. ",exists]" end
            end
            self.arrivalAttempt = { route = current, guid = ok and guid or nil }
            button:SetAttribute("macrotext1", macro)
        end)
        b:HookScript("PostClick", function(button, mouse, down)
            if locked() or down or mouse ~= "LeftButton" then return end
            button:SetAttribute("macrotext1", nil)
            local attempt = self.arrivalAttempt
            if attempt and attempt.route == self.route then
                attempt.guid = attempt.guid or npcGUID("target", attempt.route.arrivalNPC.id)
                self:Update()
            end
        end)
        self.arrivalButton = b
    end
    if self.arrivalActionRoute ~= route then
        local p = Kwik.db.settings.hudPoint
        local holder = b:GetParent()
        holder:ClearAllPoints()
        holder:SetPoint(p[1] or "TOP", UIParent, p[2] or "TOP", p[3] or 0, p[4] or -120)
        self.arrivalActionRoute = route
        b:SetText(npc.name)
        b:Show()
    end
    return true
end

-- Arrival radius per leg type: landing spots (hearth, boats, flights) scatter more than walked waypoints.
local function Radius(leg)
    if leg.mode == "walk" then return C.ARRIVE_RADIUS end
    if leg.mode == "teleport" then return 90 end
    return C.DOCK_RADIUS
end

function HUD:Create()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "KwikMapsHUD", UIParent)
    f:SetSize(300, 64)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(frame)
        self.dragging = true
        self:HideArrivalAction()
        frame:StartMoving()
    end)
    f:SetScript("OnDragStop", function(frame)
        frame:StopMovingOrSizing()
        local point, _, relPoint, x, y = frame:GetPoint(1)
        Kwik.db.settings.hudPoint = { point, relPoint, floor((x or 0) + 0.5), floor((y or 0) + 0.5) }
        self.dragging = nil
    end)
    local p = Kwik.db.settings.hudPoint
    f:SetPoint(p[1] or "TOP", UIParent, p[2] or "TOP", p[3] or 0, p[4] or -120)

    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(f)
    Kwik.Appearance:Bind("hud",function(color) bg:SetColorTexture(unpack(color)) end)
    local border = Kwik.UIBorder(f, RGB.BROWN[1], RGB.BROWN[2], RGB.BROWN[3], 1, 1)
    local accent = f:CreateTexture(nil, "ARTWORK")
    accent:SetColorTexture(RGB.GOLD[1], RGB.GOLD[2], RGB.GOLD[3], 0.9)
    accent:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    accent:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
    accent:SetWidth(2)
    Kwik.Appearance:BindStyle(function(edge, highlight)
        for _,part in pairs(border) do part:SetColorTexture(unpack(edge)) end
        accent:SetColorTexture(unpack(highlight))
    end)

    -- Header doubles as the collapse toggle
    local header = CreateFrame("Button", nil, f)
    header:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -4)
    header:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -4)
    header:SetHeight(16)
    header:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    header:SetScript("OnClick", function(_, button)
        if button == "RightButton" then Kwik:ClearRoute() else HUD:ToggleCollapsed() end
    end)
    f.header = header
    f.title = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.title:SetPoint("LEFT", header, "LEFT", 2, 0)
    f.eta = header:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.eta:SetPoint("RIGHT", header, "RIGHT", -2, 0)

    f.arrow = f:CreateTexture(nil, "OVERLAY")
    f.arrow:SetTexture("Interface\\Minimap\\MinimapArrow")
    f.arrow:SetSize(30, 30)
    f.arrow:SetPoint("LEFT", f, "LEFT", 8, -8)
    f.arrow:SetVertexColor(RGB.GOLD[1], RGB.GOLD[2], RGB.GOLD[3])

    f.step = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.step:SetPoint("TOPLEFT", f, "TOPLEFT", 44, -24)
    f.step:SetPoint("RIGHT", f, "RIGHT", -8, 0)
    f.step:SetJustifyH("LEFT")
    f.detail = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.detail:SetPoint("TOPLEFT", f.step, "BOTTOMLEFT", 0, -3)
    f.detail:SetPoint("TOPRIGHT", f.step, "BOTTOMRIGHT", 0, -3)
    f.detail:SetJustifyH("LEFT")
    f.detail:SetWordWrap(true)
    f.destination = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.destination:SetPoint("TOPLEFT", f.detail, "BOTTOMLEFT", 0, -3)
    f.destination:SetPoint("TOPRIGHT", f.detail, "BOTTOMRIGHT", 0, -3)
    f.destination:SetJustifyH("LEFT")
    f.destination:SetWordWrap(true)
    f.destination:SetTextColor(0.68, 0.68, 0.68, 1)
    f.destination:Hide()

    local elapsed = 0
    local driver = CreateFrame("Frame", nil, UIParent)
    self.driver = driver
    driver:RegisterEvent("PLAYER_REGEN_ENABLED")
    driver:SetScript("OnEvent", function() HUD:Update() end)
    driver:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + (dt or 0)
        if elapsed < UPDATE_INTERVAL then return end
        elapsed = 0
        HUD:Update()
        if Kwik.PolestarArrow then Kwik.PolestarArrow:Sync() end
    end)
    f:Hide()
    self.frame = f
    return f
end

function HUD:Init()
    self:Create()
    self:ApplyCollapsed()
    self:Refresh()
end

function HUD:ApplyCollapsed()
    local f = self.frame
    if not f then return end
    local collapsed = Kwik.db.settings.hudCollapsed
    for _, region in ipairs({ f.arrow, f.step, f.detail }) do
        if collapsed then region:Hide() else region:Show() end
    end
    f:SetHeight(collapsed and 24 or 64)
end

function HUD:ToggleCollapsed()
    Kwik.db.settings.hudCollapsed = not Kwik.db.settings.hudCollapsed
    self:ApplyCollapsed()
    self:Update()
end

function HUD:SetRoute(route)
    self:HideArrivalAction()
    self.route, self.legIndex, self.waypoint, self.arrivedAt = route, 1, 1, nil
    self.state = nil
    if not route and self.frame then
        self.frame.destination:SetText(""); self.frame.destination:Hide()
    end
    self:Refresh()
end

function HUD:Refresh()
    local f = self:Create()
    if self.route and Kwik.db.settings.hud then
        f:Show()
        self:Update()
    else
        f:Hide()
        self:HideArrivalAction()
    end
end

-- Remaining seconds for the current leg from the player's live position.
local function LegRemaining(leg, wpIndex, pos, route)
    if leg.mode ~= "walk" then return leg.cost + (leg.slack or 0) end
    local yards, prev = 0, pos
    for i = wpIndex, #leg.waypoints do
        local wp = leg.waypoints[i]
        local d = prev and Kwik.Engine.Dist(prev, wp) or huge
        if d == huge then return leg.cost end
        yards, prev = yards + d, wp
    end
    return yards * C.WALK_DETOUR / (C.RUN_SPEED * (route.speed or 1))
end

-- Advance through waypoints/legs the player has reached (including skipping ahead to any later leg end).
-- Later legs are matched on their end point only; the current leg on any remaining waypoint (furthest first).
function HUD:Advance(pos)
    local route = self.route
    if not pos then return end
    if UnitOnTaxi and UnitOnTaxi("player") then return end
    local Dist = Kwik.Engine.Dist
    local function near(wp, leg) return wp.m == pos.m and wp.c == pos.c and Dist(wp, pos) <= Radius(leg) end
    local moved = true
    while moved and self.legIndex <= #route.legs do
        moved = false
        local current = route.legs[self.legIndex]
        local path = Kwik.WalkingPath
        local goal = current.waypoints[self.waypoint] or current.to
        if current.mode == "walk" and Kwik.db.settings.walkingPaths and path and not path:UsesNativeGuidance(route,goal) then
            if not (path and path.route == route and path.target == goal and path.status == "found" and path.points and path.index == #path.points
                and goal and goal.c == pos.c and Dist(goal,pos) <= 8) then return end
            if self.waypoint == #current.waypoints then
                self.legIndex, self.waypoint = self.legIndex + 1, 1
            else self.waypoint = self.waypoint + 1 end
            moved = true
        else
        for later = #route.legs, self.legIndex + 1, -1 do
            local leg = route.legs[later]
            if near(leg.to, leg) then
                self.legIndex, self.waypoint, moved = later + 1, 1, true
                break
            end
        end
        if not moved then
            local leg = route.legs[self.legIndex]
            for w = #leg.waypoints, self.waypoint, -1 do
                if near(leg.waypoints[w], leg) then
                    if w == #leg.waypoints then
                        self.legIndex, self.waypoint = self.legIndex + 1, 1
                    else
                        self.waypoint = w + 1
                    end
                    moved = true
                    break
                end
            end
        end
        end
    end
end

function HUD:Update()
    local f, route = self.frame, self.route
    if not f or not route then self:HideArrivalAction(); return end
    local pos = Kwik.Engine:PlayerPosition()
    self:Advance(pos)
    if Kwik.WalkingPath then Kwik.WalkingPath:Update(pos,self) end
    if Kwik.MinimapGuide then Kwik.MinimapGuide:Update() end
    local n = #route.legs
    if self.legIndex > n then
        self.arrivedAt = self.arrivedAt or (GetTime and GetTime() or 0)
        f.title:SetText(KWIK_GOLD .. "[KwikWays]" .. KWIK_RESET .. " " .. KWIK_GREEN .. "Arrived" .. KWIK_RESET)
        f.eta:SetText("")
        local clickable = self:ShowArrivalAction(route)
        f.step:SetText(KWIK_GREEN .. Kwik.Engine.ShortName(route.dest) .. KWIK_RESET)
        f.step:SetAlpha(clickable and 0 or 1)
        local selected = clickable and npcGUID("target", route.arrivalNPC.id)
        f.detail:SetText(clickable and (selected and "Click name to mark" or "Click name to target and mark") or "")
        f.destination:SetText(""); f.destination:Hide()
        f:SetHeight(Kwik.db.settings.hudCollapsed and 24 or 64)
        f.arrow:SetRotation(0)
        self.state = { legIndex = self.legIndex, arrived = true, eta = 0 }
        if self:ArrivalConfirmed(route) or (GetTime and GetTime() or 0) - self.arrivedAt >= ARRIVED_LINGER then
            if Kwik.GPS and Kwik.GPS.route == route and Kwik.activeRoute == route then
                Kwik.GPS:Remove(1)
                if Kwik.GPSPanel then Kwik.GPSPanel:Refresh() end
            else
                Kwik:ClearRoute()
            end
        end
        return
    end
    self:HideArrivalAction()
    local leg = route.legs[self.legIndex]
    local target = leg.waypoints[self.waypoint] or leg.to
    local path = leg.mode == "walk" and Kwik.db.settings.walkingPaths and Kwik.WalkingPath
    local fallback = path and path:UsesNativeGuidance(route,target)
    local pathMode = path and not fallback
    local pathStatus = path and path.status or nil
    if pathMode then target = path:Aim(pos) end
    local text = Kwik.Engine:LegText(leg, route)
    local remaining = LegRemaining(leg, self.waypoint, pos, route)
    local unknownWait=leg.unknownWait
    for i = self.legIndex + 1, n do
        local upcoming=route.legs[i]
        remaining = remaining + upcoming.cost + (upcoming.slack or 0)
        unknownWait=unknownWait or upcoming.unknownWait
    end
    local distance = (pos and target and target.c == pos.c) and Kwik.Engine.Dist(pos, target) or huge

    f.title:SetText(string.format("%s[KwikWays]%s %sStep %d/%d%s", KWIK_GOLD, KWIK_RESET, KWIK_TAN, self.legIndex, n, KWIK_RESET))
    f.eta:SetText(KWIK_TAN .. (unknownWait and "Wait unknown" or "ETA ~" .. Kwik.FormatETA(remaining)) .. KWIK_RESET)
    f.step:SetAlpha(1)
    f.step:SetText(text)
    local via = target and not pathMode and (self.waypoint < #leg.waypoints) and (" via " .. Kwik.Engine.ShortName(target)) or ""
    if leg.mode == "teleport" then
        local ready = not leg.wait or leg.wait <= 0
        f.detail:SetText(ready and (KWIK_GREEN .. "Cast from anywhere" .. KWIK_RESET)
            or (KWIK_TAN .. "Cooldown at route time: " .. Kwik.FormatTime(leg.wait) .. KWIK_RESET))
        f.arrow:Hide()
    elseif pathMode and not target then
        if pathStatus == "pending" or pathStatus == "replanning" or pathStatus == "combat" then
            f.detail:SetText("Walking path: " .. pathStatus)
        else
            f.detail:SetText("Path unavailable; /kw walkpath off")
        end
        f.arrow:Hide()
    elseif distance < huge then
        local guidance=pathMode and "  (terrain path)" or (fallback and "  (straight line; terrain unavailable)"
            or (leg.mode=="walk" and "  (straight line)" or ""))
        f.detail:SetText(string.format("%s%d yd%s%s%s", KWIK_GOLD, floor(distance + 0.5), KWIK_RESET, via, guidance))
        local facing = GetPlayerFacing and GetPlayerFacing()
        if facing then
            -- world frame: wx = north, wy = west; facing 0 = north, counter-clockwise; SetRotation is counter-clockwise
            local bearing = atan2(target.wy - pos.wy, target.wx - pos.wx)
            f.arrow:SetRotation(bearing - facing)
            f.arrow:Show()
        end
    else
        f.detail:SetText(KWIK_GRAY .. "Different continent" .. KWIK_RESET)
        f.arrow:Hide()
    end
    -- The arrow may follow an intermediate waypoint or a terrain-path point;
    -- the step label names the leg's destination, even while the path is pending.
    local targetName = leg.to and leg.to.name
    if leg.mode ~= "teleport" and type(targetName) == "string" and targetName:match("%S") then
        f.destination:SetText("To: " .. targetName)
        if Kwik.db.settings.hudCollapsed then f.destination:Hide() else f.destination:Show() end
    else
        f.destination:SetText(""); f.destination:Hide()
    end
    local height=64
    if f.destination:IsShown() then
        local stepHeight,detailHeight=f.step:GetStringHeight(),f.detail:GetStringHeight()
        local targetHeight=f.destination:GetStringHeight()
        local stepExtra=type(stepHeight)=="number" and math.max(0,stepHeight-14) or 0
        local detailExtra=type(detailHeight)=="number" and math.max(0,detailHeight-14) or 0
        local targetExtra=type(targetHeight)=="number" and math.max(0,targetHeight-14) or 0
        height=80+stepExtra+detailExtra+targetExtra
    end
    f:SetHeight(Kwik.db.settings.hudCollapsed and 24 or height)
    if Kwik.db.settings.hudCollapsed then
        f.title:SetText(string.format("%s[KwikWays]%s %d/%d %s", KWIK_GOLD, KWIK_RESET, self.legIndex, n, text))
        f.arrow:Hide()
    end
    self.state = { legIndex = self.legIndex, waypoint = self.waypoint, text = text, distance = distance, eta = remaining, pathStatus=pathStatus, aim=target }
end

-- Quiet, straight-line guidance to the current walking waypoint; not a road path.
local _, Kwik = ...
local Guide = { dots = {} }
Kwik.MinimapGuide = Guide
local abs, sqrt, sin, cos = math.abs, math.sqrt, math.sin, math.cos
local OUTDOOR = { [0]=466 + 2/3, 400, 333 + 1/3, 266 + 2/3, 200, 133 + 1/3 }
local INDOOR = { [0]=300, 240, 180, 120, 80, 50 }
local MAX_DOTS, SPACING, EDGE = 5, 18, 10

local function finite(n)
    return type(n) == "number" and n == n and abs(n) < math.huge
end

-- UnitPosition world axes: wx north, wy west. Return offsets from minimap centre.
function Guide.Project(pos, target, radius, pixels, facing)
    if type(pos) ~= "table" or type(target) ~= "table" or pos.c == nil or pos.c ~= target.c
        or not (finite(pos.wx) and finite(pos.wy) and finite(target.wx) and finite(target.wy)
        and finite(radius) and radius > 0 and finite(pixels) and pixels > 0 and finite(facing)) then return nil end
    local north, east = target.wx - pos.wx, pos.wy - target.wy
    local c, s = cos(facing), sin(facing)
    return (east * c + north * s) * pixels / radius, (north * c - east * s) * pixels / radius
end

function Guide:ViewRadius()
    local radius = C_Minimap and C_Minimap.GetViewRadius and C_Minimap.GetViewRadius()
    if finite(radius) and radius > 0 then return radius end
    if not (Minimap and Minimap.GetZoom and GetCVar) then return nil end
    local zoom, outdoor = Minimap:GetZoom(), tonumber(GetCVar("minimapZoom"))
    if not finite(zoom) or not finite(outdoor) then return nil end
    local sizes = zoom == outdoor and OUTDOOR or INDOOR
    return sizes[zoom] and sizes[zoom] / 2 or nil
end

function Guide:Hide()
    for _, dot in ipairs(self.dots) do dot:Hide() end
    if self.target then self.target:Hide() end
    self.visibleDots = 0
end

function Guide:Texture(index)
    if not self.dots[index] then
        local dot = Minimap:CreateTexture(nil, "OVERLAY")
        dot:SetColorTexture(.89,.75,.38,.88)
        dot:SetSize(5, 5)
        self.dots[index] = dot
    end
    return self.dots[index]
end

function Guide:Update()
    self:Hide()
    if not (Kwik.db and Kwik.db.settings.minimap and Minimap and Minimap.GetWidth and Minimap.GetHeight and GetCVar) then return end
    if UnitOnTaxi and UnitOnTaxi("player") then return end
    local hud = Kwik.HUD
    local route = Kwik.activeRoute
    if not (hud and route and hud.route == route and hud.legIndex and hud.waypoint) then return end
    local leg = route.legs and route.legs[hud.legIndex]
    if not (leg and leg.mode == "walk" and type(leg.waypoints) == "table") then return end
    local target = leg.waypoints[hud.waypoint] or leg.to
    local player = Kwik.Engine:PlayerPosition()
    local path = Kwik.db.settings.walkingPaths and Kwik.WalkingPath
    if path and not path:UsesNativeGuidance(route,target) then
        target = path:Aim(player)
        if not target then return end
    end
    local radius = self:ViewRadius()
    local width, height = Minimap:GetWidth(), Minimap:GetHeight()
    if not (finite(width) and finite(height) and width > 0 and height > 0) then return end
    local rot = GetCVar("rotateMinimap")
    if rot ~= "0" and rot ~= "1" then return end
    local facing = 0
    if rot == "1" and not (C_Minimap and C_Minimap.IsRotateMinimapIgnored and C_Minimap.IsRotateMinimapIgnored()) then
        facing = GetPlayerFacing and GetPlayerFacing()
        if not finite(facing) then return end
    end
    local half = math.min(width, height) / 2
    local x, y = Guide.Project(player, target, radius, half, facing)
    if not x then return end
    local distance = sqrt(x*x + y*y)
    if not finite(distance) or distance < 0.01 then return end
    local visible = math.min(distance, math.max(0, half - EDGE))
    local ux, uy = x / distance, y / distance
    for i = 1, MAX_DOTS do
        local offset = i * SPACING
        if offset >= visible - 8 then break end
        local dot = self:Texture(i)
        dot:ClearAllPoints(); dot:SetPoint("CENTER", Minimap, "CENTER", ux * offset, uy * offset); dot:Show()
        self.visibleDots = i
    end
    if distance <= half - EDGE then
        if not self.target then
            self.target = Minimap:CreateTexture(nil, "OVERLAY")
            self.target:SetColorTexture(1,.88,.55,1)
            self.target:SetSize(9, 9)
        end
        self.target:ClearAllPoints(); self.target:SetPoint("CENTER", Minimap, "CENTER", x, y); self.target:Show()
    end
end

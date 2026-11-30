-- KwikMaps: World Map Alt+Right-Click destination picker, Kwik-styled itinerary panel and numbered step pins.
local addonName, Kwik = ...
local Overlay = {}
Kwik.Overlay = Overlay

local RGB = Kwik.Colors.RGB
local MAX_LINES = 14
local LINE_HEIGHT = 15

local function Border(f, r, g, b, a, size)
    local edges = {}
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = f:CreateTexture(nil, "BORDER")
        t:SetColorTexture(r, g, b, a)
        if side == "TOP" or side == "BOTTOM" then
            t:SetPoint(side .. "LEFT", f, side .. "LEFT", 0, 0)
            t:SetPoint(side .. "RIGHT", f, side .. "RIGHT", 0, 0)
            t:SetHeight(size)
        else
            t:SetPoint("TOP" .. side, f, "TOP" .. side, 0, 0)
            t:SetPoint("BOTTOM" .. side, f, "BOTTOM" .. side, 0, 0)
            t:SetWidth(size)
        end
        edges[side] = t
    end
    return edges
end
Kwik.UIBorder = Border

function Overlay:CanvasFrame()
    if not WorldMapFrame then return nil end
    return WorldMapFrame.ScrollContainer or WorldMapButton
end

function Overlay:CreatePanel()
    if self.panel or not WorldMapFrame then return self.panel end
    local anchor = self:CanvasFrame() or WorldMapFrame
    local f = CreateFrame("Frame", "KwikMapsItineraryPanel", WorldMapFrame)
    f:SetFrameStrata("HIGH")
    f:SetSize(320, 60)
    f:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", 8, 8)
    f:EnableMouse(true)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(f)
    Kwik.Appearance:Bind("map",function(color) bg:SetColorTexture(unpack(color)) end)
    local border = Border(f, RGB.BROWN[1], RGB.BROWN[2], RGB.BROWN[3], 1, 1)
    local accent = f:CreateTexture(nil, "ARTWORK")
    accent:SetColorTexture(RGB.GOLD[1], RGB.GOLD[2], RGB.GOLD[3], 0.9)
    accent:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    accent:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    accent:SetHeight(2)
    Kwik.Appearance:BindStyle(function(edge, highlight)
        for _,part in pairs(border) do part:SetColorTexture(unpack(edge)) end
        accent:SetColorTexture(unpack(highlight))
    end)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -9)
    title:SetJustifyH("LEFT")
    f.title = title

    local close = CreateFrame("Button", nil, f)
    close:SetSize(16, 16)
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -6)
    local x = close:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    x:SetAllPoints(close)
    x:SetText(KWIK_TAN .. "x" .. KWIK_RESET)
    close:SetScript("OnClick", function() Kwik:ClearRoute() end)
    f.close = close

    f.lines = {}
    for i = 1, MAX_LINES do
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -28 - (i - 1) * LINE_HEIGHT)
        fs:SetPoint("RIGHT", f, "RIGHT", -10, 0)
        fs:SetJustifyH("LEFT")
        fs:Hide()
        f.lines[i] = fs
    end
    local footer = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footer:SetJustifyH("LEFT")
    f.footer = footer
    f:Hide()
    self.panel = f
    return f
end

-- Plain itinerary lines in the spec format: "1. Cast Astral Recall -> Orgrimmar (0:10)"
function Overlay:FormatLines(route)
    local out = {}
    for i, leg in ipairs(route.legs) do
        local text, t = Kwik.Engine:LegText(leg, route)
        out[i] = string.format("%d. %s (%s)", i, text, t)
    end
    return out
end

function Overlay:Render(route)
    self.route = route
    local f = self:CreatePanel()
    if f then
        if not route or not Kwik.db.settings.panel then
            f:Hide()
        else
            local timing=route.unknownWait and "boat wait unknown" or ("Est. "..Kwik.FormatETA(route.cost))
            f.title:SetText(string.format("%s[KwikWays]%s %sEstimated Route%s (%s)", KWIK_GOLD, KWIK_RESET,
                KWIK_TAN, KWIK_RESET, timing))
            local lines = self:FormatLines(route)
            local shown = math.min(#lines, MAX_LINES)
            for i = 1, MAX_LINES do
                local fs = f.lines[i]
                if i <= shown then
                    local num, rest = lines[i]:match("^(%d+%.)(.*)$")
                    fs:SetText(KWIK_GOLD .. num .. KWIK_RESET .. rest)
                    fs:Show()
                else
                    fs:SetText("")
                    fs:Hide()
                end
            end
            local notes = {}
            if #lines > MAX_LINES then notes[#notes + 1] = string.format("+%d more steps", #lines - MAX_LINES) end
            for _, leg in ipairs(route.legs) do
                if leg.estimated or (leg.mode == "fly" and not leg.recorded) then
                    notes[#notes + 1] = "~ estimated"
                    break
                end
            end

            f.footer:ClearAllPoints()
            f.footer:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -30 - shown * LINE_HEIGHT)
            self.baseFooter=#notes > 0 and (KWIK_GRAY .. table.concat(notes, "  |  ") .. KWIK_RESET) or ""
            f.footer:SetText(self.baseFooter)
            self.baseHeight=38 + shown * LINE_HEIGHT + (#notes > 0 and 12 or 0)
            self.footerHasNotes=#notes>0
            f:SetHeight(self.baseHeight)
            f:Show()
        end
    end
    self:RefreshPins()
end

-- Step pins on the canvas child so they pan/zoom with the map.
function Overlay:Pin(i)
    self.pins = self.pins or {}
    local pin = self.pins[i]
    if pin then return pin end
    local canvas = self:CanvasFrame()
    local parent = (canvas and canvas.Child) or canvas
    if not parent then return nil end
    pin = CreateFrame("Frame", nil, parent)
    pin:SetFrameStrata("HIGH")
    local bg = pin:CreateTexture(nil, "ARTWORK")
    bg:SetAllPoints(pin)
    bg:SetColorTexture(RGB.BROWN[1], RGB.BROWN[2], RGB.BROWN[3], 0.95)
    Border(pin, RGB.GOLD[1], RGB.GOLD[2], RGB.GOLD[3], 1, 1)
    pin.label = pin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pin.label:SetPoint("CENTER", pin, "CENTER", 0, 0)
    pin:Hide()
    self.pins[i] = pin
    return pin
end

-- A nil inverse can mean either outside the viewport or an API failure. Only
-- call it an error where the map is known to contain the source map. If the
-- relationship is unknown, use live bounds to rule out unrelated viewports.
local function liveMapRelevance(mapID,node)
    if mapID==node.m then return true end
    local function finite(v)
        return not (issecretvalue and issecretvalue(v)) and type(v)=="number" and v==v and math.abs(v)<math.huge
    end
    local function ancestor(child,parent)
        if not (C_Map and type(C_Map.GetMapInfo)=="function" and finite(child) and finite(parent)) then return false end
        local seen={}
        for _=1,20 do
            if seen[child] then break end
            seen[child]=true
            local ok,info=pcall(C_Map.GetMapInfo,child)
            if not ok or (issecretvalue and issecretvalue(info)) or type(info)~="table" then break end
            local got,nextID=pcall(function() return info.parentMapID end)
            if not got or not finite(nextID) or nextID<=0 then break end
            if nextID==parent then return true end
            child=nextID
        end
        return false
    end
    if ancestor(node.m,mapID) then return true end
    local continent=Kwik.Data.ContinentOf(mapID)
    if finite(continent) and finite(node.c) and continent~=node.c then return false end
    if C_Map and type(C_Map.GetWorldPosFromMapPos)=="function" and type(CreateVector2D)=="function"
        and finite(node.c) and finite(node.wx) and finite(node.wy) then
        local ok,outside=pcall(function()
            local xmin,xmax,ymin,ymax
            for _,corner in ipairs({{0,0},{0,1},{1,0},{1,1}}) do
                local c,pos=C_Map.GetWorldPosFromMapPos(mapID,CreateVector2D(corner[1],corner[2]))
                if not finite(c) or (issecretvalue and issecretvalue(pos)) or not pos then return end
                if c~=node.c then return true end
                local x,y=pos:GetXY()
                if not finite(x) or not finite(y) then return end
                xmin=xmin and math.min(xmin,x) or x; xmax=xmax and math.max(xmax,x) or x
                ymin=ymin and math.min(ymin,y) or y; ymax=ymax and math.max(ymax,y) or y
            end
            return node.wx<xmin or node.wx>xmax or node.wy<ymin or node.wy>ymax
        end)
        if ok and outside then return false end
    end
    return nil
end

function Overlay:RefreshPins()
    for _, pin in ipairs(self.pins or {}) do pin:Hide() end
    self.visiblePins = 0
    local route = self.route
    if not route or not WorldMapFrame or not WorldMapFrame.GetMapID then return end
    local mapID = WorldMapFrame:GetMapID()
    local canvas = self:CanvasFrame()
    local parent = canvas and (canvas.Child or canvas)
    if not mapID or not parent then return end
    local w, h = parent:GetWidth(), parent:GetHeight()
    if not w or w <= 0 or not h or h <= 0 then return end
    local points = { { node = route.origin, label = "S" } }
    for i, leg in ipairs(route.legs) do points[#points + 1] = { node = leg.to, label = tostring(i) } end
    local size = math.max(12, w * 0.016)
    local slot = 0
    self.pinStatus=nil
    for _, p in ipairs(points) do
        local x, y = Kwik.GPS:WorldToMapTarget(mapID,p.node)
        if p.node.coordinateFrame=="live" and (not x or not y) then
            local relevant=liveMapRelevance(mapID,p.node)
            if relevant then self.pinStatus="Live map pin unavailable"
            elseif relevant==nil and not self.pinStatus then self.pinStatus="Live map pin location unknown" end
        end
        if x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            slot = slot + 1
            local pin = self:Pin(slot)
            if pin then
                pin:SetSize(size, size)
                pin:ClearAllPoints()
                pin:SetPoint("CENTER", parent, "TOPLEFT", x * w, -y * h)
                pin.label:SetText(KWIK_GOLD .. p.label .. KWIK_RESET)
                pin:Show()
            end
        end
    end
    self.visiblePins = slot
    if self.panel and self.panel.footer then
        self.panel.footer:SetText((self.baseFooter or "") .. (self.pinStatus and ("  "..self.pinStatus) or ""))
        if self.baseHeight then self.panel:SetHeight(self.baseHeight + (self.pinStatus and not self.footerHasNotes and 12 or 0)) end
    end
end

function Overlay:CursorMapPosition(frame)
    local mapID = (WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()) or (GetCurrentMapAreaID and GetCurrentMapAreaID())
    local x, y
    if frame.GetNormalizedCursorPosition then
        x, y = frame:GetNormalizedCursorPosition()
    elseif GetCursorPosition then
        local cx, cy = GetCursorPosition()
        local scale = frame:GetEffectiveScale()
        cx, cy = cx / scale, cy / scale
        x = (cx - frame:GetLeft()) / frame:GetWidth()
        y = (frame:GetTop() - cy) / frame:GetHeight()
    end
    if mapID and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then return mapID, x, y end
    return nil
end

-- Capture on mouse-down: Blizzard's right-click handler zooms out to the parent map on mouse-up, so the map
-- and cursor position must be read before it runs.
function Overlay:OnMouseDown(frame, button)
    if button == "RightButton" and IsAltKeyDown and IsAltKeyDown() then
        local mapID, x, y = self:CursorMapPosition(frame)
        self.pending = mapID and { mapID = mapID, x = x, y = y } or nil
    else
        self.pending = nil
    end
end

function Overlay:OnMouseUp(frame, button)
    local p = self.pending
    self.pending = nil
    if button ~= "RightButton" or not p then return nil end
    if WorldMapFrame.SetMapID and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID() ~= p.mapID then
        WorldMapFrame:SetMapID(p.mapID)
    end
    return self:RouteToMapPoint(p.mapID, p.x, p.y)
end

function Overlay:RouteToMapPoint(mapID, x, y)
    if not Kwik.Data.MapToWorld(mapID, x, y) and not Kwik.Engine:ResolvePosition({ mapID = mapID, x = x, y = y }) then
        Kwik:Print("Zoom into a continent or zone to pick a destination.")
        return nil
    end
    return Kwik:RouteTo({ mapID = mapID, x = x, y = y })
end

function Overlay:Init()
    if self.hooked or not WorldMapFrame then return end
    local canvas = self:CanvasFrame()
    if not canvas then return end
    canvas:HookScript("OnMouseDown", function(frame, button) Overlay:OnMouseDown(frame, button) end)
    canvas:HookScript("OnMouseUp", function(frame, button) Overlay:OnMouseUp(frame, button) end)
    if WorldMapFrame.OnMapChanged and hooksecurefunc then
        hooksecurefunc(WorldMapFrame, "OnMapChanged", function() Overlay:RefreshPins() end)
    end
    WorldMapFrame:HookScript("OnShow", function() Overlay:RefreshPins() end)
    self:CreatePanel()
    self.hooked = true
end

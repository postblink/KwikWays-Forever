-- Explicit one-shot map-pin exports. Never manages navigation or removes pins.
local _, Kwik = ...
local serial = 0
local function finite(n)
    if issecretvalue and issecretvalue(n) then return false end
    return type(n)=="number" and n==n and n~=math.huge and n~=-math.huge
end
local function position()
    local d=Kwik.activeRoute and Kwik.activeRoute.dest
    if type(d)~="table" or not finite(d.m) or d.m%1~=0 or not finite(d.c)
        or not finite(d.wx) or not finite(d.wy) then return nil end
    local rect=Kwik.Data.ZoneRects and Kwik.Data.ZoneRects[d.m]
    if not rect or (rect.c~=0 and rect.c~=1) or rect.c~=d.c then return nil end
    if not (C_Map and type(C_Map.GetMapPosFromWorldPos)=="function" and type(CreateVector2D)=="function") then return nil end
    local map,p=C_Map.GetMapPosFromWorldPos(d.c,CreateVector2D(d.wx,d.wy),d.m)
    if not finite(map) or map~=d.m or not p or (issecretvalue and issecretvalue(p)) then return nil end
    local x,y=p:GetXY()
    if not finite(x) or not finite(y) or x<0 or x>1 or y<0 or y>1 then return nil end
    return d.m,x,y,type(d.name)=="string" and d.name or "Destination"
end
function Kwik:ExportDestination(provider)
    local ok,map,x,y,name=pcall(position)
    if not ok or not map then self:Print("Export unavailable: active destination cannot be projected onto a verified outdoor live map."); return nil end
    serial=serial+1
    local stamp=(time and time()) or 0
    if provider=="waypointui" then
        local nav=WaypointUIAPI and WaypointUIAPI.Navigation
        if not nav or type(nav.GetPin)~="function" or type(nav.NewPin)~="function" then self:Print("WaypointUI pin API unavailable."); return nil end
        local success,result=pcall(function()
            local id
            for i=1,1000 do
                id="KwikWays:"..stamp..":"..serial..":"..i
                if not nav.GetPin(id) then break end
                id=nil
            end
            if not id then return nil end
            local pin=nav.NewPin({id=id,name="KwikWays: "..name,mapID=map,x=x*100,y=y*100,flags="KwikWays"})
            if not pin or not nav.GetPin(id) then return nil end
            return true
        end)
        if not success or not result then self:Print("WaypointUI did not store the pin; enable custom map pins and disable MapPinEnhanced."); return nil end
        self:Print("Exported a passive WaypointUI pin. It is stored and may later be selected by WaypointUI's closest-pin advance.")
        return true
    elseif provider=="tomtom" then
        local loaded=C_AddOns and type(C_AddOns.IsAddOnLoaded)=="function" and C_AddOns.IsAddOnLoaded("TomTom")
        local shim=Polestar and Polestar.Nav and Polestar.Nav.tomtomShim
        if not loaded or type(TomTom)~="table" or TomTom==shim or type(TomTom.AddWaypoint)~="function" then self:Print("TomTom unavailable; Polestar's active-navigation stand-in is not supported."); return nil end
        local success,uid=pcall(function()
            if type(TomTom.WaypointExists)~="function" then return nil end
            local title
            for i=1,1000 do
                title="KwikWays: "..name.." ["..stamp..":"..serial..":"..i.."]"
                if not TomTom:WaypointExists(map,x,y,title) then break end
                title=nil
            end
            if not title or type(TomTom.DefaultCallbacks)~="function" then return nil end
            local opts={title=title,from="KwikWays",persistent=false,crazy=false,silent=true,minimap=true,world=true,cleardistance=0,arrivaldistance=1}
            opts.callbacks=TomTom:DefaultCallbacks(opts)
            if type(opts.callbacks)~="table" then return nil end
            opts.callbacks.distance={}
            return TomTom:AddWaypoint(map,x,y,opts)
        end)
        if not success or not uid then self:Print("TomTom did not accept the pin."); return nil end
        self:Print("Exported a passive, nonpersistent TomTom pin. TomTom may select stored pins later.")
        return true
    end
    self:Print("Usage: /kw export <waypointui|tomtom>")
end

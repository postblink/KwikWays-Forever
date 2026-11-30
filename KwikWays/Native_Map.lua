-- Runtime-only Forever geography. No generated rectangles, provider tables, or static travel edges.
local _, K = ...
local D = { ZoneRects = {}, Nodes = {}, Edges = {}, Aliases = {}, Teleports = {}, byId = {}, taxis = {} }
K.Data = D

local function plain(v) return not (issecretvalue and issecretvalue(v)) end
local function finite(v) return plain(v) and type(v)=="number" and v==v and math.abs(v)<math.huge end
local function id(v) return finite(v) and v>0 and v%1==0 end
local function fraction(v) return finite(v) and v>=0 and v<=1 end
local function label(v) return plain(v) and type(v)=="string" and v~="" end
local function read(f,...)
    if type(f)~="function" then return end
    local ok,a,b,c=pcall(f,...)
    if ok and plain(a) and plain(b) and plain(c) then return a,b,c end
end
local function xy(v)
    if plain(v) and v and type(v.GetXY)=="function" then return v:GetXY() end
end
D.Read, D.Finite, D.ID, D.Label, D.Plain, D.XY = read, finite, id, label, plain, xy

local function outdoor(map)
    if not (id(map) and C_Map and Enum and Enum.UIMapType) then return end
    local row=read(C_Map.GetMapInfo,map)
    if type(row)=="table" and plain(row.mapID) and row.mapID==map and plain(row.mapType)
        and row.mapType==Enum.UIMapType.Zone and label(row.name) then return row.name end
end
local function forward(map,x,y)
    local c,wx,wy=read(function()
        local c,v=C_Map.GetWorldPosFromMapPos(map,CreateVector2D(x,y))
        local a,b=xy(v); return c,a,b
    end)
    if finite(c) and (c==0 or c==1) and finite(wx) and finite(wy) then return c,wx,wy end
end
local function inverse(map,c,wx,wy)
    local returned,x,y=read(function()
        local m,v=C_Map.GetMapPosFromWorldPos(c,CreateVector2D(wx,wy),map)
        local a,b=xy(v); return m,a,b
    end)
    if returned==map and fraction(x) and fraction(y) then return x,y end
end
function D.OutdoorMap(map)
    if not id(map) then return end
    local cached=D.ZoneRects[map]
    if cached then return cached end
    local name=outdoor(map)
    if not name then return end
    local c,wx,wy=forward(map,.5,.5)
    if c==nil then return end
    local x,y=inverse(map,c,wx,wy)
    if not x or math.abs(x-.5)>.001 or math.abs(y-.5)>.001 then return end
    local info={c=c,name=name}; D.ZoneRects[map]=info
    return info
end
function D.MapToWorld(map,x,y)
    if not id(map) or not fraction(x) or not fraction(y) then return end
    local m=D.OutdoorMap(map)
    if not m then return end
    local c,wx,wy=forward(map,x,y)
    if c~=m.c then return end
    local rx,ry=inverse(map,c,wx,wy)
    if rx and math.abs(x-rx)<=.001 and math.abs(y-ry)<=.001 then return c,wx,wy end
end
function D.WorldToMap(map,c,wx,wy)
    if not (id(map) and finite(c) and finite(wx) and finite(wy)) then return end
    local m=D.OutdoorMap(map)
    if m and m.c==c then
        local x,y=inverse(map,c,wx,wy)
        if not x then return end
        local cc,a,b=forward(map,x,y)
        if cc==c and math.abs(a-wx)<=1 and math.abs(b-wy)<=1 then return x,y end
    end
end
function D.Point(map,x,y,name)
    local c,wx,wy=D.MapToWorld(map,x,y)
    if c~=nil then return {c=c,wx=wx,wy=wy,m=map,name=name or D.ZoneRects[map].name,coordinateFrame="live"} end
end
function D.ContinentOf(map)
    local m=id(map) and D.OutdoorMap(map)
    return m and m.c or nil
end
-- A live client map at the player's position is authoritative. Do not pick an overlapping zone.
function D.PlayerPoint()
    if not C_Map then return end
    local map=read(C_Map.GetBestMapForUnit,"player")
    if not id(map) then return end
    local v=read(C_Map.GetPlayerMapPosition,map,"player")
    local x,y=read(xy,v)
    return D.Point(map,x,y,"Your location"),x,y
end

function D.ReadTaxiMap(map,faction)
    local list=read(C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap,map)
    local e=Enum and Enum.FlightPathFaction
    if type(list)~="table" or not e then return end
    for _,r in ipairs(list) do
        if plain(r) and type(r)=="table" and id(r.nodeID) and label(r.name) and plain(r.faction)
            and plain(r.isUndiscovered) and type(r.isUndiscovered)=="boolean" then
            local f=r.faction==e.Neutral and 3 or (r.faction==e.Alliance and faction==1 and 1)
                or (r.faction==e.Horde and faction==2 and 2)
            local x,y=read(xy,r.position)
            local p=f and D.Point(map,x,y,r.name)
            if p and not D.taxis[r.nodeID] then
                p.id="taxi:"..r.nodeID; p.f=f; p.kind="flight"; p.searchText="flight taxi "..D.ZoneRects[map].name:lower()
                p.discovered=not r.isUndiscovered
                D.taxis[r.nodeID]=p
            end
        end
    end
end

function D.Refresh(faction)
    D.ZoneRects,D.taxis,D.Nodes,D.Edges,D.byId={},{},{},{},{}
    local map=C_Map and read(C_Map.GetBestMapForUnit,"player")
    local visited={}
    local function scan(m)
        if id(m) and not visited[m] then
            visited[m]=true
            if D.OutdoorMap(m) then D.ReadTaxiMap(m,faction) end
        end
    end
    scan(map)
    -- Surveyed endpoints also work when the client's hierarchy is incomplete.
    for _,m in ipairs(K.Survey:FlightMaps(faction)) do scan(m) end
    -- Azeroth's world map ID is only an entry point to the native hierarchy, not a location dataset.
    local kind=Enum and Enum.UIMapType and Enum.UIMapType.Zone
    local zones=kind and C_Map and read(C_Map.GetMapChildrenInfo,947,kind,true)
    if type(zones)=="table" then
        for i=1,math.min(#zones,256) do
            local m=zones[i]
            if plain(m) and type(m)=="table" then scan(m.mapID) end
        end
    end
    local function add(node)
        if not D.byId[node.id] then D.Nodes[#D.Nodes+1]=node; D.byId[node.id]=node end
    end
    for _,node in pairs(D.taxis) do add(node) end
    K.Survey:LoadEdges(faction,add)
    table.sort(D.Nodes,function(a,b) return a.id<b.id end)
end

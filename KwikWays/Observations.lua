-- Local-only observations of explicitly opened vendor/trainer windows.
local _, Kwik = ...
local Observations = { limit = 1000 }
Kwik.Observations = Observations

local function readable(v)
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, v)
        if not ok or secret then return false end
    end
    return true
end
local function finite(v)
    return readable(v) and type(v)=="number" and v==v and math.abs(v)<math.huge
end
local function capture(kind)
    if not (Kwik.db and Kwik.db.settings and Kwik.db.settings.observeNPCs == true
        and type(Kwik.db.Observations)=="table") then return end
    if not (type(IsInInstance)=="function" and type(UnitGUID)=="function" and type(UnitName)=="function"
        and type(time)=="function" and C_Map and type(C_Map.GetBestMapForUnit)=="function"
        and type(C_Map.GetPlayerMapPosition)=="function" and Kwik.GPS) then return end
    local ok, record = pcall(function()
        local instance, instanceType = IsInInstance()
        if not readable(instance) or not readable(instanceType) or instance~=false or instanceType~="none" then return end
        local guid, name = UnitGUID("npc"), UnitName("npc")
        if not readable(guid) or not readable(name) or type(guid)~="string" or type(name)~="string"
            or name=="" or #name>200 then return end
        local npc = guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-[%x]+$")
        if not npc or tonumber(npc)==0 then return end
        local map = C_Map.GetBestMapForUnit("player")
        if not finite(map) then return end
        local pos = C_Map.GetPlayerMapPosition(map,"player")
        if not readable(pos) or not pos then return end
        local x,y=pos:GetXY()
        if not finite(x) or not finite(y) or x<0 or x>1 or y<0 or y>1 then return end
        local stamp=time()
        if not finite(stamp) or stamp<=0 then return end
        local target=Kwik.GPS:LiveCoordinateTarget(map,x,y,name)
        if not target then return end
        return {npcID=tonumber(npc),name=name,kind=kind,map=map,x=x,y=y,
            c=target.c,wx=target.wx,wy=target.wy,seen=stamp}
    end)
    if not ok or not record then return end
    local list=Kwik.db.Observations
    for _, old in ipairs(list) do
        if type(old)=="table" and old.npcID==record.npcID and old.kind==record.kind and old.map==record.map
            and old.x==record.x and old.y==record.y then
            old.name,old.seen,old.c,old.wx,old.wy=record.name,record.seen,record.c,record.wx,record.wy
            return
        end
    end
    while #list>=Observations.limit do table.remove(list,1) end
    list[#list+1]=record
end

local function validRecord(r)
    local d=Kwik.Data
    return type(r)=="table" and d.ID(r.npcID) and d.Label(r.name) and #r.name<=200 and not r.name:find("[%c|]")
        and (r.kind=="vendor" or r.kind=="trainer") and d.ID(r.map) and d.ID(r.seen)
        and finite(r.x) and r.x>=0 and r.x<=1 and finite(r.y) and r.y>=0 and r.y<=1
end

function Observations:ImportLegacy(dest, source)
    if type(source)~="table" or #dest>=self.limit then return end
    local function key(r)
        return string.format("%d:%s:%d:%.17g:%.17g",r.npcID,r.kind,r.map,r.x,r.y)
    end
    local seen={}
    for _,r in ipairs(dest) do if validRecord(r) then seen[key(r)]=true end end
    local newest={}
    for i=#source,math.max(1,#source-self.limit+1),-1 do
        local r=source[i]
        if validRecord(r) then
            local id=key(r)
            if not seen[id] then newest[#newest+1]=r; seen[id]=true end
        end
        if #dest+#newest>=self.limit then break end
    end
    for i=#newest,1,-1 do
        local r=newest[i]
        dest[#dest+1]={npcID=r.npcID,name=r.name,kind=r.kind,map=r.map,x=r.x,y=r.y,seen=r.seen}
    end
end

local mapInventory, projections
local function project(r)
    local d=Kwik.Data
    if mapInventory~=d.ZoneRects then
        mapInventory=d.ZoneRects
        projections=setmetatable({}, {__mode="k"})
    end
    local p=projections[r]
    if not p or p.name~=r.name then
        p=d.Point(r.map,r.x,r.y,r.name)
        projections[r]=p
    end
    return p
end

function Observations:SearchNodes()
    local nodes={}
    local list=Kwik.db and Kwik.db.Observations
    if type(list)~="table" then return nodes end
    for _,r in ipairs(list) do
        local target=validRecord(r) and project(r)
        if target then
            local zone=Kwik.Data.ZoneRects[r.map]
            nodes[#nodes+1]={name=r.name,npcID=r.npcID,kind="observation",source="local-observation",m=r.map,
                observedKind=r.kind,observedAt=r.seen,searchText=("local observed "..r.kind.." "..(zone and zone.name or "")):lower(),
                routeTarget=target}
        end
    end
    return nodes
end
local frame=CreateFrame("Frame")
frame:SetScript("OnEvent",function(_,event)
    if event=="MERCHANT_SHOW" then capture("vendor") elseif event=="TRAINER_SHOW" then capture("trainer") end
end)
for _,event in ipairs({"MERCHANT_SHOW","TRAINER_SHOW"}) do pcall(frame.RegisterEvent,frame,event) end

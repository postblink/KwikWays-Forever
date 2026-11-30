-- Explicit, local-only firsthand survey. No flight selection, imports, group sync or provider writes.
local _, K = ...
local D = K.Data
local S = {}
K.Survey = S
local LIMIT, TAXI_RADIUS = 128, 150
local function build()
    if type(GetBuildInfo)~="function" then return end
    local version,number,_,interface=GetBuildInfo()
    if interface==16001 and D.Label(version) and D.Label(number) then return number end
end
local function now() return D.Read(GetTime) end
local function alive()
    return D.Read(UnitIsDeadOrGhost,"player")==false
        and D.Read(InCombatLockdown)~=true
end
local function endpoint(pos,x,y,taxi) return {map=pos.m,x=x,y=y,taxi=taxi} end
local function near(a,b,r)
    return a and b and a.c==b.c and a.m==b.m and (a.wx-b.wx)^2+(a.wy-b.wy)^2<=r^2
end
local function nameOK(name)
    return D.Label(name) and #name<=48 and not name:find("[%c|]")
end
local function key(a)
    return string.format("%d:%.4f:%.4f",a.map,a.x,a.y)
end

function S:TaxiOpened()
    self.taxi=nil
    if self.active and self.active.mode=="fly" and not self.active.started then self.active=nil end
    if not alive() then return end
    local map=D.Read(GetTaxiMapID)
    local states=Enum and Enum.FlightPathState
    local list=D.ID(map) and D.Read(C_TaxiMap and C_TaxiMap.GetAllTaxiNodes,map)
    if not states or type(list)~="table" then return end
    local current,slots,stamp,ambiguous=nil,{},now(),false
    for _,r in ipairs(list) do
        if D.Plain(r) and type(r)=="table" and D.ID(r.nodeID) and D.Plain(r.state) then
            if r.state==states.Current then
                if current and current~=r.nodeID then ambiguous=true end
                current=r.nodeID
            elseif r.state==states.Reachable and D.ID(r.slotIndex) and D.Plain(r.isMapLayerTransition) and not r.isMapLayerTransition then
                if slots[r.slotIndex]==nil then slots[r.slotIndex]=r.nodeID else slots[r.slotIndex]=false end
            end
        end
    end
    local p,x,y=D.PlayerPoint()
    if not ambiguous and stamp and p and near(p,D.taxis[current],TAXI_RADIUS) then
        self.taxi={from=endpoint(p,x,y,current),slots=slots,stamp=stamp}
    end
end
function S:TakeTaxi(index)
    local a,stamp=self.active,now()
    if not (a and a.mode=="fly" and not a.started and stamp and stamp-a.taxi.stamp<=120 and D.ID(index)) then return end
    if a.taxi.closed and stamp-a.taxi.closed>1 then return end
    local dest=a.taxi.slots[index]
    if not D.ID(dest) or dest==a.taxi.from.taxi then return end
    a.started=stamp; a.expected=dest
    self:Tick()
end
function S:TaxiClosed()
    if self.taxi then self.taxi.closed=now(); self.taxi=nil end
end
function S:Tick()
    local a=self.active
    if a and a.mode=="fly" and a.started and D.Read(UnitOnTaxi,"player")==true then a.sawTaxi=true end
end
function S:Save(a,finish,seconds)
    local rows=K.db.TravelSurvey
    if #rows>=LIMIT then return nil,"Local survey is full." end
    rows[#rows+1]={mode=a.mode,from=a.from,to=finish,seconds=seconds,build=a.build,faction=a.faction,name=a.name}
    K.Engine:Rebuild()
    return true,"Saved one direction. Use /kw survey evidence to review the latest sample."
end
local function validRecord(r,f,b)
    return type(r)=="table" and b and r.build==b and r.faction==f and (f==1 or f==2)
        and D.Finite(r.seconds) and r.seconds>=2 and r.seconds<=3600
        and type(r.from)=="table" and type(r.to)=="table"
end
local function records()
    return {K.db and K.db.TravelSurvey or {},K.TravelSeed or {}}
end
function S:FlightMaps(faction)
    local b,maps=build(),{}
    for _,rows in ipairs(records()) do
        for i=1,math.min(#rows,LIMIT) do
            local r=rows[i]
            if validRecord(r,faction,b) and r.mode=="fly" and D.ID(r.from.map) and D.ID(r.to.map) then
                maps[#maps+1]=r.from.map; maps[#maps+1]=r.to.map
            end
        end
    end
    return maps
end
function S:LoadEdges(faction,add)
    local b,seen=build(),{}
    local function row(r)
        if not validRecord(r,faction,b) then return end
        local a,z=D.Point(r.from.map,r.from.x,r.from.y),D.Point(r.to.map,r.to.x,r.to.y)
        if not a or not z then return end
        if r.mode=="fly" then
            if not (D.ID(r.from.taxi) and D.ID(r.to.taxi) and r.from.taxi~=r.to.taxi) then return end
            local fa,fz=D.taxis[r.from.taxi],D.taxis[r.to.taxi]
            if not (fa and fa.discovered and fz and fz.discovered and near(a,fa,TAXI_RADIUS) and near(z,fz,TAXI_RADIUS)) then return end
            a,z=fa,fz
        elseif r.mode=="boat" and nameOK(r.name) and a.m~=z.m then
            a.name=r.name.." ("..a.name..")"; z.name=r.name.." ("..z.name..")"
            a.kind,z.kind="dock","dock"; a.id,z.id="dock:"..key(r.from),"dock:"..key(r.to)
        else return end
        local route=r.mode..":"..a.id..">"..z.id
        if seen[route] then return end
        seen[route]=true; add(a); add(z)
        D.Edges[#D.Edges+1]={from=a.id,to=z.id,mode=r.mode,seconds=r.seconds,unknownWait=r.mode=="boat"}
    end
    for _,rows in ipairs(records()) do
        for i=math.min(#rows,LIMIT),1,-1 do row(rows[i]) end
    end
end

function S:Command(input)
    local word,name=input:match("^(%S*)%s*(.-)$")
    word=word:lower()
    if word=="cancel" then self.active=nil; return true,"Survey canceled." end
    if word=="status" or word=="" then
        return true,self.active and ("Survey: "..self.active.mode.."; /kw survey land or cancel.")
            or "Survey idle. At a taxi window: /kw survey flight. Before boarding: /kw survey boat <name>."
    end
    if word=="evidence" then
        local rows=K.db.TravelSurvey; local r=rows[#rows]
        if type(r)~="table" or not validRecord(r,r.faction,r.build)
            or not D.Point(r.from.map,r.from.x,r.from.y) or not D.Point(r.to.map,r.to.x,r.to.y) then
            return nil,"No readable recorded survey."
        end
        return true,string.format("Firsthand %s | %s | build %s | faction %d | %d %.4f %.4f taxi %s -> %d %.4f %.4f taxi %s | %ds",
            r.mode,r.name or "taxi",r.build,r.faction,r.from.map,r.from.x,r.from.y,tostring(r.from.taxi or "-"),
            r.to.map,r.to.x,r.to.y,tostring(r.to.taxi or "-"),r.seconds)
    end
    local b,stamp,f=build(),now(),K.Engine:PlayerFaction()
    if not (b and stamp and f and alive()) then return nil,"Survey needs a supported Forever build, outdoor position and a living player outside combat." end
    if D.Read(UnitOnTaxi,"player")~=false then return nil,"Start or finish this survey while off the taxi." end
    local p,x,y=D.PlayerPoint()
    if not p then return nil,"Stand on a verified outdoor map." end
    if word=="flight" or word=="boat" then
        if self.active then return nil,"Finish or cancel the current survey first." end
        if word=="flight" then
            if not self.taxi or stamp-self.taxi.stamp>120 or not near(p,D.taxis[self.taxi.from.taxi],TAXI_RADIUS) then
                return nil,"Open a flight master's taxi window first. A native node match is required."
            end
            self.active={mode="fly",from=self.taxi.from,taxi=self.taxi,build=b,faction=f}
            return true,"Survey armed. Pick a reachable flight normally; use /kw survey land after dismounting."
        end
        if not nameOK(name) then return nil,"Use /kw survey boat <short route name>." end
        self.active={mode="boat",from=endpoint(p,x,y),name=name,started=stamp,build=b,faction=f}
        return true,"Boat sample started. Board normally; use /kw survey land after stepping onto the destination dock."
    end
    if word~="land" then return nil,"Use /kw survey flight, boat <name>, land, cancel, status or evidence." end
    local a=self.active
    if not (a and a.started and a.build==b and a.faction==f) then return nil,"No matching survey in progress." end
    local seconds=math.floor(stamp-a.started+.5)
    if seconds<2 or seconds>3600 then return nil,"Elapsed sample outside the supported range."
    end
    if a.mode=="fly" then
        D.ReadTaxiMap(p.m,f)
        if not a.sawTaxi or not near(p,D.taxis[a.expected],TAXI_RADIUS) then return nil,"Selected taxi landing not confirmed." end
    elseif p.m==a.from.map then return nil,"This survey requires a landing dock on a different outdoor map." end
    local ok,msg=self:Save(a,endpoint(p,x,y,a.expected),seconds)
    if ok then self.active=nil; self.taxi=nil end
    return ok,msg
end

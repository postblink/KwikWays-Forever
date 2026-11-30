-- Optional asynchronously computed walk geometry; the multimodal graph remains separate.
local _, Kwik = ...
local W = {status="disabled", epoch=0}
Kwik.WalkingPath = W
local sqrt,abs=math.sqrt,math.abs
local function finite(n) return type(n)=="number" and n==n and abs(n)<math.huge end
local function distance(a,b)
    if not (a and b and a.c==b.c and finite(a.wx) and finite(a.wy) and finite(b.wx) and finite(b.wy)) then return math.huge end
    return sqrt((a.wx-b.wx)^2+(a.wy-b.wy)^2)
end
local function arrivalDistance(a,b)
    local d=distance(a,b)
    if d<math.huge and finite(a.wz) and finite(b.wz) then return sqrt(d*d+(a.wz-b.wz)^2) end
    return d
end
function W:Clear()
    self.epoch=self.epoch+1
    if self.job and self.provider and type(self.provider.Cancel)=="function" then pcall(self.provider.Cancel,self.job) end
    self.job,self.points,self.index,self.target,self.route,self.provider,self.retryAfter=nil,nil,nil,nil,nil,nil,nil
    self.status="disabled"
end
function W:Engine()
    local metadata=C_AddOns and C_AddOns.GetAddOnMetadata
    if type(metadata)~="function" then return nil,"unsupported provider" end
    local valid,version=pcall(metadata,"Polestar_Nav","Version")
    if not valid or version~="0.3.7.2" then return nil,"unsupported provider" end
    local p=_G.Polestar_NavEngine
    if not p and not self.loadTried and _G.Polestar and not (InCombatLockdown and InCombatLockdown()) then
        self.loadTried=true
        if C_AddOns and type(C_AddOns.LoadAddOn)=="function" then pcall(C_AddOns.LoadAddOn,"Polestar_Nav") end
        p=_G.Polestar_NavEngine
    end
    if type(p)~="table" or type(p.Find)~="function" or type(p.Cancel)~="function" or type(p.Available)~="function" then return nil end
    return p
end

function W:UsesNativeGuidance(route,target)
    if self.route~=route or self.target~=target then return false end
    -- Only availability/contract failures fall back automatically. A result
    -- that explicitly found no usable geometry must not become a shortcut.
    return self.status=="unsupported provider" or self.status=="provider unavailable"
        or self.status=="map unavailable" or self.status=="provider error"
end

function W:Aim(pos)
    if self.status~="found" or not self.points then return nil end
    while self.index<#self.points and arrivalDistance(pos,self.points[self.index])<=8 do self.index=self.index+1 end
    return self.points[self.index]
end
local function distToSegment(p,a,b)
    local vx,vy=b.wx-a.wx,b.wy-a.wy
    local l=vx*vx+vy*vy
    local t=l>0 and ((p.wx-a.wx)*vx+(p.wy-a.wy)*vy)/l or 0
    t=math.max(0,math.min(1,t))
    return sqrt((p.wx-(a.wx+t*vx))^2+(p.wy-(a.wy+t*vy))^2)
end
function W:Update(pos,hud)
    if not (Kwik.db and Kwik.db.settings.walkingPaths) then if self.status~="disabled" then self:Clear() end; return end
    if UnitOnTaxi and UnitOnTaxi("player") then if self.status~="taxi" then self:Clear(); self.status="taxi" end; return end
    local route=Kwik.activeRoute
    local leg=route and hud and hud.route==route and route.legs and route.legs[hud.legIndex]
    local target=leg and leg.mode=="walk" and leg.waypoints and (leg.waypoints[hud.waypoint] or leg.to)
    if not target then if self.route or self.status~="idle" then self:Clear(); self.status="idle" end; return end
    if not (pos and pos.c==target.c and finite(pos.wx) and finite(pos.wy) and finite(target.wx) and finite(target.wy)) then self:Clear(); self.status="position unavailable"; return end
    if self.route~=route or self.target~=target then self:Clear(); self.route,self.target=route,target; self.status="new" end
    if self.status=="found" then
        self:Aim(pos)
        local i=self.index
        if i>1 and distToSegment(pos,self.points[i-1],self.points[i])>12 then
            self:Clear(); self.route,self.target=route,target; self.status="new"
        else return end
    elseif self.status=="pending" then return
    elseif self.status=="replanning" then
        if GetTime and GetTime()<(self.retryAfter or 0) then return end
        self.status="new"
    elseif self.status~="new" and self.status~="combat" then return end
    if InCombatLockdown and InCombatLockdown() then self.status="combat"; return end
    local p,why=self:Engine()
    if not p then self.status=why or "provider unavailable"; return end
    local ok,available=pcall(p.Available,pos.c)
    if not ok or not available then self.status="map unavailable"; return end
    self.epoch=self.epoch+1
    local epoch=self.epoch
    local start={c=pos.c,wx=pos.wx,wy=pos.wy}
    local finish={c=target.c,wx=target.wx,wy=target.wy}
    local faction=UnitFactionGroup and UnitFactionGroup('player')
    local opts={profile=(faction=='Alliance' or faction=='Horde') and faction or nil,style='balanced'}
    local danger=Polestar and Polestar.Nav and Polestar.Nav.danger
    if danger and type(danger.Table)=='function' and type(danger.Level)=='function' then
        local success,tableValue=pcall(function() return danger.Table(danger.Level(),pos.m,target.m) end)
        if success then opts.danger=tableValue end
    end
    self.status="pending"; self.provider=p
    local function callback(points,reason)
        if self.epoch~=epoch or self.route~=route or self.target~=target then return end
        self.job=nil
        local now=Kwik.Engine:PlayerPosition()
        if distance(now,start)>35 then
            self:Clear(); self.route,self.target=route,target; self.status="replanning"
            self.retryAfter=(GetTime and GetTime() or 0)+2
            return
        end
        if type(points)~="table" or points.coarse or #points<2 then self.status=type(reason)=="string" and reason or "invalid path"; return end
        local decoded={}
        for _,v in ipairs(points) do
            if type(v)~="table" or not finite(v.x) or not finite(v.y) or (v.map~=nil and v.map~=target.c) then self.status="invalid path"; return end
            decoded[#decoded+1]={c=target.c,wx=v.x,wy=v.y,wz=v.z,name=target.name}
        end
        if distance(decoded[1],start)>35 or distance(decoded[#decoded],finish)>35 then self.status="invalid path"; return end
        if distToSegment(now,decoded[1],decoded[2])>8 then
            self:Clear(); self.route,self.target=route,target; self.status="replanning"
            self.retryAfter=(GetTime and GetTime() or 0)+2
            return
        end
        self.points,self.index,self.status=decoded,2,"found"
    end
    local success,job=pcall(p.Find,pos.c,{x=pos.wx,y=pos.wy,z=finite(pos.wz) and pos.wz or nil},{x=target.wx,y=target.wy,z=finite(target.wz) and target.wz or nil},callback,opts)
    if not success or (not job and self.status=="pending") then self.status="provider error"; return end
    if self.status=="pending" and self.epoch==epoch then self.job=job end
end

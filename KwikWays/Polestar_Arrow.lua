-- Temporarily route Polestar's guide arrow without discarding the guide waypoint.
local _, Kwik = ...
local Bridge = { owner = "KwikWays", status = "off" }
Kwik.PolestarArrow = Bridge

local function finite(n) return type(n)=="number" and n==n and math.abs(n)<math.huge end
local function provider()
    local nav = _G.Polestar and _G.Polestar.Nav
    local api = nav and nav.API
    if type(api) ~= "table" or api.version ~= 1 or type(api.Active) ~= "function"
        or type(api.Navigate) ~= "function" or type(api.Cancel) ~= "function"
        or type(nav.IsHeld) ~= "function" or type(nav.IsOverride) ~= "function"
        or type(nav.GetTarget) ~= "function" or type(nav.RegisterModule) ~= "function" then return nil end
    return api, nav
end
local function mapPoint(target)
    if type(target) ~= "table" or not (finite(target.wx) and finite(target.wy) and finite(target.c)) then return nil end
    local map = target.m
    if not (finite(map) and map > 0 and map % 1 == 0) then return nil end
    local x,y = Kwik.GPS:WorldToMapTarget(map,target)
    if not (finite(x) and finite(y) and x>=0 and x<=1 and y>=0 and y<=1) then return nil end
    return map,x,y
end

local function waypoint()
    local settings=Kwik.db and Kwik.db.settings
    if not settings or not settings.polestarArrow then return nil,nil,nil,nil,"off" end
    if UnitOnTaxi and UnitOnTaxi("player") then return nil,nil,nil,nil,"in transit" end
    local route,hud=Kwik.activeRoute,Kwik.HUD
    local leg=route and hud and hud.route==route and route.legs and route.legs[hud.legIndex]
    local target=leg and leg.mode=="walk" and leg.waypoints and (leg.waypoints[hud.waypoint] or leg.to)
    if target and settings.walkingPaths then
        local path=Kwik.WalkingPath
        if not path or path.route~=route or path.target~=target then target=nil
        else
            local goal=target
            target=path:Aim(Kwik.Engine:PlayerPosition())
            -- Path points carry no map of their own: project them on the goal's map, in the goal's frame.
            if target then
                target={c=target.c,wx=target.wx,wy=target.wy,m=goal.m,name=target.name,coordinateFrame=goal.coordinateFrame}
            end
        end
    end
    if not target then return nil,nil,nil,nil,"no walking waypoint" end
    local map,x,y=mapPoint(target)
    if not map then return nil,nil,nil,nil,"waypoint has no valid map coordinates" end
    return target,map,x,y
end

local function isGuideOrFree(active, owner, nav)
    return not active or (owner == nil and not nav.IsOverride())
end

local function cooperatingRXP(owner)
    local rxp = _G.RXPPolestarBridge
    return owner == "RXPPolestarBridge" and type(rxp)=="table" and rxp.KwikWaysHandoff == true
end

function Bridge:WantsArrow()
    if self.yielded or self.cleanupPending then return false end
    local ok,wants=pcall(function()
        local api,nav=provider()
        if not api or nav.IsHeld() or (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then return false end
        local active,owner=api.Active()
        if not (isGuideOrFree(active,owner,nav) or cooperatingRXP(owner)
            or (owner==self.owner and self.lease and nav.GetTarget()==self.lease)) then return false end
        return waypoint() ~= nil
    end)
    return ok and wants
end

function Bridge:Reset()
    self.yielded, self.yieldReason = false, nil
end

-- API ownership alone can be misattributed during reentrant SetTarget.
local function observe(self, nav)
    if self.observedNav==nav then return end
    self.observedNav=nil; self.observer=nil
    self.lease=nil; self.sent=nil; self.cleanupPending=nil
    local module={}
    module.OnTarget=function(_, target)
        if self.observedNav==nav and self.observer==module and self.transaction then
            local t=self.transaction
            t.count=t.count+1; t.target=target
            if not nav.IsHeld() then
                t.unheldCount=(t.unheldCount or 0)+1; t.unheldTarget=target
            end
        end
    end
    nav.RegisterModule(module)
    self.observer=module; self.observedNav=nav
end
local function abandon(self, reason)
    self.lease=nil; self.sent=nil; self.cleanupPending=nil
    self.yielded=true; self.yieldReason=reason; self.status=reason
end
local function leased(self, api, nav)
    local active,owner=api.Active()
    return active and owner==self.owner and self.lease and nav.GetTarget()==self.lease
end
local function cleanup(self, api, nav)
    if not leased(self,api,nav) then
        abandon(self,"yielded to another target"); return false
    end
    self.cleanupPending=true
    local ok,removed=pcall(api.Cancel,self.owner)
    if not ok or not removed then
        if not leased(self,api,nav) then abandon(self,"yielded to another target")
        else self.status="Polestar cleanup pending" end
        return false
    end
    self.lease=nil; self.sent=nil; self.cleanupPending=nil
    -- ReleaseTarget can synchronously invoke callbacks that set another target.
    local active,owner=api.Active()
    if not isGuideOrFree(active,owner,nav) then abandon(self,"yielded to another target"); return false end
    return true
end
function Bridge:SyncUnsafe()
    local api,nav=provider()
    if not api then self.status="Polestar navigation unavailable"; return end
    observe(self,nav)
    if nav.IsHeld() or (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then
        self.status="paused for corpse guidance"; return
    end
    if self.lease and not leased(self,api,nav) then
        -- Polestar drops its override on a guide step change. The underlying
        -- guide (or the free arrow) isn't a manual takeover or another owner.
        local active,owner=api.Active()
        if not isGuideOrFree(active,owner,nav) then abandon(self,"yielded to another target"); return end
        self.lease=nil; self.sent=nil; self.cleanupPending=nil
    end
    if self.cleanupPending and not cleanup(self,api,nav) then return end
    local ok,target,map,x,y,reason=pcall(waypoint)
    if not ok then target,reason=nil,"waypoint lookup failed" end
    local active,owner=api.Active()
    if not target then
        if self.lease and not cleanup(self,api,nav) then return end
        self.status=reason; return
    end
    if self.yielded then self.status=self.yieldReason or "yielded to another target"; return end
    if cooperatingRXP(owner) then
        self.status="waiting for RestedXP bridge"; return
    end
    if not self.lease and not isGuideOrFree(active,owner,nav) then
        abandon(self,"yielded to "..tostring(owner or "another target")); return
    end
    if self.sent and self.sent.map==map and self.sent.x==x and self.sent.y==y then self.status="following"; return end
    local old=self.lease
    local tx={count=0}; self.transaction=tx
    local navigated,accepted=pcall(api.Navigate,self.owner,map,x,y,target.name or "KwikWays waypoint")
    self.transaction=nil
    -- Only a successful, narrowly observed transaction supplies a candidate.
    -- A hold masks it until resume; recheck identity and owner before cancel.
    if nav.IsHeld() or (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then
        local pending
        if navigated and accepted and tx.unheldCount==1 and (tx.count==1 or tx.count==2 and nav.IsHeld()) then pending=tx.unheldTarget
        elseif not tx.unheldCount then pending=old end
        if pending then
            self.lease=pending; self.cleanupPending=true; self.yielded=true
            self.yieldReason="Polestar interrupted; retry with /kw polestar on"
            self.status="paused for corpse guidance"
        else
            abandon(self,"Polestar ownership uncertain; retry with /kw polestar on")
        end
        return
    end
    local current=nav.GetTarget()
    local visible,currentOwner=api.Active()
    if tx.count==1 and tx.target and tx.target==current and visible and currentOwner==self.owner then
        self.lease=current
    elseif tx.count==0 and old and current==old and visible and currentOwner==self.owner then
        self.lease=old
    else
        abandon(self,"Polestar ownership uncertain; retry with /kw polestar on"); return
    end
    if not navigated or not accepted then
        self.yielded=true
        self.yieldReason=navigated and "Polestar rejected waypoint; retry with /kw polestar on" or "Polestar API error; retry with /kw polestar on"
        self.cleanupPending=true
        if not nav.IsHeld() and not (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then cleanup(self,api,nav) end
        self.status=navigated and self.yieldReason or "Polestar API error"; return
    end
    if tx.count~=1 then abandon(self,"Polestar ownership uncertain; retry with /kw polestar on"); return end
    self.sent={map=map,x=x,y=y}; self.status="following"
end
function Bridge:Sync()
    if self.syncing then self.resync=true; return end
    self.syncing=true
    local ok=pcall(self.SyncUnsafe,self)
    if ok and self.resync then
        self.resync=nil
        ok=pcall(self.SyncUnsafe,self)
    end
    self.syncing=nil
    if not ok then self.status="Polestar API error" end
end

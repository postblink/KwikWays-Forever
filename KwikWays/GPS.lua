-- Ordered, session-only GPS stops.
local _, Kwik = ...
local GPS = { stops = {} }
Kwik.GPS = GPS

-- Polestar's optional Codex owns its own reference data and coordinate frames.
-- Keep destinations separate from the travel graph; each is a virtual endpoint.
local PROFESSIONS = {
    {171,"Alchemy"}, {164,"Blacksmithing"}, {185,"Cooking"}, {333,"Enchanting"},
    {202,"Engineering"}, {129,"First Aid"}, {356,"Fishing"}, {182,"Herbalism"},
    {165,"Leatherworking"}, {186,"Mining"}, {393,"Skinning"}, {197,"Tailoring"},
}

function GPS:LoadProfessionNPCs()
    if self.professionNPCs then return true end
    if InCombatLockdown and InCombatLockdown() then return nil, "combat" end
    local p = _G.Polestar
    local codex, compat = p and p.Codex, p and p.Compat
    if not (codex and type(codex.Load) == "function" and type(codex.WithRole) == "function"
        and type(codex.Npc) == "function" and compat and type(compat.MapToWorld) == "function") then return nil, "unavailable" end
    local ok, loaded, reason = pcall(codex.Load)
    if not ok or not loaded then return nil, reason or "unavailable" end
    local result = {}
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local side = faction == "Alliance" and "A" or (faction == "Horde" and "H" or nil)
    local success = pcall(function()
        for _, profession in ipairs(PROFESSIONS) do
            local line, label = profession[1], profession[2]
            for _, id in ipairs(codex.WithRole("trainer:" .. line) or {}) do
                local npc = codex.Npc(id)
                if npc and type(npc.name) == "string" and not npc.instance
                    and (npc.faction == nil or npc.faction == "AH" or (side and type(npc.faction) == "string" and npc.faction:find(side, 1, true))) then
                    local seen = {}
                    for _, spawn in ipairs(npc.spawns or {}) do
                        if type(spawn) == "table" and type(spawn.map) == "number" and type(spawn.x) == "number" and type(spawn.y) == "number"
                            and spawn.x >= 0 and spawn.x <= 100 and spawn.y >= 0 and spawn.y <= 100 then
                            local converted, c, wx, wy = pcall(compat.MapToWorld, spawn.map, spawn.x, spawn.y, spawn.f)
                            if converted and (c == 0 or c == 1) and type(wx) == "number" and type(wy) == "number"
                                and wx == wx and wy == wy and math.abs(wx) < math.huge and math.abs(wy) < math.huge then
                                local duplicate = false
                                for _, point in ipairs(seen) do
                                    if point.c == c and (point.wx - wx)^2 + (point.wy - wy)^2 < 2500 then duplicate = true; break end
                                end
                                if not duplicate then
                                    seen[#seen + 1] = {c=c, wx=wx, wy=wy}
                                    local zone = Kwik.Data.ZoneRects[spawn.map]
                                    local name = npc.name
                                    local target = {c=c, wx=wx, wy=wy, m=spawn.map, name=name}
                                    result[#result + 1] = { id="trainer:" .. line .. ":" .. id .. ":" .. spawn.map .. ":" .. spawn.x .. ":" .. spawn.y, npcID=id,
                                        name=name, kind="profession", profession=label, title=npc.subName, m=spawn.map,
                                        f=npc.faction == "A" and 1 or (npc.faction == "H" and 2 or 3), routeTarget=target,
                                        searchText=table.concat({ label .. " trainer profession", npc.subName or "", zone and zone.name or "" }, " "):lower() }
                                end
                            end
                        end
                    end
                end
            end
        end
    end)
    if not success then return nil, "provider error" end
    if #result == 0 then return nil, "empty" end
    self.professionNPCs = result
    return true
end

-- Reference roles are read from the optional provider, not copied into the addon.
local VENDOR_ROLES = {
    {"vendor", "vendor merchant"}, {"sells:food", "food drink"},
    {"sells:general", "general goods"}, {"sells:arrows", "arrows ammunition"},
    {"sells:bullets", "bullets ammunition"}, {"sells:ranged", "ranged bows guns"},
}
local function finiteVendor(n) return type(n)=="number" and n==n and math.abs(n)<math.huge end
function GPS:LoadVendorNPCs()
    if self.vendorComplete then return true end
    if self.vendorIndexing then return true, "indexing" end
    if InCombatLockdown and InCombatLockdown() then return nil,"combat" end
    local p=_G.Polestar
    local codex,compat=p and p.Codex,p and p.Compat
    if not (codex and type(codex.Load)=="function" and type(codex.WithRole)=="function"
        and type(codex.Npc)=="function" and compat and type(compat.MapToWorld)=="function"
        and C_Timer and type(C_Timer.After)=="function") then return nil,"unavailable" end
    local ok,loaded=pcall(codex.Load)
    if not ok or not loaded then return nil,"unavailable" end
    local ids,lookup={},{}
    ok=pcall(function()
        for _,role in ipairs(VENDOR_ROLES) do
            for _,id in ipairs(codex.WithRole(role[1]) or {}) do
                if type(id)=="number" then
                    if not lookup[id] then lookup[id]={id=id,labels={}}; ids[#ids+1]=lookup[id] end
                    lookup[id].labels[#lookup[id].labels+1]=role[2]
                end
            end
        end
    end)
    if not ok then return nil,"provider error" end
    local faction=UnitFactionGroup and UnitFactionGroup("player")
    local side=faction=="Alliance" and "A" or (faction=="Horde" and "H" or nil)
    local result,at={},1
    self.vendorNPCs=result; self.vendorIndexing=true; self.vendorStatus="indexing"
    local function step()
        if not self.vendorIndexing then return end
        if InCombatLockdown and InCombatLockdown() then
            self.vendorIndexing=false; self.vendorNPCs=nil; self.vendorStatus="combat"
            if Kwik.GPSPanel and Kwik.GPSPanel.frame and Kwik.GPSPanel.frame:IsShown() then Kwik.GPSPanel:Refresh() end
            return
        end
        local stop=math.min(at+29,#ids)
        for i=at,stop do
            local entry=ids[i]
            local success,npc=pcall(codex.Npc,entry.id)
            if success and type(npc)=="table" and type(npc.name)=="string" and npc.name~=""
                and (not npc.instance or npc.instance=="")
                and (npc.faction==nil or npc.faction=="AH" or (side and npc.faction==side)) then
                local seen={}
                for _,spawn in ipairs(type(npc.spawns)=="table" and npc.spawns or {}) do
                    if type(spawn)=="table" and type(spawn.map)=="number" and finiteVendor(spawn.x) and finiteVendor(spawn.y)
                        and spawn.x>=0 and spawn.x<=100 and spawn.y>=0 and spawn.y<=100 then
                        local converted,c,wx,wy=pcall(compat.MapToWorld,spawn.map,spawn.x,spawn.y,spawn.f)
                        if converted and (c==0 or c==1) and finiteVendor(wx) and finiteVendor(wy) then
                            local duplicate=false
                            for _,point in ipairs(seen) do if point.c==c and (point.wx-wx)^2+(point.wy-wy)^2<2500 then duplicate=true; break end end
                            if not duplicate then
                                seen[#seen+1]={c=c,wx=wx,wy=wy}
                                local zone=Kwik.Data.ZoneRects and Kwik.Data.ZoneRects[spawn.map]
                                local title=type(npc.subName)=="string" and npc.subName or ""
                                local labels=table.concat(entry.labels," ")
                                local target={c=c,wx=wx,wy=wy,m=spawn.map,name=npc.name}
                                result[#result+1]={id="vendor:"..entry.id..":"..spawn.map..":"..spawn.x..":"..spawn.y,
                                    npcID=entry.id,name=npc.name,kind="vendor",title=title,m=spawn.map,
                                    f=npc.faction=="A" and 1 or (npc.faction=="H" and 2 or (npc.faction=="AH" and 3 or nil)),
                                    routeTarget=target,searchText=("vendor merchant "..labels.." "..title.." "..(zone and zone.name or "")):lower()}
                            end
                        end
                    end
                end
            end
        end
        at=stop+1
        if at<=#ids then C_Timer.After(0,step) else
            self.vendorIndexing=false; self.vendorComplete=true; self.vendorStatus=nil
            if Kwik.GPSPanel and Kwik.GPSPanel.frame and Kwik.GPSPanel.frame:IsShown() then Kwik.GPSPanel:Refresh() end
        end
    end
    C_Timer.After(0,step)
    return true,"indexing"
end

-- Index names only. Decode and convert matching records lazily, not all spawns on open.
function GPS:LoadNPCIndex()
    if self.npcIndex then return true end
    if InCombatLockdown and InCombatLockdown() then return nil, "combat" end
    local p = _G.Polestar
    local codex, compat = p and p.Codex, p and p.Compat
    if not (codex and type(codex.Load) == "function" and type(codex.Each) == "function"
        and type(codex.Npc) == "function" and compat and type(compat.MapToWorld) == "function") then return nil, "unavailable" end
    local ok, loaded = pcall(codex.Load)
    if not ok or not loaded then return nil, "unavailable" end
    local index, seen = {}, {}
    ok = pcall(function()
        for _, kind in ipairs({"npc", "rare"}) do
            codex.Each(kind, function(id, name)
                if type(id) == "number" and type(name) == "string" and name ~= "" and not seen[id] then
                    seen[id] = true
                    index[#index + 1] = {id=id, name=name, lower=name:lower()}
                end
            end)
        end
    end)
    if not ok or #index == 0 then return nil, "unavailable" end
    self.npcIndex, self.npcCache, self.npcProvider = index, {}, {codex=codex, compat=compat}
    return true
end

function GPS:NPCPositions(entry)
    if self.npcCache[entry.id] then return self.npcCache[entry.id] end
    local positions = {}
    local provider = self.npcProvider
    local ok, npc = pcall(provider.codex.Npc, entry.id)
    if ok and type(npc) == "table" and not npc.instance and type(npc.spawns) == "table" then
        for _, spawn in ipairs(npc.spawns) do
            if type(spawn) == "table" and type(spawn.map) == "number" and type(spawn.x) == "number" and type(spawn.y) == "number"
                and spawn.x >= 0 and spawn.x <= 100 and spawn.y >= 0 and spawn.y <= 100 then
                local converted, c, wx, wy = pcall(provider.compat.MapToWorld, spawn.map, spawn.x, spawn.y, spawn.f)
                if converted and (c == 0 or c == 1) and type(wx) == "number" and type(wy) == "number"
                    and wx == wx and wy == wy and math.abs(wx) < math.huge and math.abs(wy) < math.huge then
                    local target = {c=c, wx=wx, wy=wy, m=spawn.map, name=entry.name}
                    positions[#positions + 1] = {id="npc:" .. entry.id .. ":" .. spawn.map .. ":" .. spawn.x .. ":" .. spawn.y,
                        npcID=entry.id, name=entry.name, kind="npc", title=npc.subName, rare=npc.rare,
                        m=spawn.map, routeTarget=target}
                end
            end
        end
    end
    self.npcCache[entry.id] = positions
    return positions
end

-- Query only known outdoor zone maps. The client exposes discovered entrances,
-- not a complete catalogue or a reliable dungeon/raid classification.
local function entranceSecret(v) return issecretvalue and issecretvalue(v) or false end
local function entranceFinite(n) return not entranceSecret(n) and type(n)=="number" and n==n and math.abs(n)<math.huge end
function GPS:LoadEntrances()
    local get=C_EncounterJournal and C_EncounterJournal.GetDungeonEntrancesForMap
    self.clientEntrances={}
    if type(get)~="function" or not (C_Map and type(C_Map.GetWorldPosFromMapPos)=="function" and type(CreateVector2D)=="function") then return nil,"unavailable" end
    local mapSuccess,mapFailure,conversionSuccess,conversionFailure=0,0,0,0
    local maps,byPoi={},{}
    local function liveWorld(map,rect,x,y)
        local ok,c,wx,wy=pcall(function()
            local v=CreateVector2D(x,y)
            if entranceSecret(v) or not v then return end
            local continent,pos=C_Map.GetWorldPosFromMapPos(map,v)
            if entranceSecret(continent) or entranceSecret(pos) or continent~=rect.c or not pos then return end
            local a,b=pos:GetXY()
            return continent,a,b
        end)
        if ok and not entranceSecret(c) and c==rect.c and entranceFinite(wx) and entranceFinite(wy) then return c,wx,wy end
    end
    for map,rect in pairs(Kwik.Data.ZoneRects or {}) do
        if type(map)=="number" and type(rect)=="table" and (rect.c==0 or rect.c==1) then maps[#maps+1]=map end
    end
    table.sort(maps)
    for _,map in ipairs(maps) do
        local rect=Kwik.Data.ZoneRects[map]
        if type(map)=="number" and type(rect)=="table" and (rect.c==0 or rect.c==1) then
            local ok,list=pcall(get,map)
            if ok and not entranceSecret(list) and type(list)=="table" then
                mapSuccess=mapSuccess+1
                for index,e in ipairs(list) do
                    local valid,name,x,y,poi=pcall(function()
                        if entranceSecret(e) or type(e)~="table" then return end
                        local pos=e.position
                        if entranceSecret(pos) or type(pos)~="table" then return end
                        local x,y
                        if type(pos.GetXY)=="function" then x,y=pos:GetXY() else x,y=pos.x,pos.y end
                        return e.name,x,y,e.areaPoiID
                    end)
                    if valid and not entranceSecret(name)
                        and type(name)=="string" and name~="" and entranceFinite(x) and entranceFinite(y)
                        and x>=0 and x<=1 and y>=0 and y<=1 then
                        local c,wx,wy=liveWorld(map,rect,x,y)
                        if c~=nil then
                            conversionSuccess=conversionSuccess+1
                            if not entranceFinite(poi) or poi<=0 or poi%1~=0 then poi=nil end
                            local duplicate
                            if poi then
                                for _,existing in ipairs(byPoi[poi] or {}) do
                                    local t=existing.routeTarget
                                    if t.c==c and math.abs(t.wx-wx)<=0.1 and math.abs(t.wy-wy)<=0.1 then duplicate=existing; break end
                                end
                            end
                            local zone=type(rect.name)=="string" and rect.name:lower() or ""
                            if duplicate then
                                duplicate.searchText=duplicate.searchText.." "..zone.." "..name:lower()
                            else
                                local target={c=c,wx=wx,wy=wy,m=map,name=name,coordinateFrame="live"}
                                local node={id="client-instance:"..map..":"..index,
                                    name=name,kind="instance",m=map,routeTarget=target,
                                    source="client",searchText="dungeon instance entrance "..zone}
                                self.clientEntrances[#self.clientEntrances+1]=node
                                if poi then byPoi[poi]=byPoi[poi] or {}; byPoi[poi][#byPoi[poi]+1]=node end
                            end
                        else
                            conversionFailure=conversionFailure+1
                        end
                    else
                        conversionFailure=conversionFailure+1
                    end
                end
            else
                mapFailure=mapFailure+1
            end
        end
    end
    if mapSuccess==0 or (conversionFailure>0 and conversionSuccess==0) then return nil,"unavailable" end
    if conversionSuccess==0 then
        local usable=false
        for _,map in ipairs(maps) do
            if liveWorld(map,Kwik.Data.ZoneRects[map],0.5,0.5)~=nil then usable=true; break end
        end
        if not usable then return nil,"unavailable" end
    end
    if mapFailure>0 or conversionFailure>0 then return true,"partial" end
    return true
end

function GPS:LoadPolestarEntrances()
    self.polestarEntrances={}
    if InCombatLockdown and InCombatLockdown() then return nil,"combat" end
    local p=_G.Polestar
    local d,compat=p and p.Dungeons,p and p.Compat
    if not (d and type(d.Load)=="function" and type(d.List)=="function" and type(d.Entrance)=="function"
        and compat and type(compat.MapToWorld)=="function") then return nil,"unavailable" end
    local ok,loaded,reason=pcall(d.Load)
    if not ok then return nil,"provider error" end
    if not loaded then return nil,reason or "unavailable" end
    local listed,list=pcall(d.List)
    if not listed or type(list)~="table" then return nil,"provider error" end
    local successes,failures=0,0
    for _,entry in ipairs(list) do
        local accepted=false
        if type(entry)=="table" and type(entry.key)=="string" and entry.key~=""
            and type(entry.name)=="string" and entry.name~="" then
            local got,map,x,y,frame=pcall(d.Entrance,entry.key)
            local rect=got and entranceFinite(map) and Kwik.Data.ZoneRects and Kwik.Data.ZoneRects[map]
            if type(rect)=="table" and (rect.c==0 or rect.c==1) and entranceFinite(x) and entranceFinite(y)
                and x>=0 and x<=100 and y>=0 and y<=100 then
                local converted,c,wx,wy=pcall(compat.MapToWorld,map,x,y,frame)
                if converted and c==rect.c and entranceFinite(wx) and entranceFinite(wy) then
                    local category=(entry.kind=="dungeon" or entry.kind=="raid") and entry.kind or "instance"
                    local target={c=c,wx=wx,wy=wy,m=map,name=entry.name}
                    self.polestarEntrances[#self.polestarEntrances+1]={id="polestar-instance:"..entry.key,
                        name=entry.name,kind="instance",instanceKind=category,m=map,routeTarget=target,
                        source="polestar",searchText=(category.." instance entrance "..(rect.name or "")):lower()}
                    accepted=true
                end
            end
        end
        if accepted then successes=successes+1 else failures=failures+1 end
    end
    if failures>0 and successes==0 then return nil,"unavailable" end
    if failures>0 then return true,"partial" end
    return true
end

function GPS:Search(query)
    query = (query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local matches, ranked = {}, {}
    if query == "" then return matches end
    local engine = Kwik.Engine
    local player = engine:PlayerPosition()
    local function finite(n)
        return type(n) == "number" and n == n and math.abs(n) < math.huge
    end
    local function distanceSquared(node)
        local pos = node.routeTarget or node
        if not (player and type(pos) == "table" and player.c ~= nil and pos.c == player.c
            and finite(player.wx) and finite(player.wy) and finite(pos.wx) and finite(pos.wy)) then return nil end
        local dx, dy = pos.wx - player.wx, pos.wy - player.wy
        local distance = dx * dx + dy * dy
        return finite(distance) and distance or nil
    end
    local aliasId = Kwik.Data.Aliases and Kwik.Data.Aliases[query]
    local function consider(node)
        local name = (node.name or ""):lower()
        local rank
        if name == query then rank = 1
        elseif node.id == aliasId and engine.index[aliasId] and engine.nodes[engine.index[aliasId]] == node then rank = 2
        elseif name:sub(1, #query) == query then rank = 3
        elseif name:find(query, 1, true) then rank = 4
        elseif node.searchText then
            local searchable = name .. " " .. node.searchText
            local all = true
            for word in query:gmatch("%S+") do
                if not searchable:find(word, 1, true) then all = false; break end
            end
            if all then rank = 5 end
        end
        if rank then ranked[#ranked + 1] = { node = node, rank = rank, name = name, distance = distanceSquared(node) } end
    end
    for _, node in ipairs(engine.nodes) do consider(node) end
    for _, node in ipairs(self.clientEntrances or {}) do consider(node) end
    for _, node in ipairs(self.polestarEntrances or {}) do consider(node) end

    for _, node in ipairs(self.professionNPCs or {}) do consider(node) end
    if Kwik.Observations then
        for _, node in ipairs(Kwik.Observations:SearchNodes()) do consider(node) end
    end
    local matchedTrainers={}
    for _,entry in ipairs(ranked) do if entry.node.kind=="profession" and entry.node.npcID then
        local id=entry.node.npcID
        matchedTrainers[id]=matchedTrainers[id] or {}
        matchedTrainers[id][#matchedTrainers[id]+1]=entry.node
    end end
    for _, node in ipairs(self.vendorNPCs or {}) do
        local duplicate=false
        local v=node.routeTarget
        for _,existing in ipairs(matchedTrainers[node.npcID] or {}) do
            local t=existing.routeTarget
            if t and v and t.c==v.c
                and finite(t.wx) and finite(t.wy) and finite(v.wx) and finite(v.wy)
                and (t.wx-v.wx)^2+(t.wy-v.wy)^2<2500 then duplicate=true; break end
        end
        if not duplicate then consider(node) end
    end
    -- Very short queries would decode thousands of irrelevant records on a keystroke.
    if #query >= 2 and self.npcIndex then
        local groups, trainerIDs = {}, {}
        for _, entry in ipairs(ranked) do
            if (entry.node.kind == "profession" or entry.node.kind == "vendor") and entry.node.npcID then trainerIDs[entry.node.npcID] = true end
        end
        for _, entry in ipairs(self.npcIndex) do
            if not trainerIDs[entry.id] and entry.lower:find(query, 1, true) then
                for _, node in ipairs(self:NPCPositions(entry)) do
                    local d = distanceSquared(node)
                    local previous = groups[entry.lower]
                    if not previous or (d ~= nil and (previous.distance == nil or d < previous.distance)) then
                        groups[entry.lower] = {node=node, distance=d}
                    end
                end
            end
        end
        for _, group in pairs(groups) do consider(group.node) end
    end
    table.sort(ranked, function(a, b)
        if a.distance and b.distance and a.distance ~= b.distance then return a.distance < b.distance end
        if (a.distance ~= nil) ~= (b.distance ~= nil) then return a.distance ~= nil end
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.name ~= b.name then return a.name < b.name end
        return tostring(a.node.id or "") < tostring(b.node.id or "")
    end)
    for _, entry in ipairs(ranked) do matches[#matches + 1] = entry.node end
    return matches
end

-- Project on the requested native zone; no guessed parent-map coordinates.
function GPS:LiveCoordinateTarget(map, x, y, name)
    if not entranceFinite(map) or map%1~=0 or not entranceFinite(x) or not entranceFinite(y)
        or x<0 or x>1 or y<0 or y>1 then return nil,"Invalid map or normalized coordinates." end
    local point=Kwik.Data.Point(map,x,y,name)
    if not point then return nil,"No verified outdoor map projection." end
    return point
end

-- Only targets originating in the live map frame use the live inverse.
-- Legacy and optional-provider targets keep their existing static semantics.
function GPS:WorldToMapTarget(map,target)
    if type(target)~="table" then return nil end
    if target.coordinateFrame~="live" then
        return Kwik.Data.WorldToMap(map,target.c,target.wx,target.wy)
    end
    if not (entranceFinite(map) and entranceFinite(target.c) and entranceFinite(target.wx) and entranceFinite(target.wy)
        and C_Map and type(C_Map.GetMapPosFromWorldPos)=="function" and type(CreateVector2D)=="function") then return nil end
    local ok,resolved,x,y=pcall(function()
        local resolvedMap,position=C_Map.GetMapPosFromWorldPos(target.c,CreateVector2D(target.wx,target.wy),map)
        if entranceSecret(resolvedMap) or entranceSecret(position) or resolvedMap~=map or not position then return end
        local x,y=position:GetXY()
        return resolvedMap,x,y
    end)
    if ok and resolved==map and entranceFinite(x) and entranceFinite(y) then return x,y end
end

-- Review pasted NPCs without changing the itinerary. Codex records expose map
-- zones but not reliable settlement names, so the typed settlement is unverified.
local function trimBulk(value)
    return (value or ""):gsub("^%s+", ""):gsub("%s+$", "")
end
function GPS:ReviewBulk(input)
    local loaded, why = self:LoadNPCIndex()
    local rows = {}
    local currentMap
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
        if ok then currentMap = map end
    end
    input = (input or ""):gsub("\r\n", "\n"):gsub("\r", "\n")
    for raw in (input .. "\n"):gmatch("(.-)\n") do
        local line = trimBulk(raw)
        if line ~= "" then
            local row = { text=line, status="missing" }
            local npc, rest = line:match("^([^,]+),%s*(.+)$")
            local location, zone
            if rest then location, zone = rest:match("^(.-)%s*%(([^()]*)%)%s*$") end
            npc, location, zone = trimBulk(npc), trimBulk(location), trimBulk(zone)
            local mapText, pair=line:match("^[Mm][Aa][Pp]%s+(%d+)%s*:%s*(.*)$")
            local coordinateLike=(npc=="" or location=="" or zone=="") and
                (mapText or line:match("^[%d%+%-%.]") or line:lower():match("^map%s"))
            if coordinateLike then
                row.status="invalid"
                local sx,sy=(pair or line):match("^%s*([%d%.]+)%s*,%s*([%d%.]+)%s*$")
                local function validDecimal(s)
                    return s and (s:match("^%d+$") or s:match("^%d*%.%d+$"))
                end
                local x,y=tonumber(sx),tonumber(sy)
                if not validDecimal(sx) or not validDecimal(sy) or not entranceFinite(x) or not entranceFinite(y) then
                    row.reason="Use two numeric percentages separated by one comma."
                elseif x>100 or y>100 then row.reason="Percentages must be between 0 and 100."
                else
                    local map=mapText and tonumber(mapText) or currentMap
                    if not entranceFinite(map) or map%1~=0 then row.reason="Current player map unavailable. Use map <uiMapID>: x, y."
                    else
                        local rect=Kwik.Data.OutdoorMap(map)
                        local name=(rect and rect.name or ("map "..tostring(map))).." ("..sx..", "..sy.."%)"
                        local target,err=self:LiveCoordinateTarget(map,x/100,y/100,name)
                        if not target then row.reason=err..(not mapText and " Use map <uiMapID>: x, y for another zone." or "")
                        else
                            row.status="match"; row.coordinate=true; row.zone=rect and rect.name; row.map=map
                            row.node={name=name,kind="coordinate",m=map,routeTarget=target}
                        end
                    end
                end
            elseif not loaded then row.status="unavailable"; row.reason=why
            elseif npc=="" or location=="" or zone=="" then row.status="format"; row.reason="Use NPC, settlement (zone) or x, y percentages."
            else
                local candidates = {}
                for _, entry in ipairs(self.npcIndex) do
                    if entry.lower == npc:lower() then
                        for _, node in ipairs(self:NPCPositions(entry)) do
                            local map = Kwik.Data.ZoneRects and Kwik.Data.ZoneRects[node.m]
                            if map and type(map.name)=="string" and map.name:lower()==zone:lower() then
                                local duplicate=false
                                for _, existing in ipairs(candidates) do
                                    local a,b=existing.routeTarget,node.routeTarget
                                    if existing.npcID==node.npcID and a and b and a.c==b.c
                                        and (a.wx-b.wx)^2+(a.wy-b.wy)^2<2500 then duplicate=true; break end
                                end
                                if not duplicate then candidates[#candidates+1]=node end
                            end
                        end
                    end
                end
                table.sort(candidates, function(a,b) return tostring(a.id)<tostring(b.id) end)
                row.candidates, row.location, row.zone = candidates, location, zone
                if #candidates==1 then row.status="match"; row.node=candidates[1]
                elseif #candidates>1 then row.status="ambiguous" end
            end
            rows[#rows+1]=row
        end
    end
    return rows
end
function GPS.ChooseBulk(_,row,index)
    local node=row and row.status=="ambiguous" and row.candidates and row.candidates[index]
    if not node then return nil end
    row.node, row.choice = node, index
    return true
end
function GPS:AddReviewed(rows)
    local count=0
    for _,row in ipairs(rows or {}) do
        if not row.skipped and row.node and (row.status=="match" or row.status=="ambiguous") then
            self:AddNode(row.node); count=count+1
        end
    end
    return count
end

function GPS:AddNode(node, name)
    if not node then return nil, "Unknown destination." end
    local stop = { name = name or node.name, target = node.routeTarget or node.id or node }
    if node.npcID then stop.arrivalNPC = { id = node.npcID, name = node.name } end
    self.stops[#self.stops + 1] = stop
    return stop
end

function GPS:Add(text)
    return self:AddNode(Kwik.Engine:FindDestination(text), text)
end

-- Explicit nearest-next heuristic, based on the existing multimodal routing costs.
-- Later legs do not assume the same teleport can be reused immediately.
function GPS:Optimize()
    local remaining, ordered = {}, {}
    for i, stop in ipairs(self.stops) do remaining[i] = stop end
    local from = Kwik.Engine:PlayerPosition()
    if not from then return nil, "Cannot determine the starting position." end
    while #remaining > 0 do
        local best, bestRoute
        for i, stop in ipairs(remaining) do
            local ctx = Kwik.Engine:BuildContext({})
            if #ordered > 0 then ctx.teleports = {} end
            local route = Kwik.Engine:FindShortestPath(from, stop.target, { ctx = ctx })
            if route and (not bestRoute or route.cost < bestRoute.cost) then best, bestRoute = i, route end
        end
        if not best then return nil, "One or more stops are unreachable." end
        local stop = table.remove(remaining, best)
        ordered[#ordered + 1] = stop
        from = Kwik.Engine:ResolvePosition(stop.target)
    end
    local wasActive = self.route and Kwik.activeRoute == self.route
    local oldFirst = self.stops[1]
    self.stops = ordered
    if wasActive and oldFirst ~= ordered[1] then
        local route, err = self:Start()
        if not route then
            Kwik:ClearRoute()
            return nil, err
        end
    end
    return true
end

function GPS:Start()
    if not self.stops[1] then return nil, "No stops." end
    local stop = self.stops[1]
    local route, err = Kwik:RouteTo(stop.target, { arrivalNPC = stop.arrivalNPC })
    if route then self.route = route end
    return route, err
end

function GPS:Remove(index)
    if not self.stops[index] then return nil end
    local wasActive = self.route and Kwik.activeRoute == self.route
    table.remove(self.stops, index)
    if index == 1 and wasActive then
        if self.stops[1] then
            local route = self:Start()
            if not route then self.route = nil; Kwik:ClearRoute() end
        else
            self.route = nil
            Kwik:ClearRoute()
        end
    end
    return true
end

function GPS:Clear()
    local wasActive = self.route and Kwik.activeRoute == self.route
    self.stops, self.route = {}, nil
    if wasActive then Kwik:ClearRoute() end
end

-- KwikMaps: multimodal travel graph + Dijkstra shortest-path solver (weights in real-time seconds).
local addonName, Kwik = ...
local Engine = {}
Kwik.Engine = Engine
Kwik.Engine_Graph = Engine

local C = Kwik.Constants
local huge, sqrt, floor = math.huge, math.sqrt, math.floor
local tinsert, tsort = table.insert, table.sort


local TRANSIT = { boat = true, zeppelin = true, tram = true }

Engine.nodes, Engine.index, Engine.adj = {}, {}, {}
Engine.taxiByName, Engine.zoneMembers = {}, {}
Engine.mergeStats = {}

local function Dist(a, b)
    if a.c ~= b.c then return huge end
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return sqrt(dx * dx + dy * dy)
end
Engine.Dist = Dist

local function Allowed(f, pf)
    return not pf or not f or f == 3 or f == pf
end

function Engine:AddEdge(u, v, e)
    e.from, e.to = u, v
    local list = self.adj[u]
    list[#list + 1] = e
    return e
end

function Engine:HasEdge(u, v, mode)
    for _, e in ipairs(self.adj[u]) do
        if e.to == v and e.mode == mode then return e end
    end
    return nil
end

function Engine:PlayerFaction()
    local group = UnitFactionGroup and UnitFactionGroup("player")
    if group == "Alliance" then return 1 elseif group == "Horde" then return 2 end
    return nil
end

-- A taxi name can map to two flight masters (e.g. Booty Bay has one per faction): prefer the player's.
function Engine:ResolveTaxi(name)
    local list = name and self.taxiByName[name]
    if not list then return nil end
    local pf = self.faction
    for _, i in ipairs(list) do
        if Allowed(self.nodes[i].f, pf) then return i end
    end
    return list[1]
end

local function AddMember(members, zone, i)
    if not zone then return end
    local list = members[zone]
    if not list then list = {} members[zone] = list end
    list[#list + 1] = i
end

-- Walk/Ride links: every pair of nodes sharing a zone (gates belong to both zones they join), plus open borders.
function Engine:LinkWalk(u, v)
    if u == v then return end
    local key = u * 4096 + v
    if self.walkSeen[key] then return end
    self.walkSeen[key], self.walkSeen[v * 4096 + u] = true, true
    local yards = Dist(self.nodes[u], self.nodes[v])
    if yards == huge then return end
    yards = yards * C.WALK_DETOUR
    self:AddEdge(u, v, { mode = "walk", yards = yards })
    self:AddEdge(v, u, { mode = "walk", yards = yards })
end

function Engine:AddNode(n)
    local i = #self.nodes + 1
    self.nodes[i], self.index[n.id], self.adj[i] = n, i, {}
    if n.taxi then
        self.taxiByName[n.taxi] = self.taxiByName[n.taxi] or {}
        tinsert(self.taxiByName[n.taxi], i)
    end
    AddMember(self.zoneMembers, n.m, i)
    if n.zones then
        for _, z in ipairs(n.zones) do
            if z ~= n.m then AddMember(self.zoneMembers, z, i) end
        end
    end
    return i
end

function Engine:Rebuild()
    local D = Kwik.Data
    self.nodes, self.index, self.adj = {}, {}, {}
    self.taxiByName, self.zoneMembers, self.walkSeen = {}, {}, {}
    self.mergeStats = {}
    self.faction = self:PlayerFaction()
    D.Refresh(self.faction)
    for _, n in ipairs(D.Nodes) do self:AddNode(n) end
    for _, list in pairs(self.zoneMembers) do
        for a = 1, #list do
            for b = a + 1, #list do self:LinkWalk(list[a], list[b]) end
        end
    end

    for _, e in ipairs(D.Edges) do
        local u, v = self.index[e.from], self.index[e.to]
        if u and v then
            self:AddEdge(u, v, {
                mode = e.mode, seconds = e.seconds, unknownWait = e.unknownWait,
            })
        end
    end

    self.built = true
    return #self.nodes
end

-- Dynamic edge weight in seconds for the current query context.
function Engine:EdgeWeight(e, ctx)
    local mode = e.mode
    if mode == "walk" then
        return e.yards / (C.RUN_SPEED * ctx.speed)
    elseif mode == "fly" or TRANSIT[mode] then
        return e.seconds or huge
    elseif mode == "portal" then
        return e.seconds or C.TELEPORT_BASE
    elseif mode == "teleport" then
        return ctx.teleCost[e.id] or huge
    end
    return huge
end

local function Normalize(s) return (s or ""):lower():gsub("^%s+", ""):gsub("%s+$", "") end

local KIND_RANK = { flight = 1, inn = 2, zeppelin = 3, dock = 3, tram = 4, teleport = 5, portal = 6, zone = 7, gate = 8 }

-- Resolve "/kw route <text>" to a node: aliases, exact names (full or before the comma), zone names, substrings,
-- or "<uiMapID> <x> <y>" (x/y as 0-100 or 0-1).
function Engine:FindDestination(text)
    local q = Normalize(text)
    if q == "" then return nil end
    local mapID, x, y = q:match("^(%d+)%s+([%d%.]+)[%s,]+([%d%.]+)$")
    if mapID then
        x, y = tonumber(x), tonumber(y)
        -- "[%d%.]+" also matches text such as "1.2.3" or "."; treat those as a name, not coordinates.
        if x and y then
            if x > 1 or y > 1 then x, y = x / 100, y / 100 end
            return { mapID = tonumber(mapID), x = x, y = y, name = text }
        end
    end
    local D = Kwik.Data
    local alias = D.Aliases[q]
    if alias and self.index[alias] then return self.nodes[self.index[alias]] end
    local best, bestRank
    local function consider(n, rank)
        if not bestRank or rank < bestRank then best, bestRank = n, rank end
    end
    for _, n in ipairs(self.nodes) do
        local name = Normalize(n.name)
        local short = name:match("^([^,(]+)") or name
        short = Normalize(short)
        local kr = KIND_RANK[n.kind] or 9
        if name == q then consider(n, kr)
        elseif short == q then consider(n, 10 + kr)
        elseif name:find(q, 1, true) then consider(n, 30 + kr) end
    end
    return best
end

-- Normalize a position spec to { c, wx, wy, m, name }.
function Engine:ResolvePosition(pos)
    local D = Kwik.Data
    if type(pos) == "string" then
        local n = self.index[pos] and self.nodes[self.index[pos]] or self:FindDestination(pos)
        if not n then return nil end
        if n.mapID then return self:ResolvePosition(n) end
        return { c = n.c, wx = n.wx, wy = n.wy, m = n.m, name = n.name, node = n.id }
    end
    if type(pos) ~= "table" then return nil end
    if pos.c and pos.wx and pos.wy then
        if not D.WorldToMap(pos.m,pos.c,pos.wx,pos.wy) then return nil end
        return { c = pos.c, wx = pos.wx, wy = pos.wy, m = pos.m, name = pos.name, coordinateFrame = pos.coordinateFrame }
    end
    if pos.mapID and pos.x and pos.y then
        local c, wx, wy = D.MapToWorld(pos.mapID, pos.x, pos.y)
        if not c then
            for _, n in ipairs(self.nodes) do
                if n.region == pos.mapID then
                    return { c = n.c, wx = n.wx, wy = n.wy, m = n.m, name = pos.name or n.name, approx = true }
                end
            end
            return nil
        end
        local m = pos.mapID
        local name = pos.name
        if not name then
            local r = D.ZoneRects[pos.mapID]
            name = string.format("%s (%.1f, %.1f)", r and r.name or ("map " .. pos.mapID), pos.x * 100, pos.y * 100)
        end
        return { c = c, wx = wx, wy = wy, m = m, name = name, coordinateFrame = "live" }
    end
    return nil
end

function Engine:PlayerPosition()
    return (Kwik.Data.PlayerPoint())
end

-- Only attach walking legs within the same verified outdoor map.
function Engine:NearestHubs(pos, k)
    local picked, seen = {}, {}
    local function collect(filter)
        local cand = {}
        for i, n in ipairs(self.nodes) do
            if not seen[i] and n.c == pos.c and filter(n, i) then
                cand[#cand + 1] = { i = i, d = Dist(n, pos) }
            end
        end
        tsort(cand, function(a, b) return a.d < b.d end)
        for _, h in ipairs(cand) do
            if #picked >= k then break end
            picked[#picked + 1], seen[h.i] = h, true
        end
    end
    if pos.m and self.zoneMembers[pos.m] then
        local inZone = {}
        for _, i in ipairs(self.zoneMembers[pos.m]) do inZone[i] = true end
        collect(function(_, i) return inZone[i] end)
    end

    return picked
end

-- Query context: speed, faction, discovered flights, teleport costs and the resolved Hearthstone target.
function Engine:BuildContext(opts)
    local T = Kwik.Tracker
    local speed, speedSource = T:GetSpeedMultiplier()
    if opts and opts.speed then speed, speedSource = opts.speed, "override" end
    self.faction = self:PlayerFaction() or self.faction
    local ctx = {
        speed = speed, speedSource = speedSource, faction = self:PlayerFaction() or self.faction,
        class = UnitClass and select(2, UnitClass("player")) or nil,
        teleCost = {}, teleWait = {}, teleports = {},
    }
    local bindId = T:ResolveBindNode()
    ctx.bindNode = bindId and self.index[bindId]
    for _, t in ipairs(T:Sources()) do
        local cost, remaining = T:GetTeleportCost(t.id)
        if cost < huge then
            ctx.teleCost[t.id], ctx.teleWait[t.id] = cost, remaining or 0
            local target = (t.to == "BIND") and ctx.bindNode or self.index[t.to]
            if target then ctx.teleports[#ctx.teleports + 1] = { entry = t, target = target } end
        end
    end
    return ctx
end

-- Binary min-heap on parallel arrays (keys = node indices, prio = tentative seconds).
local function HeapPush(h, p, n, key, prio)
    n = n + 1
    local i = n
    while i > 1 do
        local parent = floor(i / 2)
        if p[parent] <= prio then break end
        h[i], p[i] = h[parent], p[parent]
        i = parent
    end
    h[i], p[i] = key, prio
    return n
end

local function HeapPop(h, p, n)
    local topKey, topPrio = h[1], p[1]
    local lastKey, lastPrio = h[n], p[n]
    h[n], p[n] = nil, nil
    n = n - 1
    if n > 0 then
        local i = 1
        while true do
            local l = i * 2
            if l > n then break end
            local r = l + 1
            local child = (r <= n and p[r] < p[l]) and r or l
            if p[child] >= lastPrio then break end
            h[i], p[i] = h[child], p[child]
            i = child
        end
        h[i], p[i] = lastKey, lastPrio
    end
    return topKey, topPrio, n
end

-- Dijkstra from a virtual NODE_ORIGIN to a virtual NODE_DEST.
-- startPos/targetPos: { mapID, x, y } | { c, wx, wy } | node id/name string; startPos nil = live player position.
-- Returns route { cost, legs, origin, dest, ... } or nil, reason.
function Engine:FindShortestPath(startPos, targetPos, opts)
    opts = opts or {}
    if not self.built then self:Rebuild() end
    local t0 = debugprofilestop and debugprofilestop() or (os and os.clock and os.clock() * 1000) or 0
    local origin
    if startPos~=nil then origin=self:ResolvePosition(startPos) else origin=self:PlayerPosition() end
    if not origin then return nil, "Cannot determine the starting position." end
    local dest = self:ResolvePosition(targetPos)
    if not dest then return nil, "Unknown destination." end
    local ctx = opts.ctx or self:BuildContext(opts)
    local n = #self.nodes
    local ORIGIN, DEST = n + 1, n + 2
    local virt = {
        [ORIGIN] = { id = "NODE_ORIGIN", name = origin.name or "Your location", kind = "origin", c = origin.c, wx = origin.wx, wy = origin.wy, m = origin.m, coordinateFrame = origin.coordinateFrame },
        [DEST] = { id = "NODE_DEST", name = opts.destName or dest.name or "Destination", kind = "dest", c = dest.c, wx = dest.wx, wy = dest.wy, m = dest.m, coordinateFrame = dest.coordinateFrame },
    }
    local extra = { [ORIGIN] = {} }
    local function addExtra(u, v, e)
        e.from, e.to = u, v
        extra[u] = extra[u] or {}
        tinsert(extra[u], e)
    end
    local K = C.HUB_LINKS
    for _, h in ipairs(self:NearestHubs(origin, K)) do
        addExtra(ORIGIN, h.i, { mode = "walk", yards = h.d * C.WALK_DETOUR })
    end
    for _, h in ipairs(self:NearestHubs(dest, K)) do
        addExtra(h.i, DEST, { mode = "walk", yards = h.d * C.WALK_DETOUR })
    end
    if origin.m and origin.c == dest.c and origin.m == dest.m then
        addExtra(ORIGIN, DEST, { mode = "walk", yards = Dist(origin, dest) * C.WALK_DETOUR })
    end
    for _, t in ipairs(ctx.teleports) do
        addExtra(ORIGIN, t.target, { mode = "teleport", id = t.entry.id, name = t.entry.name, kind = t.entry.kind })
    end

    local dist, prev, prevEdge = { [ORIGIN] = 0 }, {}, {}
    local hk, hp, size = {}, {}, 0
    size = HeapPush(hk, hp, size, ORIGIN, 0)
    local adj, settled = self.adj, 0
    while size > 0 do
        local u, du
        u, du, size = HeapPop(hk, hp, size)
        if du <= (dist[u] or huge) then
            settled = settled + 1
            if u == DEST then break end
            for pass = 1, 2 do
                local list = (pass == 1) and adj[u] or extra[u]
                if list then
                    for j = 1, #list do
                        local e = list[j]
                        local w = (e.mode == "walk") and (e.yards / (C.RUN_SPEED * ctx.speed)) or self:EdgeWeight(e, ctx)
                        if w < huge then
                            local v, nd = e.to, du + w
                            if nd < (dist[v] or huge) then
                                dist[v], prev[v], prevEdge[v] = nd, u, e
                                size = HeapPush(hk, hp, size, v, nd)
                            end
                        end
                    end
                end
            end
        end
    end
    local t1 = debugprofilestop and debugprofilestop() or (os and os.clock and os.clock() * 1000) or 0
    if not dist[DEST] then return nil, "No verified connection between these maps." end

    local function node(i) return virt[i] or self.nodes[i] end
    local steps, v = {}, DEST
    while v ~= ORIGIN do
        local e = prevEdge[v]
        tinsert(steps, 1, { edge = e, from = prev[v], to = v, cost = dist[v] - dist[prev[v]] })
        v = prev[v]
    end
    local legs,unknownWait = {},false
    for _, s in ipairs(steps) do
        local e, last = s.edge, legs[#legs]
        local mergeable = last and last.mode == "walk" and e.mode == "walk"
        if mergeable then
            last.cost = last.cost + s.cost
            last.to = node(s.to)
            tinsert(last.waypoints, last.to)
        else
            local leg = { mode = e.mode, cost = s.cost, from = node(s.from), to = node(s.to), waypoints = { node(s.to) } }
            if e.mode == "teleport" then
                leg.spellOrItemID, leg.spellName, leg.itemKind = e.id, e.name, e.kind
                leg.wait = ctx.teleWait[e.id] or 0
            elseif TRANSIT[e.mode] then
                leg.unknownWait = e.unknownWait
                leg.boarding = node(s.from).name
                unknownWait = unknownWait or leg.unknownWait
            elseif e.mode == "fly" then
                leg.recorded = true
            end
            legs[#legs + 1] = leg
        end
    end
    for _, leg in ipairs(legs) do
        if leg.mode == "fly" and #leg.waypoints > 1 then leg.recorded = false end
    end
    -- Fold negligible (< 2 s) walk legs into a neighbour so the itinerary only lists real steps. The neighbour's
    -- own cost stays exact (a ready teleport still reads 0:10); the absorbed seconds ride along as `slack`.
    local i = 1
    while #legs > 1 and i <= #legs do
        local leg = legs[i]
        if leg.mode == "walk" and leg.cost < 2 then
            local nextLeg, prevLeg = legs[i + 1], legs[i - 1]
            if nextLeg then
                nextLeg.slack, nextLeg.from = (nextLeg.slack or 0) + leg.cost, leg.from
            else
                prevLeg.slack = (prevLeg.slack or 0) + leg.cost
            end
            table.remove(legs, i)
        else
            i = i + 1
        end
    end
    return {
        cost = dist[DEST], legs = legs, origin = virt[ORIGIN], dest = virt[DEST],
        speed = ctx.speed, speedSource = ctx.speedSource, unknownWait = unknownWait,
        settled = settled, elapsedMs = t1 - t0, computedAt = GetTime and GetTime() or 0,
    }
end

local VERB = { walk = "Walk", mount60 = "Ride", mount100 = "Ride", current = "Ride", override = "Travel",
    ghostwolf = "Ghost Wolf", travelform = "Travel Form", cheetah = "Run (Cheetah)" }

local function ShortName(n)
    if n.kind == "dest" or n.kind == "origin" then return n.name end
    local name = n.name:gsub(" %(.+%)$", ""):gsub(" Inn$", "")
    if n.kind == "flight" then name = name:match("^([^,]+)") or name end
    return name
end
Engine.ShortName = ShortName

-- One itinerary line: text, time string.
function Engine:LegText(leg, route)
    local to = ShortName(leg.to)
    local mode = leg.mode
    local text, approx
    if mode == "walk" then
        local verb = VERB[route and route.speedSource or "walk"] or "Travel"
        if route and route.speedSource == "current" and route.speed <= 1.05 then verb = "Walk" end
        text = verb .. " -> " .. to
    elseif mode == "fly" then
        text = "Fly -> " .. to
        approx = not leg.recorded
    elseif mode == "teleport" then
        local action = (leg.itemKind == "item") and ("Use " .. leg.spellName) or ("Cast " .. leg.spellName)
        if leg.wait and leg.wait > 0 then
            action = "Wait " .. Kwik.FormatTime(leg.wait) .. ", " .. action:sub(1, 1):lower() .. action:sub(2)
        end
        text = action .. " -> " .. to
    elseif mode == "portal" then
        text = "Portal -> " .. to
    else
        local label = (mode == "zeppelin" and "Zeppelin") or (mode == "tram" and "Deeprun Tram") or "Boat"
        to = to:gsub(" Zeppelin Tower$", ""):gsub(" Docks$", ""):gsub(" Deeprun Tram$", "")
        text = label .. " -> " .. to
        if leg.unknownWait then
            return "Boat: " .. leg.boarding .. " -> " .. leg.to.name .. " (wait unknown)", "sample " .. Kwik.FormatTime(leg.cost)
        end
    end
    return text, (approx and "~" or "") .. Kwik.FormatTime(leg.cost)
end

function Engine:Stats()
    local edges = 0
    for _, list in ipairs(self.adj) do edges = edges + #list end
    return { nodes = #self.nodes, edges = edges, merged = self.mergeStats }
end

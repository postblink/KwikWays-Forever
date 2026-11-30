-- Spotlight-inspired travel launcher. The trip remains session-only.
local _, Kwik = ...
local Panel = { results = {}, remove = {}, stopNames = {}, resultPage = 1, stopPage = 1, selectedIndex = 1 }
Kwik.GPSPanel = Panel
local PAGE, WIDTH = 6, 440
local C = {
    surface = { 0.075, 0.082, 0.095, 0.78 },
    line = { 0.38, 0.41, 0.45, 0.32 },
    hover = { 0.30, 0.40, 0.53, 0.55 },
    text = { 0.94, 0.95, 0.97, 1 },
    muted = { 0.69, 0.72, 0.76, 1 },
    accent = { 0.52, 0.72, 0.95, 1 },
}

local function fill(parent, layer, color)
    local texture = parent:CreateTexture(nil, layer or "BACKGROUND")
    texture:SetAllPoints(parent)
    texture:SetColorTexture(unpack(color))
    return texture
end

local function panelBackground(parent, key)
    local texture=fill(parent,"BACKGROUND",C.surface)
    Kwik.Appearance:Bind(key,function(color) texture:SetColorTexture(unpack(color)) end)
end

local function text(parent, font, color)
    local s = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    s:SetTextColor(unpack(color or C.text))
    s:SetJustifyH("LEFT")
    return s
end

local function place(frame, x, y, w, h)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", frame:GetParent(), "TOPLEFT", x, -y)
    frame:SetSize(w, h)
end

local function button(parent, caption, click, font)
    local b = CreateFrame("Button", nil, parent)
    local bg = fill(b, "BACKGROUND", C.hover)
    Kwik.Appearance:BindStyle(function(_,highlight)
        bg:SetColorTexture(highlight[1],highlight[2],highlight[3],0.32)
    end)
    bg:Hide()
    local s = text(b, font, C.text)
    s:SetPoint("LEFT", b, "LEFT", 8, 0)
    s:SetPoint("RIGHT", b, "RIGHT", -8, 0)
    s:SetWordWrap(false)
    b.caption = s
    function b:SetText(value) self.caption:SetText(value) end
    b:SetText(caption)
    function b:SetSelected(selected)
        self.selected = selected
        if selected or self.hovered then bg:Show() else bg:Hide() end
    end
    b:SetScript("OnEnter", function() b.hovered = true; bg:Show() end)
    b:SetScript("OnLeave", function() b.hovered = false; if not b.selected then bg:Hide() end end)
    b:SetScript("OnClick", click)
    return b
end

local function divider(parent)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(unpack(C.line))
    Kwik.Appearance:BindStyle(function(edge) t:SetColorTexture(unpack(edge)) end)
    return t
end

local function lineAt(t, parent, y)
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -y)
    t:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -16, -y)
    t:SetHeight(1)
end

local KIND = { flight = "Flight", inn = "Inn", zeppelin = "Zeppelin", dock = "Dock", tram = "Tram", teleport = "Teleport", portal = "Portal", zone = "Zone", gate = "Pass", npc = "NPC", vendor = "Vendor" }
-- Use client-provided category textures; retain text labels if a texture is unavailable.
local MAP_ICON = "Interface\\Icons\\INV_Misc_Map_01"
local RESULT_ICONS = {
    npc = "Interface\\Icons\\INV_Misc_Head_Human_01",
    vendor = "Interface\\GossipFrame\\VendorGossipIcon",
    flight = "Interface\\GossipFrame\\TaxiGossipIcon",
    inn = "Interface\\GossipFrame\\BinderGossipIcon",
    profession = "Interface\\GossipFrame\\TrainerGossipIcon",
    teleport = "Interface\\Icons\\Spell_Arcane_TeleportStormWind",
    portal = "Interface\\Icons\\Spell_Arcane_TeleportStormWind",
    zone = MAP_ICON,
}
local function setResultIcon(icon, node)
    local iconKind = node.kind == "observation" and (node.observedKind == "trainer" and "profession" or "vendor") or node.kind
    local path = node.kind == "instance" and (node.instanceKind == "dungeon" or node.instanceKind == "raid")
        and "Interface\\Icons\\INV_Misc_Key_13" or RESULT_ICONS[iconKind] or MAP_ICON
    local ok, loaded = pcall(icon.SetTexture, icon, path)
    if not ok or loaded == false then ok, loaded = pcall(icon.SetTexture, icon, MAP_ICON) end
    if ok and loaded ~= false then icon:Show() else icon:Hide() end
end
local function describe(node)
    local instanceLabel = node.kind == "instance" and (node.instanceKind == "dungeon" and "Dungeon" or (node.instanceKind == "raid" and "Raid" or "Type unknown"))
    local observedLabel = node.kind == "observation" and (node.observedKind == "trainer" and "Trainer" or "Vendor")
    local parts = { instanceLabel or observedLabel or (node.kind == "profession" and node.profession or (node.kind == "npc" and node.rare and "Rare NPC" or KIND[node.kind] or "Location")) }
    local zone = Kwik.Data.ZoneRects and Kwik.Data.ZoneRects[node.m]
    if zone and zone.name and not (node.name or ""):lower():find(zone.name:lower(), 1, true) then parts[#parts + 1] = zone.name end
    if node.kind ~= "profession" then
        if node.f == 1 then parts[#parts + 1] = "Alliance" elseif node.f == 2 then parts[#parts + 1] = "Horde" elseif node.kind=="vendor" and node.f==nil then parts[#parts+1]="Faction unknown" end
    end
    return table.concat(parts, " / ")
end

function Panel:AddResult(b)
    if b and b.node then
        Kwik.GPS:AddNode(b.node)
        self.stopPage = math.max(1, math.ceil(#Kwik.GPS.stops / PAGE))
        self:Refresh()
    end
end

function Panel:PageResults(delta)
    local lastPage = math.max(1, math.ceil(#(self.matches or {}) / PAGE))
    local page = math.max(1, math.min(lastPage, self.resultPage + delta))
    if page == self.resultPage then return end
    self.resultPage = page
    self.selectedIndex = (page - 1) * PAGE + 1
    self:Refresh()
end

local function scrollResults(_, delta)
    if delta > 0 then Panel:PageResults(-1)
    elseif delta < 0 then Panel:PageResults(1) end
end

function Panel:Refresh()
    if not self.frame then return end
    local f = self.frame
    local query = self.search:GetText() or ""
    if query == "" then self.placeholder:Show() else self.placeholder:Hide() end
    local matches = Kwik.GPS:Search(query)
    self.matches = matches
    self.selectedIndex = #matches > 0 and math.max(1, math.min(self.selectedIndex or 1, #matches)) or 0
    local resultPages = math.max(1, math.ceil(#matches / PAGE))
    self.resultPage = math.max(1, math.min(self.resultPage, resultPages))
    local y = 66
    local showing = math.min(PAGE, math.max(0, #matches - (self.resultPage - 1) * PAGE))
    self.empty:ClearAllPoints()
    self.empty:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -y)
    if showing == 0 then
        local message = query:match("%S") and "No travel locations found" or "Search locations, trainers, and NPCs"
        if query:match("%S") and #query < 2 then
            message = message .. " (NPC search needs 2 characters)"
        end
        self.empty:SetText(message)
        self.empty:Show()
        y = y + 29
    else
        self.empty:Hide()
        for i = 1, showing do
            local b = self.results[i]
            local node = matches[(self.resultPage - 1) * PAGE + i]
            b.node = node
            setResultIcon(b.icon, node)
            b:SetText(node.name)
            b.detail:SetText(describe(node))
            b:SetSelected((self.resultPage - 1) * PAGE + i == self.selectedIndex)
            local isTrainer = node.kind == "profession"
            local isNPC = node.kind == "npc" or node.kind == "vendor" or node.kind == "observation"
            local isInstance = node.kind == "instance"
            b.caption:ClearAllPoints()
            b.detail:ClearAllPoints()
            if isTrainer or isNPC or isInstance then
                b.caption:SetPoint("TOPLEFT", b, "TOPLEFT", 30, -3)
                b.caption:SetPoint("TOPRIGHT", b, "TOPRIGHT", -154, -3)
                b.detail:SetPoint("TOPRIGHT", b, "TOPRIGHT", -8, -4)
                local title = type(node.title) == "string" and node.title or ""
                if isTrainer then
                    local lower = title:lower()
                    local known
                    for _, rank in ipairs({ "apprentice", "journeyman", "expert", "artisan", "master", "superior" }) do
                        if lower:find("%f[%a]" .. rank .. "%f[%A]") then known = true; break end
                    end
                    b.rankText:SetText(known and ("NPC title: " .. title) or "Trainer rank not listed")
                elseif node.kind == "observation" then
                    local stamp, day = node.observedAt
                    if type(date)=="function" and type(stamp)=="number" and stamp>0 and stamp<math.huge then
                        local ok, formatted=pcall(date,"!%Y-%m-%d",stamp)
                        if ok and type(formatted)=="string" then day=formatted end
                    end
                    b.rankText:SetText(day and ("Observed "..day.." / Approx. player position") or "Local observation / Approx. player position")
                elseif isInstance then
                    b.rankText:SetText((node.source=="client" and "Client discovered (incomplete)" or "Polestar recorded") .. " / Approx. / Access unknown")
                else
                    b.rankText:SetText((node.kind=="vendor" and "Recorded vendor" or "Recorded location") .. (title ~= "" and (" / " .. title) or ""))
                end
                b.rankText:Show()
            else
                b.caption:SetPoint("LEFT", b, "LEFT", 30, 0)
                b.caption:SetPoint("RIGHT", b, "RIGHT", -154, 0)
                b.detail:SetPoint("RIGHT", b, "RIGHT", -8, 0)
                b.rankText:Hide()
            end
            local height = (isTrainer or isNPC or isInstance) and 39 or 27
            place(b, 16, y, WIDTH - 32, height)
            b:Show()
            y = y + height
        end
    end
    for i = showing + 1, PAGE do self.results[i].node = nil; self.results[i]:Hide() end
    local entranceQuery=query:lower():find("dungeon",1,true) or query:lower():find("raid",1,true) or query:lower():find("instance",1,true)
    for _,node in ipairs(matches) do if node.kind=="instance" then entranceQuery=true; break end end
    if entranceQuery then
        local coverage=self.clientEntranceStatus=="partial" and "Client: partial errors; discovered only, incomplete"
            or (self.clientEntranceStatus and "Client entrances unavailable" or "Client: discovered only, incomplete")
        local provider=self.instanceSourceStatus=="partial" and "Polestar: partial errors; recorded entries"
            or self.instanceSourceStatus and (self.instanceSourceStatus=="combat" and "Polestar: retry after combat" or "Polestar entrances unavailable") or "Polestar: recorded entries"
        self.entranceHint:SetText(coverage .. " / " .. provider)
        place(self.entranceHint,24,y+1,WIDTH-48,30); self.entranceHint:Show(); y=y+32
    else self.entranceHint:Hide() end
    local hint
    if self.professionSourceStatus == "combat" or self.npcSourceStatus == "combat" or Kwik.GPS.vendorStatus == "combat" or self.vendorSourceStatus == "combat" then
        hint = "NPC search paused: reopen after combat."
    elseif Kwik.GPS.vendorStatus == "indexing" then
        hint = "Indexing recorded vendor locations..."
    elseif self.professionSourceStatus or self.npcSourceStatus or self.vendorSourceStatus then
        hint = "NPCs and vendors need Polestar + Codex, or check its data."
    end
    if hint then
        self.providerHint:SetText(hint)
        place(self.providerHint, 24, y + 1, WIDTH - 48, 16)
        self.providerHint:Show(); y = y + 18
    else self.providerHint:Hide() end
    if showing > 0 then
        place(self.keyHint, 24, y + 2, WIDTH - 48, 16)
        self.keyHint:SetText(resultPages > 1 and "Wheel to page   Up / Down to select   Enter to add" or "Up / Down to select   Enter to add")
        self.keyHint:Show()
        y = y + 20
    else self.keyHint:Hide() end
    if resultPages > 1 then
        place(self.resultPrev, 16, y, 34, 22); self.resultPrev:Show()
        place(self.resultNext, 120, y, 34, 22); self.resultNext:Show()
        place(self.resultInfo, 54, y + 3, 68, 16); self.resultInfo:SetText(self.resultPage .. " / " .. resultPages); self.resultInfo:Show()
        y = y + 26
    else
        self.resultPrev:Hide(); self.resultNext:Hide(); self.resultInfo:Hide()
    end

    local stops = Kwik.GPS.stops
    local stopPages = math.max(1, math.ceil(#stops / PAGE))
    self.stopPage = math.max(1, math.min(self.stopPage, stopPages))
    if #stops > 0 then
        lineAt(self.stopLine, f, y); self.stopLine:Show(); y = y + 12
        place(self.stopTitle, 24, y, 300, 18)
        self.stopTitle:SetText("TRIP  " .. #stops .. (#stops == 1 and " stop" or " stops")); self.stopTitle:Show()
        y = y + 22
        local stopCount = math.min(PAGE, #stops - (self.stopPage - 1) * PAGE)
        for i = 1, stopCount do
            local b = self.remove[i]
            local index = (self.stopPage - 1) * PAGE + i
            b.index = index
            local name = self.stopNames[i]
            name:SetText(index .. ".  " .. stops[index].name)
            place(name, 24, y + 4, WIDTH - 120, 18); name:Show()
            place(b, WIDTH - 92, y, 76, 25); b:Show(); y = y + 25
        end
        for i = stopCount + 1, PAGE do self.remove[i].index = nil; self.remove[i]:Hide(); self.stopNames[i]:Hide() end
        if stopPages > 1 then
            place(self.stopPrev, 16, y, 34, 22); self.stopPrev:Show()
            place(self.stopNext, 120, y, 34, 22); self.stopNext:Show()
            place(self.stopInfo, 54, y + 3, 68, 16); self.stopInfo:SetText(self.stopPage .. " / " .. stopPages); self.stopInfo:Show()
            y = y + 26
        else self.stopPrev:Hide(); self.stopNext:Hide(); self.stopInfo:Hide() end
        lineAt(self.actionLine, f, y + 2); self.actionLine:Show(); y = y + 9
        place(self.start, 16, y, 75, 27); self.start:Show()
        place(self.optimize, 99, y, 92, 27); self.optimize:Show()
        place(self.clear, 200, y, 105, 27); self.clear:Show()
        y = y + 32
    else
        self.stopLine:Hide(); self.actionLine:Hide(); self.stopTitle:Hide()
        self.stopPrev:Hide(); self.stopNext:Hide(); self.stopInfo:Hide()
        self.start:Hide(); self.optimize:Hide(); self.clear:Hide()
        for i, b in ipairs(self.remove) do b.index = nil; b:Hide(); self.stopNames[i]:Hide() end
    end
    f:SetHeight(y + 12)
end

-- A paged review keeps every pasted line visible without modifying the trip.
function Panel:CreateBulk()
    if self.bulk then return end
    local b={index=1}; self.bulk=b
    local f=_G.CreateFrame("Frame", nil, self.frame); b.frame=f
    f:SetSize(520,430); f:SetPoint("CENTER", _G.UIParent, "CENTER", 0, 0)
    f:SetFrameStrata("DIALOG"); f:SetClampedToScreen(true)
    panelBackground(f,"paste")
    local title=text(f,"GameFontNormal",C.text); title:SetText("Paste NPCs or coordinates")
    place(title,20,14,460,20)
    local help=text(f,"GameFontHighlightSmall",C.muted); b.help=help
    help:SetText("Percent: 54, 27 (current zone) or map <uiMapID>: x, y\nNPC: name, settlement (zone). Settlements unverified.")
    place(help,20,37,480,26)
    local scroll=_G.CreateFrame("ScrollFrame",nil,f,"UIPanelScrollFrameTemplate")
    place(scroll,20,65,455,120)
    local input=_G.CreateFrame("EditBox",nil,scroll); b.input=input
    input:SetMultiLine(true); input:SetAutoFocus(false); input:SetFontObject("ChatFontNormal"); input:SetMaxLetters(0)
    input:SetWidth(450); input:SetHeight(120); scroll:SetScrollChild(input)
    input:SetScript("OnTextChanged",function(box)
        b.rows=nil
        local h=box:GetStringHeight()
        if type(h)=="number" then box:SetHeight(math.max(120,h+18)) end
        b.detail:SetText("Text changed. Select Review before adding.")
    end)
    input:SetScript("OnEscapePressed",function() f:Hide() end)
    b.detail=text(f,"GameFontHighlightSmall",C.text)
    b.detail:SetPoint("TOPLEFT",f,"TOPLEFT",20,-220)
    b.detail:SetPoint("TOPRIGHT",f,"TOPRIGHT",-20,-220)
    b.detail:SetHeight(95); b.detail:SetJustifyV("TOP")
    b.detail:SetText("Paste lines, then Review. For a different zone use map 1411: 54, 27. Settlements are unverified.")
    local function showRow()
        local rows=b.rows or {}; local row=rows[b.index]
        if not row then b.detail:SetText("No lines to review."); return end
        local label=string.format("%d / %d  %s\n%s",b.index,#rows,row.status,row.text)
        if row.location then label=label.."\nPasted settlement (unverified): "..row.location end
        if row.status=="ambiguous" then
            local choice=row.choice and ("Selected "..row.choice.." / "..#row.candidates)
                or ("Choose one of "..#row.candidates.." candidates")
            label=label.."\n"..choice
        end
        if row.reason then label=label.."\n"..tostring(row.reason) end
        if row.coordinate and row.node then
            label=label.."\nReviewed zone: "..row.zone.." (map "..row.map..")\n"..row.node.name
        elseif row.node then
            local p=row.node.routeTarget; local ok,x,y=pcall(Kwik.Data.WorldToMap,p.m,p.c,p.wx,p.wy)
            local coords=ok and type(x)=="number" and type(y)=="number"
                and string.format("%.1f, %.1f",x*100,y*100) or "coordinates unavailable"
            label=label.."\nRecorded NPC "..tostring(row.node.npcID).." / "..coords
        end
        if row.skipped then label=label.."\nSkipped" end
        b.detail:SetText(label)
    end
    b.review=button(f,"Review",function()
        b.rows=Kwik.GPS:ReviewBulk(input:GetText()); b.index=1; showRow()
    end)
    place(b.review,20,190,90,25)
    b.prev=button(f,"<",function() b.index=math.max(1,b.index-1); showRow() end)
    b.next=button(f,">",function() b.index=math.min(math.max(1,#(b.rows or {})),b.index+1); showRow() end)
    b.choose=button(f,"Choose next",function()
        local row=b.rows and b.rows[b.index]
        if row and row.status=="ambiguous" then
            Kwik.GPS:ChooseBulk(row,(row.choice or 0)%#row.candidates+1); showRow()
        end
    end)
    b.skip=button(f,"Skip / undo",function()
        local row=b.rows and b.rows[b.index]
        if row then row.skipped=not row.skipped; showRow() end
    end)
    place(b.prev,20,320,35,26); place(b.next,60,320,35,26)
    place(b.choose,110,320,120,26); place(b.skip,240,320,110,26)
    b.add=button(f,"Add reviewed",function()
        if not b.rows then b.detail:SetText("Select Review before adding."); return end
        for i,row in ipairs(b.rows) do
            if not row.skipped and not row.node then
                b.index=i; showRow()
                b.detail:SetText(b.detail:GetText().."\nChoose, correct, or skip this line before adding.")
                return
            end
        end
        local count=Kwik.GPS:AddReviewed(b.rows)
        b.rows=nil; f:Hide(); Panel.stopPage=math.max(1,math.ceil(#Kwik.GPS.stops/PAGE)); Panel:Refresh()
        Kwik:Print("Added "..count.." reviewed stops; unresolved and skipped lines were not added.")
    end)
    place(b.add,20,365,140,27)
    local close=button(f,"Close",function() f:Hide() end); place(close,175,365,80,27)
    f:SetScript("OnHide",function() input:ClearFocus() end)
    f:Hide()
end

function Panel:Create()
    if self.frame then return end
    local f = CreateFrame("Frame", "KwikMapsGPSPanel", UIParent)
    self.frame = f
    f:SetSize(WIDTH, 120)
    f:SetPoint("TOP", UIParent, "CENTER", 0, 190)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(frame) frame:StartMoving() end)
    f:SetScript("OnDragStop", function(frame) frame:StopMovingOrSizing() end)
    f:SetScript("OnHide", function() if Panel.search then Panel.search:ClearFocus() end end)
    panelBackground(f,"planner")
    self.searchLine, self.stopLine, self.actionLine = divider(f), divider(f), divider(f)
    lineAt(self.searchLine, f, 55)

    local search = CreateFrame("EditBox", nil, f)
    self.search = search
    search:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -12)
    search:SetSize(WIDTH - 140, 34)
    search:SetFontObject("ChatFontNormal")
    search:SetAutoFocus(false)
    search:SetAltArrowKeyMode(false)
    self.placeholder = text(f, "GameFontHighlight", C.muted)
    self.placeholder:SetPoint("LEFT", search, "LEFT", 0, 0)
    self.placeholder:SetText("Search destinations...")
    search:SetScript("OnEscapePressed", function() f:Hide() end)
    search:SetScript("OnEnterPressed", function()
        local index = Panel.selectedIndex - (Panel.resultPage - 1) * PAGE
        Panel:AddResult(Panel.results[index])
    end)
    search:SetScript("OnArrowPressed", function(_, key)
        local delta = key == "DOWN" and 1 or (key == "UP" and -1 or 0)
        local count = #(Panel.matches or {})
        if delta == 0 or count == 0 then return end
        Panel.selectedIndex = math.max(1, math.min(count, Panel.selectedIndex + delta))
        Panel.resultPage = math.floor((Panel.selectedIndex - 1) / PAGE) + 1
        Panel:Refresh()
    end)
    search:SetScript("OnTextChanged", function() Panel.resultPage = 1; Panel.selectedIndex = 1; Panel:Refresh() end)
    self.bulkButton=button(f,"Paste",function()
        Panel:CreateBulk(); Panel.bulk.frame:Show(); Panel.bulk.input:SetFocus()
    end,"GameFontHighlightSmall")
    place(self.bulkButton,WIDTH-113,12,65,30)
    local close = button(f, "x", function() f:Hide() end, "GameFontHighlightLarge")
    place(close, WIDTH - 40, 12, 28, 30)

    self.empty = text(f, "GameFontHighlightSmall", C.muted)
    self.entranceHint = text(f, "GameFontHighlightSmall", C.muted)
    self.entranceHint:SetJustifyV("TOP")
    self.providerHint = text(f, "GameFontHighlightSmall", C.muted)
    self.providerHint:SetWordWrap(false)
    self.keyHint = text(f, "GameFontHighlightSmall", C.muted)
    self.resultInfo = text(f, "GameFontHighlightSmall", C.muted)
    self.stopInfo = text(f, "GameFontHighlightSmall", C.muted)
    self.stopTitle = text(f, "GameFontHighlightSmall", C.muted)
    for i = 1, PAGE do
        self.results[i] = button(f, "", function(b) Panel:AddResult(b) end)
        local result = self.results[i]
        result:EnableMouseWheel(true)
        result:SetScript("OnMouseWheel", scrollResults)
        result.icon = result:CreateTexture(nil, "ARTWORK")
        result.icon:SetSize(16, 16)
        result.icon:SetPoint("TOPLEFT", result, "TOPLEFT", 8, -6)
        result.caption:ClearAllPoints()
        result.caption:SetPoint("LEFT", result, "LEFT", 30, 0)
        result.caption:SetPoint("RIGHT", result, "RIGHT", -154, 0)
        result.detail = text(result, "GameFontHighlightSmall", C.muted)
        result.detail:SetPoint("RIGHT", result, "RIGHT", -8, 0)
        result.detail:SetWidth(138)
        result.detail:SetJustifyH("LEFT")
        result.detail:SetWordWrap(false)
        result.rankText = text(result, "GameFontHighlightSmall", C.muted)
        result.rankText:SetPoint("TOPLEFT", result, "TOPLEFT", 30, -20)
        result.rankText:SetPoint("TOPRIGHT", result, "TOPRIGHT", -8, -20)
        result.rankText:SetWordWrap(false)
        self.stopNames[i] = text(f, "GameFontHighlight", C.text)
        self.stopNames[i]:SetWordWrap(false)
        self.remove[i] = button(f, "Remove", function(b)
            if b.index then Kwik.GPS:Remove(b.index); Panel:Refresh() end
        end)
    end
    self.resultPrev = button(f, "<", function() Panel:PageResults(-1) end)
    self.resultNext = button(f, ">", function() Panel:PageResults(1) end)
    self.stopPrev = button(f, "<", function() Panel.stopPage = Panel.stopPage - 1; Panel:Refresh() end)
    self.stopNext = button(f, ">", function() Panel.stopPage = Panel.stopPage + 1; Panel:Refresh() end)
    self.start = button(f, "Start", function()
        local ok, err = Kwik.GPS:Start()
        if not ok and err then Kwik:Print(err) end
    end)
    self.optimize = button(f, "Optimize", function()
        local ok, err = Kwik.GPS:Optimize()
        if not ok and err then Kwik:Print(err) end
        Panel:Refresh()
    end)
    self.clear = button(f, "Clear stops", function() Kwik.GPS:Clear(); Panel:Refresh() end)
    f:Hide()
end

function Panel:Toggle()
    self:Create()
    if self.frame:IsShown() then
        self.frame:Hide()
    else
        Kwik.Engine:Rebuild()
        local _,clientReason = Kwik.GPS:LoadEntrances()
        local _,instanceReason = Kwik.GPS:LoadPolestarEntrances()
        self.clientEntranceStatus, self.instanceSourceStatus = clientReason, instanceReason
        local _, reason = Kwik.GPS:LoadProfessionNPCs()
        self.professionSourceStatus = reason
        local _, npcReason = Kwik.GPS:LoadNPCIndex()
        self.npcSourceStatus = npcReason
        local vendorLoaded,vendorReason=Kwik.GPS:LoadVendorNPCs()
        self.vendorSourceStatus=not vendorLoaded and vendorReason or nil
        self:Refresh()
        self.frame:Show()
        self.search:SetFocus()
    end
end

BINDING_HEADER_KWIKMAPS = "KwikWays"
BINDING_NAME_KWIKMAPSTOGGLEGPS = "Open trip planner"
function KwikMapsToggleGPS() Panel:Toggle() end
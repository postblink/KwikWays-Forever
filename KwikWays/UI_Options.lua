-- Options use the existing settings and the same actions as the slash commands.
local _, Kwik = ...
local Options = { checks = {} }
Kwik.Options = Options

local choices = {
    {"hud", "Show route HUD"},
    {"minimap", "Show minimap waypoint guidance"},
    {"minimapButton", "Show minimap options button"},
    {"polestarArrow", "Use Polestar arrow (opt-in)"},
    {"walkingPaths", "Experimental terrain-aware walking paths"},

    {"panel", "Show world-map itinerary"},
    {"observeNPCs", "Record local vendor/trainer interactions (opt-in)"},
}

function Options:Refresh()
    if not Kwik.db then return end
    for key,check in pairs(self.checks) do
        local value=Kwik.db.settings[key]
        if key=="minimapButton" then value=value~=false end
        check:SetChecked(not not value)
    end
    if self.speed then self.speed:SetText(tostring(Kwik.db.settings.speedOverride or "auto")) end
end
function Options:Set(key,value)
    local settings=Kwik.db and Kwik.db.settings
    if not settings then return end
    value=not not value
    if settings[key]==value then return end
    if key=="minimapButton" then
        settings[key]=value
        if self.minimapButton then if value then self.minimapButton:Show() else self.minimapButton:Hide() end end
    elseif key=="hud" or key=="minimap" then Kwik:HandleSlash(key)
    elseif key=="polestarArrow" then Kwik:HandleSlash("polestar "..(value and "on" or "off"))
    elseif key=="walkingPaths" then Kwik:HandleSlash("walkpath "..(value and "on" or "off"))

    elseif key=="observeNPCs" then settings[key]=value
    elseif key=="panel" then settings[key]=value; if Kwik.Overlay then Kwik.Overlay:Render(Kwik.activeRoute) end end
    self:Refresh()
end
function Options:Open()
    if self.category and _G.Settings and type(_G.Settings.OpenToCategory)=="function" then
        local id=self.category.GetID and self.category:GetID() or self.category
        _G.Settings.OpenToCategory(id)
    elseif self.legacyRegistered and self.frame and _G.InterfaceOptionsFrame_OpenToCategory then
        _G.InterfaceOptionsFrame_OpenToCategory(self.frame)
    elseif self.frame then self.frame:Show() end
end
local appearanceKeys={
    {"hud","HUD"}, {"map","Itinerary"}, {"planner","Planner"},
    {"paste","Paste"}, {"settings","Popups"},
}
local components={"Red","Green","Blue","Opacity"}
function Options:RefreshAppearance()
    local p=self.appearance
    if not p then return end
    local color=Kwik.Appearance:Get(p.key)
    p.updating=true
    local label=p.key
    for _,entry in ipairs(appearanceKeys) do if entry[1]==p.key then label=entry[2]; break end end
    local theme=Kwik.Appearance.themes[Kwik.Appearance:CurrentTheme()]
    p.title:SetText(theme.label.." / "..label.."  (background controls)")
    for i,slider in ipairs(p.sliders) do
        slider:SetValue(color[i]*100)
        p.values[i]:SetText(string.format("%.0f%%",color[i]*100))
    end
    p.updating=false
end
function Options:CreateAppearance()
    if self.appearance then return end
    local p={key="hud",sliders={},values={},tabs={},presets={}}; self.appearance=p
    local frame=_G.CreateFrame("Frame","KwikWaysAppearancePanel",_G.UIParent); p.frame=frame
    frame:Hide(); frame:SetSize(500,410); frame:SetPoint("CENTER",_G.UIParent,"CENTER",0,0)
    frame:SetFrameStrata("FULLSCREEN_DIALOG"); frame:SetFrameLevel(100)
    frame:SetClampedToScreen(true); frame:EnableMouse(true)
    local bg=frame:CreateTexture(nil,"BACKGROUND"); bg:SetAllPoints(frame)
    Kwik.Appearance:Bind("settings",function(color) bg:SetColorTexture(unpack(color)) end)
    p.title=frame:CreateFontString(nil,"OVERLAY","GameFontNormal")
    p.title:SetPoint("TOPLEFT",frame,"TOPLEFT",20,-16)
    local note=frame:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall"); p.note=note
    note:SetPoint("TOPLEFT",frame,"TOPLEFT",20,-38)
    note:SetText("Apply replaces custom colours. Glass is translucent, not blurred.")
    for i,entry in ipairs({{"glass","Apply Glass"},{"ellesmere","Apply Ellesmere"},{"polestar","Apply Polestar"}}) do
        local id,label=entry[1],entry[2]
        local preset=_G.CreateFrame("Button",nil,frame,"UIPanelButtonTemplate")
        preset:SetSize(145,24); preset:SetPoint("TOPLEFT",frame,"TOPLEFT",20+(i-1)*155,-55); preset:SetText(label)
        preset:SetScript("OnClick",function() Kwik.Appearance:ApplyPreset(id); Options:RefreshAppearance() end)
        p.presets[id]=preset
    end
    for i,entry in ipairs(appearanceKeys) do
        local key,label=entry[1],entry[2]
        local tab=_G.CreateFrame("Button",nil,frame,"UIPanelButtonTemplate")
        tab:SetSize(88,24); tab:SetPoint("TOPLEFT",frame,"TOPLEFT",16+(i-1)*94,-90); tab:SetText(label)
        tab:SetScript("OnClick",function() p.key=key; Options:RefreshAppearance() end)
        p.tabs[key]=tab
    end
    for i,label in ipairs(components) do
        local component=i
        local text=frame:CreateFontString(nil,"OVERLAY","GameFontHighlight")
        text:SetPoint("TOPLEFT",frame,"TOPLEFT",24,-128-(i-1)*48); text:SetText(label)
        local slider=_G.CreateFrame("Slider",nil,frame,"OptionsSliderTemplate")
        slider:SetSize(220,18); slider:SetPoint("TOPLEFT",frame,"TOPLEFT",125,-130-(i-1)*48)
        slider:SetMinMaxValues(0,100); slider:SetValueStep(1)
        if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
        p.sliders[i]=slider
        local number=frame:CreateFontString(nil,"OVERLAY","GameFontHighlight")
        number:SetPoint("LEFT",slider,"RIGHT",14,0); p.values[i]=number
        slider:SetScript("OnValueChanged",function(_,value)
            if p.updating or type(value)~="number" then return end
            local color=Kwik.Appearance:Get(p.key); color[component]=math.max(0,math.min(100,value))/100
            if Kwik.Appearance:Set(p.key,color) then number:SetText(string.format("%.0f%%",color[component]*100)) end
        end)
    end
    local reset=_G.CreateFrame("Button",nil,frame,"UIPanelButtonTemplate"); p.reset=reset
    reset:SetSize(125,24); reset:SetPoint("BOTTOMLEFT",frame,"BOTTOMLEFT",16,16); reset:SetText("Reset window")
    reset:SetScript("OnClick",function() Kwik.Appearance:Reset(p.key); Options:RefreshAppearance() end)
    local resetAll=_G.CreateFrame("Button",nil,frame,"UIPanelButtonTemplate"); p.resetAll=resetAll
    resetAll:SetSize(110,24); resetAll:SetPoint("LEFT",reset,"RIGHT",8,0); resetAll:SetText("Reset all")
    resetAll:SetScript("OnClick",function() Kwik.Appearance:ResetAll(); Options:RefreshAppearance() end)
    local close=_G.CreateFrame("Button",nil,frame,"UIPanelButtonTemplate"); p.close=close
    close:SetSize(80,24); close:SetPoint("BOTTOMRIGHT",frame,"BOTTOMRIGHT",-16,16); close:SetText("Close")
    close:SetScript("OnClick",function() frame:Hide() end)
    frame:SetScript("OnShow",function() Options:RefreshAppearance() end)
    self:RefreshAppearance()
end

function Options:Init()
    if self.frame then return end
    local frame=_G.CreateFrame("Frame", "KwikWaysOptionsPanel", _G.UIParent)
    self.frame=frame; frame.name="KwikWays"
    frame:Hide()
    local title=frame:CreateFontString(nil,"ARTWORK","GameFontNormalLarge")
    title:SetPoint("TOPLEFT",frame,"TOPLEFT",20,-20); title:SetText("KwikWays")
    for i,entry in ipairs(choices) do
        local key,label=entry[1],entry[2]
        local check=_G.CreateFrame("CheckButton",nil,frame,"UICheckButtonTemplate")
        check:SetSize(26,26); check:SetPoint("TOPLEFT",frame,"TOPLEFT",20,-35-i*31)
        local text=frame:CreateFontString(nil,"ARTWORK","GameFontHighlight")
        text:SetPoint("LEFT",check,"RIGHT",4,0); text:SetText(label)
        check:SetScript("OnClick",function(btn) Options:Set(key,btn:GetChecked()) end)
        self.checks[key]=check
    end
    local speedLabel=frame:CreateFontString(nil,"ARTWORK","GameFontHighlight")
    speedLabel:SetPoint("TOPLEFT",frame,"TOPLEFT",24,-366); speedLabel:SetText("Speed: auto or 0.5–5")
    local speed=_G.CreateFrame("EditBox",nil,frame,"InputBoxTemplate"); self.speed=speed
    speed:SetSize(75,24); speed:SetPoint("LEFT",speedLabel,"RIGHT",15,0); speed:SetAutoFocus(false)
    local apply=_G.CreateFrame("Button",nil,frame,"UIPanelButtonTemplate"); self.speedApply=apply
    apply:SetSize(75,24); apply:SetPoint("LEFT",speed,"RIGHT",10,0); apply:SetText("Apply")
    apply:SetScript("OnClick",function() Kwik:HandleSlash("speed "..(speed:GetText() or "")); Options:Refresh() end)
    local appearance=_G.CreateFrame("Button",nil,frame,"UIPanelButtonTemplate"); self.appearanceButton=appearance
    appearance:SetSize(145,24); appearance:SetPoint("TOPLEFT",frame,"TOPLEFT",24,-401)
    appearance:SetText("Appearance…")
    appearance:SetScript("OnClick",function()
        Options:CreateAppearance(); Options:RefreshAppearance(); Options.appearance.frame:Show()
    end)
    frame:SetScript("OnShow",function() Options:Refresh() end)
    frame:SetScript("OnHide",function() if Options.appearance then Options.appearance.frame:Hide() end end)
    if _G.Settings and type(_G.Settings.RegisterCanvasLayoutCategory)=="function"
        and type(_G.Settings.RegisterAddOnCategory)=="function" then
        self.category=_G.Settings.RegisterCanvasLayoutCategory(frame,"KwikWays")
        _G.Settings.RegisterAddOnCategory(self.category)
    elseif _G.InterfaceOptions_AddCategory then
        _G.InterfaceOptions_AddCategory(frame); self.legacyRegistered=true
    end
    if not ((self.category and _G.Settings and type(_G.Settings.OpenToCategory)=="function")
        or (self.legacyRegistered and type(_G.InterfaceOptionsFrame_OpenToCategory)=="function")) then
        frame:SetSize(460,460); frame:SetPoint("CENTER",_G.UIParent,"CENTER",0,0)
        frame:SetFrameStrata("DIALOG"); frame:SetClampedToScreen(true); frame:EnableMouse(true)
        local background=frame:CreateTexture(nil,"BACKGROUND")
        background:SetAllPoints(frame)
        Kwik.Appearance:Bind("settings",function(color) background:SetColorTexture(unpack(color)) end)
        local close=_G.CreateFrame("Button",nil,frame,"UIPanelButtonTemplate"); self.closeButton=close
        close:SetSize(75,24); close:SetPoint("BOTTOMRIGHT",frame,"BOTTOMRIGHT",-15,15); close:SetText("Close")
        close:SetScript("OnClick",function() frame:Hide() end)
    end
    self:Refresh()
    if _G.Minimap then
        local button=_G.CreateFrame("Button","KwikWaysOptionsMinimapButton",_G.Minimap)
        self.minimapButton=button
        button:SetSize(30,30)
        local function position(angle)
            local radians=math.rad(angle)
            local x,y=math.cos(radians),math.sin(radians)
            if _G.GetMinimapShape and _G.GetMinimapShape()=="SQUARE" then
                local scale=math.max(math.abs(x),math.abs(y)); x,y=x/scale,y/scale
            end
            button:ClearAllPoints()
            button:SetPoint("CENTER",_G.Minimap,"CENTER",x*(_G.Minimap:GetWidth()/2+5),y*(_G.Minimap:GetHeight()/2+5))
        end
        local angle=Kwik.db.settings.minimapButtonAngle
        position(type(angle)=="number" and angle==angle and math.abs(angle)<math.huge and angle or 315)
        button:RegisterForDrag("LeftButton")
        button:SetScript("OnDragStart",function(dragButton)
            dragButton:SetScript("OnUpdate",function()
                if not (_G.GetCursorPosition and _G.Minimap.GetCenter
                    and _G.Minimap.GetEffectiveScale and math.atan2) then return end
                local mx,my=_G.Minimap:GetCenter()
                local cx,cy=_G.GetCursorPosition()
                local scale=_G.Minimap:GetEffectiveScale()
                if not (mx and my and cx and cy and scale and scale>0) then return end
                local nextAngle=math.deg(math.atan2(cy/scale-my,cx/scale-mx))%360
                Kwik.db.settings.minimapButtonAngle=nextAngle; position(nextAngle)
            end)
        end)
        button:SetScript("OnDragStop",function(dragButton) dragButton:SetScript("OnUpdate",nil) end)
        if Kwik.db.settings.minimapButton==false then button:Hide() end
        local icon=button:CreateTexture(nil,"ARTWORK")
        icon:SetAllPoints(button); icon:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
        button:RegisterForClicks("LeftButtonUp")
        button:SetScript("OnClick",function() Options:Open() end)
    end
end

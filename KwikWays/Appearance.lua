-- Window background colours only: never change a parent frame's alpha.
local _, Kwik = ...
local A = { targets={}, styleTargets={} }
Kwik.Appearance = A
-- Independent approximations of the references; no external artwork or assets.
A.themes = {
    glass={label="Glass",backgrounds={
        hud={.075,.082,.095,.78}, map={.075,.082,.095,.84},
        planner={.075,.082,.095,.78}, paste={.075,.082,.095,.78}, settings={.075,.082,.095,.90},
    }, edge={.72,.78,.86,.24}, accent={.55,.72,.9,.8}},
    ellesmere={label="Ellesmere-inspired",backgrounds={
        hud={.06,.05,.04,.90}, map={.06,.05,.04,.93},
        planner={.06,.05,.04,.90}, paste={.06,.05,.04,.90}, settings={.06,.05,.04,.95},
    }, edge={1,1,1,.18}, accent={.08,.72,.54,.85}},
    polestar={label="Polestar-inspired",backgrounds={
        hud={.08,.10,.17,.90}, map={.08,.10,.17,.93},
        planner={.08,.10,.17,.90}, paste={.08,.10,.17,.90}, settings={.08,.10,.17,.95},
    }, edge={.8,.72,.56,.30}, accent={.88,.70,.38,.85}},
}
A.defaults=A.themes.glass.backgrounds
function A:CurrentTheme()
    local settings=Kwik.db and Kwik.db.settings
    local id=settings and settings.appearanceTheme
    return self.themes[id] and id or "glass"
end
local function valid(c)
    if type(c)~="table" then return false end
    for i=1,4 do
        local n=c[i]
        if type(n)~="number" or n~=n or n<0 or n>1 then return false end
    end
    return true
end
A.ValidColor=valid
local function copy(c) return {c[1],c[2],c[3],c[4]} end
function A:Get(key)
    local default=self.themes[self:CurrentTheme()].backgrounds[key]
    if not default then return nil end
    local settings=Kwik.db and Kwik.db.settings
    local saved=settings and type(settings.appearance)=="table" and settings.appearance[key]
    return copy(valid(saved) and saved or default)
end
function A:Apply(key)
    local color=self:Get(key)
    if not color then return end
    for _,apply in ipairs(self.targets[key] or {}) do apply(copy(color)) end
end
function A:Bind(key,apply)
    if not self.defaults[key] or type(apply)~="function" then return nil end
    self.targets[key]=self.targets[key] or {}
    self.targets[key][#self.targets[key]+1]=apply
    apply(self:Get(key)); return true
end
function A:Set(key,color)
    if not (self.defaults[key] and valid(color) and Kwik.db and Kwik.db.settings) then return nil end
    local settings=Kwik.db.settings
    if type(settings.appearance)~="table" then settings.appearance={} end
    settings.appearance[key]=copy(color)
    self:Apply(key); return true
end
function A:Reset(key)
    if not self.defaults[key] then return nil end
    local settings=Kwik.db and Kwik.db.settings
    if settings and type(settings.appearance)=="table" then settings.appearance[key]=nil end
    self:Apply(key); return true
end
function A:BindStyle(apply)
    if type(apply)~="function" then return nil end
    self.styleTargets[#self.styleTargets+1]=apply
    local theme=self.themes[self:CurrentTheme()]
    apply(copy(theme.edge),copy(theme.accent)); return true
end
function A:ApplyStyle()
    local theme=self.themes[self:CurrentTheme()]
    for _,apply in ipairs(self.styleTargets) do apply(copy(theme.edge),copy(theme.accent)) end
end
function A:ApplyPreset(id)
    if not (self.themes[id] and Kwik.db and Kwik.db.settings) then return nil end
    local settings=Kwik.db.settings
    settings.appearanceTheme=id
    if type(settings.appearance)=="table" then
        for key in pairs(self.defaults) do settings.appearance[key]=nil end
    end
    for key in pairs(self.defaults) do self:Apply(key) end
    self:ApplyStyle()
    return true
end
function A:ResetAll()
    for key in pairs(self.defaults) do self:Reset(key) end
end

local ADDON = ...
local VERSION = "0.3.0-alpha"
local db, panel, capture, keyButton
local views = {}
local optionsPanel, optionsCategory, minimapButton
local ICON = "Interface\\Icons\\Trade_Fishing"
local UpdateMinimap
local owner = CreateFrame("Frame", "AnglerForthBindingOwner", UIParent, "SecureHandlerStateTemplate")
local events = CreateFrame("Frame")
local active, channel, binding, looted = false, false, nil, false
local ready = false
local catches, recorded = {}, false
local ranks = { [7620]=true, [7731]=true, [7732]=true, [18248]=true, [131474]=true, [131476]=true }
local defaults = { enabled=true, audio=true, quiet=true, loot=true, background=false, icon=true, minimap=true, masterOverride=false }
local volumeDefaults={sfxVolume=100, masterVolume=100}
local volumeCVars={sfxVolume="Sound_SFXVolume", masterVolume="Sound_MasterVolume"}
local function Volume(v, fallback)
    v=tonumber(v)
    if not v or v~=v then return fallback end
    return math.max(0,math.min(100,math.floor(v+.5)))
end
local function Say(s) print("|cff65c9bcAnglerForth:|r "..s) end
local function Combat() return InCombatLockdown() or UnitAffectingCombat("player") end
local function Dead() return UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") end
local function SpellName(id)
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    if GetSpellInfo then return GetSpellInfo(id) end
end
local function FishingName() return SpellName(7620) or SpellName(131474) or "Fishing" end
local function FishingChannel()
    local name, _, _, _, _, _, _, id = UnitChannelInfo("player")
    return name ~= nil and (ranks[id] == true or name == FishingName())
end
local function HasPole()
    local id = GetInventoryItemID("player",16)
    if not id then return false end
    local f = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    if not f then return false end
    local _, _, _, _, _, class, subclass = f(id)
    return class == 2 and subclass == 20
end
local function GetCV(name)
    local f = C_CVar and C_CVar.GetCVar or GetCVar
    if not f then return nil end
    local ok,v=pcall(f,name); if ok and v~=nil then return tostring(v) end
end
local function SetCV(name,v)
    local f = C_CVar and C_CVar.SetCVar or SetCVar
    if not f then return false end
    local ok=pcall(f,name,tostring(v)); return ok and GetCV(name)==tostring(v)
end
local function SameValue(a,b)
    return a==b or (tonumber(a)~=nil and tonumber(a)==tonumber(b))
end
local function Restore(only)
    if not db or type(db.restore)~="table" then return end
    for name, entry in pairs(db.restore) do
        if not only or name==only then
        if type(entry)=="table" and entry.original~=nil and entry.applied~=nil then
            local current=GetCV(name)
            if current==nil or not SameValue(current,entry.applied) or SameValue(current,entry.original) then
                db.restore[name]=nil
            else
                SetCV(name,entry.original)
                if SameValue(GetCV(name),entry.original) then db.restore[name]=nil end
            end
        else db.restore[name]=nil end
        end
    end
    if not next(db.restore) then db.restore=nil end
end
local function Apply(name,value)
    local old=GetCV(name); value=tostring(value)
    if old==nil or SameValue(old,value) then return end
    db.restore=db.restore or {}
    if db.restore[name] then return end
    db.restore[name]={original=old,applied=value}
    SetCV(name,value)
    local current=GetCV(name)
    if current==nil or SameValue(current,old) then db.restore[name]=nil
    else db.restore[name].applied=current end
    if not next(db.restore) then db.restore=nil end
end
local function ApplyFishingSettings()
    Apply("SoftTargetInteract", 3)
    Apply("SoftTargetInteractArc", 2)
    Apply("SoftTargetInteractRange", 60)
    if db.icon then
        Apply("SoftTargetIconGameObject",1)
        Apply("SoftTargetIconInteract",1)
    end
    if db.background then Apply("Sound_EnableSoundWhenGameIsInBG",1) end
    if db.audio then
        Apply("Sound_EnableAllSound",1)
        Apply("Sound_EnableSFX",1)
        Apply("Sound_SFXVolume",db.sfxVolume/100)
        if db.masterOverride then Apply("Sound_MasterVolume",db.masterVolume/100) end
        if db.quiet then
            Apply("Sound_EnableMusic",0)
            Apply("Sound_EnableAmbience",0)
            Apply("Sound_EnableDialog",0)
        end
    end
end
local function RefreshUI()
    if #views == 0 then return end
    local text, r,g,b
    if not db.enabled then text,r,g,b="Disabled",.72,.75,.78
    elseif Combat() then text,r,g,b="Paused in combat",1,.65,.32
    elseif not db.key then text,r,g,b="Choose a fishing key",1,.79,.42
    elseif not HasPole() then text,r,g,b="Equip your fishing pole",1,.79,.42
    elseif not active then text,r,g,b="Binding unavailable",1,.65,.32
    elseif channel then text,r,g,b="Line cast - press on splash",.42,.85,.76
    else text,r,g,b="Ready to cast",.42,.85,.76 end
    local existing=db.key and GetBindingAction(db.key) or ""
    for _,view in ipairs(views) do
        view.status:SetText(text); view.status:SetTextColor(r,g,b)
        view.keyButton:SetText(db.key or "Choose key")
        view.bindLabel:SetText(existing~="" and ("Normal binding: "..existing) or "Normal keybinds are preserved.")
        for k,v in pairs(view.checkboxes) do v:SetChecked(db[k]) end
        view.refreshing=true
        for _,k in ipairs({"quiet","masterOverride"}) do
            if db.audio then view.checkboxes[k]:Enable() else view.checkboxes[k]:Disable() end
        end
        for k,slider in pairs(view.sliders) do
            slider:SetValue(db[k]); slider.valueText:SetText(db[k].."%")
            local enabled=db.audio and (k~="masterVolume" or db.masterOverride) and not Combat()
            if enabled then slider:Enable(); slider:SetAlpha(1) else slider:Disable(); slider:SetAlpha(.45) end
        end
        view.refreshing=false
    end
end
local function ClearBinding()
    if InCombatLockdown() then return false end
    ClearOverrideBindings(owner); binding=nil; return true
end
-- A secure state transition removes only this addon's temporary overrides.
owner:SetAttribute("_onstate-afcombat", [[ if newstate == "combat" then self:ClearBindings() end ]])
RegisterStateDriver(owner,"afcombat","[combat] combat; peace")
local function Sync()
    if not ready then return end
    local can=db.enabled and db.key and HasPole() and not Combat() and not Dead()
    local now=can and FishingChannel() or false
    local was=channel
    channel=not not now
    if channel and not was then looted=false; recorded=false; ApplyFishingSettings()
    elseif not channel and was then Restore() end
    if not channel and db.restore then Restore() end
    if Combat() then
        active=false
        if not InCombatLockdown() then ClearBinding() end
        binding=nil; RefreshUI(); return
    end
    local desired=can and (channel and "interact" or "cast") or nil
    local signature=desired and (db.key..":"..desired) or nil
    if signature~=binding then
        ClearBinding()
        if desired then
            local ok, result
            if desired=="interact" then ok,result=pcall(SetOverrideBinding,owner,true,db.key,"INTERACTTARGET")
            else ok,result=pcall(SetOverrideBindingSpell,owner,true,db.key,FishingName()) end
            if ok and result~=false then binding=signature else Say("Could not assign this key.") end
        end
    end
    active=binding~=nil
    RefreshUI()
end
local function ChangeOption(k,v)
    if Combat() then Say("Change settings outside combat."); RefreshUI(); return end
    if volumeCVars[k] then
        v=Volume(v,volumeDefaults[k])
        if db[k]==v then return end
        db[k]=v
        if channel and db.enabled and db.audio and (k~="masterVolume" or db.masterOverride) then
            Restore(volumeCVars[k]); Apply(volumeCVars[k],v/100)
        end
        RefreshUI(); return
    end
    db[k]=v
    if k=="minimap" then UpdateMinimap(); RefreshUI(); return end
    if channel then Restore(); if db.enabled then ApplyFishingSettings() end end
    Sync()
end
local function EndCapture()
    if capture then
        local old=capture; capture=nil
        old:EnableKeyboard(false); if old.EnableGamePadButton then old:EnableGamePadButton(false) end; old:Hide()
    end
end
local function SetKey(key)
    if Combat() then EndCapture(); Say("Bind keys outside combat."); return end
    ClearBinding(); db.key=key; EndCapture(); Sync()
    Say(key and ("Fishing key: "..key) or "Fishing key cleared.")
end
local function SaveInput(key)
    if not key then return end
    key=key:upper()
    if key=="ESCAPE" then EndCapture(); return end
    if key=="UNKNOWN" or key=="LSHIFT" or key=="RSHIFT" or key=="LCTRL" or key=="RCTRL" or key=="LALT" or key=="RALT" or key=="SHIFT" or key=="CTRL" or key=="ALT" or key=="BUTTON1" or key=="BUTTON2" then return end
    local prefix=""
    if IsAltKeyDown() then prefix=prefix.."ALT-" end
    if IsControlKeyDown() then prefix=prefix.."CTRL-" end
    if IsShiftKeyDown() then prefix=prefix.."SHIFT-" end
    SetKey(prefix..key)
end
local function Label(parent,template,text,x,y)
    local f=parent:CreateFontString(nil,"OVERLAY",template); f:SetPoint("TOPLEFT",x,y); f:SetText(text); return f
end
local function Button(parent,text,w,x,y,fn)
    local b=CreateFrame("Button",nil,parent,"UIPanelButtonTemplate"); b:SetSize(w,26); b:SetPoint("TOPLEFT",x,y); b:SetText(text); b:SetScript("OnClick",fn); return b
end
local function BuildControls(panel)
    local view={checkboxes={},sliders={}}
    views[#views+1]=view
    local logo=panel:CreateTexture(nil,"ARTWORK"); logo:SetSize(32,32); logo:SetPoint("TOPLEFT",20,-17); logo:SetTexture(ICON); logo:SetTexCoord(.08,.92,.08,.92)
    Label(panel,"GameFontNormalLarge","AnglerForth",62,-19):SetTextColor(.45,.88,.78)
    Label(panel,"GameFontHighlightSmall","ONE KEY  /  ONE CATCH",63,-43):SetTextColor(.65,.75,.77)
    view.status=Label(panel,"GameFontNormal","",20,-73)
    local function Section(text,y)
        local band=panel:CreateTexture(nil,"ARTWORK"); band:SetColorTexture(.12,.27,.29,.60)
        band:SetPoint("TOPLEFT",15,y); band:SetPoint("TOPRIGHT",-15,y); band:SetHeight(23)
        Label(panel,"GameFontNormal",text,23,y-5):SetTextColor(.58,.91,.84)
    end
    local function Check(k,text,y)
        local c=CreateFrame("CheckButton",nil,panel,"UICheckButtonTemplate"); c:SetPoint("TOPLEFT",15,y); c:SetSize(26,26)
        local l=c:CreateFontString(nil,"OVERLAY","GameFontHighlight"); l:SetPoint("LEFT",c,"RIGHT",4,0); l:SetText(text)
        c:SetScript("OnClick",function(self) ChangeOption(k,self:GetChecked() and true or false) end); view.checkboxes[k]=c
    end
    local function Slider(k,text,y)
        local slider=CreateFrame("Slider",nil,panel,"BackdropTemplate")
        slider:SetPoint("TOPLEFT",23,y-22); slider:SetSize(354,16); slider:SetOrientation("HORIZONTAL")
        slider:SetMinMaxValues(0,100); slider:SetValueStep(1)
        if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
        slider:EnableMouse(true)
        local track=slider:CreateTexture(nil,"BACKGROUND"); track:SetColorTexture(.13,.21,.23,1); track:SetPoint("LEFT",0,0); track:SetPoint("RIGHT",0,0); track:SetHeight(6)
        slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
        local thumb=slider:GetThumbTexture(); if thumb then thumb:SetSize(20,20) end
        Label(panel,"GameFontHighlight",text,23,y)
        slider.valueText=panel:CreateFontString(nil,"OVERLAY","GameFontHighlight"); slider.valueText:SetPoint("TOPRIGHT",-23,y); slider.valueText:SetTextColor(.58,.91,.84)
        view.sliders[k]=slider
        slider:SetScript("OnValueChanged",function(_,value)
            if not view.refreshing then ChangeOption(k,value) end
        end)
    end
    Section("Fishing controls",-95)
    Check("enabled","Enable one-key fishing",-121)
    Label(panel,"GameFontHighlight","Fishing key",23,-158)
    view.keyButton=Button(panel,"Choose key",140,130,-152,function()
        if Combat() then Say("Bind keys outside combat."); return end
        EndCapture(); capture=view.capture; capture:Show(); capture:EnableKeyboard(true); capture:SetPropagateKeyboardInput(false); if capture.EnableGamePadButton then capture:EnableGamePadButton(true) end
    end)
    Button(panel,"Clear",84,282,-152,function() SetKey(nil) end)
    view.bindLabel=Label(panel,"GameFontHighlightSmall","",23,-183); view.bindLabel:SetWidth(354); view.bindLabel:SetJustifyH("LEFT"); view.bindLabel:SetTextColor(.65,.75,.77)
    Check("loot","Automatically loot fishing catches",-205)
    Section("Fishing audio",-240)
    Check("audio","Use custom fishing sound settings",-267)
    Slider("sfxVolume","Fishing sound effects volume",-302)
    Check("masterOverride","Override master volume while fishing",-347)
    Slider("masterVolume","Fishing master volume",-380)
    Check("quiet","Mute music, ambience and dialogue",-425)
    Check("background","Play fishing sounds in background",-451)
    Label(panel,"GameFontHighlightSmall","Sound levels are restored when fishing ends.",23,-482):SetTextColor(.68,.78,.79)
    Section("Display and minimap",-507)
    Check("icon","Show interaction icon over bobber",-533)
    Check("minimap","Show minimap button",-559)
    Label(panel,"GameFontHighlightSmall","Equip a pole. Press to cast, then press on the splash.",23,-596):SetTextColor(.68,.78,.79)
    Label(panel,"GameFontHighlightSmall","WoW: Forever  |  "..VERSION,23,-616):SetTextColor(.48,.60,.62)
    local captureFrame=CreateFrame("Frame",nil,panel,"BackdropTemplate"); captureFrame:SetAllPoints(); captureFrame:SetFrameLevel(panel:GetFrameLevel()+20)
    captureFrame:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8"}); captureFrame:SetBackdropColor(.025,.05,.06,.99); captureFrame:EnableMouse(true)
    Label(captureFrame,"GameFontNormalLarge","Press your fishing key",43,-85):SetTextColor(.45,.88,.78)
    Label(captureFrame,"GameFontHighlight","Keyboard, extra mouse button or gamepad",43,-122)
    Label(captureFrame,"GameFontHighlightSmall","Escape cancels. Left/right click are reserved.",43,-151)
    Button(captureFrame,"Cancel",120,140,-212,EndCapture)
    captureFrame:SetScript("OnKeyDown",function(_,key) SaveInput(key) end)
    captureFrame:EnableMouseWheel(true); captureFrame:SetScript("OnMouseWheel",function(_,delta) SaveInput(delta>0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN") end)
    captureFrame:SetScript("OnMouseDown",function(_,button) local map={MiddleButton="BUTTON3",Button4="BUTTON4",Button5="BUTTON5"}; SaveInput(map[button] or button:match("^Button(%d+)$") and ("BUTTON"..button:match("%d+"))) end)
    if captureFrame.EnableGamePadButton then captureFrame:SetScript("OnGamePadButtonDown",function(_,button) SaveInput(button) end) end
    captureFrame:Hide(); view.capture=captureFrame
    panel:SetScript("OnHide",function() if capture==view.capture then EndCapture() end end)
    panel:SetScript("OnShow",RefreshUI)
    RefreshUI()
    return view
end
local function BuildScrollableControls(parent,top)
    local scroll=CreateFrame("ScrollFrame",nil,parent,"UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT",4,-top); scroll:SetPoint("BOTTOMRIGHT",-26,8)
    local content=CreateFrame("Frame",nil,scroll)
    content:SetSize(400,640); scroll:SetScrollChild(content)
    local view=BuildControls(content)
    return view
end
local function BuildUI()
    if panel then return end
    panel=CreateFrame("Frame","AnglerForthPanel",UIParent,"BackdropTemplate")
    panel:SetSize(440,math.min(680,math.max(320,UIParent:GetHeight()-40))); panel:SetPoint("CENTER"); panel:SetFrameStrata("DIALOG"); panel:SetClampedToScreen(true)
    panel:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=1}); panel:SetBackdropColor(.035,.065,.075,.98); panel:SetBackdropBorderColor(.20,.36,.38,1)
    panel:EnableMouse(true); panel:SetMovable(true); panel:RegisterForDrag("LeftButton"); panel:SetScript("OnDragStart",panel.StartMoving); panel:SetScript("OnDragStop",panel.StopMovingOrSizing)
    local close=CreateFrame("Button",nil,panel,"UIPanelCloseButton"); close:SetPoint("TOPRIGHT",-3,-3)
    panel:Hide(); tinsert(UISpecialFrames,"AnglerForthPanel")
    local view=BuildScrollableControls(panel,24); keyButton=view.keyButton
end
local function Open() BuildUI(); panel:Show(); RefreshUI() end
local function RegisterOptions()
    if optionsPanel then return end
    optionsPanel=CreateFrame("Frame","AnglerForthOptionsPanel",UIParent)
    optionsPanel.name="AnglerForth"
    optionsPanel:Hide()
    BuildScrollableControls(optionsPanel,8)
    optionsPanel:SetScript("OnShow",RefreshUI)
    if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
        local ok,category=pcall(function()
            local c=Settings.RegisterCanvasLayoutCategory(optionsPanel,optionsPanel.name)
            Settings.RegisterAddOnCategory(c)
            return c
        end)
        if ok then optionsCategory=category; return end
    end
    if InterfaceOptions_AddCategory then
        local ok=pcall(InterfaceOptions_AddCategory,optionsPanel)
        if ok then optionsCategory=optionsPanel end
    end
end
local function OpenOptions()
    if panel then panel:Hide() end
    if optionsCategory and optionsCategory~=optionsPanel and Settings and Settings.OpenToCategory then
        local ok=pcall(function() Settings.OpenToCategory(optionsCategory:GetID()) end)
        if ok then return end
    elseif optionsCategory and InterfaceOptionsFrame_OpenToCategory then
        local ok=pcall(function() InterfaceOptionsFrame_OpenToCategory(optionsPanel); InterfaceOptionsFrame_OpenToCategory(optionsPanel) end)
        if ok then return end
    end
    Open()
end
local function PositionMinimap()
    if not minimapButton then return end
    local a=math.rad(db.minimapAngle or 225)
    local w,h=Minimap:GetWidth(),Minimap:GetHeight()
    if w<=0 or h<=0 then w,h=140,140 end
    local x,y=math.cos(a),math.sin(a)
    local shape=GetMinimapShape and GetMinimapShape() or "ROUND"
    local square=shape=="SQUARE"
    if square then local m=math.max(math.abs(x),math.abs(y)); x,y=x/m,y/m end
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER",Minimap,"CENTER",x*(w/2+3),y*(h/2+3))
end
local function DragMinimap()
    local x,y=GetCursorPosition(); local scale=Minimap:GetEffectiveScale()
    local cx,cy=Minimap:GetCenter()
    if not cx or not cy or scale<=0 then return end
    x,y=x/scale-cx,y/scale-cy
    local atan2=math.atan2 or function(a,b) return math.atan(a,b) end
    db.minimapAngle=(math.deg(atan2(y,x))+360)%360
    PositionMinimap()
end
UpdateMinimap=function()
    if not minimapButton then return end
    if db.minimap then PositionMinimap(); minimapButton:Show() else minimapButton:Hide() end
end
local function BuildMinimap()
    if minimapButton or not Minimap then return end
    local b=CreateFrame("Button","AnglerForthMinimapButton",Minimap)
    minimapButton=b
    b:SetSize(31,31); b:SetFrameStrata("MEDIUM"); b:SetFrameLevel(Minimap:GetFrameLevel()+8)
    b:RegisterForClicks("LeftButtonUp","RightButtonUp"); b:RegisterForDrag("LeftButton")
    local bg=b:CreateTexture(nil,"BACKGROUND"); bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background"); bg:SetSize(24,24); bg:SetPoint("CENTER")
    local art=b:CreateTexture(nil,"ARTWORK"); art:SetTexture(ICON); art:SetSize(20,20); art:SetPoint("CENTER"); art:SetTexCoord(.08,.92,.08,.92); b.icon=art
    local border=b:CreateTexture(nil,"OVERLAY"); border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder"); border:SetSize(53,53); border:SetPoint("TOPLEFT",0,0)
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    b:SetScript("OnClick",function(_,button) if button=="RightButton" then ChangeOption("enabled",not db.enabled) else OpenOptions() end end)
    b:SetScript("OnDragStart",function(self) GameTooltip:Hide(); self:SetScript("OnUpdate",DragMinimap); DragMinimap() end)
    b:SetScript("OnDragStop",function(self) self:SetScript("OnUpdate",nil); DragMinimap() end)
    b:SetScript("OnHide",function(self) self:SetScript("OnUpdate",nil) end)
    b:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_LEFT"); GameTooltip:AddLine("AnglerForth",.45,.88,.78)
        GameTooltip:AddLine(db.enabled and "Fishing enabled" or "Fishing disabled",1,1,1)
        GameTooltip:AddLine("Left-click: Settings",1,1,1); GameTooltip:AddLine("Right-click: Toggle fishing",1,1,1)
        GameTooltip:AddLine("Drag: Move around minimap",.7,.7,.7); GameTooltip:Show()
    end)
    b:SetScript("OnLeave",function() GameTooltip:Hide() end)
    if Minimap.HookScript then Minimap:HookScript("OnSizeChanged",PositionMinimap) end
    UpdateMinimap()
end
local function Loot(auto)
    if not db.enabled or not db.key or not HasPole() or Combat() then return end
    if type(IsFishingLoot)~="function" or not IsFishingLoot() then return end
    local n=GetNumLootItems(); if not n or n<1 then return end
    if not recorded then
        recorded=true
        for i=1,n do
            local _,name,qty=GetLootSlotInfo(i)
            if name and (not GetLootSlotLink or GetLootSlotLink(i)) then
                catches[name]=(catches[name] or 0)+(tonumber(qty) or 1)
            end
        end
    end
    if not db.loot or looted or auto then return end
    looted=true
    for i=n,1,-1 do if not LootSlotHasItem or LootSlotHasItem(i) then LootSlot(i) end end
end
local function ShowLog()
    local names={}; for name in pairs(catches) do names[#names+1]=name end
    table.sort(names)
    Say("Session catches:")
    if #names==0 then Say("No catches recorded yet.") end
    for _,name in ipairs(names) do print("  "..name.." x"..catches[name]) end
end
local function Init()
    if type(AnglerForthDB)~="table" then AnglerForthDB={} end
    db=AnglerForthDB
    for k,v in pairs(defaults) do if type(db[k])~="boolean" then db[k]=v end end
    for k,v in pairs(volumeDefaults) do db[k]=Volume(db[k],v) end
    if type(db.key)~="string" or db.key=="" then db.key=nil end
    if type(db.minimapAngle)~="number" or db.minimapAngle~=db.minimapAngle then db.minimapAngle=225 end
    Restore(); ready=true
    RegisterOptions(); BuildMinimap()
    SLASH_ANGLERFORTH1="/anglerforth"; SLASH_ANGLERFORTH2="/afish"
    SlashCmdList.ANGLERFORTH=function(msg)
        msg=(msg or ""):lower():match("^%s*(.-)%s*$")
        if msg=="on" then ChangeOption("enabled",true)
        elseif msg=="off" then ChangeOption("enabled",false)
        elseif msg=="options" then OpenOptions()
        elseif msg=="minimap" then ChangeOption("minimap",not db.minimap)
        elseif msg=="clear" then SetKey(nil)
        elseif msg=="log" then ShowLog()
        elseif msg=="resetlog" then catches={}; Say("Session log cleared.")
        elseif msg=="bind" then Open(); keyButton:Click()
        elseif msg=="status" then Say((db.enabled and "Enabled" or "Disabled").." | Key: "..(db.key or "not assigned").." | Pole: "..(HasPole() and "equipped" or "not equipped").." | Mode: "..(binding or "inactive"))
        else OpenOptions() end
    end
    Sync()
    if not db.welcomed then db.welcomed=true; Say("Type /anglerforth to choose your fishing key.") end
end
for _,e in ipairs({"ADDON_LOADED","PLAYER_ENTERING_WORLD","PLAYER_EQUIPMENT_CHANGED","PLAYER_REGEN_DISABLED","PLAYER_REGEN_ENABLED","PLAYER_DEAD","PLAYER_ALIVE","PLAYER_UNGHOST","UNIT_SPELLCAST_CHANNEL_START","UNIT_SPELLCAST_CHANNEL_STOP","UNIT_SPELLCAST_CHANNEL_UPDATE","UNIT_SPELLCAST_INTERRUPTED","LOOT_READY","LOOT_OPENED","LOOT_CLOSED","PLAYER_LOGOUT","SPELLS_CHANGED"}) do events:RegisterEvent(e) end
events:SetScript("OnEvent",function(_,e,a,...)
    if e=="ADDON_LOADED" then if a==ADDON then Init() end; return end
    if not ready then return end
    if e=="PLAYER_LOGOUT" then Restore(); return end
    if e=="LOOT_READY" or e=="LOOT_OPENED" then Loot(a); return end
    if e=="LOOT_CLOSED" then looted=false; recorded=false; return end
    if e=="PLAYER_REGEN_DISABLED" then EndCapture(); Restore(); if not InCombatLockdown() then ClearBinding() end; active=false; binding=nil; channel=false; RefreshUI(); return end
    if e:find("^UNIT_") and a~="player" then return end
    if e=="PLAYER_DEAD" then Restore(); ClearBinding(); active=false; channel=false; RefreshUI(); return end
    if e=="PLAYER_ENTERING_WORLD" then BuildMinimap(); UpdateMinimap() end
    Sync()
    -- Some clients update channel information just after the stop/start event.
    if e:find("^UNIT_") and C_Timer and C_Timer.After then C_Timer.After(0,Sync) end
end)

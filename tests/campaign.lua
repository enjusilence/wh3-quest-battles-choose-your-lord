-- Run this fixture against the script extracted from the finished pack.
local load_mod,included,excluded,costs=...
local tests, messages = 0, {}
local handlers, timers, tick, multiplayer = {}, {}, nil, true
local id, faction, ui, active, selected_c, fallback, list_reads
local function check(x, msg)
    if not x then error(debug.traceback(msg or ("failed check " .. (tests+1))) .. "\n" .. table.concat(messages,"\n",math.max(1,#messages-10))) end
    tests = tests + 1
end
local function contains(s)
    for _,line in ipairs(messages) do if line:find(s,1,true) then return true end end
    return false
end
local function expect(s)
    check(contains(s), "missing " .. s .. "\n" .. table.concat(messages,"\n"))
end
local function reset() messages = {} end
local clock,open_panels=0,{}
local refuse_close,hud_ignored,delayed_close,blocked,skip_hud_query,drop_closed
local hud_calls,fallback_calls=0,0
local function fire(event, ctx)
    if event=="PanelOpenedCampaign" then open_panels[ctx]=true end
    if event=="PanelClosedCampaign" then open_panels[ctx]=nil end
    handlers[event](type(ctx)=="string" and {string=ctx} or ctx)
end
local function run_timers(interval)
    local until_ms=interval and clock+interval
    local n=0
    while #timers>0 do
        table.sort(timers,function(a,b) return a.at<b.at end)
        if until_ms and timers[1].at>until_ms then break end
        local job=table.remove(timers,1)
        clock=job.at
        n=n+1
        assert(n<150,"unexpected polling")
        job.fn()
    end
    clock=until_ms or clock
end

-- The sandbox need not provide file I/O.
io = nil
function ModLog(s)
    if s:find(" ERROR ",1,true) then _G.last_error=s end
    messages[#messages+1]=s
end
core = {add_listener=function(_,key,event,cond,fn,persistent)
    assert(not handlers[event] and cond and persistent)
    handlers[event] = fn
end}
faction = {name=function() return "local" end,command_queue_index=function() return 7 end}
cm = {
    add_first_tick_callback=function(_,fn) tick=fn end,
    is_multiplayer=function() return multiplayer end,
    real_callback=function(_,fn,ms) timers[#timers+1]={fn=fn,ms=ms,at=clock+ms} end,
    callback=function(self,fn,sec) self:real_callback(fn,sec*1000) end,
    get_local_faction_name=faction.name, get_local_faction=function() return faction end,
    get_campaign_ui_manager=function() return {
        get_char_selected_cqi=function() return id end,
        is_panel_open=function(_,p) return open_panels[p] end,
        get_open_blocking_or_event_panel=function() return blocked or (open_panels.events and "events") or (open_panels.objectives_screen and "objectives_screen") end
    } end,
    get_character_by_cqi=function(_,q) assert(q==id); return selected_c end,
    char_name_to_string=function() return "Maff'ketel" end
}
local function commander(block,foreign)
    local c
    local f = {command_queue_index=function() return 1807 end,
        general_character=function() return c end,
        unit_list=function() return {num_items=function() return 19 end} end}
    c = {is_null_interface=function() return false end,command_queue_index=function() return 3087 end,
        faction=function() return foreign and {name=function() return "foreign" end} or faction end,
        character_type=function() return block~="hero" end,is_wounded=function() return block=="wounded" end,
        has_military_force=function() return block~="no_army" end,is_besieging=function() return block=="siege" end,
        military_force=function() return f end}
    return c
end
local function select_lord(block,foreign)
    selected_c = commander(block,foreign)
    id = 3087
    fire("CharacterSelected",{character=function() return selected_c end})
end
local function mission(key,uid,show)
    local m = {uid=uid,["MissionRecordContext.Key"]=key,["FactionContext.FactionRecordContext.Key"]="local",
        ["MissionDefinitionContext.Header"]="Same title",CompletionStatus=0,IsTeleportEnabled=true,
        ShouldShowTeleportButton=show, TeleportReasonTooltip="Free\nteleport",
        ["IsContextValid(QuestCharacterContext)"]=false, ["MissionRecordContext.QuestCharacter"]="",
        ["IsContextValid(MissionRecordContext.BattleSetPieceRecordContext)"]=true,
        ["MissionRecordContext.BattleSetPieceRecordContext.TeleportCost"]=0}
    function m:Call(field)
        local pos=field:match("^IsCurrentContext%(FactionContext%.ActiveMissionList%.At%((%d+)%)%)$")
        if pos then return active[tonumber(pos)+1]==self end
        return self[field]
    end
    return m
end
local function query(path)
    if path=="ActiveMissionList.Size" then list_reads=list_reads+1; return #active end
    local i,f=path:match("^ActiveMissionList%.At%((%d+)%)%.(.+)$")
    return active[tonumber(i)+1]:Call(f)
end
common = {get_context_value=function(kind,cqi,path)
    if kind=='IsHUDPanelOpen("objectives_screen", true)' then
        if skip_hud_query then return nil end
        return open_panels.objectives_screen==true
    end
    if kind=="LocLanguage" then return "en" end
    if kind=="CcoCampaignCharacter" then return cqi==id end
    if kind=="CcoCampaignMission" then
        for _,m in ipairs(active) do if m.uid==cqi then return m:Call(path) end end
    end
    if fallback then error("CQI reader unavailable") end
    assert(kind=="CcoCampaignFaction" and cqi==7)
    return query(path)
end}
local close_count=0
local function do_close(p)
    assert(open_panels[p])
    close_count=close_count+1
    if refuse_close then return end
    if drop_closed then open_panels[p]=nil; return end
    if delayed_close then cm:real_callback(function() fire("PanelClosedCampaign",p) end,delayed_close)
    else fire("PanelClosedCampaign",p) end
end
CampaignUI={
    ClosePanel=function(p)
        if p=="objectives_screen" then return end -- 0.12 in the supplied trace
        assert(p=="events")
        do_close(p)
    end,
    CloseCurrentHUDPanel=function()
        assert(open_panels.objectives_screen and not open_panels.events and not blocked)
        fallback_calls=fallback_calls+1
        do_close("objectives_screen")
    end
}
common.call_context_command=function(cmd)
    assert(cmd=='DoIf(IsHUDPanelOpen("objectives_screen", true), ToggleHUDPanel("objectives_screen"))')
    hud_calls=hud_calls+1
    if not hud_ignored and open_panels.objectives_screen then do_close("objectives_screen") end
end
function cco(kind,name)
    assert(name=="local" and kind=="CcoCampaignFaction")
    return {Call=function(_,p) return query(p) end}
end

local function node(parent,name,context)
    local o={parent=parent,name=name,ctx=context,children={},shown=true}
    if parent then parent.children[#parent.children+1]=o end
    function o:IsInteractive() return self.interactive==true end
    function o:IsDisabled() return self.disabled==true end
    function o:Address() return self end
    function o:Id() return self.name end
    function o:VisibleFromRoot() return self.shown and (not self.parent or self.parent:VisibleFromRoot()) end
    function o:GetContextObject() if not self.no_obj then return self.ctx end end
    function o:GetContextObjectId() return self.ctx and self.ctx.uid end
    function o:CurrentState() return "active" end
    function o:Width() return self.width or (self.name=="teleport" and 380 or 280) end
    function o:Height() return self.height or 51 end
    function o:Position() return self.x or 900,self.y or 520 end
    function o:Parent() return self.parent end
    function o:SetVisible(v) self.shown=v end
    function o:SetInteractive(v) self.interactive=v end
    function o:SetImagePath(v) self.image=v end
    function o:SetTooltipText(v) self.tooltip=v end
    function o:GetStateText() return self.text end
    function o:SetStateText(v) self.text=v end
    function o:SetDockingPoint(v) self.dock=v end
    function o:SetDockOffset(x,y) self.x,self.y=x,y end
    function o:SetCanResizeWidth() end
    function o:SetCanResizeHeight() end
    function o:Resize(w,h) self.width,self.height=w,h end
    function o:PropagatePriority(v) self.priority=v end
    function o:GetTooltipText() return self.tooltip or "" end
    return o
end
function UIComponent(x) return x end
function uicomponent_to_str(x) return (x.parent and uicomponent_to_str(x.parent).."/" or "")..x.name end
function uicomponent_descended_from(x,name)
    while x do if x.name==name then return true end; x=x.parent end
    return false
end
local function find(n,s)
    for _,v in ipairs(n.children) do
        if v.name==s then return v end
        local hit=find(v,s)
        if hit then return hit end
    end
end
function find_uicomponent(first,...)
    local n = type(first)=="string" and find(ui,first) or first
    if type(n)=="string" then return false end
    for _,s in ipairs({...}) do n=find(n,s); if not n then return false end end
    return n
end
ui=node(nil,"root")
local obj=node(ui,"objectives_screen")
local panel=node(obj,"subpanel_missions")
local card=node(panel,"mission_details_list")
local button=node(node(card,"teleport"),"button_teleport")
local event=node(ui,"events")
local review=node(node(event,"event_layouts"),"mission_review")
local qcard=node(review,"quest_details")
local qbutton=node(node(node(qcard,"quest_list_details"),"teleport"),"button_teleport")
local function forbidden() error("touched native button") end
button.SetVisible,qbutton.SetVisible=forbidden,forbidden
button.GetTooltipText,qbutton.GetTooltipText=forbidden,forbidden
local a,b,ordinary=mission("first",201,true),mission("wh3_dlc20_ie_qb_chs_azazel_daemonblade",202,true),mission("fetch",203,false)
active={ordinary,b,a}
list_reads=0
local key_handler,fail_create,pending
local treasury=500
cm.is_local_players_turn=function() return true end
cm.steal_escape_key_with_callback=function(_,k,fn) assert(not key_handler); key_handler=fn end
cm.release_escape_key_with_callback=function() key_handler=nil end
cm.model=function() return {pending_battle=function() return pending end} end
cm.is_pending_battle_active=function() return pending~=nil and pending.active==true end
faction.treasury=function() return treasury end
core.get_ui_root=function() return ui end
core.get_screen_resolution=function() return 1920,1080 end

local text=node(button,"button_txt")
local qtext=node(qbutton,"button_txt")
text.width,qtext.width=205,205
local lord=commander()
lord.command_queue_index=function() return 3907 end
lord.military_force().command_queue_index=function() return 2178 end
lord.military_force().unit_list=function() return {num_items=function() return 2 end} end
local nakai=commander()
nakai.command_queue_index=function() return 77 end
local chars={[3907]=lord,[77]=nakai}
cm.get_character_by_cqi=function(_,q) return chars[q] end
cm.char_name_to_string=function(_,c) return c==lord and "Kra'ko" or "Nakai" end
local key="wh3_main_ie_qb_lzd_nakai_golden_tributes"
local golden=mission(key,"wh2_dlc13_lzd_spirits_of_the_jungle9",true)
golden["MissionDefinitionContext.Header"]="Golden Tributes"
golden["MissionRecordContext.BattleSetPieceRecordContext.TeleportCost"]=500
golden.TeleportReasonTooltip="Teleport: {{tr:icon_money}} 500||Nakai the Wanderer"
golden.InPendingBattle=false
active={ordinary,b,golden}
local calls,turn={},true
cm.is_local_players_turn=function() return turn end
cm.teleport_and_prepare_for_battle=function(_,who,k,x,y,free,start)
    check(next(open_panels)==nil and x==-1 and y==-1 and free==false and start==false)
    calls[#calls+1]={id=who,key=k}
end
local p="objectives_screen"
local function select_char(c)
    id=c:command_queue_index()
    fire("CharacterSelected",{character=function() return c end})
end
local function deselect()
    id=-1
    fire("CharacterDeselected",{})
end
local function opening(panel,m)
    local btn=panel==p and button or qbutton
    btn.ctx=m
    btn.interactive=true
    if panel==p then card.ctx=m else qcard.ctx=m end
    fire("PanelOpenedCampaign",panel)
    run_timers(250)
    check(not btn.interactive and not last_error,last_error)
end
local function ready()
    select_char(lord)
    deselect()
    opening(p,golden)
    check(text.interactive and text.text=="Teleport · Kra'ko")
end
local function click(n)
    fire("ComponentLClickUp",{string=n:Id(),component=n})
    check(not last_error,last_error)
end
local function close()
    fire("PanelClosedCampaign",p)
    run_timers()
end
local function complete(k,c)
    pending={active=true,quest_mission_key=function() return k end,
        has_attacker=function() return true end,attacker=function() return c end,has_defender=function() return false end}
    fire("PendingBattle",{})
    pending=nil
    run_timers()
    check(not last_error,last_error)
end
load_mod()
tick()
check(not next(handlers) and not next(messages))
multiplayer=false
load_mod()
tick()
expect("missions=303")
expect("selected lord only")
check(not contains("snapshot "))
check(not contains("MissionIssued key="))
-- Reproduce the original event sequence, including the blank initial card.
select_char(lord)
deselect()
fire("PanelOpenedCampaign",p)
fire("ContextTriggerEvent","objectives_panel_context_changed")
run_timers(50)
button.ctx,card.ctx=golden,golden
button.interactive=true
click(node(panel,"CcoCampaignMissionwh2_dlc13_lzd_spirits_of_the_jungle9"))
check(#calls==0 and button.interactive)
run_timers(250)
check(text.interactive and not button.interactive and text.width==205)
check(text.text=="Teleport · Kra'ko" and text.tooltip:find("500") and not text.tooltip:find("Nakai"))
check(#button.children==1 and #button.parent.children==1)
click(text)
click(text)
check(#calls==0 and close_count==0)
run_timers(400)
check(#calls==1 and calls[1].id==3907 and calls[1].key==key and close_count==1)
complete(key,lord)
expect("army_match=true")
-- No selection or stale selection never falls back to the quest owner.
opening(p,golden)
check(not text.interactive)
click(text)
close()
select_char(lord)
deselect()
run_timers(300)
opening(p,golden)
check(not text.interactive)
close()
select_char(lord)
fire("SettlementSelected",{})
opening(p,golden)
check(not text.interactive)
close()
for _,c in ipairs({commander("hero"),commander("no_army"),commander("wounded"),commander(nil,true)}) do
    select_char(c)
    opening(p,golden)
    check(not text.interactive)
    close()
end
check(#calls==1)
-- A selected local lord is allowed even if it is the original lord.
select_char(nakai)
opening("events",golden)
deselect()
check(qtext.interactive and qtext.text=="Teleport · Nakai")
click(qtext)
run_timers(400)
check(#calls==2 and calls[2].id==77 and calls[2].key==key)
complete(key,nakai)
-- Changed card, an unrelated text, or a vanilla click must not send a command.
ready()
click(node(card,"button_txt"))
run_timers(250)
button.ctx,card.ctx=b,b
click(text)
run_timers(250)
click(button)
run_timers()
check(#calls==2)
fire("ContextTriggerEvent","objectives_panel_context_changed")
run_timers(250)
click(text)
run_timers(400)
check(#calls==3 and calls[3].key=="wh3_dlc20_ie_qb_chs_azazel_daemonblade" and calls[3].id==3907)
complete("wh3_dlc20_ie_qb_chs_azazel_daemonblade",lord)
-- Invalidations at different points before dispatch.
local function denied(action,resetfn,delay)
    local n=#calls
    ready()
    if delay then click(text); run_timers(delay) end
    action()
    if not delay then click(text) end
    run_timers()
    check(#calls==n and not last_error,last_error)
    resetfn()
    close()
end
local function noop() end
denied(function() button.interactive=true end,noop)
denied(function() button.disabled=true end,function() button.disabled=false end)
denied(function() button.ctx=b end,noop)
denied(function() golden.IsTeleportEnabled=false end,function() golden.IsTeleportEnabled=true end)
denied(function() golden.InPendingBattle=true end,function() golden.InPendingBattle=false end)
denied(function() active[4]=golden end,function() active[4]=nil end)
denied(function() treasury=0 end,function() treasury=500 end)
denied(function() turn=false end,function() turn=true end)
denied(function() chars[3907]=nil end,function() chars[3907]=lord end)
denied(function() select_char(nakai) end,noop,10)
denied(function() fire("PanelClosedCampaign",p) end,noop,10)
denied(function() button.ctx,card.ctx=b,b end,noop,10)
denied(function() refuse_close=true end,function() refuse_close=false end,10)
denied(function() fire("PanelOpenedCampaign",p) end,noop,70)
denied(function() active[3]=nil end,function() active[3]=golden end,70)
denied(function() treasury=5000 end,function() treasury=500 end,70)
denied(function() golden.CompletionStatus=1 end,function() golden.CompletionStatus=0 end,70)
denied(function() fire("FactionTurnEnd",{faction=function() return faction end}) end,noop,70)
denied(function() pending={active=true} end,function() pending=nil end,70)
denied(function() fire("MissionCancelled",{faction=function() return faction end,
    mission=function() return {mission_record_key=function() return key end} end}) end,noop,70)
-- No battle event: no retries, unlock only after the cooldown. A payment locks the mission.
ready()
click(text)
run_timers()
check(#calls==4)
expect("end no_confirmation")
ready()
click(text)
run_timers(400)
check(#calls==5)
treasury=0
run_timers(600)
treasury=500
run_timers()
expect("locked=true")
select_char(lord)
opening(p,golden)
check(not text.interactive)
click(text)
close()
check(#calls==5)
fire("FactionTurnEnd",{faction=function() return faction end})
ready()
close()
-- A template state change may reactivate the native parent. In that case
-- a simultaneous native event must cancel any queued mod command.
ready()
click(text)
click(button)
run_timers()
check(#calls==5)
close()
ready()
click(text)
button.interactive=true
run_timers()
check(#calls==5)
close()
ready()
click(text)
run_timers(80)
open_panels.events=true
run_timers()
check(#calls==5)
open_panels.events=nil
-- No text interactivity means no command, even when a click is injected.
local setter=text.SetInteractive
text.SetInteractive=function(self,v) self.interactive=false end
select_char(lord)
opening(p,golden)
click(text)
run_timers()
check(not text.interactive and #calls==5)
text.SetInteractive=setter
close()
-- Different active mission on a freshly rebuilt card, no retained UI handles.
button.parent.children={}
button=node(button.parent,"button_teleport")
text=node(button,"button_txt")
select_char(lord)
opening(p,b)
check(text.interactive)
click(text)
run_timers(400)
check(#calls==6 and calls[6].key=="wh3_dlc20_ie_qb_chs_azazel_daemonblade" and calls[6].id==3907)
complete("wh3_dlc20_ie_qb_chs_azazel_daemonblade",lord)
check(not last_error,last_error)
-- Delayed visibility, no signal and no mission row click. No UI writes
-- before visibility. Hover and card binding alone must never issue orders.
local ncall,nclose=#calls,close_count
for _,delay in ipairs({10,150,350,770,1450,2700,4100}) do
    select_char(lord)
    deselect()
    obj.shown=false
    button.interactive=true
    text.interactive=false
    text.text="Teleport"
    button.ctx,card.ctx=golden,golden
    fire("PanelOpenedCampaign",p)
    run_timers(delay)
    check(button.interactive and not text.interactive and text.text=="Teleport")
    obj.shown=true
    run_timers(3700)
    if delay>3500 then
        check(not text.interactive and button.interactive)
        fire("ComponentMouseOn",{component=button,string="button_teleport"})
        run_timers(60)
        check(not contains("hover objectives_screen id="))
    end
    check(text.interactive and not button.interactive and text.text=="Teleport · Kra'ko")
    fire("ComponentMouseOn",{component=text,string="button_txt"})

    close()
    check(#calls==ncall and close_count==nclose)
end
expect("open +240ms waiting=panel_hidden")
-- A later mission list item can emit arbitrary child IDs and string aliases.
obj.shown=true
button.parent.shown=false
select_char(lord)
fire("PanelOpenedCampaign",p)
run_timers()
button.parent.shown=true
button.interactive=true
text.interactive=false
fire("ComponentLClickUp",{string="row",component=node(panel,"tx_title")})
run_timers(300)
check(text.interactive and not button.interactive)
text.text="Teleport"
click(text)
run_timers()
check(#calls==ncall and close_count==nclose)
close()
-- Late-bound correct click, no repeated timer updates or double dispatch.
select_char(lord)
obj.shown=false
fire("PanelOpenedCampaign",p)
run_timers(350)
obj.shown=true
run_timers(210)
click(text)
click(text)
run_timers(500)
check(#calls==ncall+1 and calls[#calls].id==3907 and calls[#calls].key==key)
complete(key,lord)
check(not last_error,last_error)
-- Simulate the input that failed in 0.12. ClosePanel("objectives_screen")
-- is deliberately a no-op, even when both HUD-specific APIs work.
local n,h,f=#calls,hud_calls,fallback_calls
ready()
CampaignUI.ClosePanel(p)
check(open_panels[p] and #calls==n)
reset()
click(text)
run_timers(400)
check(hud_calls==h+1 and fallback_calls==f)
check(#calls==n+1 and calls[#calls].id==3907 and calls[#calls].key==key)
expect("closed objectives_screen")
expect("map ready id=3907")
expect("dispatch lord=3907 force=2178 key="..key)
complete(key,lord)
-- If the CCO command is ignored, the fallback closes the current HUD
-- only after revalidating its identity. No duplicate dispatch.
n,h,f=#calls,hud_calls,fallback_calls
hud_ignored=true
ready()
click(text)
run_timers(600)
check(open_panels[p] and #calls==n and fallback_calls==f)
run_timers(400)
check(not open_panels[p] and #calls==n+1 and fallback_calls==f+1 and hud_calls==h+1)
expect("close fallback CloseCurrentHUDPanel")
complete(key,lord)
-- Delayed close while the UI manager reports another panel.
hud_ignored=false
n,h,f=#calls,hud_calls,fallback_calls
delayed_close=320
ready()
click(text)
run_timers(300)
check(#calls==n and open_panels[p])
blocked="esc_menu"
run_timers(270)
check(#calls==n and not open_panels[p])
blocked=nil
run_timers(650)
check(#calls==n+1 and fallback_calls==f and hud_calls==h+1)
complete(key,lord)
delayed_close=nil
-- The player can change the card while the panel is still open. Check
-- both a silent replacement and a normal click on a second row.
hud_ignored=true
n,h,f=#calls,hud_calls,fallback_calls
denied(function() button.ctx,card.ctx=b,b end,noop,200)
expect("end changed card")
denied(function() click(node(panel,"CcoCampaignMissionwh2_dlc13_lzd_spirits_of_the_jungle10")) end,noop,200)
expect("end another panel click")
denied(function() blocked="diplomacy_dropdown" end,function() blocked=nil end,220)
denied(function() fire("PanelOpenedCampaign","esc_menu") end,function() fire("PanelClosedCampaign","esc_menu") end,220)
denied(function() skip_hud_query=true end,function() skip_hud_query=false end,220)
check(#calls==n and fallback_calls==f)
hud_ignored=false
denied(function() drop_closed=true end,function() drop_closed=false end,10)
expect("close unconfirmed")
-- A fullscreen panel may replace the journal after the first command.
-- No dispatch or closure of other panels, including if reopen is fast.
denied(function() blocked="character_details_panel" end,function() blocked=nil end,70)
denied(function() fire("PanelOpenedCampaign","events") end,function() fire("PanelClosedCampaign","events") end,70)
check(#calls==n and fallback_calls==f)
-- No-op close on both paths must time out, restore the binding, and
-- permit a successful click on another card without a stale dispatch.
refuse_close=true
ready()
click(text)
run_timers(3400)
check(#calls==n and open_panels[p] and text.interactive)
expect("end close timeout")
refuse_close=false
button.ctx,card.ctx=b,b
click(node(panel,"mission_row"))
run_timers(250)
click(text)
click(text)
run_timers(400)
check(#calls==n+1 and calls[#calls].key=="wh3_dlc20_ie_qb_chs_azazel_daemonblade" and calls[#calls].id==3907)
complete("wh3_dlc20_ie_qb_chs_azazel_daemonblade",lord)
check(not last_error,last_error)
-- The real 0.14.1 record exposed an empty field and no character.
n=#calls
-- No quest character, with the selected army still usable.
reset()
golden["IsContextValid(QuestCharacterContext)"]=false
golden["QuestCharacterContext.CQI"]=nil
ready()
click(text)
run_timers(400)
expect("db_character=empty quest_cqi=nil")
check(#calls==n+1 and calls[#calls].id==3907)
complete(key,lord)
expect("army_match=true")
-- Respect the game's availability even on a mission without an owner.
reset()
golden.IsTeleportEnabled=false
select_char(lord)
opening(p,golden)
check(not text.interactive)
click(text)
run_timers()
check(#calls==n+1)
expect("enabled=false")
close()
-- A competing DB mod could still name the original startpos character.
reset()
golden["MissionRecordContext.QuestCharacter"]="530282727"
golden["IsContextValid(QuestCharacterContext)"]=true
golden["QuestCharacterContext.CQI"]=77
golden.IsTeleportEnabled=true
select_char(nakai)
button.interactive=true
text.interactive=false
text.text="Teleport"
fire("PanelOpenedCampaign",p)
run_timers()
expect("db_character=530282727 quest_cqi=77")
check(button.interactive and not text.interactive and text.text=="Teleport")
click(button)
run_timers()
check(#calls==n+1)
close()
golden["MissionRecordContext.QuestCharacter"]=""
golden["IsContextValid(QuestCharacterContext)"]=false
golden["QuestCharacterContext.CQI"]=nil
check(not last_error,last_error)
-- Passive diagnostics: startup and an actual issue must remain distinguishable.
local probe_key="wh3_main_ie_qb_lzd_nakai_the_ogham_shard"
check(handlers.MissionGenerationFailed~=nil,"missing generation listener")
local function eventctx(k,f)
    return {faction=function() return f or faction end,
        mission=function() return {mission_record_key=function() return k end} end}
end
reset()
n=#calls
local nTimers=#timers
fire("MissionCancelled",eventctx(probe_key))
cm.turn_number=function() return 23 end
cm.get_saved_value=function(_,name) if name==key.."_issued" then return true end end
fire("FactionTurnEnd",{faction=function() return faction end})
check(not contains("snapshot "))
reset()
fire("MissionIssued",eventctx(key))
expect("MissionIssued key="..key.." faction=local turn=23 issued_flag=true")
fire("MissionSucceeded",eventctx(key))
expect("MissionSucceeded key="..key)
fire("MissionCancelled",eventctx(probe_key))
expect("MissionCancelled key="..probe_key)
fire("MissionFailed",eventctx("ordinary"))
check(not contains("MissionFailed key=ordinary"))
local faction_reads=0
local function failed()
    fire("MissionGenerationFailed",{mission=function() return key end,
        faction=function() faction_reads=faction_reads+1; error("no faction on generation failure") end})
end
reset()
failed()
expect("MissionGenerationFailed key="..key.." faction=unknown turn=23 issued_flag=true")
check(faction_reads==0 and not contains("MissionFailed key="))
reset()
fire("MissionIssued",eventctx(key,{name=function() return "foreign" end}))
check(not contains("MissionIssued"))
fire("MissionGenerationFailed",{})
check(not contains("MissionGenerationFailed key=unknown"))
check(#calls==n and #timers==nTimers and not last_error,last_error)
-- A failed generation (unknown faction) cannot cancel a valid queued click.
ready()
click(text)
failed()
fire("MissionIssued",eventctx("ordinary"))
run_timers(400)
check(#calls==n+1 and calls[#calls].id==3907)
complete(key,lord)
-- Issuance of a new instance invalidates the previously queued mission.
ready()
click(text)
fire("MissionIssued",eventctx(key))
run_timers()
expect("end mission changed")
check(#calls==n+1 and not last_error,last_error)
close()
local function swap(m)
    button.ctx,card.ctx=m,m
    active={m}
    fire("ContextTriggerEvent","objectives_panel_context_changed")
    run_timers()
    check(not last_error,last_error)
end
local function newbutton(m)
    local box=button.parent
    box.children={}
    button=node(box,"button_teleport",m)
    text=node(button,"button_txt")
    button.interactive=true
    text.interactive=false
    text.text="Teleport"
    text.tooltip="base"
    card.ctx=m
end
local function normal()
    check(button.interactive and not text.interactive and text.text=="Teleport" and text.tooltip=="base","native state")
end
local function custom()
    check(not button.interactive and text.interactive and text.text=="Teleport · Kra'ko","script state")
end
local kroak=mission("wh3_main_ie_nakai_lord_kroak",421,true)
kroak["MissionRecordContext.QuestCharacter"]="530282727"
kroak["IsContextValid(QuestCharacterContext)"]=true
kroak["QuestCharacterContext.CQI"]=77
newbutton(kroak)
select_char(lord)
fire("PanelOpenedCampaign",p)
n=#calls
swap(kroak)
normal()
swap(golden)
custom()
swap(kroak)
normal()
click(button)
run_timers()
check(#calls==n)
swap(golden)
close()
button.ctx,card.ctx=kroak,kroak
fire("PanelOpenedCampaign",p)
run_timers()
normal()
swap(golden)
custom()
newbutton(kroak)
text.text="vanilla (rebuilt)"
swap(kroak)
check(text.text=="vanilla (rebuilt)" and button.interactive and not text.interactive)
newbutton(golden)
swap(golden)
custom()
text.text="vanilla (reused)"
text.tooltip="new price"
swap(kroak)
check(text.text=="vanilla (reused)" and text.tooltip=="new price" and button.interactive and not text.interactive)
newbutton(golden)
swap(golden)
custom()
golden["MissionRecordContext.QuestCharacter"]=nil
swap(golden)
normal()
golden["MissionRecordContext.QuestCharacter"]=""
swap(golden)
custom()
golden["IsContextValid(QuestCharacterContext)"]=true
golden["QuestCharacterContext.CQI"]=77
swap(golden)
normal()
golden["IsContextValid(QuestCharacterContext)"]=false
golden["QuestCharacterContext.CQI"]=nil
swap(golden)
custom()
click(text)
run_timers(70)
golden["MissionRecordContext.QuestCharacter"]="530282727"
run_timers()
check(#calls==n)
expect("end quest owner changed")
golden["MissionRecordContext.QuestCharacter"]=""
-- Kroak with cleared DB vs unresolved original character.
kroak["MissionRecordContext.QuestCharacter"]=""
kroak["IsContextValid(QuestCharacterContext)"]=false
kroak["QuestCharacterContext.CQI"]=nil
newbutton(kroak)
select_char(lord)
fire("PanelOpenedCampaign",p)
swap(kroak)
custom()
local throt=mission("wh2_dlc16_qb_skv_final_battle_throt",436,true)
swap(throt)
normal()
local thanquol=mission("wh3_dlc29_qb_skv_thanquol_final_battle",437,true)
local other=mission("wh3_prologue_mission_retribution",438,true)
other["MissionRecordContext.BattleSetPieceRecordContext.TeleportCost"]=-1
other.ShouldShowTeleportButton=false
swap(thanquol)
normal()
swap(other)
normal()
swap(throt)
normal()
close()
local tested=0
for _,k in ipairs(included) do
    reset()
    local m=mission(k,1000+tested,true)
    m["MissionRecordContext.BattleSetPieceRecordContext.TeleportCost"]=costs[k]
    treasury=2000
    newbutton(m)
    select_char(lord)
    active={m}
    opening(p,m)
    custom()
    click(text)
    click(text)
    run_timers(500)
    tested=tested+1
    check(#calls==n+tested and calls[#calls].id==3907 and calls[#calls].key==k)
    complete(k,lord)
    expect("army_match=true")
end
check(tested==303)
n=#calls
newbutton(golden)
select_char(lord)
fire("PanelOpenedCampaign",p)
for i,k in ipairs(excluded) do
    reset()
    local m=mission(k,2000+i,true) -- even if another mod has cleared the binding
    swap(golden)
    custom()
    swap(m)
    normal()
    click(button)
    run_timers()
    check(#calls==n)
    expect("native click, no script dispatch")
end
check(#excluded==11)
close()
check(not last_error,last_error)

local savedLog=ModLog
local fallbackCount=0
out=function(msg) assert(msg:find("[QBCYL 1.0.0]",1,true)); fallbackCount=fallbackCount+1 end
ModLog=function() error("sink unavailable") end
fire("MissionIssued",eventctx(key))
ModLog=nil
fire("MissionIssued",eventctx(key))
check(fallbackCount==2)
ModLog=savedLog
fire("MissionIssued",eventctx(key))
check(fallbackCount==2)
check(not last_error,last_error)
return "PASS "..tests.." checks on ".._VERSION

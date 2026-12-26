-- The card is only a mission selector. No UI handles survive a callback.
local selected, leaving, order
local open, locks = {}, {}
local function fresh(ref)
    if not ref then return nil end
    local a=army(cm:get_character_by_cqi(ref.id))
    if a and not a.blocked and a.force==ref.force and a.units and a.units>0 then return a end
end
local function patched(m)
    return supported[m.key] and m.db_character=="" and m.original==nil
end
local function allowed(m,a)
    if not patched(m) or not a or order or locks[m.key] or m.result~="matched" or yes(m.in_pending)
        or m.state=="inactive" or m.state=="disabled" then return false end
    return cm:is_local_players_turn() and not cm:is_pending_battle_active()
        and cm:get_local_faction():treasury()>=(tonumber(m.base_cost) or 0)
end

-- Keep the template, graphics and geometry. Only the existing text child
-- receives the click. Its parent owns the native TeleportCharacter callback.
local function assignment(db, original)
    return " db_character="..(db=="" and "empty" or tostring(db)).." quest_cqi="..tostring(original)
end
-- The game can reuse this control, even across journal openings. Retain
-- only scalar values. Never call a component from a previous frame.
local styles={}
local function owned(p,b,t)
    local s=styles[p]
    if s and s.button==tostring(b:Address()) and s.text==tostring(t:Address()) then return s end
end
local function restore(p,b,t)
    local s=owned(p,b,t)
    styles[p]=nil
    if not s then return end
    if t:IsInteractive()==s.active then t:SetInteractive(s.child) end
    if t:GetStateText()==s.label then t:SetStateText(s.original) end
    if try(function() return t:GetTooltipText() end)==s.hint then
        t:SetTooltipText(s.tooltip,"",true)
    end
    if b:IsInteractive()==false and s.parent then b:SetInteractive(true) end
end
local function bind(p,source)
    local slot=open[p]
    if not slot or (order and not order.sent) then return end
    local previous=slot.bound
    slot.bound=nil
    local m,_,b=inspect_panel(p)
    if not visible(b) then
        local state=source.." waiting="..tostring(m.result).." key="..tostring(m.key)
        if m.key then state=state..assignment(m.db_character,m.original).." show="..tostring(m.show) end
        if slot.last~=state then log(state); slot.last=state end
        return
    end
    local t=find_uicomponent(b,"button_txt")
    if not visible(t) then return log(source.." text hidden") end
    if not patched(m) then
        restore(p,b,t)
        local line="vanilla "..p.." key="..tostring(m.key)
        if supported[m.key] then line=line..assignment(m.db_character,m.original) end
        if line~=slot.last then log(line); slot.last=line end
        return
    end
    local a=fresh(slot.target)
    local eligible=allowed(m,a) and not b:IsDisabled()
    local width=label_width(t,b)
    if previous and eligible and previous.width==width and previous.key==m.key and previous.instance==m.instance
        and previous.army.id==a.id and previous.army.force==a.force and previous.army.name==a.name
        and previous.reason==m.reason and previous.original==m.original
        and b:IsInteractive()==false and t:IsInteractive() and t:GetStateText()==previous.title then
        slot.bound=previous
        return
    end
    local card_log="card key="..m.key..assignment(m.db_character,m.original).." enabled="..tostring(m.enabled)
        .." show="..tostring(m.show).." state="..tostring(m.state).." cost="..tostring(m.base_cost)
    if card_log~=slot.card_log then log(card_log); slot.card_log=card_log end
    -- Only touch a visible, fully built button outside the current input event.
    local s=owned(p,b,t)
    if not s then
        s={button=tostring(b:Address()),text=tostring(t:Address()),
            parent=b:IsInteractive(),child=t:IsInteractive(),
            original=t:GetStateText() or loc.native,
            tooltip=try(function() return t:GetTooltipText() end) or ""}
        styles[p]=s
    end
    if b:IsInteractive() then b:SetInteractive(false) end
    if t:IsInteractive() then t:SetInteractive(false) end
    if b:IsInteractive()~=false then return log("native still interactive") end
    local ok=eligible
    local fits=fitter(t,width)
    local title,tip
    if order then
        title=fit_status(fits,loc.wait)
        tip=loc.wait
    elseif not slot.target then
        title=fit_status(fits,loc.select,loc.compact)
        tip=loc.hint
    elseif not ok then
        title=fit_status(fits,loc.blocked)
        tip=loc.unavailable
    else
        title=fit_lord(fits,a.name)
        tip=loc.native.." · "..a.name
        local cost=tostring(m.reason or ""):match("{{tr:icon_money}}%s*([%d][%d ,%.]*)")
        if cost then tip=tip.."\n{{tr:icon_money}} "..cost end
    end
    if ok then
        t:SetInteractive(true)
        if t:IsInteractive() and b:IsInteractive()==false then
            slot.bound={army=a,key=m.key,instance=m.instance,reason=m.reason,original=m.original,title=title,width=width}
        else
            title=fit_status(fits,loc.blocked)
            tip=loc.unavailable
        end
    end
    t:SetStateText(title)
    t:SetTooltipText(tip,"",true)
    if slot.bound and (t:GetStateText()~=title or b:IsInteractive()~=false or not t:IsInteractive()) then
        t:SetInteractive(false)
        slot.bound=nil
        t:SetStateText(fit_status(fits,loc.blocked))
        tip=loc.unavailable
        t:SetTooltipText(tip,"",true)
        log("button verification failed")
    end
    s.active,s.label,s.hint=t:IsInteractive(),t:GetStateText(),tip
    local line=p.." match="..tostring(m.result).." key="..tostring(m.key).." lord="..tostring(a and a.id)
        .." native="..tostring(b:IsInteractive()).." text="..tostring(t:IsInteractive()).." ready="..tostring(slot.bound~=nil)
    if line~=slot.last then log(line); slot.last=line end
end
local function refresh(p,why)
    local slot=open[p]
    if not slot or (order and not order.sent) then return end
    local token={}
    slot.token,slot.bound=token,nil
    -- Slow or rebuilt card: retry with finite backoff. Stop after a stable
    -- binding. No reads in PanelOpenedCampaign / ContextTriggerEvent.
    local function schedule(ms)
        cm:real_callback(function()
            if open[p]~=slot or slot.token~=token or (order and not order.sent) then return end
            if ms>240 and slot.bound then return end
            guard("bind",function() bind(p,(why or "refresh").." +"..ms.."ms") end)
        end,ms)
    end
    for _,ms in ipairs({40,240,500,950,1800,3500}) do schedule(ms) end
end
local function finish(job,why,uncertain)
    if not job or order~=job then return end
    if uncertain then locks[job.key]=true end
    order=nil
    log("end "..why.." key="..job.key.." locked="..tostring(uncertain==true)
        .." sent="..tostring(job.sent==true).." lord="..job.army.id)
    for p in pairs(open) do refresh(p) end
end
on_error=function()
    if order then finish(order,"error",order.sent) end
end
local function after(j,ms,fn)
    cm:real_callback(function()
        if order==j then guard("order",fn,j) end
    end,ms)
end
local function record_battle(j)
    local pb=cm:model():pending_battle()
    local key=pb:quest_mission_key()
    local function match(c)
        return c and not c:is_null_interface() and c:command_queue_index()==j.army.id
            and c:has_military_force() and c:military_force():command_queue_index()==j.army.force
    end
    local same=(pb:has_attacker() and match(pb:attacker())) or (pb:has_defender() and match(pb:defender()))
    local gold=try(function() return cm:get_local_faction():treasury() end)
    log("PendingBattle key="..tostring(key).." army_match="..tostring(same)
        .." gold_delta="..tostring(gold and (gold-j.gold)).." requested="..j.key.." lord="..j.army.id)
    finish(j,"battle",key~=j.key or not same)
end
local function probe(j,final)
    if cm:is_pending_battle_active() then return record_battle(j) end
    local a=fresh(j.army)
    local delta=cm:get_local_faction():treasury()-j.gold
    local moved=not a or a.x~=j.army.x or a.y~=j.army.y
    j.changed=j.changed or moved or delta<0
    log("probe delta="..delta.." moved="..tostring(moved))
    if final then finish(j,"no_confirmation",j.changed) end
end
local function map_blocker()
    local ui=cm:get_campaign_ui_manager()
    if next(open) then return "open:"..tostring(next(open)) end
    if ui:is_panel_open(objectives) then return "manager:objectives_screen" end
    if ui:is_panel_open(events) then return "manager:events" end
    return ui:get_open_blocking_or_event_panel()
end
local function dispatch(j)
    if order~=j or j.sent or not j.closed then return end
    if map_blocker() or not cm:is_local_players_turn() or cm:is_multiplayer()
        or cm:is_pending_battle_active() then return finish(j,"map unavailable") end
    local a=fresh(j.army)
    if not a or a.x~=j.army.x or a.y~=j.army.y or a.units~=j.army.units or a.stance~=j.army.stance
        or j.gold~=cm:get_local_faction():treasury() then return finish(j,"army or gold changed") end
    local m={key=j.key}
    local err,field=lookup_active(m)
    if err or tonumber(m.status)~=0 or not yes(m.enabled) or not yes(m.show)
        or yes(field("InPendingBattle")) then return finish(j,err or "mission unavailable") end
    if not supported[j.key] or field("MissionRecordContext.QuestCharacter")~=""
        or yes(field("IsContextValid(QuestCharacterContext)")) then
        return finish(j,"quest owner changed")
    end
    if j.cost and tonumber(field("MissionRecordContext.BattleSetPieceRecordContext.TeleportCost"))~=tonumber(j.cost) then
        return finish(j,"cost changed")
    end
    if field("MissionRecordContext.Key")~=j.key then return finish(j,"key changed") end
    local ui_id=try(function() return cm:get_campaign_ui_manager():get_char_selected_cqi() end)
    log("map"..assignment(field("MissionRecordContext.QuestCharacter"),j.original)
        .." ui_cqi="..tostring(ui_id).." stance="..tostring(a.stance).." units="..tostring(a.units)
        .." xy="..tostring(a.x)..","..tostring(a.y).." base_cost="..tostring(j.cost))
    j.sent=true
    log("dispatch lord="..a.id.." force="..a.force.." key="..j.key.." original="..tostring(j.original).." gold="..j.gold)
    cm:teleport_and_prepare_for_battle(a.id,j.key,-1,-1,false,false)
    log("dispatch returned key="..j.key)
    after(j,500,function(job) probe(job,false) end)
    after(j,6000,function(job) probe(job,true) end)
end
local function wait_map(j)
    if j.queued or j.sent or not j.closed then return end
    local blocker=map_blocker()
    if blocker then
        if j.blocker~=blocker then log("waiting for map "..tostring(blocker)) end
        j.blocker=blocker
        return
    end
    j.queued=true
    log("map ready id="..j.army.id)
    cm:callback(function()
        if order==j then guard("dispatch",dispatch,j) end
    end,0.1)
end
-- Objectives is a HUD panel. The scoped conditional is also used in
-- hud_campaign.twui.xml. Never toggle a panel blindly or click a UI button.
local hud_query='IsHUDPanelOpen("objectives_screen", true)'
local hud_close='DoIf('..hud_query..', ToggleHUDPanel("objectives_screen"))'
local function close_source(job,slot,fallback)
    if job.sent or job.closed or job.queued then return end
    local p=job.panel
    if open[p]~=slot then return finish(job,"lost source panel") end
    local ui=cm:get_campaign_ui_manager()
    local blocker=ui:get_open_blocking_or_event_panel()
    if blocker and blocker~=p then return finish(job,"another panel "..tostring(blocker)) end
    if not cm:is_local_players_turn() or cm:is_pending_battle_active() then
        return finish(job,"campaign changed")
    end
    local current,_,button=inspect_panel(p)
    if not patched(current) or current.result~="matched" or current.key~=job.key or current.instance~=job.instance
        or not visible(button) or button:IsInteractive()~=false then
        if fallback and not visible(find_uicomponent(p)) then return end
        return finish(job,"changed card")
    end
    job.closing=true
    if p==events then
        log("close event panel")
        CampaignUI.ClosePanel(events)
        return
    end
    local hud=try(common.get_context_value,hud_query)
    if not fallback then
        log("close objectives via HUD command hud="..tostring(hud).." blocker="..tostring(blocker))
        local ok,err=pcall(common.call_context_command,hud_close)
        if not ok then log("HUD command error "..tostring(err)) end
    elseif blocker==objectives and ui:is_panel_open(objectives) and yes(hud)
        and not open[events] and not ui:is_panel_open(events) and not job.interrupted then
        -- Only if the exact same HUD panel and mission are still active.
        log("close fallback CloseCurrentHUDPanel")
        CampaignUI.CloseCurrentHUDPanel()
    else
        log("skip HUD fallback hud="..tostring(hud).." blocker="..tostring(blocker))
    end
end
local function clicked(p,node)
    local slot=open[p]
    local ref=slot and slot.bound
    if not ref or order then return end
    local m,_,b=inspect_panel(p)
    if not visible(b) or b:IsInteractive()~=false or b:IsDisabled() then return log("native state changed") end
    local t=find_uicomponent(b,"button_txt")
    if not visible(t) or not t:IsInteractive() or t:Address()~=node:Address() then return log("text target changed") end
    if t:GetStateText()~=ref.title then return refresh(p,"label changed") end
    local a=fresh(slot.target)
    if not allowed(m,a) or m.key~=ref.key or m.instance~=ref.instance or m.reason~=ref.reason
        or m.original~=ref.original or a.id~=ref.army.id or a.force~=ref.army.force then
        log("click rejected: changed"); return refresh(p)
    end
    local j={panel=p,army=a,key=m.key,instance=m.instance,original=m.original,cost=m.base_cost,
        gold=cm:get_local_faction():treasury()}
    slot.token,slot.bound=nil,nil
    order=j
    log("click key="..j.key.." id="..a.id.." force="..a.force.." panel="..p
        .." instance="..tostring(j.instance).." turn="..turn_label().." cost="..tostring(j.cost))
    -- Finish the current mouse event before closing the journal. Never send
    -- inside a panel or from a close event without a verified button click.
    after(j,40,function(job) close_source(job,slot,false) end)
    if p==objectives then
        after(j,650,function(job) close_source(job,slot,true) end)
    end
    for _,ms in ipairs({160,450,850,1300,1800,2500}) do after(j,ms,wait_map) end
    after(j,3000,function(job)
        if job.sent then return end
        if job.queued then return finish(job,"campaign tick timeout") end
        if job.closed then return finish(job,"map timeout "..tostring(map_blocker())) end
        log("close unconfirmed visible="..tostring(visible(find_uicomponent(p)))..
            " manager="..tostring(cm:get_campaign_ui_manager():is_panel_open(p)))
        finish(job,"close timeout")
    end)
end

local function clear_selection()
    selected,leaving=nil,nil
    for p,s in pairs(open) do s.target=nil; refresh(p) end
end
local function init()
    if cm:is_multiplayer() then return end
    local raw_language=try(common.get_context_value,"LocLanguage")
    local language=get_language(raw_language)
    loc=languages[language]
    log("language="..tostring(raw_language).." locale="..language)
    log("session "..cm:get_local_faction_name().." selected lord only missions=303")
    listen("CharacterSelected",function(ctx)
        local a=army(ctx:character())
        if order and not order.sent and (not a or a.id~=order.army.id or a.force~=order.army.force) then
            finish(order,"selection changed")
        end
        selected,leaving=a,nil
        for p,s in pairs(open) do s.target=a; refresh(p) end
    end)
    listen("CharacterDeselected",function()
        -- WH3 clears selection immediately before opening objectives, or
        -- immediately after opening the panel. Keep it for this opening only.
        local old=selected
        selected,leaving=nil,nil
        if old and not next(open) and not order then
            leaving=old
            cm:real_callback(function() if leaving==old then leaving=nil end end,220)
        end
    end)
    listen("SettlementSelected",function()
        clear_selection()
        if order and not order.sent then finish(order,"settlement") end
    end)
    listen("PanelOpenedCampaign",function(ctx)
        local p=ctx.string
        if not panels[p] then
            leaving=nil
            if order and not order.sent then order.interrupted=true end
            return
        end
        if order and not order.sent then finish(order,"reopened") end
        local target=selected or leaving
        leaving=nil
        open[p]={target=target}
        log("open "..p.." id="..tostring(target and target.id))
        refresh(p,"open")
    end)
    listen("PanelClosedCampaign",function(ctx)
        local p=ctx.string
        if not panels[p] then return end
        log("closed "..p)
        open[p]=nil
        if order and not order.sent and order.panel==p then
            if not order.closing then finish(order,"manual close")
            elseif not order.closed then
                order.closed=true
                after(order,50,wait_map)
            end
        end
        for other in pairs(open) do refresh(other) end
    end)
    listen("ContextTriggerEvent",function(ctx)
        local p=signals[ctx.string]
        if p and open[p] then refresh(p,"context") end
    end)
    listen("ComponentMouseOn",function(ctx)
        if order or not next(open) or not ctx.component then return end
        if ctx.string and ctx.string~="button_txt" and ctx.string~="button_teleport" and ctx.string~="teleport" then return end
        local node=UIComponent(ctx.component)
        local id=node:Id()
        if id=="button_txt" and not uicomponent_descended_from(node,"button_teleport") then return end
        if id~="button_txt" and id~="button_teleport" and id~="teleport" then return end
        for p,slot in pairs(open) do
            if uicomponent_descended_from(node,p) then
                if not slot.bound or id=="button_teleport" then
                    if not slot.hover_retry then
                        slot.hover_retry=true
                        refresh(p,"hover")
                    end
                end
            end
        end
    end)
    listen("ComponentLClickUp",function(ctx)
        if not next(open) or not ctx.component then return end
        local node,id
        if ctx.string=="button_teleport" then
            id=ctx.string
        else
            node=UIComponent(ctx.component)
            if not node then return end
            id=node:Id()
        end
        if id=="button_teleport" then
            log("native click, no script dispatch")
            if order and not order.sent then finish(order,"native click") end
            for _,slot in pairs(open) do slot.bound,slot.token=nil,nil end
            return
        end
        if order then
            if not order.sent and not order.closed and uicomponent_descended_from(node,order.panel)
                and not uicomponent_descended_from(node,"button_teleport") then
                finish(order,"another panel click")
            end
            return
        end
        if id=="button_txt" then
            if uicomponent_descended_from(node,"button_teleport") then
                for p in pairs(open) do
                    if uicomponent_descended_from(node,p) then return clicked(p,node) end
                end
            end
        end
        -- Mission rows can report a nested label or icon as the event source.
        for p,slot in pairs(open) do
            if uicomponent_descended_from(node,p) then
                slot.hover_retry=nil
                refresh(p,"click")
            end
        end
    end)
    for _,event in ipairs({"MissionIssued","MissionFailed","MissionCancelled","MissionSucceeded"}) do
        local kind=event
        listen(event,function(ctx)
            local faction=try(function() return ctx:faction():name() end)
            if faction and faction~=cm:get_local_faction_name() then return end
            local key=try(function() return ctx:mission():mission_record_key() end)
            if type(key)~="string" or key=="" then key=nil end
            trace_mission(kind,key,faction)
            if order and not order.sent and faction and key==order.key then finish(order,"mission changed") end
        end)
    end
    -- This event provides only a mission key, not a mission object or faction.
    listen("MissionGenerationFailed",function(ctx)
        local key=try(function() return ctx:mission() end)
        if type(key)~="string" or key=="" then key=nil end
        trace_mission("MissionGenerationFailed",key,nil)
    end)
    listen("PendingBattle",function()
        if order and order.sent then record_battle(order)
        elseif order then finish(order,"other battle") end
        clear_selection()
    end)
    listen("FactionTurnEnd",function(ctx)
        if ctx:faction():name()==cm:get_local_faction_name() then
            open,locks,order={},{},nil
            clear_selection()
        end
    end)
end
cm:add_first_tick_callback(function() guard("init",init) end)

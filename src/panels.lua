local objectives, events = "objectives_screen", "events"
local function visible(uic)
    return uic and uic:VisibleFromRoot() or false
end

local function find_card(panel)
    local root = find_uicomponent(panel)
    if not visible(root) then return nil, "panel_hidden" end
    local card
    if panel == objectives then
        card = find_uicomponent(root, "subpanel_missions", "mission_details_list")
        if not visible(card) then card = find_uicomponent(root, "mission_details_list") end
    elseif panel == events then
        card = find_uicomponent(root, "mission_review", "quest_details")
        if not visible(card) then card = find_uicomponent(root, "quest_details") end
    end
    if not visible(card) then return nil, "no_visible_card" end
    return card
end

local function ui_context(node)
    local id = try(function() return node:GetContextObjectId("CcoCampaignMission") end)
    if id == "" or id == false or id == 0 then id = nil end
    local obj = try(function() return node:GetContextObject("CcoCampaignMission") end)
    if not obj and id then
        obj = {Call=function(_, field)
            return common.get_context_value("CcoCampaignMission", id, field)
        end}
    end
    if not obj then return nil, nil, id end
    local key = optional(obj, "MissionRecordContext.Key")
    if type(key) ~= "string" or key == "" then return nil, nil, id end
    return obj, key, id
end

local function inspect_panel(panel)
    local card, reason = find_card(panel)
    local m = {panel=panel, result=reason}
    if not card then return m end
    local box = find_uicomponent(card, "teleport")
    local b = (box and find_uicomponent(box, "button_teleport")) or find_uicomponent(card, "button_teleport")
    m.visible = visible(b)
    if m.visible then
        m.state = try(function() return b:CurrentState() end)
    end
    local context
    local function collect(node)
        if not visible(node) then return true end
        local obj, key, id = ui_context(node)
        if not obj then return true end
        if (m.key and m.key ~= key) or (m.instance and id and tostring(m.instance) ~= tostring(id)) then
            m.other_key, m.other_id = key, id
            m.result = "context_conflict"
            return false
        end
        if not context then
            context, m.key, m.source = obj, key, node:Id()
        end
        m.instance = m.instance or id
        return true
    end
    if not collect(b) or not collect(box) or not collect(card) then return m end
    if not context then m.result = "no_context"; return m end
    if not supported[m.key] then
        m.result = "vanilla"
        return m, box, b
    end
    inspect_mission(context, m)
    return m, box, b
end

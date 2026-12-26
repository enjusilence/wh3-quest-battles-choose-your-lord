-- Quest Battles — Choose Your Lord / campaign data. All reads are synchronous.
local function try(fn, ...)
    local ok, value = pcall(fn, ...)
    if ok then return value end
    return nil
end

local function yes(x) return x == true or x == 1 end
local function read(obj, field) return obj:Call(field) end
local function optional(obj, field) return try(read, obj, field) end

local function army(c)
    if not c or c:is_null_interface() then return nil, "missing" end
    if c:faction():name() ~= cm:get_local_faction_name() then return nil, "foreign" end
    if not c:character_type("general") then return nil, "not_general" end
    if c:is_wounded() then return nil, "wounded" end
    if not c:has_military_force() then return nil, "no_army" end
    local f = c:military_force()
    local leader = f:general_character()
    local id = c:command_queue_index()
    if leader:is_null_interface() or leader:command_queue_index() ~= id then return nil, "not_leader" end
    local name = try(function() return cm:char_name_to_string(c) end)
    if not name or name == "" or name == "<no forename>" then name = c:character_subtype_key() end
    local a = {id=id, force=f:command_queue_index(), name=name,
        stance=try(function() return f:active_stance() end),
        x=try(function() return c:logical_position_x() end),
        y=try(function() return c:logical_position_y() end),
        units=try(function() return f:unit_list():num_items() end)}
    if c:is_besieging() then a.blocked = "besieging" end
    if try(function() return c:has_garrison_residence() and c:garrison_residence():is_under_siege() end) then
        a.blocked = "besieged"
    end
    return a
end

local function mission_reader()
    local faction = cm:get_local_faction()
    local id = faction:command_queue_index()
    local function get(field)
        return common.get_context_value("CcoCampaignFaction", id, field)
    end
    local size = tonumber(try(get, "ActiveMissionList.Size"))
    if size then return get, size end
    local obj = cco("CcoCampaignFaction", faction:name())
    return function(field) return obj:Call(field) end, tonumber(obj:Call("ActiveMissionList.Size"))
end

-- A key match does not prove that a historic event refers to the current instance.
-- Never pass a list index or a CCO reference to a later callback.
local function lookup_active(m)
    local get, size = mission_reader()
    if not size or size < 0 or size % 1 ~= 0 then return "list_unavailable" end
    local path, unreadable
    for i=0,size-1 do
        local p = "ActiveMissionList.At(" .. i .. ")"
        local key = try(get, p .. ".MissionRecordContext.Key")
        if type(key) ~= "string" or key == "" then unreadable = true
        elseif key == m.key then
            if path then return "duplicate_key" end
            path = p
        end
    end
    if unreadable then return "list_incomplete" end
    if not path then return "not_active" end
    m.status = try(get, path .. ".CompletionStatus")
    m.enabled = try(get, path .. ".IsTeleportEnabled")
    m.show = try(get, path .. ".ShouldShowTeleportButton")
    if try(get, path .. ".MissionRecordContext.Key") ~= m.key then return "list_changed" end
    return nil, function(field) return try(get,path .. "." .. field) end, path
end

local function match_active(context, m)
    local reason,_,path = lookup_active(m)
    if reason then return reason end
    m.same = optional(context, "IsCurrentContext(FactionContext." .. path .. ")")
    if tonumber(m.status) ~= 0 or tonumber(m.card_status) ~= 0 then return "inactive" end
    if m.owner ~= cm:get_local_faction_name() then return "owner_unverified" end
    if not yes(m.same) then return "instance_unverified" end
    -- Some UI bindings expose only the CCO itself, without its cache ID.
    -- IsCurrentContext still verifies the unique, active object on every read.
    m.instance = m.instance or ("active/" .. m.key)
    if not yes(m.show) or not yes(m.card_show) or not m.visible then return "no_teleport" end
    if not yes(m.enabled) or not yes(m.card_enabled) then return "teleport_unavailable" end
    return "matched"
end

local function inspect_mission(context, m)
    m.db_character = optional(context, "MissionRecordContext.QuestCharacter")
    m.card_status = optional(context, "CompletionStatus")
    m.owner = optional(context, "FactionContext.FactionRecordContext.Key")
    m.card_show = optional(context, "ShouldShowTeleportButton")
    m.card_enabled = optional(context, "IsTeleportEnabled")
    m.title = optional(context, "MissionDefinitionContext.Header")
    if m.visible or yes(m.card_show) then
        m.in_pending = optional(context, "InPendingBattle")
        m.reason = optional(context, "TeleportReasonTooltip")
        if yes(optional(context, "IsContextValid(QuestCharacterContext)")) then
            m.original = optional(context, "QuestCharacterContext.CQI")
        end
        local battle = "MissionRecordContext.BattleSetPieceRecordContext"
        if yes(optional(context, "IsContextValid(" .. battle .. ")")) then
            m.base_cost = optional(context, battle .. ".TeleportCost")
        end
    end
    m.result = match_active(context, m)
end

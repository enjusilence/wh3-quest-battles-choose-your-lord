-- Prefer the campaign mod log. Logging must never interrupt a game command.
local seq=0
local function log(line)
    seq=seq+1
    local entry="[QBCYL 1.0.0] "..seq.." "..tostring(line):gsub("[\r\n]+"," ")
    if type(ModLog)=="function" then
        local ok,result=pcall(ModLog,entry)
        if ok and result~=false then return end
    end
    if out then pcall(function() out(entry) end) end
end

-- The vanilla rank-up script sets this before the mission is actually issued.
-- Log the flag as an observation only. Never write it or act on it.
local function flag_for(key)
    if not key then return "unknown" end
    local ok,value=pcall(function() return cm:get_saved_value(key.."_issued") end)
    if not ok then return "unknown" end
    return tostring(value)
end
local function turn_label()
    return tostring(try(function() return cm:turn_number() end) or "unknown")
end
local function trace_mission(event, key, faction)
    if not key or not supported[key] then return end
    local gold=try(function() return cm:get_local_faction():treasury() end)
    log(event.." key="..key.." faction="..tostring(faction or "unknown")
        .." turn="..turn_label().." issued_flag="..flag_for(key).." gold="..tostring(gold))
end

local on_error
local function guard(where, fn, ctx)
    local ok, err = pcall(fn, ctx)
    if not ok then log("ERROR " .. where .. " " .. tostring(err)) if on_error then pcall(on_error) end end
end

local function listen(event, fn)
    core:add_listener("qbcyl_" .. event, event, true, function(ctx)
        guard(event, fn, ctx)
    end, true)
end

local signals = {
    objectives_panel_context_changed=objectives,
    event_mission_review_visibility_changed=events,
    event_quest_details_visibility_changed=events
}
local panels = {[objectives]=true,[events]=true}

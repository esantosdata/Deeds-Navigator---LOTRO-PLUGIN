-- Interpret the indexed objective conditions exported by LOTRO Companion.

DeedsNavigator = DeedsNavigator or {}

local Discovery = {}
DeedsNavigator.Discovery = Discovery

local function conditionKey(objective, condition)
    return tostring(objective) .. ":" .. tostring(condition)
end

function Discovery.FromImport(catalog, running)
    local discovered, counts = {}, {}
    if type(running) ~= "table" then return discovered, counts end
    for id, raw in pairs(running) do
        local deed = catalog.byId[id]
        if deed and deed.discover and type(raw) == "string" then
            local conditions = {}
            for objective, condition, complete, count in raw:gmatch("(%d+):(%d+):([01]):(%d+)") do
                conditions[conditionKey(objective, condition)] = {
                    completed = complete == "1",
                    count = tonumber(count),
                }
            end

            local completed, total, reported = 0, 0, false
            for _, goal in ipairs(deed.discover) do
                local required = goal[3]
                total = total + required
                local condition = conditions[conditionKey(goal[1], goal[2])]
                if condition then
                    reported = true
                    local done = condition.completed and required or math.min(condition.count, required)
                    completed = completed + done
                    if done == required then
                        for _, key in ipairs(goal[4]) do discovered[key] = true end
                    end
                end
            end
            if reported and total > 0 and not deed.discoverPartial then
                counts[id] = completed .. "/" .. total
            end
        end
    end
    return discovered, counts
end


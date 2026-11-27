-- Match visible HUD count rows to the bilingual slayer catalogue.
local TrackerCounts = {}
DeedsNavigator.TrackerCounts = TrackerCounts

function TrackerCounts.Index(deeds, killGoal)
    local index = {}
    for _, deed in ipairs(deeds) do
        local goal = killGoal(deed)
        if goal then
            local names = index[goal] or {}
            index[goal] = names
            for _, title in ipairs({ deed.name, deed.namePt }) do
                local key = DeedsNavigator.Routes.FoldText(title):gsub("[^a-z0-9]", "")
                if #key > 4 then
                    local matches = names[key] or {}
                    matches[deed.id] = deed
                    names[key] = matches
                end
            end
        end
    end
    return index
end

local function resolve(matches, scope, preferred)
    local only, inArea
    for id, deed in pairs(matches) do
        only = only == nil and id or false
        if scope and (deed.zone == scope[2] or deed.area == scope[2]) then
            inArea = inArea == nil and id or false
        end
    end
    return only or inArea or (matches[preferred] and preferred)
end

function TrackerCounts.Read(entries, index, scope, preferred)
    local counts = {}
    for _, entry in pairs(entries) do
        if type(entry) == "table" and type(entry.names) == "string" and #entry.names <= 970 then
            local goal, count = tonumber(entry.goal), tonumber(entry.count)
            local names = goal and index[goal]
            if names and count and count >= 0 and count <= goal and count == math.floor(count) then
                for name in entry.names:gmatch("[a-z0-9]+") do
                    local matches = names[name]
                    if matches then
                        local id = resolve(matches, scope, preferred)
                        if id then
                            local previous = counts[id]
                            local consistent = previous == nil or (previous and previous.count == count)
                            counts[id] = consistent and { count = count, goal = goal } or false
                        end
                        break
                    end
                end
            end
        end
    end
    return counts
end

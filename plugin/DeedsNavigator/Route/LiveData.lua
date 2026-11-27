-- Shared character data written through the LOTRO PluginData format.

local LiveData = { KEY = "DeedsNavigatorLive" }
DeedsNavigator.LiveData = LiveData

local function integer(value, minimum, maximum)
    local number = tonumber(value)
    if number == nil or number < minimum or number > maximum or number ~= math.floor(number) then return nil end
    return number
end

function LiveData.Sequence(frame)
    if type(frame) ~= "table" or frame.version ~= "1" then return nil end
    return integer(frame.sequence, 1, 9007199254740991)
end

function LiveData.Position(frame)
    local raw = frame.position
    if type(raw) ~= "table" then return nil end
    local region = integer(raw.region, 1, 65535)
    local lon, lat = tonumber(raw.lon), tonumber(raw.lat)
    if not region or not lon or not lat or not (math.abs(lon) <= 250 and math.abs(lat) <= 250) then return nil end
    local heading = tonumber(raw.heading)
    if heading and not (heading >= 0 and heading < 360) then heading = nil end
    return { region = region, lon = lon, lat = lat, heading = heading, source = "local" }
end

function LiveData.Deed(entry, killGoal)
    if type(entry) ~= "table" then return nil end
    local status = entry.status
    if status ~= "running" and status ~= "completed" then return nil end
    local count
    if killGoal and tonumber(entry.goal) == killGoal then
        count = integer(entry.count, 0, killGoal)
    end
    return status, count
end

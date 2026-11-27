-- DeedsNavigator.Routes: Verzeichnis aller Routen. Die generierten Dateien in
-- Routes/ melden sich hier mit Register() an.

DeedsNavigator = DeedsNavigator or {}

local Routes = {
    list = {}, byId = {},
    deedRoutes = {}, deedPointKeys = {}, deedLocations = {}, byLocation = {}, byZone = {}, mapLocations = {},
}
DeedsNavigator.Routes = Routes

-- The map images are 1024x768 pixels, factor = pixels per lon/lat unit
Routes.MAP_WIDTH = 1024
Routes.MAP_HEIGHT = 768

local SEARCH_ACCENTS = {
    ["á"] = "a", ["à"] = "a", ["â"] = "a", ["ã"] = "a", ["ä"] = "a",
    ["é"] = "e", ["è"] = "e", ["ê"] = "e", ["ë"] = "e",
    ["í"] = "i", ["ì"] = "i", ["î"] = "i", ["ï"] = "i",
    ["ó"] = "o", ["ò"] = "o", ["ô"] = "o", ["õ"] = "o", ["ö"] = "o",
    ["ú"] = "u", ["ù"] = "u", ["û"] = "u", ["ü"] = "u", ["ç"] = "c", ["ñ"] = "n",
    ["Á"] = "a", ["À"] = "a", ["Â"] = "a", ["Ã"] = "a", ["Ä"] = "a",
    ["É"] = "e", ["È"] = "e", ["Ê"] = "e", ["Ë"] = "e",
    ["Í"] = "i", ["Ì"] = "i", ["Î"] = "i", ["Ï"] = "i",
    ["Ó"] = "o", ["Ò"] = "o", ["Ô"] = "o", ["Õ"] = "o", ["Ö"] = "o",
    ["Ú"] = "u", ["Ù"] = "u", ["Û"] = "u", ["Ü"] = "u", ["Ç"] = "c", ["Ñ"] = "n",
}

function Routes.FoldText(text)
    text = tostring(text or ""):gsub("[\194-\244][\128-\191]*", SEARCH_ACCENTS)
    return string.lower(text)
end

local PT_LOCATIONS = {
    ["Bree-land"] = "Região de Bri",
    ["The Shire"] = "O Condado",
    ["The Vales of Anduin"] = "Vales do Anduin",
    ["The Midgewater Marshes"] = "Pântanos dos Mosquitos",
    ["The Wildwood"] = "Wildwood",
}

function Routes.LocationName(name)
    return DeedsNavigator.Lang == "ptbr" and PT_LOCATIONS[name] or name
end

-- English texts are stored only where they differ (name_en, deed_en).
-- The German ones stay available as name_de/deed_de for chat matching.
local function localize(route)
    local english = DeedsNavigator.Lang == "en" or DeedsNavigator.Lang == "ptbr"
    route.name_de = route.name_de or route.name
    if english then route.name = route.name_en or route.name end
    route.location = route.name:match("^(.*) %- ") or route.name
    local routeType = route.id:match("_(%u+)$")
    if routeType == "EXPLORER" or routeType == "LORE" then
        local typeName = DeedsNavigator.L(routeType == "EXPLORER" and "routeTypeExplore" or "routeTypeLore")
        route.name = Routes.LocationName(route.location) .. " - " .. typeName
        if route.maps ~= nil then route.name = route.name .. " " .. DeedsNavigator.L("routeRegional") end
    end
    local searchNames = {}
    local function addSearchName(value)
        if value ~= nil and value ~= "" then searchNames[#searchNames + 1] = value end
    end
    addSearchName(route.name)
    addSearchName(route.name_en)
    addSearchName(route.name_de)
    for _, point in ipairs(route.points) do
        point.isExploration = routeType == "EXPLORER"
        point.name_de, point.deed_de = point.name, point.deed
        point.name_en = point.name_en or point.name
        if english then point.name = point.name_en end
        if DeedsNavigator.Lang == "ptbr" then
            local localized = DeedsNavigator.Catalog.pointNamesPt
            point.name = point.name_ptbr or (localized and localized[point.key]) or point.name
        end
        point.deed_en = point.deed_en or point.deed
        if english then point.deed = point.deed_en or point.deed end
        local numericId = tonumber((point.key or ""):match("^(%d+)_"))
        if numericId ~= nil then point.deedId = string.format("%08X", numericId) end
        local deed = point.deedId and DeedsNavigator.Catalog.byId[point.deedId]
        if deed ~= nil then
            point.deed_ptbr = deed.namePt
            point.deed_en = deed.name
            point.deed = DeedsNavigator.Lang == "ptbr" and deed.namePt or deed.name
        end
        for _, value in pairs({ point.name, point.name_en, point.name_de, point.deed, point.deed_en, point.deed_de, point.deed_ptbr }) do
            addSearchName(value)
        end
    end
    route.searchText = Routes.FoldText(table.concat(searchNames, " "))
end

local function indexRoute(route)
    local location = route.location
    Routes.byLocation[location] = Routes.byLocation[location] or {}
    table.insert(Routes.byLocation[location], route)
    if route.map then Routes.mapLocations[route.map.id] = location end

    local pointsByDeed = {}
    for _, point in ipairs(route.points) do
        local id = point.deedId
        if id ~= nil then
            pointsByDeed[id] = pointsByDeed[id] or {}
            table.insert(pointsByDeed[id], point)
            Routes.deedPointKeys[id] = Routes.deedPointKeys[id] or {}
            Routes.deedPointKeys[id][point.key] = true
        end
    end
    for id, points in pairs(pointsByDeed) do
        local deed = DeedsNavigator.Catalog.byId[id]
        if deed ~= nil then
            if route.maps == nil and route.map ~= nil and location ~= deed.region then
                Routes.deedLocations[id] = Routes.deedLocations[id] or {}
                Routes.deedLocations[id][location] = true
            end
            local sameMap = route.maps == nil and route.map ~= nil and tostring(route.map.id) == deed.mapId
            if sameMap and deed.region ~= "" and deed.zone ~= "" then
                Routes.byZone[deed.region] = Routes.byZone[deed.region] or {}
                local zones = Routes.byZone[deed.region]
                zones[deed.zone] = zones[deed.zone] or {}
                zones[deed.zone][route] = (zones[deed.zone][route] or 0) + #points
            end
            local score = #points * 4 + (route.maps == nil and 1 or 0) + (sameMap and 2 or 0)
            local previous = Routes.deedRoutes[id]
            if previous == nil or score > previous.score then
                Routes.deedRoutes[id] = { base = route, points = points, score = score }
            end
        end
    end
end

function Routes.Register(route)
    if Routes.byId[route.id] ~= nil then
        return
    end
    localize(route)
    table.insert(Routes.list, route)
    Routes.byId[route.id] = route
    indexRoute(route)
end

function Routes.ChooseAreaRoute(region, area)
    local location = area ~= "*" and area or region
    local best, bestScore = nil, -1
    for _, route in ipairs(Routes.byLocation[location] or {}) do
        local preferredMap = (area == "*") == (route.maps ~= nil)
        local score = (preferredMap and 4 or 0) + (route.id:match("_EXPLORER$") and 2 or 0)
        if score > bestScore then best, bestScore = route, score end
    end
    if best == nil and Routes.byZone[region] ~= nil then
        for route, matches in pairs(Routes.byZone[region][area] or {}) do
            if matches > bestScore or (matches == bestScore and route.id < best.id) then
                best, bestScore = route, matches
            end
        end
    end
    return best
end

local function mapContains(map, lon, lat)
    local x = (lon - map.lon) * map.factor
    local y = (map.lat - lat) * map.factor
    return x >= 0 and y >= 0 and x <= Routes.MAP_WIDTH and y <= Routes.MAP_HEIGHT
end

function Routes.OverviewMap(route, position)
    if route == nil then return nil end
    local maps, best = route.maps, nil
    if maps ~= nil and position ~= nil and route.region == position.region then
        for _, map in pairs(maps) do
            if mapContains(map, position.lon, position.lat) and
                (best == nil or map.factor > best.factor or (map.factor == best.factor and map.id < best.id)) then
                best = map
            end
        end
    end
    local first = route.points[1]
    return best or route.map or (maps and first and maps[first.map])
end

function Routes.SlayerSpotKey(area)
    return table.concat({ tostring(area.mapId), tostring(area.lon), tostring(area.lat) }, ":")
end

local slayerAreasByDeed, stagesByBase

local function indexStages()
    stagesByBase = {}
    for _, deed in ipairs(DeedsNavigator.Catalog.list) do
        if deed.slayerBase then
            local stages = stagesByBase[deed.slayerBase] or {}
            stages[#stages + 1] = deed
            stagesByBase[deed.slayerBase] = stages
        end
    end
end

function Routes.SlayerDeeds(area)
    if area.pinDeeds then return area.pinDeeds end
    if not stagesByBase then indexStages() end
    local Catalog = DeedsNavigator.Catalog
    local deeds, seen = {}, {}
    local function include(deed)
        if not seen[deed.id] then
            seen[deed.id] = true
            deeds[#deeds + 1] = deed
        end
    end
    for _, id in ipairs(area.deedIds) do
        local deed = Catalog.byId[id]
        if deed and deed.type == "SLAYER" then
            local base = Catalog.byId[deed.slayerBase] or deed
            include(base)
            for _, stage in ipairs(stagesByBase[base.id] or {}) do include(stage) end
        end
    end
    area.pinDeeds = deeds
    return deeds
end

function Routes.SlayerAreas(deed)
    if not slayerAreasByDeed then
        slayerAreasByDeed = {}
        for _, area in ipairs(Routes.MapPinData.slayer) do
            for _, candidate in ipairs(Routes.SlayerDeeds(area)) do
                local spots = slayerAreasByDeed[candidate.id] or {}
                spots[#spots + 1] = area
                slayerAreasByDeed[candidate.id] = spots
            end
        end
    end
    return slayerAreasByDeed[deed.id]
end

function Routes.SlayerLocation(area)
    return area.location and Routes.LocationName(area.location)
end

local function findHuntingPin(deed, key)
    for _, area in ipairs(Routes.SlayerAreas(deed) or {}) do
        if Routes.SlayerSpotKey(area) == key then return area, area.region end
    end
end

local function findExplorationPin(deed, goal)
    local function matches(point)
        return point.key == goal.key and point.deedId == deed.id and
            tostring(point.lon) == goal.lon and tostring(point.lat) == goal.lat
    end
    for _, route in ipairs(Routes.list) do
        if route.id:match("_EXPLORER$") then
            for _, point in ipairs(route.points) do
                if matches(point) then return point, route.region end
            end
        end
    end
    for _, point in ipairs((Routes.MapPinData or {}).exploration or {}) do
        if matches(point) then return point, point.region end
    end
end

-- A pin guide has one destination. The journal can still open the full deed
-- route, and the saved pin can be resolved again after logging out.
function Routes.PinnedRoute(deed, goal, maps)
    if type(goal) ~= "table" or type(goal.key) ~= "string" or type(goal.mapId) ~= "string" then return nil end
    local map = maps[goal.mapId]
    if map == nil then return nil end
    local source, region
    if deed.type == "SLAYER" then
        source, region = findHuntingPin(deed, goal.key)
    elseif deed.type == "EXPLORER" then
        source, region = findExplorationPin(deed, goal)
    end
    if source == nil or not mapContains(map, source.lon, source.lat) then return nil end
    local title = DeedsNavigator.Lang == "ptbr" and deed.namePt or deed.name
    local label = DeedsNavigator.Lang == "ptbr" and
        (source.name_ptbr or (DeedsNavigator.Catalog.pointNamesPt or {})[source.key])
    local point = {
        key = source.key or "SLAYER_" .. deed.id .. "_" .. goal.key,
        deedId = deed.id, lon = source.lon, lat = source.lat, deed = title,
        name = label or source.name_en or source.name,
        isExploration = deed.type == "EXPLORER",
    }
    if source.radius then
        point.spotRadius, point.spotCount, point.focusKey = source.radius, source.count, goal.key
        point.name = Routes.SlayerLocation(source) or DeedsNavigator.Loc.Format(source.lon, source.lat)
    end
    return {
        id = "P" .. deed.id, activeDeed = deed.id, name = title,
        region = region ~= 0 and region or nil, map = map, points = { point }, pinGoal = goal,
    }
end

-- A detailed map and its overview can cover the same coordinates. Coordinates
-- from a different world region, or from an unknown region, cannot be reused.
function Routes.MapPins(map, region)
    local exploration, slayer = {}, {}
    local seen = {}
    local source = Routes.MapPinData or {}
    local function onMap(point, mapId, pointRegion)
        local sameRegion = region ~= nil and region > 0 and pointRegion == region
        return (mapId == map.id or sameRegion) and mapContains(map, point.lon, point.lat)
    end
    local function addExplorer(point, mapId, pointRegion)
        if not onMap(point, mapId, pointRegion) then return end
        local previous = seen[point.key]
        if previous == nil then
            seen[point.key] = #exploration + 1
            exploration[#exploration + 1] = { point = point, mapId = mapId }
        elseif mapId == map.id and exploration[previous].mapId ~= map.id then
            exploration[previous] = { point = point, mapId = mapId }
        end
    end
    for _, route in ipairs(Routes.list) do
        if route.id:match("_EXPLORER$") then
            for _, point in ipairs(route.points) do
                local mapId = route.maps and point.map or route.map and route.map.id
                addExplorer(point, mapId, route.region)
            end
        end
    end
    for _, point in ipairs(source.exploration or {}) do
        -- The route's existing coordinate and key remain authoritative when
        -- the same goal is also supplied by the location data.
        if seen[point.key] == nil then addExplorer(point, point.mapId, point.region) end
    end
    for _, area in ipairs(source.slayer or {}) do
        if onMap(area, area.mapId, area.region) then slayer[#slayer + 1] = area end
    end
    return exploration, slayer
end

local namesByScope, clippedNames = nil, {}

local function locationKey(name)
    local folded = Routes.FoldText(name):gsub("^the%s+", ""):gsub("^a[s]?%s+", ""):gsub("^o[s]?%s+", "")
    return (folded:gsub("[^%w]", ""))
end

local function buildScopeNames()
    namesByScope = {}
    for name, scopes in pairs(DeedsNavigator.Catalog.locationAliases or {}) do
        local keys = { locationKey(name) }
        if PT_LOCATIONS[name] then keys[#keys + 1] = locationKey(PT_LOCATIONS[name]) end
        if name == "Bree" then keys[#keys + 1] = "bri" end
        for _, key in ipairs(keys) do
            namesByScope[key] = namesByScope[key] or {}
            for _, scope in ipairs(scopes) do table.insert(namesByScope[key], scope) end
        end
    end
end

local function uniqueScope(scopes, code)
    local first
    for _, candidate in ipairs(scopes) do
        if code == nil or candidate[3] == code then
            if first and (first[1] ~= candidate[1] or first[2] ~= candidate[2]) then return nil end
            first = candidate
        end
    end
    return first
end

-- Use a named town or area from the minimap when possible. Coordinates alone
-- are ambiguous across map regions, which reuse the same coordinate ranges.
function Routes.CatalogScope(pos, name)
    if type(name) == "string" and name ~= "" then
        if namesByScope == nil then buildScopeNames() end
        local key = locationKey(name)
        local candidates = namesByScope[key]
        if candidates == nil and #key >= 8 and (name:match("%.%s*%.%s*%.%s*$") or name:match("…%s*$")) then
            candidates = clippedNames[key]
            if candidates == nil then
                candidates = {}
                for label, scopes in pairs(namesByScope) do
                    if label:sub(1, #key) == key then
                        for _, scope in ipairs(scopes) do table.insert(candidates, scope) end
                    end
                end
                clippedNames[key] = candidates
            end
        end
        candidates = candidates or {}
        local scope = uniqueScope(candidates) or (pos and pos.region and uniqueScope(candidates, pos.region))
        if scope then return scope end
    end
    if not pos then return nil end

    local best, bestFactor, tied, nativeRegion = nil, 0, false, nil
    for region, zones in pairs(Routes.byZone) do
        for zone, routes in pairs(zones) do
            for route in pairs(routes) do
                local map, code = route.map, route.region
                if map and code and (pos.region == nil or code == pos.region) and mapContains(map, pos.lon, pos.lat) then
                    if nativeRegion ~= nil and nativeRegion ~= code then return nil end
                    nativeRegion = code
                    if best == nil or map.factor > bestFactor then
                        best, bestFactor, tied = { region, zone, code }, map.factor, false
                    elseif map.factor == bestFactor and (best[1] ~= region or best[2] ~= zone) then
                        tied = true
                    end
                end
            end
        end
    end
    if not tied then return best end
end

-- Routes over several maps (region routes) check each of them
function Routes.Contains(route, lon, lat)
    if route.maps ~= nil then
        for _, map in pairs(route.maps) do
            if mapContains(map, lon, lat) then
                return true
            end
        end
        return false
    end
    return route.map ~= nil and mapContains(route.map, lon, lat)
end

-- Routes whose map contains the position, most detailed map first, region
-- routes last. Routes without region (instances) count in every region.
function Routes.At(pos)
    local result = {}
    for _, route in ipairs(Routes.list) do
        if (route.region == nil or route.region == pos.region) and Routes.Contains(route, pos.lon, pos.lat) then
            table.insert(result, route)
        end
    end
    table.sort(result, function(a, b)
        if (a.maps == nil) ~= (b.maps == nil) then
            return a.maps == nil
        end
        local aFactor = a.map and a.map.factor or 0
        local bFactor = b.map and b.map.factor or 0
        if aFactor ~= bFactor then
            return aFactor > bFactor
        end
        return a.name < b.name
    end)
    return result
end

-- Search route titles and both language aliases of their points and deeds.
function Routes.Find(text)
    local result = {}
    local needle = Routes.FoldText(text)
    for _, route in ipairs(Routes.list) do
        local matched = needle == "" or string.find(route.searchText or Routes.FoldText(route.name), needle, 1, true) ~= nil
        if matched then
            table.insert(result, route)
        end
    end
    table.sort(result, function(a, b) return a.name < b.name end)
    return result
end

-- Reward entry of the deed a point key belongs to (key = "<deed id>_<n>")
function DeedsNavigator.DeedOf(key)
    if DeedsNavigator.Deeds == nil then
        return nil
    end
    local id = tonumber(key:match("^(%d+)_"))
    return id and DeedsNavigator.Deeds[id] or nil
end

-- "5 LP · 2000 Virtue XP · Faction +500"; nil without an entry
function DeedsNavigator.RewardText(entry)
    if entry == nil then
        return nil
    end
    local parts = {}
    if entry.lp then
        table.insert(parts, DeedsNavigator.L("rewardLP", entry.lp))
    end
    if entry.vxp then
        table.insert(parts, DeedsNavigator.L("rewardVXP", entry.vxp))
    end
    for _, rep in ipairs(entry.rep or {}) do
        table.insert(parts, DeedsNavigator.L("rewardRep", DeedsNavigator.Lang == "en" and rep[2] or rep[1], rep[3]))
    end
    return table.concat(parts, " \194\183 ")
end

-- LOTRO points of the deeds on the route that still have an open target
function Routes.OpenLP(route, isDone)
    local seen, total = {}, 0
    for _, point in ipairs(route.points) do
        if not isDone(point) then
            local id = tonumber(point.key:match("^(%d+)_"))
            if id and not seen[id] then
                seen[id] = true
                local entry = DeedsNavigator.DeedOf(point.key)
                total = total + (entry and entry.lp or 0)
            end
        end
    end
    return total
end

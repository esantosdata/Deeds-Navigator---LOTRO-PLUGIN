-- Pilot corridor traced on the Bree-land map. The approach coordinates are
-- approximate until the route has been walked on the test server.

local BreeGuide = {}
DeedsNavigator.BreeGuide = BreeGuide

local Loc = DeedsNavigator.Loc
local MAP = 268437653
local MAX_CONNECTION = 110
local adso = { lon = -56.7723, lat = -29.0340 }
local barrowTurn = { lon = -54.6088, lat = -29.3862 }
local roads = {
    -- Great East Road, west of the Brandywine Bridge to the Bree-fields.
    {
        { lon = -63.9170, lat = -31.3484 },
        { lon = -63.3635, lat = -31.2855 },
        { lon = -62.5082, lat = -31.2604 },
        { lon = -62.0553, lat = -31.0717 },
        { lon = -61.7535, lat = -30.6943 },
        { lon = -61.3006, lat = -30.3421 },
        { lon = -60.6968, lat = -30.2918 },
        { lon = -60.1434, lat = -30.1157 },
        { lon = -59.5899, lat = -29.7384 },
        { lon = -59.2377, lat = -29.5874 },
        { lon = -58.8352, lat = -29.1849 },
        { lon = -58.4327, lat = -28.9987 },
        { lon = -57.9296, lat = -28.9585 },
        { lon = -57.3258, lat = -28.9836 },
        adso,
        { lon = -56.1182, lat = -28.9082 },
        { lon = -55.6151, lat = -29.0088 },
        { lon = -55.0113, lat = -29.2352 },
        barrowTurn,
        { lon = -53.8038, lat = -29.4868 },
    },
    -- The Old Forest trail south of Adso's Camp.
    { adso, { lon = -56.6717, lat = -29.4365 }, { lon = -56.7, lat = -29.8 } },
    -- Northern Barrows Pass and the Northern Barrows exploration point.
    {
        barrowTurn,
        { lon = -54.7597, lat = -29.7887 },
        { lon = -54.9, lat = -30.1 },
        { lon = -55.18, lat = -30.21 },
        { lon = -55.55, lat = -30.16 },
        { lon = -55.88, lat = -30.25 },
        { lon = -56.07298, lat = -30.31855 },
    },
}

local function distance(a, b)
    return Loc.Distance(a.lon, a.lat, b.lon, b.lat)
end

local segments, neighbors = {}, {}
for _, road in ipairs(roads) do
    for index = 2, #road do
        local a, b = road[index - 1], road[index]
        local length = distance(a, b)
        neighbors[a], neighbors[b] = neighbors[a] or {}, neighbors[b] or {}
        neighbors[a][b], neighbors[b][a] = length, length
        segments[#segments + 1] = { a = a, b = b, length = length }
    end
end

local function nearestSegment(point)
    local best, bestDistance
    for _, segment in ipairs(segments) do
        local a, b = segment.a, segment.b
        local dx, dy = b.lon - a.lon, b.lat - a.lat
        local fraction = ((point.lon - a.lon) * dx + (point.lat - a.lat) * dy) / (dx * dx + dy * dy)
        fraction = math.max(0, math.min(1, fraction))
        local joined = { lon = a.lon + dx * fraction, lat = a.lat + dy * fraction }
        local gap = distance(point, joined)
        if gap <= MAX_CONNECTION and (bestDistance == nil or gap < bestDistance) then
            best, bestDistance = { segment = segment, point = joined, fraction = fraction }, gap
        end
    end
    return best
end

local function roadBetween(start, finish)
    if start.segment == finish.segment then return {} end
    local first, last = start.segment, finish.segment
    local costs = {
        [first.a] = first.length * start.fraction,
        [first.b] = first.length * (1 - start.fraction),
    }
    local visited, previous = {}, {}
    while true do
        local node, shortest
        for candidate, cost in pairs(costs) do
            if not visited[candidate] and (shortest == nil or cost < shortest) then
                node, shortest = candidate, cost
            end
        end
        if node == nil then break end
        visited[node] = true
        for other, length in pairs(neighbors[node]) do
            local cost = shortest + length
            if costs[other] == nil or cost < costs[other] then
                costs[other], previous[other] = cost, node
            end
        end
    end
    local viaA = costs[last.a] + last.length * finish.fraction
    local viaB = costs[last.b] + last.length * (1 - finish.fraction)
    local finishNode = viaA <= viaB and last.a or last.b
    local reversed = {}
    while finishNode do
        reversed[#reversed + 1] = finishNode
        finishNode = previous[finishNode]
    end
    return reversed
end

function BreeGuide.Plan(map, pos, target)
    if map == nil or map.id ~= MAP or pos == nil or pos.region ~= 1 or target == nil then return nil end
    local start, finish = nearestSegment(pos), nearestSegment(target)
    if not start or not finish then return nil end

    local points = { pos }
    local length = 0
    local function append(point)
        local gap = distance(points[#points], point)
        if gap > .1 then
            points[#points + 1] = point
            length = length + gap
        end
    end
    append(start.point)
    local reversed = roadBetween(start, finish)
    for index = #reversed, 1, -1 do append(reversed[index]) end
    append(finish.point)
    append(target)
    local waypoint = target
    local tolerance = pos.approximate and 25 or 12
    for index = 2, #points do
        if distance(pos, points[index]) > tolerance then
            waypoint = points[index]
            break
        end
    end
    return { points = points, distance = length, waypoint = waypoint }
end

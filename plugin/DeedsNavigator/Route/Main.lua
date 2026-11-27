-- Deeds Navigator: searchable deeds, imported progress and route guidance.
-- The Windows helper supplies visible HUD data through Turbine.PluginData.

import "Turbine"
import "Turbine.Gameplay"
import "Turbine.UI"
import "Turbine.UI.Lotro"
import "DeedsNavigator.Route.Loc"
import "DeedsNavigator.Route.LiveData"
import "DeedsNavigator.Route.BreeGuide"
import "DeedsNavigator.Route.RouteState"
import "DeedsNavigator.Route.Registry"
import "DeedsNavigator.Route.Strings"
import "DeedsNavigator.Route.Catalog"
import "DeedsNavigator.Route.TrackerCounts"
import "DeedsNavigator.Route.Discovery"
import "DeedsNavigator.Route.Theme"
import "DeedsNavigator.Route.JournalLayout"
import "DeedsNavigator.Route.JournalSkin"
import "DeedsNavigator.Route.ArrowWindow"
import "DeedsNavigator.Route.SummaryPanel"
import "DeedsNavigator.Route.MapWindow"
import "DeedsNavigator.Route.RouteWindow"
import "DeedsNavigator.Route.SettingsWindow"
import "DeedsNavigator.Route.CatalogWindow"

local Loc = DeedsNavigator.Loc
local LiveData = DeedsNavigator.LiveData
local Routes = DeedsNavigator.Routes
local L = DeedsNavigator.L

local SETTINGS_KEY = "DeedsNavigatorSettings"
local PROGRESS_KEY = "DeedsNavigatorProgress"
local CLIENT_EVENTS_KEY = "DeedsNavigatorClientEvents"
local POSITION_KEY = "DeedsNavigatorPosition"
local TARGET_KEY = "DeedsNavigatorTarget"
local POSITION_POLL_SECONDS = 0.20
local POSITION_MAX_JUMP = 120
local LOG_PREFIX = "DND1"
local LIST_MAX = 25
-- The way between two /pos clicks counts as walked only for short hops,
-- not for travel by horse or teleport
local TRAIL_MAX_SECONDS = 60
local TRAIL_MAX_METERS = 600

-- Chat that may announce a discovered landmark or a finished deed
local MATCH_CHAT = {
    Standard = true, Quest = true, Advancement = true, Narration = true,
    Localized1 = true, Localized2 = true, Unfiltered = true,
}
-- Never logged in debug mode
local SKIP_DEBUG_CHAT = {
    PlayerCombat = true, EnemyCombat = true, SelfLoot = true, FellowLoot = true,
    Death = true, Trade = true, LFF = true, World = true, OOC = true, Regional = true,
}

local function write(text)
    Turbine.Shell.WriteLine("<rgb=#E8C45C>DeedsNavigator:</rgb> " .. text)
end

-- Same idiom as TitanBar: keep handlers of other plugins on shared events
local function AddCallback(object, event, callback)
    if object[event] == nil then
        object[event] = callback
    elseif type(object[event]) == "table" then
        table.insert(object[event], callback)
    else
        object[event] = { object[event], callback }
    end
    return callback
end

local function enumNames(enum)
    local names = {}
    pcall(function()
        for name, value in pairs(enum) do
            if type(value) == "number" then
                names[value] = name
            end
        end
    end)
    return names
end

local chatTypeNames = enumNames(Turbine.ChatType)

local function load(scope, key)
    local ok, data = pcall(Turbine.PluginData.Load, scope, key)
    if ok and type(data) == "table" then
        return data
    end
    return {}
end

-- Plain strings only, also as values: the German client writes numbers as
-- "1,000000" and then can't read its own file back
local function save(scope, key, data)
    pcall(Turbine.PluginData.Save, scope, key, data)
end

-- Settings (account wide) ------------------------------------------------

local settings = load(Turbine.DataScope.Account, SETTINGS_KEY)

local function setting(name, default)
    return Loc.ToNumber(settings[name]) or default
end

local function setSetting(name, value)
    if type(value) == "boolean" then
        settings[name] = value and "1" or "0"
    else
        settings[name] = tostring(value)
    end
end

local function saveSettings()
    save(Turbine.DataScope.Account, SETTINGS_KEY, settings)
end

local function newClientEvents(enabled)
    return { version = "1", enabled = enabled and "1" or "0", deeds = {} }
end

local clientEvents = setting("shareClientEvents", 0) == 1 and newClientEvents(true) or nil
local clientEventsDirty = clientEvents ~= nil
local nextClientEventWrite = 0

local function setClientEventSharing(enabled)
    setSetting("shareClientEvents", enabled)
    clientEvents = newClientEvents(enabled)
    clientEventsDirty = true
    nextClientEventWrite = 0
    saveSettings()
end

local function pushClientEventDeed(id, status)
    if not clientEvents or clientEvents.enabled ~= "1" then return end
    local previous = clientEvents.deeds[id]
    if previous and (previous.status == status or previous.status == "completed") then return end
    clientEvents.deeds[id] = { status = status, observedAt = tostring(Turbine.Engine.GetLocalTime()) }
    clientEventsDirty = true
end

local function pushClientEventPosition(pos)
    if not clientEvents or clientEvents.enabled ~= "1" then return end
    clientEvents.position = {
        region = tostring(pos.region),
        lon = tostring(pos.lon),
        lat = tostring(pos.lat),
        heading = pos.heading and tostring(pos.heading),
        observedAt = tostring(Turbine.Engine.GetLocalTime()),
    }
    clientEventsDirty = true
end

local function flushClientEvents(now)
    if not clientEventsDirty or now < nextClientEventWrite then return end
    nextClientEventWrite = now + 0.5
    clientEventsDirty = false
    local deeds = {}
    for id, record in pairs(clientEvents.deeds) do deeds[id] = record end
    local snapshot = {
        version = clientEvents.version, enabled = clientEvents.enabled, deeds = deeds,
        position = clientEvents.position,
    }
    local ok, result = pcall(Turbine.PluginData.Save, Turbine.DataScope.Character, CLIENT_EVENTS_KEY, snapshot, function(success)
        if success == false then clientEventsDirty = true end
    end)
    if not ok or result == false then clientEventsDirty = true end
end

-- The PT-BR patch leaves the engine locale as English, so the catalogue has an
-- explicit language choice. PT-BR is the first-run default for this install.
local germanClient = false
pcall(function()
    germanClient = Turbine.Engine.GetLanguage() == Turbine.Language.German
end)
if settings.lang == "ptbr" or settings.lang == "en" then
    DeedsNavigator.Lang = settings.lang
else
    DeedsNavigator.Lang = "ptbr"
end

-- Routes register themselves in the chosen language
import "DeedsNavigator.Route.Routes"
import "DeedsNavigator.Route.MapPinData"

local mapById = {}
local function registerMap(map)
    if map ~= nil and map.id ~= nil then mapById[tostring(map.id)] = map end
end
for _, route in ipairs(Routes.list) do
    registerMap(route.map)
    for _, map in pairs(route.maps or {}) do registerMap(map) end
end

local catalog = DeedsNavigator.Catalog
local advancedByBase = {}
for _, deed in ipairs(catalog.list) do
    if deed.slayerBase ~= nil then
        if advancedByBase[deed.slayerBase] == nil then
            advancedByBase[deed.slayerBase] = deed
        else
            advancedByBase[deed.slayerBase] = false
        end
    end
end

-- Progress (per character) -------------------------------------------------

local progress = load(Turbine.DataScope.Character, PROGRESS_KEY)
-- Done point keys of all routes in one set: map and region routes share them
progress.done = DeedsNavigator.RouteState.FlattenDone(progress.done)
-- Walking order from /pf neu per route, keys joined with ","
progress.order = progress.order or {}
progress.manualStatus = progress.manualStatus or {}
progress.manualKills = progress.manualKills or {}
progress.liveDeeds = progress.liveDeeds or {}
progress.liveDeedSources = progress.liveDeedSources or {}
progress.liveStartedDeeds = progress.liveStartedDeeds or {}
progress.visibleKills = progress.visibleKills or {}
progress.killSources = progress.killSources or {}
progress.liveQuests = progress.liveQuests or {}
local arrowWindow, mapWindow, routeWindow, settingsWindow, catalogWindow

local imported, refresh, refreshAfterImport
local importedPoints, importedExploration = {}, {}
local importGeneration = 0
local nextImportCheck = 0

local function hasCompletion(value)
    return value == true or value == "1" or value == "true"
end

local function savedDeedSource(id)
    if id == nil then return nil end
    if imported ~= nil and hasCompletion(imported.completed[id]) then return "catalogStateImported" end
    if hasCompletion(progress.liveDeeds[id]) then
        return progress.liveDeedSources[id] == "local" and "catalogStateLocal" or "catalogStateSession"
    end
end

local function confirmedDeedSource(id)
    local advanced = id and advancedByBase[id]
    -- History can start in round two. A confirmed advanced completion also
    -- confirms the prerequisite that unlocked it.
    return savedDeedSource(id) or (advanced and savedDeedSource(advanced.id) or nil)
end

local function deedCompleted(id)
    return id ~= nil and (confirmedDeedSource(id) ~= nil or progress.manualStatus[id] == "done")
end

local function pointConfirmed(point)
    return deedCompleted(point.deedId) or (point.spotRadius == nil and importedPoints[point.key])
end

local function historyText()
    local known, count = {}, 0
    for _, records in ipairs({ imported and imported.completed or {}, progress.liveDeeds, progress.manualStatus }) do
        for id, complete in pairs(records) do
            if (hasCompletion(complete) or complete == "done") and catalog.byId[id] and not known[id] then
                known[id], count = true, count + 1
            end
        end
    end
    return L("historyRecorded", count)
end

local function importedProgressText(deed)
    if deed.type == "EXPLORER" then return importedExploration[deed.id], "discovery" end
    local raw = imported and imported.running and imported.running[deed.id]
    if type(raw) ~= "string" then return nil end

    local fallback
    for objective, condition, count in string.gmatch(raw, "(%d+):(%d+):[01]:(%d+)") do
        local objectiveIndex = tonumber(objective)
        -- Companion numbers conditions from zero. Catalog goals use one-based indexes.
        local goalIndex = tonumber(condition) + 1
        for _, goal in ipairs(deed.goals or {}) do
            if goal[1] == objectiveIndex and goal[2] == goalIndex then
                return count .. "/" .. tostring(goal[3]), goal[4]
            end
        end
        fallback = fallback or count
    end
    return fallback
end

local function slayerGoal(deed)
    if deed.type ~= "SLAYER" then return nil end
    local target
    for _, goal in ipairs(deed.goals or {}) do
        if goal[4] == "monsterDied" then
            if target ~= nil then return nil end
            target = goal[3]
        end
    end
    return target
end

local function slayerGoalLabel(deed)
    local target = slayerGoal(deed)
    return target and L("trackedGoal", target)
end

local function observedCounter(deed)
    local importedCount, kind = importedProgressText(deed)
    local saved = progress.visibleKills[deed.id]
    if type(saved) == "string" then
        local count, goal = saved:match("^(%d+)/(%d+)$")
        if count and tonumber(goal) == slayerGoal(deed) then
            local previous = importedCount and tonumber(importedCount:match("^%d+"))
            if previous == nil or tonumber(count) >= previous then
                return saved, "monsterDied", progress.killSources[deed.id] or "visible"
            end
        end
    end
    if importedCount ~= nil then return importedCount, kind, "imported" end
end

local function deedCounter(deed)
    local manual = progress.manualKills[deed.id]
    local goal = slayerGoal(deed)
    local count = type(manual) == "string" and manual:match("^%d+$") and tonumber(manual)
    if count and goal and count <= goal then return count .. "/" .. goal, "monsterDied", "manual" end
    return observedCounter(deed)
end

local function completedDeedLabel(deed)
    local goal = slayerGoal(deed)
    return goal and L("trackedCompletedKills", goal, goal) or L("catalogStateDone")
end

local function deedStarted(deed)
    return hasCompletion(progress.liveStartedDeeds[deed.id]) or
        confirmedDeedSource(deed.slayerBase) ~= nil or
        (imported ~= nil and imported.running ~= nil and imported.running[deed.id] ~= nil)
end

local function slayerProgress(deed)
    if deed == nil or deed.type ~= "SLAYER" then return nil end
    if confirmedDeedSource(deed.id) ~= nil then return completedDeedLabel(deed) end
    local count, kind, source = deedCounter(deed)
    if count == nil then
        if slayerGoal(deed) and deedStarted(deed) then return L("killWaiting") end
        return slayerGoalLabel(deed) or L("trackedProgressMissing")
    end
    if source == "tracker" then return L("trackedTrackerKills", count) end
    if source == "visible" then return L("trackedVisibleKills", count) end
    if source == "local" then return L("trackedLocalKills", count) end
    if source == "manual" then return L("trackedManualKills", count) end
    return L(kind == "monsterDied" and "trackedKills" or "trackedProgress", count)
end

local function loadCharacterImport()
    nextImportCheck = Turbine.Engine.GetGameTime() + 60
    local ok, characterName = pcall(function()
        local player = Turbine.Gameplay.LocalPlayer.GetInstance()
        if player ~= nil then return player:GetName() end
    end)
    if not ok or type(characterName) ~= "string" or characterName == "" then return end

    -- A player can reopen the catalog while a previous read is still pending.
    importGeneration = importGeneration + 1
    local generation = importGeneration
    local function received(value, _, payload)
        local data = type(value) == "table" and value or payload
        if generation ~= importGeneration or data == imported then return end
        if type(data) ~= "table" or type(data.completed) ~= "table" then return end
        if data.character ~= nil and data.character ~= characterName then return end
        if imported and data.revision and data.revision == imported.revision then return end

        imported = data
        importedPoints, importedExploration = DeedsNavigator.Discovery.FromImport(catalog, data.running)
        if refreshAfterImport ~= nil and catalogWindow ~= nil then refreshAfterImport(data.completed) end
    end

    local key = "DeedsNavigator_Import_" .. characterName
    local loaded, data = pcall(Turbine.PluginData.Load, Turbine.DataScope.Server, key, received)
    if loaded and data ~= nil then received(data) end
end
loadCharacterImport()

local function splitKeys(text)
    local keys = {}
    for key in string.gmatch(text or "", "[^,]+") do
        table.insert(keys, key)
    end
    return keys
end

local function saveProgress()
    local done = {}
    for key, value in pairs(progress.done) do
        if value then
            done[key] = "1"
        end
    end
    local liveDeeds, liveQuests = {}, {}
    for key, value in pairs(progress.liveDeeds) do if value then liveDeeds[key] = "1" end end
    for key, value in pairs(progress.liveQuests) do if value then liveQuests[key] = "1" end end
    save(Turbine.DataScope.Character, PROGRESS_KEY, {
        route = progress.route,
        activeDeed = progress.activeDeed,
        targetPoint = progress.targetPoint,
        pinGoal = progress.pinGoal,
        done = done,
        order = progress.order,
        manualStatus = progress.manualStatus,
        manualKills = progress.manualKills,
        liveDeeds = liveDeeds,
        liveDeedSources = progress.liveDeedSources,
        liveStartedDeeds = progress.liveStartedDeeds,
        visibleKills = progress.visibleKills,
        killSources = progress.killSources,
        trackedDeed = progress.trackedDeed,
        liveQuests = liveQuests,
    })
end

-- State --------------------------------------------------------------------

local state = nil
-- True until the first position after loading a route picks the start
local needsStart = false
local lastPos = nil
local posTime = nil
local lastList = {}
local debugEnabled = false
local positionFeed = {
    enabled = setting("autoPosition", 1) == 1, localSource = setting("localFeed", 0) == 1,
    generation = 0, nextPoll = 0,
}
local deedReadings = {}
local recordLocalDeeds
-- The command follows the client, not the plugin language
local posCommand = germanClient and "/pos" or "/loc"

local function positionStatus()
    if not positionFeed.enabled then return L("positionDisabled") end
    if positionFeed.localSource then return L("positionLocalWaiting") end
    local sample = positionFeed.lastSample
    if not sample or Turbine.Engine.GetGameTime() - sample >= 6 then
        return L("positionHelperMissing")
    end
    return L("positionWaiting")
end

local function freshGuidePosition()
    local position = positionFeed.pos or lastPos
    local time = positionFeed.time or posTime
    if time == nil then return nil end
    local limit = Loc.PositionMaxAge(position, setting("stale", DeedsNavigator.ArrowWindow.DEFAULT_STALE_SECONDS))
    if Turbine.Engine.GetGameTime() - time < limit then return position end
end

local function areaOverview(route, region, area)
    local position = freshGuidePosition()
    if route == nil and position then
        local scope = positionFeed.scope
        if not scope or scope[3] ~= position.region or not positionFeed.scopeTime or
            Turbine.Engine.GetGameTime() - positionFeed.scopeTime > 6 then
            scope = Routes.CatalogScope(position)
        end
        if scope then
            region, area = scope[1], scope[2]
            route = Routes.ChooseAreaRoute(region, area)
        end
        if route == nil then
            for _, candidate in ipairs(Routes.At(position)) do
                if candidate.region == position.region then
                    route, region, area = candidate, "*", candidate.location
                    break
                end
            end
        end
    end
    if route == nil and catalogWindow ~= nil then
        region, area = catalogWindow.region, catalogWindow.area
        route = Routes.ChooseAreaRoute(region, area)
    end
    if route == nil and state ~= nil then
        local deed = catalog.byId[state.route.activeDeed]
        return {
            route = state.route,
            map = state:MapOf(state:Current() or state.points[1]),
            region = deed and deed.region ~= "" and deed.region or "*",
            area = deed and deed.zone ~= "" and deed.zone or state.route.location or "*",
        }
    end
    local map = Routes.OverviewMap(route, position)
    if map and (area == nil or area == "*") then area = Routes.mapLocations[map.id] end
    return {
        route = route, map = map,
        region = region or "*", area = area or "*",
    }
end

local function flip()
    return setting("flip", 0) == 1
end

local function areasVisible()
    return setting("areas", 1) == 1
end

local targetRequest = { deed = false }
local targetRevision = 0
local trackerSession = string.format("tracker:%.0f", Turbine.Engine.GetGameTime() * 1000)
local trackerIndex
local pendingCatalogLocation = false

local function routeDeedId()
    return state and state.route.activeDeed
end

local function trackedDeedId()
    return progress.trackedDeed or routeDeedId()
end

local function applyCatalogLocation(scope)
    if scope and pendingCatalogLocation and catalogWindow and catalogWindow:IsVisible() then
        pendingCatalogLocation = false
        catalogWindow:ApplyLocation(scope[1], scope[2])
    end
end

local function publishTarget()
    local useScreen = positionFeed.enabled and not positionFeed.localSource
    local session = useScreen and trackerSession or ""
    local id = useScreen and trackedDeedId()
    local deed = id and catalog.byId[id]
    local goal = deed and slayerGoal(deed)
    if not goal or confirmedDeedSource(id) ~= nil then id = "" end
    if targetRequest.deed == id and targetRequest.trackerSession == session then return end

    targetRevision = targetRevision + 1
    targetRequest = { deed = id, trackerSession = session, trackerFrames = useScreen and "1" or "" }
    if id ~= "" then
        targetRequest.token = string.format("%s:%.0f:%d", id, Turbine.Engine.GetGameTime() * 1000, targetRevision)
        targetRequest.goal = tostring(goal)
        targetRequest.nameEn = deed.name
        targetRequest.namePt = deed.namePt
    end
    save(Turbine.DataScope.Account, TARGET_KEY, targetRequest)
end

local function refreshNavigation(positionOnly)
    if not positionOnly then publishTarget() end
    local routeDeed = routeDeedId()
    local counter = slayerProgress(catalog.byId[routeDeed])
    local trackingHeader
    local tracked = catalog.byId[progress.trackedDeed]
    if tracked and tracked.id ~= routeDeed then
        local name = DeedsNavigator.Lang == "ptbr" and tracked.namePt or tracked.name
        local trackedCounter = slayerProgress(tracked)
        if trackedCounter then trackingHeader = trackedCounter .. "  ·  " .. name end
    end
    local flipped = flip()
    local pos = positionFeed.pos or lastPos
    local time = positionFeed.time or posTime
    local target = state and state:Current()
    local path = target and DeedsNavigator.BreeGuide.Plan(state:MapOf(target), freshGuidePosition(), target)
    arrowWindow:Refresh(state, pos, time, flipped, counter, trackingHeader, path)
    if mapWindow:IsVisible() then
        local overview = mapWindow.overview
        if overview and overview.route == nil and overview.map == nil and freshGuidePosition() then
            overview = areaOverview()
            mapWindow.overview = overview
            positionOnly = false
        end
        if positionOnly then
            mapWindow:UpdatePlayerPosition(pos, time, not overview and path or nil)
        else
            mapWindow:Refresh(state, pos, time, counter, path, overview)
        end
    end
end

local function acceptPosition(pos, now, scope)
    positionFeed.interval = positionFeed.time and math.max(0, now - positionFeed.time) or nil
    positionFeed.pos, positionFeed.time = pos, now
    if scope then
        positionFeed.scope, positionFeed.scopeTime = scope, now
        applyCatalogLocation(scope)
    end
    local started = needsStart and state ~= nil and state:StartNear(pos)
    if started then needsStart = false end
    return true, started
end

local function updateLocalPosition(frame, now)
    local pos = LiveData.Position(frame)
    if not pos then return false end
    if pos.heading then pos.headingTime = now end
    return acceptPosition(pos, now, Routes.CatalogScope(pos))
end

local function updateScreenPosition(data, now)
    local heading = type(data.heading) == "string" and Loc.ToNumber(data.heading) or nil
    if heading and not (heading >= 0 and heading < 360) then heading = nil end
    local lon = type(data.lon) == "string" and Loc.ToNumber(data.lon)
    local lat = type(data.lat) == "string" and Loc.ToNumber(data.lat)
    if not lon or not lat or math.abs(lon) > 250 or math.abs(lat) > 250 then
        local last = positionFeed.pos
        if heading and last and last.approximate then
            last.heading, last.headingTime = heading, now
            return true, false
        end
        return false
    end

    local previous = positionFeed.pos or lastPos
    local distance = previous and Loc.Distance(previous.lon, previous.lat, lon, lat)
    local nearby = distance ~= nil and distance <= POSITION_MAX_JUMP
    local scope = Routes.CatalogScope({ lon = lon, lat = lat, region = nearby and previous.region or nil }, data.place)
    local region = scope and scope[3] or (previous and previous.region)
    if region == nil then return false end

    local relocating = previous ~= nil and (not nearby or previous.region ~= region)
    if relocating then
        local jump = positionFeed.jump
        positionFeed.jump = { lon = lon, lat = lat, region = region, time = now }
        local confirmed = jump and jump.region == region and now - jump.time <= 6 and
            Loc.Distance(jump.lon, jump.lat, lon, lat) <= 40
        if not confirmed then return false end
        if scope == nil then return false end
    end
    positionFeed.jump = nil

    local headingTime
    if heading ~= nil then
        headingTime = now
    else
        heading = nearby and previous.region == region and Loc.HeadingAt(previous, now) or nil
        if heading ~= nil then headingTime = previous.headingTime end
    end
    -- Rounded coordinates guide the arrow and map without marking points visited.
    local pos = {
        region = region, lon = lon, lat = lat, approximate = true,
        heading = heading, headingTime = headingTime,
    }
    return acceptPosition(pos, now, scope)
end

local killSourcePriority = { visible = 1, tracker = 2, ["local"] = 3 }

local function recordKillCount(id, count, goal, source)
    if confirmedDeedSource(id) ~= nil then return false end
    local previous = observedCounter(catalog.byId[id])
    local previousCount = previous and tonumber(previous:match("^%d+"))
    if previousCount and count < previousCount then return false end
    local shown = count .. "/" .. goal
    local previousSource = progress.killSources[id]
    deedReadings[id] = { source = source, count = shown, time = Turbine.Engine.GetGameTime() }
    local replacedManual = progress.manualKills[id] ~= nil
    progress.manualKills[id] = nil
    if shown == progress.visibleKills[id] and
        killSourcePriority[source] <= (killSourcePriority[previousSource] or 0) then return replacedManual end
    progress.visibleKills[id], progress.killSources[id] = shown, source
    return true
end

local function recordVisibleKills(data)
    local id = targetRequest.deed
    if not targetRequest.token or data.token ~= targetRequest.token or data.deed ~= id or data.goal ~= targetRequest.goal then
        positionFeed.pendingKills = nil
        return false
    end
    local count = tonumber(data.kills)
    if count == nil or count < 0 or count > tonumber(targetRequest.goal) or count ~= math.floor(count) then
        return false
    end

    local previous = observedCounter(catalog.byId[id])
    local previousCount = previous and tonumber(previous:match("^%d+"))
    local source = data.source == "tracker" and "tracker" or "visible"
    if previousCount and count < previousCount then return false end

    -- Confirm a first or unexpectedly large reading with another frame.
    if previousCount == nil or count - previousCount > 5 then
        local pending = positionFeed.pendingKills
        positionFeed.pendingKills = { token = targetRequest.token, count = count }
        if pending == nil or pending.token ~= targetRequest.token or pending.count ~= count then
            return false
        end
    end
    positionFeed.pendingKills = nil
    return recordKillCount(id, count, targetRequest.goal, source)
end

local function recordTrackerCounts(data)
    if data.trackerSession ~= trackerSession or type(data.tracker) ~= "table" then return false end
    local TrackerCounts = DeedsNavigator.TrackerCounts
    trackerIndex = trackerIndex or TrackerCounts.Index(catalog.list, slayerGoal)
    local counts = TrackerCounts.Read(data.tracker, trackerIndex, positionFeed.scope, targetRequest.deed)
    local previous = positionFeed.trackerCounts or {}
    positionFeed.trackerCounts = counts
    local changed = false
    for id, reading in pairs(counts) do
        local last = previous[id]
        if reading and last and last.count == reading.count then
            changed = recordKillCount(id, reading.count, reading.goal, "tracker") or changed
        end
    end
    return changed
end

local function pollPosition(force)
    if not positionFeed.enabled then return end
    local now = Turbine.Engine.GetGameTime()
    if not force and now < positionFeed.nextPoll then return end
    positionFeed.nextPoll = now + POSITION_POLL_SECONDS
    local generation = positionFeed.generation
    local localSource = positionFeed.localSource

    local function received(value, _, payload)
        if generation ~= positionFeed.generation then return end
        local data = type(value) == "table" and value or payload
        local sequence = LiveData.Sequence(data)
        if not sequence then return end

        -- A second sample proves that the helper is running in this session.
        local previousSequence = positionFeed.sequence
        positionFeed.sequence = math.max(sequence, previousSequence or sequence)
        if previousSequence == nil or sequence <= previousSequence then return end

        local receivedAt = Turbine.Engine.GetGameTime()
        local wasConnected = positionFeed.lastSample and receivedAt - positionFeed.lastSample < 6
        positionFeed.lastSample = receivedAt
        local positionChanged, started, progressChanged
        if localSource then
            positionChanged, started = updateLocalPosition(data, receivedAt)
            progressChanged = recordLocalDeeds(data.deeds)
        else
            positionFeed.echoToken = data.token
            positionChanged, started = updateScreenPosition(data, receivedAt)
            local frame = Loc.ToNumber(data.trackerFrame)
            if data.trackerFrame == nil or (frame and frame > (positionFeed.trackerFrame or 0)) then
                positionFeed.trackerFrame = frame or positionFeed.trackerFrame
                progressChanged = recordVisibleKills(data)
                progressChanged = recordTrackerCounts(data) or progressChanged
            end
        end
        if progressChanged then
            saveProgress()
            refresh()
        elseif not wasConnected and not localSource then
            refresh()
        elseif positionChanged then
            refreshNavigation(not started)
        end
    end

    local scope = localSource and Turbine.DataScope.Character or Turbine.DataScope.Account
    local key = localSource and LiveData.KEY or POSITION_KEY
    local ok, data = pcall(Turbine.PluginData.Load, scope, key, received)
    if ok and data ~= nil then received(data) end
end

local function refreshPosition()
    pollPosition(true)
end

-- Settings, shared by the /pf commands and the settings window -------------

local function onCatalogOpened(keepScope)
    pendingCatalogLocation = not keepScope
    loadCharacterImport()
    local now = Turbine.Engine.GetGameTime()
    if positionFeed.scopeTime and now - positionFeed.scopeTime <= 6 then
        applyCatalogLocation(positionFeed.scope)
    elseif posTime and now - posTime <= TRAIL_MAX_SECONDS then
        applyCatalogLocation(Routes.CatalogScope(lastPos))
    end
    pollPosition()
end

local function setWindow(window, name, visible)
    window:SetVisible(visible)
    setSetting(name, visible)
    saveSettings()
    refresh()
end

local function toggleWindow(window, name)
    setWindow(window, name, not window:IsVisible())
end

local function setRadius(meters)
    setSetting("radius", math.max(1, math.floor(meters)))
    saveSettings()
    settingsWindow:Refresh()
end

local function setFeed(enabled, localSource)
    if positionFeed.enabled == enabled and positionFeed.localSource == localSource then return end
    positionFeed = {
        enabled = enabled, localSource = localSource, generation = positionFeed.generation + 1, nextPoll = 0,
    }
    setSetting("autoPosition", enabled)
    setSetting("localFeed", localSource)
    saveSettings()
    refresh()
end

local function setAutoPosition(enabled)
    setFeed(enabled, positionFeed.localSource)
end

local function setAge(seconds)
    setSetting("stale", math.max(1, math.floor(seconds)))
    saveSettings()
    arrowWindow.staleSeconds = setting("stale", DeedsNavigator.ArrowWindow.DEFAULT_STALE_SECONDS)
    arrowWindow:UpdateAge()
    if mapWindow:IsVisible() then mapWindow:UpdatePositionAge() end
    settingsWindow:Refresh()
end

local function setFlip(on)
    setSetting("flip", on)
    saveSettings()
    refresh()
end

local function setAreas(on)
    setSetting("areas", on)
    saveSettings()
    mapWindow:SetAreasVisible(on)
    settingsWindow:Refresh()
end

-- Takes effect after reloading the plugin: routes are localized on loading
local function setVisited(visible)
    setSetting("showVisited", visible)
    mapWindow:SetVisitedVisible(visible)
    saveSettings()
    refresh()
end

local function setLang(lang)
    settings.lang = lang
    saveSettings()
    settingsWindow:Refresh()
end

local function newState(route)
    local order = progress.order[route.id]
    local nextState = DeedsNavigator.RouteState.New(route, progress.done, order and splitKeys(order) or nil, pointConfirmed)
    if progress.route == route.id and progress.targetPoint ~= nil then
        for _, point in ipairs(nextState.points) do
            if (point.focusKey or point.key) == progress.targetPoint and not nextState:IsConfirmed(point) and
                (point.spotRadius ~= nil or not nextState:IsDone(point)) then
                nextState:Focus(point)
                break
            end
        end
    end
    return nextState
end

local function routePointDone(point)
    return progress.done[point.key] == true or pointConfirmed(point)
end

-- Done and total points of a route
local function routeProgress(route)
    local done = 0
    for _, point in ipairs(route.points) do
        if routePointDone(point) then
            done = done + 1
        end
    end
    return done, #route.points
end

local function routeForDeed(deed)
    local indexed = Routes.deedRoutes[deed.id]
    if indexed == nil then return nil end
    return {
        id = "D" .. deed.id,
        name = DeedsNavigator.Lang == "ptbr" and deed.namePt or deed.name,
        activeDeed = deed.id,
        region = indexed.base.region,
        map = indexed.base.map,
        maps = indexed.base.maps,
        points = indexed.points,
    }
end

local function routePointProgress(deed)
    local done, total = 0, 0
    if deed.type == "SLAYER" then return 0, 0 end
    for key in pairs(Routes.deedPointKeys[deed.id] or {}) do
        total = total + 1
        if progress.done[key] or importedPoints[key] then done = done + 1 end
    end
    return done, total
end

local function deedStatus(deed)
    local confirmed = confirmedDeedSource(deed.id)
    if confirmed ~= nil then return "done", L(confirmed) end
    local manual = progress.manualStatus[deed.id]
    if manual == "done" then return "done", L("catalogStateManual") end
    if manual == "open" then return "open", L("catalogStateManual") end
    local progressText, _, source = deedCounter(deed)
    if progressText ~= nil then return "running", progressText, source end
    if deedStarted(deed) then
        return "running", slayerGoal(deed) and L("killWaiting") or L("catalogStateRunning")
    end
    local routeDone, routeTotal = routePointProgress(deed)
    if routeTotal > 0 then
        if routeDone > 0 then return "running", tostring(routeDone) .. "/" .. tostring(routeTotal) end
    end
    if imported ~= nil then return "open", nil end
    return "unknown", nil
end

local typeNames = {
    ALL = { en = "All types", ptbr = "Todos os tipos" },
    EXPLORER = { en = "Exploration", ptbr = "Exploração" },
    LORE = { en = "Lore", ptbr = "Conhecimento" },
    SLAYER = { en = "Slayer", ptbr = "Extermínio" },
    REPUTATION = { en = "Reputation", ptbr = "Reputação" },
    CLASS = { en = "Class", ptbr = "Classe" },
    RACE = { en = "Race", ptbr = "Raça" },
    EVENT = { en = "Event", ptbr = "Evento" },
}

local statusKeys = {
    unknown = "catalogStateUnknown", open = "catalogStateOpen",
    running = "catalogStateRunning", done = "catalogStateDone",
}

local function typeLabel(kind)
    local names = typeNames[kind]
    return names and names[DeedsNavigator.Lang] or kind
end

local function statusLabel(status)
    return L(statusKeys[status] or "catalogStateUnknown")
end

local statusFilterKeys = {
    all = "catalogStatusAll", open = "catalogStatusOpen", running = "catalogStatusRunning",
    done = "catalogStatusDone", unknown = "catalogStatusUnknown",
}

local function statusFilterLabel(status)
    return L(statusFilterKeys[status] or statusFilterKeys.all)
end

local function activeDeed()
    local id = state and state.route.activeDeed
    return id and catalog.byId[id]
end

local function summaryProgress(deed)
    local status, detail = deedStatus(deed)
    if confirmedDeedSource(deed.id) ~= nil then return completedDeedLabel(deed), status, true end
    if status == "done" then return statusLabel(status), status end
    if type(detail) == "string" and detail:match("^%d+/%d+$") then
        return L(slayerGoal(deed) and "summaryKills" or "summaryProgress", detail), status
    end
    if status == "running" and detail == L("killWaiting") then return detail, status end
    return slayerGoalLabel(deed) or statusLabel(status), status
end

local function trackerHint(source)
    if source == "manual" then return L("summarySourceManual") end

    local hint
    if not positionFeed.enabled then
        hint = L("summaryHelperDisabled")
    elseif positionFeed.localSource then
        hint = source == "local" and L("summarySourceLocal") or L("summaryLocalWaiting")
    elseif positionFeed.lastSample == nil or Turbine.Engine.GetGameTime() - positionFeed.lastSample >= 6 then
        hint = L("summaryHelperMissing")
    elseif not targetRequest.token or positionFeed.echoToken ~= targetRequest.token then
        hint = L("summaryTrackerWaiting")
    elseif source == "tracker" then
        return L("summarySourceTracker")
    else
        hint = L("summaryTrackVisible")
    end

    if source == "visible" then return L("summarySourceVisible") .. "\n" .. hint end
    if source == "imported" then return L("summarySourceImported") .. "\n" .. hint end
    return hint
end

local function summaryHint()
    local deed = activeDeed()
    if deed == nil or slayerGoal(deed) == nil or trackedDeedId() ~= deed.id then return "" end
    local status, _, source = deedStatus(deed)
    return status == "done" and "" or trackerHint(source)
end

local function refreshSummary()
    if catalogWindow == nil or not mapWindow:IsVisible() or not mapWindow:IsSummaryVisible() then return end
    local overview = mapWindow.overview
    local active = not overview and activeDeed() or nil
    local location, items = catalogWindow:BrowseScope(active, overview and overview.region, overview and overview.area)
    mapWindow.summary:Refresh(active, location, items)
    mapWindow.summary:SetHint(overview and "" or summaryHint())
end

refresh = function()
    refreshNavigation()
    refreshSummary()
    if routeWindow:IsVisible() then
        routeWindow:Refresh(state and state.route, state and state:DoneCount())
    end
    if catalogWindow ~= nil and catalogWindow:IsVisible() then
        catalogWindow:Refresh()
    end
    settingsWindow:Refresh()
end

local function pendingLocations(deed)
    local route = Routes.deedRoutes[deed.id]
    local pending = {}
    if deed.type == "EXPLORER" and route then
        for _, point in ipairs(route.points) do
            if not routePointDone(point) then pending[#pending + 1] = point.name end
        end
    end
    return pending
end

local function isDeedDone(deed)
    return deedCompleted(deed.id)
end

local function questDone(quest)
    return (imported ~= nil and imported.completedQuests ~= nil and imported.completedQuests[quest.id] == true)
        or progress.liveQuests[quest.id] == true or progress.liveQuests[quest.id] == "1"
end

local function questStatus(quest)
    if questDone(quest) then return "done", nil end
    if imported ~= nil and imported.runningQuests ~= nil and imported.runningQuests[quest.id] ~= nil then
        return "running", L("catalogStateRunning")
    end
    if imported ~= nil then return "open", nil end
    return "unknown", nil
end

local function buildSlayerRoute(deed)
    local candidates = {}
    for _, area in ipairs(Routes.SlayerAreas(deed) or {}) do
        local map = mapById[tostring(area.mapId)]
        if map ~= nil then table.insert(candidates, { area = area, map = map }) end
    end
    if #candidates == 0 then return nil end

    local ordered = {}
    local position = freshGuidePosition()
    local region = candidates[1].area.region
    local last = nil
    while #candidates > 0 do
        local bestIndex, bestScore = 1, nil
        for index, entry in ipairs(candidates) do
            local area = entry.area
            local score
            if last ~= nil then
                score = Loc.Distance(last.lon, last.lat, area.lon, area.lat)
            elseif position ~= nil and position.region == region then
                score = Loc.Distance(position.lon, position.lat, area.lon, area.lat)
            else
                score = -tonumber(area.count or 0)
            end
            if bestScore == nil or score < bestScore then bestIndex, bestScore = index, score end
        end
        local entry = table.remove(candidates, bestIndex)
        table.insert(ordered, entry)
        last = entry.area
    end

    local title = DeedsNavigator.Lang == "ptbr" and deed.namePt or deed.name
    local route = {
        id = "D" .. deed.id,
        name = title .. " - " .. L("slayerRouteSuffix"),
        activeDeed = deed.id,
        region = region,
        maps = {},
        points = {},
    }
    for index, entry in ipairs(ordered) do
        local area = entry.area
        local spotKey = Routes.SlayerSpotKey(area)
        route.maps[area.mapId] = entry.map
        table.insert(route.points, {
            key = "SLAYER_" .. deed.id .. "_" .. spotKey,
            deedId = deed.id,
            map = area.mapId,
            lon = area.lon,
            lat = area.lat,
            name = Routes.SlayerLocation(area) or L("slayerSpot", index),
            deed = title,
            spotRadius = area.radius,
            spotCount = area.count,
            focusKey = spotKey,
        })
    end
    return route
end

local function canNavigate(deed)
    if deed.type == "SLAYER" then
        for _, area in ipairs(Routes.SlayerAreas(deed) or {}) do
            if mapById[tostring(area.mapId)] then return true end
        end
        return false
    end
    return Routes.deedRoutes[deed.id] ~= nil
end

local function canTrack(deed)
    return slayerGoal(deed) ~= nil and not isDeedDone(deed)
end

local function isTracking(deed)
    return progress.trackedDeed == deed.id or (trackedDeedId() == deed.id and canTrack(deed))
end

local function toggleTracking(deed)
    if isTracking(deed) then
        progress.trackedDeed = routeDeedId() == deed.id and "" or nil
    elseif canTrack(deed) then
        progress.trackedDeed = deed.id
    else
        return
    end
    saveProgress()
    refresh()
end

local function toggleManualDone(deed)
    if confirmedDeedSource(deed.id) ~= nil then return end
    if isDeedDone(deed) then
        if deedCounter(deed) ~= nil then
            progress.manualStatus[deed.id] = nil
        else
            progress.manualStatus[deed.id] = "open"
        end
    else
        progress.manualStatus[deed.id] = "done"
    end
    saveProgress()
    refresh()
end

local function setManualCount(deed, input)
    local goal = slayerGoal(deed)
    if goal == nil or confirmedDeedSource(deed.id) ~= nil then return false end
    local text = input:match("^%s*(.-)%s*$")
    local count = text:match("^%d+$") and tonumber(text)
    if text ~= "" and (not count or count > goal) then return false end
    progress.manualKills[deed.id] = count and tostring(count) or nil
    if count then progress.manualStatus[deed.id] = nil end
    saveProgress()
    refresh()
    return true
end

local function saveOrder()
    local keys = state and state:Order()
    if state ~= nil then
        progress.order[state.route.id] = keys and table.concat(keys, ",") or nil
    end
end

local function setRoute(route, continuing)
    if route == nil or (progress.route ~= route.id and not continuing) then
        progress.targetPoint = nil
        if progress.trackedDeed == "" then progress.trackedDeed = nil end
    end
    progress.route = route and route.id or nil
    progress.activeDeed = route ~= nil and route.activeDeed or nil
    progress.pinGoal = route and route.pinGoal or nil
    if route == nil then
        state = nil
    else
        state = newState(route)
        if continuing and state.focus == nil then progress.targetPoint = nil end
        needsStart = not state:StartNear(freshGuidePosition())
    end
end

local function selectRoute(route)
    setRoute(route)
    saveProgress()
    refresh()
end

local function focusPoint(point)
    if state == nil or not state:Focus(point) then return end
    needsStart = false
    progress.targetPoint = point.focusKey or point.key
    saveProgress()
    refresh()
end

local function stepPoint(back)
    if state == nil then return end
    if back then state:Back() else state:Skip() end
    progress.targetPoint = nil
    saveProgress()
    refresh()
end

local function openOnMap(route)
    if route == nil then
        return
    end
    if catalogWindow:IsVisible() then
        catalogWindow:SetVisible(false)
    end
    mapWindow.overview = nil
    mapWindow:SetVisible(true)
    setSetting("mapVisible", true)
    setSetting("mapMode", "route")
    saveSettings()
    selectRoute(route)
end

local function nextSlayerRoute(id, pinGoal)
    local advanced = advancedByBase[id]
    if not advanced or confirmedDeedSource(id) == nil or isDeedDone(advanced) then return nil end
    return Routes.PinnedRoute(advanced, pinGoal, mapById) or buildSlayerRoute(advanced)
end

local function followCompletions(completed)
    local tracked = progress.trackedDeed
    local advanced = tracked and hasCompletion(completed[tracked]) and advancedByBase[tracked]
    if advanced and canTrack(advanced) then
        progress.trackedDeed = advanced.id
        catalogWindow:FollowDeed(tracked, advanced)
    end

    local routeId = routeDeedId()
    if not routeId or not hasCompletion(completed[routeId]) then return end
    advanced = advancedByBase[routeId]
    if not advanced or not canTrack(advanced) then return end
    local route = nextSlayerRoute(routeId, state and state.route.pinGoal)
    if route then
        setRoute(route, true)
    elseif progress.trackedDeed == nil then
        progress.trackedDeed = advanced.id
    end
    catalogWindow:FollowDeed(routeId, advanced)
end

refreshAfterImport = function(completed)
    local route, tracked = progress.route, progress.trackedDeed
    followCompletions(completed)
    if route ~= progress.route or tracked ~= progress.trackedDeed then saveProgress() end
    refresh()
end

local function recordDeedCompletion(id, source)
    if hasCompletion(progress.liveDeeds[id]) then return false end
    progress.liveDeeds[id] = "1"
    progress.liveDeedSources[id] = source
    progress.liveStartedDeeds[id] = nil
    progress.visibleKills[id] = nil
    progress.killSources[id] = nil
    progress.manualKills[id] = nil
    local goal = slayerGoal(catalog.byId[id])
    deedReadings[id] = {
        source = source, count = goal and goal .. "/" .. goal, time = Turbine.Engine.GetGameTime(),
    }
    return true
end

recordLocalDeeds = function(entries)
    if type(entries) ~= "table" then return false end
    local completed = {}
    local changed = false
    for id, entry in pairs(entries) do
        local deed = catalog.byId[id]
        if deed then
            local goal = slayerGoal(deed)
            local status, count = LiveData.Deed(entry, goal)
            if status == "completed" then
                if recordDeedCompletion(id, "local") then
                    completed[id], changed = true, true
                end
            elseif status == "running" and confirmedDeedSource(id) == nil then
                if not hasCompletion(progress.liveStartedDeeds[id]) then
                    progress.liveStartedDeeds[id], changed = "1", true
                end
                if count ~= nil and recordKillCount(id, count, goal, "local") then changed = true end
            end
        end
    end
    if next(completed) then followCompletions(completed) end
    return changed
end

local function navigationRoute(deed, pinGoal)
    if deed.type == "SLAYER" then
        return nextSlayerRoute(deed.id, pinGoal) or Routes.PinnedRoute(deed, pinGoal, mapById) or buildSlayerRoute(deed)
    end
    return Routes.PinnedRoute(deed, pinGoal, mapById) or routeForDeed(deed)
end

local function navigateDeed(deed)
    local route = navigationRoute(deed)
    if route == nil then
        write(L("catalogRouteMissing"))
        return
    end
    openOnMap(route)
end

local function guideToPin(deed, goal)
    if isDeedDone(deed) then return end
    local route = Routes.PinnedRoute(deed, goal, mapById)
    if route == nil then
        write(L("catalogRouteMissing"))
        return
    end
    if not arrowWindow:IsVisible() then
        arrowWindow:SetVisible(true)
        setSetting("arrowVisible", true)
    end
    openOnMap(route)
end

local function showCatalog(routesOnly)
    if routeWindow:IsVisible() then routeWindow:SetVisible(false) end
    catalogWindow:SetRoutesOnly(routesOnly)
    catalogWindow:SetVisible(true)
    refresh()
end

local function returnToJournal()
    mapWindow:SetVisible(false)
    catalogWindow:SetVisible(true, true)
    refresh()
end

local function openAreaMap(route, region, area)
    mapWindow.overview = areaOverview(route, region, area)
    if catalogWindow:IsVisible() then catalogWindow:SetVisible(false) end
    setSetting("mapMode", "area")
    setWindow(mapWindow, "mapVisible", true)
end

local function toggleMap(overview)
    if mapWindow:IsVisible() and overview == (mapWindow.overview ~= nil) then
        setWindow(mapWindow, "mapVisible", false)
    elseif overview then
        openAreaMap()
    else
        mapWindow.overview = nil
        setSetting("mapMode", "route")
        setWindow(mapWindow, "mapVisible", true)
    end
end

local function setSummaryVisible(visible)
    mapWindow:SetSummaryVisible(visible)
    setSetting("summaryVisible", visible)
    saveSettings()
    if visible and not mapWindow:IsVisible() then
        setWindow(mapWindow, "mapVisible", true)
    else
        refresh()
    end
end

local function toggleSummary()
    setSummaryVisible(not mapWindow:IsVisible() or not mapWindow:IsSummaryVisible())
end

local function log(...)
    local parts = { LOG_PREFIX }
    for _, value in ipairs({ ... }) do
        local text = tostring(value or ""):gsub("\r", ""):gsub("\n", "\\n"):gsub("\t", " ")
        table.insert(parts, text)
    end
    Turbine.Engine.ScriptLog(table.concat(parts, "\t"))
end

local diagnosticSources = {
    ["local"] = "diagnosticsLocal", tracker = "diagnosticsTracker",
    visible = "diagnosticsTooltip", chat = "diagnosticsGame",
}

local function diagnosticsText()
    local mode = positionFeed.localSource and "diagnosticsLocal" or "diagnosticsScreen"
    if not positionFeed.enabled then mode = "diagnosticsOff" end
    local now = Turbine.Engine.GetGameTime()
    local pos, time = positionFeed.pos or lastPos, positionFeed.time or posTime
    local positionLine = L("diagnosticsNoPosition")
    if pos and time then
        local source = pos.approximate and "diagnosticsScreen" or diagnosticSources[pos.source] or "diagnosticsManual"
        positionLine = L("diagnosticsPosition", L(source), math.floor(math.max(0, now - time)))
        if positionFeed.pos == pos and positionFeed.interval and
            now - time < Loc.PositionMaxAge(pos, setting("stale", DeedsNavigator.ArrowWindow.DEFAULT_STALE_SECONDS)) then
            positionLine = positionLine .. "  ·  " .. L("diagnosticsCadence", math.floor(positionFeed.interval * 1000 + 0.5))
        end
    end
    local id = trackedDeedId()
    if (not id or id == "") and catalogWindow and catalogWindow.selected then id = catalogWindow.selected.id end
    local reading = deedReadings[id]
    local counterLine = L("diagnosticsNoCounter")
    if reading then
        counterLine = L("diagnosticsCounter", reading.count or L("catalogStateDone"),
            L(diagnosticSources[reading.source]), math.floor(math.max(0, now - reading.time)))
    end
    return table.concat({ L("diagnosticsMode", L(mode)), positionLine, counterLine }, "\n")
end

-- Windows ------------------------------------------------------------------

arrowWindow = DeedsNavigator.ArrowWindow.Create({
    PositionStatus = positionStatus,
    OnRefreshPosition = refreshPosition,
    Radius = function() return setting("radius", 25) end,
    OnSkip = function() stepPoint(false) end,
    OnBack = function() stepPoint(true) end,
    OnToggleSummary = toggleSummary,
    OnToggleMap = function()
        toggleMap(false)
    end,
    OnToggleRoutes = function()
        showCatalog(true)
    end,
    OnToggleSettings = function()
        toggleWindow(settingsWindow, "settingsVisible")
    end,
    OnMoved = function(x, y)
        setSetting("arrowX", x)
        setSetting("arrowY", y)
        saveSettings()
    end,
    OnClosed = function()
        setSetting("arrowVisible", false)
        saveSettings()
    end,
}, setting("arrowX", math.floor(Turbine.UI.Display.GetWidth() / 2 - 156)), setting("arrowY", 120))

mapWindow = DeedsNavigator.MapWindow.Create({
    PositionStatus = positionStatus,
    IsPointDone = routePointDone,
    IsDeedDone = deedCompleted,
    IsDeedRunning = function(deed) return deedStatus(deed) == "running" end,
    InvertHeading = flip,
    AreaDeeds = function(region, area)
        local _, deeds = catalogWindow:BrowseScope(nil, region, area)
        return deeds
    end,
    OnRefreshPosition = refreshPosition,
    OnJournal = returnToJournal,
    OnPinGuide = guideToPin,
    OnPinDeed = function(deed)
        returnToJournal()
        catalogWindow:FocusDeed(deed)
    end,
    OnToggleSummary = toggleSummary,
    Summary = {
        Status = deedStatus,
        Progress = summaryProgress,
        Hint = summaryHint,
        TypeLabel = typeLabel,
        StatusLabel = statusLabel,
        StatusFilterLabel = statusFilterLabel,
    },
    PositionMaxAge = function()
        return setting("stale", DeedsNavigator.ArrowWindow.DEFAULT_STALE_SECONDS)
    end,
    OnMoved = function(x, y)
        setSetting("mapX", x)
        setSetting("mapY", y)
    end,
    OnClosed = function()
        setSetting("mapVisible", false)
        saveSettings()
    end,
    OnSelectPoint = focusPoint,
    OnTogglePoint = function(point)
        if state ~= nil then
            if state:IsConfirmed(point) then return end
            state:SetDone(point, not state:IsDone(point))
            saveProgress()
            refresh()
        end
    end,
}, setting("mapX", 100), setting("mapY", 150), Routes.MAP_SCALE or 0.6)

routeWindow = DeedsNavigator.RouteWindow.Create({
    Find = function(text, hereOnly)
        if not hereOnly then
            return Routes.Find(text)
        end
        local position = freshGuidePosition()
        if position == nil then
            return {}, L("posUnknown", posCommand)
        end
        local result = {}
        local needle = string.lower(text or "")
        for _, route in ipairs(Routes.At(position)) do
            if string.find(string.lower(route.name), needle, 1, true) then
                table.insert(result, route)
            end
        end
        return result
    end,
    Progress = routeProgress,
    OpenLP = function(route)
        return Routes.OpenLP(route, routePointDone)
    end,
    OnSelect = function(route)
        selectRoute(route)
    end,
    OnMoved = function(x, y)
        setSetting("routesX", x)
        setSetting("routesY", y)
    end,
    OnClosed = function()
        setSetting("routesVisible", false)
        saveSettings()
    end,
}, setting("routesX", 140), setting("routesY", 160))

local windowSettings = {
    arrow = { "arrowVisible", function() return arrowWindow end },
    map = { "mapVisible", function() return mapWindow end },
}

settingsWindow = DeedsNavigator.SettingsWindow.Create({
    Values = function()
        return {
            radius = setting("radius", 25),
            age = setting("stale", DeedsNavigator.ArrowWindow.DEFAULT_STALE_SECONDS),
            flip = flip(),
            areas = areasVisible(),
            visited = setting("showVisited", 0) == 1,
            lang = settings.lang or DeedsNavigator.Lang,
            arrow = arrowWindow:IsVisible(),
            autoPosition = positionFeed.enabled,
            localFeed = positionFeed.localSource,
            shareClientEvents = clientEvents ~= nil and clientEvents.enabled == "1",
            diagnostics = setting("diagnostics", 0) == 1,
            summary = mapWindow:IsSummaryVisible(),
            map = mapWindow:IsVisible(),
        }
    end,
    SetAutoPosition = setAutoPosition,
    SetLocalFeed = function(enabled) setFeed(positionFeed.enabled, enabled) end,
    SetClientEventSharing = setClientEventSharing,
    SetDiagnostics = function(visible)
        setSetting("diagnostics", visible)
        saveSettings()
        settingsWindow:Refresh()
    end,
    DiagnosticsText = diagnosticsText,
    SetSummary = setSummaryVisible,
    SetRadius = setRadius,
    SetAge = setAge,
    SetFlip = setFlip,
    SetAreas = setAreas,
    SetVisited = setVisited,
    SetLang = setLang,
    SetWindow = function(name, visible)
        local entry = windowSettings[name]
        setWindow(entry[2](), entry[1], visible)
    end,
    OnMoved = function(x, y)
        setSetting("settingsX", x)
        setSetting("settingsY", y)
    end,
    OnClosed = function()
        setSetting("settingsVisible", false)
        saveSettings()
    end,
}, setting("settingsX", 160), setting("settingsY", 180))

catalogWindow = DeedsNavigator.CatalogWindow.Create({
    Status = deedStatus,
    IsConfirmed = function(deed) return confirmedDeedSource(deed.id) ~= nil end,
    CompletionLabel = completedDeedLabel,
    HistoryText = historyText,
    QuestStatus = questStatus,
    CanNavigate = canNavigate,
    AreaRoute = Routes.ChooseAreaRoute,
    OnAreaMap = openAreaMap,
    OnNavigate = navigateDeed,
    OnToggleDone = toggleManualDone,
    KillGoal = slayerGoal,
    ManualCount = function(deed) return progress.manualKills[deed.id] end,
    SetManualCount = setManualCount,
    CanTrack = canTrack,
    IsTracking = isTracking,
    TrackHint = trackerHint,
    OnTrack = toggleTracking,
    PendingLocations = pendingLocations,
    OnScopeChanged = function()
        pendingCatalogLocation = false
        refreshSummary()
    end,
    TypeLabel = typeLabel,
    StatusLabel = statusLabel,
    StatusFilterLabel = statusFilterLabel,
    OnMoved = function(x, y)
        setSetting("catalogX", x)
        setSetting("catalogY", y)
    end,
    OnOpened = onCatalogOpened,
    OnClosed = function()
        pendingCatalogLocation = false
    end,
}, setting("catalogX", 40), setting("catalogY", 50))

local function closeWindows()
    for _, window in ipairs({ catalogWindow, mapWindow, routeWindow, settingsWindow, arrowWindow }) do
        if window:IsVisible() then window:SetVisible(false) end
    end
end

local launcher = DeedsNavigator.ArrowWindow.CreateLauncher(
    setting("launcherRight", 294), setting("launcherTop", 154),
    function() toggleWindow(arrowWindow, "arrowVisible") end,
    function(right, top)
        setSetting("launcherRight", right)
        setSetting("launcherTop", top)
        saveSettings()
    end
)
local action = Turbine.UI.Lotro.Action
local escapeAction = action.Escape or action.EscapeKey or 145
launcher.KeyDown = function(_, args)
    if args.Action == escapeAction then closeWindows() end
end

local display = Turbine.UI.Display
local displayWidth, displayHeight = display.GetWidth(), display.GetHeight()
local nextDisplayCheck = 0
launcher.Update = function()
    pollPosition()
    local now = Turbine.Engine.GetGameTime()
    if now >= nextImportCheck then loadCharacterImport() end
    flushClientEvents(now)
    if now < nextDisplayCheck then return end
    nextDisplayCheck = now + 1
    settingsWindow:UpdateDiagnostics()
    local width, height = display.GetWidth(), display.GetHeight()
    if width ~= displayWidth or height ~= displayHeight then
        displayWidth, displayHeight = width, height
        launcher:Reposition()
    end
end

local completionNames = {}
local latinUpperToLower = {
    ["À"] = "à", ["Á"] = "á", ["Â"] = "â", ["Ã"] = "ã", ["Ä"] = "ä", ["Å"] = "å",
    ["Ç"] = "ç", ["È"] = "è", ["É"] = "é", ["Ê"] = "ê", ["Ë"] = "ë",
    ["Ì"] = "ì", ["Í"] = "í", ["Î"] = "î", ["Ï"] = "ï", ["Ñ"] = "ñ",
    ["Ò"] = "ò", ["Ó"] = "ó", ["Ô"] = "ô", ["Õ"] = "õ", ["Ö"] = "ö",
    ["Ù"] = "ù", ["Ú"] = "ú", ["Û"] = "û", ["Ü"] = "ü",
}
local function normalizedName(name)
    name = tostring(name or "")
    name = string.gsub(name, "\194\160", " ")
    name = string.gsub(name, "^%s*(.-)%s*$", "%1")
    name = string.lower(name)
    for upper, lower in pairs(latinUpperToLower) do
        name = string.gsub(name, upper, lower)
    end
    return name
end

local function addCompletionName(name, kind, id)
    local key = normalizedName(name)
    if key == "" then return end
    local candidates = completionNames[key]
    if candidates == nil then candidates = {} completionNames[key] = candidates end
    for _, candidate in ipairs(candidates) do
        if candidate.kind == kind and candidate.id == id then return end
    end
    table.insert(candidates, { kind = kind, id = id })
end

for _, deed in ipairs(DeedsNavigator.Catalog.list) do
    addCompletionName(deed.name, "deed", deed.id)
    addCompletionName(deed.namePt, "deed", deed.id)
    for _, quest in ipairs(deed.linkedQuests or {}) do
        addCompletionName(quest.name, "quest", quest.id)
        addCompletionName(quest.namePt, "quest", quest.id)
    end
end

local pendingNotice
local noticeHeaders = {
    completed = {
        "Completed:", "Deed completed:", "Quest completed:",
        "Concluída:", "Concluído:", "Concluida:", "Concluido:",
        "Conquista concluída:", "Conquista concluida:",
        "Missão concluída:", "Missao concluida:",
    },
    started = { "New Deed:", "Deed bestowed:", "Nova conquista:", "Conquista concedida:" },
}

local function trim(text)
    return string.gsub(tostring(text or ""), "^%s*(.-)%s*$", "%1")
end

local function noticeHeader(text)
    local lowered = normalizedName(text)
    for kind, headers in pairs(noticeHeaders) do
        for _, header in ipairs(headers) do
            if string.sub(lowered, 1, #header) == normalizedName(header) then
                return kind, trim(string.sub(text, #header + 1))
            end
        end
    end
end

local function noticeCandidate(name, deedOnly)
    local match
    for _, candidate in ipairs(completionNames[normalizedName(name)] or {}) do
        if not deedOnly or candidate.kind == "deed" then
            if match ~= nil then return nil end
            match = candidate
        end
    end
    return match
end

local function markStarted(name)
    local candidate = noticeCandidate(name, true)
    if candidate == nil then return end
    local id = candidate.id
    if confirmedDeedSource(id) ~= nil then return end
    pushClientEventDeed(id, "running")
    if hasCompletion(progress.liveStartedDeeds[id]) then return end
    progress.liveStartedDeeds[id] = "1"
    saveProgress()
    refresh()
end

local function markCompletion(name)
    local candidate = noticeCandidate(name)
    if candidate == nil then return end
    local id = candidate.id
    if candidate.kind == "deed" then
        pushClientEventDeed(id, "completed")
        if not recordDeedCompletion(id, "chat") then return end
        followCompletions({ [id] = true })
    else
        if hasCompletion(progress.liveQuests[id]) then return end
        progress.liveQuests[id] = "1"
    end
    saveProgress()
    refresh()
end

local noticeHandlers = { completed = markCompletion, started = markStarted }

local function trackDeedMessage(message)
    local body = string.gsub(tostring(message or ""), "\r\n", "\n")
    body = string.gsub(body, "\r", "\n")
    for line in string.gmatch(body, "([^\n]+)") do
        local text = trim(string.gsub(line, "<[^>]*>", ""))
        if text ~= "" then
            local kind, name = noticeHeader(text)
            if kind ~= nil then
                pendingNotice = name == "" and kind or nil
                if name ~= "" then noticeHandlers[kind](name) end
            elseif pendingNotice ~= nil then
                local handler = noticeHandlers[pendingNotice]
                pendingNotice = nil
                handler(text)
            end
        end
    end
end

-- Chat ---------------------------------------------------------------------

local function onPosition(pos)
    local now = Turbine.Engine.GetGameTime()
    local prev = nil
    if lastPos ~= nil and posTime ~= nil and now - posTime <= TRAIL_MAX_SECONDS
        and Loc.Distance(lastPos.lon, lastPos.lat, pos.lon, pos.lat) <= TRAIL_MAX_METERS then
        prev = lastPos
    end
    if pos.heading ~= nil then pos.headingTime = now end
    lastPos = pos
    posTime = now
    pushClientEventPosition(pos)
    positionFeed.pos, positionFeed.time, positionFeed.interval, positionFeed.jump = nil, nil, nil, nil
    positionFeed.generation = positionFeed.generation + 1
    positionFeed.scope, positionFeed.scopeTime = Routes.CatalogScope(pos), now
    applyCatalogLocation(positionFeed.scope)
    if state ~= nil then
        if state:UpdatePosition(pos, setting("radius", 25), prev) then
            saveProgress()
        end
        if needsStart and state:StartNear(pos) then
            needsStart = false
        end
    end
    refresh()
end

AddCallback(Turbine.Chat, "Received", function(sender, args)
    local typeName = chatTypeNames[args.ChatType] or tostring(args.ChatType)
    local message = args.Message or ""
    if debugEnabled and not SKIP_DEBUG_CHAT[typeName] then
        log("CHAT", typeName, message)
    end
    if typeName == "Standard" then
        local pos = Loc.Parse(message)
        if pos ~= nil then
            if debugEnabled then
                log("POS", pos.region, pos.lon, pos.lat, pos.heading)
            end
            onPosition(pos)
            return
        end
    end
    if typeName == "Quest" or typeName == "Advancement" then
        trackDeedMessage(message)
    end
    if (typeName == "PlayerCombat" or typeName == "Death") and targetRequest.trackerSession == trackerSession then
        local text = normalizedName((message:gsub("<[^>]+>", "")))
        if text:match("^seu golpe poderoso derrotou%s+%S") or text:match("^your mighty blow defeated%s+%S") then
            local now = Turbine.Engine.GetGameTime()
            if now >= (positionFeed.nextCounterRequest or 0) then
                positionFeed.nextCounterRequest = now + 0.45
                targetRequest.counterRequest = string.format("%.0f", now * 1000)
                save(Turbine.DataScope.Account, TARGET_KEY, targetRequest)
            end
        end
    end
    if state ~= nil and MATCH_CHAT[typeName] then
        local count = state:MatchChat(message)
        if count > 0 then
            saveProgress()
            refresh()
        elseif typeName == "Quest" and not debugEnabled then
            -- Unknown progress texts end up in Script.log to improve matching
            log("MISS", typeName, message)
        end
    end
end)

-- Command ------------------------------------------------------------------

local function printList(list, title)
    lastList = list
    if #list == 0 then
        write(L("noMatches", title))
        return
    end
    write(L("listHeader", title))
    for i, route in ipairs(list) do
        if i > LIST_MAX then
            write(L("listMore", #list - LIST_MAX))
            break
        end
        Turbine.Shell.WriteLine(string.format("  %d. %s  (%d/%d)", i, route.name, routeProgress(route)))
    end
end

local function printHelp(key)
    for i, line in ipairs(L(key)) do
        line = line:gsub("%%RADIUS%%", tostring(setting("radius", 25)))
        line = line:gsub("%%AGE%%", tostring(setting("stale", DeedsNavigator.ArrowWindow.DEFAULT_STALE_SECONDS)))
        line = line:gsub("%%POS%%", posCommand)
        if i == 1 then
            write(line)
        else
            Turbine.Shell.WriteLine(line)
        end
    end
end

-- Global: a local command object gets garbage collected ("Unbekannter Befehl")
DeedsNavigatorCommand = Turbine.ShellCommand()
local languageCodes = { en = "en", pt = "ptbr", ["pt-br"] = "ptbr", ptbr = "ptbr" }

function DeedsNavigatorCommand:Execute(cmd, arguments)
    arguments = arguments or ""
    local word, rest = arguments:match("^%s*(%S*)%s*(.-)%s*$")
    local verb = DeedsNavigator.COMMANDS[string.lower(word or "")]
    local selectedLang = languageCodes[string.lower(verb == "lang" and rest or word or "")]
    if selectedLang and (verb == "lang" or rest == "") then
        setLang(selectedLang)
        local current = DeedsNavigator.Lang
        DeedsNavigator.Lang = selectedLang
        write(L("langSet"))
        DeedsNavigator.Lang = current
        return
    end
    if word == "" then verb = "catalog" end
    local number = Loc.ToNumber(rest)
    if verb == "help" then
        printHelp("quickHelp")
    elseif verb == "here" then
        local position = freshGuidePosition()
        if position == nil then
            write(L("posUnknown", posCommand))
        else
            printList(Routes.At(position), L("routesHere"))
        end
    elseif verb == "list" then
        printList(Routes.Find(rest), L("routes"))
    elseif verb == "route" then
        local n = tonumber(rest)
        local route = n and lastList[n] or Routes.Find(rest)[1]
        if route == nil then
            write(L("routeNotFound", rest))
        else
            selectRoute(route)
        end
    elseif verb == "next" then
        stepPoint(false)
    elseif verb == "back" then
        stepPoint(true)
    elseif verb == "reroute" then
        local position = freshGuidePosition()
        if state == nil then
            write(L("noRouteSelected"))
        elseif position == nil then
            write(L("posUnknown", posCommand))
        elseif state:Reorder(position) then
            needsStart = false
            saveOrder()
            saveProgress()
            write(L("rerouted", state:Total() - state:DoneCount(), DeedsNavigator.FormatKm(state:Remaining(position))))
        else
            write(L("rerouteFailed"))
        end
        refresh()
    elseif verb == "reset" then
        if state then
            state:Reset()
            progress.targetPoint = nil
            saveOrder()
            saveProgress()
            write(L("routeReset"))
        end
        refresh()
    elseif verb == "routes" then
        showCatalog(true)
    elseif verb == "map" then
        local mode = string.lower(rest)
        toggleMap(mode ~= "rota" and mode ~= "route")
    elseif verb == "targets" then
        toggleSummary()
    elseif verb == "catalog" then
        if catalogWindow:IsVisible() then
            catalogWindow:SetVisible(false)
        else
            showCatalog(false)
        end
    elseif verb == "done" then
        local point = state and state:Current()
        if point ~= nil then
            state:SetDone(point, true)
            saveProgress()
            write(L("ticked", point.name))
        end
        refresh()
    elseif verb == "areas" then
        setAreas(not areasVisible())
        write(L(areasVisible() and "areasOn" or "areasOff"))
    elseif verb == "options" then
        toggleWindow(settingsWindow, "settingsVisible")
    elseif verb == "arrow" then
        toggleWindow(arrowWindow, "arrowVisible")
    elseif verb == "close" then
        closeWindows()
    elseif verb == "radius" and number then
        setRadius(number)
        write(L("radiusSet", setting("radius", 25)))
    elseif verb == "age" and number and number >= 1 then
        setAge(number)
        write(L("ageSet", arrowWindow.staleSeconds))
    elseif verb == "flip" then
        setFlip(not flip())
        write(L(flip() and "flipped" or "notFlipped"))
    elseif verb == "live" then
        local option = string.lower(rest)
        setAutoPosition(option ~= "off" and option ~= "desligar")
        if positionFeed.enabled then
            write(L(positionFeed.localSource and "positionFeedLocalOn" or "positionFeedOn"))
        else
            write(L("positionFeedOff"))
        end
    elseif verb == "debug" then
        debugEnabled = not debugEnabled
        write(debugEnabled and L("debugOn", LOG_PREFIX) or L("debugOff"))
    else
        printHelp("help")
    end
end

function DeedsNavigatorCommand:GetHelp()
    return L("commandHelp")
end

function DeedsNavigatorCommand:GetShortHelp()
    return L("shortHelp")
end

Turbine.Shell.AddCommand("deeds;deednav;dn;pf;deedsnavigator", DeedsNavigatorCommand)

-- Start --------------------------------------------------------------------

if Plugins ~= nil and Plugins.DeedsNavigator ~= nil then
    Plugins.DeedsNavigator.Unload = function()
        launcher:SetWantsKeyEvents(false)
        launcher:SetWantsUpdates(false)
        positionFeed.generation = positionFeed.generation + 1
        if targetRequest.trackerSession == trackerSession then
            save(Turbine.DataScope.Account, TARGET_KEY, { deed = "", trackerSession = "" })
        end
        flushClientEvents(math.huge)
        saveSettings()
        saveProgress()
    end
end

arrowWindow.staleSeconds = setting("stale", DeedsNavigator.ArrowWindow.DEFAULT_STALE_SECONDS)
arrowWindow:SetVisible(setting("arrowVisible", 1) == 1)
mapWindow:SetAreasVisible(areasVisible())
mapWindow:SetVisitedVisible(setting("showVisited", 0) == 1)
mapWindow:SetSummaryVisible(setting("summaryVisible", 1) == 1)
mapWindow:SetVisible(setting("mapVisible", 0) == 1)
routeWindow:SetVisible(setting("routesVisible", 0) == 1)
settingsWindow:SetVisible(setting("settingsVisible", 0) == 1)
local startupRoute = progress.route ~= nil and Routes.byId[progress.route] or nil
if progress.activeDeed ~= nil then
    local active = DeedsNavigator.Catalog.byId[progress.activeDeed]
    if active ~= nil then
        local deedRoute = navigationRoute(active, progress.pinGoal)
        startupRoute = deedRoute or startupRoute
    end
end
if startupRoute ~= nil then
    local previousId = progress.activeDeed
    setRoute(startupRoute, true)
    if previousId ~= startupRoute.activeDeed then
        if progress.trackedDeed == previousId then progress.trackedDeed = startupRoute.activeDeed end
        saveProgress()
    end
end
if setting("mapMode", "route") == "area" then mapWindow.overview = areaOverview() end
refresh()
launcher:SetVisible(true)
launcher:SetWantsKeyEvents(true)
launcher:SetWantsUpdates(true)

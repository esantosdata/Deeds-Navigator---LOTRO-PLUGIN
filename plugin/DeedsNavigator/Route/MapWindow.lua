-- DeedsNavigator.MapWindow: Gebietskarte mit den Zielen der Route, dem Weg zu
-- den naechsten Zielen, dem eigenen Standort und (abschaltbar) den
-- Jagdgebieten der Slayer-Taten.

DeedsNavigator = DeedsNavigator or {}

local MapWindow = {}
DeedsNavigator.MapWindow = MapWindow

local Theme = DeedsNavigator.Theme
local Skin = DeedsNavigator.JournalSkin
local FONT = Turbine.UI.Lotro.Font
local RESOURCES = "DeedsNavigator/Route/Resources/"
local MARGIN_X = 12
local MARGIN_TOP = 38
local INFO_HEIGHT = 20
local STATUS_HEIGHT = 24
local PIN_PATH = RESOURCES .. "MapPins/"
local PIN_SIZE = 18
local TARGET_SIZE = 22
local TIP_WIDTH, TIP_HEIGHT = 300, 68
-- The window's bottom corner ornaments cover text at the left edge
local CORNER = 28
-- The trail is drawn from the player through this many open points
local TRAIL_POINTS = 6
local TRAIL_SPACING = 9

local COLOR_OPEN = Turbine.UI.Color(1, 0.95, 0.75, 0.2)
-- Opaque only: a translucent back colour cuts a hole into the map image
local COLOR_DONE = Turbine.UI.Color(1, 0.35, 0.35, 0.35)
local COLOR_CURRENT = Turbine.UI.Color(1, 0.2, 0.95, 0.3)
local COLOR_TRAIL = Turbine.UI.Color(1, 0.95, 0.95, 0.95)
-- Ring diameters from tools/make_images.py (RING_SIZES)
local RING_SIZES = { 10, 14, 18, 24, 30, 38, 48, 60, 76, 96, 120, 150 }

local function ringSize(diameter)
    local best = RING_SIZES[1]
    for _, size in ipairs(RING_SIZES) do
        if math.abs(size - diameter) < math.abs(best - diameter) then
            best = size
        end
    end
    return best
end

-- Spawn points in a slayer circle -> rough level. Not all of them are taken
-- at once, so a number would promise too much (bounds: quartiles of all areas)
local AREA_SOME = 40
local AREA_LOTS = 85

local function areaLevel(count)
    if count < AREA_SOME then
        return "areaSome"
    elseif count < AREA_LOTS then
        return "areaMany"
    end
    return "areaLots"
end

-- app: { OnMoved(x, y), OnClosed(), OnTogglePoint(point) }
-- scale must match the JPGs from tools/build_routes.py (Routes.MAP_SCALE):
-- the images are shown 1:1, the game doesn't scale them
function MapWindow.Create(app, x, y, scale)
    local self = setmetatable({}, { __index = MapWindow })
    self.app = app
    self.scale = scale
    self.width = math.floor(DeedsNavigator.Routes.MAP_WIDTH * scale + 0.5)
    self.height = math.floor(DeedsNavigator.Routes.MAP_HEIGHT * scale + 0.5)

    local width = self.width + 2 * MARGIN_X
    local height = self.height + MARGIN_TOP + INFO_HEIGHT + STATUS_HEIGHT + 14
    self.baseWidth, self.baseHeight = width, height
    local window, chrome = Skin.Window(width, height, x, y, DeedsNavigator.L("map"), 548, app.OnMoved)
    self.chrome = chrome
    window.VisibleChanged = function()
        local visible = window:IsVisible()
        window:SetWantsUpdates(visible)
        if not visible then
            self.hoverPoint = nil
            if self.pinTip then self.pinTip:SetVisible(false) end
            app.OnClosed()
        end
    end
    self.window = window

    self.paper = Skin.Panel(window, 8, MARGIN_TOP - 3, width - 16, height - MARGIN_TOP - 5, "paper")
    Theme.Block(window, MARGIN_X - 2, MARGIN_TOP - 2, self.width + 4, self.height + 4, Theme.bronze)

    self.info = Turbine.UI.Label()
    self.info:SetParent(window)
    self.info:SetPosition(CORNER, MARGIN_TOP + self.height + 4)
    self.info:SetSize(self.width + 2 * MARGIN_X - 2 * CORNER, INFO_HEIGHT)
    self.info:SetFont(FONT.BookAntiqua14 or FONT.Verdana12)
    self.info:SetForeColor(Theme.ink)
    self.info:SetTextAlignment(Turbine.UI.ContentAlignment.MiddleLeft)

    local statusY = MARGIN_TOP + self.height + INFO_HEIGHT + 4
    local actionWidth, actionGap = 84, 4
    local actionsX = width - CORNER - 3 * actionWidth - 2 * actionGap
    local positionWidth = math.floor((actionsX - CORNER) * .53)
    self.positionInfo = Turbine.UI.Label()
    self.positionInfo:SetParent(window)
    self.positionInfo:SetPosition(CORNER, statusY)
    self.positionInfo:SetSize(positionWidth, STATUS_HEIGHT)
    self.positionInfo:SetFont(FONT.BookAntiqua14 or FONT.Verdana12)
    self.positionInfo:SetForeColor(Theme.secondary)
    self.positionInfo:SetTextAlignment(Turbine.UI.ContentAlignment.MiddleLeft)

    self.deedInfo = Turbine.UI.Label()
    self.deedInfo:SetParent(window)
    local deedX = CORNER + positionWidth + 7
    self.deedInfo:SetPosition(deedX, statusY)
    local deedWidth = actionsX - deedX - 6
    self.deedInfo:SetSize(deedWidth, STATUS_HEIGHT)
    self.deedInfo:SetFont(FONT.BookAntiqua12 or FONT.Verdana10)
    self.deedInfo:SetForeColor(Theme.running)
    self.deedInfo:SetTextAlignment(Turbine.UI.ContentAlignment.MiddleLeft)

    self.clickHint = Turbine.UI.Label()
    self.clickHint:SetParent(window)
    self.clickHint:SetPosition(deedX, statusY)
    self.clickHint:SetSize(deedWidth, STATUS_HEIGHT)
    self.clickHint:SetFont(FONT.BookAntiqua12 or FONT.Verdana10)
    self.clickHint:SetForeColor(Theme.secondary)
    self.clickHint:SetTextAlignment(Turbine.UI.ContentAlignment.MiddleLeft)
    self.clickHint:SetText(DeedsNavigator.L("mapGuideHint"))

    self.journalButton = Skin.SharedButton(window, actionsX, statusY + 1, actionWidth,
        DeedsNavigator.L("journalButton"), app.OnJournal)
    self.summaryButton = Skin.SharedButton(window, actionsX + actionWidth + actionGap, statusY + 1, actionWidth,
        DeedsNavigator.L("summaryButton"), app.OnToggleSummary)
    self.positionButton = Skin.SharedButton(window, actionsX + 2 * (actionWidth + actionGap), statusY + 1, actionWidth,
        DeedsNavigator.L("positionButton"), app.OnRefreshPosition)

    local extra = Turbine.UI.Display.GetWidth() - width - MARGIN_X
    local panelWidth = DeedsNavigator.SummaryPanel.WIDTH
    self.summaryExtra = extra >= panelWidth and panelWidth + MARGIN_X or 0
    local panelLeft = self.summaryExtra > 0 and width or width - MARGIN_X - panelWidth
    local panelHeight = self.summaryExtra > 0 and height - MARGIN_TOP - 14 or self.height
    self.summary = DeedsNavigator.SummaryPanel.Create(window, panelHeight, app.Summary)
    self.summary.root:SetPosition(panelLeft, MARGIN_TOP)
    self.summary.root:SetZOrder(6)
    self:SetSummaryVisible(false)
    local lastTick, nextPositionCheck = -1, 0
    window.Update = function()
        local now = Turbine.Engine.GetGameTime()
        if now >= nextPositionCheck then
            nextPositionCheck = now + 0.25
            self:UpdatePositionAge()
        end
        local tick = math.floor(now)
        if tick ~= lastTick then
            lastTick = tick
            if self.summaryVisible then self.summary:SetHint(self.drawnOverview and "" or app.Summary.Hint()) end
        end
    end

    -- Dark backdrop in its own control: a back colour on the image control
    -- itself would cover the image
    local backdrop = Turbine.UI.Control()
    backdrop:SetParent(window)
    backdrop:SetPosition(MARGIN_X, MARGIN_TOP)
    backdrop:SetSize(self.width, self.height)
    backdrop:SetBackColor(Turbine.UI.Color(1, 0.12, 0.1, 0.08))
    backdrop:SetMouseVisible(false)

    self.pinTip = Theme.Block(window, 0, 0, TIP_WIDTH, TIP_HEIGHT, Theme.bronze)
    self.pinTip:SetZOrder(9)
    Theme.Block(self.pinTip, 1, 1, TIP_WIDTH - 2, TIP_HEIGHT - 2, Turbine.UI.Color(1, .09, .08, .07))
    local function tipLabel(top, height, font, color)
        local label = Turbine.UI.Label()
        label:SetParent(self.pinTip)
        label:SetMouseVisible(false)
        label:SetPosition(9, top)
        label:SetSize(TIP_WIDTH - 18, height)
        label:SetFont(font)
        label:SetForeColor(color)
        label:SetMultiline(true)
        return label
    end
    self.pinTipPlace = tipLabel(5, 24, FONT.BookAntiqua14 or FONT.Verdana14, Skin.Gold)
    self.pinTipDeed = tipLabel(29, 32, FONT.BookAntiqua12 or FONT.Verdana12, Skin.Cream)
    self.pinTip:SetVisible(false)
    self.dots = {}
    self.markers = {}
    self.areasVisible = true
    self.showVisited = false
    return self
end

-- Slayer areas on or off
function MapWindow:SetAreasVisible(visible)
    self.areasVisible = visible
    if self.areaLayer ~= nil then
        local deedId = self.state and self.state.route.activeDeed
        self.areaLayer:SetVisible(visible and not self.app.IsDeedDone(deedId))
    end
    if self.slayerPinLayer ~= nil then
        self.slayerPinLayer:SetVisible(visible)
        if not visible and self.hoverPoint and self.hoverPoint.exploration == false then
            self:ClearPinHover(self.hoverPoint)
        end
    end
end

function MapWindow:SetVisitedVisible(visible)
    self.showVisited = visible
end

function MapWindow:SetVisible(visible)
    self.window:SetVisible(visible)
    if visible then self.window:Activate() end
end

function MapWindow:IsVisible()
    return self.window:IsVisible()
end

function MapWindow:SetSummaryVisible(visible)
    if self.summaryVisible == visible then return end
    self.summaryVisible = visible
    self.summary.root:SetVisible(visible)
    self.deedInfo:SetVisible(not visible)
    self.clickHint:SetVisible(visible)
    local width = self.baseWidth + (visible and self.summaryExtra or 0)
    self.chrome:Resize(width, self.baseHeight)
    self.paper:Resize(width - 16, self.baseHeight - MARGIN_TOP - 5)
    local x, y = self.window:GetPosition()
    self.window:SetPosition(
        math.max(0, math.min(x, Turbine.UI.Display.GetWidth() - width)),
        math.max(0, math.min(y, Turbine.UI.Display.GetHeight() - self.baseHeight))
    )
end

function MapWindow:IsSummaryVisible()
    return self.summaryVisible
end

-- New map image for a route (or none). Region routes change the map with
-- the current target.
function MapWindow:SetMap(route, map, overview)
    if self.route == route and self.map == map and self.drawnOverview == overview then
        return
    end
    local region = route and route.region
    local newMap = self.map ~= map or self.mapRegion ~= region or self.image == nil
    local newMode = (self.drawnOverview ~= nil) ~= (overview ~= nil)
    local oldOverview = self.drawnOverview
    local newScope = overview and oldOverview and (overview.region ~= oldOverview.region or overview.area ~= oldOverview.area)
    self.route = route
    self.map = map
    self.mapRegion = region
    self.drawnOverview = overview
    self.hoverPoint = nil
    self.pinTip:SetVisible(false)
    if self.layer ~= nil then
        self.layer:SetParent(nil)
    end
    if self.areaLayer ~= nil then
        self.areaLayer:SetParent(nil)
    end
    self.dots = {}
    self.markers = {}
    self.player = nil

    local title = DeedsNavigator.L("mapRouteTitle")
    if route and map then title = title .. " - " .. route.name end
    if overview then
        local location = overview.area ~= "*" and overview.area or overview.region
        title = DeedsNavigator.L("mapOverviewTitle")
        if location and location ~= "*" then title = title .. " - " .. DeedsNavigator.Routes.LocationName(location) end
    end
    self.chrome:SetTitle(title)
    self.clickHint:SetText(DeedsNavigator.L(overview and "mapOverviewHint" or "mapGuideHint"))
    if newMap then
        if self.image then self.image:SetParent(nil) end
        self.image = self:NewMapLayer(1)
        if map ~= nil then
            local ok = map.file ~= nil and pcall(function() self.image:SetBackground(map.file) end)
            if not ok then self.info:SetText(DeedsNavigator.L("noMapImage")) end
        end
    end
    if newMap or newMode or newScope then
        if self.explorePinLayer then self.explorePinLayer:SetParent(nil) end
        if self.slayerPinLayer then self.slayerPinLayer:SetParent(nil) end
        self.explorePinLayer, self.slayerPinLayer = nil, nil
        self.explorePins, self.slayerPins = {}, {}
        if overview and map then self:BuildPins(map, region, overview) end
    end
    if overview then self:BuildAreas(nil) else self:BuildAreas(route) end
    self.layer = self:NewMapLayer(5)
end

function MapWindow:NewMapLayer(order)
    local layer = Turbine.UI.Control()
    layer:SetParent(self.window)
    layer:SetPosition(MARGIN_X, MARGIN_TOP)
    layer:SetSize(self.width, self.height)
    layer:SetMouseVisible(false)
    layer:SetZOrder(order)
    return layer
end

-- Rings for the slayer areas of the route's region that lie on the map
function MapWindow:BuildAreas(route)
    local map = self.map
    local layer = self:NewMapLayer(2)
    layer:SetVisible(self.areasVisible)
    self.areaLayer = layer
    if route == nil or map == nil then return end
    local pixelsPerMeter = map.factor * self.scale / DeedsNavigator.Loc.METERS_PER_UNIT
    for _, point in ipairs(route.points) do
        local x, y = self:Project(point.lon, point.lat)
        if point.spotRadius and (point.map == nil or point.map == map.id) and x ~= nil then
            local size = ringSize(2 * point.spotRadius * pixelsPerMeter)
            local ring = Turbine.UI.Control()
            ring:SetParent(layer)
            ring:SetSize(size, size)
            ring:SetPosition(math.floor(x - size / 2), math.floor(y - size / 2))
            ring:SetBlendMode(Turbine.UI.BlendMode.AlphaBlend)
            ring:SetBackground(RESOURCES .. "ring_" .. size .. ".tga")
            ring.MouseEnter = function()
                self.info:SetText(DeedsNavigator.L("mapArea", point.deed, DeedsNavigator.L(areaLevel(point.spotCount))))
            end
        end
    end
end

-- lon/lat -> pixel on the scaled map, nil if outside
function MapWindow:Project(lon, lat)
    local map = self.map
    if map == nil then
        return nil
    end
    local x = (lon - map.lon) * map.factor * self.scale
    local y = (map.lat - lat) * map.factor * self.scale
    if x < 0 or y < 0 or x > self.width or y > self.height then
        return nil
    end
    return x, y
end

local function newPin(layer)
    local marker = Turbine.UI.Control()
    marker:SetParent(layer)
    marker:SetBlendMode(Turbine.UI.BlendMode.AlphaBlend)
    marker:SetMouseVisible(true)
    return marker
end

local function pinTexture(kind, current, visited)
    local suffix = current and "-target" or visited and "-visited" or ""
    return PIN_PATH .. kind .. suffix .. ".tga"
end

local function placePin(marker, kind, x, y, current, visited)
    local size = current and TARGET_SIZE or PIN_SIZE
    marker:SetSize(size, size)
    marker:SetPosition(math.floor(x - size / 2), math.floor(y - size / 2))
    Skin.Texture(marker, pinTexture(kind, current, visited))
end

local function displayName(entry)
    return DeedsNavigator.Lang == "ptbr" and entry.namePt or entry.name
end

local function pinDeedLabel(deed, fallback)
    if not deed then return fallback end
    local name = displayName(deed)
    if (deed.points or 0) > 0 then name = name .. "  ·  " .. DeedsNavigator.L("rewardLP", deed.points) end
    return name
end

function MapWindow:ShowPinTip(marker, place, deed)
    local x, y = marker:GetPosition()
    x, y = x + MARGIN_X, y + MARGIN_TOP
    local beside = x + marker:GetWidth() + 7
    if beside + TIP_WIDTH > self.baseWidth - MARGIN_X then beside = x - TIP_WIDTH - 7 end
    y = math.max(MARGIN_TOP, math.min(y, MARGIN_TOP + self.height - TIP_HEIGHT))
    self.pinTip:SetPosition(math.max(MARGIN_X, beside), y)
    self.pinTipPlace:SetText(place or "")
    self.pinTipDeed:SetText(deed or "")
    self.pinTip:SetVisible(true)
end

function MapWindow:ClearPinHover(point)
    if self.hoverPoint ~= point then return end
    self.hoverPoint = nil
    self.pinTip:SetVisible(false)
    self.info:SetText(self.caption or "")
end

function MapWindow:ShowReferencePinTip(pin)
    if #pin.pending == 0 then return end
    local L = DeedsNavigator.L
    local title, caption
    if pin.exploration then
        local deed = pin.pending[1]
        title = pinDeedLabel(deed)
        caption = L("mapExplorePin", pin.place, displayName(deed))
    else
        local names = {}
        for _, deed in ipairs(pin.pending) do names[#names + 1] = displayName(deed) end
        title = table.concat(names, " / ")
        caption = L("mapArea", title, L(areaLevel(pin.point.count)))
    end
    self.hoverPoint = pin
    self.info:SetText(caption)
    self:ShowPinTip(pin.marker, pin.place, title)
end

function MapWindow:ShowPinActions(pin)
    local L = DeedsNavigator.L
    local deeds, families = {}, {}
    -- Use the active stage if progress is known, or the first unfinished one.
    for _, deed in ipairs(pin.pending) do
        local family = deed.slayerBase or deed.id
        local index = families[family]
        if not index then
            deeds[#deeds + 1] = deed
            families[family] = #deeds
        elseif self.app.IsDeedRunning(deed) then
            deeds[index] = deed
        end
    end
    if #deeds == 0 then return end

    local menu = Turbine.UI.ContextMenu()
    local mapId = tostring(self.map.id)
    local function add(label, suffix, click)
        local item = Turbine.UI.MenuItem(L(label) .. suffix)
        item.Click = click
        menu:GetItems():Add(item)
    end
    for _, deed in ipairs(deeds) do
        local selected = deed
        local suffix = #deeds > 1 and ("  ·  " .. displayName(selected)) or ""
        if not pin.visited then
            add("mapPinGuide", suffix, function()
                self.app.OnPinGuide(selected, {
                    key = pin.deedKeys and pin.deedKeys[selected.id] or pin.key,
                    mapId = mapId,
                    lon = tostring(pin.point.lon),
                    lat = tostring(pin.point.lat),
                })
            end)
        end
        add("mapPinJournal", suffix, function() self.app.OnPinDeed(selected) end)
    end
    self.pinMenu = menu
    menu:ShowMenu()
end

function MapWindow:BuildPins(map, region, overview)
    local Routes, Catalog = DeedsNavigator.Routes, DeedsNavigator.Catalog
    local exploration, slayer = Routes.MapPins(map, region)
    local rewardingExploration, localSlayer = {}, {}
    for _, deed in ipairs(self.app.AreaDeeds(overview.region, overview.area)) do
        if deed.type == "EXPLORER" and (deed.points or 0) > 0 then rewardingExploration[deed.id] = deed end
        if deed.type == "SLAYER" then localSlayer[deed.id] = true end
    end
    self.explorePinLayer, self.slayerPinLayer = self:NewMapLayer(3), self:NewMapLayer(4)
    self.slayerPinLayer:SetVisible(self.areasVisible)
    self.explorePins, self.slayerPins = {}, {}

    local function makePin(point, layer, kind, key, place, deeds)
        local x, y = self:Project(point.lon, point.lat)
        if x == nil then return nil end
        local marker = newPin(layer)
        local pin = {
            point = point, key = key, marker = marker, place = place, deeds = deeds,
            exploration = kind == "explore", pending = {},
        }
        placePin(marker, kind, x, y)
        marker.MouseEnter = function()
            self:ShowReferencePinTip(pin)
        end
        marker.MouseLeave = function()
            self:ClearPinHover(pin)
        end
        marker.MouseClick = function(_, args)
            if args.Button == Turbine.UI.MouseButton.Left then self:ShowPinActions(pin) end
        end
        return pin
    end

    for _, entry in ipairs(exploration) do
        local point = entry.point
        local deed = rewardingExploration[point.deedId]
        if deed then
            local localized = DeedsNavigator.Lang == "ptbr" and
                (point.name_ptbr or (Catalog.pointNamesPt or {})[point.key])
            local place = localized or (DeedsNavigator.Lang ~= "de" and point.name_en) or point.name
            local pin = makePin(point, self.explorePinLayer, "explore", point.key, place, { deed })
            if pin then self.explorePins[#self.explorePins + 1] = pin end
        end
    end
    local groups, bySpot = {}, {}
    for _, area in ipairs(slayer) do
        -- Several maps and deeds may reference the same physical waypoint.
        local key = tostring(area.lon) .. ":" .. tostring(area.lat)
        local group = bySpot[key]
        if not group then
            group = { area = area, key = key, deeds = {}, deedKeys = {} }
            bySpot[key] = group
            groups[#groups + 1] = group
        end
        for _, deed in ipairs(Routes.SlayerDeeds(area)) do
            if localSlayer[deed.id] and not group.deedKeys[deed.id] then
                group.deedKeys[deed.id] = Routes.SlayerSpotKey(area)
                group.deeds[#group.deeds + 1] = deed
            end
        end
    end
    for _, group in ipairs(groups) do
        if #group.deeds > 0 then
            local place = Routes.SlayerLocation(group.area) or DeedsNavigator.Loc.Format(group.area.lon, group.area.lat)
            local pin = makePin(group.area, self.slayerPinLayer, "slayer", group.key, place, group.deeds)
            if pin then
                pin.deedKeys = group.deedKeys
                self.slayerPins[#self.slayerPins + 1] = pin
            end
        end
    end
end

function MapWindow:RefreshPins()
    local function refreshPin(pin)
        pin.pending = {}
        for _, deed in ipairs(pin.deeds) do
            if not self.app.IsDeedDone(deed.id) then pin.pending[#pin.pending + 1] = deed end
        end
        pin.visited = pin.exploration and self.app.IsPointDone(pin.point)
        local visible = #pin.pending > 0 and (self.showVisited or not pin.visited)
        if visible and pin.exploration then Skin.Texture(pin.marker, pinTexture("explore", false, pin.visited)) end
        pin.marker:SetVisible(visible)
        if not visible then
            self:ClearPinHover(pin)
        elseif self.hoverPoint == pin then
            self:ShowReferencePinTip(pin)
        end
    end
    for _, pin in ipairs(self.explorePins) do refreshPin(pin) end
    for _, pin in ipairs(self.slayerPins) do refreshPin(pin) end
end

function MapWindow:Square(size, color, x, y, mouse)
    local c = Turbine.UI.Control()
    c:SetParent(self.layer)
    c:SetSize(size, size)
    c:SetPosition(math.floor(x - size / 2), math.floor(y - size / 2))
    c:SetBackColor(color)
    c:SetMouseVisible(mouse or false)
    return c
end

-- Dots from (x1, y1) to (x2, y2), reusing controls from the pool
function MapWindow:Line(x1, y1, x2, y2, nextDot)
    local length = math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2)
    while nextDot < length do
        local t = nextDot / length
        self.dotCount = self.dotCount + 1
        local dot = self.dots[self.dotCount]
        if dot == nil then
            dot = self:Square(3, COLOR_TRAIL, 0, 0)
            self.dots[self.dotCount] = dot
        end
        dot:SetPosition(math.floor(x1 + (x2 - x1) * t - 1), math.floor(y1 + (y2 - y1) * t - 1))
        dot:SetVisible(true)
        nextDot = nextDot + TRAIL_SPACING
    end
    return nextDot - length
end

function MapWindow:Refresh(state, pos, posTime, deedProgress, path, overview)
    if overview then
        self:SetMap(overview.route, overview.map, overview)
        self.state, self.pos, self.posTime = nil, pos, posTime
        self.walkingPath = nil
        self.deedInfo:SetText("")
        self.caption = DeedsNavigator.L(overview.map and "mapOverviewLegend" or "mapOverviewMissing")
        self:SetAreasVisible(self.areasVisible)
        self:RefreshPins()
        self:UpdatePositionAge(true)
        if self.hoverPoint == nil then self.info:SetText(self.caption) end
        return
    end
    local current = state and state:Current()
    self:SetMap(state and state.route, state and state:MapOf(current or state.points[1]))
    self.state, self.pos, self.posTime = state, pos, posTime
    self:SetAreasVisible(self.areasVisible)
    self.walkingPath = path
    self.deedInfo:SetText(deedProgress or "")
    if state == nil or self.layer == nil then
        self.info:SetText(DeedsNavigator.L("noRouteSelected"))
        self:UpdatePositionAge(true)
        return
    end

    -- Each route point keeps its click behavior and preferred target style.
    for i, point in ipairs(state.route.points) do
        local marker = self.markers[i]
        local kind = point.spotRadius and "slayer" or point.isExploration and "explore"
        local x, y
        local done = state:IsDone(point)
        local visiblePoint = not self.app.IsDeedDone(point.deedId) and
            (self.showVisited or not done or point.spotRadius ~= nil)
        if visiblePoint and state:MapOf(point) == self.map then
            x, y = self:Project(point.lon, point.lat)
        end
        if marker == nil and x ~= nil then
            marker = kind and newPin(self.layer) or self:Square(11, COLOR_OPEN, x, y, true)
            marker.MouseEnter = function()
                if self.state == nil then return end
                self.hoverPoint = point
                -- Number in the walking order, which /pf neu may change
                local number = self.state:Number(point) or i
                local key = self.state:IsConfirmed(point) and "mapHoverConfirmed" or "mapHover"
                self.info:SetText(DeedsNavigator.L(key, number, point.name, point.deed))
                local deed = DeedsNavigator.Catalog.byId[point.deedId]
                self:ShowPinTip(marker, point.name, pinDeedLabel(deed, point.deed))
            end
            marker.MouseLeave = function()
                self:ClearPinHover(point)
            end
            marker.MouseClick = function(_, args)
                if args.Button == Turbine.UI.MouseButton.Left then
                    self.app.OnSelectPoint(point)
                elseif args.Button == Turbine.UI.MouseButton.Right then
                    self.app.OnTogglePoint(point)
                end
            end
            self.markers[i] = marker
        end
        if marker ~= nil then marker:SetVisible(x ~= nil) end
        if x == nil then self:ClearPinHover(point) end
        if marker ~= nil and x ~= nil then
            marker:SetZOrder(point == current and 3 or 2)
            if kind then
                placePin(marker, kind, x, y, point == current, done and kind == "explore")
            elseif point == current then
                marker:SetSize(15, 15)
                marker:SetPosition(math.floor(x - 7.5), math.floor(y - 7.5))
                marker:SetBackColor(COLOR_CURRENT)
            else
                local size = done and 9 or 11
                marker:SetSize(size, size)
                marker:SetPosition(math.floor(x - size / 2), math.floor(y - size / 2))
                marker:SetBackColor(done and COLOR_DONE or COLOR_OPEN)
            end
        end
    end
    self:UpdatePositionAge(true)

    if current == nil then
        self.caption = DeedsNavigator.L("mapFinished", state:DoneCount(), state:Total())
    else
        self.caption = DeedsNavigator.L("mapNext", current.name, state:DoneCount(), state:Total())
    end
    if self.hoverPoint == nil then self.info:SetText(self.caption) end
end

function MapWindow:UpdatePlayerPosition(pos, time, path)
    local previous = self.pos
    local moved = previous == nil or pos == nil or previous.region ~= pos.region or
        previous.lon ~= pos.lon or previous.lat ~= pos.lat
    self.pos, self.posTime = pos, time
    self.walkingPath = path
    self:UpdatePositionAge(moved)
end

function MapWindow:UpdatePositionAge(redraw)
    local Loc = DeedsNavigator.Loc
    local now = Turbine.Engine.GetGameTime()
    local age = self.posTime and math.max(0, now - self.posTime)
    local maxAge = Loc.PositionMaxAge(self.pos, self.app.PositionMaxAge())
    local stale = age == nil or age >= maxAge
    local key = self.pos and self.pos.approximate and "posMinimap" or
        self.pos and self.pos.source == "local" and "posLocal" or "posAge"
    if stale then key = "posStale" end
    local text = age and DeedsNavigator.L(key, math.floor(age)) or self.app.PositionStatus()
    self.positionInfo:SetText(text)
    local position = not stale and self.pos or nil
    local heading = Loc.HeadingAt(position, now, self.app.InvertHeading())
    if self.map ~= nil and self.layer ~= nil and (redraw or stale ~= self.positionStale or heading ~= self.positionHeading) then
        self:RefreshTrail(self.state, position, heading)
    end
    self.positionStale, self.positionHeading = stale, heading
end

function MapWindow:RefreshTrail(state, pos, heading)
    -- Trail: player -> current -> next open points
    self.dotCount = 0
    local path = {}
    local px, py
    if pos ~= nil and (self.mapRegion == nil or pos.region == self.mapRegion) then
        px, py = self:Project(pos.lon, pos.lat)
        if px ~= nil then
            table.insert(path, { px, py })
        end
    end
    if state then
        local points = pos and self.walkingPath and self.walkingPath.points or state:Upcoming(TRAIL_POINTS)
        local first = pos and self.walkingPath and 2 or 1
        for index = first, #points do
            local point = points[index]
            local x, y = self:Project(point.lon, point.lat)
            if x ~= nil then
                table.insert(path, { x, y })
            end
        end
    end
    local nextDot = TRAIL_SPACING
    for i = 1, #path - 1 do
        nextDot = self:Line(path[i][1], path[i][2], path[i + 1][1], path[i + 1][2], nextDot)
    end
    for i = self.dotCount + 1, #self.dots do
        self.dots[i]:SetVisible(false)
    end

    -- Player marker above everything else
    if px ~= nil then
        if self.player == nil then
            self.player = Turbine.UI.Control()
            self.player:SetParent(self.layer)
            self.player:SetSize(24, 24)
            self.player:SetBlendMode(Turbine.UI.BlendMode.AlphaBlend)
            self.player:SetMouseVisible(false)
        end
        self.player:SetPosition(math.floor(px - 12), math.floor(py - 12))
        self.player:SetZOrder(10)
        local texture = RESOURCES .. "JournalKit/shared/map-position.tga"
        if heading ~= nil then
            -- The map is north up, so show the absolute heading.
            local frame = DeedsNavigator.Loc.Frame(DeedsNavigator.Loc.ArrowRotation(0, heading))
            texture = RESOURCES .. "player_" .. frame .. ".tga"
        end
        Skin.Texture(self.player, texture)
        self.player:SetVisible(true)
    elseif self.player ~= nil then
        self.player:SetVisible(false)
    end
end

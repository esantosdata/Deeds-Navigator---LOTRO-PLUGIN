-- Floating guidance for the current route target.

DeedsNavigator = DeedsNavigator or {}

local ArrowWindow = {}
DeedsNavigator.ArrowWindow = ArrowWindow

local Theme = DeedsNavigator.Theme
local Skin = DeedsNavigator.JournalSkin
local L = DeedsNavigator.L
local Font = Turbine.UI.Lotro.Font
local Loc = DeedsNavigator.Loc
local Shared = "DeedsNavigator/Route/Resources/JournalKit/shared/"
local WIDTH, HEIGHT = 312, 225
local COMPASS_EN = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
local COMPASS_PT = { "N", "NE", "L", "SE", "S", "SO", "O", "NO" }
local Book = Font.BookAntiqua12 or Font.Verdana10
local Body = Font.BookAntiqua14 or Font.Verdana12
local Heading = Font.BookAntiqua18 or Font.Verdana14

ArrowWindow.DEFAULT_STALE_SECONDS = 15
ArrowWindow.MakeDraggable = Skin.Drag

local function label(parent, x, y, w, h, font, color)
    local control = Turbine.UI.Label()
    control:SetParent(parent)
    control:SetPosition(x, y)
    control:SetSize(w, h)
    control:SetFont(font)
    control:SetForeColor(color or Theme.ink)
    control:SetTextAlignment(Turbine.UI.ContentAlignment.MiddleCenter)
    control:SetMouseVisible(false)
    return control
end

function ArrowWindow.CreateLauncher(right, top, onToggle, onMoved)
    local size = 30
    local display = Turbine.UI.Display
    local window = Turbine.UI.Window()
    window:SetText(L("routeGuideTitle"))
    window:SetSize(size, size)
    window:SetMouseVisible(true)

    function window:Reposition()
        local x = math.max(0, math.min(display.GetWidth() - right, display.GetWidth() - size))
        local y = math.max(0, math.min(top, display.GetHeight() - size))
        self:SetPosition(x, y)
    end

    local icon = Skin.LauncherButton(window, onToggle)
    Skin.Drag(window, icon, function(x, y)
        right, top = display.GetWidth() - x, y
        window:Reposition()
        x, y = window:GetPosition()
        right, top = display.GetWidth() - x, y
        onMoved(right, top)
    end, Turbine.UI.MouseButton.Right)
    window:Reposition()
    return window
end

function ArrowWindow.Create(app, x, y)
    local self = setmetatable({}, { __index = ArrowWindow })
    local window = Skin.Window(WIDTH, HEIGHT, x, y, L("routeGuideTitle"), 252, app.OnMoved)
    self.window = window
    self.radius = app.Radius
    self.positionStatus = app.PositionStatus
    window.VisibleChanged = function()
        local visible = window:IsVisible()
        window:SetWantsUpdates(visible)
        if not visible then app.OnClosed() end
    end

    Skin.Panel(window, 8, 53, WIDTH - 16, 142, "paper")
    self.routeLabel = label(window, 16, 33, WIDTH - 32, 17, Book, Skin.Cream)

    self.dial = Skin.SharedArt(window, 18, 65, 76, 76, "dial")
    self.dial:SetMouseVisible(true)
    self.dial.MouseClick = function(_, args)
        if args.Button == Turbine.UI.MouseButton.Left then app.OnRefreshPosition() end
    end
    self.arrow = Skin.SharedArt(window, 24, 71, 64, 64, "needle00")
    self.arrow:SetVisible(false)
    self.modeLabel = label(window, 14, 143, 84, 27, Book, Theme.secondary)
    self.modeLabel:SetMultiline(true)

    self.nameLabel = label(window, 102, 61, 194, 41, Heading)
    self.nameLabel:SetMultiline(true)
    self.deedLabel = label(window, 102, 101, 194, 26, Book, Theme.secondary)
    self.deedLabel:SetMultiline(true)
    self.distLabel = label(window, 102, 128, 194, 21, Body)
    self.turnLabel = label(window, 102, 150, 194, 19, Body, Theme.running)
    self.ageLabel = label(window, 55, 171, 202, 22, Book, Theme.secondary)
    self.ageLabel:SetMultiline(true)

    self.previous = Skin.PageButton(window, 17, 171, true, app.OnBack)
    self.next = Skin.PageButton(window, WIDTH - 53, 171, false, app.OnSkip)
    Skin.SharedButton(window, 18, 198, 66, L("routesButton"), app.OnToggleRoutes)
    Skin.SharedButton(window, 88, 198, 66, L("summaryButton"), app.OnToggleSummary)
    Skin.SharedButton(window, 158, 198, 66, L("map"), app.OnToggleMap)
    Skin.SharedButton(window, 228, 198, 66, L("optionsButton"), app.OnToggleSettings)

    local lastTick = 0
    window.Update = function()
        local now = Turbine.Engine.GetGameTime()
        if now - lastTick >= 0.25 then
            lastTick = now
            self:UpdateAge()
        end
    end
    return self
end

function ArrowWindow:SetVisible(visible)
    self.window:SetVisible(visible)
    if visible then self.window:Activate() end
end

function ArrowWindow:IsVisible()
    return self.window:IsVisible()
end

function ArrowWindow:SetRotation(rotation)
    local frame = Loc.Frame(rotation)
    if self.frame == frame then return end
    self.frame = frame
    Skin.Texture(self.arrow, Shared .. "needle" .. frame .. ".tga")
end

local function turnKey(rotation)
    local relative = (-rotation + 180) % 360 - 180
    if math.abs(relative) <= 15 then return "guideAhead" end
    if math.abs(relative) >= 160 then return "guideBack" end
    return relative < 0 and "guideLeft" or "guideRight"
end

function ArrowWindow:UpdateAge()
    local now = Turbine.Engine.GetGameTime()
    local age = self.posTime and math.max(0, now - self.posTime)
    local maxAge = Loc.PositionMaxAge(self.pos, self.staleSeconds or ArrowWindow.DEFAULT_STALE_SECONDS)
    self.stale = age == nil or age >= maxAge
    local key = self.approximate and "posMinimap" or self.pos and self.pos.source == "local" and "posLocal" or "posAge"
    if self.stale then key = "posStale" end
    self.ageLabel:SetText(age and L(key, math.floor(age)) or self.positionStatus())

    local distance = self.distText or ""
    if self.measured and self.stale and not self.approximate then distance = "~ " .. distance end
    self.distLabel:SetText(distance)
    local hasBearing = self.bearing ~= nil
    self.arrow:SetVisible(hasBearing)
    if hasBearing then
        self.arrow:SetOpacity(self.stale and 0.42 or 1)
        local heading = Loc.HeadingAt(self.pos, now, self.flip)
        local rotation = Loc.ArrowRotation(heading, self.bearing)
        self:SetRotation(rotation)
        local mode = L(heading ~= nil and "guideFacing" or "guideNorth")
        if self.stale then
            mode = L("guideLastBearing") .. (heading == nil and ("\n" .. L("guideNorth")) or "")
        end
        self.modeLabel:SetText(mode)
        self.turnLabel:SetText(not self.stale and heading ~= nil and L(turnKey(rotation)) or "")
    else
        self.modeLabel:SetText("")
        self.turnLabel:SetText("")
    end
end

function ArrowWindow:Refresh(state, pos, posTime, flip, deedProgress, trackingHeader, path)
    self.pos, self.posTime, self.flip = pos, posTime, flip
    self.approximate = pos and pos.approximate
    self.bearing, self.measured = nil, false

    local paging = state ~= nil and state:Total() > 1
    self.previous:SetVisible(paging)
    self.next:SetVisible(paging)
    if state == nil then
        self.arrivalKey, self.arrived = nil, false
        self.routeLabel:SetText(trackingHeader or "")
        self.nameLabel:SetText(L("noRoute"))
        self.deedLabel:SetText(L("noRouteHint"))
        self.distText = ""
        self:UpdateAge()
        return
    end

    local title = trackingHeader or deedProgress or
        state.route.name .. "  " .. L("trackedStops", state:DoneCount(), state:Total())
    self.routeLabel:SetText(Skin.Ellipsis(title, 44))
    local point = state:Current()
    if point == nil then
        self.arrivalKey, self.arrived = nil, false
        self.nameLabel:SetText(L("routeFinished"))
        self.deedLabel:SetText("")
        self.distText = ""
    else
        local arrivalKey = point.focusKey or point.key
        if self.arrivalKey ~= arrivalKey then
            self.arrivalKey, self.arrived = arrivalKey, false
        end
        self.nameLabel:SetText(point.name)
        self.deedLabel:SetText(point.deed)
        if pos == nil then
            self.distText = Loc.Format(point.lon, point.lat)
        elseif state.route.region ~= nil and pos.region ~= state.route.region then
            self.distText = L("otherRegion")
            self.arrived = false
        else
            local direct = Loc.Distance(pos.lon, pos.lat, point.lon, point.lat)
            local radius = math.min(self.radius(), point.spotRadius or math.huge)
            local arrivalLimit = radius + (self.arrived and pos.approximate and 10 or 0)
            self.arrived = direct <= arrivalLimit
            if self.arrived then
                self.distText = L(point.spotRadius and "atHuntingSpot" or "atRoutePoint")
            else
                if point.spotRadius and direct <= point.spotRadius then path = nil end
                local destination = path and path.waypoint or point
                self.bearing = Loc.Bearing(pos.lon, pos.lat, destination.lon, destination.lat)
                local meters = path and path.distance or direct
                local compass = DeedsNavigator.Lang == "ptbr" and COMPASS_PT or COMPASS_EN
                local direction = compass[math.floor((self.bearing + 22.5) / 45) % #compass + 1]
                local distance = L(path and "guideRoadDistance" or "guideDistance", math.floor(meters + 0.5), direction)
                self.distText = (self.approximate and "~ " or "") .. distance
                self.measured = true
            end
        end
    end
    self:UpdateAge()
end


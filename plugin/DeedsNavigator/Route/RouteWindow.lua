-- DeedsNavigator.RouteWindow: Routen suchen und waehlen, mit Fortschritt.
-- "Nur hier" zeigt die Routen an der letzten Position (wie /pf hier).

DeedsNavigator = DeedsNavigator or {}

local RouteWindow = {}
DeedsNavigator.RouteWindow = RouteWindow

local Theme = DeedsNavigator.Theme
local Skin = DeedsNavigator.JournalSkin
local Font = Turbine.UI.Lotro.Font
local WIDTH = 398
local HEIGHT = 452
local MARGIN_X = 22
local MARGIN_TOP = 49
local ROW_HEIGHT = 24
local SCROLL_WIDTH = 10
-- The window's bottom corner ornaments cover text at the left edge
local CORNER = 28

-- app: { Find(text, hereOnly) -> routes, Progress(route) -> done, total,
--        OpenLP(route) -> open LOTRO points, OnSelect(route), OnMoved(x, y),
--        OnClosed() }
function RouteWindow.Create(app, x, y)
    local self = setmetatable({}, { __index = RouteWindow })
    self.app = app

    local window = Skin.Window(WIDTH, HEIGHT, x, y, DeedsNavigator.L("routesTitle"), 320, app.OnMoved)
    window.VisibleChanged = function()
        if window:IsVisible() then
            self:Fill()
        else
            app.OnClosed()
        end
    end
    self.window = window

    Skin.Panel(window, 8, 35, WIDTH - 16, HEIGHT - 43, "paper")
    Skin.DrawRule(window, MARGIN_X, MARGIN_TOP + 24, WIDTH - 2 * MARGIN_X)

    local search = Turbine.UI.Lotro.TextBox()
    search:SetParent(window)
    search:SetPosition(MARGIN_X, MARGIN_TOP)
    search:SetSize(WIDTH - 2 * MARGIN_X - 110, 20)
    search:SetFont(Turbine.UI.Lotro.Font.Verdana14)
    search:SetMultiline(false)
    search.TextChanged = function()
        self:Fill()
    end
    self.search = search

    self.here = Skin.SharedCheck(window, WIDTH - MARGIN_X - 104, MARGIN_TOP, 104, 20,
        DeedsNavigator.L("hereOnly"), function() self:Fill() end)

    self.status = Turbine.UI.Label()
    self.status:SetParent(window)
    self.status:SetPosition(CORNER, HEIGHT - 26)
    self.status:SetSize(WIDTH - 2 * CORNER, 16)
    self.status:SetFont(Font.BookAntiqua12 or Font.Verdana10)
    self.status:SetForeColor(Theme.secondary)

    local top = MARGIN_TOP + 33
    local listHeight = HEIGHT - top - 32
    local list = Turbine.UI.ListBox()
    list:SetParent(window)
    list:SetPosition(MARGIN_X, top)
    list:SetSize(WIDTH - 2 * MARGIN_X - SCROLL_WIDTH - 2, listHeight)
    self.list = list

    local scroll = Turbine.UI.Lotro.ScrollBar()
    scroll:SetParent(window)
    scroll:SetOrientation(Turbine.UI.Orientation.Vertical)
    scroll:SetPosition(WIDTH - MARGIN_X - SCROLL_WIDTH, top)
    scroll:SetSize(SCROLL_WIDTH, listHeight)
    list:SetVerticalScrollBar(scroll)

    return self
end

function RouteWindow:SetVisible(visible)
    self.window:SetVisible(visible)
end

function RouteWindow:IsVisible()
    return self.window:IsVisible()
end

function RouteWindow:Row(route, index)
    local done, total = self.app.Progress(route)
    local selected = route == self.active
    local row = Turbine.UI.Label()
    row:SetSize(self.list:GetWidth(), ROW_HEIGHT)
    row:SetFont(Font.BookAntiqua14 or Font.Verdana12)
    row:SetForeColor(done == total and Theme.secondary or Theme.ink)
    Skin.SharedRow(row, index, selected)
    row:SetTextAlignment(Turbine.UI.ContentAlignment.MiddleLeft)
    local text = string.format(" %s  (%d/%d)", route.name, done, total)
    local lp = self.app.OpenLP(route)
    if lp > 0 then
        text = text .. "  " .. DeedsNavigator.L("routeLP", lp)
    end
    row:SetText(text)
    row.MouseEnter = function()
        Skin.SharedRow(row, index, true)
    end
    row.MouseLeave = function()
        Skin.SharedRow(row, index, selected)
    end
    row.MouseClick = function()
        self.app.OnSelect(route)
    end
    self.list:AddItem(row)
end

-- Rebuilds the list from the search text and the "here" filter
function RouteWindow:Fill()
    if not self:IsVisible() then
        return
    end
    self.list:ClearItems()
    local routes, problem = self.app.Find(self.search:GetText(), self.here:IsChecked())
    for i, route in ipairs(routes) do
        self:Row(route, i)
    end
    self.status:SetText(problem or DeedsNavigator.L("routesCount", #routes))
end

-- active: the selected route, highlighted. done: its done count, the
-- progress shown changes with it
function RouteWindow:Refresh(active, done)
    if active ~= self.active or done ~= self.done then
        self.active, self.done = active, done
        self:Fill()
    end
end

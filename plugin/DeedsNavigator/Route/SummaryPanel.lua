-- Progress for the route and the deeds in the current catalog location.

DeedsNavigator = DeedsNavigator or {}

local SummaryPanel = {}
SummaryPanel.__index = SummaryPanel
DeedsNavigator.SummaryPanel = SummaryPanel

local L = DeedsNavigator.L
local Font = Turbine.UI.Lotro.Font
local Alignment = Turbine.UI.ContentAlignment
local Theme = DeedsNavigator.Theme
local Skin = DeedsNavigator.JournalSkin
local PADDING = 13
local ROW_HEIGHT = 38
local ROWS_TOP = 222
local STATUS_WIDTH = 101
local COUNTER_WIDTH = 62
local Book = Font.BookAntiqua16 or Font.Verdana14
local StatusFont = Font.BookAntiqua14 or Font.Verdana12
local Heading = Font.BookAntiqua20 or Book
local Shared = "DeedsNavigator/Route/Resources/JournalKit/shared/"
local STATUSES = { "all", "open", "running", "done", "unknown" }
SummaryPanel.WIDTH = 344

local function name(deed)
    if DeedsNavigator.Lang == "ptbr" and deed.namePt ~= nil and deed.namePt ~= "" then
        return deed.namePt
    end
    return deed.name
end

local function label(parent, left, top, width, height, font)
    local control = Turbine.UI.Label()
    control:SetParent(parent)
    control:SetPosition(left, top)
    control:SetSize(width, height)
    control:SetTextAlignment(Alignment.MiddleLeft)
    control:SetFont(font)
    control:SetForeColor(Theme.ink)
    control:SetMouseVisible(false)
    return control
end

function SummaryPanel.Create(parent, height, app)
    local self = setmetatable({
        app = app, kind = "ALL", statusFilter = "all", page = 1, rows = {}, filtered = {},
    }, SummaryPanel)
    local width = SummaryPanel.WIDTH
    local root = Turbine.UI.Control()
    root:SetParent(parent)
    root:SetSize(width, height)
    root:SetZOrder(5)
    self.root = root

    local textWidth = width - 2 * PADDING
    Skin.Panel(root, 0, 0, width, height, "paper")
    Skin.DrawRule(root, PADDING, 155, textWidth)

    self.activeName = label(root, PADDING, 12, textWidth, 48, Heading)
    self.activeName:SetMultiline(true)
    self.progress = label(root, PADDING, 61, textWidth, 25, Heading)
    self.progressBar = Theme.ProgressBar(root, PADDING, 89, textWidth, Turbine.UI.Color(1, .15, .31, .62))
    self.hint = label(root, PADDING, 100, textWidth, 54, Book)
    self.hint:SetMultiline(true)
    self.hint:SetTextAlignment(Alignment.TopLeft)
    self.hint:SetForeColor(Theme.secondary)
    self.location = label(root, PADDING, 162, textWidth, 26, Heading)
    self.typeButton = Skin.SharedDropdown(root, PADDING, 193, 144, function() self:ShowTypes() end)
    self.statusButton = Skin.SharedDropdown(root, width - PADDING - 144, 193, 144, function()
        self:ShowFilterMenu(STATUSES, "statusFilter", app.StatusFilterLabel)
    end)
    self.typeButton.caption:SetFont(StatusFont)
    self.statusButton.caption:SetFont(StatusFont)

    local footer = height - 33
    local rows = math.max(1, math.floor((footer - ROWS_TOP - 3) / ROW_HEIGHT))
    for i = 1, rows do
        local background = Skin.SharedArt(root, PADDING, ROWS_TOP + (i - 1) * ROW_HEIGHT,
            textWidth, ROW_HEIGHT, "summary-row")
        local title = label(background, 13, 0, textWidth - STATUS_WIDTH - 27, ROW_HEIGHT, Book)
        title:SetMultiline(true)
        local status = label(background, textWidth - STATUS_WIDTH - 9, 0, STATUS_WIDTH, ROW_HEIGHT, StatusFont)
        status:SetTextAlignment(Alignment.MiddleRight or Alignment.MiddleCenter)
        self.rows[i] = { background = background, title = title, status = status }
    end
    self.empty = label(root, PADDING, ROWS_TOP, textWidth, ROW_HEIGHT, Book)
    self.empty:SetText(L("catalogNoResults"))
    self.previous = Skin.PageButton(root, PADDING, footer, true, function()
        self.page = self.page - 1
        self:DrawRows()
    end)
    self.pageText = label(root, PADDING + 45, footer, textWidth - 90, 22, Book)
    self.pageText:SetTextAlignment(Alignment.MiddleCenter)
    self.next = Skin.PageButton(root, width - PADDING - 36, footer, false, function()
        self.page = self.page + 1
        self:DrawRows()
    end)
    return self
end

function SummaryPanel:SetHint(text)
    self.hint:SetText(text or "")
end

function SummaryPanel:Filter()
    self.filtered = {}
    for _, deed in ipairs(self.scope or {}) do
        if self.kind == "ALL" or self.kind == deed.type then
            local status = self.statusFilter ~= "all" and self.app.Status(deed)
            if self.statusFilter == "all" or status == self.statusFilter or
                (self.statusFilter == "open" and status == "running") then
                self.filtered[#self.filtered + 1] = deed
            end
        end
    end
    self:DrawRows()
end

function SummaryPanel:ShowTypes()
    local kinds = {}
    for _, deed in ipairs(self.scope or {}) do kinds[deed.type] = true end
    local available = {}
    for key in pairs(kinds) do available[#available + 1] = key end
    table.sort(available, function(a, b) return self.app.TypeLabel(a) < self.app.TypeLabel(b) end)
    table.insert(available, 1, "ALL")
    self:ShowFilterMenu(available, "kind", self.app.TypeLabel)
end

function SummaryPanel:ShowFilterMenu(values, field, caption)
    local menu = Turbine.UI.ContextMenu()
    for _, value in ipairs(values) do
        local key = value
        local item = Turbine.UI.MenuItem(caption(key))
        item:SetChecked(self[field] == key)
        item.Click = function()
            self[field], self.page = key, 1
            self:Filter()
        end
        menu:GetItems():Add(item)
    end
    self.menu = menu
    menu:ShowMenu()
end

function SummaryPanel:DrawRows()
    local pages = math.max(1, math.ceil(#self.filtered / #self.rows))
    self.page = math.max(1, math.min(self.page, pages))
    local first = (self.page - 1) * #self.rows
    for i, row in ipairs(self.rows) do
        local deed = self.filtered[first + i]
        row.background:SetVisible(deed ~= nil)
        if deed ~= nil then
            local status, count = self.app.Status(deed)
            if type(count) ~= "string" or not count:match("^%d+/%d+$") then count = nil end
            local selected = self.active and self.active.id == deed.id
            local reserved = count and COUNTER_WIDTH or STATUS_WIDTH
            local width = row.background:GetWidth()
            row.title:SetSize(width - reserved - 27, ROW_HEIGHT)
            row.status:SetPosition(width - reserved - 9, 0)
            row.status:SetSize(reserved, ROW_HEIGHT)
            Skin.Texture(row.background, Shared .. (selected and "summary-row-active.tga" or "summary-row.tga"))
            row.title:SetText(Skin.Ellipsis(name(deed), math.floor(row.title:GetWidth() / 8) * 2 - 3))
            row.status:SetText(count or self.app.StatusLabel(status))
            row.status:SetForeColor(Theme.StatusColor(status))
        end
    end
    self.empty:SetVisible(#self.filtered == 0)
    local kind = self.kind == "ALL" and L("catalogTypeLabel") or self.app.TypeLabel(self.kind)
    local status = self.statusFilter == "all" and L("summaryStatusFilter") or self.app.StatusFilterLabel(self.statusFilter)
    self.typeButton.caption:SetText(kind)
    self.statusButton.caption:SetText(status)
    Skin.Enable(self.previous, self.page > 1)
    Skin.Enable(self.next, self.page < pages)
    self.pageText:SetText(L("catalogPage", self.page, pages))
end

function SummaryPanel:Refresh(activeDeed, location, deeds)
    self.active = activeDeed
    local title = activeDeed and name(activeDeed) or L("summaryNoActiveDeed")
    self.activeName:SetText(Skin.Ellipsis(title, math.floor(self.activeName:GetWidth() / 10) * 2 - 3))
    local progress, status, confirmed = "", "unknown", false
    if activeDeed ~= nil then progress, status, confirmed = self.app.Progress(activeDeed) end
    self.progress:SetText(progress)
    self.progress:SetForeColor(Theme.StatusColor(status))
    Theme.SetProgress(self.progressBar, progress, confirmed)
    self.location:SetText(location)
    if self.scope ~= deeds then
        self.scope, self.kind, self.statusFilter, self.page = deeds, "ALL", "all", 1
        self:Filter()
    elseif self.statusFilter ~= "all" then
        self:Filter()
    else
        self:DrawRows()
    end
end


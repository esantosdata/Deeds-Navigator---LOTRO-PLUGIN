-- Browse deeds by region and locality, with progress and map actions together.

DeedsNavigator = DeedsNavigator or {}

local CatalogWindow = {}
CatalogWindow.__index = CatalogWindow
DeedsNavigator.CatalogWindow = CatalogWindow

local L = DeedsNavigator.L
local Routes = DeedsNavigator.Routes
local Data = DeedsNavigator.Catalog
local FONT = Turbine.UI.Lotro.Font
local ALIGN = Turbine.UI.ContentAlignment
local Theme = DeedsNavigator.Theme
local TEXT = Theme.ink
local HINT = Theme.secondary

local Color = Turbine.UI.Color
local Skin = DeedsNavigator.JournalSkin
local SELECTED_INK = Color(1, 0.47, 0.22, 0.11)
local PROGRESS_FILL = Color(1, 0.15, 0.31, 0.62)
local TAB_FONT = FONT.BookAntiqua12 or FONT.Verdana12
local META_FONT = FONT.BookAntiqua14 or FONT.Verdana12
local BUTTON_FONT = FONT.TrajanPro14 or META_FONT
local FIELD_FONT = FONT.BookAntiqua16 or FONT.Verdana14
local ROW_FONT = FONT.BookAntiqua18 or FIELD_FONT
local SECTION_FONT = FONT.BookAntiquaBold18 or FIELD_FONT
local HEADING_FONT = FONT.BookAntiqua20 or Theme.titleFont
local TITLE_FONT = FONT.BookAntiqua24 or FONT.BookAntiqua22 or HEADING_FONT
local FRAME_TITLE_FONT = FONT.TrajanPro20 or TITLE_FONT
local ICONS = "DeedsNavigator/Route/Resources/Journal/"
local ICON_SIZE = 24
local DEED_ICONS = {
    EXPLORER = "exploration", LORE = "lore", REPUTATION = "reputation",
}

local ROWS = Skin.Layout.rows
local REGIONS_PER_PAGE = Skin.Layout.regions
local AREAS_PER_PAGE = Skin.Layout.areas - 1
local REGION_ORDER = {
    ["*"] = 0, Eriador = 1, Rhovanion = 2, Rohan = 3, Gondor = 4,
    Mordor = 5, Haradwaith = 6, ["Rhûn"] = 7, ["Tales of Yore"] = 8,
    ["@instances"] = 90, ["@other"] = 91,
}
local TYPE_ORDER = { "ALL", "EXPLORER", "LORE", "SLAYER", "REPUTATION", "CLASS", "RACE", "EVENT" }
local STATUS_ORDER = { "all", "open", "running", "done", "unknown" }

local function label(parent, x, y, w, h, text, font, color)
    local control = Turbine.UI.Label()
    control:SetParent(parent)
    control:SetPosition(x, y)
    control:SetSize(w, h)
    control:SetFont(font or FONT.Verdana12)
    control:SetForeColor(color or TEXT)
    control:SetTextAlignment(ALIGN.MiddleLeft)
    control:SetText(text or "")
    return control
end

local function makeIcon(parent, x, y)
    local icon = Theme.Block(parent, x, y, ICON_SIZE, ICON_SIZE)
    icon:SetBlendMode(Turbine.UI.BlendMode.AlphaBlend)
    return icon
end

local function setIcon(icon, name)
    Skin.Texture(icon, ICONS .. name .. ".tga")
end

local function setDeedIcon(icon, layout, deed, status)
    if deed.type == "SLAYER" then
        Skin.Texture(icon, Skin.Path(layout, "detailIcon", status == "done" and "-complete" or ""))
    else
        setIcon(icon, DEED_ICONS[deed.type] or "deed")
    end
end

local function makeRow(parent, layout, index)
    local bounds = layout.row
    local width, height = bounds[3], bounds[4]
    local root = Skin.Picture(parent, layout, "row", 0, (index - 1) * bounds[5])
    root:SetMouseVisible(true)
    local icon = makeIcon(root, 10, math.floor((height - ICON_SIZE) / 2))
    local title = label(root, 40, 0, width - 124, height, "", ROW_FONT)
    title:SetMultiline(true)
    title:SetMouseVisible(false)
    local status = label(root, width - 81, 0, 73, height, "", META_FONT)
    status:SetMultiline(true)
    status:SetTextAlignment(ALIGN.MiddleRight or ALIGN.MiddleCenter)
    status:SetMouseVisible(false)
    return { root = root, icon = icon, title = title, status = status }
end

local function rowTitle(text, width)
    local _, length = text:gsub("[^\128-\191]", "")
    if length * 9 <= width then return text, ROW_FONT end
    if length <= math.floor(width / 8) * 2 - 2 then return text, FIELD_FONT end

    local limit = math.floor(width / 7) * 2 - 3
    if length <= limit then return text, META_FONT end
    local count = 0
    for position in text:gmatch("()[^\128-\191]") do
        count = count + 1
        if count == limit then
            local prefix = text:sub(1, position - 1)
            return (prefix:match("^(.*)%s+%S*$") or prefix) .. "...", META_FONT
        end
    end
    return text, META_FONT
end

local function styleRow(row, selected)
    Skin.State(row.root, selected and "-active" or "")
    row.title:SetForeColor(selected and SELECTED_INK or Theme.ink)
end

local function makeReward(parent, layout, slot, field, caption, art)
    local root = Skin.Picture(parent, layout, slot)
    local width, height = layout[slot][3], layout[slot][4]
    setIcon(makeIcon(root, 5, 4), art)
    return {
        root = root, field = field, caption = caption,
        label = label(root, 34, 0, width - 43, height, "", FIELD_FONT),
    }
end

local function choose(control, onClick)
    control.MouseClick = function(_, args)
        if args.Button == Turbine.UI.MouseButton.Left then onClick() end
    end
end

local function deedName(record)
    if DeedsNavigator.Lang == "ptbr" and record.namePt ~= nil and record.namePt ~= "" then
        return record.namePt
    end
    return record.name or record.id
end

local function regionOf(deed)
    if deed.region ~= nil and deed.region ~= "" then return deed.region end
    if deed.section == "instances" then return "@instances" end
    return "@other"
end

local function regionName(key)
    if key == "*" then return L("catalogAllRegions") end
    if key == "@instances" then return L("catalogInstances") end
    if key == "@other" then return L("catalogOther") end
    return Routes.LocationName(key)
end

local function numericProgress(progress)
    if type(progress) ~= "string" then return nil end
    return progress:match("^%d+/%d+$") or progress:match("^%d+$")
end

local MARK = { done = "[x] ", running = "[~] ", open = "[ ] ", unknown = "[?] " }

function CatalogWindow.Create(app, x, y)
    local self = setmetatable({
        app = app, region = "*", area = "*", page = 1,
        regionPage = 1, areaPage = 1, type = "ALL", status = "all",
        routesOnly = false, rows = {}, regionTabs = {}, areaTabs = {},
    }, CatalogWindow)
    local screenWidth, screenHeight = Turbine.UI.Display.GetWidth(), Turbine.UI.Display.GetHeight()
    local layout = Skin.Fit(screenWidth)
    self.layout = layout
    local width, height = layout.width, Skin.Layout.height
    local regionFont = width == 940 and (FONT.TrajanPro13 or META_FONT) or TAB_FONT
    local actionFont = width == 940 and (FONT.TrajanPro16 or ROW_FONT) or FIELD_FONT

    local window = Turbine.UI.Window()
    window:SetText(L("catalogTitle"))
    window:SetSize(width, height)
    window:SetPosition(math.max(0, math.min(x, screenWidth - width)), math.max(0, math.min(y, screenHeight - height)))
    window:SetVisible(false)
    window.VisibleChanged = function()
        if window:IsVisible() then app.OnOpened(self.keepScopeOnOpen) else app.OnClosed() end
    end
    self.window = window

    Skin.Picture(window, layout, "background")
    local titleText = L("catalogTitle")
    local frameFont = #titleText > 29 and (FONT.TrajanPro18 or HEADING_FONT) or FRAME_TITLE_FONT
    local title = Skin.Label(window, layout, "title", titleText, frameFont, Skin.Gold)
    title:SetTextAlignment(ALIGN.MiddleCenter)
    title:SetMouseVisible(true)
    DeedsNavigator.ArrowWindow.MakeDraggable(window, title, app.OnMoved)
    self.close = Skin.Button(window, layout, "close", "", BUTTON_FONT, function() window:SetVisible(false) end)

    Skin.Label(window, layout, "credit", "Hyperz", FONT.Verdana10, Skin.Gold)
    self.history = Skin.Label(window, layout, "history", "", FONT.Verdana10, Skin.Cream)
    self.history:SetTextAlignment(ALIGN.MiddleCenter)
    self.prevRegion = Skin.Button(window, layout, "regionPrev", "", BUTTON_FONT, function()
        self.regionPage = self.regionPage - 1
        self:RefreshRegions()
    end)
    self.nextRegion = Skin.Button(window, layout, "regionNext", "", BUTTON_FONT, function()
        self.regionPage = self.regionPage + 1
        self:RefreshRegions()
    end)
    for i = 1, REGIONS_PER_PAGE do
        self.regionTabs[i] = Skin.Tab(window, layout, "region", i, regionFont, Skin.Gold)
    end

    self.regionCaption = Skin.Label(window, layout, "regionCaption", "", width == 940 and HEADING_FONT or FIELD_FONT)
    self.resultsLabel = Skin.Label(window, layout, "results", "", META_FONT, HINT)
    self.resultsLabel:SetTextAlignment(ALIGN.MiddleRight or ALIGN.MiddleLeft)
    Skin.Picture(window, layout, "listRule")
    Skin.Label(window, layout, "searchLabel", L("catalogSearch"), META_FONT, HINT)
    self.search = Turbine.UI.Lotro.TextBox()
    local search = layout.search
    self.search:SetParent(window)
    self.search:SetPosition(search[1], search[2])
    self.search:SetSize(search[3], search[4])
    self.search:SetFont(FONT.Verdana14)
    self.search:SetText("")
    self.search:SetMultiline(false)
    self.search.TextChanged = function()
        self.page = 1
        self:RefreshRows()
        app.OnScopeChanged()
    end

    self.typeButton = Skin.Dropdown(window, layout, "type", META_FONT, function()
        self:ShowFilterMenu(TYPE_ORDER, "type", app.TypeLabel)
    end)
    self.statusButton = Skin.Dropdown(window, layout, "status", META_FONT, function()
        self:ShowFilterMenu(STATUS_ORDER, "status", app.StatusFilterLabel)
    end)
    self.routeBox = Skin.Checkbox(window, layout, L("catalogRoutesOnly"), function(checked)
        self:SetRoutesOnly(checked)
    end)

    local firstRow = layout.row
    self.emptyResults = label(window, firstRow[1], firstRow[2], firstRow[3], firstRow[4], L("catalogNoResults"), ROW_FONT, HINT)
    self.emptyResults:SetMultiline(true)
    for i = 1, ROWS do self.rows[i] = makeRow(window, layout, i) end
    self.scrollTrack = Skin.Picture(window, layout, "scrollTrack")
    self.scrollTrack:SetMouseVisible(true)
    self.scrollTrack.MouseClick = function(_, args)
        if args.Button == Turbine.UI.MouseButton.Left and self.pageCount > 1 then
            self:GoToPage(math.floor((args.Y or 0) * self.pageCount / layout.scrollTrack[4]) + 1)
        end
    end
    self.scrollThumb = Skin.Picture(window, layout, "scrollThumb")

    self.first = Skin.Button(window, layout, "first", "", BUTTON_FONT, function() self:GoToPage(1) end)
    self.previous = Skin.Button(window, layout, "previous", "", BUTTON_FONT, function() self:GoToPage(self.page - 1) end)
    self.next = Skin.Button(window, layout, "next", "", BUTTON_FONT, function() self:GoToPage(self.page + 1) end)
    self.last = Skin.Button(window, layout, "last", "", BUTTON_FONT, function() self:GoToPage(self.pageCount) end)
    self.pageText = Skin.Label(window, layout, "page", "", META_FONT, HINT)
    self.pageText:SetTextAlignment(ALIGN.MiddleCenter)

    self.detailIcon = Skin.Picture(window, layout, "detailIcon")
    self.detailType = Skin.Label(window, layout, "detailType", "", META_FONT, HINT)
    self.detailName = Skin.Label(window, layout, "detailName", "", TITLE_FONT)
    self.detailName:SetMultiline(true)
    self.detailName:SetTextAlignment(ALIGN.TopLeft)
    self.detail = Skin.Label(window, layout, "detailLocation", "", FIELD_FONT, HINT)
    self.detail:SetMultiline(true)
    self.detail:SetTextAlignment(ALIGN.TopLeft)

    self.progressCard = Skin.Picture(window, layout, "progressCard")
    local progressWidth = layout.progressCard[3] - 24
    self.progressHeading = label(self.progressCard, 12, 6, progressWidth, 17, L("catalogProgressLabel"), META_FONT, HINT)
    self.detailProgress = label(self.progressCard, 12, 23, progressWidth, 21, "", SECTION_FONT)
    self.progressBar = Theme.ProgressBar(self.progressCard, 12, 47, progressWidth, PROGRESS_FILL)
    self.trackButton = Skin.Button(window, layout, "track", L("catalogTrack"), BUTTON_FONT, function()
        if self.selected ~= nil then app.OnTrack(self.selected) end
    end)
    self.countButton = Skin.SharedButton(window, layout.track[1] - 90, layout.track[2], 84, L("catalogCountButton"), function()
        local selected = self.selected
        if selected == nil then return end
        self.counterFor = selected.id
        self.counterPrompt:SetText(L("catalogCountPrompt", app.KillGoal(selected)))
        self.counterInput:SetText(app.ManualCount(selected) or "")
        self:RefreshDetail()
        self.counterInput:Focus()
    end)
    self.counterEditor = Turbine.UI.Control()
    self.counterEditor:SetParent(window)
    self.counterEditor:SetPosition(layout.progressCard[1] + 12, layout.progressCard[2] + 5)
    self.counterEditor:SetSize(progressWidth, 52)
    self.counterPrompt = label(self.counterEditor, 0, 0, progressWidth, 20, "", META_FONT, HINT)
    self.counterInput = Turbine.UI.Lotro.TextBox()
    self.counterInput:SetParent(self.counterEditor)
    self.counterInput:SetPosition(0, 23)
    self.counterInput:SetSize(71, 22)
    self.counterInput:SetFont(FONT.Verdana14)
    self.counterInput:SetMultiline(false)
    self.counterSave = Skin.SharedButton(self.counterEditor, 78, 23, 84, L("catalogCountSave"), function()
        local selected = self.selected
        if selected == nil or self.counterFor ~= selected.id then return end
        if not app.SetManualCount(selected, self.counterInput:GetText()) then
            self.counterPrompt:SetText(L("catalogCountInvalid", app.KillGoal(selected)))
            return
        end
        self.counterFor = nil
        self:RefreshDetail()
    end)
    self.counterCancel = Skin.SharedButton(self.counterEditor, 167, 23, 84, L("catalogCountCancel"), function()
        self.counterFor = nil
        self:RefreshDetail()
    end)

    self.rewardDecorations = {
        Skin.Picture(window, layout, "rewardIcon"),
        Skin.Label(window, layout, "rewardsHeading", L("catalogRewards"), SECTION_FONT),
        Skin.Picture(window, layout, "rewardRule"),
    }
    self.rewards = {
        makeReward(window, layout, "rewardPoints", "points", "rewardLP", "points"),
        makeReward(window, layout, "rewardVirtue", "virtueXp", "rewardVXP", "virtue"),
    }
    local linkedX, linkedY, linkedWidth, linkedHeight = unpack(layout.linked)
    self.linked = label(window, linkedX, linkedY, linkedWidth, 22, "", FONT.BookAntiquaBold16 or FIELD_FONT)
    self.linkedItems = Turbine.UI.ListBox()
    self.linkedItems:SetParent(window)
    self.linkedItems:SetPosition(linkedX, linkedY + 22)
    self.linkedItems:SetSize(linkedWidth - 15, linkedHeight - 22)
    self.linkedItems:SetMaxItemsPerLine(1)
    self.linkedScroll = Turbine.UI.Lotro.ScrollBar()
    self.linkedScroll:SetParent(window)
    self.linkedScroll:SetOrientation(Turbine.UI.Orientation.Vertical)
    self.linkedScroll:SetPosition(linkedX + linkedWidth - 11, linkedY + 22)
    self.linkedScroll:SetSize(10, linkedHeight - 22)
    self.linkedItems:SetVerticalScrollBar(self.linkedScroll)
    self.linkedListHeight = linkedHeight - 22
    self.navigateButton = Skin.Button(window, layout, "navigate", L("catalogNavigate"), actionFont, function()
        if self.selected ~= nil then app.OnNavigate(self.selected) end
    end)
    self.markButton = Skin.Button(window, layout, "mark", L("catalogMark"), actionFont, function()
        if self.selected ~= nil then app.OnToggleDone(self.selected) end
    end)
    self.detailHint = Skin.Label(window, layout, "detailHint", "", FONT.Verdana10, Skin.Cream)
    self.detailHint:SetMultiline(true)

    self.areaCaption = Skin.Label(window, layout, "areaCaption", "", SECTION_FONT, Skin.Cream)
    self.areaMap = Skin.Button(window, layout, "areaMap", L("catalogAreaMap"), BUTTON_FONT, function()
        if self.currentAreaRoute ~= nil then app.OnAreaMap(self.currentAreaRoute, self.region, self.area) end
    end)
    for i = 1, Skin.Layout.areas do
        self.areaTabs[i] = Skin.Tab(window, layout, "area", i, width == 940 and FIELD_FONT or META_FONT, Skin.Ink)
    end
    self.prevArea = Skin.Button(window, layout, "areaPrev", "", BUTTON_FONT, function()
        self.areaPage = self.areaPage - 1
        self:RefreshAreas()
    end)
    self.nextArea = Skin.Button(window, layout, "areaNext", "", BUTTON_FONT, function()
        self.areaPage = self.areaPage + 1
        self:RefreshAreas()
    end)

    self:Index()
    self:BuildAreas()
    self:Refresh()
    return self
end

function CatalogWindow:Index()
    local regions, seen, entries = { "*" }, {}, {}
    for _, deed in ipairs(Data.list) do
        local region = regionOf(deed)
        if not seen[region] then
            regions[#regions + 1] = region
            seen[region] = true
        end
        local locations = Routes.deedLocations[deed.id] or {}
        local search = {
            deed.name or "", deed.namePt or "", deed.region or "", deed.zone or "",
            Routes.LocationName(deed.zone) or "", deed.area or "", deed.category or "",
        }
        for location in pairs(locations) do
            search[#search + 1] = location
            search[#search + 1] = Routes.LocationName(location)
        end
        entries[#entries + 1] = {
            deed = deed, region = region,
            locations = locations,
            title = Routes.FoldText(deedName(deed)),
            search = Routes.FoldText(table.concat(search, " ")),
        }
    end
    table.sort(regions, function(a, b)
        local left, right = REGION_ORDER[a] or 89, REGION_ORDER[b] or 89
        if left ~= right then return left < right end
        return a < b
    end)
    table.sort(entries, function(a, b)
        if a.title ~= b.title then return a.title < b.title end
        return a.deed.id < b.deed.id
    end)
    self.regions, self.entries = regions, entries
end

function CatalogWindow:BuildAreas()
    local areas, types = {}, {}
    local function add(key, priority)
        if key == nil or key == "" then return end
        if types[key] == nil then areas[#areas + 1] = key end
        if types[key] == nil or priority < types[key] then types[key] = priority end
    end
    for _, entry in ipairs(self.entries) do
        if self.region == "*" or entry.region == self.region then
            add(entry.deed.zone, 1)
            add(entry.deed.area, 2)
            for key in pairs(entry.locations) do add(key, 2) end
        end
    end
    table.sort(areas, function(a, b)
        if types[a] ~= types[b] then return types[a] < types[b] end
        local left = Routes.FoldText(Routes.LocationName(a))
        local right = Routes.FoldText(Routes.LocationName(b))
        if left ~= right then return left < right end
        return a < b
    end)
    self.areas = areas
end

function CatalogWindow:SetVisible(visible, keepScope)
    self.keepScopeOnOpen = keepScope
    self.window:SetVisible(visible)
    if visible then self.window:Activate() end
end

function CatalogWindow:IsVisible()
    return self.window:IsVisible()
end

function CatalogWindow:ApplyLocation(region, area)
    local regionIndex
    for index, key in ipairs(self.regions) do
        if key == region then regionIndex = index break end
    end
    if regionIndex == nil then return end

    local previousRegion, previousArea = self.region, self.area
    if previousRegion ~= region then
        self.region = region
        self:BuildAreas()
    end
    self.regionPage = math.ceil(regionIndex / REGIONS_PER_PAGE)
    self.area, self.areaPage = "*", 1
    for index, key in ipairs(self.areas) do
        if key == area then
            self.area, self.areaPage = key, math.ceil(index / AREAS_PER_PAGE)
            break
        end
    end
    if previousRegion ~= self.region or previousArea ~= self.area then
        self.selected, self.page = nil, 1
        if self.search:GetText() ~= "" then self.search:SetText("") end
    end
    self:Refresh()
    self.app.OnScopeChanged()
end

function CatalogWindow:SetRoutesOnly(enabled)
    if self.routesOnly == enabled then return end
    self.routesOnly = enabled
    self.routeBox:SetChecked(enabled)
    self.page = 1
    self:RefreshRows()
end

function CatalogWindow:ShowFilterMenu(values, field, caption)
    local menu = Turbine.UI.ContextMenu()
    for _, value in ipairs(values) do
        local selected = value
        local item = Turbine.UI.MenuItem(caption(selected))
        item:SetChecked(self[field] == selected)
        item.Click = function()
            self[field] = selected
            self.page = 1
            self:RefreshRows()
        end
        menu:GetItems():Add(item)
    end
    self.filterMenu = menu
    menu:ShowMenu()
end

function CatalogWindow:RefreshRegions()
    local pages = math.max(1, math.ceil(#self.regions / REGIONS_PER_PAGE))
    self.regionPage = math.max(1, math.min(self.regionPage, pages))
    local first = (self.regionPage - 1) * REGIONS_PER_PAGE
    self.regionCaption:SetText(L("catalogRegions") .. "  ·  " .. regionName(self.region))
    self.prevRegion:SetVisible(pages > 1)
    self.nextRegion:SetVisible(pages > 1)
    Skin.Enable(self.prevRegion, self.regionPage > 1)
    Skin.Enable(self.nextRegion, self.regionPage < pages)
    for i, tab in ipairs(self.regionTabs) do
        local key = self.regions[first + i]
        tab:SetVisible(key ~= nil)
        if key ~= nil then
            local selected = key
            tab:SetText(regionName(selected))
            Skin.SelectTab(tab, selected == self.region)
            choose(tab, function()
                if selected == self.region then return end
                self.region, self.area = selected, "*"
                self.areaPage, self.page, self.selected = 1, 1, nil
                self:BuildAreas()
                self:Refresh()
                self.app.OnScopeChanged()
            end)
        end
    end
end

function CatalogWindow:RefreshAreas()
    local pages = math.max(1, math.ceil(#self.areas / AREAS_PER_PAGE))
    self.areaPage = math.max(1, math.min(self.areaPage, pages))
    local first = (self.areaPage - 1) * AREAS_PER_PAGE
    local name = self.area == "*" and L("catalogAllAreas") or Routes.LocationName(self.area)
    self.areaCaption:SetText(L("catalogAreas") .. "  ·  " .. name)
    self.prevArea:SetVisible(pages > 1)
    self.nextArea:SetVisible(pages > 1)
    Skin.Enable(self.prevArea, self.areaPage > 1)
    Skin.Enable(self.nextArea, self.areaPage < pages)
    self.currentAreaRoute = self.app.AreaRoute(self.region, self.area)
    Skin.Enable(self.areaMap, self.currentAreaRoute ~= nil)
    self.areaMap:SetText(L(self.area == "*" and "catalogRegionMap" or "catalogAreaMap"))
    for i, tab in ipairs(self.areaTabs) do
        local key = i == 1 and "*" or self.areas[first + i - 1]
        tab:SetVisible(key ~= nil)
        if key ~= nil then
            local selected = key
            local name = selected == "*" and L("catalogAllAreas") or Routes.LocationName(selected)
            local width = tab:GetWidth() - 12
            local font = META_FONT
            if #name * 6 > width * 2 then
                font = TAB_FONT
            elseif self.layout.width == 940 and #name * 8 <= width then
                font = FIELD_FONT
            end
            tab:SetFont(font)
            tab:SetText(name)
            Skin.SelectTab(tab, selected == self.area)
            choose(tab, function()
                if selected == self.area then return end
                self.area, self.page, self.selected = selected, 1, nil
                self:RefreshAreas()
                self:RefreshRows()
                self.app.OnScopeChanged()
            end)
        end
    end
end

local function matchesLocation(entry, region, area)
    local deed = entry.deed
    return (region == "*" or entry.region == region) and
        (area == "*" or deed.zone == area or deed.area == area or entry.locations[area])
end

function CatalogWindow:BrowseScope(activeDeed, mapRegion, mapArea)
    local region, area = mapRegion or self.region, mapArea or self.area
    if region == "*" and area == "*" and activeDeed ~= nil then
        region = regionOf(activeDeed)
        if activeDeed.zone ~= "" then area = activeDeed.zone end
    end
    local cached = self.browseScope
    if cached == nil or cached.region ~= region or cached.area ~= area then
        local deeds = {}
        for _, entry in ipairs(self.entries) do
            if matchesLocation(entry, region, area) then deeds[#deeds + 1] = entry.deed end
        end
        local name = area == "*" and regionName(region) or Routes.LocationName(area)
        cached = { region = region, area = area, name = name, deeds = deeds }
        self.browseScope = cached
    end
    return cached.name, cached.deeds
end

function CatalogWindow:Matches(entry, query)
    if not matchesLocation(entry, self.region, self.area) then return false end
    local deed = entry.deed
    if self.type ~= "ALL" and deed.type ~= self.type then return false end
    if query ~= "" and not string.find(entry.search, query, 1, true) then return false end
    if self.routesOnly and not self.app.CanNavigate(deed) then return false end
    if self.status == "all" then return true end
    local status = self.app.Status(deed)
    return status == self.status or (self.status == "open" and status == "running")
end

function CatalogWindow:GoToPage(page)
    self.page = math.max(1, math.min(page, self.pageCount))
    self:RefreshRows()
end

function CatalogWindow:FollowDeed(previous, nextDeed)
    if self.selected and self.selected.id == previous then self:RefreshRows(nextDeed) end
end

function CatalogWindow:FocusDeed(deed)
    self.type, self.status = "ALL", "all"
    self:SetRoutesOnly(false)
    local area = deed.zone ~= "" and deed.zone or deed.area
    self:ApplyLocation(regionOf(deed), area)
    if self.search:GetText() ~= "" then self.search:SetText("") end
    self:RefreshRows(deed)
end

function CatalogWindow:RefreshRows(nextDeed)
    local query = Routes.FoldText(self.search:GetText())
    local results, selectedIndex, nextIndex = {}, nil, nil
    for _, entry in ipairs(self.entries) do
        if self:Matches(entry, query) then
            results[#results + 1] = entry.deed
            if entry.deed == self.selected then selectedIndex = #results end
            if entry.deed == nextDeed then nextIndex = #results end
        end
    end

    local pages = math.max(1, math.ceil(#results / ROWS))
    self.pageCount = pages
    if nextIndex then
        self.selected, selectedIndex = nextDeed, nextIndex
        self.page = math.ceil(nextIndex / ROWS)
    end
    self.page = math.max(1, math.min(self.page, pages))
    local first = (self.page - 1) * ROWS
    if selectedIndex == nil or selectedIndex <= first or selectedIndex > first + ROWS then
        self.selected = results[first + 1]
    end

    for i, row in ipairs(self.rows) do
        local deed = results[first + i]
        row.root:SetVisible(deed ~= nil)
        if deed ~= nil then
            local status, progress = self.app.Status(deed)
            local counter = status == "running" and numericProgress(progress)
            local statusText = status == "unknown" and "?" or self.app.StatusLabel(status)
            setDeedIcon(row.icon, self.layout, deed, status)
            local title, font = rowTitle(deedName(deed), row.title:GetWidth())
            row.title:SetFont(font)
            row.title:SetText(title)
            row.status:SetText(counter or statusText)
            row.status:SetForeColor(Theme.StatusColor(status))
            styleRow(row, deed == self.selected)
            choose(row.root, function()
                self.selected = deed
                for _, current in ipairs(self.rows) do
                    styleRow(current, current == row)
                end
                self:RefreshDetail()
                self.app.OnScopeChanged()
            end)
        end
    end
    self.emptyResults:SetVisible(#results == 0)
    self.resultsLabel:SetText(L("catalogCount", #results))
    self.pageText:SetText(L("catalogPage", self.page, pages))
    Skin.Enable(self.first, self.page > 1)
    Skin.Enable(self.previous, self.page > 1)
    Skin.Enable(self.next, self.page < pages)
    Skin.Enable(self.last, self.page < pages)
    self.scrollTrack:SetVisible(#results > 0)
    self.scrollThumb:SetVisible(pages > 1)
    if pages > 1 then
        local thumb = self.layout.scrollThumb
        local travel = self.layout.scrollTrack[4] - thumb[4] - 18
        local offset = math.floor(travel * (self.page - 1) / (pages - 1))
        self.scrollThumb:SetPosition(thumb[1], thumb[2] + offset)
    end
    self.typeButton.caption:SetText(self.app.TypeLabel(self.type))
    self.statusButton.caption:SetText(self.app.StatusFilterLabel(self.status))
    self:RefreshDetail()
end

function CatalogWindow:DrawLinked(title, entries)
    self.linked:SetText(title)
    local signature = table.concat(entries, "\n")
    if self.linkedSignature == signature then return end
    self.linkedSignature = signature
    self.linkedItems:ClearItems()
    self.linkedItems:SetVisible(#entries > 0)
    local width = self.linkedItems:GetWidth()
    local chars = math.floor(width / 8)
    local totalHeight = 0
    for _, entry in ipairs(entries) do
        local length = select(2, entry:gsub("[^\128-\191]", ""))
        local height = length <= chars and 21 or 40
        local item = label(nil, 0, 0, width, height,
            Skin.Ellipsis(entry, chars * 2 - 4), FIELD_FONT)
        item:SetMultiline(true)
        self.linkedItems:AddItem(item)
        totalHeight = totalHeight + height
    end
    self.linkedScroll:SetVisible(totalHeight > self.linkedListHeight)
end

function CatalogWindow:RefreshDetail()
    local deed = self.selected
    local app = self.app
    local confirmed = deed ~= nil and app.IsConfirmed(deed)
    local canRecord = deed ~= nil and not confirmed and app.KillGoal(deed) ~= nil
    local editing = canRecord and self.counterFor == deed.id
    if not editing then self.counterFor = nil end
    self.detailIcon:SetVisible(deed ~= nil)
    self.progressCard:SetVisible(deed ~= nil)
    self.counterEditor:SetVisible(editing)
    self.countButton:SetVisible(canRecord and not editing)
    self.progressHeading:SetVisible(not editing)
    self.detailProgress:SetVisible(not editing)
    local tracking = deed ~= nil and app.IsTracking(deed)
    self.trackButton:SetVisible(deed ~= nil and not editing and (tracking or app.CanTrack(deed)))
    self.trackButton:SetText(L(tracking and "catalogUntrack" or "catalogTrack"))
    local title = deed and deedName(deed) or L("catalogChoose")
    local width = self.detailName:GetWidth()
    local titleFont = #title * 7 > width * 2 and FIELD_FONT or (#title * 5 > width and ROW_FONT or TITLE_FONT)
    self.detailName:SetFont(titleFont)
    self.detailName:SetText(title)
    if deed == nil then
        self.detailType:SetText("")
        self.detailProgress:SetText("")
        Theme.SetProgress(self.progressBar, nil, false)
        self.detail:SetText("")
        for _, decoration in ipairs(self.rewardDecorations) do decoration:SetVisible(false) end
        for _, reward in ipairs(self.rewards) do reward.root:SetVisible(false) end
        self:DrawLinked("", {})
        self.detailHint:SetText("")
        Skin.Enable(self.markButton, false)
        Skin.Enable(self.navigateButton, false)
        return
    end

    local status, progress, source = app.Status(deed)
    local counter = status == "running" and numericProgress(progress)
    local kind = app.TypeLabel(deed.type)
    if deed.level > 0 then kind = kind .. "  ·  " .. L("catalogLevelLabel") .. " " .. deed.level end
    self.detailType:SetText(kind)
    setDeedIcon(self.detailIcon, self.layout, deed, status)

    local location = { regionName(regionOf(deed)) }
    if deed.zone ~= "" then location[#location + 1] = Routes.LocationName(deed.zone) end
    if deed.area ~= "" and deed.area ~= deed.zone then location[#location + 1] = Routes.LocationName(deed.area) end
    self.detail:SetText(table.concat(location, "  /  "))
    if counter then
        if source == "tracker" then
            self.detailProgress:SetText(L("progressTracked", counter))
        elseif source == "visible" then
            self.detailProgress:SetText(L("progressVisible", counter))
        elseif source == "local" then
            self.detailProgress:SetText(L("progressLocal", counter))
        elseif source == "manual" then
            self.detailProgress:SetText(L("progressManualCount", counter))
        elseif source == "imported" then
            self.detailProgress:SetText(L("progressImported", counter))
        else
            self.detailProgress:SetText(L("catalogProgressLabel") .. " " .. counter)
        end
    else
        local stateText = app.StatusLabel(status)
        if confirmed then
            stateText = app.CompletionLabel(deed)
        elseif progress ~= nil and progress ~= stateText then
            stateText = stateText .. "  ·  " .. progress
        end
        self.detailProgress:SetText(stateText)
    end
    self.detailProgress:SetForeColor(Theme.StatusColor(status))
    Theme.SetProgress(self.progressBar, not editing and counter or nil, not editing and confirmed)

    local hasRewards = false
    for _, reward in ipairs(self.rewards) do
        local amount = deed[reward.field] or 0
        reward.root:SetVisible(amount > 0)
        if amount > 0 then
            reward.label:SetText(L(reward.caption, amount))
            hasRewards = true
        end
    end
    for _, decoration in ipairs(self.rewardDecorations) do decoration:SetVisible(hasRewards) end

    local linked, linkedTitle = {}, ""
    if #deed.linkedQuests > 0 then
        linkedTitle = L("catalogLinkedQuests")
        for _, quest in ipairs(deed.linkedQuests) do
            local prerequisite = Data.byId[quest.id]
            local state = prerequisite and app.Status(prerequisite) or app.QuestStatus(quest)
            linked[#linked + 1] = (MARK[state] or MARK.unknown) .. deedName(prerequisite or quest)
        end
    else
        linked = app.PendingLocations(deed)
        if #linked > 0 then linkedTitle = L("catalogPendingLocations") end
    end
    self:DrawLinked(linkedTitle, linked)
    local canNavigate = app.CanNavigate(deed)
    Skin.Enable(self.markButton, not confirmed)
    self.markButton:SetText(L(confirmed and "catalogConfirmed" or status == "done" and "catalogUnmark" or "catalogMark"))
    Skin.Enable(self.navigateButton, canNavigate)
    self.detailHint:SetText(tracking and app.TrackHint(source) or
        (not canNavigate and L("catalogNoMap") or ""))
end

function CatalogWindow:Refresh()
    self.history:SetText(self.app.HistoryText())
    self:RefreshRegions()
    self:RefreshAreas()
    self:RefreshRows()
end

return CatalogWindow

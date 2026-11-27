-- Interactive controls for the journal's one-to-one artwork.

local Skin = { Layout = DeedsNavigator.JournalLayout }
DeedsNavigator.JournalSkin = Skin

local Font = Turbine.UI.Lotro.Font
local Alignment = Turbine.UI.ContentAlignment
local Color = Turbine.UI.Color
local LeftButton = Turbine.UI.MouseButton.Left
local Theme = DeedsNavigator.Theme
local RESOURCES = "DeedsNavigator/Route/Resources/JournalKit/"
Skin.Cream = Color(1, 1, 0.93, 0.75)
Skin.Gold = Color(1, 1, 0.83, 0.38)
Skin.Ink = Color(1, 0.22, 0.13, 0.09)

function Skin.Fit(screenWidth)
    local available = screenWidth - 40
    local width = 720
    for candidate in pairs(Skin.Layout.variants) do
        if candidate <= available and candidate > width then width = candidate end
    end
    return Skin.Layout.variants[width]
end

function Skin.Path(layout, slot, state)
    return RESOURCES .. layout.width .. "/" .. slot .. (state or "") .. ".tga"
end

function Skin.Texture(control, path)
    if control.journalTexture ~= path then
        control:SetBackground(path)
        control.journalTexture = path
    end
end

local function place(control, parent, layout, slot, dx, dy)
    local bounds = layout[slot]
    control:SetParent(parent)
    control:SetPosition(bounds[1] + (dx or 0), bounds[2] + (dy or 0))
    control:SetSize(bounds[3], bounds[4])
    return control
end

local function useSprite(control, layout, slot)
    control.journalPath = Skin.Path(layout, slot):sub(1, -5)
    control:SetBlendMode(Turbine.UI.BlendMode.AlphaBlend)
    Skin.State(control)
    return control
end

function Skin.State(control, variant)
    Skin.Texture(control, control.journalPath .. (variant or "") .. ".tga")
end

function Skin.Picture(parent, layout, slot, dx, dy)
    local control = place(Turbine.UI.Control(), parent, layout, slot, dx, dy)
    control:SetMouseVisible(false)
    return useSprite(control, layout, slot)
end

function Skin.Label(parent, layout, slot, text, font, color)
    local control = place(Turbine.UI.Label(), parent, layout, slot)
    control:SetFont(font or Font.Verdana12)
    control:SetForeColor(color or Skin.Ink)
    control:SetTextAlignment(Alignment.MiddleLeft)
    control:SetText(text or "")
    control:SetMouseVisible(false)
    return control
end

local function paintButton(control)
    local state = ""
    if not control.journalEnabled then state = "-disabled"
    elseif control.journalHover then state = "-hover" end
    Skin.State(control, state)
end

local function hover(control, redraw)
    control.MouseEnter = function()
        control.journalHover = true
        redraw(control)
    end
    control.MouseLeave = function()
        control.journalHover = false
        redraw(control)
    end
end

function Skin.Button(parent, layout, slot, text, font, onClick)
    local control = Skin.Label(parent, layout, slot, text, font, Skin.Gold)
    useSprite(control, layout, slot)
    control:SetTextAlignment(Alignment.MiddleCenter)
    control:SetMouseVisible(true)
    control.Click = function()
        if control.journalEnabled then onClick() end
    end
    control.MouseClick = function(sender, args)
        if args.Button == LeftButton then sender:Click() end
    end
    hover(control, paintButton)
    Skin.Enable(control, true)
    return control
end

function Skin.Enable(control, enabled)
    if control.journalEnabled == enabled then return end
    control.journalEnabled = enabled
    control:SetEnabled(enabled)
    paintButton(control)
end

function Skin.Dropdown(parent, layout, slot, font, onClick)
    local button = Skin.Button(parent, layout, slot, "", font, onClick)
    local caption = Skin.Label(button, layout, slot, "", font, Skin.Gold)
    caption:SetPosition(5, 0)
    caption:SetSize(layout[slot][3] - 29, layout[slot][4])
    caption:SetTextAlignment(Alignment.MiddleCenter)
    button.caption = caption
    return button
end

local function paintTab(tab)
    local state = tab.journalActive and "-active" or (tab.journalHover and "-hover" or "")
    Skin.State(tab, state)
end

function Skin.Tab(parent, layout, slot, index, font, color)
    local tab = Skin.Label(parent, layout, slot, "", font, color)
    local bounds = layout[slot]
    tab:SetPosition(bounds[1] + (index - 1) * bounds[5], bounds[2])
    tab:SetTextAlignment(Alignment.MiddleCenter)
    tab:SetMultiline(true)
    tab:SetMouseVisible(true)
    useSprite(tab, layout, slot)
    hover(tab, paintTab)
    return tab
end

function Skin.SelectTab(tab, selected)
    tab.journalActive = selected
    paintTab(tab)
end

function Skin.Checkbox(parent, layout, text, onChange, font)
    local root = place(Turbine.UI.Control(), parent, layout, "routeBox")
    local shape = layout.routeBox
    root:SetMouseVisible(true)
    local mark = Skin.Picture(root, layout, "check")
    local caption = Turbine.UI.Label()
    caption:SetParent(root)
    caption:SetPosition(19, 0)
    caption:SetSize(shape[3] - 19, shape[4])
    caption:SetTextAlignment(Alignment.MiddleLeft)
    caption:SetFont(font or Font.BookAntiqua14 or Font.Verdana12)
    caption:SetForeColor(Skin.Ink)
    caption:SetText(text)
    caption:SetMouseVisible(false)
    function root:IsChecked()
        return self.checked == true
    end
    function root:SetChecked(checked)
        if self.checked == checked then return end
        self.checked = checked
        Skin.State(mark, checked and "-active" or "")
        if self.CheckedChanged then self:CheckedChanged() end
    end
    root:SetChecked(false)
    root.CheckedChanged = function(sender) onChange(sender:IsChecked()) end
    root.MouseClick = function(sender, args)
        if args.Button == LeftButton then sender:SetChecked(not sender:IsChecked()) end
    end
    return root
end

local Shared = RESOURCES .. "shared/"
local Panel = {}
Panel.__index = Panel

function Skin.SharedArt(parent, x, y, width, height, name)
    local picture = Theme.Block(parent, x, y, width, height)
    picture:SetBlendMode(Turbine.UI.BlendMode.AlphaBlend)
    Skin.Texture(picture, Shared .. name .. ".tga")
    return picture
end

function Panel:Resize(width, height)
    self.root:SetSize(width, height)
    local edge = self.edge
    local xs, ys = { 0, edge, width - edge, width }, { 0, edge, height - edge, height }
    for row = 1, 3 do
        for col = 1, 3 do
            local tile = self.tiles[row][col]
            tile:SetPosition(xs[col], ys[row])
            tile:SetSize(xs[col + 1] - xs[col], ys[row + 1] - ys[row])
        end
    end
end

function Skin.Panel(parent, x, y, width, height, kind)
    local self = setmetatable({
        root = Theme.Block(parent, x, y, width, height),
        edge = kind == "frame" and 24 or 10,
        tiles = {},
    }, Panel)
    for row = 1, 3 do
        self.tiles[row] = {}
        for col = 1, 3 do
            self.tiles[row][col] = Skin.SharedArt(self.root, 0, 0, 1, 1, kind .. "-" .. row .. col)
        end
    end
    self:Resize(width, height)
    return self
end

local function slot(x, y, width, height, name)
    return { width = "shared", [name] = { x, y, width, height } }
end

local ButtonFont = Font.TrajanPro14 or Font.BookAntiqua14 or Font.Verdana12

function Skin.SharedButton(parent, x, y, width, text, click)
    local name = "button" .. width
    return Skin.Button(parent, slot(x, y, width, 22, name), name, text, ButtonFont, click)
end

function Skin.SharedDropdown(parent, x, y, width, click)
    local name = "dropdown" .. width
    return Skin.Dropdown(parent, slot(x, y, width, 22, name), name, Font.BookAntiqua12 or Font.Verdana10, click)
end

function Skin.PageButton(parent, x, y, previous, click)
    local name = previous and "previous" or "next"
    return Skin.Button(parent, slot(x, y, 36, 22, name), name, "", ButtonFont, click)
end

function Skin.LauncherButton(parent, click)
    return Skin.Button(parent, slot(0, 0, 30, 30, "guide-icon"), "guide-icon", "", ButtonFont, click)
end

function Skin.SharedCheck(parent, x, y, width, height, text, onChange, font)
    local layout = slot(x, y, width, height, "routeBox")
    layout.check = { 0, math.floor((height - 15) / 2), 15, 15 }
    return Skin.Checkbox(parent, layout, text, onChange, font)
end

function Skin.SharedRow(control, index, selected)
    local state = selected and "-active" or (index % 2 == 0 and "-alternate" or "")
    control:SetBlendMode(Turbine.UI.BlendMode.AlphaBlend)
    Skin.Texture(control, Shared .. "row" .. state .. ".tga")
end

function Skin.Ellipsis(text, limit)
    local count = 0
    for position in text:gmatch("()[^\128-\191]") do
        count = count + 1
        if count > limit then
            return text:sub(1, position - 1):gsub("%s+$", "") .. "..."
        end
    end
    return text
end

function Skin.DrawRule(parent, left, top, width)
    return Skin.SharedArt(parent, left, top, math.min(width, 378), 7, "rule")
end

function Skin.Drag(window, handle, onMoved, mouseButton)
    local button = mouseButton or LeftButton
    handle.MouseDown = function(_, args)
        if args.Button == button then window.dragX, window.dragY = args.X, args.Y end
    end
    handle.MouseMove = function(_, args)
        if window.dragX == nil then return end
        local x, y = window:GetPosition()
        window:SetPosition(x + args.X - window.dragX, y + args.Y - window.dragY)
    end
    handle.MouseUp = function(_, args)
        if window.dragX == nil or (args and args.Button ~= button) then return end
        window.dragX, window.dragY = nil, nil
        onMoved(window:GetPosition())
    end
end

function Skin.Window(width, height, x, y, title, plateWidth, onMoved)
    local window = Turbine.UI.Window()
    window:SetPosition(
        math.max(0, math.min(x, Turbine.UI.Display.GetWidth() - width)),
        math.max(0, math.min(y, Turbine.UI.Display.GetHeight() - height))
    )
    local frame = Skin.Panel(window, 0, 13, width, height - 13, "frame")
    local plate = Skin.SharedArt(window, 0, 1, plateWidth, 32, "title" .. plateWidth)
    local textWidth = math.floor(plateWidth * .73)
    local text = Skin.Label(window, slot(0, 3, textWidth, 25, "title"), "title", "", nil, Skin.Gold)
    text:SetTextAlignment(Alignment.MiddleCenter)
    text:SetMouseVisible(true)
    Skin.Drag(window, text, onMoved)
    local close = Skin.Button(window, slot(0, 0, 21, 21, "close"), "close", "", ButtonFont, function()
        window:SetVisible(false)
    end)

    local chrome = {}
    function chrome:Resize(w, h)
        window:SetSize(w, h)
        frame:Resize(w, h - 13)
        plate:SetPosition(math.floor((w - plateWidth) / 2), 1)
        text:SetPosition(math.floor((w - textWidth) / 2), 3)
        close:SetPosition(w - 31, 18)
    end
    function chrome:SetTitle(value)
        window:SetText(value)
        local small = Font.TrajanPro13 or Font.BookAntiqua12 or Font.Verdana10
        text:SetFont(#value * 8 > textWidth and small or ButtonFont)
        text:SetText(Skin.Ellipsis(value, math.floor(textWidth / 6.3) - 3))
    end
    chrome:Resize(width, height)
    chrome:SetTitle(title)
    return window, chrome
end



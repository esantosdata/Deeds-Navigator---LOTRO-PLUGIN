-- Shared palette and paper surfaces for the DeedsNavigator windows.

DeedsNavigator = DeedsNavigator or {}

local Theme = {}
DeedsNavigator.Theme = Theme

local Color = Turbine.UI.Color
local Font = Turbine.UI.Lotro.Font
local PAPER_IMAGE = "DeedsNavigator/Route/Resources/journal-paper.jpg"

local function rgb(hex)
    local value = tonumber(hex, 16)
    local red = math.floor(value / 65536)
    local green = math.floor(value / 256) % 256
    local blue = value % 256
    return Color(1, red / 255, green / 255, blue / 255)
end

Theme.ink = rgb("29231B")
Theme.secondary = rgb("594C38")
Theme.paper = rgb("F1E3C6")
Theme.row = rgb("F4E7CB")
Theme.alternate = rgb("E9D9B9")
Theme.section = rgb("F7EBD4")
Theme.selected = rgb("CEDBC5")
Theme.done = rgb("264734")
Theme.running = rgb("214960")
Theme.rule = rgb("AC926A")
Theme.bronze = rgb("B38F56")
Theme.frame = rgb("25241F")
Theme.onTab = rgb("FFF2D8")
Theme.progress = rgb("476D59")
Theme.track = rgb("CFBE9F")
Theme.titleFont = Font.BookAntiqua18 or Font.Verdana14
Theme.sectionFont = Font.BookAntiqua14 or Font.Verdana12

function Theme.Block(parent, left, top, width, height, fill)
    local block = Turbine.UI.Control()
    block:SetParent(parent)
    block:SetPosition(left, top)
    block:SetSize(width, height)
    if fill ~= nil then block:SetBackColor(fill) end
    block:SetMouseVisible(false)
    return block
end

function Theme.Paper(parent, left, top, width, height)
    local base = Theme.Block(parent, left, top, width, height, Theme.paper)
    local texture = Theme.Block(base, 0, 0, width, height)
    -- Applying a solid color directly to the image control would cover it.
    pcall(function() texture:SetBackground(PAPER_IMAGE) end)
    return { base = base, texture = texture }
end

function Theme.ResizePaper(paper, width, height)
    paper.base:SetSize(width, height)
    paper.texture:SetSize(width, height)
end

function Theme.SetRow(row, selected, index)
    row:SetBackColor(selected and Theme.selected or (index % 2 == 0 and Theme.alternate or Theme.row))
end

function Theme.StatusColor(status)
    if status == "done" then return Theme.done end
    if status == "running" then return Theme.running end
    if status == "unknown" then return Theme.secondary end
    return Theme.ink
end

function Theme.ProgressBar(parent, left, top, width, fillColor)
    local border = Theme.Block(parent, left, top, width, 9, Theme.rule)
    Theme.Block(border, 1, 1, width - 2, 7, Theme.track)
    local fill = Theme.Block(border, 1, 1, width - 2, 7, fillColor or Theme.progress)
    return { border = border, fill = fill, width = width - 2 }
end

function Theme.SetProgress(bar, value, completed)
    local ratio = completed and 1 or nil
    if ratio == nil and type(value) == "string" then
        local current, total = value:match("(%d+)/(%d+)")
        if current ~= nil and tonumber(total) > 0 then
            ratio = math.max(0, math.min(1, tonumber(current) / tonumber(total)))
        end
    end
    bar.border:SetVisible(ratio ~= nil)
    if ratio ~= nil then
        local width = math.floor(bar.width * ratio + 0.5)
        bar.fill:SetVisible(width > 0)
        if width > 0 then bar.fill:SetSize(width, 7) end
    end
end


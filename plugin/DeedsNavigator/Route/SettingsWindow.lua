-- DeedsNavigator.SettingsWindow: die Einstellungen der /pf-Befehle als Fenster.
-- Aenderungen wirken sofort; Main.lua speichert sie.

DeedsNavigator = DeedsNavigator or {}

local SettingsWindow = {}
DeedsNavigator.SettingsWindow = SettingsWindow

local Theme = DeedsNavigator.Theme
local Skin = DeedsNavigator.JournalSkin
local Font = Turbine.UI.Lotro.Font
local WIDTH = 408
local MARGIN_X = 24
local MARGIN_TOP = 48
local ROW = 26
local RADIUS_STEP = 5
local AGE_STEP = 5
local LANG_BUTTON = 84

local COLOR_TEXT = Theme.ink
local COLOR_HINT = Theme.secondary
local Body = Font.BookAntiqua16 or Font.Verdana14

local function label(parent, x, y, w, text, color, font)
    local l = Turbine.UI.Label()
    l:SetParent(parent)
    l:SetPosition(x, y)
    l:SetSize(w, ROW - 4)
    l:SetFont(font or Body)
    l:SetForeColor(color or COLOR_TEXT)
    l:SetTextAlignment(Turbine.UI.ContentAlignment.MiddleLeft)
    l:SetText(text or "")
    return l
end

-- app: { Values() -> { radius, age, flip, areas, lang, arrow, map, list, routes },
--        SetRadius(m), SetAge(s), SetFlip(on), SetAreas(on), SetLang("ptbr"|"en"),
--        SetWindow(name, visible), OnMoved(x, y), OnClosed() }
function SettingsWindow.Create(app, x, y)
    local self = setmetatable({}, { __index = SettingsWindow })
    self.app = app
    self.checks = {}

    local window, chrome = Skin.Window(WIDTH, 388, x, y, DeedsNavigator.L("settingsTitle"), 320, app.OnMoved)
    window.VisibleChanged = function()
        if window:IsVisible() then
            self:Refresh()
        else
            app.OnClosed()
        end
    end
    self.window = window

    local paper = Skin.Panel(window, 8, 35, WIDTH - 16, 330, "paper")
    local top = MARGIN_TOP
    local valueX = WIDTH - MARGIN_X - 122

    -- Number with -/+ buttons
    local function stepper(text, step, minimum, set, field)
        label(window, MARGIN_X, top, valueX - MARGIN_X, text)
        local value = label(window, valueX + 26, top, 68, "")
        value:SetTextAlignment(Turbine.UI.ContentAlignment.MiddleCenter)
        Skin.SharedButton(window, valueX, top, 26, "-", function()
            set(math.max(minimum, self.app.Values()[field] - step))
            self:Refresh()
        end)
        Skin.SharedButton(window, valueX + 96, top, 26, "+", function()
            set(self.app.Values()[field] + step)
            self:Refresh()
        end)
        top = top + ROW
        return value
    end

    self.radius = stepper(DeedsNavigator.L("settingRadius"), RADIUS_STEP, RADIUS_STEP, app.SetRadius, "radius")
    self.age = stepper(DeedsNavigator.L("settingAge"), AGE_STEP, AGE_STEP, app.SetAge, "age")

    local function check(text, field, onChange)
        self.checks[field] = Skin.SharedCheck(window, MARGIN_X, top, WIDTH - 2 * MARGIN_X, ROW - 4, text, function(checked)
            if not self.updating then onChange(checked) end
        end, Body)
        top = top + ROW
    end

    check(DeedsNavigator.L("settingAutoPosition"), "autoPosition", app.SetAutoPosition)
    check(DeedsNavigator.L("settingLocalFeed"), "localFeed", app.SetLocalFeed)
    check(DeedsNavigator.L("settingShareClientEvents"), "shareClientEvents", app.SetClientEventSharing)
    check(DeedsNavigator.L("settingDiagnostics"), "diagnostics", app.SetDiagnostics)
    check(DeedsNavigator.L("settingFlip"), "flip", app.SetFlip)
    check(DeedsNavigator.L("settingAreas"), "areas", app.SetAreas)
    check(DeedsNavigator.L("settingVisited"), "visited", app.SetVisited)
    Skin.DrawRule(window, MARGIN_X, top, WIDTH - 2 * MARGIN_X)
    top = top + 7
    label(window, MARGIN_X, top, WIDTH - 2 * MARGIN_X, DeedsNavigator.L("settingWindows"), nil,
        Font.BookAntiqua16 or Theme.sectionFont)
    top = top + ROW
    check(DeedsNavigator.L("summarySetting"), "summary", app.SetSummary)
    for _, name in ipairs({ "arrow", "map" }) do
        check(DeedsNavigator.L("window_" .. name), name, function(visible)
            app.SetWindow(name, visible)
        end)
    end

    Skin.DrawRule(window, MARGIN_X, top, WIDTH - 2 * MARGIN_X)
    top = top + 7
    local langX = WIDTH - MARGIN_X - 2 * LANG_BUTTON - 4
    label(window, MARGIN_X, top, langX - MARGIN_X, DeedsNavigator.L("settingLang"))
    self.langPt = Skin.SharedButton(window, langX, top, LANG_BUTTON, "PT-BR", function()
        app.SetLang("ptbr")
        self:Refresh()
    end)
    self.langEn = Skin.SharedButton(window, langX + LANG_BUTTON + 4, top, LANG_BUTTON, "English", function()
        app.SetLang("en")
        self:Refresh()
    end)
    top = top + ROW
    self.langHint = label(window, MARGIN_X, top, WIDTH - 2 * MARGIN_X, "", COLOR_HINT,
        Font.BookAntiqua12 or Font.Verdana10)
    top = top + ROW

    self.normalHeight = top + 12
    self.diagnosticText = label(window, MARGIN_X, top, WIDTH - 2 * MARGIN_X, "", COLOR_HINT)
    self.diagnosticText:SetSize(WIDTH - 2 * MARGIN_X, 91)
    self.diagnosticText:SetMultiline(true)
    self.diagnosticText:SetTextAlignment(Turbine.UI.ContentAlignment.TopLeft)
    self.diagnosticText:SetVisible(false)
    self.chrome, self.paper = chrome, paper
    chrome:Resize(WIDTH, self.normalHeight)
    paper:Resize(WIDTH - 16, self.normalHeight - 43)
    return self
end

function SettingsWindow:SetVisible(visible)
    self.window:SetVisible(visible)
    if visible then self.window:Activate() end
end

function SettingsWindow:IsVisible()
    return self.window:IsVisible()
end

function SettingsWindow:UpdateDiagnostics()
    if self:IsVisible() and self.diagnosticText:IsVisible() then
        self.diagnosticText:SetText(self.app.DiagnosticsText())
    end
end

-- Shows the current values, also after changes by /pf commands
function SettingsWindow:Refresh()
    if not self:IsVisible() then
        return
    end
    local values = self.app.Values()
    self.radius:SetText(values.radius .. " m")
    self.age:SetText(values.age .. " s")
    self.updating = true
    for field, box in pairs(self.checks) do
        box:SetChecked(values[field] and true or false)
    end
    self.updating = false
    Skin.Enable(self.langPt, values.lang ~= "ptbr")
    Skin.Enable(self.langEn, values.lang ~= "en")
    self.langHint:SetText(values.lang ~= DeedsNavigator.Lang and DeedsNavigator.L("settingLangReload") or "")
    if self.diagnosticText:IsVisible() ~= values.diagnostics then
        self.diagnosticText:SetVisible(values.diagnostics)
        local height = self.normalHeight + (values.diagnostics and 91 or 0)
        self.chrome:Resize(WIDTH, height)
        self.paper:Resize(WIDTH - 16, height - 43)
        local x, y = self.window:GetPosition()
        self.window:SetPosition(x, math.max(0, math.min(y, Turbine.UI.Display.GetHeight() - height)))
    end
    self:UpdateDiagnostics()
end

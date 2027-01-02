-- MyUI :: Features.lua
-- The features panel: every switch (Switches.lua) as a row you click, on the
-- same grid as the other summoned panels.
--
-- 2026-11-26 (Mykel): "an in game panel (styled like the others) with on/off
-- switches for each feature so i can just click through many combinations
-- without typing a lot of slash commands".
--
-- A row is one feature: its name, which opens its settings, and a switch:
-- on is MyUI's way, off is Blizzard's. Switches that touch protected frames
-- apply on /reload; those say "Reload" until then. Settings are pages of this
-- panel (2027-01-02, Mykel: size and pin are "clutter that ought to be in a
-- settings panel"): when a feature shows, its size, its layout.

local ADDON, ns = ...

local Scale = ns.Scale
local U = function(v) return Scale.U(v) end

local Features = {}
ns.Features = Features

local panel

--- What each switch was when this session started: a reload switch is
-- waiting while it differs.
Features.atLogin = {}

function Features.Snapshot()
    for _, s in ipairs(ns.Switches.LIST) do
        Features.atLogin[s.key] = ns.Switches.On(s.key)
    end
end

--- Is this switch's change waiting for a /reload?
function Features.Waiting(key)
    local s = ns.Switches.BY_KEY[key]
    if not (s and s.reload) then return false end
    local was = Features.atLogin[key]
    return was ~= nil and was ~= ns.Switches.On(key)
end

--- How many changes wait for a /reload.
function Features.WaitingCount()
    local n = 0
    for _, s in ipairs(ns.Switches.LIST) do
        if Features.Waiting(s.key) then n = n + 1 end
    end
    return n
end

--- Flip one switch, or set it. Returns the switch's new state.
function Features.Flip(key, on)
    if on == nil then on = not ns.Switches.On(key) end
    ns.Switches.Set(key, on)
    -- A frame given back keeps its place; the dock columns move off it.
    if ns.Summon then ns.Summon.Layout() end
    if ns.Dev then
        ns.Dev.Add("command", ("feature %s %s"):format(key, on and "on" or "off"))
    end
    Features.Refresh()
    return ns.Switches.On(key)
end

-- Each feature that is a panel, by its panel's key.
Features.PANELS = { toasts = "history", quests = "quests", chat = "chat", social = "social", minimap = "map" }

--- On, but its panel is closed: nothing of it is on screen (Mykel,
-- 2027-01-01: "things are hidden but show as ON"). Returns the panel.
function Features.Closed(key)
    local c = Features.PANELS[key] and ns.Summon.all[Features.PANELS[key]]
    if c and not c.open and ns.Switches.On(key) and not Features.Waiting(key) then return c end
end

--- Bring a closed feature's panel up.
function Features.Show(key)
    local c = Features.Closed(key)
    if not c then return false end
    c:Present()
    Features.Refresh()
    return true
end

function Features.IsOpen()
    return panel ~= nil and panel:IsShown()
end

-- ---------------------------------------------------------------------------
-- The panel
-- ---------------------------------------------------------------------------

-- A switch: a pill with a knob at the left (off) or the right (on).
local function BuildSwitch(parent, onClick)
    local T = ns.Theme
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(U(30), U(16))
    b.back = T.Round(b, "trough", 1, 0, 7)
    b.knob = CreateFrame("Frame", nil, b)
    b.knob:SetSize(U(12), U(12))
    b.knob.fill = T.Round(b.knob, "textDim", 2, 0, 5.5)
    function b:Paint(on)
        self.on = on
        self.back:Paint(on and "accent" or "trough")
        self.knob.fill:Paint(on and "onAccent" or "textDim")
        self.knob:ClearAllPoints()
        self.knob:SetPoint(on and "RIGHT" or "LEFT", self, on and "RIGHT" or "LEFT", on and -U(2) or U(2), 0)
    end
    b:SetScript("OnClick", onClick)
    b:Paint(false)
    return b
end

local function BuildRow(parent, index)
    local S = ns.Summon
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(U(S.ROW_H))
    local top = S.Top(false) + (index - 1) * U(S.ROW_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", U(S.PAD), -top)
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -U(S.PAD), -top)
    row.toggle = BuildSwitch(row, function() Features.Flip(row.switch.key) end)
    row.toggle:SetPoint("RIGHT")
    -- What the switch alone does not say; "Open", for a closed panel, does it.
    row.word = CreateFrame("Button", nil, row)
    row.word:SetPoint("RIGHT", row.toggle, "LEFT", -U(S.GAP), 0)
    row.word:SetHeight(U(S.ROW_H))
    row.state = ns.Theme.Text(row.word, 10, "textDim", "RIGHT")
    row.state:SetAllPoints()
    row.word:SetScript("OnClick", function() Features.Show(row.switch.key) end)
    row.name = ns.Theme.Text(row, 11, "textPrimary", "LEFT")
    row.name:SetPoint("LEFT")
    row.name:SetPoint("RIGHT", row.word, "LEFT", -U(S.GAP), 0)
    row:RegisterForClicks("LeftButtonUp")
    row:SetScript("OnClick", function(self)
        if self.page then Features.Turn(self.page) else Features.Flip(self.switch.key) end
    end)
    -- What the switch does, on the line under the rows, while pointed at.
    row:SetScript("OnEnter", function(self)
        if self.switch and panel then
            local on = ns.Switches.On(self.switch.key)
            local stood = ns.Switches.Standing()[self.switch.key]
            panel.note:SetText(Features.Closed(self.switch.key) and (self.switch.closed or "Its panel is closed.")
                               or on and self.switch.mine
                               or (stood and (stood .. " does this. MyUI stands down.") or "Blizzard's own."))
        end
    end)
    row:SetScript("OnLeave", function()
        if panel then panel.note:SetText(Features.Hint()) end
    end)
    ns.Theme.Hover(row, 2)
    row:EnableMouse(false)
    return row
end

--- What home lists: what MyUI draws. (Switches.LIST has the rest: pieces of
-- Blizzard's that are only put away.)
Features.LIST = {}
for _, s in ipairs(ns.Switches.LIST) do
    if not s.tucks then Features.LIST[#Features.LIST + 1] = s end
end

-- The keys worth knowing, in this order; only the ones that are set.
Features.KEYS = { { "MYUI_PEEK", "Peek" }, { "MYUI_MAP", "Map" }, { "MYUI_QUESTS", "Quests" },
                  { "MYUI_CENTER", "Notifications" }, { "MYUI_SOCIAL", "Who's Online" }, { "MYUI_TALK", "Chat" } }

Features.HINT_MAX = 40      -- characters the status line holds

--- The status line, when nothing is pointed at: what waits for a reload, else
-- your keys (Mykel, 2027-01-01: "what is the PEEK key anything else?").
function Features.Hint()
    local n = Features.WaitingCount()
    if n > 0 then
        return ("%d change%s wait%s. Type /reload to apply."):format(n, n == 1 and "" or "s", n == 1 and "s" or "")
    end
    local says = {}
    for i, k in ipairs(Features.KEYS) do
        local key = ns.Actions.KeyText(k[1])
        if key ~= "" then
            -- Whole or not at all: no key cut off half way.
            local one = k[2] .. ": " .. key
            if #table.concat(says, "  .  ") + #one <= Features.HINT_MAX then says[#says + 1] = one end
        elseif i == 1 then
            return "No Peek key yet. Set one in Keybindings."
        end
    end
    return table.concat(says, "  \194\183  ")
end

--- What its bar says, folded.
function Features.Summary()
    local n = Features.WaitingCount()
    if n > 0 then return ("%d to reload"):format(n), "notifAmber" end
    return "Turn Things On and Off", "textDim"
end

-- ---------------------------------------------------------------------------
-- Pages: a feature's settings, in place of the rows. Each setting is a label
-- and its choices: { label, list = { { key, label, draw } }, across, get, set }.
-- ---------------------------------------------------------------------------

local SHOWS = { { key = "always", label = "Always" }, { key = "combat", label = "Hide in Combat" },
                { key = "asked", label = "Only When Opened" } }
local SIZES = { { key = "small", label = "Small" }, { key = "medium", label = "Medium" }, { key = "large", label = "Large" } }

-- The party's three looks, drawn: { x, y, width, height } on 60 by 20.
local function Squares(side)
    local out = {}
    for i = 1, 5 do out[i] = { (i - 1) * 12 + (12 - side) / 2, (20 - side) / 2, side, side } end
    return out
end
local LOOKS = {
    { key = "list", label = "List", draw = { { 6, 1, 48, 4 }, { 6, 8, 36, 4 }, { 6, 15, 42, 4 } } },
    { key = "boxes", label = "Boxes", draw = Squares(10) },
    { key = "icons", label = "Icons", draw = Squares(5) },
}

-- When a panel shows, and how big it is.
local function PanelSettings(key, shows)
    return { label = "Show", list = shows or SHOWS, across = 2,
             get = function() return ns.Summon.ShowMode(key) end,
             set = function(to) ns.Summon.SetShow(key, to) end },
           { label = "Size", list = SIZES, across = 3,
             get = function() return (ns.Summon.SizeOf(key)) end,
             set = function(to) ns.Summon.SetSize(key, to) end }
end

-- Party and Raid is kept for each role. The page shows the one chosen on it:
-- yours now, until you pick another (Features.role).
local ROLES = { { key = "TANK", label = "Tank" }, { key = "HEALER", label = "Healer" }, { key = "DAMAGER", label = "Damage" } }

local function Role() return ns.Clear.SettingRole(Features.role) end

local function GroupSet(what)
    return function(to)
        ns.Clear[what](to, Role())
        if ns.Group.Apply then ns.Group.Apply() end
    end
end

--- Every page, by the switch it belongs to, and two of home's own. Asked for
-- once: what it reads has all been made by then.
function Features.Pages()
    local looks = {}
    for i, c in ipairs(ns.Theme.CHOICES) do
        looks[i] = { label = c.label, list = c.list, across = c.across,
                     get = function() return ns.Theme.Chosen(c.key).key end,
                     set = function(to) ns.Theme.Set(c.key, to) end }
    end
    return {
        appearance = looks,
        home = { PanelSettings("features", { SHOWS[1], SHOWS[2] }) },
        toasts = { { label = "Loot Cards", across = 3,
                     list = { { key = "white", label = "All" }, { key = "green", label = "Green and Up" },
                              { key = "blue", label = "Blue and Up" } },
                     get = function() return ns.Sources.LOOT_NAMES[ns.Sources.Setting("lootQuality")] end,
                     set = function(to) ns.Sources.SetLoot(to) end }, PanelSettings("history") },
        quests = { PanelSettings("quests") },
        chat = { PanelSettings("chat") },
        social = { PanelSettings("social") },
        minimap = { PanelSettings("map") },
        bars = { { label = "Pages on Other Keys", across = 2,
                   list = { { key = "mini", label = "Small, Above" }, { key = "swap", label = "Hidden" } },
                   get = function() return ns.Actions.Style() end,
                   set = function(to) ns.Actions.SetStyle(to) end } },
        unitframes = { { label = "Health Percent", across = 2,
                         list = { { key = "above", label = "Above the Bar" }, { key = "pill", label = "On the Bar" } },
                         get = function() return ns.Frames.PctStyle() end,
                         set = function(to) ns.Frames.SetPctStyle(to) end } },
        group = { { label = "When You Play", across = 3, list = ROLES, get = Role,
                    set = function(to) Features.role = to end },
                  { label = "Show", across = 3,
                    list = { { key = "always", label = "Always" }, { key = "combat", label = "In Combat" },
                             { key = "hover", label = "On Hover" } },
                    get = function() return ns.Clear.GroupMode(Role()) end, set = GroupSet("SetGroupMode") },
                  { label = "Party Layout", across = 3, tall = 2, list = LOOKS,
                    get = function() return ns.Clear.GroupLook(Role()) end, set = GroupSet("SetGroupLook") } },
    }
end

local function BuildChip(parent, setting, e)
    local S, T = ns.Summon, ns.Theme
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(U(S.ROW_H * (setting.tall or 1) - 4))
    b.back = T.Round(b, "trough", -4, 0, 3)
    b.text = T.Text(b, 10, "textPrimary", "CENTER")
    b.text:SetPoint("LEFT")
    b.text:SetPoint("RIGHT")
    b.text:SetPoint("BOTTOM", b, "BOTTOM", 0, U(4))
    b.text:SetText(e.label)
    b.drawn = {}
    for i, d in ipairs(e.draw or {}) do
        local t = b:CreateTexture(nil, "ARTWORK")
        t:SetSize(U(d[3]), U(d[4]))
        t:SetPoint("TOPLEFT", b, "TOP", U(d[1] - 30), -U(d[2] + 6))
        b.drawn[i] = t
    end
    b.key, b.setting = e.key, setting
    function b:Ink(name)
        T.Ink(self.text, name)
        for _, t in ipairs(self.drawn) do T.Fill(t, name) end
    end
    b:SetScript("OnEnter", function(self) if not self.on then self:Ink("accent") end end)
    b:SetScript("OnLeave", function(self) self:Ink(self.on and "onAccent" or "textPrimary") end)
    b:SetScript("OnClick", function(self)
        setting.set(self.key)
        Features.Refresh()
    end)
    return b
end

local function BuildPage(key, settings)
    local S, T = ns.Summon, ns.Theme
    local page = CreateFrame("Frame", nil, panel)
    page:SetPoint("TOPLEFT", panel, "TOPLEFT", U(S.PAD), -S.Top(false))
    page:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -U(S.PAD), -S.Top(false))
    page.switch = ns.Switches.BY_KEY[key]
    page.title = page.switch and page.switch.label or key == "home" and "This Panel" or "Appearance"
    page.back = CreateFrame("Button", nil, page)
    page.back:SetPoint("TOPLEFT")
    page.back:SetSize(U(70), U(S.ROW_H))
    page.back.text = T.Text(page.back, 11, "accent", "LEFT")
    page.back.text:SetAllPoints()
    page.back.text:SetText("\226\128\185 Back")
    page.back:SetScript("OnClick", function() Features.Turn(nil) end)
    T.Hover(page.back, 2)
    if page.switch then
        page.toggle = BuildSwitch(page, function() Features.Flip(key) end)
        page.toggle:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, -U((S.ROW_H - 16) / 2))
    end
    page.chips = {}
    local y, gap = S.ROW_H, 4
    for _, c in ipairs(settings) do
        local label = T.Text(page, 10, "textDim", "LEFT")
        label:SetPoint("BOTTOMLEFT", page, "TOPLEFT", 0, -U(y + S.ROW_H - 4))
        label:SetText(c.label)
        y = y + S.ROW_H
        local w = (S.WIDTH - 2 * S.PAD - (c.across - 1) * gap) / c.across
        for i, e in ipairs(c.list) do
            local b = BuildChip(page, c, e)
            local col = (i - 1) % c.across
            b:SetWidth(U(w))
            b:SetPoint("TOPLEFT", page, "TOPLEFT", U(col * (w + gap)), -U(y))
            page.chips[#page.chips + 1] = b
            if col == c.across - 1 or i == #c.list then y = y + S.ROW_H * (c.tall or 1) end
        end
    end
    page.rows = y / S.ROW_H
    page:SetHeight(U(y))
    page:Hide()
    return page
end

--- Turn to a page (a switch's key, "appearance", "home"), or nil for the rows.
function Features.Turn(key)
    if key and not panel.pages[key] then
        local settings = Features.settings[key]
        if not settings then return false end
        panel.pages[key] = BuildPage(key, settings)
    end
    Features.page, Features.role = key, nil
    Features.Refresh()
    return true
end

local function PaintPage(page, open)
    for _, b in ipairs(page.chips) do
        b.on = b.setting.get() == b.key
        b.back:Paint(b.on and "accent" or "trough")
        b:Ink(b.on and "onAccent" or "textPrimary")
        b:EnableMouse(open)
    end
    page.back:EnableMouse(open)
    if page.toggle then
        page.toggle:Paint(ns.Switches.On(page.switch.key))
        page.toggle:EnableMouse(open)
    end
end

--- The status line on a page: what it cannot show by itself.
local function PageHint(key)
    local s = ns.Switches.BY_KEY[key]
    if Features.WaitingCount() > 0 then return Features.Hint() end
    if s and not ns.Switches.On(key) then return "Off. These are for when it is on." end
    if key == "group" then
        for _, r in ipairs(ROLES) do
            if r.key == ns.Clear.SettingRole() then return ("Your role now: %s."):format(r.label) end
        end
    end
    if key == "appearance" and not ns.Theme.Has(ns.Theme.Chosen("font").file) then
        return "Restart the game once to see this font."
    end
    return Features.Hint()
end

-- The rows, home's own two and the status line; or the page and the line.
local function RowsNow()
    return (Features.page and panel.pages[Features.page].rows or #Features.LIST + 2) + 1
end

function Features.Build()
    if panel then return panel end
    local S = ns.Summon
    panel = CreateFrame("Frame", "MyUIFeatures", UIParent)
    S.Depth(panel)
    panel:SetSize(U(S.WIDTH), U(200))
    local d = S.DOCK.left
    panel:SetPoint(d.point, UIParent, d.point, U(d.x), U(d.y))

    local header = S.Chrome(panel, "MyUI")

    Features.settings = Features.Pages()
    panel.rows, panel.pages = {}, {}
    for i, s in ipairs(Features.LIST) do
        local row = BuildRow(panel, i)
        row.switch = s
        row.page = Features.settings[s.key] and s.key
        panel.rows[i] = row
    end

    -- Last, home's own: how all of it looks, and this panel.
    panel.own = {}
    for i, p in ipairs({ { "appearance", "Appearance" }, { "home", "This Panel" } }) do
        local row = BuildRow(panel, #panel.rows + i)
        row.page = p[1]
        row.name:SetText(p[2] .. "  \226\128\186")
        row.toggle:Hide()
        row.word:ClearAllPoints()
        row.word:SetPoint("RIGHT")
        row.word:SetWidth(U(120))
        row.word:EnableMouse(false)
        panel.own[i] = row
    end

    panel.note = ns.Theme.Text(panel, 10, "textDim", "LEFT")
    panel.note:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", U(S.PAD), U(8))
    panel.note:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -U(S.PAD), U(8))
    panel.note:SetHeight(U(S.ROW_H))
    panel.note:SetWordWrap(false)

    panel:Hide()
    local special = _G.UISpecialFrames
    if type(special) == "table" then special[#special + 1] = "MyUIFeatures" end

    Features.panel = panel
    Features.summon = S.Attach({
        key = "features", title = "MyUI", home = true, summary = Features.Summary, frame = panel, header = header, dock = "left", order = 6,
        refresh = function() Features.Refresh() end,
        -- Every switch and the note, always.
        rowH = function() return U(S.ROW_H) end,
        chrome = function() return S.Height(0, false, false) end,
        want = RowsNow,
        min = RowsNow,
        show = function()
            panel:Show()
            Features.Refresh()
        end,
        hide = function()
            panel:Hide()
            Features.page = nil      -- opened again, it is home
        end,
    })
    return panel
end

function Features.Refresh()
    if not panel then return end
    local S = ns.Summon
    local open = Features.summon and Features.summon.open or false
    local page = Features.page and panel.pages[Features.page]
    local rows = open and not page
    for _, row in ipairs(panel.rows) do
        local s = row.switch
        local on = ns.Switches.On(s.key)
        local waiting, closed = Features.Waiting(s.key), Features.Closed(s.key) ~= nil
        row.toggle:Paint(on)
        row.name:SetText(s.label .. (row.page and "  \226\128\186" or ""))
        ns.Theme.Ink(row.name, on and "textPrimary" or "textDim")
        -- Stood down for another addon, and not set by the player: say which.
        local stood = not on and ns.Switches.Standing()[s.key]
        if stood and ns.db and ns.db.switches and ns.db.switches[s.key] ~= nil then stood = nil end
        row.state:SetText(waiting and "Reload" or stood or closed and "Open" or "")
        ns.Theme.Ink(row.state, waiting and "notifAmber" or closed and "accent" or "textDim")
        row.word:SetWidth(U(stood and 90 or (closed or waiting) and 50 or 1))
        row.word:EnableMouse(rows and closed)
        row.toggle:EnableMouse(rows)
        row:EnableMouse(rows)
        if page then row:Hide() else row:Show() end
    end
    for _, row in ipairs(panel.own) do
        row:EnableMouse(rows)
        if page then row:Hide() else row:Show() end
    end
    panel.own[1].state:SetText(ns.Theme.Chosen("palette").label)
    for _, p in pairs(panel.pages) do
        if p == page then p:Show() else p:Hide() end
    end
    if page then PaintPage(page, open) end
    local waiting = Features.WaitingCount()
    local title = "MyUI"
    if page then title = page.title elseif waiting > 0 then title = title .. (" \194\183 %d to reload"):format(waiting) end
    panel.__header.title:SetText(title)
    panel.note:SetText(page and PageHint(Features.page) or Features.Hint())
    S.Mouse(panel, open)
    panel:SetHeight(S.Height(RowsNow() * U(S.ROW_H), false, false))
    if open then S.Layout() end
end

function Features.Open()
    Features.Build()
    return Features.summon:Open()
end

function Features.Close()
    if Features.summon then Features.summon:Close("asked") end
    return true
end

function Features.Toggle()
    if Features.IsOpen() then return Features.Close() end
    return Features.Open()
end

function _G.MyUI_Features()
    Features.Toggle()
end
_G.BINDING_NAME_MYUI_FEATURES = "Toggle MyUI Home"

function Features.OnLogin()
    Features.Snapshot()
    -- Built now, not on first open: a panel left pinned comes back at login
    -- only if it is attached by then (Summon.Restore). Charon play: "the
    -- features panel did not stay after the reload despite being pinned".
    Features.Build()
    local d = CreateFrame("Frame", "MyUIFeaturesDriver", UIParent)
    d:RegisterEvent("UPDATE_BINDINGS")
    d:SetScript("OnEvent", function() Features.Refresh() end)
    Features.driver = d
end

ns.Features = Features

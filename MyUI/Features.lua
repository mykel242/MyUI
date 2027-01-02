-- MyUI :: Features.lua
-- The features panel: every switch (Switches.lua) as a row you click, on the
-- same grid as the other summoned panels.
--
-- 2026-11-26 (Mykel): "an in game panel (styled like the others) with on/off
-- switches for each feature so i can just click through many combinations
-- without typing a lot of slash commands".
--
-- A row is one switch: its name, and on (MyUI's) or off (Blizzard's). A
-- click flips it. Switches that touch protected frames apply on /reload;
-- those say "reload" until then, and the footer's reload button does it
-- (a click is a hardware event, so ReloadUI is allowed from it).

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

--- A click on a row: a closed panel opens; else the switch flips.
function Features.Click(key)
    local c = Features.Closed(key)
    if not c then return Features.Flip(key) end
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

local function BuildRow(parent, index)
    local S = ns.Summon
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(U(S.ROW_H))
    local top = S.Top(false) + (index - 1) * U(S.ROW_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", U(S.PAD), -top)
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -U(S.PAD), -top)
    row.dot = S.Dot(row)
    row.dot:SetPoint("LEFT")
    row.state = ns.Theme.Text(row, 10, "textDim", "RIGHT")
    row.state:SetPoint("RIGHT")
    row.state:SetWidth(U(130))
    row.state:SetWordWrap(false)
    row.name = ns.Theme.Text(row, 11, "textPrimary", "LEFT")
    row.name:SetPoint("LEFT", row.dot, "RIGHT", U(S.GAP), 0)
    row.name:SetPoint("RIGHT", row.state, "LEFT", -U(S.GAP), 0)
    row.name:SetWordWrap(false)
    row:RegisterForClicks("LeftButtonUp")
    row:SetScript("OnClick", function(self)
        if self.switch then Features.Click(self.switch.key) end
    end)
    -- What the switch does, on the line under the rows, while pointed at.
    row:SetScript("OnEnter", function(self)
        if self.switch and panel then
            local on = ns.Switches.On(self.switch.key)
            local stood = ns.Switches.Standing()[self.switch.key]
            panel.note:SetText(Features.Closed(self.switch.key) and (self.switch.closed or "Its panel is closed. Click to open it.")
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

--- A switch's state in a word.
function Features.Word(s, on)
    if s.tucks then return on and "Hidden" or "Shown" end
    if Features.Closed(s.key) then return "Closed" end
    return on and "On" or "Off"
end

-- The keys worth knowing, in this order; only the ones that are set.
Features.KEYS = { { "MYUI_PEEK", "Peek" }, { "MYUI_MAP", "Map" }, { "MYUI_QUESTS", "Quests" },
                  { "MYUI_CENTER", "Notifications" }, { "MYUI_SOCIAL", "Who's Online" }, { "MYUI_TALK", "Chat" } }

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
            says[#says + 1] = k[2] .. ": " .. key
        elseif i == 1 then
            return "No Peek key. Set one in Keybindings, under MyUI."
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
-- Appearance: a page of home's own, in place of the rows (Theme.lua)
-- ---------------------------------------------------------------------------

local function BuildChip(parent, what, e)
    local S, T = ns.Summon, ns.Theme
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(U(S.ROW_H - 4))
    b.back = T.Round(b, "trough", -4, 0, 3)
    b.text = T.Text(b, 10, "textPrimary", "CENTER")
    b.text:SetAllPoints()
    b.text:SetText(e.label)
    b.key = e.key
    b:SetScript("OnEnter", function(self) if not self.on then T.Ink(self.text, "accent") end end)
    b:SetScript("OnLeave", function(self) T.Ink(self.text, self.on and "onAccent" or "textPrimary") end)
    b:SetScript("OnClick", function(self)
        T.Set(what, self.key)
        Features.Refresh()
    end)
    return b
end

-- How many rows the page takes: a label, then its choices, for each.
local function LookRows()
    local n = 1
    for _, c in ipairs(ns.Theme.CHOICES) do n = n + 1 + math.ceil(#c.list / c.across) end
    return n
end

local function BuildLook()
    local S, T = ns.Summon, ns.Theme
    local look = CreateFrame("Frame", nil, panel)
    look:SetPoint("TOPLEFT", panel, "TOPLEFT", U(S.PAD), -S.Top(false))
    look:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -U(S.PAD), -S.Top(false))
    look:SetHeight(LookRows() * U(S.ROW_H))
    look.back = CreateFrame("Button", nil, look)
    look.back:SetPoint("TOPLEFT")
    look.back:SetPoint("TOPRIGHT")
    look.back:SetHeight(U(S.ROW_H))
    look.back.text = T.Text(look.back, 11, "accent", "LEFT")
    look.back.text:SetAllPoints()
    look.back.text:SetText("\226\128\185 Back")
    look.back:SetScript("OnClick", function() Features.Look(false) end)
    T.Hover(look.back, 2)
    look.chips = {}
    local y, gap = S.ROW_H, 4
    for _, c in ipairs(T.CHOICES) do
        local label = T.Text(look, 10, "textDim", "LEFT")
        label:SetPoint("BOTTOMLEFT", look, "TOPLEFT", 0, -U(y + S.ROW_H - 4))
        label:SetText(c.label)
        y = y + S.ROW_H
        local w = (S.WIDTH - 2 * S.PAD - (c.across - 1) * gap) / c.across
        for i, e in ipairs(c.list) do
            local b = BuildChip(look, c.key, e)
            local col = (i - 1) % c.across
            b:SetWidth(U(w))
            b:SetPoint("TOPLEFT", look, "TOPLEFT", U(col * (w + gap)), -U(y))
            look.chips[#look.chips + 1] = b
            b.what = c.key
            if col == c.across - 1 or i == #c.list then y = y + S.ROW_H end
        end
    end
    look:Hide()
    panel.look = look
end

--- Turn to the Appearance page, or back.
function Features.Look(on)
    Features.looking = on and true or false
    Features.Refresh()
end

local function PaintLook(open)
    local T = ns.Theme
    for _, b in ipairs(panel.look.chips) do
        b.on = T.Chosen(b.what).key == b.key
        b.back:Paint(b.on and "accent" or "trough")
        T.Ink(b.text, b.on and "onAccent" or "textPrimary")
        b:EnableMouse(open)
    end
    panel.look.back:EnableMouse(open)
end

-- Rows, the Appearance row and the status line; or the page and the line.
local function RowsNow()
    return (Features.looking and LookRows() or #ns.Switches.LIST + 1) + 1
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

    panel.rows = {}
    for i, s in ipairs(ns.Switches.LIST) do
        local row = BuildRow(panel, i)
        row.switch = s
        panel.rows[i] = row
    end

    -- Last of the rows: how all of it looks.
    local appearance = BuildRow(panel, #panel.rows + 1)
    appearance.name:SetText("Appearance")
    appearance.dot:Hide()
    appearance:SetScript("OnClick", function() Features.Look(true) end)
    panel.appearance = appearance
    BuildLook()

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
            Features.looking = false      -- opened again, it is home
        end,
    })
    return panel
end

function Features.Refresh()
    if not panel then return end
    local S = ns.Summon
    local open = Features.summon and Features.summon.open or false
    for _, row in ipairs(panel.rows) do
        local s = row.switch
        local on = ns.Switches.On(s.key)
        local waiting = Features.Waiting(s.key)
        row.dot:SetHue(on and "accent" or "textDim")
        row.name:SetText(s.label)
        ns.Theme.Ink(row.name, on and "textPrimary" or "textDim")
        -- Stood down for another addon, and not set by the player: say which.
        local stood = not on and ns.Switches.Standing()[s.key]
        if stood and ns.db and ns.db.switches and ns.db.switches[s.key] ~= nil then stood = nil end
        row.state:SetText(Features.Word(s, on) .. (stood and (" \194\183 " .. stood) or "")
                          .. (waiting and " \194\183 Reload" or ""))
        ns.Theme.Ink(row.state, waiting and "notifAmber"
                               or (on and not Features.Closed(s.key) and "textPrimary" or "textDim"))
        row:EnableMouse(open and not Features.looking)
        if Features.looking then row:Hide() else row:Show() end
    end
    local look = panel.appearance
    look.state:SetText(ns.Theme.Chosen("palette").label .. " \226\128\186")
    look:EnableMouse(open and not Features.looking)
    if Features.looking then look:Hide() panel.look:Show() else look:Show() panel.look:Hide() end
    PaintLook(open and Features.looking)
    local waiting = Features.WaitingCount()
    local title = "MyUI"
    if Features.looking then title = "Appearance" elseif waiting > 0 then title = title .. (" \194\183 %d to reload"):format(waiting) end
    panel.__header.title:SetText(title)
    panel.note:SetText(Features.looking and not ns.Theme.Has(ns.Theme.Chosen("font").file)
                       and "Restart the game once to see this font." or Features.Hint())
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

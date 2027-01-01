-- MyUI :: Center.lua
-- The notification centre. Round 5, 5a: "The center is the rail" -- not a
-- window that appears elsewhere, but the rail widening at the same anchor and
-- closing again.
--
-- It exists because the rail became lossy on purpose. Dots age out, the pool
-- has a ceiling, and the chat log is stowed -- so a whisper is a dot and
-- nothing else until something can show you what it said. The log has held
-- every one of them since it was built; this is the first thing that reads it.
--
-- Opened by a key rather than by clicking the rail. The rail gave up its
-- entire mouse surface so the left edge of the screen passes clicks to the
-- world, and a keybinding costs no pixels at all. Clicking a dot to open the
-- centre already filtered is the obvious next gesture and needs the rail to
-- take the mouse back, which is a decision worth making on its own.

local ADDON, ns = ...

local Scale, Palette = ns.Scale, ns.Palette
local U = function(v) return Scale.U(v) end

local Center = {}
ns.Center = Center

-- Round 005: on the summoned panels' grid (Summon.lua). Eight rows until
-- "+N more" opens the rest.
Center.ROW_H    = ns.Summon.ROW_H
Center.ROWS     = 8
Center.ROWS_ALL = ns.Summon.ROWS_MAX
Center.ROLLUP   = true   -- runs of the same thing read as one row

-- Allowed by Mykel in R3 (2026-11-14) as the palette's one recorded
-- exception (SPEC 7). Round 5 made the case: "SPEC 1 forbids fills
-- above 14% -- and twelve rows of 11pt over daylight terrain is unreadable at
-- 14%. So the center is a named exception: rgba(10,10,12,0.86). Defensible
-- because SPEC 1 governs the resting HUD, and the center only exists while
-- you're looking straight at it."
--
-- Deliberately NOT a palette entry. The palette is the resting HUD's thirteen
-- colours and a test asserts a fourteenth is an error; this is one surface
-- that exists only while summoned, and burying it in the palette would make it
-- look like something the HUD may draw at rest.
-- (Round 005: the surface lives in Summon.lua now, shared with the quest
-- list, so the two summoned panels cannot drift apart.)
Center.SURFACE = ns.Summon.SURFACE

-- The filter row: SPEC 6's five hues, by what each means. Violet leads
-- because whispers are the reason chat and the history are one view (SPEC 14).
Center.HUES = { "whispers", "loot", "quests", "gains", "attention" }

Center.HUE_OF = {
    whispers  = "violet",
    loot      = "blue",
    quests    = "amber",
    gains     = "green",
    attention = "orange",
}
-- On the panel: what is in them now (logins are violet too).
Center.SHOWN = { whispers = "people", attention = "alerts" }
Center.LABEL_OF = {}
for label, hue in pairs(Center.HUE_OF) do Center.LABEL_OF[hue] = label end

Center.filter = nil     -- nil is unfiltered

local panel

function Center.IsOpen()
    return panel ~= nil and panel:IsShown()
end

-- ---------------------------------------------------------------------------
-- Build
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- Loot leads to your bags -- by Blizzard's own button
-- ---------------------------------------------------------------------------
-- 2027-01-01 (Mykel): loot, the bags from its notification, then the item:
-- "MyUI has been blocked from an action only available to the Blizzard UI".
-- Bags opened by an addon's call are the addon's from then on, and using an
-- item in them is refused until a reload. So a secure button passes the
-- click to Blizzard's backpack button and no code of ours opens anything.
--
-- One button, laid over the row pointed at, out of combat: its parent is
-- UIParent and it is anchored there, because a secure button in the panel
-- would keep the panel from moving or closing in a fight.
local bags

--- Does this notification lead to the bags?
function Center.LeadsToBags(entry)
    if not entry then return false end
    return entry.kind == "blue" or (entry.kind == "orange" and tostring(entry.name or ""):lower():find("bag") ~= nil)
end

local function BagsOpen()
    for _, name in ipairs({ "ContainerFrameCombinedBags", "ContainerFrame1" }) do
        local f = _G[name]
        if f and f.IsShown and f:IsShown() then return true end
    end
    return false
end

function Center.DisarmBags()
    if not bags or InCombatLockdown() then return end
    if bags.row then bags.row.__hoverEdge:Hide() end
    bags.row = nil
    bags:Hide()
end

local function BuildBags()
    bags = CreateFrame("Button", "MyUIBagsClick", UIParent, "SecureActionButtonTemplate")
    bags:Hide()
    bags:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    bags:SetAttribute("useOnKeyDown", false)
    bags:SetAttribute("*clickbutton1", _G.MainMenuBarBackpackButton)
    -- Blizzard's button would close bags that are open: leave those be.
    bags:SetScript("PreClick", function(self)
        if not InCombatLockdown() then self:SetAttribute("*type1", not BagsOpen() and "click" or nil) end
    end)
    bags:SetScript("PostClick", function(self, button)
        local entry = self.row and self.row.entry
        if button == "RightButton" and entry then Center.ClickRow(entry, button) end
    end)
    bags:SetScript("OnEnter", function(self) if self.row then self.row.__hoverEdge:Show() end end)
    bags:SetScript("OnLeave", Center.DisarmBags)
    -- This event comes before the lockdown does.
    bags:RegisterEvent("PLAYER_REGEN_DISABLED")
    bags:SetScript("OnEvent", Center.DisarmBags)
    Center.bags = bags
end

--- Lay the button over a row that leads to the bags.
function Center.ArmBags(row)
    if InCombatLockdown() or not _G.MainMenuBarBackpackButton then return false end
    if not (row:IsShown() and Center.LeadsToBags(row.entry)) then return false end
    local l, b, w, h = row:GetRect()
    if type(l) ~= "number" or type(w) ~= "number" then return false end
    if not bags then BuildBags() end
    local s = row:GetEffectiveScale() / UIParent:GetEffectiveScale()
    bags.row = row
    bags:ClearAllPoints()
    bags:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l * s, b * s)
    bags:SetSize(w * s, h * s)
    bags:SetFrameStrata(row:GetFrameStrata())
    bags:SetFrameLevel(row:GetFrameLevel() + 10)
    bags:Show()
    -- The pointer gone before the button was there: nothing to leave.
    C_Timer.After(0.1, function()
        if bags:IsShown() and not bags:IsMouseOver() then Center.DisarmBags() end
    end)
    return true
end

local function BuildRow(parent, index)
    local S = ns.Summon
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(U(Center.ROW_H))
    local top = S.Top(true) + (index - 1) * U(Center.ROW_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", U(S.PAD), -top)
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -U(S.PAD), -top)
    row.dot = S.Dot(row)
    row.dot:SetPoint("LEFT")
    row.age = ns.Frames.Text(row, 10, "textDim", "RIGHT")
    row.age:SetPoint("RIGHT")
    row.age:SetWidth(U(28))
    row.count = ns.Frames.Text(row, 10, "textDim", "RIGHT")
    row.count:SetPoint("RIGHT", row.age, "LEFT", -U(S.GAP), 0)
    row.name = ns.Frames.Text(row, 11, "textPrimary", "LEFT")
    row.name:SetPoint("LEFT", row.dot, "RIGHT", U(S.GAP), 0)
    row.name:SetPoint("RIGHT", row.count, "LEFT", -U(S.GAP), 0)
    row.name:SetWordWrap(false)
    -- Round 005 play: "clicking on notifications does not seem to do much",
    -- and "a way to clear a single entry". Left acts on it; right clears it.
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        if self.entry then Center.ClickRow(self.entry, button) end
    end)
    ns.Frames.HoverEdge(row, 2)
    row:HookScript("OnEnter", Center.ArmBags)
    row:EnableMouse(false)
    row:Hide()
    return row
end

function Center.Build()
    if panel then
        return panel
    end
    local S = ns.Summon
    panel = CreateFrame("Frame", "MyUICenter", UIParent)
    ns.Summon.Depth(panel)
    panel:SetSize(U(S.WIDTH), U(200))
    -- Docked down the left with the chat panel (Summon.Layout).
    local d = S.DOCK.left
    panel:SetPoint(d.point, UIParent, d.point, U(d.x), U(d.y))

    local header = S.Chrome(panel, "Notifications")
    local items = { { key = nil, label = "All" } }
    for _, name in ipairs(Center.HUES) do
        local hue = Center.HUE_OF[name]
        items[#items + 1] = { key = hue, hue = ns.Toast.HUES[hue], label = Center.SHOWN[name] or name }
    end
    panel.chips = S.Filters(panel, items, function(hue)
        -- Picking the lit one again clears it (spelled out: `a and nil or
        -- b` cannot yield nil).
        if Center.filter == hue then Center.Filter(nil) else Center.Filter(hue) end
    end)
    for _, chip in ipairs(panel.chips) do chip.hue, chip.count = chip.key, chip.text end

    panel.rows = {}
    for i = 1, Center.ROWS_ALL do
        panel.rows[i] = BuildRow(panel, i)
    end

    -- Round 005 play: "the notification items need a way to be rolled up
    -- and cleared". Clear empties what the filter shows (all of it, or one
    -- hue); runs of the same thing are rolled into one row.
    S.Footer(panel, "Clear", function() Center.ClearShown() end,
             function() Center.expanded = not Center.expanded; Center.Refresh() end)

    panel:Hide()
    panel:HookScript("OnHide", Center.DisarmBags)

    -- Escape closes it, through Blizzard's own list rather than by grabbing
    -- the keyboard: taking keyboard focus for a read-only panel is how you
    -- swallow a keystroke someone needed.
    local special = _G.UISpecialFrames
    if type(special) == "table" then
        special[#special + 1] = "MyUICenter"
    end

    Center.panel = panel
    -- Round 005 play ("it seems stuck open"): it goes away by itself once
    -- you are done with it, unless pinned (Summon.lua).
    Center.summon = S.Attach({
        key = "history", title = "Notifications", summary = Center.Summary, peek = Center.Peek, frame = panel, header = header, dock = "left", order = 3,
        refresh = function() Center.Refresh() end,
        rowH = function() return U(Center.ROW_H) end,
        want = function() return math.min(#Center.Rows(Center.ROWS_ALL + 1), Center.ROWS_ALL) end,
        prefer = function() return Center.ROWS end,
        expanded = function() return Center.expanded end,
        show = function() panel:Show(); Center.Refresh() end,
        hide = function() panel:Hide() end,
    })
    return panel
end

-- ---------------------------------------------------------------------------
-- Contents
-- ---------------------------------------------------------------------------

--- What a row says about a run: "Online: Aria, Bren +3" for a run of the
-- same kind of notice, "Voidsteel Greaves" x3 for the same thing again.
local function RollKey(e)
    local name = tostring(e.name or "")
    local prefix, rest = name:match("^(.-):%s*(.+)$")
    if prefix then return e.kind .. "|" .. prefix, prefix, rest end
    return e.kind .. "|=" .. name, nil, name
end

--- The log, newest first, with runs rolled up (Center.ROLLUP).
function Center.Rows(limit)
    local Log = ns.Log
    local entries = (Log and Log.Filter and Log.Filter(Center.filter)) or {}
    local out = {}
    for _, e in ipairs(entries) do
        local key, prefix, rest = RollKey(e)
        local last = out[#out]
        if Center.ROLLUP and last and last.key == key then
            last.count = last.count + (e.count or 1)
            last.n = last.n + 1
            last.entries[#last.entries + 1] = e
            if prefix then last.parts[#last.parts + 1] = rest end
        else
            if limit and #out >= limit then break end
            out[#out + 1] = { key = key, kind = e.kind, at = e.at, name = e.name, sub = e.sub, quality = e.quality,
                              prefix = prefix, parts = { rest }, count = e.count or 1, n = 1,
                              entries = { e } }
        end
    end
    for _, r in ipairs(out) do
        if r.prefix and r.n > 1 then
            local shown = { r.parts[1], r.parts[2] }
            r.name = ("%s: %s"):format(r.prefix, table.concat(shown, ", "))
            if r.n > 2 then r.name = r.name .. (" +%d"):format(r.n - 2) end
            r.count = 1
        end
    end
    return out
end

--- What came in since the list was last up, for its bar.
function Center.Summary()
    local db = ns.Log and ns.Log.db
    if not db then return nil end
    local n, seen = 0, db.seen or 0
    for _, e in ipairs(db.entries or {}) do
        if (tonumber(e.at) or 0) > seen then n = n + 1 end
    end
    -- The latest by name, as its row has it, with its kind's mark.
    local last = Center.Rows(1)[1]
    if not last then return "Nothing yet", "textDim" end
    return tostring(last.name or ""), n == 0 and "textDim" or nil, ns.Toast.HUES[last.kind], n > 0 and n or nil,
           n > 0 and last.quality or nil
end

--- What a notification is, in a word.
function Center.WordOf(row)
    if row.kind == "violet" then
        if row.sub then return "Whisper" end
        if tostring(row.name or ""):find("^Online:") then return "Online" end
    end
    return ns.Toast.LABELS[row.kind] or ""
end

--- The latest few, for the card beside its bar: what is new, or with nothing
-- new the last ones.
function Center.Peek(limit)
    local db = ns.Log and ns.Log.db
    if not db then return {} end
    local now, out, rows = ns.Log.Now(), {}, Center.Rows(limit)
    local news = rows[1] and (tonumber(rows[1].at) or 0) > (db.seen or 0)
    for _, r in ipairs(rows) do
        local at = tonumber(r.at) or now
        if news and at <= (db.seen or 0) then break end
        out[#out + 1] = { mark = ns.Toast.HUES[r.kind], quality = r.quality,
                          text = tostring(r.name or "") .. ((r.count or 1) > 1 and (" x" .. r.count) or ""),
                          note = ("%s %s"):format(Center.WordOf(r), ns.Toast.FormatAge(now - at)) }
    end
    return out
end

--- Something was noted: the list, or its bar.
function Center.Changed()
    if Center.IsOpen() then Center.Refresh() else ns.Summon.PaintBar(Center.summon) end
end

function Center.Refresh()
    if not panel then
        return
    end
    if Center.IsOpen() and ns.Log and ns.Log.db then ns.Log.db.seen = ns.Log.Now() end
    local S = ns.Summon
    local Log = ns.Log
    local tally = (Log and Log.Tally and Log.Tally()) or {}
    local counts = { all = 0 }
    for hue, n in pairs(tally) do counts[hue] = n; counts.all = counts.all + n end
    local chosen = S.PaintFilters(panel, counts, Center.filter)
    panel.__header.title:SetText(chosen and ("Notifications \194\183 " .. chosen) or "Notifications")

    -- Its share of the column (Summon.Share): "+N more" only when it is full.
    local cap = math.min(S.Rows(Center.summon, Center.expanded and Center.ROWS_ALL or Center.ROWS),
                         Center.ROWS_ALL)
    local all = Center.Rows()
    local off = S.Scroll(Center.summon, #all, cap, Center.filter)
    local now = (Log and Log.Now and Log.Now()) or 0
    local shown = 0
    local open = Center.summon and Center.summon.open or false
    for i, row in ipairs(panel.rows) do
        local e = i <= cap and all[i + off]
        row.entry = e or nil
        row:EnableMouse(open and e ~= nil and e ~= false)
        if not e then
            row:Hide()
        else
            shown = i
            row:Show()
            row.dot:SetHue(ns.Toast.HUES[e.kind] or "textDim")
            row.name:SetText(tostring(e.name or ""))
            ns.Toast.Tint(row.name, e.quality)
            row.count:SetText((e.count or 1) > 1 and ("x" .. e.count) or "")
            row.age:SetText(ns.Toast.FormatAge(now - (tonumber(e.at) or now)))
        end
    end
    if shown == 0 then
        local row = panel.rows[1]
        row.dot:SetHue("textDim")
        row.name:SetText("Nothing yet")
        ns.Toast.Tint(row.name)
        row.count:SetText("")
        row.age:SetText("")
        row:Show()
        shown = 1
    end
    S.PaintMore(panel, math.max(0, #all - cap), Center.expanded)
    S.Mouse(panel, Center.IsOpen() or (Center.summon and Center.summon.open) or false)

    -- Only as tall as what it holds.
    panel:SetHeight(S.Height(shown * U(Center.ROW_H), true, true))
    if Center.summon and Center.summon.open then S.Layout() end
    -- The rows moved under the pointer: the button goes with its row.
    if bags and bags.row and not Center.ArmBags(bags.row) then Center.DisarmBags() end
end

--- Clear one row: the notification, or every one a rolled-up row holds.
function Center.Remove(row)
    local Log = ns.Log
    if not (Log and Log.db and row and row.entries) then return 0 end
    local gone = {}
    for _, e in ipairs(row.entries) do gone[e] = true end
    local kept, n = {}, 0
    for _, e in ipairs(Log.db.entries) do
        if gone[e] then n = n + 1 else kept[#kept + 1] = e end
    end
    Log.db.entries = kept
    Center.Refresh()
    return n
end

--- What a notification leads to: a whisper opens the reply, a login who's
-- online, a chat line the chat panel, a quest the quest list. Loot and full
-- bags lead to your bags, but not from here (Center.ArmBags). Anything else has nowhere to go and says so.
function Center.Act(row)
    local name = tostring(row.name or "")
    if row.kind == "violet" then
        if row.sub and ns.Chat then
            if ns.Talk and ns.Talk.Active() then ns.Talk.Open("whisper") end
            ns.Chat.Open(("/w %s "):format(row.sub))
            return "reply"
        elseif name:find("^Online:") and ns.Social and ns.Social.Open() then
            return "online"
        elseif ns.Talk and ns.Talk.Active() then
            ns.Talk.Open()
            return "chat"
        end
    elseif row.kind == "amber" and ns.Quests and ns.Quests.Active() then
        ns.Quests.Open()
        return "quests"
    end
    return nil
end

function Center.ClickRow(row, button)
    if button == "RightButton" then
        Center.Remove(row)
        return "cleared"
    end
    return Center.Act(row)
end

--- Empty what the filter shows: one hue, or everything.
function Center.ClearShown()
    local Log = ns.Log
    if not (Log and Log.db) then return 0 end
    local kept, n = {}, 0
    for _, e in ipairs(Log.db.entries) do
        if Center.filter ~= nil and e.kind ~= Center.filter then
            kept[#kept + 1] = e
        else
            n = n + 1
        end
    end
    Log.db.entries = kept
    Center.Refresh()
    return n
end

function Center.Filter(hue)
    Center.filter = hue
    Center.Refresh()
    return Center.filter
end

-- ---------------------------------------------------------------------------
-- Open and close
-- ---------------------------------------------------------------------------

Center.OFF = "notifications are off. Turn them on in MyUI home."
function Center.On()
    return not ns.Switches or ns.Switches.On("toasts")
end

function Center.Open(hue)
    if not ns.Extras() then
        return false, "notifications are an extra -- /myui extras on, then /reload"
    end
    if not Center.On() then return false, Center.OFF end
    local p = Center.Build()
    if not p then
        return false
    end
    if hue ~= nil then
        Center.filter = hue
    end
    Center.Refresh()
    return Center.summon:Open()
end

function Center.Close()
    if Center.summon then
        Center.summon:Close("asked")
    elseif panel then
        panel:Hide()
    end
    return true
end

function Center.Toggle(hue)
    if Center.IsOpen() then
        return Center.Close()
    end
    return Center.Open(hue)
end

function MyUI_Center()
    if not ns.Extras() then
        ns.Print("notifications are an extra -- /myui extras on, then /reload")
        return
    end
    if not Center.On() then ns.Print(Center.OFF) return end
    Center.Toggle()
end

_G.BINDING_NAME_MYUI_CENTER = "Toggle Notifications"

function Center.OnLogin()
    if ns.Extras() and Center.On() then Center.Enable() end
end

--- With the switch: the list, brought up when it was just turned on. Off, it
-- goes, folded too.
function Center.Enable(show)
    if not ns.Extras() then return end
    if ns.Log and ns.Log.db and not ns.Log.db.seen then ns.Log.db.seen = ns.Log.Now() end
    Center.Build()
    if show then Center.summon:Present() end
end

function Center.Disable()
    if Center.summon then Center.summon:Close("asked") end
end
ns.Center = Center

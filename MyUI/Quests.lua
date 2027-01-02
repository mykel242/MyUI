-- MyUI :: Quests.lua
-- Round 005 (Mykel: "the quest tracker, map, and chat frames are my biggest
-- pet peeves"). Blizzard's objective tracker is replaced by two things:
--
--   * TOASTS. Progress arrives as it happens -- "Boars slain: 4/10", then
--     "<quest> -- ready to turn in" -- in amber, the quest hue, and goes away
--     on its own. Accepting and turning in a quest toast too.
--   * THE LIST, on demand. A key (MyUI -> Toggle Quests), /myui
--     quests, or peek: one compact line per quest with its status and a
--     hairline progress bar; hover one for its objectives. Left-click points
--     the waypoint arrow at it (that quest also shows what is left of it);
--     right-click opens it on the map. Combat puts it away.
--
-- Behind the "quests" switch (Switches.lua): off gives Blizzard's tracker
-- back and stops all of this.
--
-- Nothing here is a unit or cooldown value: quest progress is plain Lua, and
-- RULES.md leaves it alone. Every API goes through Sources.API, so a renamed
-- one goes quiet instead of erroring.

local ADDON, ns = ...

local Scale = ns.Scale
local U = function(v) return Scale.U(v) end

local Quests = {}
ns.Quests = Quests

Quests.SETTLE  = 0.25    -- QUEST_LOG_UPDATE comes in bursts; read once after
Quests.WIDTH   = ns.Summon.WIDTH
Quests.MAX_ALL = 12       -- with nothing tracked, the first quests in the log
-- Where Blizzard's tracker sat: the right edge, below the minimap's place.
Quests.ANCHOR  = { point = "TOPRIGHT", x = -24, y = -200 }

local function API(path, ...)
    return ns.Sources.API(path, ...)
end

-- Sources.API keeps three returns; these readers need all of them
-- (GetGuildRosterInfo, GetAchievementCriteriaInfo).
local function APIN(name, ...)
    local fn = _G[name]
    if type(fn) ~= "function" then return nil end
    local r = { pcall(fn, ...) }
    if not r[1] then return nil end
    return unpack(r, 2, table.maxn(r))
end

-- ---------------------------------------------------------------------------
-- Reading the quest log
-- ---------------------------------------------------------------------------

--- One quest's state: title, complete, and its objectives (text, done, have, need).
function Quests.Read(questID)
    local q = { id = questID, objectives = {} }
    q.title = API("C_QuestLog.GetTitleForQuestID", questID) or ("Quest " .. tostring(questID))
    q.complete = (API("C_QuestLog.ReadyForTurnIn", questID) or API("C_QuestLog.IsComplete", questID)) == true
    q.click = q.complete and Quests.IsAutoComplete(questID)
    local objs = API("C_QuestLog.GetQuestObjectives", questID)
    if type(objs) == "table" then
        for i, o in ipairs(objs) do
            local bar = o.type == "progressbar"
            q.objectives[i] = {
                text = type(o.text) == "string" and o.text or "",
                done = o.finished == true,
                -- A progress bar's numbers are not its percentage (round
                -- 005 play: "Twilight's Blade disrupted (7%) 0%").
                have = bar and tonumber(API("GetQuestProgressBarPercent", questID))
                       or tonumber(o.numFulfilled) or 0,
                need = bar and 100 or tonumber(o.numRequired) or 0,
                bar  = bar,
            }
        end
    end
    return q
end

-- Some quests have nobody to go back to: Blizzard's tracker says "click to
-- complete". Others are offered there. With the tracker put away the list has
-- to do both (Mykel, 2027-01-01: found "by accident while toggling things").
function Quests.IsAutoComplete(questID)
    local i = API("C_QuestLog.GetLogIndexForQuestID", questID)
    local info = i and API("C_QuestLog.GetInfo", i)
    return type(info) == "table" and info.isAutoComplete == true
end

--- The quests Blizzard's tracker is offering.
function Quests.Offers()
    local out = {}
    for i = 1, tonumber((API("GetNumAutoQuestPopUps"))) or 0 do
        local id, kind = APIN("GetAutoQuestPopUp", i)
        if type(id) == "number" and kind == "OFFER" then out[#out + 1] = id end
    end
    return out
end

--- Blizzard's own window for it: finish the quest, or take it.
function Quests.Dialog(questID, offer)
    if InCombatLockdown() then
        ns.Print("the quest window waits until the fight is over")
        return "combat"
    end
    API(offer and "ShowQuestOffer" or "ShowQuestComplete", questID)
    API("RemoveAutoQuestPopUp", questID)
    Quests.HideCard()
    Quests.Refresh()
    return offer and "offer" or "complete"
end

--- Every quest in the log (headers and hidden ones skipped), by id.
function Quests.All()
    local out, order = {}, {}
    local n = API("C_QuestLog.GetNumQuestLogEntries") or 0
    for i = 1, n do
        local info = API("C_QuestLog.GetInfo", i)
        if type(info) == "table" and not info.isHeader and not info.isHidden and info.questID then
            out[info.questID] = true
            order[#order + 1] = info.questID
        end
    end
    return out, order
end

--- What the list shows: the tracked quests, or the first few in the log.
function Quests.Shown()
    local ids = {}
    local n = API("C_QuestLog.GetNumQuestWatches") or 0
    for i = 1, n do
        local id = API("C_QuestLog.GetQuestIDForQuestWatchIndex", i)
        if id then ids[#ids + 1] = id end
    end
    if #ids == 0 then
        local _, order = Quests.All()
        for i = 1, math.min(#order, Quests.MAX_ALL) do ids[i] = order[i] end
    end
    return ids
end

-- ---------------------------------------------------------------------------
-- Kinds (round 005 play: "toast style filters for the quest tracker -- so I
-- can see the various types of tracked quests, events, achievements ...
-- world quests and temporary events")
-- ---------------------------------------------------------------------------

Quests.KINDS = { "quest", "world", "event", "achievement" }
Quests.KIND_LABEL = { quest = "quests", world = "world quests", event = "events", achievement = "achievements" }

--- A quest's kind: a world quest, an event (a bonus objective or other
-- area task -- here while you are), or an ordinary quest.
function Quests.Kind(questID, info)
    if API("C_QuestLog.IsWorldQuest", questID) == true then return "world" end
    if info and info.isTask then return "event" end
    if API("C_QuestLog.IsQuestTask", questID) == true then return "event" end
    return "quest"
end

--- The achievements you track.
function Quests.TrackedAchievements()
    local E = _G.Enum and _G.Enum.ContentTrackingType
    local ids = E and E.Achievement and API("C_ContentTracking.GetTrackedIDs", E.Achievement)
    if type(ids) ~= "table" then
        local a, b, c, d, e = API("GetTrackedAchievements")
        ids = { a, b, c, d, e }
    end
    local out = {}
    for _, id in ipairs(ids) do if type(id) == "number" then out[#out + 1] = id end end
    return out
end

--- An achievement in a quest's shape: its name and its criteria.
function Quests.ReadAchievement(id)
    local _, name, _, completed = APIN("GetAchievementInfo", id)
    local q = { id = id, achievement = true, title = type(name) == "string" and name or ("Achievement " .. id),
                complete = completed == true, objectives = {} }
    local n = API("GetAchievementNumCriteria", id) or 0
    for i = 1, n do
        local text, _, done, have, need = APIN("GetAchievementCriteriaInfo", id, i)
        have, need = tonumber(have) or 0, tonumber(need) or 0
        if need > 1 and type(text) == "string" then text = ("%d/%d %s"):format(have, need, text) end
        q.objectives[i] = { text = type(text) == "string" and text or "", done = done == true,
                            have = done and math.max(need, 1) or have, need = math.max(need, 1) }
    end
    return q
end

--- Everything the list can show, each with its kind: tracked quests (or the
-- log's first few when none are), tracked world quests, the events where
-- you are, and tracked achievements.
function Quests.Items()
    local items, seen = {}, {}
    local function add(kind, id, offer)
        local key = kind == "achievement" and ("a" .. id) or id
        if seen[key] then return end
        seen[key] = true
        items[#items + 1] = { kind = kind, id = id, offer = offer }
    end
    for _, id in ipairs(Quests.Offers()) do add("quest", id, true) end
    local info = {}
    local n = API("C_QuestLog.GetNumQuestLogEntries") or 0
    for i = 1, n do
        local e = API("C_QuestLog.GetInfo", i)
        if type(e) == "table" and e.questID then info[e.questID] = e end
    end
    local watched = 0
    for i = 1, API("C_QuestLog.GetNumQuestWatches") or 0 do
        local id = API("C_QuestLog.GetQuestIDForQuestWatchIndex", i)
        if id then add(Quests.Kind(id, info[id]), id); watched = watched + 1 end
    end
    for i = 1, API("C_QuestLog.GetNumWorldQuestWatches") or 0 do
        local id = API("C_QuestLog.GetQuestIDForWorldQuestWatchIndex", i)
        if id then add("world", id) end
    end
    -- Events are here while you are: every area task in the log.
    for id, e in pairs(info) do
        if e.isTask and not e.isHidden then add(Quests.Kind(id, e), id)
        -- To be finished from the list: there whether tracked or not.
        elseif e.isAutoComplete and not e.isHidden and not e.isHeader and API("C_QuestLog.IsComplete", id) == true then
            add(Quests.Kind(id, e), id)
        end
    end
    if watched == 0 then
        local _, order = Quests.All()
        local shown = 0
        for _, id in ipairs(order) do
            if shown >= Quests.MAX_ALL then break end
            local kind = Quests.Kind(id, info[id])
            if kind == "quest" then add(kind, id); shown = shown + 1 end
        end
    end
    for _, id in ipairs(Quests.TrackedAchievements()) do add("achievement", id) end
    return items
end

--- An objective as one line. Progress bars carry a percentage and often no
-- text of their own.
function Quests.ObjectiveText(o, title)
    if o.bar then
        -- Blizzard's text often carries the percentage already.
        if o.text:find("%", 1, true) then return o.text end
        local text = o.text ~= "" and o.text or title
        return ("%s %d%%"):format(text, o.have)
    end
    if o.text ~= "" then return o.text end
    return ("%d/%d"):format(o.have, o.need)
end

-- ---------------------------------------------------------------------------
-- Toasts: what changed since the last read
-- ---------------------------------------------------------------------------

Quests.snapshot = {}     -- questID -> { complete, have = { [i] = n }, done = { [i] = bool } }
Quests.primed = false

local function Snap(q)
    local s = { complete = q.complete, have = {}, done = {} }
    for i, o in ipairs(q.objectives) do s.have[i], s.done[i] = o.have, o.done end
    return s
end

local function Say(text)
    if ns.Toast and ns.Toast.Add then ns.Toast.Add("amber", text) end
end

--- Read the whole log and toast what moved. The first read only records.
-- Returns the lines it toasted (for tests and /myui quests).
function Quests.Scan()
    local said = {}
    local present = Quests.All()
    local snap = Quests.snapshot
    for id in pairs(present) do
        local q = Quests.Read(id)
        local old = snap[id]
        if old and Quests.primed then
            for i, o in ipairs(q.objectives) do
                local moved = o.have > (old.have[i] or 0) or (o.done and not old.done[i])
                if moved and not q.complete then
                    said[#said + 1] = Quests.ObjectiveText(o, q.title)
                end
            end
            if q.complete and not old.complete then
                said[#said + 1] = (q.click and "%s -- done: finish it from your quest list"
                                   or "%s -- ready to turn in"):format(q.title)
            end
        end
        snap[id] = Snap(q)
    end
    for id in pairs(snap) do
        if not present[id] then snap[id] = nil end
    end
    Quests.primed = true
    for _, line in ipairs(said) do Say(line) end
    -- Kept current even when closed: peek shows it without opening it.
    Quests.Refresh()
    return said
end

local pending = false
local function Soon()
    if pending then return end
    pending = true
    C_Timer.After(Quests.SETTLE, function()
        pending = false
        if Quests.Active() then Quests.Scan() end
    end)
end

-- ---------------------------------------------------------------------------
-- The list
-- ---------------------------------------------------------------------------

-- Round 005 play (Mykel: "something more compact but with an easy to see
-- status -- details called up rather than all listed"). One line per quest:
-- its title, a status at the right edge (18/20, 35%, ready) and a hairline
-- progress bar under it, the bars' own grammar. Only the waypoint quest
-- shows what is left of it; any other quest's objectives come up on hover,
-- in a card to the left.

-- Second pass (round 005 play): more air between lines; counts only on the
-- waypoint quest ("the numbers are noise unless we have pinned something");
-- "+N more" opens the whole list and "fewer" closes it again.
-- Third pass: the history's surface and header (Summon.lua) so the two
-- summoned panels match -- left-aligned rows, pin and close -- and the same
-- going-away: by itself once you are done with it, unless pinned.
Quests.ROW      = ns.Summon.ROW_H + 4   -- title, a gap, the bar, a gap
Quests.SHORT  = 25      -- a run's row with no bar under it
Quests.DETAIL   = 18     -- one objective line
Quests.STATUS_W = 72
Quests.BAR_H    = 2
Quests.MAX_QUESTS = 8
Quests.MAX_ALL_ROWS = 30 -- the whole list, opened
Quests.CARD_W   = 300
Quests.CARD_LINES = 10
Quests.FILTER_H = ns.Summon.FILTER_H
-- Each kind's square, the history's grammar.
Quests.HUE = { quest = "notifAmber", world = "notifBlue", event = "notifGreen", achievement = "notifViolet" }
Quests.DOT = ns.Summon.DOT

local frame, rows, details, card = nil, {}, {}, nil
local srows = {}         -- the scenario's: its name, then its goals

local function Inner()
    return U(Quests.WIDTH - 2 * ns.Summon.PAD)
end

--- How far along a quest is, 0..1, and its count for when it is pinned.
function Quests.Progress(q)
    if q.complete then return 1, "Ready" end
    local have, need, n = 0, 0, 0
    for _, o in ipairs(q.objectives) do
        local want = o.bar and 100 or math.max(o.need, 1)
        have = have + math.min(o.done and want or o.have, want)
        need = need + want
        n = n + 1
    end
    if need == 0 then return 0, "" end
    local frac = have / need
    local only = n == 1 and q.objectives[1]
    if only and not only.bar and only.need > 1 then
        return frac, ("%d/%d"):format(only.have, only.need)
    end
    return frac, ("%d%%"):format(math.floor(frac * 100 + 0.5))
end

local function Row()
    local r = CreateFrame("Button", nil, frame)
    r:SetSize(Inner(), U(Quests.ROW))
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.status = ns.Theme.Text(r, 10, "textDim", "RIGHT")
    r.status:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, -U(3))
    r.status:SetWidth(U(Quests.STATUS_W))
    r.text = ns.Theme.Text(r, 11, "textPrimary", "LEFT")
    r.text:SetWordWrap(false)
    r.dot = ns.Summon.Dot(r)
    r.dot:SetPoint("RIGHT", r.text, "LEFT", -U(ns.Summon.GAP), 0)     -- the middle of its line
    r.trough = r:CreateTexture(nil, "BACKGROUND", nil, 1)
    ns.Theme.Fill(r.trough, "trough")
    r.trough:SetHeight(U(Quests.BAR_H))
    r.trough:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, U(4))
    r.trough:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, U(4))
    r.fill = r:CreateTexture(nil, "ARTWORK")
    r.fill:SetHeight(U(Quests.BAR_H))
    r.fill:SetPoint("BOTTOMLEFT", r.trough, "BOTTOMLEFT", 0, 0)
    r:SetScript("OnClick", function(self, button)
        if self.more then Quests.SetExpanded(not Quests.expanded)
        elseif self.achievementID then Quests.ClickAchievement(self.achievementID, button)
        elseif self.line and self.line.offer then Quests.Dialog(self.questID, true)
        elseif self.questID then Quests.Click(self.questID, button) end
    end)
    r:SetScript("OnEnter", function(self) if self.line then Quests.ShowCard(self) end end)
    r:SetScript("OnLeave", function() Quests.HideCard() end)
    ns.Theme.Hover(r, 3)
    r:EnableMouse(false)
    r:Hide()
    return r
end

local function RowAt(i)
    if not rows[i] then rows[i] = Row() end
    return rows[i]
end

local function Detail()
    local d = ns.Theme.Text(frame, 10, "textDim", "LEFT")
    d:SetWordWrap(false)
    d:Hide()
    return d
end

local function BuildCard()
    card = CreateFrame("Frame", "MyUIQuestCard", UIParent)
    ns.Summon.Depth(card, 20)
    card:SetWidth(U(Quests.CARD_W))
    ns.Summon.Surface(card)
    card.lines = {}
    local pad = ns.Summon.PAD
    for i = 1, Quests.CARD_LINES do
        local l = ns.Theme.Text(card, i == 1 and 11 or 10, i == 1 and "textPrimary" or "textDim", "LEFT")
        l:SetWidth(U(Quests.CARD_W - 2 * pad))
        -- The title may take two lines rather than lose its end.
        l:SetWordWrap(i == 1)
        if i == 1 and l.SetMaxLines then l:SetMaxLines(2) end
        card.lines[i] = l
    end
    card:Hide()
    Quests.card = card
end

local function SetMouse(on)
    local h = frame and frame.__header
    if h then
        h.close:EnableMouse(on)
    end
    for _, r in ipairs(rows) do r:EnableMouse(on and r.line ~= nil) end
    for _, r in ipairs(srows) do r:EnableMouse(on and r.line ~= nil) end
    if frame then ns.Summon.Mouse(frame, on) end
end

local function Build()
    if frame then
        if not ns.Registry.Get("QuestList") then ns.Registry.Add("QuestList", frame, 0) end
        frame:Show()
        return frame
    end
    frame = CreateFrame("Frame", "MyUIQuestList", UIParent)
    ns.Summon.Depth(frame)
    frame:SetSize(U(Quests.WIDTH), U(ns.Summon.HEADER_H + Quests.ROW))
    local a = Quests.ANCHOR
    frame:SetPoint(a.point, UIParent, a.point, U(a.x), U(a.y))
    local header = ns.Summon.Chrome(frame, "Quests")
    -- The filters, on the shared grid: all, then each kind's square and count.
    local items = { { key = nil, label = "All" } }
    for _, k in ipairs(Quests.KINDS) do
        items[#items + 1] = { key = k, hue = Quests.HUE[k], label = Quests.KIND_LABEL[k] }
    end
    frame.chips = ns.Summon.Filters(frame, items, function(k)
        if Quests.filter == k then Quests.Filter(nil) else Quests.Filter(k) end
    end)
    ns.Summon.Footer(frame, nil, nil, function() Quests.SetExpanded(not Quests.expanded) end)
    for i = 1, Quests.MAX_QUESTS + 1 do RowAt(i) end
    for i = 1, 8 do details[i] = Detail() end
    BuildCard()
    Quests.frame, Quests.rows, Quests.details = frame, rows, details
    ns.Registry.Add("QuestList", frame, 0)
    Quests.summon = ns.Summon.Attach({
        key = "quests", title = "Quests", summary = function() return Quests.Summary() end,
        peek = function(n) return Quests.Peek(n) end,
        scrolled = function() Quests.HideCard() end, entry = "QuestList", frame = frame, header = header, dock = "right", order = 1,
        refresh = function() Quests.Refresh() end,
        rowH = function() return U(Quests.ROW) end,
        -- The waypoint quest's objectives are chrome: they show whatever
        -- the share.
        chrome = function() return ns.Summon.Height(Quests.PinnedHeight() + Quests.ScenarioHeight(), true, true) end,
        above = function() return Quests.ScenarioHeight() end,
        want = function() return math.min(select(3, Quests.Lines()), Quests.MAX_ALL_ROWS) end,
        prefer = function() return Quests.MAX_QUESTS end,
        expanded = function() return Quests.expanded end,
        show = function()
            Quests.open = true
            Quests.Refresh()
            SetMouse(true)
            ns.Reveal.Claim("quests")
        end,
        hide = function()
            Quests.open = false
            Quests.HideCard()
            SetMouse(false)
            ns.Reveal.Release("quests")
        end,
    })
    SetMouse(false)
    return frame
end

--- What the list shows now, in order: the waypoint quest first (pinned: its
-- count and what is left of it), then the ones ready to turn in, then the
-- rest. Returns the lines, how many more there are than show, and the total.
function Quests.Lines()
    local tracked = API("C_SuperTrack.GetSuperTrackedQuestID")
    local first, ready, rest = {}, {}, {}
    -- The run you are in is one of the events.
    local run = Quests.scenario and 1 or nil
    Quests.counts = { all = run or 0, event = run }
    for _, item in ipairs(Quests.Items()) do
        Quests.counts[item.kind] = (Quests.counts[item.kind] or 0) + 1
        Quests.counts.all = Quests.counts.all + 1
    end
    for _, item in ipairs(Quests.Items()) do
      if Quests.filter == nil or Quests.filter == item.kind then
        local id = item.id
        local q = item.kind == "achievement" and Quests.ReadAchievement(id) or Quests.Read(id)
        local frac, status = Quests.Progress(q)
        local line = { q = q, kind = item.kind, text = q.title, frac = frac, status = status,
                       questID = item.kind ~= "achievement" and id or nil,
                       achievementID = item.kind == "achievement" and id or nil }
        line.offer = item.offer
        if item.offer then line.status = "Accept" elseif q.click then line.status = "Finish" end
        if item.offer or q.click then
            line.colour = "notifAmber"
            ready[#ready + 1] = line
        elseif item.kind ~= "achievement" and id == tracked then
            line.colour, line.pinned, line.expand = "notifAmber", true, not q.complete
            first[#first + 1] = line
        elseif q.complete then
            line.colour = "notifGreen"
            ready[#ready + 1] = line
        else
            line.colour = "textPrimary"
            rest[#rest + 1] = line
        end
      end
    end
    local lines = {}
    for _, group in ipairs({ first, ready, rest }) do
        for _, l in ipairs(group) do lines[#lines + 1] = l end
    end
    local total = #lines
    local cap = Quests.expanded and Quests.MAX_ALL_ROWS or Quests.MAX_QUESTS
    -- Its share of the column (Summon.Share: the pinned quest's objectives
    -- counted as chrome), else as many as fit, then "+N more".
    local alloc = Quests.summon and Quests.summon.alloc
    local fit = alloc and math.huge or ns.Summon.FitRows(Quests.summon, U(Quests.ROW), true, true)
    if alloc then cap = math.max(1, math.min(alloc, Quests.MAX_ALL_ROWS)) end
    Quests.pinnedLeft = 0
    do
        local pinned = lines[1] and lines[1].expand and lines[1].q
        if pinned then
            for _, o in ipairs(pinned.objectives) do if not o.done then Quests.pinnedLeft = Quests.pinnedLeft + 1 end end
        end
    end
    if fit ~= math.huge then
        local pinned = lines[1] and lines[1].expand and lines[1].q
        if pinned then
            local left = 0
            for _, o in ipairs(pinned.objectives) do if not o.done then left = left + 1 end end
            fit = fit - math.ceil((left * Quests.DETAIL + 6) / Quests.ROW)
        end
        cap = math.max(1, math.min(cap, fit))
    end
    local more = math.max(0, #lines - cap)
    local off = ns.Summon.Scroll(Quests.summon, #lines, cap, Quests.filter)
    if off > 0 then for i = 1, total do lines[i] = lines[i + off] end end
    for i = #lines, cap + 1, -1 do lines[i] = nil end
    return lines, more, total
end

--- The waypoint quest's objectives, in UI units (0 for none).
function Quests.PinnedHeight()
    local left = Quests.pinnedLeft or 0
    if left == 0 then return 0 end
    return math.ceil((left * Quests.DETAIL + 6) / Quests.ROW) * U(Quests.ROW)
end

--- Show one kind only (nil: everything).
function Quests.Filter(kind)
    Quests.filter = kind
    Quests.HideCard()
    Quests.Refresh()
    return Quests.filter
end

function Quests.PaintChips()
    if not frame then return nil end
    return ns.Summon.PaintFilters(frame, Quests.counts or {}, Quests.filter)
end

--- "+N more" opens the whole list; "fewer" closes it.
function Quests.SetExpanded(on)
    Quests.expanded = on and true or nil
    Quests.HideCard()
    Quests.Refresh()
    return Quests.expanded == true
end

--- The scenario's room over the quests (0 outside one).
function Quests.ScenarioHeight()
    local s = Quests.scenario
    if not s then return 0 end
    local h = U(Quests.SHORT + 6)
    for _, g in ipairs(s.goals) do h = h + U(g.frac and Quests.ROW or Quests.SHORT) end
    return h
end

--- The instance you are in, over the quests: its name and tier, then each
-- goal with its count and a bar. All of it, always: it does not scroll.
function Quests.PaintScenario()
    local s = Quests.scenario
    local pad, indent = ns.Summon.PAD, Quests.DOT + ns.Summon.GAP
    local y = ns.Summon.Top(true)
    local function Put(i, text, status, tall)
        local r = srows[i]
        if not r then
            r = Row()
            srows[i] = r
        end
        -- Room for a bar only where there is one.
        local h = U(tall and Quests.ROW or Quests.SHORT)
        r:SetHeight(h)
        r.status:SetWidth(U(math.max(92, 8 * #status)))
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", frame, "TOPLEFT", U(pad), -y)
        r.text:ClearAllPoints()
        r.text:SetPoint("TOPLEFT", r, "TOPLEFT", U(indent), -U(3))
        -- As much room as the status leaves.
        if status ~= "" then r.text:SetPoint("TOPRIGHT", r.status, "TOPRIGHT", -U(8 + 8 * #status), 0)
        else r.text:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, -U(3)) end
        r.text:SetText(text)
        r.status:SetText(status)
        r.status:Show()
        r.trough:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", U(indent), U(4))
        r.trough:Hide(); r.fill:Hide(); r.dot:Hide()
        r:Show()
        y = y + h
        return r
    end
    if s then
        local r = Put(1, s.name, ns.Scenario.Note(s))
        r.dot:SetHue(Quests.HUE.event)
        r.dot:Show()
        ns.Theme.Ink(r.text, "textPrimary")
        ns.Theme.Ink(r.status, s.complete and "notifGreen" or "notifAmber")
        r.line = { q = { title = s.name, objectives = {}, notes = s.notes } }
        for i, g in ipairs(s.goals) do
            r = Put(i + 1, g.text, g.status, g.frac)
            local hue = g.done and "notifGreen" or g.failed and "danger" or "textPrimary"
            ns.Theme.Ink(r.text, g.done and "textDim" or hue)
            ns.Theme.Ink(r.status, hue)
            if g.frac then
                ns.Theme.Fill(r.fill, g.timed and "notifAmber" or "accent")
                r.fill:SetWidth(math.max((Inner() - U(indent)) * g.frac, 0.01))
                r.trough:Show(); r.fill:Show()
            end
            r.line = { q = { title = g.text, objectives = {} } }
        end
        if not frame.under then frame.under = ns.Summon.Hairline(frame, "trough") end
        frame.under:ClearAllPoints()
        frame.under:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
        frame.under:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -y)
        -- Between it and the quests, when there are any.
        if (Quests.total or 0) > 0 then frame.under:Show() else frame.under:Hide() end
    elseif frame.under then
        frame.under:Hide()
    end
    for i = s and #s.goals + 2 or 1, #srows do
        srows[i].line = nil
        srows[i]:Hide()
    end
end

function Quests.ScenarioRows() return unpack(srows) end

--- Once a second while something in it counts down.
function Quests.Tick()
    if Quests.ticking or not (Quests.scenario and Quests.scenario.timed) then return end
    Quests.ticking = true
    C_Timer.After(1, function()
        Quests.ticking = nil
        if not (Quests.Active() and frame) then return end
        local had = Quests.ScenarioHeight()
        Quests.scenario = ns.Scenario.Read()
        if Quests.ScenarioHeight() ~= had then return Quests.Refresh() end
        Quests.PaintScenario()
        ns.Summon.PaintBar(Quests.summon)      -- nothing unless folded
        Quests.Tick()
    end)
end

local looking = false
--- The scenario moved: say what was met, and draw it. Its events come in
-- bursts too.
function Quests.ScenarioSoon()
    if looking then return end
    looking = true
    C_Timer.After(Quests.SETTLE, function()
        looking = false
        if not Quests.Active() then return end
        for _, text in ipairs(ns.Scenario.Met(ns.Scenario.Read())) do Say("Done: " .. text) end
        Quests.Refresh()
    end)
end

local function Paint(r, l)
    r.text:ClearAllPoints()
    -- The kind's square leads, as in the history.
    if l.kind then
        r.dot:SetHue(Quests.HUE[l.kind] or "textDim")
        r.dot:Show()
        r.text:SetPoint("TOPLEFT", r, "TOPLEFT", U(Quests.DOT + ns.Summon.GAP), -U(3))
    else
        r.dot:Hide()
        r.text:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -U(3))
    end
    -- Only a pinned quest carries a count; the rest read across.
    local act = l.offer or (l.q and l.q.click)
    if l.pinned or act or (l.q and l.q.complete) then
        r.text:SetPoint("TOPRIGHT", r.status, "TOPLEFT", -U(8), 0)
        r.status:SetText(l.q.complete and not act and "Ready" or l.status)
        ns.Theme.Ink(r.status, act and "notifAmber" or l.q.complete and "notifGreen" or "textDim")
        r.status:Show()
    else
        r.text:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, -U(3))
        r.status:Hide()
    end
    r.text:SetText(l.text)
    ns.Theme.Ink(r.text, l.colour)
end

function Quests.Refresh()
    if not frame then return end
    Quests.scenario = ns.Scenario.Read()
    local lines, more, total = Quests.Lines()
    Quests.total = total
    local pad = ns.Summon.PAD
    local chosen = Quests.PaintChips()
    frame.__header.title:SetText(chosen and ("Quests \194\183 " .. chosen) or "Quests")
    Quests.PaintScenario()
    Quests.Tick()
    local y, d = ns.Summon.Top(true) + Quests.ScenarioHeight(), 0
    local function Place(r)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", frame, "TOPLEFT", U(pad), -y)
        r:Show()
        y = y + U(Quests.ROW)
    end
    local used = 0
    for i, l in ipairs(lines) do
        local r = RowAt(i)
        used = i
        Paint(r, l)
        ns.Theme.Fill(r.fill, l.q.complete and not l.q.click and "notifGreen" or ((l.pinned or l.q.click) and "notifAmber" or "fill"))
        r.fill:SetWidth(math.max(Inner() * l.frac, 0.01))
        r.fill:Show()
        r.trough:Show()
        r.questID, r.achievementID, r.line, r.more = l.questID, l.achievementID, l, nil
        Place(r)
        if l.expand then
            for _, o in ipairs(l.q.objectives) do
                if not o.done and d < #details then
                    d = d + 1
                    local t = details[d]
                    t:ClearAllPoints()
                    -- Under the title's text, past its square.
                    local indent = Quests.DOT + ns.Summon.GAP
                    t:SetPoint("TOPLEFT", frame, "TOPLEFT", U(pad + indent), -y)
                    t:SetWidth(Inner() - U(indent))
                    t:SetText(Quests.ObjectiveText(o, l.q.title))
                    t:Show()
                    y = y + U(Quests.DETAIL)
                end
            end
            y = y + U(6)
        end
    end
    -- "+N more" / "fewer" in the footer, as on every panel.
    Quests.footer = ns.Summon.PaintMore(frame, more, Quests.expanded)
    if #lines == 0 and not Quests.scenario then
        used = 1
        local r = RowAt(1)
        Paint(r, { text = Quests.filter and ("No " .. Quests.KIND_LABEL[Quests.filter]) or "No quests",
                   colour = "textDim" })
        r.trough:Hide()
        r.fill:Hide()
        r.questID, r.achievementID, r.line, r.more = nil, nil, nil, nil
        Place(r)
    end
    for i = used + 1, #rows do
        rows[i].questID, rows[i].achievementID, rows[i].line, rows[i].more = nil, nil, nil, nil
        rows[i]:Hide()
    end
    for i = d + 1, #details do details[i]:Hide() end
    SetMouse(Quests.open == true)
    frame:SetHeight(ns.Summon.Height(y - ns.Summon.Top(true), true, Quests.footer))
    if Quests.open then ns.Summon.Layout() else ns.Summon.PaintBar(Quests.summon) end
end

--- The list's first few, for the card beside its bar.
function Quests.Peek(limit)
    local out = {}
    local s = ns.Scenario.Read()
    if s then out[1] = { mark = Quests.HUE.event, text = s.name, note = ns.Scenario.Note(s) } end
    for _, g in ipairs(s and s.goals or {}) do
        if #out < limit then
            out[#out + 1] = { mark = g.done and "notifGreen" or "textDim", text = g.text, note = g.status }
        end
    end
    for _, l in ipairs((Quests.Lines())) do
        if #out >= limit then break end
        out[#out + 1] = { mark = Quests.HUE[l.kind], text = l.text, note = l.status }
    end
    return out
end

--- What its bar says, folded: what is done, or how many there are.
function Quests.Summary()
    -- In an instance, the goal at hand.
    local s = ns.Scenario.Read()
    if s then
        local g = ns.Scenario.Next(s)
        if not g then return s.name .. (s.note and " \194\183 " .. s.note or ""), nil, Quests.HUE.event end
        -- A count of its own, or else how far the run is.
        local at = (g.frac or s.of < 2) and g.status or ("%d/%d"):format(s.met, s.of)
        return (at ~= "" and (at .. " ") or "") .. g.text, nil, Quests.HUE.event
    end
    local n, ready, first, way, kind, wayKind = 0, 0, nil, nil, nil, nil
    local tracked = API("C_SuperTrack.GetSuperTrackedQuestID")
    for _, item in ipairs(Quests.Items()) do
        n = n + 1
        if item.kind ~= "achievement" then
            local q = Quests.Read(item.id)
            if item.offer or q.complete then
                ready = ready + 1
                first, kind = first or q.title, kind or item.kind
            elseif item.id == tracked then
                way, wayKind = q, item.kind
            end
        end
    end
    if ready == 1 then return "Ready: " .. first, "notifAmber", Quests.HUE[kind] end
    if ready > 1 then return ("%d ready"):format(ready), "notifAmber" end
    -- The one the arrow points at, and how far along it is.
    if way then
        local _, status = Quests.Progress(way)
        return (status ~= "" and (status .. " ") or "") .. way.title, nil, Quests.HUE[wayKind]
    end
    if n == 0 then return "No quests", "textDim" end
    return ("%d tracked"):format(n), "textDim"
end

--- The details, called up: the whole title, every objective (done ones in
-- green), in a card to the list's left.
function Quests.ShowCard(row)
    local l = row.line
    if not (card and l) then return end
    local pad = U(ns.Summon.PAD)
    local n = 1
    local title = card.lines[1]
    title:SetText(l.q.title)
    local function Line(text, colour)
        if n >= Quests.CARD_LINES then return end
        n = n + 1
        local t = card.lines[n]
        t:SetText(text)
        ns.Theme.Ink(t, colour)
        t:Show()
    end
    for _, o in ipairs(l.q.objectives) do
        Line(Quests.ObjectiveText(o, l.q.title), o.done and "notifGreen" or "textDim")
    end
    for _, note in ipairs(l.q.notes or {}) do Line(note, "textDim") end
    if l.offer then Line("A new quest. Click to read it.", "notifAmber")
    elseif l.q.click then Line("Done. Click to finish it.", "notifAmber")
    elseif l.q.complete then Line("Ready to turn in.", "notifGreen") end
    for i = n + 1, Quests.CARD_LINES do card.lines[i]:Hide() end
    local th = (title.GetStringHeight and title:GetStringHeight()) or U(Quests.DETAIL)
    if type(th) ~= "number" or th <= 0 then th = U(Quests.DETAIL) end
    title:ClearAllPoints()
    title:SetPoint("TOPLEFT", card, "TOPLEFT", pad, -pad)
    title:Show()
    local y = pad + th + U(4)
    for i = 2, n do
        local t = card.lines[i]
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", card, "TOPLEFT", pad, -y)
        y = y + U(Quests.DETAIL)
    end
    card:SetHeight(y + pad - U(2))
    card:ClearAllPoints()
    -- On the side away from the screen's edge.
    if Quests.summon and Quests.summon.dock == "left" then
        card:SetPoint("TOPLEFT", frame, "TOPRIGHT", U(8), 0)
    else
        card:SetPoint("TOPRIGHT", frame, "TOPLEFT", -U(8), 0)
    end
    card:SetPoint("TOP", row, "TOP", 0, U(4))
    card:Show()
    return n
end

function Quests.HideCard()
    if card then card:Hide() end
end

--- Left: finish it, when it can be from here; else point the waypoint arrow at it (again: clear it). Right: open it on
-- the map, out of combat.
function Quests.Click(questID, button)
    if button == "RightButton" then
        if InCombatLockdown() then return "combat" end
        if type(_G.QuestMapFrame_OpenToQuestDetails) == "function" then
            pcall(_G.QuestMapFrame_OpenToQuestDetails, questID)
            if not (Quests.summon and Quests.summon:Stays()) then Quests.Close() end
            return "map"
        end
        return nil
    end
    if Quests.Read(questID).click then return Quests.Dialog(questID) end
    local now = API("C_SuperTrack.GetSuperTrackedQuestID")
    API("C_SuperTrack.SetSuperTrackedQuestID", now == questID and 0 or questID)
    Quests.Refresh()
    return now == questID and "untracked" or "tracked"
end

--- A tracked achievement. Left: open it in the achievements window (out
-- of combat). Right: stop tracking it.
function Quests.ClickAchievement(id, button)
    if button == "RightButton" then
        local E = _G.Enum
        local ct, stop = E and E.ContentTrackingType, E and E.ContentTrackingStopType
        if ct and ct.Achievement then
            API("C_ContentTracking.StopTracking", ct.Achievement, id, stop and stop.Manual or 0)
        else
            API("RemoveTrackedAchievement", id)
        end
        Quests.Refresh()
        return "untracked"
    end
    if InCombatLockdown() then return "combat" end
    if type(_G.OpenAchievementFrameToAchievement) ~= "function" then
        API("C_AddOns.LoadAddOn", "Blizzard_AchievementUI")
    end
    if type(_G.OpenAchievementFrameToAchievement) == "function" then
        pcall(_G.OpenAchievementFrameToAchievement, id)
        return "opened"
    end
    return nil
end

Quests.Build = Build

function Quests.Open()
    if not Quests.Active() then return false end
    Build()
    return Quests.summon:Open()
end

function Quests.Close()
    if not Quests.summon then return false end
    return Quests.summon:Close("asked")
end

function Quests.Toggle()
    if Quests.open then Quests.Close() return false end
    return Quests.Open()
end

-- ---------------------------------------------------------------------------
-- On and off
-- ---------------------------------------------------------------------------

function Quests.Active()
    return Quests.enabled == true
end

Quests.EVENTS = {
    QUEST_LOG_UPDATE = function() Soon() end,
    QUEST_AUTOCOMPLETE = function() Soon() end,
    QUEST_WATCH_LIST_CHANGED = function() Quests.Refresh() end,
    SUPER_TRACKING_CHANGED = function() Quests.Refresh() end,
    CONTENT_TRACKING_UPDATE = function() Quests.Refresh() end,
    TRACKED_ACHIEVEMENT_UPDATE = function() Quests.Refresh() end,
    TRACKED_ACHIEVEMENT_LIST_CHANGED = function() Quests.Refresh() end,
    QUEST_ACCEPTED = function(questID)
        local title = API("C_QuestLog.GetTitleForQuestID", questID)
        Say(("Accepted: %s"):format(title or "a quest"))
        Soon()
    end,
    QUEST_TURNED_IN = function(questID)
        local title = API("C_QuestLog.GetTitleForQuestID", questID)
        Say(("Turned in: %s"):format(title or "a quest"))
        Quests.snapshot[questID] = nil
    end,
    PLAYER_ENTERING_WORLD = function() Soon() end,
    -- Scenario.lua: the delve, dungeon or keystone run you are in.
    UPDATE_UI_WIDGET = function(w)
        local set = Quests.scenario and Quests.scenario.set
        if set and type(w) == "table" and w.widgetSetID == set then Quests.ScenarioSoon() end
    end,
}
for _, event in ipairs({ "SCENARIO_UPDATE", "SCENARIO_CRITERIA_UPDATE", "SCENARIO_COMPLETED", "ACTIVE_DELVE_DATA_UPDATE",
                         "SCENARIO_CRITERIA_SHOW_STATE_UPDATE", "WORLD_STATE_TIMER_START", "WORLD_STATE_TIMER_STOP",
                         "CHALLENGE_MODE_DEATH_COUNT_UPDATED" }) do
    Quests.EVENTS[event] = function() Quests.ScenarioSoon() end
end

--- show: switched on just now, so the list comes up (Summon: Present).
function Quests.Enable(show)
    if Quests.enabled then return end
    Quests.enabled = true
    Build()
    if not Quests.driver then
        Quests.driver = CreateFrame("Frame", "MyUIQuestsDriver", UIParent)
        -- Offers come and go without an event of their own.
        for _, fn in ipairs({ "AddAutoQuestPopUp", "RemoveAutoQuestPopUp" }) do
            if type(_G[fn]) == "function" then hooksecurefunc(fn, function() Soon() end) end
        end
        Quests.driver:SetScript("OnEvent", function(_, event, ...)
            local fn = Quests.EVENTS[event]
            if fn and Quests.enabled then fn(...) end
        end)
    end
    -- pcall: an event this client does not have must not stop the rest.
    for event in pairs(Quests.EVENTS) do pcall(Quests.driver.RegisterEvent, Quests.driver, event) end
    -- Record where everything stands, quietly, so the first toast is real.
    Quests.primed = false
    Quests.snapshot = {}
    Quests.Scan()
    if show then Quests.summon:Present() end
end

function Quests.Disable()
    Quests.Close()
    Quests.enabled = false
    if Quests.driver then Quests.driver:UnregisterAllEvents() end
    -- Off means off: peek no longer shows a list nobody keeps current.
    if frame then
        ns.Registry.Remove("QuestList")
        frame:Hide()
    end
end

function Quests.OnLogin()
    if ns.Switches and not ns.Switches.On("quests") then return end
    Quests.Enable()
end

function _G.MyUI_Quests()
    if not Quests.Active() then
        ns.Print("the quest list is off -- /myui override quests on")
        return
    end
    Quests.Toggle()
end
_G.BINDING_NAME_MYUI_QUESTS = "Toggle Quests"

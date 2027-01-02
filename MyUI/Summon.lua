-- MyUI :: Summon.lua
-- Round 005 play (Mykel): the history "seems stuck open", it "needs a way to
-- be pinned open and a way to have it disappear", and the quest list and the
-- history "should match better". This is what both summoned panels share:
--
--   * ONE SURFACE. The theme's (Theme.lua: palette, corners, background),
--     a header row with a title on the left and FOLD and CLOSE on the right.
--   * ONE BEHAVIOUR. A summoned panel stays until you close it: its key,
--     its x, or Escape for those that take it. It used to leave by itself
--     1.5 s after the pointer did (Mykel, 2027-01-01: "panels I toggle but
--     forget to pin disappear too quick"). A fight puts it away and brings
--     it back after. Whether it does is a setting (Summon.ShowMode).

local ADDON, ns = ...

local Scale = ns.Scale
local U = function(v) return Scale.U(v) end

local Summon = {}
ns.Summon = Summon

-- THE GRID (round 005 play: "tighten up the grid and design language so
-- things line up better -- margins are inconsistent and the panels are
-- arbitrary sizes"). Every summoned panel is built from these and nothing
-- else, in SPEC units:
--
--   width     WIDTH, every panel
--   header    HEADER_H: title left, fold and close right
--   filters   FILTER_H: hue squares with counts, equal columns
--   rows      ROW_H a line (a panel may use whole multiples of it)
--   footer    FOOTER_H: the panel's action left, "+N more" / "fewer" right
--   margins   PAD inside, everywhere; DOT squares; GAP between a square
--             and its text
Summon.WIDTH    = 320
Summon.PAD      = 10
Summon.HEADER_H = 30
Summon.FILTER_H = 26
Summon.ROW_H    = 26
-- The most rows a panel builds: more than any screen's column holds, so
-- what ends a panel is the column (Summon.Share), never its own count.
-- Charon play: "+1 more" over a column of empty space.
Summon.ROWS_MAX = 64
Summon.FOOTER_H = 26
Summon.DOT      = 8
Summon.GAP      = 6
-- Round 005 play: "the panels should start near the top of the screen
-- rather than partway down". As far from the top edge as from the side
-- (Mykel, 2027-01-01); Blizzard's status bars up there are in the middle.
Summon.DOCK_TOP = -16
-- What a column leaves free at the bottom of the screen: the HUD lives
-- there (bar, wings, your strip). A panel never grows into it -- it shows
-- fewer rows and says "+N more" instead.
Summon.BOTTOM_RESERVE = 230
-- On a layout that is not MyUI's the cooldowns are not down there: room for
-- Blizzard's menu and bags, should they come up.
Summon.BOTTOM_OTHER = 100

-- The header's buttons (fold, close) and their gaps, from the right edge.
Summon.HEADER_RIGHT = 52

-- When a panel shows: a setting, in words (Mykel, 2027-01-02: "pin should be a
-- setting that is more explicit ... always show, hide in combat - etc").
--   always   it stays, through fights and Escape
--   combat   a fight puts it away, and it comes back after
--   asked    a fight puts it away for good, and so does logging out
-- Kept where the pins were: always is the `true` a pin was, so a build from
-- before reads it. Nothing stored: combat, and never chosen.
local function DB()
    if not ns.db then return {} end
    ns.db.pinned = ns.db.pinned or {}
    return ns.db.pinned
end

function Summon.ShowMode(key)
    local v = DB()[key]
    return v == true and "always" or v == "asked" and v or "combat"
end

--- mode: "always", "combat", "asked"; nil for never chosen.
function Summon.SetShow(key, mode)
    if mode == "always" then DB()[key] = true else DB()[key] = mode end
    local c = Summon.all[key]
    if c then Summon.SyncEscape(c) end
    return Summon.ShowMode(key)
end

local function Hairline(parent, colorName)
    local line = parent:CreateTexture(nil, "ARTWORK")
    ns.Theme.Fill(line, colorName)
    line:SetHeight(Scale.Hairline())
    -- Kept one pixel at every panel size (Summon.Resize).
    parent.__lines = parent.__lines or {}
    table.insert(parent.__lines, line)
    return line
end
Summon.Hairline = Hairline

-- Round 005 play: a pinned panel covered part of the talents window. Panels
-- share the strata Blizzard's windows open in, and those raise themselves to
-- the top of it when shown, so a window opens over them. The level keeps
-- panels above Blizzard's faded frames, which still take the mouse.
Summon.STRATA = "MEDIUM"
Summon.LEVEL  = 20

--- Put a panel (or something of its own, `above` it) at that depth. Called
-- before its children are made: they take their level from it.
function Summon.Depth(frame, above)
    frame:SetFrameStrata(Summon.STRATA)
    frame:SetFrameLevel(Summon.LEVEL + (above or 0))
end

--- The surface alone, in the theme's colour and corners.
function Summon.Surface(frame)
    frame.__surface = ns.Theme.Round(frame, "surface")
    return frame.__surface
end

local function CloseButton(parent)
    local x = CreateFrame("Button", nil, parent)
    x:SetSize(U(14), U(14))
    x.strokes = {}
    for _, angle in ipairs({ 45, -45 }) do
        local t = x:CreateTexture(nil, "OVERLAY")
        ns.Theme.Fill(t, "textDim")
        t:SetSize(U(12), Scale.Hairline() * 2)
        t:SetPoint("CENTER")
        if t.SetRotation then t:SetRotation(math.rad(angle)) end
        x.strokes[#x.strokes + 1] = t
    end
    x:SetScript("OnEnter", function(self)
        for _, t in ipairs(self.strokes) do ns.Theme.Fill(t, "danger") end
    end)
    x:SetScript("OnLeave", function(self)
        for _, t in ipairs(self.strokes) do ns.Theme.Fill(t, "textDim") end
    end)
    return x
end

--- Fold the panel to its header: a dash.
local function FoldButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(U(14), U(14))
    local t = b:CreateTexture(nil, "OVERLAY")
    ns.Theme.Fill(t, "textDim")
    t:SetPoint("CENTER")
    t:SetSize(U(10), Scale.Hairline() * 2)
    b:SetScript("OnEnter", function() ns.Theme.Fill(t, "textPrimary") end)
    b:SetScript("OnLeave", function() ns.Theme.Fill(t, "textDim") end)
    return b
end

--- Surface plus header: a title at the left, fold and close at the right,
-- Returns the header's parts.
function Summon.Chrome(frame, title)
    Summon.Surface(frame)
    local h = {}
    h.title = ns.Theme.Text(frame, ns.Theme.TITLE, "textPrimary", "LEFT")
    h.title:SetPoint("LEFT", frame, "TOPLEFT", U(Summon.PAD), -U(13))     -- the buttons' middle
    h.title:SetText(title or "")
    h.close = CloseButton(frame)
    h.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -U(Summon.PAD - 2), -U(6))
    h.fold = FoldButton(frame)
    h.fold:SetPoint("RIGHT", h.close, "LEFT", -U(6), 0)
    h.fold:Hide()      -- until Attach gives it something to do
    -- The title's side of the header folds the panel too.
    h.strip = CreateFrame("Button", nil, frame)
    h.strip:SetPoint("TOPLEFT")
    h.strip:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -U(Summon.HEADER_RIGHT), -U(Summon.HEADER_H))
    h.strip:EnableMouse(false)
    frame.__header = h
    return h
end

--- The inner width: WIDTH less PAD each side.
function Summon.Inner()
    return U(Summon.WIDTH - 2 * Summon.PAD)
end

--- Where the rows start: under the header, and under the filters if any.
function Summon.Top(hasFilters)
    return U(Summon.HEADER_H + (hasFilters and Summon.FILTER_H or 0) + 4)
end

--- A panel's height for rowsHeight of rows (UI units).
function Summon.Height(rowsHeight, hasFilters, hasFooter)
    return Summon.Top(hasFilters) + rowsHeight + U(4) + (hasFooter and U(Summon.FOOTER_H) or 0) + U(4)
end

-- Round 005 play: "the color squares could also be shapes (diamond,
-- square, circle, triangle ...)". Each hue keeps one shape everywhere --
-- toasts, the history, chat, quests, who's online -- so the mark reads
-- without the colour too.
Summon.SHAPE = {
    notifViolet = "circle",     -- people: whispers, chat, logins, achievements
    notifBlue   = "diamond",    -- loot, world quests, group chat, friends
    notifAmber  = "triangle",   -- quests
    notifGreen  = "square",     -- gains, events, guild
    notifOrange = "bar",        -- something wants you
    textDim     = "bar",
}
Summon.CIRCLE_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

--- A hue mark: a small frame holding one shape per hue (Summon.SHAPE).
-- mark:SetHue(paletteName) picks the shape and colours it.
function Summon.Dot(parent, hue)
    local s = U(Summon.DOT)
    local d = CreateFrame("Frame", nil, parent)
    d:SetSize(s, s)
    d.shapes = {}
    local square = d:CreateTexture(nil, "ARTWORK")
    square:SetAllPoints()
    d.shapes.square = square
    local diamond = d:CreateTexture(nil, "ARTWORK")
    diamond:SetSize(s * 0.74, s * 0.74)
    diamond:SetPoint("CENTER")
    if diamond.SetRotation then diamond:SetRotation(math.rad(45)) end
    d.shapes.diamond = diamond
    local circle = d:CreateTexture(nil, "ARTWORK")
    circle:SetAllPoints()
    if d.CreateMaskTexture and circle.AddMaskTexture then
        local mask = d:CreateMaskTexture()
        mask:SetAllPoints(circle)
        mask:SetTexture(Summon.CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        circle:AddMaskTexture(mask)
    end
    d.shapes.circle = circle
    -- A triangle is the top half of a diamond, the bottom half clipped off.
    local clip = CreateFrame("Frame", nil, d)
    clip:SetSize(s * 1.2, s * 0.6)
    clip:SetPoint("CENTER", d, "CENTER", 0, 0)
    if clip.SetClipsChildren then clip:SetClipsChildren(true) end
    local tri = clip:CreateTexture(nil, "ARTWORK")
    tri:SetSize(s * 0.85, s * 0.85)
    tri:SetPoint("CENTER", clip, "BOTTOM", 0, 0)
    if tri.SetRotation then tri:SetRotation(math.rad(45)) end
    clip.tex = tri
    d.shapes.triangle = clip
    local bar = d:CreateTexture(nil, "ARTWORK")
    bar:SetSize(s, s * 0.36)
    bar:SetPoint("CENTER")
    d.shapes.bar = bar

    function d:SetHue(name)
        local shape = Summon.SHAPE[name] or "square"
        ns.Theme.Remember(self, self.SetHue, name)
        local r, g, b, a = ns.Theme.Get(name)
        for key, t in pairs(self.shapes) do
            if key == shape then
                local tex = t.tex or t
                tex:SetColorTexture(r, g, b, a)
                tex:Show()
                t:Show()
            else
                t:Hide()
            end
        end
        self.shape = shape
    end
    d:SetHue(hue or "textDim")
    return d
end

--- The filter row: "all" then one square-and-count per hue, in equal
-- columns across the inner width. items: { { key = nil, label = "all" },
-- { key = "world", hue = "notifBlue", label = "world" }, ... }. onPick(key).
function Summon.Filters(frame, items, onPick)
    local chips = {}
    local w = (Summon.WIDTH - 2 * Summon.PAD) / #items
    for i, item in ipairs(items) do
        local c = CreateFrame("Button", nil, frame)
        c:SetSize(U(w), U(Summon.FILTER_H - 4))
        c:SetPoint("TOPLEFT", frame, "TOPLEFT", U(Summon.PAD + (i - 1) * w), -U(Summon.HEADER_H + 2))
        c.key, c.label, c.hue = item.key, ns.Title(item.label), item.hue
        c.text = ns.Theme.Text(c, 10, "textPrimary", "LEFT")
        if item.hue then
            c.dot = Summon.Dot(c, item.hue)
            c.dot:SetPoint("LEFT")
            c.text:SetPoint("LEFT", c.dot, "RIGHT", U(Summon.GAP), 0)
            c.text:SetPoint("RIGHT")
        else
            c.text:SetAllPoints()
        end
        c:SetScript("OnClick", function(self) onPick(self.key) end)
        chips[i] = c
    end
    local under = Hairline(frame, "trough")
    under:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -U(Summon.HEADER_H + Summon.FILTER_H))
    under:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -U(Summon.HEADER_H + Summon.FILTER_H))
    frame.__chips = chips
    return chips
end

--- Paint the filters: "all N", then each square's count; while one is
-- chosen the others dim. Returns the chosen one's label, for the title.
function Summon.PaintFilters(frame, counts, chosen)
    local label
    for _, c in ipairs(frame.__chips or {}) do
        local n = counts[c.key or "all"] or 0
        c.text:SetText(c.key and tostring(n) or ("All " .. n))
        local lit = chosen == c.key
        ns.Theme.Ink(c.text, lit and "textPrimary" or "textDim")
        c:SetAlpha((chosen == nil or lit) and 1 or 0.4)
        if lit and c.key then label = c.label end
    end
    return label
end

--- The footer: the panel's action at the left, "+N more" / "fewer" at the
-- right. Either may be absent. actionText may instead be a list of
-- { text, onClick } for several actions in a row (the debug log's copy,
-- clear, report). Returns { action, actions, more }.
function Summon.Footer(frame, actionText, onAction, onMore)
    local f = {}
    local function Button(justify)
        local b = CreateFrame("Button", nil, frame)
        b:SetHeight(U(Summon.FOOTER_H - 4))
        b.text = ns.Theme.Text(b, 10, "accent", justify)
        b.text:SetAllPoints()
        ns.Theme.Hover(b, 2)
        return b
    end
    f.line = Hairline(frame, "trough")
    f.line:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, U(Summon.FOOTER_H + 4))
    f.line:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, U(Summon.FOOTER_H + 4))
    if type(actionText) == "table" then
        f.actions = {}
        local x = Summon.PAD
        for _, a in ipairs(actionText) do
            local b = Button("LEFT")
            b:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", U(x), U(6))
            b:SetWidth(U(58))
            b.text:SetText(a[1])
            local fn = a[2]
            b:SetScript("OnClick", function() fn() end)
            f.actions[#f.actions + 1] = b
            x = x + 58 + Summon.GAP
        end
        f.action = f.actions[1]
    elseif onAction then
        f.action = Button("LEFT")
        f.action:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", U(Summon.PAD), U(6))
        f.action:SetWidth(U(Summon.WIDTH * 0.6))
        f.action.text:SetText(actionText or "")
        f.action:SetScript("OnClick", function() onAction() end)
    end
    if onMore then
        f.more = Button("RIGHT")
        f.more:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -U(Summon.PAD), U(6))
        f.more:SetWidth(U(Summon.WIDTH * 0.3))
        f.more:SetScript("OnClick", function() Summon.More(frame, onMore) end)
    end
    frame.__footer = f
    return f
end

-- 2027-01-01 (Mykel): "all these panels end up with (+ n more) that can't be
-- seen without clearing things or moving things". A list longer than its
-- panel scrolls: the wheel, or a click on "+N more" for the next page.

--- How far down its list a panel is: the rows to skip. Asked at every
-- refresh, with all there is and what fits. token: what is listed (the
-- filter); another one starts at the top. flip: the newest is at the bottom.
function Summon.Scroll(c, total, cap, token, flip)
    if not c then return 0 end
    local s = c.scroll
    if not s then
        s = { off = 0, token = token, c = c, flip = flip }
        c.scroll, c.frame.__scroll = s, s
        c.frame:SetScript("OnMouseWheel", function(_, delta)
            Summon.ScrollBy(c, (flip and delta or -delta) * math.max(1, math.floor(s.cap / 3)))
        end)
        -- The panel takes its height after its rows are counted.
        c.frame:HookScript("OnSizeChanged", function() Summon.PaintScroll(c) end)
    end
    if s.token ~= token then s.off, s.token = 0, token end
    s.cap, s.total = cap, total
    s.off = math.max(0, math.min(s.off, total - cap))
    -- Only while there is something to scroll: the camera has the wheel.
    c.frame:EnableMouseWheel(c.open and not c.folded and total > cap or false)
    Summon.PaintScroll(c)
    return s.off
end

--- Where you are in a list longer than its panel: one pixel wide down the
-- panel's right side, just inside its edge, the part on screen lit (Mykel, 2027-01-01: "like a
-- scrollbar but not interactive"). Nothing when everything fits.
function Summon.PaintScroll(c)
    local s, f = c.scroll, c.frame
    local line = s and s.line
    if not (s and s.cap and c.open and not c.folded and s.total > s.cap) then
        if line then line.track:Hide() line.thumb:Hide() end
        return false
    end
    if not line then
        line = { track = f:CreateTexture(nil, "ARTWORK"), thumb = f:CreateTexture(nil, "OVERLAY") }
        ns.Theme.Fill(line.track, "trough")
        ns.Theme.Fill(line.thumb, "textPrimary")
        s.line = line
    end
    local top = Summon.Top(f.__chips ~= nil) + (c.above and c.above() or 0)
    local room = f:GetHeight() - top - (f.__footer and U(Summon.FOOTER_H + 4) or 0) - U(4)
    if room <= 0 then return false end
    -- Chat's newest is at the bottom: no scroll there is the end of it.
    local above = s.flip and s.total - s.cap - s.off or s.off
    local long = math.max(U(8), room * s.cap / s.total)
    local at = (room - long) * above / (s.total - s.cap)
    for t, p in pairs({ [line.track] = { 0, room }, [line.thumb] = { at, long } }) do
        t:SetWidth(Scale.Hairline() / c.k)
        t:SetHeight(p[2])
        t:ClearAllPoints()
        t:SetPoint("TOPRIGHT", f, "TOPRIGHT", -U(4), -top - p[1])
        t:Show()
    end
    return true
end

--- Put away: back to the top, and the wheel is the camera's again. (The
-- quest list's frame stays shown at rest, clear.)
function Summon.ScrollOff(c)
    if not c.scroll then return end
    c.scroll.off = 0
    c.frame:EnableMouseWheel(false)
    if c.scroll.line then c.scroll.line.track:Hide() c.scroll.line.thumb:Hide() end
end

function Summon.ScrollBy(c, n)
    local s = c.scroll
    if not s then return false end
    local to = math.max(0, math.min(s.off + n, s.total - s.cap))
    if to == s.off then return false end
    s.off = to
    if c.scrolled then c.scrolled() end
    c.refresh()
    return true
end

--- "+N more": room first, if the column has any to give; else the next page.
-- At the end, back to the top.
function Summon.More(frame, toggle)
    local s = frame.__scroll
    if not s then return toggle() end
    local cap = s.cap
    if s.total - cap - s.off > 0 then
        if not s.expanded then
            toggle()
            if s.cap > cap then return end
        end
        Summon.ScrollBy(s.c, s.cap)
    elseif s.off > 0 then
        Summon.ScrollBy(s.c, -s.off)
        if s.expanded then toggle() end
    else
        toggle()
    end
end

--- "+N more" while there is more below, "to the top" at the end of a list
-- that was scrolled, "fewer" while the whole list is out, nothing when
-- everything fits.
function Summon.PaintMore(frame, hidden, expanded)
    local m = frame.__footer and frame.__footer.more
    if not m then return frame.__footer ~= nil end
    local s = frame.__scroll
    local off = s and s.off or 0
    if s then s.expanded = expanded and true or false end
    if hidden - off > 0 then m.text:SetText(("+%d More"):format(hidden - off)) m:Show()
    elseif off > 0 then m.text:SetText("To the Top") m:Show()
    elseif expanded then m.text:SetText("Fewer") m:Show()
    else m.text:SetText("") m:Hide() end
    -- A footer with nothing in it is not drawn (round 005 play: an empty
    -- band under the quest list).
    local f = frame.__footer
    local used = f.action ~= nil or m:IsShown()
    if used then f.line:Show() else f.line:Hide() end
    return used
end

--- Mouse for the shared parts (header buttons, filters, footer) with the
-- panel open or closed.
function Summon.Mouse(frame, on)
    local h = frame.__header
    if h then h.close:EnableMouse(on)
        h.fold:EnableMouse(on); h.strip:EnableMouse(on) end
    for _, c in ipairs(frame.__chips or {}) do c:EnableMouse(on) end
    local f = frame.__footer
    if f then
        if f.action then f.action:EnableMouse(on) end
        for _, b in ipairs(f.actions or {}) do b:EnableMouse(on) end
        if f.more then f.more:EnableMouse(on) end
    end
end

-- ---------------------------------------------------------------------------
-- Behaviour
-- ---------------------------------------------------------------------------

Summon.all = {}

-- 2027-01-01 (Mykel, at the HUD's real size): "I may want to change specific
-- panels to have compact, med, lrg ... the quests and map are too big; the
-- features panel is just enormous for its job". Each panel has its own size,
-- a scale on the whole panel: three, so panels in a column line up. Kept per
-- character setup in MyUIDB.panelSize.
Summon.SIZES = { small = 0.7, medium = 0.85, large = 1 }
Summon.SIZE_ORDER = { "small", "medium", "large" }
Summon.SIZE_WORDS = { small = "small", compact = "small", s = "small", medium = "medium", med = "medium",
                      m = "medium", large = "large", lrg = "large", l = "large" }
-- Small, every one of them (Mykel, after a day with all three).
Summon.SIZE_DEFAULT = "small"

--- A panel's size by name, and its scale.
function Summon.SizeOf(key)
    local s = ns.db and ns.db.panelSize and ns.db.panelSize[key]
    if not Summon.SIZES[s] then s = Summon.SIZE_DEFAULT end
    return s, Summon.SIZES[s]
end

--- Draw a panel at its size.
function Summon.Resize(c)
    local _, k = Summon.SizeOf(c.key)
    c.k = k
    c.frame:SetScale(k)   -- lint:allow R3 a constant from Summon.SIZES, never a unit value
    for _, line in ipairs(c.frame.__lines or {}) do line:SetHeight(Scale.Hairline() / k) end
    if c.bar then
        c.bar:SetScale(k)   -- lint:allow R3 a constant from Summon.SIZES, never a unit value
        for _, line in ipairs(c.bar.__lines or {}) do line:SetHeight(Scale.Hairline() / k) end
    end
    Summon.PaintScroll(c)
end

--- Set one panel's size (a word), or nil for the next one round. Returns the
-- size's name, or nil for an unknown panel or word.
function Summon.SetSize(key, word)
    local c = Summon.all[key]
    if not (c or ns.Places and ns.Places.BY_KEY[key]) then return nil end
    local size = word and Summon.SIZE_WORDS[word]
    if word and not size then return nil end
    if not size then
        local now = Summon.SizeOf(key)
        for i, s in ipairs(Summon.SIZE_ORDER) do
            if s == now then size = Summon.SIZE_ORDER[i % #Summon.SIZE_ORDER + 1] end
        end
    end
    if ns.db then
        ns.db.panelSize = ns.db.panelSize or {}
        ns.db.panelSize[key] = size
    end
    if not c then return size end      -- its feature is off: for when it is on
    Summon.Resize(c)
    Summon.Home(c)
    Summon.Layout()
    if c.open and not c.folded and c.resized then c.resized() end
    return size
end

-- Round 005 play: the history and the chat panel opened on top of each
-- other. Summoned panels DOCK instead: a column down each side, each open
-- panel under the one before it, every panel only as tall as what it holds.
-- Left: the history, then chat. Right: the quest list, then who's online.
Summon.DOCK = {
    left  = { point = "TOPLEFT",  x = 16,  y = Summon.DOCK_TOP },
    right = { point = "TOPRIGHT", x = -16, y = Summon.DOCK_TOP },
}
Summon.DOCK_GAP = 8

-- 2026-11-26 (Charon, the features panel): "several myui panels were
-- disabled correctly but we will need to account for where the default
-- blizz components expect space". A Blizzard frame given back by a switch
-- (Switches.lua) keeps its own place; a dock column that would cover it
-- moves (Summon.Origin).

local function Rect(f)
    local ui = _G.UIParent
    local ok, l, b, w, h = pcall(f.GetRect, f)
    if not ok or type(l) ~= "number" or type(w) ~= "number" then return nil end
    local s1, s2 = f:GetEffectiveScale(), ui:GetEffectiveScale()
    local s = (type(s1) == "number" and type(s2) == "number" and s2 > 0) and s1 / s2 or 1
    return l * s, (l + w) * s, (b + h) * s, b * s
end

--- Blizzard keeps its party frame shown, and empty, with no party: on your
-- own it held the left column 150 units down (Mykel, 2027-01-01, "is there a
-- reason that the notifications panel is so far down?"). Empty in a raid too.
local function Empty(name)
    if name ~= "PartyFrame" then return false end
    return not (_G.IsInGroup and _G.IsInGroup()) or (_G.IsInRaid and _G.IsInRaid()) or false
end

-- These come and go in a fight: a column does not jump for them.
Summon.PASSING = { CastBar = true, WingCooldowns = true, WingUtility = true, WingBuffs = true }

--- Is there anything of this frame to see? "Shown" does not say so: a clear
-- one is shown, and so is a damage meter with no window in it. The left column
-- made room for those (Mykel, 2027-01-02: "calculated based on stuff not on
-- screen").
local function Seen(f)
    if f.IsVisible and not f:IsVisible() then return false end
    local a = f.GetEffectiveAlpha and f:GetEffectiveAlpha()
    return type(a) ~= "number" or ns.Compat.IsSecret(a) or a > 0.1
end
local function Drawn(f)
    if not Seen(f) then return false end
    local kids = f.GetChildren and { f:GetChildren() } or {}
    if #kids == 0 or (f.GetNumRegions and f:GetNumRegions() > 0) then return true end
    for _, kid in ipairs(kids) do if Seen(kid) then return true end end
    return false
end

--- The Blizzard frames a switch has given back, on the screen now.
function Summon.GivenBack()
    local out = {}
    local S, C = ns.Switches, ns.Clear
    if not (S and C and C.ADOPT) then return out end
    local global = {}
    for _, a in ipairs(C.ADOPT) do global[a[1]] = a[2] end
    for _, s in ipairs(S.LIST) do
        if not S.On(s.key) then
            for _, name in ipairs(s.frames or {}) do
                local f = global[name] and _G[global[name]]
                if f and not Summon.PASSING[name] and f.GetRect and Drawn(f) then out[#out + 1] = f end
            end
            -- Blizzard's unit and party frames, back (Charon: "some blizz UI
            -- is occluded (party frames)").
            for _, g in ipairs(s.units or {}) do
                local f = _G[g]
                if f and not Empty(g) and f.GetRect and Drawn(f) then out[#out + 1] = f end
            end
        end
    end
    return out
end

-- 2026-11-26 (Mykel): "the panel that shows up for tanks to add markers --
-- that is blizzards and collides". Blizzard's raid manager (markers, ready
-- check, role filters) lives at the left edge in any group: collapsed, a tab
-- just in from the edge; expanded, 200 wide. Whatever is shown of it, the
-- left column starts to its right.
Summon.EDGE_FRAMES = { left = { "CompactRaidFrameManager" } }

-- Seconds after login to lay the columns out again, once Blizzard's
-- frames have settled.
Summon.SETTLE = { 2, 6 }

-- The least of the screen a column keeps under its ceiling.
Summon.MIN_SPAN = 0.35
-- Kept to, with nowhere to step aside to; below this it covers what is there.
Summon.LEAST_SPAN = 0.25

local function EdgeRight(f)
    local right
    for _, part in ipairs({ f, f.toggleButtonForward, f.toggleButtonBack }) do
        if part and part.IsShown and part:IsShown() and part.GetRect then
            local _, r = Rect(part)
            if r and (not right or r > right) then right = r end
        end
    end
    return right
end

--- A column's width on screen, in UI units: its widest open panel's, at that
-- panel's own size.
function Summon.ColumnWidth(side)
    local k
    for _, c in pairs(Summon.all) do
        if c.open and c.dock == side then k = math.max(k or 0, c.k) end
    end
    return U(Summon.WIDTH) * (k or Summon.SIZES[Summon.SIZE_DEFAULT])
end

--- The largest stretch of a column clear of Blizzard's frames: from, to (down
-- from the top, in UI units), and the tallest frame in the way.
local function Clear(list, cl, cr, top, bottom, gap)
    local hit, tallest = {}, nil
    for _, e in ipairs(list) do
        if e.r > cl and e.l < cr and e.to > top and e.from < bottom then
            hit[#hit + 1] = e
            if not tallest or e.to - e.from > tallest.to - tallest.from then tallest = e end
        end
    end
    table.sort(hit, function(a, b) return a.from < b.from end)
    local from, best, bestTo = top, top, nil
    local function Try(to)
        if not bestTo or to - from > bestTo - best then best, bestTo = from, to end
    end
    for _, e in ipairs(hit) do
        if e.from - gap > from then Try(e.from - gap) end
        from = math.max(from, e.to + gap)
    end
    Try(math.max(from, bottom))
    return best, bestTo, tallest, hit
end

Summon.moved = {}

--- Where a dock column stands: point, x, y in UI units against UIParent, and
-- its floor, up from the screen's bottom.
--
-- It takes the largest clear stretch of the screen's edge, over or under what
-- Blizzard has there. One frame at a time used to be dodged, each by itself:
-- Blizzard's friends button, half way up, put the whole left column under it,
-- and its chat put the column mid-screen (Mykel, 2027-01-02). Only when no
-- stretch is MIN_SPAN of the screen does the column step aside, and never out
-- of its own third of it: the middle is the game's. (Charon: a
-- party frame's first rect at login left it under the screen's bottom.)
function Summon.Origin(side)
    local d = Summon.DOCK[side]
    local x, y = U(d.x), U(d.y)
    local reserve = U(Summon.Reserve())
    Summon.moved[side] = {}      -- by what, for /myui panels
    local ui = _G.UIParent
    local W = ui and ui.GetWidth and ui:GetWidth() or 0
    local H = ui and ui.GetHeight and ui:GetHeight() or 0
    if type(W) ~= "number" or type(H) ~= "number" or W <= 0 or H <= 0 then return d.point, x, y, reserve end
    local gap, colW = U(Summon.DOCK_GAP), Summon.ColumnWidth(side)
    local moved = Summon.moved[side]
    if side == "left" then
        for _, name in ipairs(Summon.EDGE_FRAMES.left) do
            local f = _G[name]
            local r = f and f.IsShown and f:IsShown() and EdgeRight(f)
            if r and r > 0 then x = math.max(x, r + gap) moved[1] = name end
        end
    end
    local list = {}
    for _, f in ipairs(Summon.GivenBack()) do
        local l, r, t, b = Rect(f)
        if l then
            list[#list + 1] = { l = l, r = r, from = H - t, to = H - b, name = f.GetName and f:GetName() or "a frame" }
        end
    end
    local home, from, to, tallest, hit = x, nil, nil, nil, nil
    local first, last           -- the best there is at the edge itself
    for _ = 1, #list + 1 do
        local cl, cr
        if side == "left" then cl, cr = x, x + colW else cr = W + x; cl = cr - colW end
        if first and (side == "left" and cr > W / 3 or side == "right" and cl < W * 2 / 3) then break end
        from, to, tallest, hit = Clear(list, cl, cr, -y, H - reserve, gap)
        for _, e in ipairs(hit) do
            moved[#moved + 1] = ("%s (%.0f to %.0f across, %.0f to %.0f down)"):format(e.name, e.l, e.r, e.from, e.to)
        end
        if not tallest or to - from >= H * Summon.MIN_SPAN then return d.point, x, -from, H - to end
        if not first then first, last = from, to end
        if side == "right" then x = tallest.l - W - gap else x = tallest.r + gap end
    end
    -- No room anywhere: at the edge, in what there is; or over what is there.
    if first and last - first >= H * Summon.LEAST_SPAN then return d.point, home, -first, H - last end
    return d.point, home, y, reserve
end

-- ---------------------------------------------------------------------------
-- Blizzard's buffs make room for the map
-- ---------------------------------------------------------------------------
-- 2027-01-01 (Mykel): with Blizzard's minimap gone its corner is a little
-- narrower than MyUI's column, and the buffs reach into it. The column went
-- under them, then the map shrank to fit; "enabling the map could nudge those
-- to the left instead". So while the corner is MyUI's they stand that much
-- further left.
--
-- AdjustPointsOffset moves a frame without running Edit Mode's SetPoint or
-- writing anything of Blizzard's: the saved layout never hears of it. Undone
-- while Edit Mode is open, so what the player sees and saves there is their
-- own. Not in combat.
Summon.NUDGED = { "BuffFrame", "DebuffFrame" }
Summon.nudges = {}      -- frame -> { dx = moved by, x = the offset that left }

local function FrameOffset(f)
    local _, rel, _, x = f:GetPoint(1)
    return type(x) == "number" and x or nil, rel
end

--- How far a frame stands moved now: 0 once Blizzard has placed it afresh.
local function NudgedBy(f)
    local n = Summon.nudges[f]
    local x = FrameOffset(f)
    if n and x and math.abs(x - n.x) < 0.05 then return n.dx end
    return 0
end

--- Is the top right corner MyUI's?
function Summon.HasCorner()
    local S = ns.Switches
    return not Summon.editing and S ~= nil and S.On("minimap") and not S.On("buffs")
           and not (ns.Places and ns.Places.Of("map") == "left")
end

--- Put the buffs where they belong: beside the column, or back.
function Summon.Nudge()
    if InCombatLockdown() then Summon.nudgeLater = true return false end
    Summon.nudgeLater = nil
    local ui = _G.UIParent
    local W, H = ui:GetWidth() or 0, ui:GetHeight() or 0
    local edge = W + U(Summon.DOCK.right.x) - Summon.ColumnWidth("right") - U(Summon.DOCK_GAP)
    local frames, own, need = {}, {}, 0
    for _, name in ipairs(Summon.NUDGED) do
        local f = _G[name]
        if f and f.AdjustPointsOffset and f.GetPoint and f.GetRect and FrameOffset(f) then
            frames[#frames + 1] = f
            own[f] = true
        end
    end
    local want = Summon.HasCorner() and W > 0
    for _, f in ipairs(frames) do
        local l, r, t = Rect(f)
        if want and l and f:IsShown() and t > H / 2 then
            local s = f:GetEffectiveScale() / ui:GetEffectiveScale()
            need = math.max(need, r - NudgedBy(f) * s - edge)
        end
    end
    local moved = false
    for _, f in ipairs(frames) do
        local _, rel = FrameOffset(f)
        -- One hung on the other goes along with it.
        local s = f:GetEffectiveScale() / ui:GetEffectiveScale()
        local dx = own[rel] and 0 or -need / s
        local by = dx - NudgedBy(f)
        if math.abs(by) > 0.05 then
            f:AdjustPointsOffset(by, 0)
            moved = true
        end
        Summon.nudges[f] = dx ~= 0 and { dx = dx, x = FrameOffset(f) } or nil
    end
    return moved
end

-- ---------------------------------------------------------------------------
-- The column: ceiling, floor, margins -- and how its panels share it
-- ---------------------------------------------------------------------------
-- 2026-11-26 (Mykel): "we have dynamic ceiling floor and leading and
-- trailing margin constraints. the panels should 'adjust' and not
-- arbitrarily end -- perhaps a set of default sizes -- what i am reacting to
-- is a panel that says +1 more; that has space below it -- or a long panel
-- that says +10 more that has a lot of space."
--
-- A column runs from its ceiling (Summon.Origin: the dock's top, under or
-- beside whatever Blizzard frame is in the way) to its floor (Summon.Floor:
-- the HUD's reserve, or the top of a Blizzard frame given back down there,
-- such as Blizzard's chat). Its leading margin is Origin's x; its trailing
-- edge is the panel width.
--
-- The panels in it share that height (Summon.Share). Each says how tall its
-- rows are, how many it has (want), how many it shows when space is short
-- (prefer: its default size) and the fewest it can show (min). In turn:
-- every panel its min; every panel up to its default; a panel opened with
-- "+N more" all it has; then whatever is left, one row at a time to the
-- panels that still have more. So "+N more" only ever shows when the
-- column is full. A panel stays in the column it was put in, whatever fits
-- (Mykel, 2027-01-01: moving to the other side is "no longer useful and adds
-- complexity"): folding one makes room.

--- What is left free at the bottom now, in SPEC units. Read once a layout.
function Summon.Reserve()
    if not Summon.reserve then
        local C = ns.Clear
        local ok, name = pcall(C.ActiveLayoutName)
        local other = ok and type(name) == "string" and not C.IsMyLayout(name)
        Summon.reserve = other and Summon.BOTTOM_OTHER or Summon.BOTTOM_RESERVE
    end
    return Summon.reserve
end

--- The column's floor, in UI units up from the screen's bottom.
function Summon.Floor(side)
    return (select(4, Summon.Origin(side)))
end

--- The height a column has for its panels; math.huge while the screen is
-- unknown.
function Summon.Span(side)
    local ui = _G.UIParent
    local H = ui and ui.GetHeight and ui:GetHeight() or 0
    if type(H) ~= "number" or H <= 0 then return math.huge end
    local _, _, top = Summon.Origin(side)
    return H + top - Summon.Floor(side)
end

-- ---------------------------------------------------------------------------
-- Folded: a panel's header alone
-- ---------------------------------------------------------------------------
-- 2027-01-01 (Mykel): "eventually we will need collapsable versions of these
-- panels"; "features is really MyUI home and should never be fully offscreen.
-- we need the XS version". Folded, a panel is a bar as tall as a header, in
-- the panel's place in the column, with the one thing worth knowing on it
-- (spec.summary). The panel itself is put away as if closed, so the map gives
-- the minimap back and nothing keeps itself current unseen.
--
-- The HOME panel (spec.home) folds where another would close.

--- Is this panel to be folded when it comes back? The home panel is, unless
-- its player is new or left it open.
local function FoldedAt(c)
    local was = ns.db and ns.db.folded and ns.db.folded[c.key]
    if was == nil and c.home then return ns.db ~= nil and ns.db.start ~= "light" end
    return was == true
end

local function KeepFold(c, on)
    if not ns.db then return end
    ns.db.folded = ns.db.folded or {}
    ns.db.folded[c.key] = on
end

--- What stands in the column for a panel: itself, or its bar.
function Summon.FrameOf(c)
    return c.folded and c.bar or c.frame
end

-- 2027-01-01 (Mykel): "the alignment in the XS views could be better", and
-- of a column in the middle: "odd ... because it's leaving room". The name is
-- at the left edge and what it says at the right, its kind's mark before it.
-- Pointed at, the buttons stand there instead. The whole bar is the button
-- that opens it.
Summon.BAR_TITLE = 170        -- the most a name takes (the map's: a zone)
Summon.CARD_W    = 280
Summon.CARD_ROWS = 8

-- A text as wide as it is, up to `most` (UI units); then it ends in dots.
local function Fit(t, most)
    t:SetWidth(0)
    local w = t.GetStringWidth and t:GetStringWidth()
    if type(w) ~= "number" or ns.Compat.IsSecret(w) or w > most then
        t:SetWidth(most)
        return most
    end
    return w
end

local function BuildBar(c)
    local bar = CreateFrame("Button", nil, UIParent)
    Summon.Depth(bar)
    bar:SetSize(U(Summon.WIDTH), U(Summon.HEADER_H))
    Summon.Surface(bar)
    bar.title = ns.Theme.Text(bar, ns.Theme.TITLE, "textPrimary", "LEFT")
    bar.title:SetPoint("LEFT", bar, "LEFT", U(Summon.PAD), 0)
    bar.title:SetWordWrap(false)
    bar.says = ns.Theme.Text(bar, 10, "textDim", "RIGHT")
    bar.says:SetWordWrap(false)
    bar.says:Show()
    bar.mark = Summon.Dot(bar)
    bar.mark:SetPoint("RIGHT", bar.says, "LEFT", -U(Summon.GAP), 0)     -- bar.Buttons places what it says
    bar.mark:Hide()
    bar.close = CloseButton(bar)
    bar.close:SetPoint("RIGHT", bar, "RIGHT", -U(Summon.PAD - 2), 0)
    -- Home has no close: what it says stays.
    -- What it says makes room for the close, and stays (Mykel, 2027-01-02:
    -- "some indicator on the bar even when i am hovering").
    function bar.Buttons(over)
        over = over and not c.home
        if over then bar.close:Show() else bar.close:Hide() end
        bar.says:ClearAllPoints()
        if over then bar.says:SetPoint("RIGHT", bar.close, "LEFT", -U(Summon.GAP), 0)
        else bar.says:SetPoint("RIGHT", bar, "RIGHT", -U(Summon.PAD), 0) end
        if bar.room then Fit(bar.says, bar.room - (over and U(12 + Summon.GAP) or 0)) end
        if bar.kind then bar.mark:Show() else bar.mark:Hide() end
    end
    local function Enter() bar.Buttons(true); Summon.ShowCard(c) end
    -- Onto one of its own buttons is not off the bar.
    local function Leave()
        if bar:IsMouseOver() then return end
        bar.Buttons(false)
        Summon.HideCard(c)
    end
    bar:SetScript("OnEnter", Enter)
    bar:SetScript("OnLeave", Leave)
    bar:SetScript("OnHide", function() bar.Buttons(false); Summon.HideCard(c) end)
    bar.close:HookScript("OnLeave", Leave)
    ns.Theme.Hover(bar, 0, ns.Theme.RADIUS)
    bar:SetScript("OnClick", function() c:Unfold() end)
    bar.close:SetScript("OnClick", function() c:Close("button") end)
    bar.Buttons(false)
    bar:Hide()
    c.bar = bar
    Summon.Resize(c)
    return bar
end

--- Pointed at, a bar lists what is behind it on a card beside it: each with
-- its mark, and in words what it is (Mykel, 2027-01-01: "we need the type
-- indicator / tooltip / something... otherwise it is confusing").
-- spec.peek(n) returns up to n of { mark, text, note }.
function Summon.ShowCard(c)
    local list = c.peek and c.peek(Summon.CARD_ROWS) or {}
    if #list == 0 then return Summon.HideCard(c) end
    local card = Summon.card
    if not card then
        card = CreateFrame("Frame", "MyUISummonCard", UIParent)
        Summon.Depth(card, 20)
        card:SetWidth(U(Summon.CARD_W))
        Summon.Surface(card)
        card.rows = {}
        for i = 1, Summon.CARD_ROWS do
            local r = CreateFrame("Frame", nil, card)
            r:SetHeight(U(Summon.ROW_H))
            local y = -U(4) - (i - 1) * U(Summon.ROW_H)
            r:SetPoint("TOPLEFT", card, "TOPLEFT", U(Summon.PAD), y)
            r:SetPoint("TOPRIGHT", card, "TOPRIGHT", -U(Summon.PAD), y)
            r.dot = Summon.Dot(r)
            r.dot:SetPoint("LEFT")
            r.note = ns.Theme.Text(r, 10, "textDim", "RIGHT")
            r.note:SetPoint("RIGHT")
            r.text = ns.Theme.Text(r, 11, "textPrimary", "LEFT")
            r.text:SetPoint("LEFT", r.dot, "RIGHT", U(Summon.GAP), 0)
            r.text:SetPoint("RIGHT", r.note, "LEFT", -U(Summon.GAP), 0)
            r.text:SetWordWrap(false)
            card.rows[i] = r
        end
        Summon.card = card
    end
    card.of = c
    card:SetScale(c.k)   -- lint:allow R3 a constant from Summon.SIZES, never a unit value
    for i, r in ipairs(card.rows) do
        local e = list[i]
        if e then
            r.dot:SetHue(e.mark or "textDim")
            r.text:SetText(e.text or "")
            ns.Theme.Tint(r.text, e.quality)
            r.note:SetText(e.note or "")
            r:Show()
        else
            r:Hide()
        end
    end
    card:SetHeight(#list * U(Summon.ROW_H) + U(8))
    card:ClearAllPoints()
    -- On the side away from the screen's edge.
    if c.dock == "left" then
        card:SetPoint("TOPLEFT", c.bar, "TOPRIGHT", U(8), 0)
    else
        card:SetPoint("TOPRIGHT", c.bar, "TOPLEFT", -U(8), 0)
    end
    card:Show()
    return true
end

function Summon.HideCard(c)
    local card = Summon.card
    if not card or card.of ~= c then return false end
    card.of = nil
    card:Hide()
    return false
end

--- Write a folded panel's bar. Safe to call for any panel, at any time.
function Summon.PaintBar(c)
    if not (c and c.open and c.folded and c.bar) then return false end
    -- What it says; its colour: amber for something to do, dim for nothing
    -- new; its kind, as the panel marks it; and how many are new.
    local says, hue, mark, new, quality
    if c.summary then says, hue, mark, new, quality = c.summary() end
    local bar = c.bar
    bar.title:SetText((c.names and c.names() or c.title) .. (new and (" \194\183 " .. (new > 99 and "99+" or new)) or ""))
    bar.kind = mark
    if mark then bar.mark:SetHue(mark) end
    if Summon.card and Summon.card.of == c then Summon.ShowCard(c) end
    bar.says:SetText(says or "")
    ns.Theme.Tint(bar.says, quality, hue)
    local room = U(Summon.WIDTH - 2 * Summon.PAD - 2 * Summon.GAP) - Fit(bar.title, U(Summon.BAR_TITLE))
    bar.room = room - (mark and U(Summon.DOT + Summon.GAP) or 0)
    bar.Buttons(bar:IsMouseOver())
    return true
end

-- What a panel needs: its chrome, its row height, its counts.
local function Measure(c)
    local m = { fixed = c.want == nil }
    if c.folded then
        m.fixed = true
        m.chrome, m.rowH, m.want, m.prefer, m.min = U(Summon.HEADER_H) * c.k, 1, 0, 0, 0
        return m
    end
    if m.fixed then
        m.chrome = (c.frame:GetHeight() or 0) * c.k
        m.rowH, m.want, m.prefer, m.min = 1, 0, 0, 0
        return m
    end
    m.rowH = c.rowH and c.rowH() or U(Summon.ROW_H)
    m.want = math.max(1, c.want() or 1)       -- an empty panel still says so
    -- After want: a panel may learn its chrome while counting (the quest
    -- list's waypoint objectives).
    m.chrome = c.chrome and c.chrome() or Summon.Height(0, true, true)
    m.min = math.min(m.want, c.min and c.min() or 3)
    m.prefer = math.max(m.min, math.min(m.want, c.prefer and c.prefer() or m.want))
    -- On the screen, at the panel's own size.
    m.rowH, m.chrome = m.rowH * c.k, m.chrome * c.k
    return m
end

--- Share a column's height among its panels; sets c.alloc on each.
function Summon.Share(col, span)
    local gap = U(Summon.DOCK_GAP)
    local budget = span - math.max(0, #col - 1) * gap
    local ms = {}
    for i, c in ipairs(col) do
        ms[i] = Measure(c)
        c.alloc = ms[i].min
        budget = budget - ms[i].chrome - ms[i].min * ms[i].rowH
    end
    local function give(limit)
        local more = true
        while more do
            more = false
            for i, c in ipairs(col) do
                local m = ms[i]
                local cap = limit(c, m)
                if not m.fixed and c.alloc < cap and budget >= m.rowH then
                    c.alloc = c.alloc + 1
                    budget = budget - m.rowH
                    more = true
                end
            end
        end
    end
    give(function(_, m) return m.prefer end)
    give(function(c, m) return c.expanded and c.expanded() and m.want or 0 end)
    give(function(_, m) return m.want end)
    return budget
end

--- How tall a docked panel may be (kept for callers that ask): its share.
function Summon.Room(c)
    if not (c and c.dock) then return math.huge end
    return Summon.Span(c.dock)
end

--- How many rows a panel shows: its share once the column has been laid
-- out, otherwise as many as fit in the room.
function Summon.FitRows(c, rowHeight, hasFilters, hasFooter)
    if c and c.alloc then return c.alloc end
    local room = Summon.Room(c)
    if room == math.huge then return math.huge end
    room = room / (c and c.k or 1)
    local chrome = Summon.Height(0, hasFilters, hasFooter)
    return math.max(1, math.floor((room - chrome) / rowHeight))
end

--- The rows a panel shows: its share, or its default before the first
-- layout.
function Summon.Rows(c, default)
    if c and c.alloc then return c.alloc end
    return default
end

function Summon.Layout()
    -- A panel's Refresh asks for a layout, and a layout refreshes panels so
    -- they draw what they were given: once at a time.
    if Summon.busy then return end
    Summon.busy = true
    Summon.reserve = nil
    local columns = { left = {}, right = {} }
    for _, c in pairs(Summon.all) do
        if c.dock and c.open and columns[c.dock] then
            local col = columns[c.dock]
            col[#col + 1] = c
        end
    end
    -- On the right the notifications come last: under the features.
    -- Home comes last: the top is for what you look at while you play
    -- (Mykel, 2027-01-01).
    local function Order(c)
        if c.home then return 99 end
        if c.key == "history" and c.dock == "right" then return 7 end
        return c.order or 0
    end
    local function byOrder(a, b) return Order(a) < Order(b) end
    for _, col in pairs(columns) do table.sort(col, byOrder) end
    Summon.Nudge()
    for side, col in pairs(columns) do
        if Summon.Span(side) ~= math.huge then Summon.Share(col, Summon.Span(side)) end
    end
    local order = {}
    for _, col in pairs(columns) do
        for _, c in ipairs(col) do
            if c.folded then Summon.PaintBar(c) elseif c.refresh then order[#order + 1] = c end
        end
    end
    table.sort(order, byOrder)
    for _, c in ipairs(order) do pcall(c.refresh) end
    Summon.busy = false
    for side, col in pairs(columns) do
        local point, ox, oy = Summon.Origin(side)
        local prev
        for _, c in ipairs(col) do
            local f = Summon.FrameOf(c)
            f:ClearAllPoints()
            if prev then
                local edge = side == "left" and "LEFT" or "RIGHT"
                f:SetPoint("TOP" .. edge, Summon.FrameOf(prev), "BOTTOM" .. edge, 0, -U(Summon.DOCK_GAP) / c.k)
            else
                -- A frame's offsets are in its own scale.
                f:SetPoint(point, UIParent, point, ox / c.k, oy / c.k)
            end
            prev = c
        end
    end
    return columns
end

--- A docked panel's resting place while closed (peek can still show the
-- quest list): the top of its column.
function Summon.Home(c)
    if not (c.dock and Summon.DOCK[c.dock]) then return end
    local point, x, y = Summon.Origin(c.dock)
    c.frame:ClearAllPoints()
    c.frame:SetPoint(point, UIParent, point, x / c.k, y / c.k)
end

--- Give a panel the shared behaviour. spec: { key, frame, header (from
-- Chrome), show = function() end, hide = function() end }. show and hide
-- do the panel's own opening and closing; this decides when.
function Summon.Attach(spec)
    local c = { key = spec.key, frame = spec.frame, header = spec.header,
                show = spec.show, hide = spec.hide, open = false,
                dock = spec.dock and ns.Places and ns.Places.Of(spec.key) or spec.dock,
                order = spec.order, refresh = spec.refresh,
                -- How it shares its column (Summon.Share); none: a fixed size.
                rowH = spec.rowH, want = spec.want, prefer = spec.prefer, min = spec.min,
                -- Folded (Summon.FrameOf), and the panel that never goes.
                title = spec.title or spec.key, summary = spec.summary, names = spec.names, peek = spec.peek, home = spec.home, folded = false,
                scrolled = spec.scrolled, above = spec.above,      -- what stands over its list
                chrome = spec.chrome, expanded = spec.expanded, resized = spec.resized,
                -- Its alpha is the reveal engine's, under this name.
                entry = spec.entry }
    -- Panels that asked to close on Escape (they put themselves in
    -- UISpecialFrames before attaching); one that always shows is taken out (SyncEscape).
    do
        local name = spec.frame and spec.frame.GetName and spec.frame:GetName()
        for _, n in ipairs(type(_G.UISpecialFrames) == "table" and _G.UISpecialFrames or {}) do
            if n == name then c.escapes = true end
        end
    end
    Summon.all[spec.key] = c
    Summon.Resize(c)

    function c:ShowMode() return Summon.ShowMode(self.key) end
    function c:SetShow(mode) return Summon.SetShow(self.key, mode) end
    --- Does it stay, whatever happens round it?
    function c:Stays() return self:ShowMode() == "always" end

    --- keep: it comes back by itself, folded if it was. Asked for, a panel
    -- is always the whole of it.
    function c:Open(keep)
        if self.open then
            if self.folded and not keep then return self:Unfold() end
            return true
        end
        if keep and FoldedAt(self) then
            self.open, self.folded, self.resume = true, true, nil
            if not self.bar then BuildBar(self) end
            self.bar:Show()
            Summon.Layout()
            return true
        end
        self.folded = false
        if self.show() == false then return false end
        self.open, self.resume = true, nil
        if not keep then KeepFold(self, false) end
        Summon.Layout()
        return true
    end

    --- Down to its header. passing: for a fight only, not remembered.
    function c:Fold(passing)
        if not self.open then return false end
        if not passing then KeepFold(self, true) end
        if self.folded then return true end
        self.folded = true
        Summon.ScrollOff(self)
        self.hide()
        if not self.bar then BuildBar(self) end
        self.bar:Show()
        Summon.Layout()
        return true
    end

    function c:Unfold(passing)
        if not (self.open and self.folded) then return false end
        self.folded = false
        if self.show() == false then self.folded = true return false end
        if not passing then KeepFold(self, false) end
        self.resume = nil
        self.bar:Hide()
        Summon.Layout()
        return true
    end

    function c:Close(why)
        if not self.open then return false end
        self.closedBy = why
        if self.home then return self:Fold() end
        self.open = false
        self.resume = why == "combat" and self:ShowMode() ~= "asked" or nil
        Summon.ScrollOff(self)
        if self.folded then self.bar:Hide() else self.hide() end
        Summon.Home(self)
        Summon.Layout()
        return true
    end

    --- Its feature was just switched on: up, and there to stay. 2027-01-01
    -- (Mykel): "it is on but not showing" -- a list that only comes on a key
    -- nobody has set is not on.
    function c:Present()
        if DB()[self.key] == nil then self:SetShow("always") end
        return self:Open()
    end

    if c.header then
        c.header.fold:Show()
        c.header.fold:SetScript("OnClick", function() c:Fold() end)
        c.header.strip:SetScript("OnClick", function() c:Fold() end)
        c.header.close:SetScript("OnClick", function() c:Close("button") end)
    end
    -- Hidden by something else. Escape hides the frame itself: that is a
    -- close like any other. But OnHide also runs when a PARENT hides (Alt-Z,
    -- a cinematic), with the frame still shown and about to come back; taking
    -- that for a close left panels up that neither key nor x could shut.
    c.frame:HookScript("OnHide", function(f)
        if c.open and not c.folded and not f:IsShown() then c:Close("hidden") end
    end)
    Summon.SyncEscape(c)
    return c
end

--- Escape closes a panel only if it is not to stay. Charon: the pinned
-- panels on the left kept vanishing -- the three in UISpecialFrames (the
-- history, the debug log, the features), which Escape hides whatever
-- else it is closing, such as the spellbook. The right column's panels
-- were never in it, and never vanished.
function Summon.SyncEscape(c)
    local list = _G.UISpecialFrames
    local name = c.frame and c.frame.GetName and c.frame:GetName()
    if type(list) ~= "table" or type(name) ~= "string" then return end
    local at
    for i, n in ipairs(list) do if n == name then at = i end end
    if c:Stays() then
        if at then table.remove(list, at) end
    elseif not at and c.escapes then
        list[#list + 1] = name
    end
end

--- Combat puts away every summoned panel that is not to stay.
function Summon.OnCombat()
    Summon.turn = (Summon.turn or 0) + 1      -- nothing comes back mid-fight
    for _, c in pairs(Summon.all) do
        if c.open and not c:Stays() then
            if not c.home then c:Close("combat")
            elseif not c.folded then
                c:Fold(true)
                c.resume = true
            end
        end
    end
end

-- 2027-01-01 (Mykel): "I don't like how abruptly panels pop in after
-- combat". They wait until the fight is surely over, then fade in together.
-- Opened by hand, a panel is still there at once.
Summon.BACK_AFTER = 2.0
Summon.BACK_FADE  = 0.8

--- Fade an opening panel in slowly.
function Summon.FadeIn(c)
    if c.entry and not c.folded then
        local e = ns.Registry.Get(c.entry)
        if e then e.slowIn = Summon.BACK_FADE end
        return
    end
    -- Stepped by hand, not an Alpha animation: a panel holds other frames
    -- (the minimap) whose own alpha is not ours to animate.
    local start = ns.Reveal.Now()
    local f = Summon.FrameOf(c)
    c.fading = start
    f:SetAlpha(0)
    local function step()
        if c.fading ~= start then return end
        local at = c.open and math.min((ns.Reveal.Now() - start) / Summon.BACK_FADE, 1) or 1
        f:SetAlpha(at)
        if at < 1 then C_Timer.After(0.02, step) else c.fading = nil end
    end
    C_Timer.After(0.02, step)
end

--- The fight is over: what it put away comes back, unless another starts.
function Summon.AfterCombat()
    local turn = (Summon.turn or 0) + 1
    Summon.turn = turn
    C_Timer.After(Summon.BACK_AFTER, function()
        if Summon.turn ~= turn or InCombatLockdown() then return end
        for _, c in pairs(Summon.all) do
            if c.resume and not c.open then
                if FoldedAt(c) and not c.bar then BuildBar(c) end
                c.folded = FoldedAt(c)
                Summon.FadeIn(c)
                c:Open(true)
            elseif c.resume and c.folded then
                c:Unfold(true)
            end
            c.resume = nil
        end
    end)
end

--- At login what was open comes back, and the home panel always: a reload
-- with every panel closed left an empty screen (Mykel, 2027-01-01).
function Summon.Restore()
    local opened = {}
    -- What was up as you left. Closed by hand stays closed, whatever its
    -- setting; with no record of it, the ones that always show.
    local was = ns.db and ns.db.wasOpen
    for key, c in pairs(Summon.all) do
        local mode = c:ShowMode()
        local back = mode == "always"
        if was then back = was[key] == true and mode ~= "asked" end
        if (c.home or back) and not c.open then
            local ok, err = pcall(c.Open, c, true)
            opened[#opened + 1] = key .. (ok and "" or (" failed: " .. tostring(err)))
        end
    end
    -- Charon: pinned panels on the left did not come back at login.
    if ns.Dev then ns.Dev.Add("layout", "panels back: " .. table.concat(opened, ", ")) end
end

--- What is open as the UI goes away comes back with it --
-- what a fight has put away included.
function Summon.Remember()
    if not ns.db then return end
    local open = {}
    for key, c in pairs(Summon.all) do
        if c.open or c.resume then open[key] = true end
    end
    ns.db.wasOpen = open
end

function Summon.OnLogin()
    local driver = CreateFrame("Frame", "MyUISummonDriver", UIParent)
    driver:RegisterEvent("PLAYER_REGEN_DISABLED")
    driver:RegisterEvent("PLAYER_REGEN_ENABLED")
    -- Blizzard's party frames, given back, appear with a group: the columns
    -- move off them once they have (Summon.Origin).
    driver:RegisterEvent("GROUP_ROSTER_UPDATE")
    driver:RegisterEvent("PLAYER_LOGOUT")     -- a /reload too
    driver:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
    local reg = _G.EventRegistry
    if type(reg) == "table" and reg.RegisterCallback then
        reg:RegisterCallback("EditMode.Enter", function() Summon.editing = true; Summon.Nudge() end, Summon)
        reg:RegisterCallback("EditMode.Exit", function()
            Summon.editing = nil
            C_Timer.After(0, Summon.Layout)
        end, Summon)
    end
    -- The raid manager opening or closing moves the left column with it.
    for _, fn in ipairs({ "CompactRaidFrameManager_Expand", "CompactRaidFrameManager_Collapse" }) do
        if type(_G[fn]) == "function" then
            hooksecurefunc(fn, function() C_Timer.After(0, Summon.Layout) end)
        end
    end
    driver:SetScript("OnEvent", function(_, event)
        if event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
            if not Summon.relayoutQueued then
                Summon.relayoutQueued = true
                C_Timer.After(0.5, function() Summon.relayoutQueued = false; Summon.Layout() end)
            end
            return
        end
        if event == "PLAYER_LOGOUT" then Summon.Remember() return end
        -- Blizzard has placed its frames afresh.
        if event == "EDIT_MODE_LAYOUTS_UPDATED" then C_Timer.After(0, Summon.Layout) return end
        if event == "PLAYER_REGEN_ENABLED" and Summon.nudgeLater then Summon.Layout() end
        if event == "PLAYER_REGEN_ENABLED" then Summon.AfterCombat() else Summon.OnCombat() end
    end)
    Summon.driver = driver
    -- After everything that attaches a panel has built (Core runs this last).
    C_Timer.After(0, Summon.Restore)
    -- Blizzard's frames settle after login (Charon: a column placed against
    -- a party frame's first rect landed off the screen): look again.
    driver:RegisterEvent("PLAYER_ENTERING_WORLD")
    for _, t in ipairs(Summon.SETTLE) do C_Timer.After(t, Summon.Layout) end
end

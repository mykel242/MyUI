-- MyUI :: Frames.lua
-- SPEC.md 2, built once at its permanent anchor.
--
-- Phase 1 only. No behaviour, no reveal logic, no data -- every bar is an empty
-- trough and every string is blank. Position is fixed forever in this design,
-- because muscle memory is the whole argument for letting things be invisible,
-- so it has to be right before anything animates.
--
-- Every number below is the number printed in SPEC.md, wrapped in U(). If the
-- mock-canvas reading is wrong, Scale.MOCK_TO_UNIT is the single edit.

local ADDON, ns = ...

local Scale, Palette, Registry = ns.Scale, ns.Palette, ns.Registry

local Frames = {}
ns.Frames = Frames

local U = function(v) return Scale.U(v) end

-- SPEC.md specifies anchors, sizes, alphas and colours in detail and never
-- mentions frame strata. MEDIUM is the default and it works on this machine's
-- layout -- the bars are visible where the spec puts them. It is set explicitly
-- anyway, because "whatever the default happens to be" is not a decision, and a
-- HUD that shares a layer with the action bars is one Edit Mode change away
-- from disappearing behind them. Raise to HIGH if that ever happens.
Frames.STRATA = "MEDIUM"

-- SPEC.md gives type sizes in mock pixels like every other measurement, so they
-- go through the same conversion. 12pt reads as 9.6 units.
Frames.FONT = _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local FONT = Frames.FONT

local function Fill(parent, colorName, layer)
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    t:SetColorTexture(Palette.Get(colorName))
    return t
end

-- SPEC.md 7's palette is light-on-dark: near-white text, faint white troughs.
-- Over bright scenery -- desert sand, firelight, anything golden -- the whole
-- HUD washes out and the small type becomes unreadable. Found in game, and it
-- applies to every string the addon draws, not just the rail's.
--
-- A shadow costs nothing and introduces no fifteenth colour: tickDark is
-- already rgba(0,0,0,0.55), which is what a shadow wants anyway. OUTLINE is
-- stronger but thickens the type, which the design's restraint argues against,
-- so it is offered rather than imposed.
Frames.TEXT_STYLES = { shadow = true, outline = true, none = true }

function Frames.TextStyle()
    if ns.db and ns.db.textStyle and Frames.TEXT_STYLES[ns.db.textStyle] then
        return ns.db.textStyle
    end
    return "shadow"
end

-- A shadow rescues light text on a light backdrop. It does nothing for the dim
-- greys: SPEC 6 originally named rgba(115,119,126,1) for the rail age, a
-- mid-grey, and mid-grey on the mid-brown of a cave floor has almost no
-- contrast in either direction. Verified in game 2026-08-27 -- the age and the
-- "+N more" count are unreadable over ordinary terrain, and the Phase 3
-- acceptance step for them only passed with the lift on.
--
-- Phase 3 shipped that lift as a deliberate deviation and raised it. THE
-- AMENDED SPEC 7 ADOPTS IT: dim text is rgba(173,177,184,1), which was already
-- the secondary value, so the two palette entries collapsed into one textDim
-- and the palette went from fourteen colours to thirteen.
--
-- So "lift" is no longer a deviation -- it is the spec, and it is simply what
-- the palette holds. Nothing is remapped at draw time any more. The command
-- survives as the debug affordance the amendment kept: "normal" draws dim text
-- in the superseded value so the original intent can still be checked in game.
Frames.CONTRAST_LEVELS = { normal = true, lift = true }

-- Deliberately NOT a palette entry. SPEC 7 is closed at thirteen and this is
-- not one of them -- it is the value the amendment removed, kept reachable for
-- one diagnostic command and drawn nowhere else.
local SUPERSEDED_DIM = { 115 / 255, 119 / 255, 126 / 255, 1 }

function Frames.Contrast()
    if ns.db and ns.db.contrast and Frames.CONTRAST_LEVELS[ns.db.contrast] then
        return ns.db.contrast
    end
    return "lift"
end

--- The colour a string draws in, after the contrast setting. Returns four
-- floats rather than a palette name, because "normal" resolves to a value that
-- is deliberately outside the palette and Palette.Get would refuse it.
function Frames.TextColor(name)
    if name == "textDim" and Frames.Contrast() == "normal" then
        return SUPERSEDED_DIM[1], SUPERSEDED_DIM[2],
               SUPERSEDED_DIM[3], SUPERSEDED_DIM[4]
    end
    return Palette.Get(name)
end

--- Apply the current legibility treatment to one string.
local function Legible(fs, size)
    local style = Frames.TextStyle()
    if style == "outline" then
        fs:SetFont(FONT, U(size), "OUTLINE")
        fs:SetShadowOffset(0, 0)
    else
        fs:SetFont(FONT, U(size), "")
        if style == "shadow" then
            local px = Scale.Hairline()
            fs:SetShadowColor(Palette.Get("tickDark"))
            fs:SetShadowOffset(px, -px)
        else
            fs:SetShadowOffset(0, 0)
        end
    end
end

--- A string in the addon's type. Every FontString goes through here so the
-- legibility treatment is one decision rather than a dozen.
function Frames.Text(parent, size, colorName, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs.__size = size
    fs.__color = colorName
    Legible(fs, size)
    fs:SetTextColor(Frames.TextColor(colorName))
    fs:SetJustifyH(justify)
    Frames.strings = Frames.strings or {}
    Frames.strings[#Frames.strings + 1] = fs
    return fs
end

local Text = Frames.Text

--- Anchor one of MyUI's own frames where the layout profile says, moved
-- sideways by dx SPEC units.
function Frames.PlaceOne(frame, key, dx)
    local point, rel, x, y = ns.Layout.Pos(key)
    frame:ClearAllPoints()
    frame:SetPoint(point, UIParent, rel, U(x + (dx or 0)), U(y))
end

-- ---------------------------------------------------------------------------
-- The pet split (round 004 play, Mykel): with a pet out, SelfStack and a pet
-- stack sit side by side, each 45% of SelfStack's width with 10% between,
-- so together they take SelfStack's place exactly.
-- ---------------------------------------------------------------------------

-- 2026-11-23 (Mykel): player, target and focus "all the same width in a
-- stack that doesn't overlap", the target's width the default. The pet
-- split still halves the player's (to be sorted later).
Frames.UNIT_W = 400
Frames.SELF_W = Frames.UNIT_W
Frames.SPLIT = 0.45

function Frames.SelfWidth()
    return Frames.split and Frames.SELF_W * Frames.SPLIT or Frames.SELF_W
end

--- Centre offsets of the two halves from SelfStack's own anchor.
function Frames.SplitOffset()
    local w = Frames.SELF_W * Frames.SPLIT
    return w / 2 + Frames.SELF_W * (1 - 2 * Frames.SPLIT) / 2
end

local function SizeBars(w, health, tick20, tick40, ...)
    health:SetWidth(U(w))
    if health.danger then health.danger:SetWidth(U(w) * Frames.DANGER_SPAN) end
    -- The 20% and 40% marks, still by construction from the width.
    tick20:ClearAllPoints(); tick20:SetPoint("TOPLEFT", health, "TOPLEFT", U(w * 0.2), 0)
    tick40:ClearAllPoints(); tick40:SetPoint("TOPLEFT", health, "TOPLEFT", U(w * 0.4), 0)
    for i = 1, select("#", ...) do
        local bar = select(i, ...)
        if bar then bar:SetWidth(U(w)) end
    end
end

--- Full width, or the left half of the split. Plain frames: any time.
function Frames.SetSplit(on)
    Frames.split = on and true or false
    if not Frames.built then return end
    local stack = Registry.Get("SelfStack").frame
    local w = Frames.SelfWidth()
    stack:SetWidth(U(w))
    SizeBars(w, stack.health, stack.tick20, stack.tick40, stack.resource, stack.cast, stack.xp)
    local low = ns.Bars and ns.Bars.low
    if low then SizeBars(w, low.health, low.tick20, low.tick40) end
    Frames.Place()
end

--- Re-anchor SelfStack and the target strip (plain frames: any time).
function Frames.Place()
    if not Frames.built then return end
    Frames.PlaceOne(Registry.Get("SelfStack").frame, "SelfStack", Frames.split and -Frames.SplitOffset() or 0)
    Frames.PlaceOne(Registry.Get("TargetStrip").frame, "TargetStrip")
end

-- ---------------------------------------------------------------------------
-- The health percentage (round 004, Mykel): on the middle of its own bar, on
-- a dark pill -- or just above the bar with no pill. Replaces the number left
-- of the self bar; the target's number joins it. The pill is tickDark, a
-- palette colour, so the palette stays closed.
-- ---------------------------------------------------------------------------

Frames.PCT_STYLES = { pill = true, above = true }

--- The amber label on a unit frame: PLAYER, TARGET, FOCUS.
-- Charon play: outside the frame, left of the bar, the labels sat on the
-- Cooldown Manager's left wing, which reaches the bar's column now that the
-- bar is under the stack. So they lead the text row instead, inside the
-- column, and the name follows them.
Frames.LABEL_W = 44

function Frames.UnitLabel(frame, bar, text, name)
    local label = Frames.Text(frame, 10, "notifAmber", "LEFT")
    label:SetText(text)
    label:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, U(Frames.ROW_GAP))
    label:SetWidth(U(Frames.LABEL_W))
    if name then
        name:ClearAllPoints()
        name:SetPoint("BOTTOMLEFT", label, "BOTTOMRIGHT", U(4), 0)
        name:SetPoint("BOTTOMRIGHT", bar, "TOP", -U(Frames.NAME_CLEAR), U(Frames.ROW_GAP))
    end
    frame.label = label
    return label
end
Frames.ROW_GAP = 2     -- the text row's bottom, above its bar

function Frames.PctStyle()
    local s = ns.db and ns.db.pct
    return Frames.PCT_STYLES[s] and s or "above"   -- Mykel: "much cleaner"
end

--- Anchor a pill to its bar in the current style. Also re-run after the pill
-- or its bar is reparented: a new parent resets the frame level.
function Frames.PlacePill(pill)
    local bar, size = pill.bar, pill.size
    pill:SetFrameLevel(bar:GetFrameLevel() + 3)
    pill:ClearAllPoints()
    if Frames.PctStyle() == "above" then
        -- Exactly the text's height, so its bottom sits on the name's line.
        pill:SetSize(U(size * 2 + 8), U(size))
        pill:SetPoint("BOTTOM", bar, "TOP", 0, U(Frames.ROW_GAP))
        pill.bg:Hide()
    else
        pill:SetSize(U(size * 2 + 8), U(size + 4))
        pill:SetPoint("CENTER", bar, "CENTER", 0, 0)
        pill.bg:Show()
    end
end

--- A pill on `bar`, child of `parent`, holding a centred number of `size` pt.
-- Returns the pill and its string.
function Frames.Pill(parent, bar, size)
    local pill = CreateFrame("Frame", nil, parent)
    pill.bar, pill.size = bar, size
    local bg = pill:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(pill)
    bg:SetColorTexture(Palette.Get("tickDark"))
    pill.bg = bg
    local fs = Text(pill, size, "textPrimary", "CENTER")
    fs:SetSize(U(size * 2 + 8), U(size))
    fs:SetPoint("CENTER", pill, "CENTER", 0, 0)
    pill.text = fs
    Frames.pills = Frames.pills or {}
    Frames.pills[#Frames.pills + 1] = pill
    Frames.PlacePill(pill)
    return pill, fs
end

--- Name (left) and level (right, dim) on one row with the percentage, their
-- bottoms ROW_GAP above the bar, so the three read as one line.
Frames.NAME_CLEAR = 26   -- half the centred percentage, plus a little air

function Frames.TextRow(group, bar)
    local name = Text(group, 11, "textPrimary", "LEFT")
    name:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, U(Frames.ROW_GAP))
    -- Round 004 play: a long name ("Crenna Earth-Daughter") ran under the
    -- percentage centred above the bar. It stops short of it, truncated.
    name:SetPoint("BOTTOMRIGHT", bar, "TOP", -U(Frames.NAME_CLEAR), U(Frames.ROW_GAP))
    name:SetWordWrap(false)
    local level = Text(group, 11, "textDim", "RIGHT")
    level:SetPoint("BOTTOMRIGHT", bar, "TOPRIGHT", 0, U(Frames.ROW_GAP))
    return name, level
end

function Frames.SetPctStyle(style)
    if not Frames.PCT_STYLES[style] then return nil end
    if ns.db then ns.db.pct = style end
    for _, pill in ipairs(Frames.pills or {}) do Frames.PlacePill(pill) end
    return style
end

--- Re-apply the treatment to every string already created.
function Frames.RestyleText()
    for _, fs in ipairs(Frames.strings or {}) do
        Legible(fs, fs.__size)
        fs:SetTextColor(Frames.TextColor(fs.__color))
    end
end

--- An empty bar: a trough with a fill that carries no value yet.
-- A StatusBar rather than a plain texture, because Phase 4 forwards a secret
-- into SetValue and changing the frame type later would move the anchors this
-- phase exists to settle.
local function Bar(parent, w, h)
    local bar = CreateFrame("StatusBar", nil, parent)
    bar:SetSize(U(w), U(h))
    bar:SetMinMaxValues(0, 1)

    local trough = bar:CreateTexture(nil, "BACKGROUND")
    trough:SetAllPoints()
    trough:SetColorTexture(Palette.Get("trough"))
    bar.trough = trough

    local fill = bar:CreateTexture(nil, "ARTWORK")
    fill:SetColorTexture(Palette.Get("fill"))
    bar:SetStatusBarTexture(fill)
    bar.fill = fill

    -- Phase 1 has no data, so the value stays at the minimum and the fill draws
    -- nothing. Only the trough is visible, at 14% white -- which is what SPEC 2
    -- asks for and is meant to be quiet.
    bar:SetValue(0)

    return bar
end

Frames.Bar, Frames.Fill = Bar, Fill

-- ---------------------------------------------------------------------------
-- The hover edge (round 004 play, Mykel: "tying all the hovers into a
-- shared design language"): one 1 px light line around whatever the pointer
-- is on -- your bar, the pet, the focus, the target, party rows, pet
-- buttons -- `pad` SPEC units outside the frame so it never touches text.
-- ---------------------------------------------------------------------------

function Frames.Edge(frame, pad, colour)
    local px, p = Scale.Hairline(), U(pad or 0)
    local edge = { lines = {} }
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = frame:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(Palette.Get(colour or "fill"))
        if side == "TOP" or side == "BOTTOM" then
            local dy = side == "TOP" and p or -p
            t:SetHeight(px)
            t:SetPoint(side .. "LEFT", frame, side .. "LEFT", -p, dy)
            t:SetPoint(side .. "RIGHT", frame, side .. "RIGHT", p, dy)
        else
            local dx = side == "LEFT" and -p or p
            t:SetWidth(px)
            t:SetPoint("TOP" .. side, frame, "TOP" .. side, dx, p)
            t:SetPoint("BOTTOM" .. side, frame, "BOTTOM" .. side, dx, -p)
        end
        t:Hide()
        edge.lines[#edge.lines + 1] = t
    end
    function edge:Show(c)
        for _, t in ipairs(self.lines) do
            if c then t:SetColorTexture(Palette.Get(c)) end
            t:Show()
        end
    end
    function edge:Hide() for _, t in ipairs(self.lines) do t:Hide() end end
    function edge:IsShown() return self.lines[1]:IsShown() end
    return edge
end

--- The hover edge, shown while the pointer is on `frame` (hooked: a secure
-- frame's own scripts are untouched).
function Frames.HoverEdge(frame, pad)
    local edge = Frames.Edge(frame, pad, "fill")
    frame:HookScript("OnEnter", function() edge:Show() end)
    frame:HookScript("OnLeave", function() edge:Hide() end)
    frame.__hoverEdge = edge
    return edge
end

-- Round 004 (Mykel): a red-to-clear gradient under a health bar's fill, over
-- its first 35% -- the low-health warning's threshold. The fill covers it;
-- as health falls the empty part uncovers it from the clear end, so red
-- shows only when low, and more of it the lower. A static texture: it reads
-- nothing, and needs no curve. Danger's hue fading to clear (no new colour).
Frames.DANGER_SPAN = 0.35

function Frames.DangerGradient(bar, w, h)
    -- The fill over it is opaque (round 004 play: a pink tint at full
    -- health)...
    local fr, fg, fb = Palette.Get("fill")
    bar.fill:SetColorTexture(fr, fg, fb, 1)
    -- ...and the gradient is clipped to the empty part of the bar, right of
    -- the fill's edge: at a resting alpha every region draws translucent, so
    -- an opaque fill alone still let it through. The gradient itself stays
    -- fixed to the bar -- only the window onto it moves.
    local clip = CreateFrame("Frame", nil, bar)
    if clip.SetClipsChildren then clip:SetClipsChildren(true) end
    local edge = bar.GetStatusBarTexture and bar:GetStatusBarTexture() or bar.fill
    clip:SetPoint("TOPLEFT", edge or bar, edge and "TOPRIGHT" or "TOPLEFT", 0, 0)
    clip:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
    bar.dangerClip = clip
    local g = clip:CreateTexture(nil, "ARTWORK")
    g:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
    g:SetSize(U(w) * Frames.DANGER_SPAN, U(h))
    g:SetColorTexture(1, 1, 1, 1)
    local r, gg, b, a = Palette.Get("danger")
    if g.SetGradient and _G.CreateColor then
        g:SetGradient("HORIZONTAL", _G.CreateColor(r, gg, b, a), _G.CreateColor(r, gg, b, 0))
    end
    bar.danger = g
    return g
end

-- ---------------------------------------------------------------------------
-- SelfStack -- BOTTOM, centred, 214 up. 240 wide, resting 0.35.
-- ---------------------------------------------------------------------------
-- Height is the sum of the internals: a text row (name, percentage, level --
-- round 004) 11 tall and 2 above the bar, then 4 health + 4 gap + 2 resource
-- + 6 gap + 4 cast = 33. The bars sit where they always did: the group grew up.

local function BuildSelfStack()
    local W = Frames.SELF_W
    local group = CreateFrame("Frame", "MyUISelfStack", UIParent)
    group:SetFrameStrata(Frames.STRATA)
    group:SetSize(U(W), U(33))
    -- Where: the layout profile (Layout.lua; SPEC 2 said BOTTOM, 214 up).
    Frames.PlaceOne(group, "SelfStack")

    local health = Bar(group, W, 4)
    Frames.DangerGradient(health, W, 4)
    health:SetPoint("TOPLEFT", group, "TOPLEFT", 0, -U(13))

    -- Round 004 (Mykel): name left, level right, the percentage between them
    -- -- one row, just above the bar, the same on the target strip.
    local name, level = Frames.TextRow(group, health)

    local resource = Bar(group, W, 2)
    resource:SetPoint("TOPLEFT", health, "BOTTOMLEFT", 0, -U(4))
    resource.fill:SetColorTexture(Palette.Get("resource"))

    local cast = Bar(group, W, 4)
    cast:SetPoint("TOPLEFT", resource, "BOTTOMLEFT", 0, -U(6))

    -- 12pt, on the middle of the health bar (round 004; was 40 wide,
    -- right-aligned, 8 left of the bar group).
    local pill, number = Frames.Pill(group, health, 12)

    -- The compliance keystone. Static geometry, always present: the bar
    -- crossing them is the event and the player's eye does the comparison.
    -- Never computed from a value -- x = 48 and x = 96 on a 240-wide bar are
    -- the 20% and 40% marks by construction.
    local tick20 = Fill(health, "tickDark", "OVERLAY")
    tick20:SetSize(Scale.Hairline(), U(4))
    tick20:SetPoint("TOPLEFT", health, "TOPLEFT", U(W * 0.2), 0)

    local tick40 = Fill(health, "fillDim", "OVERLAY")
    tick40:SetSize(Scale.Hairline(), U(4))
    tick40:SetPoint("TOPLEFT", health, "TOPLEFT", U(W * 0.4), 0)

    -- Round 004 play (Mykel, levelling): experience as a thin line just
    -- under the stack, in place of Blizzard's bar along the screen's foot.
    -- Hidden at max level (Bars.UpdateXP).
    local xp = Bar(group, W, 2)
    xp:SetPoint("TOPLEFT", cast, "BOTTOMLEFT", 0, -U(4))
    xp.fill:SetColorTexture(Palette.Get("notifBlue"))
    xp:Hide()

    group.health, group.resource, group.cast, group.xp = health, resource, cast, xp
    group.name, group.level = name, level
    Frames.UnitLabel(group, health, "Player", name)
    group.number, group.pill, group.tick20, group.tick40 = number, pill, tick20, tick40
    return group
end

-- ---------------------------------------------------------------------------
-- Cooldowns -- 18 below the resource bar, centred. 240 x 4, resting 0.25.
-- ---------------------------------------------------------------------------
-- The rhythm line is v2 (PLAN.md Phase 7). Only the container is built here,
-- because SPEC.md 2's anchor table lists it and this phase is what fixes
-- anchors forever. It holds no cells and does nothing.

local function BuildCooldowns(selfStack)
    local line = CreateFrame("Frame", "MyUICooldowns", UIParent)
    line:SetFrameStrata(Frames.STRATA)
    line:SetSize(U(240), U(4))
    line:SetPoint("TOP", selfStack.resource, "BOTTOM", 0, -U(18))
    return line
end

-- ---------------------------------------------------------------------------
-- TargetStrip -- TOP, centred, 20 down. 400 wide, resting 0.
-- ---------------------------------------------------------------------------
-- Height covers the internals: an 11pt name row, then 20 to the bar, 3 of bar,
-- 9 to the cast tick, 6 of tick = 49.

local function BuildTargetStrip()
    local W = Frames.UNIT_W
    local group = CreateFrame("Frame", "MyUITargetStrip", UIParent)
    group:SetFrameStrata(Frames.STRATA)
    group:SetSize(U(W), U(49))
    Frames.PlaceOne(group, "TargetStrip")   -- SPEC 2: TOP, 20 down; now the profile

    local health = Bar(group, W, 3)
    Frames.DangerGradient(health, W, 3)
    health:SetPoint("TOPLEFT", group, "TOPLEFT", 0, -U(31))

    -- Name left, level right, on the percentage's row just above the bar
    -- (round 004, Mykel: "align the text on the bars").
    local name, level = Frames.TextRow(group, health)

    local cast = Fill(group, "fill", "OVERLAY")
    cast:SetSize(U(3), U(6))
    cast:SetPoint("TOP", health, "BOTTOM", 0, -U(9))

    -- Round 004: the target's percentage, on the middle of its bar.
    local pill, number = Frames.Pill(group, health, 12)

    group.name, group.level, group.health, group.cast = name, level, health, cast
    group.number, group.pill = number, pill
    Frames.UnitLabel(group, health, "Target", name)
    return group
end

-- ---------------------------------------------------------------------------
-- Build
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- Debug
-- ---------------------------------------------------------------------------
-- Phase 1 has no data, so every FontString is empty and every bar sits at zero.
-- That is correct, and it also means the number, the name row and the 20% tick
-- cannot be judged by looking -- the dark tick is specified to read against the
-- fill, and at value 0 there is no fill for it to read against.
--
-- So the debug toggle does more than raise alpha: it puts placeholder text in
-- the strings and a nominal value in the bars, purely so their geometry can be
-- checked. Plain constants, no unit data, cleared the moment the toggle
-- releases. Phase 4 replaces the placeholders with forwarded values.

local PLACEHOLDER = { number = "100", name = "Target Name", level = "73" }
-- Between the two ticks, and that is the whole reason for the value. SPEC 2
-- says the 20% tick "reads against the fill" and the 40% tick "reads against
-- the empty trough" -- so the only fill that makes BOTH visible at once is one
-- above 0.20 and below 0.40. The first debug fill was 0.65, which buried the
-- 40% tick under a 92%-white fill and failed its own acceptance step.
Frames.DEBUG_FILL = 0.30

function Frames.Placeholders(on)
    if not Frames.built then
        return
    end
    local stack = Registry.Get("SelfStack").frame
    local strip = Registry.Get("TargetStrip").frame

    if on then
        stack.number:SetText(PLACEHOLDER.number)
        stack.name:SetText("Player Name")
        stack.level:SetText(PLACEHOLDER.level)
        strip.number:SetText(PLACEHOLDER.number)
        strip.name:SetText(PLACEHOLDER.name)
        strip.level:SetText(PLACEHOLDER.level)
        stack.health:SetValue(Frames.DEBUG_FILL)
        stack.resource:SetValue(Frames.DEBUG_FILL)
        stack.cast:SetValue(Frames.DEBUG_FILL)
        strip.health:SetValue(Frames.DEBUG_FILL)
    else
        stack.number:SetText("")
        stack.name:SetText("")
        stack.level:SetText("")
        strip.number:SetText("")
        strip.name:SetText("")
        strip.level:SetText("")
        stack.health:SetValue(0)
        stack.resource:SetValue(0)
        stack.cast:SetValue(0)
        strip.health:SetValue(0)
    end
    Frames.placeholders = on and true or false
    -- Phase 4: live data owns the bars except while placeholders do. Turning
    -- them on neutralises the low-health layers; turning them off hands the
    -- bars back to the live forwarding.
    if ns.Bars then
        if on then ns.Bars.Neutral() else ns.Bars.Refresh() end
    end
end

function Frames.OnLogin()
    if Frames.built then
        return
    end
    -- Off means absent: with another addon's (or Blizzard's) unit frames, no
    -- strips of MyUI's are made at all.
    if ns.Switches and not ns.Switches.On("unitframes") then return end

    local selfStack = BuildSelfStack()
    Registry.Add("SelfStack", selfStack, 0.35)
    Registry.Add("Cooldowns", BuildCooldowns(selfStack), 0.25)
    -- Round 004 play: as visible as SelfStack while there is a target
    -- (resting 0.35, full in combat or on hover); with none, nothing.
    local strip = Registry.Add("TargetStrip", BuildTargetStrip(), 0)
    strip.follows = "SelfStack"
    strip.followWhen = function() return _G.UnitExists and _G.UnitExists("target") or false end

    Registry.Each(function(entry)
        entry.frame:SetAlpha(entry.resting)
    end)

    Frames.built = true
end

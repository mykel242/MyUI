-- MyUI :: Toast.lua
-- SPEC.md 6 (round 003): toasts and a history. The rail is cut; the toast it
-- carried survives here, at ToastAnchor rather than in a fixed column.
--
-- One toast per event, never a stream. Every notification is written to the
-- character log FIRST (Log.lua), so a toast is the announcement and never the
-- record: one that is dismissed, capped off or suppressed loses nothing.
--
-- Nothing in this file reads a unit, a spell or a cooldown.

local ADDON, ns = ...

local Scale = ns.Scale

local Toast = {}
ns.Toast = Toast

local U = function(v) return Scale.U(v) end

-- ---------------------------------------------------------------------------
-- Constants -- SPEC.md 6 and 8
-- ---------------------------------------------------------------------------

-- 2027-01-01 (Mykel: "I never see them, they are too subtle", and before
-- that "they are just too tiny and look like log entries"): cards, not
-- lines. A dark surface, the thing's own icon, a name to read at a glance, at
-- the top centre of the screen where you are already looking. They wait
-- their turn instead of pushing each other off.
Toast.DWELL   = 6.0
Toast.BUSY    = 2.5     -- the oldest one's dwell while others wait
Toast.IN      = 0.180   -- SPEC 8: "slide + fade, 180ms"
Toast.OUT     = 0.200
Toast.CAP     = 3       -- on screen at once
Toast.QUEUE   = 6       -- waiting; past it one card says how many more

Toast.WIDTH   = 400
Toast.HEIGHT  = 56
Toast.GAP     = 8       -- between stacked toasts
Toast.ICON    = 40
Toast.EDGE    = 4       -- the hue, down the left side
Toast.DOT     = 10
Toast.SLIDE   = 16      -- how far a toast drops on entry
local PAD = 8

-- The anchor: clear of the status bars at the top edge, and of the "spec"
-- profile's target strip and focus (Layout.lua).
Toast.DEFAULT = { point = "TOP", x = 0, y = -120 }

-- The words over the name, and the picture when the source has none.
Toast.LABELS = {
    blue = "Loot", amber = "Quest", green = "Gain", violet = "Message", orange = "Alert",
}
Toast.ICONS = {
    blue   = "Interface\\Icons\\INV_Misc_Bag_08",
    amber  = "Interface\\Icons\\INV_Misc_Note_01",
    green  = "Interface\\Icons\\INV_Misc_Coin_01",
    violet = "Interface\\Icons\\INV_Letter_15",
    orange = "Interface\\Icons\\INV_Misc_Bell_01",
}

-- SPEC 6's hues, by meaning. Five, all palette entries: four mean SOMETHING
-- HAPPENED, orange means SOMETHING WANTS YOU. The Aug 28 sixth hue (red, for
-- deaths) is dropped in round 003.
Toast.HUES = {
    blue   = "notifBlue",
    amber  = "notifAmber",
    green  = "notifGreen",
    violet = "notifViolet",
    orange = "notifOrange",
}

-- ---------------------------------------------------------------------------
-- Text
-- ---------------------------------------------------------------------------

--- Coarse on purpose: read at a glance. The history and chat use it.
function Toast.FormatAge(seconds)
    if type(seconds) ~= "number" or seconds < 0 then
        return "?"
    end
    if seconds < 60 then
        return ("%ds"):format(math.floor(seconds))
    end
    if seconds < 3600 then
        return ("%dm"):format(math.floor(seconds / 60))
    end
    if seconds < 86400 then
        return ("%dh"):format(math.floor(seconds / 3600))
    end
    return ("%dd"):format(math.floor(seconds / 86400))
end

function Toast.Label(item)
    if (item.count or 1) > 1 then
        return ("%s x%d"):format(item.name, item.count)
    end
    return item.name
end

-- ---------------------------------------------------------------------------
-- Widgets
-- ---------------------------------------------------------------------------

local anchor
local pool = {}       -- toast frames, built once; never allocated in combat
Toast.live = {}       -- items on screen, newest first
Toast.waiting = {}    -- items whose turn has not come, oldest first
Toast.missed = 0      -- how many did not fit in the queue either

local function SlotOffset(index)
    return -(index - 1) * U(Toast.HEIGHT + Toast.GAP)
end

local function Build(index)
    local f = CreateFrame("Frame", "MyUIToast" .. index, anchor)
    f:SetFrameStrata(ns.Frames.STRATA)
    f:SetSize(U(Toast.WIDTH), U(Toast.HEIGHT))

    ns.Theme.Round(f, "surface")
    f.edge = f:CreateTexture(nil, "ARTWORK")
    -- Clear of the soft corners.
    f.edge:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -U(ns.Theme.RADIUS))
    f.edge:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, U(ns.Theme.RADIUS))
    f.edge:SetWidth(U(Toast.EDGE))

    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(U(Toast.ICON), U(Toast.ICON))
    f.icon:SetPoint("LEFT", f, "LEFT", U(Toast.EDGE + PAD), 0)
    -- Past the border every icon file carries.
    if f.icon.SetTexCoord then f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end

    -- Your guild's tabard in the icon's place, for a guild mate.
    f.cloth = f:CreateTexture(nil, "ARTWORK", nil, 1)
    f.cloth:SetAllPoints(f.icon)
    f.cloth:Hide()
    f.emblem = f:CreateTexture(nil, "ARTWORK", nil, 2)
    f.emblem:SetPoint("CENTER", f.icon, "CENTER")
    f.emblem:SetSize(U(Toast.ICON - 4), U(Toast.ICON - 4))
    f.emblem:Hide()

    -- What kind of thing, small, with the hue's shape (Summon.SHAPE) as in
    -- every panel; under it the thing itself, large.
    f.dot = ns.Summon.Dot(f)
    f.dot:SetSize(U(Toast.DOT), U(Toast.DOT))
    f.dot:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", U(PAD + 2), -U(2))
    f.label = ns.Theme.Text(f, 12, "textDim", "LEFT")
    f.label:SetPoint("LEFT", f.dot, "RIGHT", U(6), 0)
    f.name = ns.Theme.Text(f, 18, "textPrimary", "LEFT")
    f.name:SetPoint("BOTTOMLEFT", f.icon, "BOTTOMRIGHT", U(PAD + 2), 0)
    f.name:SetPoint("RIGHT", f, "RIGHT", -U(PAD), 0)
    f.name:SetWordWrap(false)

    -- SPEC 8: slide + fade in. A Translation snaps back to the anchor when it
    -- ends, so the frame is anchored short of its place, slides the gap, and
    -- is re-anchored at its place when the animation finishes.
    local entrance = f:CreateAnimationGroup()
    local fadeIn = entrance:CreateAnimation("Alpha")
    fadeIn:SetDuration(Toast.IN)
    fadeIn:SetFromAlpha(0)
    fadeIn:SetToAlpha(1)
    local slide = entrance:CreateAnimation("Translation")
    slide:SetDuration(Toast.IN)
    slide:SetOffset(0, -U(Toast.SLIDE))
    entrance:SetScript("OnFinished", function() Toast.Layout() end)
    f.entrance = entrance

    local leave = f:CreateAnimationGroup()
    local fadeOut = leave:CreateAnimation("Alpha")
    fadeOut:SetDuration(Toast.OUT)
    fadeOut:SetFromAlpha(1)
    fadeOut:SetToAlpha(0)
    leave:SetScript("OnFinished", function() Toast.Gone(f) end)
    f.leave = leave

    -- SPEC 6: "A toast can be interacted with." Left click acts on it (a
    -- whisper opens chat at that conversation; anything else opens the
    -- history at its hue); right click dismisses. A hidden toast takes no
    -- mouse, so the screen edge only eats clicks while something is speaking.
    f:EnableMouse(true)
    f:SetScript("OnMouseUp", function(self, button)
        local item = self.item
        if not item then return end
        if button == "RightButton" then
            Toast.Dismiss(item)
        else
            Toast.Activate(item)
        end
    end)

    f:Hide()
    return f
end

local function FrameFor(item)
    for _, f in ipairs(pool) do
        if f.item == item then return f end
    end
    return nil
end

Toast.FrameFor = FrameFor

local function FreeFrame()
    for _, f in ipairs(pool) do
        if not f.item then return f end
    end
    return nil
end

--- An item's name in its quality's colour, Blizzard's own, the player's
-- choice of them included (Mykel, 2027-01-01: "so i can pick out those sweet
-- purples quicker"). From uncommon up: the rest is plain text. nil for none.
function Toast.QualityColor(quality)
    if type(quality) ~= "number" or quality < 2 then return nil end
    local c = ns.Sources.API("ColorManager.GetColorDataForItemQuality", quality)
    if type(c) ~= "table" then c = type(_G.ITEM_QUALITY_COLORS) == "table" and _G.ITEM_QUALITY_COLORS[quality] end
    if type(c) ~= "table" or type(c.r) ~= "number" then return nil end
    return c.r, c.g, c.b
end

-- The guild's emblem in its colours on the tabard's. Blizzard's own function
-- draws it (GuildChallengeAlertFrame uses it so). False when it cannot be had.
local function PaintGuild(f)
    local info = ns.Sources.API("C_GuildInfo.GetGuildTabardInfo", "player")
    local draw, cloth = _G.SetLargeGuildTabardTextures, type(info) == "table" and info.backgroundColor
    if not (type(draw) == "function" and type(cloth) == "table" and type(cloth.r) == "number") then return false end
    f.cloth:SetColorTexture(1, 1, 1, 1)
    if not pcall(draw, "player", f.emblem, f.cloth) then return false end
    f.cloth:SetVertexColor(cloth.r, cloth.g, cloth.b, 1)
    return true
end

local function Paint(f)
    local item = f.item
    local hue = Toast.HUES[item.kind]
    f.dot:SetHue(hue)
    ns.Theme.Fill(f.edge, hue)
    f.icon:SetTexture(item.icon or Toast.ICONS[item.kind])
    -- A game's icon has no border to cut off.
    local cut = item.whole and 0 or 0.08
    if f.icon.SetTexCoord then f.icon:SetTexCoord(cut, 1 - cut, cut, 1 - cut) end
    local guild = item.guild and PaintGuild(f) or false
    for _, t in ipairs({ f.cloth, f.emblem }) do if guild then t:Show() else t:Hide() end end
    if guild then f.icon:Hide() else f.icon:Show() end
    f.label:SetText(item.label or Toast.LABELS[item.kind])
    f.name:SetText(Toast.Label(item))
    ns.Theme.Tint(f.name, item.quality)
end

--- Repaint every live toast now.
function Toast.Repaint()
    for _, f in ipairs(pool) do
        if f.item then Paint(f) end
    end
end

--- Re-anchor every live toast: newest at the anchor, older ones stacked away
-- from it.
function Toast.Layout()
    for i, item in ipairs(Toast.live) do
        local f = FrameFor(item)
        if f and not f.entrance:IsPlaying() then
            f:ClearAllPoints()
            f:SetPoint("TOP", anchor, "TOP", 0, SlotOffset(i))
        end
    end
end

-- ---------------------------------------------------------------------------
-- Items
-- ---------------------------------------------------------------------------

local function Remove(item)
    for i, other in ipairs(Toast.live) do
        if other == item then
            table.remove(Toast.live, i)
            return true
        end
    end
    return false
end

--- Into the history without a card: worth finding later, not worth a look now.
function Toast.Note(kind, name, count, sub, look)
    if ns.Log and ns.Log.Add then ns.Log.Add(kind, name, count, sub, look and look.quality) end
    if ns.Center and ns.Center.Changed then ns.Center.Changed() end
end

--- Notify: log it, then speak it. look: { icon, label }, either absent.
-- Returns the item, or nil plus a reason.
function Toast.Add(kind, name, count, sub, look)
    if not Toast.HUES[kind] then
        return nil, ("unknown type %q -- one of blue, amber, green, violet, orange")
                    :format(tostring(kind))
    end
    local item = {
        kind = kind, name = name or kind, count = tonumber(count) or 1,
        sub = sub, at = ns.Reveal.Now(),
        icon = look and look.icon, label = look and look.label,
        guild = look and look.guild,
        sound = look and look.sound, quality = look and look.quality,
    }
    -- The record first, unconditionally.
    if ns.Log and ns.Log.Add then
        ns.Log.Add(kind, item.name, item.count, sub, item.quality)
    end
    Toast.Speak(item)
    return item
end

--- A burst that is already speaking rolls into the toast it already owns
-- instead of adding another. Logged either way.
function Toast.Bump(item, count)
    if not item then return nil end
    count = tonumber(count) or 1
    item.count = (item.count or 1) + count
    if ns.Log and ns.Log.Add then
        ns.Log.Add(item.kind, item.name, count, item.sub, item.quality)
    end
    local f = FrameFor(item)
    if f then
        Paint(f)
        item.shown = ns.Reveal.Now()   -- it has just changed: time to read it
    end
    return item
end

--- A card's sound, as it appears (a SOUNDKIT name; most cards are silent).
local function Play(item)
    local id = item.sound and type(_G.SOUNDKIT) == "table" and _G.SOUNDKIT[item.sound]
    if id and type(_G.PlaySound) == "function" then pcall(_G.PlaySound, id) end
end

local function Show(f, item)
    Play(item)
    table.insert(Toast.live, 1, item)
    f.item = item
    item.shown = ns.Reveal.Now()
    f.leave:Stop()
    f.entrance:Stop()
    Paint(f)
    -- In a fight a card is for reading: it must not eat a click or a camera
    -- turn at the top of the screen.
    f:EnableMouse(not InCombatLockdown())
    f:SetAlpha(1)
    f:Show()
    Toast.Layout()
    -- Start short of the place so the slide has somewhere to come from.
    f:ClearAllPoints()
    f:SetPoint("TOP", anchor, "TOP", 0, SlotOffset(1) + U(Toast.SLIDE))
    f.entrance:Play()
    Toast.Watch(item)
end

--- Put an item on screen, or in line for it. The log already has it.
function Toast.Speak(item)
    if not anchor then return end
    if ns.Switches and not ns.Switches.On("toasts") then return end
    if ns.Center and ns.Center.Changed then ns.Center.Changed() end
    if #Toast.waiting >= Toast.QUEUE then
        Toast.missed = Toast.missed + 1
        return
    end
    table.insert(Toast.waiting, item)
    Toast.Next()
end

--- Bring on whoever is waiting, while there is room.
function Toast.Next()
    while #Toast.live < Toast.CAP do
        local f = FreeFrame()
        if not f then return end       -- one is still fading; Gone asks again
        local item = table.remove(Toast.waiting, 1)
        if not item then
            if Toast.missed == 0 then return end
            item = { kind = "orange", name = ("%d more"):format(Toast.missed), count = 1,
                     label = "Notifications", at = ns.Reveal.Now(), summary = true }
            Toast.missed = 0
        end
        Show(f, item)
    end
end

--- Take a toast away when its time is up: DWELL, or BUSY for the oldest
-- while others wait. Never while the pointer is on it.
function Toast.Watch(item)
    local f = FrameFor(item)
    if not f or Toast.live[1] == nil then return end
    local live = false
    for _, other in ipairs(Toast.live) do if other == item then live = true end end
    if not live then return end
    local age = ns.Reveal.Now() - item.shown + 0.01
    local oldest = Toast.live[#Toast.live] == item
    local queued = #Toast.waiting > 0 or Toast.missed > 0
    local over = f:IsMouseEnabled() and f:IsMouseOver()
    if not over and (age >= Toast.DWELL or (oldest and queued and age >= Toast.BUSY)) then
        Toast.Dismiss(item)
        return
    end
    C_Timer.After(0.25, function() Toast.Watch(item) end)
end

--- A card has left: its frame is free and the next may come.
function Toast.Gone(f)
    if not f.leaving then return end
    f.leaving = nil
    f:Hide()
    f:SetAlpha(1)
    f.item = nil
    Toast.Layout()
    Toast.Next()
end

--- Leave now: the dwell ran out, or it was dismissed.
function Toast.Dismiss(item, instant)
    item = item or Toast.live[1]
    if not item or not Remove(item) then return false end
    local f = FrameFor(item)
    if f then
        f.entrance:Stop()
        f.leaving = item
        if instant then
            Toast.Gone(f)
        else
            f.leave:Play()
            -- An animation does not finish while the UI is hidden (Alt-Z),
            -- and its frame would never come free.
            C_Timer.After(Toast.OUT + 0.1, function()
                if f.leaving == item then
                    f.leave:Stop()
                    Toast.Gone(f)
                end
            end)
        end
    end
    Toast.Layout()
    return true
end

function Toast.Clear()
    Toast.waiting, Toast.missed = {}, 0
    while Toast.live[1] do Toast.Dismiss(Toast.live[1], true) end
end

function Toast.IsSpeaking()
    return Toast.live[1] ~= nil
end

--- What a click on a toast does. A whisper opens chat at that conversation,
-- the main way into chat (SPEC 14); anything else opens the history at its
-- hue.
function Toast.Activate(item)
    Toast.Dismiss(item, true)
    if item.summary then
        if ns.Extras() and ns.Center and ns.Center.Open then
            ns.Center.Open()
            return "history"
        end
        return nil
    end
    -- Someone came on: who's online, with MyUI's chat or without. It opens
    -- the panel and never closes it (Mykel, 2027-01-01).
    if item.kind == "violet" and not item.sub and not ns.Compat.IsSecret(item.name) and type(item.name) == "string"
       and item.name:find("^Online:") and ns.Social and ns.Social.Open() then
        return "online"
    end
    -- Round 005: with MyUI's chat panel, a people toast opens it -- at the
    -- whispers for a whisper -- and a whisper's box is already addressed.
    if item.kind == "violet" and ns.Talk and ns.Talk.Active() then
        if item.sub then
            ns.Talk.Open("whisper")
            ns.Chat.Open(("/w %s "):format(item.sub))
        else
            ns.Talk.Open()
        end
        return "chat"
    end
    if item.kind == "violet" and ns.Chat and ns.Chat.Open then
        -- A character name answers with /w; a Battle.net or secret sender
        -- carries none, and /r answers whoever spoke last.
        ns.Chat.Open(item.sub and ("/w %s "):format(item.sub) or "/r ")
        return "chat"
    end
    -- Round 005: a quest toast opens the quest list.
    if item.kind == "amber" and ns.Quests and ns.Quests.Active() then
        ns.Quests.Open()
        return "quests"
    end
    if ns.Extras() and ns.Center and ns.Center.Open then
        ns.Center.Open(item.kind)
        return "history"
    end
    return nil   -- MVP: the history window is an extra; the click just dismisses
end

-- ---------------------------------------------------------------------------
-- Build
-- ---------------------------------------------------------------------------

--- The anchor. Not in the reveal registry: SPEC 2 gives it resting alpha 0
-- with toasts shown only while speaking, which is what a plain frame holding
-- hidden-until-speaking toasts already is -- and registering it would let peek
-- and proximity "reveal" an empty rectangle. The layout layer (R4) moves it.
function Toast.Anchor()
    return anchor
end

function Toast.OnLogin()
    if anchor then return end
    anchor = CreateFrame("Frame", "MyUIToastAnchor", UIParent)
    anchor:SetSize(U(Toast.WIDTH), U(Toast.HEIGHT))
    local d = Toast.DEFAULT
    anchor:SetPoint(d.point, UIParent, d.point, U(d.x), U(d.y))
    -- As many again: a toast that is fading out still holds its frame.
    for i = 1, Toast.CAP * 2 do
        pool[i] = Build(i)
    end
    Toast.pool = pool
end

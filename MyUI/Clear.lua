-- MyUI :: Clear.lua
-- SPEC.md 11: clearing the screen is MyUI's job. R3b brings it forward from
-- Phase 6b, minus the replacements (PLAN R3b).
--
-- This file does the part that is certain: ADOPTION. Chat, minimap and bags
-- are registered at resting alpha 0 and revealed by the ordinary engine --
-- hidden never means lost, because proximity and peek summon them. Alpha only,
-- so nothing here is protected and nothing here waits for combat to end.
--
-- Then the parts that touch protected frames, all out of combat only:
--   * player, target and focus frames: UnregisterAllEvents + Hide (Mykel's R3b
--     ruling, after the in-game probe showed the roleset filter does not hide
--     anything -- API-NOTES 13). Undone by /myui restore plus a /reload, since
--     Blizzard's event registrations cannot be put back from outside.
--   * a "MyUI" Edit Mode layout with the action bars visible only in combat.
--
-- It also carries the PROBE for the player frame. SPEC 11 filters it by
-- roleset; whether an undefined roleset actually filters with no UI mode
-- active has never been seen in game (API-NOTES 7), and Rebar measured the
-- roleset system inert. So the probe tries it, reads IsRolesetFiltered(),
-- puts the frame back, and records what happened. Building on it waits for
-- that answer.

local ADDON, ns = ...

local Clear = {}
ns.Clear = Clear

-- What is adopted, by registry name. Each resolves at apply time: a frame
-- that does not exist on this client is skipped, not an error.
--
-- Chat is three frames because Blizzard's chat is: the log, the dock that
-- carries the tabs (and fades them itself -- its alpha multiplies under ours),
-- and the button column. All three answer the whisper channel.
Clear.ADOPT = {
    { "Chat",     "ChatFrame1" },
    { "ChatDock", "GeneralDockManager" },
    { "ChatButtons", "ChatFrame1ButtonFrame" },
    { "Minimap",  "MinimapCluster" },
    { "Bags",     "BagsBar" },
    -- R3b ruling: buffs and the cast bar are adopted too -- nothing MyUI draws
    -- replaces them. The cast bar sets its own alpha when a cast starts
    -- (CastingBarMixin:ApplyAlpha), so it shows while casting and rests at 0:
    -- summoned by the cast itself.
    { "Buffs",    "BuffFrame" },
    { "Debuffs",  "DebuffFrame" },
    { "CastBar",  "PlayerCastingBarFrame" },
    -- R3b, second ruling: what the layout could not clear. Bar 1 and the
    -- stance and pet bars have no Edit Mode visibility setting; they are
    -- adopted and, like the other bars, revealed in combat (Reveal's combat
    -- scope). The minimap draws its arrow and blips through its cluster's
    -- alpha, so the map itself is adopted too.
    -- Round 004: MyUI's action bar (Actions.lua) draws bar 1's slots, so
    -- Blizzard's stays adopted at 0 -- shown, keybinds live -- but out of the
    -- registry, where peek or hover would bring it back over MyUI's.
    { "MainBar",    "MainActionBar", yieldsTo = "ActionBar" },
    { "StanceBar",  "StanceBar" },
    { "MicroMenu",  "MicroMenuContainer" },
    -- The experience / reputation bars: no longer adopted. Round 004 play
    -- (Mykel): hide them "or put them somewhere like the very top of the
    -- screen where they won't interfere" -- the MyUI layout puts both at
    -- the top edge (Layout "StatusBars"), shown as Blizzard shows them.
    -- Phase 4 play (Mykel): the objective tracker and the damage meter.
    -- Alpha on the tracker frame only -- never ObjectiveTrackerManager or
    -- Blizzard's alpha globals, which taint (SPEC 13, ChatQuiet's lesson).
    { "Tracker",    "ObjectiveTrackerFrame" },
    { "DamageMeter", "DamageMeter" },
    { "MinimapMap", "Minimap", hideAtZero = true },
    -- The social button on the chat panel: friends and guild online.
    { "ChatSocial", "QuickJoinToastButton" },
    -- Round 004, SPEC 18: the wings are the Cooldown Manager's own viewers,
    -- placed beside MyUI's bar by the MyUI layout (Clear.PlaceWings) and
    -- revealed with it. Mirroring them is not possible: Cooldown:SetCooldown
    -- is protected on 12.1 (API-NOTES), so MyUI cannot draw a sweep itself.
    { "WingCooldowns", "EssentialCooldownViewer" },
    { "WingUtility",   "UtilityCooldownViewer" },
    { "WingBuffs",     "BuffIconCooldownViewer" },
    -- Party and raid frames: no longer adopted. Round 004 (SPEC 19): MyUI's
    -- own group frames replace them, and Blizzard's are hidden outright
    -- (Clear.HideGroupFrames) -- at alpha 0 they would still catch clicks.
}

Clear.WHISPER_HOLD = 8.0   -- SPEC 11: "holds for 8s"

Clear.adopted = {}          -- name -> { frame, alpha }

local function DB()
    if not ns.db then return {} end
    ns.db.clear = ns.db.clear or {}
    return ns.db.clear
end

--- Is clearing on? On by default: SPEC 11, "MyUI ships a clean screen".
function Clear.Enabled()
    return DB().off ~= true
end

-- ---------------------------------------------------------------------------
-- Adoption
-- ---------------------------------------------------------------------------

local function AdoptSpec(spec)
    local name, global = spec[1], spec[2]
    local frame = _G[global]
    -- Round 005: a switch turned off leaves its frames to Blizzard.
    if ns.Switches and not ns.Switches.Adopts(name) then return false end
    if frame and not Clear.adopted[name] and not ns.Registry.Get(name)
       and type(frame.SetAlpha) == "function" then
        local alpha = ns.Compat.Get(frame, "GetAlpha")
        Clear.adopted[name] = { frame = frame, alpha = type(alpha) == "number" and alpha or 1,
                                shown = frame:IsShown() }
        local entry = ns.Registry.Add(name, frame, 0)
        entry.hideAtZero = spec.hideAtZero
        if spec.yieldsTo and ns.Registry.Get(spec.yieldsTo) then
            ns.Registry.Remove(name)
            Clear.Pin(frame)
        end
        return true
    end
    return false
end

local function Settle()
    -- Typing must never happen inside an invisible frame: the edit box leaves
    -- the chat log before the log goes to alpha 0.
    if Clear.adopted.Chat and ns.Chat and ns.Chat.FreeEditBox then
        ns.Chat.FreeEditBox()
    end
    if ns.Reveal.Calm then ns.Reveal.Calm() end
    ns.Reveal.Resolve()
    ns.Reveal.Snap()
end

function Clear.Adopt()
    local n = 0
    for _, spec in ipairs(Clear.ADOPT) do
        if AdoptSpec(spec) then n = n + 1 end
    end
    Settle()
    return n
end

--- Adopt one frame by its Clear.ADOPT name (a switch turned back on).
function Clear.AdoptOne(name)
    for _, spec in ipairs(Clear.ADOPT) do
        if spec[1] == name then
            local ok = AdoptSpec(spec)
            Settle()
            return ok
        end
    end
    return false
end

--- Give one adopted frame back to Blizzard (a switch turned off).
function Clear.ReleaseOne(name)
    local a = Clear.adopted[name]
    if not a then return false end
    if Clear.pinned[a.frame] then Clear.pinned[a.frame] = false end
    ns.Reveal.Release("whisper", name)
    ns.Registry.Remove(name)
    a.frame:SetAlpha(a.alpha or 1)
    if a.shown and not a.frame:IsShown() then a.frame:Show() end
    Clear.adopted[name] = nil
    ns.Reveal.Resolve()
    return true
end

--- Hold a frame at alpha 0 against Blizzard's own code setting it back
-- (round 004 play: bar 1 showed through under MyUI's). Alpha is never
-- protected, so this is legal in combat too.
Clear.pinned = {}
local pinning = false
function Clear.Pin(frame)
    if Clear.pinned[frame] == nil then
        hooksecurefunc(frame, "SetAlpha", function(f, a)
            if Clear.pinned[f] and not pinning and a ~= 0 then
                pinning = true
                f:SetAlpha(0)
                pinning = false
            end
        end)
    end
    Clear.pinned[frame] = true
    frame:SetAlpha(0)
end

-- Round 004 play: picking up a spell shows EVERY Blizzard action bar --
-- Edit Mode's Hidden included -- raised to TOOLTIP strata
-- (ActionBarMixin:SetShowGrid), over MyUI's bar, catching the drop at its
-- own misaligned positions. With MyUI's bar built, all of them are held at
-- alpha 0 and their buttons stop taking the mouse. Keybinds still fire them:
-- a binding clicks a button, it does not need the pointer.
Clear.BLIZZARD_BARS = {
    { "MainActionBar",       "ActionButton" },
    { "MultiBarBottomLeft",  "MultiBarBottomLeftButton" },
    { "MultiBarBottomRight", "MultiBarBottomRightButton" },
    { "MultiBarRight",       "MultiBarRightButton" },
    { "MultiBarLeft",        "MultiBarLeftButton" },
    { "MultiBar5",           "MultiBar5Button" },
    { "MultiBar6",           "MultiBar6Button" },
    { "MultiBar7",           "MultiBar7Button" },
    -- Round 004 play: MyUI's own pet bar replaces it (Group.lua).
    { "PetActionBar",        "PetActionButton" },
}

--- Pin every Blizzard action bar and button at 0, mouse off. Mouse is
-- protected in combat; then only the alpha is pinned and the mouse waits.
function Clear.PinBars()
    local mouse = not InCombatLockdown()
    Clear.barsPinned = true
    -- Round 004 play: "there is no vehicle exit button... I am stuck".
    -- Blizzard's leave-vehicle / leave-taxi button is a child of bar 1
    -- (VehicleLeaveButton.xml, parent="MainActionBar"), so bar 1's alpha
    -- of 0 hid it. It draws at its own alpha, whatever its parent's.
    local leave = _G.MainMenuBarVehicleLeaveButton
    if leave and leave.SetIgnoreParentAlpha then leave:SetIgnoreParentAlpha(true) end
    for _, spec in ipairs(Clear.BLIZZARD_BARS) do
        local bar = _G[spec[1]]
        if bar then
            Clear.Pin(bar)
            -- Round 004 play: bar 1's own frame (561 x 45, bottom centre)
            -- took the mouse, invisibly, over MyUI's clickable SelfStack.
            if mouse and bar.EnableMouse then bar:EnableMouse(false) end
        end
        for i = 1, 12 do
            local b = _G[spec[2] .. i]
            if b then
                Clear.Pin(b)
                if mouse and b.EnableMouse then b:EnableMouse(false) end
            end
        end
    end
    return mouse
end

function Clear.UnpinBars()
    if not Clear.barsPinned or InCombatLockdown() then return false end
    Clear.barsPinned = false
    for _, spec in ipairs(Clear.BLIZZARD_BARS) do
        local bar = _G[spec[1]]
        if bar and Clear.pinned[bar] then
            Clear.pinned[bar] = false
            bar:SetAlpha(Clear.IsAdopted("MainBar") and 0 or 1)
            if bar.EnableMouse then bar:EnableMouse(true) end
        end
        for i = 1, 12 do
            local b = _G[spec[2] .. i]
            if b and Clear.pinned[b] then
                Clear.pinned[b] = false
                b:SetAlpha(1)
                if b.EnableMouse then b:EnableMouse(true) end
            end
        end
    end
    return true
end

function Clear.Release()
    local n = 0
    for _, a in pairs(Clear.adopted) do Clear.pinned[a.frame] = Clear.pinned[a.frame] and false end
    for name, a in pairs(Clear.adopted) do
        ns.Reveal.Release("whisper", name)
        ns.Registry.Remove(name)
        a.frame:SetAlpha(a.alpha or 1)
        if a.shown and not a.frame:IsShown() then a.frame:Show() end
        n = n + 1
    end
    Clear.adopted = {}
    return n
end

function Clear.IsAdopted(name)
    return Clear.adopted[name] ~= nil
end

-- ---------------------------------------------------------------------------
-- Whispers reveal chat, held 8s
-- ---------------------------------------------------------------------------

local whisperToken = 0

function Clear.OnWhisper()
    if not Clear.adopted.Chat then return end
    -- Round 005: with MyUI's chat panel, a whisper is a toast that opens it;
    -- Blizzard's log stays hidden.
    if ns.Talk and ns.Talk.Active() then return end
    ns.Reveal.Claim("whisper")
    whisperToken = whisperToken + 1
    local mine = whisperToken
    C_Timer.After(Clear.WHISPER_HOLD, function()
        if whisperToken == mine then ns.Reveal.Release("whisper") end
    end)
end

-- ---------------------------------------------------------------------------
-- The player-frame probe
-- ---------------------------------------------------------------------------
-- Tries SPEC 11's filter on PlayerFrame, reads the result, and puts the frame
-- back exactly (its XML roleset is "unitFrames"). Out of combat only:
-- SetRolesets is a protected function and PlayerFrame a protected frame.

Clear.PROBE_ROLESET = "myuiCleared"
Clear.PLAYER_ROLESET = "unitFrames"   -- PlayerFrame.xml

function Clear.ProbePlayer()
    local frame = _G.PlayerFrame
    local result = { at = date and date("%Y-%m-%d %H:%M:%S") or "?" }
    if not frame or type(frame.SetRolesets) ~= "function" then
        result.error = "no PlayerFrame or no SetRolesets"
    elseif InCombatLockdown() then
        result.error = "in combat -- try again out of combat"
    else
        local active = _G.C_Roleset and _G.C_Roleset.GetActiveBlockedRolesets
        result.blockedBefore = active and table.concat(active() or {}, ",") or "?"
        result.visibleBefore = frame:IsVisible() and true or false
        local ok, err = pcall(frame.SetRolesets, frame, Clear.PROBE_ROLESET)
        result.setOk = ok
        result.setError = (not ok) and tostring(err) or nil
        if ok then
            result.filtered = frame:IsRolesetFiltered() and true or false
            result.visibleDuring = frame:IsVisible() and true or false
        end
        local back = pcall(frame.SetRolesets, frame, Clear.PLAYER_ROLESET)
        result.restored = back
        result.filteredAfter = frame:IsRolesetFiltered() and true or false
        result.visibleAfter = frame:IsVisible() and true or false
    end
    DB().probe = result
    return result
end

-- ---------------------------------------------------------------------------
-- Combat: queue, flush on PLAYER_REGEN_ENABLED (RULES)
-- ---------------------------------------------------------------------------

Clear.queue = {}

function Clear.Defer(key, fn)
    if not InCombatLockdown() then
        fn()
        return true
    end
    Clear.queue[key] = fn
    if Clear.driver then Clear.driver:RegisterEvent("PLAYER_REGEN_ENABLED") end
    return false
end

function Clear.Flush()
    local todo = Clear.queue
    Clear.queue = {}
    for _, fn in pairs(todo) do fn() end
end

-- ---------------------------------------------------------------------------
-- Unit frames: unregister and hide
-- ---------------------------------------------------------------------------

Clear.UNITS = { "PlayerFrame", "TargetFrame", "FocusFrame" }
Clear.hiddenUnits = {}

-- Blizzard's party and raid frames, once MyUI's group frames exist (Group.lua).
Clear.GROUP_FRAMES = { "PartyFrame", "CompactPartyFrame", "CompactRaidFrameContainer",
                       -- Round 004 play: MyUI's pet strip replaces the pet frame.
                       "PetFrame" }

function Clear.HideGroupFrames()
    for _, name in ipairs(Clear.GROUP_FRAMES) do
        local present = false
        for _, u in ipairs(Clear.UNITS) do if u == name then present = true end end
        if not present then Clear.UNITS[#Clear.UNITS + 1] = name end
    end
    if Clear.Enabled and not Clear.Enabled() then return end
    Clear.Defer("units", Clear.HideUnits)
end

function Clear.HideUnits()
    local n = 0
    for _, name in ipairs(Clear.UNITS) do
        local frame = _G[name]
        if frame and not Clear.hiddenUnits[name]
           and not (ns.Switches and not ns.Switches.Hides(name)) then
            frame:UnregisterAllEvents()
            frame:Hide()
            -- Belt and braces: anything that still calls Show() is answered
            -- with a Hide, out of combat now or as soon as combat ends. A
            -- post-hook, so Blizzard's own call runs untouched.
            if not frame.__myuiHooked then
                hooksecurefunc(frame, "Show", function(self)
                    if Clear.hiddenUnits[name] then
                        Clear.Defer("hide:" .. name, function() self:Hide() end)
                    end
                end)
                frame.__myuiHooked = true
            end
            Clear.hiddenUnits[name] = true
            n = n + 1
        end
    end
    return n
end

-- ---------------------------------------------------------------------------
-- The MyUI Edit Mode layout: action bars in combat only
-- ---------------------------------------------------------------------------
-- Through C_EditMode only, never EditModeManagerFrame's methods (that is how
-- Edit Mode gets tainted, and action bars with it). SaveLayouts then
-- SetActiveLayout; the client answers with EDIT_MODE_LAYOUTS_UPDATED, which
-- Blizzard's own handler applies in its own context.

Clear.LAYOUT = "MyUI"

-- Mykel (2026-11-22): adjust for screen sizes, and say "with words which
-- layout is used". Three sizes, by the room WoW's UI has across (its width
-- in UI units: the screen's shape and the UI scale together). Every screen of
-- one size gets the same layout, sized for the narrowest of them, so moving
-- between two of them rewrites nothing. Everything from 1340 up already has
-- room for full-size icons, ultrawides included.
Clear.SIZES = {
    { name = "Wide",     from = 1340, what = "16:9 and wider" },
    { name = "Standard", from = 1180, what = "16:10, or a larger UI scale" },
    { name = "Compact",  from = 0, fit = 1000, what = "narrower still" },
}

-- The screen's width as room for the HUD (Scale.Room): a 4K screen at UI
-- scale 0.64 is 2133 units across, but the HUD is drawn larger on it too.
local function ScreenWidth()
    local w = _G.UIParent and _G.UIParent.GetWidth and _G.UIParent:GetWidth() or 0
    return type(w) == "number" and w > 0 and ns.Scale.Room(w) or nil
end

--- The size a width falls in; this screen's when none is given.
function Clear.ScreenSize(width)
    width = width or ScreenWidth()
    if not width then return nil end
    for _, size in ipairs(Clear.SIZES) do
        if width >= size.from then return size end
    end
end

--- The width the wings are fitted to, in UI units: the narrowest screen of
-- this size.
function Clear.FitWidth()
    local width, size = ScreenWidth(), Clear.ScreenSize()
    if not size then return nil end
    return ns.Scale.FromRoom(size.fit and math.min(size.fit, width) or size.from)
end

--- This screen's layout: "MyUI Wide"; "MyUI" while the width is unknown.
function Clear.LayoutName(width)
    local size = Clear.ScreenSize(width)
    return size and ("%s %s"):format(Clear.LAYOUT, size.name) or Clear.LAYOUT
end

--- Is this one of MyUI's layouts (any screen)? The numbered ones ("MyUI
-- 1365", the width) are from before the sizes had names.
function Clear.IsMyLayout(name)
    if name == Clear.LAYOUT then return true end
    if type(name) ~= "string" then return false end
    for _, size in ipairs(Clear.SIZES) do
        if name == Clear.LAYOUT .. " " .. size.name then return true end
    end
    return name:match("^MyUI %d+$") ~= nil
end

local function DeepCopy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = DeepCopy(v) end
    return out
end

local function DeepEqual(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then
        if type(a) == "number" then return math.abs(a - b) < 0.01 end
        return a == b
    end
    for k, v in pairs(a) do if not DeepEqual(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
Clear.DeepEqual = DeepEqual

local function Presets()
    local meta = _G.Enum and _G.Enum.EditModePresetLayoutsMeta
    return meta and meta.NumValues or 2
end

--- The active layout's name (presets by their Blizzard name).
function Clear.ActiveLayoutName()
    local info = C_EditMode.GetLayouts()
    local idx, presets = info.activeLayout, Presets()
    if idx <= presets then
        return "preset:" .. idx, idx
    end
    local l = info.layouts[idx - presets]
    return l and l.layoutName, idx
end

-- ---------------------------------------------------------------------------
-- Group frames: when they come back, and how they look -- per role
-- ---------------------------------------------------------------------------
-- 2026-11-23 (Mykel): one setting per machine did not fit -- a healer and a
-- tank want different things. Each role keeps its own:
--   mode   "combat" (default): back in every fight, and on hover or peek.
--          "hover": never by combat, only on hover or peek.
--          "always": up all the time.
--   look   "list": a column of rows (the healer's default, SPEC 19).
--          "icons": five tiny squares in a row, no names: health fills the
--          square in the class colour, the role in its corner (tank and
--          DPS default; Mykel: "5 tiny icons that act").
--          "boxes": five small boxes with names -- a choice.
-- The old single setting migrates: "auto" meant combat for healers only.

Clear.GROUP_MODES = { combat = true, hover = true, always = true }
Clear.GROUP_LOOKS = { list = true, boxes = true, icons = true }
Clear.GROUP_ROLES = { "TANK", "HEALER", "DAMAGER" }
Clear.GROUP_ROLE_WORDS = { tank = "TANK", healer = "HEALER", heal = "HEALER",
                           dps = "DAMAGER", damage = "DAMAGER", damager = "DAMAGER" }
Clear.GROUP_DEFAULT_LOOK = { TANK = "icons", HEALER = "list", DAMAGER = "icons" }

function Clear.IsHunter()
    if not _G.UnitClass then return false end
    local _, class = _G.UnitClass("player")   -- not "a and f()": that keeps one value
    return class == "HUNTER"
end

function Clear.Role()
    local role = _G.UnitGroupRolesAssigned and _G.UnitGroupRolesAssigned("player")
    if (role == nil or role == "NONE") and _G.GetSpecialization and _G.GetSpecializationRole then
        local spec = _G.GetSpecialization()
        role = spec and _G.GetSpecializationRole(spec) or role
    end
    return role or "NONE"
end

--- The role whose settings apply: no role reads as DPS.
local function SettingRole(role)
    role = role or Clear.Role()
    if role ~= "TANK" and role ~= "HEALER" then role = "DAMAGER" end
    return role
end
Clear.SettingRole = SettingRole

--- The per-role table, migrated from the old single setting on first use.
local function GroupDB()
    local db = DB()
    if type(db.groupBy) ~= "table" then
        local old = db.group
        local by = {}
        if old == "auto" then
            by = { TANK = "hover", HEALER = "combat", DAMAGER = "hover" }
        elseif Clear.GROUP_MODES[old] then
            by = { TANK = old, HEALER = old, DAMAGER = old }
        end
        db.groupBy = by
        db.group = nil
    end
    if type(db.groupLook) ~= "table" then db.groupLook = {} end
    return db
end

function Clear.GroupMode(role)
    local m = GroupDB().groupBy[SettingRole(role)]
    return Clear.GROUP_MODES[m] and m or "combat"
end

function Clear.GroupLook(role)
    role = SettingRole(role)
    local l = GroupDB().groupLook[role]
    return Clear.GROUP_LOOKS[l] and l or Clear.GROUP_DEFAULT_LOOK[role]
end

function Clear.GroupInCombat()
    local m = Clear.GroupMode()
    return m == "combat" or m == "always"
end

function Clear.GroupAlways()
    return Clear.GroupMode() == "always"
end

--- Set one role's mode, or (no role) the current role's. "auto" is the old
-- shorthand: combat for healers, hover for the rest. Returns the mode set.
function Clear.SetGroupMode(m, role)
    local db = GroupDB()
    if m == "auto" and not role then
        db.groupBy.TANK, db.groupBy.HEALER, db.groupBy.DAMAGER = "hover", "combat", "hover"
        return m
    end
    if not Clear.GROUP_MODES[m] then return nil end
    db.groupBy[SettingRole(role)] = m
    return m
end

function Clear.SetGroupLook(l, role)
    if not Clear.GROUP_LOOKS[l] then return nil end
    GroupDB().groupLook[SettingRole(role)] = l
    return l
end

--- Hide every action bar that has a visibility setting, and
-- stop bars drawing their empty slots (Phase 4 play: a grid of empty boxes
-- came up with the bars in combat). The Cooldown Manager's viewers go
-- in-combat only too: cooldown information belongs to the fight, and the
-- rhythm line that replaces them is v2. Returns how many settings changed.
function Clear.BarsInCombat(layout)
    local E = _G.Enum
    local bar, cdm = E.EditModeActionBarSetting, E.EditModeCooldownViewerSetting
    local n = 0
    for _, sys in ipairs(layout.systems or {}) do
        if sys.system == E.EditModeSystem.ActionBar then
            for _, st in ipairs(sys.settings or {}) do
                if st.setting == bar.VisibleSetting then
                    -- Phase 4 play (Mykel): hidden always. The Cooldown
                    -- Manager carries cooldowns in combat; keybinds work.
                    -- Only while MyUI draws a bar: with that switch off and
                    -- the cooldowns on, this hid the player's only bars.
                    st.value = (not ns.Switches or ns.Switches.On("bars")) and E.ActionBarVisibleSetting.Hidden
                               or E.ActionBarVisibleSetting.Always
                    n = n + 1
                elseif bar.AlwaysShowButtons and st.setting == bar.AlwaysShowButtons then
                    st.value = 0
                    n = n + 1
                end
            end
        elseif cdm and E.EditModeSystem.CooldownViewer and sys.system == E.EditModeSystem.CooldownViewer then
            for _, st in ipairs(sys.settings or {}) do
                if st.setting == cdm.VisibleSetting then
                    -- Round 004: the wings are always "shown" to Blizzard;
                    -- adopted at alpha 0, they come back with the bar (combat,
                    -- a target, arranging) -- the reveal engine decides. The
                    -- buff bars are not a wing and stay in-combat only.
                    local idx = E.EditModeCooldownViewerSystemIndices
                    local wing = not idx or sys.systemIndex ~= idx.BuffBar
                    st.value = wing and E.CooldownViewerVisibleSetting.Always
                               or E.CooldownViewerVisibleSetting.InCombat
                    n = n + 1
                end
            end
        end
    end
    return n
end

-- SPEC 18: where each Cooldown Manager viewer goes, beside MyUI's bar.
-- `side` -1 is the left wing, 1 the right; `row` 0 is bar 1's row, 1 the
-- row above. Icon sizes are Edit Mode's slider steps ((percent - 50) / 10):
-- essential 50 px at 90% ~ bar 1's 44; utility 30 px at 100%; buffs 40 at 80%.
Clear.WINGS = {
    -- Round 004 play: at bar-1 size and 12 away they read as more bar. Bigger
    -- (SPEC's button grammar: cooldown > bar 1 > a page) and further off.
    Essential = { side = -1, row = 0, size = 6, limit = 8, base = 50 },   -- major cooldowns, 55 px
    -- Above the major cooldowns, not above bar 1's row: they are taller than
    -- the bar, and at bar height the two overlapped (round 004 play).
    Utility   = { side = -1, row = 1, size = 5, limit = 8, base = 30, over = "Essential" },
    -- Round 004 play (Mykel): the chosen buffs go on the left too (where
    -- exactly is undecided) -- above the utility row for now.
    BuffIcon  = { side = -1, row = 2, size = 3, limit = 8, base = 40, over = "Utility" },
}

-- SPEC 18, right wing, bar 1's row: debuffs on you. Blizzard's own debuff
-- frame (adopted as "Debuffs"), which already edges each debuff by dispel
-- type (ShowDispelType) and draws whatever arrives secret itself -- so probe
-- P1 does not gate it. One row, growing away from the bar. Round 004 play:
-- 150% drew ~59 units, bigger than bar 1; 110% is ~43, bar-1 size.
-- Blizzard's frame for each wing's viewer.
Clear.VIEWERS = {
    Essential = "EssentialCooldownViewer",
    Utility   = "UtilityCooldownViewer",
    BuffIcon  = "BuffIconCooldownViewer",
}

Clear.AURA_WINGS = {
    DebuffFrame = { side = 1, row = 0, size = 6, limit = 8 },
}

--- A viewer's icon height in UI units: its template's size times the Edit
-- Mode step's percentage. Blizzard's own units, not SPEC's (no U()).
function Clear.WingIconHeight(key)
    local w = Clear.WINGS[key]
    local size = Clear.WingFit(key)
    return w.base * (50 + 10 * size) / 100
end

-- Round 004 play (laptop screen): a narrower screen left too little room
-- beside the bar for eight 55 px cooldowns; the viewer, clamped to the
-- screen, slid right over MyUI's bar. Each wing now fits the room it has:
-- smaller icons first (down to WING_MIN_SIZE), then fewer per row.
Clear.WING_MIN_SIZE = 3      -- Edit Mode step 3 = 80%
Clear.WING_MARGIN = 4        -- units kept clear of the screen edge

--- The Edit Mode icon size step and per-row limit a wing gets on this
-- screen. Unknown screen width (0): the wing's own numbers.
function Clear.WingFit(key)
    local w = Clear.WINGS[key]
    local screen = Clear.FitWidth()
    if not (ns.Actions and ns.Actions.Extent) or not screen then
        return w.size, w.limit
    end
    local half, _, _, _, barX = ns.Actions.Extent()
    local gap = ns.Scale.U(ns.Layout.Value("wingGap"))
    local pad = ns.Layout.Value("iconPadding") or 0
    local avail = screen / 2 + w.side * -(barX + w.side * (half + gap)) - Clear.WING_MARGIN
    if Clear.WingsAtEdge() then avail = avail - ns.Scale.U(ns.Places.EDGE) + Clear.WING_MARGIN end
    local function width(size, n)
        return n * w.base * (50 + 10 * size) / 100 + (n - 1) * pad
    end
    for size = w.size, math.min(w.size, Clear.WING_MIN_SIZE), -1 do
        if width(size, w.limit) <= avail then return size, w.limit end
    end
    local size = math.min(w.size, Clear.WING_MIN_SIZE)
    local icon = w.base * (50 + 10 * size) / 100
    return size, math.max(1, math.min(w.limit, math.floor((avail + pad) / (icon + pad))))
end
-- The gap between the bar and each wing, and between icons, come from the
-- layout profile (Layout.lua: wingGap, iconPadding).

-- Round 004 play: the stance (forms) and pet bars were adopted and never came
-- back. First they sat on the row above bar 1; then (Mykel) "stances belong
-- below the CDs": under each wing, outer edge aligned with the bar's, at
-- their own 30 px -- stance under the cooldowns, pet under the debuffs.
Clear.OVER_BAR = {
    StanceBar    = { side = -1 },
    -- (The pet bar was here, under the debuffs, until MyUI drew its own.)
}
Clear.UNDER_WING_HEIGHT = 30

-- 2026-11-26 (Charon, a druid): with the bar at the foot of the screen there
-- is no room under the cooldowns, and the stances were pushed up into them.
-- Mykel: "To the RIGHT of the Action bar where the Zone bar currently is (but
-- baseline aligned with the action bar and left aligned with the party
-- frames ... the zone button pushes right with the same baseline alignment,
-- whatever is right of the zone button pushes right". A profile with
-- rightRow does that: one row on the bar's baseline, starting at the party's
-- column -- stances, then the zone button, then the debuffs.
Clear.STANCE_BUTTON = 30   -- a stance button at Edit Mode's 100%, UI units
Clear.STANCE_PAD = 2       -- between them (measured: three are 94 wide)
-- The zone button (Charon, 2026-11-26: "still sits too high and is too big").
-- Blizzard's geometry (ZoneAbility.xml, ExtraAbilityContainer.xml): a 52 px
-- button centred in a 256 x 128 ZoneAbilityFrame, hung TOPLEFT in a
-- container 120 tall and as wide as it (256), placed by its BOTTOM. The
-- container is clamped to the screen, which is what held the button ~30 up.
-- MyUI scales the frame to bar 1's size and unclamps the container
-- (StyleExtra), and works out the container's anchor from that.
Clear.ZONE_BUTTON = 52
Clear.ZONE_FRAME_W, Clear.ZONE_FRAME_H = 256, 128
Clear.ZONE_CONTAINER_H = 120

function Clear.ZoneScale()
    return ns.Scale.U(ns.Actions.SIZE) / Clear.ZONE_BUTTON
end

--- The zone button's size on screen, UI units.
function Clear.ZoneSize()
    return Clear.ZONE_BUTTON * Clear.ZoneScale()
end
Clear.RIGHT_ROW_GAP = 12   -- between the row's parts, mock px

--- How many stance buttons this character shows (0 for none).
function Clear.StanceCount()
    local f = _G.GetNumShapeshiftForms
    if type(f) ~= "function" then return 0 end
    local ok, n = pcall(f)
    if not ok or type(n) ~= "number" or (ns.Compat and ns.Compat.IsSecret(n)) then return 0 end
    return n
end

--- The right row's left edges in UI units from the screen's bottom centre:
-- stances, zone button, debuffs; nil when the profile has no right row.
function Clear.RightRow()
    local profile = ns.Layout.Get()
    local column = profile.rightRow and profile[profile.rightRow]
    if not column then return nil end
    local U = ns.Scale.U
    local gap = U(Clear.RIGHT_ROW_GAP)
    local left = U(column[3])
    local n = Clear.StanceCount()
    local zone = left
    if n > 0 then
        zone = left + n * Clear.STANCE_BUTTON + (n - 1) * Clear.STANCE_PAD + gap
    end
    return left, zone, zone + Clear.ZoneSize() + gap
end
Clear.STATUS_BAR_STEP = 12   -- the second status bar, this far under the first

-- Blizzard's zone / extra ability button has an ornate frame (Mykel: "I
-- really dislike that giant zone button"): the frame art is hidden. A scale
-- of 0.7 was tried and did not take in game (Edit Mode keeps the system's
-- scale); without its frame the button already reads as bar-1 size, which
-- Mykel liked -- so no scale.

local function SetSetting(sys, setting, value)
    for _, st in ipairs(sys.settings) do
        if st.setting == setting then st.value = value; return end
    end
    sys.settings[#sys.settings + 1] = { setting = setting, value = value }
end

--- Did this character send the cooldowns to the left edge (Places.lua)?
function Clear.WingsAtEdge()
    return ns.Places ~= nil and ns.Places.Of("cooldowns") == "left"
end

--- Place the wings in the layout: each viewer anchored to UIParent's bottom
-- centre at the bar's edge, growing away from it, so its first icon sits
-- next to the bar. Returns how many viewers were placed.
--- Where each placed element goes, in UIParent units from its bottom centre:
-- point, x, y. One source for the Edit Mode layout (PlaceWings) and the
-- layout preview (Layout.Preview), so they cannot disagree.
function Clear.Anchor(key)
    local half, bottom, row, rowGap, barX = ns.Actions.Extent()
    local gap = ns.Scale.U(ns.Layout.Value("wingGap"))
    local w = Clear.WINGS[key]
    if w then
        -- A row stacked over another sits on top of it, whatever its height.
        local y
        if w.over then
            local _, _, under = Clear.Anchor(w.over)
            y = under + Clear.WingIconHeight(w.over) + rowGap
        else
            y = bottom + w.row * (row + rowGap)
        end
        if Clear.WingsAtEdge() then return "BOTTOMLEFT", ns.Scale.U(ns.Places.EDGE), y, "BOTTOMLEFT" end
        return w.side < 0 and "BOTTOMRIGHT" or "BOTTOMLEFT", barX + w.side * (half + gap), y
    end
    local stances, zone, debuffs = Clear.RightRow()
    if stances and key == "StanceBar" then
        return "BOTTOMLEFT", stances, bottom
    end
    if stances and key == "ZoneAbility" and not (ns.Places and ns.Places.Pos("ZoneAbility")) then
        -- The button's left edge at `zone`, its foot on the bar's.
        local sc = Clear.ZoneScale()
        local half = Clear.ZONE_BUTTON * sc / 2
        local x = zone + half + Clear.ZONE_FRAME_W / 2 * (1 - sc)
        local y = bottom + half + Clear.ZONE_FRAME_H / 2 * sc - Clear.ZONE_CONTAINER_H
        return "BOTTOM", x, y, "BOTTOM"
    end
    local o = Clear.OVER_BAR[key]
    if o then
        return o.side < 0 and "BOTTOMRIGHT" or "BOTTOMLEFT", barX + o.side * (half + gap),
               bottom - rowGap - Clear.UNDER_WING_HEIGHT
    end
    if key == "Debuffs" then
        -- Always past where the zone button goes, up or not. (Sliding them
        -- into its place needed a MyUI anchor frame, and Edit Mode reading
        -- that frame's global tainted the whole debuff frame -- round 004
        -- play, taint.log: "reading global MyUIDebuffAnchor".)
        if ns.Places and ns.Places.Of("debuffs") == "right" then
            return "BOTTOMRIGHT", -ns.Scale.U(ns.Places.EDGE), bottom, "BOTTOMRIGHT"
        end
        if stances then return "BOTTOMLEFT", debuffs, bottom end
        local g = ns.Layout.Value("debuffGap") or ns.Layout.Value("wingGap")
        return "BOTTOMLEFT", barX + half + ns.Scale.U(g), bottom
    end
    if key == "BuffBars" then
        -- Over the chosen buffs' row, whatever its height; the profile's y
        -- is an extra lift.
        local point, rel, x, lift = ns.Layout.Pos(key)
        local _, _, under = Clear.Anchor("BuffIcon")
        local place = ns.Places and ns.Places.Of("timers") or "cooldowns"
        if place ~= "cooldowns" then
            local corner = place == "left" and "BOTTOMLEFT" or "BOTTOMRIGHT"
            local dx = ns.Scale.U(ns.Places.EDGE)
            return corner, place == "left" and dx or -dx, ns.Scale.U(ns.Places.LOW), corner
        end
        if Clear.WingsAtEdge() then
            return "BOTTOMLEFT", ns.Scale.U(ns.Places.EDGE),
                   under + Clear.WingIconHeight("BuffIcon") + rowGap, "BOTTOMLEFT"
        end
        return point, ns.Scale.U(x), under + Clear.WingIconHeight("BuffIcon") + rowGap + ns.Scale.U(lift or 0), rel
    end
    local point, rel, x, y = ns.Layout.Pos(key)
    return point, ns.Scale.U(x), ns.Scale.U(y), rel
end

-- Edit Mode layouts never name a MyUI frame as an anchor: Edit Mode
-- resolves it through _G (SetSnappedToFrame), and reading an addon's global
-- taints the system it is placing for the rest of the session.

function Clear.PlaceWings(layout)
    local E = _G.Enum
    local A = ns.Actions
    local idx, cdm = E.EditModeCooldownViewerSystemIndices, E.EditModeCooldownViewerSetting
    if not (A and A.Extent and idx and cdm and E.EditModeSystem.CooldownViewer) then return 0 end
    local pad = ns.Layout.Value("iconPadding")
    local n = 0
    local bars = E.EditModeActionBarSystemIndices
    local function At(sys, key, relativeTo)
        local point, x, y, rel = Clear.Anchor(key)
        sys.isInDefaultPosition = false
        sys.anchorInfo = { point = point, relativeTo = relativeTo or "UIParent",
                           relativePoint = rel or "BOTTOM", offsetX = x, offsetY = y }
        n = n + 1
    end
    for _, sys in ipairs(layout.systems or {}) do
        if bars and sys.system == E.EditModeSystem.ActionBar then
            for key in pairs(Clear.OVER_BAR) do
                if bars[key] == sys.systemIndex then At(sys, key) end
            end
        elseif E.EditModeSystem.StatusTrackingBar and sys.system == E.EditModeSystem.StatusTrackingBar then
            -- Experience and the second status bar, at the top edge, the
            -- second just under the first.
            local sidx = E.EditModeStatusTrackingBarSystemIndices
            local point, rel, x, y = ns.Layout.Pos("StatusBars")
            local second = sidx and sys.systemIndex == sidx.StatusTrackingBar2
            sys.isInDefaultPosition = false
            sys.anchorInfo = { point = point, relativeTo = "UIParent", relativePoint = rel,
                               offsetX = ns.Scale.U(x),
                               offsetY = ns.Scale.U(y) - (second and ns.Scale.U(Clear.STATUS_BAR_STEP) or 0) }
            n = n + 1
        elseif E.EditModeSystem.HudTooltip and sys.system == E.EditModeSystem.HudTooltip then
            -- Round 005 play: the tooltip "less obtrusive". Blizzard anchors
            -- its default tooltip to this Edit Mode system's corner
            -- (GameTooltip_SetDefaultAnchor), so moving the system moves the
            -- tooltip -- nothing of MyUI's touches the tooltip itself, which
            -- carries secret values and must stay untainted.
            At(sys, "Tooltip")
        elseif E.EditModeSystem.TalkingHeadFrame and sys.system == E.EditModeSystem.TalkingHeadFrame then
            -- Blizzard's talking head, over MyUI's unit stack (Layout).
            At(sys, "TalkingHead")
        elseif E.EditModeSystem.ExtraAbilities and sys.system == E.EditModeSystem.ExtraAbilities then
            -- Blizzard's zone / extra ability button (round 004 play: it sat
            -- mid-screen over the character). Placed by the profile.
            At(sys, "ZoneAbility")
        elseif E.EditModeSystem.AuraFrame and sys.system == E.EditModeSystem.AuraFrame then
            local aidx, aset = E.EditModeAuraFrameSystemIndices, E.EditModeAuraFrameSetting
            for key, w in pairs(Clear.AURA_WINGS) do
                if aidx and aset and aidx[key] == sys.systemIndex then
                    sys.isInDefaultPosition = false
                    At(sys, "Debuffs")
                    sys.settings = sys.settings or {}
                    SetSetting(sys, aset.Orientation, E.AuraFrameOrientation.Horizontal)
                    -- Away from the bar, or in from the screen's edge.
                    SetSetting(sys, aset.IconDirection, ns.Places and ns.Places.Of("debuffs") == "right"
                               and E.AuraFrameIconDirection.Left or E.AuraFrameIconDirection.Right)
                    SetSetting(sys, aset.IconWrap, E.AuraFrameIconWrap.Up)
                    SetSetting(sys, aset.IconLimitDebuffFrame, w.limit)
                    SetSetting(sys, aset.IconSize, w.size)
                    if aset.ShowDispelType then SetSetting(sys, aset.ShowDispelType, 1) end
                    if aset.IconPadding then SetSetting(sys, aset.IconPadding, pad) end
                end
            end
        elseif sys.system == E.EditModeSystem.CooldownViewer and idx.BuffBar == sys.systemIndex then
            -- The tracked buff bars: not a wing, placed by the profile. A
            -- vertical viewer grows up only with direction Right
            -- (CooldownViewer.lua: layoutFramesGoingUp) -- round 004 play:
            -- they grew down over the other trackers.
            if not ns.Places or ns.Places.Of("timers") == "cooldowns" then
                -- On the chosen buffs' viewer, whatever the rows under it
                -- wrap to (laptop: utility took two, and the chosen buffs
                -- rose into bars placed for one).
                local _, _, _, rowGap = ns.Actions.Extent()
                local _, _, _, lift = ns.Layout.Pos("BuffBars")
                local edge = Clear.WingsAtEdge() and "LEFT" or "RIGHT"
                sys.isInDefaultPosition = false
                sys.anchorInfo = { point = "BOTTOM" .. edge, relativeTo = Clear.VIEWERS.BuffIcon,
                                   relativePoint = "TOP" .. edge, offsetX = 0,
                                   offsetY = rowGap + ns.Scale.U(lift or 0) }
                n = n + 1
            else
                At(sys, "BuffBars")
            end
            sys.settings = sys.settings or {}
            SetSetting(sys, cdm.Orientation, E.CooldownViewerOrientation.Vertical)
            SetSetting(sys, cdm.IconDirection, E.CooldownViewerIconDirection.Right)
        elseif sys.system == E.EditModeSystem.CooldownViewer then
            for key, w in pairs(Clear.WINGS) do
                if idx[key] == sys.systemIndex then
                    if w.over then
                        -- Round 004 play: utility wrapped to a second row,
                        -- grew up from its anchor, and the chosen buffs (placed
                        -- for one row) overlapped it. A stacked row sits on
                        -- the viewer under it, whatever that one's height.
                        local _, _, _, rowGap = ns.Actions.Extent()
                        local edge = w.side < 0 and not Clear.WingsAtEdge() and "RIGHT" or "LEFT"
                        sys.isInDefaultPosition = false
                        sys.anchorInfo = { point = "BOTTOM" .. edge, relativeTo = Clear.VIEWERS[w.over],
                                           relativePoint = "TOP" .. edge, offsetX = 0, offsetY = rowGap }
                        n = n + 1
                    else
                        At(sys, key)
                    end
                    sys.settings = sys.settings or {}
                    SetSetting(sys, cdm.Orientation, E.CooldownViewerOrientation.Horizontal)
                    SetSetting(sys, cdm.IconDirection,
                               w.side < 0 and not Clear.WingsAtEdge() and E.CooldownViewerIconDirection.Left
                               or E.CooldownViewerIconDirection.Right)
                    local size, limit = Clear.WingFit(key)
                    SetSetting(sys, cdm.IconSize, size)
                    SetSetting(sys, cdm.IconLimit, limit)
                    -- Round 004 play: "at the least the icons should have
                    -- some margin between them".
                    SetSetting(sys, cdm.IconPadding, pad)
                end
            end
        end
    end
    return n
end

--- Drop the frame art from Blizzard's zone / extra ability button.
-- Out of combat (the container holds secure buttons). Undone by restore.
function Clear.StyleExtra(on)
    if InCombatLockdown() then return false end
    local art = {
        _G.ZoneAbilityFrame and _G.ZoneAbilityFrame.Style,
        _G.ExtraActionButton1 and _G.ExtraActionButton1.style,
    }
    for _, t in pairs(art) do
        if t and t.SetAlpha then t:SetAlpha(on == false and 1 or 0) end
    end
    -- On a profile with the right row: bar 1's size, and free to sit on the
    -- bar's baseline (Clear.Anchor works out where).
    local row = on ~= false and Clear.RightRow() ~= nil
    local scale = row and Clear.ZoneScale() or 1
    for _, f in pairs({ _G.ZoneAbilityFrame, _G.ExtraActionBarFrame }) do
        if f.SetScale then f:SetScale(scale) end   -- lint:allow R3 a constant from SPEC sizes, never a unit value
    end
    local box = _G.ExtraAbilityContainer
    if box and box.SetClampedToScreen then box:SetClampedToScreen(not row) end
    -- No box:Layout(): run from here it would write Blizzard's layout fields
    -- tainted. The scale needs none (the container ignores child scale).
    return true
end

-- Whose layout this is: the client keeps the active one per character AND
-- spec (probe, 2026-11-22). The GUID stays in the player's own saved data.
local function SpecKey()
    local guid = _G.UnitGUID and _G.UnitGUID("player")
    local get = _G.C_SpecializationInfo and _G.C_SpecializationInfo.GetSpecialization or _G.GetSpecialization
    local spec = type(get) == "function" and get() or nil
    if type(guid) ~= "string" then return nil end
    return guid .. ":" .. tostring(spec or 0)
end

--- Bring MyUI's layout up to date -- but only where it is already the active
-- one. Edit Mode layouts live on Blizzard's servers, so they follow the
-- account everywhere, and MyUI used to select its own on every spec it met.
-- `use` is the player saying yes on this spec (/myui layout use); choosing
-- another layout in Edit Mode is the player saying no.
local ApplyLayout
--- ApplyLayout, noted in the debug log (Dev.lua) whatever it decides.
function Clear.ApplyLayout(use)
    local a, b = ApplyLayout(use)
    if ns.Dev then
        ns.Dev.Add("layout", ("layout %s: %s"):format(use and "use" or "check",
            a == nil and tostring(b) or (tostring(a) .. " setting(s) changed")))
    end
    return a, b
end

function ApplyLayout(use)
    if not _G.C_EditMode or not _G.C_EditMode.GetLayouts then return nil, "no C_EditMode" end
    local E = _G.Enum
    local info = C_EditMode.GetLayouts()
    local presets = Presets()
    local current, activeIdx = Clear.ActiveLayoutName()
    if not Clear.IsMyLayout(current) then
        if use ~= true then
            Clear.layoutUntouched = true
            return nil, "not used on this spec"
        end
    end

    -- MyUI's layouts belong to the character (Mykel, 2026-11-22: "character
    -- UI slots not Account"), so no other character ever sees one. An older
    -- account one ("MyUI 1365") is the pattern for a new one and is otherwise
    -- left as it is: other characters may be on it. A new one is only made
    -- when asked for.
    local want = Clear.LayoutName()
    -- An InterWoven kit chose this layout by name (Keep.lua): update it in
    -- place, never move to another screen size's.
    if ns.Keep and ns.Keep.Wish() and Clear.IsMyLayout(current) then want = current end
    local dirty = false   -- added: the list itself must be saved
    local KIND = E.EditModeLayoutType.Character
    local mine, other, clash
    local count, last = 0, 0   -- this character's layouts; where they end
    for i, l in ipairs(info.layouts) do
        if l.layoutType == KIND then count = count + 1 end
        if l.layoutType == KIND or l.layoutType == E.EditModeLayoutType.Account then last = i end
        if l.layoutName == want then
            if l.layoutType == KIND then mine = i else clash = i end
        end
        if Clear.IsMyLayout(l.layoutName) and (not other or i == activeIdx - presets) then other = i end
    end
    if not mine and use ~= true then
        Clear.layoutUntouched = true
        return nil, "no layout for this screen"
    end
    if not mine and count >= 5 then
        return nil, "five layouts on this character already -- delete one in Edit Mode"
    end
    if not mine and clash then
        return nil, ("an account layout is already named %q -- rename or delete it in Edit Mode"):format(want)
    end
    -- After the last one, as the client orders them: nothing else moves.
    local function Append(new)
        new.layoutName = want
        new.layoutType = KIND
        mine = last + 1
        table.insert(info.layouts, mine, new)
        if info.activeLayout > presets + last then
            info.activeLayout = info.activeLayout + 1
        end
        dirty = true
    end
    if not mine and other then Append(DeepCopy(info.layouts[other])) end
    if not mine then
        local source
        if activeIdx > presets then
            source = info.layouts[activeIdx - presets]
        elseif _G.EditModePresetLayoutManager then
            -- Reading a copy of Blizzard's preset table; nothing is written back.
            local copies = _G.EditModePresetLayoutManager:GetCopyOfPresetLayouts()
            source = copies and copies[activeIdx]
        end
        if not source then return nil, "could not read the active layout" end
        Append(DeepCopy(source))
    end

    local before = DeepCopy(info.layouts[mine])
    local changed = Clear.BarsInCombat(info.layouts[mine])
    changed = changed + Clear.PlaceWings(info.layouts[mine])
    -- Round 004 play: Blizzard's aura code hit secret values from a tainted
    -- call ("attempted to index a table that cannot be indexed with secret
    -- keys", AuraUtil.lua). C_EditMode called from addon code fires Edit
    -- Mode's update inside MyUI's call, so whatever it sets is tainted.
    -- When the MyUI layout is already active and already right, touch
    -- nothing: then a normal login never calls C_EditMode at all.
    local isActive = info.activeLayout == presets + mine
    local same = not dirty and DeepEqual(before, info.layouts[mine])
    if isActive and same then
        Clear.layoutUntouched = true
        return 0
    end
    Clear.layoutUntouched = false
    info.activeLayout = presets + mine
    -- Back on a screen whose layout is already right: only switch to it.
    if not same then C_EditMode.SaveLayouts(info) end
    -- A new one has to be there before it is selected: an index with nothing
    -- behind it is somebody else's layout. Asking again picks it up.
    if dirty then
        local kept = (C_EditMode.GetLayouts().layouts or {})[mine]
        if not (kept and kept.layoutName == want and kept.layoutType == KIND) then
            return nil, "the new layout is not there yet -- /reload, then /myui layout use again"
        end
    end
    -- What this spec is leaving, written down only once it really is.
    if not Clear.IsMyLayout(current) then
        DB().prevLayout = current
        local key = SpecKey()
        if key then
            DB().prevBySpec = DB().prevBySpec or {}
            DB().prevBySpec[key] = current
        end
    end
    C_EditMode.SetActiveLayout(presets + mine)
    return changed
end

function Clear.RestoreLayout()
    if not _G.C_EditMode or not _G.C_EditMode.GetLayouts then return nil, "no C_EditMode" end
    -- Only away from MyUI's: a spec on the player's own layout is left alone.
    if not Clear.IsMyLayout((Clear.ActiveLayoutName())) then return nil, "not used on this spec" end
    local key = SpecKey()
    local prev = key and DB().prevBySpec and DB().prevBySpec[key] or DB().prevLayout
    if not prev then return nil, "no previous layout recorded" end
    local presets = Presets()
    local preset = prev:match("^preset:(%d+)$")
    if preset then
        C_EditMode.SetActiveLayout(tonumber(preset))
        return true
    end
    local info = C_EditMode.GetLayouts()
    for i, l in ipairs(info.layouts) do
        if l.layoutName == prev then
            C_EditMode.SetActiveLayout(presets + i)
            return true
        end
    end
    return nil, ("layout %q no longer exists"):format(prev)
end

-- ---------------------------------------------------------------------------
-- On and off
-- ---------------------------------------------------------------------------

--- Why MyUI's layout was left alone, once a session for each reason.
Clear.layoutHints = {}
function Clear.HintLayout(err)
    local text
    if err == "not used on this spec" then
        text = "this spec keeps its own Edit Mode layout -- /myui layout use for MyUI's"
    elseif err == "no layout for this screen" then
        text = ("this character has no %q layout yet -- /myui layout use makes it, on this character only")
               :format(Clear.LayoutName())
    end
    if not text or Clear.layoutHints[text] then return false end
    Clear.layoutHints[text] = true
    ns.Print("|cffadb1b8" .. text .. "|r")
    return true
end

--- Nothing of MyUI's is in the layout any more, but this spec still uses
-- MyUI's, which hides every action bar: back to the one it had before, or to
-- Blizzard's Modern. On any other layout, nothing is touched.
function Clear.LeaveLayout()
    if not (_G.C_EditMode and _G.C_EditMode.GetLayouts) then return false end
    if not Clear.IsMyLayout((Clear.ActiveLayoutName())) then return false end
    if not Clear.RestoreLayout() then C_EditMode.SetActiveLayout(1) end
    ns.Print("|cffadb1b8Edit Mode is back on your own layout -- /reload once so Blizzard's frames start clean|r")
    return true
end

--- Everything R3b clears. Adoption is alpha and happens now; the unit frames
-- and the layout wait for combat to end.
function Clear.Apply()
    DB().off = nil
    local adopted = Clear.Adopt()
    Clear.Defer("units", Clear.HideUnits)
    -- Nothing of MyUI's in the layout: Edit Mode is left alone altogether.
    if ns.Switches and not ns.Switches.WantsLayout() then
        Clear.Defer("layout", Clear.LeaveLayout)
        return adopted
    end
    Clear.Defer("layout", function()
        -- MyUI's layout back first (Keep.lua), if another setup changed it
        -- on a spec that uses it. Once a login; a spec change asks again.
        local kept
        if ns.Keep and not ns.Keep.checked then
            ns.Keep.checked = true
            kept = ns.Keep.Check()
        end
        local ok, err = Clear.ApplyLayout()
        if kept ~= "asked" then Clear.HintLayout(err) end
        DB().layoutResult = ok and ("bars changed: " .. tostring(ok)) or tostring(err)
        Clear.StyleExtra(true)
        -- Saving the Edit Mode layout from MyUI taints what Edit Mode touches
        -- this session (round 004 play: entering Edit Mode then errored in
        -- the arena frames). Only on a session that actually saved.
        if Clear.layoutUntouched == false then
            ns.Print("|cffadb1b8the MyUI Edit Mode layout was updated -- /reload once so Blizzard's frames start clean|r")
        end
        -- Applying a layout sets each viewer's Edit Mode opacity (SetAlpha);
        -- put the adopted ones back where the reveal engine has them.
        ns.Reveal.Snap()
        C_Timer.After(1, function() ns.Reveal.Snap() end)
    end)
    return adopted
end

--- /myui restore: put back everything R3b took. The layout switches back
-- and adoption releases now (or when combat ends); the unit frames need a
-- /reload, because their event registrations are Blizzard's to make.
function Clear.Restore()
    DB().off = true
    Clear.UnpinBars()
    local n = Clear.Release()
    local needsReload = next(Clear.hiddenUnits) ~= nil
    Clear.Defer("layout", function() Clear.RestoreLayout(); Clear.StyleExtra(false) end)
    return n, needsReload
end

function Clear.OnLogin()
    local driver = CreateFrame("Frame", "MyUIClearDriver", UIParent)
    Clear.driver = driver
    driver:RegisterEvent("PLAYER_ENTERING_WORLD")
    -- A whisper brings Blizzard's chat back up: only where MyUI takes it down.
    if not ns.Switches or ns.Switches.On("chat") then
        driver:RegisterEvent("CHAT_MSG_WHISPER")
        driver:RegisterEvent("CHAT_MSG_BN_WHISPER")
    end
    -- Round 004 play: moving the game to the laptop screen left the wings
    -- sized for the wider one. A new screen size re-fits everything (once,
    -- after the resize settles).
    driver:RegisterEvent("DISPLAY_SIZE_CHANGED")
    driver:RegisterEvent("UI_SCALE_CHANGED")
    driver:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")     -- a layout is per spec
    driver:SetScript("OnEvent", function(self, event)
        if event == "PLAYER_ENTERING_WORLD" then
            if Clear.Enabled() then Clear.Apply() end
        elseif event == "PLAYER_SPECIALIZATION_CHANGED" then
            if Clear.Enabled() and ns.Switches and not ns.Switches.WantsLayout() then
                Clear.Defer("layout", Clear.LeaveLayout)
            end
        elseif event == "DISPLAY_SIZE_CHANGED" or event == "UI_SCALE_CHANGED" then
            if not Clear.refitPending then
                Clear.refitPending = true
                C_Timer.After(0.5, function()
                    Clear.refitPending = nil
                    -- Built for the old screen: placing it for the new one
                    -- at the old size would only save a wrong layout.
                    if ns.Scale.NeedsReload() then
                        ns.Print("|cffadb1b8the screen or UI scale changed -- /reload to draw MyUI at the right size|r")
                        return
                    end
                    if ns.Layout and ns.Layout.Apply then ns.Layout.Apply() end
                    -- Places are kept per screen size (Places.lua).
                    if ns.Places then ns.Places.Apply({ panel = true }) end
                end)
            end
        elseif event == "PLAYER_REGEN_ENABLED" then
            self:UnregisterEvent("PLAYER_REGEN_ENABLED")
            Clear.Flush()
        else
            Clear.OnWhisper()
        end
    end)
end

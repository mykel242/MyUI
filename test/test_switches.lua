-- MyUI: off means absent. Run: cd test && luajit test_switches.lua
--
-- Each case is a login of its own (a child process: the addon builds once per
-- session). Every Blizzard frame MyUI could take is put in the mock first;
-- with a switch off, the frames it covers must come through login, entering
-- the world, a fight, a group change, peek and a pet without one setter
-- called on them. The same frames with the switch on are the control: a test
-- that could not see a touch would pass on anything.
package.path = "./?.lua;" .. package.path

local case = arg and arg[1]
local LUA = arg and arg[-1] or "luajit"     -- whatever is running this

if not case then
    local cases = { "all-off", "new", "old", "elvui" }
    local p = assert(io.popen(LUA .. " test_switches.lua list"))
    for key in p:lines() do cases[#cases + 1] = key end
    p:close()
    local failed, n = 0, 0
    for _, c in ipairs(cases) do
        local run = assert(io.popen(LUA .. " test_switches.lua " .. c .. " 2>&1"))
        local out = run:read("*a")
        run:close()
        local ok = out:find("DONE", 1, true) and not out:find("FAIL", 1, true)
        for _ in out:gmatch("  ok ") do n = n + 1 end
        io.write(out:gsub("DONE\n", ""), "")
        if not ok then failed = failed + 1; print("  FAIL case " .. c) end
    end
    print(("\n%d checks, %d cases failed"):format(n, failed))
    os.exit(failed == 0 and 0 or 1)
end

local mock = require("mockwow")
mock.install()
local events = {}
local realCreate = _G.CreateFrame
_G.CreateFrame = function(kind, name, ...)
    local f = realCreate(kind, name, ...)
    f.__events = {}
    f.RegisterEvent = function(_, e) f.__events[e] = true end
    f.RegisterUnitEvent = function(_, e) f.__events[e] = true end
    f.UnregisterEvent = function(_, e) f.__events[e] = nil end
    f.UnregisterAllEvents = function() f.__events = {} end
    events[#events + 1] = f
    return f
end

local ns = mock.loadAddon("../MyUI")
local S, C = ns.Switches, ns.Clear
if case == "list" then
    for _, s in ipairs(S.LIST) do print(s.key) end
    os.exit(0)
end

local function check(what, ok, detail)
    print(("  %s %s: %s%s"):format(ok and "ok  " or "FAIL", case, what,
          not ok and detail and (" -- " .. tostring(detail)) or ""))
end

-- Blizzard's frames, and which switch covers each.
local covers = {}
for _, spec in ipairs(C.ADOPT) do
    _G[spec[2]] = mock.frame({ name = spec[2], parent = _G.UIParent, shown = true })
    for _, s in ipairs(S.LIST) do
        for _, f in ipairs(s.frames or {}) do if f == spec[1] then covers[spec[2]] = s.key end end
    end
end
for _, s in ipairs(S.LIST) do
    for _, u in ipairs(s.units or {}) do
        _G[u] = mock.frame({ name = u, parent = _G.UIParent, shown = true })
        covers[u] = s.key
    end
end
for name in pairs(covers) do
    local f = _G[name]
    f.touched = {}
    for _, m in ipairs({ "SetAlpha", "Hide", "Show", "SetParent", "SetPoint", "ClearAllPoints", "SetScale",
                         "SetSize", "EnableMouse", "UnregisterAllEvents", "UnregisterEvent", "SetFrameStrata" }) do
        local real = f[m]
        f[m] = function(...) f.touched[#f.touched + 1] = m; if real then return real(...) end end
    end
end

-- Blizzard's alerts: quieted for the events MyUI says itself, and only then.
_G.AlertFrame = mock.frame({ name = "AlertFrame", parent = _G.UIParent, shown = true })
local quiet = {}
_G.AlertFrame.UnregisterEvent = function(_, e) quiet[#quiet + 1] = e end

-- Its Battle.net popup, which registers again whenever its settings load.
local bn = { ears = { BN_FRIEND_ACCOUNT_ONLINE = true, BN_FRIEND_INVITE_ADDED = true } }
function bn:RegisterEvent(e) self.ears[e] = true end
function bn:UnregisterEvent(e) self.ears[e] = nil end
_G.BNToastFrame = bn

local off = {}
if case == "all-off" then
    for _, s in ipairs(S.LIST) do off[s.key] = false end
    _G.MyUIDB = { schema = ns.SCHEMA_VERSION, extras = true, switches = off }
elseif case == "new" then
    _G.MyUIDB = nil
elseif case == "old" then
    _G.MyUIDB = { schema = ns.SCHEMA_VERSION, extras = true }
elseif case == "elvui" then
    _G.MyUIDB = { schema = ns.SCHEMA_VERSION, extras = true }
    _G.C_AddOns = _G.C_AddOns or {}
    _G.C_AddOns.IsAddOnLoaded = function(n) return n == "ElvUI" end
else
    off[case] = false
    -- Chat is off by default: on here, or its control would be a pass on nothing.
    _G.MyUIDB = { schema = ns.SCHEMA_VERSION, extras = true, switches = { chat = true, [case] = false } }
end

_G.MyUILoader:Fire("ADDON_LOADED", "MyUI")
_G.MyUILoader:Fire("PLAYER_LOGIN")
local function All(event, ...)
    for _, f in ipairs(events) do
        if f.__events[event] and f ~= _G.MyUILoader and f.scripts.OnEvent then f:Fire(event, ...) end
    end
end
for _, e in ipairs({ { "PLAYER_ENTERING_WORLD" }, { "PLAYER_REGEN_DISABLED" }, { "PLAYER_REGEN_ENABLED" },
                     { "GROUP_ROSTER_UPDATE" }, { "PLAYER_TARGET_CHANGED" }, { "UNIT_PET", "player" },
                     { "PLAYER_SPECIALIZATION_CHANGED", "player" } }) do
    All(unpack(e))
    mock.advance(ns, 3, 12)
end
_G.MyUI_Peek()
mock.advance(ns, 4, 16)

local function Untouched(want)
    local bad = {}
    for name, key in pairs(covers) do
        if want[key] and #_G[name].touched > 0 then bad[#bad + 1] = name .. "(" .. _G[name].touched[1] .. ")" end
    end
    table.sort(bad)
    return #bad == 0, table.concat(bad, " ")
end
local function Listening(event)
    local who = {}
    for _, f in ipairs(events) do if f.__events[event] then who[#who + 1] = f.__name or "?" end end
    return #who > 0
end

-- What each switch draws (registry names, globals) and listens to.
local DRAWS = { unitframes = { "SelfStack", "TargetStrip", "Cooldowns", "Pet", "Focus" }, bars = { "ActionBar" },
                group = { "Group" }, quests = { "QuestList" } }
local GLOBALS = { unitframes = { "MyUISelfButton", "MyUITargetStrip" }, group = { "MyUIPartyHeader", "MyUIRaidHeader" },
                  chat = { "MyUIChatBox" } }
local HEARS = { unitframes = { "PLAYER_FOCUS_CHANGED", "UNIT_PET", "UNIT_SPELLCAST_START" },
                toasts = { "CHAT_MSG_LOOT", "BN_FRIEND_ACCOUNT_ONLINE" }, social = { "GUILD_ROSTER_UPDATE" },
                chat = { "CHAT_MSG_GUILD" }, minimap = { "ZONE_CHANGED_INDOORS" } }

local function Absent(key)
    for _, n in ipairs(DRAWS[key] or {}) do
        if ns.Registry.Get(n) then return false, "draws " .. n end
    end
    for _, e in ipairs(HEARS[key] or {}) do
        if Listening(e) then return false, "listens to " .. e end
    end
    return true
end

if case == "new" or case == "old" then
    local light = case == "new"
    for key in pairs(S.NEW_OFF) do
        check(key .. (light and " waits to be asked for" or " stays as it was"), S.On(key) == not light)
        if light then check("  and is absent", Absent(key)) end
    end
    for _, key in ipairs({ "toasts", "quests", "social" }) do check(key .. " is on", S.On(key)) end
    if light then
        check("of Blizzard's frames only the quest tracker is touched", Untouched(S.NEW_OFF))
        check("  chat included", Untouched({ chat = true }))
        check("  and Edit Mode is left alone", not S.WantsLayout())
        local on = {}
        for _, s in ipairs(S.LIST) do if S.On(s.key) then on[#on + 1] = s.key end end
        check("three parts on and no more", #on == 3, table.concat(on, " "))
    end
    local Sm = ns.Summon
    check(light and "the features panel is up and pinned, on the right" or "the features panel is not forced open",
          ns.Features.IsOpen() == light and Sm.all.features:Stays() == light
          and Sm.all.features.dock == (light and "right" or "left"))
    check(light and "the quest list is up and pinned where the tracker was" or "the quest list is not forced open",
          (ns.Quests.open == true) == light and Sm.all.quests:Stays() == light)
    check("the notifications are on the " .. (light and "right" or "left"), Sm.all.history.dock == (light and "right" or "left"))
    if light then
        ns.Center.Open()
        local _, under = ns.Center.panel:GetPoint(1)
        check("  under the quest list, with home under them all", under == ns.Quests.frame
              and select(2, ns.Features.panel:GetPoint(1)) == ns.Center.panel)
        ns.Center.Close()
        check("  and drawn, not at rest", ns.Registry.Get("QuestList").target == 1, ns.Registry.Get("QuestList").target)
        for _, p in ipairs({ { "quests", "quests" }, { "social", "social" } }) do
            ns.Features.Flip(p[1], false)
            Sm.all[p[2]]:SetShow(nil)
            local gone = not Sm.all[p[2]].open
            ns.Features.Flip(p[1], true)
            check(p[1] .. " off closes its panel, on brings it up pinned", gone and Sm.all[p[2]].open
                  and Sm.all[p[2]]:Stays())
        end
        check("a login's card opens who's online with MyUI's chat off, and again leaves it open", (function()
            Sm.all.social:Close("asked")
            local item = { kind = "violet", name = "Online: Testfriend" }
            local a = ns.Toast.Activate(item)
            local up = Sm.all.social.open
            local b = ns.Toast.Activate(item)
            return not S.On("chat") and a == "online" and up and b == "online" and Sm.all.social.open
        end)())
        -- Mykel: a reload with every panel closed left an empty screen.
        do
            local F = ns.Features
            local pins = ns.db.pinned
            local function Reload()
                Sm.driver:Fire("PLAYER_LOGOUT")
                for _, c in pairs(Sm.all) do c:Close("asked") end
                Sm.Restore()
            end
            ns.db.pinned = {}
            for _, c in pairs(Sm.all) do c:Close("asked") end
            Sm.all.quests:Open()
            Reload()
            check("an open panel comes back after a reload without a pin; no other does",
                  Sm.all.quests.open and not Sm.all.quests:Stays() and not F.IsOpen() and not Sm.all.social.open)
            Sm.driver:Fire("PLAYER_REGEN_DISABLED")
            Reload()
            check("  one a fight had put away too", Sm.all.quests.open)
            Sm.all.quests:Close("asked")
            Reload()
            local home = Sm.all.features
            check("home is never off the screen: closed, it is folded to its header", home.open and home.folded
                  and home.bar:IsShown() and not F.IsOpen() and not Sm.all.quests.open)
            home.open = false
            ns.db.folded.features = nil
            Sm.Restore()
            check("  someone new starts with the whole of it", F.IsOpen())
            home:Close("asked"); home.open = false
            ns.db.folded.features, ns.db.start = nil, nil
            Sm.Restore()
            check("  everyone else with its header", home.open and home.folded and not F.IsOpen())
            ns.db.start = "light"
            F.Open()
            home:SetShow("always")
            ns.db.start, ns.db.pinned, ns.db.wasOpen = "light", pins, nil
            Sm.all.quests.resume = nil
            Sm.Restore()
        end
        -- "things are hidden but show as ON".
        do
            local F, c = ns.Features, Sm.all.social
            local function Word()
                for _, r in ipairs(F.panel.rows) do if r.switch.key == "social" then return r.state:GetText() .. (r.toggle.on and "+" or "-") end end
            end
            local up = Word()
            c:Close("asked")
            local closed = Word()
            F.Show("social")
            check("a feature whose panel is closed offers to open it, and a click does", up == "+" and closed == "Open+"
                  and c.open and S.On("social") and Word() == "+", tostring(up) .. " " .. tostring(closed))
            F.Flip("social")
            check("  its switch turns it off", not S.On("social") and not c.open and Word() == "-")
            F.Flip("social")
        end
        -- Notifications like the rest: "why is that panel handled differently".
        do
            local F, c, T = ns.Features, Sm.all.history, ns.Toast
            local function Row()
                for _, r in ipairs(F.panel.rows) do if r.switch.key == "toasts" then return r end end
            end
            c:Close("asked")
            F.Refresh()
            T.Clear()
            local word = Row().state:GetText()
            T.Add("blue", "Testthing")
            check("notifications with the list closed say so, and cards still appear", word == "Open" and T.IsSpeaking())
            Row().word:Click()
            check("  a click on that opens the list", c.open and S.On("toasts") and Row().state:GetText() == "")
            local back = {}
            local wasRegister = _G.AlertFrame.RegisterEvent
            _G.AlertFrame.RegisterEvent = function(_, e) back[#back + 1] = e end
            Row().toggle:Click()
            check("  its switch turns them off at once: no list, no cards, nothing heard", not c.open and not S.On("toasts")
                  and not T.IsSpeaking() and F.WaitingCount() == 0 and Absent("toasts"))
            T.Add("blue", "Testthing")
            check("  nothing is announced, and the key opens nothing", not T.IsSpeaking() and ns.Center.Open() == false and not c.open)
            check("  Blizzard's popups are back", #back == 3 and bn.ears.BN_FRIEND_ACCOUNT_ONLINE == true, #back)
            Row().toggle:Click()
            _G.AlertFrame.RegisterEvent = wasRegister
            check("  on again: listening, the list up and pinned, Blizzard's quiet", c.open and c:Stays()
                  and not Absent("toasts") and bn.ears.BN_FRIEND_ACCOUNT_ONLINE == nil)
            T.Add("blue", "Testthing")
            check("  and cards appear", T.IsSpeaking())
            T.Clear()
            local was = _G.C_CVar
            _G.C_CVar = { GetCVar = function(n) return n == "showToastOnline" and "0" or "1" end }
            S.Set("toasts", false)
            check("  a friend popup the player had off stays off", bn.ears.BN_FRIEND_ACCOUNT_ONLINE == nil)
            S.Set("toasts", true)
            _G.C_CVar = was
            c:SetShow(nil)
            c:Close("asked")
        end
        -- Mykel, 2027-01-01: on "just hid the default map".
        local M, mm = ns.Map, _G.Minimap
        local home = mm:GetParent()
        ns.Features.Flip("minimap", true)
        mock.advance(ns, 1, 4)
        check("minimap turned on brings MyUI's map up, pinned, at once", M.open == true and M.summon:Stays()
              and M.panel:IsShown() and mm:GetParent() == M.panel.area)
        _G.MyUI_Map()
        local closed = not M.open
        _G.MyUI_Map()
        check("  and its key works without a reload", closed and M.open)
        ns.Features.Flip("minimap", false)
        mock.advance(ns, 1, 4)
        check("  off gives Blizzard's back where it was", not M.open and mm:GetParent() == home and not M.Active()
              and ns.Registry.Get("Minimap") == nil and ns.Registry.Get("MinimapMap") == nil and mm:GetAlpha() == 1)
        -- On MyUI's Edit Mode layout with nothing of MyUI's in it: it hides
        -- every bar, so the player's own comes back. On their own: untouched.
        local C, set = ns.Clear, nil
        local name, give = C.ActiveLayoutName, C.RestoreLayout
        _G.C_EditMode = _G.C_EditMode or {}
        local wasSet = _G.C_EditMode.SetActiveLayout
        _G.C_EditMode.GetLayouts = _G.C_EditMode.GetLayouts or function() return { layouts = {}, activeLayout = 1 } end
        _G.C_EditMode.SetActiveLayout = function(i) set = i end
        C.RestoreLayout = function() return nil end
        C.ActiveLayoutName = function() return "XYZ", 3 end
        local left = C.LeaveLayout()
        check("a layout of the player's own is left alone", left == false and set == nil)
        C.ActiveLayoutName = function() return "MyUI Wide", 3 end
        C.LeaveLayout()
        check("  MyUI's, with the bars off, gives way to Blizzard's", set == 1, set)
        C.ActiveLayoutName, C.RestoreLayout, _G.C_EditMode.SetActiveLayout = name, give, wasSet
    end
    check("the history opens", ns.Center.Open() ~= false and ns.Center.IsOpen())
    if light then
        S.Set("group", true)
        check("turned on, it is remembered", ns.db.switches.group == true and S.On("group"))
    end
elseif case == "elvui" then
    for _, key in ipairs({ "bars", "unitframes", "group", "quests", "minimap" }) do
        check(key .. " stands down and is absent", not S.On(key) and Absent(key))
    end
    check("Blizzard's frames there are ElvUI's to handle", Untouched({ bars = true, unitframes = true, group = true,
          quests = true, minimap = true }))
else
    check("Blizzard's frames are untouched", Untouched(off == nil and {} or (function()
        local w = {}
        for k in pairs(off) do w[k] = true end
        return w
    end)()))
    for key in pairs(off) do check(key .. " draws and hears nothing", Absent(key)) end
    if case ~= "all-off" then
        local touched, drawn = 0, true
        for name, key in pairs(covers) do if key ~= case and #_G[name].touched > 0 then touched = touched + 1 end end
        for key in pairs(DRAWS) do if key ~= case and Absent(key) then drawn = false end end
        check("control: the others still are", touched > 5 and drawn, touched)
    end
end
local said = S.On("toasts")
check(said and "Blizzard's duplicate alerts are quiet" or "Blizzard's alerts are left alone",
      (#quiet > 0) == said, #quiet)
for _, e in ipairs(quiet) do
    if e == "ACHIEVEMENT_EARNED" then check("achievements keep Blizzard's banner", false) end
end
bn:RegisterEvent("BN_FRIEND_ACCOUNT_ONLINE")
check(said and "Blizzard's friend popup stays quiet, settings reloaded" or "Blizzard's friend popup is left alone",
      (bn.ears.BN_FRIEND_ACCOUNT_ONLINE == nil) == said and bn.ears.BN_FRIEND_INVITE_ADDED == true)
if said then
    _G.C_BattleNet = _G.C_BattleNet or {}
    _G.C_BattleNet.GetAccountInfoByID = function(id) return id == 7 and { accountName = "Testfriend" } or nil end
    local cvars = {}
    _G.C_CVar = _G.C_CVar or {}
    _G.C_CVar.GetCVar = function(n) return cvars[n] or "1" end
    local played = {}
    _G.SOUNDKIT = { UI_BNET_TOAST = 18019 }
    _G.PlaySound = function(id) played[#played + 1] = id end
    local function Online(...)
        ns.Toast.Clear()
        played = {}
        ns.Log.Clear()
        All("BN_FRIEND_ACCOUNT_ONLINE", ...)
        mock.advance(ns, 3, 12)
        local e = ns.Log.db.entries
        return #e, e[1] and e[1].name
    end
    local n, name = Online(7, false)
    check("a friend online is one card", n == 1 and name == "Online: Testfriend", name)
    check("  with the popup's sound, once", #played == 1 and played[1] == 18019, #played)
    ns.Toast.Clear()
    played = {}
    ns.Social.CameOnline("Guildmate")
    mock.advance(ns, 3, 12)
    check("  a guild mate's card is silent", #played == 0 and #ns.Toast.live == 1, #played)
    check("  not for the phone app, nor without their data", Online(7, true) == 0 and Online(8, false) == 0)
    cvars.showToastOnline = "0"
    check("  Blizzard's popup turned off is respected, unless Who's online is on",
          Online(7, false) == (S.On("social") and 1 or 0))
end
-- Nothing in the login may have failed along the way.
local out = ns.GetOutput and ns.GetOutput() or ""
check("nothing failed to start", not out:find("failed to start", 1, true), out:match("[^\n]*failed to start[^\n]*"))
print("DONE")

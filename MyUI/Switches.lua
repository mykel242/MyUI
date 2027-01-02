-- MyUI :: Switches.lua
-- Round 005 (Mykel): "myui should probably allow people to turn on and off
-- the myui overrides". Every place MyUI replaces or hides a piece of
-- Blizzard's chrome is one switch here. On (the default) is MyUI's way; off
-- gives that piece back to Blizzard.
--
-- A switch names the adopted frames it covers (Clear.ADOPT names) and, where
-- MyUI draws a replacement, the module that draws it. Alpha-only switches
-- apply at once; the ones that touch protected frames (the action bar, the
-- unit and group frames) apply on /reload.
--
-- /myui override lists them; /myui override <name> on|off flips one.

local ADDON, ns = ...

local Switches = {}
ns.Switches = Switches

-- tucks: MyUI draws nothing of its own there, it only puts Blizzard's away.
-- Not features, so MyUI home does not list them (Mykel, 2027-01-02: "I don't
-- think it should be here in settings"): `/myui override` still sets them.
--
-- In the order /myui override lists them. Your pet peeves first.
Switches.LIST = {
    -- The cards and the list of them: off, nothing is announced, no source
    -- listens, and Blizzard's popups are back. Closing the list is not that.
    { key = "toasts", label = "Notifications", mine = "Loot, mail, quests and gains as cards, kept in a list.",
      closed = "Cards still appear. Click to open the list." },
    { key = "quests", yields = { "!KalielsTracker", "ElvUI" }, label = "Quests", mine = "Quests, delves and dungeons in a list, progress as cards.",
      frames = { "Tracker" } },
    { key = "chat", yields = { "Prat-3.0", "Chattynator", "ElvUI" }, label = "Chat", mine = "MyUI's chat panel in place of Blizzard's.",
      frames = { "Chat", "ChatDock", "ChatButtons", "ChatSocial" }, reload = true },
    -- 2026-11-26 (Mykel, Charon): "chat and social should be separated -
    -- chat is a bigger lift to get right but social is very useful already".
    { key = "social", label = "Who's Online", mine = "Friends and guild, and a card as they come on." },
    { key = "minimap", yields = { "SexyMap", "BasicMinimap", "ElvUI" }, label = "Map", mine = "The minimap in a panel you can fold and close.",
      frames = { "Minimap", "MinimapMap" } },
    { key = "bars", yields = { "Bartender4", "Dominos", "ElvUI" }, label = "Action Bars", mine = "One row, with a page on each modifier key.",
      frames = { "MainBar", "StanceBar" }, reload = true },
    { key = "unitframes", yields = { "ShadowedUnitFrames", "UnhaltedUnitFrames", "PitBull4", "MidnightSimpleUnitFrames", "ElvUI" }, label = "Player, Target and Focus", mine = "MyUI's strips in place of Blizzard's frames.",
      units = { "PlayerFrame", "TargetFrame", "FocusFrame", "PetFrame" }, reload = true },
    { key = "group", yields = { "Cell", "Grid2", "VuhDo", "ElvUI" }, label = "Party and Raid", mine = "MyUI's group frames in place of Blizzard's.",
      units = { "PartyFrame", "CompactPartyFrame", "CompactRaidFrameContainer" },
      reload = true },
    -- From here on: Blizzard's own, put away or not.
    { key = "buffs", yields = { "ElvUI" }, label = "Buffs and Debuffs", tucks = true, mine = "Hidden until you peek. Debuffs beside the bar.",
      frames = { "Buffs", "Debuffs" } },
    { key = "castbar", yields = { "Quartz", "ElvUI" }, label = "Cast Bar", tucks = true, mine = "Hidden except while casting.",
      frames = { "CastBar" } },
    { key = "cooldowns", label = "Cooldown Manager", tucks = true, mine = "Hidden until a fight or an enemy target.",
      frames = { "WingCooldowns", "WingUtility", "WingBuffs" } },
    { key = "menu", yields = { "Bagnon", "AdiBags", "Baganator", "ElvUI" }, label = "Menu and Bags", tucks = true, mine = "Hidden until you peek.",
      frames = { "MicroMenu", "Bags" } },
    { key = "meter", yields = { "Details", "Skada", "Recount" }, label = "Damage Meter", tucks = true, mine = "Hidden until you peek.",
      frames = { "DamageMeter" } },
}

-- What a command may call them: the names on the panel.
Switches.ALIAS = { notifications = "toasts", map = "minimap", online = "social" }

Switches.BY_KEY = {}
local byFrame, byUnit = {}, {}
for _, s in ipairs(Switches.LIST) do
    Switches.BY_KEY[s.key] = s
    for _, f in ipairs(s.frames or {}) do byFrame[f] = s.key end
    for _, u in ipairs(s.units or {}) do byUnit[u] = s.key end
end

local function DB()
    if not ns.db then return {} end
    ns.db.switches = ns.db.switches or {}
    return ns.db.switches
end

-- 2026-11-26 (Mykel, Charon): "our chat panel work is too pre-alpha and we
-- should leave blizz chat enabled until later". Off unless turned on.
Switches.DEFAULT_OFF = { chat = true }

-- 2027-01-01 (Mykel: "my biggest concern is that this UI will compete with
-- addons that people can't play without"; "too weird for many"). Someone new
-- starts with the parts that sit beside any other UI; these wait to be asked
-- for. New is a database MyUI made itself (Core: start = "light"); everyone
-- who was here before keeps what they had.
-- So does everything that only tucks a piece of Blizzard's away: a minimap or
-- a bag bar gone without being asked about reads as broken.
Switches.NEW_OFF = { bars = true, unitframes = true, group = true, minimap = true, buffs = true, castbar = true,
                     cooldowns = true, menu = true, meter = true }

-- 2026-11-26 (Mykel: "ensure that MyUI is modular enough that users can
-- disable some or all of it to work with whatever addon build out they
-- feel they require"). A switch lists the addons that already do its job
-- (yields). With one of them loaded, the switch starts off -- MyUI stands
-- down -- unless the player has set it; a notification says so once.
-- Decided once a session (Switches.Standing), so an addon loaded on demand
-- later cannot flip a switch mid-session.

local function Loaded(name)
    local f = _G.C_AddOns and _G.C_AddOns.IsAddOnLoaded or _G.IsAddOnLoaded
    if type(f) ~= "function" then return false end
    local ok, loaded = pcall(f, name)
    return ok and loaded == true
end

--- Which switches stand down this session, and for which addon:
-- { key = addonName }. Worked out on first ask.
function Switches.Standing()
    if Switches.standing then return Switches.standing end
    local out = {}
    for _, s in ipairs(Switches.LIST) do
        for _, name in ipairs(s.yields or {}) do
            if Loaded(name) then out[s.key] = name break end
        end
    end
    -- Kept only once the game says every addon has loaded: asked earlier,
    -- an addon loading after MyUI would be missed for the session.
    local ready = _G.IsLoggedIn
    if type(ready) ~= "function" or ready() then Switches.standing = out end
    return out
end

--- What a switch is when the player has not set it.
function Switches.Default(key)
    if Switches.Standing()[key] then return false end
    if Switches.NEW_OFF[key] and ns.db and ns.db.start == "light" then return false end
    return not Switches.DEFAULT_OFF[key]
end

--- Is this switch on (MyUI's way)? Unknown keys are on.
function Switches.On(key)
    local v = DB()[key]
    if v == nil then return Switches.Default(key) end
    return v == true
end

--- Say once, per addon and switch, that MyUI stood down.
function Switches.Announce()
    if not ns.db then return {} end
    ns.db.stoodDown = ns.db.stoodDown or {}
    local said = {}
    for key, addon in pairs(Switches.Standing()) do
        local s = Switches.BY_KEY[key]
        if DB()[key] == nil and ns.db.stoodDown[key] ~= addon then
            ns.db.stoodDown[key] = addon
            said[#said + 1] = key
            if ns.Toast and ns.Toast.Add then
                pcall(ns.Toast.Add, "blue", ("%s is loaded: MyUI's %s is off"):format(addon, s.label),
                      1, nil, { label = "MyUI" })
            end
        end
    end
    return said
end

function Switches.OnLogin()
    -- After the toasts exist, and a moment in, so it is seen.
    C_Timer.After(3, Switches.Announce)
end

--- Does anything here use MyUI's Edit Mode layout? It places the bars and the
-- Cooldown Manager round MyUI's own; with both off Edit Mode is not touched.
function Switches.WantsLayout()
    return Switches.On("bars") or Switches.On("cooldowns")
end

--- May Clear adopt this frame (by its Clear.ADOPT name)?
function Switches.Adopts(name)
    local key = byFrame[name]
    return key == nil or Switches.On(key)
end

--- May Clear hide this Blizzard unit or group frame (by global name)?
function Switches.Hides(global)
    local key = byUnit[global]
    return key == nil or Switches.On(key)
end

--- Flip one. Returns the switch and whether it needs a /reload, or nil and
-- a reason.
function Switches.Set(key, on)
    local s = Switches.BY_KEY[key]
    if not s then return nil, ("no switch %q"):format(tostring(key)) end
    on = on and true or false
    if Switches.On(key) == on then return s, false end
    -- Stored only when it differs from the default (standing down included).
    if on == Switches.Default(key) then DB()[key] = nil else DB()[key] = on end
    if s.reload then return s, true end
    if key == "minimap" and not on and ns.Map then ns.Map.Disable() end
    -- Giving a frame back always works; taking it again only while
    -- clearing is on (/myui restore turns it all off).
    local C = ns.Clear
    for _, name in ipairs(s.frames or {}) do
        if not on then
            C.ReleaseOne(name)
        elseif C.Enabled() then
            C.AdoptOne(name)
        end
    end
    if key == "minimap" and on and ns.Map then ns.Map.Enable(true) end
    if key == "social" and ns.Social then
        if on then ns.Social.Enable(true) else ns.Social.Disable() end
    end
    if key == "toasts" and ns.Sources then
        if on then
            ns.Sources.Enable()
            ns.Center.Enable(true)
        else
            ns.Sources.Disable()
            ns.Toast.Clear()
            ns.Center.Disable()
        end
    end
    if key == "quests" and ns.Quests then
        if on then ns.Quests.Enable(true) else ns.Quests.Disable() end
    end
    -- Blizzard's buffs beside the map, or back where they were.
    if (key == "minimap" or key == "buffs") and ns.Summon then ns.Summon.Layout() end
    return s, false
end

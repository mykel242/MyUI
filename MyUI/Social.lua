-- MyUI :: Social.lua
-- Round 005 play (Mykel): "I can hear my guild mates logging in but I don't
-- have any way to check who without calling up the default UI."
--
--   * A TOAST when someone comes online -- a guild mate or a friend --
--     violet, the people hue. Several at once (a raid night) roll into one:
--     "Online: Aria, Bren +3".
--   * WHO'S ONLINE, summoned like the quest list (Summon.lua): guild and
--     friends, name and where they are; click a name to whisper.
--     Opened from the chat panel's header, its key, or /myui social.
--
-- Roster data is plain Lua; names arriving in chat events can be secret in
-- restricted content, and those are forwarded to SetText, never read.

local ADDON, ns = ...

local Scale = ns.Scale
local U = function(v) return Scale.U(v) end

local Social = {}
ns.Social = Social

-- On the summoned panels' grid (Summon.lua).
Social.ROW    = ns.Summon.ROW_H
Social.ROWS   = 10
Social.ROWS_ALL = ns.Summon.ROWS_MAX
Social.GATHER = 2.0     -- seconds online notices gather before one toast
Social.NAMES  = 2       -- names spelled out in that toast
-- The squares (round 005 play: "it could be color coordinated"): guild in
-- the guild chat's green, friends in blue.
Social.HUE = { guild = "notifGreen", friends = "notifBlue" }


local function API(path, ...) return ns.Sources.API(path, ...) end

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
-- Who is online
-- ---------------------------------------------------------------------------

local function Short(name)
    if type(name) ~= "string" or ns.Compat.IsSecret(name) then return name end
    return (name:gsub("%-.*$", ""))
end

--- Online guild members: { name, full, zone, level, guild = true }.
function Social.Guild()
    local out = {}
    local total, online = API("GetNumGuildMembers")
    total = total or 0
    for i = 1, total do
        local name, _, _, level, _, zone, _, _, isOnline = APIN("GetGuildRosterInfo", i)
        if isOnline and name then
            out[#out + 1] = { name = Short(name), full = name, zone = zone, level = level, guild = true }
        end
        if online and #out >= online then break end
    end
    return out
end

--- Online friends, character and Battle.net: { name, full, zone, bnet }.
function Social.Friends()
    local out = {}
    for i = 1, API("C_FriendList.GetNumFriends") or 0 do
        local f = API("C_FriendList.GetFriendInfoByIndex", i)
        if type(f) == "table" and f.connected and f.name then
            out[#out + 1] = { name = Short(f.name), full = f.name, zone = f.area, level = f.level,
                              class = f.guid and select(2, API("GetPlayerInfoByGUID", f.guid)) or nil }
        end
    end
    for i = 1, API("BNGetNumFriends") or 0 do
        local a = API("C_BattleNet.GetFriendAccountInfo", i)
        local g = type(a) == "table" and a.gameAccountInfo
        if type(g) == "table" and g.isOnline then
            out[#out + 1] = { name = a.accountName, bnet = a.accountName,
                              character = g.clientProgram == "WoW" and g.characterName or nil, realm = g.realmName,
                              class = g.clientProgram == "WoW" and g.classFilename or nil, client = g.clientProgram,
                              zone = g.clientProgram == "WoW" and g.areaName or g.richPresence }
        end
    end
    return out
end

-- ---------------------------------------------------------------------------
-- Toasts: "Online: Aria, Bren +3"
-- ---------------------------------------------------------------------------

Social.pending = {}

-- The picture on the card (Mykel, 2027-01-02: "better than a mail icon"; a
-- friend's own, "the guild emblem" for a guild mate who is not one). A friend
-- in WoW: their class. In another game or the app: its icon. Not known:
Social.ICON        = "Interface\\Icons\\INV_Misc_GroupLooking"
Social.ICON_FRIEND = "Interface\\FriendsFrame\\Battlenet-Portrait"

local function Same(a, b)
    return type(a) == "string" and not ns.Compat.IsSecret(a) and Short(a) == b
end

--- The friend of this name, character or account; nil for none online.
function Social.Friend(name)
    for _, f in ipairs(Social.Friends()) do
        if Same(f.name, name) or Same(f.character, name) then return f end
    end
end

--- How a card for these names looks: the first friend's, or the guild's.
-- friend: some of them came by the friends list. Returns the look, and the
-- game whose icon is to be asked for.
function Social.Look(names, friend)
    for _, name in ipairs(names) do
        local f = Social.Friend(name)
        if f then
            local class = f.class
            if type(class) == "string" and not ns.Compat.IsSecret(class) then
                return { icon = "Interface\\Icons\\ClassIcon_" .. class }
            end
            return { icon = Social.ICON_FRIEND }, f.client
        end
    end
    if friend then return { icon = Social.ICON_FRIEND } end
    return { icon = Social.ICON, guild = API("IsInGuild") == true or nil }
end

function Social.Flush()
    local names, sound = Social.pending, Social.sound
    local look, client = Social.Look(names, sound ~= nil)
    look.label, look.sound = "Online", sound
    Social.sound = nil
    Social.pending = {}
    Social.gathering = false
    if #names == 0 then return nil end
    local shown = {}
    for i = 1, math.min(#names, Social.NAMES) do shown[i] = names[i] end
    local text = "Online: " .. table.concat(shown, ", ")
    if #names > Social.NAMES then text = text .. (" +%d"):format(#names - Social.NAMES) end
    local item = ns.Toast.Add("violet", text, 1, nil, look)
    -- A game's icon comes when the client has it.
    local sizes = _G.Enum and _G.Enum.TitleIconVersion
    if item and sizes and type(client) == "string" and not ns.Compat.IsSecret(client) then
        API("C_Texture.GetTitleIconTexture", client, sizes.Medium, function(ok, texture)
            if ok and texture then
                item.icon, item.whole = texture, true
                ns.Toast.Repaint()
            end
        end)
    end
    return text
end

--- Someone came online. Secret names are not spelled (they cannot be
-- joined into a string); they still count.
-- sound: a SOUNDKIT name for the card they end up on.
function Social.CameOnline(name, sound)
    Social.sound = sound or Social.sound
    if ns.Compat.IsSecret(name) or type(name) ~= "string" then name = "someone" end
    Social.pending[#Social.pending + 1] = Short(name)
    if not Social.gathering then
        Social.gathering = true
        C_Timer.After(Social.GATHER, Social.Flush)
    end
    Social.Changed()
end

local onlinePattern
local function OnlinePattern()
    if onlinePattern == nil then
        local fmt = _G.ERR_FRIEND_ONLINE_SS
        onlinePattern = type(fmt) == "string" and ns.Sources.ToPattern(fmt) or false
    end
    return onlinePattern
end

--- "|Hplayer:Aria|h[Aria]|h has come online." -- guild mates and friends.
function Social.OnSystem(text)
    if type(text) ~= "string" or ns.Compat.IsSecret(text) then return nil end
    local pat = OnlinePattern()
    if not pat then return nil end
    local a, b = text:match(pat)
    local name = b or a
    if name then Social.CameOnline(name) end
    return name
end

-- ---------------------------------------------------------------------------
-- The panel
-- ---------------------------------------------------------------------------

local panel, rows = nil, {}

local function Row(i)
    local r = CreateFrame("Button", nil, panel)
    r:SetHeight(U(Social.ROW))
    local pad = ns.Summon.PAD
    local top = ns.Summon.Top(true) + (i - 1) * U(Social.ROW)
    r:SetPoint("TOPLEFT", panel, "TOPLEFT", U(pad), -top)
    r:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -U(pad), -top)
    r.dot = ns.Summon.Dot(r)
    r.dot:SetPoint("LEFT")
    r.zone = ns.Theme.Text(r, 10, "textDim", "RIGHT")
    r.zone:SetPoint("RIGHT")
    r.zone:SetWidth(U(130))
    r.zone:SetWordWrap(false)
    r.name = ns.Theme.Text(r, 11, "textPrimary", "LEFT")
    r.name:SetPoint("LEFT", r.dot, "RIGHT", U(ns.Summon.GAP), 0)
    r.name:SetPoint("RIGHT", r.zone, "LEFT", -U(8), 0)
    r.name:SetWordWrap(false)
    r:SetScript("OnClick", function(self) if self.who then Social.Whisper(self.who) end end)
    ns.Theme.Hover(r, 2)
    r:EnableMouse(false)
    r:Hide()
    return r
end

local function SetMouse(on)
    local h = panel and panel.__header
    if not h then return end
    ns.Summon.Mouse(panel, on)
    for _, r in ipairs(rows) do r:EnableMouse(on and r.who ~= nil) end
end

function Social.Build()
    if panel then return panel end
    panel = CreateFrame("Frame", "MyUISocial", UIParent)
    ns.Summon.Depth(panel)
    panel:SetWidth(U(ns.Summon.WIDTH))
    -- Docked down the right, under the quest list (Summon.Layout).
    local d = ns.Summon.DOCK.right
    panel:SetPoint(d.point, UIParent, d.point, U(d.x), U(d.y))
    local header = ns.Summon.Chrome(panel, "Who's Online")
    -- Filters, as in the other panels: all, guild, friends.
    panel.chips = ns.Summon.Filters(panel, {
        { key = nil, label = "All" },
        { key = "guild", hue = Social.HUE.guild, label = "guild" },
        { key = "friends", hue = Social.HUE.friends, label = "friends" },
    }, function(g) if Social.filter == g then Social.Filter(nil) else Social.Filter(g) end end)
    ns.Summon.Footer(panel, nil, nil, function() Social.expanded = not Social.expanded; Social.Refresh() end)
    for i = 1, Social.ROWS_ALL do rows[i] = Row(i) end
    panel:Hide()
    Social.panel, Social.rows = panel, rows
    Social.summon = ns.Summon.Attach({
        key = "social", title = "Who's Online", summary = function()
            -- Friends first: they are who you look for. A friend in the
            -- guild counts as both.
            local _, all, n = Social.Lines()
            if all == 0 then return "Nobody", "textDim" end
            local says = {}
            if n.friends > 0 then says[1] = ("%d friend%s"):format(n.friends, n.friends == 1 and "" or "s") end
            if n.guild > 0 then says[#says + 1] = ("%d guild"):format(n.guild) end
            return table.concat(says, ", ")
        end, frame = panel, header = header, dock = "right", order = 2,
        refresh = function() Social.Refresh() end,
        rowH = function() return U(Social.ROW) end,
        want = function() return math.min(#(Social.Lines()), Social.ROWS_ALL) end,
        prefer = function() return Social.ROWS end,
        expanded = function() return Social.expanded end,
        show = function()
            Social.open = true
            -- Ask the server for a fresh roster; GUILD_ROSTER_UPDATE repaints.
            API("C_GuildInfo.GuildRoster")
            Social.Refresh()
            panel:Show()
            SetMouse(true)
        end,
        hide = function()
            Social.open = false
            Social.filter = nil
            SetMouse(false)
            panel:Hide()
        end,
    })
    return panel
end

--- Guild first, then friends, each marked with its group; the filter
-- keeps one. Returns the lines, how many are online in all, and the counts.
-- A name that can be compared: nil for a secret one.
local function Plain(s)
    if ns.Compat.IsSecret(s) or type(s) ~= "string" or s == "" then return nil end
    return s
end

--- Is this friend one of the guild members listed above them? The realm
-- settles two characters of one name, where both sides give it.
function Social.InGuild(friend, guild)
    local name = Plain(friend.character) or (not friend.bnet and Plain(friend.name)) or nil
    if not name then return false end
    local realm = Plain(friend.realm) or (not friend.bnet and Plain(friend.full) or ""):match("%-(.+)$")
    for _, g in ipairs(guild) do
        if Plain(g.name) == name then
            local theirs = (Plain(g.full) or ""):match("%-(.+)$")
            if not realm or not theirs or realm:gsub("[%s%-']", "") == theirs:gsub("[%s%-']", "") then return true end
        end
    end
    return false
end

function Social.Lines()
    local lines = {}
    local guild, friends = Social.Guild(), Social.Friends()
    -- A friend who is also in the guild is one person: one line in the whole
    -- list, and still a friend under the friends filter.
    local others = {}
    for _, f in ipairs(friends) do
        if not Social.InGuild(f, guild) then others[#others + 1] = f end
    end
    local counts = { all = #guild + #others, guild = #guild, friends = #friends }
    if Social.filter ~= "friends" then
        for _, g in ipairs(guild) do g.group = "guild"; lines[#lines + 1] = g end
    end
    if Social.filter ~= "guild" then
        for _, f in ipairs(Social.filter == "friends" and friends or others) do f.group = "friends"; lines[#lines + 1] = f end
    end
    return lines, counts.all, counts
end

function Social.Filter(group)
    Social.filter = group
    Social.Refresh()
    return Social.filter
end

function Social.Refresh()
    if not panel then return end
    local lines, n, counts = Social.Lines()
    local chosen = ns.Summon.PaintFilters(panel, counts, Social.filter)
    panel.__header.title:SetText(chosen and ("Who's Online \194\183 " .. chosen) or "Who's Online")
    local cap = math.min(ns.Summon.Rows(Social.summon, Social.expanded and Social.ROWS_ALL or Social.ROWS),
                         Social.ROWS_ALL)
    local shown = math.min(#lines, cap)
    local off = ns.Summon.Scroll(Social.summon, #lines, cap, Social.filter)
    for i, r in ipairs(rows) do
        local l = lines[i + off]
        if l and i <= shown then
            ns.Guard.Send(r.name, "SetText", l.name)
            ns.Theme.Ink(r.name, "textPrimary")
            ns.Guard.Send(r.zone, "SetText", l.zone or "")
            r.dot:SetHue(Social.HUE[l.group])
            r.dot:Show()
            r.who = l
            r:Show()
        else
            r.who = nil
            r:Hide()
        end
    end
    if #lines == 0 then
        rows[1].name:SetText(n == 0 and "Nobody online" or "Nobody here")
        ns.Theme.Ink(rows[1].name, "textDim")
        rows[1].zone:SetText("")
        rows[1].dot:Hide()
        rows[1]:Show()
        shown = 1
    end
    local footer = ns.Summon.PaintMore(panel, math.max(0, #lines - cap), Social.expanded)
    SetMouse(Social.open == true)
    panel:SetHeight(ns.Summon.Height(shown * U(Social.ROW), true, footer))
    if Social.summon and Social.summon.open then ns.Summon.Layout() end
end

--- Whisper them: a character by name, a Battle.net friend through
-- Blizzard's own Battle.net tell.
function Social.Whisper(who)
    if who.bnet then
        local tell = _G.ChatFrameUtil and _G.ChatFrameUtil.SendBNetTell or _G.ChatFrame_SendBNetTell
        if type(tell) == "function" then pcall(tell, who.bnet) end
        return "bnet"
    end
    ns.Chat.Open(("/w %s "):format(tostring(who.full or who.name)))
    return "whisper"
end

function Social.Open()
    if ns.Switches and not ns.Switches.On("social") then return false end
    Social.Build()
    return Social.summon:Open()
end

function Social.Toggle()
    if Social.open then Social.summon:Close("asked") return false end
    return Social.Open()
end

-- ---------------------------------------------------------------------------
-- Events
-- ---------------------------------------------------------------------------

--- Someone came or went: the list, or its bar.
function Social.Changed()
    if Social.open then Social.Refresh() else ns.Summon.PaintBar(Social.summon) end
end

Social.EVENTS = {
    CHAT_MSG_SYSTEM = function(text) Social.OnSystem(text) end,
    -- Battle.net friends are announced by the notifications (Sources.lua).
    GUILD_ROSTER_UPDATE = function() Social.Changed() end,
    FRIENDLIST_UPDATE = function() Social.Changed() end,
    BN_FRIEND_INFO_CHANGED = function() Social.Changed() end,
}

function Social.OnLogin()
    if ns.Switches and not ns.Switches.On("social") then return end
    Social.Enable()
end

--- Its own switch, applied at once: on builds and listens, off listens to
-- nothing.
function Social.Enable(show)
    local d = Social.driver
    if not d then
        d = CreateFrame("Frame", "MyUISocialDriver", UIParent)
        d:SetScript("OnEvent", function(_, event, ...)
            local fn = Social.EVENTS[event]
            if fn then fn(...) end
        end)
        Social.driver = d
    end
    for event in pairs(Social.EVENTS) do pcall(d.RegisterEvent, d, event) end
    Social.Build()
    if show then Social.summon:Present() end
end

function Social.Disable()
    if Social.driver then Social.driver:UnregisterAllEvents() end
    Social.pending, Social.sound = {}, nil
    if Social.summon then Social.summon:Close("asked") end      -- folded too
end

function _G.MyUI_Social() Social.Toggle() end
_G.BINDING_NAME_MYUI_SOCIAL = "Toggle Who's Online"

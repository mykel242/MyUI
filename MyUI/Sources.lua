-- MyUI :: Sources.lua
-- SPEC.md 6, "What feeds it". Round 002's seven sources plus whispers, five hues.
--
-- Phase 3 shipped /myui notify as the source and flagged the real ones as an
-- open design question (C1). The amendment answers it with an event table, and
-- this is that table wired up. /myui notify stays -- the acceptance test needs
-- eight notifications on demand and no real source can be made to fire eight
-- times in a row.
--
-- NOTHING IN THIS FILE IS PROTECTED, AND THAT IS WORTH SAYING OUT LOUD.
-- RULES.md governs unit and cooldown values. Item quality, free bag slots,
-- durability percentages and mail flags are ordinary Lua, and the amended
-- RULES says so explicitly because over-applying the rules produces worse code
-- rather than safer code. So this file compares and filters freely. The one
-- standing constraint is the last line of SPEC 6's table: no source may be
-- added that reads a unit value. If one ever needs to, it does not belong here.
--
-- The hues are not one-per-source. Four of them mean SOMETHING HAPPENED; orange
-- means SOMETHING WANTS YOU.

local ADDON, ns = ...

local Sources = {}
ns.Sources = Sources

-- ---------------------------------------------------------------------------
-- Defensive API access
-- ---------------------------------------------------------------------------
-- Every reader below goes through this, and the reason is on the record: on
-- 12.1 a misremembered API name returns nil in the game while every offline
-- test passes, because the mock encodes the same wrong assumption. That has
-- happened three times on this project, C_CurveUtil being the last.
--
-- The events SPEC 6 names are stable and cheap to trust. The readers that turn
-- an event into a NAME are not all APIs this project has run. So a source whose
-- API is missing goes quiet -- it still posts the row, with a fallback name --
-- instead of erroring on login and taking the rest of the addon with it.

--- Call a global or namespaced function if it exists. Returns nil if it does
-- not, or if it throws.
local function API(path, ...)
    local fn = _G
    for part in path:gmatch("[^.]+") do
        if type(fn) ~= "table" then
            return nil
        end
        fn = fn[part]
    end
    if type(fn) ~= "function" then
        return nil
    end
    local ok, a, b, c = pcall(fn, ...)
    if not ok then
        return nil
    end
    return a, b, c
end

Sources.API = API

-- ---------------------------------------------------------------------------
-- Settings
-- ---------------------------------------------------------------------------
-- SPEC 6: "Defaults -- loot at uncommon and above; durability at 20%; bag
-- notice at zero free slots. All three are saved variables."

Sources.DEFAULTS = {
    lootQuality = 2,      -- Enum.ItemQuality.Uncommon
    durability  = 0.20,
    bagFree     = 0,
}

function Sources.Setting(name)
    local db = ns.db and ns.db.sources
    if db and type(db[name]) == "number" then
        return db[name]
    end
    return Sources.DEFAULTS[name]
end

-- ---------------------------------------------------------------------------
-- The stream rule
-- ---------------------------------------------------------------------------
-- SPEC 6: "one row per event, never a stream (a full bag says so once, not on
-- every BAG_UPDATE)".
--
-- Two different mechanisms, because there are two different shapes of noise:
--
--   LATCH -- for a CONDITION. Bag full, low durability and pending mail are
--   states, not events, and their events fire whenever anything in the bag,
--   the gear or the mailbox changes. A latch speaks on the way in and stays
--   quiet until the condition clears, so a full bag says so once.
--
--   BURST -- for an EVENT that arrives in streams. Currency and reputation
--   fire over and over for one action, so the first after a quiet stretch
--   speaks and the rest refresh the dot it already owns. Every one is logged.
--
-- There used to be a third, a plain COALESCE window, and it existed for one
-- source: quest objectives. UNIT_QUEST_LOG_CHANGED fires several times for one
-- objective advancing and carries no quest id, so the row could never be named
-- or rolled up -- it just said "Objective". That source is dropped rather than
-- tuned, and the window went with it. It was the only row on the rail that
-- could not say what it was about.

Sources.latched = {}

--- Report a condition. Posts a row only on the transition into it.
local function Latch(key, active, kind, name, look)
    if active then
        if not Sources.latched[key] then
            Sources.latched[key] = true
            ns.Toast.Add(kind, name, 1, nil, look)
            return true
        end
    else
        Sources.latched[key] = nil
    end
    return false
end

Sources.Latch = Latch

-- ---------------------------------------------------------------------------
-- Bursts -- leading edge only
-- ---------------------------------------------------------------------------
-- Currency and reputation are the noisy ones, and the reason to show them in
-- real time is narrow: you clicked something and you want to see that it
-- worked. The gain you feel you caused is the FIRST one after a quiet stretch.
-- The eight behind it are the system talking to itself.
--
-- So a source that has been quiet announces, and a source already streaming
-- refreshes the dot it already owns. Every single gain still reaches the log,
-- including the ones nothing was said about -- the aggregate stays exact even
-- though the rail only ever showed one row.
Sources.QUIET = 20.0

local bursts = {}
Sources.bursts = bursts

--- Announce on the leading edge, roll up on the trailing one.
-- Returns true when it spoke.
local function Burst(key, kind, name, count, look)
    local now = ns.Reveal.Now()
    local b = bursts[key]

    if b and b.item and (now - b.at) < Sources.QUIET then
        b.at = now
        ns.Toast.Bump(b.item, count)
        return false
    end

    local item = ns.Toast.Add(kind, name, count, nil, look)
    bursts[key] = { at = now, item = item }
    return true
end

Sources.Burst = Burst

-- ---------------------------------------------------------------------------
-- Blue -- loot received
-- ---------------------------------------------------------------------------

--- Pull an item out of a chat message. Returns id, name, count.
-- The count is matched AFTER the link's closing tag, because item names
-- themselves contain things like "x2" and matching anywhere finds those first.
function Sources.ParseLoot(text)
    if type(text) ~= "string" then
        return nil
    end
    local id = tonumber(text:match("|Hitem:(%d+)"))
    local name = text:match("|h%[(.-)%]|h")
    if not name then
        return nil
    end
    local count = tonumber(text:match("|h|r%s*[xX](%d+)")) or 1
    return id, name, count
end

-- CHAT_MSG_LOOT fires for the whole group, so a raid would otherwise fill the
-- rail with other people's drops. arg12 is the looter's GUID -- an identifier,
-- not a unit value, and nothing in RULES governs it -- which makes the filter
-- one comparison instead of a set of localized message patterns.
--
-- The fallback matters more than it looks: if the GUID is ever absent we cannot
-- tell whose loot it is, and guessing wrong in a raid is the noisy direction.
-- So no GUID means the localized "you receive" patterns decide, and if those
-- are missing too the message is dropped rather than posted.
local SELF_PATTERNS

local function BuildSelfPatterns()
    if SELF_PATTERNS then
        return SELF_PATTERNS
    end
    SELF_PATTERNS = {}
    for _, key in ipairs({ "LOOT_ITEM_SELF", "LOOT_ITEM_SELF_MULTIPLE",
                           "LOOT_ITEM_PUSHED_SELF", "LOOT_ITEM_PUSHED_SELF_MULTIPLE" }) do
        local fmt = _G[key]
        if type(fmt) == "string" then
            -- "You receive loot: %s." -> a pattern anchored at the start.
            local pattern = fmt:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
                               :gsub("%%%%s", ".-")
                               :gsub("%%%%d", "%%d+")
            SELF_PATTERNS[#SELF_PATTERNS + 1] = "^" .. pattern
        end
    end
    return SELF_PATTERNS
end

function Sources.IsSelfLoot(text, guid)
    local mine = API("UnitGUID", "player")
    if guid and mine then
        return guid == mine
    end
    for _, pattern in ipairs(BuildSelfPatterns()) do
        if type(text) == "string" and text:match(pattern) then
            return true
        end
    end
    return false
end

-- The words for the threshold (/myui loot), and Enum.ItemQuality.
Sources.LOOT_WORDS = { white = 1, common = 1, green = 2, uncommon = 2, blue = 3, rare = 3 }
Sources.LOOT_NAMES = { "white", "green", "blue" }
Sources.TRADEGOODS = 7      -- Enum.ItemClass.Tradegoods

--- Something crafts are made of? Its class says so at once; the reagent flag
-- (GetItemInfo's 17th return) catches the ones filed elsewhere, once cached.
function Sources.IsMaterial(id)
    local I = _G.C_Item
    if type(I) ~= "table" then return false end
    if type(I.GetItemInfoInstant) == "function" then
        local ok, class = pcall(function() return (select(6, I.GetItemInfoInstant(id))) end)
        if ok and class == Sources.TRADEGOODS then return true end
    end
    if type(I.GetItemInfo) == "function" then
        local ok, reagent = pcall(function() return (select(17, I.GetItemInfo(id))) end)
        if ok and reagent == true then return true end
    end
    return false
end

--- What to do with a looted item: "speak", "log" (the history only), or nil.
-- 2027-01-01 (Mykel, gathering: toasts for two green herbs and none for a
-- white serum looted with them, nor a line in the history). White and up is
-- always written down. What speaks is the threshold's, SPEC 6's uncommon by
-- default -- and there, white crafting materials too: they are what gathering
-- is for. Grey is junk everywhere.
function Sources.LootVerdict(id)
    -- Unknown quality. Post it: a missed drop is worse than a dull row, and
    -- this only happens when the item API is unavailable.
    local quality = id and API("C_Item.GetItemQualityByID", id)
    if type(quality) ~= "number" then return "speak" end
    local least = Sources.Setting("lootQuality")
    if quality >= least then return "speak" end
    if quality < 1 then return nil end
    if least == 2 and Sources.IsMaterial(id) then return "speak" end
    return "log"
end

--- Set the threshold by word. Returns the word, or nil.
function Sources.SetLoot(word)
    local q = Sources.LOOT_WORDS[word]
    if not q or not ns.db then return nil end
    ns.db.sources = ns.db.sources or {}
    ns.db.sources.lootQuality = q
    return Sources.LOOT_NAMES[q]
end

--- How an item's toast looks: its own icon, and its quality. Where the client
-- has not loaded the item yet, its link still says the quality.
function Sources.ItemLook(id, link)
    local quality = id and API("C_Item.GetItemQualityByID", id)
    if type(quality) ~= "number" then
        quality = type(link) == "string" and not ns.Compat.IsSecret(link) and tonumber(link:match("|cnIQ(%d+):")) or nil
    end
    return { icon = id and API("C_Item.GetItemIconByID", id) or nil, quality = quality }
end

local function OnLoot(text, guid)
    if not Sources.IsSelfLoot(text, guid) then
        return
    end
    local id, name, count = Sources.ParseLoot(text)
    if not name then
        return
    end
    local verdict = Sources.LootVerdict(id)
    if verdict == "speak" then
        ns.Toast.Add("blue", name, count, nil, Sources.ItemLook(id, text))
    elseif verdict == "log" then
        ns.Toast.Note("blue", name, count, nil, Sources.ItemLook(id, text))
    end
end

local function OnRollWon(link, quantity)
    local id, name, count = Sources.ParseLoot(link)
    if not name then
        return
    end
    ns.Toast.Add("blue", name, tonumber(quantity) or count, nil, Sources.ItemLook(id, link))
end

-- ---------------------------------------------------------------------------
-- Amber -- quests
-- ---------------------------------------------------------------------------

local function QuestName(questID, fallback)
    local title = API("C_QuestLog.GetTitleForQuestID", questID)
    if type(title) == "string" and title ~= "" then
        return title
    end
    return fallback
end

-- ---------------------------------------------------------------------------
-- Green -- currency and reputation
-- ---------------------------------------------------------------------------

local function OnCurrency(currencyID, quantity, quantityChange)
    -- Only gains. CURRENCY_DISPLAY_UPDATE also fires on spending, and a rail
    -- that announces what you just paid is a different feature.
    if type(quantityChange) ~= "number" or quantityChange <= 0 then
        return
    end
    local info = API("C_CurrencyInfo.GetCurrencyInfo", currencyID)
    local name = type(info) == "table" and info.name or "Currency"
    -- Keyed per currency: earning two different ones is two things happening,
    -- and only a repeat of the SAME one is a stream.
    Burst("currency:" .. tostring(currencyID), "green", name, quantityChange,
          { icon = type(info) == "table" and info.iconFileID or nil })
end

--- Turn a client format string into a Lua pattern whose one capture is the
-- first %s. Any later specifier -- %d for the amount, %.1f for an achievement
-- bonus -- becomes a plain wildcard, because only the faction is wanted.
--
-- Specifiers are swapped for control-character sentinels BEFORE escaping, so
-- the escaper cannot mangle the % that starts them. Doing it the other way
-- round is the obvious version and it does not survive "%.1f".
function Sources.ToPattern(fmt)
    if type(fmt) ~= "string" then
        return nil
    end
    local captured = false
    local marked = fmt:gsub("%%[%-%+ #0]*%d*%.?%d*([diouxXeEfgGqscaA])", function(kind)
        if kind == "s" and not captured then
            captured = true
            return "\1"
        end
        return "\2"
    end)
    if not captured then
        return nil
    end
    local escaped = marked:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
    return (escaped:gsub("\1", "(.-)"):gsub("\2", ".-"))
end

-- Every FACTION_STANDING_INCREASED* format string the client ships, as
-- patterns.
--
-- FOUND IN GAME: the first version named exactly one global,
-- FACTION_STANDING_INCREASED, and the rail drew "Reputation" -- the fallback --
-- instead of the faction. The client ships several forms (bonus, account-wide,
-- generic, and whatever a future patch adds), GlobalStrings.lua is not in the
-- reference dump, and the addon is not localized. So the variants are found
-- rather than listed: scanning is the only version that is right without being
-- able to check.
local FACTION_PATTERNS

function Sources.FactionPatterns()
    if FACTION_PATTERNS then
        return FACTION_PATTERNS
    end
    FACTION_PATTERNS = {}
    -- pcall'd whole: this walks every global the client has, and one forbidden
    -- object in there must not take the rail down with it.
    pcall(function()
        for key, value in pairs(_G) do
            if type(key) == "string" and type(value) == "string"
               and key:find("^FACTION_STANDING_INCREASED") then
                local pattern = Sources.ToPattern(value)
                if pattern then
                    FACTION_PATTERNS[#FACTION_PATTERNS + 1] = pattern
                end
            end
        end
    end)
    -- Longest first. Several forms match the same message and the longer one is
    -- the more specific; without an order the winner comes out of pairs().
    table.sort(FACTION_PATTERNS, function(a, b) return #a > #b end)
    return FACTION_PATTERNS
end

--- Faction name out of whichever "reputation increased" line the client sent.
-- Falls back to nil rather than the whole sentence, which is 11pt in a
-- 160-wide row and would simply not fit.
function Sources.ParseFaction(text)
    if type(text) ~= "string" then
        return nil
    end
    for _, pattern in ipairs(Sources.FactionPatterns()) do
        local name = text:match(pattern)
        if name and name ~= "" then
            return name
        end
    end
    return nil
end

local function OnReputation(text)
    local faction = Sources.ParseFaction(text) or "Reputation"
    Burst("reputation:" .. faction, "green", faction, nil, { label = "Reputation" })
end

-- ---------------------------------------------------------------------------
-- Orange -- something wants you
-- ---------------------------------------------------------------------------

--- Free slots across the carried bags. Ordinary arithmetic on ordinary values.
function Sources.FreeBagSlots()
    local first = _G.BACKPACK_CONTAINER or 0
    local last  = _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS or 4
    -- Charon play: "a bags full notification every log in and my bags are
    -- not full". At login the client answers 0 free for bags it has not
    -- loaded yet -- 0 free of 0 slots. Only bags with slots count, and no
    -- slots at all is "no data", not "full".
    local free, slots = 0, 0
    for bag = first, last do
        local size = API("C_Container.GetContainerNumSlots", bag)
        local n = API("C_Container.GetContainerNumFreeSlots", bag)
        if type(size) == "number" and size > 0 and type(n) == "number" then
            slots = slots + size
            free = free + n
        end
    end
    if slots == 0 then
        return nil
    end
    return free
end

-- Equipped slots that can carry durability. 1..18 is head through off-hand;
-- the readers return nil for the ones that cannot wear out, so the loop does
-- not need to know which those are.
local DURABILITY_SLOTS = 18

--- The worst durability fraction among equipped items, or nil if nothing is
-- readable. Nil is deliberately different from 1.0: "no data" must not latch
-- the warning off.
function Sources.WorstDurability()
    local worst
    for slot = 1, DURABILITY_SLOTS do
        local current, maximum = API("GetInventoryItemDurability", slot)
        if type(current) == "number" and type(maximum) == "number" and maximum > 0 then
            local fraction = current / maximum
            if worst == nil or fraction < worst then
                worst = fraction
            end
        end
    end
    return worst
end

-- Charon play, again: "I still see Bags full" at login, with 58 free a few
-- minutes later. Slot counts can arrive before the items do, so one full
-- reading is not believed: it has to still be full BAG_CONFIRM seconds later.
-- Emptying a bag clears the latch at once; only speaking waits.
Sources.BAG_CONFIRM = 3

local function BagFull()
    local free = Sources.FreeBagSlots()
    if free == nil then
        return nil
    end
    return free <= Sources.Setting("bagFree")
end

local bagChecking = false

local function OnBagUpdate()
    local full = BagFull()
    if full == nil then
        return
    end
    if not full or Sources.latched.bagFull then
        Latch("bagFull", full, "orange", "Bags full")
        return
    end
    if bagChecking then
        return
    end
    bagChecking = true
    C_Timer.After(Sources.BAG_CONFIRM, function()
        bagChecking = false
        local still = BagFull()
        if still ~= nil then
            Latch("bagFull", still, "orange", "Bags full")
        end
    end)
end

local function OnDurability()
    local worst = Sources.WorstDurability()
    if worst == nil then
        return
    end
    Latch("durability", worst <= Sources.Setting("durability"), "orange", "Gear worn")
end

local MAIL = { label = "Mail", icon = "Interface\\Icons\\INV_Letter_15" }

local function OnMail()
    local has = API("HasNewMail")
    if has == nil then
        -- The event itself is the signal when the reader is unavailable. It
        -- only fires on a change, so this is still one row, not a stream.
        ns.Toast.Add("orange", "New mail", 1, nil, MAIL)
        return
    end
    Latch("mail", has and true or false, "orange", "New mail", MAIL)
end

-- ---------------------------------------------------------------------------
-- Violet -- whispers
-- ---------------------------------------------------------------------------
-- The ONE source here whose payload can be protected: CHAT_MSG_WHISPER and
-- CHAT_MSG_BN_WHISPER are SecretInChatMessagingLockdown (ChatInfoDocumentation,
-- 12.1.5), so in an encounter the sender arrives secret. Asking whether it is
-- secret is introspection, not inspection; past that it is never compared,
-- concatenated or written to the log. A secret sender toasts as "Whisper",
-- and the message text is never read at all -- chat shows it, not a toast.
--
-- sub carries what a click needs to answer: a character name for /w. A
-- Battle.net sender is an encoded string that /w cannot take, so it carries
-- nothing and the click falls back to /r.

function Sources.WhisperName(sender)
    if sender == nil or ns.Compat.IsSecret(sender) or type(sender) ~= "string" or sender == "" then
        return nil
    end
    return sender
end

local function OnWhisper(sender, isCharacter)
    local name = Sources.WhisperName(sender)
    ns.Toast.Add("violet", name or "Whisper", 1, (isCharacter and name) or nil)
end

-- ---------------------------------------------------------------------------
-- Wiring
-- ---------------------------------------------------------------------------
-- SPEC 6's event table, verbatim. Kept as data rather than a chain of
-- elseifs so a test can assert every event in the spec is registered and no
-- event outside it is.

-- ---------------------------------------------------------------------------
-- Blizzard's own alerts (SPEC 6 amendment)
-- ---------------------------------------------------------------------------
-- 2027-01-01 (Mykel: "I also get this random blizzard toast sometimes" --
-- "You received 20 Coffer Key Shards", over the unit stack, beside MyUI's
-- own). AlertFrame stops hearing the events MyUI says itself; every other
-- alert (mounts, pets, toys, recipes, dungeon rewards ...) is left alone.
-- UnregisterEvent is the client's own function: nothing of Blizzard's runs
-- changed. Events as of AlertFrames.lua, 12.1.7.71586.
-- Achievements keep Blizzard's banner (Mykel, 2027-01-01).
Sources.QUIETED = { "SHOW_LOOT_TOAST", "LOOT_ITEM_ROLL_WON", "QUEST_TURNED_IN" }
Sources.FRIEND_ONLINE = "BN_FRIEND_ACCOUNT_ONLINE"

function Sources.QuietBlizzard()
    Sources.QuietFriends()
    local f = _G.AlertFrame
    if type(f) ~= "table" or type(f.UnregisterEvent) ~= "function" then return 0 end
    Sources.quieted = true
    for _, event in ipairs(Sources.QUIETED) do f:UnregisterEvent(event) end
    return #Sources.QUIETED
end

--- Notifications off: Blizzard's popups say these again. AlertFrame listens to
-- all of them always; the friend popup only where its two settings ask for it.
function Sources.UnquietBlizzard()
    if not Sources.quieted then return end
    Sources.quieted = nil
    local f = _G.AlertFrame
    for _, event in ipairs(Sources.QUIETED) do f:RegisterEvent(event) end
end

function Sources.UnquietFriends()
    if not Sources.friendsQuiet then return end
    Sources.friendsQuiet = nil
    if Sources.FriendPopup() then _G.BNToastFrame:RegisterEvent(Sources.FRIEND_ONLINE) end
end

--- Do Blizzard's settings ask for the friend popup?
function Sources.FriendPopup()
    for _, cvar in ipairs({ "showToastWindow", "showToastOnline" }) do
        if API("C_CVar.GetCVar", cvar) == "0" then return false end
    end
    return true
end

--- The Battle.net popup stops saying "online"; its requests, invitations and
-- the rest stay. BNToastFrame registers again when its variables load and
-- whenever its settings change (BNet.lua, 12.1.7.71586), in no promised order
-- with the login, so each registration is followed by taking it back.
function Sources.QuietFriends()
    local f = _G.BNToastFrame
    if type(f) ~= "table" or type(f.UnregisterEvent) ~= "function" then return end
    Sources.friendsQuiet = true
    f:UnregisterEvent(Sources.FRIEND_ONLINE)
    if not Sources.friendsHooked and type(_G.hooksecurefunc) == "function" then
        Sources.friendsHooked = true
        hooksecurefunc(f, "RegisterEvent", function(self, event)
            if Sources.friendsQuiet and event == Sources.FRIEND_ONLINE then self:UnregisterEvent(event) end
        end)
    end
end

--- A Battle.net friend came online. Said here, not by Who's online, so it
-- holds with that switch off. Blizzard's own rules: not for the phone app, not
-- without the account's data, and not for someone who turned that popup off --
-- unless they have Who's online on, which asks for it.
function Sources.OnFriendOnline(id, companion)
    if companion or not (ns.Social and ns.Social.CameOnline) then return end
    if not (ns.Switches and ns.Switches.On("social")) and not Sources.FriendPopup() then return end
    local a = API("C_BattleNet.GetAccountInfoByID", id)
    if type(a) == "table" then 
        -- With the popup's own sound (Mykel, 2027-01-01). Only these: nothing
        -- of Blizzard's was silenced for guild mates.
        ns.Social.CameOnline(a.accountName, "UI_BNET_TOAST")
    end
end

--- Copper as "12g 30s 5c", the empty parts left out.
function Sources.Money(copper)
    local out = {}
    for _, p in ipairs({ { 10000, "g" }, { 100, "s" }, { 1, "c" } }) do
        local n = math.floor(copper / p[1])
        copper = copper - n * p[1]
        if n > 0 then out[#out + 1] = n .. p[2] end
    end
    return table.concat(out, " ")
end

-- Was this said (written down) in the last few seconds? Is a card of it up, or
-- in line for one?
local function JustLogged(name)
    local Log = ns.Log
    for i = 1, math.min(30, Log and Log.db and #Log.db.entries or 0) do
        local e = Log.db.entries[i]
        if e.name == name and Log.Now() - e.at <= 4 then return true end
    end
    return false
end
local function OnScreen(name)
    for _, list in ipairs({ ns.Toast.live, ns.Toast.waiting }) do
        for _, item in ipairs(list) do if item.name == name then return true end end
    end
    return false
end

Sources.TOAST_WAIT = 0.5

--- What Blizzard would have made an alert of. Money only ever comes this way.
-- The rest has an event of its own (chat's loot line, the currency's change),
-- in no promised order: so a moment later, whatever those did not say is said
-- here. A currency gained again within a stream is written down without a
-- card; one Blizzard finds worth an alert gets its card all the same.
function Sources.OnLootToast(what, link, quantity, _, _, personal)
    if ns.Compat.IsSecret(what) or ns.Compat.IsSecret(link) or ns.Compat.IsSecret(quantity) then return end
    quantity = tonumber(quantity) or 1
    if what == "money" then
        local text = quantity > 0 and Sources.Money(quantity) or nil
        if text then ns.Toast.Add("green", text, 1, nil, { label = "Money" }) end
        return
    end
    C_Timer.After(Sources.TOAST_WAIT, function()
        if what == "item" then
            local id, name, count = Sources.ParseLoot(link)
            if name and not JustLogged(name) and Sources.LootVerdict(id) == "speak" then
                ns.Toast.Add("blue", name, math.max(quantity, count or 1), nil, Sources.ItemLook(id, link))
            end
            return
        end
        local name, look
        if what == "honor" then
            name = type(_G.HONOR) == "string" and _G.HONOR or "Honor"
        elseif what == "currency" and personal and type(link) == "string" then
            name = link:match("|h%[(.-)%]|h")
            local info = API("C_CurrencyInfo.GetCurrencyInfo", tonumber(link:match("currency:(%d+)")))
            look = { icon = type(info) == "table" and info.iconFileID or nil }
        end
        if not name or OnScreen(name) then return end
        if JustLogged(name) then
            ns.Toast.Speak({ kind = "green", name = name, count = quantity, at = ns.Reveal.Now(),
                             icon = look and look.icon })
        else
            ns.Toast.Add("green", name, quantity, nil, look)
        end
    end)
end

Sources.EVENTS = {
    SHOW_LOOT_TOAST = function(...) Sources.OnLootToast(...) end,
    -- blue
    CHAT_MSG_LOOT = function(text, _, _, _, _, _, _, _, _, _, _, guid)
        OnLoot(text, guid)
    end,
    LOOT_ITEM_ROLL_WON = OnRollWon,

    -- amber
    -- Round 005: with MyUI's quest tracker on (Quests.lua), it says these.
    QUEST_ACCEPTED = function(questID)
        if ns.Quests and ns.Quests.Active() then return end
        ns.Toast.Add("amber", QuestName(questID, "Quest accepted"))
    end,
    QUEST_TURNED_IN = function(questID)
        if ns.Quests and ns.Quests.Active() then return end
        ns.Toast.Add("amber", QuestName(questID, "Quest complete"))
    end,
    -- green
    CURRENCY_DISPLAY_UPDATE = OnCurrency,
    CHAT_MSG_COMBAT_FACTION_CHANGE = OnReputation,

    -- Achievements moved to amber in round 003, beside quest completion, so
    -- violet could take whispers without a fourteenth colour (D1).
    ACHIEVEMENT_EARNED = function(achievementID)
        local _, name = API("GetAchievementInfo", achievementID)
        -- The history only: Blizzard's banner says it.
        ns.Toast.Note("amber", type(name) == "string" and name or "Achievement", 1)
    end,

    -- violet: people
    BN_FRIEND_ACCOUNT_ONLINE = function(...) Sources.OnFriendOnline(...) end,
    -- Whispers. The Aug 28 "You died" row (red, the sixth hue) is
    -- dropped in round 003.
    CHAT_MSG_WHISPER = function(_, sender)
        OnWhisper(sender, true)
    end,
    CHAT_MSG_BN_WHISPER = function(_, sender)
        OnWhisper(sender, false)
    end,

    -- orange
    UPDATE_PENDING_MAIL          = OnMail,
    BAG_UPDATE_DELAYED           = OnBagUpdate,
    UPDATE_INVENTORY_DURABILITY  = OnDurability,
    PARTY_INVITE_REQUEST = function(name)
        ns.Toast.Add("orange", ("Party: %s"):format(tostring(name or "?")))
    end,
    GUILD_INVITE_REQUEST = function(inviter, guildName)
        ns.Toast.Add("orange", ("Guild: %s"):format(tostring(guildName or inviter or "?")))
    end,
}

function Sources.Handle(event, ...)
    local fn = Sources.EVENTS[event]
    if fn then
        fn(...)
    end
end

--- MVP: whispers only. The rest of SPEC 6's table is an extra.
Sources.MVP = { CHAT_MSG_WHISPER = true, CHAT_MSG_BN_WHISPER = true }

function Sources.Wanted(event)
    return ns.Extras() or Sources.MVP[event] == true
end

function Sources.OnLogin()
    if ns.Switches and not ns.Switches.On("toasts") then return end
    Sources.Enable()
end

--- Listen, and take over from Blizzard's popups: at login, and again whenever
-- the switch is turned on.
function Sources.Enable()
    local driver = Sources.driver or CreateFrame("Frame", "MyUISourcesDriver", UIParent)
    Sources.driver = driver

    for event in pairs(Sources.EVENTS) do
        if Sources.Wanted(event) then
            driver:RegisterEvent(event)
        end
    end

    driver:SetScript("OnEvent", function(_, event, ...)
        Sources.Handle(event, ...)
    end)
    if not ns.Extras() then
        return
    end
    -- Only now: with the extras off MyUI does not say these, and Blizzard's
    -- stay.
    Sources.QuietBlizzard()

    -- The three latches are conditions rather than events, and a condition can
    -- already be true at login. Evaluating them here means a bag that was
    -- already full says so once, now, instead of staying silent until the next
    -- time anything moves in it. The latch then keeps it to that one row.
    --
    -- Readers can legitimately return nil this early, before the client has
    -- the container and inventory data. Each one bails on nil, and its own
    -- event fires shortly afterwards and catches it.
    OnBagUpdate()
    OnDurability()
    OnMail()

    -- Built here rather than on the first reputation message: the scan walks
    -- every global the client has, and login is where a few milliseconds do not
    -- matter. Mid-fight is not.
    Sources.FactionPatterns()
end

function Sources.Disable()
    if Sources.driver then Sources.driver:UnregisterAllEvents() end
    Sources.UnquietBlizzard()
    Sources.UnquietFriends()
end

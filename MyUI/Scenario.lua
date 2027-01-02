-- MyUI :: Scenario.lua
-- The instance you are in and what it asks of you: a delve, a dungeon, a
-- keystone run, any scenario (2027-01-01, Mykel, of Blizzard's delve tracker:
-- "we need a version of this"). Blizzard shows it in the objective tracker,
-- which the Quests switch puts away. This file only reads; the quest list
-- draws it, above the quests (Quests.PaintScenario).
--
-- From Blizzard_ScenarioObjectiveTracker.lua, 12.1.7. None of these values
-- is documented as secret, in a fight or out; one that came back secret would
-- be left out rather than compared.
--
-- Not here: the scenario's own clickable spells, and the extra widgets some
-- events hang in the tracker.

local ADDON, ns = ...

local Scenario = {}
ns.Scenario = Scenario

local function API(path, ...)
    return ns.Sources.API(path, ...)
end

local function Num(v, default)
    if ns.Compat.IsSecret(v) or type(v) ~= "number" then return default end
    return v
end
local function Str(v)
    if ns.Compat.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end
local function True(v) return not ns.Compat.IsSecret(v) and v == true end

function Scenario.Clock(seconds)
    seconds = math.max(0, math.floor(seconds))
    return ("%d:%02d"):format(math.floor(seconds / 60), seconds % 60)
end

--- One goal: { text, status, frac (nil: no bar), done, failed, timed, id }.
function Scenario.Goal(c)
    local text = Str(c.description)
    if not text then return nil end
    local have, need = Num(c.quantity, 0), Num(c.totalQuantity, 0)
    local g = { text = text, status = "", done = True(c.completed), failed = True(c.failed), id = Num(c.criteriaID) }
    local lasts, gone = Num(c.duration, 0), Num(c.elapsed, 0)
    if g.done then
        g.status = "Done"
    elseif g.failed then
        g.status = "Failed"
    elseif lasts > 0 and gone <= lasts then
        g.status, g.frac, g.timed = Scenario.Clock(lasts - gone), (lasts - gone) / lasts, true
    elseif True(c.isWeightedProgress) then
        g.status, g.frac = ("%d%%"):format(have), math.min(1, have / 100)
    elseif need > 1 then
        g.frac = math.min(1, have / need)
        -- Some texts carry their own count.
        if not True(c.isFormatted) then g.status = ("%d/%d"):format(have, need) end
    elseif need == 1 and not True(c.isFormatted) then
        -- "Boss defeated" alone reads as if it were (Mykel, 2027-01-02).
        g.status = "0/1"
    end
    return g
end

--- A delve's own header: its name, its tier, lives and what is active there.
local function Delve(setID)
    local E = _G.Enum and _G.Enum.UIWidgetVisualizationType
    local kind = E and E.ScenarioHeaderDelves
    local widgets = kind and Num(setID) and API("C_UIWidgetManager.GetAllWidgetsBySetID", setID)
    for _, w in ipairs(type(widgets) == "table" and widgets or {}) do
        if w.widgetType == kind then
            local d = API("C_UIWidgetManager.GetScenarioHeaderDelvesWidgetVisualizationInfo", w.widgetID)
            if type(d) == "table" and d.shownState ~= 0 then return d end
        end
    end
end

--- A keystone run's clock: seconds gone and the limit.
local function Keystone()
    local E = _G.Enum and _G.Enum.WorldElapsedTimerTypes
    local map = API("C_ChallengeMode.GetActiveChallengeMapID")
    if not (E and Num(map)) then return nil end
    for _, id in ipairs({ API("GetWorldElapsedTimers") }) do
        local _, gone, kind = API("GetWorldElapsedTime", id)
        if Num(kind) == E.ChallengeMode and Num(gone) then
            local name, _, limit = API("C_ChallengeMode.GetMapUIInfo", map)
            if Num(limit, 0) > 0 then return gone, limit, Str(name) end
        end
    end
end

--- Where you are: nil outside, else { name, note (its tier or stage), goals,
-- notes (for the card), timed (something counts down), set (its widgets) }.
function Scenario.Read()
    local info = API("C_ScenarioInfo.GetScenarioInfo")
    if type(info) ~= "table" then return nil end
    local stage, stages = Num(info.currentStage, 0), Num(info.numStages, 0)
    if stages <= 0 then return nil end
    local step = API("C_ScenarioInfo.GetScenarioStepInfo")
    step = type(step) == "table" and step or {}
    local s = { name = Str(info.name) or "Scenario", goals = {}, notes = {}, set = Num(step.widgetSetID),
                complete = stage > stages, key = ("%s:%s"):format(Num(info.scenarioID, 0), stage) }

    local d = Delve(step.widgetSetID)
    local gone, limit, dungeon = Keystone()
    if d then
        s.name = Str(d.headerText) or s.name
        local tier = Str(d.tierText)
        s.note = tier and (tier:find("^%d") and "Tier " .. tier or tier)
        for _, c in ipairs(type(d.currencies) == "table" and d.currencies or {}) do
            local text = Str(c.text)
            if text then s.notes[#s.notes + 1] = (Str(c.leadingText) and c.leadingText .. " " or "") .. text end
        end
        for _, sp in ipairs(type(d.spells) == "table" and d.spells or {}) do
            local name = sp.shownState ~= 0 and Str(API("C_Spell.GetSpellName", sp.spellID))
            if name then s.notes[#s.notes + 1] = name end
        end
    elseif gone then
        s.name = dungeon or s.name
        local level = Num(API("C_ChallengeMode.GetActiveKeystoneInfo"), 0)
        s.note = level > 0 and "+" .. level or nil
        local left = limit - gone
        s.goals[1] = { text = left > 0 and "Time Left" or "Time's Up", status = Scenario.Clock(left > 0 and left or -left),
                       frac = math.max(0, left / limit), failed = left <= 0, timed = true }
        local deaths, lost = API("C_ChallengeMode.GetDeathCount")
        if Num(deaths, 0) > 0 then
            s.goals[2] = { text = "Deaths", status = tostring(deaths) }
            if Num(lost, 0) > 0 then s.notes[#s.notes + 1] = ("%s lost to deaths"):format(Scenario.Clock(lost)) end
        end
    elseif stages > 1 and not s.complete then
        s.note = ("Stage %d/%d"):format(stage, stages)
    end
    -- The stage's own name, when it says more.
    local title = Str(step.title)
    if title and title ~= s.name and not d then table.insert(s.notes, 1, title) end

    if s.complete then
        s.note = "Complete"
    elseif API("C_Scenario.ShouldShowCriteria") ~= false then
        local whole = Num(step.weightedProgress)
        if whole then
            s.goals[#s.goals + 1] = Scenario.Goal({ description = step.description, quantity = whole, isWeightedProgress = true })
        else
            for i = 1, Num(step.numCriteria, 0) do
                local c = API("C_ScenarioInfo.GetCriteriaInfo", i)
                s.goals[#s.goals + 1] = type(c) == "table" and Scenario.Goal(c) or nil
            end
        end
    end
    s.met, s.of = 0, 0
    for _, g in ipairs(s.goals) do
        s.timed = s.timed or g.timed
        if g.id then s.of = s.of + 1; if g.done then s.met = s.met + 1 end end
    end
    return s
end

--- Its tier or stage, and how many of its goals are met: "Tier 8 \194\183 1/3".
function Scenario.Note(s)
    local count = s.of > 1 and ("%d/%d"):format(s.met, s.of) or nil
    return s.note and count and s.note .. " \194\183 " .. count or s.note or count or ""
end

--- The goal to name when there is room for one: the first not done.
function Scenario.Next(s)
    for _, g in ipairs(s and s.goals or {}) do
        if not g.done and g.text ~= "Deaths" then return g end
    end
end

-- What was done at the last look, so a goal is said once, as it is met.
Scenario.seen = nil

--- Goals met since the last look. Nothing on the first look at a stage.
function Scenario.Met(s)
    local out = {}
    local now = s and { key = s.key, done = {} } or nil
    for _, g in ipairs(s and s.goals or {}) do
        if g.id and g.done then
            now.done[g.id] = true
            if Scenario.seen and Scenario.seen.key == s.key and not Scenario.seen.done[g.id] then out[#out + 1] = g.text end
        end
    end
    Scenario.seen = now
    return out
end

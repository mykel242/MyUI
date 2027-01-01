-- MyUI :: Keep.lua
-- Which specs use MyUI's Edit Mode layout, kept where a kit can carry it.
--
-- MyUI's layouts are its own: one per screen size ("MyUI Wide" on a
-- widescreen, "MyUI Compact" on a laptop), character layouts so the
-- account's few slots stay free, built from code by Clear.ApplyLayout, and
-- used on the specs that opted in (/myui layout use). That choice used to
-- live only on Blizzard's servers, as the spec's active layout -- so a setup
-- without MyUI (an InterWoven kit where the player picked "Modern") erased
-- it, and MyUI read the change as the player saying no.
--
-- Now MyUI's SavedVariables, which travel with the kit, say which specs use
-- its layout. Once per login (and on a spec change), out of combat, a spec
-- that uses it but is on another layout is put back, by the setting:
-- /myui layout keep ask|auto|off (ask by default). Putting back is
-- Clear.ApplyLayout(true): this screen's layout, made again if it is gone.
--
-- A layout the player picks in Edit Mode is still their say for that spec.
-- And when an InterWoven kit sets a layout itself (InterWovenLayoutWish),
-- MyUI steps back: two things switching would fight.
--
-- Taint: SetActiveLayout and SaveLayouts are not protected, but each fires
-- EDIT_MODE_LAYOUTS_UPDATED synchronously, so Blizzard places its frames
-- inside MyUI's call. Hence a /reload after putting it back (the prompt's
-- click does it); the server keeps the choice, so the next login is clean.

local ADDON, ns = ...

local U = function(v) return ns.Scale.U(v) end

local Keep = {}
ns.Keep = Keep

Keep.MODES = { ask = true, auto = true, off = true }
Keep.DEFAULT_MODE = "ask"

local function DB()
    if not ns.db then return {} end
    ns.db.clear = ns.db.clear or {}
    local d = ns.db.clear
    d.keep = d.keep or {}
    d.keep.bySpec = d.keep.bySpec or {}
    return d.keep
end

local function SpecKey()
    local g = _G.UnitGUID and _G.UnitGUID("player")
    if type(g) ~= "string" then return nil end
    local get = _G.C_SpecializationInfo and _G.C_SpecializationInfo.GetSpecialization or _G.GetSpecialization
    local spec = type(get) == "function" and get() or nil
    return g .. ":" .. tostring(spec or 0)
end

function Keep.Mode()
    local m = DB().mode
    return Keep.MODES[m] and m or Keep.DEFAULT_MODE
end

function Keep.SetMode(m)
    if not Keep.MODES[m] then return nil, "ask | auto | off" end
    DB().mode = (m ~= Keep.DEFAULT_MODE) and m or nil
    return m
end

--- Does this spec use MyUI's layout? true, false (the player said no), or
-- nil (never said).
function Keep.Uses()
    local k = SpecKey()
    if not k then return nil end
    return DB().bySpec[k]
end

function Keep.SetUses(v)
    local k = SpecKey()
    if k then DB().bySpec[k] = v end
end

--- The layout an InterWoven kit sets itself, or nil.
function Keep.Wish()
    local w = _G.InterWovenLayoutWish
    if type(w) ~= "table" or type(w.layout) ~= "string" or w.layout == "" then return nil end
    return w.layout
end

local function ActiveName()
    if not (_G.C_EditMode and _G.C_EditMode.GetLayouts and ns.Clear) then return nil end
    local ok, name = pcall(ns.Clear.ActiveLayoutName)
    return ok and name or nil
end

--- A layout's name for people: Blizzard's presets by their names.
function Keep.Describe(name)
    local n = tonumber(type(name) == "string" and name:match("^preset:(%d+)$") or nil)
    if n == 1 then return "Modern" end
    if n == 2 then return "Classic" end
    return tostring(name)
end

--- Put MyUI's layout back on this spec. reload: /reload straight after
-- (from a click). Never in combat.
function Keep.Restore(reload)
    if _G.InCombatLockdown and _G.InCombatLockdown() then return nil, "not in combat" end
    local ok, err = ns.Clear.ApplyLayout(true)
    if not ok then return nil, err end
    Keep.SetUses(true)
    Keep.Dismiss()
    if reload and _G.ReloadUI then _G.ReloadUI() end
    return ns.Clear.LayoutName()
end

function Keep.Decline()
    Keep.SetUses(false)
    Keep.Dismiss()
    ns.Print("|cffadb1b8this spec keeps its layout -- /myui layout use goes back to MyUI's|r")
end

--- Compare and act. Returns "same", "learned", "deferred", "asked",
-- "restored", or nil and why not. Out of combat (Clear.Defer).
function Keep.Check()
    local active = ActiveName()
    if not active then return nil, "layouts not loaded" end
    -- A spec on MyUI's layout uses it: written down, so a kit that changes
    -- it can be undone.
    if ns.Clear.IsMyLayout(active) then
        if Keep.Uses() == nil then Keep.SetUses(true) return "learned" end
        return "same"
    end
    if Keep.Uses() ~= true then return nil, "this spec does not use MyUI's layout" end
    local wish = Keep.Wish()
    if wish then
        if not ns.Clear.IsMyLayout(wish) and not Keep.warned then
            Keep.warned = true
            ns.Print(("|cffadb1b8This kit switches Edit Mode to '%s'; MyUI's layout here is '%s'. "
                      .. "Change the kit's layout in InterWoven if that's not what you want.|r")
                     :format(wish, ns.Clear.LayoutName()))
        end
        return "deferred"
    end
    local mode = Keep.Mode()
    if mode == "off" then return nil, "off" end
    if mode == "auto" then
        local ok, err = Keep.Restore(false)
        if not ok then
            ns.Print("|cffadb1b8layout: " .. tostring(err) .. "|r")
            return nil, err
        end
        ns.Print(("|cffadb1b8Edit Mode: back on '%s' (it was '%s') -- /reload once so Blizzard's frames start clean|r")
                 :format(ok, Keep.Describe(active)))
        return "restored"
    end
    Keep.Ask(active)
    return "asked"
end

-- ---------------------------------------------------------------------------
-- The prompt: MyUI's own frame, not a StaticPopup
-- ---------------------------------------------------------------------------

local prompt

local function Build()
    if prompt then return prompt end
    local S = ns.Summon
    prompt = CreateFrame("Frame", "MyUIKeepPrompt", UIParent)
    S.Depth(prompt, 20)
    prompt:SetSize(U(S.WIDTH + 60), U(10))
    prompt:SetPoint("TOP", UIParent, "TOP", 0, -U(360))   -- under the toasts
    local h = S.Chrome(prompt, "Edit Mode layout")
    h.pin:Hide()
    h.close:SetScript("OnClick", function() Keep.Dismiss() end)
    prompt.line1 = ns.Frames.Text(prompt, 11, "textPrimary", "LEFT")
    prompt.line2 = ns.Frames.Text(prompt, 10, "textDim", "LEFT")
    local top = S.Top(false)
    for i, fs in ipairs({ prompt.line1, prompt.line2 }) do
        local y = top + (i - 1) * U(S.ROW_H)
        fs:SetPoint("TOPLEFT", prompt, "TOPLEFT", U(S.PAD), -y)
        fs:SetPoint("TOPRIGHT", prompt, "TOPRIGHT", -U(S.PAD), -y)
        fs:SetHeight(U(S.ROW_H))
        fs:SetWordWrap(false)
    end
    local f = S.Footer(prompt, {
        -- A click is a hardware event: ReloadUI is allowed from it.
        { "Switch (Reloads)", function()
            local ok, err = Keep.Restore(true)
            if not ok then ns.Print("|cffadb1b8layout: " .. tostring(err) .. "|r") end
        end },
        { "Keep This One", function() Keep.Decline() end },
    })
    f.actions[1]:SetWidth(U(130))
    f.actions[2]:ClearAllPoints()
    f.actions[2]:SetPoint("LEFT", f.actions[1], "RIGHT", U(S.GAP * 2), 0)
    f.actions[2]:SetWidth(U(110))
    f.actions[1].text:SetTextColor(ns.Palette.Get("notifAmber"))
    prompt:SetHeight(S.Height(2 * U(S.ROW_H), false, true))
    prompt:Hide()
    Keep.prompt = prompt
    return prompt
end

function Keep.Ask(active)
    local p = Build()
    p.line1:SetText(("Switch Edit Mode to '%s' for MyUI?"):format(ns.Clear.LayoutName()))
    p.line2:SetText(("This spec is on '%s'; another setup may have changed it."):format(Keep.Describe(active)))
    p:Show()
    ns.Summon.Mouse(p, true)
    if ns.Dev then ns.Dev.Add("layout", ("keep: asked (on %s)"):format(tostring(active))) end
end

function Keep.Dismiss()
    if prompt then prompt:Hide() end
end

function Keep.IsAsking()
    return prompt ~= nil and prompt:IsShown()
end

-- ---------------------------------------------------------------------------
-- The player choosing in Edit Mode; a new spec
-- ---------------------------------------------------------------------------

--- A layout picked in Edit Mode is the player's say for this spec. MyUI's
-- own calls fire the same event with Edit Mode closed, and do not count.
function Keep.OnLayoutsUpdated()
    local frame = _G.EditModeManagerFrame
    if not (frame and frame.IsShown and frame:IsShown()) then return end
    local active = ActiveName()
    if active then Keep.SetUses(ns.Clear.IsMyLayout(active)) end
end

function Keep.OnLogin()
    if ns.Switches and not ns.Switches.WantsLayout() then return end
    local d = CreateFrame("Frame", "MyUIKeepDriver", UIParent)
    d:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
    d:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
    d:SetScript("OnEvent", function(_, event, unit)
        if event == "EDIT_MODE_LAYOUTS_UPDATED" then
            Keep.OnLayoutsUpdated()
        elseif unit == nil or unit == "player" then
            -- The new spec's layout is the server's; a moment for it to land.
            C_Timer.After(1, function()
                if ns.Clear.Enabled() then ns.Clear.Defer("keep", Keep.Check) end
            end)
        end
    end)
    Keep.driver = d
end

ns.Keep = Keep

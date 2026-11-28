-- MyUI :: Keep.lua
-- MyUI keeps the Edit Mode layout it is tuned for.
--
-- Edit Mode layouts, and which one each spec has active, live on Blizzard's
-- servers, so an InterWoven kit cannot carry them: a kit where the player
-- picked "Modern" leaves Modern active when they switch back to MyUI's, and
-- MyUI's frames are out of place. MyUI's SavedVariables travel with the kit,
-- so the layout is kept there: its name, its type and Blizzard's export string.
--
-- On login (and on a spec change), out of combat, the active layout is
-- compared with the kept one, on specs that use it. If they differ, MyUI
-- either asks (one click: switch and reload) or switches by itself; the
-- setting chooses (/myui layout keep ask|auto|off). A layout missing from
-- this account is imported from the string first, within the account's
-- limit of layouts per type.
--
-- What is safe from addon code (Blizzard_APIDocumentationGenerated/
-- EditModeManagerDocumentation.lua, 12.1.0; none of these is protected):
--   GetLayouts, ConvertLayoutInfoToString, ConvertStringToLayoutInfo,
--     IsValidLayoutName -- reads and conversions. Nothing is applied: safe,
--     any time.
--   SaveLayouts, SetActiveLayout -- allowed, but each fires
--     EDIT_MODE_LAYOUTS_UPDATED as a SynchronousEvent: Blizzard's Edit Mode
--     handler (EditModeManagerFrameMixin:OnEvent -> UpdateLayoutInfo) runs
--     inside MyUI's call and places Blizzard's frames tainted. Round 004 saw
--     the result (secret-value errors in AuraUtil and the arena frames). So
--     MyUI calls them only out of combat, and a /reload follows: the server
--     already has the layout active, the next session starts clean, and a
--     login on the right layout calls neither.
--   OnLayoutAdded -- Blizzard's own import bookkeeping; not called.
-- Not used: EditModeManagerFrame's methods and StaticPopup, both of which
-- taint Edit Mode itself when an addon drives them. The prompt is MyUI's own.

local ADDON, ns = ...

local U = function(v) return ns.Scale.U(v) end

local Keep = {}
ns.Keep = Keep

Keep.MODES = { ask = true, auto = true, off = true }
Keep.DEFAULT_MODE = "ask"

local function Presets()
    local meta = _G.Enum and _G.Enum.EditModePresetLayoutsMeta
    return meta and meta.NumValues or 2
end

--- The most layouts of one type (account, character) an account may have.
function Keep.Max()
    local c = _G.Constants and _G.Constants.EditModeConsts
    return c and c.EditModeMaxLayoutsPerType or 5
end

local function DB()
    if not ns.db then return {} end
    ns.db.clear = ns.db.clear or {}
    local d = ns.db.clear
    d.keep = d.keep or {}
    d.keep.byChar = d.keep.byChar or {}
    d.keep.bySpec = d.keep.bySpec or {}
    return d.keep
end

local function Guid()
    local g = _G.UnitGUID and _G.UnitGUID("player")
    return type(g) == "string" and g or nil
end

local function SpecKey()
    local guid = Guid()
    if not guid then return nil end
    local get = _G.C_SpecializationInfo and _G.C_SpecializationInfo.GetSpecialization or _G.GetSpecialization
    local spec = type(get) == "function" and get() or nil
    return guid .. ":" .. tostring(spec or 0)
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

--- The layout kept for this character: { name, layoutType, export, at }.
function Keep.Kept()
    local g = Guid()
    return g and DB().byChar[g] or nil
end

--- Does this spec use the kept layout? true, false (the player chose
-- another), or nil (never said).
function Keep.SpecUses()
    local k = SpecKey()
    if not k then return nil end
    return DB().bySpec[k]
end

function Keep.SetSpecUses(v)
    local k = SpecKey()
    if k then DB().bySpec[k] = v end
end

local function Layouts()
    if not (_G.C_EditMode and _G.C_EditMode.GetLayouts) then return nil end
    local ok, info = pcall(_G.C_EditMode.GetLayouts)
    return ok and type(info) == "table" and info or nil
end

--- The active layout: its name ("preset:N" for Blizzard's), the layout
-- itself (nil for a preset), and its index in GetLayouts().layouts.
local function Active(info)
    local idx, presets = info.activeLayout, Presets()
    if idx <= presets then return "preset:" .. idx, nil, nil end
    local l = info.layouts[idx - presets]
    return l and l.layoutName, l, idx - presets
end

local function IsMine(name)
    return ns.Clear and ns.Clear.IsMyLayout and ns.Clear.IsMyLayout(name) or false
end

--- Is this active layout the kept one? MyUI's own layouts are one per screen
-- size ("MyUI Wide", "MyUI Standard"), and any of them counts.
function Keep.Matches(kept, activeName)
    if not (kept and activeName) then return false end
    if IsMine(kept.name) then return IsMine(activeName) end
    return activeName == kept.name
end

--- Write down the active layout as this character's kept one, and that this
-- spec uses it. Reads only (GetLayouts, ConvertLayoutInfoToString).
function Keep.Save()
    local info = Layouts()
    if not info then return nil, "no C_EditMode" end
    local g = Guid()
    if not g then return nil, "no character yet" end
    local name, layout = Active(info)
    if not name then return nil, "could not read the active layout" end
    local export
    if layout then
        local conv = _G.C_EditMode.ConvertLayoutInfoToString
        local ok, s = pcall(conv, layout)
        if not (ok and type(s) == "string" and s ~= "") then return nil, "the layout would not export" end
        export = s
    end
    DB().byChar[g] = { name = name, layoutType = layout and layout.layoutType or nil,
                       export = export, at = _G.time and _G.time() or 0 }
    Keep.SetSpecUses(true)
    return name
end

--- Find the layout to switch to; import it from the kept string when this
-- account no longer has it. Returns its index in layouts, or nil and why.
-- May call SaveLayouts (import): only out of combat, from Accept.
function Keep.Target(kept)
    local info = Layouts()
    if not info then return nil, "no C_EditMode" end
    if kept.name:match("^preset:%d+$") then return "preset" end
    local want = IsMine(kept.name) and ns.Clear.LayoutName() or kept.name
    local any
    for i, l in ipairs(info.layouts) do
        if l.layoutName == want then return i end
        if IsMine(kept.name) and IsMine(l.layoutName) and l.layoutType == kept.layoutType then any = any or i end
    end
    if any then return any end

    -- Missing on this account: import it, as Edit Mode's own import would
    -- (EditModeManagerFrameMixin:MakeNewLayout), without driving that frame.
    if not kept.export then return nil, ("%q is not on this account, and nothing was kept to import"):format(kept.name) end
    local E = _G.Enum and _G.Enum.EditModeLayoutType or {}
    local kind = kept.layoutType or E.Character or 2
    local count, lastOfKind, lastAccount = 0, nil, nil
    for i, l in ipairs(info.layouts) do
        if l.layoutType == kind then count = count + 1; lastOfKind = i end
        if l.layoutType == (E.Account or 1) then lastAccount = i end
    end
    if count >= Keep.Max() then
        return nil, ("%d %s layouts already -- delete one in Edit Mode and MyUI imports %q")
            :format(count, kind == (E.Account or 1) and "account" or "character", kept.name)
    end
    local ok, layout = pcall(_G.C_EditMode.ConvertStringToLayoutInfo, kept.export)
    if not (ok and type(layout) == "table") then return nil, "the kept layout would not import" end
    layout.layoutName, layout.layoutType = kept.name, kind
    local at = (lastOfKind or ((kind == (E.Character or 2)) and lastAccount) or 0) + 1
    table.insert(info.layouts, at, layout)
    if info.activeLayout > Presets() + at - 1 then info.activeLayout = info.activeLayout + 1 end
    _G.C_EditMode.SaveLayouts(info)
    if ns.Clear then ns.Clear.layoutUntouched = false end
    -- Read back: an index with nothing behind it is somebody else's layout.
    local back = Layouts()
    local got = back and back.layouts[at]
    if not (got and got.layoutName == kept.name) then return nil, "imported, but not there yet -- /reload and try again" end
    Keep.imported = kept.name
    return at
end

--- Switch to the kept layout. reload: and /reload straight after (from a
-- click). Out of combat only; in combat it waits.
function Keep.Accept(reload)
    local kept = Keep.Kept()
    if not kept then return nil, "no layout kept for this character" end
    if _G.InCombatLockdown and _G.InCombatLockdown() then
        if ns.Clear then ns.Clear.Defer("keep-accept", function() Keep.Accept(reload) end) end
        return nil, "after combat"
    end
    local idx, err = Keep.Target(kept)
    if not idx then return nil, err end
    local slot = idx == "preset" and tonumber(kept.name:match("%d+")) or (Presets() + idx)
    _G.C_EditMode.SetActiveLayout(slot)
    if ns.Clear then ns.Clear.layoutUntouched = false end
    Keep.SetSpecUses(true)
    Keep.Dismiss()
    if ns.Dev then ns.Dev.Add("layout", ("keep: switched to %q%s"):format(kept.name, reload and ", reloading" or "")) end
    if reload and _G.ReloadUI then _G.ReloadUI() end
    return kept.name
end

--- The player keeps the other layout on this spec.
function Keep.Decline()
    Keep.SetSpecUses(false)
    Keep.Dismiss()
    ns.Print("|cffadb1b8kept this spec's layout -- /myui layout use goes back to MyUI's|r")
end

-- ---------------------------------------------------------------------------
-- The check
-- ---------------------------------------------------------------------------

--- Compare the active layout with the kept one. Returns what it did:
-- "same", "asked", "switched", or nil and why it did nothing. Call out of
-- combat (Clear.Defer).
function Keep.Check()
    local info = Layouts()
    if not info then return nil, "no C_EditMode" end
    local activeName = Active(info)
    local kept = Keep.Kept()
    -- On the kept layout (or, with none kept yet, on MyUI's): written down
    -- again, so the string is the layout as it is now, and this spec uses it.
    if (kept and Keep.Matches(kept, activeName)) or (not kept and IsMine(activeName)) then
        Keep.Save()
        return "same"
    end
    if not kept then return nil, "no layout kept" end
    if Keep.SpecUses() ~= true then return nil, "this spec does not use it" end
    local mode = Keep.Mode()
    if mode == "off" then return nil, "off" end
    if mode == "auto" then
        local ok, err = Keep.Accept(false)
        if not ok then
            ns.Print("|cffadb1b8layout: " .. tostring(err) .. "|r")
            return nil, err
        end
        ns.Print(("|cffadb1b8layout: back on %q (this spec was on %s) -- /reload once so Blizzard's frames start clean|r")
                 :format(ok, Keep.Describe(activeName)))
        return "switched"
    end
    Keep.Ask(kept, activeName)
    return "asked"
end

--- A layout's name for people: Blizzard's presets by their names.
function Keep.Describe(name)
    local n = tonumber(type(name) == "string" and name:match("^preset:(%d+)$") or nil)
    if n == 1 then return "Modern" end
    if n == 2 then return "Classic" end
    return ("%q"):format(tostring(name))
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
    prompt:SetPoint("TOP", UIParent, "TOP", 0, -U(120))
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
        { "use MyUI's (reloads)", function() Keep.Accept(true) end },
        { "keep this one", function() Keep.Decline() end },
    })
    f.actions[1]:SetWidth(U(150))
    f.actions[2]:ClearAllPoints()
    f.actions[2]:SetPoint("LEFT", f.actions[1], "RIGHT", U(S.GAP * 2), 0)
    f.actions[2]:SetWidth(U(110))
    f.actions[1].text:SetTextColor(ns.Palette.Get("notifAmber"))
    prompt:SetHeight(S.Height(2 * U(S.ROW_H), false, true))
    prompt:Hide()
    Keep.prompt = prompt
    return prompt
end

function Keep.Ask(kept, activeName)
    local p = Build()
    p.line1:SetText(("This spec is on %s; MyUI is tuned for %q."):format(Keep.Describe(activeName), kept.name))
    p.line2:SetText("Layouts live on Blizzard's servers, so another kit can change them.")
    p:Show()
    ns.Summon.Mouse(p, true)
    if ns.Dev then ns.Dev.Add("layout", ("keep: asked (%s, kept %q)"):format(tostring(activeName), kept.name)) end
end

function Keep.Dismiss()
    if prompt then prompt:Hide() end
end

function Keep.IsAsking()
    return prompt ~= nil and prompt:IsShown()
end

-- ---------------------------------------------------------------------------
-- The player choosing in Edit Mode
-- ---------------------------------------------------------------------------

--- A layout picked in Edit Mode, by the player, is their say for this spec:
-- the kept one (MyUI's, while none is kept) means yes, anything else no. MyUI's own calls
-- fire the same event with Edit Mode closed, and are not counted.
function Keep.OnLayoutsUpdated()
    local frame = _G.EditModeManagerFrame
    if not (frame and frame.IsShown and frame:IsShown()) then return end
    local info = Layouts()
    if not info then return end
    local name = Active(info)
    local kept = Keep.Kept()
    if (kept and Keep.Matches(kept, name)) or (not kept and IsMine(name)) then
        Keep.SetSpecUses(true)
    elseif kept then
        Keep.SetSpecUses(false)
    end
end

function Keep.OnLogin()
    local d = CreateFrame("Frame", "MyUIKeepDriver", UIParent)
    d:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
    d:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
    d:SetScript("OnEvent", function(_, event, unit)
        if event == "EDIT_MODE_LAYOUTS_UPDATED" then
            Keep.OnLayoutsUpdated()
        elseif event == "PLAYER_SPECIALIZATION_CHANGED" and (unit == nil or unit == "player") then
            -- The new spec's layout is the server's; give it a moment.
            C_Timer.After(1, function()
                if ns.Clear and ns.Clear.Enabled() then ns.Clear.Defer("keep", Keep.Check) end
            end)
        end
    end)
    Keep.driver = d
end

ns.Keep = Keep

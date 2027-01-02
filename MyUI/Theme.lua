-- MyUI :: Theme.lua
-- How the panels and cards look: palette, font, corners, background.
--
-- 2027-01-02 (Mykel): "a modern sans-serif font", "a theme setting and a few
-- palette choices like terminal-emulators get", "no|low ornamentation, clear
-- purpose, low clutter ... i don't want it to feel clinical". Their choice of
-- start: Paper, Open Sans, soft corners, 90% background.
--
-- TWO SETS OF COLOURS. What stands on a surface -- panels, cards, the list a
-- folded bar shows -- takes its colours here, from the chosen palette. What is
-- drawn straight on the world (health bars, names, the action bar's keys)
-- keeps Palette.lua's: a light palette's dark text would be lost out there.
-- The font is one for both.
--
-- A change shows at once: everything coloured through Fill, Ink, Tint, Round
-- and the marks is remembered, and painted again by Theme.Apply.

local ADDON, ns = ...

local Scale = ns.Scale
local U = function(v) return Scale.U(v) end

local Theme = {}
ns.Theme = Theme

Theme.DEFAULT = { palette = "paper", font = "opensans", text = "medium", corners = "soft", background = 90 }

-- ---------------------------------------------------------------------------
-- Palettes
-- ---------------------------------------------------------------------------

-- Text is at least 4.5:1 on its surface in every one (a test holds them to
-- it). Nord, Gruvbox, Catppuccin and Solarized follow the terminal palettes of
-- those names, some colours lightened to get there.
Theme.PALETTES = {
    { key = "paper",      label = "Paper", light = true,
      surface = "faf8f4", raised = "e0dbd1", text = "2a2723", dim = "5f594f", accent = "1f6f66",
      danger = "b3392f", amber = "8a5b00", green = "45722a", violet = "7a4fa3", blue = "2468a2", orange = "a84c14" },
    { key = "graphite",   label = "Graphite",
      surface = "1c1b1a", raised = "33302d", text = "f0ede8", dim = "b5afa6", accent = "7cc4b8",
      danger = "ec7a6e", amber = "e6c170", green = "a3c98a", violet = "c3a8e6", blue = "8dbbe0", orange = "e6a077" },
    { key = "nord",       label = "Nord",
      surface = "2e3440", raised = "434c5e", text = "eceff4", dim = "b8c0cf", accent = "88c0d0",
      danger = "e08c94", amber = "ebcb8b", green = "a3be8c", violet = "c4a0bd", blue = "8fafd0", orange = "dd967f" },
    { key = "gruvbox",    label = "Gruvbox",
      surface = "282828", raised = "45403c", text = "ebdbb2", dim = "bdae93", accent = "8ec07c",
      danger = "fb6a55", amber = "fabd2f", green = "b8bb26", violet = "d3869b", blue = "83a598", orange = "fe8019" },
    { key = "catppuccin", label = "Catppuccin",
      surface = "1e1e2e", raised = "363749", text = "cdd6f4", dim = "a6adc8", accent = "cba6f7",
      danger = "f38ba8", amber = "f9e2af", green = "a6e3a1", violet = "f5c2e7", blue = "89b4fa", orange = "fab387" },
    { key = "solarized",  label = "Solarized",
      surface = "002b36", raised = "0d414e", text = "eee8d5", dim = "9fadad", accent = "2aa198",
      danger = "ee6e6b", amber = "c99a10", green = "97ab12", violet = "9a9ee0", blue = "4aa3df", orange = "e07b4a" },
}

-- What the rest of the addon calls them (Palette.lua's names), and the two
-- that only exist here: accent is for what you can press, or what moves.
local NAMES = {
    textPrimary = "text", textDim = "dim", trough = "raised", fillDim = "raised", fill = "accent",
    danger = "danger", resource = "blue", notifBlue = "blue", notifAmber = "amber", notifGreen = "green",
    notifViolet = "violet", notifOrange = "orange",
    surface = "surface", accent = "accent", onAccent = "surface",
}

for _, p in ipairs(Theme.PALETTES) do
    p.rgb = {}
    for _, k in ipairs({ "surface", "raised", "text", "dim", "accent", "danger", "amber", "green", "violet", "blue", "orange" }) do
        local h = p[k]
        p.rgb[k] = { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255 }
    end
end

-- ---------------------------------------------------------------------------
-- Fonts
-- ---------------------------------------------------------------------------

-- All four may be shipped with the addon (SIL Open Font License, beside each).
local DIR = "Interface\\AddOns\\" .. ADDON .. "\\Fonts\\"
Theme.FONTS = {
    { key = "opensans", label = "Open Sans", file = DIR .. "OpenSans-Regular.ttf", bold = DIR .. "OpenSans-SemiBold.ttf" },
    { key = "roboto",   label = "Roboto",    file = DIR .. "Roboto-Regular.ttf",   bold = DIR .. "Roboto-Bold.ttf" },
    { key = "inter",    label = "Inter",     file = DIR .. "Inter-Regular.ttf",    bold = DIR .. "Inter-SemiBold.ttf" },
    { key = "carlito",  label = "Carlito",   file = DIR .. "Carlito-Regular.ttf",  bold = DIR .. "Carlito-Bold.ttf" },
}
Theme.GAME_FONT = _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"

-- None of them has Korean or Chinese: those come from the game's own, so a
-- friend's name is never a row of boxes.
local ELSEWHERE = {
    korean = "Fonts\\2002.TTF", simplifiedchinese = "Fonts\\ARKai_T.ttf", traditionalchinese = "Fonts\\blei00d.TTF",
}

-- Of the text on panels; a panel's own size scales all of it.
Theme.TEXTS = { { key = "small", label = "Small", k = 0.9 }, { key = "medium", label = "Medium", k = 1 },
                { key = "large", label = "Large", k = 1.12 } }
Theme.CORNERS = { { key = "soft", label = "Soft" }, { key = "square", label = "Square" } }
Theme.BACKGROUNDS = { { key = 75, label = "75%" }, { key = 90, label = "90%" }, { key = 100, label = "100%" } }

-- What can be chosen, in the order the Appearance page shows them.
Theme.CHOICES = {
    { key = "palette", label = "Palette", list = Theme.PALETTES, across = 3 },
    { key = "font", label = "Font", list = Theme.FONTS, across = 2 },
    { key = "text", label = "Text Size", list = Theme.TEXTS, across = 3 },
    { key = "corners", label = "Corners", list = Theme.CORNERS, across = 2 },
    { key = "background", label = "Panel Background", list = Theme.BACKGROUNDS, across = 3 },
}

local function Find(list, key)
    for _, e in ipairs(list) do if e.key == key then return e end end
end

--- The entry chosen for "palette", "font", "text", "corners" or "background".
function Theme.Chosen(what)
    for _, c in ipairs(Theme.CHOICES) do
        if c.key == what then
            return Find(c.list, ns.db and ns.db.theme and ns.db.theme[what]) or Find(c.list, Theme.DEFAULT[what])
        end
    end
end

--- Choose one, and show it. Returns false for what there is not.
function Theme.Set(what, key)
    for _, c in ipairs(Theme.CHOICES) do
        if c.key == what and Find(c.list, key) and ns.db then
            ns.db.theme = ns.db.theme or {}
            ns.db.theme[what] = key ~= Theme.DEFAULT[what] and key or nil
            Theme.Apply(what)
            return true
        end
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Colours
-- ---------------------------------------------------------------------------

--- A colour on a surface, by name: four floats, as Palette.Get.
function Theme.Get(name)
    local k = NAMES[name]
    if not k then error(("no theme colour %q"):format(tostring(name)), 2) end
    local c = Theme.Chosen("palette").rgb[k]
    return c[1], c[2], c[3], name == "surface" and Theme.Chosen("background").key / 100 or 1
end

local function Light(r, g, b)
    local function f(v) return v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4 end
    return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
end

--- How far apart two colours are to read, 1 to 21.
function Theme.Contrast(r, g, b, r2, g2, b2)
    local a, c = Light(r, g, b), Light(r2, g2, b2)
    return (math.max(a, c) + 0.05) / (math.min(a, c) + 0.05)
end

--- Someone else's colour (an item's quality) on this surface. Those are
-- made for a dark one: on a light palette, darker until it reads.
function Theme.Readable(r, g, b)
    local p = Theme.Chosen("palette")
    if not p.light then return r, g, b end
    local s = p.rgb.surface
    for _ = 1, 30 do
        if Theme.Contrast(r, g, b, s[1], s[2], s[3]) >= 4.5 then break end
        r, g, b = r * 0.93, g * 0.93, b * 0.93
    end
    return r, g, b
end

-- Everything painted: object -> { how, its arguments }.
local painted = setmetatable({}, { __mode = "k" })

local function Remember(obj, how, a, b)
    local p = painted[obj]
    if p then p[1], p[2], p[3] = how, a, b else painted[obj] = { how, a, b } end
end
Theme.Remember = Remember

function Theme.Fill(texture, name)
    Remember(texture, Theme.Fill, name)
    texture:SetColorTexture(Theme.Get(name))
end

function Theme.Ink(text, name)
    Remember(text, Theme.Ink, name)
    text:SetTextColor(Theme.Get(name))
end

--- In an item quality's colour, or `name` when it has none worth showing.
function Theme.Tint(text, quality, name)
    local r, g, b = ns.Toast.QualityColor(quality)
    if not r then return Theme.Ink(text, name or "textPrimary") end
    Remember(text, Theme.Tint, quality, name)
    r, g, b = Theme.Readable(r, g, b)
    text:SetTextColor(r, g, b, 1)
end

-- ---------------------------------------------------------------------------
-- Text
-- ---------------------------------------------------------------------------

-- The sizes the panels ask for, and what they get: larger, and a title that
-- is more than its rows. The size of a panel scales all of it.
Theme.TITLE = 14
Theme.SIZES = { [9] = 11, [10] = 12, [11] = 13 }

-- Is it really drawn? What the client answers cannot be relied on: it can say
-- no before it has read a file, and no to one it then draws, and a font family
-- is not checked at all. So a line is set in the game's font and then in the
-- file, and measured: another width is another font. A no is never kept; once
-- it is a yes everything is dressed again (AwaitFont). Mykel, 2027-01-02:
-- every panel stayed in the game's font.
local SAMPLE = "Hamburgefonstiv 0123 WMil"
local has, probes = {}, {}
Theme.report = {}        -- file -> what was found (/myui fonts)

local function Path(p)
    return type(p) == "string" and (p:lower():gsub("/", "\\")) or nil
end

local function Probe(key)
    local p = probes[key]
    if not p then
        p = UIParent:CreateFontString(nil, "BACKGROUND")
        p:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 50, -50)      -- off the screen
        probes[key] = p
    end
    return p
end

local function Width(p)
    p:SetText(SAMPLE)
    local w = p.GetStringWidth and p:GetStringWidth()
    return type(w) == "number" and not ns.Compat.IsSecret(w) and w or 0
end

--- Can the game draw this file yet?
function Theme.Has(file)
    if not has[file] then
        local p = Probe(file)
        pcall(p.SetFont, p, Theme.GAME_FONT, 20, "")
        local before = Width(p)
        local ok, yes = pcall(p.SetFont, p, file, 20, "")
        local after = Width(p)
        local now = ok and p.GetFont and p:GetFont() or nil
        has[file] = ok and (yes ~= false or Path(now) == Path(file) or math.abs(after - before) > 0.5)
        Theme.report[file] = ("said %s, font now %s, width %.1f to %.1f"):format(
            ok and tostring(yes) or "error", tostring(now), before, after)
    end
    return has[file]
end

--- Ask for every font there is to choose.
function Theme.RequestFonts()
    for _, f in ipairs(Theme.FONTS) do Theme.Has(f.file) Theme.Has(f.bold) end
end
Theme.RequestFonts()

--- What was found out about each font, in lines. Kept in the saved settings a
-- while after login, to be read there when a font does not show.
function Theme.FontReport()
    local out = { "chosen: " .. Theme.Chosen("font").key .. ", drawn with " .. Theme.FontFile() }
    for file, text in pairs(Theme.report) do
        out[#out + 1] = (file:match("([^\\]+)$") or file) .. ": " .. text
    end
    table.sort(out, function(a, b) return a < b end)
    return out
end

Theme.FONT_TRIES = { 0, 0.5, 2, 5, 10 }
Theme.shown = nil        -- the files everything was last dressed in

--- The chosen font has come since things were drawn: dress them in it.
function Theme.AwaitFont()
    Theme.RequestFonts()
    if Theme.shown ~= Theme.FontFile() .. Theme.FontFile(true) then Theme.Apply("font") end
end

local waiter = CreateFrame("Frame")
waiter:RegisterEvent("PLAYER_ENTERING_WORLD")
waiter:SetScript("OnEvent", function()
    for _, t in ipairs(Theme.FONT_TRIES) do C_Timer.After(t, Theme.AwaitFont) end
    C_Timer.After(12, function() if ns.db then ns.db.fontReport = Theme.FontReport() end end)
end)
Theme.waiter = waiter

function Theme.FontFile(bold)
    local f = Theme.Chosen("font")
    local file = bold and f.bold or f.file
    return Theme.Has(file) and file or Theme.GAME_FONT
end

-- Texts dressed by hand (the action bar's keys, the chat box): what in, so a
-- new font reaches them too.
local worn = setmetatable({}, { __mode = "k" })

local families = {}
--- The chosen font at a height, with the game's own for the scripts it lacks.
local function Family(file, height, flags)
    if type(_G.CreateFontFamily) ~= "function" or file == Theme.GAME_FONT then return nil end
    local key = ("%s:%.2f:%s"):format(file, height, flags)
    if families[key] == nil then
        local members = { { alphabet = "roman", file = file, height = height, flags = flags },
                          { alphabet = "russian", file = file, height = height, flags = flags } }
        for alphabet, other in pairs(ELSEWHERE) do
            members[#members + 1] = { alphabet = alphabet, file = other, height = height, flags = flags }
        end
        families.n = (families.n or 0) + 1
        local ok, made = pcall(_G.CreateFontFamily, "MyUIFont" .. families.n, members)
        made = ok and made or false
        -- Only if it draws the file's letters as the file itself does.
        if made then
            local p, q = Probe("direct"), Probe("family")
            p:SetFont(file, height, flags)
            q:SetFontObject(made)
            local a, b = Width(p), Width(q)
            if math.abs(a - b) > 0.5 then made = false end
            Theme.report.family = ("%s: alone %.1f, in a family %.1f"):format(key, a, b)
        end
        families[key] = made
    end
    return families[key] or nil
end

--- Set a text (or an edit box) in the chosen font, `height` in UI units. A
-- font object brings its own alignment: the text's is put back.
function Theme.SetFont(text, height, flags, bold)
    flags = flags or ""
    worn[text] = { height, flags, bold }
    local file = Theme.FontFile(bold)
    local family = Family(file, height, flags)
    if not family then return text:SetFont(file, height, flags) end
    local h = text.GetJustifyH and text:GetJustifyH()
    local v = text.GetJustifyV and text:GetJustifyV()
    text:SetFontObject(family)
    if h then text:SetJustifyH(h) end
    if v then text:SetJustifyV(v) end
    return true
end

local texts = {}

local function Dress(fs)
    Theme.SetFont(fs, U(fs.__size * Theme.Chosen("text").k), "", fs.__bold)
    fs:SetShadowOffset(0, 0)
end

--- A text on a surface. size: what the grid calls it (SIZES).
function Theme.Text(parent, size, name, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs.__size = Theme.SIZES[size] or size
    fs.__bold = size == Theme.TITLE or nil
    Dress(fs)
    Theme.Ink(fs, name)
    fs:SetJustifyH(justify)
    fs:SetWordWrap(false)      -- cut with dots; the few that wrap say so
    texts[#texts + 1] = fs
    return fs
end

-- ---------------------------------------------------------------------------
-- Surfaces
-- ---------------------------------------------------------------------------

Theme.RADIUS = 6
Theme.CORNER = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\corner.tga"

local rounds = {}      -- held: what is painted is remembered only while it is

-- The quarter disc's texture coordinates, turned for each corner.
local TURN = { TOPLEFT = { 0, 1, 0, 1 }, TOPRIGHT = { 1, 0, 0, 1 },
               BOTTOMLEFT = { 0, 1, 1, 0 }, BOTTOMRIGHT = { 1, 0, 1, 0 } }

--- A filled shape over the whole of `frame`, `pad` outside it, its corners
-- soft or square as chosen. Seven pieces that meet and never overlap, so a
-- see-through one has no seams. sub: its level at the back of the frame
-- (surfaces -8, hovers 0). Returns { Paint(name), Show, Hide }.
function Theme.Round(frame, name, sub, pad, radius)
    local R = Scale.Snap(U(radius or Theme.RADIUS))
    local p = U(pad or 0)
    local s = { corners = {}, all = {}, name = name }
    local function Piece()
        local t = frame:CreateTexture(nil, "BACKGROUND", nil, sub or -8)
        s.all[#s.all + 1] = t
        return t
    end
    for at, c in pairs(TURN) do
        local t = Piece()
        t:SetSize(R, R)
        t:SetPoint(at, frame, at, at:find("LEFT") and -p or p, at:find("TOP") and p or -p)
        if t.SetTexCoord then t:SetTexCoord(unpack(c)) end
        s.corners[t] = true
    end
    local top, bottom, middle = Piece(), Piece(), Piece()
    top:SetPoint("TOPLEFT", frame, "TOPLEFT", R - p, p)
    top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", p - R, p)
    top:SetHeight(R)
    bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", R - p, -p)
    bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", p - R, -p)
    bottom:SetHeight(R)
    middle:SetPoint("TOPLEFT", frame, "TOPLEFT", -p, p - R)
    middle:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", p, R - p)
    function s:Paint(to)
        self.name = to or self.name
        local r, g, b, a = Theme.Get(self.name)
        local soft = Theme.Chosen("corners").key == "soft"
        for _, t in ipairs(self.all) do
            if soft and self.corners[t] and t:SetTexture(Theme.CORNER) ~= false then
                t:SetVertexColor(r, g, b, a)
            else
                t:SetColorTexture(r, g, b, a)
                t:SetVertexColor(1, 1, 1, 1)
            end
        end
        Remember(self, self.Paint)
    end
    function s:Show() for _, t in ipairs(self.all) do t:Show() end end
    function s:Hide() for _, t in ipairs(self.all) do t:Hide() end end
    function s:IsShown() return self.all[1]:IsShown() end
    s:Paint()
    rounds[#rounds + 1] = s
    return s
end

--- What the pointer is on, on a surface: the ground behind it lifts. (On the
-- world it is an edge instead: Frames.HoverEdge.)
function Theme.Hover(frame, pad, radius)
    local h = Theme.Round(frame, "trough", 0, pad, radius or 3)
    h:Hide()
    frame:HookScript("OnEnter", function() h:Show() end)
    frame:HookScript("OnLeave", function() h:Hide() end)
    frame.__hoverEdge = h
    return h
end

-- ---------------------------------------------------------------------------
-- A change
-- ---------------------------------------------------------------------------

--- Paint everything again. what: what changed (nil: all of it).
function Theme.Apply(what)
    local list = {}
    for obj, p in pairs(painted) do list[#list + 1] = { obj, p[1], p[2], p[3] } end
    if what == nil or what == "font" or what == "text" then
        for _, fs in ipairs(texts) do Dress(fs) end
        if what ~= "text" then
            local all = {}
            for fs, w in pairs(worn) do if not fs.__size then all[#all + 1] = { fs, w } end end
            for _, p in ipairs(all) do Theme.SetFont(p[1], p[2][1], p[2][2], p[2][3]) end
            Theme.shown = Theme.FontFile() .. Theme.FontFile(true)
        end
        if what ~= "text" and ns.Frames and ns.Frames.RestyleText then ns.Frames.RestyleText() end
    end
    for _, p in ipairs(list) do p[2](p[1], p[3], p[4]) end
    -- Another font is another width: names are cut, and lists counted, anew.
    for _, c in pairs(ns.Summon and ns.Summon.all or {}) do
        if c.open and not c.folded and c.refresh then c.refresh() end
        ns.Summon.PaintBar(c)
    end
end

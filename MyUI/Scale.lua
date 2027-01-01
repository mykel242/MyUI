-- MyUI :: Scale.lua
-- The single place SPEC.md's numbers become WoW coordinates.
--
-- SPEC.md gives every coordinate against a mock canvas 960 tall. WoW's UI is
-- 768 units tall only at UI scale 1: it is 768 / scale, so 1200 on a 4K
-- screen at 0.64. The first version took 768 for granted, and everything
-- drew at 64% of its size there (Mykel, 2027-01-01: "I'd like big easy to
-- see indicators and text instead of reaching for reading glasses").
--
-- So a mock pixel is UIParent's height / 960, times the player's own size
-- (/myui size). Worked out ONCE, at login, before any frame is built
-- (Scale.Lock): frames are sized as they are made, so a factor that moved
-- later would leave half the HUD at each size. A change waits for /reload.
--
-- "1px" in SPEC.md means one PHYSICAL pixel, not one mock pixel. A hairline
-- scaled by 0.8 would land on 2.4 physical pixels at this machine's 3 px/unit
-- and render as a soft grey smear, which is the opposite of what a flat
-- 1px-geometry design asks for. Hairline() answers that separately.

local ADDON, ns = ...

local Scale = {}
ns.Scale = Scale

local VIRTUAL_HEIGHT = 768
local MOCK_HEIGHT    = 960

-- At UI scale 1, and until Lock has run.
Scale.BASE = VIRTUAL_HEIGHT / MOCK_HEIGHT   -- 0.8
Scale.MOCK_TO_UNIT = Scale.BASE

-- The player's size, in percent of SPEC's.
Scale.SIZE_MIN, Scale.SIZE_MAX, Scale.SIZE_DEFAULT = 70, 150, 100

function Scale.Size()
    local s = ns.db and ns.db.size
    if type(s) ~= "number" or s < Scale.SIZE_MIN or s > Scale.SIZE_MAX then return Scale.SIZE_DEFAULT end
    return s
end

--- Store a size. It applies on /reload. Returns it, or nil out of range.
function Scale.SetSize(s)
    if type(s) ~= "number" or s < Scale.SIZE_MIN or s > Scale.SIZE_MAX or not ns.db then return nil end
    ns.db.size = s ~= Scale.SIZE_DEFAULT and s or nil
    return s
end

--- What the factor should be on this screen, at the player's size.
function Scale.Factor()
    local h = ns.Compat.Get(_G.UIParent, "GetHeight")
    if type(h) ~= "number" or h <= 0 then h = VIRTUAL_HEIGHT end
    return h / MOCK_HEIGHT * Scale.Size() / 100
end

--- Fix the factor for the session. Core calls it before building anything.
function Scale.Lock()
    Scale.MOCK_TO_UNIT = Scale.Factor()
    return Scale.MOCK_TO_UNIT
end

--- Is the HUD drawn at another size than this screen and setting ask for?
function Scale.NeedsReload()
    return math.abs(Scale.Factor() - Scale.MOCK_TO_UNIT) > 0.005
end

--- UI units across, as the room they give a HUD of this size: what they
-- would be if the HUD were drawn at BASE. Room and its inverse.
function Scale.Room(units) return units * Scale.BASE / Scale.MOCK_TO_UNIT end
function Scale.FromRoom(room) return room * Scale.MOCK_TO_UNIT / Scale.BASE end

--- A SPEC.md coordinate, in UI units.
function Scale.U(mockPx)
    return mockPx * Scale.MOCK_TO_UNIT
end

--- How many physical pixels one UI unit covers, in UIParent's space.
-- Derived from the 768-unit virtual screen invariant. Ported from the Rebar
-- project's Grid.lua, where it was verified by decoding a native 5120x2880
-- screenshot rather than by inspection.
function Scale.PixelsPerUnit()
    local getSize = _G.GetPhysicalScreenSize
    if type(getSize) ~= "function" then
        return nil
    end
    local ok, _, physHeight = pcall(getSize)
    if not ok or type(physHeight) ~= "number" or physHeight <= 0 then
        return nil
    end
    local scale = ns.Compat.Get(_G.UIParent, "GetEffectiveScale")
    if type(scale) ~= "number" or scale <= 0 then
        return nil
    end
    return scale * physHeight / VIRTUAL_HEIGHT
end

--- The thickness, in UI units, of a line exactly one physical pixel wide.
-- Falls back to one unit if the client cannot tell us, which is visible but
-- never zero -- a hairline that rounds to nothing is worse than a thick one.
function Scale.Hairline()
    local perUnit = Scale.PixelsPerUnit()
    if not perUnit then
        return 1
    end
    return 1 / perUnit
end

--- Snap a UI coordinate to the nearest physical pixel boundary.
function Scale.Snap(value)
    local perUnit = Scale.PixelsPerUnit()
    if not perUnit then
        return value
    end
    return math.floor(value * perUnit + 0.5) / perUnit
end

--- True when one UI unit is a whole number of physical pixels, which is the
-- condition for any integer-positioned frame to render crisply. Reported by
-- /myui audit so a blurry UI has an explanation rather than a mystery.
function Scale.IsPixelPerfect()
    local perUnit = Scale.PixelsPerUnit()
    if not perUnit then
        return nil, nil
    end
    return math.abs(perUnit - math.floor(perUnit + 0.5)) < 1e-6, perUnit
end

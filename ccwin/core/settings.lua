--- CC-Windows - settings schema, parsing and migration.
--
-- The boot sequence used to carry this code inline. Keeping it in one
-- module makes the parser reachable by the fuzz tests and gives every
-- caller the same bounded, validated behaviour:
--
--   * the file is capped by the caller (storage.read), never slurped;
--   * unserialise is wrapped, so a corrupt file becomes defaults plus a
--     warning instead of a boot failure;
--   * every known key is checked against its schema, and a bad value is
--     repaired in memory;
--   * unknown keys survive, so an older build cannot erase a newer one;
--   * window geometry is sanitised entry by entry.
local settings = {}

settings.MAX_BYTES = 65536
settings.SCHEMA = 2
settings.MAX_GEOMETRY = 64

settings.DEFAULTS = {
    theme = "light",
    wallpaper = "picture",
    wallpaperPath = "/ccwin/images/landscape.cwp",
    wallpaperFit = "stretch",
    wallpaperColour = "#3A6EA5",
    accentColour = "#0078D4",
    clockSeconds = false,
    lastPath = "/",
    iconSize = "medium",
    taskbarPosition = "bottom",
    uiDensity = "normal",
    reduceMotion = false,
    windowGeometry = {},
}

local DEFAULTS = settings.DEFAULTS

local function isHexColour(v)
    return type(v) == "string" and v:match("^#%x%x%x%x%x%x$") ~= nil
end
settings.isHexColour = isHexColour

local function isColour(v)
    if isHexColour(v) then return true end
    return type(v) == "number" and v >= 0 and v <= 255 and v == math.floor(v)
end
settings.isColour = isColour

local function isPath(v)
    return type(v) == "string" and v ~= "" and #v <= 255 and not v:find("%c")
end
settings.isPath = isPath

local function cloneDefault(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do copy[k] = cloneDefault(v) end
    return copy
end

local function isFinite(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

--- Keep only well-formed { x, y, w, h } entries with string app ids.
-- A malformed entry is dropped instead of reaching wm.create later.
local function sanitiseGeometry(map)
    if type(map) ~= "table" then return nil, false end
    local clean, dropped, n = {}, false, 0
    for id, rect in pairs(map) do
        n = n + 1
        local keep = type(id) == "string" and #id > 0 and #id <= 64
            and type(rect) == "table"
        if keep then
            for i = 1, 4 do
                if not isFinite(rect[i]) then keep = false break end
            end
        end
        if keep and n <= settings.MAX_GEOMETRY then
            clean[id] = { rect[1], rect[2], rect[3], rect[4] }
        else
            dropped = true
        end
    end
    if n > settings.MAX_GEOMETRY then dropped = true end
    return clean, dropped
end

local function applyDefaults(t)
    for k, v in pairs(DEFAULTS) do t[k] = cloneDefault(v) end
    t.schema = settings.SCHEMA
end

--- Parse settings.cfg contents.
--
-- `src` is the file body, or nil when the file is absent. Options:
--   tooLarge  - the file was refused by the byte cap
--   readError - the file exists but could not be read
--   safeMode  - the previous boot did not finish; use defaults in memory
--
-- Returns the settings table and a list of warning strings.
function settings.parse(src, opts)
    opts = opts or {}
    local t, warnings = {}, {}
    local function warn(msg) warnings[#warnings + 1] = msg end

    if type(src) == "string" then
        local ok, data = pcall(textutils.unserialise, src)
        if ok and type(data) == "table" then
            t = data
        else
            warn("settings.cfg is unreadable; defaults restored in memory")
        end
    elseif src ~= nil then
        warn("settings.cfg is unreadable; defaults restored in memory")
    elseif opts.tooLarge then
        warn("settings.cfg is too large; defaults restored in memory")
    elseif opts.readError then
        warn("settings.cfg is unreadable; defaults restored in memory")
    end

    -- Older builds kept the two built-in wallpapers as setting names;
    -- both are image files now, so the choice carries over as the file
    -- showing the very same picture.
    if t.wallpaper == "landscape" then
        t.wallpaper = "picture"
        t.wallpaperPath = "/ccwin/images/landscape.cwp"
    elseif t.wallpaper == "gradient" then
        t.wallpaper = "picture"
        t.wallpaperPath = "/ccwin/images/gradient.cwp"
    end

    local function repair(key, fallback, valid)
        local v = t[key]
        if v == nil then
            t[key] = cloneDefault(fallback)
        elseif not valid(v) then
            warn("settings." .. key .. " repaired")
            t[key] = cloneDefault(fallback)
        end
    end

    repair("theme", DEFAULTS.theme,
        function(v) return v == "light" or v == "dark" or v == "high-contrast" end)
    repair("wallpaper", DEFAULTS.wallpaper,
        function(v) return v == "picture" or v == "solid" end)
    repair("wallpaperPath", DEFAULTS.wallpaperPath, isPath)
    repair("wallpaperFit", DEFAULTS.wallpaperFit,
        function(v) return v == "stretch" or v == "fill" or v == "fit"
            or v == "center" or v == "tile" end)
    repair("wallpaperColour", DEFAULTS.wallpaperColour, isColour)
    repair("accentColour", DEFAULTS.accentColour, isColour)
    repair("clockSeconds", DEFAULTS.clockSeconds, function(v) return type(v) == "boolean" end)
    repair("lastPath", DEFAULTS.lastPath, isPath)
    repair("iconSize", DEFAULTS.iconSize,
        function(v) return v == "small" or v == "medium" or v == "large" end)
    repair("taskbarPosition", DEFAULTS.taskbarPosition,
        function(v) return v == "bottom" or v == "top" end)
    repair("uiDensity", DEFAULTS.uiDensity,
        function(v) return v == "compact" or v == "normal" or v == "comfortable" end)
    repair("reduceMotion", DEFAULTS.reduceMotion, function(v) return type(v) == "boolean" end)
    repair("windowGeometry", DEFAULTS.windowGeometry, function(v) return type(v) == "table" end)

    local geometry, dropped = sanitiseGeometry(t.windowGeometry)
    if dropped then
        warn("settings.windowGeometry repaired")
        t.windowGeometry = geometry or {}
    end

    -- Unknown keys are kept: a newer build may have written them and an
    -- older one must not throw them away.
    t.schema = settings.SCHEMA

    if opts.safeMode then
        -- Never repeat a boot that crashed halfway: use known-good values
        -- in memory only. The user's file is left untouched until they
        -- change something themselves.
        applyDefaults(t)
        warn("previous boot did not finish; safe defaults in use")
    end

    return t, warnings
end

--- Serialise settings for storage.write, or nil when they cannot be written.
function settings.serialise(t)
    local ok, data = pcall(textutils.serialise, t)
    if not ok or type(data) ~= "string" then return nil end
    return data .. "\n"
end

--- A stable, printable summary for the diagnostics report.
function settings.summary(t)
    if type(t) ~= "table" then return {} end
    local keys = {
        "theme", "wallpaper", "wallpaperPath", "wallpaperFit",
        "wallpaperColour", "accentColour", "clockSeconds", "lastPath",
        "iconSize", "taskbarPosition", "uiDensity", "reduceMotion",
    }
    local out = {}
    for _, key in ipairs(keys) do
        local v = t[key]
        if type(v) ~= "table" then
            out[#out + 1] = key .. "=" .. tostring(v)
        end
    end
    local n = 0
    if type(t.windowGeometry) == "table" then
        for _ in pairs(t.windowGeometry) do n = n + 1 end
    end
    out[#out + 1] = "windowGeometry=" .. n .. " entr" .. (n == 1 and "y" or "ies")
    return out
end

return settings

--- CC-Windows - runtime diagnostics and support reports.
--
-- The raw fault log stays in /ccwin/last-error.log. This module keeps the
-- smaller, bounded picture that is useful while the computer is running:
-- how many faults happened, where, when, and enough boot/disk/graphics
-- facts to diagnose a report without guessing.
--
-- Everything here is guarded: a missing optional API must never turn a
-- diagnostic into another fault.
local diagnostics = {}

local MAX_FAULTS = 24
local MAX_NOTES = 12
local REPORT_MAX = 16384
local LOG_TAIL = 2048

local state = {
    base = "/ccwin",
    faults = {},
    notes = {},
    total = 0,
    last = nil,
    safeMode = false,
    startedAt = nil,
    startedClock = nil,
    bootedAt = nil,
    settings = nil,
    settingsSummary = nil,
    storage = nil,
    gfx = nil,
    version = nil,
}

local function now()
    local ok, t = pcall(os.time)
    if ok and type(t) == "number" then return t end
    return 0
end

local function cpuClock()
    local ok, t = pcall(os.clock)
    if ok and type(t) == "number" then return t end
    return 0
end

local function clip(text, limit)
    text = tostring(text or "")
    if #text > limit then text = text:sub(1, limit - 3) .. "..." end
    return text
end

local function cleanLine(text)
    return clip(tostring(text or ""):gsub("[\r\n]+", " "), 240)
end

local function stamp(t)
    if not t or t <= 0 then return "??:??:??" end
    local ok, text = pcall(os.date, "%Y-%m-%d %H:%M:%S", t)
    if ok and type(text) == "string" then return text end
    return tostring(t)
end

--- Attach or refresh the live context. Later calls merge fields, so the
-- boot can attach storage early and settings/gfx/version a little later.
function diagnostics.attach(opts)
    opts = opts or {}
    local fields = {
        "base", "safeMode", "settings", "settingsSummary", "storage",
        "gfx", "version",
    }
    for _, key in ipairs(fields) do
        if opts[key] ~= nil then state[key] = opts[key] end
    end
    if opts.startedAt then state.startedAt = opts.startedAt end
    if not state.startedAt then
        state.startedAt = now()
        state.startedClock = cpuClock()
    end
end

--- Record a fault for the in-memory ring. Repeats of the same message are
-- coalesced so a render loop cannot flush the useful history.
function diagnostics.fault(where, err)
    local whereText = clip(tostring(where or "?"), 80)
    local message = cleanLine(err or "unknown error")
    local last = state.faults[#state.faults]
    if last and last.where == whereText and last.msg == message then
        last.count = last.count + 1
        last.time = now()
    else
        last = { where = whereText, msg = message, count = 1, time = now() }
        state.faults[#state.faults + 1] = last
        if #state.faults > MAX_FAULTS then table.remove(state.faults, 1) end
    end
    state.total = state.total + 1
    state.last = last
    return last
end

--- A non-fault event worth keeping in a report (maintenance, recovery,
-- update rollback, safe mode).
function diagnostics.note(where, message)
    state.notes[#state.notes + 1] = {
        where = clip(tostring(where or "note"), 64),
        msg = cleanLine(message),
        time = now(),
    }
    if #state.notes > MAX_NOTES then table.remove(state.notes, 1) end
end

function diagnostics.booted()
    state.bootedAt = now()
    diagnostics.note("boot", "desktop ready")
end

function diagnostics.count() return state.total end
function diagnostics.faults() return state.faults end

function diagnostics.lastFault()
    local f = state.last
    if not f then return nil end
    local suffix = f.count > 1 and (" (x" .. f.count .. ")") or ""
    return f.where .. ": " .. f.msg .. suffix
end

function diagnostics.lastText()
    return diagnostics.lastFault() or "(none this boot)"
end

local function components()
    local storage = state.storage
    if not storage then return "unknown" end
    local data = storage.read(state.base .. "/.installed-manifest", 262144)
    if not data then return "unknown (manual install or pre-1.3)" end
    local seen = {}
    for line in data:gmatch("[^\r\n]+") do
        local comp = line:match("^%d+%s+%x+%s+%S+%s+%S+%s+(%S+)$")
        if comp then seen[comp] = true end
    end
    local out = {}
    for _, comp in ipairs { "core", "standard", "extras" } do
        if seen[comp] then out[#out + 1] = comp end
    end
    if #out == 0 then return "unknown" end
    return table.concat(out, ", ")
end

local function fmtBytes(n)
    n = tonumber(n)
    if not n then return nil end
    if n >= 1024 * 1024 * 1024 then return ("%.2f GB"):format(n / (1024 * 1024 * 1024)) end
    if n >= 1024 * 1024 then return ("%.1f MB"):format(n / (1024 * 1024)) end
    if n >= 1024 then return ("%.1f KB"):format(n / 1024) end
    return n .. " B"
end

local function fmtUptime(sec)
    sec = math.floor(tonumber(sec) or 0)
    if sec < 0 then sec = 0 end
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    if h > 0 then return ("%dh %02dm %02ds"):format(h, m, s) end
    if m > 0 then return ("%dm %02ds"):format(m, s) end
    return ("%ds"):format(s)
end

local function versionText()
    if state.version then return tostring(state.version) end
    if state.storage then
        local data = state.storage.read(state.base .. "/version", 64)
        if data then return clip((data:gsub("%s+$", "")), 32) end
    end
    return "unknown"
end

local function fileExists(path)
    local ok, yes = pcall(fs.exists, path)
    return ok and yes == true
end

--- Build the support report. The result is plain text, capped so writing it
-- can never fill the disk by itself.
function diagnostics.report()
    local lines = {}
    local function add(fmt, ...)
        if select("#", ...) > 0 then
            lines[#lines + 1] = string.format(fmt, ...)
        else
            lines[#lines + 1] = fmt
        end
    end

    add("CC-Windows diagnostics")
    add("Generated: %s", stamp(now()))
    add("Version: %s", versionText())
    add("Safe mode: %s", state.safeMode and "yes" or "no")
    add("Booted: %s", state.bootedAt and stamp(state.bootedAt) or "still booting")
    local wall = state.startedAt and (now() - state.startedAt) or 0
    add("Uptime: %s (CPU %.1fs)", fmtUptime(wall),
        math.max(0, cpuClock() - (state.startedClock or 0)))
    add("")

    local okId, computerID = pcall(os.getComputerID)
    local okLabel, label = pcall(os.getComputerLabel)
    add("Computer: #%s%s",
        okId and tostring(computerID) or "?",
        (okLabel and label) and (" \"" .. clip(label, 48) .. "\"") or "")
    local okVer, osVer = pcall(os.version)
    add("CraftOS: %s", okVer and tostring(osVer) or "?")
    add("Lua: %s", tostring(_VERSION))

    local screen = "unknown"
    if state.gfx then
        local ok, w, h = pcall(state.gfx.size)
        if ok and w and h then screen = ("%dx%d pixels"):format(w, h) end
    else
        local ok, w, h = pcall(term.getSize)
        if ok and w and h then screen = ("%dx%d chars"):format(w, h) end
    end
    local native = term.native and term.native()
    local mode = "?"
    if native and type(native.getGraphicsMode) == "function" then
        local ok, m = pcall(native.getGraphicsMode)
        if ok then mode = tostring(m) end
    end
    add("Screen: %s, graphics mode %s", screen, mode)
    local okMem, mem = pcall(function() return collectgarbage("count") end)
    if okMem and type(mem) == "number" then
        add("Memory used: %s", fmtBytes(mem * 1024) or "unknown")
    end

    local okFree, free = pcall(fs.getFreeSpace, "/")
    local okCap, cap = pcall(fs.getCapacity, "/")
    if okFree and type(free) == "number" then
        local value = fmtBytes(free)
        if okCap and type(cap) == "number" then
            value = value .. " of " .. (fmtBytes(cap) or "?")
        end
        add("Disk free: %s", value)
    end

    add("Components: %s", components())
    add("Update journal: %s", fileExists(state.base .. "/.update/journal")
        and "present (recovery pending)" or "none")
    add("Boot marker: %s", fileExists(state.base .. "/booting")
        and "present" or "cleared")
    add("")

    if state.settingsSummary then
        local ok, summary = pcall(state.settingsSummary)
        if ok and type(summary) == "table" and #summary > 0 then
            add("Settings: %s", table.concat(summary, ", "))
            add("")
        end
    end

    add("Faults this boot: %d", state.total)
    if #state.faults == 0 then
        add("  (none)")
    else
        for _, f in ipairs(state.faults) do
            add("  [%s] %s: %s%s", stamp(f.time), f.where, f.msg,
                f.count > 1 and (" (x" .. f.count .. ")") or "")
        end
    end

    if #state.notes > 0 then
        add("")
        add("Notes:")
        for _, n in ipairs(state.notes) do
            add("  [%s] %s: %s", stamp(n.time), n.where, n.msg)
        end
    end

    local storage = state.storage
    if storage then
        local log = storage.read(state.base .. "/last-error.log", 32768)
        if log and #log > 0 then
            local tail = log
            if #tail > LOG_TAIL then tail = tail:sub(#tail - LOG_TAIL + 1) end
            add("")
            add("last-error.log (newest %d bytes):", #tail)
            for line in tail:gmatch("[^\r\n]+") do add("  " .. line) end
        end
    end

    local text = table.concat(lines, "\n") .. "\n"
    if #text > REPORT_MAX then
        text = text:sub(1, REPORT_MAX - 40) .. "\n... report truncated ...\n"
    end
    return text
end

--- Write the report next to the OS. Returns true,path or false,why.
function diagnostics.saveReport()
    local storage = state.storage
    if not storage then return false, "storage is not attached" end
    local path = state.base .. "/diagnostics.txt"
    local ok, why = storage.write(path, diagnostics.report(), { backup = false })
    if not ok then return false, tostring(why or "write failed") end
    return true, path
end

return diagnostics

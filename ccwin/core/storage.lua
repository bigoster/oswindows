--- CC-Windows - safe file input/output.
--
-- Every write that matters goes through this module: the bytes land in a
-- ".new" sibling first, are read back to prove they all arrived, and only
-- then replace the real file.  A previous copy is kept as ".bak" when the
-- caller asks for one, so a power cut can never truncate a document.
--
-- Nothing here may ever throw: callers treat `false, why` as a normal
-- outcome (a full disk, a read-only mount, a missing folder).
local storage = {}

storage.LOG_MAX = 32768
storage.CACHE_MAX = 131072
storage.SWEEP_MAX_FILES = 5000
storage.SWEEP_MAX_DEPTH = 8

--- Size of a file, or nil when it is missing or unreadable.
function storage.size(path)
    if type(path) ~= "string" or path == "" then return nil end
    local ok, n = pcall(fs.getSize, path)
    if ok and type(n) == "number" then return n end
    return nil
end

function storage.exists(path)
    if type(path) ~= "string" or path == "" then return false end
    local ok, yes = pcall(fs.exists, path)
    return ok and yes == true
end

function storage.isDir(path)
    if type(path) ~= "string" or path == "" then return false end
    local ok, yes = pcall(fs.isDir, path)
    return ok and yes == true
end

--- Reject paths a sane filesystem cannot hold. Reads stay permissive so old
-- files remain reachable; writes refuse control characters and empty names.
function storage.validPath(path)
    if type(path) ~= "string" or path == "" or #path > 1024 then return false end
    return path:find("[%z\1-\31]") == nil
end

--- Read at most `maxBytes` from a file.  Files that claim to be larger are
--- refused before they can exhaust the heap.
function storage.read(path, maxBytes)
    if type(path) ~= "string" or path == "" then return nil end
    local n = storage.size(path)
    if not n then return nil end
    if maxBytes and n > maxBytes then return nil, "file is too large" end
    local okOpen, f, why = pcall(fs.open, path, "r")
    if not okOpen or not f then return nil, why end
    if type(f.readAll) ~= "function" then
        pcall(f.close)
        return nil, "not a file"
    end
    local ok, data = pcall(f.readAll)
    pcall(f.close)
    if not ok or type(data) ~= "string" then return nil end
    if maxBytes and #data > maxBytes then return nil, "file is too large" end
    return data
end

local function copyFile(from, to)
    local expected = storage.size(from)
    local ok = pcall(fs.copy, from, to)
    if not ok or not storage.exists(to) or storage.isDir(to) then return false end
    if expected and storage.size(to) ~= expected then
        pcall(fs.delete, to)
        return false
    end
    return true
end

local function moveFile(from, to)
    local ok = pcall(fs.move, from, to)
    -- A successful move is proved by where the bytes ended up, not by a
    -- return value: some hosts return true, some return nothing.
    if ok and storage.exists(to) and not storage.exists(from) then return true end
    -- Fallback for hosts that cannot rename. Delete the destination first:
    -- copying over a live file could truncate it if the power fails.
    if storage.exists(to) and not storage.isDir(to) then pcall(fs.delete, to) end
    if copyFile(from, to) then
        pcall(fs.delete, from)
        return true
    end
    return false
end

--- Create a directory and any missing parents. CraftOS hosts differ: some
-- make the whole chain, some only one level, so walk it ourselves.
local function ensureDir(dir)
    if dir == nil or dir == "" or dir == "/" then return true end
    if storage.isDir(dir) then return true end
    local parent = dir:match("^(.*)/[^/]+$")
    if parent and parent ~= "" and parent ~= dir then ensureDir(parent) end
    pcall(fs.makeDir, dir)
    return storage.isDir(dir)
end

function storage.makeDirs(dir) return ensureDir(dir) end

--- Replace `path` with `data`, atomically from the reader's point of view.
-- Options: `backup = true` keeps the old contents in `path .. ".bak"`,
-- `makeDirs = false` refuses to create a missing parent folder.
-- Returns true, or false plus a short reason.
function storage.write(path, data, opts)
    if not storage.validPath(path) then return false, "bad path" end
    if type(data) ~= "string" then return false, "bad data" end
    opts = opts or {}
    local tmp = path .. ".new"
    local bak = path .. ".bak"

    local dir = path:match("^(.*)/[^/]*$")
    if dir and dir ~= "" and not storage.isDir(dir) then
        if opts.makeDirs == false then return false, "missing folder " .. dir end
        if not ensureDir(dir) then return false, "cannot create " .. dir end
    end

    local had = storage.exists(path) and not storage.isDir(path)
    local oldSize = had and (storage.size(path) or 0) or 0
    local needed = #data + 1024 + (had and opts.backup and oldSize or 0)
    local free = storage.freeSpace(path)
    if free and free < needed then
        return false, "not enough disk space"
    end

    if storage.exists(tmp) then pcall(fs.delete, tmp) end
    local okOpen, f, why = pcall(fs.open, tmp, "w")
    if not okOpen or not f then
        return false, why or ("cannot write " .. tmp)
    end
    local ok, err = pcall(f.write, data)
    if ok then ok, err = pcall(f.close) end
    if not ok then
        pcall(fs.delete, tmp)
        return false, tostring(err)
    end

    -- Verify the bytes, not just the length. A driver that drops part of a
    -- write but still reports the original size must not reach the live file.
    local check, readWhy = storage.read(tmp, #data + 1)
    if check ~= data then
        pcall(fs.delete, tmp)
        return false, readWhy or "short write"
    end

    if had and opts.backup then
        pcall(fs.delete, bak)
        if not moveFile(path, bak) then
            pcall(fs.delete, tmp)
            return false, "cannot keep a backup"
        end
    elseif had then
        pcall(fs.delete, path)
    end

    if not moveFile(tmp, path) then
        -- Put the old file back when the swap failed halfway through.
        if had and opts.backup and storage.exists(bak) then
            if copyFile(bak, path) then pcall(fs.delete, bak) end
        end
        pcall(fs.delete, tmp)
        return false, "cannot replace " .. path
    end

    local written = storage.size(path)
    if written and written ~= #data then
        if had and opts.backup and storage.exists(bak) then
            pcall(fs.delete, path)
            if copyFile(bak, path) then pcall(fs.delete, bak) end
        end
        return false, "write did not reach " .. path
    end
    -- The backup is only needed while the swap is in flight. Leaving it
    -- behind would look like corrupt residue on every later boot.
    if storage.exists(bak) then pcall(fs.delete, bak) end
    return true
end

--- Append to a log-like file, keeping only the newest `maxBytes` bytes.
function storage.append(path, data, maxBytes)
    if type(data) ~= "string" or data == "" then return true end
    maxBytes = maxBytes or storage.LOG_MAX
    local old = storage.read(path, maxBytes) or ""
    local out = old .. data
    if #out > maxBytes then out = out:sub(#out - maxBytes + 1) end
    return storage.write(path, out, { backup = false })
end

--- Cut a log file down to its newest `maxBytes` bytes. Unlike append(),
-- this also trims a file someone else wrote (or an older build grew).
function storage.trim(path, maxBytes)
    local n = storage.size(path)
    if not n then return false end
    maxBytes = maxBytes or storage.LOG_MAX
    if n <= maxBytes then return false end
    local data = storage.read(path, n)
    if not data then return false end
    return storage.write(path, data:sub(#data - maxBytes + 1), { backup = false })
end

--- Every file under `dir`, as { path, size } records.
function storage.listFiles(dir, out, depth)
    out = out or {}
    depth = depth or 0
    if depth > storage.SWEEP_MAX_DEPTH then return out end
    if not storage.isDir(dir) then return out end
    local ok, names = pcall(fs.list, dir)
    if not ok or type(names) ~= "table" then return out end
    for _, name in ipairs(names) do
        local p = dir .. "/" .. name
        if storage.isDir(p) then
            storage.listFiles(p, out, depth + 1)
        else
            out[#out + 1] = { path = p, size = storage.size(p) or 0 }
        end
    end
    return out
end

--- Total bytes of a directory tree.
function storage.treeSize(dir)
    local total = 0
    for _, f in ipairs(storage.listFiles(dir)) do total = total + f.size end
    return total
end

--- Keep a cache directory at or below `maxBytes`, deleting the oldest
-- files first. CraftOS exposes fs.getLastModified; when it does not, the
-- directory order is used instead. Returns the number of bytes freed.
function storage.capCache(dir, maxBytes)
    maxBytes = maxBytes or storage.CACHE_MAX
    local files = storage.listFiles(dir)
    local total = 0
    for _, f in ipairs(files) do total = total + f.size end
    if total <= maxBytes then return 0 end
    if type(fs.getLastModified) == "function" then
        table.sort(files, function(a, b)
            local oka, ta = pcall(fs.getLastModified, a.path)
            local okb, tb = pcall(fs.getLastModified, b.path)
            if oka and okb and ta ~= tb then return ta < tb end
            return a.path < b.path
        end)
    end
    local freed = 0
    for _, f in ipairs(files) do
        if total <= maxBytes then break end
        if storage.delete(f.path) then
            total = total - f.size
            freed = freed + f.size
        end
    end
    return freed
end

--- Boot-time sweep of a directory tree:
--   * an orphaned `.bak` whose live file vanished is restored;
--   * a `.new` whose live file exists (or now does) is removed;
--   * a `.new` with no live file and no backup is left alone, because it
--     may be the only copy of a user's file.
-- `.update` is never touched: startup.lua owns that transaction.
function storage.sweep(dir, stats)
    stats = stats or { temps = 0, restored = 0, orphans = 0, errors = 0, files = 0 }
    if not storage.isDir(dir) then return stats end

    local function restore(base)
        if storage.recover(base) then
            stats.restored = stats.restored + 1
            if storage.exists(base .. ".new") and storage.delete(base .. ".new") then
                stats.temps = stats.temps + 1
            end
        end
    end

    local function cleanTemp(p)
        local base = p:sub(1, -5)
        if storage.exists(base) and not storage.isDir(base) then
            if storage.delete(p) then stats.temps = stats.temps + 1 end
        elseif storage.exists(base .. ".bak") then
            restore(base)
            if storage.exists(p) and storage.delete(p) then
                stats.temps = stats.temps + 1
            end
        else
            stats.orphans = stats.orphans + 1
        end
    end

    local function walk(d, depth)
        if depth > storage.SWEEP_MAX_DEPTH or stats.files > storage.SWEEP_MAX_FILES then
            return
        end
        local ok, names = pcall(fs.list, d)
        if not ok or type(names) ~= "table" then
            stats.errors = stats.errors + 1
            return
        end
        for _, name in ipairs(names) do
            local p = d .. "/" .. name
            if storage.isDir(p) then
                if name ~= ".update" and name ~= ".git" then walk(p, depth + 1) end
            else
                stats.files = stats.files + 1
                if name:sub(-4) == ".new" then
                    cleanTemp(p)
                elseif name:sub(-4) == ".bak" then
                    local base = p:sub(1, -5)
                    if storage.exists(base) then
                        -- The live file is present, so this is a finished
                        -- write's old copy, not a recovery candidate.
                        if storage.delete(p) then stats.temps = stats.temps + 1 end
                    else
                        restore(base)
                    end
                end
            end
        end
    end

    walk(dir, 0)
    return stats
end

--- Housekeeping at boot: restore settings from their backup if a power cut
-- lost the live file, trim the log and any cache, sweep stale temp files and
-- recover orphaned backups. `opts` = { base, settings, log, cache, cacheMax,
-- sweep = { "/ccwin", "/desktop" } }.
-- Returns true plus a stats table (the old boolean callers still work).
function storage.maintain(opts)
    opts = opts or {}
    local stats = {
        settingsRestored = false,
        cacheFreed = 0,
        logTrimmed = false,
        temps = 0,
        restored = 0,
        orphans = 0,
        errors = 0,
        files = 0,
    }

    local settings = opts.settings
    if settings then
        if not storage.exists(settings) and storage.exists(settings .. ".bak") then
            stats.settingsRestored = copyFile(settings .. ".bak", settings)
        end
        -- The backup exists only to bridge a crash between the two moves.
        -- Once the live file is proven present it is stale.
        if storage.exists(settings) and storage.exists(settings .. ".bak") then
            pcall(fs.delete, settings .. ".bak")
        end
        pcall(fs.delete, settings .. ".new")
    end
    if opts.log then
        stats.logTrimmed = storage.trim(opts.log, opts.logMax or storage.LOG_MAX) == true
    end
    if opts.cache then
        stats.cacheFreed = storage.capCache(opts.cache, opts.cacheMax or storage.CACHE_MAX)
    end
    if opts.base then
        pcall(fs.delete, opts.base .. "/.installed-manifest.new")
        pcall(fs.delete, opts.base .. "/version.new")
    end

    local dirs = opts.sweep
    if type(dirs) == "string" then dirs = { dirs } end
    if type(dirs) == "table" then
        for _, dir in ipairs(dirs) do
            if type(dir) == "string" and dir ~= "" then
                local s = storage.sweep(dir)
                stats.temps = stats.temps + s.temps
                stats.restored = stats.restored + s.restored
                stats.orphans = stats.orphans + s.orphans
                stats.errors = stats.errors + s.errors
                stats.files = stats.files + s.files
            end
        end
    end
    return true, stats
end

--- If `path` vanished in the middle of a write, restore its backup.
-- Returns true when a file was recovered.
function storage.recover(path)
    if type(path) ~= "string" or path == "" then return false end
    local tmp, bak = path .. ".new", path .. ".bak"
    if storage.exists(path) then
        -- A stale staging file from a crash can be discarded safely, and a
        -- backup is stale once the live file is present.
        pcall(fs.delete, tmp)
        if storage.exists(bak) then pcall(fs.delete, bak) end
        return false
    end
    if storage.exists(bak) and not storage.isDir(bak) then
        if copyFile(bak, path) then
            pcall(fs.delete, bak)
            return true
        end
    end
    return false
end

function storage.delete(path)
    if type(path) ~= "string" or path == "" then return false end
    pcall(fs.delete, path)
    local gone = not storage.exists(path)
    if gone then
        pcall(fs.delete, path .. ".new")
        pcall(fs.delete, path .. ".bak")
    end
    return gone
end

function storage.makeDir(path)
    if storage.isDir(path) then return true end
    pcall(fs.makeDir, path)
    return storage.isDir(path)
end

--- Free bytes on the filesystem holding `path`, or nil where the host has
--- no way to ask (older CC versions).
function storage.freeSpace(path)
    if type(fs.getFreeSpace) ~= "function" then return nil end
    local ok, n = pcall(fs.getFreeSpace, path or "/")
    if ok and type(n) == "number" then return n end
    return nil
end

--- True unless the filesystem positively reports less room than asked.
function storage.hasSpace(path, bytes)
    local free = storage.freeSpace(path)
    if not free then return true end
    return free >= (bytes or 0) + 1024
end

return storage

--- CC-Windows - clipboard.
--
-- One slot shared by every app: either text or a list of file paths with
-- a cut flag. Apps put things here themselves; the window manager turns
-- Ctrl+C / Ctrl+X / Ctrl+V into calls on the focused window.
local clipboard = {}

local item = nil

function clipboard.set(entry)
    if type(entry) ~= "table" then
        item = nil
        return nil
    end
    item = entry
    return item
end

function clipboard.get() return item end
function clipboard.clear() item = nil end
function clipboard.isEmpty() return item == nil end
function clipboard.has() return item ~= nil end

function clipboard.text()
    if item and item.kind == "text" then return item.text end
    return nil
end

function clipboard.files()
    if item and item.kind == "files" then
        return item.paths, item.cut == true
    end
    return nil, false
end

function clipboard.copyText(text, label)
    if type(text) ~= "string" then return end
    item = { kind = "text", text = text, label = label }
end

function clipboard.copyFiles(paths, cut)
    if type(paths) ~= "table" or #paths == 0 then return end
    local copy = {}
    for _, p in ipairs(paths) do copy[#copy + 1] = p end
    item = { kind = "files", paths = copy, cut = cut == true }
end

--- What a paste would insert into a text field, or nil.
function clipboard.pasteText()
    if item and item.kind == "text" then return item.text end
    local paths = clipboard.files()
    if paths and #paths > 0 then return table.concat(paths, "\n") end
    return nil
end

return clipboard

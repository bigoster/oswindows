--- CC-Windows - notifications.
--
-- A toast appears above the taskbar and puts itself away; the action
-- centre keeps the history and is opened from the tray bell or Alt+N.
-- Nothing here ever opens a window or steals focus, so background events
-- (a fabric message, a finished update, safe mode) no longer interrupt
-- whatever the user was doing.
local notify = {}

local gfx, theme, widgets, icons, wm, C, state
local toasts, history = {}, {}
local centre = false
local nextId = 1
local scroll = 0
local toastRects, clearRect, panelRect = {}, nil, nil

local MAX_HISTORY = 30
local MAX_TOASTS = 3
local TOAST_W, TOAST_H = 168, 30
local PAD = 4

local char, floor = string.char, math.floor
local min, max = math.min, math.max

function notify.attach(d)
    gfx, theme, widgets, icons = d.gfx, d.theme, d.widgets, d.icons
    wm, state = d.wm, d.state
    C = theme.C
    toasts, history = {}, {}
    centre, scroll = false, 0
end

local function barRect()
    if wm and wm.taskbarRect then return wm.taskbarRect() end
    local W, H = gfx.size()
    return 0, H - wm.TASKBAR_H, W, wm.TASKBAR_H
end

local function awayRect(w, h)
    local bx, by, bw, bh = barRect()
    local W = gfx.size()
    local x = W - w - PAD
    local y
    if by <= 0 then y = by + bh + PAD else y = by - h - PAD end
    return x, y
end

local function mark()
    if wm then wm.dirty = true end
end

--- Add a notification. spec: { title, message/body, icon, timeout }.
-- Returns the history entry. `timeout` is seconds; 0 keeps the toast up.
function notify.push(spec)
    spec = spec or {}
    local body = tostring(spec.message or spec.body or "")
    local entry = {
        id = nextId,
        title = tostring(spec.title or "CC-Windows"),
        body = body,
        icon = spec.icon or (spec.kind == "error" and "info" or "info"),
        kind = spec.kind,
        time = os.time(),
        read = centre,
        expires = nil,
    }
    nextId = nextId + 1
    history[#history + 1] = entry
    if #history > MAX_HISTORY then table.remove(history, 1) end
    if not centre then
        toasts[#toasts + 1] = entry
        if #toasts > MAX_TOASTS then table.remove(toasts, 1) end
        local ttl = tonumber(spec.timeout)
        if ttl == nil then ttl = 6 end
        if ttl > 0 then entry.expires = os.time() + ttl end
    end
    mark()
    return entry
end

function notify.history() return history end
function notify.toasts() return toasts end
function notify.isOpen() return centre end
function notify.visible() return centre or #toasts > 0 end
function notify.hidden() return not notify.visible() end

function notify.unread()
    local n = 0
    for _, e in ipairs(history) do
        if not e.read then n = n + 1 end
    end
    return n
end

function notify.clear()
    history, toasts = {}, {}
    scroll = 0
    mark()
end

function notify.dismiss(entry)
    for i = #toasts, 1, -1 do
        if toasts[i] == entry then table.remove(toasts, i) end
    end
    mark()
end

function notify.open()
    centre = true
    toasts = {}
    for _, e in ipairs(history) do e.read = true end
    mark()
end

function notify.close()
    centre = false
    scroll = 0
    mark()
end

function notify.toggle()
    if centre then notify.close() else notify.open() end
end

--- Called once per quarter-second timer. Returns true when a toast expired.
function notify.tick()
    local now = os.time()
    local changed = false
    for i = #toasts, 1, -1 do
        local e = toasts[i]
        if e.expires and e.expires <= now then
            table.remove(toasts, i)
            changed = true
        end
    end
    if changed then mark() end
    return changed
end

--- The tray bell (drawn by the desktop, right before the clock).
function notify.trayWidth() return 18 end

function notify.drawTray(dc, x, y, h)
    if centre then
        dc:fill(x, y, notify.trayWidth(), h, C.taskbarHover)
    end
    icons.draw(dc, "info", x + 4, y + 3, 1)
    local n = notify.unread()
    if n > 0 then
        local label = n > 9 and "9+" or tostring(n)
        dc:fill(x + 10, y + 2, 9, 9, C.danger)
        dc:text(x + 11, y + 2, label, C.white)
    end
end

local function wrap(text, cols, maxLines)
    local out = {}
    text = tostring(text or "")
    while #text > 0 and #out < maxLines do
        local cut = math.min(#text, cols)
        if cut < #text then
            local space = text:sub(1, cut):find(" [^ ]*$")
            if space and space > cols / 2 then cut = space - 1 end
        end
        out[#out + 1] = text:sub(1, cut)
        text = text:sub(cut + 1):gsub("^%s+", "")
    end
    if #text > 0 and #out > 0 then
        out[#out] = out[#out]:sub(1, cols - 1) .. "."
    end
    return out
end

local function drawToast(dc, e, x, y, w, h)
    dc:fill(x + 2, y + 2, w, h, C.shadow)
    dc:fill(x, y, w, h, C.face)
    dc:rect(x, y, w, h, C.accent)
    icons.draw(dc, e.icon, x + 4, y + 4, 1)
    dc:text(x + 16, y + 3, widgets.ellipsis(e.title, w - 20), C.text)
    local body = widgets.ellipsis(e.body:gsub("[\r\n]+", " "), w - 20)
    dc:text(x + 16, y + 13, body, C.textMuted)
    dc:text(x + 16, y + h - 9, os.date("%H:%M", e.time), C.textMuted)
end

local function drawCentre(dc)
    local W, H = gfx.size()
    local bx, by, bw, bh = barRect()
    local w = min(216, W - 8)
    local h = min(152, (by > 0 and by or H - bh) - 8)
    local x = W - w - 4
    local y = (by <= 0) and (by + bh + 4) or (by - h - 4)
    if y < 2 then y = 2 end
    panelRect = { x, y, w, h }

    dc:fill(x + 3, y + 3, w, h, C.shadow)
    dc:fill(x, y, w, h, C.face)
    dc:rect(x, y, w, h, C.accent)
    dc:fill(x + 1, y + 1, w - 2, 14, C.accent)
    dc:text(x + 5, y + 4, "Notifications", C.white)
    clearRect = { x + w - 38, y + 2, 34, 12 }
    theme.button(dc, clearRect[1], clearRect[2], clearRect[3], clearRect[4],
        "Clear")
    theme.buttonLabel(dc, clearRect[1], clearRect[2], clearRect[3],
        clearRect[4], "Clear", C.text)

    local rowH = 23
    local visible = floor((h - 22) / rowH)
    if visible < 1 then visible = 1 end
    local first = max(1, #history - visible + 1 - scroll)
    if first < 1 then first = 1 end
    if first > max(1, #history - visible + 1) then
        first = max(1, #history - visible + 1)
    end
    if #history == 0 then
        dc:text(x + 8, y + 27, "No notifications yet.", C.textMuted)
        return
    end
    local ry = y + 20
    for i = first, min(#history, first + visible - 1) do
        local e = history[i]
        icons.draw(dc, e.icon, x + 5, ry + 3, 1)
        dc:text(x + 17, ry + 2, widgets.ellipsis(e.title, w - 30), C.text)
        dc:text(x + 17, ry + 11,
            widgets.ellipsis(e.body:gsub("[\r\n]+", " "), w - 30), C.textMuted)
        dc:text(x + w - 31, ry + 2, os.date("%H:%M", e.time), C.textMuted)
        ry = ry + rowH
    end
end

function notify.draw(dc)
    toastRects = {}
    if centre then
        drawCentre(dc)
        return
    end
    local W, H = gfx.size()
    local w = min(TOAST_W, W - 8)
    local bx, by, bw, bh = barRect()
    for i = 1, #toasts do
        local e = toasts[i]
        local x, y = awayRect(w, TOAST_H)
        if by <= 0 then
            y = by + bh + PAD + (i - 1) * (TOAST_H + 3)
        else
            y = by - PAD - i * TOAST_H - (i - 1) * 3
        end
        if y < 2 then y = 2 end
        toastRects[#toastRects + 1] = { x, y, w, TOAST_H, e }
        drawToast(dc, e, x, y, w, TOAST_H)
    end
end

--- Mouse click anywhere on screen. Returns true when the notification layer
-- consumed it.
function notify.click(x, y, button)
    if centre then
        if clearRect and widgets.inside(x, y, clearRect[1], clearRect[2],
                clearRect[3], clearRect[4]) then
            notify.clear()
            return true
        end
        if panelRect and widgets.inside(x, y, panelRect[1], panelRect[2],
                panelRect[3], panelRect[4]) then
            return true
        end
        notify.close()
        return true
    end
    for i = #toastRects, 1, -1 do
        local r = toastRects[i]
        if widgets.inside(x, y, r[1], r[2], r[3], r[4]) then
            if button == 2 then
                notify.clear()
            else
                notify.dismiss(r[5])
            end
            return true
        end
    end
    return false
end

function notify.key(key)
    if not centre then return false end
    if key == keys.escape then
        notify.close()
        return true
    elseif key == keys.up then
        scroll = max(0, scroll + 1)
        mark()
        return true
    elseif key == keys.down then
        scroll = max(0, scroll - 1)
        mark()
        return true
    elseif key == keys.c or key == keys.delete then
        notify.clear()
        return true
    end
    return true
end

--- Tray click, when the desktop hit-tests the bell for us.
function notify.trayClick(button)
    if button == 2 then notify.clear() else notify.toggle() end
    return true
end

notify.MAX_HISTORY = MAX_HISTORY
return notify

--- CC-Windows - Help and shortcut reference.
--
-- A searchable topic list on the left, the selected page on the right.
-- The search box has focus when the window opens: type to filter, then
-- press Down or Enter to read. Everything is also reachable by mouse.
local app = {}

app.id = "help"
app.name = "Help"
app.icon = "info"
app.defaultSize = { 300, 200 }

local theme, widgets, C

local TOPICS = {
    {
        title = "Getting started",
        body = "Double-click a desktop icon to open an app. "
            .. "Right-click the desktop for view, sort and refresh options. "
            .. "The taskbar shows every open window. "
            .. "Click Start to launch an app, restart or shut down.",
    },
    {
        title = "Keyboard shortcuts",
        body = "Ctrl+Esc  Start menu\n"
            .. "F1  Open this Help window\n"
            .. "Alt+Tab  Switch windows\n"
            .. "Alt+Left / Alt+Right  Snap to half\n"
            .. "Alt+Up  Maximize or restore\n"
            .. "Alt+Down  Restore or minimize\n"
            .. "Alt+M  Minimize   Alt+Q  Close\n"
            .. "Alt+D  Show desktop\n"
            .. "Alt+N  Notifications\n"
            .. "Ctrl+C / Ctrl+X / Ctrl+V  Clipboard\n"
            .. "Arrows  Move the desktop selection",
    },
    {
        title = "Windows",
        body = "Drag a title bar to move a window and the lower-right "
            .. "corner to resize it. Double-click a title bar to maximize. "
            .. "Right-click a title bar or its taskbar button for the "
            .. "window menu. Snapped windows restore with Alt+Down.",
    },
    {
        title = "Files and clipboard",
        body = "Explorer creates folders and files from its toolbar. "
            .. "Select a row and use Ctrl+C, Ctrl+X and Ctrl+V, or "
            .. "right-click for Rename (F2) and Properties. "
            .. "Drop a row on a folder to move it. Programs with a "
            .. "CC-Windows header get their own desktop link.",
    },
    {
        title = "Settings and themes",
        body = "Settings has two pages: theme, wallpaper and the clock on "
            .. "the first, More on the second. Fit, accent presets, high "
            .. "contrast, taskbar side, density and reduce motion all "
            .. "apply at once and survive a reboot.",
    },
    {
        title = "Notifications",
        body = "Messages appear as toasts above the taskbar and expire on "
            .. "their own, so background events never take over the "
            .. "screen. Click the tray bell (or press Alt+N) for the "
            .. "action centre and its history.",
    },
    {
        title = "Wallpapers and pictures",
        body = "Settings accepts CWP/NFP pictures and PNG, JPEG or WebP "
            .. "files. Fit modes stretch, fill, fit, center and tile "
            .. "change how a picture meets the screen. Paint can save "
            .. "its canvas or set it straight as the wallpaper.",
    },
    {
        title = "Troubleshooting",
        body = "If a program stops, close its crash panel; the rest of the "
            .. "desktop keeps running. A boot that fails halfway comes "
            .. "back in safe mode with default settings and a recovery "
            .. "notification. Errors are logged in /ccwin/last-error.log. "
            .. "System > Storage can clear caches and logs.",
    },
}

local TOOLBAR_H = 19
local LIST_W = 98
local ROW_H = 12

local function dc_size(win)
    if win.content then return win.content.w, win.content.h end
    return 1, 1
end

local function wrap(text, cols)
    local out = {}
    for raw in tostring(text):gmatch("[^\n]*") do
        local line = raw
        if #line == 0 then
            out[#out + 1] = ""
        end
        while #line > cols do
            local cut = cols
            local space = line:sub(1, cols + 1):find(" [^ ]*$")
            if space and space > cols / 2 then cut = space - 1 end
            out[#out + 1] = line:sub(1, cut)
            line = line:sub(cut + 1):gsub("^%s+", "")
        end
        if #line > 0 then out[#out + 1] = line end
    end
    return out
end

function app.create(win, opts, ctx)
    theme, widgets = ctx.theme, ctx.widgets
    C = theme.C

    local self = {
        query = widgets.newField(""),
        focus = "search",
        selected = 1,
        listScroll = 0,
        rects = {},
    }

    local function filtered()
        local q = self.query.text:lower()
        if q == "" then return TOPICS end
        local out = {}
        for _, t in ipairs(TOPICS) do
            if t.title:lower():find(q, 1, true)
                or t.body:lower():find(q, 1, true) then
                out[#out + 1] = t
            end
        end
        return out
    end
    self.filtered = filtered

    local function topic()
        local list = filtered()
        return list[self.selected] or list[1]
    end
    self.topic = topic

    local function listRects(cw, ch)
        local r = {}
        local listH = ch - TOOLBAR_H - 4
        local count = math.max(1, math.floor(listH / ROW_H))
        local list = filtered()
        if self.selected > #list then self.selected = math.max(1, #list) end
        if self.selected < 1 then self.selected = 1 end
        if self.selected < self.listScroll + 1 then self.listScroll = self.selected - 1 end
        if self.selected > self.listScroll + count then self.listScroll = self.selected - count end
        for i = 1, math.min(count, #list - self.listScroll) do
            local index = i + self.listScroll
            r[index] = { 2, TOOLBAR_H + 2 + (i - 1) * ROW_H, LIST_W - 4, ROW_H }
        end
        return r
    end

    function self:draw(dc, cw, ch)
        self.rects = {}
        dc:fill(0, 0, cw, ch, C.face)
        theme.band(dc, 0, 0, cw, TOOLBAR_H, nil)
        dc:text(5, 4, "Search", C.textMuted)
        local onSearch = self.focus == "search"
        widgets.fieldDraw(dc, 40, 3, 142, 14, self.query, onSearch, onSearch)
        self.rects.search = { 40, 3, 142, 14 }
        widgets.button(dc, cw - 46, 3, 42, 14, "Clear",
            { state = self.hover == "clear" and "hover" or nil })
        self.rects.clear = { cw - 46, 3, 42, 14 }

        local list = filtered()
        local rects = listRects(cw, ch)
        theme.field(dc, 2, TOOLBAR_H + 1, LIST_W, ch - TOOLBAR_H - 3, false)
        for index, r in pairs(rects) do
            local t = list[index]
            local state = index == self.selected and "selected" or nil
            widgets.listRow(dc, r[1], r[2], r[3], r[4], state)
            local colour = state == "selected" and C.white or C.text
            dc:text(r[1] + 3, r[2] + 2, widgets.ellipsis(t.title, r[3] - 6), colour)
        end

        -- detail pane
        local x = LIST_W + 5
        local w = cw - x - 3
        local t = topic()
        if not t then
            dc:text(x, TOOLBAR_H + 6, "No topics match.", C.textMuted)
            return
        end
        dc:text(x, TOOLBAR_H + 3, widgets.ellipsis(t.title, w), C.accent)
        dc:fill(x, TOOLBAR_H + 14, w, 1, C.bevelMid)
        local cols = math.max(8, math.floor(w / 6))
        local lines = wrap(t.body, cols)
        local avail = math.max(1, math.floor((ch - TOOLBAR_H - 22) / 10))
        if self.scrollBody == nil then self.scrollBody = 0 end
        local maxScroll = math.max(0, #lines - avail)
        if self.scrollBody > maxScroll then self.scrollBody = maxScroll end
        local top = self.scrollBody + 1
        for i = 1, math.min(avail, #lines - top + 1) do
            dc:text(x, TOOLBAR_H + 18 + (i - 1) * 10, lines[top + i - 1],
                self.focus == "content" and C.text or C.textMuted)
        end
        self.rects.content = { x, TOOLBAR_H + 16, w, ch - TOOLBAR_H - 18 }
        if #lines > avail then
            widgets.scrollV(dc, cw - 5, TOOLBAR_H + 18, 4, ch - TOOLBAR_H - 24,
                self.scrollBody, #lines, avail, self.hover == "scroll")
        end
        self.lines, self.avail = lines, avail
    end

    local function clearQuery()
        self.query.text, self.query.caret, self.query.scroll = "", 0, 0
        self.selected, self.scrollBody, self.listScroll = 1, 0, 0
        win.dirty = true
    end

    function self:click(x, y, button)
        local cw, ch = dc_size(win)
        local r = self.rects
        local function inside(b)
            return b and widgets.inside(x, y, b[1], b[2], b[3], b[4])
        end
        if inside(r.search) then
            self.focus = "search"
        elseif inside(r.clear) then
            clearQuery()
        elseif inside(r.content) then
            self.focus = "content"
        else
            local rects = listRects(cw, ch)
            for index, b in pairs(rects) do
                if widgets.inside(x, y, b[1], b[2], b[3], b[4]) then
                    self.selected = index
                    self.scrollBody = 0
                    self.focus = "content"
                    break
                end
            end
        end
        win.dirty = true
        return true
    end

    function self:drag(x, y)
        local cw, ch = dc_size(win)
        local hot = nil
        if widgets.inside(x, y, self.rects.clear[1], self.rects.clear[2],
                self.rects.clear[3], self.rects.clear[4]) then hot = "clear" end
        if hot ~= self.hover then
            self.hover = hot
            win.dirty = true
            return true
        end
        return false
    end

    function self:scroll(x, y, dir)
        self.scrollBody = math.max(0, (self.scrollBody or 0) + dir)
        win.dirty = true
        return true
    end

    function self:char(ch)
        if self.focus ~= "search" then return false end
        widgets.fieldChar(self.query, ch)
        self.selected, self.scrollBody = 1, 0
        win.dirty = true
        return true
    end

    function self:key(key)
        local cw, ch = dc_size(win)
        if key == keys.escape then
            if self.query.text ~= "" then clearQuery()
            else ctx.wm.close(win) end
            return true
        elseif key == keys.tab then
            self.focus = self.focus == "search" and "content" or "search"
            win.dirty = true
            return true
        elseif self.focus == "search" then
            if key == keys.down or key == keys.enter then
                self.focus = "content"
                win.dirty = true
                return true
            end
            return widgets.fieldKey(self.query, key)
        end
        local list = filtered()
        if key == keys.up then
            self.selected = math.max(1, self.selected - 1)
            self.scrollBody = 0
        elseif key == keys.down then
            self.selected = math.min(math.max(1, #list), self.selected + 1)
            self.scrollBody = 0
        elseif key == keys.pageUp then
            self.scrollBody = math.max(0, (self.scrollBody or 0) - 5)
        elseif key == keys.pageDown then
            local maxScroll = math.max(0, #(self.lines or {}) - (self.avail or 1))
            self.scrollBody = math.min(maxScroll, (self.scrollBody or 0) + 5)
        elseif key == keys.home then
            self.scrollBody = 0
            self.selected = 1
        elseif key == keys["end"] or key == keys.endKey then
            self.selected = math.max(1, #list)
            self.scrollBody = math.max(0, #(self.lines or {}) - (self.avail or 1))
        elseif key == keys.slash then
            self.focus = "search"
        else
            return false
        end
        win.dirty = true
        return true
    end

    return self
end

return app

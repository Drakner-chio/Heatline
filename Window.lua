-- Heatline: the window (Activities, Statistics, Settings) and the minimap button.
local _, ns = ...
local HL = ns.HL
local T = ns.Theme
local L = ns.L
local C = T.C

local W, H = 640, 500
local SIDE = 150
local PAGE_W = W - SIDE - 32     -- 458
local BODY_H = H - 44 - 16       -- below the header

HL.ui = {}

---------------------------------------------------------------------------
-- The frame, header and sidebar
---------------------------------------------------------------------------
local PAGES = {
    { key = "activities", title = "Activities", sub = "Your trips, newest first", icon = "Interface\\Icons\\Ability_Tracking" },
    { key = "heatmap", title = "Heatmap", sub = "What the world map shows", icon = "Interface\\Icons\\INV_Misc_Map_01" },
    { key = "explore", title = "Explore", sub = "Areas you still need for the Explorer challenges", icon = "Interface\\Icons\\INV_Misc_Spyglass_02" },
    { key = "stats", title = "Statistics", sub = "Totals, records and your zones", icon = "Interface\\Icons\\INV_Misc_Note_05" },
    { key = "settings", title = "Settings", sub = "Recording and the heatmap", icon = "Interface\\Icons\\INV_Misc_Gear_01" },
}

function HL:BuildWindow()
    if self.window then return self.window end
    local f = CreateFrame("Frame", "HeatlineWindow", UIParent)
    f:SetSize(W, H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    T.Fill(f, C.win)
    T.Border(f, C.edge)
    if UISpecialFrames then table.insert(UISpecialFrames, "HeatlineWindow") end
    f:Hide()

    -- sidebar
    local side = CreateFrame("Frame", nil, f)
    side:SetPoint("TOPLEFT") side:SetPoint("BOTTOMLEFT")
    side:SetWidth(SIDE)
    T.Fill(side, C.side)
    local logo = side:CreateTexture(nil, "ARTWORK")
    logo:SetSize(26, 26)
    logo:SetPoint("TOPLEFT", 14, -12)
    logo:SetTexture(T.LOGO)
    local name = T.Text(side, nil, 16)
    name:SetText("Heatline")
    name:SetPoint("LEFT", logo, "RIGHT", 8, 4)
    local ver = T.Text(side, nil, 10, C.faint)
    ver:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -1)
    self.ui.version = ver

    local status = T.Text(side, nil, 11, C.muted)
    status:SetPoint("BOTTOMLEFT", 14, 14)
    status:SetWidth(SIDE - 24)
    self.ui.status = status

    -- close
    local close = T.Button(f, nil, 22, 22)
    close.label:SetText("x")
    close:SetPoint("TOPRIGHT", -10, -10)
    close:SetScript("OnClick", function() f:Hide() end)

    -- page title
    local title = T.Text(f, nil, 17)
    title:SetPoint("TOPLEFT", SIDE + 16, -14)
    local sub = T.Text(f, nil, 12, C.muted)
    sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    self.ui.title, self.ui.sub = title, sub

    f.tabs, f.pages = {}, {}
    for i, p in ipairs(PAGES) do
        local tab = CreateFrame("Button", nil, side)
        tab:SetSize(SIDE, 30)
        tab:SetPoint("TOPLEFT", 0, -60 - (i - 1) * 32)
        local hl = tab:CreateTexture(nil, "BACKGROUND")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.05)
        tab.hl = hl
        local bar = tab:CreateTexture(nil, "ARTWORK")
        bar:SetPoint("TOPLEFT") bar:SetPoint("BOTTOMLEFT")
        bar:SetWidth(3)
        bar:SetColorTexture(unpack(C.accent))
        tab.bar = bar
        local icon = tab:CreateTexture(nil, "ARTWORK")
        icon:SetSize(16, 16)
        icon:SetPoint("LEFT", 14, 0)
        icon:SetTexture(p.icon)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local fs = T.Text(tab, p.title, 13)
        fs:SetPoint("LEFT", icon, "RIGHT", 8, 0)
        tab.text = fs
        tab:SetScript("OnClick", function() HL:ShowPage(p.key) end)
        f.tabs[p.key] = tab

        local page = CreateFrame("Frame", nil, f)
        page:SetPoint("TOPLEFT", SIDE + 16, -60)
        page:SetSize(PAGE_W, BODY_H - 16)
        page:Hide()
        page.info = p
        f.pages[p.key] = page
    end

    self.window = f
    self:BuildActivities(f.pages.activities)
    self:BuildHeatmapPage(f.pages.heatmap)
    self:BuildExplorePage(f.pages.explore)
    self:BuildStats(f.pages.stats)
    self:BuildSettings(f.pages.settings)
    f:SetScript("OnShow", function() HL:RefreshWindow() end)
    self:ShowPage("activities")
    return f
end

function HL:ShowPage(key)
    local f = self.window
    self.page = key
    for k, page in pairs(f.pages) do
        local on = k == key
        page:SetShown(on)
        local tab = f.tabs[k]
        tab.bar:SetShown(on)
        tab.hl:SetShown(on)
        local c = on and C.text or C.muted
        tab.text:SetTextColor(c[1], c[2], c[3])
    end
    local info = f.pages[key].info
    self.ui.title:SetText(L[info.title])
    self.ui.sub:SetText(L[info.sub])
    self:RefreshWindow()
end

function HL:ToggleWindow()
    local f = self:BuildWindow()
    if f:IsShown() then f:Hide() else f:Show() end
end

function HL:RefreshWindow()
    local f = self.window
    if not (f and f:IsShown()) then return end
    self.ui.version:SetText(self.version or "")
    self.ui.status:SetText(self.db.record and "" or L["Recording paused"])
    local page = f.pages[self.page]
    if page and page.Refresh then page:Refresh() end
end

---------------------------------------------------------------------------
-- Activities
---------------------------------------------------------------------------
local ROW_H, ROW_GAP = 60, 6

local function ModesLine(a)
    local parts = {}
    for _, m in ipairs(HL.MODES) do
        local y = a.modes and a.modes[m]
        if y and y >= 1 then
            parts[#parts + 1] = L[HL.MODE_NAMES[m]] .. " " .. HL.Distance(y)
        end
    end
    return table.concat(parts, "   ")
end

local function NewRow(content)
    local r = CreateFrame("Frame", nil, content)
    r:SetSize(PAGE_W, ROW_H)
    r.bg = T.Fill(r, C.card)
    T.Border(r, C.line)
    r.strip = r:CreateTexture(nil, "ARTWORK")
    r.strip:SetPoint("TOPLEFT") r.strip:SetPoint("BOTTOMLEFT")
    r.strip:SetWidth(3)
    r.strip:SetColorTexture(unpack(C.accent))
    -- the box: this activity on the heatmap (filter "Chosen activities")
    r.pick = CreateFrame("Button", nil, r)
    r.pick:SetSize(14, 14)
    r.pick:SetPoint("TOPLEFT", 12, -10)
    r.pick.bg = T.Fill(r.pick, C.track, "ARTWORK")
    T.Border(r.pick, C.btnEdge)
    r.pick.tick = T.Text(r.pick, nil, 12)
    r.pick.tick:SetText("x")
    r.pick.tick:SetPoint("CENTER", 0, 1)
    r.pick:SetScript("OnClick", function() HL:PickActivity(r.id) end)
    r.pick:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L["Show on the heatmap"])
        GameTooltip:AddLine(L["The heatmap then shows only the chosen activities."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    r.pick:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.name = T.Text(r, nil, 14)
    r.name:SetPoint("TOPLEFT", 34, -8)
    r.name:SetWidth(218)
    r.name:SetWordWrap(false)
    r.info = T.Text(r, nil, 12, C.muted)
    r.info:SetPoint("TOPLEFT", 12, -26)
    r.info:SetWidth(PAGE_W - 24)
    r.info:SetWordWrap(false)
    r.modes = T.Text(r, nil, 11, C.faint)
    r.modes:SetPoint("TOPLEFT", 12, -42)
    r.modes:SetWidth(PAGE_W - 24)
    r.modes:SetWordWrap(false)
    r.del = T.Button(r, "Delete", 62, 20)
    r.del:SetPoint("TOPRIGHT", -8, -7)
    r.del:SetDanger(true)
    r.ren = T.Button(r, "Rename", 84, 20)
    r.ren:SetPoint("RIGHT", r.del, "LEFT", -4, 0)
    r.map = T.Button(r, "Map", 70, 20)
    r.map:SetPoint("RIGHT", r.ren, "LEFT", -4, 0)
    r.map:SetScript("OnClick", function() HL:ShowActivity(r.id) end)
    r.ren:SetScript("OnClick", function()
        local a = HL:FindActivity(r.id)
        if a then
            T.AskText(L["New name for the activity:"], HL:ActivityName(a), function(text)
                HL:RenameActivity(r.id, text)
            end)
        end
    end)
    r.del:SetScript("OnClick", function()
        local a = HL:FindActivity(r.id)
        if a then
            T.Confirm(string.format(L["Delete the activity \"%s\"?\nThe heatmap keeps it."], HL:ActivityName(a)),
                function() HL:DeleteActivity(r.id) end)
        end
    end)
    return r
end

local function FillRow(r, a, running)
    r.id = a.id
    r.name:SetText(HL:ActivityName(a))
    local when = HL.DateText(a.start)
    if running then
        when = a.paused and ("|cff9aa0aa" .. L["Paused"] .. "|r") or ("|cffff6a2b" .. L["Running now"] .. "|r")
    end
    r.info:SetText(string.format("%s   %s   %s", when, HL.Distance(a.yards), HL.Duration(a.moving)))
    r.modes:SetText(ModesLine(a))
    r.del:SetShown(not running)
    r.strip:SetShown(HL.shownActivity == a.id)
    r.bg:SetColorTexture(unpack(HL.shownActivity == a.id and C.cardHi or C.card))
    r.map:SetLabel(HL.shownActivity == a.id and "Hide" or "Map")
    r.picked = a.pick and true or false
    r.pick.bg:SetColorTexture(unpack(r.picked and C.accent or C.track))
    r.pick.tick:SetShown(r.picked)
    r.pick.tick:SetTextColor(0.08, 0.05, 0.03)
end

local BAR_H = 36

function HL:BuildActivities(page)
    -- start / stop / pause
    local bar = CreateFrame("Frame", nil, page)
    bar:SetSize(PAGE_W, 28)
    bar:SetPoint("TOPLEFT")
    local state = T.Text(bar, nil, 13, C.muted)
    state:SetPoint("LEFT", 2, 0)
    state:SetWidth(PAGE_W - 360)
    state:SetWordWrap(false)
    local startStop = T.Button(bar, "Start", 100, 24)
    startStop:SetPoint("RIGHT", 0, 0)
    startStop:SetScript("OnClick", function() HL:StartStop() end)
    local pause = T.Button(bar, "Pause", 110, 24)
    pause:SetPoint("RIGHT", startStop, "LEFT", -6, 0)
    pause:SetScript("OnClick", function() HL:TogglePause() end)
    -- for the Discord uploader: saves the file now (/reload)
    local upload = T.Button(bar, "Upload now", 120, 24)
    upload:SetPoint("RIGHT", pause, "LEFT", -6, 0)
    upload:SetScript("OnClick", function() HL:UploadNow() end)
    upload:SetScript("OnEnter", function(self)
        self.hover = true self:Restyle()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(L["Upload now"])
        GameTooltip:AddLine(L["Reloads the interface so the game saves Heatline's file; the Heatline uploader then posts your new activities to Discord."], 1, 1, 1, true)
        GameTooltip:Show()
    end)
    upload:SetScript("OnLeave", function(self) self.hover = false self:Restyle() GameTooltip:Hide() end)
    self.ui.activityState, self.ui.startStop, self.ui.pause, self.ui.upload = state, startStop, pause, upload

    local sf, content = T.Scroll(page, PAGE_W, BODY_H - 16 - BAR_H)
    sf:SetPoint("TOPLEFT", 0, -BAR_H)
    local empty = T.Text(page, "No activities yet. Just start moving - Heatline records by itself.", 13, C.muted)
    empty:SetPoint("TOPLEFT", 4, -BAR_H - 6)
    empty:SetWidth(PAGE_W - 8)
    empty:SetJustifyH("LEFT")
    local rows = {}
    self.ui.activityRows = rows
    self.ui.activityEmpty = empty
    function page:Refresh()
        local cur = HL.char.current
        if cur then
            local text = string.format("%s  %s  %s", HL.Distance(cur.yards), HL.Duration(cur.moving),
                cur.manual and L["(started by hand)"] or "")
            state:SetText((cur.paused and ("|cff9aa0aa" .. L["Paused"] .. "|r") or ("|cffff6a2b" .. L["Running now"] .. "|r"))
                .. "   " .. text)
            startStop:SetLabel("Stop")
            startStop:SetPrimary(false)
            pause:SetLabel(cur.paused and "Carry on" or "Pause")
            pause:SetPrimary(cur.paused and true or false)
            pause:Show()
        else
            state:SetText(HL.db.autoActivities and L["Starts by itself when you move."] or L["No activity under way."])
            startStop:SetLabel("Start")
            startStop:SetPrimary(true)
            pause:Hide()
        end
        local fresh = (HL.finishedThisSession or 0) > 0
        upload:SetShown(HL.db.upload)
        upload:SetPrimary(HL.db.upload and fresh)
        upload:ClearAllPoints()
        upload:SetPoint("RIGHT", pause:IsShown() and pause or startStop, "LEFT", -6, 0)

        local list = {}
        if cur then list[1] = { cur, true } end
        for _, a in ipairs(HL.char.activities) do list[#list + 1] = { a, false } end
        for i, item in ipairs(list) do
            local r = rows[i]
            if not r then
                r = NewRow(content)
                r:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW_H + ROW_GAP))
                rows[i] = r
            end
            FillRow(r, item[1], item[2])
            r:Show()
        end
        for i = #list + 1, #rows do rows[i]:Hide() end
        content:SetHeight(math.max(1, #list * (ROW_H + ROW_GAP)))
        empty:SetShown(#list == 0)
    end
end

---------------------------------------------------------------------------
-- Heatmap: what the world map shows (time range, way of travel, days)
---------------------------------------------------------------------------
local CELL_W, CELL_H, CELL_GAP = 58, 34, 3
local WEEKDAYS = { "Mo", "Tu", "We", "Th", "Fr", "Sa", "Su" }
local MONTHS = { "January", "February", "March", "April", "May", "June", "July",
    "August", "September", "October", "November", "December" }

-- Days of a month for the calendar: list of { key, day } with the weekday
-- of the 1st (1 = Monday) and the number of days
function HL.MonthDays(year, month)
    local first = time({ year = year, month = month, day = 1, hour = 12 })
    local wday = tonumber(date("%w", first)) or 0          -- 0 = Sunday
    local lastDay = tonumber(date("%d", time({ year = year, month = month + 1, day = 0, hour = 12 })))
    local out = {}
    for d = 1, lastDay do
        out[d] = HL.DayKey(time({ year = year, month = month, day = d, hour = 12 }))
    end
    return out, (wday + 6) % 7 + 1
end

function HL:BuildHeatmapPage(page)
    local sf, content = T.Scroll(page, PAGE_W, BODY_H - 16)
    sf:SetPoint("TOPLEFT")
    local ui = {}
    self.ui.heatmap = ui
    local y = 0

    -- time range and way of travel
    local filt = T.Card(content, "Filter", PAGE_W, 128)
    filt:SetPoint("TOPLEFT", 0, y)
    ui.filters = { range = {}, mode = {} }
    local function Buttons(which, list, names, top, perRow)
        local x0 = 110
        local w = math.floor((PAGE_W - 12 - x0) / perRow) - 4
        for i, v in ipairs(list) do
            local col = (i - 1) % perRow
            local row = math.floor((i - 1) / perRow)
            local b = T.Button(filt, names[v], w, 22)
            b:SetPoint("TOPLEFT", x0 + col * (w + 4), top - row * 26)
            b:SetScript("OnClick", function() HL:SetFilter(which, v) end)
            ui.filters[which][v] = b
        end
    end
    local l1 = T.Text(filt, "Time range", 13)
    l1:SetPoint("TOPLEFT", 12, -34)
    Buttons("range", HL.RANGES, HL.RANGE_NAMES, -30, 3)
    local l2 = T.Text(filt, "Way of travel", 13)
    l2:SetPoint("TOPLEFT", 12, -100)
    Buttons("mode", HL.FILTER_MODES, HL.FILTER_MODE_NAMES, -96, 5)
    y = y - 128 - 8

    -- the calendar
    local calH = 30 + 26 + 18 + 6 * (CELL_H + CELL_GAP) + 40
    local cal = T.Card(content, "Days", PAGE_W, calH)
    cal:SetPoint("TOPLEFT", 0, y)
    local now = date("*t", time())
    ui.year, ui.month = now.year, now.month
    local prev = T.Button(cal, nil, 26, 22)
    prev.label:SetText("<")
    prev:SetPoint("TOPLEFT", 12, -30)
    local nextB = T.Button(cal, nil, 26, 22)
    nextB.label:SetText(">")
    nextB:SetPoint("TOPLEFT", 12 + 26 + 6 + 160 + 6, -30)
    ui.monthText = T.Text(cal, nil, 14)
    ui.monthText:SetPoint("LEFT", prev, "RIGHT", 6, 0)
    ui.monthText:SetWidth(160)
    ui.monthText:SetJustifyH("CENTER")
    ui.summary = T.Text(cal, nil, 12, C.muted)
    ui.summary:SetPoint("TOPRIGHT", -12, -34)
    ui.summary:SetJustifyH("RIGHT")
    local function Move(delta)
        ui.month = ui.month + delta
        if ui.month < 1 then ui.month, ui.year = 12, ui.year - 1 end
        if ui.month > 12 then ui.month, ui.year = 1, ui.year + 1 end
        page:Refresh()
    end
    prev:SetScript("OnClick", function() Move(-1) end)
    nextB:SetScript("OnClick", function() Move(1) end)
    ui.prev, ui.next = prev, nextB

    local gx = math.floor((PAGE_W - 7 * (CELL_W + CELL_GAP)) / 2)
    for i, wd in ipairs(WEEKDAYS) do
        local t = T.Text(cal, wd, 11, C.faint)
        t:SetPoint("TOPLEFT", gx + (i - 1) * (CELL_W + CELL_GAP), -60)
        t:SetWidth(CELL_W)
        t:SetJustifyH("CENTER")
    end
    ui.cells = {}
    for i = 1, 42 do
        local col, row = (i - 1) % 7, math.floor((i - 1) / 7)
        local c = CreateFrame("Button", nil, cal)
        c:SetSize(CELL_W, CELL_H)
        c:SetPoint("TOPLEFT", gx + col * (CELL_W + CELL_GAP), -78 - row * (CELL_H + CELL_GAP))
        c.bg = T.Fill(c, C.cardHi)
        c.edge = T.Border(c, C.line)
        c.num = T.Text(c, nil, 12)
        c.num:SetPoint("TOPLEFT", 4, -3)
        c.dist = T.Text(c, nil, 10, C.muted)
        c.dist:SetPoint("BOTTOMRIGHT", -4, 3)
        c.dist:SetJustifyH("RIGHT")
        local hl = c:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.08)
        c:SetScript("OnClick", function(self)
            if self.key then HL:PickDay(self.key, IsShiftKeyDown and IsShiftKeyDown()) end
        end)
        c:SetScript("OnEnter", function(self)
            if not self.key then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(HL.DayText(self.key))
            GameTooltip:AddLine(HL.Distance(HL.char.days[self.key] or 0), 1, 1, 1)
            GameTooltip:AddLine(L["Click: choose the day. Shift-click: every day up to here."], 0.7, 0.7, 0.7, true)
            GameTooltip:Show()
        end)
        c:SetScript("OnLeave", function() GameTooltip:Hide() end)
        ui.cells[i] = c
    end

    local by = -78 - 6 * (CELL_H + CELL_GAP) - 6
    local function Quick(label, x, fn)
        local b = T.Button(cal, label, 120, 22)
        b:SetPoint("TOPLEFT", x, by)
        b:SetScript("OnClick", fn)
        return b
    end
    ui.week = Quick("This week", 12, function()
        local t = time()
        local back = ((tonumber(date("%w", t)) or 0) + 6) % 7
        HL:PickDays(HL.DayRange(HL.DayKey(t - back * 86400), HL.DayKey(t)))
    end)
    ui.wholeMonth = Quick("Whole month", 138, function()
        HL:PickDays((HL.MonthDays(ui.year, ui.month)))
    end)
    ui.clear = Quick("Clear", 264, function() HL:PickDays(nil) end)
    y = y - calH
    content:SetHeight(-y)

    function page:Refresh()
        local db = HL.db
        for which, buttons in pairs(ui.filters) do
            local cur = which == "range" and db.filterRange or db.filterMode
            for v, b in pairs(buttons) do b:SetPrimary(v == cur) end
        end
        ui.monthText:SetText(L[MONTHS[ui.month]] .. " " .. ui.year)
        local n, yards = HL:PickedDayCount()
        if n == 0 then
            ui.summary:SetText(L["No days chosen"])
        elseif n == 1 then
            ui.summary:SetText(string.format(L["1 day chosen, %s"], HL.Distance(yards)))
        else
            ui.summary:SetText(string.format(L["%d days chosen, %s"], n, HL.Distance(yards)))
        end
        local keys, first = HL.MonthDays(ui.year, ui.month)
        local today = HL.DayKey(time())
        local top = 1
        for _, k in ipairs(keys) do top = math.max(top, HL.char.days[k] or 0) end
        for i, c in ipairs(ui.cells) do
            local d = i - first + 1
            local key = keys[d]
            c.key = key
            c:SetShown(key ~= nil)
            if key then
                local yards = HL.char.days[key] or 0
                local picked = HL.char.pickDays[key]
                c.picked = picked and true or false
                c.num:SetText(d)
                c.dist:SetText(yards >= 1 and HL.Distance(yards) or "")
                if picked then
                    c.bg:SetColorTexture(unpack(C.accent))
                    c.num:SetTextColor(0.08, 0.05, 0.03)
                    c.dist:SetTextColor(0.2, 0.1, 0.05)
                else
                    -- days you were out glow a little, by distance
                    local f = yards > 0 and (0.25 + 0.5 * yards / top) or 0
                    c.bg:SetColorTexture(0.098 + (0.45 - 0.098) * f, 0.106 + (0.2 - 0.106) * f, 0.122 + (0.1 - 0.122) * f, 1)
                    local tc = yards > 0 and C.text or C.faint
                    c.num:SetTextColor(tc[1], tc[2], tc[3])
                    c.dist:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
                end
                local ec = key == today and C.accent or C.line
                for _, e in ipairs(c.edge) do e:SetColorTexture(unpack(ec)) end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Explore: the areas of the Explorer challenges still to discover, and the guide
---------------------------------------------------------------------------
local ZROW_H, ZROW_GAP = 50, 5

function HL:BuildExplorePage(page)
    local E = self.Explore
    local ui = {}
    self.ui.explore = ui
    ui.cid = 62355

    -- the guide: status, skip, stop
    local bar = T.Card(page, nil, PAGE_W, 40)
    bar:SetPoint("TOPLEFT")
    ui.status = T.Text(bar, nil, 13)
    ui.status:SetPoint("LEFT", 12, 0)
    ui.status:SetWidth(PAGE_W - 210)
    ui.status:SetWordWrap(false)
    ui.stop = T.Button(bar, "Stop", 70, 22)
    ui.stop:SetPoint("RIGHT", -9, 0)
    ui.stop:SetScript("OnClick", function() E:Stop() end)
    ui.skip = T.Button(bar, "Skip", 100, 22)
    ui.skip:SetPoint("RIGHT", ui.stop, "LEFT", -5, 0)
    ui.skip:SetScript("OnClick", function() E:Skip() end)

    -- continents
    ui.cont = {}
    local x = 0
    for _, cid in ipairs({ 62355, 62353 }) do
        local b = T.Button(page, nil, 150, 24)
        b:SetPoint("TOPLEFT", x, -50)
        b:SetScript("OnClick", function() ui.cid = cid page:Refresh() end)
        ui.cont[cid] = b
        x = x + 155
    end
    ui.guideCont = T.Button(page, "Guide me round", 148, 24)
    ui.guideCont:SetPoint("TOPRIGHT", 0, -50)
    ui.guideCont:SetScript("OnClick", function() E:Start({ continent = ui.cid }) end)

    local top = 84
    local sf, content = T.Scroll(page, PAGE_W, BODY_H - 16 - top)
    sf:SetPoint("TOPLEFT", 0, -top)
    ui.rows = {}

    local function Row(i)
        local r = CreateFrame("Frame", nil, content)
        r:SetSize(PAGE_W, ZROW_H)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * (ZROW_H + ZROW_GAP))
        r.bg = T.Fill(r, C.card)
        T.Border(r, C.line)
        r.name = T.Text(r, nil, 14)
        r.name:SetPoint("TOPLEFT", 12, -8)
        r.name:SetWidth(190)
        r.name:SetWordWrap(false)
        r.count = T.Text(r, nil, 12, C.muted)
        r.count:SetPoint("TOPLEFT", 206, -9)
        r.track = r:CreateTexture(nil, "ARTWORK")
        r.track:SetPoint("TOPLEFT", 250, -13)
        r.track:SetSize(50, 5)
        r.track:SetColorTexture(unpack(C.track))
        r.fill = r:CreateTexture(nil, "ARTWORK", nil, 1)
        r.fill:SetPoint("TOPLEFT", r.track, "TOPLEFT")
        r.fill:SetHeight(5)
        r.fill:SetColorTexture(unpack(C.accent))
        r.missing = T.Text(r, nil, 11, C.faint)
        r.missing:SetPoint("TOPLEFT", 12, -28)
        r.missing:SetWidth(PAGE_W - 24)
        r.missing:SetWordWrap(false)
        r.map = T.Button(r, "Map", 60, 20)
        r.map:SetPoint("TOPRIGHT", -8, -7)
        r.map:SetScript("OnClick", function()
            if not InCombatLockdown() then
                if OpenWorldMap then pcall(OpenWorldMap, r.mapID)
                elseif WorldMapFrame then ShowUIPanel(WorldMapFrame) WorldMapFrame:SetMapID(r.mapID) end
            end
        end)
        r.guide = T.Button(r, "Guide", 70, 20)
        r.guide:SetPoint("RIGHT", r.map, "LEFT", -4, 0)
        r.guide:SetScript("OnClick", function() E:Start({ zone = r.mapID }) end)
        return r
    end

    function page:Refresh()
        local tour = E:Tour()
        ui.status:SetText(tour and ("|cffff6a2b" .. L["Guiding:"] .. "|r " .. (E:Status() or ""))
            or L["Pick a zone or a continent and Heatline guides you to every area still missing."])
        ui.skip:SetShown(tour ~= nil and tour.target ~= nil)
        ui.stop:SetShown(tour ~= nil)
        for cid, b in pairs(ui.cont) do
            local _, done, total = E:Continent(cid)
            b:SetLabel(nil)
            b.label:SetText(string.format("%s  %d/%d", HL:MapName(ns.EXPLORE.continents[cid].map), done, total))
            b:SetPrimary(cid == ui.cid)
        end
        local zones = E:Continent(ui.cid)
        table.sort(zones, function(a, b)
            if a.complete ~= b.complete then return not a.complete end
            return E:ZoneName(a.map) < E:ZoneName(b.map)
        end)
        for i, z in ipairs(zones) do
            local r = ui.rows[i] or Row(i)
            ui.rows[i] = r
            r.mapID = z.map
            r.name:SetText((z.complete and "|cff4dff66\226\156\147|r " or "") .. E:ZoneName(z.map))
            r.count:SetText(string.format("%d/%d", z.done, z.total))
            r.fill:SetWidth(math.max(1, 50 * (z.total > 0 and z.done / z.total or 0)))
            local miss = {}
            if not z.complete then
                for _, e in ipairs((E:Zone(z.map))) do
                    if not e.done then miss[#miss + 1] = E:AreaName(e.a) end
                end
            end
            r.missing:SetText(#miss > 0 and (L["Missing: "] .. table.concat(miss, ", ")) or L["All discovered"])
            r.guide:SetShown(#miss > 0)
            r.bg:SetColorTexture(unpack((tour and tour.scope.zone == z.map) and C.cardHi or C.card))
            r:Show()
        end
        for i = #zones + 1, #ui.rows do ui.rows[i]:Hide() end
        content:SetHeight(math.max(1, #zones * (ZROW_H + ZROW_GAP)))
    end
end

---------------------------------------------------------------------------
-- Statistics
---------------------------------------------------------------------------
local DAYS = 14
local TOP_ZONES = 6

function HL:BuildStats(page)
    local sf, content = T.Scroll(page, PAGE_W, BODY_H - 16)
    sf:SetPoint("TOPLEFT")
    local ui = {}
    self.ui.stats = ui
    local y = 0

    -- totals
    local tot = T.Card(content, "Totals", PAGE_W, 104)
    tot:SetPoint("TOPLEFT", 0, y)
    ui.distance = T.Text(tot, nil, 26)
    ui.distance:SetPoint("TOPLEFT", 12, -30)
    ui.distanceLabel = T.Text(tot, "Distance", 11, C.muted)
    ui.distanceLabel:SetPoint("TOPLEFT", ui.distance, "BOTTOMLEFT", 0, -2)
    ui.moving = T.Text(tot, nil, 26)
    ui.moving:SetPoint("TOPLEFT", 200, -30)
    local ml = T.Text(tot, "Time moving", 11, C.muted)
    ml:SetPoint("TOPLEFT", ui.moving, "BOTTOMLEFT", 0, -2)
    ui.count = T.Text(tot, nil, 12, C.muted)
    ui.count:SetPoint("TOPRIGHT", -12, -10)
    ui.count:SetJustifyH("RIGHT")
    ui.modes = T.Text(tot, nil, 11, C.faint)
    ui.modes:SetPoint("BOTTOMLEFT", 12, 10)
    ui.modes:SetWidth(PAGE_W - 24)
    y = y - 104 - 8

    -- records
    local rec = T.Card(content, "Records", PAGE_W, 96)
    rec:SetPoint("TOPLEFT", 0, y)
    ui.rec = {}
    for i, label in ipairs({ "Longest activity", "Longest time", "Best day" }) do
        local l = T.Text(rec, label, 13, C.muted)
        l:SetPoint("TOPLEFT", 12, -30 - (i - 1) * 20)
        local v = T.Text(rec, nil, 13)
        v:SetPoint("TOPLEFT", 150, -30 - (i - 1) * 20)
        v:SetWidth(PAGE_W - 162)
        v:SetWordWrap(false)
        ui.rec[i] = v
    end
    y = y - 96 - 8

    -- last 14 days
    local days = T.Card(content, "Last 14 days", PAGE_W, 140)
    days:SetPoint("TOPLEFT", 0, y)
    ui.week = T.Text(days, nil, 12, C.muted)
    ui.week:SetPoint("TOPRIGHT", -12, -10)
    ui.week:SetJustifyH("RIGHT")
    ui.bars = {}
    local barW = math.floor((PAGE_W - 24) / DAYS)
    for i = 1, DAYS do
        local bar = days:CreateTexture(nil, "ARTWORK")
        bar:SetWidth(barW - 6)
        bar:SetPoint("BOTTOMLEFT", 12 + (i - 1) * barW + 3, 26)
        bar:SetColorTexture(unpack(C.accent))
        local lab = T.Text(days, nil, 10, C.faint)
        lab:SetPoint("TOP", bar, "BOTTOM", 0, -4)
        lab:SetJustifyH("CENTER")
        ui.bars[i] = { bar = bar, label = lab }
    end
    y = y - 140 - 8

    -- top zones
    local zh = 34 + TOP_ZONES * 22
    local zones = T.Card(content, "Top zones", PAGE_W, zh)
    zones:SetPoint("TOPLEFT", 0, y)
    ui.zones = {}
    for i = 1, TOP_ZONES do
        local n = T.Text(zones, nil, 13)
        n:SetPoint("TOPLEFT", 12, -30 - (i - 1) * 22)
        n:SetWidth(180)
        n:SetWordWrap(false)
        local v = T.Text(zones, nil, 12, C.muted)
        v:SetPoint("TOPRIGHT", -12, -31 - (i - 1) * 22)
        v:SetJustifyH("RIGHT")
        ui.zones[i] = { name = n, value = v }
    end
    ui.noZones = T.Text(zones, "No zones yet.", 13, C.muted)
    ui.noZones:SetPoint("TOPLEFT", 12, -30)
    y = y - zh
    content:SetHeight(-y)

    function page:Refresh()
        local c = HL.char
        local t = c.total
        ui.distance:SetText(HL.Distance(t.yards))
        ui.moving:SetText(HL.Duration(t.moving))
        ui.count:SetText(string.format(L["Activities: %d"], HL:ActivityCount()))
        local parts = {}
        for _, m in ipairs(HL.MODES) do
            local v = t.modes[m]
            if v and v >= 1 then parts[#parts + 1] = L[HL.MODE_NAMES[m]] .. " " .. HL.Distance(v) end
        end
        ui.modes:SetText(table.concat(parts, "   "))

        local r = HL:Records()
        local function Rec(rr, text)
            if not rr then return L["none yet"] end
            local a = rr.id and HL:FindActivity(rr.id)
            local tail = a and ("  -  " .. HL:ActivityName(a)) or ("  -  " .. HL.DateText(rr.when or 0))
            return text .. "|cff9aa0aa" .. tail .. "|r"
        end
        ui.rec[1]:SetText(Rec(r.yards, r.yards and HL.Distance(r.yards.v)))
        ui.rec[2]:SetText(Rec(r.moving, r.moving and HL.Duration(r.moving.v)))
        local bestKey, bestYards = HL:BestDay()
        ui.rec[3]:SetText(bestKey and (HL.Distance(bestYards) .. "|cff9aa0aa  -  " .. HL.DayText(bestKey) .. "|r") or L["none yet"])

        local list = HL:LastDays(DAYS)
        local top = 1
        for _, d in ipairs(list) do top = math.max(top, d.yards) end
        for i, d in ipairs(list) do
            local b = ui.bars[i]
            b.bar:SetHeight(math.max(1, d.yards / top * 70))
            b.bar:SetAlpha(d.yards > 0 and 1 or 0.25)
            b.label:SetText(date("%d", d.t))
        end
        ui.week:SetText(string.format(L["This week: %s"], HL.Distance(HL:ThisWeek())))

        local zl = HL:TopZones(TOP_ZONES)
        for i, z in ipairs(ui.zones) do
            local e = zl[i]
            z.name:SetShown(e ~= nil)
            z.value:SetShown(e ~= nil)
            if e then
                z.name:SetText(HL:MapName(e.mapID))
                z.value:SetText(string.format(L["%s  -  %s explored"], HL.Distance(e.yards), HL.Percent(e.explored)))
            end
        end
        ui.noZones:SetShown(#zl == 0)
    end
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
function HL:BuildSettings(page)
    local sf, content = T.Scroll(page, PAGE_W, BODY_H - 16)
    sf:SetPoint("TOPLEFT")
    local ui = {}
    self.ui.settings = ui
    local y = 0
    local function Set(key, redraw)
        return function(v)
            HL.db[key] = v
            if redraw then HL:Changed() end
        end
    end

    local rec = T.Card(content, "Recording", PAGE_W, 152)
    rec:SetPoint("TOPLEFT", 0, y)
    ui.record = T.Switch(rec, "Record where I go", function(on) HL:SetRecording(on) end)
    ui.record:SetPoint("TOPLEFT", 12, -30)
    ui.taxi = T.Switch(rec, "Count flight paths", Set("taxi"))
    ui.taxi:SetPoint("TOPLEFT", 12, -54)
    ui.auto = T.Switch(rec, "Start and end activities by themselves", Set("autoActivities", true))
    ui.auto:SetPoint("TOPLEFT", 12, -78)
    ui.idle = T.Slider(rec, "New activity after a break of", 2, 60, 1, " min", Set("idleMinutes"))
    ui.idle:SetPoint("TOPLEFT", 12, -106)
    ui.idle:SetWidth(PAGE_W - 24)
    y = y - 152 - 8

    local heat = T.Card(content, "Heatmap", PAGE_W, 214)
    heat:SetPoint("TOPLEFT", 0, y)
    ui.heat = T.Switch(heat, "Show the heatmap on the world map", function(on) HL:SetHeat(on) end)
    ui.heat:SetPoint("TOPLEFT", 12, -30)
    ui.alpha = T.Slider(heat, "Opacity", 10, 100, 5, "%", Set("alpha", true))
    ui.alpha:SetPoint("TOPLEFT", 12, -58)
    ui.alpha:SetWidth(PAGE_W - 24)
    ui.dim = T.Slider(heat, "Darken the map", 0, 80, 5, "%", Set("dim", true))
    ui.dim:SetPoint("TOPLEFT", 12, -98)
    ui.dim:SetWidth(PAGE_W - 24)
    ui.dot = T.Slider(heat, "Dot size", 3, 12, 1, " px", Set("dotPx", true))
    ui.dot:SetPoint("TOPLEFT", 12, -138)
    ui.dot:SetWidth(PAGE_W - 24)
    local pl = T.Text(heat, "Colors", 13)
    pl:SetPoint("TOPLEFT", 12, -186)
    ui.palettes = {}
    local px = 120
    for _, key in ipairs(HL.PALETTE_ORDER) do
        local b = T.Button(heat, HL.PALETTES[key].name, 80, 22)
        b:SetPoint("TOPLEFT", px, -182)
        b:SetScript("OnClick", function() HL.db.palette = key HL:Changed() end)
        -- a strip of the colours under the name
        for s = 0, 7 do
            local sw = b:CreateTexture(nil, "ARTWORK")
            sw:SetSize(8, 3)
            sw:SetPoint("BOTTOMLEFT", 8 + s * 8, 2)
            sw:SetColorTexture(HL.PaletteColor(key, s / 7))
        end
        ui.palettes[key] = b
        px = px + 86
    end
    y = y - 214 - 8

    local fl = T.Card(content, "foreverline.de", PAGE_W, 74)
    fl:SetPoint("TOPLEFT", 0, y)
    ui.share = T.Switch(fl, "Share this character on foreverline.de", function(on) HL:SetShare(on) end)
    ui.share:SetPoint("TOPLEFT", 12, -30)
    ui.shareStatus = T.Text(fl, nil, 12, C.muted)
    ui.shareStatus:SetPoint("TOPLEFT", 52, -54)
    ui.shareStatus:SetWidth(PAGE_W - 64)
    y = y - 74 - 8

    local more = T.Card(content, "More", PAGE_W, 140)
    more:SetPoint("TOPLEFT", 0, y)
    ui.minimap = T.Switch(more, "Minimap button", function(on) HL.db.minimap = on HL:UpdateMinimapButton() end)
    ui.minimap:SetPoint("TOPLEFT", 12, -30)
    ui.upload = T.Switch(more, "I use the Discord uploader (\"Upload now\" button)", Set("upload", true))
    ui.upload:SetPoint("TOPLEFT", 12, -54)
    ui.explorePins = T.Switch(more, "Show areas still to discover on the zone map", Set("explorePins", true))
    ui.explorePins:SetPoint("TOPLEFT", 12, -78)
    ui.clearZone = T.Button(more, "Clear this zone", 150, 22)
    ui.clearZone:SetPoint("TOPLEFT", 12, -108)
    ui.clearZone:SetDanger(true)
    ui.clearZone:SetScript("OnClick", function()
        local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        if mapID then
            T.Confirm(string.format(L["Clear the heatmap of %s?"], HL:MapName(mapID)), function() HL:ClearZone(mapID) end)
        end
    end)
    ui.clearAll = T.Button(more, "Clear everything", 150, 22)
    ui.clearAll:SetPoint("LEFT", ui.clearZone, "RIGHT", 8, 0)
    ui.clearAll:SetDanger(true)
    ui.clearAll:SetScript("OnClick", function()
        T.Confirm(L["Delete all heatmaps, activities and statistics of this character?"], function() HL:ClearAll() end)
    end)
    y = y - 140
    content:SetHeight(-y)

    function page:Refresh()
        local db = HL.db
        ui.record:SetOn(db.record)
        ui.taxi:SetOn(db.taxi)
        ui.idle:SetValue(db.idleMinutes)
        ui.heat:SetOn(db.heat)
        ui.alpha:SetValue(db.alpha)
        ui.dim:SetValue(db.dim)
        ui.dot:SetValue(db.dotPx)
        for key, b in pairs(ui.palettes) do b:SetPrimary(db.palette == key) end
        ui.minimap:SetOn(db.minimap)
        ui.auto:SetOn(db.autoActivities)
        ui.upload:SetOn(db.upload)
        ui.explorePins:SetOn(db.explorePins)
        ui.share:SetOn(HL:Shares())
        ui.shareStatus:SetText(HL:ForeverlineStatus())
    end
end

---------------------------------------------------------------------------
-- Minimap button: left-click the window, right-click the heatmap, drag to move
---------------------------------------------------------------------------
function HL:SetupMinimapButton()
    if self.minimapButton or not Minimap then return end
    local b = CreateFrame("Button", "HeatlineMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetPoint("CENTER")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER")
    icon:SetTexture(T.LOGO)
    b.icon = icon
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    b:SetScript("OnClick", function(_, button)
        if button == "RightButton" then HL:SetHeat(not HL.db.heat) else HL:ToggleWindow() end
    end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            HL.db.minimapAngle = math.deg(math.atan2(py / scale - my, px / scale - mx))
            HL:PlaceMinimapButton()
        end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Heatline")
        GameTooltip:AddLine(L["Left-click: window"], 1, 1, 1)
        GameTooltip:AddLine(L["Right-click: heatmap on/off"], 1, 1, 1)
        GameTooltip:AddLine(L["Drag: move"], 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.minimapButton = b
    self:UpdateMinimapButton()
end

function HL:PlaceMinimapButton()
    local b = self.minimapButton
    if not b then return end
    local a = math.rad(self.db.minimapAngle or 215)
    local r = (Minimap:GetWidth() or 140) / 2 + 10
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

function HL:UpdateMinimapButton()
    local b = self.minimapButton
    if not b then return end
    b:SetShown(self.db.minimap)
    b.icon:SetDesaturated(not self.db.heat)
    self:PlaceMinimapButton()
end

-- Heatline: the look. Dark flat panels with hairline edges, white text and
-- one ember accent for what's on or chosen. Every widget the window uses.
local ADDON, ns = ...
local L = ns.L
local T = {}
ns.Theme = T

T.FONT = "Fonts\\ARIALN.TTF"
T.LOGO = "Interface\\AddOns\\" .. tostring(ADDON) .. "\\media\\Logo"

local C = {
    win     = { 0.051, 0.056, 0.067, 0.97 },
    side    = { 0.035, 0.039, 0.047, 1 },
    card    = { 0.078, 0.084, 0.098, 1 },
    cardHi  = { 0.098, 0.106, 0.122, 1 },
    line    = { 0.14, 0.15, 0.17, 1 },
    edge    = { 0.19, 0.20, 0.23, 1 },
    btn     = { 0.12, 0.13, 0.15, 1 },
    btnHi   = { 0.17, 0.18, 0.21, 1 },
    btnEdge = { 0.24, 0.25, 0.29, 1 },
    accent  = { 1.00, 0.416, 0.169, 1 },
    accentHi = { 1.00, 0.55, 0.32, 1 },
    danger  = { 0.86, 0.33, 0.33, 1 },
    track   = { 0.19, 0.20, 0.23, 1 },
    text    = { 0.93, 0.94, 0.96 },
    muted   = { 0.58, 0.61, 0.67 },
    faint   = { 0.42, 0.45, 0.50 },
}
T.C = C

function T.Upper(s)
    return (s:upper():gsub("ä", "Ä"):gsub("ö", "Ö"):gsub("ü", "Ü"))
end

local function Fill(frame, color, layer)
    local t = frame:CreateTexture(nil, layer or "BACKGROUND")
    t:SetAllPoints()
    t:SetColorTexture(unpack(color))
    return t
end
T.Fill = Fill

local function Border(frame, color)
    local edges = {}
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = frame:CreateTexture(nil, "BORDER")
        t:SetColorTexture(unpack(color))
        if side == "TOP" or side == "BOTTOM" then
            t:SetPoint(side .. "LEFT") t:SetPoint(side .. "RIGHT") t:SetHeight(1)
        else
            t:SetPoint("TOP" .. side) t:SetPoint("BOTTOM" .. side) t:SetWidth(1)
        end
        edges[#edges + 1] = t
    end
    return edges
end
T.Border = Border

-- Text in our font. `text` is translated here; color defaults to white.
function T.Text(parent, text, size, color)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    pcall(fs.SetFont, fs, T.FONT, size or 13, "")
    local c = color or C.text
    fs:SetTextColor(c[1], c[2], c[3])
    fs:SetJustifyH("LEFT")
    fs:SetText(text and L[text] or "")
    return fs
end

-- Flat button; b:SetPrimary(true) makes it ember, b:SetDanger(true) red text
function T.Button(parent, text, width, height)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width or 90, height or 22)
    b.bg = Fill(b, C.btn)
    Border(b, C.btnEdge)
    local fs = T.Text(b, nil, 12)
    fs:SetPoint("CENTER")
    fs:SetJustifyH("CENTER")
    b.label = fs
    function b:SetLabel(t) fs:SetText(t and L[t] or "") end
    b:SetLabel(text)
    function b:Restyle()
        local base = self.primary and (self.hover and C.accentHi or C.accent) or (self.hover and C.btnHi or C.btn)
        self.bg:SetColorTexture(unpack(base))
        local tc = self.primary and { 0.08, 0.05, 0.03 } or (self.danger and C.danger or C.text)
        fs:SetTextColor(tc[1], tc[2], tc[3])
    end
    function b:SetPrimary(on) self.primary = on self:Restyle() end
    function b:SetDanger(on) self.danger = on self:Restyle() end
    b:SetScript("OnEnter", function(self) self.hover = true self:Restyle() end)
    b:SetScript("OnLeave", function(self) self.hover = false self:Restyle() end)
    b:Restyle()
    return b
end

-- A card: a lighter panel with a small uppercase title
function T.Card(parent, title, width, height)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(width, height)
    Fill(f, C.card)
    Border(f, C.line)
    if title then
        local fs = T.Text(f, nil, 11, C.muted)
        fs:SetText(T.Upper(L[title]))
        fs:SetPoint("TOPLEFT", 12, -10)
        f.title = fs
    end
    return f
end

-- An on/off switch with a label. sw:SetOn(on), sw:IsOn(); onChange(on) on click.
function T.Switch(parent, label, onChange)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(380, 22)
    local track = b:CreateTexture(nil, "ARTWORK")
    track:SetSize(30, 14)
    track:SetPoint("LEFT", 0, 0)
    local knob = b:CreateTexture(nil, "OVERLAY")
    knob:SetSize(10, 10)
    local fs = T.Text(b, label, 13)
    fs:SetPoint("LEFT", track, "RIGHT", 10, 0)
    function b:SetOn(on)
        self.on = on and true or false
        track:SetColorTexture(unpack(self.on and C.accent or C.track))
        knob:SetColorTexture(1, 1, 1, 1)
        knob:ClearAllPoints()
        knob:SetPoint("CENTER", track, self.on and "RIGHT" or "LEFT", self.on and -7 or 7, 0)
    end
    function b:IsOn() return self.on end
    b:SetScript("OnClick", function(self)
        self:SetOn(not self.on)
        if onChange then onChange(self.on) end
    end)
    b:SetOn(false)
    return b
end

-- A slider with a label and its value at the right: lo-hi in steps of `step`,
-- suffix after the number. sl:SetValue(v); onChange(v) when moved.
function T.Slider(parent, label, lo, hi, step, suffix, onChange)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(380, 36)
    local name = T.Text(f, label, 13)
    name:SetPoint("TOPLEFT", 0, 0)
    local val = T.Text(f, nil, 13, C.muted)
    val:SetPoint("TOPRIGHT", 0, 0)
    val:SetJustifyH("RIGHT")
    local s = CreateFrame("Slider", nil, f)
    s:SetOrientation("HORIZONTAL")
    s:SetPoint("BOTTOMLEFT", 0, 2)
    s:SetPoint("BOTTOMRIGHT", 0, 2)
    s:SetHeight(12)
    local bar = s:CreateTexture(nil, "BACKGROUND")
    bar:SetPoint("LEFT") bar:SetPoint("RIGHT") bar:SetHeight(4)
    bar:SetColorTexture(unpack(C.track))
    local thumb = s:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(10, 12)
    thumb:SetColorTexture(unpack(C.accent))
    s:SetThumbTexture(thumb)
    s:SetMinMaxValues(lo, hi)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    local function Show(v) val:SetText(tostring(v) .. (suffix and L[suffix] or "")) end
    s:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v / step + 0.5) * step
        Show(v)
        if not f.quiet and onChange then onChange(v) end
    end)
    function f:SetValue(v)
        self.quiet = true
        s:SetValue(v)
        self.quiet = false
        Show(v)
    end
    f.slider = s
    return f
end

-- A scrolling area; returns the scroll frame and its content (set the
-- content's height yourself)
function T.Scroll(parent, width, height)
    local sf = CreateFrame("ScrollFrame", nil, parent)
    sf:SetSize(width, height)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(width, 1)
    sf:SetScrollChild(content)
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, delta)
        local maxScroll = math.max(0, content:GetHeight() - self:GetHeight())
        local v = math.min(maxScroll, math.max(0, self:GetVerticalScroll() - delta * 40))
        self:SetVerticalScroll(v)
    end)
    return sf, content
end

-- Yes/No question; onYes() on Yes
function T.Confirm(text, onYes)
    StaticPopupDialogs = StaticPopupDialogs or {}
    StaticPopupDialogs.HEATLINE_CONFIRM = {
        text = "%s", button1 = L["Yes"], button2 = L["No"],
        OnAccept = function() onYes() end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    if StaticPopup_Show then StaticPopup_Show("HEATLINE_CONFIRM", text) end
end

-- Asks for a text; onOK(text) on OK
function T.AskText(text, start, onOK)
    StaticPopupDialogs = StaticPopupDialogs or {}
    StaticPopupDialogs.HEATLINE_TEXT = {
        text = "%s", button1 = L["OK"], button2 = L["Cancel"], hasEditBox = true, maxLetters = 60,
        OnShow = function(self)
            local box = self.editBox or self.EditBox
            if box then box:SetText(start or "") box:HighlightText() box:SetFocus() end
        end,
        OnAccept = function(self)
            local box = self.editBox or self.EditBox
            onOK(box and box:GetText() or "")
        end,
        EditBoxOnEnterPressed = function(self)
            local p = self:GetParent()
            onOK(self:GetText() or "")
            p:Hide()
        end,
        EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    if StaticPopup_Show then StaticPopup_Show("HEATLINE_TEXT", text) end
end

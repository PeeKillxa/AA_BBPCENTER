--[[
    APL_UI.luau — BBP Center Control Center for Anime Pixel Legends
    Matches the BBP Center Anime Adventures dark-neon design system:
      • 880x560 layout, pink -> purple UIGradient accents, TweenService hover/toggle/pill feedback
      • 2-column responsive group cards with icon badges, hairline rows, and animated switches
      • Sidebar with left active indicator bar + live active-feature count badges
      • 2-row Live AI Brain footer + Kai-Tun quick controls
      • Persists settings in BBP_APL_Config.json
]]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local StarterGui = game:GetService("StarterGui")
local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait()

local ENV = _G
do
    if type(getgenv) == "function" then
        local ok, g = pcall(getgenv)
        if ok and type(g) == "table" then ENV = g end
    end
end

local UI_THREAD_ID = 8
local function restoreUiCapability()
    local sf = (type(setthreadidentity) == "function" and setthreadidentity)
        or (type(setidentity) == "function" and setidentity)
        or (type(set_thread_identity) == "function" and set_thread_identity)
        or (type(syn) == "table" and type(syn.set_thread_identity) == "function" and syn.set_thread_identity)
        or nil
    if sf then pcall(sf, UI_THREAD_ID) end
end
restoreUiCapability()

-- Game Guard: Anime Pixel Legends only (GameId 10774764208 / PlaceId 127888232241302)
do
    local gid = tonumber(game.GameId) or 0
    local pid = tonumber(game.PlaceId) or 0
    if gid ~= 10774764208 and pid ~= 127888232241302 then
        warn(string.format("[BBP APL] Blocked: Not Anime Pixel Legends (GameId=%d, PlaceId=%d).", gid, pid))
        pcall(function()
            StarterGui:SetCore("SendNotification", {
                Title = "BBP Center · Wrong Game",
                Text = "สคริปต์นี้สำหรับ Anime Pixel Legends เท่านั้น",
                Duration = 6,
            })
        end)
        return
    end
end

if type(ENV._APL_UI_CLEANUP) == "function" then
    pcall(ENV._APL_UI_CLEANUP)
end

local APL = ENV._APL_ENGINE
if type(APL) ~= "table" and type(readfile) == "function" and type(loadstring) == "function" then
    for _, path in ipairs({ "APL_Engine.luau", "AnimePixelLegends_Hub/APL_Engine.luau" }) do
        if type(isfile) ~= "function" or isfile(path) then
            local ok, mod = pcall(function() return loadstring(readfile(path), "@" .. path)() end)
            if ok and type(mod) == "table" then APL = mod break end
        end
    end
end
if type(APL) ~= "table" then
    error("[BBP APL UI] APL_Engine not loaded in getgenv()._APL_ENGINE")
end

local accountConfigTag = (LocalPlayer and tonumber(LocalPlayer.UserId) and LocalPlayer.UserId > 0)
    and tostring(LocalPlayer.UserId)
    or (LocalPlayer and tostring(LocalPlayer.Name or ""):gsub("[^%w_%-]", "") or "unknown")
if accountConfigTag == "" then accountConfigTag = "unknown" end
local CONFIG_FILE = "BBP_APL_Config_" .. accountConfigTag .. ".json"
local cfg = APL.GetDefaultConfig()
local meta = { UiScale = 100, AutoStartEngine = true }

local function loadConfig()
    if type(readfile) ~= "function" then return end
    if type(isfile) == "function" and not isfile(CONFIG_FILE) then return end
    local ok, raw = pcall(readfile, CONFIG_FILE)
    if not ok or type(raw) ~= "string" or #raw < 2 then return end
    local okD, dec = pcall(function() return HttpService:JSONDecode(raw) end)
    if not okD or type(dec) ~= "table" then return end
    if type(dec.cfg) == "table" then
        for k, v in pairs(dec.cfg) do
            if cfg[k] ~= nil then cfg[k] = v end
        end
    end
    if type(dec.meta) == "table" then
        for k, v in pairs(dec.meta) do meta[k] = v end
    end
end

local function saveConfig()
    if type(writefile) ~= "function" then return false end
    local ok = pcall(function()
        writefile(CONFIG_FILE, HttpService:JSONEncode({ cfg = cfg, meta = meta }))
    end)
    return ok
end

loadConfig()

-- Exact BBP Center (AA) Dark-Neon Palette
local C = {
    base = Color3.fromRGB(11, 11, 17),
    card = Color3.fromRGB(19, 19, 29),
    header = Color3.fromRGB(14, 14, 22),
    raised = Color3.fromRGB(27, 27, 40),
    surfaceHover = Color3.fromRGB(36, 36, 52),
    border = Color3.fromRGB(38, 38, 56),
    hairline = Color3.fromRGB(28, 28, 42),
    pink = Color3.fromRGB(242, 102, 165),
    purple = Color3.fromRGB(156, 104, 250),
    focus = Color3.fromRGB(255, 160, 206),
    accentSurface = Color3.fromRGB(42, 22, 42),
    cyan = Color3.fromRGB(124, 214, 236),
    text = Color3.fromRGB(240, 242, 248),
    muted = Color3.fromRGB(154, 158, 178),
    dim = Color3.fromRGB(106, 110, 130),
    green = Color3.fromRGB(110, 226, 168),
    red = Color3.fromRGB(227, 90, 104),
    gold = Color3.fromRGB(251, 205, 116),
    orange = Color3.fromRGB(255, 166, 94),
}
local FONT = Enum.Font.GothamMedium
local BOLD = Enum.Font.GothamBold
local WIDTH, HEIGHT = 880, 560
local HEADER_H = 52
local SIDE_W = 172
local FOOTER_H = 48

local S = {
    disposed = false,
    visible = true,
    currentTab = 1,
    conns = {},
    toastUntil = 0,
    pulseOn = false,
    repainters = {},
    tabRefs = {},
}

local function addConn(sig, fn)
    local c = sig:Connect(function(...)
        restoreUiCapability()
        local ok, err = pcall(fn, ...)
        if not ok then
            warn("[BBP APL UI]", err)
        end
    end)
    table.insert(S.conns, c)
    return c
end

local function fmtCommas(n)
    local num = math.floor(tonumber(n) or 0)
    local neg = num < 0
    local s = tostring(math.abs(num))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return neg and ("-" .. out) or out
end

local function fmtShort(n)
    local num = tonumber(n) or 0
    local abs = math.abs(num)
    if abs >= 1e9 then return string.format("%.2fB", num / 1e9) end
    if abs >= 1e6 then return string.format("%.2fM", num / 1e6) end
    if abs >= 1e3 then return string.format("%.1fk", num / 1e3) end
    return fmtCommas(num)
end

local function escRich(s)
    return tostring(s or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
end

local function new(cls, props, parent)
    local inst = Instance.new(cls)
    for k, v in pairs(props or {}) do inst[k] = v end
    if parent then inst.Parent = parent end
    return inst
end

local function corner(p, r)
    return new("UICorner", { CornerRadius = UDim.new(0, r or 8) }, p)
end

local function stroke(p, col, thick, trans)
    return new("UIStroke", {
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        Color = col or C.border,
        Thickness = thick or 1,
        Transparency = trans or 0,
    }, p)
end

local function animate(obj, props, dur)
    if not obj or not obj.Parent then return end
    pcall(function()
        TweenService:Create(obj, TweenInfo.new(dur or 0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), props):Play()
    end)
end

local function applyAccentGradient(obj, enabled, colA, colB)
    local grad = new("UIGradient", {
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, colA or C.pink),
            ColorSequenceKeypoint.new(1, colB or C.purple),
        }),
        Rotation = 25,
        Enabled = enabled ~= false,
    }, obj)
    if obj:IsA("TextButton") or obj:IsA("TextLabel") then
        local lbl = obj:FindFirstChild("XtBtnLabel")
        if not lbl then
            lbl = new("TextLabel", {
                Name = "XtBtnLabel",
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Size = UDim2.fromScale(1, 1),
                Text = obj.Text,
                TextColor3 = obj.TextColor3,
                TextSize = obj.TextSize,
                Font = obj.Font,
                TextXAlignment = obj.TextXAlignment,
                TextYAlignment = obj.TextYAlignment,
                TextTruncate = obj.TextTruncate,
                ZIndex = obj.ZIndex + 1,
            }, obj)
            obj.TextTransparency = 1
            local function syncLbl()
                if not lbl.Parent then return end
                lbl.Text = obj.Text
                lbl.TextColor3 = obj.TextColor3
                lbl.TextSize = obj.TextSize
                lbl.Font = obj.Font
                lbl.TextXAlignment = obj.TextXAlignment
            end
            addConn(obj:GetPropertyChangedSignal("Text"), syncLbl)
            addConn(obj:GetPropertyChangedSignal("TextColor3"), syncLbl)
            addConn(obj:GetPropertyChangedSignal("Font"), syncLbl)
            addConn(obj:GetPropertyChangedSignal("TextSize"), syncLbl)
        end
    end
    return grad
end

local function bindHover(control, outline, restingColor, flat)
    addConn(control.MouseEnter, function()
        if flat then
            animate(control, { BackgroundColor3 = C.surfaceHover, BackgroundTransparency = 0.25 }, 0.14)
        else
            animate(control, { BackgroundColor3 = C.surfaceHover }, 0.14)
        end
        if outline then
            animate(outline, { Color = Color3.fromRGB(72, 70, 108) }, 0.14)
        end
    end)
    addConn(control.MouseLeave, function()
        if flat then
            animate(control, { BackgroundColor3 = restingColor or C.raised, BackgroundTransparency = 1 }, 0.16)
        else
            animate(control, { BackgroundColor3 = restingColor or C.raised }, 0.16)
        end
        if outline then
            animate(outline, { Color = C.border }, 0.16)
        end
    end)
end

local function getUiScale()
    return math.clamp((tonumber(meta.UiScale) or 100) / 100, 0.55, 1.35)
end

-- Mount ScreenGui
local guiParent
if type(gethui) == "function" then
    local ok, h = pcall(gethui)
    if ok and typeof(h) == "Instance" then guiParent = h end
end
if not guiParent then
    local ok, cg = pcall(function() return game:GetService("CoreGui") end)
    if ok and typeof(cg) == "Instance" then guiParent = cg end
end
if not guiParent then guiParent = LocalPlayer:WaitForChild("PlayerGui") end
local oldGui = guiParent:FindFirstChild("BBP_APL_ControlCenter")
if oldGui then pcall(function() oldGui:Destroy() end) end

local root = new("ScreenGui", {
    Name = "BBP_APL_ControlCenter",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 8600,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})
if not pcall(function() root.Parent = guiParent end) then
    root.Parent = LocalPlayer:WaitForChild("PlayerGui")
end

local main = new("Frame", {
    Name = "Window",
    BackgroundColor3 = C.base,
    BorderSizePixel = 0,
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(WIDTH, HEIGHT),
    ClipsDescendants = true,
}, root)
corner(main, 12)
stroke(main, C.border)
local winScale = new("UIScale", { Name = "WindowScale", Scale = getUiScale() }, main)

local pill = new("TextButton", {
    Name = "OpenPill",
    BackgroundColor3 = Color3.new(1, 1, 1),
    BorderSizePixel = 0,
    Position = UDim2.new(0.5, -78, 0, 12),
    Size = UDim2.fromOffset(156, 34),
    Text = "BBP · Anime Pixel",
    TextColor3 = Color3.new(1, 1, 1),
    TextSize = 12,
    Font = BOLD,
    AutoButtonColor = false,
    Visible = false,
    Active = true,
}, root)
corner(pill, 10)
stroke(pill, C.pink, 1, 0.25)
applyAccentGradient(pill, true)

-- Header (52px)
local header = new("Frame", {
    Name = "Header",
    BackgroundColor3 = C.header,
    BorderSizePixel = 0,
    Size = UDim2.new(1, 0, 0, HEADER_H),
    Active = true,
}, main)
new("Frame", {
    BackgroundColor3 = C.border,
    BorderSizePixel = 0,
    Position = UDim2.new(0, 0, 1, -1),
    Size = UDim2.new(1, 0, 0, 1),
}, header)

local mono = new("TextLabel", {
    BackgroundColor3 = Color3.new(1, 1, 1),
    BorderSizePixel = 0,
    Position = UDim2.fromOffset(14, 9),
    Size = UDim2.fromOffset(34, 34),
    Text = "BBP",
    TextColor3 = Color3.new(1, 1, 1),
    TextSize = 11,
    Font = BOLD,
}, header)
corner(mono, 9)
applyAccentGradient(mono, true)

new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(58, 7),
    Size = UDim2.fromOffset(160, 20),
    Text = "BBP Center",
    TextColor3 = C.text,
    TextSize = 15,
    Font = BOLD,
    TextXAlignment = Enum.TextXAlignment.Left,
}, header)

local gameChip = new("TextLabel", {
    BackgroundColor3 = C.accentSurface,
    BorderSizePixel = 0,
    Position = UDim2.fromOffset(154, 9),
    Size = UDim2.fromOffset(44, 17),
    Text = "APL",
    TextColor3 = C.pink,
    TextSize = 9,
    Font = BOLD,
}, header)
corner(gameChip, 5)
stroke(gameChip, C.pink, 1, 0.45)

new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(58, 28),
    Size = UDim2.fromOffset(220, 15),
    Text = "Anime Pixel Legends · Auto Hub",
    TextColor3 = C.dim,
    TextSize = 10,
    Font = FONT,
    TextXAlignment = Enum.TextXAlignment.Left,
}, header)

local statsBox = new("Frame", {
    BackgroundColor3 = C.raised,
    BorderSizePixel = 0,
    Position = UDim2.new(1, -432, 0, 8),
    Size = UDim2.fromOffset(222, 36),
}, header)
corner(statsBox, 8)
stroke(statsBox, C.border)

local hdrGems = new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(10, 3),
    Size = UDim2.new(1, -20, 0, 16),
    Text = "💎 0  (+0/hr)",
    TextColor3 = C.cyan,
    TextSize = 11,
    Font = BOLD,
    TextXAlignment = Enum.TextXAlignment.Right,
    TextTruncate = Enum.TextTruncate.AtEnd,
}, statsBox)
local hdrRate = new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(10, 18),
    Size = UDim2.new(1, -20, 0, 14),
    Text = "Lv.1 · ⚔️ 0 · Wave 0",
    TextColor3 = C.muted,
    TextSize = 10,
    Font = FONT,
    TextXAlignment = Enum.TextXAlignment.Right,
    TextTruncate = Enum.TextTruncate.AtEnd,
}, statsBox)

local kaiTunHdrBtn = new("TextButton", {
    BackgroundColor3 = C.raised,
    BorderSizePixel = 0,
    Position = UDim2.new(1, -200, 0, 10),
    Size = UDim2.fromOffset(82, 32),
    Text = "ไก่ตัน",
    TextColor3 = C.muted,
    TextSize = 11,
    Font = BOLD,
    AutoButtonColor = false,
    ZIndex = 5,
}, header)
corner(kaiTunHdrBtn, 8)
local kaiTunHdrStroke = stroke(kaiTunHdrBtn, C.border)

local masterBtn = new("TextButton", {
    BackgroundColor3 = C.raised,
    BorderSizePixel = 0,
    Position = UDim2.new(1, -110, 0, 10),
    Size = UDim2.fromOffset(62, 32),
    Text = "OFF",
    TextColor3 = C.muted,
    TextSize = 11,
    Font = BOLD,
    AutoButtonColor = false,
    ZIndex = 5,
}, header)
corner(masterBtn, 8)
local masterStroke = stroke(masterBtn, C.border)

local hideBtn = new("TextButton", {
    BackgroundColor3 = C.raised,
    BorderSizePixel = 0,
    Position = UDim2.new(1, -42, 0, 10),
    Size = UDim2.fromOffset(30, 32),
    Text = "—",
    TextColor3 = C.muted,
    TextSize = 14,
    Font = BOLD,
    AutoButtonColor = false,
    ZIndex = 5,
}, header)
corner(hideBtn, 8)
local hideStroke = stroke(hideBtn, C.border)
bindHover(hideBtn, hideStroke, C.raised, false)

-- Draggable header & pill
local function bindDrag(handle, target)
    local dragging, dragStart, startPos
    addConn(handle.InputBegan, function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = inp.Position
            startPos = target.Position
        end
    end)
    addConn(UserInputService.InputChanged, function(inp)
        if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
            local d = inp.Position - dragStart
            target.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end)
    addConn(UserInputService.InputEnded, function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)
end
bindDrag(header, main)
bindDrag(pill, pill)

-- Sidebar + Content + 2-Row Live AI Brain Footer
local sidebar = new("Frame", {
    Name = "Sidebar",
    BackgroundColor3 = C.header,
    BorderSizePixel = 0,
    Position = UDim2.fromOffset(0, HEADER_H),
    Size = UDim2.new(0, SIDE_W, 1, -(HEADER_H + FOOTER_H)),
}, main)
new("Frame", {
    BackgroundColor3 = C.border,
    BorderSizePixel = 0,
    Position = UDim2.new(1, -1, 0, 0),
    Size = UDim2.new(0, 1, 1, 0),
}, sidebar)

local contentArea = new("Frame", {
    Name = "Content",
    BackgroundColor3 = C.base,
    BorderSizePixel = 0,
    Position = UDim2.fromOffset(SIDE_W, HEADER_H),
    Size = UDim2.new(1, -SIDE_W, 1, -(HEADER_H + FOOTER_H)),
    ClipsDescendants = true,
}, main)

local footer = new("Frame", {
    Name = "Footer",
    BackgroundColor3 = C.header,
    BorderSizePixel = 0,
    AnchorPoint = Vector2.new(0, 1),
    Position = UDim2.new(0, 0, 1, 0),
    Size = UDim2.new(1, 0, 0, FOOTER_H),
}, main)
new("Frame", {
    BackgroundColor3 = C.border,
    BorderSizePixel = 0,
    Size = UDim2.new(1, 0, 0, 1),
}, footer)
local glowLine = new("Frame", {
    BackgroundColor3 = Color3.new(1, 1, 1),
    BorderSizePixel = 0,
    Size = UDim2.new(0.45, 0, 0, 1),
    BackgroundTransparency = 0.18,
}, footer)
new("UIGradient", {
    Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, C.pink),
        ColorSequenceKeypoint.new(0.55, C.purple),
        ColorSequenceKeypoint.new(1, C.cyan),
    }),
    Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0),
        NumberSequenceKeypoint.new(1, 1),
    }),
}, glowLine)

local brainChip = new("Frame", {
    BackgroundColor3 = C.raised,
    BorderSizePixel = 0,
    Position = UDim2.fromOffset(12, 6),
    Size = UDim2.fromOffset(66, 18),
}, footer)
corner(brainChip, 5)
local brainStroke = stroke(brainChip, C.border, 1, 0.35)
local brainDot = new("Frame", {
    BackgroundColor3 = C.dim,
    BorderSizePixel = 0,
    Position = UDim2.fromOffset(6, 6),
    Size = UDim2.fromOffset(6, 6),
}, brainChip)
corner(brainDot, 3)
local brainTag = new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(15, 0),
    Size = UDim2.new(1, -17, 1, 0),
    Text = "IDLE",
    TextColor3 = C.muted,
    TextSize = 9,
    Font = BOLD,
}, brainChip)

local footerThought = new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(86, 6),
    Size = UDim2.new(1, -220, 0, 18),
    Text = "Standing by",
    TextColor3 = C.text,
    TextSize = 11,
    Font = FONT,
    RichText = true,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
}, footer)

local footerStatus = new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.new(1, -132, 0, 6),
    Size = UDim2.fromOffset(120, 18),
    Text = "Idle",
    TextColor3 = C.muted,
    TextSize = 11,
    Font = BOLD,
    TextXAlignment = Enum.TextXAlignment.Right,
}, footer)

local footerQueue = new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(12, 26),
    Size = UDim2.new(1, -150, 0, 16),
    Text = "<font color=\"#6A6E82\">All engines standby · Click ON to start</font>",
    TextColor3 = C.muted,
    TextSize = 10,
    Font = FONT,
    RichText = true,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
}, footer)

new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.new(1, -136, 0, 26),
    Size = UDim2.fromOffset(124, 16),
    Text = "RightControl · Hide",
    TextColor3 = C.dim,
    TextSize = 10,
    Font = FONT,
    TextXAlignment = Enum.TextXAlignment.Right,
}, footer)

local function setBrainChip(tag, col)
    brainTag.Text = tag
    brainTag.TextColor3 = col
    brainDot.BackgroundColor3 = col
    brainStroke.Color = col
end

local function showToast(msg)
    S.toastUntil = os.clock() + 2.2
    setBrainChip("SYNC", C.pink)
    footerThought.Text = "<font color=\"#F0F2F8\">" .. escRich(msg) .. "</font>"
end

local repaintAll
local refreshUI

local function commitConfig(msg)
    APL.SetConfig(cfg)
    saveConfig()
    if type(repaintAll) == "function" then repaintAll() end
    if msg then showToast(msg) end
end

local function setVisible(v)
    S.visible = v == true
    winScale.Scale = getUiScale()
    main.Visible = S.visible
    pill.Visible = not S.visible
end

addConn(hideBtn.MouseButton1Click, function() setVisible(false) end)
addConn(pill.MouseButton1Click, function() setVisible(true) end)
addConn(UserInputService.InputBegan, function(inp, gpe)
    if not gpe and inp.KeyCode == Enum.KeyCode.RightControl then
        setVisible(not S.visible)
    end
end)

local function isEngineRunning()
    if type(APL.IsRunning) == "function" then
        return APL.IsRunning()
    end
    local ok, snap = pcall(APL.GetSnapshot)
    restoreUiCapability()
    return ok and type(snap) == "table" and snap.running == true or false
end

local function syncMasterButton()
    restoreUiCapability()
    local on = isEngineRunning()
    masterBtn.Text = on and "● ON" or "OFF"
    masterBtn.BackgroundColor3 = on and Color3.fromRGB(20, 50, 38) or C.raised
    masterBtn.TextColor3 = on and C.green or C.muted
    masterStroke.Color = on and C.green or C.border

    local ktOn = cfg.KaiTunMode == true
    kaiTunHdrBtn.Text = ktOn and "ไก่ตัน ✓" or "ไก่ตัน"
    kaiTunHdrBtn.BackgroundColor3 = ktOn and Color3.fromRGB(54, 40, 16) or C.raised
    kaiTunHdrBtn.TextColor3 = ktOn and C.gold or C.muted
    kaiTunHdrStroke.Color = ktOn and C.gold or C.border
end

repaintAll = function()
    restoreUiCapability()
    for _, fn in ipairs(S.repainters) do pcall(fn) end
end

addConn(kaiTunHdrBtn.MouseButton1Click, function()
    cfg.KaiTunMode = not (cfg.KaiTunMode == true)
    if cfg.KaiTunMode and not isEngineRunning() then
        APL.Start(cfg)
    end
    commitConfig(cfg.KaiTunMode and "เปิดโหมดไก่ตันแล้ว!" or "ปิดโหมดไก่ตัน")
    syncMasterButton()
    if type(refreshUI) == "function" then task.spawn(function() pcall(refreshUI) end) end
end)

addConn(masterBtn.MouseButton1Click, function()
    if isEngineRunning() then
        APL.Stop()
        showToast("Engine stopped")
    else
        APL.Start(cfg)
        showToast("Engine started!")
    end
    syncMasterButton()
end)

-- ============================================================================
-- SIDEBAR TABS (AA DESIGN SYSTEM: Left Active Bar + Live Count Badge)
-- ============================================================================
local TAB_DEFS = {
    { title = "Farm & Kai-Tun",   code = "FM" },
    { title = "Codes & Claims",   code = "CD" },
    { title = "Banner Sniper",    code = "BN" },
    { title = "Food & Team",      code = "TM" },
    { title = "Auction House",    code = "AH" },
    { title = "Settings & Log",   code = "CF" },
}
local tabPages = {}

local function selectTab(idx)
    S.currentTab = idx
    for i, ref in ipairs(S.tabRefs) do
        local act = (i == idx)
        ref.bar.Visible = act
        animate(ref.btn, {
            BackgroundColor3 = act and C.accentSurface or C.header,
            BackgroundTransparency = act and 0 or 1,
        }, 0.16)
        ref.lbl.TextColor3 = act and C.text or C.muted
        ref.lbl.Font = act and BOLD or FONT
        ref.tag.TextColor3 = act and C.pink or C.dim
        ref.stroke.Transparency = act and 0.45 or 1
    end
    for i, p in ipairs(tabPages) do
        p.Visible = (i == idx)
    end
end

for i, info in ipairs(TAB_DEFS) do
    local b = new("TextButton", {
        Name = "Tab_" .. i,
        BackgroundColor3 = C.accentSurface,
        BackgroundTransparency = (i == 1) and 0 or 1,
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(10, 12 + (i - 1) * 40),
        Size = UDim2.new(1, -20, 0, 34),
        Text = "",
        AutoButtonColor = false,
    }, sidebar)
    corner(b, 8)
    local bStroke = stroke(b, C.pink, 1, (i == 1) and 0.45 or 1)

    local leftBar = new("Frame", {
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(0, 6),
        Size = UDim2.fromOffset(3, 22),
        Visible = (i == 1),
    }, b)
    corner(leftBar, 2)
    applyAccentGradient(leftBar, true)

    local tagLbl = new("TextLabel", {
        BackgroundColor3 = C.raised,
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(8, 7),
        Size = UDim2.fromOffset(24, 20),
        Text = info.code,
        TextColor3 = (i == 1) and C.pink or C.dim,
        TextSize = 9,
        Font = BOLD,
    }, b)
    corner(tagLbl, 5)

    local txtLbl = new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(37, 0),
        Size = UDim2.new(1, -66, 1, 0),
        Text = info.title,
        TextColor3 = (i == 1) and C.text or C.muted,
        TextSize = 11,
        Font = (i == 1) and BOLD or FONT,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, b)

    local countPill = new("TextLabel", {
        BackgroundColor3 = C.raised,
        BorderSizePixel = 0,
        Position = UDim2.new(1, -26, 0.5, -9),
        Size = UDim2.fromOffset(20, 18),
        Text = "0",
        TextColor3 = C.muted,
        TextSize = 9,
        Font = BOLD,
        Visible = false,
    }, b)
    corner(countPill, 5)
    local countStroke = stroke(countPill, C.border)

    S.tabRefs[i] = {
        btn = b,
        bar = leftBar,
        tag = tagLbl,
        lbl = txtLbl,
        stroke = bStroke,
        badge = countPill,
        badgeStroke = countStroke,
    }

    addConn(b.MouseEnter, function()
        if S.currentTab ~= i then
            animate(b, { BackgroundColor3 = C.raised, BackgroundTransparency = 0.2 }, 0.14)
        end
    end)
    addConn(b.MouseLeave, function()
        if S.currentTab ~= i then
            animate(b, { BackgroundTransparency = 1 }, 0.16)
        end
    end)
    addConn(b.MouseButton1Click, function() selectTab(i) end)

    local scroll = new("ScrollingFrame", {
        Name = "Page_" .. i,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(12, 10),
        Size = UDim2.new(1, -24, 1, -20),
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = C.purple,
        CanvasSize = UDim2.fromOffset(0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        Visible = (i == 1),
    }, contentArea)
    new("UIPadding", { PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) }, scroll)
    new("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 10),
    }, scroll)
    tabPages[i] = scroll
end

-- ============================================================================
-- AA DESIGN SYSTEM COMPONENT BUILDERS
-- ============================================================================
local function makeColumns(parent)
    local grid = new("Frame", {
        Name = "Columns",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, parent)
    new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        Padding = UDim.new(0, 10),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, grid)
    local cols = {}
    for i = 1, 2 do
        local col = new("Frame", {
            Name = "Col" .. i,
            BackgroundTransparency = 1,
            LayoutOrder = i,
            Size = UDim2.new(0.5, -5, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
        }, grid)
        new("UIListLayout", {
            Padding = UDim.new(0, 10),
            SortOrder = Enum.SortOrder.LayoutOrder,
        }, col)
        cols[i] = col
    end
    return cols[1], cols[2]
end

local function makeGroup(parent, title, accentCol, glyph)
    local group = new("Frame", {
        BackgroundColor3 = C.card,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, parent)
    corner(group, 11)
    stroke(group, C.border)
    new("UIPadding", {
        PaddingLeft = UDim.new(0, 11),
        PaddingRight = UDim.new(0, 11),
        PaddingTop = UDim.new(0, 9),
        PaddingBottom = UDim.new(0, 10),
    }, group)
    new("UIListLayout", {
        Padding = UDim.new(0, 5),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, group)

    if title then
        local headerRow = new("Frame", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 22),
            LayoutOrder = -2,
        }, group)
        local badge = new("TextLabel", {
            BackgroundColor3 = C.raised,
            BorderSizePixel = 0,
            Position = UDim2.fromOffset(0, 2),
            Size = UDim2.fromOffset(18, 18),
            Text = glyph or "◆",
            TextColor3 = accentCol or C.pink,
            TextSize = 10,
            Font = BOLD,
        }, headerRow)
        corner(badge, 5)
        stroke(badge, accentCol or C.pink, 1, 0.55)
        new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(25, 0),
            Size = UDim2.new(1, -25, 1, 0),
            Text = title,
            TextColor3 = C.text,
            TextSize = 13,
            Font = BOLD,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, headerRow)
        new("Frame", {
            BackgroundColor3 = C.border,
            BorderSizePixel = 0,
            Size = UDim2.new(1, 0, 0, 1),
            LayoutOrder = -1,
        }, group)
    end
    return group
end

local function makeToggle(parent, titleText, descText, getFn, setFn, accentCol)
    local hasDesc = descText and descText ~= ""
    local row = new("TextButton", {
        Name = titleText,
        AutomaticSize = Enum.AutomaticSize.Y,
        AutoButtonColor = false,
        BackgroundColor3 = C.raised,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 36),
        Text = "",
    }, parent)
    corner(row, 8)
    local outline = stroke(row, C.border, 1, 1)
    new("Frame", {
        BackgroundColor3 = C.hairline,
        BorderSizePixel = 0,
        AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, 4, 1, 0),
        Size = UDim2.new(1, -8, 0, 1),
    }, row)

    local copy = new("Frame", {
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(6, hasDesc and 5 or 9),
        Size = UDim2.new(1, -58, 0, 0),
    }, row)
    new("UIPadding", { PaddingBottom = UDim.new(0, hasDesc and 6 or 9) }, copy)
    new("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder }, copy)

    local heading = new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 17),
        AutomaticSize = Enum.AutomaticSize.Y,
        Text = titleText,
        TextColor3 = C.text,
        TextSize = 12,
        Font = FONT,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, copy)
    if hasDesc then
        new("TextLabel", {
            LayoutOrder = 1,
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 13),
            AutomaticSize = Enum.AutomaticSize.Y,
            Text = descText,
            TextColor3 = C.dim,
            TextSize = 10,
            Font = FONT,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, copy)
    end

    local track = new("Frame", {
        BackgroundColor3 = C.raised,
        BorderSizePixel = 0,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -6, 0.5, 0),
        Size = UDim2.fromOffset(42, 22),
    }, row)
    corner(track, 11)
    local trackStroke = stroke(track, C.border)
    local trackGrad = applyAccentGradient(track, false, accentCol or C.pink, accentCol or C.purple)
    local knob = new("Frame", {
        BackgroundColor3 = C.muted,
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(3, 3),
        Size = UDim2.fromOffset(16, 16),
    }, track)
    corner(knob, 8)

    local function paint(anim)
        restoreUiCapability()
        local on = getFn() == true
        trackGrad.Enabled = on
        local bgCol = on and Color3.new(1, 1, 1) or C.raised
        local knPos = on and UDim2.fromOffset(23, 3) or UDim2.fromOffset(3, 3)
        local knCol = on and Color3.new(1, 1, 1) or C.muted
        local stCol = on and (accentCol or C.pink) or C.border
        if anim then
            animate(track, { BackgroundColor3 = bgCol }, 0.16)
            animate(knob, { Position = knPos, BackgroundColor3 = knCol }, 0.16)
            animate(trackStroke, { Color = stCol }, 0.16)
        else
            track.BackgroundColor3 = bgCol
            knob.Position = knPos
            knob.BackgroundColor3 = knCol
            trackStroke.Color = stCol
        end
        heading.TextColor3 = on and C.text or Color3.fromRGB(218, 222, 234)
    end

    bindHover(row, outline, C.raised, true)
    paint(false)
    table.insert(S.repainters, function() paint(false) end)

    local lastClick = 0
    addConn(row.MouseButton1Click, function()
        local now = os.clock()
        if now - lastClick < 0.08 then return end
        lastClick = now
        setFn(not (getFn() == true))
        paint(true)
    end)
    return row
end

local function makeSegmented(parent, titleText, options, getFn, setFn)
    local wrap = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, parent)
    new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, wrap)
    new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 16),
        Text = titleText,
        TextColor3 = C.muted,
        TextSize = 11,
        Font = BOLD,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, wrap)

    local rail = new("Frame", {
        BackgroundColor3 = C.header,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 32),
    }, wrap)
    corner(rail, 8)
    stroke(rail, C.border)
    new("UIPadding", { PaddingLeft = UDim.new(0, 3), PaddingRight = UDim.new(0, 3), PaddingTop = UDim.new(0, 3), PaddingBottom = UDim.new(0, 3) }, rail)

    local count = math.max(1, #options)
    local btns = {}
    local function paint()
        local cur = getFn()
        for _, it in ipairs(btns) do
            local act = (it.val == cur)
            it.grad.Enabled = act
            it.btn.BackgroundColor3 = act and Color3.new(1, 1, 1) or C.raised
            it.btn.BackgroundTransparency = act and 0 or 1
            it.btn.TextColor3 = act and Color3.new(1, 1, 1) or C.muted
            it.btn.Font = act and BOLD or FONT
            it.st.Transparency = act and 0.25 or 1
        end
    end

    for idx, opt in ipairs(options) do
        local val = type(opt) == "table" and opt.value or opt
        local lbl = type(opt) == "table" and (opt.label or tostring(opt.value)) or tostring(opt)
        local b = new("TextButton", {
            BackgroundColor3 = C.raised,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Position = UDim2.new((idx - 1) / count, 1, 0, 0),
            Size = UDim2.new(1 / count, -2, 1, 0),
            Text = lbl,
            TextColor3 = C.muted,
            TextSize = (count >= 5) and 10 or 11,
            Font = FONT,
            AutoButtonColor = false,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, rail)
        corner(b, 6)
        local st = stroke(b, C.pink, 1, 1)
        local gr = applyAccentGradient(b, false)
        btns[idx] = { val = val, btn = b, st = st, grad = gr }

        addConn(b.MouseEnter, function()
            if getFn() ~= val then
                animate(b, { BackgroundColor3 = C.surfaceHover, BackgroundTransparency = 0 }, 0.12)
            end
        end)
        addConn(b.MouseLeave, function()
            if getFn() ~= val then
                animate(b, { BackgroundTransparency = 1 }, 0.14)
            end
        end)
        addConn(b.MouseButton1Click, function()
            setFn(val)
            paint()
        end)
    end
    paint()
    table.insert(S.repainters, paint)
    return wrap
end

local function makeInputRow(parent, labelText, placeholder, getFn, setFn, isNumber)
    local row = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 30),
    }, parent)
    new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(0.46, -6, 1, 0),
        Text = labelText,
        TextColor3 = C.muted,
        TextSize = 11,
        Font = FONT,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, row)
    local tb = new("TextBox", {
        BackgroundColor3 = C.header,
        BorderSizePixel = 0,
        Position = UDim2.new(0.46, 0, 0, 1),
        Size = UDim2.new(0.54, 0, 0, 28),
        Text = tostring(getFn() or ""),
        PlaceholderText = placeholder or "",
        PlaceholderColor3 = C.dim,
        TextColor3 = C.text,
        TextSize = 11,
        Font = FONT,
        ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)
    corner(tb, 7)
    local st = stroke(tb, C.border)
    new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, tb)
    addConn(tb.Focused, function()
        animate(st, { Color = C.focus }, 0.14)
        animate(tb, { BackgroundColor3 = C.raised }, 0.14)
    end)
    addConn(tb.FocusLost, function()
        animate(st, { Color = C.border }, 0.16)
        animate(tb, { BackgroundColor3 = C.header }, 0.16)
        if isNumber then
            local n = tonumber((tb.Text:gsub(",", "")))
            if n then setFn(n) end
            tb.Text = tostring(getFn())
        else
            setFn(tb.Text)
        end
    end)
    table.insert(S.repainters, function()
        if not tb:IsFocused() then tb.Text = tostring(getFn() or "") end
    end)
    return tb
end

local function makeActionBtn(parent, text, col, onClick)
    local b = new("TextButton", {
        BackgroundColor3 = C.raised,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 30),
        Text = text,
        TextColor3 = col or C.text,
        TextSize = 11,
        Font = BOLD,
        AutoButtonColor = false,
    }, parent)
    corner(b, 8)
    local st = stroke(b, col or C.purple, 1, 0.45)
    bindHover(b, st, C.raised, false)
    addConn(b.MouseButton1Click, onClick)
    return b
end

local function makeTipBanner(parent, titleText, lines, accentCol)
    local col = accentCol or C.cyan
    local card = new("Frame", {
        BackgroundColor3 = Color3.fromRGB(16, 19, 30),
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, parent)
    corner(card, 10)
    stroke(card, col, 1, 0.55)
    new("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8), PaddingLeft = UDim.new(0, 11), PaddingRight = UDim.new(0, 11) }, card)
    new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }, card)

    local hdr = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 18) }, card)
    new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -68, 1, 0),
        Text = "💡 " .. tostring(titleText),
        TextColor3 = col,
        TextSize = 11,
        Font = BOLD,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, hdr)
    local foldBtn = new("TextButton", {
        BackgroundColor3 = C.raised,
        BorderSizePixel = 0,
        Position = UDim2.new(1, -64, 0, 0),
        Size = UDim2.fromOffset(64, 18),
        Text = "พับเก็บ ▲",
        TextColor3 = C.muted,
        TextSize = 10,
        Font = BOLD,
        AutoButtonColor = false,
    }, hdr)
    corner(foldBtn, 5)
    stroke(foldBtn, C.border)

    local bodyWrap = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, card)
    new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, bodyWrap)

    for _, line in ipairs(lines or {}) do
        new("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            Text = line,
            TextColor3 = Color3.fromRGB(214, 220, 238),
            TextSize = 10,
            Font = FONT,
            RichText = true,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, bodyWrap)
    end

    local open = false
    bodyWrap.Visible = open
    foldBtn.Text = "ดู Tips ▼"
    addConn(foldBtn.MouseButton1Click, function()
        open = not open
        bodyWrap.Visible = open
        foldBtn.Text = open and "พับเก็บ ▲" or "ดู Tips ▼"
    end)
    return card
end

-- ============================================================================
-- TAB 1: FARM & KAI-TUN
-- ============================================================================
local statGemsLbl, statPowerLbl, statFoodLbl, statFeatLbl, kaiTunStatusLbl
do
    local p = tabPages[1]

    local grid = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 56),
    }, p)
    new("UIGridLayout", {
        CellPadding = UDim2.fromOffset(8, 8),
        CellSize = UDim2.new(0.25, -6, 0, 56),
    }, grid)

    local function makeStatTile(title, col)
        local f = new("Frame", { BackgroundColor3 = C.card, BorderSizePixel = 0 }, grid)
        corner(f, 10)
        stroke(f, C.border)
        new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(10, 6),
            Size = UDim2.new(1, -20, 0, 13),
            Text = title,
            TextColor3 = C.dim,
            TextSize = 9,
            Font = BOLD,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, f)
        local val = new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(10, 21),
            Size = UDim2.new(1, -20, 0, 28),
            Text = "—",
            TextColor3 = col,
            TextSize = 11,
            Font = BOLD,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextWrapped = true,
        }, f)
        return val
    end
    statGemsLbl  = makeStatTile("GEMS & RATE", C.cyan)
    statPowerLbl = makeStatTile("LEVEL & POWER", C.gold)
    statFoodLbl  = makeStatTile("FOOD BUFF (5H)", C.green)
    statFeatLbl  = makeStatTile("20M FEATURED", C.pink)

    local cKai = makeGroup(p, "AUTO KAI-TUN (เล่นเองจาก Lv.1 → เลทเกมครบ 5 เฟส)", C.gold, "★")
    makeToggle(cKai, "เปิดโหมดไก่ตัน (Zero-Config Auto Everything)",
        "จัดการให้หมด: ดัน Story/Infinite → รับโค้ด 1.6M → อาหาร 5 ชม. → Raid บอสปืน → ล่า 3x Speed/VIP/Secret (ไม่ทับค่าที่ตั้งเองตอนปิด)",
        function() return cfg.KaiTunMode end,
        function(v)
            cfg.KaiTunMode = v
            if v and not isEngineRunning() then APL.Start(cfg) end
            commitConfig(v and "เปิดโหมดไก่ตันแล้ว!" or "ปิดโหมดไก่ตัน")
            syncMasterButton()
            if type(refreshUI) == "function" then task.spawn(function() pcall(refreshUI) end) end
        end, C.gold)
    local ktL, ktR = makeColumns(cKai)
    makeToggle(ktL, "ให้ไก่ตันช้อนซื้อตลาดประมูล (Lv.50+)", "สไนป์ 3x Speed → VIP → Skip → Secret/Pet อัตโนมัติ",
        function() return cfg.KaiTunAutoBuyAuction ~= false end,
        function(v) cfg.KaiTunAutoBuyAuction = v; commitConfig("Kai-Tun Auction: " .. tostring(v)) end, C.gold)
    makeToggle(ktR, "ให้ไก่ตันสุ่ม Crest ทีมอัตโนมัติ (Stage 2+)", "สุ่ม Crest ตัว Mythic+ ในทีม (เหลือ Token ไว้ >= 50)",
        function() return cfg.KaiTunAutoRollCrest ~= false end,
        function(v) cfg.KaiTunAutoRollCrest = v; commitConfig("Kai-Tun Crest: " .. tostring(v)) end, C.gold)

    kaiTunStatusLbl = new("TextLabel", {
        BackgroundColor3 = C.header,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        Text = "สถานะ: ปิดอยู่ — เปิดสวิตช์ด้านบนเพื่อให้สคริปต์เดินระบบไก่ตันให้ครบทุกเฟส",
        TextColor3 = C.muted,
        TextSize = 11,
        Font = FONT,
        RichText = true,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, cKai)
    corner(kaiTunStatusLbl, 8)
    stroke(kaiTunStatusLbl, C.border)
    new("UIPadding", { PaddingTop = UDim.new(0, 7), PaddingBottom = UDim.new(0, 7), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, kaiTunStatusLbl)

    local colL, colR = makeColumns(p)

    local gFarm = makeGroup(colL, "Smart Farm & Raid", C.pink, "⚔")
    makeSegmented(gFarm, "Active Farm Mode", {
        { value = "Off",      label = "Off" },
        { value = "Smart",    label = "Smart" },
        { value = "Raid",     label = "Raid" },
        { value = "Story",    label = "Story" },
        { value = "Infinite", label = "Infinite" },
    }, function() return cfg.FarmMode end, function(v) cfg.FarmMode = v; commitConfig("Farm Mode: " .. v) end)
    makeInputRow(gFarm, "Smart Target Level (Infinite→Raid)", "55", function() return cfg.SmartTargetLevel end, function(n)
        cfg.SmartTargetLevel = math.clamp(math.floor(n), 1, 200)
        commitConfig("Smart target Lv." .. cfg.SmartTargetLevel)
    end, true)

    new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 15),
        Text = "Target Raid Boss (Gun Devil = เพชรคุ้มสุด)",
        TextColor3 = C.muted,
        TextSize = 11,
        Font = BOLD,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, gFarm)
    local bossGrid = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, gFarm)
    new("UIGridLayout", { CellPadding = UDim2.fromOffset(5, 5), CellSize = UDim2.new(0.5, -3, 0, 26) }, bossGrid)
    local bossBtns = {}
    local function paintBosses()
        for _, it in ipairs(bossBtns) do
            local act = (cfg.RaidBoss == it.key)
            it.grad.Enabled = act
            it.btn.BackgroundColor3 = act and Color3.new(1, 1, 1) or C.raised
            it.btn.TextColor3 = act and Color3.new(1, 1, 1) or C.muted
            it.btn.Font = act and BOLD or FONT
            it.st.Color = act and C.pink or C.border
        end
    end
    for _, b in ipairs(APL.RAID_BOSS_LIST) do
        local shortNm = b.name:match("^[^(]+"):gsub("%s+$", "")
        local btn = new("TextButton", {
            BackgroundColor3 = C.raised,
            BorderSizePixel = 0,
            Text = shortNm,
            TextColor3 = C.muted,
            TextSize = 10,
            Font = FONT,
            AutoButtonColor = false,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, bossGrid)
        corner(btn, 6)
        local st = stroke(btn, C.border)
        local gr = applyAccentGradient(btn, false)
        table.insert(bossBtns, { key = b.key, btn = btn, st = st, grad = gr })
        addConn(btn.MouseButton1Click, function()
            cfg.RaidBoss = b.key
            paintBosses()
            commitConfig("Raid Boss: " .. shortNm)
        end)
    end
    paintBosses()
    table.insert(S.repainters, paintBosses)

    makeSegmented(gFarm, "Raid Difficulty", { "Auto", "Normal", "Nightmare", "Abyss" },
        function() return cfg.RaidDiff end, function(v) cfg.RaidDiff = v; commitConfig("Raid Diff: " .. v) end)

    local gQol = makeGroup(colR, "Story & Battle QoL", C.cyan, "⚡")
    makeSegmented(gQol, "Story Difficulty", { "Normal", "Hard", "Nightmare", "Abyss" },
        function() return cfg.StoryDiff end, function(v) cfg.StoryDiff = v; commitConfig("Story Diff: " .. v) end)
    makeToggle(gQol, "Auto Equip Best Team (ใส่ทีม 6★/เมต้าออโต้)", "ดึงตัวระดับสูงสุด + คู่ Rimuru/Shizu ลงทีมอัตโนมัติ",
        function() return cfg.AutoEquipBestTeam end, function(v) cfg.AutoEquipBestTeam = v; commitConfig("Auto Equip Best Team: " .. tostring(v)) end, C.cyan)
    makeToggle(gQol, "Auto World Boss", "เวิลด์บอสโผล่เมื่อไหร่จะเข้าตีให้อัตโนมัติ",
        function() return cfg.AutoWorldBoss end, function(v) cfg.AutoWorldBoss = v; commitConfig("Auto World Boss") end, C.cyan)
    makeToggle(gQol, "Auto Battle Ultimates & Items", "เปิดออโต้อัลติตัวละครและสกิลเกียร์ในเกมตลอด",
        function() return cfg.AutoBattleOn end, function(v) cfg.AutoBattleOn = v; commitConfig("Auto Battle") end, C.pink)
    makeToggle(gQol, "Auto Max Battle Speed (2x / 3x)", "ล็อกสปีดสูงสุดที่มีให้อัตโนมัติ (3x ถ้ามีพาส / 2x ฟรี)",
        function() return cfg.AutoMaxSpeed end, function(v) cfg.AutoMaxSpeed = v; commitConfig("Auto Max Speed") end, C.pink)
    makeToggle(gQol, "Anti-AFK Protection", "กัน Roblox เตะหลุดเมื่อปล่อยบอทเกิน 20 นาที",
        function() return cfg.AntiAFK end, function(v) cfg.AntiAFK = v; commitConfig("Anti-AFK") end, C.green)

    makeTipBanner(p, "คู่มือหน้า Farm & Kai-Tun (คลิกดูคำแนะนำ)", {
        "<b>• <font color=\"#FBCD74\">สายขี้เกียจ / ปั้นไก่ตัน:</font></b> กดเปิด <b>ไก่ตัน</b> ปุ่มเดียวจบ บอทจะไล่ตั้งแต่ Lv.1 → เคลมโค้ด 1.6M → ล่าพาส 3x+VIP → ฟาร์ม Gun Devil Abyss เอง",
        "<b>• <font color=\"#F266A5\">สายคุมเอง (Manual):</font></b> ปิดไก่ตัน แล้วเลือกโหมดที่ต้องการ + กดปุ่ม <b>OFF → ON</b> มุมขวาบน",
    }, C.pink)
end

-- ============================================================================
-- TAB 2: CODES & CLAIMS
-- ============================================================================
local codeBadgeRefs = {}
do
    local p = tabPages[2]
    local colL, colR = makeColumns(p)

    local gCodes = makeGroup(colL, "Level-Gated Codes (1.6M Gems)", C.green, "#")
    makeToggle(gCodes, "Auto Redeem Unlocked Codes", "กรอกโค้ดให้อัตโนมัติทันทีที่เลเวลถึงเกณฑ์",
        function() return cfg.AutoRedeemCodes end, function(v) cfg.AutoRedeemCodes = v; commitConfig("Auto Codes") end, C.green)

    for _, entry in ipairs(APL.CODES) do
        local row = new("Frame", {
            BackgroundColor3 = C.header,
            BorderSizePixel = 0,
            Size = UDim2.new(1, 0, 0, 28),
        }, gCodes)
        corner(row, 7)
        stroke(row, C.hairline)
        new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(9, 0),
            Size = UDim2.fromOffset(66, 28),
            Text = entry.code,
            TextColor3 = C.text,
            TextSize = 11,
            Font = BOLD,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, row)
        new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(76, 0),
            Size = UDim2.new(1, -148, 1, 0),
            Text = string.format("Lv.%d · 💎 %s · %d Cr", entry.minLevel, fmtShort(entry.gems), entry.crest),
            TextColor3 = C.muted,
            TextSize = 10,
            Font = FONT,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, row)
        local pillLbl = new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.new(1, -70, 0, 0),
            Size = UDim2.fromOffset(62, 28),
            Text = "CHECK",
            TextColor3 = C.dim,
            TextSize = 9,
            Font = BOLD,
            TextXAlignment = Enum.TextXAlignment.Right,
        }, row)
        codeBadgeRefs[entry.code] = { lbl = pillLbl, minLevel = entry.minLevel }
    end

    local gClaims = makeGroup(colR, "Auto Rewards & Gift Passes", C.cyan, "★")
    makeToggle(gClaims, "Auto Claim Missions, Milestones & Index", "กดรับเควส + Milestone + รางวัล Fighter Index (OWN 8/16/32/48/56/ALL) อัตโนมัติ",
        function() return cfg.AutoClaimAll end, function(v) cfg.AutoClaimAll = v; commitConfig("Auto Claim All") end, C.cyan)
    makeToggle(gClaims, "Auto Claim Daily Login", "กดรับรางวัลล็อกอินรายวันอัตโนมัติ",
        function() return cfg.AutoClaimDaily end, function(v) cfg.AutoClaimDaily = v; commitConfig("Auto Claim Daily") end, C.cyan)
    makeToggle(gClaims, "Auto Claim Offline Rewards", "กดรับของฟาร์มออฟไลน์อัตโนมัติ",
        function() return cfg.AutoClaimOffline end, function(v) cfg.AutoClaimOffline = v; commitConfig("Auto Claim Offline") end, C.cyan)
    makeToggle(gClaims, "Auto Claim Auction Mail", "ดูดเพชรคืน/รับของที่ประมูลได้จาก Mail (Lv.50+)",
        function() return cfg.AutoClaimAuctionMail end, function(v) cfg.AutoClaimAuctionMail = v; commitConfig("Auto Auction Mail") end, C.purple)
    makeToggle(gClaims, "Auto Redeem Gamepass Tokens", "ประมูลได้พาส (เช่น 3x Speed / VIP / 2x Drops) กดเปิดใช้ทันทีเฉพาะที่ยังไม่มี",
        function() return cfg.AutoRedeemGiftPasses end, function(v) cfg.AutoRedeemGiftPasses = v; commitConfig("Auto Redeem Passes") end, C.gold)
    makeToggle(gClaims, "Auto Use Unowned Secret Fighters", "กดใช้ตัว Secret ในกระเป๋า (เช่น Crimson Lioness / นัม / อิจิ / SK) เฉพาะตัวที่ยังไม่มี (ตัวซ้ำไม่แตะ เก็บไว้ขายได้!)",
        function() return cfg.AutoUseUnownedSecrets end, function(v) cfg.AutoUseUnownedSecrets = v; commitConfig("Auto Use Unowned Secrets") end, C.pink)

    local btnGrid = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 32) }, gClaims)
    local b1 = new("TextButton", {
        BackgroundColor3 = C.raised,
        BorderSizePixel = 0,
        Size = UDim2.new(0.5, -3, 1, 0),
        Text = "Claim All Now",
        TextColor3 = C.cyan,
        TextSize = 11,
        Font = BOLD,
        AutoButtonColor = false,
    }, btnGrid)
    corner(b1, 7)
    bindHover(b1, stroke(b1, C.cyan, 1, 0.45), C.raised, false)
    addConn(b1.MouseButton1Click, function()
        task.spawn(function()
            local n = APL.ClaimAllNow()
            showToast("Claim sweep done (" .. n .. " claimed)")
        end)
    end)
    local b2 = new("TextButton", {
        BackgroundColor3 = C.raised,
        BorderSizePixel = 0,
        Position = UDim2.new(0.5, 3, 0, 0),
        Size = UDim2.new(0.5, -3, 1, 0),
        Text = "Redeem Pass Tokens",
        TextColor3 = C.gold,
        TextSize = 11,
        Font = BOLD,
        AutoButtonColor = false,
    }, btnGrid)
    corner(b2, 7)
    bindHover(b2, stroke(b2, C.gold, 1, 0.45), C.raised, false)
    addConn(b2.MouseButton1Click, function()
        task.spawn(function()
            local n = APL.RedeemGiftPassesNow()
            showToast(n > 0 and ("Activated " .. n .. " pass token(s)!") or "No unowned pass tokens")
        end)
    end)

    makeTipBanner(p, "คู่มือหน้า Codes & Claims", {
        "<b>• <font color=\"#6EE2A8\">โค้ดรวม ~1,600,000 เพชร:</font></b> เปิด <b>Auto Redeem Unlocked Codes</b> ไว้ บอทจะทยอยกรอกให้เองทันทีเมื่อเวลถึง (Lv.15/30/40/50/55)",
        "<b>• <font color=\"#FBCD74\">พาสที่ช้อนจากตลาดประมูล:</font></b> เปิดทั้ง <b>Auction Mail</b> + <b>Auto Redeem Gamepass Tokens</b> เพื่อรับพาสจากเมลและกดเปิดใช้ทันที",
    }, C.green)
end

-- ============================================================================
-- TAB 3: BANNER SNIPER
-- ============================================================================
local bannerNowLbl
local eventBannerRows = {}
do
    local p = tabPages[3]
    local colL, colR = makeColumns(p)

    local gCtrl = makeGroup(colL, "Banner Controls", C.pink, "◈")
    bannerNowLbl = new("TextLabel", {
        BackgroundColor3 = C.header,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 28),
        Text = "Featured Now: Scanning...",
        TextColor3 = C.gold,
        TextSize = 11,
        Font = BOLD,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, gCtrl)
    corner(bannerNowLbl, 7)
    stroke(bannerNowLbl, C.gold, 1, 0.6)
    new("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9) }, bannerNowLbl)

    makeToggle(gCtrl, "Auto Free 10x Summon", "ถึงเวลากดสุ่มฟรี x10 เมื่อไหร่กดรับทันที ไม่เสียเพชร",
        function() return cfg.AutoFreeSummon end, function(v) cfg.AutoFreeSummon = v; commitConfig("Auto Free Summon") end, C.green)
    makeToggle(gCtrl, "Enable Banner Sniper", "เปิดสุ่มออโต้ตามตู้ที่เลือกด้านขวา (20m Standard หรือ Limited Event)",
        function() return cfg.AutoBannerSniper end, function(v) cfg.AutoBannerSniper = v; commitConfig("Banner Sniper") end, C.pink)
    makeSegmented(gCtrl, "Banner Target", {
        { value = "Standard", label = "Standard (20m)" },
        { value = "Event",    label = "Limited / Event" },
    }, function() return cfg.SniperBannerMode end, function(v) cfg.SniperBannerMode = v; commitConfig("Banner Mode: " .. v) end)
    makeSegmented(gCtrl, "Summon Luck Tier (Gold คุ้มหา Secret)", {
        { value = "normal",  label = "Normal (100)" },
        { value = "gold",    label = "Gold (1.5k)" },
        { value = "diamond", label = "Diamond (7.5k)" },
    }, function() return cfg.SniperTier end, function(v) cfg.SniperTier = v; commitConfig("Summon Tier: " .. v) end)
    makeSegmented(gCtrl, "Summon Batch Size", {
        { value = 1,  label = "1x" },
        { value = 10, label = "10x" },
        { value = 50, label = "50x" },
    }, function() return cfg.SniperBatch end, function(v) cfg.SniperBatch = v; commitConfig("Summon Batch: " .. tostring(v) .. "x") end)
    makeInputRow(gCtrl, "Keep Minimum Gems", "50000", function() return cfg.SniperKeepGems end, function(n)
        cfg.SniperKeepGems = math.max(0, math.floor(n))
        commitConfig("Keep Gems: " .. fmtShort(cfg.SniperKeepGems))
    end, true)
    makeToggle(gCtrl, "Stop Pulling Once Owned", "ได้ตัวที่ต้องการเข้ากระเป๋าแล้ว 1 ตัว หยุดยิงทันที",
        function() return cfg.SniperStopOwned end, function(v) cfg.SniperStopOwned = v; commitConfig("Stop Owned") end, C.purple)

    local gLim = makeGroup(colR, "Limited / Event Banners (ตู้ลิมิเต็ด)", C.gold, "★")
    new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 15),
        Text = "คลิกเลือกตู้ Limited ที่ต้องการสุ่ม (สลับเป็นโหมด Limited / Event อัตโนมัติ):",
        TextColor3 = C.muted,
        TextSize = 10,
        Font = FONT,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, gLim)

    local eventBanners = (type(APL.GetLiveEventBanners) == "function") and APL.GetLiveEventBanners() or {}
    if #eventBanners == 0 then
        table.insert(eventBanners, {
            id = "cloverrivals",
            name = "CLOVER RIVALS",
            live = true,
            leftSec = 0,
            featured = { { id = "antimagic", name = "Anti-Magic Swordsman" }, { id = "windspirit", name = "Wind Spirit Mage" } },
        })
    end
    for _, eb in ipairs(eventBanners) do
        local uNames = {}
        for _, fu in ipairs(eb.featured or {}) do
            table.insert(uNames, fu.name .. (fu.owned and " ✓" or ""))
        end
        local uText = (#uNames > 0) and table.concat(uNames, " · ") or eb.tag
        local b = new("TextButton", {
            BackgroundColor3 = C.raised,
            BorderSizePixel = 0,
            Size = UDim2.new(1, 0, 0, 38),
            Text = "",
            AutoButtonColor = false,
        }, gLim)
        corner(b, 7)
        local st = stroke(b, C.border)
        local gr = applyAccentGradient(b, false)
        local titleLbl = new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(10, 4),
            Size = UDim2.new(1, -96, 0, 15),
            Text = eb.name,
            TextColor3 = C.text,
            TextSize = 11,
            Font = BOLD,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = b.ZIndex + 2,
        }, b)
        local subLbl = new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(10, 20),
            Size = UDim2.new(1, -96, 0, 13),
            Text = uText,
            TextColor3 = C.muted,
            TextSize = 9,
            Font = FONT,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = b.ZIndex + 2,
        }, b)
        local badgeLbl = new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.new(1, -86, 0, 0),
            Size = UDim2.fromOffset(78, 38),
            Text = eb.live and "LIVE" or "ENDED",
            TextColor3 = eb.live and C.green or C.dim,
            TextSize = 9,
            Font = BOLD,
            TextXAlignment = Enum.TextXAlignment.Right,
            ZIndex = b.ZIndex + 2,
        }, b)

        local function paintEv()
            local sel = (cfg.SniperEventId == eb.id) and (cfg.SniperBannerMode == "Event")
            gr.Enabled = sel
            b.BackgroundColor3 = sel and Color3.new(1, 1, 1) or C.raised
            titleLbl.TextColor3 = sel and Color3.new(1, 1, 1) or (eb.live and C.gold or C.muted)
            subLbl.TextColor3 = sel and Color3.fromRGB(245, 240, 255) or C.muted
            st.Color = sel and C.pink or (eb.live and Color3.fromRGB(70, 58, 40) or C.border)
        end
        paintEv()
        table.insert(S.repainters, paintEv)
        table.insert(eventBannerRows, { id = eb.id, badge = badgeLbl, sub = subLbl })
        addConn(b.MouseButton1Click, function()
            cfg.SniperEventId = eb.id
            cfg.SniperBannerMode = "Event"
            commitConfig("Selected Limited Banner: " .. eb.name)
        end)
    end

    local gPool = makeGroup(colR, "Wanted Featured Mythics (20m Standard)", C.purple, "❖")
    new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 15),
        Text = "เลือกตัวที่ต้องการให้ Banner Sniper รอจับจากตู้ 20 นาที:",
        TextColor3 = C.muted,
        TextSize = 10,
        Font = FONT,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, gPool)
    local grid = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, gPool)
    new("UIGridLayout", { CellPadding = UDim2.fromOffset(5, 5), CellSize = UDim2.new(0.5, -3, 0, 28) }, grid)

    local poolItems = (type(APL.GetStandardFeaturedKeys) == "function") and APL.GetStandardFeaturedKeys() or {}
    if #poolItems == 0 then
        for _, key in ipairs({ "tempest", "flamemask", "knight", "overseer", "pride", "sorcerer", "herohunter", "shadow", "firefoot", "ashknight", "elias" }) do
            table.insert(poolItems, { id = key, label = APL.FEATURED_LABELS[key] or key })
        end
    end
    for _, item in ipairs(poolItems) do
        local key = item.id
        local b = new("TextButton", {
            BackgroundColor3 = C.raised,
            BorderSizePixel = 0,
            Text = "  " .. item.label,
            TextColor3 = C.muted,
            TextSize = 10,
            Font = FONT,
            TextXAlignment = Enum.TextXAlignment.Left,
            AutoButtonColor = false,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, grid)
        corner(b, 7)
        local st = stroke(b, C.border)
        local gr = applyAccentGradient(b, false)
        local function paint()
            local sel = type(cfg.SniperWanted) == "table" and cfg.SniperWanted[key] == true
            gr.Enabled = sel
            b.BackgroundColor3 = sel and Color3.new(1, 1, 1) or C.raised
            b.TextColor3 = sel and Color3.new(1, 1, 1) or C.muted
            b.Font = sel and BOLD or FONT
            st.Color = sel and C.pink or C.border
        end
        paint()
        table.insert(S.repainters, paint)
        addConn(b.MouseButton1Click, function()
            if type(cfg.SniperWanted) ~= "table" then cfg.SniperWanted = {} end
            cfg.SniperWanted[key] = not (cfg.SniperWanted[key] == true)
            paint()
            commitConfig("Updated Wanted Mythics")
        end)
    end

    makeTipBanner(p, "สูตรสุ่มหา Rimuru+Shizu & Secret", {
        "<b>• <font color=\"#F266A5\">ดัก Rimuru + Shizu:</font></b> ใช้ <b>Normal (100/ตัว)</b> เพื่อเก็บไว้ประมูลพาสก่อน",
        "<b>• <font color=\"#FBCD74\">ล่าตัวลับ (Secret / Divine):</font></b> ใช้ <b>Gold (1.5k/ตัว · Secret 1.5%)</b> ประหยัดเพชรกว่า Diamond (`7.5k · 5%`) ถึง 1.5 เท่าต่อ Secret และ 2 เท่าต่อ Divine!",
    }, C.pink)
end

-- ============================================================================
-- TAB 4: FOOD & TEAM
-- ============================================================================
local foodInfoLbl
do
    local p = tabPages[4]
    local colL, colR = makeColumns(p)

    local gFood = makeGroup(colL, "5-Hour Gem Food (Ramen)", C.green, "♨")
    foodInfoLbl = new("TextLabel", {
        BackgroundColor3 = C.header,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 34),
        Text = "Loading kitchen inventory...",
        TextColor3 = C.text,
        TextSize = 10,
        Font = FONT,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, gFood)
    corner(foodInfoLbl, 7)
    stroke(foodInfoLbl, C.hairline)
    new("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4), PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, foodInfoLbl)

    makeToggle(gFood, "Auto Cook & Maintain 5h Gem Buff", "ทำอาหาร + กินเติมบัฟ +Gems สะสมเต็ม 5 ชม. ตลอดเวลา",
        function() return cfg.AutoFoodBuff end, function(v) cfg.AutoFoodBuff = v; commitConfig("Auto Food Buff") end, C.green)
    makeSegmented(gFood, "Target Gem Food", {
        { value = "AutoGem", label = "Auto Best" },
        { value = "parfait", label = "Parfait +25%" },
        { value = "taiyaki", label = "Taiyaki +10%" },
    }, function() return cfg.FoodTarget end, function(v) cfg.FoodTarget = v; commitConfig("Food: " .. v) end)
    makeInputRow(gFood, "Refill Below (mins)", "240", function() return cfg.FoodRefillBelowMins end, function(n)
        cfg.FoodRefillBelowMins = math.clamp(math.floor(n), 15, 290)
        commitConfig("Food refill < " .. cfg.FoodRefillBelowMins .. "m")
    end, true)

    local gCrest = makeGroup(colL, "Auto Crest Reroll", C.pink, "✦")
    makeToggle(gCrest, "Enable Auto Crest Reroll", "สุ่มทีละรอบด้วย Crest:auto (หยุดเมื่อถึงระดับ / Token ครบ)",
        function() return cfg.AutoCrestReroll end, function(v) cfg.AutoCrestReroll = v; commitConfig(v and "Auto Crest ON" or "Auto Crest Stopped") end, C.pink)
    makeToggle(gCrest, "Match Crest to Unit Role (สุ่มตรงสาย)", "DPS → Drums · Support → Twin Dragon · Tank → Moonlight (ติด Secret หยุดทันที ไม่ทับของดีกว่า)",
        function() return cfg.CrestMatchRole ~= false end, function(v) cfg.CrestMatchRole = v; commitConfig("Crest Role-Match: " .. tostring(v)) end, C.gold)
    makeSegmented(gCrest, "Target Scope", {
        { value = "Team", label = "Team" },
        { value = "MythicPlus", label = "Mythic+" },
        { value = "Unit", label = "Single Unit" },
    }, function() return cfg.CrestTargetMode or "Team" end, function(v) cfg.CrestTargetMode = v; commitConfig("Crest Scope: " .. v) end)
    makeSegmented(gCrest, "Stop At Crest Rarity", {
        { value = 2, label = "Epic+" },
        { value = 3, label = "Leg+" },
        { value = 4, label = "Mythic+" },
        { value = 5, label = "Secret" },
    }, function() return tonumber(cfg.CrestMinRarity) or 3 end, function(v) cfg.CrestMinRarity = v; commitConfig("Crest Target Rarity: " .. tostring(v)) end)
    makeInputRow(gCrest, "Single Unit ID", "tempest", function() return cfg.CrestTargetUnit end, function(s)
        cfg.CrestTargetUnit = s; commitConfig("Crest Target Unit: " .. s)
    end, false)
    makeInputRow(gCrest, "Keep Crest Tokens Floor", "50", function() return cfg.CrestKeepTokens end, function(n)
        cfg.CrestKeepTokens = math.max(0, math.floor(n)); commitConfig("Crest Keep Tokens: " .. tostring(cfg.CrestKeepTokens))
    end, true)

    local gTeam = makeGroup(colR, "Team, Gear & Awakening", C.gold, "⚔")
    makeToggle(gTeam, "Auto Equip Best Team", "คัด 4 ตัวระดับสูงสุด + คู่ Rimuru/Shizu ลงทีมอัตโนมัติ",
        function() return cfg.AutoEquipBestTeam end, function(v) cfg.AutoEquipBestTeam = v; commitConfig("Auto Equip Best Team") end, C.gold)
    makeToggle(gTeam, "Auto Equip Best Gear (2 Slots)", "ใส่เกียร์ดีสุดให้ทีมหลัก 2 ช่องตามสาย (ไม่ใส่ซ้ำชิ้น)",
        function() return cfg.AutoEquipBestGear end, function(v) cfg.AutoEquipBestGear = v; commitConfig("Auto Equip Best Gear") end, C.cyan)
    makeToggle(gTeam, "Auto Salvage Trash Gear (กันกระเป๋าเต็ม)", "ย่อยเกียร์กาก (Common/Epic/Leg < เกรด S ที่ไม่ได้ใส่/ตีบวก) + เปิด Auto-Salvage กันของ Secret หายตอน 100/100",
        function() return cfg.AutoSalvageTrashGear end, function(v) cfg.AutoSalvageTrashGear = v; commitConfig("Auto Salvage Trash Gear") end, C.orange)

    local quickGrid = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 95) }, gTeam)
    new("UIGridLayout", { CellPadding = UDim2.fromOffset(5, 5), CellSize = UDim2.new(0.5, -3, 0, 28) }, quickGrid)
    local quickDefs = {
        { text = "จัดทีมเทพทันที",   col = C.green,  fn = function() local ok, msg = APL.EquipBestTeamNow(); showToast(ok and ("จัดทีม: " .. tostring(msg)) or tostring(msg)) end },
        { text = "ถอดทีมทั้งหมด",     col = C.red,    fn = function() local _, msg = APL.UnequipAllNow(); showToast(tostring(msg)) end },
        { text = "ใส่เกียร์ดีสุดทันที", col = C.cyan,   fn = function() local _, msg = APL.EquipBestGearNow(); showToast(tostring(msg)) end },
        { text = "ถอดเกียร์ทั้งหมด",    col = C.red,    fn = function() local _, msg = APL.UnequipAllGearNow(); showToast(tostring(msg)) end },
        { text = "ย่อยเกียร์กากทันที",  col = C.orange, fn = function() local _, msg = APL.SalvageTrashGearNow(); showToast(tostring(msg)) end },
        { text = "รับ Fighter Index",  col = C.gold,   fn = function() local n = APL.ClaimIndexNow(); showToast(n > 0 and ("Claimed " .. n .. " Fighter Index reward(s)!") or "No unclaimed Index rewards") end },
    }
    for _, q in ipairs(quickDefs) do
        local qb = new("TextButton", {
            BackgroundColor3 = C.raised,
            BorderSizePixel = 0,
            Text = q.text,
            TextColor3 = q.col,
            TextSize = 10,
            Font = BOLD,
            AutoButtonColor = false,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, quickGrid)
        corner(qb, 7)
        bindHover(qb, stroke(qb, q.col, 1, 0.5), C.raised, false)
        addConn(qb.MouseButton1Click, function() task.spawn(q.fn) end)
    end

    makeToggle(gTeam, "Auto Level Team (XP Scrolls)", "ใช้ใบ L → M → S อัพเวลตัวในทีมจนเต็ม 60/80 (ไม่เสียเพชร)",
        function() return cfg.AutoLevelTeam end, function(v) cfg.AutoLevelTeam = v; commitConfig("Auto Level Team") end, C.gold)
    makeToggle(gTeam, "Auto Awaken Lv.60 Heroes", "กดปลดลิมิต Lv.80 ทันทีเมื่อตัวในทีมถึง Lv.60",
        function() return cfg.AutoAwakenTeam end, function(v) cfg.AutoAwakenTeam = v; commitConfig("Auto Awaken") end, C.gold)
    makeToggle(gTeam, "Auto Craft Medal (650 Ore)", "ขาด Medal ตัวคราฟต์ได้จะใช้ 650 Ore คราฟต์ให้เอง",
        function() return cfg.AutoCraftAwakenMedals ~= false end, function(v) cfg.AutoCraftAwakenMedals = v; commitConfig("Auto Craft Medal") end, C.purple)
    makeToggle(gTeam, "Auto Upgrade Gear (+1 → +5)", "ตีบวกเกียร์ทีมหลักถึง +5 (หยุดเมื่อเพชรถึง Keep Floor)",
        function() return cfg.AutoUpgradeEquippedGear end, function(v) cfg.AutoUpgradeEquippedGear = v; commitConfig("Auto Gear +5") end, C.cyan)
    makeInputRow(gTeam, "Gear Keep Gems Floor", "100000", function() return cfg.GearUpgradeKeepGems end, function(n)
        cfg.GearUpgradeKeepGems = math.max(0, math.floor(n))
        commitConfig("Gear Keep Gems updated")
    end, true)

    makeTipBanner(p, "คู่มือหน้า Food & Team", {
        "<b>• <font color=\"#6EE2A8\">อาหาร +25% Gems:</font></b> เปิด <b>Auto Cook & Maintain 5h</b> ค้างไว้ตลอด (วัตถุดิบดรอปจาก Infinite)",
        "<b>• <font color=\"#FBCD74\">ช่วงออมเพชร 2–4M ซื้อพาส:</font></b> ปิด <b>Auto Awaken</b> กับ <b>Auto Upgrade Gear</b> ชั่วคราวหรือตั้ง Keep Floor สูงๆ",
    }, C.green)
end

-- ============================================================================
-- TAB 5: AUCTION HOUSE SNIPER (LV.50+)
-- ============================================================================
local ahResultsLbl
do
    local p = tabPages[5]
    local colL, colR = makeColumns(p)

    local gAh = makeGroup(colL, "Buy-Now & Auto-Bid Sniper (Lv.50+)", C.gold, "⚖")
    makeToggle(gAh, "Enable Auction Sniper", "สแกนตลาดประมูล (Lv.50+) เจอ Buy-Now หรือ Bid ที่คุ้มจะกดให้อัตโนมัติ",
        function() return cfg.AutoAuctionSniper end, function(v) cfg.AutoAuctionSniper = v; commitConfig("Auction Sniper") end, C.gold)
    makeToggle(gAh, "Auto-Bid (ประมูลแข่งอัตโนมัติ)", "ถ้าไม่มี Buy-Now ถูก จะบิดรายการใกล้หมดเวลาทีละ 1 รายการ (ไม่บิดซ้อน)",
        function() return cfg.AuctionAllowBid ~= false end, function(v) cfg.AuctionAllowBid = v; commitConfig("Auto-Bid") end, C.pink)
    makeToggle(gAh, "Dry-Run Mode (ซ้อมดูราคา · ไม่เสียเพชร)", "สแกนส่องราคาตลาดอย่างเดียว ไม่กดซื้อ/บิดจริง",
        function() return cfg.AuctionDryRun end, function(v) cfg.AuctionDryRun = v; commitConfig("Auction DryRun") end, C.cyan)
    local qBox = makeInputRow(gAh, "Search Query", "3x Speed", function() return cfg.AuctionQuery end, function(s)
        cfg.AuctionQuery = s; commitConfig("Auction Query: " .. s)
    end, false)
    local pBox = makeInputRow(gAh, "Max Price (Buy-Now / Bid)", "8000000", function() return cfg.AuctionMaxPrice end, function(n)
        cfg.AuctionMaxPrice = math.max(0, math.floor(n)); commitConfig("Max Price: " .. fmtShort(cfg.AuctionMaxPrice))
    end, true)
    makeInputRow(gAh, "Keep Minimum Gems", "100000", function() return cfg.AuctionKeepGems end, function(n)
        cfg.AuctionKeepGems = math.max(0, math.floor(n)); commitConfig("AH Keep Gems updated")
    end, true)
    makeInputRow(gAh, "Scan Interval (sec)", "8", function() return cfg.AuctionScanInterval end, function(n)
        cfg.AuctionScanInterval = math.clamp(math.floor(n), 5, 120); commitConfig("Scan every " .. cfg.AuctionScanInterval .. "s")
    end, true)

    local gPre = makeGroup(colR, "Quick Snipe Presets", C.purple, "◆")
    local grid = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, gPre)
    new("UIGridLayout", { CellPadding = UDim2.fromOffset(5, 5), CellSize = UDim2.new(0.5, -3, 0, 26) }, grid)
    for _, pre in ipairs(APL.AUCTION_PRESETS) do
        local b = new("TextButton", {
            BackgroundColor3 = C.raised,
            BorderSizePixel = 0,
            Text = pre.label,
            TextColor3 = C.text,
            TextSize = 10,
            Font = FONT,
            AutoButtonColor = false,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, grid)
        corner(b, 6)
        bindHover(b, stroke(b, C.border), C.raised, false)
        addConn(b.MouseButton1Click, function()
            cfg.AuctionQuery = pre.query
            cfg.AuctionMaxPrice = pre.defaultMax
            qBox.Text = pre.query
            pBox.Text = tostring(pre.defaultMax)
            commitConfig("Preset: " .. pre.query .. " <= " .. fmtShort(pre.defaultMax))
        end)
    end

    local gRes = makeGroup(colR, "Live Auction Scan Results", C.cyan, "●")
    ahResultsLbl = new("TextLabel", {
        BackgroundColor3 = C.header,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 92),
        Text = "Enable Auction Sniper (Lv.50+) to view live lowest Buy-Now prices...",
        TextColor3 = C.muted,
        TextSize = 10,
        Font = FONT,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
    }, gRes)
    corner(ahResultsLbl, 7)
    stroke(ahResultsLbl, C.hairline)
    new("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6), PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, ahResultsLbl)

    makeTipBanner(p, "คู่มือหน้า Auction Sniper", {
        "<b>• <font color=\"#FBCD74\">ลำดับซื้อพาส:</font></b> <b>1) 3x Speed</b> → <b>2) VIP (+25% Gems)</b> → <b>3) Skip Summon / Secret / Pet S</b>",
        "<b>• <font color=\"#6EE2A8\">รับของอัตโนมัติ:</font></b> ของที่ประมูลได้จะส่งเข้า Mail (ต้องเปิด <b>Auction Mail</b> + <b>Redeem Gamepass Tokens</b> ในแท็บ 2)",
    }, C.gold)
end

-- ============================================================================
-- TAB 6: SETTINGS & LOG
-- ============================================================================
local logLbl
do
    local p = tabPages[6]
    local colL, colR = makeColumns(p)

    local gWh = makeGroup(colL, "Discord Webhook Telemetry", C.purple, "◈")
    makeToggle(gWh, "Enable Discord Webhook", "เปิดส่งแจ้งเตือนของหายาก + ความคืบหน้า + รายงานเมื่อเสร็จครบเข้า Discord",
        function() return cfg.WebhookEnabled end, function(v) cfg.WebhookEnabled = v; commitConfig("Webhook toggled") end, C.purple)
    makeToggle(gWh, "Notify Rare Drops (ของหายากทันที)", "แจ้งเตือนทันทีเมื่อได้เกียร์ Limited/Secret/Divine, ตัว Secret/Divine, Pet Mythic+, Secret Crest หรือพาสใหม่",
        function() return cfg.WebhookNotifyRare ~= false end, function(v) cfg.WebhookNotifyRare = v; commitConfig("Webhook Rare: " .. tostring(v)) end, C.pink)
    makeToggle(gWh, "Notify Progress & All Done (แจ้งเมื่อเสร็จ)", "แจ้งทุกครั้งที่ผ่านเฟส/ปลดล็อก Milestone และแจ้งเตือนใหญ่ทันทีเมื่อไก่ตันเสร็จครบ 9/9!",
        function() return cfg.WebhookNotifyProgress ~= false end, function(v) cfg.WebhookNotifyProgress = v; commitConfig("Webhook Progress: " .. tostring(v)) end, C.green)
    makeToggle(gWh, "Notify Auction Won (เฉพาะตอนประมูลชนะ)", "แจ้งเตือนเฉพาะตอนบิดชนะหรือซื้อ Buy-Now สำเร็จเท่านั้น (ไม่ส่งสแปมตอนบิดสู้)",
        function() return cfg.WebhookNotifySnipe ~= false end, function(v) cfg.WebhookNotifySnipe = v; commitConfig("Webhook Auction Won: " .. tostring(v)) end, C.gold)
    makeInputRow(gWh, "Webhook URL", "https://discord.com/api/webhooks/...",
        function() return cfg.WebhookUrl end, function(s) cfg.WebhookUrl = s; commitConfig("Webhook URL saved") end, false)
    makeInputRow(gWh, "Ping Discord User ID (ว่าง=ไม่แท็ก / everyone)", "",
        function() return cfg.WebhookPingId or "" end, function(s) cfg.WebhookPingId = s; commitConfig("Webhook Ping saved") end, false)
    makeInputRow(gWh, "Report Interval (mins)", "30", function() return cfg.WebhookIntervalMins end, function(n)
        cfg.WebhookIntervalMins = math.clamp(math.floor(n), 5, 240); commitConfig("Webhook interval updated")
    end, true)
    makeActionBtn(gWh, "Send Progress & Rare Stock Report Now", C.green, function()
        task.spawn(function()
            local ok, code = APL.SendProgressReportNow()
            showToast(ok and "Progress report sent!" or ("Webhook error: " .. tostring(code)))
        end)
    end)
    makeActionBtn(gWh, "Send Test Webhook Now", C.purple, function()
        task.spawn(function()
            local snap = APL.GetSnapshot()
            local ok, code = APL.SendWebhook("BBP Center · Test Connected!",
                string.format("Player: **%s** · Lv.%d · 💎 %s · ⚔️ %s", LocalPlayer.Name, snap.level, fmtCommas(snap.gems), fmtShort(snap.power)),
                0xF266A5, nil, true)
            showToast(ok and "Webhook sent OK!" or ("Webhook error: " .. tostring(code)))
        end)
    end)

    local gUi = makeGroup(colL, "UI Scale & Profile", C.cyan, "⚙")
    makeSegmented(gUi, "Window Scale (Saved Automatically)", {
        { value = 70,  label = "70%" },
        { value = 85,  label = "85%" },
        { value = 100, label = "100%" },
        { value = 115, label = "115%" },
    }, function() return meta.UiScale end, function(v)
        meta.UiScale = v
        winScale.Scale = getUiScale()
        saveConfig()
        showToast("UI Scale: " .. v .. "%")
    end)
    makeActionBtn(gUi, "Save Config Now (" .. CONFIG_FILE .. ")", C.green, function()
        commitConfig("Config saved to " .. CONFIG_FILE)
    end)

    local gLog = makeGroup(colR, "Live Activity Log", C.muted, "●")
    logLbl = new("TextLabel", {
        BackgroundColor3 = C.header,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 232),
        Text = "Ready.",
        TextColor3 = C.muted,
        TextSize = 10,
        Font = Enum.Font.Code,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
    }, gLog)
    corner(logLbl, 8)
    stroke(logLbl, C.hairline)
    new("UIPadding", { PaddingTop = UDim.new(0, 7), PaddingBottom = UDim.new(0, 7), PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, logLbl)

    makeTipBanner(p, "คีย์ลัด & แถบ AI Brain", {
        "<b>• <font color=\"#9C68FA\">RightControl หรือปุ่ม —:</font></b> พับ/เปิดหน้าต่างเป็นเม็ดลอย BBP · Anime Pixel",
        "<b>• <font color=\"#7CD6EC\">แถบ AI Brain ด้านล่าง:</font></b> แถวบนบอกสิ่งที่กำลังทำ แถวล่างบอกคิวงานถัดไป (โค้ด/อาหาร/หน้าตู้/ประมูล)",
    }, C.purple)
end

-- ============================================================================
-- LIVE TELEMETRY & SIDEBAR BADGES REFRESH (2Hz)
-- ============================================================================
local KIND_STYLE = {
    kaitun  = { tag = "KAITUN", col = C.gold,   hex = "#FBCD74" },
    farm    = { tag = "FARM",   col = C.pink,   hex = "#F266A5" },
    code    = { tag = "CODE",   col = C.green,  hex = "#6EE2A8" },
    claim   = { tag = "CLAIM",  col = C.cyan,   hex = "#7CD6EC" },
    food    = { tag = "FOOD",   col = C.green,  hex = "#6EE2A8" },
    summon  = { tag = "ROLL",   col = C.purple, hex = "#9C68FA" },
    snipe   = { tag = "SNIPE",  col = C.gold,   hex = "#FBCD74" },
    upgrade = { tag = "UPG",    col = C.cyan,   hex = "#7CD6EC" },
    wait    = { tag = "WAIT",   col = C.gold,   hex = "#FBCD74" },
    idle    = { tag = "IDLE",   col = C.dim,    hex = "#9A9EB2" },
}

local function countBools(tbl, keys)
    local n = 0
    for _, k in ipairs(keys) do
        if tbl[k] == true then n += 1 end
    end
    return n
end

local function updateSidebarBadges()
    local counts = {
        [1] = (cfg.KaiTunMode and 1 or 0) + ((cfg.FarmMode and cfg.FarmMode ~= "Off") and 1 or 0) + countBools(cfg, { "AutoWorldBoss", "AutoBattleOn", "AutoMaxSpeed", "AntiAFK" }),
        [2] = countBools(cfg, { "AutoRedeemCodes", "AutoClaimAll", "AutoClaimDaily", "AutoClaimOffline", "AutoClaimAuctionMail", "AutoRedeemGiftPasses" }),
        [3] = countBools(cfg, { "AutoFreeSummon", "AutoBannerSniper" }),
        [4] = countBools(cfg, { "AutoFoodBuff", "AutoEquipBestTeam", "AutoEquipBestGear", "AutoLevelTeam", "AutoAwakenTeam", "AutoUpgradeEquippedGear", "AutoCrestReroll" }),
        [5] = countBools(cfg, { "AutoAuctionSniper" }),
        [6] = countBools(cfg, { "WebhookEnabled" }),
    }
    for i, ref in ipairs(S.tabRefs) do
        local c = counts[i] or 0
        ref.badge.Visible = c > 0
        ref.badge.Text = tostring(c)
        local activeTab = (S.currentTab == i)
        ref.badge.BackgroundColor3 = activeTab and C.pink or C.raised
        ref.badge.TextColor3 = activeTab and Color3.new(1, 1, 1) or C.pink
        ref.badgeStroke.Color = activeTab and C.pink or C.border
    end
end

refreshUI = function()
    if S.disposed then return end
    restoreUiCapability()
    local snap = APL.GetSnapshot()
    restoreUiCapability()
    syncMasterButton()
    updateSidebarBadges()

    hdrGems.Text = string.format("💎 %s  (+%s/hr)", fmtCommas(snap.gems), fmtShort(snap.gemsPerHour))
    hdrRate.Text = string.format("Lv.%d  ·  ⚔️ %s  ·  Wave %d", snap.level, fmtShort(snap.power), snap.wave)

    statGemsLbl.Text  = string.format("%s\n+%s / hr", fmtShort(snap.gems), fmtShort(snap.gemsPerHour))
    statPowerLbl.Text = string.format("Lv.%d\n⚔️ %s", snap.level, fmtShort(snap.power))
    if snap.food.active then
        statFoodLbl.Text = string.format("%s\n%dh %02dm left", snap.food.name, math.floor(snap.food.leftSec / 3600), math.floor((snap.food.leftSec % 3600) / 60))
    else
        statFoodLbl.Text = "None\n(No buff)"
    end
    statFeatLbl.Text = string.format("%s\n%dm %02ds left", snap.featured.name, math.floor(snap.featured.secondsLeft / 60), snap.featured.secondsLeft % 60)

    if bannerNowLbl then
        bannerNowLbl.Text = string.format("Live Now: %s  (%02d:%02d left)",
            snap.featured.label, math.floor(snap.featured.secondsLeft / 60), snap.featured.secondsLeft % 60)
    end
    if #eventBannerRows > 0 and S.currentTab == 3 and type(APL.GetLiveEventBanners) == "function" then
        local liveById = {}
        for _, eb in ipairs(APL.GetLiveEventBanners()) do
            liveById[eb.id] = eb
        end
        for _, row in ipairs(eventBannerRows) do
            local eb = liveById[row.id]
            if eb then
                if eb.live then
                    local hrs = math.floor((eb.leftSec or 0) / 3600)
                    local days = math.floor(hrs / 24)
                    local remH = hrs % 24
                    row.badge.Text = (days > 0) and string.format("LIVE %dd %dh", days, remH) or string.format("LIVE %dh", hrs)
                    row.badge.TextColor3 = C.green
                else
                    row.badge.Text = "ENDED"
                    row.badge.TextColor3 = C.dim
                end
                local uNames = {}
                for _, fu in ipairs(eb.featured or {}) do
                    table.insert(uNames, fu.name .. (fu.owned and " ✓" or ""))
                end
                if #uNames > 0 then
                    row.sub.Text = table.concat(uNames, " · ")
                end
            end
        end
    end
    if kaiTunStatusLbl and S.currentTab == 1 then
        if snap.kaiTunMode then
            local ms = snap.kaiTunMilestones or {}
            local function chk(done, txt)
                return done and ("<font color=\"#6EE2A8\">✓ " .. txt .. "</font>") or ("<font color=\"#9A9EB2\">○ " .. txt .. "</font>")
            end
            kaiTunStatusLbl.Text = string.format(
                "<b><font color=\"#FBCD74\">[Stage %d/5] %s</font></b>\n<font color=\"#F4F6FC\">กำลังทำ:</font> %s\n%s  ·  %s  ·  %s  ·  %s  ·  %s  ·  %s  ·  %s",
                tonumber(snap.kaiTunStage) or 1,
                escRich(snap.kaiTunStageName),
                escRich(snap.kaiTunDetail),
                chk(ms.lv15, "Lv.15"),
                chk(ms.lv55, "Lv.55 โค้ด"),
                chk(ms.has3x, "3x Speed"),
                chk(ms.hasVip, "VIP"),
                chk(ms.hasDrops, "2x Drops"),
                chk(ms.hasGemDuo, "Rimuru+Shizu"),
                chk(ms.abyssReady, "Abyss 200k+")
            )
        else
            kaiTunStatusLbl.Text = "<font color=\"#9A9EB2\">สถานะ: ปิดอยู่ — เปิดสวิตช์ <b>โหมดไก่ตัน</b> (หรือปุ่ม <b>ไก่ตัน</b> มุมขวาบน) เพื่อให้สคริปต์เดินระบบให้ทั้งหมด</font>"
        end
    end
    if foodInfoLbl then
        foodInfoLbl.Text = string.format(
            "Active: %s (%dh %02dm)   |   Taiyaki (+10%%): %d bag · %d cook   |   Parfait (+25%%): %d bag · %d cook",
            snap.food.name, math.floor(snap.food.leftSec / 3600), math.floor((snap.food.leftSec % 3600) / 60),
            snap.food.taiyakiHave, snap.food.taiyakiCook, snap.food.parfaitHave, snap.food.parfaitCook
        )
    end

    for codeStr, ref in pairs(codeBadgeRefs) do
        if snap.redeemedCodes[codeStr] then
            ref.lbl.Text = "✓ CLAIMED"
            ref.lbl.TextColor3 = C.green
        elseif snap.triedCodes[codeStr] then
            ref.lbl.Text = "USED"
            ref.lbl.TextColor3 = C.dim
        elseif snap.level >= ref.minLevel then
            ref.lbl.Text = "READY!"
            ref.lbl.TextColor3 = C.pink
        else
            ref.lbl.Text = "LV." .. tostring(ref.minLevel)
            ref.lbl.TextColor3 = C.muted
        end
    end

    if ahResultsLbl and S.currentTab == 5 then
        if snap.level < 50 then
            ahResultsLbl.Text = string.format("Auction House unlocks at Level 50 (Current: Lv.%d)", snap.level)
        elseif #snap.lastAuctionMatches == 0 then
            ahResultsLbl.Text = "No listings matched query '" .. tostring(cfg.AuctionQuery) .. "' yet..."
        else
            local lines = {}
            for i = 1, math.min(6, #snap.lastAuctionMatches) do
                local m = snap.lastAuctionMatches[i]
                local bidStr = (m.nextBid and m.nextBid > 0) and ("Bid " .. fmtShort(m.nextBid)) or ""
                local boStr = (m.bo and m.bo > 0) and (" · BN " .. fmtShort(m.bo)) or ""
                local topTag = m.top and " [YOU]" or ""
                local minsLeft = math.max(0, math.floor((tonumber(m.leftSec) or 0) / 60))
                table.insert(lines, string.format("#%d %s — %s%s (%dm)%s", i, m.name, bidStr, boStr, minsLeft, topTag))
            end
            ahResultsLbl.Text = table.concat(lines, "\n")
        end
    end

    if logLbl and S.currentTab == 6 then
        local out = {}
        for i = 1, math.min(12, #snap.logs) do table.insert(out, snap.logs[i]) end
        logLbl.Text = (#out > 0) and table.concat(out, "\n") or "No events yet."
    end

    local now = os.clock()
    if now >= (S.toastUntil or 0) then
        if snap.actionFlash then
            local metaSt = KIND_STYLE[snap.actionFlashKind or "farm"] or KIND_STYLE.farm
            setBrainChip(metaSt.tag, metaSt.col)
            footerThought.Text = "<font color=\"" .. metaSt.hex .. "\"><b>⚡</b></font> <font color=\"#F0F2F8\">" .. escRich(snap.actionFlash) .. "</font>"
        else
            local metaSt = KIND_STYLE[snap.thoughtKind or "idle"] or KIND_STYLE.idle
            setBrainChip(metaSt.tag, metaSt.col)
            footerThought.Text = "<font color=\"" .. metaSt.hex .. "\"><b>●</b></font> <font color=\"#F0F2F8\">" .. escRich(snap.thought) .. "</font>"
        end
    end
    footerQueue.Text = "<font color=\"#9A9EB2\">" .. escRich(snap.nextAction) .. "</font>"
    footerStatus.Text = snap.running and ("Wave " .. tostring(snap.wave)) or "Paused"
    footerStatus.TextColor3 = snap.running and C.green or C.muted

    if snap.running then
        S.pulseOn = not S.pulseOn
        brainDot.BackgroundTransparency = S.pulseOn and 0 or 0.45
    else
        brainDot.BackgroundTransparency = 0
    end
end

local bgThread = task.spawn(function()
    while not S.disposed do
        pcall(refreshUI)
        task.wait(0.5)
    end
end)

ENV._APL_UI_CLEANUP = function()
    S.disposed = true
    pcall(APL.Stop)
    pcall(task.cancel, bgThread)
    for _, c in ipairs(S.conns) do pcall(function() c:Disconnect() end) end
    S.conns = {}
    if root and root.Parent then pcall(function() root:Destroy() end) end
end

if meta.AutoStartEngine then
    APL.Start(cfg)
else
    APL.SetConfig(cfg)
end
refreshUI()
showToast("BBP Center APL Hub loaded!")

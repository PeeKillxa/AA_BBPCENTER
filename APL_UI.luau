--[[
    APL_UI.luau — BBP Center Dark Control Center for Anime Pixel Legends
    Standalone dark-neon interface (no external UI libraries).
    Integrates with APL_Engine.luau via getgenv()._APL_ENGINE.
    RightControl toggles visibility; UiScale & settings persist in BBP_APL_Config.json.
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

local CONFIG_FILE = "BBP_APL_Config.json"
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

-- Palette (matches BBP Center dark-neon)
local C = {
    base = Color3.fromRGB(11, 11, 17),
    card = Color3.fromRGB(19, 19, 29),
    header = Color3.fromRGB(14, 14, 22),
    raised = Color3.fromRGB(27, 27, 40),
    hover = Color3.fromRGB(36, 36, 52),
    border = Color3.fromRGB(38, 38, 56),
    pink = Color3.fromRGB(242, 102, 165),
    purple = Color3.fromRGB(156, 104, 250),
    cyan = Color3.fromRGB(124, 214, 236),
    green = Color3.fromRGB(110, 226, 168),
    gold = Color3.fromRGB(251, 205, 116),
    red = Color3.fromRGB(227, 90, 104),
    text = Color3.fromRGB(244, 246, 252),
    muted = Color3.fromRGB(178, 184, 204),
    dim = Color3.fromRGB(122, 128, 150),
}
local FONT = Enum.Font.GothamMedium
local BOLD = Enum.Font.GothamBold
local WIDTH, HEIGHT = 860, 548

local S = {
    disposed = false,
    visible = true,
    currentTab = 1,
    conns = {},
    toastUntil = 0,
    pulseOn = false,
    repainters = {},
    windowPos = nil,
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

local function tween(obj, props, dur)
    if not obj or not obj.Parent then return end
    pcall(function()
        TweenService:Create(obj, TweenInfo.new(dur or 0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), props):Play()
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
    BackgroundColor3 = C.purple,
    BorderSizePixel = 0,
    Position = UDim2.new(0.5, -72, 0, 12),
    Size = UDim2.fromOffset(144, 34),
    Text = "Open BBP APL",
    TextColor3 = Color3.new(1, 1, 1),
    TextSize = 12,
    Font = BOLD,
    AutoButtonColor = false,
    Visible = false,
}, root)
corner(pill, 10)
stroke(pill, C.pink, 1, 0.3)

-- Header
local header = new("Frame", {
    Name = "Header",
    BackgroundColor3 = C.header,
    BorderSizePixel = 0,
    Size = UDim2.new(1, 0, 0, 52),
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
new("UIGradient", {
    Color = ColorSequence.new(C.pink, C.purple),
    Rotation = 35,
}, mono)

new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(58, 7),
    Size = UDim2.fromOffset(220, 20),
    Text = "Anime Pixel Legends",
    TextColor3 = C.text,
    TextSize = 15,
    Font = BOLD,
    TextXAlignment = Enum.TextXAlignment.Left,
}, header)
new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(58, 28),
    Size = UDim2.fromOffset(220, 16),
    Text = "BBP Center · v1.0 Hub",
    TextColor3 = C.dim,
    TextSize = 10,
    Font = FONT,
    TextXAlignment = Enum.TextXAlignment.Left,
}, header)

local hdrGems = new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.new(1, -352, 0, 8),
    Size = UDim2.fromOffset(190, 18),
    Text = "💎 0",
    TextColor3 = C.cyan,
    TextSize = 12,
    Font = BOLD,
    TextXAlignment = Enum.TextXAlignment.Right,
}, header)
local hdrRate = new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.new(1, -352, 0, 26),
    Size = UDim2.fromOffset(190, 16),
    Text = "Lv.1 · ⚔️ 0",
    TextColor3 = C.muted,
    TextSize = 10,
    Font = FONT,
    TextXAlignment = Enum.TextXAlignment.Right,
}, header)

local hideBtn = new("TextButton", {
    BackgroundColor3 = C.raised,
    BorderSizePixel = 0,
    Position = UDim2.new(1, -40, 0, 11),
    Size = UDim2.fromOffset(28, 30),
    Text = "×",
    TextColor3 = C.muted,
    TextSize = 17,
    Font = BOLD,
    AutoButtonColor = false,
    ZIndex = 5,
}, header)
corner(hideBtn, 8)
stroke(hideBtn, C.border)

local masterBtn = new("TextButton", {
    BackgroundColor3 = C.raised,
    BorderSizePixel = 0,
    Position = UDim2.new(1, -82, 0, 11),
    Size = UDim2.fromOffset(36, 30),
    Text = "OFF",
    TextColor3 = C.muted,
    TextSize = 10,
    Font = BOLD,
    AutoButtonColor = false,
    ZIndex = 5,
}, header)
corner(masterBtn, 8)
local masterStroke = stroke(masterBtn, C.border)

local kaiTunHdrBtn = new("TextButton", {
    BackgroundColor3 = C.raised,
    BorderSizePixel = 0,
    Position = UDim2.new(1, -154, 0, 11),
    Size = UDim2.fromOffset(66, 30),
    Text = "ไก่ตัน",
    TextColor3 = C.muted,
    TextSize = 11,
    Font = BOLD,
    AutoButtonColor = false,
    ZIndex = 5,
}, header)
corner(kaiTunHdrBtn, 8)
local kaiTunHdrStroke = stroke(kaiTunHdrBtn, C.border)

-- Draggable header
do
    local dragging, dragStart, startPos
    addConn(header.InputBegan, function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = inp.Position
            startPos = main.Position
        end
    end)
    addConn(UserInputService.InputChanged, function(inp)
        if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
            local d = inp.Position - dragStart
            main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end)
    addConn(UserInputService.InputEnded, function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)
end

-- Sidebar + Content + 2-Row Live AI Brain Footer
local FOOTER_H = 44
local SIDE_W = 166

local sidebar = new("Frame", {
    Name = "Sidebar",
    BackgroundColor3 = C.header,
    BorderSizePixel = 0,
    Position = UDim2.fromOffset(0, 52),
    Size = UDim2.new(0, SIDE_W, 1, -(52 + FOOTER_H)),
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
    Position = UDim2.fromOffset(SIDE_W, 52),
    Size = UDim2.new(1, -SIDE_W, 1, -(52 + FOOTER_H)),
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
    BackgroundTransparency = 0.2,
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
    Position = UDim2.fromOffset(10, 5),
    Size = UDim2.fromOffset(64, 17),
}, footer)
corner(brainChip, 5)
local brainStroke = stroke(brainChip, C.border, 1, 0.35)
local brainDot = new("Frame", {
    BackgroundColor3 = C.dim,
    BorderSizePixel = 0,
    Position = UDim2.fromOffset(5, 5),
    Size = UDim2.fromOffset(6, 6),
}, brainChip)
corner(brainDot, 3)
local brainTag = new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(14, 0),
    Size = UDim2.new(1, -16, 1, 0),
    Text = "IDLE",
    TextColor3 = C.muted,
    TextSize = 9,
    Font = BOLD,
}, brainChip)

local footerThought = new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(80, 4),
    Size = UDim2.new(1, -216, 0, 18),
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
    Position = UDim2.new(1, -132, 0, 4),
    Size = UDim2.fromOffset(122, 18),
    Text = "Idle",
    TextColor3 = C.muted,
    TextSize = 11,
    Font = BOLD,
    TextXAlignment = Enum.TextXAlignment.Right,
}, footer)

local footerQueue = new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(12, 23),
    Size = UDim2.new(1, -140, 0, 17),
    Text = "<font color=\"#6A6E82\">All engines standby · Click ON to run</font>",
    TextColor3 = C.muted,
    TextSize = 11,
    Font = FONT,
    RichText = true,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
}, footer)

new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.new(1, -124, 0, 23),
    Size = UDim2.fromOffset(114, 17),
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

local function commitConfig(msg)
    APL.SetConfig(cfg)
    saveConfig()
    if type(repaintAll) == "function" then repaintAll() end
    if msg then showToast(msg) end
end

-- Visibility toggle (preserves getUiScale()!)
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
    masterBtn.Text = on and "ON" or "OFF"
    masterBtn.BackgroundColor3 = on and Color3.fromRGB(24, 52, 42) or C.raised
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

local refreshUI

addConn(kaiTunHdrBtn.MouseButton1Click, function()
    cfg.KaiTunMode = not (cfg.KaiTunMode == true)
    if cfg.KaiTunMode and not isEngineRunning() then
        APL.Start(cfg)
    end
    commitConfig(cfg.KaiTunMode and "เปิดโหมดไก่ตันแล้ว!" or "ปิดโหมดไก่ตัน")
    repaintAll()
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
-- COMPONENT BUILDERS
-- ============================================================================
local TAB_NAMES = {
    "Farm & Modes",
    "Codes & Claims",
    "Banner Sniper",
    "Food & Upgrades",
    "Auction Sniper",
    "Webhook & Config",
}
local tabBtns = {}
local tabPages = {}

local function selectTab(idx)
    S.currentTab = idx
    for i, b in ipairs(tabBtns) do
        local act = (i == idx)
        b.BackgroundColor3 = act and Color3.fromRGB(32, 24, 46) or Color3.new(0, 0, 0)
        b.BackgroundTransparency = act and 0 or 1
        b.TextColor3 = act and C.text or C.muted
    end
    for i, p in ipairs(tabPages) do
        p.Visible = (i == idx)
    end
end

for i, title in ipairs(TAB_NAMES) do
    local b = new("TextButton", {
        BackgroundColor3 = Color3.fromRGB(32, 24, 46),
        BackgroundTransparency = (i == 1) and 0 or 1,
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(8, 10 + (i - 1) * 38),
        Size = UDim2.new(1, -16, 0, 32),
        Text = "  " .. title,
        TextColor3 = (i == 1) and C.text or C.muted,
        TextSize = 12,
        Font = BOLD,
        TextXAlignment = Enum.TextXAlignment.Left,
        AutoButtonColor = false,
    }, sidebar)
    corner(b, 8)
    addConn(b.MouseButton1Click, function() selectTab(i) end)
    tabBtns[i] = b

    local scroll = new("ScrollingFrame", {
        Name = "Page_" .. i,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(10, 8),
        Size = UDim2.new(1, -20, 1, -16),
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = C.dim,
        CanvasSize = UDim2.fromOffset(0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        Visible = (i == 1),
    }, contentArea)
    new("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 8),
    }, scroll)
    tabPages[i] = scroll
end

local function makeCard(parent, title, accentCol, borderCol, borderTrans)
    local card = new("Frame", {
        BackgroundColor3 = C.card,
        BorderSizePixel = 0,
        Size = UDim2.new(1, -4, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, parent)
    corner(card, 10)
    stroke(card, borderCol or C.border, 1, borderTrans)
    new("UIPadding", {
        PaddingTop = UDim.new(0, 10),
        PaddingBottom = UDim.new(0, 10),
        PaddingLeft = UDim.new(0, 12),
        PaddingRight = UDim.new(0, 12),
    }, card)
    new("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 7),
    }, card)
    if title then
        new("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 18),
            Text = title,
            TextColor3 = accentCol or C.pink,
            TextSize = 12,
            Font = BOLD,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, card)
    end
    return card
end

local function addToggle(parent, labelText, subText, getFn, setFn)
    local row = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, parent)
    new("UISizeConstraint", { MinSize = Vector2.new(0, 32) }, row)
    local leftCol = new("TextButton", {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.new(1, -56, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        Text = "",
        AutoButtonColor = false,
    }, row)
    new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }, leftCol)
    new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 18),
        Text = labelText,
        TextColor3 = C.text,
        TextSize = 12,
        Font = BOLD,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, leftCol)
    if subText then
        new("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            Text = subText,
            TextColor3 = C.muted,
            TextSize = 11,
            Font = FONT,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, leftCol)
    end
    local track = new("TextButton", {
        BackgroundColor3 = C.raised,
        BorderSizePixel = 0,
        Position = UDim2.new(1, -44, 0.5, -11),
        Size = UDim2.fromOffset(44, 22),
        Text = "",
        AutoButtonColor = false,
        ZIndex = 5,
    }, row)
    corner(track, 11)
    local knob = new("Frame", {
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(3, 3),
        Size = UDim2.fromOffset(16, 16),
        ZIndex = 6,
    }, track)
    corner(knob, 8)

    local function paint()
        restoreUiCapability()
        local on = getFn() == true
        tween(track, { BackgroundColor3 = on and C.pink or C.raised }, 0.14)
        tween(knob, { Position = on and UDim2.fromOffset(25, 3) or UDim2.fromOffset(3, 3) }, 0.14)
    end
    paint()
    table.insert(S.repainters, paint)
    local lastClick = 0
    local function doToggle()
        local now = os.clock()
        if now - lastClick < 0.08 then return end
        lastClick = now
        setFn(not (getFn() == true))
        paint()
    end
    addConn(track.MouseButton1Click, doToggle)
    addConn(leftCol.MouseButton1Click, doToggle)
    return row
end

local function addTipBox(parent, titleText, lines, accentCol)
    local col = accentCol or C.cyan
    local card = new("Frame", {
        BackgroundColor3 = Color3.fromRGB(16, 21, 33),
        BorderSizePixel = 0,
        Size = UDim2.new(1, -4, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, parent)
    corner(card, 10)
    stroke(card, col, 1, 0.45)
    new("UIPadding", {
        PaddingTop = UDim.new(0, 9),
        PaddingBottom = UDim.new(0, 9),
        PaddingLeft = UDim.new(0, 12),
        PaddingRight = UDim.new(0, 12),
    }, card)
    new("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 5),
    }, card)

    local hdr = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 20),
    }, card)
    new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -78, 1, 0),
        Text = "💡 " .. tostring(titleText),
        TextColor3 = col,
        TextSize = 12,
        Font = BOLD,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, hdr)
    local foldBtn = new("TextButton", {
        BackgroundColor3 = C.raised,
        BorderSizePixel = 0,
        Position = UDim2.new(1, -72, 0, 1),
        Size = UDim2.fromOffset(72, 18),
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
    new("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 4),
    }, bodyWrap)

    for _, line in ipairs(lines or {}) do
        new("TextLabel", {
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            Text = line,
            TextColor3 = Color3.fromRGB(220, 226, 242),
            TextSize = 11,
            Font = FONT,
            RichText = true,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, bodyWrap)
    end

    local open = true
    addConn(foldBtn.MouseButton1Click, function()
        open = not open
        bodyWrap.Visible = open
        foldBtn.Text = open and "พับเก็บ ▲" or "ดู Tips ▼"
    end)
    return card
end

local function addChoiceRow(parent, labelText, options, getFn, setFn)
    local box = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, parent)
    new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 5) }, box)
    new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 16),
        Text = labelText,
        TextColor3 = C.muted,
        TextSize = 11,
        Font = BOLD,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, box)
    local wrap = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, box)
    new("UIGridLayout", {
        CellPadding = UDim2.fromOffset(6, 6),
        CellSize = UDim2.fromOffset(math.max(96, math.floor(620 / math.min(5, #options)) - 6), 28),
    }, wrap)

    local btns = {}
    local function paint()
        local cur = getFn()
        for _, item in ipairs(btns) do
            local sel = (item.val == cur)
            item.btn.BackgroundColor3 = sel and Color3.fromRGB(54, 28, 60) or C.raised
            item.btn.TextColor3 = sel and C.text or C.muted
            item.st.Color = sel and C.pink or C.border
            item.st.Thickness = sel and 1.2 or 1
        end
    end
    for _, opt in ipairs(options) do
        local val = type(opt) == "table" and opt.value or opt
        local txt = type(opt) == "table" and opt.label or tostring(opt)
        local b = new("TextButton", {
            BackgroundColor3 = C.raised,
            BorderSizePixel = 0,
            Text = txt,
            TextColor3 = C.muted,
            TextSize = 12,
            Font = FONT,
            AutoButtonColor = false,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, wrap)
        corner(b, 7)
        local st = stroke(b, C.border)
        table.insert(btns, { btn = b, st = st, val = val })
        addConn(b.MouseButton1Click, function()
            setFn(val)
            paint()
        end)
    end
    paint()
    table.insert(S.repainters, paint)
    return box
end

local function addInputRow(parent, labelText, placeholder, getFn, setFn, isNumber)
    local row = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 28),
    }, parent)
    new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(0.42, 0, 1, 0),
        Text = labelText,
        TextColor3 = C.text,
        TextSize = 12,
        Font = FONT,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)
    local tb = new("TextBox", {
        BackgroundColor3 = C.raised,
        BorderSizePixel = 0,
        Position = UDim2.new(0.44, 0, 0, 1),
        Size = UDim2.new(0.56, 0, 0, 26),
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
    stroke(tb, C.border)
    new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, tb)
    addConn(tb.FocusLost, function()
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

local function addActionButton(parent, text, col, onClick)
    local b = new("TextButton", {
        BackgroundColor3 = Color3.fromRGB(28, 24, 42),
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 30),
        Text = text,
        TextColor3 = col or C.text,
        TextSize = 12,
        Font = BOLD,
        AutoButtonColor = false,
    }, parent)
    corner(b, 8)
    stroke(b, col or C.purple, 1, 0.35)
    addConn(b.MouseButton1Click, onClick)
    return b
end

-- ============================================================================
-- TAB 1: FARM & DASHBOARD
-- ============================================================================
local statGemsLbl, statPowerLbl, statFoodLbl, statFeatLbl, kaiTunStatusLbl
do
    local p = tabPages[1]
    local grid = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -4, 0, 62),
    }, p)
    new("UIGridLayout", {
        CellPadding = UDim2.fromOffset(8, 8),
        CellSize = UDim2.new(0.25, -6, 0, 60),
    }, grid)

    local function makeStatTile(title, col)
        local f = new("Frame", { BackgroundColor3 = C.card, BorderSizePixel = 0 }, grid)
        corner(f, 9)
        stroke(f, C.border)
        new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(10, 7),
            Size = UDim2.new(1, -20, 0, 14),
            Text = title,
            TextColor3 = C.dim,
            TextSize = 10,
            Font = BOLD,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, f)
        local val = new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(10, 24),
            Size = UDim2.new(1, -20, 0, 28),
            Text = "—",
            TextColor3 = col,
            TextSize = 12,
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

    local cKai = makeCard(p, "🤖 โหมดไก่ตัน (AUTO KAI-TUN · เล่นเองจาก Lv.1 → เลทเกม)", C.gold, C.gold, 0.5)
    addToggle(cKai, "เปิดโหมดไก่ตัน (Zero-Config Auto Everything)", "แค่เปิดปุ่มนี้ปุ่มเดียว บอทจัดการให้เองทั้งหมด: ดันเวล→รับโค้ด 1.6M→ทำอาหาร 5h→ล่า 3x+VIP→ดัก Rimuru/Shizu→ฟาร์ม Abyss บอสปืน→ล่า Secret/Pet (ตั้งค่าด้านล่างไม่ต้องปรับก็ได้)",
        function() return cfg.KaiTunMode end, function(v)
            cfg.KaiTunMode = v
            if v and not isEngineRunning() then
                APL.Start(cfg)
            end
            commitConfig(v and "เปิดโหมดไก่ตันแล้ว!" or "ปิดโหมดไก่ตัน (ใช้ค่าที่ตั้งเอง)")
            syncMasterButton()
            if type(refreshUI) == "function" then task.spawn(function() pcall(refreshUI) end) end
        end)
    addToggle(cKai, "ให้ไก่ตันช้อนซื้อของตลาดประมูลอัตโนมัติ (Lv.50+)", "เปิดไว้จะใช้เพชรที่ฟาร์มได้สไนป์ 3x Speed → VIP → Skip Summon → Secret/Pet เอง (ปิดไว้ถ้าอยากดองเพชรอย่างเดียว)",
        function() return cfg.KaiTunAutoBuyAuction end, function(v) cfg.KaiTunAutoBuyAuction = v; commitConfig("Kai-Tun Auction Buy: " .. tostring(v)) end)

    kaiTunStatusLbl = new("TextLabel", {
        BackgroundColor3 = C.raised,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        Text = "สถานะ: ปิดอยู่ — กดเปิดสวิตช์ข้างบน (หรือปุ่ม 'ไก่ตัน' มุมขวาบน) เพื่อให้สคริปต์เล่นให้ทั้งหมด",
        TextColor3 = C.text,
        TextSize = 11,
        Font = FONT,
        RichText = true,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, cKai)
    corner(kaiTunStatusLbl, 7)
    new("UIPadding", { PaddingTop = UDim.new(0, 7), PaddingBottom = UDim.new(0, 7), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, kaiTunStatusLbl)

    addTipBox(p, "คู่มือหน้า Farm & Modes (อยากฟาร์มแบบไหน เปิด-ปิดอะไรดี?)", {
        "<b>• <font color=\"#FBCD74\">ขี้เกียจตั้งค่า / ปั้นไอดีไก่ตันจาก 0 ยันเลทเกม:</font></b> กดเปิด <b>โหมดไก่ตัน</b> ปุ่มเดียวจบ! สคริปต์จะเดินครบทั้ง 5 เฟส (ต้นเกมดัน Story/Infinite → ปั๊ม Lv.55 รับโค้ด 1.6M → ซื้อ 3x & VIP → ดัก Rimuru/Shizu → ฟาร์ม Abyss Gun Devil + ล่า Secret/Pet) โดยไม่ทับค่าที่คุณตั้งไว้เองตอนปิด",
        "<b>• <font color=\"#F266A5\">อยากคุมเอง (เปิดแบบ Manual):</font></b> ปิดโหมดไก่ตัน แล้วเลือก <b>Smart Lv→Raid</b> (เวลถึงเป้าค่อยย้ายไป Raid) / <b>Auto Raid</b> (Gun Devil = เพชรคุ้มสุด) / <b>Auto Story</b> / <b>Infinite</b> แล้วกดปุ่ม <b>OFF → ON</b> มุมขวาบน (เปิด <b>Auto Equip Best Team</b> ด้านล่างด้วยถ้าอยากให้ใส่ตัว 6★ ออโต้)",
        "<b>• <font color=\"#7CD6EC\">QoL ที่ควรเปิดเสมอ:</font></b> <b>Auto Battle + Max Speed + Anti-AFK</b> (ระบบไก่ตันจะบังคับเปิด 3 ตัวนี้ให้เองอัตโนมัติ)",
    }, C.pink)

    local cMode = makeCard(p, "SMART FARM & AUTO MODE", C.pink)
    addChoiceRow(cMode, "Active Farm Mode", {
        { value = "Off",      label = "Off" },
        { value = "Smart",    label = "Smart Lv→Raid" },
        { value = "Raid",     label = "Auto Raid" },
        { value = "Story",    label = "Auto Story" },
        { value = "Infinite", label = "Infinite" },
    }, function() return cfg.FarmMode end, function(v) cfg.FarmMode = v; commitConfig("Farm Mode: " .. v) end)

    addInputRow(cMode, "Smart Mode Target Level", "55", function() return cfg.SmartTargetLevel end, function(n)
        cfg.SmartTargetLevel = math.clamp(math.floor(n), 1, 200)
        commitConfig("Smart target Lv." .. cfg.SmartTargetLevel)
    end, true)

    local cRaid = makeCard(p, "RAID BOSS CONFIGURATION (GEM FARM)", C.purple)
    local bossOpts = {}
    for _, b in ipairs(APL.RAID_BOSS_LIST) do
        table.insert(bossOpts, { value = b.key, label = b.name:match("^[^(]+"):gsub("%s+$", "") })
    end
    addChoiceRow(cRaid, "Target Raid Boss (Gun Devil = best gem farm)", bossOpts,
        function() return cfg.RaidBoss end, function(v) cfg.RaidBoss = v; commitConfig("Raid Boss: " .. v) end)
    addChoiceRow(cRaid, "Raid Difficulty (Auto picks by Team Power)", { "Auto", "Normal", "Nightmare", "Abyss" },
        function() return cfg.RaidDiff end, function(v) cfg.RaidDiff = v; commitConfig("Raid Diff: " .. v) end)

    local cQol = makeCard(p, "STORY & BATTLE QOL", C.cyan)
    addChoiceRow(cQol, "Story Difficulty (ความยากเมื่อใช้โหมด Auto Story)", { "Normal", "Hard", "Nightmare", "Abyss" },
        function() return cfg.StoryDiff end, function(v) cfg.StoryDiff = v; commitConfig("Story Diff: " .. v) end)
    addToggle(cQol, "Auto Equip Best Team (ใส่ทีมตัว 6★/เมต้าอัตโนมัติ)", "ดึงตัวระดับสูงสุด (6★/Mythic/Secret + คู่หู Rimuru+Shizu) ลงทีมให้อัตโนมัติเมื่อเปิดใช้ (ไก่ตันเปิดให้อัตโนมัติอยู่แล้ว)",
        function() return cfg.AutoEquipBestTeam end, function(v) cfg.AutoEquipBestTeam = v; commitConfig("Auto Equip Best Team: " .. tostring(v)) end)
    addToggle(cQol, "Auto World Boss", "เวิลด์บอสโผล่เมื่อไหร่จะกดเข้าตีให้เองทันที (ควรเปิดถ้าพลังทีมพอไหว)",
        function() return cfg.AutoWorldBoss end, function(v) cfg.AutoWorldBoss = v; commitConfig("Auto World Boss") end)
    addToggle(cQol, "Auto Battle Ultimates & Items", "เปิดออโต้กดอัลติตัวละครและกดสกิลเกียร์ในเกมตลอดเวลา (แนะนำเปิดตลอด)",
        function() return cfg.AutoBattleOn end, function(v) cfg.AutoBattleOn = v; commitConfig("Auto Battle") end)
    addToggle(cQol, "Auto Max Speed (2x / 3x)", "ล็อกความเร็วการต่อสู้สูงสุดที่มี (3x ถ้ามีพาส / 2x ถ้าฟรี) — แนะนำเปิดตลอด",
        function() return cfg.AutoMaxSpeed end, function(v) cfg.AutoMaxSpeed = v; commitConfig("Auto Max Speed") end)
    addToggle(cQol, "Anti-AFK Protection", "กัน Roblox เตะหลุดเมื่อปล่อยบอทเกิน 20 นาที — แนะนำเปิดตลอด",
        function() return cfg.AntiAFK end, function(v) cfg.AntiAFK = v; commitConfig("Anti-AFK") end)
end

-- ============================================================================
-- TAB 2: CODES & CLAIMS
-- ============================================================================
local codeBadgeRefs = {}
do
    local p = tabPages[2]
    addTipBox(p, "คู่มือหน้า Codes & Claims (ทำยังไงถึงได้เพชรครบ?)", {
        "<b>• <font color=\"#6EE2A8\">โค้ดทั้ง 7 อันรวมเพชร 1.6 ล้าน + Ore 350k + Crest 4,050:</font></b> เกมล็อกเลเวลไว้ที่ 15, 30, 40, 50, 55 — ให้เปิด <b>Auto Redeem Codes</b> ไว้ แล้วไปเปิด <b>Smart Lv→Raid (55)</b> บอทจะเก็บเวลและกดโค้ดให้ครบเองโดยไม่พลาด!",
        "<b>• <font color=\"#7CD6EC\">ความหมายสถานะขวาสุด:</font></b> <b>READY!</b> = กดได้ทันที · <b>LV.50</b> = รอเวลถึง · <b>✓ CLAIMED</b> = เพิ่งเคลมสำเร็จ · <b>USED</b> = เคยใช้แล้วหรือโค้ดหมดอายุ",
        "<b>• <font color=\"#FBCD74\">ติ๊กทุกตัวใน AUTO REWARDS ค้างไว้ได้เลย:</font></b> ไม่มีข้อเสีย ช่วยดูดของรางวัลและดูดเพชรคืนจาก Mail ตอนบิดประมูลแพ้ด้วย",
    }, C.green)
    local c1 = makeCard(p, "AUTO LEVEL-GATED CODES (1,600,000 GEMS TOTAL)", C.green)
    addToggle(c1, "Auto Redeem Codes on Level Unlock", "ตรวจเลเวลตลอดเวลา พออัพถึง Lv.15/30/40/50/55 จะกรอกโค้ดรับเพชรให้อัตโนมัติทันที",
        function() return cfg.AutoRedeemCodes end, function(v) cfg.AutoRedeemCodes = v; commitConfig("Auto Codes") end)
    addActionButton(c1, "Redeem All Unlocked Codes Now", C.green, function()
        task.spawn(function()
            local snap = APL.GetSnapshot()
            local redeemed = 0
            for _, entry in ipairs(APL.CODES) do
                if snap.level >= entry.minLevel and not snap.redeemedCodes[entry.code] then
                    local ok = APL.RedeemCodeNow(entry.code)
                    if ok then redeemed += 1 end
                    task.wait(0.45)
                end
            end
            showToast("Code sweep done (" .. redeemed .. " newly claimed)")
        end)
    end)

    for _, entry in ipairs(APL.CODES) do
        local row = new("Frame", {
            BackgroundColor3 = C.raised,
            BorderSizePixel = 0,
            Size = UDim2.new(1, 0, 0, 30),
        }, c1)
        corner(row, 7)
        new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(10, 0),
            Size = UDim2.fromOffset(92, 30),
            Text = entry.code,
            TextColor3 = C.text,
            TextSize = 12,
            Font = BOLD,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, row)
        new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(104, 0),
            Size = UDim2.new(1, -210, 1, 0),
            Text = string.format("Lv.%d+  ·  💎 %s  ·  Ore %s  ·  Crest %d",
                entry.minLevel, fmtShort(entry.gems), fmtShort(entry.ore), entry.crest),
            TextColor3 = C.muted,
            TextSize = 11,
            Font = FONT,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, row)
        local pillLbl = new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.new(1, -96, 0, 0),
            Size = UDim2.fromOffset(86, 30),
            Text = "CHECK",
            TextColor3 = C.dim,
            TextSize = 10,
            Font = BOLD,
            TextXAlignment = Enum.TextXAlignment.Right,
        }, row)
        codeBadgeRefs[entry.code] = { lbl = pillLbl, minLevel = entry.minLevel }
    end

    local c2 = makeCard(p, "AUTO REWARDS & CLAIMS", C.cyan)
    addToggle(c2, "Auto Claim Missions & Milestones", "กดรับเควส + รางวัล Milestone ให้อัตโนมัติทุก ~45 วินาที (แนะนำเปิดตลอด)",
        function() return cfg.AutoClaimAll end, function(v) cfg.AutoClaimAll = v; commitConfig("Auto Claim All") end)
    addToggle(c2, "Auto Claim Daily Login", "กดรับของล็อกอินรายวันอัตโนมัติ (แนะนำเปิดตลอด)",
        function() return cfg.AutoClaimDaily end, function(v) cfg.AutoClaimDaily = v; commitConfig("Auto Claim Daily") end)
    addToggle(c2, "Auto Claim Offline Rewards", "กดรับของฟาร์มออฟไลน์อัตโนมัติ (แนะนำเปิดตลอด)",
        function() return cfg.AutoClaimOffline end, function(v) cfg.AutoClaimOffline = v; commitConfig("Auto Claim Offline") end)
    addToggle(c2, "Auto Claim Auction Mail", "ดูดเพชรคืน/รับของที่ประมูลได้จาก Mail อัตโนมัติ (ปลด Lv.50 · แนะนำเปิดตลอด!)",
        function() return cfg.AutoClaimAuctionMail end, function(v) cfg.AutoClaimAuctionMail = v; commitConfig("Auto Auction Mail") end)
    addToggle(c2, "Auto Redeem Gamepass Tokens (กดใช้พาสจากตลาด/ของขวัญอัตโนมัติ)", "เมื่อประมูลได้พาส (เช่น 3x Speed / VIP / AutoSkip) หรือได้รับ Token จะกดเปิดใช้ให้อัตโนมัติเฉพาะพาสที่ยังไม่มี",
        function() return cfg.AutoRedeemGiftPasses end, function(v) cfg.AutoRedeemGiftPasses = v; commitConfig("Auto Redeem Passes") end)
    addActionButton(c2, "Claim All Rewards Now", C.cyan, function()
        task.spawn(function()
            local n = APL.ClaimAllNow()
            showToast("Claim sweep done (" .. n .. " claimed)")
        end)
    end)
    addActionButton(c2, "Redeem Gamepass Tokens Now", C.gold, function()
        task.spawn(function()
            local n = APL.RedeemGiftPassesNow()
            showToast(n > 0 and ("Activated " .. n .. " gamepass token(s)!") or "No unowned gamepass tokens to redeem")
        end)
    end)
end

-- ============================================================================
-- TAB 3: 20-MIN BANNER SNIPER
-- ============================================================================
local bannerNowLbl
do
    local p = tabPages[3]
    addTipBox(p, "คู่มือหน้า Banner Sniper (สุ่มหาตัวฟาร์มเพชร & สายประหยัด)", {
        "<b>• <font color=\"#F266A5\">สูตรดักตัวฟาร์มเพชร Gun Devil (คอมโบ Rimuru + Shizu):</font></b> เปิด <b>Banner Sniper</b> · เลือก <b>Standard</b> · ติ๊ก <b>Tempest Slime (Rimuru)</b> + <b>Masked Flame Swordswoman (Shizu)</b> · เปิด <b>Stop Pulling Once Owned</b> · ใช้โหมด <b>Normal (100/ตัว)</b> คุ้มสุด (ถ้าเวลาตู้ 20 นาทีใกล้หมดแล้วยังไม่ออกค่อยเปลี่ยนเป็น Gold/Diamond)",
        "<b>• <font color=\"#FBCD74\">เทคนิคสุ่มหาตัวลับ (Secret / Divine):</font></b> แนะนำ <b>Gold (1.5k/ตัว · Secret 1.5%)</b> คุ้มกว่า Diamond 5 เท่าในราคาเท่ากัน (ประหยัดกว่า Diamond 1.5 เท่าต่อ Secret และ 2 เท่าต่อ Divine)!",
        "<b>• <font color=\"#FBCD74\">ข้อควรระวัง (อย่าเปิดทิ้งมั่ว!):</font></b> ถ้าคุณกำลัง <b>เก็บเพชร 2–3 ล้านไปซื้อ 3x Speed / VIP ในลานประมูล</b> ให้ <b>ปิด Enable Banner Sniper</b> ไปก่อน ไม่งั้นเพชรจะถูกเอาไปสุ่มหมด",
        "<b>• <font color=\"#6EE2A8\">Auto Free 10x Summon:</font></b> เปิดทิ้งไว้ได้ตลอดเลย ไม่เสียเพชร",
    }, C.pink)
    local cTop = makeCard(p, "LIVE 20-MINUTE STANDARD ROTATION", C.pink)
    bannerNowLbl = new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 24),
        Text = "Featured Now: Scanning...",
        TextColor3 = C.gold,
        TextSize = 13,
        Font = BOLD,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, cTop)

    addToggle(cTop, "Auto Free 10x Summon", "ถึงเวลากดสุ่มฟรี x10 เมื่อไหร่ กดรับให้ทันทีโดยไม่เสียเพชร (แนะนำเปิดตลอด)",
        function() return cfg.AutoFreeSummon end, function(v) cfg.AutoFreeSummon = v; commitConfig("Auto Free Summon") end)
    addToggle(cTop, "Enable Banner Sniper", "เฝ้าตู้ 20 นาที — ยิงเพชรสุ่มเฉพาะตอนตัวที่ติ๊กข้างล่างเข้าหน้าตู้เท่านั้น! (ถ้ากำลังเก็บเพชรประมูล 3x ให้ปิดไว้ก่อน)",
        function() return cfg.AutoBannerSniper end, function(v) cfg.AutoBannerSniper = v; commitConfig("Banner Sniper") end)
    addChoiceRow(cTop, "Banner Target (Standard = ตู้หมุนทุก 20 นาที | Event = ตู้กิจกรรม)", { "Standard", "Event" },
        function() return cfg.SniperBannerMode end, function(v) cfg.SniperBannerMode = v; commitConfig("Banner Mode: " .. v) end)
    addChoiceRow(cTop, "Summon Luck Tier (Gold = คุ้มสุดสำหรับล่า Secret · Diamond = เร่ง Pity/เรตสูงสุด)", {
        { value = "normal",  label = "Normal (100/ตัว)" },
        { value = "gold",    label = "Gold (1.5k/ตัว · คุ้มหา Secret)" },
        { value = "diamond", label = "Diamond (7.5k/ตัว)" },
    }, function() return cfg.SniperTier end, function(v) cfg.SniperTier = v; commitConfig("Summon Tier: " .. v) end)
    addChoiceRow(cTop, "Summon Batch Size (จำนวนสุ่มต่อรอบ)", {
        { value = 1,  label = "1x" },
        { value = 10, label = "10x" },
        { value = 50, label = "50x" },
    }, function() return cfg.SniperBatch end, function(v) cfg.SniperBatch = v; commitConfig("Summon Batch: " .. tostring(v) .. "x") end)
    addInputRow(cTop, "Keep Minimum Gems (กันเพชรหมด)", "50000", function() return cfg.SniperKeepGems end, function(n)
        cfg.SniperKeepGems = math.max(0, math.floor(n))
        commitConfig("Keep Gems: " .. fmtShort(cfg.SniperKeepGems))
    end, true)
    addToggle(cTop, "Stop Pulling Once Owned", "หยุดยิงทันทีเมื่อได้ตัวนั้นเข้ากระเป๋าแล้ว 1 ตัว ไม่เปลืองเพชรสุ่มซ้ำ",
        function() return cfg.SniperStopOwned end, function(v) cfg.SniperStopOwned = v; commitConfig("Stop Owned") end)

    local cPool = makeCard(p, "WANTED FEATURED MYTHICS (STANDARD 20-MIN POOL)", C.purple)
    local grid = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, cPool)
    new("UIGridLayout", {
        CellPadding = UDim2.fromOffset(6, 6),
        CellSize = UDim2.new(0.5, -4, 0, 28),
    }, grid)

    local orderedKeys = { "tempest", "flamemask", "knight", "overseer", "pride", "sorcerer", "herohunter", "shadow", "firefoot", "ashknight", "elias" }
    for _, key in ipairs(orderedKeys) do
        local b = new("TextButton", {
            BackgroundColor3 = C.raised,
            BorderSizePixel = 0,
            Text = "  " .. (APL.FEATURED_LABELS[key] or key),
            TextColor3 = C.muted,
            TextSize = 11,
            Font = FONT,
            TextXAlignment = Enum.TextXAlignment.Left,
            AutoButtonColor = false,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, grid)
        corner(b, 7)
        local st = stroke(b, C.border)
        local function paint()
            local sel = type(cfg.SniperWanted) == "table" and cfg.SniperWanted[key] == true
            b.BackgroundColor3 = sel and Color3.fromRGB(54, 28, 60) or C.raised
            b.TextColor3 = sel and C.text or C.muted
            st.Color = sel and C.pink or C.border
            st.Thickness = sel and 1.2 or 1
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
end

-- ============================================================================
-- TAB 4: FOOD (5H BUFF) & UPGRADES
-- ============================================================================
local foodInfoLbl
do
    local p = tabPages[4]
    addTipBox(p, "คู่มือหน้า Food & Upgrades (เพิ่มเพชร +25% & ปั้นทีม)", {
        "<b>• <font color=\"#6EE2A8\">เปิด Auto Food Buff ตลอดเวลา:</font></b> กินอาหาร 1 ชิ้นได้บัฟ 1 ชม. กินซ้ำสะสมได้ถึง <b>5 ชั่วโมงเต็ม</b> — เลือก <b>Auto Best</b> + ตั้ง Refill ที่ <b>240 นาที</b> เพื่อไม่ให้บัฟเพชรขาดตอน AFK (วัตถุดิบหาได้จากโหมด Infinite)",
        "<b>• <font color=\"#FBCD74\">ช่วงปั้นตัวแรกเริ่ม / ตีมอนไม่เข้า:</font></b> เปิด <b>Auto Level Team</b> (ฟรี ใช้แต่ Scroll) + ถ้ามีเพชรเหลือเปิด <b>Auto Awaken</b> & <b>Auto Upgrade Gear (+1→+5)</b> ช่วยดัน Team Power ขึ้นไต่ Raid ระดับสูงไวมาก",
        "<b>• <font color=\"#E35A68\">ช่วงเก็บเงินก้อน (2–4M เพชร) ประมูลของ:</font></b> แนะนำ <b>ปิด Auto Awaken</b> และ <b>Auto Upgrade Gear</b> ชั่วคราว หรือตั้ง <b>Keep Gems Floor</b> สูงๆ",
    }, C.green)
    local cFood = makeCard(p, "AUTO COOKING & 5-HOUR GEM FOOD MAINTAINER", C.green)
    foodInfoLbl = new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 34),
        Text = "Loading kitchen inventory...",
        TextColor3 = C.text,
        TextSize = 11,
        Font = FONT,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, cFood)
    addToggle(cFood, "Auto Cook & Maintain 5h Gem Food Buff", "เช็ควัตถุดิบ→ทำอาหาร→กินเติมบัฟ +Gems ให้เต็ม 5 ชม. ตลอดเวลาปล่อยบอท (แนะนำเปิดตลอด)",
        function() return cfg.AutoFoodBuff end, function(v) cfg.AutoFoodBuff = v; commitConfig("Auto Food Buff") end)
    addChoiceRow(cFood, "Target Gem Food (Parfait +25% ดีสุด · ถ้าวัตถุดิบหมดใช้ Taiyaki +10%)", {
        { value = "AutoGem", label = "Auto Best (+25% / +10%)" },
        { value = "parfait", label = "Cosmic Parfait (+25%)" },
        { value = "taiyaki", label = "Taiyaki Fish (+10%)" },
    }, function() return cfg.FoodTarget end, function(v) cfg.FoodTarget = v; commitConfig("Food: " .. v) end)
    addInputRow(cFood, "Refill When Below (mins)", "240", function() return cfg.FoodRefillBelowMins end, function(n)
        cfg.FoodRefillBelowMins = math.clamp(math.floor(n), 15, 290)
        commitConfig("Food refill < " .. cfg.FoodRefillBelowMins .. "m")
    end, true)

    local cUpg = makeCard(p, "AUTO TEAM EQUIP, LEVEL, AWAKEN & GEAR UPGRADE", C.gold)
    addToggle(cUpg, "Auto Equip Best Team (ใส่ Rimuru+Shizu & ตัวท็อปลงทีม)", "จัดทีม 4 ตัวที่ดีที่สุดลงทีมให้อัตโนมัติ (ถ้ามี Rimuru+Shizu จะจับคู่ The Inherited Mask ลงทีมทันที!)",
        function() return cfg.AutoEquipBestTeam end, function(v) cfg.AutoEquipBestTeam = v; commitConfig("Auto Equip Best Team") end)
    addToggle(cUpg, "Auto Equip Best Gear (ใส่เกียร์เทพให้ทีม 2 ช่อง)", "คัดเกียร์ระดับสูงสุดตามสาย DPS/Tank/Support ใส่ให้ทีม 4 ตัวอัตโนมัติ (ไม่ใส่ซ้ำชิ้น)",
        function() return cfg.AutoEquipBestGear end, function(v) cfg.AutoEquipBestGear = v; commitConfig("Auto Equip Best Gear") end)

    local teamActRow = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 30),
    }, cUpg)
    local equipNowBtn = new("TextButton", {
        BackgroundColor3 = Color3.fromRGB(30, 52, 42),
        BorderSizePixel = 0,
        Size = UDim2.new(0.5, -4, 1, 0),
        Text = "จัดทีมเทพ / ใส่ Rimuru+Shizu",
        TextColor3 = C.green,
        TextSize = 11,
        Font = BOLD,
        AutoButtonColor = false,
        ZIndex = 5,
    }, teamActRow)
    corner(equipNowBtn, 7)
    stroke(equipNowBtn, C.green, 1, 0.55)
    addConn(equipNowBtn.MouseButton1Click, function()
        local ok, msg = APL.EquipBestTeamNow()
        showToast(ok and ("จัดทีม: " .. tostring(msg)) or tostring(msg))
    end)
    local unequipBtn = new("TextButton", {
        BackgroundColor3 = Color3.fromRGB(50, 26, 34),
        BorderSizePixel = 0,
        Position = UDim2.new(0.5, 4, 0, 0),
        Size = UDim2.new(0.5, -4, 1, 0),
        Text = "ถอดตัวละครออกทั้งหมด",
        TextColor3 = C.red,
        TextSize = 11,
        Font = BOLD,
        AutoButtonColor = false,
        ZIndex = 5,
    }, teamActRow)
    corner(unequipBtn, 7)
    stroke(unequipBtn, C.red, 1, 0.55)
    addConn(unequipBtn.MouseButton1Click, function()
        local ok, msg = APL.UnequipAllNow()
        showToast(tostring(msg))
    end)

    local gearActRow = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 30),
    }, cUpg)
    local equipGearNowBtn = new("TextButton", {
        BackgroundColor3 = Color3.fromRGB(28, 42, 62),
        BorderSizePixel = 0,
        Size = UDim2.new(0.5, -4, 1, 0),
        Text = "ใส่เกียร์ดีสุดให้ทีมทันที",
        TextColor3 = C.cyan,
        TextSize = 11,
        Font = BOLD,
        AutoButtonColor = false,
        ZIndex = 5,
    }, gearActRow)
    corner(equipGearNowBtn, 7)
    stroke(equipGearNowBtn, C.cyan, 1, 0.55)
    addConn(equipGearNowBtn.MouseButton1Click, function()
        local ok, msg = APL.EquipBestGearNow()
        showToast(tostring(msg))
    end)
    local unequipGearBtn = new("TextButton", {
        BackgroundColor3 = Color3.fromRGB(50, 26, 34),
        BorderSizePixel = 0,
        Position = UDim2.new(0.5, 4, 0, 0),
        Size = UDim2.new(0.5, -4, 1, 0),
        Text = "ถอดเกียร์ออกทั้งหมด",
        TextColor3 = C.red,
        TextSize = 11,
        Font = BOLD,
        AutoButtonColor = false,
        ZIndex = 5,
    }, gearActRow)
    corner(unequipGearBtn, 7)
    stroke(unequipGearBtn, C.red, 1, 0.55)
    addConn(unequipGearBtn.MouseButton1Click, function()
        local ok, msg = APL.UnequipAllGearNow()
        showToast(tostring(msg))
    end)

    addToggle(cUpg, "Auto Level Active Team (L / M / S XP Scrolls)", "ใช้ใบ EXP Scroll (L → M → S) อัพเวล 4 ตัวในทีมให้เต็ม 60/80 อัตโนมัติ (ไม่เสียเพชร · XP ไม่ล้นทิ้ง)",
        function() return cfg.AutoLevelTeam end, function(v) cfg.AutoLevelTeam = v; commitConfig("Auto Level Team") end)
    addToggle(cUpg, "Auto Awaken Lv.60 Heroes", "เมื่อตัวในทีมถึง Lv.60 จะกด Awaken ปลด Lv.80 ให้ (Mythic+ ใช้ Medal · Legend ลงมาใช้เพชร 3k–10k)",
        function() return cfg.AutoAwakenTeam end, function(v) cfg.AutoAwakenTeam = v; commitConfig("Auto Awaken") end)
    addToggle(cUpg, "Auto Craft Awaken Medal (650 Ore)", "ถ้าขาด Medal สำหรับปลุก Mythic/Secret (เช่น Rimuru/Shizu) จะใช้ 650 Ore คราฟให้อัตโนมัติ",
        function() return cfg.AutoCraftAwakenMedals ~= false end, function(v) cfg.AutoCraftAwakenMedals = v; commitConfig("Auto Craft Medal") end)
    addToggle(cUpg, "Auto Upgrade Equipped Gear (+1 → +5)", "ตีบวกเกียร์ที่ทีมหลักใส่อยู่ถึง +5 (ใช้เพชร — หยุดตีเมื่อเพชรใกล้ถึง Keep Gems Floor)",
        function() return cfg.AutoUpgradeEquippedGear end, function(v) cfg.AutoUpgradeEquippedGear = v; commitConfig("Auto Gear +5") end)
    addInputRow(cUpg, "Keep Gems Floor (กันเพชรหมด)", "100000", function() return cfg.GearUpgradeKeepGems end, function(n)
        cfg.GearUpgradeKeepGems = math.max(0, math.floor(n))
        commitConfig("Gear Keep Gems updated")
    end, true)

    local cCrest = makeCard(p, "AUTO CREST REROLL (คุมหยุดได้ · สลับเอาอันดีกว่าให้เอง)", C.pink)
    addToggle(cCrest, "Enable Auto Crest Reroll", "สุ่ม Crest ทีละรอบด้วย Crest:auto (หยุดทันทีเมื่อได้ระดับเป้าหมาย / Token เหลือตามเป้า / กดปิดสวิตช์นี้)",
        function() return cfg.AutoCrestReroll end, function(v) cfg.AutoCrestReroll = v; commitConfig(v and "Auto Crest ON" or "Auto Crest Stopped") end)
    addChoiceRow(cCrest, "Target Scope (Team = สุ่มทั้งทีม | Mythic+ = เฉพาะตัว Mythic ขึ้นไป | Unit = เจาะจงตัว)", {
        { value = "Team", label = "Whole Team" },
        { value = "MythicPlus", label = "Mythic+ Only" },
        { value = "Unit", label = "Single Unit" },
    }, function() return cfg.CrestTargetMode or "Team" end, function(v) cfg.CrestTargetMode = v; commitConfig("Crest Scope: " .. v) end)
    addChoiceRow(cCrest, "Stop At Crest Rarity (เป้าหมายที่ต้องการ — ข้ามระดับต่ำกว่านี้ให้เอง)", {
        { value = 2, label = "Epic+" },
        { value = 3, label = "Legendary+" },
        { value = 4, label = "Mythic+" },
        { value = 5, label = "Secret" },
    }, function() return tonumber(cfg.CrestMinRarity) or 3 end, function(v) cfg.CrestMinRarity = v; commitConfig("Crest Target Rarity: " .. tostring(v)) end)
    addInputRow(cCrest, "Single Unit ID (กรณีเลือก Single Unit)", "tempest", function() return cfg.CrestTargetUnit end, function(s)
        cfg.CrestTargetUnit = s; commitConfig("Crest Target Unit: " .. s)
    end, false)
    addInputRow(cCrest, "Keep Crest Tokens Floor (เหลือไว้อย่างน้อย)", "50", function() return cfg.CrestKeepTokens end, function(n)
        cfg.CrestKeepTokens = math.max(0, math.floor(n)); commitConfig("Crest Keep Tokens: " .. tostring(cfg.CrestKeepTokens))
    end, true)
end

-- ============================================================================
-- TAB 5: AUCTION HOUSE SNIPER (LV.50+)
-- ============================================================================
local ahResultsLbl
do
    local p = tabPages[5]
    addTipBox(p, "คู่มือหน้า Auction Sniper (ใช้เพชรซื้อ Gamepass & Secret ฟรี)", {
        "<b>• <font color=\"#FBCD74\">ลำดับของที่ควรดักซื้อก่อน (ปลดล็อกที่ Lv.50):</font></b> <b>1) 3x Speed</b> (ฟาร์มไวขึ้น 50%) → <b>2) VIP</b> (+25% Gems ถาวร) → <b>3) ตัว Secret / Pet Tier S</b> (Final Moon Fang, Number One, Ten-Tails, Wish Dragon)",
        "<b>• <font color=\"#7CD6EC\">วิธีใช้ให้ปลอดภัย 100%:</font></b> กดปุ่ม Preset ข้างบนเพื่อใส่ชื่อกับราคากลาง → ลองเปิด <b>Enable Auction Sniper + Dry-Run Mode</b> ดูก่อนว่ามีคนขายกี่เพชรในช่อง <b>LATEST AUCTION SCAN RESULTS</b> → พอชัวร์แล้วค่อยปิด <b>Dry-Run Mode</b> ให้มันช้อนซื้อจริง!",
        "<b>• <font color=\"#6EE2A8\">ของที่ซื้อได้จะถูกส่งเข้า Mail:</font></b> เปิด <b>Auto Claim Auction Mail</b> ในแท็บ 2 ไว้ด้วย บอทจะกดรับเข้ากระเป๋าให้อัตโนมัติ",
    }, C.gold)
    local cAh = makeCard(p, "AUCTION HOUSE BUY-NOW SNIPER (UNLOCKS AT LV.50)", C.gold)
    addToggle(cAh, "Enable Auction House Sniper", "สแกนตลาดประมูลอัตโนมัติ (ต้อง Lv.50+) เจอราคาซื้อขาด <= Max Price กดซื้อให้ทันที!",
        function() return cfg.AutoAuctionSniper end, function(v) cfg.AutoAuctionSniper = v; commitConfig("Auction Sniper") end)
    addToggle(cAh, "Dry-Run Mode (โหมดซ้อม · ไม่เสียเพชรจริง)", "สแกนเช็คราคาตลาดเฉยๆ ไม่กดซื้อจริง — เอาไว้ส่องราคาก่อนเปิดซื้อจริง!",
        function() return cfg.AuctionDryRun end, function(v) cfg.AuctionDryRun = v; commitConfig("Auction DryRun") end)

    local qBox = addInputRow(cAh, "Search Query (ชื่อของที่หา)", "3x Speed", function() return cfg.AuctionQuery end, function(s)
        cfg.AuctionQuery = s; commitConfig("Auction Query: " .. s)
    end, false)
    local pBox = addInputRow(cAh, "Max Buy-Now Price (เพดานเพชร)", "2000000", function() return cfg.AuctionMaxPrice end, function(n)
        cfg.AuctionMaxPrice = math.max(0, math.floor(n)); commitConfig("Max Price: " .. fmtShort(cfg.AuctionMaxPrice))
    end, true)
    addInputRow(cAh, "Keep Minimum Gems (กันเพชรหมด)", "100000", function() return cfg.AuctionKeepGems end, function(n)
        cfg.AuctionKeepGems = math.max(0, math.floor(n)); commitConfig("AH Keep Gems updated")
    end, true)
    addInputRow(cAh, "Scan Interval (สแกนทุกกี่วินาที)", "8", function() return cfg.AuctionScanInterval end, function(n)
        cfg.AuctionScanInterval = math.clamp(math.floor(n), 5, 120); commitConfig("Scan every " .. cfg.AuctionScanInterval .. "s")
    end, true)

    local cPre = makeCard(p, "QUICK SNIPE PRESETS (GAMEPASSES, SECRETS & PETS)", C.purple)
    local grid = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, cPre)
    new("UIGridLayout", {
        CellPadding = UDim2.fromOffset(6, 6),
        CellSize = UDim2.new(0.333, -5, 0, 28),
    }, grid)
    for _, pre in ipairs(APL.AUCTION_PRESETS) do
        local b = new("TextButton", {
            BackgroundColor3 = C.raised,
            BorderSizePixel = 0,
            Text = pre.label,
            TextColor3 = C.text,
            TextSize = 10,
            Font = BOLD,
            AutoButtonColor = false,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, grid)
        corner(b, 7)
        stroke(b, C.border)
        addConn(b.MouseButton1Click, function()
            cfg.AuctionQuery = pre.query
            cfg.AuctionMaxPrice = pre.defaultMax
            qBox.Text = pre.query
            pBox.Text = tostring(pre.defaultMax)
            commitConfig("Preset: " .. pre.query .. " <= " .. fmtShort(pre.defaultMax))
        end)
    end

    local cRes = makeCard(p, "LATEST AUCTION SCAN RESULTS", C.cyan)
    ahResultsLbl = new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 90),
        Text = "Enable Auction Sniper (Lv.50+) to view live lowest Buy-Now prices...",
        TextColor3 = C.muted,
        TextSize = 11,
        Font = FONT,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
    }, cRes)
end

-- ============================================================================
-- TAB 6: WEBHOOK, SCALE & LOGS
-- ============================================================================
local logLbl
do
    local p = tabPages[6]
    addTipBox(p, "คู่มือหน้า Webhook, ขนาดหน้าจอ & ปุ่มลัด", {
        "<b>• <font color=\"#9C68FA\">แถบ Status ด้านล่าง (AI Brain 2 แถว):</font></b> แถวบนบอกสิ่งที่บอท <b>กำลังทำอยู่ตอนนี้</b> · แถวล่างบอก <b>คิวถัดไป</b> (โค้ดที่จะถึง / เวลาอาหารคงเหลือ / ตัวหน้าตู้ / เป้าหมายประมูล)",
        "<b>• <font color=\"#7CD6EC\">ปุ่มลัด & ขนาดหน้าต่าง:</font></b> กด <b>RightControl</b> (หรือปุ่ม × มุมขวาบน) เพื่อซ่อน/เปิดหน้าต่าง · ค่า <b>UI Scale (70%–115%)</b> และทุกการตั้งค่าจะถูกเซฟลงไฟล์ <b>BBP_APL_Config.json</b> อัตโนมัติ ไม่รีเซ็ตเมื่อปิดเปิดใหม่",
    }, C.purple)
    local cWh = makeCard(p, "DISCORD WEBHOOK TELEMETRY", C.purple)
    addToggle(cWh, "Enable Discord Webhook", "ส่งรายงานยอด Gems/hr, เลเวล, บัฟอาหาร เข้า Discord + เตือนทันทีตอนสไนป์ของได้/เคลมโค้ด",
        function() return cfg.WebhookEnabled end, function(v) cfg.WebhookEnabled = v; commitConfig("Webhook toggled") end)
    addInputRow(cWh, "Webhook URL", "https://discord.com/api/webhooks/...",
        function() return cfg.WebhookUrl end, function(s) cfg.WebhookUrl = s; commitConfig("Webhook URL saved") end, false)
    addInputRow(cWh, "Report Interval (minutes)", "30", function() return cfg.WebhookIntervalMins end, function(n)
        cfg.WebhookIntervalMins = math.clamp(math.floor(n), 5, 240); commitConfig("Webhook interval updated")
    end, true)
    addActionButton(cWh, "Send Test Webhook Now", C.purple, function()
        task.spawn(function()
            local snap = APL.GetSnapshot()
            local ok, code = APL.SendWebhook("BBP Center · Test Connected!",
                string.format("Player: **%s** · Lv.%d · 💎 %s · ⚔️ %s", LocalPlayer.Name, snap.level, fmtCommas(snap.gems), fmtShort(snap.power)),
                0xF266A5)
            showToast(ok and "Webhook sent OK!" or ("Webhook error: " .. tostring(code)))
        end)
    end)

    local cUi = makeCard(p, "UI SCALE & PROFILE", C.cyan)
    addChoiceRow(cUi, "UI Scale (Saved Automatically)", {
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
    addActionButton(cUi, "Save Config Now", C.green, function()
        commitConfig("Config saved to " .. CONFIG_FILE)
    end)

    local cLog = makeCard(p, "LIVE ACTIVITY LOG", C.muted)
    logLbl = new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 110),
        Text = "Ready.",
        TextColor3 = C.muted,
        TextSize = 10,
        Font = FONT,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
    }, cLog)
end

-- ============================================================================
-- LIVE 0.5S REFRESH LOOP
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

refreshUI = function()
    if S.disposed then return end
    restoreUiCapability()
    local snap = APL.GetSnapshot()
    restoreUiCapability()
    syncMasterButton()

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
    if kaiTunStatusLbl and S.currentTab == 1 then
        if snap.kaiTunMode then
            local ms = snap.kaiTunMilestones or {}
            local function chk(done, txt)
                return done and ("<font color=\"#6EE2A8\">✓ " .. txt .. "</font>") or ("<font color=\"#9A9EB2\">○ " .. txt .. "</font>")
            end
            kaiTunStatusLbl.Text = string.format(
                "<b><font color=\"#FBCD74\">[Stage %d/5] %s</font></b>\n<font color=\"#F4F6FC\">กำลังทำ:</font> %s\n%s  ·  %s  ·  %s  ·  %s  ·  %s  ·  %s",
                tonumber(snap.kaiTunStage) or 1,
                escRich(snap.kaiTunStageName),
                escRich(snap.kaiTunDetail),
                chk(ms.lv15, "Lv.15"),
                chk(ms.lv55, "Lv.55 โค้ดครบ"),
                chk(ms.has3x, "3x Speed"),
                chk(ms.hasVip, "VIP +25%"),
                chk(ms.hasGemDuo, "Rimuru+Shizu"),
                chk(ms.abyssReady, "Abyss 135k+")
            )
        else
            kaiTunStatusLbl.Text = "<font color=\"#9A9EB2\">สถานะ: ปิดอยู่ — เปิดปุ่ม <b>โหมดไก่ตัน</b> (หรือปุ่ม <b>ไก่ตัน</b> มุมขวาบน) เพื่อให้สคริปต์เล่นให้เองตั้งแต่ Lv.1 ยันเลทเกม</font>"
        end
    end
    if foodInfoLbl then
        foodInfoLbl.Text = string.format(
            "Active: %s (%dh %02dm)   |   Taiyaki (+10%%): %d bag · %d cookable   |   Parfait (+25%%): %d bag · %d cookable",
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
            ahResultsLbl.Text = string.format("Auction House unlocks at Level 50 (Current: Lv.%d — use Smart Mode or Infinite to level up!)", snap.level)
        elseif #snap.lastAuctionMatches == 0 then
            ahResultsLbl.Text = "No Buy-Now listings matched query '" .. tostring(cfg.AuctionQuery) .. "' yet..."
        else
            local lines = {}
            for i = 1, math.min(6, #snap.lastAuctionMatches) do
                local m = snap.lastAuctionMatches[i]
                table.insert(lines, string.format("#%d  %s  —  💎 %s  (by %s)", i, m.name, fmtCommas(m.bo), m.seller))
            end
            ahResultsLbl.Text = table.concat(lines, "\n")
        end
    end

    if logLbl and S.currentTab == 6 then
        local out = {}
        for i = 1, math.min(7, #snap.logs) do table.insert(out, snap.logs[i]) end
        logLbl.Text = (#out > 0) and table.concat(out, "\n") or "No events yet."
    end

    -- Update 2-Row Live AI Brain Footer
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
showToast("BBP Center APL Hub v1.0 loaded!")

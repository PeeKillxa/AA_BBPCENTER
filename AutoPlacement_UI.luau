--[[
    AutoPlacement_UI.luau | Anime Adventures Auto Hub — Dark Control Center
    Standalone dark-mode interface (no external UI library).
    Integrates:
      - AutoMain.luau      (Lobby Auto Join, Portals, Mansion, Story/Legend/Raid, End-Match)
      - AutoPlacement.luau (Spatial Grid Auto Place, Upgrade, Buffs, Wave Sell, 3D Preview)
      - JSON Config & Named Profiles (writefile / readfile)
      - Teleport Auto-Reload (queue_on_teleport)

    Engine resolution order:
      1) getgenv()._AP_ENGINE / getgenv()._AM_ENGINE
      2) loadstring(readfile("AutoPlacement.luau" / "AutoMain.luau"))()
         (also checks AnimeAdventures_AutoPlacement_Bundle/<file>)

    Re-execution cleanly disposes previous UI, 3D preview markers, and active loops.
    RightControl toggles visibility; AP floating pill restores the window.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local LocalPlayer = Players.LocalPlayer

local ENV = _G
do
    if type(getgenv) == "function" then
        local ok, result = pcall(getgenv)
        if ok and type(result) == "table" then ENV = result end
    end
end
if type(ENV._AP_UI_CLEANUP) == "function" then
    pcall(ENV._AP_UI_CLEANUP)
end

local function loadEngineModule(envPrimary, envAlt, filenames, validator)
    local mod = ENV[envPrimary] or (envAlt and ENV[envAlt])
    if validator(mod) then return mod, nil end
    if type(readfile) == "function" and type(loadstring) == "function" then
        local lastErr
        for _, path in ipairs(filenames) do
            if type(isfile) ~= "function" or isfile(path) then
                local ok, res = pcall(function()
                    return loadstring(readfile(path), "@" .. path)()
                end)
                if ok and validator(res) then
                    return res, nil
                end
                lastErr = tostring(res)
            end
        end
        return nil, lastErr or (filenames[1] .. " not found in executor workspace.")
    end
    return nil, "Supply getgenv()." .. envPrimary .. " or enable readfile/loadstring."
end

local AutoPlace, placeEngineError = loadEngineModule(
    "_AP_ENGINE",
    "AutoPlace",
    { "AutoPlacement.luau", "AnimeAdventures_AutoPlacement_Bundle/AutoPlacement.luau" },
    function(t) return type(t) == "table" and type(t.Start) == "function" and type(t.Stop) == "function" and type(t.DryRun) == "function" end
)

local AutoMain, mainEngineError = loadEngineModule(
    "_AM_ENGINE",
    "AutoMain",
    { "AutoMain.luau", "AnimeAdventures_AutoPlacement_Bundle/AutoMain.luau" },
    function(t) return type(t) == "table" and type(t.Start) == "function" and type(t.Stop) == "function" end
)

local function makeDefaultPlaceCfg()
    return {
        AutoPlace = false,
        TargetPathPos = 0.20,
        AreaRadius = 18,
        SpotStep = 2,
        MinRoadOffset = 3.0,
        UnitGap = 1.97,
        FarmGap = 2.80,
        PlaceFarms = true,
        FarmsBeforeAttackers = true,
        HybridPreferHill = false,
        FaceRoad = true,
        AutoUpgrade = false,
        UpgradeFarmsFirst = true,
        AutoStart = false,
        AutoSkip = false,
        PlaceDelay = 0.35,
        TickInterval = 0.25,
        SlotEnabled = { true, true, true, true, true, true },
        SlotLimit = { 6, 6, 6, 6, 6, 6 },
        SlotOrder = { 1, 2, 3, 4, 5, 6 },
        SlotTargetPath = {},
        SlotTarget = {},
        NoUpgradeIds = { erwin = true, wendy = true },
        AutoCommander = false,
        AutoWindsong = false,
        AutoElfy = false,
        BuffInterval = 0.8,
        BuffStaggerDelay = 15.0,
        AutoSellFarmsAtWave = false,
        SellFarmsWave = 15,
        AutoSellAllAtWave = false,
        SellAllWave = 25,
        Preview3D = false,
    }
end

local function makeDefaultMainCfg()
    return {
        TickRate = 0.45,
        RetryDelay = 4.0,
        DryRun = false,
        ModeKind = "Story",
        WorldId = "aot",
        Act = 1,
        LevelId = "",
        Difficulty = "Normal",
        FriendsOnly = true,
        FindMatch = false,
        JoinLastAct = false,
        WorldSkip = false,
        MansionRoom = 1,
        MansionDifficulty = "Hard",
        JoinLastRoom = false,
        AutoJoin = false,
        AutoStartLobby = true,
        PortalUUID = "",
        PortalItemFilter = "",
        PortalMinTier = 0,
        PortalMaxTier = 0,
        PortalHighFirst = true,
        AutoJoinOtherPortals = false,
        JoinMinTier = 0,
        JoinMaxTier = 0,
        JoinHighestFirst = true,
        AutoDeletePortals = false,
        PortalDeleteMaxTier = 0,
        PortalDeleteFilter = "",
        AutoClaimClearRewards = false,
        ArtifactRewardLevelId = "",
        ArtifactRewardDifficulty = "Hard",
        ArtifactRewardIds = {},
        VoteLoseAtWave = false,
        VoteLoseWave = 15,
        AutoLeaveAtWave = false,
        LeaveWave = 20,
        AutoReplay = false,
        AutoNextStory = false,
        AutoNextRoom = false,
        AutoNextPortal = false,
        AutoLeave = false,
    }
end

local function makeDefaultMetaCfg()
    return {
        Profile = "Default",
        AutoSave = true,
        AutoLoadTeleport = true,
        AutoResume = true,
    }
end

local placeCfg = makeDefaultPlaceCfg()
local mainCfg = makeDefaultMainCfg()
local metaCfg = makeDefaultMetaCfg()

local PROFILES = { "Default", "Story", "Mansion", "Portal", "Raid" }
local MODES = { "Story", "Legend", "Raid", "Mansion", "Challenge", "DailyChallenge", "Portal", "Artifact" }
local DIFFS = { "Normal", "Hard", "Nightmare" }
local TARGETS = { "Default", "First", "Last", "Strongest", "Closest", "Boss" }

local C = {
    base = Color3.fromRGB(15, 19, 27),
    card = Color3.fromRGB(24, 30, 41),
    header = Color3.fromRGB(19, 24, 34),
    raised = Color3.fromRGB(35, 44, 60),
    surfaceHover = Color3.fromRGB(44, 55, 74),
    border = Color3.fromRGB(51, 63, 80),
    purple = Color3.fromRGB(175, 176, 255),
    focus = Color3.fromRGB(192, 193, 255),
    accentSurface = Color3.fromRGB(47, 48, 78),
    onAccent = Color3.fromRGB(20, 22, 47),
    cyan = Color3.fromRGB(132, 221, 230),
    text = Color3.fromRGB(242, 245, 253),
    muted = Color3.fromRGB(180, 193, 213),
    dim = Color3.fromRGB(151, 165, 188),
    green = Color3.fromRGB(124, 227, 175),
    red = Color3.fromRGB(255, 152, 162),
    gold = Color3.fromRGB(251, 210, 126),
}
local FONT = Enum.Font.GothamMedium
local BOLD = Enum.Font.GothamBold
local WIDTH, HEIGHT = 860, 600

local S = {
    disposed = false,
    placeRunning = false,
    mainRunning = false,
    visible = false,
    minimized = false,
    currentTab = 1,
    configRevision = 0,
    restartRevision = 0,
    saveRevision = 0,
    previewRevision = 0,
    previewBusy = false,
    preview3D = false,
    lastBadgeActive = nil,
    lastSummary = nil,
    catalog = nil,
    refreshingSlots = false,
    activeGesture = nil,
    bgThread = nil,
    previewThread = nil,
    slotThread = nil,
}

local connections = {}
local chipConnections = {}
local tweens = setmetatable({}, { __mode = "k" })
local repainters = {}
local slotViews = {}
local UI = {}

local function addConnection(signal, callback)
    local conn = signal:Connect(callback)
    table.insert(connections, conn)
    return conn
end

local function new(className, props, parent)
    local obj = Instance.new(className)
    for key, val in pairs(props or {}) do obj[key] = val end
    if parent then obj.Parent = parent end
    return obj
end

local function corner(obj, radius)
    new("UICorner", { CornerRadius = UDim.new(0, radius or 8) }, obj)
end

local function stroke(obj, color, thickness, transparency)
    return new("UIStroke", {
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        Color = color or C.border,
        Thickness = thickness or 1,
        Transparency = transparency or 0,
    }, obj)
end

local function label(parent, text, rect, size, color, font, align)
    return new("TextLabel", {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(rect[1], rect[2]),
        Size = UDim2.new(rect[3] or 1, rect[4] or 0, rect[5] or 0, rect[6] or 0),
        Text = text,
        TextColor3 = color or C.text,
        TextSize = size or 12,
        Font = font or FONT,
        TextXAlignment = align or Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, parent)
end

local function button(parent, text, position, size, bg, textColor, textSize)
    local b = new("TextButton", {
        AutoButtonColor = true,
        BackgroundColor3 = bg or C.raised,
        BorderSizePixel = 0,
        Position = position,
        Size = size,
        Text = text,
        TextColor3 = textColor or C.text,
        TextSize = textSize or 12,
        Font = BOLD,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, parent)
    corner(b, 8)
    return b
end

local function cancelAnimation(obj)
    local tween = tweens[obj]
    if not tween then return end
    tweens[obj] = nil
    tween:Cancel()
end

local function animate(obj, goal, seconds, onFinished, direction)
    if S.disposed or not obj or not obj.Parent then return end
    cancelAnimation(obj)
    if GuiService.ReducedMotionEnabled then
        for property, value in pairs(goal) do obj[property] = value end
        if onFinished then onFinished() end
        return
    end
    local tweenInfo = TweenInfo.new(seconds or 0.16, Enum.EasingStyle.Cubic, direction or Enum.EasingDirection.Out)
    local tween = TweenService:Create(obj, tweenInfo, goal)
    tweens[obj] = tween
    tween.Completed:Once(function(state)
        if S.disposed or tweens[obj] ~= tween then return end
        tweens[obj] = nil
        if state == Enum.PlaybackState.Completed and onFinished then onFinished() end
    end)
    tween:Play()
end

local function addButtonFeedback(control)
    control.AutoButtonColor = false
    local highlight = new("Frame", {
        BackgroundColor3 = C.text, BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1), ZIndex = control.ZIndex,
    }, control)
    corner(highlight, 8)
    local hovered = false
    addConnection(control.MouseEnter, function()
        hovered = true
        animate(highlight, { BackgroundTransparency = 0.93 }, 0.16)
    end)
    addConnection(control.MouseLeave, function()
        hovered = false
        animate(highlight, { BackgroundTransparency = 1 }, 0.20)
    end)
    addConnection(control.MouseButton1Down, function()
        animate(highlight, { BackgroundTransparency = 0.80 }, 0.10)
    end)
    addConnection(control.MouseButton1Up, function()
        animate(highlight, { BackgroundTransparency = hovered and 0.93 or 1 }, 0.18)
    end)
end

local function prettyNumber(n)
    n = tonumber(n) or 0
    local a = math.abs(n)
    if a >= 1e9 then return string.format("%.1fB", n / 1e9) end
    if a >= 1e6 then return string.format("%.1fM", n / 1e6) end
    if a >= 1e3 then return string.format("%.1fK", n / 1e3) end
    return tostring(math.floor(n + 0.5))
end

local function copyShallowDeep(t)
    local out = {}
    for k, v in pairs(t) do
        if type(v) == "table" then
            local sub = {}
            for sk, sv in pairs(v) do sub[sk] = sv end
            out[k] = sub
        else
            out[k] = v
        end
    end
    return out
end

-- JSON Serialization Helpers (preserves numeric slot indices 1..6 cleanly)
local function configFilePath(profileName)
    local p = tostring(profileName or "Default")
    if p == "" or p == "Default" then
        return "AutoHub_Config.json"
    end
    return "AutoHub_Profile_" .. p:gsub("[^%w_%-]", "") .. ".json"
end

local function encodeSlotMap(tbl)
    local out = {}
    for k, v in pairs(tbl or {}) do
        out[tostring(k)] = v
    end
    return out
end

local function decodeSlotMap(tbl, defaults, allowNil)
    local out = {}
    if not allowNil and type(defaults) == "table" then
        for i = 1, 6 do out[i] = defaults[i] end
    end
    if type(tbl) == "table" then
        for k, v in pairs(tbl) do
            local n = tonumber(k)
            if n and n >= 1 and n <= 6 then
                out[n] = v
            end
        end
    end
    return out
end

local function applyLoadedPayload(decoded)
    if type(decoded) ~= "table" then return false end
    local defPlace = makeDefaultPlaceCfg()
    local defMain = makeDefaultMainCfg()
    local defMeta = makeDefaultMetaCfg()

    if type(decoded.place) == "table" then
        for k, defVal in pairs(defPlace) do
            local v = decoded.place[k]
            if v ~= nil then
                if k == "SlotEnabled" or k == "SlotLimit" or k == "SlotOrder" then
                    placeCfg[k] = decodeSlotMap(v, defVal, false)
                elseif k == "SlotTargetPath" or k == "SlotTarget" then
                    placeCfg[k] = decodeSlotMap(v, nil, true)
                elseif k == "NoUpgradeIds" and type(v) == "table" then
                    local map = {}
                    for nk, nv in pairs(v) do
                        if nv == true then map[tostring(nk)] = true end
                    end
                    placeCfg.NoUpgradeIds = map
                elseif type(v) == type(defVal) then
                    placeCfg[k] = v
                end
            end
        end
    end

    if type(decoded.main) == "table" then
        for k, defVal in pairs(defMain) do
            local v = decoded.main[k]
            if v ~= nil and type(v) == type(defVal) then
                mainCfg[k] = v
            end
        end
    end

    if type(decoded.meta) == "table" then
        for k, defVal in pairs(defMeta) do
            local v = decoded.meta[k]
            if v ~= nil and type(v) == type(defVal) then
                metaCfg[k] = v
            end
        end
    end
    if tonumber(decoded.version) == 2 then
        -- Reset v2 lobby-test automation flags so fresh v3 XT-style starts cleanly under user toggles
        placeCfg.AutoPlace = false
        placeCfg.AutoUpgrade = false
        placeCfg.AutoStart = false
        placeCfg.AutoSkip = false
    end
    ENV._AP_AUTOLOAD_TELEPORT = metaCfg.AutoLoadTeleport
    return true
end

local function saveConfigToDisk(profileOverride)
    if type(writefile) ~= "function" then
        return false, "writefile unavailable"
    end
    local path = configFilePath(profileOverride or metaCfg.Profile)
    local placeOut = copyShallowDeep(placeCfg)
    placeOut.SlotEnabled = encodeSlotMap(placeCfg.SlotEnabled)
    placeOut.SlotLimit = encodeSlotMap(placeCfg.SlotLimit)
    placeOut.SlotOrder = encodeSlotMap(placeCfg.SlotOrder)
    placeOut.SlotTargetPath = encodeSlotMap(placeCfg.SlotTargetPath)
    placeOut.SlotTarget = encodeSlotMap(placeCfg.SlotTarget)

    local payload = {
        version = 3,
        place = placeOut,
        main = copyShallowDeep(mainCfg),
        meta = copyShallowDeep(metaCfg),
    }
    local ok, err = pcall(function()
        writefile(path, HttpService:JSONEncode(payload))
    end)
    return ok, ok and path or tostring(err)
end

local function loadConfigFromDisk(profileOverride)
    if type(readfile) ~= "function" then
        return false, "readfile unavailable"
    end
    local path = configFilePath(profileOverride or metaCfg.Profile)
    if type(isfile) == "function" and not isfile(path) then
        return false, "No saved file: " .. path
    end
    local ok, raw = pcall(readfile, path)
    if not ok or type(raw) ~= "string" or #raw < 2 then
        return false, "Failed reading " .. path
    end
    local decOk, decoded = pcall(function() return HttpService:JSONDecode(raw) end)
    if not decOk or type(decoded) ~= "table" then
        return false, "Invalid JSON in " .. path
    end
    applyLoadedPayload(decoded)
    return true, path
end

-- Load default saved config silently on startup if present
pcall(loadConfigFromDisk, "Default")

-- Mount ScreenGui
local guiParent
if type(gethui) == "function" then
    local ok, found = pcall(gethui)
    if ok and typeof(found) == "Instance" then guiParent = found end
end
if not guiParent then
    local ok, found = pcall(function() return game:GetService("CoreGui") end)
    if ok then guiParent = found end
end
if not guiParent then guiParent = LocalPlayer:WaitForChild("PlayerGui") end
local oldRoot = guiParent:FindFirstChild("AP_DarkControlCenter")
if oldRoot then pcall(function() oldRoot:Destroy() end) end

local root = new("ScreenGui", {
    Name = "AP_DarkControlCenter",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 8500,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
})
if not pcall(function() root.Parent = guiParent end) then
    root.Parent = LocalPlayer:WaitForChild("PlayerGui")
end

local main = new("Frame", {
    Name = "Window",
    BackgroundColor3 = C.base,
    BorderSizePixel = 0,
    AnchorPoint = Vector2.new(0.5, 0),
    Position = UDim2.new(0.5, 0, 0.5, -HEIGHT / 2),
    Size = UDim2.fromOffset(WIDTH, HEIGHT),
    ClipsDescendants = true,
    Visible = false,
}, root)
corner(main, 16)
stroke(main, C.border)
local windowScale = new("UIScale", { Name = "WindowScale" }, main)

local header = new("Frame", {
    Name = "TitleBar", BackgroundColor3 = C.header,
    BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 68), Active = true,
}, main)
corner(header, 16)
new("Frame", {
    BackgroundColor3 = C.header, BorderSizePixel = 0,
    Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromScale(1, 0.5),
}, header)
local monogram = label(header, "AA", { 16, 14, 0, 40, 0, 40 }, 16, C.onAccent, BOLD, Enum.TextXAlignment.Center)
monogram.BackgroundTransparency = 0
monogram.BackgroundColor3 = C.purple
corner(monogram, 11)
label(header, "Auto Hub", { 68, 10, 0, 132, 0, 28 }, 22, C.text, BOLD)
label(header, "Anime Adventures", { 69, 38, 0, 131, 0, 16 }, 11, C.muted, FONT)
new("Frame", {
    BackgroundColor3 = C.border, BorderSizePixel = 0,
    Position = UDim2.new(0, 0, 1, -1), Size = UDim2.new(1, 0, 0, 1),
}, header)

UI.statusBadge = new("Frame", {
    Name = "EngineStatus", BackgroundColor3 = C.raised, BorderSizePixel = 0,
    Size = UDim2.fromOffset(126, 36),
}, header)
corner(UI.statusBadge, 9)
UI.statusDot = new("Frame", {
    BackgroundColor3 = C.dim, BorderSizePixel = 0,
    Position = UDim2.fromOffset(10, 14), Size = UDim2.fromOffset(8, 8),
}, UI.statusBadge)
corner(UI.statusDot, 4)
UI.statusLabel = label(UI.statusBadge, "Idle", { 25, 0, 1, -31, 1, 0 }, 12, C.muted, BOLD)

local yen = new("Frame", { BackgroundTransparency = 1 }, header)
UI.yenLabel = label(yen, "¥ 0", { 0, 0, 1, 0, 0, 22 }, 15, C.text, BOLD)
label(yen, "Available yen", { 0, 22, 1, 0, 0, 14 }, 10, C.muted)
local spots = new("Frame", { BackgroundTransparency = 1 }, header)
UI.spotCountLabel = label(spots, "Spots  —", { 0, 0, 1, 0, 0, 22 }, 14, C.cyan, BOLD)
UI.spotDetailLabel = label(spots, "G — / H — / P —", { 0, 22, 1, 0, 0, 14 }, 10, C.muted)

UI.minimizeButton = button(header, "−", UDim2.new(1, -84, 0, 16), UDim2.fromOffset(32, 36), C.raised, C.text, 19)
UI.minimizeButton.Name = "Minimize"
UI.hideButton = button(header, "×", UDim2.new(1, -46, 0, 16), UDim2.fromOffset(32, 36), C.raised, C.text, 19)
UI.hideButton.Name = "HideHub"

local body = new("Frame", { Name = "Workspace", BackgroundTransparency = 1, BorderSizePixel = 0 }, main)
local sidebar = new("Frame", {
    Name = "Navigation", BackgroundColor3 = C.header, BorderSizePixel = 0,
}, body)
corner(sidebar, 12)
stroke(sidebar)
local keyboardHint = label(sidebar, "Right Ctrl to show or hide", { 14, 0, 1, -24, 0, 20 }, 10, C.dim)
keyboardHint.AnchorPoint = Vector2.new(0, 1)
keyboardHint.Position = UDim2.new(0, 14, 1, -12)

local pane = new("Frame", {
    Name = "ContentPane", BackgroundColor3 = C.header, BorderSizePixel = 0,
    ClipsDescendants = true,
}, body)
corner(pane, 12)
stroke(pane)

local footer = new("Frame", {
    Name = "Actions", BackgroundColor3 = C.header, BorderSizePixel = 0,
    AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 12, 1, -12),
}, body)
corner(footer, 12)
stroke(footer)

UI.dryRunBtn = button(footer, "Dry run preview", UDim2.fromOffset(10, 10), UDim2.fromOffset(142, 42), C.purple, C.onAccent, 13)
UI.dryRunBtn.Name = "DryRun"
UI.footer3DBtn = button(footer, "Show 3D", UDim2.fromOffset(160, 10), UDim2.fromOffset(114, 42), C.raised, C.cyan, 13)
UI.footer3DBtn.Name = "Preview3D"
stroke(UI.footer3DBtn)
UI.footerHint = label(footer, "Ready", { 290, 8, 1, -302, 0, 46 }, 12, C.muted)
UI.footerHint.Name = "Feedback"
UI.footerHint.TextWrapped = true

UI.pill = button(root, "Open Auto Hub", UDim2.new(1, -130, 0.55, 0), UDim2.fromOffset(118, 40), C.purple, C.onAccent, 12)
UI.pill.Name = "OpenHub"
UI.pill.Visible = false
stroke(UI.pill, C.focus)
local pillScale = new("UIScale", { Name = "LauncherScale" }, UI.pill)

local tabTitles = { "Lobby & Join", "Placement", "Match & Buffs", "Unit Slots", "Settings" }
local compactTitles = { "Lobby", "Place", "Match", "Units", "Settings" }
local tabButtons, tabPages = {}, {}
local pagePosition = UDim2.fromOffset(4, 4)
local tabFade = new("Frame", {
    Name = "TabFade", BackgroundColor3 = C.header, BackgroundTransparency = 1,
    BorderSizePixel = 0, Position = pagePosition, Size = UDim2.new(1, -8, 1, -8),
    Interactable = false, ZIndex = 3,
}, pane)
local tabIndicator = new("Frame", {
    Name = "SelectedIndicator", BackgroundColor3 = C.purple, BorderSizePixel = 0, ZIndex = 2,
}, sidebar)
corner(tabIndicator, 2)

local function newTabScroll(parent, name, position, size, visible)
    local scroll = new("ScrollingFrame", {
        Name = name,
        BackgroundTransparency = 1, BorderSizePixel = 0,
        Position = position, Size = size,
        ScrollBarThickness = 5, ScrollBarImageColor3 = C.dim,
        ScrollingDirection = Enum.ScrollingDirection.Y, VerticalScrollBarInset = Enum.ScrollBarInset.Always,
        CanvasSize = UDim2.fromOffset(0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        Visible = visible,
    }, parent)
    new("UIPadding", {
        PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8),
        PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 12),
    }, scroll)
    new("UIListLayout", {
        Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder,
    }, scroll)
    return scroll
end

for i, title in ipairs(tabTitles) do
    local b = button(sidebar, title, UDim2.fromOffset(0, 0), UDim2.fromOffset(0, 0),
        i == 1 and C.accentSurface or C.header, i == 1 and C.purple or C.muted, 13)
    b.Name = "Navigate" .. i
    b.LayoutOrder = i
    tabButtons[i] = b
    new("UIPadding", {}, b)

    if i == 1 then
        tabPages[i] = new("Frame", {
            Name = "Tab1", BackgroundTransparency = 1, Position = pagePosition,
            Size = UDim2.new(1, -8, 1, -8), ClipsDescendants = true,
        }, pane)
    else
        tabPages[i] = newTabScroll(pane, "Tab" .. i, pagePosition, UDim2.new(1, -8, 1, -8), false)
    end
end

local function clampWindowPosition(x, y, width, height)
    local viewport = root.AbsoluteSize
    local halfWidth = width / 2
    return UDim2.fromOffset(
        math.clamp(x, halfWidth, math.max(halfWidth, viewport.X - halfWidth)),
        math.clamp(y, 0, math.max(0, viewport.Y - height))
    )
end

local function positionTabIndicator(animated)
    local horizontal = S.horizontalTabs
    local index = S.currentTab
    local position = horizontal and UDim2.new((index - 0.5) / #tabTitles, 0, 0, 40)
        or UDim2.fromOffset(14, 18 + (index - 1) * 49)
    tabIndicator.AnchorPoint = horizontal and Vector2.new(0.5, 0) or Vector2.zero
    tabIndicator.Size = horizontal and UDim2.new(0.5 / #tabTitles, -4, 0, 2) or UDim2.fromOffset(3, 22)
    if animated then
        animate(tabIndicator, { Position = position }, 0.28, nil, Enum.EasingDirection.InOut)
    else
        cancelAnimation(tabIndicator)
        tabIndicator.Position = position
    end
end

local function layoutWindow(animated)
    local viewport = root.AbsoluteSize
    local width = math.max(1, math.min(WIDTH, viewport.X - 20))
    local height = math.max(1, math.min(HEIGHT, viewport.Y - 20))
    local stackMetrics = width < 660
    local horizontalTabs = stackMetrics or height < 420
    local stackActions = width < 496
    local headerHeight = stackMetrics and 104 or 68
    local footerHeight = stackActions and 88 or 62
    local windowHeight = S.minimized and headerHeight or height
    local windowSize = UDim2.fromOffset(width, windowHeight)
    local position = UDim2.new(0.5, 0, 0.5, -height / 2)
    if S.windowPosition then
        position = clampWindowPosition(S.windowPosition.X, S.windowPosition.Y, width, windowHeight)
    end
    S.horizontalTabs = horizontalTabs
    if animated then
        body.Visible = true
        body.Interactable = not S.minimized
        animate(main, { Size = windowSize, Position = position }, 0.32, function()
            body.Visible = not S.minimized
        end, Enum.EasingDirection.InOut)
    else
        cancelAnimation(main)
        main.Size = windowSize
        main.Position = position
        body.Visible = not S.minimized
        body.Interactable = not S.minimized
    end

    header.Size = UDim2.new(1, 0, 0, headerHeight)
    body.Position = UDim2.fromOffset(0, headerHeight)
    body.Size = UDim2.new(1, 0, 0, math.max(0, height - headerHeight))

    UI.statusBadge.Position = stackMetrics and UDim2.fromOffset(16, 60) or UDim2.new(1, -429, 0, 16)
    UI.statusBadge.Size = stackMetrics and UDim2.new(0.33, -16, 0, 36) or UDim2.fromOffset(126, 36)
    yen.Position = stackMetrics and UDim2.new(0.33, 12, 0, 60) or UDim2.new(1, -282, 0, 16)
    yen.Size = stackMetrics and UDim2.new(0.28, -12, 0, 36) or UDim2.fromOffset(88, 36)
    spots.Position = stackMetrics and UDim2.new(0.61, 8, 0, 60) or UDim2.new(1, -180, 0, 16)
    spots.Size = stackMetrics and UDim2.new(0.39, -24, 0, 36) or UDim2.fromOffset(88, 36)

    sidebar.Position = UDim2.fromOffset(12, 12)
    sidebar.Size = horizontalTabs and UDim2.new(1, -24, 0, 48) or UDim2.new(0, 164, 1, -footerHeight - 34)
    pane.Position = horizontalTabs and UDim2.fromOffset(12, 70) or UDim2.fromOffset(188, 12)
    pane.Size = horizontalTabs and UDim2.new(1, -24, 1, -footerHeight - 92) or UDim2.new(1, -200, 1, -footerHeight - 34)
    keyboardHint.Visible = not horizontalTabs and height >= 455
    for i, b in ipairs(tabButtons) do
        b.Text = stackMetrics and compactTitles[i] or tabTitles[i]
        b.TextSize = stackMetrics and 12 or 13
        b.TextXAlignment = horizontalTabs and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left
        b.UIPadding.PaddingLeft = UDim.new(0, horizontalTabs and 0 or 18)
        b.Position = horizontalTabs and UDim2.new((i - 1) / #tabButtons, 4, 0, 4)
            or UDim2.fromOffset(8, 8 + (i - 1) * 49)
        b.Size = horizontalTabs and UDim2.new(1 / #tabButtons, -8, 0, 40) or UDim2.new(1, -16, 0, 42)
    end
    positionTabIndicator(false)

    footer.Size = UDim2.new(1, -24, 0, footerHeight)
    UI.dryRunBtn.Size = stackActions and UDim2.new(0.5, -14, 0, 40) or UDim2.fromOffset(142, 42)
    UI.footer3DBtn.Position = stackActions and UDim2.new(0.5, 4, 0, 10) or UDim2.fromOffset(160, 10)
    UI.footer3DBtn.Size = stackActions and UDim2.new(0.5, -14, 0, 40) or UDim2.fromOffset(114, 42)
    UI.footerHint.Position = stackActions and UDim2.fromOffset(12, 52) or UDim2.fromOffset(290, 8)
    UI.footerHint.Size = stackActions and UDim2.new(1, -24, 0, 32) or UDim2.new(1, -302, 0, 46)
end

layoutWindow()
addConnection(root:GetPropertyChangedSignal("AbsoluteSize"), layoutWindow)

local uiTasks = {}
local function restoreUiCapability()
    if type(setthreadidentity) == "function" then
        pcall(setthreadidentity, 8)
    end
end
local function enqueueUiTask(fn)
    if not S.disposed and type(fn) == "function" then
        table.insert(uiTasks, fn)
    end
end

local function showMessage(s)
    restoreUiCapability()
    UI.footerHint.Text = tostring(s)
end

local function setSummary(result)
    if not result then
        S.lastSummary = nil
        UI.spotCountLabel.Text = "Spots  —"
        UI.spotDetailLabel.Text = "G — / H — / P —"
        return
    end
    S.lastSummary = result
    UI.spotCountLabel.Text = prettyNumber(result.totalSpots) .. " spots"
    UI.spotDetailLabel.Text = string.format(
        "G %s / H %s / P %s",
        prettyNumber(result.groundSpots),
        prettyNumber(result.hillSpots),
        prettyNumber(result.plannedCount)
    )
end

local function updateFooterButtons()
    if UI.footer3DBtn then
        UI.footer3DBtn.Text = S.preview3D and "Clear 3D" or "Show 3D"
        animate(UI.footer3DBtn, {
            BackgroundColor3 = S.preview3D and C.accentSurface or C.raised,
            TextColor3 = S.preview3D and C.focus or C.cyan,
        }, 0.16)
    end
end

local function shouldPlaceEngineRun()
    return placeCfg.AutoPlace == true
        or placeCfg.AutoUpgrade == true
        or placeCfg.AutoStart == true
        or placeCfg.AutoSkip == true
        or placeCfg.AutoCommander == true
        or placeCfg.AutoWindsong == true
        or placeCfg.AutoElfy == true
        or placeCfg.AutoSellFarmsAtWave == true
        or placeCfg.AutoSellAllAtWave == true
end

local function shouldMainEngineRun()
    return mainCfg.AutoJoin == true
        or mainCfg.AutoJoinOtherPortals == true
        or mainCfg.AutoDeletePortals == true
        or mainCfg.AutoClaimClearRewards == true
        or mainCfg.VoteLoseAtWave == true
        or mainCfg.AutoLeaveAtWave == true
        or mainCfg.AutoReplay == true
        or mainCfg.AutoNextStory == true
        or mainCfg.AutoNextRoom == true
        or mainCfg.AutoNextPortal == true
        or mainCfg.AutoLeave == true
end

local function scheduleAutoSave()
    if not metaCfg.AutoSave then return end
    S.saveRevision += 1
    local rev = S.saveRevision
    task.delay(0.6, function()
        if S.disposed or rev ~= S.saveRevision then return end
        saveConfigToDisk()
    end)
end

local function matchAvailable()
    local src = ReplicatedStorage:FindFirstChild("src")
    local endpoints = ReplicatedStorage:FindFirstChild("endpoints")
    return workspace:FindFirstChild("_BASES") ~= nil
        and workspace:FindFirstChild("_terrain") ~= nil
        and src and src:FindFirstChild("Loader") ~= nil
        and endpoints and endpoints:FindFirstChild("client_to_server") ~= nil
end

local function syncEnginesLive()
    -- Sync AutoMain automatically from Main / End-Match / Wave toggles
    local wantMain = shouldMainEngineRun()
    if AutoMain then
        if type(AutoMain.SetConfig) == "function" then
            pcall(AutoMain.SetConfig, mainCfg)
        end
        if wantMain and not S.mainRunning then
            local ok, err = pcall(AutoMain.Start, mainCfg)
            if ok then
                S.mainRunning = true
                showMessage("Main active")
            else
                warn("[AP UI] AutoMain start failed:", err)
                showMessage("Main error")
            end
        elseif not wantMain and S.mainRunning then
            pcall(AutoMain.Stop)
            S.mainRunning = false
            showMessage("Main stopped")
        elseif wantMain and S.mainRunning then
            showMessage("Main updated")
        end
        if UI.refreshMainBanner then pcall(UI.refreshMainBanner) end
    end

    -- Sync AutoPlacement automatically from Placement / Upgrade / Buff / Sell toggles
    local wantPlace = shouldPlaceEngineRun()
    if AutoPlace then
        if S.previewBusy then
            showMessage("Queued until preview ends")
            return
        end
        if wantPlace and not S.placeRunning then
            local ok, err = pcall(AutoPlace.Start, placeCfg)
            if ok then
                S.placeRunning = true
                showMessage(matchAvailable() and "Auto Play active" or "Waiting for match")
            else
                warn("[AP UI] AutoPlace start failed:", err)
                showMessage("Place error")
            end
        elseif not wantPlace and S.placeRunning then
            pcall(AutoPlace.Stop)
            S.placeRunning = false
            showMessage("Auto Play stopped")
        elseif wantPlace and S.placeRunning then
            if type(AutoPlace.SetConfig) == "function" then
                pcall(AutoPlace.SetConfig, placeCfg)
                showMessage("Config applied live")
            else
                S.restartRevision += 1
                local myRev = S.restartRevision
                showMessage("Updating engine…")
                task.delay(0.28, function()
                    if S.disposed or not S.placeRunning or myRev ~= S.restartRevision then return end
                    local ok, err = pcall(function()
                        AutoPlace.Stop()
                        AutoPlace.Start(placeCfg)
                    end)
                    if not ok then
                        S.placeRunning = false
                        showMessage("Restart failed")
                        warn("[AP UI] Restart failed:", err)
                    else
                        showMessage("Configuration applied")
                    end
                end)
            end
        end
    end
end

local function onConfigChanged(invalidateSummary)
    S.configRevision += 1
    if invalidateSummary then
        setSummary(nil)
        for _, view in pairs(slotViews) do
            if view.repaintPath then view.repaintPath() end
        end
    end
end

local function onConfigCommit(invalidateSummary)
    onConfigChanged(invalidateSummary)
    syncEnginesLive()
    scheduleAutoSave()
end

local function repaintAll()
    for _, fn in ipairs(repainters) do
        pcall(fn)
    end
end

-- Gesture Handling (Window Drag + Sliders)
local function gestureMatches(gesture, input)
    if not gesture then return false end
    if gesture.kind == "touch" then return input == gesture.input end
    return input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.MouseButton1
end

addConnection(UserInputService.InputChanged, function(input)
    if S.disposed or not S.activeGesture or not gestureMatches(S.activeGesture, input) then return end
    S.activeGesture.move(input.Position)
end)

addConnection(UserInputService.InputEnded, function(input)
    if not S.activeGesture then return end
    local isTouchEnd = S.activeGesture.kind == "touch" and input == S.activeGesture.input
    local isMouseEnd = S.activeGesture.kind == "mouse" and input.UserInputType == Enum.UserInputType.MouseButton1
    if isTouchEnd or isMouseEnd then
        local finished = S.activeGesture
        S.activeGesture = nil
        if finished.finish then finished.finish() end
    end
end)

local function capture(input, move, finish)
    if input.UserInputType ~= Enum.UserInputType.MouseButton1
        and input.UserInputType ~= Enum.UserInputType.Touch then return end
    if S.activeGesture and S.activeGesture.finish then S.activeGesture.finish() end
    S.activeGesture = {
        kind = input.UserInputType == Enum.UserInputType.Touch and "touch" or "mouse",
        input = input, move = move, finish = finish,
    }
    move(input.Position)
end

addConnection(header.InputBegan, function(input)
    if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
    local originPos = input.Position
    local start
    capture(input, function(pos)
        if S.disposed or not S.visible then return end
        local delta = pos - originPos
        if not start then
            if delta.Magnitude < 3 then return end
            if tweens[main] then layoutWindow() end
            cancelAnimation(windowScale)
            windowScale.Scale = 1
            start = main.AbsolutePosition - root.AbsolutePosition + Vector2.new(main.Size.X.Offset / 2, 0)
        end
        local position = clampWindowPosition(start.X + delta.X, start.Y + delta.Y, main.Size.X.Offset, main.Size.Y.Offset)
        S.windowPosition = Vector2.new(position.X.Offset, position.Y.Offset)
        main.Position = position
    end)
end)

-- Reusable Widget Builders
local function section(parent, heading, detail)
    local hasDetail = detail and detail ~= ""
    local box = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -2, 0, hasDetail and 43 or 36),
    }, parent)
    label(box, heading, { 4, 1, 1, -8, 0, 21 }, 14, C.text, BOLD)
    if hasDetail then
        label(box, detail, { 4, 22, 1, -8, 0, 17 }, 11, C.muted)
    end
    return box
end

local function controlCard(parent, height, flat)
    local card = new("Frame", {
        BackgroundColor3 = C.raised,
        BackgroundTransparency = flat and 1 or 0,
        BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, height),
    }, parent)
    if not flat then
        corner(card, 10)
        stroke(card)
    end
    return card
end

local function bindControlFeedback(control, outline, restingColor, flat)
    local hovered, focused, held = false, false, false
    local function repaint()
        if not control.Selectable then held = false end
        local color = restingColor
        if control.Selectable and (hovered or focused) then color = C.surfaceHover end
        if held then color = C.accentSurface end
        local background = { BackgroundColor3 = color }
        local border = { Color = focused and control.Selectable and C.focus or C.border }
        if flat then
            background.BackgroundTransparency = control.Selectable and (hovered or focused or held) and 0 or 1
            border.Transparency = focused and control.Selectable and 0 or 1
        end
        animate(control, background, held and 0.10 or 0.18)
        animate(outline, border, 0.18)
    end
    addConnection(control.MouseEnter, function()
        hovered = true
        repaint()
    end)
    addConnection(control.MouseLeave, function()
        hovered = false
        held = false
        repaint()
    end)
    addConnection(control.MouseButton1Down, function()
        held = true
        repaint()
    end)
    addConnection(control.MouseButton1Up, function()
        held = false
        repaint()
    end)
    addConnection(control.SelectionGained, function()
        focused = true
        repaint()
    end)
    addConnection(control.SelectionLost, function()
        focused = false
        repaint()
    end)
    addConnection(control:GetPropertyChangedSignal("Selectable"), repaint)
end

local function controlButton(parent, text, position, size, textSize)
    local control = button(parent, text, position, size, C.card, C.text, textSize)
    control.AutoButtonColor = false
    bindControlFeedback(control, stroke(control), C.card)
    return control
end

local function revealValue(value)
    cancelAnimation(value)
    value.TextTransparency = 0.34
    animate(value, { TextTransparency = 0 }, 0.24)
end

local function switchIndicator(parent, position, accent)
    local indicator = new("Frame", {
        BackgroundTransparency = 1,
        Position = position,
        Size = UDim2.fromOffset(80, 24),
    }, parent)
    local status = label(indicator, "", { 0, 0, 0, 30, 0, 24 }, 10, C.muted, BOLD)
    local track = new("Frame", {
        BackgroundColor3 = C.border,
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(32, 0),
        Size = UDim2.fromOffset(48, 24),
    }, indicator)
    corner(track, 20)
    local halo = stroke(track, accent, 1, 1)
    local dot = new("Frame", {
        BackgroundColor3 = C.muted,
        BorderSizePixel = 0,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Size = UDim2.fromOffset(16, 16),
        Position = UDim2.fromOffset(12, 12),
    }, track)
    corner(dot, 10)
    local lastState
    return function(on, animated)
        if lastState == on then return end
        lastState = on
        status.Text = on and "ON" or "OFF"
        local textColor = on and accent or C.muted
        local fillColor = on and accent or C.border
        local dotColor = on and C.onAccent or C.muted
        local dotPosition = UDim2.fromOffset(on and 36 or 12, 12)
        local haloFade = on and 0.6 or 1
        if animated then
            animate(status, { TextColor3 = textColor }, 0.19)
            animate(track, { BackgroundColor3 = fillColor }, 0.20)
            animate(halo, { Transparency = haloFade }, 0.23)
            animate(dot, { BackgroundColor3 = dotColor, Position = dotPosition }, 0.25)
        else
            cancelAnimation(status)
            cancelAnimation(track)
            cancelAnimation(halo)
            cancelAnimation(dot)
            status.TextColor3 = textColor
            track.BackgroundColor3 = fillColor
            halo.Transparency = haloFade
            dot.BackgroundColor3 = dotColor
            dot.Position = dotPosition
        end
    end
end

local function makeToggle(parent, title, description, read, write, opts)
    opts = opts or {}
    local compact = opts.compact == true
    local hasDescription = description and description ~= ""
    local row = new("TextButton", {
        Name = title,
        AutomaticSize = Enum.AutomaticSize.Y,
        AutoButtonColor = false,
        BackgroundColor3 = C.raised,
        BackgroundTransparency = compact and 1 or 0,
        BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, compact and 42 or 64),
        Text = title,
        TextTransparency = 1,
    }, parent)
    corner(row, 10)
    local outline = stroke(row, C.border, 1, compact and 1 or 0)
    local copyX = compact and 6 or 14
    local copyY = compact and (hasDescription and 5 or 12) or 9
    local copy = new("Frame", {
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(copyX, copyY),
        Size = UDim2.new(1, compact and -100 or -112, 0, 0),
    }, row)
    new("UIPadding", { PaddingBottom = UDim.new(0, compact and copyY or 9) }, copy)
    new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, copy)
    local heading = label(copy, title, { 0, 0, 1, 0, 0, 18 }, 13, C.text, BOLD)
    heading.AutomaticSize = Enum.AutomaticSize.Y
    heading.TextWrapped = true
    heading.TextTruncate = Enum.TextTruncate.None
    heading.TextYAlignment = Enum.TextYAlignment.Top
    if hasDescription then
        local note = label(copy, description, { 0, 0, 1, 0, 0, 15 }, 11, C.muted)
        note.LayoutOrder = 1
        note.AutomaticSize = Enum.AutomaticSize.Y
        note.TextWrapped = true
        note.TextTruncate = Enum.TextTruncate.None
        note.TextYAlignment = Enum.TextYAlignment.Top
    end
    local paintSwitch = switchIndicator(row, UDim2.new(1, compact and -86 or -94, 0.5, -12), opts.accent or C.purple)
    local function repaint(animated)
        paintSwitch(read() == true, animated)
    end

    bindControlFeedback(row, outline, C.raised, compact)
    repaint(false)
    table.insert(repainters, function() repaint(false) end)
    addConnection(row.Activated, function()
        local nextVal = not read()
        write(nextVal)
        repaint(true)
        if opts.onChange then opts.onChange(nextVal) end
        if opts.commit ~= false then
            onConfigCommit(opts.invalidateSummary == true)
        end
    end)
    return row, repaint
end

local function makeSlider(parent, title, lo, hi, step, read, write, formatValue, opts)
    opts = opts or {}
    local card = controlCard(parent, opts.height or 65, opts.flat)
    if not opts.hideTitle then
        label(card, title, { 14, 8, 1, -126, 0, 20 }, 13, C.text, BOLD)
    end
    local valueLabel = label(card, "", { 0, 8, 0, 114, 0, 20 }, 12, C.focus, BOLD, Enum.TextXAlignment.Right)
    valueLabel.Position = UDim2.new(1, -128, 0, 8)
    local back = new("Frame", {
        BackgroundColor3 = C.border, BorderSizePixel = 0,
        Position = UDim2.new(0, 20, 1, -17), Size = UDim2.new(1, -40, 0, 6),
    }, card)
    corner(back, 8)
    local fill = new("Frame", {
        BackgroundColor3 = opts.accent or C.purple, BorderSizePixel = 0,
        Size = UDim2.fromScale(0, 1),
    }, back)
    corner(fill, 8)
    local thumb = new("Frame", {
        BackgroundColor3 = C.text, BorderSizePixel = 0,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(16, 16),
    }, back)
    corner(thumb, 20)
    local hit = new("Frame", {
        BackgroundTransparency = 1, BorderSizePixel = 0, Active = true,
        Position = UDim2.new(0, 9, 1, -28), Size = UDim2.new(1, -18, 0, 28),
        ZIndex = 2,
    }, card)

    local function isEnabled()
        return not opts.isEnabled or opts.isEnabled()
    end
    local hovered = false
    local function emphasizeThumb(emphasized)
        local diameter = emphasized and 19 or 16
        animate(thumb, {
            Size = UDim2.fromOffset(diameter, diameter),
            BackgroundColor3 = emphasized and C.focus or C.text,
        }, 0.17)
    end
    local function paint()
        local value = read()
        local display = value
        if display == nil then display = opts.fallbackValue and opts.fallbackValue() or lo end
        local t = math.clamp((display - lo) / math.max(0.0001, hi - lo), 0, 1)
        fill.Size = UDim2.fromScale(t, 1)
        thumb.Position = UDim2.fromScale(t, 0.5)
        local enabled = isEnabled()
        valueLabel.Text = enabled and formatValue(display) or (opts.disabledText and opts.disabledText() or "Global")
        valueLabel.TextColor3 = enabled and C.focus or C.muted
        hit.Active = enabled
        if not enabled and hovered then
            hovered = false
            emphasizeThumb(false)
        end
        local opacity = enabled and 0 or 0.55
        fill.BackgroundTransparency = opacity
        thumb.BackgroundTransparency = opacity
    end
    paint()
    table.insert(repainters, paint)

    addConnection(hit.MouseEnter, function()
        if isEnabled() then
            hovered = true
            emphasizeThumb(true)
        end
    end)
    addConnection(hit.MouseLeave, function()
        if hovered then
            hovered = false
            emphasizeThumb(false)
        end
    end)
    addConnection(hit.InputBegan, function(input)
        if not isEnabled() then return end
        local changedDuring = false
        capture(input, function(pos)
            local w = math.max(1, back.AbsoluteSize.X)
            local ratio = math.clamp((pos.X - back.AbsolutePosition.X) / w, 0, 1)
            local value = lo + math.floor((ratio * (hi - lo)) / step + 0.5) * step
            value = math.clamp(value, lo, hi)
            value = tonumber(string.format("%.4f", value))
            if read() ~= value then
                write(value)
                changedDuring = true
                onConfigChanged(opts.invalidateSummary ~= false)
            end
            paint()
        end, function()
            if changedDuring then
                onConfigCommit(opts.invalidateSummary ~= false)
            end
        end)
    end)
    return card, paint
end

local function makeStepper(parent, caption, lo, hi, read, write, opts)
    opts = opts or {}
    local holder = new("Frame", {
        BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1),
    }, parent)
    label(holder, caption, { 0, 0, 1, 0, 0, 19 }, 11, C.muted, BOLD)
    local minus = controlButton(holder, "−", UDim2.fromOffset(0, 22), UDim2.fromOffset(34, 32), 16)
    local valueLbl = label(holder, tostring(read()), { 38, 22, 1, -76, 0, 32 }, 13, C.text, BOLD, Enum.TextXAlignment.Center)
    local plus = controlButton(holder, "+", UDim2.new(1, -34, 0, 22), UDim2.fromOffset(34, 32), 16)
    local function paint()
        local current = read()
        local value = tonumber(current) or lo
        valueLbl.Text = tostring(current)
        minus.Selectable = value > lo
        minus.TextColor3 = minus.Selectable and C.text or C.dim
        plus.Selectable = value < hi
        plus.TextColor3 = plus.Selectable and C.text or C.dim
    end
    paint()
    table.insert(repainters, paint)
    local function alter(delta)
        local updated = math.clamp((tonumber(read()) or lo) + delta, lo, hi)
        if updated ~= read() then
            write(updated)
            paint()
            revealValue(valueLbl)
            onConfigCommit(opts.invalidateSummary == true)
        end
    end
    addConnection(minus.Activated, function() alter(-1) end)
    addConnection(plus.Activated, function() alter(1) end)
    return holder, paint
end

local function makeSelectorCard(parent, title, subtitle, getLabel, onStep, opts)
    opts = opts or {}
    local compact = opts.compact == true
    local card = controlCard(parent, compact and 44 or 91, compact)
    local subLbl
    if compact then
        card.Name = title
        card.AutomaticSize = Enum.AutomaticSize.Y
        local copy = new("Frame", {
            AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
            Position = UDim2.fromOffset(6, subtitle and subtitle ~= "" and 5 or 12),
            Size = UDim2.new(0.43, -10, 0, 0),
        }, card)
        new("UIPadding", { PaddingBottom = UDim.new(0, 5) }, copy)
        new("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder }, copy)
        local heading = label(copy, title, { 0, 0, 1, 0, 0, 18 }, 13, C.text, BOLD)
        subLbl = label(copy, subtitle or "", { 0, 0, 1, 0, 0, 14 }, 11, C.muted)
        subLbl.LayoutOrder = 1
        subLbl.Visible = subLbl.Text ~= ""
        for _, copyLabel in ipairs({ heading, subLbl }) do
            copyLabel.AutomaticSize = Enum.AutomaticSize.Y
            copyLabel.TextWrapped = true
            copyLabel.TextTruncate = Enum.TextTruncate.None
        end
    else
        label(card, title, { 14, 7, 1, -28, 0, 21 }, 13, C.text, BOLD)
        subLbl = label(card, subtitle or "", { 14, 28, 1, -28, 0, 16 }, 11, C.muted)
    end

    local railHeight = compact and 36 or 34
    local buttonWidth = compact and 32 or 42
    local valueInset = compact and 35 or 50
    local rail = new("Frame", {
        BackgroundColor3 = compact and C.header or C.card, BorderSizePixel = 0,
        Position = compact and UDim2.new(0.43, 0, 0.5, -railHeight / 2) or UDim2.fromOffset(14, 47),
        Size = compact and UDim2.new(0.57, -6, 0, railHeight) or UDim2.new(1, -28, 0, railHeight),
    }, card)
    corner(rail, 8)
    stroke(rail)
    local buttonSize = UDim2.fromOffset(buttonWidth, railHeight)
    local prevBtn = controlButton(rail, "‹", UDim2.fromOffset(0, 0), buttonSize, 20)
    local valLbl = label(rail, tostring(getLabel()), { valueInset, 0, 1, -2 * valueInset, 0, railHeight }, 12, opts.color or C.focus, BOLD, Enum.TextXAlignment.Center)
    valLbl.TextWrapped = true
    local nextBtn = controlButton(rail, "›", UDim2.new(1, -buttonWidth, 0, 0), buttonSize, 20)
    if compact then
        rail.Name = "Choices"
        prevBtn.Name = "Previous"
        nextBtn.Name = "Next"
    end

    local function paint()
        valLbl.Text = tostring(getLabel())
    end
    table.insert(repainters, paint)
    local function stepValue(delta)
        local previous = valLbl.Text
        onStep(delta)
        paint()
        if valLbl.Text ~= previous then
            cancelAnimation(valLbl)
            valLbl.Position = UDim2.fromOffset(valueInset + delta * (compact and 3 or 6), 0)
            valLbl.TextTransparency = 0.34
            animate(valLbl, { Position = UDim2.fromOffset(valueInset, 0), TextTransparency = 0 }, 0.24)
        end
        if opts.commit ~= false then onConfigCommit(false) end
    end
    addConnection(prevBtn.Activated, function() stepValue(-1) end)
    addConnection(nextBtn.Activated, function() stepValue(1) end)
    return card, paint, subLbl
end

local function makeWaveRuleCard(parent, title, desc, readOn, writeOn, readWave, writeWave, minW, maxW)
    local card = controlCard(parent, 94)
    label(card, title, { 14, 7, 1, -28, 0, 21 }, 13, C.text, BOLD)
    local description = label(card, desc or "", { 14, 28, 1, -28, 0, 18 }, 11, C.muted)
    description.TextWrapped = true
    local waveBox = new("Frame", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(14, 52),
        Size = UDim2.new(1, -126, 0, 32),
    }, card)
    new("UISizeConstraint", { MaxSize = Vector2.new(152, 32) }, waveBox)
    local minus = controlButton(waveBox, "−", UDim2.fromOffset(0, 0), UDim2.fromOffset(32, 32), 16)
    local wVal = label(waveBox, "", { 33, 0, 1, -66, 0, 32 }, 11, C.focus, BOLD, Enum.TextXAlignment.Center)
    local plus = controlButton(waveBox, "+", UDim2.new(1, -32, 0, 0), UDim2.fromOffset(32, 32), 16)

    local switch = controlButton(card, title, UDim2.new(1, -104, 0, 52), UDim2.fromOffset(90, 32), 12)
    switch.Name = "Toggle rule"
    switch.TextTransparency = 1
    local paintSwitch = switchIndicator(switch, UDim2.fromOffset(5, 4), C.purple)

    local function paint(anim)
        local wave = readWave()
        wVal.Text = "Wave " .. tostring(wave)
        local value = tonumber(wave) or minW
        minus.Selectable = value > minW
        minus.TextColor3 = minus.Selectable and C.text or C.dim
        plus.Selectable = value < maxW
        plus.TextColor3 = plus.Selectable and C.text or C.dim
        paintSwitch(readOn() == true, anim)
    end
    paint(false)
    table.insert(repainters, function() paint(false) end)

    addConnection(switch.Activated, function()
        writeOn(not readOn())
        paint(true)
        onConfigCommit(false)
    end)
    local function bump(delta)
        local nxt = math.clamp((tonumber(readWave()) or minW) + delta, minW, maxW)
        if nxt ~= readWave() then
            writeWave(nxt)
            paint(false)
            revealValue(wVal)
            onConfigCommit(false)
        end
    end
    addConnection(minus.Activated, function() bump(-1) end)
    addConnection(plus.Activated, function() bump(1) end)
    return card
end

local function makeTextInputCard(parent, title, placeholder, read, write, opts)
    local compact = opts and opts.compact == true
    local card = controlCard(parent, compact and 64 or 77, compact)
    local inset = compact and 6 or 14
    label(card, title, { inset, compact and 0 or 7, 1, -2 * inset, 0, 21 }, 13, C.text, BOLD)
    local box = new("TextBox", {
        BackgroundColor3 = compact and C.header or C.card, BorderSizePixel = 0,
        Position = UDim2.fromOffset(inset, compact and 22 or 32), Size = UDim2.new(1, -2 * inset, 0, compact and 36 or 34),
        PlaceholderText = placeholder, PlaceholderColor3 = C.muted,
        Text = tostring(read() or ""), ClearTextOnFocus = false,
        TextColor3 = C.text, TextSize = 12, Font = FONT,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, card)
    if compact then
        card.Name = title
        box.Name = "Value"
    end
    corner(box, 8)
    local outline = stroke(box)
    new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, box)
    local function paint()
        if not box:IsFocused() then
            box.Text = tostring(read() or "")
        end
    end
    table.insert(repainters, paint)
    addConnection(box.Focused, function()
        animate(outline, { Color = C.focus }, 0.19)
        animate(box, { BackgroundColor3 = C.surfaceHover }, 0.19)
    end)
    addConnection(box.FocusLost, function()
        animate(outline, { Color = C.border }, 0.19)
        animate(box, { BackgroundColor3 = compact and C.header or C.card }, 0.19)
        local cleaned = tostring(box.Text or ""):match("^%s*(.-)%s*$") or ""
        box.Text = cleaned
        if read() ~= cleaned then
            write(cleaned)
            onConfigCommit(false)
        end
    end)
    return card, box
end

local function percent(v) return string.format("%d%%", math.floor((tonumber(v) or 0) * 100 + 0.5)) end
local function num2(v) return string.format("%.2f", tonumber(v) or 0) end
local function studs(v) return string.format("%.1f st", tonumber(v) or 0) end

local function refreshCatalog()
    if AutoMain and type(AutoMain.GetCatalog) == "function" then
        local ok, cat = pcall(AutoMain.GetCatalog)
        if ok and type(cat) == "table" then
            S.catalog = cat
        end
    end
    repaintAll()
    if UI.refreshMainBanner then pcall(UI.refreshMainBanner) end
end

local function refresh3DPreviewIfActive()
    if not S.preview3D or not AutoPlace or type(AutoPlace.ShowPreview3D) ~= "function" then return end
    if not matchAvailable() then
        showMessage("3D Preview: enter a match")
        return
    end
    task.spawn(function()
        local ok, res = pcall(AutoPlace.ShowPreview3D, placeCfg)
        enqueueUiTask(function()
            if ok and type(res) == "table" and not res.error then
                setSummary(res)
                showMessage("3D Preview: " .. tostring(res.plannedCount or 0) .. " spots")
            else
                showMessage("3D Preview failed")
            end
        end)
    end)
end

-- ============================================================================
-- TAB 1: MAIN & AUTO JOIN
-- ============================================================================
local function makeLobbySections(parent)
    local bar = new("Frame", {
        Name = "LobbyNavigation", BackgroundColor3 = C.card, BorderSizePixel = 0,
        Position = UDim2.fromOffset(8, 7), Size = UDim2.new(1, -16, 0, 44),
    }, parent)
    corner(bar, 10)
    stroke(bar)

    local position = UDim2.fromOffset(0, 54)
    local names = { "Stages", "Portals", "Results" }
    local buttons, pages = {}, {}
    local current = 1

    for i, name in ipairs(names) do
        local selected = i == current
        local tab = button(bar, name, UDim2.new((i - 1) / #names, 4, 0, 4), UDim2.new(1 / #names, -8, 1, -8),
            selected and C.accentSurface or C.card, selected and C.purple or C.muted, 13)
        tab.Name = name .. "Tab"
        addButtonFeedback(tab)
        buttons[i] = tab
        pages[i] = newTabScroll(parent, name, position, UDim2.new(1, 0, 1, -54), selected)

        addConnection(tab.Activated, function()
            if current == i then return end
            local previous = current
            current = i
            local outgoing, incoming = pages[previous], pages[i]
            local focused = UserInputService:GetFocusedTextBox()
            if focused and focused:IsDescendantOf(outgoing) then focused:ReleaseFocus() end
            outgoing.Visible = false
            cancelAnimation(outgoing)
            outgoing.Position = position
            incoming.Position = position + UDim2.fromOffset(i > previous and 15 or -15, 0)
            incoming.Visible = true
            animate(incoming, { Position = position }, 0.22)
            animate(buttons[previous], { BackgroundColor3 = C.card, TextColor3 = C.muted }, 0.20)
            animate(tab, { BackgroundColor3 = C.accentSurface, TextColor3 = C.purple }, 0.20)
        end)
    end

    local sideRail
    local function resizeNavigation()
        local size = parent.AbsoluteSize / windowScale.Scale
        local useSideRail = size.X >= 500 and size.Y < 180
        if useSideRail == sideRail then return end
        sideRail = useSideRail
        local scrollSize
        if sideRail then
            bar.Size = UDim2.new(0, 92, 1, -14)
            position = UDim2.fromOffset(104, 0)
            scrollSize = UDim2.new(1, -104, 1, 0)
        else
            bar.Size = UDim2.new(1, -16, 0, 44)
            position = UDim2.fromOffset(0, 54)
            scrollSize = UDim2.new(1, 0, 1, -54)
        end
        for i, tab in ipairs(buttons) do
            local fraction = (i - 1) / #names
            tab.Position = sideRail and UDim2.new(0, 4, fraction, 4) or UDim2.new(fraction, 4, 0, 4)
            tab.Size = sideRail and UDim2.new(1, -8, 1 / #names, -8) or UDim2.new(1 / #names, -8, 1, -8)
            local scroll = pages[i]
            cancelAnimation(scroll)
            scroll.Position = position
            scroll.Size = scrollSize
        end
    end
    addConnection(parent:GetPropertyChangedSignal("AbsoluteSize"), resizeNavigation)
    resizeNavigation()

    return pages[1], pages[2], pages[3]
end

local function makeLobbyColumns(parent)
    local grid = new("Frame", {
        Name = "LobbyColumns", BackgroundTransparency = 1,
        Size = UDim2.new(1, -2, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
    }, parent)
    local layout = new("UIListLayout", {
        Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder,
    }, grid)
    local columns = {}
    for i = 1, 2 do
        local column = new("Frame", {
            Name = "Column" .. i, BackgroundTransparency = 1, LayoutOrder = i,
            Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        }, grid)
        new("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, column)
        columns[i] = column
    end
    local wide
    local function resizeColumns()
        local width = math.round(grid.AbsoluteSize.X / windowScale.Scale)
        local twoColumns = width >= 554
        if wide == twoColumns then return end
        wide = twoColumns
        layout.FillDirection = wide and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical
        for _, column in ipairs(columns) do
            column.Size = wide and UDim2.new(0.5, -5, 0, 0) or UDim2.new(1, 0, 0, 0)
        end
    end
    addConnection(grid:GetPropertyChangedSignal("AbsoluteSize"), resizeColumns)
    resizeColumns()
    return columns[1], columns[2]
end

local function makeLobbyGroup(parent, name, title)
    local group = new("Frame", {
        Name = name, BackgroundColor3 = C.card, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
    }, parent)
    corner(group, 11)
    stroke(group)
    new("UIPadding", {
        PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10),
        PaddingTop = UDim.new(0, 9), PaddingBottom = UDim.new(0, 9),
    }, group)
    new("UIListLayout", {
        Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder,
    }, group)
    local heading = label(group, title, { 0, 0, 1, 0, 0, 23 }, 14, C.text, BOLD)
    heading.Name = "GroupTitle"
    heading.LayoutOrder = -2
    new("Frame", {
        BackgroundColor3 = C.border, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1),
        LayoutOrder = -1,
    }, group)
    return group
end

local function buildMainTab()
    local stages, portals, results = makeLobbySections(tabPages[1])
    local compact = { compact = true }
    local modeNames = { DailyChallenge = "Daily Challenge", Mansion = "Infinity Mansion" }

    local function modeName(mode)
        return modeNames[mode] or tostring(mode)
    end

    local function configToggle(parent, title, description, key)
        return makeToggle(parent, title, description,
            function() return mainCfg[key] end,
            function(v) mainCfg[key] = v end,
            compact)
    end

    local statusCard = new("Frame", {
        Name = "LobbyStatus", BackgroundColor3 = C.accentSurface, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 82),
    }, stages)
    corner(statusCard, 12)
    stroke(statusCard, C.purple, 1, 0.62)
    local mainStateLbl = label(statusCard, "Checking lobby status…", { 14, 9, 1, -143, 0, 25 }, 13, C.text, BOLD)
    local refreshCatBtn = button(statusCard, "Refresh catalog", UDim2.new(1, -119, 0, 9), UDim2.fromOffset(107, 30), C.raised, C.text, 12)
    refreshCatBtn.Name = "RefreshCatalog"
    stroke(refreshCatBtn, C.purple, 1, 0.64)
    addButtonFeedback(refreshCatBtn)
    local mainModeLbl = label(statusCard, "Mode: —", { 14, 39, 1, -28, 0, 18 }, 12, C.purple, BOLD)
    local mainDetailLbl = label(statusCard, "Target: —", { 14, 57, 1, -28, 0, 21 }, 12, C.muted)
    mainDetailLbl.TextWrapped = true
    mainDetailLbl.TextYAlignment = Enum.TextYAlignment.Top
    addConnection(refreshCatBtn.Activated, function()
        refreshCatalog()
        showMessage("Catalog refreshed")
    end)

    local function getWorldListForMode()
        local cat = S.catalog
        if not cat then return {} end
        if mainCfg.ModeKind == "Story" then return cat.StoryWorlds or {} end
        if mainCfg.ModeKind == "Legend" then return cat.LegendWorlds or {} end
        if mainCfg.ModeKind == "Raid" then return cat.RaidWorlds or {} end
        if mainCfg.ModeKind == "Artifact" then return cat.ArtifactLevels or {} end
        return {}
    end

    local function currentWorldEntry()
        local list = getWorldListForMode()
        for idx, item in ipairs(list) do
            if item.id == mainCfg.WorldId or item.id == mainCfg.LevelId then
                return item, idx, list
            end
        end
        return list[1], 1, list
    end

    UI.refreshMainBanner = function()
        local st = AutoMain and type(AutoMain.GetStatus) == "function" and select(2, pcall(AutoMain.GetStatus)) or nil
        local check = AutoMain and type(AutoMain.DryCheck) == "function" and select(2, pcall(AutoMain.DryCheck, mainCfg)) or nil
        local where = type(st) == "table" and (st.isLobby and "Lobby" or "Match")
        local status = (type(st) == "table" and st.status) or (AutoMain and "Idle" or "Engine unavailable")
        mainStateLbl.Text = where and (where .. "  ·  " .. tostring(status)) or tostring(status)
        local portalsN = (S.catalog and S.catalog.OwnedPortals and #S.catalog.OwnedPortals) or 0
        local mode = mainCfg.ModeKind
        local targetId = (type(check) == "table" and check.levelId) or mainCfg.WorldId or "—"
        if mode == "Mansion" then
            targetId = "Room " .. tostring((mainCfg.JoinLastRoom and type(check) == "table" and check.furthestRoom) or mainCfg.MansionRoom)
        elseif mode == "Portal" then
            targetId = (type(check) == "table" and check.portal and (check.portal.name .. " T" .. tostring(check.portal.tier))) or "Auto-select portal"
        elseif mode == "Challenge" or mode == "DailyChallenge" then
            targetId = modeName(mode)
        end
        mainModeLbl.Text = string.format("%s  ·  %d %s", modeName(mode), portalsN, portalsN == 1 and "portal" or "portals")
        mainDetailLbl.Text = "Target: " .. tostring(targetId)
    end

    local stageLeft, stageRight = makeLobbyColumns(stages)
    local target = makeLobbyGroup(stageLeft, "StageTarget", "Stage target")
    local join = makeLobbyGroup(stageRight, "LobbyBehavior", "Joining")
    local actions = makeLobbyGroup(stageRight, "LobbyActions", "Lobby actions")

    makeSelectorCard(target, "Join Mode", nil, function()
        return modeName(mainCfg.ModeKind)
    end, function(delta)
        local idx = 1
        for i, m in ipairs(MODES) do if m == mainCfg.ModeKind then idx = i break end end
        idx = ((idx - 1 + delta) % #MODES) + 1
        mainCfg.ModeKind = MODES[idx]
        local list = getWorldListForMode()
        if list[1] then
            if mainCfg.ModeKind == "Artifact" then
                mainCfg.LevelId = list[1].id
            else
                mainCfg.WorldId = list[1].id
                mainCfg.LevelId = ""
            end
        end
        repaintAll()
        UI.refreshMainBanner()
    end, compact)
    configToggle(target, "Auto Join", "Join the selected activity", "AutoJoin")

    local world = makeSelectorCard(target, "World / Stage", nil, function()
        local item = currentWorldEntry()
        return item and item.name or tostring(mainCfg.WorldId)
    end, function(delta)
        local _, idx, list = currentWorldEntry()
        if #list == 0 then return end
        idx = ((idx - 1 + delta) % #list) + 1
        if mainCfg.ModeKind == "Artifact" then
            mainCfg.LevelId = list[idx].id
        else
            mainCfg.WorldId = list[idx].id
            mainCfg.LevelId = ""
        end
        UI.refreshMainBanner()
    end, compact)
    local act = makeSelectorCard(target, "Act", nil, function()
        return "Act " .. tostring(mainCfg.Act)
    end, function(delta)
        local item = currentWorldEntry()
        local maxAct = (item and item.acts) or 6
        mainCfg.Act = math.clamp((tonumber(mainCfg.Act) or 1) + delta, 1, maxAct)
        UI.refreshMainBanner()
    end, compact)
    local room = makeSelectorCard(target, "Room", nil, function()
        return tostring(mainCfg.MansionRoom)
    end, function(delta)
        mainCfg.MansionRoom = math.clamp((tonumber(mainCfg.MansionRoom) or 1) + delta, 1, 200)
        UI.refreshMainBanner()
    end, compact)
    local difficulty = makeSelectorCard(target, "Difficulty", nil, function()
        return mainCfg.ModeKind == "Mansion" and mainCfg.MansionDifficulty or mainCfg.Difficulty
    end, function(delta)
        local cur = mainCfg.ModeKind == "Mansion" and mainCfg.MansionDifficulty or mainCfg.Difficulty
        local idx = 1
        for i, d in ipairs(DIFFS) do if d == cur then idx = i break end end
        idx = ((idx - 1 + delta) % #DIFFS) + 1
        if mainCfg.ModeKind == "Mansion" then
            mainCfg.MansionDifficulty = DIFFS[idx]
        else
            mainCfg.Difficulty = DIFFS[idx]
        end
    end, compact)

    local latestAct = configToggle(target, "Latest Story Act", nil, "JoinLastAct")
    local latestRoom = configToggle(target, "Latest Mansion Room", nil, "JoinLastRoom")
    makeTextInputCard(target, "Level ID Override", "Blank uses the stage selection",
        function() return mainCfg.LevelId end,
        function(v) mainCfg.LevelId = v end,
        compact)

    configToggle(join, "Auto Start Lobby", nil, "AutoStartLobby")
    configToggle(join, "Friends Only", nil, "FriendsOnly")
    configToggle(join, "Matchmaking", nil, "FindMatch")
    local skipOnJoin = configToggle(join, "Skip World on Join", nil, "WorldSkip")

    local function showStageFields()
        local mode = mainCfg.ModeKind
        local mansion = mode == "Mansion"
        local usesPortal = mode == "Portal"
        local artifact = mode == "Artifact"
        world.Visible = not (mansion or usesPortal or mode == "Challenge" or mode == "DailyChallenge")
        act.Visible = world.Visible
        room.Visible = mansion
        difficulty.Visible = not (usesPortal or artifact)
        latestAct.Visible = mode == "Story"
        latestRoom.Visible = mansion
        skipOnJoin.Visible = mode == "Story"
    end
    table.insert(repainters, showStageFields)
    showStageFields()

    local quickRow = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -2, 0, 38) }, actions)
    local skipWorldBtn = button(quickRow, "Skip world now", UDim2.fromOffset(0, 0), UDim2.new(0.5, -4, 1, 0), C.raised, C.text, 12)
    skipWorldBtn.Name = "SkipWorld"
    stroke(skipWorldBtn)
    addButtonFeedback(skipWorldBtn)
    local retLobbyBtn = button(quickRow, "Return to lobby", UDim2.new(0.5, 4, 0, 0), UDim2.new(0.5, -4, 1, 0), C.raised, C.gold, 12)
    retLobbyBtn.Name = "ReturnToLobby"
    stroke(retLobbyBtn)
    addButtonFeedback(retLobbyBtn)
    addConnection(skipWorldBtn.Activated, function()
        if AutoMain and type(AutoMain.TriggerWorldSkip) == "function" then
            local ok, res = AutoMain.TriggerWorldSkip(mainCfg.WorldId)
            showMessage(ok and ("WorldSkip: " .. tostring(mainCfg.WorldId)) or ("WorldSkip err: " .. tostring(res)))
        else
            showMessage("AutoMain unavailable")
        end
    end)
    addConnection(retLobbyBtn.Activated, function()
        if AutoMain and type(AutoMain.TriggerReturnLobby) == "function" then
            AutoMain.TriggerReturnLobby()
            showMessage("Returning to Lobby…")
        else
            showMessage("AutoMain unavailable")
        end
    end)

    local function tierSelector(parent, title, description, key)
        makeSelectorCard(parent, title, description, function()
            return "T" .. tostring(mainCfg[key])
        end, function(delta)
            mainCfg[key] = math.clamp((tonumber(mainCfg[key]) or 0) + delta, 0, 25)
        end, compact)
    end

    local portalsLeft, portalsRight = makeLobbyColumns(portals)
    local owned = makeLobbyGroup(portalsLeft, "OwnedPortals", "Owned portals")
    local public = makeLobbyGroup(portalsRight, "PublicPortals", "Public portals")
    local cleanup = makeLobbyGroup(portalsRight, "PortalCleanup", "Inventory cleanup")
    configToggle(owned, "Pick Highest Tier First", nil, "PortalHighFirst")
    tierSelector(owned, "Min Tier", "0 = any tier", "PortalMinTier")
    tierSelector(owned, "Max Tier", "0 = unlimited", "PortalMaxTier")
    makeTextInputCard(owned, "Name / ID Filter", "Blank matches any portal",
        function() return mainCfg.PortalItemFilter end,
        function(v) mainCfg.PortalItemFilter = v end,
        compact)
    configToggle(public, "Auto Join Other Portals", nil, "AutoJoinOtherPortals")
    tierSelector(public, "Min Tier", "0 = any tier", "JoinMinTier")
    tierSelector(public, "Max Tier", "0 = unlimited", "JoinMaxTier")
    configToggle(cleanup, "Auto Delete Portals", nil, "AutoDeletePortals")
    tierSelector(cleanup, "Max Tier to Delete", "0 = no tier rule", "PortalDeleteMaxTier")

    local resultsLeft, resultsRight = makeLobbyColumns(results)
    local continueRun = makeLobbyGroup(resultsLeft, "ContinueRun", "Continue the run")
    local finish = makeLobbyGroup(resultsRight, "FinishMatch", "Return to lobby")
    local rewards = makeLobbyGroup(resultsRight, "FirstClearRewards", "First-clear rewards")
    configToggle(continueRun, "Next Story Act", nil, "AutoNextStory")
    configToggle(continueRun, "Next Mansion Room", nil, "AutoNextRoom")
    configToggle(continueRun, "Next Portal", nil, "AutoNextPortal")
    configToggle(continueRun, "Auto Replay", nil, "AutoReplay")
    configToggle(finish, "Auto Leave After Match", nil, "AutoLeave")
    configToggle(rewards, "Claim First-Clear Rewards", "Claims in the lobby", "AutoClaimClearRewards")
end

-- ============================================================================
-- TAB 2: PLACEMENT
-- ============================================================================
local function toggle3DPreview(forceOn)
    if forceOn == false or (forceOn == nil and S.preview3D) then
        S.preview3D = false
        placeCfg.Preview3D = false
        if AutoPlace and type(AutoPlace.ClearPreview3D) == "function" then
            pcall(AutoPlace.ClearPreview3D)
        end
        updateFooterButtons()
        showMessage("3D markers cleared")
        return
    end
    if not AutoPlace or type(AutoPlace.ShowPreview3D) ~= "function" then
        showMessage("3D Preview unavailable")
        return
    end
    if not matchAvailable() then
        showMessage("3D Preview: enter a match")
        return
    end
    S.preview3D = true
    placeCfg.Preview3D = true
    updateFooterButtons()
    showMessage("Rendering 3D markers…")
    refresh3DPreviewIfActive()
end

local function buildPlacementTab()
    local page = tabPages[2]
    section(page, "Unit placement", "Adjust where units are placed and how far apart they sit.")

    makeToggle(page, "Auto Place Units", "Automatically scan map & place units using settings below",
        function() return placeCfg.AutoPlace end,
        function(v) placeCfg.AutoPlace = v end)

    -- 3D Map Preview Card
    local p3dCard = new("Frame", {
        Name = "PlacementPreviewActions", BackgroundColor3 = C.card, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 94),
    }, page)
    corner(p3dCard, 10)
    stroke(p3dCard)
    label(p3dCard, "3D spot preview", { 12, 8, 1, -24, 0, 20 }, 14, C.text, BOLD)
    label(p3dCard, "Mark available placement spots on the map", { 12, 29, 1, -24, 0, 16 }, 11, C.muted)
    local p3dBtn = button(p3dCard, "Show markers", UDim2.fromOffset(12, 50), UDim2.fromOffset(109, 32), C.accentSurface, C.purple, 12)
    stroke(p3dBtn, C.purple, 1, 0.6)
    local clear3dBtn = button(p3dCard, "Clear", UDim2.fromOffset(129, 50), UDim2.fromOffset(60, 32), C.raised, C.text, 12)
    stroke(clear3dBtn)

    addConnection(p3dBtn.Activated, function() toggle3DPreview(true) end)
    addConnection(clear3dBtn.Activated, function() toggle3DPreview(false) end)

    for _, entry in ipairs({
        { "Place Farms", "Include economy units", "PlaceFarms" },
        { "Farms Before Attackers", "Prioritize farm placement", "FarmsBeforeAttackers" },
        { "Prefer Hill for Hybrids", "Use hill surfaces when suitable", "HybridPreferHill" },
        { "Face Road", "Orient attackers toward the path", "FaceRoad" },
    }) do
        makeToggle(page, entry[1], entry[2],
            function() return placeCfg[entry[3]] end,
            function(v) placeCfg[entry[3]] = v end,
            { invalidateSummary = true })
    end

    for _, spec in ipairs({
        { "Target Path Position", "TargetPathPos", 0, 1, 0.01, percent },
        { "Search Radius", "AreaRadius", 6, 40, 1, function(v) return tostring(math.floor(v)) .. " st" end },
        { "Unit Gap", "UnitGap", 1.5, 3.0, 0.01, num2 },
        { "Farm Gap", "FarmGap", 2.0, 4.0, 0.05, num2 },
        { "Place Delay", "PlaceDelay", 0.1, 1.5, 0.05, function(v) return num2(v) .. "s" end },
        { "Spot Step", "SpotStep", 1, 4, 0.5, studs },
        { "Minimum Road Offset", "MinRoadOffset", 1, 8, 0.25, studs },
    }) do
        makeSlider(page, spec[1], spec[3], spec[4], spec[5],
            function() return placeCfg[spec[2]] end,
            function(v) placeCfg[spec[2]] = v end,
            spec[6],
            { invalidateSummary = true })
    end
end

-- ============================================================================
-- TAB 3: MATCH, BUFFS & UPGRADE
-- ============================================================================
local function buildMatchTab()
    local page = tabPages[3]
    section(page, "Match & upgrades", "Manage wave votes and automatic unit upgrades.")

    for _, entry in ipairs({
        { "Auto Start", "Automatically vote to start matches", "AutoStart" },
        { "Auto Skip", "Automatically skip eligible waves", "AutoSkip" },
        { "Auto Upgrade", "Spend Yen to upgrade placed units", "AutoUpgrade" },
        { "Upgrade Farms First", "Prefer affordable farm upgrades", "UpgradeFarmsFirst" },
    }) do
        makeToggle(page, entry[1], entry[2],
            function() return placeCfg[entry[3]] end,
            function(v) placeCfg[entry[3]] = v end)
    end

    makeSlider(page, "Tick Interval", 0.1, 1.0, 0.05,
        function() return placeCfg.TickInterval end,
        function(v) placeCfg.TickInterval = v end,
        function(v) return num2(v) .. "s" end,
        { invalidateSummary = false })

    -- No-Upgrade Unit IDs Chips
    local noUpgradeBox = new("Frame", {
        Name = "ExcludedUpgrades", BackgroundColor3 = C.card, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 132),
    }, page)
    corner(noUpgradeBox, 10)
    stroke(noUpgradeBox)
    label(noUpgradeBox, "Skip upgrades for these units", { 12, 8, 1, -24, 0, 22 }, 14, C.text, BOLD)
    label(noUpgradeBox, "Separate unit IDs with commas or spaces", { 12, 32, 1, -24, 0, 16 }, 11, C.muted)
    local idInput = new("TextBox", {
        Name = "UnitIds", BackgroundColor3 = C.raised, BorderSizePixel = 0,
        Position = UDim2.fromOffset(12, 53), Size = UDim2.new(1, -24, 0, 34),
        PlaceholderText = "Type IDs and press Enter",
        PlaceholderColor3 = C.muted, Text = "", ClearTextOnFocus = false,
        TextColor3 = C.text, TextSize = 12, Font = FONT,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, noUpgradeBox)
    corner(idInput, 8)
    local inputBorder = stroke(idInput)
    addConnection(idInput.Focused, function() inputBorder.Color = C.focus end)
    new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, idInput)
    local chipStrip = new("ScrollingFrame", {
        BackgroundTransparency = 1, BorderSizePixel = 0,
        Position = UDim2.fromOffset(12, 94), Size = UDim2.new(1, -24, 0, 31),
        ScrollBarThickness = 3, ScrollBarImageColor3 = C.purple, ScrollingDirection = Enum.ScrollingDirection.X,
        CanvasSize = UDim2.fromOffset(0, 0), AutomaticCanvasSize = Enum.AutomaticSize.X,
    }, noUpgradeBox)
    new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, chipStrip)
    local noIdsLabel = label(noUpgradeBox, "No unit IDs excluded", { 12, 94, 1, -24, 0, 26 }, 11, C.muted)

    local function repaintChips()
        for _, conn in ipairs(chipConnections) do conn:Disconnect() end
        table.clear(chipConnections)
        for _, child in ipairs(chipStrip:GetChildren()) do
            if child:IsA("TextButton") then child:Destroy() end
        end
        local ids = {}
        for id, yes in pairs(placeCfg.NoUpgradeIds) do
            if yes then table.insert(ids, id) end
        end
        table.sort(ids)
        noIdsLabel.Visible = #ids == 0
        for _, id in ipairs(ids) do
            local chip = button(chipStrip, id .. "  ×", UDim2.fromOffset(0, 0),
                UDim2.fromOffset(math.max(52, 24 + #id * 7), 26), C.accentSurface, C.purple, 11)
            table.insert(chipConnections, chip.Activated:Connect(function()
                placeCfg.NoUpgradeIds[id] = nil
                repaintChips()
                onConfigCommit(false)
            end))
        end
    end
    repaintChips()
    table.insert(repainters, repaintChips)

    addConnection(idInput.FocusLost, function()
        inputBorder.Color = C.border
        local altered = false
        for id in idInput.Text:lower():gmatch("[%w_%-]+") do
            if not placeCfg.NoUpgradeIds[id] then
                placeCfg.NoUpgradeIds[id] = true
                altered = true
            end
        end
        idInput.Text = ""
        if altered then
            repaintChips()
            onConfigCommit(false)
        end
    end)

    -- Auto Buffs Section
    section(page, "Auto buffs", "Cast support abilities and space out repeated buffs.")
    for _, entry in ipairs({
        { "Auto Commander (Erwin)", "Auto-cast Erwin / Commander buff", "AutoCommander" },
        { "Auto Windsong (Wendy)", "Auto-cast Wendy / Wenda buff", "AutoWindsong" },
        { "Auto Elfy (Sylph)", "Auto-cast Leafa_evolved / Elfy buff", "AutoElfy" },
    }) do
        makeToggle(page, entry[1], entry[2],
            function() return placeCfg[entry[3]] end,
            function(v) placeCfg[entry[3]] = v end,
            { accent = C.cyan })
    end

    makeSlider(page, "Buff Check Interval", 0.3, 3.0, 0.1,
        function() return placeCfg.BuffInterval end,
        function(v) placeCfg.BuffInterval = v end,
        function(v) return string.format("%.1fs", v) end,
        { invalidateSummary = false, accent = C.cyan })

    makeSlider(page, "Multi-Buffer Stagger Delay", 0, 30, 0.5,
        function() return placeCfg.BuffStaggerDelay end,
        function(v) placeCfg.BuffStaggerDelay = v end,
        function(v) return string.format("%.1fs", v) end,
        { invalidateSummary = false, accent = C.cyan })

    -- Wave Triggers Section
    section(page, "Wave triggers", "Choose the wave that triggers each action.")
    makeWaveRuleCard(page, "Auto Sell Farms @ Wave", "Sell farm units once wave reached",
        function() return placeCfg.AutoSellFarmsAtWave end,
        function(v) placeCfg.AutoSellFarmsAtWave = v end,
        function() return placeCfg.SellFarmsWave end,
        function(v) placeCfg.SellFarmsWave = v end, 1, 100)

    makeWaveRuleCard(page, "Auto Sell All @ Wave", "Sell all owned units at target wave",
        function() return placeCfg.AutoSellAllAtWave end,
        function(v) placeCfg.AutoSellAllAtWave = v end,
        function() return placeCfg.SellAllWave end,
        function(v) placeCfg.SellAllWave = v end, 1, 100)

    makeWaveRuleCard(page, "Vote to End at Wave", "Vote to lose once the wave is reached",
        function() return mainCfg.VoteLoseAtWave end,
        function(v) mainCfg.VoteLoseAtWave = v end,
        function() return mainCfg.VoteLoseWave end,
        function(v) mainCfg.VoteLoseWave = v end, 1, 100)

    makeWaveRuleCard(page, "Auto Leave @ Wave", "Return to Lobby at target wave",
        function() return mainCfg.AutoLeaveAtWave end,
        function(v) mainCfg.AutoLeaveAtWave = v end,
        function() return mainCfg.LeaveWave end,
        function(v) mainCfg.LeaveWave = v end, 1, 100)
end

-- ============================================================================
-- TAB 4: UNIT SLOTS (1-6)
-- ============================================================================
local function readEquipped()
    local src = ReplicatedStorage:FindFirstChild("src")
    local loaderModule = src and src:FindFirstChild("Loader")
    if not loaderModule then return nil, "Unavailable in lobby / loading" end
    local okLoader, Loader = pcall(require, loaderModule)
    if not okLoader or type(Loader) ~= "table" then return nil, "Loader unavailable" end
    local okSvc, svc = pcall(Loader.load_client_service, nil, "UnitCollectionServiceClient")
    local okData, units = pcall(Loader.load_data, nil, "Units")
    if not okData or type(units) ~= "table" then
        local dataModule = src:FindFirstChild("Data") and src.Data:FindFirstChild("Units")
        if dataModule then
            local ok, result = pcall(require, dataModule)
            if ok then units = result end
        end
    end
    if not okSvc or type(svc) ~= "table" or type(units) ~= "table" then
        return nil, "Units not loaded (lobby / loading)"
    end
    if type(svc.get_equipped_units) ~= "function" or type(svc.get_equipped_unit_by_uuid) ~= "function" then
        return nil, "Equipped-unit API unavailable"
    end
    local okEquipped, equipped = pcall(svc.get_equipped_units)
    if not okEquipped or type(equipped) ~= "table" then return nil, "Loadout unavailable" end

    local result = {}
    for key, uuid in pairs(equipped) do
        local slot = tonumber(key)
        if slot and slot >= 1 and slot <= 6 then
            local okRec, rec = pcall(svc.get_equipped_unit_by_uuid, uuid)
            if okRec and type(rec) == "table" then
                local id = rec.unit_id
                local def = id and units[id]
                local info = type(def) == "table" and def or {}
                local name = info.name or info.display_name or info.unit_name or rec.name or id or "Unknown Unit"
                local tag = (info.farm_amount ~= nil or info._NO_ATTACKS_UNIT == true) and "FARM"
                    or (info.hill_unit and "HILL")
                    or (info.hybrid_placement and "HYBRID") or "GROUND"
                result[slot] = { name = tostring(name), id = tostring(id or ""), tag = tag }
            end
        end
    end
    return result, nil
end

local function buildSlotsTab()
    local page = tabPages[4]
    section(page, "Unit slots", "Set placement order, limits and targeting per slot.")
    local loadoutStatus = new("Frame", {
        Name = "LoadoutStatus", BackgroundColor3 = C.accentSurface, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 38),
    }, page)
    corner(loadoutStatus, 9)
    UI.slotServiceLabel = label(loadoutStatus, "Checking loadout…", { 12, 0, 1, -24, 1, 0 }, 12, C.purple, BOLD)

    for slot = 1, 6 do
        local card = new("Frame", {
            Name = "UnitSlot" .. slot, BackgroundColor3 = C.card, BorderSizePixel = 0,
            Size = UDim2.new(1, -2, 0, 270),
        }, page)
        corner(card, 11)
        stroke(card)
        local nameLabel = label(card, "Slot " .. slot, { 12, 7, 1, -104, 0, 28 }, 14, C.text, BOLD)
        local tag = new("TextLabel", {
            BackgroundColor3 = C.raised, BorderSizePixel = 0,
            Position = UDim2.new(1, -86, 0, 10), Size = UDim2.fromOffset(74, 23),
            Font = BOLD, TextColor3 = C.muted, TextSize = 11, Text = "Checking",
        }, card)
        corner(tag, 6)
        new("Frame", {
            BackgroundColor3 = C.border, BorderSizePixel = 0,
            Position = UDim2.fromOffset(12, 43), Size = UDim2.new(1, -24, 0, 1),
        }, card)

        label(card, "Slot status", { 12, 52, 0.5, -17, 0, 17 }, 12, C.muted, BOLD)
        local enableTrack = button(card, "", UDim2.fromOffset(12, 73), UDim2.new(0.5, -18, 0, 34), C.accentSurface)
        local enabledBorder = stroke(enableTrack)
        local function paintEnabled(anim)
            local on = placeCfg.SlotEnabled[slot] ~= false
            local background = on and C.accentSurface or C.raised
            local foreground = on and C.purple or C.muted
            enableTrack.Text = on and "Enabled" or "Disabled"
            enabledBorder.Color = on and C.purple or C.border
            enabledBorder.Transparency = on and 0.57 or 0
            if anim then
                animate(enableTrack, { BackgroundColor3 = background, TextColor3 = foreground })
            else
                enableTrack.BackgroundColor3 = background
                enableTrack.TextColor3 = foreground
            end
        end
        paintEnabled(false)
        table.insert(repainters, function() paintEnabled(false) end)
        addConnection(enableTrack.Activated, function()
            placeCfg.SlotEnabled[slot] = not (placeCfg.SlotEnabled[slot] ~= false)
            paintEnabled(true)
            onConfigCommit(true)
        end)

        local orderHolder = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 117), Size = UDim2.new(0.5, -18, 0, 56) }, card)
        makeStepper(orderHolder, "Placement order", 1, 6,
            function() return placeCfg.SlotOrder[slot] or slot end,
            function(v) placeCfg.SlotOrder[slot] = v end,
            { invalidateSummary = true })

        local limitHolder = new("Frame", { BackgroundTransparency = 1, Position = UDim2.new(0.5, 6, 0, 117), Size = UDim2.new(0.5, -18, 0, 56) }, card)
        makeStepper(limitHolder, "Unit limit", 1, 6,
            function() return placeCfg.SlotLimit[slot] or 6 end,
            function(v) placeCfg.SlotLimit[slot] = v end,
            { invalidateSummary = true })

        -- Target Priority Cycle
        local targetLabel = label(card, "Target priority", { 0, 52, 0.5, -18, 0, 17 }, 12, C.muted, BOLD)
        targetLabel.Position = UDim2.new(0.5, 6, 0, 52)
        local targetBtn = button(card, "Default", UDim2.new(0.5, 6, 0, 73), UDim2.new(0.5, -18, 0, 34), C.raised, C.purple, 12)
        stroke(targetBtn)
        local function paintTarget()
            local cur = placeCfg.SlotTarget[slot] or "Default"
            targetBtn.Text = cur .. "  ›"
            targetBtn.TextColor3 = cur == "Default" and C.text or C.purple
        end
        paintTarget()
        table.insert(repainters, paintTarget)
        addConnection(targetBtn.Activated, function()
            local cur = placeCfg.SlotTarget[slot] or "Default"
            local idx = 1
            for i, t in ipairs(TARGETS) do if t == cur then idx = i break end end
            idx = (idx % #TARGETS) + 1
            placeCfg.SlotTarget[slot] = TARGETS[idx] == "Default" and nil or TARGETS[idx]
            paintTarget()
            onConfigCommit(false)
        end)

        -- Custom Path Override
        new("Frame", {
            BackgroundColor3 = C.border, BorderSizePixel = 0,
            Position = UDim2.fromOffset(12, 183), Size = UDim2.new(1, -24, 0, 1),
        }, card)
        local customToggle = button(card, "Custom path off", UDim2.new(1, -127, 0, 193), UDim2.fromOffset(115, 32), C.raised, C.muted, 11)
        stroke(customToggle)
        label(card, "Path position", { 12, 193, 1, -145, 0, 32 }, 12, C.text, BOLD)
        local sliderCard, repaintPath = makeSlider(card, "Path position", 0, 1, 0.01,
            function() return placeCfg.SlotTargetPath[slot] end,
            function(v) placeCfg.SlotTargetPath[slot] = v end,
            percent, {
                height = 45,
                flat = true,
                hideTitle = true,
                accent = C.purple,
                invalidateSummary = true,
                isEnabled = function() return placeCfg.SlotTargetPath[slot] ~= nil end,
                fallbackValue = function() return placeCfg.TargetPathPos end,
                disabledText = function() return "Global " .. percent(placeCfg.TargetPathPos) end,
            })
        sliderCard.Position = UDim2.fromOffset(0, 220)
        local function repaintCustom()
            local enabled = placeCfg.SlotTargetPath[slot] ~= nil
            customToggle.Text = enabled and "Custom path on" or "Custom path off"
            customToggle.TextColor3 = enabled and C.purple or C.muted
            customToggle.BackgroundColor3 = enabled and C.accentSurface or C.raised
            repaintPath()
        end
        repaintCustom()
        table.insert(repainters, repaintCustom)
        addConnection(customToggle.Activated, function()
            if placeCfg.SlotTargetPath[slot] == nil then
                placeCfg.SlotTargetPath[slot] = placeCfg.TargetPathPos
            else
                placeCfg.SlotTargetPath[slot] = nil
            end
            repaintCustom()
            onConfigCommit(true)
        end)

        slotViews[slot] = { name = nameLabel, tag = tag, repaintPath = repaintPath, repaintCustom = repaintCustom }
    end
end

local function refreshSlots()
    if S.disposed or S.refreshingSlots then return end
    S.refreshingSlots = true
    S.slotThread = task.spawn(function()
        local ok, slots = pcall(readEquipped)
        enqueueUiTask(function()
            S.refreshingSlots = false
            if not UI.slotServiceLabel then return end
            local hasLoadout = ok and slots ~= nil
            if not hasLoadout then
                UI.slotServiceLabel.Text = "Loadout unavailable. Retrying…"
                UI.slotServiceLabel.TextColor3 = C.muted
            else
                local equippedCount = 0
                for _ in pairs(slots) do equippedCount += 1 end
                UI.slotServiceLabel.Text = string.format("%d of 6 slots equipped", equippedCount)
                UI.slotServiceLabel.TextColor3 = C.purple
            end
            for slot = 1, 6 do
                local info = hasLoadout and slots[slot]
                local view = slotViews[slot]
                if view then
                    if info then
                        view.name.Text = string.format("Slot %d  ·  %s", slot, info.name)
                        view.tag.Text = info.tag:sub(1, 1) .. info.tag:sub(2):lower()
                        view.tag.TextColor3 = (info.tag == "HILL" or info.tag == "HYBRID") and C.cyan
                            or (info.tag == "FARM" and C.green or C.muted)
                    else
                        view.name.Text = "Slot " .. slot
                        view.tag.Text = hasLoadout and "Empty" or "Unknown"
                        view.tag.TextColor3 = C.muted
                    end
                end
            end
        end)
    end)
end

-- ============================================================================
-- TAB 5: CONFIG & AUTOEXEC
-- ============================================================================
local function buildConfigTab()
    local page = tabPages[5]
    section(page, "Profiles", "Save separate settings for different activities.")

    makeSelectorCard(page, "Active profile", "Switch to another profile and load its settings", function()
        return metaCfg.Profile
    end, function(delta)
        local idx = 1
        for i, p in ipairs(PROFILES) do if p == metaCfg.Profile then idx = i break end end
        idx = ((idx - 1 + delta) % #PROFILES) + 1
        metaCfg.Profile = PROFILES[idx]
        local ok = loadConfigFromDisk(metaCfg.Profile)
        repaintAll()
        syncEnginesLive()
        showMessage(ok and ("Loaded " .. metaCfg.Profile) or ("New profile: " .. metaCfg.Profile))
    end, { commit = false })

    local btnRow = new("Frame", { Name = "ProfileActions", BackgroundTransparency = 1, Size = UDim2.new(1, -2, 0, 44) }, page)
    local saveBtn = button(btnRow, "Save profile", UDim2.fromOffset(0, 0), UDim2.new(1 / 3, -5, 1, 0), C.purple, C.onAccent, 12)
    saveBtn.Name = "SaveProfile"
    local loadBtn = button(btnRow, "Reload", UDim2.new(1 / 3, 3, 0, 0), UDim2.new(1 / 3, -5, 1, 0), C.raised, C.text, 12)
    loadBtn.Name = "ReloadProfile"
    stroke(loadBtn)
    local resetBtn = button(btnRow, "Reset defaults", UDim2.new(2 / 3, 5, 0, 0), UDim2.new(1 / 3, -5, 1, 0), C.raised, C.red, 11)
    resetBtn.Name = "ResetProfile"
    stroke(resetBtn)

    addConnection(saveBtn.Activated, function()
        local ok, info = saveConfigToDisk()
        showMessage(ok and ("Saved " .. info) or ("Could not save: " .. info))
    end)
    addConnection(loadBtn.Activated, function()
        local ok, info = loadConfigFromDisk()
        if ok then
            repaintAll()
            syncEnginesLive()
            showMessage("Loaded " .. info)
        else
            showMessage(info)
        end
    end)
    addConnection(resetBtn.Activated, function()
        local keepProfile = metaCfg.Profile
        placeCfg = makeDefaultPlaceCfg()
        mainCfg = makeDefaultMainCfg()
        metaCfg = makeDefaultMetaCfg()
        metaCfg.Profile = keepProfile
        repaintAll()
        onConfigCommit(true)
        showMessage("Reset to defaults")
    end)

    makeToggle(page, "Auto-save Changes", "Save edits to the active profile automatically",
        function() return metaCfg.AutoSave end,
        function(v) metaCfg.AutoSave = v end)

    section(page, "Teleport & resume", "Choose what happens when moving between lobby and match.")
    makeToggle(page, "Load Hub After Teleport", "Open the hub in the next lobby or match",
        function() return metaCfg.AutoLoadTeleport end,
        function(v)
            metaCfg.AutoLoadTeleport = v
            ENV._AP_AUTOLOAD_TELEPORT = v
            if v and type(ENV._AP_QUEUE_TELEPORT) == "function" then
                pcall(ENV._AP_QUEUE_TELEPORT)
            elseif not v and type(ENV._AP_CLEAR_TELEPORT) == "function" then
                pcall(ENV._AP_CLEAR_TELEPORT)
            end
        end,
        { accent = C.cyan })

    makeToggle(page, "Resume Enabled Features", "Start enabled features when the hub loads",
        function() return metaCfg.AutoResume end,
        function(v) metaCfg.AutoResume = v end)

    local requeueBtn = button(page, "Queue hub for next teleport", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 40), C.accentSurface, C.purple, 12)
    stroke(requeueBtn, C.purple, 1, 0.6)
    addConnection(requeueBtn.Activated, function()
        if type(ENV._AP_QUEUE_TELEPORT) == "function" then
            local ok, err = ENV._AP_QUEUE_TELEPORT()
            showMessage(ok and "Teleport loader queued" or ("Queue err: " .. tostring(err)))
        else
            showMessage("Run via AutoHub_Loader.luau to enable queue")
        end
    end)
end

-- Build all 5 tabs
buildMainTab()
buildPlacementTab()
buildMatchTab()
buildSlotsTab()
buildConfigTab()

local function selectTab(which)
    local previous = S.currentTab
    S.currentTab = which
    if previous ~= which then
        local outgoing, incoming = tabPages[previous], tabPages[which]
        outgoing.Visible = false
        cancelAnimation(outgoing)
        outgoing.Position = pagePosition

        local offset = which > previous and 26 or -26
        incoming.Position = pagePosition + UDim2.fromOffset(offset, 0)
        incoming.Visible = true
        animate(incoming, { Position = pagePosition }, 0.28)
        cancelAnimation(tabFade)
        tabFade.BackgroundTransparency = 0.66
        animate(tabFade, { BackgroundTransparency = 1 }, 0.24)
        positionTabIndicator(true)

        animate(tabButtons[previous], { BackgroundColor3 = C.header, TextColor3 = C.muted }, 0.23)
        animate(tabButtons[which], { BackgroundColor3 = C.accentSurface, TextColor3 = C.purple }, 0.23)
    end
    if which == 1 then refreshCatalog() end
    if which == 4 then refreshSlots() end
end

for i, btn in ipairs(tabButtons) do
    addButtonFeedback(btn)
    addConnection(btn.Activated, function() selectTab(i) end)
end

-- ============================================================================
-- DRY RUN MODAL OVERLAY (with 1-Click 3D Map Preview!)
-- ============================================================================
local overlay = new("TextButton", {
    Name = "DryRunOverlay", BackgroundColor3 = Color3.new(0, 0, 0),
    BackgroundTransparency = 0.38, BorderSizePixel = 0,
    Text = "", AutoButtonColor = false, Selectable = false,
    Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 20,
}, root)
local dialog = new("Frame", {
    Name = "PreviewDialog", BackgroundColor3 = C.base, BorderSizePixel = 0,
    AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.new(1, -24, 1, -24), ZIndex = 21,
}, overlay)
local dialogScale = new("UIScale", { Name = "DialogScale" }, dialog)
new("UISizeConstraint", { MaxSize = Vector2.new(560, 420) }, dialog)
corner(dialog, 14)
stroke(dialog)
local modalTitle = label(dialog, "Placement preview", { 16, 12, 1, -153, 0, 36 }, 16, C.text, BOLD)
modalTitle.ZIndex = 22
local modal3DBtn = button(dialog, "Show 3D", UDim2.new(1, -132, 0, 12), UDim2.fromOffset(78, 36), C.raised, C.cyan, 12)
modal3DBtn.Name = "Show3D"
modal3DBtn.ZIndex = 22
stroke(modal3DBtn)
local closePreview = button(dialog, "×", UDim2.new(1, -46, 0, 12), UDim2.fromOffset(34, 36), C.raised, C.text, 19)
closePreview.Name = "ClosePreview"
closePreview.ZIndex = 22
local previewMeta = label(dialog, "Scan has not started", { 16, 56, 1, -32, 0, 38 }, 12, C.cyan, FONT)
previewMeta.TextWrapped = true
previewMeta.ZIndex = 22
local previewList = new("ScrollingFrame", {
    Name = "PreviewResults",
    BackgroundColor3 = C.card, BorderSizePixel = 0,
    Position = UDim2.fromOffset(12, 101), Size = UDim2.new(1, -24, 1, -113),
    ScrollBarThickness = 5, ScrollBarImageColor3 = C.dim, VerticalScrollBarInset = Enum.ScrollBarInset.Always,
    CanvasSize = UDim2.fromOffset(0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
    ScrollingDirection = Enum.ScrollingDirection.Y, ZIndex = 22,
}, dialog)
corner(previewList, 8)
new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, previewList)
new("UIPadding", {
    PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8),
    PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9),
}, previewList)

local lastDryRunResult = nil

local function appendPreviewLine(left, right, isHeader)
    local line = new("Frame", {
        BackgroundColor3 = isHeader and C.raised or C.card,
        BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, isHeader and 34 or 28),
        ZIndex = 23,
    }, previewList)
    if isHeader then corner(line, 6) end
    local hasRight = right and right ~= ""
    local lt = label(line, left, { 8, 0, hasRight and 0.64 or 1, -16, 1, 0 }, 12, isHeader and C.text or C.muted, isHeader and BOLD or FONT)
    lt.ZIndex = 24
    if hasRight then
        local rt = label(line, right, { 0, 0, 0.36, -8, 1, 0 }, 11, isHeader and C.cyan or C.muted, isHeader and BOLD or FONT, Enum.TextXAlignment.Right)
        rt.Position = UDim2.fromScale(0.64, 0)
        rt.ZIndex = 24
    else
        line.AutomaticSize = Enum.AutomaticSize.Y
        new("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) }, line)
        lt.Size = UDim2.new(1, -16, 0, 0)
        lt.TextWrapped = true
        lt.TextTruncate = Enum.TextTruncate.None
        lt.AutomaticSize = Enum.AutomaticSize.Y
    end
end

local function clearPreview()
    for _, obj in ipairs(previewList:GetChildren()) do
        if obj:IsA("Frame") then obj:Destroy() end
    end
    previewList.CanvasPosition = Vector2.zero
end

local function setPreviewVisible(show)
    if S.modalOpen == show then return end
    S.modalOpen = show
    dialog.Interactable = show
    if show then
        if not overlay.Visible then
            dialogScale.Scale = 0.90
            overlay.BackgroundTransparency = 1
            overlay.Visible = true
        end
        animate(dialogScale, { Scale = 1 }, 0.32)
        animate(overlay, { BackgroundTransparency = 0.38 }, 0.24)
    else
        animate(dialogScale, { Scale = 0.94 }, 0.18, nil, Enum.EasingDirection.In)
        animate(overlay, { BackgroundTransparency = 1 }, 0.18, function()
            overlay.Visible = false
        end, Enum.EasingDirection.In)
    end
end

addButtonFeedback(closePreview)
addButtonFeedback(modal3DBtn)
addConnection(closePreview.Activated, function() setPreviewVisible(false) end)
addConnection(modal3DBtn.Activated, function()
    if not AutoPlace or type(AutoPlace.ShowPreview3D) ~= "function" then
        showMessage("3D Preview unavailable")
        return
    end
    if not matchAvailable() then
        showMessage("Enter a match first")
        return
    end
    S.preview3D = true
    placeCfg.Preview3D = true
    updateFooterButtons()
    showMessage("Rendering 3D markers…")
    task.spawn(function()
        local ok, res = pcall(AutoPlace.ShowPreview3D, placeCfg, lastDryRunResult)
        enqueueUiTask(function()
            if ok and type(res) == "table" and not res.error then
                showMessage("3D markers active (" .. tostring(res.plannedCount or 0) .. ")")
            else
                showMessage("3D preview failed")
            end
        end)
    end)
end)

local function runDryRun()
    if not AutoPlace then
        setPreviewVisible(true)
        clearPreview()
        previewMeta.Text = "ENGINE UNAVAILABLE"
        appendPreviewLine("Load AutoPlacement.luau before testing", "", true)
        appendPreviewLine(placeEngineError or "Missing Start / Stop / DryRun API", "")
        return
    end
    if S.previewBusy then
        setPreviewVisible(true)
        return
    end
    setPreviewVisible(true)
    clearPreview()
    if not matchAvailable() then
        previewMeta.Text = "MATCH DATA NOT READY"
        appendPreviewLine("Dry Run requires an active map", "", true)
        appendPreviewLine("Enter a match and try again.", "")
        showMessage("Dry Run: enter a match")
        return
    end
    S.previewBusy = true
    S.previewRevision += 1
    local thisRun = S.previewRevision
    local sourceRev = S.configRevision
    local cfg = copyShallowDeep(placeCfg)
    local resumeAfter = S.placeRunning
    if resumeAfter then
        local stopOk, stopErr = pcall(AutoPlace.Stop)
        if not stopOk then
            S.previewBusy = false
            previewMeta.Text = "CANNOT PAUSE ENGINE"
            appendPreviewLine(tostring(stopErr), "")
            return
        end
    end
    previewMeta.Text = "Scanning map and simulating placement…"
    appendPreviewLine("Calculating available placement positions", "", true)

    S.previewThread = task.spawn(function()
        local ok, result = pcall(AutoPlace.DryRun, cfg)
        if S.disposed or thisRun ~= S.previewRevision then return end
        if S.preview3D and ok and type(result) == "table" and not result.error and type(AutoPlace.ShowPreview3D) == "function" then
            pcall(AutoPlace.ShowPreview3D, placeCfg, result)
        end
        enqueueUiTask(function()
            if thisRun ~= S.previewRevision then return end
            S.previewBusy = false
            if resumeAfter and S.placeRunning then
                S.restartRevision += 1
                local startOk, startErr = pcall(AutoPlace.Start, placeCfg)
                if not startOk then
                    S.placeRunning = false
                    updateFooterButtons()
                    warn("[AP UI] Resume after DryRun failed:", startErr)
                end
            end
            clearPreview()
            if not ok or type(result) ~= "table" or result.error then
                local why = not ok and tostring(result) or (type(result) == "table" and tostring(result.error) or "Invalid DryRun result")
                previewMeta.Text = "DRY RUN FAILED"
                appendPreviewLine("Preview could not be calculated", "", true)
                appendPreviewLine(why, "")
                showMessage("Dry Run failed")
                return
            end
            lastDryRunResult = result
            local total = tonumber(result.totalSpots) or 0
            local ground = tonumber(result.groundSpots) or 0
            local hill = tonumber(result.hillSpots) or 0
            local planned = tonumber(result.plannedCount) or 0
            previewMeta.Text = string.format("%d SPOTS   •   %d GROUND   •   %d HILL   •   %d PLANNED", total, ground, hill, planned)
            appendPreviewLine("Total spots", tostring(total), true)
            appendPreviewLine("Ground spots", tostring(ground))
            appendPreviewLine("Hill spots", tostring(hill))
            appendPreviewLine("Planned placements", tostring(planned))
            appendPreviewLine("PLACEMENT ORDER", "SLOT / SURFACE", true)
            if type(result.plan) == "table" and #result.plan > 0 then
                for idx, entry in ipairs(result.plan) do
                    if type(entry) == "table" then
                        local id = tostring(entry.id or "unknown")
                        local surface = tostring(entry.surface or "ground"):upper()
                        local name = string.format("%02d  %s  #%s", idx, id, tostring(entry.n or 1))
                        local extra = string.format("S%s  %s  %.0f%%", tostring(entry.slot or "?"), surface, (tonumber(entry.t) or 0) * 100)
                        appendPreviewLine(name, extra)
                    end
                end
            else
                appendPreviewLine("No valid unit placements found", "")
            end
            if sourceRev == S.configRevision then
                setSummary({ totalSpots = total, groundSpots = ground, hillSpots = hill, plannedCount = planned })
            else
                previewMeta.Text = previewMeta.Text .. "  •  SETTINGS CHANGED"
            end
            showMessage("Preview complete")
        end)
    end)

    task.delay(25, function()
        if S.disposed or thisRun ~= S.previewRevision or not S.previewBusy then return end
        enqueueUiTask(function()
            if thisRun ~= S.previewRevision or not S.previewBusy then return end
            S.previewRevision += 1
            S.previewBusy = false
            if S.previewThread then pcall(task.cancel, S.previewThread) end
            if resumeAfter and S.placeRunning then
                S.restartRevision += 1
                pcall(AutoPlace.Start, placeCfg)
            end
            clearPreview()
            previewMeta.Text = "DRY RUN TIMED OUT"
            appendPreviewLine("Map / unit services did not respond", "", true)
            showMessage("Preview timed out")
        end)
    end)
end

-- ============================================================================
-- FOOTER QUICK ACTIONS & WINDOW VISIBILITY
-- ============================================================================
for _, control in ipairs({ UI.dryRunBtn, UI.footer3DBtn, UI.pill, UI.hideButton, UI.minimizeButton }) do
    addButtonFeedback(control)
end
addConnection(UI.dryRunBtn.Activated, runDryRun)
addConnection(UI.footer3DBtn.Activated, function() toggle3DPreview() end)

local function setVisible(show)
    if S.visible == show then return end
    S.visible = show
    main.Interactable = show
    if show then
        UI.pill.Visible = false
        if not main.Visible then
            windowScale.Scale = 0.90
            main.Visible = true
        end
        animate(windowScale, { Scale = 1 }, 0.34)
    else
        if S.modalOpen then setPreviewVisible(false) end
        animate(windowScale, { Scale = 0.94 }, 0.18, function()
            main.Visible = false
            pillScale.Scale = 0.88
            UI.pill.Visible = true
            animate(pillScale, { Scale = 1 }, 0.24)
        end, Enum.EasingDirection.In)
    end
end
addConnection(UI.pill.Activated, function() setVisible(true) end)
addConnection(UI.hideButton.Activated, function() setVisible(false) end)
addConnection(UI.minimizeButton.Activated, function()
    S.minimized = not S.minimized
    UI.minimizeButton.Text = S.minimized and "+" or "−"
    layoutWindow(true)
end)
addConnection(UserInputService.InputBegan, function(input)
    if input.KeyCode == Enum.KeyCode.RightControl and not UserInputService:GetFocusedTextBox() then
        setVisible(not S.visible)
    end
end)

-- ============================================================================
-- BACKGROUND TELEMETRY & CLEANUP
-- ============================================================================
local function readWave()
    if AutoPlace and type(AutoPlace.GetWave) == "function" then
        local ok, w = pcall(AutoPlace.GetWave)
        if ok and tonumber(w) and w > 0 then return w end
    end
    local waveObj = workspace:FindFirstChild("_wave_num")
    if waveObj and waveObj:IsA("ValueBase") then
        local n = tonumber(waveObj.Value)
        if n and n > 0 then return math.floor(n) end
    end
    local pgui = LocalPlayer:FindFirstChild("PlayerGui")
    local wavesGui = pgui and pgui:FindFirstChild("Waves")
    if wavesGui and (not wavesGui:IsA("LayerCollector") or wavesGui.Enabled) then
        local wn = wavesGui:FindFirstChild("WaveNumber", true)
        if wn and wn:IsA("TextLabel") then
            local n = tonumber(wn.Text:match("(%d+)"))
            if n then return n end
        end
    end
    return nil
end

local function refreshHeader()
    if S.disposed then return end
    local stats = LocalPlayer:FindFirstChild("_stats")
    local res = stats and stats:FindFirstChild("resource")
    UI.yenLabel.Text = "¥ " .. prettyNumber(res and res.Value or 0)

    local active = S.placeRunning or S.mainRunning
    local wave = active and readWave() or nil
    if S.placeRunning and wave then
        UI.statusLabel.Text = "Wave " .. tostring(wave)
    elseif S.placeRunning then
        UI.statusLabel.Text = "Placement on"
    elseif S.mainRunning then
        UI.statusLabel.Text = "Lobby on"
    else
        UI.statusLabel.Text = "Idle"
    end

    if S.lastBadgeActive ~= active then
        S.lastBadgeActive = active
        animate(UI.statusBadge, { BackgroundColor3 = active and C.accentSurface or C.raised })
        animate(UI.statusDot, { BackgroundColor3 = active and C.green or C.dim })
        animate(UI.statusLabel, { TextColor3 = active and C.text or C.muted })
    end
end

S.bgThread = task.spawn(function()
    local nextHeader = 0
    local nextSlots = 0
    local nextMain = 0
    while not S.disposed do
        restoreUiCapability()
        if #uiTasks > 0 then
            local batch = uiTasks
            uiTasks = {}
            for _, taskFn in ipairs(batch) do
                if S.disposed then break end
                local okTask, errTask = pcall(taskFn)
                if not okTask then
                    warn("[AP UI] UI task error:", errTask)
                end
            end
        end
        local now = os.clock()
        if now >= nextHeader then
            nextHeader = now + 0.35
            refreshHeader()
        end
        if S.currentTab == 1 and now >= nextMain then
            nextMain = now + 2.5
            if UI.refreshMainBanner then pcall(UI.refreshMainBanner) end
        end
        if S.currentTab == 4 and now >= nextSlots then
            nextSlots = now + 7
            refreshSlots()
        end
        task.wait(0.08)
    end
end)

local function cleanup()
    if S.disposed then return end
    S.disposed = true
    table.clear(uiTasks)
    S.restartRevision += 1
    S.previewRevision += 1
    S.saveRevision += 1
    if AutoPlace then
        pcall(AutoPlace.Stop)
        if type(AutoPlace.ClearPreview3D) == "function" then
            pcall(AutoPlace.ClearPreview3D)
        end
    end
    if AutoMain then pcall(AutoMain.Stop) end
    if S.bgThread then pcall(task.cancel, S.bgThread) end
    if S.previewThread then pcall(task.cancel, S.previewThread) end
    if S.slotThread then pcall(task.cancel, S.slotThread) end
    for _, conn in ipairs(connections) do pcall(function() conn:Disconnect() end) end
    table.clear(connections)
    for _, conn in ipairs(chipConnections) do pcall(function() conn:Disconnect() end) end
    table.clear(chipConnections)
    for _, tween in pairs(tweens) do pcall(function() tween:Cancel() end) end
    table.clear(tweens)
    if root then pcall(function() root:Destroy() end) end
    if ENV._AP_UI_CLEANUP == cleanup then ENV._AP_UI_CLEANUP = nil end
end
ENV._AP_UI_CLEANUP = cleanup
addConnection(root.Destroying, cleanup)

refreshCatalog()
refreshHeader()
updateFooterButtons()
setVisible(true)

if not AutoPlace and not AutoMain then
    showMessage("Engines missing; see output")
    warn("[AP UI] AutoPlacement:", placeEngineError)
    warn("[AP UI] AutoMain:", mainEngineError)
elseif not AutoPlace then
    showMessage("AutoPlacement missing")
    warn("[AP UI] AutoPlacement:", placeEngineError)
elseif not AutoMain then
    showMessage("AutoMain missing (Place ready)")
    warn("[AP UI] AutoMain:", mainEngineError)
else
    showMessage("Hub ready")
end

-- Auto-resume active toggles automatically on load (XT-style)
if metaCfg.AutoResume ~= false then
    task.delay(0.45, function()
        if not S.disposed then syncEnginesLive() end
    end)
end

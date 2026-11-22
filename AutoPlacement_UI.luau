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
    base = Color3.fromRGB(12, 13, 18),
    card = Color3.fromRGB(21, 23, 34),
    header = Color3.fromRGB(17, 19, 28),
    raised = Color3.fromRGB(29, 31, 46),
    border = Color3.fromRGB(39, 42, 58),
    purple = Color3.fromRGB(168, 85, 247),
    cyan = Color3.fromRGB(56, 189, 248),
    text = Color3.fromRGB(235, 239, 252),
    muted = Color3.fromRGB(150, 156, 179),
    dim = Color3.fromRGB(108, 114, 137),
    green = Color3.fromRGB(74, 222, 128),
    red = Color3.fromRGB(248, 113, 113),
    gold = Color3.fromRGB(250, 204, 21),
}
local FONT = Enum.Font.GothamMedium
local BOLD = Enum.Font.GothamBold
local WIDTH, HEIGHT, MINI_HEIGHT = 620, 436, 65

local S = {
    disposed = false,
    placeRunning = false,
    mainRunning = false,
    visible = true,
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
        AutoButtonColor = false,
        BackgroundColor3 = bg or C.raised,
        BorderSizePixel = 0,
        Position = position,
        Size = size,
        Text = text,
        TextColor3 = textColor or C.text,
        TextSize = textSize or 12,
        Font = BOLD,
    }, parent)
    corner(b, 8)
    return b
end

local function animate(obj, goal, seconds)
    if S.disposed or not obj or not obj.Parent then return end
    if tweens[obj] then pcall(function() tweens[obj]:Cancel() end) end
    local tween = TweenService:Create(obj, TweenInfo.new(seconds or 0.16, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), goal)
    tweens[obj] = tween
    tween:Play()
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
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(WIDTH, HEIGHT),
    ClipsDescendants = true,
}, root)
corner(main, 12)
stroke(main, C.border, 1.2)
local mainScale = new("UIScale", { Scale = 1 }, main)
local function adaptScale()
    local camera = workspace.CurrentCamera
    local vp = camera and camera.ViewportSize
    if vp then
        mainScale.Scale = math.min(1, (vp.X - 24) / WIDTH, (vp.Y - 24) / HEIGHT)
    end
end
adaptScale()

local accentLine = new("Frame", {
    BackgroundColor3 = C.purple, BorderSizePixel = 0,
    Size = UDim2.new(1, 0, 0, 2), ZIndex = 2,
}, main)
new("UIGradient", { Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0, C.purple),
    ColorSequenceKeypoint.new(1, C.cyan),
}) }, accentLine)

local header = new("Frame", {
    Name = "TitleBar", BackgroundColor3 = C.header,
    BorderSizePixel = 0, Position = UDim2.fromOffset(0, 2),
    Size = UDim2.new(1, 0, 0, 62), Active = true,
}, main)
label(header, "ANIME  /  AUTO HUB", { 16, 9, 0, 206, 0, 23 }, 15, C.text, BOLD)
label(header, "MAIN & PLACEMENT CONTROL CENTER", { 17, 34, 0, 210, 0, 16 }, 9, C.dim, FONT)

UI.statusBadge = new("Frame", {
    BackgroundColor3 = C.raised, BorderSizePixel = 0,
    Position = UDim2.fromOffset(230, 17), Size = UDim2.fromOffset(110, 28),
}, header)
corner(UI.statusBadge, 8)
UI.statusDot = new("Frame", {
    BackgroundColor3 = C.dim, BorderSizePixel = 0,
    Position = UDim2.fromOffset(10, 11), Size = UDim2.fromOffset(6, 6),
}, UI.statusBadge)
corner(UI.statusDot, 8)
UI.statusLabel = label(UI.statusBadge, "Idle", { 22, 2, 0, 82, 0, 24 }, 11, C.muted, BOLD)

UI.yenLabel = label(header, "¥ 0", { 350, 12, 0, 105, 0, 24 }, 14, C.text, BOLD)
label(header, "AVAILABLE YEN", { 351, 35, 0, 105, 0, 15 }, 9, C.dim, FONT)
UI.spotCountLabel = label(header, "— SPOTS", { 464, 11, 0, 112, 0, 23 }, 12, C.cyan, BOLD)
UI.spotDetailLabel = label(header, "G —  /  H —  /  P —", { 464, 34, 0, 112, 0, 16 }, 9, C.dim, FONT)

UI.minimizeButton = button(header, "−", UDim2.fromOffset(585, 4), UDim2.fromOffset(27, 24), C.raised, C.muted, 18)
UI.minimizeButton.ZIndex = 3

local body = new("Frame", {
    BackgroundTransparency = 1, BorderSizePixel = 0,
    Position = UDim2.fromOffset(0, 66), Size = UDim2.new(1, 0, 1, -66),
}, main)

local sidebar = new("Frame", {
    BackgroundColor3 = C.card, BorderSizePixel = 0,
    Position = UDim2.fromOffset(12, 10), Size = UDim2.fromOffset(152, 276),
}, body)
corner(sidebar, 10)
stroke(sidebar)
label(sidebar, "WORKSPACE", { 13, 10, 0, 124, 0, 18 }, 10, C.dim, BOLD)
label(sidebar, "RCTRL  ·  SHOW/HIDE", { 13, 250, 0, 126, 0, 18 }, 9, C.dim, FONT)

local pane = new("Frame", {
    Name = "ContentPane", BackgroundColor3 = C.card, BorderSizePixel = 0,
    Position = UDim2.fromOffset(174, 10), Size = UDim2.fromOffset(434, 276),
    ClipsDescendants = true,
}, body)
corner(pane, 10)
stroke(pane)

local footer = new("Frame", {
    BackgroundColor3 = C.header, BorderSizePixel = 0,
    Position = UDim2.fromOffset(12, 296), Size = UDim2.fromOffset(596, 60),
}, body)
corner(footer, 9)
stroke(footer)

UI.dryRunBtn = button(footer, "◎  DRY RUN TEST", UDim2.fromOffset(8, 8), UDim2.fromOffset(185, 44), C.purple, Color3.new(1, 1, 1), 12)
UI.footer3DBtn = button(footer, "◎  SHOW 3D", UDim2.fromOffset(201, 8), UDim2.fromOffset(132, 44), C.raised, C.cyan, 12)
stroke(UI.footer3DBtn, C.cyan, 1, 0.35)
UI.footerHint = label(footer, "Ready — toggle features directly", { 345, 8, 0, 242, 0, 44 }, 10, C.muted, FONT)
UI.footerHint.TextWrapped = true
UI.footerHint.TextTruncate = Enum.TextTruncate.None

UI.pill = button(root, "AP", UDim2.new(1, -66, 0.55, 0), UDim2.fromOffset(49, 37), C.purple, Color3.new(1, 1, 1), 14)
UI.pill.Visible = false
stroke(UI.pill, C.border)

local tabTitles = { "Main & Join", "Placement", "Match & Buffs", "Unit Slots (1–6)", "Config & Auto" }
local tabIcons = { "▶", "◎", "⚙", "▦", "•" }
local tabButtons, tabPages = {}, {}

for i = 1, #tabTitles do
    local b = button(
        sidebar,
        tabIcons[i] .. "  " .. tabTitles[i],
        UDim2.fromOffset(8, 34 + (i - 1) * 42),
        UDim2.fromOffset(136, 36),
        i == 1 and C.raised or C.card,
        i == 1 and C.text or C.muted,
        11
    )
    b.TextXAlignment = Enum.TextXAlignment.Left
    new("UIPadding", { PaddingLeft = UDim.new(0, 10) }, b)
    tabButtons[i] = b

    local scroll = new("ScrollingFrame", {
        Name = "Tab" .. i,
        BackgroundTransparency = 1, BorderSizePixel = 0,
        Position = UDim2.fromOffset(5, 6), Size = UDim2.new(1, -10, 1, -12),
        ScrollBarThickness = 3, ScrollBarImageColor3 = C.purple,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        CanvasSize = UDim2.fromOffset(0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        Visible = i == 1,
    }, pane)
    new("UIPadding", {
        PaddingLeft = UDim.new(0, 5), PaddingRight = UDim.new(0, 8),
        PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 10),
    }, scroll)
    new("UIListLayout", {
        Padding = UDim.new(0, 7), SortOrder = Enum.SortOrder.LayoutOrder,
    }, scroll)
    tabPages[i] = scroll
end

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
        UI.spotCountLabel.Text = "— SPOTS"
        UI.spotDetailLabel.Text = "G —  /  H —  /  P —"
        return
    end
    S.lastSummary = result
    UI.spotCountLabel.Text = prettyNumber(result.totalSpots) .. " SPOTS"
    UI.spotDetailLabel.Text = string.format(
        "G %s  /  H %s  /  P %s",
        prettyNumber(result.groundSpots),
        prettyNumber(result.hillSpots),
        prettyNumber(result.plannedCount)
    )
end

local function updateFooterButtons()
    if UI.footer3DBtn then
        UI.footer3DBtn.Text = S.preview3D and "×  CLEAR 3D" or "◎  SHOW 3D"
        animate(UI.footer3DBtn, {
            BackgroundColor3 = S.preview3D and Color3.fromRGB(28, 45, 62) or C.raised,
            TextColor3 = S.preview3D and Color3.new(1, 1, 1) or C.cyan,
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
    local startX = main.AbsolutePosition.X + main.AbsoluteSize.X / 2
    local startY = main.AbsolutePosition.Y + main.AbsoluteSize.Y / 2
    capture(input, function(pos)
        if S.disposed then return end
        local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize
        local x = startX + (pos.X - originPos.X)
        local y = startY + (pos.Y - originPos.Y)
        if vp then
            local halfW = main.AbsoluteSize.X / 2
            local halfH = main.AbsoluteSize.Y / 2
            x = math.clamp(x, halfW, math.max(halfW, vp.X - halfW))
            y = math.clamp(y, halfH, math.max(halfH, vp.Y - halfH))
        end
        main.Position = UDim2.fromOffset(x, y)
    end)
end)

-- Reusable Widget Builders
local function section(parent, heading, detail)
    local h = (detail and detail ~= "") and 38 or 36
    local box = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -2, 0, h) }, parent)
    label(box, heading, { 6, 0, 1, -12, 0, 21 }, 13, C.text, BOLD)
    if detail and detail ~= "" then
        label(box, detail, { 6, 20, 1, -12, 0, 15 }, 10, C.dim, FONT)
    end
    return box
end

local function makeToggle(parent, title, description, read, write, opts)
    opts = opts or {}
    local card = new("Frame", {
        BackgroundColor3 = C.raised, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 46),
    }, parent)
    corner(card, 8)
    label(card, title, { 12, 5, 1, -86, 0, 19 }, 11, C.text, BOLD)
    label(card, description or "", { 12, 24, 1, -86, 0, 15 }, 9, C.muted)
    local track = button(card, "", UDim2.new(1, -55, 0, 12), UDim2.fromOffset(43, 23), C.border, C.text)
    corner(track, 20)
    local dot = new("Frame", {
        BackgroundColor3 = C.text, BorderSizePixel = 0,
        Size = UDim2.fromOffset(17, 17),
        Position = UDim2.fromOffset(3, 3),
    }, track)
    corner(dot, 10)
    local accent = opts.accent or C.purple
    local function repaint(animated)
        local on = read() == true
        local propsTrack = { BackgroundColor3 = on and accent or C.border }
        local propsDot = { Position = UDim2.fromOffset(on and 23 or 3, 3) }
        if animated then
            animate(track, propsTrack)
            animate(dot, propsDot)
        else
            track.BackgroundColor3 = propsTrack.BackgroundColor3
            dot.Position = propsDot.Position
        end
    end
    repaint(false)
    table.insert(repainters, function() repaint(false) end)
    addConnection(track.MouseButton1Click, function()
        local nextVal = not read()
        write(nextVal)
        repaint(true)
        if opts.onChange then opts.onChange(nextVal) end
        if opts.commit ~= false then
            onConfigCommit(opts.invalidateSummary == true)
        end
    end)
    return card, repaint
end

local function makeSlider(parent, title, lo, hi, step, read, write, formatValue, opts)
    opts = opts or {}
    local card = new("Frame", {
        BackgroundColor3 = C.raised, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, opts.height or 61),
    }, parent)
    corner(card, 8)
    label(card, title, { 12, 5, 1, -108, 0, 20 }, 11, C.text, BOLD)
    local valueLabel = label(card, "", { 0, 5, 1, -12, 0, 20 }, 11, C.cyan, BOLD, Enum.TextXAlignment.Right)
    local back = new("Frame", {
        BackgroundColor3 = C.border, BorderSizePixel = 0,
        Position = UDim2.new(0, 15, 0, 44), Size = UDim2.new(1, -30, 0, 5),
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
        Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(13, 13),
    }, back)
    corner(thumb, 20)
    local hit = new("Frame", {
        BackgroundTransparency = 1, BorderSizePixel = 0, Active = true,
        Position = UDim2.new(0, 7, 0, 31), Size = UDim2.new(1, -14, 0, 29),
        ZIndex = 2,
    }, card)

    local function isEnabled()
        return not opts.isEnabled or opts.isEnabled()
    end
    local function paint()
        local value = read()
        local display = value
        if display == nil then display = opts.fallbackValue and opts.fallbackValue() or lo end
        local t = math.clamp((display - lo) / math.max(0.0001, hi - lo), 0, 1)
        fill.Size = UDim2.fromScale(t, 1)
        thumb.Position = UDim2.fromScale(t, 0.5)
        valueLabel.Text = isEnabled() and formatValue(display) or (opts.disabledText and opts.disabledText() or "GLOBAL")
        local opacity = isEnabled() and 0 or 0.55
        fill.BackgroundTransparency = opacity
        thumb.BackgroundTransparency = opacity
    end
    paint()
    table.insert(repainters, paint)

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
        Size = UDim2.fromOffset(125, 29),
    }, parent)
    label(holder, caption, { 0, 0, 0, 44, 0, 27 }, 9, C.muted, BOLD)
    local minus = button(holder, "−", UDim2.fromOffset(46, 2), UDim2.fromOffset(23, 24), C.border, C.text, 13)
    local valueLbl = label(holder, tostring(read()), { 71, 1, 0, 26, 0, 26 }, 11, C.text, BOLD, Enum.TextXAlignment.Center)
    local plus = button(holder, "+", UDim2.fromOffset(99, 2), UDim2.fromOffset(23, 24), C.border, C.text, 13)
    local function paint()
        valueLbl.Text = tostring(read())
    end
    table.insert(repainters, paint)
    local function alter(delta)
        local updated = math.clamp((tonumber(read()) or lo) + delta, lo, hi)
        if updated ~= read() then
            write(updated)
            paint()
            onConfigCommit(opts.invalidateSummary == true)
        end
    end
    addConnection(minus.MouseButton1Click, function() alter(-1) end)
    addConnection(plus.MouseButton1Click, function() alter(1) end)
    return holder, paint
end

local function makeSelectorCard(parent, title, subtitle, getLabel, onStep, opts)
    opts = opts or {}
    local card = new("Frame", {
        BackgroundColor3 = C.raised, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 46),
    }, parent)
    corner(card, 8)
    label(card, title, { 12, 5, 0, 170, 0, 19 }, 11, C.text, BOLD)
    local subLbl = label(card, subtitle or "", { 12, 24, 0, 170, 0, 15 }, 9, C.muted)
    local prevBtn = button(card, "<", UDim2.new(1, -182, 0, 10), UDim2.fromOffset(26, 26), C.card, C.text, 12)
    stroke(prevBtn)
    local valLbl = label(card, tostring(getLabel()), { 0, 10, 1, -44, 0, 26 }, 11, opts.color or C.cyan, BOLD, Enum.TextXAlignment.Center)
    valLbl.Position = UDim2.new(1, -152, 0, 10)
    valLbl.Size = UDim2.fromOffset(112, 26)
    local nextBtn = button(card, ">", UDim2.new(1, -36, 0, 10), UDim2.fromOffset(26, 26), C.card, C.text, 12)
    stroke(nextBtn)

    local function paint()
        valLbl.Text = tostring(getLabel())
    end
    table.insert(repainters, paint)
    addConnection(prevBtn.MouseButton1Click, function()
        onStep(-1)
        paint()
        if opts.commit ~= false then onConfigCommit(false) end
    end)
    addConnection(nextBtn.MouseButton1Click, function()
        onStep(1)
        paint()
        if opts.commit ~= false then onConfigCommit(false) end
    end)
    return card, paint, subLbl
end

local function makeWaveRuleCard(parent, title, desc, readOn, writeOn, readWave, writeWave, minW, maxW)
    local card = new("Frame", {
        BackgroundColor3 = C.raised, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 50),
    }, parent)
    corner(card, 8)
    label(card, title, { 12, 6, 0, 185, 0, 19 }, 11, C.text, BOLD)
    label(card, desc or "", { 12, 26, 0, 185, 0, 15 }, 9, C.muted)

    local waveBox = new("Frame", {
        BackgroundTransparency = 1,
        Position = UDim2.new(1, -172, 0, 11),
        Size = UDim2.fromOffset(108, 28),
    }, card)
    local minus = button(waveBox, "−", UDim2.fromOffset(0, 2), UDim2.fromOffset(24, 24), C.border, C.text, 13)
    local wVal = label(waveBox, "W" .. tostring(readWave()), { 26, 1, 0, 48, 0, 26 }, 11, C.cyan, BOLD, Enum.TextXAlignment.Center)
    local plus = button(waveBox, "+", UDim2.fromOffset(76, 2), UDim2.fromOffset(24, 24), C.border, C.text, 13)

    local track = button(card, "", UDim2.new(1, -55, 0, 14), UDim2.fromOffset(43, 23), C.border, C.text)
    corner(track, 20)
    local dot = new("Frame", {
        BackgroundColor3 = C.text, BorderSizePixel = 0,
        Size = UDim2.fromOffset(17, 17), Position = UDim2.fromOffset(3, 3),
    }, track)
    corner(dot, 10)

    local function paint(anim)
        local on = readOn() == true
        wVal.Text = "W" .. tostring(readWave())
        if anim then
            animate(track, { BackgroundColor3 = on and C.purple or C.border })
            animate(dot, { Position = UDim2.fromOffset(on and 23 or 3, 3) })
        else
            track.BackgroundColor3 = on and C.purple or C.border
            dot.Position = UDim2.fromOffset(on and 23 or 3, 3)
        end
    end
    paint(false)
    table.insert(repainters, function() paint(false) end)

    addConnection(track.MouseButton1Click, function()
        writeOn(not readOn())
        paint(true)
        onConfigCommit(false)
    end)
    local function bump(delta)
        local nxt = math.clamp((tonumber(readWave()) or minW) + delta, minW, maxW)
        if nxt ~= readWave() then
            writeWave(nxt)
            paint(false)
            onConfigCommit(false)
        end
    end
    addConnection(minus.MouseButton1Click, function() bump(-1) end)
    addConnection(plus.MouseButton1Click, function() bump(1) end)
    return card
end

local function makeTextInputCard(parent, title, placeholder, read, write)
    local card = new("Frame", {
        BackgroundColor3 = C.raised, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 62),
    }, parent)
    corner(card, 8)
    label(card, title, { 12, 6, 1, -24, 0, 18 }, 11, C.text, BOLD)
    local box = new("TextBox", {
        BackgroundColor3 = C.card, BorderSizePixel = 0,
        Position = UDim2.fromOffset(10, 28), Size = UDim2.new(1, -20, 0, 26),
        PlaceholderText = placeholder, PlaceholderColor3 = C.dim,
        Text = tostring(read() or ""), ClearTextOnFocus = false,
        TextColor3 = C.text, TextSize = 11, Font = FONT,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, card)
    corner(box, 6)
    new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, box)
    local function paint()
        if not box:IsFocused() then
            box.Text = tostring(read() or "")
        end
    end
    table.insert(repainters, paint)
    addConnection(box.FocusLost, function()
        local cleaned = tostring(box.Text or ""):match("^%s*(.-)%s*$") or ""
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

local function matchAvailable()
    local src = ReplicatedStorage:FindFirstChild("src")
    local endpoints = ReplicatedStorage:FindFirstChild("endpoints")
    return workspace:FindFirstChild("_BASES") ~= nil
        and workspace:FindFirstChild("_terrain") ~= nil
        and src and src:FindFirstChild("Loader") ~= nil
        and endpoints and endpoints:FindFirstChild("client_to_server") ~= nil
end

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
local function buildMainTab()
    local page = tabPages[1]
    section(page, "MAIN & AUTO JOIN", "Lobby join, progression, portals and match loop")

    -- Live Status Banner
    local statusCard = new("Frame", {
        BackgroundColor3 = C.raised, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 56),
    }, page)
    corner(statusCard, 8)
    stroke(statusCard, C.cyan, 1, 0.55)
    local mainStateLbl = label(statusCard, "MAIN: Idle  •  Lobby", { 12, 6, 1, -110, 0, 20 }, 11, C.cyan, BOLD)
    local mainDetailLbl = label(statusCard, "Target: —", { 12, 28, 1, -110, 0, 18 }, 10, C.muted, FONT)
    local refreshCatBtn = button(statusCard, "REFRESH", UDim2.new(1, -88, 0, 14), UDim2.fromOffset(76, 28), C.card, C.text, 10)
    stroke(refreshCatBtn)
    addConnection(refreshCatBtn.MouseButton1Click, function()
        refreshCatalog()
        repaintAll()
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
        local where = (type(st) == "table" and st.isLobby) and "Lobby" or "In-Match"
        local labelTxt = (type(st) == "table" and st.status) or (AutoMain and "Idle" or "AutoMain Missing")
        mainStateLbl.Text = "MAIN: " .. tostring(labelTxt) .. "  •  " .. where
        local portalsN = (S.catalog and S.catalog.OwnedPortals and #S.catalog.OwnedPortals) or 0
        local targetId = (type(check) == "table" and check.levelId) or mainCfg.WorldId or "—"
        if mainCfg.ModeKind == "Mansion" then
            targetId = "Room " .. tostring((mainCfg.JoinLastRoom and type(check) == "table" and check.furthestRoom) or mainCfg.MansionRoom)
        elseif mainCfg.ModeKind == "Portal" then
            targetId = (type(check) == "table" and check.portal and (check.portal.name .. " T" .. tostring(check.portal.tier))) or ("Portals: " .. tostring(portalsN))
        end
        mainDetailLbl.Text = string.format("Mode: %s  •  Target: %s  •  Portals: %d", tostring(mainCfg.ModeKind), tostring(targetId), portalsN)
    end

    -- Mode Selector
    makeSelectorCard(page, "Join Mode", "Target lobby activity", function()
        return mainCfg.ModeKind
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
        if UI.refreshMainBanner then UI.refreshMainBanner() end
    end)

    -- World / Map Selector
    makeSelectorCard(page, "World / Stage", "From live game data", function()
        if mainCfg.ModeKind == "Mansion" then
            return "Room " .. tostring(mainCfg.MansionRoom)
        elseif mainCfg.ModeKind == "Challenge" then
            return "Normal Challenge"
        elseif mainCfg.ModeKind == "DailyChallenge" then
            return "Daily Challenge"
        elseif mainCfg.ModeKind == "Portal" then
            local p = S.catalog and S.catalog.OwnedPortals and S.catalog.OwnedPortals[1]
            return p and (p.name .. " T" .. tostring(p.tier)) or "Auto Pick Portal"
        end
        local item = currentWorldEntry()
        return item and item.name or tostring(mainCfg.WorldId)
    end, function(delta)
        if mainCfg.ModeKind == "Mansion" then
            mainCfg.MansionRoom = math.clamp((tonumber(mainCfg.MansionRoom) or 1) + delta, 1, 200)
            if UI.refreshMainBanner then UI.refreshMainBanner() end
            return
        end
        local _, idx, list = currentWorldEntry()
        if #list == 0 then return end
        idx = ((idx - 1 + delta) % #list) + 1
        if mainCfg.ModeKind == "Artifact" then
            mainCfg.LevelId = list[idx].id
        else
            mainCfg.WorldId = list[idx].id
            mainCfg.LevelId = ""
        end
        if UI.refreshMainBanner then UI.refreshMainBanner() end
    end)

    -- Act / Mansion Room Stepper
    makeSelectorCard(page, "Act / Mansion Room", "Story/Legend/Raid Act or Tower Room", function()
        if mainCfg.ModeKind == "Mansion" then
            return "Room " .. tostring(mainCfg.MansionRoom)
        end
        return "Act " .. tostring(mainCfg.Act)
    end, function(delta)
        if mainCfg.ModeKind == "Mansion" then
            mainCfg.MansionRoom = math.clamp((tonumber(mainCfg.MansionRoom) or 1) + delta, 1, 200)
        else
            local item = currentWorldEntry()
            local maxAct = (item and item.acts) or 6
            mainCfg.Act = math.clamp((tonumber(mainCfg.Act) or 1) + delta, 1, maxAct)
        end
        if UI.refreshMainBanner then UI.refreshMainBanner() end
    end)

    -- Difficulty Selector
    makeSelectorCard(page, "Difficulty", "Story / Mansion / Stage difficulty", function()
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
    end)

    for _, spec in ipairs({
        { "Auto Join Lobby", "Automatically enter & start selected mode", "AutoJoin" },
        { "Auto Start Pod", "Fire request_start_game after locking level", "AutoStartLobby" },
        { "Join Last Act (Story)", "Auto-pick furthest uncompleted Story act", "JoinLastAct" },
        { "Join Last Room (Mansion)", "Auto-pick furthest Infinity Mansion room", "JoinLastRoom" },
        { "Friends Only", "Lock lobby / portal to friends only", "FriendsOnly" },
        { "Find Match (Matchmaking)", "Use request_matchmaking instead of solo pod", "FindMatch" },
        { "World Skip On Join", "Invoke lobby_world_skip for selected world", "WorldSkip" },
    }) do
        makeToggle(page, spec[1], spec[2],
            function() return mainCfg[spec[3]] end,
            function(v) mainCfg[spec[3]] = v end)
    end

    makeTextInputCard(page, "Manual Level ID Override (Optional)", "Leave blank to resolve from World + Act…",
        function() return mainCfg.LevelId end,
        function(v) mainCfg.LevelId = v end)

    -- Quick Lobby Actions Row
    local quickRow = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -2, 0, 34) }, page)
    local skipWorldBtn = button(quickRow, "WORLD SKIP NOW", UDim2.fromOffset(0, 0), UDim2.new(0.49, -3, 1, 0), C.raised, C.cyan, 11)
    stroke(skipWorldBtn)
    local retLobbyBtn = button(quickRow, "RETURN TO LOBBY", UDim2.new(0.51, 3, 0, 0), UDim2.new(0.49, -3, 1, 0), C.raised, C.gold, 11)
    stroke(retLobbyBtn)
    addConnection(skipWorldBtn.MouseButton1Click, function()
        if AutoMain and type(AutoMain.TriggerWorldSkip) == "function" then
            local ok, res = AutoMain.TriggerWorldSkip(mainCfg.WorldId)
            showMessage(ok and ("WorldSkip: " .. tostring(mainCfg.WorldId)) or ("WorldSkip err: " .. tostring(res)))
        else
            showMessage("AutoMain unavailable")
        end
    end)
    addConnection(retLobbyBtn.MouseButton1Click, function()
        if AutoMain and type(AutoMain.TriggerReturnLobby) == "function" then
            AutoMain.TriggerReturnLobby()
            showMessage("Returning to Lobby…")
        else
            showMessage("AutoMain unavailable")
        end
    end)

    -- Portals & Artifacts Section
    section(page, "PORTALS & ARTIFACTS", "Inventory portal picker, other portals and auto-delete")
    for _, spec in ipairs({
        { "Pick Highest Tier First", "Sort owned portals from highest tier down", "PortalHighFirst" },
        { "Auto Join Other Portals", "Join public lobby portals within Join Tier range", "AutoJoinOtherPortals" },
        { "Auto Delete Portals", "Delete owned portals <= Delete Max Tier", "AutoDeletePortals" },
        { "Auto Claim Clear Rewards", "Invoke claim_first_clear_rewards in Lobby", "AutoClaimClearRewards" },
    }) do
        makeToggle(page, spec[1], spec[2],
            function() return mainCfg[spec[3]] end,
            function(v) mainCfg[spec[3]] = v end)
    end

    makeSelectorCard(page, "Portal Min Tier", "0 = any tier", function() return "T" .. tostring(mainCfg.PortalMinTier) end,
        function(d) mainCfg.PortalMinTier = math.clamp((tonumber(mainCfg.PortalMinTier) or 0) + d, 0, 25) end)
    makeSelectorCard(page, "Portal Max Tier", "0 = unlimited", function() return "T" .. tostring(mainCfg.PortalMaxTier) end,
        function(d) mainCfg.PortalMaxTier = math.clamp((tonumber(mainCfg.PortalMaxTier) or 0) + d, 0, 25) end)
    makeSelectorCard(page, "Join Other Min Tier", "Public lobby portal min tier", function() return "T" .. tostring(mainCfg.JoinMinTier) end,
        function(d) mainCfg.JoinMinTier = math.clamp((tonumber(mainCfg.JoinMinTier) or 0) + d, 0, 25) end)
    makeSelectorCard(page, "Join Other Max Tier", "Public lobby portal max (0 = any)", function() return "T" .. tostring(mainCfg.JoinMaxTier) end,
        function(d) mainCfg.JoinMaxTier = math.clamp((tonumber(mainCfg.JoinMaxTier) or 0) + d, 0, 25) end)
    makeSelectorCard(page, "Delete Portals <= Tier", "0 = disabled", function() return "T" .. tostring(mainCfg.PortalDeleteMaxTier) end,
        function(d) mainCfg.PortalDeleteMaxTier = math.clamp((tonumber(mainCfg.PortalDeleteMaxTier) or 0) + d, 0, 25) end)
    makeTextInputCard(page, "Portal Name / ID Filter", "e.g. summer, boros, eclipse (empty = any)",
        function() return mainCfg.PortalItemFilter end,
        function(v) mainCfg.PortalItemFilter = v end)

    -- End-Match Loop Section
    section(page, "END-MATCH LOOP", "Actions fired automatically on ResultsUI / GameFinished")
    for _, spec in ipairs({
        { "Auto Replay", "Vote replay when match finishes", "AutoReplay" },
        { "Auto Next Story", "Vote next_story when match finishes", "AutoNextStory" },
        { "Auto Next Room (Mansion)", "Advance to next Infinity Mansion room", "AutoNextRoom" },
        { "Auto Next Portal", "Pick next matching portal UUID & replay", "AutoNextPortal" },
        { "Auto Leave After Match", "Return to Lobby when match ends", "AutoLeave" },
    }) do
        makeToggle(page, spec[1], spec[2],
            function() return mainCfg[spec[3]] end,
            function(v) mainCfg[spec[3]] = v end)
    end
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
    section(page, "PLACEMENT SETTINGS", "Enable Auto Place or customize grid & spacing")

    makeToggle(page, "Auto Place Units", "Automatically scan map & place units using settings below",
        function() return placeCfg.AutoPlace end,
        function(v) placeCfg.AutoPlace = v end)

    -- 3D Map Preview Card
    local p3dCard = new("Frame", {
        BackgroundColor3 = C.raised, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 50),
    }, page)
    corner(p3dCard, 8)
    stroke(p3dCard, C.cyan, 1, 0.55)
    label(p3dCard, "3D In-World Spot Preview", { 12, 6, 1, -155, 0, 19 }, 11, C.cyan, BOLD)
    label(p3dCard, "Draw neon markers + tags on 3D map", { 12, 26, 1, -155, 0, 15 }, 9, C.muted)
    local p3dBtn = button(p3dCard, "SHOW 3D", UDim2.new(1, -138, 0, 11), UDim2.fromOffset(74, 28), C.card, C.cyan, 10)
    stroke(p3dBtn, C.cyan, 1, 0.45)
    local clear3dBtn = button(p3dCard, "CLEAR", UDim2.new(1, -58, 0, 11), UDim2.fromOffset(48, 28), C.card, C.muted, 10)
    stroke(clear3dBtn)

    addConnection(p3dBtn.MouseButton1Click, function() toggle3DPreview(true) end)
    addConnection(clear3dBtn.MouseButton1Click, function() toggle3DPreview(false) end)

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
    section(page, "MATCH & UPGRADES", "Wave voting and automatic unit upgrades")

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
        BackgroundColor3 = C.raised, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 103),
    }, page)
    corner(noUpgradeBox, 8)
    label(noUpgradeBox, "NO-UPGRADE UNIT IDS", { 12, 6, 1, -24, 0, 19 }, 11, C.text, BOLD)
    label(noUpgradeBox, "Enter IDs separated by commas or spaces", { 12, 26, 1, -24, 0, 15 }, 9, C.muted)
    local idInput = new("TextBox", {
        BackgroundColor3 = C.card, BorderSizePixel = 0,
        Position = UDim2.fromOffset(10, 47), Size = UDim2.new(1, -20, 0, 27),
        PlaceholderText = "Add an ID, then press Enter…",
        PlaceholderColor3 = C.dim, Text = "", ClearTextOnFocus = false,
        TextColor3 = C.text, TextSize = 11, Font = FONT,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, noUpgradeBox)
    corner(idInput, 6)
    new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, idInput)
    local chipStrip = new("ScrollingFrame", {
        BackgroundTransparency = 1, BorderSizePixel = 0,
        Position = UDim2.fromOffset(10, 78), Size = UDim2.new(1, -20, 0, 20),
        ScrollBarThickness = 0, ScrollingDirection = Enum.ScrollingDirection.X,
        CanvasSize = UDim2.fromOffset(0, 0), AutomaticCanvasSize = Enum.AutomaticSize.X,
    }, noUpgradeBox)
    new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 5) }, chipStrip)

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
        for _, id in ipairs(ids) do
            local chip = button(chipStrip, id .. "  ×", UDim2.fromOffset(0, 0),
                UDim2.fromOffset(math.max(48, 22 + #id * 7), 19), C.card, C.cyan, 10)
            corner(chip, 5)
            table.insert(chipConnections, chip.MouseButton1Click:Connect(function()
                placeCfg.NoUpgradeIds[id] = nil
                repaintChips()
                onConfigCommit(false)
            end))
        end
    end
    repaintChips()
    table.insert(repainters, repaintChips)

    addConnection(idInput.FocusLost, function()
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
    section(page, "AUTO BUFFS (ACTIVE ABILITIES)", "Staggered use_active_attack loop for buffers")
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
    section(page, "WAVE TRIGGERS", "Auto sell, vote lose and leave at target wave")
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

    makeWaveRuleCard(page, "Vote Lose @ Wave", "Invoke vote_lose_game(true) at wave",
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
    local slotSection = section(page, "EQUIPPED UNIT SLOTS", "")
    UI.slotServiceLabel = label(slotSection, "Checking loadout…", { 6, 20, 1, -12, 0, 16 }, 9, C.cyan, FONT)

    for slot = 1, 6 do
        local card = new("Frame", {
            BackgroundColor3 = C.raised, BorderSizePixel = 0,
            Size = UDim2.new(1, -2, 0, 205),
        }, page)
        corner(card, 8)
        local nameLabel = label(card, string.format("SLOT %d  •  Not equipped", slot), { 12, 5, 1, -103, 0, 24 }, 11, C.text, BOLD)
        local tag = new("TextLabel", {
            BackgroundColor3 = C.card, BorderSizePixel = 0,
            Position = UDim2.new(1, -91, 0, 10), Size = UDim2.fromOffset(78, 19),
            Font = BOLD, TextColor3 = C.muted, TextSize = 9, Text = "EMPTY",
        }, card)
        corner(tag, 6)
        new("Frame", {
            BackgroundColor3 = C.border, BorderSizePixel = 0,
            Position = UDim2.fromOffset(12, 35), Size = UDim2.new(1, -24, 0, 1),
        }, card)

        label(card, "ENABLED", { 12, 43, 0, 60, 0, 27 }, 9, C.muted, BOLD)
        local enableTrack = button(card, "", UDim2.fromOffset(74, 47), UDim2.fromOffset(36, 21), C.purple)
        corner(enableTrack, 20)
        local enableDot = new("Frame", {
            BackgroundColor3 = C.text, BorderSizePixel = 0,
            Position = UDim2.fromOffset(18, 3), Size = UDim2.fromOffset(15, 15),
        }, enableTrack)
        corner(enableDot, 10)
        local function paintEnabled(anim)
            local on = placeCfg.SlotEnabled[slot] ~= false
            if anim then
                animate(enableTrack, { BackgroundColor3 = on and C.purple or C.border })
                animate(enableDot, { Position = UDim2.fromOffset(on and 18 or 3, 3) })
            else
                enableTrack.BackgroundColor3 = on and C.purple or C.border
                enableDot.Position = UDim2.fromOffset(on and 18 or 3, 3)
            end
        end
        paintEnabled(false)
        table.insert(repainters, function() paintEnabled(false) end)
        addConnection(enableTrack.MouseButton1Click, function()
            placeCfg.SlotEnabled[slot] = not (placeCfg.SlotEnabled[slot] ~= false)
            paintEnabled(true)
            onConfigCommit(true)
        end)

        local orderHolder = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(120, 41), Size = UDim2.fromOffset(125, 30) }, card)
        makeStepper(orderHolder, "ORDER", 1, 6,
            function() return placeCfg.SlotOrder[slot] or slot end,
            function(v) placeCfg.SlotOrder[slot] = v end,
            { invalidateSummary = true })

        local limitHolder = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(252, 41), Size = UDim2.fromOffset(125, 30) }, card)
        makeStepper(limitHolder, "CAP", 1, 6,
            function() return placeCfg.SlotLimit[slot] or 6 end,
            function(v) placeCfg.SlotLimit[slot] = v end,
            { invalidateSummary = true })

        -- Target Priority Cycle
        label(card, "TARGET PRIORITY", { 12, 79, 0, 115, 0, 22 }, 9, C.muted, BOLD)
        local targetBtn = button(card, "Default", UDim2.fromOffset(130, 77), UDim2.fromOffset(115, 24), C.card, C.cyan, 10)
        stroke(targetBtn)
        local function paintTarget()
            local cur = placeCfg.SlotTarget[slot] or "Default"
            targetBtn.Text = cur
            targetBtn.TextColor3 = cur == "Default" and C.muted or C.cyan
        end
        paintTarget()
        table.insert(repainters, paintTarget)
        addConnection(targetBtn.MouseButton1Click, function()
            local cur = placeCfg.SlotTarget[slot] or "Default"
            local idx = 1
            for i, t in ipairs(TARGETS) do if t == cur then idx = i break end end
            idx = (idx % #TARGETS) + 1
            placeCfg.SlotTarget[slot] = TARGETS[idx] == "Default" and nil or TARGETS[idx]
            paintTarget()
            onConfigCommit(false)
        end)

        -- Custom Path Override
        local customToggle = button(card, "+  USE CUSTOM PATH", UDim2.fromOffset(12, 109), UDim2.fromOffset(145, 24), C.card, C.muted, 9)
        stroke(customToggle)
        local pathNote = label(card, "Using global target", { 165, 110, 1, -177, 0, 23 }, 10, C.muted, FONT)
        local sliderCard, repaintPath = makeSlider(card, "CUSTOM PATH %", 0, 1, 0.01,
            function() return placeCfg.SlotTargetPath[slot] end,
            function(v) placeCfg.SlotTargetPath[slot] = v end,
            percent, {
                height = 61,
                accent = C.cyan,
                invalidateSummary = true,
                isEnabled = function() return placeCfg.SlotTargetPath[slot] ~= nil end,
                fallbackValue = function() return placeCfg.TargetPathPos end,
                disabledText = function() return "GLOBAL " .. percent(placeCfg.TargetPathPos) end,
            })
        if sliderCard and sliderCard:IsA("GuiObject") then
            sliderCard.Position = UDim2.fromOffset(0, 134)
            sliderCard.BackgroundTransparency = 1
            for _, child in ipairs(sliderCard:GetChildren()) do
                if child:IsA("TextLabel") and child.Text == "CUSTOM PATH %" then child.Visible = false end
            end
        end
        local function repaintCustom()
            local enabled = placeCfg.SlotTargetPath[slot] ~= nil
            customToggle.Text = enabled and "•  CUSTOM PATH ON" or "+  USE CUSTOM PATH"
            customToggle.TextColor3 = enabled and C.cyan or C.muted
            pathNote.Text = enabled and "Slot-specific target" or "Using global target"
            repaintPath()
        end
        repaintCustom()
        table.insert(repainters, repaintCustom)
        addConnection(customToggle.MouseButton1Click, function()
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
            if not ok or slots == nil then
                UI.slotServiceLabel.Text = "Lobby / loadout unavailable — retrying"
                UI.slotServiceLabel.TextColor3 = C.dim
            else
                UI.slotServiceLabel.Text = "Equipped units detected"
                UI.slotServiceLabel.TextColor3 = C.cyan
            end
            for slot = 1, 6 do
                local info = ok and slots and slots[slot]
                local view = slotViews[slot]
                if view then
                    if info then
                        view.name.Text = string.format("SLOT %d  •  %s", slot, info.name)
                        view.tag.Text = info.tag
                        view.tag.TextColor3 = (info.tag == "HILL" or info.tag == "HYBRID") and C.cyan
                            or (info.tag == "FARM" and C.green or C.muted)
                    else
                        view.name.Text = string.format("SLOT %d  •  Not equipped", slot)
                        view.tag.Text = "EMPTY"
                        view.tag.TextColor3 = C.dim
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
    section(page, "PROFILES & JSON CONFIG", "Save/Load settings to executor workspace JSON")

    makeSelectorCard(page, "Active Profile", "Select config preset slot", function()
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

    local btnRow = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -2, 0, 36) }, page)
    local saveBtn = button(btnRow, "SAVE JSON", UDim2.fromOffset(0, 0), UDim2.new(0.32, 0, 1, 0), C.purple, Color3.new(1, 1, 1), 11)
    local loadBtn = button(btnRow, "LOAD JSON", UDim2.new(0.34, 0, 0, 0), UDim2.new(0.32, 0, 1, 0), C.raised, C.cyan, 11)
    stroke(loadBtn)
    local resetBtn = button(btnRow, "RESET", UDim2.new(0.68, 0, 0, 0), UDim2.new(0.32, 0, 1, 0), C.raised, C.red, 11)
    stroke(resetBtn)

    addConnection(saveBtn.MouseButton1Click, function()
        local ok, info = saveConfigToDisk()
        showMessage(ok and ("Saved: " .. info) or ("Save err: " .. info))
    end)
    addConnection(loadBtn.MouseButton1Click, function()
        local ok, info = loadConfigFromDisk()
        if ok then
            repaintAll()
            syncEnginesLive()
            showMessage("Loaded: " .. info)
        else
            showMessage(info)
        end
    end)
    addConnection(resetBtn.MouseButton1Click, function()
        local keepProfile = metaCfg.Profile
        placeCfg = makeDefaultPlaceCfg()
        mainCfg = makeDefaultMainCfg()
        metaCfg = makeDefaultMetaCfg()
        metaCfg.Profile = keepProfile
        repaintAll()
        onConfigCommit(true)
        showMessage("Reset to defaults")
    end)

    makeToggle(page, "Auto-Save On Change", "Persist JSON automatically after edits",
        function() return metaCfg.AutoSave end,
        function(v) metaCfg.AutoSave = v end)

    section(page, "TELEPORT & AUTO-RESUME", "Survive Lobby <-> Match teleports automatically")
    makeToggle(page, "Auto-Load On Teleport", "Queue AutoHub_Loader.luau via queue_on_teleport",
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

    makeToggle(page, "Auto-Resume Active Features", "Auto-start enabled toggles after teleport/load",
        function() return metaCfg.AutoResume end,
        function(v) metaCfg.AutoResume = v end)

    local requeueBtn = button(page, "RE-QUEUE TELEPORT LOADER NOW", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 34), C.raised, C.cyan, 11)
    stroke(requeueBtn, C.cyan, 1, 0.45)
    addConnection(requeueBtn.MouseButton1Click, function()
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
    S.currentTab = which
    for i = 1, #tabTitles do
        tabPages[i].Visible = (i == which)
        animate(tabButtons[i], {
            BackgroundColor3 = i == which and C.raised or C.card,
            TextColor3 = i == which and C.text or C.muted,
        }, 0.16)
    end
    if which == 1 then refreshCatalog() end
    if which == 4 then refreshSlots() end
end

for i, btn in ipairs(tabButtons) do
    addConnection(btn.MouseButton1Click, function() selectTab(i) end)
end

-- ============================================================================
-- DRY RUN MODAL OVERLAY (with 1-Click 3D Map Preview!)
-- ============================================================================
local overlay = new("Frame", {
    Name = "DryRunOverlay", BackgroundColor3 = Color3.new(0, 0, 0),
    BackgroundTransparency = 0.38, BorderSizePixel = 0,
    Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 20,
}, root)
local dialog = new("Frame", {
    BackgroundColor3 = C.base, BorderSizePixel = 0,
    AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(485, 326), ZIndex = 21,
}, overlay)
corner(dialog, 11)
stroke(dialog)
local modalTitle = label(dialog, "DRY RUN  /  PLACEMENT PREVIEW", { 16, 11, 0, 310, 0, 28 }, 14, C.text, BOLD)
modalTitle.ZIndex = 22
local modal3DBtn = button(dialog, "SHOW 3D", UDim2.new(1, -118, 0, 11), UDim2.fromOffset(74, 24), C.raised, C.cyan, 10)
modal3DBtn.ZIndex = 22
stroke(modal3DBtn, C.cyan, 1, 0.45)
local closePreview = button(dialog, "×", UDim2.new(1, -36, 0, 10), UDim2.fromOffset(25, 25), C.raised, C.muted, 17)
closePreview.ZIndex = 22
local previewMeta = label(dialog, "Scan has not started", { 16, 43, 1, -32, 0, 26 }, 11, C.cyan, FONT)
previewMeta.ZIndex = 22
local previewList = new("ScrollingFrame", {
    BackgroundColor3 = C.card, BorderSizePixel = 0,
    Position = UDim2.fromOffset(12, 76), Size = UDim2.new(1, -24, 1, -88),
    ScrollBarThickness = 3, ScrollBarImageColor3 = C.purple,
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
        BorderSizePixel = 0, Size = UDim2.new(1, -6, 0, isHeader and 30 or 24),
        ZIndex = 23,
    }, previewList)
    if isHeader then corner(line, 6) end
    local lt = label(line, left, { 8, 0, 0.69, -8, 1, 0 }, isHeader and 11 or 10, isHeader and C.text or C.muted, isHeader and BOLD or FONT)
    local rt = label(line, right or "", { 0, 0, 1, -9, 1, 0 }, isHeader and 11 or 10, isHeader and C.cyan or C.dim, isHeader and BOLD or FONT, Enum.TextXAlignment.Right)
    lt.ZIndex, rt.ZIndex = 24, 24
end

local function clearPreview()
    for _, obj in ipairs(previewList:GetChildren()) do
        if obj:IsA("Frame") then obj:Destroy() end
    end
    previewList.CanvasPosition = Vector2.zero
end

local function openPreview()
    overlay.Visible = true
    dialog.Size = UDim2.fromOffset(462, 310)
    animate(dialog, { Size = UDim2.fromOffset(485, 326) }, 0.18)
end

addConnection(closePreview.MouseButton1Click, function() overlay.Visible = false end)
addConnection(modal3DBtn.MouseButton1Click, function()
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
        openPreview()
        clearPreview()
        previewMeta.Text = "ENGINE UNAVAILABLE"
        appendPreviewLine("Load AutoPlacement.luau before testing", "", true)
        appendPreviewLine(placeEngineError or "Missing Start / Stop / DryRun API", "")
        return
    end
    if S.previewBusy then
        openPreview()
        return
    end
    openPreview()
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
addConnection(UI.dryRunBtn.MouseButton1Click, runDryRun)
addConnection(UI.footer3DBtn.MouseButton1Click, function() toggle3DPreview() end)

local function setVisible(show)
    S.visible = show
    main.Visible = show
    UI.pill.Visible = not show
    if not show then overlay.Visible = false end
end
addConnection(UI.pill.MouseButton1Click, function() setVisible(true) end)
addConnection(UI.minimizeButton.MouseButton1Click, function()
    S.minimized = not S.minimized
    UI.minimizeButton.Text = S.minimized and "+" or "−"
    animate(main, { Size = UDim2.fromOffset(WIDTH, S.minimized and MINI_HEIGHT or HEIGHT) }, 0.22)
    body.Visible = not S.minimized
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
    adaptScale()
    local stats = LocalPlayer:FindFirstChild("_stats")
    local res = stats and stats:FindFirstChild("resource")
    UI.yenLabel.Text = "¥ " .. prettyNumber(res and res.Value or 0)

    local active = S.placeRunning or S.mainRunning
    local wave = active and readWave() or nil
    if S.placeRunning and wave then
        UI.statusLabel.Text = "Wave " .. tostring(wave)
    elseif S.placeRunning then
        UI.statusLabel.Text = "Placing"
    elseif S.mainRunning then
        UI.statusLabel.Text = "Main On"
    else
        UI.statusLabel.Text = "Idle"
    end

    if S.lastBadgeActive ~= active then
        S.lastBadgeActive = active
        animate(UI.statusBadge, { BackgroundColor3 = active and Color3.fromRGB(45, 34, 66) or C.raised })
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
    if root then pcall(function() root:Destroy() end) end
    if ENV._AP_UI_CLEANUP == cleanup then ENV._AP_UI_CLEANUP = nil end
end
ENV._AP_UI_CLEANUP = cleanup
addConnection(root.Destroying, cleanup)

refreshCatalog()
refreshHeader()
updateFooterButtons()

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

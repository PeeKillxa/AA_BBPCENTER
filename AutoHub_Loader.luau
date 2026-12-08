--[[
    AutoHub_Loader.luau — Single-File Bootstrapper & Teleport Auto-Reloader
    Loads AutoPlacement.luau + AutoMain.luau + AutoPlacement_UI.luau cleanly,
    restores saved JSON config, and re-queues itself across Lobby <-> Match teleports.

    Drop AutoPlacement.luau, AutoMain.luau, AutoPlacement_UI.luau, and AutoHub_Loader.luau
    into your executor workspace/ (or workspace/AnimeAdventures_AutoPlacement_Bundle/),
    then run AutoHub_Loader.luau (or put a 1-line loader in autoexec/).
]]

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local StarterGui = game:GetService("StarterGui")
local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait()

local isAA = false
local isAPL = false
do
    local tWait = os.clock()
    while (tonumber(game.GameId) or 0) == 0 and (os.clock() - tWait) < 2.0 do
        task.wait(0.1)
    end
    local gid = tonumber(game.GameId) or 0
    local pid = tonumber(game.PlaceId) or 0
    isAA = (gid == 3183403065) or (pid == 8304191830) or (pid == 8349889591)
    isAPL = (gid == 10774764208) or (pid == 127888232241302)
    if not isAA and not isAPL then
        warn(string.format("[BBP Center] Blocked: Unsupported game (GameId=%d, PlaceId=%d). Loader aborted.", gid, pid))
        pcall(function()
            StarterGui:SetCore("SendNotification", {
                Title = "BBP Center · Wrong Game",
                Text = "รองรับเฉพาะ Anime Adventures & Anime Pixel Legends เท่านั้น",
                Duration = 6,
            })
        end)
        return
    end
end

local ENV = _G
do
    if type(getgenv) == "function" then
        local ok, g = pcall(getgenv)
        if ok and type(g) == "table" then ENV = g end
    end
end

local DEFAULT_RAW_BASE = "https://raw.githubusercontent.com/PeeKillxa/AA_BBPCENTER/main"
local DEFAULT_CDN_BASE = "https://cdn.jsdelivr.net/gh/PeeKillxa/AA_BBPCENTER@main"

local SEARCH_PREFIXES = {
    "",
    "AnimeAdventures_AutoPlacement_Bundle/",
}

local function findWorkspaceFile(filename)
    if type(readfile) ~= "function" then return nil end
    for _, prefix in ipairs(SEARCH_PREFIXES) do
        local full = prefix .. filename
        if type(isfile) ~= "function" or isfile(full) then
            local ok, content = pcall(readfile, full)
            if ok and type(content) == "string" and #content > 10 then
                return full, content
            end
        end
    end
    return nil, nil
end

local function loadModuleFile(filename)
    local path, content = findWorkspaceFile(filename)
    if not content then
        local bases = {}
        if type(ENV._AP_BASE_URL) == "string" and ENV._AP_BASE_URL ~= "" then
            table.insert(bases, ENV._AP_BASE_URL:gsub("/+$", ""))
        end
        table.insert(bases, DEFAULT_RAW_BASE)
        table.insert(bases, DEFAULT_CDN_BASE)
        for _, base in ipairs(bases) do
            local url = base .. "/" .. filename
            local ok, body = pcall(function() return game:HttpGet(url) end)
            if ok and type(body) == "string" and #body > 10 then
                path, content = url, body
                break
            end
        end
    end
    if not content then
        return false, nil, "File not found: " .. filename
    end
    local fn, compileErr = loadstring(content, "@" .. tostring(path))
    if not fn then
        return false, nil, "Compile error in " .. filename .. ": " .. tostring(compileErr)
    end
    local ok, result = pcall(fn)
    if not ok then
        return false, nil, "Runtime error in " .. filename .. ": " .. tostring(result)
    end
    return true, result, path
end

local function getTeleportQueueFn()
    if type(queue_on_teleport) == "function" then return queue_on_teleport end
    if type(queueonteleport) == "function" then return queueonteleport end
    if type(syn) == "table" and type(syn.queue_on_teleport) == "function" then return syn.queue_on_teleport end
    if type(fluxus) == "table" and type(fluxus.queue_on_teleport) == "function" then return fluxus.queue_on_teleport end
    return nil
end

local function getClearQueueFn()
    if type(clear_teleport_queue) == "function" then return clear_teleport_queue end
    if type(clearteleportqueue) == "function" then return clearteleportqueue end
    if type(clear_tp_queue) == "function" then return clear_tp_queue end
    return nil
end

local function isTeleportAutoloadEnabled()
    if ENV._AP_AUTOLOAD_TELEPORT ~= nil then
        return ENV._AP_AUTOLOAD_TELEPORT == true
    end
    local _, raw = findWorkspaceFile("AutoHub_Config.json")
    if raw then
        local ok, decoded = pcall(function() return HttpService:JSONDecode(raw) end)
        if ok and type(decoded) == "table" and type(decoded.meta) == "table" and decoded.meta.AutoLoadTeleport ~= nil then
            return decoded.meta.AutoLoadTeleport == true
        end
    end
    return true
end

local function buildReloadSnippet()
    local loaderPath = findWorkspaceFile("AutoHub_Loader.luau")
    if loaderPath then
        return string.format(
            "task.delay(1.5, function() if isfile and isfile(%q) then loadstring(readfile(%q))() end end)",
            loaderPath, loaderPath
        )
    end
    local base = (type(ENV._AP_BASE_URL) == "string" and ENV._AP_BASE_URL ~= "") and ENV._AP_BASE_URL:gsub("/+$", "") or DEFAULT_RAW_BASE
    return string.format(
        "task.delay(1.5, function() local ok, b = pcall(game.HttpGet, game, %q); if not ok or type(b) ~= 'string' or #b < 100 then b = game:HttpGet(%q) end; loadstring(b)() end)",
        base .. "/AutoHub_Loader.luau",
        DEFAULT_CDN_BASE .. "/AutoHub_Loader.luau"
    )
end

local function queueReloadNow()
    local qfn = getTeleportQueueFn()
    if not qfn then return false, "queue_on_teleport unavailable" end
    local snippet = buildReloadSnippet()
    if not snippet then return false, "AutoHub_Loader.luau not found in workspace" end
    local clearFn = getClearQueueFn()
    if clearFn then pcall(clearFn) end
    local ok, err = pcall(qfn, snippet)
    return ok, err
end

ENV._AP_QUEUE_TELEPORT = queueReloadNow
ENV._AP_CLEAR_TELEPORT = function()
    local clearFn = getClearQueueFn()
    if clearFn then pcall(clearFn) end
end

if not ENV._AP_TELEPORT_HOOKED then
    ENV._AP_TELEPORT_HOOKED = true
    LocalPlayer.OnTeleport:Connect(function(teleportState)
        if teleportState == Enum.TeleportState.Started or teleportState == Enum.TeleportState.InProgress then
            if isTeleportAutoloadEnabled() then
                queueReloadNow()
            end
        end
    end)
end

if isAPL then
    local aplOk, aplEng, aplErr = loadModuleFile("APL_Engine.luau")
    if aplOk and type(aplEng) == "table" and type(aplEng.Start) == "function" then
        ENV._APL_ENGINE = aplEng
    else
        warn("[AutoHub Loader] APL_Engine:", aplErr)
    end
    if isTeleportAutoloadEnabled() then
        pcall(queueReloadNow)
    end
    local aplUiOk, _, aplUiErr = loadModuleFile("APL_UI.luau")
    if not aplUiOk then
        warn("[AutoHub Loader] APL_UI:", aplUiErr)
    end
    return
end

-- 1. Load Placement Engine (Anime Adventures)
local apOk, apEngine, apErr = loadModuleFile("AutoPlacement.luau")
if apOk and type(apEngine) == "table" and type(apEngine.Start) == "function" then
    ENV._AP_ENGINE = apEngine
else
    warn("[AutoHub Loader] AutoPlacement:", apErr)
end

-- 2. Load Main Engine
local amOk, amEngine, amErr = loadModuleFile("AutoMain.luau")
if amOk and type(amEngine) == "table" and type(amEngine.Start) == "function" then
    ENV._AM_ENGINE = amEngine
else
    warn("[AutoHub Loader] AutoMain:", amErr)
end

-- 2b. Load Summer Engine
local asOk, asEngine, asErr = loadModuleFile("AutoSummer.luau")
if asOk and type(asEngine) == "table" and type(asEngine.Start) == "function" then
    ENV._AS_ENGINE = asEngine
else
    warn("[AutoHub Loader] AutoSummer:", asErr)
end

-- 2c. Load Webhook Engine
local awOk, awEngine, awErr = loadModuleFile("AutoWebhook.luau")
if awOk and type(awEngine) == "table" and type(awEngine.Start) == "function" then
    ENV._AW_ENGINE = awEngine
else
    warn("[AutoHub Loader] AutoWebhook:", awErr)
end

-- 2d. Load Misc, Events & Extras Engines
local amiscOk, amiscEngine, amiscErr = loadModuleFile("AutoMisc.luau")
if amiscOk and type(amiscEngine) == "table" and type(amiscEngine.Start) == "function" then
    ENV._AMISC_ENGINE = amiscEngine
else
    warn("[AutoHub Loader] AutoMisc:", amiscErr)
end

local aevOk, aevEngine, aevErr = loadModuleFile("AutoEvents.luau")
if aevOk and type(aevEngine) == "table" and type(aevEngine.Start) == "function" then
    ENV._AEV_ENGINE = aevEngine
else
    warn("[AutoHub Loader] AutoEvents:", aevErr)
end

local aexOk, aexEngine, aexErr = loadModuleFile("AutoExtras.luau")
if aexOk and type(aexEngine) == "table" and type(aexEngine.Start) == "function" then
    ENV._AEX_ENGINE = aexEngine
else
    warn("[AutoHub Loader] AutoExtras:", aexErr)
end

-- 3. Pre-queue reload if enabled
if isTeleportAutoloadEnabled() then
    pcall(queueReloadNow)
end

-- 4. Launch UI Control Center
local uiOk, _, uiErr = loadModuleFile("AutoPlacement_UI.luau")
if not uiOk then
    warn("[AutoHub Loader] AutoPlacement_UI:", uiErr)
end

--[[
    AutoHub_PartyAutoexec.luau — Nexus Party Sync + AutoHub AutoExec Bridge
    Waits for configured Nexus Cloud party members in Lobby (8304191830),
    then boots AutoHub_Loader.luau locally (or immediately if already in a match).
    Keeps Watchdog Heartbeat compatibility with NexusRobloxManager / MuMu.
]]

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local Players     = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local GuiService  = game:GetService("GuiService")
local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait()

local PARTY_API_URL  = "https://nexuse-website.vercel.app/api/party"
local CACHE_FILE     = "nexus_party_sync_cache.json"
local LOBBY_PLACE_ID = 8304191830
local AA_UNIVERSE_ID = 3183403065
local APL_UNIVERSE_ID = 10774764208
local function isAnimeAdventuresGame()
    local gid = tonumber(game.GameId) or 0
    local pid = tonumber(game.PlaceId) or 0
    return gid == AA_UNIVERSE_ID or pid == LOBBY_PLACE_ID or pid == 8349889591
end
local function isAnimePixelLegendsGame()
    local gid = tonumber(game.GameId) or 0
    local pid = tonumber(game.PlaceId) or 0
    return gid == APL_UNIVERSE_ID or pid == 127888232241302
end

local RAW_HUB_URL = "https://raw.githubusercontent.com/PeeKillxa/AA_BBPCENTER/main/AutoHub_AllInOne.luau"
local CDN_HUB_URL = "https://cdn.jsdelivr.net/gh/PeeKillxa/AA_BBPCENTER@main/AutoHub_AllInOne.luau"

local LOADER_CANDIDATES = {
    "AutoHub_Loader.luau",
    "AnimeAdventures_AutoPlacement_Bundle/AutoHub_Loader.luau",
    "AutoHub_AllInOne.luau",
    "AnimeAdventures_AutoPlacement_Bundle/AutoHub_AllInOne.luau",
}

local function launchAutoHub()
    if type(readfile) == "function" and type(loadstring) == "function" then
        for _, path in ipairs(LOADER_CANDIDATES) do
            if type(isfile) ~= "function" or isfile(path) then
                local ok, content = pcall(readfile, path)
                if ok and type(content) == "string" and #content > 10 then
                    local fn, cErr = loadstring(content, "@" .. path)
                    if fn then
                        local runOk, rErr = pcall(fn)
                        if runOk then return true end
                        warn("[AutoHub PartyExec] Loader runtime error:", rErr)
                    else
                        warn("[AutoHub PartyExec] Loader compile error:", cErr)
                    end
                end
            end
        end
    end
    if type(loadstring) == "function" then
        local okRaw, body = pcall(function() return game:HttpGet(RAW_HUB_URL) end)
        if not okRaw or type(body) ~= "string" or #body < 100 then
            okRaw, body = pcall(function() return game:HttpGet(CDN_HUB_URL) end)
        end
        if okRaw and type(body) == "string" and #body > 100 then
            local fn, cErr = loadstring(body, "@AutoHub_AllInOne.luau")
            if fn then
                local runOk, rErr = pcall(fn)
                if runOk then return true end
                warn("[AutoHub PartyExec] Remote runtime error:", rErr)
            else
                warn("[AutoHub PartyExec] Remote compile error:", cErr)
            end
        end
    end
    warn("[AutoHub PartyExec] Failed to load AutoHub locally and remotely.")
    return false
end

-- 1. Watchdog Heartbeat Bridge (compatible with NexusRobloxManager / Emu_Watchdog)
task.spawn(function()
    pcall(function()
        local hbFile = "watchdog_heartbeat.txt"
        local rkFile = "executor_check_" .. tostring(LocalPlayer.Name) .. ".txt"
        local dcFile = "watchdog_disconnected.txt"
        local isDisc = false

        if type(delfile) == "function" and type(isfile) == "function" and isfile(dcFile) then
            pcall(delfile, dcFile)
        end

        local function pulse()
            if isDisc or type(writefile) ~= "function" then return end
            local now = tostring(os.time())
            pcall(writefile, hbFile, now .. "\n")
            pcall(writefile, rkFile, "working:" .. now .. "\n")
        end
        pulse()

        LocalPlayer.OnTeleport:Connect(function()
            isDisc = false
            if type(delfile) == "function" and type(isfile) == "function" and isfile(dcFile) then
                pcall(delfile, dcFile)
            end
            pulse()
        end)

        GuiService.ErrorMessageChanged:Connect(function(msg)
            pcall(function()
                local code = GuiService:GetErrorCode().Value
                local m = tostring(msg or ""):lower()
                if code == 285 or m:find("disconnectclientinitiated", 1, true) or m:find("teleport", 1, true) or m:find("joining", 1, true) then
                    return
                end
                if code >= Enum.ConnectionError.DisconnectErrors.Value then
                    isDisc = true
                    if type(delfile) == "function" and type(isfile) == "function" and isfile(hbFile) then pcall(delfile, hbFile) end
                    if type(writefile) == "function" then
                        pcall(writefile, dcFile, string.format("GuiService Error [Code %d]: %s\n", code, tostring(msg)))
                    end
                end
            end)
        end)

        while task.wait(5) do
            if not isDisc then pulse() end
        end
    end)
end)

-- 2. Party Sync Verification (Lobby Only) -> Boot AutoHub
local function loadCachedConfig()
    if type(isfile) == "function" and type(readfile) == "function" and isfile(CACHE_FILE) then
        local ok, data = pcall(function() return HttpService:JSONDecode(readfile(CACHE_FILE)) end)
        if ok and type(data) == "table" and type(data.members) == "table" then
            return data
        end
    end
    return nil
end

local function fetchLivePartyConfig()
    local cached = loadCachedConfig()
    local ok, raw = pcall(function() return game:HttpGet(PARTY_API_URL .. "?t=" .. tostring(os.time())) end)
    if ok and type(raw) == "string" and #raw > 10 then
        local decOk, res = pcall(function() return HttpService:JSONDecode(raw) end)
        if decOk and type(res) == "table" and res.ok and type(res.state) == "table" then
            if type(writefile) == "function" then
                pcall(function() writefile(CACHE_FILE, HttpService:JSONEncode(res.state)) end)
            end
            return res.state
        end
    end
    return cached or { enabled = false, lobby_only = true, lobby_place_id = LOBBY_PLACE_ID, settle_delay_seconds = 2, members = {} }
end

local function verifyParty(cfg)
    if cfg.enabled == false then return true, 0, 0 end
    local active = {}
    for _, m in ipairs(cfg.members or {}) do
        if m.enabled ~= false then table.insert(active, m) end
    end
    if #active == 0 then return true, 0, 0 end

    local players = Players:GetPlayers()
    local requireChar = (cfg.wait_for_character ~= false)
    local present = 0

    for _, member in ipairs(active) do
        local target = tostring(member.name or ""):lower()
        local aliases = type(member.aliases) == "table" and member.aliases or {}
        local matched = nil
        for _, p in ipairs(players) do
            local u = tostring(p.Name or ""):lower()
            local d = tostring(p.DisplayName or ""):lower()
            if u == target or d == target then
                matched = p
                break
            end
            for _, a in ipairs(aliases) do
                local al = tostring(a):lower()
                if u == al or d == al then matched = p break end
            end
            if matched then break end
        end
        if matched and (not requireChar or (matched.Character and matched.Character:FindFirstChild("HumanoidRootPart"))) then
            present += 1
        end
    end
    return present == #active, present, #active
end

task.spawn(function()
    do
        local tWait = os.clock()
        while (tonumber(game.GameId) or 0) == 0 and (os.clock() - tWait) < 2.0 do
            task.wait(0.1)
        end
        if isAnimePixelLegendsGame() then
            print("[AutoHub PartyExec] Anime Pixel Legends detected -> launching APL Hub immediately")
            launchAutoHub()
            return
        end
        if not isAnimeAdventuresGame() then
            warn(string.format("[AutoHub PartyExec] Blocked: Unsupported game (GameId=%d, PlaceId=%d). Not launching AutoHub.", tonumber(game.GameId) or 0, tonumber(game.PlaceId) or 0))
            pcall(function()
                game:GetService("StarterGui"):SetCore("SendNotification", {
                    Title = "BBP Center · Wrong Game",
                    Text = "รองรับเฉพาะ Anime Adventures & Anime Pixel Legends เท่านั้น",
                    Duration = 6,
                })
            end)
            return
        end
    end

    local cfg = fetchLivePartyConfig()
    local targetLobby = tonumber(cfg.lobby_place_id) or LOBBY_PLACE_ID
    local lobbyOnly = (cfg.lobby_only ~= false)

    if lobbyOnly and game.PlaceId ~= targetLobby then
        print("[AutoHub PartyExec] In-Match detected -> launching AutoHub immediately")
        launchAutoHub()
        return
    end

    local lastSync = os.clock()
    while true do
        if lobbyOnly and game.PlaceId ~= targetLobby then
            launchAutoHub()
            return
        end
        if os.clock() - lastSync >= 9 then
            lastSync = os.clock()
            cfg = fetchLivePartyConfig()
            targetLobby = tonumber(cfg.lobby_place_id) or LOBBY_PLACE_ID
            lobbyOnly = (cfg.lobby_only ~= false)
        end
        local ready = verifyParty(cfg)
        if ready then
            local delaySec = tonumber(cfg.settle_delay_seconds) or 2
            if delaySec > 0 then task.wait(delaySec) end
            if verifyParty(cfg) then
                print("[AutoHub PartyExec] Party ready -> launching AutoHub")
                launchAutoHub()
                return
            end
        end
        task.wait(1.5)
    end
end)

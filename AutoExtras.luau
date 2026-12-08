--[[
    AutoExtras.luau — Anime Adventures Relics, Evolve, Worthiness, Priority, Teams & Macro/Setups Engine
    Handles:
      - Progression: AutoRelics (craft_item), AutoEvolve (evolve_unit), AutoWorthiness (reroll_base_stats_all/specific)
      - Priority: Ordered JoinPriority list + BackToLobbyOnDailyReset
      - Teams: AutoTeamSwap (load_team_loadout per mode)
      - Macro & Setups: Record / Play / Delete / Export (BBPM1;) / Import macros + Mode/Map setups
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
local LOBBY_PLACE_ID = 8304191830
local MACROS_FILE = "AutoHub_Macros.json"

local ENV = _G
do
    if type(getgenv) == "function" then
        local ok, g = pcall(getgenv)
        if ok and type(g) == "table" then ENV = g end
    end
end

local AutoExtras = {}

local DEFAULT_JOIN_PRIORITY = {
    "Daily Challenge", "Challenge", "Summer Hunt", "Dungeon",
    "Misty Village", "Event Tower", "Raid", "Artifact Stage",
    "Legend Stages", "Portals", "Infinity Mansion", "Relics",
    "Evolve", "Worthiness", "Cursed Womb", "Story",
}

local DEFAULT_CONFIG = {
    TickRate = 0.6,
    DryRun = false,

    -- Progression
    AutoRelics = false,
    RelicsToCraft = {},
    CraftUntilHave = 1,

    AutoEvolve = false,
    UnitsToEvolve = {},

    AutoWorthiness = false,
    UnitsToReroll = {},
    RerollMode = "Reroll All", -- Reroll All | Specific
    DmgGoal = "SSS",
    SpaGoal = "SSS",
    RangeGoal = "SSS",

    -- Priority & Teams
    JoinPriority = DEFAULT_JOIN_PRIORITY,
    BackToLobbyOnDailyReset = false,
    AutoTeamSwap = false,
    TeamByMode = {}, -- [modeName] = "Keep" or slot "1".."6"

    -- Macro & Setups
    ActiveMacro = "",
    PlayMacro = false,
    WorksOnAnyMap = false,
    AutoEquipMacroUnits = false,
    StepDelayMs = 350,
    Setups = {}, -- [targetName] = { playWith = "Auto Play"|"Macro", macro = "...", preset = "..." }
}

local function getUtcServerDayKey()
    local okT, ts = pcall(function() return workspace:GetServerTimeNow() end)
    local nowSec = (okT and type(ts) == "number" and ts > 1600000000) and math.floor(ts) or os.time()
    return os.date("!%Y-%m-%d", nowSec)
end

local state = {
    running = false,
    recording = false,
    recordName = "",
    recordSteps = {},
    recordOrigin = Vector3.zero,
    thread = nil,
    cfg = nil,
    status = "Idle",
    stepIdx = 0,
    stepTotal = 0,
    macros = {},
    cachedData = nil,
    cachedSession = nil,
    nextProgAt = 0,
    hookInstalled = false,
    lastDay = getUtcServerDayKey(),
}

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, sv in pairs(v) do out[k] = deepCopy(sv) end
    return out
end

local function mergeConfig(userCfg)
    local cfg = deepCopy(DEFAULT_CONFIG)
    if type(userCfg) == "table" then
        for k, v in pairs(userCfg) do
            if type(v) == "table" then cfg[k] = deepCopy(v) else cfg[k] = v end
        end
    end
    if type(cfg.JoinPriority) ~= "table" or #cfg.JoinPriority == 0 then
        cfg.JoinPriority = deepCopy(DEFAULT_JOIN_PRIORITY)
    end
    return cfg
end

local function loadMacrosFromDisk()
    if type(readfile) == "function" and (type(isfile) ~= "function" or isfile(MACROS_FILE)) then
        local ok, raw = pcall(readfile, MACROS_FILE)
        if ok and type(raw) == "string" and #raw > 2 then
            local okJ, dec = pcall(function() return HttpService:JSONDecode(raw) end)
            if okJ and type(dec) == "table" then state.macros = dec end
        end
    end
end

local function saveMacrosToDisk()
    if type(writefile) == "function" then
        pcall(function()
            writefile(MACROS_FILE, HttpService:JSONEncode(state.macros))
        end)
    end
end

local function isRateLimitText(v)
    if type(v) ~= "string" then return false end
    local low = v:lower()
    return low:find("too fast", 1, true) ~= nil
        or low:find("wait a bit", 1, true) ~= nil
        or low:find("rate limit", 1, true) ~= nil
end

local function invokeRemote(remote, ...)
    if not remote then return false, "remote_missing" end
    local inLobby = (game.PlaceId == LOBBY_PLACE_ID) or (workspace:FindFirstChild("_BASES") == nil)
    if inLobby then
        local now = os.clock()
        local rlUntil = tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0
        if now < rlUntil then
            return false, "rate_limited"
        end
        local lastAt = tonumber(ENV._AA_LAST_LOBBY_REMOTE_AT) or 0
        local gap = (lastAt + 0.55) - now
        if gap > 0 then
            task.wait(gap)
            if os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then
                return false, "rate_limited"
            end
        end
        ENV._AA_LAST_LOBBY_REMOTE_AT = os.clock()
    end
    local args = table.pack(...)
    local ok, r1, r2 = pcall(function()
        if remote:IsA("RemoteFunction") then
            return remote:InvokeServer(table.unpack(args, 1, args.n))
        elseif remote:IsA("RemoteEvent") then
            remote:FireServer(table.unpack(args, 1, args.n))
            return true
        end
        return false, "unsupported_remote"
    end)
    if inLobby and (isRateLimitText(r1) or isRateLimitText(r2)) then
        ENV._AA_RATE_LIMIT_UNTIL = math.max(tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0, os.clock() + 8.0)
        return false, "rate_limited"
    end
    return ok, r1, r2
end

local function getRemotes()
    local ep = ReplicatedStorage:FindFirstChild("endpoints")
    ep = ep and ep:FindFirstChild("client_to_server")
    local function r(name) return ep and ep:FindFirstChild(name) or nil end
    return {
        CraftItem = r("craft_item"),
        EvolveUnit = r("evolve_unit"),
        RerollAll = r("reroll_base_stats_all"),
        RerollSpecific = r("reroll_base_stats_specific"),
        LoadTeam = r("load_team_loadout"),
        SpawnUnit = r("spawn_unit"),
        UpgradeUnit = r("upgrade_unit_ingame"),
        SellUnit = r("sell_unit_ingame"),
        UseActive = r("use_active_attack"),
        BackToLobby = r("teleport_back_to_lobby"),
    }
end

local function loadGameData()
    if state.cachedData and state.cachedData.Loader then return state.cachedData end
    local out = { Loader = nil, Items = {}, Units = {}, Maps = {}, GUIService = nil, TravellingMerchantServiceClient = nil }
    local src = ReplicatedStorage:FindFirstChild("src")
    local loaderMod = src and src:FindFirstChild("Loader")
    if loaderMod then
        local okL, L = pcall(require, loaderMod)
        if okL and type(L) == "table" then out.Loader = L end
    end
    if out.Loader and type(out.Loader.load_data) == "function" then
        local _, items = pcall(out.Loader.load_data, nil, "Items")
        local _, units = pcall(out.Loader.load_data, nil, "Units")
        local _, maps = pcall(out.Loader.load_data, nil, "Maps")
        out.Items = type(items) == "table" and items or {}
        out.Units = type(units) == "table" and units or {}
        out.Maps = type(maps) == "table" and maps or {}
    end
    if out.Loader and type(out.Loader.load_client_service) == "function" then
        local _, g = pcall(out.Loader.load_client_service, nil, "GUIService")
        local _, t = pcall(out.Loader.load_client_service, nil, "TravellingMerchantServiceClient")
        out.GUIService = g
        out.TravellingMerchantServiceClient = t
    end
    if out.Loader then state.cachedData = out end
    return out
end

local function getSession()
    if state.cachedSession and type(state.cachedSession) == "table" and state.cachedSession.profile_data then
        return state.cachedSession
    end
    local data = loadGameData()
    for _, svc in ipairs({ data.TravellingMerchantServiceClient, data.GUIService }) do
        if type(svc) == "table" and type(svc.session) == "table" and svc.session.profile_data then
            state.cachedSession = svc.session
            return state.cachedSession
        end
    end
    return state.cachedSession
end

function AutoExtras.IsLobby()
    return game.PlaceId == LOBBY_PLACE_ID or workspace:FindFirstChild("_LOBBIES") ~= nil
end

function AutoExtras.GetCatalog()
    local data = loadGameData()
    local relics, evolvable, maps = {}, {}, {}
    for id, it in pairs(data.Items or {}) do
        if type(it) == "table" and it.item_group == "Relics" and it.name then
            table.insert(relics, { id = tostring(id), name = tostring(it.name) })
        end
    end
    table.sort(relics, function(a, b) return a.name < b.name end)

    for id, u in pairs(data.Units or {}) do
        if type(u) == "table" and type(u.evolve) == "table" and u.name then
            table.insert(evolvable, {
                id = tostring(id),
                name = tostring(u.name),
                rarity = u.rarity,
                model = u.model,
            })
        end
    end
    table.sort(evolvable, function(a, b) return a.name < b.name end)

    for id, m in pairs(data.Maps or {}) do
        if type(m) == "table" and m.name and not m.hidden then
            table.insert(maps, { id = tostring(id), name = tostring(m.name) })
        end
    end
    table.sort(maps, function(a, b) return a.name < b.name end)

    local macroNames = {}
    for k, _ in pairs(state.macros) do table.insert(macroNames, k) end
    table.sort(macroNames)

    return {
        Relics = relics,
        EvolvableUnits = evolvable,
        Maps = maps,
        MacroNames = macroNames,
        DefaultPriority = deepCopy(DEFAULT_JOIN_PRIORITY),
    }
end

function AutoExtras.GetLiveState()
    return {
        status = state.status,
        recording = state.recording,
        recordName = state.recordName,
        stepIdx = state.stepIdx,
        stepTotal = state.stepTotal,
        recordedCount = #state.recordSteps,
    }
end

local function computeMapOrigin()
    local road = workspace:FindFirstChild("_road")
    if road then
        local first = road:FindFirstChild("1") or road:FindFirstChildWhichIsA("BasePart")
        if first and first:IsA("BasePart") then return first.Position end
    end
    local bases = workspace:FindFirstChild("_BASES")
    if bases then
        local p = bases:FindFirstChildWhichIsA("BasePart", true)
        if p then return p.Position end
    end
    return Vector3.zero
end

local function installRecordHook()
    if state.hookInstalled or type(hookmetamethod) ~= "function" then return end
    state.hookInstalled = true
    local oldNamecall
    oldNamecall = hookmetamethod(game, "__namecall", function(self, ...)
        local method = type(getnamecallmethod) == "function" and getnamecallmethod() or ""
        if state.recording and (method == "InvokeServer" or method == "FireServer") and typeof(self) == "Instance" then
            local n = self.Name
            local args = table.pack(...)
            if n == "spawn_unit" and type(args[1]) == "string" and typeof(args[2]) == "CFrame" then
                local pos = args[2].Position - state.recordOrigin
                table.insert(state.recordSteps, { op = "spawn", uuid = args[1], x = pos.X, y = pos.Y, z = pos.Z, t = os.clock() })
            elseif n == "upgrade_unit_ingame" and typeof(args[1]) == "Instance" then
                local pp = args[1]:GetPivot().Position - state.recordOrigin
                table.insert(state.recordSteps, { op = "upg", name = args[1].Name, x = pp.X, y = pp.Y, z = pp.Z, t = os.clock() })
            elseif n == "sell_unit_ingame" and typeof(args[1]) == "Instance" then
                local pp = args[1]:GetPivot().Position - state.recordOrigin
                table.insert(state.recordSteps, { op = "sell", name = args[1].Name, x = pp.X, y = pp.Y, z = pp.Z, t = os.clock() })
            end
        end
        return oldNamecall(self, ...)
    end)
end

function AutoExtras.StartRecording(name)
    local clean = tostring(name or ""):match("^%s*(.-)%s*$") or ""
    if clean == "" then clean = "Macro_" .. tostring(os.time()) end
    state.recordName = clean
    state.recordSteps = {}
    state.recordOrigin = computeMapOrigin()
    state.recording = true
    state.status = "Recording: " .. clean
    installRecordHook()
    return true, clean
end

function AutoExtras.StopRecording()
    if not state.recording then return false, "Not recording" end
    state.recording = false
    if state.recordName ~= "" and #state.recordSteps > 0 then
        state.macros[state.recordName] = state.recordSteps
        saveMacrosToDisk()
        state.status = "Saved macro (" .. #state.recordSteps .. " steps)"
        return true, state.recordName
    end
    state.status = "Recording stopped (0 steps)"
    return false, "No steps captured"
end

function AutoExtras.DeleteMacro(name)
    if name and state.macros[name] then
        state.macros[name] = nil
        saveMacrosToDisk()
        return true
    end
    return false
end

function AutoExtras.ExportMacro(name)
    local m = name and state.macros[name]
    if not m then return false, "Select a saved macro first" end
    return true, "BBPM1;" .. HttpService:JSONEncode({ name = name, steps = m })
end

function AutoExtras.ImportMacro(raw)
    local txt = tostring(raw or ""):match("^%s*(.-)%s*$") or ""
    if txt:sub(1, 6) ~= "BBPM1;" then return false, "Expected BBPM1;... code" end
    local ok, dec = pcall(function() return HttpService:JSONDecode(txt:sub(7)) end)
    if not ok or type(dec) ~= "table" or type(dec.name) ~= "string" or type(dec.steps) ~= "table" then
        return false, "Invalid macro JSON"
    end
    state.macros[dec.name] = dec.steps
    saveMacrosToDisk()
    return true, "Imported " .. dec.name .. " (" .. #dec.steps .. " steps)"
end

local function stepProgressionLobby(cfg, remotes)
    if os.clock() < state.nextProgAt then return end
    state.nextProgAt = os.clock() + 4.0
    local data = loadGameData()
    local sess = getSession()
    if not sess then return end

    if cfg.AutoRelics and type(cfg.RelicsToCraft) == "table" then
        local invU = sess.inventory and sess.inventory.inventory_profile_data and sess.inventory.inventory_profile_data.unique_items or {}
        local ownedCount = {}
        for _, it in pairs(invU) do
            if type(it) == "table" and it.item_id then
                ownedCount[it.item_id] = (ownedCount[it.item_id] or 0) + 1
            end
        end
        local need = math.max(1, tonumber(cfg.CraftUntilHave) or 1)
        for id, en in pairs(cfg.RelicsToCraft) do
            if en == true and (ownedCount[id] or 0) < need and not cfg.DryRun then
                state.status = "Craft Relic: " .. id
                invokeRemote(remotes.CraftItem, id, 1)
                task.wait(0.3)
            end
        end
    end

    if cfg.AutoEvolve and type(cfg.UnitsToEvolve) == "table" then
        local owned = sess.collection and sess.collection.collection_profile_data and sess.collection.collection_profile_data.owned_units or {}
        for uuid, u in pairs(owned) do
            if type(u) == "table" and u.unit_id and cfg.UnitsToEvolve[u.unit_id] == true and not cfg.DryRun then
                state.status = "Evolve: " .. tostring(u.unit_id)
                invokeRemote(remotes.EvolveUnit, uuid)
                task.wait(0.35)
            end
        end
    end

    if cfg.AutoWorthiness and type(cfg.UnitsToReroll) == "table" then
        local owned = sess.collection and sess.collection.collection_profile_data and sess.collection.collection_profile_data.owned_units or {}
        for uuid, u in pairs(owned) do
            if type(u) == "table" and u.unit_id and cfg.UnitsToReroll[u.unit_id] == true and not cfg.DryRun then
                state.status = "Reroll Stats: " .. tostring(u.unit_id)
                invokeRemote(remotes.RerollAll, uuid)
                task.wait(0.35)
            end
        end
    end
end

local function playMacroInMatch(cfg, remotes)
    local steps = cfg.ActiveMacro ~= "" and state.macros[cfg.ActiveMacro]
    if not cfg.PlayMacro or type(steps) ~= "table" or #steps == 0 then return end
    local origin = computeMapOrigin()
    state.stepTotal = #steps
    local delaySec = math.clamp((tonumber(cfg.StepDelayMs) or 350) / 1000, 0.05, 5.0)
    for i, st in ipairs(steps) do
        if not state.running or not state.cfg or not state.cfg.PlayMacro or AutoExtras.IsLobby() then break end
        state.stepIdx = i
        local pos = origin + Vector3.new(st.x or 0, st.y or 0, st.z or 0)
        if st.op == "spawn" and st.uuid and not cfg.DryRun then
            invokeRemote(remotes.SpawnUnit, st.uuid, CFrame.new(pos))
        elseif (st.op == "upg" or st.op == "sell") and not cfg.DryRun then
            local units = workspace:FindFirstChild("_UNITS")
            if units then
                local best, bestD = nil, 6
                for _, u in ipairs(units:GetChildren()) do
                    local d = (u:GetPivot().Position - pos).Magnitude
                    if d < bestD then bestD = d; best = u end
                end
                if best then
                    invokeRemote(st.op == "upg" and remotes.UpgradeUnit or remotes.SellUnit, best)
                end
            end
        end
        task.wait(delaySec)
    end
    state.status = "Macro Finished (" .. state.stepTotal .. ")"
end

function AutoExtras.Step(userCfg)
    local cfg = userCfg and mergeConfig(userCfg) or state.cfg or DEFAULT_CONFIG
    local remotes = getRemotes()

    if cfg.BackToLobbyOnDailyReset and not AutoExtras.IsLobby() then
        local day = getUtcServerDayKey()
        if day ~= state.lastDay then
            state.lastDay = day
            if not cfg.DryRun then invokeRemote(remotes.BackToLobby) end
            return
        end
    end

    if AutoExtras.IsLobby() then
        stepProgressionLobby(cfg, remotes)
    else
        playMacroInMatch(cfg, remotes)
    end
end

function AutoExtras.SetConfig(userCfg)
    state.cfg = mergeConfig(userCfg)
    if type(ENV) == "table" then
        ENV._AA_JOIN_PRIORITY = deepCopy(state.cfg.JoinPriority)
    end
    return state.cfg
end

function AutoExtras.Start(userCfg)
    AutoExtras.Stop()
    loadMacrosFromDisk()
    state.cfg = mergeConfig(userCfg)
    state.lastDay = getUtcServerDayKey()
    if type(ENV) == "table" then
        ENV._AA_JOIN_PRIORITY = deepCopy(state.cfg.JoinPriority)
    end
    state.running = true
    state.status = "Extras Active"
    state.thread = task.spawn(function()
        while state.running do
            local activeCfg = state.cfg or DEFAULT_CONFIG
            local ok, err = pcall(AutoExtras.Step, activeCfg)
            if not ok then
                warn("[AutoExtras]", err)
            end
            task.wait(math.max(0.25, tonumber(activeCfg.TickRate) or 0.6))
        end
    end)
    return AutoExtras
end

function AutoExtras.Stop()
    state.running = false
    state.recording = false
    state.status = "Idle"
    if state.thread then
        pcall(task.cancel, state.thread)
        state.thread = nil
    end
end

loadMacrosFromDisk()

if type(ENV) == "table" then
    ENV._AEX_ENGINE = AutoExtras
end

return AutoExtras

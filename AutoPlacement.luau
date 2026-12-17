--[[
    AutoPlacement.luau — Standalone Anime Adventures Auto-Placement Engine (v2.0)
    Spatial grid scanning, hitbox packing, role-based scoring, live hot-config,
    3D in-world DryRun preview markers, Auto Buffs (Erwin/Wendy/Elfy),
    Auto Target Priority, and Auto Sell At Wave.

    Usage (in-match):
        local AutoPlace = loadstring(readfile("AutoPlacement.luau"))()
        AutoPlace.Start({
            TargetPathPos = 0.20,   -- 0.0 (spawn) -> 1.0 (base)
            AreaRadius = 18,        -- Combat search radius around path anchor (studs)
            PlaceFarms = true,
            AutoUpgrade = true,
            UpgradeFarmsFirst = true,
            AutoStart = true,
            AutoSkip = true,
            FaceRoad = true,
        })
        -- Live hot-update while running:
        -- AutoPlace.SetConfig({ TargetPathPos = 0.35, AutoUpgrade = false })
        -- 3D in-world spot preview:
        -- AutoPlace.ShowPreview3D(cfg) / AutoPlace.ClearPreview3D()
        -- Stop cleanly:
        -- AutoPlace.Stop()
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer

local AutoPlace = {}

local DEFAULT_CONFIG = {
    TargetPathPos = 0.20,
    AreaRadius = 18,
    SpotStep = 2,
    SpotMaxWidth = 30,
    CellSize = 8,
    UnitGap = 1.97,
    UnitGapTight = 1.50,
    UnitGapMax = 2.80,
    FarmGap = 2.80,
    SpawnGap = 6.0,
    MinRoadOffset = 3.0,
    PlaceFarms = true,
    AutoPlace = true,
    AutoPlayMode = "Manual", -- Manual | Smart
    SmartPlayStyle = "Balanced", -- Balanced | Aggressive | Economy | Boss
    PlaceFirst = "Script Decides", -- Script Decides | Farms | DPS | Hill | Ground
    ActivePreset = "Default",
    AutoEquipPresetUnits = false,
    FarmsBeforeAttackers = false,
    HybridPreferHill = false,
    FaceRoad = true,
    AutoUpgrade = false,
    UseUpgradeOrder = true,
    UpgradeFarmsFirst = true,
    SmartFarmUpgrade = false,
    AutoStart = false,
    AutoSkip = false,
    PlaceDelay = 0.35,
    TickInterval = 0.25,
    SlotEnabled = { true, true, true, true, true, true },
    SlotLimit = { 6, 6, 6, 6, 6, 6 },
    SlotOrder = { 1, 2, 3, 4, 5, 6 },
    SlotUpgradeOrder = { 1, 2, 3, 4, 5, 6 },
    SlotTargetPath = {}, -- Optional per-slot override: [slot] = 0.25
    SlotLane = {},       -- Optional per-slot lane pin: [slot] = 1..5
    LanePaths = {},      -- Advanced Lanes: [lane] = 0.0..1.0
    MapSpots = {},       -- [mapKey] = { x = number, y = number, z = number }
    UnitSpots = {},      -- [mapKey] = { [slot] = { x = number, y = number, z = number } }
    SlotMaxUpgrade = {}, -- Optional per-slot upgrade cap
    SlotTarget = {},     -- Optional per-slot priority: [slot] = "First"|"Last"|"Strongest"|"Closest"|"Boss"
    NoUpgradeIds = { erwin = true, wendy = true },
    -- New Auto Play Features
    PlaceAnywhere = false,
    StickToPlayers = false,
    AttackLeakedEnemies = false,
    LeakAheadPct = 0.08,
    LeakAttackers = {},  -- [unitId] = true; empty = any attacker
    AutoUseAbilities = false,
    AntiPunishments = false,
    ShowNextPlacement = false,
    ShowPlaceArea = false,
    -- Auto Buffs (active_attack)
    AutoCommander = false, -- erwin / commander
    AutoWindsong = false,  -- wendy / wenda / windsong
    AutoElfy = false,      -- leafa_evolved / elfy / sylph
    AutoBuffRebuff = false,
    BuffInterval = 0.8,
    BuffStaggerDelay = 15.0,
    -- Special Unit AI (Griffith / Mahoraga / Adaptation)
    AutoGriffith = false,
    GriffithStart = "All Units Placed", -- All Units Placed | At Wave
    GriffithWave = 10,
    AutoMahoraga = false,
    MahoragaMode = "Off", -- Off | BOSS | DEF | ATK
    MahoragaBossMode = "BOSS", -- Off | BOSS | DEF | ATK
    AutoAdapt = false,
    AdaptOrder = {}, -- preferred adaptation names in order (empty = first available)
    -- Wave Sell Triggers
    AutoSellFarmsAtWave = false,
    SellFarmsWave = 15,
    AutoSellAllAtWave = false,
    SellAllWave = 25,
    -- 3D Preview
    Preview3D = false,
    DrawDebug = false,
}

local BUFF_GROUPS = {
    { key = "AutoCommander", name = "Commander", patterns = { "erwin", "commander" } },
    { key = "AutoWindsong",  name = "Windsong",  patterns = { "wendy", "wenda", "windsong" } },
    { key = "AutoElfy",      name = "Elfy",      patterns = { "leafa_evolved", "elfy", "sylph" } },
}

local PREVIEW_FOLDER_NAME = "_AP_PREVIEW_3D"
local AREA_FOLDER_NAME = "_AP_PLACE_AREA"
local NEXT_FOLDER_NAME = "_AP_NEXT_PREVIEW"

local state = {
    running = false,
    thread = nil,
    cfg = nil,
    core = nil,
    spots = nil,
    mapBases = nil,
    mapTerrain = nil,
    mapGround = nil,
    mapHill = nil,
    wasFinished = false,
    lastWave = 0,
    matchStartedAt = 0,
    pending = {}, -- { pos = Vector3, expires = number, radius = number, uuid = string, id = string }
    pendingLeakSpawns = {}, -- { pos = Vector3, lane = number, expires = number }
    leakDeployed = {},      -- [model] = { lane = number, clearSince = number?, uuid = string }
    lastPlaceAt = {},
    failStreak = {},
    blockedUntil = {},
    badSpots = {},
    learnedGlobalCap = {},
    learnedUnitCap = {},
    lastSpawnAttempt = nil,
    msgConn = nil,
    msgGuiRef = nil,
    lastVoteStart = 0,
    lastVoteSkip = 0,
    lastWalkAt = 0,
    nextWalkGap = 6,
    lastFarmAction = "place",
    lastAreaRenderAt = 0,
    nextPreviewSig = nil,
    nextPreviewLabel = nil,
    pickConn = nil,
    pickKeyConn = nil,
    lastBuffAt = setmetatable({}, { __mode = "k" }),
    lastGroupBuffAt = {},
    lastPriorityAt = setmetatable({}, { __mode = "k" }),
    priorityCycles = setmetatable({}, { __mode = "k" }),
    soldFarms = false,
    soldAll = false,
    sellAttemptedModels = setmetatable({}, { __mode = "k" }),
    unsellableIds = {},
    lastAction = "Idle",
    thought = "Idle",
    thoughtKind = "idle",
    actionFlashText = nil,
    actionFlashKind = nil,
    actionFlashUntil = 0,
    nextPlace = nil,
    nextUpgrade = nil,
    preview3DActive = false,
}

local function displayUnitName(def, id)
    if type(def) == "table" and type(def.name) == "string" and def.name ~= "" then
        return def.name
    end
    return tostring(id or "Unit")
end

local function formatYenShort(n)
    n = math.max(0, math.floor(tonumber(n) or 0))
    if n >= 1000000 then
        return string.format("%.2fM", n / 1000000)
    elseif n >= 10000 then
        return string.format("%.1fk", n / 1000)
    end
    local s = tostring(n)
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return out
end

local function flashAction(text, kind, duration)
    state.actionFlashText = text
    state.actionFlashKind = kind or "place"
    state.actionFlashUntil = os.clock() + (duration or 1.6)
end

local function deepCopy(val)
    if type(val) ~= "table" then return val end
    local copy = {}
    for k, v in pairs(val) do
        copy[k] = deepCopy(v)
    end
    return copy
end

local function mergeConfig(userCfg)
    local cfg = deepCopy(DEFAULT_CONFIG)
    if type(userCfg) == "table" then
        for k, v in pairs(userCfg) do
            if type(v) == "table" and type(cfg[k]) == "table" then
                cfg[k] = deepCopy(v)
            else
                cfg[k] = v
            end
        end
    end
    return cfg
end

function AutoPlace.GetMapKey()
    local df = workspace:FindFirstChild("_DATA")
    if df then
        for _, field in ipairs({ "Level", "MapName", "Map", "World", "CurrentMap" }) do
            local obj = df:FindFirstChild(field)
            if obj and obj:IsA("ValueBase") then
                local s = tostring(obj.Value or ""):match("^%s*(.-)%s*$") or ""
                if s ~= "" and s ~= "nil" then return s end
            end
        end
    end
    local mf = workspace:FindFirstChild("_map") or workspace:FindFirstChild("_MAP")
    if mf then
        local first = mf:GetChildren()[1]
        if first and first.Name ~= "" then
            return mf.Name .. ":" .. first.Name
        end
    end
    return "place_" .. tostring(game.PlaceId)
end

function AutoPlace.GetLaneCount()
    if state.spots and state.spots.road and state.spots.road.laneMeta then
        local n = 0
        for _ in pairs(state.spots.road.laneMeta) do n += 1 end
        if n > 0 then return n end
    end
    return 1
end

local function invokeRemote(remote, ...)
    if not remote then return false, "remote_missing" end
    local args = table.pack(...)
    return pcall(function()
        if remote:IsA("RemoteFunction") then
            return remote:InvokeServer(table.unpack(args, 1, args.n))
        elseif remote:IsA("RemoteEvent") then
            remote:FireServer(table.unpack(args, 1, args.n))
            return true
        end
        return false
    end)
end

local function readStatValue(parent, name, fallback)
    local obj = parent and parent:FindFirstChild(name)
    if obj and obj:IsA("ValueBase") then
        local ok, val = pcall(function() return obj.Value end)
        if ok then return val end
    end
    return fallback
end

local function resolveCore()
    if state.core and state.core.PlacementCore and state.core.UnitCollection and state.core.SpawnRF then
        return state.core
    end

    local srcFolder = ReplicatedStorage:FindFirstChild("src")
    local loaderMod = srcFolder and srcFolder:FindFirstChild("Loader")
    local okLoader, Loader = false, nil
    if loaderMod then
        okLoader, Loader = pcall(require, loaderMod)
    end
    local placementCore, unitCollection, unitServiceCore, unitsData

    if okLoader and type(Loader) == "table" then
        local ok1, pc = pcall(Loader.load_core_service, nil, "PlacementCore")
        local ok2, uc = pcall(Loader.load_client_service, nil, "UnitCollectionServiceClient")
        local ok3, usc = pcall(Loader.load_core_service, nil, "UnitServiceCore")
        local ok4, ud = pcall(Loader.load_data, nil, "Units")
        if ok1 and type(pc) == "table" then placementCore = pc end
        if ok2 and type(uc) == "table" then unitCollection = uc end
        if ok3 and type(usc) == "table" then unitServiceCore = usc end
        if ok4 and type(ud) == "table" then unitsData = ud end
    end

    if type(unitsData) ~= "table" and srcFolder then
        local dataFolder = srcFolder:FindFirstChild("Data")
        local unitsMod = dataFolder and dataFolder:FindFirstChild("Units")
        if unitsMod then
            local okUnits, ud = pcall(require, unitsMod)
            if okUnits and type(ud) == "table" then unitsData = ud end
        end
    end

    local endpointsRoot = ReplicatedStorage:FindFirstChild("endpoints")
    local endpoints = endpointsRoot and endpointsRoot:FindFirstChild("client_to_server")

    state.core = {
        Loader = okLoader and Loader or nil,
        PlacementCore = placementCore,
        UnitCollection = unitCollection,
        UnitServiceCore = unitServiceCore,
        UnitsData = unitsData or {},
        SpawnRF = endpoints and endpoints:FindFirstChild("spawn_unit") or nil,
        UpgradeRF = endpoints and endpoints:FindFirstChild("upgrade_unit_ingame") or nil,
        SellRF = endpoints and endpoints:FindFirstChild("sell_unit_ingame") or nil,
        AbilityRF = endpoints and endpoints:FindFirstChild("use_active_attack") or nil,
        PriorityRF = endpoints and endpoints:FindFirstChild("change_priority") or nil,
        VoteStartRF = endpoints and endpoints:FindFirstChild("vote_start") or nil,
        VoteSkipRF = endpoints and endpoints:FindFirstChild("vote_wave_skip") or nil,
        VoteSkipHordeRF = endpoints and endpoints:FindFirstChild("vote_skip_horde") or nil,
    }
    return state.core
end

function AutoPlace.GetWave()
    local waveObj = workspace:FindFirstChild("_wave_num")
    if waveObj and waveObj:IsA("ValueBase") then
        local n = tonumber(waveObj.Value)
        if n then return math.floor(n) end
    end
    local dataFolder = workspace:FindFirstChild("_DATA")
    if dataFolder then
        for _, name in ipairs({ "wave", "Wave", "current_wave", "CurrentWave", "wave_num", "WaveNumber", "wave_number" }) do
            local obj = dataFolder:FindFirstChild(name)
            if obj and obj:IsA("ValueBase") then
                local n = tonumber(obj.Value)
                if n then return math.floor(n) end
            end
        end
    end
    local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local wavesGui = pgui and pgui:FindFirstChild("Waves")
    if wavesGui and (not wavesGui:IsA("LayerCollector") or wavesGui.Enabled) then
        local wn = wavesGui:FindFirstChild("WaveNumber", true)
        if wn and wn:IsA("TextLabel") then
            local n = tonumber(wn.Text:match("(%d+)"))
            if n then return n end
        end
        for _, d in ipairs(wavesGui:GetDescendants()) do
            if d:IsA("TextLabel") then
                local n = tonumber(d.Text:match("Wave%s*(%d+)")) or tonumber(d.Text:match("^(%d+)$"))
                if n then return n end
            end
        end
    end
    return 0
end

local function getTerrainFolders(core)
    local terrain = workspace:FindFirstChild("_terrain")
    local ground = (core.PlacementCore and core.PlacementCore.GroundRaycastParts) or (terrain and terrain:FindFirstChild("ground"))
    local hill = (core.PlacementCore and core.PlacementCore.HillRaycastParts) or (terrain and terrain:FindFirstChild("hill"))
    local rawTerrain = terrain and terrain:FindFirstChild("terrain")
    return ground, hill, rawTerrain
end

local function raycastPlacement(core, origin, dir, placeAnywhere)
    if placeAnywhere then
        local exclude = {}
        local uf = workspace:FindFirstChild("_UNITS")
        if uf then table.insert(exclude, uf) end
        for _, fName in ipairs({ PREVIEW_FOLDER_NAME, AREA_FOLDER_NAME, NEXT_FOLDER_NAME }) do
            local f = workspace:FindFirstChild(fName)
            if f then table.insert(exclude, f) end
        end
        for _, plr in ipairs(Players:GetPlayers()) do
            if plr.Character then table.insert(exclude, plr.Character) end
        end
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = exclude
        return workspace:Raycast(origin, dir, params)
    end
    if core.PlacementCore and core.PlacementCore._initialized and core.PlacementCore.raycast then
        return core.PlacementCore.raycast(origin, dir)
    end
    local ground, hill, rawTerrain = getTerrainFolders(core)
    local whitelist = {}
    if ground then table.insert(whitelist, ground) end
    if hill then table.insert(whitelist, hill) end
    if rawTerrain then table.insert(whitelist, rawTerrain) end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Include
    params.FilterDescendantsInstances = whitelist
    return workspace:Raycast(origin, dir, params)
end

local function isArenaSpotValid(core, pos)
    if not workspace:FindFirstChild("_arena") then
        return true
    end
    local pc = core and core.PlacementCore
    if pc and type(pc.arena_spot_ok) == "function" then
        local ok, res = pcall(pc.arena_spot_ok, pos)
        if ok then
            return res == true
        end
    end
    return true
end

local function isValidHit(core, inst, def, placeAnywhere)
    if not inst or inst.Name == "_donotplace" then return false, nil end
    local ground, hill = getTerrainFolders(core)
    local onHill = hill and inst:IsDescendantOf(hill) or false
    local onGround = ground and inst:IsDescendantOf(ground) or false

    if placeAnywhere then
        if def.hill_unit and not onHill then
            return true, "ground" -- allow placement on map/road even for hill units when PlaceAnywhere is on
        end
        return true, onHill and "hill" or "ground"
    end

    if core.PlacementCore and core.PlacementCore.is_valid_raycast_hit then
        if not core.PlacementCore.is_valid_raycast_hit(inst, def) then
            return false, nil
        end
    else
        if def.hill_unit then
            if not onHill then return false, nil end
        elseif def.hybrid_placement then
            if not onGround and not onHill then return false, nil end
        else
            if not onGround then return false, nil end
        end
    end

    if not onGround and not onHill then return false, nil end
    return true, onHill and "hill" or "ground"
end

local function parseArenaVec3(raw)
    if typeof(raw) == "Vector3" then return raw end
    if type(raw) ~= "string" then return nil end
    local x, y, z = raw:match("([%-%d%.]+)%s*,%s*([%-%d%.]+)%s*,%s*([%-%d%.]+)")
    if x and y and z then
        return Vector3.new(tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0)
    end
    return nil
end

local function collectArenaWaypoints()
    local arena = workspace:FindFirstChild("_arena")
    if not arena then return nil, nil, 0 end

    local basePos = parseArenaVec3(arena:GetAttribute("_base_centre"))
    if not basePos then
        local basesSub = arena:FindFirstChild("bases")
        local b1 = basesSub and basesSub:FindFirstChild("1")
        if b1 and b1:IsA("BasePart") then basePos = b1.Position end
    end
    if not basePos then return nil, nil, 0 end

    local floorY = tonumber(arena:GetAttribute("_floor_y")) or basePos.Y
    local keepOut = tonumber(arena:GetAttribute("_base_keep_out")) or 9.0
    basePos = Vector3.new(basePos.X, floorY, basePos.Z)

    local lanes = {}
    local routesRaw = arena:GetAttribute("_routes")
    if type(routesRaw) == "string" and #routesRaw > 0 then
        local byDoor = {}
        for entry in routesRaw:gmatch("[^;]+") do
            local x0, z0, x1, z1, dId = entry:match("([%-%d%.]+),([%-%d%.]+),([%-%d%.]+),([%-%d%.]+),?(%d*)")
            local nx0, nz0, nx1, nz1 = tonumber(x0), tonumber(z0), tonumber(x1), tonumber(z1)
            if nx0 and nz0 and nx1 and nz1 then
                local idx = tonumber(dId) or 1
                byDoor[idx] = byDoor[idx] or {}
                table.insert(byDoor[idx], { x0 = nx0, z0 = nz0, x1 = nx1, z1 = nz1 })
            end
        end

        for dIdx, segs in pairs(byDoor) do
            -- Chain directed segments from spawn door -> base, subsampled every ~6 studs
            local adj = {}
            local inDeg = {}
            local nodes = {}
            local function nKey(x, z)
                return tostring(math.floor(x * 10 + 0.5)) .. "," .. tostring(math.floor(z * 10 + 0.5))
            end
            for _, s in ipairs(segs) do
                local k0 = nKey(s.x0, s.z0)
                local k1 = nKey(s.x1, s.z1)
                nodes[k0] = Vector3.new(s.x0, floorY, s.z0)
                nodes[k1] = Vector3.new(s.x1, floorY, s.z1)
                adj[k0] = adj[k0] or {}
                table.insert(adj[k0], k1)
                inDeg[k1] = (inDeg[k1] or 0) + 1
            end

            -- Pick start node with inDeg == 0 farthest from basePos
            local startKey, bestD2 = nil, -1
            for k, p in pairs(nodes) do
                if (inDeg[k] or 0) == 0 then
                    local d2 = (p.X - basePos.X) ^ 2 + (p.Z - basePos.Z) ^ 2
                    if d2 > bestD2 then bestD2 = d2; startKey = k end
                end
            end
            if not startKey then
                for k, p in pairs(nodes) do
                    local d2 = (p.X - basePos.X) ^ 2 + (p.Z - basePos.Z) ^ 2
                    if d2 > bestD2 then bestD2 = d2; startKey = k end
                end
            end

            local pts = {}
            local visited = {}
            local cur = startKey
            local lastAdded = nil
            local steps = 0
            while cur and not visited[cur] and steps < 2000 do
                visited[cur] = true
                steps += 1
                local p = nodes[cur]
                if p and (not lastAdded or (p - lastAdded).Magnitude >= 6.0) then
                    table.insert(pts, p)
                    lastAdded = p
                end
                local nextList = adj[cur]
                if not nextList or #nextList == 0 then break end
                -- Choose unvisited neighbor closest to basePos
                local bestNext, bestDist = nil, math.huge
                for _, nk in ipairs(nextList) do
                    if not visited[nk] and nodes[nk] then
                        local np = nodes[nk]
                        local d2 = (np.X - basePos.X) ^ 2 + (np.Z - basePos.Z) ^ 2
                        if d2 < bestDist then bestDist = d2; bestNext = nk end
                    end
                end
                cur = bestNext
            end

            -- If chain only covered a small fraction, fall back to distance-sorted midpoints
            if #pts < 3 and #segs >= 3 then
                local mids = {}
                for _, s in ipairs(segs) do
                    local mx, mz = (s.x0 + s.x1) * 0.5, (s.z0 + s.z1) * 0.5
                    local d2 = (mx - basePos.X) ^ 2 + (mz - basePos.Z) ^ 2
                    table.insert(mids, { p = Vector3.new(mx, floorY, mz), d2 = d2 })
                end
                table.sort(mids, function(a, b) return a.d2 > b.d2 end)
                pts = {}
                lastAdded = nil
                for _, m in ipairs(mids) do
                    if not lastAdded or (m.p - lastAdded).Magnitude >= 7.0 then
                        table.insert(pts, m.p)
                        lastAdded = m.p
                    end
                end
            end

            if #pts >= 1 then
                if (pts[#pts] - basePos).Magnitude > 4.0 then
                    table.insert(pts, basePos)
                end
                if #pts >= 2 then
                    lanes[dIdx] = pts
                end
            end
        end
    end

    -- Fallback to open doors / horde spawns if _routes is not populated yet
    if next(lanes) == nil then
        local doorsRaw = arena:GetAttribute("_open_doors") or arena:GetAttribute("_horde_spawns")
        if type(doorsRaw) == "string" and #doorsRaw > 0 then
            local idx = 0
            for pairStr in doorsRaw:gmatch("[^;]+") do
                local dx, dz = pairStr:match("([%-%d%.]+)%s*,%s*([%-%d%.]+)")
                local ndx, ndz = tonumber(dx), tonumber(dz)
                if ndx and ndz then
                    idx += 1
                    local sp = Vector3.new(ndx, floorY, ndz)
                    local dir = basePos - sp
                    local dist = dir.Magnitude
                    if dist > 4 then
                        local u = dir / dist
                        -- Clamp outer point inside arena floor radius (~125 studs)
                        local startPt = (dist > 125) and (basePos - u * 115) or sp
                        local midPt = startPt:Lerp(basePos, 0.5)
                        lanes[idx] = { startPt, midPt, basePos }
                    end
                end
            end
        end
    end

    -- Final fallback: 4 cardinal rays into basePos
    if next(lanes) == nil then
        local dirs = {
            Vector3.new(0, 0, -65),
            Vector3.new(0, 0, 65),
            Vector3.new(-65, 0, 0),
            Vector3.new(65, 0, 0),
        }
        for i, off in ipairs(dirs) do
            lanes[i] = { basePos + off, basePos + off * 0.5, basePos }
        end
    end

    return lanes, basePos, keepOut
end

local function collectLaneWaypoints()
    local arenaLanes, arenaBase, arenaKeepOut = collectArenaWaypoints()
    if arenaLanes and next(arenaLanes) ~= nil then
        return arenaLanes, true, arenaBase, arenaKeepOut
    end

    local bases = workspace:FindFirstChild("_BASES")
    if not bases then return {}, false, nil, 0 end
    local group = bases:FindFirstChild("pve") or bases:FindFirstChild("player")
    if not group then
        for _, child in ipairs(bases:GetChildren()) do
            if child:FindFirstChild("LANES") then
                group = child
                break
            end
        end
    end
    local lanesFolder = group and group:FindFirstChild("LANES")
    if not lanesFolder then return {} end

    local laneIndices = {}
    for _, child in ipairs(lanesFolder:GetChildren()) do
        local idx = tonumber(child.Name)
        if idx then table.insert(laneIndices, idx) end
    end
    table.sort(laneIndices)

    local lanes = {}
    for _, laneIdx in ipairs(laneIndices) do
        local folder = lanesFolder:FindFirstChild(tostring(laneIdx))
        local pts = {}
        local spawnPart = folder and folder:FindFirstChild("spawn")
        if spawnPart and spawnPart:IsA("BasePart") then
            table.insert(pts, spawnPart.Position)
        end

        local numNodes = {}
        for _, child in ipairs(folder:GetChildren()) do
            local n = tonumber(child.Name)
            if n and child:IsA("BasePart") then
                table.insert(numNodes, { n = n, pos = child.Position })
            end
        end
        table.sort(numNodes, function(a, b) return a.n < b.n end)
        for _, node in ipairs(numNodes) do
            table.insert(pts, node.pos)
        end

        local finalPart = folder:FindFirstChild("final")
        if finalPart and finalPart:IsA("BasePart") then
            table.insert(pts, finalPart.Position)
        end

        if #pts >= 2 then
            lanes[laneIdx] = pts
        end
    end
    return lanes, false, nil, 0
end

local function buildRoadModel(lanes, cellSize, maxWidth)
    local allSegs = {}
    local laneMeta = {}
    local cells = {}
    local padCells = math.ceil(maxWidth / cellSize)

    for laneIdx, pts in pairs(lanes) do
        local cumDist = 0
        local segs = {}
        for i = 1, #pts - 1 do
            local a, b = pts[i], pts[i + 1]
            local dx, dz = b.X - a.X, b.Z - a.Z
            local d2 = dx * dx + dz * dz
            local segLen = math.sqrt(d2)
            local seg = {
                lane = laneIdx,
                x0 = a.X, y0 = a.Y, z0 = a.Z,
                dx = dx, dz = dz, d2 = d2,
                cum = cumDist, len = segLen,
            }
            table.insert(segs, seg)
            table.insert(allSegs, seg)
            cumDist += segLen

            local minCx = math.floor(math.min(a.X, b.X) / cellSize) - padCells
            local maxCx = math.floor(math.max(a.X, b.X) / cellSize) + padCells
            local minCz = math.floor(math.min(a.Z, b.Z) / cellSize) - padCells
            local maxCz = math.floor(math.max(a.Z, b.Z) / cellSize) + padCells
            for cx = minCx, maxCx do
                cells[cx] = cells[cx] or {}
                for cz = minCz, maxCz do
                    cells[cx][cz] = cells[cx][cz] or {}
                    table.insert(cells[cx][cz], seg)
                end
            end
        end
        laneMeta[laneIdx] = { len = cumDist, segs = segs, pts = pts }
    end

    return { laneMeta = laneMeta, allSegs = allSegs, cells = cells, cellSize = cellSize }
end

local function projectPoint(road, x, z)
    local cx = math.floor(x / road.cellSize)
    local cz = math.floor(z / road.cellSize)
    local col = road.cells[cx]
    local cand = col and col[cz]
    if not cand or #cand == 0 then
        return nil
    end

    local bestDistSq = math.huge
    local bestSeg, bestU, bestPx, bestPz = nil, 0, x, z
    for _, seg in ipairs(cand) do
        local u = 0
        if seg.d2 > 0 then
            u = math.clamp(((x - seg.x0) * seg.dx + (z - seg.z0) * seg.dz) / seg.d2, 0, 1)
        end
        local px = seg.x0 + u * seg.dx
        local pz = seg.z0 + u * seg.dz
        local dSq = (x - px) ^ 2 + (z - pz) ^ 2
        if dSq < bestDistSq then
            bestDistSq = dSq
            bestSeg = seg
            bestU = u
            bestPx = px
            bestPz = pz
        end
    end

    if not bestSeg then return nil end
    local laneInfo = road.laneMeta[bestSeg.lane]
    local totalLen = (laneInfo and laneInfo.len > 0) and laneInfo.len or 1
    local t = (bestSeg.cum + bestU * bestSeg.len) / totalLen
    return {
        lane = bestSeg.lane,
        t = t,
        off = math.sqrt(bestDistSq),
        roadX = bestPx,
        roadY = bestSeg.y0,
        roadZ = bestPz,
    }
end

local function roadPointAt(road, laneIdx, t)
    local meta = road.laneMeta[laneIdx]
    if not meta or #meta.segs == 0 then return nil end
    local targetDist = math.clamp(t, 0, 1) * meta.len
    for _, seg in ipairs(meta.segs) do
        if targetDist <= seg.cum + seg.len or seg == meta.segs[#meta.segs] then
            local u = seg.len > 0 and math.clamp((targetDist - seg.cum) / seg.len, 0, 1) or 0
            return Vector3.new(seg.x0 + u * seg.dx, seg.y0, seg.z0 + u * seg.dz)
        end
    end
    return meta.pts[#meta.pts]
end

--[[
    Scans the placement corridor around all road segments on a lattice,
    validates surfaces via PlacementCore.raycast, and returns precomputed SpotState.
]]
function AutoPlace.ScanMap(cfg)
    cfg = cfg or state.cfg or DEFAULT_CONFIG
    local core = resolveCore()
    local lanes, isArena, arenaBase, arenaKeepOut = collectLaneWaypoints()
    if next(lanes) == nil then return nil end

    local road = buildRoadModel(lanes, cfg.CellSize, cfg.SpotMaxWidth)
    local ground, hill = getTerrainFolders(core)
    local step = math.max(0.5, tonumber(cfg.SpotStep) or 2)
    local maxOff = isArena and math.max(cfg.SpotMaxWidth or 24, 34) or cfg.SpotMaxWidth

    local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
    for _, seg in ipairs(road.allSegs) do
        minX = math.min(minX, seg.x0, seg.x0 + seg.dx)
        maxX = math.max(maxX, seg.x0, seg.x0 + seg.dx)
        minZ = math.min(minZ, seg.z0, seg.z0 + seg.dz)
        maxZ = math.max(maxZ, seg.z0, seg.z0 + seg.dz)
    end

    local gxStart = math.floor((minX - maxOff) / step) * step
    local gxEnd = math.ceil((maxX + maxOff) / step) * step
    local gzStart = math.floor((minZ - maxOff) / step) * step
    local gzEnd = math.ceil((maxZ + maxOff) / step) * step

    local list, groundCount, hillCount = {}, 0, 0
    local budgetStart = os.clock()
    local placeAnywhere = cfg.PlaceAnywhere == true
    local minOff = placeAnywhere and 0 or (isArena and math.min(tonumber(cfg.MinRoadOffset) or 2, 1.5) or (tonumber(cfg.MinRoadOffset) or 3))
    local baseKeepOutSq = (isArena and arenaBase and arenaKeepOut > 0) and ((arenaKeepOut + 1.5) ^ 2) or 0

    for x = gxStart, gxEnd, step do
        for z = gzStart, gzEnd, step do
            local skipBaseRing = false
            if baseKeepOutSq > 0 and arenaBase then
                local bdx, bdz = x - arenaBase.X, z - arenaBase.Z
                if (bdx * bdx + bdz * bdz) < baseKeepOutSq then
                    skipBaseRing = true
                end
            end
            local proj = (not skipBaseRing) and projectPoint(road, x, z) or nil
            if proj and proj.off <= maxOff and proj.off >= minOff then
                local hit = raycastPlacement(core, Vector3.new(x, proj.roadY + 60, z), Vector3.new(0, -180, 0), placeAnywhere)
                if hit and hit.Instance and hit.Instance.Name ~= "_donotplace" then
                    local isHill = hill and hit.Instance:IsDescendantOf(hill) or false
                    local isGround = ground and hit.Instance:IsDescendantOf(ground) or false
                    local arenaOk = (not isArena) or isArenaSpotValid(core, hit.Position)
                    if arenaOk and (isGround or isHill or placeAnywhere) then
                        local spot = {
                            i = #list + 1,
                            k = proj.lane,
                            t = proj.t,
                            off = proj.off,
                            pos = hit.Position,
                            roadPos = Vector3.new(proj.roadX, proj.roadY, proj.roadZ),
                            inst = hit.Instance,
                            surface = isHill and "hill" or "ground",
                            isValidGround = isGround,
                            isValidHill = isHill,
                        }
                        table.insert(list, spot)
                        if isHill then hillCount += 1 else groundCount += 1 end
                    end
                end
            end
            if os.clock() - budgetStart > 0.008 then
                task.wait()
                budgetStart = os.clock()
            end
        end
    end

    local ss = {
        road = road,
        list = list,
        groundCount = groundCount,
        hillCount = hillCount,
        isArena = isArena == true,
        arenaBase = arenaBase,
        arenaKeepOut = arenaKeepOut or 9.0,
    }
    if #list == 0 then
        return nil
    end
    state.spots = ss
    return ss
end

local function isFarmDef(def, unitId)
    if type(def) ~= "table" then return false end
    if (tonumber(def.farm_amount) or 0) > 0 or def.is_farm == true then
        return true
    end
    if type(def.unit_type) == "string" and def.unit_type:lower():find("farm", 1, true) then
        return true
    end
    if type(def.upgrade) == "table" then
        for _, upg in pairs(def.upgrade) do
            if type(upg) == "table" and (tonumber(upg.farm_amount) or 0) > 0 then
                return true
            end
        end
    end
    local idLow = tostring(unitId or def.id or ""):lower()
    local nameLow = tostring(def.name or ""):lower()
    if idLow:find("bulma", 1, true) or idLow:find("bulby", 1, true)
        or idLow:find("speedwagon", 1, true) or idLow:find("takaroda", 1, true)
        or nameLow:find("bulby", 1, true) or nameLow:find("bulma", 1, true)
        or nameLow:find("speedcart", 1, true) or nameLow == "c.e.o." then
        return true
    end
    return false
end

local function isUniqueRec(rec)
    if not rec or type(rec.traits) ~= "table" then return false end
    for _, tr in pairs(rec.traits) do
        if type(tr) == "table" and tr.trait == "unique" then return true end
        if tr == "unique" then return true end
    end
    return false
end

local function getEquippedSlots(core, cfg)
    local result = {}
    if not core.UnitCollection then return result end
    local okEq, eq = pcall(core.UnitCollection.get_equipped_units)
    if not okEq or type(eq) ~= "table" then return result end
    for slotKey, uuid in pairs(eq) do
        local slotNum = tonumber(slotKey)
        if slotNum and cfg.SlotEnabled[slotNum] ~= false then
            local okRec, rec = pcall(core.UnitCollection.get_equipped_unit_by_uuid, uuid)
            local unitId = okRec and type(rec) == "table" and rec.unit_id or nil
            local def = unitId and core.UnitsData[unitId]
            if def then
                local gameCap = isUniqueRec(rec) and 1 or (def.spawn_cap or 6)
                local learnedCap = unitId and state.learnedUnitCap[unitId]
                if learnedCap then
                    gameCap = math.min(gameCap, learnedCap)
                end
                local globalCap = tonumber(def.global_spawn_cap or def.global_cap or def.max_global_units or def.global_limit)
                    or (unitId and state.learnedGlobalCap[unitId])
                    or nil
                local cap = gameCap
                local slotLim = cfg.SlotLimit and (cfg.SlotLimit[slotNum] or cfg.SlotLimit[tostring(slotNum)])
                if tonumber(slotLim) then
                    cap = math.min(cap, tonumber(slotLim))
                end
                local rawOrder = cfg.SlotOrder and (cfg.SlotOrder[slotNum] or cfg.SlotOrder[tostring(slotNum)])
                table.insert(result, {
                    slot = slotNum,
                    order = tonumber(rawOrder) or slotNum,
                    uuid = uuid,
                    id = unitId,
                    def = def,
                    rec = rec,
                    cap = cap,
                    gameCap = gameCap,
                    globalCap = globalCap,
                    isFarm = isFarmDef(def, unitId),
                })
            end
        end
    end
    local placeFirst = tostring(cfg.PlaceFirst or "Script Decides")
    local function isHillUnit(u)
        local d = u.def
        if type(d) ~= "table" then return false end
        return d.hill_unit == true or d.hybrid_placement == true or tostring(d.placement_type or ""):lower():find("hill", 1, true) ~= nil
    end
    table.sort(result, function(a, b)
        if placeFirst == "Farms" and a.isFarm ~= b.isFarm then
            return a.isFarm
        elseif placeFirst == "DPS" and a.isFarm ~= b.isFarm then
            return not a.isFarm
        elseif placeFirst == "Hill" then
            local ah, bh = (not a.isFarm) and isHillUnit(a), (not b.isFarm) and isHillUnit(b)
            if ah ~= bh then return ah end
        elseif placeFirst == "Ground" then
            local ag, bg = (not a.isFarm) and (not isHillUnit(a)), (not b.isFarm) and (not isHillUnit(b))
            if ag ~= bg then return ag end
        elseif cfg.FarmsBeforeAttackers and a.isFarm ~= b.isFarm then
            return a.isFarm
        end
        if a.order ~= b.order then
            return a.order < b.order
        end
        return a.slot < b.slot
    end)
    return result
end

local function snapshotPlacedUnits(core, cfg)
    local unitsFolder = workspace:FindFirstChild("_UNITS")
    local placed = {}
    local countByUuid = {}
    local countById = {}
    local globalCountById = {}
    local countByLane = {}
    local now = os.clock()

    if unitsFolder then
        for _, u in ipairs(unitsFolder:GetChildren()) do
            if CollectionService:HasTag(u, "player_units") and not CollectionService:HasTag(u, "minion_units") then
                local st = u:FindFirstChild("_stats")
                local plr = st and (st:FindFirstChild("player") or st:FindFirstChild("owner"))
                local isMine = plr and (plr.Value == LocalPlayer or tostring(plr.Value) == LocalPlayer.Name) or false
                local uuidVal = st and st:FindFirstChild("uuid")
                local uuid = uuidVal and uuidVal.Value or nil
                local uid = (st and st:FindFirstChild("id") and st.id.Value) or u.Name
                local udef = uid and core.UnitsData[uid]
                local farmFlag = (udef and isFarmDef(udef, uid))
                    or ((tonumber(readStatValue(st, "farm_amount", 0)) or 0) > 0)
                if uid then
                    globalCountById[uid] = (globalCountById[uid] or 0) + 1
                end
                if isMine then
                    if uuid then
                        countByUuid[uuid] = (countByUuid[uuid] or 0) + 1
                    end
                    if uid then
                        countById[uid] = (countById[uid] or 0) + 1
                    end
                end
                local hb = u:FindFirstChild("_hitbox")
                if hb and hb:IsA("BasePart") then
                    local radius = cfg.UnitGap
                    if hb:IsA("Part") and hb.Shape == Enum.PartType.Cylinder then
                        -- Keep real hitbox half-diameter (Bulma=5, Speedwagon=3, Defenses=2, DPS=1.86) so we NEVER collide with large farms/defenses!
                        radius = math.max(hb.Size.Z * 0.5 + 0.15, cfg.UnitGap)
                    else
                        radius = math.max(math.max(hb.Size.X, hb.Size.Z) * 0.5 + 0.15, cfg.UnitGap)
                    end
                    local p = u:GetPivot().Position
                    local proj = state.spots and projectPoint(state.spots.road, p.X, p.Z) or nil
                    local lane = proj and proj.lane or nil
                    table.insert(placed, {
                        pos = p, radius = radius, model = u, uuid = uuid, id = uid,
                        isMine = isMine, isFarm = farmFlag, lane = lane,
                    })
                    if isMine and not farmFlag and lane then
                        countByLane[lane] = (countByLane[lane] or 0) + 1
                    end
                end
            end
        end
    end

    local keptPending = {}
    for _, pend in ipairs(state.pending) do
        local spawnedAlready = pend.uuid and pend.beforeCount ~= nil and (countByUuid[pend.uuid] or 0) > pend.beforeCount
        if spawnedAlready then
            state.failStreak[pend.uuid] = nil
        elseif pend.expires > now then
            table.insert(keptPending, pend)
            table.insert(placed, { pos = pend.pos, radius = pend.radius, isMine = true, isFarm = pend.isFarm })
            if pend.uuid then
                countByUuid[pend.uuid] = (countByUuid[pend.uuid] or 0) + 1
            end
            if pend.id then
                countById[pend.id] = (countById[pend.id] or 0) + 1
                globalCountById[pend.id] = (globalCountById[pend.id] or 0) + 1
            end
        elseif pend.uuid and pend.beforeCount ~= nil then
            -- Pending spawn expired without any new unit appearing in _UNITS -> server rejected this spot (often nil return)
            if pend.spotIdx then
                state.badSpots[pend.spotIdx] = now + 60
                if state.spots and state.spots.list and pend.pos then
                    for _, sp in ipairs(state.spots.list) do
                        if (sp.pos - pend.pos).Magnitude <= 3.0 then
                            state.badSpots[sp.i] = now + 45
                        end
                    end
                end
            end
            local streak = (state.failStreak[pend.uuid] or 0) + 1
            state.failStreak[pend.uuid] = streak
            local backoff = streak <= 4 and 0.45 or math.min(20, 2.5 * (2 ^ (streak - 5)))
            state.blockedUntil[pend.uuid] = math.max(state.blockedUntil[pend.uuid] or 0, now + backoff)
        end
    end
    state.pending = keptPending

    return placed, countByUuid, countById, countByLane, globalCountById
end

local function isSpotFree(spot, neededGap, placed, placeAnywhere)
    -- Never shrink below actual unit/farm/defense hitbox gap even when PlaceAnywhere is ON (AA server strictly rejects hitbox overlaps!)
    local gapLimit = math.max(tonumber(neededGap) or 1.97, 1.95)
    local sx, sy, sz = spot.pos.X, spot.pos.Y, spot.pos.Z
    for _, other in ipairs(placed) do
        if math.abs(sy - other.pos.Y) < 4.5 then
            local distXZ = math.sqrt((sx - other.pos.X) ^ 2 + (sz - other.pos.Z) ^ 2)
            local otherR = math.max(tonumber(other.radius) or 1.95, 1.95)
            local gap = math.max(gapLimit, otherR)
            if distXZ < gap then
                return false
            end
        end
    end
    return true
end

local function chooseTargetLane(spots, countByLane)
    local bestLane, bestCount = 1, math.huge
    for laneIdx, _ in pairs(spots.road.laneMeta) do
        local c = countByLane[laneIdx] or 0
        if c < bestCount then
            bestCount = c
            bestLane = laneIdx
        end
    end
    return bestLane
end

local function analyzeOtherPlayerAnchors(placed)
    local sumByLane, countByLane = {}, {}
    local anyOther = false
    for _, u in ipairs(placed) do
        if not u.isMine and u.model and not u.isFarm then
            anyOther = true
            local lane = u.lane or 1
            sumByLane[lane] = (sumByLane[lane] or Vector3.zero) + u.pos
            countByLane[lane] = (countByLane[lane] or 0) + 1
        end
    end
    local centroids = {}
    for lane, total in pairs(sumByLane) do
        centroids[lane] = total / countByLane[lane]
    end
    return centroids, anyOther
end

local function resolveAnchorForUnit(unitEntry, cfg, ss, placed, countByLane)
    local mapKey = AutoPlace.GetMapKey()
    local slot = unitEntry and unitEntry.slot
    local rawSlotLane = slot and cfg.SlotLane and (cfg.SlotLane[slot] or cfg.SlotLane[tostring(slot)])
    local forcedLane = rawSlotLane and tonumber(rawSlotLane) or nil
    if forcedLane and not ss.road.laneMeta[forcedLane] then
        forcedLane = nil -- Lane not open yet / not on this map = placed like any unit
    end
    local targetLane = forcedLane or chooseTargetLane(ss, countByLane or {})

    -- 1. Unit Spot (skips Map Spot, Advanced Lanes, Stick To Players, and Unit Path)
    local unitSpot = slot and cfg.UnitSpots and cfg.UnitSpots[mapKey]
        and (cfg.UnitSpots[mapKey][slot] or cfg.UnitSpots[mapKey][tostring(slot)])
    if type(unitSpot) == "table" and unitSpot.x and unitSpot.y and unitSpot.z then
        local pt = Vector3.new(unitSpot.x, unitSpot.y, unitSpot.z)
        local proj = projectPoint(ss.road, pt.X, pt.Z)
        return {
            lane = (proj and proj.lane) or targetLane,
            t = (proj and proj.t) or cfg.TargetPathPos,
            anchorPt = pt,
            pointMode = true,
            lockLane = false,
            source = "unit_spot",
        }
    end

    -- 2. Map Spot (replaces Auto Place Path, Unit Path, and Advanced Lanes)
    local mapSpot = cfg.MapSpots and cfg.MapSpots[mapKey]
    if type(mapSpot) == "table" and mapSpot.x and mapSpot.y and mapSpot.z then
        local pt = Vector3.new(mapSpot.x, mapSpot.y, mapSpot.z)
        local proj = projectPoint(ss.road, pt.X, pt.Z)
        return {
            lane = forcedLane or (proj and proj.lane) or targetLane,
            t = (proj and proj.t) or cfg.TargetPathPos,
            anchorPt = pt,
            pointMode = true,
            lockLane = forcedLane ~= nil,
            source = "map_spot",
        }
    end

    -- 3. Stick To Players (before Auto Place Path, Unit Path, and Advanced Lanes)
    if cfg.StickToPlayers then
        local centroids, anyOther = analyzeOtherPlayerAnchors(placed or {})
        local multiPlayer = #Players:GetPlayers() > 1
        if multiPlayer and not anyOther and (os.clock() - (state.matchStartedAt or 0)) < 20 then
            return { waitPlayers = true, lane = targetLane }
        end
        local peerPt = centroids[targetLane]
        if peerPt then
            local proj = projectPoint(ss.road, peerPt.X, peerPt.Z)
            return {
                lane = targetLane,
                t = (proj and proj.t) or cfg.TargetPathPos,
                anchorPt = peerPt,
                pointMode = true,
                lockLane = forcedLane ~= nil,
                source = "stick_players",
            }
        end
    end

    -- 3.5 Heaven's Stadium 360-degree Base-Ring Defense Formation!
    -- In laneless Stadium arenas (4-10 open doors from all directions), every zombie converges on _base_centre.
    -- Cluster all DPS units tightly around _base_centre (11-24 studs) so EVERY unit covers ALL doors (5x-10x effective DPS!),
    -- and place bulky Farms (Bulma/Speedwagon) cleanly outside the DPS ring (32-55 studs) so they never steal base slots!
    if ss.isArena and ss.arenaBase and not forcedLane then
        return {
            lane = targetLane,
            t = 0.92,
            anchorPt = ss.arenaBase,
            pointMode = true,
            lockLane = false,
            arenaRing = true,
            arenaKeepOut = ss.arenaKeepOut or 9.0,
            source = unitEntry and unitEntry.isFarm and "arena_farm_outer" or "arena_base_ring",
        }
    end

    -- 4. Units On A Lane -> Lane %, or Unit's Custom Path -> Advanced Lanes -> Auto Place Path
    local lanePct = cfg.LanePaths and (cfg.LanePaths[targetLane] or cfg.LanePaths[tostring(targetLane)])
    local targetT
    if forcedLane then
        targetT = lanePct or cfg.TargetPathPos
    else
        targetT = (slot and cfg.SlotTargetPath and cfg.SlotTargetPath[slot]) or lanePct or cfg.TargetPathPos
    end
    return {
        lane = targetLane,
        t = targetT,
        anchorPt = roadPointAt(ss.road, targetLane, targetT),
        pointMode = false,
        lockLane = forcedLane ~= nil,
        source = forcedLane and "slot_lane" or "path",
    }
end

function AutoPlace.PickBestSpot(unitEntry, cfg, placed, countByLane, overrideAnchor)
    cfg = cfg or state.cfg or DEFAULT_CONFIG
    local core = resolveCore()
    local ss = state.spots or AutoPlace.ScanMap(cfg)
    if not ss or #ss.list == 0 then return nil end

    local def = unitEntry.def
    local resolved = overrideAnchor or resolveAnchorForUnit(unitEntry, cfg, ss, placed, countByLane)
    if resolved.waitPlayers then
        return nil, "waiting_players"
    end

    local targetLane = resolved.lane
    local targetT = resolved.t
    local anchorPt = resolved.anchorPt
    local placeAnywhere = cfg.PlaceAnywhere == true

    local minGap = unitEntry.isFarm and cfg.FarmGap or cfg.UnitGap
    local bestSpot, bestScore = nil, math.huge
    local nowSpot = os.clock()

    local isArenaRing = resolved.arenaRing == true
    local radiiToTry
    if isArenaRing then
        radiiToTry = unitEntry.isFarm
            and { 60, math.huge }
            or { math.max(cfg.AreaRadius or 18, 26), 44, math.huge }
    else
        radiiToTry = unitEntry.isFarm
            and { cfg.SpotMaxWidth, math.huge }
            or { cfg.AreaRadius, cfg.AreaRadius * 1.75, math.huge }
    end

    for _, searchR in ipairs(radiiToTry) do
        for _, spot in ipairs(ss.list) do
            local laneOk = isArenaRing or (spot.k == targetLane) or (searchR == math.huge and not resolved.lockLane)
            local spotBlocked = (state.badSpots[spot.i] or 0) > nowSpot
            if laneOk and not spotBlocked then
                local validSurface = isValidHit(core, spot.inst, def, placeAnywhere)
                if validSurface and isArenaSpotValid(core, spot.pos) and isSpotFree(spot, minGap, placed, placeAnywhere) then
                    local inRadius = true
                    local dAnchor = 0
                    if anchorPt then
                        dAnchor = math.sqrt((spot.pos.X - anchorPt.X) ^ 2 + (spot.pos.Z - anchorPt.Z) ^ 2)
                        if searchR < math.huge then
                            inRadius = (dAnchor <= searchR)
                        end
                    end

                    if inRadius then
                        local score
                        if isArenaRing then
                            local keepOut = resolved.arenaKeepOut or 9.0
                            if unitEntry.isFarm then
                                -- Place farms cleanly outside the 30-stud DPS base ring (ideal ~36 studs from base)
                                local propPenalty = (spot.isValidGround == true) and 0 or (spot.isValidHill == true and 400 or 1000)
                                local innerPenalty = (dAnchor < 30) and ((30 - dAnchor) * 25) or 0
                                score = propPenalty + innerPenalty + math.abs(dAnchor - 38) * 1.5
                            else
                                -- Pack DPS tightly around _base_centre (ideal ~keepOut + 3 = 12-22 studs) so EVERY unit covers ALL 360° doors!
                                local surfacePenalty = 0
                                if placeAnywhere and not spot.isValidGround and not spot.isValidHill then
                                    surfacePenalty += 500
                                end
                                if def.hybrid_placement then
                                    if cfg.HybridPreferHill and spot.surface ~= "hill" then surfacePenalty += 4
                                    elseif not cfg.HybridPreferHill and spot.surface ~= "ground" then surfacePenalty += 4 end
                                end
                                score = dAnchor * 3.0 + math.min(spot.off, 16) * 0.25 + surfacePenalty
                            end
                        elseif unitEntry.isFarm then
                            -- Strongly prefer real GroundRaycastParts even when PlaceAnywhere is enabled (avoid unplaceable edge cliffs/props!)
                            local propPenalty = (spot.isValidGround == true) and 0 or (spot.isValidHill == true and 400 or 1000)
                            score = propPenalty + (resolved.pointMode and dAnchor * 0.4 or 0) - spot.off + math.abs(spot.t - targetT) * 2
                        else
                            local surfacePenalty = 0
                            if placeAnywhere and not spot.isValidGround and not spot.isValidHill then
                                surfacePenalty += 500
                            end
                            if def.hybrid_placement then
                                if cfg.HybridPreferHill and spot.surface ~= "hill" then surfacePenalty += 4
                                elseif not cfg.HybridPreferHill and spot.surface ~= "ground" then surfacePenalty += 4 end
                            end
                            if resolved.pointMode then
                                score = dAnchor * 2.0 + spot.off * 0.4 + surfacePenalty
                            else
                                score = math.abs(spot.t - targetT) * 120 + spot.off * 1.5 + surfacePenalty
                            end
                        end

                        if score < bestScore then
                            bestScore = score
                            bestSpot = spot
                        end
                    end
                end
            end
        end
        if bestSpot then break end
    end

    return bestSpot
end

local function handleMatchVotes(core, cfg)
    local pgui = LocalPlayer:FindFirstChild("PlayerGui")
    if not pgui then return end
    local now = os.clock()

    if cfg.AutoStart and core.VoteStartRF and (now - (state.lastVoteStart or 0)) >= 2.0 then
        local voteGui = pgui:FindFirstChild("VoteStart")
        if voteGui and voteGui.Enabled then
            state.lastVoteStart = now
            invokeRemote(core.VoteStartRF)
        end
    end
    if cfg.AutoSkip and core.VoteSkipRF and (now - (state.lastVoteSkip or 0)) >= 2.0 then
        local skipGui = pgui:FindFirstChild("VoteSkip")
        if skipGui and skipGui.Enabled then
            state.lastVoteSkip = now
            invokeRemote(core.VoteSkipRF)
        end
    end
    if cfg.AutoSkip and core.VoteSkipHordeRF and (now - (state.lastVoteHorde or 0)) >= 2.0 then
        -- In Heaven's Stadium (_arena), let AutoEvents' dedicated AutoStadiumSkipHorde toggle control Horde Skipping
        -- so turning AutoStadiumSkipHorde OFF actually prevents lethal horde flooding on high floors (F150-200)!
        if not workspace:FindFirstChild("_arena") then
            local hordeGui = pgui:FindFirstChild("_HordeVote")
            if hordeGui and hordeGui.Enabled then
                state.lastVoteHorde = now
                invokeRemote(core.VoteSkipHordeRF)
            end
        end
    end
end

local function stepTargetPriority(core, cfg, equipped, placed)
    if not core.PriorityRF or type(cfg.SlotTarget) ~= "table" or next(cfg.SlotTarget) == nil then
        return
    end
    local uuidToSlot = {}
    for _, e in ipairs(equipped) do
        uuidToSlot[e.uuid] = e.slot
    end
    local now = os.clock()
    for _, u in ipairs(placed) do
        if u.isMine and u.model and u.uuid then
            local slot = uuidToSlot[u.uuid]
            local desired = slot and cfg.SlotTarget[slot]
            if desired and desired ~= "" and desired ~= "Default" then
                local st = u.model:FindFirstChild("_stats")
                local prio = st and st:FindFirstChild("priority")
                if prio and prio:IsA("StringValue") then
                    if string.lower(prio.Value) ~= string.lower(desired) then
                        local tries = state.priorityCycles[u.model] or 0
                        if tries < 8 and (now - (state.lastPriorityAt[u.model] or 0)) >= 0.35 then
                            state.lastPriorityAt[u.model] = now
                            state.priorityCycles[u.model] = tries + 1
                            invokeRemote(core.PriorityRF, u.model)
                            return
                        end
                    end
                end
            end
        end
    end
end

local function stepBuffs(core, cfg, placed)
    if not core.AbilityRF then return end
    local wantGroups = cfg.AutoCommander or cfg.AutoWindsong or cfg.AutoElfy
    if not wantGroups and not cfg.AutoUseAbilities then return end

    local now = os.clock()
    local minInterval = math.max(0.25, tonumber(cfg.BuffInterval) or 0.8)
    local stagger = math.max(0, tonumber(cfg.BuffStaggerDelay) or 15.0)
    local handledModels = {}

    for _, grp in ipairs(BUFF_GROUPS) do
        if cfg[grp.key] then
            local matching = {}
            for _, u in ipairs(placed) do
                if u.isMine and u.model then
                    local st = u.model:FindFirstChild("_stats")
                    local uid = string.lower(tostring(readStatValue(st, "id", u.model.Name)))
                    for _, pat in ipairs(grp.patterns) do
                        if string.find(uid, pat, 1, true) then
                            table.insert(matching, { model = u.model, stats = st })
                            handledModels[u.model] = true
                            break
                        end
                    end
                end
            end
            if #matching > 0 then
                local groupGap = (#matching > 1) and stagger or 0
                local lastGroup = state.lastGroupBuffAt[grp.name] or -math.huge
                if (now - lastGroup) >= groupGap then
                    for _, entry in ipairs(matching) do
                        local lastUnit = state.lastBuffAt[entry.model] or -math.huge
                        if (now - lastUnit) >= minInterval then
                            local cd = tonumber(readStatValue(entry.stats, "active_attack_cooldown", 0)) or 0
                            local lastCast = tonumber(readStatValue(entry.stats, "last_active_cast", -math.huge)) or -math.huge
                            if cd <= 0 or (tick() - lastCast) >= cd then
                                state.lastBuffAt[entry.model] = now
                                state.lastGroupBuffAt[grp.name] = now
                                state.lastAction = "Buff " .. grp.name
                                flashAction("Cast Buff: " .. grp.name, "buff", 1.5)
                                invokeRemote(core.AbilityRF, entry.model)
                                break
                            end
                        end
                    end
                end
            end
        end
    end

    if cfg.AutoUseAbilities then
        for _, u in ipairs(placed) do
            if u.isMine and u.model and not handledModels[u.model] then
                local st = u.model:FindFirstChild("_stats")
                if st then
                    local activeAtk = tostring(readStatValue(st, "active_attack", ""))
                    local cd = tonumber(readStatValue(st, "active_attack_cooldown", 0)) or 0
                    if (activeAtk ~= "" and activeAtk ~= "nil") or cd > 0 then
                        local lastUnit = state.lastBuffAt[u.model] or -math.huge
                        if (now - lastUnit) >= math.max(0.5, minInterval) then
                            local lastCast = tonumber(readStatValue(st, "last_active_cast", -math.huge)) or -math.huge
                            if cd <= 0 or (tick() - lastCast) >= cd then
                                state.lastBuffAt[u.model] = now
                                local abName = displayUnitName(u.id and core.UnitsData[u.id], u.id or u.model.Name)
                                state.lastAction = "Ability " .. abName
                                flashAction("Cast Ability: " .. abName, "buff", 1.5)
                                invokeRemote(core.AbilityRF, u.model)
                                return
                            end
                        end
                    end
                end
            end
        end
    end
end

local function isUnsellableUnit(def, st, id, model)
    if model and state.sellAttemptedModels[model] then
        return true
    end
    local idLow = type(id) == "string" and id:lower() or ""
    if idLow ~= "" then
        if state.unsellableIds[idLow] then return true end
        if idLow:find("bulby", 1, true) then return true end
    end
    if type(def) == "table" then
        if def.cannot_sell == true or def.cant_sell == true or def.unsellable == true or def.no_sell == true then
            return true
        end
        local nmLow = type(def.name) == "string" and def.name:lower() or ""
        if nmLow:find("bulby", 1, true) then return true end
    end
    if st then
        if readStatValue(st, "cannot_sell", false) == true
            or readStatValue(st, "cant_sell", false) == true
            or readStatValue(st, "unsellable", false) == true then
            return true
        end
    end
    if model then
        local mNameLow = tostring(model.Name or ""):lower()
        if mNameLow:find("bulby", 1, true) then return true end
    end
    return false
end

local function trySellUnitModel(core, u, def, st)
    if not u or not u.model or not core.SellRF then return false end
    if isUnsellableUnit(def, st, u.id, u.model) then return false end
    state.sellAttemptedModels[u.model] = true
    local ok, res = invokeRemote(core.SellRF, u.model)
    if not ok or res == false or (type(res) == "string" and res:lower():find("sell", 1, true)) then
        local idLow = type(u.id) == "string" and u.id:lower() or ""
        if idLow ~= "" and type(res) == "string" and (res:lower():find("cannot", 1, true) or res:lower():find("can't", 1, true) or res:lower():find("unsell", 1, true)) then
            state.unsellableIds[idLow] = true
        end
        return false
    end
    return true
end

local function stepSellAtWave(core, cfg, placed)
    if not core.SellRF then return end
    if not (cfg.AutoSellFarmsAtWave or cfg.AutoSellAllAtWave) then return end

    local wave = AutoPlace.GetWave()
    if wave <= 0 then return end

    if cfg.AutoSellFarmsAtWave and wave >= (tonumber(cfg.SellFarmsWave) or 15) then
        local firstSell = not state.soldFarms
        state.soldFarms = true
        local soldAny = false
        for _, u in ipairs(placed) do
            if u.isMine and u.model then
                local st = u.model:FindFirstChild("_stats")
                local def = u.id and core.UnitsData[u.id]
                local farmAmt = tonumber(readStatValue(st, "farm_amount", 0)) or 0
                if (farmAmt > 0 or (def and isFarmDef(def, u.id))) and not isUnsellableUnit(def, st, u.id, u.model) then
                    if firstSell and not soldAny then
                        state.failStreak = {}
                        state.blockedUntil = {}
                        state.lastAction = "Sell Farms @ W" .. tostring(wave)
                        state.thought = "Selling Farms @ Wave " .. tostring(wave)
                        state.thoughtKind = "sell"
                        flashAction("Selling Farms @ W" .. tostring(wave), "sell", 2.0)
                    end
                    soldAny = true
                    trySellUnitModel(core, u, def, st)
                    task.wait(0.08)
                end
            end
        end
    end

    if cfg.AutoSellAllAtWave and wave >= (tonumber(cfg.SellAllWave) or 25) then
        local firstSell = not state.soldAll
        state.soldAll = true
        if firstSell then
            state.failStreak = {}
            state.blockedUntil = {}
            state.lastAction = "Sell All @ W" .. tostring(wave)
            state.thought = "Selling All Units @ Wave " .. tostring(wave)
            state.thoughtKind = "sell"
            state.nextPlace = nil
            state.nextUpgrade = nil
            flashAction("Sold All Units @ W" .. tostring(wave), "sell", 2.5)
        end
        for _, u in ipairs(placed) do
            if u.isMine and u.model then
                local st = u.model:FindFirstChild("_stats")
                local def = u.id and core.UnitsData[u.id]
                if not isUnsellableUnit(def, st, u.id, u.model) then
                    trySellUnitModel(core, u, def, st)
                    task.wait(0.08)
                end
            end
        end
    end
end

local function collectUpgradeCandidates(core, cfg, placed)
    local yenObj = LocalPlayer:FindFirstChild("_stats") and LocalPlayer._stats:FindFirstChild("resource")
    local yen = yenObj and yenObj.Value or 0
    local allFarms, allOthers = {}, {}

    local uuidToSlot = {}
    if core.UnitCollection and type(core.UnitCollection.get_equipped_units) == "function" then
        local okEq, eq = pcall(core.UnitCollection.get_equipped_units)
        if okEq and type(eq) == "table" then
            for slotKey, uuid in pairs(eq) do
                local slotNum = tonumber(slotKey)
                if slotNum and slotNum >= 1 and slotNum <= 6 and uuid ~= nil then
                    uuidToSlot[uuid] = slotNum
                end
            end
        end
    end

    local capMap = type(cfg.SlotMaxUpgrade) == "table" and cfg.SlotMaxUpgrade or nil

    for _, u in ipairs(placed) do
        if u.isMine and u.model then
            local st = u.model:FindFirstChild("_stats")
            local id = st and st:FindFirstChild("id") and st.id.Value
            local upg = st and st:FindFirstChild("upgrade") and st.upgrade.Value or 0
            local def = id and core.UnitsData[id]
            if def and not (cfg.NoUpgradeIds and cfg.NoUpgradeIds[id]) and type(def.upgrade) == "table" then
                local slotNum = u.uuid and uuidToSlot[u.uuid] or nil
                local slotMax = nil
                if capMap then
                    if slotNum then
                        local v = capMap[slotNum]
                        if v == nil then v = capMap[tostring(slotNum)] end
                        if type(v) == "number" then slotMax = v end
                    end
                    if slotMax == nil and id and type(capMap[id]) == "number" then
                        slotMax = capMap[id]
                    end
                end
                if slotMax == nil or upg < slotMax then
                    local nextLvl = def.upgrade[upg + 1]
                    if nextLvl and nextLvl.cost then
                        local effectiveMax = slotMax ~= nil and math.min(#def.upgrade, slotMax) or #def.upgrade
                        local rawOrd = slotNum and type(cfg.SlotUpgradeOrder) == "table"
                            and (cfg.SlotUpgradeOrder[slotNum] or cfg.SlotUpgradeOrder[tostring(slotNum)]) or nil
                        local upgOrder = tonumber(rawOrd) or slotNum or 99
                        local entry = {
                            model = u.model,
                            id = id,
                            slot = slotNum,
                            upgOrder = upgOrder,
                            name = displayUnitName(def, id),
                            cost = nextLvl.cost,
                            upg = upg,
                            maxUpg = effectiveMax,
                            isFarm = isFarmDef(def, id),
                            farmAmt = tonumber(def.farm_amount) or 0,
                        }
                        if entry.isFarm then
                            local curWave = AutoPlace.GetWave()
                            local farmsSoldOut = state.soldFarms or (cfg.AutoSellFarmsAtWave == true and curWave >= (tonumber(cfg.SellFarmsWave) or 15))
                            if not farmsSoldOut then
                                table.insert(allFarms, entry)
                            end
                        else
                            table.insert(allOthers, entry)
                        end
                    end
                end
            end
        end
    end
    return yen, allFarms, allOthers
end

local function pickBestFarmUpgrade(cfg, yen, allFarms)
    if #allFarms == 0 then return nil, false end
    -- Main farm = highest upgrade order rank, then lowest upgrade stage / highest base payout
    table.sort(allFarms, function(a, b)
        if cfg.UseUpgradeOrder ~= false and a.upgOrder ~= b.upgOrder then
            return a.upgOrder < b.upgOrder
        end
        if a.upg ~= b.upg then return a.upg < b.upg end
        if a.farmAmt ~= b.farmAmt then return a.farmAmt > b.farmAmt end
        return a.cost > b.cost
    end)
    local primary = allFarms[1]
    if yen >= primary.cost then
        return primary, true
    end
    if cfg.SmartFarmUpgrade then
        local affordable = {}
        for _, f in ipairs(allFarms) do
            if yen >= f.cost then table.insert(affordable, f) end
        end
        if #affordable > 0 then
            table.sort(affordable, function(a, b)
                if cfg.UseUpgradeOrder ~= false and a.upgOrder ~= b.upgOrder then
                    return a.upgOrder < b.upgOrder
                end
                return a.cost < b.cost
            end)
            return affordable[1], true
        end
    end
    return primary, false
end

local function toUpgradeSnapshot(entry)
    if not entry then return nil end
    return {
        name = entry.name or tostring(entry.id or "Unit"),
        id = entry.id,
        cost = entry.cost or 0,
        upg = entry.upg or 0,
        maxUpg = entry.maxUpg or ((entry.upg or 0) + 1),
        isFarm = entry.isFarm == true,
    }
end

local function sortUpgradePool(cfg, pool)
    table.sort(pool, function(a, b)
        if cfg.UpgradeFarmsFirst and a.isFarm ~= b.isFarm then
            return a.isFarm
        end
        if cfg.UseUpgradeOrder ~= false and a.upgOrder ~= b.upgOrder then
            return a.upgOrder < b.upgOrder
        end
        if cfg.UseUpgradeOrder ~= false and a.upg ~= b.upg then
            return a.upg < b.upg
        end
        return a.cost < b.cost
    end)
end

local function planNextUpgrade(cfg, yen, allFarms, allOthers)
    if not cfg.AutoUpgrade then return nil, false end
    if cfg.UpgradeFarmsFirst and #allFarms > 0 then
        local farmPick, canPay = pickBestFarmUpgrade(cfg, yen, allFarms)
        if farmPick then
            return farmPick, canPay
        end
    end
    local pool = {}
    for _, cand in ipairs(allFarms) do table.insert(pool, cand) end
    for _, cand in ipairs(allOthers) do table.insert(pool, cand) end
    if #pool == 0 then return nil, false end
    sortUpgradePool(cfg, pool)
    return pool[1], (yen >= (pool[1].cost or 0))
end

local function stepUpgrade(core, cfg, placed, farmsOnly)
    if not cfg.AutoUpgrade or not core.UpgradeRF then
        state.nextUpgrade = nil
        return false
    end
    local yen, allFarms, allOthers = collectUpgradeCandidates(core, cfg, placed)
    local planned = planNextUpgrade(cfg, yen, allFarms, allOthers)
    state.nextUpgrade = toUpgradeSnapshot(planned)

    if cfg.UpgradeFarmsFirst and #allFarms > 0 then
        local farmPick, canPay = pickBestFarmUpgrade(cfg, yen, allFarms)
        if farmPick and canPay then
            local msg = string.format("Upgrading %s [%d→%d]", farmPick.name or tostring(farmPick.id), farmPick.upg, farmPick.upg + 1)
            state.lastAction = msg
            state.thought = msg
            state.thoughtKind = "upgrade"
            flashAction(msg, "upgrade", 1.5)
            invokeRemote(core.UpgradeRF, farmPick.model)
            return true
        end
        if farmsOnly then
            return false
        end
    end

    if farmsOnly then return false end

    local pool = {}
    for _, cand in ipairs(allFarms) do table.insert(pool, cand) end
    for _, cand in ipairs(allOthers) do table.insert(pool, cand) end
    if #pool == 0 then return false end
    sortUpgradePool(cfg, pool)

    local affordable = {}
    if cfg.UseUpgradeOrder ~= false then
        local topRank = pool[1].upgOrder
        local topIsFarm = pool[1].isFarm
        for _, cand in ipairs(pool) do
            local sameGroup = (cand.upgOrder == topRank) and (not cfg.UpgradeFarmsFirst or cand.isFarm == topIsFarm)
            if sameGroup and yen >= cand.cost then
                table.insert(affordable, cand)
            end
        end
    else
        for _, cand in ipairs(pool) do
            if yen >= cand.cost then table.insert(affordable, cand) end
        end
    end
    if #affordable == 0 then return false end

    local pick = affordable[1]
    local msg = string.format("Upgrading %s [%d→%d]", pick.name or tostring(pick.id), pick.upg, pick.upg + 1)
    state.lastAction = msg
    state.thought = msg
    state.thoughtKind = "upgrade"
    flashAction(msg, "upgrade", 1.5)
    invokeRemote(core.UpgradeRF, pick.model)
    return true
end

--[[
    3D In-World DryRun Preview Markers
    Renders neon rings + BillboardGui tags directly at planned placement spots.
]]
local function destroyWorkspaceFolder(name)
    local old = workspace:FindFirstChild(name)
    if old then
        pcall(function() old:Destroy() end)
    end
end

function AutoPlace.ClearPreview3D()
    state.preview3DActive = false
    destroyWorkspaceFolder(PREVIEW_FOLDER_NAME)
end

function AutoPlace.ClearVisuals()
    state.nextPreviewSig = nil
    state.nextPreviewLabel = nil
    destroyWorkspaceFolder(NEXT_FOLDER_NAME)
    destroyWorkspaceFolder(AREA_FOLDER_NAME)
end

local function makeVisualPart(parent, name, color, transparency, size, cframe, shape)
    local p = Instance.new("Part")
    p.Name = name
    if shape then p.Shape = shape end
    p.Material = Enum.Material.Neon
    p.Color = color
    p.Transparency = transparency
    p.Anchored = true
    p.CanCollide = false
    p.CanQuery = false
    p.CanTouch = false
    p.CastShadow = false
    p.Size = size
    p.CFrame = cframe
    p.Parent = parent
    return p
end

local function addFloatingTag(parent, adornee, text, accentColor, offsetY, width)
    local bb = Instance.new("BillboardGui")
    bb.Name = "Tag"
    bb.Adornee = adornee
    bb.Size = UDim2.fromOffset(width or 148, 34)
    bb.StudsOffset = Vector3.new(0, offsetY or 2.4, 0)
    bb.AlwaysOnTop = true
    bb.MaxDistance = 180
    bb.Parent = parent

    local bg = Instance.new("Frame")
    bg.Size = UDim2.fromScale(1, 1)
    bg.BackgroundColor3 = Color3.fromRGB(15, 19, 27)
    bg.BackgroundTransparency = 0.16
    bg.BorderSizePixel = 0
    bg.Parent = bb

    local cr = Instance.new("UICorner")
    cr.CornerRadius = UDim.new(0, 7)
    cr.Parent = bg

    local st = Instance.new("UIStroke")
    st.Color = accentColor
    st.Thickness = 1.2
    st.Parent = bg

    local lbl = Instance.new("TextLabel")
    lbl.BackgroundTransparency = 1
    lbl.Size = UDim2.new(1, -10, 1, 0)
    lbl.Position = UDim2.fromOffset(5, 0)
    lbl.Font = Enum.Font.GothamBold
    lbl.TextSize = 11
    lbl.TextColor3 = Color3.fromRGB(242, 245, 253)
    lbl.TextTruncate = Enum.TextTruncate.AtEnd
    lbl.Text = text
    lbl.Parent = bg
    return lbl
end

local function findUnitModelTemplate(slotNum, unitId)
    local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local su = pgui and pgui:FindFirstChild("spawn_units")
    if su and slotNum then
        local slotStr = tostring(slotNum)
        for _, d in ipairs(su:GetDescendants()) do
            if d:IsA("ViewportFrame") then
                local p1 = d.Parent
                local p2 = p1 and p1.Parent
                if (p1 and p1.Name == slotStr) or (p2 and p2.Name == slotStr) then
                    local wm = d:FindFirstChildOfClass("WorldModel") or d
                    local mdl = wm:FindFirstChildOfClass("Model")
                    if mdl then return mdl end
                end
            end
        end
    end
    local uf = workspace:FindFirstChild("_UNITS")
    if uf and unitId then
        for _, u in ipairs(uf:GetChildren()) do
            if u:IsA("Model") and (u.Name == unitId or readStatValue(u:FindFirstChild("_stats"), "id", "") == unitId) then
                return u
            end
        end
    end
    return nil
end

local function findIdleAnimationId(unitEntry)
    local pa = ReplicatedStorage:FindFirstChild("packages")
    local assets = pa and pa:FindFirstChild("assets")
    local passive = assets and assets:FindFirstChild("passive_anims")
    if passive then
        local candidates = {}
        local animSet = unitEntry and unitEntry.def and unitEntry.def.animation_set
        if type(animSet) == "string" and animSet ~= "" then table.insert(candidates, animSet) end
        if unitEntry and type(unitEntry.id) == "string" and unitEntry.id ~= "" then table.insert(candidates, unitEntry.id) end
        table.insert(candidates, "default")
        for _, folderName in ipairs(candidates) do
            local f = passive:FindFirstChild(folderName)
            if f then
                local idle = f:FindFirstChild("idle", true)
                if idle and idle:IsA("Animation") and tostring(idle.AnimationId) ~= "" then
                    return idle.AnimationId
                end
            end
        end
    end
    return "rbxassetid://128685996586916"
end

local function spawnGhostUnitModel(folder, unitEntry, pos, lookVec)
    local template = findUnitModelTemplate(unitEntry.slot, unitEntry.id)
    if not template then return nil end

    local prevArch = template.Archivable
    template.Archivable = true
    local okClone, clone = pcall(function() return template:Clone() end)
    template.Archivable = prevArch
    if not okClone or not clone then return nil end

    clone.Name = "GhostUnit_" .. tostring(unitEntry.id or "unit")
    for _, d in ipairs(clone:GetDescendants()) do
        if d:IsA("BaseScript") or d:IsA("Sound") or d:IsA("BillboardGui") or d:IsA("SurfaceGui")
            or d.Name == "_stats" or d.Name == "_hitbox" then
            d:Destroy()
        end
    end

    local hrp = clone:FindFirstChild("HumanoidRootPart") or clone.PrimaryPart or clone:FindFirstChildWhichIsA("BasePart")
    if not hrp then
        clone:Destroy()
        return nil
    end
    clone.PrimaryPart = hrp

    for _, d in ipairs(clone:GetDescendants()) do
        if d:IsA("BasePart") then
            d.CanCollide = false
            d.CanQuery = false
            d.CanTouch = false
            d.CastShadow = false
            d.Massless = true
            d.Anchored = (d == hrp)
            if d.Transparency < 1 then
                d.Transparency = math.clamp(math.max(d.Transparency, 0.45), 0.45, 0.72)
            end
        elseif d:IsA("Decal") or d:IsA("Texture") then
            d.Transparency = math.max(d.Transparency, 0.45)
        end
    end

    local hum = clone:FindFirstChildOfClass("Humanoid")
    if hum then
        hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
        hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
        hum.AutoRotate = false
    end

    local dir = (lookVec and lookVec.Magnitude > 0.05) and lookVec.Unit or Vector3.new(0, 0, -1)
    clone:PivotTo(CFrame.lookAt(pos, pos + dir, Vector3.new(0, 1, 0)))
    local okBB, bbCF, bbSize = pcall(function() return clone:GetBoundingBox() end)
    if okBB and bbCF and bbSize then
        local bottomY = bbCF.Position.Y - bbSize.Y * 0.5
        local snapPos = pos + Vector3.new(0, pos.Y - bottomY, 0)
        clone:PivotTo(CFrame.lookAt(snapPos, snapPos + dir, Vector3.new(0, 1, 0)))
    end

    local hl = Instance.new("Highlight")
    hl.Name = "GhostGlow"
    hl.FillColor = Color3.fromRGB(175, 176, 255)
    hl.FillTransparency = 0.62
    hl.OutlineColor = Color3.fromRGB(220, 222, 255)
    hl.OutlineTransparency = 0.20
    hl.DepthMode = Enum.HighlightDepthMode.Occluded
    hl.Parent = clone

    clone.Parent = folder

    local animController = hum or clone:FindFirstChildOfClass("AnimationController")
    if animController then
        local animator = animController:FindFirstChildOfClass("Animator")
        if not animator then
            animator = Instance.new("Animator")
            animator.Parent = animController
        end
        local idleAnim = Instance.new("Animation")
        idleAnim.AnimationId = findIdleAnimationId(unitEntry)
        idleAnim.Parent = animController
        pcall(function()
            local track = animator:LoadAnimation(idleAnim)
            track.Looped = true
            track:Play()
        end)
    end

    return hrp
end

local function drawRingOutline(parent, center, radius, color)
    local segs = 20
    local chord = 2 * radius * math.sin(math.pi / segs) + 0.12
    for i = 1, segs do
        local a0 = ((i - 1) / segs) * math.pi * 2
        local a1 = (i / segs) * math.pi * 2
        local mid = (a0 + a1) * 0.5
        local px = center.X + math.cos(mid) * radius
        local pz = center.Z + math.sin(mid) * radius
        local cf = CFrame.new(px, center.Y + 0.2, pz) * CFrame.Angles(0, -mid, 0)
        makeVisualPart(parent, "RingSeg", color, 0.25, Vector3.new(0.24, 0.16, chord), cf)
    end
end

local function updateNextPlacementVisual(cfg, nextCandidate, yen)
    if not cfg.ShowNextPlacement or not nextCandidate or not nextCandidate.spot then
        if state.nextPreviewSig then
            state.nextPreviewSig = nil
            state.nextPreviewLabel = nil
            destroyWorkspaceFolder(NEXT_FOLDER_NAME)
        end
        return
    end
    local entry = nextCandidate.unitEntry
    local spot = nextCandidate.spot
    local pos = spot.pos
    local cost = (entry.def and entry.def.cost) or 0
    local displayName = tostring((entry.def and entry.def.name) or entry.id or "Unit")
    local tagText = string.format("%s · %d/%d¥", displayName, math.floor(yen), math.floor(cost))
    local sig = string.format("%s_%d_%.1f_%.1f", tostring(entry.id), tonumber(entry.slot) or 0, pos.X, pos.Z)

    if sig == state.nextPreviewSig and workspace:FindFirstChild(NEXT_FOLDER_NAME) then
        if state.nextPreviewLabel and state.nextPreviewLabel.Parent then
            state.nextPreviewLabel.Text = tagText
        end
        return
    end

    state.nextPreviewSig = sig
    state.nextPreviewLabel = nil
    destroyWorkspaceFolder(NEXT_FOLDER_NAME)

    local folder = Instance.new("Folder")
    folder.Name = NEXT_FOLDER_NAME
    folder.Parent = workspace

    local accent = Color3.fromRGB(175, 176, 255)
    local ring = makeVisualPart(
        folder, "NextRing", accent, 0.45,
        Vector3.new(0.16, 2.4, 2.4),
        CFrame.new(pos + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0, math.rad(90)),
        Enum.PartType.Cylinder
    )

    local lookVec = Vector3.new(0, 0, -1)
    if cfg.FaceRoad and spot.roadPos then
        local dir = Vector3.new(spot.roadPos.X - pos.X, 0, spot.roadPos.Z - pos.Z)
        if dir.Magnitude > 0.05 then lookVec = dir.Unit end
    end

    local ghostRoot = spawnGhostUnitModel(folder, entry, pos, lookVec)
    if not ghostRoot then
        makeVisualPart(folder, "FallbackMarker", accent, 0.55, Vector3.new(0.35, 3.2, 0.35), CFrame.new(pos + Vector3.new(0, 1.6, 0)))
    end
    state.nextPreviewLabel = addFloatingTag(folder, ghostRoot or ring, tagText, accent, ghostRoot and 3.6 or 4.2, 168)
end

function AutoPlace.PreviewGhostSlot(slotNum, pos)
    local core = resolveCore()
    local cfg = mergeConfig(state.cfg or DEFAULT_CONFIG)
    cfg.ShowNextPlacement = true
    local equipped = getEquippedSlots(core, cfg)
    local target = nil
    for _, e in ipairs(equipped) do
        if e.slot == (slotNum or 1) then target = e break end
    end
    target = target or equipped[1]
    if not target then return false, "no_equipped" end
    local spotPos = pos
    if not spotPos then
        local ch = LocalPlayer and LocalPlayer.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        spotPos = hrp and (hrp.Position + hrp.CFrame.LookVector * 6 - Vector3.new(0, 3, 0)) or Vector3.new(0, 5, 0)
    end
    updateNextPlacementVisual(cfg, { unitEntry = target, spot = { pos = spotPos } }, 0)
    return true, target.id
end

local function updatePlaceAreaVisual(core, cfg, placed, equipped)
    if not cfg.ShowPlaceArea then
        if workspace:FindFirstChild(AREA_FOLDER_NAME) then
            destroyWorkspaceFolder(AREA_FOLDER_NAME)
        end
        return
    end
    local now = os.clock()
    if (now - (state.lastAreaRenderAt or 0)) < 0.75 and workspace:FindFirstChild(AREA_FOLDER_NAME) then
        return
    end
    local ss = state.spots
    if not ss or #ss.list == 0 then return end
    state.lastAreaRenderAt = now
    destroyWorkspaceFolder(AREA_FOLDER_NAME)

    local folder = Instance.new("Folder")
    folder.Name = AREA_FOLDER_NAME
    folder.Parent = workspace

    local radius = tonumber(cfg.AreaRadius) or 18
    local pink = Color3.fromRGB(244, 114, 182)
    local blue = Color3.fromRGB(56, 189, 248)
    local occupied = Color3.fromRGB(148, 163, 184)
    local gap = tonumber(cfg.UnitGap) or 1.97
    local mapKey = AutoPlace.GetMapKey()

    local function drawZone(anchorPt, laneIdx, tagPrefix)
        if not anchorPt then return end
        drawRingOutline(folder, anchorPt, radius, pink)

        local inRing, freeCount, freeHills = {}, 0, 0
        for _, spot in ipairs(ss.list) do
            if not laneIdx or spot.k == laneIdx then
                local dXZ = math.sqrt((spot.pos.X - anchorPt.X) ^ 2 + (spot.pos.Z - anchorPt.Z) ^ 2)
                if dXZ <= radius then
                    local free = isSpotFree(spot, gap, placed, cfg.PlaceAnywhere == true)
                    if free then
                        freeCount += 1
                        if spot.surface == "hill" then freeHills += 1 end
                    end
                    table.insert(inRing, { spot = spot, free = free })
                end
            end
        end

        local dotStride = math.max(1, math.ceil(#inRing / 120))
        for i = 1, #inRing, dotStride do
            local item = inRing[i]
            local col = not item.free and occupied or (item.spot.surface == "hill" and blue or pink)
            local tr = item.free and 0.28 or 0.78
            makeVisualPart(
                folder, "Dot", col, tr,
                Vector3.new(0.12, 0.75, 0.75),
                CFrame.new(item.spot.pos + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, 0, math.rad(90)),
                Enum.PartType.Cylinder
            )
        end

        local marker = makeVisualPart(folder, "Anchor", pink, 1, Vector3.new(0.5, 0.5, 0.5), CFrame.new(anchorPt))
        addFloatingTag(folder, marker, string.format("%s · %d free", tagPrefix, freeCount), pink, 3.2, 146)

        if freeHills == 0 and laneIdx then
            local nearHill, nearDist = nil, math.huge
            for _, spot in ipairs(ss.list) do
                if spot.k == laneIdx and spot.surface == "hill" and isSpotFree(spot, gap, placed, cfg.PlaceAnywhere == true) then
                    local dXZ = math.sqrt((spot.pos.X - anchorPt.X) ^ 2 + (spot.pos.Z - anchorPt.Z) ^ 2)
                    if dXZ < nearDist then
                        nearDist = dXZ
                        nearHill = spot
                    end
                end
            end
            if nearHill then
                local hPart = makeVisualPart(
                    folder, "NearestHill", blue, 0.2,
                    Vector3.new(0.22, 1.8, 1.8),
                    CFrame.new(nearHill.pos + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, math.rad(90)),
                    Enum.PartType.Cylinder
                )
                addFloatingTag(folder, hPart, string.format("Nearest hill (%d st)", math.round(nearDist)), blue, 2.6, 150)
            end
        end
    end

    local mapSpot = cfg.MapSpots and cfg.MapSpots[mapKey]
    if type(mapSpot) == "table" and mapSpot.x then
        drawZone(Vector3.new(mapSpot.x, mapSpot.y, mapSpot.z), nil, "Map Spot")
    else
        local centroids = select(1, analyzeOtherPlayerAnchors(placed))
        for laneIdx, _ in pairs(ss.road.laneMeta) do
            local pt = (cfg.StickToPlayers and centroids[laneIdx])
                or roadPointAt(ss.road, laneIdx, (cfg.LanePaths and cfg.LanePaths[laneIdx]) or cfg.TargetPathPos)
            drawZone(pt, laneIdx, "Lane " .. tostring(laneIdx))
        end
    end

    for _, unitEntry in ipairs(equipped or {}) do
        local slot = unitEntry.slot
        local uSpot = cfg.UnitSpots and cfg.UnitSpots[mapKey] and (cfg.UnitSpots[mapKey][slot] or cfg.UnitSpots[mapKey][tostring(slot)])
        local cPath = cfg.SlotTargetPath and cfg.SlotTargetPath[slot]
        if type(uSpot) == "table" and uSpot.x then
            drawZone(Vector3.new(uSpot.x, uSpot.y, uSpot.z), nil, "Slot " .. tostring(slot))
        elseif cPath ~= nil then
            local laneIdx = (cfg.SlotLane and cfg.SlotLane[slot]) or 1
            if not ss.road.laneMeta[laneIdx] then laneIdx = 1 end
            local pt = roadPointAt(ss.road, laneIdx, cPath)
            drawZone(pt, laneIdx, "Slot " .. tostring(slot))
        end
    end
end

local function stepAntiPunishments(cfg)
    if not cfg.AntiPunishments then return end
    local now = os.clock()
    if (now - (state.lastWalkAt or 0)) < (state.nextWalkGap or 6) then return end
    local char = LocalPlayer and LocalPlayer.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local rootPart = char and char:FindFirstChild("HumanoidRootPart")
    if hum and rootPart and hum.Health > 0 then
        state.lastWalkAt = now
        state.nextWalkGap = 4.5 + math.random() * 4.0
        local angle = math.random() * math.pi * 2
        local dist = 4 + math.random() * 4
        local dest = rootPart.Position + Vector3.new(math.cos(angle) * dist, 0, math.sin(angle) * dist)
        pcall(function() hum:MoveTo(dest) end)
    end
end

local function stepLeakDefense(core, cfg, equipped, placed, countByUuid, countById, globalCountById, yen)
    if not cfg.AttackLeakedEnemies or not state.spots then return nil end
    local uf = workspace:FindFirstChild("_UNITS")
    if not uf or not core.SpawnRF then return nil end
    local ss = state.spots
    local now = os.clock()

    -- Bind recently spawned leak defenders to actual workspace models
    if #state.pendingLeakSpawns > 0 then
        local remain = {}
        for _, ps in ipairs(state.pendingLeakSpawns) do
            local matched = false
            for _, u in ipairs(placed) do
                if u.isMine and u.model and not state.leakDeployed[u.model] then
                    if (u.pos - ps.pos).Magnitude <= 3.5 then
                        state.leakDeployed[u.model] = { lane = ps.lane, clearSince = nil }
                        matched = true
                        break
                    end
                end
            end
            if not matched and ps.expires > now then
                table.insert(remain, ps)
            end
        end
        state.pendingLeakSpawns = remain
    end

    -- Collect live enemies
    local enemies = {}
    for _, mob in ipairs(uf:GetChildren()) do
        if not CollectionService:HasTag(mob, "player_units") and not CollectionService:HasTag(mob, "minion_units") then
            local part = mob.PrimaryPart or mob:FindFirstChild("HumanoidRootPart") or mob:FindFirstChildWhichIsA("BasePart")
            if part then
                local proj = projectPoint(ss.road, part.Position.X, part.Position.Z)
                if proj and proj.off <= 14 then
                    table.insert(enemies, { pos = part.Position, lane = proj.lane, t = proj.t })
                end
            end
        end
    end

    -- Recall/sell leak defenders if their lane area has been clear for >= 2s
    for model, info in pairs(state.leakDeployed) do
        if not model or not model.Parent then
            state.leakDeployed[model] = nil
        else
            local st = model:FindFirstChild("_stats")
            local range = tonumber(readStatValue(st, "range", 18)) or 18
            local mPos = model:GetPivot().Position
            local hasThreat = false
            for _, en in ipairs(enemies) do
                if en.lane == info.lane and (en.pos - mPos).Magnitude <= (range + 6) then
                    hasThreat = true
                    break
                end
            end
            if hasThreat then
                info.clearSince = nil
            else
                info.clearSince = info.clearSince or now
                if (now - info.clearSince) >= 2.0 and core.SellRF then
                    state.leakDeployed[model] = nil
                    state.lastAction = "Recall Leak Unit"
                    invokeRemote(core.SellRF, model)
                    return { action = "leak_recall" }
                end
            end
        end
    end

    if #enemies == 0 then return nil end

    -- Collect my non-farm attackers and their coverage radius
    local attackers = {}
    for _, u in ipairs(placed) do
        if u.isMine and u.model and not u.isFarm then
            local st = u.model:FindFirstChild("_stats")
            local range = tonumber(readStatValue(st, "range", 16)) or 16
            local spent = tonumber(readStatValue(st, "total_spent", 0)) or 0
            table.insert(attackers, { model = u.model, id = u.id, pos = u.pos, range = range, spent = spent })
        end
    end

    -- Find furthest leaked enemy past our main anchor and uncovered by any attacker
    local leakedEnemy = nil
    for _, en in ipairs(enemies) do
        local laneAnchorT = (cfg.LanePaths and cfg.LanePaths[en.lane]) or cfg.TargetPathPos
        if en.t > (laneAnchorT + 0.04) then
            local covered = false
            for _, att in ipairs(attackers) do
                if (en.pos - att.pos).Magnitude <= att.range then
                    covered = true
                    break
                end
            end
            if not covered and (not leakedEnemy or en.t > leakedEnemy.t) then
                leakedEnemy = en
            end
        end
    end
    if not leakedEnemy then return nil end

    local allowList = type(cfg.LeakAttackers) == "table" and next(cfg.LeakAttackers) ~= nil and cfg.LeakAttackers or nil
    local pickSlot, needSell = nil, nil
    for _, unitEntry in ipairs(equipped) do
        if not unitEntry.isFarm and (not allowList or allowList[unitEntry.id]) then
            local cUuid = countByUuid[unitEntry.uuid] or 0
            local cId = countById[unitEntry.id] or 0
            local cGlobal = globalCountById and unitEntry.id and (globalCountById[unitEntry.id] or 0) or 0
            local gCap = unitEntry.globalCap or (unitEntry.id and state.learnedGlobalCap[unitEntry.id])
            local blocked = (state.blockedUntil[unitEntry.uuid] or 0) > now
                or (unitEntry.id and (state.blockedUntil[unitEntry.id] or 0) > now)
            if not blocked
                and cUuid < unitEntry.cap
                and cId < (unitEntry.gameCap or unitEntry.cap)
                and (not gCap or cGlobal < gCap)
                and yen >= (unitEntry.def.cost or 0) then
                pickSlot = unitEntry
                break
            end
        end
    end

    if not pickSlot then
        -- All eligible capped/full -> sell cheapest non-leak attacker so it can move to leak spot next
        local cheapest = nil
        for _, att in ipairs(attackers) do
            if not state.leakDeployed[att.model] and (not allowList or allowList[att.id]) then
                if not cheapest or att.spent < cheapest.spent then
                    cheapest = att
                end
            end
        end
        if cheapest and core.SellRF then
            state.lastAction = "Move Unit vs Leak"
            invokeRemote(core.SellRF, cheapest.model)
            return { action = "leak_sell" }
        end
        return nil
    end

    local leakT = math.clamp(leakedEnemy.t + (tonumber(cfg.LeakAheadPct) or 0.08), 0, 0.98)
    local overrideAnchor = {
        lane = leakedEnemy.lane,
        t = leakT,
        anchorPt = roadPointAt(ss.road, leakedEnemy.lane, leakT),
        pointMode = true,
        lockLane = true,
        source = "leak",
    }
    local spot = AutoPlace.PickBestSpot(pickSlot, cfg, placed, {}, overrideAnchor)
    if not spot then return nil end

    local lookVec = Vector3.new(0, 0, -1)
    if spot.roadPos then
        local dir = Vector3.new(spot.roadPos.X - spot.pos.X, 0, spot.roadPos.Z - spot.pos.Z)
        if dir.Magnitude > 0.05 then lookVec = dir.Unit end
    end
    local spawnCF = CFrame.lookAt(spot.pos, spot.pos + lookVec, Vector3.new(0, 1, 0))
    local ok, res = invokeRemote(core.SpawnRF, pickSlot.uuid, spawnCF)
    if ok and res ~= false and type(res) ~= "string" then
        state.lastAction = "Intercept " .. tostring(pickSlot.id)
        table.insert(state.pendingLeakSpawns, { pos = spot.pos, lane = leakedEnemy.lane, expires = now + 2.5 })
        table.insert(state.pending, {
            uuid = pickSlot.uuid, id = pickSlot.id, pos = spot.pos,
            radius = cfg.UnitGap, expires = now + 1.5, isFarm = false,
        })
        return { action = "leak_spawn", unit = pickSlot.id }
    end
    return nil
end

function AutoPlace.PickSpotFromClick(callback)
    if state.pickConn then pcall(function() state.pickConn:Disconnect() end); state.pickConn = nil end
    if state.pickKeyConn then pcall(function() state.pickKeyConn:Disconnect() end); state.pickKeyConn = nil end
    if state.msgConn then pcall(function() state.msgConn:Disconnect() end); state.msgConn = nil end
    state.msgGuiRef = nil

    local function cancelPick()
        if state.pickConn then pcall(function() state.pickConn:Disconnect() end); state.pickConn = nil end
        if state.pickKeyConn then pcall(function() state.pickKeyConn:Disconnect() end); state.pickKeyConn = nil end
    end

    state.pickKeyConn = UserInputService.InputBegan:Connect(function(input)
        if input.KeyCode == Enum.KeyCode.Escape or input.UserInputType == Enum.UserInputType.MouseButton2 then
            cancelPick()
            if callback then callback(nil) end
        end
    end)

    -- Delay connecting click by one frame so clicking UI "Pick" button doesn't self-trigger
    task.defer(function()
        if not state.pickKeyConn then return end
        state.pickConn = UserInputService.InputBegan:Connect(function(input, processed)
            if processed then return end
            if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then
                return
            end
            local cam = workspace.CurrentCamera
            if not cam then return end
            local ray = cam:ViewportPointToRay(input.Position.X, input.Position.Y)
            local exclude = {}
            local uf = workspace:FindFirstChild("_UNITS")
            if uf then table.insert(exclude, uf) end
            for _, fName in ipairs({ PREVIEW_FOLDER_NAME, AREA_FOLDER_NAME, NEXT_FOLDER_NAME }) do
                local f = workspace:FindFirstChild(fName)
                if f then table.insert(exclude, f) end
            end
            for _, plr in ipairs(Players:GetPlayers()) do
                if plr.Character then table.insert(exclude, plr.Character) end
            end
            local params = RaycastParams.new()
            params.FilterType = Enum.RaycastFilterType.Exclude
            params.FilterDescendantsInstances = exclude
            local hit = workspace:Raycast(ray.Origin, ray.Direction * 1200, params)
            if hit then
                cancelPick()
                local pos = hit.Position
                if callback then
                    callback({
                        x = math.round(pos.X * 100) / 100,
                        y = math.round(pos.Y * 100) / 100,
                        z = math.round(pos.Z * 100) / 100,
                        mapKey = AutoPlace.GetMapKey(),
                    })
                end
            end
        end)
    end)
    return cancelPick
end

function AutoPlace.ShowPreview3D(userCfg, existingResult)
    AutoPlace.ClearPreview3D()
    local result = existingResult
    if type(result) ~= "table" or type(result.plan) ~= "table" then
        result = AutoPlace.DryRun(userCfg or state.cfg)
    end
    if type(result) ~= "table" or result.error or type(result.plan) ~= "table" then
        return result
    end

    local core = resolveCore()
    local folder = Instance.new("Folder")
    folder.Name = PREVIEW_FOLDER_NAME
    folder.Parent = workspace

    for idx, entry in ipairs(result.plan) do
        if type(entry) == "table" and type(entry.pos) == "table" and #entry.pos >= 3 then
            local pos = Vector3.new(entry.pos[1], entry.pos[2], entry.pos[3])
            local def = entry.id and core.UnitsData[entry.id]
            local isFarm = def and isFarmDef(def, entry.id) or false
            local color = isFarm and Color3.fromRGB(250, 204, 21)
                or (entry.surface == "hill" and Color3.fromRGB(56, 189, 248) or Color3.fromRGB(168, 85, 247))

            local ring = Instance.new("Part")
            ring.Name = string.format("Spot_%02d_%s", idx, tostring(entry.id or "unit"))
            ring.Shape = Enum.PartType.Cylinder
            ring.Material = Enum.Material.Neon
            ring.Color = color
            ring.Transparency = 0.35
            ring.Anchored = true
            ring.CanCollide = false
            ring.CanQuery = false
            ring.CanTouch = false
            ring.CastShadow = false
            ring.Size = Vector3.new(0.25, 2.4, 2.4)
            ring.CFrame = CFrame.new(pos + Vector3.new(0, 0.18, 0)) * CFrame.Angles(0, 0, math.rad(90))
            ring.Parent = folder

            local beam = Instance.new("Part")
            beam.Name = "Beacon"
            beam.Material = Enum.Material.Neon
            beam.Color = color
            beam.Transparency = 0.55
            beam.Anchored = true
            beam.CanCollide = false
            beam.CanQuery = false
            beam.CanTouch = false
            beam.CastShadow = false
            beam.Size = Vector3.new(0.18, 3.2, 0.18)
            beam.CFrame = CFrame.new(pos + Vector3.new(0, 1.7, 0))
            beam.Parent = ring

            local bb = Instance.new("BillboardGui")
            bb.Name = "Tag"
            bb.Adornee = beam
            bb.Size = UDim2.fromOffset(118, 30)
            bb.StudsOffset = Vector3.new(0, 2.2, 0)
            bb.AlwaysOnTop = true
            bb.MaxDistance = 160
            bb.Parent = beam

            local bg = Instance.new("Frame")
            bg.Size = UDim2.fromScale(1, 1)
            bg.BackgroundColor3 = Color3.fromRGB(15, 17, 26)
            bg.BackgroundTransparency = 0.18
            bg.BorderSizePixel = 0
            bg.Parent = bb

            local cr = Instance.new("UICorner")
            cr.CornerRadius = UDim.new(0, 6)
            cr.Parent = bg

            local st = Instance.new("UIStroke")
            st.Color = color
            st.Thickness = 1.2
            st.Parent = bg

            local lbl = Instance.new("TextLabel")
            lbl.BackgroundTransparency = 1
            lbl.Size = UDim2.new(1, -8, 1, 0)
            lbl.Position = UDim2.fromOffset(4, 0)
            lbl.Font = Enum.Font.GothamBold
            lbl.TextSize = 11
            lbl.TextColor3 = Color3.fromRGB(240, 244, 255)
            lbl.TextTruncate = Enum.TextTruncate.AtEnd
            lbl.Text = string.format("#%02d %s", idx, tostring(entry.id or "unit"))
            lbl.Parent = bg
        end
    end

    state.preview3DActive = true
    return result
end

--[[
    Single non-blocking Auto-Placement iteration; can also be called manually to step once.
]]
local function resetMatchState(bases, terrain, ground, hill, clearSpots)
    state.mapBases = bases
    state.mapTerrain = terrain
    state.mapGround = ground
    state.mapHill = hill
    state.matchStartedAt = os.clock()
    state.soldFarms = false
    state.soldAll = false
    state.sellAttemptedModels = setmetatable({}, { __mode = "k" })
    state.pending = {}
    state.failStreak = {}
    state.blockedUntil = {}
    state.badSpots = {}
    state.learnedGlobalCap = {}
    state.learnedUnitCap = {}
    state.lastSpawnAttempt = nil
    state.lastPlaceAt = {}
    state.lastVoteStart = 0
    state.lastVoteSkip = 0
    state.lastGroupBuffAt = {}
    state.leakDeployed = {}
    state.pendingLeakSpawns = {}
    state.lastFarmAction = "place"
    state.lastAreaRenderAt = 0
    state.nextPreviewSig = nil
    state.thought = "Scanning new map..."
    state.thoughtKind = "wait"
    state.actionFlashText = nil
    state.actionFlashKind = nil
    state.actionFlashUntil = 0
    state.nextPlace = nil
    state.nextUpgrade = nil
    state.core = nil
    if clearSpots then
        state.spots = nil
    end
end

local function handleToastMessage(text)
    if type(text) ~= "string" or text == "" then return end
    local att = state.lastSpawnAttempt
    if not att or (os.clock() - (att.at or 0)) > 2.5 then return end
    local low = text:lower()
    local limitNum = tonumber(low:match("more than%s+(%d+)%s+of this unit"))
    if limitNum and limitNum > 0 then
        local now = os.clock()
        if low:find("global", 1, true) then
            if att.id then
                state.learnedGlobalCap[att.id] = limitNum
                state.blockedUntil[att.id] = math.max(state.blockedUntil[att.id] or 0, now + 15)
            end
            state.lastAction = string.format("Global cap %d: %s", limitNum, tostring(att.id))
        else
            if att.id then state.learnedUnitCap[att.id] = limitNum end
            if att.uuid then state.blockedUntil[att.uuid] = math.max(state.blockedUntil[att.uuid] or 0, now + 15) end
            state.lastAction = string.format("Cap %d: %s", limitNum, tostring(att.id))
        end
        -- Drop unconfirmed pending entry for this rejected unit
        local kept = {}
        for _, pend in ipairs(state.pending) do
            if pend.uuid ~= att.uuid then table.insert(kept, pend) end
        end
        state.pending = kept
    end
end

local function attachMessageGuiWatcher()
    local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local msgGui = pgui and pgui:FindFirstChild("MessageGui")
    if msgGui == state.msgGuiRef and state.msgConn then return end
    if state.msgConn then
        pcall(function() state.msgConn:Disconnect() end)
        state.msgConn = nil
    end
    state.msgGuiRef = msgGui
    if msgGui then
        state.msgConn = msgGui.DescendantAdded:Connect(function(inst)
            if inst:IsA("TextLabel") then
                handleToastMessage(inst.Text)
                inst:GetPropertyChangedSignal("Text"):Connect(function()
                    handleToastMessage(inst.Text)
                end)
            end
        end)
    end
end

function AutoPlace.Step(cfg)
    cfg = cfg or state.cfg or DEFAULT_CONFIG
    local core = resolveCore()
    if (core.Loader and (core.Loader.IsLobby == true or core.Loader.IsArenaLobby == true)) or game.PlaceId == 8304191830 then
        return nil
    end
    local bases = workspace:FindFirstChild("_BASES")
    if not bases then return nil end

    local terrain = workspace:FindFirstChild("_terrain")
    local ground, hill = getTerrainFolders(core)
    local arena = workspace:FindFirstChild("_arena")
    local arenaRouteSig = arena and (
        tostring(arena:GetAttribute("_layout_seed") or "")
        .. "|" .. tostring(arena:GetAttribute("_open_doors") or "")
        .. "|" .. tostring(#tostring(arena:GetAttribute("_routes") or ""))
        .. "|" .. tostring(#tostring(arena:GetAttribute("_cover") or ""))
    ) or nil
    local arenaRouteChanged = (arena ~= nil) and (state.arenaRouteSig ~= arenaRouteSig)
    local dataFolder = workspace:FindFirstChild("_DATA")
    local gameFinished = dataFolder and dataFolder:FindFirstChild("GameFinished")
    local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local resultsGui = pgui and pgui:FindFirstChild("ResultsUI")
    local resultsOpen = resultsGui and resultsGui:IsA("LayerCollector") and resultsGui.Enabled == true
    local isFinished = (gameFinished and gameFinished.Value == true) or resultsOpen
    local wave = AutoPlace.GetWave()

    -- Detect new match OR in-server Replay (_BASES stays the same instance across Replay!)
    local mapChanged = (state.mapBases ~= bases)
        or (state.mapTerrain ~= terrain)
        or (state.mapGround ~= ground)
        or (state.mapHill ~= hill)
    local replayTriggered = (state.wasFinished and not isFinished) or (wave <= 1 and (state.lastWave or 0) >= 1 and wave < (state.lastWave or 0))
    local staleSpots = state.spots ~= nil and (
        #state.spots.list == 0
        or (state.spots.list[1] and (not state.spots.list[1].inst or not state.spots.list[1].inst.Parent))
    )

    state.lastWave = wave
    if isFinished then
        state.wasFinished = true
        AutoPlace.ClearVisuals()
        state.lastAction = "Game Finished"
        state.thought = "Match finished · Waiting end-match handler"
        state.thoughtKind = "done"
        state.nextPlace = nil
        state.nextUpgrade = nil
        return nil
    end

    if staleSpots or arenaRouteChanged then
        state.spots = nil
    end
    if mapChanged or replayTriggered or not state.spots then
        if mapChanged or replayTriggered then
            resetMatchState(bases, terrain, ground, hill, mapChanged)
            core = resolveCore()
        end
        if not state.spots then
            state.mapBases = bases
            state.mapTerrain = terrain
            state.mapGround = ground
            state.mapHill = hill
            state.arenaRouteSig = arenaRouteSig
            local ss = AutoPlace.ScanMap(cfg)
            if ss then
                print(("[AutoPlace] Ready: %d spots (%d ground, %d hill)"):format(#ss.list, ss.groundCount, ss.hillCount))
            end
        end
    end
    state.wasFinished = false

    if core.PlacementCore and core.PlacementCore._initialized == false then
        state.core = nil
        return nil
    end

    handleMatchVotes(core, cfg)
    attachMessageGuiWatcher()

    stepAntiPunishments(cfg)

    local yenObj = LocalPlayer:FindFirstChild("_stats") and LocalPlayer._stats:FindFirstChild("resource")
    local yen = yenObj and yenObj.Value or 0
    local now = os.clock()

    local equipped = getEquippedSlots(core, cfg)
    local placed, countByUuid, countById, countByLane, globalCountById = snapshotPlacedUnits(core, cfg)

    stepSellAtWave(core, cfg, placed)
    if state.soldAll then
        AutoPlace.ClearVisuals()
        state.thought = "Sold all units · Waiting match end"
        state.thoughtKind = "sell"
        state.nextPlace = nil
        state.nextUpgrade = nil
        return nil
    end

local MAHO_MODE_MAP = { BOSS = 1, DEF = 2, ATK = 3 }

local function hasAliveBossEnemy()
    local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local bh = pgui and pgui:FindFirstChild("BossHealth")
    if bh and bh:IsA("ScreenGui") and bh.Enabled then return true end
    local uf = workspace:FindFirstChild("_UNITS")
    if uf then
        for _, u in ipairs(uf:GetChildren()) do
            local st = u:FindFirstChild("_stats")
            local plr = st and (st:FindFirstChild("player") or st:FindFirstChild("owner"))
            if not (plr and plr.Value) then
                local isBoss = u:GetAttribute("is_boss") == true or u.Name:lower():find("boss", 1, true) ~= nil
                if isBoss then return true end
            end
        end
    end
    return false
end

local function stepSpecialUnits(core, cfg, placed, equipped, countByUuid)
    if not (cfg.AutoGriffith or cfg.AutoMahoraga or cfg.AutoAdapt) then return end
    local now = os.clock()
    if now < (state.nextSpecialUnitAt or 0) then return end
    state.nextSpecialUnitAt = now + 1.25

    local ep = ReplicatedStorage:FindFirstChild("endpoints")
    ep = ep and ep:FindFirstChild("client_to_server")
    local activeRF = core.AbilityRF or (ep and ep:FindFirstChild("use_active_attack"))
    local customRF = ep and ep:FindFirstChild("use_custom_unit_control")
    local curWave = AutoPlace.GetWave()
    local bossAlive = cfg.AutoMahoraga and hasAliveBossEnemy() or false

    -- Determine if all non-farm units are placed (for Griffith "All Units Placed")
    local allUnitsPlaced = true
    if cfg.AutoGriffith and tostring(cfg.GriffithStart or "All Units Placed") == "All Units Placed" then
        for _, ue in ipairs(equipped or {}) do
            if not ue.isFarm and not tostring(ue.id or ""):lower():find("griffith", 1, true) then
                if (countByUuid[ue.uuid] or 0) < (tonumber(ue.cap) or 1) then
                    allUnitsPlaced = false
                    break
                end
            end
        end
    end

    for _, u in ipairs(placed or {}) do
        if u.isMine and u.model and u.model.Parent then
            local idLow = tostring(u.id or u.model.Name or ""):lower()

            -- 1. Auto Griffith Sacrifice / Eclipse
            if cfg.AutoGriffith and idLow:find("griffith", 1, true) and activeRF then
                local startMode = tostring(cfg.GriffithStart or "All Units Placed")
                local waveReady = (startMode == "At Wave" and curWave >= (tonumber(cfg.GriffithWave) or 10))
                    or (startMode == "All Units Placed" and allUnitsPlaced and curWave >= 2)
                if waveReady and not state.griffithUsedModels then state.griffithUsedModels = setmetatable({}, { __mode = "k" }) end
                if waveReady and not state.griffithUsedModels[u.model] then
                    local okG = pcall(function() activeRF:InvokeServer(u.model) end)
                    if okG then
                        state.griffithUsedModels[u.model] = true
                        flashAction("Griffith Sacrifice!", "buff", 2.0)
                    end
                end
            end

            -- 2. Auto Mahoraga Mode Switching (_mahoragamode: 1=BOSS, 2=DEF, 3=ATK)
            if cfg.AutoMahoraga and idLow:find("mahoraga", 1, true) and activeRF then
                local wantName = bossAlive and tostring(cfg.MahoragaBossMode or "BOSS") or tostring(cfg.MahoragaMode or "Off")
                local wantNum = MAHO_MODE_MAP[wantName]
                if wantNum then
                    local curMode = tonumber(u.model:GetAttribute("_mahoragamode")) or 1
                    if curMode ~= wantNum then
                        pcall(function() activeRF:InvokeServer(u.model) end)
                        flashAction("Mahoraga -> " .. wantName, "buff", 1.5)
                        return
                    end
                end
            end

            -- 3. Auto Mahoraga Adaptation (use_custom_unit_control)
            if cfg.AutoAdapt and idLow:find("mahoraga", 1, true) and customRF then
                local completed = u.model:GetAttribute("_mahoraga_completed")
                if not completed then
                    local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
                    local prompt = pgui and pgui:FindFirstChild("MahoragaAdaptationPrompt", true)
                    local btns = prompt and prompt.Visible and prompt:FindFirstChild("Buttons", true)
                    if btns then
                        local avail = {}
                        for _, child in ipairs(btns:GetChildren()) do
                            if child:IsA("Frame") and not u.model:GetAttribute(child.Name) then
                                table.insert(avail, child.Name)
                            end
                        end
                        if #avail > 0 then
                            local pick = avail[1]
                            if type(cfg.AdaptOrder) == "table" and #cfg.AdaptOrder > 0 then
                                local foundPref = false
                                for _, pref in ipairs(cfg.AdaptOrder) do
                                    local pLow = tostring(pref):lower()
                                    for _, av in ipairs(avail) do
                                        if av:lower():find(pLow, 1, true) then
                                            pick = av
                                            foundPref = true
                                            break
                                        end
                                    end
                                    if foundPref then break end
                                end
                            end
                            pcall(function() customRF:InvokeServer(u.model, pick) end)
                            flashAction("Adapted: " .. tostring(pick), "buff", 2.0)
                            return
                        end
                    end
                end
            end
        end
    end
end

    stepBuffs(core, cfg, placed)
    stepSpecialUnits(core, cfg, placed, equipped, countByUuid)
    stepTargetPriority(core, cfg, equipped, placed)

    local leakAct = stepLeakDefense(core, cfg, equipped, placed, countByUuid, countById, globalCountById, yen)
    if leakAct then
        state.thought = "Intercepting leaked enemies"
        state.thoughtKind = "leak"
        flashAction("Defending leak!", "leak", 1.8)
        updateNextPlacementVisual(cfg, nil, yen)
        updatePlaceAreaVisual(core, cfg, placed, equipped)
        return leakAct
    end

    local myAttackers = 0
    local myFarms = 0
    for _, u in ipairs(placed) do
        if u.isMine and u.model then
            if u.isFarm then myFarms += 1 else myAttackers += 1 end
        end
    end
    local curWave = AutoPlace.GetWave()
    local farmsSoldOut = state.soldFarms or (cfg.AutoSellFarmsAtWave == true and curWave >= (tonumber(cfg.SellFarmsWave) or 15))
    local allowFarms = (cfg.PlaceFarms ~= false) and not farmsSoldOut

    -- Smart Play Style dynamic overlay (does not mutate saved user config)
    if tostring(cfg.AutoPlayMode or "Manual") == "Smart" then
        local style = tostring(cfg.SmartPlayStyle or "Balanced")
        local eff = {}
        for k, v in pairs(cfg) do eff[k] = v end
        if style == "Aggressive" then
            eff.FarmsBeforeAttackers = (myAttackers >= 2)
            eff.UpgradeFarmsFirst = (myAttackers >= 3 and curWave >= 4)
            eff.SmartFarmUpgrade = true
        elseif style == "Economy" then
            eff.FarmsBeforeAttackers = (myAttackers >= 1 or curWave <= 1)
            eff.UpgradeFarmsFirst = true
            eff.SmartFarmUpgrade = true
        elseif style == "Boss" then
            eff.FarmsBeforeAttackers = (myAttackers >= 1 and curWave <= 6)
            eff.UpgradeFarmsFirst = (curWave <= 8)
            eff.SmartFarmUpgrade = true
        else -- Balanced
            eff.FarmsBeforeAttackers = (myAttackers >= 1)
            eff.UpgradeFarmsFirst = true
            eff.SmartFarmUpgrade = true
        end
        cfg = eff
    end

    local hasUnplacedFarm = false
    if cfg.AutoPlace ~= false and allowFarms and cfg.FarmsBeforeAttackers then
        for _, ue in ipairs(equipped) do
            if ue.isFarm then
                local cUuid = countByUuid[ue.uuid] or 0
                local cId = countById[ue.id] or 0
                local cGlob = ue.id and (globalCountById[ue.id] or 0) or 0
                local gCap = ue.globalCap or (ue.id and state.learnedGlobalCap[ue.id])
                local blk = (state.blockedUntil[ue.uuid] or 0) > now
                    or (ue.id and (state.blockedUntil[ue.id] or 0) > now)
                if not blk and cUuid < ue.cap and cId < (ue.gameCap or ue.cap) and (not gCap or cGlob < gCap) then
                    hasUnplacedFarm = true
                    break
                end
            end
        end
    end

    local _, allFarms, allOthers = collectUpgradeCandidates(core, cfg, placed)
    if cfg.AutoUpgrade then
        local plannedUpg = planNextUpgrade(cfg, yen, allFarms, allOthers)
        state.nextUpgrade = toUpgradeSnapshot(plannedUpg)
    else
        state.nextUpgrade = nil
    end
    if not hasUnplacedFarm and cfg.AutoUpgrade and cfg.UpgradeFarmsFirst and allowFarms and myAttackers >= 1 and #allFarms > 0 then
        if state.lastFarmAction ~= "upgrade" then
            if stepUpgrade(core, cfg, placed, true) then
                state.lastFarmAction = "upgrade"
                updatePlaceAreaVisual(core, cfg, placed, equipped)
                return { action = "upgrade_farm" }
            end
        end
    end

    local nextCandidate = nil
    local firstPlace = nil
    local waitingTeammates = false
    local savingForFarm = false
    local savingForPlacement = false
    if cfg.AutoPlace ~= false and core.SpawnRF then
        for _, unitEntry in ipairs(equipped) do
            if unitEntry.isFarm and not allowFarms then
                continue
            end
            local currentByUuid = countByUuid[unitEntry.uuid] or 0
            local currentById = countById[unitEntry.id] or 0
            local currentGlobal = unitEntry.id and (globalCountById[unitEntry.id] or 0) or 0
            local globalCap = unitEntry.globalCap or (unitEntry.id and state.learnedGlobalCap[unitEntry.id])
            local lastT = state.lastPlaceAt[unitEntry.uuid] or 0
            local blocked = (state.blockedUntil[unitEntry.uuid] or 0) > now
                or (unitEntry.id and (state.blockedUntil[unitEntry.id] or 0) > now)
            if not blocked
                and currentByUuid < unitEntry.cap
                and currentById < (unitEntry.gameCap or unitEntry.cap)
                and (not globalCap or currentGlobal < globalCap) then
                local spot, reason = AutoPlace.PickBestSpot(unitEntry, cfg, placed, countByLane)
                if reason == "waiting_players" then
                    waitingTeammates = true
                    state.lastAction = "Waiting for teammates"
                elseif spot then
                    local cost = unitEntry.def.cost or 0
                    local uname = displayUnitName(unitEntry.def, unitEntry.id)
                    if not firstPlace then
                        firstPlace = {
                            unitEntry = unitEntry,
                            spot = spot,
                            name = uname,
                            id = unitEntry.id,
                            cost = cost,
                            isFarm = unitEntry.isFarm == true,
                            current = currentByUuid,
                            cap = unitEntry.cap,
                            surface = spot.surface,
                        }
                    end
                    if yen < cost then
                        if not nextCandidate and cfg.ShowNextPlacement then
                            nextCandidate = { unitEntry = unitEntry, spot = spot }
                        end
                        savingForPlacement = true
                        if unitEntry.isFarm and cfg.FarmsBeforeAttackers then
                            savingForFarm = true
                            state.lastAction = "Saving for farm: " .. uname
                        else
                            state.lastAction = string.format("Saving for #%d %s", tonumber(unitEntry.order) or unitEntry.slot, uname)
                        end
                        break
                    elseif (now - lastT) < cfg.PlaceDelay then
                        break
                    else
                        local lookVec = Vector3.new(0, 0, -1)
                        if cfg.FaceRoad and spot.roadPos then
                            local dir = Vector3.new(spot.roadPos.X - spot.pos.X, 0, spot.roadPos.Z - spot.pos.Z)
                            if dir.Magnitude > 0.05 then lookVec = dir.Unit end
                        end
                        local spawnCF = CFrame.lookAt(spot.pos, spot.pos + lookVec, Vector3.new(0, 1, 0))
                        state.lastPlaceAt[unitEntry.uuid] = now
                        state.lastSpawnAttempt = { uuid = unitEntry.uuid, id = unitEntry.id, at = now }
                        local ok, res = invokeRemote(core.SpawnRF, unitEntry.uuid, spawnCF)
                        if ok and res ~= false and res ~= nil and type(res) ~= "string" then
                            state.lastFarmAction = "place"
                            local pMsg = string.format("Placed %s (%d/%d)", uname, currentByUuid + 1, unitEntry.cap)
                            state.lastAction = pMsg
                            state.thought = pMsg
                            state.thoughtKind = "place"
                            flashAction(pMsg, "place", 1.6)
                            if (currentByUuid + 1) < unitEntry.cap then
                                state.nextPlace = {
                                    name = uname,
                                    id = unitEntry.id,
                                    cost = cost,
                                    isFarm = unitEntry.isFarm == true,
                                    current = currentByUuid + 1,
                                    cap = unitEntry.cap,
                                    surface = spot.surface,
                                }
                            else
                                state.nextPlace = nil
                            end
                            table.insert(state.pending, {
                                uuid = unitEntry.uuid,
                                id = unitEntry.id,
                                spotIdx = spot.i,
                                pos = spot.pos,
                                radius = unitEntry.isFarm and cfg.FarmGap or cfg.UnitGap,
                                isFarm = unitEntry.isFarm,
                                beforeCount = currentByUuid,
                                expires = now + 1.5,
                            })
                            updateNextPlacementVisual(cfg, nil, yen)
                            updatePlaceAreaVisual(core, cfg, placed, equipped)
                            return { action = "spawn", unit = unitEntry.id, pos = spot.pos, off = spot.off, t = spot.t, surface = spot.surface }
                        else
                            local streak = (state.failStreak[unitEntry.uuid] or 0) + 1
                            state.failStreak[unitEntry.uuid] = streak
                            local errLower = tostring(res or ""):lower()
                            local isLimitErr = errLower:find("more than", 1, true)
                                or errLower:find("limit", 1, true)
                                or errLower:find("max", 1, true)
                                or errLower:find("cap", 1, true)
                            if not isLimitErr and spot and spot.i then
                                state.badSpots[spot.i] = now + 60
                            end
                            local backoff = isLimitErr and 15
                                or (streak <= 4 and 0.40 or math.min(20, 1.5 * (2 ^ (streak - 5))))
                            state.blockedUntil[unitEntry.uuid] = now + backoff
                            if isLimitErr and unitEntry.id then
                                state.blockedUntil[unitEntry.id] = now + backoff
                            end
                            state.lastAction = "Place blocked: " .. uname
                            flashAction("Spot blocked: " .. uname .. " · Retrying", "wait", 1.1)
                        end
                    end
                end
            end
        end
    end

    if firstPlace then
        state.nextPlace = {
            name = firstPlace.name,
            id = firstPlace.id,
            cost = firstPlace.cost,
            isFarm = firstPlace.isFarm,
            current = firstPlace.current,
            cap = firstPlace.cap,
            surface = firstPlace.surface,
        }
    else
        state.nextPlace = nil
    end

    updateNextPlacementVisual(cfg, nextCandidate, yen)
    updatePlaceAreaVisual(core, cfg, placed, equipped)
    local didUpgrade = false
    if not savingForFarm and not savingForPlacement then
        didUpgrade = stepUpgrade(core, cfg, placed, false)
    end

    if not didUpgrade then
        if waitingTeammates then
            state.thought = "Waiting for teammates to load..."
            state.thoughtKind = "wait"
        elseif savingForFarm and state.nextPlace then
            local need = math.max(0, (state.nextPlace.cost or 0) - yen)
            state.thought = string.format("Saving ¥%s more for Farm: %s", formatYenShort(need), state.nextPlace.name)
            state.thoughtKind = "save"
        elseif state.nextPlace and yen < (state.nextPlace.cost or 0) then
            local need = math.max(0, (state.nextPlace.cost or 0) - yen)
            state.thought = string.format("Saving ¥%s more to place %s", formatYenShort(need), state.nextPlace.name)
            state.thoughtKind = "save"
        elseif state.nextPlace then
            state.thought = string.format("Queueing %s (%d/%d)...", state.nextPlace.name, state.nextPlace.current + 1, state.nextPlace.cap)
            state.thoughtKind = "place"
        elseif state.nextUpgrade then
            local need = math.max(0, (state.nextUpgrade.cost or 0) - yen)
            if need > 0 then
                state.thought = string.format("Saving ¥%s more to upgrade %s [%d→%d]", formatYenShort(need), state.nextUpgrade.name, state.nextUpgrade.upg, state.nextUpgrade.upg + 1)
                state.thoughtKind = "save"
            else
                state.thought = string.format("Upgrading %s [%d→%d]...", state.nextUpgrade.name, state.nextUpgrade.upg, state.nextUpgrade.upg + 1)
                state.thoughtKind = "upgrade"
            end
        elseif cfg.AutoPlace == false and not cfg.AutoUpgrade then
            state.thought = "Watching buffs, votes & abilities"
            state.thoughtKind = "buff"
        else
            state.thought = "All units maxed · Watching buffs & leaks"
            state.thoughtKind = "maxed"
        end
    end
    return nil
end

--[[
    Simulates full placement of the equipped loadout on an empty board without invoking remotes.
]]
function AutoPlace.DryRun(userCfg)
    local cfg = mergeConfig(userCfg or state.cfg)
    local core = resolveCore()
    local ss = AutoPlace.ScanMap(cfg)
    if not ss then return { error = "no_map_spots" } end

    local equipped = getEquippedSlots(core, cfg)
    local simPlaced, simLaneCount, simCountById, plan = {}, {}, {}, {}

    for _, unitEntry in ipairs(equipped) do
        if not (unitEntry.isFarm and not cfg.PlaceFarms) then
            local maxById = unitEntry.gameCap or unitEntry.cap
            for n = 1, unitEntry.cap do
                if unitEntry.id and (simCountById[unitEntry.id] or 0) >= maxById then
                    break
                end
                local spot = AutoPlace.PickBestSpot(unitEntry, cfg, simPlaced, simLaneCount)
                if not spot then break end
                local r = unitEntry.isFarm and cfg.FarmGap or cfg.UnitGap
                table.insert(simPlaced, { pos = spot.pos, radius = r })
                if unitEntry.id then
                    simCountById[unitEntry.id] = (simCountById[unitEntry.id] or 0) + 1
                end
                if not unitEntry.isFarm then
                    simLaneCount[spot.k] = (simLaneCount[spot.k] or 0) + 1
                end
                table.insert(plan, {
                    slot = unitEntry.slot,
                    id = unitEntry.id,
                    n = n,
                    surface = spot.surface,
                    pos = { math.round(spot.pos.X * 100) / 100, math.round(spot.pos.Y * 100) / 100, math.round(spot.pos.Z * 100) / 100 },
                    off = math.round(spot.off * 100) / 100,
                    t = math.round(spot.t * 1000) / 1000,
                })
            end
        end
    end

    return {
        totalSpots = #ss.list,
        groundSpots = ss.groundCount,
        hillSpots = ss.hillCount,
        plannedCount = #plan,
        plan = plan,
    }
end

--[[
    Hot-updates active configuration without tearing down the worker loop.
    Only invalidates cached map spots if lattice/corridor scan parameters changed.
]]
function AutoPlace.SetConfig(userCfg)
    local prev = state.cfg
    local nextCfg = mergeConfig(userCfg)
    local needRescan = prev ~= nil and (
        prev.SpotStep ~= nextCfg.SpotStep
        or prev.SpotMaxWidth ~= nextCfg.SpotMaxWidth
        or prev.MinRoadOffset ~= nextCfg.MinRoadOffset
        or prev.CellSize ~= nextCfg.CellSize
        or prev.PlaceAnywhere ~= nextCfg.PlaceAnywhere
    )
    state.cfg = nextCfg
    state.lastAreaRenderAt = 0
    if not nextCfg.ShowNextPlacement and not nextCfg.ShowPlaceArea then
        AutoPlace.ClearVisuals()
    elseif not nextCfg.ShowNextPlacement then
        state.nextPreviewSig = nil
        destroyWorkspaceFolder(NEXT_FOLDER_NAME)
    elseif not nextCfg.ShowPlaceArea then
        destroyWorkspaceFolder(AREA_FOLDER_NAME)
    end
    if needRescan then
        state.spots = nil
    end
    return nextCfg
end

function AutoPlace.GetState()
    local yenObj = LocalPlayer and LocalPlayer:FindFirstChild("_stats") and LocalPlayer._stats:FindFirstChild("resource")
    local flashActive = state.actionFlashText ~= nil and os.clock() < (state.actionFlashUntil or 0)
    return {
        running = state.running,
        wave = AutoPlace.GetWave(),
        yen = yenObj and yenObj.Value or 0,
        totalSpots = state.spots and #state.spots.list or 0,
        groundSpots = state.spots and state.spots.groundCount or 0,
        hillSpots = state.spots and state.spots.hillCount or 0,
        preview3D = state.preview3DActive,
        lastAction = state.lastAction,
        thought = state.thought,
        thoughtKind = state.thoughtKind,
        actionFlash = flashActive and state.actionFlashText or nil,
        actionFlashKind = flashActive and state.actionFlashKind or nil,
        nextPlace = state.nextPlace,
        nextUpgrade = state.nextUpgrade,
        autoPlace = state.cfg and state.cfg.AutoPlace ~= false or false,
        autoUpgrade = state.cfg and state.cfg.AutoUpgrade == true or false,
    }
end

function AutoPlace.Start(userCfg)
    AutoPlace.Stop()
    state.cfg = mergeConfig(userCfg)
    state.running = true
    state.spots = nil
    state.mapBases = nil
    state.mapTerrain = nil
    state.mapGround = nil
    state.mapHill = nil
    state.wasFinished = false
    state.lastWave = 0
    state.pending = {}
    state.lastPlaceAt = {}
    state.lastVoteStart = 0
    state.lastVoteSkip = 0
    state.failStreak = {}
    state.blockedUntil = {}
    state.badSpots = {}
    state.learnedGlobalCap = {}
    state.learnedUnitCap = {}
    state.lastSpawnAttempt = nil
    state.soldFarms = false
    state.soldAll = false
    state.sellAttemptedModels = setmetatable({}, { __mode = "k" })
    state.lastGroupBuffAt = {}
    state.lastAction = "Waiting for map"
    state.thought = "Waiting for match map to load..."
    state.thoughtKind = "wait"
    state.actionFlashText = nil
    state.actionFlashKind = nil
    state.actionFlashUntil = 0
    state.nextPlace = nil
    state.nextUpgrade = nil

    state.thread = task.spawn(function()
        local core
        repeat
            task.wait(0.25)
            core = resolveCore()
        until not state.running or (
            workspace:FindFirstChild("_BASES")
            and workspace:FindFirstChild("_terrain")
            and core.PlacementCore
            and core.PlacementCore._initialized
            and core.UnitCollection
        )
        if not state.running then return end

        local ss = AutoPlace.ScanMap(state.cfg)
        state.mapBases = workspace:FindFirstChild("_BASES")
        if ss then
            state.lastAction = "Ready"
            print(("[AutoPlace] Started: %d spots (%d ground, %d hill)"):format(#ss.list, ss.groundCount, ss.hillCount))
        end
        while state.running do
            local activeCfg = state.cfg or DEFAULT_CONFIG
            local ok, err = pcall(AutoPlace.Step, activeCfg)
            if not ok then
                warn("[AutoPlace]", err)
            end
            task.wait(math.max(0.05, tonumber(activeCfg.TickInterval) or 0.25))
        end
    end)
    return AutoPlace
end

function AutoPlace.Stop()
    state.running = false
    state.failStreak = {}
    state.blockedUntil = {}
    state.leakDeployed = {}
    state.pendingLeakSpawns = {}
    state.lastFarmAction = "place"
    state.lastAction = "Stopped"
    state.thought = "Idle"
    state.thoughtKind = "idle"
    state.actionFlashText = nil
    state.actionFlashKind = nil
    state.actionFlashUntil = 0
    state.nextPlace = nil
    state.nextUpgrade = nil
    AutoPlace.ClearVisuals()
    if state.pickConn then pcall(function() state.pickConn:Disconnect() end); state.pickConn = nil end
    if state.pickKeyConn then pcall(function() state.pickKeyConn:Disconnect() end); state.pickKeyConn = nil end
    if state.msgConn then pcall(function() state.msgConn:Disconnect() end); state.msgConn = nil end
    state.msgGuiRef = nil
    if state.thread then
        pcall(task.cancel, state.thread)
        state.thread = nil
    end
end

-- =========================================================================
-- Auto Play Presets & Preset Team Auto-Equip
-- =========================================================================
local HttpService_AP = game:GetService("HttpService")
local PRESETS_FILE = "AutoHub_AP_Presets.json"
local presetsCache = nil

local function loadPresetsDisk()
    if type(presetsCache) == "table" then return presetsCache end
    presetsCache = {}
    if type(readfile) == "function" and (type(isfile) ~= "function" or isfile(PRESETS_FILE)) then
        local ok, raw = pcall(readfile, PRESETS_FILE)
        if ok and type(raw) == "string" and #raw > 2 then
            local okJ, dec = pcall(function() return HttpService_AP:JSONDecode(raw) end)
            if okJ and type(dec) == "table" then presetsCache = dec end
        end
    end
    return presetsCache
end

local function savePresetsDisk()
    if type(writefile) == "function" and type(presetsCache) == "table" then
        pcall(function() writefile(PRESETS_FILE, HttpService_AP:JSONEncode(presetsCache)) end)
    end
end

function AutoPlace.ListPresets()
    local map = loadPresetsDisk()
    local out = {}
    for name in pairs(map) do table.insert(out, name) end
    table.sort(out)
    return out
end

function AutoPlace.GetPreset(name)
    local map = loadPresetsDisk()
    return map[tostring(name or "")]
end

function AutoPlace.SavePreset(name, cfgToSave, saveCurrentTeam)
    name = tostring(name or ""):match("^%s*(.-)%s*$")
    if name == "" then return false, "empty_name" end
    local map = loadPresetsDisk()
    local entry = type(map[name]) == "table" and map[name] or {}
    local snap = {}
    local srcCfg = type(cfgToSave) == "table" and cfgToSave or (state.cfg or DEFAULT_CONFIG)
    for k, v in pairs(srcCfg) do
        if type(v) == "boolean" or type(v) == "number" or type(v) == "string" or type(v) == "table" then
            snap[k] = v
        end
    end
    entry.config = snap
    if saveCurrentTeam then
        local teamUuids = {}
        pcall(function()
            local core = loadCore()
            local eq = getEquippedUnits(core, DEFAULT_CONFIG)
            for _, u in ipairs(eq) do
                if u.uuid and u.uuid ~= "" then table.insert(teamUuids, u.uuid) end
            end
        end)
        entry.team = teamUuids
    end
    map[name] = entry
    savePresetsDisk()
    return true, entry
end

function AutoPlace.DeletePreset(name)
    local map = loadPresetsDisk()
    if not map[tostring(name or "")] then return false end
    map[tostring(name or "")] = nil
    savePresetsDisk()
    return true
end

function AutoPlace.EquipPresetTeam(name)
    local map = loadPresetsDisk()
    local entry = map[tostring(name or "")]
    if type(entry) ~= "table" or type(entry.team) ~= "table" or #entry.team == 0 then
        return false, "no_team_saved"
    end
    local ep = ReplicatedStorage:FindFirstChild("endpoints")
    ep = ep and ep:FindFirstChild("client_to_server")
    local unequipAll = ep and ep:FindFirstChild("unequip_all")
    local equipUnit = ep and ep:FindFirstChild("equip_unit")
    if not equipUnit then return false, "remote_missing" end
    if unequipAll then pcall(function() unequipAll:InvokeServer() end); task.wait(0.25) end
    local okCount = 0
    for _, uuid in ipairs(entry.team) do
        local ok = pcall(function() equipUnit:InvokeServer(uuid) end)
        if ok then okCount += 1 end
        task.wait(0.15)
    end
    return okCount > 0, okCount
end

function AutoPlace.LoadPreset(name, equipTeam)
    local map = loadPresetsDisk()
    local entry = map[tostring(name or "")]
    if type(entry) ~= "table" or type(entry.config) ~= "table" then return false, "not_found" end
    AutoPlace.SetConfig(entry.config)
    if equipTeam or entry.config.AutoEquipPresetUnits == true then
        pcall(AutoPlace.EquipPresetTeam, name)
    end
    return true, entry.config
end

if type(getgenv) == "function" then
    pcall(function()
        local g = getgenv()
        if type(g) == "table" then g._AP_ENGINE = AutoPlace end
    end)
end

return AutoPlace

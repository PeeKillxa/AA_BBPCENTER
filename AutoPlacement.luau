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
    SlotTargetPath = {}, -- Optional per-slot override: [slot] = 0.25
    SlotMaxUpgrade = {}, -- Optional per-slot upgrade cap
    SlotTarget = {},     -- Optional per-slot priority: [slot] = "First"|"Last"|"Strongest"|"Closest"|"Boss"
    NoUpgradeIds = { erwin = true, wendy = true },
    -- Auto Buffs (active_attack)
    AutoCommander = false, -- erwin / commander
    AutoWindsong = false,  -- wendy / wenda / windsong
    AutoElfy = false,      -- leafa_evolved / elfy / sylph
    BuffInterval = 0.8,
    BuffStaggerDelay = 15.0,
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

local state = {
    running = false,
    thread = nil,
    cfg = nil,
    core = nil,
    spots = nil,
    mapBases = nil,
    pending = {}, -- { pos = Vector3, expires = number, radius = number, uuid = string }
    lastPlaceAt = {},
    lastVoteStart = 0,
    lastVoteSkip = 0,
    lastBuffAt = setmetatable({}, { __mode = "k" }),
    lastGroupBuffAt = {},
    lastPriorityAt = setmetatable({}, { __mode = "k" }),
    priorityCycles = setmetatable({}, { __mode = "k" }),
    soldFarms = false,
    soldAll = false,
    lastAction = "Idle",
    preview3DActive = false,
}

local function mergeConfig(userCfg)
    local cfg = {}
    for k, v in pairs(DEFAULT_CONFIG) do
        if type(v) == "table" then
            local copy = {}
            for sk, sv in pairs(v) do copy[sk] = sv end
            cfg[k] = copy
        else
            cfg[k] = v
        end
    end
    if type(userCfg) == "table" then
        for k, v in pairs(userCfg) do
            if type(v) == "table" and type(cfg[k]) == "table" then
                local replaced = {}
                for sk, sv in pairs(v) do replaced[sk] = sv end
                cfg[k] = replaced
            else
                cfg[k] = v
            end
        end
    end
    return cfg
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

local function raycastPlacement(core, origin, dir)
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

local function isValidHit(core, inst, def)
    if not inst or inst.Name == "_donotplace" then return false, nil end
    local ground, hill = getTerrainFolders(core)
    local onHill = hill and inst:IsDescendantOf(hill) or false
    local onGround = ground and inst:IsDescendantOf(ground) or false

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

local function collectLaneWaypoints()
    local bases = workspace:FindFirstChild("_BASES")
    if not bases then return {} end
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
    return lanes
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
    local lanes = collectLaneWaypoints()
    if next(lanes) == nil then return nil end

    local road = buildRoadModel(lanes, cfg.CellSize, cfg.SpotMaxWidth)
    local ground, hill = getTerrainFolders(core)
    local step = math.max(0.5, tonumber(cfg.SpotStep) or 2)
    local maxOff = cfg.SpotMaxWidth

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

    for x = gxStart, gxEnd, step do
        for z = gzStart, gzEnd, step do
            local proj = projectPoint(road, x, z)
            if proj and proj.off <= maxOff and proj.off >= cfg.MinRoadOffset then
                local hit = raycastPlacement(core, Vector3.new(x, proj.roadY + 60, z), Vector3.new(0, -180, 0))
                if hit and hit.Instance and hit.Instance.Name ~= "_donotplace" then
                    local isHill = hill and hit.Instance:IsDescendantOf(hill) or false
                    local isGround = ground and hit.Instance:IsDescendantOf(ground) or false
                    if isGround or isHill then
                        local spot = {
                            i = #list + 1,
                            k = proj.lane,
                            t = proj.t,
                            off = proj.off,
                            pos = hit.Position,
                            roadPos = Vector3.new(proj.roadX, proj.roadY, proj.roadZ),
                            inst = hit.Instance,
                            surface = isHill and "hill" or "ground",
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
    }
    state.spots = ss
    return ss
end

local function isFarmDef(def)
    return def.farm_amount ~= nil or def._NO_ATTACKS_UNIT == true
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
                local cap = isUniqueRec(rec) and 1 or (def.spawn_cap or 6)
                if cfg.SlotLimit[slotNum] then
                    cap = math.min(cap, cfg.SlotLimit[slotNum])
                end
                table.insert(result, {
                    slot = slotNum,
                    order = cfg.SlotOrder[slotNum] or slotNum,
                    uuid = uuid,
                    id = unitId,
                    def = def,
                    rec = rec,
                    cap = cap,
                    isFarm = isFarmDef(def),
                })
            end
        end
    end
    table.sort(result, function(a, b)
        if cfg.FarmsBeforeAttackers and a.isFarm ~= b.isFarm then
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
    local countByLane = {}
    local now = os.clock()

    if unitsFolder then
        for _, u in ipairs(unitsFolder:GetChildren()) do
            if CollectionService:HasTag(u, "player_units") and not CollectionService:HasTag(u, "minion_units") then
                local st = u:FindFirstChild("_stats")
                local plr = st and (st:FindFirstChild("player") or st:FindFirstChild("owner"))
                local isMine = plr and (plr.Value == LocalPlayer or tostring(plr.Value) == LocalPlayer.Name)
                local uuidVal = st and st:FindFirstChild("uuid")
                local uuid = uuidVal and uuidVal.Value or nil
                if isMine and uuid then
                    countByUuid[uuid] = (countByUuid[uuid] or 0) + 1
                end
                local hb = u:FindFirstChild("_hitbox")
                if hb and hb:IsA("BasePart") then
                    local radius = cfg.UnitGap
                    if hb:IsA("Part") and hb.Shape == Enum.PartType.Cylinder then
                        radius = math.min(cfg.UnitGapMax, math.max(hb.Size.Z * 0.5, cfg.UnitGap * 0.5))
                    end
                    local p = u:GetPivot().Position
                    local uid = st and st:FindFirstChild("id") and st.id.Value
                    table.insert(placed, { pos = p, radius = radius, model = u, uuid = uuid, id = uid, isMine = isMine })
                    local udef = uid and core.UnitsData[uid]
                    if state.spots and not (udef and isFarmDef(udef)) then
                        local proj = projectPoint(state.spots.road, p.X, p.Z)
                        if proj then
                            countByLane[proj.lane] = (countByLane[proj.lane] or 0) + 1
                        end
                    end
                end
            end
        end
    end

    local keptPending = {}
    for _, pend in ipairs(state.pending) do
        if pend.expires > now then
            table.insert(keptPending, pend)
            table.insert(placed, { pos = pend.pos, radius = pend.radius })
            countByUuid[pend.uuid] = (countByUuid[pend.uuid] or 0) + 1
        end
    end
    state.pending = keptPending

    return placed, countByUuid, countByLane
end

local function isSpotFree(spot, neededGap, placed)
    local sx, sy, sz = spot.pos.X, spot.pos.Y, spot.pos.Z
    for _, other in ipairs(placed) do
        if math.abs(sy - other.pos.Y) < 4.5 then
            local distXZ = math.sqrt((sx - other.pos.X) ^ 2 + (sz - other.pos.Z) ^ 2)
            local gap = math.max(neededGap, other.radius)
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

function AutoPlace.PickBestSpot(unitEntry, cfg, placed, countByLane)
    cfg = cfg or state.cfg or DEFAULT_CONFIG
    local core = resolveCore()
    local ss = state.spots or AutoPlace.ScanMap(cfg)
    if not ss or #ss.list == 0 then return nil end

    local def = unitEntry.def
    local targetLane = chooseTargetLane(ss, countByLane or {})
    local targetT = cfg.SlotTargetPath[unitEntry.slot] or cfg.TargetPathPos
    local anchorPt = roadPointAt(ss.road, targetLane, targetT)

    local minGap = unitEntry.isFarm and cfg.FarmGap or cfg.UnitGap
    local bestSpot, bestScore = nil, math.huge

    local radiiToTry = unitEntry.isFarm and { cfg.SpotMaxWidth, math.huge } or { cfg.AreaRadius, cfg.AreaRadius * 1.75, math.huge }
    for _, searchR in ipairs(radiiToTry) do
        for _, spot in ipairs(ss.list) do
            if spot.k == targetLane or searchR == math.huge then
                local validSurface = isValidHit(core, spot.inst, def)
                if validSurface and isSpotFree(spot, minGap, placed) then
                    local inRadius = true
                    if anchorPt and searchR < math.huge then
                        local dAnchor = math.sqrt((spot.pos.X - anchorPt.X) ^ 2 + (spot.pos.Z - anchorPt.Z) ^ 2)
                        inRadius = (dAnchor <= searchR)
                    end

                    if inRadius then
                        local score
                        if unitEntry.isFarm then
                            score = -spot.off + math.abs(spot.t - targetT) * 2
                        else
                            local surfacePenalty = 0
                            if def.hybrid_placement then
                                if cfg.HybridPreferHill and spot.surface ~= "hill" then surfacePenalty = 4
                                elseif not cfg.HybridPreferHill and spot.surface ~= "ground" then surfacePenalty = 4 end
                            end
                            score = math.abs(spot.t - targetT) * 120 + spot.off * 1.5 + surfacePenalty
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
    if cfg.AutoSkip and core.VoteSkipRF and (now - (state.lastVoteSkip or 0)) >= 1.5 then
        local skipGui = pgui:FindFirstChild("VoteSkip")
        if skipGui and skipGui.Enabled then
            state.lastVoteSkip = now
            local ok, res = invokeRemote(core.VoteSkipRF)
            if ok and res then
                skipGui.Enabled = false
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
    if not (cfg.AutoCommander or cfg.AutoWindsong or cfg.AutoElfy) then return end

    local now = os.clock()
    local minInterval = math.max(0.25, tonumber(cfg.BuffInterval) or 0.8)
    local stagger = math.max(0, tonumber(cfg.BuffStaggerDelay) or 15.0)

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
                                invokeRemote(core.AbilityRF, entry.model)
                                break
                            end
                        end
                    end
                end
            end
        end
    end
end

local function stepSellAtWave(core, cfg, placed)
    if not core.SellRF then return end
    if not (cfg.AutoSellFarmsAtWave or cfg.AutoSellAllAtWave) then return end

    local wave = AutoPlace.GetWave()
    if wave <= 0 then return end

    if cfg.AutoSellFarmsAtWave and not state.soldFarms and wave >= (tonumber(cfg.SellFarmsWave) or 15) then
        state.soldFarms = true
        state.lastAction = "Sell Farms @ W" .. tostring(wave)
        for _, u in ipairs(placed) do
            if u.isMine and u.model then
                local st = u.model:FindFirstChild("_stats")
                local def = u.id and core.UnitsData[u.id]
                local farmAmt = tonumber(readStatValue(st, "farm_amount", 0)) or 0
                if farmAmt > 0 or (def and isFarmDef(def)) then
                    invokeRemote(core.SellRF, u.model)
                    task.wait(0.08)
                end
            end
        end
    end

    if cfg.AutoSellAllAtWave and not state.soldAll and wave >= (tonumber(cfg.SellAllWave) or 25) then
        state.soldAll = true
        state.lastAction = "Sell All @ W" .. tostring(wave)
        for _, u in ipairs(placed) do
            if u.isMine and u.model then
                invokeRemote(core.SellRF, u.model)
                task.wait(0.08)
            end
        end
    end
end

local function stepUpgrade(core, cfg, placed)
    if not cfg.AutoUpgrade or not core.UpgradeRF then return end
    local yenObj = LocalPlayer:FindFirstChild("_stats") and LocalPlayer._stats:FindFirstChild("resource")
    local yen = yenObj and yenObj.Value or 0

    local candidates = {}
    for _, u in ipairs(placed) do
        if u.isMine and u.model then
            local st = u.model:FindFirstChild("_stats")
            local id = st and st:FindFirstChild("id") and st.id.Value
            local upg = st and st:FindFirstChild("upgrade") and st.upgrade.Value or 0
            local def = id and core.UnitsData[id]
            if def and not cfg.NoUpgradeIds[id] and type(def.upgrade) == "table" then
                local slotMax = cfg.SlotMaxUpgrade and cfg.SlotMaxUpgrade[id]
                if not slotMax or upg < slotMax then
                    local nextLvl = def.upgrade[upg + 1]
                    if nextLvl and nextLvl.cost and yen >= nextLvl.cost then
                        table.insert(candidates, {
                            model = u.model,
                            id = id,
                            cost = nextLvl.cost,
                            upg = upg,
                            isFarm = isFarmDef(def),
                        })
                    end
                end
            end
        end
    end

    if #candidates == 0 then return end
    table.sort(candidates, function(a, b)
        if cfg.UpgradeFarmsFirst and a.isFarm ~= b.isFarm then
            return a.isFarm
        end
        return a.cost < b.cost
    end)

    state.lastAction = "Upgrade " .. tostring(candidates[1].id)
    invokeRemote(core.UpgradeRF, candidates[1].model)
end

--[[
    3D In-World DryRun Preview Markers
    Renders neon rings + BillboardGui tags directly at planned placement spots.
]]
function AutoPlace.ClearPreview3D()
    state.preview3DActive = false
    local old = workspace:FindFirstChild(PREVIEW_FOLDER_NAME)
    if old then
        pcall(function() old:Destroy() end)
    end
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
            local isFarm = def and isFarmDef(def) or false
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
function AutoPlace.Step(cfg)
    cfg = cfg or state.cfg or DEFAULT_CONFIG
    local core = resolveCore()
    local bases = workspace:FindFirstChild("_BASES")
    if not bases then return nil end

    if state.mapBases ~= bases or not state.spots then
        local isNewMap = (state.mapBases ~= bases)
        state.mapBases = bases
        state.core = nil
        core = resolveCore()
        state.spots = nil
        if isNewMap then
            state.soldFarms = false
            state.soldAll = false
            state.lastGroupBuffAt = {}
        end
        local ss = AutoPlace.ScanMap(cfg)
        if ss then
            print(("[AutoPlace] Ready: %d spots (%d ground, %d hill)"):format(#ss.list, ss.groundCount, ss.hillCount))
        end
    end

    handleMatchVotes(core, cfg)

    local dataFolder = workspace:FindFirstChild("_DATA")
    local gameFinished = dataFolder and dataFolder:FindFirstChild("GameFinished")
    if gameFinished and gameFinished.Value then
        state.lastAction = "Game Finished"
        return nil
    end

    local yenObj = LocalPlayer:FindFirstChild("_stats") and LocalPlayer._stats:FindFirstChild("resource")
    local yen = yenObj and yenObj.Value or 0
    local now = os.clock()

    local equipped = getEquippedSlots(core, cfg)
    local placed, countByUuid, countByLane = snapshotPlacedUnits(core, cfg)

    stepSellAtWave(core, cfg, placed)
    if state.soldAll then
        return nil
    end

    stepBuffs(core, cfg, placed)
    stepTargetPriority(core, cfg, equipped, placed)

    if cfg.AutoPlace ~= false and core.SpawnRF then
        for _, unitEntry in ipairs(equipped) do
            if unitEntry.isFarm and not cfg.PlaceFarms then
                continue
            end
            local currentCount = countByUuid[unitEntry.uuid] or 0
            local lastT = state.lastPlaceAt[unitEntry.uuid] or 0
            if currentCount < unitEntry.cap and (now - lastT) >= cfg.PlaceDelay and yen >= (unitEntry.def.cost or 0) then
                local spot = AutoPlace.PickBestSpot(unitEntry, cfg, placed, countByLane)
                if spot then
                    local lookVec = Vector3.new(0, 0, -1)
                    if cfg.FaceRoad and spot.roadPos then
                        local dir = Vector3.new(spot.roadPos.X - spot.pos.X, 0, spot.roadPos.Z - spot.pos.Z)
                        if dir.Magnitude > 0.05 then lookVec = dir.Unit end
                    end
                    local spawnCF = CFrame.lookAt(spot.pos, spot.pos + lookVec, Vector3.new(0, 1, 0))
                    state.lastPlaceAt[unitEntry.uuid] = now
                    local ok, res = invokeRemote(core.SpawnRF, unitEntry.uuid, spawnCF)
                    if ok and res ~= false then
                        state.lastAction = "Placed " .. tostring(unitEntry.id)
                        table.insert(state.pending, {
                            uuid = unitEntry.uuid,
                            pos = spot.pos,
                            radius = unitEntry.isFarm and cfg.FarmGap or cfg.UnitGap,
                            expires = now + 1.5,
                        })
                    end
                    return { action = "spawn", unit = unitEntry.id, pos = spot.pos, off = spot.off, t = spot.t, surface = spot.surface }
                end
            end
        end
    end

    stepUpgrade(core, cfg, placed)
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
    local simPlaced, simLaneCount, plan = {}, {}, {}

    for _, unitEntry in ipairs(equipped) do
        if not (unitEntry.isFarm and not cfg.PlaceFarms) then
            for n = 1, unitEntry.cap do
                local spot = AutoPlace.PickBestSpot(unitEntry, cfg, simPlaced, simLaneCount)
                if not spot then break end
                local r = unitEntry.isFarm and cfg.FarmGap or cfg.UnitGap
                table.insert(simPlaced, { pos = spot.pos, radius = r })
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
    )
    state.cfg = nextCfg
    if needRescan then
        state.spots = nil
    end
    return nextCfg
end

function AutoPlace.GetState()
    local yenObj = LocalPlayer and LocalPlayer:FindFirstChild("_stats") and LocalPlayer._stats:FindFirstChild("resource")
    return {
        running = state.running,
        wave = AutoPlace.GetWave(),
        yen = yenObj and yenObj.Value or 0,
        totalSpots = state.spots and #state.spots.list or 0,
        groundSpots = state.spots and state.spots.groundCount or 0,
        hillSpots = state.spots and state.spots.hillCount or 0,
        preview3D = state.preview3DActive,
        lastAction = state.lastAction,
    }
end

function AutoPlace.Start(userCfg)
    AutoPlace.Stop()
    state.cfg = mergeConfig(userCfg)
    state.running = true
    state.spots = nil
    state.mapBases = nil
    state.pending = {}
    state.soldFarms = false
    state.soldAll = false
    state.lastGroupBuffAt = {}
    state.lastAction = "Waiting for map"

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
    state.lastAction = "Stopped"
    if state.thread then
        pcall(task.cancel, state.thread)
        state.thread = nil
    end
end

if type(getgenv) == "function" then
    pcall(function()
        local g = getgenv()
        if type(g) == "table" then g._AP_ENGINE = AutoPlace end
    end)
end

return AutoPlace

--[[
    AutoEvents.luau — Anime Adventures Misty Village, Event Tower, Dungeon & Cursed Womb Engine
    Handles:
      1. Misty Village & Event Tower & Blacksmith Forge:
         - AutoJoinMistyVillage (Own Room | Find Match, Stages filter), NightComes / BloodMoonComes handling
         - AutoJoinEventTower & AutoNextEventFloor
         - AutoBuyDefenses, AutoPlaceDefenses, AutoRepairDefenses
         - Blacksmith: AutoPutScarletOre, AutoCollectSwords, AutoUpgradeForge, AutoUpgradeSwordsmith
      2. Auto Dungeon:
         - AutoDungeon (dungeon_start, smart room scoring via RoomScores, AvoidCurseRooms, AvoidMapRooms, dungeon_enter_room)
         - AutoOpenChests, OpenChestsAt, AutoBuyDungeonItems, AcceptShrineOffers, StopAfterLosses, AutoLeaveDungeon
      3. Cursed Womb:
         - AutoFarmKeys, AutoCursedWomb, KeysBeforeCursedWomb
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer
local LOBBY_PLACE_ID = 8304191830

local ENV = _G
do
    if type(getgenv) == "function" then
        local ok, g = pcall(getgenv)
        if ok and type(g) == "table" then ENV = g end
    end
end

local AutoEvents = {}

local DEFAULT_CONFIG = {
    TickRate = 0.8,
    DryRun = false,

    -- Misty Village & Event Tower
    MistyJoinWith = "Own Room", -- Own Room | Find Match
    MistyStages = {}, -- set of "swordsmith_day" / "swordsmith_night" / "swordsmith_blood_moon" -> true
    AutoJoinMistyVillage = false,
    AutoMistyQuests = false,
    AutoJoinEventTower = false,
    AutoNextEventFloor = false,
    NightComes = "Stay", -- Stay | Leave | Switch
    BloodMoonComes = "Stay", -- Stay | Leave | Switch

    -- Defenses & Blacksmith
    AutoBuyDefenses = false,
    AutoPlaceDefenses = false,
    AutoRepairDefenses = false,
    AutoPutScarletOre = false,
    AutoCollectSwords = false,
    AutoUpgradeForge = false,
    AutoUpgradeSwordsmith = false,

    -- Dungeon
    AutoDungeon = false,
    RoomScoreGold = 64,
    RoomScoreWood = 4,
    RoomScoreMoney = 2,
    RoomScoreShop = 1,
    AvoidCurseRooms = true,
    CursesToAvoid = {}, -- set of curse display names/ids -> true
    AvoidMapRooms = false,
    MapsToAvoid = {}, -- set of map display names -> true
    StopAfterLosses = 0,
    AutoLeaveDungeon = false,
    AutoOpenChests = true,
    OpenChestsAt = {}, -- set of "Room 20" etc.
    AutoBuyDungeonItems = false,
    DungeonItemsToBuy = {}, -- set of item names/ids -> true
    AcceptShrineOffers = false,

    -- Cursed Womb
    AutoFarmKeys = false,
    AutoCursedWomb = false,
    KeysBeforeCursedWomb = 1,
}

local state = {
    running = false,
    thread = nil,
    cfg = nil,
    status = "Idle",
    lastError = nil,
    cachedData = nil,
    cachedSession = nil,
    nextActionAt = 0,
    nextVillageAt = 0,
    nextDungeonAt = 0,
    lossesCount = 0,
    matchDungeonRef = nil,
    matchDungeonDepth = nil,
    matchInitialLives = nil,
    matchFinAt = nil,
    shopContinueTries = 0,
    deadTries = 0,
    enterTries = 0,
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
    return cfg
end

local function readValue(parent, name, fallback)
    local obj = parent and parent:FindFirstChild(name)
    if obj and obj:IsA("ValueBase") then
        local ok, val = pcall(function() return obj.Value end)
        if ok then return val end
    end
    return fallback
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
        JoinLobby = r("request_join_lobby"),
        StartGame = r("request_start_game") or r("start_lobby"),
        LockLevel = r("request_lock_level"),
        Matchmaking = r("request_matchmaking"),
        BackToLobby = r("teleport_back_to_lobby"),
        AcceptNpcQuest = r("accept_npc_quest"),
        RedeemQuest = r("redeem_quest"),
        VillageShop = r("request_buy_village_shop"),
        EquipDefense = r("request_equip_defense"),
        RepairDefenses = r("request_repair_defenses"),
        AddOre = r("request_village_add_ore"),
        VillageCollect = r("request_village_collect"),
        VillageUpgrade = r("request_village_upgrade"),
        EventTowerNext = r("request_start_infinite_tower_from_game"),
        EventTowerOpen = r("open_infinite_tower_portal"),
        OpenPortalLevel = r("open_portal_level_new"),
        VoteFinished = r("set_game_finished_vote"),
        DungeonStart = r("dungeon_start"),
        DungeonEnter = r("dungeon_enter_room"),
        DungeonOpenChest = r("dungeon_open_chest"),
        DungeonBuy = r("dungeon_buy_shop"),
        DungeonContinueShop = r("dungeon_continue_shop"),
        DungeonContinueDeath = r("dungeon_continue_death"),
        DungeonShrine = r("dungeon_shrine_accept"),
        DungeonQuit = r("dungeon_quit"),
    }
end

local function loadGameData()
    if state.cachedData and state.cachedData.Loader then return state.cachedData end
    local out = {
        Loader = nil,
        Maps = {},
        Levels = {},
        Defenses = {},
        SwordsmithServiceClient = nil,
        DungeonServiceClient = nil,
        DungeonServiceCore = nil,
        EventTowerServiceCore = nil,
        LobbyServiceClient = nil,
        TravellingMerchantServiceClient = nil,
        GUIService = nil,
    }
    local src = ReplicatedStorage:FindFirstChild("src")
    local dataFolder = src and src:FindFirstChild("Data")
    local loaderMod = src and src:FindFirstChild("Loader")
    if loaderMod then
        local okL, L = pcall(require, loaderMod)
        if okL and type(L) == "table" then out.Loader = L end
    end
    local function fetchData(name)
        if dataFolder then
            local m = dataFolder:FindFirstChild(name)
            if m and m:IsA("ModuleScript") then
                local ok, res = pcall(require, m)
                if ok and type(res) == "table" then return res end
            end
        end
        if out.Loader and type(out.Loader.load_data) == "function" then
            local ok, res = pcall(out.Loader.load_data, nil, name)
            if ok and type(res) == "table" then return res end
        end
        return nil
    end
    out.Maps = fetchData("Maps") or {}
    out.Levels = fetchData("Levels") or {}
    out.Defenses = fetchData("Defenses") or {}

    if out.Loader then
        if type(out.Loader.load_core_service) == "function" then
            local okD, dsc = pcall(out.Loader.load_core_service, nil, "DungeonServiceCore")
            if okD and type(dsc) == "table" then out.DungeonServiceCore = dsc end
            local okET, etc = pcall(out.Loader.load_core_service, nil, "EventTowerServiceCore")
            if okET and type(etc) == "table" then out.EventTowerServiceCore = etc end
        end
        if type(out.Loader.load_client_service) == "function" then
            local okSw, sw = pcall(out.Loader.load_client_service, nil, "SwordsmithServiceClient")
            if okSw and type(sw) == "table" then out.SwordsmithServiceClient = sw end
            local okDs, ds = pcall(out.Loader.load_client_service, nil, "DungeonServiceClient")
            if okDs and type(ds) == "table" then out.DungeonServiceClient = ds end
            local okLb, lb = pcall(out.Loader.load_client_service, nil, "LobbyServiceClient")
            if okLb and type(lb) == "table" then out.LobbyServiceClient = lb end
            local okT, tm = pcall(out.Loader.load_client_service, nil, "TravellingMerchantServiceClient")
            if okT and type(tm) == "table" then out.TravellingMerchantServiceClient = tm end
            local okG, gs = pcall(out.Loader.load_client_service, nil, "GUIService")
            if okG and type(gs) == "table" then out.GUIService = gs end
        end
    end
    if out.Loader then state.cachedData = out end
    return out
end

local function getSession()
    if state.cachedSession and type(state.cachedSession) == "table" and state.cachedSession.profile_data then
        return state.cachedSession
    end
    local data = loadGameData()
    for _, svc in ipairs({ data.SwordsmithServiceClient, data.DungeonServiceClient, data.LobbyServiceClient, data.TravellingMerchantServiceClient, data.GUIService }) do
        if type(svc) == "table" and type(svc.session) == "table" and svc.session.profile_data then
            state.cachedSession = svc.session
            return state.cachedSession
        end
    end
    return state.cachedSession
end

function AutoEvents.IsLobby()
    return game.PlaceId == LOBBY_PLACE_ID or workspace:FindFirstChild("_LOBBIES") ~= nil
end

function AutoEvents.GetCatalog()
    local data = loadGameData()
    local curses, shopItems, maps = {}, {}, {}
    local dsc = data.DungeonServiceCore
    if dsc and type(dsc.ITEMS) == "table" then
        for id, it in pairs(dsc.ITEMS) do
            if type(it) == "table" and it.name then
                if tostring(id):find("_curse", 1, true) then
                    table.insert(curses, { id = tostring(id), name = tostring(it.name) })
                elseif id ~= "chest_mock_item" then
                    table.insert(shopItems, { id = tostring(id), name = tostring(it.name) })
                end
            end
        end
    end
    table.sort(curses, function(a, b) return a.name < b.name end)
    table.sort(shopItems, function(a, b) return a.name < b.name end)

    local seenMaps = {}
    for id, m in pairs(data.Maps or {}) do
        if type(m) == "table" and type(m.name) == "string" and not m.hidden then
            local idLow = tostring(id):lower()
            if idLow ~= "template" and idLow ~= "map_test" then
                local rawName = m.name:match("^%s*(.-)%s*$") or ""
                local baseName = (rawName:gsub("%s*%b()%s*$", "")):match("^%s*(.-)%s*$") or ""
                if baseName ~= "" then
                    local key = baseName:lower()
                    if not seenMaps[key] then
                        seenMaps[key] = true
                        table.insert(maps, { id = baseName, name = baseName })
                    end
                end
            end
        end
    end
    table.sort(maps, function(a, b) return a.name < b.name end)

    return {
        MistyStages = {
            { id = "swordsmith_day", name = "Day Stage" },
            { id = "swordsmith_night", name = "Night Stage" },
            { id = "swordsmith_blood_moon", name = "Blood Moon Stage" },
        },
        Curses = curses,
        DungeonItems = shopItems,
        DungeonMaps = maps,
    }
end

function AutoEvents.GetLiveState()
    local data = loadGameData()
    local sess = getSession()
    local norm = sess and sess.profile_data and sess.profile_data.inventory and sess.profile_data.inventory.normal_items or {}
    local sw = data.SwordsmithServiceClient
    local timeStr = "Unknown"
    if sw and type(sw.get_timer) == "function" then
        local okT, tm = pcall(sw.get_timer)
        if okT and type(tm) == "table" then
            local phase = tm.key and "Night" or "Day"
            timeStr = string.format("%s (%s %s)", phase, tostring(tm.title or "next in:"), tostring(tm.text or "?"))
        end
    end
    local dData = sess and sess.profile_data and sess.profile_data.dungeon_data or {}
    local dRun = "Not started"
    if type(dData) == "table" and (dData._started or dData.active) then
        local depth = (type(dData.next) == "table" and type(dData.next["1"]) == "table" and tonumber(dData.next["1"]._d))
            or tonumber(dData.room or dData.depth)
            or 20
        dRun = "Room " .. tostring(depth) .. "/20"
    end
    return {
        status = state.status,
        mistyTime = timeStr,
        scarletOre = tonumber(norm.swordsmith_scarlet_ore) or 0,
        dungeonKeys = tonumber(norm.dungeon_key) or 0,
        cursedWombKeys = tonumber(norm.key_jjk_map) or 0,
        dungeonRun = dRun,
    }
end

local DEFAULT_PRIORITY_LIST = {
    "Daily Challenge", "Challenge", "Summer Hunt", "Dungeon",
    "Misty Village", "Event Tower", "Raid", "Artifact Stage",
    "Legend Stages", "Portals", "Infinity Mansion", "Relics",
    "Evolve", "Worthiness", "Cursed Womb", "Story",
}

local function setEventReady(label, isReady)
    if type(ENV) ~= "table" then return end
    if type(ENV._AA_MODE_READY) ~= "table" then ENV._AA_MODE_READY = {} end
    ENV._AA_MODE_READY[label] = isReady and os.clock() or nil
end

local function isHigherPriorityActive(myLabel)
    if type(ENV) ~= "table" or type(ENV._AA_MODE_READY) ~= "table" then return false, nil end
    local order = (type(ENV._AA_JOIN_PRIORITY) == "table" and #ENV._AA_JOIN_PRIORITY > 0) and ENV._AA_JOIN_PRIORITY or DEFAULT_PRIORITY_LIST
    local myRank
    for i, lbl in ipairs(order) do
        if lbl == myLabel then myRank = i; break end
    end
    if not myRank then return false, nil end
    local now = os.clock()
    for i = 1, myRank - 1 do
        local ts = ENV._AA_MODE_READY[order[i]]
        if type(ts) == "number" and (now - ts) <= 6.0 then
            return true, order[i]
        end
    end
    return false, nil
end

local function resolveActiveEventTower(data, sess)
    local etc = data and data.EventTowerServiceCore
    if type(etc) ~= "table" or type(etc.get_current) ~= "function" then
        return nil, nil, nil, nil
    end
    local okC, worldId, worldDef = pcall(etc.get_current, workspace:GetServerTimeNow())
    if not okC or type(worldId) ~= "string" or worldId == "" then
        return nil, nil, nil, nil
    end
    local cleared = 0
    if type(etc.get_floors_cleared) == "function" then
        local okF, fl = pcall(etc.get_floors_cleared, sess, worldId)
        if okF and type(fl) == "number" then cleared = math.max(0, math.floor(fl)) end
    end
    local targetFloor = cleared + 1
    local levelId = nil
    if type(etc.get_floor_level_id) == "function" then
        local okL, lid = pcall(etc.get_floor_level_id, worldId, targetFloor)
        if okL and type(lid) == "string" and lid ~= "" then
            levelId = lid
        elseif cleared >= 1 then
            targetFloor = cleared
            local okL2, lid2 = pcall(etc.get_floor_level_id, worldId, targetFloor)
            if okL2 and type(lid2) == "string" and lid2 ~= "" then
                levelId = lid2
            end
        end
    end
    if not levelId then
        levelId = worldId .. "_" .. tostring(targetFloor)
    end
    local towerName = (type(worldDef) == "table" and (worldDef.name or (type(worldDef._event_tower) == "table" and worldDef._event_tower.name))) or worldId
    return worldId, targetFloor, levelId, tostring(towerName)
end

local function findOwnedPortalLobbyName(data)
    local lsc = data and data.LobbyServiceClient
    if type(lsc) == "table" and type(lsc.current_lobby) == "string" and lsc.current_lobby ~= "" then
        local mdl = lsc.current_lobby_model
        if mdl == nil or (typeof(mdl) == "Instance" and mdl.Parent ~= nil and readValue(mdl, "Teleporting", false) ~= true) then
            return lsc.current_lobby
        end
    end
    local portals = workspace:FindFirstChild("_PORTALS")
    local lobbies = portals and portals:FindFirstChild("Lobbies")
    if lobbies then
        for _, lob in ipairs(lobbies:GetChildren()) do
            if lob:IsA("Model") then
                local owner = readValue(lob, "Owner", nil)
                local active = readValue(lob, "Active", false)
                local tp = readValue(lob, "Teleporting", false)
                if owner == LocalPlayer and active and not tp then
                    return lob.Name
                end
            end
        end
    end
    return nil
end

local function stepMistyLobby(cfg, remotes)
    local data = loadGameData()
    local sess = getSession()
    local etWorldId, etFloor, etLevelId, etName = nil, nil, nil, nil
    if cfg.AutoJoinEventTower then
        etWorldId, etFloor, etLevelId, etName = resolveActiveEventTower(data, sess)
    end
    setEventReady("Event Tower", cfg.AutoJoinEventTower == true and etLevelId ~= nil)
    setEventReady("Misty Village", cfg.AutoJoinMistyVillage == true)
    if not (cfg.AutoJoinMistyVillage or cfg.AutoJoinEventTower or cfg.AutoPutScarletOre or cfg.AutoCollectSwords or cfg.AutoUpgradeForge or cfg.AutoUpgradeSwordsmith) then
        return
    end
    if os.clock() < state.nextVillageAt then return end
    state.nextVillageAt = os.clock() + 4.0

    local norm = sess and sess.profile_data and sess.profile_data.inventory and sess.profile_data.inventory.normal_items or {}

    if cfg.AutoPutScarletOre and (tonumber(norm.swordsmith_scarlet_ore) or 0) > 0 and not cfg.DryRun then
        invokeRemote(remotes.AddOre)
        task.wait(0.2)
    end
    if cfg.AutoCollectSwords and not cfg.DryRun then
        invokeRemote(remotes.VillageCollect)
        task.wait(0.2)
    end
    if cfg.AutoUpgradeForge and not cfg.DryRun then
        invokeRemote(remotes.VillageUpgrade, "forge")
        task.wait(0.2)
    end
    if cfg.AutoUpgradeSwordsmith and not cfg.DryRun then
        invokeRemote(remotes.VillageUpgrade, "swordsmith")
        task.wait(0.2)
    end

    if cfg.AutoJoinEventTower then
        if not etLevelId then
            state.status = "No active Event Tower"
        else
            local blocked, higher = isHigherPriorityActive("Event Tower")
            if blocked then
                state.status = "Yielded to " .. tostring(higher)
            else
                state.status = string.format("Event Tower F%d (%s)", tonumber(etFloor) or 1, tostring(etName))
                if not cfg.DryRun then
                    if cfg.MistyJoinWith == "Find Match" then
                        invokeRemote(remotes.Matchmaking, etLevelId)
                    else
                        -- Exact EventTowerUI flow: open_portal_level_new(levelId, { difficulty="Hard", friends_only=true }) -> request_start_game(portalLobbyName)
                        local ownedLobby = findOwnedPortalLobbyName(data)
                        if ownedLobby then
                            invokeRemote(remotes.StartGame, ownedLobby)
                        else
                            invokeRemote(remotes.OpenPortalLevel, etLevelId, { difficulty = "Hard", friends_only = true })
                            for _ = 1, 10 do
                                task.wait(0.25)
                                ownedLobby = findOwnedPortalLobbyName(data)
                                if ownedLobby then break end
                            end
                            if ownedLobby then
                                invokeRemote(remotes.StartGame, ownedLobby)
                            end
                        end
                    end
                end
                return
            end
        end
    end

    if cfg.AutoJoinMistyVillage then
        local blocked, higher = isHigherPriorityActive("Misty Village")
        if blocked then
            state.status = "Yielded to " .. tostring(higher)
            return
        end
        local sw = data.SwordsmithServiceClient
        local tm = sw and sw.get_timer and sw.get_timer() or nil
        local desired = tm and tm.key and "swordsmith_night" or "swordsmith_day"
        if type(cfg.MistyStages) == "table" and next(cfg.MistyStages) ~= nil then
            if cfg.MistyStages[desired] ~= true then
                for k, en in pairs(cfg.MistyStages) do
                    if en == true then desired = k break end
                end
            end
        end
        state.status = "Misty: " .. desired
        if not cfg.DryRun then
            if cfg.MistyJoinWith == "Find Match" then
                invokeRemote(remotes.Matchmaking, desired)
            else
                local podFolder = workspace:FindFirstChild("_swordsmith_lobby_ini")
                local lobbyPod = podFolder and podFolder:FindFirstChildWhichIsA("Model") or nil
                if lobbyPod then
                    invokeRemote(remotes.JoinLobby, lobbyPod.Name)
                    task.wait(0.4)
                    invokeRemote(remotes.LockLevel, lobbyPod.Name, desired, false, "Normal")
                    task.wait(0.4)
                    invokeRemote(remotes.StartGame, lobbyPod.Name)
                else
                    invokeRemote(remotes.Matchmaking, desired)
                end
            end
        end
    end
end

local function isMatchFinishedForDungeon()
    local dataFolder = workspace:FindFirstChild("_DATA")
    if dataFolder and readValue(dataFolder, "GameFinished", false) == true then
        return true
    end
    local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local resGui = pg and pg:FindFirstChild("ResultsUI")
    if resGui and resGui:IsA("ScreenGui") and resGui.Enabled then
        return true
    end
    return false
end

local function normalizeMapBaseName(name)
    if type(name) ~= "string" then return "" end
    local raw = name:match("^%s*(.-)%s*$") or ""
    return (raw:gsub("%s*%b()%s*$", "")):match("^%s*(.-)%s*$") or ""
end

local function scoreDungeonRoom(c, cfg, data, types)
    if type(c) ~= "table" then return -1e9 end
    local score = 0
    local tMap = type(c._t) == "table" and c._t or {}
    if tMap[types.TREASURE_GOLD] then score += (tonumber(cfg.RoomScoreGold) or 64) end
    if tMap[types.TREASURE] then score += (tonumber(cfg.RoomScoreWood) or 4) end
    if tMap[types.MONEY] then score += (tonumber(cfg.RoomScoreMoney) or 2) end
    if tMap[types.SHOP] then score += (tonumber(cfg.RoomScoreShop) or 1) end
    if tMap[types.CURSE] then
        local curseVal = tMap[types.CURSE]
        local curseId = type(curseVal) == "table" and curseVal.id or nil
        local curseDef = curseId and data.DungeonServiceCore and data.DungeonServiceCore.ITEMS and data.DungeonServiceCore.ITEMS[curseId]
        local curseName = (type(curseDef) == "table" and curseDef.name) or tostring(curseId or "")
        local noList = type(cfg.CursesToAvoid) ~= "table" or next(cfg.CursesToAvoid) == nil
        if cfg.AvoidCurseRooms and (noList or cfg.CursesToAvoid[curseName] or (curseId and cfg.CursesToAvoid[curseId])) then
            score -= 10000
        end
    end
    local mapId = type(c._l) == "table" and c._l.map or nil
    local locName = type(c._l) == "table" and c._l._location_name or nil
    local mapDefName = mapId and data.Maps and data.Maps[mapId] and data.Maps[mapId].name or nil
    local baseName = normalizeMapBaseName(mapDefName or locName or "")
    if cfg.AvoidMapRooms and type(cfg.MapsToAvoid) == "table" then
        if (mapId and cfg.MapsToAvoid[mapId])
            or (mapDefName and cfg.MapsToAvoid[mapDefName])
            or (locName and cfg.MapsToAvoid[locName])
            or (baseName ~= "" and cfg.MapsToAvoid[baseName]) then
            score -= 5000
        end
    end
    return score
end

local function stepDungeon(cfg, remotes)
    if type(ENV) == "table" then
        ENV._AEV_AUTO_DUNGEON = (cfg.AutoDungeon == true)
    end
    if not cfg.AutoDungeon then
        setEventReady("Dungeon", false)
        return
    end
    local inLobby = AutoEvents.IsLobby()
    local data = loadGameData()
    local sess = getSession()
    local dData = sess and sess.profile_data and sess.profile_data.dungeon_data
    local norm = sess and sess.profile_data and sess.profile_data.inventory and sess.profile_data.inventory.normal_items or {}
    local keys = tonumber(norm.dungeon_key) or 0
    local dsc = data.DungeonServiceCore
    local types = (dsc and dsc.TYPES) or {
        CURSE = "0", SHOP = "1", MONEY = "2", TREASURE_GOLD = "3",
        TREASURE = "4", BOSS_FINAL = "5", OPEN_CHEST = "6", SHRINE = "7",
    }

    local isStarted = type(dData) == "table" and (dData._started == true or dData.active == true)
    local isDead = type(dData) == "table" and dData._dead ~= nil and dData._dead ~= false
    local dungeonReadyInLobby = inLobby and (isStarted or isDead or keys > 0)
    setEventReady("Dungeon", dungeonReadyInLobby)

    local ld = data.Loader and data.Loader.LevelData
    local inDungeonMatch = (not inLobby) and type(ld) == "table" and ld._dungeon ~= nil

    if not inLobby then
        if not inDungeonMatch then
            return
        end
        if not isMatchFinishedForDungeon() then
            -- Capture pre-finish dungeon_data reference so we never re-enter stale selected_next before on_dungeon_changed arrives
            if state.matchDungeonRef == nil and type(dData) == "table" then
                state.matchDungeonRef = dData
                state.matchDungeonDepth = tonumber(type(ld._dungeon) == "table" and ld._dungeon.depth) or nil
                state.matchInitialLives = tonumber(type(dData.selected_next) == "table" and dData.selected_next.lives) or nil
            end
            state.matchFinAt = nil
            state.shopContinueTries = 0
            state.deadTries = 0
            state.enterTries = 0
            return
        end
    else
        state.matchDungeonRef = nil
        state.matchDungeonDepth = nil
        state.matchInitialLives = nil
        state.matchFinAt = nil
        state.enterTries = 0
    end

    if os.clock() < state.nextDungeonAt then return end
    state.nextDungeonAt = os.clock() + 2.2

    if inLobby then
        local blocked, higher = isHigherPriorityActive("Dungeon")
        if blocked then
            state.status = "Yielded to " .. tostring(higher)
            return
        end
    else
        local now = os.clock()
        if not state.matchFinAt then
            state.matchFinAt = now
        end
        -- Wait for match reward/end processing and verify on_dungeon_changed updated dData
        if (now - state.matchFinAt) < 2.5 then
            state.status = "Dungeon: Waiting match results..."
            return
        end
        local curShopCheck = type(dData) == "table" and type(dData.current_shops) == "table" and (dData.current_shops[1] or dData.current_shops["1"]) or nil
        local curNextDepthCheck = type(dData) == "table" and type(dData.next) == "table" and type(dData.next["1"]) == "table" and tonumber(dData.next["1"]._d) or nil
        local curLivesCheck = type(dData) == "table" and type(dData.selected_next) == "table" and tonumber(dData.selected_next.lives) or nil
        local dDataUpdated = (state.matchDungeonRef == nil)
            or (dData ~= state.matchDungeonRef)
            or (not isStarted)
            or isDead
            or (curShopCheck ~= nil)
            or (type(dData) == "table" and dData.selected_next == nil)
            or (curNextDepthCheck ~= nil and state.matchDungeonDepth ~= nil and curNextDepthCheck > state.matchDungeonDepth)
            or (curLivesCheck ~= nil and state.matchInitialLives ~= nil and curLivesCheck ~= state.matchInitialLives)

        if not dDataUpdated then
            if (now - state.matchFinAt) < 14.0 then
                state.status = "Dungeon: Waiting server depth sync..."
                return
            end
            -- Server didn't replicate dungeon_data inside match; return to Lobby safely instead of re-entering stale depth
            state.status = "Dungeon: Sync timeout -> Lobby"
            if not cfg.DryRun then
                invokeRemote(remotes.BackToLobby)
                state.nextDungeonAt = os.clock() + 5.0
            end
            return
        end
    end

    -- 1. Handle You Died screen (all 5 lives lost)
    if isDead or (type(dData) == "table" and type(dData.selected_next) == "table" and tonumber(dData.selected_next.lives) == 0) then
        state.deadTries = (state.deadTries or 0) + 1
        if not inLobby then
            -- Match servers ignore dungeon_continue_death; try once then return to Lobby to reset cleanly back to Depth 1
            if state.deadTries == 1 then
                state.status = "Dungeon Died -> Continue"
                if not cfg.DryRun then
                    invokeRemote(remotes.DungeonContinueDeath)
                end
            else
                state.status = "Dungeon Died -> Lobby (Reset Depth 1)"
                if not cfg.DryRun then
                    invokeRemote(remotes.BackToLobby)
                    state.nextDungeonAt = os.clock() + 5.0
                end
            end
        else
            if state.deadTries <= 3 then
                state.status = "Dungeon Continue (Died -> Reset)"
                if not cfg.DryRun then
                    invokeRemote(remotes.DungeonContinueDeath)
                end
            else
                state.status = "Dungeon Reset (Quit fallback)"
                if not cfg.DryRun then
                    invokeRemote(remotes.DungeonQuit)
                    state.deadTries = 0
                end
            end
        end
        return
    else
        state.deadTries = 0
    end

    -- 2. Handle intermediate Shop / Open Treasure Chests / Shrine screens (dData.current_shops[1])
    local curShop = type(dData) == "table" and type(dData.current_shops) == "table" and (dData.current_shops[1] or dData.current_shops["1"]) or nil
    if type(curShop) == "table" then
        if curShop._t == types.OPEN_CHEST then
            local nextDepth = type(dData.next) == "table" and type(dData.next["1"]) == "table" and tonumber(dData.next["1"]._d) or nil
            local isFinalRoom = (nextDepth == nil)
            local chestRoom = isFinalRoom and (tonumber(dsc and dsc.NUM_ROOMS) or 20) or math.max(1, nextDepth - 1)
            local openHere = cfg.AutoOpenChests == true and (
                (type(cfg.OpenChestsAt) ~= "table" or next(cfg.OpenChestsAt) == nil)
                or cfg.OpenChestsAt["Room " .. tostring(chestRoom)] == true
                or isFinalRoom
            )
            local res = type(dData._resources) == "table" and dData._resources or {}
            local goldChests = tonumber(res.treasure_gold) or 0
            local woodChests = tonumber(res.treasure) or 0
            if openHere and not cfg.DryRun then
                if goldChests > 0 then
                    state.status = "Dungeon Open Gold Chest (Room " .. tostring(chestRoom) .. ")"
                    invokeRemote(remotes.DungeonOpenChest, true)
                    state.nextDungeonAt = os.clock() + 0.8
                    return
                elseif woodChests > 0 then
                    state.status = "Dungeon Open Wood Chest (Room " .. tostring(chestRoom) .. ")"
                    invokeRemote(remotes.DungeonOpenChest)
                    state.nextDungeonAt = os.clock() + 0.8
                    return
                end
            end
            state.status = "Dungeon Continue (Chests)"
            if not cfg.DryRun then
                state.shopContinueTries = (state.shopContinueTries or 0) + 1
                invokeRemote(remotes.DungeonContinueShop)
                if not inLobby and state.shopContinueTries >= 6 then
                    invokeRemote(remotes.BackToLobby)
                    state.nextDungeonAt = os.clock() + 5.0
                end
            end
            return
        elseif curShop._t == types.SHOP then
            if cfg.AutoBuyDungeonItems and type(curShop.data) == "table" and not cfg.DryRun then
                local res = type(dData._resources) == "table" and dData._resources or {}
                local money = tonumber(res.money) or 0
                local priceMult = 1
                if dsc and type(dsc.sum_item_values) == "function" then
                    local okM, sumV = pcall(dsc.sum_item_values, dData, "shop_prices")
                    if okM and type(sumV) == "number" then
                        priceMult = math.max(0, sumV + 1)
                    end
                end
                local noFilter = type(cfg.DungeonItemsToBuy) ~= "table" or next(cfg.DungeonItemsToBuy) == nil
                for shopKey, entry in pairs(curShop.data) do
                    if type(entry) == "table" and entry.id then
                        local itemDef = dsc and dsc.ITEMS and dsc.ITEMS[entry.id]
                        local itemName = type(itemDef) == "table" and itemDef.name or tostring(entry.id)
                        local want = noFilter or cfg.DungeonItemsToBuy[entry.id] == true or cfg.DungeonItemsToBuy[itemName] == true
                        local cost = math.ceil((tonumber(type(itemDef) == "table" and itemDef.cost) or 0) * priceMult)
                        if want and cost > 0 and money >= cost then
                            state.status = "Dungeon Buy: " .. tostring(itemName)
                            invokeRemote(remotes.DungeonBuy, shopKey)
                            state.nextDungeonAt = os.clock() + 0.9
                            return
                        end
                    end
                end
            end
            state.status = "Dungeon Continue (Shop)"
            if not cfg.DryRun then
                state.shopContinueTries = (state.shopContinueTries or 0) + 1
                invokeRemote(remotes.DungeonContinueShop)
                if not inLobby and state.shopContinueTries >= 6 then
                    invokeRemote(remotes.BackToLobby)
                    state.nextDungeonAt = os.clock() + 5.0
                end
            end
            return
        elseif curShop._t == types.SHRINE then
            if cfg.AcceptShrineOffers then
                state.status = "Dungeon Accept Shrine"
                if not cfg.DryRun then
                    invokeRemote(remotes.DungeonShrine)
                end
            else
                state.status = "Dungeon Skip Shrine"
                if not cfg.DryRun then
                    invokeRemote(remotes.DungeonContinueShop)
                end
            end
            return
        end
    end

    -- 3. Start a new Dungeon run in Lobby (or return to Lobby if the 20-room run just finished inside a match)
    if not isStarted then
        if inLobby and keys > 0 then
            state.status = "Dungeon Start"
            if not cfg.DryRun then
                invokeRemote(remotes.DungeonStart)
            end
        elseif inLobby then
            state.status = "Dungeon: No Keys (0)"
        else
            state.status = "Dungeon Complete -> Lobby"
            if not cfg.DryRun then
                invokeRemote(remotes.BackToLobby)
                state.nextDungeonAt = os.clock() + 5.0
            end
        end
        return
    end

    -- 4. If a room is already locked in via selected_next (e.g. retrying after a defeat, 1..4 lives left), re-enter it or stop on loss limit
    if type(dData.selected_next) == "table" and dData.selected_next.choice_str then
        local livesLeft = tonumber(dData.selected_next.lives) or 5
        local losses = math.max(0, 5 - livesLeft)
        local stopLim = tonumber(cfg.StopAfterLosses) or 0
        if stopLim > 0 and losses >= stopLim then
            state.status = string.format("Dungeon Stopped (%d/%d losses)", losses, stopLim)
            if cfg.AutoLeaveDungeon and not cfg.DryRun then
                if inLobby then
                    invokeRemote(remotes.DungeonQuit)
                else
                    invokeRemote(remotes.BackToLobby)
                    state.nextDungeonAt = os.clock() + 5.0
                end
            end
            return
        end
        local forcedChoice = tostring(dData.selected_next.choice_str)
        state.enterTries = (state.enterTries or 0) + 1
        if not inLobby and state.enterTries >= 4 then
            state.status = "Dungeon Retry -> Lobby"
            if not cfg.DryRun then
                invokeRemote(remotes.BackToLobby)
                state.nextDungeonAt = os.clock() + 5.0
            end
            return
        end
        state.status = string.format("Dungeon Retry Room (Door %s · %d/5 lives)", forcedChoice, livesLeft)
        if not cfg.DryRun then
            invokeRemote(remotes.DungeonEnter, forcedChoice)
            state.nextDungeonAt = os.clock() + 5.0
        end
        return
    end

    -- 5. Evaluate the 3 current room doors in dData.next["1".."3"] (with lookahead tiebreaker from next1..next3)
    local nextTable = type(dData.next) == "table" and dData.next or nil
    if nextTable then
        local bestChoice, bestScore, bestDepth = nil, -1e9, 1
        for i = 1, 3 do
            local key = tostring(i)
            local c = nextTable[key]
            if type(c) == "table" then
                local score = scoreDungeonRoom(c, cfg, data, types)
                -- Tie-breaker using lookahead room(s) behind this door
                local lookahead = nextTable["next" .. key]
                if type(lookahead) == "table" then
                    local bestNext = nil
                    for j = 1, 3 do
                        local nc = lookahead[tostring(j)]
                        if type(nc) == "table" then
                            local ns = scoreDungeonRoom(nc, cfg, data, types)
                            if bestNext == nil or ns > bestNext then bestNext = ns end
                        end
                    end
                    if bestNext then
                        score += bestNext * 0.1
                    end
                end
                if score > bestScore then
                    bestScore = score
                    bestDepth = tonumber(c._d) or 1
                    bestChoice = (type(c._l) == "table" and type(c._l._dungeon) == "table" and c._l._dungeon.choice_str) or key
                end
            end
        end
        if bestChoice then
            state.enterTries = (state.enterTries or 0) + 1
            if not inLobby and state.enterTries >= 4 then
                state.status = "Dungeon Next -> Lobby"
                if not cfg.DryRun then
                    invokeRemote(remotes.BackToLobby)
                    state.nextDungeonAt = os.clock() + 5.0
                end
                return
            end
            state.status = string.format("Dungeon Enter Depth %d (Door %s)", bestDepth, tostring(bestChoice))
            if not cfg.DryRun then
                invokeRemote(remotes.DungeonEnter, tostring(bestChoice))
                state.nextDungeonAt = os.clock() + 5.0
            end
        end
    end
end

local function stepCursedWomb(cfg, remotes)
    if not (cfg.AutoFarmKeys or cfg.AutoCursedWomb) then
        setEventReady("Cursed Womb", false)
        return
    end
    local sess = getSession()
    local norm = sess and sess.profile_data and sess.profile_data.inventory and sess.profile_data.inventory.normal_items or {}
    local keys = tonumber(norm.key_jjk_map) or 0
    local need = math.max(1, tonumber(cfg.KeysBeforeCursedWomb) or 1)
    local canEnterWomb = cfg.AutoCursedWomb == true and keys >= need
    setEventReady("Cursed Womb", canEnterWomb)
    if os.clock() < state.nextActionAt then return end
    state.nextActionAt = os.clock() + 4.5
    if canEnterWomb then
        local blocked, higher = isHigherPriorityActive("Cursed Womb")
        if blocked then
            state.status = "Yielded to " .. tostring(higher)
            return
        end
        state.status = "Join Cursed Womb"
        if not cfg.DryRun then
            invokeRemote(remotes.Matchmaking, "jjk_finger")
        end
    elseif cfg.AutoFarmKeys and keys < need then
        state.status = "Farm Keys (" .. tostring(keys) .. "/" .. tostring(need) .. ")"
    end
end

function AutoEvents.Step(userCfg)
    local cfg = userCfg and mergeConfig(userCfg) or state.cfg or DEFAULT_CONFIG
    local remotes = getRemotes()
    if AutoEvents.IsLobby() then
        if ENV._AMISC_QUESTS_PENDING == true then
            state.status = "Waiting for Quests & Rewards"
            return
        end
        stepMistyLobby(cfg, remotes)
        stepDungeon(cfg, remotes)
        stepCursedWomb(cfg, remotes)
    else
        for _, lbl in ipairs({ "Event Tower", "Misty Village", "Dungeon", "Cursed Womb" }) do
            setEventReady(lbl, false)
        end
        stepDungeon(cfg, remotes)
        if cfg.AutoNextEventFloor and not cfg.DryRun and os.clock() >= (state.nextActionAt or 0) then
            local data = loadGameData()
            local etc = data and data.EventTowerServiceCore
            local ld = data and data.Loader and data.Loader.LevelData
            if etc and type(etc.get_floor_of_level) == "function" and type(ld) == "table" then
                local okET, etWid, etFl = pcall(etc.get_floor_of_level, ld)
                if okET and type(etWid) == "string" and isMatchFinishedForDungeon() then
                    state.nextActionAt = os.clock() + 3.0
                    state.status = string.format("Event Tower Next Floor (F%d -> F%d)", tonumber(etFl) or 1, (tonumber(etFl) or 1) + 1)
                    invokeRemote(remotes.VoteFinished, "replay")
                end
            end
        end
        if cfg.AutoRepairDefenses and not cfg.DryRun then
            invokeRemote(remotes.RepairDefenses)
        end
    end
end

function AutoEvents.SetConfig(userCfg)
    state.cfg = mergeConfig(userCfg)
    return state.cfg
end

function AutoEvents.Start(userCfg)
    AutoEvents.Stop()
    state.cfg = mergeConfig(userCfg)
    state.running = true
    state.status = "Events Active"
    state.thread = task.spawn(function()
        while state.running do
            local activeCfg = state.cfg or DEFAULT_CONFIG
            local ok, err = pcall(AutoEvents.Step, activeCfg)
            if not ok then
                state.lastError = tostring(err)
                warn("[AutoEvents]", err)
            end
            task.wait(math.max(0.3, tonumber(activeCfg.TickRate) or 0.8))
        end
    end)
    return AutoEvents
end

function AutoEvents.Stop()
    state.running = false
    state.status = "Idle"
    if type(ENV) == "table" then
        ENV._AEV_AUTO_DUNGEON = false
    end
    for _, lbl in ipairs({ "Event Tower", "Misty Village", "Dungeon", "Cursed Womb" }) do
        setEventReady(lbl, false)
    end
    if state.thread then
        pcall(task.cancel, state.thread)
        state.thread = nil
    end
end

if type(ENV) == "table" then
    ENV._AEV_ENGINE = AutoEvents
end

return AutoEvents

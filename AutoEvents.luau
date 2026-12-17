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
    AutoBuyVillageShop = false,
    VillageShopItems = {},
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
    RoomScoreShrine = 1,
    RoomLookaheadWeight = 0.9, -- XT-grade 90% lookahead into best child room
    AvoidCurseRooms = true,
    CursesToAvoid = {}, -- set of curse display names/ids -> true
    CurseScores = {}, -- optional per-curse penalty overrides (e.g. -100, -500)
    AvoidMapRooms = false,
    MapsToAvoid = {}, -- set of map display names -> true
    MapScores = {}, -- optional per-map penalty overrides
    StopAfterLosses = 0,
    DungeonAllAvoided = "Pick Least Bad", -- Pick Least Bad | Pause And Leave | Pause
    AutoLeaveDungeon = false,
    AutoOpenChests = true,
    OpenChestsAt = {}, -- set of "Room 20" etc.
    AutoBuyDungeonItems = false,
    DungeonItemsToBuy = {}, -- set of item names/ids -> true
    BuyScores = {}, -- optional per-item buy priority scores (higher = buy first)
    AcceptShrineOffers = false,
    ShrineCursesToAccept = {}, -- set of allowed shrine curse names/ids (empty = any when AcceptShrineOffers=true)
    ShrineRewardsToAccept = {}, -- set of wanted shrine reward names/ids (empty = any)

    -- Cursed Womb
    AutoFarmKeys = false,
    AutoCursedWomb = false,
    KeysBeforeCursedWomb = 1,

    -- Heaven's Stadium (UPD 21.6.0)
    AutoStadium = false,
    StadiumMode = "Smart", -- Smart | Climb | Fight | Training | Survival
    StadiumTargetFloor = 40, -- In Smart mode: Climb until this floor (40 unlocks Survival), then Survival -> Fight/Climb
    StadiumClimbAfterSurvival = false, -- In Smart mode: keep climbing toward Floor 200 when out of Survival keys
    StadiumFarmFloor = 0, -- 0 = highest unlocked Fight/Training floor, or explicit floor 1..200
    StadiumSurvivalJoinMode = "Join Open (Fallback Host)", -- Join Open (Fallback Host) | Join Open Only (Free) | Host & Wait Players | Host Solo
    StadiumSurvivalMinPlayers = 4, -- When Host & Wait: start once >= N players (or timeout)
    StadiumSurvivalWaitSecs = 25, -- Max wait seconds for teammates when Host & Wait
    StadiumSurvivalFallback = "Fight", -- Fight | Climb | Wait (when Survival keys == 0 & no open lobbies)
    AutoStadiumElevator = true, -- Auto enter Heaven's Stadium Lobby from Main Lobby
    AutoStadiumNextFloor = true, -- Auto vote replay/next floor after Stadium matches
    AutoStadiumRetry = true, -- Auto retry failed Stadium floor
    AutoStadiumSkipHorde = true, -- Auto vote_skip_horde on "Send Next Horde?"
    AutoStadiumHeal = true, -- Auto use Texture Gum (use_arena_heal) when HP% <= threshold
    StadiumHealBelowPct = 70,
    AutoStadiumUseBuckets = true, -- Auto apply Candy Buckets post-match & saved boosts
    AutoStadiumUseTeacups = true, -- Auto apply Fortune Teacups post-match & saved boosts
    StadiumMaxBuckets = 12,
    StadiumMaxTeacups = 12,
    StadiumBoostMinFloor = 100, -- Only burn Buckets/Teacups in Fight when floor >= this (0 = any)
    StadiumBoostMinWave = 30, -- Only burn Buckets/Teacups in Survival when wave >= this (0 = any)
    AutoStadiumWalls = true, -- Auto place & repair free breakable Arena Walls along zombie routes
    StadiumWallRepairBelowPct = 50, -- Repair placed walls when HP% drops below this
    AutoStadiumDefenses = true, -- Auto place unlocked Stadium Defenses along active zombie route
    AutoStadiumCharms = true, -- Auto trigger active Stadium Charms (e.g. Clockwork Round freeze)
    StadiumCharmMinEnemies = 8, -- Only trigger active Stadium Charm when >= N enemies are alive
    AutoStadiumAutoEquipCharms = true, -- Auto equip best 3 Stadium Charms by tier + roll quality
    AutoStadiumDeleteCharms = false, -- Auto delete unequipped Stadium Charms below roll threshold
    StadiumKeepCharmRollPct = 70, -- Keep Stadium Charms with roll >= this % (0..100)
    AutoStadiumShop = true, -- Auto spend Stadium Tickets in Stadium Shop
    AutoStadiumBuyUpgrades = true, -- Buy Defense Lv.2-5 & Max Health upgrades automatically
    AutoStadiumBuyGums = true, -- Restock Texture Gum up to StadiumKeepGums
    StadiumKeepGums = 5,
    AutoStadiumBuyBuckets = false, -- Spend leftover Tickets on Candy Buckets
    AutoStadiumBuyTeacups = false, -- Spend leftover Tickets on Fortune Teacups
    AutoStadiumBuyPhantomStar = false, -- Auto buy Phantom Star (capsule_halloween3) in Stadium Shop
    AutoStadiumSurvivalRewards = true, -- Auto claim weekly Survival leaderboard rewards
    -- Advanced Stadium XT v0.9.7 Parity+
    AutoStadiumMoveUnits = false, -- Auto reposition DPS units via arena_move_unit toward active zombie clusters
    StadiumMoveMinEnemies = 3,
    AutoStadiumCraftPortal = false, -- Auto craft Phantom Thief's Portal from 12 Phantom Pages (use_item arena_secret_shard)
    AutoStadiumBossPortal = false, -- Auto open & start Zombified Boss Portal (portal_item__arena_challenge)
    AutoStadiumSecretPortal = false, -- Auto open & start Phantom Thief's Portal (portal_item__arena_secret)
    StadiumPortalOrder = "Phantom Thief's Portal", -- Phantom Thief's Portal | Zombified Boss Portal
    AutoStadiumChallenges = false, -- Auto challenge Magician / Pink Gunner NPCs (open_magician_rematch)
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
    -- Heaven's Stadium state
    nextStadiumAt = 0,
    nextStadiumShopAt = 0,
    nextStadiumDefenseAt = 0,
    nextStadiumWallAt = 0,
    nextStadiumCharmAt = 0,
    nextStadiumCharmEquipAt = 0,
    nextStadiumHordeAt = 0,
    stadiumSavedChecked = false,
    stadiumBoardChecked = false,
    stadiumHostOpenedAt = nil,
    stadiumJoinedLobbyId = nil,
    stadiumJoinedLobbyAt = nil,
    stadiumMatchFinAt = nil,
    stadiumMatchBoostSent = false,
    stadiumReplayTries = 0,
    stadiumHostCooldownUntil = 0,
    stadiumLastMatchKey = nil,
    stadiumDefAttempts = {},
    stadiumUsedSpots = {},
    stadiumWallAttempts = 0,
    stadiumPlacedWalls = {},
    stadiumTriedWallKeys = {},
    stadiumStatus = "Idle",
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

local TELEPORT_TRIGGER_REMOTES = {
    arena_lobby_enter = true,
    arena_lobby_switch = true,
    arena_lobby_leave = true,
    open_arena_portal = true,
    open_magician_rematch = true,
    teleport_back_to_lobby = true,
    request_start_game = true,
    start_lobby = true,
    request_matchmaking = true,
    request_start_infinite_tower_from_game = true,
    open_infinite_tower_portal = true,
    open_portal_level_new = true,
    use_portal = true,
    dungeon_start = true,
    dungeon_enter_room = true,
    dungeon_quit = true,
    set_game_finished_vote = true,
}

local function invokeRemote(remote, ...)
    if not remote then return false, "remote_missing" end
    if TELEPORT_TRIGGER_REMOTES[remote.Name] and type(ENV._AP_PREPARE_TELEPORT) == "function" then
        pcall(ENV._AP_PREPARE_TELEPORT, 15)
    end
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
        LeaveLobby = r("request_leave_lobby"),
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
        -- Heaven's Stadium
        ArenaLobbyEnter = r("arena_lobby_enter"),
        ArenaLobbySwitch = r("arena_lobby_switch"),
        ArenaLobbyLeave = r("arena_lobby_leave"),
        OpenArenaPortal = r("open_arena_portal"),
        ArenaShopCurrent = r("request_current_arena_shop"),
        ArenaShopBuy = r("buy_arena_shop_item"),
        ArenaHeal = r("use_arena_heal"),
        ArenaClaimBoosts = r("claim_arena_boosts"),
        ArenaKeepBoosts = r("keep_arena_boosts"),
        ArenaSavedBoost = r("get_arena_saved_boost"),
        ArenaClaimSavedBoosts = r("claim_arena_saved_boosts"),
        ArenaSurvivalBoard = r("request_arena_survival_board"),
        ArenaSurvivalClaim = r("claim_arena_survival_rewards"),
        ArenaSurvivalLobbies = r("get_survival_lobbies"),
        ArenaCharmEquip = r("arena_charm_equip"),
        ArenaCharmActive = r("use_arena_charm_active"),
        ArenaPlaceWall = r("request_place_arena_wall"),
        ArenaMoveUnit = r("arena_move_unit"),
        OpenMagicianRematch = r("open_magician_rematch"),
        UseItem = r("use_item"),
        UsePortal = r("use_portal"),
        BuyGeneric = r("buy_item_generic"),
        VoteSkipHorde = r("vote_skip_horde"),
        SpawnUnit = r("spawn_unit"),
    }
end

local function loadGameData()
    if state.cachedData and state.cachedData.Loader then return state.cachedData end
    local out = {
        Loader = nil,
        Maps = {},
        Levels = {},
        Defenses = {},
        GameplaySettings = {},
        SwordsmithServiceClient = nil,
        DungeonServiceClient = nil,
        DungeonServiceCore = nil,
        EventTowerServiceCore = nil,
        HeavensArenaCore = nil,
        PlacementCore = nil,
        UnitsData = {},
        Util = nil,
        ArenaShopServiceClient = nil,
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
    out.UnitsData = fetchData("Units") or {}
    out.GameplaySettings = fetchData("GameplaySettings") or {}
    local utilMod = src and src:FindFirstChild("Util")
    if utilMod and utilMod:IsA("ModuleScript") then
        local okU, u = pcall(require, utilMod)
        if okU and type(u) == "table" then out.Util = u end
    end

    if out.Loader then
        if type(out.Loader.load_core_service) == "function" then
            local okD, dsc = pcall(out.Loader.load_core_service, nil, "DungeonServiceCore")
            if okD and type(dsc) == "table" then out.DungeonServiceCore = dsc end
            local okET, etc = pcall(out.Loader.load_core_service, nil, "EventTowerServiceCore")
            if okET and type(etc) == "table" then out.EventTowerServiceCore = etc end
            local okHA, hac = pcall(out.Loader.load_core_service, nil, "HeavensArenaCore")
            if okHA and type(hac) == "table" then out.HeavensArenaCore = hac end
            local okPC, pc = pcall(out.Loader.load_core_service, nil, "PlacementCore")
            if okPC and type(pc) == "table" then out.PlacementCore = pc end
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
            local okAS, asc = pcall(out.Loader.load_client_service, nil, "ArenaShopServiceClient")
            if okAS and type(asc) == "table" then out.ArenaShopServiceClient = asc end
            local okG, gs = pcall(out.Loader.load_client_service, nil, "GUIService")
            if okG and type(gs) == "table" then out.GUIService = gs end
        end
    end
    if out.Loader then state.cachedData = out end
    return out
end

local function getSession()
    if state.cachedSession and type(state.cachedSession) == "table" and state.cachedSession.profile_data and state.cachedSession.inventory then
        return state.cachedSession
    end
    local data = loadGameData()
    for _, svc in ipairs({ data.GUIService, data.LobbyServiceClient, data.DungeonServiceClient, data.SwordsmithServiceClient, data.TravellingMerchantServiceClient }) do
        if type(svc) == "table" and type(svc.session) == "table" and svc.session.profile_data then
            state.cachedSession = svc.session
            if svc.session.inventory then
                return state.cachedSession
            end
        end
    end
    return state.cachedSession
end

function AutoEvents.IsArenaLobby()
    local data = loadGameData()
    return data and data.Loader and data.Loader.IsArenaLobby == true or false
end

function AutoEvents.IsLobby()
    local data = loadGameData()
    if data and data.Loader and data.Loader.IsLobby ~= nil then
        return data.Loader.IsLobby == true
    end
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
    local hac = data and data.HeavensArenaCore
    local pd = sess and sess.profile_data
    local ha = pd and pd._heavens_arena
    local haFloor, haHp, haMaxHp = 1, 100, 100
    local haBest, haSurvKeys, haDailyRem, haSurvUnlocked = 0, 0, 0, false
    if hac and type(hac.read) == "function" then
        local okR, fl, hp, _, mhp = pcall(hac.read, ha)
        if okR then
            haFloor = tonumber(fl) or 1
            haHp = math.ceil(tonumber(hp) or 100)
            haMaxHp = math.ceil(tonumber(mhp) or 100)
        end
        if type(hac.best_cleared) == "function" then
            local okB, b = pcall(hac.best_cleared, ha)
            if okB and type(b) == "number" then haBest = b end
        end
        if type(hac.survival_unlocked) == "function" then
            local okU, u = pcall(hac.survival_unlocked, ha)
            if okU then haSurvUnlocked = (u == true) end
        end
        local srvNow = workspace:GetServerTimeNow()
        if type(hac.survival_keys_left) == "function" then
            local okK, k = pcall(hac.survival_keys_left, ha, srvNow)
            if okK and type(k) == "number" then haSurvKeys = k end
        end
        if type(hac.daily_remnants_left) == "function" then
            local okRem, rem = pcall(hac.daily_remnants_left, ha, srvNow)
            if okRem and type(rem) == "number" then haDailyRem = rem end
        end
    end
    return {
        status = state.status,
        mistyTime = timeStr,
        scarletOre = tonumber(norm.swordsmith_scarlet_ore) or 0,
        dungeonKeys = tonumber(norm.dungeon_key) or 0,
        cursedWombKeys = tonumber(norm.key_jjk_map) or 0,
        dungeonRun = dRun,
        inArenaLobby = AutoEvents.IsArenaLobby(),
        stadiumStatus = state.stadiumStatus,
        stadiumFloor = haFloor,
        stadiumBestCleared = haBest,
        stadiumHp = string.format("%d/%d", haHp, haMaxHp),
        stadiumTickets = tonumber(norm.arena_ticket) or 0,
        stadiumCandies = tonumber((type(pd) == "table" and type(pd.resources) == "table" and pd.resources.HalloweenCandies) or (pd and pd.HalloweenCandies)) or 0,
        stadiumBuckets = tonumber(norm.arena_candy_bucket) or 0,
        stadiumTeacups = tonumber(norm.arena_fortune_teacup) or 0,
        stadiumGums = tonumber(norm.arena_stretchy_band) or 0,
        stadiumPages = tonumber(norm.arena_secret_shard) or 0,
        stadiumSurvivalUnlocked = haSurvUnlocked,
        stadiumSurvivalKeys = haSurvKeys,
        stadiumDailyRemnants = haDailyRem,
    }
end

local DEFAULT_PRIORITY_LIST = {
    "Daily Challenge", "Challenge", "Heaven's Stadium", "Summer Hunt", "Dungeon",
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

    -- Auto Buy Misty Village Shop items (request_buy_village_shop)
    if cfg.AutoBuyVillageShop and not cfg.DryRun and remotes.VillageShop and os.clock() >= (state.nextVShopAt or 0) then
        state.nextVShopAt = os.clock() + 10.0
        local vsUI = data.GUIService and (data.GUIService.village_shop_ui or data.GUIService.VillageShopUI)
        local offers = type(vsUI) == "table" and vsUI.offers or nil
        if type(offers) == "table" then
            local wanted = type(cfg.VillageShopItems) == "table" and cfg.VillageShopItems or {}
            local anyWanted = next(wanted) ~= nil
            for idx, offer in ipairs(offers) do
                if type(offer) == "table" and offer.item_id and not offer.purchased and not offer.bought then
                    local oid = tostring(offer.item_id)
                    if (not anyWanted) or wanted[oid] == true then
                        invokeRemote(remotes.VillageShop, idx, oid)
                        state.status = "Village Shop: Bought " .. oid
                        return
                    end
                end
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
    if tMap[types.SHRINE] then score += (tonumber(cfg.RoomScoreShrine) or 1) end
    if tMap[types.CURSE] then
        local curseVal = tMap[types.CURSE]
        local curseId = type(curseVal) == "table" and curseVal.id or nil
        local curseDef = curseId and data.DungeonServiceCore and data.DungeonServiceCore.ITEMS and data.DungeonServiceCore.ITEMS[curseId]
        local curseName = (type(curseDef) == "table" and curseDef.name) or tostring(curseId or "")
        local customPen = type(cfg.CurseScores) == "table" and (tonumber(cfg.CurseScores[curseName]) or (curseId and tonumber(cfg.CurseScores[curseId]))) or nil
        if customPen then
            score += customPen
        else
            local noList = type(cfg.CursesToAvoid) ~= "table" or next(cfg.CursesToAvoid) == nil
            if cfg.AvoidCurseRooms and (noList or cfg.CursesToAvoid[curseName] or (curseId and cfg.CursesToAvoid[curseId])) then
                score -= 10000
            end
        end
    end
    local mapId = type(c._l) == "table" and c._l.map or nil
    local locName = type(c._l) == "table" and c._l._location_name or nil
    local mapDefName = mapId and data.Maps and data.Maps[mapId] and data.Maps[mapId].name or nil
    local baseName = normalizeMapBaseName(mapDefName or locName or "")
    local mapCustomPen = type(cfg.MapScores) == "table" and (
        (mapId and tonumber(cfg.MapScores[mapId]))
        or (mapDefName and tonumber(cfg.MapScores[mapDefName]))
        or (baseName ~= "" and tonumber(cfg.MapScores[baseName]))
    ) or nil
    if mapCustomPen then
        score += mapCustomPen
    elseif cfg.AvoidMapRooms and type(cfg.MapsToAvoid) == "table" then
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
            local aw = type(ENV) == "table" and type(ENV._AW_ENGINE) == "table" and ENV._AW_ENGINE or nil
            if openHere and not cfg.DryRun then
                if goldChests > 0 then
                    state.status = "Dungeon Open Gold Chest (Room " .. tostring(chestRoom) .. ")"
                    if aw and type(aw.BeginDungeonChestSession) == "function" then
                        pcall(aw.BeginDungeonChestSession, chestRoom)
                    end
                    local okC, resC = invokeRemote(remotes.DungeonOpenChest, true)
                    if okC and aw and type(aw.RecordDungeonChestOpen) == "function" then
                        pcall(aw.RecordDungeonChestOpen, chestRoom, true, resC)
                    end
                    state.nextDungeonAt = os.clock() + 0.8
                    return
                elseif woodChests > 0 then
                    state.status = "Dungeon Open Wood Chest (Room " .. tostring(chestRoom) .. ")"
                    if aw and type(aw.BeginDungeonChestSession) == "function" then
                        pcall(aw.BeginDungeonChestSession, chestRoom)
                    end
                    local okC, resC = invokeRemote(remotes.DungeonOpenChest)
                    if okC and aw and type(aw.RecordDungeonChestOpen) == "function" then
                        pcall(aw.RecordDungeonChestOpen, chestRoom, false, resC)
                    end
                    state.nextDungeonAt = os.clock() + 0.8
                    return
                end
            end
            if aw and type(aw.FlushDungeonChestSession) == "function" then
                local okF, flushed = pcall(aw.FlushDungeonChestSession)
                if okF and flushed == true then
                    state.status = "Dungeon Chest Webhook Sent..."
                    state.nextDungeonAt = os.clock() + 1.4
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
            local accept = false
            if cfg.AcceptShrineOffers then
                accept = true
                local curseFilter = type(cfg.ShrineCursesToAccept) == "table" and next(cfg.ShrineCursesToAccept) ~= nil
                local rewardFilter = type(cfg.ShrineRewardsToAccept) == "table" and next(cfg.ShrineRewardsToAccept) ~= nil
                if curseFilter and curShop.curse then
                    local cid = type(curShop.curse) == "table" and tostring(curShop.curse.id or "") or tostring(curShop.curse)
                    local cDef = cid ~= "" and dsc and dsc.ITEMS and dsc.ITEMS[cid]
                    local cName = (type(cDef) == "table" and cDef.name) or cid
                    if not (cfg.ShrineCursesToAccept[cid] or cfg.ShrineCursesToAccept[cName]) then
                        accept = false
                    end
                end
                if accept and rewardFilter and curShop.reward then
                    local rid = type(curShop.reward) == "table" and tostring(curShop.reward.id or "") or tostring(curShop.reward)
                    local rDef = rid ~= "" and dsc and dsc.ITEMS and dsc.ITEMS[rid]
                    local rName = (type(rDef) == "table" and rDef.name) or rid
                    if not (cfg.ShrineRewardsToAccept[rid] or cfg.ShrineRewardsToAccept[rName]) then
                        accept = false
                    end
                end
            end
            if accept then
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
                        local w = tonumber(cfg.RoomLookaheadWeight) or 0.9
                        score += bestNext * w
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
            local allAvoidedPolicy = tostring(cfg.DungeonAllAvoided or "Pick Least Bad")
            if bestScore <= -4000 and allAvoidedPolicy ~= "Pick Least Bad" then
                state.status = "Dungeon: All 3 doors avoided (" .. allAvoidedPolicy .. ")"
                if allAvoidedPolicy == "Pause And Leave" and not cfg.DryRun then
                    if inLobby then
                        invokeRemote(remotes.DungeonQuit)
                    else
                        invokeRemote(remotes.BackToLobby)
                        state.nextDungeonAt = os.clock() + 5.0
                    end
                end
                return
            end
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

-- ============================================================================
-- HEAVEN'S STADIUM ENGINE (UPD 21.6.0)
-- ============================================================================
local STADIUM_UPGRADE_ORDER = {
    "arena_wall",
    "arena_barricade",
    "arena_mine",
    "arena_air_cannon",
    "arena_gum_cannon",
    "arena_lighthouse",
    "arena_max_health",
}

-- Meta priority score per Stadium Charm (Secret > Mythic > Legendary > Epic > Rare, +0..80 roll quality bonus)
local STADIUM_CHARM_SCORE = {
    arena_scarlet_thread    = 1000, -- Secret: +Phantom Page & Boss Portal chance + Crit/CritDmg
    arena_clockwork_round   = 960,  -- Secret: Active global 6-9s freeze
    arena_thief_bookmark    = 920,  -- Secret: Resurrects Referee/Rookie Hunter ally
    arena_divination_glass  = 900,  -- Secret: +32-48% DMG & +8-12% Range
    arena_black_cat_anklet  = 820,  -- Mythic: up to -24% SPA (max 2)
    arena_soulcatcher_lantern = 780,-- Mythic: 85-125% nuke every 7s
    arena_last_stand_round  = 750,  -- Mythic: Cheat death + 3-5s stun
    arena_overripe_fruit    = 660,  -- Legendary: +32-48% Boss/Elite DMG
    arena_threadstitch_gloves = 620,-- Legendary: +50-75% Wall/Decoy HP
    arena_joker_card        = 560,  -- Epic: Pops 2 Shields + Armored DMG
    arena_floor_badge       = 520,  -- Epic: +20-30% start & wave cash
    arena_gilded_clock_hand = 440,  -- Rare: Heals Player HP on Elite kill
    arena_vip_card          = 400,  -- Rare: -6-10% upgrade cost
}

local function getStadiumContext()
    local data = loadGameData()
    local sess = getSession()
    local pd = sess and sess.profile_data
    local ha = pd and pd._heavens_arena
    local norm = pd and pd.inventory and pd.inventory.normal_items or {}
    local hac = data and data.HeavensArenaCore
    local haCfg = (data and data.GameplaySettings and data.GameplaySettings.HEAVENS_ARENA) or {}
    return data, sess, pd, ha, norm, hac, haCfg
end

local function equipBestStadiumCharms(cfg, remotes)
    if not remotes.ArenaCharmEquip then return false, nil end
    local _, sess, _, ha, _, hac = getStadiumContext()
    if not (sess and sess.inventory and hac and type(hac.owned_charms) == "function" and type(hac.charm_data) == "function") then
        return false, nil
    end
    local okOwned, owned = pcall(hac.owned_charms, sess.inventory)
    if not okOwned or type(owned) ~= "table" or #owned == 0 then return false, nil end

    local scored = {}
    for _, item in ipairs(owned) do
        if type(item) == "table" and type(item.uuid) == "string" then
            local okD, cid, roll = pcall(hac.charm_data, item)
            if okD and type(cid) == "string" then
                local baseScore = STADIUM_CHARM_SCORE[cid] or 300
                local rVal = tonumber(roll) or 0
                table.insert(scored, {
                    uuid = item.uuid,
                    id = cid,
                    score = baseScore + math.floor(rVal * 80 + 0.5),
                    roll = rVal,
                })
            end
        end
    end
    if #scored == 0 then return false, nil end
    table.sort(scored, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.uuid < b.uuid
    end)

    local maxSlots = tonumber(hac.MAX_EQUIPPED) or 3
    local desired = {}
    local usedCounts = {}
    for _, c in ipairs(scored) do
        if #desired >= maxSlots then break end
        local cap = 3
        if type(hac.max_equip) == "function" then
            local okM, mVal = pcall(hac.max_equip, c.id)
            if okM and type(mVal) == "number" and mVal >= 1 then cap = mVal end
        end
        if (usedCounts[c.id] or 0) < cap then
            usedCounts[c.id] = (usedCounts[c.id] or 0) + 1
            table.insert(desired, c)
        end
    end

    local eqMap = {}
    if type(hac.equipped) == "function" then
        local okEq, eq = pcall(hac.equipped, ha, sess.inventory)
        if okEq and type(eq) == "table" then eqMap = eq end
    end

    -- Check which currently equipped UUIDs are already in desired set so we don't shuffle unchanged charms
    local desiredByUuid = {}
    for _, c in ipairs(desired) do desiredByUuid[c.uuid] = c end
    local alreadyEquipped = {}
    for slot = 1, maxSlots do
        local cur = eqMap[slot] or eqMap[tostring(slot)]
        local curUuid = type(cur) == "table" and cur.uuid or (type(cur) == "string" and cur or nil)
        if curUuid and desiredByUuid[curUuid] then
            alreadyEquipped[curUuid] = slot
        end
    end

    -- Equip missing desired charms into any free or non-desired slot (1 per call)
    for _, c in ipairs(desired) do
        if not alreadyEquipped[c.uuid] then
            local targetSlot = nil
            for slot = 1, maxSlots do
                local cur = eqMap[slot] or eqMap[tostring(slot)]
                local curUuid = type(cur) == "table" and cur.uuid or (type(cur) == "string" and cur or nil)
                if not curUuid or not desiredByUuid[curUuid] then
                    targetSlot = slot
                    break
                end
            end
            if targetSlot then
                local okEquip, resEquip = invokeRemote(remotes.ArenaCharmEquip, targetSlot, c.uuid)
                if okEquip and resEquip ~= false then
                    return true, string.format("Equipped Charm #%d: %s (%d%%)", targetSlot, c.id, math.floor(c.roll * 100 + 0.5))
                end
            end
        end
    end
    return false, nil
end

local function countPortalLobbyPlayers(lobbyName)
    local portals = workspace:FindFirstChild("_PORTALS")
    local lobbies = portals and portals:FindFirstChild("Lobbies")
    local mdl = lobbies and lobbies:FindFirstChild(tostring(lobbyName or ""))
    if not mdl then return 1 end
    local pf = mdl:FindFirstChild("Players")
    if pf then
        if pf:IsA("IntValue") or pf:IsA("NumberValue") then
            return math.max(1, tonumber(pf.Value) or 1)
        end
        return math.max(1, #pf:GetChildren())
    end
    local cnt = 0
    for _, ch in ipairs(mdl:GetChildren()) do
        if ch:IsA("ObjectValue") and ch.Value and ch.Value:IsA("Player") then
            cnt += 1
        end
    end
    return math.max(1, cnt)
end

local function computeStadiumPlan(cfg, ha, hac, haCfg)
    local maxFloor = tonumber(haCfg.max_floor) or 200
    local bestCleared = (hac and type(hac.best_cleared) == "function") and (select(2, pcall(hac.best_cleared, ha)) or 0) or 0
    if type(bestCleared) ~= "number" then bestCleared = 0 end
    local fightTop = (hac and type(hac.fight_top) == "function") and (select(2, pcall(hac.fight_top, ha)) or math.max(1, bestCleared)) or math.max(1, bestCleared)
    if type(fightTop) ~= "number" or fightTop < 1 then fightTop = math.max(1, bestCleared) end
    local trainTop = (hac and type(hac.training_top) == "function") and (select(2, pcall(hac.training_top, ha)) or math.max(1, bestCleared)) or math.max(1, bestCleared)
    if type(trainTop) ~= "number" or trainTop < 1 then trainTop = math.max(1, bestCleared) end
    local survUnlocked = (hac and type(hac.survival_unlocked) == "function") and (select(2, pcall(hac.survival_unlocked, ha)) == true) or (bestCleared >= 40)
    local srvNow = workspace:GetServerTimeNow()
    local survKeys = (hac and type(hac.survival_keys_left) == "function") and (select(2, pcall(hac.survival_keys_left, ha, srvNow)) or 0) or 0
    if type(survKeys) ~= "number" then survKeys = 0 end

    local modeCfg = tostring(cfg.StadiumMode or "Smart")
    local targetGoal = math.clamp(tonumber(cfg.StadiumTargetFloor) or 40, 1, maxFloor)
    local farmFl = tonumber(cfg.StadiumFarmFloor) or 0
    local nextClimb = math.min(maxFloor, bestCleared + 1)
    local farmFightFloor = (farmFl > 0) and math.clamp(farmFl, 1, fightTop) or fightTop
    local farmTrainFloor = (farmFl > 0) and math.clamp(farmFl, 1, trainTop) or trainTop

    local survJoinMode = tostring(cfg.StadiumSurvivalJoinMode or "Join Open (Fallback Host)")
    local survCanJoinFree = (survJoinMode == "Join Open (Fallback Host)" or survJoinMode == "Join Open Only (Free)")

    if modeCfg == "Smart" then
        if bestCleared < targetGoal then
            return "climb", nextClimb, string.format("Climb F%d (Goal F%d)", nextClimb, targetGoal), bestCleared, survUnlocked, survKeys
        elseif survUnlocked and (survKeys > 0 or survCanJoinFree) then
            return "survival", nil, string.format("Survival (%d Keys%s)", survKeys, survCanJoinFree and " · Co-op" or ""), bestCleared, survUnlocked, survKeys
        elseif cfg.StadiumClimbAfterSurvival == true and bestCleared < maxFloor then
            return "climb", nextClimb, string.format("Climb F%d/200", nextClimb), bestCleared, survUnlocked, survKeys
        else
            return "fight", farmFightFloor, string.format("Fight F%d", farmFightFloor), bestCleared, survUnlocked, survKeys
        end
    elseif modeCfg == "Climb" then
        if bestCleared >= maxFloor then
            return "fight", farmFightFloor, string.format("F200 Cleared -> Fight F%d", farmFightFloor), bestCleared, survUnlocked, survKeys
        end
        return "climb", nextClimb, string.format("Climb F%d/%d", nextClimb, maxFloor), bestCleared, survUnlocked, survKeys
    elseif modeCfg == "Fight" then
        return "fight", farmFightFloor, string.format("Fight F%d", farmFightFloor), bestCleared, survUnlocked, survKeys
    elseif modeCfg == "Training" then
        return "training", farmTrainFloor, string.format("Training F%d", farmTrainFloor), bestCleared, survUnlocked, survKeys
    elseif modeCfg == "Survival" then
        if survUnlocked and (survKeys > 0 or survCanJoinFree) then
            return "survival", nil, string.format("Survival (%d Keys%s)", survKeys, survCanJoinFree and " · Co-op" or ""), bestCleared, survUnlocked, survKeys
        elseif not survUnlocked then
            return "climb", nextClimb, string.format("Unlock Survival -> Climb F%d/40", nextClimb), bestCleared, survUnlocked, survKeys
        else
            local fb = tostring(cfg.StadiumSurvivalFallback or "Fight")
            if fb == "Climb" and bestCleared < maxFloor then
                return "climb", nextClimb, string.format("0 Keys -> Climb F%d", nextClimb), bestCleared, survUnlocked, survKeys
            elseif fb == "Wait" then
                return nil, nil, "Survival: 0 Keys (Waiting)", bestCleared, survUnlocked, survKeys
            end
            return "fight", farmFightFloor, string.format("0 Keys -> Fight F%d", farmFightFloor), bestCleared, survUnlocked, survKeys
        end
    end
    return "climb", nextClimb, string.format("Climb F%d", nextClimb), bestCleared, survUnlocked, survKeys
end

local function tryBuyOneStadiumShopItem(cfg, remotes)
    if not cfg.AutoStadiumShop or cfg.DryRun then return false, nil end
    if not remotes.ArenaShopBuy then return false, nil end
    local _, _, _, ha, norm, hac = getStadiumContext()
    local tickets = tonumber(norm.arena_ticket) or 0
    if tickets < 500 then return false, nil end

    -- 1. Permanent Defense Upgrades (Lv.2..5) & Max Health (+10 HP)
    if cfg.AutoStadiumBuyUpgrades ~= false and hac and type(hac.available_shop_upgrades) == "function" then
        local okA, avail = pcall(hac.available_shop_upgrades, ha, tickets)
        if okA and type(avail) == "table" and (tonumber(avail.total) or 0) > 0 and type(avail.by_item) == "table" then
            for _, itemId in ipairs(STADIUM_UPGRADE_ORDER) do
                if avail.by_item[itemId] == true then
                    local okB = invokeRemote(remotes.ArenaShopBuy, itemId, "1")
                    if okB then
                        return true, "Stadium Shop: Upgrade " .. itemId
                    end
                end
            end
        end
    end

    -- 2. Restock Texture Gum (500 Tickets, cap 15)
    local ownedGums = tonumber(norm.arena_stretchy_band) or 0
    local wantGums = math.clamp(tonumber(cfg.StadiumKeepGums) or 5, 0, 15)
    if cfg.AutoStadiumBuyGums ~= false and ownedGums < wantGums and tickets >= 500 then
        local okB = invokeRemote(remotes.ArenaShopBuy, "arena_stretchy_band", "1")
        if okB then
            return true, string.format("Stadium Shop: Texture Gum (%d/%d)", ownedGums + 1, wantGums)
        end
    end

    -- 3. Optional Boosts (Fortune Teacup 2500 / Candy Bucket 500)
    local bestCleared = (hac and type(hac.best_cleared) == "function") and (select(2, pcall(hac.best_cleared, ha)) or 0) or 0
    if cfg.AutoStadiumBuyTeacups == true and bestCleared >= 10 and tickets >= 2500 then
        local okB = invokeRemote(remotes.ArenaShopBuy, "arena_fortune_teacup", "1")
        if okB then
            return true, "Stadium Shop: Fortune Teacup"
        end
    end
    if cfg.AutoStadiumBuyBuckets == true and tickets >= 500 then
        local okB = invokeRemote(remotes.ArenaShopBuy, "arena_candy_bucket", "1")
        if okB then
            return true, "Stadium Shop: Candy Bucket"
        end
    end

    return false, nil
end

local function tryHealStadiumHP(cfg, remotes)
    if not cfg.AutoStadiumHeal or cfg.DryRun or not remotes.ArenaHeal then return false end
    local _, _, _, ha, norm, hac = getStadiumContext()
    if not hac or type(hac.read) ~= "function" then return false end
    local ownedGums = tonumber(norm.arena_stretchy_band) or 0
    if ownedGums <= 0 then return false end
    local okR, _, hp, _, maxHp = pcall(hac.read, ha)
    if not okR then return false end
    hp = tonumber(hp) or 0
    maxHp = tonumber(maxHp) or 100
    if maxHp <= 0 or math.ceil(hp) >= maxHp then return false end
    local pct = (hp / maxHp) * 100
    local thresh = math.clamp(tonumber(cfg.StadiumHealBelowPct) or 70, 5, 99)
    if pct <= thresh then
        local okH = invokeRemote(remotes.ArenaHeal)
        if okH then
            state.stadiumStatus = string.format("Healed HP (%d/%d)", math.ceil(hp), math.ceil(maxHp))
            state.status = "Stadium: " .. state.stadiumStatus
            return true
        end
    end
    return false
end

local function parseStadiumRoutePoints()
    local arena = workspace:FindFirstChild("_arena")
    if not arena then return nil, nil end
    local rawBase = arena:GetAttribute("_base_centre")
    local bx, by, bz = tostring(rawBase or ""):match("([%-%d%.]+)%s*,%s*([%-%d%.]+)%s*,%s*([%-%d%.]+)")
    if not (bx and by and bz) then return nil, nil end
    local floorY = tonumber(arena:GetAttribute("_floor_y")) or tonumber(by) or 0
    local basePos = Vector3.new(tonumber(bx), floorY, tonumber(bz))

    local pts = {}
    local routesRaw = arena:GetAttribute("_routes")
    if type(routesRaw) == "string" and #routesRaw > 0 then
        local seen = {}
        for entry in routesRaw:gmatch("[^;]+") do
            local x0, z0, x1, z1 = entry:match("([%-%d%.]+),([%-%d%.]+),([%-%d%.]+),([%-%d%.]+)")
            local nx0, nz0, nx1, nz1 = tonumber(x0), tonumber(z0), tonumber(x1), tonumber(z1)
            if nx0 and nz0 and nx1 and nz1 then
                local mx, mz = (nx0 + nx1) * 0.5, (nz0 + nz1) * 0.5
                local p = Vector3.new(mx, floorY, mz)
                local dBase = (p - basePos).Magnitude
                local k = tostring(math.floor(mx / 8)) .. "," .. tostring(math.floor(mz / 8))
                if not seen[k] then
                    seen[k] = true
                    table.insert(pts, { pos = p, dist = dBase, dir = Vector3.new(nx0 - nx1, 0, nz0 - nz1) })
                end
            end
        end
        table.sort(pts, function(a, b) return a.dist < b.dist end)
    end
    if #pts == 0 then
        local doorsRaw = arena:GetAttribute("_open_doors") or arena:GetAttribute("_horde_spawns")
        for pairStr in tostring(doorsRaw or ""):gmatch("[^;]+") do
            local dx, dz = pairStr:match("([%-%d%.]+)%s*,%s*([%-%d%.]+)")
            if dx and dz then
                local sp = Vector3.new(tonumber(dx), floorY, tonumber(dz))
                local u = (sp - basePos)
                if u.Magnitude > 1 then
                    u = u.Unit
                    for _, d in ipairs({ 24, 38, 54, 70 }) do
                        table.insert(pts, { pos = basePos + u * d, dist = d, dir = u })
                    end
                end
            end
        end
    end
    return basePos, pts, arena
end

local function stepStadiumMainLobby(cfg, remotes)
    local active = (cfg.AutoStadium == true)
    if type(ENV) == "table" then
        ENV._AEV_AUTO_STADIUM = active
    end
    setEventReady("Heaven's Stadium", active)
    if not active then return end
    if cfg.AutoStadiumElevator == false then
        state.stadiumStatus = "In Main Lobby (Elevator OFF)"
        return
    end
    local blocked, higher = isHigherPriorityActive("Heaven's Stadium")
    if blocked then
        state.stadiumStatus = "Yielded to " .. tostring(higher)
        return
    end
    if os.clock() < state.nextStadiumAt then return end
    state.nextStadiumAt = os.clock() + 5.0

    local _, _, _, ha, _, hac, haCfg = getStadiumContext()
    local mode, floor, desc = computeStadiumPlan(cfg, ha, hac, haCfg)
    if not mode then
        state.stadiumStatus = desc
        state.status = "Stadium: " .. desc
        return
    end
    local enterFloor = floor or (tonumber(haCfg.survival_floor) or 40)
    state.stadiumStatus = "Entering Stadium Elevator (F" .. tostring(enterFloor) .. ")..."
    state.status = "Stadium: " .. state.stadiumStatus
    if not cfg.DryRun and remotes.ArenaLobbyEnter then
        invokeRemote(remotes.ArenaLobbyEnter, enterFloor)
    end
end

local function stepStadiumLobby(cfg, remotes)
    local active = (cfg.AutoStadium == true)
    if type(ENV) == "table" then
        ENV._AEV_AUTO_STADIUM = active
    end
    setEventReady("Heaven's Stadium", active)
    if not active then return end

    -- Yield back to Main Lobby if a higher-priority mode (e.g. Daily Challenge reset at 07:00) became ready
    local blocked, higher = isHigherPriorityActive("Heaven's Stadium")
    if blocked then
        state.stadiumStatus = "Yielded to " .. tostring(higher) .. " -> Main Lobby"
        state.status = state.stadiumStatus
        if not cfg.DryRun and remotes.ArenaLobbyLeave and os.clock() >= state.nextStadiumAt then
            state.nextStadiumAt = os.clock() + 5.0
            invokeRemote(remotes.ArenaLobbyLeave, "public")
        end
        return
    end

    local data, _, _, ha, norm, hac, haCfg = getStadiumContext()

    -- 1. Check Saved Survival Boosts once per lobby visit
    if not state.stadiumSavedChecked and remotes.ArenaSavedBoost and remotes.ArenaClaimSavedBoosts and not cfg.DryRun then
        state.stadiumSavedChecked = true
        local okS, resS = invokeRemote(remotes.ArenaSavedBoost)
        if okS and type(resS) == "table" and (tonumber(resS.pay) or 0) > 0 and (tonumber(resS.cap) or 0) >= 1 then
            local cap = math.floor(tonumber(resS.cap) or 1)
            local ownedB = tonumber(norm.arena_candy_bucket) or 0
            local ownedT = tonumber(norm.arena_fortune_teacup) or 0
            local useB = cfg.AutoStadiumUseBuckets and math.min(ownedB, cap, math.max(0, tonumber(cfg.StadiumMaxBuckets) or 12)) or 0
            local useT = cfg.AutoStadiumUseTeacups and math.min(ownedT, cap, math.max(0, tonumber(cfg.StadiumMaxTeacups) or 12)) or 0
            invokeRemote(remotes.ArenaClaimSavedBoosts, useB, useT)
            state.stadiumStatus = string.format("Claimed Saved Boosts (%dB/%dT)", useB, useT)
            state.status = "Stadium: " .. state.stadiumStatus
            return
        end
    end

    -- 2c. Auto Craft Phantom Thief's Portal (12 Phantom Pages -> portal_item__arena_secret)
    if cfg.AutoStadiumCraftPortal and not cfg.DryRun and remotes.UseItem then
        local shards = tonumber(norm.arena_secret_shard) or 0
        if shards >= 12 and os.clock() >= (state.nextStadiumCraftAt or 0) then
            state.nextStadiumCraftAt = os.clock() + 5.0
            invokeRemote(remotes.UseItem, "arena_secret_shard")
            state.stadiumStatus = "Crafted Phantom Thief's Portal!"
            state.status = "Stadium: " .. state.stadiumStatus
            return
        end
    end

    -- 2d. Auto Buy Phantom Star (capsule_halloween3) with Candies
    if cfg.AutoStadiumBuyPhantomStar and not cfg.DryRun and os.clock() >= (state.nextPhantomBuyAt or 0) then
        state.nextPhantomBuyAt = os.clock() + 15.0
        local arenaShop = data and data.ArenaShopServiceClient
        local stock = type(arenaShop) == "table" and arenaShop.shop_items_for_sale or nil
        if type(stock) == "table" and remotes.ArenaShopBuy then
            for slotKey, entry in pairs(stock) do
                local id = type(entry) == "table" and tostring(entry.id or slotKey) or tostring(slotKey)
                if id == "capsule_halloween3" or id:lower():find("phantom", 1, true) then
                    invokeRemote(remotes.ArenaShopBuy, slotKey)
                    state.stadiumStatus = "Bought Phantom Star"
                    state.status = "Stadium: " .. state.stadiumStatus
                    return
                end
            end
        end
    end

    -- 2e. Auto Open & Start Owned Stadium Boss / Secret Portals (Highest Candies/Hour!)
    if (cfg.AutoStadiumBossPortal or cfg.AutoStadiumSecretPortal) and not cfg.DryRun and remotes.UsePortal and os.clock() >= (state.nextStadiumPortalAt or 0) then
        local _, sessP = getStadiumContext()
        local invP = sessP and sessP.inventory and sessP.inventory.inventory_profile_data
        local bossUuid, secretUuid = nil, nil
        if type(invP) == "table" and type(invP.unique_items) == "table" then
            for _, it in ipairs(invP.unique_items) do
                local iid = type(it) == "table" and tostring(it.item_id or "") or ""
                local uid = type(it) == "table" and tostring(it.uuid or "") or ""
                if uid ~= "" then
                    if iid == "portal_item__arena_challenge" and not bossUuid then bossUuid = uid
                    elseif iid == "portal_item__arena_secret" and not secretUuid then secretUuid = uid end
                end
            end
        end
        local wantSecretFirst = tostring(cfg.StadiumPortalOrder or "Phantom Thief's Portal"):lower():find("phantom", 1, true) ~= nil
        local pickUuid, pickName = nil, nil
        if wantSecretFirst then
            if cfg.AutoStadiumSecretPortal and secretUuid then pickUuid, pickName = secretUuid, "Phantom Thief's Portal"
            elseif cfg.AutoStadiumBossPortal and bossUuid then pickUuid, pickName = bossUuid, "Zombified Boss Portal" end
        else
            if cfg.AutoStadiumBossPortal and bossUuid then pickUuid, pickName = bossUuid, "Zombified Boss Portal"
            elseif cfg.AutoStadiumSecretPortal and secretUuid then pickUuid, pickName = secretUuid, "Phantom Thief's Portal" end
        end
        if pickUuid then
            state.nextStadiumPortalAt = os.clock() + 8.0
            local ownedLob = findOwnedPortalLobbyName(data)
            if ownedLob then
                invokeRemote(remotes.StartGame, ownedLob)
                return
            end
            invokeRemote(remotes.UsePortal, pickUuid, { friends_only = true })
            state.stadiumStatus = "Opening " .. pickName
            state.status = "Stadium: " .. state.stadiumStatus
            for _ = 1, 10 do
                task.wait(0.25)
                ownedLob = findOwnedPortalLobbyName(data)
                if ownedLob then break end
            end
            if ownedLob then invokeRemote(remotes.StartGame, ownedLob) end
            return
        end
    end

    -- 2f. Auto Stadium NPC Challenges (Magician / Pink Gunner rematch, 10-min retry cooldown)
    if cfg.AutoStadiumChallenges and not cfg.DryRun and remotes.OpenMagicianRematch and os.clock() >= (state.nextStadiumChalAt or 0) then
        state.nextStadiumChalAt = os.clock() + 600
        local okM = invokeRemote(remotes.OpenMagicianRematch)
        if not okM then
            invokeRemote(remotes.OpenMagicianRematch, "heavens_arena_challenge_gunner")
        end
        state.stadiumStatus = "Started Stadium NPC Challenge"
        state.status = "Stadium: " .. state.stadiumStatus
        return
    end

    -- 2b. Auto Delete low-roll unequipped Stadium Charms
    if cfg.AutoStadiumDeleteCharms and not cfg.DryRun and os.clock() >= (state.nextStadiumCharmDelAt or 0) then
        state.nextStadiumCharmDelAt = os.clock() + 12.0
        local _, sessD = getStadiumContext()
        local invD = sessD and sessD.inventory and sessD.inventory.inventory_profile_data
        local haD = sessD and sessD.profile_data and sessD.profile_data._heavens_arena
        local eqMap = {}
        if type(haD) == "table" and type(haD.equipped_charms) == "table" then
            for _, uid in pairs(haD.equipped_charms) do
                if type(uid) == "string" and uid ~= "" then eqMap[uid] = true end
            end
        end
        local minPct = math.clamp(tonumber(cfg.StadiumKeepCharmRollPct) or 70, 0, 100) / 100
        local delBatch = {}
        if type(invD) == "table" and type(invD.unique_items) == "table" then
            for _, it in ipairs(invD.unique_items) do
                local ac = type(it) == "table" and type(it._unique_item_data) == "table" and it._unique_item_data._arena_charm
                local uid = type(it) == "table" and tostring(it.uuid or "") or ""
                if type(ac) == "table" and uid ~= "" and not eqMap[uid] then
                    local roll = tonumber(ac.r) or 0
                    if roll < minPct then
                        table.insert(delBatch, uid)
                        if #delBatch >= 20 then break end
                    end
                end
            end
        end
        if #delBatch > 0 then
            local ep = ReplicatedStorage:FindFirstChild("endpoints")
            ep = ep and ep:FindFirstChild("client_to_server")
            local delRem = ep and ep:FindFirstChild("delete_unique_items")
            if delRem then
                invokeRemote(delRem, delBatch)
                state.stadiumStatus = "Deleted " .. tostring(#delBatch) .. " Low Charms"
                state.status = "Stadium: " .. state.stadiumStatus
                return
            end
        end
    end

    -- 2. Check Weekly Survival Leaderboard Rewards once per lobby visit
    if cfg.AutoStadiumSurvivalRewards ~= false and not state.stadiumBoardChecked and remotes.ArenaSurvivalBoard and remotes.ArenaSurvivalClaim and not cfg.DryRun then
        state.stadiumBoardChecked = true
        local okB, resB = invokeRemote(remotes.ArenaSurvivalBoard)
        if okB and type(resB) == "table" then
            local settleLeft = (hac and type(hac.seconds_to_settle) == "function")
                and (select(2, pcall(hac.seconds_to_settle, workspace:GetServerTimeNow())) or 1) or 1
            local hasFinal = (type(resB.final) == "table" and #resB.final > 0) or resB.can_claim == true or resB.claimable == true
            if hasFinal and (tonumber(settleLeft) or 0) <= 0 and resB.claimed ~= true then
                invokeRemote(remotes.ArenaSurvivalClaim)
                state.stadiumStatus = "Claimed Weekly Survival Reward"
                state.status = "Stadium: " .. state.stadiumStatus
                return
            end
        end
    end

    -- 3. Auto-Equip Best 3 Stadium Charms (Secret > Mythic > Legendary + Roll%)
    if cfg.AutoStadiumAutoEquipCharms ~= false and not cfg.DryRun and os.clock() >= state.nextStadiumCharmEquipAt then
        state.nextStadiumCharmEquipAt = os.clock() + 3.5
        local eqDone, eqMsg = equipBestStadiumCharms(cfg, remotes)
        if eqDone then
            state.stadiumStatus = eqMsg
            state.status = "Stadium: " .. eqMsg
            return
        end
    end

    -- 4. Auto Stadium Shop (Upgrades -> Texture Gum -> Optional Boosts)
    if os.clock() >= state.nextStadiumShopAt then
        state.nextStadiumShopAt = os.clock() + 1.8
        local bought, msg = tryBuyOneStadiumShopItem(cfg, remotes)
        if bought then
            state.stadiumStatus = msg
            state.status = msg
            return
        end
    end

    -- 5. Auto Heal Player HP before entering next Fight/Climb
    if os.clock() >= state.nextStadiumAt then
        if tryHealStadiumHP(cfg, remotes) then
            state.nextStadiumAt = os.clock() + 1.5
            return
        end
    end

    -- 6. Open / Join Stadium Portal & Start Match
    if os.clock() < state.nextStadiumAt then return end
    state.nextStadiumAt = os.clock() + 3.5

    local mode, floor, desc, bestCleared, survUnlocked, survKeys = computeStadiumPlan(cfg, ha, hac, haCfg)
    if not mode then
        state.stadiumStatus = desc
        state.status = "Stadium: " .. desc
        return
    end

    state.stadiumStatus = "Starting " .. desc
    state.status = "Stadium: " .. desc
    if cfg.DryRun then return end

    local lsc = data and data.LobbyServiceClient
    local curLobby = lsc and type(lsc.current_lobby) == "string" and lsc.current_lobby ~= "" and lsc.current_lobby or nil
    local ownedLobby = findOwnedPortalLobbyName(data)

    -- 6a. Survival Co-op 4P handling (Join Open free lobbies OR Host & Wait for teammates!)
    if mode == "survival" then
        local joinMode = tostring(cfg.StadiumSurvivalJoinMode or "Join Open (Fallback Host)")
        local wantMinPlayers = math.clamp(tonumber(cfg.StadiumSurvivalMinPlayers) or 4, 1, 4)
        local maxWaitSecs = math.clamp(tonumber(cfg.StadiumSurvivalWaitSecs) or 25, 3, 90)

        -- Already sitting in someone else's Survival lobby -> wait for host (leave if AFK > 45s)
        if curLobby and curLobby ~= ownedLobby then
            if state.stadiumJoinedLobbyId ~= curLobby then
                state.stadiumJoinedLobbyId = curLobby
                state.stadiumJoinedLobbyAt = os.clock()
            end
            local waited = os.clock() - (state.stadiumJoinedLobbyAt or os.clock())
            if waited >= 45 and remotes.LeaveLobby then
                invokeRemote(remotes.LeaveLobby, curLobby)
                state.stadiumJoinedLobbyId = nil
                state.stadiumStatus = "Survival host AFK -> left lobby"
            else
                state.stadiumStatus = string.format("In Survival Co-op (%ds)", math.floor(waited))
                state.status = "Stadium: " .. state.stadiumStatus
            end
            return
        end

        -- Already hosting our own Survival lobby -> check Host & Wait or start immediately
        if ownedLobby then
            if joinMode == "Host & Wait Players" or joinMode == "Join Open (Fallback Host)" then
                state.stadiumHostOpenedAt = state.stadiumHostOpenedAt or os.clock()
                local pCount = countPortalLobbyPlayers(ownedLobby)
                local waited = os.clock() - state.stadiumHostOpenedAt
                if pCount < wantMinPlayers and waited < maxWaitSecs then
                    state.stadiumStatus = string.format("Hosting Survival (%d/%d players · %ds)", pCount, wantMinPlayers, math.floor(maxWaitSecs - waited))
                    state.status = "Stadium: " .. state.stadiumStatus
                    return
                end
            end
            state.stadiumHostOpenedAt = nil
            invokeRemote(remotes.StartGame, ownedLobby)
            return
        end

        -- Try joining an open public Survival lobby FIRST (100% FREE, uses 0 Survival Keys!)
        if (joinMode == "Join Open (Fallback Host)" or joinMode == "Join Open Only (Free)") and remotes.ArenaSurvivalLobbies and remotes.JoinLobby then
            local okL, lobbies = invokeRemote(remotes.ArenaSurvivalLobbies)
            if okL and type(lobbies) == "table" then
                local bestLob = nil
                for _, lob in ipairs(lobbies) do
                    if type(lob) == "table" and type(lob.id) == "string" and not lob.kicked then
                        local pCnt = tonumber(lob.players) or 0
                        local pMax = tonumber(lob.max) or 4
                        if pCnt < pMax and (not bestLob or pCnt > (tonumber(bestLob.players) or 0)) then
                            bestLob = lob
                        end
                    end
                end
                if bestLob then
                    local okJ, resJ = invokeRemote(remotes.JoinLobby, bestLob.id)
                    if okJ and resJ then
                        state.stadiumJoinedLobbyId = bestLob.id
                        state.stadiumJoinedLobbyAt = os.clock()
                        state.stadiumStatus = string.format("Joined Survival Co-op (%d/%d)", (tonumber(bestLob.players) or 1) + 1, tonumber(bestLob.max) or 4)
                        state.status = "Stadium: " .. state.stadiumStatus
                        return
                    end
                end
            end
        end

        -- No open Survival lobby available: Host if allowed & we have keys, otherwise fallback!
        if joinMode ~= "Join Open Only (Free)" and survKeys > 0 and os.clock() >= (state.stadiumHostCooldownUntil or 0) and remotes.OpenArenaPortal then
            local okOp, resOp = invokeRemote(remotes.OpenArenaPortal, { difficulty = "Hard", mode = "survival" })
            if okOp and resOp ~= false then
                state.stadiumHostOpenedAt = os.clock()
                for _ = 1, 10 do
                    task.wait(0.25)
                    ownedLobby = findOwnedPortalLobbyName(data)
                    if ownedLobby then break end
                end
                if ownedLobby then
                    if joinMode == "Host Solo" then
                        state.stadiumHostOpenedAt = nil
                        invokeRemote(remotes.StartGame, ownedLobby)
                    else
                        state.stadiumStatus = string.format("Opened Survival Lobby (waiting %ds)", maxWaitSecs)
                        state.status = "Stadium: " .. state.stadiumStatus
                    end
                    return
                end
            end
            -- Portal failed to open (e.g. server says Out of Survival Keys) -> cooldown hosting & fall back cleanly
            state.stadiumHostCooldownUntil = os.clock() + 60.0
        end
        do
            -- Fallback when out of keys / no open lobbies
            local fb = tostring(cfg.StadiumSurvivalFallback or "Fight")
            local maxFloor = tonumber(haCfg.max_floor) or 200
            if cfg.StadiumMode == "Smart" and cfg.StadiumClimbAfterSurvival == true and bestCleared < maxFloor then
                mode, floor = "climb", math.min(maxFloor, bestCleared + 1)
            elseif fb == "Climb" and bestCleared < maxFloor then
                mode, floor = "climb", math.min(maxFloor, bestCleared + 1)
            elseif fb == "Wait" then
                state.stadiumStatus = "Survival: Waiting open lobby / keys..."
                state.status = "Stadium: " .. state.stadiumStatus
                return
            else
                local fightTop = (hac and type(hac.fight_top) == "function") and (select(2, pcall(hac.fight_top, ha)) or math.max(1, bestCleared)) or math.max(1, bestCleared)
                local farmFl = tonumber(cfg.StadiumFarmFloor) or 0
                mode = "fight"
                floor = (farmFl > 0) and math.clamp(farmFl, 1, fightTop) or fightTop
            end
            state.stadiumStatus = string.format("No open Survival -> %s F%d", mode, floor)
            state.status = "Stadium: " .. state.stadiumStatus
        end
    end

    -- 6b. Climb / Fight / Training portal launch
    if ownedLobby then
        invokeRemote(remotes.StartGame, ownedLobby)
        return
    end

    if remotes.OpenArenaPortal then
        invokeRemote(remotes.OpenArenaPortal, { difficulty = "Hard", floor = floor, mode = mode })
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

local function stepStadiumMatch(cfg, remotes)
    local data, sess, _, ha, norm, hac, haCfg = getStadiumContext()
    local ld = data and data.Loader and data.Loader.LevelData
    local inStadium = type(ld) == "table" and (
        (hac and type(hac.is_stadium_level) == "function" and select(2, pcall(hac.is_stadium_level, ld)) == true)
        or ld._heavens_arena_climb == true
        or ld._heavens_arena_floor ~= nil
        or ld._heavens_arena_mode ~= nil
    )
    if type(ENV) == "table" then
        ENV._AEV_AUTO_STADIUM = (cfg.AutoStadium == true)
    end
    if not inStadium or not cfg.AutoStadium then return end

    local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local waveObj = workspace:FindFirstChild("_wave_num")
    local curWave = (waveObj and waveObj:IsA("ValueBase") and tonumber(waveObj.Value)) or 0
    local matchKey = tostring(ld._heavens_arena_mode or "climb") .. ":" .. tostring(ld._heavens_arena_floor or 0)
    local isFin = isMatchFinishedForDungeon()

    if state.stadiumLastMatchKey ~= matchKey or (not isFin and state.stadiumMatchFinAt ~= nil) then
        state.stadiumLastMatchKey = matchKey
        state.stadiumMatchFinAt = nil
        state.stadiumMatchBoostSent = false
        state.stadiumReplayTries = 0
        state.stadiumDefAttempts = {}
        state.stadiumUsedSpots = {}
        state.stadiumWallAttempts = 0
        state.stadiumPlacedWalls = {}
        state.stadiumTriedWallKeys = {}
        state.stadiumSavedChecked = false
        state.stadiumBoardChecked = false
    end

    local now = os.clock()

    -- A. Auto Skip Horde ("Send Next Horde?")
    if cfg.AutoStadiumSkipHorde ~= false and not cfg.DryRun and remotes.VoteSkipHorde and now >= state.nextStadiumHordeAt then
        local hordeGui = pgui and pgui:FindFirstChild("_HordeVote")
        if hordeGui and hordeGui.Enabled then
            state.nextStadiumHordeAt = now + 2.0
            invokeRemote(remotes.VoteSkipHorde)
        end
    end

    -- B. Active Match Utilities (Active Charms + Stadium Defenses)
    if not isFin then
        -- B1. Auto Use Active Stadium Charms (e.g. Clockwork Round freeze when >= StadiumCharmMinEnemies alive)
        if cfg.AutoStadiumCharms ~= false and not cfg.DryRun and remotes.ArenaCharmActive and curWave >= 1 and now >= state.nextStadiumCharmAt then
            state.nextStadiumCharmAt = now + 2.2
            local enemyCount = 0
            local unitsFolder = workspace:FindFirstChild("_UNITS")
            if unitsFolder then
                for _, u in ipairs(unitsFolder:GetChildren()) do
                    local st = u:FindFirstChild("_stats")
                    local plr = st and (st:FindFirstChild("player") or st:FindFirstChild("owner"))
                    if not (plr and plr.Value) then enemyCount += 1 end
                end
            end
            local minEnemies = math.max(1, math.floor(tonumber(cfg.StadiumCharmMinEnemies) or 8))
            if enemyCount >= minEnemies then
                local readyMap = (data.GUIService and type(data.GUIService._arena_charm_ready) == "table") and data.GUIService._arena_charm_ready or {}
                local srvNow = workspace:GetServerTimeNow()
                local charmsGui = pgui and pgui:FindFirstChild("ArenaCharms")
                if charmsGui then
                    for _, desc in ipairs(charmsGui:GetDescendants()) do
                        local actId = desc:GetAttribute("_active_id")
                        if type(actId) == "string" and actId ~= "" then
                            local readyAt = tonumber(readyMap[actId]) or 0
                            if srvNow >= readyAt then
                                invokeRemote(remotes.ArenaCharmActive, actId)
                                state.stadiumStatus = "Used Charm: " .. actId
                                break
                            end
                        end
                    end
                end
            end
        end

        -- B2. Auto Place Unlocked Stadium Defenses along real _routes (using exact 4-stud grid_snap + decoy_spot_ok + raycast)
        if cfg.AutoStadiumDefenses ~= false and not cfg.DryRun and remotes.SpawnUnit and now >= state.nextStadiumDefenseAt then
            state.nextStadiumDefenseAt = now + 2.5
            local dp = data.GUIService and data.GUIService.defenses_panel_ui
            local pc = data.PlacementCore
            local utilMod = data.Util
            if dp and type(dp.slot_frames) == "table" then
                local basePos, routePts, arena = parseStadiumRoutePoints()
                if basePos and routePts and #routePts > 0 then
                    local floorY = tonumber(arena and arena:GetAttribute("_floor_y")) or basePos.Y
                    local decoyGap = (tonumber(arena:GetAttribute("_decoy_base_gap")) or 15.5) + 1.0
                    local defGap = (tonumber(arena:GetAttribute("_defense_base_gap")) or 7.5) + 1.0
                    for _, slotObj in pairs(dp.slot_frames) do
                        local sd = type(slotObj) == "table" and slotObj.d or nil
                        if type(sd) == "table" and (sd.arena_stock == true or sd.permanent_arena == true)
                            and sd.arena_locked ~= true and type(sd.unit_uuid) == "string" and sd.unit_uuid ~= "" then
                            local itemId = tostring(sd.item_id or "")
                            local used = tonumber(sd.item_used) or 0
                            local cap = tonumber(sd.item_cap) or 1
                            local att = state.stadiumDefAttempts[itemId] or 0
                            if used < cap and att < (cap * 6 + 6) then
                                local unitDef = (data.UnitsData and data.UnitsData[itemId]) or (data.Defenses and data.Defenses[itemId])
                                local gridSnap = (type(unitDef) == "table" and tonumber(unitDef._grid_snap)) or 4
                                local isNonDecoy = (itemId ~= "arena_barricade")
                                local minGap = isNonDecoy and defGap or decoyGap
                                local placedCF = nil

                                -- Try candidate points along _routes (with small lateral shifts if needed)
                                local startIdx = (att * 3) % math.max(1, #routePts)
                                local latOffsets = { Vector3.zero, Vector3.new(4, 0, 0), Vector3.new(-4, 0, 0), Vector3.new(0, 0, 4), Vector3.new(0, 0, -4) }
                                for step = 0, math.min(#routePts - 1, 24) do
                                    local cand = routePts[((startIdx + step) % #routePts) + 1]
                                    if cand and cand.dist >= minGap and cand.dist <= 90 then
                                        for _, lat in ipairs(latOffsets) do
                                            local rawP = cand.pos + lat
                                            local snapped = (pc and type(pc.grid_snap) == "function")
                                                and select(2, pcall(pc.grid_snap, rawP, gridSnap))
                                                or Vector3.new(math.floor(rawP.X / gridSnap + 0.5) * gridSnap, floorY, math.floor(rawP.Z / gridSnap + 0.5) * gridSnap)
                                            if typeof(snapped) == "Vector3" then
                                                local spotKey = tostring(math.floor(snapped.X)) .. "," .. tostring(math.floor(snapped.Z))
                                                state.stadiumUsedSpots = state.stadiumUsedSpots or {}
                                                if not state.stadiumUsedSpots[spotKey] then
                                                    local spotOk = true
                                                    if pc and type(pc.decoy_spot_ok) == "function" then
                                                        local okD, dRes = pcall(pc.decoy_spot_ok, snapped, gridSnap, isNonDecoy)
                                                        if okD and dRes == false then spotOk = false end
                                                    end
                                                    if spotOk then
                                                        local hit = (pc and type(pc.raycast) == "function")
                                                            and select(2, pcall(pc.raycast, Vector3.new(snapped.X, floorY + 40, snapped.Z), Vector3.new(0, -100, 0)))
                                                            or nil
                                                        local validHit = true
                                                        if hit and pc and type(pc.is_valid_raycast_hit) == "function" and unitDef then
                                                            local okV, vRes = pcall(pc.is_valid_raycast_hit, hit.Instance, unitDef)
                                                            if okV and vRes == false then validHit = false end
                                                        end
                                                        if validHit then
                                                            local gp = hit and Vector3.new(snapped.X, hit.Position.Y, snapped.Z) or Vector3.new(snapped.X, floorY, snapped.Z)
                                                            local arenaSpotOk = true
                                                            if pc and type(pc.arena_spot_ok) == "function" then
                                                                local okA, aRes = pcall(pc.arena_spot_ok, gp)
                                                                if okA and aRes == false then arenaSpotOk = false end
                                                            end
                                                            if arenaSpotOk then
                                                                -- Verify no existing unit or defense in _UNITS overlaps this snapped grid cell!
                                                                local spotClear = true
                                                                local ufCheck = workspace:FindFirstChild("_UNITS")
                                                                if ufCheck then
                                                                    for _, exU in ipairs(ufCheck:GetChildren()) do
                                                                        local exSt = exU:FindFirstChild("_stats")
                                                                        local exPlr = exSt and (exSt:FindFirstChild("player") or exSt:FindFirstChild("owner"))
                                                                        if exPlr and exPlr.Value then
                                                                            local exHb = exU:FindFirstChild("_hitbox")
                                                                            if exHb and exHb:IsA("BasePart") then
                                                                                local okEx, exP = pcall(function() return exU:GetPivot().Position end)
                                                                                if okEx and typeof(exP) == "Vector3" and math.abs(exP.Y - gp.Y) < 4.5 then
                                                                                    local minD = math.max(2.3, exHb.Size.Z * 0.5 + 0.4)
                                                                                    local dx, dz = exP.X - gp.X, exP.Z - gp.Z
                                                                                    if (dx * dx + dz * dz) < (minD * minD) then
                                                                                        spotClear = false
                                                                                        break
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                                if spotClear then
                                                                    local lookDir = (cand.dir and cand.dir.Magnitude > 0.05) and cand.dir.Unit or (gp - basePos).Unit
                                                                    lookDir = Vector3.new(lookDir.X, 0, lookDir.Z)
                                                                    if lookDir.Magnitude < 0.01 then lookDir = Vector3.new(0, 0, -1) else lookDir = lookDir.Unit end
                                                                    placedCF = (utilMod and type(utilMod.CFramePLV) == "function")
                                                                        and utilMod.CFramePLV(gp, lookDir)
                                                                        or CFrame.lookAt(gp, gp + lookDir)
                                                                    state.stadiumUsedSpots[spotKey] = true
                                                                    break
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                    if placedCF then break end
                                end

                                state.stadiumDefAttempts[itemId] = att + 1
                                if placedCF then
                                    local okSp, rSp = invokeRemote(remotes.SpawnUnit, sd.unit_uuid, placedCF)
                                    if okSp and rSp then
                                        state.stadiumStatus = string.format("Placed %s (%d/%d)", itemId, used + 1, cap)
                                    end
                                    break
                                end
                            end
                        end
                    end
                end
            end
        end

        -- B3. Auto Place & Repair Free Arena Walls along zombie _routes (funnel/stall zombies)
        if cfg.AutoStadiumWalls ~= false and not cfg.DryRun and remotes.ArenaPlaceWall and now >= state.nextStadiumWallAt then
            state.nextStadiumWallAt = now + 2.8
            local dp = data.GUIService and data.GUIService.defenses_panel_ui
            local pc = data.PlacementCore
            if dp and type(dp.slot_frames) == "table" and pc and type(pc.arena_wall_snap) == "function" and type(pc.arena_wall_spot_ok) == "function" then
                local wallSd = nil
                for _, slotObj in pairs(dp.slot_frames) do
                    local sd = type(slotObj) == "table" and slotObj.d or nil
                    if type(sd) == "table" and (sd.free_wall == true or sd.item_id == "arena_wall") then
                        wallSd = sd
                        break
                    end
                end
                if wallSd then
                    local wallUsed = tonumber(wallSd.wall_used) or 0
                    local wallCap = tonumber(wallSd.wall_cap) or tonumber(wallSd.count) or 4
                    local wallLeft = math.max(0, wallCap - wallUsed)

                    -- First: repair any damaged wall we already placed
                    local repaired = false
                    if wallLeft > 0 and type(pc.arena_wall_repair_target) == "function" then
                        for _, pw in ipairs(state.stadiumPlacedWalls) do
                            local okRep, repTgt = pcall(pc.arena_wall_repair_target, pw.along, pw.gx, pw.gz)
                            if okRep and repTgt ~= nil then
                                local okW, rW = invokeRemote(remotes.ArenaPlaceWall, pw.along, pw.gx, pw.gz)
                                if okW and rW then
                                    state.stadiumStatus = "Repaired Arena Wall"
                                    repaired = true
                                    break
                                end
                            end
                        end
                    end

                    -- Second: place remaining free walls perpendicular to the active zombie route!
                    if not repaired and wallLeft > 0 and (state.stadiumWallAttempts or 0) < (wallCap * 6 + 8) then
                        local basePos, routePts = parseStadiumRoutePoints()
                        if basePos and routePts and #routePts > 0 then
                            local startIdx = ((state.stadiumWallAttempts or 0) * 3) % math.max(1, #routePts)
                            for step = 0, math.min(#routePts - 1, 24) do
                                local cand = routePts[((startIdx + step) % #routePts) + 1]
                                if cand and cand.dist >= 20 and cand.dist <= 75 then
                                    -- Orient wall perpendicular to zombie movement so it blocks & funnels them!
                                    local dir = (cand.dir and cand.dir.Magnitude > 0.05) and cand.dir.Unit or (cand.pos - basePos).Unit
                                    local pref1 = (math.abs(dir.X) >= math.abs(dir.Z)) and "z" or "x"
                                    local pref2 = (pref1 == "z") and "x" or "z"
                                    local placed = false
                                    for _, pref in ipairs({ pref1, pref2 }) do
                                        local okSnap, along, gx, gz = pcall(pc.arena_wall_snap, cand.pos, pref)
                                        if okSnap and along and gx ~= nil and gz ~= nil then
                                            local wKey = tostring(along) .. ":" .. tostring(gx) .. ":" .. tostring(gz)
                                            if not state.stadiumTriedWallKeys[wKey] then
                                                local okSpot, spotGood = pcall(pc.arena_wall_spot_ok, along, gx, gz)
                                                if okSpot and spotGood == true then
                                                    state.stadiumTriedWallKeys[wKey] = true
                                                    state.stadiumWallAttempts = (state.stadiumWallAttempts or 0) + 1
                                                    local okW, rW = invokeRemote(remotes.ArenaPlaceWall, along, gx, gz)
                                                    if okW and rW then
                                                        table.insert(state.stadiumPlacedWalls, { along = along, gx = gx, gz = gz })
                                                        state.stadiumStatus = string.format("Placed Arena Wall (%d/%d)", wallUsed + 1, wallCap)
                                                    end
                                                    placed = true
                                                    break
                                                end
                                            end
                                        end
                                    end
                                    if placed then break end
                                end
                            end
                        end
                    end
                end
            end
        end

        -- B4. Auto Move Units (arena_move_unit) toward active zombie clusters when units are idle/out of range
        if cfg.AutoStadiumMoveUnits and not cfg.DryRun and remotes.ArenaMoveUnit and curWave >= 1 and now >= (state.nextStadiumMoveAt or 0) then
            state.nextStadiumMoveAt = now + 5.0
            local movesLeft = tonumber(LocalPlayer:GetAttribute("_arena_moves"))
            if movesLeft ~= nil and movesLeft <= 0 then
                -- 0 move charges remaining -> skip cleanly
            else
                local CollectionService_AE = game:GetService("CollectionService")
                local arenaMoveCore = data and data.Loader and type(data.Loader.load_core_service) == "function"
                    and select(2, pcall(data.Loader.load_core_service, nil, "ArenaMoveCore")) or nil
                local unitsFolder = workspace:FindFirstChild("_UNITS")
                local enemies, myDps, allPlayerPositions = {}, {}, {}
                if unitsFolder then
                    for _, u in ipairs(unitsFolder:GetChildren()) do
                        local st = u:FindFirstChild("_stats")
                        local plr = st and (st:FindFirstChild("player") or st:FindFirstChild("owner"))
                        local okP, piv = pcall(function() return u:GetPivot().Position end)
                        if okP and typeof(piv) == "Vector3" then
                            if not (plr and plr.Value) then
                                table.insert(enemies, piv)
                            else
                                table.insert(allPlayerPositions, { model = u, pos = piv })
                                if (plr.Value == LocalPlayer or tostring(plr.Value) == LocalPlayer.Name)
                                    and not u:GetAttribute("_arena_move_queued")
                                    and u:GetAttribute("_defense_level") == nil
                                    and not CollectionService_AE:HasTag(u, "minion_units")
                                    and not CollectionService_AE:HasTag(u, "dying_units") then
                                    local canMove = true
                                    if type(arenaMoveCore) == "table" and type(arenaMoveCore.can_move_unit) == "function" then
                                        local okCM, cmRes = pcall(arenaMoveCore.can_move_unit, u, LocalPlayer)
                                        if okCM then canMove = (cmRes == true) end
                                    end
                                    if canMove then
                                        local idObj = st and st:FindFirstChild("id")
                                        local uid = idObj and tostring(idObj.Value or ""):lower() or ""
                                        local isFarm = uid:find("bulma", 1, true) or uid:find("speedwagon", 1, true) or uid:find("takoda", 1, true)
                                        local rngObj = st and st:FindFirstChild("range")
                                        local rng = (rngObj and rngObj:IsA("ValueBase") and tonumber(rngObj.Value)) or 22
                                        local unitDef = data and data.UnitsData and data.UnitsData[uid] or nil
                                        if not isFarm then
                                            table.insert(myDps, { model = u, pos = piv, range = rng, def = unitDef })
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                local minEn = math.max(1, math.floor(tonumber(cfg.StadiumMoveMinEnemies) or 3))
                if #enemies >= minEn and #myDps > 0 then
                    local cx, cy, cz = 0, 0, 0
                    for _, ep in ipairs(enemies) do cx += ep.X; cy += ep.Y; cz += ep.Z end
                    local centroid = Vector3.new(cx / #enemies, cy / #enemies, cz / #enemies)
                    local pc = data and data.PlacementCore
                    local utilMod = data and data.Util
                    state.stadiumMoveFailUntil = state.stadiumMoveFailUntil or setmetatable({}, { __mode = "k" })
                    for _, d in ipairs(myDps) do
                        if (state.stadiumMoveFailUntil[d.model] or 0) > now then continue end
                        local inRange = false
                        for _, ep in ipairs(enemies) do
                            if (Vector3.new(ep.X - d.pos.X, 0, ep.Z - d.pos.Z)).Magnitude <= (d.range + 2) then
                                inRange = true
                                break
                            end
                        end
                        if not inRange then
                            local dir = Vector3.new(centroid.X - d.pos.X, 0, centroid.Z - d.pos.Z)
                            if dir.Magnitude > 8 then
                                local baseTarget = centroid - dir.Unit * math.min(10, d.range * 0.55)
                                local offsets = {
                                    Vector3.zero,
                                    Vector3.new(3, 0, 0), Vector3.new(-3, 0, 0), Vector3.new(0, 0, 3), Vector3.new(0, 0, -3),
                                    Vector3.new(5, 0, 5), Vector3.new(-5, 0, 5), Vector3.new(5, 0, -5), Vector3.new(-5, 0, -5),
                                }
                                local chosenCF = nil
                                for _, off in ipairs(offsets) do
                                    local candPos = baseTarget + off
                                    local hit = (pc and type(pc.raycast) == "function")
                                        and select(2, pcall(pc.raycast, Vector3.new(candPos.X, d.pos.Y + 40, candPos.Z), Vector3.new(0, -100, 0))) or nil
                                    if hit and hit.Instance then
                                        local gp = Vector3.new(candPos.X, hit.Position.Y, candPos.Z)
                                        local okHit = true
                                        if d.def and pc and type(pc.is_valid_raycast_hit) == "function" then
                                            local okV, vRes = pcall(pc.is_valid_raycast_hit, hit.Instance, d.def)
                                            if okV and vRes == false then okHit = false end
                                        end
                                        if okHit and pc and type(pc.arena_spot_ok) == "function" then
                                            local okA, aRes = pcall(pc.arena_spot_ok, gp)
                                            if okA and aRes == false then okHit = false end
                                        end
                                        if okHit then
                                            local clear = true
                                            for _, op in ipairs(allPlayerPositions) do
                                                if op.model ~= d.model and math.abs(op.pos.Y - gp.Y) < 4.5 then
                                                    local dx, dz = op.pos.X - gp.X, op.pos.Z - gp.Z
                                                    if (dx * dx + dz * dz) < (2.5 * 2.5) then
                                                        clear = false
                                                        break
                                                    end
                                                end
                                            end
                                            if clear then
                                                local lookDir = Vector3.new(centroid.X - gp.X, 0, centroid.Z - gp.Z)
                                                lookDir = lookDir.Magnitude > 0.05 and lookDir.Unit or Vector3.new(0, 0, -1)
                                                chosenCF = (utilMod and type(utilMod.CFramePLV) == "function")
                                                    and utilMod.CFramePLV(gp, lookDir)
                                                    or CFrame.lookAt(gp, gp + lookDir)
                                                break
                                            end
                                        end
                                    end
                                end
                                if chosenCF then
                                    local okM, resM = invokeRemote(remotes.ArenaMoveUnit, d.model, chosenCF)
                                    if okM and resM ~= false and resM ~= nil then
                                        state.stadiumStatus = "Moved Unit -> Zombies (" .. tostring(#enemies) .. ")"
                                        break
                                    else
                                        -- Out of moves (0/5) or rejected -> back off this unit for 20s so we never spam errors!
                                        state.stadiumMoveFailUntil[d.model] = now + 20.0
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        state.stadiumStatus = string.format("%s F%s · W%d",
            tostring(hac and hac.mode_name and hac.mode_name(ld._heavens_arena_mode) or (ld._heavens_arena_mode or "Climb")),
            tostring(ld._heavens_arena_floor or "?"),
            curWave)
        return
    end

    -- C. Post-Match Handling (Boosts -> In-Match Shop Upgrades -> Heal -> Next Floor / Replay / Lobby)
    if not cfg.AutoStadium then return end

    if not state.stadiumMatchFinAt then
        state.stadiumMatchFinAt = now
    end
    if (now - state.stadiumMatchFinAt) < 1.6 then
        state.stadiumStatus = "Match finished · Waiting rewards..."
        state.status = "Stadium: " .. state.stadiumStatus
        return
    end

    -- Wait briefly for AutoWebhook if enabled
    if type(ENV) == "table" and ENV._AW_ENABLED == true and ENV._AW_SENT_THIS_MATCH ~= true and (now - state.stadiumMatchFinAt) < 4.5 then
        state.stadiumStatus = "Waiting webhook..."
        return
    end

    -- C1. Auto Claim Post-Match Boosts (respecting Min Fight Floor & Min Survival Wave so Buckets/Teacups are NEVER wasted on low floors!)
    local resUI = data.GUIService and data.GUIService.results_ui
    if not state.stadiumMatchBoostSent and not cfg.DryRun and remotes.ArenaClaimBoosts then
        if resUI and type(resUI._boosts) == "table" and not resUI._boosts.sent then
            local maxB = tonumber(haCfg.max_boosts) or 12
            local ownedB = tonumber(norm.arena_candy_bucket) or 0
            local ownedT = tonumber(norm.arena_fortune_teacup) or 0
            local curModeB = tostring(ld._heavens_arena_mode or "climb")
            local curFloorB = tonumber(ld._heavens_arena_floor) or 1
            local minFloorB = math.max(0, tonumber(cfg.StadiumBoostMinFloor) or 100)
            local minWaveB = math.max(0, tonumber(cfg.StadiumBoostMinWave) or 30)
            local boostWorthIt = (curModeB == "survival" and curWave >= minWaveB)
                or (curModeB == "fight" and curFloorB >= minFloorB)
            local useB = (boostWorthIt and cfg.AutoStadiumUseBuckets) and math.min(ownedB, maxB, math.max(0, tonumber(cfg.StadiumMaxBuckets) or 12)) or 0
            local useT = (boostWorthIt and cfg.AutoStadiumUseTeacups) and math.min(ownedT, maxB, math.max(0, tonumber(cfg.StadiumMaxTeacups) or 12)) or 0
            resUI._boosts.sent = true
            state.stadiumMatchBoostSent = true
            invokeRemote(remotes.ArenaClaimBoosts, useB, useT)
            state.stadiumStatus = boostWorthIt
                and string.format("Boosts used (%dB/%dT)", useB, useT)
                or string.format("Saved Boosts (F%d/W%d < min)", curFloorB, curWave)
            state.status = "Stadium: " .. state.stadiumStatus
            state.nextStadiumAt = now + 1.0
            return
        elseif (now - state.stadiumMatchFinAt) >= 3.0 then
            state.stadiumMatchBoostSent = true
        end
    end

    if now < state.nextStadiumAt then return end

    -- C2. Buy newly unlocked Stadium Shop Upgrades right in-server before advancing floor!
    if cfg.AutoStadiumShop and not cfg.DryRun then
        local bought, msg = tryBuyOneStadiumShopItem(cfg, remotes)
        if bought then
            state.stadiumStatus = msg
            state.status = msg
            state.nextStadiumAt = now + 1.0
            return
        end
    end

    -- C3. Auto Heal between floors via Texture Gum before Next Floor
    if tryHealStadiumHP(cfg, remotes) then
        state.nextStadiumAt = now + 1.0
        return
    end

    -- C4. Decide Next Floor / Replay vs Return to Lobby
    state.nextStadiumAt = now + 3.0
    local isVictory = (resUI and type(resUI.settings) == "table" and resUI.settings.victory == true) or false
    if not isVictory and pgui then
        local rg = pgui:FindFirstChild("ResultsUI")
        if rg then
            for _, d in ipairs(rg:GetDescendants()) do
                if d:IsA("TextLabel") and d.Visible then
                    local low = string.lower(tostring(d.Text or ""))
                    if low:find("victory", 1, true) or low:find("cleared", 1, true) then
                        isVictory = true
                        break
                    end
                end
            end
        end
    end

    local nextFl, nextMode = nil, nil
    if hac and type(hac.replay_floor) == "function" then
        local okRF, rf, rm = pcall(hac.replay_floor, ld, isVictory)
        if okRF then nextFl, nextMode = rf, rm end
    end

    -- Check if Smart mode wants to switch mode (e.g., just hit Floor 40 -> switch to Survival, or out of Survival keys -> return to Lobby)
    local desiredMode, _, _, _, _, survKeysNow = computeStadiumPlan(cfg, ha, hac, haCfg)
    local curMode = tostring(ld._heavens_arena_mode or "climb")
    local shouldSwitchMode = (desiredMode ~= nil and desiredMode ~= curMode)
        and not (curMode == "climb" and desiredMode == "climb")

    -- CRITICAL: Survival replay requires the host to have Survival Keys!
    -- If we are host (or solo) with 0 Survival Keys, NEVER spam replay -> return to Stadium Lobby to join free 4P Survival or fallback to Fight/Climb!
    local outOfSurvivalKeys = false
    if curMode == "survival" then
        local ownerUid = tonumber(ld._owner_player_nonportal_userid)
        local myUid = LocalPlayer and LocalPlayer.UserId or 0
        local isSurvivalHost = (ownerUid ~= nil and ownerUid == myUid) or (tonumber(ld._number_of_lobby_players) or 1) <= 1
        local joinMode = tostring(cfg.StadiumSurvivalJoinMode or "Join Open (Fallback Host)")
        if (isSurvivalHost and (tonumber(survKeysNow) or 0) <= 0)
            or (isSurvivalHost and joinMode == "Join Open Only (Free)") then
            outOfSurvivalKeys = true
        end
    end

    -- Safety cap: if 3 replay votes didn't restart (e.g. Co-op host out of keys or left), return to Lobby cleanly!
    local replayStuck = (state.stadiumReplayTries or 0) >= 3

    if cfg.AutoStadiumNextFloor ~= false and nextFl ~= nil and not shouldSwitchMode and not outOfSurvivalKeys and not replayStuck then
        state.stadiumReplayTries = (state.stadiumReplayTries or 0) + 1
        state.stadiumStatus = (curMode == "climb")
            and string.format("Next Floor (F%d -> F%d)", tonumber(ld._heavens_arena_floor) or 1, tonumber(nextFl) or 2)
            or string.format("Replay %s F%s", tostring(nextMode or curMode), tostring(nextFl))
        state.status = "Stadium: " .. state.stadiumStatus
        if not cfg.DryRun then
            invokeRemote(remotes.VoteFinished, "replay")
        end
    else
        state.stadiumStatus = outOfSurvivalKeys
            and "0 Survival Keys -> Stadium Lobby"
            or (replayStuck and "Replay unavailable -> Lobby"
            or (shouldSwitchMode and ("Switch -> " .. tostring(desiredMode) .. " (Lobby)")
            or (isVictory and "Cleared -> Lobby" or "Defeat -> Lobby")))
        state.status = "Stadium: " .. state.stadiumStatus
        if not cfg.DryRun then
            invokeRemote(remotes.BackToLobby)
            state.nextStadiumAt = now + 5.0
        end
    end
end

function AutoEvents.EnterStadiumLobby(targetFloor)
    local remotes = getRemotes()
    local _, _, _, ha, _, hac, haCfg = getStadiumContext()
    local fl = tonumber(targetFloor)
    if not fl or fl < 1 then
        local best = (hac and type(hac.best_cleared) == "function") and (select(2, pcall(hac.best_cleared, ha)) or 0) or 0
        fl = math.clamp((tonumber(best) or 0) + 1, 1, tonumber(haCfg.max_floor) or 200)
    end
    local rem = AutoEvents.IsArenaLobby() and remotes.ArenaLobbySwitch or remotes.ArenaLobbyEnter
    return invokeRemote(rem, fl)
end

function AutoEvents.LeaveStadiumLobby()
    local remotes = getRemotes()
    if AutoEvents.IsArenaLobby() and remotes.ArenaLobbyLeave then
        return invokeRemote(remotes.ArenaLobbyLeave, "public")
    end
    return false, "not_in_arena_lobby"
end

function AutoEvents.HealStadiumNow()
    local remotes = getRemotes()
    return invokeRemote(remotes.ArenaHeal)
end

function AutoEvents.BuyStadiumShopNow(userCfg)
    local cfg = userCfg and mergeConfig(userCfg) or state.cfg or DEFAULT_CONFIG
    local remotes = getRemotes()
    local tempCfg = deepCopy(cfg)
    tempCfg.AutoStadiumShop = true
    tempCfg.DryRun = false
    return tryBuyOneStadiumShopItem(tempCfg, remotes)
end

function AutoEvents.EquipBestCharmsNow()
    local cfg = state.cfg or DEFAULT_CONFIG
    local remotes = getRemotes()
    return equipBestStadiumCharms(cfg, remotes)
end

function AutoEvents.Step(userCfg)
    local cfg = userCfg and mergeConfig(userCfg) or state.cfg or DEFAULT_CONFIG
    local remotes = getRemotes()
    if AutoEvents.IsArenaLobby() then
        for _, lbl in ipairs({ "Event Tower", "Misty Village", "Dungeon", "Cursed Womb" }) do
            setEventReady(lbl, false)
        end
        if ENV._AMISC_QUESTS_PENDING == true then
            state.status = "Waiting for Quests & Rewards"
            return
        end
        stepStadiumLobby(cfg, remotes)
    elseif AutoEvents.IsLobby() then
        if ENV._AMISC_QUESTS_PENDING == true then
            state.status = "Waiting for Quests & Rewards"
            return
        end
        stepStadiumMainLobby(cfg, remotes)
        stepMistyLobby(cfg, remotes)
        stepDungeon(cfg, remotes)
        stepCursedWomb(cfg, remotes)
    else
        for _, lbl in ipairs({ "Heaven's Stadium", "Event Tower", "Misty Village", "Dungeon", "Cursed Womb" }) do
            setEventReady(lbl, false)
        end
        stepStadiumMatch(cfg, remotes)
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
        ENV._AEV_AUTO_STADIUM = false
    end
    for _, lbl in ipairs({ "Heaven's Stadium", "Event Tower", "Misty Village", "Dungeon", "Cursed Womb" }) do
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

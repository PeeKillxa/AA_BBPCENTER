--[[
    AutoSummer.luau — Anime Adventures Summer Event Automation Engine
    Handles:
      1. Summer Hunt: Auto Join (Own Room / Find Match), Skip Maps / Skip Weather,
         Weather Wanted + When It Comes (Off / Leave Now / After Match),
         Live Weather Now & Next Weather + cross-teleport cache,
         Auto Claim Map Board, Auto Event Quests (NPC quests + redeem).
      2. Leave Match (Summer Hunt only): Leave If Low Level Player, Leave If Few Players (>20s).
      3. Auto Buy Traveling Merchant (Bulby in lobby): Summer Pearls / Gems with Keep minimums.
      4. Cards (Roguelike card picker): Smart (Safest / Balanced / Riskiest + Team Damage awareness),
         Manual (hierarchical Take / Avoid Priority + per-row Limits),
         Best For Event Currency (even when Auto Pick Cards is off),
         Live Difficulty Now / Team Damage / Event Currency Bonus telemetry.
      5. Charms: Auto Delete unselected unequipped Charms unless any Keep threshold is met.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
local LOBBY_PLACE_ID = 8304191830
local WEATHER_CACHE_FILE = "AutoHub_WeatherCache.json"

local ENV = _G
do
    if type(getgenv) == "function" then
        local ok, g = pcall(getgenv)
        if ok and type(g) == "table" then ENV = g end
    end
end

local AutoSummer = {}

local DEFAULT_TAKE_PRIORITY = {
    "Summer Pearls",
    "Secret Drop",
    "Attack",
    "Range",
    "Cooldown",
    "Star Golem Chance",
    "Blessings",
    "Money",
    "Boss Damage",
    "Damage vs Flying",
}

local DEFAULT_AVOID_PRIORITY = {
    "Enemy Regen",
    "Enemy Speed",
    "Enemy Health",
    "Magic Resist",
    "Physical Resist",
    "Enemy Shield",
    "Unit Cost",
    "Flying Chance",
    "New Path",
    "Curses",
    "Explosive Deaths",
    "Burst Speed",
}

local ALL_TAKE_EFFECTS = {
    "Summer Pearls",
    "Secret Drop",
    "Attack",
    "Range",
    "Cooldown",
    "Active Cooldown",
    "Money",
    "Star Golem Chance",
    "Blessings",
    "Boss Damage",
    "Damage vs Flying",
    "Phys Damage",
    "Magic Damage",
    "Crit Chance",
    "Lightning Strikes",
}

local ALL_AVOID_EFFECTS = {
    "Enemy Health",
    "Enemy Speed",
    "Enemy Regen",
    "Enemy Shield",
    "Magic Resist",
    "Physical Resist",
    "Unit Cost",
    "Flying Chance",
    "New Path",
    "Curses",
    "Explosive Deaths",
    "Burst Speed",
}

-- Avoid limit unit mode: "pct" (%), "pts" (points), or "cards"
local AVOID_LIMIT_KIND = {
    ["Enemy Health"] = "pct",
    ["Enemy Speed"] = "pct",
    ["Enemy Regen"] = "pct",
    ["Unit Cost"] = "pct",
    ["Flying Chance"] = "pct",
    ["Magic Resist"] = "pts",
    ["Physical Resist"] = "pts",
    ["Enemy Shield"] = "pts",
    ["New Path"] = "cards",
    ["Curses"] = "cards",
    ["Explosive Deaths"] = "cards",
    ["Burst Speed"] = "cards",
}

local SMART_CAPS = {
    Safest = { speed = 25, regen = 0.5, health = 50, diffCap = 4 },
    Safe = { speed = 60, regen = 1.0, health = 120, diffCap = 6 },
    Balanced = { speed = 100, regen = 2.0, health = 200, diffCap = 8 },
    Risky = { speed = 175, regen = 3.5, health = 450, diffCap = 12 },
    Riskiest = { speed = 250, regen = 5.0, health = 800, diffCap = 16 },
}

local CHARM_TIERS = {
    { id = "summer_charm_1", name = "Summer Charm T1 (Legendary)" },
    { id = "summer_charm_2", name = "Summer Charm T2 (Legendary)" },
    { id = "summer_charm_3", name = "Summer Charm T3 (Mythic)" },
    { id = "summer_charm_4", name = "Summer Charm T4 (Secret)" },
}

local NPC_SUMMER_QUEST_IDS = {
    "summer2_nami_weather",
    "summer2_aqua_party",
}

local DEFAULT_CONFIG = {
    TickRate = 0.5,
    DryRun = false,

    -- 1. Summer Hunt
    JoinWith = "Own Room", -- "Own Room" | "Find Match"
    AutoJoinSummerHunt = false,
    SkipMaps = {}, -- set of display map names or ids -> true
    SkipWeather = {}, -- set of display weather names or ids -> true
    WeatherWanted = {}, -- set of display weather names or ids -> true
    WhenItComes = "Off", -- "Off" | "Leave Now" | "After Match"
    AutoClaimMapBoard = false,
    AutoEventQuests = false,

    -- 2. Leave Match
    LeaveIfLowLevelPlayer = false,
    LowLevelUnder = 10,
    LeaveWhenFound = 1, -- 1..5
    LeaveIfFewPlayers = false,
    LeaveUnder = 5, -- 2..6

    -- 3. Auto Buy Traveling Merchant
    MerchantItems = {}, -- set of item ids -> true
    KeepSummerPearls = 0,
    KeepGems = 0,
    AutoBuyTravelingMerchant = false,

    -- 4. Cards
    AutoPickCards = false,
    PickMode = "Smart", -- "Manual" | "Smart"
    SmartLevel = "Balanced", -- "Safest" | "Balanced" | "Riskiest"
    TakePriority = DEFAULT_TAKE_PRIORITY,
    AvoidPriority = DEFAULT_AVOID_PRIORITY,
    TakeLimits = {}, -- [effectName] = number (0/nil = infinity)
    AvoidLimits = {}, -- [effectName] = number (0/nil = infinity, meaning skip if Avoided)
    BestForEventCurrency = false,

    -- 5. Charms
    DeleteCharms = {}, -- set of item ids (summer_charm_1..4) -> true
    KeepDamagePct = 0,
    KeepRewardsPct = 0,
    KeepSecretPct = 0,
    KeepFinalWaveX = 0,
    AutoDeleteCharms = false,
}

local state = {
    running = false,
    thread = nil,
    cfg = nil,
    status = "Idle",
    lastError = nil,
    cachedData = nil,
    cachedSession = nil,
    nextJoinAt = 0,
    nextBoardAt = 0,
    nextQuestsAt = 0,
    nextMerchantAt = 0,
    nextCharmDeleteAt = 0,
    nextLeaveAt = 0,
    triedAcceptQuest = {},
    triedRedeemQuest = {},
    triedMerchantSlot = {},
    rejectedCharmUuids = {},
    lastVoteSig = nil,
    nextVoteAt = 0,
    mapMarker = nil,
    matchStartClock = 0,
    matchTracked = {
        cardsPicked = {},
        avoidAmounts = {},
        candyMultiplier = 0,
        enemyHealthPct = 0,
        enemySpeedPct = 0,
        enemyRegenPct = 0,
        magicResistPts = 0,
        physResistPts = 0,
        shieldPts = 0,
    },
    currentCardsRaw = nil,
    hooksInstalled = false,
}

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, sv in pairs(v) do
        out[k] = deepCopy(sv)
    end
    return out
end

local function mergeConfig(userCfg)
    local cfg = deepCopy(DEFAULT_CONFIG)
    if type(userCfg) == "table" then
        for k, v in pairs(userCfg) do
            if type(v) == "table" then
                cfg[k] = deepCopy(v)
            else
                cfg[k] = v
            end
        end
    end
    if type(cfg.TakePriority) ~= "table" or #cfg.TakePriority == 0 then
        cfg.TakePriority = deepCopy(DEFAULT_TAKE_PRIORITY)
    end
    if type(cfg.AvoidPriority) ~= "table" or #cfg.AvoidPriority == 0 then
        cfg.AvoidPriority = deepCopy(DEFAULT_AVOID_PRIORITY)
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
    local function r(name)
        return ep and ep:FindFirstChild(name) or nil
    end
    return {
        JoinLobby = r("request_join_lobby"),
        StartGame = r("request_start_game") or r("start_lobby"),
        Matchmaking = r("request_matchmaking"),
        ClaimMapBoard = r("claim_summer2_map_board_lines"),
        AcceptQuest = r("accept_npc_quest"),
        RedeemQuest = r("redeem_quest"),
        BuyMerchant = r("buy_travelling_merchant_item"),
        SelectRoguelike = r("select_roguelike_option"),
        DeleteUniqueItems = r("delete_unique_items"),
        BackToLobby = r("teleport_back_to_lobby"),
    }
end

local function loadGameData()
    if state.cachedData and state.cachedData.Loader then
        return state.cachedData
    end
    local out = {
        Loader = nil,
        Weather = {},
        Maps = {},
        WorldLevelOrder = {},
        Units = {},
        Items = {},
        ItemsForSale = {},
        ItemsForSaleEvent = {},
        ChallengeServiceClient = nil,
        TravellingMerchantServiceClient = nil,
        Summer2MapBoardCore = nil,
        QuestClassesCore = nil,
        LevelServiceCore = nil,
        GUIService = nil,
        WaveModifiersServiceClient = nil,
    }
    local src = ReplicatedStorage:FindFirstChild("src")
    local dataFolder = src and src:FindFirstChild("Data")
    local loaderMod = src and src:FindFirstChild("Loader")
    if loaderMod then
        local okL, L = pcall(require, loaderMod)
        if okL and type(L) == "table" then
            out.Loader = L
        end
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

    out.Weather = fetchData("Weather") or {}
    out.Maps = fetchData("Maps") or {}
    out.WorldLevelOrder = fetchData("WorldLevelOrder") or {}
    out.Units = fetchData("Units") or {}
    out.Items = fetchData("Items") or {}
    out.ItemsForSale = fetchData("ItemsForSale") or {}
    out.ItemsForSaleEvent = fetchData("ItemsForSaleEvent") or {}

    if out.Loader then
        if type(out.Loader.load_client_service) == "function" then
            local okC, csc = pcall(out.Loader.load_client_service, nil, "ChallengeServiceClient")
            if okC and type(csc) == "table" then out.ChallengeServiceClient = csc end
            local okT, tmsc = pcall(out.Loader.load_client_service, nil, "TravellingMerchantServiceClient")
            if okT and type(tmsc) == "table" then out.TravellingMerchantServiceClient = tmsc end
            local okG, gsc = pcall(out.Loader.load_client_service, nil, "GUIService")
            if okG and type(gsc) == "table" then out.GUIService = gsc end
            local okW, wmsc = pcall(out.Loader.load_client_service, nil, "WaveModifiersServiceClient")
            if okW and type(wmsc) == "table" then out.WaveModifiersServiceClient = wmsc end
        end
        if type(out.Loader.load_core_service) == "function" then
            local okB, smbc = pcall(out.Loader.load_core_service, nil, "Summer2MapBoardCore")
            if okB and type(smbc) == "table" then out.Summer2MapBoardCore = smbc end
            local okQ, qcc = pcall(out.Loader.load_core_service, nil, "QuestClassesCore")
            if okQ and type(qcc) == "table" then out.QuestClassesCore = qcc end
            local okLv, lsc = pcall(out.Loader.load_core_service, nil, "LevelServiceCore")
            if okLv and type(lsc) == "table" then out.LevelServiceCore = lsc end
        end
    end

    if out.Loader then
        state.cachedData = out
    end
    return out
end

local function getSession()
    if state.cachedSession and type(state.cachedSession) == "table" and state.cachedSession.profile_data then
        return state.cachedSession
    end
    local data = loadGameData()
    if data.TravellingMerchantServiceClient and type(data.TravellingMerchantServiceClient.session) == "table" then
        state.cachedSession = data.TravellingMerchantServiceClient.session
        return state.cachedSession
    end
    if data.GUIService and type(data.GUIService.session) == "table" then
        state.cachedSession = data.GUIService.session
        return state.cachedSession
    end
    if type(filtergc) == "function" then
        pcall(function()
            local s = filtergc("table", { Keys = { "profile_data", "collection", "inventory" } }, true)
            if type(s) == "table" and type(s.profile_data) == "table" then
                state.cachedSession = s
            end
        end)
    end
    return state.cachedSession
end

function AutoSummer.IsLobby()
    return game.PlaceId == LOBBY_PLACE_ID or workspace:FindFirstChild("_LOBBIES") ~= nil
end

function AutoSummer.IsSummerHuntMatch()
    if AutoSummer.IsLobby() then return false end
    local data = loadGameData()
    local ld = data.Loader and data.Loader.LevelData
    if type(ld) == "table" then
        if ld.id == "summer2_event" or ld.roguelike_multiplier_resource == "SummerPearls" then
            return true
        end
    end
    local wsData = workspace:FindFirstChild("_DATA")
    if wsData and wsData:FindFirstChild("Roguelike") then
        local lvl = readValue(wsData, "LevelId", "")
        if lvl == "summer2_event" then return true end
        local mapCfg = workspace:FindFirstChild("_MAP_CONFIG")
        local mapName = mapCfg and tostring(readValue(mapCfg, "MapName", "")):lower() or ""
        if mapName:find("summer", 1, true) then return true end
        return true -- in AA currently Roguelike Hunt uses SummerPearls
    end
    return false
end

local function weatherNameFromId(id)
    if not id or id == "" then return nil end
    local data = loadGameData()
    local w = data.Weather[id]
    if type(w) == "table" then
        return w.name or w.display_name or tostring(id)
    elseif type(w) == "string" then
        return w
    end
    return tostring(id)
end

local function resolveMapIcon(mapId)
    local packages = ReplicatedStorage:FindFirstChild("packages")
    local assets = packages and packages:FindFirstChild("assets")
    local mapIcons = assets and assets:FindFirstChild("MapIcons")
    if not mapIcons then return nil end

    local byLower = {}
    for _, ch in ipairs(mapIcons:GetChildren()) do
        byLower[ch.Name:lower()] = ch
    end
    local candidates = { tostring(mapId):lower(), tostring(mapId):lower():gsub("_summer$", "") }
    for _, key in ipairs(candidates) do
        local node = byLower[key]
        if node then
            if (node:IsA("ImageLabel") or node:IsA("ImageButton")) and node.Image ~= "" then
                return node.Image
            end
            for _, d in ipairs(node:GetDescendants()) do
                if (d:IsA("ImageLabel") or d:IsA("ImageButton")) and d.Image ~= "" then
                    return d.Image
                elseif (d:IsA("Decal") or d:IsA("Texture")) and d.Texture ~= "" then
                    return d.Texture
                end
            end
        end
    end
    return nil
end

local function resolveItemVisual(id, def)
    local ov = type(def) == "table" and def.override_item_model or nil
    if type(ov) == "string" and ov:sub(1, 13) == "rbxassetid://" then
        return ov, nil
    end
    local packages = ReplicatedStorage:FindFirstChild("packages")
    local assets = packages and packages:FindFirstChild("assets")
    local itemModels = assets and assets:FindFirstChild("ItemModels")
    if itemModels then
        local candidates = {}
        if type(ov) == "string" and ov ~= "" then table.insert(candidates, ov) end
        if id then table.insert(candidates, tostring(id)) end
        for _, key in ipairs(candidates) do
            local hit = itemModels:FindFirstChild(key)
            if hit then
                return nil, hit.Name
            end
        end
    end
    return nil, nil
end

local function writeWeatherCache(cache)
    ENV._AS_WEATHER_CACHE = cache
    if type(writefile) == "function" then
        pcall(function()
            writefile(WEATHER_CACHE_FILE, HttpService:JSONEncode(cache))
        end)
    end
end

local function readWeatherCache()
    local c = ENV._AS_WEATHER_CACHE
    if type(c) ~= "table" and type(readfile) == "function" and (type(isfile) ~= "function" or isfile(WEATHER_CACHE_FILE)) then
        pcall(function()
            local decoded = HttpService:JSONDecode(readfile(WEATHER_CACHE_FILE))
            if type(decoded) == "table" then
                c = decoded
                ENV._AS_WEATHER_CACHE = c
            end
        end)
    end
    if type(c) == "table" then
        local now = os.time()
        -- Promote forecast to current if we crossed the hour boundary after leaving lobby
        if c.nextTs and now >= c.nextTs and c.nextId and c.nextId ~= "" then
            local promoted = {
                currentId = c.nextId,
                currentName = c.nextName or weatherNameFromId(c.nextId) or tostring(c.nextId),
                nextId = nil,
                nextName = "Unknown (rejoin lobby)",
                nextTs = c.nextTs + 3600,
                mapId = c.mapId,
                mapName = c.mapName,
                updatedAt = now,
            }
            return promoted
        end
        return c
    end
    return nil
end

local function refreshLobbyWeatherState()
    if not AutoSummer.IsLobby() then
        return readWeatherCache()
    end
    local data = loadGameData()
    local csc = data.ChallengeServiceClient
    local s2 = csc and csc._CURRENT_EVENT_CHALLENGES and csc._CURRENT_EVENT_CHALLENGES.summer2_event
    if type(s2) ~= "table" then
        return readWeatherCache()
    end
    local curId = s2.current_weather
    local nxtId = type(s2.forecast) == "table" and s2.forecast.weather or nil
    local mapId = type(s2.current_level_data) == "table" and s2.current_level_data.map or nil
    local mapEntry = mapId and data.Maps[mapId]
    local mapName = (type(mapEntry) == "table" and mapEntry.name) or (mapId and tostring(mapId)) or "Unknown"
    local now = os.time()
    local nextTs = math.floor(now / 3600) * 3600 + 3600
    local cache = {
        currentId = curId,
        currentName = weatherNameFromId(curId) or "Unknown",
        nextId = nxtId,
        nextName = weatherNameFromId(nxtId) or "Unknown",
        nextTs = nextTs,
        mapId = mapId,
        mapName = mapName,
        updatedAt = now,
    }
    writeWeatherCache(cache)
    return cache
end

local function isInSet(setTbl, a, b)
    if type(setTbl) ~= "table" then return false end
    if a and setTbl[a] == true then return true end
    if b and setTbl[b] == true then return true end
    local la = a and tostring(a):lower() or nil
    local lb = b and tostring(b):lower() or nil
    for k, v in pairs(setTbl) do
        if v == true then
            local lk = tostring(k):lower()
            if (la and lk == la) or (lb and lk == lb) then
                return true
            end
        end
    end
    return false
end

local function computeTeamDamageCounts()
    local data = loadGameData()
    local sess = getSession()
    local counts = { Magic = 0, Physical = 0, Other = 0 }
    if not sess or not sess.collection or not sess.collection.collection_profile_data then
        return counts
    end
    local cp = sess.collection.collection_profile_data
    local eq = cp.equipped_units or {}
    local owned = cp.owned_units or {}
    for _, uuid in pairs(eq) do
        local u = owned[uuid]
        local def = u and u.unit_id and data.Units[u.unit_id]
        if type(def) == "table" then
            local dt = tostring(def._base_damage_type or def.damage_type or ""):lower()
            if dt == "magic" then
                counts.Magic += 1
            elseif dt == "physical" then
                counts.Physical += 1
            else
                counts.Other += 1
            end
        end
    end
    return counts
end

function AutoSummer.GetCatalog()
    local data = loadGameData()
    local maps = {}
    local list = data.WorldLevelOrder and data.WorldLevelOrder.SUMMER2_HUNT_MAPS
    if type(list) == "table" then
        for _, mapId in ipairs(list) do
            local m = data.Maps[mapId]
            local displayName = (type(m) == "table" and m.name) or tostring(mapId)
            table.insert(maps, {
                id = mapId,
                name = displayName,
                icon = resolveMapIcon(mapId),
            })
        end
    end

    local weathers = {}
    for wid, wv in pairs(data.Weather or {}) do
        local name = type(wv) == "table" and (wv.name or wv.display_name) or tostring(wv)
        local col = (type(wv) == "table" and typeof(wv.color) == "Color3") and wv.color or Color3.fromRGB(175, 176, 255)
        table.insert(weathers, { id = wid, name = name or tostring(wid), color = col })
    end
    table.sort(weathers, function(a, b) return a.name < b.name end)

    local merchantSeen = {}
    local merchantItems = {}
    local function addMerch(id, itemData)
        if not id or merchantSeen[id] then return end
        merchantSeen[id] = true
        local def = data.Items[id]
        local name = (type(def) == "table" and def.name) or (type(itemData) == "table" and itemData.name) or tostring(id)
        local icon, itemModel = resolveItemVisual(id, def)
        table.insert(merchantItems, {
            id = id,
            name = name,
            icon = icon,
            itemModel = itemModel,
            rarity = type(def) == "table" and def.rarity or nil,
        })
    end
    for k, v in pairs(data.ItemsForSale or {}) do
        addMerch(type(v) == "table" and v.id or k, v)
    end
    if data.TravellingMerchantServiceClient and type(data.TravellingMerchantServiceClient.SELLING_ITEMS) == "table" then
        for _, v in pairs(data.TravellingMerchantServiceClient.SELLING_ITEMS) do
            if type(v) == "table" and v.id then addMerch(v.id, v) end
        end
    end
    for _, extraId in ipairs({ "capsule_summer2", "capsule_summer", "star_remnant_limited", "trait_reroll_tokens", "curse_shard", "curse_orb" }) do
        if data.Items[extraId] then addMerch(extraId, data.Items[extraId]) end
    end
    table.sort(merchantItems, function(a, b) return a.name < b.name end)

    local charms = {}
    for _, ch in ipairs(CHARM_TIERS) do
        local def = data.Items[ch.id]
        local icon, itemModel = resolveItemVisual(ch.id, def)
        table.insert(charms, {
            id = ch.id,
            name = ch.name,
            icon = icon or "rbxassetid://103213240231071",
            itemModel = itemModel,
            rarity = type(def) == "table" and def.rarity or nil,
        })
    end

    return {
        Maps = maps,
        Weathers = weathers,
        MerchantItems = merchantItems,
        Charms = charms,
        TakeEffects = deepCopy(ALL_TAKE_EFFECTS),
        AvoidEffects = deepCopy(ALL_AVOID_EFFECTS),
        AvoidLimitKind = deepCopy(AVOID_LIMIT_KIND),
        SmartLevels = { "Safest", "Balanced", "Riskiest" },
        JoinMethods = { "Own Room", "Find Match" },
        WhenItComesModes = { "Off", "Leave Now", "After Match" },
    }
end

function AutoSummer.GetLiveState()
    local w = refreshLobbyWeatherState()
    local team = computeTeamDamageCounts()
    local smartKey = (state.cfg and state.cfg.SmartLevel) or "Balanced"
    local cap = (SMART_CAPS[smartKey] and SMART_CAPS[smartKey].diffCap) or 8

    -- Compute effective difficulty scale (x1.0 base + weighted debuffs against team)
    local t = state.matchTracked
    local resistPenalty = 0
    if team.Magic >= team.Physical then
        resistPenalty = t.magicResistPts * 0.25
    else
        resistPenalty = t.physResistPts * 0.25
    end
    local diffNow = 1.0 + (t.enemyHealthPct / 150) + (t.enemySpeedPct / 80) + (t.enemyRegenPct / 1.5) + resistPenalty + (t.shieldPts * 0.2)

    local remaining = w and w.nextTs and math.max(0, w.nextTs - os.time()) or nil
    local remainStr = ""
    if remaining then
        local m = math.floor(remaining / 60)
        local s = math.floor(remaining % 60)
        remainStr = string.format("%dm %02ds", m, s)
    end

    local nextWeatherStr = "Unknown"
    if w and w.nextName and w.nextName ~= "" then
        nextWeatherStr = remainStr ~= "" and (w.nextName .. " · " .. remainStr) or w.nextName
    end

    return {
        status = state.status,
        weatherNow = (w and w.currentName) or "Unknown",
        nextWeather = nextWeatherStr,
        currentMap = (w and w.mapName) or "Unknown",
        difficultyNow = string.format("x%.1f / x%d", diffNow, cap),
        teamDamage = string.format("Magic %d, Physical %d, Other %d", team.Magic, team.Physical, team.Other),
        eventCurrencyBonus = string.format("x%.2f (+%d%%)", 1 + (t.candyMultiplier or 0), math.floor((t.candyMultiplier or 0) * 100 + 0.5)),
        cardsPicked = deepCopy(t.cardsPicked),
        avoidAmounts = deepCopy(t.avoidAmounts),
        isMatch = not AutoSummer.IsLobby(),
        isSummerMatch = AutoSummer.IsSummerHuntMatch(),
    }
end

-- Install non-destructive hooks to read exact server Roguelike options & cumulative buffs
local function installCardHooks()
    if state.hooksInstalled then return end
    local data = loadGameData()
    local gsc = data.GUIService
    local wmsc = data.WaveModifiersServiceClient
    if gsc and gsc.roguelike_select_ui and type(gsc.roguelike_select_ui.show_options) == "function" then
        state.hooksInstalled = true
        local rui = gsc.roguelike_select_ui
        if not rui._as_orig_show_options then
            rui._as_orig_show_options = rui.show_options
            rui.show_options = function(self, options, ...)
                if type(options) == "table" then
                    state.currentCardsRaw = options
                end
                return rui._as_orig_show_options(self, options, ...)
            end
        end
    end
    if wmsc and type(wmsc.on_vote_result) == "function" and not wmsc._as_orig_vote_result then
        wmsc._as_orig_vote_result = wmsc.on_vote_result
        wmsc.on_vote_result = function(pickedCard, summary, ...)
            if type(summary) == "table" then
                if type(summary.candy_multiplier) == "number" then
                    state.matchTracked.candyMultiplier = summary.candy_multiplier
                end
            end
            return wmsc._as_orig_vote_result(pickedCard, summary, ...)
        end
    end
end

-- Map normalized AA effect structures/text -> canonical effect name + magnitude
local function parseEffectText(text)
    if type(text) ~= "string" then return nil, 0 end
    local clean = text:gsub("<[^>]+>", ""):gsub("^%s+", ""):gsub("%s+$", "")
    local sign = clean:sub(1, 1) == "-" and -1 or 1
    local num = tonumber(clean:match("[%d%.]+")) or 0
    local val = num * sign
    local l = clean:lower()

    if l:find("summerpearl", 1, true) or l:find("reward currency", 1, true) then return "Summer Pearls", math.abs(num) end
    if l:find("secret drop", 1, true) then return "Secret Drop", math.abs(num) end
    if l:find("item reward", 1, true) or l:find("extra item", 1, true) then return "Item Reward", math.max(1, math.abs(num)) end
    if l:find("damage taken", 1, true) then return "Damage Taken", math.abs(num) end
    if l:find("star golem", 1, true) then return "Star Golem Chance", math.abs(num) end
    if l:find("blessing", 1, true) then return "Blessings", math.max(1, math.abs(num)) end
    if l:find("curse", 1, true) then return "Curses", math.max(1, math.abs(num)) end
    if l:find("boss damage", 1, true) then return "Boss Damage", math.abs(num) end
    if l:find("vs flying", 1, true) then return "Damage vs Flying", math.abs(num) end
    if l:find("phys damage", 1, true) then return "Phys Damage", math.abs(num) end
    if l:find("magic damage", 1, true) then return "Magic Damage", math.abs(num) end
    if l:find("crit chance", 1, true) then return "Crit Chance", math.abs(num) end
    if l:find("lightning strike", 1, true) then return "Lightning Strikes", math.abs(num) end
    if l:find("active cooldown", 1, true) then return "Active Cooldown", math.abs(num) end
    if l:find("cooldown", 1, true) then return "Cooldown", math.abs(num) end
    if l:find("range", 1, true) and not l:find("explosive", 1, true) then return "Range", math.abs(num) end
    if l:find("attack", 1, true) then return "Attack", math.abs(num) end
    if clean:find("¥", 1, true) then return "Money", math.abs(num) end
    if l:find("enemy health", 1, true) then return "Enemy Health", math.abs(num) end
    if l:find("burst enemy speed", 1, true) then return "Burst Speed", math.abs(num) end
    if l:find("enemy speed", 1, true) then return "Enemy Speed", math.abs(num) end
    if l:find("enemy regen", 1, true) then return "Enemy Regen", math.abs(num) end
    if l:find("enemy shield", 1, true) then return "Enemy Shield", math.abs(num) end
    if l:find("magic resist", 1, true) then return "Magic Resist", math.abs(num) end
    if l:find("phys", 1, true) and l:find("resist", 1, true) then return "Physical Resist", math.abs(num) end
    if l:find("upgrade cost", 1, true) or l:find("placement", 1, true) then return "Unit Cost", math.abs(num) end
    if l:find("flying", 1, true) then return "Flying Chance", math.abs(num) end
    if l:find("new path", 1, true) then return "New Path", math.max(1, math.abs(num)) end
    if l:find("explosive death", 1, true) then return "Explosive Deaths", math.max(1, math.abs(num)) end
    return nil, val
end

local function parseRawEffects(effList)
    local parsed = {}
    if type(effList) ~= "table" then return parsed end
    for _, ef in pairs(effList) do
        if type(ef) == "table" then
            local name, amt = nil, 0
            local t = ef.type
            local rawAmt = tonumber(ef.amount) or 0
            if t == "candy_multiplier" then
                name, amt = "Summer Pearls", math.abs(rawAmt * 100)
            elseif t == "secret_drop" then
                name, amt = "Secret Drop", math.abs(rawAmt * 100)
            elseif t == "item_reward" or t == "extra_item" or t == "bonus_item" then
                name, amt = "Item Reward", math.max(1, math.abs(rawAmt))
            elseif t == "damage_taken" or t == "enemy_damage_taken" then
                name, amt = "Damage Taken", math.abs(rawAmt * 100)
            elseif t == "resource_gain" then
                name, amt = "Money", math.abs(rawAmt)
            elseif t == "golem_chance" then
                name, amt = "Star Golem Chance", math.abs(rawAmt * 100)
            elseif t == "boss_damage" then
                name, amt = "Boss Damage", math.abs(rawAmt * 100)
            elseif t == "flying_damage" then
                name, amt = "Damage vs Flying", math.abs(rawAmt * 100)
            elseif t == "lightning_strikes" then
                name, amt = "Lightning Strikes", math.abs(rawAmt * 100)
            elseif t == "burst_speed" then
                name, amt = "Burst Speed", math.abs(rawAmt * 100)
            elseif t == "enemy_speedup" then
                name, amt = "Enemy Speed", math.abs(rawAmt * 100)
            elseif t == "enemy_regen" then
                name, amt = "Enemy Regen", math.abs(rawAmt * 100)
            elseif t == "enemy_shield" then
                name, amt = "Enemy Shield", math.abs(rawAmt)
            elseif t == "enemy_bomb" then
                name, amt = "Explosive Deaths", 1
            elseif t == "new_path" then
                name, amt = "New Path", type(ef.new_lanes) == "table" and math.max(1, #ef.new_lanes) or 1
            elseif t == "unit_cost" then
                name, amt = "Unit Cost", math.abs(rawAmt * 100)
            elseif t == "random_effects" then
                name = (ef._type == "Good") and "Blessings" or "Curses"
                amt = 1
            elseif t == "enemy_passive_chance" or t == "weather_flying_chance" then
                name, amt = "Flying Chance", math.abs(rawAmt * 100)
            elseif t == "enemy_resistance_specific" then
                local dt = tostring(ef.damage_type or ""):lower()
                name = dt:find("phys", 1, true) and "Physical Resist" or "Magic Resist"
                amt = math.abs(rawAmt)
            elseif t == "enemy_stat_mul" then
                local st = tostring(ef.stat or ""):lower()
                if st == "health" then
                    name, amt = "Enemy Health", math.abs(rawAmt * 100)
                elseif st:find("magic", 1, true) then
                    name, amt = "Magic Resist", math.abs(rawAmt * 100)
                elseif st:find("phys", 1, true) then
                    name, amt = "Physical Resist", math.abs(rawAmt * 100)
                end
            elseif t == "stat_mul" or t == "stat_add" or t == "stat_attr_add" or t == "stat_mul_real" then
                local st = tostring(ef.stat or "")
                if st == "damage" then name = "Attack"
                elseif st == "range" then name = "Range"
                elseif st == "attack_cooldown" then name = "Cooldown"
                elseif st == "active_attack_cooldown" then name = "Active Cooldown"
                elseif st == "_dmg_mul_physical" then name = "Phys Damage"
                elseif st == "_dmg_mul_magic" then name = "Magic Damage"
                elseif st:find("crit_chance", 1, true) then name = "Crit Chance"
                end
                amt = math.abs(rawAmt * 100)
            end
            if name then
                table.insert(parsed, { name = name, amount = amt })
            end
        end
    end
    return parsed
end

local function collectVisibleCardOptions()
    local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local csr = pg and pg:FindFirstChild("CardSelectRoguelike")
    if not csr or not csr.Enabled then
        return nil
    end

    local main = csr:FindFirstChild("main")
    local pick = main and main:FindFirstChild("pick")
    local inner = pick and pick:FindFirstChild("inner")
    local pageUI = inner and inner:FindFirstChild("PageUI")
    if not pageUI then return nil end

    local cards = {}
    for _, frame in ipairs(pageUI:GetChildren()) do
        if frame:IsA("GuiObject") and frame.Name ~= "Configuration" and frame.Name ~= "UIGridLayout" and frame.Name ~= "UIListLayout" then
            local key = frame.Name
            local rawCard = type(state.currentCardsRaw) == "table" and state.currentCardsRaw[key] or nil
            local effects = rawCard and rawCard.effects and parseRawEffects(rawCard.effects) or {}
            if #effects == 0 then
                for _, d in ipairs(frame:GetDescendants()) do
                    if d:IsA("TextLabel") and d.Visible and d.Text ~= "" and d.Name ~= "QuirkTitle" and d.Name ~= "QuirkTitleRare" and d.Name ~= "Votes" then
                        local eName, eAmt = parseEffectText(d.Text)
                        if eName then
                            table.insert(effects, { name = eName, amount = eAmt })
                        end
                    end
                end
            end
            if #effects > 0 or rawCard then
                table.insert(cards, { key = key, title = rawCard and rawCard.title or key, effects = effects })
            end
        end
    end
    return #cards > 0 and cards or nil
end

local function recordPickedCardEffects(card)
    if not card then return end
    local t = state.matchTracked
    for _, ef in ipairs(card.effects or {}) do
        t.cardsPicked[ef.name] = (t.cardsPicked[ef.name] or 0) + 1
        local kind = AVOID_LIMIT_KIND[ef.name] or "cards"
        if kind == "cards" then
            t.avoidAmounts[ef.name] = (t.avoidAmounts[ef.name] or 0) + 1
        else
            t.avoidAmounts[ef.name] = (t.avoidAmounts[ef.name] or 0) + ef.amount
        end
        if ef.name == "Summer Pearls" then
            t.candyMultiplier = (t.candyMultiplier or 0) + (ef.amount / 100)
        elseif ef.name == "Enemy Health" then
            t.enemyHealthPct += ef.amount
        elseif ef.name == "Enemy Speed" then
            t.enemySpeedPct += ef.amount
        elseif ef.name == "Enemy Regen" then
            t.enemyRegenPct += ef.amount
        elseif ef.name == "Magic Resist" then
            t.magicResistPts += ef.amount
        elseif ef.name == "Physical Resist" then
            t.physResistPts += ef.amount
        elseif ef.name == "Enemy Shield" then
            t.shieldPts += ef.amount
        end
    end
end

local function chooseCardSmart(cfg, cards)
    local caps = SMART_CAPS[cfg.SmartLevel or "Balanced"] or SMART_CAPS.Balanced
    local team = computeTeamDamageCounts()
    local magicDominant = team.Magic > team.Physical
    local physDominant = team.Physical > team.Magic
    local tracked = state.matchTracked

    local function scoreCard(card)
        local score = 0
        local overCap = false
        for _, ef in ipairs(card.effects) do
            local n = ef.name
            if n == "Summer Pearls" then
                score += 10000 + ef.amount * 50
            elseif n == "Secret Drop" then
                score += 8000 + ef.amount * 40
            elseif n == "Star Golem Chance" then
                score += 3200 + ef.amount * 20
            elseif n == "Blessings" then
                score += 2800
            elseif n == "Attack" then
                score += 2400 + ef.amount * 15
            elseif n == "Range" then
                score += 1800 + ef.amount * 12
            elseif n == "Cooldown" or n == "Active Cooldown" then
                score += 1700 + ef.amount * 12
            elseif n == "Money" or n == "Boss Damage" or n == "Phys Damage" or n == "Magic Damage" or n == "Crit Chance" then
                score += 1200 + ef.amount * 5
            elseif n == "Enemy Speed" then
                if tracked.enemySpeedPct + ef.amount > caps.speed then
                    overCap = true
                    score -= 500000
                else
                    score -= ef.amount * 8
                end
            elseif n == "Enemy Regen" then
                if tracked.enemyRegenPct + ef.amount > caps.regen then
                    overCap = true
                    score -= 500000
                else
                    score -= ef.amount * 250
                end
            elseif n == "Enemy Health" then
                if tracked.enemyHealthPct + ef.amount > caps.health then
                    overCap = true
                    score -= 500000
                else
                    score -= ef.amount * 2
                end
            elseif n == "Magic Resist" then
                if physDominant and team.Magic == 0 then
                    score += 50 -- basically free debuff
                elseif magicDominant then
                    score -= (tracked.magicResistPts >= 1 and 400000 or 12000)
                else
                    score -= 10000
                end
            elseif n == "Physical Resist" then
                if magicDominant and team.Physical == 0 then
                    score += 50 -- basically free debuff
                elseif physDominant then
                    score -= (tracked.physResistPts >= 1 and 400000 or 12000)
                else
                    score -= 10000
                end
            elseif n == "Enemy Shield" then
                if tracked.shieldPts >= 2 and cfg.SmartLevel ~= "Riskiest" then
                    overCap = true
                    score -= 300000
                else
                    score -= ef.amount * 600
                end
            elseif n == "New Path" or n == "Curses" then
                score -= (cfg.SmartLevel == "Safest" and 400000 or 15000)
            else
                score -= 2500
            end
        end
        if overCap then score -= 100000 end
        return score
    end

    table.sort(cards, function(a, b) return scoreCard(a) > scoreCard(b) end)
    return cards[1]
end

local function chooseCardManual(cfg, cards, bestCurrencyOnly)
    local team = computeTeamDamageCounts()
    local tracked = state.matchTracked
    local takeList = cfg.TakePriority or DEFAULT_TAKE_PRIORITY
    local avoidList = cfg.AvoidPriority or DEFAULT_AVOID_PRIORITY
    local maxLen = math.max(#takeList, #avoidList, 1)

    local takeRank, avoidRank = {}, {}
    for i, name in ipairs(takeList) do takeRank[name] = i end
    for i, name in ipairs(avoidList) do avoidRank[name] = i end

    local function exceedsAvoidLimit(card)
        for _, ef in ipairs(card.effects) do
            local rAvoid = avoidRank[ef.name]
            if rAvoid then
                -- Skip opposing resist if irrelevant to team unless user explicitly wants all avoid checked
                local isIrrelevantResist =
                    (ef.name == "Physical Resist" and team.Physical == 0 and team.Magic > 0)
                    or (ef.name == "Magic Resist" and team.Magic == 0 and team.Physical > 0)
                if not isIrrelevantResist then
                    local limit = tonumber((cfg.AvoidLimits or {})[ef.name]) or 0
                    if limit <= 0 then
                        return true
                    end
                    local kind = AVOID_LIMIT_KIND[ef.name] or "cards"
                    local delta = (kind == "cards") and 1 or ef.amount
                    if (tracked.avoidAmounts[ef.name] or 0) + delta > limit then
                        return true
                    end
                end
            end
        end
        return false
    end

    local function hasHarmfulResistance(card)
        for _, ef in ipairs(card.effects) do
            if ef.name == "Magic Resist" and (team.Magic > 0 or team.Physical == 0) then
                return true
            elseif ef.name == "Physical Resist" and (team.Physical > 0 or team.Magic == 0) then
                return true
            end
        end
        return false
    end

    local function priorityScore(card)
        local score = 0
        for _, ef in ipairs(card.effects) do
            local rt = takeRank[ef.name]
            if rt then
                local limit = tonumber((cfg.TakeLimits or {})[ef.name]) or 0
                local got = tracked.cardsPicked[ef.name] or 0
                if limit <= 0 or got < limit then
                    score += (2 ^ (maxLen - rt))
                end
            end
            local ra = avoidRank[ef.name]
            if ra then
                local limit = tonumber((cfg.AvoidLimits or {})[ef.name]) or 0
                if limit <= 0 then
                    score -= (2 ^ (maxLen - ra))
                else
                    local kind = AVOID_LIMIT_KIND[ef.name] or "cards"
                    local delta = (kind == "cards") and 1 or ef.amount
                    if (tracked.avoidAmounts[ef.name] or 0) + delta > limit then
                        score -= (2 ^ (maxLen - ra))
                    end
                end
            end
        end
        return score
    end

    local function pearlPct(card)
        local p = 0
        for _, ef in ipairs(card.effects) do
            if ef.name == "Summer Pearls" then p += ef.amount end
        end
        return p
    end

    if bestCurrencyOnly or cfg.BestForEventCurrency then
        local candidates = {}
        for _, c in ipairs(cards) do
            if not exceedsAvoidLimit(c) and not hasHarmfulResistance(c) then
                table.insert(candidates, c)
            end
        end
        if #candidates == 0 then
            for _, c in ipairs(cards) do
                if not exceedsAvoidLimit(c) then
                    table.insert(candidates, c)
                end
            end
        end
        if #candidates == 0 then
            candidates = cards
        end
        table.sort(candidates, function(a, b)
            local pa, pb = pearlPct(a), pearlPct(b)
            if pa ~= pb then return pa > pb end
            return priorityScore(a) > priorityScore(b)
        end)
        return candidates[1]
    end

    local safeCards = {}
    for _, c in ipairs(cards) do
        if not exceedsAvoidLimit(c) then
            table.insert(safeCards, c)
        end
    end
    local pool = (#safeCards > 0) and safeCards or cards
    table.sort(pool, function(a, b) return priorityScore(a) > priorityScore(b) end)
    return pool[1]
end

local function stepCards(cfg, remotes)
    installCardHooks()
    if not cfg.AutoPickCards and not cfg.BestForEventCurrency then return end
    local cards = collectVisibleCardOptions()
    if not cards then return end

    local sig = {}
    for _, c in ipairs(cards) do table.insert(sig, c.key) end
    table.sort(sig)
    local sigStr = table.concat(sig, "|")
    if sigStr == state.lastVoteSig and os.clock() < state.nextVoteAt then
        return
    end

    local chosen
    if cfg.AutoPickCards then
        if cfg.PickMode == "Manual" then
            chosen = chooseCardManual(cfg, cards, false)
        else
            chosen = chooseCardSmart(cfg, cards)
        end
    elseif cfg.BestForEventCurrency then
        chosen = chooseCardManual(cfg, cards, true)
    end

    if chosen and chosen.key then
        state.lastVoteSig = sigStr
        state.nextVoteAt = os.clock() + 3.0
        state.status = "Pick Card: " .. tostring(chosen.title)
        recordPickedCardEffects(chosen)
        if not cfg.DryRun then
            invokeRemote(remotes.SelectRoguelike, chosen.key)
        end
    end
end

local function stepClaimMapBoard(cfg, remotes)
    if not cfg.AutoClaimMapBoard or os.clock() < state.nextBoardAt then return end
    if os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then return end
    state.nextBoardAt = os.clock() + 8.0
    local data = loadGameData()
    local sess = getSession()
    local smbc = data.Summer2MapBoardCore
    if not smbc or not sess or not sess.profile_data then return end
    local prof = sess.profile_data
    local board = smbc.get_board and smbc.get_board(LocalPlayer.UserId)
    if not board then return end
    local wins = prof._summer2_hunt_wins
    local claimed = prof._summer2_map_board_claimed_lines or {}
    local claimable = smbc.get_claimable_lines and smbc.get_claimable_lines(board, wins and wins.maps or {}, claimed)
    if type(claimable) == "table" and #claimable > 0 then
        state.status = "Claim Map Board (" .. #claimable .. ")"
        state.nextBoardAt = os.clock() + 20.0
        if not cfg.DryRun then
            invokeRemote(remotes.ClaimMapBoard)
        end
    end
end

local function stepEventQuests(cfg, remotes)
    if not cfg.AutoEventQuests or os.clock() < state.nextQuestsAt then return end
    if os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then return end
    state.nextQuestsAt = os.clock() + 12.0
    local data = loadGameData()
    local sess = getSession()
    if not sess or not sess.quest_handler or not sess.quest_handler.quest_profile_data then return end

    local qpd = sess.quest_handler.quest_profile_data
    local activeQuests = qpd.quests or {}
    local activeById = {}
    local now = os.clock()

    for uuid, q in pairs(activeQuests) do
        if type(q) == "table" then
            local qid = q.quest_id or (type(q.quest_info) == "table" and q.quest_info.id)
            if qid then activeById[qid] = true end
            local triedRedeem = state.triedRedeemQuest[uuid]
            if q.quest_type == "event"
                and not (triedRedeem and (now - triedRedeem) < 60)
                and data.QuestClassesCore
                and type(data.QuestClassesCore.is_quest_complete) == "function" then
                local okComp, complete = pcall(data.QuestClassesCore.is_quest_complete, sess, q)
                if okComp and complete == true then
                    state.status = "Claim Quest: " .. tostring(qid or uuid)
                    if not cfg.DryRun then
                        state.triedRedeemQuest[uuid] = os.clock()
                        local _, resR = invokeRemote(remotes.RedeemQuest, uuid)
                        if resR == "rate_limited" then
                            state.triedRedeemQuest[uuid] = nil
                            state.nextQuestsAt = os.clock() + 10.0
                            return
                        end
                    end
                end
            end
        end
    end

    local toAccept = {}
    for _, qid in ipairs(NPC_SUMMER_QUEST_IDS) do
        table.insert(toAccept, qid)
    end
    local dailyEv = data.WorldLevelOrder and data.WorldLevelOrder.CURRENT_DAILY_EVENT_QUESTS
    if type(dailyEv) == "table" then
        for qid, enabled in pairs(dailyEv) do
            if enabled then table.insert(toAccept, qid) end
        end
    end

    local acceptedThisTick = 0
    for _, qid in ipairs(toAccept) do
        local triedAt = state.triedAcceptQuest[qid]
        if not activeById[qid] and not (triedAt and (now - triedAt) < 180) then
            state.status = "Accept Quest: " .. tostring(qid)
            if not cfg.DryRun then
                state.triedAcceptQuest[qid] = os.clock()
                local _, resA = invokeRemote(remotes.AcceptQuest, qid)
                if resA == "rate_limited" then
                    state.triedAcceptQuest[qid] = nil
                    state.nextQuestsAt = os.clock() + 10.0
                    return
                end
                acceptedThisTick += 1
                if acceptedThisTick >= 2 then break end
            end
        end
    end
end

local function readBalances()
    local sess = getSession()
    local stats = LocalPlayer and LocalPlayer:FindFirstChild("_stats")
    local pearls = (stats and readValue(stats, "_resourceSummerPearls", nil))
        or (sess and sess.profile_data and sess.profile_data.inventory and sess.profile_data.inventory.normal_items and sess.profile_data.inventory.normal_items.SummerPearls)
        or 0
    local gems = (stats and readValue(stats, "gem_amount", nil))
        or (sess and sess.profile_data and sess.profile_data.gems)
        or 0
    local gold = (stats and readValue(stats, "gold_amount", nil))
        or (sess and sess.profile_data and sess.profile_data.gold_amount)
        or 0
    return tonumber(pearls) or 0, tonumber(gems) or 0, tonumber(gold) or 0
end

local function stepTravelingMerchant(cfg, remotes)
    if not cfg.AutoBuyTravelingMerchant or os.clock() < state.nextMerchantAt then return end
    if os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then return end
    local data = loadGameData()
    local tmsc = data.TravellingMerchantServiceClient
    local tmFolder = workspace:FindFirstChild("travelling_merchant")
    local isOpen = (tmFolder and readValue(tmFolder, "is_open", false) == true) or (tmsc and tmsc.opened == true)
    if not isOpen or not tmsc or type(tmsc.SELLING_ITEMS) ~= "table" then return end

    state.nextMerchantAt = os.clock() + 8.0
    local sess = getSession()
    local bought = (sess and sess.profile_data and sess.profile_data.bought_items) or {}
    local pearls, gems, gold = readBalances()
    local keepPearls = tonumber(cfg.KeepSummerPearls) or 0
    local keepGems = tonumber(cfg.KeepGems) or 0
    local now = os.clock()

    for slotKey, entry in pairs(tmsc.SELLING_ITEMS) do
        local keyStr = tostring(slotKey)
        local triedAt = state.triedMerchantSlot[keyStr]
        if type(entry) == "table" and entry.id and not bought[slotKey] and not (triedAt and (now - triedAt) < 90) then
            if isInSet(cfg.MerchantItems, entry.id, entry.name) then
                local canAfford = false
                if type(entry.resource_cost) == "table" and entry.resource_cost.id == "SummerPearls" then
                    local cost = tonumber(entry.resource_cost.amount) or 0
                    if pearls - cost >= keepPearls then
                        canAfford = true
                        pearls -= cost
                    end
                elseif entry.gem_cost then
                    local cost = tonumber(entry.gem_cost) or 0
                    if gems - cost >= keepGems then
                        canAfford = true
                        gems -= cost
                    end
                elseif entry.gold_cost then
                    local cost = tonumber(entry.gold_cost) or 0
                    if gold >= cost then
                        canAfford = true
                        gold -= cost
                    end
                end
                if canAfford then
                    state.status = "Buy Merchant: " .. tostring(entry.id)
                    if not cfg.DryRun then
                        state.triedMerchantSlot[keyStr] = os.clock()
                        local _, resM = invokeRemote(remotes.BuyMerchant, slotKey, "1")
                        if resM == "rate_limited" then
                            state.triedMerchantSlot[keyStr] = nil
                            state.nextMerchantAt = os.clock() + 8.0
                            return
                        end
                    end
                end
            end
        end
    end
end

local function stepDeleteCharms(cfg, remotes)
    if not cfg.AutoDeleteCharms or os.clock() < state.nextCharmDeleteAt then return end
    if os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then return end
    if type(cfg.DeleteCharms) ~= "table" or next(cfg.DeleteCharms) == nil then return end
    state.nextCharmDeleteAt = os.clock() + 8.0

    local sess = getSession()
    local inv = sess and sess.inventory and sess.inventory.inventory_profile_data
    local uniqueItems = inv and inv.unique_items
    if type(uniqueItems) ~= "table" then return end

    local equippedMap = {}
    local eqCharms = sess.profile_data and sess.profile_data.equipped_charms or {}
    for _, uuid in pairs(eqCharms) do
        if type(uuid) == "string" then equippedMap[uuid] = true end
    end

    local kDmg = tonumber(cfg.KeepDamagePct) or 0
    local kRew = tonumber(cfg.KeepRewardsPct) or 0
    local kSec = tonumber(cfg.KeepSecretPct) or 0
    local kFin = tonumber(cfg.KeepFinalWaveX) or 0
    local now = os.clock()

    local toDelete = {}
    for key, item in pairs(uniqueItems) do
        if type(item) == "table" and isInSet(cfg.DeleteCharms, item.item_id, item.id) then
            local uuid = tostring(item.uuid or key or "")
            local rejAt = state.rejectedCharmUuids[uuid]
            local cdata = item._unique_item_data and item._unique_item_data._unique_charm_data
            local isEquipped = equippedMap[uuid] == true or (cdata and cdata._e ~= nil)
            if uuid ~= "" and not isEquipped and not (rejAt and (now - rejAt) < 120) then
                local keep = false
                if cdata and type(cdata._d) == "table" then
                    for _, stat in ipairs(cdata._d) do
                        if type(stat) == "table" then
                            local raw = tonumber(stat._v or stat.value or stat._a or 0) or 0
                            local st = stat._t
                            if st == "unit_damage" and kDmg > 0 then
                                local pct = (raw <= 2 and raw * 100 or raw)
                                if pct >= kDmg then keep = true end
                            elseif st == "reward_mul" and kRew > 0 then
                                local pct = (raw <= 2 and raw * 100 or raw)
                                if pct >= kRew then keep = true end
                            elseif st == "secret_mul" and kSec > 0 then
                                local pct = (raw <= 2 and raw * 100 or raw)
                                if pct >= kSec then keep = true end
                            elseif st == "summer_final_wave_special" and kFin > 0 then
                                local mul = 1 + raw
                                if mul >= kFin then keep = true end
                            end
                        end
                    end
                end
                if not keep then
                    table.insert(toDelete, uuid)
                    if #toDelete >= 50 then break end
                end
            end
        end
    end

    if #toDelete > 0 then
        state.status = "Delete Charms (" .. #toDelete .. ")"
        if not cfg.DryRun then
            local okD, resD = invokeRemote(remotes.DeleteUniqueItems, toDelete)
            if resD == "rate_limited" then
                state.nextCharmDeleteAt = os.clock() + 10.0
            elseif not okD or resD == false or type(resD) == "string" then
                state.nextCharmDeleteAt = os.clock() + 15.0
                if #toDelete == 1 then
                    state.rejectedCharmUuids[toDelete[1]] = os.clock()
                end
            end
        end
    end
end

local DEFAULT_PRIORITY_LIST = {
    "Daily Challenge", "Challenge", "Summer Hunt", "Dungeon",
    "Misty Village", "Event Tower", "Raid", "Artifact Stage",
    "Legend Stages", "Portals", "Infinity Mansion", "Relics",
    "Evolve", "Worthiness", "Cursed Womb", "Story",
}

local function setSummerReady(isReady)
    if type(ENV) ~= "table" then return end
    if type(ENV._AA_MODE_READY) ~= "table" then ENV._AA_MODE_READY = {} end
    ENV._AA_MODE_READY["Summer Hunt"] = isReady and os.clock() or nil
end

local function isHigherThanSummerReady()
    if type(ENV) ~= "table" or type(ENV._AA_MODE_READY) ~= "table" then return false, nil end
    local order = (type(ENV._AA_JOIN_PRIORITY) == "table" and #ENV._AA_JOIN_PRIORITY > 0) and ENV._AA_JOIN_PRIORITY or DEFAULT_PRIORITY_LIST
    local myRank
    for i, lbl in ipairs(order) do
        if lbl == "Summer Hunt" then myRank = i; break end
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

local function stepLobbyJoin(cfg, remotes)
    local w = refreshLobbyWeatherState()
    if not cfg.AutoJoinSummerHunt then
        setSummerReady(false)
        ENV._AS_PRIORITY_JOIN = false
        return
    end
    if ENV._AMISC_QUESTS_PENDING == true then
        state.status = "Waiting for Quests & Rewards"
        return
    end
    local isWanted = w and isInSet(cfg.WeatherWanted, w.currentName, w.currentId)
    local isSkippedWeather = w and isInSet(cfg.SkipWeather, w.currentName, w.currentId)
    local isSkippedMap = w and isInSet(cfg.SkipMaps, w.mapName, w.mapId)

    if isSkippedWeather or isSkippedMap then
        setSummerReady(false)
        ENV._AS_PRIORITY_JOIN = false
        state.status = "Wait Summer Hunt (" .. (isSkippedMap and "Skipped Map" or "Skipped Weather") .. ")"
        return
    end

    setSummerReady(true)
    local higherBlocked, higherLabel = isHigherThanSummerReady()
    if higherBlocked then
        ENV._AS_PRIORITY_JOIN = false
        state.status = "Yielded to " .. tostring(higherLabel)
        return
    end

    -- Hold priority join when Summer Hunt is ready & highest active priority so AutoMain doesn't hijack another mode
    ENV._AS_PRIORITY_JOIN = true
    if os.clock() < state.nextJoinAt or os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then return end
    state.nextJoinAt = os.clock() + 6.0

    if cfg.JoinWith == "Find Match" then
        state.status = "Find Match: Summer Hunt"
        if not cfg.DryRun then
            invokeRemote(remotes.Matchmaking, "summer2_event")
        end
        return
    end

    -- Own Room in workspace._EVENT_CHALLENGES.Lobbies
    local ec = workspace:FindFirstChild("_EVENT_CHALLENGES")
    local lobbies = ec and ec:FindFirstChild("Lobbies")
    local target = lobbies and lobbies:FindFirstChild("_lobbytemplate_event3")
    if not target and lobbies then
        for _, ch in ipairs(lobbies:GetChildren()) do
            if readValue(ch, "Level", "") == "summer2_event" then
                target = ch
                break
            end
        end
    end
    if not target then
        state.status = "Summer Hunt pod missing"
        return
    end
    local owner = readValue(target, "Owner", nil)
    if owner == LocalPlayer then
        state.status = "Start Own Room"
        if not cfg.DryRun then
            invokeRemote(remotes.StartGame, target.Name)
        end
        return
    end
    if owner == nil then
        state.status = isWanted and "Join Summer Hunt (Wanted Weather!)" or "Join Summer Hunt Room"
        if not cfg.DryRun then
            local okJ = invokeRemote(remotes.JoinLobby, target.Name)
            if okJ then
                task.wait(0.45)
                invokeRemote(remotes.StartGame, target.Name)
            end
        end
    end
end

local function stepInMatch(cfg, remotes)
    local bases = workspace:FindFirstChild("_BASES")
    if bases ~= state.mapMarker then
        state.mapMarker = bases
        state.triedAcceptQuest = {}
        state.triedRedeemQuest = {}
        state.triedMerchantSlot = {}
        state.matchStartClock = os.clock()
        state.lastVoteSig = nil
        state.matchTracked = {
            cardsPicked = {},
            avoidAmounts = {},
            candyMultiplier = 0,
            enemyHealthPct = 0,
            enemySpeedPct = 0,
            enemyRegenPct = 0,
            magicResistPts = 0,
            physResistPts = 0,
            shieldPts = 0,
        }
        ENV._AS_WANT_RETURN_LOBBY = false
    end

    local isSummer = AutoSummer.IsSummerHuntMatch()

    -- 1. Leave For Weather (when in OTHER modes while Auto Join Summer Hunt is on)
    if not isSummer and cfg.AutoJoinSummerHunt and cfg.WhenItComes ~= "Off" then
        local w = readWeatherCache()
        if w and isInSet(cfg.WeatherWanted, w.currentName, w.currentId) then
            if cfg.WhenItComes == "Leave Now" and os.clock() >= state.nextLeaveAt then
                state.nextLeaveAt = os.clock() + 8.0
                state.status = "Leave Now (" .. tostring(w.currentName) .. ")"
                if not cfg.DryRun then
                    invokeRemote(remotes.BackToLobby)
                end
                return
            elseif cfg.WhenItComes == "After Match" then
                ENV._AS_WANT_RETURN_LOBBY = true
                state.status = "Wanted Weather -> After Match"
            end
        end
    end

    -- 2. Summer Hunt Leave Match checks
    if isSummer then
        local allPlayers = Players:GetPlayers()
        local data = loadGameData()
        local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
        local resultsGui = pgui and pgui:FindFirstChild("ResultsUI")
        local resultsOpen = resultsGui and resultsGui:IsA("LayerCollector") and resultsGui.Enabled == true
        local wsData = workspace:FindFirstChild("_DATA")
        local gameFin = wsData and readValue(wsData, "GameFinished", false) == true
        local matchEnded = resultsOpen or gameFin

        if cfg.LeaveIfLowLevelPlayer and os.clock() >= state.nextLeaveAt then
            local underLvl = tonumber(cfg.LowLevelUnder) or 10
            local needCount = math.max(1, tonumber(cfg.LeaveWhenFound) or 1)
            local lowCount = 0
            for _, p in ipairs(allPlayers) do
                if p ~= LocalPlayer then
                    local st = p:FindFirstChild("_stats")
                    local xp = st and readValue(st, "player_xp", nil)
                    local lvl = 0
                    if xp and data.LevelServiceCore and type(data.LevelServiceCore.calculate_level) == "function" then
                        local okLv, res = pcall(data.LevelServiceCore.calculate_level, p, xp)
                        if okLv and type(res) == "number" then lvl = res end
                    end
                    if lvl <= 0 and st then
                        lvl = tonumber(readValue(st, "player_level", 0)) or 0
                    end
                    if lvl > 0 and lvl < underLvl then
                        lowCount += 1
                    end
                end
            end
            if lowCount >= needCount then
                state.nextLeaveAt = os.clock() + 8.0
                state.status = string.format("Leave: %d Low Level (<%d)", lowCount, underLvl)
                if not cfg.DryRun then
                    invokeRemote(remotes.BackToLobby)
                end
                return
            end
        end

        if cfg.LeaveIfFewPlayers and not matchEnded and (os.clock() - state.matchStartClock) >= 20 and os.clock() >= state.nextLeaveAt then
            local minPlayers = tonumber(cfg.LeaveUnder) or 5
            if #allPlayers < minPlayers then
                state.nextLeaveAt = os.clock() + 8.0
                state.status = string.format("Leave: Few Players (%d < %d)", #allPlayers, minPlayers)
                if not cfg.DryRun then
                    invokeRemote(remotes.BackToLobby)
                end
                return
            end
        end
    end

    -- 3. Cards
    stepCards(cfg, remotes)
end

function AutoSummer.Step(userCfg)
    local cfg = userCfg and mergeConfig(userCfg) or state.cfg or DEFAULT_CONFIG
    local remotes = getRemotes()
    if AutoSummer.IsLobby() then
        ENV._AS_WANT_RETURN_LOBBY = false
        stepDeleteCharms(cfg, remotes)
        stepClaimMapBoard(cfg, remotes)
        stepEventQuests(cfg, remotes)
        stepTravelingMerchant(cfg, remotes)
        stepLobbyJoin(cfg, remotes)
    else
        setSummerReady(false)
        ENV._AS_PRIORITY_JOIN = false
        stepInMatch(cfg, remotes)
    end
end

function AutoSummer.SetConfig(userCfg)
    state.cfg = mergeConfig(userCfg)
    return state.cfg
end

function AutoSummer.Start(userCfg)
    AutoSummer.Stop()
    state.cfg = mergeConfig(userCfg)
    state.running = true
    state.status = AutoSummer.IsLobby() and "Summer Lobby Ready" or "Summer Match Ready"
    state.lastError = nil
    state.nextJoinAt = 0
    state.nextBoardAt = 0
    state.nextQuestsAt = 0
    state.nextMerchantAt = 0
    state.nextCharmDeleteAt = 0
    state.nextLeaveAt = 0
    state.nextVoteAt = 0
    installCardHooks()
    refreshLobbyWeatherState()

    state.thread = task.spawn(function()
        while state.running do
            local activeCfg = state.cfg or DEFAULT_CONFIG
            local ok, err = pcall(AutoSummer.Step, activeCfg)
            if not ok then
                state.lastError = tostring(err)
                state.status = "Error"
                warn("[AutoSummer]", err)
            end
            task.wait(math.max(0.2, tonumber(activeCfg.TickRate) or 0.5))
        end
    end)
    return AutoSummer
end

function AutoSummer.Stop()
    state.running = false
    state.status = "Idle"
    setSummerReady(false)
    ENV._AS_PRIORITY_JOIN = false
    ENV._AS_WANT_RETURN_LOBBY = false
    if state.thread then
        pcall(task.cancel, state.thread)
        state.thread = nil
    end
end

if type(ENV) == "table" then
    ENV._AS_ENGINE = AutoSummer
end

-- Seed weather cache immediately on module load
pcall(refreshLobbyWeatherState)

return AutoSummer

--[[
    AutoMain.luau — Standalone Anime Adventures Lobby & Match Lifecycle Engine
    Handles Auto Join (Story, Legend, Raid, Mansion, Challenge, Daily, Portal, Artifact),
    Join Last Act / Room, World Skip, Auto Join Other Portals, Auto Delete Portals,
    Wave Triggers (Vote Lose / Leave), and End-Match Loop (Replay / Next Story /
    Next Room / Next Portal / Return Lobby / Claim Clear Rewards).

    Uses verified client_to_server endpoints and native game Data/Session structures.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
local LOBBY_PLACE_ID = 8304191830

local ENV = _G
do
    if type(getgenv) == "function" then
        local ok, g = pcall(getgenv)
        if ok and type(g) == "table" then ENV = g end
    end
end

local AutoMain = {}

local DEFAULT_CONFIG = {
    TickRate = 0.45,
    RetryDelay = 4.0,
    DryRun = false,

    -- Mode Selection
    ModeKind = "Story", -- Story | Legend | Raid | Mansion | Challenge | DailyChallenge | Portal | Artifact
    WorldId = "aot",
    Act = 1,
    LevelId = "",
    Difficulty = "Normal", -- Normal | Hard | Nightmare
    FriendsOnly = true,
    FindMatch = false,

    -- Per-Mode Independent Auto Join & Saved Targets (Multi-Mode Priority)
    AutoDailyChallenge = false,
    DailyJoinMode = "Global", -- Global | Own Pod (Friends) | Own Pod (Public) | Find Match
    AutoChallenge = false,
    ChallengeJoinMode = "Global", -- Global | Own Pod (Friends) | Own Pod (Public) | Find Match
    ChallengeOncePerReset = true,
    AutoDailyRaid = false,
    DailyRaidWorlds = {}, -- set of raid world ids to rotate daily
    ModeAutoJoin = {}, -- [modeKey] = boolean
    ModeTargets = {},  -- [modeKey] = { WorldId, Act, LevelId, Difficulty, FriendsOnly, FindMatch, MansionRoom, MansionDifficulty, JoinLastAct, JoinLastRoom, WorldSkip }

    -- Story / Mansion Progression Helpers
    JoinLastAct = false,
    WorldSkip = false,
    MansionRoom = 1,
    MansionDifficulty = "Hard",
    JoinLastRoom = false,

    -- Lobby Join Controls
    AutoJoin = false,
    AutoStartLobby = true,

    -- Portal Controls
    PortalUUID = "",
    PortalItemFilter = "",
    PortalMinTier = 0,
    PortalMaxTier = 0,
    PortalHighFirst = true,
    PortalLanes = {}, -- e.g. { ["1"] = true, ["2"] = true } (empty = any)
    PortalSkipDebuffs = {}, -- e.g. { burst_enemies = true }
    PortalDebuffMinTier = 0, -- only apply debuff skip for tier >= this (0 = all)
    PortalPreferBuffs = {}, -- e.g. { lightning_damage = true }
    AutoJoinOtherPortals = false,
    JoinMinTier = 0,
    JoinMaxTier = 0,
    JoinHighestFirst = true,
    AutoDeletePortals = false,
    PortalDeleteMaxTier = 0,
    PortalDeleteFilter = "",
    PortalDeleteKeepMin = 0, -- keep at least N matching portals in bag

    -- Independent Next Portal (In-Match) Filters
    NextPortalUseCustom = false,
    NextPortalItemFilter = "",
    NextPortalMinTier = 0,
    NextPortalMaxTier = 0,
    NextPortalHighFirst = true,
    NextPortalLanes = {},
    NextPortalSkipDebuffs = {},

    -- Artifact Clear Rewards & Smart Grade Manager
    AutoClaimClearRewards = false,
    ArtifactRewardLevelId = "",
    ArtifactRewardDifficulty = "Hard",
    ArtifactRewardIds = {},
    ArtifactAutoSelectActive = true,
    ArtifactStopOnGrade = false,
    ArtifactStopGrade = "SSS",
    AutoDeleteArtifacts = false,
    ArtifactDeleteUnderGrade = "B-",

    -- In-Match Wave Triggers
    VoteLoseAtWave = false,
    VoteLoseWave = 15,
    AutoLeaveAtWave = false,
    LeaveWave = 20,

    -- Match Finished Actions
    AutoReplay = false,
    AutoNextStory = false,
    AutoNextRoom = false,
    AutoNextPortal = false,
    AutoLeave = false,
}

local state = {
    running = false,
    thread = nil,
    cfg = nil,
    status = "Idle",
    lastError = nil,
    nextJoinAt = 0,
    nextPortalDeleteAt = 0,
    joinedLobby = nil,
    lockedLevel = nil,
    matchFlags = {},
    mapMarker = nil,
    cachedSession = nil,
    cachedData = nil,
    deletedUuids = {},
    dailyClearedDay = nil,
    dailyFileCheckedDay = nil,
    normalChallengeClearedKey = nil,
    normalChallengeFileCheckedKey = nil,
    latchedMatchMode = nil,
}

local DEFAULT_JOIN_PRIORITY = {
    "Daily Challenge", "Challenge", "Heaven's Stadium", "Summer Hunt", "Dungeon",
    "Misty Village", "Event Tower", "Raid", "Artifact Stage",
    "Legend Stages", "Portals", "Infinity Mansion", "Relics",
    "Evolve", "Worthiness", "Cursed Womb", "Story",
}

local MODE_TO_PRIO_NAME = {
    DailyChallenge = "Daily Challenge",
    Challenge = "Challenge",
    Raid = "Raid",
    Artifact = "Artifact Stage",
    Legend = "Legend Stages",
    Portal = "Portals",
    Mansion = "Infinity Mansion",
    Story = "Story",
}

local PRIO_NAME_TO_MODE = {
    ["Daily Challenge"] = "DailyChallenge",
    ["Challenge"] = "Challenge",
    ["Raid"] = "Raid",
    ["Artifact Stage"] = "Artifact",
    ["Legend Stages"] = "Legend",
    ["Portals"] = "Portal",
    ["Infinity Mansion"] = "Mansion",
    ["Story"] = "Story",
}

-- Daily Challenge resets server-wide at 07:00 ICT (UTC+7) == 00:00:00 UTC exact
local function getDailyResetDayKey()
    local ok, ts = pcall(function() return workspace:GetServerTimeNow() end)
    local nowSec = (ok and type(ts) == "number" and ts > 1600000000) and math.floor(ts) or os.time()
    return os.date("!%Y-%m-%d", nowSec)
end

local function getDailyMarkerPath()
    local uid = LocalPlayer and LocalPlayer.UserId or 0
    return "BBPCenter_DailyChallenge_" .. tostring(uid) .. ".txt"
end

local function markDailyChallengeClearedToday()
    local today = getDailyResetDayKey()
    state.dailyClearedDay = today
    state.dailyFileCheckedDay = today
    if type(ENV) == "table" then
        ENV._AMAIN_DAILY_CLEARED_DAY = today
    end
    if type(writefile) == "function" then
        pcall(writefile, getDailyMarkerPath(), today)
    end
end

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
            if type(v) == "table" and type(cfg[k]) == "table" then
                cfg[k] = deepCopy(v)
            else
                cfg[k] = v
            end
        end
    end
    cfg.ModeAutoJoin = type(cfg.ModeAutoJoin) == "table" and cfg.ModeAutoJoin or {}
    cfg.ModeTargets = type(cfg.ModeTargets) == "table" and cfg.ModeTargets or {}
    if cfg.AutoJoin == true and type(cfg.ModeKind) == "string" and cfg.ModeAutoJoin[cfg.ModeKind] == nil then
        cfg.ModeAutoJoin[cfg.ModeKind] = true
    end
    if cfg.AutoDailyChallenge == true then
        cfg.ModeAutoJoin.DailyChallenge = true
    elseif cfg.ModeAutoJoin.DailyChallenge == true then
        cfg.AutoDailyChallenge = true
    end
    if cfg.AutoChallenge == true then
        cfg.ModeAutoJoin.Challenge = true
    elseif cfg.ModeAutoJoin.Challenge == true then
        cfg.AutoChallenge = true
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
    teleport_back_to_lobby = true,
    request_start_game = true,
    start_lobby = true,
    request_matchmaking = true,
    open_portal_level_new = true,
    use_portal = true,
    set_game_finished_vote = true,
    arena_lobby_enter = true,
    arena_lobby_leave = true,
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
    local function r(name)
        return ep and ep:FindFirstChild(name) or nil
    end
    return {
        JoinLobby = r("request_join_lobby"),
        LeaveLobby = r("request_leave_lobby"),
        LockLevel = r("request_lock_level"),
        StartGame = r("request_start_game") or r("start_lobby"),
        Matchmaking = r("request_matchmaking"),
        LeaveMatchmaking = r("leave_matchmaking"),
        Mansion = r("request_start_infinite_tower"),
        MansionNext = r("request_start_infinite_tower_from_game"),
        OpenArtifact = r("open_portal_level_new"),
        UsePortal = r("use_portal"),
        WorldSkip = r("lobby_world_skip"),
        VoteStart = r("vote_start"),
        VoteSkip = r("vote_wave_skip"),
        VoteLose = r("vote_lose_game"),
        FinishedVote = r("set_game_finished_vote"),
        BackToLobby = r("teleport_back_to_lobby"),
        DeleteItem = r("delete_unique_item"),
        DeleteItems = r("delete_unique_items"),
        GetCurrentArtifacts = r("get_current_artifacts"),
        ClaimClear = r("claim_first_clear_rewards"),
    }
end

local function loadGameData()
    if state.cachedData and state.cachedData.Worlds then
        return state.cachedData
    end
    local out = {
        Loader = nil,
        Worlds = {},
        WorldLevelOrder = {},
        Levels = {},
        Items = {},
        ProgressionServiceCore = nil,
        InfiniteTowerServiceCore = nil,
        LevelServiceCore = nil,
        GUIService = nil,
        LobbyServiceClient = nil,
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

    out.Worlds = fetchData("Worlds") or {}
    out.WorldLevelOrder = fetchData("WorldLevelOrder") or {}
    out.Levels = fetchData("Levels") or {}
    out.Items = fetchData("Items") or {}

    if out.Loader and type(out.Loader.load_core_service) == "function" then
        local okP, psc = pcall(out.Loader.load_core_service, nil, "ProgressionServiceCore")
        if okP and type(psc) == "table" then
            out.ProgressionServiceCore = psc
        end
        local okI, itc = pcall(out.Loader.load_core_service, nil, "InfiniteTowerServiceCore")
        if okI and type(itc) == "table" then
            out.InfiniteTowerServiceCore = itc
        end
        local okLs, lsc = pcall(out.Loader.load_core_service, nil, "LevelServiceCore")
        if okLs and type(lsc) == "table" then
            out.LevelServiceCore = lsc
        end
    end

    if out.Loader and type(out.Loader.load_client_service) == "function" then
        local okG, gs = pcall(out.Loader.load_client_service, nil, "GUIService")
        if okG and type(gs) == "table" then
            out.GUIService = gs
        end
        local okLb, lb = pcall(out.Loader.load_client_service, nil, "LobbyServiceClient")
        if okLb and type(lb) == "table" then
            out.LobbyServiceClient = lb
        end
    end

    if next(out.Worlds) ~= nil then
        state.cachedData = out
    end
    return out
end

local function getSession()
    if state.cachedSession and type(state.cachedSession) == "table" and state.cachedSession.profile_data and state.cachedSession.inventory then
        return state.cachedSession
    end
    local data = loadGameData()
    local fallback = nil
    for _, svc in ipairs({ data.GUIService, data.LobbyServiceClient }) do
        if type(svc) == "table" and type(svc.session) == "table" and type(svc.session.profile_data) == "table" then
            if type(svc.session.inventory) == "table" then
                state.cachedSession = svc.session
                return state.cachedSession
            elseif not fallback then
                fallback = svc.session
            end
        end
    end
    if type(filtergc) == "function" then
        pcall(function()
            local s = filtergc("table", { Keys = { "profile_data", "collection", "inventory" } }, true)
            if type(s) == "table" and type(s.profile_data) == "table" then
                if type(s.inventory) == "table" then
                    state.cachedSession = s
                elseif not fallback then
                    fallback = s
                end
            end
        end)
    end
    if state.cachedSession then
        return state.cachedSession
    end
    if not fallback and type(getgc) == "function" then
        pcall(function()
            for _, obj in ipairs(getgc(true)) do
                if type(obj) == "table" then
                    local ld = rawget(obj, "level_data")
                    if type(ld) == "table" and rawget(ld, "completed_story_levels") then
                        fallback = { profile_data = obj }
                        break
                    end
                end
            end
        end)
    end
    return fallback
end

function AutoMain.IsLobby()
    local data = loadGameData()
    if data.Loader and data.Loader.IsLobby ~= nil then
        return data.Loader.IsLobby == true
    end
    return game.PlaceId == LOBBY_PLACE_ID
end

function AutoMain.GetWave()
    local obj = workspace:FindFirstChild("_wave_num")
    if obj and obj:IsA("ValueBase") then
        local n = tonumber(obj.Value)
        if n then return math.floor(n) end
    end
    local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local wavesGui = pgui and pgui:FindFirstChild("Waves")
    if wavesGui and (not wavesGui:IsA("LayerCollector") or wavesGui.Enabled) then
        local wn = wavesGui:FindFirstChild("WaveNumber", true)
        if wn and wn:IsA("TextLabel") then
            local n = tonumber(wn.Text:match("(%d+)"))
            if n then return n end
        end
    end
    return 0
end

local PORTAL_RARITY_RANK = {
    secret = 6,
    mythic = 5,
    legendary = 4,
    epic = 3,
    rare = 2,
    common = 1,
}

local function getOwnedPortals()
    local portals = {}
    local sess = getSession()
    local data = loadGameData()
    local itemsData = data.Items or {}
    local levelsData = data.Levels or {}

    local inv = sess and sess.inventory and sess.inventory.inventory_profile_data
    local uniqueItems = inv and inv.unique_items
    if type(uniqueItems) ~= "table" then
        return portals
    end

    for key, item in pairs(uniqueItems) do
        if type(item) == "table" then
            local uuid = tostring(item.uuid or key)
            local iid = tostring(item.item_id or item.id or "")
            local def = itemsData[iid]
            local displayName = (type(def) == "table" and def.name) or iid
            local uidData = type(item._unique_item_data) == "table" and item._unique_item_data or nil
            local updData = uidData and type(uidData._unique_portal_data) == "table" and uidData._unique_portal_data or nil
            local staticParams = type(def) == "table" and type(def.static_portal_copy_to_level_params) == "table"
                and def.static_portal_copy_to_level_params or nil

            -- AA stores unique portal tier inside _unique_item_data._unique_portal_data.portal_depth
            local tier = tonumber(
                (updData and (updData.portal_depth or updData._portal_depth or updData.tier or updData.depth))
                or (uidData and (uidData._portal_depth or uidData.portal_depth or uidData.tier or uidData.depth))
                or item._portal_depth
                or item.portal_depth
                or (staticParams and (staticParams.portal_depth or staticParams._portal_depth))
                or (type(def) == "table" and (def.portal_depth or def._portal_depth))
                or 0
            ) or 0

            local looksPortal = false
            if type(def) == "table" and def.item_group ~= nil then
                looksPortal = (def.item_group == "Portals")
            else
                looksPortal = tier > 0
                    or iid:lower():find("portal", 1, true) ~= nil
                    or tostring(displayName):lower():find("portal", 1, true) ~= nil
            end

            local tries = tonumber(uidData and uidData._portal_tries or 0) or 0
            local maxTries = tonumber(uidData and uidData._portal_max_tries or 0) or 0
            local infiniteLives = type(def) == "table" and def._portal_infinite_lives == true
            local exhausted = (not infiniteLives) and maxTries > 0 and tries >= maxTries

            if looksPortal and uuid ~= "" and not state.deletedUuids[uuid] and not exhausted then
                local levelId = nil
                if type(def) == "table" then
                    if type(def.usage) == "table" then
                        levelId = def.usage.level_id
                    end
                    if def._unique_portal and updData and updData.level_id then
                        levelId = updData.level_id
                    end
                elseif updData and updData.level_id then
                    levelId = updData.level_id
                end
                local lvlDef = levelId and levelsData[levelId] or nil
                local portalGroup = (staticParams and staticParams.portal_group)
                    or (type(lvlDef) == "table" and lvlDef.portal_group)
                    or nil
                local hideTier = (staticParams and staticParams.hide_tier == true)
                    or (type(lvlDef) == "table" and lvlDef.hide_tier == true)
                    or false
                local rarity = tostring(
                    (updData and updData.rarity)
                    or (uidData and uidData.rarity)
                    or (type(def) == "table" and def.rarity)
                    or ""
                )
                local rarityRank = PORTAL_RARITY_RANK[rarity:lower()] or 0
                local rewardScale = tonumber(updData and updData._portal_reward_scale or 1) or 1
                local lanes = tonumber(updData and updData._lanes or 0) or 0
                local debuffs = {}
                local buffs = {}
                local ctl = updData and updData._ctl
                if type(ctl) == "table" then
                    if type(ctl._levelmodifiers) == "table" then
                        for _, mod in ipairs(ctl._levelmodifiers) do
                            local mid = type(mod) == "table" and tostring(mod.id or "") or tostring(mod or "")
                            if mid ~= "" then table.insert(debuffs, mid) end
                        end
                    end
                    if type(ctl._weak_against) == "table" then
                        for _, wk in ipairs(ctl._weak_against) do
                            local dt = type(wk) == "table" and tostring(wk.damage_type or "") or tostring(wk or "")
                            if dt ~= "" then table.insert(buffs, dt) end
                        end
                    end
                end

                table.insert(portals, {
                    uuid = uuid,
                    itemId = iid,
                    name = tostring(displayName),
                    tier = tier,
                    lanes = lanes,
                    debuffs = debuffs,
                    buffs = buffs,
                    levelId = levelId,
                    portalGroup = portalGroup,
                    hideTier = hideTier,
                    tries = tries,
                    maxTries = maxTries,
                    rarity = rarity,
                    rarityRank = rarityRank,
                    rewardScale = rewardScale,
                })
            end
        end
    end

    table.sort(portals, function(a, b)
        if a.tier ~= b.tier then return a.tier > b.tier end
        if a.rarityRank ~= b.rarityRank then return a.rarityRank > b.rarityRank end
        if a.name ~= b.name then return a.name < b.name end
        return a.uuid < b.uuid
    end)
    return portals
end

local function findNextStoryAct()
    local data = loadGameData()
    local sess = getSession()
    local profile = sess and sess.profile_data
    local lvlData = profile and rawget(profile, "level_data")
    if type(lvlData) ~= "table" or not data.Worlds then return nil end

    local completedLevels = lvlData.completed_story_levels or {}
    local storyOrder = data.WorldLevelOrder and data.WorldLevelOrder.WORLD_ORDER
    if type(storyOrder) ~= "table" or #storyOrder == 0 then
        storyOrder = {}
        for wid, w in pairs(data.Worlds) do
            if type(w) == "table" and not w.legend_stage and not w.raid_world then
                table.insert(storyOrder, wid)
            end
        end
        table.sort(storyOrder)
    end

    local lastUnlocked = nil
    for _, worldId in ipairs(storyOrder) do
        local wInfo = data.Worlds[worldId]
        if type(wInfo) == "table" and not wInfo.legend_stage and not wInfo.raid_world then
            local unlocked = true
            if data.ProgressionServiceCore and type(data.ProgressionServiceCore.check_if_unlocked_world) == "function" then
                local okU, uRes = pcall(data.ProgressionServiceCore.check_if_unlocked_world, lvlData, worldId)
                if okU then unlocked = (uRes == true) end
            end
            if unlocked then
                local acts = {}
                for k, lvl in pairs(wInfo.levels or {}) do
                    if type(lvl) == "table" and not lvl.is_infinite and not lvl.is_raid then
                        local actNum = tonumber(k)
                            or tonumber(tostring(lvl.id):match("_(%d+)$"))
                            or tonumber(tostring(lvl.id):match("(%d+)$"))
                        if actNum then
                            local c = completedLevels[lvl.id]
                            local cleared = (type(c) == "table" and (tonumber(c.times_completed) or 0) > 0)
                            table.insert(acts, { act = actNum, id = lvl.id, cleared = cleared })
                        end
                    end
                end
                table.sort(acts, function(a, b) return a.act < b.act end)
                for _, entry in ipairs(acts) do
                    lastUnlocked = {
                        worldId = worldId,
                        worldName = tostring(wInfo.name or worldId),
                        act = entry.act,
                        levelId = entry.id,
                    }
                    if not entry.cleared then
                        return lastUnlocked
                    end
                end
            end
        end
    end
    return lastUnlocked
end

local function findFurthestMansionRoom()
    local sess = getSession()
    local profile = sess and sess.profile_data
    if type(profile) ~= "table" then return nil end

    local best = nil
    local function consider(val)
        local n = tonumber(val)
        if n and n >= 1 then
            best = best and math.max(best, math.floor(n)) or math.floor(n)
        end
    end

    local lvlData = rawget(profile, "level_data")
    local lvlTower = type(lvlData) == "table" and rawget(lvlData, "infinite_tower")
    if type(lvlTower) == "table" then
        consider(rawget(lvlTower, "floor_reached"))
    end
    for _, key in ipairs({ "infinite_tower_room", "mansion_room", "highest_room", "furthest_room" }) do
        consider(rawget(profile, key))
    end
    local towerData = rawget(profile, "infinite_tower_data") or rawget(profile, "infinite_tower")
    if type(towerData) == "table" then
        for _, key in ipairs({ "floor_reached", "highest_room", "max_room", "furthest_room", "room", "current_room" }) do
            consider(rawget(towerData, key))
        end
        local completed = rawget(towerData, "completed_rooms") or rawget(towerData, "rooms")
        if type(completed) == "table" then
            for rk, rv in pairs(completed) do
                if rv then consider(tonumber(rk) and (tonumber(rk) + 1) or nil) end
            end
        end
    end
    return best
end

local function extractMapIconImage(node)
    if not node then return nil end
    if node:IsA("ImageLabel") or node:IsA("ImageButton") then
        return node.Image ~= "" and node.Image or nil
    elseif node:IsA("Decal") or node:IsA("Texture") then
        return node.Texture ~= "" and node.Texture or nil
    elseif node:IsA("StringValue") then
        return node.Value ~= "" and node.Value or nil
    end
    for _, d in ipairs(node:GetDescendants()) do
        if (d:IsA("ImageLabel") or d:IsA("ImageButton")) and d.Image ~= "" then
            return d.Image
        elseif (d:IsA("Decal") or d:IsA("Texture")) and d.Texture ~= "" then
            return d.Texture
        elseif d:IsA("StringValue") and d.Value ~= "" then
            return d.Value
        end
    end
    return nil
end

local function resolveWorldIcon(worldId, worldData, levelData)
    local pkgs = ReplicatedStorage:FindFirstChild("packages")
    local assets = pkgs and pkgs:FindFirstChild("assets")
    local mi = assets and assets:FindFirstChild("MapIcons")
    if not mi then return nil end

    local byLower = {}
    for _, c in ipairs(mi:GetChildren()) do
        byLower[c.Name:lower()] = c
    end

    local candidates = {}
    local function push(k)
        if type(k) == "string" and k ~= "" then
            table.insert(candidates, k:lower())
        end
    end
    if type(worldData) == "table" then push(worldData.map) end
    push(worldId)
    if type(levelData) == "table" then
        push(levelData.map)
        push(levelData.world)
    end
    if type(worldId) == "string" then
        local stripped = worldId:lower():gsub("_raid$", ""):gsub("_legend$", ""):gsub("_artifact$", "")
        push(stripped)
    end

    for _, key in ipairs(candidates) do
        local hit = byLower[key]
        if hit then
            local img = extractMapIconImage(hit)
            if img then return img end
        end
    end
    return nil
end

function AutoMain.GetCatalog()
    local data = loadGameData()
    local story, legend, raid, artifacts = {}, {}, {}, {}
    local seenStory = {}

    local infByWorld = {}
    for lid, ldef in pairs(data.Levels or {}) do
        if type(ldef) == "table" and ldef.world then
            if ldef.is_infinite == true or tostring(lid):lower():match("_infinite$") then
                infByWorld[tostring(ldef.world)] = tostring(lid)
            end
        end
    end

    local function inspectWorldActs(wid, w)
        local maxAct = 0
        local infiniteId = infByWorld[wid]
        for k, lvl in pairs(w.levels or {}) do
            if type(lvl) == "table" then
                if lvl.is_infinite == true
                    or tostring(k):lower():find("infinite", 1, true)
                    or tostring(lvl.id or ""):lower():find("infinite", 1, true) then
                    infiniteId = tostring(lvl.id or infiniteId or (wid .. "_infinite"))
                elseif not lvl.is_raid then
                    local n = tonumber(k)
                    if n and n > maxAct then maxAct = n end
                end
            elseif type(lvl) == "string" and (tostring(k):lower():find("infinite", 1, true) or lvl:lower():find("infinite", 1, true)) then
                infiniteId = lvl
            end
        end
        local isStoryWorld = not w.legend_stage and not w.raid_world and not wid:lower():find("legend", 1, true) and not wid:lower():find("raid", 1, true)
        local hasInfinite = (infiniteId ~= nil) or (isStoryWorld and wid ~= "event_tower_swordsmith")
        return maxAct, hasInfinite, infiniteId
    end

    local order = (data.WorldLevelOrder and data.WorldLevelOrder.WORLD_ORDER) or {}
    for _, wid in ipairs(order) do
        local w = data.Worlds[wid]
        if type(w) == "table" and not w.legend_stage and not w.raid_world then
            seenStory[wid] = true
            local maxAct, hasInf, infId = inspectWorldActs(wid, w)
            table.insert(story, {
                id = wid,
                name = tostring(w.name or wid),
                acts = maxAct > 0 and maxAct or 6,
                hasInfinite = hasInf,
                infiniteId = infId,
                icon = resolveWorldIcon(wid, w, nil),
            })
        end
    end

    for wid, w in pairs(data.Worlds) do
        if type(w) == "table" then
            local maxAct, hasInf, infId = inspectWorldActs(wid, w)
            local rec = {
                id = wid,
                name = tostring(w.name or wid),
                acts = maxAct > 0 and maxAct or 3,
                hasInfinite = hasInf,
                infiniteId = infId,
                icon = resolveWorldIcon(wid, w, nil),
            }
            if w.legend_stage or wid:lower():find("legend", 1, true) then
                table.insert(legend, rec)
            elseif w.raid_world or wid:lower():find("raid", 1, true) then
                table.insert(raid, rec)
            elseif not seenStory[wid] and (maxAct > 0 or hasInf) then
                table.insert(story, rec)
            end
        end
    end

    table.sort(legend, function(a, b) return a.name < b.name end)
    table.sort(raid, function(a, b) return a.name < b.name end)

    for lid, ldef in pairs(data.Levels) do
        if type(ldef) == "table" then
            local lower = tostring(lid):lower()
            if lower:find("artifact", 1, true) or ldef.is_artifact then
                table.insert(artifacts, {
                    id = lid,
                    name = tostring(ldef.name or lid),
                    icon = resolveWorldIcon(ldef.world or lid, ldef.world and data.Worlds[ldef.world], ldef),
                })
            end
        end
    end
    table.sort(artifacts, function(a, b) return a.name < b.name end)

    return {
        StoryWorlds = story,
        LegendWorlds = legend,
        RaidWorlds = raid,
        ArtifactLevels = artifacts,
        OwnedPortals = getOwnedPortals(),
        NextStoryAct = findNextStoryAct(),
        FurthestMansionRoom = findFurthestMansionRoom(),
    }
end

local function resolveLevelId(cfg)
    if type(cfg.LevelId) == "string" and cfg.LevelId ~= "" then
        return cfg.LevelId
    end
    if cfg.ModeKind == "Challenge" then
        return "__NORMAL_CHALLENGE"
    elseif cfg.ModeKind == "DailyChallenge" then
        return "__DAILY_CHALLENGE"
    elseif cfg.ModeKind == "Portal" then
        return nil
    elseif cfg.ModeKind == "Mansion" then
        local room = tonumber(cfg.MansionRoom) or 1
        if cfg.JoinLastRoom then
            room = findFurthestMansionRoom() or room
        end
        local diff = cfg.MansionDifficulty or "Hard"
        local data = loadGameData()
        local itc = data.InfiniteTowerServiceCore
        if itc and type(itc.make_room_id) == "function" then
            local okId, roomId = pcall(itc.make_room_id, room, diff)
            if okId and roomId then
                return tostring(roomId), "mansion", room
            end
        end
        return string.format("mansion_%d_%s", room, diff), "mansion", room
    end
    if cfg.ModeKind == "Story" and cfg.JoinLastAct then
        local nxt = findNextStoryAct()
        if nxt and nxt.levelId then
            return nxt.levelId, nxt.worldId, nxt.act
        end
    end
    local data = loadGameData()
    local world = cfg.WorldId and data.Worlds[cfg.WorldId]
    local isInf = type(cfg.Act) == "string" and cfg.Act:lower() == "infinite"
    if isInf and cfg.WorldId and cfg.WorldId ~= "" then
        if type(world) == "table" and type(world.levels) == "table" then
            local directInf = world.levels.infinite or world.levels.Infinite
            if type(directInf) == "table" and directInf.id then
                return tostring(directInf.id), cfg.WorldId, "Infinite"
            elseif type(directInf) == "string" then
                return directInf, cfg.WorldId, "Infinite"
            end
            for k, lvl in pairs(world.levels) do
                if type(lvl) == "table" and (lvl.is_infinite == true
                    or tostring(k):lower():find("infinite", 1, true)
                    or tostring(lvl.id or ""):lower():find("infinite", 1, true)) then
                    return tostring(lvl.id or (tostring(cfg.WorldId) .. "_infinite")), cfg.WorldId, "Infinite"
                elseif type(lvl) == "string" and (tostring(k):lower():find("infinite", 1, true) or lvl:lower():find("infinite", 1, true)) then
                    return lvl, cfg.WorldId, "Infinite"
                end
            end
        end
        for lid, ldef in pairs(data.Levels or {}) do
            if type(ldef) == "table" and tostring(ldef.world) == tostring(cfg.WorldId)
                and (ldef.is_infinite == true or tostring(lid):lower():match("_infinite$")) then
                return tostring(lid), cfg.WorldId, "Infinite"
            end
        end
        return tostring(cfg.WorldId) .. "_infinite", cfg.WorldId, "Infinite"
    end
    if type(world) == "table" and type(world.levels) == "table" then
        local act = tonumber(cfg.Act) or 1
        local entry = world.levels[act] or world.levels[tostring(act)]
        if type(entry) == "table" and entry.id then
            return tostring(entry.id), cfg.WorldId, act
        elseif type(entry) == "string" then
            return entry, cfg.WorldId, act
        end
    end
    return nil
end

local function isInPortalMatch()
    local data = loadGameData()
    local ld = data and data.Loader and data.Loader.LevelData
    if type(ld) == "table" then
        if ld._dungeon ~= nil
            or ld._heavens_arena_floor ~= nil
            or ld._heavens_arena_climb == true
            or ld._heavens_arena_mode ~= nil then
            return false
        end
        if ld._is_map_or_portal_level == true or ld._portal_only_level == true then
            return true
        end
        if type(ld.portal_group) == "string" and ld.portal_group ~= "" then
            return true
        end
    end
    local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local rui = pgui and pgui:FindFirstChild("ResultsUI")
    if rui then
        local nr = rui:FindFirstChild("NextRetry", true)
        if nr then
            for _, d in ipairs(nr:GetDescendants()) do
                if d:IsA("TextLabel") and tostring(d.Text or ""):lower():find("next portal", 1, true) then
                    return true
                end
            end
        end
    end
    return false
end

local function isPortalValidForReplay(portal, sess, data)
    if type(portal) ~= "table" or type(portal.uuid) ~= "string" or portal.uuid == "" then
        return false
    end
    local lsc = data and data.LevelServiceCore
    if type(lsc) == "table" and type(lsc.is_valid_replay_portal_item) == "function"
        and type(sess) == "table" and type(sess.inventory) == "table"
        and type(sess.inventory.get_item_by_uuid) == "function" then
        local okV, valid = pcall(lsc.is_valid_replay_portal_item, sess, portal.uuid)
        if okV then
            return valid == true
        end
    end
    -- Fallback when LevelServiceCore isn't available: enforce matching portal_group
    local ld = data and data.Loader and data.Loader.LevelData
    local curGroup = type(ld) == "table" and ld.portal_group or nil
    if type(curGroup) == "string" and curGroup ~= "" then
        if type(portal.portalGroup) == "string" and portal.portalGroup ~= "" then
            return portal.portalGroup == curGroup
        end
        local curId = tostring(ld.id or ""):lower()
        local pLvl = tostring(portal.levelId or ""):lower()
        if curId ~= "" and pLvl ~= "" then
            return curId == pLvl
        end
        return false
    end
    return false
end

local function filterBelongsToPortalGroup(filterLow, portalGroup, data, sameGroupPortals)
    if filterLow == "" then return false end
    for _, p in ipairs(sameGroupPortals or {}) do
        if p.itemId:lower():find(filterLow, 1, true) ~= nil or p.name:lower():find(filterLow, 1, true) ~= nil then
            return true
        end
    end
    if type(portalGroup) ~= "string" or portalGroup == "" then
        return true
    end
    local itemsData = (data and data.Items) or {}
    local levelsData = (data and data.Levels) or {}
    for iid, def in pairs(itemsData) do
        if type(def) == "table" and def.item_group == "Portals" then
            local staticParams = type(def.static_portal_copy_to_level_params) == "table" and def.static_portal_copy_to_level_params or nil
            local lvlId = type(def.usage) == "table" and def.usage.level_id or nil
            local grp = (staticParams and staticParams.portal_group)
                or (lvlId and type(levelsData[lvlId]) == "table" and levelsData[lvlId].portal_group)
                or nil
            if grp == portalGroup then
                local nm = tostring(def.name or ""):lower()
                if tostring(iid):lower():find(filterLow, 1, true) ~= nil or nm:find(filterLow, 1, true) ~= nil then
                    return true
                end
            end
        end
    end
    return false
end

local function pickOwnedPortal(cfg, opts)
    opts = type(opts) == "table" and opts or {}
    local forReplay = opts.forReplay == true
    local excludeUuids = type(opts.excludeUuids) == "table" and opts.excludeUuids or nil
    local preferUuid = type(opts.preferUuid) == "string" and opts.preferUuid ~= "" and opts.preferUuid or nil

    local sess = getSession()
    local data = loadGameData()
    local portals = getOwnedPortals()

    if type(cfg.PortalUUID) == "string" and cfg.PortalUUID ~= "" then
        for _, p in ipairs(portals) do
            if p.uuid == cfg.PortalUUID then
                if (not excludeUuids or not excludeUuids[p.uuid])
                    and (not forReplay or isPortalValidForReplay(p, sess, data)) then
                    return p
                end
                break
            end
        end
    end

    local pool = {}
    for _, p in ipairs(portals) do
        if (not excludeUuids or not excludeUuids[p.uuid])
            and (not forReplay or isPortalValidForReplay(p, sess, data)) then
            table.insert(pool, p)
        end
    end
    if #pool == 0 then
        return nil
    end

    local useNextCustom = forReplay and (cfg.NextPortalUseCustom == true)
    local minT = tonumber(useNextCustom and cfg.NextPortalMinTier or cfg.PortalMinTier) or 0
    local maxT = tonumber(useNextCustom and cfg.NextPortalMaxTier or cfg.PortalMaxTier) or 0
    local filter = tostring((useNextCustom and cfg.NextPortalItemFilter or cfg.PortalItemFilter) or ""):match("^%s*(.-)%s*$"):lower()
    local laneFilter = useNextCustom and cfg.NextPortalLanes or cfg.PortalLanes
    local skipDebuffs = useNextCustom and cfg.NextPortalSkipDebuffs or cfg.PortalSkipDebuffs
    local debuffMinTier = tonumber(cfg.PortalDebuffMinTier) or 0
    local preferBuffs = cfg.PortalPreferBuffs

    local hasLaneFilter = false
    if type(laneFilter) == "table" then
        for _, v in pairs(laneFilter) do
            if v == true then hasLaneFilter = true; break end
        end
    end
    local hasDebuffSkip = false
    if type(skipDebuffs) == "table" then
        for _, v in pairs(skipDebuffs) do
            if v == true then hasDebuffSkip = true; break end
        end
    end
    local hasPreferBuffs = false
    if type(preferBuffs) == "table" then
        for _, v in pairs(preferBuffs) do
            if v == true then hasPreferBuffs = true; break end
        end
    end

    -- For in-match AutoNextPortal, ignore a leftover cross-group filter (e.g. "Sky Portal" while inside Shibuya Portal)
    -- while still strictly respecting in-group filters (e.g. "Divine Treasure" inside Shibuya group).
    local applyFilter = (filter ~= "")
    if forReplay and applyFilter then
        local ld = data and data.Loader and data.Loader.LevelData
        local curGroup = type(ld) == "table" and ld.portal_group or nil
        if not filterBelongsToPortalGroup(filter, curGroup, data, pool) then
            applyFilter = false
        end
    end

    local nameMatches = {}
    for _, p in ipairs(pool) do
        local nameOk = (not applyFilter)
            or p.itemId:lower():find(filter, 1, true) ~= nil
            or p.name:lower():find(filter, 1, true) ~= nil
        if nameOk then
            table.insert(nameMatches, p)
        end
    end
    if #nameMatches == 0 then
        return nil
    end

    -- Tierless portals (e.g. Shibuya Portal [T0] with hide_tier == true) have no T1..T10 tiers;
    -- don't let a tiered Min/Max setting block them when replaying a tierless portal or when explicitly filtered by name.
    local allTierless = true
    for _, p in ipairs(nameMatches) do
        if not p.hideTier and p.tier > 0 then
            allTierless = false
            break
        end
    end
    local ld = data and data.Loader and data.Loader.LevelData
    local matchIsTierless = forReplay and type(ld) == "table"
        and (ld.hide_tier == true or ((tonumber(ld._portal_depth) or 0) == 0 and allTierless))
    local skipTierBounds = matchIsTierless or (applyFilter and allTierless)

    local matches = {}
    for _, p in ipairs(nameMatches) do
        local tierOk = skipTierBounds
            or ((minT <= 0 or p.tier >= minT) and (maxT <= 0 or p.tier <= maxT))
        local laneOk = true
        if hasLaneFilter and (tonumber(p.lanes) or 0) > 0 then
            laneOk = (laneFilter[p.lanes] == true or laneFilter[tostring(p.lanes)] == true)
        end
        local debuffOk = true
        if hasDebuffSkip and (debuffMinTier <= 0 or p.tier >= debuffMinTier) and type(p.debuffs) == "table" then
            for _, dId in ipairs(p.debuffs) do
                if skipDebuffs[dId] == true or skipDebuffs[tostring(dId):lower()] == true then
                    debuffOk = false
                    break
                end
            end
        end
        if tierOk and laneOk and debuffOk then
            table.insert(matches, p)
        end
    end
    if #matches == 0 then
        return nil
    end

    if preferUuid then
        for _, p in ipairs(matches) do
            if p.uuid == preferUuid then
                return p
            end
        end
    end

    local function portalBuffScore(p)
        if not hasPreferBuffs or type(p.buffs) ~= "table" then return 0 end
        local sc = 0
        for _, bId in ipairs(p.buffs) do
            if preferBuffs[bId] == true or preferBuffs[tostring(bId):lower()] == true then
                sc += 1
            end
        end
        return sc
    end

    local deprioritizeUuid = type(opts.deprioritizeUuid) == "string" and opts.deprioritizeUuid ~= "" and opts.deprioritizeUuid or nil
    local highFirst = useNextCustom and (cfg.NextPortalHighFirst ~= false) or (cfg.PortalHighFirst ~= false)
    table.sort(matches, function(a, b)
        if deprioritizeUuid then
            local ad = (a.uuid == deprioritizeUuid)
            local bd = (b.uuid == deprioritizeUuid)
            if ad ~= bd then return not ad end
        end
        if hasPreferBuffs then
            local ba, bb = portalBuffScore(a), portalBuffScore(b)
            if ba ~= bb then return ba > bb end
        end
        if a.tier ~= b.tier then
            if highFirst then return a.tier > b.tier end
            return a.tier < b.tier
        end
        if a.rarityRank ~= b.rarityRank then
            if highFirst then return a.rarityRank > b.rarityRank end
            return a.rarityRank < b.rarityRank
        end
        if a.rewardScale ~= b.rewardScale then
            return a.rewardScale > b.rewardScale
        end
        if a.name ~= b.name then return a.name < b.name end
        return a.uuid < b.uuid
    end)
    return matches[1]
end

local function isDailyChallengeClearedToday()
    local today = getDailyResetDayKey()
    if state.dailyClearedDay == today then
        return true
    end
    if type(ENV) == "table" and ENV._AMAIN_DAILY_CLEARED_DAY == today then
        state.dailyClearedDay = today
        return true
    end
    if state.dailyFileCheckedDay ~= today then
        state.dailyFileCheckedDay = today
        if type(isfile) == "function" and type(readfile) == "function" then
            local path = getDailyMarkerPath()
            local okE, exists = pcall(isfile, path)
            if okE and exists then
                local okR, raw = pcall(readfile, path)
                if okR and type(raw) == "string" and raw:match("^%s*(.-)%s*$") == today then
                    state.dailyClearedDay = today
                    if type(ENV) == "table" then ENV._AMAIN_DAILY_CLEARED_DAY = today end
                    return true
                end
            end
        end
    end

    -- Also inspect live session profile_data / DailyChallenge pod challenge_id
    local sess = getSession()
    local profile = sess and sess.profile_data
    if type(profile) == "table" then
        if rawget(profile, "daily_challenge_completed") == true or rawget(profile, "completed_daily_challenge") == true then
            markDailyChallengeClearedToday()
            return true
        end
        local lvlData = rawget(profile, "level_data")
        local completedMap = (type(lvlData) == "table" and (rawget(lvlData, "completed_challenges") or rawget(lvlData, "completed_daily_challenges")))
            or rawget(profile, "completed_challenges")
            or rawget(profile, "challenge_data")
        if type(completedMap) == "table" then
            local dcRoot = workspace:FindFirstChild("_CHALLENGES") and workspace._CHALLENGES:FindFirstChild("DailyChallenge")
            if dcRoot then
                for _, pod in ipairs(dcRoot:GetChildren()) do
                    local cid = readValue(pod, "challenge_id", nil)
                        or readValue(pod, "current_challenge", nil)
                        or readValue(pod, "ChallengeId", nil)
                    if type(cid) == "string" and cid ~= "" then
                        local entry = completedMap[cid]
                        if entry == true or (type(entry) == "number" and entry > 0) or (type(entry) == "table" and (entry.completed == true or (tonumber(entry.times_completed) or 0) > 0)) then
                            markDailyChallengeClearedToday()
                            return true
                        end
                    end
                end
            end
        end
    end
    return false
end

local function isInDailyChallengeMatch(cfg)
    local data = loadGameData()
    local ld = data.Loader and data.Loader.LevelData
    if type(ld) == "table" then
        if ld.is_daily_challenge == true or ld.daily_challenge == true then
            return true
        end
        for _, field in ipairs({ ld.id, ld.name, ld._challenge, ld.mode }) do
            local s = tostring(field or ""):lower()
            if s:find("daily_challenge", 1, true) or s:find("daily challenge", 1, true) or s == "__daily_challenge" then
                return true
            end
        end
        if ld.is_infinite == true or ld.is_raid == true then
            return false
        end
    end
    local dataFolder = workspace:FindFirstChild("_DATA")
    if dataFolder then
        if readValue(dataFolder, "IsDailyChallenge", false) == true then
            return true
        end
        for _, key in ipairs({ "Level", "MapName", "Challenge", "Mode" }) do
            local s = tostring(readValue(dataFolder, key, "") or ""):lower()
            if s:find("daily", 1, true) then
                return true
            end
        end
    end
    local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local resultsGui = pgui and pgui:FindFirstChild("ResultsUI")
    if resultsGui then
        for _, d in ipairs(resultsGui:GetDescendants()) do
            if d:IsA("TextLabel") and d.Visible then
                local txt = tostring(d.Text or ""):gsub("<[^>]+>", ""):lower()
                if txt:find("daily challenge", 1, true) then
                    return true
                end
            end
        end
    end
    if state.latchedMatchMode == "DailyChallenge" then
        return true
    end
    return false
end

local function getNormalChallengeMarkerPath()
    local uid = LocalPlayer and LocalPlayer.UserId or 0
    return "BBPCenter_NormalChallenge_" .. tostring(uid) .. ".txt"
end

local function getNormalChallengeKey()
    local root = workspace:FindFirstChild("_CHALLENGES") and workspace._CHALLENGES:FindFirstChild("Challenges")
    if root then
        local parts = {}
        for _, pod in ipairs(root:GetChildren()) do
            local cid = readValue(pod, "challenge_id", nil)
                or readValue(pod, "current_challenge", nil)
                or readValue(pod, "ChallengeId", nil)
            if cid ~= nil and tostring(cid) ~= "" then
                return tostring(cid)
            end
            for _, ch in ipairs(pod:GetChildren()) do
                if ch:IsA("ValueBase") then
                    local nm = ch.Name:lower()
                    if not nm:find("timer", 1, true) and not nm:find("time", 1, true) and not nm:find("count", 1, true)
                        and nm ~= "locked" and nm ~= "active" and nm ~= "teleporting" and nm ~= "owner" then
                        local ok, val = pcall(function() return ch.Value end)
                        if ok and val ~= nil and tostring(val) ~= "" then
                            table.insert(parts, ch.Name .. "=" .. tostring(val))
                        end
                    end
                end
            end
        end
        if #parts > 0 then
            table.sort(parts)
            return table.concat(parts, ";")
        end
    end
    local okT, ts = pcall(function() return workspace:GetServerTimeNow() end)
    local nowSec = (okT and type(ts) == "number" and ts > 1600000000) and math.floor(ts) or os.time()
    return "slot_" .. os.date("!%Y-%m-%d-%H", nowSec)
end

local function markNormalChallengeClearedCurrent(keyOverride)
    local key = (type(keyOverride) == "string" and keyOverride ~= "") and keyOverride or getNormalChallengeKey()
    state.normalChallengeClearedKey = key
    state.normalChallengeFileCheckedKey = key
    if type(ENV) == "table" then
        ENV._AMAIN_NORMAL_CHALLENGE_CLEARED = key
    end
    if type(writefile) == "function" then
        pcall(writefile, getNormalChallengeMarkerPath(), key)
    end
end

local function isNormalChallengeClearedCurrent()
    local key = getNormalChallengeKey()
    if state.normalChallengeClearedKey == key then
        return true
    end
    if type(ENV) == "table" and ENV._AMAIN_NORMAL_CHALLENGE_CLEARED == key then
        state.normalChallengeClearedKey = key
        return true
    end
    if state.normalChallengeFileCheckedKey ~= key then
        state.normalChallengeFileCheckedKey = key
        if type(isfile) == "function" and type(readfile) == "function" then
            local path = getNormalChallengeMarkerPath()
            local okE, exists = pcall(isfile, path)
            if okE and exists then
                local okR, raw = pcall(readfile, path)
                if okR and type(raw) == "string" and raw:match("^%s*(.-)%s*$") == key then
                    state.normalChallengeClearedKey = key
                    if type(ENV) == "table" then ENV._AMAIN_NORMAL_CHALLENGE_CLEARED = key end
                    return true
                end
            end
        end
    end

    local sess = getSession()
    local profile = sess and sess.profile_data
    local root = workspace:FindFirstChild("_CHALLENGES") and workspace._CHALLENGES:FindFirstChild("Challenges")
    if type(profile) == "table" and root then
        local lvlData = rawget(profile, "level_data")
        local completedMap = (type(lvlData) == "table" and rawget(lvlData, "completed_challenges"))
            or rawget(profile, "completed_challenges")
            or rawget(profile, "challenge_data")
        if type(completedMap) == "table" then
            for _, pod in ipairs(root:GetChildren()) do
                local cid = readValue(pod, "challenge_id", nil)
                    or readValue(pod, "current_challenge", nil)
                    or readValue(pod, "ChallengeId", nil)
                if type(cid) == "string" and cid ~= "" then
                    local entry = completedMap[cid]
                    if entry == true or (type(entry) == "number" and entry > 0) or (type(entry) == "table" and (entry.completed == true or (tonumber(entry.times_completed) or 0) > 0)) then
                        markNormalChallengeClearedCurrent(key)
                        return true
                    end
                end
            end
        end
    end
    return false
end

local function isInNormalChallengeMatch()
    local data = loadGameData()
    local ld = data.Loader and data.Loader.LevelData
    if type(ld) == "table" then
        if ld.is_daily_challenge == true or ld.daily_challenge == true then
            return false
        end
        if ld.is_challenge == true then
            return true
        end
        for _, field in ipairs({ ld.id, ld.name, ld._challenge, ld.mode }) do
            local s = tostring(field or ""):lower()
            if s == "__normal_challenge" or (s:find("challenge", 1, true) and not s:find("daily", 1, true) and not s:find("event", 1, true)) then
                return true
            end
        end
        if ld.is_infinite == true or ld.is_raid == true then
            return false
        end
    end
    local dataFolder = workspace:FindFirstChild("_DATA")
    if dataFolder then
        for _, key in ipairs({ "Level", "MapName", "Challenge", "Mode" }) do
            local s = tostring(readValue(dataFolder, key, "") or ""):lower()
            if s:find("challenge", 1, true) and not s:find("daily", 1, true) then
                return true
            end
        end
    end
    local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local resultsGui = pgui and pgui:FindFirstChild("ResultsUI")
    if resultsGui then
        for _, d in ipairs(resultsGui:GetDescendants()) do
            if d:IsA("TextLabel") and d.Visible then
                local txt = tostring(d.Text or ""):gsub("<[^>]+>", ""):lower()
                if txt:find("challenge", 1, true) and not txt:find("daily", 1, true) then
                    return true
                end
            end
        end
    end
    return state.latchedMatchMode == "Challenge"
end

local function getLastJoinHintPath()
    local uid = LocalPlayer and LocalPlayer.UserId or 0
    return "BBPCenter_LastJoin_" .. tostring(uid) .. ".json"
end

local function writeLastJoinHint(kind, challengeKey)
    if type(writefile) ~= "function" then return end
    local okT, ts = pcall(function() return workspace:GetServerTimeNow() end)
    local nowSec = (okT and type(ts) == "number" and ts > 1600000000) and math.floor(ts) or os.time()
    pcall(function()
        writefile(getLastJoinHintPath(), HttpService:JSONEncode({
            kind = tostring(kind or ""),
            challengeKey = tostring(challengeKey or ""),
            ts = nowSec,
        }))
    end)
end

local function readRecentJoinHint()
    if type(readfile) ~= "function" then return nil end
    if type(isfile) == "function" and not isfile(getLastJoinHintPath()) then return nil end
    local ok, raw = pcall(readfile, getLastJoinHintPath())
    if not ok or type(raw) ~= "string" or #raw < 2 then return nil end
    local okD, dec = pcall(function() return HttpService:JSONDecode(raw) end)
    if not okD or type(dec) ~= "table" or type(dec.kind) ~= "string" then return nil end
    local okT, ts = pcall(function() return workspace:GetServerTimeNow() end)
    local nowSec = (okT and type(ts) == "number" and ts > 1600000000) and math.floor(ts) or os.time()
    if math.abs(nowSec - (tonumber(dec.ts) or 0)) <= 240 then
        return dec
    end
    return nil
end

local function detectCurrentMatchMode(cfg)
    if state.latchedMatchMode then
        return state.latchedMatchMode
    end
    if isInDailyChallengeMatch(cfg) then
        state.latchedMatchMode = "DailyChallenge"
        return "DailyChallenge"
    end
    if isInNormalChallengeMatch() then
        state.latchedMatchMode = "Challenge"
        local hint = readRecentJoinHint()
        if hint and hint.kind == "Challenge" and type(hint.challengeKey) == "string" and hint.challengeKey ~= "" then
            state.latchedChallengeKey = hint.challengeKey
        end
        return "Challenge"
    end
    local data = loadGameData()
    local ld = data.Loader and data.Loader.LevelData
    local hint = readRecentJoinHint()
    if hint and (hint.kind == "DailyChallenge" or hint.kind == "Challenge") then
        local ambiguous = (type(ld) ~= "table") or (ld.is_infinite ~= true and ld.is_raid ~= true and not tostring(ld.id or ""):lower():find("infinite", 1, true))
        if ambiguous then
            state.latchedMatchMode = hint.kind
            state.latchedChallengeKey = hint.challengeKey
            return hint.kind
        end
    end
    if type(ld) == "table" then
        if ld._is_map_or_portal_level == true or ld._portal_only_level == true or (type(ld.portal_group) == "string" and ld.portal_group ~= "") then
            state.latchedMatchMode = "Portal"
            return "Portal"
        end
        if ld.is_raid == true or tostring(ld.id or ""):lower():find("raid", 1, true) then
            state.latchedMatchMode = "Raid"
            return "Raid"
        end
        if ld.legend_stage == true or tostring(ld.id or ""):lower():find("legend", 1, true) then
            state.latchedMatchMode = "Legend"
            return "Legend"
        end
        if ld.is_infinite_tower == true or tostring(ld.id or ""):lower():find("mansion", 1, true) then
            state.latchedMatchMode = "Mansion"
            return "Mansion"
        end
        if ld.is_infinite == true or ld.is_story == true or tostring(ld.id or ""):lower():find("infinite", 1, true) then
            state.latchedMatchMode = "Story"
            return "Story"
        end
    end
    state.latchedMatchMode = (cfg and cfg.ModeKind) or "Story"
    return state.latchedMatchMode
end

local function detectMatchVictory(resultsGui)
    local dataFolder = workspace:FindFirstChild("_DATA")
    if dataFolder then
        for _, key in ipairs({ "Victory", "Won", "IsVictory" }) do
            local v = readValue(dataFolder, key, nil)
            if type(v) == "boolean" then
                return v
            end
        end
    end
    local data = loadGameData()
    if data.Loader and type(data.Loader.load_client_service) == "function" then
        local okG, gsc = pcall(data.Loader.load_client_service, nil, "GUIService")
        local rui = okG and type(gsc) == "table" and gsc.results_ui
        if type(rui) == "table" then
            for _, k in ipairs({ "settings", "data", "last_result", "result" }) do
                if type(rui[k]) == "table" and type(rui[k].victory) == "boolean" then
                    return rui[k].victory
                end
            end
        end
    end
    if resultsGui then
        for _, d in ipairs(resultsGui:GetDescendants()) do
            if d:IsA("TextLabel") and d.Visible then
                local low = tostring(d.Text or ""):gsub("<[^>]+>", ""):lower()
                if low:find("victory", 1, true) or low:find("stage clear", 1, true) or low:find("you won", 1, true) then
                    return true
                elseif low:find("defeat", 1, true) or low:find("game over", 1, true) or low:find("you lost", 1, true) then
                    return false
                end
            end
        end
    end
    return nil
end

function AutoMain.GetDailyResetDayKey()
    return getDailyResetDayKey()
end

function AutoMain.IsDailyChallengeClearedToday()
    return isDailyChallengeClearedToday()
end

function AutoMain.IsNormalChallengeCleared()
    return isNormalChallengeClearedCurrent()
end

local function isModeEnabled(cfg, kind)
    if type(cfg) ~= "table" then return false end
    local map = type(cfg.ModeAutoJoin) == "table" and cfg.ModeAutoJoin or {}
    if kind == "DailyChallenge" then
        return cfg.AutoDailyChallenge == true
            or map.DailyChallenge == true
            or (cfg.AutoJoin == true and cfg.ModeKind == "DailyChallenge")
    elseif kind == "Challenge" then
        return cfg.AutoChallenge == true
            or map.Challenge == true
            or (cfg.AutoJoin == true and cfg.ModeKind == "Challenge")
    end
    return map[kind] == true or (cfg.AutoJoin == true and cfg.ModeKind == kind)
end

local function buildEffectiveCfgForMode(cfg, kind)
    local eff = deepCopy(cfg)
    eff.ModeKind = kind
    local targets = type(cfg.ModeTargets) == "table" and cfg.ModeTargets or {}
    local saved = targets[kind]
    if type(saved) == "table" and kind ~= cfg.ModeKind then
        for tk, tv in pairs(saved) do
            eff[tk] = deepCopy(tv)
        end
    end
    if kind == "DailyChallenge" then
        local jm = tostring(cfg.DailyJoinMode or "Global")
        if jm == "Find Match" then
            eff.FindMatch = true
        elseif jm == "Own Pod (Friends)" then
            eff.FindMatch = false
            eff.FriendsOnly = true
        elseif jm == "Own Pod (Public)" then
            eff.FindMatch = false
            eff.FriendsOnly = false
        end
    elseif kind == "Challenge" then
        local jm = tostring(cfg.ChallengeJoinMode or "Global")
        if jm == "Find Match" then
            eff.FindMatch = true
        elseif jm == "Own Pod (Friends)" then
            eff.FindMatch = false
            eff.FriendsOnly = true
        elseif jm == "Own Pod (Public)" then
            eff.FindMatch = false
            eff.FriendsOnly = false
        end
    end
    return eff
end

local function evaluateModeStates(cfg)
    local readyMap = {}
    local reasons = {}

    if isModeEnabled(cfg, "DailyChallenge") then
        if isDailyChallengeClearedToday() then
            readyMap.DailyChallenge = false
            reasons.DailyChallenge = "Cleared today (resets 07:00 TH)"
        else
            readyMap.DailyChallenge = true
            reasons.DailyChallenge = "Ready"
        end
    end

    if isModeEnabled(cfg, "Challenge") then
        if cfg.ChallengeOncePerReset ~= false and isNormalChallengeClearedCurrent() then
            readyMap.Challenge = false
            reasons.Challenge = "Cleared this reset"
        else
            readyMap.Challenge = true
            reasons.Challenge = "Ready"
        end
    end

    if isModeEnabled(cfg, "Portal") then
        local pCfg = buildEffectiveCfgForMode(cfg, "Portal")
        local portal = pickOwnedPortal(pCfg)
        if portal then
            readyMap.Portal = true
            reasons.Portal = portal.name .. " T" .. tostring(portal.tier)
        else
            readyMap.Portal = false
            reasons.Portal = "No matching portal"
        end
    end

    for _, kind in ipairs({ "Raid", "Artifact", "Legend", "Mansion", "Story" }) do
        if isModeEnabled(cfg, kind) then
            local eCfg = buildEffectiveCfgForMode(cfg, kind)
            local lid = resolveLevelId(eCfg)
            if lid and lid ~= "" then
                readyMap[kind] = true
                reasons[kind] = tostring(lid)
            else
                readyMap[kind] = false
                reasons[kind] = "Missing target"
            end
        end
    end

    return readyMap, reasons
end

local function publishMainReadiness(readyMap)
    if type(ENV) ~= "table" then return end
    if type(ENV._AA_MODE_READY) ~= "table" then ENV._AA_MODE_READY = {} end
    local now = os.clock()
    for modeKey, prioName in pairs(MODE_TO_PRIO_NAME) do
        if readyMap and readyMap[modeKey] == true then
            ENV._AA_MODE_READY[prioName] = now
        else
            ENV._AA_MODE_READY[prioName] = nil
        end
    end
end

local function getOrderedPriorityList()
    if type(ENV) == "table" and type(ENV._AA_JOIN_PRIORITY) == "table" and #ENV._AA_JOIN_PRIORITY > 0 then
        return ENV._AA_JOIN_PRIORITY
    end
    return DEFAULT_JOIN_PRIORITY
end

local function selectPriorityWinner(cfg, includeExternalYield)
    local readyMap, reasons = evaluateModeStates(cfg)
    publishMainReadiness(readyMap)

    local order = getOrderedPriorityList()
    local now = os.clock()
    local extReady = (type(ENV) == "table" and type(ENV._AA_MODE_READY) == "table") and ENV._AA_MODE_READY or {}
    local seen = {}

    for _, prioName in ipairs(order) do
        local mk = PRIO_NAME_TO_MODE[prioName]
        if mk then
            seen[mk] = true
            if readyMap[mk] == true then
                return mk, nil, readyMap, reasons
            end
        elseif includeExternalYield then
            local ts = extReady[prioName]
            if type(ts) == "number" and (now - ts) <= 6.0 then
                return nil, prioName, readyMap, reasons
            end
        end
    end

    for mk, isRdy in pairs(readyMap) do
        if not seen[mk] and isRdy == true then
            return mk, nil, readyMap, reasons
        end
    end
    return nil, nil, readyMap, reasons
end

function AutoMain.IsAnyJoinEnabled(userCfg)
    local cfg = userCfg and mergeConfig(userCfg) or state.cfg or DEFAULT_CONFIG
    if cfg.AutoJoinOtherPortals == true then return true end
    for mk in pairs(MODE_TO_PRIO_NAME) do
        if isModeEnabled(cfg, mk) then return true end
    end
    return false
end

function AutoMain.GetEffectiveTarget(userCfg, kind)
    local cfg = userCfg and mergeConfig(userCfg) or state.cfg or DEFAULT_CONFIG
    local mk = kind or cfg.ModeKind or "Story"
    return buildEffectiveCfgForMode(cfg, mk)
end

function AutoMain.GetActiveQueueSummary(userCfg)
    local cfg = userCfg and mergeConfig(userCfg) or state.cfg or DEFAULT_CONFIG
    local winner, yieldedTo, readyMap, reasons = selectPriorityWinner(cfg, false)
    local queue = {}
    local order = getOrderedPriorityList()
    local seen = {}
    for _, prioName in ipairs(order) do
        local mk = PRIO_NAME_TO_MODE[prioName]
        if mk and isModeEnabled(cfg, mk) then
            seen[mk] = true
            table.insert(queue, {
                mode = mk,
                label = prioName,
                ready = readyMap[mk] == true,
                reason = reasons[mk] or "",
                winner = (winner == mk),
            })
        end
    end
    for mk in pairs(MODE_TO_PRIO_NAME) do
        if not seen[mk] and isModeEnabled(cfg, mk) then
            table.insert(queue, {
                mode = mk,
                label = MODE_TO_PRIO_NAME[mk] or mk,
                ready = readyMap[mk] == true,
                reason = reasons[mk] or "",
                winner = (winner == mk),
            })
        end
    end
    return {
        winner = winner,
        yieldedTo = yieldedTo,
        queue = queue,
        dailyCleared = isDailyChallengeClearedToday(),
        normalChallengeCleared = isNormalChallengeClearedCurrent(),
    }
end

local function lobbyRootForKind(kind)
    if kind == "Story" then
        return workspace:FindFirstChild("_LOBBIES") and workspace._LOBBIES:FindFirstChild("Story")
    elseif kind == "Legend" then
        local maps = workspace:FindFirstChild("_MAPS") and workspace._MAPS:FindFirstChild("Maps")
        if maps and #maps:GetChildren() > 0 then
            return maps
        end
        return workspace:FindFirstChild("_LOBBIES") and workspace._LOBBIES:FindFirstChild("Story")
    elseif kind == "Raid" then
        return workspace:FindFirstChild("_RAID") and workspace._RAID:FindFirstChild("Raid")
    elseif kind == "Challenge" then
        return workspace:FindFirstChild("_CHALLENGES") and workspace._CHALLENGES:FindFirstChild("Challenges")
    elseif kind == "DailyChallenge" then
        return workspace:FindFirstChild("_CHALLENGES") and workspace._CHALLENGES:FindFirstChild("DailyChallenge")
    elseif kind == "PortalLobby" then
        return workspace:FindFirstChild("_PORTALS") and workspace._PORTALS:FindFirstChild("Lobbies")
    end
    return nil
end

local function findEmptyLobby(kind)
    local root = lobbyRootForKind(kind)
    if not root then return nil end
    local candidates = {}
    for _, lobby in ipairs(root:GetChildren()) do
        if lobby:IsA("Model") then
            local locked = readValue(lobby, "Locked", false)
            local active = readValue(lobby, "Active", false)
            local tp = readValue(lobby, "Teleporting", false)
            local owner = readValue(lobby, "Owner", nil)
            if not locked and not active and not tp and owner == nil then
                table.insert(candidates, lobby)
            end
        end
    end
    table.sort(candidates, function(a, b) return a.Name < b.Name end)
    return candidates[1]
end

local function findOwnedPortalLobbyName(data)
    local lsc = data and data.LobbyServiceClient
    if type(lsc) == "table" and type(lsc.current_lobby) == "string" and lsc.current_lobby ~= "" then
        local mdl = lsc.current_lobby_model
        if mdl == nil or (typeof(mdl) == "Instance" and mdl.Parent ~= nil and readValue(mdl, "Teleporting", false) ~= true) then
            return lsc.current_lobby
        end
    end
    local root = lobbyRootForKind("PortalLobby")
    if root then
        for _, lob in ipairs(root:GetChildren()) do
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

local function act(cfg, label, remote, ...)
    state.status = label
    if cfg.DryRun then
        return true, "dry_run"
    end
    local ok, r1, r2 = invokeRemote(remote, ...)
    if not ok then
        state.lastError = tostring(r1)
    end
    return ok, r1, r2
end

local function joinNormalPod(cfg, remotes, kind, levelId)
    if cfg.FindMatch then
        return act(cfg, "Matchmaking: " .. tostring(levelId), remotes.Matchmaking, levelId)
    end
    if state.joinedLobby ~= nil then
        local expectedRoot = lobbyRootForKind(kind)
        if not state.joinedLobby.Parent or (expectedRoot and state.joinedLobby.Parent ~= expectedRoot) then
            if state.joinedLobby.Parent then
                pcall(invokeRemote, remotes.LeaveLobby, state.joinedLobby.Name)
            end
            state.joinedLobby = nil
            state.lockedLevel = nil
        end
    end
    local lobby = (state.joinedLobby and state.joinedLobby.Parent) and state.joinedLobby or findEmptyLobby(kind)
    if not lobby then
        state.status = "Waiting empty " .. tostring(kind) .. " pod"
        return false
    end
    if cfg.DryRun then
        local reqOwner = readValue(lobby, "requires_owner", true)
        if not reqOwner then
            state.status = "DryRun: Join " .. lobby.Name .. " (" .. tostring(kind) .. ")"
        elseif cfg.AutoStartLobby then
            state.status = "DryRun: " .. lobby.Name .. " -> Lock " .. tostring(levelId) .. " -> Start"
        else
            state.status = "DryRun: " .. lobby.Name .. " -> Lock " .. tostring(levelId)
        end
        return true
    end
    if state.joinedLobby ~= lobby then
        local ok = act(cfg, "Join " .. lobby.Name, remotes.JoinLobby, lobby.Name)
        if not ok then return false end
        state.joinedLobby = lobby
        task.wait(0.45)
    end
    local reqOwner = readValue(lobby, "requires_owner", true)
    if reqOwner and state.lockedLevel ~= levelId then
        local diff = cfg.Difficulty or "Normal"
        local ok = act(cfg, "Lock " .. tostring(levelId), remotes.LockLevel, lobby.Name, levelId, cfg.FriendsOnly == true, diff)
        if not ok then return false end
        state.lockedLevel = levelId
        task.wait(0.45)
    end
    if reqOwner and cfg.AutoStartLobby then
        writeLastJoinHint(kind, (kind == "Challenge") and getNormalChallengeKey() or nil)
        return act(cfg, "Start " .. lobby.Name, remotes.StartGame, lobby.Name)
    elseif cfg.FindMatch then
        -- Matchmaking handled above
    else
        writeLastJoinHint(kind, (kind == "Challenge") and getNormalChallengeKey() or nil)
    end
    return true
end

local ARTIFACT_GRADE_RANK = {
    ["F"] = 1, ["E-"] = 2, ["E"] = 3, ["E+"] = 4,
    ["D-"] = 5, ["D"] = 6, ["D+"] = 7,
    ["C-"] = 8, ["C"] = 9, ["C+"] = 10,
    ["B-"] = 11, ["B"] = 12, ["B+"] = 13,
    ["A-"] = 14, ["A"] = 15, ["A+"] = 16,
    ["S-"] = 17, ["S"] = 18, ["S+"] = 19,
    ["SS"] = 20, ["SS+"] = 21, ["SSS"] = 22,
}

local function artifactGradeRank(g)
    return ARTIFACT_GRADE_RANK[tostring(g or ""):upper()] or 0
end

local function fetchActiveArtifactStages(remotes)
    if state.cachedActiveArtifacts and os.clock() < (state.cachedActiveArtifactsAt or 0) + 60 then
        return state.cachedActiveArtifacts
    end
    if not remotes or not remotes.GetCurrentArtifacts then return nil end
    local ok, res = invokeRemote(remotes.GetCurrentArtifacts)
    if ok and type(res) == "table" then
        state.cachedActiveArtifacts = res
        state.cachedActiveArtifactsAt = os.clock()
        return res
    end
    return state.cachedActiveArtifacts
end

function AutoMain.GetActiveArtifactStages()
    local res = fetchActiveArtifactStages(getRemotes())
    if type(res) ~= "table" then return nil end
    local nowSec = os.time()
    local endsAt = tonumber(res.ends_at) or 0
    return {
        worldIds = type(res.world_ids) == "table" and res.world_ids or {},
        bonusWorldIds = type(res.bonus_world_ids) == "table" and res.bonus_world_ids or {},
        endsAt = endsAt,
        remainingSec = math.max(0, endsAt - nowSec),
    }
end

local function hasArtifactGradeOrBetter(targetGrade)
    local req = artifactGradeRank(targetGrade)
    if req <= 0 then return false end
    local sess = getSession()
    local inv = sess and sess.inventory and sess.inventory.inventory_profile_data
    if type(inv) ~= "table" or type(inv.unique_items) ~= "table" then return false end
    for _, it in ipairs(inv.unique_items) do
        local ad = type(it) == "table" and type(it._unique_item_data) == "table" and it._unique_item_data._unique_artifact_data
        if type(ad) == "table" and artifactGradeRank(ad.g) >= req then
            return true, tostring(it.item_id or ""), tostring(ad.g or "")
        end
    end
    return false
end

local function stepLobbyArtifacts(cfg, remotes)
    if not cfg.AutoDeleteArtifacts then return false end
    if os.clock() < (state.nextArtifactDeleteAt or 0) then return false end
    local cutoff = artifactGradeRank(cfg.ArtifactDeleteUnderGrade or "B-")
    if cutoff <= 1 then return false end
    local sess = getSession()
    local inv = sess and sess.inventory and sess.inventory.inventory_profile_data
    if type(inv) ~= "table" or type(inv.unique_items) ~= "table" then return false end

    -- Collect equipped artifact UUIDs so we NEVER delete an equipped artifact
    local equipped = {}
    local cpd = sess.collection and sess.collection.collection_profile_data
    if type(cpd) == "table" and type(cpd.owned_units) == "table" then
        for _, u in pairs(cpd.owned_units) do
            if type(u) == "table" then
                local aid = u._artifact or u.artifact or (type(u._unique_data) == "table" and u._unique_data._artifact)
                if type(aid) == "string" and aid ~= "" then equipped[aid] = true end
            end
        end
    end

    local toDelete = {}
    for _, it in ipairs(inv.unique_items) do
        local uuid = type(it) == "table" and tostring(it.uuid or "") or ""
        local ad = type(it) == "table" and type(it._unique_item_data) == "table" and it._unique_item_data._unique_artifact_data
        if uuid ~= "" and type(ad) == "table" and not equipped[uuid] and not state.deletedUuids[uuid] then
            local rk = artifactGradeRank(ad.g)
            if rk > 0 and rk < cutoff then
                table.insert(toDelete, uuid)
                if #toDelete >= 25 then break end
            end
        end
    end
    if #toDelete == 0 then
        state.nextArtifactDeleteAt = os.clock() + 10
        return false
    end
    state.nextArtifactDeleteAt = os.clock() + 3.0
    for _, u in ipairs(toDelete) do state.deletedUuids[u] = true end
    if remotes.DeleteItems then
        act(cfg, "Delete " .. tostring(#toDelete) .. " Artifacts (<" .. tostring(cfg.ArtifactDeleteUnderGrade) .. ")", remotes.DeleteItems, toDelete)
    elseif remotes.DeleteItem then
        act(cfg, "Delete Artifact (<" .. tostring(cfg.ArtifactDeleteUnderGrade) .. ")", remotes.DeleteItem, toDelete[1])
    end
    return true
end

local function stepLobbyPortals(cfg, remotes)
    if cfg.AutoDeletePortals and os.clock() >= state.nextPortalDeleteAt then
        local maxDel = tonumber(cfg.PortalDeleteMaxTier) or 0
        local filter = tostring(cfg.PortalDeleteFilter or ""):lower()
        local keepMin = math.max(0, math.floor(tonumber(cfg.PortalDeleteKeepMin) or 0))
        if maxDel > 0 or filter ~= "" then
            local portals = getOwnedPortals()
            local candidates = {}
            for _, p in ipairs(portals) do
                local tierMatch = (maxDel > 0 and p.tier > 0 and p.tier <= maxDel)
                local filterMatch = (filter ~= "" and (p.itemId:lower():find(filter, 1, true) ~= nil or p.name:lower():find(filter, 1, true) ~= nil))
                if (maxDel > 0 and filter ~= "" and tierMatch and filterMatch)
                    or (maxDel > 0 and filter == "" and tierMatch)
                    or (maxDel <= 0 and filter ~= "" and filterMatch) then
                    table.insert(candidates, p)
                end
            end
            -- Sort lowest tier first so if keepMin > 0 we keep the highest tiers
            table.sort(candidates, function(a, b) return a.tier < b.tier end)
            local canDelCount = #candidates - keepMin
            if canDelCount > 0 then
                local batch = {}
                for i = 1, math.min(canDelCount, 20) do
                    local p = candidates[i]
                    state.deletedUuids[p.uuid] = true
                    table.insert(batch, p.uuid)
                end
                state.nextPortalDeleteAt = os.clock() + 2.0
                if remotes.DeleteItems and #batch > 1 then
                    act(cfg, "Delete " .. tostring(#batch) .. " Portals", remotes.DeleteItems, batch)
                else
                    act(cfg, "Delete Portal T" .. tostring(candidates[1].tier), remotes.DeleteItem, batch[1])
                end
                return true
            end
        end
    end

    if stepLobbyArtifacts(cfg, remotes) then return true end

    if cfg.AutoJoinOtherPortals and os.clock() >= state.nextJoinAt then
        local root = lobbyRootForKind("PortalLobby")
        if root then
            local minT = tonumber(cfg.JoinMinTier) or 0
            local maxT = tonumber(cfg.JoinMaxTier) or 0
            local list = {}
            for _, lobby in ipairs(root:GetChildren()) do
                local active = readValue(lobby, "Active", false)
                local locked = readValue(lobby, "Locked", false)
                local friendsOnly = readValue(lobby, "FriendsOnly", false)
                local owner = readValue(lobby, "Owner", nil)
                local tier = tonumber(readValue(lobby, "portal_depth", 0)) or 0
                local inRange = (minT <= 0 or tier >= minT) and (maxT <= 0 or tier <= maxT)
                if active and not locked and not friendsOnly and owner ~= LocalPlayer and inRange then
                    table.insert(list, { lobby = lobby, tier = tier })
                end
            end
            table.sort(list, function(a, b)
                if cfg.JoinHighestFirst ~= false then return a.tier > b.tier end
                return a.tier < b.tier
            end)
            if list[1] then
                state.nextJoinAt = os.clock() + math.max(1.5, tonumber(cfg.RetryDelay) or 4)
                act(cfg, "Join Portal T" .. tostring(list[1].tier), remotes.JoinLobby, list[1].lobby.Name)
                return true
            end
        end
    end
    return false
end

local function stepLobbyJoin(cfg, remotes)
    do
        local envTbl = _G
        if type(getgenv) == "function" then
            local okG, g = pcall(getgenv)
            if okG and type(g) == "table" then envTbl = g end
        end
        if envTbl._AMISC_QUESTS_PENDING == true then
            state.status = "Waiting for Quests & Rewards"
            return
        end
    end

    if cfg.AutoClaimClearRewards and not state.matchFlags.claimedClear then
        local lvlId = tostring(cfg.ArtifactRewardLevelId or "")
        if lvlId ~= "" and type(cfg.ArtifactRewardIds) == "table" and #cfg.ArtifactRewardIds > 0 then
            state.matchFlags.claimedClear = true
            for _, rid in ipairs(cfg.ArtifactRewardIds) do
                act(cfg, "Claim Clear Reward", remotes.ClaimClear, lvlId, cfg.ArtifactRewardDifficulty or "Hard", rid)
                task.wait(0.15)
            end
        end
    end

    local data = loadGameData()
    if data and data.Loader and data.Loader.IsArenaLobby == true then
        -- Inside Heaven's Stadium Lobby: publish Main readiness for priority coordination, but don't touch Main Lobby pods
        local readyMap = evaluateModeStates(cfg)
        publishMainReadiness(readyMap)
        state.status = "In Heaven's Stadium Lobby"
        return
    end

    local winnerKind, yieldedTo, readyMap, reasons = selectPriorityWinner(cfg, true)

    if stepLobbyPortals(cfg, remotes) then return end

    if yieldedTo then
        state.status = "Yielded to " .. tostring(yieldedTo)
        return
    end
    if type(ENV) == "table" and ENV._AS_PRIORITY_JOIN == true and winnerKind ~= "DailyChallenge" and winnerKind ~= "Challenge" then
        state.status = "Yielded to Summer Hunt"
        return
    end

local function hasAnyReadyOtherThan(readyMap, excludedKey)
    for k, v in pairs(readyMap or {}) do
        if k ~= excludedKey and v == true then
            return true
        end
    end
    return false
end

    if not winnerKind then
        if isModeEnabled(cfg, "DailyChallenge") and readyMap.DailyChallenge == false and not hasAnyReadyOtherThan(readyMap, "DailyChallenge") then
            state.status = reasons.DailyChallenge or "Daily Challenge cleared today (resets 07:00 TH)"
        elseif isModeEnabled(cfg, "Challenge") and readyMap.Challenge == false and not hasAnyReadyOtherThan(readyMap, "Challenge") then
            state.status = reasons.Challenge or "Challenge cleared this reset"
        elseif isModeEnabled(cfg, "Portal") and readyMap.Portal == false then
            state.status = reasons.Portal or "No matching portal in inventory"
        end
        return
    end

    if not cfg.DryRun and os.clock() < state.nextJoinAt then return end
    if not cfg.DryRun then
        state.nextJoinAt = os.clock() + math.max(1.5, tonumber(cfg.RetryDelay) or 4)
    end

    local kind = winnerKind
    local joinCfg = buildEffectiveCfgForMode(cfg, kind)

    -- Auto Team Swap before joining any mode (via AutoExtras)
    local aex = type(ENV) == "table" and ENV._AEX_ENGINE or nil
    if type(aex) == "table" and type(aex.EnsureTeamForMode) == "function" then
        local modeLabelMap = {
            Story = "Story", Legend = "Legend Stages", Raid = "Raid",
            Artifact = "Artifact Stage", Mansion = "Infinity Mansion",
            Challenge = "Challenge", DailyChallenge = "Daily Challenge",
            Portal = "Portals",
        }
        pcall(aex.EnsureTeamForMode, modeLabelMap[kind] or kind)
    end

    writeLastJoinHint(kind, (kind == "Challenge") and getNormalChallengeKey() or nil)

    if kind == "Mansion" then
        local room = tonumber(joinCfg.MansionRoom) or 1
        if joinCfg.JoinLastRoom then
            room = findFurthestMansionRoom() or room
        end
        local diff = joinCfg.MansionDifficulty or "Hard"
        if joinCfg.FindMatch then
            local data = loadGameData()
            local itc = data.InfiniteTowerServiceCore
            if itc and type(itc.make_room_id) == "function" then
                local okId, roomId = pcall(itc.make_room_id, room, diff)
                if okId and roomId then
                    act(joinCfg, "Mansion Match R" .. tostring(room), remotes.Matchmaking, roomId)
                    return
                end
            end
        end
        act(joinCfg, "Start Mansion R" .. tostring(room), remotes.Mansion, room, diff)
        return
    elseif kind == "Portal" then
        local ownedLobby = findOwnedPortalLobbyName(data)
        if ownedLobby then
            if joinCfg.AutoStartLobby ~= false then
                act(joinCfg, "Start Portal " .. tostring(ownedLobby), remotes.StartGame, ownedLobby)
            else
                state.status = "Portal lobby ready (waiting start)"
            end
            return
        end
        local portal = pickOwnedPortal(joinCfg)
        if not portal then
            state.status = "No matching portal in inventory"
            return
        end
        local openLabel = "Open " .. tostring(portal.name) .. " T" .. tostring(portal.tier)
        if joinCfg.FriendsOnly then
            act(joinCfg, openLabel, remotes.UsePortal, portal.uuid, { friends_only = true })
        else
            act(joinCfg, openLabel, remotes.UsePortal, portal.uuid)
        end
        if not joinCfg.DryRun and joinCfg.AutoStartLobby ~= false then
            for _ = 1, 10 do
                task.wait(0.25)
                ownedLobby = findOwnedPortalLobbyName(data)
                if ownedLobby then break end
            end
            if ownedLobby then
                act(joinCfg, "Start Portal " .. tostring(ownedLobby), remotes.StartGame, ownedLobby)
            end
        end
        return
    elseif kind == "Artifact" then
        if joinCfg.ArtifactStopOnGrade then
            local got, _, gotGrade = hasArtifactGradeOrBetter(joinCfg.ArtifactStopGrade or "SSS")
            if got then
                state.status = "Artifact Goal Reached (" .. tostring(gotGrade) .. ")"
                return
            end
        end
        local levelId = resolveLevelId(joinCfg)
        if (not levelId or levelId == "" or joinCfg.ArtifactAutoSelectActive ~= false) then
            local active = AutoMain.GetActiveArtifactStages()
            if active and type(active.worldIds) == "table" and #active.worldIds > 0 then
                local isCurrentActive = false
                for _, wid in ipairs(active.worldIds) do
                    if wid == levelId then isCurrentActive = true; break end
                end
                if not isCurrentActive then
                    levelId = active.worldIds[1]
                end
            end
        end
        if not levelId then
            state.status = "Missing Artifact LevelId"
            return
        end
        if joinCfg.FindMatch then
            act(joinCfg, "Artifact Matchmaking", remotes.Matchmaking, levelId)
        else
            local ownedLobby = findOwnedPortalLobbyName(data)
            if ownedLobby then
                if joinCfg.AutoStartLobby ~= false then
                    act(joinCfg, "Start Artifact " .. tostring(ownedLobby), remotes.StartGame, ownedLobby)
                else
                    state.status = "Artifact lobby ready (waiting start)"
                end
                return
            end
            act(joinCfg, "Open Artifact", remotes.OpenArtifact, levelId, { difficulty = "Hard", friends_only = joinCfg.FriendsOnly == true })
            if not joinCfg.DryRun and joinCfg.AutoStartLobby ~= false then
                for _ = 1, 10 do
                    task.wait(0.25)
                    ownedLobby = findOwnedPortalLobbyName(data)
                    if ownedLobby then break end
                end
                if ownedLobby then
                    act(joinCfg, "Start Artifact " .. tostring(ownedLobby), remotes.StartGame, ownedLobby)
                end
            end
        end
        return
    elseif kind == "Challenge" or kind == "DailyChallenge" then
        local cid = (kind == "DailyChallenge") and "__DAILY_CHALLENGE" or "__NORMAL_CHALLENGE"
        joinNormalPod(joinCfg, remotes, kind, cid)
        return
    end

    -- Story / Legend / Raid
    if kind == "Story" and joinCfg.WorldSkip and joinCfg.WorldId and joinCfg.WorldId ~= "" and not state.matchFlags.worldSkipped then
        state.matchFlags.worldSkipped = true
        act(joinCfg, "World Skip " .. tostring(joinCfg.WorldId), remotes.WorldSkip, joinCfg.WorldId)
        if not joinCfg.DryRun then task.wait(0.4) end
    end

    local levelId = resolveLevelId(joinCfg)
    if not levelId then
        state.status = "Missing LevelId for " .. tostring(kind)
        return
    end
    joinNormalPod(joinCfg, remotes, kind, levelId)
end

local function returnToLobby(cfg, remotes, label)
    local ok = act(cfg, label or "Return Lobby", remotes.BackToLobby)
    if not cfg.DryRun and not ok then
        pcall(function()
            if type(ENV._AP_PREPARE_TELEPORT) == "function" then
                ENV._AP_PREPARE_TELEPORT(15)
            end
            TeleportService:Teleport(LOBBY_PLACE_ID, LocalPlayer)
        end)
    end
end

local function stepInMatch(cfg, remotes)
    local bases = workspace:FindFirstChild("_BASES")
    local wave = AutoMain.GetWave()
    local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local resultsGui = pgui and pgui:FindFirstChild("ResultsUI")
    local resultsOpen = false
    if resultsGui then
        if resultsGui:IsA("LayerCollector") then
            resultsOpen = resultsGui.Enabled == true
        elseif resultsGui:IsA("GuiObject") then
            resultsOpen = resultsGui.Visible == true
        end
    end
    local dataFolder = workspace:FindFirstChild("_DATA")
    local gameFin = dataFolder and readValue(dataFolder, "GameFinished", false) == true
    local matchEnded = resultsOpen or gameFin

    -- Reset per-match flags on map change OR Replay in the same server (_BASES persists across Replay!)
    local waveReset = wave <= 1 and (state.matchFlags.lastWave or 0) >= 1 and wave < (state.matchFlags.lastWave or 0)
    local replayStarted = state.matchFlags.wasFinished == true and not matchEnded
    if bases ~= state.mapMarker or replayStarted or waveReset then
        state.mapMarker = bases
        state.matchFlags = {}
        state.latchedMatchMode = nil
        state.latchedChallengeKey = nil
    end
    state.matchFlags.lastWave = wave

    local currentMatchMode = detectCurrentMatchMode(cfg)
    local inChallengeMatch = (currentMatchMode == "DailyChallenge" or currentMatchMode == "Challenge")

    if not inChallengeMatch then
        if cfg.VoteLoseAtWave and wave > 0 and wave >= (tonumber(cfg.VoteLoseWave) or 15) and not state.matchFlags.votedLose then
            state.matchFlags.votedLose = true
            act(cfg, "Vote Lose @ W" .. tostring(wave), remotes.VoteLose, true)
        end

        if cfg.AutoLeaveAtWave and wave > 0 and wave >= (tonumber(cfg.LeaveWave) or 20) and not state.matchFlags.leftWave then
            state.matchFlags.leftWave = true
            returnToLobby(cfg, remotes, "Leave @ W" .. tostring(wave))
            return
        end
    end

    if not matchEnded then
        state.matchFlags.gameFinAt = nil
        return
    end

    state.matchFlags.wasFinished = true
    local now = os.clock()
    if gameFin and not state.matchFlags.gameFinAt then
        state.matchFlags.gameFinAt = now
    end

    -- Wait until ResultsUI opens (or 1.8s after GameFinished) so votes aren't dropped during end-of-match cutscene,
    -- and retry on a cooldown while the end screen stays open instead of locking out after one attempt.
    local readyForVote = resultsOpen or (gameFin and (now - (state.matchFlags.gameFinAt or now)) >= 1.8)
    if not readyForVote then
        return
    end

    -- Wait for AutoWebhook to finish posting before teleporting/replaying (prevents intermittent dropped webhooks)
    if not state.matchFlags.readyVoteAt then
        state.matchFlags.readyVoteAt = now
    end
    if type(ENV) == "table" and ENV._AW_ENABLED == true and ENV._AW_SENT_THIS_MATCH ~= true then
        if (now - state.matchFlags.readyVoteAt) < 4.5 then
            state.status = "Waiting webhook..."
            return
        end
    end

    -- Daily Challenge gives rewards once per server day (resets 07:00 TH / 00:00 UTC):
    -- Victory -> mark today cleared + return to lobby (after ~2s so webhook fires cleanly).
    -- Defeat  -> do NOT mark cleared + return to lobby so Lobby auto-join can Find Match again.
    if currentMatchMode == "DailyChallenge" or isInDailyChallengeMatch(cfg) then
        if not state.matchFlags.dailyEndedAt then
            state.matchFlags.dailyEndedAt = now
        end
        local outcome = detectMatchVictory(resultsGui)
        if outcome == true and not state.matchFlags.dailyVictoryChecked then
            state.matchFlags.dailyVictoryChecked = true
            state.matchFlags.dailyClearedAt = now
            markDailyChallengeClearedToday()
        elseif outcome == false and not state.matchFlags.dailyDefeatChecked then
            state.matchFlags.dailyDefeatChecked = true
            state.matchFlags.dailyDefeatAt = now
        end

        if state.matchFlags.dailyVictoryChecked or isDailyChallengeClearedToday() then
            local clearedAt = state.matchFlags.dailyClearedAt or state.matchFlags.dailyEndedAt or now
            if (now - clearedAt) < 2.0 then
                state.status = "Daily Cleared (waiting webhook)"
                return
            end
            if (now - (state.matchFlags.lastVoteAt or 0)) >= 4.0 then
                state.matchFlags.lastVoteAt = now
                returnToLobby(cfg, remotes, "Daily Cleared -> Lobby")
            end
            return
        elseif state.matchFlags.dailyDefeatChecked then
            local defeatAt = state.matchFlags.dailyDefeatAt or state.matchFlags.dailyEndedAt or now
            if (now - defeatAt) < 2.0 then
                state.status = "Daily Defeat (waiting webhook)"
                return
            end
            if (now - (state.matchFlags.lastVoteAt or 0)) >= 4.0 then
                state.matchFlags.lastVoteAt = now
                returnToLobby(cfg, remotes, "Daily Defeat -> Lobby")
            end
            return
        elseif (now - (state.matchFlags.dailyEndedAt or now)) < 2.5 then
            state.status = "Daily Ended (checking result)"
            return
        else
            if (now - (state.matchFlags.lastVoteAt or 0)) >= 4.0 then
                state.matchFlags.lastVoteAt = now
                returnToLobby(cfg, remotes, "Daily Ended -> Lobby")
            end
            return
        end
    end

    -- Normal Challenge handling: mark current reset cleared on victory and return to lobby if falling back to another mode
    if currentMatchMode == "Challenge" or isInNormalChallengeMatch() then
        local outcome = detectMatchVictory(resultsGui)
        if outcome == true and not state.matchFlags.normalChallengeChecked then
            state.matchFlags.normalChallengeChecked = true
            state.matchFlags.normalClearedAt = now
            markNormalChallengeClearedCurrent(state.latchedChallengeKey)
        elseif outcome == false and not state.matchFlags.normalChallengeDefeatAt then
            state.matchFlags.normalChallengeDefeatAt = now
        end
        local hasFallbackMode = isModeEnabled(cfg, "Story") or isModeEnabled(cfg, "Legend")
            or isModeEnabled(cfg, "Raid") or isModeEnabled(cfg, "Mansion")
            or isModeEnabled(cfg, "Portal") or isModeEnabled(cfg, "Artifact")
        if hasFallbackMode or cfg.ChallengeOncePerReset ~= false or cfg.AutoLeave then
            local refAt = state.matchFlags.normalClearedAt or state.matchFlags.normalChallengeDefeatAt or now
            if not state.matchFlags.normalEndedAt then
                state.matchFlags.normalEndedAt = now
                refAt = now
            end
            if (now - refAt) < 2.0 then
                state.status = outcome == true and "Challenge Cleared (waiting webhook)" or "Challenge Ended (waiting)"
                return
            end
            if (now - (state.matchFlags.lastVoteAt or 0)) >= 4.0 then
                state.matchFlags.lastVoteAt = now
                returnToLobby(cfg, remotes, outcome == true and "Challenge Cleared -> Lobby" or "Challenge -> Lobby")
            end
            return
        end
    end

    if type(ENV) == "table" and ENV._AS_WANT_RETURN_LOBBY == true then
        if (now - (state.matchFlags.lastVoteAt or 0)) >= 4.0 then
            state.matchFlags.lastVoteAt = now
            returnToLobby(cfg, remotes, "Summer Weather -> Lobby")
        end
        return
    end

    -- Before repeating in-server (Replay / Next Story / Room), check if a higher-priority mode just became due (e.g. Daily Reset at 07:00 TH)
    do
        local currentPrioName = MODE_TO_PRIO_NAME[currentMatchMode]
        local order = getOrderedPriorityList()
        local myRank = nil
        if currentPrioName then
            for idx, nm in ipairs(order) do
                if nm == currentPrioName then myRank = idx; break end
            end
        end
        if myRank then
            local highMode = nil
            for idx = 1, myRank - 1 do
                local nm = order[idx]
                if nm == "Daily Challenge" and isModeEnabled(cfg, "DailyChallenge") and not isDailyChallengeClearedToday() then
                    highMode = "Daily Challenge"
                    break
                elseif nm == "Challenge" and isModeEnabled(cfg, "Challenge") and cfg.ChallengeOncePerReset ~= false and not isNormalChallengeClearedCurrent() then
                    highMode = "Challenge"
                    break
                end
            end
            if highMode then
                if (now - (state.matchFlags.lastVoteAt or 0)) >= 4.0 then
                    state.matchFlags.lastVoteAt = now
                    returnToLobby(cfg, remotes, highMode .. " Due -> Lobby")
                end
                return
            end
        end
    end

    -- Let AutoEvents handle Dungeon & Heaven's Stadium progression / boosts / heal / replay without AutoMain hijacking it
    do
        local data = loadGameData()
        local ld = data and data.Loader and data.Loader.LevelData
        if type(ld) == "table" and ld._dungeon ~= nil and type(ENV) == "table" and ENV._AEV_AUTO_DUNGEON == true then
            state.status = "Dungeon Match (AutoEvents)"
            return
        end
        if type(ld) == "table" and (ld._heavens_arena_climb == true or ld._heavens_arena_floor ~= nil or ld._heavens_arena_mode ~= nil)
            and type(ENV) == "table" and ENV._AEV_AUTO_STADIUM == true then
            state.status = "Heaven's Stadium (AutoEvents)"
            return
        end
    end

    local leaveDelay = 4.0
    local voteDelay = 2.0
    local matchData = loadGameData()
    local matchLd = matchData and matchData.Loader and matchData.Loader.LevelData
    local inPortalMatch = isInPortalMatch()
    local inMansionMatch = type(matchLd) == "table" and (matchLd._gamemode == "infinite_tower" or matchLd.is_infinite_tower == true)

    if inPortalMatch and cfg.AutoNextPortal then
        local ownerUid = type(matchLd) == "table" and tonumber(matchLd._owner_player_userid) or nil
        if ownerUid and LocalPlayer and ownerUid ~= LocalPlayer.UserId then
            state.status = "Waiting for Portal host..."
            if not state.matchFlags.waitHostSince then
                state.matchFlags.waitHostSince = now
            end
            if cfg.AutoLeave and (now - state.matchFlags.waitHostSince) >= 25.0 and (now - (state.matchFlags.lastVoteAt or 0)) >= leaveDelay then
                state.matchFlags.lastVoteAt = now
                returnToLobby(cfg, remotes, "Host idle -> Lobby")
            end
            return
        end

        state.matchFlags.rejectedPortalUuids = state.matchFlags.rejectedPortalUuids or {}
        state.matchFlags.portalTries = state.matchFlags.portalTries or {}

        local outcome = detectMatchVictory(resultsGui)
        local currentPortalUuid = type(matchLd) == "table" and tostring(matchLd._portal_map_item_uuid or "") or ""
        local exclude = {}
        for u, v in pairs(state.matchFlags.rejectedPortalUuids) do
            if v then exclude[u] = true end
        end
        -- On victory, the current match's portal is consumed by the server; avoid re-voting with it before inventory replicates.
        if outcome == true and currentPortalUuid ~= "" then
            exclude[currentPortalUuid] = true
        end

        local preferUuid = (outcome == false and currentPortalUuid ~= "" and not exclude[currentPortalUuid]) and currentPortalUuid or nil
        local deprioritizeUuid = (outcome == nil and currentPortalUuid ~= "") and currentPortalUuid or nil
        local portal = pickOwnedPortal(cfg, {
            forReplay = true,
            excludeUuids = exclude,
            preferUuid = preferUuid,
            deprioritizeUuid = deprioritizeUuid,
        })
        if portal then
            if (now - (state.matchFlags.lastVoteAt or 0)) >= voteDelay then
                state.matchFlags.lastVoteAt = now
                local tries = (state.matchFlags.portalTries[portal.uuid] or 0) + 1
                state.matchFlags.portalTries[portal.uuid] = tries
                local label = string.format("Next Portal %s T%d", tostring(portal.name), tonumber(portal.tier) or 0)
                local okV, r1 = act(cfg, label, remotes.FinishedVote, "replay", { item_uuid = portal.uuid })
                local rejected = (not okV) or (r1 == false)
                if type(r1) == "string" then
                    local low = r1:lower()
                    if low:find("valid", 1, true) or low:find("error", 1, true) or low:find("host", 1, true) or low:find("group", 1, true) or low:find("invalid", 1, true) then
                        rejected = true
                    end
                end
                if rejected or tries >= 3 then
                    state.matchFlags.rejectedPortalUuids[portal.uuid] = true
                end
            end
        else
            state.status = "No matching same-group portal left"
            if cfg.AutoLeave and (now - (state.matchFlags.lastVoteAt or 0)) >= leaveDelay then
                state.matchFlags.lastVoteAt = now
                returnToLobby(cfg, remotes, "No Portal -> Lobby")
            end
        end
    elseif inMansionMatch and cfg.AutoNextRoom then
        if (now - (state.matchFlags.lastVoteAt or 0)) >= voteDelay then
            state.matchFlags.lastVoteAt = now
            local itc = matchData.InfiniteTowerServiceCore
            if itc and type(itc.get_group_replay_room) == "function" and type(matchLd) == "table" then
                local okG, useGroupReplay = pcall(itc.get_group_replay_room, matchLd, nil)
                if okG and useGroupReplay then
                    act(cfg, "Group Next Room", remotes.FinishedVote, "replay")
                    return
                end
            end
            act(cfg, "Next Mansion Room", remotes.MansionNext)
        end
    elseif cfg.AutoNextStory and not inPortalMatch and not inMansionMatch then
        if (now - (state.matchFlags.lastVoteAt or 0)) >= voteDelay then
            state.matchFlags.lastVoteAt = now
            act(cfg, "Vote Next Story", remotes.FinishedVote, "next_story")
        end
    elseif cfg.AutoReplay and not inPortalMatch then
        if (now - (state.matchFlags.lastVoteAt or 0)) >= voteDelay then
            state.matchFlags.lastVoteAt = now
            act(cfg, "Vote Replay", remotes.FinishedVote, "replay")
        end
    elseif cfg.AutoLeave then
        if (now - (state.matchFlags.lastVoteAt or 0)) >= leaveDelay then
            state.matchFlags.lastVoteAt = now
            returnToLobby(cfg, remotes, "Return Lobby")
        end
    end
end

function AutoMain.Step(userCfg)
    local cfg = userCfg and mergeConfig(userCfg) or state.cfg or DEFAULT_CONFIG
    local remotes = getRemotes()
    if AutoMain.IsLobby() then
        stepLobbyJoin(cfg, remotes)
    else
        state.joinedLobby = nil
        state.lockedLevel = nil
        stepInMatch(cfg, remotes)
    end
end

function AutoMain.SetConfig(userCfg)
    state.cfg = mergeConfig(userCfg)
    return state.cfg
end

function AutoMain.TriggerWorldSkip(worldId)
    local cfg = state.cfg or DEFAULT_CONFIG
    local remotes = getRemotes()
    local target = worldId or cfg.WorldId
    if not target or target == "" then return false, "missing_world" end
    return act(cfg, "World Skip " .. tostring(target), remotes.WorldSkip, target)
end

function AutoMain.TriggerReturnLobby()
    local cfg = state.cfg or DEFAULT_CONFIG
    local remotes = getRemotes()
    return returnToLobby(cfg, remotes, "Manual Return Lobby")
end

function AutoMain.DryCheck(userCfg)
    local cfg = mergeConfig(userCfg or state.cfg)
    local isLobby = AutoMain.IsLobby()
    local winner = selectPriorityWinner(cfg, false)
    local targetCfg = buildEffectiveCfgForMode(cfg, cfg.ModeKind or "Story")
    local levelId, resolvedWorld, resolvedAct = resolveLevelId(targetCfg)
    local portal = pickOwnedPortal(buildEffectiveCfgForMode(cfg, "Portal"))
    local replayPortal = (not isLobby and isInPortalMatch()) and pickOwnedPortal(cfg, { forReplay = true }) or nil
    local furthestRoom = findFurthestMansionRoom()
    return {
        isLobby = isLobby,
        mode = cfg.ModeKind,
        winnerMode = winner,
        levelId = levelId,
        worldId = resolvedWorld or targetCfg.WorldId,
        act = resolvedAct or targetCfg.Act,
        portal = portal,
        replayPortal = replayPortal,
        furthestRoom = furthestRoom,
        wave = AutoMain.GetWave(),
    }
end

function AutoMain.GetStatus()
    local cfg = state.cfg or DEFAULT_CONFIG
    local winner = selectPriorityWinner(cfg, false)
    local targetCfg = buildEffectiveCfgForMode(cfg, winner or cfg.ModeKind or "Story")
    local levelId = resolveLevelId(targetCfg)
    return {
        running = state.running,
        status = state.status,
        lastError = state.lastError,
        isLobby = AutoMain.IsLobby(),
        mode = winner or cfg.ModeKind,
        levelId = levelId,
        lobby = state.joinedLobby and state.joinedLobby.Name or nil,
        wave = AutoMain.GetWave(),
    }
end

function AutoMain.Start(userCfg)
    AutoMain.Stop()
    state.cfg = mergeConfig(userCfg)
    state.running = true
    state.status = AutoMain.IsLobby() and "Lobby Active" or "Match Active"
    state.lastError = nil
    state.nextJoinAt = 0
    state.joinedLobby = nil
    state.lockedLevel = nil
    state.matchFlags = {}

    state.thread = task.spawn(function()
        while state.running do
            local activeCfg = state.cfg or DEFAULT_CONFIG
            local ok, err = pcall(AutoMain.Step, activeCfg)
            if not ok then
                state.lastError = tostring(err)
                state.status = "Error"
                warn("[AutoMain]", err)
            end
            task.wait(math.max(0.15, tonumber(activeCfg.TickRate) or 0.45))
        end
    end)
    return AutoMain
end

function AutoMain.Stop()
    state.running = false
    state.status = "Idle"
    publishMainReadiness({})
    if state.thread then
        pcall(task.cancel, state.thread)
        state.thread = nil
    end
end

if type(getgenv) == "function" then
    pcall(function()
        local g = getgenv()
        if type(g) == "table" then g._AM_ENGINE = AutoMain end
    end)
end

return AutoMain

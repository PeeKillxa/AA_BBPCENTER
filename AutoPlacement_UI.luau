--[[
    AutoPlacement_UI.luau | Anime Adventures Auto Hub — Dark Control Center
    Standalone dark-mode interface (no external UI library).
    Integrates:
      - AutoMain.luau      (Lobby Auto Join, Portals, Mansion, Story/Legend/Raid, End-Match)
      - AutoPlacement.luau (Spatial Grid Auto Place, Upgrade, Buffs, Wave Sell)
      - JSON Config & Named Profiles (writefile / readfile)
      - Teleport Auto-Reload (queue_on_teleport)

    Engine resolution order:
      1) getgenv()._AP_ENGINE / getgenv()._AM_ENGINE
      2) loadstring(readfile("AutoPlacement.luau" / "AutoMain.luau"))()
         (also checks AnimeAdventures_AutoPlacement_Bundle/<file>)

    Re-execution cleanly disposes the previous UI and active loops.
    RightControl toggles visibility; the floating BBP Center button restores the window.
]]

local embeddedLogo = ...
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local StarterGui = game:GetService("StarterGui")
local LocalPlayer = Players.LocalPlayer

do
    local gid = tonumber(game.GameId) or 0
    local pid = tonumber(game.PlaceId) or 0
    if gid ~= 3183403065 and pid ~= 8304191830 and pid ~= 8349889591 then
        warn(string.format("[BBP Center UI] Blocked: Not Anime Adventures (GameId=%d, PlaceId=%d).", gid, pid))
        pcall(function()
            StarterGui:SetCore("SendNotification", {
                Title = "BBP Center · Wrong Game",
                Text = "สคริปต์นี้สำหรับ Anime Adventures เท่านั้น (ไม่รันในแมพนี้)",
                Duration = 6,
            })
        end)
        return
    end
end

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

local UI_THREAD_ID = 8
local function getThreadIdFn()
    if type(getthreadidentity) == "function" then return getthreadidentity end
    if type(getidentity) == "function" then return getidentity end
    if type(get_thread_identity) == "function" then return get_thread_identity end
    if type(syn) == "table" and type(syn.get_thread_identity) == "function" then return syn.get_thread_identity end
    return nil
end
local function setThreadIdFn()
    if type(setthreadidentity) == "function" then return setthreadidentity end
    if type(setidentity) == "function" then return setidentity end
    if type(set_thread_identity) == "function" then return set_thread_identity end
    if type(syn) == "table" and type(syn.set_thread_identity) == "function" then return syn.set_thread_identity end
    return nil
end
do
    local gf = getThreadIdFn()
    if gf then
        local okId, curId = pcall(gf)
        if okId and type(curId) == "number" and curId >= 3 then
            UI_THREAD_ID = curId
        end
    end
end
local function restoreUiCapability()
    local sf = setThreadIdFn()
    if sf then
        pcall(sf, UI_THREAD_ID)
    end
end
local function safeCallGame(fn, ...)
    -- Run game ModuleScript require/service calls in a throwaway coroutine so capability/identity drops never strip CoreGui access from the UI thread
    local args = table.pack(...)
    local co = coroutine.create(function()
        return pcall(fn, table.unpack(args, 1, args.n))
    end)
    local cOk, pOk, r1, r2, r3 = coroutine.resume(co)
    restoreUiCapability()
    if coroutine.status(co) ~= "dead" then
        return false, "yielded"
    end
    if cOk and pOk then
        return true, r1, r2, r3
    end
    return false, cOk and r1 or pOk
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
    function(t) return type(t) == "table" and type(t.Start) == "function" and type(t.Stop) == "function" end
)

local AutoMain, mainEngineError = loadEngineModule(
    "_AM_ENGINE",
    "AutoMain",
    { "AutoMain.luau", "AnimeAdventures_AutoPlacement_Bundle/AutoMain.luau" },
    function(t) return type(t) == "table" and type(t.Start) == "function" and type(t.Stop) == "function" end
)

local AutoSummer, summerEngineError = loadEngineModule(
    "_AS_ENGINE",
    "AutoSummer",
    { "AutoSummer.luau", "AnimeAdventures_AutoPlacement_Bundle/AutoSummer.luau" },
    function(t) return type(t) == "table" and type(t.Start) == "function" and type(t.Stop) == "function" end
)

local AutoWebhook, webhookEngineError = loadEngineModule(
    "_AW_ENGINE",
    "AutoWebhook",
    { "AutoWebhook.luau", "AnimeAdventures_AutoPlacement_Bundle/AutoWebhook.luau" },
    function(t) return type(t) == "table" and type(t.Start) == "function" and type(t.Stop) == "function" end
)

local AutoMisc, miscEngineError = loadEngineModule(
    "_AMISC_ENGINE",
    "AutoMisc",
    { "AutoMisc.luau", "AnimeAdventures_AutoPlacement_Bundle/AutoMisc.luau" },
    function(t) return type(t) == "table" and type(t.Start) == "function" and type(t.Stop) == "function" end
)

local AutoEvents, eventsEngineError = loadEngineModule(
    "_AEV_ENGINE",
    "AutoEvents",
    { "AutoEvents.luau", "AnimeAdventures_AutoPlacement_Bundle/AutoEvents.luau" },
    function(t) return type(t) == "table" and type(t.Start) == "function" and type(t.Stop) == "function" end
)

local AutoExtras, extrasEngineError = loadEngineModule(
    "_AEX_ENGINE",
    "AutoExtras",
    { "AutoExtras.luau", "AnimeAdventures_AutoPlacement_Bundle/AutoExtras.luau" },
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
        FarmsBeforeAttackers = false,
        HybridPreferHill = false,
        FaceRoad = true,
        AutoUpgrade = false,
        UseUpgradeOrder = true,
        UpgradeFarmsFirst = true,
        AutoStart = false,
        AutoSkip = false,
        PlaceDelay = 0.35,
        TickInterval = 0.25,
        SlotEnabled = { true, true, true, true, true, true },
        SlotLimit = { 6, 6, 6, 6, 6, 6 },
        SlotOrder = { 1, 2, 3, 4, 5, 6 },
        SlotUpgradeOrder = { 1, 2, 3, 4, 5, 6 },
        SlotTargetPath = {},
        SlotTarget = {},
        SlotMaxUpgrade = {},
        NoUpgradeIds = { erwin = true, wendy = true },
        PlaceAnywhere = false,
        StickToPlayers = false,
        AttackLeakedEnemies = false,
        LeakAheadPct = 0.08,
        LeakAttackers = {},
        SmartFarmUpgrade = false,
        AutoPlayMode = "Manual",
        SmartPlayStyle = "Balanced",
        PlaceFirst = "Script Decides",
        ActivePreset = "Default",
        AutoEquipPresetUnits = false,
        AutoUseAbilities = false,
        AntiPunishments = false,
        ShowNextPlacement = false,
        ShowPlaceArea = false,
        AutoCommander = false,
        AutoWindsong = false,
        AutoElfy = false,
        AutoBuffRebuff = false,
        BuffInterval = 0.8,
        BuffStaggerDelay = 15.0,
        AutoGriffith = false,
        GriffithStart = "All Units Placed",
        GriffithWave = 10,
        AutoMahoraga = false,
        MahoragaMode = "Off",
        MahoragaBossMode = "BOSS",
        AutoAdapt = false,
        AdaptOrder = {},
        AutoSellFarmsAtWave = false,
        SellFarmsWave = 15,
        AutoSellAllAtWave = false,
        SellAllWave = 25,
        LanePaths = {},
        SlotLane = {},
        MapSpots = {},
        UnitSpots = {},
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
        AutoDailyChallenge = false,
        DailyJoinMode = "Global",
        AutoChallenge = false,
        ChallengeJoinMode = "Global",
        ChallengeOncePerReset = true,
        AutoDailyRaid = false,
        DailyRaidWorlds = {},
        ModeAutoJoin = {},
        ModeTargets = {},
        AutoStartLobby = true,
        PortalUUID = "",
        PortalItemFilter = "",
        PortalMinTier = 0,
        PortalMaxTier = 0,
        PortalHighFirst = true,
        PortalLanes = {},
        PortalSkipDebuffs = {},
        PortalDebuffMinTier = 0,
        PortalPreferBuffs = {},
        AutoJoinOtherPortals = false,
        JoinMinTier = 0,
        JoinMaxTier = 0,
        JoinHighestFirst = true,
        AutoDeletePortals = false,
        PortalDeleteMaxTier = 0,
        PortalDeleteFilter = "",
        PortalDeleteKeepMin = 0,
        NextPortalUseCustom = false,
        NextPortalItemFilter = "",
        NextPortalMinTier = 0,
        NextPortalMaxTier = 0,
        NextPortalHighFirst = true,
        NextPortalLanes = {},
        NextPortalSkipDebuffs = {},
        AutoClaimClearRewards = false,
        ArtifactRewardLevelId = "",
        ArtifactRewardDifficulty = "Hard",
        ArtifactRewardIds = {},
        ArtifactAutoSelectActive = true,
        ArtifactStopOnGrade = false,
        ArtifactStopGrade = "SSS",
        AutoDeleteArtifacts = false,
        ArtifactDeleteUnderGrade = "B-",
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
        UiScale = 100,
        AutoHideMenu = false,
        Theme = "Purple", -- Purple | Cyan | Gold | Mono
    }
end

local function makeDefaultSummerCfg()
    return {
        TickRate = 0.5,
        JoinWith = "Own Room",
        AutoJoinSummerHunt = false,
        SkipMaps = {},
        SkipWeather = {},
        WeatherWanted = {},
        WhenItComes = "Off",
        AutoClaimMapBoard = false,
        AutoEventQuests = false,

        LeaveIfLowLevelPlayer = false,
        LowLevelUnder = 10,
        LeaveWhenFound = 1,
        LeaveIfFewPlayers = false,
        LeaveUnder = 5,

        MerchantItems = {},
        KeepSummerPearls = 0,
        KeepGems = 0,
        AutoBuyTravelingMerchant = false,

        AutoPickCards = false,
        PickMode = "Smart",
        SmartLevel = "Balanced",
        TakePriority = {
            "Summer Pearls", "Secret Drop", "Attack", "Range", "Cooldown",
            "Star Golem Chance", "Blessings", "Money", "Boss Damage", "Damage vs Flying",
        },
        AvoidPriority = {
            "Enemy Regen", "Enemy Speed", "Enemy Health", "Magic Resist",
            "Physical Resist", "Enemy Shield", "Unit Cost", "Flying Chance",
            "New Path", "Curses", "Explosive Deaths", "Burst Speed",
        },
        TakeLimits = {},
        AvoidLimits = {},
        BestForEventCurrency = false,

        DeleteCharms = {},
        KeepDamagePct = 0,
        KeepRewardsPct = 0,
        KeepSecretPct = 0,
        KeepFinalWaveX = 0,
        AutoDeleteCharms = false,
    }
end

local function makeDefaultWebhookCfg()
    return {
        Enabled = false,
        WebhookUrl = "",
        PingUserId = "",
        HideUsername = true,
        ShowPortals = true,
        ShowUnits = true,
        SendOnDefeat = true,
        PingOnRareDrop = true,
        SendOnDungeonChest = true,
        SendOnDailyQuestsComplete = true,
    }
end

local function makeDefaultMiscCfg()
    return {
        TickRate = 1.0,
        AutoTakeMissions = false,
        AutoTakeNpcDaily = false,
        AutoClaimQuests = false,
        AutoClaimBattlepass = false,
        AutoClaimDailyReward = false,
        AutoClaimLevelRewards = false,
        AutoClaimHolidayCalendar = false,
        AutoBuyGamblerShop = false,
        GamblerShopItems = { dungeon_key = true, star_remnant_limited_1 = true },
        KeepSacredTreasures = 0,
        CodeInput = "",
        AutoRedeemAllCodes = false,
        GoldShopItems = {},
        KeepGold = 0,
        AutoBuyGoldShop = false,
        AutoSummon = false,
        SummonBanner = "Legacy",
        SummonPer = "x10",
        UseTicketsFirst = true,
        StopOnMythic = true,
        HideSummonPopup = false,
        UnitsWanted = {},
        OnlyWithPityGems = false,
        SummonFrontMode = false,
        SummonLeaveModes = {},
        AutoOpenCapsules = false,
        CapsuleOpenItems = {},
        AutoSellUnits = false,
        AutoSellRarities = { Rare = true, Epic = true },
        KeepShiny = true,
        AutoSellSkins = false,
        AutoSellSkinRarities = { Common = true, Rare = true, Epic = true },
        KeepOneSkin = true,
        AntiAFK = false,
        AutoReconnect = false,
        LowGraphics = false,
        HideOtherPlayers = false,
        HideUnitsEffects = false,
        DeleteMap = false,
        BlackScreen = false,
        FpsCap = 0,
    }
end

local function makeDefaultEventsCfg()
    return {
        TickRate = 0.8,
        MistyJoinWith = "Own Room",
        MistyStages = {},
        AutoJoinMistyVillage = false,
        AutoMistyQuests = false,
        AutoJoinEventTower = false,
        AutoNextEventFloor = false,
        NightComes = "Stay",
        BloodMoonComes = "Stay",
        AutoBuyDefenses = false,
        AutoPlaceDefenses = false,
        AutoRepairDefenses = false,
        AutoBuyVillageShop = false,
        VillageShopItems = {},
        AutoPutScarletOre = false,
        AutoCollectSwords = false,
        AutoUpgradeForge = false,
        AutoUpgradeSwordsmith = false,
        AutoDungeon = false,
        RoomScoreGold = 64,
        RoomScoreWood = 4,
        RoomScoreMoney = 2,
        RoomScoreShop = 1,
        RoomScoreShrine = 1,
        RoomLookaheadWeight = 0.9,
        AvoidCurseRooms = true,
        CursesToAvoid = {},
        AvoidMapRooms = false,
        MapsToAvoid = {},
        StopAfterLosses = 0,
        DungeonAllAvoided = "Pick Least Bad",
        AutoLeaveDungeon = false,
        AutoOpenChests = true,
        OpenChestsAt = {},
        AutoBuyDungeonItems = false,
        DungeonItemsToBuy = {},
        AcceptShrineOffers = false,
        AutoFarmKeys = false,
        AutoCursedWomb = false,
        KeysBeforeCursedWomb = 1,

        -- Heaven's Stadium (UPD 21.6.0)
        AutoStadium = false,
        StadiumMode = "Smart",
        StadiumTargetFloor = 40,
        StadiumClimbAfterSurvival = false,
        StadiumFarmFloor = 0,
        StadiumSurvivalJoinMode = "Join Open (Fallback Host)",
        StadiumSurvivalMinPlayers = 4,
        StadiumSurvivalWaitSecs = 25,
        StadiumSurvivalFallback = "Fight",
        AutoStadiumElevator = true,
        AutoStadiumNextFloor = true,
        AutoStadiumRetry = true,
        AutoStadiumSkipHorde = true,
        AutoStadiumHeal = true,
        StadiumHealBelowPct = 70,
        AutoStadiumUseBuckets = true,
        AutoStadiumUseTeacups = true,
        StadiumMaxBuckets = 12,
        StadiumMaxTeacups = 12,
        StadiumBoostMinFloor = 100,
        StadiumBoostMinWave = 30,
        AutoStadiumWalls = true,
        AutoStadiumDefenses = true,
        AutoStadiumCharms = true,
        StadiumCharmMinEnemies = 8,
        AutoStadiumAutoEquipCharms = true,
        AutoStadiumDeleteCharms = false,
        StadiumKeepCharmRollPct = 70,
        AutoStadiumShop = true,
        AutoStadiumBuyUpgrades = true,
        AutoStadiumBuyGums = true,
        StadiumKeepGums = 5,
        AutoStadiumBuyBuckets = false,
        AutoStadiumBuyTeacups = false,
        AutoStadiumBuyPhantomStar = false,
        AutoStadiumSurvivalRewards = true,
        AutoStadiumMoveUnits = false,
        StadiumMoveMinEnemies = 3,
        AutoStadiumCraftPortal = false,
        AutoStadiumBossPortal = false,
        AutoStadiumSecretPortal = false,
        StadiumPortalOrder = "Phantom Thief's Portal",
        AutoStadiumChallenges = false,
    }
end

    local function makeDefaultExtrasCfg()
    return {
        TickRate = 0.6,
        AutoDailyQuests = false,
        DQ_ClaimDone = true,
        DQ_PlayStory = true,
        DQ_PlayChallenge = true,
        DQ_PlayWave = true,
        DQ_PlaySummon = true,
        DQ_PlayMultiplayer = false,
        DQ_PlayKills = false,
        DQ_Banner = "Legacy",
        AutoFarmRerolls = false,
        FarmRerollsSacredTreasure = false,
        FarmRerollsSkipSteps = {},
        AutoRelics = false,
        RelicsToCraft = {},
        CraftUntilHave = 1,
        AutoEvolve = false,
        UnitsToEvolve = {},
        AutoWorthiness = false,
        UnitsToReroll = {},
        RerollMode = "Reroll All",
        DmgGoal = "SSS",
        SpaGoal = "SSS",
        RangeGoal = "SSS",
        JoinPriority = {
            "Daily Challenge", "Challenge", "Heaven's Stadium", "Summer Hunt", "Dungeon",
            "Misty Village", "Event Tower", "Raid", "Artifact Stage",
            "Legend Stages", "Portals", "Infinity Mansion", "Relics",
            "Evolve", "Worthiness", "Cursed Womb", "Story",
        },
        BackToLobbyOnDailyReset = false,
        PrioFailLosses = 0,
        PrioFailModes = {},
        AutoTeamSwap = false,
        TeamByMode = {},
        ActiveMacro = "",
        PlayMacro = false,
        WorksOnAnyMap = false,
        AutoEquipMacroUnits = false,
        StepDelayMs = 350,
        Setups = {},
    }
end

local placeCfg = makeDefaultPlaceCfg()
local mainCfg = makeDefaultMainCfg()
local metaCfg = makeDefaultMetaCfg()
local summerCfg = makeDefaultSummerCfg()
local webhookCfg = makeDefaultWebhookCfg()
local miscCfg = makeDefaultMiscCfg()
local eventsCfg = makeDefaultEventsCfg()
local extrasCfg = makeDefaultExtrasCfg()

local PROFILES = { "Default", "Story", "Mansion", "Portal", "Raid" }
local MODES = { "Story", "Legend", "Raid", "Mansion", "Challenge", "DailyChallenge", "Portal", "Artifact" }
local DIFFS = { "Normal", "Hard", "Nightmare" }
local TARGETS = { "Default", "First", "Last", "Strongest", "Closest", "Boss" }

local THEME_ORDER = { "Purple", "Cyan", "Gold", "Mono" }
local THEME_PRESETS = {
    Purple = {
        label = "Purple",
        dot = Color3.fromRGB(139, 92, 246),
        gradA = Color3.fromRGB(124, 58, 237),
        gradB = Color3.fromRGB(159, 103, 255),
        pink = Color3.fromRGB(139, 92, 246),
        purple = Color3.fromRGB(124, 58, 237),
        focus = Color3.fromRGB(196, 181, 253),
        accentSurface = Color3.fromRGB(34, 28, 52),
        countBg = Color3.fromRGB(46, 34, 72),
        onAccent = Color3.fromRGB(255, 255, 255),
        thumbOn = Color3.fromRGB(255, 255, 255),
    },
    Cyan = {
        label = "Cyan",
        dot = Color3.fromRGB(34, 211, 238),
        gradA = Color3.fromRGB(6, 182, 212),
        gradB = Color3.fromRGB(56, 189, 248),
        pink = Color3.fromRGB(34, 211, 238),
        purple = Color3.fromRGB(6, 182, 212),
        focus = Color3.fromRGB(103, 232, 249),
        accentSurface = Color3.fromRGB(18, 36, 46),
        countBg = Color3.fromRGB(20, 50, 64),
        onAccent = Color3.fromRGB(255, 255, 255),
        thumbOn = Color3.fromRGB(255, 255, 255),
    },
    Gold = {
        label = "Gold",
        dot = Color3.fromRGB(245, 158, 11),
        gradA = Color3.fromRGB(217, 119, 6),
        gradB = Color3.fromRGB(245, 158, 11),
        pink = Color3.fromRGB(245, 158, 11),
        purple = Color3.fromRGB(217, 119, 6),
        focus = Color3.fromRGB(253, 230, 138),
        accentSurface = Color3.fromRGB(42, 33, 18),
        countBg = Color3.fromRGB(58, 44, 20),
        onAccent = Color3.fromRGB(255, 255, 255),
        thumbOn = Color3.fromRGB(255, 255, 255),
    },
    Mono = {
        label = "B&W",
        dot = Color3.fromRGB(244, 244, 245),
        gradA = Color3.fromRGB(228, 228, 231),
        gradB = Color3.fromRGB(250, 250, 250),
        pink = Color3.fromRGB(244, 244, 245),
        purple = Color3.fromRGB(228, 228, 231),
        focus = Color3.fromRGB(255, 255, 255),
        accentSurface = Color3.fromRGB(36, 36, 42),
        countBg = Color3.fromRGB(50, 50, 58),
        onAccent = Color3.fromRGB(16, 16, 20),
        thumbOn = Color3.fromRGB(16, 16, 20),
    },
}

local C = {
    -- Obsidian Minimal matte dark hierarchy
    base = Color3.fromRGB(13, 13, 17),
    card = Color3.fromRGB(22, 22, 28),
    header = Color3.fromRGB(17, 17, 22),
    raised = Color3.fromRGB(29, 29, 37),
    surfaceHover = Color3.fromRGB(38, 38, 48),
    border = Color3.fromRGB(38, 38, 48),
    pink = Color3.fromRGB(139, 92, 246),
    purple = Color3.fromRGB(124, 58, 237),
    focus = Color3.fromRGB(196, 181, 253),
    accentSurface = Color3.fromRGB(34, 28, 52),
    onAccent = Color3.fromRGB(255, 255, 255),
    cyan = Color3.fromRGB(56, 189, 248),
    text = Color3.fromRGB(244, 244, 248),
    muted = Color3.fromRGB(154, 158, 174),
    dim = Color3.fromRGB(102, 106, 122),
    green = Color3.fromRGB(52, 211, 153),
    red = Color3.fromRGB(239, 83, 102),
    gold = Color3.fromRGB(245, 158, 11),
    gradA = Color3.fromRGB(124, 58, 237),
    gradB = Color3.fromRGB(159, 103, 255),
    countBg = Color3.fromRGB(46, 34, 72),
    thumbOn = Color3.fromRGB(255, 255, 255),
}

local themeRegistry = {
    gradients = {},
    groupIcons = {},
    sliderValues = {},
    switches = {},
    countBadges = {},
    accentButtons = {},
    themeButtons = {},
}

local function syncThemePaletteOnly(name)
    local preset = THEME_PRESETS[tostring(name or "")] or THEME_PRESETS.Purple
    C.pink = preset.pink
    C.purple = preset.purple
    C.focus = preset.focus
    C.accentSurface = preset.accentSurface
    C.onAccent = preset.onAccent
    C.gradA = preset.gradA
    C.gradB = preset.gradB
    C.countBg = preset.countBg
    C.thumbOn = preset.thumbOn
    return preset
end
syncThemePaletteOnly(metaCfg and metaCfg.Theme or "Purple")
local FONT = Enum.Font.GothamMedium
local BOLD = Enum.Font.GothamBold
local WIDTH, HEIGHT = 880, 560

local S = {
    disposed = false,
    placeRunning = false,
    mainRunning = false,
    summerRunning = false,
    webhookRunning = false,
    miscRunning = false,
    eventsRunning = false,
    extrasRunning = false,
    visible = false,
    minimized = false,
    currentTab = 1,
    restartRevision = 0,
    saveRevision = 0,
    lastBadgeActive = nil,
    catalog = nil,
    summerCatalog = nil,
    miscCatalog = nil,
    eventsCatalog = nil,
    extrasCatalog = nil,
    refreshingSlots = false,
    activeGesture = nil,
    activeDropdown = nil,
    bgThread = nil,
    slotThread = nil,
}

local connections = {}
local chipConnections = {}
local spotRowConnections = {}
local dropdownRowConnections = {}
local dropdownSessionConnections = {}
local tweens = setmetatable({}, { __mode = "k" })
local repainters = {}
local slotViews = {}
local slotCapViews = {}
local unitOrderBoards = {}
local slotCapViews = {}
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

UI.applyXtGradient = function(obj, enabled)
    local grad = obj:FindFirstChildOfClass("UIGradient")
    if not grad then
        grad = new("UIGradient", {
            Color = ColorSequence.new(C.gradA, C.gradB),
            Rotation = 0,
        }, obj)
        table.insert(themeRegistry.gradients, { grad = grad, obj = obj })
    else
        grad.Color = ColorSequence.new(C.gradA, C.gradB)
    end
    grad.Enabled = enabled ~= false
    if obj:IsA("TextButton") or obj:IsA("TextLabel") then
        local lbl = obj:FindFirstChild("XtBtnLabel")
        if not lbl then
            lbl = new("TextLabel", {
                Name = "XtBtnLabel",
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Size = UDim2.fromScale(1, 1),
                Text = obj.Text,
                TextColor3 = grad.Enabled and C.onAccent or obj.TextColor3,
                TextSize = obj.TextSize,
                Font = obj.Font,
                TextXAlignment = obj.TextXAlignment,
                TextYAlignment = obj.TextYAlignment,
                TextTruncate = obj.TextTruncate,
                ZIndex = obj.ZIndex + 1,
            }, obj)
            obj.TextTransparency = 1
            local function syncLbl()
                if not lbl.Parent then return end
                lbl.Text = obj.Text
                lbl.TextColor3 = grad.Enabled and C.onAccent or obj.TextColor3
                lbl.TextSize = obj.TextSize
                lbl.Font = obj.Font
                lbl.TextXAlignment = obj.TextXAlignment
            end
            addConnection(obj:GetPropertyChangedSignal("Text"), syncLbl)
            addConnection(obj:GetPropertyChangedSignal("TextColor3"), syncLbl)
            addConnection(obj:GetPropertyChangedSignal("Font"), syncLbl)
            addConnection(obj:GetPropertyChangedSignal("TextSize"), syncLbl)
            addConnection(grad:GetPropertyChangedSignal("Enabled"), syncLbl)
        else
            lbl.Text = obj.Text
            lbl.TextColor3 = grad.Enabled and C.onAccent or obj.TextColor3
            lbl.TextSize = obj.TextSize
            lbl.Font = obj.Font
        end
    end
    return grad
end

local function button(parent, text, position, size, bg, textColor, textSize)
    local useXtGrad = (bg == C.accentSurface or bg == C.purple)
    local isDanger = (textColor == C.red)
    local finalBg = useXtGrad and Color3.new(1, 1, 1) or (isDanger and C.red or (bg or C.raised))
    local finalTxt = useXtGrad and C.onAccent or (isDanger and Color3.new(1, 1, 1) or (textColor or C.text))
    local b = new("TextButton", {
        AutoButtonColor = true,
        BackgroundColor3 = finalBg,
        BorderSizePixel = 0,
        Position = position,
        Size = size,
        Text = text,
        TextColor3 = finalTxt,
        TextSize = textSize or 12,
        Font = BOLD,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, parent)
    corner(b, 8)
    if useXtGrad then
        UI.applyXtGradient(b, true)
        table.insert(themeRegistry.accentButtons, b)
    end
    return b
end

local function cancelAnimation(obj)
    local tween = tweens[obj]
    if not tween then return end
    tweens[obj] = nil
    tween:Cancel()
end

local function animate(obj, goal, seconds, onFinished, direction)
    if S.disposed or not obj or not obj.Parent then return end
    cancelAnimation(obj)
    if GuiService.ReducedMotionEnabled then
        for property, value in pairs(goal) do obj[property] = value end
        if onFinished then onFinished() end
        return
    end
    local tweenInfo = TweenInfo.new(seconds or 0.16, Enum.EasingStyle.Cubic, direction or Enum.EasingDirection.Out)
    local tween = TweenService:Create(obj, tweenInfo, goal)
    tweens[obj] = tween
    tween.Completed:Once(function(state)
        if S.disposed or tweens[obj] ~= tween then return end
        tweens[obj] = nil
        if state == Enum.PlaybackState.Completed and onFinished then onFinished() end
    end)
    tween:Play()
end

local function addButtonFeedback(control)
    control.AutoButtonColor = false
    local highlight = new("Frame", {
        BackgroundColor3 = C.text, BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1), ZIndex = control.ZIndex,
    }, control)
    corner(highlight, 8)
    local hovered = false
    addConnection(control.MouseEnter, function()
        hovered = true
        animate(highlight, { BackgroundTransparency = 0.93 }, 0.16)
    end)
    addConnection(control.MouseLeave, function()
        hovered = false
        animate(highlight, { BackgroundTransparency = 1 }, 0.20)
    end)
    addConnection(control.MouseButton1Down, function()
        animate(highlight, { BackgroundTransparency = 0.80 }, 0.10)
    end)
    addConnection(control.MouseButton1Up, function()
        animate(highlight, { BackgroundTransparency = hovered and 0.93 or 1 }, 0.18)
    end)
end

local function resolveBrandLogo()
    local registerAsset = type(getcustomasset) == "function" and getcustomasset or getsynasset
    if type(registerAsset) ~= "function" then return nil end

    local cachePath = "BBP_Center_Logo_v1.png"
    local function registeredLogo()
        local ok, uri = pcall(registerAsset, cachePath)
        return ok and type(uri) == "string" and uri ~= "" and uri or nil
    end
    if type(isfile) == "function" and isfile(cachePath) then
        local uri = registeredLogo()
        if uri then return uri end
    end
    if type(writefile) ~= "function" then return nil end

    local function isPng(bytes)
        return type(bytes) == "string" and bytes:sub(1, 8) == "\137PNG\r\n\26\n"
    end
    local bytes
    if type(embeddedLogo) == "string" then
        local ok, decoded = pcall(function()
            local encoding = game:GetService("EncodingService")
            return buffer.tostring(encoding:Base64Decode(buffer.fromstring(embeddedLogo)))
        end)
        if ok then bytes = decoded end
    end
    if not isPng(bytes) and type(readfile) == "function" then
        local ok, localImage = pcall(readfile, "assets/bbp-center.png")
        if ok then bytes = localImage end
    end
    if not isPng(bytes) then
        local ok, remoteImage = pcall(function()
            return game:HttpGet("https://raw.githubusercontent.com/PeeKillxa/AA_BBPCENTER/main/assets/bbp-center.png")
        end)
        if ok then bytes = remoteImage end
    end
    if isPng(bytes) and pcall(writefile, cachePath, bytes) then
        return registeredLogo()
    end
    return nil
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

-- JSON Serialization Helpers (per-account config by UserId; preserves numeric slot indices 1..6 cleanly)
local function getAccountConfigTag()
    local uid = LocalPlayer and tonumber(LocalPlayer.UserId) or 0
    if uid > 0 then
        return tostring(uid)
    end
    local nm = LocalPlayer and tostring(LocalPlayer.Name or ""):gsub("[^%w_%-]", "") or ""
    return nm ~= "" and nm or "unknown"
end

local function configFilePath(profileName)
    local p = tostring(profileName or "Default")
    local tag = getAccountConfigTag()
    if p == "" or p == "Default" then
        return "AutoHub_Config_" .. tag .. ".json"
    end
    return "AutoHub_Profile_" .. tag .. "_" .. p:gsub("[^%w_%-]", "") .. ".json"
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
                if k == "SlotEnabled" or k == "SlotLimit" or k == "SlotOrder" or k == "SlotUpgradeOrder" then
                    placeCfg[k] = decodeSlotMap(v, defVal, false)
                elseif k == "SlotTargetPath" or k == "SlotTarget" or k == "SlotLane" or k == "SlotMaxUpgrade" then
                    placeCfg[k] = decodeSlotMap(v, nil, true)
                elseif k == "LanePaths" and type(v) == "table" then
                    local map = {}
                    for lk, lv in pairs(v) do
                        local n = tonumber(lk)
                        if n and n >= 1 and n <= 5 and type(lv) == "number" then
                            map[n] = lv
                        end
                    end
                    placeCfg.LanePaths = map
                elseif (k == "NoUpgradeIds" or k == "LeakAttackers") and type(v) == "table" then
                    local map = {}
                    for nk, nv in pairs(v) do
                        if nv == true then map[tostring(nk)] = true end
                    end
                    placeCfg[k] = map
                elseif k == "MapSpots" and type(v) == "table" then
                    local map = {}
                    for mk, mv in pairs(v) do
                        if type(mv) == "table" and tonumber(mv.x) and tonumber(mv.y) and tonumber(mv.z) then
                            map[tostring(mk)] = { x = tonumber(mv.x), y = tonumber(mv.y), z = tonumber(mv.z) }
                        end
                    end
                    placeCfg.MapSpots = map
                elseif k == "UnitSpots" and type(v) == "table" then
                    local map = {}
                    for mk, slotsTbl in pairs(v) do
                        if type(slotsTbl) == "table" then
                            local smap = {}
                            for sk, sv in pairs(slotsTbl) do
                                local n = tonumber(sk)
                                if n and n >= 1 and n <= 6 and type(sv) == "table" and tonumber(sv.x) and tonumber(sv.y) and tonumber(sv.z) then
                                    smap[n] = { x = tonumber(sv.x), y = tonumber(sv.y), z = tonumber(sv.z) }
                                end
                            end
                            if next(smap) ~= nil then map[tostring(mk)] = smap end
                        end
                    end
                    placeCfg.UnitSpots = map
                elseif type(v) == type(defVal) then
                    placeCfg[k] = v
                end
            end
        end
    end

    if type(decoded.main) == "table" then
        for k, defVal in pairs(defMain) do
            local v = decoded.main[k]
            if k == "Act" and v ~= nil then
                if type(v) == "string" and v:lower() == "infinite" then
                    mainCfg.Act = "Infinite"
                elseif tonumber(v) then
                    mainCfg.Act = tonumber(v)
                end
            elseif (k == "ModeAutoJoin" or k == "ModeTargets") and type(v) == "table" then
                mainCfg[k] = copyShallowDeep(v)
            elseif v ~= nil and type(v) == type(defVal) then
                mainCfg[k] = v
            end
        end
    end
    mainCfg.ModeAutoJoin = type(mainCfg.ModeAutoJoin) == "table" and mainCfg.ModeAutoJoin or {}
    mainCfg.ModeTargets = type(mainCfg.ModeTargets) == "table" and mainCfg.ModeTargets or {}
    if mainCfg.AutoJoin == true and type(mainCfg.ModeKind) == "string" and mainCfg.ModeAutoJoin[mainCfg.ModeKind] == nil then
        mainCfg.ModeAutoJoin[mainCfg.ModeKind] = true
    end
    if mainCfg.AutoDailyChallenge == true then
        mainCfg.ModeAutoJoin.DailyChallenge = true
    elseif mainCfg.ModeAutoJoin.DailyChallenge == true then
        mainCfg.AutoDailyChallenge = true
    end
    if mainCfg.AutoChallenge == true then
        mainCfg.ModeAutoJoin.Challenge = true
    elseif mainCfg.ModeAutoJoin.Challenge == true then
        mainCfg.AutoChallenge = true
    end
    if type(mainCfg.ModeKind) == "string" then
        mainCfg.AutoJoin = (mainCfg.ModeAutoJoin[mainCfg.ModeKind] == true)
    end

    if type(decoded.meta) == "table" then
        for k, defVal in pairs(defMeta) do
            local v = decoded.meta[k]
            if v ~= nil and type(v) == type(defVal) then
                metaCfg[k] = v
            end
        end
    end
    local defSummer = makeDefaultSummerCfg()
    if type(decoded.summer) == "table" then
        for k, defVal in pairs(defSummer) do
            local v = decoded.summer[k]
            if v ~= nil then
                if (k == "TakePriority" or k == "AvoidPriority") and type(v) == "table" and #v > 0 then
                    local list = {}
                    for _, item in ipairs(v) do table.insert(list, tostring(item)) end
                    summerCfg[k] = list
                elseif type(defVal) == "table" and type(v) == "table" then
                    local tbl = {}
                    for sk, sv in pairs(v) do tbl[sk] = sv end
                    summerCfg[k] = tbl
                elseif type(v) == type(defVal) then
                    summerCfg[k] = v
                end
            end
        end
    end
    local defWebhook = makeDefaultWebhookCfg()
    if type(decoded.webhook) == "table" then
        for k, defVal in pairs(defWebhook) do
            local v = decoded.webhook[k]
            if v ~= nil and type(v) == type(defVal) then
                if k == "WebhookUrl" and v:match("^%s*$") then
                    -- Keep target account's existing Discord WebhookUrl when imported config omitted it
                else
                    webhookCfg[k] = v
                end
            end
        end
    end
    local function mergeSection(tblIn, targetTbl, defFn)
        if type(tblIn) ~= "table" then return end
        local defs = defFn()
        for k, defVal in pairs(defs) do
            local v = tblIn[k]
            if v ~= nil then
                if type(defVal) == "table" and type(v) == "table" then
                    local cp = {}
                    for sk, sv in pairs(v) do cp[sk] = sv end
                    targetTbl[k] = cp
                elseif type(v) == type(defVal) then
                    targetTbl[k] = v
                end
            end
        end
    end
    mergeSection(decoded.misc, miscCfg, makeDefaultMiscCfg)
    if type(miscCfg.UnitsWanted) == "table" then
        local uwCount = 0
        for _, v in pairs(miscCfg.UnitsWanted) do
            if v == true then uwCount += 1 end
        end
        -- Clean up legacy XTC import where XT's default 72-unit banner pool cache (`summon_pool`) was saved into UnitsWanted
        if uwCount == 72
            and miscCfg.UnitsWanted.leafa == true
            and miscCfg.UnitsWanted.sato == true
            and miscCfg.UnitsWanted.bee_girl == true
            and miscCfg.UnitsWanted.escanor_weak == true
            and miscCfg.UnitsWanted.usopp_ts == true
            and miscCfg.UnitsWanted.ishmael == true then
            miscCfg.UnitsWanted = {}
            S._cleanedLegacySummonPool = true
        end
    end
    mergeSection(decoded.events, eventsCfg, makeDefaultEventsCfg)
    mergeSection(decoded.extras, extrasCfg, makeDefaultExtrasCfg)
    if tonumber(decoded.version) == 2 then
        -- Reset v2 lobby-test automation flags so fresh v3 XT-style starts cleanly under user toggles
        placeCfg.AutoPlace = false
        placeCfg.AutoUpgrade = false
        placeCfg.AutoStart = false
        placeCfg.AutoSkip = false
    end
    if mainCfg.ModeKind ~= "Artifact" then
        mainCfg.LevelId = ""
    end
    ENV._AP_AUTOLOAD_TELEPORT = metaCfg.AutoLoadTeleport
    return true
end

local function buildConfigPayload()
    local placeOut = copyShallowDeep(placeCfg)
    placeOut.SlotEnabled = encodeSlotMap(placeCfg.SlotEnabled)
    placeOut.SlotLimit = encodeSlotMap(placeCfg.SlotLimit)
    placeOut.SlotOrder = encodeSlotMap(placeCfg.SlotOrder)
    placeOut.SlotUpgradeOrder = encodeSlotMap(placeCfg.SlotUpgradeOrder)
    placeOut.SlotTargetPath = encodeSlotMap(placeCfg.SlotTargetPath)
    placeOut.SlotTarget = encodeSlotMap(placeCfg.SlotTarget)
    placeOut.SlotMaxUpgrade = encodeSlotMap(placeCfg.SlotMaxUpgrade)
    placeOut.SlotLane = encodeSlotMap(placeCfg.SlotLane)
    placeOut.LanePaths = encodeSlotMap(placeCfg.LanePaths)
    local unitSpotsOut = {}
    for mk, slotsTbl in pairs(placeCfg.UnitSpots or {}) do
        unitSpotsOut[tostring(mk)] = encodeSlotMap(slotsTbl)
    end
    placeOut.UnitSpots = unitSpotsOut

    return {
        version = 3,
        place = placeOut,
        main = copyShallowDeep(mainCfg),
        meta = copyShallowDeep(metaCfg),
        summer = copyShallowDeep(summerCfg),
        webhook = copyShallowDeep(webhookCfg),
        misc = copyShallowDeep(miscCfg),
        events = copyShallowDeep(eventsCfg),
        extras = copyShallowDeep(extrasCfg),
    }
end

local function saveConfigToDisk(profileOverride)
    if type(writefile) ~= "function" then
        return false, "writefile unavailable"
    end
    local path = configFilePath(profileOverride or metaCfg.Profile)
    local payload = buildConfigPayload()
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
    if S._cleanedLegacySummonPool then
        S._cleanedLegacySummonPool = nil
        pcall(saveConfigToDisk, profileOverride or metaCfg.Profile)
    end
    return true, path
end

-- Load default saved config silently on startup if present
pcall(loadConfigFromDisk, "Default")
syncThemePaletteOnly(metaCfg.Theme or "Purple")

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
    AnchorPoint = Vector2.new(0.5, 0),
    Position = UDim2.new(0.5, 0, 0.5, -HEIGHT / 2),
    Size = UDim2.fromOffset(WIDTH, HEIGHT),
    ClipsDescendants = true,
    Visible = false,
}, root)
corner(main, 16)
stroke(main, C.border, 1, 0.15)
local windowScale = new("UIScale", { Name = "WindowScale" }, main)
local function getUiScale()
    return math.clamp((tonumber(metaCfg.UiScale) or 100) / 100, 0.5, 1.5)
end
windowScale.Scale = getUiScale()

local header = new("Frame", {
    Name = "TitleBar", BackgroundColor3 = C.header,
    BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 52), Active = true,
}, main)
local monogram = label(header, "BBP", { 14, 10, 0, 32, 0, 32 }, 11, C.onAccent, BOLD, Enum.TextXAlignment.Center)
monogram.BackgroundTransparency = 0
monogram.BackgroundColor3 = Color3.new(1, 1, 1)
UI.applyXtGradient(monogram, true)
corner(monogram, 9)
local brandLogo = new("ImageLabel", {
    Name = "BBPCenterLogo", BackgroundTransparency = 1, BorderSizePixel = 0,
    Size = UDim2.fromScale(1, 1), ScaleType = Enum.ScaleType.Fit,
}, monogram)
corner(brandLogo, 9)
label(header, "BBP CENTER", { 54, 15, 0, 92, 0, 22 }, 14, C.text, BOLD)
local verPill = new("Frame", {
    Name = "VersionBadge", BackgroundColor3 = C.accentSurface, BorderSizePixel = 0,
    Position = UDim2.fromOffset(146, 17), Size = UDim2.fromOffset(34, 18),
}, header)
corner(verPill, 6)
UI.verPill = verPill
UI.verPillLabel = label(verPill, "v2.0", { 0, 0, 1, 0, 1, 0 }, 10, C.focus, BOLD, Enum.TextXAlignment.Center)
UI.breadcrumbLabel = label(header, "Main / Control Center", { 194, 16, 0, 196, 0, 20 }, 12, C.muted, FONT)
new("Frame", {
    BackgroundColor3 = C.border, BorderSizePixel = 0,
    Position = UDim2.new(0, 0, 1, -1), Size = UDim2.new(1, 0, 0, 1),
}, header)

UI.clockLabel = label(header, "00:00:00", { 0, 9, 0, 130, 0, 16 }, 10, C.dim, FONT, Enum.TextXAlignment.Right)
UI.clockLabel.Position = UDim2.new(1, -412, 0, 9)
local yen = new("Frame", { BackgroundTransparency = 1 }, header)
UI.yenLabel = label(yen, "¥ 0", { 0, 0, 1, 0, 1, 0 }, 11, C.focus, BOLD, Enum.TextXAlignment.Right)

-- Raycast-style Search... [Ctrl K] pill button
UI.searchButton = new("TextButton", {
    Name = "QuickSearch",
    AutoButtonColor = false,
    BackgroundColor3 = C.card,
    BorderSizePixel = 0,
    Position = UDim2.new(1, -270, 0, 11),
    Size = UDim2.fromOffset(184, 30),
    Text = "",
}, header)
corner(UI.searchButton, 8)
stroke(UI.searchButton, C.border, 1, 0.1)
label(UI.searchButton, "Search...", { 12, 0, 1, -68, 1, 0 }, 12, C.dim, FONT, Enum.TextXAlignment.Left)
local searchKeycap = new("Frame", {
    Name = "Keycap", BackgroundColor3 = C.raised, BorderSizePixel = 0,
    AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -7, 0.5, 0), Size = UDim2.fromOffset(42, 18),
}, UI.searchButton)
corner(searchKeycap, 4)
stroke(searchKeycap, C.border, 1, 0.2)
label(searchKeycap, "Ctrl K", { 0, 0, 1, 0, 1, 0 }, 9, C.muted, BOLD, Enum.TextXAlignment.Center)

UI.minimizeButton = button(header, "−", UDim2.new(1, -74, 0, 11), UDim2.fromOffset(28, 30), C.header, C.muted, 16)
UI.minimizeButton.Name = "Minimize"
stroke(UI.minimizeButton, C.border, 1, 0.45)
UI.hideButton = button(header, "×", UDim2.new(1, -40, 0, 11), UDim2.fromOffset(28, 30), C.header, C.muted, 16)
UI.hideButton.Name = "HideHub"
stroke(UI.hideButton, C.border, 1, 0.45)

local body = new("Frame", { Name = "Workspace", BackgroundTransparency = 1, BorderSizePixel = 0 }, main)
local sidebar = new("Frame", {
    Name = "Navigation", BackgroundColor3 = C.header, BorderSizePixel = 0,
}, body)
new("Frame", {
    Name = "SidebarDivider", BackgroundColor3 = C.border, BorderSizePixel = 0,
    Position = UDim2.new(1, -1, 0, 0), Size = UDim2.new(0, 1, 1, 0),
}, sidebar)
local tabScroll = new("ScrollingFrame", {
    Name = "TabScroll",
    BackgroundTransparency = 1, BorderSizePixel = 0,
    Position = UDim2.fromOffset(0, 0),
    Size = UDim2.new(1, -1, 1, 0),
    ScrollBarThickness = 2, ScrollBarImageColor3 = C.dim,
    ScrollingDirection = Enum.ScrollingDirection.Y,
    CanvasSize = UDim2.fromOffset(0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
}, sidebar)
local keyboardHint = label(sidebar, "", { 0, 0, 0, 0, 0, 0 }, 10, C.dim)
keyboardHint.Visible = false

local pane = new("Frame", {
    Name = "ContentPane", BackgroundColor3 = C.base, BorderSizePixel = 0,
    ClipsDescendants = true,
}, body)

local footer = new("Frame", {
    Name = "StatusBar", BackgroundColor3 = C.header, BorderSizePixel = 0,
    AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0),
}, body)
new("Frame", {
    BackgroundColor3 = C.border, BorderSizePixel = 0,
    Position = UDim2.fromOffset(0, 0), Size = UDim2.new(1, 0, 0, 1),
}, footer)
local footerGlow = new("Frame", {
    Name = "LiveAccentLine", BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
    Position = UDim2.fromOffset(0, 0), Size = UDim2.new(0.45, 0, 0, 1),
    BackgroundTransparency = 0.25,
}, footer)
local footerGlowGrad = new("UIGradient", {
    Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, C.gradA),
        ColorSequenceKeypoint.new(0.6, C.gradB),
        ColorSequenceKeypoint.new(1, C.focus),
    }),
    Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0),
        NumberSequenceKeypoint.new(0.7, 0.35),
        NumberSequenceKeypoint.new(1, 1),
    }),
}, footerGlow)
UI.footerGlowGrad = footerGlowGrad

UI.brainChip = new("Frame", {
    Name = "BrainChip", BackgroundColor3 = C.raised, BorderSizePixel = 0,
    Position = UDim2.fromOffset(10, 5), Size = UDim2.fromOffset(56, 17),
}, footer)
corner(UI.brainChip, 5)
UI.brainChipStroke = stroke(UI.brainChip, C.border, 1, 0.25)
UI.brainDot = new("Frame", {
    Name = "PulseDot", BackgroundColor3 = C.dim, BorderSizePixel = 0,
    Position = UDim2.fromOffset(5, 5), Size = UDim2.fromOffset(6, 6),
}, UI.brainChip)
corner(UI.brainDot, 3)
UI.brainTag = label(UI.brainChip, "IDLE", { 14, 0, 1, -16, 1, 0 }, 9, C.muted, BOLD, Enum.TextXAlignment.Center)

UI.footerHint = label(footer, "Standing by  ·  Enable Auto Play or Lobby modules", { 72, 4, 1, -214, 0, 18 }, 11, C.text, FONT)
UI.footerHint.Name = "Feedback"
UI.footerHint.RichText = true
UI.footerHint.TextTruncate = Enum.TextTruncate.AtEnd

UI.footerQueue = label(footer, "<font color=\"#6A6E82\">All engines standby · Toggle any module to begin</font>", { 12, 23, 1, -138, 0, 17 }, 11, C.muted, FONT)
UI.footerQueue.Name = "NextQueue"
UI.footerQueue.RichText = true
UI.footerQueue.TextTruncate = Enum.TextTruncate.AtEnd

UI.footerKeyHint = label(footer, "RightControl · Hide", { 0, 23, 0, 114, 0, 17 }, 10, C.dim, FONT, Enum.TextXAlignment.Right)
UI.footerKeyHint.Position = UDim2.new(1, -124, 0, 23)

UI.statusBadge = new("Frame", {
    Name = "EngineStatus", BackgroundTransparency = 1, BorderSizePixel = 0,
    Position = UDim2.new(1, -138, 0, 3), Size = UDim2.fromOffset(128, 19),
}, footer)
UI.statusDot = new("Frame", {
    BackgroundColor3 = C.dim, BorderSizePixel = 0,
    Position = UDim2.fromOffset(4, 6), Size = UDim2.fromOffset(7, 7),
}, UI.statusBadge)
corner(UI.statusDot, 4)
UI.statusLabel = label(UI.statusBadge, "Idle", { 16, 0, 1, -20, 1, 0 }, 11, C.muted, BOLD, Enum.TextXAlignment.Right)

UI.pill = button(root, "Open BBP Center", UDim2.new(0.5, -68, 0, 12), UDim2.fromOffset(136, 38), C.purple, C.onAccent, 12)
UI.pill.Name = "OpenHub"
UI.pill.Visible = false
stroke(UI.pill, C.pink, 1, 0.35)
local pillScale = new("UIScale", { Name = "LauncherScale" }, UI.pill)

-- Floating Searchable Dropdown Overlay (rendered on ScreenGui root to avoid clipping)
local dropdownBackdrop = new("TextButton", {
    Name = "DropdownBackdrop",
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Size = UDim2.fromScale(1, 1),
    Text = "",
    AutoButtonColor = false,
    ZIndex = 90,
    Visible = false,
}, root)

local dropdownMenu = new("Frame", {
    Name = "DropdownOverlay",
    BackgroundColor3 = C.card,
    BorderSizePixel = 0,
    ClipsDescendants = true,
    Active = true,
    ZIndex = 100,
    Visible = false,
}, root)
corner(dropdownMenu, 12)
stroke(dropdownMenu, C.purple, 1, 0.45)
local dropdownScale = new("UIScale", { Name = "DropdownScale", Scale = 1 }, dropdownMenu)

local dropdownSearchWrap = new("Frame", {
    Name = "SearchWrap",
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(8, 8),
    Size = UDim2.new(1, -16, 0, 34),
    ZIndex = 101,
    Visible = false,
}, dropdownMenu)
local dropdownSearch = new("TextBox", {
    Name = "SearchInput",
    BackgroundColor3 = C.header,
    BorderSizePixel = 0,
    Size = UDim2.fromScale(1, 1),
    PlaceholderText = "Search…",
    PlaceholderColor3 = C.dim,
    Text = "",
    ClearTextOnFocus = false,
    TextColor3 = C.text,
    TextSize = 12,
    Font = FONT,
    TextXAlignment = Enum.TextXAlignment.Left,
    ZIndex = 102,
}, dropdownSearchWrap)
corner(dropdownSearch, 8)
local dropdownSearchStroke = stroke(dropdownSearch, C.border)
new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, dropdownSearch)

local dropdownMultiBar = new("Frame", {
    Name = "MultiBar",
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(8, 44),
    Size = UDim2.new(1, -16, 0, 26),
    ZIndex = 101,
    Visible = false,
}, dropdownMenu)
local dropdownMultiCount = label(dropdownMultiBar, "0 selected", { 4, 0, 1, -76, 1, 0 }, 11, C.muted, BOLD)
dropdownMultiCount.ZIndex = 102
local dropdownClearBtn = new("TextButton", {
    Name = "ClearAll",
    BackgroundColor3 = C.header,
    BorderSizePixel = 0,
    Position = UDim2.new(1, -66, 0, 2),
    Size = UDim2.fromOffset(64, 22),
    Text = "Clear all",
    TextColor3 = C.red,
    TextSize = 11,
    Font = BOLD,
    AutoButtonColor = false,
    ZIndex = 102,
}, dropdownMultiBar)
corner(dropdownClearBtn, 6)
stroke(dropdownClearBtn, C.border)

local dropdownList = new("ScrollingFrame", {
    Name = "OptionsList",
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Position = UDim2.fromOffset(0, 6),
    Size = UDim2.new(1, 0, 1, -12),
    ScrollBarThickness = 3,
    ScrollBarImageColor3 = C.border,
    ScrollingDirection = Enum.ScrollingDirection.Y,
    VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
    CanvasSize = UDim2.fromOffset(0, 0),
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
    ZIndex = 101,
}, dropdownMenu)
new("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }, dropdownList)
new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, dropdownList)

local function clearDropdownRows()
    for _, conn in ipairs(dropdownRowConnections) do
        pcall(function() conn:Disconnect() end)
    end
    table.clear(dropdownRowConnections)
    for _, child in ipairs(dropdownList:GetChildren()) do
        if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
            child:Destroy()
        end
    end
end

local function clearDropdownSession()
    clearDropdownRows()
    for _, conn in ipairs(dropdownSessionConnections) do
        pcall(function() conn:Disconnect() end)
    end
    table.clear(dropdownSessionConnections)
end

local function closeDropdown(immediate)
    restoreUiCapability()
    local active = S.activeDropdown
    S.activeDropdown = nil
    clearDropdownSession()
    if dropdownSearch:IsFocused() then
        pcall(function() dropdownSearch:ReleaseFocus() end)
    end
    if active then
        if active.chevron and active.chevron.Parent then
            animate(active.chevron, { Rotation = 0 }, immediate and 0 or 0.16)
        end
        if active.outline and active.outline.Parent then
            animate(active.outline, { Color = C.border }, immediate and 0 or 0.16)
        end
    end
    dropdownBackdrop.Visible = false
    if immediate or not dropdownMenu.Visible then
        cancelAnimation(dropdownScale)
        dropdownMenu.Visible = false
        dropdownScale.Scale = 1
        return
    end
    animate(dropdownScale, { Scale = 0.96 }, 0.12, function()
        if not S.activeDropdown then
            dropdownMenu.Visible = false
            dropdownScale.Scale = 1
        end
    end, Enum.EasingDirection.In)
end

addConnection(dropdownBackdrop.Activated, function()
    closeDropdown()
end)
addConnection(dropdownSearch.Focused, function()
    animate(dropdownSearchStroke, { Color = C.focus }, 0.16)
end)
addConnection(dropdownSearch.FocusLost, function()
    animate(dropdownSearchStroke, { Color = C.border }, 0.16)
end)

local function makeVectorIcon(parent, kind, color, zIndex)
    local z = zIndex or 1
    local box = new("Frame", {
        Name = "Icon",
        BackgroundColor3 = color,
        BackgroundTransparency = 0.86,
        BorderSizePixel = 0,
        Size = UDim2.fromOffset(20, 20),
        ZIndex = z,
    }, parent)
    corner(box, 6)
    if kind == "grid" then
        for r = 0, 1 do
            for c = 0, 1 do
                local sq = new("Frame", {
                    BackgroundColor3 = color, BorderSizePixel = 0,
                    Position = UDim2.fromOffset(5 + c * 6, 5 + r * 6), Size = UDim2.fromOffset(4, 4),
                    ZIndex = z,
                }, box)
                corner(sq, 1)
            end
        end
    elseif kind == "sliders" then
        for idx, yPos in ipairs({ 6, 12 }) do
            local line = new("Frame", {
                BackgroundColor3 = color, BorderSizePixel = 0,
                Position = UDim2.fromOffset(4, yPos), Size = UDim2.fromOffset(12, 2),
                ZIndex = z,
            }, box)
            corner(line, 1)
            local knob = new("Frame", {
                BackgroundColor3 = color, BorderSizePixel = 0,
                Position = UDim2.fromOffset(idx == 1 and 11 or 6, yPos - 1), Size = UDim2.fromOffset(4, 4),
                ZIndex = z,
            }, box)
            corner(knob, 2)
        end
    elseif kind == "layers" then
        for idx, yPos in ipairs({ 5, 9, 13 }) do
            local bar = new("Frame", {
                BackgroundColor3 = color, BorderSizePixel = 0,
                Position = UDim2.fromOffset(4 + (idx - 1), yPos), Size = UDim2.fromOffset(12 - (idx - 1) * 2, 2),
                ZIndex = z,
            }, box)
            corner(bar, 1)
        end
    elseif kind == "bolt" then
        local d = new("Frame", {
            BackgroundColor3 = color, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(8, 8), Rotation = 45,
            ZIndex = z,
        }, box)
        corner(d, 2)
    elseif kind == "sun" then
        local sunCore = new("Frame", {
            BackgroundColor3 = color, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(7, 7),
            ZIndex = z,
        }, box)
        corner(sunCore, 4)
        for _, rot in ipairs({ 0, 45, 90, 135 }) do
            local ray = new("Frame", {
                BackgroundColor3 = color, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(13, 2), Rotation = rot,
                ZIndex = z,
            }, box)
            corner(ray, 1)
        end
    else -- compass / target / lobby
        local ring = new("Frame", {
            BackgroundTransparency = 1, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(11, 11),
            ZIndex = z,
        }, box)
        corner(ring, 6)
        stroke(ring, color, 1.5, 0.1)
        local dot = new("Frame", {
            BackgroundColor3 = color, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(4, 4),
            ZIndex = z,
        }, box)
        corner(dot, 2)
    end
    return box
end

local function makeItemModelThumb(parent, modelName, pos, sizePx, zIndex)
    local pkgs = ReplicatedStorage:FindFirstChild("packages")
    local assets = pkgs and pkgs:FindFirstChild("assets")
    local itemModels = assets and assets:FindFirstChild("ItemModels")
    local srcModel = itemModels and itemModels:FindFirstChild(tostring(modelName or ""))
    if not srcModel then return nil end

    local vp = new("ViewportFrame", {
        BackgroundColor3 = C.header,
        BorderSizePixel = 0,
        Position = pos,
        Size = UDim2.fromOffset(sizePx, sizePx),
        Ambient = Color3.fromRGB(220, 220, 220),
        LightColor = Color3.fromRGB(255, 255, 255),
        LightDirection = Vector3.new(-1, -1, -1),
        ZIndex = zIndex or 103,
    }, parent)
    corner(vp, 6)

    local ok = pcall(function()
        local wm = Instance.new("WorldModel")
        wm.Parent = vp
        local clone = srcModel:Clone()
        for _, d in ipairs(clone:GetDescendants()) do
            if d:IsA("Script") or d:IsA("LocalScript") or d:IsA("ModuleScript") or d:IsA("Sound") then
                d:Destroy()
            end
        end
        clone.Parent = wm

        local cf, sz
        if clone:IsA("Model") then
            cf, sz = clone:GetBoundingBox()
        elseif clone:IsA("BasePart") then
            cf, sz = clone.CFrame, clone.Size
        end
        if cf and sz then
            local cam = Instance.new("Camera")
            cam.FieldOfView = 38
            local dist = math.max(sz.X, sz.Y, sz.Z, 0.8) * 1.45
            cam.CFrame = CFrame.lookAt(cf.Position + Vector3.new(dist * 0.45, dist * 0.35, dist), cf.Position)
            cam.Parent = vp
            vp.CurrentCamera = cam
        end
    end)
    if not ok then
        vp:Destroy()
        return nil
    end
    return vp
end

local makeUnitPortraitThumb
do
    local cachedGuiService = nil
    local cachedUnitServiceCore = nil

    local function getServices()
        if cachedGuiService and cachedUnitServiceCore then
            return cachedGuiService, cachedUnitServiceCore
        end
        local src = ReplicatedStorage:FindFirstChild("src")
        local loaderMod = src and src:FindFirstChild("Loader")
        if loaderMod then
            local okL, Loader = safeCallGame(require, loaderMod)
            if okL and type(Loader) == "table" then
                if not cachedGuiService and type(Loader.load_client_service) == "function" then
                    local okG, svc = safeCallGame(Loader.load_client_service, nil, "GUIService")
                    if okG and type(svc) == "table" and type(svc.make_unit_gui_model) == "function" then
                        cachedGuiService = svc
                    end
                end
                if not cachedUnitServiceCore and type(Loader.load_core_service) == "function" then
                    local okU, usc = safeCallGame(Loader.load_core_service, nil, "UnitServiceCore")
                    if okU and type(usc) == "table" then
                        cachedUnitServiceCore = usc
                    end
                end
            end
        end
        return cachedGuiService, cachedUnitServiceCore
    end

    local function hasStreamedUnitModel(usc, unitId)
        if not usc or type(usc.unit_chars) ~= "table" or type(unitId) ~= "string" or unitId == "" then
            return false
        end
        if usc.unit_chars[unitId] ~= nil then
            return true
        end
        if type(usc.get_pet_model_name) == "function" then
            local okN, mName = pcall(usc.get_pet_model_name, unitId, false, nil, false, {})
            if okN and type(mName) == "string" and mName ~= "" and usc.unit_chars[mName] ~= nil then
                return true
            end
        end
        return false
    end

    local function rarityPalette(rarity)
        local r = tostring(rarity or ""):lower()
        if r == "secret" then
            return Color3.fromRGB(56, 22, 42), Color3.fromRGB(255, 118, 158), Color3.fromRGB(255, 192, 212)
        elseif r == "mythic" then
            return Color3.fromRGB(44, 34, 72), Color3.fromRGB(190, 162, 255), Color3.fromRGB(234, 222, 255)
        elseif r == "legendary" then
            return Color3.fromRGB(62, 48, 22), Color3.fromRGB(251, 210, 126), Color3.fromRGB(255, 232, 178)
        end
        return C.raised, C.border, C.text
    end

    local function makeInitials(displayName)
        local clean = tostring(displayName or ""):gsub("%b()", ""):match("^%s*(.-)%s*$") or ""
        local words = {}
        for w in clean:gmatch("[%w%?]+") do
            table.insert(words, w)
        end
        if #words >= 2 then
            return (words[1]:sub(1, 1) .. words[2]:sub(1, 1)):upper()
        elseif #words == 1 then
            return words[1]:sub(1, 2):upper()
        end
        return "?"
    end

    local function makeUnitBadge(parent, displayName, rarity, pos, sizePx, zIndex)
        local bg, borderCol, txtCol = rarityPalette(rarity)
        local badge = new("Frame", {
            BackgroundColor3 = bg,
            BorderSizePixel = 0,
            Position = pos,
            Size = UDim2.fromOffset(sizePx, sizePx),
            ZIndex = zIndex or 104,
        }, parent)
        corner(badge, 6)
        stroke(badge, borderCol, 1, 0.35)
        local lbl = label(badge, makeInitials(displayName), { 0, 0, 1, 0, 1, 0 }, 10, txtCol, BOLD, Enum.TextXAlignment.Center)
        lbl.ZIndex = (zIndex or 104) + 1
        return badge
    end

    makeUnitPortraitThumb = function(parent, unitId, modelRef, pos, sizePx, zIndex, displayName, rarity)
        local modelClone = nil
        local guiSvc, usc = getServices()
        if guiSvc and hasStreamedUnitModel(usc, unitId) then
            local okM, mdl = safeCallGame(guiSvc.make_unit_gui_model, unitId, nil, 0, -1.7, -2.5, { render_stand = false })
            if okM and typeof(mdl) == "Instance" then
                modelClone = mdl
            end
        end
        if not modelClone and typeof(modelRef) == "Instance" then
            local okC, cloned = pcall(function() return modelRef:Clone() end)
            if okC and typeof(cloned) == "Instance" then
                modelClone = cloned
            end
        end
        if not modelClone then
            return makeUnitBadge(parent, displayName or unitId, rarity, pos, sizePx, zIndex)
        end

        local bg, borderCol = rarityPalette(rarity)
        local vp = new("ViewportFrame", {
            BackgroundColor3 = bg,
            BorderSizePixel = 0,
            Position = pos,
            Size = UDim2.fromOffset(sizePx, sizePx),
            Ambient = Color3.fromRGB(240, 240, 240),
            LightColor = Color3.fromRGB(255, 255, 255),
            LightDirection = Vector3.new(-0.35, -0.45, -1),
            ZIndex = zIndex or 104,
        }, parent)
        corner(vp, 6)
        stroke(vp, borderCol, 1, 0.4)

        local ok = pcall(function()
            local wm = Instance.new("WorldModel")
            wm.Parent = vp
            for _, d in ipairs(modelClone:GetDescendants()) do
                if d:IsA("Script") or d:IsA("LocalScript") or d:IsA("ModuleScript") or d:IsA("Sound")
                    or d:IsA("ParticleEmitter") or d:IsA("Beam") or d:IsA("Trail") or d:IsA("Light")
                    or d:IsA("Highlight") or d:IsA("BillboardGui") or d:IsA("SurfaceGui") then
                    d:Destroy()
                elseif d:IsA("Humanoid") then
                    d.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
                    d.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
                end
            end
            modelClone.Parent = wm

            local cam = Instance.new("Camera")
            local head = modelClone:FindFirstChild("Head", true)
            if head and head:IsA("BasePart") then
                cam.FieldOfView = 34
                local dist = math.max(head.Size.X, head.Size.Y, head.Size.Z, 0.5) * 1.85
                local target = head.Position + Vector3.new(0, head.Size.Y * 0.05, 0)
                cam.CFrame = CFrame.lookAt(
                    head.Position + head.CFrame.LookVector * dist + Vector3.new(0, head.Size.Y * 0.1, 0),
                    target
                )
            else
                local cf, sz
                if modelClone:IsA("Model") then
                    cf, sz = modelClone:GetBoundingBox()
                elseif modelClone:IsA("BasePart") then
                    cf, sz = modelClone.CFrame, modelClone.Size
                end
                if cf and sz then
                    cam.FieldOfView = 34
                    local focus = cf.Position + Vector3.new(0, sz.Y * 0.24, 0)
                    local dist = math.max(sz.X, sz.Y, sz.Z, 1.0) * 0.95
                    cam.CFrame = CFrame.lookAt(focus + cf.LookVector * dist, focus)
                end
            end
            cam.Parent = vp
            vp.CurrentCamera = cam
        end)
        if not ok then
            pcall(function() modelClone:Destroy() end)
            vp:Destroy()
            return makeUnitBadge(parent, displayName or unitId, rarity, pos, sizePx, zIndex)
        end
        return vp
    end
end

local function openDropdown(config)
    if S.disposed or not config or not config.anchor then return end
    if S.activeDropdown and S.activeDropdown.anchor == config.anchor then
        closeDropdown()
        return
    end
    closeDropdown(true)

    local items = config.items or {}
    local showSearch = config.searchable == true or (config.searchable ~= false and #items >= 7)
    local maxRows = config.maxVisibleRows or 7

    S.activeDropdown = {
        anchor = config.anchor,
        chevron = config.chevron,
        outline = config.outline,
    }
    if config.chevron and config.chevron.Parent then
        animate(config.chevron, { Rotation = 180 }, 0.18)
    end
    if config.outline and config.outline.Parent then
        animate(config.outline, { Color = C.purple }, 0.18)
    end

    dropdownSearch.PlaceholderText = config.searchPlaceholder or "Search…"
    dropdownSearch.Text = ""
    dropdownSearchWrap.Visible = showSearch
    local showMultiBar = config.multi == true
    dropdownMultiBar.Visible = showMultiBar
    dropdownMultiBar.Position = UDim2.fromOffset(8, showSearch and 44 or 6)
    local multiBarH = showMultiBar and 30 or 0
    local searchOffset = (showSearch and 46 or 6) + multiBarH
    dropdownList.Position = UDim2.fromOffset(0, searchOffset)
    dropdownList.Size = UDim2.new(1, 0, 1, -(searchOffset + 6))

    local anchorPos = config.anchor.AbsolutePosition - root.AbsolutePosition
    local anchorSize = config.anchor.AbsoluteSize
    local cam = workspace.CurrentCamera
    local vp = root.AbsoluteSize
    if vp.X <= 0 or vp.Y <= 0 then
        vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
    end

    local menuW = math.clamp(math.max(anchorSize.X, config.minWidth or 210), 180, math.max(180, vp.X - 16))
    local hasAnyIcon = false
    for _, item in ipairs(items) do
        if (type(item.icon) == "string" and item.icon ~= "")
            or (type(item.itemModel) == "string" and item.itemModel ~= "")
            or (type(item.unitId) == "string" and item.unitId ~= "")
            or item.unitModel ~= nil
            or typeof(item.iconColor) == "Color3" then
            hasAnyIcon = true
            break
        end
    end
    local rowH = hasAnyIcon and 36 or 34
    local rowStep = rowH + 2
    local visibleRows = math.max(1, math.min(#items, maxRows))
    local searchH = (showSearch and 44 or 0) + multiBarH
    local maxMenuH = math.min(searchH + visibleRows * rowStep + 12, 344)

    local spaceBelow = vp.Y - (anchorPos.Y + anchorSize.Y + 6)
    local spaceAbove = anchorPos.Y - 6
    local openUpward = spaceBelow < maxMenuH and spaceAbove > spaceBelow
    local posX = math.clamp(anchorPos.X + anchorSize.X - menuW, 8, math.max(8, vp.X - menuW - 8))

    local function applyMenuBounds(rowCount)
        local usedRows = math.max(1, math.min(rowCount, maxRows))
        local menuH = math.min(searchH + usedRows * rowStep + 12, 344)
        local posY = openUpward
            and math.max(8, anchorPos.Y - 6 - menuH)
            or math.min(vp.Y - menuH - 8, anchorPos.Y + anchorSize.Y + 6)
        dropdownMenu.Position = UDim2.fromOffset(posX, posY)
        dropdownMenu.Size = UDim2.fromOffset(menuW, menuH)
    end
    applyMenuBounds(visibleRows)

    local function countSelectedMap(map)
        local n = 0
        if type(map) == "table" then
            for _, v in pairs(map) do
                if v == true then n += 1 end
            end
        end
        return n
    end

    local function updateMultiBar(map)
        if not showMultiBar then return end
        local n = countSelectedMap(map)
        dropdownMultiCount.Text = n == 0 and "None selected" or (tostring(n) .. " selected")
        dropdownMultiCount.TextColor3 = n > 0 and C.pink or C.muted
        dropdownClearBtn.Visible = n > 0
    end

    local renderLimit = 120
    local function renderRows(queryText, keepScrollY)
        clearDropdownRows()
        local query = tostring(queryText or ""):lower():match("^%s*(.-)%s*$") or ""
        local selectedMap = config.multi and (config.getSelectedMap and config.getSelectedMap() or config.selectedSet or {}) or nil
        if config.multi and type(selectedMap) ~= "table" then
            selectedMap = {}
        end
        updateMultiBar(selectedMap)

        local filtered = {}
        local filteredSelected = {}
        local filteredOther = {}
        for _, item in ipairs(items) do
            local labelText = tostring(item.label or item.value or "")
            local metaText = tostring(item.meta or "")
            if query == ""
                or labelText:lower():find(query, 1, true)
                or tostring(item.value or ""):lower():find(query, 1, true)
                or metaText:lower():find(query, 1, true) then
                if config.multi and query == "" and selectedMap[item.value] == true then
                    table.insert(filteredSelected, item)
                elseif config.multi and query == "" then
                    table.insert(filteredOther, item)
                else
                    table.insert(filtered, item)
                end
            end
        end
        if config.multi and query == "" then
            for _, it in ipairs(filteredSelected) do table.insert(filtered, it) end
            for _, it in ipairs(filteredOther) do table.insert(filtered, it) end
        end

        applyMenuBounds(#filtered)

        if #filtered == 0 then
            local emptyLbl = label(dropdownList, "No matches", { 0, 0, 1, 0, 0, 34 }, 12, C.muted, FONT, Enum.TextXAlignment.Center)
            emptyLbl.ZIndex = 102
            dropdownList.CanvasPosition = Vector2.zero
            return
        end

        local selectedIndex = nil
        local lazyThumbs = {}
        local showCount = math.min(#filtered, renderLimit)
        for idx = 1, showCount do
            local item = filtered[idx]
            local isSelected = config.multi and (selectedMap[item.value] == true) or (item.value == config.selectedValue)
            if isSelected and not selectedIndex then selectedIndex = idx end

            local row = new("TextButton", {
                Name = "Option" .. idx,
                BackgroundColor3 = isSelected and C.accentSurface or C.card,
                BackgroundTransparency = isSelected and 0 or 1,
                BorderSizePixel = 0,
                Size = UDim2.new(1, 0, 0, rowH),
                Text = "",
                AutoButtonColor = false,
                LayoutOrder = idx,
                ZIndex = 102,
            }, dropdownList)
            corner(row, 8)

            local bar = new("Frame", {
                BackgroundColor3 = C.purple,
                BorderSizePixel = 0,
                Position = UDim2.fromOffset(4, math.floor((rowH - 18) / 2)),
                Size = UDim2.fromOffset(3, 18),
                Visible = isSelected,
                ZIndex = 103,
            }, row)
            corner(bar, 2)

            local iconX = isSelected and 12 or 8
            local hasImg = type(item.icon) == "string" and item.icon ~= ""
            local hasModel = type(item.itemModel) == "string" and item.itemModel ~= ""
            local hasUnit = (type(item.unitId) == "string" and item.unitId ~= "") or item.unitModel ~= nil
            local hasVec = typeof(item.iconColor) == "Color3"
            local iconObj = nil
            local iconPad = 0
            if hasImg then
                iconObj = new("ImageLabel", {
                    BackgroundColor3 = C.header,
                    BorderSizePixel = 0,
                    Position = UDim2.fromOffset(iconX, math.floor((rowH - 24) / 2)),
                    Size = UDim2.fromOffset(24, 24),
                    Image = item.icon,
                    ScaleType = Enum.ScaleType.Crop,
                    ZIndex = 103,
                }, row)
                corner(iconObj, 6)
                iconPad = 32
            elseif hasModel then
                local thumb = makeItemModelThumb(row, item.itemModel, UDim2.fromOffset(iconX, math.floor((rowH - 24) / 2)), 24, 103)
                if thumb then
                    iconObj = thumb
                    iconPad = 32
                end
            elseif hasUnit then
                iconObj = new("Frame", {
                    BackgroundColor3 = C.header,
                    BorderSizePixel = 0,
                    Position = UDim2.fromOffset(iconX, math.floor((rowH - 26) / 2)),
                    Size = UDim2.fromOffset(26, 26),
                    ZIndex = 103,
                }, row)
                corner(iconObj, 6)
                iconPad = 34
                table.insert(lazyThumbs, {
                    slot = iconObj,
                    unitId = item.unitId,
                    unitModel = item.unitModel,
                    displayName = tostring(item.label or item.value or ""),
                    rarity = tostring(item.meta or ""),
                    top = (idx - 1) * rowStep,
                    bottom = idx * rowStep,
                    vp = nil,
                })
            elseif hasVec then
                iconObj = makeVectorIcon(row, item.iconKind or "sun", item.iconColor, 103)
                iconObj.Size = UDim2.fromOffset(22, 22)
                iconObj.Position = UDim2.fromOffset(iconX, math.floor((rowH - 22) / 2))
                iconPad = 30
            end

            local hasMeta = item.meta and tostring(item.meta) ~= ""
            local textLeft = iconObj and (iconX + iconPad) or (isSelected and 14 or 10)
            local rightReserve = (isSelected and 24 or 10) + (hasMeta and 58 or 0)
            local optLbl = label(row, tostring(item.label or item.value), { textLeft, 0, 1, -(rightReserve + textLeft), 1, 0 }, 12,
                isSelected and C.focus or C.text, isSelected and BOLD or FONT)
            optLbl.TextTruncate = Enum.TextTruncate.AtEnd
            optLbl.ZIndex = 103

            local metaLbl = nil
            if hasMeta then
                metaLbl = label(row, tostring(item.meta), { 0, 0, 0, 56, 1, 0 }, 11, C.muted, FONT, Enum.TextXAlignment.Right)
                metaLbl.Position = UDim2.new(1, -(isSelected and 78 or 64), 0, 0)
                metaLbl.ZIndex = 103
            end

            local checkLbl = label(row, "✓", { 0, 0, 0, 20, 1, 0 }, 12, C.purple, BOLD, Enum.TextXAlignment.Center)
            checkLbl.Position = UDim2.new(1, -24, 0, 0)
            checkLbl.Visible = isSelected
            checkLbl.ZIndex = 103

            local rowSelected = isSelected
            local function paintRowVisual(sel)
                rowSelected = sel
                row.BackgroundColor3 = sel and C.accentSurface or C.card
                row.BackgroundTransparency = sel and 0 or 1
                bar.Visible = sel
                checkLbl.Visible = sel
                local ix = sel and 12 or 8
                if iconObj then
                    iconObj.Position = UDim2.fromOffset(ix, iconObj.Position.Y.Offset)
                end
                local tl = iconObj and (ix + iconPad) or (sel and 14 or 10)
                local rr = (sel and 24 or 10) + (hasMeta and 58 or 0)
                optLbl.Position = UDim2.fromOffset(tl, 0)
                optLbl.Size = UDim2.new(1, -(rr + tl), 1, 0)
                optLbl.TextColor3 = sel and C.focus or C.text
                optLbl.Font = sel and BOLD or FONT
                if metaLbl then
                    metaLbl.Position = UDim2.new(1, -(sel and 78 or 64), 0, 0)
                end
            end

            table.insert(dropdownRowConnections, row.MouseEnter:Connect(function()
                if not rowSelected then
                    row.BackgroundColor3 = C.raised
                    row.BackgroundTransparency = 0
                end
            end))
            table.insert(dropdownRowConnections, row.MouseLeave:Connect(function()
                if not rowSelected then
                    row.BackgroundTransparency = 1
                end
            end))

            table.insert(dropdownRowConnections, row.Activated:Connect(function()
                if config.multi then
                    local nextVal = not (selectedMap[item.value] == true)
                    selectedMap[item.value] = nextVal or nil
                    paintRowVisual(nextVal)
                    updateMultiBar(selectedMap)
                    if config.onMultiChange then config.onMultiChange(selectedMap, item) end
                else
                    closeDropdown(true)
                    if config.onSelect then config.onSelect(item) end
                end
            end))
        end

        if #filtered > showCount then
            local rem = #filtered - showCount
            local moreBtn = new("TextButton", {
                Name = "ShowMore",
                BackgroundColor3 = C.header,
                BorderSizePixel = 0,
                Size = UDim2.new(1, 0, 0, 30),
                Text = string.format("Show more (%d left) · or search above", rem),
                TextColor3 = C.purple,
                TextSize = 11,
                Font = BOLD,
                AutoButtonColor = false,
                LayoutOrder = showCount + 1,
                ZIndex = 102,
            }, dropdownList)
            corner(moreBtn, 8)
            table.insert(dropdownRowConnections, moreBtn.Activated:Connect(function()
                local curY = dropdownList.CanvasPosition.Y
                renderLimit += 120
                renderRows(dropdownSearch.Text, curY)
            end))
        end

        if keepScrollY ~= nil then
            dropdownList.CanvasPosition = Vector2.new(0, keepScrollY)
        elseif not config.multi and selectedIndex and selectedIndex > maxRows then
            dropdownList.CanvasPosition = Vector2.new(0, math.max(0, (selectedIndex - 2) * rowStep))
        else
            dropdownList.CanvasPosition = Vector2.zero
        end

        if #lazyThumbs > 0 then
            local function syncLazyThumbs()
                local viewTop = dropdownList.CanvasPosition.Y - rowStep * 2
                local viewH = dropdownList.AbsoluteSize.Y > 0 and dropdownList.AbsoluteSize.Y or maxMenuH
                local viewBottom = dropdownList.CanvasPosition.Y + viewH + rowStep * 2
                for _, entry in ipairs(lazyThumbs) do
                    local inView = entry.bottom >= viewTop and entry.top <= viewBottom and entry.slot.Parent ~= nil
                    if inView and not entry.vp then
                        local okT, vpObj = pcall(
                            makeUnitPortraitThumb,
                            entry.slot,
                            entry.unitId,
                            entry.unitModel,
                            UDim2.fromOffset(0, 0),
                            26,
                            104,
                            entry.displayName,
                            entry.rarity
                        )
                        if okT and vpObj then
                            entry.vp = vpObj
                        end
                    elseif not inView and entry.vp then
                        pcall(function() entry.vp:Destroy() end)
                        entry.vp = nil
                    end
                end
            end
            table.insert(dropdownRowConnections, dropdownList:GetPropertyChangedSignal("CanvasPosition"):Connect(syncLazyThumbs))
            syncLazyThumbs()
        end
    end

    local okRender, renderErr = xpcall(function()
        renderRows("")
    end, debug.traceback)
    restoreUiCapability()
    if not okRender then
        warn("[BBP UI] openDropdown render err:", renderErr)
        closeDropdown(true)
        return
    end

    if showMultiBar then
        table.insert(dropdownSessionConnections, dropdownClearBtn.Activated:Connect(function()
            if not (S.activeDropdown and S.activeDropdown.anchor == config.anchor) then return end
            local map = config.getSelectedMap and config.getSelectedMap() or config.selectedSet
            if type(map) == "table" then
                table.clear(map)
            else
                map = {}
            end
            if config.onMultiChange then config.onMultiChange(map, nil) end
            renderRows(dropdownSearch.Text, 0)
        end))
    end
    if showSearch then
        table.insert(dropdownSessionConnections, dropdownSearch:GetPropertyChangedSignal("Text"):Connect(function()
            if S.activeDropdown and S.activeDropdown.anchor == config.anchor then
                renderLimit = 120
                renderRows(dropdownSearch.Text)
            end
        end))
    end

    dropdownBackdrop.Visible = true
    dropdownScale.Scale = 0.96
    dropdownMenu.Visible = true
    animate(dropdownScale, { Scale = 1 }, 0.14)
end

local tabTitles = {
    "Main", "Summer Event", "Events & Stadium",
    "Auto Play", "Match & Skills", "Unit Settings", "Macro & Setups",
    "Progression",
    "Misc & Visual", "Settings",
}
local compactTitles = { "Main", "Summer", "Events", "Play", "Skills", "Units", "Macro", "Prog", "Misc", "Config" }
local tabButtons, tabPages = {}, {}
local pagePosition = UDim2.fromOffset(6, 4)
local tabFade = new("Frame", {
    Name = "TabFade", BackgroundColor3 = C.base, BackgroundTransparency = 1,
    BorderSizePixel = 0, Position = pagePosition, Size = UDim2.new(1, -12, 1, -8),
    Interactable = false, ZIndex = 3,
}, pane)
local tabIndicator = new("Frame", {
    Name = "SelectedIndicator", BackgroundColor3 = C.pink, BorderSizePixel = 0, ZIndex = 3,
}, tabScroll)
corner(tabIndicator, 2)

local function newTabScroll(parent, name, position, size, visible)
    local scroll = new("ScrollingFrame", {
        Name = name,
        BackgroundTransparency = 1, BorderSizePixel = 0,
        Position = position, Size = size,
        ScrollBarThickness = 5, ScrollBarImageColor3 = C.dim,
        ScrollingDirection = Enum.ScrollingDirection.Y, VerticalScrollBarInset = Enum.ScrollBarInset.Always,
        CanvasSize = UDim2.fromOffset(0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
        Visible = visible,
    }, parent)
    new("UIPadding", {
        PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8),
        PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 12),
    }, scroll)
    new("UIListLayout", {
        Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder,
    }, scroll)
    return scroll
end

local tabIcons = { "lobby", "sun", "bolt", "grid", "bolt", "layers", "grid", "layers", "lobby", "sliders" }
local tabBadgeRefs = {}
UI.tabSectionHeaders = {}
UI.tabCountBadges = {}
UI.tabYPositions = {}
do
    local sections = { [1] = "FARM", [4] = "PLAY", [8] = "UPGRADE", [9] = "SYSTEM" }
    local yCursor = 8
    for i, title in ipairs(tabTitles) do
        if sections[i] then
            if i > 1 then
                yCursor += 6
                new("Frame", {
                    Name = "SecDiv_" .. sections[i],
                    BackgroundColor3 = C.border, BackgroundTransparency = 0.35, BorderSizePixel = 0,
                    Position = UDim2.fromOffset(12, yCursor), Size = UDim2.new(1, -24, 0, 1),
                }, tabScroll)
                yCursor += 8
            end
            local secLbl = label(tabScroll, sections[i], { 14, yCursor, 1, -24, 0, 15 }, 9, C.dim, BOLD)
            secLbl.Name = "Section_" .. sections[i]
            UI.tabSectionHeaders[i] = secLbl
            yCursor += 19
        end
        UI.tabYPositions[i] = yCursor
        local b = new("TextButton", {
            Name = "Navigate" .. i,
            AutoButtonColor = false,
            BackgroundColor3 = i == 1 and C.accentSurface or C.header,
            BackgroundTransparency = i == 1 and 0 or 1,
            BorderSizePixel = 0,
            Position = UDim2.fromOffset(8, yCursor),
            Size = UDim2.new(1, -16, 0, 34),
            Text = title,
            TextColor3 = i == 1 and C.text or C.muted,
            TextSize = 12,
            Font = i == 1 and BOLD or FONT,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, tabScroll)
        corner(b, 8)
        tabButtons[i] = b
        new("UIPadding", { PaddingLeft = UDim.new(0, 34), PaddingRight = UDim.new(0, 30) }, b)
        local iconBadge = makeVectorIcon(b, tabIcons[i] or "lobby", i == 1 and C.pink or C.muted)
        iconBadge.Size = UDim2.fromOffset(16, 16)
        iconBadge.AnchorPoint = Vector2.new(0, 0.5)
        iconBadge.Position = UDim2.new(0, -24, 0.5, 0)
        tabBadgeRefs[i] = iconBadge

        local cntBg = new("Frame", {
            Name = "ActiveCount",
            BackgroundColor3 = C.countBg,
            BorderSizePixel = 0,
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, 22, 0.5, 0),
            Size = UDim2.fromOffset(20, 18),
            Visible = false,
        }, b)
        corner(cntBg, 5)
        local cntLbl = label(cntBg, "0", { 0, 0, 1, 0, 1, 0 }, 10, C.focus, BOLD, Enum.TextXAlignment.Center)
        table.insert(themeRegistry.countBadges, { bg = cntBg, lbl = cntLbl })
        UI.tabCountBadges[i] = { frame = cntBg, label = cntLbl }

        tabPages[i] = new("Frame", {
            Name = "Tab" .. i, BackgroundTransparency = 1, Position = pagePosition,
            Size = UDim2.new(1, -12, 1, -8), ClipsDescendants = true, Visible = i == 1,
        }, pane)
        yCursor += 37
    end
end

local function clampWindowPosition(x, y, width, height)
    local viewport = root.AbsoluteSize
    local halfWidth = width / 2
    return UDim2.fromOffset(
        math.clamp(x, halfWidth, math.max(halfWidth, viewport.X - halfWidth)),
        math.clamp(y, 0, math.max(0, viewport.Y - height))
    )
end

local function positionTabIndicator(animated)
    local horizontal = S.horizontalTabs
    local index = S.currentTab
    local yPos = (UI.tabYPositions and UI.tabYPositions[index]) or (8 + (index - 1) * 37)
    local position = horizontal and UDim2.new((index - 0.5) / #tabTitles, 0, 0, 40)
        or UDim2.fromOffset(8, yPos + 7)
    tabIndicator.AnchorPoint = horizontal and Vector2.new(0.5, 0) or Vector2.zero
    tabIndicator.Size = horizontal and UDim2.new(0.5 / #tabTitles, -4, 0, 2) or UDim2.fromOffset(3, 20)
    if animated then
        animate(tabIndicator, { Position = position }, 0.22, nil, Enum.EasingDirection.InOut)
    else
        cancelAnimation(tabIndicator)
        tabIndicator.Position = position
    end
end

local function layoutWindow(animated)
    local viewport = root.AbsoluteSize
    local width = math.max(1, math.min(WIDTH, viewport.X - 20))
    local height = math.max(1, math.min(HEIGHT, viewport.Y - 20))
    local stackMetrics = width < 660
    local horizontalTabs = stackMetrics or height < 420
    local headerHeight = 52
    local footerHeight = 44
    local windowHeight = S.minimized and headerHeight or height
    local windowSize = UDim2.fromOffset(width, windowHeight)
    local position = UDim2.new(0.5, 0, 0.5, -height / 2)
    if S.windowPosition then
        position = clampWindowPosition(S.windowPosition.X, S.windowPosition.Y, width, windowHeight)
    end
    S.horizontalTabs = horizontalTabs
    if animated then
        body.Visible = true
        body.Interactable = not S.minimized
        animate(main, { Size = windowSize, Position = position }, 0.28, function()
            body.Visible = not S.minimized
        end, Enum.EasingDirection.InOut)
    else
        cancelAnimation(main)
        main.Size = windowSize
        main.Position = position
        body.Visible = not S.minimized
        body.Interactable = not S.minimized
    end

    header.Size = UDim2.new(1, 0, 0, headerHeight)
    body.Position = UDim2.fromOffset(0, headerHeight)
    body.Size = UDim2.new(1, 0, 0, math.max(0, height - headerHeight))

    UI.clockLabel.Visible = not stackMetrics
    yen.Position = UDim2.new(1, -412, 0, 27)
    yen.Size = UDim2.fromOffset(130, 16)
    yen.Visible = not stackMetrics
    if UI.searchButton then
        UI.searchButton.Visible = not stackMetrics
    end

    local sideW = 178
    sidebar.Position = UDim2.fromOffset(0, 0)
    sidebar.Size = horizontalTabs and UDim2.new(1, 0, 0, 44) or UDim2.new(0, sideW, 1, -footerHeight)
    tabScroll.Size = horizontalTabs and UDim2.fromScale(1, 1) or UDim2.new(1, -1, 1, 0)
    tabScroll.ScrollingDirection = horizontalTabs and Enum.ScrollingDirection.X or Enum.ScrollingDirection.Y
    pane.Position = horizontalTabs and UDim2.fromOffset(0, 44) or UDim2.fromOffset(sideW, 0)
    pane.Size = horizontalTabs and UDim2.new(1, 0, 1, -footerHeight - 44) or UDim2.new(1, -sideW, 1, -footerHeight)
    for _, secLbl in pairs(UI.tabSectionHeaders or {}) do
        secLbl.Visible = not horizontalTabs
    end
    for i, b in ipairs(tabButtons) do
        b.Text = stackMetrics and compactTitles[i] or tabTitles[i]
        b.TextSize = stackMetrics and 11 or 12
        b.TextXAlignment = horizontalTabs and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left
        b.UIPadding.PaddingLeft = UDim.new(0, horizontalTabs and 0 or 34)
        b.UIPadding.PaddingRight = UDim.new(0, horizontalTabs and 0 or 30)
        if tabBadgeRefs[i] then
            tabBadgeRefs[i].Visible = not horizontalTabs
        end
        if horizontalTabs then
            b.Position = UDim2.new((i - 1) / #tabButtons, 3, 0, 4)
            b.Size = UDim2.new(1 / #tabButtons, -6, 0, 36)
        else
            b.Position = UDim2.fromOffset(8, UI.tabYPositions[i] or (8 + (i - 1) * 37))
            b.Size = UDim2.new(1, -16, 0, 34)
        end
    end
    positionTabIndicator(false)

    footer.Size = UDim2.new(1, 0, 0, footerHeight)
end

layoutWindow()
addConnection(root:GetPropertyChangedSignal("AbsoluteSize"), layoutWindow)

local uiTasks = {}
local function enqueueUiTask(fn)
    if not S.disposed and type(fn) == "function" then
        table.insert(uiTasks, fn)
    end
end

local function escRich(s)
    return tostring(s or "")
        :gsub("&", "&amp;")
        :gsub("<", "&lt;")
        :gsub(">", "&gt;")
end

local function fmtYenCompact(n)
    n = math.max(0, math.floor(tonumber(n) or 0))
    if n >= 1000000 then
        return string.format("%.2fM", n / 1000000)
    elseif n >= 10000 then
        return string.format("%.1fk", n / 1000)
    end
    return prettyNumber(n)
end

local function setBrainChip(tag, color)
    if not UI.brainChip then return end
    if S._lastBrainTag ~= tag then
        S._lastBrainTag = tag
        UI.brainTag.Text = tag
    end
    if S._lastBrainColor ~= color then
        S._lastBrainColor = color
        UI.brainDot.BackgroundColor3 = color
        UI.brainTag.TextColor3 = color
        if UI.brainChipStroke then
            UI.brainChipStroke.Color = color
            UI.brainChipStroke.Transparency = (color == C.dim) and 0.65 or 0.35
        end
    end
end

local function showMessage(s)
    restoreUiCapability()
    local msg = tostring(s or "")
    S.toastText = msg
    S.toastUntil = os.clock() + 2.2
    setBrainChip("SYNC", C.pink)
    UI.footerHint.Text = "<font color=\"#F0F2F8\">" .. escRich(msg) .. "</font>"
end

local function shouldPlaceEngineRun()
    return placeCfg.AutoPlace == true
        or placeCfg.AutoUpgrade == true
        or placeCfg.AutoStart == true
        or placeCfg.AutoSkip == true
        or placeCfg.AutoUseAbilities == true
        or placeCfg.AutoCommander == true
        or placeCfg.AutoWindsong == true
        or placeCfg.AutoElfy == true
        or placeCfg.AutoSellFarmsAtWave == true
        or placeCfg.AutoSellAllAtWave == true
        or placeCfg.AntiPunishments == true
        or placeCfg.ShowNextPlacement == true
        or placeCfg.ShowPlaceArea == true
end

local function shouldMainEngineRun()
    if AutoMain and type(AutoMain.IsAnyJoinEnabled) == "function" then
        local ok, anyOn = pcall(AutoMain.IsAnyJoinEnabled, mainCfg)
        if ok and anyOn == true then return true end
    end
    local anyModeJoin = mainCfg.AutoJoin == true
        or mainCfg.AutoDailyChallenge == true
        or mainCfg.AutoChallenge == true
    if not anyModeJoin and type(mainCfg.ModeAutoJoin) == "table" then
        for _, en in pairs(mainCfg.ModeAutoJoin) do
            if en == true then anyModeJoin = true break end
        end
    end
    return anyModeJoin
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

local function shouldSummerEngineRun()
    return summerCfg.AutoJoinSummerHunt == true
        or summerCfg.AutoClaimMapBoard == true
        or summerCfg.AutoEventQuests == true
        or summerCfg.LeaveIfLowLevelPlayer == true
        or summerCfg.LeaveIfFewPlayers == true
        or summerCfg.AutoBuyTravelingMerchant == true
        or summerCfg.AutoPickCards == true
        or summerCfg.BestForEventCurrency == true
        or summerCfg.AutoDeleteCharms == true
end

local function shouldWebhookEngineRun()
    return webhookCfg.Enabled == true and tostring(webhookCfg.WebhookUrl or ""):match("^%s*(.-)%s*$") ~= ""
end

local function shouldMiscEngineRun()
    return miscCfg.AutoTakeMissions == true
        or miscCfg.AutoTakeNpcDaily == true
        or miscCfg.AutoClaimQuests == true
        or miscCfg.AutoClaimBattlepass == true
        or miscCfg.AutoClaimDailyReward == true
        or miscCfg.AutoClaimLevelRewards == true
        or miscCfg.AutoRedeemAllCodes == true
        or miscCfg.AutoBuyGoldShop == true
        or miscCfg.AutoSummon == true
        or miscCfg.HideSummonPopup == true
        or miscCfg.AutoSellUnits == true
        or miscCfg.AutoSellSkins == true
        or miscCfg.AntiAFK == true
        or miscCfg.AutoReconnect == true
        or miscCfg.LowGraphics == true
        or miscCfg.HideOtherPlayers == true
        or miscCfg.HideUnitsEffects == true
        or miscCfg.DeleteMap == true
        or miscCfg.BlackScreen == true
        or (tonumber(miscCfg.FpsCap) or 0) > 0
end

local function shouldEventsEngineRun()
    return eventsCfg.AutoStadium == true
        or eventsCfg.AutoJoinMistyVillage == true
        or eventsCfg.AutoJoinEventTower == true
        or eventsCfg.AutoNextEventFloor == true
        or eventsCfg.AutoBuyDefenses == true
        or eventsCfg.AutoPlaceDefenses == true
        or eventsCfg.AutoRepairDefenses == true
        or eventsCfg.AutoPutScarletOre == true
        or eventsCfg.AutoCollectSwords == true
        or eventsCfg.AutoUpgradeForge == true
        or eventsCfg.AutoUpgradeSwordsmith == true
        or eventsCfg.AutoDungeon == true
        or eventsCfg.AutoFarmKeys == true
        or eventsCfg.AutoCursedWomb == true
end

local function shouldExtrasEngineRun()
    return extrasCfg.AutoRelics == true
        or extrasCfg.AutoEvolve == true
        or extrasCfg.AutoWorthiness == true
        or extrasCfg.BackToLobbyOnDailyReset == true
        or extrasCfg.AutoTeamSwap == true
        or extrasCfg.PlayMacro == true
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

local function matchAvailable()
    local src = ReplicatedStorage:FindFirstChild("src")
    local endpoints = ReplicatedStorage:FindFirstChild("endpoints")
    return workspace:FindFirstChild("_BASES") ~= nil
        and workspace:FindFirstChild("_terrain") ~= nil
        and src and src:FindFirstChild("Loader") ~= nil
        and endpoints and endpoints:FindFirstChild("client_to_server") ~= nil
end

local function syncEnginesLive()
    if type(extrasCfg) == "table" and type(extrasCfg.JoinPriority) == "table" then
        ENV._AA_JOIN_PRIORITY = copyShallowDeep(extrasCfg.JoinPriority)
    end
    local function syncExtraEngine(eng, want, runningKey, cfgObj, label)
        if not eng then return end
        if type(eng.SetConfig) == "function" then pcall(eng.SetConfig, cfgObj) end
        if want and not S[runningKey] then
            local ok, err = pcall(eng.Start, cfgObj)
            if ok then S[runningKey] = true else warn("[AP UI] " .. label .. ":", err) end
        elseif not want and S[runningKey] then
            pcall(eng.Stop)
            S[runningKey] = false
        end
    end

    -- Sync AutoMisc FIRST so Lobby Quests & Rewards pre-farm gate arms before any AutoJoin starts
    syncExtraEngine(AutoMisc, shouldMiscEngineRun(), "miscRunning", miscCfg, "AutoMisc")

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

    -- Sync AutoSummer automatically from Summer Events toggles
    local wantSummer = shouldSummerEngineRun()
    if AutoSummer then
        if type(AutoSummer.SetConfig) == "function" then
            pcall(AutoSummer.SetConfig, summerCfg)
        end
        if wantSummer and not S.summerRunning then
            local ok, err = pcall(AutoSummer.Start, summerCfg)
            if ok then
                S.summerRunning = true
                showMessage("Summer active")
            else
                warn("[AP UI] AutoSummer start failed:", err)
                showMessage("Summer error")
            end
        elseif not wantSummer and S.summerRunning then
            pcall(AutoSummer.Stop)
            S.summerRunning = false
            showMessage("Summer stopped")
        elseif wantSummer and S.summerRunning then
            showMessage("Summer updated")
        end
        if UI.refreshSummerTelemetry then pcall(UI.refreshSummerTelemetry) end
    end

    -- Sync AutoWebhook automatically from Webhook settings
    local wantWebhook = shouldWebhookEngineRun()
    if AutoWebhook then
        if type(AutoWebhook.SetConfig) == "function" then
            pcall(AutoWebhook.SetConfig, webhookCfg)
        end
        if wantWebhook and not S.webhookRunning then
            local ok, err = pcall(AutoWebhook.Start, webhookCfg)
            if ok then
                S.webhookRunning = true
                showMessage("Webhook active")
            else
                warn("[AP UI] AutoWebhook start failed:", err)
                showMessage("Webhook error")
            end
        elseif not wantWebhook and S.webhookRunning then
            pcall(AutoWebhook.Stop)
            S.webhookRunning = false
            showMessage("Webhook stopped")
        end
    end

    syncExtraEngine(AutoEvents, shouldEventsEngineRun(), "eventsRunning", eventsCfg, "AutoEvents")
    syncExtraEngine(AutoExtras, shouldExtrasEngineRun(), "extrasRunning", extrasCfg, "AutoExtras")
end

local function repaintSlotPaths()
    for _, view in pairs(slotViews) do
        view.repaintPath()
    end
end

UI.refreshTabCounts = function()
    local function countTrue(tbl, keys)
        local n = 0
        if type(tbl) ~= "table" then return 0 end
        for _, k in ipairs(keys) do
            if tbl[k] == true then n += 1 end
        end
        return n
    end
    local mainJoinCount = 0
    local countedModes = {}
    if type(mainCfg.ModeAutoJoin) == "table" then
        for mk, en in pairs(mainCfg.ModeAutoJoin) do
            if en == true then
                countedModes[mk] = true
                mainJoinCount += 1
            end
        end
    end
    if mainCfg.AutoJoin == true and mainCfg.ModeKind and not countedModes[mainCfg.ModeKind] then
        countedModes[mainCfg.ModeKind] = true
        mainJoinCount += 1
    end
    if mainCfg.AutoDailyChallenge == true and not countedModes.DailyChallenge then
        countedModes.DailyChallenge = true
        mainJoinCount += 1
    end
    if mainCfg.AutoChallenge == true and not countedModes.Challenge then
        countedModes.Challenge = true
        mainJoinCount += 1
    end
    local counts = {
        [1] = mainJoinCount + countTrue(mainCfg, { "AutoStartLobby", "AutoJoinOtherPortals", "AutoDeletePortals", "AutoClaimClearRewards", "AutoReplay", "AutoNextStory", "AutoNextRoom", "AutoNextPortal", "AutoLeave" }),
        [2] = countTrue(summerCfg, { "AutoJoinSummerHunt", "AutoClaimMapBoard", "AutoEventQuests", "LeaveIfLowLevelPlayer", "LeaveIfFewPlayers", "AutoBuyTravelingMerchant", "AutoPickCards", "BestForEventCurrency", "AutoDeleteCharms" }),
        [3] = countTrue(eventsCfg, { "AutoStadium", "AutoJoinMistyVillage", "AutoMistyQuests", "AutoJoinEventTower", "AutoNextEventFloor", "AutoBuyDefenses", "AutoPlaceDefenses", "AutoRepairDefenses", "AutoPutScarletOre", "AutoCollectSwords", "AutoUpgradeForge", "AutoUpgradeSwordsmith", "AutoDungeon", "AutoFarmKeys", "AutoCursedWomb" }),
        [4] = countTrue(placeCfg, { "AutoPlace", "AutoUpgrade", "UpgradeFarmsFirst", "SmartFarmUpgrade", "AttackLeakedEnemies", "PlaceAnywhere", "AutoUseAbilities", "AntiPunishments", "ShowNextPlacement", "ShowPlaceArea" }),
        [5] = countTrue(placeCfg, { "AutoStart", "AutoSkip", "AutoCommander", "AutoWindsong", "AutoElfy", "AutoSellFarmsAtWave", "AutoSellAllAtWave" }) + countTrue(mainCfg, { "VoteLoseAtWave", "AutoLeaveAtWave" }),
        [6] = 0,
        [7] = countTrue(extrasCfg, { "PlayMacro", "WorksOnAnyMap", "AutoEquipMacroUnits" }),
        [8] = countTrue(extrasCfg, { "AutoRelics", "AutoEvolve", "AutoWorthiness", "BackToLobbyOnDailyReset", "AutoTeamSwap" }),
        [9] = countTrue(miscCfg, { "AutoTakeMissions", "AutoTakeNpcDaily", "AutoClaimQuests", "AutoClaimBattlepass", "AutoClaimDailyReward", "AutoClaimLevelRewards", "AutoRedeemAllCodes", "AutoBuyGoldShop", "AutoSummon", "HideSummonPopup", "AutoSellUnits", "AutoSellSkins", "AntiAFK", "AutoReconnect", "LowGraphics", "HideOtherPlayers", "HideUnitsEffects", "DeleteMap", "BlackScreen" }),
        [10] = (webhookCfg.Enabled == true and 1 or 0) + (metaCfg.AutoLoadTeleport == true and 1 or 0),
    }
    for i, badge in pairs(UI.tabCountBadges or {}) do
        local c = counts[i] or 0
        badge.frame.Visible = (c > 0) and (not S.horizontalTabs)
        badge.label.Text = tostring(c)
    end
end

local function onConfigCommit()
    syncEnginesLive()
    if UI.refreshTabCounts then pcall(UI.refreshTabCounts) end
    scheduleAutoSave()
end

local function repaintAll()
    for _, fn in ipairs(repainters) do
        pcall(fn)
    end
    if UI.refreshTabCounts then pcall(UI.refreshTabCounts) end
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
    closeDropdown(true)
    local originPos = input.Position
    local start
    capture(input, function(pos)
        if S.disposed or not S.visible then return end
        local delta = pos - originPos
        if not start then
            if delta.Magnitude < 3 then return end
            if tweens[main] then layoutWindow() end
            cancelAnimation(windowScale)
            local sc = getUiScale()
            windowScale.Scale = sc
            start = main.AbsolutePosition - root.AbsolutePosition + Vector2.new((main.Size.X.Offset * sc) / 2, 0)
        end
        local sc = getUiScale()
        local position = clampWindowPosition(start.X + delta.X, start.Y + delta.Y, main.Size.X.Offset * sc, main.Size.Y.Offset * sc)
        S.windowPosition = Vector2.new(position.X.Offset, position.Y.Offset)
        main.Position = position
    end)
end)

-- Reusable Widget Builders
local function controlCard(parent, height, flat)
    local card = new("Frame", {
        BackgroundColor3 = C.raised,
        BackgroundTransparency = flat and 1 or 0,
        BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, height),
    }, parent)
    if not flat then
        corner(card, 10)
        stroke(card)
    end
    return card
end

local function bindControlFeedback(control, outline, restingColor, flat)
    local hovered, focused, held = false, false, false
    local function repaint()
        if not control.Selectable then held = false end
        local color = restingColor
        if control.Selectable and (hovered or focused) then color = C.surfaceHover end
        if held then color = C.accentSurface end
        local background = { BackgroundColor3 = color }
        local isOpenAnchor = S.activeDropdown and S.activeDropdown.anchor == control
        local border = { Color = (isOpenAnchor and C.purple) or (focused and control.Selectable and C.focus) or C.border }
        if flat then
            background.BackgroundTransparency = control.Selectable and (hovered or focused or held) and 0 or 1
            border.Transparency = focused and control.Selectable and 0 or 1
        end
        animate(control, background, held and 0.10 or 0.18)
        animate(outline, border, 0.18)
    end
    addConnection(control.MouseEnter, function()
        hovered = true
        repaint()
    end)
    addConnection(control.MouseLeave, function()
        hovered = false
        held = false
        repaint()
    end)
    addConnection(control.MouseButton1Down, function()
        held = true
        repaint()
    end)
    addConnection(control.MouseButton1Up, function()
        held = false
        repaint()
    end)
    addConnection(control.SelectionGained, function()
        focused = true
        repaint()
    end)
    addConnection(control.SelectionLost, function()
        focused = false
        repaint()
    end)
    addConnection(control:GetPropertyChangedSignal("Selectable"), repaint)
end

local function controlButton(parent, text, position, size, textSize)
    local control = button(parent, text, position, size, C.card, C.text, textSize)
    control.AutoButtonColor = false
    bindControlFeedback(control, stroke(control), C.card)
    return control
end

local function revealValue(value)
    cancelAnimation(value)
    value.TextTransparency = 0.34
    animate(value, { TextTransparency = 0 }, 0.24)
end

local function switchIndicator(parent, position, accent)
    local indicator = new("Frame", {
        BackgroundTransparency = 1,
        Position = position,
        Size = UDim2.fromOffset(38, 20),
    }, parent)
    local track = new("Frame", {
        BackgroundColor3 = Color3.fromRGB(38, 38, 48),
        BorderSizePixel = 0,
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.fromOffset(38, 20),
    }, indicator)
    corner(track, 20)
    local grad = UI.applyXtGradient(track, false)
    local halo = stroke(track, Color3.fromRGB(52, 52, 66), 1, 0)
    local dot = new("Frame", {
        BackgroundColor3 = Color3.fromRGB(148, 152, 168),
        BorderSizePixel = 0,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Size = UDim2.fromOffset(14, 14),
        Position = UDim2.fromOffset(10, 10),
    }, track)
    corner(dot, 10)
    local lastState
    local swRec = { dot = dot, isOn = function() return lastState == true end }
    table.insert(themeRegistry.switches, swRec)
    return function(on, animated)
        if lastState == on then return end
        lastState = on
        grad.Enabled = on
        local fillColor = on and Color3.new(1, 1, 1) or Color3.fromRGB(38, 38, 48)
        local dotColor = on and C.thumbOn or Color3.fromRGB(148, 152, 168)
        local dotPosition = UDim2.fromOffset(on and 28 or 10, 10)
        local haloFade = on and 1 or 0
        if animated then
            animate(track, { BackgroundColor3 = fillColor }, 0.16)
            animate(halo, { Transparency = haloFade }, 0.16)
            animate(dot, { BackgroundColor3 = dotColor, Position = dotPosition }, 0.18)
        else
            cancelAnimation(track)
            cancelAnimation(halo)
            cancelAnimation(dot)
            track.BackgroundColor3 = fillColor
            halo.Transparency = haloFade
            dot.BackgroundColor3 = dotColor
            dot.Position = dotPosition
        end
    end
end

local function makeToggle(parent, title, description, read, write, opts)
    opts = opts or {}
    local compact = opts.compact == true
    local hasDescription = description and description ~= ""
    local row = new("TextButton", {
        Name = title,
        AutomaticSize = Enum.AutomaticSize.Y,
        AutoButtonColor = false,
        BackgroundColor3 = C.raised,
        BackgroundTransparency = compact and 1 or 0,
        BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, compact and 38 or 54),
        Text = title,
        TextTransparency = 1,
    }, parent)
    corner(row, 8)
    local outline = stroke(row, C.border, 1, compact and 1 or 0)
    if compact then
        new("Frame", {
            Name = "Hairline",
            BackgroundColor3 = Color3.fromRGB(28, 28, 42),
            BorderSizePixel = 0,
            AnchorPoint = Vector2.new(0, 1),
            Position = UDim2.new(0, 4, 1, 0),
            Size = UDim2.new(1, -8, 0, 1),
        }, row)
    end
    local copyX = compact and 6 or 12
    local copyY = compact and (hasDescription and 5 or 10) or 8
    local copy = new("Frame", {
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(copyX, copyY),
        Size = UDim2.new(1, compact and -60 or -68, 0, 0),
    }, row)
    new("UIPadding", { PaddingBottom = UDim.new(0, compact and copyY or 8) }, copy)
    new("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder }, copy)
    local heading = label(copy, title, { 0, 0, 1, 0, 0, 18 }, 13, C.text, FONT)
    heading.AutomaticSize = Enum.AutomaticSize.Y
    heading.TextWrapped = true
    heading.TextTruncate = Enum.TextTruncate.None
    heading.TextYAlignment = Enum.TextYAlignment.Top
    local noteLbl = nil
    if hasDescription then
        noteLbl = label(copy, description, { 0, 0, 1, 0, 0, 14 }, 10, C.dim)
        noteLbl.LayoutOrder = 1
        noteLbl.AutomaticSize = Enum.AutomaticSize.Y
        noteLbl.TextWrapped = true
        noteLbl.TextTruncate = Enum.TextTruncate.None
        noteLbl.TextYAlignment = Enum.TextYAlignment.Top
    end
    local paintSwitch = switchIndicator(row, UDim2.new(1, compact and -48 or -54, 0.5, -11), opts.accent or C.pink)
    local function repaint(animated)
        paintSwitch(read() == true, animated)
    end

    bindControlFeedback(row, outline, C.raised, compact)
    repaint(false)
    table.insert(repainters, function() repaint(false) end)
    addConnection(row.Activated, function()
        local nextVal = not read()
        write(nextVal)
        repaint(true)
        if opts.onChange then opts.onChange(nextVal) end
        if opts.commit ~= false then
            onConfigCommit()
        end
    end)
    return row, repaint, noteLbl
end

local function makeSlider(parent, title, lo, hi, step, read, write, formatValue, opts)
    opts = opts or {}
    local card = controlCard(parent, opts.height or 65, opts.flat)
    if not opts.hideTitle then
        label(card, title, { 14, 8, 1, -126, 0, 20 }, 12, C.text, FONT)
    end
    local valChip = new("Frame", {
        BackgroundColor3 = C.raised, BorderSizePixel = 0,
        Position = UDim2.new(1, -76, 0, 7), Size = UDim2.fromOffset(64, 21),
    }, card)
    corner(valChip, 6)
    stroke(valChip, C.border, 1, 0.25)
    local valueLabel = label(valChip, "", { 4, 0, 1, -8, 1, 0 }, 11, C.focus, BOLD, Enum.TextXAlignment.Center)
    table.insert(themeRegistry.sliderValues, valueLabel)
    local back = new("Frame", {
        BackgroundColor3 = C.border, BorderSizePixel = 0,
        Position = UDim2.new(0, 16, 1, -16), Size = UDim2.new(1, -32, 0, 4),
    }, card)
    corner(back, 4)
    local fill = new("Frame", {
        BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
        Size = UDim2.fromScale(0, 1),
    }, back)
    corner(fill, 4)
    UI.applyXtGradient(fill, true)
    local thumb = new("Frame", {
        BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(14, 14),
    }, back)
    corner(thumb, 14)
    local hit = new("Frame", {
        BackgroundTransparency = 1, BorderSizePixel = 0, Active = true,
        Position = UDim2.new(0, 9, 1, -28), Size = UDim2.new(1, -18, 0, 28),
        ZIndex = 2,
    }, card)

    local function isEnabled()
        return not opts.isEnabled or opts.isEnabled()
    end
    local hovered = false
    local function emphasizeThumb(emphasized)
        local diameter = emphasized and 19 or 16
        animate(thumb, {
            Size = UDim2.fromOffset(diameter, diameter),
            BackgroundColor3 = emphasized and C.focus or C.text,
        }, 0.17)
    end
    local function paint()
        local value = read()
        local display = value
        if display == nil then display = opts.fallbackValue and opts.fallbackValue() or lo end
        local t = math.clamp((display - lo) / math.max(0.0001, hi - lo), 0, 1)
        fill.Size = UDim2.fromScale(t, 1)
        thumb.Position = UDim2.fromScale(t, 0.5)
        local enabled = isEnabled()
        valueLabel.Text = enabled and formatValue(display) or (opts.disabledText and opts.disabledText() or "Global")
        valueLabel.TextColor3 = enabled and C.focus or C.muted
        hit.Active = enabled
        if not enabled and hovered then
            hovered = false
            emphasizeThumb(false)
        end
        local opacity = enabled and 0 or 0.55
        fill.BackgroundTransparency = opacity
        thumb.BackgroundTransparency = opacity
    end
    paint()
    table.insert(repainters, paint)

    addConnection(hit.MouseEnter, function()
        if isEnabled() then
            hovered = true
            emphasizeThumb(true)
        end
    end)
    addConnection(hit.MouseLeave, function()
        if hovered then
            hovered = false
            emphasizeThumb(false)
        end
    end)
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
            end
            paint()
        end, function()
            if changedDuring then
                onConfigCommit()
            end
        end)
    end)
    return card, paint
end

local function makeStepper(parent, caption, lo, hi, read, write)
    local holder = new("Frame", {
        BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1),
    }, parent)
    label(holder, caption, { 0, 0, 1, 0, 0, 19 }, 11, C.muted, BOLD)
    local minus = controlButton(holder, "−", UDim2.fromOffset(0, 22), UDim2.fromOffset(34, 32), 16)
    local valueLbl = label(holder, tostring(read()), { 38, 22, 1, -76, 0, 32 }, 13, C.text, BOLD, Enum.TextXAlignment.Center)
    local plus = controlButton(holder, "+", UDim2.new(1, -34, 0, 22), UDim2.fromOffset(34, 32), 16)
    local function paint()
        local current = read()
        local value = tonumber(current) or lo
        valueLbl.Text = tostring(current)
        minus.Selectable = value > lo
        minus.TextColor3 = minus.Selectable and C.text or C.dim
        plus.Selectable = value < hi
        plus.TextColor3 = plus.Selectable and C.text or C.dim
    end
    paint()
    table.insert(repainters, paint)
    local function alter(delta)
        local updated = math.clamp((tonumber(read()) or lo) + delta, lo, hi)
        if updated ~= read() then
            write(updated)
            paint()
            revealValue(valueLbl)
            onConfigCommit()
        end
    end
    addConnection(minus.Activated, function() alter(-1) end)
    addConnection(plus.Activated, function() alter(1) end)
    return holder, paint
end

local function createChevron(parent, color)
    local chevron = new("Frame", {
        Name = "Chevron",
        BackgroundTransparency = 1,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(1, -16, 0.5, 0),
        Size = UDim2.fromOffset(18, 18),
    }, parent)
    for _, arm in ipairs({ { -2.2, 42 }, { 2.2, -42 } }) do
        local bar = new("Frame", {
            BackgroundColor3 = color or C.muted,
            BorderSizePixel = 0,
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.5, arm[1], 0.5, 0.5),
            Size = UDim2.fromOffset(7, 2),
            Rotation = arm[2],
        }, chevron)
        corner(bar, 1)
    end
    return chevron
end

local function makeDropdownCard(parent, title, subtitle, getOptions, getSelected, onSelect, opts)
    opts = opts or {}
    local compact = opts.compact == true
    local card = controlCard(parent, compact and 44 or 91, compact)
    local subLbl
    if compact then
        card.Name = title
        card.AutomaticSize = Enum.AutomaticSize.Y
        local copy = new("Frame", {
            AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
            Position = UDim2.fromOffset(6, subtitle and subtitle ~= "" and 5 or 12),
            Size = UDim2.new(0.43, -10, 0, 0),
        }, card)
        new("UIPadding", { PaddingBottom = UDim.new(0, 5) }, copy)
        new("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder }, copy)
        local heading = label(copy, title, { 0, 0, 1, 0, 0, 18 }, 13, C.text, BOLD)
        subLbl = label(copy, subtitle or "", { 0, 0, 1, 0, 0, 14 }, 11, C.muted)
        subLbl.LayoutOrder = 1
        subLbl.Visible = subLbl.Text ~= ""
        for _, copyLabel in ipairs({ heading, subLbl }) do
            copyLabel.AutomaticSize = Enum.AutomaticSize.Y
            copyLabel.TextWrapped = true
            copyLabel.TextTruncate = Enum.TextTruncate.None
        end
    else
        label(card, title, { 14, 7, 1, -28, 0, 21 }, 13, C.text, BOLD)
        subLbl = label(card, subtitle or "", { 14, 28, 1, -28, 0, 16 }, 11, C.muted)
    end

    local triggerHeight = compact and 36 or 34
    local trigger = new("TextButton", {
        Name = compact and "Choices" or "Trigger",
        BackgroundColor3 = compact and C.header or C.card,
        BorderSizePixel = 0,
        Position = compact and UDim2.new(0.43, 0, 0.5, -triggerHeight / 2) or UDim2.fromOffset(14, 47),
        Size = compact and UDim2.new(0.57, -6, 0, triggerHeight) or UDim2.new(1, -28, 0, triggerHeight),
        Text = "",
        AutoButtonColor = false,
    }, card)
    corner(trigger, 8)
    local outline = stroke(trigger)
    bindControlFeedback(trigger, outline, compact and C.header or C.card)

    local thumbImg = new("ImageLabel", {
        Name = "SelectedIcon",
        BackgroundColor3 = C.card,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 7, 0.5, -11),
        Size = UDim2.fromOffset(22, 22),
        ScaleType = Enum.ScaleType.Crop,
        Visible = false,
    }, trigger)
    corner(thumbImg, 5)
    local valLbl = label(trigger, "", { 12, 0, 1, -34, 1, 0 }, 12, opts.color or C.focus, BOLD)
    valLbl.TextTruncate = Enum.TextTruncate.AtEnd
    local chevron = createChevron(trigger, C.muted)

    local function resolveSelection(options, selected)
        for _, item in ipairs(options or {}) do
            if item.value == selected then
                return tostring(item.label or item.value), item.icon
            end
        end
        if opts.formatSelected then
            return tostring(opts.formatSelected(selected)), nil
        end
        if selected ~= nil and tostring(selected) ~= "" then
            return tostring(selected), nil
        end
        return opts.placeholder or "Select…", nil
    end

    local function paint()
        local lblText, iconUri = resolveSelection(getOptions(), getSelected())
        valLbl.Text = lblText
        if type(iconUri) == "string" and iconUri ~= "" then
            thumbImg.Image = iconUri
            thumbImg.Visible = true
            valLbl.Position = UDim2.fromOffset(36, 0)
            valLbl.Size = UDim2.new(1, -58, 1, 0)
        else
            thumbImg.Visible = false
            valLbl.Position = UDim2.fromOffset(12, 0)
            valLbl.Size = UDim2.new(1, -34, 1, 0)
        end
    end
    paint()
    table.insert(repainters, paint)

    addConnection(trigger.Activated, function()
        restoreUiCapability()
        if type(opts.onBeforeOpen) == "function" then
            safeCallGame(opts.onBeforeOpen)
        end
        local options = getOptions() or {}
        openDropdown({
            anchor = trigger,
            chevron = chevron,
            outline = outline,
            items = options,
            selectedValue = getSelected(),
            searchable = opts.searchable,
            searchPlaceholder = opts.searchPlaceholder or ("Search " .. title:lower() .. "…"),
            minWidth = opts.minWidth or math.max(trigger.AbsoluteSize.X, 210),
            maxVisibleRows = opts.maxVisibleRows or 7,
            onSelect = function(item)
                if onSelect then onSelect(item) end
                paint()
                revealValue(valLbl)
                if opts.commit ~= false then onConfigCommit() end
            end,
        })
    end)

    return card, paint, subLbl
end

local function makeSegmentedCard(parent, title, subtitle, options, getSelected, onSelect, opts)
    opts = opts or {}
    local card = controlCard(parent, 44, true)
    card.Name = title
    card.AutomaticSize = Enum.AutomaticSize.Y
    local copy = new("Frame", {
        AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
        Position = UDim2.fromOffset(6, subtitle and subtitle ~= "" and 5 or 12),
        Size = UDim2.new(0.36, -10, 0, 0),
    }, card)
    new("UIPadding", { PaddingBottom = UDim.new(0, 5) }, copy)
    new("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder }, copy)
    local heading = label(copy, title, { 0, 0, 1, 0, 0, 18 }, 13, C.text, BOLD)
    local subLbl = label(copy, subtitle or "", { 0, 0, 1, 0, 0, 14 }, 11, C.muted)
    subLbl.LayoutOrder = 1
    subLbl.Visible = subLbl.Text ~= ""
    for _, copyLabel in ipairs({ heading, subLbl }) do
        copyLabel.AutomaticSize = Enum.AutomaticSize.Y
        copyLabel.TextWrapped = true
        copyLabel.TextTruncate = Enum.TextTruncate.None
    end

    local rail = new("Frame", {
        Name = "Choices",
        BackgroundColor3 = C.header,
        BorderSizePixel = 0,
        Position = UDim2.new(0.36, 0, 0.5, -18),
        Size = UDim2.new(0.64, -6, 0, 36),
    }, card)
    corner(rail, 8)
    stroke(rail)
    new("UIPadding", { PaddingLeft = UDim.new(0, 3), PaddingRight = UDim.new(0, 3), PaddingTop = UDim.new(0, 3), PaddingBottom = UDim.new(0, 3) }, rail)

    local count = math.max(1, #options)
    local segmentButtons = {}
    for idx, opt in ipairs(options) do
        local optValue = type(opt) == "table" and opt.value or opt
        local optLabel = type(opt) == "table" and (opt.label or tostring(opt.value)) or tostring(opt)
        local segBtn = new("TextButton", {
            Name = tostring(optValue),
            BackgroundColor3 = C.accentSurface,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Position = UDim2.new((idx - 1) / count, 1, 0, 0),
            Size = UDim2.new(1 / count, -2, 1, 0),
            Text = optLabel,
            TextColor3 = C.muted,
            TextSize = 10,
            Font = FONT,
            AutoButtonColor = false,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, rail)
        corner(segBtn, 6)
        local segStroke = stroke(segBtn, C.pink, 1, 1)
        local segGrad = UI.applyXtGradient(segBtn, false)
        segmentButtons[idx] = { value = optValue, button = segBtn, outline = segStroke, grad = segGrad, hovered = false }

        addConnection(segBtn.MouseEnter, function()
            segmentButtons[idx].hovered = true
            if getSelected() ~= optValue then
                animate(segBtn, { BackgroundColor3 = C.raised, BackgroundTransparency = 0 }, 0.14)
            end
        end)
        addConnection(segBtn.MouseLeave, function()
            segmentButtons[idx].hovered = false
            if getSelected() ~= optValue then
                animate(segBtn, { BackgroundTransparency = 1 }, 0.14)
            end
        end)
        addConnection(segBtn.Activated, function()
            closeDropdown(true)
            if getSelected() ~= optValue then
                if onSelect then onSelect(optValue) end
                if opts.commit ~= false then onConfigCommit() end
            end
            for _, entry in ipairs(segmentButtons) do
                local active = entry.value == getSelected()
                entry.button.Font = active and BOLD or FONT
                entry.grad.Enabled = active
                animate(entry.button, {
                    BackgroundColor3 = active and Color3.new(1, 1, 1) or C.raised,
                    BackgroundTransparency = active and 0 or (entry.hovered and 0 or 1),
                    TextColor3 = active and Color3.new(1, 1, 1) or C.muted,
                }, 0.16)
                animate(entry.outline, { Transparency = 1 }, 0.16)
            end
        end)
    end

    local function paint()
        local current = getSelected()
        for _, entry in ipairs(segmentButtons) do
            local active = entry.value == current
            entry.button.Font = active and BOLD or FONT
            entry.grad.Enabled = active
            entry.button.BackgroundColor3 = active and Color3.new(1, 1, 1) or C.raised
            entry.button.BackgroundTransparency = active and 0 or (entry.hovered and 0 or 1)
            entry.button.TextColor3 = active and Color3.new(1, 1, 1) or C.muted
            entry.outline.Transparency = 1
        end
    end
    paint()
    table.insert(repainters, paint)
    return card, paint, subLbl
end

local function makeMultiDropdownCard(parent, title, subtitle, getOptions, getSet, onChange, opts)
    opts = opts or {}
    local compact = opts.compact == true
    local card = controlCard(parent, compact and 44 or 91, compact)
    local subLbl
    if compact then
        card.Name = title
        card.AutomaticSize = Enum.AutomaticSize.Y
        local copy = new("Frame", {
            AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
            Position = UDim2.fromOffset(6, subtitle and subtitle ~= "" and 5 or 12),
            Size = UDim2.new(0.43, -10, 0, 0),
        }, card)
        new("UIPadding", { PaddingBottom = UDim.new(0, 5) }, copy)
        new("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder }, copy)
        local heading = label(copy, title, { 0, 0, 1, 0, 0, 18 }, 13, C.text, BOLD)
        subLbl = label(copy, subtitle or "", { 0, 0, 1, 0, 0, 14 }, 11, C.muted)
        subLbl.LayoutOrder = 1
        subLbl.Visible = subLbl.Text ~= ""
        for _, copyLabel in ipairs({ heading, subLbl }) do
            copyLabel.AutomaticSize = Enum.AutomaticSize.Y
            copyLabel.TextWrapped = true
            copyLabel.TextTruncate = Enum.TextTruncate.None
        end
    else
        label(card, title, { 14, 7, 1, -28, 0, 21 }, 13, C.text, BOLD)
        subLbl = label(card, subtitle or "", { 14, 28, 1, -28, 0, 16 }, 11, C.muted)
    end

    local triggerHeight = compact and 36 or 34
    local trigger = new("TextButton", {
        Name = compact and "Choices" or "Trigger",
        BackgroundColor3 = compact and C.header or C.card,
        BorderSizePixel = 0,
        Position = compact and UDim2.new(0.43, 0, 0.5, -triggerHeight / 2) or UDim2.fromOffset(14, 47),
        Size = compact and UDim2.new(0.57, -6, 0, triggerHeight) or UDim2.new(1, -28, 0, triggerHeight),
        Text = "",
        AutoButtonColor = false,
    }, card)
    corner(trigger, 8)
    local outline = stroke(trigger)
    bindControlFeedback(trigger, outline, compact and C.header or C.card)

    local valLbl = label(trigger, "None", { 12, 0, 1, -34, 1, 0 }, 12, opts.color or C.focus, BOLD)
    valLbl.TextTruncate = Enum.TextTruncate.AtEnd
    local chevron = createChevron(trigger, C.muted)

    local function paint()
        local map = getSet() or {}
        local options = getOptions() or {}
        local count = 0
        local firstLabel = nil
        local labelByValue = {}
        for _, opt in ipairs(options) do
            labelByValue[opt.value] = opt.label or tostring(opt.value)
        end
        for k, v in pairs(map) do
            if v == true then
                count += 1
                if not firstLabel then
                    firstLabel = labelByValue[k] or tostring(k)
                end
            end
        end
        if count == 0 then
            valLbl.Text = "None"
            valLbl.TextColor3 = C.muted
        elseif count == 1 then
            valLbl.Text = firstLabel
            valLbl.TextColor3 = opts.color or C.focus
        else
            valLbl.Text = tostring(count) .. " selected"
            valLbl.TextColor3 = opts.color or C.focus
        end
    end
    paint()
    table.insert(repainters, paint)

    addConnection(trigger.Activated, function()
        restoreUiCapability()
        if type(opts.onBeforeOpen) == "function" then
            safeCallGame(opts.onBeforeOpen)
        end
        local options = getOptions() or {}
        openDropdown({
            anchor = trigger,
            chevron = chevron,
            outline = outline,
            items = options,
            multi = true,
            getSelectedMap = getSet,
            searchable = opts.searchable ~= false,
            searchPlaceholder = opts.searchPlaceholder or ("Search " .. title:lower() .. "…"),
            minWidth = opts.minWidth or math.max(trigger.AbsoluteSize.X, 220),
            maxVisibleRows = opts.maxVisibleRows or 7,
            onMultiChange = function(updatedMap)
                if onChange then onChange(updatedMap) end
                paint()
                if opts.commit ~= false then onConfigCommit() end
            end,
        })
    end)

    return card, paint, subLbl
end

local function makeWaveRuleCard(parent, title, desc, readOn, writeOn, readWave, writeWave, minW, maxW)
    local card = controlCard(parent, 94)
    label(card, title, { 14, 7, 1, -28, 0, 21 }, 13, C.text, BOLD)
    local description = label(card, desc or "", { 14, 28, 1, -28, 0, 18 }, 11, C.muted)
    description.TextWrapped = true
    local waveBox = new("Frame", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(14, 52),
        Size = UDim2.new(1, -126, 0, 32),
    }, card)
    new("UISizeConstraint", { MaxSize = Vector2.new(152, 32) }, waveBox)
    local minus = controlButton(waveBox, "−", UDim2.fromOffset(0, 0), UDim2.fromOffset(32, 32), 16)
    local wVal = label(waveBox, "", { 33, 0, 1, -66, 0, 32 }, 11, C.focus, BOLD, Enum.TextXAlignment.Center)
    local plus = controlButton(waveBox, "+", UDim2.new(1, -32, 0, 0), UDim2.fromOffset(32, 32), 16)

    local switch = controlButton(card, title, UDim2.new(1, -104, 0, 52), UDim2.fromOffset(90, 32), 12)
    switch.Name = "Toggle rule"
    switch.TextTransparency = 1
    local paintSwitch = switchIndicator(switch, UDim2.fromOffset(5, 4), C.purple)

    local function paint(anim)
        local wave = readWave()
        wVal.Text = "Wave " .. tostring(wave)
        local value = tonumber(wave) or minW
        minus.Selectable = value > minW
        minus.TextColor3 = minus.Selectable and C.text or C.dim
        plus.Selectable = value < maxW
        plus.TextColor3 = plus.Selectable and C.text or C.dim
        paintSwitch(readOn() == true, anim)
    end
    paint(false)
    table.insert(repainters, function() paint(false) end)

    addConnection(switch.Activated, function()
        writeOn(not readOn())
        paint(true)
        onConfigCommit()
    end)
    local function bump(delta)
        local nxt = math.clamp((tonumber(readWave()) or minW) + delta, minW, maxW)
        if nxt ~= readWave() then
            writeWave(nxt)
            paint(false)
            revealValue(wVal)
            onConfigCommit()
        end
    end
    addConnection(minus.Activated, function() bump(-1) end)
    addConnection(plus.Activated, function() bump(1) end)
    return card
end

local function makeTextInputCard(parent, title, placeholder, read, write, opts)
    local compact = opts and opts.compact == true
    local card = controlCard(parent, compact and 64 or 77, compact)
    local inset = compact and 6 or 14
    label(card, title, { inset, compact and 0 or 7, 1, -2 * inset, 0, 21 }, 13, C.text, BOLD)
    local box = new("TextBox", {
        BackgroundColor3 = compact and C.header or C.card, BorderSizePixel = 0,
        ClipsDescendants = true,
        Position = UDim2.fromOffset(inset, compact and 22 or 32), Size = UDim2.new(1, -2 * inset, 0, compact and 36 or 34),
        PlaceholderText = placeholder, PlaceholderColor3 = C.muted,
        Text = tostring(read() or ""), ClearTextOnFocus = false,
        TextColor3 = C.text, TextSize = 12, Font = FONT,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, card)
    if compact then
        card.Name = title
        box.Name = "Value"
    end
    corner(box, 8)
    local outline = stroke(box)
    new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, box)
    local function paint()
        if not box:IsFocused() then
            box.Text = tostring(read() or "")
        end
    end
    table.insert(repainters, paint)
    addConnection(box.Focused, function()
        animate(outline, { Color = C.focus }, 0.19)
        animate(box, { BackgroundColor3 = C.surfaceHover }, 0.19)
    end)
    addConnection(box.FocusLost, function()
        animate(outline, { Color = C.border }, 0.19)
        animate(box, { BackgroundColor3 = compact and C.header or C.card }, 0.19)
        local cleaned = tostring(box.Text or ""):match("^%s*(.-)%s*$") or ""
        box.Text = cleaned
        if read() ~= cleaned then
            write(cleaned)
            onConfigCommit()
        end
    end)
    return card, box
end

local function percent(v) return string.format("%d%%", math.floor((tonumber(v) or 0) * 100 + 0.5)) end
local function num2(v) return string.format("%.2f", tonumber(v) or 0) end
local function studs(v) return string.format("%.1f st", tonumber(v) or 0) end

local function refreshCatalog()
    if AutoMain and type(AutoMain.GetCatalog) == "function" then
        local ok, cat = safeCallGame(AutoMain.GetCatalog)
        if ok and type(cat) == "table" then
            S.catalog = cat
        end
    end
    if AutoSummer and type(AutoSummer.GetCatalog) == "function" then
        local okS, sCat = safeCallGame(AutoSummer.GetCatalog)
        if okS and type(sCat) == "table" then
            S.summerCatalog = sCat
        end
    end
    if AutoMisc and type(AutoMisc.GetCatalog) == "function" then
        local okM, mCat = safeCallGame(AutoMisc.GetCatalog)
        if okM and type(mCat) == "table" then S.miscCatalog = mCat end
    end
    if AutoEvents and type(AutoEvents.GetCatalog) == "function" then
        local okEv, evCat = safeCallGame(AutoEvents.GetCatalog)
        if okEv and type(evCat) == "table" then S.eventsCatalog = evCat end
    end
    if AutoExtras and type(AutoExtras.GetCatalog) == "function" then
        local okEx, exCat = safeCallGame(AutoExtras.GetCatalog)
        if okEx and type(exCat) == "table" then S.extrasCatalog = exCat end
    end
    restoreUiCapability()
    repaintAll()
    if UI.refreshMainBanner then pcall(UI.refreshMainBanner) end
end

-- Shared section navigation and card layout
local function makeSectionPages(parent, names)
    local bar = new("Frame", {
        Name = "SectionNavigation", BackgroundColor3 = C.card, BorderSizePixel = 0,
        Position = UDim2.fromOffset(6, 6), Size = UDim2.new(1, -12, 0, 38),
    }, parent)
    corner(bar, 10)
    stroke(bar)

    local position = UDim2.fromOffset(0, 48)
    local buttons, grads, pages = {}, {}, {}
    local current = 1

    for i, name in ipairs(names) do
        local selected = i == current
        local tab = new("TextButton", {
            Name = name .. "Tab",
            AutoButtonColor = false,
            BackgroundColor3 = selected and Color3.new(1, 1, 1) or C.card,
            BackgroundTransparency = selected and 0 or 1,
            BorderSizePixel = 0,
            Position = UDim2.new((i - 1) / #names, 3, 0, 3),
            Size = UDim2.new(1 / #names, -6, 1, -6),
            Text = name,
            TextColor3 = selected and Color3.new(1, 1, 1) or C.muted,
            TextSize = 12,
            Font = selected and BOLD or FONT,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, bar)
        corner(tab, 8)
        grads[i] = UI.applyXtGradient(tab, selected)
        addButtonFeedback(tab)
        buttons[i] = tab
        pages[i] = newTabScroll(parent, name, position, UDim2.new(1, 0, 1, -48), selected)

        addConnection(tab.Activated, function()
            if current == i then return end
            local previous = current
            current = i
            local outgoing, incoming = pages[previous], pages[i]
            local focused = UserInputService:GetFocusedTextBox()
            if focused and focused:IsDescendantOf(outgoing) then focused:ReleaseFocus() end
            outgoing.Visible = false
            cancelAnimation(outgoing)
            outgoing.Position = position
            incoming.Position = position + UDim2.fromOffset(i > previous and 12 or -12, 0)
            incoming.Visible = true
            animate(incoming, { Position = position }, 0.18)
            grads[previous].Enabled = false
            buttons[previous].Font = FONT
            animate(buttons[previous], { BackgroundColor3 = C.card, BackgroundTransparency = 1, TextColor3 = C.muted }, 0.16)
            grads[i].Enabled = true
            tab.Font = BOLD
            animate(tab, { BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0, TextColor3 = Color3.new(1, 1, 1) }, 0.16)
        end)
    end

    local sideRail
    local function resizeNavigation()
        local size = parent.AbsoluteSize / windowScale.Scale
        local useSideRail = size.X >= 500 and size.Y < 180
        if useSideRail == sideRail then return end
        sideRail = useSideRail
        local railColumns = #names > 3 and 2 or 1
        local railRows = math.ceil(#names / railColumns)
        local scrollSize
        if sideRail then
            bar.Size = UDim2.new(0, 92, 1, -12)
            position = UDim2.fromOffset(102, 0)
            scrollSize = UDim2.new(1, -102, 1, 0)
        else
            bar.Size = UDim2.new(1, -12, 0, 38)
            position = UDim2.fromOffset(0, 48)
            scrollSize = UDim2.new(1, 0, 1, -48)
        end
        for i, tab in ipairs(buttons) do
            local fraction = (i - 1) / #names
            if sideRail then
                local column = (i - 1) % railColumns
                local row = math.floor((i - 1) / railColumns)
                tab.Position = UDim2.new(column / railColumns, 3, row / railRows, 3)
                tab.Size = UDim2.new(1 / railColumns, -6, 1 / railRows, -6)
            else
                tab.Position = UDim2.new(fraction, 3, 0, 3)
                tab.Size = UDim2.new(1 / #names, -6, 1, -6)
            end
            local scroll = pages[i]
            cancelAnimation(scroll)
            scroll.Position = position
            scroll.Size = scrollSize
        end
    end
    addConnection(parent:GetPropertyChangedSignal("AbsoluteSize"), resizeNavigation)
    resizeNavigation()

    return table.unpack(pages)
end

local function makeColumns(parent)
    local grid = new("Frame", {
        Name = "Columns", BackgroundTransparency = 1,
        Size = UDim2.new(1, -2, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
    }, parent)
    local layout = new("UIListLayout", {
        Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder,
    }, grid)
    local columns = {}
    for i = 1, 2 do
        local column = new("Frame", {
            Name = "Column" .. i, BackgroundTransparency = 1, LayoutOrder = i,
            Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        }, grid)
        new("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, column)
        columns[i] = column
    end
    local wide
    local function resizeColumns()
        local width = math.round(grid.AbsoluteSize.X / windowScale.Scale)
        local twoColumns = width >= 554
        if wide == twoColumns then return end
        wide = twoColumns
        layout.FillDirection = wide and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical
        for _, column in ipairs(columns) do
            column.Size = wide and UDim2.new(0.5, -5, 0, 0) or UDim2.new(1, 0, 0, 0)
        end
    end
    addConnection(grid:GetPropertyChangedSignal("AbsoluteSize"), resizeColumns)
    resizeColumns()
    return columns[1], columns[2]
end

local function inferGroupIcon(name, title)
    local s = (tostring(name or "") .. " " .. tostring(title or "")):lower()
    if s:find("placement") or s:find("spacing") or s:find("visual") or s:find("preview") or s:find("spot") then
        return "grid"
    elseif s:find("lane") or s:find("slot") or s:find("portal") then
        return "layers"
    elseif s:find("upgrade") or s:find("buff") or s:find("support") or s:find("leak") or s:find("wave") or s:find("combat") then
        return "bolt"
    elseif s:find("profile") or s:find("code") or s:find("teleport") or s:find("resume") or s:find("timing") then
        return "sliders"
    end
    return "lobby"
end

local function makeGroup(parent, name, title, iconKind)
    local group = new("Frame", {
        Name = name, BackgroundColor3 = C.card, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
    }, parent)
    corner(group, 12)
    stroke(group, C.border, 1, 0.2)
    new("UIPadding", {
        PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12),
        PaddingTop = UDim.new(0, 11), PaddingBottom = UDim.new(0, 11),
    }, group)
    new("UIListLayout", {
        Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder,
    }, group)
    local headerRow = new("Frame", {
        Name = "GroupHeader", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 24), LayoutOrder = -2,
    }, group)
    local badge = makeVectorIcon(headerRow, iconKind or inferGroupIcon(name, title), C.pink)
    badge.Size = UDim2.fromOffset(16, 16)
    badge.Position = UDim2.fromOffset(0, 4)
    table.insert(themeRegistry.groupIcons, badge)
    local heading = label(headerRow, title, { 24, 0, 1, -24, 1, 0 }, 14, C.text, BOLD)
    heading.Name = "GroupTitle"
    new("Frame", {
        BackgroundColor3 = C.border, BackgroundTransparency = 0.35, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 1),
        LayoutOrder = -1,
    }, group)
    return group
end

local function normalizeOrderMap(orderTbl)
    local list = {}
    for s = 1, 6 do
        local r = orderTbl and (orderTbl[s] or orderTbl[tostring(s)])
        table.insert(list, { slot = s, rank = tonumber(r) or s })
    end
    table.sort(list, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.slot < b.slot
    end)
    local out = {}
    for idx, item in ipairs(list) do
        out[idx] = item.slot
        if orderTbl then orderTbl[item.slot] = idx end
    end
    return out
end

local function makeUnitOrderBoard(parent, orderSource, opts)
    opts = opts or {}
    local showCap = opts.showCap == true
    local function getOrderTbl()
        if type(orderSource) == "string" then
            if type(placeCfg[orderSource]) ~= "table" then
                placeCfg[orderSource] = { 1, 2, 3, 4, 5, 6 }
            end
            return placeCfg[orderSource]
        elseif type(orderSource) == "function" then
            return orderSource()
        end
        return orderSource
    end
    local subtitleText = opts.subtitle
    if subtitleText and subtitleText ~= "" then
        label(parent, subtitleText, { 2, 0, 1, -4, 0, 16 }, 11, C.muted)
    end
    local rowsWrap = new("Frame", {
        Name = "UnitOrderRows",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -2, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
    }, parent)
    new("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, rowsWrap)

    local rowViews = {}
    local paintBoard

    local thumbPx = showCap and 36 or 32
    local rowH = showCap and 56 or 44

    for posIdx = 1, 6 do
        local row = new("Frame", {
            Name = "OrderRow" .. posIdx,
            LayoutOrder = posIdx,
            BackgroundColor3 = C.raised,
            BorderSizePixel = 0,
            Size = UDim2.new(1, 0, 0, rowH),
        }, rowsWrap)
        corner(row, 8)
        stroke(row, posIdx == 1 and C.pink or C.border, 1, posIdx == 1 and 0.45 or 0)

        local rankBadge = new("TextLabel", {
            BackgroundColor3 = posIdx == 1 and Color3.new(1, 1, 1) or C.header,
            BorderSizePixel = 0,
            Position = UDim2.fromOffset(6, math.floor((rowH - 22) / 2)),
            Size = UDim2.fromOffset(22, 22),
            Text = "#" .. tostring(posIdx),
            TextColor3 = posIdx == 1 and Color3.new(1, 1, 1) or C.muted,
            TextSize = 10,
            Font = BOLD,
            ZIndex = 4,
        }, row)
        corner(rankBadge, 6)
        if posIdx == 1 then
            UI.applyXtGradient(rankBadge, true)
        else
            stroke(rankBadge, C.border)
        end

        local iconHost = new("Frame", {
            Name = "PortraitHost",
            BackgroundColor3 = C.header,
            BorderSizePixel = 0,
            Position = UDim2.fromOffset(33, math.floor((rowH - thumbPx) / 2)),
            Size = UDim2.fromOffset(thumbPx, thumbPx),
            ClipsDescendants = true,
            ZIndex = 4,
        }, row)
        corner(iconHost, 6)

        local nameX = 33 + thumbPx + 7
        local unitNameLbl = label(row, "Slot " .. tostring(posIdx), { nameX, showCap and 6 or 5, 1, -(nameX + 62), 0, 18 }, 12, C.text, BOLD)
        unitNameLbl.TextTruncate = Enum.TextTruncate.AtEnd
        local unitMetaLbl = label(row, "Slot " .. tostring(posIdx), { nameX, showCap and 30 or 23, 1, -(nameX + (showCap and 126 or 62)), 0, 18 }, 10, C.muted)
        unitMetaLbl.TextTruncate = Enum.TextTruncate.AtEnd

        local capBtn, capValLbl, capChevron, capOutline
        if showCap then
            capBtn = new("TextButton", {
                Name = "CapBtn",
                BackgroundColor3 = C.header,
                BorderSizePixel = 0,
                Position = UDim2.new(1, -120, 0, 29),
                Size = UDim2.fromOffset(114, 22),
                Text = "",
                AutoButtonColor = false,
            }, row)
            corner(capBtn, 6)
            capOutline = stroke(capBtn)
            bindControlFeedback(capBtn, capOutline, C.header)
            capValLbl = label(capBtn, "Max", { 8, 0, 1, -22, 1, 0 }, 10, C.text, BOLD)
            capValLbl.TextTruncate = Enum.TextTruncate.AtEnd
            capChevron = createChevron(capBtn, C.muted)
        end

        local btnY = showCap and 5 or 9
        local btnH = showCap and 21 or 26
        local upBtn = new("TextButton", {
            Name = "Up",
            BackgroundColor3 = C.header,
            BorderSizePixel = 0,
            Position = UDim2.new(1, -56, 0, btnY),
            Size = UDim2.fromOffset(24, btnH),
            Text = "▲",
            TextColor3 = posIdx == 1 and C.dim or C.cyan,
            TextSize = 9,
            Font = BOLD,
            AutoButtonColor = false,
        }, row)
        corner(upBtn, 6)
        local upSt = stroke(upBtn)
        bindControlFeedback(upBtn, upSt, C.header)

        local downBtn = new("TextButton", {
            Name = "Down",
            BackgroundColor3 = C.header,
            BorderSizePixel = 0,
            Position = UDim2.new(1, -29, 0, btnY),
            Size = UDim2.fromOffset(24, btnH),
            Text = "▼",
            TextColor3 = posIdx == 6 and C.dim or C.pink,
            TextSize = 9,
            Font = BOLD,
            AutoButtonColor = false,
        }, row)
        corner(downBtn, 6)
        local downSt = stroke(downBtn)
        bindControlFeedback(downBtn, downSt, C.header)

        rowViews[posIdx] = {
            iconHost = iconHost,
            nameLbl = unitNameLbl,
            metaLbl = unitMetaLbl,
            capBtn = capBtn,
            capValLbl = capValLbl,
            upBtn = upBtn,
            downBtn = downBtn,
            lastSig = nil,
            slot = posIdx,
        }

        local function onReorder()
            if showCap then
                placeCfg.UseUpgradeOrder = true
                if placeCfg.UpgradeFarmsFirst then
                    placeCfg.UpgradeFarmsFirst = false
                    showMessage("Upgrade order active (Upgrade Farms First turned off)")
                end
            else
                if placeCfg.FarmsBeforeAttackers then
                    placeCfg.FarmsBeforeAttackers = false
                    showMessage("Placement order active (Farms Before Attackers turned off)")
                end
            end
            repaintAll()
            onConfigCommit()
        end

        addConnection(upBtn.Activated, function()
            if posIdx <= 1 then return end
            local orderTbl = getOrderTbl()
            local ordered = normalizeOrderMap(orderTbl)
            ordered[posIdx], ordered[posIdx - 1] = ordered[posIdx - 1], ordered[posIdx]
            for rIdx, sNum in ipairs(ordered) do
                orderTbl[sNum] = rIdx
            end
            onReorder()
        end)
        addConnection(downBtn.Activated, function()
            if posIdx >= 6 then return end
            local orderTbl = getOrderTbl()
            local ordered = normalizeOrderMap(orderTbl)
            ordered[posIdx], ordered[posIdx + 1] = ordered[posIdx + 1], ordered[posIdx]
            for rIdx, sNum in ipairs(ordered) do
                orderTbl[sNum] = rIdx
            end
            onReorder()
        end)

        if showCap and capBtn then
            addConnection(capBtn.Activated, function()
                local slotNum = rowViews[posIdx].slot or posIdx
                local eq = S.equippedUnits and S.equippedUnits[slotNum]
                local mUpg = eq and eq.maxUpg or nil
                local cur = placeCfg.SlotMaxUpgrade and placeCfg.SlotMaxUpgrade[slotNum]
                local hi = math.max(mUpg or 20, tonumber(cur) or 0)
                local items = {
                    { value = -1, label = mUpg and ("Max (" .. tostring(mUpg) .. ")") or "Max (Full)" },
                    { value = 0, label = "0 · Don't upgrade" },
                }
                for lv = 1, hi do
                    table.insert(items, { value = lv, label = "Upgrade " .. tostring(lv) })
                end
                openDropdown({
                    anchor = capBtn,
                    chevron = capChevron,
                    outline = capOutline,
                    items = items,
                    selectedValue = (cur == nil) and -1 or cur,
                    searchable = false,
                    minWidth = math.max(capBtn.AbsoluteSize.X, 165),
                    onSelect = function(opt)
                        placeCfg.SlotMaxUpgrade = placeCfg.SlotMaxUpgrade or {}
                        if opt.value == nil or opt.value < 0 then
                            placeCfg.SlotMaxUpgrade[slotNum] = nil
                        else
                            placeCfg.SlotMaxUpgrade[slotNum] = opt.value
                        end
                        repaintAll()
                        revealValue(capValLbl)
                        onConfigCommit()
                    end,
                })
            end)
        end
    end

    paintBoard = function()
        local orderTbl = getOrderTbl()
        local ordered = normalizeOrderMap(orderTbl)
        local eqMap = S.equippedUnits
        for posIdx, slotNum in ipairs(ordered) do
            local rv = rowViews[posIdx]
            rv.slot = slotNum
            local info = eqMap and eqMap[slotNum] or nil
            if info then
                rv.nameLbl.Text = info.name
                rv.nameLbl.TextColor3 = C.text
                rv.metaLbl.Text = string.format("%s · Slot %d", info.tag, slotNum)
                rv.metaLbl.TextColor3 = (info.tag == "FARM" and C.green) or ((info.tag == "HILL" or info.tag == "HYBRID") and C.cyan or C.muted)
            else
                rv.nameLbl.Text = eqMap and ("Empty Slot " .. tostring(slotNum)) or ("Loading Slot " .. tostring(slotNum) .. "…")
                rv.nameLbl.TextColor3 = C.muted
                rv.metaLbl.Text = "Slot " .. tostring(slotNum)
                rv.metaLbl.TextColor3 = C.dim
            end

            local sig = info and (tostring(info.id) .. "|" .. tostring(info.rarity or "") .. "|" .. tostring(info.tag)) or ("empty|" .. tostring(slotNum))
            if rv.lastSig ~= sig then
                rv.lastSig = sig
                for _, ch in ipairs(rv.iconHost:GetChildren()) do
                    if not ch:IsA("UICorner") then ch:Destroy() end
                end
                makeUnitPortraitThumb(rv.iconHost, info and info.id or ("slot_" .. tostring(slotNum)), info and info.modelRef or nil, UDim2.fromOffset(0, 0), thumbPx, 5, info and info.name or ("S" .. tostring(slotNum)), info and info.rarity or 3)
            end

            if showCap and rv.capValLbl then
                local cur = placeCfg.SlotMaxUpgrade and placeCfg.SlotMaxUpgrade[slotNum]
                local mUpg = info and info.maxUpg or nil
                if cur == nil then
                    rv.capValLbl.Text = mUpg and ("Max (" .. tostring(mUpg) .. ")") or "Max"
                    rv.capValLbl.TextColor3 = C.text
                elseif cur <= 0 then
                    rv.capValLbl.Text = "0 · Skip"
                    rv.capValLbl.TextColor3 = C.gold
                else
                    rv.capValLbl.Text = mUpg and (tostring(cur) .. " / " .. tostring(mUpg)) or ("Lv " .. tostring(cur))
                    rv.capValLbl.TextColor3 = C.purple
                end
            end
        end
    end

    paintBoard()
    table.insert(repainters, paintBoard)
    table.insert(unitOrderBoards, paintBoard)
    return rowsWrap, paintBoard
end

local function buildMainTab()
    local stages, portals, results = makeSectionPages(tabPages[1], { "Stages", "Portals", "Results" })
    local compact = { compact = true }
    local modeNames = { DailyChallenge = "Daily Challenge", Mansion = "Infinity Mansion" }

    local function modeName(mode)
        return modeNames[mode] or tostring(mode)
    end

    mainCfg.ModeAutoJoin = type(mainCfg.ModeAutoJoin) == "table" and mainCfg.ModeAutoJoin or {}
    mainCfg.ModeTargets = type(mainCfg.ModeTargets) == "table" and mainCfg.ModeTargets or {}

    local function isModeJoinOn(mode)
        if mode == "DailyChallenge" then
            return mainCfg.AutoDailyChallenge == true or mainCfg.ModeAutoJoin.DailyChallenge == true
        elseif mode == "Challenge" then
            return mainCfg.AutoChallenge == true or mainCfg.ModeAutoJoin.Challenge == true
        end
        return mainCfg.ModeAutoJoin[mode] == true or (mainCfg.AutoJoin == true and mainCfg.ModeKind == mode)
    end

    local function setModeJoinOn(mode, val)
        local on = (val == true)
        mainCfg.ModeAutoJoin = mainCfg.ModeAutoJoin or {}
        mainCfg.ModeAutoJoin[mode] = on
        if mode == "DailyChallenge" then
            mainCfg.AutoDailyChallenge = on
        elseif mode == "Challenge" then
            mainCfg.AutoChallenge = on
        end
        if mainCfg.ModeKind == mode then
            mainCfg.AutoJoin = on
        end
    end

    local function saveModeTarget(mode)
        if not mode or mode == "" or mode == "DailyChallenge" or mode == "Challenge" then return end
        mainCfg.ModeTargets = mainCfg.ModeTargets or {}
        mainCfg.ModeTargets[mode] = {
            WorldId = mainCfg.WorldId,
            Act = mainCfg.Act,
            LevelId = mainCfg.LevelId,
            Difficulty = mainCfg.Difficulty,
            FriendsOnly = mainCfg.FriendsOnly,
            FindMatch = mainCfg.FindMatch,
            JoinLastAct = mainCfg.JoinLastAct,
            WorldSkip = mainCfg.WorldSkip,
            MansionRoom = mainCfg.MansionRoom,
            MansionDifficulty = mainCfg.MansionDifficulty,
            JoinLastRoom = mainCfg.JoinLastRoom,
        }
    end

    local function loadModeTarget(mode, worldList)
        mainCfg.ModeTargets = mainCfg.ModeTargets or {}
        local saved = mainCfg.ModeTargets[mode]
        if type(saved) == "table" then
            if saved.WorldId ~= nil then mainCfg.WorldId = saved.WorldId end
            if saved.Act ~= nil then mainCfg.Act = saved.Act end
            if saved.LevelId ~= nil then mainCfg.LevelId = saved.LevelId end
            if saved.Difficulty ~= nil then mainCfg.Difficulty = saved.Difficulty end
            if saved.FriendsOnly ~= nil then mainCfg.FriendsOnly = saved.FriendsOnly end
            if saved.FindMatch ~= nil then mainCfg.FindMatch = saved.FindMatch end
            if saved.JoinLastAct ~= nil then mainCfg.JoinLastAct = saved.JoinLastAct end
            if saved.WorldSkip ~= nil then mainCfg.WorldSkip = saved.WorldSkip end
            if saved.MansionRoom ~= nil then mainCfg.MansionRoom = saved.MansionRoom end
            if saved.MansionDifficulty ~= nil then mainCfg.MansionDifficulty = saved.MansionDifficulty end
            if saved.JoinLastRoom ~= nil then mainCfg.JoinLastRoom = saved.JoinLastRoom end
        elseif worldList and worldList[1] then
            if mode == "Artifact" then
                mainCfg.LevelId = worldList[1].id
            else
                mainCfg.WorldId = worldList[1].id
                mainCfg.LevelId = ""
            end
            if tostring(mainCfg.Act or ""):lower() == "infinite" and not worldList[1].hasInfinite then
                mainCfg.Act = 1
            end
        end
        if worldList and #worldList > 0 then
            local valid = false
            local cur = (mode == "Artifact") and mainCfg.LevelId or mainCfg.WorldId
            for _, item in ipairs(worldList) do
                if item.id == cur then
                    valid = true
                    if tostring(mainCfg.Act or ""):lower() == "infinite" and item.hasInfinite == false then
                        mainCfg.Act = 1
                    end
                    break
                end
            end
            if not valid then
                if mode == "Artifact" then
                    mainCfg.LevelId = worldList[1].id
                else
                    mainCfg.WorldId = worldList[1].id
                    mainCfg.LevelId = ""
                end
                if tostring(mainCfg.Act or ""):lower() == "infinite" and not worldList[1].hasInfinite then
                    mainCfg.Act = 1
                end
            end
        end
        mainCfg.AutoJoin = isModeJoinOn(mode)
    end

    local function configToggle(parent, title, description, key, syncCurrentMode)
        return makeToggle(parent, title, description,
            function() return mainCfg[key] end,
            function(v)
                mainCfg[key] = v
                if syncCurrentMode then saveModeTarget(mainCfg.ModeKind) end
            end,
            compact)
    end

    local statusCard = new("Frame", {
        Name = "LobbyStatus", BackgroundColor3 = C.accentSurface, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 86),
    }, stages)
    corner(statusCard, 12)
    stroke(statusCard, C.purple, 1, 0.62)
    local mainStateLbl = label(statusCard, "Checking lobby status…", { 14, 8, 1, -143, 0, 24 }, 13, C.text, BOLD)
    local refreshCatBtn = button(statusCard, "Refresh catalog", UDim2.new(1, -119, 0, 8), UDim2.fromOffset(107, 30), C.raised, C.text, 12)
    refreshCatBtn.Name = "RefreshCatalog"
    stroke(refreshCatBtn, C.purple, 1, 0.64)
    addButtonFeedback(refreshCatBtn)
    local mainModeLbl = label(statusCard, "Queue: —", { 14, 36, 1, -28, 0, 18 }, 12, C.purple, BOLD)
    local mainDetailLbl = label(statusCard, "Target: —", { 14, 56, 1, -28, 0, 24 }, 11, C.muted)
    mainDetailLbl.TextWrapped = true
    mainDetailLbl.TextYAlignment = Enum.TextYAlignment.Top
    addConnection(refreshCatBtn.Activated, function()
        refreshCatalog()
        showMessage("Catalog refreshed")
    end)

    local function getWorldListForMode(modeOverride)
        local cat = S.catalog
        if not cat then return {} end
        local mk = modeOverride or mainCfg.ModeKind
        if mk == "Story" then return cat.StoryWorlds or {} end
        if mk == "Legend" then return cat.LegendWorlds or {} end
        if mk == "Raid" then return cat.RaidWorlds or {} end
        if mk == "Artifact" then return cat.ArtifactLevels or {} end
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

    local dailySubLbl, challengeSubLbl, autoJoinSubLbl, queueSummaryLbl

    UI.refreshMainBanner = function()
        local st = AutoMain and type(AutoMain.GetStatus) == "function" and select(2, pcall(AutoMain.GetStatus)) or nil
        local check = AutoMain and type(AutoMain.DryCheck) == "function" and select(2, pcall(AutoMain.DryCheck, mainCfg)) or nil
        local qSum = AutoMain and type(AutoMain.GetActiveQueueSummary) == "function" and select(2, pcall(AutoMain.GetActiveQueueSummary, mainCfg)) or nil
        local where = type(st) == "table" and (st.isLobby and "Lobby" or "Match")
        local status = (type(st) == "table" and st.status) or (AutoMain and "Idle" or "Engine unavailable")
        mainStateLbl.Text = where and (where .. "  ·  " .. tostring(status)) or tostring(status)

        local portalsN = (S.catalog and S.catalog.OwnedPortals and #S.catalog.OwnedPortals) or 0
        local mode = mainCfg.ModeKind
        local overrideId = tostring(mainCfg.LevelId or ""):match("^%s*(.-)%s*$") or ""
        local targetId = (type(check) == "table" and check.levelId) or mainCfg.WorldId or "—"
        if overrideId ~= "" then
            if mode == "Artifact" then
                local item = currentWorldEntry()
                targetId = (item and item.name) or overrideId
            else
                targetId = overrideId .. " (override)"
            end
        elseif mode == "Mansion" then
            targetId = "Room " .. tostring((mainCfg.JoinLastRoom and type(check) == "table" and check.furthestRoom) or mainCfg.MansionRoom)
        elseif mode == "Portal" then
            targetId = (type(check) == "table" and check.portal and (check.portal.name .. " T" .. tostring(check.portal.tier))) or "Auto-select portal"
        elseif mode == "Challenge" or mode == "DailyChallenge" then
            targetId = modeName(mode)
        end

        local queueLabels = {}
        if type(qSum) == "table" and type(qSum.queue) == "table" and #qSum.queue > 0 then
            for _, item in ipairs(qSum.queue) do
                local tag = item.winner and ("▶ " .. item.label)
                    or (item.ready and item.label or (item.label .. " (Done)"))
                table.insert(queueLabels, tag)
            end
            mainModeLbl.Text = string.format("Queue: %s  ·  %d %s", table.concat(queueLabels, "  >  "), portalsN, portalsN == 1 and "portal" or "portals")
        else
            mainModeLbl.Text = string.format("%s  ·  %d %s", modeName(mode), portalsN, portalsN == 1 and "portal" or "portals")
        end
        mainDetailLbl.Text = string.format("Stage Target (%s): %s", modeName(mode), tostring(targetId))

        if autoJoinSubLbl then
            autoJoinSubLbl.Text = string.format("Auto-join %s (runs alongside Daily & other enabled modes)", modeName(mode))
        end
        if dailySubLbl then
            local cleared = type(qSum) == "table" and qSum.dailyCleared == true
            dailySubLbl.Text = cleared
                and "Cleared today ✓ (resets 07:00 TH) — AFKing fallback mode"
                or "Runs once/day before Infinite/Stage (resets 07:00 TH)"
            dailySubLbl.TextColor3 = cleared and C.green or C.dim
        end
        if challengeSubLbl then
            local clearedN = type(qSum) == "table" and qSum.normalChallengeCleared == true and mainCfg.ChallengeOncePerReset ~= false
            challengeSubLbl.Text = clearedN
                and "Cleared this rotation ✓ — AFKing fallback mode"
                or "Runs normal Challenge alongside AFK modes"
            challengeSubLbl.TextColor3 = clearedN and C.green or C.dim
        end
        if queueSummaryLbl then
            if #queueLabels > 0 then
                queueSummaryLbl.Text = "Active Co-Run Order: " .. table.concat(queueLabels, "  >  ")
                queueSummaryLbl.TextColor3 = C.cyan
            else
                queueSummaryLbl.Text = "Active Co-Run Order: None enabled (toggle Daily, Challenge, or Stage Auto Join)"
                queueSummaryLbl.TextColor3 = C.muted
            end
        end
    end

    local stageLeft, stageRight = makeColumns(stages)
    local target = makeGroup(stageLeft, "StageTarget", "Stage target")
    local challengesGrp = makeGroup(stageRight, "PriorityChallenges", "Daily & Challenge (Co-Run)", "bolt")
    local join = makeGroup(stageRight, "LobbyBehavior", "Joining")
    local actions = makeGroup(stageRight, "LobbyActions", "Lobby actions")

    makeDropdownCard(target, "Join Mode", nil, function()
        local out = {}
        for _, m in ipairs(MODES) do
            table.insert(out, {
                value = m,
                label = modeName(m),
                meta = isModeJoinOn(m) and "ON" or nil,
            })
        end
        return out
    end, function()
        return mainCfg.ModeKind
    end, function(opt)
        local prev = mainCfg.ModeKind
        if prev ~= opt.value then
            saveModeTarget(prev)
            mainCfg.ModeKind = opt.value
            loadModeTarget(opt.value, getWorldListForMode(opt.value))
        end
        repaintAll()
        UI.refreshMainBanner()
    end, { compact = true, searchable = false, maxVisibleRows = 8 })

    local _, _, _autoJoinSub = makeToggle(target, "Auto Join", "Join the selected activity",
        function() return isModeJoinOn(mainCfg.ModeKind) end,
        function(v)
            setModeJoinOn(mainCfg.ModeKind, v)
            saveModeTarget(mainCfg.ModeKind)
            repaintAll()
            UI.refreshMainBanner()
        end,
        compact)
    autoJoinSubLbl = _autoJoinSub

    local world = makeDropdownCard(target, "World / Stage", nil, function()
        local out = {}
        for _, item in ipairs(getWorldListForMode()) do
            table.insert(out, {
                value = item.id,
                label = item.name or tostring(item.id),
                meta = item.acts and (tostring(item.acts) .. (item.acts == 1 and " act" or " acts")) or nil,
                icon = item.icon,
            })
        end
        return out
    end, function()
        local item = currentWorldEntry()
        return item and item.id or (mainCfg.ModeKind == "Artifact" and mainCfg.LevelId or mainCfg.WorldId)
    end, function(opt)
        if mainCfg.ModeKind == "Artifact" then
            mainCfg.LevelId = opt.value
        else
            mainCfg.WorldId = opt.value
            mainCfg.LevelId = ""
            local entry = currentWorldEntry()
            if tostring(mainCfg.Act or ""):lower() == "infinite" and entry and entry.hasInfinite == false then
                mainCfg.Act = 1
            end
        end
        saveModeTarget(mainCfg.ModeKind)
        repaintAll()
        UI.refreshMainBanner()
    end, { compact = true, searchable = true, minWidth = 252, searchPlaceholder = "Search world or stage…" })

    local act = makeDropdownCard(target, "Act", nil, function()
        local item = currentWorldEntry()
        local maxAct = (item and item.acts) or 6
        local out = {}
        for a = 1, maxAct do
            table.insert(out, { value = a, label = "Act " .. tostring(a) })
        end
        if (item and item.hasInfinite == true) or (not item and mainCfg.ModeKind == "Story") then
            table.insert(out, { value = "Infinite", label = "Infinite" })
        end
        return out
    end, function()
        if tostring(mainCfg.Act or ""):lower() == "infinite" then
            return "Infinite"
        end
        return tonumber(mainCfg.Act) or 1
    end, function(opt)
        mainCfg.Act = opt.value
        saveModeTarget(mainCfg.ModeKind)
        UI.refreshMainBanner()
    end, { compact = true, searchable = false, minWidth = 170 })

    local room = makeDropdownCard(target, "Room", nil, function()
        local out = {}
        for r = 1, 200 do
            table.insert(out, { value = r, label = "Room " .. tostring(r) })
        end
        return out
    end, function()
        return tonumber(mainCfg.MansionRoom) or 1
    end, function(opt)
        mainCfg.MansionRoom = opt.value
        saveModeTarget(mainCfg.ModeKind)
        UI.refreshMainBanner()
    end, { compact = true, searchable = true, searchPlaceholder = "Type room # (1-200)…" })

    local function buildOwnedPortalFilterOptions()
        local list = nil
        if AutoMain and type(AutoMain.GetCatalog) == "function" then
            local okC, cat = pcall(AutoMain.GetCatalog)
            if okC and type(cat) == "table" and type(cat.OwnedPortals) == "table" then
                list = cat.OwnedPortals
                if type(S.catalog) == "table" then
                    S.catalog.OwnedPortals = list
                end
            end
        end
        if type(list) ~= "table" then
            list = (S.catalog and S.catalog.OwnedPortals) or {}
        end

        local grouped = {}
        local names = {}
        for _, p in ipairs(list) do
            if type(p) == "table" then
                local nm = tostring(p.name or p.itemId or "")
                if nm ~= "" then
                    local g = grouped[nm]
                    if not g then
                        g = { name = nm, count = 0, minT = nil, maxT = nil }
                        grouped[nm] = g
                        table.insert(names, nm)
                    end
                    g.count += 1
                    local t = tonumber(p.tier) or 0
                    if g.minT == nil or t < g.minT then g.minT = t end
                    if g.maxT == nil or t > g.maxT then g.maxT = t end
                end
            end
        end
        table.sort(names)

        local out = {
            {
                value = "",
                label = "Any Portal",
                meta = #list > 0 and (tostring(#list) .. " owned") or "Matches any portal",
            },
        }
        local hasCur = false
        local curVal = tostring(mainCfg.PortalItemFilter or "")
        for _, nm in ipairs(names) do
            local g = grouped[nm]
            local tierTxt = (g.minT == g.maxT)
                and ("T" .. tostring(g.minT or 0))
                or ("T" .. tostring(g.minT or 0) .. "-T" .. tostring(g.maxT or 0))
            if nm == curVal then hasCur = true end
            table.insert(out, {
                value = nm,
                label = nm,
                meta = tostring(g.count) .. "x · " .. tierTxt,
            })
        end
        if curVal ~= "" and not hasCur then
            table.insert(out, {
                value = curVal,
                label = curVal,
                meta = "Saved filter",
            })
        end
        return out
    end

    local stagePortalPicker = makeDropdownCard(target, "Portal Type", "Pick which owned portal to open", buildOwnedPortalFilterOptions, function()
        return tostring(mainCfg.PortalItemFilter or "")
    end, function(opt)
        mainCfg.PortalItemFilter = tostring(opt.value or "")
        saveModeTarget("Portal")
        repaintAll()
        UI.refreshMainBanner()
    end, { compact = true, searchable = true, minWidth = 240, searchPlaceholder = "Search owned portal…" })

    local difficulty = makeSegmentedCard(target, "Difficulty", nil, DIFFS, function()
        return mainCfg.ModeKind == "Mansion" and mainCfg.MansionDifficulty or mainCfg.Difficulty
    end, function(value)
        if mainCfg.ModeKind == "Mansion" then
            mainCfg.MansionDifficulty = value
        else
            mainCfg.Difficulty = value
        end
        saveModeTarget(mainCfg.ModeKind)
        UI.refreshMainBanner()
    end)

    local latestAct = makeToggle(target, "Latest Story Act", nil,
        function() return mainCfg.JoinLastAct end,
        function(v) mainCfg.JoinLastAct = v; saveModeTarget(mainCfg.ModeKind); UI.refreshMainBanner() end,
        compact)
    local latestRoom = makeToggle(target, "Latest Mansion Room", nil,
        function() return mainCfg.JoinLastRoom end,
        function(v) mainCfg.JoinLastRoom = v; saveModeTarget(mainCfg.ModeKind); UI.refreshMainBanner() end,
        compact)

    local joinWithOpts = {
        { value = "Global", label = "Use Joining Setting" },
        { value = "Find Match", label = "Find Match (Matchmaking)" },
        { value = "Own Pod (Friends)", label = "Own Pod (Friends Only)" },
        { value = "Own Pod (Public)", label = "Own Pod (Public)" },
    }
    local _, _, _dailySub = makeToggle(challengesGrp, "Auto Daily Challenge", "Runs once/day before Infinite/Stage (resets 07:00 TH)",
        function() return isModeJoinOn("DailyChallenge") end,
        function(v)
            setModeJoinOn("DailyChallenge", v)
            repaintAll()
            UI.refreshMainBanner()
        end,
        { compact = true, accent = C.gold })
    dailySubLbl = _dailySub

    makeDropdownCard(challengesGrp, "Daily Join With", nil, function() return joinWithOpts end,
        function() return mainCfg.DailyJoinMode or "Global" end,
        function(opt) mainCfg.DailyJoinMode = opt.value end,
        { compact = true, searchable = false, minWidth = 210 })

    local _, _, _chalSub = makeToggle(challengesGrp, "Auto Challenge (Hourly)", "Runs normal Challenge alongside AFK modes",
        function() return isModeJoinOn("Challenge") end,
        function(v)
            setModeJoinOn("Challenge", v)
            repaintAll()
            UI.refreshMainBanner()
        end,
        { compact = true, accent = C.cyan })
    challengeSubLbl = _chalSub

    makeToggle(challengesGrp, "Challenge Once Per Reset", "Clear once per rotation, then return to AFK mode",
        function() return mainCfg.ChallengeOncePerReset ~= false end,
        function(v) mainCfg.ChallengeOncePerReset = v; UI.refreshMainBanner() end,
        compact)

    makeDropdownCard(challengesGrp, "Challenge Join With", nil, function() return joinWithOpts end,
        function() return mainCfg.ChallengeJoinMode or "Global" end,
        function(opt) mainCfg.ChallengeJoinMode = opt.value end,
        { compact = true, searchable = false, minWidth = 210 })

    makeToggle(challengesGrp, "Return Lobby At 07:00 Reset", "Leave in-match AFK (e.g. Infinite) on daily reset",
        function() return extrasCfg.BackToLobbyOnDailyReset == true end,
        function(v) extrasCfg.BackToLobbyOnDailyReset = v end,
        { compact = true, accent = C.gold })

    queueSummaryLbl = label(challengesGrp, "Active Co-Run Order: —", { 6, 0, 1, -12, 0, 18 }, 11, C.muted, FONT)
    queueSummaryLbl.AutomaticSize = Enum.AutomaticSize.Y
    queueSummaryLbl.TextWrapped = true
    queueSummaryLbl.TextTruncate = Enum.TextTruncate.None
    queueSummaryLbl.TextYAlignment = Enum.TextYAlignment.Top
    table.insert(repainters, UI.refreshMainBanner)

    configToggle(join, "Auto Start Lobby", nil, "AutoStartLobby", false)
    configToggle(join, "Friends Only", nil, "FriendsOnly", true)
    configToggle(join, "Matchmaking", nil, "FindMatch", true)
    local skipOnJoin = configToggle(join, "Skip World on Join", nil, "WorldSkip", true)

    local function showStageFields()
        local mode = mainCfg.ModeKind
        local mansion = mode == "Mansion"
        local usesPortal = mode == "Portal"
        local artifact = mode == "Artifact"
        world.Visible = not (mansion or usesPortal or mode == "Challenge" or mode == "DailyChallenge")
        act.Visible = world.Visible
        room.Visible = mansion
        stagePortalPicker.Visible = usesPortal
        difficulty.Visible = not (usesPortal or artifact)
        latestAct.Visible = mode == "Story"
        latestRoom.Visible = mansion
        skipOnJoin.Visible = mode == "Story"
    end
    table.insert(repainters, showStageFields)
    showStageFields()

    local quickRow = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -2, 0, 38) }, actions)
    local skipWorldBtn = button(quickRow, "Skip world now", UDim2.fromOffset(0, 0), UDim2.new(0.5, -4, 1, 0), C.raised, C.text, 12)
    skipWorldBtn.Name = "SkipWorld"
    stroke(skipWorldBtn)
    addButtonFeedback(skipWorldBtn)
    local retLobbyBtn = button(quickRow, "Return to lobby", UDim2.new(0.5, 4, 0, 0), UDim2.new(0.5, -4, 1, 0), C.raised, C.gold, 12)
    retLobbyBtn.Name = "ReturnToLobby"
    stroke(retLobbyBtn)
    addButtonFeedback(retLobbyBtn)
    addConnection(skipWorldBtn.Activated, function()
        if AutoMain and type(AutoMain.TriggerWorldSkip) == "function" then
            local ok, res = AutoMain.TriggerWorldSkip(mainCfg.WorldId)
            showMessage(ok and ("WorldSkip: " .. tostring(mainCfg.WorldId)) or ("WorldSkip err: " .. tostring(res)))
        else
            showMessage("AutoMain unavailable")
        end
    end)
    addConnection(retLobbyBtn.Activated, function()
        if AutoMain and type(AutoMain.TriggerReturnLobby) == "function" then
            AutoMain.TriggerReturnLobby()
            showMessage("Returning to Lobby…")
        else
            showMessage("AutoMain unavailable")
        end
    end)

    local function tierSelector(parent, title, description, key)
        makeDropdownCard(parent, title, description, function()
            local out = {
                { value = 0, label = "Any (T0)", meta = description },
            }
            for t = 1, 25 do
                table.insert(out, { value = t, label = "T" .. tostring(t) })
            end
            return out
        end, function()
            return tonumber(mainCfg[key]) or 0
        end, function(opt)
            mainCfg[key] = opt.value
        end, { compact = true, searchable = true, searchPlaceholder = "Search tier (0-25)…", minWidth = 190 })
    end

    local portalsLeft, portalsRight = makeColumns(portals)
    local owned = makeGroup(portalsLeft, "OwnedPortals", "Owned portals")
    local public = makeGroup(portalsRight, "PublicPortals", "Public portals")
    local cleanup = makeGroup(portalsRight, "PortalCleanup", "Inventory cleanup")
    makeToggle(owned, "Auto Next Portal (In-Match)", "Auto-picks next same-group portal (supports T0 & tiered)",
        function() return mainCfg.AutoNextPortal end,
        function(v)
            mainCfg.AutoNextPortal = v
            repaintAll()
        end,
        compact)
    makeDropdownCard(owned, "Portal Type", "Quick-pick from your owned portals", buildOwnedPortalFilterOptions, function()
        return tostring(mainCfg.PortalItemFilter or "")
    end, function(opt)
        mainCfg.PortalItemFilter = tostring(opt.value or "")
        repaintAll()
        UI.refreshMainBanner()
    end, { compact = true, searchable = true, minWidth = 240, searchPlaceholder = "Search owned portal…" })
    configToggle(owned, "Pick Highest Tier First", nil, "PortalHighFirst")
    tierSelector(owned, "Min Tier", "0 = any tier (T0 auto-allowed)", "PortalMinTier")
    tierSelector(owned, "Max Tier", "0 = unlimited", "PortalMaxTier")
    makeMultiDropdownCard(owned, "Portal Lanes Filter", "Empty = any lane count (Sky Portals: 1-3 lanes)", function()
        return {
            { value = "1", label = "1 Lane" },
            { value = "2", label = "2 Lanes" },
            { value = "3", label = "3 Lanes" },
        }
    end, function() return mainCfg.PortalLanes end, function(set) mainCfg.PortalLanes = set end, { compact = true, searchable = false })
    configToggle(owned, "Use Custom Next Portal Filter", "Override tier/order when picking Next Portal in-match", "NextPortalUseCustom")
    tierSelector(owned, "Next Min Tier", "Used when Custom Next Portal Filter is ON", "NextPortalMinTier")
    tierSelector(owned, "Next Max Tier", "0 = unlimited", "NextPortalMaxTier")
    configToggle(owned, "Next Portal Highest First", nil, "NextPortalHighFirst")
    makeTextInputCard(owned, "Name / ID Filter", "Blank matches any portal (synced with Portal Type)",
        function() return mainCfg.PortalItemFilter end,
        function(v)
            mainCfg.PortalItemFilter = v
            repaintAll()
            UI.refreshMainBanner()
        end,
        compact)
    configToggle(public, "Auto Join Other Portals", nil, "AutoJoinOtherPortals")
    tierSelector(public, "Min Tier", "0 = any tier", "JoinMinTier")
    tierSelector(public, "Max Tier", "0 = unlimited", "JoinMaxTier")
    configToggle(cleanup, "Auto Delete Portals", nil, "AutoDeletePortals")
    tierSelector(cleanup, "Max Tier to Delete", "0 = no tier rule", "PortalDeleteMaxTier")
    makeTextInputCard(cleanup, "Keep At Least N Portals", "0 = delete all matching; e.g. 3 keeps top 3",
        function() return tostring(mainCfg.PortalDeleteKeepMin or 0) end,
        function(v) mainCfg.PortalDeleteKeepMin = math.max(0, math.floor(tonumber(v) or 0)) end,
        compact)

    local resultsLeft, resultsRight = makeColumns(results)
    local continueRun = makeGroup(resultsLeft, "ContinueRun", "Continue the run")
    local finish = makeGroup(resultsRight, "FinishMatch", "Return to lobby")
    local rewards = makeGroup(resultsRight, "FirstClearRewards", "First-clear rewards")
    configToggle(continueRun, "Next Story Act", nil, "AutoNextStory")
    configToggle(continueRun, "Next Mansion Room", nil, "AutoNextRoom")
    makeToggle(continueRun, "Next Portal", "Auto-picks next same-group portal (supports T0 & tiered)",
        function() return mainCfg.AutoNextPortal end,
        function(v)
            mainCfg.AutoNextPortal = v
            repaintAll()
        end,
        compact)
    configToggle(continueRun, "Auto Replay", nil, "AutoReplay")
    configToggle(finish, "Auto Leave After Match", nil, "AutoLeave")
    configToggle(rewards, "Claim First-Clear Rewards", "Claims in the lobby", "AutoClaimClearRewards")
    configToggle(rewards, "Auto Pick Active Artifact Stage", "Follows the current rotating Artifact stage automatically", "ArtifactAutoSelectActive")
    configToggle(rewards, "Stop Artifact When Grade Obtained", "Stops Artifact farming once target grade is in bag", "ArtifactStopOnGrade")
    makeDropdownCard(rewards, "Artifact Target Grade", nil, function()
        local gs = { "SSS", "SS+", "SS", "S+", "S", "S-", "A+", "A", "A-" }
        local out = {}
        for _, g in ipairs(gs) do table.insert(out, { value = g, label = g }) end
        return out
    end, function() return tostring(mainCfg.ArtifactStopGrade or "SSS") end, function(opt)
        mainCfg.ArtifactStopGrade = tostring(opt.value or "SSS")
    end, { compact = true, searchable = false })
    configToggle(rewards, "Auto Delete Artifacts Under Grade", "Deletes unequipped artifacts below cutoff grade", "AutoDeleteArtifacts")
    makeDropdownCard(rewards, "Delete Artifacts Under", nil, function()
        local gs = { "S", "A+", "A", "A-", "B+", "B", "B-", "C+", "C", "D" }
        local out = {}
        for _, g in ipairs(gs) do table.insert(out, { value = g, label = "< " .. g }) end
        return out
    end, function() return tostring(mainCfg.ArtifactDeleteUnderGrade or "B-") end, function(opt)
        mainCfg.ArtifactDeleteUnderGrade = tostring(opt.value or "B-")
    end, { compact = true, searchable = false })
end

-- ============================================================================
-- TAB 2: PLACEMENT
-- ============================================================================
local function buildPlacementTab()
    local layout, rules, spotsPage = makeSectionPages(tabPages[4], { "Auto Play", "Rules", "Lanes & Spots" })
    local layoutLeft, layoutRight = makeColumns(layout)
    local area = makeGroup(layoutLeft, "PlacementArea", "Placement area")
    local visuals = makeGroup(layoutLeft, "PlacementVisuals", "Visuals")
    local spacing = makeGroup(layoutRight, "Spacing", "Spacing")
    local movement = makeGroup(layoutRight, "MovementSafety", "Safety & Bypass")

    local rulesLeft, rulesRight = makeColumns(rules)
    local farms = makeGroup(rulesLeft, "FarmUnits", "Farm units")
    local preview = makeGroup(rulesLeft, "PreviewTools", "Preview")
    local positioning = makeGroup(rulesLeft, "Positioning", "Positioning")
    local leaks = makeGroup(rulesRight, "LeaksTeammates", "Leaks & Teammates")

    local function slider(parent, title, key, minValue, maxValue, step, formatValue)
        makeSlider(parent, title, minValue, maxValue, step,
            function() return placeCfg[key] end,
            function(value)
                placeCfg[key] = value
                if key == "TargetPathPos" then repaintSlotPaths() end
            end,
            formatValue, { flat = true, height = 54 })
    end
    local function rule(parent, title, key, description, accent)
        makeToggle(parent, title, description,
            function() return placeCfg[key] end,
            function(value) placeCfg[key] = value end,
            { compact = true, accent = accent })
    end

    makeToggle(area, "Auto Place Units", "Place units automatically",
        function() return placeCfg.AutoPlace end,
        function(v) placeCfg.AutoPlace = v end,
        { compact = true })
    makeDropdownCard(area, "Auto Play Mode", "Smart auto-tunes Farm/DPS pacing by wave", function()
        return {
            { value = "Manual", label = "Manual Settings" },
            { value = "Smart", label = "Smart Play Style" },
        }
    end, function() return tostring(placeCfg.AutoPlayMode or "Manual") end, function(opt)
        placeCfg.AutoPlayMode = tostring(opt.value or "Manual")
    end, { compact = true, searchable = false })
    makeDropdownCard(area, "Smart Play Style", "Used when Auto Play Mode = Smart", function()
        return {
            { value = "Balanced", label = "Balanced (1 DPS -> Farms -> DPS)" },
            { value = "Aggressive", label = "Aggressive (Rush DPS Early)" },
            { value = "Economy", label = "Economy (Max Farms First)" },
            { value = "Boss", label = "Boss Focus (Early Eco -> Boss DPS)" },
        }
    end, function() return tostring(placeCfg.SmartPlayStyle or "Balanced") end, function(opt)
        placeCfg.SmartPlayStyle = tostring(opt.value or "Balanced")
    end, { compact = true, searchable = false })
    makeDropdownCard(area, "Place First", "Override which role gets placed first", function()
        return {
            { value = "Script Decides", label = "Script Decides" },
            { value = "Farms", label = "Farms First" },
            { value = "DPS", label = "DPS First" },
            { value = "Hill", label = "Hill / Hybrid First" },
            { value = "Ground", label = "Ground First" },
        }
    end, function() return tostring(placeCfg.PlaceFirst or "Script Decides") end, function(opt)
        placeCfg.PlaceFirst = tostring(opt.value or "Script Decides")
    end, { compact = true, searchable = false })
    slider(area, "Path Position", "TargetPathPos", 0, 1, 0.01, percent)
    slider(area, "Place Area Size", "AreaRadius", 10, 30, 1, function(value)
        return tostring(math.floor(value)) .. " st"
    end)
    slider(area, "Min. Road Offset", "MinRoadOffset", 1, 8, 0.25, studs)

    rule(visuals, "Show Next Placement", "ShowNextPlacement", "Ghost copy + Yen progress", C.cyan)
    rule(visuals, "Show Place Area", "ShowPlaceArea", "Rings & spot availability", C.cyan)

    slider(spacing, "Spot Step", "SpotStep", 1, 4, 0.5, studs)
    slider(spacing, "Unit Gap", "UnitGap", 1.5, 3.0, 0.01, num2)
    slider(spacing, "Farm Gap", "FarmGap", 2.0, 4.0, 0.05, num2)
    rule(movement, "Place Anywhere", "PlaceAnywhere", "Allow enemy road & tight spots")
    rule(movement, "Anti Punishments", "AntiPunishments", "Walk around automatically")

    rule(farms, "Place Farms", "PlaceFarms", "Include economy units")
    rule(farms, "Farms Before Attackers", "FarmsBeforeAttackers")
    local placeOrderGroup = makeGroup(rulesRight, "PlacementOrder", "Placement order (ลำดับการวางตัว)")
    makeUnitOrderBoard(placeOrderGroup, "SlotOrder", {
        showCap = false,
        subtitle = "ตัวด้านบนสุด (#1) จะถูกวางลงสนามก่อนเสมอ (กด ▲/▼ เพื่อสลับลำดับ)",
    })
    local previewRow = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -2, 0, 38) }, preview)
    local dryRunBtn = button(previewRow, "Preview spots", UDim2.fromOffset(0, 0), UDim2.new(0.5, -4, 1, 0), C.raised, C.text, 12)
    dryRunBtn.Name = "DryRun"
    stroke(dryRunBtn)
    addButtonFeedback(dryRunBtn)
    local preview3dBtn = button(previewRow, "3D markers", UDim2.new(0.5, 4, 0, 0), UDim2.new(0.5, -4, 1, 0), C.raised, C.cyan, 12)
    preview3dBtn.Name = "Preview3D"
    stroke(preview3dBtn)
    addButtonFeedback(preview3dBtn)
    addConnection(dryRunBtn.Activated, function()
        if AutoPlace and type(AutoPlace.DryRun) == "function" then
            local ok, res = pcall(AutoPlace.DryRun, placeCfg)
            if not ok then
                showMessage("DryRun err: " .. tostring(res))
            elseif type(res) == "table" and res.error then
                showMessage("DryRun: " .. tostring(res.error))
            elseif type(res) == "table" and type(res.plan) == "table" then
                showMessage(string.format("DryRun: %d planned spot%s", #res.plan, #res.plan == 1 and "" or "s"))
            else
                showMessage("DryRun completed")
            end
        else
            showMessage("AutoPlacement unavailable")
        end
    end)
    addConnection(preview3dBtn.Activated, function()
        if AutoPlace and type(AutoPlace.ShowPreview3D) == "function" then
            local ok, res = pcall(AutoPlace.ShowPreview3D, placeCfg)
            if not ok then
                showMessage("Preview3D err: " .. tostring(res))
            elseif type(res) == "table" and res.error then
                showMessage("Preview3D: " .. tostring(res.error))
            elseif type(res) == "table" and type(res.plan) == "table" then
                showMessage(string.format("Showing %d 3D marker%s", #res.plan, #res.plan == 1 and "" or "s"))
            else
                showMessage("3D markers updated")
            end
        else
            showMessage("AutoPlacement unavailable")
        end
    end)
    rule(positioning, "Prefer Hill for Hybrids", "HybridPreferHill")
    rule(positioning, "Face Road", "FaceRoad", "Orient attackers toward the path")
    slider(positioning, "Place Delay", "PlaceDelay", 0.1, 1.5, 0.05, function(value)
        return num2(value) .. "s"
    end)

    rule(leaks, "Stick To Players", "StickToPlayers", "Cluster near teammates per lane")
    rule(leaks, "Attack Leaked Enemies", "AttackLeakedEnemies", "Intercept enemies past area")
    slider(leaks, "Leak Ahead %", "LeakAheadPct", 0, 0.30, 0.02, percent)
    makeTextInputCard(leaks, "Leak Attackers Filter", "Blank uses any attacker (e.g. goku naruto)",
        function()
            local keys = {}
            for k, v in pairs(placeCfg.LeakAttackers or {}) do
                if v then table.insert(keys, k) end
            end
            table.sort(keys)
            return table.concat(keys, " ")
        end,
        function(v)
            local map = {}
            for tok in tostring(v or ""):lower():gmatch("[%w_%-]+") do
                map[tok] = true
            end
            placeCfg.LeakAttackers = map
        end,
        { compact = true })

    -- Lanes & Spots Page
    local spotsLeft, spotsRight = makeColumns(spotsPage)
    local spotPickGroup = makeGroup(spotsLeft, "SpotTargets", "Map Spot & Unit Spots")
    local savedSpotsGroup = makeGroup(spotsLeft, "SavedSpots", "Saved map & unit spots")
    local lanesGroup = makeGroup(spotsRight, "AdvancedLanes", "Advanced Lanes (Lane 1–5)")

    local function currentMapKey()
        if AutoPlace and type(AutoPlace.GetMapKey) == "function" then
            local ok, mk = pcall(AutoPlace.GetMapKey)
            if ok and type(mk) == "string" and mk ~= "" then return mk end
        end
        return "place_" .. tostring(game.PlaceId)
    end

    local spotStatusLbl = label(spotPickGroup, "Map: —", { 6, 0, 1, -12, 0, 20 }, 11, C.muted)
    local laneStatusLbl = label(lanesGroup, "Default uses Auto Place Path %", { 6, 0, 1, -12, 0, 20 }, 11, C.muted)

    local selectedPickSlot = 1
    local pickMapBtn = button(spotPickGroup, "Pick Map Spot (click ground)", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 36), C.accentSurface, C.purple, 12)
    pickMapBtn.Name = "PickMapSpot"
    stroke(pickMapBtn, C.purple, 1, 0.5)
    addButtonFeedback(pickMapBtn)

    makeDropdownCard(spotPickGroup, "Unit Spot Slot", nil, function()
        local out = {}
        for s = 1, 6 do
            table.insert(out, { value = s, label = "Slot " .. tostring(s) })
        end
        return out
    end, function()
        return selectedPickSlot
    end, function(opt)
        selectedPickSlot = opt.value
    end, { compact = true, searchable = false, commit = false })

    local pickUnitBtn = button(spotPickGroup, "Pick Unit Spot for Selected Slot", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 36), C.raised, C.cyan, 12)
    pickUnitBtn.Name = "PickUnitSpot"
    stroke(pickUnitBtn, C.cyan, 1, 0.6)
    addButtonFeedback(pickUnitBtn)

    local savedEmptyLbl = label(savedSpotsGroup, "No saved Map Spots or Unit Spots yet", { 6, 0, 1, -12, 0, 24 }, 11, C.muted)
    local spotRowsHolder = new("Frame", {
        Name = "SpotRows", BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.Y,
        Size = UDim2.new(1, -2, 0, 0),
    }, savedSpotsGroup)
    new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, spotRowsHolder)

    local function repaintSpotControls()
        local mk = currentMapKey()
        local hasMapSpot = placeCfg.MapSpots and placeCfg.MapSpots[mk] ~= nil
        spotStatusLbl.Text = hasMapSpot
            and ("Map: " .. mk .. "  ·  Map Spot active")
            or ("Map: " .. mk .. "  ·  No Map Spot")
        spotStatusLbl.TextColor3 = hasMapSpot and C.purple or C.muted
        laneStatusLbl.Text = hasMapSpot
            and "Locked on this map (Map Spot overrides lanes)"
            or "Set % per lane (Default uses Path Position)"
        laneStatusLbl.TextColor3 = hasMapSpot and C.gold or C.muted

        for _, conn in ipairs(spotRowConnections) do pcall(function() conn:Disconnect() end) end
        table.clear(spotRowConnections)
        for _, child in ipairs(spotRowsHolder:GetChildren()) do
            if not child:IsA("UIListLayout") then child:Destroy() end
        end

        local entries = {}
        for mapId, pt in pairs(placeCfg.MapSpots or {}) do
            if type(pt) == "table" and pt.x then
                table.insert(entries, {
                    kind = "map", mapKey = mapId, pt = pt,
                    title = "Map · " .. tostring(mapId),
                    detail = string.format("(%.0f, %.0f, %.0f)", pt.x, pt.y, pt.z),
                })
            end
        end
        for mapId, slotsMap in pairs(placeCfg.UnitSpots or {}) do
            for s, pt in pairs(slotsMap or {}) do
                if type(pt) == "table" and pt.x then
                    table.insert(entries, {
                        kind = "unit", mapKey = mapId, slot = s, pt = pt,
                        title = string.format("Slot %s · %s", tostring(s), tostring(mapId)),
                        detail = string.format("(%.0f, %.0f, %.0f)", pt.x, pt.y, pt.z),
                    })
                end
            end
        end
        table.sort(entries, function(a, b) return a.title < b.title end)
        savedEmptyLbl.Visible = #entries == 0

        for idx, item in ipairs(entries) do
            local row = controlCard(spotRowsHolder, 38, false)
            row.LayoutOrder = idx
            local tLbl = label(row, item.title, { 10, 2, 1, -86, 0, 18 }, 11, item.kind == "map" and C.purple or C.cyan, BOLD)
            tLbl.TextTruncate = Enum.TextTruncate.AtEnd
            local dLbl = label(row, item.detail, { 10, 19, 1, -86, 0, 15 }, 10, C.muted)
            dLbl.TextTruncate = Enum.TextTruncate.AtEnd
            local delBtn = button(row, "×", UDim2.new(1, -70, 0.5, -13), UDim2.fromOffset(62, 26), C.card, C.muted, 11)
            stroke(delBtn)
            local armed = false
            table.insert(spotRowConnections, delBtn.Activated:Connect(function()
                if not armed then
                    armed = true
                    delBtn.Text = "Confirm ×"
                    delBtn.TextColor3 = C.red
                    task.delay(3, function()
                        if armed and delBtn.Parent then
                            armed = false
                            delBtn.Text = "×"
                            delBtn.TextColor3 = C.muted
                        end
                    end)
                else
                    if item.kind == "map" then
                        placeCfg.MapSpots[item.mapKey] = nil
                    elseif placeCfg.UnitSpots[item.mapKey] then
                        placeCfg.UnitSpots[item.mapKey][item.slot] = nil
                        if next(placeCfg.UnitSpots[item.mapKey]) == nil then
                            placeCfg.UnitSpots[item.mapKey] = nil
                        end
                    end
                    repaintAll()
                    onConfigCommit()
                    showMessage("Spot removed")
                end
            end))
        end
    end
    repaintSpotControls()
    table.insert(repainters, repaintSpotControls)

    local function beginSpotPick(kind)
        if not matchAvailable() then
            showMessage("Enter a match first to pick ground spots")
            return
        end
        if not AutoPlace or type(AutoPlace.PickSpotFromClick) ~= "function" then
            showMessage("AutoPlacement picker unavailable")
            return
        end
        UI.pickingSpot = true
        UI.pill.Size = UDim2.fromOffset(252, 40)
        UI.pill.Text = kind == "map"
            and "Click ground: Map Spot (Esc=cancel)"
            or ("Click ground: Slot " .. tostring(selectedPickSlot) .. " (Esc=cancel)")
        UI.setVisible(false)
        AutoPlace.PickSpotFromClick(function(picked)
            enqueueUiTask(function()
                UI.pickingSpot = false
                UI.pill.Size = UDim2.fromOffset(136, 40)
                UI.pill.Text = "Open BBP Center"
                UI.setVisible(true)
                if picked then
                    local mk = picked.mapKey or currentMapKey()
                    if kind == "map" then
                        placeCfg.MapSpots[mk] = { x = picked.x, y = picked.y, z = picked.z }
                        showMessage("Saved Map Spot for " .. mk)
                    else
                        placeCfg.UnitSpots[mk] = placeCfg.UnitSpots[mk] or {}
                        placeCfg.UnitSpots[mk][selectedPickSlot] = { x = picked.x, y = picked.y, z = picked.z }
                        showMessage("Saved Slot " .. selectedPickSlot .. " Spot for " .. mk)
                    end
                    repaintAll()
                    onConfigCommit()
                else
                    showMessage("Spot pick cancelled")
                end
            end)
        end)
    end
    addConnection(pickMapBtn.Activated, function() beginSpotPick("map") end)
    addConnection(pickUnitBtn.Activated, function() beginSpotPick("unit") end)

    local function laneOptions()
        local out = { { value = -1, label = "Default", meta = "Global" } }
        for pct = 0, 100, 5 do
            table.insert(out, { value = pct / 100, label = tostring(pct) .. "%" })
        end
        return out
    end
    for laneIdx = 1, 5 do
        makeDropdownCard(lanesGroup, "Lane " .. tostring(laneIdx), nil, laneOptions, function()
            local v = placeCfg.LanePaths and placeCfg.LanePaths[laneIdx]
            return v ~= nil and (math.round(v * 20) / 20) or -1
        end, function(opt)
            placeCfg.LanePaths = placeCfg.LanePaths or {}
            placeCfg.LanePaths[laneIdx] = (opt.value and opt.value >= 0) and opt.value or nil
        end, { compact = true, searchable = false, minWidth = 170 })
    end
end

-- ============================================================================
-- TAB 3: MATCH, BUFFS & UPGRADE
-- ============================================================================
local function buildMatchTab()
    local waves, upgrades, buffs = makeSectionPages(tabPages[5], { "Waves", "Upgrades", "Unit Skills" })

    local function placeToggle(parent, title, detail, key, accent)
        makeToggle(parent, title, detail,
            function() return placeCfg[key] end,
            function(v) placeCfg[key] = v end,
            { compact = true, accent = accent })
    end

    local wavesLeft, wavesRight = makeColumns(waves)
    local votes = makeGroup(wavesLeft, "WaveVotes", "Wave votes")
    local exits = makeGroup(wavesLeft, "WaveExitRules", "End or leave at a wave")
    local sells = makeGroup(wavesRight, "WaveSellRules", "Sell units at a wave")
    placeToggle(votes, "Auto Start", nil, "AutoStart")
    placeToggle(votes, "Auto Skip", "Skip eligible waves", "AutoSkip")

    makeWaveRuleCard(exits, "Vote to End", "Vote to lose at the selected wave",
        function() return mainCfg.VoteLoseAtWave end,
        function(v) mainCfg.VoteLoseAtWave = v end,
        function() return mainCfg.VoteLoseWave end,
        function(v) mainCfg.VoteLoseWave = v end, 1, 100)
    makeWaveRuleCard(exits, "Auto Leave", "Return to the lobby",
        function() return mainCfg.AutoLeaveAtWave end,
        function(v) mainCfg.AutoLeaveAtWave = v end,
        function() return mainCfg.LeaveWave end,
        function(v) mainCfg.LeaveWave = v end, 1, 100)

    makeWaveRuleCard(sells, "Sell Farms", "Sell farm units",
        function() return placeCfg.AutoSellFarmsAtWave end,
        function(v) placeCfg.AutoSellFarmsAtWave = v end,
        function() return placeCfg.SellFarmsWave end,
        function(v) placeCfg.SellFarmsWave = v end, 1, 100)
    makeWaveRuleCard(sells, "Sell All Units", "Sell all owned units",
        function() return placeCfg.AutoSellAllAtWave end,
        function(v) placeCfg.AutoSellAllAtWave = v end,
        function() return placeCfg.SellAllWave end,
        function(v) placeCfg.SellAllWave = v end, 1, 100)

    local upgradesLeft, upgradesRight = makeColumns(upgrades)
    local upgradeRules = makeGroup(upgradesLeft, "UpgradeRules", "Upgrade rules")
    local checkTiming = makeGroup(upgradesLeft, "AutomationTiming", "Automation timing")
    local exclusions = makeGroup(upgradesRight, "ExcludedUpgrades", "Upgrade exclusions")
    placeToggle(upgradeRules, "Auto Upgrade", "Spend Yen on placed units", "AutoUpgrade")
    placeToggle(upgradeRules, "Follow Upgrade Order", "Save Yen & upgrade top-priority unit first", "UseUpgradeOrder", C.purple)
    placeToggle(upgradeRules, "Upgrade Farms First", "Prioritize farm units before attackers", "UpgradeFarmsFirst")
    placeToggle(upgradeRules, "Smart Farm Upgrade", "Upgrade affordable farms while saving", "SmartFarmUpgrade")
    makeSlider(checkTiming, "Tick Interval", 0.1, 1.0, 0.05,
        function() return placeCfg.TickInterval end,
        function(v) placeCfg.TickInterval = v end,
        function(v) return num2(v) .. "s" end,
        { flat = true })

    local noUpgradeBox = new("Frame", {
        Name = "UnitIdEditor", BackgroundTransparency = 1,
        Size = UDim2.new(1, -2, 0, 97),
    }, exclusions)
    label(noUpgradeBox, "Separate IDs with commas or spaces", { 2, 0, 1, -4, 0, 18 }, 11, C.muted)
    local idInput = new("TextBox", {
        Name = "UnitIds", BackgroundColor3 = C.header, BorderSizePixel = 0,
        Position = UDim2.fromOffset(2, 22), Size = UDim2.new(1, -4, 0, 36),
        PlaceholderText = "Type IDs and press Enter",
        PlaceholderColor3 = C.muted, Text = "", ClearTextOnFocus = false,
        TextColor3 = C.text, TextSize = 12, Font = FONT,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, noUpgradeBox)
    corner(idInput, 8)
    local inputBorder = stroke(idInput)
    addConnection(idInput.Focused, function()
        animate(inputBorder, { Color = C.focus }, 0.19)
        animate(idInput, { BackgroundColor3 = C.surfaceHover }, 0.19)
    end)
    new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, idInput)
    local chipStrip = new("ScrollingFrame", {
        BackgroundTransparency = 1, BorderSizePixel = 0,
        Position = UDim2.fromOffset(2, 63), Size = UDim2.new(1, -4, 0, 31),
        ScrollBarThickness = 3, ScrollBarImageColor3 = C.purple, ScrollingDirection = Enum.ScrollingDirection.X,
        CanvasSize = UDim2.fromOffset(0, 0), AutomaticCanvasSize = Enum.AutomaticSize.X,
    }, noUpgradeBox)
    new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, chipStrip)
    local noIdsLabel = label(noUpgradeBox, "No unit IDs excluded", { 2, 63, 1, -4, 0, 26 }, 11, C.muted)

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
        noIdsLabel.Visible = #ids == 0
        for _, id in ipairs(ids) do
            local chip = button(chipStrip, id .. "  ×", UDim2.fromOffset(0, 0),
                UDim2.fromOffset(math.max(52, 24 + #id * 7), 26), C.accentSurface, C.purple, 11)
            table.insert(chipConnections, chip.Activated:Connect(function()
                placeCfg.NoUpgradeIds[id] = nil
                repaintChips()
                onConfigCommit()
            end))
        end
    end
    repaintChips()
    table.insert(repainters, repaintChips)

    addConnection(idInput.FocusLost, function()
        animate(inputBorder, { Color = C.border }, 0.19)
        animate(idInput, { BackgroundColor3 = C.header }, 0.19)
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
            onConfigCommit()
        end
    end)

    local upgradeCaps = makeGroup(upgradesRight, "UnitUpgradeOrder", "Upgrade order & max cap (ลำดับอัพตัว)")
    makeUnitOrderBoard(upgradeCaps, "SlotUpgradeOrder", {
        showCap = true,
        subtitle = "เรียงลำดับตัวที่จะให้อัพก่อน (#1 ก่อนเสมอ) + เลือกขั้นสูงสุด (Max / 0 / 1..N)",
    })

    local buffsLeft, buffsRight = makeColumns(buffs)
    local support = makeGroup(buffsLeft, "SupportUnits", "Auto-cast support buffs")
    local buffTiming = makeGroup(buffsRight, "BuffTiming", "Buff timing")
    placeToggle(support, "Auto Use Abilities", "Cast active skills on all units", "AutoUseAbilities", C.cyan)
    placeToggle(support, "Commander", "Erwin", "AutoCommander", C.cyan)
    placeToggle(support, "Windsong", "Wendy / Wenda", "AutoWindsong", C.cyan)
    placeToggle(support, "Elfy", "Sylph / evolved Leafa", "AutoElfy", C.cyan)
    placeToggle(support, "Auto Buff Rebuff", "Re-triggers support buffs right as cooldown finishes", "AutoBuffRebuff", C.cyan)
    placeToggle(support, "Auto Griffith Sacrifice", "Triggers Griffith Eclipse automatically when ready", "AutoGriffith", C.purple)
    makeDropdownCard(support, "Griffith Trigger", nil, function()
        return {
            { value = "All Units Placed", label = "All Units Placed" },
            { value = "At Wave", label = "At Wave" },
        }
    end, function() return tostring(placeCfg.GriffithStart or "All Units Placed") end, function(opt)
        placeCfg.GriffithStart = tostring(opt.value or "All Units Placed")
    end, { compact = true, searchable = false })
    placeToggle(support, "Auto Mahoraga Mode", "Switches Mahoraga wheel automatically (Normal vs Boss)", "AutoMahoraga", C.gold)
    makeDropdownCard(support, "Mahoraga Normal Mode", nil, function()
        return {
            { value = "Off", label = "Off" },
            { value = "BOSS", label = "BOSS (Strongest)" },
            { value = "DEF", label = "DEF (First)" },
            { value = "ATK", label = "ATK (Range)" },
        }
    end, function() return tostring(placeCfg.MahoragaMode or "Off") end, function(opt)
        placeCfg.MahoragaMode = tostring(opt.value or "Off")
    end, { compact = true, searchable = false })
    makeDropdownCard(support, "Mahoraga Boss Mode", nil, function()
        return {
            { value = "Off", label = "Off" },
            { value = "BOSS", label = "BOSS (Strongest)" },
            { value = "DEF", label = "DEF (First)" },
            { value = "ATK", label = "ATK (Range)" },
        }
    end, function() return tostring(placeCfg.MahoragaBossMode or "BOSS") end, function(opt)
        placeCfg.MahoragaBossMode = tostring(opt.value or "BOSS")
    end, { compact = true, searchable = false })
    placeToggle(support, "Auto Mahoraga Adaptation", "Automatically selects Mahoraga adaptation upgrades", "AutoAdapt", C.green)

    makeSlider(buffTiming, "Buff Check Interval", 0.3, 3.0, 0.1,
        function() return placeCfg.BuffInterval end,
        function(v) placeCfg.BuffInterval = v end,
        function(v) return string.format("%.1fs", v) end,
        { flat = true, accent = C.cyan })

    makeSlider(buffTiming, "Stagger Delay", 0, 30, 0.5,
        function() return placeCfg.BuffStaggerDelay end,
        function(v) placeCfg.BuffStaggerDelay = v end,
        function(v) return string.format("%.1fs", v) end,
        { flat = true, accent = C.cyan })
end

-- ============================================================================
-- TAB 4: UNIT SLOTS (1-6)
-- ============================================================================
local function readEquipped()
    local src = ReplicatedStorage:FindFirstChild("src")
    local loaderModule = src and src:FindFirstChild("Loader")
    if not loaderModule then return nil, "Unavailable in lobby / loading" end
    local okLoader, Loader = safeCallGame(require, loaderModule)
    if not okLoader or type(Loader) ~= "table" then return nil, "Loader unavailable" end
    local okSvc, svc = safeCallGame(Loader.load_client_service, nil, "UnitCollectionServiceClient")
    local okData, units = safeCallGame(Loader.load_data, nil, "Units")
    if not okData or type(units) ~= "table" then
        local dataModule = src:FindFirstChild("Data") and src.Data:FindFirstChild("Units")
        if dataModule then
            local ok, result = safeCallGame(require, dataModule)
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
                local isFarmUnit = (tonumber(info.farm_amount) or 0) > 0 or info.is_farm == true
                    or (type(info.unit_type) == "string" and info.unit_type:lower():find("farm", 1, true) ~= nil)
                if not isFarmUnit and type(info.upgrade) == "table" then
                    for _, uTier in pairs(info.upgrade) do
                        if type(uTier) == "table" and (tonumber(uTier.farm_amount) or 0) > 0 then
                            isFarmUnit = true
                            break
                        end
                    end
                end
                local idL = tostring(id or ""):lower()
                local nmL = tostring(name):lower()
                if not isFarmUnit and (idL:find("bulma", 1, true) or idL:find("bulby", 1, true)
                    or idL:find("speedwagon", 1, true) or idL:find("takaroda", 1, true)
                    or nmL:find("bulby", 1, true) or nmL:find("bulma", 1, true)
                    or nmL:find("speedcart", 1, true) or nmL == "c.e.o.") then
                    isFarmUnit = true
                end
                local tag = isFarmUnit and "FARM"
                    or (info._NO_ATTACKS_UNIT == true and "SUPPORT")
                    or (info.hill_unit and "HILL")
                    or (info.hybrid_placement and "HYBRID") or "GROUND"
                local maxUpg = (type(info.upgrade) == "table" and #info.upgrade > 0) and #info.upgrade or nil
                result[slot] = {
                    name = tostring(name),
                    id = tostring(id or ""),
                    tag = tag,
                    maxUpg = maxUpg,
                    rarity = info.rarity or rec.rarity or 3,
                    modelRef = info.model,
                }
            end
        end
    end
    return result, nil
end

local function buildSlotsTab()
    local pages = { makeSectionPages(tabPages[6], { "1", "2", "3", "4", "5", "6" }) }

    for slot, page in ipairs(pages) do
        local loadoutStatus = new("Frame", {
            Name = "LoadoutStatus", BackgroundColor3 = C.accentSurface, BorderSizePixel = 0,
            Size = UDim2.new(1, -2, 0, 38),
        }, page)
        corner(loadoutStatus, 9)
        local summary = label(loadoutStatus, "Checking loadout…", { 12, 0, 1, -24, 1, 0 }, 12, C.purple, BOLD)
        summary.Name = "Summary"
        local card = new("Frame", {
            Name = "UnitSlot" .. slot, BackgroundColor3 = C.card, BorderSizePixel = 0,
            Size = UDim2.new(1, -2, 0, 370),
        }, page)
        corner(card, 11)
        stroke(card)
        local iconHost = new("Frame", {
            Name = "SlotPortrait", BackgroundColor3 = C.header, BorderSizePixel = 0,
            Position = UDim2.fromOffset(12, 6), Size = UDim2.fromOffset(32, 32), ClipsDescendants = true,
        }, card)
        corner(iconHost, 6)
        local nameLabel = label(card, "Slot " .. slot, { 50, 7, 1, -142, 0, 28 }, 14, C.text, BOLD)
        local tag = new("TextLabel", {
            BackgroundColor3 = C.raised, BorderSizePixel = 0,
            Position = UDim2.new(1, -86, 0, 10), Size = UDim2.fromOffset(74, 23),
            Font = BOLD, TextColor3 = C.muted, TextSize = 11, Text = "Checking",
        }, card)
        corner(tag, 6)
        new("Frame", {
            BackgroundColor3 = C.border, BorderSizePixel = 0,
            Position = UDim2.fromOffset(12, 43), Size = UDim2.new(1, -24, 0, 1),
        }, card)

        label(card, "Slot status", { 12, 52, 0.5, -17, 0, 17 }, 12, C.muted, BOLD)
        local enableTrack = button(card, "", UDim2.fromOffset(12, 73), UDim2.new(0.5, -18, 0, 34), C.accentSurface)
        local enabledBorder = stroke(enableTrack)
        local function paintEnabled(anim)
            local on = placeCfg.SlotEnabled[slot] ~= false
            local background = on and C.accentSurface or C.raised
            local foreground = on and C.purple or C.muted
            enableTrack.Text = on and "Enabled" or "Disabled"
            enabledBorder.Color = on and C.purple or C.border
            enabledBorder.Transparency = on and 0.57 or 0
            if anim then
                animate(enableTrack, { BackgroundColor3 = background, TextColor3 = foreground })
            else
                enableTrack.BackgroundColor3 = background
                enableTrack.TextColor3 = foreground
            end
        end
        paintEnabled(false)
        table.insert(repainters, function() paintEnabled(false) end)
        addConnection(enableTrack.Activated, function()
            placeCfg.SlotEnabled[slot] = not (placeCfg.SlotEnabled[slot] ~= false)
            paintEnabled(true)
            onConfigCommit()
        end)

        local orderHolder = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 117), Size = UDim2.new(0.5, -18, 0, 56) }, card)
        makeStepper(orderHolder, "Placement order", 1, 6,
            function() return placeCfg.SlotOrder[slot] or slot end,
            function(v) placeCfg.SlotOrder[slot] = v end)

        local limitHolder = new("Frame", { BackgroundTransparency = 1, Position = UDim2.new(0.5, 6, 0, 117), Size = UDim2.new(0.5, -18, 0, 56) }, card)
        makeStepper(limitHolder, "Unit limit", 1, 6,
            function() return placeCfg.SlotLimit[slot] or 6 end,
            function(v) placeCfg.SlotLimit[slot] = v end)

        -- Target Priority Dropdown
        local targetLabel = label(card, "Target priority", { 0, 52, 0.5, -18, 0, 17 }, 12, C.muted, BOLD)
        targetLabel.Position = UDim2.new(0.5, 6, 0, 52)
        local targetBtn = new("TextButton", {
            Name = "TargetPriority",
            BackgroundColor3 = C.raised,
            BorderSizePixel = 0,
            Position = UDim2.new(0.5, 6, 0, 73),
            Size = UDim2.new(0.5, -18, 0, 34),
            Text = "",
            AutoButtonColor = false,
        }, card)
        corner(targetBtn, 8)
        local targetOutline = stroke(targetBtn)
        bindControlFeedback(targetBtn, targetOutline, C.raised)
        local targetValLbl = label(targetBtn, "Default", { 12, 0, 1, -34, 1, 0 }, 12, C.text, BOLD)
        targetValLbl.TextTruncate = Enum.TextTruncate.AtEnd
        local targetChevron = createChevron(targetBtn, C.muted)
        local function paintTarget()
            local cur = placeCfg.SlotTarget[slot] or "Default"
            targetValLbl.Text = cur
            targetValLbl.TextColor3 = cur == "Default" and C.text or C.purple
        end
        paintTarget()
        table.insert(repainters, paintTarget)
        addConnection(targetBtn.Activated, function()
            local options = {}
            for _, t in ipairs(TARGETS) do
                table.insert(options, { value = t, label = t })
            end
            openDropdown({
                anchor = targetBtn,
                chevron = targetChevron,
                outline = targetOutline,
                items = options,
                selectedValue = placeCfg.SlotTarget[slot] or "Default",
                searchable = false,
                minWidth = math.max(targetBtn.AbsoluteSize.X, 180),
                onSelect = function(opt)
                    placeCfg.SlotTarget[slot] = opt.value == "Default" and nil or opt.value
                    paintTarget()
                    revealValue(targetValLbl)
                    onConfigCommit()
                end,
            })
        end)

        -- Assigned Lane Dropdown
        label(card, "Assigned lane", { 12, 186, 0.42, -16, 0, 32 }, 12, C.text, BOLD)
        local laneBtn = new("TextButton", {
            Name = "AssignedLane",
            BackgroundColor3 = C.raised,
            BorderSizePixel = 0,
            Position = UDim2.new(0.42, 4, 0, 185),
            Size = UDim2.new(0.58, -16, 0, 34),
            Text = "",
            AutoButtonColor = false,
        }, card)
        corner(laneBtn, 8)
        local laneOutline = stroke(laneBtn)
        bindControlFeedback(laneBtn, laneOutline, C.raised)
        local laneValLbl = label(laneBtn, "Any", { 12, 0, 1, -34, 1, 0 }, 12, C.text, BOLD)
        laneValLbl.TextTruncate = Enum.TextTruncate.AtEnd
        local laneChevron = createChevron(laneBtn, C.muted)
        local function paintLane()
            local mk = AutoPlace and type(AutoPlace.GetMapKey) == "function" and select(2, pcall(AutoPlace.GetMapKey)) or nil
            local hasUnitSpot = mk and placeCfg.UnitSpots and placeCfg.UnitSpots[mk]
                and (placeCfg.UnitSpots[mk][slot] or placeCfg.UnitSpots[mk][tostring(slot)]) ~= nil
            local assigned = placeCfg.SlotLane and placeCfg.SlotLane[slot]
            if hasUnitSpot then
                laneValLbl.Text = "Locked (Unit Spot)"
                laneValLbl.TextColor3 = C.gold
            elseif assigned then
                laneValLbl.Text = "Lane " .. tostring(assigned)
                laneValLbl.TextColor3 = C.cyan
            else
                laneValLbl.Text = "Any (spread)"
                laneValLbl.TextColor3 = C.text
            end
        end
        paintLane()
        table.insert(repainters, paintLane)
        addConnection(laneBtn.Activated, function()
            local opts = { { value = 0, label = "Any (spread)" } }
            for l = 1, 5 do
                table.insert(opts, { value = l, label = "Lane " .. tostring(l) })
            end
            openDropdown({
                anchor = laneBtn,
                chevron = laneChevron,
                outline = laneOutline,
                items = opts,
                selectedValue = (placeCfg.SlotLane and placeCfg.SlotLane[slot]) or 0,
                searchable = false,
                minWidth = math.max(laneBtn.AbsoluteSize.X, 180),
                onSelect = function(opt)
                    placeCfg.SlotLane = placeCfg.SlotLane or {}
                    placeCfg.SlotLane[slot] = (opt.value and opt.value > 0) and opt.value or nil
                    repaintAll()
                    revealValue(laneValLbl)
                    onConfigCommit()
                end,
            })
        end)

        -- Max Upgrade Cap Dropdown
        label(card, "Max upgrade", { 12, 230, 0.42, -16, 0, 32 }, 12, C.text, BOLD)
        local maxUpgBtn = new("TextButton", {
            Name = "MaxUpgrade",
            BackgroundColor3 = C.raised,
            BorderSizePixel = 0,
            Position = UDim2.new(0.42, 4, 0, 229),
            Size = UDim2.new(0.58, -16, 0, 34),
            Text = "",
            AutoButtonColor = false,
        }, card)
        corner(maxUpgBtn, 8)
        local maxUpgOutline = stroke(maxUpgBtn)
        bindControlFeedback(maxUpgBtn, maxUpgOutline, C.raised)
        local maxUpgValLbl = label(maxUpgBtn, "Max (Unlimited)", { 12, 0, 1, -34, 1, 0 }, 12, C.text, BOLD)
        maxUpgValLbl.TextTruncate = Enum.TextTruncate.AtEnd
        local maxUpgChevron = createChevron(maxUpgBtn, C.muted)
        local function paintMaxUpg()
            local cur = placeCfg.SlotMaxUpgrade and placeCfg.SlotMaxUpgrade[slot]
            local mUpg = slotViews[slot] and slotViews[slot].maxUpg or nil
            if cur == nil then
                maxUpgValLbl.Text = mUpg and ("Max (Unlimited · " .. tostring(mUpg) .. ")") or "Max (Unlimited)"
                maxUpgValLbl.TextColor3 = C.text
            elseif cur <= 0 then
                maxUpgValLbl.Text = "0 · Don't upgrade"
                maxUpgValLbl.TextColor3 = C.gold
            else
                maxUpgValLbl.Text = mUpg and ("Upgrade " .. tostring(cur) .. " / " .. tostring(mUpg)) or ("Up to Upgrade " .. tostring(cur))
                maxUpgValLbl.TextColor3 = C.purple
            end
        end
        paintMaxUpg()
        table.insert(repainters, paintMaxUpg)
        addConnection(maxUpgBtn.Activated, function()
            local mUpg = slotViews[slot] and slotViews[slot].maxUpg or nil
            local cur = placeCfg.SlotMaxUpgrade and placeCfg.SlotMaxUpgrade[slot]
            local hi = math.max(mUpg or 20, tonumber(cur) or 0)
            local opts = {
                { value = -1, label = mUpg and ("Max (Unlimited · " .. tostring(mUpg) .. ")") or "Max (Unlimited)" },
                { value = 0, label = "0 · Don't upgrade" },
            }
            for lv = 1, hi do
                table.insert(opts, { value = lv, label = "Upgrade " .. tostring(lv) })
            end
            openDropdown({
                anchor = maxUpgBtn,
                chevron = maxUpgChevron,
                outline = maxUpgOutline,
                items = opts,
                selectedValue = (cur == nil) and -1 or cur,
                searchable = false,
                minWidth = math.max(maxUpgBtn.AbsoluteSize.X, 180),
                onSelect = function(opt)
                    placeCfg.SlotMaxUpgrade = placeCfg.SlotMaxUpgrade or {}
                    if opt.value == nil or opt.value < 0 then
                        placeCfg.SlotMaxUpgrade[slot] = nil
                    else
                        placeCfg.SlotMaxUpgrade[slot] = opt.value
                    end
                    repaintAll()
                    revealValue(maxUpgValLbl)
                    onConfigCommit()
                end,
            })
        end)

        -- Custom Path Override
        new("Frame", {
            BackgroundColor3 = C.border, BorderSizePixel = 0,
            Position = UDim2.fromOffset(12, 275), Size = UDim2.new(1, -24, 0, 1),
        }, card)
        local customToggle = button(card, "Custom path off", UDim2.new(1, -127, 0, 285), UDim2.fromOffset(115, 32), C.raised, C.muted, 11)
        stroke(customToggle)
        label(card, "Path position", { 12, 285, 1, -145, 0, 32 }, 12, C.text, BOLD)
        local sliderCard, repaintPath = makeSlider(card, "Path position", 0, 1, 0.01,
            function() return placeCfg.SlotTargetPath[slot] end,
            function(v) placeCfg.SlotTargetPath[slot] = v end,
            percent, {
                height = 45,
                flat = true,
                hideTitle = true,
                accent = C.purple,
                isEnabled = function() return placeCfg.SlotTargetPath[slot] ~= nil end,
                fallbackValue = function() return placeCfg.TargetPathPos end,
                disabledText = function() return "Global " .. percent(placeCfg.TargetPathPos) end,
            })
        sliderCard.Position = UDim2.fromOffset(0, 312)
        local function repaintCustom()
            local mk = AutoPlace and type(AutoPlace.GetMapKey) == "function" and select(2, pcall(AutoPlace.GetMapKey)) or nil
            local hasUnitSpot = mk and placeCfg.UnitSpots and placeCfg.UnitSpots[mk]
                and (placeCfg.UnitSpots[mk][slot] or placeCfg.UnitSpots[mk][tostring(slot)]) ~= nil
            local hasLane = placeCfg.SlotLane and placeCfg.SlotLane[slot] ~= nil
            local enabled = placeCfg.SlotTargetPath[slot] ~= nil
            if hasUnitSpot then
                customToggle.Text = "Locked (Unit Spot)"
                customToggle.TextColor3 = C.gold
                customToggle.BackgroundColor3 = C.raised
            elseif hasLane then
                customToggle.Text = "Locked (Lane " .. tostring(placeCfg.SlotLane[slot]) .. ")"
                customToggle.TextColor3 = C.cyan
                customToggle.BackgroundColor3 = C.raised
            else
                customToggle.Text = enabled and "Custom path on" or "Custom path off"
                customToggle.TextColor3 = enabled and C.purple or C.muted
                customToggle.BackgroundColor3 = enabled and C.accentSurface or C.raised
            end
            repaintPath()
        end
        repaintCustom()
        table.insert(repainters, repaintCustom)
        addConnection(customToggle.Activated, function()
            if placeCfg.SlotTargetPath[slot] == nil then
                placeCfg.SlotTargetPath[slot] = placeCfg.TargetPathPos
            else
                placeCfg.SlotTargetPath[slot] = nil
            end
            repaintCustom()
            onConfigCommit()
        end)

        slotViews[slot] = {
            name = nameLabel,
            iconHost = iconHost,
            lastSig = nil,
            tag = tag,
            summary = summary,
            repaintPath = repaintPath,
            repaintCustom = repaintCustom,
            paintMaxUpg = paintMaxUpg,
            maxUpg = nil,
        }
    end
end

local function refreshSlots()
    if S.disposed or S.refreshingSlots then return end
    S.refreshingSlots = true
    S.slotThread = task.spawn(function()
        local ok, slots = pcall(readEquipped)
        enqueueUiTask(function()
            S.refreshingSlots = false
            local hasLoadout = ok and slots ~= nil
            if hasLoadout then
                S.equippedUnits = slots
            end
            local equippedCount = 0
            if hasLoadout then
                for _ in pairs(slots) do
                    equippedCount += 1
                end
            end
            local statusText = hasLoadout and string.format("%d of 6 slots equipped", equippedCount) or "Loadout unavailable. Retrying…"
            local statusColor = hasLoadout and C.purple or C.muted
            for slot = 1, 6 do
                local info = hasLoadout and slots[slot]
                local view = slotViews[slot]
                if view then
                    view.summary.Text = statusText
                    view.summary.TextColor3 = statusColor
                    if info then
                        view.name.Text = string.format("Slot %d  ·  %s", slot, info.name)
                        view.tag.Text = info.tag:sub(1, 1) .. info.tag:sub(2):lower()
                        view.tag.TextColor3 = (info.tag == "HILL" or info.tag == "HYBRID") and C.cyan
                            or (info.tag == "FARM" and C.green or C.muted)
                        view.maxUpg = info.maxUpg
                    else
                        view.name.Text = "Slot " .. slot
                        view.tag.Text = hasLoadout and "Empty" or "Unknown"
                        view.tag.TextColor3 = C.muted
                        view.maxUpg = nil
                    end
                    if type(view.paintMaxUpg) == "function" then
                        view.paintMaxUpg()
                    end
                    if view.iconHost then
                        local sig = info and (tostring(info.id) .. "|" .. tostring(info.rarity or "") .. "|" .. tostring(info.tag)) or ("empty|" .. tostring(slot))
                        if view.lastSig ~= sig then
                            view.lastSig = sig
                            for _, ch in ipairs(view.iconHost:GetChildren()) do
                                if not ch:IsA("UICorner") then ch:Destroy() end
                            end
                            makeUnitPortraitThumb(view.iconHost, info and info.id or ("slot_" .. tostring(slot)), info and info.modelRef or nil, UDim2.fromOffset(0, 0), 32, 5, info and info.name or ("S" .. tostring(slot)), info and info.rarity or 3)
                        end
                    end
                end
                local capView = slotCapViews[slot]
                if capView then
                    capView.maxUpg = info and info.maxUpg or nil
                    capView.nameLbl.Text = info and string.format("%d · %s", slot, info.name) or ("Slot " .. slot)
                    if type(capView.paint) == "function" then
                        capView.paint()
                    end
                end
            end
            for _, paintFn in ipairs(unitOrderBoards) do
                pcall(paintFn)
            end
        end)
    end)
end

local function parseXTConfig(raw)
    local text = tostring(raw or ""):match("^%s*(.-)%s*$") or ""
    if text:sub(1, 4) ~= "XTC;" or text:sub(-3) ~= ";XT" then
        return nil, "Not an XTC;...;XT code"
    end
    local idMap = S._xtIdMap
    if not idMap then
        idMap = {
            [1]="anti_afk",[2]="auto_abilities",[3]="auto_challenge",[4]="auto_daily_challenge",[5]="auto_dungeon",
            [6]="auto_event",[7]="auto_join",[8]="auto_legend",[9]="auto_load",[10]="auto_mansion",
            [11]="auto_place",[12]="auto_portal",[13]="auto_raid",[14]="auto_rejoin",[15]="auto_sell",
            [16]="auto_upgrade",[17]="black_screen",[18]="buff_erwin",[19]="buff_wenda",[20]="challenge_rewards",
            [21]="contract_slot",[22]="dungeon_avoid_curse",[23]="dungeon_buy",[24]="dungeon_buy_items",[25]="dungeon_rooms",
            [26]="dungeon_shrine",[27]="event_card_avoid",[28]="event_card_take",[29]="event_cards",[30]="event_keep",
            [31]="event_keep_units",[32]="event_spell_drop",[33]="event_spells",[34]="friends_only",[35]="hide_players",
            [36]="join_last_act",[37]="join_last_room",[38]="language",[39]="leave_wave",[40]="leave_wave_at",
            [41]="legend_act",[42]="legend_stage",[43]="low_graphics",[44]="macro_delay",[45]="macro_name",
            [46]="macro_play",[47]="macro_selected",[48]="mansion_difficulty",[49]="mansion_room",[50]="map_setup",
            [51]="map_setup_on",[52]="match_contract",[53]="match_daily",[54]="match_event",[55]="match_leave",
            [56]="match_legend",[57]="match_next_portal",[58]="match_next_room",[59]="match_next_story",[60]="match_raid",
            [61]="match_replay",[62]="match_skip",[63]="match_start",[64]="match_story",[65]="place_order",
            [66]="place_path",[67]="plan_fill",[68]="plan_name",[69]="plan_selected",[70]="portal_item",
            [71]="quest_battlepass",[72]="quest_claim",[73]="quest_daily",[74]="quest_level",[75]="quest_missions",
            [76]="quest_npc",[77]="raid_act",[78]="raid_world",[79]="sell_keep_shiny",[80]="sell_rarities",
            [81]="sell_wave",[82]="sell_wave_at",[83]="slot_limit",[84]="slot_limit_1",[85]="slot_limit_2",
            [86]="slot_limit_3",[87]="slot_limit_4",[88]="slot_limit_5",[89]="slot_limit_6",[90]="slot_order",
            [91]="slot_target_1",[92]="slot_target_2",[93]="slot_target_3",[94]="slot_target_4",[95]="slot_target_5",
            [96]="slot_target_6",[97]="slot_target_on",[98]="story_act",[99]="story_difficulty",[100]="story_mode",
            [101]="story_world",[102]="toggle_key",[103]="ui_scale",[104]="use_plan",[105]="webhook_match_end",
            [106]="slot_path_1",[107]="slot_path_2",[108]="slot_path_3",[109]="slot_path_4",[110]="slot_path_5",
            [111]="slot_path_6",[112]="upgrade_order",[113]="slot_uorder",[114]="slot_ulimit_1",[115]="slot_ulimit_2",
            [116]="slot_ulimit_3",[117]="slot_ulimit_4",[118]="slot_ulimit_5",[119]="slot_ulimit_6",[120]="slot_ability_1",
            [121]="slot_ability_2",[122]="slot_ability_3",[123]="slot_ability_4",[124]="slot_ability_5",[125]="slot_ability_6",
            [126]="slot_ability_wave_1",[127]="slot_ability_wave_2",[128]="slot_ability_wave_3",[129]="slot_ability_wave_4",[130]="slot_ability_wave_5",
            [131]="slot_ability_wave_6",[132]="auto_walk",[133]="dungeon_open_chests",[134]="upgrade_farm_first",[135]="team_swap",
            [136]="team_story",[137]="team_legend",[138]="team_raid",[139]="team_mansion",[140]="team_challenge",
            [141]="team_daily",[142]="team_portal",[143]="team_contract",[144]="team_event",[145]="team_dungeon",
            [146]="mode_order",[147]="mode_runs",[148]="prio_newday",[149]="summon_banner",[150]="summon_amount",
            [151]="summon_keep",[152]="summon_tickets",[153]="auto_summon",[154]="gold_buy_items",[155]="gold_keep",
            [156]="auto_gold_shop",[157]="dungeon_shrine_curses",[158]="dungeon_shrine_want",[159]="dungeon_avoid_curses",[160]="webhook_dungeon_chests",
            [161]="dungeon_auto_leave",[162]="auto_hide_menu",[163]="auto_relics",[164]="relic_pick",[165]="relic_want",
            [166]="auto_evolve",[167]="evolve_pick",[168]="event_up_dps",[169]="match_mansion_last",[170]="buff_wait_erwin_2",
            [171]="buff_wait_erwin_3",[172]="buff_wait_erwin_4",[173]="buff_wait_wendy_2",[174]="buff_wait_wendy_3",[175]="buff_wait_wendy_4",
            [176]="sell_farm_wave",[177]="sell_farm_wave_at",[178]="event_keep_amounts",[179]="event_spell_keep",[180]="event_merge",
            [181]="event_merge_units",[182]="event_merge_pct",[183]="event_spell_list",[184]="ap_steps_on",[185]="ap_steps",
            [186]="upgrade_farm_saving",[187]="hide_units_fx",[188]="event_card_cash",[189]="event_merge_times",[190]="dungeon_open_at",
            [191]="buffed_only",[192]="buff_swap_on",[193]="buff_swap_rules",[194]="event_merge_wave",[195]="match_challenge",
            [196]="event_merge_slots",[197]="macro_any_map",[198]="world_skip",[199]="event_merge_mode",[200]="event_merge_hill",
            [201]="event_merge_ground",[202]="event_min_dps",[203]="event_keep_by",[204]="event_min_dps_wave",[205]="gamble_buy_items",
            [206]="gamble_keep",[207]="auto_gamble_shop",[208]="auto_worthiness",[209]="worth_pick",[210]="worth_mode",
            [211]="worth_goal_dmg",[212]="worth_goal_spa",[213]="worth_goal_range",[214]="ap_profiles",[215]="ap_profile",
            [216]="mode_setup",[217]="dungeon_leave_losses",[218]="place_anywhere",[219]="auto_summer",[220]="match_summer",
            [221]="summer_board",[222]="team_summer",[223]="portal_min_tier",[224]="next_portal_items",[225]="next_portal_min_tier",
            [226]="next_portal_max_tier",[227]="next_portal_buff",[228]="next_portal_debuff",[229]="next_portal_order",[230]="portal_max_tier",
            [231]="portal_order",[232]="join_portal",[233]="join_min_tier",[234]="join_max_tier",[235]="join_order",
            [236]="hybrid_ground",[237]="hybrid_hill",[238]="event_quests",[239]="merchant_buy_items",[240]="merchant_keep",
            [241]="auto_merchant",[242]="merchant_keep_gems",[243]="artifact_join",[244]="auto_artifact",[245]="artifact_claim",
            [246]="team_artifact",[247]="ghost_place",[248]="place_area",[249]="event_card_take_order",[250]="event_card_avoid_order",
            [251]="buff_elfy",[252]="buff_wait_leafa_evolved_2",[253]="buff_wait_leafa_evolved_3",[254]="buff_wait_leafa_evolved_4",[255]="griffin_on",
            [256]="griffin_type",[257]="griffin_slot",[258]="slot_bar_at_1",[259]="slot_bar_at_2",[260]="slot_bar_at_3",
            [261]="slot_bar_at_4",[262]="slot_bar_at_5",[263]="slot_bar_at_6",[264]="lane_adv",[265]="lane_path_1",
            [266]="lane_path_2",[267]="lane_path_3",[268]="lane_path_4",[269]="lane_path_5",[270]="summon_stop_mythic",
            [271]="griffin_start",[272]="griffin_wave",[273]="portal_delete",[274]="portal_delete_tier",[275]="auto_portal_delete",
            [276]="event_low_leave",[277]="event_low_level",[278]="event_card_avoid_limits",[279]="event_low_count",[280]="vote_lose_wave",
            [281]="vote_lose_wave_at",[282]="webhook_ping_secret",[283]="hide_map",[284]="event_few_leave",[285]="event_few_min",
            [286]="portal_delete_debuff",[287]="anti_leak",[288]="anti_leak_ahead",[289]="buff_rebuff",[290]="charm_delete",
            [291]="auto_charm_delete",[292]="charm_keep_dmg",[293]="charm_keep_reward",[294]="charm_keep_secret",[295]="charm_keep_final",
            [296]="anti_leak_units",[297]="portal_delete_debuff_tier",[298]="auto_redeem_codes",[299]="event_card_mode",[300]="event_card_smart_level",
            [301]="stick_players",[302]="capsule_open_items",[303]="auto_open_capsules",[304]="macro_auto_equip",[305]="ap_auto_equip",
            [306]="misty_stages",[307]="misty_join",[308]="auto_misty",[309]="team_misty",[310]="smith_put",
            [311]="smith_sell",[312]="smith_up_forge",[313]="smith_up_sword",[314]="auto_etower",[315]="team_etower",
            [316]="etower_join",[317]="etower_next",[318]="slot_boss_hp_1",[319]="slot_boss_hp_2",[320]="slot_boss_hp_3",
            [321]="slot_boss_hp_4",[322]="slot_boss_hp_5",[323]="slot_boss_hp_6",
        }
        S._xtIdMap = idMap
    end
    local bodyText = text:sub(5, #text - 3)
    local parsed = {}
    for token in string.gmatch(bodyText, "([^;]+)") do
        local key, op, val = token:match("^'([%w_%-]+)([%+%-=#%[%{])(.*)$")
        if not key then
            local numKey
            numKey, op, val = token:match("^(%d+)([%+%-=#%[%{])(.*)$")
            if numKey then
                local n = tonumber(numKey)
                key = (n and idMap[n]) or n
            end
        end
        if key ~= nil and op then
            if op == "+" then
                parsed[key] = true
            elseif op == "-" then
                parsed[key] = false
            elseif op == "#" then
                local n = tonumber(val)
                if n ~= nil then parsed[key] = n end
            elseif op == "=" then
                parsed[key] = val
            elseif op == "[" then
                local cleanVal = val:gsub("%]$", "")
                local list = {}
                if cleanVal ~= "" then
                    for part in string.gmatch(cleanVal, "([^|]+)") do
                        table.insert(list, part)
                    end
                end
                parsed[key] = list
            elseif op == "{" then
                local okJ, dec = pcall(function() return HttpService:JSONDecode(val) end)
                if not okJ then
                    okJ, dec = pcall(function() return HttpService:JSONDecode("{" .. val) end)
                end
                parsed[key] = okJ and dec or val
            end
        end
    end
    return parsed, nil
end

local function applyXTConfig(parsed)
    if type(parsed) ~= "table" then return 0, 0 end
    if not (S.catalog and S.summerCatalog and S.miscCatalog and S.eventsCatalog and S.extrasCatalog) then
        pcall(refreshCatalog)
    end

    local function toNum(v)
        if type(v) == "number" then return v end
        return tonumber(tostring(v or ""):match("%-?%d+%.?%d*"))
    end
    local function toInt(v, minV, maxV)
        local n = toNum(v)
        if not n then return nil end
        n = math.floor(n + 0.5)
        if minV and n < minV then n = minV end
        if maxV and n > maxV then n = maxV end
        return n
    end
    local function trim(s)
        return (tostring(s or ""):match("^%s*(.-)%s*$") or "")
    end
    local function normKey(s)
        return trim(s):gsub("^%[%*%]%s*", ""):lower()
    end
    local function resolveCatalogId(catalogList, rawVal)
        local needle = normKey(rawVal)
        if needle == "" then return nil end
        for _, it in ipairs(catalogList or {}) do
            local id = tostring(type(it) == "table" and (it.id or it.value or it.name) or it)
            local name = tostring(type(it) == "table" and (it.name or it.label or it.id) or it)
            if id:lower() == needle or normKey(name) == needle then
                return id
            end
        end
        return trim(rawVal)
    end
    local function resolveSet(rawList, catalogList, normalizeItemFn)
        local set = {}
        if type(rawList) == "table" then
            for k, v in pairs(rawList) do
                local val = type(k) == "number" and v or (v == true and k or nil)
                if val ~= nil then
                    if normalizeItemFn then val = normalizeItemFn(val) end
                    local resolved = catalogList and resolveCatalogId(catalogList, val) or trim(val)
                    if resolved and resolved ~= "" then set[resolved] = true end
                end
            end
        elseif type(rawList) == "string" and rawList ~= "" then
            local val = normalizeItemFn and normalizeItemFn(rawList) or rawList
            local resolved = catalogList and resolveCatalogId(catalogList, val) or trim(val)
            if resolved and resolved ~= "" then set[resolved] = true end
        end
        return set
    end
    local function normCardAvoid(rawName)
        local s = trim(rawName)
        local low = s:lower()
        if low == "enemy flying chance" or low == "flyers soaring" then return "Flying Chance" end
        if low == "burst enemy speed" then return "Burst Speed" end
        return s
    end
    local function normCharmId(rawVal)
        local low = normKey(rawVal)
        if low:find("charm iv") or low:find("charm 4") or low:find("_t4") or low == "summer_charm_4" then return "summer_charm_4" end
        if low:find("charm iii") or low:find("charm 3") or low:find("_t3") or low == "summer_charm_3" then return "summer_charm_3" end
        if low:find("charm ii") or low:find("charm 2") or low:find("_t2") or low == "summer_charm_2" then return "summer_charm_2" end
        if low:find("charm i") or low:find("charm 1") or low:find("_t1") or low == "summer_charm_1" then return "summer_charm_1" end
        return trim(rawVal)
    end
    local function normMistyStage(rawVal)
        local low = normKey(rawVal)
        if low == "day stage" or low == "day" then return "swordsmith_day" end
        if low == "night stage" or low == "night" then return "swordsmith_night" end
        if low == "blood moon stage" or low == "blood moon" then return "swordsmith_blood_moon" end
        return trim(rawVal)
    end
    local function normLeaveWhen(rawVal, allowOff)
        local low = normKey(rawVal)
        if allowOff and low == "off" then return "Off" end
        if low == "leave now" then return "Leave Now" end
        if low == "leave after match" or low == "after match" then return "After Match" end
        return allowOff and "Off" or "Stay"
    end
    local function normBanner(rawVal)
        local low = normKey(rawVal)
        if low == "featured" or low == "eventclover" or low == "event clover" or low == "special" then return "EventClover" end
        if low == "misty village" or low == "mistyvillage" then return "MistyVillage" end
        if low == "summer" or low == "summer2026" or low == "summer 2026" then return "Summer2026" end
        return "Legacy"
    end
    local function pickWorldId(catalogList, rawWorld)
        local resolved = resolveCatalogId(catalogList, rawWorld)
        return resolved and resolved ~= "" and resolved or nil
    end

    -- Reset all XT-mapped settings to XT Hub factory defaults (XT omits keys matching base default)
    local scDef = makeDefaultSummerCfg()
    local exDef = makeDefaultExtrasCfg()

    placeCfg.AutoPlace = false
    placeCfg.TargetPathPos = 0.20
    placeCfg.AreaRadius = 18
    placeCfg.HybridPreferHill = false
    placeCfg.PlaceAnywhere = false
    placeCfg.AntiPunishments = false
    placeCfg.StickToPlayers = false
    placeCfg.AttackLeakedEnemies = false
    placeCfg.LeakAheadPct = 0.15
    placeCfg.LeakAttackers = {}
    placeCfg.AutoUpgrade = false
    placeCfg.UseUpgradeOrder = true
    placeCfg.UpgradeFarmsFirst = false
    placeCfg.SmartFarmUpgrade = false
    placeCfg.AutoUseAbilities = false
    placeCfg.ShowNextPlacement = true
    placeCfg.ShowPlaceArea = false
    placeCfg.AutoStart = false
    placeCfg.AutoSkip = false
    placeCfg.AutoCommander = false
    placeCfg.AutoWindsong = false
    placeCfg.AutoElfy = false
    placeCfg.AutoSellFarmsAtWave = false
    placeCfg.SellFarmsWave = 100
    placeCfg.AutoSellAllAtWave = false
    placeCfg.SellAllWave = 100
    placeCfg.LanePaths = {}
    placeCfg.SlotLane = {}
    placeCfg.SlotEnabled = { true, true, true, true, true, true }
    placeCfg.SlotOrder = { 1, 2, 3, 4, 5, 6 }
    placeCfg.SlotUpgradeOrder = { 1, 2, 3, 4, 5, 6 }
    placeCfg.SlotLimit = { 6, 6, 6, 6, 6, 6 }
    placeCfg.SlotTargetPath = {}
    placeCfg.SlotTarget = {}
    placeCfg.SlotMaxUpgrade = {}

    mainCfg.ModeKind = "Story"
    mainCfg.WorldId = "namek"
    mainCfg.Act = 1
    mainCfg.LevelId = ""
    mainCfg.Difficulty = "Normal"
    mainCfg.FriendsOnly = false
    mainCfg.FindMatch = false
    mainCfg.JoinLastAct = false
    mainCfg.WorldSkip = false
    mainCfg.MansionRoom = 1
    mainCfg.MansionDifficulty = "Hard"
    mainCfg.JoinLastRoom = false
    mainCfg.AutoJoin = false
    mainCfg.AutoDailyChallenge = false
    mainCfg.DailyJoinMode = "Global"
    mainCfg.AutoChallenge = false
    mainCfg.ChallengeJoinMode = "Global"
    mainCfg.ChallengeOncePerReset = true
    mainCfg.ModeAutoJoin = {}
    mainCfg.ModeTargets = {}
    mainCfg.PortalHighFirst = true
    mainCfg.PortalMinTier = 0
    mainCfg.PortalMaxTier = 0
    mainCfg.PortalItemFilter = ""
    mainCfg.AutoJoinOtherPortals = false
    mainCfg.JoinHighestFirst = true
    mainCfg.JoinMinTier = 0
    mainCfg.JoinMaxTier = 0
    mainCfg.AutoDeletePortals = false
    mainCfg.PortalDeleteMaxTier = 0
    mainCfg.PortalDeleteFilter = ""
    mainCfg.AutoClaimClearRewards = false
    mainCfg.VoteLoseAtWave = false
    mainCfg.VoteLoseWave = 30
    mainCfg.AutoLeaveAtWave = false
    mainCfg.LeaveWave = 100
    mainCfg.AutoReplay = false
    mainCfg.AutoNextStory = false
    mainCfg.AutoNextRoom = false
    mainCfg.AutoNextPortal = false
    mainCfg.AutoLeave = false

    metaCfg.AutoLoadTeleport = true
    metaCfg.UiScale = 100
    metaCfg.AutoHideMenu = false

    summerCfg.JoinWith = "Find Match"
    summerCfg.AutoJoinSummerHunt = false
    summerCfg.SkipMaps = {}
    summerCfg.SkipWeather = {}
    summerCfg.WeatherWanted = {}
    summerCfg.WhenItComes = "Off"
    summerCfg.AutoClaimMapBoard = false
    summerCfg.AutoEventQuests = false
    summerCfg.LeaveIfLowLevelPlayer = false
    summerCfg.LowLevelUnder = 10
    summerCfg.LeaveWhenFound = 1
    summerCfg.LeaveIfFewPlayers = false
    summerCfg.LeaveUnder = 5
    summerCfg.MerchantItems = {}
    summerCfg.KeepSummerPearls = 0
    summerCfg.KeepGems = 0
    summerCfg.AutoBuyTravelingMerchant = false
    summerCfg.AutoPickCards = false
    summerCfg.PickMode = "Smart"
    summerCfg.SmartLevel = "Balanced"
    summerCfg.BestForEventCurrency = false
    summerCfg.TakePriority = scDef.TakePriority
    summerCfg.AvoidPriority = scDef.AvoidPriority
    summerCfg.TakeLimits = {}
    summerCfg.AvoidLimits = {}
    summerCfg.DeleteCharms = {}
    summerCfg.AutoDeleteCharms = false
    summerCfg.KeepDamagePct = 0
    summerCfg.KeepRewardsPct = 0
    summerCfg.KeepSecretPct = 0
    summerCfg.KeepFinalWaveX = 0

    eventsCfg.MistyJoinWith = "Find Match"
    eventsCfg.MistyStages = {}
    eventsCfg.AutoJoinMistyVillage = false
    eventsCfg.AutoMistyQuests = false
    eventsCfg.AutoJoinEventTower = false
    eventsCfg.AutoNextEventFloor = false
    eventsCfg.NightComes = "Stay"
    eventsCfg.BloodMoonComes = "Stay"
    eventsCfg.AutoBuyDefenses = false
    eventsCfg.AutoPlaceDefenses = false
    eventsCfg.AutoRepairDefenses = false
    eventsCfg.AutoPutScarletOre = false
    eventsCfg.AutoCollectSwords = false
    eventsCfg.AutoUpgradeForge = false
    eventsCfg.AutoUpgradeSwordsmith = false
    eventsCfg.AutoDungeon = false
    eventsCfg.RoomScoreGold = 64
    eventsCfg.RoomScoreWood = 4
    eventsCfg.RoomScoreMoney = 2
    eventsCfg.RoomScoreShop = 1
    eventsCfg.AvoidCurseRooms = true
    eventsCfg.CursesToAvoid = {}
    eventsCfg.AvoidMapRooms = true
    eventsCfg.MapsToAvoid = {}
    eventsCfg.StopAfterLosses = 0
    eventsCfg.AutoLeaveDungeon = false
    eventsCfg.AutoOpenChests = true
    eventsCfg.OpenChestsAt = {}
    eventsCfg.AutoBuyDungeonItems = false
    eventsCfg.DungeonItemsToBuy = {}
    eventsCfg.AcceptShrineOffers = false
    eventsCfg.AutoFarmKeys = false
    eventsCfg.AutoCursedWomb = false
    eventsCfg.KeysBeforeCursedWomb = 1

    extrasCfg.AutoRelics = false
    extrasCfg.RelicsToCraft = {}
    extrasCfg.CraftUntilHave = 1
    extrasCfg.AutoEvolve = false
    extrasCfg.UnitsToEvolve = {}
    extrasCfg.AutoWorthiness = false
    extrasCfg.UnitsToReroll = {}
    extrasCfg.RerollMode = "Reroll All"
    extrasCfg.DmgGoal = "SSS"
    extrasCfg.SpaGoal = "SSS"
    extrasCfg.RangeGoal = "SSS"
    extrasCfg.JoinPriority = exDef.JoinPriority
    extrasCfg.BackToLobbyOnDailyReset = false
    extrasCfg.AutoTeamSwap = false
    extrasCfg.TeamByMode = {}
    extrasCfg.PlayMacro = false
    extrasCfg.WorksOnAnyMap = false
    extrasCfg.AutoEquipMacroUnits = false
    extrasCfg.StepDelayMs = 300

    miscCfg.AutoTakeMissions = false
    miscCfg.AutoTakeNpcDaily = false
    miscCfg.AutoClaimQuests = false
    miscCfg.AutoClaimBattlepass = false
    miscCfg.AutoClaimDailyReward = false
    miscCfg.AutoClaimLevelRewards = false
    miscCfg.AutoRedeemAllCodes = false
    miscCfg.GoldShopItems = {}
    miscCfg.KeepGold = 0
    miscCfg.AutoBuyGoldShop = false
    miscCfg.AutoSummon = false
    miscCfg.SummonBanner = "EventClover"
    miscCfg.SummonPer = "x1"
    miscCfg.UseTicketsFirst = false
    miscCfg.StopOnMythic = false
    miscCfg.UnitsWanted = {}
    miscCfg.OnlyWithPityGems = true
    miscCfg.AutoSellUnits = false
    miscCfg.AutoSellRarities = {}
    miscCfg.KeepShiny = true
    miscCfg.AutoSellSkins = false
    miscCfg.AutoSellSkinRarities = { Common = true, Rare = true, Epic = true }
    miscCfg.KeepOneSkin = true
    miscCfg.AntiAFK = true
    miscCfg.AutoReconnect = false
    miscCfg.LowGraphics = false
    miscCfg.HideOtherPlayers = false
    miscCfg.HideUnitsEffects = false
    miscCfg.DeleteMap = false
    miscCfg.BlackScreen = false
    miscCfg.FpsCap = 0

    local BOOL_MAP = {
        auto_place = { placeCfg, "AutoPlace" },
        auto_upgrade = { placeCfg, "AutoUpgrade" },
        upgrade_farm_first = { placeCfg, "UpgradeFarmsFirst" },
        upgrade_farm_saving = { placeCfg, "SmartFarmUpgrade" },
        place_anywhere = { placeCfg, "PlaceAnywhere" },
        auto_walk = { placeCfg, "AntiPunishments" },
        stick_players = { placeCfg, "StickToPlayers" },
        anti_leak = { placeCfg, "AttackLeakedEnemies" },
        auto_abilities = { placeCfg, "AutoUseAbilities" },
        ghost_place = { placeCfg, "ShowNextPlacement" },
        show_place_area = { placeCfg, "ShowPlaceArea" },
        hybrid_hill = { placeCfg, "HybridPreferHill" },
        buff_erwin = { placeCfg, "AutoCommander" },
        buff_wenda = { placeCfg, "AutoWindsong" },
        buff_elfy = { placeCfg, "AutoElfy" },
        buff_rebuff = { placeCfg, "AutoBuffRebuff" },
        griffin_on = { placeCfg, "AutoGriffith" },
        adapt_on = { placeCfg, "AutoAdapt" },
        ap_auto_equip = { placeCfg, "AutoEquipPresetUnits" },
        match_start = { placeCfg, "AutoStart" },
        match_skip = { placeCfg, "AutoSkip" },
        sell_farm_wave = { placeCfg, "AutoSellFarmsAtWave" },
        sell_wave = { placeCfg, "AutoSellAllAtWave" },

        friends_only = { mainCfg, "FriendsOnly" },
        join_last_act = { mainCfg, "JoinLastAct" },
        world_skip = { mainCfg, "WorldSkip" },
        join_last_room = { mainCfg, "JoinLastRoom" },
        join_portal = { mainCfg, "AutoJoinOtherPortals" },
        auto_portal_delete = { mainCfg, "AutoDeletePortals" },
        auto_raid_daily = { mainCfg, "AutoDailyRaid" },
        artifact_claim = { mainCfg, "AutoClaimClearRewards" },
        artifact_stop = { mainCfg, "ArtifactStopOnGrade" },
        auto_artifact_delete = { mainCfg, "AutoDeleteArtifacts" },
        vote_lose_wave = { mainCfg, "VoteLoseAtWave" },
        leave_wave = { mainCfg, "AutoLeaveAtWave" },
        match_replay = { mainCfg, "AutoReplay" },
        match_next_story = { mainCfg, "AutoNextStory" },
        match_next_room = { mainCfg, "AutoNextRoom" },
        match_next_portal = { mainCfg, "AutoNextPortal" },
        match_leave = { mainCfg, "AutoLeave" },

        auto_load = { metaCfg, "AutoLoadTeleport" },
        auto_hide_menu = { metaCfg, "AutoHideMenu" },

        auto_summer = { summerCfg, "AutoJoinSummerHunt" },
        summer_board = { summerCfg, "AutoClaimMapBoard" },
        event_quests = { summerCfg, "AutoEventQuests" },
        event_low_leave = { summerCfg, "LeaveIfLowLevelPlayer" },
        event_few_leave = { summerCfg, "LeaveIfFewPlayers" },
        auto_merchant = { summerCfg, "AutoBuyTravelingMerchant" },
        event_cards = { summerCfg, "AutoPickCards" },
        event_card_cash = { summerCfg, "BestForEventCurrency" },
        auto_charm_delete = { summerCfg, "AutoDeleteCharms" },

        auto_stadium = { eventsCfg, "AutoStadium" },
        stadium_next = { eventsCfg, "AutoStadiumNextFloor" },
        stadium_retry = { eventsCfg, "AutoStadiumRetry" },
        stadium_chal = { eventsCfg, "AutoStadiumChallenges" },
        arena_heal = { eventsCfg, "AutoStadiumHeal" },
        arena_boost = { eventsCfg, "AutoStadiumUseBuckets" },
        arena_def = { eventsCfg, "AutoStadiumDefenses" },
        arena_repair = { eventsCfg, "AutoStadiumWalls" },
        arena_charm = { eventsCfg, "AutoStadiumAutoEquipCharms" },
        arena_charm_use = { eventsCfg, "AutoStadiumCharms" },
        auto_arena_charm_delete = { eventsCfg, "AutoStadiumDeleteCharms" },
        arena_shop = { eventsCfg, "AutoStadiumShop" },
        arena_survival_claim = { eventsCfg, "AutoStadiumSurvivalRewards" },
        arena_move = { eventsCfg, "AutoStadiumMoveUnits" },
        arena_portal_craft = { eventsCfg, "AutoStadiumCraftPortal" },
        arena_portal_boss = { eventsCfg, "AutoStadiumBossPortal" },
        arena_portal_secret = { eventsCfg, "AutoStadiumSecretPortal" },
        phantom_buy = { eventsCfg, "AutoStadiumBuyPhantomStar" },
        vshop_buy = { eventsCfg, "AutoBuyVillageShop" },
        auto_misty = { eventsCfg, "AutoJoinMistyVillage" },
        auto_etower = { eventsCfg, "AutoJoinEventTower" },
        etower_next = { eventsCfg, "AutoNextEventFloor" },
        def_place = { eventsCfg, "AutoPlaceDefenses" },
        def_repair = { eventsCfg, "AutoRepairDefenses" },
        smith_put = { eventsCfg, "AutoPutScarletOre" },
        smith_sell = { eventsCfg, "AutoCollectSwords" },
        smith_up_forge = { eventsCfg, "AutoUpgradeForge" },
        smith_up_sword = { eventsCfg, "AutoUpgradeSwordsmith" },
        auto_dungeon = { eventsCfg, "AutoDungeon" },
        dungeon_avoid_curse = { eventsCfg, "AvoidCurseRooms" },
        dungeon_avoid_map = { eventsCfg, "AvoidMapRooms" },
        dungeon_auto_leave = { eventsCfg, "AutoLeaveDungeon" },
        dungeon_open_chests = { eventsCfg, "AutoOpenChests" },
        dungeon_buy = { eventsCfg, "AutoBuyDungeonItems" },
        dungeon_shrine = { eventsCfg, "AcceptShrineOffers" },
        womb_farm = { eventsCfg, "AutoFarmKeys" },
        womb_use = { eventsCfg, "AutoCursedWomb" },

        auto_dquest = { extrasCfg, "AutoDailyQuests" },
        dquest_claim = { extrasCfg, "DQ_ClaimDone" },
        dquest_story = { extrasCfg, "DQ_PlayStory" },
        dquest_chal = { extrasCfg, "DQ_PlayChallenge" },
        dquest_wave = { extrasCfg, "DQ_PlayWave" },
        dquest_summon = { extrasCfg, "DQ_PlaySummon" },
        dquest_multi_on = { extrasCfg, "DQ_PlayMultiplayer" },
        dquest_kills_on = { extrasCfg, "DQ_PlayKills" },
        auto_reroll = { extrasCfg, "AutoFarmRerolls" },
        reroll_treasure = { extrasCfg, "FarmRerollsSacredTreasure" },
        auto_relics = { extrasCfg, "AutoRelics" },
        auto_evolve = { extrasCfg, "AutoEvolve" },
        auto_worthiness = { extrasCfg, "AutoWorthiness" },
        prio_newday = { extrasCfg, "BackToLobbyOnDailyReset" },
        team_swap = { extrasCfg, "AutoTeamSwap" },
        macro_play = { extrasCfg, "PlayMacro" },
        macro_any_map = { extrasCfg, "WorksOnAnyMap" },
        macro_auto_equip = { extrasCfg, "AutoEquipMacroUnits" },

        quest_missions = { miscCfg, "AutoTakeMissions" },
        quest_npc = { miscCfg, "AutoTakeNpcDaily" },
        quest_claim = { miscCfg, "AutoClaimQuests" },
        quest_battlepass = { miscCfg, "AutoClaimBattlepass" },
        quest_daily = { miscCfg, "AutoClaimDailyReward" },
        quest_level = { miscCfg, "AutoClaimLevelRewards" },
        quest_holiday = { miscCfg, "AutoClaimHolidayCalendar" },
        auto_gamble_shop = { miscCfg, "AutoBuyGamblerShop" },
        auto_open_capsules = { miscCfg, "AutoOpenCapsules" },
        summon_front_mode = { miscCfg, "SummonFrontMode" },
        auto_redeem_codes = { miscCfg, "AutoRedeemAllCodes" },
        auto_gold_shop = { miscCfg, "AutoBuyGoldShop" },
        auto_summon = { miscCfg, "AutoSummon" },
        summon_tickets = { miscCfg, "UseTicketsFirst" },
        summon_stop_mythic = { miscCfg, "StopOnMythic" },
        summon_pity = { miscCfg, "OnlyWithPityGems" },
        auto_sell = { miscCfg, "AutoSellUnits" },
        sell_keep_shiny = { miscCfg, "KeepShiny" },
        anti_afk = { miscCfg, "AntiAFK" },
        auto_rejoin = { miscCfg, "AutoReconnect" },
        low_graphics = { miscCfg, "LowGraphics" },
        hide_players = { miscCfg, "HideOtherPlayers" },
        hide_units_fx = { miscCfg, "HideUnitsEffects" },
        hide_map = { miscCfg, "DeleteMap" },
        black_screen = { miscCfg, "BlackScreen" },

        webhook_match_end = { webhookCfg, "Enabled" },
        webhook_dungeon_chests = { webhookCfg, "SendOnDungeonChest" },
        webhook_dquest = { webhookCfg, "SendOnDailyQuestsComplete" },
        webhook_ping_secret = { webhookCfg, "PingOnRareDrop" },
    }

    local NUM_MAP = {
        place_path = { placeCfg, "TargetPathPos", 0, 1, 0.01, false },
        place_area_r = { placeCfg, "AreaRadius", 10, 30, 1, true },
        anti_leak_ahead = { placeCfg, "LeakAheadPct", 0, 0.30, 0.01, false },
        sell_farm_wave_at = { placeCfg, "SellFarmsWave", 1, 100, 1, true },
        sell_wave_at = { placeCfg, "SellAllWave", 1, 100, 1, true },
        mansion_room = { mainCfg, "MansionRoom", 1, 200, 1, true },
        portal_min_tier = { mainCfg, "PortalMinTier", 0, 25, 1, true },
        portal_max_tier = { mainCfg, "PortalMaxTier", 0, 25, 1, true },
        join_min_tier = { mainCfg, "JoinMinTier", 0, 25, 1, true },
        join_max_tier = { mainCfg, "JoinMaxTier", 0, 25, 1, true },
        portal_delete_tier = { mainCfg, "PortalDeleteMaxTier", 0, 25, 1, true },
        vote_lose_wave_at = { mainCfg, "VoteLoseWave", 1, 100, 1, true },
        leave_wave_at = { mainCfg, "LeaveWave", 1, 100, 1, true },
        ui_scale = { metaCfg, "UiScale", 50, 150, 1, true },
        event_low_level = { summerCfg, "LowLevelUnder", 1, 500, 1, true },
        event_low_count = { summerCfg, "LeaveWhenFound", 1, 5, 1, true },
        event_few_min = { summerCfg, "LeaveUnder", 2, 6, 1, true },
        merchant_keep = { summerCfg, "KeepSummerPearls", 0, 1e9, 1, true },
        merchant_keep_gems = { summerCfg, "KeepGems", 0, 1e9, 1, true },
        charm_keep_dmg = { summerCfg, "KeepDamagePct", 0, 100, 1, false },
        charm_keep_reward = { summerCfg, "KeepRewardsPct", 0, 100, 1, false },
        charm_keep_secret = { summerCfg, "KeepSecretPct", 0, 100, 1, false },
        charm_keep_final = { summerCfg, "KeepFinalWaveX", 0, 100, 1, false },
        dungeon_worth_gold = { eventsCfg, "RoomScoreGold", -500, 500, 1, true },
        dungeon_worth_wood = { eventsCfg, "RoomScoreWood", -500, 500, 1, true },
        dungeon_worth_money = { eventsCfg, "RoomScoreMoney", -500, 500, 1, true },
        dungeon_worth_shop = { eventsCfg, "RoomScoreShop", -500, 500, 1, true },
        dungeon_leave_losses = { eventsCfg, "StopAfterLosses", 0, 100, 1, true },
        womb_keys = { eventsCfg, "KeysBeforeCursedWomb", 1, 100, 1, true },
        dungeon_worth_shrine = { eventsCfg, "RoomScoreShrine", -500, 500, 1, true },
        arena_charm_crowd = { eventsCfg, "StadiumCharmMinEnemies", 1, 50, 1, true },
        arena_move_min = { eventsCfg, "StadiumMoveMinEnemies", 1, 50, 1, true },
        arena_repair_pct = { eventsCfg, "StadiumWallRepairBelowPct", 10, 95, 1, true },
        next_portal_min_tier = { mainCfg, "NextPortalMinTier", 0, 20, 1, true },
        next_portal_max_tier = { mainCfg, "NextPortalMaxTier", 0, 20, 1, true },
        griffin_wave = { placeCfg, "GriffithWave", 1, 100, 1, true },
        prio_fail_losses = { extrasCfg, "PrioFailLosses", 0, 50, 1, true },
        gamble_keep = { miscCfg, "KeepSacredTreasures", 0, 1e6, 1, true },
        relic_want = { extrasCfg, "CraftUntilHave", 1, 99, 1, true },
        macro_delay = { extrasCfg, "StepDelayMs", 50, 5000, 1, true },
        gold_keep = { miscCfg, "KeepGold", 0, 1e9, 1, true },
        fps_cap = { miscCfg, "FpsCap", 0, 240, 1, true },
    }

    local TEAM_KEY_TO_MODE = {
        team_story = "Story",
        team_legend = "Legend Stages",
        team_raid = "Raid",
        team_challenge = "Challenge",
        team_summer = "Summer Hunt",
        team_dungeon = "Dungeon",
        team_misty = "Misty Village",
        team_mansion = "Infinity Mansion",
        team_daily = "Daily Challenge",
        team_portal = "Portals",
        team_artifact = "Artifact Stage",
        team_etower = "Event Tower",
        team_stadium = "Heaven's Stadium",
    }

    local PRIO_SLUG_MAP = {
        reroll = "Farm Reroll",
        daily = "Daily Challenge",
        dquest = "Daily Quests",
        challenge = "Challenge",
        stadium = "Heaven's Stadium",
        summer = "Summer Hunt",
        dungeon = "Dungeon",
        misty = "Misty Village",
        etower = "Event Tower",
        raid = "Raid",
        artifact = "Artifact Stage",
        legend = "Legend Stages",
        portal = "Portals",
        mansion = "Infinity Mansion",
        relic = "Relics",
        evolve = "Evolve",
        worth = "Worthiness",
        womb = "Cursed Womb",
        story = "Story",
    }

    local MODE_FLAG_MAP = {
        auto_daily_challenge = "DailyChallenge",
        auto_challenge = "Challenge",
        auto_raid = "Raid",
        auto_artifact = "Artifact",
        auto_legend = "Legend",
        auto_portal = "Portal",
        auto_mansion = "Mansion",
        auto_join = "Story",
    }

    local modeEnabledFlags = {}
    local rawTakeSelected, rawTakeOrder = nil, nil
    local rawAvoidSelected, rawAvoidOrder = nil, nil
    local applied, skipped = 0, 0

    local function processMap(tbl)
        local sc = S.summerCatalog
        local mc = S.miscCatalog
        local evc = S.eventsCatalog
        local exc = S.extrasCatalog
        local st = S.catalog
        local unitOpts = (mc and mc.WantedUnits) or (exc and exc.EvolvableUnits)

        for k, v in pairs(tbl) do
            local matched = false
            local bSpec = BOOL_MAP[k]
            local nSpec = NUM_MAP[k]

            if bSpec and type(v) == "boolean" then
                bSpec[1][bSpec[2]] = v
                matched = true
            elseif nSpec then
                local num = toNum(v)
                if num then
                    local scaled = num * nSpec[5]
                    if nSpec[6] then scaled = math.floor(scaled + 0.5) end
                    nSpec[1][nSpec[2]] = math.clamp(scaled, nSpec[3], nSpec[4])
                    matched = true
                end
            elseif MODE_FLAG_MAP[k] and type(v) == "boolean" then
                modeEnabledFlags[MODE_FLAG_MAP[k]] = v
                matched = true
            elseif k == "summon_pool" then
                -- XT Hub exports its full 72-unit default banner pool cache under `summon_pool`; do not dump into UnitsWanted
                matched = true
            elseif k == "summon_want" or k == "summon_wanted" or k == "summon_units" or k == "summon_targets" then
                miscCfg.UnitsWanted = resolveSet(v, unitOpts)
                matched = true
            elseif k == "summon_banner" and type(v) == "string" then
                miscCfg.SummonBanner = normBanner(v)
                matched = true
            elseif k == "summon_amount" and type(v) == "string" then
                miscCfg.SummonPer = (v:lower() == "x10" or v == "10") and "x10" or "x1"
                matched = true
            elseif k == "gold_buy_items" then
                miscCfg.GoldShopItems = resolveSet(v, mc and mc.GoldShopItems)
                matched = true
            elseif k == "sell_rarities" then
                miscCfg.AutoSellRarities = resolveSet(v, { "Common", "Rare", "Epic", "Legendary" })
                matched = true
            elseif k == "summer_join" and type(v) == "string" then
                summerCfg.JoinWith = (v == "Own Room") and "Own Room" or "Find Match"
                matched = true
            elseif k == "summer_skip_maps" then
                summerCfg.SkipMaps = resolveSet(v, sc and sc.Maps, function(m)
                    local resolved = sc and sc.Maps and resolveCatalogId(sc.Maps, m)
                    if resolved and sc and sc.Maps then
                        for _, entry in ipairs(sc.Maps) do
                            if entry.id == resolved or entry.name:lower() == tostring(m):lower() then return entry.name end
                        end
                    end
                    return trim(m)
                end)
                matched = true
            elseif k == "summer_skip_weather" or k == "summer_weather_skip" then
                summerCfg.SkipWeather = resolveSet(v)
                matched = true
            elseif k == "summer_weather_want" then
                summerCfg.WeatherWanted = resolveSet(v)
                matched = true
            elseif k == "summer_starfall" and type(v) == "string" then
                summerCfg.WhenItComes = normLeaveWhen(v, true)
                matched = true
            elseif k == "event_card_mode" and type(v) == "string" then
                summerCfg.PickMode = (v == "Manual") and "Manual" or "Smart"
                matched = true
            elseif k == "event_card_smart_level" and type(v) == "string" then
                local low = v:lower()
                if low == "safest" then
                    summerCfg.SmartLevel = "Safest"
                elseif low == "safe" then
                    summerCfg.SmartLevel = "Safe"
                elseif low == "risky" then
                    summerCfg.SmartLevel = "Risky"
                elseif low == "riskiest" then
                    summerCfg.SmartLevel = "Riskiest"
                else
                    summerCfg.SmartLevel = "Balanced"
                end
                matched = true
            elseif k == "event_card_take" and type(v) == "table" then
                rawTakeSelected = v
                matched = true
            elseif k == "event_card_take_order" and type(v) == "table" then
                rawTakeOrder = v
                matched = true
            elseif k == "event_card_avoid" and type(v) == "table" then
                rawAvoidSelected = v
                matched = true
            elseif k == "event_card_avoid_order" and type(v) == "table" then
                rawAvoidOrder = v
                matched = true
            elseif k == "event_card_limits" and type(v) == "table" then
                local lim = {}
                for effName, limVal in pairs(v) do
                    local n = toNum(limVal)
                    if n and n > 0 then lim[trim(effName)] = n end
                end
                summerCfg.TakeLimits = lim
                matched = true
            elseif k == "event_card_avoid_limits" and type(v) == "table" then
                local lim = {}
                for effName, limVal in pairs(v) do
                    local n = toNum(limVal)
                    if n and n > 0 then lim[normCardAvoid(effName)] = n end
                end
                summerCfg.AvoidLimits = lim
                matched = true
            elseif k == "merchant_buy_items" then
                summerCfg.MerchantItems = resolveSet(v, sc and sc.MerchantItems)
                matched = true
            elseif k == "charm_delete" then
                summerCfg.DeleteCharms = resolveSet(v, sc and sc.Charms, normCharmId)
                matched = true
            elseif k == "misty_join" and type(v) == "string" then
                eventsCfg.MistyJoinWith = (v == "Own Room") and "Own Room" or "Find Match"
                matched = true
            elseif k == "misty_stages" then
                eventsCfg.MistyStages = resolveSet(v, evc and evc.MistyStages, normMistyStage)
                matched = true
            elseif k == "misty_switch_night" and type(v) == "string" then
                eventsCfg.NightComes = normLeaveWhen(v, false)
                matched = true
            elseif k == "misty_switch_blood" and type(v) == "string" then
                eventsCfg.BloodMoonComes = normLeaveWhen(v, false)
                matched = true
            elseif k == "dungeon_avoid_curses" then
                eventsCfg.CursesToAvoid = resolveSet(v, evc and evc.Curses)
                matched = true
            elseif k == "dungeon_avoid_maps" then
                eventsCfg.MapsToAvoid = resolveSet(v, evc and evc.DungeonMaps)
                matched = true
            elseif k == "dungeon_open_at" then
                eventsCfg.OpenChestsAt = resolveSet(v, nil, function(rm)
                    local n = toNum(rm)
                    return n and ("Room " .. tostring(math.floor(n))) or trim(rm)
                end)
                matched = true
            elseif k == "dungeon_buy_items" then
                eventsCfg.DungeonItemsToBuy = resolveSet(v, evc and evc.DungeonItems)
                matched = true
            elseif k == "dungeon_all_avoided" and type(v) == "string" then
                local low = v:lower()
                eventsCfg.DungeonAllAvoided = low:find("leave") and "Pause And Leave" or (low:find("pause") and "Pause" or "Pick Least Bad")
                matched = true
            elseif k == "dungeon_shrine_curses" then
                eventsCfg.ShrineCursesToAccept = resolveSet(v, evc and evc.Curses)
                matched = true
            elseif k == "dungeon_shrine_want" then
                eventsCfg.ShrineRewardsToAccept = resolveSet(v)
                matched = true
            elseif k == "stadium_mode" and type(v) == "string" then
                local low = v:lower()
                eventsCfg.StadiumMode = low:find("train") and "Training"
                    or (low:find("surv") and "Survival")
                    or (low:find("fight") and "Fight")
                    or (low:find("climb") and "Climb")
                    or "Smart"
                matched = true
            elseif k == "stadium_surv_join" and type(v) == "string" then
                local low = v:lower()
                eventsCfg.StadiumSurvivalJoinMode = low:find("only") and "Join Open Only (Free)"
                    or (low:find("solo") and "Host Solo")
                    or (low:find("host") and "Join Open (Fallback Host)")
                    or "Join Open (Fallback Host)"
                matched = true
            elseif k == "arena_portal_order" and type(v) == "string" then
                eventsCfg.StadiumPortalOrder = trim(v)
                matched = true
            elseif k == "artifact_stop_grade" and type(v) == "string" then
                mainCfg.ArtifactStopGrade = trim(v)
                matched = true
            elseif k == "artifact_del_grade" and type(v) == "string" then
                mainCfg.ArtifactDeleteUnderGrade = trim(v)
                matched = true
            elseif k == "portal_lanes" then
                mainCfg.PortalLanes = resolveSet(v)
                matched = true
            elseif k == "next_portal_lanes" then
                mainCfg.NextPortalLanes = resolveSet(v)
                matched = true
            elseif k == "next_portal_order" and type(v) == "string" then
                mainCfg.NextPortalHighFirst = (v:lower() ~= "lowest tier")
                mainCfg.NextPortalUseCustom = true
                matched = true
            elseif k == "autoplay_mode" and type(v) == "string" then
                placeCfg.AutoPlayMode = v:lower():find("smart") and "Smart" or "Manual"
                matched = true
            elseif k == "smart_style" and type(v) == "string" then
                placeCfg.SmartPlayStyle = trim(v)
                matched = true
            elseif k == "smart_first" and type(v) == "string" then
                placeCfg.PlaceFirst = trim(v)
                matched = true
            elseif k == "griffin_start" and type(v) == "string" then
                placeCfg.GriffithStart = v:lower():find("wave") and "At Wave" or "All Units Placed"
                matched = true
            elseif k == "maho_mode" and type(v) == "string" then
                local up = trim(v):upper()
                placeCfg.MahoragaMode = (up == "BOSS" or up == "DEF" or up == "ATK") and up or "Off"
                if placeCfg.MahoragaMode ~= "Off" then placeCfg.AutoMahoraga = true end
                matched = true
            elseif k == "maho_boss_mode" and type(v) == "string" then
                local up = trim(v):upper()
                placeCfg.MahoragaBossMode = (up == "BOSS" or up == "DEF" or up == "ATK") and up or "Off"
                matched = true
            elseif k == "adapt_order" and type(v) == "table" then
                placeCfg.AdaptOrder = copyShallowDeep(v)
                matched = true
            elseif k == "capsule_open_items" then
                miscCfg.CapsuleOpenItems = resolveSet(v)
                matched = true
            elseif k == "gamble_buy_items" then
                miscCfg.GamblerShopItems = resolveSet(v)
                matched = true
            elseif k == "vshop_items" then
                eventsCfg.VillageShopItems = resolveSet(v)
                matched = true
            elseif k == "raid_daily_pick" then
                mainCfg.DailyRaidWorlds = resolveSet(v, st and st.RaidWorlds)
                matched = true
            elseif k == "prio_fail_modes" then
                extrasCfg.PrioFailModes = resolveSet(v)
                matched = true
            elseif k == "ui_theme" and type(v) == "string" then
                local low = v:lower()
                if low:find("cyan") or low:find("emerald") or low:find("ocean") or low:find("blue") then
                    metaCfg.Theme = "Cyan"
                elseif low:find("gold") or low:find("amber") or low:find("sun") then
                    metaCfg.Theme = "Gold"
                elseif low:find("mono") or low:find("white") or low:find("dark") then
                    metaCfg.Theme = "Mono"
                else
                    metaCfg.Theme = "Purple"
                end
                if type(UI.applyTheme) == "function" then pcall(UI.applyTheme, metaCfg.Theme) end
                matched = true
            elseif k == "relic_pick" then
                extrasCfg.RelicsToCraft = resolveSet(v, exc and exc.Relics)
                matched = true
            elseif k == "evolve_pick" then
                extrasCfg.UnitsToEvolve = resolveSet(v, exc and exc.EvolvableUnits)
                matched = true
            elseif k == "worth_pick" then
                extrasCfg.UnitsToReroll = resolveSet(v, unitOpts)
                matched = true
            elseif k == "worth_mode" and type(v) == "string" then
                extrasCfg.RerollMode = v:lower():find("all") and "Reroll All" or "Lock Target Stats"
                matched = true
            elseif k == "worth_goal_dmg" or k == "worth_goal_spa" or k == "worth_goal_range" then
                local grade = type(v) == "table" and v[1] or v
                if type(grade) == "string" and grade ~= "" then
                    local field = k == "worth_goal_dmg" and "DmgGoal" or (k == "worth_goal_spa" and "SpaGoal" or "RangeGoal")
                    extrasCfg[field] = trim(grade)
                    matched = true
                end
            elseif TEAM_KEY_TO_MODE[k] then
                local slotN = toInt(v, 1, 6)
                extrasCfg.TeamByMode[TEAM_KEY_TO_MODE[k]] = slotN
                matched = true
            elseif k == "mode_order" and type(v) == "table" then
                local out, seen = {}, {}
                for _, slug in ipairs(v) do
                    local mapped = PRIO_SLUG_MAP[tostring(slug):lower()]
                    if mapped and not seen[mapped] then
                        seen[mapped] = true
                        table.insert(out, mapped)
                    end
                end
                for _, defEntry in ipairs(exDef.JoinPriority) do
                    if not seen[defEntry] then
                        seen[defEntry] = true
                        table.insert(out, defEntry)
                    end
                end
                extrasCfg.JoinPriority = out
                matched = true
            elseif k == "anti_leak_units" then
                placeCfg.LeakAttackers = resolveSet(v, unitOpts, function(u) return trim(u):lower() end)
                matched = true
            elseif k == "portal_order" and type(v) == "string" then
                mainCfg.PortalHighFirst = (v:lower() ~= "lowest tier")
                matched = true
            elseif k == "join_order" and type(v) == "string" then
                mainCfg.JoinHighestFirst = (v:lower() ~= "lowest tier")
                matched = true
            elseif k == "portal_item" and type(v) == "string" then
                mainCfg.PortalItemFilter = trim(v)
                matched = true
            elseif k == "portal_delete" then
                if type(v) == "table" then
                    local first = v[1]
                    mainCfg.PortalDeleteFilter = first and trim(first) or ""
                else
                    mainCfg.PortalDeleteFilter = trim(v)
                end
                matched = true
            elseif k == "mansion_difficulty" and type(v) == "string" then
                mainCfg.MansionDifficulty = trim(v)
                matched = true
            elseif k == "story_difficulty" and type(v) == "string" then
                mainCfg.Difficulty = trim(v)
                matched = true
            elseif k == "slot_order" and type(v) == "table" then
                local seen = {}
                for rank, slotVal in ipairs(v) do
                    local s = toInt(slotVal, 1, 6)
                    if s and not seen[s] then
                        seen[s] = true
                        placeCfg.SlotOrder[s] = math.clamp(rank, 1, 6)
                    end
                end
                matched = true
            elseif k == "hybrid_ground" and type(v) == "boolean" then
                if v then placeCfg.HybridPreferHill = false end
                matched = true
            elseif k == "buff_wait_wendy_2" or k == "buff_wait2_wendy_2" or k == "buff_wait_erwin_2" or k == "buff_wait_leafa_evolved_2" then
                local n = toNum(v)
                if n then
                    placeCfg.BuffStaggerDelay = math.clamp(n, 0, 30)
                    matched = true
                end
            elseif type(k) == "string" and k:match("^slot_limit_%d$") then
                local s = tonumber(k:sub(-1))
                local n = toInt(v, 1, 6)
                if s and n then placeCfg.SlotLimit[s] = n; matched = true end
            elseif type(k) == "string" and k:match("^slot_ulimit_%d$") then
                local s = tonumber(k:sub(-1))
                local n = toInt(v, 0, 99)
                if s and n then placeCfg.SlotMaxUpgrade[s] = n > 0 and n or nil; matched = true end
            elseif type(k) == "string" and k:match("^slot_path_%d$") then
                local s = tonumber(k:sub(-1))
                local n = toNum(v)
                if s and n then placeCfg.SlotTargetPath[s] = n >= 0 and math.clamp(n / 100, 0, 1) or nil; matched = true end
            elseif type(k) == "string" and k:match("^slot_target_%d$") and type(v) == "string" then
                local s = tonumber(k:sub(-1))
                if s then
                    local t = trim(v)
                    placeCfg.SlotTarget[s] = (t == "" or t == "Default") and nil or t
                    matched = true
                end
            elseif type(k) == "string" and k:match("^lane_path_%d$") then
                local l = tonumber(k:sub(-1))
                local n = toNum(v)
                if l and n then placeCfg.LanePaths[l] = n >= 0 and math.clamp(n / 100, 0, 1) or nil; matched = true end
            elseif type(k) == "string" and k:match("^lane_slot_%d$") then
                local s = tonumber(k:sub(-1))
                local l = toInt(v, 0, 5)
                if s and l then placeCfg.SlotLane[s] = l >= 1 and l or nil; matched = true end
            elseif k == "ap_profiles" and type(v) == "table" then
                local idx = tonumber(tbl.ap_profile) or 1
                local entry = v[idx] or v[tostring(idx)]
                if type(entry) == "table" and type(entry.cfg) == "table" then
                    processMap(entry.cfg)
                end
                matched = true
            elseif k == "webhook_match_end" and type(v) == "boolean" then
                if v then webhookCfg.Enabled = true end
                matched = true
            elseif k == "webhook_ping_secret" and type(v) == "boolean" then
                if v then webhookCfg.PingOnRareDrop = true end
                matched = true
            elseif k == "match_daily" and type(v) == "string" then
                mainCfg.DailyJoinMode = (v == "Find Match") and "Find Match" or "Own Pod (Friends)"
                matched = true
            elseif k == "match_challenge" and type(v) == "string" then
                mainCfg.ChallengeJoinMode = (v == "Find Match") and "Find Match" or "Own Pod (Friends)"
                matched = true
            elseif k == "story_world" or k == "legend_stage" or k == "raid_world" or k == "artifact_stage"
                or k == "story_act" or k == "legend_act" or k == "raid_act"
                or k == "story_join" or k == "legend_join" or k == "raid_join" or k == "challenge_join" or k == "mansion_join" or k == "artifact_join"
                or k == "ap_profile" then
                matched = true
            end

            if matched then applied += 1 else skipped += 1 end
        end
    end

    processMap(parsed)

    local function resolveOrderedCards(selectedList, orderList, normFn)
        local function norm(x) return normFn and normFn(x) or trim(x) end
        if type(selectedList) == "table" and #selectedList > 0 then
            local selSet, selNorm = {}, {}
            for _, e in ipairs(selectedList) do
                local n = norm(e)
                if n ~= "" and not selSet[n] then
                    selSet[n] = true
                    table.insert(selNorm, n)
                end
            end
            if type(orderList) == "table" and #orderList > 0 then
                local out, added = {}, {}
                for _, e in ipairs(orderList) do
                    local n = norm(e)
                    if selSet[n] and not added[n] then
                        added[n] = true
                        table.insert(out, n)
                    end
                end
                for _, n in ipairs(selNorm) do
                    if not added[n] then
                        added[n] = true
                        table.insert(out, n)
                    end
                end
                return out
            end
            return selNorm
        elseif type(orderList) == "table" and #orderList > 0 then
            local out, added = {}, {}
            for _, e in ipairs(orderList) do
                local n = norm(e)
                if n ~= "" and not added[n] then
                    added[n] = true
                    table.insert(out, n)
                end
            end
            return out
        end
        return nil
    end
    local resolvedTake = resolveOrderedCards(rawTakeSelected, rawTakeOrder, nil)
    if resolvedTake and #resolvedTake > 0 then
        summerCfg.TakePriority = resolvedTake
    end
    local resolvedAvoid = resolveOrderedCards(rawAvoidSelected, rawAvoidOrder, normCardAvoid)
    if resolvedAvoid and #resolvedAvoid > 0 then
        summerCfg.AvoidPriority = resolvedAvoid
    end

    -- Save ALL enabled multi-mode flags & targets cleanly, choosing Stage target to display the primary Stage mode
    mainCfg.ModeAutoJoin = {}
    mainCfg.ModeTargets = {}
    for mk, en in pairs(modeEnabledFlags) do
        if en == true then
            mainCfg.ModeAutoJoin[mk] = true
            if mk == "DailyChallenge" then mainCfg.AutoDailyChallenge = true end
            if mk == "Challenge" then mainCfg.AutoChallenge = true end
        end
    end

    local st = S.catalog
    local function resolveFindMatch(rawJoin)
        if rawJoin ~= nil then return rawJoin == "Find Match" end
        return not mainCfg.FriendsOnly
    end

    local storyActVal = toInt(parsed.story_act, 1, 6) or 1
    if tostring(parsed.story_act or ""):lower():find("inf")
        or tonumber(parsed.story_act) == 7
        or tostring(parsed.story_mode or ""):lower():find("inf") then
        storyActVal = "Infinite"
    end
    mainCfg.ModeTargets.Story = {
        WorldId = (parsed.story_world and pickWorldId(st and st.StoryWorlds, parsed.story_world)) or mainCfg.WorldId,
        Act = storyActVal,
        LevelId = "",
        Difficulty = mainCfg.Difficulty,
        FriendsOnly = mainCfg.FriendsOnly,
        FindMatch = resolveFindMatch(parsed.story_join),
        JoinLastAct = mainCfg.JoinLastAct,
        WorldSkip = mainCfg.WorldSkip,
    }
    mainCfg.ModeTargets.Legend = {
        WorldId = (parsed.legend_stage and pickWorldId(st and st.LegendWorlds, parsed.legend_stage)) or "",
        Act = toInt(parsed.legend_act, 1, 6) or 1,
        LevelId = "",
        Difficulty = mainCfg.Difficulty,
        FriendsOnly = mainCfg.FriendsOnly,
        FindMatch = resolveFindMatch(parsed.legend_join),
    }
    local raidWorldVal = (parsed.raid_world and parsed.raid_world ~= "Current Raid")
        and pickWorldId(st and st.RaidWorlds, parsed.raid_world)
        or (st and st.RaidWorlds and st.RaidWorlds[1] and st.RaidWorlds[1].id)
        or ""
    mainCfg.ModeTargets.Raid = {
        WorldId = raidWorldVal,
        Act = toInt(parsed.raid_act, 1, 6) or 1,
        LevelId = "",
        Difficulty = mainCfg.Difficulty,
        FriendsOnly = mainCfg.FriendsOnly,
        FindMatch = resolveFindMatch(parsed.raid_join),
    }
    mainCfg.ModeTargets.Artifact = {
        LevelId = (parsed.artifact_stage and st and st.ArtifactLevels and pickWorldId(st.ArtifactLevels, parsed.artifact_stage)) or "",
        FriendsOnly = mainCfg.FriendsOnly,
        FindMatch = resolveFindMatch(parsed.artifact_join),
    }
    mainCfg.ModeTargets.Mansion = {
        MansionRoom = mainCfg.MansionRoom,
        MansionDifficulty = mainCfg.MansionDifficulty,
        JoinLastRoom = mainCfg.JoinLastRoom,
        FriendsOnly = mainCfg.FriendsOnly,
        FindMatch = resolveFindMatch(parsed.mansion_join),
    }
    if parsed.challenge_join ~= nil and mainCfg.ChallengeJoinMode == "Global" then
        mainCfg.ChallengeJoinMode = resolveFindMatch(parsed.challenge_join) and "Find Match" or "Own Pod (Friends)"
    end

    local stageDisplayOrder = { "Story", "Raid", "Artifact", "Legend", "Portal", "Mansion", "DailyChallenge", "Challenge" }
    for _, mk in ipairs(stageDisplayOrder) do
        if modeEnabledFlags[mk] == true then
            mainCfg.ModeKind = mk
            mainCfg.AutoJoin = true
            break
        end
    end

    local activeTgt = mainCfg.ModeTargets[mainCfg.ModeKind]
    if type(activeTgt) == "table" then
        for tk, tv in pairs(activeTgt) do
            mainCfg[tk] = tv
        end
    end

    return applied, skipped
end

local function encodeSerialPlace()
    local placeOut = copyShallowDeep(placeCfg)
    placeOut.SlotEnabled = encodeSlotMap(placeCfg.SlotEnabled)
    placeOut.SlotLimit = encodeSlotMap(placeCfg.SlotLimit)
    placeOut.SlotOrder = encodeSlotMap(placeCfg.SlotOrder)
    placeOut.SlotUpgradeOrder = encodeSlotMap(placeCfg.SlotUpgradeOrder)
    placeOut.SlotTargetPath = encodeSlotMap(placeCfg.SlotTargetPath)
    placeOut.SlotTarget = encodeSlotMap(placeCfg.SlotTarget)
    placeOut.SlotMaxUpgrade = encodeSlotMap(placeCfg.SlotMaxUpgrade)
    placeOut.SlotLane = encodeSlotMap(placeCfg.SlotLane)
    placeOut.LanePaths = encodeSlotMap(placeCfg.LanePaths)
    local unitSpotsOut = {}
    for mk, slotsTbl in pairs(placeCfg.UnitSpots or {}) do
        unitSpotsOut[tostring(mk)] = encodeSlotMap(slotsTbl)
    end
    placeOut.UnitSpots = unitSpotsOut
    return placeOut
end

local function exportBBPCode()
    local webhookOut = copyShallowDeep(webhookCfg)
    webhookOut.WebhookUrl = ""
    local payload = {
        version = 3,
        place = encodeSerialPlace(),
        main = copyShallowDeep(mainCfg),
        meta = copyShallowDeep(metaCfg),
        summer = copyShallowDeep(summerCfg),
        webhook = webhookOut,
        misc = copyShallowDeep(miscCfg),
        events = copyShallowDeep(eventsCfg),
        extras = copyShallowDeep(extrasCfg),
    }
    return "BBP1;" .. HttpService:JSONEncode(payload)
end

local function importConfigCode(raw)
    local text = tostring(raw or ""):match("^%s*(.-)%s*$") or ""
    if text == "" then return false, "Paste a config code first" end
    if text:sub(1, 4) == "XTC;" then
        local parsed, err = parseXTConfig(text)
        if not parsed then return false, err or "Invalid XTC code" end
        local applied, skipped = applyXTConfig(parsed)
        repaintAll()
        onConfigCommit()
        return true, string.format("Imported %d XT settings (%d XT-only skipped)", applied, skipped)
    elseif text:sub(1, 5) == "BBP1;" or text:sub(1, 5) == "BBP1:" or text:sub(1, 1) == "{" then
        local jsonStr = (text:sub(1, 5) == "BBP1;" or text:sub(1, 5) == "BBP1:") and text:sub(6) or text
        local okJ, decoded = pcall(function() return HttpService:JSONDecode(jsonStr) end)
        if not okJ or not applyLoadedPayload(decoded) then
            return false, "Invalid BBP1 code"
        end
        if type(UI.applyTheme) == "function" then UI.applyTheme(metaCfg.Theme or "Purple") end
        repaintAll()
        onConfigCommit()
        return true, "Imported BBP Center profile"
    end
    return false, "Expected XTC;...;XT or BBP1;... code"
end

-- ============================================================================
-- TAB 10: SETTINGS (PROFILES, STARTUP, WEBHOOK, MENU)
-- ============================================================================
local function buildConfigTab()
    local profiles, startup, webhook, menuPage = makeSectionPages(tabPages[10], { "Profiles", "Startup", "Webhook", "Menu" })
    local profLeft, profRight = makeColumns(profiles)
    local profileSettings = makeGroup(profLeft, "ProfileSettings", "Profile settings")
    local codeGroup = makeGroup(profRight, "ConfigCodeTools", "Config code (XT / BBP)")

    makeDropdownCard(profileSettings, "Active profile", nil, function()
        local out = {}
        local canCheck = type(isfile) == "function"
        for _, p in ipairs(PROFILES) do
            local saved = canCheck and isfile(configFilePath(p))
            table.insert(out, {
                value = p,
                label = p,
                meta = saved and "Saved" or nil,
            })
        end
        return out
    end, function()
        return metaCfg.Profile
    end, function(opt)
        metaCfg.Profile = opt.value
        local ok = loadConfigFromDisk(metaCfg.Profile)
        repaintAll()
        syncEnginesLive()
        showMessage(ok and ("Loaded " .. metaCfg.Profile) or ("New profile: " .. metaCfg.Profile))
    end, { compact = true, searchable = false, commit = false })

    local btnRow = new("Frame", { Name = "ProfileActions", BackgroundTransparency = 1, Size = UDim2.new(1, -2, 0, 44) }, profileSettings)
    local saveBtn = button(btnRow, "Save profile", UDim2.fromOffset(0, 0), UDim2.new(1 / 3, -5, 1, 0), C.purple, C.onAccent, 12)
    saveBtn.Name = "SaveProfile"
    addButtonFeedback(saveBtn)
    local loadBtn = button(btnRow, "Reload", UDim2.new(1 / 3, 3, 0, 0), UDim2.new(1 / 3, -5, 1, 0), C.raised, C.text, 12)
    loadBtn.Name = "ReloadProfile"
    stroke(loadBtn)
    addButtonFeedback(loadBtn)
    local resetBtn = button(btnRow, "Reset defaults", UDim2.new(2 / 3, 5, 0, 0), UDim2.new(1 / 3, -5, 1, 0), C.raised, C.red, 11)
    resetBtn.Name = "ResetProfile"
    stroke(resetBtn)
    addButtonFeedback(resetBtn)

    addConnection(saveBtn.Activated, function()
        local ok, info = saveConfigToDisk()
        showMessage(ok and ("Saved " .. info) or ("Could not save: " .. info))
    end)
    addConnection(loadBtn.Activated, function()
        local ok, info = loadConfigFromDisk()
        if ok then
            repaintAll()
            syncEnginesLive()
            showMessage("Loaded " .. info)
        else
            showMessage(info)
        end
    end)
    addConnection(resetBtn.Activated, function()
        local keepProfile = metaCfg.Profile
        placeCfg = makeDefaultPlaceCfg()
        mainCfg = makeDefaultMainCfg()
        metaCfg = makeDefaultMetaCfg()
        summerCfg = makeDefaultSummerCfg()
        webhookCfg = makeDefaultWebhookCfg()
        miscCfg = makeDefaultMiscCfg()
        eventsCfg = makeDefaultEventsCfg()
        extrasCfg = makeDefaultExtrasCfg()
        metaCfg.Profile = keepProfile
        repaintAll()
        onConfigCommit()
        showMessage("Reset to defaults")
    end)

    makeToggle(profileSettings, "Auto-save Changes", "Save edits to the active profile automatically",
        function() return metaCfg.AutoSave end,
        function(v) metaCfg.AutoSave = v end,
        { compact = true })

    local codeBox = new("TextBox", {
        Name = "CodeInput",
        BackgroundColor3 = C.header,
        BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 74),
        PlaceholderText = "Paste XTC;...;XT or BBP1;... code here",
        PlaceholderColor3 = C.muted,
        Text = "",
        ClearTextOnFocus = false,
        MultiLine = true,
        TextWrapped = true,
        TextColor3 = C.text,
        TextSize = 11,
        Font = FONT,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
    }, codeGroup)
    corner(codeBox, 8)
    local codeOutline = stroke(codeBox)
    new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) }, codeBox)
    addConnection(codeBox.Focused, function()
        animate(codeOutline, { Color = C.focus }, 0.16)
    end)
    addConnection(codeBox.FocusLost, function()
        animate(codeOutline, { Color = C.border }, 0.16)
    end)

    local codeInfo = label(codeGroup, "Supports XT (XTC;...;XT) & BBP1 codes", { 2, 0, 1, -4, 0, 18 }, 11, C.muted)
    local codeBtns = new("Frame", { Name = "CodeActions", BackgroundTransparency = 1, Size = UDim2.new(1, -2, 0, 38) }, codeGroup)
    local importBtn = button(codeBtns, "Import code", UDim2.fromOffset(0, 0), UDim2.new(0.5, -4, 1, 0), C.accentSurface, C.purple, 12)
    importBtn.Name = "ImportConfigCode"
    stroke(importBtn, C.purple, 1, 0.5)
    addButtonFeedback(importBtn)
    local copyCodeBtn = button(codeBtns, "Copy BBP code", UDim2.new(0.5, 4, 0, 0), UDim2.new(0.5, -4, 1, 0), C.raised, C.cyan, 12)
    copyCodeBtn.Name = "CopyBBPCode"
    stroke(copyCodeBtn, C.cyan, 1, 0.6)
    addButtonFeedback(copyCodeBtn)

    addConnection(importBtn.Activated, function()
        local ok, msg = importConfigCode(codeBox.Text)
        codeInfo.Text = msg
        codeInfo.TextColor3 = ok and C.green or C.red
        showMessage(msg)
    end)
    addConnection(copyCodeBtn.Activated, function()
        local exported = exportBBPCode()
        codeBox.Text = exported
        local clipFn = (type(setclipboard) == "function" and setclipboard) or (type(toclipboard) == "function" and toclipboard)
        if clipFn then
            pcall(clipFn, exported)
            codeInfo.Text = "Copied BBP1 code to clipboard"
            codeInfo.TextColor3 = C.cyan
            showMessage("Copied BBP1 code")
        else
            codeInfo.Text = "Generated BBP1 code above"
            codeInfo.TextColor3 = C.cyan
            showMessage("BBP1 code ready")
        end
    end)

    local left, right = makeColumns(startup)
    local teleport = makeGroup(left, "TeleportOptions", "Teleport")
    local resume = makeGroup(right, "ResumeOptions", "On launch")
    makeToggle(teleport, "Load Hub After Teleport", "Open the hub in the next lobby or match",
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
        { compact = true, accent = C.cyan })

    makeToggle(resume, "Resume Enabled Features", "Start enabled features when the hub loads",
        function() return metaCfg.AutoResume end,
        function(v) metaCfg.AutoResume = v end,
        { compact = true })

    local requeueBtn = button(teleport, "Queue hub for next teleport", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 40), C.accentSurface, C.purple, 12)
    requeueBtn.Name = "QueueNextTeleport"
    stroke(requeueBtn, C.purple, 1, 0.6)
    addButtonFeedback(requeueBtn)
    addConnection(requeueBtn.Activated, function()
        if type(ENV._AP_QUEUE_TELEPORT) == "function" then
            local ok, err = ENV._AP_QUEUE_TELEPORT()
            showMessage(ok and "Teleport loader queued" or ("Queue err: " .. tostring(err)))
        else
            showMessage("Run via AutoHub_Loader.luau to enable queue")
        end
    end)

    local whLeft, whRight = makeColumns(webhook)
    local whCore = makeGroup(whLeft, "DiscordWebhookGroup", "Discord Webhook", "bolt")
    local whNotif = makeGroup(whRight, "WebhookNotifyGroup", "Notifications & Test", "sliders")

    local _, whUrlBox = makeTextInputCard(whCore, "Webhook URL", "https://discord.com/api/webhooks/...",
        function() return webhookCfg.WebhookUrl end,
        function(v) webhookCfg.WebhookUrl = v end,
        { compact = true })
    local function syncWebhookInputs()
        if whUrlBox then
            local cleanedUrl = tostring(whUrlBox.Text or ""):match("^%s*(.-)%s*$") or ""
            whUrlBox.Text = cleanedUrl
            webhookCfg.WebhookUrl = cleanedUrl
        end
    end
    makeToggle(whCore, "Enable Match Webhook", "Sends 3-column Discord report when a match ends",
        function() return webhookCfg.Enabled end,
        function(v)
            syncWebhookInputs()
            webhookCfg.Enabled = v
        end,
        { compact = true, accent = C.green })
    makeToggle(whCore, "Hide Username (Spoiler)", "Wraps Name (@user) in Discord ||spoilers||",
        function() return webhookCfg.HideUsername end,
        function(v) webhookCfg.HideUsername = v end,
        { compact = true })
    makeToggle(whCore, "Include Portals", "Lists your owned portals & counts in column 3",
        function() return webhookCfg.ShowPortals end,
        function(v) webhookCfg.ShowPortals = v end,
        { compact = true })
    makeToggle(whCore, "Include Units", "Lists placed match units (or equipped slots in lobby)",
        function() return webhookCfg.ShowUnits end,
        function(v) webhookCfg.ShowUnits = v end,
        { compact = true })

    local _, whPingBox = makeTextInputCard(whNotif, "Discord User ID (Ping)", "Optional numeric ID e.g. 123456789012345678",
        function() return webhookCfg.PingUserId end,
        function(v) webhookCfg.PingUserId = v:gsub("%D", "") end,
        { compact = true })
    makeToggle(whNotif, "Ping On Rare / Portal Drop", "Mentions your Discord ID on Secret / Mythic / Portal / Charm drops",
        function() return webhookCfg.PingOnRareDrop end,
        function(v) webhookCfg.PingOnRareDrop = v end,
        { compact = true, accent = C.gold })
    makeToggle(whNotif, "Send On Defeat", "Send webhook report even when a match is defeated",
        function() return webhookCfg.SendOnDefeat end,
        function(v) webhookCfg.SendOnDefeat = v end,
        { compact = true })
    makeToggle(whNotif, "Notify Dungeon Chests", "แจ้งเตือนสรุปของรางวัลเมื่อเปิดกล่องทอง/กล่องไม้ใน Dungeon (รวม 1 ข้อความต่อห้อง)",
        function() return webhookCfg.SendOnDungeonChest ~= false end,
        function(v) webhookCfg.SendOnDungeonChest = v end,
        { compact = true, accent = C.gold })
    makeToggle(whNotif, "Notify Daily Quests Complete", "แจ้งเตือน Discord เมื่อทำ Daily Quests ครบทุกเควสแล้ว",
        function() return webhookCfg.SendOnDailyQuestsComplete ~= false end,
        function(v) webhookCfg.SendOnDailyQuestsComplete = v end,
        { compact = true, accent = C.green })

    local testWhBtn = button(whNotif, "Test Webhook", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 40), C.accentSurface, C.purple, 12)
    testWhBtn.Name = "TestWebhook"
    stroke(testWhBtn, C.purple, 1, 0.55)
    addButtonFeedback(testWhBtn)
    local whStatusLbl = label(whNotif, "Paste a Discord webhook URL and press Test Webhook", { 4, 0, 1, -8, 0, 20 }, 11, C.muted)
    addConnection(testWhBtn.Activated, function()
        syncWebhookInputs()
        if whPingBox then
            local cleanedPing = tostring(whPingBox.Text or ""):gsub("%D", "")
            whPingBox.Text = cleanedPing
            webhookCfg.PingUserId = cleanedPing
        end
        onConfigCommit()
        if not AutoWebhook or type(AutoWebhook.SendTest) ~= "function" then
            whStatusLbl.Text = "AutoWebhook engine missing"
            whStatusLbl.TextColor3 = C.red
            showMessage("Webhook engine missing")
            return
        end
        whStatusLbl.Text = "Sending test payload..."
        whStatusLbl.TextColor3 = C.cyan
        task.spawn(function()
            local ok, msg = AutoWebhook.SendTest(webhookCfg)
            whStatusLbl.Text = tostring(msg)
            whStatusLbl.TextColor3 = ok and C.green or C.red
            showMessage(ok and "Webhook test sent!" or ("Webhook: " .. tostring(msg)))
        end)
    end)

    local menuLeft, menuRight = makeColumns(menuPage)
    local menuGrp = makeGroup(menuLeft, "MenuSettingsGroup", "Menu & Theme", "sliders")
    local ctrlGrp = makeGroup(menuRight, "ControlsGroup", "Controls & Config Code", "bolt")

    -- Instant Live 4-Theme Swatch Switcher (Purple / Cyan / Gold / B&W)
    label(menuGrp, "Accent Theme (Instant Switch)", { 4, 0, 1, -8, 0, 18 }, 11, C.muted, BOLD)
    local themeBar = new("Frame", {
        Name = "ThemeSwitcher", BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 36),
    }, menuGrp)
    new("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, themeBar)
    for idx, tKey in ipairs(THEME_ORDER) do
        local preset = THEME_PRESETS[tKey]
        local tBtn = new("TextButton", {
            Name = "Theme_" .. tKey, AutoButtonColor = false,
            BackgroundColor3 = C.raised, BorderSizePixel = 0,
            Size = UDim2.new(0.25, -5, 1, 0), Text = "", LayoutOrder = idx,
        }, themeBar)
        corner(tBtn, 8)
        local tStroke = stroke(tBtn, (metaCfg.Theme == tKey) and preset.pink or C.border, 1, (metaCfg.Theme == tKey) and 0 or 0.25)
        local dot = new("Frame", {
            BackgroundColor3 = preset.dot, BorderSizePixel = 0,
            AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 8, 0.5, 0), Size = UDim2.fromOffset(10, 10),
        }, tBtn)
        corner(dot, 10)
        local tLbl = label(tBtn, preset.label, { 22, 0, 1, -26, 1, 0 }, 11, C.text, BOLD, Enum.TextXAlignment.Left)
        table.insert(themeRegistry.themeButtons, { key = tKey, btn = tBtn, stroke = tStroke, lbl = tLbl })
        addConnection(tBtn.Activated, function()
            metaCfg.Theme = tKey
            if type(UI.applyTheme) == "function" then UI.applyTheme(tKey) end
            onConfigCommit()
            showMessage("Theme: " .. preset.label)
        end)
    end

    makeSlider(menuGrp, "UI Scale (%)", 70, 130, 5,
        function() return tonumber(metaCfg.UiScale) or 100 end,
        function(v)
            metaCfg.UiScale = v
            cancelAnimation(windowScale)
            if S.visible then windowScale.Scale = getUiScale() end
        end,
        function(v) return tostring(math.floor(v + 0.5)) .. "%" end)
    table.insert(repainters, function()
        if S.visible and not tweens[windowScale] then
            windowScale.Scale = getUiScale()
        end
    end)
    makeToggle(menuGrp, "Auto Hide Menu", "Minimizes the hub automatically when a match starts",
        function() return metaCfg.AutoHideMenu end,
        function(v) metaCfg.AutoHideMenu = v end,
        { compact = true })
    label(ctrlGrp, "Shortcuts: RightControl (Hide)  ·  Ctrl+K (Search)", { 4, 0, 1, -8, 0, 20 }, 11, C.muted, FONT)

    -- 1-Line Config Code Export / Import / Restore Backup
    local cfgCodeBox = new("TextBox", {
        Name = "ConfigCodeBox", BackgroundColor3 = C.raised, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 34), PlaceholderText = "Paste BBP Config Code here...",
        PlaceholderColor3 = C.dim, Text = "", ClearTextOnFocus = false,
        TextColor3 = C.text, TextSize = 11, Font = FONT, TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, ctrlGrp)
    corner(cfgCodeBox, 8)
    stroke(cfgCodeBox, C.border, 1, 0.2)
    new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, cfgCodeBox)

    local codeBtnRow = new("Frame", {
        BackgroundTransparency = 1, BorderSizePixel = 0, Size = UDim2.new(1, -2, 0, 34),
    }, ctrlGrp)
    new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) }, codeBtnRow)
    local copyCodeBtn = button(codeBtnRow, "Copy Code", UDim2.fromOffset(0, 0), UDim2.new(0.5, -3, 1, 0), C.accentSurface, C.onAccent, 11)
    local importCodeBtn = button(codeBtnRow, "Import Code", UDim2.fromOffset(0, 0), UDim2.new(0.5, -3, 1, 0), C.raised, C.text, 11)
    stroke(importCodeBtn, C.border, 1, 0.2)
    addButtonFeedback(copyCodeBtn)
    addButtonFeedback(importCodeBtn)
    addConnection(copyCodeBtn.Activated, function()
        local payload = buildConfigPayload()
        if type(payload.webhook) == "table" then payload.webhook.WebhookUrl = "" end
        local okE, encoded = pcall(function() return "BBP1;" .. HttpService:JSONEncode(payload) end)
        if okE and encoded then
            cfgCodeBox.Text = encoded
            if type(setclipboard) == "function" then pcall(setclipboard, encoded) end
            showMessage("Config Code copied! (" .. tostring(#encoded) .. " chars)")
        end
    end)
    addConnection(importCodeBtn.Activated, function()
        local raw = tostring(cfgCodeBox.Text or ""):match("^%s*(.-)%s*$")
        if raw:sub(1, 5) == "BBP1:" or raw:sub(1, 5) == "BBP1;" then raw = raw:sub(6) end
        local okD, dec = pcall(function() return HttpService:JSONDecode(raw) end)
        if not okD or type(dec) ~= "table" then
            showMessage("Invalid Config Code")
            return
        end
        S._lastBackupPayload = buildConfigPayload()
        applyLoadedPayload(dec)
        if type(UI.applyTheme) == "function" then UI.applyTheme(metaCfg.Theme or "Purple") end
        repaintAll()
        onConfigCommit()
        showMessage("Config Code imported!")
    end)

    local restoreBtn = button(ctrlGrp, "Restore Previous Config", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 32), C.raised, C.muted, 11)
    stroke(restoreBtn, C.border, 1, 0.25)
    addButtonFeedback(restoreBtn)
    addConnection(restoreBtn.Activated, function()
        if type(S._lastBackupPayload) ~= "table" then
            showMessage("No previous backup yet")
            return
        end
        applyLoadedPayload(S._lastBackupPayload)
        if type(UI.applyTheme) == "function" then UI.applyTheme(metaCfg.Theme or "Purple") end
        repaintAll()
        onConfigCommit()
        showMessage("Restored previous config!")
    end)

    local unloadBtn = button(ctrlGrp, "Unload Script", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 36), C.raised, C.red, 12)
    unloadBtn.Name = "UnloadScript"
    stroke(unloadBtn, C.red, 1, 0.5)
    addButtonFeedback(unloadBtn)
    addConnection(unloadBtn.Activated, function()
        if type(ENV._AP_UI_CLEANUP) == "function" then
            ENV._AP_UI_CLEANUP()
        end
    end)
end

-- ============================================================================
-- TAB 5: SUMMER EVENTS
-- ============================================================================
local function buildSummerTab()
    local huntPage, leaveShopPage, cardsPage, charmsPage = makeSectionPages(tabPages[2], {
        "Summer Hunt", "Leave & Shop", "Cards", "Charms",
    })
    local compact = { compact = true }

    local function summerToggle(parent, title, description, key, accent)
        return makeToggle(parent, title, description,
            function() return summerCfg[key] == true end,
            function(v) summerCfg[key] = v end,
            { compact = true, accent = accent })
    end

    local function summerNumInput(parent, title, placeholder, key, allowFloat)
        return makeTextInputCard(parent, title, placeholder,
            function() return tostring(tonumber(summerCfg[key]) or 0) end,
            function(txt)
                local n = tonumber(txt) or 0
                if not allowFloat then n = math.floor(n + 0.5) end
                summerCfg[key] = math.max(0, n)
            end,
            compact)
    end

    local function makeTelemetryRow(parent, title, initial, valueColor)
        local row = new("Frame", {
            Name = title,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Size = UDim2.new(1, -2, 0, 26),
        }, parent)
        label(row, title, { 6, 0, 0.45, -8, 1, 0 }, 12, C.muted, FONT)
        local valLbl = label(row, initial or "—", { 0, 0, 0.55, -8, 1, 0 }, 12, valueColor or C.text, BOLD, Enum.TextXAlignment.Right)
        valLbl.Position = UDim2.new(0.45, 0, 0, 0)
        return valLbl
    end

    local function getMapOptions()
        local sc = S.summerCatalog
        local out = {}
        for _, m in ipairs((sc and sc.Maps) or {}) do
            table.insert(out, { value = m.name, label = m.name, icon = m.icon })
        end
        return out
    end

    local function getWeatherOptions()
        local sc = S.summerCatalog
        local out = {}
        for _, w in ipairs((sc and sc.Weathers) or {}) do
            local kind = (w.id == "downpour" or w.id == "fire") and "bolt" or "sun"
            table.insert(out, {
                value = w.name,
                label = w.name,
                iconColor = w.color or C.purple,
                iconKind = kind,
            })
        end
        if #out == 0 then
            for _, name in ipairs({ "Blizzard", "Clear", "Flooded", "Inferno", "Magical", "Rainy", "Sandstorm", "Starfall", "Stormy", "Windy" }) do
                table.insert(out, { value = name, label = name, iconColor = C.cyan, iconKind = "sun" })
            end
        end
        return out
    end

    local function getMerchantOptions()
        local sc = S.summerCatalog
        local out = {}
        for _, it in ipairs((sc and sc.MerchantItems) or {}) do
            table.insert(out, {
                value = it.id,
                label = it.name,
                meta = it.rarity,
                icon = it.icon,
                itemModel = it.itemModel,
            })
        end
        return out
    end

    local function getCharmOptions()
        local sc = S.summerCatalog
        local out = {}
        for _, ch in ipairs((sc and sc.Charms) or {}) do
            table.insert(out, {
                value = ch.id,
                label = ch.name,
                meta = ch.rarity,
                icon = ch.icon or "rbxassetid://103213240231071",
                itemModel = ch.itemModel,
            })
        end
        if #out == 0 then
            out = {
                { value = "summer_charm_1", label = "Summer Charm T1 (Legendary)", icon = "rbxassetid://103213240231071" },
                { value = "summer_charm_2", label = "Summer Charm T2 (Legendary)", icon = "rbxassetid://103213240231071" },
                { value = "summer_charm_3", label = "Summer Charm T3 (Mythic)", icon = "rbxassetid://103213240231071" },
                { value = "summer_charm_4", label = "Summer Charm T4 (Secret)", icon = "rbxassetid://103213240231071" },
            }
        end
        return out
    end

    -- 1. SUMMER HUNT
    local huntLeft, huntRight = makeColumns(huntPage)
    local huntGroup = makeGroup(huntLeft, "SummerHuntGroup", "Summer Hunt", "sun")
    local huntExtraGroup = makeGroup(huntRight, "SummerRewardsGroup", "Weather & Rewards", "lobby")

    makeDropdownCard(huntGroup, "Join With", nil, function()
        return {
            { value = "Own Room", label = "Own Room" },
            { value = "Find Match", label = "Find Match" },
        }
    end, function() return summerCfg.JoinWith end, function(item)
        summerCfg.JoinWith = item.value
    end, { compact = true, searchable = false })

    summerToggle(huntGroup, "Auto Join Summer Hunt", "Joins Summer Hunt when map & weather pass filters", "AutoJoinSummerHunt", C.purple)

    makeMultiDropdownCard(huntGroup, "Skip Maps", nil, getMapOptions,
        function() return summerCfg.SkipMaps end,
        function(map) summerCfg.SkipMaps = map end,
        { compact = true, searchable = true })

    makeMultiDropdownCard(huntGroup, "Skip Weather", nil, getWeatherOptions,
        function() return summerCfg.SkipWeather end,
        function(map) summerCfg.SkipWeather = map end,
        { compact = true, searchable = false })

    makeMultiDropdownCard(huntExtraGroup, "Weather Wanted", "Weathers worth leaving other modes for", getWeatherOptions,
        function() return summerCfg.WeatherWanted end,
        function(map) summerCfg.WeatherWanted = map end,
        { compact = true, searchable = false })

    makeDropdownCard(huntExtraGroup, "When It Comes", nil, function()
        return {
            { value = "Off", label = "Off" },
            { value = "Leave Now", label = "Leave Now" },
            { value = "After Match", label = "After Match" },
        }
    end, function() return summerCfg.WhenItComes end, function(item)
        summerCfg.WhenItComes = item.value
    end, { compact = true, searchable = false })

    local currentMapVal = makeTelemetryRow(huntExtraGroup, "Current Map", "Unknown", C.cyan)
    local weatherNowVal = makeTelemetryRow(huntExtraGroup, "Weather Now", "Unknown", C.text)
    local nextWeatherVal = makeTelemetryRow(huntExtraGroup, "Next Weather", "Unknown", C.gold)

    summerToggle(huntExtraGroup, "Auto Claim Map Board", "Claims every finished row, column, or diagonal", "AutoClaimMapBoard", C.green)
    summerToggle(huntExtraGroup, "Auto Event Quests", "Accepts Weather Girl / Water Goddess quests & redeems finished ones", "AutoEventQuests", C.green)

    -- 2. LEAVE & SHOP
    local lsLeft, lsRight = makeColumns(leaveShopPage)
    local leaveGroup = makeGroup(lsLeft, "LeaveMatchGroup", "Leave Match", "bolt")
    local merchGroup = makeGroup(lsRight, "MerchantGroup", "Auto Buy Traveling Merchant", "lobby")

    summerToggle(leaveGroup, "Leave If Low Level Player", "In Summer Hunt, leaves if enough other players are low level", "LeaveIfLowLevelPlayer", C.red)
    summerNumInput(leaveGroup, "Low Level Under", "10", "LowLevelUnder", false)
    makeDropdownCard(leaveGroup, "Leave When Found", nil, function()
        local out = {}
        for i = 1, 5 do
            table.insert(out, { value = i, label = i == 1 and "1 player" or (i .. " players") })
        end
        return out
    end, function() return summerCfg.LeaveWhenFound end, function(item)
        summerCfg.LeaveWhenFound = item.value
    end, { compact = true, searchable = false })

    summerToggle(leaveGroup, "Leave If Few Players", "Checks from 20s after match load until match ends", "LeaveIfFewPlayers", C.red)
    makeDropdownCard(leaveGroup, "Leave Under", nil, function()
        local out = {}
        for i = 2, 6 do
            table.insert(out, { value = i, label = i .. " players" })
        end
        return out
    end, function() return summerCfg.LeaveUnder end, function(item)
        summerCfg.LeaveUnder = item.value
    end, { compact = true, searchable = false })

    makeMultiDropdownCard(merchGroup, "Items To Buy", nil, getMerchantOptions,
        function() return summerCfg.MerchantItems end,
        function(map) summerCfg.MerchantItems = map end,
        { compact = true, searchable = true })
    summerNumInput(merchGroup, "Keep Summer Pearls", "0", "KeepSummerPearls", false)
    summerNumInput(merchGroup, "Keep Gems", "0", "KeepGems", false)
    summerToggle(merchGroup, "Auto Buy Traveling Merchant", "Buys picked items from Bulby while keeping minimums", "AutoBuyTravelingMerchant", C.cyan)

    -- 3. CARDS
    local cardsSettings = makeGroup(cardsPage, "CardsMainGroup", "Cards", "layers")
    summerToggle(cardsSettings, "Auto Pick Cards", "Automatically votes Wave / Roguelike cards", "AutoPickCards", C.gold)
    makeSegmentedCard(cardsSettings, "Pick Mode", "Manual: Priority | Smart: Auto",
        { { value = "Manual", label = "Manual" }, { value = "Smart", label = "Smart" } },
        function() return summerCfg.PickMode end,
        function(val)
            summerCfg.PickMode = val
            if UI.syncCardModeVisibility then UI.syncCardModeVisibility() end
        end)
    local smartLevelCard = makeDropdownCard(cardsSettings, "Smart Level", nil, function()
        return {
            { value = "Safest", label = "Safest" },
            { value = "Safe", label = "Safe" },
            { value = "Balanced", label = "Balanced" },
            { value = "Risky", label = "Risky" },
            { value = "Riskiest", label = "Riskiest" },
        }
    end, function() return summerCfg.SmartLevel end, function(item)
        summerCfg.SmartLevel = item.value
    end, { compact = true, searchable = false })

    local diffNowVal = makeTelemetryRow(cardsSettings, "Difficulty Now", "x1.0 / x8", C.gold)
    local teamDmgVal = makeTelemetryRow(cardsSettings, "Team Damage", "Magic 0, Physical 0, Other 0", C.cyan)
    local currencyBonusVal = makeTelemetryRow(cardsSettings, "Event Currency Bonus", "x1.00 (+0%)", C.green)
    summerToggle(cardsSettings, "Best For Event Currency", "Picks highest +SummerPearls% without breaking Avoid/Resist (works even if Auto Pick is Off)", "BestForEventCurrency", C.gold)

    local pLeft, pRight = makeColumns(cardsPage)
    local takeGroup = makeGroup(pLeft, "TakePriorityGroup", "Take Priority", "grid")
    local avoidGroup = makeGroup(pRight, "AvoidPriorityGroup", "Avoid Priority", "bolt")

    local function syncCardModeVisibility()
        local isSmart = (summerCfg.PickMode == "Smart")
        smartLevelCard.Visible = isSmart
        if diffNowVal and diffNowVal.Parent then diffNowVal.Parent.Visible = isSmart end
        if teamDmgVal and teamDmgVal.Parent then teamDmgVal.Parent.Visible = isSmart end
        if pLeft and pLeft.Parent then pLeft.Parent.Visible = not isSmart end
    end
    UI.syncCardModeVisibility = syncCardModeVisibility
    syncCardModeVisibility()
    table.insert(repainters, syncCardModeVisibility)

    local takeRowsConns, avoidRowsConns = {}, {}
    local takeRows = {}
    local avoidRows = {}

    local function clearGroupConns(conns, container)
        for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
        table.clear(conns)
        for _, ch in ipairs(container:GetChildren()) do
            if ch.Name == "PriorityRow" then ch:Destroy() end
        end
    end

    local function buildPriorityEditor(group, listKey, limitsKey, conns, rowsStore, isAvoid, allChoices)
        local addHolder = new("Frame", { Name = "AddRow", BackgroundTransparency = 1, Size = UDim2.new(1, -2, 0, 32), LayoutOrder = 999 }, group)
        local addBtn = button(addHolder, "+ Add effect", UDim2.fromOffset(0, 0), UDim2.new(0.55, -4, 1, 0), C.header, C.cyan, 11)
        stroke(addBtn, C.border)
        addButtonFeedback(addBtn)
        local resetListBtn = button(addHolder, "Reset list", UDim2.new(0.55, 4, 0, 0), UDim2.new(0.45, -4, 1, 0), C.header, C.muted, 11)
        stroke(resetListBtn, C.border)
        addButtonFeedback(resetListBtn)

        local function rebuild()
            clearGroupConns(conns, group)
            table.clear(rowsStore)
            local list = summerCfg[listKey] or {}
            local limits = summerCfg[limitsKey] or {}
            local sc = S.summerCatalog
            local limitKinds = (sc and sc.AvoidLimitKind) or {}

            for idx, effName in ipairs(list) do
                local row = new("Frame", {
                    Name = "PriorityRow",
                    BackgroundColor3 = C.header,
                    BorderSizePixel = 0,
                    Size = UDim2.new(1, -2, 0, 34),
                    LayoutOrder = idx,
                }, group)
                corner(row, 8)
                stroke(row, C.border, 1, 0.35)

                local rankLbl = label(row, tostring(idx), { 6, 6, 0, 20, 0, 22 }, 11, isAvoid and C.red or C.purple, BOLD, Enum.TextXAlignment.Center)
                rankLbl.BackgroundColor3 = C.card
                rankLbl.BackgroundTransparency = 0
                corner(rankLbl, 5)

                local nameLbl = label(row, effName, { 30, 0, 1, -172, 1, 0 }, 11, C.text, BOLD)
                local gotLbl = label(row, "", { 0, 0, 0, 44, 1, 0 }, 10, C.muted, FONT, Enum.TextXAlignment.Right)
                gotLbl.Position = UDim2.new(1, -140, 0, 0)

                local curLim = tonumber(limits[effName]) or 0
                local kind = isAvoid and (limitKinds[effName] or "cards") or "cards"
                local limBox = new("TextBox", {
                    BackgroundColor3 = C.card,
                    BorderSizePixel = 0,
                    Position = UDim2.new(1, -92, 0, 5),
                    Size = UDim2.fromOffset(38, 24),
                    Text = curLim > 0 and tostring(curLim) or "∞",
                    ClearTextOnFocus = true,
                    TextColor3 = curLim > 0 and C.gold or C.muted,
                    TextSize = 11,
                    Font = BOLD,
                }, row)
                corner(limBox, 6)
                stroke(limBox, C.border, 1, 0.4)

                local upBtn = controlButton(row, "↑", UDim2.new(1, -50, 0, 5), UDim2.fromOffset(22, 24), 11)
                local dnBtn = controlButton(row, "↓", UDim2.new(1, -26, 0, 5), UDim2.fromOffset(22, 24), 11)

                table.insert(conns, limBox.FocusLost:Connect(function()
                    local n = tonumber(limBox.Text:match("[%d%.]+") or "")
                    if n and n > 0 then
                        if not isAvoid then n = math.clamp(math.floor(n + 0.5), 1, 9) end
                        summerCfg[limitsKey][effName] = n
                        limBox.Text = tostring(n)
                        limBox.TextColor3 = C.gold
                    else
                        summerCfg[limitsKey][effName] = nil
                        limBox.Text = "∞"
                        limBox.TextColor3 = C.muted
                    end
                    onConfigCommit()
                end))

                table.insert(conns, upBtn.Activated:Connect(function()
                    if idx > 1 then
                        list[idx], list[idx - 1] = list[idx - 1], list[idx]
                        onConfigCommit()
                        rebuild()
                    elseif #list > 1 then
                        table.remove(list, 1)
                        onConfigCommit()
                        rebuild()
                    end
                end))
                table.insert(conns, dnBtn.Activated:Connect(function()
                    if idx < #list then
                        list[idx], list[idx + 1] = list[idx + 1], list[idx]
                        onConfigCommit()
                        rebuild()
                    end
                end))

                rowsStore[effName] = { gotLbl = gotLbl, kind = kind }
            end
        end

        addConnection(addBtn.Activated, function()
            local existing = {}
            for _, e in ipairs(summerCfg[listKey] or {}) do existing[e] = true end
            local items = {}
            for _, eff in ipairs(allChoices) do
                if not existing[eff] then
                    table.insert(items, { value = eff, label = eff })
                end
            end
            if #items == 0 then
                showMessage("All effects already in list")
                return
            end
            openDropdown({
                anchor = addBtn,
                items = items,
                searchable = #items >= 7,
                minWidth = 190,
                onSelect = function(item)
                    table.insert(summerCfg[listKey], item.value)
                    onConfigCommit()
                    rebuild()
                end,
            })
        end)

        addConnection(resetListBtn.Activated, function()
            local def = makeDefaultSummerCfg()
            summerCfg[listKey] = def[listKey]
            summerCfg[limitsKey] = {}
            onConfigCommit()
            rebuild()
        end)

        rebuild()
        table.insert(repainters, rebuild)
    end

    buildPriorityEditor(takeGroup, "TakePriority", "TakeLimits", takeRowsConns, takeRows, false, {
        "Summer Pearls", "Secret Drop", "Item Reward", "Attack", "Range", "Cooldown", "Active Cooldown",
        "Money", "Star Golem Chance", "Blessings", "Boss Damage", "Damage vs Flying", "Damage Taken",
        "Phys Damage", "Magic Damage", "Crit Chance", "Lightning Strikes",
    })
    buildPriorityEditor(avoidGroup, "AvoidPriority", "AvoidLimits", avoidRowsConns, avoidRows, true, {
        "Enemy Health", "Enemy Speed", "Enemy Regen", "Enemy Shield",
        "Magic Resist", "Physical Resist", "Unit Cost", "Flying Chance",
        "New Path", "Curses", "Explosive Deaths", "Burst Speed",
        "Enemy Passive", "Lightning Strikes",
    })

    -- 4. CHARMS
    local chLeft, chRight = makeColumns(charmsPage)
    local charmsGroup = makeGroup(chLeft, "CharmsGroup", "Charms", "sliders")
    local charmsInfoGroup = makeGroup(chRight, "CharmsRulesGroup", "Keep Thresholds (0 = Off)", "bolt")

    makeMultiDropdownCard(charmsGroup, "Delete Charms", "Unequipped charms of selected tiers", getCharmOptions,
        function() return summerCfg.DeleteCharms end,
        function(map) summerCfg.DeleteCharms = map end,
        { compact = true, searchable = false })
    summerToggle(charmsGroup, "Auto Delete Charms", "Keeps equipped charm & any charm meeting a Keep rule", "AutoDeleteCharms", C.red)

    summerNumInput(charmsInfoGroup, "Keep Damage % Or More", "0", "KeepDamagePct", true)
    summerNumInput(charmsInfoGroup, "Keep Rewards % Or More", "0", "KeepRewardsPct", true)
    summerNumInput(charmsInfoGroup, "Keep Secret % Or More", "0", "KeepSecretPct", true)
    summerNumInput(charmsInfoGroup, "Keep Final Wave x Or More", "0", "KeepFinalWaveX", true)

    UI.refreshSummerTelemetry = function()
        if not AutoSummer or type(AutoSummer.GetLiveState) ~= "function" then return end
        local ok, st = pcall(AutoSummer.GetLiveState)
        if not ok or type(st) ~= "table" then return end
        currentMapVal.Text = tostring(st.currentMap or "Unknown")
        weatherNowVal.Text = tostring(st.weatherNow or "Unknown")
        nextWeatherVal.Text = tostring(st.nextWeather or "Unknown")
        diffNowVal.Text = tostring(st.difficultyNow or "x1.0 / x8")
        teamDmgVal.Text = tostring(st.teamDamage or "Magic 0, Physical 0, Other 0")
        currencyBonusVal.Text = tostring(st.eventCurrencyBonus or "x1.00 (+0%)")

        for effName, info in pairs(takeRows) do
            local got = (st.cardsPicked and st.cardsPicked[effName]) or 0
            local lim = tonumber((summerCfg.TakeLimits or {})[effName]) or 0
            if info.gotLbl and info.gotLbl.Parent then
                info.gotLbl.Text = lim > 0 and string.format("%d/%d", got, lim) or (got > 0 and tostring(got) or "")
            end
        end
        for effName, info in pairs(avoidRows) do
            local got = (st.avoidAmounts and st.avoidAmounts[effName]) or 0
            local lim = tonumber((summerCfg.AvoidLimits or {})[effName]) or 0
            if info.gotLbl and info.gotLbl.Parent then
                local fmtGot = (got % 1 ~= 0) and string.format("%.1f", got) or tostring(got)
                local suf = info.kind == "pct" and "%" or (info.kind == "pts" and "p" or "")
                info.gotLbl.Text = lim > 0 and string.format("%s/%s%s", fmtGot, tostring(lim), suf) or (got > 0 and (fmtGot .. suf) or "")
            end
        end
    end
end

-- ============================================================================
-- TAB 3: EVENTS & HEAVEN'S STADIUM
-- ============================================================================
local function buildEventsTab()
    local stadiumPage, mistyPage, dungeonPage, wombPage = makeSectionPages(tabPages[3], {
        "Heaven's Stadium", "Misty Village", "Dungeon", "Cursed Womb",
    })
    local compact = { compact = true }

    local function evToggle(parent, title, description, key, accent)
        return makeToggle(parent, title, description,
            function() return eventsCfg[key] == true end,
            function(v) eventsCfg[key] = v end,
            { compact = true, accent = accent })
    end

    local function evNumInput(parent, title, placeholder, key)
        return makeTextInputCard(parent, title, placeholder,
            function() return tostring(tonumber(eventsCfg[key]) or 0) end,
            function(txt)
                local n = tonumber(txt) or 0
                eventsCfg[key] = math.max(0, math.floor(n + 0.5))
            end,
            compact)
    end

    local function makeEvTelemetryRow(parent, title, initial, valueColor)
        local row = new("Frame", {
            Name = title, BackgroundTransparency = 1, BorderSizePixel = 0,
            Size = UDim2.new(1, -2, 0, 24),
        }, parent)
        label(row, title, { 6, 0, 0.45, -8, 1, 0 }, 12, C.muted, FONT)
        local valLbl = label(row, initial or "—", { 0, 0, 0.55, -8, 1, 0 }, 12, valueColor or C.text, BOLD, Enum.TextXAlignment.Right)
        valLbl.Position = UDim2.new(0.45, 0, 0, 0)
        return valLbl
    end

    local function toDropdownOpts(list, fallback)
        local out = {}
        local src = (list and #list > 0) and list or (fallback or {})
        for _, it in ipairs(src) do
            if type(it) == "table" then
                table.insert(out, { value = tostring(it.id or it.name), label = tostring(it.name or it.id) })
            else
                table.insert(out, { value = tostring(it), label = tostring(it) })
            end
        end
        return out
    end

    -- 0. HEAVEN'S STADIUM (UPD 21.6.0)
    local stLeft, stRight = makeColumns(stadiumPage)
    local stRunGrp = makeGroup(stLeft, "StadiumRunnerGroup", "Heaven's Stadium Auto Runner", "bolt")
    local stMatchGrp = makeGroup(stLeft, "StadiumMatchGroup", "In-Match Assist (Defenses & Charms)", "grid")
    local stShopGrp = makeGroup(stRight, "StadiumShopGroup", "Boosts, Heal & Stadium Shop", "sliders")
    local stStatGrp = makeGroup(stRight, "StadiumTelemetryGroup", "Live Stadium Status & Actions", "lobby")

    evToggle(stRunGrp, "Auto Heaven's Stadium", "วาร์ปลิฟต์เข้า Stadium + เปิดพอร์ทัล + ลุยด่าน + ไปชั้นถัดไปอัตโนมัติ", "AutoStadium", C.pink)
    makeDropdownCard(stRunGrp, "Stadium Mode", "Smart = ไต่ชั้นถึงเป้า -> ลง Survival -> ฟาร์ม Fight", function()
        return {
            { value = "Smart", label = "Smart (Climb -> Survival -> Fight)" },
            { value = "Climb", label = "Climb (ไต่ชั้น 1 -> 200)" },
            { value = "Fight", label = "Fight (ฟาร์ม Candy / Charm / Page)" },
            { value = "Training", label = "Training (ฟาร์ม Ticket + ฮีล 10%)" },
            { value = "Survival", label = "Survival (ลงใช้กุญแจ Survival)" },
        }
    end, function() return eventsCfg.StadiumMode or "Smart" end, function(item)
        eventsCfg.StadiumMode = item.value
    end, { compact = true, searchable = false })
    evNumInput(stRunGrp, "Smart Goal Floor (40 = ปลด Survival)", "40", "StadiumTargetFloor")
    evToggle(stRunGrp, "Keep Climbing After Survival", "โหมด Smart: พอกุญแจ Survival หมดให้ไต่ชั้นต่อถึง Floor 200 แทนฟาร์ม Fight", "StadiumClimbAfterSurvival", C.purple)
    evNumInput(stRunGrp, "Fight / Training Floor (0 = ชั้นสูงสุด)", "0", "StadiumFarmFloor")
    makeDropdownCard(stRunGrp, "Survival Co-op Mode", "เข้าห้องคนอื่นฟรี 0 กุญแจ! หรือเปิดห้องรอเพื่อน 4 คนดัน W40+", function()
        return {
            { value = "Join Open (Fallback Host)", label = "Join Open 4P (ฟรี) -> Fallback Host" },
            { value = "Join Open Only (Free)", label = "Join Open 4P Only (ฟรี 0 กุญแจ)" },
            { value = "Host & Wait Players", label = "Host & Wait Players (รอเพื่อน)" },
            { value = "Host Solo", label = "Host Solo (เปิดแล้วลุยทันที)" },
        }
    end, function() return eventsCfg.StadiumSurvivalJoinMode or "Join Open (Fallback Host)" end, function(item)
        eventsCfg.StadiumSurvivalJoinMode = item.value
    end, { compact = true, searchable = false })
    evNumInput(stRunGrp, "Host Min Players (1-4)", "4", "StadiumSurvivalMinPlayers")
    evNumInput(stRunGrp, "Host Wait Timeout (sec)", "25", "StadiumSurvivalWaitSecs")
    makeDropdownCard(stRunGrp, "Survival 0-Key Fallback", "ทำอะไรเมื่อไม่มีห้องว่างและกุญแจ Survival หมด", function()
        return {
            { value = "Fight", label = "Fight (ฟาร์ม Fight ชั้นสูงสุด)" },
            { value = "Climb", label = "Climb (ไต่ชั้นต่อ)" },
            { value = "Wait", label = "Wait (รอในล็อบบี้)" },
        }
    end, function() return eventsCfg.StadiumSurvivalFallback or "Fight" end, function(item)
        eventsCfg.StadiumSurvivalFallback = item.value
    end, { compact = true, searchable = false })
    evToggle(stRunGrp, "Auto Enter Stadium Elevator", "วาร์ปลิฟต์จาก Lobby หลักเข้า Heaven's Stadium อัตโนมัติ", "AutoStadiumElevator", C.cyan)
    evToggle(stRunGrp, "Auto Next Floor / Replay", "จบด่านแล้วกดไปชั้นถัดไป (Climb) หรือเล่นซ้ำ (Fight/Training/Survival) ทันที", "AutoStadiumNextFloor", C.green)
    evToggle(stRunGrp, "Auto Retry Failed Floor", "แพ้แล้วกดลองใหม่ชั้นเดิมอัตโนมัติ", "AutoStadiumRetry", C.gold)
    evToggle(stRunGrp, "Auto Craft Phantom Portal (12 Pages)", "คราฟต์ Phantom Thief's Portal อัตโนมัติเมื่อสะสมครบ 12 Phantom Pages", "AutoStadiumCraftPortal", C.pink)
    evToggle(stRunGrp, "Auto Run Zombified Boss Portal", "เปิดและลง Zombified Boss Portal อัตโนมัติ (~22,500+ Candies/รอบ!)", "AutoStadiumBossPortal", C.gold)
    evToggle(stRunGrp, "Auto Run Phantom Thief's Portal", "เปิดและลง Phantom Thief's Portal อัตโนมัติในล็อบบี้", "AutoStadiumSecretPortal", C.purple)
    makeDropdownCard(stRunGrp, "Stadium Portal Order", nil, function()
        return {
            { value = "Phantom Thief's Portal", label = "Phantom Thief's Portal First" },
            { value = "Zombified Boss Portal", label = "Zombified Boss Portal First" },
        }
    end, function() return tostring(eventsCfg.StadiumPortalOrder or "Phantom Thief's Portal") end, function(opt)
        eventsCfg.StadiumPortalOrder = tostring(opt.value or "Phantom Thief's Portal")
    end, { compact = true, searchable = false })
    evToggle(stRunGrp, "Auto Stadium NPC Challenges", "ท้าสู้ Magician / Pink Gunner อัตโนมัติ (คูลดาวน์ลองใหม่ทุก 10 นาที)", "AutoStadiumChallenges", C.cyan)

    evToggle(stMatchGrp, "Auto Skip Horde", "กดข้าม Horde (Send Next Horde?) อัตโนมัติเพื่อเคลียร์ไวขึ้น", "AutoStadiumSkipHorde", C.gold)
    evToggle(stMatchGrp, "Auto Move DPS Units (arena_move_unit)", "ย้ายตัว DPS ไปหากลุ่มซอมบี้อัตโนมัติเมื่อมอนย้ายฝั่ง", "AutoStadiumMoveUnits", C.cyan)
    evNumInput(stMatchGrp, "Move Unit Min Enemies", "3", "StadiumMoveMinEnemies")
    evToggle(stMatchGrp, "Auto Buy Phantom Star (Candies)", "ซื้อ Phantom Star จากร้าน Stadium อัตโนมัติ", "AutoStadiumBuyPhantomStar", C.pink)
    evToggle(stMatchGrp, "Auto Place & Repair Free Walls", "วางกำแพงฟรี 4-12 อันขวางดึงทางซอมบี้ตามเส้น _routes + ซ่อมกำแพงที่พัง", "AutoStadiumWalls", C.gold)
    evToggle(stMatchGrp, "Auto Place Stadium Defenses", "วาง Decoy / Pumpkin Mine / Air Cannon / Gummy / Sniper Tower ตามเส้นซอมบี้", "AutoStadiumDefenses", C.purple)
    evToggle(stMatchGrp, "Auto Use Active Charms", "กดใช้สกิล Charm (เช่น Clockwork Round แช่แข็งซอมบี้) อัตโนมัติเมื่อมอนถึงเกณฑ์", "AutoStadiumCharms", C.cyan)
    evNumInput(stMatchGrp, "Use Charm At Enemies >=", "8", "StadiumCharmMinEnemies")
    evToggle(stMatchGrp, "Auto-Equip Best 3 Charms", "สวม Charm 3 ช่องที่ดีที่สุดอัตโนมัติในล็อบบี้ (Secret > Mythic > Legendary + Roll%)", "AutoStadiumAutoEquipCharms", C.pink)
    evToggle(stMatchGrp, "Auto Delete Low-Roll Charms", "ลบ Stadium Charm ที่ไม่ได้สวมและ Roll% ต่ำกว่าเกณฑ์อัตโนมัติ", "AutoStadiumDeleteCharms", C.red)
    evNumInput(stMatchGrp, "Keep Charm Roll >= (%)", "70", "StadiumKeepCharmRollPct")

    evToggle(stShopGrp, "Auto Heal HP (Texture Gum)", "ใช้ Texture Gum ฮีล +25% HP อัตโนมัติเมื่อเลือดต่ำกว่าเกณฑ์", "AutoStadiumHeal", C.green)
    evNumInput(stShopGrp, "Heal Below HP (%)", "70", "StadiumHealBelowPct")
    evToggle(stShopGrp, "Auto Use Candy Buckets", "ใช้ Candy Bucket (+50% Candies/ชิ้น) อัตโนมัติหลังจบด่าน & Saved Boosts", "AutoStadiumUseBuckets", C.gold)
    evNumInput(stShopGrp, "Max Buckets / Match (0-12)", "12", "StadiumMaxBuckets")
    evToggle(stShopGrp, "Auto Use Fortune Teacups", "ใช้ Fortune Teacup (+50% โอกาส Page/Charm) หลังจบด่าน", "AutoStadiumUseTeacups", C.pink)
    evNumInput(stShopGrp, "Max Teacups / Match (0-12)", "12", "StadiumMaxTeacups")
    evNumInput(stShopGrp, "Min Fight Floor for Boosts (กันเผาชั้นต่ำ)", "100", "StadiumBoostMinFloor")
    evNumInput(stShopGrp, "Min Survival Wave for Boosts (W30+ คุ้มสุด)", "30", "StadiumBoostMinWave")
    evToggle(stShopGrp, "Auto Claim Survival Rewards", "กดรับรางวัลอันดับ Survival รายสัปดาห์อัตโนมัติเมื่อเคลียร์แล้ว", "AutoStadiumSurvivalRewards", C.cyan)
    evToggle(stShopGrp, "Auto Stadium Shop", "ใช้ Stadium Tickets ซื้อของในร้าน Stadium อัตโนมัติ (ทั้งในล็อบบี้และในแมตช์)", "AutoStadiumShop", C.purple)
    evToggle(stShopGrp, "Buy Defense & Max HP Upgrades", "ซื้ออัปเกรดกำแพง/ป้อม Lv.2-5 และ +10 Max HP ทันทีเมื่อ Tickets พอ", "AutoStadiumBuyUpgrades", C.green)
    evToggle(stShopGrp, "Restock Texture Gums", "ซื้อ Texture Gum (500 Tickets) เติมไว้ไม่ให้ต่ำกว่าจำนวนที่ตั้ง", "AutoStadiumBuyGums")
    evNumInput(stShopGrp, "Keep Texture Gums (0-15)", "5", "StadiumKeepGums")
    evToggle(stShopGrp, "Buy Candy Buckets (Tickets)", "นำ Tickets ที่เหลือไปซื้อ Candy Bucket (500 Tickets)", "AutoStadiumBuyBuckets")
    evToggle(stShopGrp, "Buy Fortune Teacups (Tickets)", "นำ Tickets ที่เหลือไปซื้อ Fortune Teacup (2,500 Tickets · F10+)", "AutoStadiumBuyTeacups")

    local stLocVal = makeEvTelemetryRow(stStatGrp, "Location", "—", C.cyan)
    local stFloorVal = makeEvTelemetryRow(stStatGrp, "Best Cleared", "F0 / 200", C.gold)
    local stHpVal = makeEvTelemetryRow(stStatGrp, "Player HP", "100/100", C.green)
    local stTixVal = makeEvTelemetryRow(stStatGrp, "Tickets / Candies", "0 / 0", C.purple)
    local stBoostVal = makeEvTelemetryRow(stStatGrp, "Buckets · Teacups · Gum", "0 · 0 · 0", C.text)
    local stPagesVal = makeEvTelemetryRow(stStatGrp, "Phantom Pages", "0 / 12", C.pink)
    local stSurvVal = makeEvTelemetryRow(stStatGrp, "Survival Keys", "Locked (F40)", C.cyan)
    local stRemVal = makeEvTelemetryRow(stStatGrp, "Daily Remnants Left", "25", C.gold)
    local stStatVal = makeEvTelemetryRow(stStatGrp, "Stadium Status", "Idle", C.green)

    local stEnterBtn = button(stStatGrp, "Enter Stadium Lobby (Elevator)", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 34), C.accentSurface, C.pink, 12)
    stroke(stEnterBtn, C.pink, 1, 0.55)
    addButtonFeedback(stEnterBtn)
    addConnection(stEnterBtn.Activated, function()
        if AutoEvents and type(AutoEvents.EnterStadiumLobby) == "function" then
            task.spawn(function()
                local ok = AutoEvents.EnterStadiumLobby()
                showMessage(ok and "Entering Heaven's Stadium Lobby..." or "Failed to call Stadium Elevator")
            end)
        end
    end)

    local stLeaveBtn = button(stStatGrp, "Leave Stadium -> Main Lobby", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 32), C.raised, C.muted, 12)
    addButtonFeedback(stLeaveBtn)
    addConnection(stLeaveBtn.Activated, function()
        if AutoEvents and type(AutoEvents.LeaveStadiumLobby) == "function" then
            task.spawn(function()
                local ok, err = AutoEvents.LeaveStadiumLobby()
                showMessage(ok and "Returning to Main Lobby..." or ("Leave err: " .. tostring(err)))
            end)
        end
    end)

    local stShopBtn = button(stStatGrp, "Buy Next Shop Upgrade Now", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 32), C.raised, C.green, 12)
    addButtonFeedback(stShopBtn)
    addConnection(stShopBtn.Activated, function()
        if AutoEvents and type(AutoEvents.BuyStadiumShopNow) == "function" then
            task.spawn(function()
                local ok, msg = AutoEvents.BuyStadiumShopNow(eventsCfg)
                showMessage(ok and tostring(msg) or "No affordable upgrade / not enough Tickets")
            end)
        end
    end)

    local stHealBtn = button(stStatGrp, "Heal HP Now (Texture Gum)", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 32), C.raised, C.cyan, 12)
    addButtonFeedback(stHealBtn)
    addConnection(stHealBtn.Activated, function()
        if AutoEvents and type(AutoEvents.HealStadiumNow) == "function" then
            task.spawn(function()
                local ok = AutoEvents.HealStadiumNow()
                showMessage(ok and "Healed HP with Texture Gum!" or "Cannot heal right now")
            end)
        end
    end)

    local stCharmBtn = button(stStatGrp, "Auto-Equip Best 3 Charms Now", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 32), C.raised, C.purple, 12)
    addButtonFeedback(stCharmBtn)
    addConnection(stCharmBtn.Activated, function()
        if AutoEvents and type(AutoEvents.EquipBestCharmsNow) == "function" then
            task.spawn(function()
                local ok, msg = AutoEvents.EquipBestCharmsNow()
                showMessage(ok and tostring(msg) or "Best Charms already equipped (or none owned)")
            end)
        end
    end)

    -- 1. MISTY VILLAGE
    local mLeft, mRight = makeColumns(mistyPage)
    local mistyGrp = makeGroup(mLeft, "MistyVillageGroup", "Misty Village & Tower", "lobby")
    local forgeGrp = makeGroup(mRight, "MistyForgeGroup", "Defenses & Blacksmith", "bolt")
    local evStatGrp = makeGroup(mRight, "EventsTelemetryGroup", "Live Event Status", "sliders")

    makeDropdownCard(mistyGrp, "Join With", nil, function()
        return {
            { value = "Own Room", label = "Own Room" },
            { value = "Find Match", label = "Find Match" },
        }
    end, function() return eventsCfg.MistyJoinWith end, function(item)
        eventsCfg.MistyJoinWith = item.value
    end, { compact = true, searchable = false })

    makeMultiDropdownCard(mistyGrp, "Misty Stages", "Target day/night stages", function()
        return toDropdownOpts(S.eventsCatalog and S.eventsCatalog.MistyStages, {
            { id = "swordsmith_day", name = "Day Stage" },
            { id = "swordsmith_night", name = "Night Stage" },
            { id = "swordsmith_blood_moon", name = "Blood Moon Stage" },
        })
    end, function() return eventsCfg.MistyStages end, function(set) eventsCfg.MistyStages = set end,
    { compact = true, searchable = false })

    evToggle(mistyGrp, "Auto Join Misty Village", "Joins selected Misty Village stages automatically", "AutoJoinMistyVillage", C.purple)
    evToggle(mistyGrp, "Auto Misty Quests", "Accepts & claims Swordsmith quests", "AutoMistyQuests")
    evToggle(mistyGrp, "Auto Join Event Tower", "Enters active Event Tower automatically", "AutoJoinEventTower")
    evToggle(mistyGrp, "Auto Next Event Floor", "Votes next floor inside Event Tower", "AutoNextEventFloor")

    makeDropdownCard(mistyGrp, "When Night Comes", nil, function()
        return {
            { value = "Stay", label = "Stay" },
            { value = "Leave Now", label = "Leave Now" },
            { value = "After Match", label = "After Match" },
        }
    end, function() return eventsCfg.NightComes end, function(item)
        eventsCfg.NightComes = item.value
    end, { compact = true, searchable = false })

    makeDropdownCard(mistyGrp, "When Blood Moon Comes", nil, function()
        return {
            { value = "Stay", label = "Stay" },
            { value = "Leave Now", label = "Leave Now" },
            { value = "After Match", label = "After Match" },
        }
    end, function() return eventsCfg.BloodMoonComes end, function(item)
        eventsCfg.BloodMoonComes = item.value
    end, { compact = true, searchable = false })

    evToggle(forgeGrp, "Auto Buy Defenses", "Buys village defenses in Swordsmith shop", "AutoBuyDefenses")
    evToggle(forgeGrp, "Auto Place Defenses", "Equips & places defenses automatically", "AutoPlaceDefenses")
    evToggle(forgeGrp, "Auto Repair Defenses", "Repairs damaged village defenses in match", "AutoRepairDefenses", C.green)
    evToggle(forgeGrp, "Auto Buy Village Shop", "ซื้อของในร้าน Misty Village Shop อัตโนมัติ", "AutoBuyVillageShop", C.gold)
    evToggle(forgeGrp, "Auto Put Scarlet Ore", "Inserts Scarlet Ore into Blacksmith forge", "AutoPutScarletOre")
    evToggle(forgeGrp, "Auto Collect Swords", "Collects finished forged swords", "AutoCollectSwords")
    evToggle(forgeGrp, "Auto Upgrade Forge", "Upgrades Blacksmith forge when affordable", "AutoUpgradeForge")
    evToggle(forgeGrp, "Auto Upgrade Swordsmith", "Upgrades Swordsmith station", "AutoUpgradeSwordsmith")

    local mistyTimeVal = makeEvTelemetryRow(evStatGrp, "Misty Cycle", "—", C.cyan)
    local oreVal = makeEvTelemetryRow(evStatGrp, "Scarlet Ore", "0", C.gold)
    local dKeysVal = makeEvTelemetryRow(evStatGrp, "Dungeon Keys", "0", C.purple)
    local cwKeysVal = makeEvTelemetryRow(evStatGrp, "Cursed Womb Keys", "0", C.red)
    local dRunVal = makeEvTelemetryRow(evStatGrp, "Dungeon Run", "Not started", C.text)
    local evStatusVal = makeEvTelemetryRow(evStatGrp, "Status", "Idle", C.green)

    -- 2. DUNGEON
    local dLeft, dRight = makeColumns(dungeonPage)
    local dCore = makeGroup(dLeft, "DungeonCoreGroup", "Dungeon Runner & Room Weights", "layers")
    local dFilters = makeGroup(dRight, "DungeonFiltersGroup", "Curses, Chests & Shop", "sliders")

    evToggle(dCore, "Auto Dungeon", "Starts runs & picks highest-scoring rooms", "AutoDungeon", C.purple)
    evToggle(dCore, "Auto Leave Dungeon", "Exits after loss limit or completion", "AutoLeaveDungeon")
    evNumInput(dCore, "Stop After Losses", "0 = Unlimited", "StopAfterLosses")
    makeDropdownCard(dCore, "When All 3 Doors Avoided", "เลือกวิธีรับมือเมื่อทั้ง 3 ประตูติด Curse/Map ที่เลี่ยงไว้", function()
        return {
            { value = "Pick Least Bad", label = "Pick Least Bad (คะแนนติดลบน้อยสุด)" },
            { value = "Pause And Leave", label = "Pause And Leave (หยุดและออก)" },
            { value = "Pause", label = "Pause (หยุดรอคนเลือก)" },
        }
    end, function() return tostring(eventsCfg.DungeonAllAvoided or "Pick Least Bad") end, function(opt)
        eventsCfg.DungeonAllAvoided = tostring(opt.value or "Pick Least Bad")
    end, { compact = true, searchable = false })
    evNumInput(dCore, "Score: Gold Chest Room", "64", "RoomScoreGold")
    evNumInput(dCore, "Score: Wood Chest Room", "4", "RoomScoreWood")
    evNumInput(dCore, "Score: Money Room", "2", "RoomScoreMoney")
    evNumInput(dCore, "Score: Shop Room", "1", "RoomScoreShop")
    evNumInput(dCore, "Score: Shrine Room", "1", "RoomScoreShrine")
    evNumInput(dCore, "Lookahead Weight (0.0 - 1.0)", "0.9", "RoomLookaheadWeight")

    evToggle(dFilters, "Avoid Curse Rooms", "Penalizes curse rooms when choosing path", "AvoidCurseRooms", C.red)
    makeMultiDropdownCard(dFilters, "Curses To Avoid", "Empty = avoid all curses", function()
        return toDropdownOpts(S.eventsCatalog and S.eventsCatalog.Curses)
    end, function() return eventsCfg.CursesToAvoid end, function(set) eventsCfg.CursesToAvoid = set end,
    { compact = true, searchable = true })

    evToggle(dFilters, "Avoid Map Rooms", "Penalizes selected dungeon maps", "AvoidMapRooms")
    makeMultiDropdownCard(dFilters, "Maps To Avoid", nil, function()
        return toDropdownOpts(S.eventsCatalog and S.eventsCatalog.DungeonMaps)
    end, function() return eventsCfg.MapsToAvoid end, function(set) eventsCfg.MapsToAvoid = set end,
    { compact = true, searchable = true })

    evToggle(dFilters, "Auto Open Chests", "Opens treasure chests between rooms", "AutoOpenChests", C.gold)
    makeMultiDropdownCard(dFilters, "Open Chests At Rooms", "Empty = open at any room", function()
        local rooms = {}
        for _, i in ipairs({ 5, 10, 15, 20 }) do
            local rn = "Room " .. tostring(i)
            table.insert(rooms, { value = rn, label = rn })
        end
        return rooms
    end, function() return eventsCfg.OpenChestsAt end, function(set) eventsCfg.OpenChestsAt = set end,
    { compact = true, searchable = false })

    evToggle(dFilters, "Auto Buy Dungeon Shop", "Buys selected items from dungeon shop", "AutoBuyDungeonItems")
    makeMultiDropdownCard(dFilters, "Dungeon Items To Buy", nil, function()
        return toDropdownOpts(S.eventsCatalog and S.eventsCatalog.DungeonItems)
    end, function() return eventsCfg.DungeonItemsToBuy end, function(set) eventsCfg.DungeonItemsToBuy = set end,
    { compact = true, searchable = true })

    evToggle(dFilters, "Accept Shrine Offers", "Accepts shrine buffs automatically", "AcceptShrineOffers")

    -- 3. CURSED WOMB
    local wLeft, wRight = makeColumns(wombPage)
    local wCore = makeGroup(wLeft, "CursedWombGroup", "Cursed Womb & Key Farm", "bolt")
    local wInfo = makeGroup(wRight, "CursedWombInfoGroup", "Cursed Womb Info", "lobby")

    evToggle(wCore, "Auto Farm Keys", "Farms keys while below threshold", "AutoFarmKeys", C.gold)
    evToggle(wCore, "Auto Cursed Womb", "Joins Cursed Womb when enough keys owned", "AutoCursedWomb", C.purple)
    evNumInput(wCore, "Keys Before Cursed Womb", "1", "KeysBeforeCursedWomb")

    local cwKeysVal2 = makeEvTelemetryRow(wInfo, "Owned Keys", "0", C.gold)
    label(wInfo, "When Auto Farm Keys and Auto Cursed Womb are both enabled, AutoEvents farms until your key count reaches Keys Before Cursed Womb, then enters Cursed Womb (jjk_finger).",
        { 4, 0, 1, -8, 0, 48 }, 11, C.muted, FONT)

    UI.refreshEventsTelemetry = function()
        if not AutoEvents or type(AutoEvents.GetLiveState) ~= "function" then return end
        local ok, st = pcall(AutoEvents.GetLiveState)
        if not ok or type(st) ~= "table" then return end
        mistyTimeVal.Text = tostring(st.mistyTime or "Unknown")
        oreVal.Text = tostring(st.scarletOre or 0)
        dKeysVal.Text = tostring(st.dungeonKeys or 0)
        cwKeysVal.Text = tostring(st.cursedWombKeys or 0)
        cwKeysVal2.Text = tostring(st.cursedWombKeys or 0)
        dRunVal.Text = tostring(st.dungeonRun or "Not started")
        evStatusVal.Text = tostring(st.status or "Idle")

        -- Heaven's Stadium live telemetry
        local inLobby = AutoEvents.IsLobby and AutoEvents.IsLobby()
        stLocVal.Text = st.inArenaLobby and "Heaven's Stadium Lobby" or (inLobby and "Main Lobby" or "In Match")
        stFloorVal.Text = string.format("F%d / 200 (Next F%d)", tonumber(st.stadiumBestCleared) or 0, tonumber(st.stadiumFloor) or 1)
        stHpVal.Text = tostring(st.stadiumHp or "100/100")
        stTixVal.Text = string.format("%s / %s", tostring(st.stadiumTickets or 0), tostring(st.stadiumCandies or 0))
        stBoostVal.Text = string.format("%dB · %dT · %d Gum", tonumber(st.stadiumBuckets) or 0, tonumber(st.stadiumTeacups) or 0, tonumber(st.stadiumGums) or 0)
        stPagesVal.Text = string.format("%d / 12", tonumber(st.stadiumPages) or 0)
        stSurvVal.Text = st.stadiumSurvivalUnlocked and (tostring(st.stadiumSurvivalKeys or 0) .. " Keys") or "Locked (Floor 40)"
        stRemVal.Text = tostring(st.stadiumDailyRemnants or 0)
        stStatVal.Text = tostring(st.stadiumStatus or "Idle")
    end
end

-- ============================================================================
-- TAB 7: PROGRESSION (RELICS, EVOLVE, WORTHINESS, PRIORITY & TEAMS)
-- ============================================================================
local function buildProgressionTab()
    local relicPage, worthPage, prioPage = makeSectionPages(tabPages[8], {
        "Relics & Evolve", "Worthiness", "Priority & Teams",
    })
    local compact = { compact = true }

    local function exToggle(parent, title, description, key, accent)
        return makeToggle(parent, title, description,
            function() return extrasCfg[key] == true end,
            function(v) extrasCfg[key] = v end,
            { compact = true, accent = accent })
    end

    local function exNumInput(parent, title, placeholder, key)
        return makeTextInputCard(parent, title, placeholder,
            function() return tostring(tonumber(extrasCfg[key]) or 0) end,
            function(txt)
                local n = tonumber(txt) or 0
                extrasCfg[key] = math.max(1, math.floor(n + 0.5))
            end,
            compact)
    end

    -- 1. RELICS & EVOLVE
    local rLeft, rRight = makeColumns(relicPage)
    local rGrp = makeGroup(rLeft, "RelicsGroup", "Auto Craft Relics", "layers")
    local eGrp = makeGroup(rRight, "EvolveGroup", "Auto Evolve Units", "bolt")

    exToggle(rGrp, "Auto Relics", "Crafts selected relics up to target count in lobby", "AutoRelics", C.purple)
    makeMultiDropdownCard(rGrp, "Relics To Craft", nil, function()
        local out = {}
        for _, it in ipairs((S.extrasCatalog and S.extrasCatalog.Relics) or {}) do
            table.insert(out, { value = it.id, label = it.name })
        end
        return out
    end, function() return extrasCfg.RelicsToCraft end, function(set) extrasCfg.RelicsToCraft = set end,
    { compact = true, searchable = true })
    exNumInput(rGrp, "Craft Until Have", "1", "CraftUntilHave")

    exToggle(eGrp, "Auto Evolve", "Evolves selected owned units when materials ready", "AutoEvolve", C.green)
    makeMultiDropdownCard(eGrp, "Units To Evolve", nil, function()
        local out = {}
        for _, u in ipairs((S.extrasCatalog and S.extrasCatalog.EvolvableUnits) or {}) do
            table.insert(out, { value = u.id, label = u.name, meta = u.rarity, unitId = u.id, unitModel = u.model })
        end
        return out
    end, function() return extrasCfg.UnitsToEvolve end, function(set) extrasCfg.UnitsToEvolve = set end,
    { compact = true, searchable = true })

    -- 2. WORTHINESS
    local wLeft, wRight = makeColumns(worthPage)
    local wGrp = makeGroup(wLeft, "WorthinessGroup", "Auto Stat Reroll", "sliders")
    local wGoals = makeGroup(wRight, "WorthinessGoalsGroup", "Target Stat Grades", "bolt")

    local function getRerollUnitOptions()
        local seen, out = {}, {}
        for _, src in ipairs({
            S.miscCatalog and S.miscCatalog.WantedUnits,
            S.extrasCatalog and S.extrasCatalog.EvolvableUnits,
        }) do
            for _, u in ipairs(src or {}) do
                if u.id and not seen[u.id] then
                    seen[u.id] = true
                    table.insert(out, { value = u.id, label = u.name, meta = u.rarity, unitId = u.id, unitModel = u.model })
                end
            end
        end
        table.sort(out, function(a, b) return a.label < b.label end)
        return out
    end

    exToggle(wGrp, "Auto Worthiness", "Rerolls base stats on selected owned units", "AutoWorthiness", C.purple)
    makeMultiDropdownCard(wGrp, "Units To Reroll", nil, getRerollUnitOptions,
        function() return extrasCfg.UnitsToReroll end,
        function(set) extrasCfg.UnitsToReroll = set end,
        { compact = true, searchable = true })
    makeDropdownCard(wGrp, "Reroll Mode", nil, function()
        return {
            { value = "Reroll All", label = "Reroll All" },
            { value = "Lock Target Stats", label = "Lock Target Stats" },
        }
    end, function() return extrasCfg.RerollMode end, function(item)
        extrasCfg.RerollMode = item.value
    end, { compact = true, searchable = false })

    local gradeOpts = {
        { value = "S-", label = "S-" },
        { value = "S", label = "S" },
        { value = "S+", label = "S+" },
        { value = "SS", label = "SS" },
        { value = "SSS", label = "SSS" },
    }
    makeDropdownCard(wGoals, "Damage Goal", nil, function() return gradeOpts end,
        function() return extrasCfg.DmgGoal end, function(item) extrasCfg.DmgGoal = item.value end,
        { compact = true, searchable = false })
    makeDropdownCard(wGoals, "SPA Goal", nil, function() return gradeOpts end,
        function() return extrasCfg.SpaGoal end, function(item) extrasCfg.SpaGoal = item.value end,
        { compact = true, searchable = false })
    makeDropdownCard(wGoals, "Range Goal", nil, function() return gradeOpts end,
        function() return extrasCfg.RangeGoal end, function(item) extrasCfg.RangeGoal = item.value end,
        { compact = true, searchable = false })

    -- 3. PRIORITY & TEAMS
    local pLeft, pRight = makeColumns(prioPage)
    local pGrp = makeGroup(pLeft, "JoinPriorityGroup", "Join Priority & Reset", "lobby")
    local tGrp = makeGroup(pRight, "TeamSwapGroup", "Auto Team Swap", "layers")

    exToggle(pGrp, "Back To Lobby On Daily Reset", "Returns from match when daily reset triggers", "BackToLobbyOnDailyReset", C.gold)

    local selectedPrio = (extrasCfg.JoinPriority and extrasCfg.JoinPriority[1]) or "Daily Challenge"
    local prioPreview = label(pGrp, "", { 4, 0, 1, -8, 0, 64 }, 11, C.muted, FONT)
    prioPreview.TextWrapped = true
    local function paintPriority()
        local list = extrasCfg.JoinPriority or {}
        local top = {}
        for i = 1, math.min(6, #list) do
            table.insert(top, tostring(i) .. ". " .. tostring(list[i]))
        end
        prioPreview.Text = "Top Order: " .. table.concat(top, "  >  ")
    end
    table.insert(repainters, paintPriority)
    paintPriority()

    makeDropdownCard(pGrp, "Priority Entry", "Pick an entry to promote", function()
        local out = {}
        for i, name in ipairs(extrasCfg.JoinPriority or {}) do
            table.insert(out, { value = name, label = string.format("%d. %s", i, name) })
        end
        return out
    end, function() return selectedPrio end, function(item)
        selectedPrio = item.value
    end, { compact = true, searchable = false, commit = false })

    local moveUpBtn = button(pGrp, "Promote Selected Entry (+1 Rank)", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 36), C.accentSurface, C.purple, 12)
    stroke(moveUpBtn, C.purple, 1, 0.55)
    addButtonFeedback(moveUpBtn)
    addConnection(moveUpBtn.Activated, function()
        local list = extrasCfg.JoinPriority
        for i = 2, #list do
            if list[i] == selectedPrio then
                list[i], list[i - 1] = list[i - 1], list[i]
                paintPriority()
                onConfigCommit()
                repaintAll()
                showMessage("Moved " .. selectedPrio .. " up")
                return
            end
        end
        showMessage("Already at #1")
    end)

    local resetPrioBtn = button(pGrp, "Reset Default Priority Order", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 34), C.raised, C.muted, 12)
    addButtonFeedback(resetPrioBtn)
    addConnection(resetPrioBtn.Activated, function()
        extrasCfg.JoinPriority = makeDefaultExtrasCfg().JoinPriority
        selectedPrio = extrasCfg.JoinPriority[1]
        paintPriority()
        onConfigCommit()
        repaintAll()
        showMessage("Priority reset")
    end)

    exToggle(tGrp, "Auto Team Swap", "Loads assigned loadout slot per mode in lobby", "AutoTeamSwap", C.cyan)
    local teamModes = { "Story", "Legend Stages", "Raid", "Artifact Stage", "Infinity Mansion", "Challenge", "Daily Challenge", "Portals", "Summer Hunt", "Dungeon", "Misty Village", "Heaven's Stadium" }
    local selectedTeamMode = "Story"
    makeDropdownCard(tGrp, "Mode", nil, function()
        local out = {}
        for _, m in ipairs(teamModes) do table.insert(out, { value = m, label = m }) end
        return out
    end, function() return selectedTeamMode end, function(item)
        selectedTeamMode = item.value
        repaintAll()
    end, { compact = true, searchable = false, commit = false })

    makeDropdownCard(tGrp, "Loadout Slot (1-6)", nil, function()
        local out = { { value = "", label = "Unchanged (Default)" } }
        for i = 1, 6 do table.insert(out, { value = tostring(i), label = "Slot " .. tostring(i) }) end
        return out
    end, function()
        return tostring((extrasCfg.TeamByMode and extrasCfg.TeamByMode[selectedTeamMode]) or "")
    end, function(item)
        extrasCfg.TeamByMode = extrasCfg.TeamByMode or {}
        extrasCfg.TeamByMode[selectedTeamMode] = item.value ~= "" and tonumber(item.value) or nil
    end, { compact = true, searchable = false })

    -- Daily Quests & 7-Step Farm Rerolls Route
    exToggle(tGrp, "Auto Daily Quests", "วิ่งทำ Daily Quests อัตโนมัติ (Summon/Story/Challenge/Waves) จนครบ Daily Quests Complete!", "AutoDailyQuests", C.green)
    exToggle(tGrp, "Auto Farm Rerolls (7-Step Route)", "วิ่งรูทฟาร์มโทเคนรีโรล 7 ขั้นตอนอัตโนมัติ (Daily -> DQ -> Gambler -> Merchant -> Dungeon -> Shibuya -> Summer)", "AutoFarmRerolls", C.gold)
    exToggle(tGrp, "Include Step 6: Sacred Treasure", "เพิ่มขั้นตอนลง Shibuya หา Sacred Treasure เข้าไปในรูท Farm Rerolls", "FarmRerollsSacredTreasure")
end

-- ============================================================================
-- TAB 8: MACRO & SETUPS
-- ============================================================================
local function buildMacroTab()
    local macroPage, setupsPage = makeSectionPages(tabPages[7], { "Macro", "Setups" })

    local function exToggle(parent, title, description, key, accent)
        return makeToggle(parent, title, description,
            function() return extrasCfg[key] == true end,
            function(v) extrasCfg[key] = v end,
            { compact = true, accent = accent })
    end

    local function makeMacTelemetryRow(parent, title, initial, valueColor)
        local row = new("Frame", {
            Name = title, BackgroundTransparency = 1, BorderSizePixel = 0,
            Size = UDim2.new(1, -2, 0, 24),
        }, parent)
        label(row, title, { 6, 0, 0.45, -8, 1, 0 }, 12, C.muted, FONT)
        local valLbl = label(row, initial or "—", { 0, 0, 0.55, -8, 1, 0 }, 12, valueColor or C.text, BOLD, Enum.TextXAlignment.Right)
        valLbl.Position = UDim2.new(0.45, 0, 0, 0)
        return valLbl
    end

    -- 1. MACRO
    local mcLeft, mcRight = makeColumns(macroPage)
    local recGrp = makeGroup(mcLeft, "MacroRecorderGroup", "Recorder & Playback", "bolt")
    local ioGrp = makeGroup(mcRight, "MacroIOGroup", "Import / Export & Live State", "sliders")

    local draftMacroName = "Macro_1"
    makeTextInputCard(recGrp, "Macro Name (New)", "e.g. Summer_Solo",
        function() return draftMacroName end,
        function(v) draftMacroName = v ~= "" and v or draftMacroName end,
        { compact = true })

    local recRow = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -2, 0, 36) }, recGrp)
    local startRecBtn = button(recRow, "Start Record", UDim2.fromOffset(0, 0), UDim2.new(0.5, -4, 1, 0), C.accentSurface, C.green, 12)
    local stopRecBtn = button(recRow, "Stop & Save", UDim2.new(0.5, 4, 0, 0), UDim2.new(0.5, -4, 1, 0), C.raised, C.red, 12)
    addButtonFeedback(startRecBtn)
    addButtonFeedback(stopRecBtn)

    addConnection(startRecBtn.Activated, function()
        if AutoExtras and type(AutoExtras.StartRecording) == "function" then
            local ok, res = AutoExtras.StartRecording(draftMacroName)
            showMessage(ok and ("Recording: " .. tostring(res)) or tostring(res))
        end
    end)
    addConnection(stopRecBtn.Activated, function()
        if AutoExtras and type(AutoExtras.StopRecording) == "function" then
            local ok, res = AutoExtras.StopRecording()
            if ok then
                extrasCfg.ActiveMacro = tostring(res)
                refreshCatalog()
                onConfigCommit()
                repaintAll()
            end
            showMessage(ok and ("Saved " .. tostring(res)) or tostring(res))
        end
    end)

    makeDropdownCard(recGrp, "Active Macro", "Select recorded/imported macro", function()
        local out = { { value = "", label = "None" } }
        for _, name in ipairs((S.extrasCatalog and S.extrasCatalog.MacroNames) or {}) do
            table.insert(out, { value = name, label = name })
        end
        return out
    end, function() return extrasCfg.ActiveMacro end, function(item)
        extrasCfg.ActiveMacro = item.value
    end, { compact = true, searchable = true })

    exToggle(recGrp, "Play Macro", "Executes selected macro steps in match", "PlayMacro", C.green)
    exToggle(recGrp, "Works On Any Map", "Offsets positions relative to map origin", "WorksOnAnyMap")
    exToggle(recGrp, "Auto Equip Macro Units", "Equips units required by active macro", "AutoEquipMacroUnits")

    makeSlider(recGrp, "Step Delay", 100, 2000, 50,
        function() return tonumber(extrasCfg.StepDelayMs) or 350 end,
        function(v) extrasCfg.StepDelayMs = v end,
        function(v) return tostring(math.floor(v + 0.5)) .. " ms" end)

    local macroCodeDraft = ""
    local _, macroCodeBox = makeTextInputCard(ioGrp, "Macro Code (BBPM1;...)", "Paste BBPM1;... code to import",
        function() return macroCodeDraft end,
        function(v) macroCodeDraft = v end,
        { compact = true })

    local ioBtnRow = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -2, 0, 36) }, ioGrp)
    local expBtn = button(ioBtnRow, "Export", UDim2.fromOffset(0, 0), UDim2.new(0.33, -4, 1, 0), C.accentSurface, C.purple, 12)
    local impBtn = button(ioBtnRow, "Import", UDim2.new(0.33, 2, 0, 0), UDim2.new(0.34, -4, 1, 0), C.raised, C.cyan, 12)
    local delBtn = button(ioBtnRow, "Delete", UDim2.new(0.67, 4, 0, 0), UDim2.new(0.33, -4, 1, 0), C.raised, C.red, 12)
    addButtonFeedback(expBtn)
    addButtonFeedback(impBtn)
    addButtonFeedback(delBtn)

    addConnection(expBtn.Activated, function()
        if AutoExtras and type(AutoExtras.ExportMacro) == "function" then
            local ok, res = AutoExtras.ExportMacro(extrasCfg.ActiveMacro)
            if ok then
                macroCodeDraft = res
                macroCodeBox.Text = res
                if type(setclipboard) == "function" then pcall(setclipboard, res) end
                showMessage("Macro exported & copied")
            else
                showMessage(tostring(res))
            end
        end
    end)
    addConnection(impBtn.Activated, function()
        if AutoExtras and type(AutoExtras.ImportMacro) == "function" then
            local ok, res = AutoExtras.ImportMacro(macroCodeBox.Text)
            if ok then
                refreshCatalog()
                repaintAll()
            end
            showMessage(tostring(res))
        end
    end)
    addConnection(delBtn.Activated, function()
        if AutoExtras and type(AutoExtras.DeleteMacro) == "function" then
            local ok = AutoExtras.DeleteMacro(extrasCfg.ActiveMacro)
            if ok then
                extrasCfg.ActiveMacro = ""
                refreshCatalog()
                onConfigCommit()
                repaintAll()
                showMessage("Deleted macro")
            else
                showMessage("Select a saved macro first")
            end
        end
    end)

    local macStatusVal = makeMacTelemetryRow(ioGrp, "Engine Status", "Idle", C.text)
    local macRecVal = makeMacTelemetryRow(ioGrp, "Recorder", "Stopped", C.muted)
    local macStepsVal = makeMacTelemetryRow(ioGrp, "Captured Steps", "0", C.cyan)
    local macPlayVal = makeMacTelemetryRow(ioGrp, "Playback Step", "0 / 0", C.green)

    -- 2. SETUPS
    local sLeft, sRight = makeColumns(setupsPage)
    local sGrp = makeGroup(sLeft, "SetupsManageGroup", "Mode Setups", "layers")
    local sSummary = makeGroup(sRight, "SetupsSummaryGroup", "Configured Setups", "lobby")

    local setupModes = { "Story", "Legend", "Raid", "Challenge", "Summer Hunt", "Dungeon", "Misty Village", "Cursed Womb" }
    local selSetupMode = "Summer Hunt"
    local function getSetup(mode)
        extrasCfg.Setups = extrasCfg.Setups or {}
        extrasCfg.Setups[mode] = extrasCfg.Setups[mode] or { macro = "", team = "" }
        return extrasCfg.Setups[mode]
    end

    makeDropdownCard(sGrp, "Target Mode", nil, function()
        local out = {}
        for _, m in ipairs(setupModes) do table.insert(out, { value = m, label = m }) end
        return out
    end, function() return selSetupMode end, function(item)
        selSetupMode = item.value
        repaintAll()
    end, { compact = true, searchable = false, commit = false })

    makeDropdownCard(sGrp, "Linked Macro", nil, function()
        local out = { { value = "", label = "None" } }
        for _, name in ipairs((S.extrasCatalog and S.extrasCatalog.MacroNames) or {}) do
            table.insert(out, { value = name, label = name })
        end
        return out
    end, function() return getSetup(selSetupMode).macro or "" end, function(item)
        getSetup(selSetupMode).macro = item.value
    end, { compact = true, searchable = true })

    makeDropdownCard(sGrp, "Linked Team Slot", nil, function()
        local out = { { value = "", label = "None" } }
        for i = 1, 6 do table.insert(out, { value = tostring(i), label = "Slot " .. tostring(i) }) end
        return out
    end, function() return tostring(getSetup(selSetupMode).team or "") end, function(item)
        getSetup(selSetupMode).team = item.value
    end, { compact = true, searchable = false })

    local setupSummaryLbl = label(sSummary, "", { 4, 0, 1, -8, 0, 140 }, 11, C.muted, FONT)
    setupSummaryLbl.TextWrapped = true
    setupSummaryLbl.TextYAlignment = Enum.TextYAlignment.Top
    local function paintSetups()
        local lines = {}
        for _, m in ipairs(setupModes) do
            local st = extrasCfg.Setups and extrasCfg.Setups[m]
            if st and ((st.macro and st.macro ~= "") or (st.team and st.team ~= "")) then
                table.insert(lines, string.format("%s: Macro=%s | Team=%s", m, st.macro ~= "" and st.macro or "-", st.team ~= "" and st.team or "-"))
            end
        end
        setupSummaryLbl.Text = #lines > 0 and table.concat(lines, "\n") or "No mode setups configured yet."
    end
    table.insert(repainters, paintSetups)
    paintSetups()

    local applySetupBtn = button(sSummary, "Apply Current Mode Setup", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 38), C.accentSurface, C.purple, 12)
    stroke(applySetupBtn, C.purple, 1, 0.55)
    addButtonFeedback(applySetupBtn)
    addConnection(applySetupBtn.Activated, function()
        local st = getSetup(selSetupMode)
        if st.macro and st.macro ~= "" then extrasCfg.ActiveMacro = st.macro end
        if st.team and st.team ~= "" then
            extrasCfg.TeamByMode = extrasCfg.TeamByMode or {}
            extrasCfg.TeamByMode[selSetupMode] = tonumber(st.team)
        end
        onConfigCommit()
        repaintAll()
        showMessage("Applied setup for " .. selSetupMode)
    end)

    UI.refreshExtrasTelemetry = function()
        if not AutoExtras or type(AutoExtras.GetLiveState) ~= "function" then return end
        local ok, st = pcall(AutoExtras.GetLiveState)
        if not ok or type(st) ~= "table" then return end
        macStatusVal.Text = tostring(st.status or "Idle")
        macRecVal.Text = st.recording and ("Recording: " .. tostring(st.recordName or "")) or "Stopped"
        macRecVal.TextColor3 = st.recording and C.red or C.muted
        macStepsVal.Text = tostring(st.recordedCount or 0)
        macPlayVal.Text = string.format("%d / %d", tonumber(st.stepIdx) or 0, tonumber(st.stepTotal) or 0)
    end
end

-- ============================================================================
-- TAB 9: MISC & VISUAL
-- ============================================================================
local function buildMiscTab()
    local questPage, shopPage, visPage = makeSectionPages(tabPages[9], {
        "Quests & Codes", "Shop & Summon", "Visuals & Utility",
    })
    local compact = { compact = true }

    local function miscToggle(parent, title, description, key, accent)
        return makeToggle(parent, title, description,
            function() return miscCfg[key] == true end,
            function(v) miscCfg[key] = v end,
            { compact = true, accent = accent })
    end

    local function miscNumInput(parent, title, placeholder, key)
        return makeTextInputCard(parent, title, placeholder,
            function() return tostring(tonumber(miscCfg[key]) or 0) end,
            function(txt)
                local n = tonumber(txt) or 0
                miscCfg[key] = math.max(0, math.floor(n + 0.5))
            end,
            compact)
    end

    -- 1. QUESTS & CODES
    local qLeft, qRight = makeColumns(questPage)
    local qGrp = makeGroup(qLeft, "QuestsGroup", "Quests & Rewards", "lobby")
    local cGrp = makeGroup(qRight, "CodesGroup", "Redeem Codes", "bolt")

    miscToggle(qGrp, "Auto Take Missions", "Accepts available mission board quests", "AutoTakeMissions", C.purple)
    miscToggle(qGrp, "Auto Take NPC Daily", "Accepts daily NPC quests in lobby", "AutoTakeNpcDaily")
    miscToggle(qGrp, "Auto Claim Quests", "Claims completed quest rewards", "AutoClaimQuests", C.green)
    miscToggle(qGrp, "Auto Claim Battlepass", "Claims unlocked battlepass tiers", "AutoClaimBattlepass")
    miscToggle(qGrp, "Auto Claim Daily Reward", "Claims daily login reward automatically", "AutoClaimDailyReward")
    miscToggle(qGrp, "Auto Claim Level Rewards", "Claims account level milestone rewards", "AutoClaimLevelRewards")
    miscToggle(qGrp, "Auto Claim Holiday Calendar", "กดรับรางวัล Holiday / Christmas Calendar อัตโนมัติทุกวัน", "AutoClaimHolidayCalendar", C.pink)

    makeTextInputCard(cGrp, "Code", "Enter code...",
        function() return miscCfg.CodeInput end,
        function(v) miscCfg.CodeInput = v end,
        { compact = true })

    local redeemOneBtn = button(cGrp, "Redeem Code", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 38), C.accentSurface, C.purple, 12)
    stroke(redeemOneBtn, C.purple, 1, 0.55)
    addButtonFeedback(redeemOneBtn)
    addConnection(redeemOneBtn.Activated, function()
        if AutoMisc and type(AutoMisc.RedeemCode) == "function" then
            local ok, msg = AutoMisc.RedeemCode(miscCfg.CodeInput)
            showMessage(ok and tostring(msg) or ("Code err: " .. tostring(msg)))
        end
    end)

    local redeemAllBtn = button(cGrp, "Redeem All Known Codes", UDim2.fromOffset(0, 0), UDim2.new(1, -2, 0, 36), C.raised, C.cyan, 12)
    addButtonFeedback(redeemAllBtn)
    addConnection(redeemAllBtn.Activated, function()
        if AutoMisc and type(AutoMisc.RedeemAllCodes) == "function" then
            task.spawn(function()
                local count, err = AutoMisc.RedeemAllCodes()
                showMessage(count and ("Redeemed " .. tostring(count) .. " codes") or tostring(err))
            end)
        end
    end)

    miscToggle(cGrp, "Auto Redeem All Codes", "Periodically checks & redeems unredeemed codes", "AutoRedeemAllCodes")

    -- 2. SHOP & SUMMON
    local shLeft, shRight = makeColumns(shopPage)
    local goldGrp = makeGroup(shLeft, "GoldShopGroup", "Gold Shop", "sliders")
    local sumGrp = makeGroup(shRight, "SummonGroup", "Auto Summon & Auto Sell", "bolt")

    miscToggle(goldGrp, "Auto Buy Gold Shop", "Buys selected items from Traveling/Gold shop", "AutoBuyGoldShop", C.gold)
    makeMultiDropdownCard(goldGrp, "Gold Shop Items", nil, function()
        local out = {}
        for _, it in ipairs((S.miscCatalog and S.miscCatalog.GoldShopItems) or {}) do
            table.insert(out, { value = it.id, label = it.name })
        end
        return out
    end, function() return miscCfg.GoldShopItems end, function(set) miscCfg.GoldShopItems = set end,
    { compact = true, searchable = true })
    miscNumInput(goldGrp, "Keep Gold Minimum", "0", "KeepGold")
    miscToggle(goldGrp, "Auto Buy Gambler's Shop", "ซื้อ Dungeon Key & Star Remnants จากร้าน Gambler อัตโนมัติด้วย Sacred Treasure", "AutoBuyGamblerShop", C.pink)
    miscNumInput(goldGrp, "Keep Sacred Treasures", "0", "KeepSacredTreasures")
    miscToggle(goldGrp, "Auto Open Star Capsules", "เปิด Star Fruit / Event Capsules ในกระเป๋าอัตโนมัติ (use_item use_all)", "AutoOpenCapsules", C.cyan)

    miscToggle(sumGrp, "Auto Summon", "Pulls on selected banner automatically", "AutoSummon", C.purple)
    miscToggle(sumGrp, "Leave Match When Wanted On Banner", "เด้งกลับล็อบบี้อัตโนมัติเมื่อตัวที่ต้องการโผล่หน้าตู้รายชั่วโมง", "SummonFrontMode", C.gold)
    makeDropdownCard(sumGrp, "Banner", nil, function()
        local list = (S.miscCatalog and S.miscCatalog.Banners) or { "Legacy", "MistyVillage", "Summer2026", "EventClover" }
        local out = {}
        for _, b in ipairs(list) do table.insert(out, { value = b, label = b }) end
        return out
    end, function() return miscCfg.SummonBanner end, function(item)
        miscCfg.SummonBanner = item.value
    end, { compact = true, searchable = false })

    makeSegmentedCard(sumGrp, "Summon Mode", "Pulls per request", { "x1", "x10" },
        function() return miscCfg.SummonPer end,
        function(val) miscCfg.SummonPer = val end,
        compact)
    miscToggle(sumGrp, "Use Tickets First", "Uses Summon Tickets before Gems", "UseTicketsFirst")
    miscToggle(sumGrp, "Stop On Mythic / Wanted", "Stops Auto Summon automatically when Mythic/Secret/Wanted drops", "StopOnMythic")
    miscToggle(sumGrp, "Hide Summon Popup", "Skips the 3D star/capsule reveal popup when summoning", "HideSummonPopup", C.cyan)
    miscToggle(sumGrp, "Only With Pity Gems", "Requires full pity currency before summoning", "OnlyWithPityGems")
    if AutoMisc then
        AutoMisc.OnSummonStopped = function(unitName, rarity)
            enqueueUiTask(function()
                if miscCfg.AutoSummon then
                    miscCfg.AutoSummon = false
                    onConfigCommit()
                    repaintAll()
                end
                showMessage("Summon stopped: Got " .. tostring(unitName) .. " (" .. tostring(rarity) .. ")")
            end)
        end
    end
    makeMultiDropdownCard(sumGrp, "Units Wanted", nil, function()
        local out = {}
        local seen = {}
        for _, u in ipairs((S.miscCatalog and S.miscCatalog.WantedUnits) or {}) do
            local uName = tostring(u.name or "")
            if not uName:find("[%(%)]") then
                seen[u.id] = true
                table.insert(out, { value = u.id, label = uName, meta = u.rarity, unitId = u.id, unitModel = u.model })
            end
        end
        for uid, on in pairs(miscCfg.UnitsWanted or {}) do
            if on == true and not seen[uid] then
                seen[uid] = true
                table.insert(out, { value = uid, label = tostring(uid), meta = "Saved", unitId = tostring(uid) })
            end
        end
        return out
    end, function() return miscCfg.UnitsWanted end, function(set) miscCfg.UnitsWanted = set end,
    {
        compact = true,
        searchable = true,
        onBeforeOpen = function()
            if (not S.miscCatalog or #(S.miscCatalog.WantedUnits or {}) == 0)
                and AutoMisc and type(AutoMisc.GetCatalog) == "function"
                and (os.clock() - (S._miscCatTriedAt or 0)) > 2 then
                S._miscCatTriedAt = os.clock()
                local mCat = AutoMisc.GetCatalog()
                if type(mCat) == "table" then S.miscCatalog = mCat end
            end
        end,
    })

    miscToggle(sumGrp, "Auto Sell Units", "Sells low-rarity units in lobby", "AutoSellUnits", C.red)
    makeMultiDropdownCard(sumGrp, "Sell Rarities", nil, function()
        local list = (S.miscCatalog and S.miscCatalog.SellRarities) or { "Common", "Rare", "Epic", "Legendary" }
        local out = {}
        for _, r in ipairs(list) do table.insert(out, { value = r, label = r }) end
        return out
    end, function() return miscCfg.AutoSellRarities end, function(set) miscCfg.AutoSellRarities = set end,
    { compact = true, searchable = false })
    miscToggle(sumGrp, "Keep Shiny Units", "Never auto-sells shiny hatches", "KeepShiny", C.gold)

    miscToggle(sumGrp, "Auto Sell Skins", "Sells/deletes unwanted skins in lobby", "AutoSellSkins", C.red)
    makeMultiDropdownCard(sumGrp, "Sell Skin Rarities", nil, function()
        local list = (S.miscCatalog and S.miscCatalog.SellSkinRarities) or { "Common", "Rare", "Epic", "Legendary", "Mythic", "Secret" }
        local out = {}
        for _, r in ipairs(list) do table.insert(out, { value = r, label = r }) end
        return out
    end, function() return miscCfg.AutoSellSkinRarities end, function(set) miscCfg.AutoSellSkinRarities = set end,
    { compact = true, searchable = false })
    miscToggle(sumGrp, "Keep 1 Copy Per Skin", "Always keeps 1 copy of each skin (only sells duplicates)", "KeepOneSkin", C.gold)

    -- 3. VISUALS & UTILITY
    local vLeft, vRight = makeColumns(visPage)
    local visGrp = makeGroup(vLeft, "VisualsGroup", "Visuals & FPS Boost", "grid")
    local utilGrp = makeGroup(vRight, "UtilityGroup", "Utility & Performance", "sliders")

    miscToggle(visGrp, "Low Graphics", "Simplifies Lighting & particle textures", "LowGraphics")
    miscToggle(visGrp, "Hide Other Players", "Hides other player characters in lobby/match", "HideOtherPlayers")
    miscToggle(visGrp, "Hide Units Effects", "Disables unit VFX & particle emitters", "HideUnitsEffects")
    miscToggle(visGrp, "Delete Map", "Hides map terrain & decorative geometry", "DeleteMap")
    miscToggle(visGrp, "Black Screen", "Full-screen black overlay for low GPU/CPU AFK", "BlackScreen", C.purple)

    makeSlider(utilGrp, "FPS Cap (0 = Off)", 0, 240, 15,
        function() return tonumber(miscCfg.FpsCap) or 0 end,
        function(v) miscCfg.FpsCap = v end,
        function(v) return v <= 0 and "Uncapped" or (tostring(math.floor(v + 0.5)) .. " FPS") end)
    miscToggle(utilGrp, "Anti AFK", "Prevents 20-minute idle disconnect", "AntiAFK", C.green)
    miscToggle(utilGrp, "Auto Reconnect", "Rejoins place automatically on kick prompt", "AutoReconnect", C.cyan)
end

-- Build all 10 tabs
buildMainTab()
buildPlacementTab()
buildMatchTab()
buildSlotsTab()
buildSummerTab()
buildEventsTab()
buildProgressionTab()
buildMacroTab()
buildMiscTab()
buildConfigTab()

local function selectTab(which)
    closeDropdown(true)
    local previous = S.currentTab
    S.currentTab = which
    if UI.breadcrumbLabel then
        UI.breadcrumbLabel.Text = "/  " .. tostring(tabTitles[which] or "")
    end
    if previous ~= which then
        local outgoing, incoming = tabPages[previous], tabPages[which]
        outgoing.Visible = false
        cancelAnimation(outgoing)
        outgoing.Position = pagePosition

        local offset = which > previous and 18 or -18
        incoming.Position = pagePosition + UDim2.fromOffset(offset, 0)
        incoming.Visible = true
        animate(incoming, { Position = pagePosition }, 0.22)
        cancelAnimation(tabFade)
        tabFade.BackgroundTransparency = 0.72
        animate(tabFade, { BackgroundTransparency = 1 }, 0.20)
        positionTabIndicator(true)

        tabButtons[previous].Font = FONT
        animate(tabButtons[previous], { BackgroundColor3 = C.header, BackgroundTransparency = 1, TextColor3 = C.muted }, 0.18)
        tabButtons[which].Font = BOLD
        animate(tabButtons[which], { BackgroundColor3 = C.accentSurface, BackgroundTransparency = 0, TextColor3 = C.text }, 0.18)

        if tabBadgeRefs[previous] then
            for _, d in ipairs(tabBadgeRefs[previous]:GetDescendants()) do
                if d:IsA("Frame") and d.BackgroundTransparency < 1 then d.BackgroundColor3 = C.muted
                elseif d:IsA("UIStroke") then d.Color = C.muted end
            end
        end
        if tabBadgeRefs[which] then
            for _, d in ipairs(tabBadgeRefs[which]:GetDescendants()) do
                if d:IsA("Frame") and d.BackgroundTransparency < 1 then d.BackgroundColor3 = C.pink
                elseif d:IsA("UIStroke") then d.Color = C.pink end
            end
        end
    end
    if which == 1 or which == 2 or which == 3 or which == 7 or which == 8 or which == 9 then refreshCatalog() end
    if which == 4 or which == 5 or which == 6 then refreshSlots() end
    if which == 2 and UI.refreshSummerTelemetry then pcall(UI.refreshSummerTelemetry) end
    if which == 3 and UI.refreshEventsTelemetry then pcall(UI.refreshEventsTelemetry) end
    if which == 7 and UI.refreshExtrasTelemetry then pcall(UI.refreshExtrasTelemetry) end
end

for i, btn in ipairs(tabButtons) do
    addButtonFeedback(btn)
    addConnection(btn.Activated, function() selectTab(i) end)
end

UI.applyTheme = function(themeName)
    local key = THEME_PRESETS[tostring(themeName or "")] and tostring(themeName) or "Purple"
    local preset = syncThemePaletteOnly(key)
    local seq = ColorSequence.new(preset.gradA, preset.gradB)

    for _, entry in ipairs(themeRegistry.gradients) do
        if entry.grad and entry.grad.Parent then
            entry.grad.Color = seq
            local lbl = entry.obj and entry.obj:FindFirstChild("XtBtnLabel")
            if lbl and entry.grad.Enabled then
                lbl.TextColor3 = preset.onAccent
            end
        end
    end
    for _, badge in ipairs(themeRegistry.groupIcons) do
        if badge and badge.Parent then
            for _, d in ipairs(badge:GetDescendants()) do
                if d:IsA("Frame") and d.BackgroundTransparency < 1 then d.BackgroundColor3 = preset.pink
                elseif d:IsA("UIStroke") then d.Color = preset.pink end
            end
        end
    end
    for _, vLbl in ipairs(themeRegistry.sliderValues) do
        if vLbl and vLbl.Parent then vLbl.TextColor3 = preset.focus end
    end
    for _, sw in ipairs(themeRegistry.switches) do
        if sw.dot and sw.dot.Parent and sw.isOn() then
            sw.dot.BackgroundColor3 = preset.thumbOn
        end
    end
    for _, cb in ipairs(themeRegistry.countBadges) do
        if cb.bg and cb.bg.Parent then cb.bg.BackgroundColor3 = preset.countBg end
        if cb.lbl and cb.lbl.Parent then cb.lbl.TextColor3 = preset.focus end
    end
    for _, tb in ipairs(themeRegistry.themeButtons) do
        local active = (tb.key == key)
        if tb.btn and tb.btn.Parent then
            tb.btn.BackgroundColor3 = active and preset.accentSurface or C.raised
        end
        if tb.stroke and tb.stroke.Parent then
            tb.stroke.Color = active and preset.pink or C.border
            tb.stroke.Transparency = active and 0 or 0.25
        end
    end
    if tabIndicator and tabIndicator.Parent then
        tabIndicator.BackgroundColor3 = preset.pink
    end
    if tabButtons[S.currentTab] then
        tabButtons[S.currentTab].BackgroundColor3 = preset.accentSurface
    end
    if tabBadgeRefs[S.currentTab] then
        for _, d in ipairs(tabBadgeRefs[S.currentTab]:GetDescendants()) do
            if d:IsA("Frame") and d.BackgroundTransparency < 1 then d.BackgroundColor3 = preset.pink
            elseif d:IsA("UIStroke") then d.Color = preset.pink end
        end
    end
    if UI.verPill and UI.verPill.Parent then UI.verPill.BackgroundColor3 = preset.accentSurface end
    if UI.verPillLabel and UI.verPillLabel.Parent then UI.verPillLabel.TextColor3 = preset.focus end
    if UI.yenLabel and UI.yenLabel.Parent then UI.yenLabel.TextColor3 = preset.focus end
    if UI.footerGlowGrad and UI.footerGlowGrad.Parent then
        UI.footerGlowGrad.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, preset.gradA),
            ColorSequenceKeypoint.new(0.6, preset.gradB),
            ColorSequenceKeypoint.new(1, preset.focus),
        })
    end
    if UI.pill and UI.pill.Parent then
        local ps = UI.pill:FindFirstChildOfClass("UIStroke")
        if ps then ps.Color = preset.pink end
    end
end

local function openQuickSearch()
    if not UI.searchButton then return end
    local jumpItems = {}
    for i, title in ipairs(tabTitles) do
        table.insert(jumpItems, { value = i, label = title, meta = i <= 3 and "FARM" or (i <= 7 and "PLAY" or (i == 8 and "UPGRADE" or "SYSTEM")) })
    end
    openDropdown({
        anchor = UI.searchButton,
        items = jumpItems,
        selectedValue = S.currentTab,
        searchable = true,
        searchPlaceholder = "Jump to tab…",
        minWidth = 220,
        onSelect = function(opt)
            if opt and tonumber(opt.value) then
                selectTab(tonumber(opt.value))
            end
        end,
    })
end

if UI.searchButton then
    addButtonFeedback(UI.searchButton)
    addConnection(UI.searchButton.Activated, openQuickSearch)
end

pcall(UI.applyTheme, metaCfg.Theme or "Purple")

-- ============================================================================
-- WINDOW VISIBILITY
-- ============================================================================
for _, control in ipairs({ UI.pill, UI.hideButton, UI.minimizeButton }) do
    addButtonFeedback(control)
end

local function setVisible(show)
    if S.visible == show then return end
    if not show then closeDropdown(true) end
    S.visible = show
    main.Interactable = show
    local targetScale = getUiScale()
    if show then
        UI.pill.Visible = false
        if not main.Visible then
            windowScale.Scale = targetScale * 0.90
            main.Visible = true
        end
        animate(windowScale, { Scale = targetScale }, 0.28)
    else
        animate(windowScale, { Scale = targetScale * 0.94 }, 0.18, function()
            main.Visible = false
            pillScale.Scale = 0.88
            UI.pill.Visible = true
            animate(pillScale, { Scale = 1 }, 0.24)
        end, Enum.EasingDirection.In)
    end
end
UI.setVisible = setVisible
local pillDragged = false
addConnection(UI.pill.InputBegan, function(input)
    if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
    local originPos = input.Position
    local startPos
    pillDragged = false
    capture(input, function(pos)
        if S.disposed or S.visible then return end
        local delta = pos - originPos
        if not startPos then
            if delta.Magnitude < 6 then return end
            pillDragged = true
            startPos = UI.pill.AbsolutePosition - root.AbsolutePosition
        end
        local vp = root.AbsoluteSize
        if vp.X <= 0 or vp.Y <= 0 then
            local cam = workspace.CurrentCamera
            vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
        end
        local x = math.clamp(startPos.X + delta.X, 8, math.max(8, vp.X - UI.pill.AbsoluteSize.X - 8))
        local y = math.clamp(startPos.Y + delta.Y, 8, math.max(8, vp.Y - UI.pill.AbsoluteSize.Y - 8))
        UI.pill.Position = UDim2.fromOffset(x, y)
    end)
end)
addConnection(UI.pill.Activated, function()
    if UI.pickingSpot then return end
    if pillDragged then
        pillDragged = false
        return
    end
    setVisible(true)
end)
addConnection(UI.hideButton.Activated, function() setVisible(false) end)
addConnection(UI.minimizeButton.Activated, function()
    closeDropdown(true)
    S.minimized = not S.minimized
    UI.minimizeButton.Text = S.minimized and "+" or "−"
    layoutWindow(true)
end)
addConnection(UserInputService.InputBegan, function(input)
    if input.KeyCode == Enum.KeyCode.Escape and S.activeDropdown then
        closeDropdown()
    elseif input.KeyCode == Enum.KeyCode.K and (UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)) and S.visible and not UserInputService:GetFocusedTextBox() then
        openQuickSearch()
    elseif input.KeyCode == Enum.KeyCode.RightControl and not UserInputService:GetFocusedTextBox() then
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

local function safeEngineState(mod)
    if type(mod) ~= "table" or type(mod.GetState) ~= "function" then return nil end
    local ok, st = pcall(mod.GetState)
    return (ok and type(st) == "table") and st or nil
end

local function isGenericStatus(s)
    if type(s) ~= "string" or s == "" then return true end
    local low = s:lower()
    return low == "idle"
        or low == "ready"
        or low == "listening"
        or low == "stopped"
        or low == "summer lobby ready"
        or low == "summer match ready"
        or low == "events active"
        or low == "extras active"
        or low == "misc active"
        or low == "main active"
        or low == "active"
end

local BRAIN_STYLE = {
    place   = { tag = "PLACE", color = C.pink,   hex = "#F266A5" },
    upgrade = { tag = "UPG",   color = C.cyan,   hex = "#7CD6EC" },
    save    = { tag = "SAVE",  color = C.gold,   hex = "#FBCD74" },
    buff    = { tag = "BUFF",  color = C.purple, hex = "#9C68FA" },
    leak    = { tag = "LEAK",  color = C.red,    hex = "#E35A68" },
    sell    = { tag = "SELL",  color = C.gold,   hex = "#FBCD74" },
    maxed   = { tag = "MAXED", color = C.green,  hex = "#6EE2A8" },
    done    = { tag = "DONE",  color = C.green,  hex = "#6EE2A8" },
    wait    = { tag = "WAIT",  color = C.cyan,   hex = "#7CD6EC" },
    idle    = { tag = "IDLE",  color = C.dim,    hex = "#9A9EB2" },
}

local function checkToastForRateLimit(txt)
    if type(txt) ~= "string" or txt == "" then return end
    local low = txt:lower()
    if low:find("too fast", 1, true) or low:find("wait a bit", 1, true) then
        ENV._AA_RATE_LIMIT_UNTIL = math.max(tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0, os.clock() + 8.0)
    end
end

local function ensureRateLimitWatcher()
    local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local msgGui = pgui and pgui:FindFirstChild("MessageGui")
    if not msgGui or msgGui == S._rlMsgGui then return end
    S._rlMsgGui = msgGui
    addConnection(msgGui.DescendantAdded, function(inst)
        if inst:IsA("TextLabel") then
            checkToastForRateLimit(inst.Text)
            addConnection(inst:GetPropertyChangedSignal("Text"), function()
                checkToastForRateLimit(inst.Text)
            end)
        end
    end)
end

local function refreshLiveFooter(now, currentYen, active)
    ensureRateLimitWatcher()
    local inMatch = workspace:FindFirstChild("_BASES") ~= nil
    local pSt = S.placeRunning and safeEngineState(AutoPlace) or nil
    local mSt = S.mainRunning and safeEngineState(AutoMain) or nil
    local sSt = S.summerRunning and safeEngineState(AutoSummer) or nil
    local evSt = S.eventsRunning and safeEngineState(AutoEvents) or nil
    local miSt = S.miscRunning and safeEngineState(AutoMisc) or nil
    local exSt = S.extrasRunning and safeEngineState(AutoExtras) or nil
    local whSt = S.webhookRunning and safeEngineState(AutoWebhook) or nil

    -- Row 1: Current AI thought / live action (unless a 2.2s user toast is flashing)
    if now >= (S.toastUntil or 0) then
        local chipTag, chipCol, thoughtRich

        -- 0) Lobby rate-limit shield active
        local rlUntil = tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0
        if not inMatch and now < rlUntil then
            local rem = math.max(1, math.ceil(rlUntil - now))
            chipTag = "WAIT"
            chipCol = C.gold
            thoughtRich = "<font color=\"#FBCD74\"><b>⏸</b></font> <font color=\"#F0F2F8\">Rate limit shield (" .. tostring(rem) .. "s) · Pausing lobby requests</font>"
        end

        -- 1) Live action flash from AutoPlace (Placed / Upgraded / Buff / Leak / Sell)
        if not thoughtRich and inMatch and pSt and type(pSt.actionFlash) == "string" and pSt.actionFlash ~= "" then
            local stMeta = BRAIN_STYLE[pSt.actionFlashKind or "place"] or BRAIN_STYLE.place
            chipTag = stMeta.tag
            chipCol = stMeta.color
            thoughtRich = "<font color=\"" .. stMeta.hex .. "\"><b>⚡</b></font> <font color=\"#F0F2F8\">" .. escRich(pSt.actionFlash) .. "</font>"
        end

        -- 2) High-priority active action from Summer / Main / Webhook (card pick, end-match, webhook send, leave)
        if not thoughtRich then
            local candidates = {
                { st = sSt, tag = "SUMMER", col = C.purple, hex = "#9C68FA" },
                { st = mSt, tag = "MAIN",   col = C.pink,   hex = "#F266A5" },
                { st = evSt, tag = "EVENT", col = C.cyan,   hex = "#7CD6EC" },
                { st = whSt, tag = "HOOK",  col = C.green,  hex = "#6EE2A8" },
                { st = miSt, tag = "MISC",  col = C.gold,   hex = "#FBCD74" },
                { st = exSt, tag = "EXTRA", col = C.cyan,   hex = "#7CD6EC" },
            }
            for _, c in ipairs(candidates) do
                local stText = c.st and c.st.status
                if not isGenericStatus(stText) then
                    local low = stText:lower()
                    local isUrgentMatchAction = (not inMatch)
                        or low:find("card", 1, true)
                        or low:find("leave", 1, true)
                        or low:find("replay", 1, true)
                        or low:find("next", 1, true)
                        or low:find("webhook", 1, true)
                        or low:find("sent", 1, true)
                        or low:find("weather", 1, true)
                        or low:find("vote", 1, true)
                        or low:find("sell", 1, true)
                        or low:find("summon", 1, true)
                    if isUrgentMatchAction then
                        chipTag = low:find("card", 1, true) and "CARD" or c.tag
                        chipCol = c.col
                        thoughtRich = "<font color=\"" .. c.hex .. "\"><b>▸</b></font> <font color=\"#F0F2F8\">" .. escRich(stText) .. "</font>"
                        break
                    end
                end
            end
        end

        -- 3) In-match AutoPlace live brain thought
        if not thoughtRich and inMatch and pSt and type(pSt.thought) == "string" and pSt.thought ~= "" then
            local stMeta = BRAIN_STYLE[pSt.thoughtKind or "idle"] or BRAIN_STYLE.idle
            chipTag = stMeta.tag
            chipCol = stMeta.color
            thoughtRich = "<font color=\"" .. stMeta.hex .. "\"><b>●</b></font> <font color=\"#F0F2F8\">" .. escRich(pSt.thought) .. "</font>"
        end

        -- 4) Fallback when active in lobby or match without specific thought
        if not thoughtRich then
            if active then
                chipTag = inMatch and "MATCH" or "LOBBY"
                chipCol = inMatch and C.cyan or C.purple
                thoughtRich = "<font color=\"#9A9EB2\">" .. (inMatch and "Monitoring match state..." or "Scanning lobby &amp; waiting for trigger...") .. "</font>"
            else
                chipTag = "IDLE"
                chipCol = C.dim
                thoughtRich = "<font color=\"#9A9EB2\">Standing by · Enable Auto Play or Lobby modules</font>"
            end
        end

        setBrainChip(chipTag, chipCol)
        UI.footerHint.Text = thoughtRich
    end

    -- Row 2: Next Place & Next Upgrade live pipeline (in-match) OR active module strip (in-lobby)
    if UI.footerQueue then
        if inMatch and pSt then
            local placePart
            if pSt.nextPlace then
                local np = pSt.nextPlace
                local cost = tonumber(np.cost) or 0
                local ready = currentYen >= cost
                local tagText = np.isFarm and "▸ FARM" or "▸ PLACE"
                local tagHex = np.isFarm and "#FBCD74" or "#F266A5"
                local yenHex = ready and "#6EE2A8" or "#FBCD74"
                local yenStr = ready
                    and ("¥" .. fmtYenCompact(cost))
                    or ("¥" .. fmtYenCompact(currentYen) .. "/" .. fmtYenCompact(cost))
                placePart = string.format(
                    "<font color=\"%s\"><b>%s</b></font> <font color=\"#F0F2F8\">%s</font> <font color=\"#9A9EB2\">(%d/%d)</font> <font color=\"%s\">%s</font>",
                    tagHex, tagText, escRich(np.name), tonumber(np.current) or 0, tonumber(np.cap) or 1, yenHex, yenStr
                )
            elseif pSt.autoPlace then
                placePart = "<font color=\"#6EE2A8\"><b>✓ ALL PLACED</b></font>"
            else
                placePart = "<font color=\"#6A6E82\">▸ PLACE OFF</font>"
            end

            local upgPart
            if pSt.nextUpgrade then
                local nu = pSt.nextUpgrade
                local cost = tonumber(nu.cost) or 0
                local ready = currentYen >= cost
                local yenHex = ready and "#6EE2A8" or "#FBCD74"
                local yenStr = ready
                    and ("¥" .. fmtYenCompact(cost))
                    or ("¥" .. fmtYenCompact(currentYen) .. "/" .. fmtYenCompact(cost))
                upgPart = string.format(
                    "<font color=\"#7CD6EC\"><b>▲ UPG</b></font> <font color=\"#F0F2F8\">%s</font> <font color=\"#9A9EB2\">[%d→%d]</font> <font color=\"%s\">%s</font>",
                    escRich(nu.name), tonumber(nu.upg) or 0, (tonumber(nu.upg) or 0) + 1, yenHex, yenStr
                )
            elseif pSt.autoUpgrade then
                upgPart = "<font color=\"#6EE2A8\"><b>★ ALL MAXED</b></font>"
            else
                upgPart = "<font color=\"#6A6E82\">▲ UPG OFF</font>"
            end

            UI.footerQueue.Text = placePart .. "  <font color=\"#484864\">│</font>  " .. upgPart
        else
            local mods = {}
            if S.placeRunning then table.insert(mods, "AutoPlay") end
            if S.mainRunning then table.insert(mods, "Main") end
            if S.summerRunning then table.insert(mods, "Summer") end
            if S.eventsRunning then table.insert(mods, "Events") end
            if S.miscRunning then table.insert(mods, "Misc") end
            if S.extrasRunning then table.insert(mods, "Extras") end
            if S.webhookRunning then table.insert(mods, "Webhook") end
            if #mods > 0 then
                UI.footerQueue.Text = "<font color=\"#9C68FA\"><b>◆ ACTIVE</b></font> <font color=\"#F0F2F8\">"
                    .. escRich(table.concat(mods, " · "))
                    .. "</font>  <font color=\"#484864\">│</font>  <font color=\"#9A9EB2\">"
                    .. (inMatch and "AutoPlay paused" or "Lobby Mode")
                    .. "</font>"
            else
                UI.footerQueue.Text = "<font color=\"#6A6E82\">All engines standby · Toggle any module to begin</font>"
            end
        end
    end

    -- Subtle heartbeat pulse on live dots when active
    if active then
        S._pulseOn = not S._pulseOn
        local targetT = S._pulseOn and 0 or 0.45
        if UI.brainDot then UI.brainDot.BackgroundTransparency = targetT end
        if UI.statusDot then UI.statusDot.BackgroundTransparency = targetT end
    else
        if UI.brainDot then UI.brainDot.BackgroundTransparency = 0 end
        if UI.statusDot then UI.statusDot.BackgroundTransparency = 0 end
    end
end

local function refreshHeader()
    if S.disposed then return end
    if UI.clockLabel then
        UI.clockLabel.Text = os.date("%H:%M:%S  ·  %d/%m/%Y")
    end
    local stats = LocalPlayer:FindFirstChild("_stats")
    local res = stats and stats:FindFirstChild("resource")
    local currentYen = res and tonumber(res.Value) or 0
    UI.yenLabel.Text = "¥ " .. prettyNumber(currentYen)

    local active = S.placeRunning or S.mainRunning or S.summerRunning or S.eventsRunning or S.miscRunning or S.extrasRunning or S.webhookRunning
    local wave = active and readWave() or nil
    if S.placeRunning and wave then
        UI.statusLabel.Text = "Wave " .. tostring(wave)
    elseif S.placeRunning then
        UI.statusLabel.Text = "Auto Play on"
    elseif S.summerRunning then
        UI.statusLabel.Text = "Summer on"
    elseif S.eventsRunning then
        UI.statusLabel.Text = "Events on"
    elseif S.mainRunning then
        UI.statusLabel.Text = "Main on"
    elseif S.miscRunning or S.extrasRunning or S.webhookRunning then
        UI.statusLabel.Text = "Active"
    else
        UI.statusLabel.Text = "Idle"
    end

    if S.lastBadgeActive ~= active then
        S.lastBadgeActive = active
        animate(UI.statusDot, { BackgroundColor3 = active and C.pink or C.dim })
        animate(UI.statusLabel, { TextColor3 = active and C.text or C.muted })
    end

    refreshLiveFooter(os.clock(), currentYen, active)
end

S.bgThread = task.spawn(function()
    local nextHeader = 0
    local nextSlots = 0
    local nextMain = 0
    local nextSummer = 0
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
            nextHeader = now + 0.5
            refreshHeader()
        end
        if S.currentTab == 1 and now >= nextMain then
            nextMain = now + 2.5
            if UI.refreshMainBanner then pcall(UI.refreshMainBanner) end
        end
        if (S.currentTab == 4 or S.currentTab == 5 or S.currentTab == 6 or not S.equippedUnits) and now >= nextSlots then
            nextSlots = now + (S.equippedUnits and 7 or 2.5)
            refreshSlots()
        end
        if S.currentTab == 2 and now >= nextSummer then
            nextSummer = now + 1.0
            if UI.refreshSummerTelemetry then pcall(UI.refreshSummerTelemetry) end
        elseif S.currentTab == 3 and now >= nextSummer then
            nextSummer = now + 1.0
            if UI.refreshEventsTelemetry then pcall(UI.refreshEventsTelemetry) end
        elseif S.currentTab == 7 and now >= nextSummer then
            nextSummer = now + 1.0
            if UI.refreshExtrasTelemetry then pcall(UI.refreshExtrasTelemetry) end
        end
        task.wait(0.08)
    end
end)

-- ============================================================================
-- WEB REMOTE CONTROL BRIDGE (Per-Account Polling + Targeted Commands)
-- ============================================================================
local WEB_CONTROL_URL = tostring(
    ENV._AP_WEB_CONTROL_URL
        or "https://exclude-seeing-terminology-canal.trycloudflare.com/api/remote"
)
local WEB_POLL_INTERVAL = 8

local function getWebHttpFn()
    if type(request) == "function" then return request end
    if type(http_request) == "function" then return http_request end
    if type(syn) == "table" and type(syn.request) == "function" then return syn.request end
    if type(fluxus) == "table" and type(fluxus.request) == "function" then return fluxus.request end
    if type(http) == "table" and type(http.request) == "function" then return http.request end
    return nil
end

local cachedWebPlaceName = ""
pcall(function()
    local info = game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId)
    if info and info.Name then
        cachedWebPlaceName = tostring(info.Name)
    end
end)

local function applyWebPatch(payload)
    if type(payload) ~= "table" then return end
    local sectionMap = {
        place = placeCfg,
        main = mainCfg,
        meta = metaCfg,
        summer = summerCfg,
        webhook = webhookCfg,
        misc = miscCfg,
        events = eventsCfg,
        extras = extrasCfg,
    }
    local defPlace = makeDefaultPlaceCfg()
    for secName, targetTbl in pairs(sectionMap) do
        local secPatch = payload[secName]
        if type(secPatch) == "table" then
            for k, v in pairs(secPatch) do
                if secName == "place" and (k == "SlotEnabled" or k == "SlotLimit" or k == "SlotOrder" or k == "SlotUpgradeOrder") and type(v) == "table" then
                    targetTbl[k] = decodeSlotMap(v, defPlace[k], false)
                elseif secName == "place" and (k == "SlotTargetPath" or k == "SlotTarget" or k == "SlotLane" or k == "SlotMaxUpgrade") and type(v) == "table" then
                    targetTbl[k] = decodeSlotMap(v, nil, true)
                else
                    targetTbl[k] = v
                end
            end
        end
    end
    if type(payload.main) == "table" then
        mainCfg.ModeAutoJoin = type(mainCfg.ModeAutoJoin) == "table" and mainCfg.ModeAutoJoin or {}
        if payload.main.AutoJoin ~= nil and mainCfg.ModeKind then
            mainCfg.ModeAutoJoin[mainCfg.ModeKind] = (mainCfg.AutoJoin == true)
        end
        if payload.main.AutoDailyChallenge ~= nil then
            mainCfg.ModeAutoJoin.DailyChallenge = (mainCfg.AutoDailyChallenge == true)
        end
        if payload.main.AutoChallenge ~= nil then
            mainCfg.ModeAutoJoin.Challenge = (mainCfg.AutoChallenge == true)
        end
    end
    ENV._AP_AUTOLOAD_TELEPORT = metaCfg.AutoLoadTeleport
    if type(payload.meta) == "table" and type(payload.meta.Theme) == "string" and type(UI.applyTheme) == "function" then
        pcall(UI.applyTheme, metaCfg.Theme or "Purple")
    end
    onConfigCommit()
    repaintAll()
    showMessage("Web: updated")
end

local function runWebQuickAction(actionName)
    if actionName == "stop_all" then
        placeCfg.AutoPlace = false
        placeCfg.AutoUpgrade = false
        placeCfg.AutoStart = false
        placeCfg.AutoSkip = false
        mainCfg.AutoJoin = false
        mainCfg.AutoDailyChallenge = false
        mainCfg.AutoChallenge = false
        mainCfg.ModeAutoJoin = {}
        mainCfg.AutoReplay = false
        mainCfg.AutoNextStory = false
        mainCfg.AutoNextRoom = false
        mainCfg.AutoNextPortal = false
        mainCfg.AutoLeave = false
        summerCfg.AutoJoinSummerHunt = false
        summerCfg.AutoPickCards = false
        eventsCfg.AutoJoinMistyVillage = false
        eventsCfg.AutoJoinEventTower = false
        eventsCfg.AutoDungeon = false
        extrasCfg.AutoRelics = false
        extrasCfg.AutoEvolve = false
        miscCfg.AutoSummon = false
        miscCfg.AutoSellUnits = false
        miscCfg.AutoSellSkins = false
        onConfigCommit()
        repaintAll()
        showMessage("Web: stopped all")
    elseif actionName == "start_summer_farm" then
        summerCfg.AutoJoinSummerHunt = true
        summerCfg.AutoPickCards = true
        placeCfg.AutoPlace = true
        placeCfg.AutoUpgrade = true
        placeCfg.AutoStart = true
        placeCfg.AutoSkip = true
        mainCfg.AutoReplay = true
        onConfigCommit()
        repaintAll()
        showMessage("Web: Summer Farm ON")
    elseif actionName == "start_story_farm" then
        mainCfg.ModeKind = "Story"
        mainCfg.AutoJoin = true
        mainCfg.ModeAutoJoin = mainCfg.ModeAutoJoin or {}
        mainCfg.ModeAutoJoin.Story = true
        mainCfg.AutoNextStory = true
        placeCfg.AutoPlace = true
        placeCfg.AutoUpgrade = true
        placeCfg.AutoStart = true
        placeCfg.AutoSkip = true
        onConfigCommit()
        repaintAll()
        showMessage("Web: Story Farm ON")
    elseif actionName == "rejoin_lobby" then
        showMessage("Web: teleporting to Lobby")
        pcall(function()
            if type(ENV._AP_PREPARE_TELEPORT) == "function" then
                ENV._AP_PREPARE_TELEPORT(15)
            end
            game:GetService("TeleportService"):Teleport(8304191830, LocalPlayer)
        end)
    elseif actionName == "save_config" then
        saveConfigToDisk()
        showMessage("Web: saved config")
    elseif actionName == "toggle_ui" then
        setVisible(not S.visible)
    elseif actionName == "reload_hub" then
        showMessage("Web: reloading hub")
        task.spawn(function()
            local okGet, body = pcall(function()
                return game:HttpGet("https://raw.githubusercontent.com/PeeKillxa/AA_BBPCENTER/main/AutoHub_AllInOne.luau")
            end)
            if okGet and type(body) == "string" and #body > 100 then
                local fn = loadstring(body)
                if fn then fn() end
            end
        end)
    end
end

local executedWebCmdIds = {}
local pendingWebAckIds = {}

local function sendWebHeartbeat()
    local httpFn = getWebHttpFn()
    if not httpFn or S.disposed then return false end
    if ENV._AP_TELEPORTING or os.clock() < (tonumber(ENV._AP_HTTP_PAUSE_UNTIL) or 0) then
        return false
    end

    local inLobby = AutoMain and type(AutoMain.IsLobby) == "function" and AutoMain.IsLobby() or (game.PlaceId == 8304191830)
    local eqOut = {}
    if type(S.equippedUnits) == "table" then
        for slotNum = 1, 6 do
            local info = S.equippedUnits[slotNum]
            if type(info) == "table" then
                eqOut[tostring(slotNum)] = {
                    slot = slotNum,
                    id = tostring(info.id or ""),
                    name = tostring(info.name or ("Slot " .. tostring(slotNum))),
                    tag = tostring(info.tag or "GROUND"),
                    maxUpg = tonumber(info.maxUpg) or nil,
                    rarity = tonumber(info.rarity) or 3,
                }
            end
        end
    end
    local payload = {
        action = "heartbeat",
        user_id = LocalPlayer.UserId,
        username = LocalPlayer.Name,
        display_name = LocalPlayer.DisplayName,
        avatar_url = string.format(
            "https://www.roblox.com/headshot-thumbnail/image?userId=%d&width=150&height=150&format=png",
            LocalPlayer.UserId
        ),
        place_id = game.PlaceId,
        job_id = tostring(game.JobId or ""),
        in_lobby = inLobby,
        map_name = cachedWebPlaceName ~= "" and cachedWebPlaceName or tostring(game.PlaceId),
        hub_version = "BBP-WebRemote-2.0",
        running = {
            main = S.mainRunning == true,
            place = S.placeRunning == true,
            summer = S.summerRunning == true,
            webhook = S.webhookRunning == true,
            misc = S.miscRunning == true,
            events = S.eventsRunning == true,
            extras = S.extrasRunning == true,
        },
        equipped_units = eqOut,
        config = buildConfigPayload(),
        ack_ids = pendingWebAckIds,
    }

    ENV._AP_HTTP_INFLIGHT = (tonumber(ENV._AP_HTTP_INFLIGHT) or 0) + 1
    local okReq, res = pcall(function()
        return httpFn({
            Url = WEB_CONTROL_URL,
            Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = HttpService:JSONEncode(payload),
        })
    end)
    ENV._AP_HTTP_INFLIGHT = math.max(0, (tonumber(ENV._AP_HTTP_INFLIGHT) or 1) - 1)
    if not okReq or type(res) ~= "table" then
        return false
    end

    pendingWebAckIds = {}
    local rawBody = res.Body or res.body
    if type(rawBody) ~= "string" or #rawBody == 0 then
        return false
    end

    local okDec, decoded = pcall(function()
        return HttpService:JSONDecode(rawBody)
    end)
    if not okDec or type(decoded) ~= "table" or type(decoded.commands) ~= "table" then
        return false
    end

    local executedAny = false
    for _, cmd in ipairs(decoded.commands) do
        if type(cmd) == "table" and type(cmd.id) == "string" then
            if not executedWebCmdIds[cmd.id] then
                executedWebCmdIds[cmd.id] = true
                local cmdType = tostring(cmd.type or "")
                local cmdPayload = type(cmd.payload) == "table" and cmd.payload or {}
                if cmdType == "patch_config" then
                    pcall(applyWebPatch, cmdPayload)
                elseif cmdType == "import_config" then
                    local cfgObj = type(cmdPayload.config) == "table" and cmdPayload.config or cmdPayload
                    if applyLoadedPayload(cfgObj) then
                        if type(UI.applyTheme) == "function" then pcall(UI.applyTheme, metaCfg.Theme or "Purple") end
                        onConfigCommit()
                        repaintAll()
                        showMessage("Web: config imported")
                    end
                elseif cmdType == "quick_action" then
                    pcall(runWebQuickAction, tostring(cmdPayload.name or ""))
                end
                executedAny = true
            end
            table.insert(pendingWebAckIds, cmd.id)
        end
    end

    return executedAny
end

S.webThread = task.spawn(function()
    task.wait(1.0)
    while not S.disposed do
        local ranCmd = false
        pcall(function()
            ranCmd = sendWebHeartbeat()
        end)
        if ranCmd and not S.disposed then
            task.wait(0.25)
            pcall(sendWebHeartbeat)
        end
        task.wait(WEB_POLL_INTERVAL)
    end
end)

local function cleanup()
    if S.disposed then return end
    S.disposed = true
    table.clear(uiTasks)
    S.restartRevision += 1
    S.saveRevision += 1
    if AutoPlace then pcall(AutoPlace.Stop) end
    if AutoMain then pcall(AutoMain.Stop) end
    if AutoSummer then pcall(AutoSummer.Stop) end
    if AutoWebhook then pcall(AutoWebhook.Stop) end
    if AutoMisc then pcall(AutoMisc.Stop) end
    if AutoEvents then pcall(AutoEvents.Stop) end
    if AutoExtras then pcall(AutoExtras.Stop) end
    if S.bgThread then pcall(task.cancel, S.bgThread) end
    if S.slotThread then pcall(task.cancel, S.slotThread) end
    if S.webThread then pcall(task.cancel, S.webThread) end
    for _, conn in ipairs(connections) do pcall(function() conn:Disconnect() end) end
    table.clear(connections)
    for _, conn in ipairs(chipConnections) do pcall(function() conn:Disconnect() end) end
    table.clear(chipConnections)
    for _, conn in ipairs(spotRowConnections) do pcall(function() conn:Disconnect() end) end
    table.clear(spotRowConnections)
    clearDropdownSession()
    S.activeDropdown = nil
    for _, tween in pairs(tweens) do pcall(function() tween:Cancel() end) end
    table.clear(tweens)
    if root then pcall(function() root:Destroy() end) end
    if ENV._AP_UI_CLEANUP == cleanup then ENV._AP_UI_CLEANUP = nil end
end
ENV._AP_UI_CLEANUP = cleanup
addConnection(root.Destroying, cleanup)

local inMatch = AutoMain and type(AutoMain.IsLobby) == "function" and (not AutoMain.IsLobby()) or false
local startVisible = not (metaCfg.AutoHideMenu == true and inMatch)
if startVisible then
    setVisible(true)
else
    main.Visible = false
    UI.pill.Visible = true
end
task.spawn(function()
    local uri = resolveBrandLogo()
    if uri and not S.disposed then brandLogo.Image = uri end
end)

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

task.spawn(function()
    local okRef, errRef = xpcall(function()
        refreshCatalog()
        refreshHeader()
    end, debug.traceback)
    if not okRef then
        warn("[AP UI] startup refresh error:", errRef)
    end
end)

-- Auto-resume active toggles automatically on load (XT-style)
if metaCfg.AutoResume ~= false then
    task.delay(0.45, function()
        if not S.disposed then syncEnginesLive() end
    end)
end

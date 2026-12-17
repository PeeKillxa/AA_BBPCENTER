--[[
    AutoMisc.luau — Anime Adventures Misc, Rewards, Shops, Summon, Utility & Visuals Engine
    Handles:
      - Quests & Rewards: AutoTakeMissions, AutoTakeNpcDaily, AutoClaimQuests, AutoClaimBattlepass, AutoClaimDailyReward, AutoClaimLevelRewards
      - Codes: RedeemCode, RedeemAllCodes / AutoRedeemAllCodes
      - Shops & Summon: AutoBuyGoldShop, AutoSummon (banner, gems/ticket, StopOnMythic, UnitsWanted, OnlyWithPityGems), AutoSellUnits (rarities, KeepShiny)
      - Utility: AntiAFK, AutoReconnect
      - Graphics / Visuals: LowGraphics, HideOtherPlayers, HideUnitsEffects, DeleteMap, BlackScreen, FpsCap
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")

local LocalPlayer = Players.LocalPlayer
local LOBBY_PLACE_ID = 8304191830

local ENV = _G
do
    if type(getgenv) == "function" then
        local ok, g = pcall(getgenv)
        if ok and type(g) == "table" then ENV = g end
    end
end

local AutoMisc = {}

local KNOWN_CODES = {
    "HEAVENSSTADIUM", "MATCHMAKINGFIX1226",
    "UPDATESWORDSMITH", "SWORDSMITH", "SUMMER2026", "SUMMERHUNT",
    "RELEASE", "FREESTARR", "SUBTOBLAMSPOT", "SUBTOMOKEN",
}

local DEFAULT_CONFIG = {
    TickRate = 1.0,
    DryRun = false,

    -- Quests & Rewards
    AutoTakeMissions = false,
    AutoTakeNpcDaily = false,
    AutoClaimQuests = false,
    AutoClaimBattlepass = false,
    AutoClaimDailyReward = false,
    AutoClaimLevelRewards = false,
    AutoClaimHolidayCalendar = false,

    -- Gambler's Shop (Sacred Treasure -> Dungeon Key / Star Remnant / Capsule)
    AutoBuyGamblerShop = false,
    GamblerShopItems = { dungeon_key = true, star_remnant_limited_1 = true },
    KeepSacredTreasures = 0,

    -- Codes
    CodeInput = "",
    AutoRedeemAllCodes = false,

    -- Gold Shop
    GoldShopItems = {}, -- set of item ids -> true
    KeepGold = 0,
    AutoBuyGoldShop = false,

    -- Summon
    AutoSummon = false,
    SummonBanner = "Legacy", -- Legacy | MistyVillage | Summer2026 | EventClover
    SummonPer = "x10", -- x1 | x10
    UseTicketsFirst = true,
    StopOnMythic = true,
    HideSummonPopup = false,
    UnitsWanted = {}, -- set of unit ids -> true
    OnlyWithPityGems = false,
    SummonFrontMode = false, -- Leave active farm match back to lobby when wanted unit hits hourly front banner
    SummonLeaveModes = {},

    -- Auto Open Capsules (Stars / Event Capsules via use_item)
    AutoOpenCapsules = false,
    CapsuleOpenItems = {}, -- empty = all owned Stars capsules; or set of item ids -> true

    -- Auto Sell Units (on hatch / in bag)
    AutoSellUnits = false,
    AutoSellRarities = { Rare = true, Epic = true },
    KeepShiny = true,

    -- Auto Sell / Delete Skins (unique_items)
    AutoSellSkins = false,
    AutoSellSkinRarities = { Common = true, Rare = true, Epic = true },
    KeepOneSkin = true,

    -- Utility
    AntiAFK = false,
    AutoReconnect = false,

    -- Visuals / Graphics
    LowGraphics = false,
    HideOtherPlayers = false,
    HideUnitsEffects = false,
    DeleteMap = false,
    BlackScreen = false,
    FpsCap = 0,
}

local state = {
    running = false,
    thread = nil,
    cfg = nil,
    status = "Idle",
    lastError = nil,
    cachedData = nil,
    cachedSession = nil,
    nextQuestAt = 0,
    nextShopAt = 0,
    nextSummonAt = 0,
    nextSellAt = 0,
    nextSellSkinsAt = 0,
    rejectedSkinUuids = {},
    triedGoldShopSlot = {},
    nextVisualAt = 0,
    antiAfkConn = nil,
    reconnectConn = nil,
    blackGui = nil,
    lowGfxApplied = false,
    mapDeleted = false,
    summonStopped = false,
    summonBaselineOwned = nil,
    summonHooksInstalled = false,
    lobbyQuestsDone = false,
    questWaitSince = 0,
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
        RedeemQuest = r("redeem_quest"),
        AcceptNpcQuest = r("accept_npc_quest"),
        ClaimMission = r("request_claim_mission"),
        ClaimDailyMission = r("request_claim_dailymission"),
        ClaimBattlepass = r("claim_battlepass_rewards"),
        ClaimDailyReward = r("claim_daily_reward"),
        ClaimLevelRewards = r("claim_player_level_rewards"),
        ClaimHolidayCalendar = r("claim_christmas_calendar_reward"),
        GetHolidayCalendar = r("get_christmas_calendar_available_day"),
        RedeemCode = r("redeem_code"),
        BuyGoldShop = r("buy_gold_shop_item"),
        BuyGamblerShop = r("buy_madoka_shop_item"),
        UseItem = r("use_item"),
        BackToLobby = r("teleport_back_to_lobby"),
        BuyFromBanner = r("buy_from_banner"),
        SellUnits = r("sell_units"),
        SellSkins = r("sell_skins") or r("sell_unique_items"),
        DeleteUniqueItems = r("delete_unique_items"),
        DeleteUniqueItem = r("delete_unique_item") or r("sell_unique_item") or r("sell_skin"),
    }
end

local function loadGameData()
    if state.cachedData and state.cachedData.Loader then return state.cachedData end
    local out = {
        Loader = nil,
        Items = {},
        Units = {},
        Banners = {},
        WorldLevelOrder = {},
        Missions = {},
        Codes = {},
        QuestClassesCore = nil,
        GoldShopServiceClient = nil,
        SummonServiceClient = nil,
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
    out.Items = fetchData("Items") or {}
    out.Units = fetchData("Units") or {}
    out.Banners = fetchData("Banners") or {}
    out.WorldLevelOrder = fetchData("WorldLevelOrder") or {}
    out.Missions = fetchData("Missions") or {}
    out.Codes = fetchData("Codes") or {}

    if out.Loader then
        if type(out.Loader.load_core_service) == "function" then
            local okQ, qcc = pcall(out.Loader.load_core_service, nil, "QuestClassesCore")
            if okQ and type(qcc) == "table" then out.QuestClassesCore = qcc end
        end
        if type(out.Loader.load_client_service) == "function" then
            local okG, gsc = pcall(out.Loader.load_client_service, nil, "GoldShopServiceClient")
            if okG and type(gsc) == "table" then out.GoldShopServiceClient = gsc end
            local okS, ssc = pcall(out.Loader.load_client_service, nil, "SummonServiceClient")
            if okS and type(ssc) == "table" then out.SummonServiceClient = ssc end
            local okT, tmsc = pcall(out.Loader.load_client_service, nil, "TravellingMerchantServiceClient")
            if okT and type(tmsc) == "table" then out.TravellingMerchantServiceClient = tmsc end
            local okGui, guisc = pcall(out.Loader.load_client_service, nil, "GUIService")
            if okGui and type(guisc) == "table" then out.GUIService = guisc end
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
    for _, svc in ipairs({ data.GoldShopServiceClient, data.SummonServiceClient, data.TravellingMerchantServiceClient, data.GUIService }) do
        if type(svc) == "table" and type(svc.session) == "table" and svc.session.profile_data then
            state.cachedSession = svc.session
            return state.cachedSession
        end
    end
    return state.cachedSession
end

function AutoMisc.IsLobby()
    return game.PlaceId == LOBBY_PLACE_ID or workspace:FindFirstChild("_LOBBIES") ~= nil
end

function AutoMisc.GetCatalog()
    local data = loadGameData()
    local goldItems = {}
    local gsc = data.GoldShopServiceClient
    local goldSeen = {}
    if gsc and type(gsc.shop_items_for_sale) == "table" then
        for _, iid in pairs(gsc.shop_items_for_sale) do
            local id = type(iid) == "table" and (iid.id or iid.item_id) or tostring(iid)
            if id and not goldSeen[id] then
                goldSeen[id] = true
                local def = data.Items[id]
                table.insert(goldItems, { id = id, name = (type(def) == "table" and def.name) or id })
            end
        end
    end
    for _, fallbackId in ipairs({ "hxh_fish", "aot_fluid", "black_clover_stone", "dressrosa_grapes", "senzu_bean", "ramen_xp", "quirk_shard", "jjk_talisman2", "summon_ticket" }) do
        if data.Items[fallbackId] and not goldSeen[fallbackId] then
            goldSeen[fallbackId] = true
            table.insert(goldItems, { id = fallbackId, name = data.Items[fallbackId].name or fallbackId })
        end
    end
    table.sort(goldItems, function(a, b) return a.name < b.name end)

    local banners = {}
    for k, _ in pairs(data.Banners or {}) do
        table.insert(banners, tostring(k))
    end
    if #banners == 0 then
        banners = { "Legacy", "MistyVillage", "Summer2026", "EventClover" }
    end
    table.sort(banners)

    local wantedUnits = {}
    for uid, u in pairs(data.Units or {}) do
        if type(u) == "table" and (u.rarity == "Mythic" or u.rarity == "Secret") and u.name then
            table.insert(wantedUnits, {
                id = tostring(uid),
                name = tostring(u.name),
                rarity = u.rarity,
                model = u.model,
            })
        end
    end
    table.sort(wantedUnits, function(a, b) return a.name < b.name end)

    return {
        GoldShopItems = goldItems,
        Banners = banners,
        WantedUnits = wantedUnits,
        SellRarities = { "Common", "Rare", "Epic", "Legendary" },
        SellSkinRarities = { "Common", "Rare", "Epic", "Legendary", "Mythic", "Secret" },
    }
end

function AutoMisc.RedeemCode(code)
    local cleaned = tostring(code or ""):match("^%s*(.-)%s*$") or ""
    if cleaned == "" then return false, "Enter a code first" end
    local remotes = getRemotes()
    local ok, res = invokeRemote(remotes.RedeemCode, cleaned)
    state.status = ok and ("Code: " .. cleaned) or ("Err: " .. tostring(res))
    return ok, tostring(res or "Sent")
end

function AutoMisc.RedeemAllCodes()
    local data = loadGameData()
    local sess = getSession()
    local redeemed = (sess and sess.profile_data and sess.profile_data.redeemed_codes) or {}
    local remotes = getRemotes()
    local pool = {}
    if type(data.Codes) == "table" then
        for k, v in pairs(data.Codes) do
            local codeStr = type(k) == "string" and k or (type(v) == "table" and (v.code or v.id) or tostring(v))
            if type(codeStr) == "string" and codeStr ~= "" then
                table.insert(pool, codeStr)
            end
        end
    end
    for _, c in ipairs(KNOWN_CODES) do
        table.insert(pool, c)
    end

    local count = 0
    for _, c in ipairs(pool) do
        if not redeemed[c] and not redeemed[c:lower()] then
            invokeRemote(remotes.RedeemCode, c)
            count += 1
            task.wait(0.22)
        end
    end
    state.status = "Codes sent: " .. tostring(count)
    return true, state.status
end

local function ensureBlackScreen(show)
    if show and not state.blackGui then
        local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
        local parent = pg
        pcall(function()
            if type(gethui) == "function" then parent = gethui() end
        end)
        if not parent then return end
        local sg = Instance.new("ScreenGui")
        sg.Name = "BBP_BlackScreen"
        sg.DisplayOrder = 5
        sg.IgnoreGuiInset = true
        sg.ResetOnSpawn = false
        local bg = Instance.new("Frame")
        bg.BackgroundColor3 = Color3.new(0, 0, 0)
        bg.BorderSizePixel = 0
        bg.Size = UDim2.fromScale(1, 1)
        bg.Parent = sg
        local lbl = Instance.new("TextLabel")
        lbl.BackgroundTransparency = 1
        lbl.Size = UDim2.new(1, 0, 0, 32)
        lbl.Position = UDim2.new(0, 0, 0.5, -16)
        lbl.Font = Enum.Font.GothamBold
        lbl.TextSize = 14
        lbl.TextColor3 = Color3.fromRGB(140, 145, 165)
        lbl.Text = "BBP Center • Black Screen Active (toggle off in Misc -> Visuals)"
        lbl.Parent = bg
        sg.Parent = parent
        state.blackGui = sg
    elseif not show and state.blackGui then
        pcall(function() state.blackGui:Destroy() end)
        state.blackGui = nil
    end
end

function AutoMisc.ApplyVisuals(userCfg)
    local cfg = userCfg or state.cfg or DEFAULT_CONFIG
    pcall(function()
        ensureBlackScreen(cfg.BlackScreen == true)
        if type(setfpscap) == "function" and tonumber(cfg.FpsCap) and cfg.FpsCap > 0 then
            setfpscap(math.clamp(math.floor(cfg.FpsCap), 10, 240))
        end

        if cfg.LowGraphics and not state.lowGfxApplied then
            state.lowGfxApplied = true
            Lighting.GlobalShadows = false
            Lighting.FogEnd = 1e6
            for _, d in ipairs(workspace:GetDescendants()) do
                if d:IsA("BasePart") then
                    d.Material = Enum.Material.SmoothPlastic
                    d.CastShadow = false
                elseif d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Smoke") or d:IsA("Fire") or d:IsA("Sparkles") then
                    d.Enabled = false
                end
            end
        elseif not cfg.LowGraphics then
            state.lowGfxApplied = false
        end

        if cfg.HideOtherPlayers then
            for _, p in ipairs(Players:GetPlayers()) do
                if p ~= LocalPlayer and p.Character then
                    for _, d in ipairs(p.Character:GetDescendants()) do
                        if d:IsA("BasePart") or d:IsA("Decal") then
                            d.LocalTransparencyModifier = 1
                        end
                    end
                end
            end
        end

        if cfg.HideUnitsEffects then
            local units = workspace:FindFirstChild("_UNITS")
            if units then
                for _, d in ipairs(units:GetDescendants()) do
                    if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam") then
                        d.Enabled = false
                    end
                end
            end
        end

        if cfg.DeleteMap and not state.mapDeleted then
            state.mapDeleted = true
            local maps = workspace:FindFirstChild("_MAPS")
            if maps then
                for _, d in ipairs(maps:GetDescendants()) do
                    if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
                        d.LocalTransparencyModifier = 1
                        d.CanCollide = false
                    end
                end
            end
        elseif not cfg.DeleteMap then
            state.mapDeleted = false
        end
    end)
end

local function stepUtility(cfg)
    if cfg.AntiAFK and not state.antiAfkConn and LocalPlayer then
        local okVU, vu = pcall(function() return game:GetService("VirtualUser") end)
        state.antiAfkConn = LocalPlayer.Idled:Connect(function()
            if okVU and vu then
                pcall(function()
                    vu:CaptureController()
                    vu:ClickButton2(Vector2.new())
                end)
            end
        end)
    elseif not cfg.AntiAFK and state.antiAfkConn then
        pcall(function() state.antiAfkConn:Disconnect() end)
        state.antiAfkConn = nil
    end

    if cfg.AutoReconnect and not state.reconnectConn then
        state.reconnectConn = GuiService.ErrorMessageChanged:Connect(function()
            task.delay(4, function()
                pcall(function()
                    TeleportService:Teleport(game.PlaceId, LocalPlayer)
                end)
            end)
        end)
    elseif not cfg.AutoReconnect and state.reconnectConn then
        pcall(function() state.reconnectConn:Disconnect() end)
        state.reconnectConn = nil
    end
end

local QUEST_CFG_KEYS = {
    "AutoTakeMissions",
    "AutoTakeNpcDaily",
    "AutoClaimQuests",
    "AutoClaimBattlepass",
    "AutoClaimDailyReward",
    "AutoClaimLevelRewards",
}

local function hasAnyQuestTask(cfg)
    if type(cfg) ~= "table" then return false end
    for _, k in ipairs(QUEST_CFG_KEYS) do
        if cfg[k] == true then return true end
    end
    return false
end

local function updateQuestGateFlag(cfg)
    local pending = AutoMisc.IsLobby() and hasAnyQuestTask(cfg) and (not state.lobbyQuestsDone)
    ENV._AMISC_QUESTS_PENDING = pending
    return pending
end

local function stepQuests(cfg, remotes)
    if not hasAnyQuestTask(cfg) then
        ENV._AMISC_QUESTS_PENDING = false
        return
    end
    if state.lobbyQuestsDone then
        ENV._AMISC_QUESTS_PENDING = false
        return
    end

    ENV._AMISC_QUESTS_PENDING = true
    local data = loadGameData()
    local sess = getSession()
    local qpd = sess and sess.quest_handler and sess.quest_handler.quest_profile_data
    if not qpd then
        if state.questWaitSince == 0 then
            state.questWaitSince = os.clock()
        end
        if os.clock() - state.questWaitSince < 8.0 then
            state.status = "Waiting for Quest Data..."
            return
        end
    end

    local quests = (qpd and type(qpd.quests) == "table") and qpd.quests or {}

    local function questCall(remote, ...)
        local ok, res = invokeRemote(remote, ...)
        if res == "rate_limited" then return false end
        return ok
    end

    if cfg.AutoTakeMissions and not cfg.DryRun then
        state.status = "Claim/Take Missions"
        if remotes.ClaimDailyMission then
            if not questCall(remotes.ClaimDailyMission) and os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then
                state.nextQuestAt = os.clock() + 8.0
                return
            end
        end
        if remotes.ClaimMission then
            local profMissions = sess and sess.profile_data and (sess.profile_data.missions or sess.profile_data.mission_data)
            if type(profMissions) == "table" then
                for mid in pairs(profMissions) do
                    if not questCall(remotes.ClaimMission, mid) and os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then
                        state.nextQuestAt = os.clock() + 8.0
                        return
                    end
                end
            else
                if not questCall(remotes.ClaimMission) and os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then
                    state.nextQuestAt = os.clock() + 8.0
                    return
                end
            end
        end
    end

    if cfg.AutoTakeNpcDaily then
        local activeById = {}
        for _, q in pairs(quests) do
            local qid = type(q) == "table" and (q.quest_id or (type(q.quest_info) == "table" and q.quest_info.id))
            if qid then activeById[qid] = true end
        end
        local dailyEv = data.WorldLevelOrder and data.WorldLevelOrder.CURRENT_DAILY_EVENT_QUESTS
        if type(dailyEv) == "table" then
            for qid, en in pairs(dailyEv) do
                if en and not activeById[qid] and not cfg.DryRun then
                    state.status = "Accept NPC Quest: " .. tostring(qid)
                    if not questCall(remotes.AcceptNpcQuest, qid) and os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then
                        state.nextQuestAt = os.clock() + 8.0
                        return
                    end
                end
            end
        end
    end

    if cfg.AutoClaimQuests and sess and data.QuestClassesCore and type(data.QuestClassesCore.is_quest_complete) == "function" then
        for uuid, q in pairs(quests) do
            local okComp, comp = pcall(data.QuestClassesCore.is_quest_complete, sess, q)
            if okComp and comp == true and not cfg.DryRun then
                state.status = "Claim Quest"
                if not questCall(remotes.RedeemQuest, uuid) and os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then
                    state.nextQuestAt = os.clock() + 8.0
                    return
                end
            end
        end
    end

    if cfg.AutoClaimDailyReward and not cfg.DryRun then
        state.status = "Claim Daily Reward"
        if not questCall(remotes.ClaimDailyReward) and os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then
            state.nextQuestAt = os.clock() + 8.0
            return
        end
    end
    if cfg.AutoClaimBattlepass and not cfg.DryRun then
        state.status = "Claim Battlepass"
        if not questCall(remotes.ClaimBattlepass) and os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then
            state.nextQuestAt = os.clock() + 8.0
            return
        end
    end
    if cfg.AutoClaimLevelRewards and not cfg.DryRun then
        state.status = "Claim Level Rewards"
        if not questCall(remotes.ClaimLevelRewards) and os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then
            state.nextQuestAt = os.clock() + 8.0
            return
        end
    end
    if cfg.AutoClaimHolidayCalendar and not cfg.DryRun and remotes.ClaimHolidayCalendar then
        state.status = "Claim Holiday Calendar"
        if not questCall(remotes.ClaimHolidayCalendar) and os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then
            state.nextQuestAt = os.clock() + 8.0
            return
        end
    end

    task.wait(0.35)
    state.lobbyQuestsDone = true
    state.questWaitSince = 0
    ENV._AMISC_QUESTS_PENDING = false
    state.status = "Quests Done (Ready to Farm)"
end

local function stepGoldShop(cfg, remotes)
    if not cfg.AutoBuyGoldShop or os.clock() < state.nextShopAt then return end
    if os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then return end
    state.nextShopAt = os.clock() + 10.0
    local data = loadGameData()
    local gsc = data.GoldShopServiceClient
    if not gsc or type(gsc.shop_items_for_sale) ~= "table" then return end
    local st = LocalPlayer and LocalPlayer:FindFirstChild("_stats")
    local gold = tonumber(st and readValue(st, "gold_amount", 0)) or 0
    local keepGold = tonumber(cfg.KeepGold) or 0
    if gold <= keepGold then return end

    local now = os.clock()
    for slotKey, entry in pairs(gsc.shop_items_for_sale) do
        local iid = type(entry) == "table" and (entry.id or entry.item_id) or tostring(entry)
        local keyStr = tostring(slotKey)
        local triedAt = state.triedGoldShopSlot[keyStr]
        if iid and type(cfg.GoldShopItems) == "table" and cfg.GoldShopItems[iid] == true
            and not (triedAt and (now - triedAt) < 120) then
            local cost = type(entry) == "table" and (tonumber(entry.gold_cost or entry.cost or 0) or 0) or 0
            if gold - cost >= keepGold and not cfg.DryRun then
                state.status = "Gold Shop: " .. iid
                state.triedGoldShopSlot[keyStr] = os.clock()
                local okB, resB = invokeRemote(remotes.BuyGoldShop, type(slotKey) == "string" and slotKey or iid, "1")
                if resB == "rate_limited" then
                    state.triedGoldShopSlot[keyStr] = nil
                    state.nextShopAt = os.clock() + 8.0
                    return
                end
                if okB then
                    gold -= cost
                end
            end
        end
    end
end

local function checkUnitStopMatch(unitOrId)
    local cfg = state.cfg
    if not cfg or not cfg.AutoSummon or not cfg.StopOnMythic or state.summonStopped then
        return false
    end
    local unitId = nil
    if type(unitOrId) == "table" then
        unitId = unitOrId.unit_id or unitOrId.id
    elseif type(unitOrId) == "string" then
        unitId = unitOrId
    end
    if not unitId or unitId == "" then return false end

    local data = loadGameData()
    local def = data.Units[unitId]
    if type(def) ~= "table" then return false end
    local rar = tostring(def.rarity or "")
    local wanted = type(cfg.UnitsWanted) == "table" and cfg.UnitsWanted or {}
    local hasWanted = next(wanted) ~= nil
    local hit = (hasWanted and wanted[unitId] == true)
        or (not hasWanted and (rar == "Mythic" or rar == "Secret"))
    if hit then
        local name = tostring(def.name or unitId)
        state.summonStopped = true
        state.status = "Summon: Hit " .. name .. " (" .. rar .. ")"
        if type(AutoMisc.OnSummonStopped) == "function" then
            task.spawn(AutoMisc.OnSummonStopped, name, rar, unitId)
        end
        return true
    end
    return false
end

local function checkUuidListForStop(ssc, uuidList)
    if type(uuidList) ~= "table" then return false end
    local sess = (ssc and ssc.session) or getSession()
    local col = sess and sess.collection
    local owned = col and col.collection_profile_data and col.collection_profile_data.owned_units
    for _, v in pairs(uuidList) do
        local u = nil
        if type(v) == "table" then
            u = v
        elseif type(v) == "string" then
            if col and type(col.get_unit_by_uuid) == "function" then
                local okU, got = pcall(col.get_unit_by_uuid, col, v)
                if okU and type(got) == "table" then u = got end
            end
            if not u and type(owned) == "table" then u = owned[v] end
        end
        if u and checkUnitStopMatch(u) then
            return true
        end
    end
    return false
end

local function installSummonHooks()
    local data = loadGameData()
    local ssc = data.SummonServiceClient
    if type(ssc) ~= "table" then return end

    local orig = ENV._AMISC_ORIG_SUMMON
    if type(orig) ~= "table" or orig.target ~= ssc then
        orig = {
            target = ssc,
            on_show_hatch_effect = ssc.on_show_hatch_effect,
            on_show_item_hatch_effect = ssc.on_show_item_hatch_effect,
            show_unit_and_item_rewards = ssc.show_unit_and_item_rewards,
            on_units_hatched_through_banner = ssc.on_units_hatched_through_banner,
        }
        ENV._AMISC_ORIG_SUMMON = orig
    end

    if state.summonHooksInstalled then return end
    state.summonHooksInstalled = true

    if type(orig.on_show_hatch_effect) == "function" then
        ssc.on_show_hatch_effect = function(a1, a2, a3, a4, a5)
            pcall(checkUnitStopMatch, a3)
            pcall(checkUnitStopMatch, a1)
            if state.cfg and state.cfg.HideSummonPopup == true then
                return
            end
            return orig.on_show_hatch_effect(a1, a2, a3, a4, a5)
        end
    end

    if type(orig.on_show_item_hatch_effect) == "function" then
        ssc.on_show_item_hatch_effect = function(a1, a2, a3, a4, a5)
            if state.cfg and state.cfg.HideSummonPopup == true then
                return
            end
            return orig.on_show_item_hatch_effect(a1, a2, a3, a4, a5)
        end
    end

    if type(orig.show_unit_and_item_rewards) == "function" then
        ssc.show_unit_and_item_rewards = function(a1, a2, a3, a4, a5, a6)
            pcall(checkUuidListForStop, ssc, a2)
            if state.cfg and state.cfg.HideSummonPopup == true then
                if type(a6) == "table" and a6._hatched_through_banner and type(a2) == "table" and #a2 > 0 then
                    if type(orig.on_units_hatched_through_banner) == "function" then
                        pcall(orig.on_units_hatched_through_banner, a2, a6.celestial_compass_unit)
                    end
                end
                return
            end
            return orig.show_unit_and_item_rewards(a1, a2, a3, a4, a5, a6)
        end
    end

    if type(orig.on_units_hatched_through_banner) == "function" then
        ssc.on_units_hatched_through_banner = function(a1, a2)
            pcall(checkUuidListForStop, ssc, a1)
            return orig.on_units_hatched_through_banner(a1, a2)
        end
    end
end

local function removeSummonHooks()
    state.summonHooksInstalled = false
    local orig = ENV._AMISC_ORIG_SUMMON
    if type(orig) == "table" and type(orig.target) == "table" then
        local ssc = orig.target
        if orig.on_show_hatch_effect then ssc.on_show_hatch_effect = orig.on_show_hatch_effect end
        if orig.on_show_item_hatch_effect then ssc.on_show_item_hatch_effect = orig.on_show_item_hatch_effect end
        if orig.show_unit_and_item_rewards then ssc.show_unit_and_item_rewards = orig.show_unit_and_item_rewards end
        if orig.on_units_hatched_through_banner then ssc.on_units_hatched_through_banner = orig.on_units_hatched_through_banner end
    end
end

local function stepSummon(cfg, remotes)
    if cfg.AutoSummon or cfg.HideSummonPopup then
        installSummonHooks()
    end
    if not cfg.AutoSummon then
        state.summonStopped = false
        state.summonBaselineOwned = nil
        return
    end
    if state.summonStopped or os.clock() < state.nextSummonAt then return end
    state.nextSummonAt = os.clock() + 1.4

    local data = loadGameData()
    local sess = getSession()
    local col = sess and sess.collection and sess.collection.collection_profile_data
    local ownedUnits = col and type(col.owned_units) == "table" and col.owned_units or nil

    -- Snapshot baseline on first AutoSummon tick, and check any newly arrived units before pulling again
    if ownedUnits then
        if not state.summonBaselineOwned then
            state.summonBaselineOwned = {}
            for uuid in pairs(ownedUnits) do state.summonBaselineOwned[uuid] = true end
        elseif cfg.StopOnMythic then
            for uuid, u in pairs(ownedUnits) do
                if not state.summonBaselineOwned[uuid] then
                    state.summonBaselineOwned[uuid] = true
                    if checkUnitStopMatch(u) then
                        return
                    end
                end
            end
        end
    end
    if state.summonStopped then return end

    local st = LocalPlayer and LocalPlayer:FindFirstChild("_stats")
    local gems = tonumber(st and readValue(st, "gem_amount", 0)) or 0
    local normItems = (sess and sess.profile_data and sess.profile_data.inventory and sess.profile_data.inventory.normal_items) or {}
    local tickets = tonumber(normItems.summon_ticket) or 0

    local banner = tostring(cfg.SummonBanner or "Legacy")
    local bannerDef = type(data.Banners) == "table" and data.Banners[banner] or nil
    local allowsTicket = not (type(bannerDef) == "table" and bannerDef._no_summon_ticket == true)

    local cost1 = 50
    local balance = gems
    if type(bannerDef) == "table" and type(bannerDef.resource_cost) == "table" then
        local resId = tostring(bannerDef.resource_cost.id or "")
        cost1 = tonumber(bannerDef.resource_cost.amount) or 50
        local resAmt = tonumber(st and readValue(st, "_resource" .. resId, 0)) or 0
        if bannerDef._hide_gems == true then
            balance = resAmt
        else
            balance = resAmt + gems
        end
    elseif type(bannerDef) == "table" and type(bannerDef.item_cost) == "table" then
        local itemId = tostring(bannerDef.item_cost.item_id or "")
        cost1 = tonumber(bannerDef.item_cost.amount) or 50
        balance = tonumber(normItems[itemId]) or 0
    else
        cost1 = tonumber(type(bannerDef) == "table" and bannerDef.gem_cost) or 50
        balance = gems
    end
    local cost10 = cost1 * 10

    local want10 = (cfg.SummonPer ~= "x1")
    local mode = want10 and "gems10" or "gems"
    if allowsTicket and cfg.UseTicketsFirst and tickets > 0 then
        mode = (not want10 or tickets < 10) and "ticket" or "ticket10"
    else
        if cfg.OnlyWithPityGems then
            local pityPulls = tonumber(type(bannerDef) == "table" and (bannerDef._show_mythic_pity or bannerDef._show_featured_pity)) or 400
            if balance < pityPulls * cost1 then
                return
            end
        end
        if mode == "gems10" and balance < cost10 then
            if balance >= cost1 then mode = "gems" else return end
        elseif mode == "gems" and balance < cost1 then
            return
        end
    end

    state.status = "Summon: " .. banner .. " (" .. mode .. ")"
    if not cfg.DryRun then
        invokeRemote(remotes.BuyFromBanner, banner, mode)
        if cfg.StopOnMythic and ownedUnits and state.summonBaselineOwned then
            task.wait(0.25)
            for uuid, u in pairs(ownedUnits) do
                if not state.summonBaselineOwned[uuid] then
                    state.summonBaselineOwned[uuid] = true
                    if checkUnitStopMatch(u) then
                        break
                    end
                end
            end
        end
    end
end

local function stepSellUnits(cfg, remotes)
    if not cfg.AutoSellUnits or os.clock() < state.nextSellAt then return end
    state.nextSellAt = os.clock() + 4.0
    local data = loadGameData()
    local sess = getSession()
    local col = sess and sess.collection and sess.collection.collection_profile_data
    if not col or type(col.owned_units) ~= "table" then return end

    local eqSet = {}
    for _, uuid in pairs(col.equipped_units or {}) do eqSet[uuid] = true end
    local rarities = type(cfg.AutoSellRarities) == "table" and cfg.AutoSellRarities or {}
    local toSell = {}
    for uuid, u in pairs(col.owned_units) do
        if type(u) == "table" and not eqSet[uuid] and not u.locked then
            local def = u.unit_id and data.Units[u.unit_id]
            local rar = type(def) == "table" and tostring(def.rarity or "") or ""
            if rarities[rar] == true and not (cfg.KeepShiny and u.shiny == true) then
                table.insert(toSell, uuid)
                if #toSell >= 30 then break end
            end
        end
    end
    if #toSell > 0 and not cfg.DryRun then
        state.status = "Sell Units (" .. #toSell .. ")"
        local okS, resS = invokeRemote(remotes.SellUnits, toSell)
        if not okS or resS == false or type(resS) == "string" then
            state.nextSellAt = os.clock() + 10.0
        end
    end
end

local function stepSellSkins(cfg, remotes)
    if not cfg.AutoSellSkins or os.clock() < state.nextSellSkinsAt then return end
    if os.clock() < (tonumber(ENV._AA_RATE_LIMIT_UNTIL) or 0) then return end
    state.nextSellSkinsAt = os.clock() + 3.0

    local data = loadGameData()
    local sess = getSession()
    local inv = sess and sess.inventory and sess.inventory.inventory_profile_data
    local uniqueItems = inv and inv.unique_items
    if type(uniqueItems) ~= "table" then return end

    local equippedSkinUuids = {}
    local eqSkins = sess and sess.profile_data and sess.profile_data.equipped_skins
    if type(eqSkins) == "table" then
        for _, v in pairs(eqSkins) do
            if type(v) == "string" and v ~= "" then
                equippedSkinUuids[v] = true
            end
        end
    end
    local col = sess and sess.collection and sess.collection.collection_profile_data
    if type(col) == "table" and type(col.owned_units) == "table" then
        for _, u in pairs(col.owned_units) do
            if type(u) == "table" then
                for _, key in ipairs({ "skin", "skin_uuid", "equipped_skin", "cosmetic" }) do
                    local v = u[key]
                    if type(v) == "string" and v ~= "" then
                        equippedSkinUuids[v] = true
                    end
                end
            end
        end
    end

    local rarities = type(cfg.AutoSellSkinRarities) == "table" and cfg.AutoSellSkinRarities or {}
    local hasRarityFilter = next(rarities) ~= nil
    local keepOne = cfg.KeepOneSkin ~= false

    local byItemId = {}
    local protectedByItemId = {}
    local now = os.clock()
    for key, item in pairs(uniqueItems) do
        if type(item) == "table" then
            local itemId = item.item_id or item.id
            local uuid = tostring(item.uuid or key or "")
            local isValidUuid = uuid ~= "" and uuid:find("%x%x%x%x") ~= nil
            local rejAt = state.rejectedSkinUuids[uuid]
            if itemId and isValidUuid and not (rejAt and (now - rejAt) < 120) then
                local def = data.Items[itemId]
                local grp = type(def) == "table" and tostring(def.item_group or def.group or def.category or ""):lower() or ""
                local udata = type(item._unique_item_data) == "table" and item._unique_item_data or nil
                local isSkin = grp == "skins" or grp == "skin"
                    or (type(def) == "table" and (def.is_skin == true or def.skin_unit ~= nil or def.skin_id ~= nil))
                    or (udata ~= nil and udata._unique_skin_data ~= nil)
                if isSkin then
                    local isProtected = equippedSkinUuids[uuid] == true
                        or item.locked == true
                        or item.is_locked == true
                        or item.favorited == true
                        or item.favorite == true
                        or item.equipped == true
                        or (type(def) == "table" and (def.cannot_delete == true or def.undeletable == true))
                        or (udata ~= nil and (udata._e ~= nil or udata.equipped_on ~= nil or udata.unit_uuid ~= nil or udata.locked == true))
                    if isProtected then
                        protectedByItemId[itemId] = (protectedByItemId[itemId] or 0) + 1
                    else
                        local rar = type(def) == "table" and tostring(def.rarity or "") or ""
                        local rarMatch = (hasRarityFilter and rarities[rar] == true)
                            or (not hasRarityFilter and keepOne)
                        if rarMatch then
                            local bucket = byItemId[itemId]
                            if not bucket then
                                bucket = {}
                                byItemId[itemId] = bucket
                            end
                            table.insert(bucket, uuid)
                        end
                    end
                end
            end
        end
    end

    local toSell = {}
    for itemId, uuids in pairs(byItemId) do
        table.sort(uuids)
        local startIdx = (keepOne and (protectedByItemId[itemId] or 0) == 0) and 2 or 1
        for i = startIdx, #uuids do
            table.insert(toSell, uuids[i])
            if #toSell >= 50 then break end
        end
        if #toSell >= 50 then break end
    end

    if #toSell > 0 and not cfg.DryRun then
        state.status = "Sell Skins (" .. #toSell .. ")"
        local delRemote = remotes.DeleteUniqueItems or remotes.SellSkins
        local hitRateLimit = false
        if delRemote then
            local ok, res = invokeRemote(delRemote, toSell)
            if res == "rate_limited" then
                hitRateLimit = true
            elseif (not ok or res == false or type(res) == "string") and #toSell > 1 then
                -- Rate-safe fallback: test at most 2 chunks of 10 (and at most 5 single probes) per tick
                local singleProbes = 0
                local chunksTried = 0
                for cStart = 1, #toSell, 10 do
                    if chunksTried >= 2 or hitRateLimit then break end
                    chunksTried += 1
                    local chunk = {}
                    for idx = cStart, math.min(cStart + 9, #toSell) do
                        table.insert(chunk, toSell[idx])
                    end
                    local okC, resC = invokeRemote(delRemote, chunk)
                    if resC == "rate_limited" then
                        hitRateLimit = true
                        break
                    end
                    if not okC or resC == false or type(resC) == "string" then
                        for _, oneUuid in ipairs(chunk) do
                            if singleProbes >= 5 or hitRateLimit then break end
                            singleProbes += 1
                            local ok1, res1 = invokeRemote(delRemote, { oneUuid })
                            if res1 == "rate_limited" then
                                hitRateLimit = true
                                break
                            end
                            if not ok1 or res1 == false or type(res1) == "string" then
                                state.rejectedSkinUuids[oneUuid] = os.clock()
                            end
                        end
                    end
                end
            elseif not ok or res == false or type(res) == "string" then
                state.rejectedSkinUuids[toSell[1]] = os.clock()
            end
        elseif remotes.DeleteUniqueItem then
            for i = 1, math.min(5, #toSell) do
                local oneUuid = toSell[i]
                local ok1, res1 = invokeRemote(remotes.DeleteUniqueItem, oneUuid)
                if res1 == "rate_limited" then
                    hitRateLimit = true
                    break
                end
                if not ok1 or res1 == false or type(res1) == "string" then
                    state.rejectedSkinUuids[oneUuid] = os.clock()
                end
            end
        end
        if hitRateLimit then
            state.nextSellSkinsAt = os.clock() + 8.0
        elseif #toSell >= 50 then
            state.nextSellSkinsAt = os.clock() + 2.0
        end
    end
end

local function stepGamblerShop(cfg, remotes)
    if not cfg.AutoBuyGamblerShop or cfg.DryRun then return end
    if not remotes.BuyGamblerShop then return end
    if os.clock() < (state.nextGamblerAt or 0) then return end
    state.nextGamblerAt = os.clock() + 8.0

    local data = loadGameData()
    local sess = getSession()
    local madoka = data.Loader and type(data.Loader.load_client_service) == "function"
        and select(2, pcall(data.Loader.load_client_service, nil, "MadokaShopServiceClient")) or nil
    local items = (type(madoka) == "table" and type(madoka.shop_items_for_sale) == "table") and madoka.shop_items_for_sale or nil
    if not items then return end

    local norm = sess and sess.profile_data and sess.profile_data.inventory and sess.profile_data.inventory.normal_items or {}
    local wheels = tonumber(norm.shibuya_wheel) or 0
    local keep = math.max(0, math.floor(tonumber(cfg.KeepSacredTreasures) or 0))
    local wanted = type(cfg.GamblerShopItems) == "table" and cfg.GamblerShopItems or {}
    local anyWanted = next(wanted) ~= nil

    state.triedGamblerSlot = state.triedGamblerSlot or {}
    for slotKey, entry in pairs(items) do
        if type(entry) == "table" and not state.triedGamblerSlot[slotKey] then
            local id = tostring(entry.id or slotKey)
            local want = (not anyWanted) or wanted[slotKey] == true or wanted[id] == true
            local cost = type(entry.item_cost) == "table" and (tonumber(entry.item_cost.amount) or 0) or 0
            local stock = tonumber(entry.stock) or 1
            if want and stock > 0 and cost > 0 and (wheels - cost) >= keep then
                state.status = "Gambler Shop: Buy " .. id
                local ok = invokeRemote(remotes.BuyGamblerShop, slotKey)
                state.triedGamblerSlot[slotKey] = true
                if ok then
                    state.nextGamblerAt = os.clock() + 1.5
                    return
                end
            end
        end
    end
end

local function stepOpenCapsules(cfg, remotes)
    if not cfg.AutoOpenCapsules or cfg.DryRun or not remotes.UseItem then return end
    if os.clock() < (state.nextCapsuleAt or 0) then return end
    state.nextCapsuleAt = os.clock() + 4.0

    local data = loadGameData()
    local sess = getSession()
    local norm = sess and sess.profile_data and sess.profile_data.inventory and sess.profile_data.inventory.normal_items or nil
    if type(norm) ~= "table" then return end
    local wanted = type(cfg.CapsuleOpenItems) == "table" and cfg.CapsuleOpenItems or {}
    local anyWanted = next(wanted) ~= nil

    for itemId, qty in pairs(norm) do
        local cnt = tonumber(qty) or 0
        if cnt > 0 then
            local def = data.Items and data.Items[itemId]
            local isCap = (type(def) == "table" and (def.item_group == "Stars" or tostring(def.name or ""):lower():find("capsule", 1, true) ~= nil))
                or tostring(itemId):lower():find("capsule", 1, true) ~= nil
            local want = isCap and ((not anyWanted) or wanted[itemId] == true or (type(def) == "table" and def.name and wanted[def.name] == true))
            if want then
                state.status = "Open Capsule: " .. tostring(type(def) == "table" and def.name or itemId) .. " (x" .. tostring(cnt) .. ")"
                invokeRemote(remotes.UseItem, itemId, { use10 = false, use_all = true })
                state.nextCapsuleAt = os.clock() + 2.0
                return
            end
        end
    end
end

local function stepBannerLeaveWatch(cfg, remotes)
    if not cfg.SummonFrontMode or cfg.DryRun or not remotes.BackToLobby then return end
    if AutoMisc.IsLobby() then return end
    if os.clock() < (state.nextBannerWatchAt or 0) then return end
    state.nextBannerWatchAt = os.clock() + 20.0

    local wanted = type(cfg.UnitsWanted) == "table" and cfg.UnitsWanted or {}
    if next(wanted) == nil then return end
    local data = loadGameData()
    local ssc = data.SummonServiceClient
    local curBanners = type(ssc) == "table" and (ssc.current_banners or ssc.banners or ssc.banner_data) or nil
    if type(curBanners) ~= "table" then return end

    local hitWanted = false
    for _, b in pairs(curBanners) do
        if type(b) == "table" then
            for _, field in ipairs({ b.featured, b.front, b.mythic, b.unit, b.units }) do
                if type(field) == "string" and wanted[field] then hitWanted = true; break
                elseif type(field) == "table" then
                    for k, v in pairs(field) do
                        if (type(v) == "string" and wanted[v]) or wanted[k] then hitWanted = true; break end
                    end
                end
                if hitWanted then break end
            end
        end
        if hitWanted then break end
    end
    if hitWanted then
        state.status = "Wanted Unit On Banner -> Lobby!"
        invokeRemote(remotes.BackToLobby)
    end
end

function AutoMisc.Step(userCfg)
    local cfg = userCfg and mergeConfig(userCfg) or state.cfg or DEFAULT_CONFIG
    local remotes = getRemotes()
    stepUtility(cfg)
    AutoMisc.ApplyVisuals(cfg)
    if AutoMisc.IsLobby() then
        stepQuests(cfg, remotes)
        stepGoldShop(cfg, remotes)
        stepGamblerShop(cfg, remotes)
        stepOpenCapsules(cfg, remotes)
        stepSummon(cfg, remotes)
        stepSellUnits(cfg, remotes)
        stepSellSkins(cfg, remotes)
    else
        stepBannerLeaveWatch(cfg, remotes)
        state.lobbyQuestsDone = false
        state.questWaitSince = 0
        state.triedGoldShopSlot = {}
        state.triedGamblerSlot = {}
        ENV._AMISC_QUESTS_PENDING = false
    end
end

function AutoMisc.AreLobbyQuestsPending()
    return ENV._AMISC_QUESTS_PENDING == true
end

function AutoMisc.SetConfig(userCfg)
    local prevCfg = state.cfg
    local prevAutoSummon = prevCfg and prevCfg.AutoSummon == true
    state.cfg = mergeConfig(userCfg)
    if state.cfg.AutoSummon and not prevAutoSummon then
        state.summonStopped = false
        state.summonBaselineOwned = nil
    elseif not state.cfg.AutoSummon then
        state.summonStopped = false
        state.summonBaselineOwned = nil
    end
    -- Re-run 1-shot lobby sweep only if a quest/reward toggle was newly enabled
    if prevCfg then
        for _, k in ipairs(QUEST_CFG_KEYS) do
            if state.cfg[k] == true and prevCfg[k] ~= true then
                state.lobbyQuestsDone = false
                state.questWaitSince = 0
                break
            end
        end
    end
    updateQuestGateFlag(state.cfg)
    if state.cfg.AutoSummon or state.cfg.HideSummonPopup then
        installSummonHooks()
    end
    AutoMisc.ApplyVisuals(state.cfg)
    return state.cfg
end

function AutoMisc.Start(userCfg)
    AutoMisc.Stop()
    state.cfg = mergeConfig(userCfg)
    state.summonStopped = false
    state.summonBaselineOwned = nil
    state.lobbyQuestsDone = false
    state.questWaitSince = 0
    updateQuestGateFlag(state.cfg)
    if state.cfg.AutoSummon or state.cfg.HideSummonPopup then
        installSummonHooks()
    end
    state.running = true
    state.status = "Misc Active"
    state.thread = task.spawn(function()
        while state.running do
            local activeCfg = state.cfg or DEFAULT_CONFIG
            local ok, err = pcall(AutoMisc.Step, activeCfg)
            if not ok then
                state.lastError = tostring(err)
                warn("[AutoMisc]", err)
            end
            task.wait(math.max(0.25, tonumber(activeCfg.TickRate) or 1.0))
        end
    end)
    return AutoMisc
end

function AutoMisc.Stop()
    state.running = false
    state.status = "Idle"
    state.summonStopped = false
    state.summonBaselineOwned = nil
    state.questWaitSince = 0
    ENV._AMISC_QUESTS_PENDING = false
    removeSummonHooks()
    ensureBlackScreen(false)
    if state.thread then
        pcall(task.cancel, state.thread)
        state.thread = nil
    end
    if state.antiAfkConn then
        pcall(function() state.antiAfkConn:Disconnect() end)
        state.antiAfkConn = nil
    end
    if state.reconnectConn then
        pcall(function() state.reconnectConn:Disconnect() end)
        state.reconnectConn = nil
    end
end

if type(ENV) == "table" then
    ENV._AMISC_ENGINE = AutoMisc
end

return AutoMisc

--[[
    APL_Engine.luau — BBP Center Automation Core for Anime Pixel Legends (UPD3+)
    Verified against live client modules (ReplicatedStorage.Shared / Client / Remotes).
    STRICTLY avoids honeypot/admin remotes (GiveGems, AddCurrency, GiveReward, GiveUnit, UnlockAll, Admin*).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local VirtualUser = game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait()

local ENV = _G
do
    if type(getgenv) == "function" then
        local ok, g = pcall(getgenv)
        if ok and type(g) == "table" then ENV = g end
    end
end

local APL = {}

local AA_APL_GAME_ID = 10774764208
local AA_APL_PLACE_ID = 127888232241302

-- All verified active codes ordered by minimum level requirement (1,600,000 Gems total)
APL.CODES = {
    { code = "40KCCU",  minLevel = 1,  gems = 100000, ore = 20000,  crest = 400  },
    { code = "60KCCU",  minLevel = 15, gems = 100000, ore = 30000,  crest = 150  },
    { code = "50KCCU",  minLevel = 30, gems = 200000, ore = 50000,  crest = 500  },
    { code = "100KCCU", minLevel = 40, gems = 300000, ore = 50000,  crest = 500  },
    { code = "150KCCU", minLevel = 50, gems = 300000, ore = 50000,  crest = 500  },
    { code = "200KCCU", minLevel = 50, gems = 150000, ore = 50000,  crest = 500  },
    { code = "310KCCU", minLevel = 55, gems = 450000, ore = 100000, crest = 1500 },
}

-- Friendly labels for Standard 20-min rotating Mythic pool
APL.FEATURED_LABELS = {
    tempest    = "Tempest Slime (Rimuru · Water)",
    flamemask  = "Masked Flame Swordswoman (Shizu)",
    knight     = "Phantom Knight (Tank S · ตัวขาว)",
    overseer   = "Pure-White Devil (Albedo · Tank S)",
    pride      = "Lion of Pride (Escanor)",
    sorcerer   = "Sorcerer King (Ainz)",
    herohunter = "Hero Hunter (Garou)",
    shadow     = "Shadow Hunter (Sung Jinwoo)",
    firefoot   = "Devil's Footprints (Shinra)",
    ashknight  = "Ashen Knight Commander",
    elias      = "Thorn Mage (Elias)",
}

APL.RAID_BOSS_LIST = {
    { key = "raid_gun",  name = "Gun Devil (บอสปืน · Gem Farm)" },
    { key = "rb_golem",  name = "Siege Golem (โกเลม)" },
    { key = "rb_twin",   name = "Twin Devils" },
    { key = "rb_flame",  name = "Flame Devil" },
    { key = "rb_frost",  name = "Frost Devil" },
    { key = "rb_skull",  name = "Skeleton Knight" },
    { key = "rb_void",   name = "Void" },
    { key = "sb_gold",   name = "Golden Sky Emperor" },
}

APL.AUCTION_PRESETS = {
    { query = "3x Speed",              label = "3x Battle Speed Pass",         defaultMax = 8000000 },
    { query = "VIP",                   label = "VIP (+25% Gems) Pass",         defaultMax = 9000000 },
    { query = "2x Drops",              label = "2x Drops Pass (Secret x2)",    defaultMax = 24000000 },
    { query = "Skip Summon",           label = "Skip Summon Pass",             defaultMax = 8500000 },
    { query = "Number One Hero",       label = "Number One Hero (นัม · S)",    defaultMax = 5500000 },
    { query = "Final Moon Fang",       label = "Final Moon Fang (อิจิ · S)",   defaultMax = 4800000 },
    { query = "Crimson Lioness",       label = "Crimson Lioness (ไฟ · S)",     defaultMax = 4200000 },
    { query = "Soul King",             label = "Soul King (sk · Divine)",      defaultMax = 45000000 },
    { query = "Staff of Seven Jewels", label = "Staff of Seven Jewels (25฿)",  defaultMax = 5500000 },
    { query = "Fused Devil Scythe",    label = "Fused Devil Scythe (25฿)",     defaultMax = 5500000 },
    { query = "Gun Devil's Maw",       label = "Gun Devil's Maw (ปืน · 15฿)",  defaultMax = 4000000 },
    { query = "Ten-Tails",             label = "Ten-Tails Pet (S)",            defaultMax = 4500000 },
    { query = "Wish Dragon",           label = "Wish Dragon Pet (Divine)",     defaultMax = 6500000 },
}

local DEFAULT_CONFIG = {
    TickRate = 1.0,

    -- 0. Full Auto Kai-Tun (Lv.1 -> Endgame)
    KaiTunMode = false,
    KaiTunAutoBuyAuction = true,
    KaiTunAutoRollCrest = true,

    -- 1. Farm & Combat
    FarmMode = "Off",          -- "Off" | "Raid" | "Story" | "Infinite" | "Smart"
    SmartTargetLevel = 55,     -- In Smart mode: Infinite until this level, then Auto Raid
    RaidBoss = "raid_gun",
    RaidDiff = "Auto",         -- "Auto" | "Normal" | "Nightmare" | "Abyss"
    StoryDiff = "Normal",      -- "Normal" | "Hard" | "Nightmare" | "Abyss"
    StoryAutoMode = "next",    -- "next" | "repeat"
    AutoWorldBoss = false,
    AutoBattleOn = false,
    AutoMaxSpeed = false,
    AntiAFK = false,

    -- 2. Codes & Claims
    AutoRedeemCodes = false,
    AutoClaimAll = false,
    AutoClaimDaily = false,
    AutoClaimOffline = false,
    AutoClaimAuctionMail = false,
    AutoRedeemGiftPasses = false,
    AutoUseUnownedSecrets = false,

    -- 3. Food / Cooking (Ramen)
    AutoFoodBuff = false,
    FoodTarget = "AutoGem",    -- "AutoGem" | "taiyaki" | "parfait"
    FoodRefillBelowMins = 240, -- Refill when remaining < 4h (stacks up to 5h)

    -- 4. Banner Sniper & Summon
    AutoFreeSummon = false,
    AutoBannerSniper = false,
    SniperWanted = { tempest = true, flamemask = true },
    SniperBannerMode = "Standard", -- "Standard" | "Event"
    SniperEventId = "cloverrivals",
    SniperTier = "normal",     -- "normal" | "gold" | "diamond"
    SniperBatch = 10,
    SniperKeepGems = 50000,
    SniperStopOwned = true,

    -- 5. Upgrades, Gear & Crests
    AutoEquipBestTeam = false,
    AutoEquipBestGear = false,
    AutoSalvageTrashGear = false,
    AutoLevelTeam = false,
    AutoAwakenTeam = false,
    AutoCraftAwakenMedals = false,
    AutoUpgradeEquippedGear = false,
    GearUpgradeKeepGems = 100000,
    AutoCrestReroll = false,
    CrestMatchRole = true,
    CrestTargetMode = "Team", -- "Team" | "MythicPlus" | "Unit"
    CrestTargetUnit = "tempest",
    CrestMinRarity = 3, -- 2=Epic+, 3=Legendary+, 4=Mythic+, 5=Secret
    CrestKeepTokens = 50,

    -- 6. Auction House Sniper (Lv.50+)
    AutoAuctionSniper = false,
    AuctionAllowBid = true,
    AuctionQuery = "3x Speed",
    AuctionMaxPrice = 8000000,
    AuctionKeepGems = 100000,
    AuctionScanInterval = 8,
    AuctionDryRun = false,

    -- 7. Discord Webhook
    WebhookEnabled = false,
    WebhookUrl = "",
    WebhookPingId = "",
    WebhookIntervalMins = 30,
    WebhookNotifyRare = true,
    WebhookNotifyProgress = true,
    WebhookNotifySnipe = true,
    WebhookNotifyCode = true,
}

local state = {
    running = false,
    thread = nil,
    afkConn = nil,
    cfg = nil,
    mods = nil,

    -- Session telemetry
    sessionStartAt = os.clock(),
    sessionStartGems = nil,
    sessionStartLevel = nil,
    lastGems = 0,
    gemsPerHour = 0,

    -- AI Brain live state
    thought = "Standing by",
    thoughtKind = "idle",
    nextAction = "Toggle any module to begin",
    kaiTunStage = 0,
    kaiTunStageName = "OFF",
    kaiTunDetail = "",
    kaiTunMilestones = nil,
    kaiTunRotateIdx = 1,
    nextKaiTunRotateAt = 0,
    kaiTunBossIdx = 1,
    nextKaiTunBossAt = 0,
    actionFlashText = nil,
    actionFlashKind = nil,
    actionFlashUntil = 0,
    lastLog = {},

    -- Cooldowns & caches
    triedCodes = {},
    redeemedCodes = {},
    codeFailCounts = {},
    nonCraftableMedals = {},
    lastTeamSyncWarnSig = nil,
    nextCodeAt = 0,
    nextClaimAt = 0,
    nextFoodAt = 0,
    nextFarmAt = 0,
    nextRollAt = 0,
    nextTeamAt = 0,
    nextGearEquipAt = 0,
    nextPetEquipAt = 0,
    nextSalvageAt = 0,
    autoKeepSynced = false,
    nextCrestAt = 0,
    crestSkipSyncedTier = nil,
    nextUpgradeAt = 0,
    nextWorldBossAt = 0,
    lastRaidBoss = nil,
    lastRaidDiff = nil,
    lastRaidFailAt = 0,
    nextFailScanAt = 0,
    raidFailDowngrade = {},
    raidBossSkip = {},
    nextAuctionAt = 0,
    nextAuctionMailAt = 0,
    nextWebhookAt = 0,
    nextWhScanAt = 0,
    lastWebhookSentAt = 0,
    whBaseline = nil,
    rateLimitUntil = 0,
    lastAuctionMatches = {},
    snipedListings = {},
    trackedBids = {},
    notifiedMailIds = {},
    recentBuyNow = {},
    lastSettingSyncAt = 0,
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
            if type(v) == "table" and type(cfg[k]) == "table" then
                cfg[k] = deepCopy(v)
            else
                cfg[k] = v
            end
        end
    end
    return cfg
end

local function pushLog(msg)
    local entry = string.format("[%s] %s", os.date("%H:%M:%S"), tostring(msg))
    table.insert(state.lastLog, 1, entry)
    while #state.lastLog > 40 do
        table.remove(state.lastLog)
    end
end

local function flashAction(text, kind, dur)
    state.actionFlashText = tostring(text)
    state.actionFlashKind = kind or "act"
    state.actionFlashUntil = os.clock() + (dur or 2.2)
    pushLog(text)
end

local function formatCommas(n)
    local num = math.floor(tonumber(n) or 0)
    local neg = num < 0
    local s = tostring(math.abs(num))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return neg and ("-" .. out) or out
end

local function formatShort(n)
    local num = tonumber(n) or 0
    local abs = math.abs(num)
    if abs >= 1e9 then return string.format("%.2fB", num / 1e9) end
    if abs >= 1e6 then return string.format("%.2fM", num / 1e6) end
    if abs >= 1e3 then return string.format("%.1fk", num / 1e3) end
    return formatCommas(num)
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
local function restoreCapability()
    local sf = setThreadIdFn()
    if sf then pcall(sf, UI_THREAD_ID) end
end
local function safeCallGame(fn, ...)
    local args = table.pack(...)
    local co = coroutine.create(function()
        return pcall(fn, table.unpack(args, 1, args.n))
    end)
    local cOk, pOk, r1, r2, r3 = coroutine.resume(co)
    restoreCapability()
    if coroutine.status(co) ~= "dead" then return false, "yielded" end
    if cOk and pOk then return true, r1, r2, r3 end
    return false, cOk and r1 or pOk
end

local function loadModules()
    if state.mods and state.mods.UI and state.mods.Net then
        return state.mods
    end
    local shared = ReplicatedStorage:FindFirstChild("Shared")
    local client = ReplicatedStorage:FindFirstChild("Client")
    local function safeReq(parent, name)
        local m = parent and parent:FindFirstChild(name)
        if not m then return nil end
        local ok, mod = safeCallGame(require, m)
        return (ok and type(mod) == "table") and mod or nil
    end
    state.mods = {
        Net      = safeReq(shared, "Net"),
        Defs     = safeReq(shared, "Defs"),
        Balance  = safeReq(shared, "Balance"),
        Meta     = safeReq(shared, "Meta"),
        Raid     = safeReq(shared, "Raid"),
        Ramen    = safeReq(shared, "Ramen"),
        Story    = safeReq(shared, "Story"),
        Auction  = safeReq(shared, "Auction"),
        Equip    = safeReq(shared, "Equip"),
        Crests   = safeReq(shared, "Crests"),
        Pets     = safeReq(shared, "Pets"),
        UI       = safeReq(client, "UI"),
        RaidUI   = safeReq(client, "RaidUI"),
        ReviveUI = safeReq(client, "ReviveUI"),
        BannerUI = safeReq(client, "BannerUI"),
        TavernUI = safeReq(client, "TavernUI"),
    }
    restoreCapability()
    return state.mods
end

local function getData()
    local m = loadModules()
    if m.UI and type(m.UI.Data) == "function" then
        local ok, d = safeCallGame(m.UI.Data)
        if ok and type(d) == "table" then return d end
    end
    return nil
end

local function serverNow()
    local m = loadModules()
    if m.Defs and type(m.Defs.ServerNow) == "function" then
        local ok, t = safeCallGame(m.Defs.ServerNow)
        if ok and type(t) == "number" then return t end
    end
    return os.time()
end

local function isRateLimitMsg(msg)
    if type(msg) ~= "string" then return false end
    local low = msg:lower()
    return low:find("too fast", 1, true) ~= nil
        or low:find("slow down", 1, true) ~= nil
        or low:find("wait", 1, true) ~= nil
        or low:find("rate", 1, true) ~= nil
end

local function invokeRF(name, ...)
    local now = os.clock()
    if now < (state.rateLimitUntil or 0) then
        return false, { ok = false, msg = "rate_limited" }
    end
    local m = loadModules()
    if not m.Net or type(m.Net.Func) ~= "function" then
        return false, { ok = false, msg = "net_missing" }
    end
    local okR, rf = safeCallGame(m.Net.Func, name)
    if not okR or not rf then
        return false, { ok = false, msg = "remote_missing" }
    end
    local args = table.pack(...)
    local ok, res = pcall(function()
        return rf:InvokeServer(table.unpack(args, 1, args.n))
    end)
    restoreCapability()
    if ok and type(res) == "table" and not res.ok and isRateLimitMsg(res.msg) then
        state.rateLimitUntil = os.clock() + 3.5
    end
    return ok, res
end

local function fireRE(name, ...)
    local m = loadModules()
    if not m.Net or type(m.Net.Event) ~= "function" then return false end
    local okR, re = safeCallGame(m.Net.Event, name)
    if not okR or not re then return false end
    local args = table.pack(...)
    local ok = pcall(function()
        re:FireServer(table.unpack(args, 1, args.n))
    end)
    restoreCapability()
    return ok
end

-- ============================================================================
-- DISCORD WEBHOOK HELPER
-- ============================================================================
local function getHttpRequestFn()
    if type(request) == "function" then return request end
    if type(http_request) == "function" then return http_request end
    if type(syn) == "table" and type(syn.request) == "function" then return syn.request end
    if type(fluxus) == "table" and type(fluxus.request) == "function" then return fluxus.request end
    return nil
end

local function formatWebhookPing(pingId)
    local raw = tostring(pingId or ""):match("^%s*(.-)%s*$") or ""
    if raw == "" then return nil end
    local low = raw:lower()
    if low == "everyone" or low == "@everyone" then return "@everyone" end
    if low == "here" or low == "@here" then return "@here" end
    if raw:match("^<@!?%d+>$") or raw:match("^<@&%d+>$") then return raw end
    if raw:match("^%d+$") then return "<@" .. raw .. ">" end
    return raw
end

function APL.SendWebhook(title, desc, colorHex, fields, pingOpt)
    local cfg = state.cfg or DEFAULT_CONFIG
    local url = tostring(cfg.WebhookUrl or ""):match("^%s*(.-)%s*$") or ""
    if not url:find("^https?://") then return false, "Invalid webhook URL" end
    local req = getHttpRequestFn()
    if not req then return false, "Executor HTTP request unavailable" end
    -- Gentle anti-429 spacing
    local now = os.clock()
    local gap = now - (state.lastWebhookSentAt or 0)
    if gap < 1.5 then
        task.wait(1.5 - gap)
    end
    state.lastWebhookSentAt = os.clock()

    local payload = {
        username = "BBP Center · Anime Pixel Legends",
        embeds = {
            {
                title = tostring(title or "APL Update"),
                description = tostring(desc or ""),
                color = tonumber(colorHex) or 0x9C68FA,
                fields = fields or {},
                footer = { text = string.format("BBP Center · %s · %s", LocalPlayer.Name, os.date("%H:%M:%S")) },
            },
        },
    }
    if pingOpt then
        local pingStr = formatWebhookPing(cfg.WebhookPingId)
        if pingStr then
            payload.content = pingStr
        end
    end
    local ok, res = pcall(req, {
        Url = url,
        Method = "POST",
        Headers = { ["Content-Type"] = "application/json" },
        Body = HttpService:JSONEncode(payload),
    })
    local code = type(res) == "table" and tonumber(res.StatusCode or res.status_code) or 0
    return ok and (code == 0 or (code >= 200 and code < 300)), code
end

-- ============================================================================
-- LIVE TELEMETRY SNAPSHOT
-- ============================================================================
function APL.GetTeamPower(d)
    d = d or getData()
    local m = loadModules()
    if d and m.Meta and type(m.Meta.TeamPower) == "function" then
        local ok, pw = safeCallGame(m.Meta.TeamPower, d)
        if ok and type(pw) == "number" then return math.floor(pw) end
    end
    return 0
end

function APL.GetFeaturedInfo()
    local m = loadModules()
    local fid, endsAt = nil, 0
    if m.BannerUI and type(m.BannerUI.FeaturedNow) == "function" then
        local ok, r1, r2 = safeCallGame(m.BannerUI.FeaturedNow)
        if ok and type(r1) == "string" then fid = r1 end
        if ok and type(r2) == "number" then endsAt = r2 end
    end
    local now = serverNow()
    if endsAt <= now then
        local period = (m.Defs and m.Defs.FeaturedPool and tonumber(m.Defs.FeaturedPool.period)) or 1200
        endsAt = now + (period - (now % period))
    end
    local left = math.max(0, math.floor(endsAt - now))
    local charDef = fid and m.Defs and m.Defs.Chars and m.Defs.Chars[fid]
    local name = (type(charDef) == "table" and charDef.name) or APL.FEATURED_LABELS[fid] or tostring(fid or "Unknown")
    return {
        id = fid,
        name = name,
        label = APL.FEATURED_LABELS[fid] or name,
        secondsLeft = left,
    }
end

function APL.GetLiveEventBanners()
    local m = loadModules()
    local d = getData()
    local now = serverNow()
    local out = {}
    if not m.Defs then return out end
    local list = type(m.Defs.Banners) == "table" and m.Defs.Banners or {}
    if #list == 0 and type(m.Defs.BannerById) == "table" then
        list = {}
        for _, b in pairs(m.Defs.BannerById) do
            if type(b) == "table" then table.insert(list, b) end
        end
    end
    local owned = type(d) == "table" and type(d.owned) == "table" and d.owned or {}
    for _, b in ipairs(list) do
        if type(b) == "table" and b.id then
            local isLive = false
            if type(m.Defs.BannerLive) == "function" then
                local okL, resL = safeCallGame(m.Defs.BannerLive, b, now)
                isLive = okL and resL == true
            end
            local endsAt = nil
            if type(m.Defs.BannerEnds) == "function" then
                local okE, resE = safeCallGame(m.Defs.BannerEnds, b, now)
                if okE and type(resE) == "number" then endsAt = resE end
            end
            local leftSec = endsAt and math.max(0, math.floor(endsAt - now)) or 0
            local feat = {}
            for _, cid in ipairs(type(b.featured) == "table" and b.featured or {}) do
                local cDef = m.Defs.Chars and m.Defs.Chars[cid]
                table.insert(feat, {
                    id = cid,
                    name = (type(cDef) == "table" and cDef.name) or tostring(cid),
                    owned = owned[cid] ~= nil and owned[cid] ~= false,
                })
            end
            table.insert(out, {
                id = tostring(b.id),
                name = tostring(b.name or b.id),
                tag = tostring(b.tag or "LIMITED"),
                live = isLive,
                leftSec = leftSec,
                featured = feat,
            })
        end
    end
    table.sort(out, function(a, b)
        if a.live ~= b.live then return a.live end
        if a.leftSec ~= b.leftSec then return a.leftSec > b.leftSec end
        return a.id < b.id
    end)
    return out
end

function APL.GetStandardFeaturedKeys()
    local m = loadModules()
    local seen = {}
    local out = {}
    local poolKeys = m.Defs and type(m.Defs.FeaturedPool) == "table" and m.Defs.FeaturedPool.keys
    for _, list in ipairs({
        type(poolKeys) == "table" and poolKeys or {},
        { "tempest", "flamemask", "knight", "overseer", "pride", "sorcerer", "herohunter", "shadow", "firefoot", "ashknight", "elias" },
    }) do
        for _, cid in ipairs(list) do
            if type(cid) == "string" and cid ~= "" and not seen[cid] then
                seen[cid] = true
                local cDef = m.Defs and m.Defs.Chars and m.Defs.Chars[cid]
                local lbl = APL.FEATURED_LABELS[cid] or (type(cDef) == "table" and cDef.name) or cid
                table.insert(out, { id = cid, label = lbl })
            end
        end
    end
    return out
end

function APL.GetFoodStatus(d)
    d = d or getData()
    local m = loadModules()
    if not d or not m.Ramen then
        return { active = false, name = "None", leftSec = 0, taiyakiHave = 0, taiyakiCook = 0, parfaitHave = 0, parfaitCook = 0 }
    end
    local meal, left = nil, 0
    if type(m.Ramen.Meal) == "function" then
        local ok, r1, r2 = safeCallGame(m.Ramen.Meal, d)
        if ok then meal, left = r1, tonumber(r2) or 0 end
    end
    local function safeNum(fn, ...)
        if type(fn) ~= "function" then return 0 end
        local ok, n = safeCallGame(fn, ...)
        return ok and (tonumber(n) or 0) or 0
    end
    return {
        active = meal ~= nil and left > 0,
        id = meal and meal.id or nil,
        name = meal and meal.name or "None",
        leftSec = math.max(0, math.floor(left)),
        taiyakiHave = safeNum(m.Ramen.Have, d, "taiyaki"),
        taiyakiCook = safeNum(m.Ramen.MaxCook, d, "taiyaki"),
        parfaitHave = safeNum(m.Ramen.Have, d, "parfait"),
        parfaitCook = safeNum(m.Ramen.MaxCook, d, "parfait"),
    }
end

function APL.IsRunning()
    return state.running == true
end

function APL.GetSnapshot()
    local d = getData()
    local gems = tonumber(d and d.gems) or 0
    local level = tonumber(d and d.level) or 1
    local ore = tonumber(d and d.ore) or 0
    local crestTokens = tonumber(d and d.crestTokens) or 0
    local wave = tonumber(d and d.wave) or 0
    local best = tonumber(d and d.best) or 0
    local power = APL.GetTeamPower(d)

    if state.sessionStartGems == nil and d then
        state.sessionStartGems = gems
        state.sessionStartLevel = level
        state.sessionStartAt = os.clock()
    end
    state.lastGems = gems
    local elapsedHr = math.max(1 / 3600, (os.clock() - state.sessionStartAt) / 3600)
    local gained = gems - (state.sessionStartGems or gems)
    if elapsedHr >= (15 / 3600) then
        state.gemsPerHour = math.floor(gained / elapsedHr)
    end

    local now = os.clock()
    local flashOn = state.actionFlashText ~= nil and now < (state.actionFlashUntil or 0)
    return {
        running = state.running,
        inGame = d ~= nil,
        gems = gems,
        gainedGems = gained,
        gemsPerHour = state.gemsPerHour,
        level = level,
        ore = ore,
        crestTokens = crestTokens,
        wave = wave,
        best = best,
        power = power,
        speed = tonumber(d and d.speed) or 1,
        auto = d and d.auto == true or false,
        raidAuto = d and d.raidAuto == true or false,
        storyAuto = d and d.storyAuto or false,
        featured = APL.GetFeaturedInfo(),
        food = APL.GetFoodStatus(d),
        thought = state.thought,
        thoughtKind = state.thoughtKind,
        nextAction = state.nextAction,
        actionFlash = flashOn and state.actionFlashText or nil,
        actionFlashKind = flashOn and state.actionFlashKind or nil,
        kaiTunMode = state.cfg and state.cfg.KaiTunMode == true or false,
        kaiTunStage = state.kaiTunStage or 0,
        kaiTunStageName = state.kaiTunStageName or "OFF",
        kaiTunDetail = state.kaiTunDetail or "",
        kaiTunMilestones = state.kaiTunMilestones,
        redeemedCodes = state.redeemedCodes,
        triedCodes = state.triedCodes,
        lastAuctionMatches = state.lastAuctionMatches,
        logs = state.lastLog,
        rateLimited = now < (state.rateLimitUntil or 0),
    }
end

-- ============================================================================
-- FEATURE STEPS
-- ============================================================================
function APL.RedeemCodeNow(codeStr)
    codeStr = tostring(codeStr or ""):match("^%s*(.-)%s*$") or ""
    if codeStr == "" then return false, "Empty code" end
    local ok, res = invokeRF("Code", codeStr)
    if ok and type(res) == "table" then
        if res.ok then
            state.redeemedCodes[codeStr] = true
            state.triedCodes[codeStr] = "redeemed"
            flashAction("Redeemed code " .. codeStr .. "!", "code", 3.0)
            local cfg = state.cfg or DEFAULT_CONFIG
            if cfg.WebhookEnabled and cfg.WebhookNotifyCode then
                task.spawn(APL.SendWebhook, "Code Redeemed: " .. codeStr, "Successfully claimed level-gated code rewards!", 0x6EE2A8)
            end
            return true, "Redeemed"
        else
            local msg = tostring(res.msg or "failed")
            local low = msg:lower()
            if low:find("already", 1, true) or low:find("used", 1, true) or low:find("expired", 1, true) or low:find("invalid", 1, true) then
                state.triedCodes[codeStr] = msg
            elseif not isRateLimitMsg(msg) then
                state.codeFailCounts[codeStr] = (state.codeFailCounts[codeStr] or 0) + 1
                if state.codeFailCounts[codeStr] >= 2 then
                    state.triedCodes[codeStr] = msg
                end
            end
            return false, msg
        end
    end
    return false, "invoke_failed"
end

local function stepCodes(cfg, d)
    if not cfg.AutoRedeemCodes or os.clock() < state.nextCodeAt then return false end
    state.nextCodeAt = os.clock() + 12.0
    local lvl = tonumber(d.level) or 1
    for _, entry in ipairs(APL.CODES) do
        if lvl >= entry.minLevel and not state.redeemedCodes[entry.code] and not state.triedCodes[entry.code] then
            state.thought = string.format("Redeeming code %s (Lv.%d unlocked)...", entry.code, entry.minLevel)
            state.thoughtKind = "code"
            APL.RedeemCodeNow(entry.code)
            state.nextCodeAt = os.clock() + 1.5
            return true
        end
    end
    return false
end

local function hasOwnedPass(d, passKeyOrSubstr)
    if type(d) ~= "table" then return false end
    local key = tostring(passKeyOrSubstr or "")
    if key == "" then return false end
    local m = loadModules()
    if m.Defs and type(m.Defs.HasPass) == "function" then
        local okH, has = safeCallGame(m.Defs.HasPass, d, key)
        if okH and has == true then return true end
    end
    local sub = key:lower()
    for _, tbl in ipairs({ d.passOwn, d.passes }) do
        if type(tbl) == "table" then
            if tbl[key] == true or (type(tbl[key]) == "number" and tbl[key] > 0) then
                return true
            end
            for k, v in pairs(tbl) do
                if v == true or (type(v) == "number" and v > 0) then
                    if tostring(k):lower():find(sub, 1, true) then
                        return true
                    end
                end
            end
        end
    end
    return false
end

function APL.RedeemGiftPassesNow()
    local d = getData()
    local m = loadModules()
    if type(d) ~= "table" then return 0 end
    local redeemed = 0
    local triedKeys = {}

    -- 1. Inventory vouchers (Auction House / Trade / Shop -> stored as d.vch_<pass>, read via Pets.VoucherOf + Pets.Eggs)
    if m.Defs and type(m.Defs.Gifts) == "table" then
        for _, gDef in ipairs(m.Defs.Gifts) do
            if type(gDef) == "table" and type(gDef.key) == "string" and type(gDef.pass) == "string" and gDef.pass ~= "" then
                local qty = 0
                local vchKey = nil
                if m.Pets and type(m.Pets.VoucherOf) == "function" then
                    local okV, vObj = safeCallGame(m.Pets.VoucherOf, gDef)
                    if okV and type(vObj) == "table" and type(vObj.key) == "string" then
                        vchKey = vObj.key
                    end
                end
                if not vchKey then
                    vchKey = "vch_" .. gDef.pass
                end
                if m.Pets and type(m.Pets.Eggs) == "function" then
                    local okQ, qVal = safeCallGame(m.Pets.Eggs, d, vchKey)
                    if okQ and type(qVal) == "number" then qty = qVal end
                end
                if qty <= 0 and tonumber(d[vchKey]) then
                    qty = tonumber(d[vchKey]) or 0
                end
                if qty > 0 and not hasOwnedPass(d, gDef.pass) and not triedKeys[gDef.key] then
                    triedKeys[gDef.key] = true
                    local okR, resR = invokeRF("Gift", "redeem", gDef.key)
                    if okR and type(resR) == "table" and resR.ok then
                        redeemed += 1
                        flashAction("Activated Gamepass Voucher: " .. gDef.pass:upper() .. "!", "claim", 4.0)
                    end
                    task.wait(0.25)
                end
            end
        end
    end

    -- 2. Legacy giftTokens map fallback (gifted passes stored in d.giftTokens)
    if type(d.giftTokens) == "table" then
        for tokenKey, qty in pairs(d.giftTokens) do
            if type(tokenKey) == "string" and (tonumber(qty) or 0) > 0 and not triedKeys[tokenKey] then
                local gDef = m.Defs and m.Defs.GiftByKey and m.Defs.GiftByKey[tokenKey]
                local passKey = type(gDef) == "table" and gDef.pass or nil
                if passKey and not hasOwnedPass(d, passKey) then
                    triedKeys[tokenKey] = true
                    local okR, resR = invokeRF("Gift", "redeem", tokenKey)
                    if okR and type(resR) == "table" and resR.ok then
                        redeemed += 1
                        flashAction("Activated Gamepass Token: " .. tokenKey .. "!", "claim", 3.5)
                    end
                    task.wait(0.25)
                end
            end
        end
    end

    return redeemed
end

function APL.UseUnownedSecretFightersNow()
    local d = getData()
    local m = loadModules()
    if type(d) ~= "table" or not m.Pets then return 0 end
    local owned = type(d.owned) == "table" and d.owned or {}
    local used = 0

    local pools = {}
    if type(m.Pets.SecretStacks) == "table" then table.insert(pools, m.Pets.SecretStacks) end
    if type(m.Pets.LimitedStacks) == "table" then table.insert(pools, m.Pets.LimitedStacks) end

    for _, pool in ipairs(pools) do
        for k, st in pairs(pool) do
            if type(st) == "table" then
                local charId = tostring(st.char or k)
                local stackKey = tostring(st.key or st.field or ("sc_" .. charId))
                local qty = 0
                if type(m.Pets.Eggs) == "function" then
                    local okQ, qVal = safeCallGame(m.Pets.Eggs, d, stackKey)
                    if okQ and type(qVal) == "number" then qty = qVal end
                end
                if qty <= 0 and st.field and tonumber(d[st.field]) then
                    qty = tonumber(d[st.field]) or 0
                end
                -- Strictly ONLY redeem when NOT yet owned (keeps extra copies 100% tradeable for selling!)
                if qty > 0 and (owned[charId] == nil or owned[charId] == false) then
                    local okU, resU = invokeRF("Level", "secret", charId)
                    if okU and type(resU) == "table" and resU.ok then
                        used += 1
                        owned[charId] = 0
                        state.nextTeamAt = 0
                        state.nextGearEquipAt = 0
                        state.nextUpgradeAt = 0
                        flashAction("Unlocked Secret Fighter: " .. tostring(st.name or charId) .. "!", "snipe", 4.5)
                    end
                    task.wait(0.3)
                end
            end
        end
    end
    return used
end

function APL.ClaimIndexNow()
    local d = getData()
    local m = loadModules()
    if type(d) ~= "table" or not m.Meta or type(m.Meta.IndexRewards) ~= "table" then return 0 end
    local msMap = type(d.ms) == "table" and d.ms or {}
    local claimed = 0
    for _, entry in ipairs(m.Meta.IndexRewards) do
        if type(entry) == "table" and type(entry.id) == "string" and not msMap[entry.id] then
            local prog = 0
            if type(m.Meta.MilestoneProgress) == "function" then
                local okP, pVal = safeCallGame(m.Meta.MilestoneProgress, d, entry)
                if okP and type(pVal) == "number" then prog = pVal end
            end
            if prog >= (tonumber(entry.goal) or 1e9) then
                local okC, resC = invokeRF("Claim", "milestone", entry.id)
                if okC and type(resC) == "table" and resC.ok then
                    claimed += 1
                    flashAction("Claimed Fighter Index: " .. tostring(entry.text or entry.id) .. "!", "claim", 3.0)
                end
                task.wait(0.25)
            end
        end
    end
    return claimed
end

function APL.ClaimAllNow()
    local claimed = 0
    for _, kind in ipairs({ "all", "daily", "group", "bonus", "offline" }) do
        local ok, res = invokeRF("Claim", kind)
        if ok and type(res) == "table" and res.ok then
            claimed += 1
        end
        task.wait(0.25)
    end
    claimed += APL.ClaimIndexNow()
    if claimed > 0 then
        flashAction("Claimed " .. tostring(claimed) .. " reward categories", "claim", 2.4)
    end
    return claimed
end

local function stepClaims(cfg)
    if os.clock() < state.nextClaimAt then return false end
    state.nextClaimAt = os.clock() + 45.0
    local did = false
    if cfg.AutoClaimAll then
        local ok, res = invokeRF("Claim", "all")
        if ok and type(res) == "table" and res.ok then
            did = true
            flashAction("Claimed Missions & Milestones", "claim", 2.0)
        end
        task.wait(0.2)
        local okB, resB = invokeRF("Claim", "bonus")
        if okB and type(resB) == "table" and resB.ok then did = true end
        if APL.ClaimIndexNow() > 0 then
            did = true
        end
    end
    if cfg.AutoClaimDaily then
        local ok, res = invokeRF("Claim", "daily")
        if ok and type(res) == "table" and res.ok then
            did = true
            flashAction("Claimed Daily Reward", "claim", 2.0)
        end
    end
    if cfg.AutoClaimOffline then
        local ok, res = invokeRF("Claim", "offline")
        if ok and type(res) == "table" and res.ok then
            did = true
            flashAction("Claimed Offline Rewards", "claim", 2.0)
        end
    end
    if cfg.AutoRedeemGiftPasses ~= false then
        if APL.RedeemGiftPassesNow() > 0 then
            did = true
        end
    end
    if cfg.AutoUseUnownedSecrets then
        if APL.UseUnownedSecretFightersNow() > 0 then
            did = true
        end
    end
    return did
end

local function stepFood(cfg, d)
    if not cfg.AutoFoodBuff or os.clock() < state.nextFoodAt then return false end
    state.nextFoodAt = os.clock() + 20.0
    local m = loadModules()
    if not m.Ramen then return false end

    local f = APL.GetFoodStatus(d)
    local thresholdSec = (tonumber(cfg.FoodRefillBelowMins) or 240) * 60
    local mealId = cfg.FoodTarget
    if mealId == "AutoGem" then
        if (f.parfaitHave + f.parfaitCook) > 0 then
            mealId = "parfait"
        else
            mealId = "taiyaki"
        end
    end

    -- Skip if already eating this exact meal with enough duration remaining
    if f.active and f.id == mealId and f.leftSec >= thresholdSec then
        return false
    end
    -- Don't overwrite Parfait (+25%) with Taiyaki (+10%) while Parfait is still running
    if f.active and f.id == "parfait" and mealId == "taiyaki" and f.leftSec > 60 then
        return false
    end

    local have = (mealId == "parfait") and f.parfaitHave or f.taiyakiHave
    local canCook = (mealId == "parfait") and f.parfaitCook or f.taiyakiCook
    local maxTime = tonumber(m.Ramen.MaxTime) or 18000
    local perMeal = tonumber(m.Ramen.Duration) or 3600
    local currentLeft = (f.active and f.id == mealId) and f.leftSec or 0
    local needMeals = math.max(1, math.floor((maxTime - currentLeft) / perMeal))

    if have < needMeals and canCook > 0 then
        local cookQty = math.min(canCook, needMeals - have)
        if cookQty > 0 then
            state.thought = string.format("Cooking %dx %s...", cookQty, mealId:upper())
            state.thoughtKind = "food"
            local okC, resC = invokeRF("Ramen", "cook", mealId, cookQty)
            if okC and type(resC) == "table" and resC.ok then
                have += cookQty
                flashAction(string.format("Cooked %dx %s", cookQty, mealId:upper()), "food", 2.0)
                task.wait(0.35)
            end
        end
    end

    if have > 0 then
        local eatQty = math.min(have, needMeals)
        if eatQty > 0 then
            state.thought = string.format("Eating %dx %s (topping up 5h buff)...", eatQty, mealId:upper())
            state.thoughtKind = "food"
            local okE, resE = invokeRF("Ramen", "eat", mealId, eatQty)
            if okE and type(resE) == "table" and resE.ok then
                flashAction(string.format("Ate %dx %s (+Gems buff topped up)", eatQty, mealId:upper()), "food", 2.5)
                return true
            end
        end
    end
    return false
end

local function stepBattleSettings(cfg, d)
    if os.clock() < state.lastSettingSyncAt then return end
    state.lastSettingSyncAt = os.clock() + 4.0
    if cfg.AutoBattleOn and d.auto ~= true then
        fireRE("Setting", "auto", true)
    end
    -- Auto-acknowledge one-time "INFINITE MODE" tutorial popup (tipInf) & close if already on screen
    if not state.tipInfDismissed and (type(d.opts) ~= "table" or d.opts.tipInf ~= true) then
        state.tipInfDismissed = true
        fireRE("Setting", "opt", { "tipInf", true })
    end
    local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local rb = pg and pg:FindFirstChild("RollBrawl")
    local hud = rb and rb:FindFirstChild("HUD")
    local tipFrame = hud and hud:FindFirstChild("InfiniteTip")
    if tipFrame then
        pcall(function() tipFrame:Destroy() end)
    end
    if cfg.AutoMaxSpeed then
        local m = loadModules()
        local targetSpeed = nil
        if m.Defs and type(m.Defs.MaxSpeed) == "function" then
            local okM, ms = safeCallGame(m.Defs.MaxSpeed, d)
            if okM and type(ms) == "number" and ms >= 1 then
                targetSpeed = ms
            end
        end
        if not targetSpeed then
            targetSpeed = hasOwnedPass(d, "speed") and 3 or 2
        end
        if (tonumber(d.speed) or 1) < targetSpeed then
            fireRE("Setting", "speed", targetSpeed)
        end
    end
end

local function isGuiActuallyVisible(inst)
    local cur = inst
    while cur and cur ~= game do
        if cur:IsA("ScreenGui") then
            if not cur.Enabled then return false end
            return true
        elseif cur:IsA("GuiObject") then
            if not cur.Visible then return false end
        end
        cur = cur.Parent
    end
    return false
end

local function detectFailureModal(m)
    local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    local rb = pg and pg:FindFirstChild("RollBrawl")
    local hud = rb and rb:FindFirstChild("HUD")
    local reviveFrame = hud and hud:FindFirstChild("Revive")
    local raidResultFrame = hud and hud:FindFirstChild("RaidResult")

    local isRevive = false
    if m and m.ReviveUI and type(m.ReviveUI.IsOpen) == "function" then
        local okO, resO = safeCallGame(m.ReviveUI.IsOpen)
        if okO and resO == true then
            isRevive = true
        end
    end
    if not isRevive and reviveFrame and reviveFrame:IsA("GuiObject") and reviveFrame.Visible then
        isRevive = true
    end

    local isRaidFailed = false
    if raidResultFrame and raidResultFrame:IsA("GuiObject") and raidResultFrame.Visible then
        if raidResultFrame:FindFirstChild("BossHp", true) ~= nil
            or raidResultFrame:FindFirstChild("RaidRage", true) ~= nil then
            isRaidFailed = true
        else
            for _, desc in ipairs(raidResultFrame:GetDescendants()) do
                if desc:IsA("TextLabel") and desc.Visible then
                    local rawTxt = tostring(desc.Text or "")
                    local upTxt = rawTxt:upper()
                    if upTxt:find("RAID FAILED", 1, true) or rawTxt:find("ล้มเหลว", 1, true) then
                        isRaidFailed = true
                        break
                    end
                end
            end
        end
    end

    -- Locale-safe fallback scan if RollBrawl hierarchy changed
    if not isRevive and not isRaidFailed and pg then
        for _, sg in ipairs(pg:GetChildren()) do
            if sg:IsA("ScreenGui") and sg.Enabled then
                for _, desc in ipairs(sg:GetDescendants()) do
                    if desc:IsA("TextLabel") and desc.Visible then
                        local rawTxt = tostring(desc.Text or "")
                        local upTxt = rawTxt:upper()
                        if upTxt:find("YOUR TEAM FELL", 1, true) or rawTxt:find("ทีมของคุณล้ม", 1, true) then
                            if isGuiActuallyVisible(desc) then
                                isRevive = true
                                break
                            end
                        elseif upTxt:find("THE RAID FAILED", 1, true) or rawTxt:find("การโจมตีล้มเหลว", 1, true) then
                            if isGuiActuallyVisible(desc) then
                                isRaidFailed = true
                                break
                            end
                        end
                    end
                end
                if isRevive or isRaidFailed then break end
            end
        end
    end

    return {
        isRevive = isRevive,
        isRaidFailed = isRaidFailed,
        reviveFrame = reviveFrame,
        raidResultFrame = raidResultFrame,
    }
end

local function isBossSkipped(bossKey, power)
    local sk = state.raidBossSkip and state.raidBossSkip[bossKey]
    if type(sk) ~= "table" then return false end
    if (tonumber(power) or 0) >= (sk.untilPower or 1e12) or os.clock() >= (sk.untilTime or 0) then
        state.raidBossSkip[bossKey] = nil
        return false
    end
    return true
end

local function pickRaidDiffIndex(cfg, power, bossKey)
    local bKey = bossKey or cfg.RaidBoss or "raid_gun"
    local diffIdx
    if cfg.RaidDiff == "Normal" then
        diffIdx = 1
    elseif cfg.RaidDiff == "Nightmare" then
        diffIdx = 2
    elseif cfg.RaidDiff == "Abyss" then
        diffIdx = 3
    else
        -- Solo-safe Auto thresholds scaled dynamically per raid boss (Gun 76k/200k, Golem 95k/249k, Twin 145k/382k)
        local m = loadModules()
        local nmNeed = 75000
        local abNeed = 200000
        if m.Raid and type(m.Raid.Rec) == "function" then
            local ok2, r2 = safeCallGame(m.Raid.Rec, bKey, 2)
            local ok3, r3 = safeCallGame(m.Raid.Rec, bKey, 3)
            if ok2 and type(r2) == "number" and r2 > 0 then
                nmNeed = math.max(75000, math.floor(r2 * 1.10))
            end
            if ok3 and type(r3) == "number" and r3 > 0 then
                local mult = (bKey == "raid_gun") and 1.48 or 1.60
                abNeed = math.max(200000, math.floor(r3 * mult))
            end
        end
        if power >= abNeed then diffIdx = 3
        elseif power >= nmNeed then diffIdx = 2
        else diffIdx = 1 end
    end

    -- Apply automatic downgrade cap if this boss recently failed (until +15% power or 15 min)
    local cap = state.raidFailDowngrade and state.raidFailDowngrade[bKey]
    if type(cap) == "table" and (cfg.RaidDiff == "Auto" or cfg.KaiTunMode) then
        if power >= (cap.untilPower or 1e12) or os.clock() >= (cap.untilTime or 0) then
            state.raidFailDowngrade[bKey] = nil
        else
            diffIdx = math.min(diffIdx, cap.maxDiff or 1)
        end
    end
    return diffIdx
end

local function stepFarmMode(cfg, d)
    local mode = cfg.FarmMode or "Off"
    if mode == "Off" then return false end

    local m = loadModules()
    local lvl = tonumber(d.level) or 1
    local power = APL.GetTeamPower(d)

    local effectiveMode = mode
    if mode == "Smart" then
        local targetLv = tonumber(cfg.SmartTargetLevel) or 55
        if lvl < targetLv then
            effectiveMode = "Infinite"
        else
            effectiveMode = "Raid"
        end
    end

    if cfg.AutoWorldBoss and os.clock() >= state.nextWorldBossAt then
        state.nextWorldBossAt = os.clock() + 30.0
        local okW, resW = invokeRF("WorldBoss", "fight")
        if okW and type(resW) == "table" and resW.ok then
            flashAction("Entered World Boss!", "farm", 2.5)
            return true
        end
    end

    -- Read live raid party state from RaidUI (exact boss & difficulty even if raid started before script loaded)
    local liveInRaid = false
    local liveParty = nil
    if m.RaidUI then
        if type(m.RaidUI.InRaid) == "function" then
            local okIn, resIn = safeCallGame(m.RaidUI.InRaid)
            if okIn then liveInRaid = resIn == true end
        end
        if type(m.RaidUI.Party) == "function" then
            local okP, resP = safeCallGame(m.RaidUI.Party)
            if okP and type(resP) == "table" then liveParty = resP end
        end
    end
    local liveBoss = liveParty and liveParty.boss or nil
    local liveDiff = liveParty and tonumber(liveParty.diff) or nil

    -- Detect "YOUR TEAM FELL!" (ReviveUI) or "THE RAID FAILED..." (RaidResult) in ANY farm mode (locale-independent)
    if os.clock() >= (state.nextFailScanAt or 0) then
        state.nextFailScanAt = os.clock() + 1.5
        local fail = detectFailureModal(m)
        if fail.isRevive or fail.isRaidFailed then
            local inRaidContext = (effectiveMode == "Raid") or liveInRaid or (liveParty ~= nil)

            -- 1. Dismiss ReviveUI properly via Revive:InvokeServer("giveup") + ReviveUI.Event({ op = "close" })
            --    (Calling Raid("back")/Raid("leave") alone leaves ReviveUI stuck open at countdown 0!)
            if fail.isRevive then
                invokeRF("Revive", "giveup")
                if m.ReviveUI and type(m.ReviveUI.Event) == "function" then
                    safeCallGame(m.ReviveUI.Event, { op = "close" })
                end
                if fail.reviveFrame and fail.reviveFrame:IsA("GuiObject") then
                    pcall(function() fail.reviveFrame.Visible = false end)
                end
                task.wait(0.25)
            end

            -- 2. Dismiss RaidResult modal if open
            if fail.isRaidFailed then
                invokeRF("Raid", "back")
                if fail.raidResultFrame and fail.raidResultFrame:IsA("GuiObject") then
                    pcall(function() fail.raidResultFrame.Visible = false end)
                end
                task.wait(0.2)
            end

            -- 3. Auto-downgrade Raid difficulty / skip Normal boss (debounced 18s) & cleanly leave/restart Raid
            --    Only attribute failure if we actually know which boss failed (liveBoss or lastRaidBoss);
            --    leftover modals from before script reload are dismissed cleanly without blaming the new boss.
            if inRaidContext then
                local bossKey = liveBoss or state.lastRaidBoss
                if bossKey then
                    local curDiff = liveDiff or state.lastRaidDiff or pickRaidDiffIndex(cfg, power, bossKey)
                    local nextDiff = math.max(1, curDiff - 1)
                    local diffNames = { "Normal", "Nightmare", "Abyss" }
                    if (os.clock() - (state.lastRaidFailAt or 0)) >= 18.0 then
                        state.lastRaidFailAt = os.clock()
                        if curDiff > 1 and (cfg.RaidDiff == "Auto" or cfg.KaiTunMode) then
                            state.raidFailDowngrade[bossKey] = {
                                maxDiff = nextDiff,
                                untilPower = math.floor(power * 1.15),
                                untilTime = os.clock() + 900,
                            }
                            flashAction(string.format("Raid Failed (%s) -> Dropped to %s!", diffNames[curDiff] or "?", diffNames[nextDiff] or "Normal"), "farm", 4.5)
                            pushLog(string.format("Raid failed on %s (%s) @ %s Power -> downgraded to %s for 15m or until %s Power",
                                bossKey, diffNames[curDiff] or "?", formatShort(power), diffNames[nextDiff] or "Normal", formatShort(math.floor(power * 1.15))))
                        elseif curDiff <= 1 and cfg.KaiTunMode then
                            state.raidBossSkip[bossKey] = {
                                untilPower = math.floor(power * 1.20),
                                untilTime = os.clock() + 1200,
                            }
                            flashAction(string.format("Normal %s too strong -> Skipping 20m & falling back!", bossKey), "farm", 4.5)
                            pushLog(string.format("Raid failed on %s (Normal) @ %s Power -> skipping boss for 20m or until %s Power",
                                bossKey, formatShort(power), formatShort(math.floor(power * 1.20))))
                        else
                            flashAction("Team Fell -> Gave Up & restarting Raid cleanly...", "farm", 3.5)
                        end
                    end
                else
                    flashAction("Dismissed leftover Raid failure modal", "farm", 2.5)
                end
                invokeRF("Raid", "back")
                task.wait(0.2)
                invokeRF("Raid", "leave")
                task.wait(0.35)
                state.lastRaidBoss = nil
                state.lastRaidDiff = nil
                state.nextFarmAt = 0
            else
                flashAction("Team Fell -> Gave Up & resuming " .. tostring(effectiveMode), "farm", 3.0)
                state.nextFarmAt = 0
            end
            return true
        end
    end

    if os.clock() < state.nextFarmAt then return false end

    if effectiveMode == "Raid" then
        if d.raidAuto ~= true then
            fireRE("Setting", "raidAuto", true)
        end
        local bossKey = cfg.RaidBoss or "raid_gun"
        local diffIdx = pickRaidDiffIndex(cfg, power, bossKey)
        local diffName = ({ "Normal", "Nightmare", "Abyss" })[diffIdx] or "Normal"
        state.nextFarmAt = os.clock() + 8.0
        local liveMismatch = (liveInRaid or liveParty ~= nil) and (
            (liveBoss ~= nil and liveBoss ~= bossKey)
            or (liveDiff ~= nil and liveDiff ~= diffIdx)
        )
        local targetChanged = liveMismatch
            or (state.lastRaidBoss ~= nil and state.lastRaidBoss ~= bossKey)
            or (state.lastRaidDiff ~= nil and state.lastRaidDiff ~= diffIdx)
        -- If already inside the exact desired boss & difficulty, do not disturb it
        if liveInRaid and liveBoss == bossKey and liveDiff == diffIdx then
            state.lastRaidBoss = bossKey
            state.lastRaidDiff = diffIdx
            return false
        end
        -- If target raid boss or difficulty changed (e.g. Gun Devil <-> Twin Devils, or Abyss -> Nightmare), leave current raid first
        if targetChanged then
            invokeRF("Raid", "back")
            task.wait(0.2)
            invokeRF("Raid", "leave")
            task.wait(0.45)
        end
        local okC, resC = invokeRF("Raid", "create", diffIdx, bossKey)
        if not (okC and type(resC) == "table" and resC.ok) and (state.lastRaidBoss ~= bossKey or state.lastRaidDiff ~= diffIdx) then
            local msgLow = (type(resC) == "table" and type(resC.msg) == "string") and resC.msg:lower() or ""
            if msgLow:find("already", 1, true) or msgLow:find("raid", 1, true) or msgLow:find("active", 1, true) or msgLow:find("party", 1, true) then
                invokeRF("Raid", "back")
                task.wait(0.2)
                invokeRF("Raid", "leave")
                task.wait(0.45)
                okC, resC = invokeRF("Raid", "create", diffIdx, bossKey)
            end
        end
        if okC and type(resC) == "table" and resC.ok then
            state.lastRaidBoss = bossKey
            state.lastRaidDiff = diffIdx
            task.wait(0.25)
            invokeRF("Raid", "start")
            flashAction(string.format("Started Solo Raid: %s (%s)", bossKey, diffName), "farm", 2.5)
            return true
        end
    elseif effectiveMode == "Story" then
        local wantAuto = (cfg.StoryAutoMode == "repeat") and "repeat" or true
        if d.storyAuto ~= wantAuto then
            fireRE("Setting", "storyAuto", wantAuto)
        end
        state.nextFarmAt = os.clock() + 10.0
        if m.Story and type(m.Story.Continue) == "function" then
            local diffMap = { Normal = 1, Hard = 2, Nightmare = 3, Abyss = 4 }
            local diffId = diffMap[cfg.StoryDiff or "Normal"] or 1
            local okN, stg = safeCallGame(m.Story.Continue, d, diffId)
            if okN and type(stg) == "number" and stg >= 1 then
                local okRun, resRun = invokeRF("Story", "run", stg, diffId)
                if okRun and type(resRun) == "table" and resRun.ok then
                    flashAction(string.format("Started Story Stage %d (%s)", stg, cfg.StoryDiff), "farm", 2.2)
                    return true
                end
            end
        end
    elseif effectiveMode == "Infinite" then
        state.nextFarmAt = os.clock() + 15.0
        if d.raidAuto == true then
            fireRE("Setting", "raidAuto", false)
        end
        if m.UI and type(m.UI.EnterInfinite) == "function" then
            safeCallGame(m.UI.EnterInfinite)
        end
    end
    return false
end

local function stepSummonAndSniper(cfg, d)
    if os.clock() < state.nextRollAt then return false end
    local m = loadModules()
    if not m.Defs then return false end

    local now = serverNow()
    local feat = APL.GetFeaturedInfo()

    -- 1. Auto Free 10x Summon
    if cfg.AutoFreeSummon and type(m.Defs.FreeLeft) == "function" then
        local okF, left = safeCallGame(m.Defs.FreeLeft, d, now)
        if okF and (tonumber(left) or 999) <= 0 then
            state.nextRollAt = os.clock() + 2.5
            local okR, resR = invokeRF("Roll", 10, nil, "free", feat.id, nil)
            if okR and type(resR) == "table" and resR.ok then
                flashAction("Claimed Free 10x Summon!", "summon", 2.5)
                return true
            end
        end
    end

    -- 2. Banner Sniper
    if not cfg.AutoBannerSniper then return false end
    local gems = tonumber(d.gems) or 0
    local keepGems = tonumber(cfg.SniperKeepGems) or 0
    if gems <= keepGems then return false end

    local bannerId = nil
    local featArg = nil
    local targetLabel = ""

    if cfg.SniperBannerMode == "Event" then
        bannerId = cfg.SniperEventId
        local bDef = bannerId and m.Defs.BannerById and m.Defs.BannerById[bannerId]
        local isLive = false
        if bDef and type(m.Defs.BannerLive) == "function" then
            local okL, liveRes = safeCallGame(m.Defs.BannerLive, bDef, now)
            isLive = okL and liveRes == true
        end
        if not bDef or not isLive then
            for _, eb in ipairs(APL.GetLiveEventBanners()) do
                if eb.live then
                    bannerId = eb.id
                    bDef = m.Defs.BannerById and m.Defs.BannerById[bannerId]
                    isLive = bDef ~= nil
                    break
                end
            end
        end
        if not bDef or not isLive then
            return false
        end
        if cfg.SniperStopOwned and type(bDef.featured) == "table" and #bDef.featured > 0 and type(d.owned) == "table" then
            local allOwned = true
            for _, fid in ipairs(bDef.featured) do
                if not d.owned[fid] then
                    allOwned = false
                    break
                end
            end
            if allOwned then return false end
        end
        targetLabel = bDef.name or bannerId
    else
        -- Standard 20-min rotating banner
        local wanted = type(cfg.SniperWanted) == "table" and cfg.SniperWanted or {}
        if not feat.id or wanted[feat.id] ~= true then
            return false
        end
        if cfg.SniperStopOwned and type(d.owned) == "table" and d.owned[feat.id] then
            return false
        end
        featArg = feat.id
        targetLabel = feat.name
    end

    local tier = cfg.SniperTier or "normal"
    local batch = math.clamp(math.floor(tonumber(cfg.SniperBatch) or 10), 1, 50)
    local tierDef = m.Defs.TierById and m.Defs.TierById[tier]
    local unitCost = (type(tierDef) == "table" and tonumber(tierDef.cost))
        or (tier == "diamond" and 7500)
        or (tier == "gold" and 1500)
        or (tonumber(m.Defs.RollCost) or 100)
    local totalCost = unitCost * batch
    if (gems - totalCost) < keepGems then return false end

    local waitGap = 1.5
    if type(m.Defs.SummonWait) == "function" then
        local okW, w = safeCallGame(m.Defs.SummonWait, batch)
        if okW and type(w) == "number" then waitGap = math.max(1.0, w + 0.15) end
    end
    state.nextRollAt = os.clock() + waitGap

    local okRoll, resRoll = invokeRF("Roll", batch, bannerId, nil, featArg, tier)
    if okRoll and type(resRoll) == "table" and resRoll.ok then
        flashAction(string.format("Banner Snipe x%d (%s · %s)", batch, targetLabel, tier), "summon", 2.0)
        if cfg.SniperStopOwned and featArg then
            local nd = getData()
            if nd and type(nd.owned) == "table" and nd.owned[featArg] then
                flashAction("SNIPED WANTED UNIT: " .. targetLabel .. "!", "snipe", 4.0)
                if cfg.WebhookEnabled and cfg.WebhookNotifySnipe then
                    task.spawn(APL.SendWebhook, "Banner Sniper HIT: " .. targetLabel, "Pulled wanted featured unit on Standard Banner!", 0xF266A5)
                end
            end
        end
        return true
    end
    return false
end

local function sameTeamSet(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    local setA, setB = {}, {}
    local cntA, cntB = 0, 0
    for _, v in pairs(a) do
        if type(v) == "string" and v ~= "" and not setA[v] then
            setA[v] = true
            cntA += 1
        end
    end
    for _, v in pairs(b) do
        if type(v) == "string" and v ~= "" and not setB[v] then
            setB[v] = true
            cntB += 1
        end
    end
    if cntA ~= cntB then return false end
    for k in pairs(setA) do
        if not setB[k] then return false end
    end
    return true
end

function APL.BuildBestTeam(d)
    d = d or getData()
    local m = loadModules()
    if type(d) ~= "table" or type(d.owned) ~= "table" or not m.Defs or not m.Defs.Chars then
        return {}
    end

    local maxSlots = tonumber(m.Defs.TeamSize) or 4
    local lvMap = type(d.lv) == "table" and d.lv or {}
    local evoMap = type(d.evo) == "table" and d.evo or {}
    local curTeamSet = {}
    for _, cid in pairs(type(d.team) == "table" and d.team or {}) do
        if type(cid) == "string" and cid ~= "" then curTeamSet[cid] = true end
    end

    -- Priority meta scores from verified tier lists + Rimuru/Shizu & Asta/Yuno synergy cores
    local META_BONUS = {
        soulking = 16000, herox = 12500, moonfang = 11500, lioness = 11000, despair = 10000,
        windspirit = 8900, tempest = 8850, flamemask = 8750, antimagic = 8400,
        overseer = 7800, knight = 7700,
        sorcerer = 7200, pride = 6900, herohunter = 6800,
        scientist = 6200, gemmaster = 5200, reaper = 4800,
    }

    local candidates = {}
    for cid, ownVal in pairs(d.owned) do
        if ownVal ~= nil and ownVal ~= false and type(cid) == "string" and not cid:match("^test_") then
            local cDef = m.Defs.Chars[cid]
            if type(cDef) == "table" then
                local blocked = false
                if m.TavernUI and type(m.TavernUI.Blocked) == "function" then
                    local okB, resB = safeCallGame(m.TavernUI.Blocked, cid)
                    if okB and resB == true then blocked = true end
                end
                if not blocked then
                    local rarity = tonumber(cDef.rarity or cDef.r) or 1
                    local isDivine = (cDef.divine == true) or ((tonumber(cDef.starRank) or 0) >= 9)
                    local isSecret = (not isDivine) and (
                        (tonumber(cDef.starRank) or 0) >= 8
                        or (type(m.Defs.IsSecret) == "function" and select(2, safeCallGame(m.Defs.IsSecret, cid)) == true)
                    )
                    local curLv = tonumber(lvMap[cid]) or 1
                    local isEvo = evoMap[cid] == true
                    local stars = tonumber(ownVal) or 0
                    local role = tostring(cDef.role or cDef.class or "")
                    local elem = tostring(cDef.elem or "")
                    local statScore = 0
                    if m.Meta and type(m.Meta.FighterStats) == "function" then
                        local okF, fs = safeCallGame(m.Meta.FighterStats, d, cid)
                        if okF and type(fs) == "table" then
                            statScore = (tonumber(fs.atk) or 0) * 1.4 + (tonumber(fs.hp) or 0) * 0.15
                        end
                    end
                    local tierBonus = isDivine and 220000 or (isSecret and 160000 or (rarity * 25000))
                    local score = tierBonus
                        + (META_BONUS[cid] or 0)
                        + (isEvo and 2200 or 0)
                        + curLv * 45
                        + stars * 400
                        + statScore * 0.4
                        + (elem == "water" and 450 or 0)
                        + (curTeamSet[cid] and 120 or 0)
                    table.insert(candidates, {
                        id = cid,
                        rarity = rarity,
                        isDivine = isDivine,
                        isSecret = isSecret,
                        role = role,
                        elem = elem,
                        score = score,
                    })
                end
            end
        end
    end

    table.sort(candidates, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.id < b.id
    end)

    local chosen = {}
    local pickedSet = {}
    local function pick(cid)
        if #chosen >= maxSlots or pickedSet[cid] then return false end
        pickedSet[cid] = true
        table.insert(chosen, cid)
        return true
    end

    local byId = {}
    for _, c in ipairs(candidates) do byId[c.id] = c end

    -- 1. Always slot Divine (9★) & Secret (8★) carries first so they are NEVER benched by Mythic pairs
    for _, c in ipairs(candidates) do
        if #chosen >= maxSlots then break end
        if c.isDivine or c.isSecret then
            pick(c.id)
        end
    end

    -- 2. Fill remaining slots with Rimuru + Shizu (Wave-start Armor Break) first, then Asta + Yuno if 2+ slots remain
    --    (With 1 Secret: Secret + Rimuru + Shizu + Wind Spirit Mage -> replaces Asta first!)
    --    (With 2 Secrets: 2 Secrets + Rimuru + Shizu!)
    if (#chosen + 2) <= maxSlots and byId.tempest and byId.flamemask then
        pick("tempest")
        pick("flamemask")
    end
    if (#chosen + 2) <= maxSlots and byId.antimagic and byId.windspirit then
        pick("antimagic")
        pick("windspirit")
    end

    -- 3. Fill any remaining slots with highest-scoring candidates (e.g. Wind Spirit Mage / Tank / Buffer)
    for _, c in ipairs(candidates) do
        if #chosen >= maxSlots then break end
        pick(c.id)
    end
    return chosen
end

function APL.EquipBestTeamNow()
    local d = getData()
    if not d then return false, "No game data" end
    local best = APL.BuildBestTeam(d)
    if #best == 0 then return false, "No available owned units" end
    if sameTeamSet(d.team or {}, best) then
        return true, "Already optimal (" .. table.concat(best, ", ") .. ")"
    end
    local ok = fireRE("SetTeam", best)
    if not ok then
        return false, "SetTeam failed"
    end
    for _ = 1, 6 do
        task.wait(0.15)
        local freshD = getData()
        if freshD and sameTeamSet(freshD.team or {}, best) then
            flashAction("Equipped Best Team: " .. table.concat(best, ", "), "upgrade", 3.0)
            return true, table.concat(best, ", ")
        end
    end
    pushLog("SetTeam sent (" .. table.concat(best, ", ") .. "); awaiting server sync")
    return false, "Sent SetTeam; blocked in current state or awaiting sync"
end

function APL.UnequipAllNow()
    local ok = fireRE("SetTeam", {})
    if not ok then
        return false, "SetTeam failed"
    end
    for _ = 1, 5 do
        task.wait(0.15)
        local freshD = getData()
        if freshD and (type(freshD.team) ~= "table" or next(freshD.team) == nil) then
            flashAction("Unequipped all team units", "upgrade", 2.2)
            return true, "Unequipped all"
        end
    end
    pushLog("Sent SetTeam {}; awaiting server sync")
    return false, "Sent Unequip All; awaiting server sync"
end

local function scoreGearForRole(m, gObj, role)
    if type(gObj) ~= "table" or not m.Equip or type(m.Equip.Def) ~= "function" then
        return 0, nil
    end
    local okD, gDef = safeCallGame(m.Equip.Def, gObj.t)
    if not okD or type(gDef) ~= "table" then
        return 0, nil
    end
    local okP, eqPow = safeCallGame(m.Equip.Power, gObj)
    local pwr = okP and tonumber(eqPow) or 0
    local tplR = tonumber(gDef.r) or 1
    local dropR = tonumber(gObj.r) or 1
    local lv = tonumber(gObj.l or gObj.lv or gObj.plus or gObj.u) or 0
    local score = tplR * 1000 + dropR * 350 + lv * 140 + pwr * 8 + (gDef.pv and 250 or 0)

    local statWeights
    if role == "tank" then
        statWeights = { hp = 260, dr = 280, heal = 200, dodge = 180, ls = 140, atk = 80, spd = 70 }
    elseif role == "healer" or role == "support" then
        statWeights = { sp = 260, en = 260, heal = 240, hp = 160, spd = 140, dr = 130, atk = 90 }
    else
        statWeights = { atk = 260, critDmg = 240, crit = 220, spd = 200, sp = 180, ls = 100, hp = 60 }
    end
    if type(gDef.stats) == "table" then
        for _, st in ipairs(gDef.stats) do
            score += (statWeights[st] or 75)
        end
    end
    return score, gDef.t or gObj.t
end

local function buildBestGearPlan(d)
    local m = loadModules()
    if type(d) ~= "table" or type(d.gear) ~= "table" or not m.Equip then
        return {}
    end
    local team = type(d.team) == "table" and d.team or {}
    local maxGearSlots = (m.Meta and tonumber(m.Meta.GearSlots)) or 2
    local equipMap = type(d.equip) == "table" and d.equip or {}

    local usedGids = {}
    local plan = {}

    for _, cid in ipairs(team) do
        if type(cid) == "string" and cid ~= "" then
            local cDef = m.Defs and m.Defs.Chars and m.Defs.Chars[cid]
            local role = tostring(type(cDef) == "table" and (cDef.role or cDef.class) or "dps")
            local candList = {}
            for gid, gObj in pairs(d.gear) do
                if not usedGids[gid] and type(gObj) == "table" then
                    local sc = scoreGearForRole(m, gObj, role)
                    if sc > 0 then
                        table.insert(candList, { gid = gid, t = gObj.t, score = sc })
                    end
                end
            end
            table.sort(candList, function(a, b)
                if a.score ~= b.score then return a.score > b.score end
                return tostring(a.gid) < tostring(b.gid)
            end)

            local curSlots = type(equipMap[cid]) == "table" and equipMap[cid] or {}
            local chosenTpls = {}
            local unitActions = {}
            for slotIdx = 1, maxGearSlots do
                local curGid = curSlots[slotIdx]
                local curObj = (type(curGid) == "string" and curGid ~= "") and d.gear[curGid] or nil
                local curScore = (curObj and not usedGids[curGid]) and scoreGearForRole(m, curObj, role) or -1
                if curObj and not usedGids[curGid] and chosenTpls[curObj.t] then
                    curScore = -1
                end

                local pickCand = nil
                for _, c in ipairs(candList) do
                    if not usedGids[c.gid] and not chosenTpls[c.t] then
                        pickCand = c
                        break
                    end
                end

                if pickCand and (curScore < 0 or pickCand.score > curScore * 1.04) then
                    usedGids[pickCand.gid] = true
                    chosenTpls[pickCand.t] = true
                    if curGid ~= pickCand.gid then
                        table.insert(unitActions, { cid = cid, slot = slotIdx, gid = pickCand.gid })
                    end
                elseif curObj and not usedGids[curGid] then
                    usedGids[curGid] = true
                    chosenTpls[curObj.t] = true
                end
            end
            for _, actItem in ipairs(unitActions) do
                table.insert(plan, actItem)
            end
        end
    end
    return plan
end

function APL.EquipBestGearNow()
    local d = getData()
    local m = loadModules()
    if not d or not m.Equip then return false, "No game data" end
    local plan = buildBestGearPlan(d)
    if #plan == 0 then
        return true, "Best gear already equipped"
    end
    local equippedCount = 0
    for _, stepItem in ipairs(plan) do
        if m.Meta and type(m.Meta.Wearer) == "function" then
            local okW, wCid, wSlot = safeCallGame(m.Meta.Wearer, d, stepItem.gid)
            if okW and type(wCid) == "string" and wCid ~= "" and (wCid ~= stepItem.cid or wSlot ~= stepItem.slot) then
                invokeRF("Gear", "unequip", wCid, wSlot)
                task.wait(0.15)
            end
        end
        local okE, resE = invokeRF("Gear", "equip", stepItem.cid, stepItem.slot, stepItem.gid)
        if okE and type(resE) == "table" and resE.ok then
            equippedCount += 1
        end
        task.wait(0.15)
    end
    if equippedCount > 0 then
        flashAction("Equipped " .. tostring(equippedCount) .. " best gear item(s)!", "upgrade", 2.8)
        return true, "Equipped " .. tostring(equippedCount) .. " gear"
    end
    return false, "Gear equip failed"
end

function APL.UnequipAllGearNow()
    local d = getData()
    if not d then return false, "No game data" end
    local equipMap = type(d.equip) == "table" and d.equip or {}
    local removed = 0
    for cid, slots in pairs(equipMap) do
        if type(cid) == "string" and type(slots) == "table" then
            for slotIdx, gid in pairs(slots) do
                if type(gid) == "string" and gid ~= "" then
                    local okU, resU = invokeRF("Gear", "unequip", cid, tonumber(slotIdx) or slotIdx)
                    if okU and type(resU) == "table" and resU.ok then
                        removed += 1
                    end
                    task.wait(0.12)
                end
            end
        end
    end
    flashAction("Unequipped " .. tostring(removed) .. " gear item(s)", "upgrade", 2.2)
    return true, "Unequipped " .. tostring(removed) .. " gear"
end

local SUPPORT_CREST_UNITS = {
    windspirit = true,
    scientist = true,
    hawk = true,
    silverprincess = true,
    princess = true,
    goldengangstar = true,
    gangstar = true,
}

local function getCrestRoleGroup(m, cid)
    if SUPPORT_CREST_UNITS[cid] then return "support" end
    local cDef = m and m.Defs and m.Defs.Chars and m.Defs.Chars[cid]
    if type(cDef) == "table" then
        local role = tostring(cDef.role or ""):lower()
        local cls = tostring(cDef.class or ""):lower()
        if role == "tank" or cls == "tank" then return "tank" end
        if role == "support" or role == "healer" or cls == "support" or cls == "healer" then
            return "support"
        end
    end
    return "dps"
end

-- Exact role progression chart:
--   DPS:     Crimson Insight (crest_sharingan) -> Phoenix (crest_phoenix) -> Drums of Liberation (crest_drums) -> Void/Celestial
--   Support: Frozen Soul (crest_frozen) -> Twin Dragon Sovereign (crest_twin) -> Celestial/Void
--   Tank:    Eternal Dragon (crest_dragon) -> Moonlight Miracle (crest_moon) -> Celestial/Void
local CREST_ROLE_SCORES = {
    dps = {
        crest_void = 520, crest_celestial = 500,
        crest_drums = 420, crest_twin = 360, crest_moon = 310,
        crest_phoenix = 300, crest_susanoo = 290, crest_dragon = 220,
        crest_sharingan = 200, crest_water = 195, crest_frozen = 150,
        crest_thunder = 115, crest_wings = 110, crest_fire = 105,
    },
    support = {
        crest_celestial = 520, crest_void = 500,
        crest_twin = 420, crest_drums = 340, crest_moon = 330,
        crest_frozen = 270, crest_dragon = 240, crest_phoenix = 220, crest_susanoo = 220,
        crest_water = 160, crest_sharingan = 150,
        crest_wings = 115, crest_fire = 110, crest_thunder = 105,
    },
    tank = {
        crest_celestial = 520, crest_void = 500,
        crest_moon = 420, crest_twin = 330, crest_drums = 310,
        crest_dragon = 300, crest_susanoo = 250, crest_phoenix = 210,
        crest_water = 160, crest_sharingan = 150, crest_frozen = 140,
        crest_fire = 115, crest_wings = 105, crest_thunder = 100,
    },
}

local function crestScoreForRole(m, crestId, roleGroup)
    if type(crestId) ~= "string" or crestId == "" then return 0 end
    local tbl = CREST_ROLE_SCORES[roleGroup] or CREST_ROLE_SCORES.dps
    if tbl[crestId] then return tbl[crestId] end
    local def = m and m.Crests and m.Crests.Defs and m.Crests.Defs[crestId]
    local r = tonumber(type(def) == "table" and def.r) or 0
    return r * 100
end

local function isCrestSatisfiedForRole(m, crestId, roleGroup, minR, matchRole)
    local def = crestId and m and m.Crests and m.Crests.Defs and m.Crests.Defs[crestId]
    local r = tonumber(type(def) == "table" and def.r) or 0
    if r >= 5 then return true end -- Secret (Void Monarch / Celestial Sovereign) always satisfies!
    if not matchRole then
        return r >= minR
    end
    if minR >= 5 then return false end
    if minR == 4 then
        if roleGroup == "dps" then return crestId == "crest_drums" end
        if roleGroup == "support" then return crestId == "crest_twin" end
        if roleGroup == "tank" then return crestId == "crest_moon" end
        return r >= 4
    elseif minR == 3 then
        if roleGroup == "dps" then
            return crestId == "crest_phoenix" or crestId == "crest_susanoo" or crestId == "crest_drums"
        elseif roleGroup == "support" then
            return crestId == "crest_frozen" or crestId == "crest_twin"
        elseif roleGroup == "tank" then
            return crestId == "crest_dragon" or crestId == "crest_moon"
        end
        return r >= 3
    else
        if roleGroup == "dps" then
            return crestId == "crest_sharingan" or crestId == "crest_water"
                or crestId == "crest_phoenix" or crestId == "crest_susanoo" or crestId == "crest_drums"
        elseif roleGroup == "support" then
            return crestId == "crest_frozen" or crestId == "crest_twin"
        elseif roleGroup == "tank" then
            return r >= 2
        end
        return r >= 2
    end
end

local function stepCrestReroll(cfg, d)
    if not cfg.AutoCrestReroll or os.clock() < (state.nextCrestAt or 0) then return false end
    local m = loadModules()
    if not m.Crests or not m.Crests.Defs then return false end
    state.nextCrestAt = os.clock() + 0.45

    local crestsMap = type(d.crests) == "table" and d.crests or {}
    local matchRole = cfg.CrestMatchRole ~= false

    local function shouldReplaceCrest(cid, oldCrestId, newCrestId)
        if type(newCrestId) ~= "string" or newCrestId == "" then return false end
        local oldDef = oldCrestId and m.Crests.Defs[oldCrestId]
        local newDef = m.Crests.Defs[newCrestId]
        local oldR = tonumber(type(oldDef) == "table" and oldDef.r) or 0
        local newR = tonumber(type(newDef) == "table" and newDef.r) or 0
        if oldR >= 5 and newR < 5 then return false end
        if matchRole then
            local rg = getCrestRoleGroup(m, cid)
            return crestScoreForRole(m, newCrestId, rg) > crestScoreForRole(m, oldCrestId, rg)
        end
        return newR > oldR or (newR == oldR and oldCrestId == nil)
    end

    -- 1. Resolve any pending replacement left open cleanly (game stores { k = cid, c = crestId })
    if type(d.crestPending) == "table" then
        local pendCrestId = d.crestPending.c or d.crestPending.crest
        local pendCid = d.crestPending.k or d.crestPending.key or d.crestPending.cid or ""
        if type(pendCrestId) == "string" and pendCrestId ~= "" then
            local oldCrestId = d.crestPending.old or crestsMap[pendCid]
            if shouldReplaceCrest(pendCid, oldCrestId, pendCrestId) then
                local okR, resR = invokeRF("Crest", "replace")
                if okR and type(resR) == "table" and resR.ok then
                    if pendCid ~= "" then crestsMap[pendCid] = pendCrestId end
                    d.crestPending = nil
                    local def = m.Crests.Defs[pendCrestId]
                    flashAction(string.format("Crest UPGRADE: %s -> %s!", tostring(pendCid), tostring(def and def.name or pendCrestId)), "snipe", 3.2)
                    return true
                end
            else
                local okK, resK = invokeRF("Crest", "keep")
                if okK and type(resK) == "table" and resK.ok then
                    d.crestPending = nil
                    return true
                end
            end
        end
    end

    local tokens = tonumber(d.crestTokens) or 0
    local keepTokens = math.max(0, tonumber(cfg.CrestKeepTokens) or 50)
    local rollCost = tonumber(m.Crests.RollCost) or 1
    if tokens < rollCost or (tokens - rollCost) < keepTokens then
        return false
    end

    local minR = math.clamp(tonumber(cfg.CrestMinRarity) or 3, 2, 5)

    -- 2. Select target unit needing a Crest upgrade
    local targets = {}
    if cfg.CrestTargetMode == "Unit" then
        local u = tostring(cfg.CrestTargetUnit or "")
        if u ~= "" and d.owned and d.owned[u] ~= nil and d.owned[u] ~= false then
            table.insert(targets, u)
        end
    else
        local team = type(d.team) == "table" and d.team or {}
        for _, cid in ipairs(team) do
            if type(cid) == "string" and cid ~= "" then
                local cDef = m.Defs and m.Defs.Chars and m.Defs.Chars[cid]
                local uRar = tonumber(type(cDef) == "table" and (cDef.rarity or cDef.r)) or 1
                if cfg.CrestTargetMode ~= "MythicPlus" or uRar >= 4 then
                    table.insert(targets, cid)
                end
            end
        end
    end

    local pickCid = nil
    local pickRole = "dps"
    local askRarity = minR
    for _, cid in ipairs(targets) do
        local rg = getCrestRoleGroup(m, cid)
        if not isCrestSatisfiedForRole(m, crestsMap[cid], rg, minR, matchRole) then
            pickCid = cid
            pickRole = rg
            if matchRole and rg == "support" and minR == 3 then
                askRarity = 2 -- Support jumps Epic (Frozen Soul) -> Mythic (Twin Dragon)
            else
                askRarity = minR
            end
            break
        end
    end

    -- Phase 2 in Kai-Tun: once all team units have their Mythic BiS (Drums/Twin/Moon), safely chase Secret (r=5) on #1 carry if surplus tokens (>= 1000)
    if not pickCid and cfg.KaiTunMode and minR == 4 and tokens >= math.max(1000, keepTokens + 500) then
        for _, cid in ipairs(targets) do
            local curId = crestsMap[cid]
            local curDef = curId and m.Crests.Defs[curId]
            local curR = tonumber(type(curDef) == "table" and curDef.r) or 0
            if curR < 5 then
                pickCid = cid
                pickRole = getCrestRoleGroup(m, cid)
                askRarity = 5 -- Secret ONLY: never touches equipped Mythic BiS until Secret hits!
                break
            end
        end
    end

    if not pickCid then
        return false
    end

    -- Sync skip settings cleanly for rarities below askRarity so roll UX stays clean
    if state.crestSkipSyncedTier ~= askRarity then
        state.crestSkipSyncedTier = askRarity
        for rIdx = 1, 4 do
            fireRE("Setting", "crestSkip", { rIdx, rIdx < askRarity })
        end
    end

    state.nextCrestAt = os.clock() + 0.35
    local okA, resA = invokeRF("Crest", "auto", { pickCid, askRarity })
    if not okA or type(resA) ~= "table" or not resA.ok then
        return false
    end
    local payload = type(resA.res) == "table" and resA.res or resA
    local rolledId = payload.crest
    if payload.pending and rolledId then
        local oldCrestId = payload.old or crestsMap[pickCid]
        if shouldReplaceCrest(pickCid, oldCrestId, rolledId) then
            local okRep, resRep = invokeRF("Crest", "replace")
            if okRep and (type(resRep) ~= "table" or resRep.ok ~= false) then
                crestsMap[pickCid] = rolledId
                local def = m.Crests.Defs[rolledId]
                flashAction(string.format("Crest BiS HIT! %s (%s) -> %s", pickCid, pickRole:upper(), tostring(def and def.name or rolledId)), "snipe", 3.5)
            end
        else
            invokeRF("Crest", "keep")
            local def = m.Crests.Defs[rolledId]
            state.thought = string.format("Skipped off-role %s for %s (%s) · hunting BiS", tostring(def and def.name or rolledId), pickCid, pickRole:upper())
            state.thoughtKind = "upgrade"
        end
        return true
    elseif payload.hit and rolledId then
        crestsMap[pickCid] = rolledId
        local def = m.Crests.Defs[rolledId]
        flashAction(string.format("Crest HIT! %s (%s) -> %s", pickCid, pickRole:upper(), tostring(def and def.name or rolledId)), "snipe", 3.5)
        return true
    elseif rolledId and m.Crests.Defs[rolledId] then
        local def = m.Crests.Defs[rolledId]
        state.thought = string.format("Rolling %s Crest (%s) -> %s (%d left)", pickCid, pickRole:upper(), tostring(def.name or rolledId), tokens - rollCost)
        state.thoughtKind = "upgrade"
        return true
    end
    return false
end

function APL.SalvageTrashGearNow()
    local d = getData()
    local m = loadModules()
    if type(d) ~= "table" or type(d.gear) ~= "table" then return 0, "No gear data" end

    local trash = {}
    for gid, gObj in pairs(d.gear) do
        if type(gid) == "string" and type(gObj) == "table" then
            local isLocked = gObj.lk == true
            local isUpgraded = (tonumber(gObj.l or gObj.lv or gObj.plus or gObj.u) or 0) > 0
            local worn = false
            if m.Meta and type(m.Meta.Wearer) == "function" then
                local okW, wCid = safeCallGame(m.Meta.Wearer, d, gid)
                if okW and type(wCid) == "string" and wCid ~= "" then worn = true end
            end
            if not worn and type(d.equip) == "table" then
                for _, slots in pairs(d.equip) do
                    if type(slots) == "table" then
                        for _, eqGid in pairs(slots) do
                            if eqGid == gid then worn = true; break end
                        end
                    end
                    if worn then break end
                end
            end

            local dropR = tonumber(gObj.r) or 1
            local tplR = dropR
            if m.Equip and type(m.Equip.Def) == "function" then
                local okD, gDef = safeCallGame(m.Equip.Def, gObj.t)
                if okD and type(gDef) == "table" and tonumber(gDef.r) then
                    tplR = tonumber(gDef.r)
                end
            end

            local qual = 0
            if m.Equip and type(m.Equip.Quality) == "function" then
                local okQ, qVal = safeCallGame(m.Equip.Quality, gObj)
                if okQ and type(qVal) == "number" then qual = qVal end
            end

            -- Strictly protect: Equipped, Locked, Upgraded (+1+), Mythic/Limited/Secret/Divine (r>=5), and Grade S/X (>=0.90)
            if not worn and not isLocked and not isUpgraded and dropR <= 4 and tplR <= 4 and qual < 0.90 then
                table.insert(trash, gid)
            end
        end
    end

    if #trash == 0 then
        return 0, "No trash gear to salvage"
    end

    local totalSalvaged = 0
    local totalGems = 0
    local totalOre = 0
    local idx = 1
    while idx <= #trash do
        local chunk = {}
        for j = idx, math.min(#trash, idx + 39) do
            table.insert(chunk, trash[j])
        end
        local okS, resS = invokeRF("Gear", "salvagemany", chunk)
        if okS and type(resS) == "table" and resS.ok then
            totalSalvaged += #chunk
            totalGems += tonumber(resS.gems) or 0
            totalOre += tonumber(resS.ore) or 0
        else
            break
        end
        idx += 40
        task.wait(0.25)
    end

    if totalSalvaged > 0 then
        local msg = string.format("Salvaged %d trash gear (+%s Gems, +%s Ore)", totalSalvaged, formatShort(totalGems), formatShort(totalOre))
        flashAction(msg, "claim", 3.5)
        return totalSalvaged, msg
    end
    return 0, "Salvage request failed"
end

local function syncNativeAutoKeep(d)
    if state.autoKeepSynced then return end
    local cur = type(d.autoKeep) == "table" and d.autoKeep or {}
    -- Keep Mythics (all tiers) + Grade S Legendary; auto-salvage Common, Epic, and sub-S Legendary on drop.
    -- Game guarantees Limited, Secret, Crafted, and X-grade pieces are NEVER auto-salvaged.
    local want = { common = "", epic = "", legendary = "S", mythic = "SABCD" }
    local same = (cur.common == want.common)
        and (cur.epic == want.epic)
        and (cur.legendary == want.legendary)
        and (cur.mythic == want.mythic)
    if same then
        state.autoKeepSynced = true
        return
    end
    local okK, resK = invokeRF("Gear", "autokeep", want)
    if okK and type(resK) == "table" and resK.ok then
        state.autoKeepSynced = true
        pushLog("Synced native Auto-Salvage (Common/Epic/sub-S Legendary -> Gems+Ore)")
    end
end

local function stepAutoBestPet(cfg, d)
    if not cfg.KaiTunMode or os.clock() < (state.nextPetEquipAt or 0) then return false end
    state.nextPetEquipAt = os.clock() + 18.0
    local m = loadModules()
    if not m.Pets then return false end

    local bag = type(d.petBag) == "table" and d.petBag or {}
    local idxMap = type(d.petIndex) == "table" and d.petIndex or {}
    local curPid = tostring(d.petId or "")

    local bagCnt = 0
    for _ in pairs(bag) do bagCnt += 1 end
    local bagCap = (type(m.Pets.Cap) == "function" and select(2, safeCallGame(m.Pets.Cap, d)))
        or tonumber(m.Pets.BagCap)
        or 100
    local freeRoom = math.max(0, (tonumber(bagCap) or 100) - bagCnt)

    -- Check permanently via server-saved petIndex & petBag whether this account already hatched a Beast Egg
    local hasAnyBeast = false
    if type(m.Pets.BeastKeys) == "table" then
        for _, bk in ipairs(m.Pets.BeastKeys) do
            if idxMap[bk] then hasAnyBeast = true; break end
        end
    end
    if not hasAnyBeast then
        for k in pairs(idxMap) do
            if tostring(k):find("pet_bj_", 1, true) then hasAnyBeast = true; break end
        end
    end
    if not hasAnyBeast then
        for _, pObj in pairs(bag) do
            if type(pObj) == "table" and tostring(pObj.k or ""):find("pet_bj_", 1, true) then
                hasAnyBeast = true
                break
            end
        end
    end

    -- 1. Hatch 1 Beast Egg per account (if not yet hatched any Tailed Beast pet)
    if not hasAnyBeast and freeRoom >= 1 and (tonumber(d.beastEggs) or 0) >= 1 then
        local okB, resB = invokeRF("Pet", "beast", 1)
        if okB and type(resB) == "table" and resB.ok then
            flashAction("Hatched 1x Beast Egg (Tailed Beast Pet)!", "snipe", 4.0)
            state.nextPetEquipAt = os.clock() + 1.5
            return true
        end
    end

    -- 2. Hatch up to 30 regular Pet Eggs per account (tracked permanently via server d.hatches)
    local totalHatches = tonumber(d.hatches) or 0
    local targetTotal = 30 + (hasAnyBeast and 1 or 0)
    local needRegular = math.max(0, targetTotal - totalHatches)
    local haveEggs = math.floor(tonumber(d.petEggs) or 0)
    if needRegular > 0 and haveEggs >= 1 and freeRoom >= 1 then
        local maxBatch = tonumber(m.Pets.HatchMany) or 10
        local hatchQty = math.min(maxBatch, needRegular, haveEggs, freeRoom)
        if hatchQty >= 1 then
            local okH, resH = invokeRF("Pet", "hatch", hatchQty)
            if okH and type(resH) == "table" and resH.ok then
                flashAction(string.format("Hatched %dx Pet Eggs (%d/%d)!", hatchQty, math.min(30, totalHatches + hatchQty - (hasAnyBeast and 1 or 0)), 30), "upgrade", 3.0)
                state.nextPetEquipAt = os.clock() + 1.5
                return true
            end
        end
    end

    -- 3. Auto-equip the highest-scoring Pet (Wish Dragon > Ten-Tails > Mythic Tailed Beast > highest rarity/stats)
    local function scorePet(pObj)
        if type(pObj) ~= "table" then return -1 end
        local key = tostring(pObj.k or "")
        local pDef = (m.Pets.Defs and m.Pets.Defs[key]) or (m.Pets.ById and m.Pets.ById[key])
        local rar = tonumber(type(pDef) == "table" and (pDef.rarity or pDef.r)) or 1
        local stars = tonumber(pObj.st or pObj.stars) or 0
        local shiny = (pObj.sh == true or pObj.shiny == true) and 180 or 0
        local statSum = 0
        if type(pObj.s) == "table" then
            for _, v in pairs(pObj.s) do
                if type(v) == "number" then statSum += v end
            end
        end
        return rar * 1000 + stars * 150 + shiny + statSum * 60
    end

    local curScore = (curPid ~= "" and bag[curPid]) and scorePet(bag[curPid]) or -1
    local bestPid, bestScore = nil, curScore
    for pid, pObj in pairs(bag) do
        local sc = scorePet(pObj)
        if sc > bestScore then
            bestScore = sc
            bestPid = pid
        end
    end

    if bestPid and bestPid ~= curPid and (curScore < 0 or bestScore > curScore * 1.05) then
        local okE, resE = invokeRF("Pet", "equip", bestPid)
        if okE and type(resE) == "table" and resE.ok then
            d.petId = bestPid
            local pk = tostring(bag[bestPid] and bag[bestPid].k or bestPid)
            local pDef = m.Pets.Defs and m.Pets.Defs[pk]
            flashAction("Equipped Best Pet: " .. tostring(pDef and pDef.name or pk) .. "!", "upgrade", 3.5)
            return true
        end
    end
    return false
end

local function stepUpgrades(cfg, d)
    if cfg.AutoEquipBestTeam and os.clock() >= (state.nextTeamAt or 0) then
        state.nextTeamAt = os.clock() + 14.0
        local best = APL.BuildBestTeam(d)
        local curTeam = type(d.team) == "table" and d.team or {}
        if #best > 0 and not sameTeamSet(curTeam, best) then
            local okS = fireRE("SetTeam", best)
            if okS then
                task.wait(0.45)
                local freshD = getData()
                local freshTeam = freshD and type(freshD.team) == "table" and freshD.team or {}
                if sameTeamSet(freshTeam, best) then
                    state.lastTeamSyncWarnSig = nil
                    flashAction("Equipped Best Team: " .. table.concat(best, ", "), "upgrade", 3.0)
                    return true
                end
                local sig = table.concat(best, ",")
                if state.lastTeamSyncWarnSig ~= sig then
                    state.lastTeamSyncWarnSig = sig
                    pushLog("SetTeam requested (" .. sig .. "); retrying shortly")
                end
                state.nextTeamAt = os.clock() + 10.0
            end
        end
    end

    if cfg.AutoEquipBestGear and os.clock() >= (state.nextGearEquipAt or 0) then
        state.nextGearEquipAt = os.clock() + 14.0
        local okG, msgG = APL.EquipBestGearNow()
        if okG and msgG ~= "Best gear already equipped" then
            return true
        end
    end

    if stepAutoBestPet(cfg, d) then return true end

    if cfg.AutoSalvageTrashGear then
        local gearCount = 0
        if type(d.gear) == "table" then
            for _ in pairs(d.gear) do gearCount += 1 end
        end
        local urgentBag = gearCount >= 85
        if urgentBag or os.clock() >= (state.nextSalvageAt or 0) then
            state.nextSalvageAt = os.clock() + 25.0
            syncNativeAutoKeep(d)
            local nSalv = APL.SalvageTrashGearNow()
            if nSalv > 0 then
                return true
            end
        end
    end

    -- Run crest reroll without starving AutoLevelTeam / AutoAwakenTeam / AutoUpgradeEquippedGear below!
    stepCrestReroll(cfg, d)

    if os.clock() < state.nextUpgradeAt then return false end
    if not (cfg.AutoLevelTeam or cfg.AutoAwakenTeam or cfg.AutoUpgradeEquippedGear) then return false end
    state.nextUpgradeAt = os.clock() + 5.0

    local m = loadModules()
    local team = type(d.team) == "table" and d.team or {}
    local lvMap = type(d.lv) == "table" and d.lv or {}
    local evoMap = type(d.evo) == "table" and d.evo or {}
    local scrolls = type(d.scrolls) == "table" and d.scrolls or {}
    local medals = type(d.medals) == "table" and d.medals or {}

    if cfg.AutoLevelTeam then
        for _, cid in pairs(team) do
            if type(cid) == "string" and cid ~= "" then
                local curLv = tonumber(lvMap[cid]) or 1
                local cDef = m.Defs and m.Defs.Chars and m.Defs.Chars[cid]
                local cap = ((evoMap[cid] or (type(cDef) == "table" and cDef.born == true)) and 80) or 60
                if curLv < cap then
                    for _, scrollId in ipairs({ "l", "m", "s" }) do
                        local have = tonumber(scrolls[scrollId]) or 0
                        if have > 0 then
                            local useCnt = math.min(have, 10)
                            local okL, resL = invokeRF("Level", "scroll", cid, scrollId, useCnt)
                            if okL and type(resL) == "table" and resL.ok then
                                if type(resL.lv) == "number" then lvMap[cid] = resL.lv end
                                if type(resL.scrolls) == "table" then d.scrolls = resL.scrolls end
                                flashAction(string.format("Leveled %s (+%dx %s Scroll -> Lv.%d)", cid, tonumber(resL.used) or useCnt, scrollId:upper(), tonumber(resL.lv) or curLv), "upgrade", 2.2)
                                state.nextUpgradeAt = os.clock() + 0.65
                                return true
                            end
                        end
                    end
                end
            end
        end
    end

    if cfg.AutoAwakenTeam then
        local craftOreCost = (m.Defs and m.Defs.MedalCraft and tonumber(m.Defs.MedalCraft.ore)) or 650
        for _, cid in pairs(team) do
            local cDef = (type(cid) == "string" and cid ~= "") and (m.Defs and m.Defs.Chars and m.Defs.Chars[cid]) or nil
            if type(cid) == "string" and cid ~= "" and not evoMap[cid] and not (type(cDef) == "table" and cDef.born == true) then
                local curLv = tonumber(lvMap[cid]) or 1
                local rarity = tonumber(type(cDef) == "table" and (cDef.rarity or cDef.r)) or 1
                local awReq = m.Defs and m.Defs.Awaken and m.Defs.Awaken[rarity]
                local reqLv = tonumber(type(awReq) == "table" and awReq.level) or 60
                if curLv >= reqLv then
                    local needMedal = tonumber(type(awReq) == "table" and awReq.medal) or 0
                    local needGems = tonumber(type(awReq) == "table" and awReq.gems) or 0
                    if needMedal > 0 then
                        local haveMedal = tonumber(medals[cid]) or 0
                        if haveMedal < needMedal and cfg.AutoCraftAwakenMedals ~= false and not state.nonCraftableMedals[cid] and (tonumber(d.ore) or 0) >= craftOreCost then
                            local okM, resM = invokeRF("Evolve", cid, "craftmedal")
                            if okM and type(resM) == "table" and resM.ok then
                                medals[cid] = haveMedal + 1
                                flashAction("Crafted Awaken Medal for " .. cid .. "!", "upgrade", 2.0)
                                task.wait(0.25)
                            elseif okM and type(resM) == "table" and not isRateLimitMsg(resM.msg) then
                                state.nonCraftableMedals[cid] = true
                            end
                        end
                        if (tonumber(medals[cid]) or 0) >= needMedal then
                            local okE, resE = invokeRF("Evolve", cid)
                            if okE and type(resE) == "table" and resE.ok then
                                evoMap[cid] = true
                                flashAction("Awakened " .. cid .. " (Max Lv.80)!", "upgrade", 3.0)
                                state.nextUpgradeAt = os.clock() + 1.0
                                return true
                            end
                        end
                    elseif needGems == 0 or (tonumber(d.gems) or 0) >= needGems then
                        local okE, resE = invokeRF("Evolve", cid)
                        if okE and type(resE) == "table" and resE.ok then
                            evoMap[cid] = true
                            flashAction("Awakened " .. cid .. " (Max Lv.80)!", "upgrade", 3.0)
                            state.nextUpgradeAt = os.clock() + 1.0
                            return true
                        end
                    end
                end
            end
        end
    end

    if cfg.AutoUpgradeEquippedGear then
        local gems = tonumber(d.gems) or 0
        local keepG = tonumber(cfg.GearUpgradeKeepGems) or 100000
        if gems > keepG then
            local maxGearLv = (m.Meta and tonumber(m.Meta.GearMaxLevel)) or 5
            local equip = type(d.equip) == "table" and d.equip or {}
            local gearBag = type(d.gear) == "table" and d.gear or {}
            for _, cid in pairs(team) do
                local slots = type(cid) == "string" and equip[cid]
                if type(slots) == "table" then
                    for _, gid in pairs(slots) do
                        local gObj = gearBag[gid]
                        local gLv = tonumber(type(gObj) == "table" and (gObj.l or gObj.lv or gObj.plus or gObj.u)) or 0
                        if gObj and gLv < maxGearLv then
                            local upgCost = 0
                            if m.Meta and type(m.Meta.UpgradeCost) == "function" then
                                local okCost, cVal = safeCallGame(m.Meta.UpgradeCost, gObj)
                                if okCost and type(cVal) == "number" then upgCost = cVal end
                            end
                            if (gems - upgCost) >= keepG then
                                local okG, resG = invokeRF("Gear", "upgrade", gid)
                                if okG and type(resG) == "table" and resG.ok then
                                    flashAction("Upgraded equipped gear #" .. tostring(gid) .. " (+" .. tostring(gLv + 1) .. ")", "upgrade", 1.8)
                                    state.nextUpgradeAt = os.clock() + 1.2
                                    return true
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return false
end

local function stepAuction(cfg, d)
    local lvl = tonumber(d.level) or 1
    if lvl < 50 then return false end

    -- 1. Auto Claim Auction Mail (refunded gems & won items)
    if cfg.AutoClaimAuctionMail and os.clock() >= state.nextAuctionMailAt then
        state.nextAuctionMailAt = os.clock() + (cfg.AutoAuctionSniper and 12.0 or 30.0)
        local mMail = loadModules()
        -- Snapshot mail box BEFORE claiming so we only notify on ACTUAL won items (never outbid gem refunds or expired returns)
        local mailBoxBefore = nil
        if type(d.mail) == "table" and type(d.mail.box) == "table" then
            mailBoxBefore = d.mail.box
        elseif type(d.ah) == "table" and type(d.ah.mail) == "table" then
            mailBoxBefore = d.ah.mail
        end
        local wonCandidates = {}
        if mailBoxBefore then
            for k, entry in pairs(mailBoxBefore) do
                if type(entry) == "table" then
                    local mailId = entry.id or k
                    local gemsAmt = tonumber(entry.gems) or 0
                    -- In APL AuctionUI, gemsAmt > 0 is an outbid gem refund or seller gem payout.
                    -- Won item deliveries have gemsAmt == 0 and item payload table in `entry.g`.
                    if gemsAmt <= 0 and type(entry.g) == "table" and not state.notifiedMailIds[mailId] then
                        local skipReason = false
                        for _, fk in ipairs({ "k", "kind", "why", "tag", "title", "msg", "status", "reason", "t" }) do
                            local fv = entry[fk]
                            if type(fv) == "string" then
                                local low = string.lower(fv)
                                if low == "ret"
                                    or low:find("outbid", 1, true)
                                    or low:find("refund", 1, true)
                                    or low:find("expir", 1, true)
                                    or low:find("cancel", 1, true)
                                    or low:find("return", 1, true)
                                    or low:find("unsold", 1, true)
                                    or low:find("sold", 1, true)
                                    or low:find("payout", 1, true) then
                                    skipReason = true
                                    break
                                end
                            end
                        end
                        if not skipReason then
                            local nm = nil
                            if mMail.Auction and type(mMail.Auction.Name) == "function" then
                                local okNm, resNm = safeCallGame(mMail.Auction.Name, entry.g)
                                if okNm and resNm ~= nil and tostring(resNm) ~= "" then
                                    nm = tostring(resNm)
                                end
                            end
                            nm = nm or tostring(entry.g.name or entry.g.t or "Auction Item")
                            local qty = tonumber(entry.g.q or entry.g.qty or entry.qty) or 1
                            local paid = tonumber(entry.p or entry.price or entry.paid or entry.bid or entry.cost or 0) or 0
                            local lid = entry.lid or entry.aid or entry.listing
                            if paid <= 0 and lid and state.trackedBids[lid] then
                                paid = tonumber(state.trackedBids[lid].price) or 0
                            end
                            if paid <= 0 then
                                local lowNm = string.lower(nm)
                                local bestAt = 0
                                for _, tb in pairs(state.trackedBids) do
                                    if type(tb) == "table" and string.lower(tostring(tb.name or "")) == lowNm and (tb.at or 0) > bestAt then
                                        bestAt = tb.at or 0
                                        paid = tonumber(tb.price) or 0
                                    end
                                end
                            end
                            table.insert(wonCandidates, {
                                id = mailId,
                                lid = lid,
                                name = nm,
                                qty = qty,
                                paid = paid,
                            })
                        end
                    end
                end
            end
        end

        local okM, resM = invokeRF("Auction", "claim", "all")
        if okM and type(resM) == "table" and resM.ok and ((tonumber(resM.n) or 0) > 0 or (tonumber(resM.gems) or 0) > 0) then
            flashAction(string.format("Claimed Auction Mail (+%s Gems)", formatShort(resM.gems or 0)), "claim", 2.8)
            if #wonCandidates > 0 and (tonumber(resM.n) or 0) > 0 then
                local remainingIds = {}
                if (tonumber(resM.full) or 0) > 0 then
                    task.wait(0.25)
                    local dAfter = getData()
                    local boxAfter = (type(dAfter) == "table" and type(dAfter.mail) == "table" and type(dAfter.mail.box) == "table") and dAfter.mail.box
                        or (type(dAfter) == "table" and type(dAfter.ah) == "table" and type(dAfter.ah.mail) == "table" and dAfter.ah.mail or nil)
                    if boxAfter then
                        for rk, rv in pairs(boxAfter) do
                            if type(rv) == "table" then
                                remainingIds[rv.id or rk] = true
                            end
                        end
                    end
                end
                local claimedWins = {}
                local nowClk = os.clock()
                for _, wc in ipairs(wonCandidates) do
                    if not remainingIds[wc.id] then
                        state.notifiedMailIds[wc.id] = true
                        if wc.lid then state.trackedBids[wc.lid] = nil end
                        -- Deduplicate if Buy-Now already sent the win alert seconds ago
                        local lowNm = string.lower(wc.name)
                        local bnExp = state.recentBuyNow[lowNm]
                        if bnExp and nowClk <= bnExp then
                            state.recentBuyNow[lowNm] = nil
                        else
                            table.insert(claimedWins, wc)
                        end
                    end
                end
                if #claimedWins > 0 and cfg.WebhookEnabled and cfg.WebhookNotifySnipe ~= false then
                    local winLines = {}
                    for _, cw in ipairs(claimedWins) do
                        local qtyTag = (cw.qty > 1) and (" x" .. tostring(cw.qty)) or ""
                        local priceTag = (cw.paid > 0) and string.format(" · ราคาชนะบิด **%s Gems**", formatCommas(cw.paid)) or ""
                        table.insert(winLines, string.format("🏆 **%s**%s%s", cw.name, qtyTag, priceTag))
                    end
                    local snap = APL.GetSnapshot()
                    task.spawn(APL.SendWebhook,
                        string.format("🏆 [%s] ประมูลชนะแล้ว!", LocalPlayer.Name),
                        table.concat(winLines, "\n"),
                        0x6EE2A8,
                        {
                            { name = "💎 เพชรคงเหลือ", value = formatCommas(snap.gems), inline = true },
                            { name = "⚔️ เลเวล & Power", value = string.format("Lv.%d · %s", snap.level, formatShort(snap.power)), inline = true },
                        },
                        true
                    )
                end
            end
            if cfg.AutoRedeemGiftPasses ~= false then
                task.wait(0.25)
                APL.RedeemGiftPassesNow()
            end
            if cfg.AutoUseUnownedSecrets then
                task.wait(0.25)
                APL.UseUnownedSecretFightersNow()
            end
        end
    end

    -- 2. Auction House Buy-Now & Auto-Bid Sniper
    if not cfg.AutoAuctionSniper or os.clock() < state.nextAuctionAt then return false end
    state.nextAuctionAt = os.clock() + math.max(5, tonumber(cfg.AuctionScanInterval) or 8)

    local query = tostring(cfg.AuctionQuery or ""):match("^%s*(.-)%s*$") or ""
    if query == "" then return false end
    local maxPrice = tonumber(cfg.AuctionMaxPrice) or 0
    if maxPrice <= 0 then return false end
    local gems = tonumber(d.gems) or 0
    local keepGems = tonumber(cfg.AuctionKeepGems) or 0
    local allowBid = cfg.AuctionAllowBid ~= false

    local m = loadModules()
    local holdMap = (type(d.ah) == "table" and type(d.ah.hold) == "table") and d.ah.hold or {}
    local myName = LocalPlayer and LocalPlayer.Name or ""

    -- Scan ending-soon first (catches both Buy-Now and soonest-closing bids), then also low-price if needed
    local combined = {}
    local seenId = {}
    local function collectBrowse(sortMode, buyOnly)
        local okB, resB = invokeRF("Auction", "browse", {
            cat = "all",
            sort = sortMode,
            page = 1,
            q = query,
            buy = buyOnly == true,
        })
        if okB and type(resB) == "table" and resB.ok and type(resB.list) == "table" then
            for _, it in ipairs(resB.list) do
                if type(it) == "table" and it.id and not seenId[it.id] then
                    seenId[it.id] = true
                    table.insert(combined, it)
                end
            end
        end
    end

    collectBrowse("end", not allowBid)
    local hasAffordableInEnd = false
    for _, it in ipairs(combined) do
        local bo = tonumber(it.bo) or 0
        local nxt = tonumber(it.next) or tonumber(it.sp) or 0
        if (bo > 0 and bo <= maxPrice) or (allowBid and nxt > 0 and nxt <= maxPrice) then
            hasAffordableInEnd = true
            break
        end
    end
    if not hasAffordableInEnd then
        collectBrowse("low", not allowBid)
    end

    local matches = {}
    local alreadyLeading = (next(holdMap) ~= nil)
    local bestBid = nil
    local nowSec = serverNow()

    for _, item in ipairs(combined) do
        local bo = tonumber(item.bo) or 0
        local cur = tonumber(item.cur) or 0
        local nextBid = tonumber(item.next) or tonumber(item.sp) or 0
        local endTs = tonumber(item.e) or 0
        local refNow = tonumber(item.now) or nowSec
        local leftSec = math.max(0, endTs - refNow)
        local isTop = (item.top == true) or (myName ~= "" and tostring(item.bn or "") == myName) or (holdMap[item.id] ~= nil)
        if isTop then alreadyLeading = true end

        local itemName = query
        if m.Auction and type(m.Auction.Name) == "function" and type(item.g) == "table" then
            local okNm, nm = safeCallGame(m.Auction.Name, item.g)
            if okNm and nm ~= nil then itemName = tostring(nm) end
        end

        table.insert(matches, {
            id = item.id,
            name = itemName,
            bo = bo,
            cur = cur,
            nextBid = nextBid,
            leftSec = leftSec,
            top = isTop,
            seller = tostring(item.n or "?"),
        })

        local heldOnThis = type(holdMap[item.id]) == "table" and (tonumber(holdMap[item.id].p) or 0) or 0
        if heldOnThis > 0 then
            state.trackedBids[item.id] = {
                name = itemName,
                price = heldOnThis,
                at = os.clock(),
            }
        end
        local canBuyNow = bo > 0 and bo <= maxPrice and not item.mine and leftSec > 0
        if canBuyNow and m.Auction and type(m.Auction.CanBuyNow) == "function" then
            local okC, resC = safeCallGame(m.Auction.CanBuyNow, item)
            if okC and resC == false then canBuyNow = false end
        end

        -- Priority 1: Instant Buy-Now if within maxPrice
        if canBuyNow and not state.snipedListings[item.id] then
            local extraCost = math.max(0, bo - heldOnThis)
            if (gems - extraCost) >= keepGems then
                state.snipedListings[item.id] = true
                if cfg.AuctionDryRun then
                    flashAction(string.format("[DryRun] Buy-Now Hit: %s @ %s Gems", itemName, formatShort(bo)), "snipe", 3.5)
                else
                    local okBuy, resBuy = invokeRF("Auction", "buynow", item.id, bo)
                    if okBuy and type(resBuy) == "table" and resBuy.ok then
                        flashAction(string.format("SNIPED %s for %s Gems!", itemName, formatShort(bo)), "snipe", 4.5)
                        state.recentBuyNow[string.lower(itemName)] = os.clock() + 30.0
                        if cfg.KaiTunMode then
                            state.nextKaiTunRotateAt = os.clock() + 1.0
                        end
                        if cfg.WebhookEnabled and cfg.WebhookNotifySnipe ~= false then
                            local snap = APL.GetSnapshot()
                            task.spawn(APL.SendWebhook,
                                string.format("🏆 [%s] ประมูลชนะแล้ว! (Buy-Now)", LocalPlayer.Name),
                                string.format("🛒 ซื้อ **%s** สำเร็จในราคา **%s Gems** (ผู้ขาย: %s)", itemName, formatCommas(bo), tostring(item.n or "?")),
                                0x6EE2A8,
                                {
                                    { name = "💎 เพชรคงเหลือ", value = formatCommas(math.max(0, gems - extraCost)), inline = true },
                                    { name = "⚔️ เลเวล & Power", value = string.format("Lv.%d · %s", snap.level, formatShort(snap.power)), inline = true },
                                },
                                true
                            )
                        end
                        state.nextAuctionMailAt = os.clock() + 1.5
                        state.lastAuctionMatches = matches
                        return true
                    end
                end
            end
        end

        -- Priority 2: Evaluate Auto-Bid candidate (soonest-ending affordable auction)
        if allowBid and not item.mine and not isTop and leftSec > 0 and nextBid > 0 and nextBid <= maxPrice then
            local extraBid = math.max(0, nextBid - heldOnThis)
            local bidValid = (gems - extraBid) >= keepGems
            if bidValid and m.Auction and type(m.Auction.BidOk) == "function" then
                local okV, resV = safeCallGame(m.Auction.BidOk, { cur = item.cur, sp = item.sp }, nextBid)
                if okV and resV == false then bidValid = false end
            end
            if bidValid then
                if not bestBid or leftSec < bestBid.leftSec or (leftSec == bestBid.leftSec and nextBid < bestBid.nextBid) then
                    bestBid = {
                        id = item.id,
                        name = itemName,
                        nextBid = nextBid,
                        leftSec = leftSec,
                        seller = tostring(item.n or "?"),
                    }
                end
            end
        end
    end

    state.lastAuctionMatches = matches

    if allowBid and bestBid and not alreadyLeading then
        if cfg.AuctionDryRun then
            flashAction(string.format("[DryRun] Would BID %s @ %s Gems (%ds left)", bestBid.name, formatShort(bestBid.nextBid), math.floor(bestBid.leftSec)), "snipe", 3.5)
        else
            local okBid, resBid = invokeRF("Auction", "bid", bestBid.id, bestBid.nextBid)
            if okBid and type(resBid) == "table" and resBid.ok then
                flashAction(string.format("BID %s @ %s Gems (%dm left)!", bestBid.name, formatShort(bestBid.nextBid), math.floor(bestBid.leftSec / 60)), "snipe", 4.0)
                -- Track bid locally without spamming Discord; webhook fires ONLY when actually WON (claimed in Auction Mail)
                state.trackedBids[bestBid.id] = {
                    name = bestBid.name,
                    price = bestBid.nextBid,
                    at = os.clock(),
                }
                state.nextAuctionMailAt = os.clock() + 10.0
                return true
            end
        end
    end

    return false
end

local function getGearGradeLabel(m, gObj)
    local qual = 0
    if m and m.Equip and type(m.Equip.Quality) == "function" then
        local okQ, qv = safeCallGame(m.Equip.Quality, gObj)
        if okQ and type(qv) == "number" then qual = qv end
    end
    local pct = math.floor(qual * 100 + 0.5)
    local gLetter = "D"
    if qual >= 1.0 then gLetter = "X"
    elseif qual >= 0.90 then gLetter = "S"
    elseif qual >= 0.70 then gLetter = "A"
    elseif qual >= 0.45 then gLetter = "B"
    elseif qual >= 0.20 then gLetter = "C" end
    return gLetter, pct
end

local function collectRareInventory(d, m)
    local gearIds = {}
    local gearByName = {}
    local secretGearTotal = 0
    local rareGearList = {}
    if type(d.gear) == "table" then
        for gid, gObj in pairs(d.gear) do
            if type(gObj) == "table" then
                local dropR = tonumber(gObj.r) or 1
                local gDef = (m.Equip and type(m.Equip.Def) == "function") and select(2, safeCallGame(m.Equip.Def, gObj.t)) or nil
                local tplR = (type(gDef) == "table" and tonumber(gDef.r)) or dropR
                local effR = math.max(dropR, tplR)
                if effR >= 6 then
                    local nm = (type(gDef) == "table" and gDef.name) or tostring(gObj.t or gid)
                    local grade, pct = getGearGradeLabel(m, gObj)
                    gearIds[gid] = { name = nm, r = effR, grade = grade, pct = pct, t = gObj.t }
                    gearByName[nm] = (gearByName[nm] or 0) + 1
                    secretGearTotal += 1
                end
            end
        end
    end
    for nm, cnt in pairs(gearByName) do
        table.insert(rareGearList, { name = nm, count = cnt })
    end
    table.sort(rareGearList, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.name < b.name
    end)

    -- Secret / Divine fighter vouchers in bag (sc_*) + unlocked roster
    local secretBag = {}
    local secretBagList = {}
    local ownedSecrets = {}
    local ownedSecretNames = {}
    if m.Pets and type(m.Pets.SecretStacks) == "table" then
        for k, st in pairs(m.Pets.SecretStacks) do
            if type(st) == "table" then
                local cid = tostring(st.char or k)
                local skey = tostring(st.key or st.field or ("sc_" .. cid))
                local qty = 0
                if type(m.Pets.Eggs) == "function" then
                    local okQ, qv = safeCallGame(m.Pets.Eggs, d, skey)
                    if okQ and type(qv) == "number" then qty = qv end
                end
                if qty <= 0 and st.field and tonumber(d[st.field]) then
                    qty = tonumber(d[st.field]) or 0
                end
                secretBag[cid] = { qty = qty, name = tostring(st.name or cid) }
                if qty > 0 then
                    table.insert(secretBagList, string.format("%s x%d", tostring(st.name or cid), qty))
                end
            end
        end
    end
    if type(d.owned) == "table" and m.Defs and type(m.Defs.Chars) == "table" then
        for cid, ownVal in pairs(d.owned) do
            if ownVal ~= nil and ownVal ~= false then
                local cDef = m.Defs.Chars[cid]
                if type(cDef) == "table" and (cDef.divine == true or (tonumber(cDef.starRank) or 0) >= 8) then
                    ownedSecrets[cid] = { name = tostring(cDef.name or cid), divine = cDef.divine == true }
                    table.insert(ownedSecretNames, tostring(cDef.name or cid))
                end
            end
        end
    end
    table.sort(secretBagList)
    table.sort(ownedSecretNames)

    -- Rare Pets (Mythic=4, Secret=5, Divine=6)
    local petIds = {}
    local petByName = {}
    local rarePetList = {}
    if type(d.petBag) == "table" then
        for pid, pObj in pairs(d.petBag) do
            if type(pObj) == "table" then
                local pk = tostring(pObj.k or "")
                local pDef = m.Pets and ((m.Pets.Defs and m.Pets.Defs[pk]) or (m.Pets.ById and m.Pets.ById[pk]))
                local pr = tonumber(type(pDef) == "table" and (pDef.rarity or pDef.r)) or 1
                if pr >= 4 then
                    local nm = (type(pDef) == "table" and pDef.name) or pk
                    petIds[pid] = { name = nm, r = pr, key = pk }
                    petByName[nm] = (petByName[nm] or 0) + 1
                end
            end
        end
    end
    for nm, cnt in pairs(petByName) do
        table.insert(rarePetList, string.format("%s x%d", nm, cnt))
    end
    table.sort(rarePetList)

    -- Secret Crests (r == 5)
    local secretCrests = {}
    if type(d.crests) == "table" and m.Crests and type(m.Crests.Defs) == "table" then
        for cid, crId in pairs(d.crests) do
            local crDef = m.Crests.Defs[crId]
            if type(crDef) == "table" and (tonumber(crDef.r) or 0) >= 5 then
                secretCrests[cid] = { id = crId, name = tostring(crDef.name or crId) }
            end
        end
    end

    return {
        gearIds = gearIds,
        gearByName = gearByName,
        rareGearList = rareGearList,
        secretGearTotal = secretGearTotal,
        secretBag = secretBag,
        secretBagList = secretBagList,
        ownedSecrets = ownedSecrets,
        ownedSecretNames = ownedSecretNames,
        petIds = petIds,
        rarePetList = rarePetList,
        secretCrests = secretCrests,
    }
end

local function computeKaiTunChecklist(d, m)
    local lvl = tonumber(d.level) or 1
    local power = APL.GetTeamPower(d)
    local owned = type(d.owned) == "table" and d.owned or {}
    local team = type(d.team) == "table" and d.team or {}
    local lvMap = type(d.lv) == "table" and d.lv or {}
    local evoMap = type(d.evo) == "table" and d.evo or {}
    local crestsMap = type(d.crests) == "table" and d.crests or {}

    local has3x = hasOwnedPass(d, "speed") or (tonumber(d.speed) or 1) >= 3
    local hasVip = hasOwnedPass(d, "vip")
    local hasDrops = hasOwnedPass(d, "drops")
    local hasSkip = hasOwnedPass(d, "autoskip") or hasOwnedPass(d, "skip")
    local hasGemDuo = (owned.tempest ~= nil and owned.tempest ~= false) and (owned.flamemask ~= nil and owned.flamemask ~= false)
    local hasCloverDuo = (owned.antimagic ~= nil and owned.antimagic ~= false) and (owned.windspirit ~= nil and owned.windspirit ~= false)

    -- Check Pet ready: equipped pet + hatched 30 regular & 1 beast (or already has a beast pet)
    local hasAnyBeast = false
    local idxMap = type(d.petIndex) == "table" and d.petIndex or {}
    for k in pairs(idxMap) do
        if tostring(k):find("pet_bj_", 1, true) then hasAnyBeast = true; break end
    end
    local petReady = (tostring(d.petId or "") ~= "") and ((tonumber(d.hatches) or 0) >= 30) and hasAnyBeast

    -- Check Team Lv.80 & Role-BiS Mythic/Secret Crests
    local teamMaxed = (#team >= 4)
    local crestsBis = (#team >= 4)
    for _, cid in ipairs(team) do
        if type(cid) == "string" and cid ~= "" then
            local cDef = m.Defs and m.Defs.Chars and m.Defs.Chars[cid]
            local isEvo = evoMap[cid] == true or (type(cDef) == "table" and cDef.born == true)
            if (tonumber(lvMap[cid]) or 1) < 80 or not isEvo then
                teamMaxed = false
            end
            local rg = getCrestRoleGroup(m, cid)
            if not isCrestSatisfiedForRole(m, crestsMap[cid], rg, 4, true) then
                crestsBis = false
            end
        end
    end

    local items = {
        { key = "lv55",       label = "Lv.55+ (โค้ดครบ 1.6M)",       done = lvl >= 55 },
        { key = "has3x",      label = "พาส 3x Speed",                done = has3x },
        { key = "hasVip",     label = "พาส VIP (+25% Gems)",         done = hasVip },
        { key = "hasDrops",   label = "พาส 2x Drops (Secret x2)",    done = hasDrops },
        { key = "hasGemDuo",  label = "คู่เมต้า Rimuru + Shizu",     done = hasGemDuo },
        { key = "teamMaxed",  label = "ทีมหลัก Lv.80 Awakened ครบ",  done = teamMaxed },
        { key = "petReady",   label = "Pet (ฟัก 30+1 Beast + สวม)",  done = petReady },
        { key = "crestsBis",  label = "Crest ทีมตรงสาย Mythic/Sec",  done = crestsBis },
        { key = "abyssReady", label = "Power 200k+ (Stage 5 วน 3 บอส)", done = power >= 200000 },
    }
    local doneCnt = 0
    local map = {}
    for _, it in ipairs(items) do
        map[it.key] = it.done
        if it.done then doneCnt += 1 end
    end

    return {
        items = items,
        map = map,
        doneCount = doneCnt,
        totalCount = #items,
        allDone = (doneCnt == #items),
        passes = { speed = has3x, vip = hasVip, drops = hasDrops, autoskip = hasSkip },
        hasCloverDuo = hasCloverDuo,
    }
end

local function formatProgressFields(d, m, snap, rare, chk)
    local lines = {}
    for _, it in ipairs(chk.items) do
        table.insert(lines, (it.done and "✅ " or "⬜ ") .. it.label)
    end

    -- Rare stock summary
    local rareLines = {}
    if #rare.rareGearList > 0 then
        local gParts = {}
        for i = 1, math.min(6, #rare.rareGearList) do
            local g = rare.rareGearList[i]
            table.insert(gParts, string.format("**%s** x%d", g.name, g.count))
        end
        table.insert(rareLines, "⚔️ เกียร์หายาก: " .. table.concat(gParts, " · "))
    else
        table.insert(rareLines, "⚔️ เกียร์หายาก: ยังไม่มี")
    end
    if #rare.secretBagList > 0 then
        table.insert(rareLines, "🎒 ใบตัว Secret (ขายได้): " .. table.concat(rare.secretBagList, " · "))
    end
    if #rare.ownedSecretNames > 0 then
        table.insert(rareLines, "🌟 ตัว Secret ในคลัง: " .. table.concat(rare.ownedSecretNames, ", "))
    end
    if #rare.rarePetList > 0 then
        table.insert(rareLines, "🐾 Pet หายาก: " .. table.concat(rare.rarePetList, " · "))
    end

    -- Active team + crests
    local teamLines = {}
    local lvMap = type(d.lv) == "table" and d.lv or {}
    local crestsMap = type(d.crests) == "table" and d.crests or {}
    for _, cid in ipairs(type(d.team) == "table" and d.team or {}) do
        local cDef = m.Defs and m.Defs.Chars and m.Defs.Chars[cid]
        local crDef = m.Crests and m.Crests.Defs and m.Crests.Defs[crestsMap[cid]]
        table.insert(teamLines, string.format("%s Lv.%d (%s)",
            tostring(cDef and cDef.name or cid),
            tonumber(lvMap[cid]) or 1,
            tostring(crDef and crDef.name or "No Crest")))
    end

    return {
        { name = "💎 เพชร & เรทฟาร์ม", value = string.format("%s (+%s/hr)", formatCommas(snap.gems), formatShort(snap.gemsPerHour)), inline = true },
        { name = "⚔️ เลเวล & พลังทีม", value = string.format("Lv.%d · Power %s", snap.level, formatShort(snap.power)), inline = true },
        { name = "🍜 บัฟอาหาร 5 ชม.", value = snap.food.active and string.format("%s (%dh%02dm)", snap.food.name, math.floor(snap.food.leftSec / 3600), math.floor((snap.food.leftSec % 3600) / 60)) or "ไม่มี", inline = true },
        { name = string.format("📋 ความคืบหน้า (%d/%d)%s", chk.doneCount, chk.totalCount, chk.allDone and " — เสร็จครบหมดแล้ว! 🎉" or ""), value = table.concat(lines, "\n"), inline = false },
        { name = "🏆 คลังของหายากในไอดี", value = table.concat(rareLines, "\n"), inline = false },
        { name = "👥 ทีม & Crest ที่ใส่อยู่", value = (#teamLines > 0) and table.concat(teamLines, "\n") or "—", inline = false },
    }
end

function APL.SendProgressReportNow(customTitle, customColor, pingOpt)
    local d = getData()
    local m = loadModules()
    if not d then return false, "No game data" end
    local snap = APL.GetSnapshot()
    local rare = collectRareInventory(d, m)
    local chk = computeKaiTunChecklist(d, m)
    local title = customTitle or (chk.allDone
        and string.format("🎉 [%s] ไก่ตันเสร็จครบ %d/%d แล้ว!", LocalPlayer.Name, chk.doneCount, chk.totalCount)
        or string.format("📊 [%s] รายงานความคืบหน้า (%d/%d · Stage %d/5)", LocalPlayer.Name, chk.doneCount, chk.totalCount, tonumber(snap.kaiTunStage) or 0))
    local desc = string.format("สถานะตอนนี้: **%s**\nงานที่กำลังทำ: `%s`",
        tostring(snap.kaiTunMode and snap.kaiTunStageName or (state.cfg and state.cfg.FarmMode or "Manual")),
        tostring(snap.thought))
    local col = customColor or (chk.allDone and 0x6EE2A8 or 0x9C68FA)
    local fields = formatProgressFields(d, m, snap, rare, chk)
    return APL.SendWebhook(title, desc, col, fields, pingOpt)
end

local function stepWebhook(cfg, d)
    if not cfg.WebhookEnabled then return end
    local url = tostring(cfg.WebhookUrl or ""):match("^%s*(.-)%s*$") or ""
    if not url:find("^https?://") then return end

    local m = loadModules()
    local now = os.clock()

    -- 1. Real-time Rare Drop + Progress + All-Done Watcher (every 5s)
    if now >= (state.nextWhScanAt or 0) then
        state.nextWhScanAt = now + 5.0
        local rare = collectRareInventory(d, m)
        local chk = computeKaiTunChecklist(d, m)
        local curStage = tonumber(state.kaiTunStage) or 0

        if not state.whBaseline then
            -- Silent initial snapshot so existing items/milestones never spam on script start
            state.whBaseline = {
                gearIds = rare.gearIds,
                secretBag = rare.secretBag,
                ownedSecrets = rare.ownedSecrets,
                petIds = rare.petIds,
                secretCrests = rare.secretCrests,
                passes = chk.passes,
                checkMap = chk.map,
                stage = curStage,
                allDone = chk.allDone,
            }
        else
            local base = state.whBaseline

            -- A. Rare Drop Notifications
            if cfg.WebhookNotifyRare ~= false then
                local dropLines = {}
                local shouldPing = false

                -- New Rare Gear (Limited r=6, Secret r=7, Divine r=8)
                for gid, gInfo in pairs(rare.gearIds) do
                    if not base.gearIds[gid] then
                        local tag = (gInfo.r >= 8 and "🌈 DIVINE GEAR") or (gInfo.r >= 7 and "🔥 SECRET GEAR") or "💎 LIMITED GEAR"
                        local tot = rare.gearByName[gInfo.name] or 1
                        table.insert(dropLines, string.format("%s: **%s** [เกรด %s · %d%%] (รวมในไอดี: **%d ชิ้น**)", tag, gInfo.name, gInfo.grade, gInfo.pct, tot))
                        if gInfo.r >= 7 then shouldPing = true end
                    end
                end

                -- New Tradeable Secret/Divine Fighter Item in Bag (sc_*)
                for cid, sInfo in pairs(rare.secretBag) do
                    local oldQty = base.secretBag[cid] and base.secretBag[cid].qty or 0
                    if sInfo.qty > oldQty then
                        local diff = sInfo.qty - oldQty
                        local tag = (cid == "soulking") and "🌈 DIVINE FIGHTER (ใบขายได้)" or "🌟 SECRET FIGHTER (ใบขายได้)"
                        table.insert(dropLines, string.format("%s: **%s** +%d (รวมในกระเป๋า: **%d**)", tag, sInfo.name, diff, sInfo.qty))
                        shouldPing = true
                    end
                end

                -- Newly Unlocked Secret/Divine Fighter in Roster
                for cid, oInfo in pairs(rare.ownedSecrets) do
                    if not base.ownedSecrets[cid] then
                        local tag = oInfo.divine and "🌈 ปลดล็อก DIVINE FIGHTER" or "🌟 ปลดล็อก SECRET FIGHTER"
                        table.insert(dropLines, string.format("%s: **%s** เข้าทีมแล้ว!", tag, oInfo.name))
                        shouldPing = true
                    end
                end

                -- New Rare Pet (Mythic=4, Secret=5, Divine=6)
                for pid, pInfo in pairs(rare.petIds) do
                    if not base.petIds[pid] then
                        local tag = (pInfo.r >= 6 and "🌈 DIVINE PET") or (pInfo.r >= 5 and "🐉 SECRET PET") or "🐾 MYTHIC PET"
                        table.insert(dropLines, string.format("%s: **%s**", tag, pInfo.name))
                        if pInfo.r >= 5 then shouldPing = true end
                    end
                end

                -- New Secret Crest (r == 5)
                for cid, crInfo in pairs(rare.secretCrests) do
                    local prevCr = base.secretCrests[cid]
                    if not prevCr or prevCr.id ~= crInfo.id then
                        local cDef = m.Defs and m.Defs.Chars and m.Defs.Chars[cid]
                        table.insert(dropLines, string.format("✨ SECRET CREST: **%s** บน **%s**", crInfo.name, tostring(cDef and cDef.name or cid)))
                        shouldPing = true
                    end
                end

                -- Newly Activated Gamepass
                local passNames = { speed = "3x Speed", vip = "VIP (+25% Gems)", drops = "2x Drops (Secret x2)", autoskip = "Skip Summon" }
                for pk, hasNow in pairs(chk.passes) do
                    if hasNow and not base.passes[pk] then
                        table.insert(dropLines, string.format("🎟️ ได้รับ/เปิดใช้งานพาส: **%s**", passNames[pk] or pk))
                        shouldPing = true
                    end
                end

                if #dropLines > 0 then
                    local snap = APL.GetSnapshot()
                    task.spawn(APL.SendWebhook,
                        string.format("🎁 [%s] ได้ของหายากใหม่!", LocalPlayer.Name),
                        table.concat(dropLines, "\n"),
                        0xF266A5,
                        {
                            { name = "💎 เพชรตอนนี้", value = formatCommas(snap.gems), inline = true },
                            { name = "⚔️ เลเวล & Power", value = string.format("Lv.%d · %s", snap.level, formatShort(snap.power)), inline = true },
                            { name = "📍 โหมดที่กำลังฟาร์ม", value = tostring(snap.thought), inline = false },
                        },
                        shouldPing
                    )
                end
            end

            -- B. Milestone / Stage Progress & 100% ALL DONE Notifications
            if cfg.WebhookNotifyProgress ~= false then
                local newlyDone = {}
                for _, it in ipairs(chk.items) do
                    if it.done and not base.checkMap[it.key] then
                        table.insert(newlyDone, "✅ " .. it.label)
                    end
                end
                local stageUp = (curStage > (base.stage or 0)) and curStage >= 2

                if chk.allDone and not base.allDone then
                    -- ALL DONE celebratory report!
                    task.spawn(APL.SendProgressReportNow,
                        string.format("🎉 [%s] ไก่ตันเสร็จครบทุกอย่าง 100%% แล้ว (%d/%d)!", LocalPlayer.Name, chk.doneCount, chk.totalCount),
                        0x6EE2A8,
                        true
                    )
                elseif stageUp or #newlyDone > 0 then
                    local snap = APL.GetSnapshot()
                    local headParts = {}
                    if stageUp then
                        table.insert(headParts, string.format("🚀 ขึ้น **Stage %d/5**: %s", curStage, tostring(state.kaiTunStageName)))
                    end
                    if #newlyDone > 0 then
                        table.insert(headParts, "**เพิ่งทำเสร็จ:**\n" .. table.concat(newlyDone, "\n"))
                    end
                    table.insert(headParts, string.format("\n**กำลังทำต่อ:** `%s`", tostring(snap.thought)))
                    local fields = formatProgressFields(d, m, snap, rare, chk)
                    task.spawn(APL.SendWebhook,
                        string.format("📈 [%s] อัปเดตความคืบหน้า (%d/%d)", LocalPlayer.Name, chk.doneCount, chk.totalCount),
                        table.concat(headParts, "\n"),
                        0xFBCD74,
                        fields,
                        false
                    )
                end
            end

            -- Update baseline
            base.gearIds = rare.gearIds
            base.secretBag = rare.secretBag
            base.ownedSecrets = rare.ownedSecrets
            base.petIds = rare.petIds
            base.secretCrests = rare.secretCrests
            base.passes = chk.passes
            base.checkMap = chk.map
            base.stage = curStage
            base.allDone = chk.allDone
        end
    end

    -- 2. Periodic Progress + Rare Stock Report
    local mins = math.max(5, tonumber(cfg.WebhookIntervalMins) or 30)
    if state.nextWebhookAt == 0 then
        state.nextWebhookAt = now + mins * 60
        return
    end
    if now < state.nextWebhookAt then return end
    state.nextWebhookAt = now + mins * 60
    task.spawn(APL.SendProgressReportNow)
end

local function hasOwnedPetSubstr(d, sub)
    if type(d) ~= "table" then return false end
    local s = tostring(sub):lower()
    for _, tbl in ipairs({ d.petIndex, d.petBag }) do
        if type(tbl) == "table" then
            for k, v in pairs(tbl) do
                if tostring(k):lower():find(s, 1, true) then return true end
                if type(v) == "table" and (tostring(v.id or v.name or ""):lower():find(s, 1, true)) then
                    return true
                elseif type(v) == "string" and v:lower():find(s, 1, true) then
                    return true
                end
            end
        end
    end
    return false
end

local function countSquadQuality(d)
    local m = loadModules()
    local team = type(d.team) == "table" and d.team or {}
    local owned = type(d.owned) == "table" and d.owned or {}
    local count = 0
    local hasLegendOrMythic = false
    for _, cid in pairs(team) do
        if type(cid) == "string" and cid ~= "" then
            count += 1
            local cDef = m.Defs and m.Defs.Chars and m.Defs.Chars[cid]
            if type(cDef) == "table" and (tonumber(cDef.rarity or cDef.r) or 0) >= 3 then
                hasLegendOrMythic = true
            end
        end
    end
    for cid, own in pairs(owned) do
        if own then
            local cDef = m.Defs and m.Defs.Chars and m.Defs.Chars[cid]
            if type(cDef) == "table" and (tonumber(cDef.rarity or cDef.r) or 0) >= 4 then
                hasLegendOrMythic = true
                break
            end
        end
    end
    return count, hasLegendOrMythic
end

local function resolveKaiTunConfig(baseCfg, d)
    if not baseCfg.KaiTunMode then
        state.kaiTunStage = 0
        state.kaiTunStageName = "OFF"
        state.kaiTunDetail = ""
        state.kaiTunMilestones = nil
        return baseCfg
    end

    local eff = deepCopy(baseCfg)
    local lvl = tonumber(d.level) or 1
    local gems = tonumber(d.gems) or 0
    local power = APL.GetTeamPower(d)
    local owned = type(d.owned) == "table" and d.owned or {}
    local m = loadModules()

    local has3x = hasOwnedPass(d, "speed") or (tonumber(d.speed) or 1) >= 3
    local hasVip = hasOwnedPass(d, "vip")
    local hasDrops = hasOwnedPass(d, "drops")
    local hasSkip = hasOwnedPass(d, "autoskip") or hasOwnedPass(d, "skip")
    local hasRimuru = owned.tempest ~= nil and owned.tempest ~= false
    local hasShizu = owned.flamemask ~= nil and owned.flamemask ~= false
    local hasGemDuo = hasRimuru and hasShizu
    local hasAsta = owned.antimagic ~= nil and owned.antimagic ~= false
    local hasYuno = owned.windspirit ~= nil and owned.windspirit ~= false
    local hasCloverDuo = hasAsta and hasYuno
    local squadCount, hasCarryUnit = countSquadQuality(d)

    local cloverLive = false
    if m.Defs and m.Defs.BannerById and m.Defs.BannerById["cloverrivals"] then
        local bDef = m.Defs.BannerById["cloverrivals"]
        if type(m.Defs.BannerLive) == "function" then
            local okL, resL = safeCallGame(m.Defs.BannerLive, bDef, serverNow())
            cloverLive = okL and resL == true
        else
            cloverLive = true
        end
    end

    local needCloverMedal = false
    do
        local evoMap = type(d.evo) == "table" and d.evo or {}
        local lvMap = type(d.lv) == "table" and d.lv or {}
        local medalsMap = type(d.medals) == "table" and d.medals or {}
        for _, cid in ipairs({ "antimagic", "windspirit" }) do
            if owned[cid] and not evoMap[cid] and (tonumber(lvMap[cid]) or 1) >= 60 then
                local cDef = m.Defs and m.Defs.Chars and m.Defs.Chars[cid]
                local rar = tonumber(type(cDef) == "table" and (cDef.rarity or cDef.r)) or 5
                local awReq = m.Defs and m.Defs.Awaken and m.Defs.Awaken[rar]
                local needM = tonumber(type(awReq) == "table" and awReq.medal) or 1
                if (tonumber(medalsMap[cid]) or 0) < needM then
                    needCloverMedal = true
                    break
                end
            end
        end
    end

    local function applyKaiTunSummon(standardWanted, keepGems, allowClover)
        local feat = APL.GetFeaturedInfo()
        local standardHit = feat.id and standardWanted[feat.id] == true and not owned[feat.id]
        if standardHit then
            eff.AutoBannerSniper = true
            eff.SniperBannerMode = "Standard"
            eff.SniperTier = "normal"
            eff.SniperKeepGems = keepGems
            eff.SniperStopOwned = true
            eff.SniperWanted = standardWanted
            return "standard"
        elseif allowClover and not hasCloverDuo and cloverLive then
            eff.AutoBannerSniper = true
            eff.SniperBannerMode = "Event"
            eff.SniperEventId = "cloverrivals"
            eff.SniperTier = "normal"
            eff.SniperKeepGems = keepGems
            eff.SniperStopOwned = true
            return "clover"
        else
            eff.AutoBannerSniper = false
            eff.SniperBannerMode = "Standard"
            eff.SniperTier = "normal"
            eff.SniperKeepGems = keepGems
            eff.SniperStopOwned = true
            eff.SniperWanted = standardWanted
            return "none"
        end
    end

    state.kaiTunMilestones = {
        lv15 = lvl >= 15,
        lv50 = lvl >= 50,
        lv55 = lvl >= 55,
        has3x = has3x,
        hasVip = hasVip,
        hasDrops = hasDrops,
        hasGemDuo = hasGemDuo,
        hasCloverDuo = hasCloverDuo,
        abyssReady = power >= 200000,
    }

    -- Always-on Core Automation Backbone
    eff.AutoBattleOn = true
    eff.AutoMaxSpeed = true
    eff.AntiAFK = true
    eff.AutoRedeemCodes = true
    eff.AutoClaimAll = true
    eff.AutoClaimDaily = true
    eff.AutoClaimOffline = true
    eff.AutoClaimAuctionMail = true
    eff.AutoRedeemGiftPasses = true
    eff.AutoUseUnownedSecrets = true
    eff.AutoFreeSummon = true
    eff.AutoFoodBuff = true
    eff.FoodTarget = "AutoGem"
    eff.FoodRefillBelowMins = 240
    eff.AutoEquipBestTeam = true
    eff.AutoEquipBestGear = true
    eff.AutoSalvageTrashGear = true
    eff.AutoLevelTeam = true
    eff.AutoCraftAwakenMedals = true

    -- Helper for rotating Auction targets cleanly in late stages (Priority #1: 2x Drops!)
    local function pickAuctionEndgameTarget()
        if not hasDrops then
            return { query = "2x Drops", max = 24000000, priorityDrops = true }
        end
        local pool = {}
        if not owned.herox then
            table.insert(pool, { query = "Number One Hero", max = 5500000 })
        end
        if not owned.lioness then
            table.insert(pool, { query = "Crimson Lioness", max = 4200000 })
        end
        if not owned.moonfang then
            table.insert(pool, { query = "Final Moon Fang", max = 4800000 })
        end
        if not hasSkip then
            table.insert(pool, { query = "Skip Summon", max = 8500000 })
        end
        if not hasOwnedPetSubstr(d, "ten") then
            table.insert(pool, { query = "Ten-Tails", max = 4500000 })
        end
        if not hasOwnedPetSubstr(d, "wish") then
            table.insert(pool, { query = "Wish Dragon", max = 6500000 })
        end
        if not owned.soulking then
            table.insert(pool, { query = "Soul King", max = 45000000 })
        end
        if #pool == 0 then
            pool = {
                { query = "Staff of Seven Jewels", max = 5000000 },
                { query = "Fused Devil Scythe", max = 5000000 },
                { query = "Gun Devil's Maw", max = 3500000 },
            }
        end
        if os.clock() >= (state.nextKaiTunRotateAt or 0) then
            state.nextKaiTunRotateAt = os.clock() + 45.0
            state.kaiTunRotateIdx = ((state.kaiTunRotateIdx or 0) % #pool) + 1
        end
        return pool[math.clamp(state.kaiTunRotateIdx or 1, 1, #pool)]
    end

    -- Diversified Stage 5 multi-boss rotation (Staff 25฿ + Scythe 25฿ + Gun 15฿ every 20 mins), skipping any boss on fail-cooldown
    local STAGE5_RAIDS = {
        { key = "rb_golem", label = "Siege Golem (คฑา 25฿)",  minPow = 55000 },
        { key = "rb_twin",  label = "Twin Devils (เคียว 25฿)", minPow = 85000 },
        { key = "raid_gun", label = "Gun Devil (ปืน 15฿)",    minPow = 30000 },
    }
    local function pickStage5Raid()
        if (state.nextKaiTunBossAt or 0) == 0 then
            state.nextKaiTunBossAt = os.clock() + 1200.0
            state.kaiTunBossIdx = 1
        elseif os.clock() >= state.nextKaiTunBossAt then
            state.nextKaiTunBossAt = os.clock() + 1200.0
            state.kaiTunBossIdx = ((state.kaiTunBossIdx or 1) % #STAGE5_RAIDS) + 1
        end
        local startIdx = math.clamp(state.kaiTunBossIdx or 1, 1, #STAGE5_RAIDS)
        for off = 0, #STAGE5_RAIDS - 1 do
            local idx = ((startIdx - 1 + off) % #STAGE5_RAIDS) + 1
            local cand = STAGE5_RAIDS[idx]
            if power >= cand.minPow and not isBossSkipped(cand.key, power) then
                state.kaiTunBossIdx = idx
                return cand
            end
        end
        return STAGE5_RAIDS[3]
    end

    -- Twin Devils Normal requires ~85k+ Power solo (Rec 57k + heavy Rage/Burn/Freeze); skip if recently failed on Normal
    local canFarmTwin = needCloverMedal and power >= 85000 and not isBossSkipped("rb_twin", power)

    local stage = 1
    local stageName, stageDetail = "", ""

    if lvl < 15 or (power < 10000 and lvl < 25) then
        -- STAGE 1: Early Starter (Lv.1 -> Lv.15)
        stage = 1
        stageName = "ต้นเกม (Starter Push Lv.1→15)"
        local pushStory = false
        if m.Story and type(m.Story.Continue) == "function" then
            local okS, stg = safeCallGame(m.Story.Continue, d, 1)
            if okS and type(stg) == "number" and stg >= 1 and stg <= 15 then
                local recP = 0
                if type(m.Story.RecPower) == "function" then
                    local okP, rp = safeCallGame(m.Story.RecPower, stg, 1)
                    if okP and type(rp) == "number" then recP = rp end
                end
                if recP == 0 or power >= (recP * 0.85) then
                    pushStory = true
                end
            end
        end
        if pushStory then
            eff.FarmMode = "Story"
            eff.StoryDiff = "Normal"
            eff.StoryAutoMode = "next"
            stageDetail = "ดัน Story เก็บเวล+ของเริ่มต้น · อัพเวลทีมด้วย Scroll"
        else
            eff.FarmMode = "Infinite"
            stageDetail = "ไต่ Infinite ปั๊ม Lv.15 + EXP Scroll + วัตถุดิบทำอาหาร"
        end
        eff.AutoAwakenTeam = gems >= 50000
        eff.AutoUpgradeEquippedGear = false
        eff.AutoAuctionSniper = false
        if (squadCount < 4 or not hasCarryUnit) and gems >= 15000 then
            eff.AutoBannerSniper = true
            eff.SniperBannerMode = "Standard"
            eff.SniperTier = "normal"
            eff.SniperKeepGems = 8000
            eff.SniperStopOwned = true
            eff.SniperWanted = { tempest = true, flamemask = true, knight = true, overseer = true }
            local feat = APL.GetFeaturedInfo()
            if not eff.SniperWanted[feat.id] and squadCount < 4 then
                -- Pull active featured once to fill empty 4-slot team on fresh accounts
                eff.SniperWanted[feat.id] = true
            end
        else
            eff.AutoBannerSniper = false
        end

    elseif lvl < 55 then
        -- STAGE 2: Rush Lv.55 (Unlock All 1.6M Codes + Lv.50 Auction House)
        stage = 2
        stageName = "เร่งเลเวล Lv.55 (ปลดโค้ด 1.6M + ตลาด)"
        eff.FarmMode = "Infinite"
        eff.AutoWorldBoss = (power >= 50000)
        eff.AutoAwakenTeam = true
        eff.AutoUpgradeEquippedGear = false

        -- Snipe Rimuru/Shizu on Standard 20m window, or Asta+Yuno on Clover Rivals Limited banner
        local pullTarget = applyKaiTunSummon({ tempest = true, flamemask = true }, 120000, true)

        if lvl >= 50 and baseCfg.KaiTunAutoBuyAuction ~= false and not has3x then
            eff.AutoAuctionSniper = true
            eff.AuctionAllowBid = true
            eff.AuctionQuery = "3x Speed"
            eff.AuctionMaxPrice = 8000000
            eff.AuctionKeepGems = 50000
            stageDetail = string.format("Infinite Lv.%d/55 + ดักคู่เมต้า%s + ประมูล/สไนป์ 3x Speed", lvl, pullTarget == "clover" and " (Asta/Yuno)" or " (Rimuru/Shizu)")
        else
            eff.AutoAuctionSniper = false
            stageDetail = string.format("ไต่ Infinite ปั๊ม Lv.%d/55%s", lvl, pullTarget == "clover" and " + สุ่มคู่ Asta/Yuno" or " (ปลดโค้ดใหญ่ + อาหาร 5h)")
        end

    elseif (not has3x) or (not hasVip) then
        -- STAGE 3: Mid-Game Pass Hunt (Gun Devil Raid + Auto-Bid/Snipe 3x Speed & VIP + Safe Twin Devils Medals >= 85k Power)
        stage = 3
        stageName = "กลางเกม (ล่าพาส 3x Speed + VIP)"
        local farmTwin = canFarmTwin
        local gunTooStrong = (not farmTwin) and (power < 35000 or isBossSkipped("raid_gun", power))
        eff.FarmMode = gunTooStrong and "Infinite" or "Raid"
        eff.RaidBoss = farmTwin and "rb_twin" or "raid_gun"
        eff.RaidDiff = farmTwin and "Normal" or "Auto"
        eff.AutoWorldBoss = (power >= 50000)
        eff.AutoAwakenTeam = true
        -- Gear +0->+5 costs only ~15-20k gems total & doubles power fast (protects 200k reserve)
        eff.AutoUpgradeEquippedGear = true
        eff.GearUpgradeKeepGems = 200000

        if baseCfg.KaiTunAutoBuyAuction ~= false then
            eff.AutoAuctionSniper = true
            eff.AuctionAllowBid = true
            eff.AuctionKeepGems = 50000
            if not has3x then
                eff.AuctionQuery = "3x Speed"
                eff.AuctionMaxPrice = 8000000
                stageDetail = farmTwin
                    and "ตี Twin Devils (Normal · การันตี 2 เหรียญ) Awaken Asta/Yuno + ประมูล 3x Speed"
                    or (gunTooStrong
                        and "ปั้นพลังใน Infinite (รอ >=35k ลงบอสปืน) + ประมูล 3x Speed"
                        or "ฟาร์ม Raid บอสปืน + ตีบวกเกียร์ + ประมูล/สไนป์ 3x Speed (<=8M)")
            else
                eff.AuctionQuery = "VIP"
                eff.AuctionMaxPrice = 9000000
                stageDetail = farmTwin
                    and "ตี Twin Devils (Normal · การันตี 2 เหรียญ) Awaken Asta/Yuno + ประมูล VIP"
                    or "มี 3x แล้ว! ฟาร์ม Raid บอสปืน + ตีบวกเกียร์ + ประมูล/สไนป์ VIP (<=9M)"
            end
            -- Protect gem bank until passes are bought (only pull Rimuru/Shizu or Asta/Yuno above pass reserve)
            applyKaiTunSummon({ tempest = true, flamemask = true }, 8500000, true)
        else
            eff.AutoAuctionSniper = false
            local pullTarget = applyKaiTunSummon({ tempest = true, flamemask = true }, 100000, true)
            stageDetail = farmTwin
                and "ตี Twin Devils (Normal · การันตี 2 เหรียญ) Awaken Asta/Yuno"
                or (pullTarget == "clover"
                    and "ฟาร์ม Raid บอสปืน + สุ่มคู่ Asta/Yuno (Clover Rivals)"
                    or "ฟาร์ม Raid บอสปืน + ดัก Rimuru/Shizu & Asta/Yuno")
        end

    elseif power < 200000 or not hasGemDuo then
        -- STAGE 4: Late-Mid Engine Builder (Push Power -> 200k Solo Abyss Gun Devil + Asta/Yuno Medals)
        stage = 4
        stageName = "กลาง-เลท (ปั้นคู่เมต้า & ดันพลังสู่ Abyss)"
        eff.FarmMode = "Raid"
        eff.RaidBoss = canFarmTwin and "rb_twin" or "raid_gun"
        eff.RaidDiff = canFarmTwin and "Normal" or "Auto"
        eff.AutoWorldBoss = true
        eff.AutoAwakenTeam = true
        eff.AutoUpgradeEquippedGear = true
        eff.GearUpgradeKeepGems = 150000

        local pullTarget = applyKaiTunSummon({ tempest = true, flamemask = true, knight = true, overseer = true }, 150000, true)

        if baseCfg.KaiTunAutoBuyAuction ~= false and not hasDrops then
            eff.AutoAuctionSniper = true
            eff.AuctionAllowBid = true
            eff.AuctionQuery = "2x Drops"
            eff.AuctionMaxPrice = 24000000
            eff.AuctionKeepGems = 300000
            stageDetail = canFarmTwin
                and "ฟาร์ม Twin Devils หาเหรียญ Awaken Asta/Yuno + ประมูล 2x Drops"
                or string.format("Raid บอสปืน (%s/200k Power) + ตีบวกเกียร์ + ออม/ประมูล 2x Drops", formatShort(power))
        else
            eff.AutoAuctionSniper = false
            stageDetail = canFarmTwin
                and "ฟาร์ม Twin Devils หาเหรียญ Awaken Asta/Yuno"
                or (pullTarget == "clover"
                    and string.format("Raid บอสปืน (%s/200k Power) + สุ่มคู่ Asta/Yuno", formatShort(power))
                    or string.format("Raid บอสปืน (%s/200k Power) + ดัก Rimuru/Shizu/Tank S", formatShort(power)))
        end

    else
        -- STAGE 5: Endgame Multi-Boss Profit Farm (2x Drops FIRST -> Rotate Golem/Twin/Gun + Hunt Secrets & Pets)
        stage = 5
        local rotRaid = pickStage5Raid()
        local huntDropsFirst = (baseCfg.KaiTunAutoBuyAuction ~= false) and (not hasDrops)
        stageName = huntDropsFirst
            and "เลทเกม (ล่าพาส 2x Drops + วน 3 บอส)"
            or "เลทเกม (2x Drops ✓ · วน 3 บอส + ล่า Secret)"
        eff.FarmMode = "Raid"
        eff.RaidBoss = canFarmTwin and "rb_twin" or rotRaid.key
        eff.RaidDiff = canFarmTwin and "Normal" or "Auto"
        eff.AutoWorldBoss = true
        eff.AutoAwakenTeam = true
        eff.AutoUpgradeEquippedGear = true
        eff.GearUpgradeKeepGems = huntDropsFirst and 24000000 or 400000

        local summonReserve = huntDropsFirst and 24000000 or 500000
        local pullTarget = applyKaiTunSummon({ tempest = true, flamemask = true, knight = true, overseer = true, sorcerer = true, pride = true }, summonReserve, true)

        if baseCfg.KaiTunAutoBuyAuction ~= false then
            local target = pickAuctionEndgameTarget()
            eff.AutoAuctionSniper = true
            eff.AuctionAllowBid = true
            eff.AuctionQuery = target.query
            eff.AuctionMaxPrice = target.max
            eff.AuctionKeepGems = target.priorityDrops and 100000 or 500000
            local bossLabel = canFarmTwin and "Twin Devils (เหรียญ Awaken)" or rotRaid.label
            stageDetail = string.format("วนตี %s · ประมูล %s (<=%s)", bossLabel, target.query, formatShort(target.max))
        else
            eff.AutoAuctionSniper = false
            stageDetail = canFarmTwin
                and "ฟาร์ม Twin Devils หาเหรียญ Awaken Asta/Yuno"
                or (pullTarget == "clover"
                    and ("วนตี " .. rotRaid.label .. " + สุ่มคู่ Asta/Yuno")
                    or ("วนตี " .. rotRaid.label .. " + อาหาร 5h + World Boss"))
        end
    end

    if stage >= 2 and baseCfg.KaiTunAutoRollCrest ~= false then
        eff.AutoCrestReroll = true
        eff.CrestMatchRole = true
        eff.CrestTargetMode = "MythicPlus"
        eff.CrestKeepTokens = 50
        -- Roll Mythic BiS (Drums/Twin/Moon) as soon as Power >= 135k OR surplus Crest Tokens >= 1,500!
        eff.CrestMinRarity = (power >= 135000 or (tonumber(d.crestTokens) or 0) >= 1500) and 4 or 3
    end

    state.kaiTunStage = stage
    state.kaiTunStageName = stageName
    state.kaiTunDetail = stageDetail
    return eff
end

local function computeBrainSummary(cfg, d)
    local lvl = tonumber(d.level) or 1
    local power = APL.GetTeamPower(d)
    local feat = APL.GetFeaturedInfo()
    local food = APL.GetFoodStatus(d)

    -- Compute current high-level thought
    if os.clock() < (state.rateLimitUntil or 0) then
        state.thought = "Rate-limit cooldown · pausing remotes"
        state.thoughtKind = "wait"
    elseif cfg.KaiTunMode then
        state.thought = string.format("[ไก่ตัน S%d/5] %s", state.kaiTunStage or 1, tostring(state.kaiTunDetail or state.kaiTunStageName))
        state.thoughtKind = "kaitun"
    elseif cfg.FarmMode == "Smart" then
        local tLv = tonumber(cfg.SmartTargetLevel) or 55
        if lvl < tLv then
            state.thought = string.format("Smart Farm: Grinding Infinite Lv.%d/%d (Wave %d)", lvl, tLv, tonumber(d.wave) or 0)
            state.thoughtKind = "farm"
        else
            local diffIdx = pickRaidDiffIndex(cfg, power)
            local diffName = ({ "Normal", "Nightmare", "Abyss" })[diffIdx]
            state.thought = string.format("Smart Farm: Auto Raid %s (%s) · %s/hr", tostring(cfg.RaidBoss), diffName, formatShort(state.gemsPerHour))
            state.thoughtKind = "farm"
        end
    elseif cfg.FarmMode == "Raid" then
        local diffIdx = pickRaidDiffIndex(cfg, power)
        local diffName = ({ "Normal", "Nightmare", "Abyss" })[diffIdx]
        state.thought = string.format("Farming Raid %s (%s) · Power %s", tostring(cfg.RaidBoss), diffName, formatShort(power))
        state.thoughtKind = "farm"
    elseif cfg.FarmMode == "Story" then
        state.thought = string.format("Farming Story (%s · %s)", tostring(cfg.StoryDiff), tostring(cfg.StoryAutoMode))
        state.thoughtKind = "farm"
    elseif cfg.FarmMode == "Infinite" then
        state.thought = string.format("Grinding Infinite · Wave %d (Best %d)", tonumber(d.wave) or 0, tonumber(d.best) or 0)
        state.thoughtKind = "farm"
    else
        state.thought = "Monitoring codes, banner, food & auction..."
        state.thoughtKind = "idle"
    end

    -- Compute crisp Row-2 Next Action summary
    local parts = {}
    -- Next level-locked code
    for _, c in ipairs(APL.CODES) do
        if not state.redeemedCodes[c.code] and not state.triedCodes[c.code] then
            if lvl < c.minLevel then
                table.insert(parts, string.format("CODE %s @ Lv.%d", c.code, c.minLevel))
            else
                table.insert(parts, string.format("REDEEM %s NOW", c.code))
            end
            break
        end
    end
    -- Food buff status
    if cfg.AutoFoodBuff then
        if food.active then
            table.insert(parts, string.format("FOOD %s %dh%02dm", food.name, math.floor(food.leftSec / 3600), math.floor((food.leftSec % 3600) / 60)))
        else
            table.insert(parts, "FOOD None (waiting ingr)")
        end
    end
    -- Banner Sniper
    if cfg.AutoBannerSniper then
        local wanted = type(cfg.SniperWanted) == "table" and cfg.SniperWanted or {}
        local isHit = feat.id and wanted[feat.id] == true
        table.insert(parts, string.format("BANNER %s%s (%dm)", feat.id or "?", isHit and " [MATCH!]" or "", math.floor(feat.secondsLeft / 60)))
    end
    -- Auction Sniper
    if cfg.AutoAuctionSniper then
        if lvl < 50 then
            table.insert(parts, string.format("AH Locked (Lv.%d/50)", lvl))
        else
            table.insert(parts, string.format("SNIPE '%s' <=%s", tostring(cfg.AuctionQuery), formatShort(cfg.AuctionMaxPrice)))
        end
    end
    state.nextAction = (#parts > 0) and table.concat(parts, "  │  ") or string.format("Gems/hr: +%s  │  Featured: %s (%dm)", formatShort(state.gemsPerHour), feat.name, math.floor(feat.secondsLeft / 60))
end

function APL.Step(userCfg)
    local rawCfg = userCfg or state.cfg or DEFAULT_CONFIG
    local d = getData()
    if not d then
        state.thought = "Waiting for game data sync..."
        state.thoughtKind = "wait"
        return
    end

    local cfg = resolveKaiTunConfig(rawCfg, d)
    stepBattleSettings(cfg, d)
    stepCodes(cfg, d)
    stepClaims(cfg)
    stepFood(cfg, d)
    stepSummonAndSniper(cfg, d)
    stepUpgrades(cfg, d)
    stepAuction(cfg, d)
    stepFarmMode(cfg, d)
    stepWebhook(cfg, d)
    computeBrainSummary(cfg, d)
    restoreCapability()
end

function APL.SetConfig(userCfg)
    state.cfg = mergeConfig(userCfg)
    return state.cfg
end

function APL.GetConfig()
    return deepCopy(state.cfg or DEFAULT_CONFIG)
end

function APL.GetDefaultConfig()
    return deepCopy(DEFAULT_CONFIG)
end

function APL.Start(userCfg)
    APL.Stop()
    state.cfg = mergeConfig(userCfg)
    state.running = true
    state.sessionStartAt = os.clock()
    state.sessionStartGems = nil
    state.whBaseline = nil
    state.nextWhScanAt = 0
    state.thought = "Initializing BBP APL Engine..."
    state.thoughtKind = "wait"
    pushLog("Engine started")

    if state.cfg.AntiAFK then
        state.afkConn = LocalPlayer.Idled:Connect(function()
            pcall(function()
                VirtualUser:CaptureController()
                VirtualUser:ClickButton2(Vector2.new())
            end)
        end)
    end

    state.thread = task.spawn(function()
        while state.running do
            local activeCfg = state.cfg or DEFAULT_CONFIG
            local ok, err = pcall(APL.Step, activeCfg)
            if not ok then
                state.thought = "Engine Error: " .. tostring(err):sub(1, 80)
                state.thoughtKind = "wait"
                pushLog("Step error: " .. tostring(err))
                warn("[BBP APL]", err)
            end
            task.wait(math.max(0.35, tonumber(activeCfg.TickRate) or 1.0))
        end
    end)
    return APL
end

function APL.Stop()
    state.running = false
    state.thought = "Idle"
    state.thoughtKind = "idle"
    if state.afkConn then
        pcall(function() state.afkConn:Disconnect() end)
        state.afkConn = nil
    end
    if state.thread then
        pcall(task.cancel, state.thread)
        state.thread = nil
    end
end

ENV._APL_ENGINE = APL
return APL

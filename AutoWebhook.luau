--[[
    AutoWebhook.luau — BBP Center Discord Webhook Match Reporter for Anime Adventures
    Sends 3-column Discord embeds on match finish (or manual test) with:
      - User & Level (+ XP)
      - Inline column 1: Player Stats (Gems, Gold, Summer Pearls, Trophies, Star Remnants)
      - Inline column 2: Rewards (XP, Gold, Gems, Trophies, Resource drops, Items, New drops)
      - Inline column 3: Portals summary (unique portals owned with counts)
      - Units summary (in-match placed units with takedowns & upgrades, or equipped loadout)
      - Match Result (Victory/Defeat, Duration, Wave, Level + Difficulty/Weather, Kills & Damage)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local CollectionService = game:GetService("CollectionService")

local LocalPlayer = Players.LocalPlayer
local BBP_LOGO_URL = "https://raw.githubusercontent.com/PeeKillxa/AA_BBPCENTER/main/assets/bbp-center.png"

local ENV = _G
do
    if type(getgenv) == "function" then
        local ok, g = pcall(getgenv)
        if ok and type(g) == "table" then ENV = g end
    end
end

if type(ENV) == "table" and type(ENV._AW_ENGINE) == "table" and type(ENV._AW_ENGINE.Stop) == "function" then
    pcall(ENV._AW_ENGINE.Stop)
end

local AutoWebhook = {}

local DEFAULT_CONFIG = {
    Enabled = false,
    WebhookUrl = "",
    PingUserId = "",
    CustomEmojis = "",
    HideUsername = true,
    ShowPortals = true,
    ShowUnits = true,
    SendOnDefeat = true,
    PingOnRareDrop = true,
    SendOnDungeonChest = true,
    SendOnDailyQuestsComplete = true,
}

local state = {
    running = false,
    cfg = nil,
    status = "Idle",
    lastError = nil,
    lastSentAt = 0,
    cachedData = nil,
    cachedSession = nil,
    finishConn = nil,
    dropConn = nil,
    watchThread = nil,
    sentThisMatch = false,
    wasFinished = false,
    lastWave = 0,
    gameFinAt = nil,
    resultsOpenAt = nil,
    matchStartedAt = os.clock(),
    startCurrencies = nil,
    bufferedDrops = {},
    peakKills = 0,
    peakDmg = 0,
    lastPlacedUnitsText = nil,
    lastPlacedUnitsTd = 0,
    lastBaseHp = nil,
    -- Batched Dungeon Chest Webhook session
    chestSession = nil,
    chestAutoMarkAt = 0,
    chestWatchRoom = nil,
    chestWatchGold = nil,
    chestWatchWood = nil,
    chestWatchBefore = nil,
}

local function mergeConfig(userCfg)
    local cfg = {}
    for k, v in pairs(DEFAULT_CONFIG) do
        cfg[k] = v
    end
    if type(userCfg) == "table" then
        for k, v in pairs(userCfg) do
            if type(v) == type(DEFAULT_CONFIG[k]) then
                cfg[k] = v
            end
        end
    end
    return cfg
end

local function formatCommas(n)
    local num = math.floor(tonumber(n) or 0)
    local neg = num < 0
    local s = tostring(math.abs(num))
    local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return neg and ("-" .. formatted) or formatted
end

local function formatShort(n)
    local num = tonumber(n) or 0
    local abs = math.abs(num)
    if abs >= 1e9 then
        return string.format("%.2fB", num / 1e9)
    elseif abs >= 1e6 then
        return string.format("%.2fM", num / 1e6)
    elseif abs >= 1e3 then
        return string.format("%.1fk", num / 1e3)
    end
    return formatCommas(num)
end

local function formatDuration(seconds)
    local total = math.max(0, math.floor((tonumber(seconds) or 0) + 0.5))
    local hrs = math.floor(total / 3600)
    local mins = math.floor((total % 3600) / 60)
    local secs = total % 60
    return string.format("%02d:%02d:%02d", hrs, mins, secs)
end

local function readValue(parent, name, fallback)
    local obj = parent and parent:FindFirstChild(name)
    if obj and obj:IsA("ValueBase") then
        local ok, val = pcall(function() return obj.Value end)
        if ok then return val end
    end
    return fallback
end

local function getRequestFn()
    for _, src in ipairs({ _G, ENV }) do
        if type(src) == "table" then
            if type(src.request) == "function" then return src.request end
            if type(src.http_request) == "function" then return src.http_request end
            if type(src.syn) == "table" and type(src.syn.request) == "function" then return src.syn.request end
            if type(src.fluxus) == "table" and type(src.fluxus.request) == "function" then return src.fluxus.request end
            if type(src.http) == "table" and type(src.http.request) == "function" then return src.http.request end
        end
    end
    if type(request) == "function" then return request end
    if type(http_request) == "function" then return http_request end
    if type(syn) == "table" and type(syn.request) == "function" then return syn.request end
    if type(fluxus) == "table" and type(fluxus.request) == "function" then return fluxus.request end
    if type(http) == "table" and type(http.request) == "function" then return http.request end
    return nil
end

local function loadGameData()
    if state.cachedData and state.cachedData.Loader then
        return state.cachedData
    end
    local out = {
        Loader = nil,
        Items = {},
        Units = {},
        Weather = {},
        LevelServiceCore = nil,
        UnitServiceCore = nil,
        GUIService = nil,
        TravellingMerchantServiceClient = nil,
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
    out.Weather = fetchData("Weather") or {}

    if out.Loader then
        if type(out.Loader.load_core_service) == "function" then
            local okLv, lsc = pcall(out.Loader.load_core_service, nil, "LevelServiceCore")
            if okLv and type(lsc) == "table" then out.LevelServiceCore = lsc end
            local okU, usc = pcall(out.Loader.load_core_service, nil, "UnitServiceCore")
            if okU and type(usc) == "table" then out.UnitServiceCore = usc end
        end
        if type(out.Loader.load_client_service) == "function" then
            local okG, gsc = pcall(out.Loader.load_client_service, nil, "GUIService")
            if okG and type(gsc) == "table" then out.GUIService = gsc end
            local okT, tmsc = pcall(out.Loader.load_client_service, nil, "TravellingMerchantServiceClient")
            if okT and type(tmsc) == "table" then out.TravellingMerchantServiceClient = tmsc end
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

local function isValidWebhookUrl(url)
    if type(url) ~= "string" then return false end
    local trimmed = url:match("^%s*(.-)%s*$") or ""
    if trimmed == "" then return false end
    return trimmed:match("^https?://[^/%s]+/.+") ~= nil
end

local function collectPlayerHeader(cfg)
    local data = loadGameData()
    local lp = LocalPlayer
    local disp = lp and lp.DisplayName or "Player"
    local uname = lp and lp.Name or "unknown"
    local userTag = cfg.HideUsername and ("||" .. disp .. " (@" .. uname .. ")||") or (disp .. " (@" .. uname .. ")")

    local st = lp and lp:FindFirstChild("_stats")
    local xp = tonumber(st and readValue(st, "player_xp", 0) or 0) or 0
    local lvl = 1
    if data.LevelServiceCore and type(data.LevelServiceCore.calculate_level) == "function" and lp then
        local okL, res = pcall(data.LevelServiceCore.calculate_level, lp, xp)
        if okL and type(res) == "number" then lvl = res end
    end
    return userTag, lvl, xp
end

local function parseCustomEmojis(raw)
    local map = {}
    if type(raw) ~= "string" or raw == "" then return map end
    for entry in raw:gmatch("[^,\n;]+") do
        local k, v = entry:match("^%s*(.-)%s*=%s*(.-)%s*$")
        if k and v and k ~= "" and v ~= "" then
            map[k:lower()] = v
        end
    end
    return map
end

local function collectStatsColumn(emojiMap)
    local sess = getSession()
    local st = LocalPlayer and LocalPlayer:FindFirstChild("_stats")
    local prof = sess and sess.profile_data
    local invNorm = prof and prof.inventory and prof.inventory.normal_items or {}

    local gems = tonumber(st and readValue(st, "gem_amount", nil)) or tonumber(prof and prof.gems) or 0
    local gold = tonumber(st and readValue(st, "gold_amount", nil)) or tonumber(prof and prof.gold_amount) or 0
    local pearls = tonumber(st and readValue(st, "_resourceSummerPearls", nil)) or tonumber(invNorm.SummerPearls) or 0
    local trophies = tonumber(st and readValue(st, "trophies", nil)) or tonumber(prof and prof.trophies) or 0
    local remnants = (tonumber(invNorm.star_remnant) or 0) + (tonumber(invNorm.star_remnant_limited) or 0)

    local em = emojiMap or {}
    local iGems = em.gems or em.gem or "💎"
    local iGold = em.gold or "🪙"
    local iPearls = em.pearls or em.pearl or em.summerpearls or "🐚"
    local iTrophies = em.trophies or em.trophy or "🏆"
    local iRemnants = em.remnants or em.remnant or em.star_remnant or "✨"

    local lines = {
        iGems .. " " .. formatCommas(gems),
        iGold .. " " .. formatCommas(gold),
        iPearls .. " " .. formatCommas(pearls),
        iTrophies .. " " .. formatCommas(trophies),
        iRemnants .. " " .. formatCommas(remnants),
    }
    return table.concat(lines, "\n")
end

local function collectPortalsColumn(emojiMap)
    local data = loadGameData()
    local sess = getSession()
    local uniqueItems = sess and sess.inventory and sess.inventory.inventory_profile_data and sess.inventory.inventory_profile_data.unique_items
    if type(uniqueItems) ~= "table" then
        return "None"
    end

    local counts = {}
    for _, item in pairs(uniqueItems) do
        if type(item) == "table" and item.item_id then
            local def = data.Items[item.item_id]
            if type(def) == "table" and def.item_group == "Portals" then
                local cleanName = tostring(def.name or item.item_id):gsub("%s+Portal$", "")
                counts[cleanName] = (counts[cleanName] or 0) + 1
            end
        end
    end

    local rows = {}
    for name, cnt in pairs(counts) do
        table.insert(rows, { name = name, count = cnt })
    end
    table.sort(rows, function(a, b) return a.name < b.name end)
    if #rows == 0 then
        return "None"
    end

    local em = emojiMap or {}
    local out = {}
    for i, r in ipairs(rows) do
        if i <= 12 then
            local icon = em[r.name:lower()] or em.portal or em.portals or "🌀"
            table.insert(out, string.format("%s %s x%d", icon, r.name, r.count))
        end
    end
    if #rows > 12 then
        table.insert(out, string.format("... +%d more", #rows - 12))
    end
    return table.concat(out, "\n")
end

local function readUnitTakedowns(ust)
    if not ust then return 0 end
    return tonumber(
        readValue(ust, "takedown_count", nil)
        or readValue(ust, "kill_count", nil)
        or readValue(ust, "takedowns", nil)
        or readValue(ust, "kills", nil)
        or readValue(ust, "total_takedowns", 0)
    ) or 0
end

local function readUnitDamage(ust)
    if not ust then return 0 end
    return tonumber(
        readValue(ust, "total_damage", nil)
        or readValue(ust, "damage_dealt", nil)
        or readValue(ust, "damage", 0)
    ) or 0
end

local function readLiveCombatStats()
    local st = LocalPlayer and LocalPlayer:FindFirstChild("_stats")
    local lpKills = tonumber(st and (
        readValue(st, "kills", nil)
        or readValue(st, "takedown_count", nil)
        or readValue(st, "takedowns", nil)
        or readValue(st, "kill_count", nil)
        or readValue(st, "total_kills", nil)
        or readValue(st, "total_takedowns", nil)
    )) or 0
    local lpDmg = tonumber(st and (
        readValue(st, "damage_dealt", nil)
        or readValue(st, "total_damage", nil)
        or readValue(st, "damage", nil)
    )) or 0

    local unitKills, unitDmg = 0, 0
    local unitsFolder = workspace:FindFirstChild("_UNITS")
    if unitsFolder and LocalPlayer then
        for _, u in ipairs(unitsFolder:GetChildren()) do
            local ust = u:FindFirstChild("_stats")
            local ownerVal = ust and (ust:FindFirstChild("player") or ust:FindFirstChild("owner"))
            if ownerVal and ownerVal.Value == LocalPlayer then
                unitKills += readUnitTakedowns(ust)
                unitDmg += readUnitDamage(ust)
            end
        end
    end
    return math.max(lpKills, unitKills), math.max(lpDmg, unitDmg)
end

local function readBaseHealth()
    local bases = workspace:FindFirstChild("_BASES")
    if not bases then return nil end
    local found = nil
    for _, b in ipairs(bases:GetDescendants()) do
        if b:IsA("Humanoid") then
            found = (found or 0) + (tonumber(b.Health) or 0)
        elseif b:IsA("ValueBase") then
            local n = b.Name:lower()
            if n == "hp" or n == "health" or n == "base_hp" or n == "base_health" then
                local v = tonumber(b.Value)
                if v ~= nil then
                    found = (found or 0) + v
                end
            end
        end
    end
    return found
end

local function collectPlacedUnitsText()
    local data = loadGameData()
    local unitsFolder = workspace:FindFirstChild("_UNITS")
    if unitsFolder and LocalPlayer then
        local grouped = {}
        local order = {}
        local totalTakedowns = 0
        for _, u in ipairs(unitsFolder:GetChildren()) do
            local st = u:FindFirstChild("_stats")
            local ownerVal = st and (st:FindFirstChild("player") or st:FindFirstChild("owner"))
            if ownerVal and ownerVal.Value == LocalPlayer and not CollectionService:HasTag(u, "minion_units") then
                local uid = tostring(readValue(st, "id", u.Name))
                local def = data.Units[uid]
                local name = (type(def) == "table" and def.name) or uid
                local upg = tonumber(readValue(st, "upgrade", 0)) or 0
                local maxUpg = (type(def) == "table" and type(def.upgrade) == "table" and #def.upgrade) or 0
                local kills = readUnitTakedowns(st)
                local dmg = readUnitDamage(st)
                totalTakedowns += kills
                local g = grouped[uid]
                if not g then
                    g = { name = name, count = 0, kills = 0, dmg = 0, upg = 0, maxUpg = maxUpg }
                    grouped[uid] = g
                    table.insert(order, g)
                end
                g.count += 1
                g.kills += kills
                g.dmg += dmg
                if upg > g.upg then g.upg = upg end
            end
        end
        if #order > 0 then
            table.sort(order, function(a, b)
                if a.kills ~= b.kills then return a.kills > b.kills end
                if a.dmg ~= b.dmg then return a.dmg > b.dmg end
                return a.count > b.count
            end)
            local lines = {}
            for i, g in ipairs(order) do
                if i <= 10 then
                    if g.dmg > 0 then
                        table.insert(lines, string.format("[ %d ] %s = %s ⚔️ (%s DMG) - [Upg %d/%d]",
                            g.count, g.name, formatCommas(g.kills), formatShort(g.dmg), g.upg, g.maxUpg))
                    else
                        table.insert(lines, string.format("[ %d ] %s = %s ⚔️ - [Upg %d/%d]",
                            g.count, g.name, formatCommas(g.kills), g.upg, g.maxUpg))
                    end
                end
            end
            return table.concat(lines, "\n"), totalTakedowns
        end
    end
    return nil, 0
end

local function collectUnitsSection(isTest)
    local livePlaced, liveTd = collectPlacedUnitsText()
    if livePlaced and (liveTd > 0 or not state.lastPlacedUnitsText or (state.lastPlacedUnitsTd or 0) == 0) then
        return livePlaced
    end
    if not isTest and type(state.lastPlacedUnitsText) == "string" and state.lastPlacedUnitsText ~= "" then
        return state.lastPlacedUnitsText
    end
    if livePlaced then
        return livePlaced
    end

    -- Lobby / unplaced fallback: show equipped loadout
    local data = loadGameData()
    local sess = getSession()
    local col = sess and sess.collection and sess.collection.collection_profile_data
    if type(col) == "table" and type(col.equipped_units) == "table" then
        local owned = col.owned_units or {}
        local slots = {}
        for slotKey, uuid in pairs(col.equipped_units) do
            local slotNum = tonumber(slotKey)
            local u = owned[uuid]
            if slotNum and type(u) == "table" and u.unit_id then
                local def = data.Units[u.unit_id]
                local name = (type(def) == "table" and def.name) or tostring(u.unit_id)
                local lvl = 1
                if data.UnitServiceCore and type(data.UnitServiceCore.calculate_level) == "function" then
                    local okL, lv = pcall(data.UnitServiceCore.calculate_level, u.unit_id, tonumber(u.xp) or 0)
                    if okL and type(lv) == "number" then lvl = lv end
                end
                table.insert(slots, { slot = slotNum, name = name, lvl = lvl })
            end
        end
        table.sort(slots, function(a, b) return a.slot < b.slot end)
        if #slots > 0 then
            local lines = {}
            for _, s in ipairs(slots) do
                table.insert(lines, string.format("[ %d ] %s (Lv. %d)", s.slot, s.name, s.lvl))
            end
            return table.concat(lines, "\n")
        end
    end
    return "No units deployed"
end

local function parseDurationText(str)
    if type(str) ~= "string" then return nil end
    local h, m, s = str:match("(%d+):(%d+):(%d+)")
    if h and m and s then
        return (tonumber(h) or 0) * 3600 + (tonumber(m) or 0) * 60 + (tonumber(s) or 0)
    end
    local mm, ss = str:match("(%d+):(%d+)")
    if mm and ss then
        return (tonumber(mm) or 0) * 60 + (tonumber(ss) or 0)
    end
    return nil
end

local function readCurrentCurrencies()
    local sess = getSession()
    local st = LocalPlayer and LocalPlayer:FindFirstChild("_stats")
    local prof = sess and sess.profile_data
    local invNorm = prof and prof.inventory and prof.inventory.normal_items or {}
    return {
        gems = tonumber(st and readValue(st, "gem_amount", nil)) or tonumber(prof and prof.gems) or 0,
        gold = tonumber(st and readValue(st, "gold_amount", nil)) or tonumber(prof and prof.gold_amount) or 0,
        pearls = tonumber(st and readValue(st, "_resourceSummerPearls", nil)) or tonumber(invNorm.SummerPearls) or 0,
        trophies = tonumber(st and readValue(st, "trophies", nil)) or tonumber(prof and prof.trophies) or 0,
        xp = tonumber(st and readValue(st, "player_xp", 0)) or 0,
    }
end

local function getResultsUISettings()
    local gsc = loadGameData().GUIService
    local rui = type(gsc) == "table" and gsc.results_ui
    if type(rui) == "table" then
        for _, key in ipairs({ "settings", "data", "last_result", "result" }) do
            if type(rui[key]) == "table" then
                return rui[key]
            end
        end
    end
    return nil
end

local function isGuiActuallyVisible(guiObj, stopAt)
    local cur = guiObj
    while cur and cur ~= stopAt do
        if cur:IsA("GuiObject") and cur.Visible == false then
            return false
        elseif cur:IsA("LayerCollector") and cur.Enabled == false then
            return false
        end
        cur = cur.Parent
    end
    return true
end

local function inferCurrencyLabelFromAncestors(obj)
    local cur = obj
    for _ = 1, 4 do
        if not cur then break end
        local n = tostring(cur.Name or ""):lower()
        if n:find("gem", 1, true) or n:find("diamond", 1, true) then return "Gems" end
        if n:find("gold", 1, true) or n:find("coin", 1, true) then return "Gold" end
        if n:find("xp", 1, true) or n:find("exp", 1, true) then return "XP" end
        if n:find("troph", 1, true) then return "Trophies" end
        if n:find("pearl", 1, true) then return "SummerPearls" end
        if n:find("remnant", 1, true) or n:find("star", 1, true) then return "Star Remnants" end
        cur = cur.Parent
    end
    return nil
end

local function scrapeResultsUI()
    local out = {
        victory = nil,
        time_taken = nil,
        waves_completed = nil,
        rewardLines = {},
    }

    local dataFolder = workspace:FindFirstChild("_DATA")
    if dataFolder then
        for _, key in ipairs({ "Victory", "Won", "IsVictory" }) do
            local v = readValue(dataFolder, key, nil)
            if type(v) == "boolean" then
                out.victory = v
                break
            end
        end
        for _, key in ipairs({ "TimeTaken", "ElapsedTime", "GameTime", "MatchTime" }) do
            local t = tonumber(readValue(dataFolder, key, nil))
            if t and t > 0 then
                out.time_taken = t
                break
            end
        end
    end

    local pgui = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
    if not pgui then
        return out
    end
    local candidateGuis = {}
    local mainRes = pgui:FindFirstChild("ResultsUI")
    if mainRes then table.insert(candidateGuis, mainRes) end
    for _, g in ipairs(pgui:GetChildren()) do
        if g ~= mainRes and (g:IsA("LayerCollector") or g:IsA("GuiObject")) then
            local gn = g.Name:lower()
            if gn:find("result", 1, true) or gn:find("finish", 1, true) or gn:find("victory", 1, true) or gn:find("defeat", 1, true) then
                table.insert(candidateGuis, g)
            end
        end
    end

    local seenRewards = {}
    local function addRewardLine(line)
        if not line or line == "" or seenRewards[line] then return end
        seenRewards[line] = true
        table.insert(out.rewardLines, line)
    end

    for _, resultsGui in ipairs(candidateGuis) do
        local open = false
        if resultsGui:IsA("LayerCollector") then
            open = resultsGui.Enabled == true
        elseif resultsGui:IsA("GuiObject") then
            open = resultsGui.Visible == true
        end
        if open then
            for _, d in ipairs(resultsGui:GetDescendants()) do
                if d:IsA("TextLabel") and isGuiActuallyVisible(d, resultsGui) then
                    local raw = tostring(d.Text or ""):gsub("<[^>]+>", ""):match("^%s*(.-)%s*$") or ""
                    if raw ~= "" then
                        local low = raw:lower()
                        if out.victory == nil then
                            if low:find("victory", 1, true) or low:find("stage clear", 1, true) or low:find("you won", 1, true)
                                or low:find("stage complete", 1, true) or low:find("match complete", 1, true) or low:find("cleared", 1, true) then
                                out.victory = true
                            elseif low:find("defeat", 1, true) or low:find("game over", 1, true) or low:find("you lost", 1, true)
                                or low:find("you lose", 1, true) or low == "failed" or low:find("mission failed", 1, true) then
                                out.victory = false
                            end
                        end

                        if not out.time_taken then
                            local tStr = raw:match("[Tt]otal%s+[Tt]ime:%s*(%d+:%d+[:%d]*)")
                                or raw:match("[Tt]ime:%s*(%d+:%d+[:%d]*)")
                            if tStr then
                                out.time_taken = parseDurationText(tStr)
                            end
                        end

                        if not out.waves_completed then
                            local wNum = raw:match("[Ww]aves?%s+[Cc]ompleted:%s*(%d+)")
                            if wNum then
                                out.waves_completed = tonumber(wNum)
                            end
                        end

                        local plusNum, plusRest = raw:match("^%+%s*([%d,%.]+)%s*(.*)$")
                        if plusNum then
                            local cleanNum = tonumber((plusNum:gsub(",", "")))
                            if cleanNum and cleanNum > 0 then
                                plusRest = (plusRest or ""):match("^%s*(.-)%s*$") or ""
                                if plusRest ~= "" then
                                    addRewardLine("+" .. formatCommas(cleanNum) .. " " .. plusRest)
                                else
                                    local inferred = inferCurrencyLabelFromAncestors(d)
                                    if inferred then
                                        addRewardLine("+" .. formatCommas(cleanNum) .. " " .. inferred)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    return out
end

local function mergeResultData(rawData)
    local merged = {}
    local base = type(rawData) == "table" and rawData or getResultsUISettings()
    if type(base) == "table" then
        for k, v in pairs(base) do
            merged[k] = v
        end
    end
    local scraped = scrapeResultsUI()

    if merged.victory == nil and scraped.victory ~= nil then
        merged.victory = scraped.victory
    end

    local stats = {}
    if type(merged.stats) == "table" then
        for k, v in pairs(merged.stats) do
            stats[k] = v
        end
    end
    if (tonumber(stats.time_taken) or 0) <= 0 then
        if scraped.time_taken and scraped.time_taken > 0 then
            stats.time_taken = scraped.time_taken
        elseif workspace:FindFirstChild("_LOBBIES") == nil and state.matchStartedAt then
            local elapsed = math.floor(os.clock() - state.matchStartedAt)
            if elapsed > 0 and elapsed < 86400 then
                stats.time_taken = elapsed
            end
        end
    end
    if (tonumber(stats.waves_completed) or 0) <= 0 and scraped.waves_completed then
        stats.waves_completed = scraped.waves_completed
    end
    merged.stats = stats

    -- Fallback victory/defeat detection via base HP and final wave when remote/UI didn't expose it
    if merged.victory == nil then
        local hp = readBaseHealth()
        if hp == nil then hp = state.lastBaseHp end
        if hp ~= nil then
            merged.victory = (hp > 0)
        else
            local data = loadGameData()
            local ld = data.Loader and data.Loader.LevelData
            local waveNow = tonumber(stats.waves_completed) or tonumber(readValue(workspace, "_wave_num", 0)) or 0
            local maxWaves = tonumber(type(ld) == "table" and (ld.total_waves or ld.waves or (type(ld.wave_data) == "table" and #ld.wave_data))) or nil
            if not maxWaves and type(ld) == "table" and tostring(ld.name or ld.id or ""):lower():find("summer", 1, true) then
                maxWaves = 50
            end
            if maxWaves and maxWaves > 0 and waveNow > 0 then
                merged.victory = (waveNow >= maxWaves)
            end
        end
    end

    if #scraped.rewardLines > 0 then
        merged._scraped_rewards = scraped.rewardLines
    end

    local hasStructuredRewards = (tonumber(merged.xp_reward) or 0) > 0
        or (tonumber(merged.gold_reward) or 0) > 0
        or (tonumber(merged.gem_reward) or 0) > 0
        or (tonumber(merged.first_completion_gems) or 0) > 0
        or (tonumber(merged.trophy_reward) or 0) > 0
        or (type(merged.resource_reward) == "table" and next(merged.resource_reward) ~= nil)
        or (type(merged.item_reward) == "table" and next(merged.item_reward) ~= nil)
        or (type(merged.new_items) == "table" and #merged.new_items > 0)
        or (type(merged.new_units) == "table" and #merged.new_units > 0)

    if not hasStructuredRewards and state.startCurrencies then
        local cur = readCurrentCurrencies()
        local dGems = cur.gems - (state.startCurrencies.gems or cur.gems)
        local dGold = cur.gold - (state.startCurrencies.gold or cur.gold)
        local dPearls = cur.pearls - (state.startCurrencies.pearls or cur.pearls)
        local dTrophies = cur.trophies - (state.startCurrencies.trophies or cur.trophies)
        local dXp = cur.xp - (state.startCurrencies.xp or cur.xp)
        local deltaLines = {}
        if dGems > 0 then table.insert(deltaLines, "+" .. formatCommas(dGems) .. " Gems") end
        if dGold > 0 then table.insert(deltaLines, "+" .. formatCommas(dGold) .. " Gold") end
        if dPearls > 0 then table.insert(deltaLines, "+" .. formatCommas(dPearls) .. " SummerPearls") end
        if dTrophies > 0 then table.insert(deltaLines, "+" .. formatCommas(dTrophies) .. " Trophies") end
        if dXp > 0 then table.insert(deltaLines, "+" .. formatCommas(dXp) .. " XP") end
        if #deltaLines > 0 then
            merged._delta_rewards = deltaLines
        end
    end

    return merged
end

local function collectRewardsAndRare(resultData, extraDrops, isTest)
    local data = loadGameData()
    local sess = getSession()
    local prof = sess and sess.profile_data
    local norm = prof and prof.inventory and prof.inventory.normal_items or {}
    local lines = {}
    local rareList = {}

    if isTest and type(resultData) ~= "table" then
        return "+0 XP (Test Preview)\nNo match rewards yet", {}
    end

    if type(resultData) == "table" then
        if tonumber(resultData.xp_reward) and resultData.xp_reward > 0 then
            table.insert(lines, "+" .. formatCommas(resultData.xp_reward) .. " XP")
        end
        if tonumber(resultData.gold_reward) and resultData.gold_reward > 0 then
            table.insert(lines, "+" .. formatCommas(resultData.gold_reward) .. " Gold")
        end
        local gemTotal = (tonumber(resultData.gem_reward) or 0) + (tonumber(resultData.first_completion_gems) or 0)
        if gemTotal > 0 then
            table.insert(lines, "+" .. formatCommas(gemTotal) .. " Gems")
        end
        local trophyTotal = (tonumber(resultData.trophy_reward) or 0) + (tonumber(resultData.first_completion_trophies) or 0)
        if trophyTotal > 0 then
            table.insert(lines, "+" .. formatCommas(trophyTotal) .. " Trophies")
        end
        if type(resultData.resource_reward) == "table" then
            local lpStats = LocalPlayer and LocalPlayer:FindFirstChild("_stats")
            for resId, amt in pairs(resultData.resource_reward) do
                if tonumber(amt) and amt > 0 then
                    local owned = tonumber(norm[resId]) or (resId == "SummerPearls" and tonumber(readValue(lpStats, "_resourceSummerPearls", 0)) or nil)
                    if owned then
                        table.insert(lines, string.format("+%s %s [%s]", formatCommas(amt), tostring(resId), formatCommas(owned)))
                    else
                        table.insert(lines, string.format("+%s %s", formatCommas(amt), tostring(resId)))
                    end
                end
            end
        end
        if type(resultData.item_reward) == "table" then
            for itemId, amt in pairs(resultData.item_reward) do
                if tonumber(amt) and amt > 0 then
                    local def = data.Items[itemId]
                    local name = (type(def) == "table" and def.name) or tostring(itemId)
                    local owned = tonumber(norm[itemId])
                    if owned then
                        table.insert(lines, string.format("+%s %s [%s]", formatCommas(amt), name, formatCommas(owned)))
                    else
                        table.insert(lines, string.format("+%s %s", formatCommas(amt), name))
                    end
                end
            end
        end
        if type(resultData.new_items) == "table" then
            for _, ni in ipairs(resultData.new_items) do
                if type(ni) == "table" and ni.item_id then
                    local def = data.Items[ni.item_id]
                    local name = (type(def) == "table" and def.name) or tostring(ni.item_id)
                    local rarity = type(def) == "table" and tostring(def.rarity or "") or ""
                    local group = type(def) == "table" and tostring(def.item_group or "") or ""
                    local amt = tonumber(ni.amount) or 1
                    table.insert(lines, string.format("+%s %s", formatCommas(amt), name))
                    if rarity == "Secret" or rarity == "Mythic" or group == "Portals" or group == "Charms" then
                        table.insert(rareList, name)
                    end
                end
            end
        end
        if type(resultData.new_units) == "table" then
            for _, nu in ipairs(resultData.new_units) do
                if type(nu) == "table" and nu.unit_id then
                    local def = data.Units[nu.unit_id]
                    local name = (type(def) == "table" and def.name) or tostring(nu.unit_id)
                    local rarity = type(def) == "table" and tostring(def.rarity or "") or ""
                    table.insert(lines, "+1 Unit: " .. name)
                    if rarity == "Secret" or rarity == "Mythic" then
                        table.insert(rareList, name)
                    end
                end
            end
        end
    end

    if type(extraDrops) == "table" then
        for _, txt in ipairs(extraDrops) do
            table.insert(lines, txt)
        end
    end

    if #lines == 0 and type(resultData) == "table" then
        local fallbackList = type(resultData._scraped_rewards) == "table" and #resultData._scraped_rewards > 0
            and resultData._scraped_rewards
            or (type(resultData._delta_rewards) == "table" and resultData._delta_rewards or nil)
        if fallbackList then
            for _, txt in ipairs(fallbackList) do
                table.insert(lines, txt)
            end
        end
    end

    if #lines == 0 then
        return "None", rareList
    end
    if #lines > 14 then
        local trimmed = {}
        for i = 1, 14 do trimmed[i] = lines[i] end
        table.insert(trimmed, string.format("... +%d more", #lines - 14))
        return table.concat(trimmed, "\n"), rareList
    end
    return table.concat(lines, "\n"), rareList
end

local function collectMatchResult(resultData, isTest)
    local data = loadGameData()
    local liveKills, liveDmg = readLiveCombatStats()
    local stats = type(resultData) == "table" and type(resultData.stats) == "table" and resultData.stats or {}
    local resKills = tonumber(stats.kills or stats.takedowns or (type(resultData) == "table" and resultData.kills)) or 0
    local resDmg = tonumber(stats.damage_dealt or stats.total_damage or stats.damage or (type(resultData) == "table" and resultData.damage_dealt)) or 0
    local kills = math.max(liveKills, resKills, (not isTest and tonumber(state.peakKills) or 0))
    local dmg = math.max(liveDmg, resDmg, (not isTest and tonumber(state.peakDmg) or 0))

    if isTest and type(resultData) ~= "table" then
        local inLobby = workspace:FindFirstChild("_LOBBIES") ~= nil
        local locText = inLobby and "Lobby (Test Webhook Preview)" or tostring((data.Loader and data.Loader.LevelData and data.Loader.LevelData.name) or "In-Match Preview")
        return table.concat({
            "🧪 Webhook Test - 00:00:00 - Wave 0",
            locText,
            string.format("%s kills - %s dmg", formatCommas(kills), formatCommas(dmg)),
        }, "\n"), 0xAFB0FF
    end

    local vFlag = type(resultData) == "table" and resultData.victory or nil
    local icon, label, color
    if vFlag == true then
        icon, label, color = "🏆", "Victory", 0x2ECC71
    elseif vFlag == false then
        icon, label, color = "💀", "Defeat", 0xE74C3C
    else
        icon, label, color = "🏁", "Match Ended", 0xAFB0FF
    end

    local dur = formatDuration(stats.time_taken or 0)
    local waves = tonumber(stats.waves_completed) or tonumber(readValue(workspace, "_wave_num", 0)) or 0

    local ld = data.Loader and data.Loader.LevelData
    local dataFolder = workspace:FindFirstChild("_DATA")
    local title = (type(resultData) == "table" and resultData.title)
        or (type(ld) == "table" and ld.name)
        or readValue(dataFolder, "Level", nil)
        or readValue(dataFolder, "MapName", nil)
        or "Match"
    local suffix = ""
    if type(ld) == "table" then
        if ld._weather and type(data.Weather[ld._weather]) == "table" then
            suffix = "Weather: " .. tostring(data.Weather[ld._weather].name or ld._weather)
        elseif ld._difficulty then
            suffix = tostring(ld._difficulty)
        elseif ld._challenge then
            suffix = tostring(ld._challenge)
        end
    end
    local stageLine = suffix ~= "" and (tostring(title) .. " - " .. suffix) or tostring(title)

    return table.concat({
        string.format("%s %s - %s - Wave %d", icon, label, dur, waves),
        stageLine,
        string.format("%s kills - %s dmg", formatCommas(kills), formatCommas(dmg)),
    }, "\n"), color
end

function AutoWebhook.BuildPayload(userCfg, resultData, isTest, dropsOverride)
    local cfg = mergeConfig(userCfg or state.cfg)
    local emojiMap = parseCustomEmojis(cfg.CustomEmojis)
    local userTag, lvl, xp = collectPlayerHeader(cfg)
    local statsText = collectStatsColumn(emojiMap)
    local rewardsText, rareDrops = collectRewardsAndRare(resultData, dropsOverride or state.bufferedDrops, isTest)
    local portalsText = cfg.ShowPortals and collectPortalsColumn(emojiMap) or nil
    local unitsText = cfg.ShowUnits and collectUnitsSection(isTest) or nil
    local matchText, embedColor = collectMatchResult(resultData, isTest)

    local function clampField(txt, maxLen)
        local s = tostring(txt or "")
        if #s <= maxLen then return s end
        return s:sub(1, maxLen - 3) .. "..."
    end

    local fields = {
        { name = "Player Stats", value = clampField(statsText, 1000), inline = true },
        { name = "Rewards", value = clampField(rewardsText, 1000), inline = true },
    }
    if portalsText then
        table.insert(fields, { name = "Portals", value = clampField(portalsText, 1000), inline = true })
    end
    if unitsText then
        table.insert(fields, { name = "Units", value = clampField(unitsText, 1000), inline = false })
    end
    table.insert(fields, { name = "Match Result", value = clampField(matchText, 1000), inline = false })

    local content = ""
    local pingId = tostring(cfg.PingUserId or ""):match("(%d+)")
    if pingId and not isTest and cfg.PingOnRareDrop and #rareDrops > 0 then
        content = string.format("<@%s> Rare drop: **%s**", pingId, table.concat(rareDrops, ", "))
    end

    local isoTime = os.date("!%Y-%m-%dT%H:%M:%SZ")
    return {
        username = "BBP Center",
        avatar_url = BBP_LOGO_URL,
        content = content ~= "" and content or nil,
        embeds = {
            {
                title = "Anime Adventures",
                description = clampField(string.format("**User:** %s\n**Level:** %d [%s XP]", userTag, lvl, formatCommas(xp)), 4000),
                color = embedColor,
                thumbnail = { url = BBP_LOGO_URL },
                fields = fields,
                footer = {
                    text = "BBP Center • Anime Adventures",
                    icon_url = BBP_LOGO_URL,
                },
                timestamp = isoTime,
            },
        },
    }
end

local function postPayload(url, payload)
    if not isValidWebhookUrl(url) then
        return false, "Invalid Discord webhook URL"
    end
    local reqFn = getRequestFn()
    if not reqFn then
        return false, "Executor HTTP request() unavailable"
    end
    if type(ENV) == "table" and ENV._AP_TELEPORTING then
        return false, "Skipped during teleport", false
    end
    local okJson, body = pcall(function()
        return HttpService:JSONEncode(payload)
    end)
    if not okJson then
        return false, "JSON encode err: " .. tostring(body)
    end
    if type(ENV) == "table" then ENV._AP_HTTP_INFLIGHT = (tonumber(ENV._AP_HTTP_INFLIGHT) or 0) + 1 end
    local ok, res = pcall(reqFn, {
        Url = url:match("^%s*(.-)%s*$"),
        Method = "POST",
        Headers = { ["Content-Type"] = "application/json" },
        Body = body,
    })
    if type(ENV) == "table" then ENV._AP_HTTP_INFLIGHT = math.max(0, (tonumber(ENV._AP_HTTP_INFLIGHT) or 1) - 1) end
    if not ok then
        return false, tostring(res), false
    end
    if res == true or res == nil or res == "" then
        return true, "Sent (204)", false
    end
    local code = type(res) == "table" and tonumber(res.StatusCode or res.Status) or 0
    if (type(res) == "table" and res.Success == true) or (code >= 200 and code < 300) then
        return true, "Sent (" .. tostring(code > 0 and code or 204) .. ")", false
    end
    local errBody = type(res) == "table" and type(res.Body) == "string" and res.Body ~= "" and (": " .. res.Body:sub(1, 120)) or ""
    local retryable = (code == 429) or (code >= 500 and code < 600)
    return false, "HTTP " .. tostring(code) .. errBody, retryable
end

function AutoWebhook.SendTest(userCfg)
    local cfg = mergeConfig(userCfg or state.cfg)
    local gsc = loadGameData().GUIService
    local existing = gsc and gsc.results_ui and gsc.results_ui.settings or nil
    local payload = AutoWebhook.BuildPayload(cfg, existing, true)
    local ok, msg = postPayload(cfg.WebhookUrl, payload)
    state.status = msg
    if not ok then state.lastError = msg end
    return ok, msg
end

local function syncWebhookEnvFlags()
    if type(ENV) ~= "table" then return end
    local cfg = state.cfg
    ENV._AW_ENABLED = (state.running == true and type(cfg) == "table" and cfg.Enabled == true and isValidWebhookUrl(cfg.WebhookUrl))
    ENV._AW_SENT_THIS_MATCH = (state.postDoneThisMatch == true)
end

function AutoWebhook.SetConfig(userCfg)
    state.cfg = mergeConfig(userCfg)
    syncWebhookEnvFlags()
    return state.cfg
end

local function dispatchMatchWebhook(resultData)
    if not state.running then return end
    local activeCfg = state.cfg or DEFAULT_CONFIG
    if not activeCfg.Enabled then return end
    if not isValidWebhookUrl(activeCfg.WebhookUrl) then
        state.status = "Invalid Webhook URL"
        state.lastError = "Invalid Discord webhook URL"
        state.postDoneThisMatch = true
        syncWebhookEnvFlags()
        return
    end
    if state.sentThisMatch then return end
    local now = os.clock()
    if now - state.lastSentAt < 10 then return end
    if type(ENV) == "table" and (now - (tonumber(ENV._AW_LAST_DISPATCH_AT) or 0)) < 12 then
        state.sentThisMatch = true
        state.postDoneThisMatch = true
        syncWebhookEnvFlags()
        return
    end

    if type(resultData) == "table" and resultData.victory == false and not activeCfg.SendOnDefeat then
        state.sentThisMatch = true
        state.postDoneThisMatch = true
        syncWebhookEnvFlags()
        state.status = "Skipped Defeat"
        return
    end

    state.sentThisMatch = true
    state.lastSentAt = now
    if type(ENV) == "table" then ENV._AW_LAST_DISPATCH_AT = now end
    local dropsSnap = state.bufferedDrops
    state.bufferedDrops = {}

    -- Snapshot units immediately before AutoReplay clears _UNITS; merge ResultsUI fallback when remote payload is nil
    task.spawn(function()
        local okBuild, payload = xpcall(function()
            local dataTbl = mergeResultData(resultData)
            if dataTbl.victory == false and not activeCfg.SendOnDefeat then
                return "SKIP_DEFEAT"
            end
            return AutoWebhook.BuildPayload(activeCfg, dataTbl, false, dropsSnap)
        end, debug.traceback)
        if not okBuild then
            state.status = "Build err"
            state.lastError = tostring(payload)
            state.postDoneThisMatch = true
            syncWebhookEnvFlags()
            warn("[AutoWebhook]", payload)
            return
        end
        if payload == "SKIP_DEFEAT" then
            state.status = "Skipped Defeat"
            state.postDoneThisMatch = true
            syncWebhookEnvFlags()
            return
        end
        local ok, msg, retryable = postPayload(activeCfg.WebhookUrl, payload)
        if not ok and retryable then
            -- Retry once ONLY on explicit Discord 429 / 5xx (never retry on 204/empty response!)
            task.wait(1.5)
            ok, msg = postPayload(activeCfg.WebhookUrl, payload)
        end
        state.status = msg
        if not ok then
            state.lastError = msg
            warn("[AutoWebhook]", msg)
        end
        state.postDoneThisMatch = true
        syncWebhookEnvFlags()
    end)
end

-- ============================================================================
-- DUNGEON CHEST WEBHOOK (Batched per Chest Room — Works Auto & Manual!)
-- ============================================================================
local function snapshotInventoryForChest()
    local sess = getSession()
    local prof = sess and sess.profile_data
    local invNorm = prof and prof.inventory and prof.inventory.normal_items or {}
    local invUniq = (sess and sess.inventory and sess.inventory.inventory_profile_data and sess.inventory.inventory_profile_data.unique_items)
        or (prof and prof.inventory and prof.inventory.unique_items)
        or {}
    local colUnits = (sess and sess.collection and sess.collection.collection_profile_data and sess.collection.collection_profile_data.units)
        or (prof and prof.collection and prof.collection.units)
        or {}

    local normCopy = {}
    if type(invNorm) == "table" then
        for k, v in pairs(invNorm) do
            if type(v) == "number" then normCopy[tostring(k)] = v end
        end
    end
    local resCopy = {}
    if type(prof) == "table" and type(prof.resources) == "table" then
        for k, v in pairs(prof.resources) do
            if type(v) == "number" then resCopy[tostring(k)] = v end
        end
    end
    local uniqSet = {}
    if type(invUniq) == "table" then
        for k, it in pairs(invUniq) do
            local uid = (type(it) == "table" and it.uuid) or tostring(k)
            uniqSet[uid] = true
        end
    end
    local unitSet = {}
    if type(colUnits) == "table" then
        for k, u in pairs(colUnits) do
            local uid = (type(u) == "table" and u.uuid) or tostring(k)
            unitSet[uid] = true
        end
    end

    return {
        currencies = readCurrentCurrencies(),
        normalItems = normCopy,
        resources = resCopy,
        uniqueUuids = uniqSet,
        unitUuids = unitSet,
    }
end

local function isRareChestReward(id, name, rarity, itemGroup, isUnit)
    local rLow = string.lower(tostring(rarity or ""))
    local gLow = string.lower(tostring(itemGroup or ""))
    local idLow = string.lower(tostring(id or ""))
    local nLow = string.lower(tostring(name or ""))
    if isUnit and (rLow == "secret" or rLow == "mythic" or rLow == "exclusive") then return true end
    if rLow == "secret" or rLow == "mythic" or rLow == "exclusive" then return true end
    if gLow == "portals" or gLow == "relics" or gLow == "arena charms" or gLow == "skins" then return true end
    if idLow:find("portal", 1, true) or idLow:find("relic", 1, true) or idLow:find("trait_token", 1, true)
        or idLow:find("star_remnant", 1, true) or idLow:find("secret", 1, true) then
        return true
    end
    if nLow:find("secret", 1, true) or nLow:find("portal", 1, true) or nLow:find("remnant", 1, true) or nLow:find("reroll", 1, true) then
        return true
    end
    return false
end

local function buildDungeonChestPayload(cfg, session, afterSnap)
    local data = loadGameData()
    local emojiMap = parseCustomEmojis(cfg.CustomEmojis)
    local userTag, lvl, xp = collectPlayerHeader(cfg)
    local before = session.before or afterSnap

    local rewardLines = {}
    local rareDrops = {}
    local seenNames = {}

    local function addReward(icon, name, amt, rareFlag)
        if not name or name == "" then return end
        local n = math.floor(tonumber(amt) or 1)
        if n <= 0 then return end
        seenNames[string.lower(name)] = true
        table.insert(rewardLines, string.format("%s +%s %s", icon, formatCommas(n), name))
        if rareFlag then
            table.insert(rareDrops, (n > 1) and (name .. " x" .. tostring(n)) or name)
        end
    end

    -- 1. Currency deltas
    local curB = before.currencies or {}
    local curA = afterSnap.currencies or {}
    local dGems = (curA.gems or 0) - (curB.gems or 0)
    local dGold = (curA.gold or 0) - (curB.gold or 0)
    local dPearls = (curA.pearls or 0) - (curB.pearls or 0)
    local dTrophies = (curA.trophies or 0) - (curB.trophies or 0)
    if dGems > 0 then addReward(emojiMap.gems or "💎", "Gems", dGems, false) end
    if dGold > 0 then addReward(emojiMap.gold or "🪙", "Gold", dGold, false) end
    if dPearls > 0 then addReward(emojiMap.pearls or "🐚", "Summer Pearls", dPearls, false) end
    if dTrophies > 0 then addReward(emojiMap.trophies or "🏆", "Trophies", dTrophies, false) end

    -- 2. profile_data.resources deltas (excluding duplicates)
    local skipRes = { SummerPearls = true }
    for rk, rv in pairs(afterSnap.resources or {}) do
        if not skipRes[rk] then
            local diff = rv - (tonumber(before.resources and before.resources[rk]) or 0)
            if diff > 0 then
                local def = data.Items[rk]
                local nm = (type(def) == "table" and def.name) or rk
                addReward("✨", nm, diff, isRareChestReward(rk, nm, type(def) == "table" and def.rarity, type(def) == "table" and def.item_group, false))
            end
        end
    end

    -- 3. normal_items deltas
    local normalRows = {}
    for ik, iv in pairs(afterSnap.normalItems or {}) do
        if ik ~= "SummerPearls" then
            local diff = iv - (tonumber(before.normalItems and before.normalItems[ik]) or 0)
            if diff > 0 then
                local def = data.Items[ik]
                local nm = (type(def) == "table" and def.name) or ik
                local rar = type(def) == "table" and def.rarity or nil
                local grp = type(def) == "table" and def.item_group or nil
                local isRare = isRareChestReward(ik, nm, rar, grp, false)
                table.insert(normalRows, { id = ik, name = nm, diff = diff, rare = isRare })
            end
        end
    end
    table.sort(normalRows, function(a, b)
        if a.rare ~= b.rare then return a.rare end
        return a.name < b.name
    end)
    for _, r in ipairs(normalRows) do
        local ic = r.rare and "✨" or "📦"
        if r.id:lower():find("trait_token", 1, true) then ic = "🎲"
        elseif r.id:lower():find("key", 1, true) then ic = "🗝️" end
        addReward(ic, r.name, r.diff, r.rare)
    end

    -- 4. New unique_items (Portals, Relics, Charms, Skins)
    local sess = getSession()
    local prof = sess and sess.profile_data
    local invUniq = (sess and sess.inventory and sess.inventory.inventory_profile_data and sess.inventory.inventory_profile_data.unique_items)
        or (prof and prof.inventory and prof.inventory.unique_items)
        or {}
    local uniqGrouped = {}
    if type(invUniq) == "table" then
        for k, it in pairs(invUniq) do
            if type(it) == "table" then
                local uid = it.uuid or tostring(k)
                if not (before.uniqueUuids and before.uniqueUuids[uid]) then
                    local iid = tostring(it.item_id or "unique_item")
                    local def = data.Items[iid]
                    local nm = (type(def) == "table" and def.name) or iid
                    local rar = type(def) == "table" and def.rarity or nil
                    local grp = type(def) == "table" and def.item_group or nil
                    local g = uniqGrouped[nm] or { id = iid, name = nm, count = 0, rarity = rar, group = grp }
                    g.count += 1
                    uniqGrouped[nm] = g
                end
            end
        end
    end
    for _, g in pairs(uniqGrouped) do
        local isRare = isRareChestReward(g.id, g.name, g.rarity, g.group, false)
        local ic = (tostring(g.group or ""):lower() == "portals") and "🌀" or "🌟"
        addReward(ic, g.name, g.count, isRare)
    end

    -- 5. New Units (e.g. Secret / Mythic Dungeon units!)
    local colUnits = (sess and sess.collection and sess.collection.collection_profile_data and sess.collection.collection_profile_data.units)
        or (prof and prof.collection and prof.collection.units)
        or {}
    local unitGrouped = {}
    if type(colUnits) == "table" then
        for k, u in pairs(colUnits) do
            if type(u) == "table" then
                local uid = u.uuid or tostring(k)
                if not (before.unitUuids and before.unitUuids[uid]) then
                    local unitId = tostring(u.unit_id or "unit")
                    local def = data.Units[unitId]
                    local nm = (type(def) == "table" and def.name) or unitId
                    local rar = type(def) == "table" and def.rarity or "Unit"
                    local label = string.format("%s [%s]", nm, tostring(rar))
                    local g = unitGrouped[label] or { id = unitId, name = label, count = 0, rarity = rar }
                    g.count += 1
                    unitGrouped[label] = g
                end
            end
        end
    end
    for _, g in pairs(unitGrouped) do
        addReward("⭐", "Unit: " .. g.name, g.count, true)
    end

    -- 6. Merge any show_unit_and_item_rewards drops not already represented in inventory diff
    local eventGrouped = {}
    for _, ed in ipairs(session.eventDrops or {}) do
        if type(ed) == "table" and ed.name and not seenNames[string.lower(ed.name)] then
            local g = eventGrouped[ed.name] or { name = ed.name, amount = 0, rare = ed.rare == true, isUnit = ed.isUnit == true }
            g.amount += (tonumber(ed.amount) or 1)
            eventGrouped[ed.name] = g
        end
    end
    for _, g in pairs(eventGrouped) do
        addReward(g.isUnit and "⭐" or (g.rare and "✨" or "📦"), g.isUnit and ("Unit: " .. g.name) or g.name, g.amount, g.rare or g.isUnit)
    end

    local rewardsText = (#rewardLines > 0) and table.concat(rewardLines, "\n") or "*(Opened — no inventory delta detected)*"
    local statsText = collectStatsColumn(emojiMap)
    local dKeys = tonumber(afterSnap.normalItems and afterSnap.normalItems.dungeon_key) or 0
    statsText = statsText .. "\n🗝️ Dungeon Keys: " .. formatCommas(dKeys)

    local chestParts = {}
    if (session.goldCount or 0) > 0 then
        table.insert(chestParts, string.format("🟡 **Gold Chest x%d**", session.goldCount))
    end
    if (session.woodCount or 0) > 0 then
        table.insert(chestParts, string.format("🟫 **Wood Chest x%d**", session.woodCount))
    end
    local chestLine = (#chestParts > 0) and table.concat(chestParts, " · ") or "Dungeon Chest"
    local roomNum = tonumber(session.room) or 20
    local roomTag = (roomNum >= 20) and "Room 20 (Final)" or ("Room " .. tostring(roomNum))

    local embedColor = (#rareDrops > 0) and 0xF266A5 or ((session.goldCount or 0) > 0 and 0xFBCD74 or 0xE6A15C)
    local content = ""
    local pingId = tostring(cfg.PingUserId or ""):match("(%d+)")
    if pingId and cfg.PingOnRareDrop and #rareDrops > 0 then
        content = string.format("<@%s> 🎁 Dungeon Chest Rare Drop: **%s**", pingId, table.concat(rareDrops, ", "))
    end

    local function clampF(txt, maxLen)
        local s = tostring(txt or "")
        if #s <= maxLen then return s end
        return s:sub(1, maxLen - 3) .. "..."
    end

    return {
        username = "BBP Center",
        avatar_url = BBP_LOGO_URL,
        content = content ~= "" and content or nil,
        embeds = {
            {
                title = "🎁 Dungeon Chests Opened — " .. roomTag,
                description = clampF(string.format("**User:** %s\n**Level:** %d [%s XP]\n**Opened:** %s",
                    userTag, lvl, formatCommas(xp), chestLine), 4000),
                color = embedColor,
                thumbnail = { url = BBP_LOGO_URL },
                fields = {
                    { name = "Chest Rewards", value = clampF(rewardsText, 1000), inline = true },
                    { name = "Player Stats", value = clampF(statsText, 1000), inline = true },
                },
                footer = {
                    text = "BBP Center • Dungeon Chest Report",
                    icon_url = BBP_LOGO_URL,
                },
                timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
            },
        },
    }
end

function AutoWebhook.BeginDungeonChestSession(roomNum)
    local activeCfg = state.cfg or DEFAULT_CONFIG
    if not (state.running and activeCfg.Enabled and activeCfg.SendOnDungeonChest ~= false and isValidWebhookUrl(activeCfg.WebhookUrl)) then
        return
    end
    local rNum = tonumber(roomNum) or 20
    if state.chestSession and state.chestSession.room ~= rNum and ((state.chestSession.goldCount or 0) + (state.chestSession.woodCount or 0)) > 0 then
        AutoWebhook.FlushDungeonChestSession()
    end
    if not state.chestSession then
        state.chestSession = {
            room = rNum,
            goldCount = 0,
            woodCount = 0,
            before = snapshotInventoryForChest(),
            eventDrops = {},
            startedAt = os.clock(),
            lastOpenAt = os.clock(),
        }
    end
    state.chestAutoMarkAt = os.clock()
end

function AutoWebhook.RecordDungeonChestOpen(roomNum, isGold, directResp)
    local activeCfg = state.cfg or DEFAULT_CONFIG
    if not (state.running and activeCfg.Enabled and activeCfg.SendOnDungeonChest ~= false and isValidWebhookUrl(activeCfg.WebhookUrl)) then
        return
    end
    if not state.chestSession then
        AutoWebhook.BeginDungeonChestSession(roomNum)
    end
    local cs = state.chestSession
    if not cs then return end
    if isGold then
        cs.goldCount = (cs.goldCount or 0) + 1
    else
        cs.woodCount = (cs.woodCount or 0) + 1
    end
    cs.lastOpenAt = os.clock()
    state.chestAutoMarkAt = os.clock()

    -- Also parse direct remote return payload if the server returned rewards directly
    if type(directResp) == "table" then
        local data = loadGameData()
        local function addDirectEntry(entry, isUnit)
            if type(entry) ~= "table" then return end
            local id = isUnit and (entry.unit_id or entry.id) or (entry.item_id or entry.id)
            if not id then return end
            local def = isUnit and data.Units[id] or data.Items[id]
            local nm = (type(def) == "table" and def.name) or tostring(id)
            local rar = type(def) == "table" and def.rarity or nil
            local grp = type(def) == "table" and def.item_group or nil
            table.insert(cs.eventDrops, {
                name = nm,
                amount = tonumber(entry.amount or entry.qty or entry.count) or 1,
                rare = isRareChestReward(id, nm, rar, grp, isUnit),
                isUnit = isUnit,
            })
        end
        if type(directResp.items) == "table" then
            for _, e in pairs(directResp.items) do addDirectEntry(e, false) end
        end
        if type(directResp.units) == "table" then
            for _, e in pairs(directResp.units) do addDirectEntry(e, true) end
        end
        if type(directResp.rewards) == "table" then
            for _, e in pairs(directResp.rewards) do
                if type(e) == "table" then
                    addDirectEntry(e, e.unit_id ~= nil)
                end
            end
        end
    end
end

function AutoWebhook.FlushDungeonChestSession()
    local cs = state.chestSession
    if not cs then return false end
    if ((cs.goldCount or 0) + (cs.woodCount or 0)) <= 0 then
        state.chestSession = nil
        return false
    end
    state.chestSession = nil
    local activeCfg = state.cfg or DEFAULT_CONFIG
    if not (activeCfg.Enabled and activeCfg.SendOnDungeonChest ~= false and isValidWebhookUrl(activeCfg.WebhookUrl)) then
        return false
    end
    task.spawn(function()
        -- Allow final server replication of items/currencies + show_unit_and_item_rewards
        task.wait(0.45)
        local okBuild, payload = pcall(function()
            local afterSnap = snapshotInventoryForChest()
            return buildDungeonChestPayload(activeCfg, cs, afterSnap)
        end)
        if not okBuild or type(payload) ~= "table" then
            state.lastError = "Chest webhook build err: " .. tostring(payload)
            return
        end
        local ok, msg, retryable = postPayload(activeCfg.WebhookUrl, payload)
        if not ok and retryable then
            task.wait(1.5)
            ok, msg = postPayload(activeCfg.WebhookUrl, payload)
        end
        state.status = "Chest: " .. tostring(msg)
        if not ok then
            state.lastError = msg
            warn("[AutoWebhook Chest]", msg)
        end
    end)
    return true
end

local function attachRemotes()
    local ep = ReplicatedStorage:FindFirstChild("endpoints")
    local s2c = ep and ep:FindFirstChild("server_to_client")
    local dropRemote = s2c and s2c:FindFirstChild("show_unit_and_item_rewards")
    local finRemote = s2c and s2c:FindFirstChild("game_finished")

    if not state.dropConn and dropRemote and dropRemote:IsA("RemoteEvent") then
        state.dropConn = dropRemote.OnClientEvent:Connect(function(itemsTbl, unitsTbl)
            local data = loadGameData()
            if type(itemsTbl) == "table" then
                for _, entry in pairs(itemsTbl) do
                    if type(entry) == "table" and entry.item_id then
                        local def = data.Items[entry.item_id]
                        local name = (type(def) == "table" and def.name) or tostring(entry.item_id)
                        local amt = tonumber(entry.amount) or 1
                        table.insert(state.bufferedDrops, string.format("+%d %s", amt, name))
                        if state.chestSession then
                            table.insert(state.chestSession.eventDrops, {
                                name = name,
                                amount = amt,
                                rare = isRareChestReward(entry.item_id, name, type(def) == "table" and def.rarity, type(def) == "table" and def.item_group, false),
                                isUnit = false,
                            })
                        end
                    end
                end
            end
            if type(unitsTbl) == "table" then
                for _, entry in pairs(unitsTbl) do
                    if type(entry) == "table" and entry.unit_id then
                        local def = data.Units[entry.unit_id]
                        local name = (type(def) == "table" and def.name) or tostring(entry.unit_id)
                        table.insert(state.bufferedDrops, "+1 Unit: " .. name)
                        if state.chestSession then
                            table.insert(state.chestSession.eventDrops, {
                                name = name,
                                amount = 1,
                                rare = true,
                                isUnit = true,
                            })
                        end
                    end
                end
            end
        end)
    end

    if not state.finishConn and finRemote and finRemote:IsA("RemoteEvent") then
        state.finishConn = finRemote.OnClientEvent:Connect(function(...)
            local args = { ... }
            local picked = nil
            for _, a in ipairs(args) do
                if type(a) == "table" then
                    if a.victory ~= nil or type(a.stats) == "table" or a.xp_reward ~= nil or a.gem_reward ~= nil then
                        picked = a
                        break
                    elseif not picked then
                        picked = a
                    end
                end
            end
            state.remoteFiredAt = os.clock()
            task.delay(0.45, function()
                dispatchMatchWebhook(picked)
            end)
        end)
    end
end

function AutoWebhook.Start(userCfg)
    AutoWebhook.Stop()
    state.cfg = mergeConfig(userCfg)
    state.running = true
    state.status = "Listening"
    state.lastError = nil
    state.sentThisMatch = false
    state.postDoneThisMatch = false
    state.remoteFiredAt = nil
    state.wasFinished = false
    state.lastWave = 0
    state.gameFinAt = nil
    state.resultsOpenAt = nil
    state.matchStartedAt = os.clock()
    state.startCurrencies = readCurrentCurrencies()
    state.bufferedDrops = {}
    state.peakKills = 0
    state.peakDmg = 0
    state.lastPlacedUnitsText = nil
    state.lastPlacedUnitsTd = 0
    state.lastBaseHp = nil
    syncWebhookEnvFlags()

    attachRemotes()

    state.watchThread = task.spawn(function()
        while state.running do
            attachRemotes()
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
            local wave = tonumber(readValue(workspace, "_wave_num", 0)) or 0
            local now = os.clock()

            if (state.wasFinished and not matchEnded) or (wave <= 1 and (state.lastWave or 0) >= 1 and wave < (state.lastWave or 0)) then
                state.sentThisMatch = false
                state.postDoneThisMatch = false
                state.remoteFiredAt = nil
                state.bufferedDrops = {}
                state.gameFinAt = nil
                state.resultsOpenAt = nil
                state.matchStartedAt = now
                state.startCurrencies = readCurrentCurrencies()
                state.peakKills = 0
                state.peakDmg = 0
                state.lastPlacedUnitsText = nil
                state.lastBaseHp = nil
                state.status = "Listening"
                syncWebhookEnvFlags()
            end
            state.lastWave = wave

            -- Continuously capture live combat stats, placed units, and base HP before match-end cleanup clears them
            if not matchEnded and workspace:FindFirstChild("_LOBBIES") == nil then
                local lk, ldmg = readLiveCombatStats()
                if lk > (state.peakKills or 0) then state.peakKills = lk end
                if ldmg > (state.peakDmg or 0) then state.peakDmg = ldmg end
                local pTxt, pTd = collectPlacedUnitsText()
                if pTxt and (pTd >= (state.lastPlacedUnitsTd or 0) or not state.lastPlacedUnitsText) then
                    state.lastPlacedUnitsText = pTxt
                    state.lastPlacedUnitsTd = pTd
                end
                local bhp = readBaseHealth()
                if bhp ~= nil then state.lastBaseHp = bhp end
            end

            if matchEnded then
                state.wasFinished = true
                if gameFin and not state.gameFinAt then
                    state.gameFinAt = now
                end
                if resultsOpen and not state.resultsOpenAt then
                    state.resultsOpenAt = now
                elseif not resultsOpen then
                    state.resultsOpenAt = nil
                end
                -- Wait ~0.55s after ResultsUI opens (so labels & game_finished remote settle), or 2.8s if only GameFinished flipped
                local remotePending = state.remoteFiredAt and (now - state.remoteFiredAt) < 1.4
                local readyByUI = resultsOpen and state.resultsOpenAt and (now - state.resultsOpenAt) >= 0.55
                local readyByFlag = (not resultsOpen) and state.gameFinAt and (now - state.gameFinAt) >= 2.8
                if not state.sentThisMatch and not remotePending and (readyByUI or readyByFlag) then
                    dispatchMatchWebhook(getResultsUISettings())
                end
            else
                state.wasFinished = false
                state.gameFinAt = nil
                state.resultsOpenAt = nil
            end

            -- Dungeon Chest Watcher: auto-flushes batched chests + detects manual chest opens!
            do
                local activeCfg = state.cfg or DEFAULT_CONFIG
                if activeCfg.Enabled and activeCfg.SendOnDungeonChest ~= false and isValidWebhookUrl(activeCfg.WebhookUrl) then
                    local sess = getSession()
                    local dData = sess and sess.profile_data and sess.profile_data.dungeon_data
                    local curShop = type(dData) == "table" and type(dData.current_shops) == "table" and (dData.current_shops[1] or dData.current_shops["1"]) or nil
                    local inOpenChest = (type(curShop) == "table" and tostring(curShop._t) == "6")
                    if inOpenChest then
                        local res = type(dData._resources) == "table" and dData._resources or {}
                        local gNow = tonumber(res.treasure_gold) or 0
                        local wNow = tonumber(res.treasure) or 0
                        local nextDepth = type(dData.next) == "table" and type(dData.next["1"]) == "table" and tonumber(dData.next["1"]._d) or nil
                        local roomNow = (nextDepth == nil) and 20 or math.max(1, nextDepth - 1)
                        if state.chestWatchRoom ~= roomNow then
                            state.chestWatchRoom = roomNow
                            state.chestWatchGold = gNow
                            state.chestWatchWood = wNow
                            state.chestWatchBefore = snapshotInventoryForChest()
                        else
                            local dg = (state.chestWatchGold or gNow) - gNow
                            local dw = (state.chestWatchWood or wNow) - wNow
                            if (dg > 0 or dw > 0) and (now - (state.chestAutoMarkAt or 0)) > 1.6 then
                                -- Manual chest open detected!
                                if not state.chestSession then
                                    state.chestSession = {
                                        room = roomNow,
                                        goldCount = 0,
                                        woodCount = 0,
                                        before = state.chestWatchBefore or snapshotInventoryForChest(),
                                        eventDrops = {},
                                        startedAt = now,
                                        lastOpenAt = now,
                                    }
                                end
                                state.chestSession.goldCount = (state.chestSession.goldCount or 0) + math.max(0, dg)
                                state.chestSession.woodCount = (state.chestSession.woodCount or 0) + math.max(0, dw)
                                state.chestSession.lastOpenAt = now
                            end
                            state.chestWatchGold = gNow
                            state.chestWatchWood = wNow
                        end
                    else
                        state.chestWatchRoom = nil
                        state.chestWatchGold = nil
                        state.chestWatchWood = nil
                        state.chestWatchBefore = nil
                    end

                    if state.chestSession and ((state.chestSession.goldCount or 0) + (state.chestSession.woodCount or 0)) > 0 then
                        if (not inOpenChest) or (now - (state.chestSession.lastOpenAt or now)) >= 2.6 then
                            AutoWebhook.FlushDungeonChestSession()
                        end
                    end
                end
            end
            task.wait(0.35)
        end
    end)

    return AutoWebhook
end

function AutoWebhook.Stop()
    state.running = false
    state.status = "Idle"
    state.postDoneThisMatch = false
    state.chestSession = nil
    state.chestWatchRoom = nil
    state.chestWatchGold = nil
    state.chestWatchWood = nil
    state.chestWatchBefore = nil
    syncWebhookEnvFlags()
    if state.watchThread then
        pcall(task.cancel, state.watchThread)
        state.watchThread = nil
    end
    if state.finishConn then
        pcall(function() state.finishConn:Disconnect() end)
        state.finishConn = nil
    end
    if state.dropConn then
        pcall(function() state.dropConn:Disconnect() end)
        state.dropConn = nil
    end
end

function AutoWebhook.NotifyDailyQuestsComplete(summaryText)
    local cfg = state.cfg or DEFAULT_CONFIG
    if not cfg.Enabled or cfg.SendOnDailyQuestsComplete == false then return false end
    local url = tostring(cfg.WebhookUrl or ""):match("^%s*(.-)%s*$")
    if url == "" then return false end
    local dayKey = os.date("!%Y-%m-%d")
    if state.lastDqNotifiedDay == dayKey then return false end
    state.lastDqNotifiedDay = dayKey
    local playerName = cfg.HideUsername and "Hidden" or (LocalPlayer and LocalPlayer.Name or "Player")
    local payload = {
        username = "BBP Center · Anime Adventures",
        avatar_url = BBP_LOGO_URL,
        embeds = { {
            title = "✅ Daily Quests Complete!",
            description = tostring(summaryText or "All daily quests have been completed and claimed."),
            color = 2278750,
            fields = {
                { name = "Account", value = playerName, inline = true },
                { name = "Day (UTC)", value = dayKey, inline = true },
            },
            footer = { text = "BBP Center · AA" },
            timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        } },
    }
    if type(ENV) == "table" and ENV._AP_TELEPORTING then return false end
    pcall(function()
        local reqFn = (type(syn) == "table" and syn.request) or request or http_request or (type(http) == "table" and http.request)
        if type(reqFn) == "function" then
            if type(ENV) == "table" then ENV._AP_HTTP_INFLIGHT = (tonumber(ENV._AP_HTTP_INFLIGHT) or 0) + 1 end
            pcall(reqFn, {
                Url = url,
                Method = "POST",
                Headers = { ["Content-Type"] = "application/json" },
                Body = HttpService:JSONEncode(payload),
            })
            if type(ENV) == "table" then ENV._AP_HTTP_INFLIGHT = math.max(0, (tonumber(ENV._AP_HTTP_INFLIGHT) or 1) - 1) end
        end
    end)
    return true
end

if type(ENV) == "table" then
    ENV._AW_ENGINE = AutoWebhook
end

return AutoWebhook

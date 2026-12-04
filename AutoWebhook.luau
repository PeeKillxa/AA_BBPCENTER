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
    bufferedDrops = {},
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

local function collectUnitsSection()
    local data = loadGameData()
    local unitsFolder = workspace:FindFirstChild("_UNITS")
    if unitsFolder and LocalPlayer then
        local grouped = {}
        local order = {}
        for _, u in ipairs(unitsFolder:GetChildren()) do
            local st = u:FindFirstChild("_stats")
            local ownerVal = st and (st:FindFirstChild("player") or st:FindFirstChild("owner"))
            if ownerVal and ownerVal.Value == LocalPlayer and not CollectionService:HasTag(u, "minion_units") then
                local uid = tostring(readValue(st, "id", u.Name))
                local def = data.Units[uid]
                local name = (type(def) == "table" and def.name) or uid
                local upg = tonumber(readValue(st, "upgrade", 0)) or 0
                local maxUpg = (type(def) == "table" and type(def.upgrade) == "table" and #def.upgrade) or 0
                local kills = tonumber(readValue(st, "kills", nil))
                    or tonumber(readValue(st, "takedowns", nil))
                    or tonumber(readValue(st, "total_takedowns", 0))
                    or 0
                local g = grouped[uid]
                if not g then
                    g = { name = name, count = 0, kills = 0, upg = 0, maxUpg = maxUpg }
                    grouped[uid] = g
                    table.insert(order, g)
                end
                g.count += 1
                g.kills += kills
                if upg > g.upg then g.upg = upg end
            end
        end
        if #order > 0 then
            table.sort(order, function(a, b)
                if a.kills ~= b.kills then return a.kills > b.kills end
                return a.count > b.count
            end)
            local lines = {}
            for i, g in ipairs(order) do
                if i <= 10 then
                    table.insert(lines, string.format("[ %d ] %s = %s ⚔️ - [Upg %d/%d]",
                        g.count, g.name, formatCommas(g.kills), g.upg, g.maxUpg))
                end
            end
            return table.concat(lines, "\n")
        end
    end

    -- Lobby / unplaced fallback: show equipped loadout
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
    local st = LocalPlayer and LocalPlayer:FindFirstChild("_stats")
    local kills = tonumber(st and readValue(st, "kills", 0)) or 0
    local dmg = tonumber(st and readValue(st, "damage_dealt", 0)) or 0

    if isTest and type(resultData) ~= "table" then
        local inLobby = workspace:FindFirstChild("_LOBBIES") ~= nil
        local locText = inLobby and "Lobby (Test Webhook Preview)" or tostring((data.Loader and data.Loader.LevelData and data.Loader.LevelData.name) or "In-Match Preview")
        return table.concat({
            "🧪 Webhook Test - 00:00:00 - Wave 0",
            locText,
            string.format("%s kills - %s dmg", formatCommas(kills), formatCommas(dmg)),
        }, "\n"), 0xAFB0FF
    end

    local victory = type(resultData) == "table" and resultData.victory == true
    local icon = victory and "🏆" or "💀"
    local label = victory and "Victory" or "Defeat"
    local color = victory and 0x4CE3AF or 0xFF5F6D

    local stats = type(resultData) == "table" and type(resultData.stats) == "table" and resultData.stats or {}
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
    local unitsText = cfg.ShowUnits and collectUnitsSection() or nil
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
    local okJson, body = pcall(function()
        return HttpService:JSONEncode(payload)
    end)
    if not okJson then
        return false, "JSON encode err: " .. tostring(body)
    end
    local ok, res = pcall(reqFn, {
        Url = url:match("^%s*(.-)%s*$"),
        Method = "POST",
        Headers = { ["Content-Type"] = "application/json" },
        Body = body,
    })
    if not ok then
        return false, tostring(res)
    end
    if res == true then
        return true, "Sent (200)"
    end
    local code = type(res) == "table" and tonumber(res.StatusCode or res.Status) or 0
    if (type(res) == "table" and res.Success == true) or (code >= 200 and code < 300) then
        return true, "Sent (" .. tostring(code > 0 and code or 200) .. ")"
    end
    local errBody = type(res) == "table" and type(res.Body) == "string" and res.Body ~= "" and (": " .. res.Body:sub(1, 120)) or ""
    return false, "HTTP " .. tostring(code) .. errBody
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

function AutoWebhook.SetConfig(userCfg)
    state.cfg = mergeConfig(userCfg)
    return state.cfg
end

local function dispatchMatchWebhook(resultData)
    if not state.running then return end
    local activeCfg = state.cfg or DEFAULT_CONFIG
    if not activeCfg.Enabled then return end
    if not isValidWebhookUrl(activeCfg.WebhookUrl) then
        state.status = "Invalid Webhook URL"
        state.lastError = "Invalid Discord webhook URL"
        return
    end
    if state.sentThisMatch then return end
    if os.clock() - state.lastSentAt < 4 then return end

    if type(resultData) == "table" and resultData.victory ~= true and not activeCfg.SendOnDefeat then
        state.sentThisMatch = true
        state.status = "Skipped Defeat"
        return
    end

    state.sentThisMatch = true
    state.lastSentAt = os.clock()
    local dropsSnap = state.bufferedDrops
    state.bufferedDrops = {}

    -- Snapshot units immediately before AutoReplay clears _UNITS; short delay gives ResultsUI data time to settle
    local gsc = loadGameData().GUIService
    task.spawn(function()
        local okBuild, payload = xpcall(function()
            local dataTbl = type(resultData) == "table" and resultData
                or (gsc and gsc.results_ui and gsc.results_ui.settings)
                or nil
            if type(dataTbl) == "table" and dataTbl.victory ~= true and not activeCfg.SendOnDefeat then
                return "SKIP_DEFEAT"
            end
            return AutoWebhook.BuildPayload(activeCfg, dataTbl, false, dropsSnap)
        end, debug.traceback)
        if not okBuild then
            state.status = "Build err"
            state.lastError = tostring(payload)
            warn("[AutoWebhook]", payload)
            return
        end
        if payload == "SKIP_DEFEAT" then
            state.status = "Skipped Defeat"
            return
        end
        local ok, msg = postPayload(activeCfg.WebhookUrl, payload)
        state.status = msg
        if not ok then
            state.lastError = msg
            warn("[AutoWebhook]", msg)
        end
    end)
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
                        table.insert(state.bufferedDrops, string.format("+%d %s", tonumber(entry.amount) or 1, name))
                    end
                end
            end
            if type(unitsTbl) == "table" then
                for _, entry in pairs(unitsTbl) do
                    if type(entry) == "table" and entry.unit_id then
                        local def = data.Units[entry.unit_id]
                        local name = (type(def) == "table" and def.name) or tostring(entry.unit_id)
                        table.insert(state.bufferedDrops, "+1 Unit: " .. name)
                    end
                end
            end
        end)
    end

    if not state.finishConn and finRemote and finRemote:IsA("RemoteEvent") then
        state.finishConn = finRemote.OnClientEvent:Connect(function(resultData)
            state.remoteFiredAt = os.clock()
            task.delay(0.4, function()
                dispatchMatchWebhook(resultData)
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
    state.remoteFiredAt = nil
    state.wasFinished = false
    state.lastWave = 0
    state.gameFinAt = nil
    state.bufferedDrops = {}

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
                state.remoteFiredAt = nil
                state.bufferedDrops = {}
                state.gameFinAt = nil
                state.status = "Listening"
            end
            state.lastWave = wave

            if matchEnded then
                state.wasFinished = true
                if gameFin and not state.gameFinAt then
                    state.gameFinAt = now
                end
                -- Fallback if server didn't emit game_finished OnClientEvent or UI started late
                local remotePending = state.remoteFiredAt and (now - state.remoteFiredAt) < 1.5
                if not state.sentThisMatch and not remotePending and (resultsOpen or (state.gameFinAt and (now - state.gameFinAt) >= 1.5)) then
                    local gsc = loadGameData().GUIService
                    local fallbackData = gsc and gsc.results_ui and gsc.results_ui.settings or nil
                    dispatchMatchWebhook(fallbackData)
                end
            else
                state.wasFinished = false
                state.gameFinAt = nil
            end
            task.wait(0.45)
        end
    end)

    return AutoWebhook
end

function AutoWebhook.Stop()
    state.running = false
    state.status = "Idle"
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

if type(ENV) == "table" then
    ENV._AW_ENGINE = AutoWebhook
end

return AutoWebhook

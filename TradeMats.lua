local ADDON_NAME = ...

local TradeMats = {}
TradeMats._cacheUsesByReagentId = nil
TradeMats._spellMetaBySpellId = nil
TradeMats._professionKeyByName = nil
TradeMats._warnedMissingDeps = false
TradeMats._mtslLookupsReady = false

local SEPARATOR_LINE = string.rep("-", 40)

local function getMtslLocaleKey()
    local loc = type(GetLocale) == "function" and GetLocale() or "enUS"
    local map = {
        enUS = "English",
        enGB = "English",
        esES = "Spanish",
        esMX = "Mexican",
        deDE = "German",
        frFR = "French",
        ptBR = "Portuguese",
        ruRU = "Russian",
        zhCN = "Chinese",
        zhTW = "Taiwanese",
        koKR = "Korean",
    }
    return map[loc] or "English"
end

local function getProfessionNameByKey(professionKey)
    if type(MTSL_DATA) ~= "table" or type(MTSL_DATA["professions"]) ~= "table" then
        return professionKey
    end

    local entry = MTSL_DATA["professions"][professionKey]
    if type(entry) ~= "table" or type(entry.name) ~= "table" then
        return professionKey
    end

    local localeKey = getMtslLocaleKey()
    return entry.name[localeKey] or entry.name["English"] or professionKey
end

local function getBlizzardColor(name, fallbackR, fallbackG, fallbackB)
    local c = _G and _G[name]
    if type(c) == "table" and type(c.r) == "number" and type(c.g) == "number" and type(c.b) == "number" then
        return c.r, c.g, c.b
    end
    return fallbackR, fallbackG, fallbackB
end

local function getProfessionSkillDeltas(professionKey)
    -- Δ1: amarillo→verde, Δ2: verde→gris (aprox Classic Era)
    local map = {
        tailoring = { 15, 35 },
        blacksmithing = { 15, 35 },
        leatherworking = { 15, 35 },
        alchemy = { 10, 30 },
        enchanting = { 10, 25 },
        engineering = { 15, 30 },
        cooking = { 10, 20 },
        firstaid = { 10, 20 },

        Tailoring = { 15, 35 },
        Blacksmithing = { 15, 35 },
        Leatherworking = { 15, 35 },
        Alchemy = { 10, 30 },
        Enchanting = { 10, 25 },
        Engineering = { 15, 30 },
        Cooking = { 10, 20 },
        ["First Aid"] = { 10, 20 },
    }

    local deltas = professionKey and map[professionKey]
    if deltas then
        return deltas[1], deltas[2]
    end

    -- Default razonable para profesiones no listadas.
    return 15, 35
end

local function getRecipeLevelColor(professionKey, playerSkill, recipeSkill)
    playerSkill = tonumber(playerSkill) or 0
    recipeSkill = tonumber(recipeSkill) or 0

    if playerSkill < 1 then
        return getBlizzardColor("GRAY_FONT_COLOR", 0.6, 0.6, 0.6)
    end

    local d1, d2 = getProfessionSkillDeltas(professionKey)

    -- Reglas tipo Blizzard:
    -- rojo: S < R
    -- naranja: S == R
    -- amarillo: R < S <= R + Δ1
    -- verde: R + Δ1 < S <= R + Δ2
    -- gris: S > R + Δ2
    if playerSkill < recipeSkill then
        return getBlizzardColor("RED_FONT_COLOR", 1, 0.1, 0.1)
    end
    if playerSkill == recipeSkill then
        return getBlizzardColor("ORANGE_FONT_COLOR", 1, 0.5, 0)
    end
    if playerSkill <= recipeSkill + d1 then
        return getBlizzardColor("YELLOW_FONT_COLOR", 1, 0.82, 0)
    end
    if playerSkill <= recipeSkill + d2 then
        return getBlizzardColor("GREEN_FONT_COLOR", 0.1, 1, 0.1)
    end
    return getBlizzardColor("GRAY_FONT_COLOR", 0.6, 0.6, 0.6)
end

local function getDefaultEnabledProfessions()
    local enabled = {}

    if type(MTSL_DATA) == "table" and type(MTSL_DATA["professions"]) == "table" then
        for professionKey in pairs(MTSL_DATA["professions"]) do
            enabled[professionKey] = true
        end
    end
    return enabled
end

local function ensureDB()
    if type(TradeMatsDB) ~= "table" then
        TradeMatsDB = {}
    end
    if type(TradeMatsDB.enabledProfessions) ~= "table" then
        TradeMatsDB.enabledProfessions = getDefaultEnabledProfessions()
    else
        -- Migration: older versions used lowercase keys (e.g. "alchemy"); MTSL uses title case (e.g. "Alchemy").
        local legacyMap = {
            alchemy = "Alchemy",
            blacksmithing = "Blacksmithing",
            cooking = "Cooking",
            enchanting = "Enchanting",
            engineering = "Engineering",
            firstaid = "First Aid",
            leatherworking = "Leatherworking",
            mining = "Mining",
            poisons = "Poisons",
            tailoring = "Tailoring",
        }
        for oldKey, newKey in pairs(legacyMap) do
            if TradeMatsDB.enabledProfessions[oldKey] ~= nil and TradeMatsDB.enabledProfessions[newKey] == nil then
                TradeMatsDB.enabledProfessions[newKey] = TradeMatsDB.enabledProfessions[oldKey]
            end
            TradeMatsDB.enabledProfessions[oldKey] = nil
        end
    end
    if type(TradeMatsDB.minimap) ~= "table" then
        TradeMatsDB.minimap = { angle = 225 }
    elseif type(TradeMatsDB.minimap.angle) ~= "number" then
        TradeMatsDB.minimap.angle = 225
    end
end

local function depsAvailable()
    local hasReagents = type(TradeMats_Reagents) == "table" or type(ReagentRecipeClassic_Reagents) == "table"
    local hasMtsl = type(MTSL_DATA) == "table" and type(MTSL_DATA["skills"]) == "table"
    return hasReagents, hasMtsl
end

local function warnMissingDepsOnce()
    if TradeMats._warnedMissingDeps then
        return
    end
    TradeMats._warnedMissingDeps = true

    local hasRrc, hasMtsl = depsAvailable()
    if not hasRrc or not hasMtsl then
        local missing = {}
        if not hasRrc then
            missing[#missing + 1] = "TradeMats reagent data (data/Reagent/data.lua)"
        end
        if not hasMtsl then
            missing[#missing + 1] = "TradeMats data (data/TradeMatsData.xml)"
        end
        if #missing > 0 then
            print("TradeMats: faltan dependencias: " .. table.concat(missing, ", "))
        end
    end
end

local function ensureMtslLookups()
    -- If we already built from real MTSL data, keep it.
    if TradeMats._mtslLookupsReady and TradeMats._spellMetaBySpellId ~= nil and TradeMats._professionKeyByName ~= nil then
        return
    end

    -- Only build lookups when MTSL has its data loaded.
    if type(MTSL_DATA) ~= "table" or type(MTSL_DATA["skills"]) ~= "table" then
        TradeMats._mtslLookupsReady = false
        TradeMats._spellMetaBySpellId = TradeMats._spellMetaBySpellId or {}
        TradeMats._professionKeyByName = TradeMats._professionKeyByName or {}
        return
    end

    TradeMats._mtslLookupsReady = true
    TradeMats._spellMetaBySpellId = {}
    TradeMats._professionKeyByName = {}

    local professions = type(MTSL_DATA["professions"]) == "table" and MTSL_DATA["professions"] or {}
    for professionKey, profEntry in pairs(professions) do
        if type(profEntry) == "table" and type(profEntry.name) == "table" then
            for _, localizedName in pairs(profEntry.name) do
                if type(localizedName) == "string" and localizedName ~= "" then
                    TradeMats._professionKeyByName[localizedName] = professionKey
                end
            end
        end
    end

    for professionKey, skills in pairs(MTSL_DATA["skills"]) do
        if type(skills) == "table" then
            for i = 1, #skills do
                local s = skills[i]
                if type(s) == "table" and type(s.id) == "number" then
                    local spellId = s.id
                    local minSkill = tonumber(s.min_skill) or 0
                    if TradeMats._spellMetaBySpellId[spellId] == nil then
                        TradeMats._spellMetaBySpellId[spellId] = {
                            professionKey = professionKey,
                            professionName = getProfessionNameByKey(professionKey),
                            min_skill = minSkill,
                        }
                    end
                end
            end
        end
    end
end

local function getItemIdFromLink(itemLink)
    if not itemLink then
        return nil
    end

    if type(GetItemInfoInstant) == "function" then
        local itemId = GetItemInfoInstant(itemLink)
        if type(itemId) == "number" then
            return itemId
        end
    end

    local id = itemLink:match("item:(%d+)")
    if id then
        return tonumber(id)
    end
    return nil
end

local function buildUsesForReagentId(reagentItemId)
    ensureMtslLookups()

    local reagents = TradeMats_Reagents
    if type(reagents) ~= "table" then
        reagents = ReagentRecipeClassic_Reagents
    end

    if type(reagents) ~= "table" then
        return {}
    end

    local spells = reagents[reagentItemId]
    if type(spells) ~= "table" then
        return {}
    end

    local uses = {}
    for spellId in pairs(spells) do
        local spellNum = tonumber(spellId)
        if spellNum then
            local recipeName = (type(GetSpellInfo) == "function" and GetSpellInfo(spellNum)) or nil
            if type(recipeName) ~= "string" or recipeName == "" then
                recipeName = tostring(spellNum)
            end

            local meta = TradeMats._spellMetaBySpellId and TradeMats._spellMetaBySpellId[spellNum] or nil
            local professionKey = meta and meta.professionKey or nil
            local professionName = meta and meta.professionName or "(Unknown)"
            local minSkill = meta and meta.min_skill or 0

            uses[#uses + 1] = {
                professionKey = professionKey,
                profession = professionName,
                recipe = recipeName,
                skill = minSkill,
            }
        end
    end

    table.sort(uses, function(a, b)
        if a.profession ~= b.profession then
            return a.profession < b.profession
        end
        if a.skill ~= b.skill then
            return a.skill < b.skill
        end
        return a.recipe < b.recipe
    end)

    return uses
end

local function isTradeGoods(itemLink)
    if not itemLink then
        return false
    end

    local itemType = select(6, GetItemInfo(itemLink))
    local classID = select(12, GetItemInfo(itemLink))

    -- Preferred: numeric classID checks.
    if classID ~= nil then
        if type(LE_ITEM_CLASS_TRADEGOODS) == "number" then
            return classID == LE_ITEM_CLASS_TRADEGOODS
        end
        if Enum and Enum.ItemClass and Enum.ItemClass.Tradegoods ~= nil then
            return classID == Enum.ItemClass.Tradegoods
        end
        -- Many builds use 7 for Trade Goods.
        return classID == 7
    end

    -- Fallback: localized string comparison.
    return itemType == "Trade Goods"
end

local function ensureIndex()
    if TradeMats._cacheUsesByReagentId == nil then
        TradeMats._cacheUsesByReagentId = {}
    end
    ensureMtslLookups()
end

local function getPlayerSkillByProfessionKey()
    local result = {}
    ensureMtslLookups()
    local reverse = TradeMats._professionKeyByName
    if type(reverse) ~= "table" then
        return result
    end

    -- Prefer scanning skill lines because it covers secondary skills like First Aid reliably.
    if type(GetNumSkillLines) == "function" and type(GetSkillLineInfo) == "function" then
        local numLines = GetNumSkillLines()
        if type(numLines) == "number" then
            for i = 1, numLines do
                local skillName, isHeader, _, skillRank = GetSkillLineInfo(i)
                if (not isHeader) and type(skillName) == "string" and type(skillRank) == "number" then
                    local professionKey = reverse[skillName]
                    if professionKey ~= nil then
                        result[professionKey] = skillRank
                    end
                end
            end
        end
    end

    -- As a fallback, also try the professions API (some clients expose this more reliably for primaries).
    if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
        local p1, p2, p3, p4, p5 = GetProfessions()
        local profs = { p1, p2, p3, p4, p5 }
        for i = 1, #profs do
            local profIndex = profs[i]
            if type(profIndex) == "number" then
                local name, _, rank = GetProfessionInfo(profIndex)
                if type(name) == "string" and type(rank) == "number" then
                    local professionKey = reverse[name]
                    if professionKey ~= nil and result[professionKey] == nil then
                        result[professionKey] = rank
                    end
                end
            end
        end
    end

    return result
end

local function addTradeMatsToTooltip(tooltip)
    if not tooltip or type(tooltip.GetItem) ~= "function" then
        return
    end

    local name, link = tooltip:GetItem()
    if not link or not name then
        return
    end

    if tooltip.__trademats_lastLink == link then
        return
    end

    if not isTradeGoods(link) then
        tooltip.__trademats_lastLink = nil
        return
    end

    ensureIndex()
    ensureDB()

    local hasRrc, hasMtsl = depsAvailable()
    if not hasRrc then
        warnMissingDepsOnce()
        tooltip.__trademats_lastLink = nil
        return
    end

    if not hasMtsl then
        warnMissingDepsOnce()
    end

    local reagentItemId = getItemIdFromLink(link)
    if type(reagentItemId) ~= "number" then
        tooltip.__trademats_lastLink = nil
        return
    end

    local cache = TradeMats._cacheUsesByReagentId and TradeMats._cacheUsesByReagentId[reagentItemId]
    local uses
    local enriched
    if type(cache) == "table" and cache.uses ~= nil then
        uses = cache.uses
        enriched = cache.enriched and true or false
    else
        -- Backwards/old cache format: direct uses table.
        uses = cache
        enriched = false
    end

    -- Build if missing; rebuild if we previously built without MTSL but now have it.
    if uses == nil or (hasMtsl and not enriched) then
        uses = buildUsesForReagentId(reagentItemId)
        TradeMats._cacheUsesByReagentId[reagentItemId] = { uses = uses, enriched = hasMtsl }
    end
    if type(uses) ~= "table" or #uses == 0 then
        tooltip.__trademats_lastLink = nil
        return
    end

    local filtered = {}
    local enabledProfessions = TradeMatsDB and TradeMatsDB.enabledProfessions
    if type(enabledProfessions) == "table" then
        for i = 1, #uses do
            local u = uses[i]
            if u.professionKey == nil or enabledProfessions[u.professionKey] ~= false then
                filtered[#filtered + 1] = u
            end
        end
    else
        filtered = uses
    end

    if #filtered == 0 then
        tooltip.__trademats_lastLink = nil
        return
    end

    tooltip.__trademats_lastLink = link

    tooltip:AddLine(" ")
    tooltip:AddLine(SEPARATOR_LINE, 0.6, 0.6, 0.6)
    tooltip:AddLine("-- TradeMats --")

    local currentProfession = nil
    local currentProfessionKey = nil
    local playerSkills = getPlayerSkillByProfessionKey()
    local currentProfessionIsGrey = false
    local currentProfessionSkill = 0

    for i = 1, #filtered do
        local u = filtered[i]
        if u.profession ~= currentProfession then
            currentProfession = u.profession
            currentProfessionKey = u.professionKey

            local playerSkill = 0
            if currentProfessionKey ~= nil and type(playerSkills[currentProfessionKey]) == "number" then
                playerSkill = playerSkills[currentProfessionKey]
            end

            currentProfessionSkill = tonumber(playerSkill) or 0
            currentProfessionIsGrey = currentProfessionSkill < 1

            local headerText = string.format("%s (%d)", currentProfession, currentProfessionSkill)
            if currentProfessionIsGrey then
                tooltip:AddLine(headerText, 0.6, 0.6, 0.6)
            else
                tooltip:AddLine(headerText)
            end
        end

        local leftR, leftG, leftB = 1, 1, 1
        if currentProfessionIsGrey then
            leftR, leftG, leftB = 0.6, 0.6, 0.6
        end

        local rightR, rightG, rightB
        if currentProfessionIsGrey then
            rightR, rightG, rightB = 0.6, 0.6, 0.6
        else
            rightR, rightG, rightB = getRecipeLevelColor(currentProfessionKey, currentProfessionSkill, u.skill)
        end

        tooltip:AddDoubleLine("  " .. u.recipe, tostring(u.skill), leftR, leftG, leftB, rightR, rightG, rightB)
    end

    tooltip:AddLine(SEPARATOR_LINE, 0.6, 0.6, 0.6)
end

local function createOptionsFrame()
    if TradeMatsOptionsFrame then
        return TradeMatsOptionsFrame
    end

    local frame = CreateFrame("Frame", "TradeMatsOptionsFrame", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(320, 420)
    frame:SetPoint("CENTER")
    frame:Hide()

    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.title:SetPoint("TOPLEFT", 16, -12)
    frame.title:SetText("TradeMats - Opciones")

    frame.subtitle = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    frame.subtitle:SetPoint("TOPLEFT", 16, -32)
    frame.subtitle:SetText("Profesiones a mostrar en el tooltip")

    local professionOrder = {}
    local professions = (type(MTSL_DATA) == "table" and type(MTSL_DATA["professions"]) == "table" and MTSL_DATA["professions"]) or {}
    for professionKey in pairs(professions) do
        professionOrder[#professionOrder + 1] = professionKey
    end
    table.sort(professionOrder, function(a, b)
        return (getProfessionNameByKey(a) or a) < (getProfessionNameByKey(b) or b)
    end)

    local startY = -60
    local gapY = 24
    frame.checks = {}

    for i = 1, #professionOrder do
        local professionKey = professionOrder[i]
        local professionName = getProfessionNameByKey(professionKey) or professionKey

        local check = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
        check:SetPoint("TOPLEFT", 16, startY - (i - 1) * gapY)
        check.text:SetText(professionName)
        check:SetScript("OnClick", function(self)
            ensureDB()
            TradeMatsDB.enabledProfessions[professionKey] = self:GetChecked() and true or false
        end)
        frame.checks[#frame.checks + 1] = { key = professionKey, button = check }
    end

    frame:SetScript("OnShow", function(self)
        ensureDB()
        for i = 1, #self.checks do
            local entry = self.checks[i]
            local enabled = TradeMatsDB.enabledProfessions[entry.key] ~= false
            entry.button:SetChecked(enabled)
        end
    end)

    return frame
end

local function openOptions()
    ensureDB()

    local frame = createOptionsFrame()
    frame:Show()
    frame:Raise()
end

local function updateMinimapButtonPosition(button)
    if not button or not Minimap then
        return
    end
    ensureDB()

    local angle = tonumber(TradeMatsDB.minimap.angle) or 225
    local radius = 78
    local rad = math.rad(angle)
    local x = math.cos(rad) * radius
    local y = math.sin(rad) * radius
    button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function createMinimapButton()
    if TradeMatsMinimapButton then
        updateMinimapButtonPosition(TradeMatsMinimapButton)
        return TradeMatsMinimapButton
    end

    if not Minimap then
        return nil
    end

    local button = CreateFrame("Button", "TradeMatsMinimapButton", Minimap)
    button:SetSize(32, 32)
    button:SetFrameStrata("MEDIUM")
    button:RegisterForClicks("RightButtonUp")

    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(24, 24)
    bg:SetPoint("CENTER", 0, 0)

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_10")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER", 0, 1)
    button.icon = icon

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(56, 56)
    border:SetPoint("CENTER", 12, -12)

    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            openOptions()
        end
    end)

    button:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("TradeMats")
        GameTooltip:AddLine("Click derecho: Opciones", 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    updateMinimapButtonPosition(button)
    return button
end

local function hookTooltips()
    if GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipSetItem", addTradeMatsToTooltip)
        GameTooltip:HookScript("OnTooltipCleared", function(self)
            self.__trademats_lastLink = nil
        end)
    end

    if ItemRefTooltip and ItemRefTooltip.HookScript then
        ItemRefTooltip:HookScript("OnTooltipSetItem", addTradeMatsToTooltip)
        ItemRefTooltip:HookScript("OnTooltipCleared", function(self)
            self.__trademats_lastLink = nil
        end)
    end
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(_, _, addonName)
    if addonName ~= ADDON_NAME then
        return
    end

    ensureDB()
    warnMissingDepsOnce()
    hookTooltips()
    createMinimapButton()

    SLASH_TRADEMATS1 = "/tm"
    SlashCmdList["TRADEMATS"] = function(msg)
        msg = (msg and msg:lower()) or ""
        msg = msg:gsub("^%s+", ""):gsub("%s+$", "")

        if msg == "options" or msg == "opciones" or msg == "opt" then
            openOptions()
            return
        end
    end
end)

local ADDON_NAME = ...

local TradeMats = {}
TradeMats._indexByReagentName = nil

local SEPARATOR_LINE = string.rep("-", 40)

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
    if type(ReagentData) == "table" and type(ReagentData["professions"]) == "table" then
        for professionKey in pairs(ReagentData["professions"]) do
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
    end
    if type(TradeMatsDB.minimap) ~= "table" then
        TradeMatsDB.minimap = { angle = 225 }
    elseif type(TradeMatsDB.minimap.angle) ~= "number" then
        TradeMatsDB.minimap.angle = 225
    end
end

local function safeCall(fn)
    if type(fn) == "function" then
        local ok, err = pcall(fn)
        if not ok then
            -- Swallow errors: ReagentData is 3rd-party embedded data; we don't want to break loading.
        end
    end
end

local function ensureReagentDataCraftedLoaded()
    if type(ReagentData) ~= "table" then
        return false
    end

    -- Populate ReagentData['crafted'][profession] tables.
    safeCall(ReagentData_LoadAlchemy)
    safeCall(ReagentData_LoadBlacksmithing)
    safeCall(ReagentData_LoadCooking)
    safeCall(ReagentData_LoadEnchanting)
    safeCall(ReagentData_LoadEngineering)
    safeCall(ReagentData_LoadFirstAid)
    safeCall(ReagentData_LoadLeatherworking)
    safeCall(ReagentData_LoadMining)
    safeCall(ReagentData_LoadPoisons)
    safeCall(ReagentData_LoadTailoring)

    -- Quest items aren't tradeskills, but some projects expect it loaded.
    safeCall(ReagentData_LoadQuestItems)

    return true
end

local function buildIndexByReagentName()
    if not ensureReagentDataCraftedLoaded() then
        return {}
    end

    local crafted = ReagentData and ReagentData["crafted"]
    if type(crafted) ~= "table" then
        return {}
    end

    local professions = (ReagentData and ReagentData["professions"]) or {}
    local index = {}

    for professionKey, recipes in pairs(crafted) do
        if type(recipes) == "table" then
            local professionName = professions[professionKey] or professionKey

            for recipeName, recipeData in pairs(recipes) do
                if type(recipeData) == "table" and type(recipeData.reagents) == "table" then
                    local skill = tonumber(recipeData.skill) or 0

                    for reagentName in pairs(recipeData.reagents) do
                        if type(reagentName) == "string" and reagentName ~= "" then
                            if index[reagentName] == nil then
                                index[reagentName] = {}
                            end

                            index[reagentName][#index[reagentName] + 1] = {
                                professionKey = professionKey,
                                profession = professionName,
                                recipe = recipeName,
                                skill = skill,
                            }
                        end
                    end
                end
            end
        end
    end

    for _, uses in pairs(index) do
        table.sort(uses, function(a, b)
            if a.profession ~= b.profession then
                return a.profession < b.profession
            end
            if a.skill ~= b.skill then
                return a.skill < b.skill
            end
            return a.recipe < b.recipe
        end)
    end

    return index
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
    if TradeMats._indexByReagentName == nil then
        TradeMats._indexByReagentName = buildIndexByReagentName()
    end
end

local function getPlayerSkillByProfessionKey()
    local result = {}
    if type(ReagentData) ~= "table" or type(ReagentData['reverseprofessions']) ~= "table" then
        return result
    end

    -- Prefer scanning skill lines because it covers secondary skills like First Aid reliably.
    if type(GetNumSkillLines) == "function" and type(GetSkillLineInfo) == "function" then
        local numLines = GetNumSkillLines()
        if type(numLines) == "number" then
            for i = 1, numLines do
                local skillName, isHeader, _, skillRank = GetSkillLineInfo(i)
                if (not isHeader) and type(skillName) == "string" and type(skillRank) == "number" then
                    local professionKey = ReagentData['reverseprofessions'][skillName]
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
                    local professionKey = ReagentData['reverseprofessions'][name]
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

    local uses = TradeMats._indexByReagentName and TradeMats._indexByReagentName[name]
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
    local professions = (type(ReagentData) == "table" and ReagentData["professions"]) or {}
    for professionKey in pairs(professions) do
        professionOrder[#professionOrder + 1] = professionKey
    end
    table.sort(professionOrder, function(a, b)
        return (professions[a] or a) < (professions[b] or b)
    end)

    local startY = -60
    local gapY = 24
    frame.checks = {}

    for i = 1, #professionOrder do
        local professionKey = professionOrder[i]
        local professionName = professions[professionKey] or professionKey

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
    if type(ReagentData) ~= "table" then
        return
    end
    ensureReagentDataCraftedLoaded()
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

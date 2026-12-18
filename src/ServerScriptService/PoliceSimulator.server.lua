-- Metro Police: City Patrol
-- Server-owned economy, mission validation, player profiles and purchase receipts.

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Monetization = require(ReplicatedStorage:WaitForChild("MonetizationConfig"))
local DATASTORE_NAME = "MetroPolice_PlayerData_v1"
local store = DataStoreService:GetDataStore(DATASTORE_NAME)

local map = workspace:WaitForChild("PoliceCity", 30)
local spawnLocation = workspace:WaitForChild("PoliceStationSpawn", 30)
if not map then error("PoliceCity map is missing from Workspace") end
if not spawnLocation then error("PoliceStationSpawn is missing from Workspace") end

local ROUTE = {
    {partName = "Checkpoint11", label = "North Bridge", reward = 60, xp = 25},
    {partName = "Checkpoint12", label = "Central Boulevard", reward = 60, xp = 25},
    {partName = "Checkpoint13", label = "South District", reward = 60, xp = 25},
}

local RANKS = {
    {name = "Cadet", xp = 0},
    {name = "Officer", xp = 150},
    {name = "Senior Officer", xp = 400},
    {name = "Sergeant", xp = 850},
    {name = "Lieutenant", xp = 1500},
    {name = "Captain", xp = 2600},
    {name = "Chief", xp = 4200},
}

local PRODUCTS = {}
if type(Monetization.DeveloperProducts) == "table" then
    local cash2500 = tonumber(Monetization.DeveloperProducts.Cash2500) or 0
    local cash10000 = tonumber(Monetization.DeveloperProducts.Cash10000) or 0
    if cash2500 > 0 then PRODUCTS[cash2500] = {cash = 2500} end
    if cash10000 > 0 then PRODUCTS[cash10000] = {cash = 10000} end
end

local sessions = {}
local dataLoaded = {}
local saving = {}
local dailyClaimAt = {}
local promptCooldowns = {}
local supportCooldowns = {}
local vipPassId = type(Monetization.GamePasses) == "table" and tonumber(Monetization.GamePasses.VIP) or 0

local function defaultProfile()
    return {
        Cash = 500,
        XP = 0,
        Patrols = 0,
        RadioUpgrade = false,
        LastDailyClaim = 0,
        ProcessedReceipts = {},
        SchemaVersion = 2,
    }
end

local function normalizeProfile(raw)
    local profile = defaultProfile()
    if type(raw) ~= "table" then return profile end

    if type(raw.Cash) == "number" and raw.Cash == raw.Cash then
        profile.Cash = math.clamp(math.floor(raw.Cash), 0, 1000000000)
    end
    if type(raw.XP) == "number" and raw.XP == raw.XP then
        profile.XP = math.clamp(math.floor(raw.XP), 0, 1000000000)
    end
    if type(raw.Patrols) == "number" and raw.Patrols == raw.Patrols then
        profile.Patrols = math.clamp(math.floor(raw.Patrols), 0, 1000000000)
    end
    if type(raw.LastDailyClaim) == "number" and raw.LastDailyClaim == raw.LastDailyClaim then
        profile.LastDailyClaim = math.max(0, math.floor(raw.LastDailyClaim))
    elseif type(raw.DailyClaimAt) == "number" then
        profile.LastDailyClaim = math.max(0, math.floor(raw.DailyClaimAt))
    end

    profile.RadioUpgrade = raw.RadioUpgrade == true
    profile.ProcessedReceipts = type(raw.ProcessedReceipts) == "table" and raw.ProcessedReceipts or {}
    profile.SchemaVersion = 2
    return profile
end

local function retryDataStore(callback, attempts)
    local lastError
    for attempt = 1, (attempts or 4) do
        local ok, result = pcall(callback)
        if ok then
            return true, result
        end
        lastError = result
        if attempt < (attempts or 4) then
            task.wait(math.min(2 ^ (attempt - 1), 8) + math.random() * 0.35)
        end
    end
    return false, lastError
end

local function waitForDataLock(player, timeout)
    local deadline = os.clock() + (timeout or 20)
    while saving[player] and os.clock() < deadline do
        task.wait(0.1)
    end
    return not saving[player]
end

local function getStats(player)
    local stats = player:FindFirstChild("leaderstats")
    if not stats then return nil end
    return {
        Cash = stats:FindFirstChild("Cash"),
        XP = stats:FindFirstChild("XP"),
        Patrols = stats:FindFirstChild("Patrols"),
        Rank = stats:FindFirstChild("Rank"),
    }
end

local function updateRank(player)
    local stats = getStats(player)
    if not stats or not stats.XP or not stats.Rank then return end
    local rankName = RANKS[1].name
    for _, rank in ipairs(RANKS) do
        if stats.XP.Value >= rank.xp then rankName = rank.name end
    end
    stats.Rank.Value = rankName
    player:SetAttribute("Rank", rankName)
end

local function applyProfile(player, profile)
    local stats = getStats(player)
    if not stats then return end
    if stats.Cash then stats.Cash.Value = profile.Cash end
    if stats.XP then stats.XP.Value = profile.XP end
    if stats.Patrols then stats.Patrols.Value = profile.Patrols end
    player:SetAttribute("HasRadioUpgrade", profile.RadioUpgrade == true)
    dailyClaimAt[player] = profile.LastDailyClaim or 0
    updateRank(player)
end

local function notify(player, message)
    if not player or not player.Parent then return end
    local token = (player:GetAttribute("NoticeToken") or 0) + 1
    player:SetAttribute("NoticeToken", token)
    player:SetAttribute("Notice", tostring(message))
    task.delay(4.5, function()
        if player.Parent and player:GetAttribute("NoticeToken") == token then
            player:SetAttribute("Notice", "")
        end
    end)
end

local function addReward(player, cash, xp)
    local stats = getStats(player)
    if not stats or not stats.Cash or not stats.XP then return end

    local multiplier = player:GetAttribute("HasVIP") == true and 1.2 or 1
    local awardedCash = math.floor(cash * multiplier)
    stats.Cash.Value = math.clamp(stats.Cash.Value + awardedCash, 0, 1000000000)
    stats.XP.Value = math.clamp(stats.XP.Value + math.floor(xp), 0, 1000000000)
    updateRank(player)
    return awardedCash
end

local function getRoot(player)
    local character = player.Character
    if not character then return nil end
    return character:FindFirstChild("HumanoidRootPart")
end

local function canUsePrompt(player, part, promptName)
    if not player or not player.Parent or not part or not part.Parent then
        return false
    end
    if player:GetAttribute("ProfileReady") ~= true then
        notify(player, "Your profile is still loading. Please try again in a moment.")
        return false
    end

    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = getRoot(player)
    if not root or not humanoid or humanoid.Health <= 0 then return false end

    -- Never trust client prompt activation or client-reported distance.
    if (root.Position - part.Position).Magnitude > 18 then return false end

    local now = os.clock()
    local key = tostring(player.UserId) .. ":" .. promptName
    local lastUse = promptCooldowns[key] or 0
    if now - lastUse < 1.2 then return false end
    promptCooldowns[key] = now
    return true
end

local function addPromptBillboard(part, titleText, color)
    if not part then return end
    local billboard = Instance.new("BillboardGui")
    billboard.Name = "WorldLabel"
    billboard.Size = UDim2.fromOffset(190, 42)
    billboard.StudsOffset = Vector3.new(0, 4, 0)
    billboard.AlwaysOnTop = true
    billboard.MaxDistance = 180
    billboard.Parent = part

    local label = Instance.new("TextLabel")
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundColor3 = Color3.fromRGB(10, 24, 40)
    label.BackgroundTransparency = 0.15
    label.BorderSizePixel = 0
    label.Text = titleText
    label.TextColor3 = color or Color3.fromRGB(245, 250, 255)
    label.TextScaled = true
    label.Font = Enum.Font.GothamBold
    label.Parent = billboard

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 8)
    corner.Parent = label
end

local function findMapPart(name)
    local found = map:FindFirstChild(name, true)
    if found and found:IsA("BasePart") then return found end
    warn("Missing map interaction part: " .. name)
    return nil
end

local function makePrompt(part, actionText, objectText, callback, holdDuration, labelText)
    if not part then return end
    local prompt = Instance.new("ProximityPrompt")
    prompt.ActionText = actionText
    prompt.ObjectText = objectText
    prompt.HoldDuration = holdDuration or 0.7
    prompt.MaxActivationDistance = 12
    prompt.RequiresLineOfSight = false
    prompt.KeyboardKeyCode = Enum.KeyCode.E
    prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
    prompt.ClickablePrompt = true
    prompt.Parent = part

    if labelText then addPromptBillboard(part, labelText) end

    prompt.Triggered:Connect(function(player)
        if canUsePrompt(player, part, part.Name) then
            callback(player)
        end
    end)
end

local function savePlayer(player, waitForLock)
    if not dataLoaded[player] then return false end
    if saving[player] then
        if not waitForLock or not waitForDataLock(player, 22) then return false end
    end

    local stats = getStats(player)
    if not stats or not stats.Cash or not stats.XP or not stats.Patrols then return false end

    saving[player] = true
    local payload = {
        Cash = math.clamp(stats.Cash.Value, 0, 1000000000),
        XP = math.clamp(stats.XP.Value, 0, 1000000000),
        Patrols = math.clamp(stats.Patrols.Value, 0, 1000000000),
        RadioUpgrade = player:GetAttribute("HasRadioUpgrade") == true,
        LastDailyClaim = dailyClaimAt[player] or 0,
    }

    local success, result = retryDataStore(function()
        return store:UpdateAsync("Player_" .. player.UserId, function(oldData)
            local merged = normalizeProfile(oldData)
            merged.Cash = payload.Cash
            merged.XP = payload.XP
            merged.Patrols = payload.Patrols
            merged.RadioUpgrade = payload.RadioUpgrade
            merged.LastDailyClaim = payload.LastDailyClaim
            return merged
        end)
    end, 4)
    saving[player] = nil

    if success then
        player:SetAttribute("SaveStatus", "CLOUD")
        return true
    end

    warn("Save failed for " .. player.UserId .. ": " .. tostring(result))
    player:SetAttribute("SaveStatus", "SESSION")
    return false
end

local function createLeaderstats(player)
    local folder = Instance.new("Folder")
    folder.Name = "leaderstats"
    folder.Parent = player

    local cash = Instance.new("IntValue")
    cash.Name = "Cash"
    cash.Value = 500
    cash.Parent = folder

    local xp = Instance.new("IntValue")
    xp.Name = "XP"
    xp.Value = 0
    xp.Parent = folder

    local patrols = Instance.new("IntValue")
    patrols.Name = "Patrols"
    patrols.Value = 0
    patrols.Parent = folder

    local rank = Instance.new("StringValue")
    rank.Name = "Rank"
    rank.Value = "Cadet"
    rank.Parent = folder
end

local function applyPasses(player)
    player:SetAttribute("HasVIP", false)
    if vipPassId <= 0 then return end

    local ok, owns = pcall(function()
        return MarketplaceService:UserOwnsGamePassAsync(player.UserId, vipPassId)
    end)
    if ok then
        player:SetAttribute("HasVIP", owns == true)
    else
        warn("VIP pass ownership check failed for " .. player.UserId)
    end
end

local function loadPlayer(player)
    player:SetAttribute("ProfileReady", false)
    player:SetAttribute("SaveStatus", "LOADING")
    player:SetAttribute("OnDuty", false)
    player:SetAttribute("Objective", "Report to the Dispatch Desk to begin your first patrol.")
    player:SetAttribute("Notice", "Welcome to Metro Police. Report for duty at the station.")
    player:SetAttribute("HasRadioUpgrade", false)
    player.RespawnLocation = spawnLocation
    createLeaderstats(player)

    local success, savedData = retryDataStore(function()
        return store:GetAsync("Player_" .. player.UserId)
    end, 4)

    if success then
        local profile = normalizeProfile(savedData)
        dataLoaded[player] = true
        applyProfile(player, profile)
        player:SetAttribute("SaveStatus", "CLOUD")
    else
        -- Allow a session-only fallback, but never overwrite cloud data after a failed load.
        dataLoaded[player] = false
        dailyClaimAt[player] = 0
        player:SetAttribute("SaveStatus", "SESSION")
        warn("Profile load failed for " .. player.UserId .. ": " .. tostring(savedData))
        notify(player, "Cloud save is unavailable. This session will not save progress.")
    end

    player:SetAttribute("ProfileReady", true)
    task.spawn(applyPasses, player)
end

local function startOrEndShift(player)
    local state = sessions[player]
    if not state then return end

    if player:GetAttribute("OnDuty") then
        player:SetAttribute("OnDuty", false)
        state.routeIndex = 1
        state.evidenceCollected = false
        state.evidenceReviewed = false
        state.suspectResolved = false
        state.trainingComplete = false
        player:SetAttribute("Objective", "Shift ended. Return to Dispatch when you are ready.")
        notify(player, "Your patrol shift has ended.")
        return
    end

    player:SetAttribute("OnDuty", true)
    state.routeIndex = 1
    state.evidenceCollected = false
    state.evidenceReviewed = false
    state.suspectResolved = false
    state.trainingComplete = false
    player:SetAttribute("Objective", "Brief at Dispatch, then check in at North Bridge. Optional: review evidence and secure the incident.")
    notify(player, "Dispatch assigned a three-stop patrol. Complete the briefing, follow green markers and respond to the incident.")
end

local function handleCheckpoint(player, routeIndex)
    local state = sessions[player]
    if not state or player:GetAttribute("OnDuty") ~= true then
        notify(player, "Start a patrol shift at Dispatch before checking in.")
        return
    end
    if state.routeIndex ~= routeIndex then
        local expected = ROUTE[state.routeIndex]
        notify(player, expected and ("Wrong stop. Dispatch requires " .. expected.label .. " next.") or "Return to Dispatch.")
        return
    end

    local stop = ROUTE[routeIndex]
    local cash = addReward(player, stop.reward, stop.xp) or stop.reward
    notify(player, "+$" .. cash .. " and +" .. stop.xp .. " XP: " .. stop.label .. " verified.")

    state.routeIndex += 1
    if state.routeIndex > #ROUTE then
        local bonus = player:GetAttribute("HasRadioUpgrade") and 180 or 140
        local bonusXP = 65

        -- Optional side objectives pay only when the player completes the full patrol.
        -- This prevents farming rewards by starting/ending shifts at the station.
        if state.trainingComplete then
            bonusXP += 25
        end
        if state.evidenceCollected then
            bonus += 30
            bonusXP += 10
        end
        if state.evidenceReviewed then
            bonus += 60
            bonusXP += 20
        end
        if state.suspectResolved then
            bonus += 125
            bonusXP += 55
        end

        local actualBonus = addReward(player, bonus, bonusXP) or bonus
        local stats = getStats(player)
        if stats and stats.Patrols then
            stats.Patrols.Value = math.clamp(stats.Patrols.Value + 1, 0, 1000000000)
        end
        player:SetAttribute("OnDuty", false)
        state.routeIndex = 1
        player:SetAttribute("Objective", "Patrol complete! Report to Dispatch to start another shift.")
        notify(player, "Patrol complete! Bonus: +$" .. actualBonus .. " and +" .. bonusXP .. " XP, including verified side objectives.")
        task.spawn(savePlayer, player, true)
    else
        player:SetAttribute("Objective", "Route " .. state.routeIndex .. "/3: check in at " .. ROUTE[state.routeIndex].label .. ".")
    end
end

local function claimDailyReward(player)
    if not dataLoaded[player] then
        notify(player, "Daily rewards require a working cloud profile. Try again later.")
        return
    end
    if not waitForDataLock(player, 15) then
        notify(player, "Your profile is busy saving. Try again shortly.")
        return
    end

    local now = os.time()
    local lastClaim = dailyClaimAt[player] or 0
    local cooldown = 20 * 60 * 60
    if now - lastClaim < cooldown then
        local hours = math.ceil((cooldown - (now - lastClaim)) / 3600)
        notify(player, "Daily reward already claimed. Come back in about " .. hours .. " hour(s).")
        return
    end

    saving[player] = true
    local success, profile = retryDataStore(function()
        return store:UpdateAsync("Player_" .. player.UserId, function(oldData)
            local current = normalizeProfile(oldData)
            if now - current.LastDailyClaim < cooldown then
                return current
            end
            current.LastDailyClaim = now
            current.Cash = math.clamp(current.Cash + 300, 0, 1000000000)
            current.XP = math.clamp(current.XP + 50, 0, 1000000000)
            return current
        end)
    end, 4)
    saving[player] = nil

    if not success or type(profile) ~= "table" then
        notify(player, "Daily reward could not be saved. Please try again.")
        return
    end

    if profile.LastDailyClaim == now then
        dailyClaimAt[player] = now
        applyProfile(player, normalizeProfile(profile))
        notify(player, "Daily reward claimed: +$300 and +50 XP. Come back tomorrow!")
    else
        dailyClaimAt[player] = profile.LastDailyClaim or lastClaim
        notify(player, "Daily reward already claimed. Please return later.")
    end
end

-- Secure one-time developer product receipts. The receipt ID and the reward are written
-- to the same player profile in one UpdateAsync call, so retries cannot grant twice.
MarketplaceService.ProcessReceipt = function(receiptInfo)
    local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
    local product = PRODUCTS[receiptInfo.ProductId]
    if not player or not product or not dataLoaded[player] then
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end
    if not waitForDataLock(player, 20) then
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    saving[player] = true
    local purchaseKey = tostring(receiptInfo.PurchaseId)
    local success, profile = retryDataStore(function()
        return store:UpdateAsync("Player_" .. player.UserId, function(oldData)
            local current = normalizeProfile(oldData)
            if current.ProcessedReceipts[purchaseKey] == true then
                return current
            end
            current.Cash = math.clamp(current.Cash + product.cash, 0, 1000000000)
            current.ProcessedReceipts[purchaseKey] = true
            return current
        end)
    end, 4)
    saving[player] = nil

    if not success or type(profile) ~= "table" or profile.ProcessedReceipts[purchaseKey] ~= true then
        warn("Purchase receipt not yet processed for " .. receiptInfo.PlayerId)
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    applyProfile(player, normalizeProfile(profile))
    notify(player, "Purchase confirmed. +" .. product.cash .. " cash added to your account.")
    return Enum.ProductPurchaseDecision.PurchaseGranted
end

if vipPassId > 0 then
    MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
        if passId ~= vipPassId or not purchased then return end
        local ok, owns = pcall(function()
            return MarketplaceService:UserOwnsGamePassAsync(player.UserId, vipPassId)
        end)
        if ok and owns then
            player:SetAttribute("HasVIP", true)
            notify(player, "VIP activated! You now earn 20% more cash from patrol missions.")
        end
    end)
end

local desk = findMapPart("ShiftDesk")
makePrompt(desk, "Start / End Shift", "Dispatch Desk", startOrEndShift, 0.8, "DISPATCH • REPORT FOR DUTY")

for index, stop in ipairs(ROUTE) do
    local marker = findMapPart(stop.partName)
    makePrompt(marker, "Check in", stop.label, function(player)
        handleCheckpoint(player, index)
    end, 1, "PATROL CHECKPOINT • " .. string.upper(stop.label))
end

local locker = findMapPart("UpgradeLocker")
makePrompt(locker, "Buy Radio Upgrade ($300)", "Equipment Locker", function(player)
    if player:GetAttribute("HasRadioUpgrade") then
        notify(player, "You already own the advanced radio.")
        return
    end
    local stats = getStats(player)
    if not stats or not stats.Cash then return end
    if stats.Cash.Value < 300 then
        notify(player, "You need $300 for the advanced radio.")
        return
    end
    stats.Cash.Value -= 300
    player:SetAttribute("HasRadioUpgrade", true)
    notify(player, "Advanced radio purchased. Your final patrol bonus is increased.")
    task.spawn(savePlayer, player, true)
end, 0.8, "EQUIPMENT • RADIO UPGRADE")

local support = findMapPart("SupportCall")
makePrompt(support, "Answer Call", "Community Assistance", function(player)
    if player:GetAttribute("OnDuty") ~= true then
        notify(player, "Start your shift before responding to community calls.")
        return
    end
    local now = os.clock()
    local last = supportCooldowns[player] or 0
    if now - last < 180 then
        notify(player, "Dispatch has no new community call yet. Try again soon.")
        return
    end
    supportCooldowns[player] = now
    local cash = addReward(player, 80, 35) or 80
    notify(player, "Community assistance completed: +$" .. cash .. " and +35 XP.")
end, 0.8, "COMMUNITY CALL • ASSIST RESIDENTS")

local firstAid = findMapPart("FirstAidStation")
makePrompt(firstAid, "Restore Health", "First Aid Station", function(player)
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if humanoid and humanoid.Health > 0 then
        humanoid.Health = humanoid.MaxHealth
        notify(player, "First aid complete. Health restored.")
    end
end, 0.5, "FIRST AID • HEALTH STATION")

local briefing = findMapPart("BriefingBoard")
makePrompt(briefing, "Complete briefing", "Officer Training", function(player)
    local state = sessions[player]
    if not state or player:GetAttribute("OnDuty") ~= true then
        notify(player, "Start your shift before completing the briefing.")
        return
    end
    if state.trainingComplete then
        notify(player, "You have already completed this shift's briefing.")
        return
    end
    state.trainingComplete = true
    notify(player, "Briefing completed. Your patrol completion bonus is now eligible for +25 XP.")
end, 0.8, "OFFICER BRIEFING • REVIEW PROCEDURES")

local evidenceCabinet = findMapPart("EvidenceCabinet1")
makePrompt(evidenceCabinet, "Collect case evidence", "Evidence Room", function(player)
    local state = sessions[player]
    if not state or player:GetAttribute("OnDuty") ~= true then
        notify(player, "Start your shift before collecting evidence.")
        return
    end
    if state.evidenceCollected then
        notify(player, "Evidence is already collected for this shift.")
        return
    end
    state.evidenceCollected = true
    notify(player, "Case evidence secured. Complete the full patrol to receive the evidence bonus.")
end, 1, "EVIDENCE ROOM • COLLECT CASE FILE")

local evidenceReview = findMapPart("EvidenceCabinet2")
makePrompt(evidenceReview, "Log evidence", "Evidence Registry", function(player)
    local state = sessions[player]
    if not state or player:GetAttribute("OnDuty") ~= true then
        notify(player, "Start your shift before logging evidence.")
        return
    end
    if not state.evidenceCollected then
        notify(player, "Collect the case file first.")
        return
    end
    if state.evidenceReviewed then
        notify(player, "This case file is already logged.")
        return
    end
    state.evidenceReviewed = true
    notify(player, "Evidence logged correctly. Complete the full patrol to receive the case-file bonus.")
end, 1, "EVIDENCE REGISTRY • LOG CASE FILE")

local detainPoint = findMapPart("SuspectDetainPoint")
makePrompt(detainPoint, "Secure suspect", "Incident Scene", function(player)
    local state = sessions[player]
    if not state or player:GetAttribute("OnDuty") ~= true then
        notify(player, "You must be on duty to respond to an incident.")
        return
    end
    if state.suspectResolved then
        notify(player, "This incident has already been resolved during your shift.")
        return
    end
    state.suspectResolved = true
    notify(player, "Incident resolved. Suspect secured without force. Complete the patrol to receive the incident bonus.")
end, 1.2, "ACTIVE INCIDENT • SECURE SUSPECT")

local dailyStand = findMapPart("DailyRewardStand")
makePrompt(dailyStand, "Claim Daily Reward", "Daily Rewards", claimDailyReward, 0.8, "DAILY REWARD • $300 + 50 XP")

local function attachCharacterSafety(player)
    player.CharacterAdded:Connect(function(character)
        task.delay(5, function()
            if not player.Parent or not character.Parent then return end
            local root = character:FindFirstChild("HumanoidRootPart")
            local humanoid = character:FindFirstChildOfClass("Humanoid")
            if not root or not humanoid or humanoid.Health <= 0 then return end

            local position = root.Position
            if position.Y < -20 or math.abs(position.X) > 340 or math.abs(position.Z) > 340 then
                character:PivotTo(spawnLocation.CFrame + Vector3.new(0, 5, 0))
                notify(player, "Safety recovery: returned to Police Headquarters.")
            end
        end)
    end)
end

local function onPlayerAdded(player)
    sessions[player] = {routeIndex = 1}
    attachCharacterSafety(player)
    task.spawn(loadPlayer, player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
    task.spawn(onPlayerAdded, player)
end

Players.PlayerRemoving:Connect(function(player)
    savePlayer(player, true)
    sessions[player] = nil
    dataLoaded[player] = nil
    dailyClaimAt[player] = nil
    supportCooldowns[player] = nil

    local prefix = tostring(player.UserId) .. ":"
    for key in pairs(promptCooldowns) do
        if string.sub(key, 1, #prefix) == prefix then promptCooldowns[key] = nil end
    end
end)

task.spawn(function()
    while true do
        task.wait(150 + math.random(0, 30))
        for _, player in ipairs(Players:GetPlayers()) do
            task.spawn(savePlayer, player, false)
        end
    end
end)

game:BindToClose(function()
    local pending = 0
    for _, player in ipairs(Players:GetPlayers()) do
        pending += 1
        task.spawn(function()
            savePlayer(player, true)
            pending -= 1
        end)
    end
    local deadline = os.clock() + 25
    while pending > 0 and os.clock() < deadline do
        task.wait(0.1)
    end
end)

print("Metro Police: City Patrol initialized. Secure profile, daily reward, dispatch and receipt systems ready.")

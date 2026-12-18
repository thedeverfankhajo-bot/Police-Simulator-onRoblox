-- Metro Police: City Patrol
-- Server-owned economy, mission validation, player profiles and purchase receipts.

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local Monetization = require(ReplicatedStorage:WaitForChild("MonetizationConfig"))
local MissionConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MissionConfig"))
local ProfileStore = require(script.Parent:WaitForChild("Services"):WaitForChild("ProfileStore"))

local DATASTORE_NAME = "MetroPolice_PlayerData_v1"
local store = DataStoreService:GetDataStore(DATASTORE_NAME)
local serverSessionId = game.JobId ~= "" and game.JobId or HttpService:GenerateGUID(false)
local profileStore = ProfileStore.new(store, HttpService, serverSessionId, MissionConfig.Profile.SessionLockSeconds)
local normalizeProfile = ProfileStore.normalizeProfile

local map = workspace:WaitForChild("PoliceCity", 30)
local spawnLocation = workspace:WaitForChild("PoliceStationSpawn", 30)
if not map then error("PoliceCity map is missing from Workspace") end
if not spawnLocation then error("PoliceStationSpawn is missing from Workspace") end

local ROUTE = MissionConfig.Patrol.Route
local RANKS = MissionConfig.Ranks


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
local profileLocks = {}
local dailyClaimAt = {}
local supportClaimAt = {}
local promptCooldowns = {}
local supportCooldowns = {}
local vipPassId = type(Monetization.GamePasses) == "table" and tonumber(Monetization.GamePasses.VIP) or 0

-- A profile operation lock is acquired and marked atomically before yielding.
-- Waiting callers re-check after every yield, preventing two transactions from
-- passing the old "wait until unlocked, then set the flag" race.
local function acquireProfileOperation(player, timeout)
    local deadline = os.clock() + math.max(0, timeout or 0)
    while true do
        if not saving[player] then
            saving[player] = true
            return true
        end
        if os.clock() >= deadline then
            return false
        end
        task.wait(0.1)
    end
end

local function releaseProfileOperation(player)
    saving[player] = nil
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

local function captureProfileSnapshot(player)
    local stats = getStats(player)
    if not stats or not stats.Cash or not stats.XP or not stats.Patrols then
        return nil
    end
    return {
        Cash = math.clamp(stats.Cash.Value, 0, 1000000000),
        XP = math.clamp(stats.XP.Value, 0, 1000000000),
        Patrols = math.clamp(stats.Patrols.Value, 0, 1000000000),
        RadioUpgrade = player:GetAttribute("HasRadioUpgrade") == true,
        LastDailyClaim = dailyClaimAt[player] or 0,
        LastSupportCallAt = supportClaimAt[player] or 0,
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
    supportClaimAt[player] = profile.LastSupportCallAt or 0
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

local function updateProfileAtomically(player, transform, timeout)
    if not dataLoaded[player] or not profileLocks[player] then
        return nil, "UNAVAILABLE", nil
    end
    if not acquireProfileOperation(player, timeout or 0) then
        return nil, "BUSY", nil
    end

    local profile, status, detail = profileStore:Update(
        player.UserId,
        profileLocks[player],
        transform
    )
    releaseProfileOperation(player)

    if profile then
        applyProfile(player, normalizeProfile(profile))
        player:SetAttribute("SaveStatus", "CLOUD")
        return profile, status, detail
    end

    if status == "LOCK_LOST" then
        dataLoaded[player] = false
        player:SetAttribute("ProfileReady", false)
        player:SetAttribute("SaveStatus", "LOCKED")
        notify(player, "Your profile session moved to another server. Progression is paused to protect your saved data.")
    elseif status ~= "BUSY" then
        -- Never apply a stale cloud snapshot after a write failure. Keep this
        -- session playable, but switch it to memory-only mode until rejoin.
        dataLoaded[player] = false
        player:SetAttribute("SaveStatus", "SESSION")
        notify(player, "Cloud saving is unavailable. This session is temporary and will not overwrite your saved profile.")
    end
    return nil, status, detail
end

local function addReward(player, cash, xp, missionId, patrolIncrement)
    local stats = getStats(player)
    if not stats or not stats.Cash or not stats.XP then return nil end

    local multiplier = player:GetAttribute("HasVIP") == true and 1.2 or 1
    local awardedCash = math.floor(cash * multiplier)
    local awardedXP = math.max(0, math.floor(xp))

    if dataLoaded[player] and profileLocks[player] then
        local profile, status = updateProfileAtomically(player, function(current)
            if type(missionId) == "string" and current.ProcessedMissionRewards[missionId] then
                return current, "DUPLICATE"
            end

            current.Cash = math.clamp(current.Cash + awardedCash, 0, 1000000000)
            current.XP = math.clamp(current.XP + awardedXP, 0, 1000000000)
            if patrolIncrement then
                current.Patrols = math.clamp(current.Patrols + patrolIncrement, 0, 1000000000)
            end
            if type(missionId) == "string" then
                current.ProcessedMissionRewards[missionId] = os.time()
            end
            return current, "REWARDED"
        end, 22)

        if profile then
            return awardedCash
        end
        if status == "LOCK_LOST" or status == "BUSY" then
            return nil
        end
        -- A write failure switches the session to memory-only mode before
        -- this temporary reward is applied, so a stale cloud snapshot cannot
        -- subsequently overwrite it.
    end

    stats.Cash.Value = math.clamp(stats.Cash.Value + awardedCash, 0, 1000000000)
    stats.XP.Value = math.clamp(stats.XP.Value + awardedXP, 0, 1000000000)
    if patrolIncrement and stats.Patrols then
        stats.Patrols.Value = math.clamp(stats.Patrols.Value + patrolIncrement, 0, 1000000000)
    end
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

local function savePlayer(player, waitForLock, releaseLock)
    if not dataLoaded[player] or not profileLocks[player] then return false end
    local timeout = waitForLock == true and 22 or 0
    if not acquireProfileOperation(player, timeout) then return false end

    local snapshot = captureProfileSnapshot(player)
    if not snapshot then
        releaseProfileOperation(player)
        return false
    end

    local profile, status, detail = profileStore:Save(
        player.UserId,
        profileLocks[player],
        snapshot,
        releaseLock == true
    )
    releaseProfileOperation(player)

    if profile then
        if releaseLock == true then
            profileLocks[player] = nil
        end
        player:SetAttribute("SaveStatus", "CLOUD")
        return true
    end

    if status == "LOCK_LOST" then
        dataLoaded[player] = false
        player:SetAttribute("ProfileReady", false)
        player:SetAttribute("SaveStatus", "LOCKED")
        notify(player, "Your profile session moved to another server. Progression is paused to protect your saved data.")
        return false
    end

    warn("Save failed for " .. player.UserId .. ": " .. tostring(detail or status))
    dataLoaded[player] = false
    player:SetAttribute("SaveStatus", "SESSION")
    notify(player, "Cloud saving failed. This session is temporary; your last confirmed cloud save remains protected.")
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
    if not player.Parent then return end
    player:SetAttribute("ProfileReady", false)
    player:SetAttribute("SaveStatus", "LOADING")
    player:SetAttribute("OnDuty", false)
    player:SetAttribute("Objective", "Report to the Dispatch Desk to begin your first patrol.")
    player:SetAttribute("Notice", "Welcome to Metro Police. Report for duty at the station.")
    player:SetAttribute("HasRadioUpgrade", false)
    player.RespawnLocation = spawnLocation
    createLeaderstats(player)

    local profile, lockToken, loadStatus, loadDetail = profileStore:Load(player.UserId)

    if not player.Parent then
        if profile and lockToken then
            profileStore:Update(player.UserId, lockToken, function(current)
                return current, "PLAYER_LEFT"
            end, true)
        end
        return
    end

    if profile then
        profileLocks[player] = lockToken
        dataLoaded[player] = true
        applyProfile(player, profile)
        player:SetAttribute("SaveStatus", "CLOUD")
    elseif loadStatus == "BUSY" then
        dataLoaded[player] = false
        player:SetAttribute("SaveStatus", "LOCKED")
        notify(player, "Your profile is already active on another server. Please rejoin after that session ends.")
        player:Kick("Your Metro Police profile is active on another server. Please rejoin shortly.")
        return
    else
        -- A failed cloud load never creates a writable default profile.
        dataLoaded[player] = false
        dailyClaimAt[player] = 0
        supportClaimAt[player] = 0
        player:SetAttribute("SaveStatus", "SESSION")
        warn("Profile load failed for " .. player.UserId .. ": " .. tostring(loadDetail or loadStatus))
        notify(player, "Cloud save is unavailable. This session is temporary and will not overwrite cloud data.")
    end

    player:SetAttribute("ProfileReady", true)
    task.spawn(applyPasses, player)
end

local function startOrEndShift(player)
    local state = sessions[player]
    if not state then return end

    if player:GetAttribute("OnDuty") then
        player:SetAttribute("OnDuty", false)
        state.missionStatus = "ABANDONED"
        state.routeIndex = 1
        state.evidenceCollected = false
        state.evidenceReviewed = false
        state.suspectResolved = false
        state.trainingComplete = false
        state.supportCompleted = false
        player:SetAttribute("Objective", "Shift ended early. Incomplete patrol routes do not receive the completion reward.")
        notify(player, "Shift ended. The unfinished patrol was cancelled without a completion payout.")
        return
    end

    state.missionId = HttpService:GenerateGUID(false)
    state.missionStatus = "ACTIVE"
    state.startedAt = os.time()
    state.routeIndex = 1
    state.evidenceCollected = false
    state.evidenceReviewed = false
    state.suspectResolved = false
    state.trainingComplete = false
    state.supportCompleted = false
    state.rewardGranted = false

    player:SetAttribute("OnDuty", true)
    player:SetAttribute("Objective", "Dispatch briefing: complete the briefing, then check in at North Bridge. Finish all three route stops for the patrol payout.")
    notify(player, "Dispatch assigned a three-stop patrol. Your route reward is paid only after all three stops are verified.")
end

local function handleCheckpoint(player, routeIndex)
    local state = sessions[player]
    if not state or player:GetAttribute("OnDuty") ~= true or state.missionStatus ~= "ACTIVE" then
        notify(player, "Start a patrol shift at Dispatch before checking in.")
        return
    end
    if state.routeIndex ~= routeIndex then
        local expected = ROUTE[state.routeIndex]
        notify(player, expected and ("Wrong stop. Dispatch requires " .. expected.label .. " next.") or "Return to Dispatch.")
        return
    end

    local stop = ROUTE[routeIndex]
    state.routeIndex += 1

    if state.routeIndex > #ROUTE then
        if state.rewardGranted == true then
            notify(player, "Dispatch has already closed this patrol.")
            return
        end
        local routeCash = 0
        local routeXP = 0
        for _, routeStop in ipairs(ROUTE) do
            routeCash += routeStop.reward
            routeXP += routeStop.xp
        end

        local bonus = player:GetAttribute("HasRadioUpgrade") and 180 or 140
        local bonusXP = 65
        if state.trainingComplete then bonusXP += 25 end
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

        local totalCash = routeCash + bonus
        local totalXP = routeXP + bonusXP
        state.rewardGranted = true
        local awardedCash = addReward(player, totalCash, totalXP, state.missionId, 1)
        if not awardedCash then
            state.rewardGranted = false
            state.routeIndex = #ROUTE
            state.missionStatus = "ACTIVE"
            notify(player, "Dispatch could not confirm the patrol payout. Check in at the final stop again.")
            return
        end
        state.missionStatus = "COMPLETED"

        player:SetAttribute("OnDuty", false)
        state.routeIndex = 1
        player:SetAttribute("Objective", "Patrol complete! Report to Dispatch to start another shift.")
        notify(player, "Patrol complete! +$" .. awardedCash .. " and +" .. totalXP .. " XP. All three stops and eligible side objectives were verified.")
    else
        player:SetAttribute("Objective", "Route " .. state.routeIndex .. "/3: check in at " .. ROUTE[state.routeIndex].label .. ". Completion reward is pending.")
        notify(player, "Checkpoint " .. tostring(routeIndex) .. "/" .. tostring(#ROUTE) .. " verified: " .. stop.label .. ". Finish the route to receive the patrol reward.")
    end
end

local function claimDailyReward(player)
    if not dataLoaded[player] or not profileLocks[player] then
        notify(player, "Daily rewards require an active cloud profile. Try again when cloud saving is available.")
        return
    end

    local now = os.time()
    local cooldown = 20 * 60 * 60
    local profile, status, detail = updateProfileAtomically(player, function(current)
        if now - current.LastDailyClaim < cooldown then
            return current, "COOLDOWN"
        end
        current.LastDailyClaim = now
        current.Cash = math.clamp(current.Cash + 300, 0, 1000000000)
        current.XP = math.clamp(current.XP + 50, 0, 1000000000)
        return current, "CLAIMED"
    end, 15)

    if not profile then
        notify(player, "Daily reward could not be saved safely. Please try again.")
        warn("Daily reward update failed for " .. player.UserId .. ": " .. tostring(detail or status))
        return
    end

    if status == "CLAIMED" then
        notify(player, "Daily reward claimed: +$300 and +50 XP. Come back tomorrow!")
    else
        local remaining = math.max(0, cooldown - (now - (profile.LastDailyClaim or 0)))
        local hours = math.max(1, math.ceil(remaining / 3600))
        notify(player, "Daily reward already claimed. Return in about " .. hours .. " hour(s).")
    end
end

-- One central, idempotent receipt handler. The receipt and grant commit atomically.
MarketplaceService.ProcessReceipt = function(receiptInfo)
    local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
    local product = PRODUCTS[receiptInfo.ProductId]
    if not player or not product or not dataLoaded[player] or not profileLocks[player] then
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    local purchaseKey = tostring(receiptInfo.PurchaseId)
    local profile, status, detail = updateProfileAtomically(player, function(current)
        if current.ProcessedReceipts[purchaseKey] == true then
            return current, "DUPLICATE"
        end
        current.Cash = math.clamp(current.Cash + product.cash, 0, 1000000000)
        current.ProcessedReceipts[purchaseKey] = true
        return current, "GRANTED"
    end, 20)

    if not profile or (status ~= "GRANTED" and status ~= "DUPLICATE") then
        warn("Purchase receipt not yet processed for " .. receiptInfo.PlayerId .. ": " .. tostring(detail or status))
        return Enum.ProductPurchaseDecision.NotProcessedYet
    end

    if status == "GRANTED" then
        notify(player, "Purchase confirmed. +" .. product.cash .. " cash added to your account.")
    else
        notify(player, "Purchase already processed. Your account is safe from duplicate grants.")
    end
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
    if dataLoaded[player] and profileLocks[player] then
        local profile, status, detail = updateProfileAtomically(player, function(current)
            if current.RadioUpgrade then
                return current, "OWNED"
            end
            if current.Cash < 300 then
                return current, "INSUFFICIENT"
            end
            current.Cash -= 300
            current.RadioUpgrade = true
            return current, "PURCHASED"
        end, 20)

        if not profile then
            notify(player, "Radio purchase could not be saved safely. Please try again.")
            warn("Radio upgrade update failed for " .. player.UserId .. ": " .. tostring(detail or status))
        elseif status == "PURCHASED" then
            notify(player, "Advanced radio purchased. Your final patrol bonus is increased.")
        elseif status == "OWNED" then
            notify(player, "You already own the advanced radio.")
        else
            notify(player, "You need $300 for the advanced radio.")
        end
        return
    end

    -- When cloud loading failed, allow only a clearly session-only purchase.
    local stats = getStats(player)
    if not stats or not stats.Cash then return end
    if player:GetAttribute("HasRadioUpgrade") then
        notify(player, "You already own the advanced radio.")
        return
    end
    if stats.Cash.Value < 300 then
        notify(player, "You need $300 for the advanced radio.")
        return
    end
    stats.Cash.Value -= 300
    player:SetAttribute("HasRadioUpgrade", true)
    notify(player, "Advanced radio purchased for this temporary session only.")
end, 0.8, "EQUIPMENT • RADIO UPGRADE")

local support = findMapPart("SupportCall")
makePrompt(support, "Answer Call", "Community Assistance", function(player)
    local state = sessions[player]
    if not state or player:GetAttribute("OnDuty") ~= true or state.missionStatus ~= "ACTIVE" then
        notify(player, "Start an active patrol shift before responding to community calls.")
        return
    end
    if state.supportCompleted then
        notify(player, "You have already completed the community call for this shift.")
        return
    end

    local now = os.time()
    local cooldown = MissionConfig.SupportCall.CooldownSeconds
    if dataLoaded[player] and profileLocks[player] then
        local supportOperationId = state.missionId
        local cashReward = math.floor(MissionConfig.SupportCall.Cash * (player:GetAttribute("HasVIP") == true and 1.2 or 1))
        local profile, status, detail = updateProfileAtomically(player, function(current)
            if current.LastSupportCallId == supportOperationId then
                return current, "CLAIMED"
            end
            if now - current.LastSupportCallAt < cooldown then
                return current, "COOLDOWN"
            end

            current.LastSupportCallAt = now
            current.LastSupportCallId = supportOperationId
            current.Cash = math.clamp(current.Cash + cashReward, 0, 1000000000)
            current.XP = math.clamp(current.XP + MissionConfig.SupportCall.XP, 0, 1000000000)
            return current, "CLAIMED"
        end, 15)

        if not profile then
            notify(player, "Community assistance could not be verified by Dispatch. No reward was issued.")
            warn("Support call update failed for " .. player.UserId .. ": " .. tostring(detail or status))
            return
        end

        if status == "CLAIMED" then
            state.supportCompleted = true
            notify(player, "Community assistance verified: +$" .. cashReward .. " and +" .. MissionConfig.SupportCall.XP .. " XP.")
        else
            local remaining = math.max(0, cooldown - (now - (profile.LastSupportCallAt or 0)))
            notify(player, "Dispatch has no new community call. Try again in about " .. math.max(1, math.ceil(remaining / 60)) .. " minute(s).")
        end
    else
        -- Temporary session-only play remains available during a cloud outage.
        local last = supportCooldowns[player] or 0
        if now - last < cooldown then
            notify(player, "Dispatch has no new community call yet. Try again later.")
            return
        end
        supportCooldowns[player] = now
        state.supportCompleted = true
        local awarded = addReward(player, MissionConfig.SupportCall.Cash, MissionConfig.SupportCall.XP) or MissionConfig.SupportCall.Cash
        notify(player, "Temporary community call completed: +$" .. awarded .. " and +" .. MissionConfig.SupportCall.XP .. " XP. Cloud saving is unavailable.")
    end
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
    if sessions[player] then return end
    sessions[player] = {
        routeIndex = 1,
        missionStatus = "IDLE",
        rewardGranted = false,
        supportCompleted = false,
    }
    attachCharacterSafety(player)
    task.spawn(loadPlayer, player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
    task.spawn(onPlayerAdded, player)
end

Players.PlayerRemoving:Connect(function(player)
    savePlayer(player, true, true)
    sessions[player] = nil
    dataLoaded[player] = nil
    profileLocks[player] = nil
    dailyClaimAt[player] = nil
    supportClaimAt[player] = nil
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
            savePlayer(player, true, true)
            pending -= 1
        end)
    end
    local deadline = os.clock() + 25
    while pending > 0 and os.clock() < deadline do
        task.wait(0.1)
    end
end)

print("Metro Police: City Patrol initialized. Secure profile, daily reward, dispatch and receipt systems ready.")

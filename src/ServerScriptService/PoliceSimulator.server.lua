-- Metro Police: City Patrol
-- Server-authoritative missions, economy, and persistence.
-- All rewards are awarded by the server after proximity, duty, order, and cooldown checks.

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")

local DATASTORE_NAME = "MetroPolice_PlayerData_v1"
local store = DataStoreService:GetDataStore(DATASTORE_NAME)
local map = workspace:WaitForChild("PoliceCity", 30)
local spawnLocation = workspace:WaitForChild("PoliceStationSpawn", 30)

if not map then
    error("PoliceCity map model is missing from Workspace.")
end
if not spawnLocation then
    error("PoliceStationSpawn is missing from Workspace.")
end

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

local sessions = {}
local dataLoaded = {}
local saving = {}
local promptCooldowns = {}
local supportCooldowns = {}

local function findMapPart(name)
    local found = map:FindFirstChild(name, true)
    if found and found:IsA("BasePart") then
        return found
    end
    warn("Missing map interaction part: " .. name)
    return nil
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
        if stats.XP.Value >= rank.xp then
            rankName = rank.name
        end
    end
    stats.Rank.Value = rankName
    player:SetAttribute("Rank", rankName)
end

local function notify(player, message)
    if not player or not player.Parent then return end
    local token = (player:GetAttribute("NoticeToken") or 0) + 1
    player:SetAttribute("NoticeToken", token)
    player:SetAttribute("Notice", tostring(message))
    task.delay(4, function()
        if player.Parent and player:GetAttribute("NoticeToken") == token then
            player:SetAttribute("Notice", "")
        end
    end)
end

local function addReward(player, cash, xp)
    local stats = getStats(player)
    if not stats or not stats.Cash or not stats.XP then return end
    stats.Cash.Value = math.clamp(stats.Cash.Value + math.floor(cash), 0, 1000000000)
    stats.XP.Value = math.clamp(stats.XP.Value + math.floor(xp), 0, 1000000000)
    updateRank(player)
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

    local root = getRoot(player)
    if not root then return false end

    -- Do not trust client-side prompt settings or client-reported distances.
    local distance = (root.Position - part.Position).Magnitude
    if distance > 16 then
        return false
    end

    local now = os.clock()
    local key = tostring(player.UserId) .. ":" .. promptName
    local lastUse = promptCooldowns[key] or 0
    if now - lastUse < 1.2 then
        return false
    end
    promptCooldowns[key] = now
    return true
end

local function makePrompt(part, actionText, objectText, callback, holdDuration)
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

    prompt.Triggered:Connect(function(player)
        if not canUsePrompt(player, part, part.Name) then
            return
        end
        callback(player)
    end)
end

local function savePlayer(player)
    if not dataLoaded[player] or saving[player] then
        return
    end

    local stats = getStats(player)
    if not stats or not stats.Cash or not stats.XP or not stats.Patrols then
        return
    end

    saving[player] = true
    local payload = {
        Cash = math.clamp(stats.Cash.Value, 0, 1000000000),
        XP = math.clamp(stats.XP.Value, 0, 1000000000),
        Patrols = math.clamp(stats.Patrols.Value, 0, 1000000000),
        RadioUpgrade = player:GetAttribute("HasRadioUpgrade") == true,
        SchemaVersion = 1,
    }

    local success, err = pcall(function()
        store:UpdateAsync("Player_" .. player.UserId, function(_oldData)
            return payload
        end)
    end)

    if not success then
        warn("Could not save data for user " .. player.UserId .. ": " .. tostring(err))
    end
    saving[player] = nil
end

local function loadPlayer(player)
    player.RespawnLocation = spawnLocation
    player:SetAttribute("OnDuty", false)
    player:SetAttribute("Objective", "Report to the front desk to begin your first patrol.")
    player:SetAttribute("Notice", "Welcome to Metro Police. Report for duty at the station.")
    player:SetAttribute("HasRadioUpgrade", false)

    local leaderstats = Instance.new("Folder")
    leaderstats.Name = "leaderstats"
    leaderstats.Parent = player

    local cash = Instance.new("IntValue")
    cash.Name = "Cash"
    cash.Value = 500
    cash.Parent = leaderstats

    local xp = Instance.new("IntValue")
    xp.Name = "XP"
    xp.Value = 0
    xp.Parent = leaderstats

    local patrols = Instance.new("IntValue")
    patrols.Name = "Patrols"
    patrols.Value = 0
    patrols.Parent = leaderstats

    local rank = Instance.new("StringValue")
    rank.Name = "Rank"
    rank.Value = "Cadet"
    rank.Parent = leaderstats

    local success, savedData = pcall(function()
        return store:GetAsync("Player_" .. player.UserId)
    end)

    if success then
        dataLoaded[player] = true
        if type(savedData) == "table" then
            if type(savedData.Cash) == "number" then cash.Value = math.clamp(math.floor(savedData.Cash), 0, 1000000000) end
            if type(savedData.XP) == "number" then xp.Value = math.clamp(math.floor(savedData.XP), 0, 1000000000) end
            if type(savedData.Patrols) == "number" then patrols.Value = math.clamp(math.floor(savedData.Patrols), 0, 1000000000) end
            player:SetAttribute("HasRadioUpgrade", savedData.RadioUpgrade == true)
        end
    else
        -- Keep the player in a playable session, but do not overwrite data when loading failed.
        dataLoaded[player] = false
        warn("Could not load data for user " .. player.UserId .. ": " .. tostring(savedData))
        notify(player, "Cloud save unavailable. Your progress is session-only this time.")
    end

    updateRank(player)
end

local function startOrEndShift(player)
    local state = sessions[player]
    if not state then return end

    if player:GetAttribute("OnDuty") then
        player:SetAttribute("OnDuty", false)
        state.routeIndex = 1
        player:SetAttribute("Objective", "Shift ended. Return to the front desk when ready.")
        notify(player, "Your patrol shift has ended.")
        return
    end

    player:SetAttribute("OnDuty", true)
    state.routeIndex = 1
    player:SetAttribute("Objective", "Route 1/3: check in at the North Bridge marker.")
    notify(player, "Dispatch assigned a three-stop patrol route. Follow the green markers.")
end

local function handleCheckpoint(player, routeIndex)
    local state = sessions[player]
    if not state then return end
    if not player:GetAttribute("OnDuty") then
        notify(player, "You must start a patrol shift at the station first.")
        return
    end
    if state.routeIndex ~= routeIndex then
        local expected = ROUTE[state.routeIndex]
        notify(player, expected and ("Wrong stop. Head to " .. expected.label .. ".") or "Return to the station.")
        return
    end

    local stop = ROUTE[routeIndex]
    addReward(player, stop.reward, stop.xp)
    notify(player, "+" .. stop.reward .. " cash and +" .. stop.xp .. " XP: " .. stop.label .. " checked in.")

    state.routeIndex += 1
    if state.routeIndex > #ROUTE then
        local bonus = player:GetAttribute("HasRadioUpgrade") and 180 or 140
        addReward(player, bonus, 65)
        local stats = getStats(player)
        if stats and stats.Patrols then
            stats.Patrols.Value = math.clamp(stats.Patrols.Value + 1, 0, 1000000000)
        end
        player:SetAttribute("OnDuty", false)
        state.routeIndex = 1
        player:SetAttribute("Objective", "Patrol complete! Return to the station to start another shift.")
        notify(player, "Full patrol completed! Bonus: +" .. bonus .. " cash and +65 XP.")
    else
        local nextStop = ROUTE[state.routeIndex]
        player:SetAttribute("Objective", "Route " .. state.routeIndex .. "/3: check in at " .. nextStop.label .. ".")
    end
end

local desk = findMapPart("ShiftDesk")
makePrompt(desk, "Start / End Shift", "Dispatch Desk", startOrEndShift, 0.8)

for index, stop in ipairs(ROUTE) do
    local marker = findMapPart(stop.partName)
    makePrompt(marker, "Check in", stop.label, function(player)
        handleCheckpoint(player, index)
    end, 1)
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
    notify(player, "Advanced radio purchased. Your next completed patrol earns a larger bonus.")
end)

local support = findMapPart("SupportCall")
makePrompt(support, "Answer Call", "Community Assistance", function(player)
    if not player:GetAttribute("OnDuty") then
        notify(player, "Start your shift before responding to calls.")
        return
    end
    local now = os.clock()
    local last = supportCooldowns[player] or 0
    if now - last < 180 then
        notify(player, "Dispatch has no new community call yet. Try again later.")
        return
    end
    supportCooldowns[player] = now
    addReward(player, 80, 35)
    notify(player, "Community assistance completed: +$80 and +35 XP.")
end)

local firstAid = findMapPart("FirstAidStation")
makePrompt(firstAid, "Restore Health", "First Aid Station", function(player)
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if humanoid and humanoid.Health > 0 then
        humanoid.Health = humanoid.MaxHealth
        notify(player, "First aid complete. Health restored.")
    end
end, 0.5)

local function onPlayerAdded(player)
    sessions[player] = {routeIndex = 1}
    loadPlayer(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in ipairs(Players:GetPlayers()) do
    task.spawn(onPlayerAdded, player)
end

Players.PlayerRemoving:Connect(function(player)
    savePlayer(player)
    sessions[player] = nil
    dataLoaded[player] = nil
    supportCooldowns[player] = nil

    local prefix = tostring(player.UserId) .. ":"
    for key in pairs(promptCooldowns) do
        if string.sub(key, 1, #prefix) == prefix then
            promptCooldowns[key] = nil
        end
    end
end)

task.spawn(function()
    while true do
        task.wait(120)
        for _, player in ipairs(Players:GetPlayers()) do
            task.spawn(savePlayer, player)
        end
    end
end)

game:BindToClose(function()
    for _, player in ipairs(Players:GetPlayers()) do
        savePlayer(player)
    end
end)

print("Metro Police City server initialized. Static map and secure patrol systems are ready.")

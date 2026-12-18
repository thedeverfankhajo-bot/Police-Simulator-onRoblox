-- Metro Police: mobile-first HUD and configurable Robux shop.
-- Clients may request purchase prompts; the server validates ownership and grants all rewards.

local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local Monetization = require(ReplicatedStorage:WaitForChild("MonetizationConfig"))

local old = playerGui:FindFirstChild("MetroPoliceHUD")
if old then old:Destroy() end

local COLORS = {
    panel = Color3.fromRGB(10, 23, 39),
    header = Color3.fromRGB(22, 56, 91),
    tile = Color3.fromRGB(20, 39, 59),
    text = Color3.fromRGB(245, 249, 255),
    muted = Color3.fromRGB(160, 178, 197),
    green = Color3.fromRGB(116, 235, 161),
    blue = Color3.fromRGB(118, 195, 255),
    gold = Color3.fromRGB(255, 211, 112),
    accent = Color3.fromRGB(123, 210, 255),
}

local gui = Instance.new("ScreenGui")
gui.Name = "MetroPoliceHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.DisplayOrder = 20
gui.Parent = playerGui

local function corner(parent, radius)
    local item = Instance.new("UICorner")
    item.CornerRadius = UDim.new(0, radius)
    item.Parent = parent
    return item
end

local function stroke(parent, color, transparency)
    local item = Instance.new("UIStroke")
    item.Color = color
    item.Thickness = 1
    item.Transparency = transparency or 0.25
    item.Parent = parent
    return item
end

local function makeLabel(parent, text, position, size, textSize, color, font)
    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Position = position
    label.Size = size
    label.Font = font or Enum.Font.GothamMedium
    label.Text = text
    label.TextColor3 = color or COLORS.text
    label.TextSize = textSize or 12
    label.TextWrapped = true
    label.Parent = parent
    return label
end

local panel = Instance.new("Frame")
panel.Name = "MainPanel"
panel.AnchorPoint = Vector2.new(0.5, 0)
panel.Position = UDim2.new(0.5, 0, 0, 8)
panel.Size = UDim2.new(0.95, 0, 0, 190)
local panelConstraint = Instance.new("UISizeConstraint")
panelConstraint.MinSize = Vector2.new(260, 190)
panelConstraint.MaxSize = Vector2.new(540, 190)
panelConstraint.Parent = panel
panel.BackgroundColor3 = COLORS.panel
panel.BackgroundTransparency = 0.06
panel.BorderSizePixel = 0
panel.Parent = gui
corner(panel, 14)

local uiScale = Instance.new("UIScale")
uiScale.Scale = 1
uiScale.Parent = gui

local viewportConnection: RBXScriptConnection? = nil
local function refreshResponsiveScale()
    local camera = workspace.CurrentCamera
    if not camera then return end
    uiScale.Scale = math.clamp(camera.ViewportSize.Y / 560, 0.82, 1)
end

local function bindCurrentCamera()
    if viewportConnection then
        viewportConnection:Disconnect()
        viewportConnection = nil
    end
    local camera = workspace.CurrentCamera
    if camera then
        viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(refreshResponsiveScale)
    end
    refreshResponsiveScale()
end

workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCurrentCamera)
bindCurrentCamera()
stroke(panel, Color3.fromRGB(74, 135, 190), 0.18)

local header = Instance.new("Frame")
header.Size = UDim2.new(1, -16, 0, 38)
header.Position = UDim2.new(0, 8, 0, 8)
header.BackgroundColor3 = COLORS.header
header.BorderSizePixel = 0
header.Parent = panel
corner(header, 10)

local title = makeLabel(header, "METRO POLICE", UDim2.new(0, 12, 0, 0), UDim2.new(0.65, 0, 1, 0), 16, COLORS.text, Enum.Font.GothamBold)
title.TextXAlignment = Enum.TextXAlignment.Left

local subtitle = makeLabel(header, "CITY PATROL", UDim2.new(0.68, 0, 0, 0), UDim2.new(0.29, -8, 1, 0), 10, COLORS.accent, Enum.Font.GothamBold)
subtitle.TextXAlignment = Enum.TextXAlignment.Right

local status = makeLabel(panel, "● OFF DUTY", UDim2.new(0, 14, 0, 50), UDim2.new(1, -28, 0, 19), 12, COLORS.muted, Enum.Font.GothamBold)
status.TextXAlignment = Enum.TextXAlignment.Left

local statsFrame = Instance.new("Frame")
statsFrame.BackgroundTransparency = 1
statsFrame.Position = UDim2.new(0, 8, 0, 73)
statsFrame.Size = UDim2.new(1, -16, 0, 42)
statsFrame.Parent = panel

local layout = Instance.new("UIListLayout")
layout.FillDirection = Enum.FillDirection.Horizontal
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Padding = UDim.new(0, 5)
layout.Parent = statsFrame

local function makeStat(name, caption, color, order)
    local card = Instance.new("Frame")
    card.Name = name .. "Card"
    card.Size = UDim2.new(0.25, -4, 1, 0)
    card.BackgroundColor3 = COLORS.tile
    card.BorderSizePixel = 0
    card.LayoutOrder = order
    card.Parent = statsFrame
    corner(card, 8)

    makeLabel(card, caption, UDim2.new(0, 5, 0, 3), UDim2.new(1, -10, 0, 12), 9, COLORS.muted, Enum.Font.GothamMedium)

    local value = makeLabel(card, "0", UDim2.new(0, 5, 0, 17), UDim2.new(1, -10, 0, 20), 13, color, Enum.Font.GothamBold)
    return value
end

local cashValue = makeStat("Cash", "CASH", COLORS.green, 1)
local xpValue = makeStat("XP", "EXPERIENCE", COLORS.blue, 2)
local patrolValue = makeStat("Patrols", "PATROLS", COLORS.gold, 3)
local rankValue = makeStat("Rank", "RANK", COLORS.text, 4)

local objective = Instance.new("TextLabel")
objective.Name = "Objective"
objective.BackgroundColor3 = Color3.fromRGB(16, 31, 49)
objective.BackgroundTransparency = 0.04
objective.Position = UDim2.new(0, 8, 0, 121)
objective.Size = UDim2.new(1, -16, 0, 35)
objective.Font = Enum.Font.GothamMedium
objective.Text = "OBJECTIVE • Report to Dispatch."
objective.TextColor3 = COLORS.text
objective.TextSize = 11
objective.TextWrapped = true
objective.Parent = panel
corner(objective, 8)

local saveStatus = makeLabel(panel, "PROFILE • CONNECTING", UDim2.new(0, 12, 0, 157), UDim2.new(1, -24, 0, 14), 9, COLORS.muted, Enum.Font.GothamBold)
saveStatus.TextXAlignment = Enum.TextXAlignment.Left

local controlHint = makeLabel(panel, "CONTROLS • E / X / TOUCH", UDim2.new(0, 12, 0, 173), UDim2.new(1, -24, 0, 11), 8, COLORS.muted, Enum.Font.GothamMedium)
controlHint.TextXAlignment = Enum.TextXAlignment.Left

local shopToggle = Instance.new("TextButton")
shopToggle.Name = "ShopToggle"
shopToggle.AnchorPoint = Vector2.new(0.5, 0)
shopToggle.Position = UDim2.new(0.5, 0, 0, 198)
shopToggle.Size = UDim2.fromOffset(140, 32)
shopToggle.BackgroundColor3 = Color3.fromRGB(26, 95, 145)
shopToggle.BorderSizePixel = 0
shopToggle.Text = "OPEN STORE"
shopToggle.TextColor3 = COLORS.text
shopToggle.TextSize = 12
shopToggle.Font = Enum.Font.GothamBold
shopToggle.Parent = gui
corner(shopToggle, 10)
stroke(shopToggle, Color3.fromRGB(115, 190, 245), 0.25)

local shopPanel = Instance.new("Frame")
shopPanel.Name = "StorePanel"
shopPanel.AnchorPoint = Vector2.new(0.5, 0)
shopPanel.Position = UDim2.new(0.5, 0, 0, 238)
shopPanel.Size = UDim2.new(0.93, 0, 0, 244)
local shopConstraint = Instance.new("UISizeConstraint")
shopConstraint.MinSize = Vector2.new(260, 244)
shopConstraint.MaxSize = Vector2.new(460, 244)
shopConstraint.Parent = shopPanel
shopPanel.BackgroundColor3 = COLORS.panel
shopPanel.BackgroundTransparency = 0.04
shopPanel.BorderSizePixel = 0
shopPanel.Visible = false
shopPanel.Parent = gui
corner(shopPanel, 14)
stroke(shopPanel, Color3.fromRGB(74, 135, 190), 0.18)

makeLabel(shopPanel, "METRO STORE", UDim2.new(0, 14, 0, 10), UDim2.new(1, -28, 0, 22), 15, COLORS.text, Enum.Font.GothamBold)
makeLabel(shopPanel, "Optional purchases. All mission rewards can also be earned by playing.", UDim2.new(0, 14, 0, 34), UDim2.new(1, -28, 0, 31), 10, COLORS.muted)

local function makeStoreButton(name, labelText, y, color, callback, configured)
    local button = Instance.new("TextButton")
    button.Name = name
    button.Position = UDim2.new(0, 12, 0, y)
    button.Size = UDim2.new(1, -24, 0, 43)
    button.BackgroundColor3 = configured and color or Color3.fromRGB(52, 61, 73)
    button.BorderSizePixel = 0
    button.Text = labelText
    button.TextColor3 = configured and COLORS.text or Color3.fromRGB(170, 178, 188)
    button.TextSize = 11
    button.TextWrapped = true
    button.Font = Enum.Font.GothamBold
    button.AutoButtonColor = configured
    button.Parent = shopPanel
    corner(button, 9)
    if configured then
        button.Activated:Connect(callback)
    end
    return button
end

local passId = tonumber(Monetization.GamePasses and Monetization.GamePasses.VIP) or 0
local cash2500Id = tonumber(Monetization.DeveloperProducts and Monetization.DeveloperProducts.Cash2500) or 0
local cash10000Id = tonumber(Monetization.DeveloperProducts and Monetization.DeveloperProducts.Cash10000) or 0

makeStoreButton(
    "VIPPass",
    passId > 0 and "VIP PASS • +20% patrol cash" or "VIP PASS • Configure ID in Creator Dashboard",
    73,
    Color3.fromRGB(117, 82, 30),
    function() MarketplaceService:PromptGamePassPurchase(player, passId) end,
    passId > 0
)

makeStoreButton(
    "Cash2500",
    cash2500Id > 0 and "CASH PACK • 2,500" or "CASH PACK 2,500 • Not configured",
    122,
    Color3.fromRGB(34, 103, 75),
    function() MarketplaceService:PromptProductPurchase(player, cash2500Id) end,
    cash2500Id > 0
)

makeStoreButton(
    "Cash10000",
    cash10000Id > 0 and "CASH PACK • 10,000" or "CASH PACK 10,000 • Not configured",
    171,
    Color3.fromRGB(34, 103, 75),
    function() MarketplaceService:PromptProductPurchase(player, cash10000Id) end,
    cash10000Id > 0
)

local notice = Instance.new("TextLabel")
notice.Name = "Notice"
notice.AnchorPoint = Vector2.new(0.5, 0)
notice.Position = UDim2.new(0.5, 0, 0, 236)
notice.Size = UDim2.new(0.9, 0, 0, 42)
notice.BackgroundColor3 = Color3.fromRGB(8, 17, 29)
notice.BackgroundTransparency = 0.06
notice.BorderSizePixel = 0
notice.Font = Enum.Font.GothamBold
notice.Text = ""
notice.TextColor3 = COLORS.text
notice.TextSize = 12
notice.TextWrapped = true
notice.Visible = false
notice.Parent = gui
corner(notice, 10)
stroke(notice, Color3.fromRGB(103, 174, 224), 0.35)

local function updateStats()
    local stats = player:FindFirstChild("leaderstats")
    if not stats then return end
    local cash = stats:FindFirstChild("Cash")
    local xp = stats:FindFirstChild("XP")
    local patrols = stats:FindFirstChild("Patrols")
    local rank = stats:FindFirstChild("Rank")
    if cash then cashValue.Text = "$" .. tostring(cash.Value) end
    if xp then xpValue.Text = tostring(xp.Value) end
    if patrols then patrolValue.Text = tostring(patrols.Value) end
    if rank then rankValue.Text = rank.Value end
end

local function updateControlHint()
    local lastInput = UserInputService:GetLastInputType()
    if string.find(lastInput.Name, "Gamepad") then
        controlHint.Text = "CONTROLS • GAMEPAD: X / ANALOG"
    elseif lastInput == Enum.UserInputType.Touch or (UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled) then
        controlHint.Text = "CONTROLS • TAP PROMPTS"
    else
        controlHint.Text = "CONTROLS • E TO INTERACT"
    end
end

local function updateDuty()
    if player:GetAttribute("OnDuty") == true then
        status.Text = "● ON DUTY  |  PATROL ACTIVE"
        status.TextColor3 = COLORS.green
    else
        status.Text = "● OFF DUTY"
        status.TextColor3 = COLORS.muted
    end
end

local function updateObjective()
    local text = player:GetAttribute("Objective")
    if type(text) == "string" and text ~= "" then
        objective.Text = "OBJECTIVE  •  " .. text
    end
end

local function updateSaveStatus()
    local statusText = player:GetAttribute("SaveStatus")
    if statusText == "CLOUD" then
        saveStatus.Text = "PROFILE • CLOUD SAVED"
        saveStatus.TextColor3 = COLORS.green
    elseif statusText == "SESSION" then
        saveStatus.Text = "PROFILE • SESSION ONLY"
        saveStatus.TextColor3 = COLORS.gold
    elseif statusText == "LOADING" then
        saveStatus.Text = "PROFILE • LOADING"
        saveStatus.TextColor3 = COLORS.muted
    elseif statusText == "LOCKED" then
        saveStatus.Text = "PROFILE • LOCKED — REJOIN REQUIRED"
        saveStatus.TextColor3 = COLORS.gold
    end
end

local noticeToken = 0
local function updateNotice()
    local text = player:GetAttribute("Notice")
    noticeToken += 1
    local current = noticeToken
    if type(text) == "string" and text ~= "" then
        notice.Text = text
        notice.Visible = true
        task.delay(4.5, function()
            if noticeToken == current then notice.Visible = false end
        end)
    else
        notice.Visible = false
    end
end

local function connectStats()
    local stats = player:WaitForChild("leaderstats", 45)
    if not stats then return end
    for _, name in ipairs({"Cash", "XP", "Patrols", "Rank"}) do
        local value = stats:WaitForChild(name, 15)
        if value then value.Changed:Connect(updateStats) end
    end
    updateStats()
end

shopToggle.Activated:Connect(function()
    shopPanel.Visible = not shopPanel.Visible
    shopToggle.Text = shopPanel.Visible and "CLOSE STORE" or "OPEN STORE"
    if shopPanel.Visible then notice.Visible = false end
end)

task.spawn(connectStats)
UserInputService.LastInputTypeChanged:Connect(updateControlHint)
player:GetAttributeChangedSignal("OnDuty"):Connect(updateDuty)
player:GetAttributeChangedSignal("Objective"):Connect(updateObjective)
player:GetAttributeChangedSignal("SaveStatus"):Connect(updateSaveStatus)
player:GetAttributeChangedSignal("Notice"):Connect(updateNotice)

updateControlHint()
updateDuty()
updateObjective()
updateSaveStatus()
updateNotice()

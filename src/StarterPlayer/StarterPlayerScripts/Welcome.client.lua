-- Mobile-friendly Metro Police HUD. Gameplay decisions and rewards remain server-side.

local Players = game:GetService("Players")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local old = playerGui:FindFirstChild("MetroPoliceHUD")
if old then old:Destroy() end

local gui = Instance.new("ScreenGui")
gui.Name = "MetroPoliceHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.DisplayOrder = 20
gui.Parent = playerGui

local function addCorner(parent, radius)
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, radius)
    corner.Parent = parent
    return corner
end

local function addStroke(parent, color, transparency)
    local stroke = Instance.new("UIStroke")
    stroke.Color = color
    stroke.Thickness = 1
    stroke.Transparency = transparency or 0.25
    stroke.Parent = parent
    return stroke
end

local panel = Instance.new("Frame")
panel.Name = "MainPanel"
panel.AnchorPoint = Vector2.new(0.5, 0)
panel.Position = UDim2.new(0.5, 0, 0, 10)
panel.Size = UDim2.new(0.94, 0, 0, 172)
panel.BackgroundColor3 = Color3.fromRGB(10, 23, 39)
panel.BackgroundTransparency = 0.08
panel.BorderSizePixel = 0
panel.Parent = gui
addCorner(panel, 14)
addStroke(panel, Color3.fromRGB(74, 135, 190), 0.2)

local header = Instance.new("Frame")
header.Size = UDim2.new(1, -16, 0, 38)
header.Position = UDim2.new(0, 8, 0, 8)
header.BackgroundColor3 = Color3.fromRGB(22, 56, 91)
header.BorderSizePixel = 0
header.Parent = panel
addCorner(header, 10)

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Position = UDim2.new(0, 12, 0, 0)
title.Size = UDim2.new(0.68, 0, 1, 0)
title.Font = Enum.Font.GothamBold
title.Text = "METRO POLICE"
title.TextColor3 = Color3.fromRGB(245, 249, 255)
title.TextSize = 16
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = header

local subtitle = Instance.new("TextLabel")
subtitle.BackgroundTransparency = 1
subtitle.AnchorPoint = Vector2.new(1, 0.5)
subtitle.Position = UDim2.new(1, -10, 0.5, 0)
subtitle.Size = UDim2.new(0.3, 0, 0, 20)
subtitle.Font = Enum.Font.GothamBold
subtitle.Text = "CITY PATROL"
subtitle.TextColor3 = Color3.fromRGB(123, 210, 255)
subtitle.TextSize = 10
subtitle.TextXAlignment = Enum.TextXAlignment.Right
subtitle.Parent = header

local status = Instance.new("TextLabel")
status.BackgroundTransparency = 1
status.Position = UDim2.new(0, 14, 0, 51)
status.Size = UDim2.new(1, -28, 0, 20)
status.Font = Enum.Font.GothamBold
status.Text = "● OFF DUTY"
status.TextColor3 = Color3.fromRGB(190, 199, 210)
status.TextSize = 12
status.TextXAlignment = Enum.TextXAlignment.Left
status.Parent = panel

local statsFrame = Instance.new("Frame")
statsFrame.BackgroundTransparency = 1
statsFrame.Position = UDim2.new(0, 8, 0, 74)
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
    card.BackgroundColor3 = Color3.fromRGB(20, 39, 59)
    card.BorderSizePixel = 0
    card.LayoutOrder = order
    card.Parent = statsFrame
    addCorner(card, 8)

    local small = Instance.new("TextLabel")
    small.BackgroundTransparency = 1
    small.Position = UDim2.new(0, 5, 0, 4)
    small.Size = UDim2.new(1, -10, 0, 12)
    small.Font = Enum.Font.GothamMedium
    small.Text = caption
    small.TextColor3 = Color3.fromRGB(160, 178, 197)
    small.TextSize = 9
    small.Parent = card

    local value = Instance.new("TextLabel")
    value.Name = "Value"
    value.BackgroundTransparency = 1
    value.Position = UDim2.new(0, 5, 0, 17)
    value.Size = UDim2.new(1, -10, 0, 20)
    value.Font = Enum.Font.GothamBold
    value.Text = "0"
    value.TextColor3 = color
    value.TextSize = 14
    value.Parent = card
    return value
end

local cashValue = makeStat("Cash", "CASH", Color3.fromRGB(116, 235, 161), 1)
local xpValue = makeStat("XP", "EXPERIENCE", Color3.fromRGB(118, 195, 255), 2)
local patrolValue = makeStat("Patrols", "PATROLS", Color3.fromRGB(255, 211, 112), 3)
local rankValue = makeStat("Rank", "RANK", Color3.fromRGB(232, 232, 246), 4)

local objective = Instance.new("TextLabel")
objective.Name = "Objective"
objective.BackgroundColor3 = Color3.fromRGB(16, 31, 49)
objective.BackgroundTransparency = 0.05
objective.Position = UDim2.new(0, 8, 0, 122)
objective.Size = UDim2.new(1, -16, 0, 39)
objective.Font = Enum.Font.GothamMedium
objective.Text = "Objective: report to the front desk."
objective.TextColor3 = Color3.fromRGB(235, 240, 247)
objective.TextSize = 11
objective.TextWrapped = true
objective.Parent = panel
addCorner(objective, 9)

local notice = Instance.new("TextLabel")
notice.Name = "Notice"
notice.AnchorPoint = Vector2.new(0.5, 0)
notice.Position = UDim2.new(0.5, 0, 0, 192)
notice.Size = UDim2.new(0.9, 0, 0, 40)
notice.BackgroundColor3 = Color3.fromRGB(8, 17, 29)
notice.BackgroundTransparency = 0.08
notice.BorderSizePixel = 0
notice.Font = Enum.Font.GothamBold
notice.Text = ""
notice.TextColor3 = Color3.fromRGB(255, 255, 255)
notice.TextSize = 12
notice.TextWrapped = true
notice.Visible = false
notice.Parent = gui
addCorner(notice, 10)
addStroke(notice, Color3.fromRGB(103, 174, 224), 0.35)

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

local function updateDuty()
    local onDuty = player:GetAttribute("OnDuty") == true
    if onDuty then
        status.Text = "● ON DUTY  |  PATROL ACTIVE"
        status.TextColor3 = Color3.fromRGB(116, 235, 161)
    else
        status.Text = "● OFF DUTY"
        status.TextColor3 = Color3.fromRGB(190, 199, 210)
    end
end

local function updateObjective()
    local text = player:GetAttribute("Objective")
    if type(text) == "string" and text ~= "" then
        objective.Text = "OBJECTIVE  •  " .. text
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
            if noticeToken == current then
                notice.Visible = false
            end
        end)
    else
        notice.Visible = false
    end
end

local function connectStats()
    local stats = player:WaitForChild("leaderstats", 30)
    if not stats then return end
    for _, name in ipairs({"Cash", "XP", "Patrols", "Rank"}) do
        local value = stats:WaitForChild(name, 15)
        if value then
            value.Changed:Connect(updateStats)
        end
    end
    updateStats()
end

task.spawn(connectStats)
player:GetAttributeChangedSignal("OnDuty"):Connect(updateDuty)
player:GetAttributeChangedSignal("Objective"):Connect(updateObjective)
player:GetAttributeChangedSignal("Notice"):Connect(updateNotice)

updateDuty()
updateObjective()
updateNotice()

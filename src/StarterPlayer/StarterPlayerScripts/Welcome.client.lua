local Players = game:GetService("Players")
local player = Players.LocalPlayer

local gui = Instance.new("ScreenGui")
gui.Name = "PoliceSimulatorHUD"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local banner = Instance.new("TextLabel")
banner.Name = "WelcomeBanner"
banner.AnchorPoint = Vector2.new(0.5, 0)
banner.Position = UDim2.new(0.5, 0, 0, 18)
banner.Size = UDim2.new(0.82, 0, 0, 54)
banner.BackgroundColor3 = Color3.fromRGB(18, 37, 59)
banner.BackgroundTransparency = 0.12
banner.BorderSizePixel = 0
banner.Text = "POLICE SIMULATOR  |  Visit the green patrol checkpoint to earn $100"
banner.TextColor3 = Color3.fromRGB(255, 255, 255)
banner.TextScaled = true
banner.Font = Enum.Font.GothamBold
banner.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 12)
corner.Parent = banner

-- Police Simulator starter world and patrol mission.
-- The map is generated at runtime so it can be built entirely from source files.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")

local oldWorld = Workspace:FindFirstChild("GeneratedPoliceCity")
if oldWorld then
    oldWorld:Destroy()
end

local world = Instance.new("Folder")
world.Name = "GeneratedPoliceCity"
world.Parent = Workspace

Lighting.ClockTime = 14
Lighting.Brightness = 2
Lighting.Ambient = Color3.fromRGB(125, 130, 145)
Workspace.FallenPartsDestroyHeight = -80

local function makePart(name, size, position, color, material, parent)
    local part = Instance.new("Part")
    part.Name = name
    part.Size = size
    part.Position = position
    part.Anchored = true
    part.TopSurface = Enum.SurfaceType.Smooth
    part.BottomSurface = Enum.SurfaceType.Smooth
    part.Color = color
    part.Material = material or Enum.Material.Concrete
    part.Parent = parent or world
    return part
end

local concrete = Color3.fromRGB(155, 158, 163)
local asphalt = Color3.fromRGB(48, 51, 58)
local blue = Color3.fromRGB(24, 66, 115)
local white = Color3.fromRGB(235, 239, 245)
local glass = Color3.fromRGB(115, 177, 205)

-- Ground and main road.
makePart("CityGround", Vector3.new(600, 2, 600), Vector3.new(0, -2, 0), Color3.fromRGB(79, 125, 75), Enum.Material.Grass)
makePart("MainRoad", Vector3.new(48, 0.4, 560), Vector3.new(0, -0.75, 0), asphalt, Enum.Material.Asphalt)

for z = -250, 250, 40 do
    makePart("RoadLine", Vector3.new(1, 0.12, 18), Vector3.new(0, -0.48, z), Color3.fromRGB(245, 220, 95), Enum.Material.Neon)
end

makePart("WestSidewalk", Vector3.new(8, 0.6, 560), Vector3.new(-28, -0.45, 0), concrete)
makePart("EastSidewalk", Vector3.new(8, 0.6, 560), Vector3.new(28, -0.45, 0), concrete)

-- Police station.
makePart("StationMain", Vector3.new(58, 28, 48), Vector3.new(-82, 13, 0), blue)
makePart("StationRoof", Vector3.new(62, 3, 52), Vector3.new(-82, 28.5, 0), Color3.fromRGB(35, 42, 52))
makePart("StationEntrance", Vector3.new(14, 18, 2), Vector3.new(-82, 8, 25), Color3.fromRGB(17, 42, 70))
makePart("StationDoor", Vector3.new(7, 12, 1), Vector3.new(-82, 6, 26.5), Color3.fromRGB(20, 25, 32), Enum.Material.Metal)

for x = -103, -61, 21 do
    makePart("StationWindow", Vector3.new(12, 8, 0.6), Vector3.new(x, 17, 24.5), glass, Enum.Material.Glass)
end

local sign = makePart("StationSign", Vector3.new(34, 6, 1), Vector3.new(-82, 25, 26), white, Enum.Material.SmoothPlastic)
local signGui = Instance.new("SurfaceGui")
signGui.Face = Enum.NormalId.Front
signGui.Parent = sign
local signText = Instance.new("TextLabel")
signText.Size = UDim2.fromScale(1, 1)
signText.BackgroundTransparency = 1
signText.Text = "POLICE DEPARTMENT"
signText.TextColor3 = blue
signText.TextScaled = true
signText.Font = Enum.Font.GothamBold
signText.Parent = signGui

-- A small parking area and simple city blocks.
makePart("StationParking", Vector3.new(72, 0.3, 48), Vector3.new(-82, -0.8, 55), asphalt, Enum.Material.Asphalt)
for x = -108, -56, 13 do
    makePart("ParkingLine", Vector3.new(0.35, 0.12, 18), Vector3.new(x, -0.58, 55), white, Enum.Material.Neon)
end

local buildings = {
    {Vector3.new(62, 34, 42), Vector3.new(92, 16, -100), Color3.fromRGB(154, 111, 83)},
    {Vector3.new(54, 46, 48), Vector3.new(-100, 22, -150), Color3.fromRGB(110, 125, 145)},
    {Vector3.new(62, 28, 42), Vector3.new(95, 13, 115), Color3.fromRGB(167, 151, 117)},
    {Vector3.new(48, 38, 48), Vector3.new(-100, 18, 150), Color3.fromRGB(123, 132, 145)}
}

for index, building in ipairs(buildings) do
    makePart("CityBuilding" .. index, building[1], building[2], building[3])
    makePart("BuildingRoof" .. index, Vector3.new(building[1].X + 2, 2, building[1].Z + 2), building[2] + Vector3.new(0, building[1].Y / 2 + 1, 0), Color3.fromRGB(45, 49, 56))
end

-- Spawn point in front of the station.
local spawn = Instance.new("SpawnLocation")
spawn.Name = "PoliceStationSpawn"
spawn.Size = Vector3.new(10, 1, 10)
spawn.Position = Vector3.new(-82, 0.2, 34)
spawn.Anchored = true
spawn.Neutral = true
spawn.AllowTeamChangeOnTouch = false
spawn.Color = Color3.fromRGB(70, 160, 95)
spawn.Parent = world

-- Patrol checkpoint mission.
local checkpoint = makePart(
    "PatrolCheckpoint",
    Vector3.new(12, 1, 12),
    Vector3.new(0, 0, 210),
    Color3.fromRGB(50, 180, 95),
    Enum.Material.Neon
)

local prompt = Instance.new("ProximityPrompt")
prompt.ActionText = "Complete patrol"
prompt.ObjectText = "Patrol checkpoint"
prompt.HoldDuration = 1
prompt.MaxActivationDistance = 12
prompt.RequiresLineOfSight = false
prompt.Parent = checkpoint

local billboard = Instance.new("BillboardGui")
billboard.Size = UDim2.fromOffset(220, 48)
billboard.StudsOffset = Vector3.new(0, 5, 0)
billboard.AlwaysOnTop = true
billboard.Parent = checkpoint

local label = Instance.new("TextLabel")
label.Size = UDim2.fromScale(1, 1)
label.BackgroundColor3 = Color3.fromRGB(20, 35, 50)
label.BackgroundTransparency = 0.15
label.TextColor3 = white
label.Text = "PATROL CHECKPOINT  •  +$100"
label.TextScaled = true
label.Font = Enum.Font.GothamBold
label.Parent = billboard

local lastClaim = {}

Players.PlayerAdded:Connect(function(player)
    local leaderstats = Instance.new("Folder")
    leaderstats.Name = "leaderstats"
    leaderstats.Parent = player

    local cash = Instance.new("IntValue")
    cash.Name = "Cash"
    cash.Value = 500
    cash.Parent = leaderstats

    local patrols = Instance.new("IntValue")
    patrols.Name = "Patrols"
    patrols.Value = 0
    patrols.Parent = leaderstats
end)

Players.PlayerRemoving:Connect(function(player)
    lastClaim[player.UserId] = nil
end)

prompt.Triggered:Connect(function(player)
    local now = os.clock()
    if lastClaim[player.UserId] and now - lastClaim[player.UserId] < 30 then
        return
    end

    local stats = player:FindFirstChild("leaderstats")
    if not stats then
        return
    end

    local cash = stats:FindFirstChild("Cash")
    local patrols = stats:FindFirstChild("Patrols")
    if not cash or not patrols then
        return
    end

    lastClaim[player.UserId] = now
    cash.Value += 100
    patrols.Value += 1
end)

print("Police Simulator starter world loaded.")

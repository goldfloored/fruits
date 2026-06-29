--!strict
-- FruitSpawnService.luau  ->  ServerScriptService.Server.services.FruitSpawnService
--
-- Floating fruit pickups around the world. It keeps Config.FruitSpawn.Population
-- orbs alive, each rolled by rarity; touching one adds that fruit to your
-- inventory (InventoryService.give) and uncollected orbs despawn on a timer.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Fruits = require(Shared:WaitForChild("data"):WaitForChild("Fruits"))

local InventoryService = require(script.Parent.InventoryService)

local FruitSpawnService = {}

local count = 0

local function folder(): Folder
	local f = Workspace:FindFirstChild("WorldFruits")
	if not f then
		f = Instance.new("Folder")
		f.Name = "WorldFruits"
		f.Parent = Workspace
	end
	return f :: Folder
end

-- A random floating point on a ring around the spawn pad.
local function spawnPos(): Vector3
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true) :: BasePart?
	local center = spawn and spawn.Position or Vector3.new(0, 5, 0)
	local angle = math.random() * math.pi * 2
	local dist = 20 + math.random() * 45
	return center + Vector3.new(math.cos(angle) * dist, 3.5, math.sin(angle) * dist)
end

-- Spawn one pickup (no-op if already at population).
local function spawnOne()
	if count >= Config.FruitSpawn.Population then
		return
	end
	local fruit = Fruits.roll()

	local orb = Instance.new("Part")
	orb.Name = "WorldFruit"
	orb.Shape = Enum.PartType.Ball
	orb.Size = Vector3.new(2.2, 2.2, 2.2)
	orb.Material = Enum.Material.Neon
	orb.Color = fruit.color
	orb.Anchored = true
	orb.CanCollide = false
	orb.CFrame = CFrame.new(spawnPos())

	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(150, 28)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 2, 0)
	billboard.AlwaysOnTop = true
	billboard.Parent = orb
	local tag = Instance.new("TextLabel")
	tag.Size = UDim2.fromScale(1, 1)
	tag.BackgroundTransparency = 1
	tag.Text = fruit.name
	tag.TextColor3 = Color3.fromRGB(240, 240, 240)
	tag.TextStrokeTransparency = 0.4
	tag.TextScaled = true
	tag.Font = Enum.Font.GothamBold
	tag.Parent = billboard

	orb.Parent = folder()
	count += 1

	-- Whichever happens first (collect / despawn) cleans up exactly once.
	local done = false
	local function finish()
		if done then
			return
		end
		done = true
		count -= 1
		if orb.Parent then
			orb:Destroy()
		end
	end

	orb.Touched:Connect(function(hit: BasePart)
		if done then
			return
		end
		local plr = Players:GetPlayerFromCharacter(hit.Parent)
		if plr then
			InventoryService.give(plr, fruit.id)
			finish()
		end
	end)
	task.delay(Config.FruitSpawn.DespawnAfter, finish)
end

function FruitSpawnService.start()
	task.spawn(function()
		while true do
			for _ = 1, Config.FruitSpawn.Population do
				spawnOne()
			end
			task.wait(Config.FruitSpawn.Interval)
		end
	end)
	print("[FruitSpawnService] started")
end

return FruitSpawnService

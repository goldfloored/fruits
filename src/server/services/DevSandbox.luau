--!strict
-- DevSandbox.luau  ->  ServerScriptService.Server.services.DevSandbox
--
-- TEMPORARY test scaffolding. It makes the slice playable before the systems
-- that will own these responsibilities are fully fleshed out:
--   * grants + equips the starter fruit and seeds Money on join  (real flow is
--     the dealer in Phase 4; this just bootstraps a test player)
--   * spawns a respawning training dummy to hit   (EnemyService = Phase 5)
-- Grants now route through the real Economy/Inventory services. All gated behind
-- Config.Dev. Delete this file (and its start() call) once Phases 4–5 land.

local Workspace = game:GetService("Workspace")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Fruits = require(Shared:WaitForChild("data"):WaitForChild("Fruits"))

local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)
local InventoryService = require(script.Parent.InventoryService)

local DevSandbox = {}

local DUMMY_NAME = "TrainingDummy"
local DUMMY_MAXHEALTH = 500
local DUMMY_SPAWN_OFFSET = 8 -- studs in front of the spawn pad
local DUMMY_FALLBACK_CFRAME = CFrame.new(0, 5, -18) -- used when there's no SpawnLocation

-- onProfileLoaded hook: own + equip the starter fruit through the real
-- inventory path and top Money up to StartingMoney so the dealer is testable.
local function seedPlayer(player: Player, profile: any)
	local starter = Fruits.StarterFruit
	InventoryService.give(player, starter)
	if not profile.EquippedFruit then
		InventoryService.equip(player, starter)
	end

	local money = Config.Currencies.Money
	local have = EconomyService.get(player, money)
	if have < Config.Dev.StartingMoney then
		EconomyService.grant(player, money, Config.Dev.StartingMoney - have)
	end

	-- Seed Luck so loot drops are visible while testing.
	profile.Stats.Luck = math.max(profile.Stats.Luck or 0, Config.Dev.StartingLuck)
end

-- Place the dummy a few studs in front of the player's spawn, resting on the
-- pad's top and facing back toward it. Falls back to a fixed spot near the
-- world origin if the place has no SpawnLocation.
local function dummyCFrame(): CFrame
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true) :: BasePart?
	if not spawn then
		return DUMMY_FALLBACK_CFRAME
	end
	local center = spawn.Position
	local topY = center.Y + spawn.Size.Y / 2 + 1 -- +1 = half the 2-stud-tall root
	local flatLook = spawn.CFrame.LookVector * Vector3.new(1, 0, 1)
	local dir = flatLook.Magnitude > 0 and flatLook.Unit or Vector3.new(0, 0, -1)
	local pos = Vector3.new(center.X, topY, center.Z) + dir * DUMMY_SPAWN_OFFSET
	return CFrame.lookAt(pos, Vector3.new(center.X, topY, center.Z))
end

local function buildDummy(base: CFrame): Model
	local model = Instance.new("Model")
	model.Name = DUMMY_NAME

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(2, 2, 1)
	root.Anchored = true
	root.CFrame = base
	root.Parent = model

	local torso = Instance.new("Part")
	torso.Name = "Torso"
	torso.Size = Vector3.new(2, 2, 1)
	torso.Anchored = true
	torso.BrickColor = BrickColor.new("Bright orange")
	torso.CFrame = base
	torso.Parent = model

	local head = Instance.new("Part")
	head.Name = "Head"
	head.Shape = Enum.PartType.Ball
	head.Size = Vector3.new(1.5, 1.5, 1.5)
	head.Anchored = true
	head.BrickColor = BrickColor.new("Bright yellow")
	head.CFrame = base * CFrame.new(0, 1.75, 0)
	head.Parent = model

	local humanoid = Instance.new("Humanoid")
	humanoid.MaxHealth = DUMMY_MAXHEALTH
	humanoid.Health = DUMMY_MAXHEALTH
	humanoid.Parent = model

	model.PrimaryPart = root
	return model
end

local function spawnDummy()
	local existing = Workspace:FindFirstChild(DUMMY_NAME)
	if existing then
		existing:Destroy()
	end

	local model = buildDummy(dummyCFrame())
	model.Parent = Workspace

	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.Died:Connect(function()
		task.wait(3)
		spawnDummy()
	end)
end

function DevSandbox.start()
	if Config.Dev.GrantStarterFruit then
		DataService.onProfileLoaded(seedPlayer)
	end
	if Config.Dev.SpawnTrainingDummy then
		spawnDummy()
	end
	print("[DevSandbox] started (Phase 2–4 test scaffolding)")
end

return DevSandbox

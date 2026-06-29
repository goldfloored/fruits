--!strict
-- WeaponService.luau  ->  ServerScriptService.Server.services.WeaponService
--
-- The basic-attack (M1) path and the visible starting weapon. It attaches a Rod
-- to each character and, on a BasicAttack request, validates (alive + cooldown +
-- sane aim) and routes the equipped weapon's swing through CombatService — the
-- same damage pipeline fruit moves use, just on the Melee scaling track.

local Players = game:GetService("Players")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Weapons = require(Shared:WaitForChild("data"):WaitForChild("Weapons"))

local DataService = require(script.Parent.DataService)
local CombatService = require(script.Parent.CombatService)

local WeaponService = {}

-- userId -> os.clock() when the next swing is allowed (server-authoritative).
local lastSwing: { [number]: number } = {}

-- Attach a visible rod to the character's right hand (R15 RightHand / R6 arm).
local function giveRod(char: Model)
	if char:FindFirstChild("RodModel") then
		return
	end
	local hand = char:FindFirstChild("RightHand") or char:FindFirstChild("Right Arm")
	if not hand then
		return
	end
	local rod = Instance.new("Part")
	rod.Name = "RodModel"
	rod.Size = Vector3.new(0.25, 3.6, 0.25)
	rod.Material = Enum.Material.Wood
	rod.BrickColor = BrickColor.new("Reddish brown")
	rod.CanCollide = false
	rod.Massless = true
	rod.CFrame = (hand :: BasePart).CFrame * CFrame.new(0, -1.6, -0.2)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = hand :: BasePart
	weld.Part1 = rod
	weld.Parent = rod
	rod.Parent = char
end

-- Give the rod on spawn (and now, if already spawned).
local function hookCharacter(player: Player)
	local function onChar(char: Model)
		task.wait(0.3) -- let the limbs replicate in
		giveRod(char)
	end
	if player.Character then
		task.spawn(onChar, player.Character)
	end
	player.CharacterAdded:Connect(onChar)
end

-- Validate + resolve a basic attack into a CombatService swing.
local function onBasicAttack(player: Player, payload: any)
	if type(payload) ~= "table" or typeof(payload.aimCFrame) ~= "CFrame" then
		return
	end
	local profile = DataService.get(player)
	if not profile then
		return
	end
	local char = player.Character
	local humanoid = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not (humanoid and humanoid.Health > 0 and root) then
		return
	end

	local weaponId = (profile.Equipment and profile.Equipment.Weapon) or Weapons.Starter
	local weapon = Weapons.get(weaponId)
	if not weapon then
		return
	end
	local move = weapon.basic

	local now = os.clock()
	local readyAt = lastSwing[player.UserId]
	if readyAt and now < readyAt then
		return
	end
	if (payload.aimCFrame.Position - root.Position).Magnitude > Config.Combat.MaxAimDistance then
		return
	end
	lastSwing[player.UserId] = now + move.cooldown

	CombatService.applyMove(player, move, payload.aimCFrame)
end

function WeaponService.start()
	local basic = Remotes.get("BasicAttack") :: RemoteEvent
	basic.OnServerEvent:Connect(onBasicAttack)

	Players.PlayerAdded:Connect(hookCharacter)
	for _, player in ipairs(Players:GetPlayers()) do
		hookCharacter(player)
	end

	Players.PlayerRemoving:Connect(function(player)
		lastSwing[player.UserId] = nil
	end)

	print("[WeaponService] started")
end

return WeaponService

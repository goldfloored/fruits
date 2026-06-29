--!strict
-- InputController.luau  ->  StarterPlayerScripts.Client.controllers.InputController
--
-- Turns input into combat requests. Fruit ability keys (Z/X/C/F) fire the move
-- in that slot on the EQUIPPED fruit (read from InventoryController, not the
-- starter). The primary action (M1 / gamepad R2 / a mobile touch button, bound
-- via ContextActionService so it works on every platform) swings the equipped
-- weapon as a basic attack. The server re-validates everything.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local Workspace = game:GetService("Workspace")
local Debris = game:GetService("Debris")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Fruits = require(Shared:WaitForChild("data"):WaitForChild("Fruits"))
local Weapons = require(Shared:WaitForChild("data"):WaitForChild("Weapons"))
local Ability = require(Shared:WaitForChild("types"):WaitForChild("Ability"))

local AbilityController = require(script.Parent:WaitForChild("AbilityController"))
local InventoryController = require(script.Parent:WaitForChild("InventoryController"))

type Move = Ability.Move

local LocalPlayer = Players.LocalPlayer

local InputController = {}

-- Fruit ability slots and the keys that fire them.
local SLOT_KEYS: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.Z] = "Z",
	[Enum.KeyCode.X] = "X",
	[Enum.KeyCode.C] = "C",
	[Enum.KeyCode.F] = "F",
}

-- The fruit the player actually has equipped (nil if none). This is the fix for
-- the old bug of always resolving the starter fruit's move.
local function equippedFruitId(): string?
	local eq = InventoryController.getEquipped()
	return (type(eq) == "string") and eq or nil
end

-- The equipped weapon id, defaulting to the starter Rod.
local function equippedWeaponId(): string
	local gear = InventoryController.getEquipment()
	local w = gear and gear.Weapon
	return (type(w) == "string") and w or Weapons.Starter
end

-- Build the aim CFrame: a point toward the mouse, clamped to `range` studs.
local function aimToward(range: number): CFrame?
	local char = LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return nil
	end
	local mouse = LocalPlayer:GetMouse()
	local origin = root.Position
	local offset = mouse.Hit.Position - origin
	local dist = math.min(offset.Magnitude, range)
	local dir = offset.Magnitude > 0 and offset.Unit or root.CFrame.LookVector
	local point = origin + dir * dist
	return CFrame.lookAt(point, point + dir)
end

-- A quick swing flourish at the strike point.
local function playSwing(position: Vector3)
	local fx = Instance.new("Part")
	fx.Shape = Enum.PartType.Ball
	fx.Material = Enum.Material.Neon
	fx.Color = Color3.fromRGB(220, 230, 255)
	fx.Transparency = 0.3
	fx.Size = Vector3.new(7, 7, 7)
	fx.Anchored = true
	fx.CanCollide = false
	fx.CFrame = CFrame.new(position)
	fx.Parent = Workspace
	Debris:AddItem(fx, 0.2)
end

local basicReadyAt = 0

-- Primary-action handler: swing the equipped weapon. Bound via
-- ContextActionService so M1, gamepad R2, and a mobile touch button all hit it.
local function onBasicAttack(_actionName: string, inputState: Enum.UserInputState): Enum.ContextActionResult
	if inputState ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end
	local weapon = Weapons.get(equippedWeaponId())
	if not weapon then
		return Enum.ContextActionResult.Pass
	end
	local move = weapon.basic
	local now = os.clock()
	if now < basicReadyAt then
		return Enum.ContextActionResult.Pass
	end
	basicReadyAt = now + move.cooldown

	local aim = aimToward(move.range)
	if aim then
		playSwing(aim.Position)
		local req = Remotes.get("BasicAttack") :: RemoteEvent
		req:FireServer({ aimCFrame = aim, timestamp = Workspace:GetServerTimeNow() })
	end
	return Enum.ContextActionResult.Pass
end

function InputController.start()
	-- Fruit ability keys (Z/X/C/F) -> the equipped fruit's move in that slot.
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed then
			return
		end
		local slot = SLOT_KEYS[input.KeyCode]
		if not slot then
			return
		end
		local fruitId = equippedFruitId()
		if not fruitId then
			return
		end
		local move = Fruits.getMoveBySlot(fruitId, slot)
		if not move then
			return
		end
		local aim = aimToward(move.range)
		if aim then
			AbilityController.request(move, aim)
		end
	end)

	-- Basic attack on the primary action across PC / mobile / gamepad.
	ContextActionService:BindAction("BasicAttack", onBasicAttack, true, Enum.UserInputType.MouseButton1, Enum.KeyCode.ButtonR2)
	ContextActionService:SetTitle("BasicAttack", "Attack")
	ContextActionService:SetPosition("BasicAttack", UDim2.new(1, -130, 1, -130))

	print("[InputController] started")
end

return InputController

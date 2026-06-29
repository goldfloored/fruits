--!strict
-- AbilityController.luau  ->  StarterPlayerScripts.Client.controllers.AbilityController
--
-- Client side of the combat pipeline. It owns the "feel": when the local player
-- triggers a move it plays an instant cosmetic effect and fires AbilityRequest;
-- it never decides whether the move actually lands (the server owns truth). It
-- also reacts to server broadcasts — AbilityFired (other players' VFX) and
-- DamageDealt (hit feedback).

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local Debris = game:GetService("Debris")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Ability = require(Shared:WaitForChild("types"):WaitForChild("Ability"))

type Move = Ability.Move

local LocalPlayer = Players.LocalPlayer

local AbilityController = {}

-- Local-only cooldowns so the client feels responsive and doesn't spam the
-- server. The server enforces the real cooldown regardless of this.
local localCooldowns: { [string]: number } = {}

-- Minimal placeholder VFX: a short-lived neon ball at the cast point. Real
-- per-move modules (keyed by move.vfxModule) plug in here later.
local function playVfx(position: Vector3)
	local fx = Instance.new("Part")
	fx.Shape = Enum.PartType.Ball
	fx.Material = Enum.Material.Neon
	fx.Color = Color3.fromRGB(255, 140, 40)
	fx.Size = Vector3.new(6, 6, 6)
	fx.Anchored = true
	fx.CanCollide = false
	fx.CFrame = CFrame.new(position)
	fx.Parent = Workspace
	Debris:AddItem(fx, 0.3)
end

-- Fire a move at an aim point. Returns false if the local cooldown blocked it.
function AbilityController.request(move: Move, aimCFrame: CFrame): boolean
	local now = os.clock()
	local readyAt = localCooldowns[move.id]
	if readyAt and now < readyAt then
		return false
	end
	localCooldowns[move.id] = now + move.cooldown

	playVfx(aimCFrame.Position)

	local request = Remotes.get("AbilityRequest") :: RemoteEvent
	request:FireServer({
		moveId = move.id,
		aimCFrame = aimCFrame,
		timestamp = Workspace:GetServerTimeNow(),
	})
	return true
end

function AbilityController.start()
	local fired = Remotes.get("AbilityFired") :: RemoteEvent
	fired.OnClientEvent:Connect(function(data: any)
		-- We already played our own VFX locally on press; only render others'.
		if type(data) ~= "table" or data.userId == LocalPlayer.UserId then
			return
		end
		if typeof(data.origin) == "CFrame" then
			playVfx(data.origin.Position)
		end
	end)

	local damageDealt = Remotes.get("DamageDealt") :: RemoteEvent
	damageDealt.OnClientEvent:Connect(function(data: any)
		-- Phase 2: just log it. A HUDController will render floating numbers
		-- from this same event later.
		if type(data) == "table" then
			print(("[hit] %d%s"):format(data.amount, data.isCrit and " CRIT!" or ""))
		end
	end)

	print("[AbilityController] started")
end

return AbilityController

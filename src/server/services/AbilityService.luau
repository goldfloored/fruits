--!strict
-- AbilityService.luau  ->  ServerScriptService.Server.services.AbilityService
--
-- The gate in front of CombatService. Turns a raw AbilityRequest from a client
-- into a validated, server-authoritative move. EVERY check lives here; if any
-- fails the request is dropped SILENTLY (no feedback = no information leaked to
-- exploiters). Only after all checks pass does it commit costs, call
-- CombatService.applyMove, award mastery for what landed, and broadcast
-- AbilityFired for everyone else's VFX.

local Players = game:GetService("Players")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Fruits = require(Shared:WaitForChild("data"):WaitForChild("Fruits"))

local DataService = require(script.Parent.DataService)
local CombatService = require(script.Parent.CombatService)
local MasteryService = require(script.Parent.MasteryService)

local AbilityService = {}

-- Per-player runtime combat state (never persisted). Cleared on leave.
type CombatState = {
	stamina: number,
	staminaUpdated: number,          -- os.clock() of last stamina recompute
	cooldowns: { [string]: number }, -- moveId -> os.clock() when it may fire again
}
local state: { [number]: CombatState } = {}

local function getState(player: Player): CombatState
	local s = state[player.UserId]
	if not s then
		s = { stamina = Config.BaseStamina, staminaUpdated = os.clock(), cooldowns = {} }
		state[player.UserId] = s
	end
	return s
end

-- Lazily regenerate stamina from elapsed time, capped at BaseStamina.
local function currentStamina(s: CombatState): number
	local now = os.clock()
	local regen = (now - s.staminaUpdated) * Config.StaminaRegenPerSecond
	s.stamina = math.min(Config.BaseStamina, s.stamina + regen)
	s.staminaUpdated = now
	return s.stamina
end

local function aliveRoot(player: Player): BasePart?
	local char = player.Character
	if not char then
		return nil
	end
	local humanoid = char:FindFirstChildOfClass("Humanoid")
	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if humanoid and humanoid.Health > 0 and root then
		return root
	end
	return nil
end

local function onRequest(player: Player, payload: any)
	-- 1. Shape. Reject anything that isn't the {moveId, aimCFrame, ...} contract.
	if type(payload) ~= "table" then return end
	local moveId = payload.moveId
	local aimCFrame = payload.aimCFrame
	if type(moveId) ~= "string" or typeof(aimCFrame) ~= "CFrame" then return end

	-- 2. Profile loaded?
	local profile = DataService.get(player)
	if not profile then return end

	-- 3. Caster alive?
	local root = aliveRoot(player)
	if not root then return end

	-- 4. Ownership + equip: the move must belong to the fruit the player has
	--    EQUIPPED, and they must OWN it. This is the core anti-exploit check —
	--    you cannot fire a move from a fruit you don't have.
	local fruitId = profile.EquippedFruit
	if not fruitId or not profile.OwnedFruits[fruitId] then return end
	local move = Fruits.getMove(fruitId, moveId)
	if not move then return end

	-- 5. Mastery gate. Mastery now accrues per landed hit (MasteryService);
	--    starter moves are masteryReq 0 so they always pass, while higher moves
	--    open up as the fruit's mastery climbs.
	local mastery = profile.Mastery[fruitId] or 0
	if mastery < move.masteryReq then return end

	-- 6. Sane aim: the targeted point can't be miles from the caster.
	if (aimCFrame.Position - root.Position).Magnitude > Config.Combat.MaxAimDistance then return end

	local s = getState(player)

	-- 7. Server-side cooldown (authoritative; the client's local cooldown is
	--    only for feel and its timestamp is never trusted).
	local now = os.clock()
	local readyAt = s.cooldowns[moveId]
	if readyAt and now < readyAt then return end

	-- 8. Stamina.
	if currentStamina(s) < move.staminaCost then return end

	-- All checks passed — commit the costs, then resolve damage.
	s.stamina -= move.staminaCost
	s.cooldowns[moveId] = now + move.cooldown

	-- Resolve damage, then award fruit mastery for what actually landed
	-- (Phase 3). Mastery persists on the profile and gates higher moves.
	local hits, kills = CombatService.applyMove(player, move, aimCFrame)
	if hits > 0 then
		MasteryService.award(player, fruitId, hits * Config.Mastery.GainPerHit + kills * Config.Mastery.GainPerKill)
	end

	-- Broadcast to OTHER clients so they can play this move's VFX on the caster.
	local fired = Remotes.get("AbilityFired") :: RemoteEvent
	for _, other in ipairs(Players:GetPlayers()) do
		if other ~= player then
			fired:FireClient(other, {
				userId = player.UserId,
				moveId = moveId,
				origin = aimCFrame,
			})
		end
	end
end

function AbilityService.start()
	local request = Remotes.get("AbilityRequest") :: RemoteEvent
	request.OnServerEvent:Connect(onRequest)

	Players.PlayerRemoving:Connect(function(player)
		state[player.UserId] = nil
	end)

	print("[AbilityService] started")
end

return AbilityService

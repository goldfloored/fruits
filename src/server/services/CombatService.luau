--!strict
-- CombatService.luau  ->  ServerScriptService.Server.services.CombatService
--
-- THE damage pipeline. Every source of damage — fruit, sword, fist — resolves
-- its hitbox and applies damage HERE, so balance, scaling, crits, and (later)
-- PvP/faction rules live in exactly one place. AbilityService calls applyMove
-- AFTER it has validated the request; CombatService trusts that validation and
-- focuses on "who got hit, for how much."

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Ability = require(Shared:WaitForChild("types"):WaitForChild("Ability"))
local Skills = require(Shared:WaitForChild("data"):WaitForChild("Skills"))

local DataService = require(script.Parent.DataService)
local FactionService = require(script.Parent.FactionService)

type Move = Ability.Move

local CombatService = {}

local rng = Random.new()

-- Turn a player's allocated stat points (in the move's scaling track) into a
-- damage multiplier. When StatService lands it can own this; until then the
-- profile's raw Stats are the source of truth.
local function statMultiplier(profile: any, scaling: string): number
	if not profile or not profile.Stats then
		return 1
	end
	-- allocated points + any passive bonus from unlocked skill-tree nodes
	local points = (profile.Stats[scaling] or 0) + Skills.statBonus(profile, scaling)
	return 1 + points * Config.Combat.StatPerPoint
end

-- Phase 7 PvP gate. A player target is only valid if PvP is allowed between the
-- two: same chosen faction = allies (no friendly fire), and nobody can be hit
-- while either side stands in the dealer/spawn safe zone. NPCs are always valid.
local safeCenter: Vector3? = nil
local function inSafeZone(pos: Vector3): boolean
	if not safeCenter then
		local dealer = Workspace:FindFirstChild("FruitDealer")
		if dealer and dealer:IsA("Model") and dealer.PrimaryPart then
			safeCenter = dealer.PrimaryPart.Position
		end
	end
	if not safeCenter then
		return false
	end
	local c = safeCenter :: Vector3
	local dx, dz = pos.X - c.X, pos.Z - c.Z
	return dx * dx + dz * dz <= Config.SafeZone.Radius * Config.SafeZone.Radius
end

local function canPvP(attacker: Player, victim: Player): boolean
	local ap = DataService.get(attacker)
	local vp = DataService.get(victim)
	if not ap or not vp then
		return false
	end
	-- allies: same chosen faction -> no friendly fire
	if ap.Faction and vp.Faction and ap.Faction == vp.Faction then
		return false
	end
	-- safe zone: nobody fights if either side is inside it
	local ac, vc = attacker.Character, victim.Character
	local ar = ac and ac:FindFirstChild("HumanoidRootPart") :: BasePart?
	local vr = vc and vc:FindFirstChild("HumanoidRootPart") :: BasePart?
	if (ar and inSafeZone((ar :: BasePart).Position)) or (vr and inSafeZone((vr :: BasePart).Position)) then
		return false
	end
	return true
end

-- Collect the living Humanoids a move's hitbox overlaps, excluding the caster.
local function resolveHitbox(attacker: Player, move: Move, aimCFrame: CFrame): { Humanoid }
	local found: { Humanoid } = {}
	local seen: { [Humanoid]: boolean } = {}

	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	if attacker.Character then
		params.FilterDescendantsInstances = { attacker.Character }
	end

	local parts: { Instance }
	if move.hitbox == "sphere" then
		parts = Workspace:GetPartBoundsInRadius(aimCFrame.Position, move.radius or 6, params)
	elseif move.hitbox == "raycast" then
		-- Thin forward beam from the aim origin along its facing.
		local rayParams = RaycastParams.new()
		rayParams.FilterType = Enum.RaycastFilterType.Exclude
		if attacker.Character then
			rayParams.FilterDescendantsInstances = { attacker.Character }
		end
		local result = Workspace:Raycast(aimCFrame.Position, aimCFrame.LookVector * move.range, rayParams)
		parts = result and { result.Instance } or {}
	else
		-- cone / projectile not implemented yet — fall back to a sphere at the
		-- aim point so a new hitbox type fails safe rather than dealing nothing.
		warn(("[CombatService] hitbox '%s' not implemented; sphere fallback"):format(move.hitbox))
		parts = Workspace:GetPartBoundsInRadius(aimCFrame.Position, move.radius or 6, params)
	end

	for _, part in ipairs(parts) do
		local model = part:FindFirstAncestorOfClass("Model")
		local humanoid = model and model:FindFirstChildOfClass("Humanoid")
		if humanoid and not seen[humanoid] and humanoid.Health > 0 then
			seen[humanoid] = true
			-- a player target must pass the PvP gate; NPCs always count
			local victimPlayer = Players:GetPlayerFromCharacter(model :: any)
			if not (victimPlayer and not canPvP(attacker, victimPlayer)) then
				table.insert(found, humanoid)
			end
		end
	end

	return found
end

-- Apply a validated move from `attacker`, aimed at `aimCFrame`. Returns how many
-- targets were hit and how many of those were killing blows, so the caller
-- (AbilityService) can award mastery for landing / finishing. Ownership /
-- mastery / cooldown / stamina are already checked by the caller.
function CombatService.applyMove(attacker: Player, move: Move, aimCFrame: CFrame): (number, number)
	local profile = DataService.get(attacker)
	local mult = statMultiplier(profile, move.scaling)
	-- Awakened fruits hit harder (Phase 6).
	if move.scaling == "Fruit" and profile and profile.EquippedFruit
		and profile.AwakenedFruits and profile.AwakenedFruits[profile.EquippedFruit] then
		mult *= Config.Awakening.DamageMult
	end
	local damageDealt = Remotes.get("DamageDealt") :: RemoteEvent

	local humanoids = resolveHitbox(attacker, move, aimCFrame)
	local kills = 0
	for _, humanoid in ipairs(humanoids) do
		local isCrit = rng:NextNumber() < Config.Combat.CritChance
		local amount = move.damage * mult * (isCrit and Config.Combat.CritMultiplier or 1)
		amount = math.floor(amount + 0.5)

		local aliveBefore = humanoid.Health > 0
		humanoid:TakeDamage(amount)
		humanoid:SetAttribute("LastAttacker", attacker.UserId) -- kill credit (EnemyService)
		local victimPlayer = Players:GetPlayerFromCharacter(humanoid.Parent :: any)
		if aliveBefore and humanoid.Health <= 0 then
			kills += 1
			-- a PvP kill claims the victim's bounty + raises the killer's own notoriety
			if victimPlayer then
				FactionService.onPvpKill(attacker, victimPlayer)
			end
		end

		-- Tell the attacker so they can render a hit number. targetId is the
		-- victim's UserId when it's a player, else 0 (NPC / dummy).
		damageDealt:FireClient(attacker, {
			targetId = victimPlayer and victimPlayer.UserId or 0,
			amount = amount,
			isCrit = isCrit,
		})
	end

	return #humanoids, kills
end

function CombatService.start()
	print("[CombatService] started")
end

return CombatService

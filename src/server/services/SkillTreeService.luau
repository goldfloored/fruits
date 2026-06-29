--!strict
-- SkillTreeService.luau  ->  ServerScriptService.Server.services.SkillTreeService
--
-- Owns the skill tree: validates unlock REQUIREMENTS (cost + every prerequisite
-- edge taken) and records taken nodes on the profile. Effects are applied LIVE by
-- readers (CombatService stat bonus, StatService XP multiplier) via
-- Skills.statBonus / Skills.xpMult, so nothing is baked into Stats and a rebirth
-- can't desync them. The client unlocks by firing the UnlockSkill remote, which
-- the server re-validates here — the client is never trusted.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Skills = require(Shared:WaitForChild("data"):WaitForChild("Skills"))

local DataService = require(script.Parent.DataService)

local SkillTreeService = {}

-- Push skill points + the unlocked set to the client (+ mirror points on an attr).
local function push(player: Player, profile: any)
	local update = Remotes.get("SkillTreeUpdate") :: RemoteEvent
	update:FireClient(player, { points = profile.SkillPoints, unlocked = profile.UnlockedSkills })
	player:SetAttribute("SkillPoints", profile.SkillPoints)
end

-- Grant skill points (called on level-up and rebirth), then refresh the client.
function SkillTreeService.grantPoints(player: Player, n: number)
	local profile = DataService.get(player)
	if not profile or n <= 0 then
		return
	end
	profile.SkillPoints += n
	push(player, profile)
end

-- Attempt to unlock a node: it must exist, be un-taken, have EVERY prerequisite
-- already taken, and be affordable. Returns ok, reason.
function SkillTreeService.unlock(player: Player, skillId: string): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "no_profile"
	end
	local node = Skills.get(skillId)
	if not node then
		return false, "bad_skill"
	end
	if profile.UnlockedSkills[skillId] then
		return false, "already_unlocked"
	end
	for _, req in ipairs(node.requires) do
		if not profile.UnlockedSkills[req] then
			return false, "needs_prereq"
		end
	end
	if profile.SkillPoints < node.cost then
		return false, "needs_points"
	end
	profile.SkillPoints -= node.cost
	profile.UnlockedSkills[skillId] = true
	push(player, profile)
	return true, "ok"
end

function SkillTreeService.start()
	local unlock = Remotes.get("UnlockSkill") :: RemoteFunction
	unlock.OnServerInvoke = function(player, skillId)
		if type(skillId) ~= "string" then
			return false, "bad_request"
		end
		return SkillTreeService.unlock(player, skillId)
	end

	DataService.onProfileLoaded(push)
	print("[SkillTreeService] started")
end

return SkillTreeService

--!strict
-- AchievementService.luau  ->  ServerScriptService.Server.services.AchievementService
--
-- Awards one-time achievements. It tracks earned state on the PROFILE first (the
-- source of truth + what persists), notifies the client, and — only as a
-- best-effort side effect — awards a matching Roblox badge via BadgeService,
-- wrapped in pcall and gated on UserHasBadgeAsync so we never error on a failed
-- call and never spam the API (we skip badges the player already owns / lacks).

local Players = game:GetService("Players")
local BadgeService = game:GetService("BadgeService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Achievements = require(Shared:WaitForChild("data"):WaitForChild("Achievements"))

local DataService = require(script.Parent.DataService)
local StatService = require(script.Parent.StatService)
local EnemyService = require(script.Parent.EnemyService)

local AchievementService = {}

-- Push the earned set (+ the just-unlocked id, if any) to the client.
local function push(player: Player, profile: any, justUnlocked: string?)
	local update = Remotes.get("AchievementUpdate") :: RemoteEvent
	update:FireClient(player, { unlocked = profile.Achievements, justUnlocked = justUnlocked })
end

-- Best-effort Roblox badge award: off-thread, pcall'd, and only if the player
-- doesn't already own it — so a failed/slow API call never blocks or spams.
local function awardBadge(player: Player, badgeId: number?)
	if not badgeId or badgeId <= 0 then
		return
	end
	task.spawn(function()
		local ok, has = pcall(function()
			return BadgeService:UserHasBadgeAsync(player.UserId, badgeId)
		end)
		if ok and not has then
			pcall(function()
				BadgeService:AwardBadge(player.UserId, badgeId)
			end)
		end
	end)
end

-- Grant an achievement once. Returns true if it was newly granted.
function AchievementService.grant(player: Player, id: string): boolean
	local profile = DataService.get(player)
	local def = Achievements.get(id)
	if not profile or not def or profile.Achievements[id] then
		return false
	end
	profile.Achievements[id] = true -- local state first (this is what persists)
	push(player, profile, id)
	local notify = Remotes.get("Notify") :: RemoteEvent
	notify:FireClient(player, { text = "Achievement: " .. def.name, color = Color3.fromRGB(255, 214, 120) })
	awardBadge(player, def.badgeId)
	return true
end

-- Re-evaluate every STATE-based achievement for a player (cheap; run on load and
-- after relevant changes like a kill or a level-up).
function AchievementService.recheck(player: Player)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	for _, def in ipairs(Achievements.defs) do
		if def.check and not profile.Achievements[def.id] and def.check(profile) then
			AchievementService.grant(player, def.id)
		end
	end
end

function AchievementService.start()
	-- On load: sync the earned set + re-check state-based achievements.
	DataService.onProfileLoaded(function(player, profile)
		push(player, profile, nil)
		AchievementService.recheck(player)
	end)

	-- Kills: count toward Kills + the kill milestones, then re-check state ones.
	EnemyService.onKill(function(player, _def)
		local profile = DataService.get(player)
		if not profile then
			return
		end
		profile.Kills = (profile.Kills or 0) + 1
		if profile.Kills == 1 then
			AchievementService.grant(player, "first_blood")
		end
		if profile.Kills >= 100 then
			AchievementService.grant(player, "centurion")
		end
		AchievementService.recheck(player)
	end)

	-- Level-ups: re-check level-gated achievements (e.g. "veteran").
	StatService.onLevelUp(function(player, _level)
		AchievementService.recheck(player)
	end)

	print("[AchievementService] started")
end

return AchievementService

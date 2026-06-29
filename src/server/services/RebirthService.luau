--!strict
-- RebirthService.luau  ->  ServerScriptService.Server.services.RebirthService
--
-- Prestige. At Config.Rebirth.RequiredLevel a player may rebirth: their Level,
-- XP, and allocated Stats wipe (the cost), their rebirth count rises, and they
-- gain bonus skill points + a permanent, CAPPED XP multiplier. StatService.addXP
-- reads profile.Rebirths to apply that multiplier, so we don't couple the two
-- services. Everything is server-validated; the client only asks via the remote.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local DataService = require(script.Parent.DataService)
local StatService = require(script.Parent.StatService)
local SkillTreeService = require(script.Parent.SkillTreeService)
local AchievementService = require(script.Parent.AchievementService)

local RebirthService = {}

-- The capped XP multiplier a profile's rebirths currently grant (1.0 = none).
function RebirthService.multiplier(profile: any): number
	local bonus = math.clamp((profile.Rebirths or 0) * Config.Rebirth.XPBoostPerRebirth, 0, Config.Rebirth.MaxBoost)
	return 1 + bonus
end

-- Push rebirth state to the client (+ mirror the count on an attribute).
local function push(player: Player, profile: any)
	local update = Remotes.get("RebirthUpdate") :: RemoteEvent
	update:FireClient(player, { count = profile.Rebirths, multiplier = RebirthService.multiplier(profile) })
	player:SetAttribute("Rebirths", profile.Rebirths)
end

-- Attempt a rebirth. Returns ok, reason.
function RebirthService.rebirth(player: Player): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "no_profile"
	end
	if profile.Level < Config.Rebirth.RequiredLevel then
		return false, "needs_level"
	end

	-- Wipe level + XP + allocated stats (the prestige cost).
	profile.Level = 1
	profile.XP = 0
	profile.StatPoints = Config.StartingStatPoints
	for track in pairs(profile.Stats) do
		profile.Stats[track] = 0
	end
	profile.Rebirths += 1

	push(player, profile)
	StatService.sync(player) -- re-push the wiped level/xp/stats
	SkillTreeService.grantPoints(player, Config.Rebirth.SkillPointsPerRebirth)
	AchievementService.grant(player, "ascended")
	return true, "ok"
end

function RebirthService.start()
	local remote = Remotes.get("Rebirth") :: RemoteFunction
	remote.OnServerInvoke = function(player)
		return RebirthService.rebirth(player)
	end

	DataService.onProfileLoaded(push)
	print("[RebirthService] started")
end

return RebirthService

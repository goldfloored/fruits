--!strict
-- StatService.luau  ->  ServerScriptService.Server.services.StatService
--
-- Owns level / XP / stat points. Phase 5 uses it for kill XP and level-ups; it
-- pushes StatUpdate and mirrors Level / XP / StatPoints onto attributes for the
-- HUD. The XP curve and stat-per-level come from Config.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local Skills = require(Shared:WaitForChild("data"):WaitForChild("Skills"))

local DataService = require(script.Parent.DataService)
local SkillTreeService = require(script.Parent.SkillTreeService)

local StatService = {}

-- Listeners fired (player, newLevel) whenever a level is gained.
local levelUpListeners: { (player: Player, level: number) -> () } = {}

-- Subscribe to level-ups (AchievementService uses this).
function StatService.onLevelUp(fn: (player: Player, level: number) -> ())
	table.insert(levelUpListeners, fn)
end

-- Send the full stat snapshot + mirror key values onto attributes.
local function push(player: Player, profile: any)
	local update = Remotes.get("StatUpdate") :: RemoteEvent
	update:FireClient(player, {
		level = profile.Level, xp = profile.XP, stats = profile.Stats, currencies = profile.Currencies,
	})
	player:SetAttribute("Level", profile.Level)
	player:SetAttribute("XP", profile.XP)
	player:SetAttribute("XPNeeded", Config.xpForLevel(profile.Level))
	player:SetAttribute("StatPoints", profile.StatPoints)
end

-- Re-push the stat snapshot (used by RebirthService after a wipe).
function StatService.sync(player: Player)
	local profile = DataService.get(player)
	if profile then
		push(player, profile)
	end
end

-- Fire the level-up event: a client remote + a toast + any server listeners.
local function fireLevelUp(player: Player, level: number)
	local up = Remotes.get("LevelUp") :: RemoteEvent
	up:FireClient(player, { level = level })
	local notify = Remotes.get("Notify") :: RemoteEvent
	notify:FireClient(player, { text = "Level Up!  Lv " .. level, color = Color3.fromRGB(255, 214, 120) })
	for _, fn in ipairs(levelUpListeners) do
		task.spawn(fn, player, level)
	end
end

-- Current level for a player (1 if not loaded).
function StatService.getLevel(player: Player): number
	local profile = DataService.get(player)
	return profile and profile.Level or 1
end

-- Award XP, leveling up while the curve is met (each level grants stat points).
function StatService.addXP(player: Player, amount: number)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	-- XP multiplier = global × rebirth (capped) × skill bonuses. The rebirth count
	-- is read straight off the profile so this doesn't depend on RebirthService.
	local rebirthMult = 1 + math.clamp((profile.Rebirths or 0) * Config.Rebirth.XPBoostPerRebirth, 0, Config.Rebirth.MaxBoost)
	local mult = Config.Rewards.XPMult * rebirthMult * (1 + Skills.xpMult(profile))
	profile.XP += math.max(0, math.floor(amount * mult))
	local gained = 0
	while profile.Level < Config.LevelCap and profile.XP >= Config.xpForLevel(profile.Level) do
		profile.XP -= Config.xpForLevel(profile.Level)
		profile.Level += 1
		profile.StatPoints += Config.StatPointsPerLevel
		gained += 1
	end
	push(player, profile)
	if gained > 0 then
		-- each level also grants skill points + fires the level-up event
		SkillTreeService.grantPoints(player, gained * Config.Skills.PointsPerLevel)
		fireLevelUp(player, profile.Level)
	end
end

-- Spend a stat point on a track (Melee/Defense/Sword/Gun/Fruit/Luck).
function StatService.allocate(player: Player, stat: string)
	local profile = DataService.get(player)
	if not profile or not Config.Stats[stat] or profile.StatPoints <= 0 then
		return
	end
	profile.StatPoints -= 1
	profile.Stats[stat] = (profile.Stats[stat] or 0) + 1
	push(player, profile)
end

function StatService.start()
	DataService.onProfileLoaded(function(player, profile)
		push(player, profile)
	end)
	print("[StatService] started")
end

return StatService

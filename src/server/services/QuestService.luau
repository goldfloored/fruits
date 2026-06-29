--!strict
-- QuestService.luau  ->  ServerScriptService.Server.services.QuestService
--
-- Data-driven quests. It assigns the starter kill quest on join, counts monster
-- kills toward each active kill quest's goal (via EnemyService.onKill), pays out
-- XP + Money on completion, and pushes QuestUpdate for the tracker UI. Progress
-- lives on the profile (QuestProgress: questId -> {status, count}).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Quests = require(Shared:WaitForChild("data"):WaitForChild("Quests"))

local DataService = require(script.Parent.DataService)
local StatService = require(script.Parent.StatService)
local EconomyService = require(script.Parent.EconomyService)
local EnemyService = require(script.Parent.EnemyService)

local QuestService = {}

-- Send the player's quest list to their tracker.
local function push(player: Player, profile: any)
	local list = {}
	for id, prog in pairs(profile.QuestProgress) do
		local def = Quests.get(id)
		if def then
			table.insert(list, {
				id = id, title = def.title, progress = prog.count or 0, goal = def.goal,
				done = prog.status == "complete",
			})
		end
	end
	(Remotes.get("QuestUpdate") :: RemoteEvent):FireClient(player, { quests = list })
end

-- Give every fresh player the starter quest.
local function assignStarter(player: Player, profile: any)
	if not profile.QuestProgress[Quests.Starter] then
		profile.QuestProgress[Quests.Starter] = { status = "active", count = 0 }
	end
	push(player, profile)
end

-- Count a kill toward any active kill quest; pay out on completion.
local function onKill(player: Player, _enemyDef: any)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	local changed = false
	for id, prog in pairs(profile.QuestProgress) do
		local def = Quests.get(id)
		if def and def.kind == "kill" and prog.status == "active" then
			prog.count = (prog.count or 0) + 1
			changed = true
			if prog.count >= def.goal then
				prog.status = "complete"
				StatService.addXP(player, def.rewardXP)
				EconomyService.grant(player, Config.Currencies.Money, def.rewardMoney, "quest:" .. id)
			end
		end
	end
	if changed then
		push(player, profile)
	end
end

function QuestService.start()
	DataService.onProfileLoaded(assignStarter)
	EnemyService.onKill(onKill)
	print("[QuestService] started")
end

return QuestService

--!strict
-- init.server.luau  ->  ServerScriptService.Server  (Script)
-- Boots the game server. Requiring Remotes here builds the remote folder
-- before any client can ask for it.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local Remotes = require(Shared:WaitForChild("Remotes"))
local Config = require(Shared:WaitForChild("Config"))

print(("[Server] Fruit RPG booting — level cap %d"):format(Config.LevelCap))

print("[Server] Remotes online:", Remotes.get("AbilityRequest").Name)

-- Services are required here. DataService is required first because everything
-- reads from it, but it is *started* last (see bottom) so every consumer has
-- registered its onProfileLoaded hook before the first profile loads.
local DataService = require(script.services.DataService)

-- Phases 2–4. CombatService is the damage sink; MasteryService accrues from its
-- hits; Economy + Inventory own currency + fruits; the Dealer sells through
-- them; AbilityService gates client requests. Every service that hooks
-- onProfileLoaded is started before DataService (below) so none miss the load.
local CombatService = require(script.services.CombatService)
local MasteryService = require(script.services.MasteryService)
local StatService = require(script.services.StatService)
local EconomyService = require(script.services.EconomyService)
local InventoryService = require(script.services.InventoryService)
local DealerService = require(script.services.DealerService)
local WeaponService = require(script.services.WeaponService)
local EnemyService = require(script.services.EnemyService)
local FruitSpawnService = require(script.services.FruitSpawnService)
local QuestService = require(script.services.QuestService)
local AwakeningService = require(script.services.AwakeningService)
local RaidService = require(script.services.RaidService)
local AbilityService = require(script.services.AbilityService)
local TradeService = require(script.services.TradeService)
-- Meta systems: skills, rebirth, achievements/badges, unlockable areas, daily
-- rewards. (StatService already requires SkillTreeService for per-level skill
-- points + the skill XP bonus, so it loads regardless of order here.)
local SkillTreeService = require(script.services.SkillTreeService)
local AchievementService = require(script.services.AchievementService)
local RebirthService = require(script.services.RebirthService)
local AreaService = require(script.services.AreaService)
local DailyRewardService = require(script.services.DailyRewardService)
local MapService = require(script.services.MapService)
local FactionService = require(script.services.FactionService)
CombatService.start()
MasteryService.start()
StatService.start()
EconomyService.start()
InventoryService.start()
DealerService.start()
WeaponService.start()
EnemyService.start()
FruitSpawnService.start()
QuestService.start()
AwakeningService.start()
RaidService.start()
AbilityService.start()
TradeService.start()
SkillTreeService.start()
AchievementService.start()
RebirthService.start()
AreaService.start()
DailyRewardService.start()
MapService.start()
FactionService.start()

-- TEMP (Phase 2): grants the starter fruit on join + spawns a training dummy so
-- the pipeline is testable before Inventory (P4) and Enemies (P5). Remove with
-- DevSandbox once those land.
local DevSandbox = require(script.services.DevSandbox)
DevSandbox.start()

-- Start DataService last: all onProfileLoaded hooks above are now registered,
-- so a player present at boot (Studio Play Solo) won't miss them.
DataService.start()

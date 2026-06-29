--!strict
-- AwakeningService.luau  ->  ServerScriptService.Server.services.AwakeningService
--
-- Endgame fruit awakening: spend Fragments (earned from raids / Sea Beasts) to
-- permanently awaken an owned fruit once its mastery is high enough. Awakened
-- fruits hit harder — CombatService applies Config.Awakening.DamageMult to their
-- moves. State lives on the profile (AwakenedFruits: fruitId -> true).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Fruits = require(Shared:WaitForChild("data"):WaitForChild("Fruits"))

local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)
local InventoryService = require(script.Parent.InventoryService)

local AwakeningService = {}

-- Try to awaken a fruit the player owns. Returns ok, reason.
function AwakeningService.awaken(player: Player, fruitId: string): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "no_profile"
	end
	if not Fruits.get(fruitId) then
		return false, "bad_fruit"
	end
	if not profile.OwnedFruits[fruitId] then
		return false, "not_owned"
	end
	if profile.AwakenedFruits[fruitId] then
		return false, "already_awakened"
	end
	if (profile.Mastery[fruitId] or 0) < Config.Awakening.MasteryReq then
		return false, "needs_mastery"
	end
	if not EconomyService.spend(player, Config.Currencies.Fragments, Config.Awakening.FragmentCost, "awaken:" .. fruitId) then
		return false, "needs_fragments"
	end
	profile.AwakenedFruits[fruitId] = true
	InventoryService.sync(player)
	return true, "ok"
end

function AwakeningService.start()
	local remote = Remotes.get("AwakenFruit") :: RemoteFunction
	remote.OnServerInvoke = function(player, fruitId)
		if type(fruitId) ~= "string" then
			return false, "bad_request"
		end
		return AwakeningService.awaken(player, fruitId)
	end
	print("[AwakeningService] started")
end

return AwakeningService

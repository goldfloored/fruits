--!strict
-- MasteryService.luau  ->  ServerScriptService.Server.services.MasteryService
--
-- Owns fruit/weapon mastery: a 0..Config.Mastery.Max proficiency per item,
-- earned by landing hits with it. Mastery is the gate for a fruit's higher
-- moves (each Move's `masteryReq`), so this is what grows a freshly-eaten fruit
-- into a full kit. Values live on the player's profile (persisted by
-- DataService); this service mutates them, mirrors the current value onto a
-- replicated player attribute for easy UI binding, and notifies the client when
-- a move unlocks.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Fruits = require(Shared:WaitForChild("data"):WaitForChild("Fruits"))

local DataService = require(script.Parent.DataService)

local MasteryService = {}

-- Attribute name that mirrors mastery for an item (replicated to the owner so
-- the HUD can bind to it without extra remotes).
local function attrName(itemId: string): string
	return "Mastery_" .. itemId
end

-- Current mastery for an item on this player (0 if untouched / not loaded).
function MasteryService.get(player: Player, itemId: string): number
	local profile = DataService.get(player)
	if not profile then
		return 0
	end
	return profile.Mastery[itemId] or 0
end

-- The set of a fruit's move ids usable at a given mastery level. Used to detect
-- the instant a move crosses its masteryReq so the unlock can be flagged.
local function unlockedSet(fruitId: string, mastery: number): { [string]: boolean }
	local set = {}
	local fruit = Fruits.get(fruitId)
	if fruit then
		for _, move in pairs(fruit.moves) do
			if mastery >= move.masteryReq then
				set[move.id] = true
			end
		end
	end
	return set
end

-- Add mastery for an item: cap at Max, persist on the profile, mirror to the
-- player attribute, detect any move that just unlocked, and push a
-- MasteryUpdate to the owner.
function MasteryService.award(player: Player, itemId: string, amount: number)
	local profile = DataService.get(player)
	if not profile then
		return
	end

	local before = profile.Mastery[itemId] or 0
	if before >= Config.Mastery.Max then
		return
	end

	local after = math.min(Config.Mastery.Max, before + amount)
	profile.Mastery[itemId] = after
	player:SetAttribute(attrName(itemId), after)

	-- Flag the first move (if any) that became usable with this gain. No-op for
	-- today's single-move fruits (masteryReq 0), ready for multi-move kits.
	local wasUnlocked = unlockedSet(itemId, before)
	local unlockedMove: string? = nil
	for moveId in pairs(unlockedSet(itemId, after)) do
		if not wasUnlocked[moveId] then
			unlockedMove = moveId
			break
		end
	end

	local update = Remotes.get("MasteryUpdate") :: RemoteEvent
	update:FireClient(player, {
		itemId = itemId,
		mastery = after,
		unlockedMove = unlockedMove,
	})
end

function MasteryService.start()
	-- On join, mirror every known mastery value onto attributes and sync the
	-- equipped fruit to the client so the HUD starts correct.
	DataService.onProfileLoaded(function(player, profile)
		for itemId, value in pairs(profile.Mastery) do
			player:SetAttribute(attrName(itemId), value)
		end
		local fruitId = profile.EquippedFruit
		if fruitId then
			player:SetAttribute(attrName(fruitId), profile.Mastery[fruitId] or 0)
			local update = Remotes.get("MasteryUpdate") :: RemoteEvent
			update:FireClient(player, {
				itemId = fruitId,
				mastery = profile.Mastery[fruitId] or 0,
				unlockedMove = nil,
			})
		end
	end)

	print("[MasteryService] started")
end

return MasteryService

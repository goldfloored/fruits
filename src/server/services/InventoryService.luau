--!strict
-- InventoryService.luau  ->  ServerScriptService.Server.services.InventoryService
--
-- Owns which fruits a player has and which one is active. Model: OwnedFruits is
-- a SET — a dictionary { [fruitId] = true } of everything you possess (string
-- ids, never full objects), so ownership lookups are O(1). EquippedFruit points
-- at the single active one (the "eaten" fruit) and must be one you own — the
-- one-fruit-equipped rule. Equipping just re-points that pointer; nothing is
-- destroyed, so you can switch freely. State lives on the profile (persisted by
-- DataService) and is mirrored to the client via InventoryUpdate + attributes.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Fruits = require(Shared:WaitForChild("data"):WaitForChild("Fruits"))

local DataService = require(script.Parent.DataService)

local InventoryService = {}

-- Cap the looted-gear list so a long-lived profile can't grow toward the 4 MB
-- DataStore key limit; the oldest entries are dropped past this.
local MAX_LOOT = 250

-- Count the keys in a set/dictionary (Luau's # only measures the array part).
local function countKeys(t: { [any]: any }): number
	local n = 0
	for _ in pairs(t) do
		n += 1
	end
	return n
end

-- Send the player's owned set + equipped fruit to their client, and mirror the
-- equipped fruit + owned count onto replicated attributes for HUD binding.
local function push(player: Player, profile: any)
	local update = Remotes.get("InventoryUpdate") :: RemoteEvent
	update:FireClient(player, {
		owned = profile.OwnedFruits,             -- { [fruitId] = true }
		equipped = profile.EquippedFruit,
		equipment = profile.Equipment,           -- {Weapon, Shield}
		ownedEquipment = profile.OwnedEquipment, -- looted gear
		awakened = profile.AwakenedFruits,       -- fruitId -> true
	})
	player:SetAttribute("EquippedFruit", profile.EquippedFruit or "")
	player:SetAttribute("OwnedCount", countKeys(profile.OwnedFruits))
end

-- Does the player own this fruit?
function InventoryService.owns(player: Player, fruitId: string): boolean
	local profile = DataService.get(player)
	return profile ~= nil and profile.OwnedFruits[fruitId] == true
end

-- How many distinct fruits the player owns.
function InventoryService.count(player: Player): number
	local profile = DataService.get(player)
	return profile and countKeys(profile.OwnedFruits) or 0
end

-- Add a fruit to the player's inventory (dealer buy / drop / trade). No-op if
-- already owned or the id isn't a real fruit. Returns true if actually added.
function InventoryService.give(player: Player, fruitId: string): boolean
	local profile = DataService.get(player)
	if not profile or not Fruits.get(fruitId) then
		return false
	end
	if profile.OwnedFruits[fruitId] then
		return false
	end
	profile.OwnedFruits[fruitId] = true
	push(player, profile)
	return true
end

-- Remove a fruit from the player's inventory (traded away). If it was the active
-- ("eaten") fruit, that slot is cleared. Returns true if it was removed.
function InventoryService.remove(player: Player, fruitId: string): boolean
	local profile = DataService.get(player)
	if not profile or not profile.OwnedFruits[fruitId] then
		return false
	end
	profile.OwnedFruits[fruitId] = nil
	if profile.EquippedFruit == fruitId then
		profile.EquippedFruit = false
	end
	push(player, profile)
	return true
end

-- Equip (i.e. "eat" to activate) a fruit the player owns. The one-fruit rule is
-- just pointing EquippedFruit at it. Returns ok, reason.
function InventoryService.equip(player: Player, fruitId: string): (boolean, string?)
	local profile = DataService.get(player)
	if not profile then
		return false, "no_profile"
	end
	if not profile.OwnedFruits[fruitId] then
		return false, "not_owned"
	end
	profile.EquippedFruit = fruitId
	push(player, profile)
	return true, nil
end

-- Clear the active fruit.
function InventoryService.unequip(player: Player)
	local profile = DataService.get(player)
	if profile then
		profile.EquippedFruit = false
		push(player, profile)
	end
end

-- Append a looted item (e.g. {roll, rarity} from a monster drop) and re-push so
-- the Equipment tab's looted-gear list refreshes.
function InventoryService.addLoot(player: Player, item: any)
	local profile = DataService.get(player)
	if not profile then
		return
	end
	table.insert(profile.OwnedEquipment, item)
	-- keep the list bounded so the profile stays well under the 4 MB key limit
	while #profile.OwnedEquipment > MAX_LOOT do
		table.remove(profile.OwnedEquipment, 1)
	end
	push(player, profile)
end

-- Re-push the inventory (used after awakening, which lives in another service).
function InventoryService.sync(player: Player)
	local profile = DataService.get(player)
	if profile then
		push(player, profile)
	end
end

function InventoryService.start()
	-- Client asks to equip via the EquipFruit remote (server re-validates).
	local equipFruit = Remotes.get("EquipFruit") :: RemoteEvent
	equipFruit.OnServerEvent:Connect(function(player, fruitId)
		if type(fruitId) == "string" then
			InventoryService.equip(player, fruitId)
		end
	end)

	-- Sync inventory to each client as they load in.
	DataService.onProfileLoaded(function(player, profile)
		push(player, profile)
	end)

	print("[InventoryService] started")
end

return InventoryService

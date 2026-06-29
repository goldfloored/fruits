--!strict
-- InventoryController.luau  ->  StarterPlayerScripts.Client.controllers.InventoryController
--
-- Client cache + actions for Phase 4 economy/inventory/gear. It mirrors the
-- server's pushes (InventoryUpdate, CurrencyUpdate, DealerStock) into local
-- state, fires onChanged so the UI can refresh, and exposes the player actions:
-- equip a fruit and buy one from the dealer.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))

local InventoryController = {}

-- Latest server-pushed state.
local owned: { [string]: boolean } = {}
local equipped: string | false = false
local currencies: { [string]: number } = {}
local dealerStock: { any } = {}
local equipment: { [string]: any } = {} -- {Weapon, Shield}
local ownedEquipment: { any } = {}      -- looted gear
local awakened: { [string]: any } = {}  -- fruitId -> true

-- Callbacks fired whenever any cached state changes, so the UI can re-render.
local changedListeners: { () -> () } = {}

-- Register a callback fired on any inventory/currency/stock/gear change.
function InventoryController.onChanged(fn: () -> ())
	table.insert(changedListeners, fn)
end

local function fireChanged()
	for _, fn in ipairs(changedListeners) do
		task.spawn(fn)
	end
end

-- Fruits the local player owns.
function InventoryController.getOwned(): { [string]: boolean }
	return owned
end

-- The active ("eaten") fruit, or false if none.
function InventoryController.getEquipped(): string | false
	return equipped
end

-- Balance of a currency (Money / Fragments / Valor).
function InventoryController.getCurrency(name: string): number
	return currencies[name] or 0
end

-- The dealer's current stock list, as last pushed.
function InventoryController.getDealerStock(): { any }
	return dealerStock
end

-- The equipped gear slots: { Weapon = id|false, Shield = id|false }.
function InventoryController.getEquipment(): { [string]: any }
	return equipment
end

-- Equipment items looted from monsters (empty until drops exist).
function InventoryController.getOwnedEquipment(): { any }
	return ownedEquipment
end

-- Whether a fruit is awakened.
function InventoryController.isAwakened(fruitId: string): boolean
	return awakened[fruitId] == true
end

-- Ask the server to awaken a fruit (spends Fragments). Returns ok, reason.
function InventoryController.awaken(fruitId: string): (boolean, string)
	local remote = Remotes.get("AwakenFruit") :: RemoteFunction
	return remote:InvokeServer(fruitId)
end

-- Ask the server to equip a fruit we own (server re-validates).
function InventoryController.equip(fruitId: string)
	local equipFruit = Remotes.get("EquipFruit") :: RemoteEvent
	equipFruit:FireServer(fruitId)
end

-- Buy a fruit from a shop. Blocks on the server's answer; returns ok, reason.
function InventoryController.buy(shopId: string, itemId: string): (boolean, string)
	local buyItem = Remotes.get("BuyItem") :: RemoteFunction
	return buyItem:InvokeServer(shopId, itemId)
end

function InventoryController.start()
	local inv = Remotes.get("InventoryUpdate") :: RemoteEvent
	inv.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			owned = data.owned or {}
			equipped = data.equipped
			if type(data.equipment) == "table" then
				equipment = data.equipment
			end
			if type(data.ownedEquipment) == "table" then
				ownedEquipment = data.ownedEquipment
			end
			if type(data.awakened) == "table" then
				awakened = data.awakened
			end
			fireChanged()
		end
	end)

	local cur = Remotes.get("CurrencyUpdate") :: RemoteEvent
	cur.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			currencies = data
			fireChanged()
		end
	end)

	local dealer = Remotes.get("DealerStock") :: RemoteEvent
	dealer.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			dealerStock = data.stock or {}
			fireChanged()
		end
	end)

	print("[InventoryController] started")
end

return InventoryController

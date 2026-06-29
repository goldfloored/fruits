--!strict
-- init.client.luau  ->  StarterPlayer.StarterPlayerScripts.Client  (LocalScript)
-- Boots the local player's controllers.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")

local Remotes = require(Shared:WaitForChild("Remotes"))
local Config = require(Shared:WaitForChild("Config"))

print("[Client] Fruit RPG client booting")

-- Controllers live at script.controllers.<Name>.
-- AbilityController owns VFX + the server round-trip; InputController turns
-- keybinds into ability requests; MasteryController keeps mastery in sync.
local AbilityController = require(script.controllers.AbilityController)
local InputController = require(script.controllers.InputController)
local MasteryController = require(script.controllers.MasteryController)
local InventoryController = require(script.controllers.InventoryController)
local UIController = require(script.controllers.UIController)
local MapController = require(script.controllers.MapController)
local TradeController = require(script.controllers.TradeController)
local MetaController = require(script.controllers.MetaController)
local FactionController = require(script.controllers.FactionController)
AbilityController.start()
InputController.start()
MasteryController.start()
InventoryController.start()
-- UIController builds the HUD/windows; it reads InventoryController's cache, so
-- it starts after it.
UIController.start()
MapController.start()
TradeController.start()
MetaController.start()
FactionController.start()

local _ = Remotes, Config

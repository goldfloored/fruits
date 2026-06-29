--!strict
-- MasteryController.luau  ->  StarterPlayerScripts.Client.controllers.MasteryController
--
-- Keeps the local player's per-item mastery in reach for the HUD. The current
-- value lives on a replicated player attribute ("Mastery_<itemId>"), so reads
-- come straight off that; this controller additionally listens to MasteryUpdate
-- for the discrete "move unlocked" event, which an attribute can't convey.

local Players = game:GetService("Players")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))

local LocalPlayer = Players.LocalPlayer

local MasteryController = {}

-- Read the local player's mastery for an item straight off its replicated
-- attribute (0 if the server hasn't set it yet).
function MasteryController.get(itemId: string): number
	local v = LocalPlayer:GetAttribute("Mastery_" .. itemId)
	return (type(v) == "number") and v or 0
end

function MasteryController.start()
	local update = Remotes.get("MasteryUpdate") :: RemoteEvent
	update.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		if data.unlockedMove then
			print(("[Mastery] %s unlocked move %s!"):format(tostring(data.itemId), tostring(data.unlockedMove)))
		end
	end)

	print("[MasteryController] started")
end

return MasteryController

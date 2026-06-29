--!strict
-- RaidService.luau  ->  ServerScriptService.Server.services.RaidService
--
-- Endgame world events. Periodically summons a Sea Beast (a heavy boss) onto the
-- ship; slaying it drops Fragments (the awakening currency) plus big XP / Money
-- through the normal EnemyService kill rewards. Announces via the Notify remote.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local EnemyService = require(script.Parent.EnemyService)

local RaidService = {}

local function notifyAll(text: string, color: Color3?)
	local notify = Remotes.get("Notify") :: RemoteEvent
	notify:FireAllClients({ text = text, color = color })
end

-- Summon the Sea Beast world boss (defaults to the ship deck) and announce it.
function RaidService.summonSeaBeast()
	EnemyService.spawnBoss("SeaBeast")
	notifyAll("A Sea Beast has surfaced on the island! Slay it for Fragments.", Color3.fromRGB(120, 200, 255))
end

function RaidService.start()
	task.spawn(function()
		while true do
			task.wait(Config.Raid.Interval)
			RaidService.summonSeaBeast()
		end
	end)
	print("[RaidService] started")
end

return RaidService

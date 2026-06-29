--!strict
-- FactionService.luau  ->  ServerScriptService.Server.services.FactionService
--
-- Phase 7 PvP identity. A player picks a faction ONCE (Pirate or Marine); it is
-- stored on the profile and gates friendly fire in CombatService (same faction =
-- allies, no friendly fire). It also owns Bounty: a PvP kill claims the victim's
-- bounty as Money and raises the killer's own notoriety. State persists on the
-- profile and is mirrored to Faction / Bounty attributes for nameplates / HUD.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)

local FactionService = {}

local VALID = { Pirate = true, Marine = true }

-- Push faction + bounty to the client and mirror them onto attributes.
local function push(player: Player, profile: any)
	local update = Remotes.get("FactionUpdate") :: RemoteEvent
	update:FireClient(player, { faction = profile.Faction, bounty = profile.Bounty })
	player:SetAttribute("Faction", profile.Faction or "")
	player:SetAttribute("Bounty", profile.Bounty)
end

-- Pick a faction (one-time). Returns ok, reason.
function FactionService.choose(player: Player, faction: string): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "no_profile"
	end
	if profile.Faction then
		return false, "already_chosen"
	end
	if not VALID[faction] then
		return false, "bad_faction"
	end
	profile.Faction = faction
	push(player, profile)
	return true, "ok"
end

-- Raise a player's bounty.
function FactionService.addBounty(player: Player, amount: number)
	local profile = DataService.get(player)
	if not profile or amount <= 0 then
		return
	end
	profile.Bounty += math.floor(amount)
	push(player, profile)
end

-- Read + reset a player's bounty (the prize claimed when they're defeated).
function FactionService.claimBounty(player: Player): number
	local profile = DataService.get(player)
	if not profile then
		return 0
	end
	local b = profile.Bounty
	if b > 0 then
		profile.Bounty = 0
		push(player, profile)
	end
	return b
end

-- A PvP kill: the killer claims the victim's bounty (as Money) and their own
-- notoriety (Bounty) rises. Called by CombatService on a killing blow vs a player.
function FactionService.onPvpKill(killer: Player, victim: Player)
	local prize = FactionService.claimBounty(victim)
	FactionService.addBounty(killer, 100 + math.floor(prize * 0.25))
	if prize > 0 then
		EconomyService.grant(killer, Config.Currencies.Money, prize, "bounty:" .. victim.UserId)
	end
end

function FactionService.start()
	local remote = Remotes.get("ChooseFaction") :: RemoteFunction
	remote.OnServerInvoke = function(player, faction)
		if type(faction) ~= "string" then
			return false, "bad_request"
		end
		return FactionService.choose(player, faction)
	end

	DataService.onProfileLoaded(push)
	print("[FactionService] started")
end

return FactionService

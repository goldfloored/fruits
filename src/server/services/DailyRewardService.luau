--!strict
-- DailyRewardService.luau  ->  ServerScriptService.Server.services.DailyRewardService
--
-- Server-time daily login rewards. Uses os.time() ONLY (never a client clock),
-- computes the DELTA since the last claim to gate re-claims and to advance or
-- reset the streak, and pays out through Economy/Inventory — so the timing can't
-- be cheated from the client. State (lastClaim + streak) lives on the profile.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local DailyRewards = require(Shared:WaitForChild("data"):WaitForChild("DailyRewards"))
local Fruits = require(Shared:WaitForChild("data"):WaitForChild("Fruits"))

local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)
local InventoryService = require(script.Parent.InventoryService)

local DailyRewardService = {}

-- Seconds until this profile may claim again (0 = claimable now).
local function secondsUntil(profile: any): number
	local elapsed = os.time() - (profile.DailyReward.lastClaim or 0)
	return math.max(0, Config.DailyReward.CooldownSeconds - elapsed)
end

-- Push claim state + the NEXT reward's label to the client.
local function push(player: Player, profile: any)
	local d = profile.DailyReward
	local nextDay = (d.lastClaim == 0) and 1 or (d.streak + 1)
	local update = Remotes.get("DailyRewardUpdate") :: RemoteEvent
	update:FireClient(player, {
		canClaim = secondsUntil(profile) <= 0,
		streak = d.streak,
		nextInSeconds = secondsUntil(profile),
		reward = DailyRewards.forDay(nextDay).label,
	})
end

-- Pay out one day's reward through the owning services (so it's ledgered, etc.).
local function payout(player: Player, reward: any)
	if reward.kind == "money" then
		EconomyService.grant(player, Config.Currencies.Money, reward.amount, "daily")
	elseif reward.kind == "fragments" then
		EconomyService.grant(player, Config.Currencies.Fragments, reward.amount, "daily")
	elseif reward.kind == "fruit" then
		local f = Fruits.roll()
		if f then
			InventoryService.give(player, f.id)
		end
	end
end

-- Attempt a claim. Returns ok, rewardLabel|reason.
function DailyRewardService.claim(player: Player): (boolean, string)
	local profile = DataService.get(player)
	if not profile then
		return false, "no_profile"
	end
	local d = profile.DailyReward
	if secondsUntil(profile) > 0 then
		return false, "on_cooldown"
	end
	-- The delta since the last claim decides the streak: continue it, or restart
	-- at day 1 if the gap exceeded ResetSeconds (or this is the first ever claim).
	local now = os.time()
	local elapsed = now - (d.lastClaim or 0)
	if d.lastClaim == 0 or elapsed > Config.DailyReward.ResetSeconds then
		d.streak = 1
	else
		d.streak += 1
	end
	d.lastClaim = now

	local reward = DailyRewards.forDay(d.streak)
	payout(player, reward)
	push(player, profile)
	return true, reward.label
end

function DailyRewardService.start()
	local remote = Remotes.get("ClaimDailyReward") :: RemoteFunction
	remote.OnServerInvoke = function(player)
		return DailyRewardService.claim(player)
	end

	DataService.onProfileLoaded(push)
	print("[DailyRewardService] started")
end

return DailyRewardService

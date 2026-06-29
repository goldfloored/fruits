--!strict
-- DailyRewards.luau  (ReplicatedStorage.Shared.data.DailyRewards)
--
-- The login-reward ladder. Streak day N (1-based) grants the matching entry;
-- the ladder wraps, so day 8 == day 1 again. DailyRewardService pays it out.
-- kind: "money" | "fragments" | "fruit".

local DailyRewards = {}

DailyRewards.days = {
	{ kind = "money",     amount = 500,  label = "$500" },
	{ kind = "money",     amount = 1000, label = "$1,000" },
	{ kind = "fragments", amount = 5,    label = "5 Fragments" },
	{ kind = "money",     amount = 2500, label = "$2,500" },
	{ kind = "fragments", amount = 10,   label = "10 Fragments" },
	{ kind = "money",     amount = 5000, label = "$5,000" },
	{ kind = "fruit",     amount = 1,    label = "A free fruit!" }, -- day 7 jackpot
}

-- The reward for a streak day (1-based; wraps around the ladder length).
function DailyRewards.forDay(day: number): any
	local n = #DailyRewards.days
	local idx = ((math.max(1, day) - 1) % n) + 1
	return DailyRewards.days[idx]
end

return DailyRewards

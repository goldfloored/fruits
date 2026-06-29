--!strict
-- Achievements.luau  (ReplicatedStorage.Shared.data.Achievements)
--
-- Achievement definitions. Each is earned once, stored on the profile (the
-- source of truth), and — if it carries a real `badgeId` (> 0) — also granted as
-- a Roblox badge by AchievementService (best-effort, pcall'd). `check(profile)`
-- is a pure predicate for STATE-based achievements; event-based ones are granted
-- directly by AchievementService hooks (first kill, kill milestone, rebirth).

local Achievements = {}

Achievements.defs = {
	{ id = "first_blood", name = "First Blood", desc = "Defeat your first enemy.",    badgeId = 0 },
	{ id = "centurion",   name = "Centurion",   desc = "Defeat 100 enemies.",         badgeId = 0 },
	{ id = "ascended",    name = "Ascended",    desc = "Rebirth for the first time.", badgeId = 0 },
	{ id = "collector",   name = "Collector",   desc = "Own 10 different fruits.",     badgeId = 0,
		check = function(p)
			local n = 0
			for _ in pairs(p.OwnedFruits or {}) do
				n += 1
			end
			return n >= 10
		end,
	},
	{ id = "veteran", name = "Veteran", desc = "Reach level 25.", badgeId = 0,
		check = function(p)
			return p.Level >= 25
		end,
	},
	{ id = "tycoon", name = "Tycoon", desc = "Hold 1,000,000 Money.", badgeId = 0,
		check = function(p)
			return (p.Currencies.Money or 0) >= 1000000
		end,
	},
}

local byId: { [string]: any } = {}
for _, a in ipairs(Achievements.defs) do
	byId[a.id] = a
end

-- Look up an achievement def by id.
function Achievements.get(id: string): any?
	return byId[id]
end

return Achievements

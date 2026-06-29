--!strict
-- Quests.luau  (ReplicatedStorage.Shared.data.Quests)
-- Data-driven quests. Phase 5 ships a kill quest; QuestService assigns it,
-- counts monster kills toward `goal`, and pays out on completion.

export type QuestDef = {
	id: string,
	title: string,
	kind: string, -- "kill"
	goal: number,
	rewardXP: number,
	rewardMoney: number,
}

local Quests: { [string]: QuestDef } = {
	hunt_bandits = { id = "hunt_bandits", title = "Thin the Pirates", kind = "kill", goal = 8, rewardXP = 150, rewardMoney = 800 },
}

local M = {}

M.all = Quests
M.Starter = "hunt_bandits"

-- Look up a quest def by id.
function M.get(id: string): QuestDef?
	return Quests[id]
end

return M

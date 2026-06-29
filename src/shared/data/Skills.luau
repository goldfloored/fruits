--!strict
-- Skills.luau  (ReplicatedStorage.Shared.data.Skills)
--
-- The skill tree as a GRAPH: each node has prerequisite edges (`requires`) and a
-- passive `effect`. Effects are read LIVE by consumers (CombatService stat bonus,
-- StatService XP multiplier) and are NEVER baked into the profile's Stats, so a
-- rebirth that wipes allocated stats can't desync skill bonuses. Effect shapes:
--   { track = "<stat>", amount = n }  -> adds to that combat stat track
--   { xpMult = f }                    -> adds f to the XP multiplier (0.10 = +10%)

local Skills = {}

-- node = { id, name, desc, cost (skill points), requires {prereq ids}, effect }
Skills.nodes = {
	{ id = "might1",  name = "Might I",  desc = "+5 Melee",         cost = 1, requires = {},                    effect = { track = "Melee",   amount = 5 } },
	{ id = "might2",  name = "Might II", desc = "+10 Melee",        cost = 2, requires = { "might1" },           effect = { track = "Melee",   amount = 10 } },
	{ id = "guard1",  name = "Guard I",  desc = "+5 Defense",       cost = 1, requires = {},                    effect = { track = "Defense", amount = 5 } },
	{ id = "guard2",  name = "Guard II", desc = "+10 Defense",      cost = 2, requires = { "guard1" },           effect = { track = "Defense", amount = 10 } },
	{ id = "fortune", name = "Fortune",  desc = "+5 Luck",          cost = 2, requires = { "guard1" },           effect = { track = "Luck",    amount = 5 } },
	{ id = "haki",    name = "Haki",     desc = "+10 Fruit power",  cost = 3, requires = { "might2" },           effect = { track = "Fruit",   amount = 10 } },
	{ id = "scholar", name = "Scholar",  desc = "+10% XP",          cost = 3, requires = { "might1", "guard1" }, effect = { xpMult = 0.10 } },
	{ id = "sage",    name = "Sage",     desc = "+20% XP",          cost = 5, requires = { "scholar" },          effect = { xpMult = 0.20 } },
}

-- id -> node, for O(1) lookups.
local byId: { [string]: any } = {}
for _, n in ipairs(Skills.nodes) do
	byId[n.id] = n
end

-- Look up a node by id.
function Skills.get(id: string): any?
	return byId[id]
end

-- Summed bonus to one combat stat track across all of a profile's unlocked nodes.
function Skills.statBonus(profile: any, track: string): number
	local total = 0
	for id in pairs(profile.UnlockedSkills or {}) do
		local n = byId[id]
		if n and n.effect.track == track then
			total += n.effect.amount
		end
	end
	return total
end

-- Summed XP-multiplier bonus (e.g. 0.30 => +30%) from unlocked nodes.
function Skills.xpMult(profile: any): number
	local total = 0
	for id in pairs(profile.UnlockedSkills or {}) do
		local n = byId[id]
		if n and n.effect.xpMult then
			total += n.effect.xpMult
		end
	end
	return total
end

return Skills

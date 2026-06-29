--!strict
-- Enemies.luau  (ReplicatedStorage.Shared.data.Enemies)
-- NPC / boss stat blocks. EnemyService spawns these as roaming monsters that
-- chase and attack players. Health and rewards ladder up; bosses are the rare,
-- chunky payouts. Adding a monster is adding a row.

export type EnemyDef = {
	id: string,
	name: string,
	health: number,
	isBoss: boolean,
	xp: number,    -- XP granted to the killer
	money: number, -- Money granted to the killer
	color: Color3, -- body tint
	fragments: number?, -- Fragments granted on kill (raid bosses)
}

local C = Color3.fromRGB

local Enemies: { [string]: EnemyDef } = {
	Bandit   = { id = "Bandit",   name = "Bandit",      health = 80,  isBoss = false, xp = 22,  money = 90,   color = C(150, 120, 90) },
	Brute    = { id = "Brute",    name = "Brute",       health = 160, isBoss = false, xp = 50,  money = 220,  color = C(120, 90, 80) },
	Marauder = { id = "Marauder", name = "Marauder",    health = 280, isBoss = false, xp = 90,  money = 420,  color = C(95, 80, 110) },
	Warlord  = { id = "Warlord",  name = "Sea Warlord", health = 750, isBoss = true,  xp = 340, money = 1600, fragments = 30, color = C(150, 45, 60) },
	SeaBeast = { id = "SeaBeast", name = "Sea Beast",   health = 4000, isBoss = true, xp = 1200, money = 5000, fragments = 80, color = C(40, 90, 140) },
}

local M = {}

M.all = Enemies
M.normal = { "Bandit", "Brute", "Marauder" } -- the non-boss pool
M.boss = "Warlord"

-- Look up an enemy def by id.
function M.get(id: string): EnemyDef?
	return Enemies[id]
end

return M

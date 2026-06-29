--!strict
-- Weapons.luau  (ReplicatedStorage.Shared.data.Weapons)
-- Weapon catalog. Each weapon has a basic (M1 / primary-action) attack Move that
-- runs through the same CombatService pipeline as fruit moves. Phase 4 ships the
-- starting Rod; swords / styles are added as more rows later.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Ability = require(Shared:WaitForChild("types"):WaitForChild("Ability"))

type Move = Ability.Move

-- A weapon: which gear slot it fills + its basic swing.
export type Weapon = {
	id: string,
	name: string,
	slot: string, -- equipment slot it occupies, e.g. "Weapon"
	basic: Move,  -- the primary-action swing
}

local Weapons: { [string]: Weapon } = {
	Rod = {
		id = "Rod",
		name = "Training Rod",
		slot = "Weapon",
		basic = {
			id = "rod_swing", name = "Rod Swing", key = "M1", masteryReq = 0,
			cooldown = 0.6, staminaCost = 0, damage = 32, scaling = "Melee",
			hitbox = "sphere", range = 14, radius = 7, vfxModule = "RodSwing",
		},
	},
}

local M = {}

M.all = Weapons
M.Starter = "Rod"

-- Look up a weapon by id.
function M.get(id: string): Weapon?
	return Weapons[id]
end

return M

--!strict
-- Ability.luau  (ReplicatedStorage.Shared.types.Ability)
-- The shared shape every combat move and fruit conforms to. Defined ONCE here;
-- the data tables (Fruits/Swords/...) and the services (Ability/Combat) all
-- speak this contract, so adding content never means touching combat code.

export type Move = {
	id: string,          -- unique move id, e.g. "ember_burst"
	name: string,        -- display name
	key: string,         -- loadout slot the move lives on: "Z" | "X" | "C" | "F"
	masteryReq: number,  -- fruit/weapon mastery needed to use it (Phase 3 gate)
	cooldown: number,    -- seconds between uses (server-authoritative)
	staminaCost: number,
	damage: number,      -- base damage, before stat scaling & crit
	scaling: string,     -- which Stats track multiplies it: "Fruit"|"Sword"|"Melee"|"Gun"
	hitbox: string,      -- "sphere" | "raycast" | "cone" | "projectile"
	range: number,       -- max cast distance from the caster (also raycast length)
	radius: number?,     -- sphere radius / cone width (hitbox-dependent)
	vfxModule: string?,  -- client VFX module name to play on cast
}

export type Fruit = {
	id: string,
	name: string,
	rarity: string,       -- see Rarities.luau: Common|Uncommon|Rare|Epic|Legendary|Mythic
	type: string,         -- "Elemental" (Logia) | "Beast" (Zoan) | "Natural" (Paramecia)
	color: Color3,        -- thematic tint: fruit model, dealer icon, VFX
	description: string?, -- short flavor text for the dealer / inventory UI
	price: number?,       -- dealer price in Money; auto-filled from rarity if unset
	moves: { [string]: Move }, -- keyed by slot; empty until a moveset is authored
	awakening: any?,      -- Phase 6
}

return {}

--!strict
-- Loot.luau  (ReplicatedStorage.Shared.data.Loot)
-- The RNG drop system. On a kill we draw a 0-100 roll; a drop happens when the
-- roll is under the killer's luck-boosted drop chance, and the roll's depth sets
-- the rarity (lower roll = rarer). The Luck ("find") stat raises both the drop
-- chance AND the odds of the rarer bands, so more Luck means more drops and a
-- better rarity spread. The looted item carries the roll % itself (shown in
-- place of a name) plus its rarity.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local Loot = {}

local rng = Random.new()

export type Drop = { roll: number, rarity: string }

-- Roll for a drop given the killer's Luck. Returns the drop, or nil for no drop.
function Loot.roll(luck: number): Drop?
	local cfg = Config.Loot
	local dropChance = cfg.BaseDropChance + luck * cfg.LuckDropPerPoint
	local roll = rng:NextNumber() * 100
	if roll > dropChance then
		return nil
	end
	-- Luck widens the rare bands so deep (rare) rolls land more often.
	local mul = 1 + luck * cfg.LuckRarityPerPoint
	local t = cfg.Thresholds
	local rarity = "Common"
	if roll <= t.Mythic * mul then
		rarity = "Mythic"
	elseif roll <= t.Legendary * mul then
		rarity = "Legendary"
	elseif roll <= t.Epic * mul then
		rarity = "Epic"
	elseif roll <= t.Rare * mul then
		rarity = "Rare"
	elseif roll <= t.Uncommon * mul then
		rarity = "Uncommon"
	end
	return { roll = roll, rarity = rarity }
end

return Loot

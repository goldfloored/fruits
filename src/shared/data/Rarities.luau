--!strict
-- Rarities.luau  (ReplicatedStorage.Shared.data.Rarities)
-- The rarity ladder every fruit (and later sword / fighting style) sits on.
-- One place to tune drop rates, prices, and UI colors. Content references a
-- rarity by name and inherits the rest.

export type RarityDef = {
	color: Color3,    -- UI tint (inventory border, dealer card, rarity label)
	weight: number,   -- relative roll chance; lower = rarer
	priceMul: number, -- dealer price = round(BasePrice * priceMul)
}

-- Low tiers are common and cheap; high tiers are vanishingly rare and costly.
local Defs: { [string]: RarityDef } = {
	Common    = { color = Color3.fromRGB(165, 170, 175), weight = 50.0,  priceMul = 1 },
	Uncommon  = { color = Color3.fromRGB(95, 200, 95),   weight = 26.0,  priceMul = 3 },
	Rare      = { color = Color3.fromRGB(70, 140, 255),  weight = 13.0,  priceMul = 8 },
	Epic      = { color = Color3.fromRGB(175, 90, 235),  weight = 6.0,   priceMul = 18 },
	Legendary = { color = Color3.fromRGB(255, 170, 45),  weight = 1.6,   priceMul = 40 },
	Mythic    = { color = Color3.fromRGB(255, 70, 95),   weight = 0.35,  priceMul = 90 },
}

local Rarities = {}

Rarities.BasePrice = 5000
Rarities.Order = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic" }
Rarities.Defs = Defs

local rng = Random.new()

function Rarities.def(rarity: string): RarityDef
	local d = Defs[rarity]
	assert(d, "[Rarities] Unknown rarity: " .. tostring(rarity))
	return d
end

function Rarities.color(rarity: string): Color3
	return Rarities.def(rarity).color
end

function Rarities.priceFor(rarity: string): number
	return math.round(Rarities.BasePrice * Rarities.def(rarity).priceMul)
end

-- Roll a rarity name weighted by `weight` (drives world spawns / the dealer).
function Rarities.roll(): string
	local total = 0
	for _, name in ipairs(Rarities.Order) do
		total += Defs[name].weight
	end
	local pick = rng:NextNumber() * total
	for _, name in ipairs(Rarities.Order) do
		pick -= Defs[name].weight
		if pick <= 0 then
			return name
		end
	end
	return "Common"
end

return Rarities

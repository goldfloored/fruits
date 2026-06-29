--!strict
-- Fruits.luau  (ReplicatedStorage.Shared.data.Fruits)
-- The fruit catalog: every fruit is a row of metadata (name, rarity, type,
-- color, flavor) plus one signature Z move conforming to the Move contract —
-- same shape as the starter, Ember. Fuller 4-slot kits (X/C/F) come in Phase 3.
--
-- Adding content = adding a row here. Price and UI color fall out of the
-- fruit's rarity (see Rarities.luau); damage/cooldown/stamina ladder by rarity.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Ability = require(Shared:WaitForChild("types"):WaitForChild("Ability"))
local Rarities = require(Shared:WaitForChild("data"):WaitForChild("Rarities"))

type Fruit = Ability.Fruit
type Move = Ability.Move

-- The authored shape: `id` is the table key and `price` is filled in below, so
-- a row carries just its metadata and signature move.
type FruitDef = {
	name: string,
	rarity: string,
	type: string,
	color: Color3,
	description: string?,
	price: number?,
	moves: { [string]: Move }?,
}

local C = Color3.fromRGB

local DEFS: { [string]: FruitDef } = {
	-- COMMON ---------------------------------------------------------------
	Ember = {
		name = "Ember Fruit", rarity = "Common", type = "Elemental",
		color = C(255, 90, 30), description = "Coats your strikes in low embers.",
		moves = { Z = { id = "ember_burst", name = "Ember Burst", key = "Z", masteryReq = 0, cooldown = 3, staminaCost = 15, damage = 120, scaling = "Fruit", hitbox = "sphere", range = 60, radius = 8, vfxModule = "EmberBurst" } },
	},
	Pebble = {
		name = "Pebble Fruit", rarity = "Common", type = "Natural",
		color = C(140, 120, 100), description = "Hardens skin into loose stone.",
		moves = { Z = { id = "pebble_toss", name = "Pebble Toss", key = "Z", masteryReq = 0, cooldown = 2.8, staminaCost = 12, damage = 110, scaling = "Fruit", hitbox = "sphere", range = 55, radius = 7, vfxModule = "PebbleToss" } },
	},
	Spark = {
		name = "Spark Fruit", rarity = "Common", type = "Elemental",
		color = C(255, 225, 80), description = "Crackles with static jolts.",
		moves = { Z = { id = "static_jolt", name = "Static Jolt", key = "Z", masteryReq = 0, cooldown = 2.5, staminaCost = 12, damage = 115, scaling = "Fruit", hitbox = "sphere", range = 70, radius = 7, vfxModule = "StaticJolt" } },
	},
	Gust = {
		name = "Gust Fruit", rarity = "Common", type = "Elemental",
		color = C(200, 235, 235), description = "Light wind to push and dash.",
		moves = { Z = { id = "wind_slash", name = "Wind Slash", key = "Z", masteryReq = 0, cooldown = 3, staminaCost = 14, damage = 118, scaling = "Fruit", hitbox = "sphere", range = 58, radius = 8, vfxModule = "WindSlash" } },
	},
	Sprout = {
		name = "Sprout Fruit", rarity = "Common", type = "Natural",
		color = C(110, 190, 80), description = "Sprouts creeping vines and thorns.",
		moves = { Z = { id = "thorn_whip", name = "Thorn Whip", key = "Z", masteryReq = 0, cooldown = 2.8, staminaCost = 13, damage = 112, scaling = "Fruit", hitbox = "sphere", range = 60, radius = 7, vfxModule = "ThornWhip" } },
	},
	Pewter = {
		name = "Pewter Fruit", rarity = "Common", type = "Natural",
		color = C(150, 160, 170), description = "Plates the limbs in dull metal.",
		moves = { Z = { id = "iron_jab", name = "Iron Jab", key = "Z", masteryReq = 0, cooldown = 2.6, staminaCost = 12, damage = 120, scaling = "Fruit", hitbox = "sphere", range = 45, radius = 7, vfxModule = "IronJab" } },
	},
	Splash = {
		name = "Splash Fruit", rarity = "Common", type = "Elemental",
		color = C(90, 170, 230), description = "Bursts of pressured water.",
		moves = { Z = { id = "water_jet", name = "Water Jet", key = "Z", masteryReq = 0, cooldown = 2.8, staminaCost = 13, damage = 114, scaling = "Fruit", hitbox = "sphere", range = 68, radius = 7, vfxModule = "WaterJet" } },
	},
	Smoke = {
		name = "Smoke Fruit", rarity = "Common", type = "Elemental",
		color = C(120, 120, 125), description = "Slips through clouds of smoke.",
		moves = { Z = { id = "smoke_burst", name = "Smoke Burst", key = "Z", masteryReq = 0, cooldown = 3, staminaCost = 14, damage = 116, scaling = "Fruit", hitbox = "sphere", range = 55, radius = 9, vfxModule = "SmokeBurst" } },
	},
	Pup = {
		name = "Pup Fruit", rarity = "Common", type = "Beast",
		color = C(200, 170, 120), description = "A scrappy hound's agility.",
		moves = { Z = { id = "pounce", name = "Pounce", key = "Z", masteryReq = 0, cooldown = 2.5, staminaCost = 12, damage = 122, scaling = "Fruit", hitbox = "sphere", range = 42, radius = 7, vfxModule = "Pounce" } },
	},
	Bramble = {
		name = "Bramble Fruit", rarity = "Common", type = "Natural",
		color = C(70, 120, 60), description = "Whips of barbed bramble.",
		moves = { Z = { id = "bramble_lash", name = "Bramble Lash", key = "Z", masteryReq = 0, cooldown = 3, staminaCost = 13, damage = 113, scaling = "Fruit", hitbox = "sphere", range = 58, radius = 7, vfxModule = "BrambleLash" } },
	},
	Cinder = {
		name = "Cinder Fruit", rarity = "Common", type = "Elemental",
		color = C(190, 80, 40), description = "Smoldering ash and soot.",
		moves = { Z = { id = "ash_cloud", name = "Ash Cloud", key = "Z", masteryReq = 0, cooldown = 3.2, staminaCost = 15, damage = 124, scaling = "Fruit", hitbox = "sphere", range = 55, radius = 9, vfxModule = "AshCloud" } },
	},
	Clay = {
		name = "Clay Fruit", rarity = "Common", type = "Natural",
		color = C(175, 130, 95), description = "Molds clay shields and fists.",
		moves = { Z = { id = "clay_fist", name = "Clay Fist", key = "Z", masteryReq = 0, cooldown = 2.7, staminaCost = 13, damage = 119, scaling = "Fruit", hitbox = "sphere", range = 45, radius = 8, vfxModule = "ClayFist" } },
	},

	-- UNCOMMON -------------------------------------------------------------
	Frost = {
		name = "Frost Fruit", rarity = "Uncommon", type = "Elemental",
		color = C(150, 210, 240), description = "Freezes the ground underfoot.",
		moves = { Z = { id = "frost_nova", name = "Frost Nova", key = "Z", masteryReq = 0, cooldown = 4, staminaCost = 18, damage = 165, scaling = "Fruit", hitbox = "sphere", range = 65, radius = 10, vfxModule = "FrostNova" } },
	},
	Torrent = {
		name = "Torrent Fruit", rarity = "Uncommon", type = "Elemental",
		color = C(50, 120, 210), description = "Surging waves and currents.",
		moves = { Z = { id = "tidal_lance", name = "Tidal Lance", key = "Z", masteryReq = 0, cooldown = 3.8, staminaCost = 18, damage = 158, scaling = "Fruit", hitbox = "sphere", range = 80, radius = 9, vfxModule = "TidalLance" } },
	},
	Bolt = {
		name = "Bolt Fruit", rarity = "Uncommon", type = "Elemental",
		color = C(255, 210, 40), description = "Quick arcs of lightning.",
		moves = { Z = { id = "thunderclap", name = "Thunderclap", key = "Z", masteryReq = 0, cooldown = 3.5, staminaCost = 17, damage = 160, scaling = "Fruit", hitbox = "sphere", range = 85, radius = 9, vfxModule = "Thunderclap" } },
	},
	Boulder = {
		name = "Boulder Fruit", rarity = "Uncommon", type = "Natural",
		color = C(120, 105, 90), description = "Hurls heavy boulders.",
		moves = { Z = { id = "boulder_hurl", name = "Boulder Hurl", key = "Z", masteryReq = 0, cooldown = 4.2, staminaCost = 20, damage = 175, scaling = "Fruit", hitbox = "sphere", range = 70, radius = 10, vfxModule = "BoulderHurl" } },
	},
	Vine = {
		name = "Vine Fruit", rarity = "Uncommon", type = "Natural",
		color = C(90, 170, 70), description = "Living, constricting vines.",
		moves = { Z = { id = "vine_snare", name = "Vine Snare", key = "Z", masteryReq = 0, cooldown = 4, staminaCost = 18, damage = 155, scaling = "Fruit", hitbox = "sphere", range = 65, radius = 9, vfxModule = "VineSnare" } },
	},
	Lupine = {
		name = "Lupine Fruit", rarity = "Uncommon", type = "Beast",
		color = C(110, 115, 130), description = "A wolf's pounce and howl.",
		moves = { Z = { id = "savage_bite", name = "Savage Bite", key = "Z", masteryReq = 0, cooldown = 3.5, staminaCost = 16, damage = 170, scaling = "Fruit", hitbox = "sphere", range = 44, radius = 8, vfxModule = "SavageBite" } },
	},
	Talon = {
		name = "Talon Fruit", rarity = "Uncommon", type = "Beast",
		color = C(160, 110, 70), description = "Diving raptor strikes.",
		moves = { Z = { id = "dive_strike", name = "Dive Strike", key = "Z", masteryReq = 0, cooldown = 3.6, staminaCost = 17, damage = 168, scaling = "Fruit", hitbox = "sphere", range = 55, radius = 8, vfxModule = "DiveStrike" } },
	},
	Toxin = {
		name = "Toxin Fruit", rarity = "Uncommon", type = "Natural",
		color = C(130, 200, 60), description = "Corroding clouds of venom.",
		moves = { Z = { id = "venom_spray", name = "Venom Spray", key = "Z", masteryReq = 0, cooldown = 4, staminaCost = 19, damage = 152, scaling = "Fruit", hitbox = "sphere", range = 60, radius = 10, vfxModule = "VenomSpray" } },
	},
	Quartz = {
		name = "Quartz Fruit", rarity = "Uncommon", type = "Natural",
		color = C(230, 200, 220), description = "Sharp crystalline shards.",
		moves = { Z = { id = "shard_volley", name = "Shard Volley", key = "Z", masteryReq = 0, cooldown = 3.8, staminaCost = 18, damage = 162, scaling = "Fruit", hitbox = "sphere", range = 78, radius = 9, vfxModule = "ShardVolley" } },
	},
	Steam = {
		name = "Steam Fruit", rarity = "Uncommon", type = "Elemental",
		color = C(220, 220, 225), description = "Scalding bursts of vapor.",
		moves = { Z = { id = "scald_burst", name = "Scald Burst", key = "Z", masteryReq = 0, cooldown = 3.8, staminaCost = 18, damage = 160, scaling = "Fruit", hitbox = "sphere", range = 58, radius = 9, vfxModule = "ScaldBurst" } },
	},
	Sand = {
		name = "Sand Fruit", rarity = "Uncommon", type = "Elemental",
		color = C(220, 195, 130), description = "Shifting, abrasive sand.",
		moves = { Z = { id = "sand_blast", name = "Sand Blast", key = "Z", masteryReq = 0, cooldown = 3.7, staminaCost = 17, damage = 156, scaling = "Fruit", hitbox = "sphere", range = 62, radius = 9, vfxModule = "SandBlast" } },
	},

	-- RARE -----------------------------------------------------------------
	Blaze = {
		name = "Blaze Fruit", rarity = "Rare", type = "Elemental",
		color = C(255, 110, 20), description = "Roaring, controlled flame.",
		moves = { Z = { id = "flame_pillar", name = "Flame Pillar", key = "Z", masteryReq = 0, cooldown = 4.5, staminaCost = 22, damage = 215, scaling = "Fruit", hitbox = "sphere", range = 70, radius = 11, vfxModule = "FlamePillar" } },
	},
	Glacier = {
		name = "Glacier Fruit", rarity = "Rare", type = "Elemental",
		color = C(200, 235, 250), description = "Raises towering walls of ice.",
		moves = { Z = { id = "ice_spear", name = "Ice Spear", key = "Z", masteryReq = 0, cooldown = 4.6, staminaCost = 23, damage = 220, scaling = "Fruit", hitbox = "sphere", range = 88, radius = 10, vfxModule = "IceSpear" } },
	},
	Tempest = {
		name = "Tempest Fruit", rarity = "Rare", type = "Elemental",
		color = C(90, 130, 170), description = "Wind and rain in a fury.",
		moves = { Z = { id = "cyclone", name = "Cyclone", key = "Z", masteryReq = 0, cooldown = 5, staminaCost = 25, damage = 230, scaling = "Fruit", hitbox = "sphere", range = 72, radius = 12, vfxModule = "Cyclone" } },
	},
	Magnet = {
		name = "Magnet Fruit", rarity = "Rare", type = "Natural",
		color = C(90, 100, 120), description = "Pulls and repels metal.",
		moves = { Z = { id = "rail_spike", name = "Rail Spike", key = "Z", masteryReq = 0, cooldown = 4.5, staminaCost = 22, damage = 218, scaling = "Fruit", hitbox = "sphere", range = 92, radius = 9, vfxModule = "RailSpike" } },
	},
	Ursine = {
		name = "Ursine Fruit", rarity = "Rare", type = "Beast",
		color = C(130, 90, 60), description = "A bear's crushing power.",
		moves = { Z = { id = "crushing_maul", name = "Crushing Maul", key = "Z", masteryReq = 0, cooldown = 4.8, staminaCost = 24, damage = 240, scaling = "Fruit", hitbox = "sphere", range = 45, radius = 10, vfxModule = "CrushingMaul" } },
	},
	Serpent = {
		name = "Serpent Fruit", rarity = "Rare", type = "Beast",
		color = C(60, 110, 70), description = "Coiling, venomous serpent.",
		moves = { Z = { id = "venom_fang", name = "Venom Fang", key = "Z", masteryReq = 0, cooldown = 4.4, staminaCost = 22, damage = 212, scaling = "Fruit", hitbox = "sphere", range = 48, radius = 9, vfxModule = "VenomFang" } },
	},
	Quake = {
		name = "Quake Fruit", rarity = "Rare", type = "Natural",
		color = C(180, 150, 100), description = "Shockwaves that shatter ground.",
		moves = { Z = { id = "shockwave", name = "Shockwave", key = "Z", masteryReq = 0, cooldown = 5.2, staminaCost = 25, damage = 235, scaling = "Fruit", hitbox = "sphere", range = 75, radius = 13, vfxModule = "Shockwave" } },
	},
	Spring = {
		name = "Spring Fruit", rarity = "Rare", type = "Natural",
		color = C(240, 120, 140), description = "Rubbery, bouncing limbs.",
		moves = { Z = { id = "rocket_punch", name = "Rocket Punch", key = "Z", masteryReq = 0, cooldown = 4.3, staminaCost = 21, damage = 208, scaling = "Fruit", hitbox = "sphere", range = 85, radius = 9, vfxModule = "RocketPunch" } },
	},
	Mirage = {
		name = "Mirage Fruit", rarity = "Rare", type = "Natural",
		color = C(190, 160, 230), description = "Bends light into decoys.",
		moves = { Z = { id = "phantom_strike", name = "Phantom Strike", key = "Z", masteryReq = 0, cooldown = 4.5, staminaCost = 22, damage = 214, scaling = "Fruit", hitbox = "sphere", range = 60, radius = 10, vfxModule = "PhantomStrike" } },
	},
	Brine = {
		name = "Brine Fruit", rarity = "Rare", type = "Elemental",
		color = C(60, 160, 160), description = "Corrosive salt water.",
		moves = { Z = { id = "salt_geyser", name = "Salt Geyser", key = "Z", masteryReq = 0, cooldown = 4.6, staminaCost = 23, damage = 216, scaling = "Fruit", hitbox = "sphere", range = 68, radius = 11, vfxModule = "SaltGeyser" } },
	},

	-- EPIC -----------------------------------------------------------------
	Inferno = {
		name = "Inferno Fruit", rarity = "Epic", type = "Elemental",
		color = C(255, 70, 20), description = "An all-consuming firestorm.",
		moves = { Z = { id = "firestorm", name = "Firestorm", key = "Z", masteryReq = 0, cooldown = 6, staminaCost = 30, damage = 320, scaling = "Fruit", hitbox = "sphere", range = 85, radius = 14, vfxModule = "Firestorm" } },
	},
	Permafrost = {
		name = "Permafrost Fruit", rarity = "Epic", type = "Elemental",
		color = C(120, 200, 235), description = "Absolute, spreading cold.",
		moves = { Z = { id = "absolute_zero", name = "Absolute Zero", key = "Z", masteryReq = 0, cooldown = 6.2, staminaCost = 31, damage = 315, scaling = "Fruit", hitbox = "sphere", range = 80, radius = 14, vfxModule = "AbsoluteZero" } },
	},
	Thunderhead = {
		name = "Thunderhead Fruit", rarity = "Epic", type = "Elemental",
		color = C(120, 180, 255), description = "Calls down thunderheads.",
		moves = { Z = { id = "lightning_rod", name = "Lightning Rod", key = "Z", masteryReq = 0, cooldown = 5.5, staminaCost = 28, damage = 330, scaling = "Fruit", hitbox = "sphere", range = 105, radius = 12, vfxModule = "LightningRod" } },
	},
	Gravity = {
		name = "Gravity Fruit", rarity = "Epic", type = "Natural",
		color = C(90, 70, 160), description = "Warps weight and pull.",
		moves = { Z = { id = "singular_pull", name = "Singular Pull", key = "Z", masteryReq = 0, cooldown = 6, staminaCost = 30, damage = 300, scaling = "Fruit", hitbox = "sphere", range = 85, radius = 15, vfxModule = "SingularPull" } },
	},
	Phantom = {
		name = "Phantom Fruit", rarity = "Epic", type = "Natural",
		color = C(200, 200, 235), description = "Phases through matter.",
		moves = { Z = { id = "soul_rend", name = "Soul Rend", key = "Z", masteryReq = 0, cooldown = 5.6, staminaCost = 28, damage = 310, scaling = "Fruit", hitbox = "sphere", range = 70, radius = 12, vfxModule = "SoulRend" } },
	},
	Wyrm = {
		name = "Wyrm Fruit", rarity = "Epic", type = "Beast",
		color = C(60, 160, 90), description = "A lesser dragon's breath.",
		moves = { Z = { id = "drake_breath", name = "Drake Breath", key = "Z", masteryReq = 0, cooldown = 5.8, staminaCost = 30, damage = 325, scaling = "Fruit", hitbox = "sphere", range = 95, radius = 13, vfxModule = "DrakeBreath" } },
	},
	Leviathan = {
		name = "Leviathan Fruit", rarity = "Epic", type = "Beast",
		color = C(30, 110, 130), description = "The deep's titan maw.",
		moves = { Z = { id = "abyssal_maw", name = "Abyssal Maw", key = "Z", masteryReq = 0, cooldown = 6.5, staminaCost = 33, damage = 335, scaling = "Fruit", hitbox = "sphere", range = 60, radius = 13, vfxModule = "AbyssalMaw" } },
	},
	Acid = {
		name = "Acid Fruit", rarity = "Epic", type = "Natural",
		color = C(180, 220, 40), description = "Dissolves nearly anything.",
		moves = { Z = { id = "corrosive_pool", name = "Corrosive Pool", key = "Z", masteryReq = 0, cooldown = 5.8, staminaCost = 29, damage = 305, scaling = "Fruit", hitbox = "sphere", range = 78, radius = 13, vfxModule = "CorrosivePool" } },
	},
	Aurora = {
		name = "Aurora Fruit", rarity = "Epic", type = "Elemental",
		color = C(140, 230, 210), description = "Dancing curtains of light.",
		moves = { Z = { id = "prism_beam", name = "Prism Beam", key = "Z", masteryReq = 0, cooldown = 5.5, staminaCost = 28, damage = 322, scaling = "Fruit", hitbox = "sphere", range = 110, radius = 12, vfxModule = "PrismBeam" } },
	},

	-- LEGENDARY ------------------------------------------------------------
	Magma = {
		name = "Magma Fruit", rarity = "Legendary", type = "Elemental",
		color = C(230, 60, 20), description = "Liquid rock that melts all.",
		moves = { Z = { id = "magma_eruption", name = "Magma Eruption", key = "Z", masteryReq = 0, cooldown = 7.5, staminaCost = 38, damage = 430, scaling = "Fruit", hitbox = "sphere", range = 90, radius = 15, vfxModule = "MagmaEruption" } },
	},
	Maelstrom = {
		name = "Maelstrom Fruit", rarity = "Legendary", type = "Elemental",
		color = C(40, 90, 120), description = "A whirlpool of sea and storm.",
		moves = { Z = { id = "maelstrom_surge", name = "Maelstrom Surge", key = "Z", masteryReq = 0, cooldown = 8, staminaCost = 40, damage = 450, scaling = "Fruit", hitbox = "sphere", range = 95, radius = 16, vfxModule = "MaelstromSurge" } },
	},
	Umbra = {
		name = "Umbra Fruit", rarity = "Legendary", type = "Natural",
		color = C(60, 40, 80), description = "Devours light into shadow.",
		moves = { Z = { id = "void_grasp", name = "Void Grasp", key = "Z", masteryReq = 0, cooldown = 7, staminaCost = 36, damage = 410, scaling = "Fruit", hitbox = "sphere", range = 85, radius = 14, vfxModule = "VoidGrasp" } },
	},
	Lumen = {
		name = "Lumen Fruit", rarity = "Legendary", type = "Elemental",
		color = C(255, 245, 200), description = "Blinding, holy radiance.",
		moves = { Z = { id = "radiant_lance", name = "Radiant Lance", key = "Z", masteryReq = 0, cooldown = 7, staminaCost = 36, damage = 420, scaling = "Fruit", hitbox = "sphere", range = 120, radius = 14, vfxModule = "RadiantLance" } },
	},
	Phoenix = {
		name = "Phoenix Fruit", rarity = "Legendary", type = "Beast",
		color = C(255, 150, 40), description = "Rebirth in healing flame.",
		moves = { Z = { id = "rebirth_flare", name = "Rebirth Flare", key = "Z", masteryReq = 0, cooldown = 8.5, staminaCost = 42, damage = 440, scaling = "Fruit", hitbox = "sphere", range = 90, radius = 15, vfxModule = "RebirthFlare" } },
	},
	Behemoth = {
		name = "Behemoth Fruit", rarity = "Legendary", type = "Beast",
		color = C(120, 95, 70), description = "An unstoppable colossus.",
		moves = { Z = { id = "titan_slam", name = "Titan Slam", key = "Z", masteryReq = 0, cooldown = 8, staminaCost = 42, damage = 460, scaling = "Fruit", hitbox = "sphere", range = 55, radius = 16, vfxModule = "TitanSlam" } },
	},

	-- MYTHIC ---------------------------------------------------------------
	Chronos = {
		name = "Chronos Fruit", rarity = "Mythic", type = "Natural",
		color = C(235, 220, 150), description = "Bends the flow of time.",
		moves = { Z = { id = "time_fracture", name = "Time Fracture", key = "Z", masteryReq = 0, cooldown = 10, staminaCost = 48, damage = 600, scaling = "Fruit", hitbox = "sphere", range = 100, radius = 16, vfxModule = "TimeFracture" } },
	},
	Singularity = {
		name = "Singularity Fruit", rarity = "Mythic", type = "Natural",
		color = C(50, 30, 70), description = "A collapsing void core.",
		moves = { Z = { id = "event_horizon", name = "Event Horizon", key = "Z", masteryReq = 0, cooldown = 11, staminaCost = 52, damage = 650, scaling = "Fruit", hitbox = "sphere", range = 110, radius = 18, vfxModule = "EventHorizon" } },
	},
	Dragon = {
		name = "Dragon Fruit", rarity = "Mythic", type = "Beast",
		color = C(200, 50, 40), description = "The apex elder dragon.",
		moves = { Z = { id = "elder_roar", name = "Elder Roar", key = "Z", masteryReq = 0, cooldown = 9.5, staminaCost = 46, damage = 620, scaling = "Fruit", hitbox = "sphere", range = 125, radius = 17, vfxModule = "ElderRoar" } },
	},
	Genesis = {
		name = "Genesis Fruit", rarity = "Mythic", type = "Natural",
		color = C(245, 245, 255), description = "Reshapes the world itself.",
		moves = { Z = { id = "genesis_wave", name = "Genesis Wave", key = "Z", masteryReq = 0, cooldown = 10, staminaCost = 50, damage = 640, scaling = "Fruit", hitbox = "sphere", range = 115, radius = 18, vfxModule = "GenesisWave" } },
	},
}

local rng = Random.new()

-- Build the runtime catalog from DEFS: stamp the id, default the moveset, and
-- derive price from rarity when not given.
local Fruits: { [string]: Fruit } = {}
for id, def in pairs(DEFS) do
	Fruits[id] = {
		id = id,
		name = def.name,
		rarity = def.rarity,
		type = def.type,
		color = def.color,
		description = def.description,
		price = def.price or Rarities.priceFor(def.rarity),
		moves = def.moves or ({} :: { [string]: Move }),
		awakening = nil,
	}
end

local M = {}

M.StarterFruit = "Ember"
M.Types = { "Elemental", "Beast", "Natural" }
M.all = Fruits

function M.get(fruitId: string): Fruit?
	return Fruits[fruitId]
end

-- Find a move by its id within a fruit, returning it only if it genuinely
-- belongs to that fruit — the anti-exploit check AbilityService relies on.
function M.getMove(fruitId: string, moveId: string): (Move?, string?)
	local fruit = Fruits[fruitId]
	if not fruit then
		return nil, nil
	end
	for slot, move in pairs(fruit.moves) do
		if move.id == moveId then
			return move, slot
		end
	end
	return nil, nil
end

-- Resolve the move bound to a slot key ("Z".."F") for a fruit.
function M.getMoveBySlot(fruitId: string, slot: string): Move?
	local fruit = Fruits[fruitId]
	return fruit and fruit.moves[slot] or nil
end

-- Every fruit of a given rarity / type (for the dealer and inventory UI).
function M.byRarity(rarity: string): { Fruit }
	local out = {}
	for _, fruit in pairs(Fruits) do
		if fruit.rarity == rarity then
			table.insert(out, fruit)
		end
	end
	return out
end

function M.byType(fruitType: string): { Fruit }
	local out = {}
	for _, fruit in pairs(Fruits) do
		if fruit.type == fruitType then
			table.insert(out, fruit)
		end
	end
	return out
end

-- Roll a random fruit, rarity-weighted (drives world spawns / the dealer).
function M.roll(): Fruit
	local pool = M.byRarity(Rarities.roll())
	if #pool == 0 then
		pool = M.byRarity("Common")
	end
	return pool[rng:NextInteger(1, #pool)]
end

-- Total fruits in the catalog (handy for tests / debug).
function M.count(): number
	local n = 0
	for _ in pairs(Fruits) do
		n += 1
	end
	return n
end

return M

--!strict
-- Config.luau  (ReplicatedStorage.Shared.Config)
-- Global tunables read by both server and client. Single place to balance.

local Config = {}

-- Progression -----------------------------------------------------------
Config.LevelCap = 2500

-- XP needed to advance FROM `level` TO `level + 1`.
-- Tune the curve here; everything else reads this function.
function Config.xpForLevel(level: number): number
	return math.floor(100 * (level ^ 1.5))
end

Config.StartingStatPoints = 3
Config.StatPointsPerLevel = 3

-- The stat tracks players allocate points into.
Config.Stats = {
	Melee   = "Melee",
	Defense = "Defense",
	Sword   = "Sword",
	Gun     = "Gun",
	Fruit   = "Fruit",
	Luck    = "Luck",    -- the "find" stat: drives loot drop rate + rarity
}

-- Combat ----------------------------------------------------------------
Config.BaseStamina = 100
Config.StaminaRegenPerSecond = 10

-- Damage tuning. CombatService computes: base * statMult * crit, where
-- statMult = 1 + (points in the move's scaling track) * StatPerPoint.
Config.Combat = {
	StatPerPoint   = 0.01, -- +1% damage per allocated stat point
	CritChance     = 0.10,
	CritMultiplier = 1.5,
	MaxAimDistance = 200,  -- reject AbilityRequests aimed absurdly far (anti-exploit)
}

-- Mastery: per-fruit/weapon proficiency from 0..Max, gained by landing hits
-- (with a bonus on kills). A fruit's move unlocks once mastery reaches its
-- `masteryReq`. Tune progression speed here.
Config.Mastery = {
	Max         = 100,
	GainPerHit  = 1.0,
	GainPerKill = 5.0,
}

-- Enemies: world monster population + how hard they hit. A monster's hit scales
-- to its target so it stays a threat: BaseDamage + DamagePerLevel * targetLevel,
-- then reduced by the target's Defense stat (DefenceMitigation each point).
Config.Enemy = {
	Population         = 6,   -- thieves kept alive on the island
	AggroRange         = 75,  -- engage only when a player comes out to them
	LeashRange         = 55,  -- monsters won't chase further than this from their lair
	AttackRange        = 9,
	AttackInterval     = 1.5, -- seconds between a monster's hits
	MoveSpeed          = 12,  -- studs/sec chase speed
	RespawnDelay       = 240, -- thieves respawn 4 min after death
	BossRespawnDelay   = 900, -- the world boss respawns 15 min after death
	BaseDamage         = 8,
	DamagePerLevel     = 1.5,
	DefenceMitigation  = 0.5,
	BossDamageMult     = 2.0,
}

-- Safe zone: a no-aggro bubble centred on the fruit dealer (sized to cover the
-- spawn too). Monsters won't target or attack players standing inside it.
Config.SafeZone = {
	Radius = 16,
}

-- Kill rewards. Each enemy carries its own XP/Money in Enemies.luau; these are
-- global knobs if you want to scale everything at once.
Config.Rewards = {
	XPMult    = 1.0,
	MoneyMult = 1.0,
}

-- Loot RNG: a drop fires when a 0-100 roll is under the luck-boosted drop
-- chance; the roll's depth sets rarity (lower = rarer). The looted item stores
-- the roll % (shown instead of a name) + its rarity.
Config.Loot = {
	BaseDropChance     = 22,   -- drop % at 0 Luck
	LuckDropPerPoint   = 0.6,  -- + drop % per Luck point
	LuckRarityPerPoint = 0.04, -- widens the rare bands per Luck point
	Thresholds = { Mythic = 0.3, Legendary = 1.5, Epic = 5, Rare = 14, Uncommon = 30 },
}

-- World fruit spawns: floating pickups that despawn if left uncollected.
Config.FruitSpawn = {
	Population   = 4,
	DespawnAfter = 45, -- seconds before an uncollected fruit vanishes
	Interval     = 12, -- seconds between spawn attempts
}

-- Awakening (endgame): spend Fragments to permanently boost an owned fruit, once
-- its mastery is high enough. Awakened fruit moves deal DamageMult× damage.
Config.Awakening = {
	FragmentCost = 50,
	MasteryReq   = 60,
	DamageMult   = 1.5,
}

-- Raids / world events: how often a Sea Beast surfaces.
Config.Raid = {
	Interval = 900, -- seconds between Sea Beast summons (15 min, matching the boss cadence)
}

-- Rebirth (prestige): at a level gate, wipe Level/XP/allocated Stats for a
-- permanent, CAPPED XP multiplier + bonus skill points. "Keep multipliers safe"
-- => the boost is clamped to MaxBoost so it can never run away.
Config.Rebirth = {
	RequiredLevel         = 50,   -- minimum level before you may rebirth
	XPBoostPerRebirth     = 0.10, -- +10% XP per rebirth (multiplier = 1 + n * this)
	MaxBoost              = 5.0,  -- hard cap on the rebirth XP-multiplier bonus
	SkillPointsPerRebirth = 3,    -- skill points granted each rebirth
}

-- Skill tree: skill points are granted on level-up (+ on rebirth). The tree
-- graph itself lives in shared/data/Skills.luau.
Config.Skills = {
	PointsPerLevel = 1, -- skill points granted per level-up (alongside stat points)
}

-- Daily login reward: claim once per cooldown; miss longer than ResetSeconds and
-- the streak restarts at day 1. Server os.time() only, so it can't be cheated.
Config.DailyReward = {
	CooldownSeconds = 20 * 3600, -- earliest re-claim after a claim (20 h)
	ResetSeconds    = 48 * 3600, -- gap beyond which the streak resets to day 1
}

-- Economy ---------------------------------------------------------------
-- Three currencies, mirroring the design: common / raid-tier / progression.
Config.Currencies = {
	Money     = "Money",     -- easy: quests, NPCs, bosses
	Fragments = "Fragments", -- harder: raids, sea beasts -> awakenings, styles
	Valor     = "Valor",     -- progression-gated
}

-- Fruit dealer shop: how many fruits are on sale at once and how often the
-- stock rotates (seconds). Stock is rolled by rarity from the fruit catalog.
Config.Dealer = {
	Slots          = 6,
	RestockSeconds = 180,
}

-- Data persistence ------------------------------------------------------
Config.AutosaveInterval = 300 -- seconds (save chunks every 5 min; also refreshes the session lock)

-- Dev / testing scaffolding ---------------------------------------------
-- Temporary switches that make the Phase 2 combat slice testable before
-- Inventory (Phase 4) and Enemies (Phase 5) exist. Flip both off (or delete
-- DevSandbox) once those systems land.
Config.Dev = {
	GrantStarterFruit  = true,   -- auto-own + equip the starter fruit on join
	SpawnTrainingDummy = true,   -- spawn a respawning punching bag near spawn
	StartingMoney      = 250000, -- seed Money on join so the dealer is testable
	StartingLuck       = 10,     -- seed Luck so loot drops are visible while testing
}

return Config

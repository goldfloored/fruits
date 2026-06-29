--!strict
-- DataService.luau  ->  ServerScriptService.Server.services.DataService
--
-- Owns every player's profile: loads on join, autosaves on a timer, saves on
-- leave and on server shutdown. New profile fields added to TEMPLATE are
-- auto-filled into existing saves via reconcile(), so the schema can grow
-- without breaking old data.
--
-- Persistence model (a focused, self-contained ProfileService-style wrapper):
--   * Single chokepoint — NOTHING outside this file touches DataStoreService.
--   * Session locking — the stored value is { Data, Lock }. Loading ACQUIRES the
--     lock via UpdateAsync (refusing if another live server holds a fresh lock);
--     autosaves REFRESH it; leaving / shutdown RELEASES it. So two servers can't
--     own and clobber the same player's data.
--   * UpdateAsync everywhere (atomic read-modify-write) — money can't be lost to
--     a racing write.
--   * Every call is pcall'd with exponential-backoff retry; throttle errors just
--     fail the attempt and get retried.
--   * Studio fallback — DataStores are unavailable in unpublished places, so we
--     degrade to an in-memory MOCK store for testing; live behaviour is unchanged.
--   * Cache is cleared on release.

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local DataService = {}

-- Bump the version suffix if the schema ever changes incompatibly.
local STORE_NAME = "PlayerProfiles_v1"

-- This server's identity for the session lock (a unique GUID on live servers).
local JOB_ID = game.JobId
-- A lock not refreshed within this window is treated as dead (its server
-- crashed) and may be stolen. Must exceed the autosave/refresh interval.
local LOCK_STALE = 780 -- seconds (~13 min)
local ACQUIRE_ATTEMPTS = 5
local ACQUIRE_WAIT = 5  -- seconds between acquire retries

-- DataStores are unavailable in unpublished places / when Studio API access is
-- off, and GetDataStore THROWS there. In Studio we catch that and degrade to an
-- in-memory store so gameplay stays testable; a live server keeps the real
-- DataStore (and its fail-safe kick on read errors), so shipped behavior is
-- unchanged.
local store: DataStore? = nil
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	elseif RunService:IsStudio() then
		warn("[DataService] DataStore unavailable — using in-memory MOCK profiles "
			.. "(Studio only; publish + enable API access for real persistence).")
	else
		error("[DataService] DataStore unavailable in a live server: " .. tostring(result))
	end
end

-- Session-only profile cache backing the Studio in-memory fallback. Keyed by
-- userId so rejoining within the same session keeps your progress.
local memoryStore: { [number]: any } = {}

-- Canonical default profile. This is the single source of truth for the
-- player data shape. Add a field here and it propagates to everyone.
local TEMPLATE = {
	-- progression
	Level = 1,
	XP = 0,
	StatPoints = Config.StartingStatPoints,
	Stats = { Melee = 0, Defense = 0, Sword = 0, Gun = 0, Fruit = 0, Luck = 0 },

	-- currencies
	Currencies = { Money = 0, Fragments = 0, Valor = 0 },

	-- inventory
	OwnedFruits = {},        -- set of owned fruitIds: { [fruitId] = true }
	EquippedFruit = false,   -- fruitId or false (false = none; nil-safe for DataStore)
	OwnedSwords = {},
	EquippedSword = false,
	EquippedStyle = "Combat",

	-- gear slots (Phase 4): equipped Weapon/Shield + looted equipment inventory
	Equipment = { Weapon = "Rod", Shield = false }, -- "Rod" = starting weapon
	OwnedEquipment = {},     -- array of equipment items looted from monsters

	-- mastery: itemId -> mastery number
	Mastery = {},

	-- awakened fruits: fruitId -> true (Phase 6 endgame)
	AwakenedFruits = {},

	-- progression+ (rebirth / skills / areas / achievements / daily reward)
	Rebirths = 0,                                -- prestige count (drives a capped XP multiplier)
	SkillPoints = 0,                             -- unspent skill-tree points
	UnlockedSkills = {},                         -- skillId -> true (skill-tree graph nodes taken)
	UnlockedAreas = {},                          -- areaId -> true (gates opened)
	Achievements = {},                           -- achievementId -> true (earned)
	Kills = 0,                                   -- lifetime monster kills (achievement progress)
	DailyReward = { lastClaim = 0, streak = 0 }, -- os.time of last claim + current streak day

	-- quests: questId -> { status = "active"/"complete", count = n }
	QuestProgress = {},

	-- identity
	Faction = false,         -- "Pirate" | "Marine" | false (unchosen)
	Bounty = 0,

	-- meta
	PlaytimeSeconds = 0,
	JoinCount = 0,           -- used to verify persistence during testing
}

-- userId -> profile table (only present while the player is in-game)
local profiles: { [number]: any } = {}
local loadedCallbacks: { (player: Player, profile: any) -> () } = {}

-- Helpers ---------------------------------------------------------------

local function deepCopy(t: any): any
	local c = {}
	for k, v in pairs(t) do
		c[k] = (type(v) == "table") and deepCopy(v) or v
	end
	return c
end

-- Fill any keys missing from `data` using `template` (recursive).
local function reconcile(data: any, template: any): any
	for k, v in pairs(template) do
		if data[k] == nil then
			data[k] = (type(v) == "table") and deepCopy(v) or v
		elseif type(v) == "table" and type(data[k]) == "table" then
			reconcile(data[k], v)
		end
	end
	return data
end

-- One-off schema migrations that TEMPLATE defaults can't express. OwnedFruits
-- used to be an ARRAY of ids; it's now a SET { [id] = true }. Convert any legacy
-- array in place so returning players keep their fruits.
local function migrate(profile: any)
	local owned = profile.OwnedFruits
	if type(owned) == "table" and owned[1] ~= nil then
		local set = {}
		for _, id in ipairs(owned) do
			set[id] = true
		end
		profile.OwnedFruits = set
	end
end

-- Retry a DataStore call with exponential backoff (1, 2, 4, 8s). Throttle and
-- network errors throw, so they're caught here and retried.
local function retry(fn: () -> any, attempts: number?): (boolean, any)
	local n = attempts or 4
	local ok, result
	for i = 1, n do
		ok, result = pcall(fn)
		if ok then
			return true, result
		end
		task.wait(2 ^ (i - 1))
	end
	return false, result
end

local function keyFor(userId: number): string
	return "Player_" .. userId
end

-- Is `lock` held by a DIFFERENT live server and still fresh?
local function lockedElsewhere(lock: any): boolean
	return lock ~= nil and lock.JobId ~= JOB_ID and (os.time() - (lock.Time or 0)) < LOCK_STALE
end

-- Load / save -----------------------------------------------------------

local function loadProfile(player: Player): any?
	local userId = player.UserId
	local key = keyFor(userId)

	local data: any
	if store then
		local ds = store :: DataStore
		-- Acquire the session lock + read, atomically. Retry while another live
		-- server still holds a fresh lock (it may release in a moment).
		local stored: any = nil
		for _ = 1, ACQUIRE_ATTEMPTS do
			local got = false
			local ok, result = retry(function()
				return ds:UpdateAsync(key, function(s)
					s = s or { Data = nil, Lock = nil }
					if lockedElsewhere(s.Lock) then
						got = false
						return nil -- can't acquire; cancel the write, we'll retry
					end
					s.Lock = { JobId = JOB_ID, Time = os.time() }
					got = true
					return s
				end)
			end)
			if not ok then
				-- A FAILED read must never become a fresh profile, or we'd overwrite
				-- real data with defaults. Kick instead so they can safely rejoin.
				warn(("[DataService] Load failed for %s (%d): %s"):format(player.Name, userId, tostring(result)))
				player:Kick("Your data failed to load. Please rejoin.")
				return nil
			end
			if got then
				stored = result
				break
			end
			task.wait(ACQUIRE_WAIT)
		end
		if not stored then
			player:Kick("Your save is still active on another server. Please rejoin shortly.")
			return nil
		end
		data = stored.Data
	else
		-- In-memory fallback (Studio): reuse this session's snapshot if present.
		data = memoryStore[userId]
	end

	local profile = (data == nil) and deepCopy(TEMPLATE) or reconcile(data, TEMPLATE)
	migrate(profile)
	profile.JoinCount += 1
	profiles[userId] = profile

	print(("[DataService] Loaded %s — level %d, join #%d, money %d")
		:format(player.Name, profile.Level, profile.JoinCount, profile.Currencies.Money))

	return profile
end

-- Save the profile. `release` (used on leave/shutdown) drops the session lock so
-- another server can load immediately; otherwise the lock is refreshed.
local function saveProfile(userId: number, release: boolean?): boolean
	local profile = profiles[userId]
	if not profile then
		return false
	end
	if not store then
		-- In-memory fallback (Studio): snapshot so a rejoin this session restores.
		memoryStore[userId] = deepCopy(profile)
		return true
	end
	local ds = store :: DataStore
	local wrote = false
	local ok, err = retry(function()
		return ds:UpdateAsync(keyFor(userId), function(s)
			s = s or { Data = nil, Lock = nil }
			if lockedElsewhere(s.Lock) then
				wrote = false
				return nil -- another live server owns this session now; don't clobber
			end
			s.Data = profile
			s.Lock = release and nil or { JobId = JOB_ID, Time = os.time() }
			wrote = true
			return s
		end)
	end)
	if not ok then
		warn(("[DataService] Save FAILED for %d: %s"):format(userId, tostring(err)))
	elseif not wrote then
		warn(("[DataService] Save skipped for %d — session lock held by another server"):format(userId))
	end
	return ok and wrote
end

-- Public API ------------------------------------------------------------

-- Returns the in-memory profile, or nil if not loaded yet.
function DataService.get(player: Player): any?
	return profiles[player.UserId]
end

-- Yields until the profile is loaded (or timeout). Use from other services.
function DataService.waitFor(player: Player, timeout: number?): any?
	local deadline = os.clock() + (timeout or 10)
	while not profiles[player.UserId] and os.clock() < deadline do
		task.wait(0.1)
	end
	return profiles[player.UserId]
end

-- Manual mid-session save (keeps the lock).
function DataService.save(player: Player): boolean
	return saveProfile(player.UserId)
end

-- Register a callback fired once per player right after their profile loads.
-- StatService etc. hook in here to push initial state to the client.
function DataService.onProfileLoaded(fn: (player: Player, profile: any) -> ())
	table.insert(loadedCallbacks, fn)
end

local function fireLoaded(player: Player, profile: any)
	for _, cb in ipairs(loadedCallbacks) do
		task.spawn(cb, player, profile)
	end
end

-- Save + release the lock, then drop the cached profile.
local function releasePlayer(userId: number)
	saveProfile(userId, true)
	profiles[userId] = nil -- clear cache on release
end

function DataService.start()
	Players.PlayerAdded:Connect(function(player)
		local profile = loadProfile(player)
		if profile then
			fireLoaded(player, profile)
		end
	end)

	-- Catch players already present (Studio Play, or if start() runs late).
	for _, player in ipairs(Players:GetPlayers()) do
		if not profiles[player.UserId] then
			task.spawn(function()
				local profile = loadProfile(player)
				if profile then
					fireLoaded(player, profile)
				end
			end)
		end
	end

	Players.PlayerRemoving:Connect(function(player)
		releasePlayer(player.UserId)
	end)

	-- Autosave loop (refreshes the lock too). Saves spread out so a full server
	-- doesn't burst the write throttle.
	task.spawn(function()
		while true do
			task.wait(Config.AutosaveInterval)
			for userId in pairs(profiles) do
				saveProfile(userId)
				task.wait(1)
			end
		end
	end)

	-- Shutdown backstop for live servers: release every session so the next
	-- server can load without waiting for the lock to go stale. In Studio,
	-- PlayerRemoving already handles the save when you stop Play.
	game:BindToClose(function()
		if RunService:IsStudio() then
			return
		end
		for userId in pairs(profiles) do
			task.spawn(releasePlayer, userId)
		end
		task.wait(5)
	end)

	print("[DataService] started")
end

return DataService

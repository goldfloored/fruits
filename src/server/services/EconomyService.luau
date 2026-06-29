--!strict
-- EconomyService.luau  ->  ServerScriptService.Server.services.EconomyService
--
-- The single owner of player currency. Every balance change — quest payout,
-- dealer purchase, drop, trade — flows through grant/spend/transfer here, so
-- nothing else mutates balances, the client is always told, and every change is
-- written to an in-memory transaction LEDGER for audit / anti-cheat. Balances
-- live on the profile (persisted by DataService); valid currencies are
-- Config.Currencies (Money / Fragments / Valor).
--
-- Invariants enforced here, so no caller can break them:
--   * All currency MATH happens on the server — a client never sends an amount.
--   * Amounts must be POSITIVE and finite — a negative/NaN grant or spend is
--     rejected, so there's no "spend -100 to gain money" exploit.
--   * A balance can never drop below 0 (spend fails rather than overdraw).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local DataService = require(script.Parent.DataService)

local EconomyService = {}

-- One row of the transaction ledger.
type LedgerEntry = {
	time: number,    -- os.time() at the change
	userId: number,
	currency: string,
	delta: number,   -- +grant / -spend
	balance: number, -- resulting balance
	reason: string,  -- caller tag, e.g. "dealer:buy:ember" / "trade:in:123"
}

-- Append-only audit log of every balance change, newest last. Capped so long
-- uptime can't grow it without bound — the oldest rows fall off.
local ledger: { LedgerEntry } = {}
local MAX_LEDGER = 1000

-- True if `currency` is one of the declared Config.Currencies.
local function isCurrency(currency: string): boolean
	return Config.Currencies[currency] ~= nil
end

-- A positive, finite number? Guards every mutation so a malformed or negative
-- amount can never reach a balance.
local function isValidAmount(amount: any): boolean
	return type(amount) == "number" and amount == amount and amount > 0 and amount < math.huge
end

-- Write one row to the ledger (echoed to the console in Studio so the audit
-- trail is visible while testing). Trims the oldest rows past MAX_LEDGER.
local function record(userId: number, currency: string, delta: number, balance: number, reason: string)
	table.insert(ledger, {
		time = os.time(), userId = userId, currency = currency,
		delta = delta, balance = balance, reason = reason,
	})
	while #ledger > MAX_LEDGER do
		table.remove(ledger, 1)
	end
	if RunService:IsStudio() then
		print(("[Economy] user %d  %s %+d -> %d  (%s)"):format(userId, currency, delta, balance, reason))
	end
end

-- Send the player's full balance table to their client, and mirror each balance
-- onto a replicated attribute (Currency_<name>) for easy HUD binding.
local function push(player: Player, profile: any)
	local update = Remotes.get("CurrencyUpdate") :: RemoteEvent
	update:FireClient(player, profile.Currencies)
	for name, amount in pairs(profile.Currencies) do
		player:SetAttribute("Currency_" .. name, amount)
	end
end

-- Current balance of one currency (0 if not loaded / unknown currency).
function EconomyService.get(player: Player, currency: string): number
	local profile = DataService.get(player)
	if not profile or not isCurrency(currency) then
		return 0
	end
	return profile.Currencies[currency] or 0
end

-- Can the player afford `amount` of `currency`?
function EconomyService.canAfford(player: Player, currency: string, amount: number): boolean
	return EconomyService.get(player, currency) >= amount
end

-- Add currency (payouts, drops, trades). `reason` tags the ledger row. Rejects
-- non-positive/invalid amounts. Returns true if the balance actually changed.
function EconomyService.grant(player: Player, currency: string, amount: number, reason: string?): boolean
	if not isValidAmount(amount) then
		return false
	end
	local profile = DataService.get(player)
	if not profile or not isCurrency(currency) then
		return false
	end
	local balance = (profile.Currencies[currency] or 0) + amount
	profile.Currencies[currency] = balance
	record(player.UserId, currency, amount, balance, reason or "grant")
	push(player, profile)
	return true
end

-- Deduct currency if affordable. Rejects non-positive amounts (so a negative
-- "spend" can't be used to GAIN money). Returns true on success, false if the
-- amount is invalid or the player is too poor; the balance never goes below 0.
function EconomyService.spend(player: Player, currency: string, amount: number, reason: string?): boolean
	if not isValidAmount(amount) then
		return false
	end
	local profile = DataService.get(player)
	if not profile or not isCurrency(currency) then
		return false
	end
	local have = profile.Currencies[currency] or 0
	if have < amount then
		return false
	end
	local balance = have - amount
	profile.Currencies[currency] = balance
	record(player.UserId, currency, -amount, balance, reason or "spend")
	push(player, profile)
	return true
end

-- Move currency between two players (used by trading). Verifies the sender can
-- afford it FIRST, then does spend+grant with no yield between, so it can't
-- half-complete. Returns true on success.
function EconomyService.transfer(from: Player, to: Player, currency: string, amount: number, reason: string?): boolean
	if not isValidAmount(amount) then
		return false
	end
	if not EconomyService.canAfford(from, currency, amount) then
		return false
	end
	local tag = reason or "transfer"
	if not EconomyService.spend(from, currency, amount, tag .. ":out:" .. tostring(to.UserId)) then
		return false
	end
	EconomyService.grant(to, currency, amount, tag .. ":in:" .. tostring(from.UserId))
	return true
end

-- Read the ledger, newest first (most recent `limit` rows). Pass a player to
-- filter to just their transactions. For audit / debugging / an admin panel.
function EconomyService.getLedger(player: Player?, limit: number?): { LedgerEntry }
	local out: { LedgerEntry } = {}
	local want = limit or 50
	for i = #ledger, 1, -1 do
		local e = ledger[i]
		if player == nil or e.userId == player.UserId then
			table.insert(out, e)
			if #out >= want then
				break
			end
		end
	end
	return out
end

function EconomyService.start()
	-- Sync balances to each client as they load in.
	DataService.onProfileLoaded(function(player, profile)
		push(player, profile)
	end)

	print("[EconomyService] started")
end

return EconomyService

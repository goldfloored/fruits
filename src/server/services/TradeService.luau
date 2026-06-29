--!strict
-- TradeService.luau  ->  ServerScriptService.Server.services.TradeService
--
-- Server-authoritative player-to-player trading. A trade is a small state
-- machine with THREE phases:
--
--   1. INVITE     A requests a trade with the nearest player B. B gets a prompt
--                 and either accepts (-> NEGOTIATE) or declines (-> closed).
--   2. NEGOTIATE  Both sides add/remove owned fruits and set a Money amount in
--                 their offer. ANY edit to either offer LOCKS the window: both
--                 "confirmed" flags reset, so you can never confirm an offer that
--                 changed after you last looked at it.
--   3. CONFIRM    Both press Confirm. The instant BOTH are confirmed the server
--                 RE-VALIDATES everything (ownership, affordability, and that the
--                 receiver doesn't already own an incoming fruit) and then swaps
--                 the goods in one synchronous, yield-free step so it can never
--                 half-complete. Then the trade closes.
--
-- The client never moves items itself — it only names fruitIds / a Money amount
-- in its offer. The server re-checks real ownership against the profile and does
-- the transfer authoritatively (the "clone via server storage" idea: the owning
-- side reconstructs each item rather than trusting a client-sent object). All
-- currency math goes through EconomyService, which ledgers every leg.

local Players = game:GetService("Players")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Config = require(Shared:WaitForChild("Config"))

local DataService = require(script.Parent.DataService)
local InventoryService = require(script.Parent.InventoryService)
local EconomyService = require(script.Parent.EconomyService)

local TradeService = {}

-- How close two players must be for a trade request to reach someone.
local TRADE_RANGE = 40
-- Cap fruits per offer so the UI + payloads stay sane.
local MAX_OFFER_FRUITS = 8

-- One player's half of a trade.
type Side = {
	player: Player,
	fruits: { [string]: boolean }, -- offered fruitIds (a set)
	money: number,                 -- offered Money
	confirmed: boolean,            -- pressed Confirm on the CURRENT offer
}

-- A live trade between two players.
type Session = {
	id: number,
	a: Side, -- initiator
	b: Side, -- invitee
	state: string, -- "invite" | "negotiate"
}

local sessions: { [number]: Session } = {}
-- userId -> session, so a player is in at most one trade and lookups are O(1).
local byPlayer: { [number]: Session } = {}
local nextId = 1

-- Helpers ---------------------------------------------------------------

local function newSide(player: Player): Side
	return { player = player, fruits = {}, money = 0, confirmed = false }
end

-- The caller's side + the other side of their session (nil if not trading).
local function sidesFor(player: Player): (Session?, Side?, Side?)
	local session = byPlayer[player.UserId]
	if not session then
		return nil, nil, nil
	end
	if session.a.player == player then
		return session, session.a, session.b
	end
	return session, session.b, session.a
end

-- Resolve one side to a wire snapshot (fruit set -> sorted array for the UI).
local function snapshot(side: Side): any
	local fruits = {}
	for id in pairs(side.fruits) do
		table.insert(fruits, id)
	end
	table.sort(fruits)
	return { name = side.player.Name, fruits = fruits, money = side.money, confirmed = side.confirmed }
end

-- Push the current session state to both clients, each from its own viewpoint.
local function broadcast(session: Session)
	local update = Remotes.get("TradeUpdate") :: RemoteEvent
	local aSnap, bSnap = snapshot(session.a), snapshot(session.b)
	update:FireClient(session.a.player, { state = session.state, you = aSnap, them = bSnap })
	update:FireClient(session.b.player, { state = session.state, you = bSnap, them = aSnap })
end

-- A short toast to a player (reuses the Notify remote the HUD already listens on).
local function notify(player: Player, text: string)
	local n = Remotes.get("Notify") :: RemoteEvent
	n:FireClient(player, { text = text })
end

-- End a session and tell both sides why. Clears all bookkeeping.
local function close(session: Session, reason: string)
	local update = Remotes.get("TradeUpdate") :: RemoteEvent
	for _, side in ipairs({ session.a, session.b }) do
		byPlayer[side.player.UserId] = nil
		if side.player.Parent then
			update:FireClient(side.player, { state = "closed", reason = reason })
		end
	end
	sessions[session.id] = nil
end

-- Lock-on-edit: any change to either offer drops both confirmations, so nobody
-- ever confirms a stale offer.
local function resetConfirms(session: Session)
	session.a.confirmed = false
	session.b.confirmed = false
end

-- Phase 1: invite -------------------------------------------------------

-- Nearest other player to `from` within TRADE_RANGE (needs both characters).
local function nearestPlayer(from: Player): Player?
	local fromChar = from.Character
	local fromRoot = fromChar and fromChar:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not fromRoot then
		return nil
	end
	local best: Player? = nil
	local bestDist = TRADE_RANGE
	for _, other in ipairs(Players:GetPlayers()) do
		if other ~= from then
			local char = other.Character
			local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				local d = (root.Position - fromRoot.Position).Magnitude
				if d <= bestDist then
					best, bestDist = other, d
				end
			end
		end
	end
	return best
end

-- A requests a trade with the nearest eligible player.
local function request(from: Player)
	if byPlayer[from.UserId] then
		notify(from, "You're already in a trade.")
		return
	end
	local target = nearestPlayer(from)
	if not target then
		notify(from, "No player nearby to trade with.")
		return
	end
	if byPlayer[target.UserId] then
		notify(from, target.Name .. " is busy in another trade.")
		return
	end
	local session: Session = { id = nextId, a = newSide(from), b = newSide(target), state = "invite" }
	nextId += 1
	sessions[session.id] = session
	byPlayer[from.UserId] = session
	byPlayer[target.UserId] = session

	local update = Remotes.get("TradeUpdate") :: RemoteEvent
	update:FireClient(target, { state = "invite", from = from.Name })
	update:FireClient(from, { state = "waiting", to = target.Name })
end

-- B answers the invite.
local function respond(player: Player, accept: boolean)
	local session = byPlayer[player.UserId]
	-- Only the invitee answers, and only while still inviting.
	if not session or session.state ~= "invite" or session.b.player ~= player then
		return
	end
	if accept then
		session.state = "negotiate"
		broadcast(session)
	else
		close(session, "declined")
	end
end

-- Phase 2: negotiate ----------------------------------------------------

-- Add or remove one of YOUR owned fruits from your offer.
local function offerFruit(player: Player, fruitId: string, add: boolean)
	local session, you = sidesFor(player)
	if not session or session.state ~= "negotiate" or not you then
		return
	end
	if add then
		if not InventoryService.owns(player, fruitId) then
			return -- can't offer what you don't own
		end
		local count = 0
		for _ in pairs(you.fruits) do
			count += 1
		end
		if count >= MAX_OFFER_FRUITS then
			return
		end
		you.fruits[fruitId] = true
	else
		you.fruits[fruitId] = nil
	end
	resetConfirms(session)
	broadcast(session)
end

-- Set the Money in YOUR offer (clamped to a non-negative integer you can afford).
local function offerMoney(player: Player, amount: number)
	local session, you = sidesFor(player)
	if not session or session.state ~= "negotiate" or not you then
		return
	end
	if type(amount) ~= "number" or amount ~= amount then
		return
	end
	local have = EconomyService.get(player, Config.Currencies.Money)
	you.money = math.clamp(math.floor(amount), 0, have)
	resetConfirms(session)
	broadcast(session)
end

-- Phase 3: confirm ------------------------------------------------------

-- Can a side still deliver everything it offered (ownership + funds)?
local function sideDeliverable(side: Side): boolean
	for fruitId in pairs(side.fruits) do
		if not InventoryService.owns(side.player, fruitId) then
			return false
		end
	end
	if side.money > 0 and not EconomyService.canAfford(side.player, Config.Currencies.Money, side.money) then
		return false
	end
	return true
end

-- Space check: the RECEIVER must not already own an incoming fruit (a dup would
-- be destroyed, since a player holds at most one of each fruit).
local function receiverHasRoom(receiver: Player, incoming: { [string]: boolean }): boolean
	for fruitId in pairs(incoming) do
		if InventoryService.owns(receiver, fruitId) then
			return false
		end
	end
	return true
end

-- Both confirmed: re-validate then execute the swap (or bounce it).
local function finalize(session: Session)
	local a, b = session.a, session.b
	if not a.player.Parent or not b.player.Parent then
		close(session, "player_left")
		return
	end
	-- Re-validate EVERYTHING before touching anything, so the swap can't half-apply.
	if not sideDeliverable(a) or not sideDeliverable(b)
		or not receiverHasRoom(b.player, a.fruits)
		or not receiverHasRoom(a.player, b.fruits) then
		resetConfirms(session)
		notify(a.player, "Trade failed — an item or balance changed.")
		notify(b.player, "Trade failed — an item or balance changed.")
		broadcast(session)
		return
	end

	-- Execute: pure in-memory profile edits + currency transfers, no yields, so
	-- this whole block is effectively atomic.
	for fruitId in pairs(a.fruits) do
		InventoryService.remove(a.player, fruitId)
		InventoryService.give(b.player, fruitId)
	end
	for fruitId in pairs(b.fruits) do
		InventoryService.remove(b.player, fruitId)
		InventoryService.give(a.player, fruitId)
	end
	if a.money > 0 then
		EconomyService.transfer(a.player, b.player, Config.Currencies.Money, a.money, "trade")
	end
	if b.money > 0 then
		EconomyService.transfer(b.player, a.player, Config.Currencies.Money, b.money, "trade")
	end

	-- Persist both right away so a crash can't undo the swap (non-blocking).
	task.spawn(DataService.save, a.player)
	task.spawn(DataService.save, b.player)

	close(session, "complete")
end

-- Set/clear YOUR confirmation. Once both sides are confirmed, finalize.
local function setConfirm(player: Player, confirmed: boolean)
	local session, you = sidesFor(player)
	if not session or session.state ~= "negotiate" or not you then
		return
	end
	you.confirmed = confirmed
	if session.a.confirmed and session.b.confirmed then
		finalize(session)
	else
		broadcast(session)
	end
end

-- Either side bails.
local function cancel(player: Player)
	local session = byPlayer[player.UserId]
	if session then
		close(session, "cancelled")
	end
end

-- Wiring ----------------------------------------------------------------

function TradeService.start()
	local action = Remotes.get("TradeAction") :: RemoteEvent
	action.OnServerEvent:Connect(function(player, payload)
		if type(payload) ~= "table" then
			return
		end
		local act = payload.action
		if act == "request" then
			request(player)
		elseif act == "respond" then
			respond(player, payload.accept == true)
		elseif act == "offerFruit" and type(payload.fruitId) == "string" then
			offerFruit(player, payload.fruitId, payload.add == true)
		elseif act == "offerMoney" and type(payload.amount) == "number" then
			offerMoney(player, payload.amount)
		elseif act == "confirm" then
			setConfirm(player, payload.confirmed ~= false)
		elseif act == "cancel" then
			cancel(player)
		end
	end)

	-- If a trading player leaves, tear the trade down so the other isn't stuck.
	Players.PlayerRemoving:Connect(function(player)
		local session = byPlayer[player.UserId]
		if session then
			close(session, "player_left")
		end
	end)

	print("[TradeService] started")
end

return TradeService

--!strict
-- Remotes.luau  (ReplicatedStorage.Shared.Remotes)
-- Central registry for every RemoteEvent / RemoteFunction in the game.
-- The server builds them on require; both sides fetch them via Remotes.get(name).
--
-- Add a new remote = add ONE line to DEFINITIONS. Nothing else changes.

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FOLDER_NAME = "Remotes"

-- "Event" -> RemoteEvent,  "Function" -> RemoteFunction
local DEFINITIONS: { [string]: string } = {
	AbilityRequest = "Event",    -- client -> server: {moveId, aimCFrame, timestamp}
	BasicAttack    = "Event",    -- client -> server: {aimCFrame, timestamp} (weapon M1)
	AbilityFired   = "Event",    -- server -> clients: {userId, moveId, origin} (VFX)
	DamageDealt    = "Event",    -- server -> client: {targetId, amount, isCrit}
	EquipFruit     = "Event",    -- client -> server: {fruitId}
	BuyItem        = "Function", -- client -> server: (shopId, itemId) -> success, reason
	QuestAction    = "Event",    -- client -> server: {action, questId}
	StatUpdate     = "Event",    -- server -> client: {level, xp, stats, currencies}
	MasteryUpdate  = "Event",    -- server -> client: {itemId, mastery, unlockedMove?}
	InventoryUpdate = "Event",   -- server -> client: {owned, equipped}
	CurrencyUpdate  = "Event",   -- server -> client: {Money, Fragments, Valor}
	DealerStock     = "Event",   -- server -> client: {shopId, stock={{itemId,price,rarity,name}}}
	GetDealerStock  = "Function",-- client -> server: () -> {shopId, stock} (fresh pull on shop open)
	QuestUpdate     = "Event",   -- server -> client: {quests={{id,title,progress,goal,done}}}
	AwakenFruit     = "Function",-- client -> server: (fruitId) -> ok, reason
	Notify          = "Event",   -- server -> client: {text, color} world-event toast
	TradeAction     = "Event",   -- client -> server: {action=request/respond/offerFruit/offerMoney/confirm/cancel, ...}
	TradeUpdate     = "Event",   -- server -> client: trade state {state, you, them} | invite | waiting | closed
	LevelUp         = "Event",   -- server -> client: {level} fired when a level is gained
	SkillTreeUpdate = "Event",   -- server -> client: {points, unlocked={skillId=true}}
	UnlockSkill     = "Function",-- client -> server: (skillId) -> ok, reason
	Rebirth         = "Function",-- client -> server: () -> ok, reason
	RebirthUpdate   = "Event",   -- server -> client: {count, multiplier}
	AchievementUpdate = "Event", -- server -> client: {unlocked={id=true}, justUnlocked?=id}
	AreaUpdate      = "Event",   -- server -> client: {unlocked={areaId=true}, justUnlocked?=areaId}
	DailyRewardUpdate = "Event", -- server -> client: {canClaim, streak, nextInSeconds, reward}
	ClaimDailyReward  = "Function", -- client -> server: () -> ok, rewardLabel|reason
	GetMapData      = "Function",-- client -> server: () -> {tex, bounds, pixels(string), landmarks}; server-baked once + cached (streaming-safe)
	ChooseFaction   = "Function",-- client -> server: (faction) -> ok, reason  (Pirate/Marine, one-time)
	FactionUpdate   = "Event",   -- server -> client: {faction, bounty}
}

local Remotes = {}

local function getFolder(): Folder
	if RunService:IsServer() then
		local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
		if not folder then
			folder = Instance.new("Folder")
			folder.Name = FOLDER_NAME
			folder.Parent = ReplicatedStorage
		end
		return folder :: Folder
	end
	return ReplicatedStorage:WaitForChild(FOLDER_NAME) :: Folder
end

-- On the server only: instantiate every declared remote up front.
if RunService:IsServer() then
	local folder = getFolder()
	for name, kind in pairs(DEFINITIONS) do
		if not folder:FindFirstChild(name) then
			local remote = Instance.new(kind == "Function" and "RemoteFunction" or "RemoteEvent")
			remote.Name = name
			remote.Parent = folder
		end
	end
end

-- Fetch a remote by name. Works on server and client.
function Remotes.get(name: string): Instance
	assert(DEFINITIONS[name], "[Remotes] Unknown remote: " .. tostring(name))
	return getFolder():WaitForChild(name)
end

return Remotes

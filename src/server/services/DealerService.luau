--!strict
-- DealerService.luau  ->  ServerScriptService.Server.services.DealerService
--
-- The fruit dealer shop and its physical merchant. Holds a rotating stock of
-- fruits rolled by rarity, restocks on a clock, spawns a merchant NPC next to
-- spawn (a ProximityPrompt opens the shop client-side), and fulfils purchases
-- via the BuyItem remote: validate shop + stock + ownership + funds, then
-- EconomyService.spend + InventoryService.give. All money and inventory changes
-- go through those services, so the dealer never touches them directly.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Fruits = require(Shared:WaitForChild("data"):WaitForChild("Fruits"))

local EconomyService = require(script.Parent.EconomyService)
local InventoryService = require(script.Parent.InventoryService)

local DealerService = {}

local SHOP_ID = "fruit_dealer"
local CURRENCY = Config.Currencies.Money
local MERCHANT_NAME = "FruitDealer"

-- itemId -> price for the fruits currently on sale (shared across all players).
local stock: { [string]: number } = {}

-- Roll a fresh, deduped stock of Config.Dealer.Slots fruits, priced from each
-- fruit's rarity-derived price.
local function rollStock()
	stock = {}
	local count, guard = 0, 0
	while count < Config.Dealer.Slots and guard < 200 do
		guard += 1
		local fruit = Fruits.roll()
		if stock[fruit.id] == nil then
			stock[fruit.id] = fruit.price or 0
			count += 1
		end
	end
end

-- Snapshot the stock as a client-friendly array for the shop UI.
local function stockList(): { any }
	local list = {}
	for itemId, price in pairs(stock) do
		local fruit = Fruits.get(itemId)
		table.insert(list, {
			itemId = itemId,
			price = price,
			rarity = fruit and fruit.rarity or "Common",
			name = fruit and fruit.name or itemId,
		})
	end
	return list
end

-- Push the current stock to one client, or all clients when player is nil.
local function broadcast(player: Player?)
	local dealerStock = Remotes.get("DealerStock") :: RemoteEvent
	local payload = { shopId = SHOP_ID, stock = stockList() }
	if player then
		dealerStock:FireClient(player, payload)
	else
		dealerStock:FireAllClients(payload)
	end
end

-- Roll new stock and tell everyone.
function DealerService.restock()
	rollStock()
	broadcast(nil)
end

-- Resolve a BuyItem(shopId, itemId) request into ok, reason.
local function onBuy(player: Player, shopId: string, itemId: string): (boolean, string)
	if shopId ~= SHOP_ID then
		return false, "unknown_shop"
	end
	-- Server-side distance check: you must actually be standing at the merchant.
	-- Don't trust that the client only fires BuyItem from the (proximity-gated) UI.
	local merchant = Workspace:FindFirstChild(MERCHANT_NAME)
	local mroot = merchant and merchant:IsA("Model") and merchant.PrimaryPart
	local char = player.Character
	local proot = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not mroot or not proot or (mroot.Position - (proot :: BasePart).Position).Magnitude > 24 then
		return false, "too_far"
	end
	local price = stock[itemId]
	if price == nil then
		return false, "out_of_stock"
	end
	if InventoryService.owns(player, itemId) then
		return false, "already_owned"
	end
	if not EconomyService.spend(player, CURRENCY, price, "dealer:" .. itemId) then
		return false, "insufficient_funds"
	end
	InventoryService.give(player, itemId)
	return true, "ok"
end

-- Where the merchant stands: a few studs to the side of the spawn pad, on top of
-- it, facing back toward the player. Falls back near the world origin.
local function merchantCFrame(): CFrame
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true) :: BasePart?
	if not spawn then
		return CFrame.new(10, 6, -18)
	end
	local center = spawn.Position
	local topY = center.Y + spawn.Size.Y / 2 + 2 -- stand the 4-tall body on the pad
	local right = spawn.CFrame.RightVector * Vector3.new(1, 0, 1)
	local dir = right.Magnitude > 0 and right.Unit or Vector3.new(1, 0, 0)
	local pos = Vector3.new(center.X, topY, center.Z) + dir * 10
	return CFrame.lookAt(pos, Vector3.new(center.X, topY, center.Z))
end

-- Build the merchant NPC: a simple anchored figure with a name tag and a
-- ProximityPrompt the client watches to open the shop.
local function buildMerchant(base: CFrame): Model
	local model = Instance.new("Model")
	model.Name = MERCHANT_NAME

	local body = Instance.new("Part")
	body.Name = "HumanoidRootPart"
	body.Size = Vector3.new(2.4, 4, 1.6)
	body.Anchored = true
	body.CFrame = base
	body.Material = Enum.Material.Fabric
	body.BrickColor = BrickColor.new("Earth green")
	body.Parent = model

	local head = Instance.new("Part")
	head.Name = "Head"
	head.Shape = Enum.PartType.Ball
	head.Size = Vector3.new(1.6, 1.6, 1.6)
	head.Anchored = true
	head.CFrame = base * CFrame.new(0, 2.6, 0)
	head.BrickColor = BrickColor.new("Light orange")
	head.Parent = model

	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(190, 42)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 3.6, 0)
	billboard.AlwaysOnTop = true
	billboard.Parent = head
	local tag = Instance.new("TextLabel")
	tag.Size = UDim2.fromScale(1, 1)
	tag.BackgroundTransparency = 1
	tag.Text = "Fruit Dealer"
	tag.TextColor3 = Color3.fromRGB(255, 230, 150)
	tag.TextStrokeTransparency = 0.4
	tag.TextScaled = true
	tag.Font = Enum.Font.GothamBold
	tag.Parent = billboard

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "FruitDealerPrompt"
	prompt.ActionText = "Open Shop"
	prompt.ObjectText = "Fruit Dealer"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt.Parent = body

	model.PrimaryPart = body
	return model
end

local function spawnMerchant()
	local existing = Workspace:FindFirstChild(MERCHANT_NAME)
	if existing then
		existing:Destroy()
	end
	local model = buildMerchant(merchantCFrame())
	model.Parent = Workspace
end

function DealerService.start()
	rollStock()
	spawnMerchant()

	-- BuyItem is a RemoteFunction: client invokes, server answers ok, reason.
	local buyItem = Remotes.get("BuyItem") :: RemoteFunction
	buyItem.OnServerInvoke = function(player, shopId, itemId)
		if type(shopId) ~= "string" or type(itemId) ~= "string" then
			return false, "bad_request"
		end
		return onBuy(player, shopId, itemId)
	end

	-- GetDealerStock lets the shop UI pull the current stock on open.
	local getStock = Remotes.get("GetDealerStock") :: RemoteFunction
	getStock.OnServerInvoke = function(_player)
		return { shopId = SHOP_ID, stock = stockList() }
	end

	-- Also push stock to each player as they join (and any already in).
	Players.PlayerAdded:Connect(broadcast)
	for _, player in ipairs(Players:GetPlayers()) do
		broadcast(player)
	end

	-- Rotate stock on the restock clock.
	task.spawn(function()
		while true do
			task.wait(Config.Dealer.RestockSeconds)
			DealerService.restock()
		end
	end)

	print("[DealerService] started")
end

return DealerService

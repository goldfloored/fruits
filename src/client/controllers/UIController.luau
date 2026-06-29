--!strict
-- UIController.luau  ->  StarterPlayerScripts.Client.controllers.UIController
--
-- All the on-screen UI for Phase 4: an always-visible Inventory button + Money
-- readout, the Inventory window (All Fruits catalog coloured by rarity + an
-- Equipment tab showing the character with Weapon/Shield slots and a looted-gear
-- list), and the Fruit Dealer shop window (opened by the merchant's prompt). It
-- reads cached state from InventoryController + the shared data and drives
-- equip/buy through InventoryController, re-rendering on onChanged.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Fruits = require(Shared:WaitForChild("data"):WaitForChild("Fruits"))
local Rarities = require(Shared:WaitForChild("data"):WaitForChild("Rarities"))
local Weapons = require(Shared:WaitForChild("data"):WaitForChild("Weapons"))

local InventoryController = require(script.Parent:WaitForChild("InventoryController"))

local LocalPlayer = Players.LocalPlayer

local UIController = {}

-- palette
local BG0 = Color3.fromRGB(26, 28, 36)
local BG1 = Color3.fromRGB(38, 41, 52)
local BG2 = Color3.fromRGB(52, 56, 70)
local ACCENT = Color3.fromRGB(86, 132, 255)
local TEXT = Color3.fromRGB(236, 239, 245)
local DIM = Color3.fromRGB(165, 170, 186)
local GOOD = Color3.fromRGB(104, 206, 124)
local GOLD = Color3.fromRGB(255, 214, 120)

-- Terse Instance factory: make(class, props, {children}).
local function make(className: string, props: { [string]: any }?, children: { Instance }?): any
	local inst = Instance.new(className)
	if props then
		for k, v in pairs(props) do
			(inst :: any)[k] = v
		end
	end
	if children then
		for _, c in ipairs(children) do
			c.Parent = inst
		end
	end
	return inst
end

-- A rounded corner of radius r.
local function corner(r: number): UICorner
	return make("UICorner", { CornerRadius = UDim.new(0, r) })
end

-- Thousands-separated integer ("250000" -> "250,000").
local function comma(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

-- The catalog sorted by rarity tier then name, for stable display.
local function sortedFruits(): { any }
	local rank: { [string]: number } = {}
	for i, r in ipairs(Rarities.Order) do
		rank[r] = i
	end
	local list = {}
	for _, f in pairs(Fruits.all) do
		table.insert(list, f)
	end
	table.sort(list, function(a, b)
		if a.rarity ~= b.rarity then
			return (rank[a.rarity] or 99) < (rank[b.rarity] or 99)
		end
		return a.name < b.name
	end)
	return list
end

-- The set of fruit ids the player owns.
local function ownedSet(): { [string]: boolean }
	local s = {}
	-- getOwned() is already a { [fruitId] = true } set; copy it straight through.
	for id in pairs(InventoryController.getOwned()) do
		s[id] = true
	end
	return s
end

-- Remove every non-layout child of a frame (clears a list/grid before refill).
local function clearList(frame: Instance)
	for _, c in ipairs(frame:GetChildren()) do
		if not c:IsA("UILayout") and not c:IsA("UIPadding") then
			c:Destroy()
		end
	end
end

-- runtime refs (filled in build)
local screenGui: ScreenGui
local moneyLabel: TextLabel
local levelLabel: TextLabel
local fragmentsLabel: TextLabel
local questTracker: Frame
local awakenBtn: TextButton
local invWindow: Frame
local allScroll: ScrollingFrame
local equipPane: Frame
local leftList: ScrollingFrame
local charViewport: ViewportFrame
local weaponVal: TextLabel
local shieldVal: TextLabel
local allTabBtn: TextButton
local equipTabBtn: TextButton
local shopWindow: Frame
local shopScroll: ScrollingFrame
local shopMoney: TextLabel
local shopStock: { any } = {}

-- A catalog card for the All Fruits grid, coloured by rarity. The whole card is
-- a button: clicking a fruit you OWN equips it (server re-validates).
local function fruitCard(fruit: any, owned: boolean, isEquipped: boolean): TextButton
	local rc = Rarities.color(fruit.rarity)
	local statusText = isEquipped and "Equipped" or (owned and "Tap to equip" or "")
	local statusColor = isEquipped and GOOD or (owned and ACCENT or DIM)
	local card = make("TextButton", {
		Name = fruit.id, BackgroundColor3 = BG1, BorderSizePixel = 0, AutoButtonColor = owned, Text = "",
	}, {
		corner(8),
		make("UIStroke", { Color = rc, Thickness = isEquipped and 2 or 1, Transparency = owned and 0 or 0.35 }),
		make("Frame", { BackgroundColor3 = rc, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 8) }, { corner(8) }),
		make("TextLabel", {
			BackgroundTransparency = 1, Position = UDim2.new(0, 8, 0, 14), Size = UDim2.new(1, -16, 0, 18),
			Font = Enum.Font.GothamMedium, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = TEXT, Text = fruit.name, TextTruncate = Enum.TextTruncate.AtEnd,
		}),
		make("TextLabel", {
			BackgroundTransparency = 1, Position = UDim2.new(0, 8, 0, 35), Size = UDim2.new(1, -16, 0, 15),
			Font = Enum.Font.GothamMedium, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = rc, Text = fruit.rarity,
		}),
		make("TextLabel", {
			BackgroundTransparency = 1, Position = UDim2.new(0, 8, 0, 51), Size = UDim2.new(1, -16, 0, 15),
			Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = DIM, Text = fruit.type,
		}),
		make("TextLabel", {
			BackgroundTransparency = 1, Position = UDim2.new(0, 8, 1, -20), Size = UDim2.new(1, -16, 0, 15),
			Font = Enum.Font.GothamMedium, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = statusColor, Text = statusText,
		}),
	})
	if owned and not isEquipped then
		card.Activated:Connect(function()
			InventoryController.equip(fruit.id)
		end)
	end
	return card
end

-- Rebuild the All Fruits grid from the catalog + owned/equipped state.
local function refreshAll()
	clearList(allScroll)
	local owned = ownedSet()
	local equipped = InventoryController.getEquipped()
	for _, fruit in ipairs(sortedFruits()) do
		fruitCard(fruit, owned[fruit.id] == true, equipped == fruit.id).Parent = allScroll
	end
end

-- Rebuild the character preview inside the Equipment tab's viewport.
local function refreshCharViewport()
	for _, c in ipairs(charViewport:GetChildren()) do
		if c:IsA("WorldModel") or c:IsA("Camera") then
			c:Destroy()
		end
	end
	local char = LocalPlayer.Character
	if not char then
		return
	end
	local ok, clone = pcall(function()
		return char:Clone()
	end)
	if not ok or not clone then
		return
	end
	for _, d in ipairs(clone:GetDescendants()) do
		if d:IsA("BaseScript") then
			d:Destroy()
		end
	end
	local wm = make("WorldModel", {})
	clone.Parent = wm
	wm.Parent = charViewport

	local cam = make("Camera", {})
	cam.Parent = charViewport
	charViewport.CurrentCamera = cam
	local root = clone:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		local p = root.Position
		cam.CFrame = CFrame.lookAt(p + root.CFrame.LookVector * 9 + Vector3.new(0, 1.5, 0), p + Vector3.new(0, 0.3, 0))
	end
end

-- Refill the Equipment tab: looted gear (left), gear slots + character (right).
local function refreshEquip()
	clearList(leftList)
	local loot = InventoryController.getOwnedEquipment()
	if #loot == 0 then
		make("TextLabel", {
			BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 60), Font = Enum.Font.Gotham, TextSize = 13,
			TextWrapped = true, TextColor3 = DIM, Text = "No gear yet.\nDrops from monsters will appear here.",
		}).Parent = leftList
	else
		for _, item in ipairs(loot) do
			local rar = item.rarity or "Common"
			local col = Rarities.color(rar)
			-- show the roll % that earned the drop (not a name), tinted by rarity
			local label = item.roll and string.format("%.2f%%  -  %s", item.roll, rar) or (item.name or item.id or "Item")
			make("Frame", { BackgroundColor3 = BG2, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 40) }, {
				corner(6),
				make("Frame", { BackgroundColor3 = col, BorderSizePixel = 0, Size = UDim2.new(0, 5, 1, 0) }, { corner(6) }),
				make("TextLabel", {
					BackgroundTransparency = 1, Position = UDim2.new(0, 14, 0, 0), Size = UDim2.new(1, -24, 1, 0),
					Font = Enum.Font.GothamMedium, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left,
					TextColor3 = col, Text = label,
				}),
			}).Parent = leftList
		end
	end

	local gear = InventoryController.getEquipment()
	local weaponId = gear and gear.Weapon
	local shieldId = gear and gear.Shield
	weaponVal.Text = (type(weaponId) == "string")
		and (Weapons.get(weaponId) and (Weapons.get(weaponId) :: any).name or weaponId)
		or "Empty"
	shieldVal.Text = (type(shieldId) == "string") and shieldId or "Empty"

	-- awaken state for the equipped fruit
	local eq = InventoryController.getEquipped()
	if type(eq) ~= "string" then
		awakenBtn.Text = "No fruit to awaken"
		awakenBtn.BackgroundColor3 = BG2
	elseif InventoryController.isAwakened(eq) then
		awakenBtn.Text = eq .. " - Awakened"
		awakenBtn.BackgroundColor3 = BG2
	else
		awakenBtn.Text = "Awaken (" .. Config.Awakening.FragmentCost .. " Frag)"
		awakenBtn.BackgroundColor3 = ACCENT
	end

	refreshCharViewport()
end

-- A row in the dealer shop: name + rarity + price + a Buy button (or Owned tag).
local function shopRow(item: any, owned: boolean): Frame
	local row = make("Frame", { BackgroundColor3 = BG1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 52) }, {
		corner(8),
		make("Frame", { BackgroundColor3 = Rarities.color(item.rarity), BorderSizePixel = 0, Size = UDim2.new(0, 6, 1, 0) }, { corner(8) }),
		make("TextLabel", {
			BackgroundTransparency = 1, Position = UDim2.new(0, 16, 0, 8), Size = UDim2.new(0.5, 0, 0, 18),
			Font = Enum.Font.GothamMedium, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = TEXT, Text = item.name,
		}),
		make("TextLabel", {
			BackgroundTransparency = 1, Position = UDim2.new(0, 16, 0, 28), Size = UDim2.new(0.5, 0, 0, 16),
			Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = Rarities.color(item.rarity), Text = item.rarity,
		}),
		make("TextLabel", {
			BackgroundTransparency = 1, Position = UDim2.new(1, -240, 0.5, -10), Size = UDim2.fromOffset(120, 20),
			Font = Enum.Font.GothamMedium, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = GOLD, Text = "$ " .. comma(item.price),
		}),
	})
	if owned then
		make("TextLabel", {
			BackgroundColor3 = BG2, Position = UDim2.new(1, -104, 0.5, -16), Size = UDim2.fromOffset(92, 32),
			Font = Enum.Font.GothamMedium, TextSize = 13, TextColor3 = GOOD, Text = "Owned",
		}, { corner(6) }).Parent = row
	else
		local btn = make("TextButton", {
			BackgroundColor3 = GOOD, Position = UDim2.new(1, -104, 0.5, -16), Size = UDim2.fromOffset(92, 32),
			Font = Enum.Font.GothamMedium, TextSize = 13, TextColor3 = Color3.fromRGB(20, 40, 24), Text = "Buy", AutoButtonColor = true,
		}, { corner(6) })
		btn.Activated:Connect(function()
			local ok, reason = InventoryController.buy("fruit_dealer", item.itemId)
			if not ok then
				btn.Text = (reason == "insufficient_funds") and "Too poor" or "No"
				task.delay(1.2, function()
					if btn.Parent then
						btn.Text = "Buy"
					end
				end)
			end
		end)
		btn.Parent = row
	end
	return row
end

-- Rebuild the shop list from the last-fetched stock + owned state.
local function refreshShop()
	clearList(shopScroll)
	local owned = ownedSet()
	if #shopStock == 0 then
		make("TextLabel", {
			BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 40), Font = Enum.Font.Gotham, TextSize = 14,
			TextColor3 = DIM, Text = "The dealer has nothing right now.",
		}).Parent = shopScroll
	end
	for _, item in ipairs(shopStock) do
		shopRow(item, owned[item.itemId] == true).Parent = shopScroll
	end
end

-- Update both Money readouts from the cached balance.
local function refreshMoney()
	local m = "$ " .. comma(InventoryController.getCurrency("Money"))
	if moneyLabel then
		moneyLabel.Text = m
	end
	if shopMoney then
		shopMoney.Text = m
	end
	if fragmentsLabel then
		fragmentsLabel.Text = comma(InventoryController.getCurrency("Fragments")) .. " Fragments"
	end
end

-- A transient top-center notification (world events, awaken results).
local function showToast(text: string, color: Color3?)
	if not screenGui then
		return
	end
	local label = make("TextLabel", {
		BackgroundColor3 = BG0, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 72), Size = UDim2.new(0, 480, 0, 38),
		Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = color or TEXT, Text = text, TextWrapped = true,
	}, { corner(10), make("UIStroke", { Color = BG2, Thickness = 1 }) })
	label.Parent = screenGui
	task.delay(4.5, function()
		if label.Parent then
			label:Destroy()
		end
	end)
end

-- Rebuild the top-right quest tracker from a QuestUpdate payload.
local function refreshQuests(quests: { any }?)
	for _, c in ipairs(questTracker:GetChildren()) do
		if c:IsA("GuiObject") and c.Name ~= "Title" then
			c:Destroy()
		end
	end
	if not quests or #quests == 0 then
		make("TextLabel", {
			BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 16), Font = Enum.Font.Gotham, TextSize = 12,
			TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = DIM, Text = "No active quests",
		}).Parent = questTracker
		return
	end
	for _, q in ipairs(quests) do
		local txt = q.done and (q.title .. "  (done)") or string.format("%s  (%d/%d)", q.title, q.progress, q.goal)
		make("TextLabel", {
			BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 16), Font = Enum.Font.GothamMedium, TextSize = 12,
			TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true, TextColor3 = q.done and GOOD or TEXT, Text = txt,
		}).Parent = questTracker
	end
end

-- Switch the Inventory window between the All Fruits and Equipment tabs.
local function setInvTab(which: string)
	local isAll = which == "all"
	allScroll.Visible = isAll
	equipPane.Visible = not isAll
	allTabBtn.BackgroundColor3 = isAll and ACCENT or BG2
	equipTabBtn.BackgroundColor3 = isAll and BG2 or ACCENT
end

-- Pull the dealer's current stock (fresh), falling back to the cached push.
local function fetchStock(): { any }
	local getStock = Remotes.get("GetDealerStock") :: RemoteFunction
	local ok, result = pcall(function()
		return getStock:InvokeServer()
	end)
	if ok and type(result) == "table" and type(result.stock) == "table" then
		return result.stock
	end
	return InventoryController.getDealerStock()
end

-- Open the shop with fresh stock.
local function openShop()
	shopStock = fetchStock()
	refreshMoney()
	refreshShop()
	shopWindow.Visible = true
end

-- Build a labelled gear slot (Weapon / Shield); returns the value TextLabel.
local function gearSlot(parent: Instance, slotName: string, pos: UDim2): TextLabel
	local val = make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 12, 0, 24), Size = UDim2.new(1, -24, 0, 18),
		Font = Enum.Font.GothamMedium, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = TEXT, Text = "Empty",
	})
	make("Frame", { BackgroundColor3 = BG1, BorderSizePixel = 0, Position = pos, Size = UDim2.new(1, 0, 0, 50) }, {
		corner(8),
		make("UIStroke", { Color = BG2, Thickness = 1 }),
		make("TextLabel", {
			BackgroundTransparency = 1, Position = UDim2.new(0, 12, 0, 6), Size = UDim2.new(1, -24, 0, 16),
			Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = DIM, Text = slotName,
		}),
		val,
	}).Parent = parent
	return val
end

-- Construct the whole ScreenGui.
local function build()
	local pg = LocalPlayer:WaitForChild("PlayerGui")
	local gui = make("ScreenGui", {
		Name = "FruitRPG_UI", ResetOnSpawn = false, IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 20,
	})
	screenGui = gui

	moneyLabel = make("TextLabel", {
		Name = "Money", BackgroundColor3 = BG1, BorderSizePixel = 0,
		Position = UDim2.new(0, 16, 0, 16), Size = UDim2.fromOffset(190, 40),
		Font = Enum.Font.GothamBold, TextSize = 18, TextColor3 = GOLD, Text = "$ 0",
	}, { corner(8) })
	moneyLabel.Parent = gui

	levelLabel = make("TextLabel", {
		Name = "Level", BackgroundColor3 = BG1, BorderSizePixel = 0,
		Position = UDim2.new(0, 16, 0, 62), Size = UDim2.fromOffset(190, 30),
		Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = TEXT, Text = "Lv 1",
	}, { corner(8) })
	levelLabel.Parent = gui

	fragmentsLabel = make("TextLabel", {
		Name = "Fragments", BackgroundColor3 = BG1, BorderSizePixel = 0,
		Position = UDim2.new(0, 16, 0, 98), Size = UDim2.fromOffset(190, 30),
		Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = Color3.fromRGB(120, 200, 255), Text = "0 Fragments",
	}, { corner(8) })
	fragmentsLabel.Parent = gui

	questTracker = make("Frame", {
		Name = "QuestTracker", BackgroundColor3 = BG0, BorderSizePixel = 0, AutomaticSize = Enum.AutomaticSize.Y,
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 16), Size = UDim2.new(0, 250, 0, 0),
	}, {
		corner(10), make("UIStroke", { Color = BG2, Thickness = 1 }),
		make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
		make("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8), PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }),
		make("TextLabel", {
			Name = "Title", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 18), Font = Enum.Font.GothamBold,
			TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = GOLD, Text = "Quests",
		}),
	})
	questTracker.Parent = gui

	local invBtn = make("TextButton", {
		Name = "InvButton", BackgroundColor3 = ACCENT, BorderSizePixel = 0, AutoButtonColor = true,
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 16, 1, -16), Size = UDim2.fromOffset(150, 46),
		Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = TEXT, Text = "Inventory",
	}, { corner(10) })
	invBtn.Parent = gui

	invWindow = make("Frame", {
		Name = "InvWindow", BackgroundColor3 = BG0, BorderSizePixel = 0, Visible = false,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(580, 430),
	}, { corner(12), make("UIStroke", { Color = BG2, Thickness = 1 }) })
	invWindow.Parent = gui

	make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 18, 0, 12), Size = UDim2.new(1, -60, 0, 26),
		Font = Enum.Font.GothamBold, TextSize = 20, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = TEXT, Text = "Inventory",
	}).Parent = invWindow

	local invClose = make("TextButton", {
		BackgroundColor3 = BG2, BorderSizePixel = 0, AutoButtonColor = true, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 12), Size = UDim2.fromOffset(28, 28), Font = Enum.Font.GothamBold,
		TextSize = 16, TextColor3 = TEXT, Text = "X",
	}, { corner(6) })
	invClose.Activated:Connect(function()
		invWindow.Visible = false
	end)
	invClose.Parent = invWindow

	allTabBtn = make("TextButton", {
		BackgroundColor3 = ACCENT, BorderSizePixel = 0, AutoButtonColor = true, Position = UDim2.new(0, 18, 0, 50),
		Size = UDim2.fromOffset(130, 32), Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = TEXT, Text = "All Fruits",
	}, { corner(8) })
	allTabBtn.Parent = invWindow
	equipTabBtn = make("TextButton", {
		BackgroundColor3 = BG2, BorderSizePixel = 0, AutoButtonColor = true, Position = UDim2.new(0, 156, 0, 50),
		Size = UDim2.fromOffset(130, 32), Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = TEXT, Text = "Equipment",
	}, { corner(8) })
	equipTabBtn.Parent = invWindow

	allScroll = make("ScrollingFrame", {
		Name = "AllScroll", BackgroundTransparency = 1, BorderSizePixel = 0,
		Position = UDim2.new(0, 18, 0, 92), Size = UDim2.new(1, -36, 1, -106),
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y, ScrollBarThickness = 6,
	}, {
		make("UIGridLayout", { CellSize = UDim2.fromOffset(128, 96), CellPadding = UDim2.fromOffset(10, 10), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	allScroll.Parent = invWindow

	-- Equipment tab: looted gear (left), character + slots (right).
	equipPane = make("Frame", {
		Name = "EquipPane", BackgroundTransparency = 1, Visible = false,
		Position = UDim2.new(0, 18, 0, 92), Size = UDim2.new(1, -36, 1, -106),
	})
	equipPane.Parent = invWindow

	make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 0, 0, 0), Size = UDim2.new(0.5, -8, 0, 22),
		Font = Enum.Font.GothamMedium, TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = DIM, Text = "Looted Gear",
	}).Parent = equipPane
	leftList = make("ScrollingFrame", {
		Name = "LeftList", BackgroundColor3 = BG0, BorderSizePixel = 0,
		Position = UDim2.new(0, 0, 0, 28), Size = UDim2.new(0.5, -8, 1, -28),
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y, ScrollBarThickness = 6,
	}, {
		corner(8),
		make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
		make("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }),
	})
	leftList.Parent = equipPane

	local rightPane = make("Frame", {
		BackgroundTransparency = 1, Position = UDim2.new(0.5, 8, 0, 0), Size = UDim2.new(0.5, -8, 1, 0),
	})
	rightPane.Parent = equipPane
	charViewport = make("ViewportFrame", {
		Name = "CharView", BackgroundColor3 = BG1, Position = UDim2.new(0, 0, 0, 0), Size = UDim2.new(1, 0, 0, 150),
		Ambient = Color3.fromRGB(190, 190, 190), LightColor = Color3.fromRGB(255, 255, 255), LightDirection = Vector3.new(-1, -1, -1),
	}, { corner(8) })
	charViewport.Parent = rightPane
	weaponVal = gearSlot(rightPane, "Weapon", UDim2.new(0, 0, 0, 158))
	shieldVal = gearSlot(rightPane, "Shield", UDim2.new(0, 0, 0, 212))

	awakenBtn = make("TextButton", {
		Name = "AwakenBtn", BackgroundColor3 = ACCENT, BorderSizePixel = 0, AutoButtonColor = true,
		Position = UDim2.new(0, 0, 0, 270), Size = UDim2.new(1, 0, 0, 32),
		Font = Enum.Font.GothamMedium, TextSize = 13, TextColor3 = TEXT, Text = "Awaken Fruit",
	}, { corner(8) })
	awakenBtn.Activated:Connect(function()
		local eq = InventoryController.getEquipped()
		if type(eq) == "string" then
			local ok, reason = InventoryController.awaken(eq)
			showToast(ok and ("Awakened " .. eq .. "!") or ("Can't awaken: " .. reason), ok and GOOD or Color3.fromRGB(240, 130, 130))
		end
	end)
	awakenBtn.Parent = rightPane

	allTabBtn.Activated:Connect(function()
		setInvTab("all")
	end)
	equipTabBtn.Activated:Connect(function()
		setInvTab("equip")
	end)

	invBtn.Activated:Connect(function()
		invWindow.Visible = not invWindow.Visible
		if invWindow.Visible then
			setInvTab("all")
			refreshAll()
			refreshEquip()
		end
	end)

	-- shop window
	shopWindow = make("Frame", {
		Name = "ShopWindow", BackgroundColor3 = BG0, BorderSizePixel = 0, Visible = false,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(520, 450),
	}, { corner(12), make("UIStroke", { Color = GOLD, Thickness = 1, Transparency = 0.4 }) })
	shopWindow.Parent = gui

	make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 18, 0, 12), Size = UDim2.new(1, -60, 0, 26),
		Font = Enum.Font.GothamBold, TextSize = 20, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = GOLD, Text = "Fruit Dealer",
	}).Parent = shopWindow

	shopMoney = make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 18, 0, 40), Size = UDim2.new(1, -60, 0, 20),
		Font = Enum.Font.GothamMedium, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = TEXT, Text = "$ 0",
	})
	shopMoney.Parent = shopWindow

	local shopClose = make("TextButton", {
		BackgroundColor3 = BG2, BorderSizePixel = 0, AutoButtonColor = true, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 12), Size = UDim2.fromOffset(28, 28), Font = Enum.Font.GothamBold,
		TextSize = 16, TextColor3 = TEXT, Text = "X",
	}, { corner(6) })
	shopClose.Activated:Connect(function()
		shopWindow.Visible = false
	end)
	shopClose.Parent = shopWindow

	shopScroll = make("ScrollingFrame", {
		Name = "ShopScroll", BackgroundTransparency = 1, BorderSizePixel = 0,
		Position = UDim2.new(0, 18, 0, 72), Size = UDim2.new(1, -36, 1, -86),
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y, ScrollBarThickness = 6,
	}, {
		make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	shopScroll.Parent = shopWindow

	gui.Parent = pg
end

function UIController.start()
	build()
	refreshMoney()
	refreshQuests(nil)

	-- Level readout from the replicated attribute.
	local function refreshLevel()
		levelLabel.Text = "Lv " .. tostring(LocalPlayer:GetAttribute("Level") or 1)
	end
	refreshLevel()
	LocalPlayer:GetAttributeChangedSignal("Level"):Connect(refreshLevel)

	-- Quest tracker.
	local quest = Remotes.get("QuestUpdate") :: RemoteEvent
	quest.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			refreshQuests(data.quests)
		end
	end)

	-- World-event toasts.
	local notify = Remotes.get("Notify") :: RemoteEvent
	notify.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" and type(data.text) == "string" then
			showToast(data.text, data.color)
		end
	end)

	-- Live-refresh on any inventory / currency / stock / gear change.
	InventoryController.onChanged(function()
		refreshMoney()
		if invWindow.Visible then
			refreshAll()
			refreshEquip()
		end
		if shopWindow.Visible then
			refreshShop()
		end
	end)

	-- The merchant's proximity prompt opens the shop.
	ProximityPromptService.PromptTriggered:Connect(function(prompt)
		if prompt.Name == "FruitDealerPrompt" then
			openShop()
		end
	end)

	print("[UIController] started")
end

return UIController

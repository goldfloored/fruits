--!strict
-- TradeController.luau  ->  StarterPlayerScripts.Client.controllers.TradeController
--
-- Client side of player-to-player trading (server logic lives in TradeService).
-- Owns: a HUD "Trade" button (requests a trade with the nearest player), an
-- invite/waiting prompt, and the trade window — two offer panels (yours +
-- theirs), your owned-fruit picker, Money buttons, and Confirm/Cancel. It is a
-- thin view: it only sends intents (TradeAction) and re-renders whatever state
-- the server pushes back (TradeUpdate). It never moves items itself.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Fruits = require(Shared:WaitForChild("data"):WaitForChild("Fruits"))

local InventoryController = require(script.Parent:WaitForChild("InventoryController"))

local LocalPlayer = Players.LocalPlayer

local TradeController = {}

-- palette (mirrors UIController)
local BG0 = Color3.fromRGB(26, 28, 36)
local BG1 = Color3.fromRGB(38, 41, 52)
local BG2 = Color3.fromRGB(52, 56, 70)
local ACCENT = Color3.fromRGB(86, 132, 255)
local TEXT = Color3.fromRGB(236, 239, 245)
local DIM = Color3.fromRGB(165, 170, 186)
local GOOD = Color3.fromRGB(104, 206, 124)
local GOLD = Color3.fromRGB(255, 214, 120)
local BAD = Color3.fromRGB(232, 110, 110)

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

local function corner(r: number): UICorner
	return make("UICorner", { CornerRadius = UDim.new(0, r) })
end

local function comma(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

-- A readable fruit name from its id.
local function fruitName(id: string): string
	local f = Fruits.get(id)
	return (f and f.name) or id
end

-- Fire one trade intent at the server.
local function send(payload: any)
	local action = Remotes.get("TradeAction") :: RemoteEvent
	action:FireServer(payload)
end

-- runtime refs
local gui: ScreenGui
local promptFrame: Frame
local promptLabel: TextLabel
local promptButtons: Frame
local tradeWindow: Frame
local titleLabel: TextLabel
local youFruits: ScrollingFrame
local themFruits: ScrollingFrame
local youMoney: TextLabel
local themMoney: TextLabel
local youBadge: TextLabel
local themBadge: TextLabel
local ownedScroll: ScrollingFrame
local confirmBtn: TextButton
local current: any = nil -- last "negotiate" snapshot

-- A transient top-center toast.
local function toast(text: string, color: Color3?)
	local label = make("TextLabel", {
		BackgroundColor3 = BG0, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 120), Size = UDim2.fromOffset(420, 36),
		Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = color or TEXT, Text = text,
	}, { corner(10), make("UIStroke", { Color = BG2, Thickness = 1 }) })
	label.Parent = gui
	task.delay(3.5, function()
		if label.Parent then
			label:Destroy()
		end
	end)
end

-- Remove every non-layout child of a frame.
local function clearList(frame: Instance)
	for _, c in ipairs(frame:GetChildren()) do
		if not c:IsA("UILayout") and not c:IsA("UIPadding") then
			c:Destroy()
		end
	end
end

-- Show the small prompt with a label + a row of buttons ({text,color,cb}).
local function showPrompt(text: string, buttons: { any })
	promptLabel.Text = text
	clearList(promptButtons)
	for _, b in ipairs(buttons) do
		local btn = make("TextButton", {
			BackgroundColor3 = b.color, BorderSizePixel = 0, AutoButtonColor = true,
			Size = UDim2.fromOffset(120, 34), Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = TEXT, Text = b.text,
		}, { corner(8) })
		btn.Activated:Connect(b.cb)
		btn.Parent = promptButtons
	end
	promptFrame.Visible = true
end

local function hidePrompt()
	promptFrame.Visible = false
end

local function hideWindow()
	tradeWindow.Visible = false
	current = nil
end

-- A chip for an offered fruit. In your own panel it's clickable to remove.
local function offerChip(parent: Instance, fruitId: string, removable: boolean)
	local chip = make("TextButton", {
		BackgroundColor3 = BG2, BorderSizePixel = 0, AutoButtonColor = removable,
		Size = UDim2.new(1, 0, 0, 26), Font = Enum.Font.GothamMedium, TextSize = 13,
		TextColor3 = TEXT, Text = fruitName(fruitId), TextXAlignment = Enum.TextXAlignment.Left,
	}, { corner(6), make("UIPadding", { PaddingLeft = UDim.new(0, 8) }) })
	if removable then
		chip.Activated:Connect(function()
			send({ action = "offerFruit", fruitId = fruitId, add = false })
		end)
	end
	chip.Parent = parent
end

-- A row in your owned-fruit picker; click toggles it in/out of your offer.
local function pickRow(fruitId: string, offering: boolean)
	local row = make("TextButton", {
		BackgroundColor3 = offering and ACCENT or BG1, BorderSizePixel = 0, AutoButtonColor = true,
		Size = UDim2.new(1, 0, 0, 28), Font = Enum.Font.GothamMedium, TextSize = 13, TextColor3 = TEXT,
		Text = (offering and "- " or "+ ") .. fruitName(fruitId), TextXAlignment = Enum.TextXAlignment.Left,
	}, { corner(6), make("UIPadding", { PaddingLeft = UDim.new(0, 8) }) })
	row.Activated:Connect(function()
		send({ action = "offerFruit", fruitId = fruitId, add = not offering })
	end)
	row.Parent = ownedScroll
end

-- Re-render the whole window from a "negotiate" snapshot.
local function renderWindow(data: any)
	current = data
	titleLabel.Text = "Trade with " .. tostring(data.them.name)

	-- offered fruits
	clearList(youFruits)
	clearList(themFruits)
	local offeringSet: { [string]: boolean } = {}
	for _, id in ipairs(data.you.fruits) do
		offeringSet[id] = true
		offerChip(youFruits, id, true)
	end
	for _, id in ipairs(data.them.fruits) do
		offerChip(themFruits, id, false)
	end

	-- money
	youMoney.Text = "Money: $ " .. comma(data.you.money)
	themMoney.Text = "Money: $ " .. comma(data.them.money)

	-- confirmation badges
	youBadge.Text = data.you.confirmed and "Confirmed" or "Not confirmed"
	youBadge.TextColor3 = data.you.confirmed and GOOD or DIM
	themBadge.Text = data.them.confirmed and "Confirmed" or "Not confirmed"
	themBadge.TextColor3 = data.them.confirmed and GOOD or DIM

	-- confirm button reflects YOUR state
	confirmBtn.Text = data.you.confirmed and "Unconfirm" or "Confirm"
	confirmBtn.BackgroundColor3 = data.you.confirmed and BG2 or GOOD

	-- your owned-fruit picker (sorted for stable order)
	clearList(ownedScroll)
	local ids = {}
	for id in pairs(InventoryController.getOwned()) do
		table.insert(ids, id)
	end
	table.sort(ids)
	for _, id in ipairs(ids) do
		pickRow(id, offeringSet[id] == true)
	end

	tradeWindow.Visible = true
end

-- Build a titled offer panel; returns (fruitsScroll, moneyLabel, badgeLabel).
local function offerPanel(parent: Instance, side: string, x: UDim): (ScrollingFrame, TextLabel, TextLabel)
	local panel = make("Frame", {
		BackgroundColor3 = BG1, BorderSizePixel = 0, Position = UDim2.new(x.Scale, x.Offset, 0, 44),
		Size = UDim2.new(0.5, -27, 0, 200),
	}, { corner(8), make("UIStroke", { Color = BG2, Thickness = 1 }) })
	panel.Parent = parent

	make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 10, 0, 6), Size = UDim2.new(1, -20, 0, 18),
		Font = Enum.Font.GothamBold, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = TEXT, Text = side,
	}).Parent = panel

	local badge = make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 10, 0, 24), Size = UDim2.new(1, -20, 0, 14),
		Font = Enum.Font.GothamMedium, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = DIM, Text = "Not confirmed",
	})
	badge.Parent = panel

	local fruits = make("ScrollingFrame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.new(0, 8, 0, 42),
		Size = UDim2.new(1, -16, 1, -78), CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 4,
	}, {
		make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	fruits.Parent = panel

	local money = make("TextLabel", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 10, 1, -8),
		Size = UDim2.new(1, -20, 0, 18), Font = Enum.Font.GothamBold, TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = GOLD, Text = "Money: $ 0",
	})
	money.Parent = panel

	return fruits, money, badge
end

local function build()
	local pg = LocalPlayer:WaitForChild("PlayerGui")
	gui = make("ScreenGui", {
		Name = "FruitRPG_Trade", ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 25,
	})

	-- HUD Trade button (sits to the right of the Map button).
	local tradeBtn = make("TextButton", {
		Name = "TradeButton", BackgroundColor3 = BG1, BorderSizePixel = 0, AutoButtonColor = true,
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 292, 1, -16), Size = UDim2.fromOffset(110, 46),
		Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = TEXT, Text = "Trade",
	}, { corner(10), make("UIStroke", { Color = BG2, Thickness = 1 }) })
	tradeBtn.Activated:Connect(function()
		send({ action = "request" })
	end)
	tradeBtn.Parent = gui

	-- Invite / waiting prompt.
	promptFrame = make("Frame", {
		Name = "Prompt", BackgroundColor3 = BG0, BorderSizePixel = 0, Visible = false,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.42), Size = UDim2.fromOffset(360, 130),
	}, { corner(12), make("UIStroke", { Color = ACCENT, Thickness = 1 }) })
	promptLabel = make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 16, 0, 16), Size = UDim2.new(1, -32, 0, 56),
		Font = Enum.Font.GothamMedium, TextSize = 16, TextWrapped = true, TextColor3 = TEXT, Text = "",
	})
	promptLabel.Parent = promptFrame
	promptButtons = make("Frame", {
		BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -16),
		Size = UDim2.new(1, -32, 0, 34),
	}, {
		make("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center,
			Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	})
	promptButtons.Parent = promptFrame
	promptFrame.Parent = gui

	-- Trade window.
	tradeWindow = make("Frame", {
		Name = "TradeWindow", BackgroundColor3 = BG0, BorderSizePixel = 0, Visible = false,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(600, 430),
	}, { corner(12), make("UIStroke", { Color = BG2, Thickness = 1 }) })

	titleLabel = make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 18, 0, 12), Size = UDim2.new(1, -36, 0, 24),
		Font = Enum.Font.GothamBold, TextSize = 19, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = TEXT, Text = "Trade",
	})
	titleLabel.Parent = tradeWindow

	youFruits, youMoney, youBadge = offerPanel(tradeWindow, "You", UDim.new(0, 18))
	themFruits, themMoney, themBadge = offerPanel(tradeWindow, "Them", UDim.new(0.5, 9))

	-- your owned-fruit picker
	make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 18, 0, 250), Size = UDim2.new(1, -36, 0, 16),
		Font = Enum.Font.GothamMedium, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = DIM,
		Text = "Your fruits — tap to add/remove from your offer:",
	}).Parent = tradeWindow
	ownedScroll = make("ScrollingFrame", {
		Name = "OwnedScroll", BackgroundColor3 = BG1, BorderSizePixel = 0,
		Position = UDim2.new(0, 18, 0, 270), Size = UDim2.new(1, -36, 0, 70), CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 5,
	}, {
		corner(8),
		make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
		make("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6), PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }),
	})
	ownedScroll.Parent = tradeWindow

	-- money buttons
	local moneyRow = make("Frame", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 18, 0, 348), Size = UDim2.new(1, -36, 0, 28),
	}, {
		make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	moneyRow.Parent = tradeWindow
	local function moneyBtn(text: string, apply: () -> number)
		local btn = make("TextButton", {
			BackgroundColor3 = BG2, BorderSizePixel = 0, AutoButtonColor = true, Size = UDim2.fromOffset(86, 28),
			Font = Enum.Font.GothamMedium, TextSize = 13, TextColor3 = GOLD, Text = text,
		}, { corner(6) })
		btn.Activated:Connect(function()
			send({ action = "offerMoney", amount = apply() })
		end)
		btn.Parent = moneyRow
	end
	moneyBtn("+100", function() return ((current and current.you.money) or 0) + 100 end)
	moneyBtn("+1,000", function() return ((current and current.you.money) or 0) + 1000 end)
	moneyBtn("+10,000", function() return ((current and current.you.money) or 0) + 10000 end)
	moneyBtn("Clear $", function() return 0 end)

	-- confirm + cancel
	confirmBtn = make("TextButton", {
		BackgroundColor3 = GOOD, BorderSizePixel = 0, AutoButtonColor = true, AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 18, 1, -14), Size = UDim2.fromOffset(270, 36),
		Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = Color3.fromRGB(20, 40, 24), Text = "Confirm",
	}, { corner(8) })
	confirmBtn.Activated:Connect(function()
		if current then
			send({ action = "confirm", confirmed = not current.you.confirmed })
		end
	end)
	confirmBtn.Parent = tradeWindow

	local cancelBtn = make("TextButton", {
		BackgroundColor3 = BAD, BorderSizePixel = 0, AutoButtonColor = true, AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -18, 1, -14), Size = UDim2.fromOffset(270, 36),
		Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = TEXT, Text = "Cancel",
	}, { corner(8) })
	cancelBtn.Activated:Connect(function()
		send({ action = "cancel" })
	end)
	cancelBtn.Parent = tradeWindow

	tradeWindow.Parent = gui
	gui.Parent = pg
end

function TradeController.start()
	build()

	local update = Remotes.get("TradeUpdate") :: RemoteEvent
	update.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		local state = data.state
		if state == "invite" then
			showPrompt(tostring(data.from) .. " wants to trade with you.", {
				{ text = "Accept", color = GOOD, cb = function() send({ action = "respond", accept = true }) end },
				{ text = "Decline", color = BAD, cb = function() send({ action = "respond", accept = false }) end },
			})
		elseif state == "waiting" then
			showPrompt("Waiting for " .. tostring(data.to) .. " to accept...", {
				{ text = "Cancel", color = BAD, cb = function() send({ action = "cancel" }) end },
			})
		elseif state == "negotiate" then
			hidePrompt()
			renderWindow(data)
		elseif state == "closed" then
			hidePrompt()
			hideWindow()
			local msg = ({
				complete = "Trade complete!", declined = "Trade declined.",
				cancelled = "Trade cancelled.", player_left = "The other player left.",
			})[data.reason] or "Trade closed."
			toast(msg, data.reason == "complete" and GOOD or DIM)
		end
	end)

	-- Keep the picker fresh if inventory changes mid-trade (e.g. right after a swap).
	InventoryController.onChanged(function()
		if tradeWindow.Visible and current then
			renderWindow(current)
		end
	end)

	print("[TradeController] started")
end

return TradeController

--!strict
-- FactionController.luau  ->  StarterPlayerScripts.Client.controllers.FactionController
--
-- Phase 7 client: a one-time faction picker (Pirate / Marine) shown until the
-- player has chosen, plus a small HUD readout of their faction + bounty. Thin
-- view — it fires ChooseFaction and reflects whatever FactionUpdate pushes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))

local LocalPlayer = Players.LocalPlayer

local FactionController = {}

-- palette
local BG0 = Color3.fromRGB(26, 28, 36)
local BG2 = Color3.fromRGB(52, 56, 70)
local TEXT = Color3.fromRGB(236, 239, 245)
local DIM = Color3.fromRGB(165, 170, 186)
local PIRATE = Color3.fromRGB(210, 90, 90)
local MARINE = Color3.fromRGB(90, 140, 230)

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

local gui: ScreenGui
local bountyLabel: TextLabel
local picker: Frame
local faction: any = false

-- Show the bounty readout (if chosen) or the picker (if not).
local function refresh(bounty: number?)
	if faction and faction ~= "" then
		bountyLabel.Text = tostring(faction) .. "   •   Bounty $ " .. comma(bounty or 0)
		bountyLabel.TextColor3 = (faction == "Pirate") and PIRATE or MARINE
		bountyLabel.Visible = true
		picker.Visible = false
	else
		bountyLabel.Visible = false
		picker.Visible = true
	end
end

-- A big faction-choice button.
local function factionBtn(parent: Instance, name: string, color: Color3, pos: UDim2, blurb: string)
	local btn = make("TextButton", {
		BackgroundColor3 = color, BorderSizePixel = 0, AutoButtonColor = true,
		Position = pos, Size = UDim2.fromOffset(180, 96), Font = Enum.Font.GothamBold, TextSize = 20,
		TextColor3 = TEXT, Text = name,
	}, {
		corner(10),
		make("TextLabel", {
			BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -8),
			Size = UDim2.new(1, -16, 0, 30), Font = Enum.Font.Gotham, TextSize = 11, TextWrapped = true,
			TextColor3 = Color3.fromRGB(245, 245, 245), Text = blurb,
		}),
	})
	btn.Activated:Connect(function()
		local remote = Remotes.get("ChooseFaction") :: RemoteFunction
		pcall(function()
			return remote:InvokeServer(name)
		end)
		-- the server's FactionUpdate will flip us out of the picker on success
	end)
	btn.Parent = parent
end

function FactionController.start()
	local pg = LocalPlayer:WaitForChild("PlayerGui")
	gui = make("ScreenGui", {
		Name = "FruitRPG_Faction", ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 30,
	})

	-- HUD readout (sits under the Fragments chip on the left column).
	bountyLabel = make("TextLabel", {
		Name = "Bounty", BackgroundColor3 = Color3.fromRGB(38, 41, 52), BorderSizePixel = 0, Visible = false,
		Position = UDim2.new(0, 16, 0, 134), Size = UDim2.fromOffset(210, 28),
		Font = Enum.Font.GothamMedium, TextSize = 13, TextColor3 = TEXT, Text = "",
	}, { corner(8) })
	bountyLabel.Parent = gui

	-- One-time picker.
	picker = make("Frame", {
		Name = "Picker", BackgroundColor3 = BG0, BorderSizePixel = 0, Visible = false,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(440, 250),
	}, { corner(14), make("UIStroke", { Color = BG2, Thickness = 1 }) })
	make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 0, 0, 18), Size = UDim2.new(1, 0, 0, 28),
		Font = Enum.Font.GothamBold, TextSize = 22, TextColor3 = TEXT, Text = "Choose Your Path",
	}).Parent = picker
	make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 24, 0, 50), Size = UDim2.new(1, -48, 0, 34),
		Font = Enum.Font.Gotham, TextSize = 13, TextWrapped = true, TextColor3 = DIM,
		Text = "Pick once. Allies of the same faction can't harm each other; everyone else is fair game.",
	}).Parent = picker
	factionBtn(picker, "Pirate", PIRATE, UDim2.new(0, 30, 0, 110), "Freedom & plunder")
	factionBtn(picker, "Marine", MARINE, UDim2.new(1, -210, 0, 110), "Order & justice")
	picker.Parent = gui

	gui.Parent = pg

	local update = Remotes.get("FactionUpdate") :: RemoteEvent
	update.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			faction = data.faction
			refresh(data.bounty)
		end
	end)

	refresh(0) -- default to the picker until the server says otherwise
	print("[FactionController] started")
end

return FactionController

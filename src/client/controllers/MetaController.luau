--!strict
-- MetaController.luau  ->  StarterPlayerScripts.Client.controllers.MetaController
--
-- Client UI for the meta/progression systems: a HUD "Skills" button opening a
-- two-tab window (Skill Tree + Rebirth), a Daily Reward popup, and the local
-- tween that opens an area gate when the server says it unlocked. It's a thin
-- view — it sends intents (UnlockSkill / Rebirth / ClaimDailyReward) and
-- re-renders whatever the server pushes (SkillTreeUpdate / RebirthUpdate /
-- DailyRewardUpdate / AreaUpdate). Achievement + level-up feedback ride the
-- existing Notify toast (UIController), so they need no UI here.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Skills = require(Shared:WaitForChild("data"):WaitForChild("Skills"))

local LocalPlayer = Players.LocalPlayer

local MetaController = {}

-- palette (mirrors UIController)
local BG0 = Color3.fromRGB(26, 28, 36)
local BG1 = Color3.fromRGB(38, 41, 52)
local BG2 = Color3.fromRGB(52, 56, 70)
local ACCENT = Color3.fromRGB(86, 132, 255)
local TEXT = Color3.fromRGB(236, 239, 245)
local DIM = Color3.fromRGB(165, 170, 186)
local GOOD = Color3.fromRGB(104, 206, 124)
local GOLD = Color3.fromRGB(255, 214, 120)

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

-- state mirrored from the server
local skillPoints = 0
local unlockedSkills: { [string]: boolean } = {}
local rebirthCount = 0
local rebirthMult = 1

-- runtime refs
local gui: ScreenGui
local metaWindow: Frame
local skillsPane: Frame
local rebirthPane: Frame
local skillsTabBtn: TextButton
local rebirthTabBtn: TextButton
local skillPointsLabel: TextLabel
local skillList: ScrollingFrame
local rebirthInfo: TextLabel
local rebirthBtn: TextButton
local dailyPopup: Frame
local dailyLabel: TextLabel

-- A transient top-center toast.
local function toast(text: string, color: Color3?)
	local label = make("TextLabel", {
		BackgroundColor3 = BG0, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 160), Size = UDim2.fromOffset(420, 36),
		Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = color or TEXT, Text = text,
	}, { corner(10), make("UIStroke", { Color = BG2, Thickness = 1 }) })
	label.Parent = gui
	task.delay(3.5, function()
		if label.Parent then
			label:Destroy()
		end
	end)
end

local function clearList(frame: Instance)
	for _, c in ipairs(frame:GetChildren()) do
		if not c:IsA("UILayout") and not c:IsA("UIPadding") then
			c:Destroy()
		end
	end
end

-- Can the local player take this node right now (mirrors the server's checks so
-- the button reflects reality; the server still re-validates on invoke)?
local function canUnlock(node: any): boolean
	if unlockedSkills[node.id] or skillPoints < node.cost then
		return false
	end
	for _, req in ipairs(node.requires) do
		if not unlockedSkills[req] then
			return false
		end
	end
	return true
end

-- One skill-tree row: name + desc + cost, and an Unlock/Owned/Locked button.
local function skillRow(node: any)
	local owned = unlockedSkills[node.id] == true
	local row = make("Frame", { BackgroundColor3 = BG1, BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 50) }, {
		corner(8),
		make("TextLabel", {
			BackgroundTransparency = 1, Position = UDim2.new(0, 12, 0, 6), Size = UDim2.new(1, -130, 0, 18),
			Font = Enum.Font.GothamMedium, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = TEXT, Text = node.name,
		}),
		make("TextLabel", {
			BackgroundTransparency = 1, Position = UDim2.new(0, 12, 0, 26), Size = UDim2.new(1, -130, 0, 16),
			Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = DIM, Text = node.desc .. "   (" .. node.cost .. " pt)",
		}),
	})
	if owned then
		make("TextLabel", {
			BackgroundColor3 = BG2, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0),
			Size = UDim2.fromOffset(96, 32), Font = Enum.Font.GothamMedium, TextSize = 13, TextColor3 = GOOD, Text = "Owned",
		}, { corner(6) }).Parent = row
	else
		local enabled = canUnlock(node)
		local btn = make("TextButton", {
			BackgroundColor3 = enabled and ACCENT or BG2, AutoButtonColor = enabled, BorderSizePixel = 0,
			AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(96, 32),
			Font = Enum.Font.GothamMedium, TextSize = 13, TextColor3 = TEXT, Text = enabled and "Unlock" or "Locked",
		}, { corner(6) })
		btn.Activated:Connect(function()
			local remote = Remotes.get("UnlockSkill") :: RemoteFunction
			local ok, granted, reason = pcall(function()
				return remote:InvokeServer(node.id)
			end)
			if ok and not granted then
				toast("Can't unlock: " .. tostring(reason), Color3.fromRGB(240, 130, 130))
			end
		end)
		btn.Parent = row
	end
	row.Parent = skillList
end

-- Rebuild the skill list + points header.
local function renderSkills()
	skillPointsLabel.Text = "Skill Points: " .. skillPoints
	clearList(skillList)
	for _, node in ipairs(Skills.nodes) do
		skillRow(node)
	end
end

-- Refresh the rebirth tab (info line + button enabled state).
local function renderRebirth()
	local level = LocalPlayer:GetAttribute("Level") or 1
	rebirthInfo.Text = string.format(
		"Rebirths: %d   (XP ×%.2f)\nRequires level %d to rebirth.\nRebirth wipes your level + stats for a permanent XP boost.",
		rebirthCount, rebirthMult, Config.Rebirth.RequiredLevel
	)
	local ready = (level :: number) >= Config.Rebirth.RequiredLevel
	rebirthBtn.Text = ready and "Rebirth" or ("Reach level " .. Config.Rebirth.RequiredLevel)
	rebirthBtn.BackgroundColor3 = ready and GOLD or BG2
	rebirthBtn.AutoButtonColor = ready
	rebirthBtn.Active = ready
end

local function setTab(which: string)
	local isSkills = which == "skills"
	skillsPane.Visible = isSkills
	rebirthPane.Visible = not isSkills
	skillsTabBtn.BackgroundColor3 = isSkills and ACCENT or BG2
	rebirthTabBtn.BackgroundColor3 = isSkills and BG2 or ACCENT
	if isSkills then
		renderSkills()
	else
		renderRebirth()
	end
end

-- Open (or tween away) an area gate the server reported unlocked.
local function setGateOpen(areaId: string, animate: boolean)
	task.spawn(function()
		local gate = Workspace:FindFirstChild("AreaGate_" .. areaId)
		local deadline = os.clock() + 5
		while not gate and os.clock() < deadline do
			task.wait(0.2)
			gate = Workspace:FindFirstChild("AreaGate_" .. areaId)
		end
		if gate and gate:IsA("BasePart") then
			if animate then
				TweenService:Create(gate, TweenInfo.new(0.8), { Transparency = 1 }):Play()
			else
				gate.Transparency = 1
			end
		end
	end)
end

local function build()
	local pg = LocalPlayer:WaitForChild("PlayerGui")
	gui = make("ScreenGui", {
		Name = "FruitRPG_Meta", ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 22,
	})

	-- HUD "Skills" button (to the right of the Trade button).
	local btn = make("TextButton", {
		Name = "SkillsButton", BackgroundColor3 = BG1, BorderSizePixel = 0, AutoButtonColor = true,
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 410, 1, -16), Size = UDim2.fromOffset(110, 46),
		Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = TEXT, Text = "Skills",
	}, { corner(10), make("UIStroke", { Color = BG2, Thickness = 1 }) })
	btn.Parent = gui

	metaWindow = make("Frame", {
		Name = "MetaWindow", BackgroundColor3 = BG0, BorderSizePixel = 0, Visible = false,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(520, 440),
	}, { corner(12), make("UIStroke", { Color = BG2, Thickness = 1 }) })

	make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 18, 0, 12), Size = UDim2.new(1, -60, 0, 24),
		Font = Enum.Font.GothamBold, TextSize = 19, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = TEXT, Text = "Progression",
	}).Parent = metaWindow

	local close = make("TextButton", {
		BackgroundColor3 = BG2, BorderSizePixel = 0, AutoButtonColor = true, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 12), Size = UDim2.fromOffset(28, 28), Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = TEXT, Text = "X",
	}, { corner(6) })
	close.Activated:Connect(function()
		metaWindow.Visible = false
	end)
	close.Parent = metaWindow

	skillsTabBtn = make("TextButton", {
		BackgroundColor3 = ACCENT, BorderSizePixel = 0, AutoButtonColor = true, Position = UDim2.new(0, 18, 0, 48),
		Size = UDim2.fromOffset(120, 30), Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = TEXT, Text = "Skill Tree",
	}, { corner(8) })
	skillsTabBtn.Parent = metaWindow
	rebirthTabBtn = make("TextButton", {
		BackgroundColor3 = BG2, BorderSizePixel = 0, AutoButtonColor = true, Position = UDim2.new(0, 146, 0, 48),
		Size = UDim2.fromOffset(120, 30), Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = TEXT, Text = "Rebirth",
	}, { corner(8) })
	rebirthTabBtn.Parent = metaWindow

	-- Skills pane
	skillsPane = make("Frame", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 18, 0, 86), Size = UDim2.new(1, -36, 1, -100),
	})
	skillsPane.Parent = metaWindow
	skillPointsLabel = make("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 20), Font = Enum.Font.GothamBold, TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = GOLD, Text = "Skill Points: 0",
	})
	skillPointsLabel.Parent = skillsPane
	skillList = make("ScrollingFrame", {
		BackgroundTransparency = 1, BorderSizePixel = 0, Position = UDim2.new(0, 0, 0, 26), Size = UDim2.new(1, 0, 1, -26),
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 6,
	}, {
		make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	skillList.Parent = skillsPane

	-- Rebirth pane
	rebirthPane = make("Frame", {
		BackgroundTransparency = 1, Visible = false, Position = UDim2.new(0, 18, 0, 86), Size = UDim2.new(1, -36, 1, -100),
	})
	rebirthPane.Parent = metaWindow
	rebirthInfo = make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 0, 0, 8), Size = UDim2.new(1, 0, 0, 120),
		Font = Enum.Font.GothamMedium, TextSize = 15, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top,
		TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = TEXT, Text = "",
	})
	rebirthInfo.Parent = rebirthPane
	rebirthBtn = make("TextButton", {
		BackgroundColor3 = GOLD, BorderSizePixel = 0, AutoButtonColor = true, AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10), Size = UDim2.fromOffset(260, 40),
		Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = Color3.fromRGB(40, 30, 10), Text = "Rebirth",
	}, { corner(8) })
	rebirthBtn.Activated:Connect(function()
		local remote = Remotes.get("Rebirth") :: RemoteFunction
		local ok, done, reason = pcall(function()
			return remote:InvokeServer()
		end)
		if ok and done then
			toast("Rebirthed! Your power grows.", GOLD)
		elseif ok then
			toast("Can't rebirth: " .. tostring(reason), Color3.fromRGB(240, 130, 130))
		end
	end)
	rebirthBtn.Parent = rebirthPane

	skillsTabBtn.Activated:Connect(function()
		setTab("skills")
	end)
	rebirthTabBtn.Activated:Connect(function()
		setTab("rebirth")
	end)
	btn.Activated:Connect(function()
		metaWindow.Visible = not metaWindow.Visible
		if metaWindow.Visible then
			setTab("skills")
		end
	end)

	-- Daily reward popup (top-center, shown only when claimable).
	dailyPopup = make("Frame", {
		Name = "DailyPopup", BackgroundColor3 = BG0, BorderSizePixel = 0, Visible = false,
		AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 16), Size = UDim2.fromOffset(360, 84),
	}, { corner(12), make("UIStroke", { Color = GOLD, Thickness = 1, Transparency = 0.3 }) })
	dailyLabel = make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 14, 0, 8), Size = UDim2.new(1, -28, 0, 36),
		Font = Enum.Font.GothamMedium, TextSize = 14, TextWrapped = true, TextColor3 = TEXT, Text = "Daily reward ready!",
	})
	dailyLabel.Parent = dailyPopup
	local claimBtn = make("TextButton", {
		BackgroundColor3 = GOLD, BorderSizePixel = 0, AutoButtonColor = true, AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -8), Size = UDim2.fromOffset(150, 30),
		Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = Color3.fromRGB(40, 30, 10), Text = "Claim",
	}, { corner(6) })
	claimBtn.Activated:Connect(function()
		local remote = Remotes.get("ClaimDailyReward") :: RemoteFunction
		local ok, claimed, label = pcall(function()
			return remote:InvokeServer()
		end)
		if ok and claimed then
			toast("Daily reward: " .. tostring(label) .. "!", GOLD)
		end
	end)
	claimBtn.Parent = dailyPopup
	dailyPopup.Parent = gui

	metaWindow.Parent = gui
	gui.Parent = pg
end

function MetaController.start()
	build()

	local skillUpdate = Remotes.get("SkillTreeUpdate") :: RemoteEvent
	skillUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			skillPoints = data.points or 0
			unlockedSkills = data.unlocked or {}
			if metaWindow.Visible and skillsPane.Visible then
				renderSkills()
			end
		end
	end)

	local rebirthUpdate = Remotes.get("RebirthUpdate") :: RemoteEvent
	rebirthUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) == "table" then
			rebirthCount = data.count or 0
			rebirthMult = data.multiplier or 1
			if metaWindow.Visible and rebirthPane.Visible then
				renderRebirth()
			end
		end
	end)

	-- keep the Rebirth button's "ready" state live as the player levels
	LocalPlayer:GetAttributeChangedSignal("Level"):Connect(function()
		if metaWindow.Visible and rebirthPane.Visible then
			renderRebirth()
		end
	end)

	local dailyUpdate = Remotes.get("DailyRewardUpdate") :: RemoteEvent
	dailyUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		if data.canClaim then
			dailyLabel.Text = string.format("Daily reward ready!\nStreak day %d  -  %s", (data.streak or 0) + 1, tostring(data.reward))
			dailyPopup.Visible = true
		else
			dailyPopup.Visible = false
		end
	end)

	local areaUpdate = Remotes.get("AreaUpdate") :: RemoteEvent
	areaUpdate.OnClientEvent:Connect(function(data: any)
		if type(data) ~= "table" then
			return
		end
		if type(data.unlocked) == "table" then
			for areaId in pairs(data.unlocked) do
				setGateOpen(areaId, data.justUnlocked == areaId)
			end
		end
	end)

	print("[MetaController] started")
end

return MetaController

--!strict
-- MapController.luau  ->  StarterPlayerScripts.Client.controllers.MapController
--
-- A "Map" button (next to Inventory) that opens a zoomable top-down world map.
-- The map image is baked ON THE SERVER (MapService) and fetched via GetMapData,
-- because StreamingEnabled streams distant terrain OUT on the client — so the
-- client can't raycast the whole world itself. We just rebuild the EditableImage
-- from the server's pixel buffer, place the server's landmark markers, and track
-- the LOCAL player's dot (always present locally). +/- and the scroll wheel
-- zoom, and the view follows the player so new areas show as you explore.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local AssetService = game:GetService("AssetService")
local UserInputService = game:GetService("UserInputService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))

local LocalPlayer = Players.LocalPlayer

local MapController = {}

-- palette
local BG0 = Color3.fromRGB(26, 28, 36)
local BG1 = Color3.fromRGB(38, 41, 52)
local BG2 = Color3.fromRGB(52, 56, 70)
local TEXT = Color3.fromRGB(236, 239, 245)
local DIM = Color3.fromRGB(165, 170, 186)

local CANVAS = 460 -- px, the square viewport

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

-- runtime refs
local mapWindow: Frame
local viewport: Frame
local mapInner: Frame
local playerDot: Frame
local built = false
local bounds: any = nil
local zoom = 1

-- World (x, z) -> normalized [0,1] within the baked region.
local function worldToScale(x: number, z: number): (number, number)
	return (x - bounds.minX) / (bounds.maxX - bounds.minX), (z - bounds.minZ) / (bounds.maxZ - bounds.minZ)
end

-- A labelled landmark marker pinned to a world position (inside mapInner).
local function marker(x: number, z: number, color: Color3, label: string)
	local u, v = worldToScale(x, z)
	make("Frame", {
		BackgroundColor3 = color, BorderSizePixel = 0, AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(u, v), Size = UDim2.fromOffset(10, 10), ZIndex = 4,
	}, {
		make("UICorner", { CornerRadius = UDim.new(1, 0) }),
		make("UIStroke", { Color = BG0, Thickness = 1.5 }),
		make("TextLabel", {
			BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 9, 0.5, 0),
			Size = UDim2.fromOffset(70, 14), Font = Enum.Font.GothamBold, TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = color, Text = label, TextStrokeTransparency = 0.4, ZIndex = 4,
		}),
	}).Parent = mapInner
end

-- Size + position mapInner for the current zoom, following the player.
local function updateView()
	if not (built and bounds) then
		return
	end
	local w = CANVAS * zoom
	mapInner.Size = UDim2.fromOffset(w, w)

	local pu, pv = 0.5, 0.5
	local char = LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if root then
		pu, pv = worldToScale((root :: BasePart).Position.X, (root :: BasePart).Position.Z)
		playerDot.Visible = true
		playerDot.Position = UDim2.fromScale(math.clamp(pu, 0, 1), math.clamp(pv, 0, 1))
	else
		playerDot.Visible = false
	end

	-- pan so the player sits centred, clamped to keep the map covering the view
	local px = math.clamp(CANVAS / 2 - pu * w, math.min(0, CANVAS - w), 0)
	local py = math.clamp(CANVAS / 2 - pv * w, math.min(0, CANVAS - w), 0)
	mapInner.Position = UDim2.fromOffset(px, py)
end

local function setZoom(z: number)
	zoom = math.clamp(z, 1, 6)
	updateView()
end

-- Fetch the server-baked map and build the image + markers + player dot. Returns
-- true on success. Wrapped in pcall so a failed fetch/decode can't break the UI.
local function buildFromServer(): boolean
	local getData = Remotes.get("GetMapData") :: RemoteFunction
	local ok, data = pcall(function()
		return getData:InvokeServer()
	end)
	if not ok or type(data) ~= "table" or type(data.pixels) ~= "string" or type(data.bounds) ~= "table" then
		return false
	end
	bounds = data.bounds
	local tex = data.tex or 144

	local okImg, img = pcall(function()
		local buf = buffer.fromstring(data.pixels)
		local image = AssetService:CreateEditableImage({ Size = Vector2.new(tex, tex) })
		image:WritePixelsBuffer(Vector2.zero, Vector2.new(tex, tex), buf)
		return image
	end)
	if not okImg or not img then
		return false
	end

	local imageLabel = make("ImageLabel", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 1 })
	imageLabel.ImageContent = Content.fromObject(img)
	imageLabel.Parent = mapInner

	if type(data.landmarks) == "table" then
		for _, lm in ipairs(data.landmarks) do
			marker(lm.x, lm.z, Color3.fromRGB(lm.color[1], lm.color[2], lm.color[3]), lm.label)
		end
	end

	playerDot = make("Frame", {
		Name = "You", BackgroundColor3 = Color3.fromRGB(240, 90, 90), BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(12, 12), ZIndex = 5,
	}, { make("UICorner", { CornerRadius = UDim.new(1, 0) }), make("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 2 }) })
	playerDot.Parent = mapInner

	return true
end

function MapController.start()
	local pg = LocalPlayer:WaitForChild("PlayerGui")
	local gui = make("ScreenGui", {
		Name = "FruitRPG_Map", ResetOnSpawn = false, IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 25,
	})

	local mapBtn = make("TextButton", {
		Name = "MapButton", BackgroundColor3 = BG1, BorderSizePixel = 0, AutoButtonColor = true,
		AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 174, 1, -16), Size = UDim2.fromOffset(110, 46),
		Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = TEXT, Text = "Map",
	}, { corner(10), make("UIStroke", { Color = BG2, Thickness = 1 }) })
	mapBtn.Parent = gui

	mapWindow = make("Frame", {
		Name = "MapWindow", BackgroundColor3 = BG0, BorderSizePixel = 0, Visible = false,
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(CANVAS + 40, CANVAS + 92),
	}, { corner(12), make("UIStroke", { Color = BG2, Thickness = 1 }) })
	mapWindow.Parent = gui

	make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 18, 0, 12), Size = UDim2.new(1, -60, 0, 26),
		Font = Enum.Font.GothamBold, TextSize = 20, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = TEXT, Text = "World Map",
	}).Parent = mapWindow

	local close = make("TextButton", {
		BackgroundColor3 = BG2, BorderSizePixel = 0, AutoButtonColor = true, AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 12), Size = UDim2.fromOffset(28, 28), Font = Enum.Font.GothamBold,
		TextSize = 16, TextColor3 = TEXT, Text = "X",
	}, { corner(6) })
	close.Activated:Connect(function()
		mapWindow.Visible = false
	end)
	close.Parent = mapWindow

	viewport = make("Frame", {
		Name = "Viewport", BackgroundColor3 = Color3.fromRGB(40, 78, 120), BorderSizePixel = 0, ClipsDescendants = true,
		Position = UDim2.new(0, 20, 0, 50), Size = UDim2.fromOffset(CANVAS, CANVAS),
	}, { corner(8) })
	viewport.Parent = mapWindow

	mapInner = make("Frame", { Name = "Inner", BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 0), Size = UDim2.fromOffset(CANVAS, CANVAS) })
	mapInner.Parent = viewport

	-- zoom buttons (bottom-right of the viewport)
	local function zoomBtn(text: string, xOff: number, delta: number): TextButton
		local b = make("TextButton", {
			BackgroundColor3 = BG1, BorderSizePixel = 0, AutoButtonColor = true, AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, xOff, 1, -10), Size = UDim2.fromOffset(34, 34), Font = Enum.Font.GothamBold,
			TextSize = 20, TextColor3 = TEXT, Text = text,
		}, { corner(8), make("UIStroke", { Color = BG2, Thickness = 1 }) })
		b.Activated:Connect(function()
			setZoom(zoom * delta)
		end)
		b.Parent = viewport
		return b
	end
	zoomBtn("-", -52, 1 / 1.4)
	zoomBtn("+", -10, 1.4)

	make("TextLabel", {
		BackgroundTransparency = 1, Position = UDim2.new(0, 20, 1, -34), Size = UDim2.new(1, -40, 0, 24),
		Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = DIM,
		Text = "green spawn  -  gold dealer  -  blue ship  -  red is you.  +/- or scroll to zoom.",
	}).Parent = mapWindow

	mapBtn.Activated:Connect(function()
		mapWindow.Visible = not mapWindow.Visible
		if mapWindow.Visible and not built then
			mapBtn.Text = "..."
			task.defer(function()
				if buildFromServer() then
					built = true
					updateView()
				end
				mapBtn.Text = "Map"
			end)
		end
	end)

	-- scroll-wheel zoom while the map is open
	UserInputService.InputChanged:Connect(function(input: InputObject)
		if mapWindow.Visible and input.UserInputType == Enum.UserInputType.MouseWheel then
			setZoom(zoom * (input.Position.Z > 0 and 1.2 or 1 / 1.2))
		end
	end)

	RunService.RenderStepped:Connect(function()
		if mapWindow.Visible and built then
			updateView()
		end
	end)

	gui.Parent = pg
	print("[MapController] started")
end

return MapController

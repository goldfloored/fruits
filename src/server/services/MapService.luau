--!strict
-- MapService.luau  ->  ServerScriptService.Server.services.MapService
--
-- Bakes the world map ON THE SERVER (raycasting a grid over the whole world into
-- an elevation-tinted pixel buffer) and serves it to clients via GetMapData. The
-- server is the right place for this: StreamingEnabled streams distant terrain
-- OUT on clients, so a client can't see the whole world to bake it — but the
-- server always has all of it. Baked once, lazily (on first request), cached for
-- everyone, and handed over as a byte string the client turns back into pixels.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))

local MapService = {}

local TEX = 144 -- texture resolution (TEX x TEX raycasts / pixels)
local SEA = { 40, 78, 120 }

local cached: any = nil
local baking = false

-- Sand (low) -> grass (mid) -> rock/snow (high) by relative elevation.
local function colorForY(y: number, minY: number, maxY: number): (number, number, number)
	local t = (maxY > minY) and (y - minY) / (maxY - minY) or 0.5
	local function lerp(a: number, b: number, k: number): number
		return a + (b - a) * k
	end
	if t < 0.22 then
		return 214, 198, 150
	elseif t < 0.72 then
		local k = (t - 0.22) / 0.5
		return lerp(96, 70, k), lerp(162, 126, k), lerp(92, 70, k)
	end
	local k = (t - 0.72) / 0.28
	return lerp(150, 236, k), lerp(150, 238, k), lerp(156, 244, k)
end

-- Raycast params excluding dynamic / decorative instances so the bake reads the
-- real terrain + static geometry only (not monsters, pickups, gates, players).
local function bakeParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = {}
	for _, name in ipairs({ "Monsters", "WorldFruits", "SafeZone", "FruitDealer" }) do
		local inst = Workspace:FindFirstChild(name)
		if inst then
			table.insert(exclude, inst)
		end
	end
	for _, child in ipairs(Workspace:GetChildren()) do
		if child.Name:match("^AreaGate_") then
			table.insert(exclude, child)
		end
	end
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then
			table.insert(exclude, plr.Character)
		end
	end
	params.FilterDescendantsInstances = exclude
	return params
end

-- The actual bake (yields between rows). Returns the data table, or errors (the
-- caller pcalls it).
local function bake(): any
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true) :: BasePart?
	local c = spawn and spawn.Position or Vector3.new(0, 5, 0)
	local params = bakeParams()

	local function landY(x: number, z: number): number?
		local hit = Workspace:Raycast(Vector3.new(x, c.Y + 500, z), Vector3.new(0, -2000, 0), params)
		if hit and hit.Material ~= Enum.Material.Water then
			return hit.Position.Y
		end
		return nil
	end

	-- pass 1: coarse scan for the land bounding box
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	local span, coarse = 1500, 64
	for i = 0, coarse do
		for j = 0, coarse do
			local x = c.X - span + (i / coarse) * span * 2
			local z = c.Z - span + (j / coarse) * span * 2
			if landY(x, z) then
				minX = math.min(minX, x); maxX = math.max(maxX, x)
				minZ = math.min(minZ, z); maxZ = math.max(maxZ, z)
			end
		end
		if i % 8 == 0 then
			task.wait()
		end
	end
	if minX == math.huge then
		minX, maxX, minZ, maxZ = c.X - 300, c.X + 300, c.Z - 300, c.Z + 300
	end
	-- square + pad (the pad becomes the sea border / out-of-bounds frame)
	local mx, mz = (minX + maxX) / 2, (minZ + maxZ) / 2
	local half = math.max(maxX - minX, maxZ - minZ) / 2 * 1.12 + 40
	minX, maxX, minZ, maxZ = mx - half, mx + half, mz - half, mz + half

	-- pass 2: fine grid -> heights
	local ys = table.create(TEX * TEX, false)
	local minY, maxY = math.huge, -math.huge
	for row = 0, TEX - 1 do
		for col = 0, TEX - 1 do
			local x = minX + (col + 0.5) / TEX * (maxX - minX)
			local z = minZ + (row + 0.5) / TEX * (maxZ - minZ)
			local y = landY(x, z)
			if y then
				ys[row * TEX + col + 1] = y
				minY = math.min(minY, y); maxY = math.max(maxY, y)
			end
		end
		if row % 12 == 0 then
			task.wait()
		end
	end

	-- pass 3: write pixels (RGBA8)
	local buf = buffer.create(TEX * TEX * 4)
	for idx = 0, TEX * TEX - 1 do
		local y = ys[idx + 1]
		local r, g, b
		if y then
			r, g, b = colorForY(y, minY, maxY)
		else
			r, g, b = SEA[1], SEA[2], SEA[3]
		end
		local o = idx * 4
		buffer.writeu8(buf, o, math.floor(r))
		buffer.writeu8(buf, o + 1, math.floor(g))
		buffer.writeu8(buf, o + 2, math.floor(b))
		buffer.writeu8(buf, o + 3, 255)
	end

	-- landmarks (the server has them even when they're streamed out on a far client)
	local landmarks = {}
	if spawn then
		table.insert(landmarks, { x = spawn.Position.X, z = spawn.Position.Z, color = { 120, 220, 140 }, label = "Spawn" })
	end
	local dealer = Workspace:FindFirstChild("FruitDealer")
	if dealer and dealer:IsA("Model") and dealer.PrimaryPart then
		table.insert(landmarks, { x = dealer.PrimaryPart.Position.X, z = dealer.PrimaryPart.Position.Z, color = { 255, 214, 120 }, label = "Dealer" })
	end
	local ship = Workspace:FindFirstChild("Cutter")
	if ship and ship:IsA("Model") then
		local cf = ship:GetBoundingBox()
		table.insert(landmarks, { x = cf.Position.X, z = cf.Position.Z, color = { 120, 200, 255 }, label = "Ship" })
	end

	return {
		tex = TEX,
		bounds = { minX = minX, maxX = maxX, minZ = minZ, maxZ = maxZ },
		pixels = buffer.tostring(buf),
		landmarks = landmarks,
	}
end

-- Get the cached map data, baking it once on first request. Concurrent callers
-- wait for the in-flight bake instead of starting their own. nil if the bake failed.
function MapService.getData(): any
	if cached then
		return cached
	end
	if baking then
		while baking do
			task.wait(0.1)
		end
		return cached
	end
	baking = true
	local ok, data = pcall(bake)
	baking = false
	if ok then
		cached = data
	else
		warn("[MapService] bake failed: " .. tostring(data))
	end
	return cached
end

function MapService.start()
	local remote = Remotes.get("GetMapData") :: RemoteFunction
	remote.OnServerInvoke = function(_player)
		return MapService.getData()
	end
	print("[MapService] started")
end

return MapService

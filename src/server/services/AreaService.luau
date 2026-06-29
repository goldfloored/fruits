--!strict
-- AreaService.luau  ->  ServerScriptService.Server.services.AreaService
--
-- Unlockable zones. For each area it builds a force-field gate near spawn and a
-- Region3-style zone behind it. Two triggers run a DATA check (Areas.meets):
--   * the gate's Touched event  ("check data on touch"), and
--   * a throttled (1 Hz, "limit loop rate") Region3 containment sweep.
-- Meeting the unlock condition records it on the profile (UnlockedAreas) and
-- fires AreaUpdate so the CLIENT tweens the gate open. The server decides; the
-- client only renders.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Areas = require(Shared:WaitForChild("data"):WaitForChild("Areas"))

local DataService = require(script.Parent.DataService)

local AreaService = {}

local gates: { [string]: BasePart } = {}                           -- areaId -> gate part
local zones: { [string]: { center: Vector3, half: Vector3 } } = {} -- areaId -> AABB zone
local lastHint: { [string]: number } = {}                          -- "userId:areaId" -> os.clock

local function v3(t: any): Vector3
	return Vector3.new(t[1], t[2], t[3])
end

local function spawnCenter(): Vector3
	local sp = Workspace:FindFirstChildWhichIsA("SpawnLocation", true) :: BasePart?
	return sp and sp.Position or Vector3.new(0, 5, 0)
end

local function notify(player: Player, text: string)
	local n = Remotes.get("Notify") :: RemoteEvent
	n:FireClient(player, { text = text })
end

local function push(player: Player, profile: any, justUnlocked: string?)
	local u = Remotes.get("AreaUpdate") :: RemoteEvent
	u:FireClient(player, { unlocked = profile.UnlockedAreas, justUnlocked = justUnlocked })
end

-- A player entered (touched / stepped into) an area. Unlock if they qualify;
-- otherwise, on a touch, hint the requirement (debounced so it doesn't spam).
local function onEnter(player: Player, def: any, allowHint: boolean)
	local profile = DataService.get(player)
	if not profile or profile.UnlockedAreas[def.id] then
		return
	end
	if Areas.meets(def, profile) then
		profile.UnlockedAreas[def.id] = true
		push(player, profile, def.id)
		notify(player, def.name .. " unlocked!")
	elseif allowHint then
		local key = player.UserId .. ":" .. def.id
		local now = os.clock()
		if now - (lastHint[key] or 0) > 5 then
			lastHint[key] = now
			notify(player, def.name .. " is locked — " .. Areas.requirementText(def) .. ".")
		end
	end
end

local function buildGate(def: any, center: Vector3)
	local part = Instance.new("Part")
	part.Name = "AreaGate_" .. def.id
	part.Anchored = true
	part.CanCollide = false -- a walk-through portal; gating is by DATA, not physics
	part.Size = v3(def.gateSize)
	part.CFrame = CFrame.new(center + v3(def.gateOffset))
	part.Color = Color3.fromRGB(def.color[1], def.color[2], def.color[3])
	part.Material = Enum.Material.ForceField
	part.Transparency = 0.3
	part.Parent = Workspace
	gates[def.id] = part

	zones[def.id] = { center = center + v3(def.regionOffset), half = v3(def.regionSize) / 2 }

	part.Touched:Connect(function(hit)
		local char = hit:FindFirstAncestorOfClass("Model")
		local player = char and Players:GetPlayerFromCharacter(char)
		if player then
			onEnter(player, def, true)
		end
	end)
end

-- Is a player physically inside an area's Region3 zone right now?
function AreaService.isInArea(player: Player, areaId: string): boolean
	local z = zones[areaId]
	local char = player.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not z or not root then
		return false
	end
	local d = (root :: BasePart).Position - z.center
	return math.abs(d.X) <= z.half.X and math.abs(d.Y) <= z.half.Y and math.abs(d.Z) <= z.half.Z
end

function AreaService.start()
	local center = spawnCenter()
	for _, def in ipairs(Areas.defs) do
		if def.gateOffset then
			buildGate(def, center) -- only gated expansion zones get a physical gate
		end
	end

	-- Sync the unlocked set to each client as they load; starter zones (no gate)
	-- are free, so auto-unlock them.
	DataService.onProfileLoaded(function(player, profile)
		for _, def in ipairs(Areas.defs) do
			if not def.gateOffset and not profile.UnlockedAreas[def.id] then
				profile.UnlockedAreas[def.id] = true
			end
		end
		push(player, profile, nil)
	end)

	-- Throttled Region3 sweep (1 Hz) so entering a zone from any direction unlocks.
	task.spawn(function()
		while true do
			task.wait(1)
			for _, player in ipairs(Players:GetPlayers()) do
				for _, def in ipairs(Areas.defs) do
					if zones[def.id] and AreaService.isInArea(player, def.id) then
						onEnter(player, def, false)
					end
				end
			end
		end
	end)

	print("[AreaService] started")
end

return AreaService

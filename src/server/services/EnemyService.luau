--!strict
-- EnemyService.luau  ->  ServerScriptService.Server.services.EnemyService
--
-- Roaming monsters. Each chases the nearest player and attacks with damage
-- scaled to that target (BaseDamage + DamagePerLevel*level, minus Defense) so it
-- stays a threat at any level. On death the killer — tagged by CombatService via
-- the Humanoid's "LastAttacker" attribute — gets XP + Money + a Luck-based loot
-- roll, and a kill signal fires for QuestService. Bosses are rarer and chunkier.
--
-- The chase is a simple seek (move the anchored model toward the target each
-- Heartbeat); swap in PathfindingService later for obstacle-aware navigation.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local PathfindingService = game:GetService("PathfindingService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Enemies = require(Shared:WaitForChild("data"):WaitForChild("Enemies"))
local Loot = require(Shared:WaitForChild("data"):WaitForChild("Loot"))

local DataService = require(script.Parent.DataService)
local StatService = require(script.Parent.StatService)
local EconomyService = require(script.Parent.EconomyService)
local InventoryService = require(script.Parent.InventoryService)

local EnemyService = {}

type MonsterState = { def: any, lastAttack: number, home: Vector3, raid: boolean, footLift: number, path: { Vector3 }?, pathIdx: number }
local active: { [Model]: MonsterState } = {}
local AI_TICK = 1 / 15 -- AI step interval: limit the loop rate (~15 Hz, not per render frame)
local killListeners: { (player: Player, def: any) -> () } = {}
local safeCenter: Vector3? = nil -- no-aggro bubble centre (set in start)

-- Subscribe to monster kills (QuestService uses this).
function EnemyService.onKill(fn: (player: Player, def: any) -> ())
	table.insert(killListeners, fn)
end

local function fireKill(player: Player, def: any)
	for _, fn in ipairs(killListeners) do
		task.spawn(fn, player, def)
	end
end

local function monstersFolder(): Folder
	local f = Workspace:FindFirstChild("Monsters")
	if not f then
		f = Instance.new("Folder")
		f.Name = "Monsters"
		f.Parent = Workspace
	end
	return f :: Folder
end

-- A point on the island's WALKABLE ground: on land (not underwater), on a gentle
-- slope, and PATH-REACHABLE on foot from the safe zone — so monsters can only
-- spawn where a player can actually walk too (no roofs, cliffs, seabed, or
-- stranded islets). This keeps the spawnable space and the walkable space the
-- same, avoiding the asymmetry. Falls back to just off spawn if nothing fits.
local function isWalkable(from: Vector3, to: Vector3): boolean
	local path = PathfindingService:CreatePath()
	local ok = pcall(function()
		path:ComputeAsync(from + Vector3.new(0, 3, 0), to + Vector3.new(0, 3, 0))
	end)
	return ok and path.Status == Enum.PathStatus.Success
end

local function spawnPosition(): Vector3
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true) :: BasePart?
	local center = spawn and spawn.Position or Vector3.new(0, 5, 0)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local monsters = Workspace:FindFirstChild("Monsters")
	params.FilterDescendantsInstances = monsters and { monsters } or {}

	for _ = 1, 16 do
		local angle = math.random() * math.pi * 2
		local dist = 45 + math.random() * 70 -- 45..115 from spawn
		local x = center.X + math.cos(angle) * dist
		local z = center.Z + math.sin(angle) * dist
		local hit = Workspace:Raycast(Vector3.new(x, center.Y + 140, z), Vector3.new(0, -600, 0), params)
		-- land (not water), gentle slope, and reachable on foot from spawn
		if hit and hit.Material ~= Enum.Material.Water and hit.Normal.Y >= 0.6 and isWalkable(center, hit.Position) then
			return hit.Position
		end
	end
	-- fallback: just off the spawn pad (always reachable, just outside the zone)
	return center + Vector3.new(0, 0, -40)
end

-- The land height at (x, z): ignores monsters and refuses water (returns the
-- fallback over sea, so a moving monster won't sink to the seabed).
local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude

local function groundYAt(x: number, z: number, fallback: number): number
	groundParams.FilterDescendantsInstances = { monstersFolder() }
	local hit = Workspace:Raycast(Vector3.new(x, fallback + 60, z), Vector3.new(0, -400, 0), groundParams)
	if hit and hit.Material ~= Enum.Material.Water then
		return hit.Position.Y
	end
	return fallback
end

-- A quick anchored part for the rig.
local function rigPart(name: string, size: Vector3, color: Color3, cf: CFrame, parent: Instance): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CFrame = cf
	p.Parent = parent
	return p
end

-- Floating name tag; bosses get a bigger, blue plate.
local function addNameplate(def: any, head: BasePart)
	local big = def.isBoss
	local bb = Instance.new("BillboardGui")
	bb.Name = "Nameplate"
	bb.Size = big and UDim2.fromOffset(280, 56) or UDim2.fromOffset(150, 30)
	bb.StudsOffsetWorldSpace = Vector3.new(0, big and 4.4 or 2.4, 0)
	bb.AlwaysOnTop = true
	bb.Parent = head
	local tag = Instance.new("TextLabel")
	tag.Size = UDim2.fromScale(1, 1)
	tag.BackgroundTransparency = 1
	tag.Text = big and ("[BOSS]  " .. def.name) or def.name
	tag.TextColor3 = big and Color3.fromRGB(120, 200, 255) or Color3.fromRGB(235, 235, 235)
	tag.TextStrokeTransparency = 0.35
	tag.TextScaled = true
	tag.Font = Enum.Font.GothamBold
	tag.Parent = bb
end

-- A blue glow aura around a boss.
local function addBossAura(model: Model)
	local hl = Instance.new("Highlight")
	hl.Name = "BossAura"
	hl.FillColor = Color3.fromRGB(60, 130, 255)
	hl.FillTransparency = 0.6
	hl.OutlineColor = Color3.fromRGB(130, 205, 255)
	hl.OutlineTransparency = 0
	hl.Adornee = model
	hl.Parent = model
	if model.PrimaryPart then
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(90, 160, 255)
		light.Range = 18
		light.Brightness = 2.5
		light.Parent = model.PrimaryPart
	end
end

-- Build a "thief" monster: a simple anchored R6-style figure in dark garb with a
-- coloured bandana (tinted by the enemy tier). Driven manually via PivotTo.
local function buildMonster(def: any, pos: Vector3): Model
	local s = def.isBoss and 1.6 or 1
	local model = Instance.new("Model")
	model.Name = def.id

	local base = CFrame.new(pos)
	local cloth = Color3.fromRGB(46, 49, 58)
	local clothDark = Color3.fromRGB(31, 33, 41)
	local skin = Color3.fromRGB(212, 178, 148)

	local root = rigPart("HumanoidRootPart", Vector3.new(2 * s, 2 * s, 1 * s), cloth, base, model)
	root.Transparency = 1
	rigPart("Torso", Vector3.new(2 * s, 2 * s, 1 * s), cloth, base, model)
	local head = rigPart("Head", Vector3.new(1.35 * s, 1.35 * s, 1.35 * s), skin, base * CFrame.new(0, 1.7 * s, 0), model)
	rigPart("Bandana", Vector3.new(1.45 * s, 0.5 * s, 1.45 * s), def.color, base * CFrame.new(0, 1.95 * s, 0), model)
	rigPart("Left Arm", Vector3.new(1 * s, 2 * s, 1 * s), cloth, base * CFrame.new(-1.5 * s, 0, 0), model)
	rigPart("Right Arm", Vector3.new(1 * s, 2 * s, 1 * s), cloth, base * CFrame.new(1.5 * s, 0, 0), model)
	rigPart("Left Leg", Vector3.new(1 * s, 2 * s, 1 * s), clothDark, base * CFrame.new(-0.5 * s, -2 * s, 0), model)
	rigPart("Right Leg", Vector3.new(1 * s, 2 * s, 1 * s), clothDark, base * CFrame.new(0.5 * s, -2 * s, 0), model)

	local humanoid = Instance.new("Humanoid")
	humanoid.MaxHealth = def.health
	humanoid.Health = def.health
	humanoid.NameDisplayDistance = 0 -- hide the default name; we use a custom plate
	humanoid.Parent = model

	model.PrimaryPart = root
	addNameplate(def, head)
	if def.isBoss then
		addBossAura(model)
	end
	return model
end

-- Reward the killer + clean up + keep the population topped up.
local function onDied(model: Model, def: any)
	local state = active[model]
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local killerId = humanoid and humanoid:GetAttribute("LastAttacker")
	local killer = (type(killerId) == "number") and Players:GetPlayerByUserId(killerId) or nil
	if killer then
		StatService.addXP(killer, def.xp)
		EconomyService.grant(killer, Config.Currencies.Money, def.money, "kill:" .. def.id)
		if def.fragments and def.fragments > 0 then
			EconomyService.grant(killer, Config.Currencies.Fragments, def.fragments, "kill:" .. def.id)
		end
		local profile = DataService.get(killer)
		local luck = (profile and profile.Stats.Luck) or 0
		local drop = Loot.roll(luck)
		if drop then
			InventoryService.addLoot(killer, { roll = drop.roll, rarity = drop.rarity })
		end
		fireKill(killer, def)
	end

	active[model] = nil
	model:Destroy()
	-- raid bosses (Sea Beast) are controlled by RaidService
	if state and state.raid then
		return
	end
	-- respawn the same kind on its own timer: thieves (4 min) / world boss (15 min)
	if def.isBoss then
		task.delay(Config.Enemy.BossRespawnDelay, EnemyService.spawnWorldBoss)
	else
		task.delay(Config.Enemy.RespawnDelay, EnemyService.spawnThief)
	end
end

-- Build + register one enemy (private). raid=true => RaidService owns respawns;
-- otherwise onDied schedules a type-based respawn (thief vs world boss).
local function spawnEnemy(def: any, raid: boolean, pos: Vector3?)
	if not def then
		return
	end
	local ground = pos or spawnPosition()
	local lift = 3 * (def.isBoss and 1.6 or 1) -- raise the rig so its feet meet the ground
	local base = ground + Vector3.new(0, lift, 0)
	local model = buildMonster(def, base)
	model.Parent = monstersFolder()
	-- Server authority: the rig is fully ANCHORED and moved only by server PivotTo,
	-- so the server owns its motion implicitly — clients can't simulate or shove an
	-- anchored part. (We deliberately never SetNetworkOwner: it errors on anchored
	-- parts; anchoring already guarantees "network owner = server".)
	active[model] = { def = def, lastAttack = 0, home = base, raid = raid, footLift = lift, path = nil, pathIdx = 1 }
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.Died:Connect(function()
		onDied(model, def)
	end)
end

-- Spawn a random thief (the non-boss pool) out on the island.
function EnemyService.spawnThief()
	local id = Enemies.normal[math.random(1, #Enemies.normal)]
	spawnEnemy(Enemies.get(id), false)
end

-- Spawn the world boss (Warlord) — respawns on the long timer when slain.
function EnemyService.spawnWorldBoss()
	spawnEnemy(Enemies.get(Enemies.boss), false)
end

-- Spawn a raid boss (e.g. Sea Beast) at a position. Raid bosses don't
-- auto-respawn — RaidService controls them.
function EnemyService.spawnBoss(id: string, pos: Vector3?)
	spawnEnemy(Enemies.get(id), true, pos)
end

-- Is a position inside the dealer/spawn safe zone (XZ only)?
local function inSafeZone(pos: Vector3): boolean
	if not safeCenter then
		return false
	end
	local dx, dz = pos.X - safeCenter.X, pos.Z - safeCenter.Z
	return dx * dx + dz * dz <= Config.SafeZone.Radius * Config.SafeZone.Radius
end

-- Find the closest living player to a point, within AggroRange. Players inside
-- the safe zone are ignored, so monsters never target or attack them.
local function nearestPlayer(pos: Vector3): (Player?, BasePart?, number)
	local best, bestRoot, bestDist = nil, nil, math.huge
	for _, plr in ipairs(Players:GetPlayers()) do
		local char = plr.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if root and hum and hum.Health > 0 and not inSafeZone((root :: BasePart).Position) then
			local d = ((root :: BasePart).Position - pos).Magnitude
			if d < bestDist then
				best, bestRoot, bestDist = plr, root :: BasePart, d
			end
		end
	end
	return best, bestRoot, bestDist
end

-- The point a monster should currently move toward: the next un-reached waypoint
-- of its planned path (advancing as it arrives), or the target itself when there
-- is no path (planning failed / not yet computed) — the straight-line fallback.
local function nextWaypoint(state: MonsterState, fromPos: Vector3, targetPos: Vector3): Vector3
	local path = state.path
	if not path or #path == 0 then
		return targetPos
	end
	while state.pathIdx <= #path do
		local wp = path[state.pathIdx]
		local dx, dz = wp.X - fromPos.X, wp.Z - fromPos.Z
		if dx * dx + dz * dz <= 9 then -- within ~3 studs: waypoint reached
			state.pathIdx += 1
		else
			return wp
		end
	end
	return targetPos
end

-- One AI step for every monster.
local function tick(dt: number)
	for model, state in pairs(active) do
		local root = model.PrimaryPart
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		if root and humanoid and humanoid.Health > 0 then
			local player, targetRoot, dist = nearestPlayer(root.Position)
			local homeDist = (root.Position - state.home).Magnitude
			local engaging = player ~= nil and targetRoot ~= nil
				and dist <= Config.Enemy.AggroRange and homeDist <= Config.Enemy.LeashRange
			if engaging and targetRoot then
				if dist > Config.Enemy.AttackRange then
					-- seek the next path waypoint (obstacle-aware), facing the way we move;
						-- straight-lines to the target when there's no path
					local goal = nextWaypoint(state, root.Position, targetRoot.Position)
						local flat = Vector3.new(goal.X - root.Position.X, 0, goal.Z - root.Position.Z)
					if flat.Magnitude > 0.01 then
						local step = flat.Unit * math.min(Config.Enemy.MoveSpeed * dt, flat.Magnitude)
						local nx, nz = root.Position.X + step.X, root.Position.Z + step.Z
						local ny = groundYAt(nx, nz, root.Position.Y - state.footLift) + state.footLift
						model:PivotTo(CFrame.lookAt(Vector3.new(nx, ny, nz), Vector3.new(goal.X, ny, goal.Z)))
					end
				else
					-- attack on cooldown, damage scaled to the target
					local now = os.clock()
					if now - state.lastAttack >= Config.Enemy.AttackInterval then
						state.lastAttack = now
						local th = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
						if th and th.Health > 0 then
							local profile = DataService.get(player)
							local level = (profile and profile.Level) or 1
							local defense = (profile and profile.Stats.Defense) or 0
							local dmg = Config.Enemy.BaseDamage + Config.Enemy.DamagePerLevel * level
							if state.def.isBoss then
								dmg *= Config.Enemy.BossDamageMult
							end
							dmg = math.max(1, dmg - defense * Config.Enemy.DefenceMitigation)
							th:TakeDamage(dmg)
						end
					end
				end
			elseif homeDist > 4 then
				-- no target (or leashed too far) -> drift back to the lair
				local flat = Vector3.new(state.home.X - root.Position.X, 0, state.home.Z - root.Position.Z)
				local stepXZ = (flat.Magnitude > 0.01) and flat.Unit * math.min(Config.Enemy.MoveSpeed * dt, flat.Magnitude) or Vector3.zero
				local nx, nz = root.Position.X + stepXZ.X, root.Position.Z + stepXZ.Z
				local ny = groundYAt(nx, nz, root.Position.Y - state.footLift) + state.footLift
				model:PivotTo(CFrame.new(nx, ny, nz))
			end
		end
	end
end

function EnemyService.start()
	-- establish the no-aggro safe zone around the fruit dealer (covers spawn too)
	local dealer = Workspace:FindFirstChild("FruitDealer")
	if dealer and dealer:IsA("Model") and dealer.PrimaryPart then
		safeCenter = dealer.PrimaryPart.Position
	else
		local sp = Workspace:FindFirstChildWhichIsA("SpawnLocation", true)
		safeCenter = sp and sp.Position or Vector3.new(0, 0, 0)
	end
	do
		local c = safeCenter :: Vector3
		local gy = groundYAt(c.X, c.Z, c.Y)
		local marker = Instance.new("Part")
		marker.Name = "SafeZone"
		marker.Shape = Enum.PartType.Cylinder
		marker.Anchored = true
		marker.CanCollide = false
		marker.CanQuery = false
		marker.CanTouch = false
		marker.Size = Vector3.new(0.6, Config.SafeZone.Radius * 2, Config.SafeZone.Radius * 2)
		marker.CFrame = CFrame.new(c.X, gy + 0.3, c.Z) * CFrame.Angles(0, 0, math.rad(90))
		marker.Color = Color3.fromRGB(90, 205, 140)
		marker.Material = Enum.Material.Neon
		marker.Transparency = 0.5 -- 50% opacity
		marker.Parent = Workspace
	end

	for _ = 1, Config.Enemy.Population do
		task.spawn(EnemyService.spawnThief)
	end
	task.spawn(EnemyService.spawnWorldBoss)
	-- Limit the AI loop rate: step the (heavy) tick at AI_TICK instead of every
	-- render frame, passing the true elapsed time so movement stays smooth.
	local accum = 0
	RunService.Heartbeat:Connect(function(dt)
		accum += dt
		if accum >= AI_TICK then
			tick(accum)
			accum = 0
		end
	end)

	-- SimplePath-style async planner: PathfindingService:ComputeAsync YIELDS, so it
	-- runs here (off the Heartbeat) on its own throttled loop. It computes an
	-- obstacle-aware path for each engaging monster; tick() merely follows the
	-- stored waypoints (and straight-lines if planning fails).
	task.spawn(function()
		while true do
			task.wait(0.4)
			-- Snapshot keys first: ComputeAsync yields below and onDied may remove
			-- entries from `active` during that yield, so don't iterate it directly.
			local models = {}
			for model in pairs(active) do
				table.insert(models, model)
			end
			for _, model in ipairs(models) do
				local state = active[model]
				local root = model.PrimaryPart
				local hum = model:FindFirstChildOfClass("Humanoid")
				if state and root and hum and hum.Health > 0 then
					local _, targetRoot, dist = nearestPlayer(root.Position)
					if targetRoot and dist <= Config.Enemy.AggroRange then
						local path = PathfindingService:CreatePath({ AgentRadius = 2, AgentHeight = 5, AgentCanJump = false })
						local ok = pcall(function()
							path:ComputeAsync(root.Position, (targetRoot :: BasePart).Position)
						end)
						if active[model] then -- still alive after the yield?
							if ok and path.Status == Enum.PathStatus.Success then
								local pts = {}
								for _, wp in ipairs(path:GetWaypoints()) do
									table.insert(pts, wp.Position)
								end
								if #pts > 1 then
									table.remove(pts, 1) -- drop our current position
								end
								state.path = pts
								state.pathIdx = 1
							else
								state.path = nil
							end
						end
					else
						state.path = nil
					end
				end
			end
		end
	end)

	print("[EnemyService] started")
end

return EnemyService

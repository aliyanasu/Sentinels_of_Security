--!nocheck
--[[
	WorldBuilder (ModuleScript, ServerStorage > SoSTools > WorldBuilder)

	Builds Stage 1 (workspace.SoSPlanet) in Edit mode from the low-poly packs in
	ServerStorage > SoSAssets > Packs, so the world is saved in the place and can be
	moved around by hand afterwards. Run it from the command bar:

		require(game.ServerStorage.SoSTools.WorldBuilder).build()

	Art direction (taken from the packs themselves):
	  * Faceted, flat-shaded low poly: hard polygon edges, chunky stacked plateaus,
	    nothing perfectly round. Matte Plastic everywhere.
	  * The ground is the forest-pack plateau chunk (grass #348e40 over warm brown rock
	    #7c5c46), overlapped at slightly different heights so every edge is a little
	    tiered cliff.
	  * Each zone gets one signature material from the packs: meadow = farm wood and
	    red barn; woods = deep pine green; Glowpond = teal water; Echo Cave = slate
	    pillars and pale ice crystals; Shroom Marsh = moss, giant mushrooms, candy
	    trees and blue shelf rocks; Breezy Cliffs = sand-topped orange desert pillars;
	    Sky Islet = snow pillars and ice spikes.
	  * Dirt paths (#a0844f, the forest map's path colour) tie every zone to the Vault.

	Planet.build() (ServerScriptService > SoSServer > Planet) reads the spawn, the
	Vault and the 10 capsule spots from SoSPlanet.Markers when the game starts.
]]

local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")

local Packs = ServerStorage:WaitForChild("SoSAssets"):WaitForChild("Packs")

local M = {}

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------

local WORLD_R = 680 -- radius of the main island
local ZONE_DIST = 420 -- Vault to the middle of each zone
local ZONE_R = 190
local RING_R = 300 -- the ring path
local HILL_R1, HILL_R2 = 62, 128 -- Vault Hill: top tier and middle tier radius
local HILL_TOP, HILL_MID = 14, 7
local POND_R = 95
local PATH_W = 12

local function dir(deg)
	local a = math.rad(deg)
	return Vector3.new(math.sin(a), 0, math.cos(a))
end
local function rightOf(o)
	return Vector3.new(o.Z, 0, -o.X)
end
local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end
local function yawOf(v) -- degrees, so that a model's +Z points along v
	return math.deg(math.atan2(v.X, v.Z))
end

local ZONES = {
	meadow = { angle = 0 },
	pond = { angle = 60 },
	woods = { angle = 120 },
	cave = { angle = 170 },
	cliffs = { angle = 220 },
	marsh = { angle = 285 },
}
local ZONE_ORDER = { "meadow", "pond", "woods", "cave", "cliffs", "marsh" }
for k, z in pairs(ZONES) do
	z.key = k
	z.out = dir(z.angle)
	z.right = rightOf(z.out)
	z.center = z.out * ZONE_DIST
end
local POND_C = ZONES.pond.center + ZONES.pond.out * 20

-- Colours, all picked from the packs.
local function rgb(r, g, b)
	return Color3.fromRGB(r, g, b)
end
local C = {
	grass = rgb(52, 142, 64), -- forest tile grass
	meadow = rgb(75, 151, 75), -- Inno grass
	woods = rgb(31, 128, 29), -- forest map grass
	marsh = rgb(104, 132, 70), -- mossy olive
	stone = rgb(124, 92, 70), -- forest tile rock
	path = rgb(160, 132, 79), -- forest map path
	water = rgb(86, 170, 196),
	waterfall = rgb(170, 222, 236),
	goo = rgb(150, 96, 190),
	wind = rgb(226, 238, 252),
	fuzz = rgb(252, 238, 220),
	ink = rgb(13, 31, 57), -- DD window navy
	glow = rgb(159, 243, 233), -- snow map ice
	lamp = rgb(255, 216, 160),
	sand = rgb(248, 217, 109), -- desert map sand
}

local rng = Random.new(20261209)

---------------------------------------------------------------------------
-- Asset helpers
---------------------------------------------------------------------------

local function A(path)
	local inst = Packs
	for seg in string.gmatch(path, "[^/]+") do
		inst = inst:FindFirstChild(seg)
		if not inst then
			error("WorldBuilder: missing asset " .. path)
		end
	end
	return inst
end

local function partsOf(inst)
	local list = {}
	if inst:IsA("BasePart") then
		table.insert(list, inst)
	end
	for _, d in ipairs(inst:GetDescendants()) do
		if d:IsA("BasePart") then
			table.insert(list, d)
		end
	end
	return list
end

local function aabb(inst)
	local mn = Vector3.new(math.huge, math.huge, math.huge)
	local mx = -mn
	for _, p in ipairs(partsOf(inst)) do
		local cf, h = p.CFrame, p.Size / 2
		for sx = -1, 1, 2 do
			for sy = -1, 1, 2 do
				for sz = -1, 1, 2 do
					local w = cf:PointToWorldSpace(Vector3.new(h.X * sx, h.Y * sy, h.Z * sz))
					mn = mn:Min(w)
					mx = mx:Max(w)
				end
			end
		end
	end
	return mn, mx
end

local function move(inst, delta)
	if inst:IsA("Model") then
		inst:PivotTo(inst:GetPivot() + delta)
	else
		inst.CFrame = inst.CFrame + delta
	end
end

local function turn(inst, yawRad)
	local cf = if inst:IsA("Model") then inst:GetPivot() else inst.CFrame
	local new = CFrame.new(cf.Position) * CFrame.Angles(0, yawRad, 0) * cf.Rotation
	if inst:IsA("Model") then
		inst:PivotTo(new)
	else
		inst.CFrame = new
	end
end

-- Clone an asset, scale it, turn it, and stand it on a point.
-- o: scale, yaw (degrees; random if nil), sink, top (put the top at this height),
--    collide (true/false/nil = keep), parent, tint ({ [partName] = Color3 }), keepScripts, name
-- Returns the clone, its top height and its size.
local function put(src, pos, o)
	o = o or {}
	if typeof(src) == "string" then
		src = A(src)
	end
	local c = src:Clone()
	if c:IsA("Folder") then
		local m = Instance.new("Model")
		m.Name = c.Name
		for _, ch in ipairs(c:GetChildren()) do
			ch.Parent = m
		end
		c:Destroy()
		c = m
	end
	local junk = {}
	for _, d in ipairs(c:GetDescendants()) do
		if d:IsA("SpawnLocation") or (d:IsA("LuaSourceContainer") and not o.keepScripts) then
			table.insert(junk, d)
		end
	end
	for _, d in ipairs(junk) do
		d:Destroy()
	end
	for _, p in ipairs(partsOf(c)) do
		p.Anchored = true
		if o.collide ~= nil then
			p.CanCollide = o.collide
		end
		if o.collide == false then
			p.CanTouch = false
			p.CanQuery = false
		end
		if o.tint and o.tint[p.Name] then
			p.Color = o.tint[p.Name]
		end
	end
	local s = o.scale or 1
	if s ~= 1 then
		if c:IsA("Model") then
			c:ScaleTo(c:GetScale() * s)
		else
			c.Size = c.Size * s
		end
	end
	turn(c, math.rad(o.yaw or rng:NextNumber(0, 360)))
	local mn, mx = aabb(c)
	local dy = if o.top then o.top - mx.Y else pos.Y - mn.Y - (o.sink or 0)
	move(c, Vector3.new(pos.X - (mn.X + mx.X) / 2, dy, pos.Z - (mn.Z + mx.Z) / 2))
	if o.name then
		c.Name = o.name
	end
	c.Parent = o.parent or workspace
	return c, mx.Y + dy, mx - mn
end

local function widthOf(src)
	if typeof(src) == "string" then
		src = A(src)
	end
	local mn, mx = aabb(src)
	return math.max(mx.X - mn.X, mx.Z - mn.Z), mx.Y - mn.Y
end

local function folder(name, parent)
	local f = Instance.new("Model")
	f.Name = name
	f.Parent = parent
	return f
end

local function part(props)
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.Plastic
	for k, v in pairs(props) do
		if k ~= "Parent" then
			p[k] = v
		end
	end
	p.Parent = props.Parent
	return p
end

local function light(p, color, range, brightness)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	l.Parent = p
end

---------------------------------------------------------------------------
-- The planet model, ground queries, markers, keep-clear spots
---------------------------------------------------------------------------

local root, groundF, markersF, clearF

local function setup(fresh)
	root = workspace:FindFirstChild("SoSPlanet")
	if fresh and root then
		root:Destroy()
		root = nil
	end
	if not root then
		root = Instance.new("Model")
		root.Name = "SoSPlanet"
		root.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
		root:SetAttribute("GroundY", 0)
		root:SetAttribute("ResetY", -70)
		root.Parent = workspace
	end
	groundF = root:FindFirstChild("Ground") or folder("Ground", root)
	markersF = root:FindFirstChild("Markers") or folder("Markers", root)
	clearF = root:FindFirstChild("KeepClear") or folder("KeepClear", root)
end

-- A zone's model, emptied first so one zone can be rebuilt on its own.
local function zoneFolder(key)
	local old = root:FindFirstChild(key)
	if old then
		old:Destroy()
	end
	return folder(key, root)
end

local function rayParams(list)
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Include
	rp.FilterDescendantsInstances = list
	return rp
end

-- The top of the ground (tiles only) at x, z, or nil.
local function groundHit(x, z)
	return workspace:Raycast(Vector3.new(x, 500, z), Vector3.new(0, -1000, 0), rayParams({ groundF }))
end
local function groundAt(p)
	local h = groundHit(p.X, p.Z)
	return Vector3.new(p.X, if h then h.Position.Y else 0, p.Z)
end
-- The top of anything solid at x, z.
local function anyAt(p)
	local h = workspace:Raycast(Vector3.new(p.X, 500, p.Z), Vector3.new(0, -1000, 0), rayParams({ root }))
	return Vector3.new(p.X, if h then h.Position.Y else 0, p.Z)
end

local function keep(pos, radius)
	part({
		Name = "Clear",
		Shape = Enum.PartType.Ball,
		Size = Vector3.one,
		Position = flat(pos),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Parent = clearF,
	}):SetAttribute("R", radius)
end

local function isKeptClear(pos, radius)
	local fp = flat(pos)
	for _, k in ipairs(clearF:GetChildren()) do
		if (flat(k.Position) - fp).Magnitude < (k:GetAttribute("R") or 0) + radius then
			return true
		end
	end
	return false
end

local function marker(name, cf)
	local old = markersF:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	part({
		Name = name,
		Size = Vector3.new(2, 2, 2),
		CFrame = cf,
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Parent = markersF,
	})
end

local function capsule(i, pos)
	marker("Capsule" .. i, CFrame.new(pos))
	keep(pos, 9)
end

---------------------------------------------------------------------------
-- Ground tiles
---------------------------------------------------------------------------

local TILE = "ForestTiles/Model"
local TILE_W

local function tile(x, z, top, width, parent, o)
	o = o or {}
	TILE_W = TILE_W or widthOf(TILE)
	local c, t = put(TILE, Vector3.new(x, 0, z), {
		scale = width / TILE_W,
		top = top,
		parent = parent or groundF,
		tint = { Grass = o.grass or C.grass, Stone = o.stone or C.stone },
		yaw = o.yaw,
		name = o.name or "Tile",
	})
	return c, t
end

-- Desert, snow and slate pillars from the maps pack.
local PILLARS = {
	sand = "Maps/Desert  Map/Map Border",
	snow = "Maps/Snow Map/wall",
	slate = "Maps/Stone Map/wall",
}
local pillarW = {}
local function pillar(kind, x, z, top, width, parent, o)
	o = o or {}
	local src = PILLARS[kind]
	pillarW[kind] = pillarW[kind] or widthOf(src)
	return put(src, Vector3.new(x, 0, z), {
		scale = width / pillarW[kind],
		top = top,
		parent = parent or groundF,
		yaw = o.yaw,
		name = o.name or "Pillar",
	})
end

local function zoneAt(p)
	local fp = flat(p)
	local best, bestD = nil, 1
	for _, k in ipairs(ZONE_ORDER) do
		local z = ZONES[k]
		local d = (fp - z.center).Magnitude / ZONE_R
		if d < bestD then
			best, bestD = k, d
		end
	end
	return best
end

local GRASS_TINT = { meadow = C.meadow, woods = C.woods, marsh = C.marsh }

function M.ground()
	setup(true)
	-- A flat floor of big square cells, coloured by zone, with a hole for the pond.
	-- It sits just under the tiles, so the tiles read as gentle faceted bumps.
	local floorF = folder("Floor", groundF)
	local CELL = 60
	local FLOOR_R = WORLD_R - 70
	local cells = math.ceil(FLOOR_R / CELL)
	local FLOOR_TINT = { meadow = C.meadow, woods = C.woods, marsh = C.marsh, cliffs = C.sand, cave = C.grass, pond = C.grass }
	local n = 0
	for i = -cells, cells do
		for j = -cells, cells do
			local p = Vector3.new(i * CELL, 0, j * CELL)
			if p.Magnitude <= FLOOR_R and (p - POND_C).Magnitude > POND_R + 25 then
				part({
					Name = "Floor",
					Size = Vector3.new(CELL, 6, CELL),
					Position = Vector3.new(p.X, -3.5, p.Z),
					Color = C.grass,
					Parent = floorF,
				})
				n += 1
			end
		end
	end
	-- Zone colour patches: three squares turned 30 degrees apart make a 12-sided
	-- patch, which keeps the faceted look.
	for _, k in ipairs(ZONE_ORDER) do
		local tint = FLOOR_TINT[k]
		if tint and tint ~= C.grass then
			local zc = ZONES[k].center
			for r = 0, 2 do
				part({
					Name = "ZonePatch",
					Size = Vector3.new(ZONE_R * 1.7, 0.4, ZONE_R * 1.7),
					CFrame = CFrame.new(zc.X, -0.5, zc.Z) * CFrame.Angles(0, math.rad(r * 30 + ZONES[k].angle), 0),
					Color = tint,
					Parent = floorF,
				})
			end
		end
	end
	task.wait()

	-- Plateau tiles: two rows around the rim, stepping down to the edge, and a
	-- ring around the pond for its banks.
	local S = 58
	local rows = math.ceil(WORLD_R / (S * 0.866)) + 1
	local cols = math.ceil(WORLD_R / S) + 1
	for j = -rows, rows do
		for i = -cols, cols do
			local x = i * S + (j % 2) * S / 2 + rng:NextNumber(-10, 10)
			local z = j * S * 0.866 + rng:NextNumber(-10, 10)
			local p = Vector3.new(x, 0, z)
			local r = p.Magnitude
			local dp = (p - POND_C).Magnitude
			local rim = r <= WORLD_R and r > FLOOR_R - 50
			local bank = dp > POND_R + 12 and dp < POND_R + 60
			if rim or bank then
				local key = zoneAt(p)
				local top = 0
				if r > WORLD_R - 60 then
					local pick = rng:NextNumber()
					top = if pick < 0.35 then 0 elseif pick < 0.75 then -6 else -12
				elseif rim and rng:NextNumber() < 0.3 then
					top = 5 -- a little raised lip here and there
				end
				if key == "cliffs" then
					pillar("sand", x, z, top, rng:NextNumber(62, 74))
				else
					tile(x, z, top, rng:NextNumber(76, 94), groundF, { grass = FLOOR_TINT[key] or C.grass })
				end
				n += 1
				if n % 40 == 0 then
					task.wait()
				end
			end
		end
	end

	local under = folder("Underside", root)
	local stoneSrc = A("ForestTiles/Model/Stone")
	local stoneW = widthOf(stoneSrc)
	for k = 1, 6 do
		local ringR = WORLD_R * (1 - k * 0.15)
		local count = math.max(3, math.ceil(2 * math.pi * ringR / 85))
		for i = 1, count do
			local a = (i + rng:NextNumber(-0.2, 0.2)) / count * 2 * math.pi
			local w = 130 * (1 - k * 0.09)
			put(stoneSrc, Vector3.new(math.cos(a) * ringR, 0, math.sin(a) * ringR), {
				scale = w / stoneW,
				top = -14 - (k - 1) * 22 + rng:NextNumber(-4, 4),
				parent = under,
				name = "Rock",
			})
		end
		task.wait()
	end
	put(stoneSrc, Vector3.zero, { scale = 150 / stoneW, top = -140, parent = under, name = "Rock" })
	return n
end

---------------------------------------------------------------------------
-- Vault Hill
---------------------------------------------------------------------------

function M.hill()
	setup(false)
	local f = zoneFolder("VaultHill")
	-- Middle tier, then the top tier, from big overlapping plateau chunks.
	tile(0, 0, HILL_MID, 150, groundF, { grass = C.meadow, yaw = 10 })
	for i = 1, 9 do
		local a = i / 9 * 2 * math.pi
		tile(math.cos(a) * 82, math.sin(a) * 82, HILL_MID, 96, groundF, { grass = C.meadow })
	end
	tile(0, 0, HILL_TOP, 112, groundF, { grass = C.grass, yaw = 40 })
	for i = 1, 5 do
		local a = i / 5 * 2 * math.pi + 0.3
		tile(math.cos(a) * 30, math.sin(a) * 30, HILL_TOP, 66, groundF, { grass = C.grass })
	end
	local toMeadow = ZONES.meadow.out
	marker("Vault", CFrame.lookAt(Vector3.new(0, HILL_TOP, 0), Vector3.new(toMeadow.X, HILL_TOP, toMeadow.Z)))
	keep(Vector3.zero, 48)

	-- Lamps and lantern posts along the paths, signposts at the foot of the hill.
	for _, k in ipairs(ZONE_ORDER) do
		local z = ZONES[k]
		for _, d in ipairs({ 52, 104 }) do
			local p = z.out * d + z.right * (PATH_W / 2 + 4)
			local g = groundAt(p)
			put(if d == 52 then "StreetLamp/Lamp" else "Inno/Medieval Lantern Holder", g, { parent = f, yaw = yawOf(z.out) })
		end
		local sp = z.out * (HILL_R2 + 30) - z.right * (PATH_W / 2 + 5)
		put("Inno/Direction Poles", groundAt(sp), { parent = f, yaw = yawOf(z.right), scale = 0.8 })
		keep(sp, 5)
	end
	-- Trees, flowers and benches around the hill.
	local trees = { "DD/RoundTree", "DD/BirchTree1", "DD/BirchTree2", "DD/BushyTree" }
	for i = 1, 10 do
		local a = (i + 0.5) / 10 * 2 * math.pi
		local p = Vector3.new(math.cos(a) * 100, 0, math.sin(a) * 100)
		local near = false
		for _, k in ipairs(ZONE_ORDER) do
			local z = ZONES[k]
			if math.abs(p:Dot(z.right)) < 22 and p:Dot(z.out) > 0 then
				near = true
			end
		end
		if not near then
			put(trees[(i % #trees) + 1], groundAt(p), { parent = f, scale = rng:NextNumber(0.7, 0.9), sink = 1 })
			local fp = p * 0.62
			put("DD/Daisy2", groundAt(fp), { parent = f, collide = false, scale = 1.4 })
			put("DD/PurpleFlower1", groundAt(fp + Vector3.new(4, 0, 3)), { parent = f, collide = false, scale = 1.6 })
		end
	end
	for i = 1, 3 do
		local z = ZONES[ZONE_ORDER[i * 2 - 1]]
		local p = z.out * 66 - z.right * (PATH_W / 2 + 5)
		put("Inno/Bench", groundAt(p), { parent = f, yaw = yawOf(z.right) })
	end
end

---------------------------------------------------------------------------
-- Landing Meadow: the farm, the spawn and capsule 1
---------------------------------------------------------------------------

function M.meadow()
	setup(false)
	local z = ZONES.meadow
	local f = zoneFolder("Landing Meadow")
	local toVault = -z.out
	local spawnPos = groundAt(z.center + toVault * 70)
	local spawnCF = CFrame.lookAt(spawnPos, spawnPos + toVault)
	marker("Spawn", spawnCF)
	local sl = Instance.new("SpawnLocation")
	sl.Name = "SoSSpawn"
	sl.Anchored = true
	sl.Size = Vector3.new(10, 1, 10)
	sl.CFrame = spawnCF - Vector3.new(0, 0.4, 0)
	sl.Transparency = 1
	sl.CanCollide = false
	sl.CanQuery = false
	sl.Neutral = true
	sl.Duration = 0
	sl.Parent = f
	keep(spawnPos, 26)

	-- Capsule 1: on a haystack beside the spawn, one hop up.
	local hp = spawnPos + toVault * 16 + z.right * 24
	local _, hayTop = put("DD/HayStack", groundAt(hp), { parent = f, scale = 1.1 })
	put("DD/HayBale1", groundAt(hp - z.right * 11), { parent = f })
	capsule(1, Vector3.new(hp.X, hayTop + 3, hp.Z))

	-- The farm: the barn, the paddock, the windmill, the farm store and the well.
	local barnP = z.center + z.out * 70 - z.right * 95
	put("DD/Barn", groundAt(barnP), { parent = f, yaw = yawOf(z.right) + 90, scale = 1.25 })
	keep(barnP, 34)
	local storeP = z.center + z.out * 140 + z.right * 10
	put("DD/FarmStore", groundAt(storeP), { parent = f, yaw = 180, scale = 1.2 })
	keep(storeP, 20)
	local millP = z.center + z.out * 40 + z.right * 115
	put("DD/Windmill", groundAt(millP), { parent = f, keepScripts = true, scale = 1.4, yaw = -90 })
	keep(millP, 22)
	local wellP = spawnPos - z.right * 26 + toVault * 4
	put("DD/Well", groundAt(wellP), { parent = f })
	keep(wellP, 8)
	local houseP = z.center + z.out * 150 + z.right * 120
	put("HouseScene/House", groundAt(houseP), { parent = f, scale = 0.55, yaw = 200 })
	keep(houseP, 40)

	-- The paddock: a fence around a field of hay bales.
	local pc = z.center + z.out * 40 - z.right * 20
	local hw, hd = 42, 28
	local fenceW = widthOf("DD/Fence1")
	local function fenceLine(a, b)
		local d = b - a
		local n = math.floor(d.Magnitude / fenceW)
		for i = 0, n - 1 do
			local p = a + d.Unit * ((i + 0.5) * fenceW)
			put("DD/Fence1", groundAt(p), { parent = f, yaw = yawOf(d) })
		end
	end
	local c1 = pc - z.right * hw - z.out * hd
	local c2 = pc + z.right * hw - z.out * hd
	local c3 = pc + z.right * hw + z.out * hd
	local c4 = pc - z.right * hw + z.out * hd
	fenceLine(c1, c1 + (c2 - c1) * 0.4) -- a gate gap in the front
	fenceLine(c1 + (c2 - c1) * 0.6, c2)
	fenceLine(c2, c3)
	fenceLine(c3, c4)
	fenceLine(c4, c1)
	for i = 1, 6 do
		local p = pc + z.right * rng:NextNumber(-hw + 8, hw - 8) + z.out * rng:NextNumber(-hd + 8, hd - 8)
		put(if i % 2 == 0 then "DD/HayBale1" else "DD/HayBale2", groundAt(p), { parent = f })
	end
	keep(pc, 50)

	-- Crates, barrels and buckets around the barn and the store.
	local stacks = {
		{ barnP + z.right * 30 - z.out * 12, { "Crates/Low poly crate", "DD/Crate", "Inno/Barrel", "DD/Barrel" } },
		{ storeP - z.right * 22, { "Inno/Crate", "DD/CoinCrate", "DD/WoodenBucket", "DD/MetalBucket" } },
		{ spawnPos + z.right * 30 - toVault * 20, { "Inno/Bags", "Crates/Low poly crate", "Inno/Barrel" } },
	}
	for _, s in ipairs(stacks) do
		for i, a in ipairs(s[2]) do
			put(a, groundAt(s[1] + Vector3.new(rng:NextNumber(-6, 6), 0, rng:NextNumber(-6, 6))), { parent = f })
		end
		keep(s[1], 10)
	end
	put("DD/LampPost", groundAt(spawnPos + toVault * 30 - z.right * 10), { parent = f, yaw = yawOf(z.right) })
	put("Inno/Logs", groundAt(barnP - z.right * 26), { parent = f })
end

---------------------------------------------------------------------------
-- Glowpond: the pond, the island (capsule 2) and the waterfall (capsule 7)
---------------------------------------------------------------------------

function M.pond()
	setup(false)
	local z = ZONES.pond
	local f = zoneFolder("Glowpond")
	local c = POND_C
	local out, right = z.out, z.right

	-- The pond bed and the water.
	tile(c.X, c.Z, -10, 110, groundF, { name = "PondBed", grass = C.stone })
	for i = 1, 7 do
		local a = i / 7 * 2 * math.pi
		tile(c.X + math.cos(a) * 60, c.Z + math.sin(a) * 60, -10, 90, groundF, { name = "PondBed", grass = C.stone })
	end
	local wr = POND_R + 34
	local water = part({
		Name = "Water",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(2, wr * 2, wr * 2),
		CFrame = CFrame.new(c.X, -2.5, c.Z) * CFrame.Angles(0, 0, math.rad(90)),
		Color = C.water,
		Material = Enum.Material.SmoothPlastic,
		Transparency = 0.15,
		CanCollide = false,
		CastShadow = false,
		Parent = f,
	})
	water:SetAttribute("Radius", POND_R + 6)
	water:SetAttribute("Top", -1.5)
	CollectionService:AddTag(water, "SoSWater")

	-- The island in the middle, and capsule 2 on it.
	local isl = c
	tile(isl.X, isl.Z, 1, 28, groundF, { name = "Island", grass = C.meadow })
	put("ForestTiles/Loy Poly Small Tree", Vector3.new(isl.X + 7, 1, isl.Z + 4), { parent = f, scale = 1.1 })
	capsule(2, Vector3.new(isl.X - 4, 4, isl.Z - 3))

	-- Stepping stones from the Vault side to the island. One wide gap (about 16
	-- studs between stones) needs a double jump or a dash.
	local rocks = { "DD/Rock1", "DD/Rock2", "DD/Rock3", "DD/Boulder1", "DD/Boulder4" }
	local toV = -out
	local d = 22
	local k = 0
	while d < POND_R + 10 do
		local p = c + toV * d + right * (if k % 2 == 0 then 5 else -5)
		local h = groundHit(p.X, p.Z)
		if h and h.Position.Y > -1 and h.Instance.Parent and h.Instance.Parent.Name ~= "PondBed" then
			break -- reached the shore
		end
		put(rocks[(k % #rocks) + 1], Vector3.new(p.X, 0, p.Z), { parent = f, scale = 0.9, top = 0.6, name = "SteppingStone" })
		k += 1
		d += if k == 3 then 24 else 12
	end

	-- A short wooden dock and the rowboat.
	local dockP = c - right * (POND_R - 12) - out * 10
	put("Inno/Bridge", Vector3.new(dockP.X, 0, dockP.Z), { parent = f, top = 0.8, yaw = yawOf(right) + 90, scale = 1.2 })
	put("Inno/Rowboat", Vector3.new(dockP.X + right.X * 14, -2.2, dockP.Z + right.Z * 14), { parent = f, collide = false, yaw = yawOf(out) })

	-- The waterfall cliff on the far side, with capsule 7 behind the falling water.
	local cliffP = c + out * (POND_R + 38)
	tile(cliffP.X, cliffP.Z, 42, 120, groundF, { name = "Cliff" })
	tile(cliffP.X, cliffP.Z, 12, 130, groundF, { name = "Cliff" })
	tile(cliffP.X + right.X * 50, cliffP.Z + right.Z * 50, 26, 80, groundF, { name = "Cliff" })
	keep(cliffP, 70)
	local face = workspace:Raycast(Vector3.new(c.X, 20, c.Z), out * 300, rayParams({ groundF }))
	local fp = if face then face.Position else cliffP - out * 55
	fp = Vector3.new(fp.X, 0, fp.Z)
	local sheetP = fp - out * 7
	part({
		Name = "Waterfall",
		Size = Vector3.new(26, 44, 1.2),
		CFrame = CFrame.lookAt(Vector3.new(sheetP.X, 20, sheetP.Z), Vector3.new(sheetP.X, 20, sheetP.Z) + out),
		Color = C.waterfall,
		Material = Enum.Material.SmoothPlastic,
		Transparency = 0.35,
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
		Parent = f,
	})
	local mist = part({
		Name = "Mist",
		Size = Vector3.new(26, 2, 8),
		CFrame = CFrame.lookAt(Vector3.new(sheetP.X, -1, sheetP.Z), Vector3.new(sheetP.X, -1, sheetP.Z) + out),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		Parent = f,
	})
	local pe = Instance.new("ParticleEmitter")
	pe.Color = ColorSequence.new(Color3.new(1, 1, 1))
	pe.Size = NumberSequence.new(2, 5)
	pe.Transparency = NumberSequence.new(0.4, 1)
	pe.Lifetime = NumberRange.new(1, 1.6)
	pe.Rate = 18
	pe.Speed = NumberRange.new(3, 6)
	pe.SpreadAngle = Vector2.new(60, 60)
	pe.Parent = mist
	-- The nook: a ledge between the falling water and the rock, reached from the side.
	local ledgeP = fp - out * 3
	tile(ledgeP.X, ledgeP.Z, 2, 16, groundF, { name = "Ledge", yaw = yawOf(right) })
	for i = 1, 3 do
		local sp = ledgeP + right * (10 + i * 10) - out * 2
		put(rocks[i], Vector3.new(sp.X, 0, sp.Z), { parent = f, scale = 0.8, top = 1.2, name = "SteppingStone" })
	end
	capsule(7, Vector3.new(ledgeP.X, 5, ledgeP.Z))

	-- Lily pads, reeds and a bench.
	for i = 1, 6 do
		local a = rng:NextNumber(0, 2 * math.pi)
		local rr = rng:NextNumber(30, POND_R - 25)
		put("Inno/Lilypads", Vector3.new(c.X + math.cos(a) * rr, -1.45, c.Z + math.sin(a) * rr), { parent = f, collide = false, scale = 2 })
	end
	for i = 1, 5 do
		local a = rng:NextNumber(0, 2 * math.pi)
		put(if i % 2 == 0 then "DD/Seaweed1" else "DD/Seaweed3", Vector3.new(c.X + math.cos(a) * (POND_R - 10), -6, c.Z + math.sin(a) * (POND_R - 10)), { parent = f, collide = false })
	end
	put("Inno/Bench", groundAt(c - out * (POND_R + 22) + right * 30), { parent = f, yaw = yawOf(out) })
end

---------------------------------------------------------------------------
-- Whisper Woods: the Great Tree (capsule 3) and the Fuzzling camp (capsule 4)
---------------------------------------------------------------------------

function M.woods()
	setup(false)
	local z = ZONES.woods
	local f = zoneFolder("Whisper Woods")
	local out, right = z.out, z.right

	-- The Great Tree: a giant flat-topped tree. Leafy platforms spiral up the
	-- trunk; most hops rise 5 studs, every fourth rises 9.5 (a double jump).
	local tp = groundAt(z.center + out * 30)
	local tree, treeTop, size = put("DD/FlatTree", tp, { parent = f, scale = 4.6, yaw = 0, name = "GreatTree" })
	local leaf = tree:FindFirstChild("Leaf", true)
	if leaf then
		leaf.CanCollide = true
	end
	local canopyR = math.max(size.X, size.Z) / 2
	local canopyBottom = if leaf then leaf.Position.Y - leaf.Size.Y / 2 else treeTop - 0.4 * size.Y
	local y = tp.Y + 5
	local a = 0
	local k = 0
	local rr = 18
	while y < treeTop - 4 do
		if y > canopyBottom - 8 then
			rr = canopyR + 7
		end
		local p = tp + Vector3.new(math.cos(a) * rr, 0, math.sin(a) * rr)
		tile(p.X, p.Z, y, 13, f, { name = "Branch", grass = if k % 3 == 0 then C.meadow else C.woods })
		k += 1
		a += math.rad(if rr > 30 then 28 else 46)
		y += if k % 4 == 0 then 9.5 else 5
	end
	-- A little deck on top of the crown, with capsule 3.
	tile(tp.X, tp.Z, treeTop + 0.5, 22, f, { name = "Deck", grass = C.meadow })
	capsule(3, Vector3.new(tp.X, treeTop + 3.5, tp.Z))
	keep(tp, canopyR + 14)
	local flies = part({
		Name = "Fireflies",
		Size = Vector3.new(canopyR * 2, 30, canopyR * 2),
		Position = Vector3.new(tp.X, canopyBottom - 10, tp.Z),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		Parent = f,
	})
	local sp = Instance.new("ParticleEmitter")
	sp.Color = ColorSequence.new(rgb(255, 230, 140))
	sp.LightEmission = 1
	sp.Size = NumberSequence.new(0.35)
	sp.Lifetime = NumberRange.new(3, 5)
	sp.Rate = 10
	sp.Speed = NumberRange.new(0.5, 1.5)
	sp.SpreadAngle = Vector2.new(180, 180)
	sp.Parent = flies

	-- The Fuzzling camp: capsule 4 inside a ring of logs, hugged by Fuzzlings.
	local cp = groundAt(z.center - out * 60 + right * 110)
	capsule(4, cp + Vector3.new(0, 3, 0))
	local camp = folder("FuzzlingCamp", f)
	for i = 0, 7 do
		local a2 = i / 8 * 2 * math.pi
		local p = cp + Vector3.new(math.cos(a2) * 13, 0, math.sin(a2) * 13)
		put(if i % 2 == 0 then "DD/Log" else "Inno/Tree Trunks", groundAt(p), { parent = camp, yaw = math.deg(-a2) })
	end
	for i = 0, 4 do
		local a2 = i / 5 * 2 * math.pi + 0.3
		local around = Vector3.new(math.cos(a2), 0, math.sin(a2))
		local p = cp + around * 4.5
		local fz = put("DD/Bush1", groundAt(p), { parent = camp, scale = 0.42, collide = false, tint = { Bush1 = C.fuzz }, name = "Fuzzling" })
		local mn, mx = aabb(fz)
		for side = -1, 1, 2 do
			local eye = cp + around * 3 + rightOf(around) * side * 0.7
			part({ Name = "Eye", Shape = Enum.PartType.Ball, Size = Vector3.new(0.45, 0.45, 0.45), Position = Vector3.new(eye.X, mx.Y - 0.6, eye.Z), Color = C.ink, CanCollide = false, CanQuery = false, Parent = fz })
		end
	end
	put("Inno/Campfire", groundAt(cp + right * 20), { parent = camp })
	put("Inno/Seat", groundAt(cp + right * 26 + out * 4), { parent = camp })
	put("Cabin", groundAt(cp + right * 46 - out * 6), { parent = camp, yaw = yawOf(-right), scale = 0.9 })
	keep(cp, 30)
	keep(cp + right * 46, 22)

	-- Raised knolls for hopping, fallen logs and mushrooms.
	for i = 1, 10 do
		local p = z.center + Vector3.new(rng:NextNumber(-0.85, 0.85), 0, rng:NextNumber(-0.85, 0.85)) * ZONE_R
		if not isKeptClear(p, 10) and not M.nearPath(p, 10) then
			put(if i % 2 == 0 then "DD/Log" else "Inno/Tree Trunks", groundAt(p), { parent = f, scale = 1.3 })
			keep(p, 8)
		end
	end
end

---------------------------------------------------------------------------
-- Echo Cave: a slate tunnel, a goo pit and the glowing pool (capsule 5)
---------------------------------------------------------------------------

function M.cave()
	setup(false)
	local z = ZONES.cave
	local f = zoneFolder("Echo Cave")
	local out, right = z.out, z.right
	local mouth = z.center - out * 70
	local len = 150
	local halfW = 16
	local wallW = 46
	-- Walls of slate pillars on both sides, a roof of slate slabs, and an end wall.
	for s = 0, len, 34 do
		for side = -1, 1, 2 do
			local p = mouth + out * s + right * side * (halfW + wallW / 2 - 4)
			pillar("slate", p.X, p.Z, 38 + rng:NextNumber(-3, 4), wallW, f, { name = "CaveWall" })
		end
		local rp = mouth + out * (s + 6)
		put("Maps/Stone Map/[LOW POLY] Terrain", Vector3.new(rp.X, 0, rp.Z), { parent = f, scale = 1.5, top = 44, yaw = yawOf(right), name = "CaveRoof" })
	end
	local endP = mouth + out * (len + 30)
	pillar("slate", endP.X, endP.Z, 40, 60, f, { name = "CaveWall" })
	keep(mouth + out * (len / 2), len / 2 + 40)
	-- Boulders and mountains over the top, so it reads as a rocky hill.
	for i = 1, 6 do
		local p = mouth + out * rng:NextNumber(10, len) + right * rng:NextNumber(-40, 40)
		put(if i % 2 == 0 then "DD/Mountain1" else "DD/Mountain3", Vector3.new(p.X, 0, p.Z), { parent = f, scale = rng:NextNumber(1, 1.4), top = 70 + rng:NextNumber(-6, 10), collide = false })
	end
	-- Ice crystals and lanterns at the mouth.
	for side = -1, 1, 2 do
		local p = mouth - out * 6 + right * side * (halfW + 4)
		local cr = put("Maps/Snow Map/Model", groundAt(p), { parent = f, scale = 0.12, name = "Crystal" })
		for _, q in ipairs(partsOf(cr)) do
			q.Material = Enum.Material.Glass
			q.Transparency = 0.15
		end
		light(partsOf(cr)[1], C.glow, 18, 1.5)
		local lp = put("Inno/Lantern", groundAt(mouth + out * 20 + right * side * (halfW - 3)), { parent = f })
		light(partsOf(lp)[1], C.lamp, 20, 1.4)
	end
	-- The goo pit: a strip of purple bog across the tunnel, crossed on stepping rocks.
	local gooStart = 50
	for i = 0, 4 do
		local gp = mouth + out * (gooStart + i * 14)
		local g = part({
			Name = "Goo",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(1, 30, 30),
			CFrame = CFrame.new(gp.X, 0.2, gp.Z) * CFrame.Angles(0, 0, math.rad(90)),
			Color = C.goo,
			Material = Enum.Material.SmoothPlastic,
			CanCollide = false,
			CastShadow = false,
			Parent = f,
		})
		g:SetAttribute("Radius", 14)
		g:SetAttribute("Top", 0.7)
		CollectionService:AddTag(g, "SoSWater")
	end
	local rocks = { "DD/Rock1", "DD/Rock2", "DD/Rock3", "DD/Rock4" }
	for i = 0, 9 do
		local p = mouth + out * (gooStart - 10 + i * 8) + right * (if i % 2 == 0 then 3 else -3)
		put(rocks[(i % 4) + 1], Vector3.new(p.X, 0, p.Z), { parent = f, scale = 0.7, top = 2.8, name = "SteppingStone" })
	end
	-- The glowing pool at the end, with capsule 5 on a rock above it.
	local poolP = mouth + out * (len - 15)
	local pile = put("DD/GemPile", groundAt(poolP + right * 8), { parent = f, scale = 1.6 })
	light(partsOf(pile)[1], C.glow, 30, 2)
	for i = 1, 3 do
		put("DD/Gem" .. i, groundAt(poolP + right * (-8 + i * 3) - out * 4), { parent = f, scale = 2 })
	end
	local _, rockTop = put("DD/Rock4", groundAt(poolP), { parent = f, scale = 0.6 })
	capsule(5, Vector3.new(poolP.X, rockTop + 3, poolP.Z))
end

---------------------------------------------------------------------------
-- Breezy Cliffs (desert mesa, capsule 8) and the Sky Islet (capsule 10)
---------------------------------------------------------------------------

function M.cliffs()
	setup(false)
	local z = ZONES.cliffs
	local f = zoneFolder("Breezy Cliffs")
	local out, right = z.out, z.right
	local mc = z.center + out * 40
	local MESA_TOP = 92
	-- The mesa: three giant sand-topped pillars.
	for i = 0, 2 do
		local a = i / 3 * 2 * math.pi
		local p = mc + Vector3.new(math.cos(a) * 26, 0, math.sin(a) * 26)
		pillar("sand", p.X, p.Z, MESA_TOP + (i - 1) * 2, 110, f, { name = "Mesa" })
	end
	keep(mc, 95)
	-- How far out the mesa reaches in each direction (for the ledges).
	local function edgeAt(ang, y)
		local o = Vector3.new(math.cos(ang), 0, math.sin(ang))
		local from = mc + o * 200 + Vector3.new(0, y, 0)
		local hit = workspace:Raycast(from, -o * 200, rayParams({ f }))
		if hit then
			return (flat(hit.Position) - flat(mc)).Magnitude
		end
		return 70
	end
	-- Ledges spiralling up the mesa: about 5 higher each time; two long gaps
	-- (about 24 studs, same height) need a jump plus an air dash. Capsule 8 sits
	-- on a wide ledge halfway up.
	local ang = math.rad(yawOf(-out)) -- start on the side facing the Vault
	ang = math.atan2((-out).Z, (-out).X)
	local y = 5
	local k = 0
	local placed8 = false
	while y <= MESA_TOP do
		local r = edgeAt(ang, y - 3) + 6
		local p = mc + Vector3.new(math.cos(ang), 0, math.sin(ang)) * r
		local wide = (not placed8) and y >= MESA_TOP / 2
		pillar("sand", p.X, p.Z, y, if wide then 24 else 15, f, { name = "Ledge" })
		if wide then
			capsule(8, Vector3.new(p.X, y + 3, p.Z))
			placed8 = true
		end
		k += 1
		local long = (k == 6 or k == 12)
		local step = if long then 24 + 15 else 21 -- ledges are 15 wide: 6-stud gaps, or 24 for the long ones
		ang += step / r
		if not long then
			y += 5
		end
	end
	-- The updraft on top of the mesa, and the Sky Islet above.
	local upP = mc + (-out) * 10
	local colTop = MESA_TOP + 62
	local wind = part({
		Name = "Updraft",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(colTop - MESA_TOP, 18, 18),
		CFrame = CFrame.new(upP.X, (MESA_TOP + colTop) / 2, upP.Z) * CFrame.Angles(0, 0, math.rad(90)),
		Color = C.wind,
		Material = Enum.Material.SmoothPlastic,
		Transparency = 0.85,
		CanCollide = false,
		CanQuery = false,
		CastShadow = false,
		Parent = f,
	})
	wind:SetAttribute("Radius", 9)
	wind:SetAttribute("Bottom", MESA_TOP - 1)
	wind:SetAttribute("Top", colTop)
	CollectionService:AddTag(wind, "SoSUpdraft")
	local wpe = Instance.new("ParticleEmitter")
	wpe.Color = ColorSequence.new(Color3.new(1, 1, 1))
	wpe.Size = NumberSequence.new(0.6, 0.2)
	wpe.Transparency = NumberSequence.new(0.3, 1)
	wpe.Lifetime = NumberRange.new(1.2, 2)
	wpe.Rate = 30
	wpe.Speed = NumberRange.new(20, 30)
	wpe.EmissionDirection = Enum.NormalId.Right -- the cylinder's axis points up
	wpe.Parent = wind
	-- Snow stepping stones from the top of the updraft to the islet (gaps about 13).
	local isletP = upP + (-out) * 80 + right * 30
	local from = upP
	local steps = 4
	for i = 1, steps do
		local t = i / (steps + 1)
		local p = from:Lerp(isletP, t)
		put("Maps/Snow Map/[LOW POLY] Terrain", Vector3.new(p.X, 0, p.Z), { parent = f, scale = 0.28, top = colTop + 2 + i * 2, name = "SkyStone" })
	end
	-- The islet: snow pillars with snowy trees and ice spikes.
	local islet = zoneFolder("Sky Islet")
	local IT = colTop + 14
	pillar("snow", isletP.X, isletP.Z, IT, 52, islet, { name = "Islet" })
	for i = 1, 3 do
		local a = i / 3 * 2 * math.pi
		local p = isletP + Vector3.new(math.cos(a) * 18, 0, math.sin(a) * 18)
		pillar("snow", p.X, p.Z, IT - 3 - i, 30, islet, { name = "Islet" })
	end
	for i = 1, 4 do
		local a = i / 4 * 2 * math.pi + 0.4
		local p = isletP + Vector3.new(math.cos(a) * 16, 0, math.sin(a) * 16)
		put("Maps/Snow Map/Low poly snow tree", anyAt(p), { parent = islet, scale = rng:NextNumber(0.8, 1.2) })
	end
	local spike = put("Maps/Snow Map/Model", anyAt(isletP + right * 14), { parent = islet, scale = 0.1, collide = false })
	for _, q in ipairs(partsOf(spike)) do
		q.Material = Enum.Material.Glass
	end
	capsule(10, Vector3.new(isletP.X, IT + 3, isletP.Z))

	-- Desert dressing at the foot of the mesa.
	local dressing = {
		"Maps/Desert  Map/Two Cactus", "Maps/Desert  Map/One Cactus", "Maps/Desert  Map/There Cactus",
		"DD/Cactus1", "DD/Cactus2", "DD/TallFlowerCactus", "DD/ShortFlowerCactus",
		"Maps/Desert  Map/BiggerTumbleweed", "Maps/Desert  Map/SamllerTumbleweed",
		"Maps/Desert  Map/Pillar1", "Maps/Desert  Map/Pillar2", "DD/Bone",
	}
	for i = 1, 30 do
		local p = z.center + Vector3.new(rng:NextNumber(-0.9, 0.9), 0, rng:NextNumber(-0.9, 0.9)) * ZONE_R
		if not isKeptClear(p, 6) and not M.nearPath(p, 8) then
			put(dressing[(i % #dressing) + 1], groundAt(p), { parent = f, scale = rng:NextNumber(1, 1.6) })
		end
	end
	for i = 1, 5 do
		local p = z.center + Vector3.new(rng:NextNumber(-0.9, 0.9), 0, rng:NextNumber(-0.9, 0.9)) * ZONE_R
		if not isKeptClear(p, 14) and not M.nearPath(p, 14) then
			put(if i % 2 == 0 then "DD/PalmTree2" else "DD/PalmTree3", groundAt(p), { parent = f, scale = rng:NextNumber(0.9, 1.2) })
			keep(p, 10)
		end
	end
	local pyrP = z.center - right * 120 + out * 60
	put("Maps/Desert  Map/Pyramid", groundAt(pyrP), { parent = f, yaw = 45 })
	keep(pyrP, 30)
	put("DD/RibCage", groundAt(z.center + right * 110 - out * 40), { parent = f })
	for i = 1, 4 do
		local p = z.center + right * (i % 2 == 0 and 1 or -1) * rng:NextNumber(90, 150) + out * rng:NextNumber(-80, 120)
		if not isKeptClear(p, 20) and not M.nearPath(p, 20) then
			put("DD/CanyonRock" .. i, groundAt(p), { parent = f, scale = rng:NextNumber(1.2, 1.8), sink = 2 })
			keep(p, 18)
		end
	end
end

---------------------------------------------------------------------------
-- Shroom Marsh: mushroom stairs (capsule 6) and the Peekaboo mushroom (capsule 9)
---------------------------------------------------------------------------

local function mushroom(pos, capW, parent, o)
	o = o or {}
	local mw = widthOf("DD/Mushroom1")
	local m, top = put("DD/Mushroom1", pos, { parent = parent, scale = capW / mw, top = o.top, yaw = o.yaw, tint = o.tint })
	local cap = m:FindFirstChild("Cap")
	-- A raised mushroom gets a longer stem, so it still stands on the ground.
	local stem = m:FindFirstChild("Stem")
	if stem then
		local bottom = stem.Position.Y - stem.Size.Y / 2
		if bottom > pos.Y then
			local grow = bottom - pos.Y + 0.5
			stem.Size += Vector3.new(0, grow, 0)
			stem.Position -= Vector3.new(0, grow / 2, 0)
		end
	end
	return m, top, cap
end

function M.marsh()
	setup(false)
	local z = ZONES.marsh
	local f = zoneFolder("Shroom Marsh")
	local out, right = z.out, z.right
	local mh = select(2, widthOf("DD/Mushroom1")) / widthOf("DD/Mushroom1") -- height per cap width

	-- The mushroom staircase to a high rock, and capsule 6 on top. Gaps about
	-- 6 studs; most rises are 5, two rise 10 (double jump).
	local stairs = folder("MushroomStairs", f)
	local base = z.center - out * 30 + right * 70
	local top = 0
	local h = 5
	local p = base
	for k = 0, 8 do
		p = base + out * (k * 17) + right * (math.sin(k * 0.9) * 5)
		local g = groundAt(p).Y
		local capW = math.clamp((h - g) / mh, 8, 14)
		local m, t = mushroom(Vector3.new(p.X, g, p.Z), capW, stairs, { top = g + h })
		top = t
		h += if k == 3 or k == 6 then 10 else 5
	end
	local ledge = p + out * 22
	local rock, rockTop = put("DD/CanyonRock2", groundAt(ledge), { parent = stairs, scale = 1.2 })
	move(rock, Vector3.new(0, (top + 5) - rockTop, 0))
	-- Fill under the rock so it isn't floating.
	put("DD/Mountain1", groundAt(ledge), { parent = stairs, top = top + 2, scale = 0.6 })
	capsule(6, Vector3.new(ledge.X, top + 5 + 3, ledge.Z))
	keep(base + out * 70, 95)

	-- Capsule 9 on top of the biggest mushroom; a bouncy mushroom beside it.
	local hide = groundAt(z.center + out * ZONE_R * 0.45 - right * 80)
	local _, bigTop = mushroom(hide, 30, f, { top = hide.Y + 26, tint = { Cap = rgb(196, 92, 160) } })
	capsule(9, Vector3.new(hide.X, bigTop + 3, hide.Z))
	local bp = groundAt(hide - out * 26)
	local _, _, bcap = mushroom(bp, 9, f, { tint = { Cap = rgb(255, 200, 80) } })
	if bcap then
		bcap.Name = "BouncyCap"
		CollectionService:AddTag(bcap, "SoSBouncy")
	end
	keep(hide, 40)

	-- Bouncy mushrooms dotted around, giant landmark mushrooms, shelf rocks,
	-- candy trees and plum puddles.
	for i = 1, 6 do
		local q = z.center + Vector3.new(rng:NextNumber(-0.75, 0.75), 0, rng:NextNumber(-0.75, 0.75)) * ZONE_R
		if not isKeptClear(q, 8) and not M.nearPath(q, 8) then
			local _, _, cap = mushroom(groundAt(q), 9, f, { tint = { Cap = rgb(255, 200, 80) } })
			if cap then
				cap.Name = "BouncyCap"
				CollectionService:AddTag(cap, "SoSBouncy")
			end
			keep(q, 8)
		end
	end
	for i = 1, 6 do
		local q = z.center + Vector3.new(rng:NextNumber(-0.85, 0.85), 0, rng:NextNumber(-0.85, 0.85)) * ZONE_R
		if not isKeptClear(q, 20) and not M.nearPath(q, 20) then
			mushroom(groundAt(q), rng:NextNumber(24, 36), f)
			keep(q, 18)
		end
	end
	local shelves = { "DD/Shelf2", "DD/Shelf3", "DD/Shelf4" }
	for i = 1, 4 do
		local q = z.center + Vector3.new(rng:NextNumber(-0.9, 0.9), 0, rng:NextNumber(-0.9, 0.9)) * ZONE_R
		if not isKeptClear(q, 24) and not M.nearPath(q, 24) then
			put(shelves[(i % 3) + 1], groundAt(q), { parent = f, scale = rng:NextNumber(0.7, 1), sink = 3 })
			keep(q, 22)
		end
	end
	local candy = { "DD/Candyfloss1", "DD/Candyfloss2", "DD/Candyfloss3", "DD/Candyfloss4", "DD/LollyPop", "DD/LollyPopSplit", "DD/SwirlyPop" }
	for i = 1, 16 do
		local q = z.center + Vector3.new(rng:NextNumber(-0.9, 0.9), 0, rng:NextNumber(-0.9, 0.9)) * ZONE_R
		if not isKeptClear(q, 8) and not M.nearPath(q, 8) then
			put(candy[(i % #candy) + 1], groundAt(q), { parent = f, scale = rng:NextNumber(1, 1.5) })
			keep(q, 7)
		end
	end
	for i = 1, 8 do
		local q = z.center + Vector3.new(rng:NextNumber(-0.8, 0.8), 0, rng:NextNumber(-0.8, 0.8)) * ZONE_R
		if not isKeptClear(q, 10) and not M.nearPath(q, 10) then
			local g = groundAt(q)
			local rr = rng:NextNumber(5, 10)
			local pud = part({
				Name = "Puddle",
				Shape = Enum.PartType.Cylinder,
				Size = Vector3.new(0.4, rr * 2, rr * 2),
				CFrame = CFrame.new(g.X, g.Y + 0.15, g.Z) * CFrame.Angles(0, 0, math.rad(90)),
				Color = C.goo,
				Material = Enum.Material.SmoothPlastic,
				CanCollide = false,
				CastShadow = false,
				Parent = f,
			})
			pud:SetAttribute("Radius", rr - 1)
			pud:SetAttribute("Top", g.Y + 0.35)
			CollectionService:AddTag(pud, "SoSWater")
			keep(q, rr)
		end
	end
end

---------------------------------------------------------------------------
-- Paths: dirt paths from the Vault to every zone, and a ring path
---------------------------------------------------------------------------

local function pathSegments()
	local segs = {}
	for _, k in ipairs(ZONE_ORDER) do
		local z = ZONES[k]
		local stop = if k == "pond" then ZONE_DIST - POND_R - 20 else ZONE_DIST - 60
		table.insert(segs, { Vector3.zero, z.out * stop })
	end
	local n = 48
	for i = 0, n - 1 do
		local a1, a2 = i / n * 360, (i + 1) / n * 360
		table.insert(segs, { dir(a1) * RING_R, dir(a2) * RING_R })
	end
	return segs
end
M.SEGMENTS = pathSegments()

local function distToSeg(p, a, b)
	local ab = b - a
	local t = math.clamp((p - a):Dot(ab) / math.max(ab:Dot(ab), 1e-6), 0, 1)
	return (a + ab * t - p).Magnitude
end

function M.nearPath(p, extra)
	local fp = flat(p)
	for _, s in ipairs(M.SEGMENTS) do
		if distToSeg(fp, s[1], s[2]) < PATH_W / 2 + (extra or 0) then
			return true
		end
	end
	return false
end

function M.paths()
	setup(false)
	local f = root:FindFirstChild("Paths") or folder("Paths", root)
	f:ClearAllChildren()
	local function strip(a, b, y)
		local d = flat(b - a)
		if d.Magnitude < 0.5 then
			return
		end
		local mid = (a + b) / 2
		part({
			Name = "Path",
			Size = Vector3.new(PATH_W, 0.4, d.Magnitude + 1),
			CFrame = CFrame.lookAt(Vector3.new(mid.X, y + 0.2, mid.Z), Vector3.new(b.X, y + 0.2, b.Z)),
			Color = C.path,
			Parent = f,
		})
	end
	local function ramp(low, high)
		local d = high - low
		local mid = (low + high) / 2
		part({
			Name = "Ramp",
			Size = Vector3.new(PATH_W, 1, d.Magnitude + 2),
			CFrame = CFrame.lookAt(mid, high) * CFrame.new(0, -0.3, 0),
			Color = C.path,
			Parent = f,
		})
	end
	local STEP = 3
	for _, s in ipairs(M.SEGMENTS) do
		local a, b = s[1], s[2]
		local d = b - a
		local n = math.max(1, math.floor(d.Magnitude / STEP))
		local u = d.Unit
		local runStart, runY = nil, nil
		local prev = nil
		for i = 0, n do
			local p = a + d * (i / n)
			local h = groundHit(p.X, p.Z)
			local y = if h then h.Position.Y else nil
			local ok = y ~= nil
			if y and p.Magnitude < 48 then
				ok = false -- the Vault itself
			end
			if not ok then
				if runStart then
					strip(runStart, prev, runY)
				end
				runStart, runY = nil, nil
			elseif not runStart then
				runStart, runY = p, y
			elseif math.abs(y - runY) > 0.8 then
				strip(runStart, prev, runY)
				local rise = y - runY
				if math.abs(rise) <= 9 then
					if rise > 0 then
						ramp(Vector3.new(p.X, runY, p.Z) - u * (rise * 2.6), Vector3.new(p.X, y, p.Z) + u * 1)
					else
						ramp(Vector3.new(prev.X, y, prev.Z) + u * (-rise * 2.6), Vector3.new(prev.X, runY, prev.Z) - u * 1)
					end
				end
				runStart, runY = p, y
			else
				runY = math.max(runY, y)
			end
			prev = p
		end
		if runStart and prev then
			strip(runStart, prev, runY)
		end
		task.wait()
	end
end

---------------------------------------------------------------------------
-- Scatter: trees, bushes, rocks and flowers everywhere else
---------------------------------------------------------------------------

local SCATTER = {
	meadow = {
		{ list = { "ForestTiles/Tree", "ForestTiles/Loy Poly Small Tree", "DD/RoundTree", "DD/BirchTree1", "Inno/Tree 1" }, n = 22, scale = { 1, 1.6 }, r = 9, big = true },
		{ list = { "DD/Bush1", "DD/Bush2", "Inno/Foliage" }, n = 26, scale = { 1, 1.5 }, r = 5 },
		{ list = { "DD/Daisy2", "DD/PurpleFlower1", "Inno/Flowers", "DD/Grass1", "DD/Grass2", "DD/Grass3", "Inno/Grass" }, n = 90, scale = { 1.3, 2 }, r = 1, decor = true },
		{ list = { "DD/Rock1", "DD/Rock2", "Inno/Rocks" }, n = 10, scale = { 0.6, 1 }, r = 5 },
	},
	woods = {
		{ list = { "ForestTiles/Tree", "ForestTiles/Loy Poly Small Tree", "DD/PineTree1", "DD/PineTree2", "DD/FirTree1", "DD/FirTree2", "DD/BirchTree2", "Inno/Pine Trees", "Inno/Tree 1", "Inno/Tree 2" }, n = 120, scale = { 1.2, 2.2 }, r = 7, big = true },
		{ list = { "DD/Fern1", "DD/Fern2", "DD/TallFern1", "DD/TallFern2", "DD/Bush1" }, n = 50, scale = { 0.8, 1.3 }, r = 4 },
		{ list = { "Inno/Mushrooms", "DD/Mushroom1", "Inno/Foliage" }, n = 40, scale = { 1, 1.8 }, r = 1, decor = true },
	},
	pond = {
		{ list = { "DD/TallFern1", "DD/Fern2", "Inno/Grass", "DD/Bush2" }, n = 40, scale = { 1, 1.5 }, r = 3 },
		{ list = { "DD/BirchTree1", "DD/BirchTree2", "ForestTiles/Tree" }, n = 12, scale = { 0.9, 1.4 }, r = 8, big = true },
		{ list = { "DD/Daisy2", "DD/PurpleFlower1", "DD/Grass3" }, n = 40, scale = { 1.3, 2 }, r = 1, decor = true },
	},
	cave = {
		{ list = { "DD/Rock1", "DD/Rock2", "DD/Rock3", "DD/Rock4", "DD/Boulder1", "DD/Boulder4", "Maps/Forest Map/rockStone" }, n = 40, scale = { 0.8, 1.8 }, r = 6 },
		{ list = { "ForestTiles/Loy Poly Small Tree", "DD/PineTree2" }, n = 14, scale = { 1, 1.6 }, r = 7, big = true },
		{ list = { "DD/Grass1", "DD/Grass2", "Inno/Grass" }, n = 40, scale = { 1.3, 2 }, r = 1, decor = true },
	},
	marsh = {
		{ list = { "DD/Fern1", "DD/TallFern2", "DD/Seaweed1", "DD/Seaweed3", "Inno/Mushrooms" }, n = 50, scale = { 1, 1.5 }, r = 3 },
		{ list = { "DD/Kelp1", "DD/Kelp2" }, n = 10, scale = { 0.6, 0.9 }, r = 3 },
	},
	cliffs = {},
	grass = {
		{ list = { "ForestTiles/Tree", "ForestTiles/Loy Poly Small Tree", "Inno/Tree 1", "DD/RoundTree", "DD/PineTree1" }, n = 70, scale = { 1, 1.8 }, r = 8, big = true },
		{ list = { "DD/Bush1", "DD/Bush2", "Inno/Foliage", "DD/Rock1", "DD/Rock3" }, n = 50, scale = { 0.8, 1.4 }, r = 5 },
		{ list = { "DD/Daisy2", "DD/PurpleFlower1", "DD/Grass1", "DD/Grass2", "Inno/Flowers" }, n = 120, scale = { 1.3, 2 }, r = 1, decor = true },
	},
}

-- Raised plateaus around the island for relief: 5 high (one jump) or 10 (double jump).
function M.knolls()
	setup(false)
	local n = 0
	for _ = 1, 400 do
		if n >= 34 then
			break
		end
		local a = rng:NextNumber(0, 2 * math.pi)
		local r = rng:NextNumber(HILL_R2 + 40, WORLD_R - 120)
		local p = Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		local key = zoneAt(p)
		local w = rng:NextNumber(46, 70)
		if key ~= "cliffs" and key ~= "cave" and (p - POND_C).Magnitude > POND_R + 70 and not M.nearPath(p, w / 2 + 4) and not isKeptClear(p, w / 2) then
			local g = groundAt(p).Y
			if g > -1 and g < 1 then
				local tint = ({ meadow = C.meadow, woods = C.woods, marsh = C.marsh })[key] or C.grass
				tile(p.X, p.Z, if rng:NextNumber() < 0.35 then 10 else 5, w, groundF, { grass = tint, name = "Knoll" })
				if rng:NextNumber() < 0.4 then
					local q = p + Vector3.new(rng:NextNumber(-8, 8), 0, rng:NextNumber(-8, 8))
					tile(q.X, q.Z, 15, w * 0.5, groundF, { grass = tint, name = "Knoll" })
				end
				keep(p, w / 2)
				n += 1
			end
		end
	end
	return n
end

function M.scatter()
	setup(false)
	local f = root:FindFirstChild("Scenery") or folder("Scenery", root)
	local placed = 0
	for key, groups in pairs(SCATTER) do
		for _, g in ipairs(groups) do
			local tries = 0
			local n = 0
			while n < g.n and tries < g.n * 6 do
				tries += 1
				local p
				if key == "grass" then
					local a = rng:NextNumber(0, 2 * math.pi)
					local r = rng:NextNumber(HILL_R2 + 20, WORLD_R - 30)
					p = Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
					if zoneAt(p) then
						p = nil
					end
				else
					local zc = ZONES[key].center
					local a = rng:NextNumber(0, 2 * math.pi)
					local r = math.sqrt(rng:NextNumber()) * ZONE_R
					p = zc + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
					if p.Magnitude > WORLD_R - 25 then
						p = nil
					end
				end
				if p and not M.nearPath(p, g.r + 2) and not isKeptClear(p, g.r) then
					local h = groundHit(p.X, p.Z)
					if h and h.Instance.Parent and h.Instance.Parent.Name ~= "PondBed" and h.Position.Y > -8 and h.Position.Y < 20 then
						local src = g.list[rng:NextInteger(1, #g.list)]
						put(src, h.Position, {
							parent = f,
							scale = rng:NextNumber(g.scale[1], g.scale[2]),
							collide = if g.decor then false else nil,
							sink = if g.big then 0.6 else 0.2,
						})
						if g.r >= 4 then
							keep(p, g.r)
						end
						n += 1
						placed += 1
						if placed % 30 == 0 then
							task.wait()
						end
					end
				end
			end
		end
	end
	return placed
end

---------------------------------------------------------------------------
-- Sky: clouds and lighting
---------------------------------------------------------------------------

function M.sky()
	setup(false)
	local f = root:FindFirstChild("Clouds") or folder("Clouds", root)
	f:ClearAllChildren()
	for i = 1, 26 do
		local a = i / 26 * 2 * math.pi + rng:NextNumber(-0.1, 0.1)
		local r = rng:NextNumber(WORLD_R + 120, WORLD_R + 420)
		local y = rng:NextNumber(-120, 160)
		put("DD/Cloud2", Vector3.new(math.cos(a) * r, y, math.sin(a) * r), { parent = f, scale = rng:NextNumber(2.5, 5), collide = false })
	end
	Lighting.ClockTime = 14
	Lighting.Brightness = 2.6
	Lighting.Ambient = rgb(120, 118, 132)
	Lighting.OutdoorAmbient = rgb(160, 158, 176)
	local atm = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
	atm.Density = 0.22
	atm.Offset = 0.15
	atm.Color = rgb(206, 226, 250)
	atm.Decay = rgb(160, 196, 240)
	atm.Glare = 0
	atm.Haze = 0.6
	atm.Parent = Lighting
end

function M.finish()
	setup(false)
	clearF:Destroy()
	local base = workspace:FindFirstChild("Baseplate")
	if base then
		base.Transparency = 1
		base.CanCollide = false
	end
	local count = 0
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("BasePart") then
			count += 1
		end
	end
	return count
end

function M.build()
	local t = os.clock()
	M.ground()
	M.hill()
	M.meadow()
	M.pond()
	M.woods()
	M.cave()
	M.cliffs()
	M.marsh()
	M.paths()
	M.knolls()
	M.scatter()
	M.sky()
	local n = M.finish()
	return string.format("Built SoSPlanet: %d parts in %.1f s", n, os.clock() - t)
end

return M

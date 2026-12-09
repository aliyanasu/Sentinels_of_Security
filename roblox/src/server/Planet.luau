--!strict
--[[
	Planet (ModuleScript, ServerScriptService > SoSServer > Planet)

	Builds the tiny planet in the Workspace when the game starts: a round floating
	island with eight zones, paths from the Vault to every zone, the landmarks you
	can see from the hill, and the 10 spots where the Data Capsules wait.

	Everything is made from Roblox parts in code: balls, cylinders and a few
	blocks, in soft muted colours. Nothing needs placing by hand. The style is a
	greybox: a stand-in that later stages, or your own models, can replace.

	Size: Config.PLANET_SCALE. At 1 the planet matches the design doc (about
	3 minutes to run straight across). Try 0.6 for a smaller planet. Every zone,
	path and capsule moves with it.

	Layout (seen from above, the Landing Meadow is at the bottom):

	                    Breezy Cliffs   Echo Cave
	                 (Sky Islet above)
	           Shroom Marsh                  Whisper Woods
	                          Vault Hill
	                                       Glowpond
	                      Landing Meadow

	Planet.build() is safe to call more than once: it builds the first time and
	returns the same layout after that.
]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")

local Config = require(script.Parent.Config)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("SoSShared")
local PlanetInfo = require(Shared:WaitForChild("PlanetInfo"))
local Tuning = require(Shared:WaitForChild("Tuning"))

local Planet = {}

export type Layout = {
	spawn: CFrame, -- where the player lands, facing the Vault
	vault: CFrame, -- the Vault's base, facing the Landing Meadow
	capsules: { Vector3 }, -- the 10 capsule spots, in PlanetInfo.CAPSULES order
	groundY: number, -- the height of the flat ground
}

---------------------------------------------------------------------------
-- Palette: muted but colourful, never neon (design doc, "Colour")
---------------------------------------------------------------------------

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local C = {
	grass = rgb(160, 186, 136), -- sage
	meadow = rgb(176, 198, 142),
	woods = rgb(122, 158, 112), -- moss
	pond = rgb(150, 184, 152),
	cave = rgb(128, 136, 124),
	cliffs = rgb(176, 170, 152),
	marsh = rgb(160, 150, 178), -- lavender
	hill = rgb(150, 178, 128),
	dirt = rgb(150, 122, 100),
	dirtDark = rgb(126, 102, 88),
	rock = rgb(168, 160, 150), -- warm grey
	rockDark = rgb(132, 126, 120),
	path = rgb(206, 198, 182),
	trunk = rgb(142, 112, 90),
	leafA = rgb(128, 166, 112),
	leafB = rgb(148, 182, 122),
	leafC = rgb(110, 148, 104),
	water = rgb(126, 176, 184), -- dusty teal
	lily = rgb(132, 172, 118),
	peach = rgb(240, 186, 156),
	pink = rgb(222, 164, 178),
	butter = rgb(240, 222, 150),
	cream = rgb(244, 236, 216),
	navy = rgb(62, 74, 112),
	periwinkle = rgb(176, 186, 226),
	plum = rgb(140, 104, 140),
	lavender = rgb(190, 172, 214),
	stemCream = rgb(232, 222, 204),
	gold = rgb(232, 198, 120),
	berry = rgb(226, 120, 160),
	fuzz = rgb(246, 232, 214),
	wind = rgb(220, 232, 244),
}

---------------------------------------------------------------------------
-- Part helpers
---------------------------------------------------------------------------

local MAX_SIZE = 2040 -- Roblox parts can be at most 2048 studs on any side

local root: Model -- the SoSPlanet model everything goes into
local rng = Random.new(20261209) -- fixed seed: the planet looks the same every time

type PartOptions = {
	material: Enum.Material?,
	collide: boolean?, -- default true
	transparency: number?,
	shadow: boolean?,
	name: string?,
}

local function make(shape: Enum.PartType?, size: Vector3, cf: CFrame, color: Color3, parent: Instance?, opts: PartOptions?): Part
	local o: PartOptions = opts or {}
	local p = Instance.new("Part")
	if shape then
		p.Shape = shape
	end
	p.Name = o.name or "Part"
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = o.material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	local collide = o.collide ~= false
	p.CanCollide = collide
	p.CanQuery = collide
	p.CanTouch = false
	p.CastShadow = if o.shadow == nil then true else o.shadow
	p.Transparency = o.transparency or 0
	p.Parent = parent or root
	return p
end

local function ball(pos: Vector3, diameter: number, color: Color3, parent: Instance?, opts: PartOptions?): Part
	return make(Enum.PartType.Ball, Vector3.one * math.min(diameter, MAX_SIZE), CFrame.new(pos), color, parent, opts)
end

-- An upright cylinder whose TOP is at `top`.
local function column(x: number, z: number, top: number, height: number, diameter: number, color: Color3, parent: Instance?, opts: PartOptions?): Part
	local cf = CFrame.new(x, top - height / 2, z) * CFrame.Angles(0, 0, math.rad(90))
	return make(Enum.PartType.Cylinder, Vector3.new(height, diameter, diameter), cf, color, parent, opts)
end

-- A cylinder lying on its side between two points (logs, branches).
local function log(a: Vector3, b: Vector3, diameter: number, color: Color3, parent: Instance?, opts: PartOptions?): Part
	local length = (b - a).Magnitude
	local cf = CFrame.lookAt((a + b) / 2, b) * CFrame.Angles(0, math.rad(90), 0)
	return make(Enum.PartType.Cylinder, Vector3.new(length, diameter, diameter), cf, color, parent, opts)
end

local function block(cf: CFrame, size: Vector3, color: Color3, parent: Instance?, opts: PartOptions?): Part
	return make(Enum.PartType.Block, size, cf, color, parent, opts)
end

-- A flat round disc of any size. Parts can't be wider than 2048 studs, so a big
-- disc is a middle part plus a ring of overlapping ones (a slightly blobby edge,
-- which suits the style).
local function disc(cx: number, cz: number, radius: number, top: number, thickness: number, color: Color3, parent: Instance?)
	local half = MAX_SIZE / 2
	if radius <= half then
		column(cx, cz, top, thickness, radius * 2, color, parent)
		return
	end
	column(cx, cz, top, thickness, MAX_SIZE, color, parent)
	local rr = math.min(half, radius * 0.45)
	local ringR = radius - rr
	local n = math.max(6, math.ceil(2 * math.pi * ringR / (rr * 0.8)))
	for i = 1, n do
		local a = (i / n) * 2 * math.pi
		column(cx + math.cos(a) * ringR, cz + math.sin(a) * ringR, top, thickness, rr * 2, color, parent)
	end
end

local function folder(name: string, parent: Instance?): Model
	local m = Instance.new("Model")
	m.Name = name
	m.Parent = parent or root
	return m
end

local function tag(inst: Instance, name: string)
	CollectionService:AddTag(inst, name)
end

local function light(parent: BasePart, color: Color3, range: number, brightness: number)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	l.Parent = parent
end

local function sparkles(parent: BasePart, color: Color3, rate: number)
	local p = Instance.new("ParticleEmitter")
	p.Color = ColorSequence.new(color)
	p.LightEmission = 0.6
	p.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
	p.Transparency = NumberSequence.new(0.2)
	p.Lifetime = NumberRange.new(1, 2)
	p.Rate = rate
	p.Speed = NumberRange.new(1, 3)
	p.SpreadAngle = Vector2.new(180, 180)
	p.Parent = parent
	return p
end

---------------------------------------------------------------------------
-- Geometry
---------------------------------------------------------------------------

local R = 1800 -- planet radius at PLANET_SCALE 1, set in build()
local HILL_HEIGHT = 34
local hill = { rim = 160, radius = 393, centerY = -359 }

-- Direction on the ground for an angle in degrees. 0 points from the Vault to the Landing Meadow (+Z).
local function dir(deg: number): Vector3
	local a = math.rad(deg)
	return Vector3.new(math.sin(a), 0, math.cos(a))
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

type Zone = { key: string, angle: number, dist: number, radius: number, top: number, color: Color3, center: Vector3 }

-- Each zone is a round patch of ground a little above the base ground, so the
-- colours never flicker against each other. The steps are too small to notice.
local ZONE_SPECS = {
	{ key = "meadow", angle = 0, dist = 0.66, radius = 0.32, top = 0.3, color = C.meadow },
	{ key = "pond", angle = 60, dist = 0.66, radius = 0.30, top = 0.45, color = C.pond },
	{ key = "woods", angle = 120, dist = 0.64, radius = 0.34, top = 0.6, color = C.woods },
	{ key = "cave", angle = 170, dist = 0.62, radius = 0.26, top = 0.75, color = C.cave },
	{ key = "cliffs", angle = 220, dist = 0.66, radius = 0.30, top = 0.9, color = C.cliffs },
	{ key = "marsh", angle = 285, dist = 0.64, radius = 0.32, top = 1.05, color = C.marsh },
}

local zones: { [string]: Zone } = {}
local zoneList: { Zone } = {}

local BASE_RADIUS_FRACTION = 0.62

-- Height of the ground at a point, or nil if the point is off the planet.
local function groundAt(pos: Vector3): number?
	local best: number? = nil
	local r = flat(pos).Magnitude
	if r <= R * BASE_RADIUS_FRACTION then
		best = 0
	end
	for _, z in zoneList do
		if (flat(pos) - z.center).Magnitude <= z.radius then
			if best == nil or z.top > best then
				best = z.top
			end
		end
	end
	if r < hill.rim then
		local h = hill.centerY + math.sqrt(math.max(0, hill.radius ^ 2 - r ^ 2))
		best = math.max(best or 0, h)
	end
	return best
end

-- A point on the ground at a zone's centre plus an offset (angle relative to the outward direction).
local function inZone(z: Zone, along: number, side: number): Vector3
	local out = dir(z.angle)
	local right = Vector3.new(out.Z, 0, -out.X)
	return z.center + out * along + right * side
end

local function onGround(p: Vector3, lift: number?): Vector3
	local g = groundAt(p) or 0
	return Vector3.new(p.X, g + (lift or 0), p.Z)
end

-- Places to keep clear of scattered trees and rocks.
local keepClear: { { pos: Vector3, radius: number } } = {}
local paths: { { a: Vector3, b: Vector3 } } = {}

local function clear(pos: Vector3, radius: number)
	table.insert(keepClear, { pos = flat(pos), radius = radius })
end

local function nearPath(p: Vector3, width: number): boolean
	for _, s in paths do
		local ab = s.b - s.a
		local t = math.clamp((p - s.a):Dot(ab) / ab:Dot(ab), 0, 1)
		if (s.a + ab * t - p).Magnitude < width then
			return true
		end
	end
	return false
end

local function isClear(p: Vector3, radius: number): boolean
	local fp = flat(p)
	if fp.Magnitude < hill.rim + 30 then
		return false
	end
	for _, k in keepClear do
		if (fp - k.pos).Magnitude < k.radius + radius then
			return false
		end
	end
	return not nearPath(fp, 9 + radius)
end

---------------------------------------------------------------------------
-- Small props
---------------------------------------------------------------------------

local function tree(pos: Vector3, s: number, parent: Instance, groundY: number?)
	local g = groundY or groundAt(pos) or 0
	local trunkH = 8 * s
	column(pos.X, pos.Z, g + trunkH, trunkH + 1, 2.6 * s, C.trunk, parent)
	local leaves = { C.leafA, C.leafB, C.leafC }
	local leafOpts = { collide = false }
	ball(Vector3.new(pos.X, g + trunkH + 3 * s, pos.Z), 9 * s, leaves[rng:NextInteger(1, 3)], parent, leafOpts)
	for _ = 1, rng:NextInteger(1, 2) do
		local off = Vector3.new(rng:NextNumber(-3, 3), rng:NextNumber(-1, 2), rng:NextNumber(-3, 3)) * s
		ball(Vector3.new(pos.X, g + trunkH + 3 * s, pos.Z) + off, rng:NextNumber(5.5, 7.5) * s, leaves[rng:NextInteger(1, 3)], parent, leafOpts)
	end
end

local function rock(pos: Vector3, s: number, parent: Instance, color: Color3?)
	local g = groundAt(pos) or 0
	local c = color or (if rng:NextNumber() < 0.5 then C.rock else C.rockDark)
	ball(Vector3.new(pos.X, g + 0.8 * s, pos.Z), 4 * s, c, parent)
	if rng:NextNumber() < 0.6 then
		ball(Vector3.new(pos.X + 2 * s, g + 0.3 * s, pos.Z + rng:NextNumber(-1.5, 1.5) * s), 2.6 * s, c, parent)
	end
end

local function bush(pos: Vector3, s: number, parent: Instance, groundY: number?)
	local g = groundY or groundAt(pos) or 0
	local leaves = { C.leafA, C.leafB, C.leafC }
	for i = 1, 3 do
		local off = Vector3.new(rng:NextNumber(-1.6, 1.6), 0, rng:NextNumber(-1.6, 1.6)) * s
		ball(Vector3.new(pos.X, g + 1 * s, pos.Z) + off, (3.2 - i * 0.3) * s, leaves[rng:NextInteger(1, 3)], parent)
	end
end

local function flower(pos: Vector3, parent: Instance)
	local g = groundAt(pos) or 0
	local h = rng:NextNumber(1.2, 2.2)
	local petals = { C.peach, C.pink, C.butter, C.cream }
	column(pos.X, pos.Z, g + h, h, 0.25, C.leafC, parent, { collide = false, shadow = false })
	ball(Vector3.new(pos.X, g + h + 0.3, pos.Z), rng:NextNumber(0.9, 1.4), petals[rng:NextInteger(1, #petals)], parent, { collide = false, shadow = false })
end

local function mushroom(pos: Vector3, stemH: number, capD: number, parent: Instance, capColor: Color3?): number
	local g = groundAt(pos) or 0
	column(pos.X, pos.Z, g + stemH, stemH + 1, math.max(1.2, capD * 0.28), C.stemCream, parent)
	local top = g + stemH + 1.6
	column(pos.X, pos.Z, top, 2.2, capD, capColor or (if rng:NextNumber() < 0.5 then C.plum else C.lavender), parent)
	-- Soft spots on the cap rim.
	if capD >= 6 then
		for i = 1, 5 do
			local a = i / 5 * 2 * math.pi + rng:NextNumber(0, 0.5)
			local p = Vector3.new(pos.X + math.cos(a) * capD * 0.38, top - 0.4, pos.Z + math.sin(a) * capD * 0.38)
			ball(p, capD * 0.12, C.cream, parent, { collide = false, shadow = false })
		end
	end
	return top
end

local function standingStone(pos: Vector3, parent: Instance)
	local g = groundAt(pos) or 0
	column(pos.X, pos.Z, g + 9, 10, 3.4, C.rock, parent)
	ball(Vector3.new(pos.X, g + 9, pos.Z), 3.4, C.rock, parent)
	local rune = ball(Vector3.new(pos.X, g + 10.6, pos.Z), 1.3, C.gold, parent, { material = Enum.Material.Neon, collide = false })
	light(rune, C.gold, 8, 0.6)
end

---------------------------------------------------------------------------
-- The island
---------------------------------------------------------------------------

local function buildGround()
	local ground = folder("Ground")
	disc(0, 0, R * BASE_RADIUS_FRACTION, 0, 24, C.grass, ground)
	for _, z in zoneList do
		disc(z.center.X, z.center.Z, z.radius, z.top, 24, z.color, ground)
		-- A short rock skirt under each zone, so the edges read as thick ground, not plates.
		disc(z.center.X, z.center.Z, z.radius * 0.8, -20, 40, C.dirt, ground)
	end

	-- Vault Hill: a big ball mostly buried in the ground, so only a gentle dome shows.
	ball(Vector3.new(0, hill.centerY, 0), hill.radius * 2, C.hill, ground)

	-- The underside: rock layers that narrow to a point, so the planet floats in the sky.
	-- Each layer is also wide enough to hide the buried part of the hill.
	local underside = folder("Underside")
	local depth = math.max(260, -(hill.centerY - hill.radius) + 20)
	local y = -20
	local i = 0
	while y > -depth do
		local bottom = y - 40
		local t = math.clamp(-bottom / depth, 0, 1)
		local coneR = R * BASE_RADIUS_FRACTION * 0.95 * (1 - t) ^ 0.9 + 15
		-- The hill ball's widest point inside this layer.
		local function hillR(atY: number): number
			local d = atY - hill.centerY
			return math.sqrt(math.max(0, hill.radius ^ 2 - d ^ 2))
		end
		local widest = math.max(hillR(y), hillR(bottom))
		if y > hill.centerY and bottom < hill.centerY then
			widest = hill.radius
		end
		local radius = math.max(coneR, widest + 8)
		i += 1
		disc(0, 0, radius, y, 40, if i % 2 == 0 then C.dirt else C.dirtDark, underside)
		y = bottom + 4
	end
	-- A few hanging rocks for a softer outline.
	for _ = 1, 14 do
		local a = rng:NextNumber(0, 2 * math.pi)
		local r = rng:NextNumber(0.2, 0.5) * R * BASE_RADIUS_FRACTION
		ball(Vector3.new(math.cos(a) * r, rng:NextNumber(-120, -40), math.sin(a) * r), rng:NextNumber(60, 140), C.dirtDark, underside, { collide = false })
	end
	root:SetAttribute("Bottom", -depth)
end

-- Stepping-stone paths from the hill to every zone, so players can find their way.
local function buildPaths()
	local m = folder("Paths")
	for _, z in zoneList do
		local out = dir(z.angle)
		local from = out * (hill.rim + 6)
		local to = z.center - out * z.radius * 0.35
		table.insert(paths, { a = flat(from), b = flat(to) })
		local length = (to - from).Magnitude
		local steps = math.floor(length / 11)
		for s = 0, steps do
			local p = from + (to - from) * (s / steps)
			local side = Vector3.new(out.Z, 0, -out.X) * rng:NextNumber(-1.2, 1.2)
			local at = p + side
			local g = groundAt(at) or 0
			column(at.X, at.Z, g + 0.25, 0.6, rng:NextNumber(5.5, 7.5), C.path, m, { shadow = false })
		end
	end
end

---------------------------------------------------------------------------
-- Zones
---------------------------------------------------------------------------

local capsuleSpots: { Vector3 } = table.create(10, Vector3.zero)
local spawnCFrame = CFrame.new()
local vaultCFrame = CFrame.new()

local function capsuleAt(index: number, pos: Vector3)
	capsuleSpots[index] = pos
	clear(pos, 8)
end

local function buildVaultHill()
	local m = folder("VaultHill")
	local top = hill.centerY + hill.radius
	local meadowDir = dir(0)
	vaultCFrame = CFrame.lookAt(Vector3.new(0, top, 0), Vector3.new(meadowDir.X, top, meadowDir.Z))
	-- A ring of ancient glowing stones around the Vault.
	for i = 1, 8 do
		local a = (i + 0.5) / 8 * 2 * math.pi
		standingStone(Vector3.new(math.cos(a) * 44, 0, math.sin(a) * 44), m)
	end
end

local function buildMeadow(z: Zone)
	local m = folder(PlanetInfo.ZONES.meadow)
	local toVault = -dir(z.angle)
	local spawnPos = onGround(z.center + toVault * z.radius * 0.25)
	spawnCFrame = CFrame.lookAt(spawnPos, spawnPos + toVault)
	clear(spawnPos, 30)

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "SoSSpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(10, 1, 10)
	spawn.CFrame = spawnCFrame - Vector3.new(0, 0.4, 0)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.CanQuery = false
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Enabled = true
	local decal = spawn:FindFirstChildOfClass("Decal")
	if decal then
		decal:Destroy()
	end
	spawn.Parent = m

	-- The parked spaceship behind the spawn point: cream and navy, round and stubby.
	local ship = folder("Spaceship", m)
	local shipPos = onGround(spawnPos - toVault * 34)
	local g = shipPos.Y
	for i = 0, 2 do
		local a = i / 3 * 2 * math.pi
		local foot = shipPos + Vector3.new(math.cos(a) * 9, 0, math.sin(a) * 9)
		log(foot + Vector3.new(0, 0.5, 0), shipPos + Vector3.new(math.cos(a) * 5, 9, math.sin(a) * 5), 1.6, C.navy, ship)
		ball(foot + Vector3.new(0, 0.6, 0), 3, C.navy, ship)
	end
	ball(Vector3.new(shipPos.X, g + 15, shipPos.Z), 22, C.cream, ship)
	column(shipPos.X, shipPos.Z, g + 14, 3, 27, C.navy, ship)
	local window = ball(shipPos + toVault * 6.5 + Vector3.new(0, 20, 0), 9, C.periwinkle, ship, { material = Enum.Material.Glass, transparency = 0.2 })
	light(window, C.periwinkle, 12, 1)
	log(Vector3.new(shipPos.X, g + 25, shipPos.Z), Vector3.new(shipPos.X, g + 31, shipPos.Z), 0.5, C.navy, ship)
	local tip = ball(Vector3.new(shipPos.X, g + 31.5, shipPos.Z), 1.6, C.peach, ship, { material = Enum.Material.Neon })
	light(tip, C.peach, 10, 1)
	clear(shipPos, 24)

	-- Capsule 1: lying in the flowers, in sight of the spawn.
	local right = Vector3.new(toVault.Z, 0, -toVault.X)
	capsuleAt(1, onGround(spawnPos + toVault * 30 + right * 10, 3))

	local flowers = folder("Flowers", m)
	for _ = 1, 220 do
		local p = inZone(z, rng:NextNumber(-1, 1) * z.radius * 0.85, rng:NextNumber(-1, 1) * z.radius * 0.85)
		if (flat(p) - z.center).Magnitude < z.radius * 0.9 and not nearPath(flat(p), 3) then
			flower(p, flowers)
		end
	end
	-- A thicker flower patch around capsule 1.
	for _ = 1, 30 do
		flower(capsuleSpots[1] + Vector3.new(rng:NextNumber(-7, 7), 0, rng:NextNumber(-7, 7)), flowers)
	end
end

local function buildPond(z: Zone)
	local m = folder(PlanetInfo.ZONES.pond)
	local out = dir(z.angle)
	local right = Vector3.new(out.Z, 0, -out.X)
	local pondR = 75
	local c = z.center
	clear(c, pondR + 6)

	local water = column(c.X, c.Z, z.top + 0.6, 1.4, pondR * 2, C.water, m, { collide = false, transparency = 0.25, shadow = false, name = "Water" })
	water:SetAttribute("Radius", pondR)
	water:SetAttribute("Top", z.top + 0.6)
	tag(water, "SoSWater")

	-- The tiny pond island, and capsule 2 on it.
	local islandPos = c + out * 10
	column(islandPos.X, islandPos.Z, z.top + 2.4, 4, 18, C.lily, m)
	capsuleAt(2, Vector3.new(islandPos.X, z.top + 2.4 + 3, islandPos.Z))

	-- Lily pads and stones from the near shore to the island. One gap is wider:
	-- that is where the dash is taught (Stage 2 adds the lesson).
	local stops = { -66, -57, -48, -39, -17, -8 }
	for i, s in stops do
		local p = c + out * s + right * (if i % 2 == 0 then 2.5 else -2.5)
		if i % 2 == 0 then
			column(p.X, p.Z, z.top + 1.8, 2.4, 7, C.rock, m)
		else
			column(p.X, p.Z, z.top + 1.8, 2.4, 7, C.lily, m)
			ball(p + Vector3.new(1.5, z.top + 1.9, 1), 1, C.pink, m, { collide = false, shadow = false })
		end
	end

	-- The waterfall on the far side, with capsule 7 hidden in a nook behind it.
	local falls = folder("Waterfall", m)
	local base = c + out * (pondR + 22)
	local g = z.top
	local face = -out -- the waterfall faces the pond
	for _, side in { -1, 1 } do
		for k = 0, 2 do
			ball(base + right * side * (17 + k * 6) + Vector3.new(0, g + 6 + k * 9, 0) - face * k * 2, 22 - k * 3, C.rock, falls)
		end
	end
	block(CFrame.lookAt(base - face * 9 + Vector3.new(0, g + 17, 0), base - face * 20 + Vector3.new(0, g + 17, 0)), Vector3.new(26, 34, 6), C.rockDark, falls)
	ball(base + Vector3.new(0, g + 36, 0) - face * 4, 30, C.rock, falls)
	local sheet = block(CFrame.lookAt(base + face * 2 + Vector3.new(0, g + 15, 0), base + face * 10 + Vector3.new(0, g + 15, 0)), Vector3.new(12, 30, 0.6), C.water, falls, {
		collide = false,
		transparency = 0.35,
		material = Enum.Material.Glass,
		shadow = false,
		name = "WaterfallSheet",
	})
	local mist = sparkles(sheet, C.cream, 18)
	mist.Speed = NumberRange.new(4, 8)
	mist.Acceleration = Vector3.new(0, -12, 0)
	capsuleAt(7, Vector3.new(base.X, g + 3, base.Z) - face * 3)
	clear(base, 34)

	-- A sparkle trail from the shore to the waterfall: the hint.
	for k = 1, 5 do
		local p = c + out * (pondR - 8 + k * 6) + right * (k % 2 * 3)
		local s = ball(onGround(p, 2), 0.4, C.gold, falls, { collide = false, transparency = 0.6, shadow = false, name = "Sparkle" })
		sparkles(s, C.gold, 3)
	end

	-- Reeds around the shore.
	for _ = 1, 60 do
		local a = rng:NextNumber(0, 2 * math.pi)
		local p = c + Vector3.new(math.cos(a), 0, math.sin(a)) * (pondR + rng:NextNumber(1, 6))
		if (flat(p) - flat(base)).Magnitude > 30 then
			local h = rng:NextNumber(2.5, 4.5)
			column(p.X, p.Z, z.top + h, h, 0.4, C.leafC, m, { collide = false, shadow = false })
		end
	end
end

local function buildWoods(z: Zone)
	local m = folder(PlanetInfo.ZONES.woods)
	local out = dir(z.angle)
	local right = Vector3.new(out.Z, 0, -out.X)

	-- The Great Tree: a landmark you can see from the Vault.
	local great = folder("GreatTree", m)
	local t = z.center
	local g = z.top
	local trunkTop = g + 100
	column(t.X, t.Z, trunkTop, 101, 26, C.trunk, great)
	for k = 0, 4 do
		local a = k / 5 * 2 * math.pi + 0.6
		ball(t + Vector3.new(math.cos(a) * 10, g + 2, math.sin(a) * 10), 12, C.trunk, great)
	end
	-- The crown floor and capsule 3 on top.
	column(t.X, t.Z, trunkTop + 1, 3, 28, C.leafC, great)
	capsuleAt(3, Vector3.new(t.X, trunkTop + 1 + 3, t.Z))
	-- Leaf clumps above and around the crown floor (walk-through, so they never block).
	local leafOpts = { collide = false }
	ball(Vector3.new(t.X, trunkTop + 45, t.Z), 70, C.leafA, great, leafOpts)
	for k = 0, 3 do
		local a = k / 4 * 2 * math.pi + 0.4
		ball(Vector3.new(t.X + math.cos(a) * 34, trunkTop + 30, t.Z + math.sin(a) * 34), 44, if k % 2 == 0 then C.leafB else C.leafA, great, leafOpts)
	end
	-- A spiral of branch platforms up the trunk, ending just outside the crown floor.
	local n = 22
	for k = 0, n - 1 do
		local a = k * math.rad(40)
		local y = g + 4 + k * 4.5
		local p = Vector3.new(t.X + math.cos(a) * 19, 0, t.Z + math.sin(a) * 19)
		column(p.X, p.Z, y, 1.6, 12, if k % 3 == 0 then C.leafB else C.trunk, great)
	end
	clear(t, 50)

	-- The Fuzzling camp: capsule 4, hugged by fluffy Fuzzlings (they trade it for a Glowberry in Stage 2).
	local camp = folder("FuzzlingCamp", m)
	local cp = onGround(t + right * 75 - out * 20)
	capsuleAt(4, cp + Vector3.new(0, 3, 0))
	for k = 0, 3 do
		local a = k / 4 * 2 * math.pi + 0.3
		local p = cp + Vector3.new(math.cos(a) * 3.6, 1.5, math.sin(a) * 3.6)
		ball(p, 3, C.fuzz, camp)
		ball(p + Vector3.new(0, 1.6, 0) + Vector3.new(math.cos(a), 0, math.sin(a)) * -0.6, 1, C.leafB, camp, { collide = false })
	end
	for k = 0, 2 do
		local a = k / 3 * 2 * math.pi
		local p = cp + Vector3.new(math.cos(a) * 10, 0.8, math.sin(a) * 10)
		local side = Vector3.new(-math.sin(a), 0, math.cos(a)) * 3.5
		log(p - side, p + side, 1.6, C.trunk, camp)
	end
	clear(cp, 18)

	-- Ordinary woodland trees.
	local trees = folder("Trees", m)
	for _ = 1, 110 do
		local p = inZone(z, rng:NextNumber(-1, 1) * z.radius, rng:NextNumber(-1, 1) * z.radius)
		if (flat(p) - z.center).Magnitude < z.radius * 0.92 and isClear(p, 5) then
			tree(p, rng:NextNumber(1.1, 1.8), trees)
		end
	end
end

local function buildCave(z: Zone)
	local m = folder(PlanetInfo.ZONES.cave)
	local out = dir(z.angle)
	local right = Vector3.new(out.Z, 0, -out.X)
	local g = z.top
	local length = 110
	local width = 16
	local height = 14
	local start = z.center - out * 40 -- the mouth faces the Vault
	local mid = start + out * (length / 2)
	local look = CFrame.lookAt(Vector3.new(mid.X, 0, mid.Z), Vector3.new(mid.X, 0, mid.Z) + out)

	-- Walls, roof and end wall.
	for _, side in { -1, 1 } do
		block(look * CFrame.new(side * (width / 2 + 4), g + height / 2, 0), Vector3.new(8, height + 2, length), C.rockDark, m)
		for k = 0, 6 do
			local p = start + out * (k * length / 6) + right * side * (width / 2 + 11)
			ball(Vector3.new(p.X, g + 8, p.Z), 20, C.rock, m)
		end
	end
	block(look * CFrame.new(0, g + height + 3, 0), Vector3.new(width + 22, 6, length + 4), C.rockDark, m)
	for k = 0, 6 do
		local p = start + out * (k * length / 6)
		ball(Vector3.new(p.X, g + height + 18, p.Z), 28, C.rock, m)
	end
	block(look * CFrame.new(0, g + height / 2, -length / 2 - 3), Vector3.new(width + 16, height + 4, 6), C.rockDark, m)

	-- Lanterns: soft warm light in the dark.
	for k = 1, 4 do
		local p = start + out * (k * length / 5) + right * (width / 2 - 0.8)
		local lamp = ball(Vector3.new(p.X, g + 9, p.Z), 1.2, C.butter, m, { material = Enum.Material.Neon, collide = false })
		light(lamp, C.butter, 16, 0.8)
	end

	-- The glowing pool at the end, and capsule 5 above it.
	local poolPos = start + out * (length - 10)
	local pool = column(poolPos.X, poolPos.Z, g + 0.3, 0.6, 10, C.water, m, { material = Enum.Material.Neon, shadow = false })
	light(pool, C.water, 18, 1.2)
	capsuleAt(5, Vector3.new(poolPos.X, g + 3, poolPos.Z))
	clear(mid, length / 2 + 20)
end

local function buildCliffs(z: Zone): Vector3
	local m = folder(PlanetInfo.ZONES.cliffs)
	local out = dir(z.angle)
	local right = Vector3.new(out.Z, 0, -out.X)
	local g = z.top
	local c = z.center + out * 30
	local cliffR = 80
	local topY = g + 70

	-- The cliff mass and its grassy top.
	column(c.X, c.Z, topY, 72, cliffR * 2, C.rock, m)
	column(c.X, c.Z, topY + 0.4, 1, cliffR * 2 - 4, C.cliffs, m)
	-- Rounded boulders on the back side (away from the ledge path).
	for k = 0, 7 do
		local a = math.rad(290 + k * 20) + math.atan2(out.Z, out.X)
		ball(Vector3.new(c.X + math.cos(a) * cliffR, g + 12 + (k % 3) * 18, c.Z + math.sin(a) * cliffR), 34, if k % 2 == 0 then C.rock else C.rockDark, m)
	end

	-- Ledges spiralling up the cliff face. Most hops are easy; one longer gap
	-- (about 17 studs) needs a jump-dash. Capsule 8 sits on a wide ledge above it.
	local startA = math.atan2(-out.Z, -out.X) - math.rad(40) -- start on the side facing the Vault
	local a = startA
	local y = g + 4
	local ledgeR = cliffR + 5
	local step = 0
	while y < topY - 1 do
		step += 1
		local wide = step == 11
		local p = Vector3.new(c.X + math.cos(a) * ledgeR, 0, c.Z + math.sin(a) * ledgeR)
		column(p.X, p.Z, y, 2, if wide then 18 else 11, C.cliffs, m)
		if wide then
			capsuleAt(8, Vector3.new(p.X, y + 3, p.Z))
		end
		if step == 9 then
			a += math.rad(19) -- the jump-dash gap: same height, much further
		else
			a += math.rad(8)
			y += 4.5
		end
	end
	clear(c, cliffR + 30)

	-- On top: a Glowberry bush (Stage 2 uses it for the Fuzzling trade) and the updraft to the Sky Islet.
	local bushPos = Vector3.new(c.X, topY, c.Z) - right * 30
	bush(bushPos, 1.6, m, topY)
	for k = 1, 5 do
		local b = ball(bushPos + Vector3.new(rng:NextNumber(-2.5, 2.5), rng:NextNumber(1.5, 3.5), rng:NextNumber(-2.5, 2.5)), 0.8, C.berry, m, { material = Enum.Material.Neon, collide = false })
		if k == 1 then
			light(b, C.berry, 8, 0.6)
		end
	end
	return Vector3.new(c.X, topY, c.Z)
end

local function buildIslet(cliffTop: Vector3, z: Zone)
	local m = folder(PlanetInfo.ZONES.islet)
	local out = dir(z.angle)
	local updraftPos = cliffTop + out * 46
	local isletPos = updraftPos + out * 34
	local isletTop = cliffTop.Y + 110

	-- The updraft: a soft column of wind that lifts you up.
	local columnTop = isletTop + 16
	local wind = column(updraftPos.X, updraftPos.Z, columnTop, columnTop - cliffTop.Y, 18, C.wind, m, {
		collide = false,
		transparency = 0.85,
		shadow = false,
		name = "Updraft",
	})
	wind.CanQuery = false
	wind:SetAttribute("Radius", 9)
	wind:SetAttribute("Bottom", cliffTop.Y - 1)
	wind:SetAttribute("Top", columnTop)
	tag(wind, "SoSUpdraft")
	local puffs = sparkles(wind, C.cream, 25)
	puffs.EmissionDirection = Enum.NormalId.Right -- the cylinder's axis points up
	puffs.Speed = NumberRange.new(20, 30)
	puffs.Lifetime = NumberRange.new(2, 4)
	column(updraftPos.X, updraftPos.Z, cliffTop.Y + 1, 1, 20, C.periwinkle, m, { name = "UpdraftVent" })

	-- The islet: a floating rock with a soft grassy top, narrowing underneath.
	column(isletPos.X, isletPos.Z, isletTop, 4, 40, C.grass, m)
	column(isletPos.X, isletPos.Z, isletTop - 3.5, 10, 36, C.dirt, m)
	column(isletPos.X, isletPos.Z, isletTop - 13, 12, 24, C.dirtDark, m)
	ball(Vector3.new(isletPos.X, isletTop - 22, isletPos.Z), 14, C.dirtDark, m)
	tree(Vector3.new(isletPos.X + 10, 0, isletPos.Z - 6), 1, m, isletTop)
	capsuleAt(10, Vector3.new(isletPos.X, isletTop + 3, isletPos.Z))
end

local function buildMarsh(z: Zone)
	local m = folder(PlanetInfo.ZONES.marsh)
	local out = dir(z.angle)
	local right = Vector3.new(out.Z, 0, -out.X)

	-- A staircase of giant mushrooms up to a high ledge, and capsule 6 on top.
	local stairs = folder("MushroomStairs", m)
	local base = z.center - out * 50 + right * 30
	local p = base
	local top = 0
	for k = 0, 7 do
		-- About 13 studs apart and 5 studs higher each time: an easy hop.
		p = base + out * (k * 13) + right * (math.sin(k * 0.9) * 5)
		top = mushroom(p, 4 + k * 5, 12, stairs, if k % 2 == 0 then C.plum else C.lavender)
	end
	local ledge = p + out * 15
	local g = groundAt(ledge) or 0
	column(ledge.X, ledge.Z, top + 4, top + 4 - g + 1, 20, C.rock, stairs)
	column(ledge.X, ledge.Z, top + 4.3, 1, 18, C.marsh, stairs)
	capsuleAt(6, Vector3.new(ledge.X, top + 4.3 + 3, ledge.Z))
	clear(base, 55)

	-- Capsule 9 behind a big mushroom near the edge (the Peeper hides it in Stage 2).
	local hide = z.center + out * z.radius * 0.6 - right * 40
	mushroom(hide, 26, 34, m, C.plum)
	capsuleAt(9, onGround(hide + out * 22, 3))
	clear(hide, 30)

	-- Giant mushrooms as landmarks, and small ones everywhere.
	for _ = 1, 5 do
		local q = inZone(z, rng:NextNumber(-0.5, 0.6) * z.radius, rng:NextNumber(-0.7, 0.7) * z.radius)
		if isClear(q, 18) then
			mushroom(q, rng:NextNumber(20, 40), rng:NextNumber(20, 32), m)
			clear(q, 18)
		end
	end
	for _ = 1, 90 do
		local q = inZone(z, rng:NextNumber(-1, 1) * z.radius, rng:NextNumber(-1, 1) * z.radius)
		if (flat(q) - z.center).Magnitude < z.radius * 0.9 and isClear(q, 2) then
			mushroom(q, rng:NextNumber(1, 3), rng:NextNumber(2.5, 5), m)
		end
	end
end

-- Trees, rocks and bushes on the open ground between zones.
local function scatter()
	local m = folder("Scenery")
	local baseR = R * BASE_RADIUS_FRACTION * 0.9
	local count = math.floor(420 * (R / 1800) ^ 2)
	for _ = 1, count do
		local a = rng:NextNumber(0, 2 * math.pi)
		local r = math.sqrt(rng:NextNumber(0.03, 1)) * baseR
		local p = Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		local roll = rng:NextNumber()
		if roll < 0.45 then
			if isClear(p, 5) then
				tree(p, rng:NextNumber(1, 1.6), m)
			end
		elseif roll < 0.75 then
			if isClear(p, 3) then
				rock(p, rng:NextNumber(1, 2.5), m)
			end
		elseif isClear(p, 3) then
			bush(p, rng:NextNumber(1, 1.6), m)
		end
	end
	-- Rocks on the cliffs zone and the cave zone.
	for _, key in { "cliffs", "cave" } do
		local z = zones[key]
		for _ = 1, 40 do
			local p = inZone(z, rng:NextNumber(-1, 1) * z.radius, rng:NextNumber(-1, 1) * z.radius)
			if (flat(p) - z.center).Magnitude < z.radius * 0.9 and isClear(p, 4) then
				rock(p, rng:NextNumber(1.2, 3), m)
			end
		end
	end
end

---------------------------------------------------------------------------
-- Light and colour
---------------------------------------------------------------------------

local colorCorrection: ColorCorrectionEffect? = nil

local function applyLighting()
	Lighting.ClockTime = 14.5
	Lighting.Brightness = 2.2
	Lighting.Ambient = rgb(110, 108, 120)
	Lighting.OutdoorAmbient = rgb(150, 148, 160)
	Lighting.EnvironmentDiffuseScale = 0.4
	Lighting.EnvironmentSpecularScale = 0.1
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.6

	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
	atmosphere.Density = 0.24
	atmosphere.Offset = 0.15
	atmosphere.Color = rgb(206, 210, 236) -- pale periwinkle
	atmosphere.Decay = rgb(170, 176, 210)
	atmosphere.Glare = 0
	atmosphere.Haze = 1
	atmosphere.Parent = Lighting

	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "SoSPlanetColour"
	cc.Parent = Lighting
	colorCorrection = cc
	Planet.setHealth(0)
end

--- The planet looks greyer while capsules are missing, and heals as each one comes home.
function Planet.setHealth(capsulesHome: number)
	local cc = colorCorrection
	if not cc then
		return
	end
	local t = math.clamp(capsulesHome / PlanetInfo.CAPSULES_TOTAL, 0, 1)
	local TweenService = game:GetService("TweenService")
	TweenService:Create(cc, TweenInfo.new(1.5), {
		Saturation = -0.4 + 0.4 * t,
		Brightness = -0.05 + 0.05 * t,
		Contrast = -0.05 + 0.05 * t,
	}):Play()
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------

local built: Layout? = nil

function Planet.build(): Layout
	if built then
		return built
	end

	local scale = math.clamp(tonumber((Config :: any).PLANET_SCALE) or 1, 0.3, 1.5)
	R = 1800 * scale
	-- The hill keeps its height; its width follows the planet.
	hill.rim = math.max(90, 160 * scale)
	hill.radius = (hill.rim ^ 2 + HILL_HEIGHT ^ 2) / (2 * HILL_HEIGHT)
	hill.centerY = HILL_HEIGHT - hill.radius

	workspace.Gravity = Tuning.GRAVITY

	-- Anything from the Studio template that would get in the way.
	if (Config :: any).REMOVE_BASEPLATE ~= false then
		local baseplate = workspace:FindFirstChild("Baseplate")
		if baseplate then
			baseplate:Destroy()
		end
	end
	for _, d in workspace:GetDescendants() do
		if d:IsA("SpawnLocation") then
			d.Enabled = false
		end
	end

	local m = Instance.new("Model")
	m.Name = "SoSPlanet"
	-- Send the whole planet to the player at once, so far-away landmarks are always visible.
	m.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	root = m

	for _, spec in ZONE_SPECS do
		local z: Zone = {
			key = spec.key,
			angle = spec.angle,
			dist = spec.dist,
			radius = spec.radius * R,
			top = spec.top,
			color = spec.color,
			center = dir(spec.angle) * spec.dist * R,
		}
		zones[z.key] = z
		table.insert(zoneList, z)
	end

	buildGround()
	buildVaultHill()
	buildPaths()
	buildMeadow(zones.meadow)
	buildPond(zones.pond)
	buildWoods(zones.woods)
	buildCave(zones.cave)
	local cliffTop = buildCliffs(zones.cliffs)
	buildIslet(cliffTop, zones.cliffs)
	buildMarsh(zones.marsh)
	scatter()
	applyLighting()

	m:SetAttribute("GroundY", 0)
	m:SetAttribute("ResetY", -Tuning.RESET_DEPTH)
	m.Parent = workspace

	built = {
		spawn = spawnCFrame,
		vault = vaultCFrame,
		capsules = capsuleSpots,
		groundY = 0,
	}
	return built :: Layout
end

return Planet

--!strict
--[[
	Planet (ModuleScript, ServerScriptService > SoSServer > Planet)

	Builds the tiny planet in the Workspace when the game starts: a round floating
	island with eight zones, a winding road that links every zone, roads from the
	Vault to each zone, signposts and lanterns, rolling hills, and plenty of soft,
	stubby scenery (trees, flowers, bushes, boulders, mushrooms, crystals). It also
	builds the 10 capsule spots and their challenges.

	Everything is made from Roblox parts in code: balls, cylinders and a few
	blocks, in bright pastel colours. Nothing needs placing by hand. Polished
	custom models can replace any piece later.

	Size: Config.PLANET_SCALE. At 1 the planet matches the design doc (about
	3 minutes to run straight across). Every zone, road and capsule moves with it.

	Layout (seen from above, the Landing Meadow is at the bottom):

	                    Breezy Cliffs   Echo Cave
	                 (Sky Islet above)
	           Shroom Marsh                  Whisper Woods
	                          Vault Hill
	                                       Glowpond
	                      Landing Meadow

	Tags the player's device reads (Movement):
	  SoSWater    water and goo: touching it puts you back where you last stood
	  SoSUpdraft  wind columns that lift you
	  SoSBouncy   mushroom caps that launch you

	Planet.build() is safe to call more than once: it builds the first time and
	returns the same layout after that.
]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local TweenService = game:GetService("TweenService")

local Config = require(script.Parent.Config)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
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
-- Palette: soft pastels, colourful but never neon (design doc, "Colour")
---------------------------------------------------------------------------

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

local C = {
	grass = rgb(150, 204, 118),
	grassB = rgb(166, 214, 124),
	meadow = rgb(172, 218, 126),
	woods = rgb(106, 172, 104),
	pond = rgb(138, 204, 158),
	cave = rgb(140, 160, 150),
	cliffs = rgb(204, 190, 158),
	marsh = rgb(178, 152, 210),
	hill = rgb(140, 198, 116),
	dirt = rgb(176, 136, 104),
	dirtDark = rgb(146, 112, 92),
	road = rgb(232, 210, 164),
	rock = rgb(190, 180, 168),
	rockDark = rgb(156, 148, 142),
	trunk = rgb(160, 116, 86),
	leafA = rgb(116, 186, 100),
	leafB = rgb(148, 208, 112),
	leafC = rgb(92, 164, 96),
	blossom = rgb(246, 176, 196),
	peachLeaf = rgb(250, 196, 150),
	water = rgb(108, 196, 214),
	lily = rgb(124, 190, 110),
	peach = rgb(250, 178, 140),
	pink = rgb(240, 150, 178),
	butter = rgb(250, 226, 130),
	lilac = rgb(196, 168, 240),
	sky = rgb(150, 196, 246),
	cream = rgb(250, 242, 222),
	navy = rgb(66, 82, 134),
	periwinkle = rgb(176, 190, 244),
	plum = rgb(156, 98, 160),
	lavender = rgb(200, 170, 230),
	rose = rgb(232, 128, 160),
	stemCream = rgb(240, 228, 206),
	gold = rgb(246, 204, 110),
	berry = rgb(238, 100, 150),
	fuzz = rgb(252, 238, 220),
	wind = rgb(226, 238, 252),
	wood = rgb(186, 140, 100),
	woodDark = rgb(150, 108, 80),
	goo = rgb(150, 100, 190),
	crystal = rgb(170, 220, 240),
	crystalB = rgb(220, 180, 250),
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

local NOCOLLIDE: PartOptions = { collide = false }
local DECOR: PartOptions = { collide = false, shadow = false }

local function ball(pos: Vector3, diameter: number, color: Color3, parent: Instance?, opts: PartOptions?): Part
	return make(Enum.PartType.Ball, Vector3.one * math.min(diameter, MAX_SIZE), CFrame.new(pos), color, parent, opts)
end

-- An upright cylinder whose TOP is at `top`.
local function column(x: number, z: number, top: number, height: number, diameter: number, color: Color3, parent: Instance?, opts: PartOptions?): Part
	local cf = CFrame.new(x, top - height / 2, z) * CFrame.Angles(0, 0, math.rad(90))
	return make(Enum.PartType.Cylinder, Vector3.new(height, diameter, diameter), cf, color, parent, opts)
end

-- A cylinder lying between two points (logs, branches, rails, grass blades).
local function log(a: Vector3, b: Vector3, diameter: number, color: Color3, parent: Instance?, opts: PartOptions?): Part
	local length = (b - a).Magnitude
	local cf = CFrame.lookAt((a + b) / 2, b) * CFrame.Angles(0, math.rad(90), 0)
	return make(Enum.PartType.Cylinder, Vector3.new(length, diameter, diameter), cf, color, parent, opts)
end

local function block(cf: CFrame, size: Vector3, color: Color3, parent: Instance?, opts: PartOptions?): Part
	return make(Enum.PartType.Block, size, cf, color, parent, opts)
end

-- A flat round disc of any size (big ones are a middle part plus a ring of overlapping ones).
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

local function sparkles(parent: BasePart, color: Color3, rate: number): ParticleEmitter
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

local function pick<T>(list: { T }): T
	return list[rng:NextInteger(1, #list)]
end

---------------------------------------------------------------------------
-- Geometry
---------------------------------------------------------------------------

local R = 1800 -- planet radius at PLANET_SCALE 1, set in build()
local HILL_HEIGHT = 34
local hill = { rim = 160, radius = 393, centerY = -359 }
local undersideDepth = 260

-- Direction on the ground for an angle in degrees. 0 points from the Vault to the Landing Meadow (+Z).
local function dir(deg: number): Vector3
	local a = math.rad(deg)
	return Vector3.new(math.sin(a), 0, math.cos(a))
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function rightOf(out: Vector3): Vector3
	return Vector3.new(out.Z, 0, -out.X)
end

type Zone = { key: string, angle: number, radius: number, top: number, color: Color3, center: Vector3, waypoint: Vector3 }

-- Each zone is a round patch of ground a tiny step above the base, so the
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

-- How wide the rock underside is at a given depth (y below 0).
local function undersideRadius(y: number): number
	local t = math.clamp(-(y - 40) / undersideDepth, 0, 1)
	return R * BASE_RADIUS_FRACTION * 0.95 * (1 - t) ^ 0.9 + 15
end

-- Rolling hills: balls mostly buried in the ground.
type Bump = { x: number, z: number, radius: number, centerY: number, rim: number }
local bumps: { Bump } = {}

local function bumpHeight(b: Bump, p: Vector3): number?
	local d = (Vector3.new(p.X - b.x, 0, p.Z - b.z)).Magnitude
	if d >= b.rim then
		return nil
	end
	return b.centerY + math.sqrt(math.max(0, b.radius ^ 2 - d ^ 2))
end

-- Height of the ground at a point, or nil if the point is off the planet.
local function groundAt(pos: Vector3): number?
	local best: number? = nil
	local fp = flat(pos)
	local r = fp.Magnitude
	if r <= R * BASE_RADIUS_FRACTION then
		best = 0
	end
	for _, z in zoneList do
		if (fp - z.center).Magnitude <= z.radius then
			if best == nil or z.top > best then
				best = z.top
			end
		end
	end
	if best == nil then
		return nil
	end
	if r < hill.rim then
		best = math.max(best, hill.centerY + math.sqrt(math.max(0, hill.radius ^ 2 - r ^ 2)))
	end
	for _, b in bumps do
		local h = bumpHeight(b, pos)
		if h then
			best = math.max(best, h)
		end
	end
	return best
end

local function onGround(p: Vector3, lift: number?): Vector3
	local g = groundAt(p) or 0
	return Vector3.new(p.X, g + (lift or 0), p.Z)
end

-- Places to keep clear of scattered scenery.
local keepClear: { { pos: Vector3, radius: number } } = {}
type Segment = { a: Vector3, b: Vector3, width: number }
local roads: { Segment } = {}

local function clear(pos: Vector3, radius: number)
	table.insert(keepClear, { pos = flat(pos), radius = radius })
end

local function distToSegment(p: Vector3, a: Vector3, b: Vector3): number
	local ab = b - a
	local t = math.clamp((p - a):Dot(ab) / math.max(ab:Dot(ab), 1e-6), 0, 1)
	return (a + ab * t - p).Magnitude
end

local function nearRoad(p: Vector3, extra: number): boolean
	local fp = flat(p)
	for _, s in roads do
		if distToSegment(fp, s.a, s.b) < s.width / 2 + extra then
			return true
		end
	end
	return false
end

local function isClear(p: Vector3, radius: number): boolean
	local fp = flat(p)
	if fp.Magnitude < hill.rim + 24 then
		return false
	end
	for _, k in keepClear do
		if (fp - k.pos).Magnitude < k.radius + radius then
			return false
		end
	end
	return not nearRoad(fp, 3 + radius)
end

-- Which zone (biome) a point belongs to: the zone it is inside, or "grass".
local function biomeAt(p: Vector3): string
	local fp = flat(p)
	local best, bestD = "grass", 1.05
	for _, z in zoneList do
		local d = (fp - z.center).Magnitude / z.radius
		if d < bestD then
			best, bestD = z.key, d
		end
	end
	return best
end

---------------------------------------------------------------------------
-- Props: big, round and stubby (an R6 avatar is 5 studs tall)
---------------------------------------------------------------------------

local LEAVES = { C.leafA, C.leafB, C.leafC }

-- A round tree: a stubby trunk and a cloud of leaf balls. s = 1 is about 22 studs tall.
local function roundTree(pos: Vector3, s: number, parent: Instance, groundY: number?, leafColors: { Color3 }?)
	local g = groundY or groundAt(pos) or 0
	local trunkH = 11 * s
	local colors = leafColors or LEAVES
	column(pos.X, pos.Z, g + trunkH, trunkH + 1, 3.6 * s, C.trunk, parent)
	ball(Vector3.new(pos.X, g + 0.8 * s, pos.Z), 5.4 * s, C.trunk, parent) -- the root flare
	local top = Vector3.new(pos.X, g + trunkH + 4 * s, pos.Z)
	ball(top, 13 * s, pick(colors), parent, NOCOLLIDE)
	for _ = 1, rng:NextInteger(2, 3) do
		local off = Vector3.new(rng:NextNumber(-5, 5), rng:NextNumber(-2.5, 2.5), rng:NextNumber(-5, 5)) * s
		ball(top + off, rng:NextNumber(7.5, 10) * s, pick(colors), parent, NOCOLLIDE)
	end
end

-- A tiered tree: three stacked leafy discs that get smaller, and a ball on top.
local function tieredTree(pos: Vector3, s: number, parent: Instance)
	local g = groundAt(pos) or 0
	column(pos.X, pos.Z, g + 8 * s, 9 * s, 2.8 * s, C.trunk, parent)
	local colors = { C.leafC, C.leafA }
	local y = g + 7 * s
	for i = 0, 2 do
		local d = (15 - i * 4) * s
		column(pos.X, pos.Z, y + 3.4 * s, 3.4 * s, d, colors[i % 2 + 1], parent, NOCOLLIDE)
		y += 4.6 * s
	end
	ball(Vector3.new(pos.X, y + 0.5 * s, pos.Z), 3.6 * s, C.leafB, parent, NOCOLLIDE)
end

local function rock(pos: Vector3, s: number, parent: Instance, color: Color3?)
	local g = groundAt(pos) or 0
	local c = color or (if rng:NextNumber() < 0.5 then C.rock else C.rockDark)
	ball(Vector3.new(pos.X, g + 1.2 * s, pos.Z), 6 * s, c, parent)
	if rng:NextNumber() < 0.7 then
		ball(Vector3.new(pos.X + 3 * s, g + 0.4 * s, pos.Z + rng:NextNumber(-2, 2) * s), 3.8 * s, c, parent)
	end
	if rng:NextNumber() < 0.4 then
		ball(Vector3.new(pos.X - 2.6 * s, g + 0.2 * s, pos.Z + rng:NextNumber(-2, 2) * s), 2.6 * s, C.rockDark, parent)
	end
end

local function bush(pos: Vector3, s: number, parent: Instance, groundY: number?, colors: { Color3 }?)
	local g = groundY or groundAt(pos) or 0
	local cs = colors or LEAVES
	for i = 1, 3 do
		local off = Vector3.new(rng:NextNumber(-2.2, 2.2), 0, rng:NextNumber(-2.2, 2.2)) * s
		ball(Vector3.new(pos.X, g + 1.6 * s, pos.Z) + off, (5 - i * 0.5) * s, pick(cs), parent)
	end
	-- Little flowers or berries on some bushes.
	if rng:NextNumber() < 0.5 then
		local dot = pick({ C.pink, C.butter, C.cream, C.berry })
		for _ = 1, 4 do
			local off = Vector3.new(rng:NextNumber(-2.6, 2.6), rng:NextNumber(1.6, 3.6), rng:NextNumber(-2.6, 2.6)) * s
			ball(Vector3.new(pos.X, g, pos.Z) + off, 0.9 * s, dot, parent, DECOR)
		end
	end
end

local FLOWER_COLORS = { C.peach, C.pink, C.butter, C.cream, C.lilac, C.sky, C.rose }

local function flower(pos: Vector3, parent: Instance)
	local g = groundAt(pos) or 0
	local h = rng:NextNumber(2.2, 4)
	column(pos.X, pos.Z, g + h, h, 0.35, C.leafC, parent, DECOR)
	local head = Vector3.new(pos.X, g + h + 0.4, pos.Z)
	ball(head, rng:NextNumber(1.8, 2.6), pick(FLOWER_COLORS), parent, DECOR)
	ball(head + Vector3.new(0, 0.5, 0), 0.9, C.butter, parent, DECOR)
end

local function flowerPatch(center: Vector3, radius: number, count: number, parent: Instance)
	for _ = 1, count do
		local a = rng:NextNumber(0, 2 * math.pi)
		local r = math.sqrt(rng:NextNumber()) * radius
		local p = center + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		if groundAt(p) and not nearRoad(p, 1) then
			flower(p, parent)
		end
	end
end

-- Tall grass: a little clump of thin blades.
local function tuft(pos: Vector3, parent: Instance, color: Color3?)
	local g = groundAt(pos) or 0
	local c = color or C.leafC
	for i = 1, 3 do
		local h = rng:NextNumber(1.6, 3.2)
		local base = pos + Vector3.new(rng:NextNumber(-0.7, 0.7), 0, rng:NextNumber(-0.7, 0.7))
		local lean = Vector3.new(rng:NextNumber(0.3, 0.7) * (if rng:NextNumber() < 0.5 then -1 else 1), 0, rng:NextNumber(-0.6, 0.6))
		log(Vector3.new(base.X, g - 0.2, base.Z), Vector3.new(base.X + lean.X, g + h, base.Z + lean.Z), 0.4, if i == 2 then C.leafB else c, parent, DECOR)
	end
end

local function mushroom(pos: Vector3, stemH: number, capD: number, parent: Instance, capColor: Color3?, groundY: number?): (number, Part)
	local g = groundY or groundAt(pos) or 0
	column(pos.X, pos.Z, g + stemH, stemH + 1, math.max(1.4, capD * 0.3), C.stemCream, parent)
	local top = g + stemH + 2
	local cap = column(pos.X, pos.Z, top, 2.6, capD, capColor or pick({ C.plum, C.lavender, C.rose }), parent)
	-- A pale underside and soft spots on top.
	column(pos.X, pos.Z, top - 2.4, 0.8, capD * 0.82, C.stemCream, parent, DECOR)
	if capD >= 5 then
		for i = 1, 5 do
			local a = i / 5 * 2 * math.pi + rng:NextNumber(0, 0.5)
			local p = Vector3.new(pos.X + math.cos(a) * capD * 0.3, top - 0.1, pos.Z + math.sin(a) * capD * 0.3)
			ball(p, capD * 0.13, C.cream, parent, DECOR)
		end
	end
	return top, cap
end

local function crystal(pos: Vector3, s: number, parent: Instance)
	local g = groundAt(pos) or 0
	for i = 1, rng:NextInteger(2, 4) do
		local h = rng:NextNumber(4, 9) * s
		local tilt = CFrame.Angles(rng:NextNumber(-0.4, 0.4), rng:NextNumber(0, 6.28), rng:NextNumber(-0.4, 0.4))
		local cf = CFrame.new(pos.X + rng:NextNumber(-1.5, 1.5) * s, g + h * 0.35, pos.Z + rng:NextNumber(-1.5, 1.5) * s) * tilt
		local color = if i % 2 == 0 then C.crystal else C.crystalB
		local p = block(cf, Vector3.new(1.4 * s, h, 1.4 * s), color, parent, { material = Enum.Material.Neon, collide = false, shadow = false })
		if i == 1 then
			light(p, color, 12, 0.6)
		end
	end
end

local function standingStone(pos: Vector3, parent: Instance)
	local g = groundAt(pos) or 0
	column(pos.X, pos.Z, g + 9, 10, 3.6, C.rock, parent)
	ball(Vector3.new(pos.X, g + 9, pos.Z), 3.6, C.rock, parent)
	local rune = ball(Vector3.new(pos.X, g + 10.8, pos.Z), 1.4, C.gold, parent, { material = Enum.Material.Neon, collide = false })
	light(rune, C.gold, 10, 0.7)
end

local function lantern(pos: Vector3, parent: Instance)
	local g = groundAt(pos) or 0
	column(pos.X, pos.Z, g + 8, 8.4, 0.7, C.woodDark, parent)
	log(Vector3.new(pos.X, g + 8, pos.Z), Vector3.new(pos.X + 1.6, g + 8, pos.Z), 0.5, C.woodDark, parent)
	local lamp = ball(Vector3.new(pos.X + 1.6, g + 7, pos.Z), 1.6, C.butter, parent, { material = Enum.Material.Neon, collide = false, shadow = false })
	light(lamp, C.butter, 16, 0.7)
end

-- A signpost with the zone's name on both sides.
local function signpost(pos: Vector3, facing: Vector3, text: string, parent: Instance)
	local g = groundAt(pos) or 0
	column(pos.X, pos.Z, g + 9, 9.4, 0.9, C.woodDark, parent)
	local at = Vector3.new(pos.X, g + 7.6, pos.Z)
	local board = block(CFrame.lookAt(at, at + flat(facing)), Vector3.new(9, 2.6, 0.5), C.wood, parent)
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local sg = Instance.new("SurfaceGui")
		sg.Face = face
		sg.CanvasSize = Vector2.new(360, 104)
		sg.LightInfluence = 0.3
		sg.Parent = board
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.TextColor3 = C.cream
		label.TextStrokeTransparency = 0.6
		label.Text = text
		label.Parent = sg
	end
end

local function fence(a: Vector3, b: Vector3, parent: Instance)
	local length = (b - a).Magnitude
	local posts = math.max(1, math.floor(length / 6))
	for i = 0, posts do
		local p = a + (b - a) * (i / posts)
		local g = groundAt(p) or 0
		column(p.X, p.Z, g + 3.6, 3.8, 0.9, C.cream, parent)
		ball(Vector3.new(p.X, g + 3.7, p.Z), 1, C.cream, parent, DECOR)
	end
	local ga, gb = groundAt(a) or 0, groundAt(b) or 0
	for _, y in { 1.6, 2.9 } do
		log(Vector3.new(a.X, ga + y, a.Z), Vector3.new(b.X, gb + y, b.Z), 0.45, C.cream, parent)
	end
end

---------------------------------------------------------------------------
-- The island
---------------------------------------------------------------------------

local function buildGround()
	local ground = folder("Ground")
	disc(0, 0, R * BASE_RADIUS_FRACTION, 0, 24, C.grass, ground)
	for _, z in zoneList do
		disc(z.center.X, z.center.Z, z.radius, z.top, 24, z.color, ground)
		-- A rock skirt under each zone, so the edges read as thick ground, not plates.
		disc(z.center.X, z.center.Z, z.radius * 0.8, -20, 40, C.dirt, ground)
	end

	-- Vault Hill: a big ball mostly buried in the ground, so only a gentle dome shows.
	ball(Vector3.new(0, hill.centerY, 0), hill.radius * 2, C.hill, ground)

	-- The underside: rock layers that narrow to a point, so the planet floats in the sky.
	-- Each layer is also wide enough to hide the buried part of the hill.
	local underside = folder("Underside")
	local function hillR(atY: number): number
		local d = atY - hill.centerY
		return math.sqrt(math.max(0, hill.radius ^ 2 - d ^ 2))
	end
	local y = -20
	local i = 0
	while y > -undersideDepth do
		local bottom = y - 40
		local widest = math.max(hillR(y), hillR(bottom))
		if y > hill.centerY and bottom < hill.centerY then
			widest = hill.radius
		end
		local radius = math.max(undersideRadius(y), widest + 8)
		i += 1
		disc(0, 0, radius, y, 40, if i % 2 == 0 then C.dirt else C.dirtDark, underside)
		y = bottom + 4
	end
	for _ = 1, 14 do
		local a = rng:NextNumber(0, 2 * math.pi)
		local r = rng:NextNumber(0.2, 0.5) * R * BASE_RADIUS_FRACTION
		ball(Vector3.new(math.cos(a) * r, rng:NextNumber(-120, -40), math.sin(a) * r), rng:NextNumber(60, 140), C.dirtDark, underside, NOCOLLIDE)
	end
	root:SetAttribute("Bottom", -undersideDepth)
end

---------------------------------------------------------------------------
-- Roads: a ring through every zone, and a road from the Vault to each zone
---------------------------------------------------------------------------

local function roadPiece(a: Vector3, b: Vector3, width: number, parent: Instance)
	local ga = groundAt(a) or 0
	local gb = groundAt(b) or 0
	local top = math.max(ga, gb) + 0.3
	local pa, pb = Vector3.new(a.X, top - 0.7, a.Z), Vector3.new(b.X, top - 0.7, b.Z)
	local length = (pb - pa).Magnitude
	if length < 0.5 then
		return
	end
	block(CFrame.lookAt((pa + pb) / 2, pb), Vector3.new(width, 1.4, length), C.road, parent, { shadow = false })
	column(b.X, b.Z, top, 1.4, width, C.road, parent, { shadow = false })
	table.insert(roads, { a = flat(a), b = flat(b), width = width })
end

-- A smooth curve through points (Catmull-Rom), sampled every `spacing` studs.
local function smoothPath(points: { Vector3 }, closed: boolean, spacing: number): { Vector3 }
	local out = {}
	local n = #points
	local last = if closed then n else n - 1
	for i = 1, last do
		local p0, p1, p2, p3
		if closed then
			p0 = points[(i - 2) % n + 1]
			p1 = points[i]
			p2 = points[i % n + 1]
			p3 = points[(i + 1) % n + 1]
		else
			p0 = points[math.max(i - 1, 1)]
			p1 = points[i]
			p2 = points[math.min(i + 1, n)]
			p3 = points[math.min(i + 2, n)]
		end
		local steps = math.max(2, math.ceil((p2 - p1).Magnitude / spacing))
		for s = 0, steps - 1 do
			local t = s / steps
			local t2, t3 = t * t, t * t * t
			local p = (p1 * 2 + (p2 - p0) * t + (p0 * 2 - p1 * 5 + p2 * 4 - p3) * t2 + (p1 * 3 - p0 - p2 * 3 + p3) * t3) * 0.5
			table.insert(out, p)
		end
	end
	table.insert(out, if closed then out[1] else points[n])
	return out
end

local function buildRoads()
	local m = folder("Roads")
	local lamps = folder("Lanterns", m)
	local signs = folder("Signposts", m)

	-- The ring road: through a point just inside each zone, with gentle wiggles between.
	local ring = {}
	for i, z in zoneList do
		table.insert(ring, z.waypoint)
		local nextZ = zoneList[i % #zoneList + 1]
		local nextAngle = if nextZ.angle < z.angle then nextZ.angle + 360 else nextZ.angle
		local midA = math.rad((z.angle + nextAngle) / 2)
		local midR = R * (0.5 + rng:NextNumber(-0.02, 0.03))
		table.insert(ring, Vector3.new(math.sin(midA) * midR, 0, math.cos(midA) * midR))
	end
	local ringPts = smoothPath(ring, true, 26)
	for i = 1, #ringPts - 1 do
		roadPiece(ringPts[i], ringPts[i + 1], 14, m)
	end

	-- Spokes: from the foot of Vault Hill to each zone, with a slight curve.
	for _, z in zoneList do
		local out = dir(z.angle)
		local side = rightOf(out)
		local from = out * (hill.rim - 4)
		local to = z.waypoint
		local mid = (from + to) / 2 + side * rng:NextNumber(-40, 40)
		local pts = smoothPath({ from, mid, to }, false, 24)
		for i = 1, #pts - 1 do
			roadPiece(pts[i], pts[i + 1], 11, m)
		end
		-- A signpost where the spoke meets the ring, and one at the foot of the hill.
		signpost(to + side * 12 - out * 10, out, PlanetInfo.ZONES[z.key], signs)
		signpost(from + side * 10 + out * 6, out, PlanetInfo.ZONES[z.key], signs)
	end

	-- Lanterns along the roads, alternating sides.
	local n = 0
	for i, s in roads do
		if i % 4 == 0 then
			n += 1
			local d = s.b - s.a
			if d.Magnitude > 1 then
				local side = rightOf(d.Unit) * (s.width / 2 + 2.5) * (if n % 2 == 0 then 1 else -1)
				local p = s.a + side
				if (flat(p)).Magnitude > hill.rim + 10 then
					lantern(p, lamps)
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- Zones and challenges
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
	-- Flower beds, round hedges and blossom trees on the hill.
	for i = 1, 12 do
		local a = i / 12 * 2 * math.pi + 0.13
		local p = Vector3.new(math.cos(a) * 80, 0, math.sin(a) * 80)
		if not nearRoad(p, 4) then
			bush(p, 1.3, m)
			flowerPatch(p + Vector3.new(math.cos(a) * 12, 0, math.sin(a) * 12), 7, 10, m)
		end
	end
	for i = 1, 6 do
		local a = i / 6 * 2 * math.pi + 0.5
		local p = Vector3.new(math.cos(a) * 128, 0, math.sin(a) * 128)
		if not nearRoad(p, 8) then
			roundTree(p, 1.1, m, nil, { C.blossom, C.peachLeaf, C.leafB })
		end
	end
end

local function buildMeadow(z: Zone)
	local m = folder(PlanetInfo.ZONES.meadow)
	local toVault = -dir(z.angle)
	local right = rightOf(-toVault)
	local spawnPos = onGround(z.waypoint + toVault * 6)
	spawnCFrame = CFrame.lookAt(spawnPos, spawnPos + toVault)
	clear(spawnPos, 22)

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
	spawn.Parent = m

	-- The parked spaceship beside the road: cream and navy, round and stubby.
	local ship = folder("Spaceship", m)
	local shipPos = onGround(spawnPos - toVault * 46 + right * 30)
	local g = shipPos.Y
	for i = 0, 2 do
		local a = i / 3 * 2 * math.pi
		local foot = shipPos + Vector3.new(math.cos(a) * 11, 0, math.sin(a) * 11)
		log(foot + Vector3.new(0, 0.5, 0), shipPos + Vector3.new(math.cos(a) * 6, 11, math.sin(a) * 6), 2, C.navy, ship)
		ball(foot + Vector3.new(0, 0.8, 0), 3.6, C.navy, ship)
	end
	ball(Vector3.new(shipPos.X, g + 18, shipPos.Z), 27, C.cream, ship)
	column(shipPos.X, shipPos.Z, g + 17, 3.6, 33, C.navy, ship)
	for i = 0, 5 do
		local a = i / 6 * 2 * math.pi
		local p = Vector3.new(shipPos.X + math.cos(a) * 16.3, g + 15.8, shipPos.Z + math.sin(a) * 16.3)
		local bulb = ball(p, 1.4, C.butter, ship, { material = Enum.Material.Neon, collide = false })
		if i == 0 then
			light(bulb, C.butter, 14, 0.8)
		end
	end
	local window = ball(shipPos + toVault * 7.5 + Vector3.new(0, 24, 0), 11, C.periwinkle, ship, { material = Enum.Material.Glass, transparency = 0.15 })
	light(window, C.periwinkle, 14, 1)
	log(Vector3.new(shipPos.X, g + 31, shipPos.Z), Vector3.new(shipPos.X, g + 38, shipPos.Z), 0.6, C.navy, ship)
	local tip = ball(Vector3.new(shipPos.X, g + 38.6, shipPos.Z), 2, C.peach, ship, { material = Enum.Material.Neon })
	light(tip, C.peach, 12, 1)
	-- A little ramp to the hatch.
	block(CFrame.lookAt(shipPos + toVault * 15 + Vector3.new(0, 2.2, 0), shipPos + Vector3.new(0, 7, 0)), Vector3.new(6, 0.8, 14), C.navy, ship)
	clear(shipPos, 30)

	-- Capsule 1: lying in the flowers, in sight of the spawn.
	capsuleAt(1, onGround(spawnPos + toVault * 30 + right * 14, 3))

	local flowers = folder("Flowers", m)
	flowerPatch(capsuleSpots[1], 9, 40, flowers)
	-- Big flower fields, some with white picket fences.
	for k = 1, 12 do
		local a = rng:NextNumber(0, 2 * math.pi)
		local r = rng:NextNumber(0.2, 0.85) * z.radius
		local c = z.center + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		if isClear(c, 22) then
			flowerPatch(c, 22, 70, flowers)
			if k % 3 == 0 then
				fence(c + Vector3.new(-26, 0, -26), c + Vector3.new(26, 0, -26), flowers)
				fence(c + Vector3.new(-26, 0, -26), c + Vector3.new(-26, 0, 20), flowers)
			end
			clear(c, 26)
		end
	end
	-- Hay bales.
	for _ = 1, 8 do
		local p = z.center + Vector3.new(rng:NextNumber(-0.7, 0.7), 0, rng:NextNumber(-0.7, 0.7)) * z.radius
		if isClear(p, 6) then
			local gg = groundAt(p) or 0
			log(Vector3.new(p.X - 3, gg + 2.6, p.Z), Vector3.new(p.X + 3, gg + 2.6, p.Z), 5.2, C.butter, flowers)
			clear(p, 6)
		end
	end
end

local function buildPond(z: Zone)
	local m = folder(PlanetInfo.ZONES.pond)
	local out = dir(z.angle)
	local right = rightOf(out)
	local pondR = 80
	local c = z.center + out * 30
	clear(c, pondR + 8)

	local water = column(c.X, c.Z, z.top + 0.6, 1.4, pondR * 2, C.water, m, { collide = false, transparency = 0.2, shadow = false, name = "Water" })
	water:SetAttribute("Radius", pondR)
	water:SetAttribute("Top", z.top + 0.6)
	tag(water, "SoSWater")
	-- A sandy shore ring.
	column(c.X, c.Z, z.top + 0.15, 1, pondR * 2 + 10, C.road, m, { shadow = false })

	-- The tiny pond island, and capsule 2 on it.
	local islandPos = c + out * 18 - right * 10
	column(islandPos.X, islandPos.Z, z.top + 2.4, 4, 16, C.lily, m)
	roundTree(islandPos + right * 3 + out * 3, 0.55, m, z.top + 2.4, { C.blossom })
	capsuleAt(2, Vector3.new(islandPos.X - right.X * 2, z.top + 2.4 + 3, islandPos.Z - right.Z * 2))

	-- Small lily pads and stones from the near shore, zigzagging to the island.
	-- One wide gap (about 16 studs) needs a double jump or a dash: that is where the dash is taught.
	local route = {
		{ -72, 0 },
		{ -62, 7 },
		{ -52, -1 },
		{ -43, 7 },
		{ -34, 0 },
		{ -14, 2 }, -- after the wide gap
		{ -3, -7 },
		{ 6, -3 },
	}
	for i, s in route do
		local p = c + out * s[1] + right * s[2]
		if i % 2 == 0 then
			column(p.X, p.Z, z.top + 1.8, 2.4, 5.5, C.rock, m)
		else
			column(p.X, p.Z, z.top + 1.8, 2.4, 6, C.lily, m)
			ball(p + Vector3.new(1.4, z.top + 1.9, 1), 1, C.pink, m, DECOR)
		end
	end

	-- A wooden dock on the side (too short to reach the island from).
	local dockStart = c - right * (pondR + 4)
	local dockEnd = c - right * (pondR - 14)
	local dockMid = (dockStart + dockEnd) / 2 + Vector3.new(0, z.top + 1.6, 0)
	block(CFrame.lookAt(dockMid, dockMid + (dockEnd - dockStart)), Vector3.new(7, 0.8, 18), C.wood, m)

	-- The waterfall on the far side, with capsule 7 hidden in a nook behind it.
	local falls = folder("Waterfall", m)
	local base = c + out * (pondR + 22)
	local g = z.top
	local face = -out -- the waterfall faces the pond
	for _, side in { -1, 1 } do
		for k = 0, 2 do
			ball(base + right * side * (17 + k * 6) + Vector3.new(0, g + 6 + k * 9, 0) - face * k * 2, 22 - k * 3, C.rock, falls)
		end
		roundTree(base + right * side * 40 + out * 6, 1.1, falls)
	end
	block(CFrame.lookAt(base - face * 9 + Vector3.new(0, g + 17, 0), base - face * 20 + Vector3.new(0, g + 17, 0)), Vector3.new(26, 34, 6), C.rockDark, falls)
	ball(base + Vector3.new(0, g + 36, 0) - face * 4, 30, C.rock, falls)
	local sheet = block(CFrame.lookAt(base + face * 2 + Vector3.new(0, g + 15, 0), base + face * 10 + Vector3.new(0, g + 15, 0)), Vector3.new(12, 30, 0.6), C.water, falls, {
		collide = false,
		transparency = 0.3,
		material = Enum.Material.Glass,
		shadow = false,
		name = "WaterfallSheet",
	})
	local mist = sparkles(sheet, C.cream, 20)
	mist.Speed = NumberRange.new(4, 8)
	mist.Acceleration = Vector3.new(0, -12, 0)
	capsuleAt(7, Vector3.new(base.X, g + 3, base.Z) - face * 3)
	clear(base, 48)

	-- A sparkle trail around the shore to the waterfall: the hint.
	for k = 1, 6 do
		local a = math.rad(70 - k * 11)
		local p = c + (out * math.sin(a) + right * math.cos(a)) * (pondR + 6)
		local s = ball(onGround(p, 2), 0.4, C.gold, falls, { collide = false, transparency = 0.6, shadow = false, name = "Sparkle" })
		sparkles(s, C.gold, 3)
	end

	-- Reeds and cattails around the shore, and a bench to sit on.
	for _ = 1, 90 do
		local a = rng:NextNumber(0, 2 * math.pi)
		local p = c + Vector3.new(math.cos(a), 0, math.sin(a)) * (pondR + rng:NextNumber(2, 9))
		if (flat(p) - flat(base)).Magnitude > 34 and (flat(p) - flat(dockStart)).Magnitude > 8 then
			local h = rng:NextNumber(3, 6)
			column(p.X, p.Z, z.top + h, h, 0.45, C.leafC, m, DECOR)
			if rng:NextNumber() < 0.4 then
				column(p.X, p.Z, z.top + h + 0.4, 1.6, 0.9, C.woodDark, m, DECOR)
			end
		end
	end
	local benchAt = onGround(c - out * (pondR + 14) + right * 20)
	block(CFrame.lookAt(benchAt + Vector3.new(0, 1.8, 0), benchAt + Vector3.new(0, 1.8, 0) + out), Vector3.new(7, 0.6, 2.2), C.wood, m)
	clear(benchAt, 6)
end

local function buildWoods(z: Zone)
	local m = folder(PlanetInfo.ZONES.woods)
	local out = dir(z.angle)
	local right = rightOf(out)

	-- The Great Tree: a landmark you can see from the Vault.
	local great = folder("GreatTree", m)
	local t = z.center + out * 30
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
	ball(Vector3.new(t.X, trunkTop + 45, t.Z), 74, C.leafA, great, NOCOLLIDE)
	for k = 0, 3 do
		local a = k / 4 * 2 * math.pi + 0.4
		ball(Vector3.new(t.X + math.cos(a) * 36, trunkTop + 30, t.Z + math.sin(a) * 36), 46, if k % 2 == 0 then C.leafB else C.blossom, great, NOCOLLIDE)
	end
	-- A spiral of small branch platforms up the trunk, about 7 studs apart.
	-- Most hops rise 5 studs; every fourth rises 9.5 and needs a double jump.
	local y = g + 4
	local a = 0
	local k = 0
	while y < trunkTop - 1 do
		local p = Vector3.new(t.X + math.cos(a) * 19, 0, t.Z + math.sin(a) * 19)
		column(p.X, p.Z, y, 1.6, 8, if k % 3 == 0 then C.leafB else C.wood, great)
		log(Vector3.new(t.X, y - 1.2, t.Z), Vector3.new(p.X, y - 1.2, p.Z), 1.2, C.trunk, great) -- the branch
		k += 1
		a += math.rad(48)
		y += if k % 4 == 0 then 9.5 else 5
	end
	-- Fireflies around the crown.
	local flies = make(Enum.PartType.Block, Vector3.new(60, 30, 60), CFrame.new(t.X, trunkTop - 10, t.Z), C.butter, great, { collide = false, transparency = 1, shadow = false, name = "Fireflies" })
	sparkles(flies, C.butter, 12)
	clear(t, 56)

	-- The Fuzzling camp: capsule 4, inside a ring of stacked logs, hugged by fluffy Fuzzlings.
	local camp = folder("FuzzlingCamp", m)
	local cp = onGround(z.center - out * 60 + right * 110)
	capsuleAt(4, cp + Vector3.new(0, 3, 0))
	for k2 = 0, 4 do
		local a2 = k2 / 5 * 2 * math.pi + 0.3
		local around = Vector3.new(math.cos(a2), 0, math.sin(a2))
		local p = cp + around * 3.8 + Vector3.new(0, 1.6, 0)
		ball(p, 3.2, C.fuzz, camp)
		ball(p + Vector3.new(0, 1.8, 0) + around * 0.5, 1.1, C.leafB, camp, DECOR) -- a leaf ear
		ball(p - around * 1.4 + Vector3.new(0, 0.5, 0), 0.5, C.navy, camp, DECOR) -- a dot eye
	end
	for k2 = 0, 9 do
		local a1 = k2 / 10 * 2 * math.pi
		local a2 = (k2 + 0.9) / 10 * 2 * math.pi
		local p1 = cp + Vector3.new(math.cos(a1) * 13, 1.2, math.sin(a1) * 13)
		local p2 = cp + Vector3.new(math.cos(a2) * 13, 1.2, math.sin(a2) * 13)
		log(p1, p2, 2.4, C.trunk, camp)
		log(p1 + Vector3.new(0, 2.2, 0), p2 + Vector3.new(0, 2.2, 0), 2.2, C.woodDark, camp)
	end
	bush(cp + Vector3.new(20, 0, 6), 1.4, camp)
	clear(cp, 24)

	-- Fallen logs across the forest floor.
	for _ = 1, 12 do
		local p = z.center + Vector3.new(rng:NextNumber(-0.8, 0.8), 0, rng:NextNumber(-0.8, 0.8)) * z.radius
		if isClear(p, 10) then
			local gg = groundAt(p) or 0
			local d = Vector3.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1, 1))
			if d.Magnitude > 0.1 then
				d = d.Unit * 9
				log(p - d + Vector3.new(0, gg + 1.6, 0), p + d + Vector3.new(0, gg + 1.6, 0), 3.2, C.trunk, m)
				clear(p, 10)
			end
		end
	end
end

local function buildCave(z: Zone)
	local m = folder(PlanetInfo.ZONES.cave)
	local out = dir(z.angle)
	local right = rightOf(out)
	local g = z.top
	local length = 130
	local width = 18
	local height = 15
	local start = z.center - out * 30 -- the mouth faces the Vault
	local mid = start + out * (length / 2)
	local look = CFrame.lookAt(Vector3.new(mid.X, 0, mid.Z), Vector3.new(mid.X, 0, mid.Z) + out)

	-- Walls, roof and end wall, with boulders over them so it reads as a rocky hill.
	for _, side in { -1, 1 } do
		block(look * CFrame.new(side * (width / 2 + 4), g + height / 2, 0), Vector3.new(8, height + 2, length), C.rockDark, m)
		for k = 0, 7 do
			local p = start + out * (k * length / 7) + right * side * (width / 2 + 12)
			ball(Vector3.new(p.X, g + 9, p.Z), 24, if k % 2 == 0 then C.rock else C.rockDark, m)
		end
	end
	block(look * CFrame.new(0, g + height + 3, 0), Vector3.new(width + 26, 6, length + 4), C.rockDark, m)
	for k = 0, 7 do
		local p = start + out * (k * length / 7)
		ball(Vector3.new(p.X, g + height + 18, p.Z), 32, C.rock, m)
	end
	block(look * CFrame.new(0, g + height / 2, -length / 2 - 3), Vector3.new(width + 16, height + 4, 6), C.rockDark, m)
	-- Glowing crystals at the mouth.
	for _, side in { -1, 1 } do
		crystal(start + right * side * (width / 2 + 3) - out * 3, 1.2, m)
	end

	-- Lanterns: soft warm light in the dark.
	for k = 1, 5 do
		local p = start + out * (k * length / 6) + right * (width / 2 - 0.8)
		local lamp = ball(Vector3.new(p.X, g + 10, p.Z), 1.3, C.butter, m, { material = Enum.Material.Neon, collide = false })
		light(lamp, C.butter, 18, 0.8)
	end

	-- The goo pit: a strip of purple bog across the tunnel (about 60 studs long),
	-- crossed on small stepping rocks about 7 studs apart.
	local pitStart = 32
	local pitEnd = 92
	for along = pitStart + width / 2, pitEnd - width / 2 + 0.1, 7 do
		local p = start + out * along
		local goo = column(p.X, p.Z, g + 0.5, 1.2, width, C.goo, m, { collide = false, transparency = 0.1, shadow = false, name = "Goo", material = Enum.Material.Neon })
		goo:SetAttribute("Radius", width / 2)
		goo:SetAttribute("Top", g + 0.5)
		tag(goo, "SoSWater")
	end
	local rocks = { { 40, 3 }, { 50, -4 }, { 60, 3 }, { 71, -3 }, { 82, 2 } }
	for i, s in rocks do
		local p = start + out * s[1] + right * s[2]
		column(p.X, p.Z, g + 1.8 + (i % 2) * 1.5, 3.4, 5, C.rock, m)
	end

	-- The glowing pool at the end, and capsule 5 above it.
	local poolPos = start + out * (length - 10)
	local pool = column(poolPos.X, poolPos.Z, g + 0.3, 0.6, 10, C.water, m, { material = Enum.Material.Neon, shadow = false })
	light(pool, C.water, 20, 1.2)
	capsuleAt(5, Vector3.new(poolPos.X, g + 3, poolPos.Z))
	for _, side in { -1, 1 } do
		crystal(poolPos + right * side * 6, 0.9, m)
	end
	clear(mid, length / 2 + 26)
end

local function buildCliffs(z: Zone): Vector3
	local m = folder(PlanetInfo.ZONES.cliffs)
	local out = dir(z.angle)
	local right = rightOf(out)
	local g = z.top
	local c = z.center + out * 50
	local cliffR = 80
	local topY = g + 70

	-- The cliff mass, its rock bands and its grassy top.
	column(c.X, c.Z, topY, 72, cliffR * 2, C.rock, m)
	column(c.X, c.Z, topY + 0.4, 1, cliffR * 2 - 4, C.cliffs, m)
	for k = 0, 2 do
		column(c.X, c.Z, g + 18 + k * 20, 3, cliffR * 2 + 1, if k % 2 == 0 then C.rockDark else C.cliffs, m, NOCOLLIDE)
	end
	-- Rounded boulders on the back side (away from the ledge path).
	for k = 0, 7 do
		local a = math.rad(290 + k * 20) + math.atan2(out.Z, out.X)
		ball(Vector3.new(c.X + math.cos(a) * cliffR, g + 12 + (k % 3) * 18, c.Z + math.sin(a) * cliffR), 34, if k % 2 == 0 then C.rock else C.rockDark, m)
	end

	-- Narrow ledges spiralling up the cliff face, about 6 studs apart and 5 higher
	-- each time. Two long gaps (about 24 studs, same height) need a jump plus an
	-- air dash. Capsule 8 sits on a wide ledge halfway up.
	local a = math.atan2(-out.Z, -out.X) - math.rad(40) -- start on the side facing the Vault
	local y = g + 4
	local ledgeR = cliffR + 4.5
	local step = 0
	while y < topY - 1 do
		step += 1
		local wide = step == 9
		local p = Vector3.new(c.X + math.cos(a) * ledgeR, 0, c.Z + math.sin(a) * ledgeR)
		column(p.X, p.Z, y, 2, if wide then 16 else 8, C.cliffs, m)
		if wide then
			capsuleAt(8, Vector3.new(p.X, y + 3, p.Z))
		end
		if step == 6 or step == 12 then
			a += math.rad(22) -- a long gap: same height, much further
		else
			a += math.rad(9.5)
			y += 5
		end
	end
	clear(c, cliffR + 34)

	-- On top: wind-blown shrubs, a Glowberry bush, little flags, and the updraft to the Sky Islet.
	local top = Vector3.new(c.X, topY, c.Z)
	local bushPos = top - right * 34
	bush(bushPos, 1.6, m, topY)
	for k = 1, 5 do
		local b = ball(bushPos + Vector3.new(rng:NextNumber(-3, 3), rng:NextNumber(2, 5), rng:NextNumber(-3, 3)), 1, C.berry, m, { material = Enum.Material.Neon, collide = false })
		if k == 1 then
			light(b, C.berry, 10, 0.6)
		end
	end
	for k = 1, 6 do
		local aa = k / 6 * 2 * math.pi
		bush(top + Vector3.new(math.cos(aa) * 60, 0, math.sin(aa) * 60), 1, m, topY)
	end
	for k = 1, 3 do
		local p = top + right * (k * 14 - 28) - out * 50
		column(p.X, p.Z, topY + 9, 9, 0.5, C.woodDark, m)
		block(CFrame.new(p.X, topY + 7.8, p.Z) * CFrame.new(1.6, 0, 0), Vector3.new(3, 1.8, 0.2), pick({ C.pink, C.sky, C.butter }), m, DECOR)
	end
	return top
end

local function buildIslet(cliffTop: Vector3, z: Zone)
	local m = folder(PlanetInfo.ZONES.islet)
	local out = dir(z.angle)
	local updraftPos = cliffTop + out * 40
	local isletTop = cliffTop.Y + 110

	-- The updraft: a soft column of wind that lifts you up.
	local columnTop = isletTop + 14
	local wind = column(updraftPos.X, updraftPos.Z, columnTop, columnTop - cliffTop.Y, 18, C.wind, m, {
		collide = false,
		transparency = 0.82,
		shadow = false,
		name = "Updraft",
	})
	wind.CanQuery = false
	wind:SetAttribute("Radius", 9)
	wind:SetAttribute("Bottom", cliffTop.Y - 1)
	wind:SetAttribute("Top", columnTop)
	tag(wind, "SoSUpdraft")
	local puffs = sparkles(wind, C.cream, 30)
	puffs.EmissionDirection = Enum.NormalId.Right -- the cylinder's axis points up
	puffs.Speed = NumberRange.new(20, 30)
	puffs.Lifetime = NumberRange.new(2, 4)
	column(updraftPos.X, updraftPos.Z, cliffTop.Y + 1, 1, 20, C.periwinkle, m, { name = "UpdraftVent" })

	-- Floating stepping stones from the top of the updraft to the islet: the last
	-- test. The gaps (about 13 studs) need a double jump or an air dash.
	local stones = { { 23, 8 }, { 42, 5 }, { 61, 3 } }
	for _, s in stones do
		local p = updraftPos + out * s[1]
		local t = isletTop + s[2]
		column(p.X, p.Z, t, 2.4, 6, C.rock, m)
		ball(Vector3.new(p.X, t - 3, p.Z), 4.5, C.rockDark, m)
	end

	-- The islet: a floating rock with a soft grassy top, narrowing underneath.
	local isletPos = updraftPos + out * 88
	column(isletPos.X, isletPos.Z, isletTop, 4, 36, C.grassB, m)
	column(isletPos.X, isletPos.Z, isletTop - 3.5, 10, 32, C.dirt, m)
	column(isletPos.X, isletPos.Z, isletTop - 13, 12, 22, C.dirtDark, m)
	ball(Vector3.new(isletPos.X, isletTop - 22, isletPos.Z), 14, C.dirtDark, m)
	roundTree(Vector3.new(isletPos.X + 9, 0, isletPos.Z - 6), 0.7, m, isletTop, { C.blossom, C.peachLeaf })
	for k = 1, 10 do
		local aa = k / 10 * 2 * math.pi
		local px, pz = isletPos.X + math.cos(aa) * 13, isletPos.Z + math.sin(aa) * 13
		column(px, pz, isletTop + 2.6, 2.6, 0.3, C.leafC, m, DECOR)
		ball(Vector3.new(px, isletTop + 2.9, pz), 1.6, pick(FLOWER_COLORS), m, DECOR)
	end
	capsuleAt(10, Vector3.new(isletPos.X, isletTop + 3, isletPos.Z))
end

local function buildMarsh(z: Zone)
	local m = folder(PlanetInfo.ZONES.marsh)
	local out = dir(z.angle)
	local right = rightOf(out)

	-- A staircase of giant mushrooms up to a high rock, and capsule 6 on top.
	-- Gaps of about 6 studs; most rises are 5, two rise 10 and need a double jump.
	local stairs = folder("MushroomStairs", m)
	local base = z.center - out * 30 + right * 70
	local p = base
	local top = 0
	local stem = 4
	for k = 0, 8 do
		p = base + out * (k * 16) + right * (math.sin(k * 0.9) * 4)
		top = mushroom(p, stem, 10, stairs, if k % 2 == 0 then C.plum else C.lavender)
		stem += if k == 3 or k == 6 then 10 else 5
	end
	local ledge = p + out * 15
	local g = groundAt(ledge) or 0
	column(ledge.X, ledge.Z, top + 5, top + 5 - g + 1, 16, C.rock, stairs)
	column(ledge.X, ledge.Z, top + 5.3, 1, 14, C.marsh, stairs)
	capsuleAt(6, Vector3.new(ledge.X, top + 5.3 + 3, ledge.Z))
	clear(base + out * 70, 100)

	-- Capsule 9 on top of the biggest mushroom. A bouncy mushroom beside it launches you up.
	local hide = z.center + out * z.radius * 0.45 - right * 80
	local bigTop = mushroom(hide, 20, 34, m, C.rose)
	capsuleAt(9, Vector3.new(hide.X, bigTop + 3, hide.Z))
	local bouncePos = hide - out * 24
	local _, bounceCap = mushroom(bouncePos, 3, 9, m, C.butter)
	tag(bounceCap, "SoSBouncy")
	bounceCap.Name = "BouncyCap"
	clear(hide, 40)

	-- Bouncy mushrooms dotted around for fun.
	for _ = 1, 6 do
		local q = z.center + Vector3.new(rng:NextNumber(-0.75, 0.75), 0, rng:NextNumber(-0.75, 0.75)) * z.radius
		if isClear(q, 8) then
			local _, cap = mushroom(q, 2.5, 9, m, C.butter)
			tag(cap, "SoSBouncy")
			cap.Name = "BouncyCap"
			clear(q, 8)
		end
	end

	-- Giant mushrooms as landmarks.
	for _ = 1, 8 do
		local q = z.center + Vector3.new(rng:NextNumber(-0.8, 0.8), 0, rng:NextNumber(-0.8, 0.8)) * z.radius
		if isClear(q, 18) then
			mushroom(q, rng:NextNumber(22, 44), rng:NextNumber(22, 36), m)
			clear(q, 18)
		end
	end
	-- Plum puddles and drifting glowing spores.
	for _ = 1, 8 do
		local q = z.center + Vector3.new(rng:NextNumber(-0.8, 0.8), 0, rng:NextNumber(-0.8, 0.8)) * z.radius
		if isClear(q, 10) then
			local gg = groundAt(q) or 0
			column(q.X, q.Z, gg + 0.12, 0.3, rng:NextNumber(10, 22), C.plum, m, { shadow = false })
		end
	end
	local spores = make(Enum.PartType.Block, Vector3.new(z.radius * 1.2, 20, z.radius * 1.2), CFrame.new(z.center + Vector3.new(0, 12, 0)), C.lavender, m, { collide = false, transparency = 1, shadow = false, name = "Spores" })
	local sp = sparkles(spores, C.lavender, 40)
	sp.Lifetime = NumberRange.new(3, 6)
end

---------------------------------------------------------------------------
-- Rolling hills and scenery everywhere else
---------------------------------------------------------------------------

-- Is a buried ball at this spot fully hidden inside the island underneath?
local function bumpHidden(radial: number, centerY: number, radius: number): boolean
	local yy = -24
	while yy > centerY - radius do
		local d = yy - centerY
		local w = math.sqrt(math.max(0, radius ^ 2 - d ^ 2))
		if radial + w > undersideRadius(yy) - 4 then
			return false
		end
		yy -= 20
	end
	return centerY - radius > -undersideDepth + 30
end

local function buildBumps()
	local m = folder("RollingHills")
	local tries = 0
	local count = 26
	while #bumps < count and tries < 600 do
		tries += 1
		local a = rng:NextNumber(0, 2 * math.pi)
		local r = rng:NextNumber(hill.rim + 120, R * 0.52)
		local p = Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		local rim = rng:NextNumber(40, 90)
		local h = rng:NextNumber(7, 16)
		local radius = (rim ^ 2 + h ^ 2) / (2 * h)
		local base = groundAt(p)
		if base and isClear(p, rim) and not nearRoad(p, rim + 6) then
			local centerY = base + h - radius
			if bumpHidden(r, centerY, radius) then
				table.insert(bumps, { x = p.X, z = p.Z, radius = radius, centerY = centerY, rim = rim })
				local biome = biomeAt(p)
				local color = if biome == "grass" then pick({ C.grass, C.grassB, C.hill }) else (zones[biome] :: Zone).color
				ball(Vector3.new(p.X, centerY, p.Z), radius * 2, color, m)
				-- A tree or a flower patch on top.
				local topP = Vector3.new(p.X, 0, p.Z)
				if rng:NextNumber() < 0.5 then
					roundTree(topP, rng:NextNumber(1.2, 1.7), m, nil, pick({ LEAVES, { C.blossom, C.peachLeaf } }))
				else
					flowerPatch(topP, rim * 0.4, 25, m)
				end
				clear(p, 10)
			end
		end
	end
end

-- Your own models: put them in ServerStorage > SoSAssets, in folders named
-- Trees, Rocks, Bushes, Flowers and Mushrooms. The scenery then uses them
-- (picked at random, turned and sized a little differently each time) instead
-- of the built-in shapes. Challenge pieces always stay built-in.
local ASSET_TYPICAL = { Trees = 1.4, Rocks = 1.4, Bushes = 1.2, Flowers = 1, Mushrooms = 1 }

local function assetsIn(category: string): { Model }
	local root = ServerStorage:FindFirstChild("SoSAssets")
	local f = root and root:FindFirstChild(category)
	local list = {}
	if f then
		for _, d in f:GetChildren() do
			if d:IsA("Model") then
				table.insert(list, d)
			end
		end
	end
	return list
end

local assetCache: { [string]: { Model } } = {}

-- Places one of your models at pos (on the ground) and returns true, or false if
-- there are none of that kind.
local function placeAsset(category: string, pos: Vector3, s: number, parent: Instance): boolean
	local list = assetCache[category]
	if not list then
		list = assetsIn(category)
		assetCache[category] = list
	end
	if #list == 0 then
		return false
	end
	local ok = pcall(function()
		local clone = list[rng:NextInteger(1, #list)]:Clone()
		for _, d in clone:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
			elseif d:IsA("Script") or d:IsA("LocalScript") then
				d:Destroy() -- decoration never needs scripts
			end
		end
		clone:ScaleTo(clone:GetScale() * s / (ASSET_TYPICAL[category] or 1))
		local g = groundAt(pos) or 0
		clone:PivotTo(CFrame.new(pos.X, g, pos.Z) * CFrame.Angles(0, rng:NextNumber(0, 2 * math.pi), 0))
		local box, size = clone:GetBoundingBox()
		local sink = 0.3 -- a little into the ground, so nothing floats
		clone:PivotTo(clone:GetPivot() + Vector3.new(0, g - (box.Position.Y - size.Y / 2) - sink, 0))
		clone.Parent = parent
	end)
	return ok
end

local function scatter()
	local m = folder("Scenery")
	local count = math.floor(1100 * (R / 1800) ^ 2)
	local outer = R * 0.97
	for _ = 1, count do
		local a = rng:NextNumber(0, 2 * math.pi)
		local r = math.sqrt(rng:NextNumber(0.02, 1)) * outer
		local p = Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		if groundAt(p) then
			local biome = biomeAt(p)
			local roll = rng:NextNumber()
			if biome == "woods" then
				if roll < 0.55 and isClear(p, 9) then
					if rng:NextNumber() < 0.6 then
						if not placeAsset("Trees", p, rng:NextNumber(1.2, 2), m) then
							roundTree(p, rng:NextNumber(1.2, 2), m)
						end
					else
						if not placeAsset("Trees", p, rng:NextNumber(1.2, 1.8), m) then
							tieredTree(p, rng:NextNumber(1.2, 1.8), m)
						end
					end
				elseif roll < 0.75 and isClear(p, 4) then
					if not placeAsset("Bushes", p, rng:NextNumber(1, 1.6), m) then
						bush(p, rng:NextNumber(1, 1.6), m)
					end
				elseif roll < 0.9 and isClear(p, 2) then
					if not placeAsset("Mushrooms", p, rng:NextNumber(0.7, 1.6), m) then
						mushroom(p, rng:NextNumber(1, 2.5), rng:NextNumber(2.5, 4.5), m, pick({ C.rose, C.peach }))
					end
				elseif isClear(p, 2) then
					tuft(p, m)
				end
			elseif biome == "marsh" then
				if roll < 0.45 and isClear(p, 5) then
					if not placeAsset("Mushrooms", p, rng:NextNumber(0.7, 1.6), m) then
						mushroom(p, rng:NextNumber(2, 8), rng:NextNumber(4, 10), m)
					end
				elseif roll < 0.65 and isClear(p, 3) then
					tuft(p, m, C.plum)
				elseif roll < 0.8 and isClear(p, 6) then
					if not placeAsset("Trees", p, rng:NextNumber(0.9, 1.3), m) then
						roundTree(p, rng:NextNumber(0.9, 1.3), m, nil, { C.lavender, C.blossom })
					end
				elseif isClear(p, 3) then
					if not placeAsset("Bushes", p, 1, m) then
						bush(p, 1, m, nil, { C.lavender, C.leafB })
					end
				end
			elseif biome == "cave" or biome == "cliffs" then
				if roll < 0.4 and isClear(p, 6) then
					if not placeAsset("Rocks", p, rng:NextNumber(1.2, 3.2), m) then
						rock(p, rng:NextNumber(1.2, 3.2), m)
					end
				elseif roll < 0.55 and biome == "cave" and isClear(p, 4) then
					crystal(p, rng:NextNumber(0.8, 1.4), m)
				elseif roll < 0.75 and isClear(p, 7) then
					if not placeAsset("Trees", p, rng:NextNumber(1, 1.5), m) then
						tieredTree(p, rng:NextNumber(1, 1.5), m)
					end
				elseif isClear(p, 3) then
					tuft(p, m)
				end
			elseif biome == "meadow" then
				if roll < 0.18 and isClear(p, 8) then
					if not placeAsset("Trees", p, rng:NextNumber(1, 1.6), m) then
						roundTree(p, rng:NextNumber(1, 1.6), m, nil, pick({ LEAVES, { C.blossom, C.peachLeaf } }))
					end
				elseif roll < 0.55 and isClear(p, 6) then
					if not placeAsset("Flowers", p, rng:NextNumber(0.8, 1.2), m) then
						flowerPatch(p, 6, 10, m)
					end
				elseif roll < 0.7 and isClear(p, 4) then
					if not placeAsset("Bushes", p, 1.2, m) then
						bush(p, 1.2, m)
					end
				elseif isClear(p, 2) then
					tuft(p, m)
				end
			elseif biome == "pond" then
				if roll < 0.3 and isClear(p, 8) then
					if not placeAsset("Trees", p, rng:NextNumber(1, 1.6), m) then
						roundTree(p, rng:NextNumber(1, 1.6), m)
					end
				elseif roll < 0.5 and isClear(p, 4) then
					if not placeAsset("Rocks", p, rng:NextNumber(0.8, 1.6), m) then
						rock(p, rng:NextNumber(0.8, 1.6), m)
					end
				elseif roll < 0.7 and isClear(p, 5) then
					if not placeAsset("Flowers", p, rng:NextNumber(0.8, 1.2), m) then
						flowerPatch(p, 5, 7, m)
					end
				elseif isClear(p, 2) then
					tuft(p, m)
				end
			else
				if roll < 0.3 and isClear(p, 8) then
					if not placeAsset("Trees", p, rng:NextNumber(1, 1.8), m) then
						roundTree(p, rng:NextNumber(1, 1.8), m, nil, if rng:NextNumber() < 0.2 then { C.blossom, C.peachLeaf } else nil)
					end
				elseif roll < 0.42 and isClear(p, 6) then
					if not placeAsset("Trees", p, rng:NextNumber(1, 1.5), m) then
						tieredTree(p, rng:NextNumber(1, 1.5), m)
					end
				elseif roll < 0.58 and isClear(p, 4) then
					if not placeAsset("Bushes", p, rng:NextNumber(1, 1.5), m) then
						bush(p, rng:NextNumber(1, 1.5), m)
					end
				elseif roll < 0.68 and isClear(p, 5) then
					if not placeAsset("Rocks", p, rng:NextNumber(0.8, 2), m) then
						rock(p, rng:NextNumber(0.8, 2), m)
					end
				elseif roll < 0.8 and isClear(p, 5) then
					if not placeAsset("Flowers", p, rng:NextNumber(0.8, 1.2), m) then
						flowerPatch(p, 5, 8, m)
					end
				elseif isClear(p, 2) then
					tuft(p, m)
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- Light and colour
---------------------------------------------------------------------------

local colorCorrection: ColorCorrectionEffect? = nil

local function applyLighting()
	Lighting.ClockTime = 14
	Lighting.Brightness = 2.6
	Lighting.Ambient = rgb(120, 118, 132)
	Lighting.OutdoorAmbient = rgb(160, 158, 176)
	Lighting.EnvironmentDiffuseScale = 0.5
	Lighting.EnvironmentSpecularScale = 0.1
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.5

	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
	atmosphere.Density = 0.2
	atmosphere.Offset = 0.2
	atmosphere.Color = rgb(214, 222, 250) -- pale periwinkle
	atmosphere.Decay = rgb(180, 196, 240)
	atmosphere.Glare = 0
	atmosphere.Haze = 0.8
	atmosphere.Parent = Lighting

	local bloom = Lighting:FindFirstChildOfClass("BloomEffect") or Instance.new("BloomEffect")
	bloom.Intensity = 0.4
	bloom.Size = 24
	bloom.Threshold = 1.6
	bloom.Parent = Lighting

	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "SoSPlanetColour"
	cc.Parent = Lighting
	colorCorrection = cc
	Planet.setHealth(0)
end

--- The planet is a touch paler while capsules are missing, and gets its full colour back as they come home.
function Planet.setHealth(capsulesHome: number)
	local cc = colorCorrection
	if not cc then
		return
	end
	local t = math.clamp(capsulesHome / PlanetInfo.CAPSULES_TOTAL, 0, 1)
	TweenService:Create(cc, TweenInfo.new(1.5), {
		Saturation = -0.12 + 0.24 * t, -- from slightly pale to extra vivid
		Brightness = 0.02 * t,
		Contrast = 0.04 * t,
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

	local scale = math.clamp(tonumber((Config :: any).PLANET_SCALE) or 1, 0.4, 1.5)
	R = 1800 * scale
	-- The hill keeps its height; its width follows the planet.
	hill.rim = math.max(90, 160 * scale)
	hill.radius = (hill.rim ^ 2 + HILL_HEIGHT ^ 2) / (2 * HILL_HEIGHT)
	hill.centerY = HILL_HEIGHT - hill.radius
	undersideDepth = math.max(260, -(hill.centerY - hill.radius) + 20)

	workspace.Gravity = Tuning.GRAVITY

	-- Anything from the Studio template that would get in the way.
	if (Config :: any).REMOVE_BASEPLATE ~= false then
		local baseplate = workspace:FindFirstChild("Baseplate")
		if baseplate then
			baseplate:Destroy()
		end
	end
	-- A copy of the planet pasted in for placing your own models in Edit mode
	-- (see the README): the real planet is built below, so the copy goes.
	local preview = workspace:FindFirstChild("SoSPlanetPreview")
	if preview then
		preview:Destroy()
	end
	for _, d in workspace:GetDescendants() do
		if d:IsA("SpawnLocation") then
			d.Enabled = false
		end
	end

	-- A world built in Studio from the low-poly asset packs (tools/ForestBuilder.luau)
	-- is used as it is: the spawn, the Vault and the capsule spots come from its Markers.
	local prebuilt = workspace:FindFirstChild("SoSPlanet")
	local markers = prebuilt and prebuilt:FindFirstChild("Markers")
	if prebuilt and markers then
		root = prebuilt :: Model
		local function at(name: string): CFrame
			local p = markers:FindFirstChild(name)
			assert(p and p:IsA("BasePart"), "SoSPlanet.Markers is missing " .. name)
			return p.CFrame
		end
		local spots = {}
		for i = 1, PlanetInfo.CAPSULES_TOTAL do
			spots[i] = at("Capsule" .. i).Position
		end
		local spawn = prebuilt:FindFirstChild("SoSSpawn", true)
		if spawn and spawn:IsA("SpawnLocation") then
			spawn.Enabled = true
		end
		-- The forest builder sets its own ground, reset height and lighting.
		local groundY = prebuilt:GetAttribute("GroundY")
		if type(groundY) ~= "number" then
			groundY = 0
			prebuilt:SetAttribute("GroundY", 0)
		end
		if type(prebuilt:GetAttribute("ResetY")) ~= "number" then
			prebuilt:SetAttribute("ResetY", -Tuning.RESET_DEPTH)
		end
		if not Lighting:FindFirstChild("SoSForestMood") then
			applyLighting()
		end
		built = {
			spawn = at("Spawn"),
			vault = at("Vault"),
			capsules = spots,
			groundY = groundY :: number,
		}
		return built :: Layout
	end

	local m = Instance.new("Model")
	m.Name = "SoSPlanet"
	-- Send the whole planet to the player at once, so far-away landmarks are always visible.
	m.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	root = m

	for _, spec in ZONE_SPECS do
		local center = dir(spec.angle) * spec.dist * R
		local radius = spec.radius * R
		local z: Zone = {
			key = spec.key,
			angle = spec.angle,
			radius = radius,
			top = spec.top,
			color = spec.color,
			center = center,
			-- Where the ring road passes: just inside the zone, on the Vault side.
			waypoint = center - dir(spec.angle) * radius * 0.42,
		}
		zones[z.key] = z
		table.insert(zoneList, z)
	end

	buildGround()
	buildRoads()
	buildVaultHill()
	buildMeadow(zones.meadow)
	buildPond(zones.pond)
	buildWoods(zones.woods)
	buildCave(zones.cave)
	local cliffTop = buildCliffs(zones.cliffs)
	buildIslet(cliffTop, zones.cliffs)
	buildMarsh(zones.marsh)
	buildBumps()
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

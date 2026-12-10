--!nocheck
--[[
	ForestBuilder (ModuleScript, ServerStorage > SoSTools > ForestBuilder)

	Builds Stage 1, the deep compact forest from the design doc, as
	workspace.SoSPlanet in Edit mode, from copies of the low-poly packs in
	ServerStorage > SoSAssets > Packs (the originals are never changed).
	Run it from the command bar:

		require(game.ServerStorage.SoSTools.ForestBuilder).build()

	The forest rises out of a sea of Glitch Goo. The areas meet at the Mossy
	Crossing in the middle, all joined to each other:
	  Landing Ledge (south), The Roots (south-east, lowest), Lantern Walk (west),
	  Mushroom Shelf (north-east), Cliffside (north-west), The Canopy (the
	  treetops, highest), and the Vault Clearing: a misty glade hidden on the
	  east edge, behind a gate of dark trunks.
	Inside the Rock and Inside the Hollow Tree are built in place: walk in. The
	Root Tunnels sit far off the map, through the vines on The Roots.
	.challenges() places the Peeper's hiding spots and the Batlings' roost, and
	.sideChallenges() builds the 8 side challenges.

	Gameplay hangs on named, tagged pieces, not on the models:
	  SoSPlanet.Markers: Spawn, Vault, Capsule1..10, the Root Tunnels' door
	    arrivals (TunnelIn, TunnelOut), PeeperHome, PeeperSpot1..3 and Batling1..3.
	  Tag SoSMover: stone platforms that glide (attributes Offset, Period).
	  Tag SoSDark: boxes where you carry a lantern.
	  Tags SoSSpinner, SoSSinker, SoSBouncy: spinning logs, sinking lily pads,
	    bouncy mushroom caps.
	  Tag SoSGoo: goo volumes (touching one uses an immunity charge).
	  Tag SoSCheckpoint: checkpoint pads by the mossy altars (attribute Area).
	  Tag SoSDoor: door pads (attribute Target = a marker name).
	So any model can be moved or swapped by hand afterwards.
]]

local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")

local Packs = ServerStorage:WaitForChild("SoSAssets"):WaitForChild("Packs")

local M = {}

local GOO_TOP = 2
local rng = Random.new(20261210)

local function rgb(r, g, b)
	return Color3.fromRGB(r, g, b)
end

-- Muted but colourful, from the design doc's palette.
local C = {
	sage = rgb(122, 150, 110),
	moss = rgb(96, 124, 84),
	deep = rgb(78, 108, 82),
	trunk = rgb(112, 86, 72),
	bark = rgb(88, 68, 60),
	stumpTop = rgb(186, 146, 112),
	plank = rgb(150, 118, 90),
	plankDark = rgb(122, 94, 74),
	rope = rgb(196, 172, 134),
	rock = rgb(128, 120, 116),
	rockTop = rgb(112, 132, 98),
	earth = rgb(118, 96, 82),
	lavender = rgb(170, 150, 196),
	plum = rgb(128, 92, 140),
	goo = rgb(58, 46, 72),
	gooGlow = rgb(150, 96, 170),
	crystal = rgb(170, 220, 226),
	lamp = rgb(255, 206, 150),
	cream = rgb(236, 226, 206),
	navy = rgb(52, 62, 96),
	spring = rgb(120, 182, 190),
	peach = rgb(236, 176, 150),
	dark = rgb(40, 34, 44),
	altarDim = rgb(92, 104, 112),
}

---------------------------------------------------------------------------
-- Asset helpers
---------------------------------------------------------------------------

local function A(path)
	local inst = Packs
	for seg in string.gmatch(path, "[^/]+") do
		inst = inst:FindFirstChild(seg)
		if not inst then
			error("ForestBuilder: missing asset " .. path)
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

-- Clone an asset, scale it, turn it, and stand it on a point (or put its top at o.top).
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
	local p = Instance.new(props.Class or "Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.Plastic
	for k, v in pairs(props) do
		if k ~= "Parent" and k ~= "Class" then
			p[k] = v
		end
	end
	p.Parent = props.Parent
	return p
end

-- A single mesh piece from a pack, resized freely (non-uniform).
local function mesh(path, size, cf, color, parent, name)
	local m = A(path):Clone()
	for _, ch in ipairs(m:GetChildren()) do
		ch:Destroy()
	end
	m.Anchored = true
	m.Size = size
	m.CFrame = cf
	if color then
		m.Color = color
	end
	m.Name = name or m.Name
	m.Parent = parent
	return m
end

local function light(p, color, range, brightness)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	l.Parent = p
	return l
end

---------------------------------------------------------------------------
-- The planet model, markers and tags
---------------------------------------------------------------------------

local root, markersF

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
		root:SetAttribute("GroundY", GOO_TOP)
		root:SetAttribute("ResetY", -60)
		root:SetAttribute("GooTop", GOO_TOP)
		root.Parent = workspace
	end
	markersF = root:FindFirstChild("Markers") or folder("Markers", root)
end

-- An area's model, emptied first so one area can be rebuilt on its own.
local function area(name)
	local old = root:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	return folder(name, root)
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

local function unmark(name)
	local old = markersF:FindFirstChild(name)
	if old then
		old:Destroy()
	end
end

local function capsule(i, pos)
	marker("Capsule" .. i, CFrame.new(pos + Vector3.new(0, 3, 0)))
end

local function arrival(name, pos, lookAt)
	marker(name, CFrame.lookAt(pos + Vector3.new(0, 3, 0), Vector3.new(lookAt.X, pos.Y + 3, lookAt.Z)))
end

---------------------------------------------------------------------------
-- Building blocks
---------------------------------------------------------------------------

-- A grassy rock island (the forest-tile chunk), its top at `top`.
local TILE_W
local function island(x, z, top, width, parent, grass, yaw)
	TILE_W = TILE_W or widthOf("ForestTiles/Model")
	local c = put("ForestTiles/Model", Vector3.new(x, 0, z), {
		scale = width / TILE_W,
		top = top,
		parent = parent,
		tint = { Grass = grass or C.sage, Stone = C.earth },
		yaw = yaw,
		name = "Island",
	})
	return c
end

-- A stump standing in the goo, flat on top.
local function stump(x, z, top, width, parent)
	local h = top + 10
	local m = folder("Stump", parent)
	mesh("ForestTiles/Tree/TreeTrunk", Vector3.new(width, h, width), CFrame.new(x, top - h / 2, z) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0), C.trunk, m, "Trunk")
	mesh("ForestTiles/Tree/TreeTrunk", Vector3.new(width * 0.98, 0.6, width * 0.98), CFrame.new(x, top - 0.2, z), C.stumpTop, m, "Top")
	return m
end

-- A giant tree: a faceted trunk rising out of the goo and a flat leaf canopy.
-- Returns the canopy top height.
local function giantTree(x, z, trunkW, canopyTop, canopyW, parent, o)
	o = o or {}
	local m = folder(o.name or "GiantTree", parent)
	local trunkTop = canopyTop - 6
	local h = trunkTop + 12
	mesh("ForestTiles/Tree/TreeTrunk", Vector3.new(trunkW, h, trunkW), CFrame.new(x, trunkTop - h / 2, z) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0), o.trunkColor or C.trunk, m, "Trunk")
	-- Roots flaring out into the goo.
	for k = 1, 5 do
		local a = k / 5 * 2 * math.pi + rng:NextNumber(-0.3, 0.3)
		local out = Vector3.new(math.cos(a), 0, math.sin(a))
		local p = Vector3.new(x, GOO_TOP + 1, z) + out * (trunkW * 0.55)
		mesh("DD/Log/Log", Vector3.new(trunkW * 0.28, trunkW * 0.22, trunkW * 0.8), CFrame.lookAt(p, p + out) * CFrame.Angles(math.rad(-20), 0, 0), C.bark, m, "Root")
	end
	if canopyW then
		local ch = canopyW * 0.32
		local leaf = mesh("ForestTiles/Tree/TreeLeaves", Vector3.new(canopyW, ch, canopyW), CFrame.new(x, canopyTop - ch / 2, z) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0), o.leaf or C.moss, m, "Canopy")
		leaf.CanCollide = o.canopySolid ~= false
		if o.puffs then
			for k = 1, 3 do
				local a = k / 3 * 2 * math.pi + 0.5
				local p = Vector3.new(x + math.cos(a) * canopyW * 0.32, canopyTop - ch * 0.75, z + math.sin(a) * canopyW * 0.32)
				mesh("ForestTiles/Tree/TreeLeaves", Vector3.new(canopyW * 0.55, ch * 0.8, canopyW * 0.55), CFrame.new(p), C.deep, m, "Puff").CanCollide = false
			end
		end
	end
	return canopyTop, m
end

-- A flat wooden deck around a trunk (the trunk pokes through the middle).
local function deck(x, z, top, size, parent)
	local m = folder("Deck", parent)
	part({ Name = "Floor", Size = Vector3.new(size, 1.4, size), CFrame = CFrame.new(x, top - 0.7, z) * CFrame.Angles(0, math.rad(45), 0), Color = C.plank, Parent = m })
	for k = 0, 3 do
		local a = math.rad(45 + k * 90)
		local p = Vector3.new(x, top - 1.6, z) + Vector3.new(math.cos(a), 0, math.sin(a)) * (size * 0.48)
		part({ Name = "Beam", Size = Vector3.new(size * 0.7, 1, 1.4), CFrame = CFrame.lookAt(p, Vector3.new(x, p.Y, z)) * CFrame.Angles(0, math.rad(90), 0), Color = C.plankDark, Parent = m })
	end
	return m
end

-- A rope bridge of planks from a to b (both are deck-top points).
local function bridge(a, b, width, parent, o)
	o = o or {}
	local m = folder(o.name or "RopeBridge", parent)
	local d = b - a
	local flat = Vector3.new(d.X, 0, d.Z)
	local n = math.max(2, math.floor(flat.Magnitude / 2.3))
	local right = Vector3.new(flat.Unit.Z, 0, -flat.Unit.X)
	local sag = o.sag or math.min(3, flat.Magnitude / 30)
	local prev
	for i = 0, n do
		local t = i / n
		local p = a + d * t - Vector3.new(0, math.sin(t * math.pi) * sag, 0)
		if i > 0 then
			local mid = (prev + p) / 2
			part({ Name = "Plank", Size = Vector3.new(width, 0.6, (p - prev).Magnitude * 0.85), CFrame = CFrame.lookAt(mid - Vector3.new(0, 0.3, 0), p - Vector3.new(0, 0.3, 0)), Color = if i % 3 == 0 then C.plankDark else C.plank, Parent = m })
			for side = -1, 1, 2 do
				local r1 = prev + right * side * (width / 2) + Vector3.new(0, 2.6, 0)
				local r2 = p + right * side * (width / 2) + Vector3.new(0, 2.6, 0)
				part({ Name = "Rope", Size = Vector3.new(0.25, 0.25, (r2 - r1).Magnitude + 0.1), CFrame = CFrame.lookAt((r1 + r2) / 2, r2), Color = C.rope, CanCollide = false, CanQuery = false, Parent = m })
			end
		end
		prev = p
	end
	for _, e in ipairs({ a, b }) do
		for side = -1, 1, 2 do
			local p = e + right * side * (width / 2)
			part({ Name = "Post", Size = Vector3.new(0.8, 4, 0.8), CFrame = CFrame.new(p + Vector3.new(0, 1.4, 0)), Color = C.plankDark, Parent = m })
		end
	end
	return m
end

-- A log bridge (one big log lying from a to b).
local function logBridge(a, b, w, parent)
	local d = b - a
	local mid = (a + b) / 2
	return mesh("DD/Log/Log", Vector3.new(w, w * 0.7, d.Magnitude + 2), CFrame.lookAt(mid - Vector3.new(0, w * 0.35, 0), b - Vector3.new(0, w * 0.35, 0)), C.trunk, parent, "LogBridge")
end

-- A hollow, many-sided shell standing on `o.center` (its Y is the base): the
-- Hollow Tree's trunk and the Rock. Openings are cut where `o.gaps` say, each
-- { angle, bottom, top } with world heights.
local function shell(o)
	local m = folder(o.name or "Shell", o.parent)
	local n = o.sides
	local seg = 2 * o.r * math.tan(math.pi / n) + 0.4
	for k = 0, n - 1 do
		local a = k / n * 2 * math.pi
		local dir = Vector3.new(math.cos(a), 0, math.sin(a))
		local top = o.top + (if o.jag then rng:NextNumber(-o.jag, o.jag) else 0)
		local spans = { { o.center.Y, top } }
		for _, g in ipairs(o.gaps or {}) do
			local d = math.abs((a - g.angle + math.pi) % (2 * math.pi) - math.pi)
			if d < math.pi / n then
				local cut = {}
				for _, sp in ipairs(spans) do
					if g.bottom > sp[1] then
						table.insert(cut, { sp[1], math.min(sp[2], g.bottom) })
					end
					if g.top < sp[2] then
						table.insert(cut, { math.max(sp[1], g.top), sp[2] })
					end
				end
				spans = cut
			end
		end
		for _, sp in ipairs(spans) do
			local h = sp[2] - sp[1]
			if h > 0.4 then
				local p = o.center + dir * (o.r - o.thick / 2)
				local y = sp[1] + h / 2
				part({
					Name = "Wall",
					Size = Vector3.new(seg, h, o.thick),
					CFrame = CFrame.lookAt(Vector3.new(p.X, y, p.Z), Vector3.new(o.center.X, y, o.center.Z)),
					Color = if o.colors then o.colors[k % #o.colors + 1] else o.color,
					Parent = m,
				})
			end
		end
	end
	return m
end

-- The angle (around `center`) of the shell side that faces `pos`.
local function sideToward(center, pos, sides)
	local a = math.atan2(pos.Z - center.Z, pos.X - center.X)
	local step = 2 * math.pi / sides
	return math.floor(a / step + 0.5) * step
end

local function snapAngle(a, sides)
	local step = 2 * math.pi / sides
	return math.floor(a / step + 0.5) * step
end

-- A point at angle `a` and radius `r` around `center`, at height `y`.
local function around(center, a, r, y)
	return Vector3.new(center.X + math.cos(a) * r, y, center.Z + math.sin(a) * r)
end

-- An invisible box: inside it the Sentinel carries a little lantern.
local function darkVolume(cf, size, parent)
	local v = part({ Name = "DarkVolume", Size = size, CFrame = cf, Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, Parent = parent })
	CollectionService:AddTag(v, "SoSDark")
	return v
end

-- A stone platform that glides back and forth by `offset` every `period`
-- seconds (ForestService moves it while the game runs).
local function mover(cf, size, offset, period, parent)
	local p = part({ Name = "StonePlatform", Size = size, CFrame = cf, Color = C.rockTop, Parent = parent })
	p:SetAttribute("Offset", offset)
	p:SetAttribute("Period", period)
	CollectionService:AddTag(p, "SoSMover")
	return p
end

-- A shelf mushroom sticking out of a trunk, its top at `top`.
local function shelf(center, ang, radius, top, w, parent, color)
	local o = Vector3.new(math.cos(ang), 0, math.sin(ang))
	local p = center + o * radius
	local cap = mesh("DD/Mushroom1/Cap", Vector3.new(w, w * 0.32, w), CFrame.new(p.X, top - w * 0.16, p.Z), color or C.lavender, parent, "Shelf")
	return cap, p
end

-- Grey-stone hex pillars (from the stone map), stacked down into the goo.
local PILLAR_W
local function pillar(x, z, top, width, parent, grassy)
	PILLAR_W = PILLAR_W or widthOf("Maps/Stone Map/wall")
	local m = folder("Pillar", parent)
	local y = top
	local first = true
	while y > -4 do
		local _, t, size = put("Maps/Stone Map/wall", Vector3.new(x, 0, z), {
			scale = width / PILLAR_W,
			top = y,
			parent = m,
			yaw = rng:NextNumber(0, 60),
			tint = { FLOOR = if first and grassy ~= false then C.rockTop else C.rock, ROCK = C.rock },
		})
		y -= size.Y * 0.92
		first = false
	end
	return m
end

-- A lantern checkpoint: a lantern post with a glowing pad around it.
local function checkpoint(name, pos, parent)
	-- A short, mossy stone altar with a dull gem on top. ForestService lights
	-- the gem (and its light and sparkles) once the player has reached it.
	local m = folder("Checkpoint_" .. name, parent)
	-- Clear small decoration (no collision) off the spot so the altar stands out.
	for _, ch in ipairs(parent:GetChildren()) do
		if ch:IsA("Model") and ch ~= m and not ch.Name:find("^Checkpoint_") then
			local p = ch:GetPivot().Position
			if Vector3.new(p.X - pos.X, 0, p.Z - pos.Z).Magnitude < 8 and math.abs(p.Y - pos.Y) < 6 then
				local solid = false
				for _, q in ipairs(partsOf(ch)) do
					solid = solid or q.CanCollide
				end
				if not solid then
					ch:Destroy()
				end
			end
		end
	end
	local _, top = put("Maps/Stone Map/wall", pos, {
		parent = m,
		scale = 6 / 55.4,
		top = pos.Y + 4.6,
		yaw = rng:NextNumber(0, 60),
		tint = { FLOOR = C.moss, ROCK = C.rock },
		name = "Altar",
	})
	-- A faceted crystal floating just above the altar.
	local glow = part({
		Name = "CheckpointGem",
		Size = Vector3.new(2.2, 2.2, 2.2),
		CFrame = CFrame.new(pos.X, top + 1.9, pos.Z) * CFrame.Angles(math.rad(45), 0, math.rad(45)),
		Color = C.altarDim,
		Material = Enum.Material.Glass,
		Transparency = 0.05,
		CanCollide = false,
		CanQuery = false,
		Parent = m,
	})
	local l = light(glow, C.crystal, 20, 1.4)
	l.Name = "CheckpointLight"
	l.Enabled = false
	local pe = Instance.new("ParticleEmitter")
	pe.Name = "CheckpointSparkles"
	pe.Color = ColorSequence.new(C.crystal)
	pe.LightEmission = 0.8
	pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 0) })
	pe.Lifetime = NumberRange.new(1, 1.8)
	pe.Rate = 6
	pe.Speed = NumberRange.new(1, 2.5)
	pe.SpreadAngle = Vector2.new(30, 30)
	pe.EmissionDirection = Enum.NormalId.Top
	pe.Enabled = false
	pe.Parent = glow
	for k = 1, 3 do
		local a = k / 3 * 2 * math.pi + rng:NextNumber(-0.4, 0.4)
		put(if k == 2 then "DD/Fern1" else "DD/Grass1", pos + Vector3.new(math.cos(a) * 3.6, 0, math.sin(a) * 3.6), { parent = m, collide = false, scale = if k == 2 then 0.45 else 1.2, sink = 0.2 })
	end
	local pad = part({
		Name = "CheckpointPad",
		Size = Vector3.new(12, 8, 12),
		CFrame = CFrame.new(pos + Vector3.new(0, 4, 0)),
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		Parent = m,
	})
	pad:SetAttribute("Area", name)
	CollectionService:AddTag(pad, "SoSCheckpoint")
	return m
end
M.checkpoint = checkpoint

-- Swap every checkpoint in the built world for a fresh one, in place
-- (keeps any hand edits elsewhere).
function M.refreshCheckpoints()
	setup(false)
	local list = {}
	for _, pad in ipairs(CollectionService:GetTagged("SoSCheckpoint")) do
		if pad:IsDescendantOf(root) then
			table.insert(list, { name = pad:GetAttribute("Area"), pos = pad.Position - Vector3.new(0, 4, 0), model = pad.Parent })
		end
	end
	for _, c in ipairs(list) do
		local parent = c.model.Parent
		c.model:Destroy()
		checkpoint(c.name, c.pos, parent)
	end
	return #list
end

-- A door pad: walk into it to go to the marker named `target`.
local function doorPad(cf, size, target, parent)
	local pad = part({
		Name = "DoorPad",
		Size = size,
		CFrame = cf,
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		Parent = parent,
	})
	pad:SetAttribute("Target", target)
	CollectionService:AddTag(pad, "SoSDoor")
	return pad
end

-- A small wooden door (frame, planks and a knob) facing `facing`.
local function woodDoor(base, facing, parent)
	local m = folder("Door", parent)
	local cf = CFrame.lookAt(base, base + facing)
	part({ Name = "Planks", Size = Vector3.new(5, 8, 0.8), CFrame = cf * CFrame.new(0, 4, 0), Color = C.plank, Parent = m })
	part({ Name = "FrameL", Size = Vector3.new(0.9, 9, 1.2), CFrame = cf * CFrame.new(-2.9, 4.5, 0), Color = C.plankDark, Parent = m })
	part({ Name = "FrameR", Size = Vector3.new(0.9, 9, 1.2), CFrame = cf * CFrame.new(2.9, 4.5, 0), Color = C.plankDark, Parent = m })
	part({ Name = "FrameTop", Size = Vector3.new(6.7, 0.9, 1.2), CFrame = cf * CFrame.new(0, 9, 0), Color = C.plankDark, Parent = m })
	part({ Name = "Knob", Shape = Enum.PartType.Ball, Size = Vector3.new(0.6, 0.6, 0.6), CFrame = cf * CFrame.new(1.6, 4, -0.6), Color = C.lamp, Parent = m })
	return m
end

-- A hanging lantern on a rope from `top` down to `y`.
local function hangingLantern(top, y, parent)
	local m = folder("HangingLantern", parent)
	part({ Name = "Rope", Size = Vector3.new(0.25, top.Y - y, 0.25), CFrame = CFrame.new(top.X, (top.Y + y) / 2 + 1, top.Z), Color = C.rope, CanCollide = false, CanQuery = false, Parent = m })
	local l = put("Inno/Lantern", Vector3.new(top.X, y - 1.5, top.Z), { parent = m, collide = false })
	light(partsOf(l)[1], C.lamp, 18, 0.9)
	return m
end

-- Small plants and props scattered on a surface around `center` (top height `top`).
local DECOR = { "DD/Fern1", "DD/Fern2", "DD/Grass1", "DD/Grass2", "DD/Grass3", "Inno/Grass", "Inno/Mushrooms", "DD/Daisy2", "DD/PurpleFlower1", "Inno/Flowers", "Inno/Foliage" }
-- While the map is a blockout (plain ground, landmarks and gameplay only), no
-- small plants or props are scattered.
local BLOCKOUT = true

local function dress(center, radius, top, n, parent, list)
	if BLOCKOUT then
		return
	end
	list = list or DECOR
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Include
	rp.FilterDescendantsInstances = { root }
	for _ = 1, n do
		local a = rng:NextNumber(0, 2 * math.pi)
		local r = math.sqrt(rng:NextNumber()) * radius
		local p = center + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		local hit = workspace:Raycast(Vector3.new(p.X, top + 6, p.Z), Vector3.new(0, -9, 0), rp)
		if hit and math.abs(hit.Position.Y - top) < 2.5 and hit.Normal.Y > 0.7 then
			put(list[rng:NextInteger(1, #list)], hit.Position, { parent = parent, collide = false, scale = rng:NextNumber(0.9, 1.5), sink = 0.2 })
		end
	end
end

---------------------------------------------------------------------------
-- The map: one piece of land, the areas bordering each other
--
-- Each area has a seed point and a ground height. Every spot of land belongs
-- to the nearest seed (minus its bias, so some areas are bigger), and the
-- ground height blends between neighbouring areas, so where one area meets the
-- next the ground just slopes up or down: no gaps, paths or bridges between
-- them. Goo fills a few pools and the moat round the edge. The Vault Clearing
-- is walled in by a high ridge with a single gap: the gate.
-- (A sketch of it: forest-map-blockout.svg.)
---------------------------------------------------------------------------

local MAP = {
	{ name = "Landing Ledge", x = 0, z = 200, h = 10, bias = -10, color = rgb(214, 170, 90) },
	{ name = "The Roots", x = 150, z = 125, h = 4, bias = 10, color = rgb(120, 160, 120) },
	{ name = "Lantern Walk", x = -150, z = 110, h = 12, bias = 10, color = rgb(90, 140, 80) },
	{ name = "Mossy Crossing", x = 0, z = 30, h = 24, bias = 0, color = rgb(150, 190, 100) },
	{ name = "Cliffside", x = -165, z = -115, h = 23, bias = 15, color = rgb(160, 140, 130) },
	{ name = "Hollow Tree", x = 0, z = -165, h = 8, bias = -8, color = rgb(100, 150, 110) },
	{ name = "Mushroom Shelf", x = 150, z = -110, h = 22, bias = 5, color = rgb(170, 130, 190) },
	{ name = "Vault Clearing", x = 262, z = -28, h = 20, bias = -25, color = rgb(110, 140, 200), ring = 62, wall = 44, gate = Vector3.new(200, 0, -30) },
}
-- Goo pools: { x, z, radius } (the Lantern swamp, the Roots marsh and a few more).
local POOLS = { { -185, 95, 42 }, { 168, 138, 44 }, { 118, 168, 18 }, { 62, -205, 30 }, { -62, 86, 22 } }
-- No ground inside the Cliff Hollow (its own floor and goo pool are there).
local KEEP_OUT = { { -84, -160, 27 } }
-- Raised flat spots: { x, z, radius, height } (the apron in front of the Cliff
-- Hollow's door).
local RAISE = { { -84, -124, 12, 23 } }
-- Low lobes of land: { x, z, flat radius, slope length, height }. The land
-- reaches out to them and slopes down to a flat floor (the foot of the Shroom
-- Spiral, off the Mushroom Shelf).
local LOBES = { { 194, -228, 18, 56, 8 } }

local function onLand(x, z)
	local th = math.atan2(z, x)
	local k = 1 + 0.06 * math.sin(3 * th) + 0.04 * math.sin(7 * th + 1)
	local rz = if z > 0 then 268 else 250
	return (x / (305 * k)) ^ 2 + (z / (rz * k)) ^ 2 < 1
end

-- The area and ground height at (x, z), or nil off the land.
local function mapSample(x, z)
	local lobe, lobeD = nil, 0
	for _, l in ipairs(LOBES) do
		local d = math.sqrt((x - l[1]) ^ 2 + (z - l[2]) ^ 2)
		if d < l[3] + l[4] then
			lobe, lobeD = l, d
		end
	end
	if not lobe and not onLand(x, z) then
		return nil, 0
	end
	for _, k in ipairs(KEEP_OUT) do
		if math.sqrt((x - k[1]) ^ 2 + (z - k[2]) ^ 2) < k[3] then
			return nil, 0
		end
	end
	local ds, best, dmin = {}, 1, math.huge
	for i, a in ipairs(MAP) do
		ds[i] = math.sqrt((x - a.x) ^ 2 + (z - a.z) ^ 2) - a.bias
		if ds[i] < dmin then
			best, dmin = i, ds[i]
		end
	end
	local W, S = 0, 0
	for i, a in ipairs(MAP) do
		local w = math.exp(-(ds[i] - dmin) / 30)
		if w > 1e-3 then
			W += w
			S += w * a.h
		end
	end
	local h = S / W
	-- The Vault Clearing's wall: sheer, with one gap at the gate.
	local a = MAP[best]
	if a.ring then
		local d = math.sqrt((x - a.x) ^ 2 + (z - a.z) ^ 2)
		local ang = math.atan2(z - a.z, x - a.x)
		local g = math.atan2(a.gate.Z - a.z, a.gate.X - a.x)
		local da = math.abs((ang - g + math.pi) % (2 * math.pi) - math.pi)
		if d > a.ring and da > 0.22 then
			return a, a.wall
		end
	end
	for _, r in ipairs(RAISE) do
		if math.sqrt((x - r[1]) ^ 2 + (z - r[2]) ^ 2) < r[3] then
			h = math.max(h, r[4])
		end
	end
	if lobe then
		local t = math.clamp((lobeD - lobe[3]) / lobe[4], 0, 1)
		h = lobe[5] + (h - lobe[5]) * t
	end
	for _, p in ipairs(POOLS) do
		local d = math.sqrt((x - p[1]) ^ 2 + (z - p[2]) ^ 2)
		if d < p[3] then
			h = math.min(h, if d < p[3] - 14 then 0 else h * (d - (p[3] - 14)) / 14)
		end
	end
	return MAP[best], math.floor(h + 0.5)
end

-- The ground: 8-stud columns, each row merged into runs of the same area and
-- height, coloured by area. Their tops sit 0.4 below the height so the islands
-- and decks built on them show cleanly.
function M.ground()
	setup(false)
	local f = area("Ground")
	local S = 8
	local rows = 0
	for z = -264, 272, S do
		local runX, runA, runH = nil, nil, nil
		local function flush(xEnd)
			if runA and runH > GOO_TOP then
				local top = runH - 0.4
				local bottom = -10
				part({
					Name = runA.name,
					Size = Vector3.new(xEnd - runX, top - bottom, S),
					Position = Vector3.new((runX + xEnd) / 2, (top + bottom) / 2, z + S / 2),
					Color = runA.color,
					Material = Enum.Material.SmoothPlastic,
					Parent = f,
				})
			end
		end
		for x = -312, 312, S do
			local a, h = mapSample(x + S / 2, z + S / 2)
			if a ~= runA or h ~= runH then
				flush(x)
				runX, runA, runH = x, a, h
			end
		end
		flush(312 + S)
		rows += 1
		if rows % 6 == 0 then
			task.wait()
		end
	end
end

-- A sloping ramp of earth from `a` up to `b` (both points on top surfaces).
local function ramp(a, b, width, parent)
	local mid = (a + b) / 2
	local len = (b - a).Magnitude
	return part({ Name = "Ramp", Size = Vector3.new(width, 2, len + 2), CFrame = CFrame.lookAt(mid, b) * CFrame.new(0, -1, 0), Color = C.earth, Parent = parent })
end

---------------------------------------------------------------------------
-- The goo and the forest floor under it
---------------------------------------------------------------------------

function M.goo()
	setup(true)
	local f = area("Goo")
	part({ Name = "ForestFloor", Size = Vector3.new(1400, 4, 1400), Position = Vector3.new(0, -14, 0), Color = C.earth, Parent = f })
	local goo = part({
		Name = "GlitchGoo",
		Size = Vector3.new(1400, 12, 1400),
		Position = Vector3.new(0, GOO_TOP - 6, 0),
		Color = C.goo,
		Material = Enum.Material.SmoothPlastic,
		Reflectance = 0.05,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Parent = f,
	})
	goo:SetAttribute("Top", GOO_TOP)
	CollectionService:AddTag(goo, "SoSGoo")
	-- Slow glitchy bubbles drifting up from the goo.
	for i = 1, 12 do
		local a = i / 12 * 2 * math.pi
		local r = rng:NextNumber(60, 260)
		local b = part({ Name = "Bubbles", Size = Vector3.new(80, 1, 80), Position = Vector3.new(math.cos(a) * r, GOO_TOP + 0.3, math.sin(a) * r), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, Parent = f })
		local pe = Instance.new("ParticleEmitter")
		pe.Color = ColorSequence.new(C.gooGlow)
		pe.LightEmission = 0.4
		pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(0.5, 0.8), NumberSequenceKeypoint.new(1, 0) })
		pe.Transparency = NumberSequence.new(0.3, 1)
		pe.Lifetime = NumberRange.new(1.5, 3)
		pe.Rate = 3
		pe.Speed = NumberRange.new(1, 2.5)
		pe.EmissionDirection = Enum.NormalId.Top
		pe.Parent = b
	end
end

---------------------------------------------------------------------------
-- Mossy Crossing (centre, middle height): where the paths meet
---------------------------------------------------------------------------

local CLEARING_TOP = 24

function M.crossing()
	setup(false)
	local f = area("Mossy Crossing")
	island(0, 0, CLEARING_TOP, 110, f, C.sage, 10)
	for k = 1, 6 do
		local a = k / 6 * 2 * math.pi + 0.2
		island(math.cos(a) * 42, math.sin(a) * 42, CLEARING_TOP, 74, f, C.sage)
	end
	-- Lower slopes around the crossing.
	for k = 1, 4 do
		local a = k / 4 * 2 * math.pi + 0.7
		island(math.cos(a) * 78, math.sin(a) * 78, CLEARING_TOP - 8, 50, f, C.moss)
	end
	checkpoint("Mossy Crossing", Vector3.new(18, CLEARING_TOP, 30), f)
	-- A big old tree for shade where the paths meet.
	giantTree(-14, -18, 9, 70, 46, f, { leaf = C.moss, puffs = true, name = "CrossingTree" })
	for _, t in ipairs({ { 40, -36, "DD/BirchTree1" }, { -38, 38, "DD/RoundTree" }, { 46, 34, "DD/BushyTree" }, { -40, -40, "Inno/Tree 1" } }) do
		put(t[3], Vector3.new(t[1], CLEARING_TOP, t[2]), { parent = f, scale = 0.9, sink = 0.6 })
	end
	dress(Vector3.zero, 60, CLEARING_TOP, 70, f)
end

---------------------------------------------------------------------------
-- Vault Clearing (the east edge, hidden): a misty glade behind a gate of dark
-- trunks, with the Vault in a ring of old rune stones
---------------------------------------------------------------------------

local VAULT = { x = 262, z = -30, top = 20 }

function M.vaultClearing()
	setup(false)
	local f = area("Vault Clearing")
	local V = Vector3.new(VAULT.x, VAULT.top, VAULT.z)
	island(V.X, V.Z, VAULT.top, 96, f, C.moss, 25)
	for k = 1, 5 do
		local a = k / 5 * 2 * math.pi + 0.4
		island(V.X + math.cos(a) * 34, V.Z + math.sin(a) * 34, VAULT.top, 60, f, C.deep)
	end
	marker("Vault", CFrame.lookAt(V, V + Vector3.new(-1, 0, 0)))

	-- The way in: a narrow gate between two huge dark trunks, at the end of the
	-- bank from the Mushroom Shelf (M.links).
	local gateX = 200
	island(gateX, VAULT.z, VAULT.top, 26, f, C.deep)
	for side = -1, 1, 2 do
		giantTree(gateX + 4, VAULT.z + side * 22, 26, 150, 70, f, { leaf = C.deep, canopySolid = false, trunkColor = C.bark, name = "GateTrunk" })
	end
	checkpoint("Vault Clearing", Vector3.new(gateX - 4, VAULT.top, VAULT.z + 6), f)
	hangingLantern(Vector3.new(gateX - 6, VAULT.top + 18, VAULT.z - 6), VAULT.top + 7, f)

	-- A ring of tall dark trunks hides the glade from the rest of the forest.
	for k = 1, 9 do
		local a = k / 9 * 2 * math.pi + math.pi / 9
		local p = V + Vector3.new(math.cos(a), 0, math.sin(a)) * 74
		if math.abs(math.atan2(p.Z - V.Z, p.X - V.X)) < math.pi - 0.55 then -- the side toward the gate (west) stays open
			-- Low, wide canopies lean over the glade and keep it in soft shade.
			giantTree(p.X, p.Z, rng:NextNumber(16, 24), rng:NextNumber(78, 96), rng:NextNumber(84, 100), f, { leaf = C.deep, canopySolid = false, trunkColor = C.bark, puffs = true })
		end
	end

	-- Old rune stones around the Vault, with softly glowing runes.
	for k = 1, 6 do
		local a = (k + 0.5) / 6 * 2 * math.pi
		local p = V + Vector3.new(math.cos(a) * 30, 0, math.sin(a) * 30)
		local stone, top = put("DD/CanyonRock3", p, { parent = f, scale = 0.42, sink = 0.5 })
		for _, q in ipairs(partsOf(stone)) do
			q.Color = if q.Position.Y > top - 1.5 then C.rockTop else C.rock
		end
		local toV = Vector3.new(V.X - p.X, 0, V.Z - p.Z).Unit
		local rune = part({ Name = "Rune", Size = Vector3.new(1.6, 2.4, 0.3), CFrame = CFrame.lookAt(p + toV * 3.4 + Vector3.new(0, (top - VAULT.top) * 0.55, 0), p + toV * 10 + Vector3.new(0, (top - VAULT.top) * 0.55, 0)), Color = C.crystal, Material = Enum.Material.Neon, CanCollide = false, CanQuery = false, Parent = stone })
		light(rune, C.crystal, 10, 0.5)
	end

	-- Capsule 9 (Peekaboo, the Peeper's hiding place later): inside a hollow log.
	local logP = V + Vector3.new(-14, 0, 34)
	put("DD/Log", logP, { parent = f, scale = 1.4, yaw = 60, collide = true })
	capsule(9, logP + Vector3.new(0, 0.5, 0))
	put("DD/Bush1", logP + Vector3.new(6, 0, 7), { parent = f, collide = false, scale = 1.2 })

	-- Glowing mushrooms, ferns, fireflies and low mist.
	for k = 1, 14 do
		local a = rng:NextNumber(0, 2 * math.pi)
		local r = rng:NextNumber(14, 44)
		local p = V + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		local g = mesh("DD/Mushroom1/Cap", Vector3.new(2.4, 1, 2.4), CFrame.new(p + Vector3.new(0, 0.9, 0)), if k % 2 == 0 then C.crystal else C.lavender, f, "GlowCap")
		g.Material = Enum.Material.Neon
		g.CanCollide = false
		part({ Name = "Stem", Size = Vector3.new(0.5, 1, 0.5), CFrame = CFrame.new(p + Vector3.new(0, 0.4, 0)), Color = C.cream, CanCollide = false, CanQuery = false, Parent = g })
	end
	dress(V, 44, VAULT.top, 50, f, { "DD/Fern1", "DD/Fern2", "DD/TallFern1", "DD/Grass1", "Inno/Foliage" })
	local air = part({ Name = "GladeAir", Size = Vector3.new(90, 6, 90), Position = V + Vector3.new(0, 3, 0), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, Parent = f })
	local flies = Instance.new("ParticleEmitter")
	flies.Name = "Fireflies"
	flies.Color = ColorSequence.new(rgb(220, 255, 190))
	flies.LightEmission = 1
	flies.Size = NumberSequence.new(0.22)
	flies.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0), NumberSequenceKeypoint.new(0.7, 0), NumberSequenceKeypoint.new(1, 1) })
	flies.Lifetime = NumberRange.new(4, 7)
	flies.Rate = 14
	flies.Speed = NumberRange.new(0.5, 1.5)
	flies.SpreadAngle = Vector2.new(180, 180)
	flies.Parent = air
	local mist = Instance.new("ParticleEmitter")
	mist.Name = "Mist"
	mist.Color = ColorSequence.new(rgb(214, 208, 232))
	mist.Size = NumberSequence.new(14)
	mist.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0.82), NumberSequenceKeypoint.new(1, 1) })
	mist.Lifetime = NumberRange.new(8, 12)
	mist.Rate = 3
	mist.Speed = NumberRange.new(0.3, 0.8)
	mist.SpreadAngle = Vector2.new(180, 10)
	mist.Parent = air

	-- The Root Tunnels' burrow pops out here: a secret way in.
	local outP = V + Vector3.new(16, 0, -36)
	put("DD/Rock3", outP + Vector3.new(4, 0, 4), { parent = f, scale = 0.6, name = "Burrow" })
	part({ Name = "BurrowHole", Size = Vector3.new(5, 0.3, 5), CFrame = CFrame.new(outP + Vector3.new(0, 0.1, 0)), Color = C.dark, CanCollide = false, Parent = f })
	arrival("TunnelOut", outP + Vector3.new(-5, 0, 0), V)
end

---------------------------------------------------------------------------
-- Landing Ledge (south, low): spawn, the spaceship, capsule 1
---------------------------------------------------------------------------

local function spaceship(base, facing, parent)
	local m = folder("Spaceship", parent)
	local cf = CFrame.lookAt(base, base + facing)
	local body = cf * CFrame.new(0, 9, 0)
	part({ Name = "Hull", Size = Vector3.new(14, 7, 24), CFrame = body, Color = C.cream, Parent = m })
	part({ Class = "WedgePart", Name = "Nose", Size = Vector3.new(14, 7, 8), CFrame = body * CFrame.new(0, 0, -16) * CFrame.Angles(0, math.pi, 0), Color = C.cream, Parent = m })
	part({ Name = "Stripe", Size = Vector3.new(14.2, 1.4, 24.2), CFrame = body * CFrame.new(0, -1, 0), Color = C.navy, Parent = m })
	part({ Name = "Cockpit", Size = Vector3.new(9, 3, 8), CFrame = body * CFrame.new(0, 4.6, -6), Color = C.crystal, Material = Enum.Material.Glass, Transparency = 0.25, Parent = m })
	for side = -1, 1, 2 do
		part({ Class = "WedgePart", Name = "Wing", Size = Vector3.new(1.2, 4, 12), CFrame = body * CFrame.new(side * 9, -1.5, 5) * CFrame.Angles(0, 0, math.rad(side * 70)), Color = C.navy, Parent = m })
		part({ Class = "WedgePart", Name = "Fin", Size = Vector3.new(1, 6, 7), CFrame = body * CFrame.new(side * 4, 6, 9), Color = C.navy, Parent = m })
	end
	local legs = {}
	for sx = -1, 1, 2 do
		for sz = -1, 1, 2 do
			local top = body * CFrame.new(sx * 5.5, -3.5, sz * 8)
			local foot = cf * CFrame.new(sx * 7.5, 0.3, sz * 10.5)
			local mid = (top.Position + foot.Position) / 2
			part({ Name = "Leg", Size = Vector3.new(1, 1, (top.Position - foot.Position).Magnitude), CFrame = CFrame.lookAt(mid, foot.Position), Color = C.navy, Parent = m })
			part({ Name = "Foot", Size = Vector3.new(2.6, 0.6, 2.6), CFrame = foot, Color = C.rock, Parent = m })
			table.insert(legs, foot.Position)
		end
	end
	local glow = part({ Name = "Engine", Size = Vector3.new(6, 4, 0.6), CFrame = body * CFrame.new(0, 0, 12.3), Color = C.lamp, Material = Enum.Material.Neon, Parent = m })
	light(glow, C.lamp, 14, 0.8)
	return m, legs
end

function M.landing()
	setup(false)
	local f = area("Landing Ledge")
	local L = Vector3.new(0, 10, 205)
	island(L.X, L.Z, 10, 86, f, C.sage, 0)
	island(L.X - 34, L.Z + 26, 10, 60, f, C.sage)
	island(L.X + 34, L.Z + 26, 10, 60, f, C.sage)
	island(L.X, L.Z + 40, 13, 50, f, C.moss)
	local toVault = Vector3.new(0, 0, -1)
	local spawnPos = L + Vector3.new(0, 0, -12)
	marker("Spawn", CFrame.lookAt(spawnPos, spawnPos + toVault))
	local sl = Instance.new("SpawnLocation")
	sl.Name = "SoSSpawn"
	sl.Anchored = true
	sl.Size = Vector3.new(8, 1, 8)
	sl.CFrame = CFrame.new(spawnPos - Vector3.new(0, 0.45, 0))
	sl.Transparency = 1
	sl.CanCollide = false
	sl.CanQuery = false
	sl.Neutral = true
	sl.Duration = 0
	sl.Parent = f
	local _, legs = spaceship(L + Vector3.new(16, 0, 24), Vector3.new(-1, 0, -0.4).Unit, f)
	-- Capsule 1: rolled under a landing leg.
	local leg = legs[1]
	capsule(1, Vector3.new(leg.X, 10, leg.Z) + (Vector3.new(L.X, 0, L.Z) - Vector3.new(leg.X, 0, leg.Z)).Unit * -1.5)
	checkpoint("Landing Ledge", L + Vector3.new(-18, 0, -6), f)
	put("Inno/Crate", L + Vector3.new(-26, 0, 16), { parent = f })
	put("Crates/Low poly crate", L + Vector3.new(-30, 0, 20), { parent = f })
	put("Inno/Bags", L + Vector3.new(-22, 0, 22), { parent = f })
	for _, t in ipairs({ { -36, 30, "DD/PineTree1" }, { 38, 36, "DD/FirTree1" }, { -42, 4, "DD/BirchTree2" } }) do
		put(t[3], L + Vector3.new(t[1], 0, t[2]), { parent = f, scale = 1.1, sink = 0.6 })
	end
	dress(L, 42, 10, 50, f)
end

---------------------------------------------------------------------------
-- The Roots (south-east, lowest): root islands, the clean spring (capsule 2),
-- the vines over the Root Tunnels door
---------------------------------------------------------------------------

function M.roots()
	setup(false)
	local f = area("The Roots")
	-- From the Landing Ledge's east side, the easiest hops.
	local islands = {
		{ 52, 196, 7, 22 }, { 70, 178, 6, 18 }, { 90, 164, 5, 20 }, { 108, 146, 6, 18 },
		{ 92, 126, 5, 22 }, { 124, 122, 6, 20 }, { 140, 100, 5, 24 }, { 118, 86, 6, 18 },
		{ 134, 132, 6, 14 }, { 140, 80, 5, 14 },
	}
	for _, s in ipairs(islands) do
		island(s[1], s[2], s[3], s[4], f, C.moss)
	end
	checkpoint("The Roots", Vector3.new(52, 7, 196), f)
	-- The clean spring: a wide gap (about 14 studs) teaches the double jump.
	local sp = Vector3.new(172, 7, 136)
	island(sp.X, sp.Z, 7, 36, f, C.sage)
	part({ Name = "Spring", Size = Vector3.new(14, 0.4, 12), CFrame = CFrame.new(sp.X + 4, 7.15, sp.Z + 2) * CFrame.Angles(0, 0.4, 0), Color = C.spring, Material = Enum.Material.Glass, Transparency = 0.2, CanCollide = false, Parent = f })
	for k = 1, 5 do
		local a = k / 5 * 2 * math.pi
		put("DD/Rock" .. ((k % 4) + 1), sp + Vector3.new(4 + math.cos(a) * 8, 0, 2 + math.sin(a) * 7), { parent = f, scale = 0.35, collide = false })
	end
	capsule(2, sp + Vector3.new(-6, 0, -6))
	put("DD/TallFern1", sp + Vector3.new(-10, 0, 8), { parent = f, collide = false })
	dress(sp, 14, 7, 14, f)

	-- Root Hill: the Root Tunnels' way in. A big hill of earth and stone
	-- bound up in giant roots, with a dark cave mouth curtained by vines. The
	-- tunnels run under the goo from here to the burrow in the Vault Clearing;
	-- cracks along the way breathe out a faint glow.
	local tr = Vector3.new(150, 6, 62)
	local hill = folder("Root Hill", f)
	island(tr.X, tr.Z, 6, 30, f, C.moss)
	local H = Vector3.new(tr.X + 32, 0, tr.Z - 14) -- the hill's middle, behind the mouth
	island(H.X, H.Z, 16, 46, hill, C.moss)
	island(H.X + 8, H.Z - 6, 27, 34, hill, C.deep)
	island(H.X + 14, H.Z - 10, 36, 22, hill, C.moss)
	-- Giant roots arching over the hill and down into the goo.
	for k = 1, 6 do
		local a = k / 6 * 2 * math.pi + 0.4
		local out = Vector3.new(math.cos(a), 0, math.sin(a))
		local from = Vector3.new(H.X + 10, 38, H.Z - 8)
		local to = Vector3.new(H.X + 10, GOO_TOP, H.Z - 8) + out * 42
		local mid = (from + to) / 2 + Vector3.new(0, 6, 0)
		mesh("DD/Log/Log", Vector3.new(6, 5, (to - from).Magnitude + 4), CFrame.lookAt(mid, to), C.bark, hill, "GiantRoot")
	end
	put("DD/PineTree1", Vector3.new(H.X + 14, 36, H.Z - 10), { parent = hill, scale = 1.4, sink = 0.5 })
	-- The cave mouth faces the islands; a short dark passage runs into the hill
	-- before the tunnels proper.
	local face = Vector3.new(-1, 0, 0.3).Unit
	local right = Vector3.new(face.Z, 0, -face.X)
	local mouth = tr + Vector3.new(-2, 0, -1)
	local into = -face
	local cave = folder("CaveMouth", hill)
	local depth = 9
	local cf = CFrame.lookAt(mouth + into * (depth / 2), mouth + into * depth)
	part({ Name = "Floor", Size = Vector3.new(10, 2, depth), CFrame = cf * CFrame.new(0, -1, 0), Color = C.earth, Parent = cave })
	part({ Name = "Roof", Size = Vector3.new(14, 3, depth + 2), CFrame = cf * CFrame.new(0, 11.5, 0), Color = C.earth, Parent = cave })
	for side = -1, 1, 2 do
		part({ Name = "Wall", Size = Vector3.new(3, 12, depth), CFrame = cf * CFrame.new(side * 6.5, 5, 0), Color = C.rock:Lerp(C.dark, 0.3), Parent = cave })
	end
	part({ Name = "Dark", Size = Vector3.new(10, 10, 1), CFrame = cf * CFrame.new(0, 5, -depth / 2 + 0.5), Color = C.dark, Material = Enum.Material.SmoothPlastic, Parent = cave })
	-- Boulders bank up both sides of the passage into the hill.
	for side = -1, 1, 2 do
		put("DD/Boulder1", mouth + into * 5 + right * side * 13, { parent = cave, scale = 2.2, sink = 1 })
	end
	-- Arching roots round the mouth, and vines hanging across it.
	for side = -1, 1, 2 do
		local p = mouth + right * side * 7 + Vector3.new(0, 6, 0)
		mesh("DD/Log/Log", Vector3.new(4, 3.5, 16), CFrame.lookAt(p, p + Vector3.new(0, 1, 0) - right * side * 0.35), C.bark, cave, "ArchRoot")
	end
	part({ Name = "Lintel", Size = Vector3.new(18, 4, 5), CFrame = CFrame.lookAt(mouth + Vector3.new(0, 12, 0), mouth + Vector3.new(0, 12, 0) + face), Color = C.bark, Parent = cave })
	for k = -2, 2 do
		local p = mouth + right * (k * 1.8) + face * 0.5
		put("DD/Kelp1", Vector3.new(p.X, mouth.Y + 1, p.Z), { parent = cave, scale = 0.6, collide = false, yaw = 0 })
	end
	local cool = part({ Name = "Glow", Size = Vector3.new(1, 1, 1), CFrame = cf * CFrame.new(0, 4, -depth / 2 + 2), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, Parent = cave })
	light(cool, C.crystal, 14, 0.5)
	darkVolume(cf * CFrame.new(0, 5, 0), Vector3.new(10, 11, depth), cave)
	doorPad(cf * CFrame.new(0, 4, -depth / 2 + 3), Vector3.new(10, 8, 2), "TunnelIn", cave)
	-- Glowing cracks above the tunnels, on little root islets toward the Vault
	-- Clearing's burrow. Each sits only where nothing else stands.
	local check = OverlapParams.new()
	check.FilterType = Enum.RaycastFilterType.Exclude
	check.FilterDescendantsInstances = { root:FindFirstChild("Goo"), root:FindFirstChild("Ambience") }
	for i, p in ipairs({ Vector3.new(206, 0, 74), Vector3.new(226, 0, 46), Vector3.new(240, 0, 20) }) do
		local t = i * 0.4
		local hits = workspace:GetPartBoundsInBox(CFrame.new(p.X, 30, p.Z), Vector3.new(24, 50, 24), check)
		if #hits == 0 then
			island(p.X, p.Z, 6, 16, hill, C.deep)
			local crack = part({ Name = "Crack", Size = Vector3.new(5, 0.3, 1.6), CFrame = CFrame.new(p.X, 6.1, p.Z) * CFrame.Angles(0, t * 9, 0), Color = C.crystal, Material = Enum.Material.Neon, Transparency = 0.3, CanCollide = false, CanQuery = false, Parent = hill })
			light(crack, C.crystal, 12, 0.6)
			local root2 = Vector3.new(p.X, 6, p.Z)
			mesh("DD/Log/Log", Vector3.new(3, 2.5, 14), CFrame.lookAt(root2 + Vector3.new(3, 0.5, 0), root2 + Vector3.new(10, -3, 4)), C.bark, hill, "Root")
		end
	end

	for _, p in ipairs({ { 80, 150 }, { 130, 160 }, { 60, 120 }, { 160, 100 }, { 100, 100 } }) do
		giantTree(p[1], p[2], rng:NextNumber(6, 9), rng:NextNumber(46, 62), rng:NextNumber(24, 34), f, { leaf = C.sage, canopySolid = false })
	end
	for _, s in ipairs(islands) do
		dress(Vector3.new(s[1], 0, s[2]), s[4] * 0.35, s[3], 6, f)
	end
end

---------------------------------------------------------------------------
-- Lantern Walk (west, middle): rope bridges between giant trunks, capsule 3
---------------------------------------------------------------------------

function M.lanternWalk()
	setup(false)
	local f = area("Lantern Walk")
	local T = {
		{ x = -112, z = 150, top = 22, w = 16, canopy = 74 },
		{ x = -168, z = 86, top = 28, w = 18, canopy = 86 },
		{ x = -118, z = 16, top = 32, w = 16, canopy = 80 },
	}
	for _, t in ipairs(T) do
		giantTree(t.x, t.z, t.w, t.canopy, 58, f, { leaf = C.deep, puffs = true })
		deck(t.x, t.z, t.top, 34, f)
	end
	-- Ramps of earth up from the ground to the first deck (from the Landing's
	-- side) and to the third (from the Mossy Crossing's side).
	for _, r in ipairs({ { 1, Vector3.new(0, 0, 200) }, { 3, Vector3.new(0, 0, 16) } }) do
		local t = T[r[1]]
		local d = Vector3.new(r[2].X - t.x, 0, r[2].Z - t.z).Unit
		local top = Vector3.new(t.x, t.top, t.z) + d * 16
		local probe = top + d * 30
		local _, gh0 = mapSample(probe.X, probe.Z)
		local foot = top + d * math.max(20, (t.top - gh0) * 2.8)
		local _, gh = mapSample(foot.X, foot.Z)
		ramp(Vector3.new(foot.X, gh, foot.Z), top, 10, f)
	end
	checkpoint("Lantern Walk", Vector3.new(T[1].x + 10, T[1].top, T[1].z + 6), f)
	local function edge(t, toward)
		local c = Vector3.new(t.x, t.top, t.z)
		local d = Vector3.new(toward.X - t.x, 0, toward.Z - t.z).Unit
		return c + d * 16
	end
	local p1 = Vector3.new(T[1].x, 0, T[1].z)
	local p2 = Vector3.new(T[2].x, 0, T[2].z)
	local p3 = Vector3.new(T[3].x, 0, T[3].z)
	bridge(edge(T[1], p2), edge(T[2], p1), 5, f)
	local a23, b23 = edge(T[2], p3), edge(T[3], p2)
	bridge(a23, b23, 5, f)

	-- Capsule 3: caught on a hanging lantern in mid-air beside the second
	-- bridge. Dash off the bridge to grab it; a stump below catches a miss.
	local mid = (a23 + b23) / 2
	local d = (b23 - a23)
	local side = Vector3.new(d.Unit.Z, 0, -d.Unit.X)
	local lp = mid + side * 13
	hangingLantern(Vector3.new(lp.X, lp.Y + 26, lp.Z), lp.Y + 1, f)
	part({ Name = "Branch", Size = Vector3.new(2, 2, 30), CFrame = CFrame.lookAt(Vector3.new(lp.X, lp.Y + 26, lp.Z), Vector3.new(T[2].x, lp.Y + 26, T[2].z)) * CFrame.new(0, 0, -14), Color = C.bark, Parent = f })
	capsule(3, lp - Vector3.new(0, 3, 0) + Vector3.new(0, -1, 0))
	stump(lp.X + side.X * 6, lp.Z + side.Z * 6, lp.Y - 12, 9, f)

	-- Lanterns along the walk.
	for _, t in ipairs(T) do
		for k = 1, 2 do
			local a = k * math.pi + 0.6
			local p = Vector3.new(t.x + math.cos(a) * 15, 0, t.z + math.sin(a) * 15)
			hangingLantern(Vector3.new(p.X, t.top + 16, p.Z), t.top + 6, f)
		end
		dress(Vector3.new(t.x, 0, t.z), 14, t.top, 10, f, { "Inno/Bags", "Inno/Barrel", "DD/Fern1", "Inno/Mushrooms" })
	end
end

---------------------------------------------------------------------------
-- Mushroom Shelf (north-east): shelves spiralling up a trunk, the Fuzzling camp
---------------------------------------------------------------------------

local MUSH = { x = 150, z = -112, w = 34, canopyTop = 118, canopyW = 86 }

function M.mushroomShelf()
	setup(false)
	local f = area("Mushroom Shelf")
	local c = Vector3.new(MUSH.x, 0, MUSH.z)
	giantTree(MUSH.x, MUSH.z, MUSH.w, MUSH.canopyTop, MUSH.canopyW, f, { leaf = C.moss, puffs = true, name = "ShelfTrunk" })

	-- The first, wide shelf faces the middle of the forest.
	local toVault = (Vector3.zero - c).Unit
	local ang0 = math.atan2(toVault.Z, toVault.X)
	local R = MUSH.w / 2 + 7
	local firstCap, firstP = shelf(c, ang0, R + 4, 26, 24, f, C.lavender)
	checkpoint("Mushroom Shelf", Vector3.new(firstP.X, 26, firstP.Z) + toVault * 3, f)

	-- The spiral: about 6 studs between shelves and 6 up each time.
	local y = 26
	local ang = ang0
	local k = 0
	local campPlaced = false
	while y < MUSH.canopyTop - 4 do
		k += 1
		-- Near the top the shelves swing out past the canopy's edge.
		local r = if y > MUSH.canopyTop - 42 then MUSH.canopyW / 2 + 5 else R
		ang += (14 + 6) / r
		y += 6
		local wide = not campPlaced and y >= 56
		local w = if wide then 28 else 14
		local cap, p = shelf(c, ang, r + (if wide then 8 else 0), y, w, f, if k % 2 == 0 then C.plum else C.lavender)
		if wide then
			campPlaced = true
			-- The Fuzzling camp: capsule 4, hugged by Fuzzlings.
			local cp = Vector3.new(p.X, y, p.Z)
			capsule(4, cp)
			local camp = folder("FuzzlingCamp", f)
			for i = 0, 4 do
				local a2 = i / 5 * 2 * math.pi + 0.3
				local around = Vector3.new(math.cos(a2), 0, math.sin(a2))
				local fz = put("DD/Bush1", cp + around * 3.6, { parent = camp, scale = 0.36, collide = false, tint = { Bush1 = C.cream }, name = "Fuzzling" })
				local _, mx = aabb(fz)
				for s = -1, 1, 2 do
					local e = cp + around * 2.6 + Vector3.new(around.Z, 0, -around.X) * s * 0.6
					part({ Name = "Eye", Shape = Enum.PartType.Ball, Size = Vector3.new(0.4, 0.4, 0.4), Position = Vector3.new(e.X, mx.Y - 0.6, e.Z), Color = C.navy, CanCollide = false, CanQuery = false, Parent = fz })
				end
			end
			put("Inno/Campfire", cp + Vector3.new(cp.X - c.X, 0, cp.Z - c.Z).Unit * 7, { parent = camp })
			local outward = Vector3.new(cp.X - c.X, 0, cp.Z - c.Z).Unit
			checkpoint("Fuzzling Camp", cp + Vector3.new(outward.Z, 0, -outward.X) * 8, f)
		end
		if k % 4 == 0 then
			local lp = c + Vector3.new(math.cos(ang), 0, math.sin(ang)) * (r + 3)
			hangingLantern(Vector3.new(lp.X, y + 14, lp.Z), y + 7, f)
		end
		task.wait()
	end
	-- Glowing mushrooms on the trunk.
	for i = 1, 10 do
		local a = rng:NextNumber(0, 2 * math.pi)
		local yy = rng:NextNumber(10, 100)
		local p = c + Vector3.new(math.cos(a), 0, math.sin(a)) * (MUSH.w / 2)
		local m = mesh("DD/Mushroom1/Cap", Vector3.new(3, 1, 3), CFrame.new(p.X, yy, p.Z), C.crystal, f, "GlowCap")
		m.Material = Enum.Material.Neon
		m.CanCollide = false
	end
end

---------------------------------------------------------------------------
-- Cliffside (north-west): stone terraces, the Rock door, the chimney (capsule 8)
---------------------------------------------------------------------------

function M.cliffside()
	setup(false)
	local f = area("Cliffside")
	-- Terraces stepping up away from the clearing.
	local terraces = {
		{ x = -96, z = -78, top = 24, w = 40 },
		{ x = -126, z = -110, top = 24, w = 36 },
		{ x = -156, z = -84, top = 40, w = 34 },
		{ x = -170, z = -130, top = 56, w = 34 },
		{ x = -140, z = -168, top = 72, w = 32 },
		{ x = -188, z = -176, top = 88, w = 34 },
	}
	for _, t in ipairs(terraces) do
		pillar(t.x, t.z, t.top, t.w, f)
		task.wait()
	end
	checkpoint("Cliffside", Vector3.new(-96, 24, -70), f)
	-- Ledges between the terraces (gaps about 6, rises about 5 to 6).
	local function ledges(a, b, count, parent)
		for i = 1, count do
			local t = i / (count + 1)
			local p = Vector3.new(a.x, a.top, a.z):Lerp(Vector3.new(b.x, b.top, b.z), t)
			pillar(p.X + rng:NextNumber(-3, 3), p.Z + rng:NextNumber(-3, 3), math.floor(p.Y), 11, parent)
		end
	end
	ledges(terraces[2], terraces[3], 2, f)
	ledges(terraces[3], terraces[4], 2, f)
	ledges(terraces[4], terraces[5], 2, f)
	ledges(terraces[5], terraces[6], 2, f)
	checkpoint("Cliffside Heights", Vector3.new(terraces[4].x, terraces[4].top, terraces[4].z), f)
	-- Wind: a little breeze lifts you from the top terrace for the view.
	put("DD/PineTree2", Vector3.new(terraces[6].x - 8, terraces[6].top, terraces[6].z - 6), { parent = f, scale = 1.2, sink = 0.5 })

	-- The chimney: two trunks close together on terrace 3. Wall-bounce up the
	-- 8-stud gap to a nook on top, where capsule 8 waits.
	local t3 = terraces[3]
	local base = Vector3.new(t3.x - 4, t3.top, t3.z + 4)
	local axis = Vector3.new(1, 0, 0)
	local nookY = t3.top + 34
	for side = -1, 1, 2 do
		local p = base + axis * side * 9
		local h = nookY - t3.top + 2
		mesh("ForestTiles/Tree/TreeTrunk", Vector3.new(10, h, 10), CFrame.new(p.X, t3.top + h / 2 - 1, p.Z), C.trunk, f, "ChimneyTrunk")
		-- A flat bark face toward the gap, so each bounce goes straight across
		-- (a round trunk would push you out sideways).
		local q = base + axis * side * 5
		part({ Name = "ChimneyWall", Size = Vector3.new(2, h, 10), CFrame = CFrame.new(q.X, t3.top + h / 2 - 1, q.Z), Color = C.bark, Parent = f })
	end
	-- The nook sits on top of the left trunk, leaving the chimney's top open.
	local nook = base - axis * 10
	part({ Name = "Nook", Size = Vector3.new(14, 1.4, 14), CFrame = CFrame.new(nook.X, nookY + 0.3, nook.Z), Color = C.plank, Parent = f })
	put("DD/Bush2", Vector3.new(nook.X - 4, nookY + 1, nook.Z + 4), { parent = f, collide = false, scale = 0.6 })
	capsule(8, Vector3.new(nook.X - 1, nookY + 1, nook.Z - 2))

	-- Boulders, pines and ferns on the terraces.
	for _, t in ipairs(terraces) do
		dress(Vector3.new(t.x, 0, t.z), t.w * 0.35, t.top, 8, f, { "DD/Fern2", "DD/Grass1", "Inno/Rocks", "DD/Rock2" })
	end
end

-- A pool of Glitch Goo inside a room (tagged like the goo sea).
local function gooPit(cf, size, parent)
	local g = part({ Name = "GooPit", Size = size, CFrame = cf, Color = C.goo, Material = Enum.Material.SmoothPlastic, CanCollide = false, CanQuery = false, CanTouch = false, Parent = parent })
	g:SetAttribute("Top", cf.Y + size.Y / 2)
	CollectionService:AddTag(g, "SoSGoo")
	return g
end

local function crystalLight(pos, parent, s)
	local cr = put("Maps/Snow Map/Model", pos, { parent = parent, scale = s or 0.05, collide = false, name = "Crystal" })
	for _, q in ipairs(partsOf(cr)) do
		q.Material = Enum.Material.Glass
		q.Transparency = 0.1
		q.Color = C.crystal
	end
	light(partsOf(cr)[1], C.crystal, 22, 1.2)
end

---------------------------------------------------------------------------
-- The Hollow Tree (north, the biggest trunk) and The Canopy (highest)
---------------------------------------------------------------------------

local HOLLOW = { x = 0, z = -196, w = 56, canopyTop = 140, canopyW = 130 }

function M.hollowTree()
	setup(false)
	local f = area("Hollow Tree")
	local c = Vector3.new(HOLLOW.x, 0, HOLLOW.z)
	local R = HOLLOW.w / 2
	local IN = R - 4
	local SIDES = 20
	local floorY = 8
	local top = HOLLOW.canopyTop
	local isl = Vector3.new(0, 8, -152)
	island(isl.X, isl.Z, 8, 44, f, C.moss)
	checkpoint("Hollow Tree", isl + Vector3.new(12, 0, 4), f)

	-- Inside the Hollow Tree: the trunk really is hollow. Walk in through the gap
	-- in the roots, then climb fungus steps, a rope and a wall-bounce gap up the
	-- inside of the trunk, and step out at the top onto the Canopy.
	local H0 = Vector3.new(c.X, floorY, c.Z)
	local inside = folder("Inside the Hollow Tree", f)
	local doorA = sideToward(c, isl, SIDES)
	part({ Name = "Floor", Shape = Enum.PartType.Cylinder, Size = Vector3.new(2, IN * 2 + 2, IN * 2 + 2), CFrame = CFrame.new(H0 - Vector3.new(0, 1, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = C.earth, Parent = inside })
	gooPit(CFrame.new(H0 + Vector3.new(0, 0.3, 0)), Vector3.new(26, 0.6, 26), inside)
	checkpoint("Inside the Hollow Tree", around(H0, doorA - 0.55, IN - 5, floorY), inside)
	local ang = doorA - 0.2
	local yy = 6
	local n = 0
	local lastAng = ang
	while yy < top - floorY - 3 do
		n += 1
		ang += 0.85
		local p = around(H0, ang, 17, 0)
		mesh("DD/Mushroom1/Cap", Vector3.new(10, 2.6, 10), CFrame.new(p.X, H0.Y + yy - 1.3, p.Z), if n % 2 == 0 then C.peach else C.lavender, inside, "FungusStep")
		lastAng = ang
		if n == 9 then
			-- The side ledge with capsule 6, off the main path: a double jump
			-- straight up from this step.
			local q = around(H0, ang, 21, 0)
			mesh("DD/Mushroom1/Cap", Vector3.new(8, 2, 8), CFrame.new(q.X, H0.Y + yy + 8, q.Z), C.plum, inside, "SideLedge")
			capsule(6, Vector3.new(q.X, H0.Y + yy + 9, q.Z))
			checkpoint("Hollow Tree Halfway", Vector3.new(p.X, H0.Y + yy, p.Z), inside)
		end
		if n == 12 then
			-- A rope (climbable truss) up the trunk wall.
			local rp = around(H0, ang + 0.5, 20, 0)
			part({ Class = "TrussPart", Name = "Rope", Size = Vector3.new(2, 18, 2), CFrame = CFrame.new(rp.X, H0.Y + yy + 9, rp.Z), Color = C.rope, Parent = inside })
			yy += 12
		end
		if n == 16 then
			-- A narrow gap between the trunk wall and a flat bark panel: wall-bounce
			-- up it (tap Space each time you touch a wall).
			local wa = snapAngle(ang + 0.75, SIDES)
			local y0 = H0.Y + yy
			local foot = around(H0, wa, 20, 0)
			mesh("DD/Mushroom1/Cap", Vector3.new(7, 2, 7), CFrame.new(foot.X, y0 + 1, foot.Z), C.lavender, inside, "FungusStep")
			local pc = around(H0, wa, IN - 9, 0)
			part({ Name = "BouncePanel", Size = Vector3.new(10, 26, 2), CFrame = CFrame.lookAt(Vector3.new(pc.X, y0 + 13, pc.Z), Vector3.new(H0.X, y0 + 13, H0.Z)), Color = C.bark, Parent = inside })
			ang = wa + 0.62 - 0.85
			yy += 19
		end
		if n % 4 == 0 then
			local g = mesh("DD/Mushroom1/Cap", Vector3.new(3, 1, 3), CFrame.new(around(H0, ang - 0.4, 21, H0.Y + yy + 2)), C.crystal, inside, "GlowCap")
			g.Material = Enum.Material.Neon
			g.CanCollide = false
			light(g, C.crystal, 18, 0.9)
		end
		yy += 5
	end
	-- The last ledge, by an opening at the top of the trunk.
	local exitA = snapAngle(lastAng + 0.6, SIDES)
	local ex = around(H0, exitA, IN - 4, top - 0.7)
	part({ Name = "TopLedge", Size = Vector3.new(9, 1.4, 9), CFrame = CFrame.lookAt(ex, Vector3.new(H0.X, ex.Y, H0.Z)), Color = C.plank, Parent = inside })
	-- The trunk itself, with the gap in the roots and the opening at the top.
	shell({
		center = Vector3.new(c.X, -4, c.Z),
		r = R,
		thick = 4,
		sides = SIDES,
		top = top + 6,
		colors = { C.bark, C.bark:Lerp(C.trunk, 0.45), C.bark:Lerp(C.dark, 0.12) },
		parent = f,
		name = "HollowTrunk",
		gaps = { { angle = doorA, bottom = floorY, top = floorY + 11 }, { angle = exitA, bottom = top - 1, top = top + 8 } },
	})
	-- Roots flaring out into the goo, leaving the gap clear.
	for k = 1, 6 do
		local a = doorA + k / 7 * 2 * math.pi
		local out = Vector3.new(math.cos(a), 0, math.sin(a))
		local p = Vector3.new(c.X, GOO_TOP + 1, c.Z) + out * (R + 3)
		mesh("DD/Log/Log", Vector3.new(R * 0.5, R * 0.4, R * 1.4), CFrame.lookAt(p, p + out) * CFrame.Angles(math.rad(-20), 0, 0), C.bark, f, "Root")
	end
	local doorDir = Vector3.new(math.cos(doorA), 0, math.sin(doorA))
	local doorBase = Vector3.new(c.X, floorY, c.Z) + doorDir * R
	for side = -1, 1, 2 do
		local right = Vector3.new(-doorDir.Z, 0, doorDir.X)
		local p = doorBase + right * side * 7 + doorDir * 3 + Vector3.new(0, 2, 0)
		mesh("DD/Log/Log", Vector3.new(4, 3.5, 12), CFrame.lookAt(p, p + doorDir + right * side * 0.5 - Vector3.new(0, 0.4, 0)), C.bark, f, "Root")
	end
	put("DD/Fern1", doorBase + doorDir * 3 + Vector3.new(-doorDir.Z, 0, doorDir.X) * 5, { parent = f, collide = false })

	-- The Canopy: the top of the Hollow Tree, the highest place in the forest.
	-- A wooden deck rings the open top of the trunk, with leafy clumps around it.
	local can = area("The Canopy")
	local hc = Vector3.new(c.X, top, c.Z)
	local deckM = folder("TopDeck", can)
	for k = 0, 11 do
		local a = (k + 0.5) / 12 * 2 * math.pi
		local p = around(hc, a, R + 8, top - 0.7)
		part({ Name = "Plank", Size = Vector3.new(2 * (R + 16) * math.tan(math.pi / 12) + 0.6, 1.4, 16), CFrame = CFrame.lookAt(p, Vector3.new(hc.X, p.Y, hc.Z)), Color = if k % 2 == 0 then C.plank else C.plankDark, Parent = deckM })
	end
	for k = 1, 9 do
		local a = k / 9 * 2 * math.pi + 0.3
		local p = around(hc, a, R + 30, 0)
		local w = rng:NextNumber(42, 50)
		local ch = w * 0.4
		mesh("ForestTiles/Tree/TreeLeaves", Vector3.new(w, ch, w), CFrame.new(p.X, top - 1 - ch / 2, p.Z) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0), if k % 3 == 0 then C.deep else C.moss, can, "Canopy")
	end
	for k = 1, 6 do
		local a = k / 6 * 2 * math.pi
		local p = around(hc, a, R + 22, 0)
		mesh("ForestTiles/Tree/TreeLeaves", Vector3.new(44, 20, 44), CFrame.new(p.X, top - 26, p.Z), C.deep, can, "Puff").CanCollide = false
	end
	checkpoint("The Canopy", around(hc, exitA + 0.55, R + 9, top), can)
	local bushP = around(hc, exitA + math.pi, R + 9, top)
	put("DD/Bush2", bushP, { parent = can, scale = 1.3, name = "GlowberryBush", tint = { Bush2 = C.deep } })
	for k = 1, 6 do
		local a = k / 6 * 2 * math.pi
		part({ Name = "Glowberry", Shape = Enum.PartType.Ball, Size = Vector3.new(0.9, 0.9, 0.9), Position = bushP + Vector3.new(math.cos(a) * 2.4, 2.5 + (k % 2), math.sin(a) * 2.4), Color = C.peach, Material = Enum.Material.Neon, CanCollide = false, Parent = can })
	end
	-- A branch bridge from the Hollow Tree's canopy down to the Mushroom Shelf's.
	local mc = Vector3.new(MUSH.x, MUSH.canopyTop, MUSH.z)
	local dir = Vector3.new(mc.X - hc.X, 0, mc.Z - hc.Z).Unit
	bridge(hc + dir * (R + 14), mc - dir * (MUSH.canopyW * 0.2), 5, can, { name = "CanopyBridge", sag = 2 })
	-- Leaf platforms around the edge (the Canopy Ring grows from these later).
	for k = 1, 5 do
		local a = k / 5 * 2 * math.pi + 1
		local p = around(hc, a, R + 60, 0)
		mesh("ForestTiles/Tree/TreeLeaves", Vector3.new(16, 5, 16), CFrame.new(p.X, top - 4 - k, p.Z), C.sage, can, "LeafPlatform")
	end
	-- Capsule 10, the Crown: the highest lone branch, a slow-fall glide away.
	local away = Vector3.new(-1, 0, -0.6).Unit
	local cp = hc + away * (R + 72)
	local crownTop = top - 14
	giantTree(cp.X, cp.Z, 7, crownTop + 0.5, nil, can, { name = "CrownSpire", trunkColor = C.bark })
	mesh("ForestTiles/Tree/TreeLeaves", Vector3.new(14, 4, 14), CFrame.new(cp.X, crownTop - 1.5, cp.Z), C.sage, can, "CrownBranch")
	capsule(10, Vector3.new(cp.X, crownTop + 0.5, cp.Z))
	hangingLantern(Vector3.new(cp.X + 3, crownTop + 14, cp.Z), crownTop + 6, can)
end

---------------------------------------------------------------------------
-- The Cliff Hollow: Cliffside's tallest buttress, part of the cliff that rises
-- behind the terraces, and hollow inside. A wooden door at its foot leads in,
-- where crystal ledges and moving stone platforms climb through the dark to a
-- door high on the far side, which opens onto a stone ledge along the cliff to
-- Cliffside's upper terraces. (The code still calls it "the Rock".)
---------------------------------------------------------------------------

local ROCK = { x = -84, z = -160, r = 26, floor = 24, top = 92, sides = 16 }

function M.theRock()
	setup(false)
	local old = root:FindFirstChild("The Rock")
	if old then
		old:Destroy()
	end
	local f = area("Cliff Hollow")
	local RC = Vector3.new(ROCK.x, ROCK.floor, ROCK.z)
	local IN = ROCK.r - 4
	local isle = Vector3.new(-74, 24, -104)
	pillar(isle.X, isle.Z, 24, 30, f)
	local doorA = sideToward(RC, isle, ROCK.sides)
	local doorDir = Vector3.new(math.cos(doorA), 0, math.sin(doorA))
	local doorRight = Vector3.new(-doorDir.Z, 0, doorDir.X)
	local step = RC + doorDir * (ROCK.r + 7)
	pillar(step.X, step.Z, 24, 16, f)

	local inside = folder("Inside the Cliff", f)
	part({ Name = "Floor", Size = Vector3.new(IN * 2 + 2, 4, IN * 2 + 2), CFrame = CFrame.new(RC - Vector3.new(0, 3, 0)), Color = C.dark, Parent = inside })
	gooPit(CFrame.new(RC - Vector3.new(0, 0.5, 0)), Vector3.new(IN * 2, 1, IN * 2), inside)
	local entry = around(RC, doorA, IN - 4.5, ROCK.floor)
	part({ Name = "EntryLedge", Size = Vector3.new(20, 2, 9), CFrame = CFrame.lookAt(entry, Vector3.new(RC.X, entry.Y, RC.Z)), Color = C.rockTop, Parent = inside })
	checkpoint("Inside the Cliff", entry + doorRight * 6 + Vector3.new(0, 1, 0), inside)

	-- The route: crystal ledges round the walls, a stone platform gliding across
	-- the middle, a stone lift, then the last ledges up to the high door.
	local route = folder("Route", inside)
	local D = 0.643
	local a, y = doorA, ROCK.floor + 1
	local function ledge()
		a -= D
		y += 3.5
		local p = around(RC, a, 15, y - 1)
		local cr = mesh("ForestTiles/Tree/TreeTrunk", Vector3.new(8, 2, 8), CFrame.new(p), C.crystal, route, "CrystalLedge")
		cr.Material = Enum.Material.Glass
		cr.Transparency = 0.05
		light(cr, C.crystal, 14, 0.7)
	end
	for _ = 1, 4 do
		ledge()
	end
	a -= D
	local m0 = around(RC, a, 10, y - 0.8)
	local m1 = around(RC, a + math.pi, 10, y - 0.8)
	mover(CFrame.new(m0), Vector3.new(8, 1.6, 8), m1 - m0, 8, route)
	a += math.pi
	local land = around(RC, a, 18.5, y - 1)
	local landDir = Vector3.new(math.cos(a), 0, math.sin(a))
	part({ Name = "Landing", Size = Vector3.new(16, 2, 8), CFrame = CFrame.lookAt(land, Vector3.new(RC.X, land.Y, RC.Z)), Color = C.rockTop, Parent = route })
	checkpoint("Cliff Halfway", land + Vector3.new(-landDir.Z, 0, landDir.X) * 5 + Vector3.new(0, 1, 0), inside)
	for _ = 1, 3 do
		ledge()
	end
	a -= D
	local lp = around(RC, a, 15, y - 0.8)
	mover(CFrame.new(lp), Vector3.new(8, 1.6, 8), Vector3.new(0, 15, 0), 9, route)
	y += 15
	for _ = 1, 3 do
		ledge()
	end
	a -= D
	local exitA = snapAngle(a, ROCK.sides)
	local exitDir = Vector3.new(math.cos(exitA), 0, math.sin(exitA))
	y += 2
	local ex = around(RC, exitA, IN - 4.5, y - 1)
	part({ Name = "ExitLedge", Size = Vector3.new(14, 2, 9), CFrame = CFrame.lookAt(ex, Vector3.new(RC.X, ex.Y, RC.Z)), Color = C.rockTop, Parent = inside })
	-- Capsule 5 waits on the last ledge, just before the door out.
	capsule(5, ex + Vector3.new(-exitDir.Z, 0, exitDir.X) * 4.5 + Vector3.new(0, 1, 0))

	-- The rock itself: a many-sided crag with a craggy cap, a door at its foot
	-- and one high on the far side.
	shell({
		center = Vector3.new(RC.X, -4, RC.Z),
		r = ROCK.r,
		thick = 4,
		sides = ROCK.sides,
		top = ROCK.top,
		jag = 3,
		colors = { C.rock, C.rock:Lerp(C.dark, 0.14), C.rock:Lerp(C.cream, 0.08) },
		parent = f,
		name = "RockWalls",
		gaps = { { angle = doorA, bottom = ROCK.floor, top = ROCK.floor + 10 }, { angle = exitA, bottom = y, top = y + 10 } },
	})
	-- A flat, craggy top, level with the cliff ridge behind it.
	local capM = folder("RockCap", f)
	part({ Name = "Top", Shape = Enum.PartType.Cylinder, Size = Vector3.new(5, ROCK.r * 2 + 4, ROCK.r * 2 + 4), CFrame = CFrame.new(RC.X, ROCK.top + 0.5, RC.Z) * CFrame.Angles(0, 0, math.rad(90)), Color = C.rock, Parent = capM })
	pillar(RC.X - 6, RC.Z - 4, ROCK.top + 6, 22, capM)
	for k = 1, 4 do
		put(if k % 2 == 0 then "DD/Boulder1" else "DD/Rock3", around(RC, k * 1.6, ROCK.r - 6, ROCK.top + 3), { parent = capM, scale = rng:NextNumber(1.2, 1.8), sink = 1 })
	end
	put("DD/PineTree2", around(RC, 0.6, ROCK.r - 10, ROCK.top + 3), { parent = capM, scale = 1.1, sink = 0.5 })
	-- Wooden doors in both openings, swung open.
	for _, d in ipairs({ { doorA, ROCK.floor }, { exitA, y } }) do
		local dd = Vector3.new(math.cos(d[1]), 0, math.sin(d[1]))
		local base = Vector3.new(RC.X, d[2], RC.Z) + dd * (ROCK.r - 2)
		local cf = CFrame.lookAt(base, base + dd)
		local fm = folder("Door", f)
		part({ Name = "FrameL", Size = Vector3.new(1.2, 10, 4.4), CFrame = cf * CFrame.new(-4.2, 5, 0), Color = C.plankDark, Parent = fm })
		part({ Name = "FrameR", Size = Vector3.new(1.2, 10, 4.4), CFrame = cf * CFrame.new(4.2, 5, 0), Color = C.plankDark, Parent = fm })
		part({ Name = "FrameTop", Size = Vector3.new(9.6, 1.2, 4.4), CFrame = cf * CFrame.new(0, 10, 0), Color = C.plankDark, Parent = fm })
		part({ Name = "Planks", Size = Vector3.new(0.8, 9, 6.6), CFrame = cf * CFrame.new(-3.4, 4.6, -4.6) * CFrame.Angles(0, math.rad(-15), 0), Color = C.plank, CanCollide = false, Parent = fm })
	end
	-- Outside the high door: a ledge and a log bridge onto Cliffside.
	-- A flat stone threshold from the cliff foot in through the door.
	local inDir = Vector3.new(math.cos(doorA), 0, math.sin(doorA))
	local th = Vector3.new(RC.X, ROCK.floor - 1, RC.Z) + inDir * (ROCK.r + 2)
	part({ Name = "Threshold", Size = Vector3.new(8, 2, 12), CFrame = CFrame.lookAt(th, th + inDir), Color = C.rockTop, Parent = f })
	local outP = Vector3.new(RC.X, y, RC.Z) + exitDir * (ROCK.r + 4)
	part({ Name = "OutLedge", Size = Vector3.new(12, 2, 8), CFrame = CFrame.lookAt(outP - Vector3.new(0, 1, 0), outP - Vector3.new(0, 1, 0) + exitDir), Color = C.rockTop, Parent = f })
	-- A stone ledge along the cliff face carries on to the fifth terrace.
	local t5 = Vector3.new(-140, 72, -168)
	local toT5 = Vector3.new(t5.X - outP.X, 0, t5.Z - outP.Z)
	local ledgeFrom = outP + toT5.Unit * 6
	local ledgeTo = t5 - toT5.Unit * 10
	local nLedge = math.max(2, math.ceil((ledgeTo - ledgeFrom).Magnitude / 9))
	for i = 0, nLedge do
		local p = ledgeFrom:Lerp(Vector3.new(ledgeTo.X, 72, ledgeTo.Z), i / nLedge)
		pillar(p.X, p.Z, math.floor(math.min(y - 2, 72 + (1 - i / nLedge) * (y - 2 - 72))), 13, f)
	end
	hangingLantern(outP + Vector3.new(0, 14, 0) + exitDir * 3, y + 6, f)

	-- The cliff around it. At its foot, stone ground joins the door to
	-- Cliffside's lower terraces; behind, a high ridge runs from the buttress
	-- round behind the upper terraces, so the terraces read as steps cut into
	-- one cliff.
	local cliff = folder("Cliff", f)
	for _, p in ipairs({ { -100, -122, 24, 16 }, { -112, -116, 24, 14 }, { -66, -126, 22, 14 } }) do
		pillar(p[1], p[2], p[3], p[4], cliff)
	end
	local ridge = {
		{ -84, -196, 98, 30 }, { -112, -192, 94, 30 }, { -60, -192, 88, 24 },
		{ -140, -200, 100, 34 }, { -170, -206, 106, 34 }, { -200, -206, 104, 34 },
		{ -222, -178, 108, 34 }, { -224, -146, 100, 32 }, { -212, -114, 90, 30 }, { -200, -86, 74, 28 },
	}
	for _, p in ipairs(ridge) do
		pillar(p[1], p[2], p[3], p[4], cliff)
		-- Pines on the far ridge only (the nearer ridge sits under the Canopy Ring).
		if p[1] < -130 then
			put("DD/PineTree" .. rng:NextInteger(1, 2), Vector3.new(p[1] + rng:NextNumber(-6, 6), p[3], p[2] + rng:NextNumber(-6, 6)), { parent = cliff, scale = rng:NextNumber(1, 1.4), sink = 0.5 })
		end
		task.wait()
	end

	-- Crystals rising out of the goo inside, and boulders and ferns outside.
	for k = 1, 7 do
		local ca = doorA + k / 8 * 2 * math.pi
		crystalLight(around(RC, ca, IN - 2, ROCK.floor - 0.5), inside, 0.06)
	end
	for k = 1, 9 do
		local ba = doorA + (k + 0.5) / 10 * 2 * math.pi
		put(if k % 2 == 0 then "DD/Boulder1" else "DD/Rock3", around(RC, ba, ROCK.r + 3, GOO_TOP), { parent = f, scale = rng:NextNumber(1.6, 2.4), sink = 2 })
	end
	put("DD/Fern1", step + doorRight * 5, { parent = f, collide = false })
	put("DD/Fern2", step - doorRight * 5, { parent = f, collide = false })
	darkVolume(CFrame.new(RC + Vector3.new(0, (ROCK.top - ROCK.floor) / 2, 0)), Vector3.new(IN * 2, ROCK.top - ROCK.floor + 6, IN * 2), inside)
end

---------------------------------------------------------------------------
-- The edge of the forest: giant silhouettes fading into the fog
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- The forest web: there is no single middle. Every area joins two to four
-- neighbours by real ground: long grassy banks of earth and rock that rise and
-- fall in low ledges, built up from the goo, with trees, rocks and plants on
-- them. The goo only fills the hollows between.
--
--   Landing - Roots, Lantern Walk, the Mossy Crossing
--   Roots - Mossy Crossing, Mushroom Shelf
--   Lantern Walk - Mossy Crossing, Cliffside
--   Cliffside - Mossy Crossing, the Cliff Hollow / Hollow Tree
--   Hollow Tree - Mossy Crossing, Mushroom Shelf
--   Mushroom Shelf - Vault Clearing (its only way in, apart from the tunnels)
---------------------------------------------------------------------------

local BANK_TREES = { "DD/PineTree1", "DD/PineTree2", "DD/BirchTree1", "DD/BirchTree2", "DD/RoundTree", "DD/BushyTree", "DD/FirTree1" }
local BANK_ROCKS = { "DD/Boulder1", "DD/Rock3", "DD/Rock2" }

-- A bank of ground along the points `pts` (each a Vector3 whose Y is the
-- ground height there). Tiles every 9 studs or so, never more than 2 studs
-- higher than the one before, with wider earth tiles below reaching the goo.
local function bank(name, pts, width, parent)
	local m = folder(name, parent)
	local samples = {}
	for i = 1, #pts - 1 do
		local a, b = pts[i], pts[i + 1]
		local flat = Vector3.new(b.X - a.X, 0, b.Z - a.Z).Magnitude
		local n = math.max(1, math.ceil(math.max(flat / 9, math.abs(b.Y - a.Y) / 2)))
		for k = if i == 1 then 0 else 1, n do
			table.insert(samples, a:Lerp(b, k / n))
		end
	end
	for i, p in ipairs(samples) do
		local w = width * rng:NextNumber(0.9, 1.15)
		local top = math.floor(p.Y * 2 + 0.5) / 2
		island(p.X, p.Z, top, w, m, if i % 3 == 0 then C.sage else C.moss)
		local y, k = top - w * 0.23, 1
		while y > GOO_TOP + 1 do
			local lw = w * (1 + 0.2 * k)
			island(p.X + rng:NextNumber(-3, 3), p.Z + rng:NextNumber(-3, 3), y, lw, m, C.earth)
			y -= lw * 0.23
			k += 1
		end
		if i % 4 == 0 then
			task.wait()
		end
	end
	-- Trees, rocks and plants along both sides, leaving the middle clear.
	for i, p in ipairs(samples) do
		local nxt = samples[math.min(i + 1, #samples)]
		local prv = samples[math.max(i - 1, 1)]
		local d = Vector3.new(nxt.X - prv.X, 0, nxt.Z - prv.Z)
		if d.Magnitude > 0.1 then
			local side = Vector3.new(d.Unit.Z, 0, -d.Unit.X) * (if i % 2 == 0 then 1 else -1)
			local top = math.floor(p.Y * 2 + 0.5) / 2
			if i % 3 == 1 then
				put(BANK_TREES[rng:NextInteger(1, #BANK_TREES)], p + side * width * 0.36 + Vector3.new(0, top - p.Y, 0), { parent = m, scale = rng:NextNumber(0.9, 1.4), sink = 0.6 })
			elseif i % 3 == 2 then
				put(BANK_ROCKS[rng:NextInteger(1, #BANK_ROCKS)], p + side * width * 0.38 + Vector3.new(0, top - p.Y, 0), { parent = m, scale = rng:NextNumber(0.5, 0.9), sink = 0.8 })
			end
			dress(Vector3.new(p.X, 0, p.Z), width * 0.4, top, 3, m)
		end
	end
	return samples
end

function M.links()
	setup(false)
	local f = area("Forest Paths")
	local V = Vector3.new
	local W = 26
	bank("LandingToRoots", { V(34, 10, 198), V(50, 7, 194) }, W, f)
	bank("LandingToLantern", { V(-34, 10, 196), V(-66, 15, 182), V(-96, 22, 160) }, W, f)
	bank("LandingToCrossing", { V(8, 10, 176), V(14, 17, 126), V(8, 24, 80) }, W + 4, f)
	bank("RootsToCrossing", { V(116, 6, 80), V(92, 15, 52), V(64, 24, 30) }, W, f)
	bank("RootsToMushroom", { V(140, 5, 68), V(132, 10, 22), V(126, 16, -30), V(122, 21, -80) }, W, f)
	bank("LanternToCrossing", { V(-100, 32, 14), V(-80, 28, 8), V(-60, 24, 4) }, W - 4, f)
	bank("LanternToCliff", { V(-116, 32, -2), V(-114, 28, -32), V(-104, 23, -62) }, W - 4, f)
	bank("CrossingToCliff", { V(-46, 24, -38), V(-70, 23, -56), V(-88, 23, -68) }, W, f)
	bank("CrossingToHollow", { V(4, 24, -70), V(0, 15, -102), V(0, 8, -128) }, W, f)
	bank("HollowToCliff", { V(-20, 8, -148), V(-48, 15, -140), V(-70, 22, -128) }, W, f)
	bank("HollowToMushroom", { V(22, 8, -150), V(66, 13, -140), V(108, 20, -108) }, W, f)
	bank("MushroomToVault", { V(136, 22, -82), V(164, 20, -58), V(188, 20, -36) }, W - 2, f)
end

-- Deep forest: giant trunks filling the gaps between the areas, so you can't
-- see from one side of the forest to the other. Each one only goes where it
-- blocks no ledge, path or jump.
function M.forestFill()
	setup(false)
	local f = area("Deep Forest")
	local check = OverlapParams.new()
	check.FilterType = Enum.RaycastFilterType.Exclude
	check.FilterDescendantsInstances = { root:FindFirstChild("Goo"), root:FindFirstChild("Ambience"), markersF }
	local placed = 0
	for gx = -270, 270, 30 do
		for gz = -290, 250, 30 do
			local x, z = gx + rng:NextNumber(-9, 9), gz + rng:NextNumber(-9, 9)
			local d = math.sqrt(x * x + z * z)
			if d > 70 and d < 290 then
				local trunkW = rng:NextNumber(7, 12)
				local top = rng:NextNumber(58, 96)
				local canW = rng:NextNumber(26, 40)
				local col = workspace:GetPartBoundsInBox(CFrame.new(x, (GOO_TOP + 3 + top) / 2, z), Vector3.new(trunkW + 18, top - GOO_TOP - 3, trunkW + 18), check)
				local crown = #col == 0 and workspace:GetPartBoundsInBox(CFrame.new(x, top - 4, z), Vector3.new(canW + 10, 24, canW + 10), check)
				if crown and #crown == 0 then
					giantTree(x, z, trunkW, top, canW, f, { leaf = if placed % 3 == 0 then C.deep elseif placed % 3 == 1 then C.sage else C.moss, canopySolid = false })
					placed += 1
					if placed % 6 == 0 then
						task.wait()
					end
				end
			end
		end
	end
	return placed
end

function M.edge()
	setup(false)
	local f = area("Forest Edge")
	for k = 1, 22 do
		local a = k / 22 * 2 * math.pi + rng:NextNumber(-0.08, 0.08)
		local r = rng:NextNumber(300, 380)
		giantTree(math.cos(a) * r, math.sin(a) * r, rng:NextNumber(20, 34), rng:NextNumber(130, 200), rng:NextNumber(80, 120), f, { leaf = if k % 2 == 0 then C.deep else C.moss, canopySolid = false })
		if k % 6 == 0 then
			task.wait()
		end
	end
	-- Mid-forest trunks standing in the goo between the areas.
	local spots = { { -70, 90 }, { 60, 110 }, { -40, 130 }, { 100, -50 }, { 70, -160 }, { -200, 10 }, { -230, -60 }, { 40, -250 }, { -90, -250 }, { 240, -170 } }
	for _, s in ipairs(spots) do
		giantTree(s[1], s[2], rng:NextNumber(8, 14), rng:NextNumber(60, 100), rng:NextNumber(30, 50), f, { leaf = C.sage, canopySolid = false })
	end
	-- Lily pads and reeds on the goo.
	for _ = 1, 40 do
		local a = rng:NextNumber(0, 2 * math.pi)
		local r = rng:NextNumber(60, 280)
		put("Inno/Lilypads", Vector3.new(math.cos(a) * r, GOO_TOP + 0.05, math.sin(a) * r), { parent = f, collide = false, scale = rng:NextNumber(2, 4), tint = { ["Lilypad 1"] = C.moss, ["Lilypad 2"] = C.sage, ["Lilypad 3"] = C.deep } })
	end
end

---------------------------------------------------------------------------
-- The Root Tunnels (far off the map, reached through the vines and the burrow)
---------------------------------------------------------------------------

function M.interiors()
	setup(false)
	local f = area("Secret Interiors")

	-- Inside the Rock and Inside the Hollow Tree are built in place now
	-- (M.theRock and M.hollowTree): only the Root Tunnels stay far away.
	for _, name in ipairs({ "RockIn", "RockOut", "HollowIn", "HollowOut" }) do
		unmark(name)
	end

	-- The Root Tunnels: roomy round chambers joined by wide tunnels, lit only
	-- by your lantern. Goo puddles with stepping stones, a side pocket with
	-- capsule 7, the Echo Stones chamber, and a burrow out by the Vault.
	local T0 = Vector3.new(2000, 400, 600)
	local tun = folder("Root Tunnels", f)
	tun:SetAttribute("Dark", true)
	local HALF, HIGH = 10, 18 -- tunnel half width and height inside
	local rooms = {
		{ p = Vector3.new(-90, 0, 0), r = 15 },
		{ p = Vector3.new(-40, 0, 20), r = 15 },
		{ p = Vector3.new(10, 0, -10), r = 17 },
		{ p = Vector3.new(60, 0, 15), r = 21 },
		{ p = Vector3.new(100, 0, -5), r = 15 },
	}
	local openings = {}
	for i, rm in ipairs(rooms) do
		rm.c = T0 + rm.p
		openings[i] = {}
	end
	local function addOpening(i, toward, half)
		local c = rooms[i].c
		table.insert(openings[i], { a = math.atan2(toward.Z - c.Z, toward.X - c.X), half = half })
	end
	-- A straight tunnel from a (on one room's wall) to b, half `half` wide.
	local function tunnel(a, b, half, name, closed)
		local d = b - a
		local cf = CFrame.lookAt((a + b) / 2, b)
		local len = d.Magnitude
		part({ Name = name .. "Floor", Size = Vector3.new(half * 2 + 4, 2, len + 2), CFrame = cf * CFrame.new(0, -1, 0), Color = C.earth, Parent = tun })
		part({ Name = name .. "Roof", Size = Vector3.new(half * 2 + 4, 2, len + 2), CFrame = cf * CFrame.new(0, HIGH + 1, 0), Color = C.earth, Parent = tun })
		for side = -1, 1, 2 do
			part({ Name = "Wall", Size = Vector3.new(2, HIGH + 2, len), CFrame = cf * CFrame.new(side * (half + 1), HIGH / 2, 0), Color = C.bark, Parent = tun })
		end
		if closed then
			part({ Name = "Wall", Size = Vector3.new(half * 2 + 4, HIGH + 2, 2), CFrame = cf * CFrame.new(0, HIGH / 2, -len / 2 - 1), Color = C.bark, Parent = tun })
		end
		for _ = 1, math.floor(len / 14) do
			local p = cf * CFrame.new(rng:NextNumber(-half + 2, half - 2), HIGH - 3, rng:NextNumber(-len / 2.5, len / 2.5))
			mesh("ForestTiles/Tree/TreeTrunk", Vector3.new(1, 6, 1), p, C.bark, tun, "HangingRoot").CanCollide = false
		end
		return cf, len
	end
	-- Tunnels between the rooms, each starting where its walls meet the rooms' walls.
	local legs = {}
	for i = 1, #rooms - 1 do
		local A, B = rooms[i], rooms[i + 1]
		local dir = Vector3.new(B.c.X - A.c.X, 0, B.c.Z - A.c.Z).Unit
		local a = A.c + dir * math.sqrt(A.r ^ 2 - (HALF + 1) ^ 2)
		local b = B.c - dir * math.sqrt(B.r ^ 2 - (HALF + 1) ^ 2)
		tunnel(a, b, HALF, "Tunnel")
		addOpening(i, B.c, HALF + 1)
		addOpening(i + 1, A.c, HALF + 1)
		legs[i] = { a = a, b = b, dir = dir }
	end
	-- The side pocket off the third room, with capsule 7.
	local R3 = rooms[3]
	local pocketDir = Vector3.new(0, 0, -1)
	local pa = R3.c + pocketDir * math.sqrt(R3.r ^ 2 - 7 ^ 2)
	local pb = R3.c + pocketDir * (R3.r + 12)
	tunnel(pa, pb, 6, "Pocket", true)
	addOpening(3, R3.c + pocketDir * 10, 7)
	local pocket = R3.c + pocketDir * (R3.r + 7)
	capsule(7, pocket)
	local glow = mesh("DD/Mushroom1/Cap", Vector3.new(2.5, 1, 2.5), CFrame.new(pocket + Vector3.new(4, 0.5, -3)), C.crystal, tun, "GlowCap")
	glow.Material = Enum.Material.Neon
	light(glow, C.crystal, 10, 0.6)
	-- The round rooms: floor, ceiling and a ring of walls with the openings cut.
	for i, rm in ipairs(rooms) do
		local c = rm.c
		part({ Name = "RoomFloor", Shape = Enum.PartType.Cylinder, Size = Vector3.new(2, rm.r * 2 + 2, rm.r * 2 + 2), CFrame = CFrame.new(c - Vector3.new(0, 1, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = C.earth, Parent = tun })
		part({ Name = "RoomRoof", Shape = Enum.PartType.Cylinder, Size = Vector3.new(2, rm.r * 2 + 4, rm.r * 2 + 4), CFrame = CFrame.new(c + Vector3.new(0, HIGH + 1, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = C.earth, Parent = tun })
		local n = 20
		local seg = 2 * (rm.r + 1) * math.tan(math.pi / n) + 0.4
		for k = 0, n - 1 do
			local a = (k + 0.5) / n * 2 * math.pi
			local open = false
			for _, o in ipairs(openings[i]) do
				local da = math.abs((a - o.a + math.pi) % (2 * math.pi) - math.pi)
				if da < math.asin(math.min(1, o.half / rm.r)) then
					open = true
				end
			end
			if not open then
				local p = around(c, a, rm.r + 1, c.Y + HIGH / 2)
				part({ Name = "Wall", Size = Vector3.new(seg, HIGH + 2, 2), CFrame = CFrame.lookAt(p, Vector3.new(c.X, p.Y, c.Z)), Color = C.bark, Parent = tun })
			end
		end
		-- A few glowing mushrooms low on the walls, so each room has a little light.
		for k = 1, 2 do
			local a = k * 2.4 + i
			local gp = around(c, a, rm.r - 1.5, c.Y + 0.5)
			local cap = mesh("DD/Mushroom1/Cap", Vector3.new(2, 0.8, 2), CFrame.new(gp), C.crystal, tun, "GlowCap")
			cap.Material = Enum.Material.Neon
			cap.CanCollide = false
			light(cap, C.crystal, 8, 0.4)
		end
	end
	-- Goo puddles across the second and third tunnels, with flat stepping stones.
	for _, li in ipairs({ 2, 3 }) do
		local L = legs[li]
		local mid = (L.a + L.b) / 2
		local cf = CFrame.lookAt(mid, mid + L.dir)
		gooPit(cf * CFrame.new(0, 0.1, 0), Vector3.new(HALF * 2, 0.4, 14), tun)
		for k, off in ipairs({ { -3, -5 }, { 3, 0 }, { -3, 5 } }) do
			local sp = (cf * CFrame.new(off[1], 0, off[2])).Position
			part({ Name = "SteppingStone", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1.4, 5, 5), CFrame = CFrame.new(sp + Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = if k == 2 then C.rock else C.rockTop, Parent = tun })
		end
	end
	local R1 = rooms[1]
	arrival("TunnelIn", R1.c + Vector3.new(4, 0, 0), rooms[2].c)
	checkpoint("Root Tunnels", R1.c + Vector3.new(-6, 0, -6), tun)
	-- The burrow out, on the far wall of the last room.
	local R5 = rooms[#rooms]
	local endP = R5.c + Vector3.new(R5.r - 1, 0, 0)
	part({ Name = "Burrow", Size = Vector3.new(8, 8, 0.6), CFrame = CFrame.lookAt(endP + Vector3.new(0, 4, 0), endP + Vector3.new(6, 4, 0)), Color = rgb(220, 230, 210), Material = Enum.Material.Neon, CanCollide = false, Parent = tun })
	doorPad(CFrame.lookAt(endP + Vector3.new(-2, 4, 0), endP + Vector3.new(4, 4, 0)), Vector3.new(10, 8, 2), "TunnelOut", tun)
	-- The burrow's other end is in the Vault Clearing (M.vaultClearing).
	local cf, size = tun:GetBoundingBox()
	darkVolume(cf, size + Vector3.new(6, 6, 6), tun)
end

---------------------------------------------------------------------------
-- Challenge spots: where ChallengeService puts the Peeper and the Batlings
---------------------------------------------------------------------------

function M.challenges()
	setup(false)
	-- The Peeper's three hiding spots in the Vault Clearing, each behind a bush.
	-- The last is by the hollow log, where it puts capsule 9 back.
	local V = Vector3.new(VAULT.x, VAULT.top, VAULT.z)
	local glade = root:FindFirstChild("Vault Clearing") or root
	local old = glade:FindFirstChild("PeeperBushes")
	if old then
		old:Destroy()
	end
	local bushes = folder("PeeperBushes", glade)
	local gate = Vector3.new(200, VAULT.top, VAULT.z)
	for i, off in ipairs({ Vector3.new(-36, 0, -26), Vector3.new(36, 0, -10), Vector3.new(-20, 0, 44) }) do
		local p = V + off
		-- Stand on whatever ground is there.
		local hit = workspace:Raycast(p + Vector3.new(0, 6, 0), Vector3.new(0, -30, 0))
		if hit then
			p = Vector3.new(p.X, hit.Position.Y, p.Z)
		end
		marker("PeeperSpot" .. i, CFrame.new(p + Vector3.new(0, 2, 0)))
		-- A bush on the side you come from, so the Peeper is half hidden.
		local from = if i == 1 then gate else V
		local toward = Vector3.new(from.X - p.X, 0, from.Z - p.Z).Unit
		put(if i == 2 then "DD/Bush1" else "DD/Bush2", p + toward * 3, { parent = bushes, collide = false, scale = 1.1, name = "PeeperBush" })
	end
	-- Where the Peeper waits before hide-and-seek: out in the open, beside the
	-- path in from the gate, so you see it as you arrive.
	do
		local p = V + Vector3.new(-36, 0, -4)
		local hit = workspace:Raycast(p + Vector3.new(0, 6, 0), Vector3.new(0, -30, 0))
		if hit then
			p = Vector3.new(p.X, hit.Position.Y, p.Z)
		end
		marker("PeeperHome", CFrame.new(p + Vector3.new(0, 2, 0)))
	end
	-- The Batlings in the Root Tunnels: the first tunnel, over the first goo
	-- puddle, and the room with the side pocket.
	local T0 = Vector3.new(2000, 400, 600)
	marker("Batling1", CFrame.new(T0 + Vector3.new(-65, 4.5, 10)))
	marker("Batling2", CFrame.new(T0 + Vector3.new(-15, 4.5, 5)))
	marker("Batling3", CFrame.new(T0 + Vector3.new(10, 4.5, -10)))
end

---------------------------------------------------------------------------
-- Side challenges: eight optional mini challenges, one near each area.
-- SideChallengeService runs them. Each lives in its own model under
-- "Side Challenges" with attribute Challenge, and named parts:
--   Start, Finish   glowing pads (a timed run starts when you step off Start)
--   Gate1..n        hoops or platforms to pass in order
--   Way1..n         the Breeze Race sprite's path
--   Stone1..5       the Echo Stones
--   ConeSpawn       where the pinecones start rolling
-- Tags: SoSSpinner (a log that spins on its long axis), SoSSinker (a lily pad
-- that sinks into the goo while you stand on it), SoSBouncy (mushroom caps).
---------------------------------------------------------------------------

local function pad(name, pos, size, color, parent)
	local p = part({ Name = name, Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, size, size), CFrame = CFrame.new(pos + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = color, Material = Enum.Material.Neon, Transparency = 0.25, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Parent = parent })
	light(p, color, 12, 0.6)
	return p
end

-- A course gate: an invisible point the run must pass (`name`), and beside
-- it a light that starts dark and comes on as you pass (`name`Lamp, its
-- part "Flame" with a PointLight "Glow"; SideChallengeService lights it).
local LAMP_DIM = rgb(96, 84, 92)
local function gatePoint(name, pos, parent)
	part({ Name = name, Size = Vector3.new(1, 1, 1), CFrame = CFrame.new(pos), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, Parent = parent })
end
local function gateFlame(m, cf, size, shape)
	local f = part({ Name = "Flame", Shape = shape or Enum.PartType.Ball, Size = size, CFrame = cf, Color = LAMP_DIM, Material = Enum.Material.SmoothPlastic, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Parent = m })
	local l = light(f, C.lamp, 14, 0)
	l.Name = "Glow"
	l.Enabled = false
	return f
end
-- A lantern post standing at the edge of a rope bridge's plank at `base`,
-- its little lantern hanging over the walkway's side.
local function gateLantern(name, base, side, parent)
	local m = folder(name .. "Lamp", parent)
	local foot = base + side * 2.9
	part({ Name = "Pole", Size = Vector3.new(0.6, 7.5, 0.6), CFrame = CFrame.new(foot + Vector3.new(0, 3.4, 0)), Color = C.plankDark, Parent = m })
	part({ Name = "Arm", Size = Vector3.new(0.4, 0.4, 2.2), CFrame = CFrame.lookAt(foot + Vector3.new(0, 7, 0) - side * 0.9, foot + Vector3.new(0, 7, 0) - side * 3), Color = C.plankDark, CanCollide = false, Parent = m })
	local hang = foot - side * 1.8 + Vector3.new(0, 5.6, 0)
	part({ Name = "Cage", Size = Vector3.new(1.3, 1.7, 1.3), CFrame = CFrame.new(hang), Color = C.plankDark, Transparency = 0.55, CanCollide = false, CanQuery = false, Parent = m })
	gateFlame(m, CFrame.new(hang), Vector3.new(0.9, 0.9, 0.9))
	return m
end
-- A glow-bloom: a curled stem with a closed bud that opens into light.
local function gateBloom(name, base, parent)
	local m = folder(name .. "Lamp", parent)
	part({ Name = "Stem", Shape = Enum.PartType.Cylinder, Size = Vector3.new(3.2, 0.5, 0.5), CFrame = CFrame.new(base + Vector3.new(0, 1.6, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = C.moss, CanCollide = false, CanQuery = false, Parent = m })
	for k = 1, 2 do
		local a = k * math.pi
		part({ Name = "Leaf", Size = Vector3.new(1.4, 0.2, 0.7), CFrame = CFrame.new(base + Vector3.new(math.cos(a) * 0.7, 1, math.sin(a) * 0.7)) * CFrame.Angles(0, -a, math.rad(20)), Color = C.sage, CanCollide = false, CanQuery = false, Parent = m })
	end
	gateFlame(m, CFrame.new(base + Vector3.new(0, 3.6, 0)), Vector3.new(1.6, 1.9, 1.6))
	return m
end

-- Stepping stumps from `from` toward `to` until they reach ground that is
-- already there (so every course joins the forest).
local function linkStumps(from, to, top, parent)
	local d = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	local dir = d.Unit
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { root:FindFirstChild("Goo"), root:FindFirstChild("Ambience") }
	for i = 1, math.floor(d.Magnitude / 11) do
		local p = from + dir * (i * 11)
		local hit = workspace:Raycast(Vector3.new(p.X, top + 30, p.Z), Vector3.new(0, -60, 0), params)
		if hit and hit.Position.Y > GOO_TOP + 2 then
			return
		end
		stump(p.X, p.Z, top, 8, parent)
	end
end

function M.sideChallenges()
	setup(false)
	local f = area("Side Challenges")
	local function course(id)
		local m = folder(id, f)
		m:SetAttribute("Challenge", id)
		return m
	end

	-- 1. Lantern Run: dark lanterns on posts along the two rope bridges of the
	-- Lantern Walk. Run from the first deck to the third and each one you pass
	-- lights up.
	do
		local m = course("LanternHoopRun")
		local T = { { x = -112, z = 150, top = 22 }, { x = -168, z = 86, top = 28 }, { x = -118, z = 16, top = 32 } }
		local function at(t)
			return Vector3.new(t.x, t.top, t.z)
		end
		local function edge(a, b)
			local d = Vector3.new(b.x - a.x, 0, b.z - a.z).Unit
			return at(a) + d * 16
		end
		local g = 0
		for i = 1, 2 do
			local a, b = edge(T[i], T[i + 1]), edge(T[i + 1], T[i])
			for _, t in ipairs({ 0.25, 0.5, 0.75 }) do
				g += 1
				local plank = a:Lerp(b, t) - Vector3.new(0, math.sin(t * math.pi) * math.min(3, (b - a).Magnitude / 30), 0)
				gatePoint("Gate" .. g, plank + Vector3.new(0, 3, 0), m)
				local flat = Vector3.new(b.X - a.X, 0, b.Z - a.Z).Unit
				gateLantern("Gate" .. g, plank - Vector3.new(0, 0.6, 0), Vector3.new(flat.Z, 0, -flat.X) * (if g % 2 == 0 then 1 else -1), m)
			end
		end
		local s = at(T[1]) + Vector3.new(T[2].x - T[1].x, 0, T[2].z - T[1].z).Unit * 11
		pad("Start", s, 7, C.lamp, m)
		local e = at(T[3]) + Vector3.new(T[2].x - T[3].x, 0, T[2].z - T[3].z).Unit * 11
		pad("Finish", e, 7, C.spring, m)
	end
	task.wait()

	-- 2. Goo Hop: past The Roots, spinning logs and sinking lily pads over the goo.
	do
		local m = course("GooHop")
		local z, top = 160, 8
		island(205, z, top, 22, m, C.moss)
		linkStumps(Vector3.new(205, top, z), Vector3.new(166, top, 130), top, m)
		pad("Start", Vector3.new(207, top, z), 6, C.lamp, m)
		local function log(x)
			local cf = CFrame.new(x, top - 2.5, z)
			local l = part({ Name = "SpinLog", Shape = Enum.PartType.Cylinder, Size = Vector3.new(18, 5, 5), CFrame = cf, Color = C.trunk, Material = Enum.Material.Wood, Parent = m })
			l:SetAttribute("Speed", 1.3)
			CollectionService:AddTag(l, "SoSSpinner")
		end
		log(227)
		for i, x in ipairs({ 242, 251, 260 }) do
			local p = part({ Name = "LilyPad", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.8, 7, 7), CFrame = CFrame.new(x, top - 0.9, z + (if i == 2 then 2 else -2)) * CFrame.Angles(0, 0, math.rad(90)), Color = C.sage, Material = Enum.Material.Grass, Parent = m })
			CollectionService:AddTag(p, "SoSSinker")
		end
		log(275)
		island(297, z, top, 22, m, C.moss)
		pad("Finish", Vector3.new(297, top, z), 7, C.spring, m)
		put("Inno/Mushrooms", Vector3.new(302, top, z + 5), { parent = m, collide = false })
	end
	task.wait()

	-- 3. Canopy Ring: the leaf platforms around The Canopy's edge, with more
	-- between them, joined by rope bridges into a loop. A closed glow-bloom
	-- on each opens as you pass. Start and finish on the first platform.
	local hollowTop = HOLLOW.canopyTop
	local hc = Vector3.new(HOLLOW.x, hollowTop, HOLLOW.z)
	local ringR = 88
	local ringPlats = {}
	do
		local m = course("CanopyRing")
		for k = 1, 5 do
			local a = k / 5 * 2 * math.pi + 1
			table.insert(ringPlats, { a = a, top = hollowTop - 1.5 - k, old = true })
			table.insert(ringPlats, { a = a + math.pi / 5, top = hollowTop - 2 - k, old = false })
		end
		-- The Mushroom Shelf's canopy bridge crosses the ring: put a platform
		-- right where it passes, so the two meet.
		local mc = Vector3.new(MUSH.x, MUSH.canopyTop, MUSH.z)
		local bridgeA = math.atan2(mc.Z - hc.Z, mc.X - hc.X)
		for _, p in ipairs(ringPlats) do
			local diff = math.abs(((p.a - bridgeA + math.pi) % (2 * math.pi)) - math.pi)
			if not p.old and diff < 0.7 then
				p.a = bridgeA
				p.top = 129
			end
		end
		for i, p in ipairs(ringPlats) do
			p.pos = around(hc, p.a, ringR, p.top)
			if not p.old then
				mesh("ForestTiles/Tree/TreeLeaves", Vector3.new(15, 4, 15), CFrame.new(p.pos - Vector3.new(0, 2, 0)), C.sage, m, "RingLeaf")
			end
			if i > 1 then
				-- A glow-bloom on the platform's outer edge opens as you pass.
				gatePoint("Gate" .. (i - 1), p.pos + Vector3.new(0, 3, 0), m)
				local out = (p.pos - hc) * Vector3.new(1, 0, 1)
				gateBloom("Gate" .. (i - 1), p.pos + out.Unit * 4.5, m)
			end
		end
		for i, p in ipairs(ringPlats) do
			local q = ringPlats[i % #ringPlats + 1]
			local d = Vector3.new(q.pos.X - p.pos.X, 0, q.pos.Z - p.pos.Z).Unit
			bridge(p.pos + d * 6.5, q.pos - d * 6.5, 4, m, { name = "RingBridge", sag = 1.5 })
		end
		pad("Start", ringPlats[1].pos, 7, C.lamp, m)
		pad("Finish", ringPlats[1].pos + Vector3.new(0, 0.05, 0), 3, C.spring, m)
	end
	task.wait()

	-- 8. Stargazer Nook: up from the far side of the ring, branch pads hidden
	-- in soft leaves climb to a secret perch with a bench and a telescope.
	do
		local m = course("StargazerNook")
		local base = ringPlats[5]
		local a = base.a
		local y = base.top
		for i, r in ipairs({ ringR + 10, ringR + 18, ringR + 26 }) do
			local p = around(hc, a + i * 0.03, r, y + i * 6)
			mesh("DD/Log/Log", Vector3.new(4, 1.6, 7), CFrame.lookAt(p - Vector3.new(0, 0.8, 0), around(hc, a, 0, p.Y - 0.8)), C.bark, m, "BranchStep")
			mesh("ForestTiles/Tree/TreeLeaves", Vector3.new(16, 8, 16), CFrame.new(p + Vector3.new(0, 4, 0) + (p - hc) * Vector3.new(1, 0, 1) * 0.02), C.deep, m, "Hide").CanCollide = false
		end
		local n = around(hc, a + 0.12, ringR + 37, y + 24)
		local nook = part({ Name = "NookFloor", Size = Vector3.new(12, 1.2, 12), CFrame = CFrame.lookAt(n - Vector3.new(0, 0.6, 0), around(hc, a, 300, n.Y - 0.6)), Color = C.plank, Parent = m })
		part({ Name = "Bench", Size = Vector3.new(6, 1, 2), CFrame = nook.CFrame * CFrame.new(0, 1.6, 3), Color = C.plankDark, Parent = m })
		part({ Name = "BenchBack", Size = Vector3.new(6, 2, 0.5), CFrame = nook.CFrame * CFrame.new(0, 2.6, 4), Color = C.plankDark, Parent = m })
		part({ Name = "Telescope", Shape = Enum.PartType.Cylinder, Size = Vector3.new(4, 1, 1), CFrame = nook.CFrame * CFrame.new(0, 3.6, -3) * CFrame.Angles(0, math.rad(90), math.rad(35)), Color = C.navy, Material = Enum.Material.Metal, Parent = m })
		part({ Name = "Tripod", Size = Vector3.new(0.4, 3, 0.4), CFrame = nook.CFrame * CFrame.new(0, 2, -3), Color = C.bark, Parent = m })
		pad("Finish", n, 5, C.crystal, m)
		hangingLantern(n + Vector3.new(4, 12, 0), n.Y + 5, m)
	end
	task.wait()

	-- 4. Shroom Spiral: east of the Mushroom Shelf, bouncy caps spiral up a
	-- tall stalk to a lookout over the forest.
	do
		local m = course("ShroomSpiral")
		local c = Vector3.new(195, 10, -230)
		island(c.X, c.Z, c.Y, 30, m, C.moss)
		linkStumps(Vector3.new(c.X, c.Y, c.Z) + Vector3.new(MUSH.x - c.X, 0, MUSH.z - c.Z).Unit * 13, Vector3.new(MUSH.x, c.Y, MUSH.z), c.Y, m)
		local topY = 124
		mesh("ForestTiles/Tree/TreeTrunk", Vector3.new(8, topY - c.Y + 2, 8), CFrame.new(c.X, (topY + c.Y) / 2 - 1, c.Z), C.cream, m, "Stalk")
		local a = 0
		local y = c.Y + 4
		for k = 1, 7 do
			local p = around(Vector3.new(c.X, 0, c.Z), a, 10.5, y)
			local cap = mesh("DD/Mushroom1/Cap", Vector3.new(9, 3, 9), CFrame.new(p - Vector3.new(0, 1.5, 0)), if k % 2 == 0 then C.peach else C.lavender, m, "BounceCap")
			CollectionService:AddTag(cap, "SoSBouncy")
			a += 1.4
			y += 16
		end
		local lp = around(Vector3.new(c.X, 0, c.Z), a, 12, topY)
		local look = part({ Name = "Lookout", Size = Vector3.new(16, 1.4, 16), CFrame = CFrame.new(lp - Vector3.new(0, 0.7, 0)), Color = C.plank, Parent = m })
		for sx = -1, 1, 2 do
			for sz = -1, 1, 2 do
				part({ Name = "Post", Size = Vector3.new(0.8, 4, 0.8), CFrame = look.CFrame * CFrame.new(sx * 7.5, 2.7, sz * 7.5), Color = C.plankDark, Parent = m })
			end
		end
		pad("Start", Vector3.new(c.X, c.Y, c.Z) + Vector3.new(-9, 0, 4), 6, C.lamp, m)
		pad("Finish", lp, 6, C.spring, m)
		hangingLantern(lp + Vector3.new(0, 12, 0), topY + 5, m)
	end
	task.wait()

	-- 5. Echo Stones: five stones in a ring in the big round room of the Root
	-- Tunnels. Step on the hum stone in the middle, then on the stones in the
	-- order they light up.
	do
		local m = course("EchoStones")
		local c = Vector3.new(2060, 400, 615)
		local hs = part({ Name = "Start", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.6, 5, 5), CFrame = CFrame.new(c + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = C.lamp, Material = Enum.Material.Neon, CanCollide = false, CanQuery = false, Parent = m })
		light(hs, C.lamp, 10, 0.5)
		for i = 1, 5 do
			local p = around(c, (i - 1) / 5 * 2 * math.pi + 0.3, 11, c.Y)
			local s = part({ Name = "Stone" .. i, Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.5, 6, 6), CFrame = CFrame.new(p + Vector3.new(0, 0.25, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = C.altarDim, Material = Enum.Material.SmoothPlastic, CanCollide = false, CanQuery = false, Parent = m })
			light(s, C.crystal, 9, 0).Name = "Glow"
		end
	end
	task.wait()

	-- 6. Breeze Race: Breezy the wind sprite waits at the foot of Cliffside.
	-- Talk to it and it counts you in, then races you up the terraces to the
	-- top one. Beat it once and a Breeze Lift swirls at the top for you: a wind
	-- column to ride up and glide across to The Canopy.
	do
		local m = course("BreezeRace")
		local ter = {
			{ x = -96, z = -78, top = 24 },
			{ x = -126, z = -110, top = 24 },
			{ x = -156, z = -94, top = 40 }, -- beside the chimney, not through it
			{ x = -170, z = -130, top = 56 },
			{ x = -140, z = -168, top = 72 },
			{ x = -188, z = -176, top = 88 },
		}
		-- Where Breezy waits: on the first terrace, off the path in from the
		-- log bridge.
		local start = Vector3.new(-106, 23, -78)
		part({ Name = "Start", Size = Vector3.new(2, 2, 2), CFrame = CFrame.new(start), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, Parent = m })
		-- Its route: just above each terrace, raised wherever it would clip
		-- a trunk, a ledge or the chimney.
		local cast = RaycastParams.new()
		cast.FilterType = Enum.RaycastFilterType.Exclude
		cast.FilterDescendantsInstances = { root:FindFirstChild("Goo"), root:FindFirstChild("Ambience"), m }
		local pts = { start + Vector3.new(0, 4, 0) }
		for i = 2, #ter do
			table.insert(pts, Vector3.new(ter[i].x, ter[i].top + 7, ter[i].z))
		end
		for i = 2, #pts do
			for _ = 1, 10 do
				local d = pts[i] - pts[i - 1]
				if not workspace:Spherecast(pts[i - 1], 2, d, cast) then
					break
				end
				pts[i] += Vector3.new(0, 3, 0)
			end
		end
		for i = 2, #pts do
			part({ Name = "Way" .. (i - 1), Size = Vector3.new(1, 1, 1), Position = pts[i], Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, Parent = m })
		end
		-- The finish is the top terrace's highest stone; the Breeze Lift stands
		-- on its lower step, the side toward The Canopy.
		pad("Finish", Vector3.new(-196, 88, -174), 8, C.spring, m)
		local lift = part({ Name = "BreezeLift", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 10, 10), CFrame = CFrame.new(-180, 82.25, -179) * CFrame.Angles(0, 0, math.rad(90)), Color = rgb(210, 240, 236), Material = Enum.Material.Glass, Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, Parent = m })
		lift:SetAttribute("Radius", 5)
		lift:SetAttribute("Bottom", 81)
		lift:SetAttribute("Top", HOLLOW.canopyTop + 55)
	end
	task.wait()

	-- 7. Pinecone Tumble: a long mossy slope climbing south from the Mossy
	-- Crossing to a lookout. Pinecones roll down it now and then.
	do
		local m = course("PineconeTumble")
		local d = Vector3.new(math.cos(math.rad(105)), 0, math.sin(math.rad(105)))
		local right = Vector3.new(-d.Z, 0, d.X)
		local lo = d * 64 + Vector3.new(0, CLEARING_TOP, 0)
		local hi = d * 150 + Vector3.new(0, 58, 0)
		part({ Name = "Landing", Size = Vector3.new(18, 2, 10), CFrame = CFrame.lookAt(lo - d * 4 - Vector3.new(0, 1, 0), lo - Vector3.new(0, 1, 0)), Color = C.moss, Material = Enum.Material.Grass, Parent = m })
		local mid = (lo + hi) / 2
		local ramp = part({ Name = "Slope", Size = Vector3.new(16, 2, (hi - lo).Magnitude + 1), CFrame = CFrame.lookAt(mid, hi) * CFrame.new(0, -1, 0), Color = C.sage, Material = Enum.Material.Grass, Parent = m })
		for s = -1, 1, 2 do
			part({ Name = "Rail", Size = Vector3.new(1.4, 3, ramp.Size.Z), CFrame = ramp.CFrame * CFrame.new(s * 8.7, 1.5, 0), Color = C.bark, Material = Enum.Material.Wood, Parent = m })
		end
		for i = 1, 4 do
			local p = lo:Lerp(hi, i / 5)
			local h = p.Y - GOO_TOP + 2
			mesh("ForestTiles/Tree/TreeTrunk", Vector3.new(5, h, 5), CFrame.new(p.X, p.Y - 2 - h / 2, p.Z), C.bark, m, "Support")
		end
		local top = part({ Name = "Lookout", Size = Vector3.new(20, 2, 20), CFrame = CFrame.lookAt(hi + d * 10 - Vector3.new(0, 1, 0), hi + d * 20 - Vector3.new(0, 1, 0)), Color = C.moss, Material = Enum.Material.Grass, Parent = m })
		island(top.Position.X, top.Position.Z, 58, 24, m, C.moss)
		pad("Start", lo - d * 4, 6, C.lamp, m)
		pad("Finish", hi + d * 12, 7, C.spring, m)
		part({ Name = "ConeSpawn", Size = Vector3.new(1, 1, 1), Position = hi - d * 3 + Vector3.new(0, 4, 0), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, Parent = m })
	end
end

---------------------------------------------------------------------------
-- Lighting: calm, hushed and cosy, a little muted
---------------------------------------------------------------------------

function M.lighting()
	Lighting.ClockTime = 16.8
	Lighting.Brightness = 1.7
	Lighting.Ambient = rgb(112, 108, 128)
	Lighting.OutdoorAmbient = rgb(150, 146, 168)
	Lighting.EnvironmentDiffuseScale = 0.4
	Lighting.EnvironmentSpecularScale = 0.1
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.6
	local atm = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
	atm.Density = 0.36
	atm.Offset = 0.12
	atm.Color = rgb(200, 194, 216) -- grey-lavender haze
	atm.Decay = rgb(150, 144, 176)
	atm.Glare = 0
	atm.Haze = 1.4
	atm.Parent = Lighting
	local bloom = Lighting:FindFirstChildOfClass("BloomEffect") or Instance.new("BloomEffect")
	bloom.Intensity = 0.35
	bloom.Size = 26
	bloom.Threshold = 1.4
	bloom.Parent = Lighting
	local rays = Lighting:FindFirstChildOfClass("SunRaysEffect") or Instance.new("SunRaysEffect")
	rays.Intensity = 0.04
	rays.Spread = 0.6
	rays.Parent = Lighting
	local cc = Lighting:FindFirstChild("SoSForestMood") or Instance.new("ColorCorrectionEffect")
	cc.Name = "SoSForestMood"
	cc.Saturation = -0.2
	cc.Contrast = -0.05
	cc.TintColor = rgb(250, 246, 255)
	cc.Parent = Lighting
	-- Dust motes and fireflies drifting through the middle of the forest.
	setup(false)
	local f = area("Ambience")
	local air = part({ Name = "Motes", Size = Vector3.new(500, 80, 500), Position = Vector3.new(0, 50, 0), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, Parent = f })
	local pe = Instance.new("ParticleEmitter")
	pe.Color = ColorSequence.new(rgb(255, 236, 190))
	pe.LightEmission = 0.8
	pe.Size = NumberSequence.new(0.18)
	pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.3), NumberSequenceKeypoint.new(1, 1) })
	pe.Lifetime = NumberRange.new(6, 10)
	pe.Rate = 60
	pe.Speed = NumberRange.new(0.3, 1)
	pe.SpreadAngle = Vector2.new(180, 180)
	pe.Parent = air
	local leaves = pe:Clone()
	leaves.Name = "FallingLeaves"
	leaves.Color = ColorSequence.new(C.sage)
	leaves.LightEmission = 0
	leaves.Size = NumberSequence.new(0.5)
	leaves.Rate = 6
	leaves.Speed = NumberRange.new(2, 3)
	leaves.EmissionDirection = Enum.NormalId.Bottom
	leaves.RotSpeed = NumberRange.new(-60, 60)
	leaves.Parent = air
end

-- The clean-slate map: puts the current forest away in ServerStorage (as
-- SoSPlanet_Old) and builds the blockout: ground, landmarks, capsules, doors,
-- checkpoints and characters, with no decoration.
function M.blockout()
	local t = os.clock()
	local old = workspace:FindFirstChild("SoSPlanet")
	if old then
		local prev = game:GetService("ServerStorage"):FindFirstChild("SoSPlanet_Old")
		if prev then
			prev:Destroy()
		end
		old.Name = "SoSPlanet_Old"
		old.Parent = game:GetService("ServerStorage")
	end
	M.goo()
	M.ground()
	for _, name in ipairs({ "crossing", "vaultClearing", "landing", "roots", "lanternWalk", "mushroomShelf", "cliffside", "theRock", "hollowTree", "interiors", "challenges", "sideChallenges", "lighting" }) do
		M[name]()
		task.wait()
	end
	local n = 0
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("BasePart") then
			n += 1
		end
	end
	return string.format("Built the blockout: %d parts in %.1f s", n, os.clock() - t)
end

function M.build()
	local t = os.clock()
	M.goo()
	task.wait()
	M.crossing()
	task.wait()
	M.vaultClearing()
	task.wait()
	M.landing()
	task.wait()
	M.roots()
	task.wait()
	M.lanternWalk()
	task.wait()
	M.mushroomShelf()
	M.cliffside()
	M.theRock()
	task.wait()
	M.hollowTree()
	task.wait()
	M.edge()
	M.interiors()
	M.challenges()
	M.sideChallenges()
	M.links()
	task.wait()
	M.forestFill()
	M.lighting()
	local base = workspace:FindFirstChild("Baseplate")
	if base then
		base.Transparency = 1
		base.CanCollide = false
	end
	local n = 0
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("BasePart") then
			n += 1
		end
	end
	return string.format("Built the forest: %d parts in %.1f s", n, os.clock() - t)
end

return M

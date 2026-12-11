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
	Inside the Cliff, Inside the Hollow Tree and the Burrow are built far off
	the map: walk into a door to be taken there, and out again.
	.challenges() places the Peeper's hiding spots (round the Mossy Crossing), and .sideChallenges()
	builds the two side challenges, Breezy's Race and the Echo Stones.

	Gameplay hangs on named, tagged pieces, not on the models:
	  SoSPlanet.Markers: Spawn, Vault, Capsule1..10, the door arrivals
	    (TunnelIn/Out, HollowIn/Out/Back, RockIn/Out/Back), PeeperHome and
	    PeeperSpot1..3.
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
-- Where the three rooms are built, far off the map.
local BURROW = Vector3.new(2000, 400, 600)
local HOLLOW_INSIDE = Vector3.new(1900, 400, -600)
local ROCK_INSIDE = Vector3.new(1900, 400, -1200)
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
	local rocky = typeof(src) == "string" and (src:find("Rock") or src:find("Boulder") or src:find("Stone Map/wall")) and not o.noFacet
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
	if rocky then
		c:SetAttribute("Facet", true) -- swapped for low-poly triangles later
	end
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
	if path:find("Stone Map") then
		m:SetAttribute("Facet", true) -- swapped for low-poly triangles later
		m:SetAttribute("FacetKind", if path:find("FLOOR") then "slab" elseif size.Y > 1.5 * math.max(size.X, size.Z) then "column" else "boulder")
	end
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
local shapes -- the ground shapes, read from the place once per run
local dirty = {} -- ground chunks to redraw

local function setup(fresh)
	root = workspace:FindFirstChild("SoSPlanet")
	if fresh then
		workspace.Terrain:Clear()
		shapes = nil
		dirty = {}
		if root then
			root:Destroy()
			root = nil
		end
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
local clearGround -- defined with the ground below
local function area(name)
	local old = root:FindFirstChild(name)
	if old then
		clearGround(old)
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

-- The ground is one solid low-poly piece, not stacked tiles. Each fill
-- is recorded by an invisible "GroundShape" part in its area (attributes Kind,
-- Fill, Mat and its size). The ground itself is drawn as one low-poly height map
-- in the "Ground" model, in 64-stud chunks: each grid point takes the highest
-- shape over it, flat tops become plain flat parts and slopes become faceted
-- triangles (two wedges each) that share their edges, so there are no seams to
-- fall through. Off the edge of the ground the mesh slopes down into the goo,
-- grass on gentle slopes and earth on steep ones. Every builder function
-- redraws the chunks it touched when it finishes (see the end of the file).
local GROUND_BOTTOM = -12
local function groundMat(color)
	if color == C.sage then
		return "LeafyGrass"
	elseif color == C.earth then
		return "Ground"
	end
	return "Grass"
end
local function shapeInfo(p)
	local kind, cf = p:GetAttribute("Kind"), p:GetAttribute("Fill")
	local s = { p = p, kind = kind, cf = cf, mat = p:GetAttribute("Mat") }
	if kind == "Cylinder" or kind == "Ball" then
		s.r = p:GetAttribute("Radius")
		s.top = if kind == "Ball" then cf.Y + s.r else cf.Y + p:GetAttribute("Height") / 2
		s.lo = Vector2.new(cf.X - s.r, cf.Z - s.r)
		s.hi = Vector2.new(cf.X + s.r, cf.Z + s.r)
	else
		s.size = p:GetAttribute("BlockSize")
		local h = s.size / 2
		local mn, mx = Vector3.one * math.huge, -Vector3.one * math.huge
		for sx = -1, 1, 2 do
			for sy = -1, 1, 2 do
				for sz = -1, 1, 2 do
					local w = cf:PointToWorldSpace(Vector3.new(h.X * sx, h.Y * sy, h.Z * sz))
					mn = mn:Min(w)
					mx = mx:Max(w)
				end
			end
		end
		s.lo = Vector2.new(mn.X, mn.Z)
		s.hi = Vector2.new(mx.X, mx.Z)
		s.top = mx.Y
		s.bottom = mn.Y
		s.n = cf.UpVector
		s.p0 = cf:PointToWorldSpace(Vector3.new(0, h.Y, 0))
	end
	return s
end
local function allShapes()
	if not shapes then
		shapes = {}
		for _, d in ipairs(root:GetDescendants()) do
			if d.Name == "GroundShape" then
				table.insert(shapes, shapeInfo(d))
			end
		end
	end
	return shapes
end
local function heightOf(s, x, z)
	if s.kind == "Block" then
		local n = s.n
		if math.abs(n.Y) > 0.3 then
			local y = s.p0.Y - (n.X * (x - s.p0.X) + n.Z * (z - s.p0.Z)) / n.Y
			local l = s.cf:PointToObjectSpace(Vector3.new(x, y, z))
			if math.abs(l.X) <= s.size.X / 2 and math.abs(l.Z) <= s.size.Z / 2 then
				return y
			end
		end
		return nil
	end
	local dx, dz = x - s.cf.X, z - s.cf.Z
	local d2 = dx * dx + dz * dz
	if d2 <= s.r * s.r then
		return if s.kind == "Ball" then s.cf.Y + math.sqrt(s.r * s.r - d2) else s.top
	end
	return nil
end
local CHUNK = 64
local GOO_FLOOR = -2
local function markDirty(lo, hi)
	for cx = math.floor((lo.X - 17) / CHUNK), math.floor((hi.X + 17) / CHUNK) do
		for cz = math.floor((lo.Y - 17) / CHUNK), math.floor((hi.Y + 17) / CHUNK) do
			dirty[cx .. "," .. cz] = { cx, cz }
		end
	end
end
local function gridOf(cx, cz)
	local mx, mz = (cx + 0.5) * CHUNK, (cz + 0.5) * CHUNK
	local d2 = mx * mx + mz * mz
	return if d2 < 250 * 250 then 8 elseif d2 < 330 * 330 then 16 else 32
end
local function hash(a, b)
	local n = math.sin(a * 127.1 + b * 311.7) * 43758.5453
	return n - math.floor(n)
end
local function surface(cands, x, z)
	local H, mat
	for _, s in ipairs(cands) do
		if s.mat ~= "Air" then
			local h = heightOf(s, x, z)
			if h and (not H or h > H) then
				H, mat = h, s.mat
			end
		end
	end
	if H then
		for _, s in ipairs(cands) do
			if s.mat == "Air" and heightOf(s, x, z) then
				H = math.min(H, s.bottom)
			end
		end
	end
	return H, mat
end
local GROUND_COLOR = { Grass = C.moss, LeafyGrass = C.sage, Ground = C.earth }
local function shade(color, a, b)
	local k = 0.94 + hash(a, b) * 0.1
	return Color3.new(math.min(color.R * k, 1), math.min(color.G * k, 1), math.min(color.B * k, 1))
end
local function tri(a, b, c, color, parent, o)
	local ab, ac, bc = b - a, c - a, c - b
	local abd, acd, bcd = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)
	if abd > acd and abd > bcd then
		c, a = a, c
	elseif acd > bcd and acd > abd then
		a, b = b, a
	end
	ab, ac, bc = b - a, c - a, c - b
	local cr = ac:Cross(ab)
	if cr.Magnitude < 0.01 then
		return
	end
	local right = cr.Unit
	local up = bc:Cross(right).Unit
	local back = bc.Unit
	local height = math.abs(ab:Dot(up))
	local T = o and o.T or 2
	local down
	if o and o.into then
		down = if right:Dot(o.into) > 0 then right else -right
	else
		down = if right.Y < 0 then right else -right
	end
	for k = 1, 2 do
		local depth = math.abs((if k == 1 then ab else ac):Dot(back))
		if height > 0.05 and depth > 0.05 then
			local mid = (if k == 1 then (a + b) / 2 else (a + c) / 2) + down * (T / 2)
			local r, bk = if k == 1 then right else -right, if k == 1 then back else -back
			local w = part({ Class = "WedgePart", Name = "Facet", Size = Vector3.new(T, height, depth), CFrame = CFrame.fromMatrix(mid, r, up, bk), Color = color, Material = Enum.Material.SmoothPlastic, Parent = parent })
			if o and o.collide == false then
				w.CanCollide = false
				w.CanTouch = false
			end
			if o and o.query == false then
				w.CanQuery = false
			end
		end
	end
end
-- Low-poly solids for rocks, cliffs and stone ledges. The rock models from
-- the packs (and the stone ledges) are marked with a "Facet" attribute when
-- they are placed; once a builder function finishes, facetize() swaps each
-- marked piece for flat-coloured triangles that fill the same box:
--   "boulder" - a lumpy gem shape (small rocks and boulders),
--   "column"  - a tall faceted pillar (cliff rocks, terraces, ridges),
--   "slab"    - a flat-topped stone you can stand on (pillar caps, ledges).
local facetSeed = 0
local function facetSolid(cf, size, color, parent, kind, o)
	facetSeed += 1
	local sd = facetSeed * 7.31
	local hx, hy, hz = size.X / 2, size.Y / 2, size.Z / 2
	local per = 2 * math.pi * math.sqrt((hx * hx + hz * hz) / 2)
	local small = math.max(hx, hz) < 4
	local n = math.clamp(math.floor(per / 14 + 0.5), if small then 5 else 6, if kind == "column" then 9 else 12)
	-- Rings of corners up the piece: { height, size, twist, dent, wobble }.
	local rings
	if kind == "slab" then
		rings = { { -hy, 0.9, 0.5, 0.06, 0 }, { hy, 1, 0, 0.07, 0 } }
	elseif kind == "column" then
		local k = math.clamp(math.floor(size.Y / 24), 1, 4)
		rings = {}
		for i = 0, k do
			table.insert(rings, { -hy + i / k * 2 * hy, if i == k then 0.88 else 1, (i % 2) * 0.5, 0.1, if i == 0 or i == k then 0 else 0.25 / k })
		end
	elseif small then
		rings = { { -hy, 0.85, 0, 0.12, 0 }, { hy * 0.4, 0.72, 0.5, 0.14, 0.08 } }
	else
		rings = { { -hy, 0.8, 0, 0.1, 0 }, { -hy * 0.15, 1, 0.5, 0.12, 0.06 }, { hy * 0.62, 0.64, 0, 0.14, 0.05 } }
	end
	local R = {}
	for i, rg in ipairs(rings) do
		R[i] = {}
		for j = 0, n - 1 do
			local a = (j + rg[3]) / n * 2 * math.pi
			local f = rg[2] * (1 - rg[4] * hash(sd + i * 3.1, j * 1.7))
			local y = rg[1] + (hash(sd + j * 2.3, i * 5.9) - 0.5) * 2 * rg[5] * hy
			R[i][j] = cf:PointToWorldSpace(Vector3.new(math.cos(a) * hx * f, y, math.sin(a) * hz * f))
		end
	end
	local flatTop = kind ~= "boulder"
	local apex = cf:PointToWorldSpace(if flatTop then Vector3.new(0, rings[#rings][1], 0) else Vector3.new((hash(sd, 9.1) - 0.5) * hx * 0.3, hy, (hash(sd, 4.7) - 0.5) * hz * 0.3))
	local centre = cf.Position
	local T = math.clamp(math.min(hx, hy, hz) * 0.6, 0.5, 3)
	local opts = { T = T, collide = o.collide, query = o.query }
	local function face(a, b, c, i, j)
		local nrm = (b - a):Cross(c - a)
		local ny = if nrm.Magnitude > 0 then math.abs(nrm.Unit.Y) else 0
		local col = shade(if ny > 0.8 then color:Lerp(Color3.new(1, 1, 1), 0.06) else color, sd + i, j)
		opts.into = centre - (a + b + c) / 3
		tri(a, b, c, col, parent, opts)
	end
	for i = 1, #R - 1 do
		for j = 0, n - 1 do
			local j1 = (j + 1) % n
			local a, b, c, d = R[i][j], R[i][j1], R[i + 1][j], R[i + 1][j1]
			face(a, b, d, i, j)
			face(a, d, c, i + 0.5, j)
		end
	end
	local top = R[#R]
	for j = 0, n - 1 do
		face(top[j], top[(j + 1) % n], apex, #R + 1, j)
	end
end

local function facetize()
	local list = {}
	for _, d in ipairs(root:GetDescendants()) do
		if d:GetAttribute("Facet") then
			table.insert(list, d)
		end
	end
	for i, d in ipairs(list) do
		if d.Parent then
			local holder = d
			if d:IsA("BasePart") then
				holder = folder(d.Name, d.Parent)
			end
			for _, p in ipairs(partsOf(d)) do
				if p ~= d and not p:IsA("MeshPart") then
					continue -- not rock (a rune or a light on it)
				end
				local s = p.Size
				local kind = d:GetAttribute("FacetKind") or (if p.Name == "FLOOR" then "slab" elseif s.Y > 1.5 * math.max(s.X, s.Z) then "column" else "boulder")
				facetSolid(p.CFrame, s, p.Color, holder, kind, { collide = p.CanCollide, query = p.CanQuery })
				p:Destroy()
			end
			if d.Parent then
				d:SetAttribute("Facet", nil)
			end
			if i % 8 == 0 then
				task.wait()
			end
		end
	end
end

-- A flat-topped stone ledge (faceted when the builder finishes).
local function slabPart(props)
	local p = part(props)
	p:SetAttribute("Facet", true)
	p:SetAttribute("FacetKind", "slab")
	return p
end

-- A faceted round lid: flat (rise 0) for a floor, or a low cone for a roof or
-- the top of a crag. `into` is the side the triangles get their thickness on.
local function facetCap(center, r, n, rise, colors, parent, into, name)
	local m = folder(name or "Cap", parent)
	local sd = center.X * 0.21 + center.Z * 0.07 + center.Y
	local outer, inner = {}, {}
	for k = 0, n - 1 do
		local a = k / n * 2 * math.pi
		local rr = r / math.cos(math.pi / n) * (if rise == 0 then 1 else 1 - 0.06 * hash(sd + k, 1.7))
		outer[k] = center + Vector3.new(math.cos(a) * rr, 0, math.sin(a) * rr)
		local a2 = (k + 0.5) / n * 2 * math.pi
		local ri = r * 0.55 * (1 - 0.12 * hash(sd + k, 4.1))
		inner[k] = center + Vector3.new(math.cos(a2) * ri, rise * (0.45 + 0.3 * hash(sd, k)), math.sin(a2) * ri)
	end
	local apex = center + Vector3.new(0, rise, 0)
	local opts = { into = into, T = 2 }
	for k = 0, n - 1 do
		local k1 = (k + 1) % n
		local col = colors[math.floor(hash(sd + k * 1.3, 2.9) * #colors) + 1]
		tri(outer[k], outer[k1], inner[k], shade(col, sd + k, 1), m, opts)
		tri(outer[k1], inner[k1], inner[k], shade(col, sd + k, 2), m, opts)
		tri(inner[k], inner[k1], apex, shade(col, sd + k, 3), m, opts)
	end
	return m
end

local function drawChunk(cx, cz, holder)
	local name = "G" .. cx .. "_" .. cz
	local old = holder:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	local x0, z0 = cx * CHUNK, cz * CHUNK
	local cands = {}
	for _, s in ipairs(allShapes()) do
		if s.lo.X <= x0 + CHUNK + 1 and s.hi.X >= x0 - 1 and s.lo.Y <= z0 + CHUNK + 1 and s.hi.Y >= z0 - 1 then
			table.insert(cands, s)
		end
	end
	if #cands == 0 then
		return
	end
	local G = gridOf(cx, cz)
	local n = CHUNK // G
	local V = {}
	local any = false
	for i = 0, n do
		V[i] = {}
		for j = 0, n do
			local x, z = x0 + i * G, z0 + j * G
			local H, mat = surface(cands, x, z)
			V[i][j] = { x = x, z = z, y = H or GOO_FLOOR, has = H ~= nil, mat = mat }
			any = any or H ~= nil
		end
	end
	if not any then
		return
	end
	local function fix(G2, get)
		local step = G2 // G
		if step <= 1 then
			return
		end
		for k = 1, n - 1 do
			local r = k % step
			if r ~= 0 then
				local v, p, q = get(k), get(k - r), get(k - r + step)
				v.y = p.y + (q.y - p.y) * r / step
				v.has = p.has or q.has
				v.mat = v.mat or p.mat or q.mat
			end
		end
	end
	fix(gridOf(cx - 1, cz), function(k) return V[0][k] end)
	fix(gridOf(cx + 1, cz), function(k) return V[n][k] end)
	fix(gridOf(cx, cz - 1), function(k) return V[k][0] end)
	fix(gridOf(cx, cz + 1), function(k) return V[k][n] end)
	local function flat(i, j)
		local a, b, c, d = V[i][j], V[i + 1][j], V[i][j + 1], V[i + 1][j + 1]
		return a.has and b.has and c.has and d.has and math.abs(a.y - b.y) < 0.01 and math.abs(a.y - c.y) < 0.01 and math.abs(a.y - d.y) < 0.01 and a.mat == b.mat and a.mat == c.mat and a.mat == d.mat
	end
	local F = {}
	for i = 0, n - 1 do
		F[i] = {}
		for j = 0, n - 1 do
			F[i][j] = flat(i, j)
		end
	end
	for i = 1, n - 1 do
		for j = 1, n - 1 do
			if not (F[i - 1][j - 1] or F[i][j - 1] or F[i - 1][j] or F[i][j]) then
				local v = V[i][j]
				local gx, gz = (x0 + i * G) / G, (z0 + j * G) / G
				local x = v.x + (hash(gx, gz) - 0.5) * G * 0.4
				local z = v.z + (hash(gz + 7, gx + 3) - 0.5) * G * 0.4
				local H, mat = surface(cands, x, z)
				v.x, v.z, v.y, v.has, v.mat = x, z, H or GOO_FLOOR, H ~= nil, mat
			end
		end
	end
	local m = folder(name, holder)
	for j = 0, n - 1 do
		local i = 0
		while i < n do
			if F[i][j] then
				local i1 = i
				while i1 + 1 < n and F[i1 + 1][j] and V[i1 + 1][j].y == V[i][j].y and V[i1 + 1][j].mat == V[i][j].mat do
					i1 += 1
				end
				local v = V[i][j]
				local len = (i1 - i + 1) * G
				part({ Name = "Flat", Size = Vector3.new(len, 3, G), CFrame = CFrame.new(x0 + i * G + len / 2, v.y - 1.5, z0 + (j + 0.5) * G), Color = shade(GROUND_COLOR[v.mat] or C.moss, x0 + i, z0 + j), Material = Enum.Material.SmoothPlastic, Parent = m })
				i = i1 + 1
			else
				local a, b, c, d = V[i][j], V[i + 1][j], V[i][j + 1], V[i + 1][j + 1]
				if a.has or b.has or c.has or d.has then
					local P = function(v)
						return Vector3.new(v.x, v.y, v.z)
					end
					local tris = if hash(x0 + i, z0 + j) < 0.5 then { { a, b, d }, { a, d, c } } else { { a, b, c }, { b, d, c } }
					for t, q in ipairs(tris) do
						if q[1].has or q[2].has or q[3].has then
							local pa, pb, pc = P(q[1]), P(q[2]), P(q[3])
							local nrm = (pb - pa):Cross(pc - pa)
							local ny = if nrm.Magnitude > 0 then math.abs(nrm.Unit.Y) else 1
							local top = q[1]
							for _, v in ipairs(q) do
								if v.has and (not top.has or v.y > top.y) then
									top = v
								end
							end
							local grass = GROUND_COLOR[top.mat] or C.moss
							local col = if ny > 0.85 then grass elseif ny > 0.55 then grass:Lerp(C.earth, 0.55) else C.earth:Lerp(C.rock, 0.35)
							tri(pa, pb, pc, shade(col, x0 + i * 3 + t, z0 + j), m)
						end
					end
				end
				i += 1
			end
		end
	end
end
local function flushGround()
	if not next(dirty) then
		return
	end
	local holder = root:FindFirstChild("Ground") or folder("Ground", root)
	local k = 0
	for _, c in pairs(dirty) do
		drawChunk(c[1], c[2], holder)
		k += 1
		if k % 3 == 0 then
			task.wait()
		end
	end
	dirty = {}
end
local function groundShape(kind, cf, dims, mat, parent)
	allShapes()
	local size, shape, at = nil, Enum.PartType.Block, cf
	if kind == "Cylinder" then
		size, shape, at = Vector3.new(dims.h, dims.r * 2, dims.r * 2), Enum.PartType.Cylinder, cf * CFrame.Angles(0, 0, math.rad(90))
	elseif kind == "Ball" then
		size, shape = Vector3.one * dims.r * 2, Enum.PartType.Ball
	else
		size = dims.size
	end
	local p = part({ Name = "GroundShape", Shape = shape, Size = size, CFrame = at, Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Parent = parent })
	p:SetAttribute("Kind", kind)
	p:SetAttribute("Fill", cf)
	p:SetAttribute("Mat", mat)
	if dims.h then
		p:SetAttribute("Height", dims.h)
	end
	if dims.r then
		p:SetAttribute("Radius", dims.r)
	end
	if dims.size then
		p:SetAttribute("BlockSize", dims.size)
	end
	local s = shapeInfo(p)
	table.insert(shapes, s)
	markDirty(s.lo, s.hi)
	return p
end
clearGround = function(model)
	local keep = {}
	for _, s in ipairs(allShapes()) do
		if s.p:IsDescendantOf(model) then
			markDirty(s.lo, s.hi)
		else
			table.insert(keep, s)
		end
	end
	shapes = keep
end
-- Where the ground is, flat (for keeping trees off it).
local function groundList()
	local list = {}
	for _, d in ipairs(root:GetDescendants()) do
		if d.Name == "GroundShape" and d:GetAttribute("Mat") ~= "Air" then
			local r = if d:GetAttribute("Kind") == "Block" then math.max(d.Size.X, d.Size.Z) / 2 else d:GetAttribute("Radius")
			table.insert(list, { x = d.Position.X, z = d.Position.Z, r = r })
		end
	end
	return list
end
local function groundIn(list, x, z, half)
	for _, g in ipairs(list) do
		local dx = math.max(math.abs(g.x - x) - half, 0)
		local dz = math.max(math.abs(g.z - z) - half, 0)
		if dx * dx + dz * dz < g.r * g.r then
			return true
		end
	end
	return false
end

-- A round island of ground over the goo, its grassy top at `top`.
local function island(x, z, top, width, parent, grass)
	local g = folder("Island", parent)
	local r = width * 0.46
	local mat = groundMat(grass)
	if mat == "Ground" then
		groundShape("Cylinder", CFrame.new(x, (top + GROUND_BOTTOM) / 2, z), { h = top - GROUND_BOTTOM, r = r }, "Ground", g)
	else
		groundShape("Cylinder", CFrame.new(x, (top - 3 + GROUND_BOTTOM) / 2, z), { h = top - 3 - GROUND_BOTTOM, r = r * 1.04 }, "Ground", g)
		groundShape("Cylinder", CFrame.new(x, top - 2, z), { h = 4, r = r }, mat, g)
	end
	return g
end

-- A rounded hill of grass, its highest point at `top`.
local function mound(x, z, top, r, parent, grass)
	local g = folder("Mound", parent)
	groundShape("Ball", CFrame.new(x, top - r, z), { r = r }, groundMat(grass), g)
	return g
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
-- Hollow Tree's trunk, the Rock and the Burrow. Built from flat-coloured
-- triangles with a slight dent at each corner, so it looks carved rather than
-- boarded. Openings are cut where `o.gaps` say, each { angle, bottom, top }
-- with world heights. `o.inside` means you see it from inside (a room).
local function shell(o)
	local m = folder(o.name or "Shell", o.parent)
	local n = o.sides
	local c = o.center
	local inside = o.inside
	-- Side k is centred on angle k/n (doors line up with side centres), so its
	-- corners sit half a step either side.
	local rs = (if inside then o.r - o.thick else o.r) / math.cos(math.pi / n)
	local J = o.dent or 2
	local sd = c.X * 0.37 + c.Z * 0.11
	local ROW = o.row or 9
	local function topAt(k)
		return o.top + (if o.jag then (hash(sd + (k % n) * 0.7, 3.3) - 0.5) * 2 * o.jag else 0)
	end
	-- Heights every corner column shares (so the sides join without cracks).
	local levels, edge = { c.Y }, { [c.Y] = true }
	local lowTop = o.top - (o.jag or 0) - 2
	for y = c.Y + ROW, lowTop, ROW do
		table.insert(levels, y)
	end
	for _, g in ipairs(o.gaps or {}) do
		for _, y in ipairs({ g.bottom, g.top }) do
			if y > c.Y and y < lowTop and not edge[y] then
				table.insert(levels, y)
				edge[y] = true
			end
		end
	end
	table.sort(levels)
	local function corner(k, y, isTop)
		local a = (k - 0.5) / n * 2 * math.pi
		local still = edge[y] or isTop
		local d = if still then 0 else hash(sd + (k % n) * 1.31, y * 0.173) * J
		local r = if inside then rs + d else rs - d
		-- Nudge inner corners up or down a little so the rows don't line up.
		local yy = if still then y else y + (hash(sd + (k % n) * 0.91, y * 0.31) - 0.5) * ROW * 0.5
		return Vector3.new(c.X + math.cos(a) * r, yy, c.Z + math.sin(a) * r)
	end
	local opts = { T = o.thick }
	for k = 0, n - 1 do
		local a = k / n * 2 * math.pi
		local sideTop = math.max(topAt(k), topAt(k + 1))
		local spans = { { c.Y, sideTop } }
		for _, g in ipairs(o.gaps or {}) do
			local dd = math.abs((a - g.angle + math.pi) % (2 * math.pi) - math.pi)
			if dd < math.pi / n then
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
		local dir = Vector3.new(math.cos(a), 0, math.sin(a))
		opts.into = if inside then dir else -dir
		for _, sp in ipairs(spans) do
			local ys = { sp[1] }
			for _, y in ipairs(levels) do
				if y > sp[1] + 0.5 and y < sp[2] - 0.5 then
					table.insert(ys, y)
				end
			end
			table.insert(ys, sp[2])
			for i = 1, #ys - 1 do
				local ya, yb = ys[i], ys[i + 1]
				local last = yb == sideTop
				local A, B = corner(k, ya), corner(k + 1, ya)
				local C2 = corner(k, if last then topAt(k) else yb, last)
				local D = corner(k + 1, if last then topAt(k + 1) else yb, last)
				local col = if o.colors then o.colors[math.floor(hash(sd + k * 1.7, ya * 0.23) * #o.colors) + 1] else o.color
				if hash(sd + k, i) < 0.5 then
					tri(A, B, D, shade(col, sd + k, i), m, opts)
					tri(A, D, C2, shade(col, sd + k, i + 0.5), m, opts)
				else
					tri(A, B, C2, shade(col, sd + k, i), m, opts)
					tri(B, D, C2, shade(col, sd + k, i + 0.5), m, opts)
				end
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

-- A stone column: one rock from `bottom` (default just under the goo) up to
-- `top`, with a flat stone cap. One solid piece, not a stack of small rocks.
local function pillar(x, z, top, width, parent, grassy, bottom)
	local m = folder("Pillar", parent)
	bottom = bottom or -4
	local yaw = CFrame.Angles(0, rng:NextNumber(0, 6.28), 0)
	local capH = math.clamp(width * 0.15, 2, 5)
	local h = top - capH - bottom + 0.5
	mesh("Maps/Stone Map/wall/Map Border/ROCK", Vector3.new(width, h, width), CFrame.new(x, bottom + h / 2, z) * yaw, C.rock, m, "Rock")
	mesh("Maps/Stone Map/wall/Map Border/FLOOR", Vector3.new(width * 1.1, capH, width * 1.1), CFrame.new(x, top - capH / 2, z) * yaw, if grassy ~= false then C.rockTop else C.rock, m, "Top")
	return m
end

-- A lantern checkpoint: a lantern post with a glowing pad around it.
local function checkpoint(name, pos, parent)
	-- A short, mossy stone altar with a dull gem on top. ForestService lights
	-- the gem (and its light and sparkles) once the player has reached it.
	local m = folder("Checkpoint_" .. name, parent)
	-- Clear small decoration (no collision) off the spot so the altar stands out.
	for _, ch in ipairs(parent:GetChildren()) do
		if ch:IsA("Model") and ch ~= m and not ch.Name:find("^Checkpoint_") and not ch:FindFirstChild("GroundShape") then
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
-- Kept tidy for hand modelling later: no small plants are scattered.
local TIDY = true

local function dress(center, radius, top, n, parent, list)
	if TIDY then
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
	-- A small mossy knoll where the five paths meet, shaded by one old tree.
	island(0, 0, CLEARING_TOP, 62, f, C.sage, 10)
	for k = 1, 5 do
		local a = k / 5 * 2 * math.pi + 0.2
		island(math.cos(a) * 20, math.sin(a) * 20, CLEARING_TOP, 40, f, C.sage)
	end
	-- Lower slopes around it.
	for k = 1, 4 do
		local a = k / 4 * 2 * math.pi + 0.7
		island(math.cos(a) * 44, math.sin(a) * 44, CLEARING_TOP - 8, 36, f, C.moss)
	end
	checkpoint("Mossy Crossing", Vector3.new(14, CLEARING_TOP, 18), f)
	giantTree(-14, -18, 9, 70, 46, f, { leaf = C.moss, puffs = true, name = "CrossingTree" })
	-- Capsule 9 (Peekaboo, the Peeper's): in a hollow log at the knoll's edge.
	local logP = Vector3.new(22, CLEARING_TOP, -26)
	put("DD/Log", logP, { parent = f, scale = 1.4, yaw = 60, collide = true, name = "HollowLog" })
	capsule(9, logP + Vector3.new(0, 0.5, 0))
	for _, t in ipairs({ { 20, 28, "DD/BirchTree1" }, { -22, 26, "DD/RoundTree" }, { 29, -18, "DD/BushyTree" } }) do
		put(t[3], Vector3.new(t[1], CLEARING_TOP, t[2]), { parent = f, scale = 0.9, sink = 0.6 })
	end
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
-- the little hill with the Burrow's hidden door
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

	-- The Burrow's hill: a small grassy mound at the end of the islands. A
	-- little wooden door is tucked into its side behind a bush and hanging
	-- roots; walk into it to go down into the Burrow.
	local tr = Vector3.new(150, 6, 62)
	local hill = folder("Burrow Hill", f)
	island(tr.X, tr.Z, 6, 30, f, C.moss)
	local H = Vector3.new(tr.X + 20, 0, tr.Z - 8)
	island(H.X, H.Z, 6, 34, hill, C.moss)
	mound(H.X + 2, H.Z - 2, 20, 16, hill, C.moss)
	local face = Vector3.new(tr.X - H.X, 0, tr.Z - H.Z).Unit
	local right = Vector3.new(-face.Z, 0, face.X)
	local doorBase = Vector3.new(H.X, 6, H.Z) + face * 12
	-- A dark hollow behind the door, so it reads as a way into the hill.
	part({ Name = "Hollow", Size = Vector3.new(8, 10, 8), CFrame = CFrame.lookAt(doorBase - face * 4 + Vector3.new(0, 5, 0), doorBase + Vector3.new(0, 5, 0)), Color = C.dark, Parent = hill })
	part({ Name = "Lintel", Size = Vector3.new(10, 2.5, 3), CFrame = CFrame.lookAt(doorBase + Vector3.new(0, 10, 0) + face * 0.5, doorBase + Vector3.new(0, 10, 0) + face * 2), Color = C.bark, Parent = hill })
	-- A flat bay dug into the hill in front of the door (wide enough that the
	-- low-poly ground has whole cells in it, so the doorstep is flat).
	groundShape("Block", CFrame.lookAt(doorBase + Vector3.new(0, 5, 0) + face * 4, doorBase + Vector3.new(0, 5, 0) + face * 5), { size = Vector3.new(14, 10, 20) }, "Air", hill)
	woodDoor(doorBase + face * 0.3, face, hill)
	doorPad(CFrame.lookAt(doorBase + face * 1.8 + Vector3.new(0, 4, 0), doorBase + face * 4 + Vector3.new(0, 4, 0)), Vector3.new(6, 8, 3), "TunnelIn", hill)
	arrival("TunnelOut", doorBase + face * 10, doorBase + face * 20)
	-- Hidden: a bush to one side and roots hanging over the top.
	put("DD/Bush2", doorBase + face * 3 + right * 5, { parent = hill, collide = false, scale = 1.3 })
	for k = -2, 2 do
		local p = doorBase + right * (k * 1.6) + face * 1.2
		put("DD/Kelp1", Vector3.new(p.X, doorBase.Y + 4, p.Z), { parent = hill, scale = 0.5, collide = false, yaw = 0 })
	end
	for side = -1, 1, 2 do
		local p = doorBase + right * side * 6 + Vector3.new(0, 7, 0) + face
		mesh("DD/Log/Log", Vector3.new(3, 2.5, 12), CFrame.lookAt(p, p + Vector3.new(0, -1, 0) + face * 0.6 + right * side * 0.4), C.bark, hill, "Root")
	end
	put("DD/PineTree1", Vector3.new(H.X + 2, 19.5, H.Z - 2), { parent = hill, scale = 1.1, sink = 0.5 })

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
-- Cliffside (north-west): stone terraces up to Breezy's finish (capsule 8)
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
	put("DD/PineTree2", Vector3.new(terraces[6].x - 8, terraces[6].top, terraces[6].z - 6), { parent = f, scale = 1.2, sink = 0.5 })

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

local HOLLOW = { x = 0, z = -196, w = 28, canopyTop = 140, canopyW = 130 }

function M.hollowTree()
	setup(false)
	local f = area("Hollow Tree")
	local c = Vector3.new(HOLLOW.x, 0, HOLLOW.z)
	local R = HOLLOW.w / 2
	local top = HOLLOW.canopyTop
	local isl = Vector3.new(0, 8, -152)
	island(isl.X, isl.Z, 8, 44, f, C.moss)
	checkpoint("Hollow Tree", isl + Vector3.new(12, 0, 4), f)

	-- Outside: a giant tree like the others around it, with a small wooden
	-- door between two roots. Walk into the door to go inside.
	giantTree(c.X, c.Z, HOLLOW.w, top, nil, f, { name = "HollowTrunk", trunkColor = C.bark })
	local doorDir = Vector3.new(isl.X - c.X, 0, isl.Z - c.Z).Unit
	local doorRight = Vector3.new(-doorDir.Z, 0, doorDir.X)
	island(c.X + doorDir.X * (R + 6), c.Z + doorDir.Z * (R + 6), 8, 26, f, C.moss)
	local doorBase = Vector3.new(c.X, 8, c.Z) + doorDir * (R - 0.6)
	woodDoor(doorBase, doorDir, f)
	doorPad(CFrame.lookAt(doorBase + doorDir * 1.6 + Vector3.new(0, 4, 0), doorBase + doorDir * 3 + Vector3.new(0, 4, 0)), Vector3.new(6, 8, 3), "HollowIn", f)
	arrival("HollowBack", doorBase + doorDir * 10, doorBase + doorDir * 20)
	for side = -1, 1, 2 do
		local p = doorBase + doorRight * side * 5 + doorDir * 3 + Vector3.new(0, 1.5, 0)
		mesh("DD/Log/Log", Vector3.new(3.5, 3, 10), CFrame.lookAt(p, p + doorDir + doorRight * side * 0.5 - Vector3.new(0, 0.4, 0)), C.bark, f, "Root")
	end

	-- Inside the Hollow Tree (built far away, much roomier than the trunk looks):
	-- climb fungus steps, a rope and a wall-bounce gap up the inside to the
	-- very top, where capsule 6 waits by the door out onto The Canopy.
	local H0 = HOLLOW_INSIDE
	local IR = 28
	local IN = IR - 4
	local SIDES = 20
	local height = top - 8
	local inside = folder("Inside the Hollow Tree", f)
	facetCap(H0, IN + 1, SIDES, 0, { C.earth, C.earth:Lerp(C.bark, 0.3) }, inside, Vector3.new(0, -1, 0), "Floor")
	gooPit(CFrame.new(H0 + Vector3.new(0, 0.3, 0)), Vector3.new(26, 0.6, 26), inside)
	local inA = 0
	local inDir = Vector3.new(math.cos(inA), 0, math.sin(inA))
	checkpoint("Inside the Hollow Tree", around(H0, inA - 0.55, IN - 5, H0.Y), inside)
	arrival("HollowIn", around(H0, inA, IN - 7, H0.Y), H0)
	local ang = inA - 0.2
	local yy = 6
	local n = 0
	local lastAng = ang
	while yy < height - 3 do
		n += 1
		ang += 0.85
		local p = around(H0, ang, 17, 0)
		mesh("DD/Mushroom1/Cap", Vector3.new(10, 2.6, 10), CFrame.new(p.X, H0.Y + yy - 1.3, p.Z), if n % 2 == 0 then C.peach else C.lavender, inside, "FungusStep")
		lastAng = ang
		if n == 9 then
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
	-- The top ledge, with capsule 6 and the door out.
	local exitA = snapAngle(lastAng + 0.6, SIDES)
	local exitDir = Vector3.new(math.cos(exitA), 0, math.sin(exitA))
	local topY = H0.Y + height
	local ex = around(H0, exitA, IN - 4, topY - 0.7)
	part({ Name = "TopLedge", Size = Vector3.new(14, 1.4, 10), CFrame = CFrame.lookAt(ex, Vector3.new(H0.X, ex.Y, H0.Z)), Color = C.plank, Parent = inside })
	capsule(6, ex - exitDir * 2 + Vector3.new(-exitDir.Z, 0, exitDir.X) * 4)
	shell({
		center = Vector3.new(H0.X, H0.Y - 4, H0.Z),
		r = IR,
		thick = 4,
		sides = SIDES,
		top = topY + 14,
		colors = { C.bark, C.bark:Lerp(C.trunk, 0.45), C.bark:Lerp(C.dark, 0.12) },
		parent = inside,
		name = "InsideWalls",
		inside = true,
	})
	facetCap(Vector3.new(H0.X, topY + 14, H0.Z), IR + 1, SIDES, 6, { C.bark:Lerp(C.dark, 0.3), C.bark:Lerp(C.dark, 0.4) }, inside, Vector3.new(0, 1, 0), "Roof")
	for _, d in ipairs({ { inDir, H0.Y, "HollowBack" }, { exitDir, topY, "HollowOut" } }) do
		local base = Vector3.new(H0.X, d[2], H0.Z) + d[1] * (IR - 4.4)
		local door = woodDoor(base, -d[1], inside)
		doorPad(CFrame.lookAt(base - d[1] * 1.4 + Vector3.new(0, 4, 0), base + Vector3.new(0, 4, 0)), Vector3.new(6, 8, 2), d[3], inside)
		door.Name = "Door"
	end
	darkVolume(CFrame.new(H0 + Vector3.new(0, (topY + 16 - H0.Y) / 2, 0)), Vector3.new(IR * 2 + 6, topY + 22 - H0.Y, IR * 2 + 6), inside)

	-- The Canopy: the Hollow Tree's crown, the highest place in the forest.
	-- Leaves like any tree, thick enough to walk on, with a patch of glowberry
	-- bushes in the middle (the Fuzzlings love them).
	local can = area("The Canopy")
	local hc = Vector3.new(c.X, top, c.Z)
	local crown = { { 0, 0, HOLLOW.canopyW, top } }
	for k = 1, 6 do
		local a = k / 6 * 2 * math.pi + 0.3
		table.insert(crown, { math.cos(a) * 46, math.sin(a) * 46, rng:NextNumber(40, 48), top - rng:NextNumber(0.5, 2.5) })
	end
	for i, l in ipairs(crown) do
		local w = l[3]
		local ch = w * 0.32
		mesh("ForestTiles/Tree/TreeLeaves", Vector3.new(w, ch, w), CFrame.new(hc.X + l[1], l[4] - ch / 2, hc.Z + l[2]) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0), if i % 3 == 0 then C.deep else C.moss, can, "Canopy")
	end
	for k = 1, 6 do
		local a = k / 6 * 2 * math.pi
		local p = around(hc, a, 34, 0)
		mesh("ForestTiles/Tree/TreeLeaves", Vector3.new(44, 20, 44), CFrame.new(p.X, top - 34, p.Z), C.deep, can, "Puff").CanCollide = false
	end
	-- Where the door out of the trunk lets you out, and the checkpoint.
	local outA = math.atan2(exitDir.Z, exitDir.X)
	arrival("HollowOut", around(hc, outA, 14, top), hc + exitDir * 40)
	checkpoint("The Canopy", around(hc, outA + 0.5, 20, top), can)
	-- The glowberry patch: a few bushes together, each hung with berries.
	local patch = around(hc, outA + math.pi, 16, top)
	for k = 0, 4 do
		local bp = if k == 0 then patch else patch + Vector3.new(math.cos(k * 1.57 + 0.4) * 6, 0, math.sin(k * 1.57 + 0.4) * 6)
		put("DD/Bush2", bp, { parent = can, scale = rng:NextNumber(1, 1.4), name = "GlowberryBush", tint = { Bush2 = C.deep } })
		for b = 1, 4 do
			local a = b / 4 * 2 * math.pi + k
			part({ Name = "Glowberry", Shape = Enum.PartType.Ball, Size = Vector3.new(0.9, 0.9, 0.9), Position = bp + Vector3.new(math.cos(a) * 2.2, 2.2 + (b % 2), math.sin(a) * 2.2), Color = C.peach, Material = Enum.Material.Neon, CanCollide = false, Parent = can })
		end
	end
end

---------------------------------------------------------------------------
-- The Cliff Hollow: Cliffside's tallest buttress, part of the cliff that rises
-- behind the terraces, and hollow inside. A wooden door at its foot leads in,
-- where crystal ledges and moving stone platforms climb through the dark to a
-- door high on the far side, which opens onto a stone ledge with capsule 5 and
-- a one-way zipline down to Breezy. (The code still calls it "the Rock".)
---------------------------------------------------------------------------

local ROCK = { x = -84, z = -160, r = 26, floor = 24, top = 92, sides = 16 }
-- Where the zipline from the cliff lands: the first terrace, by Breezy.
local ZIP_END = Vector3.new(-100, 24, -94)

-- A one-way zipline: posts at both ends and a rope between. Walk into the
-- top post (the invisible ZipStart, tag SoSZip, attributes From and To) and
-- the Zipline client script carries you down the rope.
local function zipline(from, to, parent)
	local m = folder("Zipline", parent)
	local a = from + Vector3.new(0, 10, 0)
	local b = to + Vector3.new(0, 7, 0)
	for _, p in ipairs({ { from, 11 }, { to, 8 } }) do
		part({ Name = "Post", Size = Vector3.new(1.2, p[2], 1.2), CFrame = CFrame.new(p[1] + Vector3.new(0, p[2] / 2, 0)), Color = C.plankDark, Parent = m })
		part({ Name = "Cap", Size = Vector3.new(2.4, 0.6, 2.4), CFrame = CFrame.new(p[1] + Vector3.new(0, p[2], 0)), Color = C.plankDark, Parent = m })
	end
	local len = (b - a).Magnitude
	part({ Name = "Rope", Shape = Enum.PartType.Cylinder, Size = Vector3.new(len, 0.35, 0.35), CFrame = CFrame.lookAt((a + b) / 2, b) * CFrame.Angles(0, math.rad(90), 0), Color = C.rope, CanCollide = false, CanQuery = false, CanTouch = false, Parent = m })
	part({ Name = "Handle", Size = Vector3.new(2.4, 0.4, 0.4), CFrame = CFrame.lookAt(a - Vector3.new(0, 0.8, 0), b - Vector3.new(0, 0.8, 0)) * CFrame.Angles(0, math.rad(90), 0), Color = C.lamp, CanCollide = false, CanQuery = false, CanTouch = false, Parent = m })
	local flat = Vector3.new(b.X - a.X, 0, b.Z - a.Z).Unit
	local pad = part({ Name = "ZipStart", Size = Vector3.new(7, 7, 7), CFrame = CFrame.lookAt(from + Vector3.new(0, 3.5, 0), from + flat * 3 + Vector3.new(0, 3.5, 0)), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, Parent = m })
	pad:SetAttribute("From", a)
	pad:SetAttribute("To", b)
	CollectionService:AddTag(pad, "SoSZip")
	-- Note anything in the rope's way (the build prints it).
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { m, root:FindFirstChild("Goo"), root:FindFirstChild("Ambience") }
	params.RespectCanCollide = true
	local hit = workspace:Spherecast(a - Vector3.new(0, 3, 0), 1.5, (b - a), params)
	m:SetAttribute("Blocked", if hit then hit.Instance:GetFullName() else "")
	return m
end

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

	-- Inside the Cliff is built far away (like the Burrow): the door at the
	-- cliff's foot brings you in, the door at the top of the climb takes you
	-- out onto the ledge high on the cliff's far side.
	local RI = ROCK_INSIDE
	local inside = folder("Inside the Cliff", f)
	part({ Name = "Floor", Size = Vector3.new(IN * 2 + 2, 4, IN * 2 + 2), CFrame = CFrame.new(RI - Vector3.new(0, 3, 0)), Color = C.dark, Parent = inside })
	gooPit(CFrame.new(RI - Vector3.new(0, 0.5, 0)), Vector3.new(IN * 2, 1, IN * 2), inside)
	local entry = around(RI, doorA, IN - 4.5, RI.Y)
	slabPart({ Name = "EntryLedge", Size = Vector3.new(20, 2, 9), CFrame = CFrame.lookAt(entry, Vector3.new(RI.X, entry.Y, RI.Z)), Color = C.rockTop, Parent = inside })
	checkpoint("Inside the Cliff", entry + doorRight * 6 + Vector3.new(0, 1, 0), inside)
	arrival("RockIn", entry - doorDir * 3 - doorRight * 4 + Vector3.new(0, 1, 0), RI)

	-- The route: crystal ledges round the walls, a stone platform gliding across
	-- the middle, a stone lift, then the last ledges up to the door out.
	local route = folder("Route", inside)
	local D = 0.643
	local a, y = doorA, RI.Y + 1
	local function ledge()
		a -= D
		y += 3.5
		local p = around(RI, a, 15, y - 1)
		local cr = mesh("ForestTiles/Tree/TreeTrunk", Vector3.new(8, 2, 8), CFrame.new(p), C.crystal, route, "CrystalLedge")
		cr.Material = Enum.Material.Glass
		cr.Transparency = 0.05
		light(cr, C.crystal, 14, 0.7)
	end
	for _ = 1, 4 do
		ledge()
	end
	a -= D
	local m0 = around(RI, a, 10, y - 0.8)
	local m1 = around(RI, a + math.pi, 10, y - 0.8)
	mover(CFrame.new(m0), Vector3.new(8, 1.6, 8), m1 - m0, 8, route)
	a += math.pi
	local land = around(RI, a, 18.5, y - 1)
	local landDir = Vector3.new(math.cos(a), 0, math.sin(a))
	slabPart({ Name = "Landing", Size = Vector3.new(16, 2, 8), CFrame = CFrame.lookAt(land, Vector3.new(RI.X, land.Y, RI.Z)), Color = C.rockTop, Parent = route })
	checkpoint("Cliff Halfway", land + Vector3.new(-landDir.Z, 0, landDir.X) * 5 + Vector3.new(0, 1, 0), inside)
	for _ = 1, 3 do
		ledge()
	end
	a -= D
	local lp = around(RI, a, 15, y - 0.8)
	mover(CFrame.new(lp), Vector3.new(8, 1.6, 8), Vector3.new(0, 15, 0), 9, route)
	y += 15
	for _ = 1, 3 do
		ledge()
	end
	a -= D
	local exitA = snapAngle(a, ROCK.sides)
	local exitDir = Vector3.new(math.cos(exitA), 0, math.sin(exitA))
	y += 2
	local ex = around(RI, exitA, IN - 4.5, y - 1)
	slabPart({ Name = "ExitLedge", Size = Vector3.new(14, 2, 9), CFrame = CFrame.lookAt(ex, Vector3.new(RI.X, ex.Y, RI.Z)), Color = C.rockTop, Parent = inside })
	local yOut = ROCK.floor + (y - RI.Y) -- the same height outside

	-- The walls and roof inside, with a door each end.
	local innerTop = y + 14
	shell({
		center = Vector3.new(RI.X, RI.Y - 4, RI.Z),
		r = ROCK.r,
		thick = 4,
		sides = ROCK.sides,
		top = innerTop,
		colors = { C.rock, C.rock:Lerp(C.dark, 0.14), C.rock:Lerp(C.cream, 0.08) },
		parent = inside,
		name = "InsideWalls",
		inside = true,
	})
	facetCap(Vector3.new(RI.X, innerTop, RI.Z), ROCK.r + 1, ROCK.sides, 6, { C.rock:Lerp(C.dark, 0.3), C.rock:Lerp(C.dark, 0.42) }, inside, Vector3.new(0, 1, 0), "Roof")
	local function closedDoor(center, dir, floorY, parent)
		local base = Vector3.new(center.X, floorY, center.Z) + dir * (ROCK.r - 4.4)
		local cf = CFrame.lookAt(base, base + dir)
		local fm = folder("Door", parent)
		part({ Name = "FrameL", Size = Vector3.new(1.2, 10, 1.4), CFrame = cf * CFrame.new(-4.2, 5, 0), Color = C.plankDark, Parent = fm })
		part({ Name = "FrameR", Size = Vector3.new(1.2, 10, 1.4), CFrame = cf * CFrame.new(4.2, 5, 0), Color = C.plankDark, Parent = fm })
		part({ Name = "FrameTop", Size = Vector3.new(9.6, 1.2, 1.4), CFrame = cf * CFrame.new(0, 10, 0), Color = C.plankDark, Parent = fm })
		part({ Name = "Planks", Size = Vector3.new(7.4, 9, 0.6), CFrame = cf * CFrame.new(0, 4.6, 0.2), Color = C.plank, Parent = fm })
		return cf
	end
	local backCf = closedDoor(RI, doorDir, RI.Y, inside)
	doorPad(backCf * CFrame.new(0, 4, 1.4), Vector3.new(8, 8, 2), "RockBack", inside)
	local outCf = closedDoor(RI, exitDir, y, inside)
	doorPad(outCf * CFrame.new(0, 4, 1.4), Vector3.new(8, 8, 2), "RockOut", inside)
	-- Crystals rising out of the goo inside.
	for k = 1, 7 do
		local ca = doorA + k / 8 * 2 * math.pi
		crystalLight(around(RI, ca, IN - 2, RI.Y - 0.5), inside, 0.06)
	end
	darkVolume(CFrame.new(RI + Vector3.new(0, (innerTop - RI.Y) / 2, 0)), Vector3.new(ROCK.r * 2 + 6, innerTop - RI.Y + 8, ROCK.r * 2 + 6), inside)

	-- Outside: the rock itself, a many-sided crag with a craggy cap, a closed
	-- door at its foot and another high on the far side.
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
	})
	-- A flat, craggy top, level with the cliff ridge behind it.
	local capM = folder("RockCap", f)
	facetCap(Vector3.new(RC.X, ROCK.top - 2, RC.Z), ROCK.r + 1, ROCK.sides, 4, { C.rock, C.rockTop }, capM, Vector3.new(0, -1, 0), "Top")
	pillar(RC.X - 6, RC.Z - 4, ROCK.top + 6, 22, capM, nil, ROCK.top)
	for k = 1, 4 do
		put(if k % 2 == 0 then "DD/Boulder1" else "DD/Rock3", around(RC, k * 1.6, ROCK.r - 6, ROCK.top + 3), { parent = capM, scale = rng:NextNumber(1.2, 1.8), sink = 1 })
	end
	put("DD/PineTree2", around(RC, 0.6, ROCK.r - 10, ROCK.top + 3), { parent = capM, scale = 1.1, sink = 0.5 })
	-- The two doors on the outside, shut: walk into the bottom one to go in.
	for _, d in ipairs({ { doorDir, ROCK.floor, true }, { exitDir, yOut, false } }) do
		local dd = d[1]
		local base = Vector3.new(RC.X, d[2], RC.Z) + dd * (ROCK.r + 0.3)
		local cf = CFrame.lookAt(base, base + dd)
		local fm = folder("Door", f)
		part({ Name = "FrameL", Size = Vector3.new(1.2, 10, 1.4), CFrame = cf * CFrame.new(-4.2, 5, 0), Color = C.plankDark, Parent = fm })
		part({ Name = "FrameR", Size = Vector3.new(1.2, 10, 1.4), CFrame = cf * CFrame.new(4.2, 5, 0), Color = C.plankDark, Parent = fm })
		part({ Name = "FrameTop", Size = Vector3.new(9.6, 1.2, 1.4), CFrame = cf * CFrame.new(0, 10, 0), Color = C.plankDark, Parent = fm })
		part({ Name = "Planks", Size = Vector3.new(7.4, 9, 0.6), CFrame = cf * CFrame.new(0, 4.6, 0.3), Color = C.plank, Parent = fm })
		if d[3] then
			doorPad(cf * CFrame.new(0, 4, -1.6), Vector3.new(8, 8, 3), "RockIn", f)
		end
	end
	-- A flat stone threshold up to the foot door.
	local th = Vector3.new(RC.X, ROCK.floor - 1, RC.Z) + doorDir * (ROCK.r + 3)
	slabPart({ Name = "Threshold", Size = Vector3.new(8, 2, 8), CFrame = CFrame.lookAt(th, th + doorDir), Color = C.rockTop, Parent = f })
	arrival("RockBack", step, step + doorDir * 10)
	-- Outside the high door: a ledge where you come out, with capsule 5 on it
	-- (you can see it glowing from the foot of Cliffside, but the only way up
	-- is through the cliff), and a zipline back down to where Breezy waits.
	local outP = Vector3.new(RC.X, yOut, RC.Z) + exitDir * (ROCK.r + 4)
	local side = Vector3.new(-exitDir.Z, 0, exitDir.X)
	slabPart({ Name = "OutLedge", Size = Vector3.new(16, 2, 14), CFrame = CFrame.lookAt(outP + exitDir * 2 - Vector3.new(0, 1, 0), outP + exitDir * 3 - Vector3.new(0, 1, 0)), Color = C.rockTop, Parent = f })
	arrival("RockOut", outP + exitDir * 1.5, outP + exitDir * 10)
	-- The zipline starts at the ledge's edge on Breezy's side, so the rope
	-- runs clear of the ledge; the capsule sits on the other side.
	local lc = outP + exitDir * 2
	local toEnd = Vector3.new(ZIP_END.X - lc.X, 0, ZIP_END.Z - lc.Z).Unit
	local rim = 8 * math.abs(toEnd:Dot(side)) + 7 * math.abs(toEnd:Dot(exitDir))
	capsule(5, lc - toEnd * 4 + exitDir * 2)
	zipline(lc + toEnd * (rim - 1.5), ZIP_END, f)
	hangingLantern(outP + Vector3.new(0, 14, 0) + exitDir * 3, yOut + 6, f)

	-- The cliff around it. At its foot, stone ground joins the door to
	-- Cliffside's lower terraces; behind, a high ridge of three long rocks runs
	-- round behind the upper terraces.
	local cliff = folder("Cliff", f)
	for _, p in ipairs({ { -100, -122, 24, 16 }, { -112, -116, 24, 14 }, { -66, -126, 22, 14 } }) do
		pillar(p[1], p[2], p[3], p[4], cliff)
	end
	local ridge = {
		{ Vector2.new(-54, -194), Vector2.new(-130, -198), 96, 30 },
		{ Vector2.new(-132, -204), Vector2.new(-210, -201), 104, 30 },
		{ Vector2.new(-220, -196), Vector2.new(-208, -88), 94, 32 },
	}
	for _, r in ipairs(ridge) do
		local a2, b2, top, thick = r[1], r[2], r[3], r[4]
		local mid = (a2 + b2) / 2
		local len = (b2 - a2).Magnitude + thick * 0.6
		local h = top + 4
		local cf = CFrame.lookAt(Vector3.new(mid.X, top - h / 2, mid.Y), Vector3.new(b2.X, top - h / 2, b2.Y))
		mesh("Maps/Stone Map/wall/Map Border/ROCK", Vector3.new(thick, h - 3, len), cf * CFrame.new(0, -1.5, 0), C.rock, cliff, "Ridge")
		mesh("Maps/Stone Map/wall/Map Border/FLOOR", Vector3.new(thick * 1.1, 4, len * 1.04), CFrame.lookAt(Vector3.new(mid.X, top - 2, mid.Y), Vector3.new(b2.X, top - 2, b2.Y)), C.rockTop, cliff, "RidgeTop")
		if mid.X < -130 then
			for k = 1, 3 do
				local p = a2:Lerp(b2, k / 4)
				put("DD/PineTree" .. rng:NextInteger(1, 2), Vector3.new(p.X + rng:NextNumber(-5, 5), top, p.Y + rng:NextNumber(-5, 5)), { parent = cliff, scale = rng:NextNumber(1, 1.4), sink = 0.5 })
			end
		end
		task.wait()
	end
	-- Boulders round the foot.
	for k = 1, 9 do
		local ba = doorA + (k + 0.5) / 10 * 2 * math.pi
		put(if k % 2 == 0 then "DD/Boulder1" else "DD/Rock3", around(RC, ba, ROCK.r + 3, GOO_TOP), { parent = f, scale = rng:NextNumber(1.6, 2.4), sink = 2 })
	end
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
	-- One smooth ramp of ground: a column at each point and a sloping slab of
	-- grass from each point to the next.
	local g = folder("Ground", m)
	for i, p in ipairs(samples) do
		local w = width * rng:NextNumber(0.9, 1.15)
		local top = math.floor(p.Y * 2 + 0.5) / 2
		groundShape("Cylinder", CFrame.new(p.X, (top - 3 + GROUND_BOTTOM) / 2, p.Z), { h = top - 3 - GROUND_BOTTOM, r = w * 0.5 }, "Ground", g)
		groundShape("Cylinder", CFrame.new(p.X, top - 2, p.Z), { h = 4, r = w * 0.44 }, "Grass", g)
		if i > 1 then
			local q = samples[i - 1]
			local A = Vector3.new(q.X, math.floor(q.Y * 2 + 0.5) / 2, q.Z)
			local B = Vector3.new(p.X, top, p.Z)
			local len = (B - A).Magnitude
			if len > 0.5 then
				groundShape("Block", CFrame.lookAt(A, B) * CFrame.new(0, -2, -len / 2), { size = Vector3.new(w * 0.82, 4, len + 2) }, "Grass", g)
			end
		end
		if i % 6 == 0 then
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
	bank("LandingToCrossing", { V(8, 10, 176), V(14, 17, 126), V(8, 24, 80), V(6, 24, 42) }, W + 4, f)
	bank("RootsToCrossing", { V(116, 6, 80), V(92, 15, 52), V(64, 24, 30), V(38, 24, 16) }, W, f)
	bank("RootsToMushroom", { V(140, 5, 68), V(132, 10, 22), V(126, 16, -30), V(122, 21, -80) }, W, f)
	bank("LanternToCrossing", { V(-100, 32, 14), V(-80, 28, 8), V(-60, 24, 4), V(-38, 24, 2) }, W - 4, f)
	bank("LanternToCliff", { V(-116, 32, -2), V(-114, 28, -32), V(-104, 23, -62) }, W - 4, f)
	bank("CrossingToCliff", { V(-28, 24, -26), V(-46, 24, -38), V(-70, 23, -56), V(-88, 23, -68) }, W, f)
	bank("CrossingToHollow", { V(4, 24, -38), V(4, 24, -70), V(0, 15, -102), V(0, 8, -128) }, W, f)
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
	local ground = groundList()
	for gx = -270, 270, 30 do
		for gz = -290, 250, 30 do
			local x, z = gx + rng:NextNumber(-9, 9), gz + rng:NextNumber(-9, 9)
			local d = math.sqrt(x * x + z * z)
			if d > 70 and d < 290 then
				local trunkW = rng:NextNumber(7, 12)
				local top = rng:NextNumber(58, 96)
				local canW = rng:NextNumber(26, 40)
				local col = workspace:GetPartBoundsInBox(CFrame.new(x, (GOO_TOP + 3 + top) / 2, z), Vector3.new(trunkW + 18, top - GOO_TOP - 3, trunkW + 18), check)
				local crown = #col == 0 and not groundIn(ground, x, z, (trunkW + 18) / 2) and workspace:GetPartBoundsInBox(CFrame.new(x, top - 4, z), Vector3.new(canW + 10, 24, canW + 10), check)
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
	local spots = { { -70, 90 }, { 60, 110 }, { -40, 130 }, { 100, -50 }, { 70, -160 }, { -200, 10 }, { -230, -60 }, { 40, -250 }, { -90, -250 } }
	for _, s in ipairs(spots) do
		giantTree(s[1], s[2], rng:NextNumber(8, 14), rng:NextNumber(60, 100), rng:NextNumber(30, 50), f, { leaf = C.sage, canopySolid = false })
	end
end

---------------------------------------------------------------------------
-- The Burrow (far off the map, through the hidden door in the hill in The Roots)
---------------------------------------------------------------------------

function M.interiors()
	setup(false)
	local f = area("Secret Interiors")
	for _, name in ipairs({ "Batling1", "Batling2", "Batling3" }) do
		unmark(name)
	end

	-- The Burrow: one round room under the little hill in The Roots, lit only by
	-- your lantern and a few glowing mushrooms. The Echo Stones are in the
	-- middle; win them and capsule 7 appears there. The door you came in by
	-- takes you back out.
	local T0 = BURROW
	local bur = folder("The Burrow", f)
	bur:SetAttribute("Dark", true)
	local RR, HIGH = 24, 18
	facetCap(T0, RR + 1, 24, 0, { C.earth, C.earth:Lerp(C.bark, 0.25) }, bur, Vector3.new(0, -1, 0), "RoomFloor")
	facetCap(T0 + Vector3.new(0, HIGH, 0), RR + 2, 24, 4, { C.earth:Lerp(C.dark, 0.2), C.bark:Lerp(C.dark, 0.2) }, bur, Vector3.new(0, 1, 0), "RoomRoof")
	shell({
		center = T0 - Vector3.new(0, 1, 0),
		r = RR + 2,
		thick = 2,
		sides = 24,
		top = T0.Y + HIGH + 1,
		row = 7,
		colors = { C.bark, C.earth, C.bark:Lerp(C.earth, 0.5) },
		parent = bur,
		name = "Walls",
		inside = true,
	})
	-- Roots hanging from the roof.
	for k = 1, 10 do
		local a = k / 10 * 2 * math.pi + 0.2
		local p = around(T0, a, rng:NextNumber(8, RR - 3), T0.Y + HIGH - 3)
		mesh("ForestTiles/Tree/TreeTrunk", Vector3.new(1, 6, 1), CFrame.new(p), C.bark, bur, "HangingRoot").CanCollide = false
	end
	-- Glowing mushrooms low on the walls.
	for k = 1, 6 do
		local a = k / 6 * 2 * math.pi + 0.5
		local cap = mesh("DD/Mushroom1/Cap", Vector3.new(2, 0.8, 2), CFrame.new(around(T0, a, RR - 1.5, T0.Y + 0.5)), C.crystal, bur, "GlowCap")
		cap.Material = Enum.Material.Neon
		cap.CanCollide = false
		light(cap, C.crystal, 10, 0.5)
	end
	-- The door: on the wall at angle 0, back out to the hill.
	local doorDir = Vector3.new(1, 0, 0)
	local base = T0 + doorDir * (RR - 0.4)
	woodDoor(base, -doorDir, bur)
	doorPad(CFrame.lookAt(base - doorDir * 1.4 + Vector3.new(0, 4, 0), base + Vector3.new(0, 4, 0)), Vector3.new(6, 8, 2), "TunnelOut", bur)
	arrival("TunnelIn", T0 + doorDir * (RR - 7) + Vector3.new(0, 0, 5), T0)
	checkpoint("The Burrow", T0 + doorDir * (RR - 6) + Vector3.new(0, 0, -6), bur)
	-- Capsule 7 appears in the middle once the Echo Stones are won.
	capsule(7, T0)
	darkVolume(CFrame.new(T0 + Vector3.new(0, HIGH / 2, 0)), Vector3.new(RR * 2 + 6, HIGH + 6, RR * 2 + 6), bur)
end

---------------------------------------------------------------------------
-- Shroom Hop (capsule 10): from the north edge of the Vault Clearing, a
-- winding path of bouncy mushroom caps over the goo to one big mushroom with
-- the capsule on top. Caps bounce you on landing; steer in the air to reach
-- the next one.
---------------------------------------------------------------------------

function M.shroomHop()
	setup(false)
	local f = area("Shroom Hop")
	local startP = Vector3.new(246, VAULT.top, -122)
	stump(startP.X, startP.Z, VAULT.top, 12, f)
	checkpoint("Shroom Hop", startP, f)
	local caps = {
		{ 238, 12, -137 }, { 226, 13, -148 }, { 220, 14, -163 }, { 226, 14, -178 },
		{ 216, 15, -191 }, { 222, 15, -206 }, { 236, 16, -214 }, { 244, 16, -228 },
	}
	for i, c in ipairs(caps) do
		local p = Vector3.new(c[1], c[2], c[3])
		local h = p.Y - GOO_TOP + 4
		mesh("ForestTiles/Tree/TreeTrunk", Vector3.new(2.4, h, 2.4), CFrame.new(p.X, p.Y - 1.5 - h / 2, p.Z), C.cream, f, "Stem")
		local cap = mesh("DD/Mushroom1/Cap", Vector3.new(9, 2.4, 9), CFrame.new(p.X, p.Y - 1.2, p.Z), if i % 2 == 0 then C.peach else C.lavender, f, "BouncyCap")
		CollectionService:AddTag(cap, "SoSBouncy")
	end
	local e = Vector3.new(236, 20, -244)
	local h = e.Y - GOO_TOP + 4
	mesh("ForestTiles/Tree/TreeTrunk", Vector3.new(6, h, 6), CFrame.new(e.X, e.Y - 3 - h / 2, e.Z), C.cream, f, "Stem")
	mesh("DD/Mushroom1/Cap", Vector3.new(22, 4, 22), CFrame.new(e.X, e.Y - 2, e.Z), C.peach, f, "BigCap")
	capsule(10, e)
end

---------------------------------------------------------------------------
-- Challenge spots: where ChallengeService puts the Peeper
---------------------------------------------------------------------------

function M.challenges()
	setup(false)
	-- The Peeper's three hiding spots round the Mossy Crossing, each behind a
	-- bush. The last is by the hollow log, where it puts capsule 9 back.
	local X = Vector3.new(0, CLEARING_TOP, 0)
	local knoll = root:FindFirstChild("Mossy Crossing") or root
	for _, a in ipairs({ root:FindFirstChild("Vault Clearing"), knoll }) do
		local old = a and a:FindFirstChild("PeeperBushes")
		if old then
			old:Destroy()
		end
	end
	local bushes = folder("PeeperBushes", knoll)
	local function ground(p)
		local hit = workspace:Raycast(Vector3.new(p.X, CLEARING_TOP + 8, p.Z), Vector3.new(0, -30, 0))
		return if hit then Vector3.new(p.X, hit.Position.Y, p.Z) else p
	end
	for i, off in ipairs({ Vector3.new(-26, 0, 14), Vector3.new(28, 0, -4), Vector3.new(16, 0, -20) }) do
		local p = ground(X + off)
		marker("PeeperSpot" .. i, CFrame.new(p + Vector3.new(0, 2, 0)))
		-- A bush on the side facing the middle, so the Peeper is half hidden.
		local toward = Vector3.new(X.X - p.X, 0, X.Z - p.Z).Unit
		put(if i == 2 then "DD/Bush1" else "DD/Bush2", p + toward * 3, { parent = bushes, collide = false, scale = 1.1, name = "PeeperBush" })
	end
	-- Where the Peeper waits before hide-and-seek: out in the open near where
	-- the path from the Landing Ledge comes in, so you see it as you arrive.
	marker("PeeperHome", CFrame.new(ground(X + Vector3.new(-8, 0, 28)) + Vector3.new(0, 2, 0)))
end

---------------------------------------------------------------------------
-- Side challenges: Breezy's Race and the Echo Stones. SideChallengeService
-- runs them. Each lives in its own model under "Side Challenges" with
-- attribute Challenge, and named parts:
--   Start, Finish   Breezy's spot and the finish pad; the Echo hum stone
--   Way1..n         Breezy's path up the terraces
--   Stone1..5       the Echo Stones
---------------------------------------------------------------------------

local function pad(name, pos, size, color, parent)
	local p = part({ Name = name, Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, size, size), CFrame = CFrame.new(pos + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = color, Material = Enum.Material.Neon, Transparency = 0.25, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Parent = parent })
	light(p, color, 12, 0.6)
	return p
end

function M.sideChallenges()
	setup(false)
	local f = area("Side Challenges")
	local function course(id)
		local m = folder(id, f)
		m:SetAttribute("Challenge", id)
		return m
	end

	-- Echo Stones: in the middle of the Burrow, a glowing hum stone with five
	-- coloured stones round it, each with its own note. Step on the hum stone,
	-- then on the stones in the order they light up and sing. Win and capsule 7
	-- appears over the hum stone.
	do
		local m = course("EchoStones")
		local c = BURROW
		local hs = part({ Name = "Start", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.6, 5, 5), CFrame = CFrame.new(c + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = C.lamp, Material = Enum.Material.Neon, CanCollide = false, CanQuery = false, Parent = m })
		light(hs, C.lamp, 10, 0.5)
		local colours = { rgb(240, 120, 120), rgb(245, 190, 95), rgb(140, 210, 120), rgb(110, 170, 240), rgb(190, 130, 230) }
		for i = 1, 5 do
			local p = around(c, (i - 1) / 5 * 2 * math.pi + 0.63, 8.5, c.Y)
			local lit = colours[i]
			local dim = lit:Lerp(rgb(30, 30, 40), 0.55)
			local st = part({ Name = "Stone" .. i, Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.5, 6, 6), CFrame = CFrame.new(p + Vector3.new(0, 0.25, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = dim, Material = Enum.Material.SmoothPlastic, CanCollide = false, CanQuery = false, Parent = m })
			st:SetAttribute("Lit", lit)
			st:SetAttribute("Dim", dim)
			light(st, lit, 9, 0).Name = "Glow"
		end
	end
	task.wait()

	-- Breezy's Race: Breezy the wind sprite waits at the foot of Cliffside.
	-- Talk to it and it counts you in, then races you up the terraces to the
	-- top one. Beat it and capsule 8 appears on the finish; the first win also
	-- gives you the Breeze Lift there, a wind column to ride up and glide
	-- across to The Canopy.
	do
		local m = course("BreezeRace")
		local ter = {
			{ x = -96, z = -78, top = 24 },
			{ x = -126, z = -110, top = 24 },
			{ x = -156, z = -94, top = 40 },
			{ x = -170, z = -130, top = 56 },
			{ x = -140, z = -168, top = 72 },
			{ x = -188, z = -176, top = 88 },
		}
		-- Where Breezy waits: on the first terrace.
		local start = Vector3.new(-106, 23, -78)
		part({ Name = "Start", Size = Vector3.new(2, 2, 2), CFrame = CFrame.new(start), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, Parent = m })
		-- Its route: just above each terrace, raised wherever it would clip
		-- a trunk or a ledge.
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
		local fin = Vector3.new(-196, 88, -174)
		pad("Finish", fin, 8, C.spring, m)
		capsule(8, fin + Vector3.new(5, 0, 6))
		local lift = part({ Name = "BreezeLift", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 10, 10), CFrame = CFrame.new(-180, 88.25, -179) * CFrame.Angles(0, 0, math.rad(90)), Color = rgb(210, 240, 236), Material = Enum.Material.Glass, Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, Parent = m })
		lift:SetAttribute("Radius", 5)
		lift:SetAttribute("Bottom", 87)
		lift:SetAttribute("Top", HOLLOW.canopyTop + 55)
	end
end

---------------------------------------------------------------------------
-- Lighting: calm, hushed and cosy, a little muted
---------------------------------------------------------------------------

-- The edge of the world: hills step up all round the forest, a cliff wall
-- rises behind Cliffside, tall trunks stand on the hills, and their canopies
-- (with a few tall trees inside the forest) close overhead, leaving only small
-- patches of sky. It starts just outside whatever is already built, so it
-- never covers a ledge or a challenge.
function M.enclose()
	setup(false)
	local f = area("Enclosure")
	-- How far out the forest reaches in each direction (24 sectors of 15°).
	local skip = { ["Forest Edge"] = true, ["Deep Forest"] = true, Goo = true, Ambience = true, ["Secret Interiors"] = true, Markers = true, Enclosure = true, Ground = true }
	local reach = {}
	for k = 0, 23 do
		reach[k] = 250
	end
	local ground = groundList()
	for _, a in ipairs(root:GetChildren()) do
		if not skip[a.Name] then
			for _, p in ipairs(a:GetDescendants()) do
				if p:IsA("BasePart") and (p.CanCollide or p.Name == "GroundShape") then
					local flat = Vector2.new(p.Position.X, p.Position.Z)
					local r = flat.Magnitude + math.max(p.Size.X, p.Size.Z) / 2
					if r < 700 then
						local k = math.floor((math.deg(math.atan2(p.Position.Z, p.Position.X)) + 180) / 15) % 24
						reach[k] = math.max(reach[k], r)
					end
				end
			end
		end
	end
	local function reachAt(ang)
		local k = math.floor((math.deg(ang) + 180) / 15) % 24
		return math.max(reach[k], reach[(k + 1) % 24], reach[(k + 23) % 24]) + 30
	end
	-- Cliffside's side (west to south-west) gets a sheer rock wall; the rest
	-- gets stepped grassy hills.
	local function isCliff(ang)
		local d = math.deg(ang)
		return d < -112 or d > 172
	end
	local STEP = math.rad(8)
	local n = 0
	for ang = -math.pi, math.pi - 0.001, STEP do
		local a = ang + rng:NextNumber(-0.03, 0.03)
		local dir = Vector3.new(math.cos(a), 0, math.sin(a))
		local r0 = reachAt(a)
		if isCliff(a) then
			for row = 0, 1 do
				local w = rng:NextNumber(34, 46)
				local top = rng:NextNumber(95, 130) + row * 35
				local p = dir * (r0 + 20 + row * 34)
				local h = top + 6
				mesh("Maps/Stone Map/wall/Map Border/ROCK", Vector3.new(w, h, w), CFrame.new(p.X, top - h / 2, p.Z) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0), C.rock, f, "CliffRock")
				mesh("Maps/Stone Map/wall/Map Border/FLOOR", Vector3.new(w * 1.1, 6, w * 1.1), CFrame.new(p.X, top - 1, p.Z) * CFrame.Angles(0, rng:NextNumber(0, 6.28), 0), C.rockTop, f, "CliffTop")
			end
		else
			for tier = 0, 3 do
				local w = rng:NextNumber(100, 120)
				local top = 26 + tier * 26 + rng:NextNumber(-4, 4)
				local p = dir * (r0 + 40 + tier * 42)
				mound(p.X, p.Z, top, w / 2, f, if tier % 2 == 0 then C.moss else C.sage)
			end
		end
		-- A wall of tall trunks on top, their canopies reaching in overhead.
		if n % 2 == 0 then
			local p = dir * (r0 + 75)
			giantTree(p.X, p.Z, rng:NextNumber(18, 28), rng:NextNumber(215, 245), rng:NextNumber(190, 230), f, { leaf = if n % 4 == 0 then C.deep else C.moss, canopySolid = false })
		end
		n += 1
		if n % 4 == 0 then
			task.wait()
		end
	end
	-- A few tall trees inside the forest whose crowns close the canopy, each
	-- only where its trunk blocks nothing.
	local check = OverlapParams.new()
	check.FilterType = Enum.RaycastFilterType.Exclude
	check.FilterDescendantsInstances = { root:FindFirstChild("Goo"), root:FindFirstChild("Ambience"), markersF, f }
	check.RespectCanCollide = true
	local placed, spots = 0, {}
	for gx = -250, 250, 20 do
		for gz = -250, 250, 20 do
			local x, z = gx + rng:NextNumber(-6, 6), gz + rng:NextNumber(-6, 6)
			local free = math.sqrt(x * x + z * z) < 260
			for _, q in ipairs(spots) do
				if free and (q - Vector2.new(x, z)).Magnitude < 60 then
					free = false
				end
			end
			if free then
				local trunkW = rng:NextNumber(9, 13)
				local col = workspace:GetPartBoundsInBox(CFrame.new(x, 120, z), Vector3.new(trunkW + 14, 236, trunkW + 14), check)
				if #col == 0 and not groundIn(ground, x, z, (trunkW + 14) / 2) then
					-- Crowns high enough (242+) that The Canopy and the top of
					-- the Breeze Lift still see the sky.
					giantTree(x, z, trunkW, rng:NextNumber(242, 262), rng:NextNumber(150, 190), f, { leaf = if placed % 2 == 0 then C.deep else C.sage, canopySolid = false, name = "TallTree" })
					table.insert(spots, Vector2.new(x, z))
					placed += 1
					if placed % 5 == 0 then
						task.wait()
					end
				end
			end
		end
	end
	return placed
end

function M.lighting()
	Lighting.ClockTime = 16.8
	Lighting.Brightness = 1.7
	Lighting.Ambient = rgb(118, 110, 124)
	Lighting.OutdoorAmbient = rgb(166, 156, 170)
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
	rays.Intensity = 0.09 -- light shafts through the gaps in the canopy
	rays.Spread = 0.6
	rays.Parent = Lighting
	local cc = Lighting:FindFirstChild("SoSForestMood") or Instance.new("ColorCorrectionEffect")
	cc.Name = "SoSForestMood"
	cc.Saturation = -0.2
	cc.Contrast = -0.05
	cc.TintColor = rgb(255, 248, 240)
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
	M.shroomHop()
	M.challenges()
	M.sideChallenges()
	M.links()
	task.wait()
	M.forestFill()
	M.enclose()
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

-- Redraw the whole low-poly ground (after moving GroundShape parts by hand).
function M.redrawGround()
	setup(false)
	local old = root:FindFirstChild("Ground")
	if old then
		old:Destroy()
	end
	for _, s in ipairs(allShapes()) do
		markDirty(s.lo, s.hi)
	end
end

-- Every builder function redraws the ground it changed when it finishes.
for name, fn in pairs(M) do
	if type(fn) == "function" and name ~= "checkpoint" then
		M[name] = function(...)
			local r = table.pack(fn(...))
			facetize()
			flushGround()
			return table.unpack(r, 1, r.n)
		end
	end
end

return M

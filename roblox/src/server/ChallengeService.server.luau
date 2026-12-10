--!strict
--[[
	ChallengeService (Script, ServerScriptService > SoSServer > ChallengeService)

	The capsule challenges that need more than a jump:
	  Fuzzling trade (capsule 4)  Shy Fuzzlings hug the capsule at their camp on the
	                              Mushroom Shelf. Pick a Glowberry from the bush on
	                              The Canopy and bring it to them, and they trade.
	  The Peeper (capsule 9)      A shy Peeper took the capsule and hides in the
	                              Vault Clearing. Find it at three hiding spots in a
	                              row, then it puts the capsule back in the log.
	  Batlings                    Little bats swoop through the Root Tunnels by the
	                              side pocket. Bumping one knocks you back. They
	                              never hurt.
	Every creature has a soft idle: a breathing bob, a gentle sway and a small hop
	now and then. When one talks it bounces faster and turns to face you.

	Uses markers from tools/ForestBuilder.luau (Capsule4, PeeperSpot1-3,
	Batling1-3) and the Canopy's GlowberryBush. CapsuleGate holds capsules 4 and 9
	back until these challenges open them.
	Speech shows as a small bubble for now; Stage 4 swaps in the full dialogue
	system with voices.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Gate = require(script.Parent.CapsuleGate)

local remotes = ReplicatedStorage:WaitForChild("SoSRemotes")
local ForestEvent = remotes:WaitForChild("ForestEvent") :: RemoteEvent

local planet = workspace:WaitForChild("SoSPlanet", 30) :: Model?
if not planet then
	warn("[ChallengeService] No SoSPlanet: run the ForestBuilder first.")
	return
end
local markers = planet:WaitForChild("Markers") :: Instance

local rng = Random.new()

local function markerPos(name: string): Vector3?
	local m = markers:FindFirstChild(name)
	return if m and m:IsA("BasePart") then m.Position else nil
end

local function rootOf(player: Player): BasePart?
	local c = player.Character
	local r = c and c:FindFirstChild("HumanoidRootPart")
	return if r and r:IsA("BasePart") then r else nil
end

local function note(player: Player, text: string)
	ForestEvent:FireClient(player, "note", { text = text })
end

---------------------------------------------------------------------------
-- Creatures: idle animation and speech bubbles
---------------------------------------------------------------------------

type Creature = {
	model: Model,
	base: CFrame,
	phase: number,
	talkUntil: number,
	face: Vector3?,
	hopAt: number,
	hopStart: number,
	moveFrom: CFrame?,
	moveTo: CFrame?,
	moveStart: number,
	moveTime: number,
	bob: number,
}

local creatures: { Creature } = {}

local function addCreature(model: Model, bob: number?): Creature
	local c: Creature = {
		model = model,
		base = model:GetPivot(),
		phase = rng:NextNumber(0, 10),
		talkUntil = 0,
		face = nil,
		hopAt = os.clock() + rng:NextNumber(1, 5),
		hopStart = -10,
		moveFrom = nil,
		moveTo = nil,
		moveStart = 0,
		moveTime = 0.6,
		bob = bob or 0.12,
	}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	table.insert(creatures, c)
	return c
end

-- Hop the creature over to a new spot in a little arc.
local function moveCreature(c: Creature, to: CFrame, seconds: number?)
	c.moveFrom = c.base
	c.moveTo = to
	c.moveStart = os.clock()
	c.moveTime = seconds or 0.6
end

local BUBBLE_BG = Color3.fromRGB(250, 244, 230)
local BUBBLE_TEXT = Color3.fromRGB(70, 58, 70)

local function say(c: Creature, text: string, seconds: number?, face: Vector3?)
	local anchor = c.model.PrimaryPart or c.model:FindFirstChildWhichIsA("BasePart")
	if not anchor then
		return
	end
	local gui = anchor:FindFirstChild("Bubble") :: BillboardGui?
	if not gui then
		local g = Instance.new("BillboardGui")
		g.Name = "Bubble"
		g.Size = UDim2.fromOffset(240, 64)
		g.StudsOffset = Vector3.new(0, 3.2, 0)
		g.MaxDistance = 80
		g.LightInfluence = 0
		local label = Instance.new("TextLabel")
		label.Name = "Text"
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundColor3 = BUBBLE_BG
		label.TextColor3 = BUBBLE_TEXT
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.TextWrapped = true
		label.Parent = g
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 14)
		corner.Parent = label
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 10)
		pad.PaddingRight = UDim.new(0, 10)
		pad.PaddingTop = UDim.new(0, 6)
		pad.PaddingBottom = UDim.new(0, 6)
		pad.Parent = label
		g.Parent = anchor
		gui = g
	end
	local g = gui :: BillboardGui
	local label = g:FindFirstChild("Text") :: TextLabel
	label.Text = text
	g.Enabled = true
	local secs = seconds or 3
	c.talkUntil = os.clock() + secs
	c.face = face
	local stamp = c.talkUntil
	task.delay(secs, function()
		if c.talkUntil == stamp then
			g.Enabled = false
			c.face = nil
		end
	end)
end

RunService.Heartbeat:Connect(function()
	local t = os.clock()
	for _, c in creatures do
		if c.moveTo and c.moveFrom then
			local k = math.clamp((t - c.moveStart) / c.moveTime, 0, 1)
			local arc = math.sin(k * math.pi) * 2.5
			c.base = c.moveFrom:Lerp(c.moveTo, k) + Vector3.new(0, arc, 0)
			if k >= 1 then
				c.base = c.moveTo
				c.moveTo = nil
				c.moveFrom = nil
			end
		end
		local talking = t < c.talkUntil
		local bob = math.sin((t + c.phase) * (if talking then 10 else 2.2)) * (if talking then c.bob * 1.6 else c.bob)
		if t > c.hopAt then
			c.hopAt = t + rng:NextNumber(3, 6)
			c.hopStart = t
		end
		local ht = t - c.hopStart
		local hop = if ht < 0.35 then math.sin(ht / 0.35 * math.pi) * 0.6 else 0
		local sway = math.sin((t + c.phase) * 1.3) * math.rad(6)
		local cf = c.base
		if c.face then
			local p = cf.Position
			local flat = Vector3.new(c.face.X - p.X, 0, c.face.Z - p.Z)
			if flat.Magnitude > 0.1 then
				cf = CFrame.lookAt(p, p + flat)
			end
		end
		c.model:PivotTo(cf * CFrame.new(0, bob + hop, 0) * CFrame.Angles(0, 0, sway))
	end
end)

local function ball(parent: Instance, size: number, cf: CFrame, color: Color3, name: string, neon: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.one * size
	p.CFrame = cf
	p.Color = color
	p.Material = if neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Parent = parent
	return p
end

local function block(parent: Instance, size: Vector3, cf: CFrame, color: Color3, name: string): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Parent = parent
	return p
end

local creatureFolder = Instance.new("Model")
creatureFolder.Name = "SoSCreatures"
creatureFolder.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
creatureFolder.Parent = workspace

---------------------------------------------------------------------------
-- The Fuzzling trade (capsule 4)
---------------------------------------------------------------------------

type PlayerState = {
	berry: boolean,
	traded: boolean,
	peeperStep: number,
	lastFuzzTalk: number,
	berryPart: BasePart?,
	batNoteShown: boolean,
	lastBump: number,
	peeperBusy: boolean,
}

local states: { [Player]: PlayerState } = {}

local function stateOf(player: Player): PlayerState
	local s = states[player]
	if not s then
		s = { berry = false, traded = false, peeperStep = 1, lastFuzzTalk = 0, berryPart = nil, batNoteShown = false, lastBump = 0, peeperBusy = false }
		states[player] = s
	end
	return s
end

local fuzzlings: { Creature } = {}
local fuzzHomes: { CFrame } = {}
local campPos = markerPos("Capsule4")
local camp = planet:FindFirstChild("FuzzlingCamp", true)
if camp then
	for _, child in camp:GetChildren() do
		local m: Instance = child
		if m.Name == "Fuzzling" and m:IsA("BasePart") then
			-- A Fuzzling is one bush mesh with its eyes inside: wrap it in a model
			-- so the eyes move with it.
			local wrap = Instance.new("Model")
			wrap.Name = "Fuzzling"
			wrap.Parent = camp
			m.Parent = wrap
			wrap.PrimaryPart = m
			m = wrap
		end
		if m:IsA("Model") and m.Name == "Fuzzling" then
			local c = addCreature(m, 0.1)
			table.insert(fuzzlings, c)
			table.insert(fuzzHomes, c.base)
		end
	end
end

local bush = planet:FindFirstChild("GlowberryBush", true) :: Model?
local bushPos = if bush then bush:GetPivot().Position else nil
local BERRY = Color3.fromRGB(236, 176, 150)

local function setBerry(player: Player, s: PlayerState, on: boolean)
	s.berry = on
	player:SetAttribute("Glowberry", on)
	if s.berryPart then
		s.berryPart:Destroy()
		s.berryPart = nil
	end
	local root = rootOf(player)
	if on and root then
		local b = Instance.new("Part")
		b.Name = "CarriedGlowberry"
		b.Shape = Enum.PartType.Ball
		b.Size = Vector3.one * 1.1
		b.Color = BERRY
		b.Material = Enum.Material.Neon
		b.CanCollide = false
		b.CanQuery = false
		b.CanTouch = false
		b.Massless = true
		b.CFrame = root.CFrame * CFrame.new(1.6, 1.4, 0)
		local w = Instance.new("WeldConstraint")
		w.Part0 = root
		w.Part1 = b
		w.Parent = b
		local l = Instance.new("PointLight")
		l.Color = BERRY
		l.Range = 8
		l.Brightness = 1
		l.Parent = b
		b.Parent = player.Character
		s.berryPart = b
	end
end

local function resetFuzzlings()
	for i, c in fuzzlings do
		moveCreature(c, fuzzHomes[i], 0.4)
	end
end

local function trade(player: Player, s: PlayerState)
	s.traded = true
	setBerry(player, s, false)
	local root = rootOf(player)
	local face = root and root.Position
	for i, c in fuzzlings do
		if i == 1 then
			say(c, "Berry! Yum! Shiny for you!", 4, face)
		end
		-- Hop aside so the capsule is free.
		if campPos then
			local home = fuzzHomes[i].Position
			local out = Vector3.new(home.X - campPos.X, 0, home.Z - campPos.Z)
			if out.Magnitude > 0.1 then
				moveCreature(c, fuzzHomes[i] + out.Unit * 3.5, 0.5)
			end
		end
	end
	Gate.open(player, 4)
	note(player, "The Fuzzlings traded the capsule for your Glowberry!")
end

local function checkFuzzlings(player: Player, s: PlayerState, pos: Vector3, t: number)
	if bushPos and not s.berry and not s.traded and (pos - bushPos).Magnitude < 8 then
		setBerry(player, s, true)
		note(player, "You picked a Glowberry. Someone shy might love this.")
	end
	if not campPos or s.traded then
		return
	end
	local d = (pos - campPos).Magnitude
	if d < 9 and s.berry then
		trade(player, s)
	elseif d < 14 and t - s.lastFuzzTalk > 9 and #fuzzlings > 0 then
		s.lastFuzzTalk = t
		say(fuzzlings[1], "Mrrp! Shiny! Ours! ...Unless? Berry? Glowberry?", 4.5, pos)
		for i = 2, #fuzzlings do
			say(fuzzlings[i], if i % 2 == 0 then "Mrrp!" else "Berry?", 2.5, pos)
		end
	end
end

---------------------------------------------------------------------------
-- The Peeper (capsule 9)
---------------------------------------------------------------------------

local spots: { Vector3 } = {}
for i = 1, 3 do
	local p = markerPos("PeeperSpot" .. i)
	if p then
		table.insert(spots, p)
	end
end

local peeper: Creature? = nil
local PEEPER_BODY = Color3.fromRGB(170, 150, 196)

local function buildPeeper(at: Vector3): Model
	local m = Instance.new("Model")
	m.Name = "Peeper"
	local base = CFrame.new(at + Vector3.new(0, 1.1, 0))
	local body = ball(m, 2.2, base, PEEPER_BODY, "Body")
	ball(m, 1.3, base * CFrame.new(0, 0.35, -0.75), Color3.fromRGB(250, 248, 240), "Eye")
	ball(m, 0.6, base * CFrame.new(0, 0.35, -1.3), Color3.fromRGB(40, 34, 44), "Pupil")
	for s = -1, 1, 2 do
		block(m, Vector3.new(0.4, 0.9, 0.3), base * CFrame.new(s * 0.55, 1.15, 0) * CFrame.Angles(0, 0, math.rad(-s * 20)), Color3.fromRGB(128, 92, 140), "Tuft")
		ball(m, 0.6, base * CFrame.new(s * 0.55, -1, -0.2), Color3.fromRGB(128, 92, 140), "Foot")
	end
	m.PrimaryPart = body
	m.Parent = creatureFolder
	return m
end

local function spotFrame(i: number): CFrame
	local p = spots[i]
	local look = markerPos("Vault") or (p + Vector3.new(0, 0, 1))
	local at = p + Vector3.new(0, -2 + 1.1, 0) -- markers sit 2 studs up; the body's centre is 1.1 up
	return CFrame.lookAt(at, Vector3.new(look.X, at.Y, look.Z))
end

if #spots == 3 then
	local m = buildPeeper(spots[1] - Vector3.new(0, 2, 0))
	local pc = addCreature(m, 0.15)
	pc.base = spotFrame(1)
	peeper = pc
end

local PEEPER_FOUND = { "Eep! Found me!", "Eep! Found me again!", "Eep! You found me!" }

local function checkPeeper(player: Player, s: PlayerState, pos: Vector3)
	local p = peeper
	if not p or s.peeperStep > 3 or s.peeperBusy then
		return
	end
	local here = spots[s.peeperStep]
	if (pos - here).Magnitude > 9 then
		return
	end
	s.peeperBusy = true
	local step = s.peeperStep
	if step < 3 then
		say(p, PEEPER_FOUND[step], 2.2, pos)
		task.delay(1.2, function()
			moveCreature(p, spotFrame(step + 1), 0.9)
			s.peeperStep = step + 1
			s.peeperBusy = false
		end)
	else
		say(p, PEEPER_FOUND[3], 2, pos)
		task.delay(2, function()
			say(p, "Okay, okay, take it! It's back in the log.", 4, pos)
			s.peeperStep = 4
			s.peeperBusy = false
			Gate.open(player, 9)
			note(player, "The Peeper gave the capsule back. Look in the hollow log!")
		end)
	end
end

local function resetPeeper(s: PlayerState)
	s.peeperStep = 1
	s.peeperBusy = false
	if peeper then
		moveCreature(peeper, spotFrame(1), 0.3)
	end
end

---------------------------------------------------------------------------
-- Batlings (Root Tunnels)
---------------------------------------------------------------------------

type Bat = { model: Model, center: Vector3, radius: number, speed: number, phase: number, wings: { BasePart }, wingOffsets: { CFrame }, body: BasePart, pos: Vector3 }
local bats: { Bat } = {}
local BAT = Color3.fromRGB(60, 52, 72)

local function buildBat(center: Vector3): Bat
	local m = Instance.new("Model")
	m.Name = "Batling"
	local base = CFrame.new(center)
	local body = ball(m, 1.3, base, BAT, "Body")
	ball(m, 0.32, base * CFrame.new(-0.28, 0.15, -0.56), Color3.fromRGB(255, 220, 160), "Eye", true)
	ball(m, 0.32, base * CFrame.new(0.28, 0.15, -0.56), Color3.fromRGB(255, 220, 160), "Eye", true)
	local wings, offsets = {}, {}
	for s = -1, 1, 2 do
		block(m, Vector3.new(0.35, 0.8, 0.25), base * CFrame.new(s * 0.35, 0.8, 0) * CFrame.Angles(0, 0, math.rad(-s * 18)), BAT, "Ear")
		local off = CFrame.new(s * 1.1, 0.1, 0.1)
		local w = block(m, Vector3.new(1.6, 0.12, 0.9), base * off, Color3.fromRGB(84, 70, 100), "Wing")
		table.insert(wings, w)
		table.insert(offsets, off)
	end
	m.PrimaryPart = body
	m.Parent = creatureFolder
	return { model = m, center = center, radius = 4, speed = rng:NextNumber(1.4, 2), phase = rng:NextNumber(0, 6), wings = wings, wingOffsets = offsets, body = body, pos = center }
end

for i = 1, 3 do
	local p = markerPos("Batling" .. i)
	if p then
		table.insert(bats, buildBat(p))
	end
end

RunService.Heartbeat:Connect(function()
	local t = os.clock()
	for _, b in bats do
		local a = (t + b.phase) * b.speed
		local p = b.center + Vector3.new(math.cos(a) * b.radius, math.sin(a * 2) * 1.2, math.sin(a) * b.radius * 0.7)
		local vel = Vector3.new(-math.sin(a), 0, math.cos(a) * 0.7)
		local cf = CFrame.lookAt(p, p + vel)
		b.pos = p
		local flap = math.sin(t * 22 + b.phase) * math.rad(35)
		for i, w in b.wings do
			local s = if i == 1 then -1 else 1
			w.CFrame = cf * b.wingOffsets[i] * CFrame.Angles(0, 0, s * flap)
		end
		-- Move the rest of the bat (body, eyes, ears) with the body.
		local old = b.body.CFrame
		for _, d in b.model:GetChildren() do
			if d:IsA("BasePart") and d.Name ~= "Wing" then
				d.CFrame = cf * old:ToObjectSpace(d.CFrame)
			end
		end
	end
end)

local function checkBats(player: Player, s: PlayerState, pos: Vector3, t: number)
	if t - s.lastBump < 1 then
		return
	end
	for _, b in bats do
		local d = pos - b.pos
		if d.Magnitude < 3.4 then
			s.lastBump = t
			local away = Vector3.new(d.X, 0, d.Z)
			away = if away.Magnitude > 0.1 then away.Unit else Vector3.new(1, 0, 0)
			ForestEvent:FireClient(player, "knock", { velocity = away * 38 + Vector3.new(0, 22, 0) })
			if not s.batNoteShown then
				s.batNoteShown = true
				note(player, "A Batling bumped you! They never hurt, but time your way past.")
			end
			return
		end
	end
end

---------------------------------------------------------------------------
-- Players
---------------------------------------------------------------------------

Gate.Reset.Event:Connect(function(player: Player)
	local s = stateOf(player)
	s.traded = false
	setBerry(player, s, false)
	resetFuzzlings()
	resetPeeper(s)
end)

Players.PlayerRemoving:Connect(function(player)
	local s = states[player]
	if s and s.berryPart then
		s.berryPart:Destroy()
	end
	states[player] = nil
	Gate.forget(player)
end)

local acc = 0
RunService.Heartbeat:Connect(function(dt)
	acc += dt
	if acc < 0.1 then
		return
	end
	acc = 0
	local t = os.clock()
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		if root then
			local s = stateOf(player)
			if s.berry and not s.berryPart then
				setBerry(player, s, true) -- the avatar respawned: give the berry back
			end
			local pos = root.Position
			checkFuzzlings(player, s, pos, t)
			checkPeeper(player, s, pos)
			checkBats(player, s, pos, t)
		end
	end
end)
